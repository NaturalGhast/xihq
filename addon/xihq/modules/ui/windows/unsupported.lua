--[[
* XIHQ - the warning before movement mode or camera mode is turned on on another server (modules/unsupported):
* "Enable" / "Keep off". The first time, it asks about both, each with its own toggle. Closed by its X or Esc,
* it keeps them off.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local gate  = require('modules.unsupported');

local M = { wm = nil, chosen = {} };
local shownFor = nil;   -- the question the window was opened for

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 14 * s, win.y + 8 * s, win.w - 28 * s;
    local y0 = y;
    local q = gate.asking or { list = {} };
    for _, line in ipairs(W.wrap(gate.BODY, w, 14)) do
        W.text(dl, x, y, line, theme.C.text, 14);
        y = y + 19 * s;
    end
    y = y + 8 * s;
    for _, which in ipairs(q.list) do
        if q.first then
            imgui.SetCursorScreenPos({ x, y });
            M.chosen[which] = W.toggle('##unsupported_' .. which, gate.LABEL[which], M.chosen[which] ~= false);
            y = y + 22 * s;
        else
            W.text(dl, x, y, gate.LABEL[which], theme.C.accent, 15, true);
            y = y + 20 * s;
        end
        W.text(dl, x + 12 * s, y, gate.WHAT[which], theme.C.dim, 13);
        y = y + 24 * s;
    end
    y = y + 6 * s;
    local bw = (w - 10 * s) / 2;
    imgui.SetCursorScreenPos({ x, y });
    local enable = W.button('##unsupported_enable', gate.ENABLE, bw);
    imgui.SetCursorScreenPos({ x + bw + 10 * s, y });
    local keep = W.button('##unsupported_keep', gate.KEEP, bw);
    y = y + 28 * s;
    M.def.h = math.floor((y - y0) / s + 8 + 62 + 0.5);   -- fits what it shows (the frame's title bar and edges)
    if enable or keep then
        local chosen = q.first and M.chosen or nil;
        M.chosen = {};
        shownFor = nil;
        gate.answer(enable, chosen);
        if M.wm then M.wm.close('unsupported'); end
    end
end

M.def = {
    id = 'unsupported', title = gate.TITLE, w = 440, h = 260, x = 0.36, y = 0.24, resizable = false, draw = draw,
    visible = function () return gate.asking ~= nil and require('modules.ui.prompts').mayShow('unsupported'); end,
};

---Each frame: opened when asked, closed when not. Closed by the player (X, Esc) while asking: kept off.
function M.sync()
    local wm = M.wm;
    if not wm or not wm.defs.unsupported then return; end
    -- not settled in the world (logging out, a zone, the game closing): hidden, its question kept (modules/ui/prompts)
    if require('modules.ui.prompts').hold(wm, 'unsupported') then shownFor = nil; return; end
    local asking = gate.asking;
    if asking and asking ~= shownFor then
        shownFor = asking;
        M.chosen = {};
        wm.open('unsupported');
    elseif asking and not wm.isOpen('unsupported') then
        shownFor = nil;
        gate.answer(false);
    elseif not asking then
        shownFor = nil;
        if wm.isOpen('unsupported') then wm.close('unsupported'); end
    end
end

---Registered with the window manager once (after the UI's own windows).
function M.register(wm)
    M.wm = wm;
    if not wm.defs.unsupported then wm.register(M.def); end
    if wm.S then wm.state('unsupported').open = false; end   -- never open from last time by itself
end

return M;
