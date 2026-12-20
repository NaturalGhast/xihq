--[[
* XIHQ - NPC dialogue in a box of its own, as FFXIV's talk window: the speaker's name on a plate, the
* line written out quickly, and an arrow when the game waits for you. Click the box (or press Enter, as
* before) to go on. The game's log gets none of it.
*
* How the game waits: an event's line carries a code (7F 31) telling the log to stop until you press
* Enter. The line still goes to the game with that code (so the event waits as always) but none of its
* words; XIHQ shows the words, and a click on the box presses Enter for you (on the game's event window,
* as atom0s's stepdialog does, or with an Enter tap). The game's arrow and its event menus are not drawn
* meanwhile (lib/nativehide). Every NPC line of the event is the box's: the game's window never shows
* mid-event (its earlier lines would be blank). The line's timing codes go to the game with the wait (7F 34 n
* closes it after n seconds, 7F 38 lo hi after longer, 7F 35 n / 7F 36 n pause), so it keeps its own time; a
* line with a code XIHQ doesn't know goes to the game as it came, words and all, unseen (its windows aren't
* drawn).
--]]

local imgui     = require('imgui');
local textcodes = require('lib.textcodes');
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
-- tried in game with /xihq talkprompt, to find one that waits with no arrow: 7F 32 / 33 / 37 are other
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
M.press   = function () end   -- set by XIHQ: presses Enter for the game
M.msg     = require('lib.eventmsg');   -- the game's own event message window
M.choice  = require('modules.ui.windows.choice');   -- an event's choices
M.menu    = function () return gamestate.menu(); end
M.hider   = require('lib.nativehide');   -- keeps the game's arrow and menus from drawing
M.balloon = require('modules.ui.balloon');   -- the box's style; balloons over heads outside events

function M.enabled()
    return M.S ~= nil and M.S.enabled ~= false and M.S.talk ~= false;
end

