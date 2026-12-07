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
    BeginTabItem = function (label) return label:find('###xifui_tab1', 1, true) ~= nil; end,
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

test('lines another add-on blocked are skipped', function ()
    local before = #chat.C.store.lines;
    textIn(9, 'Spam : buy gil', { blocked = true });
    eq(#chat.C.store.lines, before);
end);

test('shift-jis converts to utf-8', function ()
    textIn(9, 'Bob : \130\160');   -- Shift-JIS for あ
    local last = chat.C.store.lines[#chat.C.store.lines];
    eq(last.plain, 'Bob : あ');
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
    -- another game menu in the event (its choices): not even /
    chat.C.openWith = nil; chat.C.suppress = false;
    gs.menu = function () return 'query'; end
    sl = { key = 0x35, down = true, blocked = false };
    chat.key_data(sl);
    eq(chat.C.openWith, nil, 'not over a choice');
    gs.event, gs.menu = realE, realM;
    chat.C.openWith = saved;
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

test('tabs save as json', function ()
    chat.saveTabs();
    eq(settings.tabs_json:find('"Battle"', 1, true) ~= nil, true);
end);

return results;
