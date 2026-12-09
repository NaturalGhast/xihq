--[[
* XIHQ - the one-time "Right-click" prompt (modules/ui/rclickask): Interact / Menu. Closed by its X or Esc: left
* as it is (Interact unless changed).
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local ask     = require('modules.ui.rclickask');
local prompts = require('modules.ui.prompts');

local M = { wm = nil };
local shownFor = nil;

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 14 * s, win.y + 8 * s, win.w - 28 * s;
    local y0 = y;
    W.text(dl, x, y, ask.QUESTION, theme.C.text, 15);
    y = y + 22 * s;
    for _, line in ipairs(W.wrap(ask.WHAT, w, 13)) do
        W.text(dl, x, y, line, theme.C.dim, 13);
        y = y + 18 * s;
    end
    y = y + 10 * s;
    local bw = (w - 10 * s) / 2;
    local chose;
    for i, c in ipairs(ask.CHOICES) do
        imgui.SetCursorScreenPos({ x + (i - 1) * (bw + 10 * s), y });
        if W.button('##rclickask_' .. c[1], c[2], bw) then chose = c[1]; end
    end
    y = y + 28 * s;
    M.def.h = math.floor((y - y0) / s + 8 + 62 + 0.5);   -- fits what it shows (the frame's title bar and edges)
    if chose then
        shownFor = nil;
        ask.answer(chose);
        if M.wm then M.wm.close('rclickask'); end
    end
end

M.def = {
    id = 'rclickask', title = ask.TITLE, w = 380, h = 160, x = 0.38, y = 0.3, resizable = false, draw = draw,
    visible = function () return ask.asking ~= nil and prompts.mayShow('rclick'); end,
};

---Each frame: opened when asking, closed when not. Closed by the player (X, Esc) while asking: left as it is.
function M.sync()
    local wm = M.wm;
    if not wm or not wm.defs.rclickask then return; end
    -- not settled in the world (logging out, a zone, the game closing): hidden, its question kept (modules/ui/prompts)
    if prompts.hold(wm, 'rclickask') then shownFor = nil; return; end
    local asking = ask.asking;
    if asking and not prompts.mayShow('rclick') then   -- another prompt first: hidden, kept
        if wm.isOpen('rclickask') then wm.close('rclickask'); end
        shownFor = nil;
        return;
    end
    if asking and asking ~= shownFor then
        shownFor = asking;
        wm.open('rclickask');
        pcall(function () require('modules.pad.nav').go('rclickask'); end);
    elseif asking and not wm.isOpen('rclickask') then
        shownFor = nil;
        ask.answer(nil);
    elseif not asking then
        shownFor = nil;
        if wm.isOpen('rclickask') then wm.close('rclickask'); end
    end
end

---Registered with the window manager once (after the UI's own windows).
function M.register(wm)
    M.wm = wm;
    if not wm.defs.rclickask then wm.register(M.def); end
    if wm.S then wm.state('rclickask').open = false; end   -- never open from last time by itself
end

return M;
