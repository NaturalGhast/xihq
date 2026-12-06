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
local channels  = require('modules.chat.channels');
local okEnc, enc = pcall(require, 'lib.encoding');

local M = { page = nil, S = nil };

-- The chat modes NPC dialogue comes in.
M.NPC_MODES = { [142] = true, [144] = true, [150] = true, [151] = true, [190] = true };

local PROMPT = string.char(0x7F, 0x31);

-- What the game gets in place of a line it waits on. 7F 31 is its own (with its arrow); the others are
-- tried in game with /xifui talkprompt, to find one that waits with no arrow: 7F 32 / 33 / 37 are other
-- prompts whose arrows are unknown, and 7F 34 n closes the line by itself after n seconds.
M.PROMPTS = {
    ['31'] = PROMPT,
    ['32'] = string.char(0x7F, 0x32),
    ['33'] = string.char(0x7F, 0x33),
    ['37'] = string.char(0x7F, 0x37),
    ['34'] = string.char(0x7F, 0x34, 0xFF),
};
M.prompt = '31';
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
    -- the game's own line: other add-ons' changes (timestamps and such) are for the log, not this box
    local raw = e.message or e.message_modified or '';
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
    local name, runs, text = M.clean(raw);
    if text == '' and not waits then return; end
    M.add(name, runs, text, waits);
    if waits then
        e.blocked = false;
        e.message_modified = M.PROMPTS[M.prompt] or PROMPT;   -- the game still waits on it; its log shows no words
    else
        e.blocked = true;
    end
    debug.log('talk: mode %d %s: %s%s', mode, waits and 'waits' or 'goes on', name and (name .. ' | ') or '', text:sub(1, 60));
end

-- A time other add-ons put at the start of a line: [21:47:01], 21:47, [9:47 PM].
local STAMP = '%[?%d%d?:%d%d[:%d]*%s*[AaPp]?[Mm]?%]?';

