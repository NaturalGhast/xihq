--[[
* XIHQ - what the pad shows over XIHQ's windows while it's the input in use (modules/pad/nav: here, pressed since
* the mouse or keyboard were): the hand at the element it's on (sliding from one to the next), LB / RB badges on the
* window's top edge over the ends of its tab bar, a B badge on the window's close button, and a pill on its bottom
* edge naming what the face buttons do on the element ("(A) Select  (X) Menu"). Button badges as the pad has them:
* Xbox's A B X Y in their colours, PlayStation's shapes, Switch's letters.
--]]

local M = {};

M.FACE = {   -- Xbox's colours, PlayStation's shapes' colours
    xbox = { a = { 0.42, 0.75, 0.25 }, b = { 0.88, 0.27, 0.24 }, x = { 0.25, 0.52, 0.95 }, y = { 0.96, 0.78, 0.20 } },
    ps   = { a = { 0.48, 0.62, 0.96 }, b = { 0.92, 0.33, 0.33 }, x = { 0.90, 0.52, 0.78 }, y = { 0.30, 0.80, 0.62 } },
};
M.LABELS = { a = 'Select', x = 'Menu', y = 'Use' };   -- what a face button does on an element, unless it says
M.ORDER = { 'x', 'y', 'a' };

local hand;   -- { x, y } where the hand is drawn (it slides to the element)

local function pad() return require('modules.pad.init'); end

---The pad's kind for its badges: 'xbox', 'ps' or 'switch'.
function M.family()
    local p = pad();
    if p.family then
        local ok, f = pcall(p.family);
        if ok and (f == 'ps' or f == 'switch') then return f; end
    end
    return 'xbox';
end

---A face button's badge, a dark disc r across centred at cx, cy: its letter or shape in its colour.
function M.face(dl, cx, cy, r, btn, fam, theme, W)
    fam = fam or 'xbox';
    local col = (M.FACE[fam] or M.FACE.xbox)[btn] or { 0.85, 0.85, 0.85 };
    if fam == 'switch' then col = { 0.92, 0.92, 0.92 }; end
    dl:AddCircleFilled({ cx, cy }, r, theme.u32({ 0.05, 0.05, 0.06 }, 0.95), 24);
    dl:AddCircle({ cx, cy }, r, theme.u32(col, 0.9), 24, math.max(1, r * 0.12));
    local c = theme.u32(col, 1);
    local k = r * 0.45;
    if fam == 'ps' then
        local t = math.max(1.2, r * 0.16);
        if btn == 'a' then
            dl:AddLine({ cx - k, cy - k }, { cx + k, cy + k }, c, t); dl:AddLine({ cx - k, cy + k }, { cx + k, cy - k }, c, t);
        elseif btn == 'b' then dl:AddCircle({ cx, cy }, k * 1.05, c, 20, t);
        elseif btn == 'x' then dl:AddRect({ cx - k * 0.9, cy - k * 0.9 }, { cx + k * 0.9, cy + k * 0.9 }, c, 0, 0, t);
        else dl:AddTriangle({ cx, cy - k * 1.1 }, { cx + k * 1.05, cy + k * 0.75 }, { cx - k * 1.05, cy + k * 0.75 }, c, t); end
        return;
    end
    local names = require('modules.pad.binds').NAMES;
    local letter = ((names[fam] or names.xbox)[btn]) or btn:upper();
    local size = math.max(9, math.floor(r * 1.25 / (theme.s or 1)));
    local _, th = W.measure(letter, size, true);
    W.textCentre(dl, cx, cy - th / 2, letter, col, size, true);
end

