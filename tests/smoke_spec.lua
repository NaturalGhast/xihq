-- Smoke test: loads the chat module with stand-ins for Ashita and ImGui and pushes lines, keys and
-- frames through it, to catch runtime errors (nil calls, wrong fields) before trying it in the game.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

-- ---------------------------------------------------------------- stand-ins
local T = function (t) return t; end
_G.T = T;
string.fmt = string.format;
function string:args() local o = {}; for w in self:gmatch('%S+') do o[#o + 1] = w; end return o; end
function string:any(...) for _, v in ipairs({ ... }) do if self:lower() == v:lower() then return true; end end return false; end
package.loaded['common'] = true;

local json = {
    encode = function (t)
        local parts = {};
        for _, tab in ipairs(t) do
            local chs = {};
            for _, c in ipairs(tab.channels) do chs[#chs + 1] = '"' .. c .. '"'; end
            parts[#parts + 1] = ('{"name":"%s","channels":[%s]}'):format(tab.name, table.concat(chs, ','));
        end
        return '[' .. table.concat(parts, ',') .. ']';
    end,
    decode = function () return nil; end,
};
package.loaded['json'] = json;

local sent = {};
local chatManager = {
    ParseAutoTranslate = function (_, s) return s; end,
    IsInputOpen = function () return 0; end,   -- Ashita returns a number
    QueueCommand = function (_, mode, cmd) sent[#sent + 1] = cmd; end,
};
local party = {
    GetMemberTargetIndex = function () return 1; end,
    GetMemberName = function (_, k) return k == 0 and 'Tester' or 'Pal' .. k; end,
    GetMemberIsActive = function (_, k) return k < 2 and 1 or 0; end,
};
_G.AshitaCore = {
    GetChatManager = function () return chatManager; end,
    GetMemoryManager = function () return { GetParty = function () return party; end }; end,
    GetInstallPath = function () return 'C:\\fake\\'; end,
};
_G.ashita = {
    memory = { find = function () return 0; end },
    fs = { exists = function () return false; end, create_dir = function () end },
};

-- ImGui: anything not listed returns false; draw calls are counted.
local drawn = { text = 0 };
local frame = { inputEntered = false, inputActive = false, typed = nil, scrollY = 0, maxY = 0 };
local imgui = setmetatable({
    GetIO = function () return { DisplaySize = { x = 3840, y = 2160 } }; end,
    Begin = function () return true; end,
    BeginChild = function () return true; end,
    BeginTabBar = function () return true; end,
    BeginTabItem = function (label) return label:find('###xihq_tab1', 1, true) ~= nil; end,
    GetContentRegionAvail = function () return 600, 300; end,
    GetTextLineHeight = function () return 20; end,
    GetFrameHeightWithSpacing = function () return 28; end,
    GetCursorScreenPos = function () return 10, 10; end,
    GetWindowPos = function () return 0, 0; end,
    GetWindowWidth = function () return 620; end,
    GetWindowHeight = function () return 320; end,
    GetMousePos = function () return 50, 30; end,
    GetScrollY = function () return frame.scrollY; end,
    GetScrollMaxY = function () return frame.maxY; end,
    CalcTextSize = function (t) return #t * 8, 20; end,
    GetColorU32 = function (c) return math.floor(c[1] * 255); end,
    GetWindowSize = function () return 620, 320; end,
    GetFrameHeight = function () return 24; end,
    GetWindowDrawList = function ()
        return setmetatable({ AddText = function () drawn.text = drawn.text + 1; end },
            { __index = function () return function () end; end });
    end,
    IsWindowHovered = function () return true; end,
    InputTextWithHint = function (_, _, buf, _, _, cb)
        if frame.typed then buf[1] = frame.typed; end
        if frame.histKey then                -- an arrow key pressed in the line
            cb({ EventFlag = ImGuiInputTextFlags_CallbackHistory, EventKey = frame.histKey, BufTextLen = #buf[1],
                DeleteChars = function () buf[1] = ''; end,
                InsertChars = function (_, _, t) buf[1] = t; end });
        end
        return frame.inputEntered;
    end,
    IsItemActive = function () return frame.inputActive; end,
    PushFont = function () end,
}, { __index = function () return function () return false; end; end });
package.loaded['imgui'] = imgui;
for _, k in ipairs({ 'ImGuiInputTextFlags_EnterReturnsTrue', 'ImGuiInputTextFlags_CallbackHistory',
        'ImGuiInputTextFlags_CallbackCompletion', 'ImGuiInputTextFlags_CallbackAlways', 'ImGuiKey_UpArrow',
        'ImGuiKey_DownArrow', 'ImGuiCol_Text', 'ImGuiCol_ChildBg', 'ImGuiCol_Button', 'ImGuiCol_ButtonHovered', 'ImGuiCol_ButtonActive', 'ImGuiCol_FrameBg', 'ImGuiCol_WindowBg', 'ImGuiCol_Border', 'ImGuiStyleVar_WindowRounding',
        'ImGuiStyleVar_WindowPadding', 'ImGuiWindowFlags_NoTitleBar', 'ImGuiWindowFlags_NoScrollbar',
        'ImGuiWindowFlags_NoCollapse', 'ImGuiWindowFlags_NoFocusOnAppearing', 'ImGuiWindowFlags_NoScrollWithMouse',
        'ImGuiHoveredFlags_ChildWindows', 'ImGuiTabBarFlags_FittingPolicyScroll', 'ImGuiTabItemFlags_SetSelected',
        'ImGuiTabItemFlags_Trailing', 'ImGuiCond_FirstUseEver', 'ImGuiWindowFlags_NoBackground',
        'ImGuiStyleVar_WindowBorderSize', 'ImGuiCol_ResizeGrip', 'ImGuiCol_ResizeGripHovered', 'ImGuiCol_ResizeGripActive',
        'ImGuiCol_FrameBgHovered', 'ImGuiCol_FrameBgActive', 'ImGuiCol_TextSelectedBg', 'ImGuiCond_Always' }) do
    _G[k] = 1;
end
-- The ones the input line tells apart need their own values.
ImGuiInputTextFlags_EnterReturnsTrue, ImGuiInputTextFlags_CallbackCompletion = 0x20, 0x40;
ImGuiInputTextFlags_CallbackHistory, ImGuiInputTextFlags_CallbackAlways = 0x80, 0x100;
ImGuiKey_UpArrow, ImGuiKey_DownArrow = 515, 516;

-- What reaches ImGui, under XIHQ's guard (modules/ui/imguard wraps these as the chat loads): each Push and its
-- Pop, each Begin and its End, counted so a test can see a frame leave them whole.
local reached = { pushes = {}, begun = {} };
for _, k in ipairs({ 'StyleColor', 'StyleVar', 'Font', 'ID', 'ItemWidth' }) do
    local push = rawget(imgui, 'Push' .. k);
    imgui['Push' .. k] = function (...)
        reached.pushes[k] = (reached.pushes[k] or 0) + 1;
        reached.total = (reached.total or 0) + 1;
        if push then return push(...); end
    end
    imgui['Pop' .. k] = function (n)
        local c = (k == 'StyleColor' or k == 'StyleVar') and (tonumber(n) or 1) or 1;
        reached.pushes[k] = (reached.pushes[k] or 0) - c;
    end
end
for _, p in ipairs({ { 'Begin', 'End' }, { 'BeginChild', 'EndChild' } }) do
    local begin = rawget(imgui, p[1]);
    imgui[p[1]] = function (...)
        reached.begun[p[1]] = (reached.begun[p[1]] or 0) + 1;
        reached.opened = (reached.opened or 0) + 1;
        if begin then return begin(...); end
        return false;
    end
    imgui[p[2]] = function () reached.begun[p[1]] = (reached.begun[p[1]] or 0) - 1; end
end

local chat = require('modules.chat.init');
chat.keyDown = function () return false; end   -- a stand-in keyboard with nothing held
local settings = {
    enabled = true, hide_native = true, native_npc = true, use_original = true, timestamps = true,
    ts_format = '%H:%M', font_file = '', font_size = 15, auto_scale = true, shadow = true, bg_alpha = 0.6,
    idle_alpha = 0.15, fade_after = 12, open_space = true, open_slash = true, open_enter = false,
    stay_open = false, log_to_file = false, keep_lines = 3000, channel = 'party', tabs_json = '', colors = {},
};
local saves = 0;
chat.init(settings, function () saves = saves + 1; end);

local function textIn(mode, msg, extra)
    local e = { mode_modified = mode, message = msg, message_modified = msg, blocked = false, indent = false };
    if extra then for k, v in pairs(extra) do e[k] = v; end end
    chat.text_in(e);
    return e;
end

-- ---------------------------------------------------------------- tests
test('lines are captured and blocked from the game log', function ()
    local e = textIn(13, '(Pal1) \30\06hello\30\01 there');
    eq(e.blocked, true);
    local tab1 = chat.C.store.tabs[1];
    eq(#tab1.view, 1); eq(tab1.view[1].sender, 'Pal1');
end);

test('npc dialogue stays in the game log by default', function ()
    eq(textIn(150, 'Guard : Halt!').blocked, false);
end);

test('an event line\'s copies (mode 190, stamped by another add-on) are logged once', function ()
    local before = #chat.C.store.lines;
    textIn(151, 'You are now selecting by region.');
    textIn(190, 'You are now selecting by region.', { message_modified = '[21:49:24] You are now selecting by region.' });
    textIn(190, 'You are now selecting by region.', { message_modified = '[21:49:24] You are now selecting by region.' });
    eq(#chat.C.store.lines, before + 1, 'once');
    textIn(151, 'Something else.');
    eq(#chat.C.store.lines, before + 2, 'a new line still comes');
end);

test('an event line\'s copies stamped by the game itself (its own [hh:mm:ss] in the words) are logged once',
    function ()
    local before = #chat.C.store.lines;
    -- as the game sent them (a gate guard's line, then its two mode-190 copies with the game's own stamp)
    local line = 'Aravoge, T.K. : Since we are allied with Windurst...';
    textIn(151, line .. '\127\52\1');
    local copy = '\30\1\30\81[09:12:45]\30\1 ' .. line;
    textIn(190, copy);
    textIn(190, copy);
    eq(#chat.C.store.lines, before + 1, 'once');
    eq(chat.C.store.lines[#chat.C.store.lines].plain, 'Aravoge, T.K.: Since we are allied with Windurst...');
    eq(chat.npcWords('[9:12 PM] Hi. '), 'Hi.'); eq(chat.npcWords(' [09:12:45] Hi'), 'Hi');
    eq(chat.npcWords('Hi [09:12]'), 'Hi [09:12]', 'only a stamp before the words');
end);

test('lines another add-on blocked are skipped', function ()
    local before = #chat.C.store.lines;
    textIn(9, 'Spam : buy gil', { blocked = true });
    eq(#chat.C.store.lines, before);
end);

test('shift-jis converts to utf-8', function ()
    textIn(9, 'Bob : \130\160');   -- Shift-JIS for あ
    local last = chat.C.store.lines[#chat.C.store.lines];
    eq(last.plain, 'Bob: あ');
end);

test('incoming tell sets reply target', function ()
    textIn(12, 'Zed>> psst');
    eq(chat.C.state.lastTell, 'Zed');
    eq(chat.C.names[1], 'Zed');
end);

test('a click on a window leaves held keys with the game; typing keeps them', function ()
    local keypass = require('lib.keypass');
    local saved, savedNext = imgui.GetIO, imgui.SetNextFrameWantCaptureKeyboard;
    local io = { WantCaptureKeyboard = true, WantTextInput = false };
    local asked;
    rawset(imgui, 'GetIO', function () return io; end);
    rawset(imgui, 'SetNextFrameWantCaptureKeyboard', function (v) asked = v; end);
    keypass.afterDraw();
    eq(asked, false, 'button held: next frame leaves the keyboard with the game');
    asked = nil;
    io.WantCaptureKeyboard, io.WantTextInput = true, true;
    keypass.afterDraw();
    eq(asked, nil, 'typing: the text box keeps it');
    rawset(imgui, 'GetIO', saved);
    rawset(imgui, 'SetNextFrameWantCaptureKeyboard', savedNext);
end);

test('keys held before a window is clicked stay with the game while it is held', function ()
    local keypass = require('lib.keypass');
    local ffi = require('ffi');
    local savedIO, savedActive, savedPhys = imgui.GetIO, imgui.IsAnyItemActive, keypass.physical;
    local io = { WantTextInput = false, WantCaptureMouse = false };
    local active, down = false, { [0x11] = true };
    rawset(imgui, 'GetIO', function () return io; end);
    rawset(imgui, 'IsAnyItemActive', function () return active; end);
    keypass.physical = function (k) return down[k] == true; end;
    local buf = ffi.new('uint8_t[256]');
    local e = { data_raw = buf };
    buf[0x11] = 0x80;
    keypass.key_state(e);                       -- running, nothing clicked
    eq(buf[0x11], 0x80, 'as it was');
    active = true; buf[0x11] = 0;               -- a tab held: the key state comes without W
    keypass.key_state(e);
    eq(buf[0x11], 0x80, 'W put back');
    buf[0x1E] = 0; keypass.key_state(e);
    eq(buf[0x1E], 0, 'a key not held before stays as it is');
    down[0x11] = nil; buf[0x11] = 0;            -- W let go during the click
    keypass.key_state(e);
    eq(buf[0x11], 0, 'let go: not put back');
    down[0x11] = true; active = false; buf[0x11] = 0x80; keypass.key_state(e);
    active = true; io.WantTextInput = true; buf[0x11] = 0;
    keypass.key_state(e);
    eq(buf[0x11], 0, 'typing in a text box: left alone');
    rawset(imgui, 'GetIO', savedIO);
    rawset(imgui, 'IsAnyItemActive', savedActive);
    keypass.physical = savedPhys;
end);

test('frames draw without errors', function ()
    for k = 1, 3 do chat.draw(2.0); end
    eq(drawn.text > 0, true, 'text drawn');
end);

test('a zone change: the chat stays up through the load, between zones', function ()
    local Z = require('modules.ui.zoning');
    local realIdx = party.GetMemberTargetIndex;
    party.GetMemberTargetIndex = function () return 0; end   -- between zones
    Z.state = 'loading';
    local before = drawn.text;
    chat.draw(2.0);
    eq(drawn.text > before, true, 'drawn while loading');
    Z.state = 'idle';
    before = drawn.text;
    chat.draw(2.0);
    eq(drawn.text, before, 'out of the world and not zoning: not drawn');
    party.GetMemberTargetIndex = realIdx;
end);

test('out of the world, the chat never holds the keys: no takeover, a held line let go, Esc and W reach the game', function ()
    local ffi = require('ffi');
    local Z = require('modules.ui.zoning');
    local realIdx, realOpen = party.GetMemberTargetIndex, chatManager.IsInputOpen;
    local savedState = Z.state;
    party.GetMemberTargetIndex = function () return 0; end   -- not in the world
    Z.state = 'idle';
    -- the game's own line opens ("/"): left to the game, and nothing of XIHQ's opens after
    local open = 17;
    chatManager.IsInputOpen = function () return open; end
    local escs = 0;
    local realClose = chat.closeGameLine;
    chat.closeGameLine = function () escs = escs + 1; end
    chat.C.openWith, chat.C.typing, chat.C.suppress, chat.C.opening = nil, false, false, nil;
    chat.takeover = nil;
    chat.takeGameLine();
    eq(escs, 0, 'the game\'s line left alone');
    open = 0;
    chat.takeGameLine();
    eq(chat.C.openWith, nil, 'no XIHQ line opened');
    -- a line held anyway (opened just before leaving the world): let go, the keys go through
    chat.C.openWith, chat.C.suppress = '/', true;
    local buf = ffi.new('uint8_t[256]');
    buf[0x11], buf[0x01] = 0x80, 0x80;   -- W, Esc
    chat.key_state({ data_raw = buf });
    eq(chat.C.openWith, nil, 'the line dropped');
    eq(chat.C.suppress, false, 'not holding the keyboard');
    eq(buf[0x11], 0x80, 'W reaches the game');
    eq(buf[0x01], 0x80, 'Esc reaches the game');
    chat.closeGameLine = realClose;
    party.GetMemberTargetIndex, chatManager.IsInputOpen = realIdx, realOpen;
    Z.state = savedState;
    chat.takeover = nil;
end);

test('hiding the log keeps the line and tabs, and showing it again works', function ()
    chat.setLogHidden(true);
    eq(settings.log_hidden, true, 'hidden');
    for k = 1, 2 do chat.draw(2.0); end
    eq(chat.C.resize, nil, 'the window was resized');
    eq(settings.log_height, 320, 'the open height is kept');
    chat.setLogHidden(false);
    eq(settings.log_hidden, false, 'shown');
    for k = 1, 2 do chat.draw(2.0); end
end);

test("the window follows XIHQ's sizes: text and box grow together, its bottom-left kept", function ()
    local realSize, realPos, realWm = imgui.SetNextWindowSize, imgui.SetNextWindowPos, package.loaded['modules.ui.wm'];
    local sized, placed;
    rawset(imgui, 'SetNextWindowSize', function (v, cond) if cond == ImGuiCond_Always then sized = { v[1], v[2] }; end end);
    rawset(imgui, 'SetNextWindowPos', function (v, cond) if cond == ImGuiCond_Always then placed = { v[1], v[2] }; end end);
    local F, realAlways = nil, ImGuiCond_Always;
    ImGuiCond_Always = 2;   -- told apart from FirstUseEver here
    package.loaded['modules.ui.wm'] = { chatSize = function (scale, auto) return F; end };
    local ok, err = pcall(function ()
        F = 1;
        chat.draw(2.0); chat.draw(2.0);
        sized, placed = nil, nil;
        eq(chat.sizeFactor(2.0), 1, "XIHQ's size, not the screen's");
        eq(chat.box().w, 620, 'its box, for HUD Layout');
        F = 1.5;
        chat.draw(2.0);
        eq(sized and sized[1] == 930 and sized[2] == 480, true, 'the box grows with it');
        eq(placed and placed[1] == 0 and placed[2] == 320 - 480, true, 'its bottom-left kept');
        sized, placed = nil, nil;
        chat.draw(2.0);
        eq(sized, nil, 'once');
        -- moved by HUD Layout as the size changes: there, at the new size
        chat.placeAt({ x = 100, y = 200 });
        F = 0.75;
        chat.draw(2.0);
        eq(placed and placed[1] == 100 and placed[2] == 200, true, 'where HUD Layout put it');
        eq(sized and sized[1] == 310 and sized[2] == 160, true, 'at the new size');
        -- the text size alone doesn't move the box
        sized = nil;
        settings.font_size = 18;
        chat.draw(2.0);
        eq(sized, nil, 'the text size is its own');
        settings.font_size = 15;
        -- without XIHQ's windows: by the screen, as before
        package.loaded['modules.ui.wm'] = nil;
        eq(chat.sizeFactor(2.0), settings.auto_scale and 2.0 or 1, 'the screen');
    end);
    rawset(imgui, 'SetNextWindowSize', realSize);
    rawset(imgui, 'SetNextWindowPos', realPos);
    package.loaded['modules.ui.wm'] = realWm;
    ImGuiCond_Always = realAlways;
    chat.C.lastF = nil;
    chat.draw(2.0);
    if not ok then error(err, 0); end
end);

test('space opens the input line and blocks the game', function ()
    local e = { wparam = 0x20, lparam = 0, blocked = false };
    chat.key(e);
    eq(e.blocked, true);
    eq(chat.C.openWith, '');
    local kd = { key = 0x39, down = true, blocked = false };
    chat.key_data(kd);
    eq(kd.blocked, true);
end);

test('space through directinput opens the input line and is kept from the game', function ()
    local saved = chat.C.openWith;
    chat.C.openWith = nil; chat.C.typing = false; chat.C.suppress = false;
    local kd = { key = 0x39, down = true, blocked = false };
    chat.key_data(kd);
    eq(kd.blocked, true); eq(chat.C.openWith, '');
    -- the window message for the same press is swallowed too
    local e = { wparam = 0x20, lparam = 0, blocked = false };
    chat.key(e);
    eq(e.blocked, true);
    chat.C.openWith = saved;
end);

test('with Space on Jump: Enter opens chat, but not with a target', function ()
    local saved = chat.C.openWith;
    settings.open_space, settings.open_enter = false, true;
    chat.C.openWith = nil; chat.C.typing = false; chat.C.suppress = false;
    local sp = { key = 0x39, down = true, blocked = false };
    chat.key_data(sp);
    eq(sp.blocked, false, 'Space left alone (Jump)'); eq(chat.C.openWith, nil, 'Space opens nothing');
    chat.enterForGame = function () return true; end
    local en = { key = 0x1C, down = true, blocked = false };
    chat.key_data(en);
    eq(en.blocked, false, 'Enter to the game with a target'); eq(chat.C.openWith, nil, 'no chat');
    chat.enterForGame = function () return false; end
    en = { key = 0x1C, down = true, blocked = false };
    chat.key_data(en);
    eq(en.blocked, true, 'Enter taken'); eq(chat.C.openWith, '', 'chat opens');
    settings.open_space, settings.open_enter = true, false;
    chat.C.openWith = saved;
end);

test('slash in the key state opens with a slash', function ()
    local ffi = require('ffi');
    local saved = chat.C.openWith;
    chat.C.openWith = nil; chat.C.typing = false; chat.C.suppress = false; chat.C.stateHeld = false;
    local buf = ffi.new('uint8_t[256]');
    buf[0x35] = 0x80;
    chat.key_state({ data_raw = buf });
    eq(chat.C.openWith, '/'); eq(buf[0x35], 0);
    chat.C.openWith = saved;
end);

test('in an event only / opens the line (for !release), over the event\'s message box', function ()
    local gs = require('lib.gamestate');
    local realE, realM = gs.event, gs.menu;
    gs.event = function () return true; end
    gs.menu = function () return 'rem4line'; end
    local saved = chat.C.openWith;
    chat.C.openWith = nil; chat.C.typing = false; chat.C.suppress = false;
    local sp = { key = 0x39, down = true, blocked = false };
    chat.key_data(sp);
    eq(sp.blocked, false, 'Space is the event\'s'); eq(chat.C.openWith, nil);
    local sl = { key = 0x35, down = true, blocked = false };
    chat.key_data(sl);
    eq(sl.blocked, true, '/ taken'); eq(chat.C.openWith, '/', 'opens with a slash');
    -- the event's choice: XIHQ's line too (the game's own would come up over it), the choice left open
    chat.C.openWith = nil; chat.C.suppress = false;
    gs.menu = function () return 'query'; end
    sl = { key = 0x35, down = true, blocked = false };
    chat.key_data(sl);
    eq(sl.blocked, true, '/ kept from the game over a choice'); eq(chat.C.openWith, '/', 'XIHQ\'s line over a choice');
    -- another game menu in the event (a number box): not even /
    chat.C.openWith = nil; chat.C.suppress = false;
    gs.menu = function () return 'passinpu'; end
    sl = { key = 0x35, down = true, blocked = false };
    chat.key_data(sl);
    eq(sl.blocked, false, 'the number box keeps its keys'); eq(chat.C.openWith, nil, 'not over a number box');
    gs.event, gs.menu = realE, realM;
    chat.C.openWith = saved;
end);

test("'/' over the game's command menu opens XIHQ's line (the game's own would come up); Space doesn't", function ()
    local gs = require('lib.gamestate');
    local realE, realM = gs.event, gs.menu;
    gs.event = function () return false; end
    gs.menu = function () return 'playermo'; end
    local saved = chat.C.openWith;
    chat.C.openWith = nil; chat.C.typing = false; chat.C.suppress = false;
    local sp = { key = 0x39, down = true, blocked = false };
    chat.key_data(sp);
    eq(sp.blocked, false, 'Space is the menu\'s'); eq(chat.C.openWith, nil);
    local sl = { key = 0x35, down = true, blocked = false };
    chat.key_data(sl);
    eq(sl.blocked, true, '/ kept from the game'); eq(chat.C.openWith, '/', 'XIHQ\'s line opens with a slash');
    -- a menu with a text box of its own (or any other): '/' is still the game's
    chat.C.openWith = nil; chat.C.suppress = false;
    gs.menu = function () return 'menuwind'; end
    sl = { key = 0x35, down = true, blocked = false };
    chat.key_data(sl);
    eq(sl.blocked, false, 'other menus keep their keys'); eq(chat.C.openWith, nil);
    gs.event, gs.menu = realE, realM;
    chat.C.openWith = saved;
end);

test("the game's Ctrl/Alt chat shortcuts: XIHQ's input opens on the channel; reply: the last tell's sender", function ()
    local saved = { chat.C.openWith, chat.C.state.lastTell };
    chat.C.openWith = nil; chat.C.state.lastTell = nil;
    eq(chat.openChannel('/party '), true); eq(chat.C.openWith, '/party ', 'party');
    chat.C.openWith = nil;
    chat.openChannel('reply'); eq(chat.C.openWith, '/tell ', 'no tell yet: /tell');
    chat.C.openWith = nil; chat.C.state.lastTell = 'Petpal';
    chat.openChannel('reply'); eq(chat.C.openWith, '/tell Petpal ', 'the last tell');
    chat.C.openWith = nil;
    settings.enabled = false;
    eq(chat.openChannel('/say '), false, 'chat off: nothing'); eq(chat.C.openWith, nil);
    settings.enabled = true;
    chat.C.openWith, chat.C.state.lastTell = saved[1], saved[2];
end);

test("closeInput: XIHQ's input line closed, its text dropped (the test driver's chatclose)", function ()
    local saved = { chat.C.typing, chat.C.openWith, chat.C.opening };
    chat.C.typing, chat.C.openWith, chat.C.opening = true, nil, nil;
    local gen = chat.C.inputGen or 0;
    eq(chat.closeInput(), true, 'was open');
    eq(chat.C.typing, false); eq(chat.C.openWith, nil); eq((chat.C.inputGen or 0) > gen, true, 'a new id: ImGui drops it');
    eq(chat.closeInput(), false, 'none open');
    chat.C.typing, chat.C.openWith, chat.C.opening = saved[1], saved[2], saved[3];
end);

test("/befriend's request line (the game's msgline) is left to the game; a line later is taken over again", function ()
    local gs = require('lib.gamestate');
    local realE, realOpen, realClock = gs.event, chatManager.IsInputOpen, os.clock;
    local clock = 500;
    os.clock = function () return clock; end
    gs.event = function () return false; end
    local open, escs = 0, 0;
    chatManager.IsInputOpen = function () return open; end
    local realClose = chat.closeGameLine;
    chat.closeGameLine = function () escs = escs + 1; end
    chat.C.openWith, chat.C.typing, chat.takeover, chat.takeTimes = nil, false, nil, {};
    local social = require('modules.ui.social');
    local realOn = social.on;
    social.on = function () return true; end
    eq(social.command('/befriend Natghast'), false, 'the game runs it');
    social.on = realOn;
    chat.takeGameLine();
    clock = clock + 1; open = 17;
    chat.takeGameLine(); clock = clock + 1; chat.takeGameLine();
    eq(escs, 0, 'no Esc for it'); eq(chat.takeover, 'left', 'left to the game');
    open = 0; chat.takeGameLine(); clock = clock + 10;
    open = 17; chat.takeGameLine();
    eq(escs, 1, 'a line opened later: taken over as before');
    open = 0; chat.takeover, chat.C.openWith = nil, nil; chat.takeGameLine(); chat.C.openWith = nil;
    chat.closeGameLine = realClose;
    gs.event, chatManager.IsInputOpen, os.clock = realE, realOpen, realClock;
end);

test("the game's own chat line, opened anyway, is closed and XIHQ's opens with its text", function ()
    local gs = require('lib.gamestate');
    local realE, realOpen, realParsed = gs.event, chatManager.IsInputOpen, chatManager.GetInputTextParsed;
    local realClock = os.clock;
    local clock = 100;
    os.clock = function () return clock; end
    gs.event = function () return false; end
    local open, text, escs = 17, '/tell Pal hi', 0;
    chatManager.IsInputOpen = function () return open; end
    chatManager.GetInputTextParsed = function () return text; end
    chat.closeGameLine = function () escs = escs + 1; end
    local saved = chat.C.openWith;
    chat.C.openWith = nil; chat.C.typing = false; chat.takeover = nil;
    chat.takeGameLine();
    eq(escs, 1, 'an Esc for the game\'s line');
    eq(chat.C.openWith, nil, 'XIHQ\'s waits until it has closed');
    chat.takeGameLine();
    eq(escs, 1, 'not again at once');
    clock = clock + 0.5;
    text = '/tell Pal hi there';   -- typed meanwhile
    chat.takeGameLine();
    eq(escs, 2, 'tried again');
    open = 0;
    chat.takeGameLine();
    eq(chat.C.openWith, '/tell Pal hi there', 'XIHQ\'s line opens with what was typed');
    eq(chat.takeover, nil);
    -- one that won't close stays the game's after a few tries
    chat.C.openWith = nil; open, escs = 17, 0;
    for _ = 1, 10 do chat.takeGameLine(); clock = clock + 0.5; end
    eq(escs, chat.TAKE_TRIES, 'a few tries'); eq(chat.takeover, 'left', 'then left alone');
    open = 0; chat.takeGameLine();
    eq(chat.takeover, nil, 'forgotten once it closes'); eq(chat.C.openWith, nil, 'and nothing opened');
    -- its Ctrl/Alt chat shortcuts open it with Ctrl or Alt held: no Esc until let go (Ctrl+Esc: the Start menu)
    chat.C.openWith = nil; chat.takeover = nil; chat.takeTimes = {}; open, escs = 0, 0;
    chat.takeGameLine();
    open, text = 17, '';
    local realDown, held = chat.keyDown, 0x11;
    chat.keyDown = function (vk) return vk == held; end
    for _ = 1, 5 do chat.takeGameLine(); clock = clock + 0.5; end
    eq(escs, 0, 'Ctrl held: no Esc'); eq(type(chat.takeover), 'table', 'still waiting, not given up');
    held = 0x12;
    chat.takeGameLine(); clock = clock + 0.5;
    eq(escs, 0, 'Alt held: no Esc');
    held = nil;
    chat.front = function () return false; end
    for _ = 1, 5 do chat.takeGameLine(); clock = clock + 0.5; end
    eq(escs, 0, 'the game not in front: no Esc (it would go to another window)');
    chat.front = function () return true; end
    chat.takeGameLine();
    eq(escs, 1, 'let go, the game in front: its Esc');
    open = 0; chat.takeGameLine();
    eq(chat.C.openWith, '', "XIHQ's line opens");
    chat.keyDown = realDown;
    chat.C.openWith = nil; chat.takeover = nil; chat.takeTimes = {};
    -- in an event, or with the chat window off: left alone
    open, escs = 17, 0;
    gs.event = function () return true; end
    chat.takeGameLine();
    eq(escs, 0, 'an event\'s line is the event\'s');
    gs.event = function () return false; end
    settings.enabled = false;
    chat.takeGameLine();
    eq(escs, 0, 'chat window off (classic mode): the game\'s');
    settings.enabled = true;
    -- opened by a game menu (for its own typing): that menu's
    open = 0; chat.takeover = nil;
    local realM = gs.menu;
    gs.menu = function () return 'socialme'; end
    chat.takeGameLine();
    open = 17;
    gs.menu = function () return 'inline'; end
    chat.takeGameLine(); clock = clock + 0.5; chat.takeGameLine();
    eq(escs, 0, 'opened over another menu: left to it');
    gs.menu = realM;
    open = 0; chat.takeGameLine(); chat.takeover = nil;
    chatManager.IsInputOpen, chatManager.GetInputTextParsed, gs.event, os.clock = realOpen, realParsed, realE, realClock;
    chat.closeGameLine = function () end;
    chat.C.openWith = saved;
end);

test("'/' over the command menu: no Esc reaches XIHQ's line while it opens or is typed in (it would drop it)", function ()
    local gs = require('lib.gamestate');
    local realE, realM, realOpen = gs.event, gs.menu, chatManager.IsInputOpen;
    local realClock = os.clock;
    local clock = 500;
    os.clock = function () return clock; end
    gs.event = function () return false; end
    gs.menu = function () return 'playermo'; end
    local sent = 0;
    local tap = chat.guardTap(function () sent = sent + 1; end);   -- as buttons.sys.keyTap is wrapped
    chat.closeGameLine = function () tap(0x01); end
    chat.C.openWith = nil; chat.C.typing = false; chat.C.suppress = false; chat.C.opening = nil;
    chat.takeover, chat.takeTimes, chat.overlap = nil, {}, nil;
    -- '/' with the command menu open (a click on nothing opened it): XIHQ's line opens
    local sl = { key = 0x35, down = true, blocked = false };
    chat.key_data(sl);
    eq(chat.C.openWith, '/', 'XIHQ\'s line opening');
    eq(chat.busy(), true, 'XIHQ has the keyboard');
    -- the command-menu closer's Esc a moment later: refused, nothing sent
    local ok, err = pcall(tap, 0x01);
    eq(ok, false, 'Esc refused while the line opens'); eq(sent, 0, 'no key sent');
    eq(tostring(err):find('text box', 1, true) ~= nil, true, 'and says why (in the closer\'s log line)');
    -- the game's own line came up too: left alone while XIHQ's is open
    local open = 17;
    chatManager.IsInputOpen = function () return open; end
    chat.C.openWith, chat.C.typing = nil, true;   -- XIHQ's line active now
    for _ = 1, 5 do chat.takeGameLine(); clock = clock + 0.5; end
    eq(sent, 0, 'no Esc thrown at XIHQ\'s line while typing');
    eq(pcall(tap, 0x01), false, 'still refused while typing');
    -- XIHQ's line done: the game's is closed, and not turned into a XIHQ line again
    chat.C.typing = false;
    chat.takeGameLine();
    eq(sent, 1, 'now the game\'s line gets its Esc');
    open = 0;
    chat.takeGameLine();
    eq(chat.C.openWith, nil, 'XIHQ\'s line not reopened (it was just used)');
    eq(pcall(tap, 0x01), true, 'keys may be sent again');
    chatManager.IsInputOpen, gs.event, gs.menu, os.clock = realOpen, realE, realM, realClock;
    chat.closeGameLine = function () end;
    chat.takeover, chat.takeTimes, chat.overlap = nil, {}, nil;
end);

test("the game's chat line coming back again and again: Esc stops after a few hand-overs (no ping-pong)", function ()
    local gs = require('lib.gamestate');
    local realE, realOpen, realM = gs.event, chatManager.IsInputOpen, gs.menu;
    local realClock = os.clock;
    local clock = 900;
    os.clock = function () return clock; end
    gs.event = function () return false; end
    gs.menu = function () return ''; end
    local open, escs = 0, 0;
    chatManager.IsInputOpen = function () return open; end
    chat.closeGameLine = function () escs = escs + 1; open = 0; end   -- each Esc closes it...
    chat.takeover, chat.takeTimes, chat.overlap = nil, {}, nil;
    chat.C.openWith, chat.C.typing, chat.C.opening = nil, false, nil;
    local frames = 0;
    for _ = 1, 200 do
        frames = frames + 1;
        -- ...and something opens it again as soon as XIHQ's line has come and gone
        if open == 0 and chat.C.openWith ~= nil then chat.C.openWith = nil; open = 17; end
        if frames == 1 then open = 17; end
        chat.takeGameLine();
        clock = clock + 0.05;
    end
    eq(escs, chat.TAKE_MAX, 'Esc sent only a few times');
    eq(chat.takeover, 'left', 'then the game\'s line is left to the game');
    chatManager.IsInputOpen, gs.event, gs.menu, os.clock = realOpen, realE, realM, realClock;
    chat.closeGameLine = function () end;
    chat.takeover, chat.takeTimes, chat.overlap = nil, {}, nil;
    chat.C.openWith = nil;
end);

test('typing then Enter sends on the channel', function ()
    frame.inputActive = true;
    chat.draw(2.0);
    frame.typed = 'on my way'; frame.inputEntered = true; frame.inputActive = false;
    chat.draw(2.0);
    frame.typed = nil; frame.inputEntered = false;
    eq(sent[#sent], '/party on my way');
    eq(chat.C.suppress, true, 'keys held after sending stay blocked');
end);

test('keys stay blocked until all are released', function ()
    local ffi = require('ffi');
    local buf = ffi.new('uint8_t[256]');
    buf[0x1C] = 0x80;                     -- Enter still down
    chat.key_state({ data_raw = buf });
    eq(buf[0x1C], 0); eq(chat.C.suppress, true);
    chat.key_state({ data_raw = ffi.new('uint8_t[256]') });
    eq(chat.C.suppress, false);
end);

test('enter pressed while typing: its late release never reaches the game', function ()
    frame.inputActive = true; chat.draw(2.0);
    local down = { key = 0x1C, down = true, blocked = false };
    chat.key_data(down);                                       -- Enter down while typing
    eq(down.blocked, true);
    frame.typed = 'x'; frame.inputEntered = true; frame.inputActive = false;
    chat.draw(2.0);                                            -- sent, line closed
    frame.typed = nil; frame.inputEntered = false;
    chat.key_state({ data_raw = require('ffi').new('uint8_t[256]') });   -- state already shows all up
    eq(chat.C.suppress, false);
    local up = { key = 0x1C, down = false, blocked = false };
    chat.key_data(up);                                         -- the release event arrives after
    eq(up.blocked, true);
    -- the next ordinary Enter goes to the game, press and release
    local d2, u2 = { key = 0x1C, down = true, blocked = false }, { key = 0x1C, down = false, blocked = false };
    chat.key_data(d2); chat.key_data(u2);
    eq(d2.blocked, false); eq(u2.blocked, false);
end);

test('enter never seen going down (Ashita gave it to the input box): its release is still swallowed', function ()
    frame.inputActive = true; chat.draw(2.0);
    frame.typed = 'y'; frame.inputEntered = true; frame.inputActive = false;
    chat.draw(2.0);
    frame.typed = nil; frame.inputEntered = false;
    chat.key_state({ data_raw = require('ffi').new('uint8_t[256]') });
    eq(chat.C.suppress, false);
    local wup = { wparam = 0x0D, lparam = 0xC01C0001, blocked = false };
    chat.key(wup);
    eq(wup.blocked, true, 'window release');
    local up = { key = 0x1C, down = false, blocked = false };
    chat.key_data(up);
    eq(up.blocked, true, 'directinput release');
    -- a later ordinary Enter reaches the game
    local wd, wu = { wparam = 0x0D, lparam = 0x1C0001, blocked = false }, { wparam = 0x0D, lparam = 0xC01C0001, blocked = false };
    chat.key(wd); chat.key(wu);
    eq(wd.blocked, false); eq(wu.blocked, false);
end);

test('after Enter the line stays active until Enter is up, then closes', function ()
    frame.inputActive = true; chat.draw(2.0);
    frame.typed = 'z'; frame.inputEntered = true;               -- Enter: still active (keep-active)
    chat.draw(2.0);
    frame.typed = nil; frame.inputEntered = false;
    eq(sent[#sent], '/party z');
    local gen = chat.C.inputGen;
    eq(chat.C.closeAt ~= nil, true, 'waiting for Enter to be let go');
    chat.draw(2.0);                                             -- Enter is up in a test run: closes
    eq(chat.C.inputGen, gen + 1);
    frame.inputActive = false; chat.draw(2.0);
    eq(chat.C.typing, false);
end);

test('reply command uses the last tell', function ()
    frame.inputActive = true; chat.draw(2.0);
    frame.typed = '/r hi'; frame.inputEntered = true; frame.inputActive = false;
    chat.draw(2.0);
    frame.typed = nil; frame.inputEntered = false;
    eq(sent[#sent], '/tell Zed hi');
end);

test('Up and Down step through the lines sent before', function ()
    frame.inputActive = true;
    local buf = chat.C.input;
    local function press(key) frame.histKey = key; chat.draw(2.0); frame.histKey = nil; return buf[1]; end
    eq(press(ImGuiKey_UpArrow), '/r hi', 'the last line first');
    eq(press(ImGuiKey_UpArrow), 'z', 'then the one before');
    for _ = 1, 3 do press(ImGuiKey_UpArrow); end
    eq(press(ImGuiKey_UpArrow), 'on my way', 'stops at the oldest');
    for _ = 1, 3 do press(ImGuiKey_DownArrow); end
    eq(press(ImGuiKey_DownArrow), '/r hi', 'back down');
    eq(press(ImGuiKey_DownArrow), '', 'past the newest: an empty line');
    frame.typed = '/r hi'; frame.inputEntered = true; frame.inputActive = false;
    chat.draw(2.0);                                            -- sending a recalled line
    frame.typed = nil; frame.inputEntered = false;
    eq(chat.C.history[1], '/r hi', 'not stored twice in a row');
    eq(chat.C.history[2], 'z');
    eq(chat.C.histPos, 0, 'Up starts from the newest again');
end);

test('many lines and scrolling draw fine', function ()
    for k = 1, 400 do textIn(20 + (k % 30), ('Tester hits the Bee for %d points of damage.'):format(k)); end
    chat.C.store:setActive(chat.C.store.tabs[2]);   -- Battle
    frame.maxY = 5000; frame.scrollY = 2000;
    chat.draw(2.0); chat.draw(2.0);
    frame.scrollY = 5000;
    chat.draw(2.0);
    chat.relayout();
    chat.draw(1.0);
end);

-- ---------------------------------------------------------------- copy, paste, scrollbar, resize
-- Swaps ImGui calls for a test and puts them back.
local function with(over, fn)
    local saved = {};
    for name, f in pairs(over) do saved[name] = rawget(imgui, name) or false; rawset(imgui, name, f); end
    local ok, err = pcall(fn);
    for name, f in pairs(saved) do rawset(imgui, name, f or nil); end
    if not ok then error(err, 0); end
end

test('timestamps moved to FFXIV\'s [12:57] once', function ()
    eq(settings.ts_format, '[%H:%M]');
    eq(settings.ts_ffxiv, true);
    eq(chat.tsText({ time = 0 }), os.date('[%H:%M]', 0), 'no space after the bracket');
    settings.ts_format = '%H:%M:%S';
    eq(chat.tsText({ time = 0 }), os.date('%H:%M:%S', 0) .. ' ', 'a space after other formats');
    settings.ts_format = '[%H:%M]';
end);

-- A tab with one known line, for selecting.
local selTab = chat.C.store:addTab({ name = 'Sel', channels = { 'unity' } });
textIn(212, '{Rho} sell me the green shell');
chat.C.store:setActive(selTab);
frame.maxY, frame.scrollY = 0, 0;

test('dragging across a line selects it; Ctrl+C copies it without the timestamp', function ()
    local m = { x = 10, y = 30, click = false, down = false, count = 1 };
    local copied;
    with({
        GetMousePos = function () return m.x, m.y; end,
        IsMouseClicked = function (b) return b == 0 and m.click; end,
        IsMouseDown = function (b) return b == 0 and m.down; end,
        GetMouseClickedCount = function () return m.count; end,
        SetClipboardText = function (t) copied = t; end,
    }, function ()
        chat.draw(2.0);                                   -- lays the line out
        local line = selTab.view[1];
        eq(line.tsLen, #os.date('[%H:%M]', line.time), 'the timestamp counts in the line');
        m.y = 30 + (selTab.short or 0);                   -- (few lines sit at the bottom of the log)
        m.click, m.down = true, true;                      -- press at the line's left edge
        chat.draw(2.0);
        m.click = false; m.x = 10 + 8 * 200;               -- drag past the line's end
        chat.draw(2.0);
        m.down = false;
        chat.draw(2.0);
        eq(chat.C.sel ~= nil and chat.C.sel.drag, nil, 'drag ended');
        local savedKey = chat.keyDown;
        chat.keyDown = function (vk) return vk == 0x11 or vk == 0x43; end
        chat.draw(2.0);
        eq(copied, '{Rho} sell me the green shell', 'plain text, no timestamp');
        -- with timestamps: the line's time first
        settings.copy_timestamps = true;
        chat.keyDown = function () return false; end
        chat.draw(2.0);
        chat.keyDown = function (vk) return vk == 0x11 or vk == 0x43; end
        chat.draw(2.0);
        eq(copied, os.date('[%H:%M]', line.time) .. ' {Rho} sell me the green shell', 'timestamp kept');
        settings.copy_timestamps = nil;
        chat.keyDown = savedKey;
    end);
end);

test('double-click selects a word; triple-click the line', function ()
    local m = { x = 0, y = 30, click = false, count = 1 };
    with({
        GetMousePos = function () return m.x, m.y; end,
        IsMouseClicked = function (b) return b == 0 and m.click; end,
        GetMouseClickedCount = function () return m.count; end,
    }, function ()
        local line = selTab.view[1];
        local ts = line.tsLen;
        -- "green" starts after "[hh:mm]{Rho} sell me the " : 8 px a character in this test
        m.x = 10 + 8 * (ts + #'{Rho} sell me the ' + 2);
        m.y = 30 + (selTab.short or 0);
        m.click, m.count = true, 2;
        chat.draw(2.0);
        m.click = false;
        eq(require('modules.chat.clip').selectionText(selTab.view, chat.C.sel), 'green', 'the word');
        m.click, m.count = true, 3;
        chat.draw(2.0);
        m.click = false;
        eq(require('modules.chat.clip').selectionText(selTab.view, chat.C.sel), line.plain, 'the line');
        m.x, m.click, m.count = 12, true, 2;               -- double-click on the timestamp: the line
        chat.draw(2.0);
        m.click = false;
        eq(require('modules.chat.clip').selectionText(selTab.view, chat.C.sel), line.plain, 'the line from its time');
        chat.C.sel = nil;
    end);
end);

test('Paste opens the line with the clipboard, cleaned for the game', function ()
    local saved, savedIn = chat.C.openWith, chat.C.input[1];
    chat.C.openWith, chat.C.input[1] = nil, 'hey ';
    with({ GetClipboardText = function () return 'caf\195\169 \226\128\156ok\226\128\157\r\nあ\240\159\152\128!'; end }, function ()
        eq(chat.paste(), true);
    end);
    eq(chat.C.openWith, 'hey cafe "ok" あ!', 'accents, quotes, line break, emoji');
    chat.C.openWith, chat.C.input[1] = saved, savedIn;
end);

test('Ctrl+V while not typing pastes into a new line; the V never reaches the game', function ()
    local savedKey, saved = chat.keyDown, chat.C.openWith;
    chat.C.openWith = nil; chat.C.typing = false; chat.C.suppress = false; chat.C.opening = nil;
    chat.keyDown = function (vk) return vk == 0x11; end
    local kd = { key = 0x2F, down = true, blocked = false };
    chat.key_data(kd);
    eq(kd.blocked, true, 'blocked'); eq(chat.C.pasteNow, true);
    local wm = { wparam = 0x56, lparam = 0, blocked = false };
    chat.key(wm);
    eq(wm.blocked, true, 'its window message too');
    chat.keyDown = savedKey;
    with({ GetClipboardText = function () return '/p hi'; end }, function () chat.draw(2.0); end);
    eq(chat.C.pasteNow, nil);
    eq(chat.C.setText, '/p hi', 'the line opens with it');
    chat.C.setText, chat.C.opening, chat.C.suppress = nil, nil, false;
    chat.C.openWith = saved;
end);

test('a pasted line is cleaned where it is typed, the cursor kept', function ()
    local saved = chat.C.input[1];
    chat.C.input[1] = 'a\tb\226\128\156c';    -- a, tab, b, a curly quote, c
    chat.C.cursor = 6;                          -- after the quote
    chat.cleanInput();
    eq(chat.C.setText, 'a b"c');
    eq(chat.C.setCursor, 4);
    chat.C.setText, chat.C.setCursor = nil, nil;
    chat.C.input[1] = saved;
end);

test('a NUL-padded buffer (as Ashita gives it back) is not "cleaned" back to what the line opened with', function ()
    local saved = chat.C.input[1];
    local pad = ('\0'):rep(250);
    eq(chat.bufText('/abc' .. pad), '/abc');
    eq(chat.bufText(nil), '');
    -- typed "/abc" after "/" opened the line: Ashita hands back 256 bytes, NULs after the text
    chat.C.input[1] = '/abc' .. pad;
    chat.C.cursor = 4;
    chat.cleanInput();
    eq(chat.C.setText, nil, 'nothing to clean: the typing stays');
    -- drawn: the buffer read back is cut at its first NUL
    frame.typed, frame.inputActive = '/abc' .. pad, true;
    chat.draw(2.0);
    frame.typed, frame.inputActive = nil, false;
    eq(chat.C.input[1], '/abc');
    eq(chat.C.setText, nil);
    chat.C.input[1] = saved;
    chat.C.setText, chat.C.setCursor, chat.C.typing, chat.C.opening = nil, nil, false, nil;
end);

test('the wheel over the scrollbar scrolls the log', function ()
    chat.C.store:setActive(chat.C.store.tabs[2]);   -- Battle: many lines
    frame.maxY, frame.scrollY = 5000, 2000;
    local scrolled;
    with({
        IsItemHovered = function () return true; end,
        GetIO = function () return { DisplaySize = { x = 3840, y = 2160 }, MouseWheel = 1 }; end,
        SetNextWindowScroll = function (v) scrolled = v[2]; end,
    }, function ()
        chat.draw(2.0);
        local tab = chat.C.store.tabs[2];
        eq(tab.scrollTo ~= nil and tab.scrollTo < 2000, true, 'up a few lines');
        chat.draw(2.0);
        eq(scrolled ~= nil and scrolled < 2000, true, 'applied as the log begins');
    end);
    frame.maxY, frame.scrollY = 0, 0;
end);

test('the corner arrow resizes from the top right; its bottom-left stays put', function ()
    local lim = { minW = 260, minH = 200, sw = 1920, sh = 1080 };
    local b = chat.growBox({ x = 10, y = 500, w = 400, h = 300 }, 600, 450, lim);
    eq(b.x, 10); eq(b.y, 350); eq(b.w, 600); eq(b.h, 450);
    b = chat.growBox({ x = 10, y = 500, w = 400, h = 300 }, 100, 5000, lim);
    eq(b.w, 260, 'no narrower than the smallest'); eq(b.h, 800, 'no higher than the screen'); eq(b.y, 0);
    b = chat.growBox({ x = 1800, y = 500, w = 100, h = 300 }, 900, 100, lim);
    eq(b.w, 260, 'the smallest even near the edge'); eq(b.h, 200);
    -- double-click: expands, double-click again: back
    with({
        IsItemHovered = function () return true; end,
        IsMouseDoubleClicked = function (b) return b == 0; end,
    }, function ()
        chat.C.expandFrom = nil;
        chat.draw(2.0);
        eq(chat.C.expandFrom, 320, 'expanded from the height it had');
        chat.draw(2.0);
        eq(chat.C.expandFrom, nil, 'and back');
    end);
end);

-- ---------------------------------------------------------------- the tab limit
test('four tabs to start, FFXIV\'s limit', function ()
    eq(#chat.DEFAULT_TABS, chat.MAX_TABS); eq(chat.MAX_TABS, 4);
end);

test('+ is greyed at the limit; tabs past it are kept, and drawn', function ()
    local store = chat.C.store;
    local saved = {};
    for k, t in ipairs(store.tabs) do saved[k] = t; end
    -- below the limit: + adds a tab
    store.tabs = { saved[1], saved[2] };
    local lastId;
    local over = {
        InvisibleButton = function (id) lastId = id; return false; end,
        IsItemClicked = function (b) return b == 0 and lastId == '##xihq_addtab'; end,
    };
    local savedSave = settings.tabs_json;
    with(over, function () chat.draw(2.0); end);
    eq(#store.tabs, 3, 'added');
    eq(chat.canAddTab(), true);
    -- at the limit: nothing is added, and it says why
    store.tabs[4] = saved[3];
    local ok, why = chat.canAddTab();
    eq(ok, false); eq(why, 'Tab limit reached');
    with(over, function () chat.draw(2.0); end);
    eq(#store.tabs, 4, 'not added at the limit');
    -- tabs saved before the limit: all kept and drawn, + still grey
    for k = 1, 8 do store.tabs[k] = store.tabs[k] or { name = 'Linkshell number ' .. k, filter = {}, view = {}, unread = 0 }; end
    with(over, function () chat.draw(2.0); chat.draw(1.0); end);
    eq(#store.tabs, 8, 'eight kept');
    store.tabs = saved;
    store:setActive(saved[1]);
    settings.tabs_json = savedSave;
end);

test('tabs save as json', function ()
    chat.saveTabs();
    eq(settings.tabs_json:find('"Battle"', 1, true) ~= nil, true);
end);

-- ---------------------------------------------------------------- auto-translate phrases
do
    local at = require('modules.chat.autotrans');
    local function u32(n) return string.char(n % 256, math.floor(n / 256) % 256, 0, 0); end
    local function block(g, name, list)
        local body = {};
        for i, p in ipairs(list) do body[#body + 1] = string.char(2, 2, g, i, #p + 1) .. p .. '\0'; end
        body = table.concat(body);
        return string.char(2, 2, g, 0) .. name .. ('\0'):rep(32 - #name) .. name .. ('\0'):rep(32 - #name)
            .. u32(#list) .. u32(#body) .. body;
    end
    chat.C.atDb = at.parse(block(1, 'Greetings', { 'Hello!', 'Good night!' }) .. block(16, 'Jobs', { 'Red Mage', 'Black Mage' }));
end

-- The line typed so far, the cursor at its end; key: 'tab', 'up', 'down' or 'enter' pressed this frame.
local function typeLine(text, key)
    local C = chat.C;
    C.input[1] = text;
    C.cursor = #text;
    frame.inputActive = true;
    local over = {
        InputTextWithHint = function (_, _, buf, _, _, cb)
            local data = { BufTextLen = #buf[1], CursorPos = #buf[1],
                DeleteChars = function () buf[1] = ''; end, InsertChars = function (_, _, t) buf[1] = t; end };
            if key == 'tab' then
                data.EventFlag = ImGuiInputTextFlags_CallbackCompletion; cb(data);
            elseif key == 'up' or key == 'down' then
                data.EventFlag = ImGuiInputTextFlags_CallbackHistory;
                data.EventKey = key == 'up' and ImGuiKey_UpArrow or ImGuiKey_DownArrow;
                cb(data);
            elseif C.setText ~= nil then
                data.EventFlag = ImGuiInputTextFlags_CallbackAlways; cb(data);
            end
            return key == 'enter';
        end,
        GetTextLineHeightWithSpacing = function () return 20; end,
    };
    with(over, function () chat.draw(2.0); end);
    return C.input[1];
end
local function listed()
    local a = chat.C.at;
    local out = {};
    for _, r in ipairs(a and (a.cats or a.items) or {}) do out[#out + 1] = r.name or r.text; end
    return table.concat(out, '|');
end
local function closeLine()
    frame.inputActive = false;
    chat.C.input[1], chat.C.setText, chat.C.setCursor, chat.C.at = '', nil, nil, nil;
    chat.draw(2.0);
end

test('after a {, the phrases that match are listed; Tab puts the one picked in', function ()
    chat.C.state.channel = 'party';
    typeLine('hi {he');
    eq(listed(), 'Hello!');
    eq(typeLine('hi {he', 'tab'), 'hi {Hello!} ');
    eq(chat.C.at, nil, 'the list closes');
    closeLine();
end);

test('Up and Down move in the list (not the history); Enter picks instead of sending', function ()
    local before = #sent;
    typeLine('{mage');
    eq(listed(), 'Red Mage|Black Mage');
    typeLine('{mage', 'down');
    eq(chat.C.at.sel, 2);
    eq(chat.C.histPos, 0, 'history untouched');
    eq(typeLine('{mage', 'enter'), '{Black Mage} ', 'Enter picked');
    eq(#sent, before, 'nothing sent');
    closeLine();
end);

test('a { alone lists the categories; picking one lists its phrases', function ()
    typeLine('{');
    eq(listed(), 'Greetings|Jobs');
    typeLine('{', 'down');
    typeLine('{', 'tab');
    eq(listed(), 'Red Mage|Black Mage', 'the category\'s');
    eq(typeLine('{', 'tab'), '{Red Mage} ');
    closeLine();
end);

test('Tab on a word no name completes lists the phrases for it', function ()
    typeLine('good');
    eq(listed(), '', 'no list while typing a plain word');
    typeLine('good', 'tab');
    eq(listed(), 'Good night!');
    eq(typeLine('good', 'tab'), '{Good night!} ');
    closeLine();
end);

test('phrases go out as the game\'s codes', function ()
    chat.C.state.channel = 'party';
    typeLine('{Hello!} all {Red Mage}', 'enter');
    eq(sent[#sent], '/party \253\2\2\1\1\253 all \253\2\2\16\1\253');
    closeLine();
    typeLine('{nope} x', 'enter');
    eq(sent[#sent], '/party {nope} x', 'braces that are no phrase are sent as typed');
    closeLine();
end);

-- ---------------------------------------------------------------- tabs in windows of their own
local function threeTabs()
    local store = chat.C.store;
    local saved = {};
    for k, t in ipairs(store.tabs) do saved[k] = t; end
    store.tabs = { saved[1], saved[2], saved[3] };   -- General, Battle, Party
    for _, t in ipairs(store.tabs) do t.win, t.ws = nil, nil; end
    store:setActive(saved[1]);
    return saved, function ()
        for _, t in ipairs(saved) do t.win, t.ws = nil, nil; end
        store.tabs = saved;
        store:setActive(saved[1]);
        chat.C.pull = nil;
    end;
end

test('Split into window: out of the bar, its place kept with the tabs; Merge back puts it in view', function ()
    local saved, restore = threeTabs();
    local store = chat.C.store;
    store:setActive(saved[3]);
    eq(chat.splitTab(saved[3], { x = 100, y = 80, w = 400, h = 250 }), true);
    eq(saved[3].active, false, 'the split tab leaves the bar');
    eq(saved[1].active, true, 'the bar shows the first left in it');
    local defs = store:tabDefs();
    eq(defs[3].win.w, 400, 'its place and size saved'); eq(defs[3].win.x, 100); eq(defs[1].win, nil);
    chat.draw(2.0); chat.draw(1.0);
    eq(saved[3].ws ~= nil and saved[3].ws.placed, true, 'drawn in its own window');
    eq(chat.splitTab(saved[2]), true, 'a second one');
    local ok, why = chat.splitTab(saved[1]);
    eq(ok, false, 'the last tab in the bar stays'); eq(why ~= nil, true);
    chat.draw(2.0);
    eq(chat.mergeTab(saved[3]), true);
    eq(saved[3].win, nil); eq(saved[3].active, true, 'back, and in view');
    restore();
end);

test('dragging a tab out of the bar gives it a window that follows the mouse; let go over the bar, it goes back',
    function ()
    local saved, restore = threeTabs();
    local lastId;
    local mouse = { x = 200, y = 280, down = true };
    local over = {
        InvisibleButton = function (id) lastId = id; return false; end,
        IsItemActive = function () return lastId == '##xihq_tab3'; end,
        GetMousePos = function () return mouse.x, mouse.y; end,
        IsMouseDown = function () return mouse.down; end,
    };
    with(over, function ()
        chat.draw(2.0);                                   -- pressed on Party in the bar
        eq(saved[3].win, nil, 'not yet');
        mouse.y = 100; chat.draw(2.0);                    -- dragged up, out of the bar
        eq(saved[3].win ~= nil, true, 'split');
        eq(chat.C.pull ~= nil, true, 'following the mouse');
        mouse.x, mouse.y = 260, 90; chat.draw(2.0);
        mouse.x, mouse.y, mouse.down = 200, 280, false;   -- dropped back on the bar
        chat.draw(2.0);
        eq(saved[3].win, nil, 'back in the bar'); eq(saved[3].active, true);
        eq(chat.C.pull, nil);
    end);
    -- the first tab moves the window instead
    mouse.x, mouse.y, mouse.down = 200, 280, true;
    over.IsItemActive = function () return lastId == '##xihq_tab1'; end;
    with(over, function ()
        chat.draw(2.0);
        mouse.y = 100; chat.draw(2.0);
        eq(saved[1].win, nil, 'General is not split');
    end);
    chat.C.moving = nil;
    restore();
end);

test('Tab opens the list for the word typed, names first in it; Tab on nothing lists the categories', function ()
    chat.C.names = { 'Goodwin' };
    typeLine('hi goo', 'tab');
    eq(listed(), 'Goodwin|Good night!', 'the name, then the phrases');
    eq(typeLine('hi goo', 'tab'), 'hi Goodwin ', 'a name goes in without braces');
    closeLine();
    typeLine('', 'tab');
    eq(listed(), 'Greetings|Jobs', 'nothing typed: the categories');
    typeLine('', 'tab');
    eq(typeLine('', 'tab'), '{Hello!} ', 'a category, then its first phrase');
    closeLine();
    typeLine('hi ', 'tab');
    eq(listed(), 'Greetings|Jobs', 'after a space too');
    closeLine();
    chat.C.names = {};
end);

test('an item named in a line shows its tooltip when hovered', function ()
    local store = chat.C.store;
    local tab = store:addTab({ name = 'Items', channels = { 'unity' } });
    textIn(212, '{Potion} anyone? I have a Rho');
    store:setActive(tab);
    local line = tab.view[#tab.view];
    local shown;
    local savedBy, savedTip = chat.itemByName, chat.itemTip;
    chat.itemByName = function (name) return ({ Potion = 4112 })[name]; end
    chat.itemTip = function (id) shown = id; end
    local m = { x = 10, y = 30 };
    with({ GetMousePos = function () return m.x, m.y; end }, function ()
        chat.draw(2.0);
        m.x = 10 + 8 * ((line.tsLen or 0) + 3);   -- over "Potion"
        m.y = 10 + (tab.short or 0) + 21 * tab.rows.starts[#tab.view] + 5;   -- on its row (rows 21 px here)
        chat.draw(2.0);
        eq(shown, 4112, 'its tooltip');
        eq(chat.C.hoverItem and chat.C.hoverItem.name, 'Potion');
        shown = nil;
        m.x = 10 + 8 * ((line.tsLen or 0) + 14);  -- over "anyone"
        chat.draw(2.0);
        eq(shown, nil, 'not over an item');
    end);
    chat.itemByName, chat.itemTip = savedBy, savedTip;
    for k, t in ipairs(store.tabs) do if t == tab then table.remove(store.tabs, k); break; end end
    store:setActive(store.tabs[1]);
end);

test('tabs in their own windows grow and shrink with XIHQ\'s sizes, their bottom-left kept', function ()
    local saved, restore = threeTabs();
    local realWm = package.loaded['modules.ui.wm'];
    local F = 1;
    package.loaded['modules.ui.wm'] = { chatSize = function () return F; end };
    local sized = {};
    local ok, err = pcall(function ()
        with({ SetNextWindowSize = function (v) sized[#sized + 1] = v[1] .. 'x' .. v[2]; end }, function ()
            chat.splitTab(saved[3], { x = 100, y = 80, w = 400, h = 200 });
            chat.draw(2.0); chat.draw(2.0);
            sized = {};
            F = 1.5;
            chat.draw(2.0);
        end);
        -- every window here is the stand-in's 620 x 320: the log's and the split tab's both grow to 930 x 480
        local n = 0;
        for _, v in ipairs(sized) do if v == '930x480' then n = n + 1; end end
        eq(n, 2, 'the log and the split tab: ' .. table.concat(sized, ' '));
    end);
    package.loaded['modules.ui.wm'] = realWm;
    restore();
    if not ok then error(err, 0); end
end);

test('the resize arrow sits in the panel\'s very corner, its own and a split tab\'s; hovered, the resize cursor', function ()
    local saved, restore = threeTabs();
    local lastId, cursor;
    local ok, err = pcall(function ()
        with({
            InvisibleButton = function (id) lastId = id; return false; end,
            IsItemHovered = function () return lastId == '##xihq_grow'; end,
            SetMouseCursor = function (c) cursor = c; end,
        }, function ()
            chat.splitTab(saved[3], { x = 100, y = 80, w = 400, h = 200 });
            chat.draw(2.0); chat.draw(2.0);
        end);
        local b, g = chat.C.lastBox, chat.C.gripBox;
        eq(g ~= nil, true, 'drawn');
        eq(g[3], b.x + b.w, 'flush right'); eq(g[2], b.y, 'flush top');
        eq(g[3] - g[1] > 0 and g[4] - g[2] == g[3] - g[1], true, 'a square');
        local ws = saved[3].ws;
        eq(ws.gripBox[3], ws.lastBox.x + ws.lastBox.w, 'the split tab\'s too'); eq(ws.gripBox[2], ws.lastBox.y);
        eq(cursor, ImGuiMouseCursor_ResizeNESW or 5, 'the resize cursor while hovered');
    end);
    restore();
    if not ok then error(err, 0); end
end);

test('typed text in its channel\'s colour; no hint while typing', function ()
    local channels = require('modules.chat.channels');
    local function same(a, b) return a[1] == b[1] and a[2] == b[2] and a[3] == b[3]; end
    chat.C.state.channel = 'say';
    eq(same(chat.typedColor('hello'), channels.info.say.color), true, 'the line\'s channel');
    eq(same(chat.typedColor('/p on my way'), channels.info.party.color), true, 'a /p before it');
    eq(same(chat.typedColor('/t Pal hi'), channels.info.tell.color), true, 'a tell');
    eq(same(chat.typedColor('/echo hi'), channels.info.say.color), false, 'another command: plain');
    -- drawn: the text colour pushed for the line is the channel's, and the empty line says nothing while typed in
    local pushed, hintSeen = {}, nil;
    chat.C.state.channel = 'party';
    with({
        PushStyleColor = function (idx, c) pushed[#pushed + 1] = c; end,
        InputTextWithHint = function (_, hint) hintSeen = hint; return false; end,
        IsItemActive = function () return true; end,
    }, function ()
        chat.C.input[1] = 'hi';
        chat.draw(2.0); chat.draw(2.0);
    end);
    local party = channels.info.party.color;
    local found = false;
    for _, c in ipairs(pushed) do if c[1] == party[1] and c[2] == party[2] and c[3] == party[3] then found = true; end end
    eq(found, true, 'party\'s colour pushed for the line');
    eq(hintSeen, '', 'no hint while typing');
    chat.C.input[1], chat.C.typing = '', false;
    frame.inputActive = false;
    chat.draw(2.0);
    chat.C.state.channel = 'party';
end);


test('the chat leaves ImGui\'s stacks whole each frame: idle, a split tab, typing, the history keys, the log hidden', function ()
    local guard = require('modules.ui.imguard');
    guard.install();   -- on in game before the chat draws (widgets.lua); its real calls: the counts above
    local saved, restore = threeTabs();
    local problems = #guard.problems;
    local bad = {};
    local function frameOf(what)
        guard.frameStart();
        reached.pushes, reached.begun, reached.total, reached.opened = {}, {}, 0, 0;
        chat.draw(2.0);
        if reached.total == 0 or reached.opened == 0 then bad[#bad + 1] = what .. ': nothing drawn'; end
        -- whole before the guard's end of frame: nothing left for it to close
        for k, n in pairs(reached.pushes) do if n ~= 0 then bad[#bad + 1] = ('%s: Push%s %+d'):format(what, k, n); end end
        for k, n in pairs(reached.begun) do if n ~= 0 then bad[#bad + 1] = ('%s: %s %+d'):format(what, k, n); end end
        guard.frameEnd();
    end
    local ok, err = pcall(function ()
        frameOf('idle'); frameOf('idle, a frame on');
        chat.splitTab(saved[3], { x = 100, y = 80, w = 400, h = 200 });
        frameOf('a split tab'); frameOf('a split tab, a frame on');
        frame.inputActive = true; chat.C.input[1] = 'hi';
        frameOf('typing'); frameOf('typing, a frame on');
        frame.histKey = ImGuiKey_UpArrow; frameOf('typing, the up arrow'); frame.histKey = nil;
        frame.inputActive = false; chat.C.input[1] = '';
        frameOf('done typing');
        chat.setLogHidden(true); frameOf('the log hidden');
        chat.setLogHidden(false); frameOf('the log back');
    end);
    frame.inputActive, frame.histKey = false, nil;
    chat.C.input[1], chat.C.typing = '', false;
    pcall(chat.setLogHidden, false);
    restore();
    if not ok then error(err, 0); end
    eq(#bad, 0, table.concat(bad, '; '));
    eq(#guard.problems, problems, 'nothing for the guard to put right: ' .. table.concat(guard.problems, '; ', problems + 1));
end);

test('npc speech in the log as "Name: words"; others listening get the game\'s own line', function ()
    local heard;
    chat.listeners.speakerTest = function (mode, plain) if mode == 142 then heard = plain; end end;
    textIn(142, "Selele : Hmmm, that's quite a lot to cover...");
    chat.listeners.speakerTest = nil;
    local line = chat.C.store.lines[#chat.C.store.lines];
    eq(line.plain, "Selele: Hmmm, that's quite a lot to cover...");
    eq(line.sender, nil, 'npc: no sender');
    eq(heard, "Selele : Hmmm, that's quite a lot to cover...", 'the listener');
    textIn(9, 'Pal : hello there');
    line = chat.C.store.lines[#chat.C.store.lines];
    eq(line.plain, 'Pal: hello there'); eq(line.channel, 'say'); eq(line.sender, 'Pal', 'say: its sender still read');
end);


test('a tab dragged along the strip shows its ghost; a few px off the strip, its own window; over the strip again, '
    .. 'the strip lit; let go there, back', function ()
    local saved, restore = threeTabs();
    local lastId;
    local fgRects = 0;
    local fg = setmetatable({ AddRect = function () fgRects = fgRects + 1; end },
        { __index = function () return function () end; end });
    local mouse = { x = 200, y = 0, down = true };
    local ok, err = pcall(function ()
        chat.draw(2.0);
        local r = chat.C.barRect;
        local mid = (r[2] + r[4]) / 2;
        mouse.y = mid;
        with({
            InvisibleButton = function (id) lastId = id; return false; end,
            IsItemActive = function () return lastId == '##xihq_tab3'; end,
            GetMousePos = function () return mouse.x, mouse.y; end,
            IsMouseDown = function () return mouse.down; end,
            GetForegroundDrawList = function () return fg; end,
        }, function ()
            chat.draw(2.0);                                     -- pressed on Party
            mouse.x = 240; chat.draw(2.0);                      -- along the strip
            eq(saved[3].win, nil, 'still in the strip');
            eq(chat.C.ghost ~= nil and chat.C.ghost.tab, saved[3], 'its ghost');
            mouse.y = r[2] - 3; chat.draw(2.0);                  -- just over its edge
            eq(saved[3].win, nil, 'a few px is not out');
            mouse.y = r[2] - 40; chat.draw(2.0);                 -- off the strip
            eq(saved[3].win ~= nil, true, 'its own window');
            eq(chat.C.ghost, nil, 'no ghost once out');
            mouse.y = mid; chat.draw(2.0);                       -- back over the strip
            eq(chat.C.dropTab, saved[3], 'over the strip');
            fgRects = 0; chat.draw(2.0);
            eq(fgRects > 0, true, 'the strip lit');
            mouse.down = false; chat.draw(2.0);
            eq(saved[3].win, nil, 'back'); eq(chat.C.dropTab, nil);
        end);
    end);
    chat.C.moving, chat.C.pullFrom, chat.C.ghost = nil, nil, nil;
    restore();
    if not ok then error(err, 0); end
end);

test('no grip: the empty parts of a window\'s bottom bar move it, the log\'s and a tab window\'s', function ()
    local saved, restore = threeTabs();
    local lastId, cursor, cur;
    local rects, ids = {}, {};
    local mouse = { x = 0, y = 0, down = false };
    local placed = {};
    local ok, err = pcall(function ()
        chat.splitTab(saved[3], { x = 100, y = 80, w = 400, h = 200 });
        local function frame()
            placed, ids = {}, {};
            chat.draw(2.0);
        end
        local function hit(id)
            local r = rects[id];
            return r and mouse.x >= r[1] and mouse.x <= r[3] and mouse.y >= r[2] and mouse.y <= r[4];
        end
        local active, want = nil, '##xihq_barmove';   -- (the stand-in windows all sit at 0, 0: one bar at a time)
        with({
            SetCursorScreenPos = function (pos) cur = { pos[1], pos[2] }; end,
            InvisibleButton = function (id, size)
                lastId = id; ids[#ids + 1] = id;
                if cur then rects[id] = { cur[1], cur[2], cur[1] + size[1], cur[2] + size[2] }; end
                if mouse.down and active == nil and hit(id) and id == want then
                    active = id;
                end
                if not mouse.down then active = nil; end
                return false;
            end,
            IsItemActive = function () return lastId == active; end,
            IsItemHovered = function () return hit(lastId) or false; end,
            SetMouseCursor = function (c) cursor = c; end,
            GetMousePos = function () return mouse.x, mouse.y; end,
            IsMouseDown = function () return mouse.down; end,
            SetNextWindowPos = function (pos) placed[#placed + 1] = { pos[1], pos[2] }; end,
        }, function ()
            frame(); frame();
            eq(chat.C.handleBox, nil, 'no grip');
            local all = table.concat(ids, ' ');
            eq(all:find('##xihq_move', 1, true), nil, 'no grip button: ' .. all);
            local r = rects['##xihq_barmove'];
            eq(r ~= nil, true, 'the log\'s bar');
            local br = chat.C.barRect;
            eq(r[1], br[1], 'from the bar\'s left end'); eq(r[3], br[3], 'to its right');
            eq(rects['##xihq_sbarmove'] ~= nil, true, 'the tab window\'s bar');
            -- the log, by its bar's round left end
            local b = chat.C.lastBox;
            mouse.x, mouse.y, mouse.down = r[1] + 2, (r[2] + r[4]) / 2, true;
            frame();
            mouse.x, mouse.y = mouse.x + 60, mouse.y + 30;
            frame(); frame();
            eq(cursor, ImGuiMouseCursor_ResizeAll or 2, 'the move cursor');
            local moved = false;
            for _, q in ipairs(placed) do if q[1] == b.x + 60 and q[2] == b.y + 30 then moved = true; end end
            eq(moved, true, 'the log moved with the mouse');
            mouse.down = false; frame(); frame();
            eq(chat.C.moving, nil, 'let go');
            -- the tab's window, by its bar's right end, let go over the log's tabs: moved, not merged
            local sr = rects['##xihq_sbarmove'];
            want = '##xihq_sbarmove';
            local sb = saved[3].ws.lastBox;
            mouse.x, mouse.y, mouse.down = sr[3] - 2, (sr[2] + sr[4]) / 2, true;
            frame();
            br = chat.C.barRect;
            local tx, ty = (br[1] + br[3]) / 2, (br[2] + br[4]) / 2;
            local dx, dy = tx - mouse.x, ty - mouse.y;
            mouse.x, mouse.y = tx, ty;
            frame();
            eq(chat.C.dropTab, nil, 'the log\'s tabs not lit');
            frame();   -- (the move applies as the window begins, next frame)
            moved = false;
            for _, q in ipairs(placed) do if q[1] == sb.x + dx and q[2] == sb.y + dy then moved = true; end end
            eq(moved, true, 'the tab window moved with the mouse');
            mouse.down = false; frame();
            eq(saved[3].win ~= nil, true, 'not merged back');
        end);
    end);
    chat.C.moving = nil;
    for _, t in ipairs(saved) do if t.ws then t.ws.moving = nil; end end
    restore();
    if not ok then error(err, 0); end
end);

test('the tab limit counts tabs in windows of their own; their windows saved with the tabs', function ()
    local saved, restore = threeTabs();
    local store = chat.C.store;
    local ok, err = pcall(function ()
        store:addTab({ name = 'Fourth', channels = { 'say' } });
        chat.splitTab(saved[3], { x = 100, y = 80, w = 400, h = 200 });
        local can, why = chat.canAddTab();
        eq(can, false, 'four in all'); eq(why, 'Tab limit reached');
        local defs = store:tabDefs();
        local fresh = require('modules.chat.store').new and require('modules.chat.store').new() or nil;
        if fresh then
            for _, d in ipairs(defs) do fresh:addTab(d); end
            eq(fresh.tabs[3].win ~= nil and fresh.tabs[3].win.x, 100, 'restored where it was');
            eq(fresh.tabs[1].win, nil);
        end
    end);
    restore();
    if not ok then error(err, 0); end
end);

test('classic mode: the chat leaves every line to the game\'s log, unblocked and unchanged; XIHQ\'s log still keeps '
    .. 'them, and back on takes them again', function ()
    local classic = require('modules.classic');
    local s = { chat = settings, camera = { enabled = true }, keys = { enabled = true }, ui = { enabled = true } };
    local heard = 0;
    chat.listeners.classicTest = function () heard = heard + 1; end;
    local ok, err = pcall(function ()
        eq(classic.switch(s, true), true, 'off');
        eq(settings.enabled, false);
        local before = #chat.C.store.lines;
        for _, l in ipairs({ { 123, 'You will be logged out in 30 seconds.' }, { 36, 'The Goblin hits you.' },
            { 9, 'Pal : hello' }, { 13, '(Pal) words' }, { 12, 'Pal>> a tell' }, { 142, 'Selele : Hmm.' },
            { 150, 'Halver : Welcome.' }, { 190, 'You are now selecting by region.' }, { 212, '{Rho} words' } }) do
            local e = textIn(l[1], l[2]);
            eq(e.blocked, false, l[2] .. ': blocked');
            eq(e.message_modified, l[2], l[2] .. ': changed');
        end
        eq(#chat.C.store.lines > before, true, 'XIHQ\'s log kept them');
        eq(chat.C.store.lines[#chat.C.store.lines].plain, '{Rho} words');
        eq(heard, 0, 'nobody else told: XIHQ is off');
        eq(classic.switch(s, false), true, 'on');
        eq(textIn(9, 'Pal : back').blocked, true, 'on again: the game\'s log hidden again');
    end);
    chat.listeners.classicTest = nil;
    settings.enabled = true;
    if not ok then error(err, 0); end
end);

test('Esc that closes the input line is that line\'s: its press, read late, reaches neither the game nor the System '
    .. 'menu', function ()
    chat.C.typing = true;
    chat.standDown();                                   -- the line closes (as Esc in it does)
    chat.C.suppress = false;                            -- a quick tap: the key state showed it up already
    local press = { key = 0x01, down = true, blocked = false };
    chat.key_data(press);
    eq(press.blocked, true, 'the press, read after the line closed');
    local wm = { wparam = 0x1B, lparam = 0x00010001, blocked = false };
    chat.key(wm);
    eq(wm.blocked, true, 'its window message too');
    local release = { key = 0x01, down = false, blocked = false };
    chat.key_data(release);
    eq(release.blocked, true, 'and its release');
    -- a moment later, Esc is a new press: the game's (or the System menu's)
    chat.C.closedAt = os.clock() - 1;
    local later = { key = 0x01, down = true, blocked = false };
    chat.key_data(later);
    eq(later.blocked, false, 'a later Esc');
    chat.key_data({ key = 0x01, down = false, blocked = false });
    chat.C.vkHeld[0x1B], chat.C.vkHeld[0x0D], chat.C.closedAt = nil, nil, nil;
end);

test('few lines sit at the bottom of a tall log; a log at its bottom stays there when resized', function ()
    local tab;
    for _, t in ipairs(chat.C.store.tabs) do if t.active and not t.win then tab = t; end end
    local view = { w = 600, h = 2000 };
    local dummies, scrolledDown = {}, 0;
    local scroll = { y = 0, max = 0 };
    with({
        GetContentRegionAvail = function () return view.w, view.h; end,
        Dummy = function (sz) dummies[#dummies + 1] = sz[2]; end,
        GetScrollY = function () return scroll.y; end,
        GetScrollMaxY = function () return scroll.max; end,
        SetScrollHereY = function () scrolledDown = scrolledDown + 1; end,
    }, function ()
        chat.draw(2.0); chat.draw(2.0);
        eq(tab.short > 0, true, 'room left over');
        local tall = false;
        for _, h in ipairs(dummies) do if h == 2000 then tall = true; end end
        eq(tall, true, 'the lines pushed down to the bottom: content as tall as the log');
        -- many lines, at the bottom; then the log made shorter: still at the bottom
        view.h = 100; scroll.y, scroll.max = 400, 400;
        chat.draw(2.0); chat.draw(2.0);
        eq(tab.short, 0, 'no room left over');
        eq(tab.stick, true, 'at the bottom');
        scrolledDown = 0;
        view.h = 60; scroll.max = 440;                -- shrunk: the same scroll is no longer the bottom
        chat.draw(2.0);
        eq(tab.stick, true, 'still at the bottom');
        eq(scrolledDown > 0, true, 'scrolled down to it');
        eq(tab.newLines or 0, 0, 'no "new lines" shown');
        scroll.y = 440;
        chat.draw(2.0); chat.draw(2.0); chat.draw(2.0);
        eq(tab.stick, true, 'and after');
        -- scrolled up by the reader, then resized: left where they put it
        scroll.y = 100;
        chat.draw(2.0); chat.draw(2.0); chat.draw(2.0);
        eq(tab.stick, false, 'reading back');
        scrolledDown = 0;
        view.h = 80; scroll.max = 420;
        chat.draw(2.0);
        eq(scrolledDown, 0, 'not pulled down');
    end);
    tab.stick, tab.wasView, tab.holdStick = true, nil, nil;
end);

test('switching tabs: a tab left at its bottom comes back at its bottom; one scrolled up, where it was left',
    function ()
    local saved, restore = threeTabs();
    local gen, bat = saved[1], saved[2];
    local scroll = { y = 0, max = 0 };
    local down = 0;
    local ok, err = pcall(function ()
        with({
            GetContentRegionAvail = function () return 600, 100; end,
            GetScrollY = function () return scroll.y; end,
            GetScrollMaxY = function () return scroll.max; end,
            SetScrollHereY = function () down = down + 1; scroll.y = scroll.max; end,
            SetNextWindowScroll = function (v) if v[2] >= 0 then scroll.y = math.min(v[2], scroll.max); end end,
        }, function ()
            local function show(tab, y, max)
                chat.C.store:setActive(tab);
                scroll.y, scroll.max = y, max;   -- the log's scroll is still the last tab's
                for _ = 1, 4 do chat.draw(2.0); end
            end
            show(gen, 400, 400);
            eq(gen.stick, true, 'General at its bottom');
            show(bat, 400, 60);                      -- Battle: fewer lines
            eq(bat.stick, true, 'Battle at its bottom');
            down = 0;
            show(gen, 60, 400);                      -- back: Battle's scroll, near General's top
            eq(down > 0, true, 'scrolled down');
            eq(gen.stick, true, 'General at its bottom again'); eq(scroll.y, 400);
            eq(gen.newLines or 0, 0, 'no "new lines"');
            -- scrolled up in General, away and back: where it was left
            scroll.y = 150;
            for _ = 1, 3 do chat.draw(2.0); end
            eq(gen.stick, false, 'reading back');
            show(bat, 150, 60);
            down = 0;
            show(gen, 60, 400);
            eq(down, 0, 'not pulled down');
            eq(scroll.y, 150, 'where it was left'); eq(gen.stick, false);
        end);
    end);
    for _, t in ipairs(saved) do t.holdStick, t.keptY, t.scrollTo = nil, nil, nil; t.stick = true; end
    restore();
    if not ok then error(err, 0); end
end);

test('Tab (ImGui\'s own focus) never opens the input line; the line is no Tab stop', function ()
    local stops = {};
    local savedKey = chat.keyDown;
    chat.keyDown = function (vk) return vk == 0x09; end   -- Tab held
    with({
        PushTabStop = function (on) stops[#stops + 1] = on; end,
        IsItemActive = function () return true; end,   -- ImGui handed the line the keyboard on its own
    }, function ()
        chat.C.typing, chat.C.openWith, chat.C.opening = false, nil, nil;
        local gen = chat.C.inputGen;
        chat.draw(2.0);
        eq(chat.C.typing, false, 'not typing');
        eq(chat.C.inputGen ~= gen, true, 'the line dropped');
        local off = false;
        for _, v in ipairs(stops) do if v == false then off = true; end end
        eq(off, true, 'no Tab stop');
    end);
    chat.keyDown = savedKey;
    -- opened by XIHQ (Enter, /, Space), it is the line's
    with({ IsItemActive = function () return true; end }, function ()
        chat.C.typing, chat.C.opening = false, 3;
        chat.draw(2.0);
        eq(chat.C.typing, true, 'opened: typing');
    end);
    chat.C.typing, chat.C.opening, chat.C.input[1] = false, nil, '';
    frame.inputActive = false;
    chat.draw(2.0);
    chat.C.suppress, chat.C.closeAt = false, nil;
end);

test('K.O. (the game\'s "dead" bar): Enter and / open XIHQ\'s line, and the game\'s own, opened anyway, is taken over',
    function ()
    local gs = require('lib.gamestate');
    local realE, realM, realOpen, realParsed = gs.event, gs.menu, chatManager.IsInputOpen, chatManager.GetInputTextParsed;
    local saved = chat.C.openWith;
    local ok, err = pcall(function ()
        gs.event = function () return false; end
        gs.menu = function () return 'dead'; end
        for _, k in ipairs({ { 0x39, '' }, { 0x35, '/' } }) do   -- (Space here: Enter opens only when set to)
            chat.C.openWith, chat.C.typing, chat.C.suppress, chat.C.opening = nil, false, false, nil;
            local e = { key = k[1], down = true, blocked = false };
            chat.key_data(e);
            eq(e.blocked, true, ('0x%X kept from the game'):format(k[1]));
            eq(chat.C.openWith, k[2], 'XIHQ\'s line opens');
        end
        -- the game's line, opened anyway over it: handed to XIHQ's
        chat.C.openWith, chat.takeover = nil, nil;
        local open, escs = 0, 0;
        chatManager.IsInputOpen = function () return open; end
        chatManager.GetInputTextParsed = function () return 'hi'; end
        local realClose = chat.closeGameLine;
        chat.closeGameLine = function () escs = escs + 1; end
        chat.takeGameLine();          -- closed, over "dead"
        open = 17;
        gs.menu = function () return 'inline'; end
        chat.takeGameLine();
        eq(escs, 1, 'taken over (an Esc for it)');
        chat.closeGameLine = realClose;
    end);
    gs.event, gs.menu, chatManager.IsInputOpen, chatManager.GetInputTextParsed = realE, realM, realOpen, realParsed;
    chat.C.openWith, chat.takeover, chat.C.suppress, chat.C.opening = saved, nil, false, nil;
    if not ok then error(err, 0); end
end);

test('closed, the input line is kept out of ImGui\'s Tab focusing with 1.92\'s item flag; opened by XIHQ or '
    .. 'typed in, it is not (its focusing goes by navigation)', function ()
    local had = rawget(_G, 'ImGuiItemFlags_NoTabStop');
    _G.ImGuiItemFlags_NoTabStop, _G.ImGuiItemFlags_NoNav = 1, 2;
    local pushed, popped, order = {}, 0, {};
    local lastId;
    with({
        PushItemFlag = function (f, on) pushed[#pushed + 1] = { f, on }; order[#order + 1] = 'push'; end,
        PopItemFlag = function () popped = popped + 1; order[#order + 1] = 'pop'; end,
        InputTextWithHint = function (id) lastId = id; order[#order + 1] = 'input'; return false; end,
    }, function ()
        chat.draw(2.0);
    end);
    eq(#pushed >= 1, true, 'pushed');
    eq(pushed[1][1], 1, 'NoTabStop only (NoNav keeps SetKeyboardFocusHere off it)'); eq(pushed[1][2], true);
    eq(popped, #pushed, 'popped as often');
    local s = table.concat(order, ',');
    eq(s:find('push,input,pop', 1, true) ~= nil, true, 'around the line: ' .. s);
    eq(lastId:find('##xihq_input', 1, true) ~= nil, true);
    -- '/' pressed: the frame it is focused, and the frames it takes to come up, and typing: no flag
    local function flagged(setup)
        pushed = {};
        with({
            PushItemFlag = function (f, on) pushed[#pushed + 1] = { f, on }; end,
            PopItemFlag = function () end,
            InputTextWithHint = function () return false; end,
        }, function () setup(); chat.draw(2.0); end);
        return #pushed > 0;
    end
    eq(flagged(function () chat.C.openWith = '/'; end), false, 'the frame XIHQ focuses it');
    eq(flagged(function () chat.C.opening = 3; end), false, 'while it comes up');
    chat.C.opening = nil; frame.inputActive = true; chat.draw(2.0);   -- active: typing from now
    eq(flagged(function () end), false, 'typing');
    frame.inputActive = false;
    chat.draw(2.0);
    eq(flagged(function () chat.C.typing, chat.C.opening, chat.C.openWith = false, nil, nil; end), true, 'closed again');
    _G.ImGuiItemFlags_NoTabStop, _G.ImGuiItemFlags_NoNav = had, nil;
    chat.C.input[1], chat.C.suppress, chat.C.closeAt = '', false, nil;
end);

test('the Enter that closes the last dialogue line (or a menu) never opens chat; Confirm on or off', function ()
    local ffi = require('ffi');
    local gs = require('lib.gamestate');
    local realE, realM, realFor = gs.event, gs.menu, chat.enterForGame;
    local saved = chat.C.openWith;
    settings.open_enter = true;
    local ev, menu = false, '';
    gs.event = function () return ev; end
    gs.menu = function () return menu; end
    local buf = ffi.new('uint8_t[256]');
    local function poll(enter) buf[0x1C] = enter and 0x80 or 0; chat.key_state({ data_raw = buf }); end
    local function later() chat.C.enterBusyAt = os.clock() - 1; end   -- a moment (past ENTER_QUIET) on
    for _, confirm in ipairs({ false, true }) do
        local what = confirm and 'Confirm on' or 'Confirm off';
        chat.C.openWith = nil; chat.C.typing = false; chat.C.suppress = false; chat.C.stateHeld = false;
        chat.C.enterFromBusy, chat.C.enterBusyAt = nil, nil;
        -- in the dialogue: Enter is the event's (Confirm on: the NPC still targeted, Enter Confirm's)
        chat.enterForGame = function () return confirm; end
        ev, menu = true, 'rem4line';
        poll(false);
        local d = { key = 0x1C, down = true, blocked = false };
        chat.key_data(d);
        eq(chat.C.openWith, nil, what .. ': the event has Enter');
        -- that press closed the last line: the event ends, the target is let go
        ev, menu = false, '';
        chat.enterForGame = function () return false; end
        local w = { wparam = 0x0D, lparam = 0x001C0001, blocked = false };
        chat.key(w);
        eq(chat.C.openWith, nil, what .. ': its window message, late, opens nothing');
        poll(true);
        eq(chat.C.openWith, nil, what .. ': held, in the key state: nothing');
        w = { wparam = 0x0D, lparam = 0x401C0001, blocked = false };
        chat.key(w);
        eq(chat.C.openWith, nil, what .. ': its repeat: nothing');
        chat.key_data({ key = 0x1C, down = false, blocked = false });
        poll(false);
        chat.key(({ wparam = 0x0D, lparam = 0xC01C0001, blocked = false }));
        eq(chat.C.openWith, nil, what .. ': its release: nothing');
        -- a quick press right after: still nothing
        chat.key_data({ key = 0x1C, down = true, blocked = false });
        eq(chat.C.openWith, nil, what .. ': a press just after');
        chat.key_data({ key = 0x1C, down = false, blocked = false });
        poll(false);
        -- a moment later, a fresh Enter opens chat as always
        later();
        local fresh = { key = 0x1C, down = true, blocked = false };
        chat.key_data(fresh);
        eq(chat.C.openWith, '', what .. ': a fresh Enter opens chat');
        eq(fresh.blocked, true, what .. ': kept from the game');
    end
    -- a game menu closed by Enter: the same
    chat.C.openWith = nil; chat.C.suppress = false; chat.C.stateHeld = false;
    chat.C.enterFromBusy, chat.C.enterBusyAt = nil, nil;
    menu = 'shop'; poll(false);
    chat.key_data({ key = 0x1C, down = true, blocked = false });
    menu = ''; poll(true);
    eq(chat.C.openWith, nil, "the menu's Enter");
    chat.key_data({ key = 0x1C, down = false, blocked = false }); poll(false);
    later();
    chat.key_data({ key = 0x1C, down = true, blocked = false });
    eq(chat.C.openWith, '', 'then Enter opens chat');
    -- nothing open before: Enter opens chat at once
    chat.C.openWith = nil; chat.C.suppress = false; chat.C.stateHeld = false;
    chat.key_data({ key = 0x1C, down = false, blocked = false }); poll(false); later();
    chat.key_data({ key = 0x1C, down = true, blocked = false });
    eq(chat.C.openWith, '', 'at once');
    gs.event, gs.menu, chat.enterForGame = realE, realM, realFor;
    settings.open_enter = false;
    chat.C.openWith = saved; chat.C.suppress = false; chat.C.stateHeld = false;
    chat.C.enterFromBusy, chat.C.enterBusyAt = nil, nil;
end);

test('the chat window\'s default box: about XIV\'s, growing with the size factor; Default puts it back', function ()
    local b = chat.defaultBox(1, 1920, 1080);
    eq(b.w, 480); eq(b.h, 240); eq(b.x, 19); eq(b.y, 1069 - 240, 'bottom 1% up');
    b = chat.defaultBox(4 / 3, 2560, 1440);
    eq(b.w, 640); eq(b.h, 320); eq(b.y + b.h, 1426);
    b = chat.defaultBox(2, 3840, 2160);
    eq(b.w, 960); eq(b.h, 480);
    -- a new window starts there (ImGui's first use)
    local firstPos, firstSize;
    with({
        SetNextWindowPos = function (pos, cond)
            if cond == ImGuiCond_FirstUseEver and not firstPos then firstPos = { pos[1], pos[2] }; end
        end,
        SetNextWindowSize = function (sz, cond)
            if cond == ImGuiCond_FirstUseEver and not firstSize then firstSize = { sz[1], sz[2] }; end
        end,
    }, function () chat.draw(1.0); end);
    local f = chat.C.lastF;
    local want = chat.defaultBox(f, 3840, 2160);
    eq(firstSize and firstSize[1] == want.w and firstSize[2] == want.h, true, 'first-use size');
    eq(firstPos and firstPos[1] == want.x and firstPos[2] == want.y, true, 'first-use place');
    -- the settings' Default: the window goes back there, the log's height forgotten
    settings.log_height = 900;
    local r = chat.resetBox();
    eq(chat.C.setBox, r); eq(r.w, want.w); eq(r.h, want.h);
    eq(settings.log_height, nil);
    chat.draw(1.0);
    eq(chat.C.setBox, nil, 'applied');
end);

test('the chat window on small screens: a new character gets the default box; any place is moved onto the screen',
    function ()
    local win = { x = 100, y = 1700, w = 1267, h = 648 };   -- imgui.ini's: another character's, at 4K
    local io = { DisplaySize = { x = 1280, y = 720 } };
    local down = false;
    local keep = { fresh = chat.C.fresh, placed = chat.C.placed, box = rawget(settings, 'box'), screen = chat.C.screen };
    local first = ImGuiCond_FirstUseEver;
    ImGuiCond_FirstUseEver = 4;   -- (told apart from Always here: ImGui's first use is imgui.ini's, which has one)
    local ok, err = pcall(function ()
        with({
            GetIO = function () return io; end,
            SetNextWindowPos = function (p, cond)
                if cond == ImGuiCond_Always then win.x, win.y = p[1], p[2]; end
            end,
            SetNextWindowSize = function (sz, cond)
                if cond == ImGuiCond_Always then win.w, win.h = sz[1], sz[2]; end
            end,
            GetWindowPos = function () return win.x, win.y; end,
            GetWindowSize = function () return win.w, win.h; end,
            IsMouseDown = function () return down; end,
        }, function ()
            local function onScreen(what)
                local sw, sh = io.DisplaySize.x, io.DisplaySize.y;
                eq(win.x >= 0 and win.y >= 0 and win.x + win.w <= sw and win.y + win.h <= sh, true,
                    ('%s: on the %dx%d screen (%d,%d %dx%d)'):format(what, sw, sh, win.x, win.y, win.w, win.h));
            end
            -- Petpal: a new character in the second client's 1280x720 window
            settings.box = nil;
            chat.C.fresh, chat.C.placed, chat.C.screen = true, nil, nil;
            chat.draw(1.0); chat.draw(1.0);
            local want = chat.defaultBox(chat.C.lastF, 1280, 720);
            eq(win.x == want.x and win.y == want.y and win.w == want.w and win.h == want.h, true,
                ('the default box for its own screen (%d,%d %dx%d)'):format(win.x, win.y, win.w, win.h));
            onScreen('new character');
            chat.draw(1.0);
            local kept = rawget(settings, 'box');
            eq(kept and kept.sw == 1280 and kept.sh == 720 and kept.x == want.x and kept.y == want.y, true,
                'its place kept in its own settings');

            -- a character from before (no place kept) at 1024x768: ImGui's place all on the screen is its own
            settings.box = nil;
            io.DisplaySize = { x = 1024, y = 768 };
            win = { x = 40, y = 300, w = 845, h = 432 };
            chat.C.fresh, chat.C.placed, chat.C.screen = false, nil, nil;
            chat.draw(1.0); chat.draw(1.0); chat.draw(1.0);
            eq(win.x == 40 and win.y == 300 and win.w == 845 and win.h == 432, true, 'its own place kept');
            eq(rawget(settings, 'box') and rawget(settings, 'box').x, 40, 'and kept in its settings from now on');
            -- ImGui's place off the bottom (Petpal's: another client's, from a bigger screen): the default box
            settings.box = nil;
            win = { x = 100, y = 1700, w = 1267, h = 648 };
            chat.C.fresh, chat.C.placed, chat.C.screen = false, nil, nil;
            chat.draw(1.0);
            eq(rawget(settings, 'box'), nil, 'another\'s place not kept');
            chat.draw(1.0); chat.draw(1.0);
            want = chat.defaultBox(chat.C.lastF, 1024, 768);
            eq(win.x == want.x and win.y == want.y and win.w == want.w and win.h == want.h, true,
                ('the default box for this screen (%d,%d %dx%d)'):format(win.x, win.y, win.w, win.h));
            onScreen('1024x768');
            -- bigger than the screen: no bigger than it
            win = { x = 0, y = 0, w = 1400, h = 900 };
            chat.draw(1.0); chat.draw(1.0);
            eq(win.w <= 1024 and win.h <= 768, true, 'no bigger than the screen');
            onScreen('too big');

            -- the screen changes (1920x1080 to 1280x720): kept by its anchor, still on the screen
            io.DisplaySize = { x = 1920, y = 1080 };
            win = { x = 19, y = 829, w = 480, h = 240 };      -- the default box at 1080p, bottom left
            chat.C.placed, chat.C.screen = true, nil;
            chat.draw(1.0); chat.draw(1.0);
            io.DisplaySize = { x = 1280, y = 720 };
            chat.draw(1.0); chat.draw(1.0);
            eq(win.x, 19, 'its left edge stays');
            eq(1080 - (829 + 240) == 720 - (win.y + win.h), true, 'its gap to the bottom stays');
            onScreen('1080p to 720p');
            -- at the bottom right, then a smaller screen: its gap to the right edge stays
            io.DisplaySize = { x = 1920, y = 1080 };
            chat.draw(1.0);
            win = { x = 1400, y = 800, w = 480, h = 240 };
            chat.draw(1.0); chat.draw(1.0);
            io.DisplaySize = { x = 1024, y = 768 };
            chat.draw(1.0); chat.draw(1.0);
            eq(1024 - (win.x + win.w), 1920 - (1400 + 480), 'its gap to the right edge stays');
            onScreen('bottom right to 1024x768');

            -- dragged off the edge: left there while held, back on once let go
            down = true;
            win.x = 900;
            chat.draw(1.0);
            eq(win.x, 900, 'held: where the mouse has it');
            down = false;
            chat.draw(1.0); chat.draw(1.0);
            onScreen('let go');

            -- its kept place, from a bigger screen: moved to this one on load
            settings.box = { x = 1900, y = 1100, w = 640, h = 320, sw = 2560, sh = 1440, f = chat.C.lastF };
            io.DisplaySize = { x = 1280, y = 720 };
            win = { x = 1900, y = 1100, w = 640, h = 320 };
            chat.C.fresh, chat.C.placed, chat.C.screen = false, nil, nil;
            chat.draw(1.0); chat.draw(1.0);
            eq(1280 - (win.x + win.w), 2560 - (1900 + 640), 'kept by its anchor: its gap to the right edge');
            eq(720 - (win.y + win.h), 1440 - (1100 + 320), 'and to the bottom');
            onScreen('kept place from 1440p');
        end);
    end);
    ImGuiCond_FirstUseEver = first;
    chat.C.fresh, chat.C.placed, chat.C.screen = keep.fresh, keep.placed, keep.screen;
    settings.box = keep.box;
    chat.C.setBox, chat.C.lastBox = nil, nil;
    if not ok then error(err, 0); end
end);

return results;
