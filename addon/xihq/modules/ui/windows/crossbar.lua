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

-- XIV's shape: a diamond three slots across but squat, its top and bottom slots stacked close (the arms across
-- a slot and a gap, up and down half that); the halves close to the middle line.
local SIZE, GAP = 40, 4;      -- a slot, and the gap in a diamond
local K = SIZE + GAP;         -- a diamond's arm across (centre to a slot's centre)
local KY = 25;                -- its arm up and down (the top and bottom slots 10 apart)
local DIAMOND = 2 * K + SIZE; -- a diamond's width
local DH = 2 * KY + SIZE;     -- and height
local MID = 28;               -- between the groups: the middle line
local PAIR = 17;              -- between a group's two diamonds
local LABEL_H = 18;           -- the group's name over it
M.SIZE, M.K, M.KY, M.DIAMOND, M.DH, M.LABEL_H, M.MID, M.PAIR = SIZE, K, KY, DIAMOND, DH, LABEL_H, MID, PAIR;

local function xbar() return require('modules.pad.xbar'); end
local function pad() return require('modules.pad.init'); end
local function hotbar() return require('modules.ui.windows.hotbar'); end
local function binds() return require('modules.pad.binds'); end

local FOOT = 24;   -- under the diamonds: SET n under the both-triggers block

---The whole bar's size (unscaled).
function M.box()
    local group = 2 * DIAMOND + PAIR;
    return 2 * group + MID + 2 * M.wxSide(), DH + LABEL_H + FOOT + M.wxTop();
end

---Whether it's up now: a pad in use, unless the Controller page says always or never.
function M.visible()
    local x = xbar();
    local show = x.opt('xb_show', 'pad');
    if M.assigning then return true; end
    if show == 'never' then return false; end
    if show == 'always' then return true; end
    return pad().inUse();
end

---Whether the keyboard hotbars give way to it now (shown for the pad; unless the Controller page keeps them).
function M.hidesHotbars()
    local x = xbar();
    if x.opt('xb_show', 'pad') ~= 'pad' or x.opt('xb_kb_bars', false) == true then return false; end
    return M.visible();
end

---CHANGE SET over the bar while R1 is held: the D-pad's sets (5 up, 6 right, 7 down, 8 left) at the left, the
---face buttons' (1 Y, 2 B, 3 A, 4 X) at the right, the set shown in gold. cx: the bar's middle, bottom: above it.
function M.drawPicker(dl, cx, bottom, s, set, fam)
    local ov = require('modules.pad.overlay');
    local w, h = 300 * s, 118 * s;
    local x0, y0 = cx - w / 2, bottom - h;
    dl:AddRectFilled({ x0, y0 }, { x0 + w, y0 + h }, theme.u32({ 0.04, 0.05, 0.08 }, 0.9), 12 * s);
    dl:AddRect({ x0, y0 }, { x0 + w, y0 + h }, theme.u32(theme.C.line, 1), 12 * s, 0, 1.2 * s);
    local arm, box = 30 * s, 24 * s;
    local function num(x, y, n)
        local on = n == set;
        dl:AddRectFilled({ x - box / 2, y - box / 2 }, { x + box / 2, y + box / 2 },
            theme.u32(on and { 0.30, 0.22, 0.05 } or { 0.10, 0.10, 0.12 }, 0.95), 6 * s);
        dl:AddRect({ x - box / 2, y - box / 2 }, { x + box / 2, y + box / 2 },
            theme.u32(on and theme.C.gold or theme.C.line, 1), 6 * s, 0, (on and 2 or 1) * s);
        local _, th = W.measure(tostring(n), 14, true);
        W.textCentre(dl, x, y - th / 2, tostring(n), on and theme.C.gold or theme.C.text, 14, true);
    end
    local cy = y0 + 50 * s;
    local pos = { up = { 0, -1 }, right = { 1, 0 }, down = { 0, 1 }, left = { -1, 0 },
                  y = { 0, -1 }, b = { 1, 0 }, a = { 0, 1 }, x = { -1, 0 } };
    local pick = xbar().PICK;
    for _, side in ipairs({ { -w / 4, { 'up', 'right', 'down', 'left' } }, { w / 4, { 'y', 'b', 'a', 'x' } } }) do
        local gx = cx + side[1];
        if side[1] < 0 then   -- a D-pad
            local k = 6 * s;
            dl:AddRectFilled({ gx - k, cy - 15 * s }, { gx + k, cy + 15 * s }, theme.u32({ 0.6, 0.6, 0.65 }, 0.9), 2 * s);
            dl:AddRectFilled({ gx - 15 * s, cy - k }, { gx + 15 * s, cy + k }, theme.u32({ 0.6, 0.6, 0.65 }, 0.9), 2 * s);
        end
        for _, btn in ipairs(side[2]) do
            local p = pos[btn];
            local bx, by = gx + p[1] * (arm + 6 * s), cy + p[2] * arm;
            if side[1] > 0 then ov.face(dl, gx + p[1] * 11 * s, cy + p[2] * 11 * s, 6 * s, btn, fam, theme, W); end
            num(bx + p[1] * 8 * s, by, pick[btn]);
        end
        W.textCentre(dl, gx, y0 + h - 22 * s, 'CHANGE SET', theme.C.dim, 11, true);
    end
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

