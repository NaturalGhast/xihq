--[[
* XIHQ - an Ashita bind on one of XIHQ's keys (modules/ui/bindask): Unbind / Always unbind / Keep. Closed by its
* X or Esc: asked again next load.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local ask     = require('modules.ui.bindask');
local prompts = require('modules.ui.prompts');

local M = { wm = nil };
local shownFor = nil;

local function draw(win)
    local a = ask.asking;
    if not a then return; end
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 14 * s, win.y + 8 * s, win.w - 28 * s;
    local y0 = y;
    for _, line in ipairs(W.wrap(ask.text(a), w, 15)) do
        W.text(dl, x, y, line, theme.C.text, 15);
        y = y + 22 * s;
    end
    y = y + 10 * s;
    local bw = (w - 20 * s) / 3;
    imgui.SetCursorScreenPos({ x, y });
    local un = W.button('##bindask_unbind', ask.UNBIND, bw);
    imgui.SetCursorScreenPos({ x + bw + 10 * s, y });
    local always = W.button('##bindask_always', ask.ALWAYS, bw);
    imgui.SetCursorScreenPos({ x + 2 * (bw + 10 * s), y });
    local keep = W.button('##bindask_keep', ask.KEEP, bw);
    y = y + 28 * s;
    M.def.h = math.floor((y - y0) / s + 8 + 62 + 0.5);
    if un or always or keep then
        shownFor = nil;
        ask.answer(un and 'unbind' or (always and 'always' or 'keep'));
        if M.wm then M.wm.close('bindask'); end
    end
end

M.def = {
    id = 'bindask', title = ask.TITLE, w = 440, h = 170, x = 0.5, y = 0.35, resizable = false, draw = draw,
    visible = function () return ask.asking ~= nil and prompts.mayShow('binds'); end,
};

---Each frame: opened when asking, closed when not. Closed by the player while asking: asked again next load.
function M.sync()
    local wm = M.wm;
    if not wm or not wm.defs.bindask then return; end
    if prompts.hold(wm, 'bindask') then shownFor = nil; return; end
    local asking = ask.asking;
    if asking and not prompts.mayShow('binds') then
        if wm.isOpen('bindask') then wm.close('bindask'); end
        shownFor = nil;
        return;
    end
    if asking and asking ~= shownFor then
        shownFor = asking;
        wm.open('bindask');
        pcall(function () require('modules.pad.nav').go('bindask'); end);
    elseif asking and not wm.isOpen('bindask') then
        shownFor = nil;
        ask.leave();
    elseif not asking then
        shownFor = nil;
        if wm.isOpen('bindask') then wm.close('bindask'); end
    end
end

---Registered with the window manager once.
function M.register(wm)
    M.wm = wm;
    if not wm.defs.bindask then wm.register(M.def); end
    if wm.S then wm.state('bindask').open = false; end
end

return M;
