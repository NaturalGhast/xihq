--[[
* XIHQ - target markers: an arrow over the target's head and a ring on the ground round its feet, in the
* target's colour (blue for anyone friendly, red for an enemy, gold for a sub target being picked). Locked on,
* brackets turn round the arrow. An optional ring under yourself.
*
* Drawn behind XIHQ's windows and balloons, over the game. XIHQ draws over the finished frame (no depth), so
* the ring is left out where the target's own legs and body cover it on screen, and shows through walls. The
* arrow sits clear above the head and the game's name. Shapes are drawn, not textures: no ImGui pushes, about
* a thousand vertices.
*
* Settings (settings.ui): target_arrow, target_ring (on), target_self_ring (off), target_mark_size (1),
* target_mark_alpha (0.9).
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');

local M = { S = nil };

M.COL = {
    friend = { 0.62, 0.86, 1.00 },   -- players, NPCs, yourself
    enemy  = { 1.00, 0.40, 0.26 },
    sub    = { 1.00, 0.82, 0.36 },   -- a sub target being picked (<st>)
};

local SPAWN_MOB = 0x10;

-- ---------------------------------------------------------------- the game, as seams (tests replace them)

local function mm() return AshitaCore:GetMemoryManager(); end

M.sys = {
    now = function () return os.clock(); end,
    targeting = function () return require('modules.targeting.init'); end,
    ---The main target, and the sub target while one is picked (0: none). While picking, the game keeps the
    ---one being picked first and the main target second.
    targets = function ()
        local t = mm():GetTarget();
        if not t then return 0, 0; end
        if (tonumber(t:GetIsSubTargetActive()) or 0) ~= 0 then
            return t:GetTargetIndex(1) or 0, t:GetTargetIndex(0) or 0;
        end
        return t:GetTargetIndex(0) or 0, 0;
    end,
    me = function () return require('modules.targeting.init').myIndex(); end,
    ---{ x, y, z, spawn, size, hitbox } of someone drawn in the world (nil: not there).
    entity = function (i)
        local ent = mm():GetEntity();
        if not ent or i == 0 then return nil; end
        local flags = ent:GetRenderFlags0(i) or 0;
        if bit.band(flags, 0x200) == 0 or bit.band(flags, 0x4000) ~= 0 then return nil; end
        local okH, hb = pcall(function () return ent:GetModelHitboxSize(i); end);
        local okR, race = pcall(function () return ent:GetRace(i); end);
        return { x = ent:GetLocalPositionX(i), y = ent:GetLocalPositionY(i), z = ent:GetLocalPositionZ(i),
            spawn = ent:GetSpawnFlags(i) or 0, size = tonumber(ent:GetModelSize(i)) or 0,
            hitbox = okH and tonumber(hb) or 0, race = okR and tonumber(race) or 0 };
    end,
    ---True while locked on to idx (XIHQ's lock, or the game's own).
    locked = function (idx)
        local lock = require('modules.camera.lock');
        if lock.on and lock.target == idx then return true; end
        local ok, l = pcall(lock.sys.locked);
        return ok and l == true;
    end,
    ---Whether XIHQ's UI is drawn now (classic mode, logged out, the HUD hidden, a zone change, ...).
    shown = function () return require('modules.ui.init').shown(); end,
    event = function () return require('lib.gamestate').event(); end,
    strength = function () return require('modules.ui.zoning').strength(); end,
    drawList = function () return (imgui.GetBackgroundDrawList and imgui.GetBackgroundDrawList()) or imgui.GetForegroundDrawList(); end,
    screen = function () local io = imgui.GetIO(); return io.DisplaySize.x, io.DisplaySize.y; end,
};

-- ---------------------------------------------------------------- settings

local function opt(k, def)
    local S = M.S;
    local v = S and rawget(S, k);
    if v == nil then return def; end
    return v;
end
function M.arrowOn() return opt('target_arrow', true) ~= false; end
function M.ringOn() return opt('target_ring', true) ~= false; end
function M.selfOn() return opt('target_self_ring', false) == true; end
function M.size() return math.max(0.5, math.min(2, tonumber(opt('target_mark_size', 1)) or 1)); end
function M.alpha() return math.max(0.1, math.min(1, tonumber(opt('target_mark_alpha', 0.9)) or 0.9)); end

-- ---------------------------------------------------------------- what is drawn

---The colour a target is marked in: 'sub', 'enemy' or 'friend'.
function M.kind(spawn, sub)
    if sub then return 'sub'; end
    if bit.band(spawn or 0, SPAWN_MOB) ~= 0 then return 'enemy'; end
    return 'friend';
end

-- The top of the head by race (the game's units, from the feet): measured in game, a Hume's head at 2.9 and
-- the game's name over it at about 3.25; the others in proportion to theirs.
M.RACE_H = { [1] = 3.0, [2] = 2.9, [3] = 3.3, [4] = 3.15, [5] = 1.75, [6] = 1.75, [7] = 2.8, [8] = 3.35 };
M.MOB_K = 1.35;   -- enemies: their model size's height (as targeting's click boxes) times this, as people are

---The top of someone's head (the game's units from the feet).
function M.height(e)
    if bit.band(e.spawn or 0, SPAWN_MOB) ~= 0 then
        if (e.size or 0) > 0 then return math.max(1.4, math.min(8, e.size * 2.2)) * M.MOB_K; end
        return 2.4 * M.MOB_K;
    end
    return M.RACE_H[e.race or 0] or 2.9;
end

M.CLEAR = 0.45;   -- the arrow's point this far over the head: clear of the game's name

---Half the width of someone's legs (the game's units): where the ring passes behind them.
function M.legs(e, r)
    if bit.band(e.spawn or 0, SPAWN_MOB) ~= 0 then return math.max(0.3, (r or 1) * 0.55); end
    return 0.32 * M.height(e) / 2.9;