-- Where a side's diamond goes: the half of the bar (0 left, 1 right) and its place in the half (0, 1). Display type
-- 'split' (to start): each half a side's D-pad and buttons; 'paired': both D-pads at the left, both buttons right.
function M.place(side, face)
    local right = side:sub(1, 1) == 'R';
    if xbar().opt('xb_layout', 'split') == 'paired' then return face and 1 or 0, right and 1 or 0; end
    return right and 1 or 0, face and 1 or 0;
end

---A side's name as the pad has it ('L2', 'L2 > R2', 'ZL x2').
function M.sideName(side)
    local fam = M.family();
    local name = xbar().SIDE_LABEL[side];
    local names = binds().NAMES[fam] or binds().NAMES.xbox;
    name = name:gsub('L2', ''):gsub('R2', ''):gsub('', names.l2):gsub('', names.r2);   -- (LT / RT on an Xbox pad)
    return name;
end

---A side's name over its diamonds, centred on cx, its top at y (col: lit or dim). modules/ui/padglyph draws
---XIV's trigger glyphs here instead when imported.
function M.sideLabel(dl, cx, y, side, col, s)
    W.textCentre(dl, cx, y, M.sideName(side), col, 12, true, true);
end

-- Points handed to ImGui, kept (it copies them), and the colours and lists the draw uses each frame, made once.
local PA, PB = { 0, 0 }, { 0, 0 };
local BLACK3 = { 0, 0, 0 };
local FACES = { false, true };
local WX_SIDES = { 'LL', 'RR' };

-- A side's diamond (the D-pad's four, or the face buttons') with its top-left at x, y. dim: another side's held.
local function diamond(win, ctx, side, face, x, y, dim)
    local s, dl = win.s, win.dl;
    local xb = xbar();
    local fam = M.family();
    local help = xb.opt('xb_help', false) == true;   -- (XIV's bar has no marks on its slots)
    for i = face and 5 or 1, face and 8 or 4 do
        local button = xb.ORDER[i];
        local arm = ARM[button];
        local sx = x + (DIAMOND / 2 + arm[1] * K - SIZE / 2) * s;
        local sy = y + (DH / 2 + arm[2] * KY - SIZE / 2) * s;
        local set, n = xb.ref(side, i);
        local key = xb.BASE[side] + i;
        ctx.label = '';
        hotbar().drawSlot(set, n, sx, sy, ctx, ('##xb_%s_%d'):format(side, key));
        if help then M.mark(dl, sx + 7 * s, sy + 7 * s, button, fam, s); end
        local p = xb.pressed;
        if p and p.n == key and p.side == side and os.clock() - p.at < 0.25 then
            local a, b = PA, PB;
            a[1], a[2], b[1], b[2] = sx - 1 * s, sy - 1 * s, sx + (SIZE + 1) * s, sy + (SIZE + 1) * s;
            dl:AddRect(a, b, theme.u32(theme.C.accent, 0.9), 6 * s, 0, 2.5 * s);
        end
        if dim then
            local a, b = PA, PB;
            a[1], a[2], b[1], b[2] = sx, sy, sx + SIZE * s, sy + SIZE * s;
            dl:AddRectFilled(a, b, theme.u32(BLACK3, 0.45), 6 * s);
        end
    end
end

-- XIV's backing behind a held set's diamond (ActionCross list 7's first: a soft cream square, 104 x 104, its body
-- LIT_IN of its pixels in from each edge); the WXHB's own copy (ActionDoubleCross list 6) is the same picture.
M.LIT = { 'ActionCross', 7, 1 };
M.LIT_WX = { LL = { 'ActionDoubleCrossLeft', 6, 1 }, RR = { 'ActionDoubleCrossRight', 6, 1 } };
M.LIT_IN, M.LIT_ALPHA = 10, 0.35;

---A held set's diamond lit, its top-left at x, y: XIV's soft backing (its body over the diamond, 4 px round it), or
---(not imported) an outline. ref: the part (the WXHB's own, else the bar's). Returns 'xiv' or 'drawn'.
function M.litDiamond(dl, x, y, s, ref)
    local x0, y0 = x - 4 * s, y - 4 * s;
    local x1, y1 = x + (DIAMOND + 4) * s, y + (DH + 4) * s;
    if theme.raw then
        local _, _, _, _, _, pw = theme.raw(ref or M.LIT);
        pw = tonumber(pw);
        if pw then
            local k = (x1 - x0) / (pw - 2 * M.LIT_IN);
            local kv = (y1 - y0) / (pw - 2 * M.LIT_IN);
            local a = math.floor(M.LIT_ALPHA * 255 + 0.5);
            if theme.piece(dl, ref or M.LIT, x0 - M.LIT_IN * k, y0 - M.LIT_IN * kv, x1 + M.LIT_IN * k, y1 + M.LIT_IN * kv,
                a * 0x1000000 + 0xFFFFFF) then
                return 'xiv';
            end
        end
    end
    PA[1], PA[2], PB[1], PB[2] = x0, y0, x1, y1;
    dl:AddRect(PA, PB, theme.u32(theme.C.accent, 0.5), 8 * s, 0, 1.5 * s);
    return 'drawn';
end

---How opaque a side is (0.1..1): the Controller page's transparency for the set held, the other, or none held.
function M.opacity(lit, dim)
    local k = (lit and 'xb_alpha_active') or (dim and 'xb_alpha_inactive') or 'xb_alpha_std';
    local v = tonumber(xbar().opt(k, 100)) or 100;
    return math.max(0.1, math.min(1, v / 100));
end

local function withAlpha(a, fn, ...)
    if a >= 0.999 or not ImGuiStyleVar_Alpha then return fn(...); end
    theme.pushAlpha(a);   -- (theme: its colours packed at this strength too)
    local ok, err = pcall(fn, ...);
    theme.popAlpha();
    if not ok then error(err, 0); end
end

-- One side's eight (two diamonds) where M.place puts them in the bar at ox, oy (solo: side by side, a WXHB's own
-- box). lit: held now; dim: another side's held.
local function sideGroupIn(win, ctx, side, ox, oy, lit, dim, solo)
    local s, dl = win.s, win.dl;
    local gw = 2 * DIAMOND + PAIR;
    local top = oy + LABEL_H * s;
    for _, face in ipairs(FACES) do
        local half, pos = M.place(side, face);
        if solo then half, pos = 0, face and 1 or 0; end
        local x = ox + (half * (gw + MID) + pos * (DIAMOND + PAIR)) * s;
        if lit then M.litDiamond(dl, x, top, s, M.LIT_WX[side]); end   -- (under its slots)
        diamond(win, ctx, side, face, x, top, dim);
    end
