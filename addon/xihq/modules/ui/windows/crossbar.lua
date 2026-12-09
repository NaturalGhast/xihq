--[[
* XIHQ - the cross hotbar (controller mode, modules/pad/xbar): two groups of eight, L2's and R2's, each the D-pad's
* four (a diamond) and the face buttons' four (a diamond). Hold L2 or R2 and press one of the eight to use it; the
* group held comes forward, the other fades. An expanded hold or double tap (options) shows its eight in the held
* group's place. The set's number sits between the groups (R1 steps through the eight sets).
*
* Its slots are the hotbars' (windows/hotbar.drawSlot): drag actions, items and gear sets on from their windows, drag
* one off to take it away, right-click (X with the pad) for its menu. Up while a pad is in use (or always, or never:
* the Controller page). Moved and sized in HUD Layout.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');

local M = {};

local SIZE, GAP = 40, 4;      -- a slot, and the gap in a diamond
local K = SIZE + GAP;         -- a diamond's arm (centre to a slot's centre)
local DIAMOND = 2 * K + SIZE; -- a diamond's width and height
local MID = 46;               -- between the groups: the set's number
local PAIR = 10;              -- between a group's two diamonds
local LABEL_H = 18;           -- the group's name over it
M.SIZE = SIZE;

local function xbar() return require('modules.pad.xbar'); end
local function pad() return require('modules.pad.init'); end
local function hotbar() return require('modules.ui.windows.hotbar'); end
local function binds() return require('modules.pad.binds'); end

---The whole bar's size (unscaled).
function M.box()
    local group = 2 * DIAMOND + PAIR;
    return 2 * group + MID, DIAMOND + LABEL_H;
end

---Whether it's up now: a pad in use, unless the Controller page says always or never.
function M.visible()
    local x = xbar();
    local show = x.opt('xb_show', 'pad');
    if show == 'never' then return false; end
    if show == 'always' then return true; end
    return pad().active();
end

---The kind of pad, for the buttons' names and marks: 'xbox', 'ps' or 'switch'.
function M.family()
    local p = pad();
    local names = p.S and rawget(p.S, 'names');
    if names == 'xbox' or names == 'ps' or names == 'switch' then return names; end
    local profile = p.S and rawget(p.S, 'profile');
    if profile == 'switch' then return 'switch'; end
    if p.seenVia == 'DirectInput' and profile ~= 'xbox' then return 'ps'; end
    return 'xbox';
end

-- the D-pad's four and the face buttons' four, as offsets from a diamond's centre (the slots' order: xbar.ORDER)
local ARM = { up = { 0, -1 }, right = { 1, 0 }, down = { 0, 1 }, left = { -1, 0 },
              y = { 0, -1 }, b = { 1, 0 }, a = { 0, 1 }, x = { -1, 0 } };

-- A button's mark in a slot's corner: a D-pad arrow, PlayStation's shapes, or the letter.
local FACE_COL = { a = { 0.45, 0.85, 0.40 }, b = { 0.95, 0.40, 0.35 }, x = { 0.35, 0.60, 0.95 }, y = { 0.95, 0.82, 0.30 } };
local PS_COL = { a = { 0.55, 0.70, 1.0 }, b = { 1.0, 0.45, 0.50 }, x = { 0.95, 0.55, 0.85 }, y = { 0.45, 0.90, 0.75 } };

function M.mark(dl, cx, cy, button, family, s)
    local r = 6 * s;
    dl:AddCircleFilled({ cx, cy }, r + 2 * s, theme.u32({ 0, 0, 0 }, 0.7), 16);
    local white = theme.u32({ 1, 1, 1 }, 0.95);
    if ARM[button] and (button == 'up' or button == 'down' or button == 'left' or button == 'right') then
        local d = ARM[button];
        local tx, ty = cx + d[1] * r * 0.8, cy + d[2] * r * 0.8;
        local px, py = -d[2], d[1];
        dl:AddTriangleFilled({ tx, ty }, { cx - d[1] * r * 0.4 + px * r * 0.7, cy - d[2] * r * 0.4 + py * r * 0.7 },
            { cx - d[1] * r * 0.4 - px * r * 0.7, cy - d[2] * r * 0.4 - py * r * 0.7 }, white);
        return;
    end
    if family == 'ps' then
        local c = theme.u32(PS_COL[button] or { 1, 1, 1 });
        local q = r * 0.6;
        if button == 'a' then
            dl:AddLine({ cx - q, cy - q }, { cx + q, cy + q }, c, 1.6 * s);
            dl:AddLine({ cx - q, cy + q }, { cx + q, cy - q }, c, 1.6 * s);
        elseif button == 'b' then dl:AddCircle({ cx, cy }, q, c, 14, 1.6 * s);
        elseif button == 'x' then dl:AddRect({ cx - q, cy - q }, { cx + q, cy + q }, c, 0, 0, 1.6 * s);
        else dl:AddTriangle({ cx, cy - q }, { cx + q, cy + q * 0.75 }, { cx - q, cy + q * 0.75 }, c, 1.6 * s); end
        return;
    end
    local letter = binds().NAMES[family == 'switch' and 'switch' or 'xbox'][button] or '?';
    local col = family == 'switch' and { 1, 1, 1 } or (FACE_COL[button] or { 1, 1, 1 });
    W.textCentre(dl, cx, cy - 7 * s, letter, col, 11, true);
end

---Uses a slot of a cross hotbar set ('x3', n): what is there, as a hotbar's.
function M.use(set, n)
    return hotbar().useSet(set, n);
end