end

---How much of a ring point at (x, y) shows, 0-1: none where the body's screen box covers it (cover: { x,
---half, top, bottom, feather }), fading out over feather pixels at its sides and foot.
function M.shows(x, y, cover)
    if not cover then return 1; end
    if y < cover.top then return 1; end
    local f = cover.feather;
    local side = (math.abs(x - cover.x) - cover.half) / f;
    local below = (y - cover.bottom) / f;
    return math.max(0, math.min(1, math.max(side, below)));
end

---The ring's radius (yalms): the hitbox, else the model's size, else a person's.
function M.radius(e)
    local r;
    if (e.hitbox or 0) > 0.1 and e.hitbox < 15 then r = e.hitbox;
    elseif bit.band(e.spawn or 0, SPAWN_MOB) ~= 0 and (e.size or 0) > 0 then r = e.size * 0.9;
    else r = 0.55; end
    return math.max(0.5, math.min(9, r)) + 0.15;
end

---Whether markers are drawn now: XIHQ's UI shown, no event or cutscene, not faded out.
function M.visible()
    if not M.arrowOn() and not M.ringOn() and not M.selfOn() then return false; end
    local okS, shown = pcall(M.sys.shown);
    if not okS or not shown then return false; end
    local okE, ev = pcall(M.sys.event);
    if okE and ev then return false; end
    return true;
end

local function col(c, a) return theme.u32(c, math.max(0, math.min(1, a))); end
local function mix(c, w, f) return { c[1] + (w[1] - c[1]) * f, c[2] + (w[2] - c[2]) * f, c[3] + (w[3] - c[3]) * f }; end
local WHITE = { 1, 1, 1 };

-- ---------------------------------------------------------------- the ring

M.RING_N = 96;                       -- points round the circle (fine enough to pass behind legs)
M.ARCS, M.GAP = 3, 0.16;             -- arcs, and the share of each third left as a gap
M.SPIN = 0.35;                       -- radians a second