end
local function sideGroup(win, ctx, side, ox, oy, lit, dim, solo)
    withAlpha(M.opacity(lit, dim), sideGroupIn, win, ctx, side, ox, oy, lit, dim, solo);
end

---Whether the double taps' eights (L2 x2, R2 x2) are the WXHB, in boxes over the bar.
function M.wxSeparate()
    return xbar().opt('xb_double', true) ~= false;
end

---Whether the WXHB are HUD elements of their own (WXHB apart; XIV's "Position WXHB separately", off to start).
---Off: they're part of the cross hotbar's element, beyond its ends.
function M.wxApart()
    return M.wxSeparate() and xbar().opt('xb_wx_apart', false) == true;
end

-- Where XIV has the WXHB: beyond the bar's ends (each one's middle WX_OUT past the bar's edge), raised so its
-- bottom is WX_GAP over the top of the bar's slots.
M.WX_OUT, M.WX_GAP = 10, 2;

local function wxW() return xbar().wxBoth() and (2 * DIAMOND + PAIR) or DIAMOND; end
M.wxWidth = wxW;

local function embedded() return M.wxSeparate() and not M.wxApart(); end

---The room over the bar for the WXHB when they're part of it (unscaled; 0: none).
function M.wxTop()
    if not embedded() then return 0; end
    return DH + M.WX_GAP - LABEL_H;
end

---The room each side of the bar for them (unscaled; 0: none).
function M.wxSide()
    if not embedded() then return 0; end
    return M.WX_OUT + wxW() / 2;
end

---A WXHB's top-left (unscaled), from the bar's top-left: 'LL' left of it, 'RR' right.
function M.wxAt(side)
    local x = (side == 'RR') and (2 * (2 * DIAMOND + PAIR) + MID) + M.WX_OUT - wxW() / 2 or -M.WX_OUT - wxW() / 2;
    return x, LABEL_H - M.WX_GAP - DH;
end

-- A diamond's middle: a small D-pad, or the face buttons as dots in their colours (the expanded hold's block).
local function hubGlyph(dl, cx, cy, s, face, fam)
    local c = theme.u32({ 0.85, 0.82, 0.72 }, 0.9);
    if not face then
        local k, l = 3 * s, 9 * s;
        dl:AddRectFilled({ cx - k, cy - l }, { cx + k, cy + l }, c, 1.5 * s);
        dl:AddRectFilled({ cx - l, cy - k }, { cx + l, cy + k }, c, 1.5 * s);
        return;
    end
    local cols = (require('modules.pad.overlay').FACE[fam] or require('modules.pad.overlay').FACE.xbox);
    for btn, d in pairs({ y = { 0, -1 }, b = { 1, 0 }, a = { 0, 1 }, x = { -1, 0 } }) do
        dl:AddCircleFilled({ cx + d[1] * 6 * s, cy + d[2] * 6 * s }, 3 * s, theme.u32(cols[btn] or { 1, 1, 1 }, 0.95), 10);
    end
end

---The bar's whole width (unscaled).
local function barW() return 2 * (2 * DIAMOND + PAIR) + MID; end

-- Both triggers held (L2 then R2, or R2 then L2): one block of the half its source shows, in the bar's middle on a
-- soft gold ground, a small D-pad and the face buttons in its diamonds' middles. Returns the block's middle x.
local function drawBlock(win, ctx, side)
    local s, dl = win.s, win.dl;
    local bw = 2 * DIAMOND + PAIR;
    local x0 = win.x + (barW() - bw) / 2 * s;
    local top = win.y + LABEL_H * s;
    dl:AddRectFilled({ x0 - 12 * s, top - 10 * s }, { x0 + (bw + 12) * s, top + (DH + 10) * s },
        theme.u32({ 0.96, 0.86, 0.62 }, 0.22), 16 * s);
    dl:AddRect({ x0 - 12 * s, top - 10 * s }, { x0 + (bw + 12) * s, top + (DH + 10) * s },
        theme.u32(theme.C.gold, 0.55), 16 * s, 0, 1.5 * s);
    local fam = M.family();
    withAlpha(M.opacity(true, false), function ()
        for _, face in ipairs({ false, true }) do
            local x = x0 + (face and (DIAMOND + PAIR) or 0) * s;
            diamond(win, ctx, side, face, x, top, false);
            hubGlyph(dl, x + DIAMOND / 2 * s, top + DH / 2 * s, s, face, fam);
        end
    end);
    return x0 + bw / 2 * s;