---A shoulder button's badge (LB / RB, L1 / R1), a dark pill h high centred on cy, its left edge at x (right edge
---at x when right is set). Returns its width.
function M.shoulder(dl, x, cy, h, which, fam, theme, W, right, alpha)
    local names = require('modules.pad.binds').NAMES;
    local nm = names[fam] or names.xbox;
    local a, b = which:match('^(%w+)%+(%w+)$');   -- (a chord: LT+LB)
    local name = a and ((nm[a] or a:upper()) .. '+' .. (nm[b] or b:upper())) or nm[which] or which:upper();
    local s = theme.s or 1;
    local tw, th = W.measure(name, 12, true);
    local w = tw + 14 * s;
    if right then x = x - w; end
    if not dl then return w; end   -- (measuring)
    local a = alpha or 1;
    dl:AddRectFilled({ x, cy - h / 2 }, { x + w, cy + h / 2 }, theme.u32({ 0.05, 0.05, 0.06 }, 0.95 * a), h / 2);
    dl:AddRect({ x, cy - h / 2 }, { x + w, cy + h / 2 }, theme.u32(theme.C.line, a), h / 2, 0, math.max(1, s));
    W.textCentre(dl, x + w / 2, cy - th / 2, name, a < 1 and theme.C.dim or theme.C.title, 12, true);
    return w;
end

M.HAND = { 'Cursor', 1, 1 };   -- XIV's hand (the importer's: 64 x 64, pointing right)
M.TIP = { 51, 29.25 };          -- its fingertip in its picture (of 64; measured on XIV's)
M.FRAME = { 'CursorRect', 1, 1 };   -- XIV's focus frame: four gold corners pointing in (32 x 32, a nine; no animation)
M.FRAME_E, M.FRAME_OUT = 12, 4;     -- (100%) its corners kept whole; how far out from the element
M.FRAME_MIN, M.FRAME_SQUARE = 30, 1.3;   -- framed: icon-like (slots, icons, tiles): this big (100%), this near square

---Whether an element w x h (s the UI scale) gets the frame: XIV frames slots, icons and tiles, not rows, tabs,
---text buttons or small round buttons (those have the hand and their own highlight).
function M.framed(w, h, s)
    w, h, s = tonumber(w) or 0, tonumber(h) or 0, tonumber(s) or 1;
    if w < M.FRAME_MIN * s or h < M.FRAME_MIN * s then return false; end
    return math.max(w, h) / math.min(w, h) <= M.FRAME_SQUARE;
end

---XIV's hand's poke (its timeline, 30 frames a second, 20 a loop): x in its 64 px at time now: -4 at frame 1,
---out to 0 at 2, back to -4 by 12, held to 20.
function M.poke(now)
    local f = ((tonumber(now) or 0) * 30) % 20 + 1;
    if f < 2 then return -4 + 4 * (f - 1); end
    if f < 12 then return -4 * (f - 2) / 10; end
    return -4;
end

---XIV's hand turned 45 degrees (its timeline's second loop), pointing down and right, its fingertip at x, y, poking
---along the diagonal; size: its picture's side. 'xiv' when drawn, nil when not imported (draw something else).
function M.handTurned(dl, x, y, size, theme, now)
    local tex, u0, v0, u1, v1 = nil, nil, nil, nil, nil;
    if theme.raw then tex, u0, v0, u1, v1 = theme.raw(M.HAND); end
    if not tex then return nil; end
    local k = size / 64;
    local o = M.poke(now) * k;
    local c = math.cos(math.pi / 4);
    local tx, ty = M.TIP[1], M.TIP[2];
    local function at(px, py)   -- a point of the picture (its own pixels), turned round the fingertip
        px, py = px - tx, py - ty;
        return { x + o + (px - py) * c * k, y + o + (px + py) * c * k };
    end
    dl:AddImageQuad(tex.ptr, at(0, 0), at(64, 0), at(64, 64), at(0, 64), { u0, v0 }, { u1, v0 }, { u1, v1 },
        { u0, v1 }, theme.white and theme.white() or 0xFFFFFFFF);
    return 'xiv';
end

