--[[
* XIHQ - the prompt about other add-ons that clash with XIHQ (modules/others): what they are and what of
* XIHQ's they draw too, "Turn them off" or "Keep them", "Don't ask again" and "Always turn them off when
* XIHQ loads". Closed by its X or Esc, it keeps them (for now).
--]]

local imgui  = require('imgui');
local theme  = require('modules.ui.theme');
local W      = require('modules.ui.widgets');
local others = require('modules.others');

local M = { wm = nil, dontAsk = false, always = false };
local shownFor = nil;   -- the list the window was opened for

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 14 * s, win.y + 8 * s, win.w - 28 * s;
    local y0 = y;
    local list = others.asking or {};
    local function para(text, col, size)
        for _, line in ipairs(W.wrap(text, w, size)) do
            W.text(dl, x, y, line, col, size);
            y = y + (size + 5) * s;
        end
    end
    para((#list == 1 and 'This add-on clashes' or 'These add-ons clash') .. ' with XIHQ:', theme.C.text, 14);
    y = y + 4 * s;
    for _, c in ipairs(list) do
        W.text(dl, x, y, c.label, theme.C.accent, 15, true);
        y = y + 20 * s;
        local keep = x;
        x = x + 12 * s; w = w - 12 * s;
        para(c.why, theme.C.dim, 13);
        if c.kind == 'plugin' then para('A plugin: XIHQ leaves it loaded.', theme.C.dim, 13); end
        x = keep; w = w + 12 * s;
        y = y + 3 * s;
    end
    y = y + 4 * s;
    para('They stay off until loaded by hand (/addon load name).', theme.C.dim, 13);
    y = y + 6 * s;
    imgui.SetCursorScreenPos({ x, y });
    M.dontAsk = W.toggle('##others_dontask', 'Don\'t ask again', M.dontAsk);
    y = y + 26 * s;
    imgui.SetCursorScreenPos({ x, y });
    M.always = W.toggle('##others_always', 'Always turn them off when XIHQ loads', M.always);
    y = y + 34 * s;
    local bw = (w - 10 * s) / 2;
    imgui.SetCursorScreenPos({ x, y });
    local off = W.button('##others_off', 'Turn them off', bw);
    imgui.SetCursorScreenPos({ x + bw + 10 * s, y });
    local keep = W.button('##others_keep', 'Keep them', bw);
    y = y + 28 * s;
    M.def.h = math.floor((y - y0) / s + 8 + 62 + 0.5);   -- fits what it shows (the frame's title bar and edges)
    if off or keep then
        others.answer(off, M.dontAsk, off and M.always);
        shownFor = nil;
        M.dontAsk, M.always = false, false;
        if M.wm then M.wm.close('others'); end
    end
end

M.def = {
    id = 'others', title = 'Other Add-ons', w = 440, h = 300, x = 0.36, y = 0.22, resizable = false, draw = draw,
    visible = function () return others.asking ~= nil and require('modules.ui.prompts').mayShow('others'); end,
};

---Each frame: opened when others asks, closed when it no longer does. Closed by the player (X, Esc) while
---asking: kept, as "Keep them".
function M.sync()
    local wm = M.wm;
    if not wm or not wm.defs.others then return; end
    -- not settled in the world (logging out, a zone, the game closing): hidden, its question kept (modules/ui/prompts)
    if require('modules.ui.prompts').hold(wm, 'others') then shownFor = nil; return; end
    local asking = others.asking;
    if asking and asking ~= shownFor then
        if shownFor and not wm.isOpen('others') then   -- the player closed it: kept
            others.answer(false, M.dontAsk, false);
            shownFor = nil;
            return;
        end
        shownFor = asking;
        wm.open('others');
    elseif asking and not wm.isOpen('others') then
        others.answer(false, M.dontAsk, false);
        shownFor = nil;
    elseif not asking then
        shownFor = nil;
        if wm.isOpen('others') then wm.close('others'); end
    end
end

---Registered with the window manager once (after the UI's own windows).
function M.register(wm)
    M.wm = wm;
    if not wm.defs.others then wm.register(M.def); end
    if wm.S then wm.state('others').open = false; end   -- never open from last time by itself
end

return M;