end

M.PILL_DX, M.PILL_DY = 64, 24;   -- (unscaled) the hotbar help's names: how far out from a diamond's middle
M.PILL_MAXW = 136;               -- (unscaled) a name's pill at most this wide: smaller, else cut short
M.PILL_GAP = 4;                  -- (unscaled) between two pills, past their glows
M.PILL_SIZES = { 12, 10.5 };

---A name fitted in a pill at most maxW wide (measure(text, size): w, h): its text, size, w, h. Smaller first, then
---cut short with "...".
function M.fitName(name, maxW, s, measure)
    local pad = 16 * s;
    for _, sz in ipairs(M.PILL_SIZES) do
        local tw, th = measure(name, sz);
        if tw + pad <= maxW then return name, sz, tw, th; end
    end
    local sz = M.PILL_SIZES[#M.PILL_SIZES];
    local cut = name;
    while #cut > 1 do
        cut = cut:sub(1, #cut - 1):gsub('[%s:,%-]+$', '');
        local t = cut .. '...';
        local tw, th = measure(t, sz);
        if tw + pad <= maxW then return t, sz, tw, th; end
    end
    local tw, th = measure(name, sz);
    return name, sz, tw, th;
end

---The names' pills of diamonds side by side (centres: { { cx, face } }), above bottom: each in its arm's place,
---none over another (a row's pushed apart as little as it takes, around where they'd be). nameOf(i): slot i's
---name. Returns { { name, size, tw, th, x0, y0, x1, y1 } }.
function M.pillLayout(centres, bottom, s, nameOf, measure)
    local xb = xbar();
    measure = measure or function (t, sz) return W.measure(t, sz, true); end
    local rows, all, hMax = { [-1] = {}, [0] = {}, [1] = {} }, {}, 0;
    for _, c in ipairs(centres) do
        for i = c[2] and 5 or 1, c[2] and 8 or 4 do
            local name = nameOf(i);
            if name and name ~= '' then
                local d = ARM[xb.ORDER[i]];
                local text, size, tw, th = M.fitName(name, M.PILL_MAXW * s, s, measure);
                local it = { name = text, size = size, tw = tw, th = th, w = tw + 16 * s, h = th + 6 * s,
                    want = c[1] + d[1] * M.PILL_DX * s, row = d[2] };
                hMax = math.max(hMax, it.h);
                table.insert(rows[d[2]], it);
                all[#all + 1] = it;
            end
        end
    end
    local gap = (M.PILL_GAP + 4) * s;   -- (4: the two glows)
    local dy = math.max(M.PILL_DY * s, hMax + gap);
    local cy = bottom - dy - hMax / 2;
    for r, list in pairs(rows) do
        table.sort(list, function (a, b) return a.want < b.want; end);
        -- runs of pills side by side, each run as near where its pills would be as it can (their mean)
        local runs = {};
        for _, it in ipairs(list) do
            local run = { items = { it }, n = 1, total = it.w, sum = it.want - it.w / 2 };
            run.x = run.sum;
            while #runs > 0 and runs[#runs].x + runs[#runs].total + gap > run.x do
                local p = table.remove(runs);
                p.sum = p.sum + run.sum - (p.total + gap) * run.n;
                p.n, p.total = p.n + run.n, p.total + gap + run.total;
                for _, x in ipairs(run.items) do p.items[#p.items + 1] = x; end
                p.x = p.sum / p.n;
                run = p;
            end
            runs[#runs + 1] = run;
        end
        local yc = cy + r * dy;
        for _, run in ipairs(runs) do
            local x = run.x;
            for _, it in ipairs(run.items) do
                it.x0, it.x1, it.y0, it.y1 = x, x + it.w, yc - it.h / 2, yc + it.h / 2;
                x = it.x1 + gap;
            end
        end
    end
    return all;
end

---Hotbar help: the held side's names as pills around its diamonds (centres), above bottom (drawn over everything).
function M.namePills(dl, centres, bottom, s, side)
    local xb = xbar();
    local list = M.pillLayout(centres, bottom, s, function (i)
        local set, n = xb.ref(side, i);
        local slot = hotbar().get(set, n);
        return slot and slot.name;
    end);
    for _, p in ipairs(list) do
        local h, px, py = p.y1 - p.y0, (p.x0 + p.x1) / 2, (p.y0 + p.y1) / 2;
        dl:AddRectFilled({ p.x0 - 2 * s, p.y0 - 2 * s }, { p.x1 + 2 * s, p.y1 + 2 * s },
            theme.u32({ 0.30, 0.60, 1.00 }, 0.25), h / 2 + 2 * s);
        dl:AddRectFilled({ p.x0, p.y0 }, { p.x1, p.y1 }, theme.u32({ 0.07, 0.20, 0.45 }, 0.92), h / 2);
        dl:AddRect({ p.x0, p.y0 }, { p.x1, p.y1 }, theme.u32({ 0.45, 0.72, 1.00 }, 0.8), h / 2, 0, 1 * s);
        W.textCentre(dl, px, py - p.th / 2, p.name, { 1, 1, 1, 1 }, p.size, true);
    end
end

---Hotbar help on: the names of what's held over it (its two diamonds at x0 and x1, their middles; the bar's top).
local HELP_AT = { { 0, false }, { 0, true } };   -- (namePills reads them, keeps none)
local function helpOver(side, x0, x1, top, s)
    if not side or xbar().opt('xb_names', true) == false then return; end
    HELP_AT[1][1], HELP_AT[2][1] = x0, x1;
    M.namePills(imgui.GetForegroundDrawList(), HELP_AT, top - 14 * s, s, side);
end

-- (draw: the WXHB's box and the bar's, moved down under them; kept from frame to frame)
local WX_WIN = { LL = {}, RR = {} };
local BAR_META = {};
local BAR_WIN = setmetatable({}, BAR_META);
-- (draw: a held half's help over its two diamonds)
local function helpHalf(win, sd, lit, gw, s)
    if not lit then return; end
    local x1, x2;
    for k, face in ipairs(FACES) do
        local half, pos = M.place(sd, face);
        local x = win.x + (half * (gw + MID) + pos * (DIAMOND + PAIR) + DIAMOND / 2) * s;
        if k == 1 then x1 = x; else x2 = x; end
    end
    helpOver(sd, x1, x2, win.y + LABEL_H * s, s);
end

---The set's label: "SET 5" (one line, digits from the number itself).
function M.setLabel(n)
    n = math.floor(tonumber(n) or 1);
    return 'SET ' .. string.format('%d', n);
end

local function draw(win)
    local top, side0 = M.wxTop(), M.wxSide();
    if top > 0 then   -- the WXHB as part of the bar: beyond its ends, raised; the bar under and between them
        local bx, by = win.x + side0 * win.s, win.y + top * win.s;
        for _, side in ipairs(WX_SIDES) do
            if M.wxVisible(side) then
                local ax, ay = M.wxAt(side);
                local w = WX_WIN[side];
                w.x, w.y, w.s, w.dl = bx + ax * win.s, by + ay * win.s, win.s, win.dl;
                pcall(M.drawWxAt, side, w);
            end
        end
        BAR_META.__index = win;
        BAR_WIN.x, BAR_WIN.y = bx, by;
        win = BAR_WIN;
    end
    local s, dl = win.s, win.dl;
    local xb = xbar();
    local set = xb.set();
    local ctx = hotbar().slotFrame(s, dl);
    ctx.size = SIZE;
    local side = xb.side;
    if M.assigning then side = M.assigning.side; end   -- (placing: the triggers held show their half)
    local sep = M.wxSeparate();
    local wxHeld = sep and (side == 'LL' or side == 'RR');
    local gw = 2 * DIAMOND + PAIR;
    local block = side == 'LR' or side == 'RL';
    local blockX;
    if block then
        blockX = drawBlock(win, ctx, side);
        local half = (DIAMOND + PAIR) / 2 * s;
        helpOver(side, blockX - half, blockX + half, win.y + LABEL_H * s, s);
        local n = xb.source(side);
        if n ~= 'own' then set = n; end   -- (SET n: the set the block shows)
    else
        -- the left half shows L2's eight, or (no WXHB box of its own) the double tap's; the same on the right
        local leftSide, rightSide = 'L', 'R';
        if side == 'LL' and not sep then leftSide = side; end
        if side == 'RR' and not sep then rightSide = side; end
        local leftLit = side == 'L' or leftSide ~= 'L';
        local rightLit = side == 'R' or rightSide ~= 'R';
        sideGroup(win, ctx, leftSide, win.x, win.y, leftLit, rightLit or wxHeld);
        sideGroup(win, ctx, rightSide, win.x, win.y, rightLit, leftLit or wxHeld);
        helpHalf(win, leftSide, leftLit, gw, s);
        helpHalf(win, rightSide, rightLit, gw, s);
        if xb.opt('xb_guide', true) ~= false then   -- the triggers' names over their diamonds
            if xb.opt('xb_layout', 'split') == 'paired' then
                for _, sd in ipairs({ { leftSide, leftLit }, { rightSide, rightLit } }) do
                    for _, face in ipairs({ false, true }) do
                        local half, pos = M.place(sd[1], face);
                        local x = win.x + (half * (gw + MID) + pos * (DIAMOND + PAIR) + DIAMOND / 2) * s;
                        M.sideLabel(dl, x, win.y, sd[1], sd[2] and theme.C.title or theme.C.dim, s);
                    end
                end
            else
                M.sideLabel(dl, win.x + gw / 2 * s, win.y, leftSide, leftLit and theme.C.title or theme.C.dim, s);
                M.sideLabel(dl, win.x + (gw + MID + gw / 2) * s, win.y, rightSide, rightLit and theme.C.title or theme.C.dim, s);
            end
        end
    end
    -- the middle line between the halves; under it, XIV's one line: SET n and the button that changes it (a click
    -- steps it, as R1)
    local cx = win.x + (gw + MID / 2) * s;
    local top = win.y + LABEL_H * s;
    if not block then
        PA[1], PA[2], PB[1], PB[2] = cx, top + 4 * s, cx, top + (DH - 4) * s;
        dl:AddLine(PA, PB, theme.u32(theme.C.gold, 0.75), 1.5 * s);
    end
    local fam = M.family();
    local ov = require('modules.pad.overlay');
    local by = win.y + (LABEL_H + DH + 14) * s;
    local pet = not block and xb.petShown();   -- the pet set up: PET (R1: your set)
    local label = pet and 'PET' or M.setLabel(set);
    local tw = W.measure(label, 13, true);
    local bw = ov.shoulder(nil, 0, 0, 16 * s, 'r1', fam, theme, W);
    local x0 = cx - (tw + 6 * s + bw) / 2;
    PA[1], PA[2] = x0, by - 10 * s;
    imgui.SetCursorScreenPos(PA);
    local _, _, hover = W.hit('##xbset', tw + 6 * s + bw, 20 * s);
    W.text(dl, x0, by - 8 * s, label, hover and theme.C.title or theme.C.gold, 13, true, true);
    ov.shoulder(dl, x0 + tw + 6 * s, by, 16 * s, 'r1', fam, theme, W);
    if M.assigning then pcall(M.drawAssign, win); end
    if pad().picking() or (M.assigning and M.assigning.r1) then
        M.drawPicker(imgui.GetForegroundDrawList(), cx, win.y - 8 * s, s, set, fam);
    end
    if hover and not W.drag then
        W.tip(pet and { { 'Pet set', theme.C.title, 14 }, { 'Click: your set.', theme.C.dim, 12 } }
            or { { ('Cross hotbar set %d'):format(set), theme.C.title, 14 }, { xb.petOut() and 'Click: the pet set.' or 'Click: next set. Right-click: previous.', theme.C.dim, 12 } });
    end
    if imgui.IsItemClicked(0) then xb.step(1); end
    if imgui.IsItemClicked(1) then xb.step(-1); end
end

-- ---------------------------------------------------------------- putting something on it with the pad

-- Set to cross hotbar with the pad (XIV's Hotbar Palette): the windows step aside, the bar shows as it is, and a
-- prompt asks for a button combination. L2 / R2 held (both: the expanded hold, the first held picks) and a D-pad or
-- face button puts it there at once, with a flash; R1 held and a button picks the set first (a tap steps it); B
-- or Esc leaves. One placing, then back to the window. It ends by itself when the windows it stepped aside from
-- close, the set changes other than by its R1, the input mode changes, or it isn't on screen (the bar hidden: a
-- cutscene, a game menu).
M.assigning = nil;   -- { what, first = 'l2' | 'r2' (held first), r1 = held, set, windows, unseen = frames }
M.ASSIGN_UNSEEN = 30;   -- frames it may go undrawn before it ends

---A slot's centre (unscaled, from the bar's top-left), n 1..16.
function M.slotAt(n)
    local xb = xbar();
    local i = (n - 1) % 8 + 1;
    local button = xb.ORDER[i];
    local gw = 2 * DIAMOND + PAIR;
    local arm = ARM[button];
    local half, pos = M.place(n > 8 and 'R' or 'L', i > 4);
    local x = half * (gw + MID) + pos * (DIAMOND + PAIR) + DIAMOND / 2 + arm[1] * K;
    return x, LABEL_H + DH / 2 + arm[2] * KY;
end

---The windows' one-frame pad presses let go. The frames the palette takes never reach them (modules/pad tick), so
---the X that opened it would still read as pressed when it ends, and open it again at once.
local function quietNav()
    for _, name in ipairs({ 'modules.pad.nav', 'modules.pad.hudfocus' }) do
        local n = package.loaded[name];
        if type(n) == 'table' then
            n.clickNow, n.rightNow = false, false;
            if n.yNow ~= nil then n.yNow = false; end
        end
    end
end

function M.assign(what)
    local open = {};
    local nav = package.loaded['modules.pad.nav'];
    if type(nav) == 'table' and type(nav.windows) == 'function' then
        local ok, list = pcall(nav.windows);
        if ok and type(list) == 'table' then open = list; end
    end
    M.assigning = { what = what, set = xbar().set(), windows = open, unseen = 0, mode = M.inputMode(),
        navCur = type(nav) == 'table' and nav.cur or nil };
    local Wd = package.loaded['modules.ui.widgets'];
    if Wd and Wd.menu then Wd.closeMenu(); end   -- one at a time: never the mouse's menu with it
    if nav then nav.wantInit = false; end
    quietNav();
    local dbg = package.loaded['lib.debug'];
    if dbg and dbg.on then dbg.log('pad: Hotbar Palette: %s', tostring(what and what.name)); end
end

---The input mode now ('pad', 'mouse' or nil), as modules/pad has it.
function M.inputMode()
    local p = package.loaded['modules.pad.init'];
    if type(p) ~= 'table' or type(p.inputMode) ~= 'function' then return nil; end
    local ok, v = pcall(p.inputMode);
    return ok and v or nil;
end

---Leaves the Hotbar Palette (why: for the debug log). False: it wasn't up.
function M.endAssign(why)
    local a = M.assigning;
    if not a then return false; end
    M.assigning = nil;
    quietNav();
    -- back to the window: the pad on what it came from (not when its window closed)
    local nav = package.loaded['modules.pad.nav'];
    if type(nav) == 'table' and a.navCur ~= nil and not tostring(why):find(' closed$') then
        nav.focusTo = a.navCur;
    end
    local dbg = package.loaded['lib.debug'];
    if dbg and dbg.on then dbg.log('pad: Hotbar Palette closed: %s', tostring(why)); end
    return true;
end

---Why the palette ends by itself now, or nil.
function M.assignGone(a)
    if (a.unseen or 0) > M.ASSIGN_UNSEEN then return 'not on screen'; end
    local wm = package.loaded['modules.ui.wm'];
    if type(wm) == 'table' and type(wm.isOpen) == 'function' then
        for _, id in ipairs(a.windows or {}) do
            if not wm.isOpen(id) then return id .. ' closed'; end
        end
    end
    if a.set and xbar().set() ~= a.set then return 'the set changed'; end
    if M.inputMode() ~= a.mode then return 'the input mode changed'; end
    return nil;
end

---Which side the triggers held pick (nil: none).
function M.assignSide(b, first)
    if b.l2 and b.r2 then return first == 'r2' and 'RL' or 'LR'; end
    if b.l2 then return 'L'; end
    if b.r2 then return 'R'; end
    return nil;
end

---Puts what onto side's i-th (the set shown's slot there, or the expanded half's), with the flash.
function M.putAt(what, side, i)
    local xb = xbar();
    local copy = {};
    for k, v in pairs(what or {}) do if k ~= 'from' then copy[k] = v; end end
    local set, n;
    if side == 'L' or side == 'R' then set, n = xb.setName(), xb.BASE[side] + i;   -- (never the pet's rows)
    else set, n = xb.ref(side, i); end
    hotbar().put(set, n, copy);
    xb.pressed = { n = xb.BASE[side] + i, side = side, at = os.clock() };
    return set, n;
end

---assignInput's work (a: the palette's state).
local function placeInput(a, b, pressed)
    local xb = xbar();
    if pressed.l2 and not b.r2 then a.first = 'l2'; elseif pressed.r2 and not b.l2 then a.first = 'r2'; end
    if not b.l2 and not b.r2 then a.first = nil; end
    a.side = M.assignSide(b, a.first);
    if b.r1 then   -- the set first: R1 + a button (CHANGE SET), a tap steps
        if pressed.r1 then a.r1, a.r1Used = true, false; end
        for button in pairs(xb.PICK) do
            if pressed[button] then xb.pickSet(button); a.r1Used = true; a.set = xb.set(); end
        end
        return true;
    end
    if a.r1 then
        if not a.r1Used then xb.step(1); a.set = xb.set(); end
        a.r1 = nil;
    end
    if pressed.b and not a.side then M.endAssign('B'); return true; end
    if a.side then
        for i, button in ipairs(xb.ORDER) do
            if pressed[button] then
                M.putAt(a.what, a.side, i);
                M.endAssign('placed');   -- (back to the window)
                return true;
            end
        end
    end
    return true;
end

---The pad's buttons while placing (modules/pad tick, before anything else has them: not the windows' nav, not the
---bar's slots). True: taken. It never stays up on an error.
function M.assignInput(b, pressed)
    local a = M.assigning;
    if not a then return false; end
    quietNav();
    a.unseen = (a.unseen or 0) + 1;
    local gone = M.assignGone(a);
    if gone then M.endAssign(gone); return false; end   -- (this frame's presses go on as usual)
    local ok, r = pcall(placeInput, a, b, pressed);
    if not ok then M.endAssign('error: ' .. tostring(r)); return true; end
    return r;
end

---While placing: the framed windows step aside (wm.framedHidden).
function M.placing() return M.assigning ~= nil; end

-- XIV's assign mode's backing (ActionCrossEditor list 2: a soft blue glow, 128 x 64, fading out to all its edges):
-- stretched past the box by EDITOR_OUT (of its width, of its height) so its body is under the text.
M.EDITOR = { 'ActionCrossEditor', 2, 1 };
M.EDITOR_OUT = { 0.12, 0.2 };

---The Hotbar Palette's backing over x0, y0 .. x1, y1: XIV's glow, or (not imported) a blue panel. 'xiv' or 'drawn'.
function M.paletteBack(dl, x0, y0, x1, y1, s)
    local ox, oy = (x1 - x0) * M.EDITOR_OUT[1], (y1 - y0) * M.EDITOR_OUT[2];
    if theme.piece(dl, M.EDITOR, x0 - ox, y0 - oy, x1 + ox, y1 + oy) then return 'xiv'; end
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0.06, 0.14, 0.28 }, 0.82), 10 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 0.45, 0.66, 0.95 }, 0.7), 10 * s, 0, 1.5 * s);
    return 'drawn';
