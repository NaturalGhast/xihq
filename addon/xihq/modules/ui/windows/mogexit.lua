--[[
* XIHQ - the Mog House's "Heading outside, kupo?" when the game's Tab can't reach its door (modules/ui/mogexit),
* in the game's own Yes / No box's look (windows/confirm): Yes and No. Enter is Yes; Esc, B and the X are No; the pad
* goes to it (modules/pad/nav).
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local ex    = require('modules.ui.mogexit');

local M = { wm = nil };

local quiet = false;    -- closing it ourselves (answered): not a No
local shown = false;

-- The game's own Yes / No box's look (windows/confirm): the question at the top left, Yes (Enter's) lit.
local function draw(win)
    local cf = require('modules.ui.windows.confirm');
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    W.text(dl, win.x, win.y, ex.ASK, cf.LOOK.text, cf.SIZE);
    local bw, bh, gap = cf.BW * s, cf.BH * s, cf.GAP * s;
    local bx = win.x + (win.w - 2 * bw - gap) / 2;
    local by = win.y + win.h - bh;
    for i, b in ipairs({ { ex.YES, true }, { ex.NO, false } }) do
        local x = bx + (i - 1) * (bw + gap);
        imgui.SetCursorScreenPos({ x, by });
        local hit = imgui.InvisibleButton('##mx_' .. i, { math.max(1, bw), math.max(1, bh) });
        W.navLast('##mx_' .. i);
        local hover, held = W.over(), imgui.IsItemActive();
        cf.button(dl, x, by, x + bw, by + bh, b[1], b[2] or hover, held);
        if hit or W.padClicked(0) then if b[2] then ex.yes(); else ex.no(); end end
    end
end

local function look()
    local cf = require('modules.ui.windows.confirm');
    return cf;
end

M.def = {
    id = 'mogexit', title = ex.TITLE, w = 520, h = 20 + 24 + 22 + 26 + 26, x = 0.36, y = 0.35, resizable = false,
    chrome = {
        noTitle = true,
        title = 24,
        close = { 6, 6 },
        inset = { 30, 20, 30, 26 },
        frame = function (...) return look().frame(...); end,
        closeLook = function (...) return look().closeLook(...); end,
    },
    draw = draw,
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
            st.y = math.floor(io.DisplaySize.y * 0.40 - M.def.h * s / 2);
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
