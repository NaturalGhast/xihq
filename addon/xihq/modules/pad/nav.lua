--[[
* XIHQ - a gamepad in XIHQ's windows (controller mode's "windows", modules/pad): ImGui's own gamepad navigation.
*
*   D-pad / left stick   from button to button (ImGui's nav, fed the pad: io:AddKeyEvent)
*   confirm              presses the one you're on (a click there)
*   X                    its right-click (a slot's menu, an item's)
*   cancel               closes the menu up, else the window on top (Esc)
*   L1 / R1              the window before / after (of those open); in the settings, the page before / after
*   Start                the Main Menu, open or shut
*   Select               back to the field (the windows stay open)
*
* XIHQ's buttons are ImGui items (InvisibleButton) that act on a mouse click (imgui.IsItemClicked), so while the pad
* is here IsItemClicked also answers for the item ImGui's nav is on as the pad presses it (M.shim). ImGui's gamepad
* nav is on only while the pad is here: other add-ons' windows and the mouse are as before.
--]]

local imgui = require('imgui');
local debug = require('lib.debug');

local M = { here = false };

M.sys = {
    wm = function () return require('modules.ui.wm'); end,
    W = function () return require('modules.ui.widgets'); end,
    io = function () return imgui.GetIO(); end,
    act = function () end,   -- (id) a pad control (modules/pad/wire): 'menu'
    -- L1 / R1 in a window with pages of its own: its page before / after (true when it took them)
    pages = function (id, dir)
        if id ~= 'xihqconfig' then return false; end
        local ok, cfg = pcall(require, 'modules.ui.windows.xihqconfig');
        if not ok or type(cfg.step) ~= 'function' then return false; end
        return (pcall(cfg.step, dir));
    end,
};

local KEY = {
    a = 'ImGuiKey_GamepadFaceDown', up = 'ImGuiKey_GamepadDpadUp', down = 'ImGuiKey_GamepadDpadDown',
    left = 'ImGuiKey_GamepadDpadLeft', right = 'ImGuiKey_GamepadDpadRight',
};
local STICK = {
    { 'lx', -1, 'ImGuiKey_GamepadLStickLeft' }, { 'lx', 1, 'ImGuiKey_GamepadLStickRight' },
    { 'ly', 1, 'ImGuiKey_GamepadLStickUp' }, { 'ly', -1, 'ImGuiKey_GamepadLStickDown' },
};
M.STICK_DEAD = 0.3;

