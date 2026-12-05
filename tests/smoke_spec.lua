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
    IsInputOpen = function () return false; end,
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
    GetWindowDrawList = function ()
        return { AddText = function () drawn.text = drawn.text + 1; end, AddRectFilled = function () end };
    end,
    IsWindowHovered = function () return true; end,
    InputTextWithHint = function (_, _, buf, _, _, cb)
        if frame.typed then buf[1] = frame.typed; end
        return frame.inputEntered;
    end,
    IsItemActive = function () return frame.inputActive; end,
    PushFont = function () end,
}, { __index = function () return function () return false; end; end });
package.loaded['imgui'] = imgui;
for _, k in ipairs({ 'ImGuiInputTextFlags_EnterReturnsTrue', 'ImGuiInputTextFlags_CallbackHistory',
        'ImGuiInputTextFlags_CallbackCompletion', 'ImGuiInputTextFlags_CallbackAlways', 'ImGuiKey_UpArrow',
        'ImGuiKey_DownArrow', 'ImGuiCol_Text', 'ImGuiCol_WindowBg', 'ImGuiCol_Border', 'ImGuiStyleVar_WindowRounding',
        'ImGuiStyleVar_WindowPadding', 'ImGuiWindowFlags_NoTitleBar', 'ImGuiWindowFlags_NoScrollbar',
        'ImGuiWindowFlags_NoCollapse', 'ImGuiWindowFlags_NoFocusOnAppearing', 'ImGuiWindowFlags_NoScrollWithMouse',
        'ImGuiHoveredFlags_ChildWindows', 'ImGuiTabBarFlags_FittingPolicyScroll', 'ImGuiTabItemFlags_SetSelected',
        'ImGuiTabItemFlags_Trailing', 'ImGuiCond_FirstUseEver' }) do
    _G[k] = 1;
end

local chat = require('modules.chat.init');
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

test('frames draw without errors', function ()
    for k = 1, 3 do chat.draw(2.0); end
    eq(drawn.text > 0, true, 'text drawn');
end);

test('space opens the input line and blocks the game', function ()
    local e = { wparam = 0x20, lparam = 0, blocked = false };
    -- GetKeyState is real Windows; no modifiers are held in a test run.
    chat.key(e);
    eq(e.blocked, true);
    eq(chat.C.openWith, '');
    local kd = { key = 0x39, down = true, blocked = false };
    chat.key_data(kd);
    eq(kd.blocked, true);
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

test('reply command uses the last tell', function ()
    frame.inputActive = true; chat.draw(2.0);
    frame.typed = '/r hi'; frame.inputEntered = true; frame.inputActive = false;
    chat.draw(2.0);
    frame.typed = nil; frame.inputEntered = false;
    eq(sent[#sent], '/tell Zed hi');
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