---The hand, pointing right, its fingertip at tx, ty, h high: XIV's own, poking, where imported (now: the time,
---for the poke), else drawn, white with a dark edge.
function M.hand(dl, tx, ty, h, theme, now)
    if theme.raw and theme.raw(M.HAND) then
        local size = h * 1.6;   -- (its picture has room round the hand)
        local k = size / 64;
        local x0, y0 = tx - M.TIP[1] * k + M.poke(now) * k, ty - M.TIP[2] * k;
        if theme.piece(dl, M.HAND, x0, y0, x0 + size, y0 + size) then return 'xiv'; end
    end
    local u = h / 26;
    local parts = {   -- x0, y0, x1, y1, rounding (u), from the fingertip
        { -15, -3.2, 0, 3.2, 3.2 },     -- the finger pointing
        { -27, -6, -11, 11, 4.5 },      -- the palm
        { -16, 2.5, -8, 6.5, 2 },       -- curled fingers
        { -16, 6.5, -9, 10.5, 2 },
        { -21, -10, -13, -3.5, 3 },     -- the thumb
    };
    local edge, fill = theme.u32({ 0.08, 0.06, 0.04 }, 0.95), theme.u32({ 1, 1, 1 }, 1);
    for _, p in ipairs(parts) do
        dl:AddRectFilled({ tx + (p[1] - 1.6) * u, ty + (p[2] - 1.6) * u }, { tx + (p[3] + 1.6) * u, ty + (p[4] + 1.6) * u },
            edge, (p[5] + 1.6) * u);
    end
    for _, p in ipairs(parts) do
        dl:AddRectFilled({ tx + p[1] * u, ty + p[2] * u }, { tx + p[3] * u, ty + p[4] * u }, fill, p[5] * u);
    end
end

---The focus frame round an element's box (x0, y0, x1, y1), s the UI scale: XIV's gold corners where imported,
---else drawn ones. 'xiv' / 'drawn'.
function M.frame(dl, x0, y0, x1, y1, s, theme)
    local out, e = M.FRAME_OUT * s, M.FRAME_E * s;
    x0, y0, x1, y1 = x0 - out, y0 - out, x1 + out, y1 + out;
    -- never smaller than its corners
    local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2;
    if x1 - x0 < 2 * e then x0, x1 = cx - e, cx + e; end
    if y1 - y0 < 2 * e then y0, y1 = cy - e, cy + e; end
    if theme.nineOf and theme.nineOf(dl, M.FRAME, nil, x0, y0, x1, y1, { M.FRAME_E, M.FRAME_E, M.FRAME_E, M.FRAME_E }, s) then
        return 'xiv';
    end
    local gold, dark = theme.u32(theme.C.gold, 1), theme.u32({ 0.05, 0.04, 0.03 }, 0.8);
    local L, t = 8 * s, 2 * s;
    for _, c in ipairs({ { x0, y0, 1, 1 }, { x1, y0, -1, 1 }, { x1, y1, -1, -1 }, { x0, y1, 1, -1 } }) do
        local x, y, dx, dy = c[1], c[2], c[3], c[4];
        for pass = 1, 2 do
            local col, w = pass == 1 and dark or gold, pass == 1 and t + 2 * s or t;
            dl:AddLine({ x, y }, { x + dx * L, y }, col, w);
            dl:AddLine({ x, y }, { x, y + dy * L }, col, w);
        end
    end
    return 'drawn';
end

