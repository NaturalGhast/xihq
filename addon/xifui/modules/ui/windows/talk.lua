--[[
* xifui - NPC dialogue in a box of its own, as FFXIV's talk window: the speaker's name on a plate, the
* line written out quickly, and an arrow when the game waits for you. Click the box (or press Enter, as
* before) to go on. The game's log gets none of it.
*
* How the game waits: an event's line carries a code (7F 31) telling the log to stop until you press
* Enter. The line still goes to the game with that code (so the event waits as always) but none of its
* words; xifui shows the words, and a click on the box presses Enter for you (on the game's event window,
* as atom0s's stepdialog does, or with an Enter tap). That window and its arrow are hidden meanwhile
* (lib/eventmsg). Lines with other text-box codes (ones xifui doesn't know) are left to the game's window
* as they were, to be safe; it shows again for them.
--]]

local imgui     = require('imgui');
local theme     = require('modules.ui.theme');
local W         = require('modules.ui.widgets');
local gamestate = require('lib.gamestate');
local debug     = require('lib.debug');
local parse     = require('modules.chat.parse');
local okEnc, enc = pcall(require, 'lib.encoding');

local M = { page = nil, S = nil };

-- The chat modes NPC dialogue comes in.
M.NPC_MODES = { [142] = true, [144] = true, [150] = true, [151] = true, [190] = true };

local PROMPT = string.char(0x7F, 0x31);
local DIK_RETURN = 0x1C;

-- Seams for tests.
local okFfi, ffi = pcall(require, 'ffi');
pcall(function () ffi.cdef('uint32_t GetTickCount(void);'); end);
M.now     = function ()
    local ok, t = pcall(function () return ffi.C.GetTickCount() / 1000; end);
    return ok and t or os.clock();
end
M.toUtf8  = function (sjis) return okEnc and enc.sjis_to_utf8(sjis) or sjis; end
M.inEvent = function () return gamestate.event(); end
M.press   = function () end   -- set by xifui: presses Enter for the game
M.msg     = require('lib.eventmsg');   -- the game's own event message window
M.menu    = function () return gamestate.menu(); end

function M.enabled()
    return M.S ~= nil and M.S.enabled ~= false and M.S.talk ~= false;
end

---The text-box codes in a line (7F nn), as a list of the nn bytes.
function M.codes(raw)
    local out = {};
    local i, n = 1, #raw;
    while i <= n do
        local b = raw:byte(i);
        if b == 0x7F and i < n then
            out[#out + 1] = raw:byte(i + 1);
            i = i + 2;
        elseif ((b >= 0x81 and b <= 0x9F) or (b >= 0xE0 and b <= 0xFC)) and i < n then
            i = i + 2;   -- a Shift-JIS pair: its second byte is never a code
        else
            i = i + 1;
        end
    end
    return out;
end

---Splits "Name : words" (the game's way of saying who speaks). No name: narration.
function M.speaker(plain)
    local name, rest = plain:match('^([^:\n]-)%s+:%s+(.*)$');
    if name and #name > 0 and #name <= 40 then return name, rest; end
    return nil, plain;
end

---text_in, after the chat window has taken the line: NPC dialogue during an event goes to the box.
function M.text_in(e)
    if not M.enabled() or not M.inEvent() then return; end
    local mode = bit.band(e.mode_modified or e.mode or 0, 0xFF);
    if not M.NPC_MODES[mode] then return; end
    local raw = e.message_modified or e.message or '';
    local codes = M.codes(raw);
    local waits, other = false, nil;
    for _, c in ipairs(codes) do
        if c == 0x31 then waits = true; else other = other or c; end
    end
    if debug.on then debug.log('talk: raw %s', M.hex(raw)); end
    if other then
        debug.log('talk: mode %d has code 7F %02X: left to the game\'s log', mode, other);
        M.native = true;   -- the game's window shows this one
        return;
    end
    M.native = false;
    local _, plain = parse.parse(raw, M.toUtf8);
    plain = plain or '';
    if plain:gsub('%s', '') == '' and not waits then return; end
    M.add(plain, waits);
    if waits then
        e.blocked = false;
        e.message_modified = PROMPT;    -- the game still waits on it; its log shows no words
    else
        e.blocked = true;
    end
    debug.log('talk: mode %d %s: %s', mode, waits and 'waits' or 'goes on', plain:sub(1, 60));
end

---A line for the box. A line after one the game waited on starts a new page; otherwise it joins the
---page when the same one speaks.
function M.add(plain, waits)
    local name, words = M.speaker(plain);
    local p = M.page;
    local t = M.now();
    if p and not p.waits and not p.sent and p.name == name then
        p.text = p.text .. '\n' .. words;
        p.waits = waits;
        p.at = t;
        return p;
    end
    M.page = { name = name, text = words, waits = waits, sent = false, at = t, start = t, full = false };
    return M.page;
end

---Goes on: a page still being written out is shown whole first; a whole one waiting presses Enter.
function M.advance()
    local p = M.page;
    if not p then return; end
    if not p.full then p.full = true; return; end
    if p.waits and not p.sent then
        p.sent, p.sentAt = true, M.now();
        M.pending = true;   -- pressed on the next frame (M.tick), on the game's own time
    end
end

---A line's bytes as hex (for /xifui debug).
function M.hex(raw)
    return (raw:sub(1, 120):gsub('.', function (c) return ('%02X '):format(c:byte()); end));
end

---Each frame: keeps the game's event window hidden while the box has its words, presses Enter when the
---box asked to go on, and (with /xifui debug) notes the menus an event opens, such as its choices.
function M.tick()
    local on = M.enabled() and M.inEvent();
    if M.pending then
        M.pending = false;
        if M.msg.goOn() then debug.log('talk: went on through the event window');
        else M.press(); debug.log('talk: went on with an Enter tap'); end
    end
    pcall(M.msg.hide, on and not M.native);
    if not on then M.native = false; end
    if debug.on then M.probe(on); end
end

---With /xifui debug: logs the menu an event opens (choices are a menu of the game's), and once a dump
---of its object, to find where its options are kept.
function M.probe(on)
    local m = on and M.menu() or '';
    if m == M.lastMenu then return; end
    M.lastMenu = m;
    if m == '' then debug.log('talk: event menu closed'); return; end
    debug.log('talk: event menu "%s" open', m);
    local obj, header = gamestate.menuObject();
    local function dump(label, at, n)
        if at == 0 then return; end
        for off = 0, n - 1, 16 do
            local hex, txt = {}, {};
            for i = 0, 15 do
                local b = ashita.memory.read_uint8(at + off + i);
                hex[#hex + 1] = ('%02X'):format(b);
                txt[#txt + 1] = (b >= 0x20 and b < 0x7F) and string.char(b) or '.';
            end
            debug.log('  %s+%03X %s  %s', label, off, table.concat(hex, ' '), table.concat(txt));
        end
    end
    pcall(function ()
        dump('obj', obj, 0x100);
        dump('hdr', header, 0x100);
        -- what the object points to: options may be text it holds elsewhere
        for off = 0, 0xFC, 4 do
            local ptr = ashita.memory.read_uint32(obj + off);
            if ptr > 0x10000 and ptr < 0x7FFF0000 and ptr ~= header then
                local s = ashita.memory.read_string(ptr, 48) or '';
                s = s:gsub('%z.*', '');
                if #s >= 3 and not s:find('[%c]') then debug.log('  obj+%03X -> "%s"', off, s); end
            end
        end
    end);
end

---Enter pressed (the game takes it itself): the page it waited on is done.
function M.enterPressed()
    local p = M.page;
    if p and p.waits and not p.sent then p.sent, p.sentAt = true, M.now(); end
end

---Whether the box is up now (and drops a page that is over).
function M.visible()
    local p = M.page;
    if not p or not M.enabled() then return false; end
    local t = M.now();
    if p.sent and t - p.sentAt > 0.6 then M.page = nil; return false; end   -- gone on, nothing new came
    if not p.waits and not p.sent then
        local stay = math.max(4, #p.text * 0.06);
        if t - p.at > stay then M.page = nil; return false; end
    end
    if not M.inEvent() and not (p.waits and not p.sent) then
        if t - p.at > 1.5 then M.page = nil; return false; end
    end
    return true;
end

-- ---------------------------------------------------------------- drawing

local SPEED = 70;   -- characters a second, written out

local function chars(s)
    local out = {};
    for ch in s:gmatch('[%z\1-\127\194-\244][\128-\191]*') do out[#out + 1] = ch; end
    return out;
end

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration or 0, ImGuiWindowFlags_NoBackground or 0,
    ImGuiWindowFlags_NoSavedSettings or 0, ImGuiWindowFlags_NoMove or 0, ImGuiWindowFlags_NoFocusOnAppearing or 0);

function M.draw(scale)
    if not M.visible() then M.box = nil; return; end
    local p = M.page;
    local s = theme.s;
    local io = imgui.GetIO();
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;

    local bw = math.min(900 * s, sw - 40 * s);
    local size = 19;
    local pad = 26 * s;
    local lines = W.wrap(p.text, bw - pad * 2, size);
    local lh = 28 * s;
    local bh = math.max(120 * s, pad * 2 + #lines * lh + 10 * s);
    local bx = (sw - bw) / 2;
    local by = sh - bh - 150 * s;
    local plateH = p.name and 34 * s or 0;

    imgui.SetNextWindowPos({ bx, by - plateH }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ bw, bh + plateH }, ImGuiCond_Always);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, 0);
    local began = imgui.Begin('###xifui_talk', { true }, FLAGS);
    local ok, err = pcall(function ()
        if not began then return; end
        local dl = imgui.GetWindowDrawList();
        local t = M.now();

        -- the box
        theme.panel(dl, bx, by, bx + bw, by + bh);
        dl:AddRectFilledMultiColor({ bx + 2 * s, by + 2 * s }, { bx + bw - 2 * s, by + 40 * s },
            theme.u32(theme.C.gold, 0.10), theme.u32(theme.C.gold, 0.10), theme.u32(theme.C.gold, 0), theme.u32(theme.C.gold, 0));
        dl:AddRect({ bx, by }, { bx + bw, by + bh }, theme.u32(theme.C.line, 0.9), 8 * s, 0, 1.5 * s);

        -- the speaker's plate
        if p.name then
            local nw = W.measure(p.name, 17, true) + 36 * s;
            local px0, py0 = bx + 30 * s, by - plateH + 4 * s;
            dl:AddRectFilled({ px0, py0 }, { px0 + nw, by + 10 * s }, theme.u32({ 0.10, 0.09, 0.08 }, 0.97), 6 * s);
            dl:AddRect({ px0, py0 }, { px0 + nw, by + 10 * s }, theme.u32(theme.C.accent, 0.85), 6 * s, 0, 1.5 * s);
            W.text(dl, px0 + 18 * s, py0 + 4 * s, p.name, theme.C.accent, 17, true);
        end

        -- the words, written out
        local total = 0;
        local per = {};
        for i, line in ipairs(lines) do per[i] = chars(line); total = total + #per[i]; end
        local shown = p.full and total or math.floor((t - p.start) * SPEED);
        if shown >= total then p.full = true; shown = total; end
        local left = shown;
        for i, cs in ipairs(per) do
            if left <= 0 then break; end
            local n = math.min(left, #cs);
            W.text(dl, bx + pad, by + pad + (i - 1) * lh, table.concat(cs, '', 1, n), theme.C.title, size, false, true);
            left = left - n;
        end

        -- waiting for you: a bobbing arrow
        if p.full and p.waits and not p.sent then
            local ax, ay = bx + bw - 30 * s, by + bh - 24 * s + math.sin(t * 6) * 3 * s;
            dl:AddTriangleFilled({ ax - 8 * s, ay - 6 * s }, { ax + 8 * s, ay - 6 * s }, { ax, ay + 5 * s },
                theme.u32(theme.C.accent));
        end

        -- the box takes its clicks before the game sees them (M.mouse): a click is the game's Enter too,
        -- so letting it through would go on twice
        M.box = { bx, by - plateH, bx + bw, by + bh };
        imgui.SetCursorScreenPos({ bx, by });
        imgui.InvisibleButton('##talk', { math.max(1, bw), math.max(1, bh) });
    end);
    imgui.End();
    imgui.PopStyleVar(2);
    if not ok then error(err, 0); end
end

---mouse: a left click on the box goes on, and neither the game nor anything else gets it.
function M.mouse(e)
    local b = M.box;
    if not b or not M.page then return; end
    local msg = e.message;
    if msg ~= 0x201 and msg ~= 0x202 and msg ~= 0x203 then return; end
    if e.x < b[1] or e.x > b[3] or e.y < b[2] or e.y > b[4] then return; end
    if msg ~= 0x202 then M.advance(); end   -- down or double-click
    e.blocked = true;
end

---Unload: the game's window comes back.
function M.unload()
    pcall(M.msg.hide, false);
end

M.DIK_RETURN = DIK_RETURN;

return M;
