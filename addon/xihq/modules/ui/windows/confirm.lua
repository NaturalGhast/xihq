--[[
* XIHQ - the game's Yes / No questions in XIHQ's box, in XIV's look: a dark charcoal panel, the question at
* its top left, Yes and No side by side under it (the one the game's cursor is on lighter, with a soft glow),
* a plain X (No). Left/Right, Enter and Esc still work as in the game's own box.
* What it shows and how it answers: modules/ui/confirm.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local confirm = require('modules.ui.confirm');

local M = { wm = nil };

M.W, M.BW, M.BH, M.GAP, M.SIZE, M.LINE = 520, 110, 26, 20, 18, 24;   -- at 1080p
M.PAD, M.TOP, M.UNDER = 30, 20, 22;   -- the sides, over the question, between it and the buttons
M.BOTTOM = M.BH;                      -- under the buttons: about a button's height

-- XIV's look: the panel's top and bottom (a soft gradient), its edge; the buttons
M.LOOK = {
    top = { 0.21, 0.21, 0.21 }, bottom = { 0.17, 0.17, 0.17 }, alpha = 0.94, edge = { 1, 1, 1 }, edgeA = 0.16,
    text = { 0.94, 0.94, 0.94, 1 },
    btn = { 0.25, 0.25, 0.25 }, btnOn = { 0.38, 0.38, 0.38 }, btnDown = { 0.20, 0.20, 0.20 },
    bevelHi = { 1, 1, 1 }, bevelHiA = 0.22, bevelLo = { 0, 0, 0 }, bevelLoA = 0.45,
    glow = { 1, 1, 1 }, glowA = 0.10,
};

local quiet = false;   -- closing it ourselves (answered, or the game's box went): not a No

---How tall the box is for this many lines of question (1080p).
function M.height(lines) return M.TOP + math.max(1, lines) * M.LINE + M.UNDER + M.BH + M.BOTTOM; end

local function lines(text)
    local s = theme.s or 1;
    return W.wrap(text or '', (M.W - 2 * M.PAD) * s, M.SIZE);
end

---The panel: dark charcoal, a touch lighter at the top, a faint light edge, corners barely rounded.
function M.frame(dl, x0, y0, x1, y1)
    local L, s = M.LOOK, theme.s or 1;
    local r = 3 * s;
    local top, bottom = theme.u32(L.top, L.alpha), theme.u32(L.bottom, L.alpha);
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, bottom, r);
    dl:AddRectFilledMultiColor({ x0 + r, y0 + r }, { x1 - r, y1 - r }, top, top, bottom, bottom);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32(L.edge, L.edgeA), r, 0, 1 * s);
    return true;
end

---The X: thin and white, no box round it.
function M.closeLook(dl, x0, y0, x1, y1, hover)
    local s = theme.s or 1;
    local p = (x1 - x0) * 0.32;
    local c = theme.u32({ 1, 1, 1 }, hover and 1 or 0.8);
    dl:AddLine({ x0 + p, y0 + p }, { x1 - p, y1 - p }, c, 1.4 * s);
    dl:AddLine({ x1 - p, y0 + p }, { x0 + p, y1 - p }, c, 1.4 * s);
end

---A button: a dark bevelled rectangle (light top edge, dark bottom edge), its words in white; the one the
---game's cursor is on (or under the mouse) lighter, with a soft glow round it.
function M.button(dl, x0, y0, x1, y1, label, on, down)
    local L, s = M.LOOK, theme.s or 1;
    local r = 2 * s;
    if on then
        for k = 3, 1, -1 do
            local g = k * 2 * s;
            dl:AddRectFilled({ x0 - g, y0 - g }, { x1 + g, y1 + g }, theme.u32(L.glow, L.glowA / k), r + g);
        end
    end
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32(down and L.btnDown or (on and L.btnOn or L.btn), 0.98), r);
    dl:AddLine({ x0 + r, y0 + 0.5 * s }, { x1 - r, y0 + 0.5 * s }, theme.u32(L.bevelHi, L.bevelHiA), 1 * s);
    dl:AddLine({ x0 + r, y1 - 0.5 * s }, { x1 - r, y1 - 0.5 * s }, theme.u32(L.bevelLo, L.bevelLoA), 1 * s);
    local tw, th = W.measure(label, 15);
    W.text(dl, (x0 + x1 - tw) / 2, (y0 + y1 - th) / 2, label, L.text, 15);
end

---Up, in the middle of the screen, as tall as the question needs.
function M.show()
    local wm = M.wm;
    if not wm or not confirm.q then return; end
    local st = wm.state('confirm');
    local s = theme.s or 1;
    st.h = M.height(#lines(confirm.q.text));
    if wm.isOpen('confirm') then return; end
    local io = imgui.GetIO();
    if io and io.DisplaySize and io.DisplaySize.x > 0 then
        st.x = math.floor((io.DisplaySize.x - M.W * s) / 2);
        st.y = math.floor(io.DisplaySize.y * 0.40 - st.h * s / 2);
    end
    wm.open('confirm');
end

function M.hide()
    if not M.wm then return; end
    quiet = true;
    pcall(M.wm.close, 'confirm');
    quiet = false;
end

local function draw(win)
    local q = confirm.q;
    if not q then return; end
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local y = win.y;
    for _, l in ipairs(lines(q.text)) do
        W.text(dl, win.x, y, l, M.LOOK.text, M.SIZE);
        y = y + M.LINE * s;
    end
    local bw, bh, gap = M.BW * s, M.BH * s, M.GAP * s;
    local bx = win.x + (win.w - 2 * bw - gap) / 2;
    local by = win.y + win.h - bh;
    for i, b in ipairs({ { q.yes or 'Yes', true, confirm.YES }, { q.no or 'No', false, confirm.NO } }) do
        local x = bx + (i - 1) * (bw + gap);
        imgui.SetCursorScreenPos({ x, by });
        local hit = imgui.InvisibleButton('##cf_' .. b[1], { math.max(1, bw), math.max(1, bh) });
        W.navLast('##cf_' .. b[1]);
        local hover, held = W.over(), imgui.IsItemActive();
        -- where the game's cursor is (Enter picks it), or under the mouse: lighter
        M.button(dl, x, by, x + bw, by + bh, b[1], q.cursor == b[3] or hover, held);
        if hit or W.padClicked(0) then confirm.answer(b[2]); end
    end
end

M.def = {
    id = 'confirm', title = 'Confirm', gameKeys = true, w = M.W, h = M.height(1), x = 0.36, y = 0.35, resizable = false,
    chrome = {
        noTitle = true,
        title = 24,                     -- the strip it's dragged by
        close = { 6, 6 },
        inset = { M.PAD, M.TOP, M.PAD, M.BOTTOM },
        frame = function (dl, x0, y0, x1, y1) return M.frame(dl, x0, y0, x1, y1); end,
        closeLook = function (...) return M.closeLook(...); end,
    },
    draw = draw,
    visible = function () return confirm.q ~= nil; end,
    -- the X: No (Esc goes to the game's own box first, which answers as it would)
    onClose = function () if not quiet and confirm.q then confirm.answer(false); end end,
};

---Wires the box to the game's questions.
function M.init(wm)
    M.wm = wm;
    confirm.onOpen, confirm.onClose = M.show, M.hide;
end

return M;
