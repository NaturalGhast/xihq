--[[
* XIHQ - chat. Takes every line the game would put in its log, shows it in a tabbed window of our own,
* and gives you an input line with a remembered channel, history and name completion.
--]]

require('common');
local imgui     = require('imgui');
local json      = require('json');
local channels  = require('modules.chat.channels');
local parse     = require('modules.chat.parse');
local layout    = require('modules.chat.layout');
local Store     = require('modules.chat.store');
local compose   = require('modules.chat.compose');
local clip      = require('modules.chat.clip');
local enc       = require('lib.encoding');
local gamestate = require('lib.gamestate');
local theme     = require('modules.ui.theme');
local xivfont   = require('modules.ui.xivfont');

local M = {};
-- XIHQ drawing its own (lib/failsafe): only then are lines kept out of the game's log
M.drawing = function () local ok, f = pcall(require, 'lib.failsafe'); return not ok or f.drawing() ~= false; end

-- FFXIV's log has at most four tabs, General included (+ greys out there). Tabs saved before the limit are
-- all kept, so nothing is lost; + stays grey until there are fewer than four.
local MAX_TABS = 4;
M.MAX_TABS = MAX_TABS;

-- Tabs you start with (four, FFXIV's limit).
local DEFAULT_TABS = {
    { name = 'General', channels = { 'say', 'shout', 'yell', 'tell', 'party', 'linkshell1', 'linkshell2', 'unity',
                                     'assist', 'emote', 'npc', 'system', 'echo' } },
    { name = 'Battle',  channels = { 'battle' } },
    { name = 'Party',   channels = { 'party', 'linkshell1', 'linkshell2', 'tell' } },
    { name = 'Tells',   channels = { 'tell' } },
};
M.DEFAULT_TABS = DEFAULT_TABS;

-- NPC dialogue modes: the game waits on these during events, so by default they stay in its log too.
local NPC_MODES = { [142] = true, [144] = true, [150] = true, [151] = true, [190] = true };

local S;                      -- this module's settings (the chat table of the add-on's settings)
local save;                   -- saves the add-on's settings
local C = {
    store      = nil,
    input      = { '' },
    history    = {},
    histPos    = 0,
    state      = { channel = 'say' },
    typing     = false,
    openWith   = nil,         -- text to open the input line with, next frame
    setText    = nil,         -- text the input callback puts in the line
    names      = {},          -- recent senders, newest first (for Tab completion)
    inputGen   = 0,           -- bumped to close the input line (a new id drops the active one)
    complete   = nil,         -- { matches, k } while Tab cycles through names
    lastLineAt = 0,
    hoverLine  = nil,
    ctxLine    = nil,
    selectTab  = nil,
    font       = nil,
    fontFile   = nil,
    colorCache = {},
    log        = nil,         -- open chat log file
    logDay     = nil,
    notice     = nil,         -- { text, until }
};
M.C = C;

-- ---------------------------------------------------------------- helpers

local function now() return os.clock(); end

local function chatManager() return AshitaCore:GetChatManager(); end

local function notice(text, secs)
    C.notice = { text = text, ['until'] = now() + (secs or 4) };
end

-- ---------------------------------------------------------------- copy and paste

-- Whether the game can send a (non-ASCII) character: it must go to Shift-JIS and back unchanged, and not
-- land in the user-defined and vendor rows (F0..FC), which the game's font doesn't have.
local encCache = {};
local function canEncode(ch)
    local v = encCache[ch];
    if v ~= nil then return v; end
    v = false;
    local ok, s = pcall(enc.utf8_to_sjis, ch);
    if ok and type(s) == 'string' and s ~= '' and s ~= ch and not s:find('?', 1, true) then
        local b = s:byte(1);
        local okB, back = pcall(enc.sjis_to_utf8, s);
        v = okB and back == ch and not (b >= 0xF0 and b <= 0xFC);
    end
    encCache[ch] = v;
    return v;
end
M.canEncode = canEncode;

