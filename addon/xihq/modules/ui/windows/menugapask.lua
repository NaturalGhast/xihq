--[[
* XIHQ - the one-time question about unsupported-menu reports (modules/ui/menugap): Yes / No. Closed by its X or
* Esc: No. General > "Help find unsupported menus" changes it later.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local gap     = require('modules.ui.menugap');
local prompts = require('modules.ui.prompts');

local M = { wm = nil };
local shownFor = nil;

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 14 * s, win.y + 8 * s, win.w - 28 * s;
    local y0 = y;
    for _, line in ipairs(W.wrap(gap.QUESTION, w, 15)) do
        W.text(dl, x, y, line, theme.C.text, 15);
        y = y + 20 * s;
    end
    y = y + 2 * s;
    for _, line in ipairs(W.wrap(gap.WHAT, w, 13)) do
        W.text(dl, x, y, line, theme.C.dim, 13);
        y = y + 18 * s;
    end
    y = y + 10 * s;
    local bw = (w - 10 * s) / 2;
    imgui.SetCursorScreenPos({ x, y });
    local yes = W.button('##menugapask_yes', 'Yes', bw);
    imgui.SetCursorScreenPos({ x + bw + 10 * s, y });
    local no = W.button('##menugapask_no', 'No', bw);
    y = y + 28 * s;
    M.def.h = math.floor((y - y0) / s + 8 + 62 + 0.5);
    if yes or no then
        shownFor = nil;
        gap.answer(yes);
        if M.wm then M.wm.close('menugapask'); end
    end
end

M.def = {
    id = 'menugapask', title = gap.TITLE, w = 380, h = 160, x = 0.38, y = 0.3, resizable = false, draw = draw,
    visible = function () return gap.asking ~= nil and prompts.mayShow('menugap'); end,
};

---Each frame: opened when asking, closed when not. Closed by the player (X, Esc) while asking: No.
function M.sync()
    local wm = M.wm;
    if not wm or not wm.defs.menugapask then return; end
    if prompts.hold(wm, 'menugapask') then shownFor = nil; return; end
    local asking = gap.asking;
    if asking and not prompts.mayShow('menugap') then   -- another prompt first: hidden, kept
        if wm.isOpen('menugapask') then wm.close('menugapask'); end
        shownFor = nil;
        return;
    end
    if asking and asking ~= shownFor then
        shownFor = asking;
        wm.open('menugapask');
        pcall(function () require('modules.pad.nav').go('menugapask'); end);   -- the pad goes to it
    elseif asking and not wm.isOpen('menugapask') then
        shownFor = nil;
        gap.answer(false);
    elseif not asking then
        shownFor = nil;
        if wm.isOpen('menugapask') then wm.close('menugapask'); end
    end
end

function M.register(wm)
    M.wm = wm;
    if not wm.defs.menugapask then wm.register(M.def); end
    if wm.S then wm.state('menugapask').open = false; end
end

return M;