---A line as the box shows it: who speaks (nil for narration), the words as coloured runs
---{ { t = text, c = colour or nil }, ... }, and the words as plain text. As Balloon does: the speaker's
---"Name : " comes off (the name goes on its plate), item and key item colours stay, and the game's
---line breaks (made for its narrow window) become spaces.
function M.clean(raw)
    local segs = parse.parse(raw, M.toUtf8);
    local runs = {};
    for _, sg in ipairs(segs) do
        local c = sg.c1 and channels.palette1[sg.c1] or nil;
        runs[#runs + 1] = { t = sg.t, c = c };
    end
    -- timestamps (none in the game's own line, but in case one comes through)
    local first = true;
    for _, r in ipairs(runs) do
        r.t = r.t:gsub('\n%s*' .. STAMP, '\n');
        if first then
            r.t = r.t:gsub('^%s*' .. STAMP, '');
            if r.t:find('%S') then first = false; end
        end
    end
    -- the speaker
    local all = {};
    for i, r in ipairs(runs) do all[i] = r.t; end
    local plain = table.concat(all);
    local lead = #plain:match('^%s*');
    local name, words = M.speaker(plain:sub(lead + 1));
    local cut = lead + (name and (#plain - lead - #words) or 0);
    for _, r in ipairs(runs) do
        if cut <= 0 then break; end
        local n = math.min(cut, #r.t);
        r.t = r.t:sub(n + 1);
        cut = cut - n;
    end
    -- the game's line breaks: spaces
    local out = {};
    for _, r in ipairs(runs) do
        r.t = r.t:gsub('%s*\n%s*', ' ');
        if r.t ~= '' then out[#out + 1] = r; end
    end
    if out[#out] then out[#out].t = out[#out].t:gsub('%s+$', ''); end
    if out[1] then out[1].t = out[1].t:gsub('^%s+', ''); end
    all = {};
    for i, r in ipairs(out) do all[i] = r.t; end
    return name, out, table.concat(all);
end

---A line for the box. A line after one the game waited on starts a new page; otherwise it joins the
---page when the same one speaks.
function M.add(name, runs, text, waits)
    local p = M.page;
    local t = M.now();
    if p and not p.waits and not p.sent and p.name == name then
        p.runs[#p.runs + 1] = { br = true };
        for _, r in ipairs(runs) do p.runs[#p.runs + 1] = r; end
        p.text = p.text .. '\n' .. text;
        p.waits = waits;
        p.at = t;
        p.layout = nil;
        return p;
    end
    M.page = { name = name, runs = runs, text = text, waits = waits, sent = false, at = t, start = t, full = false };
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
    pcall(M.msg.repair);
    if not on then M.native = false; end
    if debug.on then M.probe(on); end
end

---With /xifui debug: logs the menus an event opens, and for a choice (the game's query menu) where text
---is kept around it, to find its options: every readable run of letters in the menu's object and header,
---and in what they point to, two steps out. Only memory Windows says is readable is read.
function M.probe(on)
    local m = on and M.menu() or '';
    if m ~= M.lastMenu then
        M.lastMenu = m;
        if m == '' then debug.log('talk: event menu closed'); else debug.log('talk: event menu "%s" open', m); end
        M.scanAt = (m ~= '' and m ~= M.msg.WAIT_MENU) and (M.now() + 0.3) or nil;   -- once it has filled in
    end
    if M.scanAt and M.now() >= M.scanAt then
        M.scanAt = nil;
        local ok, err = pcall(M.scan, m);
        if not ok then debug.log('talk: scan failed: %s', tostring(err)); end
    end
end

pcall(function ()
    ffi.cdef([[
        typedef struct { void* BaseAddress; void* AllocationBase; uint32_t AllocationProtect; size_t RegionSize;
            uint32_t State; uint32_t Protect; uint32_t Type; } xifui_MBI;
        size_t VirtualQuery(const void* addr, xifui_MBI* info, size_t len);
    ]]);
end);

---True when n bytes at addr can be read.
local function readable(addr, n)
    if not okFfi or addr < 0x10000 or addr > 0x7FFE0000 then return false; end
    local ok, res = pcall(function ()
        local mbi = ffi.new('xifui_MBI');
        if ffi.C.VirtualQuery(ffi.cast('const void*', addr), mbi, ffi.sizeof(mbi)) == 0 then return false; end
        if mbi.State ~= 0x1000 then return false; end                      -- committed
        local pr = mbi.Protect;
        if bit.band(pr, 0x101) ~= 0 then return false; end                 -- no access, guard
        if bit.band(pr, 0xEE) == 0 then return false; end                  -- some read right
        local base = tonumber(ffi.cast('uint32_t', mbi.BaseAddress));
        return addr + n <= base + tonumber(mbi.RegionSize);
    end);
    return ok and res;
end

function M.scan(name)
    local obj, hdr = gamestate.menuObject();
    debug.log('talk: looking for text around menu "%s" (obj %08X, hdr %08X)', name, obj, hdr);
    local found, seen, visits = 0, {}, 0;
    local function look(path, at, n, depth)
        if found > 250 or seen[at] or visits > 6000 or not readable(at, n) then return; end
        visits = visits + 1;
        seen[at] = true;
        local bytes = ashita.memory.read_string(at, n) or '';
        for pos, run in bytes:gmatch('()([%w%p][%w%p ][%w%p ][%w%p ]+)') do
            if found > 250 then break; end
            found = found + 1;
            debug.log('  %s+%03X "%s"', path, pos - 1, run:sub(1, 80));
        end
        if depth <= 0 then return; end
        for off = 0, n - 4, 4 do
            local ptr = ashita.memory.read_uint32(at + off);
            if ptr >= 0x10000 and ptr % 4 == 0 and not seen[ptr] then
                look(('%s+%03X>'):format(path, off), ptr, 0x200, depth - 1);
            end
        end
    end
    -- the event window first: it may hold the choice's text it is showing
    local okE, ev = pcall(M.msg.object);
    if okE and ev ~= 0 then look('evwin', ev, 0x400, 3); end
    look('obj', obj, 0x200, 2);
    look('hdr', hdr, 0x200, 2);
    debug.log('talk: %d runs of text found', found);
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

---The page's words laid out in lines no wider than width: each line a list of pieces { t, c, x, cs }
---(cs: its characters, for writing out), and lines.chars the count of them all. Kept until it changes.
function M.layout(p, width, size)
    if p.layout and p.layoutW == width then return p.layout; end
    local lines = { {} };
    local x, total, gapNext = 0, 0, false;
    local space = W.measure(' ', size);
    for _, r in ipairs(p.runs or { { t = p.text } }) do
        if r.br then
            lines[#lines + 1] = {};
            x, gapNext = 0, false;
        else
            for sp, word in r.t:gmatch('(%s*)(%S+)') do
                local line = lines[#lines];
                local gap = (#line > 0 and (sp ~= '' or gapNext)) and space or 0;
                local w = W.measure(word, size);
                if #line > 0 and x + gap + w > width then
                    lines[#lines + 1] = {};
                    line = lines[#lines];
                    x, gap = 0, 0;
                end
                local cs = chars(word);
                line[#line + 1] = { t = word, c = r.c, x = x + gap, cs = cs };
                x = x + gap + w;
                total = total + #cs;
                gapNext = false;
            end
            gapNext = r.t:find('%s$') ~= nil;
        end
    end
    lines.chars = total;
    p.layout, p.layoutW = lines, width;
    return lines;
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
    local lines = M.layout(p, bw - pad * 2, size);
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
        local total = lines.chars;
        local shown = p.full and total or math.floor((t - p.start) * SPEED);
        if shown >= total then p.full = true; shown = total; end
        local left = shown;
        for i, line in ipairs(lines) do
            for _, piece in ipairs(line) do
                if left <= 0 then break; end
                local n = math.min(left, #piece.cs);
                W.text(dl, bx + pad + piece.x, by + pad + (i - 1) * lh, n == #piece.cs and piece.t or table.concat(piece.cs, '', 1, n),
                    piece.c or theme.C.title, size, false, true);
                left = left - n;
            end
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
end

M.DIK_RETURN = DIK_RETURN;

return M;