-- Items named in the log: their id by name (cached; false when it isn't one), and who shows the tooltip
-- (M.itemTip(id); else the item tooltip of XIHQ's windows, when loaded).
local itemIds = {};
function M.itemByName(name)
    local v = itemIds[name];
    if v == nil then
        local ok, r = pcall(function ()
            return AshitaCore:GetResourceManager():GetItemByName(enc.utf8_to_sjis(name), 0);
        end);
        v = (ok and r ~= nil and tonumber(r.Id)) or false;
        itemIds[name] = v;
    end
    return v or nil;
end
M.itemTip = nil;

---Text made safe for the game's chat line (one line, characters it can send).
function M.cleanText(text) return (clip.sanitize(text, canEncode)); end

-- What copying puts before a line when timestamps are copied too (the right-click menu turns it on).
local function copyOpts()
    return {
        timestamps = S.copy_timestamps == true,
        tsOf = function (line) return os.date(S.ts_format, line.time) .. ' '; end,
    };
end

local function copyText(text)
    if text == nil or text == '' then return false; end
    imgui.SetClipboardText(text);
    notice('Copied', 1.2);
    return true;
end

---Copies what is selected in the log (Ctrl+C, right-click Copy).
function M.copySelection()
    local sel = C.sel;
    if not sel or not sel.tab then return false; end
    return copyText(clip.selectionText(sel.tab.view, sel, copyOpts()));
end

---Opens the input line with the clipboard's text added (Ctrl+V while not typing, right-click Paste).
function M.paste()
    local ok, t = pcall(imgui.GetClipboardText);
    if not ok or type(t) ~= 'string' then return false; end
    local clean = M.cleanText(t);
    if clean == '' then return false; end
    M.open(M.bufText(C.input[1]) .. clean);
    return true;
end

local function loadTabs()
    local defs;
    if S.tabs_json and S.tabs_json ~= '' then
        local ok, t = pcall(json.decode, S.tabs_json);
        if ok and type(t) == 'table' and #t > 0 then defs = t; end
    end
    defs = defs or DEFAULT_TABS;
    C.store.tabs = {};
    for _, d in ipairs(defs) do C.store:addTab(d); end
end

local function saveTabs()
    S.tabs_json = json.encode(C.store:tabDefs());
    save();
end
M.saveTabs = saveTabs;

local function rememberName(name)
    if not name or name == '' then return; end
    for k, n in ipairs(C.names) do
        if n == name then table.remove(C.names, k); break; end
    end
    table.insert(C.names, 1, name);
    if #C.names > 60 then C.names[#C.names] = nil; end
end

local function partyNames()
    local out = {};
    local party = AshitaCore:GetMemoryManager():GetParty();
    if not party then return out; end
    for k = 0, 17 do
        if party:GetMemberIsActive(k) == 1 then
            local n = party:GetMemberName(k);
            if n and n ~= '' then out[#out + 1] = n; end
        end
    end
    return out;
end

-- Chat log file: Ashita\chatlogs\xihq\<character>\YYYY-MM-DD.txt
local function writeLog(line)
    if not S.log_to_file then
        if C.log then C.log:close(); C.log = nil; end
        return;
    end
    local day = os.date('%Y-%m-%d', line.time);
    if C.log == nil or C.logDay ~= day then
        if C.log then C.log:close(); end
        local who = gamestate.playerName();
        if who == '' then who = 'unknown'; end
        local dir = ('%schatlogs\\xihq\\%s'):fmt(AshitaCore:GetInstallPath(), who);
        ashita.fs.create_dir(dir);
        C.log = io.open(('%s\\%s.txt'):fmt(dir, day), 'a');
        C.logDay = day;
    end
    if C.log then
        C.log:write(('[%s] [%s] %s\n'):fmt(os.date('%H:%M:%S', line.time), channels.info[line.channel].label,
            (line.plain:gsub('\n', ' / '))));
        C.log:flush();
    end
end

-- ---------------------------------------------------------------- lines

---Adds a parsed line to the history (also used for our own notes).
local function addLine(line)
    line = C.store:add(line);
    if line.sender and not line.self then
        rememberName(line.sender);
        if line.channel == 'tell' then C.state.lastTell = line.sender; end
    end
    C.lastLineAt = now();
    writeLog(line);
    return line;
end

-- Others who want each line as it comes: name -> fn(mode, plain text).
M.listeners = M.listeners or {};

---An event line's words for telling its copies apart: no time stamp before them ("[09:12:45]", "[9:12 PM]"), no
---spaces round them.
function M.npcWords(s)
    s = tostring(s or ''):gsub('^%s+', '');
    s = s:gsub('^%[%d%d?:%d%d[:%d]*%s*[AaPp]?[Mm]?%]%s*', '');
    return (s:gsub('%s+$', ''));
end

---text_in: every line the game is about to put in its log. XIHQ's chat off (classic mode): the line is still
---kept in XIHQ's log, for when it's back, but the event is left as it came (the game's log gets it all).
function M.text_in(e)
    if e.blocked then return; end   -- another add-on filtered it out
    local off = not S.enabled;

    local mode = bit.band(e.mode_modified, 0xFF);
    local raw = S.use_original and e.message or e.message_modified;
    if raw == nil or raw == '' then return; end

    local ok, expanded = pcall(function () return chatManager():ParseAutoTranslate(raw, true); end);
    if ok and type(expanded) == 'string' then raw = expanded; end

    local segs, plain = parse.parse(raw, enc.sjis_to_utf8);
    -- An event line the game doesn't wait on comes back at once as copies (mode 190), with other add-ons'
    -- timestamps on them, and the game's own ("[09:12:45] " in its words): the log has it already. Compared on
    -- the game's own words, without that stamp.
    local copy = false;
    if NPC_MODES[mode] then
        local okO, _, orig = pcall(parse.parse, e.message or raw, enc.sjis_to_utf8);
        orig = M.npcWords(okO and orig or plain);
        local t = os.clock();
        copy = M.lastNpc ~= nil and M.lastNpc.text == orig and t - M.lastNpc.at < 0.5;
        M.lastNpc = { text = orig, at = t };
    end
    if #segs > 0 and not copy then
        -- who spoke is read first; the log then shows "Name: words" for XI's "Name : words" (others listening
        -- below still get the game's own text)
        local ch, mine = channels.classify(mode);
        local sender = channels.sender(ch, plain);
        local tsegs, tplain = channels.tidySpeaker(ch, segs, plain);
        addLine({ time = os.time(), mode = mode, channel = ch, self = mine, sender = sender, segs = tsegs,
            plain = tplain, indent = e.indent });
        if not off then for _, fn in pairs(M.listeners) do pcall(fn, mode, plain); end end
    end

    -- (only while XIHQ draws its own: lib/failsafe)
    if not off and S.hide_native and not (S.native_npc and NPC_MODES[mode]) and M.drawing() then
        e.blocked = true;
    end
end

-- ---------------------------------------------------------------- input

---True when it's safe to take a key press to open the input line (and, when not, why).
-- The event's own message boxes and its choice: open while it talks or asks; '/' may still open the line over
-- them (over a choice the game's own line would come up, and XIHQ's choice box close).
local EVENT_BOXES = { rem4line = true, rem4li2 = true, query = true };
-- The game's command menu (on a target, or from a click on nothing): '/' opens XIHQ's line over it, as the game
-- opens its own there (refused, the '/' reached the game and its own chat line came up). Enter stays the
-- menu's. It has no text box, so nothing typed there is taken from it.
local OVER_MENUS = { playermo = true };
-- The game's own pieces that leave the keyboard to chat, as nothing open does: K.O.'s bar ("dead", Return to
-- Home Point). Any opening key opens XIHQ's line over them (the game's own would come up).
local OPEN_OVER = { dead = true };
M.OPEN_OVER = OPEN_OVER;

---which: what the key opens with. In an event only '/' opens it (a command such as !release, as the
---game's own line allows); Enter and Space are the event's.
local function canOpen(which)
    if not S.enabled then return false, 'chat window off'; end
    if C.typing then return false, 'already typing'; end
    if not gamestate.loggedIn() then return false, 'not in the world'; end
    local inEvent = gamestate.event();
    if inEvent and which ~= '/' then return false, 'event running'; end
    local menu = gamestate.menu();
    local over = (inEvent and EVENT_BOXES[menu]) or (not inEvent and which == '/' and OVER_MENUS[menu])
        or (not inEvent and OPEN_OVER[menu]);
    if menu ~= '' and not over then return false, 'menu open: ' .. menu; end
    if M.gameInputOpen() then return false, 'game chat line open'; end
    return true;
end

---True while the game's own chat line is open. (Ashita gives a number here: 0 when closed, so a plain
---truth test would always say open.)
function M.gameInputOpen()
    local cm = chatManager();
    if not cm then return false; end
    local v = cm:IsInputOpen();
    if type(v) == 'number' then return v ~= 0; end
    return v == true;
end

-- /xihq debug: every key event and decision goes to Ashita\logs\xihq-debug.log.
local debug = require('lib.debug');
local function dbg(fmt, ...) debug.log(fmt, ...); end
M.dbg = dbg;

local function dbgEvent(name, a, b, blocked)
    if not debug.on then return; end
    local cm = chatManager();
    dbg('%s %s %s blocked=%s menu=%q gameInput=%s typing=%s open=%s', name, tostring(a), tostring(b),
        tostring(blocked), gamestate.menu(), tostring(cm and cm:IsInputOpen()), tostring(C.typing),
        tostring(C.openWith));
end

M.spaceFree = function () return false; end   -- set by XIHQ: true while Space isn't the jump's
M.enterForGame = function () return false; end   -- set by XIHQ: true while Enter belongs to the game

-- An Enter that closed something (an event's last line, a game menu, a text box of XIHQ's) never opens the
-- line: not its press, nor a late copy of it (the window message, after the event ended), nor its repeat. A
-- press that began while one was open counts until let go, and Enter waits M.ENTER_QUIET seconds after one
-- closes.
M.ENTER_QUIET = 0.25;
M.enterBusy = function () return false; end   -- set by XIHQ: one of its own boxes has Enter
local function busyForEnter()
    local okE, ev = pcall(gamestate.event);
    if okE and ev == true then return true; end
    local okM, m = pcall(gamestate.menu);
    if okM and type(m) == 'string' and m ~= '' and not OPEN_OVER[m] then return true; end
    local okB, b = pcall(M.enterBusy);
    return okB and b == true;
end

---Each key poll (and each Enter press or release): notes when something that takes Enter was last open.
---enterDown: whether Enter is down (nil: not known).
function M.watchEnter(enterDown)
    if busyForEnter() then
        C.enterBusyAt = now();
        if enterDown then C.enterFromBusy = true; end
    elseif enterDown == false then
        C.enterFromBusy = nil;
    end
end

---Whether Enter is held back from opening the line now (and why).
function M.enterHeldBack()
    if C.enterFromBusy then return true, 'its press began while something had Enter'; end
    if C.enterBusyAt and now() - C.enterBusyAt < M.ENTER_QUIET then return true, 'something with Enter just closed'; end
    return false;
end

function M.open(text)
    C.openWith = text or '';
end

---The game's Ctrl/Alt chat shortcuts, kept from it (modules/keys/gamekeys): XIHQ's input line opens on the
---channel, its prefix as the game puts it in its own line ('/party '); 'reply': a tell to the last tell's sender.
---True when it opened.
function M.openChannel(prefix)
    if not S or not S.enabled then return false; end
    if prefix == 'reply' then
        local last = C.state and C.state.lastTell;
        prefix = (last and last ~= '') and ('/tell ' .. last .. ' ') or '/tell ';
    end
    dbg("chat shortcut: XIHQ's input line on %q", prefix);
    M.open(prefix);
    return true;
end

local VK_RETURN, VK_SPACE, VK_OEM_2, VK_DIVIDE = 0x0D, 0x20, 0xBF, 0x6F;
-- The same keys as DirectInput codes (what the game reads).
local DIK_RETURN, DIK_SPACE, DIK_SLASH, DIK_DIVIDE, DIK_NUMPADENTER = 0x1C, 0x39, 0x35, 0xB5, 0x9C;

local ffi = require('ffi');
pcall(ffi.cdef, 'short GetKeyState(int nVirtKey);');
-- Whether a key is held right now (tests swap this for a stand-in keyboard).
function M.keyDown(vk) return bit.band(ffi.C.GetKeyState(vk), 0x8000) ~= 0; end
local function down(vk) return M.keyDown(vk); end
-- Ctrl held, and not Alt (Ctrl+Alt is AltGr on some keyboards).
local function ctrlOnly() return down(0x11) and not down(0x12); end
local VK_V, VK_C, DIK_V = 0x56, 0x43, 0x2F;

-- What a key opens the input line with ('' or '/'), or nil when it doesn't.
local function opener(isSpace, isSlash, isEnter)
    if isSpace and (S.open_space or M.spaceFree()) then return ''; end
    if isSlash and S.open_slash then return '/'; end
    if isEnter and S.open_enter and not M.enterForGame() then
        local back, why = M.enterHeldBack();
        if back then dbg('Enter: no chat (%s)', why); return nil; end
        return '';
    end
    return nil;
end

-- Tries to open the input line for a press. Returns true when it took the key.
local function tryOpen(which, source)
    if which == nil then return false; end
    -- Only plain presses: Shift+/ is ?, Ctrl and Alt combos belong to macros.
    if down(0x10) or down(0x11) or down(0x12) then
        dbg('%s: modifier held, left to the game', source);
        return false;
    end
    local ok, why = canOpen(which);
    if not ok then
        dbg('%s: not opened (%s)', source, why);
        return false;
    end
    dbg('%s: opened', source);
    M.open(which);
    return true;
end

---key: window key messages. The game usually reads the press through DirectInput first (key_data below);
---this catches it when it arrives here first, and keeps the press away from other handlers.
function M.key(e)
    if not S.enabled then return; end
    dbgEvent('key', ('vk=0x%X'):format(e.wparam or -1), ('lparam=0x%X'):format(e.lparam or 0), e.blocked);
    local lp = e.lparam or 0;
    local released = bit.band(lp, 0x80000000) ~= 0;
    local repeated = bit.band(lp, 0x40000000) ~= 0;
    local vk = e.wparam;
    if vk and C.vkHeld[vk] then
        if not released and M.closedJustNow() then
            e.blocked = true;   -- the press that closed the line, seen late: its release is still to come
            dbg('swallowed the late press of vk 0x%X (it closed the input line)', vk);
            return;
        end
        C.vkHeld[vk] = nil;
        if released then
            e.blocked = true;
            dbg('swallowed the late release of vk 0x%X', vk);
            return;
        end
    end
    if released then return; end
    if vk == VK_V and ctrlOnly() then
        if C.pasteNow or (not repeated and canOpen('')) then C.pasteNow = true; e.blocked = true; end
        return;
    end
    local which = opener(vk == VK_SPACE, vk == VK_OEM_2 or vk == VK_DIVIDE, vk == VK_RETURN);
    if which == nil then return; end
    if C.openWith ~= nil then e.blocked = true; return; end      -- key_data took this press already
    if repeated or C.typing then return; end
    if tryOpen(which, 'window') then e.blocked = true; end
end

---key_data / key_state: what the game reads. A press that opens the input line never reaches it; while the
---input line has the keyboard the game gets no keys; and a key pressed while typing stays the game's to
---never see, release included, even when it is let go after the line closed (the game acts on Enter's
---release, so the Enter that sent a line would otherwise select a target).
local function owned() return C.typing or C.openWith ~= nil or C.opening ~= nil or C.suppress; end
C.held = {};   -- DirectInput keys whose next release the game must not see
C.vkHeld = {}; -- the same, for window key messages
M.LATE = 0.25; -- seconds after the line closes in which the closing key's own press can still come in

---Whether the input line closed a moment ago (M.LATE).
function M.closedJustNow() return C.closedAt ~= nil and now() - C.closedAt < M.LATE; end

-- The input line just closed. While it was open Ashita gave every key to it, so the press of the key that
-- closed it (Enter or Esc) was never seen here; its release is still to come and the game would act on it
-- (Enter's release selects a target). Mark those keys so their next release is swallowed; a fresh press
-- clears the mark.
local function inputClosed()
    C.suppress = true;
    C.closedAt = now();
    for _, k in ipairs({ DIK_RETURN, DIK_NUMPADENTER, 0x01 }) do C.held[k] = true; end
    for _, vk in ipairs({ VK_RETURN, 0x1B }) do C.vkHeld[vk] = true; end
    dbg('input line closed');
end

-- ---------------------------------------------------------------- the game's own chat line
-- With XIHQ's chat on, the game's own line shouldn't come up; if it does anyway (a key XIHQ didn't catch,
-- the command menu's Chat), it is closed (an Esc for it) and XIHQ's opens with what was in it. Not in an
-- event (its lines are the event's), and only a few tries: a line that won't close stays the game's.
M.closeGameLine = function () end   -- set by XIHQ: an Esc the game reads as a key press
-- That Esc is a key press Windows gives the window in front: only with the game there, and never with Ctrl or Alt
-- held (Ctrl+Esc is Windows' Start menu, Alt+Esc its window switch: the game's Ctrl/Alt chat shortcuts open the
-- line with Ctrl or Alt still held). Until then the line waits, no try counted.
M.front = function () return true; end   -- set by XIHQ: the game's window is in front
M.TAKE_RETRY, M.TAKE_TRIES = 0.3, 3;
-- At most TAKE_MAX hand-overs in TAKE_WINDOW seconds: past that the game's line is left to it (a line that keeps
-- coming back must not have Esc thrown at it forever).
M.TAKE_MAX, M.TAKE_WINDOW = 3, 10;
M.takeTimes = {};
M.takeover = nil;   -- { text, at, tries } while the game's line is being closed; 'left' once given up
-- What had the focus just before the line opened: only a line opened over nothing or the command menu is
-- taken over (one a game menu opens for its own typing stays that menu's).
M.TAKE_FROM = { [''] = true, playermo = true, dead = true };
M.before = '';
-- /befriend opens the game's line (menu "msgline") for its request: a line opening soon after one is the game's.
M.LEAVE_FOR = 6;
M.leaveUntil = nil;
function M.leaveNextLine(sec) M.leaveUntil = os.clock() + (sec or M.LEAVE_FOR); end

---The text in the game's chat line ('' when it can't be read).
function M.gameLineText()
    local ok, raw = pcall(function () return chatManager():GetInputTextParsed(); end);
    if not ok or type(raw) ~= 'string' or raw == '' then return ''; end
    local okU, text = pcall(enc.sjis_to_utf8, raw);
    return M.cleanText(okU and text or raw);
end

---Whether the chat is on screen: on, in the world (or between zones), the interface not hidden.
function M.shown()
    if not S.enabled then return false; end
    -- left out of an uncovered menu's screenshot (modules/ui/menugap): other players' names and words
    local gap = package.loaded['modules.ui.menugap'];
    if gap and gap.hiding() then return false; end
    local zoning = package.loaded['modules.ui.zoning'];
    local between = zoning and zoning.betweenZones and zoning.betweenZones();
    if not (gamestate.loggedIn() or between) or gamestate.interfaceHidden() then return false; end
    return true;
end

---Closes XIHQ's input line, its text dropped, as Esc in it does (the test driver's chatclose: a key it holds
---never reaches ImGui's line). True when one was open.
function M.closeInput()
    local was = C.typing or C.openWith ~= nil or C.opening ~= nil;
    C.typing, C.openWith, C.opening, C.suppress, C.closeAt = false, nil, nil, false, nil;
    C.inputGen = (C.inputGen or 0) + 1;
    if was then C.closedAt = now(); dbg('input line closed (asked)'); end
    return was;
end

---The input line held while the chat isn't on screen (logged out, say): it could never be typed in or
---closed, so it's dropped and the keyboard goes back to the game.
function M.letGo()
    if not (C.typing or C.openWith ~= nil or C.opening ~= nil or C.suppress) then return false; end
    if M.shown() then return false; end
    C.typing, C.openWith, C.opening, C.suppress, C.closeAt = false, nil, nil, false, nil;
    C.inputGen = (C.inputGen or 0) + 1;
    dbg('the chat isn\'t shown: its input line dropped, the keys back to the game');
    return true;
end

-- /xihq debug: why an open game line is left as it is (once per reason while it's open)
local function leftBecause(why)
    if M.leftWhy == why then return; end
    M.leftWhy = why;
    dbg("the game's chat line is open: not taken (%s)", why);
end

---Each frame: the game's own chat line, open while XIHQ's chat is on, is handed over to XIHQ's.
function M.takeGameLine()
    local open = M.gameInputOpen();
    local t = M.takeover;
    -- the chat not on screen: the game's line is the game's
    if not M.shown() then
        if open then leftBecause('the chat not shown'); end
        M.takeover = nil;
        M.letGo();
        return;
    end
    if not open then
        M.leftWhy = nil;
        local okM, m = pcall(gamestate.menu);
        M.before = okM and m or '';
        M.overlap = nil;
        if type(t) == 'table' then
            M.takeover = nil;
            if t.reopen and S.enabled and not M.busy() then
                M.open(t.text);
                dbg('the game\'s chat line closed: XIHQ\'s opened with %q', t.text);
            end
        else
            M.takeover = nil;
        end
        return;
    end
    if t == 'left' or not S.enabled or gamestate.event() then
        leftBecause(t == 'left' and 'given up on' or not S.enabled and 'chat off' or 'an event');
        return;
    end
    -- XIHQ's own line (or any of its text boxes) has the keyboard: an Esc now would drop it, so not now
    if M.busy() then
        leftBecause(('XIHQ is typed in: typing %s, opening %s'):format(tostring(C.typing), tostring(C.openWith or C.opening)));
        -- (open while XIHQ's was: once that one is done the game's is only closed, not reopened as XIHQ's)
        if t == nil then M.overlap = true; end
        return;
    end
    local now = os.clock();
    if t == nil and M.leaveUntil and now < M.leaveUntil then
        M.takeover, M.leaveUntil = 'left', nil;
        dbg("the game's own line opened for /befriend's request: left to it");
        local text = M.gameLineText();
        pcall(function () require('modules.ui.friends').lineOpened(text); end);   -- XIHQ's Send / Cancel
        return;
    end
    if t == nil and not M.TAKE_FROM[M.before or ''] then
        M.takeover = 'left';
        dbg('the game\'s own chat line opened over menu %q: left to it', tostring(M.before));
        return;
    end
    if t == nil then
        local recent = {};
        for _, at in ipairs(M.takeTimes) do if now - at < M.TAKE_WINDOW then recent[#recent + 1] = at; end end
        M.takeTimes = recent;
        if #recent >= M.TAKE_MAX then
            M.takeover = 'left';
            dbg('the game\'s chat line keeps coming back: left to the game');
            return;
        end
        recent[#recent + 1] = now;
        t = { text = M.gameLineText(), at = now - M.TAKE_RETRY - 1, tries = 0, reopen = not M.overlap };
        M.takeover = t;
        dbg("the game's own chat line opened (menu %q, its text %q): closing it for XIHQ's", gamestate.menu(), t.text);
    end
    if now - t.at < M.TAKE_RETRY then return; end
    if M.front() ~= true or down(0x11) or down(0x12) then
        leftBecause(M.front() ~= true and 'waiting: the game not in front' or 'waiting: Ctrl or Alt held');
        return;
    end
    M.leftWhy = nil;
    if t.tries >= M.TAKE_TRIES then
        M.takeover = 'left';
        dbg('the game\'s chat line would not close: left to the game');
        return;
    end
    t.at, t.tries = now, t.tries + 1;
    local cur = M.gameLineText();   -- what was typed meanwhile
    if cur ~= '' then t.text = cur; end
    local ok, err = pcall(M.closeGameLine);
    if not ok then M.takeover = 'left'; dbg('closing the game\'s chat line: %s', tostring(err)); end
end

---True while XIHQ's input line is open or opening, or any XIHQ text box is being typed in: a key XIHQ sends the
---game as a real press (SendInput: an Esc to close a game menu) would reach that box too, and drop it.
function M.busy()
    if C.typing or C.openWith ~= nil or C.opening ~= nil then return true; end
    local ok, io = pcall(imgui.GetIO);
    return ok and io ~= nil and io.WantTextInput == true;
end

---Wraps a key tap that sends real presses (buttons.sys.keyTap): refused while XIHQ's text has the keyboard.
function M.guardTap(tap)
    return function (dik)
        if M.busy() then error('a XIHQ text box has the keyboard: no key sent', 0); end
        return tap(dik);
    end;
end

---The chat window turned off (XIHQ off): an input line open is closed, so no key stays kept from the game.
function M.standDown()
    if not owned() then return; end
    C.typing, C.openWith, C.opening = false, nil, nil;
    inputClosed();
end

function M.key_data(e)
    dbgEvent('key_data', ('dik=0x%X'):format(e.key or -1), 'down=' .. tostring(e.down), e.blocked);
    local k = e.key;
    if owned() then
        e.blocked = true;
        if k then C.held[k] = e.down and true or nil; end
        return;
    end
    if k and not e.down and C.held[k] then
        C.held[k] = nil;
        e.blocked = true;
        dbg('swallowed the late release of 0x%X', k);
        return;
    end
    -- The press of the key that closed the line, read after it closed (a quick tap: the key state showed it up
    -- already): that same press, not one for the game (Esc would open the System menu).
    if k and e.down and C.held[k] and M.closedJustNow() then
        e.blocked = true;
        dbg('swallowed the late press of 0x%X (it closed the input line)', k);
        return;
    end
    -- A fresh press the game sees: any old mark on this key is stale (so its release isn't swallowed).
    if k and e.down then C.held[k] = nil; end
    if k == DIK_RETURN or k == DIK_NUMPADENTER then M.watchEnter(e.down == true); end
    if not S.enabled or not e.down then return; end
    -- Ctrl+V while not typing: opens the input line with what is on the clipboard (the next frame).
    if k == DIK_V and ctrlOnly() then
        if C.pasteNow or canOpen('') then C.pasteNow = true; e.blocked = true; end
        return;
    end
    local which = opener(k == DIK_SPACE, k == DIK_SLASH or k == DIK_DIVIDE, k == DIK_RETURN or k == DIK_NUMPADENTER);
    if tryOpen(which, 'directinput') then e.blocked = true; end
end

function M.key_state(e)
    if not e.data_raw then return; end
    M.letGo();
    local p = ffi.cast('uint8_t*', e.data_raw);
    M.watchEnter(p[DIK_RETURN] ~= 0 or p[DIK_NUMPADENTER] ~= 0);
    if not owned() then
        if M.closedJustNow() then
            for k in pairs(C.held) do if p[k] ~= 0 then p[k] = 0; end end
        end
        -- The game can also see a press in the key state; catch the opening keys there too.
        if not S.enabled then return; end
        local which = opener(p[DIK_SPACE] ~= 0, p[DIK_SLASH] ~= 0 or p[DIK_DIVIDE] ~= 0,
            p[DIK_RETURN] ~= 0 or p[DIK_NUMPADENTER] ~= 0);
        if which == nil or C.stateHeld then
            C.stateHeld = which ~= nil;      -- a key held from before doesn't count as a new press
            return;
        end
        C.stateHeld = true;
        dbgEvent('key_state', 'opening key down', '', false);
        if not tryOpen(which, 'keystate') then return; end
    end
    local any, downs = false, nil;
    for k = 0, 255 do
        if p[k] ~= 0 then
            any = true;
            p[k] = 0;
            if debug.on then downs = (downs and downs .. ',' or '') .. ('0x%X'):format(k); end
        end
    end
    if debug.on and downs ~= C.lastDowns then
        dbg('key_state hid held keys [%s] typing=%s suppress=%s', downs or '', tostring(C.typing), tostring(C.suppress));
        C.lastDowns = downs;
    end
    if C.suppress and not any and not C.typing and C.openWith == nil and C.opening == nil then
        C.suppress = false;
        dbg('keyboard back to the game');
    end
end

-- ---------------------------------------------------------------- auto-translate phrases
-- Typed as {Phrase}: after a { the game's phrases that match are listed over the line (Up/Down, then Tab or
-- Enter, or a click, to pick one); Tab on a word that no name completes lists them too. Sent as the game's
-- codes, so everyone sees them in their own language.

local autotrans = require('modules.chat.autotrans');
C.atPicked = {};   -- text -> the phrase picked for it (the same text can be in two categories)

local function lineText() return ((C.input[1] or ''):match('^[^%z]*')); end

---The game's phrases, read the first time they're wanted (nil when they can't be).
local function phrases()
    if C.atDb == nil then
        local resolve = function (code) return chatManager():ParseAutoTranslate(code, false); end
        local ok, db, why = pcall(autotrans.load, enc.sjis_to_utf8, M.cleanText, resolve);
        C.atDb = (ok and db) or false;
        dbg('auto-translate: %s', C.atDb and (#C.atDb.list .. ' phrases') or tostring(ok and why or db));
    end
    return C.atDb or nil;
end
M.phrases = phrases;

local function atRows()
    local a = C.at;
    local rows = a and (a.cats or a.items);
    return (rows and #rows > 0) and rows or nil;
end
M.atRows = atRows;

-- Names offered in the list (people who spoke recently, the party), as rows of their own.
local NAME_CAT = { name = 'Name' };
local function nameRows(q)
    local out, seen, lq = {}, {}, (q or ''):lower();
    if lq == '' then return out; end
    local function add(n)
        if n and not seen[n] and n:lower():sub(1, #lq) == lq then
            seen[n] = true;
            out[#out + 1] = { text = n, isName = true, cat = NAME_CAT };
        end
    end
    for _, n in ipairs(C.names) do add(n); end
    local ok, party = pcall(partyNames);
    for _, n in ipairs(ok and party or {}) do add(n); end
    return out;
end

---Keeps the list in step with the line (each frame; now: from the line's own callback, which is typing).
local function atUpdate(now)
    if not C.typing and not now then
        if not C.openWith and not C.opening then C.at = nil; end
        return;
    end
    local text = lineText();
    local cur = C.cursor or #text;
    local a = C.at;
    if a and a.text == text and a.cursor == cur then return; end   -- nothing changed
    local from, q, mode = autotrans.query(text, cur, a ~= nil and (a.mode == 'word' or a.mode == 'cats'));
    if not from then C.at = nil; return; end
    if a and a.from == from and a.query == q and a.text == text then a.cursor = cur; return; end
    local db = phrases();
    local cat = (a and a.from == from) and a.cat or nil;
    local n = { from = from, query = q, mode = mode, cat = cat, text = text, cursor = cur, sel = 1, follow = true };
    if mode == 'brace' and q:match('^%s*$') and not cat then
        if not db then C.at = nil; return; end
        n.cats = db.cats;
    else
        n.items = (mode == 'word' and not cat) and nameRows(q) or {};
        if db then
            for _, e in ipairs(autotrans.find(db, q, cat)) do n.items[#n.items + 1] = e; end
        end
        if #n.items == 0 and mode == 'word' then C.at = nil; return; end
    end
    C.at = n;
end
M.atUpdate = atUpdate;

---Picks row k (the one selected when nil). A category lists its phrases (nil back); a phrase goes in the line:
---the new line and where the cursor goes.
local function atPick(k)
    local rows = atRows();
    if not rows then return nil; end
    local a = C.at;
    k = k or a.sel;
    if a.cats then
        local cat = a.cats[k];
        if not cat then return nil; end
        a.cat, a.cats, a.sel, a.follow = cat, nil, 1, true;
        a.items = autotrans.find(phrases(), a.query, cat);
        return nil;
    end
    local e = a.items[k];
    if not e then return nil; end
    C.at = nil;
    if e.isName then   -- a name goes in as it is
        local head, rest = a.text:sub(1, a.from - 1), a.text:sub(a.cursor + 1);
        local put = e.text .. (rest:sub(1, 1) == ' ' and '' or ' ');
        return head .. put .. rest, #head + #put;
    end
    local text, cur = autotrans.insert(a.text, a.from, a.cursor, e);
    C.atPicked[e.text] = e;
    C.at = nil;
    return text, cur;
end
M.atPick = atPick;

---The input callback's keys while the list is open: Up/Down move, Tab picks. True when it took the key.
local function atKeys(data, flag)
    local rows = atRows();
    if not rows then return false; end
    local a = C.at;
    if flag == ImGuiInputTextFlags_CallbackHistory then
        local d = (data.EventKey == ImGuiKey_UpArrow and -1) or (data.EventKey == ImGuiKey_DownArrow and 1) or 0;
        if d == 0 then return false; end
        a.sel = (a.sel - 1 + d) % #rows + 1;
        a.follow = true;
        return true;
    elseif flag == ImGuiInputTextFlags_CallbackCompletion then
        local text, cur = atPick();
        if text then C.setText, C.setCursor, C.input[1] = text, cur, text; end
        return true;
    end
    return false;
end

---Tab: the phrases (and names) starting with the word being typed; with no word there, the categories.
local function atWord(data)
    local okC, cur = pcall(function () return data.CursorPos; end);
    if okC and tonumber(cur) then C.cursor = tonumber(cur); end
    local text = lineText();
    local at = math.max(0, math.min(C.cursor or #text, #text));
    if autotrans.query(text, at, true) then
        C.at = { mode = 'word' };
        atUpdate(true);
    else
        local db = phrases();
        if db then
            C.at = { mode = 'cats', from = at + 1, query = '', text = text, cursor = at, cats = db.cats, sel = 1,
                follow = true };
        end
    end
    if not atRows() then C.at = nil; end
end

---The list over the input line (x0, bottom y1, width w, no higher than top).
local function drawPhrases(x0, y1, w, top, k)
    local rows = C.typing and atRows();
    if not rows then return; end
    local a = C.at;
    local rh = tonumber(imgui.GetTextLineHeightWithSpacing()) or 18;
    local h = (math.min(#rows, 8) + (a.cat and 1 or 0)) * rh + 10 * k;
    local y0 = math.max(top, y1 - h);
    if y1 - y0 < rh then return; end
    imgui.SetCursorScreenPos({ x0, y0 });
    imgui.PushStyleColor(ImGuiCol_ChildBg, { 0.06, 0.06, 0.07, 0.94 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 6 * k, 4 * k });
    local pick;
    if imgui.BeginChild('##xihq_phrases', { w, y1 - y0 }, ImGuiChildFlags_Borders or ImGuiChildFlags_Border or 1,
            ImGuiWindowFlags_NoMove or 0) then
        if a.cat then imgui.TextDisabled(a.cat.name); end
        for n, r in ipairs(rows) do
            local label = a.cats and (r.name .. '  >') or (r.isName and r.text or ('{' .. r.text .. '}'));
            if imgui.Selectable(label .. '##ph' .. n, n == a.sel) then pick = n; end
            if not a.cats and not a.cat then
                imgui.SameLine();
                imgui.TextDisabled(r.cat.name);
            end
            if n == a.sel and a.follow then imgui.SetScrollHereY(0.5); end
        end
        a.follow = false;
    end
    imgui.EndChild();
    imgui.PopStyleVar();
    imgui.PopStyleColor();
    if pick then
        -- the click took the keyboard from the line: it opens again, with the phrase (or the category's list)
        local text, cur = atPick(pick);
        if text then
            M.open(text);
            C.setCursor = cur;
        else
            M.open(a.text);
            C.setCursor = a.cursor;
        end
    end
end

local function send(text)
    local cmd, err = compose.compose(text, C.state);
    if err then notice(err); end
    if text ~= '' then
        if C.history[1] ~= text then table.insert(C.history, 1, text); end
        if #C.history > 100 then C.history[#C.history] = nil; end
    end
    C.histPos = 0;   -- Up starts again from the line just sent (the line can stay open after sending)
    if C.state.channel ~= S.channel then S.channel = C.state.channel; save(); end
    if cmd then
        local out = enc.utf8_to_sjis(cmd);
        if cmd:find('{', 1, true) then
            local okT, s, n = pcall(autotrans.toGame, cmd, phrases(), enc.utf8_to_sjis, C.atPicked);
            if okT then
                out = s;
                if n > 0 then dbg('sent with %d phrase(s)', n); end
            end
        end
        chatManager():QueueCommand(1, out);
    end
end

-- The input line's callback: puts text in (history, completion, opening) and steps through history.
local function inputCallback(data)
    local flag = data.EventFlag;
    if atKeys(data, flag) then
        -- the phrase list took the key
    elseif flag == ImGuiInputTextFlags_CallbackHistory then
        local key = data.EventKey;
        if key == ImGuiKey_UpArrow and C.histPos < #C.history then
            C.histPos = C.histPos + 1;
        elseif key == ImGuiKey_DownArrow and C.histPos > 0 then
            C.histPos = C.histPos - 1;
        else
            return 0;
        end
        C.setText = C.histPos == 0 and '' or C.history[C.histPos];
        dbg('history: line %d of %d', C.histPos, #C.history);
    elseif flag == ImGuiInputTextFlags_CallbackCompletion then
        -- Tab: the auto-translate list for the word being typed, names first in it
        atWord(data);
    end
    if C.setText ~= nil then
        data:DeleteChars(0, data.BufTextLen);
        data:InsertChars(0, C.setText);
        C.setText = nil;
        if C.setCursor then
            local pos = math.min(C.setCursor, #C.input[1] + 256);
            pcall(function () data.CursorPos = pos; data.SelectionStart = pos; data.SelectionEnd = pos; end);
            C.setCursor = nil;
        end
    end
    -- where the cursor is (after this frame's typing or pasting), for cleaning the line without moving it
    local okC, cur = pcall(function () return data.CursorPos; end);
    C.cursor = okC and tonumber(cur) or nil;
    return 0;
end

---After the line changed: anything the game can't send (pasted line breaks, emoji, curly quotes, accents)
---is cleaned up the next frame, the cursor kept where it was.
---The text in an ImGui text buffer: up to its first NUL. Ashita gives the buffer back at its full size (256
---bytes, NUL-padded), and the NULs are no part of what was typed.
function M.bufText(s)
    if type(s) ~= 'string' then return ''; end
    return (s:match('^[^%z]*'));
end

local function cleanInput()
    local text = M.bufText(C.input[1]);
    if not text:find('[%z\1-\31\127-\255]') then return; end   -- plain ASCII: nothing to do
    local clean = M.cleanText(text);
    if clean == text then return; end
    local cur = C.cursor or #text;
    C.setText = clean;
    C.setCursor = #M.cleanText(text:sub(1, cur));
    C.input[1] = clean;
    dbg('input: cleaned %d bytes to %d', #text, #clean);
end
M.cleanInput = cleanInput;

-- ---------------------------------------------------------------- drawing
-- FFXIV's chat log (look.lua): the lines over a soft shadow; under them the channel's name, the round
-- chat-mode button and the input line; at the bottom the tabs in one bar with +, settings and hide.

local look = require('modules.chat.look');

-- Timestamps as FFXIV shows them: "[12:57]" right against the line, in the log's light grey-white.
local TS_COLOR = { 0.88, 0.88, 0.86 };
local WHITE3 = { 1, 1, 1 };

-- How far the pieces under the log reach, at k = 1 (15 px text).
local ROW = { label = 22, input = 22, gap = 4, tabs = 30, pad = 10 };
M.ROW = ROW;

---A line's timestamp as shown (with the space after it, unless it ends in a bracket as FFXIV's does).
local function tsText(line)
    local t = os.date(S.ts_format, line.time);
    return t:sub(-1) == ']' and t or (t .. ' ');
end
M.tsText = tsText;

-- Builds a line's runs (timestamp first) and wraps them for this width and font size.
local function lineRows(line, width, key, measure)
    if line.layKey == key then return line.rows; end
    local runs = {};
    line.tsLen = 0;
    if S.timestamps then
        runs[1] = { t = tsText(line), color = TS_COLOR };
        line.tsLen = #runs[1].t;
    end
    for _, seg in ipairs(line.segs) do
        runs[#runs + 1] = { t = seg.t, color = channels.color(seg, line.channel, S.colors) };
    end
    local indent = line.indent and measure('    ') or 0;
    line.rows = layout.wrap(runs, width, measure, measure('  ') + indent);
    if indent > 0 then
        for _, r in ipairs(line.rows[1]) do r.x = r.x + indent; end
    end
    for _, row in ipairs(line.rows) do   -- where each row's text ends (the band shadow's width)
        local last = row[#row];
        row.w = last and (last.x + measure(last.t)) or 0;
    end
    line.layKey = key;
    return line.rows;
end

-- The "new lines" marker at the log's bottom right: click to go to the newest.
local function newLinesButton(dl, x1, y1, px, k)
    local label = 'New lines';
    local tw = look.measure(label, px * 0.9, 'body');
    local h = px * 1.3;
    local w = tw + h * 1.4;
    local x0, y0 = x1 - w, y1 - h;
    imgui.SetCursorScreenPos({ x0, y0 });
    imgui.InvisibleButton('##xihq_jump', { w, h });
    local hover = imgui.IsItemHovered();
    dl:AddRectFilled({ x0, y0 }, { x0 + w, y0 + h }, theme.u32({ 0.10, 0.10, 0.10 }, hover and 0.95 or 0.85), h / 2);
    dl:AddRect({ x0, y0 }, { x0 + w, y0 + h }, theme.u32(theme.C.gold, hover and 0.9 or 0.6), h / 2, 0, math.max(1, k));
    look.text(dl, x0 + h * 0.5, y0 + (h - px * 0.9) / 2, label, hover and theme.C.accent or theme.C.text, px * 0.9, 'body');
    local cx, cy, r = x0 + w - h * 0.5, y0 + h / 2, h * 0.18;
    dl:AddTriangleFilled({ cx - r, cy - r * 0.5 }, { cx + r, cy - r * 0.5 }, { cx, cy + r * 0.7 }, theme.u32(theme.C.accent));
    return imgui.IsItemClicked(0);
end

---The window box that keeps the log's bottom-left corner where it is, for a new width and height (clamped
---to the smallest log and the screen). box: { x, y, w, h }; lim: { minW, minH, sw }.
function M.growBox(box, w, h, lim)
    w = math.max(lim.minW, math.min(w, lim.sw - box.x));
    h = math.max(lim.minH, math.min(h, box.y + box.h));
    return { x = box.x, y = box.y + box.h - h, w = w, h = h };
end

-- The striped arrow in the panel's upper-right corner (cx1, cy0: the window's top-right): drag it to resize
-- the log (its bottom-left corner stays put, as FFXIV's does); double-click it to expand the log to most of
-- the screen's height and back (FFXIV's Chat Log Expand). It sits in a small child of its own, over the log,
-- so the log under it never takes its clicks.
local function growArrow(k, ws, cx1, cy0)
    ws = ws or C;
    local s = math.floor(26 * k + 0.5);   -- FFXIV's piece is 28 px at 100%
    local x0, y0 = cx1 - s, cy0;
    imgui.SetCursorScreenPos({ x0, y0 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 });
    local cflags = bit.bor(ImGuiWindowFlags_NoMove or 0, ImGuiWindowFlags_NoScrollbar or 0,
        ImGuiWindowFlags_NoScrollWithMouse or 0, ImGuiWindowFlags_NoBackground or 0);
    local ok, err = true, nil;
    if imgui.BeginChild('##xihq_growc', { s, s }, 0, cflags) then
        ok, err = pcall(function ()
            local dl = imgui.GetWindowDrawList();
            imgui.SetCursorScreenPos({ x0, y0 });
            imgui.InvisibleButton('##xihq_grow', { math.max(1, s), math.max(1, s) });
            local over = imgui.IsItemHovered();
            local hover = over or ws.grip ~= nil;
            local mx, my = imgui.GetMousePos();
            local box, lim = ws.lastBox, ws.limits;
            if box and lim then
                if over and imgui.IsMouseDoubleClicked(0) then
                    if ws.expandFrom then
                        ws.setBox = M.growBox(box, box.w, ws.expandFrom, lim);
                        ws.expandFrom = nil;
                    else
                        ws.expandFrom = box.h;
                        ws.setBox = M.growBox(box, box.w, math.max(box.h, math.floor(lim.sh * 0.85)), lim);
                    end
                    ws.grip = nil;
                elseif imgui.IsItemActive() then
                    if not ws.grip then ws.grip = { mx = mx, my = my, box = box }; end
                    local g = ws.grip;
                    if math.abs(mx - g.mx) + math.abs(my - g.my) > 2 then
                        ws.setBox = M.growBox(g.box, g.box.w + (mx - g.mx), g.box.h - (my - g.my), lim);
                        ws.expandFrom = nil;
                    end
                else
                    ws.grip = nil;
                end
            end
            if hover then
                -- the resize cursor: XIV's when imported (asked of XIHQ's cursor), else ImGui's
                pcall(imgui.SetMouseCursor, ImGuiMouseCursor_ResizeNESW or 5);
                local cur = package.loaded['modules.ui.cursor'];
                if cur and cur.point then pcall(cur.point, 'resize_nesw'); end
            end
            if over and not ws.grip then
                imgui.SetTooltip('Drag to resize. Double-click to expand.');
            end
            local g = ws.gripBox or {};   -- (kept from frame to frame)
            g[1], g[2], g[3], g[4] = x0, y0, x0 + s, y0 + s;
            ws.gripBox = g;
            look.grow(dl, x0, y0, x0 + s, y0 + s, hover, (ws.hovered or ws.grip) and 1 or 0.75);
        end);
    end
    imgui.EndChild();
    imgui.PopStyleVar();
    if not ok then error(err, 0); end
end

-- Draws the log of one tab. Only the lines on screen are drawn. Selecting with the mouse happens here:
-- drag across lines, double-click a word (or a timestamp: its line), triple-click a line; Shift+click
-- extends the selection.
-- The log's layout key (what its rows are worked out for), made again only when one of its parts changes.
local keyOf = {};
local function layKey(width, fontSize)
    local w, ts, tf, xiv = math.floor(width), S.timestamps, S.ts_format, look.xiv;
    local K = keyOf;
    if K.s == nil or K.w ~= w or K.f ~= fontSize or K.ts ~= ts or K.tf ~= tf or K.xiv ~= xiv then
        K.w, K.f, K.ts, K.tf, K.xiv = w, fontSize, ts, tf, xiv;
        K.s = ('%d:%d:%s:%s:%s'):fmt(w, fontSize, tostring(ts), tf, tostring(xiv));
    end
    return K.s;
end

local function drawLog(tab, fontSize, k, ws)
    local availW, availH = imgui.GetContentRegionAvail();
    local width = availW - 8;
    local lh = look.xiv and math.floor(fontSize * 1.18 + 0.5) or (imgui.GetTextLineHeight() + 1);
    local function measure(t) return look.measure(t, fontSize, 'body'); end
    local key = layKey(width, fontSize);

    -- Row offsets for the whole view (rebuilt when a line arrives or the width changes).
    if tab.rowsKey ~= key or tab.rows == nil then
        local starts, total = {}, 0;
        for n, line in ipairs(tab.view) do
            starts[n] = total;
            total = total + #lineRows(line, width, key, measure);
        end
        tab.rows = { starts = starts, total = total };
        tab.rowsKey = key;
    end
    local starts, total = tab.rows.starts, tab.rows.total;

    local x0, y0 = imgui.GetCursorScreenPos();
    local viewH = availH;
    -- fewer lines than room: they sit at the bottom, the newest just over the input line
    local short = math.max(0, math.floor(viewH - total * lh));
    y0 = y0 + short;
    tab.short = short;
    imgui.Dummy({ math.max(width, 1), math.max(total * lh + short, 1) });

    local scrollY = imgui.GetScrollY();
    local maxY = imgui.GetScrollMaxY();
    if tab.stick == nil then tab.stick = true; end
    -- the log resized (its corner arrow, the window): one at its bottom stays there, for a frame or two after too
    if tab.wasView and math.abs(tab.wasView - viewH) > 0.5 then tab.holdStick = 2; end
    tab.wasView = viewH;
    -- Another tab shown in this log: the scroll is still the last tab's. At its bottom when it was left there (or
    -- new), else where the reader left it.
    local holder = ws or C;
    if holder.logTab ~= tab then
        holder.logTab = tab;
        tab.holdStick = math.max(tab.holdStick or 0, 2);
        if not tab.stick and tab.keptY then tab.scrollTo = tab.keptY; end
    end
    if tab.wasTotal ~= total then
        if tab.stick then imgui.SetScrollHereY(1.0); else tab.newLines = (tab.newLines or 0) + 1; end
        tab.wasTotal = total;
    elseif (tab.holdStick or 0) > 0 then
        tab.holdStick = tab.holdStick - 1;
        if tab.stick then imgui.SetScrollHereY(1.0); tab.newLines = 0; end
    else
        tab.stick = scrollY >= maxY - lh * 0.5;
        if tab.stick then tab.newLines = 0; end
        tab.keptY = scrollY;
    end
    -- for the scrollbar, drawn outside this child
    local sv = tab.sv or {};
    sv.y, sv.max, sv.view, sv.content, sv.lh = scrollY, maxY, viewH, total * lh, lh;
    tab.sv = sv;

    -- The line a row of the log belongs to (binary search over row starts).
    local function lineAtRow(row)
        local lo, hi = 1, #tab.view;
        while lo < hi do
            local mid = math.floor((lo + hi + 1) / 2);
            if starts[mid] <= row then lo = mid; else hi = mid - 1; end
        end
        return lo;
    end
    local lo = lineAtRow(math.floor(scrollY / lh));

    local dl = imgui.GetWindowDrawList();
    local mx, my = imgui.GetMousePos();
    local cwx, cwy = imgui.GetWindowPos();
    local cwh = imgui.GetWindowHeight();
    local hovered = imgui.IsWindowHovered();
    C.hoverLine = nil;
    local lastRow = (scrollY + viewH) / lh + 1;
    -- lines sit a little lower in their row in FFXIV's face (its line height runs taller than ImGui's)
    local dy = look.xiv and math.floor((lh - fontSize) / 2) or 0;

    -- ---- selecting
    -- a selection is one tab's (another tab, in its own window, leaves it be)
    local function mine() return C.sel ~= nil and C.sel.tab == tab; end
    -- The place in the log under a point: { line, c }.
    local function placeAt(px, py)
        local view = tab.view;
        if #view == 0 then return nil; end
        local row = math.floor((py - y0) / lh);
        if row < 0 then return { line = view[1], c = 0 }; end
        if row >= total then
            local l = view[#view];
            return { line = l, c = (l.tsLen or 0) + #l.plain };
        end
        local n = lineAtRow(row);
        local line = view[n];
        local rows = line.rows or {};
        local r = math.max(1, math.min(#rows, row - starts[n] + 1));
        return { line = line, c = rows[r] and clip.caretAt(rows[r], px - x0, measure) or 0 };
    end
    local overText = hovered and mx >= cwx and my >= cwy and my < cwy + cwh and not imgui.IsAnyItemHovered();
    if overText and imgui.IsMouseClicked(0) then
        local okN, clicks = pcall(imgui.GetMouseClickedCount, 0);
        clicks = okN and tonumber(clicks) or 1;
        local p = placeAt(mx, my);
        if p then
            local line = p.line;
            local whole = (line.tsLen or 0) + #line.plain;
            if clicks >= 3 or (clicks == 2 and p.c < (line.tsLen or 0)) then
                C.sel = { tab = tab, a = { line = line, c = 0 }, b = { line = line, c = whole } };
            elseif clicks == 2 then
                local a, b = clip.word(tsText(line):sub(1, line.tsLen or 0) .. line.plain, p.c);
                C.sel = { tab = tab, a = { line = line, c = a }, b = { line = line, c = b } };
            elseif mine() and down(0x10) then
                C.sel.b, C.sel.drag = p, true;
            else
                C.sel = { tab = tab, a = p, b = p, drag = true };
            end
        end
    end
    if mine() and C.sel.drag then
        if imgui.IsMouseDown(0) then
            local p = placeAt(mx, math.max(cwy, math.min(my, cwy + cwh - 1)) + (my < cwy and -lh or 0));
            if p then C.sel.b = p; end
            -- dragged past the top or bottom: the log scrolls along
            if my < cwy then
                tab.scrollTo = math.max(0, scrollY - lh);
            elseif my > cwy + cwh then
                tab.scrollTo = math.min(maxY, scrollY + lh);
            end
        else
            C.sel.drag = nil;
        end
    end
    local selecting = mine() and C.sel.drag and clip.span(C.sel) ~= nil;
    -- the text's shadow: under each glyph (S.shadow_style 'glyph', the default), or one soft band behind each
    -- row ('band': half the pictures drawn), or none (S.shadow off)
    local band = S.shadow and S.shadow_style == 'band';
    local glyphShadow = S.shadow and not band;

    for n = lo, #tab.view do
        local line = tab.view[n];
        local rowTop = starts[n];
        if rowTop > lastRow then break; end
        local rows = line.rows;
        local top = y0 + rowTop * lh;
        local bottom = top + #rows * lh;
        if hovered and my >= top and my < bottom and mx >= x0 and mx <= x0 + width then
            C.hoverLine = line;
            if not selecting then
                dl:AddRectFilled({ x0 - 2, top }, { x0 + width + 2, bottom }, theme.u32({ 1, 1, 1 }, 0.06), 2);
            end
        end
        -- the selection behind the text
        local sa, sb = nil, nil;
        if mine() then sa, sb = clip.lineRange(C.sel, line); end
        for r, row in ipairs(rows) do
            local y = top + (r - 1) * lh;
            if band and row[1] then look.band(dl, x0 + row[1].x, y, x0 + (row.w or width), y + lh, lh); end
            if sa then
                for _, run in ipairs(row) do
                    local s0, s1 = math.max(sa, run.o or 0), math.min(sb, (run.o or 0) + #run.t);
                    if s1 > s0 then
                        local ox = x0 + run.x;
                        look.selection(dl, ox + measure(run.t:sub(1, s0 - run.o)), y,
                            ox + measure(run.t:sub(1, s1 - run.o)), y + lh);
                    end
                end
            end
            for _, run in ipairs(row) do
                look.text(dl, x0 + run.x, y + dy, run.t, run.src.color, fontSize, 'body', glyphShadow);
            end
        end
    end

    -- An item named where the mouse is ({Name}, or "obtains a Name."): its tooltip (C.hoverItem: { id, name })
    C.hoverItem = nil;
    if C.hoverLine and not selecting and not imgui.IsMouseDown(0) and not imgui.IsAnyItemHovered() then
        local line = C.hoverLine;
        local p = placeAt(mx, my);
        if p and p.line == line then
            line.itemSpans = line.itemSpans or clip.itemSpans(line.plain);
            local pc = p.c - (line.tsLen or 0);
            for _, sp in ipairs(line.itemSpans) do
                if pc >= sp.a and pc <= sp.b then
                    local id = M.itemByName(sp.name);
                    if id then
                        C.hoverItem = { id = id, name = sp.name };
                        local tip = M.itemTip or (package.loaded['modules.ui.windows.itemtip'] or {}).hover;
                        if tip then pcall(tip, id); end
                    end
                    break;
                end
            end
        end
    end

    -- Scrolled up and new lines came: a button to jump to the newest.
    if (tab.newLines or 0) > 0 and not tab.stick then
        local wx, wy = imgui.GetWindowPos();
        if newLinesButton(dl, wx + imgui.GetWindowWidth() - 8 * k, wy + imgui.GetWindowHeight() - 4 * k, fontSize, k) then
            tab.stick = true;
            tab.wasTotal = -1;
        end
    end


    -- Right-click a line (or the selection): copy, and actions for its sender.
    local hasSel = mine() and clip.span(C.sel) ~= nil;
    if (C.hoverLine or hasSel) and hovered and imgui.IsMouseClicked(1) then
        C.ctxLine = C.hoverLine;
        imgui.OpenPopup('##xihq_linectx');
    end
    local np = look.pushMenu('##xihq_linectx');
    if imgui.BeginPopup('##xihq_linectx') then
        local line = C.ctxLine;
        if hasSel then
            if imgui.MenuItem('Copy', 'Ctrl+C') then M.copySelection(); end
            if imgui.MenuItem('Clear selection') then C.sel = nil; end
            imgui.Separator();
        end
        if line then
            if line.sender then
                imgui.TextDisabled(line.sender);
                imgui.Separator();
                if imgui.MenuItem('Tell') then
                    C.state.channel, C.state.target = 'tell', line.sender;
                    M.open('');
                end
                if imgui.MenuItem('Invite to party') then chatManager():QueueCommand(1, '/pcmd add ' .. line.sender); end
                if imgui.MenuItem('Check') then chatManager():QueueCommand(1, '/check ' .. line.sender); end
                if imgui.MenuItem('Target') then chatManager():QueueCommand(1, '/target ' .. line.sender); end
                imgui.Separator();
            end
            if imgui.MenuItem('Copy line') then copyText(clip.linesText({ line }, copyOpts())); end
        end
        if imgui.MenuItem('Copy tab') then copyText(clip.linesText(tab.view, copyOpts())); end
        if imgui.MenuItem('Copy timestamps too', nil, S.copy_timestamps == true) then
            S.copy_timestamps = not (S.copy_timestamps == true);
            save();
        end
        imgui.EndPopup();
    end
    look.popMenu(np);
end

-- The log's scrollbar, FFXIV's thin lit line at the log's left edge (cx; the track from y0 to y1). Drag the
-- thumb, click the track to jump there, or turn the wheel over it.
local function drawScrollbar(dl, tab, cx, y0, y1, k, ws)
    ws = ws or C;
    local sv = tab and tab.sv;
    if not sv or sv.max <= 0.5 or y1 - y0 < 8 then ws.sbDrag = nil; return; end
    local trackH = y1 - y0;
    local minThumb = 24 * k;
    local top, th = layout.thumb(sv.view, sv.content, sv.y, trackH, minThumb);
    local hw = 6 * k;
    imgui.SetCursorScreenPos({ cx - hw, y0 });
    imgui.InvisibleButton('##xihq_sb', { hw * 2, trackH });
    local hover = imgui.IsItemHovered();
    local _, my = imgui.GetMousePos();
    if imgui.IsItemActive() then
        if not ws.sbDrag then
            local t0 = top;
            if my < y0 + top or my > y0 + top + th then
                t0 = math.max(0, math.min(trackH - th, my - y0 - th / 2));   -- clicked the track: jump there
            end
            ws.sbDrag = { my = my, top = t0 };
        end
        local want = ws.sbDrag.top + (my - ws.sbDrag.my);
        tab.scrollTo = layout.scrollFor(want, sv.view, sv.content, trackH, minThumb);
    else
        ws.sbDrag = nil;
    end
    if hover then
        local okW, wheel = pcall(function () return imgui.GetIO().MouseWheel; end);
        wheel = okW and tonumber(wheel) or 0;
        if wheel ~= 0 then
            tab.scrollTo = math.max(0, math.min(sv.max, sv.y - wheel * sv.lh * 3));
        end
    end
    local state = ws.sbDrag and 'drag' or (hover and 'hover' or nil);
    look.scrollbar(dl, cx, y0, y1, top, th, k, state, (ws.hovered or ws.sbDrag) and 1 or 0.7);
end

-- ---------------------------------------------------------------- tabs in windows of their own
-- A tab split out of the bar gets a window of its own: tab.win is its place and size (saved with the tabs),
-- tab.ws its state while drawn (box, drags). At least one tab stays in the bar.

local function dockedCount()
    local n = 0;
    for _, t in ipairs(C.store.tabs) do if not t.win then n = n + 1; end end
    return n;
end

local function firstDocked()
    for _, t in ipairs(C.store.tabs) do if not t.win then return t; end end
    return C.store.tabs[1];
end
M.firstDocked = firstDocked;

C.nextUid = C.nextUid or 0;
local function uid(tab)
    if not tab.uid then C.nextUid = C.nextUid + 1; tab.uid = C.nextUid; end
    return tab.uid;
end

---Puts a tab in a window of its own (box { x, y, w, h }: where; above the log when nil). False and why when
---it can't be.
function M.splitTab(tab, box)
    if not tab or tab.win then return false; end
    if dockedCount() <= 1 then return false, 'One tab stays in the log'; end
    local b = C.lastBox or { x = 40, y = 400, w = 520, h = 300 };
    box = box or { x = b.x + 30, y = b.y - math.floor(b.h * 0.6) - 10, w = math.floor(b.w * 0.8),
        h = math.floor(b.h * 0.6) };
    tab.win = Store.winBox({ x = math.max(0, box.x), y = math.max(0, box.y), w = box.w, h = box.h });
    if not tab.win then return false; end
    tab.ws = nil;
    tab.unread, tab.unreadTell = 0, false;
    if tab.active then
        tab.active = false;
        C.store:setActive(firstDocked());
    end
    saveTabs();
    return true;
end

---Puts a split tab back in the bar, in view.
function M.mergeTab(tab)
    if not tab or not tab.win then return false; end
    tab.win, tab.ws = nil, nil;
    C.store:setActive(tab);
    saveTabs();
    return true;
end

---Whether a point is over the log's tab bar (a split tab dropped there goes back).
local function overBar(mx, my)
    local r = C.barRect;
    return r ~= nil and mx >= r[1] and mx <= r[3] and my >= r[2] - 8 and my <= r[4] + 8;
end
M.overBar = overBar;

---A drag moving the window ws (where it was last frame: ws.lastBox).
local function dragMove(ws, k)
    local mx, my = imgui.GetMousePos();
    if not ws.moving then ws.moving = { mx = mx, my = my, x = ws.lastBox.x, y = ws.lastBox.y }; end
    local m = ws.moving;
    if m.dragged or math.abs(mx - m.mx) + math.abs(my - m.my) > 4 * k then
        m.dragged = true;
        ws.setBox = { x = m.x + mx - m.mx, y = m.y + my - m.my };
    end
end

-- The empty parts of a window's bottom bar (its round ends, past the tabs, between and after the buttons): drag
-- them to move the window. Drawn after the tabs and buttons, so those keep their own clicks (ImGui gives the
-- mouse to the first item under it). A move from here never puts a tab's window back in the log.
local function barMove(id, k, ws, x0, y0, x1, y1)
    imgui.SetCursorScreenPos({ x0, y0 });
    imgui.InvisibleButton(id, { math.max(1, x1 - x0), math.max(1, y1 - y0) });
    if imgui.IsItemActive() and ws.lastBox then
        local fresh = ws.moving == nil;
        dragMove(ws, k);
        if fresh then ws.moving.blank = true; end
        if ws.moving.dragged then pcall(imgui.SetMouseCursor, ImGuiMouseCursor_ResizeAll or 2); end
    end
end
M.barMove = barMove;

-- The tab's right-click menu: rename, channels, move, remove.
local TABCTX = setmetatable({}, { __index = function (t, k) local v = '##tabctx' .. k; t[k] = v; return v; end });
M.TABCTX = TABCTX;
local function tabMenu(k, tab)
    if not imgui.BeginPopup(TABCTX[k]) then return; end
    local name = { tab.name };
    imgui.SetNextItemWidth(160);
    if imgui.InputText('Name', name, 32) then
        tab.name = name[1];
        saveTabs();
    end
    imgui.Separator();
    for _, ch in ipairs(channels.order) do
        local on = { tab.filter[ch] == true };
        if imgui.Checkbox(channels.info[ch].label .. '##f' .. k, on) then
            tab.filter[ch] = on[1] or nil;
            C.store:rebuild(tab);
            saveTabs();
        end
    end
    imgui.Separator();
    local tabs = C.store.tabs;
    if tab.win then
        if imgui.MenuItem('Merge back') then M.mergeTab(tab); end
    else
        -- moving steps over tabs in windows of their own
        local function near(d)
            local j = k + d;
            while tabs[j] and tabs[j].win do j = j + d; end
            return tabs[j] and j or nil;
        end
        local l, r = near(-1), near(1);
        if l and imgui.MenuItem('Move left') then
            tabs[k], tabs[l] = tabs[l], tabs[k];
            saveTabs();
        end
        if r and imgui.MenuItem('Move right') then
            tabs[k], tabs[r] = tabs[r], tabs[k];
            saveTabs();
        end
        if imgui.MenuItem('Split into window', nil, false, dockedCount() > 1) then M.splitTab(tab); end
    end
    if #tabs > 1 and (tab.win or dockedCount() > 1) and imgui.MenuItem('Remove tab') then
        C.store:removeTab(k);
        saveTabs();
    end
    imgui.EndPopup();
end

local function channelLabel()
    local st = C.state;
    if st.channel == 'tell' then
        return st.target and ('Tell ' .. st.target) or 'Tell';
    end
    return channels.info[st.channel].label;
end
M.channelLabel = channelLabel;

-- The channel picker (the round chat-mode button and the channel's name open it).
-- Select's HUD focus on the channel (modules/pad/hudfocus): a stop; A steps to the next channel (its list is the
-- mouse's), X opens the list.
local function padStop(id, first)
    local hf = package.loaded['modules.pad.hudfocus'];
    if hf and hf.stop then hf.stop(id, first); end
end

function M.nextChannel()
    local list = {};
    for _, ch in ipairs(channels.speakable) do
        if ch ~= 'tell' or #C.names > 0 then list[#list + 1] = ch; end
    end
    if #list == 0 then return; end
    local at = 0;
    for i, ch in ipairs(list) do if ch == C.state.channel then at = i; end end
    local ch = list[at % #list + 1];
    if ch == 'tell' then
        C.state.channel, C.state.target = 'tell', C.names[1];
    else
        C.state.channel = ch;
        S.channel = ch;
        save();
    end
end

local function pickChannel()
    local hf = package.loaded['modules.pad.hudfocus'];
    if hf and hf.clicking and hf.clicking() then M.nextChannel(); else imgui.OpenPopup('##xihq_chpick'); end
end

local function channelPicker()
    local np = look.pushMenu('##xihq_chpick');
    if imgui.BeginPopup('##xihq_chpick') then
        for _, ch in ipairs(channels.speakable) do
            local c = channels.info[ch].color;
            imgui.PushStyleColor(ImGuiCol_Text, { c[1], c[2], c[3], 1 });
            if ch == 'tell' then
                if imgui.BeginMenu('Tell') then
                    imgui.PopStyleColor();
                    if #C.names == 0 then imgui.TextDisabled('Type /t Name'); end
                    for n = 1, math.min(#C.names, 12) do
                        if imgui.MenuItem(C.names[n]) then
                            C.state.channel, C.state.target = 'tell', C.names[n];
                        end
                    end
                    imgui.EndMenu();
                    imgui.PushStyleColor(ImGuiCol_Text, { 1, 1, 1, 1 });
                end
            elseif imgui.MenuItem(channels.info[ch].label) then
                C.state.channel = ch;
                S.channel = ch;
                save();
            end
            imgui.PopStyleColor();
        end
        imgui.EndPopup();
    end
    look.popMenu(np);
end

-- What the empty input line says.
local function hint()
    if C.typing then return ''; end
    if S.open_enter then return 'Enter to chat'; end
    if S.open_space or M.spaceFree() then return 'Space to chat'; end
    if S.open_slash then return '/ to type a command'; end
    return '';
end

-- Typed text shows in its channel's colour: the line's channel, or the one a /p, /l, /t ... before it sends to
-- (another command: plain).
local LABEL_COLOR = { 0.95, 0.88, 0.66 };   -- the channel's name over the line: XIV's pale gold
function M.typedColor(text)
    local ch = C.state.channel;
    local head = (text or ''):match('^(/%S+)');
    if head then
        local lower = head:lower();
        ch = compose.aliases[lower] or ((lower == '/r' or lower == '/reply') and 'tell') or nil;
        if not ch then return { 0.93, 0.91, 0.86 }; end
    end
    local c = (S.colors and S.colors[ch]) or (channels.info[ch] or channels.info.say).color;
    return { c[1], c[2], c[3] };
end

---Keeps the next item out of ImGui's Tab focusing (and navigation): what was pushed ('flag', 'tab', 'focus'), or
---nil when this ImGui has none of them. The caller pops it.
function M.noTabStop()
    -- (NoTabStop alone: NoNav would keep SetKeyboardFocusHere from the line too, which goes by navigation in 1.92)
    if rawget(_G, 'ImGuiItemFlags_NoTabStop') ~= nil and imgui.PushItemFlag and imgui.PopItemFlag
        and pcall(imgui.PushItemFlag, ImGuiItemFlags_NoTabStop, true) then
        return 'flag';
    end
    if imgui.PushTabStop and pcall(imgui.PushTabStop, false) then return 'tab'; end
    if imgui.PushAllowKeyboardFocus and pcall(imgui.PushAllowKeyboardFocus, false) then return 'focus'; end
    return nil;
end

-- The input line itself, in the box given.
local function drawInputLine(x0, y0, x1, y1)
    local fh = tonumber(imgui.GetFrameHeight()) or (y1 - y0);
    imgui.SetCursorScreenPos({ x0, y0 + math.floor((y1 - y0 - fh) / 2) });
    imgui.SetNextItemWidth(x1 - x0);

    C.focusing = C.openWith ~= nil;
    if C.openWith then
        imgui.SetKeyboardFocusHere(0);
        C.setText = C.openWith;
        C.openWith = nil;
        C.histPos = 0;
        C.opening = 5;     -- the line takes the keyboard a frame or two later; keep the game off it meanwhile
        dbg('focusing the input line');
    end
    local flags = bit.bor(ImGuiInputTextFlags_EnterReturnsTrue, ImGuiInputTextFlags_CallbackHistory,
        ImGuiInputTextFlags_CallbackCompletion, ImGuiInputTextFlags_CallbackAlways);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0, 0, 0, 0 });
    imgui.PushStyleColor(ImGuiCol_FrameBgHovered, { 0, 0, 0, 0 });
    imgui.PushStyleColor(ImGuiCol_FrameBgActive, { 0, 0, 0, 0 });
    imgui.PushStyleColor(ImGuiCol_TextSelectedBg, { 1.00, 0.82, 0.45, 0.35 });
    local tc = M.typedColor(lineText());
    imgui.PushStyleColor(ImGuiCol_Text, { tc[1], tc[2], tc[3], 1 });
    local caret = ImGuiCol_InputTextCursor ~= nil;   -- (newer ImGui: the caret has its own colour)
    if caret then imgui.PushStyleColor(ImGuiCol_InputTextCursor, { tc[1], tc[2], tc[3], 1 }); end
    -- Enter keeps the line active (only for this widget): while it is active Ashita keeps every key from the
    -- game, so the game never sees the Enter that sent a line. It is closed below once Enter is let go.
    local io = imgui.GetIO();
    local keep = io.ConfigInputTextEnterKeepActive;
    pcall(function () io.ConfigInputTextEnterKeepActive = true; end);
    -- Closed, it is no stop for ImGui's own Tab focusing: Tab with the window focused would give the line the
    -- keyboard (Tab targets). Only while closed and not being opened: XIHQ's own focusing (SetKeyboardFocusHere)
    -- and the typing go as before. ImGui 1.92 (Ashita's): an item flag; older: PushTabStop / PushAllowKeyboardFocus.
    local idle = not C.typing and C.opening == nil and not C.focusing;
    local stop = idle and M.noTabStop() or nil;
    -- symbols or Japanese in the line that the chat font lacks: the whole line in the fallback that has them
    -- (a text box takes one font; the log's lines draw each run in its own, modules/ui/fontfallback)
    local fbFont = require('modules.ui.fontfallback').pick(C.input[1]);
    local fbPushed = fbFont ~= nil and pcall(imgui.PushFont, fbFont, imgui.GetFontSize());
    local okIn, entered = pcall(imgui.InputTextWithHint, '##xihq_input' .. C.inputGen, hint(), C.input, 256, flags,
        inputCallback);
    if fbPushed then imgui.PopFont(); end
    if stop == 'flag' then imgui.PopItemFlag(); elseif stop == 'tab' then imgui.PopTabStop();
    elseif stop == 'focus' then imgui.PopAllowKeyboardFocus(); end
    if not okIn then
        pcall(function () io.ConfigInputTextEnterKeepActive = keep; end);
        imgui.PopStyleColor(caret and 6 or 5);
        error(entered, 0);
    end
    -- (the buffer comes back NUL-padded: read as it, the padding was "cleaned" every frame, which put the line
    -- back to what it opened with, "/", over whatever was typed)
    C.input[1] = M.bufText(C.input[1]);
    pcall(function () io.ConfigInputTextEnterKeepActive = keep; end);
    imgui.PopStyleColor(caret and 6 or 5);
    local was = C.typing;
    C.typing = imgui.IsItemActive();
    -- active with Tab down, though XIHQ didn't open it and it wasn't clicked: ImGui's own Tab focusing took it.
    -- Dropped: Tab is the game's (it targets).
    if C.typing and not was and C.opening == nil and down(0x09) and not imgui.IsMouseDown(0) then
        C.typing = false;
        C.inputGen = C.inputGen + 1;
        dbg('input line taken by ImGui\'s focus (not opened by XIHQ, not clicked): dropped');
    end
    if imgui.IsItemHovered() and imgui.IsMouseClicked(1) then imgui.OpenPopup('##xihq_inctx'); end
    if C.typing then cleanInput(); end
    if debug.on and C.input[1] ~= C.lastLogged then C.lastLogged = C.input[1]; dbg('input: %q', tostring(C.input[1])); end

    -- Sent and waiting for Enter (and Esc) to be let go: then close the line by giving it a new id (ImGui
    -- drops an active widget that wasn't drawn). Two seconds at most, in case a key state is missed.
    if C.closeAt and C.typing then
        if not (down(VK_RETURN) or down(0x1B)) or now() > C.closeAt then
            C.closeAt = nil;
            C.inputGen = C.inputGen + 1;
            dbg('Enter let go: closing the input line');
        end
    elseif C.closeAt then
        C.closeAt = nil;
    end
    if C.typing then
        C.opening = nil;
    elseif C.opening then
        C.opening = C.opening - 1;
        if C.opening <= 0 then C.opening = nil; inputClosed(); end
    end
    if was ~= C.typing and debug.on then
        -- what else had the keyboard or the focus when it changed (a window, a menu of XIHQ's, the game's)
        local okF, focused = pcall(imgui.IsWindowFocused, ImGuiFocusedFlags_RootAndChildWindows);
        local okW, wio = pcall(imgui.GetIO);
        local okM, menu = pcall(gamestate.menu);
        dbg('input line %s (window focused %s, text wanted %s, game menu %q, game line %s, text %q)',
            C.typing and 'active' or 'inactive', tostring(okF and focused), tostring(okW and wio and wio.WantTextInput),
            tostring(okM and menu), tostring(M.gameInputOpen()), tostring(C.input[1]));
    end
    if was and not C.typing then inputClosed(); end
    -- Enter with the phrase list open picks from it instead of sending
    if entered and atRows() then
        local text, cur = atPick();
        if text then C.input[1], C.setText, C.setCursor = text, text, cur; end
        entered = false;
    end
    if entered then
        dbg('entered: sending');
        local text = C.input[1];
        C.input[1] = '';
        C.setText = '';
        C.complete = nil;
        send(text);
        if not S.stay_open then C.closeAt = now() + 2; end
    end

    -- Right-click the line: Paste (cleaned for the game), or clear it.
    local np = look.pushMenu('##xihq_inctx');
    if imgui.BeginPopup('##xihq_inctx') then
        if imgui.MenuItem('Paste', 'Ctrl+V') then M.paste(); end
        if imgui.MenuItem('Clear', nil, false, (C.input[1] or '') ~= '') then
            C.input[1] = '';
            C.setText = '';
        end
        imgui.EndPopup();
    end
    look.popMenu(np);
end

-- The channel's name over the input line, the round chat-mode button and the line.
local function drawInput(dl, x0, x1, labelY, inY, k, px)
    local inH = ROW.input * k;
    local bs = math.floor(ROW.tabs * k * 0.92 + 0.5);   -- as big as the buttons after the tabs
    local chClick, _, chRight = look.round(dl, '##xihq_ch', 'bubble', x0, inY + (inH - bs) / 2, bs);
    if chClick then pickChannel(); elseif chRight then imgui.OpenPopup('##xihq_chpick'); end
    if imgui.IsItemHovered() then imgui.SetTooltip('Channel'); end

    local fx0 = x0 + bs + 3 * k;
    look.field(dl, fx0, inY, x1, inY + inH, k, C.typing);

    -- the channel's name, FFXIV's "Say" over the line's left end
    local label = channelLabel();
    local lpx = px * 1.22;
    local lw = look.measure(label, lpx, 'body');
    local lx, ly = fx0 + 26 * k, labelY + ROW.label * k - lpx * 1.05;
    imgui.SetCursorScreenPos({ lx, labelY });
    imgui.InvisibleButton('##xihq_chlabel', { math.max(1, lw), ROW.label * k });
    padStop('##xihq_chlabel');
    if imgui.IsItemClicked(0) then pickChannel(); elseif imgui.IsItemClicked(1) then imgui.OpenPopup('##xihq_chpick'); end
    look.text(dl, lx, ly, label, LABEL_COLOR, lpx, 'body', true);
    channelPicker();

    drawInputLine(fx0 + 6 * k, inY, x1 - 6 * k, inY + inH);
    atUpdate();
    drawPhrases(fx0 + 10 * k, labelY, math.min(x1 - fx0 - 10 * k, 420 * k),
        (C.lastBox and C.lastBox.y or 0) + ROW.pad * k, k);
end

---Whether another tab can be added (and why not).
function M.canAddTab()
    local n = C.store and #C.store.tabs or 0;
    if n >= MAX_TABS then
        return false, 'Tab limit reached';
    end
    return true;
end

-- A tab being dragged: a see-through copy at the mouse while still in the strip; a tab's window over the strip,
-- the strip lit and the tab's place at its end shown. Over every window (a window being dragged covers the strip).
local function drawDrag(x0, y0, endX, x1, h, k, tpx, measure)
    local fg = imgui.GetForegroundDrawList and imgui.GetForegroundDrawList();
    if not fg then return; end
    local g, d = C.ghost, C.dropTab;
    if g and g.tab and not g.tab.win then
        local mx, my = imgui.GetMousePos();
        local gx, gy = mx - g.w / 2, my - g.h / 2;
        look.ghost(fg, gx, gy, gx + g.w, gy + g.h, k);
        look.text(fg, gx + 18 * k, my - tpx * 0.55, g.tab.name, { 1, 1, 1 }, tpx, 'body', true);
    end
    if d and d.win then
        look.dropHot(fg, x0, y0, x1, y0 + h, k);
        local w = math.min(math.max(64 * k, measure(d.name) + 44 * k), math.max(24 * k, x1 - endX));
        look.ghost(fg, endX, y0 + 3 * k, endX + w, y0 + h - 3 * k, k);
        look.text(fg, endX + 18 * k, y0 + h / 2 - tpx * 0.55, d.name, { 1, 1, 1 }, tpx, 'body', true);
    end
end
M.drawDrag = drawDrag;

-- The tabs in one bar, then +, settings and hide. Returns nothing; switching tabs happens here.
-- (drawTabs: points handed to ImGui, kept: it copies them; the tabs' colours, made once)
local TAB_AT, TAB_SIZE = { 0, 0 }, { 0, 0 };
local PIP_TELL, PIP_NEW = { 1.0, 0.56, 0.82 }, { 1.0, 0.62, 0.20 };
local TAB_LIT, TAB_TELL, TAB_DIM = { 1, 1, 1 }, { 1.0, 0.70, 0.88 }, { 0.80, 0.80, 0.78 };

local function drawTabs(dl, x0, y0, x1, k, px)
    local tabs = C.store.tabs;
    local h = ROW.tabs * k;
    local bs = math.floor(h * 0.92 + 0.5);
    local gap = 3 * k;
    local buttonsW = (bs + gap) * 3;
    local tpx = px * 1.12;
    local lead, tail = h * 0.30, h * 0.90;   -- the bar's ends: the round end, and room after the last tab

    -- Each tab as wide as its name, as FFXIV's are; short of room, the widest give way first and their
    -- names end in dots (the whole name shows when hovered). The name sits from 18k to 6k before the end.
    local function measure(t) return look.measure(t, tpx, 'body'); end
    local dots = (look.xiv and xivfont.measure('\226\128\166', tpx, 'body')) and '\226\128\166' or '...';
    local natural = {};
    local shown = {};   -- the tabs in the bar (not the ones in windows of their own), by their place in tabs
    for n, tab in ipairs(tabs) do if not tab.win then shown[#shown + 1] = n; end end
    for j, n in ipairs(shown) do natural[j] = math.max(64 * k, measure(tabs[n].name) + 44 * k); end
    local room = (x1 - x0) - buttonsW - gap - lead - tail;
    local widths = layout.tabWidths(natural, room, 24 * k + measure('Wi' .. dots));
    local total = 0;
    for _, w in ipairs(widths) do total = total + w; end
    local barX1 = x0 + lead + total + tail;
    look.bar(dl, x0, y0, barX1, y0 + h, k);
    local br = C.barRect or {};   -- (kept from frame to frame)
    br[1], br[2], br[3], br[4] = x0, y0, x1, y0 + h;
    C.barRect = br;

    local x = x0 + lead;
    local cy = y0 + h / 2;
    for j, n in ipairs(shown) do
        local tab = tabs[n];
        local w = widths[j];
        TAB_AT[1], TAB_AT[2], TAB_SIZE[1], TAB_SIZE[2] = x, y0, math.max(1, w), h;
        imgui.SetCursorScreenPos(TAB_AT);
        imgui.InvisibleButton('##xihq_tab' .. n, TAB_SIZE);
        padStop('##xihq_tab' .. n, tab.active == true);   -- (Select starts on the tab shown)
        local hover = imgui.IsItemHovered();
        if imgui.IsItemClicked(0) and not tab.active then C.store:setActive(tab); end
        if imgui.IsItemClicked(1) then imgui.OpenPopup('##tabctx' .. n); end
        -- dragging the first tab moves the whole window; dragging another out of the bar gives it a window of
        -- its own, which follows the mouse until let go
        if imgui.IsItemActive() and C.lastBox then
            if j == 1 then
                dragMove(C, k);
            else
                local mx, my = imgui.GetMousePos();
                if not C.pullFrom then C.pullFrom = { mx = mx, my = my }; end
                local moved = math.abs(mx - C.pullFrom.mx) + math.abs(my - C.pullFrom.my) > 4 * k;
                if moved then C.ghost = { tab = tab, w = w, h = h }; end
                local r, m = C.barRect, 6 * k;   -- moved, and a few px off the strip: out
                if moved and (my < r[2] - m or my > r[4] + m or mx < r[1] - m or mx > r[3] + m) then
                    local b = C.lastBox;
                    local ww, wh = math.floor(b.w * 0.8), math.floor(b.h * 0.6);
                    local dx, dy = 40 * k, wh - (ROW.tabs + ROW.pad) / 2 * k;
                    if M.splitTab(tab, { x = mx - dx, y = my - dy, w = ww, h = wh }) then
                        C.pull = { tab = tab, dx = dx, dy = dy };
                    end
                    C.pullFrom, C.ghost = nil, nil;
                end
            end
        end
        if hover then
            look.tabHover(dl, x + 2 * k, y0 + 3 * k, x + w - 2 * k, y0 + h - 3 * k, imgui.IsMouseDown(0));
        elseif tab.active then
            look.tabActive(dl, x + 2 * k, y0 + 3 * k, x + w - 2 * k, y0 + h - 3 * k);
        end
        -- the pip: gold by the tab in view; pink for a new tell, orange for new lines
        local pr = 3.2 * k;
        if tab.active then
            look.pip(dl, x + 11 * k, cy, pr, nil);
        elseif tab.unreadTell then
            look.pip(dl, x + 11 * k, cy, pr, PIP_TELL);
        elseif (tab.unread or 0) > 0 then
            look.pip(dl, x + 11 * k, cy, pr, PIP_NEW);
        end
        local col = tab.active and TAB_LIT or (tab.unreadTell and TAB_TELL or TAB_DIM);
        local label, cut = layout.ellipsize(tab.name, w - 24 * k, measure, dots);
        local tw = measure(label);
        local lx = x + 18 * k + math.max(0, (w - 24 * k - tw) / 2);
        TAB_AT[1], TAB_AT[2], TAB_SIZE[1], TAB_SIZE[2] = x + 16 * k, y0, x + w - 2 * k, y0 + h;
        imgui.PushClipRect(TAB_AT, TAB_SIZE, true);
        look.text(dl, lx, cy - tpx * 0.55, label, col, tpx, 'body', true);
        imgui.PopClipRect();
        if hover then
            local tip = cut and tab.name or nil;
            if (tab.unread or 0) > 0 and not tab.active then
                local new = ('%d new line%s'):fmt(tab.unread, tab.unread == 1 and '' or 's');
                tip = tip and (tip .. ': ' .. new) or new;
            end
            if tip then imgui.SetTooltip(tip); end
        end
        x = x + w;
        look.sep(dl, x, y0 + h * 0.18, y0 + h * 0.82, k);
        local np = look.pushMenu(TABCTX[n]);
        local okM, errM = pcall(tabMenu, n, tab);
        look.popMenu(np);
        if not okM then error(errM, 0); end
    end

    if not imgui.IsMouseDown(0) then C.moving, C.pullFrom, C.ghost, C.dropTab = nil, nil, nil, nil; end
    drawDrag(x0, y0, x0 + lead + total, x1, h, k, tpx, measure);

    -- +, settings, hide the log
    local bx, by = barX1 + gap * 2, y0 + (h - bs) / 2;
    local canAdd, full = M.canAddTab();
    if look.round(dl, '##xihq_addtab', 'plus', bx, by, bs, not canAdd and 'off' or nil) and canAdd then
        C.store:addTab({ name = 'New', channels = { 'say', 'party' } });
        C.store:setActive(tabs[#tabs]);
        saveTabs();
    end
    if imgui.IsItemHovered() then
        imgui.SetTooltip(canAdd and 'New tab' or full);
    end
    bx = bx + bs + gap;
    if look.round(dl, '##xihq_chatcfg', 'gear', bx, by, bs) and M.openSettings then M.openSettings('chat'); end
    if imgui.IsItemHovered() then imgui.SetTooltip('Chat settings'); end
    bx = bx + bs + gap;
    if look.round(dl, '##xihq_hidelog', 'close', bx, by, bs, S.log_hidden) then M.setLogHidden(not S.log_hidden); end
    if imgui.IsItemHovered() then imgui.SetTooltip(S.log_hidden and 'Show the log' or 'Hide the log'); end
    barMove('##xihq_barmove', k, C, x0, y0, x1, y0 + h);
end

-- The height under the log: the channel's name, the input line and the tabs.
local function footH(k) return (ROW.label + ROW.input + ROW.gap + ROW.tabs + ROW.pad / 2) * k; end
M.footH = footH;

---Hides or shows the log, keeping the bottom of the window where it is.
function M.setLogHidden(hide)
    if (S.log_hidden == true) == hide then return; end
    S.log_hidden = hide;
    C.resize = hide and 'hide' or 'show';
    save();
end

---The window's size factor: XIHQ's base size times the chat's own size from HUD Layout, or the default size
---(wm.chatSize); the screen when it grows with it, if XIHQ's windows can't say.
function M.sizeFactor(scale)
    local wm = package.loaded['modules.ui.wm'];
    if type(wm) == 'table' and wm.chatSize then
        local ok, f = pcall(wm.chatSize, scale, S.auto_scale);
        if ok and type(f) == 'number' and f > 0 then return f; end
    end
    return S.auto_scale and scale or 1;
end

---The window's box as last drawn ({ x, y, w, h }; nil before), for HUD Layout.
function M.box() return C.lastBox; end

-- The window's default size at size factor 1 (1080p, 100%), about XIV's own chat log: a quarter of the screen's
-- width, eight or so lines over the input line and tabs. It grows with the size factor (1440p, 4K). Its home:
-- the bottom-left, 1% in from the left edge and 1% up from the bottom.
M.DEFAULT_W, M.DEFAULT_H, M.HOME_X, M.HOME_Y = 480, 240, 0.01, 0.99;

---The default box at size factor f on a sw x sh screen: { x, y, w, h }.
function M.defaultBox(f, sw, sh)
    f = (type(f) == 'number' and f > 0) and f or 1;
    local w, h = math.floor(M.DEFAULT_W * f + 0.5), math.floor(M.DEFAULT_H * f + 0.5);
    w, h = math.min(w, math.floor(sw)), math.min(h, math.floor(sh));
    local x = math.floor(sw * M.HOME_X + 0.5);
    local y = math.max(0, math.floor(sh * M.HOME_Y + 0.5) - h);
    return { x = x, y = y, w = w, h = h };
end

---A box made to fit a sw x sh screen: no bigger than it, and all on it. A new table, whole pixels.
function M.fitBox(b, sw, sh)
    local w, h = math.min(math.floor(b.w + 0.5), math.floor(sw)), math.min(math.floor(b.h + 0.5), math.floor(sh));
    local x = math.max(0, math.min(math.floor(b.x + 0.5), math.floor(sw) - w));
    local y = math.max(0, math.min(math.floor(b.y + 0.5), math.floor(sh) - h));
    return { x = x, y = y, w = w, h = h };
end

local function differs(a, b)
    return math.abs(a.x - b.x) > 0.5 or math.abs(a.y - b.y) > 0.5 or math.abs(a.w - b.w) > 0.5 or math.abs(a.h - b.h) > 0.5;
end

-- One axis of a box kept where it is anchored when the screen changes, as XIHQ's windows are (modules/ui/wm):
-- in the left third its left edge stays, in the right third its gap to the right edge, in the middle its centre.
local function anchorAxis(p0, w0, n0, w1, n1)
    local c = p0 + w0 / 2;
    if c < n0 / 3 then return p0; end
    if c > n0 * 2 / 3 then return n1 - (n0 - (p0 + w0)) - w1; end
    return c * n1 / n0 - w1 / 2;
end

---Box b, from a w0 x h0 screen at size factor f0, for a sw x sh screen at f: resized with the size factor, kept by
---its anchor, and fitted.
function M.moveBox(b, w0, h0, f0, sw, sh, f)
    local r = (f0 and f0 > 0 and f and f > 0) and f / f0 or 1;
    local w, h = b.w * r, b.h * r;
    local x, y = b.x, b.y;
    if w0 and h0 and w0 > 0 and h0 > 0 then
        x, y = anchorAxis(b.x, b.w, w0, w, sw), anchorAxis(b.y, b.h, h0, h, sh);
    end
    return M.fitBox({ x = x, y = y, w = w, h = h }, sw, sh);
end

-- The window's place is kept per character in its settings (S.box: x, y, w, h and the screen and size factor
-- it was at), not left to ImGui's imgui.ini, which every character and both of the launcher's clients share:
-- a character on a smaller screen got another's place, below the bottom of its own.

---Where the window must go this frame (a box; nil: where it is): the first frame for a character (its own
---place, moved to this screen; a new character's: the default box), a change of screen (kept by its anchor),
---and once let go, back on the screen if any of it is off.
function M.placeFor(f, sw, sh)
    if not (sw and sh and sw > 0 and sh > 0) then return nil; end
    local was = C.screen;
    C.screen = { sw, sh };
    if not C.placed then
        C.placed = true;
        local b = S and rawget(S, 'box');
        if type(b) == 'table' and tonumber(b.x) and tonumber(b.y) and tonumber(b.w) and tonumber(b.h) then
            return M.moveBox(b, tonumber(b.sw), tonumber(b.sh), tonumber(b.f), sw, sh, f);
        end
        if C.fresh then return M.defaultBox(f, sw, sh); end
        C.fromIni = true;   -- from before XIHQ kept it: ImGui's place, looked at once drawn (below)
        return nil;
    end
    local b = C.lastBox;
    if not b then return nil; end
    if C.fromIni then
        C.fromIni = nil;
        -- ImGui's place all on this screen: this character's own (kept). Any of it off: another client's, on a
        -- bigger screen (the second client's window): the default box for this one.
        if differs(M.fitBox(b, sw, sh), b) then return M.defaultBox(f, sw, sh); end
    end
    local sb = C.setBox;   -- one already asked for (a size change, HUD Layout): moved from there
    if was and (was[1] ~= sw or was[2] ~= sh) then
        local src = sb and { x = sb.x, y = sb.y, w = sb.w or b.w, h = sb.h or b.h } or b;
        return M.moveBox(src, was[1], was[2], nil, sw, sh, nil);
    end
    if sb or imgui.IsMouseDown(0) then return nil; end
    local nb = M.fitBox(b, sw, sh);
    if differs(nb, b) then return nb; end
    return nil;
end

---After drawing: the window's place kept in the settings once it has settled (let go, nothing pending).
function M.keepPlace(f, sw, sh)
    local b = C.lastBox;
    if not (S and b and C.placed) or C.fromIni or C.setBox or C.resize or imgui.IsMouseDown(0) then return false; end
    local kept = rawget(S, 'box');
    local now = { x = math.floor(b.x + 0.5), y = math.floor(b.y + 0.5), w = math.floor(b.w + 0.5),
        h = math.floor(b.h + 0.5) };
    if type(kept) == 'table' and tonumber(kept.x) and not differs(now, {
        x = tonumber(kept.x), y = tonumber(kept.y), w = tonumber(kept.w) or 0, h = tonumber(kept.h) or 0 })
        and kept.sw == sw and kept.sh == sh then
        return false;
    end
    S.box = { x = now.x, y = now.y, w = now.w, h = now.h, sw = sw, sh = sh, f = f };
    if save then pcall(save); end
    return true;
end

---Back to the default size and place (the settings' Default). The log shows again at that size later too.
function M.resetBox()
    local io = imgui.GetIO();
    local f = C.lastF or M.sizeFactor(1);
    C.setBox = M.defaultBox(f, io.DisplaySize.x, io.DisplaySize.y);
    if S then S.log_height = nil; if save then pcall(save); end end
    return C.setBox;
end

-- A split tab's one tab, under its log: drag it to move the window, drop it on the log's tabs to put it back,
-- right-click it for its menu.
local function splitTabBar(dl, n, tab, x0, y0, x1, k, px, ws)
    local h = ROW.tabs * k;
    local tpx = px * 1.12;
    local function measure(t) return look.measure(t, tpx, 'body'); end
    local dots = (look.xiv and xivfont.measure('\226\128\166', tpx, 'body')) and '\226\128\166' or '...';
    local lead, tail = h * 0.30, h * 0.60;
    local w = math.max(24 * k, math.min(measure(tab.name) + 30 * k, x1 - x0 - lead - tail));
    look.bar(dl, x0, y0, x0 + lead + w + tail, y0 + h, k);
    local x, cy = x0 + lead, y0 + h / 2;
    imgui.SetCursorScreenPos({ x, y0 });
    imgui.InvisibleButton('##xihq_stab', { math.max(1, w), h });
    padStop('##xihq_stab');
    local hover = imgui.IsItemHovered();
    if imgui.IsItemClicked(1) then imgui.OpenPopup('##tabctx' .. n); end
    if imgui.IsItemActive() and ws.lastBox then dragMove(ws, k); end
    if ws.moving and not imgui.IsMouseDown(0) then
        local dragged, blank = ws.moving.dragged, ws.moving.blank;
        ws.moving = nil;
        local mx, my = imgui.GetMousePos();
        if dragged and not blank and overBar(mx, my) then M.mergeTab(tab); end
    end
    if hover then look.tabHover(dl, x + 2 * k, y0 + 3 * k, x + w - 2 * k, y0 + h - 3 * k, imgui.IsMouseDown(0)); end
    look.pip(dl, x + 11 * k, cy, 3.2 * k, nil);
    local label, cut = layout.ellipsize(tab.name, w - 24 * k, measure, dots);
    imgui.PushClipRect({ x + 16 * k, y0 }, { x + w - 2 * k, y0 + h }, true);
    look.text(dl, x + 18 * k, cy - tpx * 0.55, label, WHITE3, tpx, 'body', true);
    imgui.PopClipRect();
    if hover and not ws.moving then
        local tip = 'Drag onto the log\'s tabs to merge.';
        imgui.SetTooltip(cut and (tab.name .. '\n' .. tip) or tip);
    end
    local np = look.pushMenu(TABCTX[n]);
    local okM, errM = pcall(tabMenu, n, tab);
    look.popMenu(np);
    if not okM then error(errM, 0); end
    barMove('##xihq_sbarmove', k, ws, x0, y0, x1, y0 + h);
end

-- A split tab's window: its log, scrollbar and corner arrow, and its tab under them.
local function drawSplit(n, tab, fontSize, k, sw, sh, flags)
    tab.ws = tab.ws or {};
    local ws = tab.ws;
    local pad = ROW.pad * k;
    ws.limits = { minW = 160 * k, minH = (ROW.tabs + ROW.gap + ROW.pad) * k + 60 * k, sw = sw, sh = sh };
    if not ws.placed then
        local b = tab.win;
        local w = math.max(ws.limits.minW, math.min(b.w, sw));
        local h = math.max(ws.limits.minH, math.min(b.h, sh));
        imgui.SetNextWindowPos({ math.max(0, math.min(b.x, sw - w)), math.max(0, math.min(b.y, sh - h)) }, ImGuiCond_Always);
        imgui.SetNextWindowSize({ w, h }, ImGuiCond_Always);
        ws.placed = true;
    elseif ws.lastBox and not ws.setBox and not imgui.IsMouseDown(0) then
        local nb = M.fitBox(ws.lastBox, sw, sh);
        if differs(nb, ws.lastBox) then ws.setBox = nb; end
    end
    if ws.setBox then
        local b = ws.setBox;
        imgui.SetNextWindowPos({ b.x, b.y }, ImGuiCond_Always);
        if b.w then imgui.SetNextWindowSize({ b.w, b.h }, ImGuiCond_Always); end
        ws.setBox = nil;
    end
    imgui.SetNextWindowSizeConstraints({ ws.limits.minW, ws.limits.minH }, { sw, sh });
    local ok, err = true, nil;
    local hf = package.loaded['modules.pad.hudfocus'];
    if hf then hf.drawing = 'chat'; end   -- (its stops are the HUD's: the pad's Select)
    if imgui.Begin(('XIHQ chat %d###xihq_split%d'):format(uid(tab), uid(tab)), { true }, flags) then
        ok, err = pcall(function ()
            ws.hovered = imgui.IsWindowHovered(ImGuiHoveredFlags_ChildWindows);
            local x, y = imgui.GetWindowPos();
            local w, h = imgui.GetWindowSize();
            ws.lastBox = { x = x, y = y, w = w, h = h };
            local dl = imgui.GetWindowDrawList();
            local tabsY = y + h - ROW.tabs * k - pad / 2;
            local logY1 = tabsY - ROW.gap * k;
            look.shadow(dl, x, y, x + w, logY1, k, C.alpha);
            imgui.PushStyleColor(ImGuiCol_ChildBg, { 0, 0, 0, 0 });
            imgui.SetCursorScreenPos({ x + pad * 1.6, y + pad });
            if tab.scrollTo then
                pcall(imgui.SetNextWindowScroll, { -1, tab.scrollTo });
                tab.scrollTo = nil;
            end
            local logFlags = bit.bor(ImGuiWindowFlags_NoScrollbar or 0, ImGuiWindowFlags_NoMove or 0);
            if imgui.BeginChild('##xihq_log', { w - pad * 3.2, math.max(1, logY1 - y - pad) }, 0, logFlags) then
                drawLog(tab, fontSize, k, ws);
            end
            imgui.EndChild();
            imgui.PopStyleColor();
            drawScrollbar(dl, tab, x + pad * 0.85, y + pad + 2 * k, logY1 - 4 * k, k, ws);
            growArrow(k, ws, x + w, y);
            splitTabBar(dl, n, tab, x + pad * 0.4, tabsY, x + w - pad * 0.4, k, fontSize, ws);
        end);
    end
    imgui.End();
    if hf then hf.drawing = nil; end
    -- moved or resized and let go: saved
    local b = ws.lastBox;
    if ok and b and tab.win and not imgui.IsMouseDown(0) then
        local box, was = Store.winBox(b), tab.win;
        if box and (box.x ~= was.x or box.y ~= was.y or box.w ~= was.w or box.h ~= was.h) then
            tab.win = box;
            saveTabs();
        end
    end
    if not ok then error(err, 0); end
end

-- Every split tab's window. A tab just pulled out of the bar follows the mouse until let go (over the bar: back
-- in it).
local function drawSplits(fontSize, k, sw, sh, flags, f)
    -- XIHQ's sizes changed (M.sizeFactor): each window grows or shrinks with them, its bottom-left kept
    if f and C.splitF and math.abs(f - C.splitF) > 1e-6 then
        local r = f / C.splitF;
        for _, tab in ipairs(C.store.tabs) do
            if tab.win then
                tab.ws = tab.ws or {};
                local b = tab.ws.lastBox or tab.win;
                tab.ws.setBox = { x = b.x, y = b.y + b.h - b.h * r, w = b.w * r, h = b.h * r };
            end
        end
    end
    C.splitF = f;
    -- a tab's window dragged by its tab (or pulled out of the strip) with the mouse over the strip
    C.dropTab = nil;
    if imgui.IsMouseDown(0) then
        local mx, my = imgui.GetMousePos();
        if overBar(mx, my) then
            if C.pull and C.pull.tab.win then C.dropTab = C.pull.tab; end
            for _, tab in ipairs(C.store.tabs) do
                local m = tab.win and tab.ws and tab.ws.moving;
                if m and m.dragged and not m.blank then C.dropTab = tab; end
            end
        end
    end
    local p = C.pull;
    if p then
        local mx, my = imgui.GetMousePos();
        if not p.tab.win then
            C.pull = nil;
        elseif imgui.IsMouseDown(0) then
            p.tab.ws = p.tab.ws or {};
            p.tab.ws.setBox = { x = mx - p.dx, y = my - p.dy };
        else
            C.pull = nil;
            if overBar(mx, my) then M.mergeTab(p.tab); end
        end
    end
    local hovered = false;
    local list = {};
    for n, tab in ipairs(C.store.tabs) do if tab.win then list[#list + 1] = { n, tab }; end end
    for _, e in ipairs(list) do
        drawSplit(e[1], e[2], fontSize, k, sw, sh, flags);
        hovered = hovered or (e[2].ws ~= nil and e[2].ws.hovered == true);
    end
    C.splitHovered = hovered;
end

---d3d_present: draws the window.
function M.draw(scale)
    -- up through a zone change too (the loading screen), when the character is between zones
    if not M.shown() then M.letGo(); return; end
    -- Over the world like the HUD: its colours stay readable on any theme (put back after drawing).
    local hud = theme.forHud ~= nil and pcall(theme.forHud, true);
    look.frame();

    local f = M.sizeFactor(scale);
    local fontSize = math.floor(S.font_size * f + 0.5);
    local k = fontSize / 15;
    -- XIHQ's sizes changed (base size, default size, its size in HUD Layout): the window grows or shrinks with
    -- them, its bottom-left kept (or where HUD Layout put it)
    if C.lastF and C.lastBox and math.abs(f - C.lastF) > 1e-6 then
        local b, r = C.lastBox, f / C.lastF;
        local nb = C.setBox or { x = b.x, y = b.y + b.h - b.h * r };
        if not nb.w then nb.w, nb.h = b.w * r, b.h * r; end
        C.setBox = nb;
    end
    C.lastF = f;
    local pushed = pcall(imgui.PushFont, C.font, fontSize);
    look.font, look.fontPx = C.font, fontSize;
    look.xiv = S.xiv_font ~= false and xivfont.ready;

    -- Background: full while in use, faded when idle.
    local t = now();
    local busy = C.typing or (t - C.lastLineAt) < S.fade_after or C.hovered or C.splitHovered;
    local target = busy and S.bg_alpha or S.idle_alpha;
    C.alpha = C.alpha or target;
    C.alpha = C.alpha + (target - C.alpha) * 0.15;

    local io = imgui.GetIO();
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;
    local foot = footH(k);
    local minH = S.log_hidden and foot or foot + 80 * k;
    local home = M.defaultBox(f, sw, sh);
    local fix = M.placeFor(f, sw, sh);
    if fix then C.setBox = fix; end
    imgui.SetNextWindowPos({ home.x, home.y }, ImGuiCond_FirstUseEver);
    imgui.SetNextWindowSize({ home.w, home.h }, ImGuiCond_FirstUseEver);
    -- hiding or showing the log: the window's bottom (the line and tabs) stays put
    if C.resize and C.lastBox then
        local b = C.lastBox;
        local h = C.resize == 'hide' and foot or math.max(foot + 80 * k, tonumber(S.log_height) or home.h);
        if C.resize == 'hide' then S.log_height = b.h; end
        imgui.SetNextWindowPos({ b.x, b.y + b.h - h }, ImGuiCond_Always);
        imgui.SetNextWindowSize({ b.w, h }, ImGuiCond_Always);
        C.resize = nil;
    end
    -- the corner arrow resizing (or expanding) the log, or a tab dragged to move the window
    C.limits = { minW = 260 * k, minH = foot + 80 * k, sw = sw, sh = sh };
    if C.setBox then
        local b = C.setBox;
        imgui.SetNextWindowPos({ b.x, b.y }, ImGuiCond_Always);
        if b.w then imgui.SetNextWindowSize({ b.w, b.h }, ImGuiCond_Always); end
        C.setBox = nil;
    end
    -- Ctrl+V while not typing (seen by the key handlers): open the line with the clipboard's text
    if C.pasteNow then
        C.pasteNow = nil;
        M.paste();
    end
    -- Ctrl+C with text selected in the log (the input line copies its own while typing)
    local ctrlC = ctrlOnly() and down(VK_C);
    if ctrlC and not C.ctrlCHeld and not C.typing and C.sel then M.copySelection(); end
    C.ctrlCHeld = ctrlC;
    if S.log_hidden then
        imgui.SetNextWindowSizeConstraints({ 260 * k, foot }, { sw, foot });
    else
        imgui.SetNextWindowSizeConstraints({ 260 * k, minH }, { sw, sh });
    end
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, 0);
    imgui.PushStyleColor(ImGuiCol_ResizeGrip, { 0, 0, 0, 0 });
    imgui.PushStyleColor(ImGuiCol_ResizeGripHovered, { 1, 0.84, 0.54, 0.35 });
    imgui.PushStyleColor(ImGuiCol_ResizeGripActive, { 1, 0.84, 0.54, 0.6 });

    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoCollapse,
        ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoScrollWithMouse, ImGuiWindowFlags_NoBackground);
    local okWin, errWin = true, nil;
    local hf = package.loaded['modules.pad.hudfocus'];
    if hf then hf.drawing = 'chat'; end   -- (its stops are the HUD's: the pad's Select)
    if imgui.Begin('XIHQ chat###xihq_chat', { true }, flags) then
        okWin, errWin = pcall(function ()
            C.hovered = imgui.IsWindowHovered(ImGuiHoveredFlags_ChildWindows);
            local x, y = imgui.GetWindowPos();
            local w, h = imgui.GetWindowSize();
            C.lastBox = { x = x, y = y, w = w, h = h };
            local dl = imgui.GetWindowDrawList();

            local pad = ROW.pad * k;
            local tabsY = y + h - ROW.tabs * k - pad / 2;
            local inY = tabsY - ROW.gap * k - ROW.input * k;
            local labelY = inY - ROW.label * k;

            local tabs = C.store.tabs;
            local active;
            for _, tab in ipairs(tabs) do if tab.active and not tab.win then active = tab; end end
            active = active or firstDocked();

            if not S.log_hidden then
                look.shadow(dl, x, y, x + w, inY + ROW.input * k * 0.5, k, C.alpha);
                -- The log has no background of its own: the shadow shows through.
                imgui.PushStyleColor(ImGuiCol_ChildBg, { 0, 0, 0, 0 });
                imgui.SetCursorScreenPos({ x + pad * 1.6, y + pad });
                -- the scrollbar or a drag past the log's edge asked for a scroll: it applies as the log begins
                if active and active.scrollTo then
                    pcall(imgui.SetNextWindowScroll, { -1, active.scrollTo });
                    active.scrollTo = nil;
                end
                -- No ImGui scrollbar (ours is drawn below), and dragging in the log selects text instead of
                -- moving the window.
                local logFlags = bit.bor(ImGuiWindowFlags_NoScrollbar or 0, ImGuiWindowFlags_NoMove or 0);
                if imgui.BeginChild('##xihq_log', { w - pad * 3.2, math.max(1, labelY - y - pad) }, 0, logFlags) then
                    if active then drawLog(active, fontSize, k); end
                end
                imgui.EndChild();
                imgui.PopStyleColor();
                drawScrollbar(dl, active, x + pad * 0.85, y + pad + 2 * k, labelY - 4 * k, k);
                growArrow(k, C, x + w, y);
            end

            drawInput(dl, x + pad * 0.4, x + w - pad * 0.4, labelY, inY, k, fontSize);
            drawTabs(dl, x + pad * 0.4, tabsY, x + w - pad * 0.4, k, fontSize);

            if C.notice and t < C.notice['until'] then
                imgui.SetTooltip(C.notice.text);
            end
        end);
    end
    imgui.End();
    if hf then hf.drawing = nil; end
    -- tabs in windows of their own
    local okS, errS = true, nil;
    if okWin then okS, errS = pcall(drawSplits, fontSize, k, sw, sh, flags, f); end
    if okWin then pcall(M.keepPlace, f, sw, sh); end
    imgui.PopStyleColor(3);
    imgui.PopStyleVar(2);
    if pushed then imgui.PopFont(); end
    look.fontPx = nil;
    if hud then pcall(theme.forHud, false); end
    if not okWin then error(errWin, 0); end
    if not okS then error(errS, 0); end
end

-- ---------------------------------------------------------------- set up

---Loads the chat font (once per file).
function M.loadFont()
    if C.fontFile == S.font_file then return; end
    C.fontFile = S.font_file;
    local fonts = require('modules.ui.fonts');   -- removed at unload
    if C.font then fonts.remove(C.font); end      -- the one chosen before
    C.font = nil;
    if S.font_file and S.font_file ~= '' and ashita.fs.exists(S.font_file) then
        local f = fonts.add(S.font_file, 32);
        if f then C.font = f; pcall(require('modules.ui.fontfallback').add, f); end
    end
end

-- Timestamps went to FFXIV's "[12:57]" once (settings from before keep any other format chosen).
local function migrate()
    if S.ts_ffxiv then return; end
    if S.ts_format == nil or S.ts_format == '%H:%M' then S.ts_format = '[%H:%M]'; end
    S.ts_ffxiv = true;
    if save then pcall(save); end
end

---Puts the window at box ({ x, y, w, h }) next frame: where it was under its old ImGui id (lib/rename).
function M.placeAt(box)
    if type(box) == 'table' and box.x and box.y then
        C.setBox = box;
        if box.w and box.h and S then S.log_height = nil; end
    end
end

function M.init(settings, saveFn)
    S, save = settings, saveFn;
    C.fresh, C.placed, C.fromIni = rawget(S, 'ts_ffxiv') == nil, nil, nil;   -- no settings yet: the default box
    migrate();
    C.store = Store.new(S.keep_lines);
    C.state.channel = S.channel or 'say';
    if not compose.speak[C.state.channel] or C.state.channel == 'tell' then C.state.channel = 'say'; end
    loadTabs();
    C.store:setActive(firstDocked());
    C.lastLineAt = now();
end

---Settings changed (character switch or reload).
function M.settingsChanged(settings)
    local was = S;
    S = settings;
    if S ~= was then C.fresh, C.placed, C.fromIni = rawget(S, 'ts_ffxiv') == nil, nil, nil; end   -- its own place
    migrate();
    C.sel = nil;
    C.colorCache = {};
    loadTabs();
    C.store:setActive(firstDocked());
    for _, line in ipairs(C.store.lines) do line.layKey = nil; end
end

---Called when layout settings change: forces every line to wrap again.
function M.relayout()
    C.sel = nil;   -- where a selection's ends sit changes with the timestamps
    C.colorCache = {};
    for _, line in ipairs(C.store.lines) do line.layKey = nil; end
    for _, tab in ipairs(C.store.tabs) do tab.rows = nil; end
end

function M.unload()
    if C.log then C.log:close(); C.log = nil; end
end

return M;
