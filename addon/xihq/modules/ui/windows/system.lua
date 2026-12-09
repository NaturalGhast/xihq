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
        { 'Native XI Configuration', function () wm.open('sysconfig'); end },
        { 'HUD Layout', function () require('modules.ui.hudlayout').open(); end },
        { 'Keybinds', settings('Keybind') },
        { 'XIHQ Help Guide', function () require('modules.ui.windows.help').open(wm); end },
        { 'Unsupported Menu Reporter', function () wm.toggle('menuqueue'); end,
          dot = function () return require('modules.ui.menugap').waiting(); end },
        { 'Original Main Menu', function () if M.gameMenu then M.gameMenu(); end end },
        { 'Log Out', leave('logout') },
        { 'Exit Game', leave('shutdown') },
    };
end

M.ROW = 30;   -- 1080p
M.EDGE = 4;   -- above the first row and below the last (1080p)
M.top = 0;    -- how far the list is scrolled (screen px), when the screen can't hold it all

---The window's height (1080p) for every entry: the title, the rows, the frame's bottom.
function M.height()
    local ok, items = pcall(M.items);
    local n = ok and #items or 1;
    return n * M.ROW + 2 * M.EDGE + 58;
end

-- Seams (tests): the mouse over the list, the wheel's turn this frame.
M.hovered = function () return imgui.IsWindowHovered(); end
M.wheel = function () local io = imgui.GetIO(); return io and io.MouseWheel or 0; end

---Scrolls by the wheel's turn (rows per notch), kept within the list. Returns the offset.
function M.scroll(turn, total, shown, rowH)
    local most = math.max(0, total - shown);
    M.top = math.max(0, math.min(most, (M.top or 0) - (turn or 0) * rowH));
    return M.top;
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local items = M.items();
    M.def.h = M.height();   -- the next entry added can't be cut off
    local rowH = M.ROW * s;
    local total = #items * rowH + 2 * M.EDGE * s;
    -- a screen too short for the whole list: the wheel scrolls it
    local turn = 0;
    if total > win.h + 0.5 and M.hovered(win) then turn = M.wheel() or 0; end
    local top = M.scroll(turn, total, win.h, rowH);
    local x, w = win.x + 6 * s, win.w - 12 * s;
    local y = win.y + M.EDGE * s - top;
    for i, it in ipairs(items) do
        if y + rowH > win.y and y < win.y + win.h then
            imgui.SetCursorScreenPos({ x, y });
            local _, _, hover = W.hit('##sys' .. i, w, rowH);
            if hover and not theme.piece(dl, theme.P.rowHover, x, y, x + w, y + rowH) then
                dl:AddRectFilled({ x, y }, { x + w, y + rowH }, theme.u32(theme.C.select), 4 * s);
            end
            W.text(dl, x + 14 * s, y + 5 * s, it[1], hover and theme.C.title or theme.C.text, 16);
            if W.dotOn(it) then W.glowDot(dl, x + 14 * s + W.measure(it[1], 16) + 12 * s, y + rowH / 2, 4 * s); end
            if imgui.IsItemClicked(0) then
                local keep = it[2]();
                if not keep then M.wm.close('system'); end
            end
        end
        y = y + rowH;
    end
    -- scrolled: where in the list the view is, a thin bar at the right
    if total > win.h + 0.5 then
        local bx = win.x + win.w - 3 * s;
        local bh = math.max(12 * s, win.h * win.h / total);
        local by = win.y + (win.h - bh) * (top / (total - win.h));
        dl:AddRectFilled({ bx, by }, { bx + 2 * s, by + bh }, theme.u32(theme.C.gold, 0.7), 1 * s);
    end
end

M.def = { id = 'system', title = 'System', w = 340, h = 0, x = 0.40, y = 0.25, resizable = false, draw = draw,
    onOpen = function () M.top = 0; end };
M.def.h = M.height();

return M;