-- Text-box codes the box acts on, and how many bytes follow each (lib/textcodes has every code's): 7F 31 waits
-- for Enter; 7F 34 n closes the line
-- by itself after n seconds; 7F 35 n and 7F 36 n pause n seconds (36 mid-line, as "Is it true?..." does);
-- 7F 38 lo hi closes it after a longer time (newer cutscenes: Iroha's farewell in Rhapsodies).
M.CODE_ARGS = { [0x31] = 0, [0x34] = 1, [0x35] = 1, [0x36] = 1, [0x38] = 2 };
local TIMING = { [0x34] = true, [0x35] = true, [0x36] = true, [0x38] = true };

---The text-box codes in a line (7F nn), as a list of the nn bytes; and the timing ones (7F 34 / 35 / 36 with
---their byte), in order, as the game gets them.
function M.codes(raw)
    local out, timing = {}, {};
    local i, n = 1, #raw;
    while i <= n do
        local b = raw:byte(i);
        if b == 0x7F and i < n then
            local c = raw:byte(i + 1);
            out[#out + 1] = c;
            local args = textcodes.len7F(c) - 2;   -- every code's own bytes, known to the box or not
            if TIMING[c] then timing[#timing + 1] = raw:sub(i, i + 1 + args); end
            i = i + 2 + args;
        elseif (b == 0x02 or b == 0x03) and i < n then
            i = i + textcodes.len(raw, i);   -- a narration box's place: its two bytes are no codes
        elseif ((b >= 0x81 and b <= 0x9F) or (b >= 0xE0 and b <= 0xFC)) and i < n then
            i = i + 2;   -- a Shift-JIS pair: its second byte is never a code
        else
            i = i + 1;
        end
    end
    return out, table.concat(timing);
end

---Splits "Name : words" (the game's way of saying who speaks). No name: narration.
function M.speaker(plain)
    local name, rest = plain:match('^([^:\n]-)%s+:%s+(.*)$');
    if name and #name > 0 and #name <= 40 then return name, rest; end
    return nil, plain;
end

---text_in, after the chat window has taken the line: NPC dialogue during an event goes to the box.
---hidden: the line was hidden from the log before XIHQ's chat saw it (another add-on's filter; XIHQ's chat
---hides the game's own log afterwards, so e.blocked alone can't tell). Such a line makes no balloon.
function M.text_in(e, hidden)
    if hidden == nil then hidden = e.blocked; end
    local mode = bit.band(e.mode_modified or e.mode or 0, 0xFF);
    if not M.inEvent() and not hidden then
        local ok, err = pcall(M.heard, e, mode);
        if not ok then debug.log('balloon: %s', tostring(err)); end
    end
    if not M.enabled() or not M.inEvent() then return; end
    if not M.NPC_MODES[mode] then return; end
    -- the game's own line: other add-ons' changes (timestamps and such) are for the log, not this box
    local raw = e.message or e.message_modified or '';
    local codes, timing = M.codes(raw);
    local waits, other = false, nil;
    for _, c in ipairs(codes) do
        if c == 0x31 then waits = true; elseif not M.CODE_ARGS[c] then other = other or c; end
    end
    -- An add-on before XIHQ took the wait out (enternity: lines that go on by themselves): the game gets
    -- the line as that add-on left it, and the box doesn't wait either; putting the wait back undid it.
    if waits and e.message_modified and e.message_modified ~= raw then
        local still = false;
        for _, c in ipairs((M.codes(e.message_modified))) do if c == 0x31 then still = true; end end
        if not still then
            waits = false;
            debug.log('talk: mode %d: another add-on took the wait out: the line goes on by itself', mode);
        end
    end
    if debug.on then debug.log('talk: raw %s', M.hex(raw)); end
    local name, runs, text = M.clean(raw);
    if text == '' and not waits then return; end
    -- A line the game doesn't wait on, once it reaches the game, comes back as copies in other modes
    -- (190) at once: the box has it already.
    local t = M.now();
    local echo = not waits and M.last and M.last.text == text and t - M.last.at < 0.5;
    M.last = { text = text, at = t };
    if echo then
        e.blocked = false;
        debug.log('talk: mode %d: the same line again (the game\'s copy), not shown twice', mode);
        return;
    end
    M.add(name, runs, text, waits);
    e.blocked = false;
    if waits and other then
        -- a code XIHQ doesn't know (nor what follows it): the game gets the line as it came, to act on it as
        -- always; its windows aren't drawn, so the words show once, in the box
        debug.log('talk: mode %d has code 7F %02X: the line goes to the game as it came', mode, other);
    elseif waits then
        -- the game still waits on it (and keeps its timing codes); its log shows no words
        e.message_modified = timing .. (M.PROMPTS[M.prompt] or PROMPT);
    end
    -- A line not waited on still goes to the game as it is: the event goes on only once its window has
    -- written the line out (a home point's last line before its menu: kept from the game, the event never
    -- went on). The game's log and event window aren't drawn meanwhile, so it isn't seen twice.
    debug.log('talk: mode %d %s: %s%s', mode, waits and 'waits' or 'goes on', name and (name .. ' | ') or '', text:sub(1, 60));
end

-- A time other add-ons put at the start of a line: [21:47:01], 21:47, [9:47 PM].
local STAMP = '%[?%d%d?:%d%d[:%d]*%s*[AaPp]?[Mm]?%]?';

-- Channels whose lines can show over the speaker's head (outside events; modules/ui/balloon).
M.HEARD = { npc = true, say = true, shout = true, yell = true, emote = true };

---text_in outside an event: NPCs' and players' lines to balloons over their heads (or the BattleTalk
---window). The line itself is left as it is: the log has it too, as in FFXIV.
function M.heard(e, mode)
    M.balloon.S = M.S;
    local channel, mine = channels.classify(mode);
    if not M.HEARD[channel] then return; end
    local raw = e.message or e.message_modified or '';
    local all = {};
    for i, sg in ipairs(parse.parse(raw, M.toUtf8)) do all[i] = sg.t; end
    local plain = table.concat(all):gsub('^%s*' .. '%[?%d%d?:%d%d[:%d]*%s*[AaPp]?[Mm]?%]?' .. '%s*', ''):gsub('%s*\n%s*', ' ');
    local name, text = M.balloon.speakerOf(plain);
    if not name then return; end
    text = text:gsub('%s+$', '');
    if mine and M.balloon.command(text) then return; end   -- the game's copy of a command you sent
    local b = M.balloon.heard(name, text, channel);
    if b and debug.on then debug.log('balloon: %s (%s, %s) %s: %s', b.style, channel, tostring(b.kind), name, text:sub(1, 60)); end
    return b;
end

---packet_in: an NPC's words sent with no speaker shown (modules/ui/balloon, M.NS_SAY): over that NPC, or in
---the box during an event. The log has them as the game prints them.
function M.packet_in(e)
    if e.id ~= 0x17 then return; end
    local B = M.balloon;
    local kind, name, raw = B.chatPacket(e.data);
    if kind ~= B.NS_SAY or not raw or raw == '' then return; end
    local all = {};
    for i, sg in ipairs(parse.parse(raw, M.toUtf8)) do all[i] = sg.t; end
    local text = table.concat(all):gsub('%s*\n%s*', ' '):gsub('^%s+', ''):gsub('%s+$', '');
    if text == '' then return; end
    name = (name and name ~= '') and B.fullName(name, M.toUtf8(name)) or B.talkedTo();
    if M.inEvent() then
        if M.enabled() then M.add(name, { { t = text } }, text, false); end
        return;
    end
    B.S = M.S;
    local b = B.heard(name, text, 'npc');
    if debug.on then debug.log('balloon: %s (no speaker shown) %s: %s', b and b.style or 'none', tostring(name), text:sub(1, 60)); end
    return b;
end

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
    if p and not p.waits and not p.sent and not p.closed and p.name == name then
        p.runs[#p.runs + 1] = { br = true };
        for _, r in ipairs(runs) do p.runs[#p.runs + 1] = r; end
        p.text = p.text .. '\n' .. text;
        p.waits = waits;
        p.at = t;
        p.layout = nil;
        p.style = M.styleOf(name, text, p.style);
        return p;
    end
    M.page = { name = name, runs = runs, text = text, waits = waits, sent = false, at = t, start = t, full = false,
        style = M.styleOf(name, text) };
    return M.page;
end

---A page's style (modules/ui/balloon's rules). A page that grows keeps a shout or thought it had.
function M.styleOf(name, text, was)
    M.balloon.S = M.S;
    local who = name and name ~= '' and M.balloon.find(name) or nil;
    local st = M.balloon.styleFor(name, text, 'npc', who);
    if was and was ~= 'say' and st == 'say' then return was; end
    return st;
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

---A line's bytes as hex (for /xihq debug): its start, and its end (where its codes are) when it is long.
function M.hex(raw)
    local function hx(s) return (s:gsub('.', function (c) return ('%02X '):format(c:byte()); end)); end
    if #raw <= 120 then return hx(raw); end
    return hx(raw:sub(1, 96)) .. '.. ' .. hx(raw:sub(-24));
end

---Each frame: keeps the game's event window hidden while the box has its words, presses Enter when the
---box asked to go on, and (with /xihq debug) notes the menus an event opens, such as its choices.
function M.tick()
    local on = M.enabled() and M.inEvent();
    if M.pending then
        M.pending = false;
        if M.msg.goOn() then debug.log('talk: went on through the event window');
        else M.press(); debug.log('talk: went on with an Enter tap'); end
    end
    pcall(M.msg.repair);
    -- a choice ends the page: what the event says after the answer starts a new one
    if M.page and M.choice.q then M.page.closed = true; end
    local okC, errC = pcall(M.choice.tick, on);
    if not okC then debug.log('talk: choice: %s', tostring(errC)); end
    if M.page and M.choice.q then M.page.closed = true; end
    -- the event's menus kept hidden while they close: only once the event is over. XIHQ off (classic mode)
    -- mid-event: the game's own menus show again at once
    if M.inEvent() and not M.enabled() then M.keptHidden = {}; end
    -- the game's log: not drawn while XIHQ's chat has its place
    local log = M.chatHidesLog() and (on or not M.inEvent());
    local okE, extra = pcall(M.extraHide);
    -- the title screen and character select: the game's own menus, none of them hidden
    local okT, title = pcall(M.atTitle);
    if okT and title then on, log, okE, M.keptHidden = false, false, false, {}; end
    local okH, errH = pcall(M.hideNative, on, log, okE and extra or nil);
    if not okH then debug.log('talk: hiding the game\'s pieces: %s', tostring(errH)); end
    if debug.on then M.probe(on); end
end

---While XIHQ shows an event's words and choices (on), the game's own arrow, wait menu and choice menu
---are not drawn (their keys still work); nor is the game's log while log is set. Anything XIHQ doesn't
---show stays the game's.
function M.hideNative(on, log, extra)
    local hide, quiet, listed, names, seen = {}, {}, {}, {}, {};
    local kept = M.keptHidden;
    M.openNames = nil;
    if on or log or extra or next(kept) or (M.hider.muted and next(M.hider.muted)) then
        local still, open = {}, {};
        M.openNames = open;
        for _, m in ipairs(M.hider.menus()) do
            listed[m.entry] = true;
            names[#names + 1] = m.name;
            seen[#seen + 1] = m;
            open[m.name] = true;
            -- from the moment they open until they have closed, their animations too: an event box or
            -- choice hidden once stays hidden after the event ends (answering a choice can end it, and the
            -- menu's closing animation would show in the corner)
            local eventMenu = M.EVENT_BOXES[m.name]
                or ((m.name == M.choice.MENU or m.name == M.MAP) and not M.choice.leftToGame);
            if (on and eventMenu) or (kept[m.entry] == m.name and eventMenu)
                or (log and m.name == M.LOG) or (extra and extra[m.name]) then
                hide[#hide + 1] = m.entry;
                if m.name == M.choice.MENU then quiet[#quiet + 1] = m.entry; end
                if eventMenu then still[m.entry] = m.name; end
            end
        end
        M.keptHidden = still;
    end
    while #hide > M.hider.slots do table.remove(hide); end
    -- a game menu that asks (a choice, Yes / No, the server's menu) drawn by the game itself, not XIHQ
    local hidden, asking = {}, false;
    for _, e in ipairs(hide) do hidden[e] = true; end
    for _, m in ipairs(seen) do
        if M.ASKING[m.name] and not hidden[m.entry] then asking = true; end
    end
    M.gameAsking = asking;
    M.hider.hide(hide);
    M.hider.mute(quiet, listed);
    M.hider.arrow(on);
    -- the compass isn't a menu: it has its own switch (its menu names stand for it in extra)
    M.hider.compass(extra ~= nil and extra[M.COMPASS] == true);
    -- the macro palettes: skipped by their names too, from the frame they open to the last of their closing
    if M.hider.palettes then M.hider.palettes(M.palettesHidden(extra)); end
    if debug.on then pcall(M.notePalettes, seen, hidden, extra); else M.paletteSaid = {}; end
    if debug.on then
        local list = table.concat(names, ', ');
        if list ~= M.lastMenus then
            M.lastMenus = list;
            debug.log('talk: game menus open: %s (%d not drawn)', list == '' and 'none' or list, #hide);
        end
    end
end

-- The game's macro palettes (Ctrl / Alt held), for the debug log: each one that opens is said to be hidden, or
-- drawn and why (a player's "Alt still shows the macro palette", 2026-12-11, came with a log that had none).
M.paletteSaid = {};   -- palette name -> what was last said of it while it is open
M.byNameSaid = nil;   -- the hider's by-name count when last said

---Whether the macro palettes are to be kept from drawing (extra, nativeHidden's, names them all).
function M.palettesHidden(extra)
    if not extra then return false; end
    for n in pairs(gamestate.PALETTES or {}) do if not extra[n] then return false; end end
    return next(gamestate.PALETTES or {}) ~= nil;
end
---seen: the open menus ({ entry, name }); hidden: entry -> true for those sent to the hider; extra: nativeHidden's.
function M.notePalettes(seen, hidden, extra)
    local pal = gamestate.PALETTES or {};
    local now = {};
    for _, m in ipairs(seen) do
        if pal[m.name] then
            local why;
            if hidden[m.entry] then
                local okW, w = pcall(M.hider.whyDrawn or function () return nil; end, m.entry);
                why = okW and w or nil;
            elseif extra == nil then
                why = 'XI:HQ off (classic mode), or the title screen';
            elseif not extra[m.name] then
                why = 'not asked to be hidden ("Show the game\'s own HUD" on?)';
            else
                why = ('more than %d menus to hide'):format(M.hider.slots or 0);
            end
            local said = why and ('DRAWN: ' .. why) or 'not drawn';
            now[m.name] = said;
            if M.paletteSaid[m.name] ~= said then
                -- (and its name where the hider's stub reads it, which must be the same 8 letters)
                local okR, raw = pcall(function ()
                    local h = M.hider;
                    return h.readString(h.read32(m.entry + 4) + h.NAME_AT, 8);
                end);
                debug.log('talk: macro palette %s open: %s%s', m.name, said,
                    (okR and type(raw) == 'string' and raw ~= m.name) and (' (its name at +4E reads "%s")'):format(raw) or '');
            end
        end
    end
    M.paletteSaid = now;
    -- frames of a palette the list didn't have (its first, its closing), skipped by its name (lib/nativehide)
    local okN, n = pcall(M.hider.byName or function () return nil; end);
    if okN and type(n) == 'number' then
        if M.byNameSaid and n > M.byNameSaid then
            debug.log('talk: macro palette kept from drawing by its name %d more time(s) (%d in all)', n - M.byNameSaid, n);
        end
        M.byNameSaid = n;
    end
end

-- The game's text boxes of an event, empty while XIHQ has the words.
M.EVENT_BOXES = { rem4li2 = true, rem4line = true };
-- The game's map, opened by an event beside its choice (a home point's "Teleport where?" for a zone): not drawn
-- while XIHQ asks the choice; with the choice left to the game, the game's map shows with it.
M.MAP = 'mapframe';
M.keptHidden = {};   -- event menus hidden while they were open: entry -> name, until they are gone
-- The game's chat log: in events it grows to make room for the (empty) line it waits on, and shrinks
-- back only after. Not drawn while XIHQ's chat has its place (its drawing is all it does; the waiting is
-- done elsewhere).
M.LOG = 'logwindo';
M.COMPASS = 'compass';   -- in extra: the game's compass, clock and grid line not drawn (lib/nativehide)
M.chatHidesLog = function () return false; end   -- set by XIHQ from the chat settings
M.extraHide = function () return nil; end
M.atTitle = function () return require('lib.session').atTitle(); end   -- title screen, character select        -- set by XIHQ: more of the game's menus not to draw ({ name = true })
M.openNames = nil;   -- the game's menus open at the last look ({ name = true }; nil when it didn't look)
-- The game's menus that ask something, at the bottom left where XIHQ's chat sits: a choice, Yes / No, the
-- server's menu. M.gameAsking: one of them is drawn by the game now (XIHQ couldn't ask it), so the chat steps aside.
M.ASKING = { query = true, comyn = true, gmtell = true };
M.gameAsking = false;

---With /xihq debug: logs the menus an event opens.
function M.probe(on)
    local m = on and M.menu() or '';
    if m == M.lastMenu then return; end
    M.lastMenu = m;
    if m == '' then debug.log('talk: event menu closed'); else debug.log('talk: event menu "%s" open', m); end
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
    -- One waited on that the game let go of some other way (Esc, its own key, the event ending): closed once the
    -- event is over (M.OVER s), or once the game's talk window it came with is gone (M.GONE s), not only on an
    -- advance XIHQ saw. (Retail, Norg, Kieran, 2026-12-09: the last line stayed up with its arrow.)
    if p.waits and not p.sent then
        local ev = M.inEvent();
        if ev and M.talkMenuUp() then
            p.menuSeen, p.goneAt = true, nil;
        elseif not ev or p.menuSeen then
            p.goneAt = p.goneAt or t;
            if t - p.goneAt >= (ev and M.GONE or M.OVER) then M.page = nil; return false; end
        end
    end
    return true;
end

M.GONE = 1;     -- seconds the game's talk window may be gone, mid-event, before its page closes
M.OVER = 0.5;   -- seconds after the event ends

---Whether the game shows one of its talk windows now: an event's text box, a choice (XIHQ's or the game's), the
---map with one, or a question of its own. Can't tell: yes.
function M.talkMenuUp()
    if M.choice.q then return true; end
    local ok, m = pcall(M.menu);
    if not ok or type(m) ~= 'string' then return true; end
    return M.EVENT_BOXES[m] == true or m == M.choice.MENU or m == M.MAP or M.ASKING[m] == true;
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
    -- balloons over heads and the BattleTalk window (modules/ui/balloon), under XIHQ's windows
    M.balloon.S = M.S;
    local okB, errB = pcall(M.balloon.draw);
    if not okB then debug.log('balloon: %s', tostring(errB)); end
    if not M.visible() then M.box = nil; return; end
    local p = M.page;
    local B = M.balloon;
    local style = p.style or (p.name and 'say' or 'narration');
    local s = theme.s;
    local io = imgui.GetIO();
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;

    -- the box's body (FFXIV's piece adds its rim and shadow around it): as FFXIV's, wide and low
    local bw = math.min(800 * s, sw - 80 * s);
    local size = 19;
    local padX, padY = 46 * s, 22 * s;
    local lines = M.layout(p, bw - padX * 2, size);
    local lh = 28 * s;
    local bh = math.max(146 * s, #lines * lh + padY * 2);
    local bx = (sw - bw) / 2;
    local by = sh - bh - 160 * s;
    local plateH = p.name and 44 * s or 0;
    local t = M.now();
    local a = math.min(1, (t - (p.start or t)) / 0.15 + 0.2);
    if p.sent then a = math.max(0, 1 - (t - (p.sentAt or t)) / 0.3); end

    imgui.SetNextWindowPos({ bx, by - plateH }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ bw, bh + plateH }, ImGuiCond_Always);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, 0);
    local began = imgui.Begin('###xihq_talk', { true }, FLAGS);
    local ok, err = pcall(function ()
        if not began then return; end
        local dl = imgui.GetWindowDrawList();

        -- the box, in the line's style: plain, shouted (spiked), thought (soft edged), narration (dark)
        B.box(dl, 'talk', style, bx, by, bx + bw, by + bh, a, s);

        -- the speaker's name, on FFXIV's dark plate over the box's top left
        if p.name then
            local nw = math.max(220 * s, W.measure(p.name, 18, 'title') + 70 * s);
            local px0, py0 = bx + padX * 0.5, by - plateH;
            if not theme.piece(dl, B.P.namePlate, px0, py0, px0 + nw, py0 + 34 * s, theme.u32({ 1, 1, 1 }, a)) then
                dl:AddRectFilledMultiColor({ px0, py0 + 4 * s }, { px0 + nw, py0 + 30 * s }, theme.u32({ 0, 0, 0 }, 0.85 * a),
                    theme.u32({ 0, 0, 0 }, 0), theme.u32({ 0, 0, 0 }, 0), theme.u32({ 0, 0, 0 }, 0.85 * a));
            end
            local ni = B.nameInk(style);
            W.text(dl, px0 + 22 * s, py0 + 6 * s, p.name, { ni[1], ni[2], ni[3], a }, 18, 'title');
        end

        -- the words, written out
        local ink = B.ink(style);
        local total = lines.chars;
        local shown = p.full and total or math.floor((t - p.start) * SPEED);
        if shown >= total then p.full = true; shown = total; end
        local left = shown;
        local ty = by + padY;
        for i, line in ipairs(lines) do
            for _, piece in ipairs(line) do
                if left <= 0 then break; end
                local n = math.min(left, #piece.cs);
                local c = B.runInk(piece.c, style) or ink;
                W.text(dl, bx + padX + piece.x, ty + (i - 1) * lh, n == #piece.cs and piece.t or table.concat(piece.cs, '', 1, n),
                    { c[1], c[2], c[3], (c[4] or 1) * a }, size, false, B.dark(style));
                left = left - n;
            end
        end

        -- waiting for you: FFXIV's bobbing arrow
        if p.full and p.waits and not p.sent then
            local ax, ay = bx + bw - padX, by + bh - 20 * s + math.sin(t * 6) * 3 * s;
            if not theme.piece(dl, B.P.arrow, ax - 8 * s, ay - 12 * s, ax + 8 * s, ay + 12 * s) then
                dl:AddTriangleFilled({ ax - 10 * s, ay - 8 * s }, { ax + 10 * s, ay - 8 * s }, { ax, ay + 7 * s },
                    theme.u32(B.EDGE));
                dl:AddTriangleFilled({ ax - 7 * s, ay - 6.5 * s }, { ax + 7 * s, ay - 6.5 * s }, { ax, ay + 4 * s },
                    theme.u32(theme.C.accent));
            end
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

---True while the page on screen still wants a click or Enter: being written out, or whole and waited on.
function M.wantsClick()
    local p = M.page;
    return p ~= nil and M.enabled() and M.inEvent() and (not p.full or (p.waits and not p.sent));
end

---mouse: a left click on the box goes on, and neither the game nor anything else gets it. While the box is up
---in an event, a click anywhere off XIHQ's other windows is the box's too: the game takes a left click as its
---Enter and would go on (or end the event) under a page not yet read. It goes on only when the page wants it.
---Except with the game's own menu up under a line it doesn't wait on: a click off the box is the menu's.
function M.mouse(e)
    local msg = e.message;
    if msg ~= 0x201 and msg ~= 0x202 and msg ~= 0x203 then return; end
    if msg == 0x202 then   -- the release of a press the box took
        if M.clickTaken then M.clickTaken = false; e.blocked = true; end
        return;
    end
    if not M.page then return; end
    local b = M.box;
    local inBox = b ~= nil and e.x >= b[1] and e.x <= b[3] and e.y >= b[2] and e.y <= b[4];
    if inBox then
        M.advance();   -- written out: shown whole; whole: goes on
    else
        if not (M.enabled() and M.inEvent()) then return; end
        local okIO, io = pcall(imgui.GetIO);
        if okIO and io and io.WantCaptureMouse == true then return; end   -- another XIHQ window's click
        -- the game draws its own menu (a choice XIHQ couldn't read) under a line it doesn't wait on: the click is
        -- the menu's (the line shown whole); kept, the menu ignored the mouse until the box went
        local p = M.page;
        if M.gameAsking and not (p.waits and not p.sent) then
            p.full = true;
            return;
        end
        if M.wantsClick() then M.advance(); end
    end
    M.clickTaken = true;
    e.blocked = true;
end

-- Enter while the page is still being written out shows it whole, and the game doesn't get that press (it
-- would go on at once); with a choice open the press stays the game's (the choice's answer). The press is seen three ways (buffered key, window message, key state); its
-- releases are kept from the game as well.
M.enterHold = nil;   -- { held, dik, vk }: the press taken, and which of its releases are still to come

local function takeEnter()
    local h = M.enterHold;
    if h and h.held then return true; end
    M.enterHold = nil;
    local p = M.page;
    if not (p and not p.full and M.enabled() and M.inEvent()) then return false; end
    p.full = true;
    -- a choice open (a home point's menu comes while its words are still written out): Enter is the choice's,
    -- XIHQ's own tap for a clicked answer included; kept from the game, the answer never went and the menu stuck
    if M.choice.q then
        debug.log('talk: Enter with a choice open: the page whole, the press the game\'s');
        return false;
    end
    M.enterHold = { held = true, dik = true, vk = true };
    debug.log('talk: Enter shows the page whole (kept from the game)');
    return true;
end

---A key event for Enter (kind 'dik': buffered, 'vk': window message). True: keep it from the game.
function M.enterKey(kind, down)
    if down then return takeEnter(); end
    local h = M.enterHold;
    if h and h[kind] then
        h[kind] = false;
        if not h.held and not h.dik and not h.vk then M.enterHold = nil; end
        return true;
    end
    return false;
end

---The key state each frame: whether Enter reads held. True: clear it for the game.
function M.enterState(held)
    local h = M.enterHold;
    if held then return takeEnter(); end
    if h then
        h.held = false;
        if not h.dik and not h.vk then M.enterHold = nil; end
    end
    return false;
end

---Unload: the game's arrow and menus come back.
function M.unload()
    pcall(M.hider.restore);
end

M.DIK_RETURN = DIK_RETURN;

return M;
