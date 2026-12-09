--[[
* XIHQ - the one-time question about "Use Confirm keybind" (modules/ui/confirmask): Yes / No. Closed by its X
* or Esc: No.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local ask     = require('modules.ui.confirmask');
local prompts = require('modules.ui.prompts');

local M = { wm = nil };
local shownFor = nil;

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 14 * s, win.y + 8 * s, win.w - 28 * s;
    local y0 = y;
    for _, line in ipairs(W.wrap(ask.question(), w, 15)) do
        W.text(dl, x, y, line, theme.C.text, 15);
        y = y + 20 * s;
    end
    y = y + 2 * s;
    for _, line in ipairs(W.wrap(ask.WHAT, w, 13)) do
        W.text(dl, x, y, line, theme.C.dim, 13);
        y = y + 18 * s;
    end
    y = y + 10 * s;
    local bw = (w - 10 * s) / 2;
    imgui.SetCursorScreenPos({ x, y });
    local yes = W.button('##confirmask_yes', ask.YES, bw);
    imgui.SetCursorScreenPos({ x + bw + 10 * s, y });
    local no = W.button('##confirmask_no', ask.NO, bw);
    y = y + 28 * s;
    M.def.h = math.floor((y - y0) / s + 8 + 62 + 0.5);   -- fits what it shows (the frame's title bar and edges)
    if yes or no then
        shownFor = nil;
        ask.answer(yes);
        if M.wm then M.wm.close('confirmask'); end
    end
end

M.def = {
    id = 'confirmask', title = ask.TITLE, w = 380, h = 160, x = 0.38, y = 0.3, resizable = false, draw = draw,
    visible = function () return ask.asking ~= nil and prompts.mayShow('confirm'); end,
};

---Each frame: opened when asking, closed when not. Closed by the player (X, Esc) while asking: No.
function M.sync()
    local wm = M.wm;
    if not wm or not wm.defs.confirmask then return; end
    -- not settled in the world (logging out, a zone, the game closing): hidden, its question kept (modules/ui/prompts)
    if require('modules.ui.prompts').hold(wm, 'confirmask') then shownFor = nil; return; end
    local asking = ask.asking;
    if asking and asking ~= shownFor then
        shownFor = asking;
        wm.open('confirmask');
    elseif asking and not wm.isOpen('confirmask') then
        shownFor = nil;
        ask.answer(false);
    elseif not asking then
        shownFor = nil;
        if wm.isOpen('confirmask') then wm.close('confirmask'); end
    end
end

---Registered with the window manager once (after the UI's own windows).
function M.register(wm)
    M.wm = wm;
    if not wm.defs.confirmask then wm.register(M.def); end
    if wm.S then wm.state('confirmask').open = false; end   -- never open from last time by itself
end

return M;