local fed = {};        -- ImGui key name -> down / value fed last
local saved;           -- io's flags before
M.clickNow = false;    -- confirm pressed this frame (IsItemClicked(0) answers for the nav's item)
M.rightNow = false;    -- X pressed this frame (IsItemClicked(1))

local function key(name) return rawget(_G, name); end

local function feed(name, down, value)
    local k = key(name);
    if not k then return; end
    local io = M.sys.io();
    if not io then return; end
    if value ~= nil then
        local v = down and value or 0;
        if fed[name] == v then return; end
        fed[name] = v;
        pcall(function () io:AddKeyAnalogEvent(k, down, v); end);
    else
        down = down and true or false;
        if fed[name] == down then return; end
        fed[name] = down;
        pcall(function () io:AddKeyEvent(k, down); end);
    end
end

---The framed windows open, in the order they sit (the top one last).
function M.windows()
    local wm = M.sys.wm();
    local out = {};
    for _, id in ipairs(wm.stack or {}) do
        local d = wm.defs[id];
        if d and not d.hud and wm.isOpen(id) then out[#out + 1] = id; end
    end
    return out;
end

---Whether the pad is to be in XIHQ's windows now.
function M.wants()
    if not M.here then return false; end
    local W = M.sys.W();
    if W.menu then return true; end
    return #M.windows() > 0;
end

---The pad goes to the windows (true when there's one open to go to).
function M.go(id)
    local wins = M.windows();
    id = id or wins[#wins];
    if not id then return false; end
    local wm = M.sys.wm();
    if M.here and wm.focusNext == id then return true; end   -- (sent there already this frame: opening it did)
    M.here = true;
    wm.focusNext = id;
    if debug.on then debug.log('pad: to the window %s', id); end
    return true;
end

---Back to the field (the windows stay open).
function M.away()
    M.here = false;
end

---The context changed to windows: ImGui's gamepad nav on.
function M.enter()
    local io = M.sys.io();
    if not io then return; end
    pcall(function ()
        saved = saved or { cfg = io.ConfigFlags, back = io.BackendFlags };
        io.ConfigFlags = bit.bor(io.ConfigFlags, ImGuiConfigFlags_NavEnableGamepad);
        io.BackendFlags = bit.bor(io.BackendFlags, ImGuiBackendFlags_HasGamepad);
    end);
    pcall(function () imgui.SetNavCursorVisible(true); end);
end

---The context left windows: every key let go, ImGui's flags as they were.
function M.leave()
    for name, v in pairs(fed) do
        if v == true or (type(v) == 'number' and v ~= 0) then feed(name, false, type(v) == 'number' and 0 or nil); end
    end
    fed = {};
    M.clickNow, M.rightNow = false, false;
    local io = M.sys.io();
    if io and saved then
        pcall(function ()
            io.ConfigFlags = bit.band(io.ConfigFlags, bit.bnot(ImGuiConfigFlags_NavEnableGamepad))
                + bit.band(saved.cfg, ImGuiConfigFlags_NavEnableGamepad);
            io.BackendFlags = bit.band(io.BackendFlags, bit.bnot(ImGuiBackendFlags_HasGamepad))
                + bit.band(saved.back, ImGuiBackendFlags_HasGamepad);
        end);
    end
    saved = nil;
end

---The next window open (dir 1) or the one before (-1).
function M.cycle(dir)
    local wins = M.windows();
    if #wins < 2 then return; end
    -- the top one is last; the next is the bottom one (it comes to the top), the one before the one under it
    local id = dir > 0 and wins[1] or wins[#wins - 1];
    M.sys.wm().focusNext = id;   -- (wm raises it as it takes the focus)
end

---Every frame the pad is in the windows: b, ax its state, pressed / released this frame.
function M.frame(b, ax, pressed, released)
    for n, name in pairs(KEY) do feed(name, b[n]); end
    for _, s in ipairs(STICK) do
        local v = (ax[s[1]] or 0) * s[2];
        feed(s[3], v > M.STICK_DEAD, math.max(0, math.min(1, v)));
    end
    M.clickNow = pressed.a == true;
    M.rightNow = pressed.x == true;
    if pressed.b then
        local wm = M.sys.wm();
        wm.escape();
        if not M.wants() then M.away(); end
    end
    for n, dir in pairs({ l1 = -1, r1 = 1 }) do
        if pressed[n] then
            local wins = M.windows();
            if not M.sys.pages(wins[#wins], dir) then M.cycle(dir); end
        end
    end
    if pressed.start then M.sys.act('menu'); end
    if pressed.select then M.away(); end
end

-- ---------------------------------------------------------------- the click shim

local realClicked;

---imgui.IsItemClicked answers for the item the pad's nav is on, as the pad presses it.
function M.shim()
    if realClicked then return; end
    realClicked = imgui.IsItemClicked;
    if type(realClicked) ~= 'function' then realClicked = nil; return; end
    imgui.IsItemClicked = function (btn, ...)
        if realClicked(btn, ...) then return true; end
        if not M.here then return false; end
        btn = btn or 0;
        if (btn == 0 and M.clickNow) or (btn == 1 and M.rightNow) then
            local ok, focused = pcall(imgui.IsItemFocused);
            return ok and focused == true;
        end
        return false;
    end
end

---The shim taken out (unload).
function M.unshim()
    if realClicked then imgui.IsItemClicked = realClicked; realClicked = nil; end
end

return M;