---Screen points round a circle on the ground: { { ix, iy, ox, oy } per step } for the inner (r) and outer
---(r2) edge, nil where one falls behind the camera. project: targeting.project.
function M.circle(cam, project, x, y, z, r, r2, n, turn)
    local pts = {};
    for k = 0, n do
        local a = turn + k / n * 2 * math.pi;
        local c, s = math.cos(a), math.sin(a);
        local ix, iy = project(cam, x + c * r, z, y + s * r);
        local ox, oy = project(cam, x + c * r2, z, y + s * r2);
        pts[k] = (ix and ox) and { ix, iy, ox, oy } or false;
    end
    return pts;
end

---Whether step k of n is in one of the arcs (not a gap).
function M.inArc(k, n)
    local per = n / M.ARCS;
    local f = (k % per) / per;
    return f < 1 - M.GAP;
end

---The ring round (x, y, z): arcs of a band with a soft glow round them and a bright inner edge, left out
---where cover (M.shows) hides it.
function M.ring(dl, cam, project, x, y, z, r, tint, a, t, pulse, cover)
    local n = M.RING_N;
    local turn = t * M.SPIN;
    local band = math.max(0.12, r * 0.13);
    local p = M.circle(cam, project, x, y, z, r, r + band, n, turn);
    local glow = M.circle(cam, project, x, y, z, r - band * 0.6, r + band * 2.2, n, turn);
    local lit = mix(tint, WHITE, 0.55);
    local pa = a * (pulse and (0.82 + 0.18 * math.sin(t * 3.2)) or 1);
    for k = 0, n - 1 do
        local g0, g1 = glow[k], glow[k + 1];
        local v = g0 and g1 and M.shows((g0[1] + g1[1]) / 2, (g0[2] + g1[2]) / 2, cover) or 0;
        if v > 0.02 then
            dl:AddQuadFilled({ g0[1], g0[2] }, { g0[3], g0[4] }, { g1[3], g1[4] }, { g1[1], g1[2] }, col(tint, 0.13 * pa * v));
        end
    end
    for k = 0, n - 1 do
        local q0, q1 = p[k], p[k + 1];
        local v = q0 and q1 and M.inArc(k, n) and M.shows((q0[1] + q1[1]) / 2, (q0[2] + q1[2]) / 2, cover) or 0;
        if v > 0.02 then
            dl:AddQuadFilled({ q0[1], q0[2] }, { q0[3], q0[4] }, { q1[3], q1[4] }, { q1[1], q1[2] }, col(tint, 0.55 * pa * v));
            dl:AddLine({ q0[1], q0[2] }, { q1[1], q1[2] }, col(lit, 0.95 * pa * v), 2 * theme.s);
        end
    end
end

-- ---------------------------------------------------------------- the arrow

-- The crest, in units of half its width, y down, its point at (0, 0): a crescent, horns up, over a spike.
M.CREST = { cx = 0, cy = -2.6, rx = 1.0, ry = 0.85, horn = math.rad(115), thick = 0.5, steps = 16 };
M.SPIKE = { { -0.27, -2.0 }, { 0.27, -2.0 }, { 0.13, -0.85 }, { 0, 0 }, { -0.13, -0.85 } };
M.MID_Y = -1.6;   -- the crest's middle, which the glow is grown round

