--[[
* XIHQ - "Leave the Mog House?" (modules/ui/mogexit): Yes and No. Enter is Yes; Esc, B and the X are No; the pad
* goes to it (modules/pad/nav).
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local ex    = require('modules.ui.mogexit');

local M = { wm = nil };
M.BW, M.BH, M.GAP = 110, 30, 20;   -- the buttons, at 1080p

local quiet = false;    -- closing it ourselves (answered): not a No
local shown = false;

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    W.textCentre(dl, win.x + win.w / 2, win.y + 6 * s, ex.ASK, theme.C.text, 18);
    local bw, bh, gap = M.BW * s, M.BH * s, M.GAP * s;
    local bx = win.x + (win.w - 2 * bw - gap) / 2;
    local by = win.y + win.h - bh;
    imgui.SetCursorScreenPos({ bx, by });
    local yes = W.button('##mx_yes', ex.YES, bw, bh);
    imgui.SetCursorScreenPos({ bx + bw + gap, by });
    local no = W.button('##mx_no', ex.NO, bw, bh);
    if yes then ex.yes(); elseif no then ex.no(); end
end

M.def = {
    id = 'mogexit', title = ex.TITLE, w = 380, h = 140, x = 0.40, y = 0.36, resizable = false, draw = draw,
    visible = function () return ex.asking == true; end,
    -- the X, Esc or B: No
    onClose = function () if not quiet then ex.no(); end end,
};

---Each frame: up while asking (the pad goes to it), down when answered.
function M.sync()
    local wm = M.wm;
    if not wm or not wm.defs.mogexit then return; end
    if ex.asking and not shown then
        shown = true;
        local st = wm.state('mogexit');
        local io = imgui.GetIO();
        local s = theme.s or 1;
        if io and io.DisplaySize and io.DisplaySize.x > 0 then
            st.x = math.floor((io.DisplaySize.x - M.def.w * s) / 2);
            st.y = math.floor(io.DisplaySize.y * 0.38 - M.def.h * s / 2);
        end
        wm.open('mogexit');
        pcall(function () require('modules.pad.nav').go('mogexit'); end);
    elseif ex.asking and not wm.isOpen('mogexit') then
        shown = false;
        ex.no();
    elseif not ex.asking and shown then
        shown = false;
        quiet = true;
        if wm.isOpen('mogexit') then pcall(wm.close, 'mogexit'); end
        quiet = false;
    end
end

---Registered with the window manager once (after the UI's own windows).
function M.register(wm)
    M.wm = wm;
    if not wm.defs.mogexit then wm.register(M.def); end
    if wm.S then wm.state('mogexit').open = false; end   -- never open from last time by itself
end

return M;
