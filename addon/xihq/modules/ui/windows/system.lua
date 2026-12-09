--[[
* XIHQ - the System menu, as FFXIV's (Esc with nothing open or targeted): the settings (XIHQ's and the
* game's), keys, HUD Layout, the Help Guide, the game's own main menu, logging out and leaving the game. A plain list, a line
* each. ('-' opens it too, while XIHQ has that key.)
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');

local M = { wm = nil, openSettings = nil, gameMenu = nil };

---What it lists: { label, act } (act returns true to keep the menu open).
function M.items()
    local wm = M.wm;
    local function settings(page)
        return function () if M.openSettings then M.openSettings(page); end end;
    end
    -- FFXIV's box asks first, then shows the game's 30 seconds running down (modules/ui/logout)
    local function leave(kind)
        return function () require('modules.ui.logout').ask(kind); end;
    end
    return {
        { 'XIHQ Configuration', settings() },
        { 'System Configuration', function () wm.open('sysconfig'); end },
        { 'HUD Layout', function () require('modules.ui.hudlayout').open(); end },
        { 'Keybinds', settings('Keybind') },
        { 'Help Guide', function () require('modules.ui.windows.help').open(wm); end },
        { 'Original Main Menu', function () if M.gameMenu then M.gameMenu(); end end },
        { 'Log Out', leave('logout') },
        { 'Exit Game', leave('shutdown') },
        { 'Gamepad / Mouse Mode', function () require('modules.pad.wire').flipMode(); end },
    };
end

M.ROW = 30;   -- 1080p

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 6 * s, win.y + 4 * s, win.w - 12 * s;
    for i, it in ipairs(M.items()) do
        imgui.SetCursorScreenPos({ x, y });
        local _, _, hover = W.hit('##sys' .. i, w, M.ROW * s);
        if hover and not theme.piece(dl, theme.P.rowHover, x, y, x + w, y + M.ROW * s) then
            dl:AddRectFilled({ x, y }, { x + w, y + M.ROW * s }, theme.u32(theme.C.select), 4 * s);
        end
        W.text(dl, x + 14 * s, y + 5 * s, it[1], hover and theme.C.title or theme.C.text, 16);
        if imgui.IsItemClicked(0) then
            local keep = it[2]();
            if not keep then M.wm.close('system'); end
        end
        y = y + M.ROW * s;
    end
end

M.def = { id = 'system', title = 'System', w = 340, h = 8 * 30 + 66, x = 0.40, y = 0.25, resizable = false, draw = draw };

return M;