-- One group (the eight of a side) at x, y: its two diamonds, its name over it. lit: held now; dim: the other side's.
local function group(win, ctx, set, side, x, y, lit, dim)
    local s, dl = win.s, win.dl;
    local xb = xbar();
    local fam = M.family();
    local name = xb.SIDE_LABEL[side];
    local names = binds().NAMES[fam] or binds().NAMES.xbox;
    if fam ~= 'xbox' then name = name:gsub('L2', names.l2):gsub('R2', names.r2); end
    local gw = 2 * DIAMOND + PAIR;
    W.textCentre(dl, x + gw / 2 * s, y, name, lit and theme.C.title or theme.C.dim, 12, true, true);
    local top = y + LABEL_H * s;
    local base = xb.BASE[side];
    for i, button in ipairs(xb.ORDER) do
        local face = i > 4;
        local dcx = x + ((face and (DIAMOND + PAIR) or 0) + DIAMOND / 2) * s;
        local dcy = top + DIAMOND / 2 * s;
        local arm = ARM[button];
        local sx = dcx + (arm[1] * K - SIZE / 2) * s;
        local sy = dcy + (arm[2] * K - SIZE / 2) * s;
        local n = base + i;
        ctx.label = '';
        hotbar().drawSlot(xb.setName(set), n, sx, sy, ctx, ('##xb_%s_%d'):format(side, n));
        M.mark(dl, sx + 7 * s, sy + 7 * s, button, fam, s);
        local p = xb.pressed;
        if p and p.n == n and p.side == side and os.clock() - p.at < 0.25 then
            dl:AddRect({ sx - 1 * s, sy - 1 * s }, { sx + (SIZE + 1) * s, sy + (SIZE + 1) * s }, theme.u32(theme.C.accent, 0.9), 6 * s, 0, 2.5 * s);
        end
        if dim then dl:AddRectFilled({ sx, sy }, { sx + SIZE * s, sy + SIZE * s }, theme.u32({ 0, 0, 0 }, 0.45), 6 * s); end
    end
    if lit then
        dl:AddRect({ x - 4 * s, top - 4 * s }, { x + (gw + 4) * s, top + (DIAMOND + 4) * s }, theme.u32(theme.C.accent, 0.5), 8 * s, 0, 1.5 * s);
    end
end

local function draw(win)
    local s, dl = win.s, win.dl;
    local xb = xbar();
    local set = xb.set();
    local ctx = hotbar().slotFrame(s, dl);
    ctx.size = SIZE;
    local side = xb.side;
    -- the group on the left shows L2's eight, or the expanded / double-tap eight held from L2; the same on the right
    local leftSide, rightSide = 'L', 'R';
    if side == 'LR' or side == 'LL' then leftSide = side; end
    if side == 'RL' or side == 'RR' then rightSide = side; end
    local gw = 2 * DIAMOND + PAIR;
    local leftLit = side == 'L' or side == 'LR' or side == 'LL';
    local rightLit = side == 'R' or side == 'RL' or side == 'RR';
    group(win, ctx, set, leftSide, win.x, win.y, leftLit, rightLit);
    group(win, ctx, set, rightSide, win.x + (gw + MID) * s, win.y, rightLit, leftLit);
    -- the set between the groups; a click steps it (as R1)
    local cx = win.x + (gw + MID / 2) * s;
    local cy = win.y + (LABEL_H + DIAMOND / 2) * s;
    imgui.SetCursorScreenPos({ cx - 16 * s, cy - 18 * s });
    local _, _, hover = W.hit('##xbset', 32 * s, 36 * s);
    W.textCentre(dl, cx, cy - 12 * s, tostring(set), hover and theme.C.title or theme.C.text, 20, true, true);
    local fam = M.family();
    W.textCentre(dl, cx, cy + 10 * s, (binds().NAMES[fam] or binds().NAMES.xbox).r1, theme.C.dim, 10, true, true);
    if hover and not W.drag then
        W.tip({ { ('Cross hotbar set %d'):format(set), theme.C.title, 14 }, { 'Click: next set. Right-click: previous.', theme.C.dim, 12 } });
    end
    if imgui.IsItemClicked(0) then xb.step(1); end
    if imgui.IsItemClicked(1) then xb.step(-1); end
end

---The Controller page of XIHQ's settings.
---The slots of the cross hotbar set shown, to put what onto (an action, a macro: as dragged): a menu of the 16 of
---L2 and R2, each with what's on it now. For a pad (no dragging); the mouse can use it too.
function M.placeMenu(what)
    local W = require('modules.ui.widgets');
    local xb, b = xbar(), binds();
    local set = xb.set();
    local fam = M.family();
    local items = {};
    for _, side in ipairs({ { 'l2', 0 }, { 'r2', 8 } }) do
        for i, btn in ipairs(xb.ORDER) do
            local n = side[2] + i;
            local now = hotbar().get(xb.setName(set), n);
            local label = b.label(side[1] .. '+' .. btn, fam) .. (now and now.name and ('  (' .. now.name .. ')') or '');
            items[#items + 1] = { label, function ()
                local copy = {};
                for k, v in pairs(what) do if k ~= 'from' then copy[k] = v; end end
                hotbar().put(xb.setName(set), n, copy);
            end };
        end
    end
    W.openMenu(('Cross hotbar set %d: %s'):format(set, what.name or '?'), items);
end

function M.openSettings()
    local cfg = require('modules.ui.windows.xihqconfig');
    cfg.show(require('modules.ui.wm'), 'Controller');
end

M.def = {
    id = 'crossbar', hud = true, label = 'Cross hotbar',
    w = select(1, M.box()), h = select(2, M.box()),
    x = 0.5, y = 0.64, anchorX = 0.5, anchorY = 0.5,
    width = function () return (M.box()); end,
    height = function () return select(2, M.box()); end,
    visible = M.visible,
    draw = draw,
};

function M.register(wm)
    if not wm.defs.crossbar then wm.register(M.def); end
end

return M;