end

---The Hotbar Palette prompt, centred over the bar (its draw).
local function drawAssign(win)
    local a = M.assigning;
    if not a then return; end
    a.unseen = 0;   -- (on screen)
    local s, dl = win.s, imgui.GetForegroundDrawList();
    local io = imgui.GetIO();
    local sw = io and io.DisplaySize and io.DisplaySize.x or 1920;
    local bw, bh = 460 * s, 150 * s;
    local cx = sw / 2;
    local y0 = math.max(10 * s, win.y - (DH + M.WX_GAP + 50) * s - bh);
    local x0 = cx - bw / 2;
    M.paletteBack(dl, x0, y0, x0 + bw, y0 + bh, s);
    W.textCentre(dl, cx, y0 + 10 * s, 'Hotbar Palette', theme.C.title, 16, true, true);
    W.textCentre(dl, cx, y0 + 36 * s, 'Press a button combination to assign it an action.', theme.C.text, 13, false, true);
    local what = a.what or {};
    local name = tostring(what.name or '?');
    local isz = 36 * s;
    local tw = W.measure(name, 15, true);
    local ix = cx - (isz + 10 * s + tw) / 2;
    local iy = y0 + 62 * s;
    pcall(function () theme.slot(dl, ix, iy, ix + isz, iy + isz, nil, false); end);
    pcall(function () W.actionGlyph(dl, ix, iy, ix + isz, iy + isz, what); end);
    W.text(dl, ix + isz + 10 * s, iy + (isz - 18 * s) / 2, name, theme.C.title, 15, true, true);
    local ov = require('modules.pad.overlay');
    ov.pill(dl, cx, y0 + bh, { { 'b', 'Exit' } }, M.family(), theme, W);
