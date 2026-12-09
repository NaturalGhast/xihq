--[[
* XIHQ - the one-time "Tab targeting" prompt (modules/ui/tabask): what Tab and the second filter go through, the
* fallback, OK / Settings.... Every tick box and button takes the pad (modules/pad/nav). Closed by its X, Esc or
* B: left as it was.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local ask     = require('modules.ui.tabask');
local prompts = require('modules.ui.prompts');

local M = { wm = nil };
local shownFor = nil;

---One filter's tick boxes, two columns; returns the y under them.
local function filterBoxes(which, f, x, y, w, s)
    local col = w / 2;
    for n, k in ipairs(ask.ORDER) do
        local cx = x + ((n - 1) % 2) * col;
        local cy = y + math.floor((n - 1) / 2) * 26 * s;
        imgui.SetCursorScreenPos({ cx, cy });
        f[k] = W.toggle(('##tabask_%s_%s'):format(which, k), ask.LABELS[k], f[k] == true);
    end
    return y + math.ceil(#ask.ORDER / 2) * 26 * s;
end

local function draw(win)
    local a = ask.asking;
    if not a then return; end
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 14 * s, win.y + 8 * s, win.w - 28 * s;
    local y0 = y;
    local okK, first, second = pcall(ask.keyNames);
    if not okK then first, second = 'Tab', 'Ctrl+Tab'; end
    W.text(dl, x, y, ('%s goes through'):format(first or 'Tab'), theme.C.text, 15);
    y = y + 24 * s;
    y = filterBoxes('a', a.a, x, y, w, s) + 8 * s;
    W.text(dl, x, y, ('%s goes through'):format(second or 'Ctrl+Tab'), theme.C.text, 15);
    y = y + 24 * s;
    y = filterBoxes('b', a.b, x, y, w, s) + 8 * s;
    imgui.SetCursorScreenPos({ x, y });
    a.fallback = W.toggle('##tabask_fallback', ask.FALLBACK, a.fallback ~= false);
    y = y + 34 * s;
    local bw = (w - 10 * s) / 2;
    imgui.SetCursorScreenPos({ x, y });
    local ok = W.button('##tabask_ok', ask.OK, bw);
    imgui.SetCursorScreenPos({ x + bw + 10 * s, y });
    local more = W.button('##tabask_settings', ask.SETTINGS, bw);
    y = y + 28 * s;
    M.def.h = math.floor((y - y0) / s + 8 + 62 + 0.5);   -- fits what it shows (the frame's title bar and edges)
    if ok or more then
        shownFor = nil;
        ask.answer(more);
        if M.wm then M.wm.close('tabask'); end
    end
end

M.def = {
    id = 'tabask', title = ask.TITLE, w = 400, h = 330, x = 0.38, y = 0.25, resizable = false, draw = draw,
    visible = function () return ask.asking ~= nil and prompts.mayShow('tab'); end,
};

---Each frame: opened when asking (the pad goes to it), closed when not. Closed by the player while asking: left as
---it was.
function M.sync()
    local wm = M.wm;
    if not wm or not wm.defs.tabask then return; end
    -- not settled in the world (logging out, a zone, the game closing): hidden, its question kept (modules/ui/prompts)
    if prompts.hold(wm, 'tabask') then shownFor = nil; return; end
    local asking = ask.asking;
    if asking and not prompts.mayShow('tab') then   -- another prompt first: hidden, kept
        if wm.isOpen('tabask') then wm.close('tabask'); end
        shownFor = nil;
        return;
    end
    if asking and asking ~= shownFor then
        shownFor = asking;
        wm.open('tabask');
        pcall(function () require('modules.pad.nav').go('tabask'); end);
    elseif asking and not wm.isOpen('tabask') then
        shownFor = nil;
        ask.leave();
    elseif not asking then
        shownFor = nil;
        if wm.isOpen('tabask') then wm.close('tabask'); end
    end
end

---Registered with the window manager once (after the UI's own windows).
function M.register(wm)
    M.wm = wm;
    if not wm.defs.tabask then wm.register(M.def); end
    if wm.S then wm.state('tabask').open = false; end   -- never open from last time by itself
end

return M;
