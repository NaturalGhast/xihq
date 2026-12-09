--[[
* XIHQ - the one-time "Gamepad detected" prompt (modules/pad/padask): Enable / Not now, and a box for
* switching by the input in use. Closed by its X or Esc: Not now.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local ask     = require('modules.pad.padask');
local prompts = require('modules.ui.prompts');

local M = { wm = nil };
local shownFor = nil;

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 14 * s, win.y + 8 * s, win.w - 28 * s;
    local y0 = y;
    W.text(dl, x, y, ask.QUESTION, theme.C.text, 15);
    y = y + 26 * s;
    local a = ask.asking or {};
    imgui.SetCursorScreenPos({ x, y });
    local now = W.toggle('##padask_auto', ask.AUTO, a.auto ~= false);
    if ask.asking then ask.asking.auto = now; end
    y = y + 34 * s;
    local bw = (w - 10 * s) / 2;
    imgui.SetCursorScreenPos({ x, y });
    local yes = W.button('##padask_yes', ask.YES, bw);
    imgui.SetCursorScreenPos({ x + bw + 10 * s, y });
    local no = W.button('##padask_no', ask.NO, bw);
    y = y + 28 * s;
    M.def.h = math.floor((y - y0) / s + 8 + 62 + 0.5);
    if yes or no then
        shownFor = nil;
        ask.answer(yes);
        if M.wm then M.wm.close('padask'); end
    end
end

M.def = {
    id = 'padask', title = ask.TITLE, w = 400, h = 150, x = 0.5, y = 0.35, resizable = false, draw = draw,
    visible = function () return ask.asking ~= nil and prompts.mayShow('pad'); end,
};

---Each frame: opened when asking (the pad goes to it), closed when not. Closed by the player while asking: Not now.
function M.sync()
    local wm = M.wm;
    if not wm or not wm.defs.padask then return; end
    if prompts.hold(wm, 'padask') then shownFor = nil; return; end
    local asking = ask.asking;
    if asking and asking ~= shownFor then
        shownFor = asking;
        wm.open('padask');
        pcall(function () require('modules.pad.nav').go('padask'); end);
    elseif asking and not wm.isOpen('padask') then
        shownFor = nil;
        ask.answer(false);
    elseif not asking then
        shownFor = nil;
        if wm.isOpen('padask') then wm.close('padask'); end
    end
end

function M.register(wm)
    M.wm = wm;
    if not wm.defs.padask then wm.register(M.def); end
    if wm.S then wm.state('padask').open = false; end
end

return M;
