--[[
* XIHQ - the input mode's switch, atop XIHQ Configuration's category list: a gamepad and a mouse in one pill, the
* mode on lit. A click (or A with the pad) on the other switches (modules/pad/wire flipMode: said in the chat log).
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');

local M = {};

M.H = 34;   -- (unscaled) its height
M.TIP = { pad = 'Gamepad mode', mouse = 'Mouse mode' };

-- A gamepad: a body with two grips, a D-pad cross and two buttons, centred on cx, cy, r across its half.
local function gamepad(dl, cx, cy, r, col)
    local w, h = r, r * 0.55;
    dl:AddRectFilled({ cx - w, cy - h }, { cx + w, cy + h * 0.6 }, col, h * 0.8);
    dl:AddCircleFilled({ cx - w * 0.62, cy + h * 0.55 }, h * 0.62, col, 16);
    dl:AddCircleFilled({ cx + w * 0.62, cy + h * 0.55 }, h * 0.62, col, 16);
    local bg = theme.u32({ 0.08, 0.07, 0.06 }, 0.95);
    local dx, t = cx - w * 0.5, h * 0.16;
    dl:AddRectFilled({ dx - h * 0.42, cy - t }, { dx + h * 0.42, cy + t }, bg);
    dl:AddRectFilled({ dx - t, cy - h * 0.42 }, { dx + t, cy + h * 0.42 }, bg);
    dl:AddCircleFilled({ cx + w * 0.38, cy + h * 0.05 }, h * 0.17, bg, 10);
    dl:AddCircleFilled({ cx + w * 0.62, cy - h * 0.25 }, h * 0.17, bg, 10);
end

-- A mouse: a rounded body, its two buttons split by a line.
local function mouse(dl, cx, cy, r, col)
    local w, h = r * 0.42, r * 0.7;
    dl:AddRectFilled({ cx - w, cy - h }, { cx + w, cy + h }, col, w * 0.95);
    local bg = theme.u32({ 0.08, 0.07, 0.06 }, 0.95);
    dl:AddLine({ cx - w, cy - h * 0.12 }, { cx + w, cy - h * 0.12 }, bg, math.max(1, r * 0.08));
    dl:AddLine({ cx, cy - h }, { cx, cy - h * 0.12 }, bg, math.max(1, r * 0.08));
end

---Draws it at x, y, w wide (screen); returns its height. The mode on is lit; the other, dim.
function M.draw(x, y, w)
    local s = theme.s or 1;
    local pad = require('modules.pad.init');
    local on = pad.inputMode() == 'pad' and 'pad' or 'mouse';
    local dl = imgui.GetWindowDrawList();
    local h = M.H * s;
    dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32({ 0.05, 0.05, 0.05 }, 0.85), h / 2);
    dl:AddRect({ x, y }, { x + w, y + h }, theme.u32(theme.C.dim, 0.6), h / 2, 0, 1 * s);
    local half = w / 2;
    for k, mode in ipairs({ 'pad', 'mouse' }) do
        local x0 = x + (k - 1) * half;
        imgui.SetCursorScreenPos({ x0, y });
        local _, _, hover = W.hit('##xc_mode_' .. mode, half, h);
        local viaPad = W.padClicked(0);
        local lit = mode == on;
        if lit then
            dl:AddRectFilled({ x0 + 3 * s, y + 3 * s }, { x0 + half - 3 * s, y + h - 3 * s }, theme.u32(theme.C.accent, 0.85), (h - 6 * s) / 2);
        elseif hover then
            dl:AddRectFilled({ x0 + 3 * s, y + 3 * s }, { x0 + half - 3 * s, y + h - 3 * s }, theme.u32(theme.C.hover), (h - 6 * s) / 2);
        end
        local col = lit and theme.u32({ 0.10, 0.08, 0.05 }, 1) or theme.u32(theme.C.dim, hover and 1 or 0.7);
        local label = mode == 'pad' and 'Gamepad' or 'Mouse';
        local tw = W.measure(label, 13);
        local iw = 26 * s;
        local gx = x0 + (half - iw - 6 * s - tw) / 2;
        if mode == 'pad' then gamepad(dl, gx + iw / 2, y + h / 2, 12 * s, col);
        else mouse(dl, gx + iw / 2, y + h / 2, 14 * s, col); end
        W.text(dl, gx + iw + 6 * s, y + (h - 16 * s) / 2, label, lit and { 0.10, 0.08, 0.05 } or theme.C.text, 13);
        if hover and not W.drag then W.tip({ { M.TIP[mode], theme.C.title, 14 } }); end
        if (imgui.IsItemClicked(0) or viaPad) and not lit then
            require('modules.pad.wire').flipMode();
        end
    end
    return h;
end

return M;