---The crest as convex pieces in screen space: { quads = { {p1, p2, p3, p4}, ... }, tris = { {p1, p2, p3} } }.
---(px, py): its point; w: half its width in pixels; grow: scale about its middle.
function M.crest(px, py, w, grow)
    grow = grow or 1;
    local my = M.MID_Y;
    local function at(u, v) return { px + u * w * grow, py + (my + (v - my) * grow) * w }; end
    local C, out = M.CREST, { quads = {}, tris = {} };
    local prevO, prevI;
    for k = 0, C.steps do
        local phi = -C.horn + 2 * C.horn * k / C.steps;
        local f = math.abs(phi) / C.horn;
        local th = C.thick * (1 - f ^ 2.2) + 0.04;
        local sx, sy = math.sin(phi), math.cos(phi);
        local o = at(C.cx + sx * C.rx, C.cy + sy * C.ry);
        local i = at(C.cx + sx * (C.rx - th), C.cy + sy * (C.ry - th));
        if prevO then out.quads[#out.quads + 1] = { prevI, prevO, o, i }; end
        prevO, prevI = o, i;
    end
    local S = M.SPIKE;
    local p = {};
    for k, v in ipairs(S) do p[k] = at(v[1], v[2]); end
    out.quads[#out.quads + 1] = { p[1], p[2], p[3], p[5] };
    out.tris[#out.tris + 1] = { p[5], p[3], p[4] };
    return out;
end

local function fill(dl, shape, c)
    for _, q in ipairs(shape.quads) do dl:AddQuadFilled(q[1], q[2], q[3], q[4], c); end
    for _, tr in ipairs(shape.tris) do dl:AddTriangleFilled(tr[1], tr[2], tr[3], c); end
end

---The arrow, its point at (px, py), w: half its width.
function M.arrow(dl, px, py, w, tint, a)
    fill(dl, M.crest(px, py, w, 1.32), col(tint, 0.12 * a));
    fill(dl, M.crest(px, py, w, 1.14), col(tint, 0.22 * a));
    fill(dl, M.crest(px, py, w, 1), col(mix(tint, WHITE, 0.35), 0.92 * a));
    -- a white core down the spike
    local c = { px, py + M.MID_Y * w };
    dl:AddTriangleFilled({ px - 0.08 * w, py - 1.95 * w }, { px + 0.08 * w, py - 1.95 * w }, { px, py - 0.3 * w },
        col(WHITE, 0.75 * a));
    return c;
end

---Locked on: four brackets turning round the arrow, pointing in.
function M.brackets(dl, cx, cy, r, tint, a, t)
    local turn = t * 1.1;
    for k = 0, 3 do
        local ang = turn + k * math.pi / 2;
        local c, s = math.cos(ang), math.sin(ang);
        local tx, ty = cx + c * r, cy + s * r;   -- the point, nearest the arrow
        local bx, by = cx + c * (r + 0.42 * r), cy + s * (r + 0.42 * r);
        local nx, ny = -s * 0.26 * r, c * 0.26 * r;
        dl:AddTriangleFilled({ bx + nx, by + ny }, { tx, ty }, { bx - nx, by - ny }, col(mix(tint, WHITE, 0.3), 0.9 * a));
    end
end

-- ---------------------------------------------------------------- each frame

---One target's markers. e: from sys.entity. sub: a sub target being picked. Returns true when drawn.
function M.mark(dl, cam, project, e, opts, t, sw, sh)
    local tint = M.COL[opts.kind] or M.COL.friend;
    local a = opts.alpha;
    local h = M.height(e);
    local fx, fy = project(cam, e.x, e.z, e.y);
    local hx, hy = project(cam, e.x, e.z - h, e.y);
    if not fx or not hx then return false; end
    local margin = 200;
    if (fx < -margin and hx < -margin) or (fx > sw + margin and hx > sw + margin)
        or (fy < -margin and hy < -margin) or (fy > sh + margin and hy > sh + margin) then return false; end
    local s = theme.s;
    local k = math.max(1, (fy - hy) / h);   -- pixels a unit, there
    if opts.ring then
        local r = M.radius(e) * (opts.ringScale or 1);
        local half = M.legs(e, r) * k;
        -- the body's box on screen: the ring goes behind it (its feet reach a little in front of the point)
        local cover = { x = fx, half = half, top = hy, bottom = fy + 0.2 * k, feather = math.max(3 * s, half * 0.3) };
        M.ring(dl, cam, project, e.x, e.y, e.z, r, tint, a, t, true, cover);
    end
    if opts.arrow then
        local size = M.size();
        local w = math.max(12 * s, math.min(30 * s, 0.32 * k)) * size;
        local bob = math.sin(t * 2.4) * 3 * s;
        -- the point: M.CLEAR over the head, and never nearer the head than the game's name is tall
        local tx, ty = project(cam, e.x, e.z - h - M.CLEAR, e.y);
        if not tx then tx, ty = hx, hy; end
        ty = math.min(ty, hy - 26 * s);
        local px, py = tx, ty + bob;
        if py > -margin and py < sh + margin and px > -margin and px < sw + margin then
            local c = M.arrow(dl, px, py, w, tint, a);
            if opts.locked then M.brackets(dl, c[1], c[2], 2.1 * w, M.COL.enemy, a, t); end
        end
    end
    return true;
end

M.drawn = 0;   -- markers drawn last frame (for tests and /xihq debug)

function M.draw()
    M.drawn = 0;
    if not M.visible() then return; end
    local okF, fade = pcall(M.sys.strength);
    fade = okF and tonumber(fade) or 1;
    if fade <= 0.01 then return; end
    local tg = M.sys.targeting();
    local cam = tg.camera();
    if not cam then return; end
    local dl = M.sys.drawList();
    if not dl then return; end
    local sw, sh = M.sys.screen();
    local t = M.sys.now();
    local a = M.alpha() * fade;
    local main, sub = M.sys.targets();
    local me = M.sys.me();
    if M.selfOn() and me ~= 0 then
        local e = M.sys.entity(me);
        if e and M.mark(dl, cam, tg.project, e, { kind = 'friend', alpha = a * 0.6, ring = true }, t, sw, sh) then
            M.drawn = M.drawn + 1;
        end
    end
    local function one(idx, isSub)
        if idx == 0 then return; end
        local e = M.sys.entity(idx);
        if not e then return; end
        local okL, locked = pcall(M.sys.locked, idx);
        local opts = { kind = M.kind(e.spawn, isSub), alpha = isSub and a * 0.85 or a, arrow = M.arrowOn(),
            ring = M.ringOn() and not (idx == me and M.selfOn()), locked = not isSub and okL and locked == true };
        if M.mark(dl, cam, tg.project, e, opts, t, sw, sh) then M.drawn = M.drawn + 1; end
    end
    one(main, false);
    if sub ~= 0 and sub ~= main then one(sub, true); end
end

-- ---------------------------------------------------------------- /xihq targetmark

---/xihq targetmark [on|off | arrow on|off | ring on|off | self on|off | size 0.5-2 | opacity 0.1-1].
---u: settings.ui. Returns the line to say, and whether anything changed.
function M.command(u, what, v)
    what, v = (what or ''):lower(), (v or ''):lower();
    local function onOff(x) if x == 'on' then return true; elseif x == 'off' then return false; end return nil; end
    local changed = true;
    if onOff(what) ~= nil then
        u.target_arrow, u.target_ring = onOff(what), onOff(what);
    elseif what == 'arrow' and onOff(v) ~= nil then u.target_arrow = onOff(v);
    elseif what == 'ring' and onOff(v) ~= nil then u.target_ring = onOff(v);
    elseif what == 'self' and onOff(v) ~= nil then u.target_self_ring = onOff(v);
    elseif what == 'size' and tonumber(v) and tonumber(v) >= 0.5 and tonumber(v) <= 2 then u.target_mark_size = tonumber(v);
    elseif what == 'opacity' and tonumber(v) and tonumber(v) >= 0.1 and tonumber(v) <= 1 then u.target_mark_alpha = tonumber(v);
    elseif what == '' then changed = false;
    else
        return 'Usage: /xihq targetmark [on|off | arrow on|off | ring on|off | self on|off | size 0.5-2 | opacity 0.1-1]', false;
    end
    local S = M.S;
    M.S = u;
    local line = ('Target markers: arrow %s, ring %s, own ring %s, size %d%%, opacity %d%%.'):format(
        M.arrowOn() and 'on' or 'off', M.ringOn() and 'on' or 'off', M.selfOn() and 'on' or 'off',
        math.floor(M.size() * 100 + 0.5), math.floor(M.alpha() * 100 + 0.5));
    M.S = S or u;
    return line, changed;
end

return M;