end
M.drawAssign = drawAssign;

---The Controller page of XIHQ's settings.
---The slots of the cross hotbar set shown, to put what onto (an action, a macro: as dragged): a menu of the 16 of
---L2 and R2, each with what's on it now. For a pad (no dragging); the mouse can use it too.
function M.placeMenu(what, viaPad)
    if M.assigning then return; end   -- (placing already: one at a time)
    if viaPad or pad().inUse() then M.assign(what); return; end   -- the pad: the Hotbar Palette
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
    inPlaceOf = { id = 'hotbar1' },   -- at home where hotbar 1 is: the two are shown by input
    width = function () return (M.box()); end,
    height = function () return select(2, M.box()); end,
    visible = M.visible,
    draw = draw,
};

-- ---------------------------------------------------------------- the WXHB: the double taps' eights, apart

---Whether a WXHB box is up: separate, the bar up, and always (the option) or its eight held.
function M.wxVisible(side)
    if not M.wxSeparate() or not M.visible() then return false; end
    if xbar().opt('xb_wx_always', true) ~= false then return true; end
    return xbar().side == side;
end

-- (a WXHB: both diamonds, or the face buttons' alone; the names over them, kept: namePills reads them, keeps none)
local FACES_ONE = { true };
local WX_CENTRES = { [1] = { 0, false }, [2] = { 0, true } };
local WX_PILLS = { {}, {} };

local function wxDiamonds(win, ctx, side, faces, top, lit, dim)
    local s = win.s;
    for k, face in ipairs(faces) do
        local x = win.x + (k - 1) * (DIAMOND + PAIR) * s;
        if lit then M.litDiamond(win.dl, x, top, s, M.LIT_WX[side]); end   -- (under its slots)
        diamond(win, ctx, side, face, x, top, dim);
        WX_CENTRES[k][1], WX_CENTRES[k][2] = x + DIAMOND / 2 * s, face;
    end
end

local function wxBody(side, win)
    local xb = xbar();
    local s = win.s;
    local ctx = hotbar().slotFrame(s, win.dl);
    ctx.size = SIZE;
    local lit = xb.side == side;
    local dim = not lit and xb.side ~= nil;
    local top = win.y;   -- (no name over it: XIV's has none)
    local faces = xb.wxBoth() and FACES or FACES_ONE;
    withAlpha(M.opacity(lit, dim), wxDiamonds, win, ctx, side, faces, top, lit, dim);
    if lit and xb.opt('xb_names', true) ~= false then
        local centres = WX_PILLS[#faces];
        for k = 1, #faces do centres[k] = WX_CENTRES[k]; end
        M.namePills(imgui.GetForegroundDrawList(), centres, top - 14 * s, s, side);
    end
end

local function drawWx(side)
    return function (win) wxBody(side, win); end;
end

---Draws side's WXHB with its top-left at win.x, win.y (the cross hotbar's own draw, when they're part of it).
function M.drawWxAt(side, win) wxBody(side, win); end

-- WXHB apart: their own HUD elements, at home where XIV has them (M.wxAt: beyond the bar's ends, raised); part of
-- the bar (to start): docked, not in HUD Layout, never drawn on their own.
M.WX = { { id = 'crossbar_wxl', side = 'LL', label = 'WXHB (left)', x = 0.3, align = 'left' },
         { id = 'crossbar_wxr', side = 'RR', label = 'WXHB (right)', x = 0.7, align = 'right' } };
M.wxDefs = {};
for _, w in ipairs(M.WX) do
    local gw, h = 2 * DIAMOND + PAIR, DH;
    local def = {
        id = w.id, hud = true, label = w.label, w = gw, h = h, x = w.x, y = 0.5, anchorX = 0.5, anchorY = 0.5,
        inPlaceOf = { id = 'crossbar', at = function (ox, oy, _, _, ws, _, os_)
            -- (the bar here has no WXHB room: its top-left is its own; wxAt is unscaled, the bar's size os_)
            local ax, ay = M.wxAt(w.side);
            return ox + ax * os_ + (wxW() * os_ - ws) / 2, oy + ay * os_;
        end },
        width = function () return wxW(); end, height = function () return h; end,
        visible = function () return M.wxApart() and M.wxVisible(w.side); end,
        draw = drawWx(w.side),
    };
    -- (docked: read each time, so HUD Layout lists them only while apart)
    M.wxDefs[#M.wxDefs + 1] = setmetatable(def, { __index = function (_, k)
        if k == 'docked' then return not M.wxApart(); end
    end });
end

function M.register(wm)
    if not wm.defs.crossbar then wm.register(M.def); end
    wm.framedHidden = M.placing;   -- (the Hotbar Palette: the windows step aside)
    for _, d in ipairs(M.wxDefs) do if not wm.defs[d.id] then wm.register(d); end end
end

return M;