---What the face buttons do on the element the pad is on this frame: { { btn, label } } in the pill's order.
function M.offers(nav)
    local out = {};
    local o = nav.offers or {};
    local f = nav.offerFrame and nav.offerFrame() or nav.frameNo;
    for _, b in ipairs(M.ORDER) do
        local it = o[b];
        if it and it.frame == f then out[#out + 1] = { b, it.label or M.LABELS[b] }; end
    end
    return out;
end

---The pill: badges and their names, centred on cx at cy (the window's bottom edge). Returns its width.
-- XIV's button guide's backing (OperationGuide, 60 x 28 at 100%): a whole dark rounded pill, its soft edge round
-- it. Drawn as its left end, its flat middle stretched, its right end. GUIDE_IN (left and right, top and bottom,
-- at 100%): the soft edge, outside the box; GUIDE_CAP: each end's width (its curve and soft edge).
M.GUIDE = { 'OperationGuide', 1, 1 };
M.GUIDE_IN = { 4, 5 };
M.GUIDE_CAP = 12;

---XIV's backing for a button guide over x0, y0 .. x1, y1 (its dark body there, the soft edge round it). 'xiv'
---when drawn, nil when not imported (draw something else).
function M.guide(dl, x0, y0, x1, y1, theme)
    if not theme.raw then return nil; end
    local tex, u0, v0, u1, v1, pw, ph = theme.raw(M.GUIDE);
    if not tex then return nil; end
    pw, ph = tonumber(pw) or 60, tonumber(ph) or 28;
    local du = (u1 - u0) / pw;
    local k = (y1 - y0) / (ph - 2 * M.GUIDE_IN[2]);   -- its body (inside the soft edge) as tall as the box
    local X0, Y0 = x0 - M.GUIDE_IN[1] * k, y0 - M.GUIDE_IN[2] * k;
    local X1, Y1 = x1 + M.GUIDE_IN[1] * k, y1 + M.GUIDE_IN[2] * k;
    local cw = math.min(M.GUIDE_CAP * k, (X1 - X0) / 2);
    local uL, uR = u0 + (cw / k) * du, u1 - (cw / k) * du;   -- where its ends stop
    local col = theme.white and theme.white() or 0xFFFFFFFF;
    dl:AddImage(tex.ptr, { X0, Y0 }, { X0 + cw, Y1 }, { u0, v0 }, { uL, v1 }, col);
    if X1 - cw > X0 + cw then dl:AddImage(tex.ptr, { X0 + cw, Y0 }, { X1 - cw, Y1 }, { uL, v0 }, { uR, v1 }, col); end
    dl:AddImage(tex.ptr, { X1 - cw, Y0 }, { X1, Y1 }, { uR, v0 }, { u1, v1 }, col);
    return 'xiv';
end

---The pill's size: w, h.
function M.pillSize(list, theme, W)
    local s = theme.s or 1;
    local r, gap, padX = 10 * s, 14 * s, 10 * s;
    local w = padX * 2 - gap;
    for _, it in ipairs(list) do w = w + r * 2 + 6 * s + W.measure(it[2], 13) + gap; end
    return w, r * 2 + 8 * s;
end

function M.pill(dl, cx, cy, list, fam, theme, W)
    if #list == 0 then return 0; end
    local s = theme.s or 1;
    local r, gap, padX = 10 * s, 14 * s, 10 * s;
    local w, h = M.pillSize(list, theme, W);
    local x0 = cx - w / 2;
    if not M.guide(dl, x0, cy - h / 2, x0 + w, cy + h / 2, theme) then   -- (not imported: drawn)
        dl:AddRectFilled({ x0, cy - h / 2 }, { x0 + w, cy + h / 2 }, theme.u32({ 0.05, 0.05, 0.06 }, 0.92), h / 2);
        dl:AddRect({ x0, cy - h / 2 }, { x0 + w, cy + h / 2 }, theme.u32(theme.C.line, 0.9), h / 2, 0, math.max(1, s));
    end
    local x = x0 + padX;
    for _, it in ipairs(list) do
        M.face(dl, x + r, cy, r, it[1], fam, theme, W);
        x = x + r * 2 + 6 * s;
        local _, th = W.measure(it[2], 13);
        W.text(dl, x, cy - th / 2, it[2], theme.C.text, 13);
        x = x + W.measure(it[2], 13) + gap;
    end
    return w;
end

---Where the hand goes this frame, sliding from where it was (dt seconds).
function M.slide(from, to, dt)
    if not from then return { to[1], to[2] }; end
    local k = math.min(1, dt * 18);
    local d = math.abs(to[1] - from[1]) + math.abs(to[2] - from[2]);
    if d > 600 then return { to[1], to[2] }; end   -- (far: another window; no slide across the screen)
    return { from[1] + (to[1] - from[1]) * k, from[2] + (to[2] - from[2]) * k };
end

---The popups open over the windows this frame (a menu, a dropdown's list): { { x0, y0, x1, y1 } }. The overlay
---is drawn over everything, so what it draws keeps off them (but for the pad's place in one).
function M.popups()
    local W = package.loaded['modules.ui.widgets'];
    local out = {};
    if type(W) ~= 'table' then return out; end
    for _, k in ipairs({ 'menu', 'drop' }) do
        local p = rawget(W, k);
        local r = type(p) == 'table' and p.drawnAt;
        if type(r) == 'table' and tonumber(r[3]) then out[#out + 1] = { r[1], r[2], r[1] + r[3], r[2] + r[4] }; end
    end
    return out;
end

---The popup a box (x0, y0, x1, y1) overlaps, or nil.
function M.covers(pops, x0, y0, x1, y1)
    for _, b in ipairs(pops) do
        if x0 < b[3] and x1 > b[1] and y0 < b[4] and y1 > b[2] then return b; end
    end
    return nil;
end

local lastT;
---Every frame after the windows (xihq: d3d_present, through modules/pad/wire).
---HUD focus (Select in the world): the hand at the element (its tooltip beside it: widgets; no button hints, as XIV's).
local function drawHud(dl, now, hf, nav)
    local theme, W = require('modules.ui.theme'), require('modules.ui.widgets');
    local s = theme.s or 1;
    local r = hf.rect();
    if not r then hand = nil; lastT = now; return; end
    local h = math.max(18 * s, math.min(30 * s, r.h * 0.9));
    local dt = lastT and math.max(0, now - lastT) or 1;
    hand = M.slide(hand, { r.x + 4 * s, r.y + r.h / 2 }, dt);
    if M.framed(r.w, r.h, s) then M.frame(dl, r.x, r.y, r.x + r.w, r.y + r.h, s, theme); end
    M.hand(dl, hand[1], hand[2], h, theme, now);
    lastT = now;
end

function M.draw(dl, now)
    local nav = package.loaded['modules.pad.nav'];
    local hf = package.loaded['modules.pad.hudfocus'];
    if hf and hf.on then return drawHud(dl, now, hf, nav); end
    if not (nav and nav.here and nav.padActive and nav.padActive()) then hand, lastT = nil, nil; return; end
    local theme, W = require('modules.ui.theme'), require('modules.ui.widgets');
    local wm = require('modules.ui.wm');
    local s = theme.s or 1;
    local fam = M.family();
    local frame = nav.frameNo;
    local wins = nav.windows();
    local top = wins[#wins];
    if top == 'padmenu' then hand, lastT = nil, nil; return; end   -- (its own look)
    local rect = top and wm.framedAt and wm.framedAt[top];
    local f = nav.focusRect;
    local pops = M.popups();
    local fNow = f and f.frame == frame and f.drawn == wm.frames;
    -- the pad in a popup (its row): its hints under it, not on the window's edge
    local inPop = fNow and M.covers(pops, f.x + f.w / 2, f.y + f.h / 2, f.x + f.w / 2 + 1, f.y + f.h / 2 + 1);
    if inPop then
        local list = M.offers(nav);
        local _, ph = M.pillSize(list, theme, W);
        M.pill(dl, (inPop[1] + inPop[3]) / 2, inPop[4] + ph / 2 + 4 * s, list, fam, theme, W);
    elseif rect then
        -- B on the close button
        local c = wm.closeAt and wm.closeAt[top];
        local r = 9 * s;
        local bx, by = c and c[1] + 2 * s, c and c[2] + c[3] - 2 * s;
        if c and not M.covers(pops, bx - r, by - r, bx + r, by + r) then M.face(dl, bx, by, r, 'b', fam, theme, W); end
        -- the pill on the bottom edge
        local list = M.offers(nav);
        local pw, ph = M.pillSize(list, theme, W);
        local cx, cy = (rect[1] + rect[3]) / 2, rect[4];
        if not M.covers(pops, cx - pw / 2, cy - ph / 2, cx + pw / 2, cy + ph / 2) then M.pill(dl, cx, cy, list, fam, theme, W); end
    end
    -- the hand at the element (not one under a popup)
    local padm = package.loaded['modules.pad.init'];
    local inWins = not padm or padm.context == 'windows';
    local hidden = fNow and not inPop and M.covers(pops, f.x - 30 * s, f.y, f.x + f.w, f.y + f.h);
    if fNow and inWins and not hidden then   -- (drawn this frame, the pad in the windows)
        local h = math.max(18 * s, math.min(30 * s, f.h * 0.9));
        local to = { f.x + 4 * s, f.y + f.h / 2 };
        local dt = lastT and math.max(0, now - lastT) or 1;
        hand = M.slide(hand, to, dt);
        if M.framed(f.w, f.h, s) then M.frame(dl, f.x, f.y, f.x + f.w, f.y + f.h, s, theme); end
        M.hand(dl, hand[1], hand[2], h, theme, now);
    else
        hand = nil;
    end
    lastT = now;
end

return M;
