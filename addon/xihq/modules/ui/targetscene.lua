--[[
* XIHQ - the target ring and the lock ring drawn inside the game's own scene (lib/scene), so walls and terrain
* hide them as they hide the game's own. The same shapes as targetmark draws over the screen (M.ring, M.xivRing,
* M.xivLock, M.brackets), as triangles in the world round the target, which follow its model as it moves.
*
* The game's characters may not be in its depth (XIris draws them elsewhere), so people in front still fade the
* ring as over the screen (their outlines, baked into each point's alpha); targetmark's people setting turns that
* off. The arrow stays over the screen (targetmark).
--]]

local theme = require('modules.ui.theme');

local M = {};
local WHITE = { 1, 1, 1 };
local TAU = 2 * math.pi;

local function mix(c, w, f) return { c[1] + (w[1] - c[1]) * f, c[2] + (w[2] - c[2]) * f, c[3] + (w[3] - c[3]) * f }; end

-- ---------------------------------------------------------------- points

---A batch round e (its model's place followed live): pts are { x, height, y } from e's feet.
local function open(S, tex, e, actor)
    return S.batch(tex and tex.ptr or nil, S.DEPTH + S.ANCHOR, actor or 0, e.x, e.z, e.y);
end

local function colour(S, c, a)
    return S.argb(c[1], c[2], c[3], math.max(0, math.min(1, a)));
end

-- (the DLL takes the game's order: east, height, north)
local function vert(S, p, c, u, v) S.vert(p[1], p[2], p[3], c, u, v); end

---A quad as two triangles: corners p1..p4 (in order round), their colours and texture places.
local function quad(S, p1, p2, p3, p4, c1, c2, c3, c4, uv)
    uv = uv or { 0, 0, 1, 0, 1, 1, 0, 1 };
    vert(S, p1, c1, uv[1], uv[2]); vert(S, p2, c2, uv[3], uv[4]); vert(S, p3, c3, uv[5], uv[6]);
    vert(S, p1, c1, uv[1], uv[2]); vert(S, p3, c3, uv[5], uv[6]); vert(S, p4, c4, uv[7], uv[8]);
end

---The height under angle a, from e's feet (zf: the ground, already lifted; nil: flat, lifted).
local function heightAt(T, e, zf, a)
    return (zf and zf(a) or (e.z - T.RING_LIFT)) - e.z;
end

---A point round e at angle a, radius r.
local function at(T, e, zf, a, r)
    return { math.cos(a) * r, heightAt(T, e, zf, a), math.sin(a) * r };
end

---How much shows at each step k of n round the ring (0..n): people in front (covers, by the screen points of
---ring pts from T.circle), and seen(angle) (a creature's own body).
local function showing(T, pts, n, turn, covers, seen)
    local vis = {};
    for k = 0, n do
        local v = 1;
        local q = pts and pts[k];
        if covers and q then v = T.shows((q[1] + q[3]) / 2, (q[2] + q[4]) / 2, q[5], covers); end
        if seen then v = v * seen(turn + k / n * TAU); end
        vis[k] = v;
    end
    return vis;
end

-- ---------------------------------------------------------------- the ring

---The ring drawn by hand (as T.ring): arcs of a band with a soft glow round them and a bright inner edge.
---kx: pixels a yalm at the target (the edge two pixels wide). covers: people in front (nil: none).
function M.ring(S, T, cam, project, e, actor, r, tint, a, t, covers, zf, seen, kx)
    local n = T.RING_N;
    local turn = t * T.SPIN;
    local band = math.max(0.12, r * 0.13);
    local g0, g1 = r - band * 0.6, r + band * 2.2;
    local pts = covers and T.circle(cam, project, e.x, e.y, e.z, g0, g1, n, turn, zf);
    if covers then covers = T.reaching(pts, n, covers); end
    local vis = showing(T, pts, n, turn, covers, seen);
    local lit = mix(tint, WHITE, 0.55);
    local pa = a * (0.82 + 0.18 * math.sin(t * 3.2));
    local edge = math.max(0.01, 2 * theme.s / math.max(1, kx or 100));
    if not open(S, nil, e, actor) then return; end
    local function strip(r0, r1, c, alpha, arcs)
        for k = 0, n - 1 do
            if (not arcs or T.inArc(k, n)) and (vis[k] > 0.02 or vis[k + 1] > 0.02) then
                local a0, a1 = turn + k / n * TAU, turn + (k + 1) / n * TAU;
                local c0, c1 = colour(S, c, alpha * vis[k]), colour(S, c, alpha * vis[k + 1]);
                quad(S, at(T, e, zf, a0, r0), at(T, e, zf, a0, r1), at(T, e, zf, a1, r1), at(T, e, zf, a1, r0),
                    c0, c0, c1, c1);
            end
        end
    end
    strip(g0, g1, tint, 0.13 * pa, false);
    strip(r, r + band, tint, 0.55 * pa, true);
    strip(r - edge / 2, r + edge / 2, lit, 0.95 * pa, true);
end

---A picture lying on the ground at (cx, cy) (world), height hz: its right along (ux, uy), its top along (vx, vy),
---hs yalms from its middle to each side; shown v.
local function decal(S, T, e, actor, tex, cx, cy, hz, ux, uy, vx, vy, hs, c, alpha)
    if alpha <= 0.02 or not tex then return; end
    if not open(S, tex, e, actor) then return; end
    local dz = hz - e.z;
    local function p(fu, fv)
        return { cx - e.x + (ux * fu + vx * fv) * hs, dz, cy - e.y + (uy * fu + vy * fv) * hs };
    end
    local col = colour(S, c, alpha);
    quad(S, p(-1, 1), p(1, 1), p(1, -1), p(-1, -1), col, col, col, col, { 0, 0, 1, 0, 1, 1, 0, 1 });
end

---The ring with XIV's art (as T.xivRing): its band (lines over a glow); an enemy's open behind it, with the
---arrowhead where it faces and chevrons at its sides. False when the art isn't there.
function M.xivRing(S, T, cam, project, e, actor, r, tint, a, covers, enemy, zf, seen)
    local band, glow = T.sys.vfx(T.VFX.band), T.sys.vfx(T.VFX.bandGlow);
    if not band then return false; end
    local n = T.RING_N;
    local face = T.facing(e);
    local isOpen = enemy and face ~= nil;
    local turn = face or 0;
    local bw = math.max(0.22, r * 0.24);
    local soft0, soft1 = r - bw * 1.4, r + bw * 1.4;
    local pts = covers and T.circle(cam, project, e.x, e.y, e.z, soft0, soft1, n, turn, zf);
    if covers then covers = T.reaching(pts, n, covers); end
    local vis = showing(T, pts, n, turn, covers, seen);
    local lit = mix(tint, WHITE, 0.45);
    local lo, hi = math.floor(n * (0.5 - T.REAR / 2)), math.ceil(n * (0.5 + T.REAR / 2));
    local function strip(tex, r0, r1, c, alpha)
        if not open(S, tex, e, actor) then return; end
        for k = 0, n - 1 do
            if not (isOpen and k >= lo and k < hi) and (vis[k] > 0.02 or vis[k + 1] > 0.02) then
                local a0, a1 = turn + k / n * TAU, turn + (k + 1) / n * TAU;
                local c0, c1 = colour(S, c, alpha * vis[k]), colour(S, c, alpha * vis[k + 1]);
                -- across the band: the strip's width; along it, only the strip's middle (its ends are capped)
                quad(S, at(T, e, zf, a0, r0), at(T, e, zf, a0, r1), at(T, e, zf, a1, r1), at(T, e, zf, a1, r0),
                    c0, c0, c1, c1, { 0, 0.45, 1, 0.45, 1, 0.55, 0, 0.55 });
            end
        end
    end
    if glow then strip(glow, soft0, soft1, tint, 0.8 * a); end
    strip(band, r - bw / 2, r + bw / 2, lit, a);
    if isOpen then
        local function shown(ang, wx, wz, wy)
            local v = seen and seen(ang) or 1;
            if covers then
                local mx, my, mw = project(cam, wx, wz, wy);
                if mx then v = v * T.shows(mx, my, mw, covers); end
            end
            return v;
        end
        local fx, fy = math.cos(face), math.sin(face);
        local head, headGlow = T.sys.vfx(T.VFX.head), T.sys.vfx(T.VFX.headGlow);
        local hs = math.max(0.3, r * 0.3);
        local cx, cy = e.x + fx * (r + hs * 0.55), e.y + fy * (r + hs * 0.55);
        local hz = zf and zf(face) or (e.z - T.RING_LIFT);
        local hv = shown(face, cx, hz, cy);
        decal(S, T, e, actor, headGlow, cx, cy, hz, -fy, fx, fx, fy, hs * 1.15, tint, 0.6 * a * hv);
        decal(S, T, e, actor, head, cx, cy, hz, -fy, fx, fx, fy, hs, lit, a * hv);
        local chev, chevGlow = T.sys.vfx(T.VFX.chev), T.sys.vfx(T.VFX.chevGlow);
        for _, side in ipairs({ -1, 1 }) do
            local ox, oy = -fy * side, fx * side;   -- out from the flank
            local hc = math.max(0.2, r * 0.18);
            local qx, qy = e.x + ox * (r + hc * 0.9), e.y + oy * (r + hc * 0.9);
            local ang = math.atan2(oy, ox);
            local qz = zf and zf(ang) or (e.z - T.RING_LIFT);
            local qv = shown(ang, qx, qz, qy);
            decal(S, T, e, actor, chevGlow, qx, qy, qz, ox, oy, fx, fy, hc * 1.15, tint, 0.6 * a * qv);
            decal(S, T, e, actor, chev, qx, qy, qz, ox, oy, fx, fy, hc, lit, a * qv);
        end
    end
    return true;
end

-- ---------------------------------------------------------------- the lock ring

---The camera's right and up in the world ({ x, height, y }), from its view matrix (none: across and up).
local function axes(cam)
    local v = cam and cam.view;
    if not v then return { 1, 0, 0 }, { 0, -1, 0 }; end
    return { v._11, v._21, v._31 }, { v._12, v._22, v._32 };
end

---Locked on: a small ring turning round the target's chest (as T.xivLock, else T.brackets), facing the camera, in
---front of its body. covers: people in front (nil: none). Returns true when drawn.
function M.lock(S, T, cam, project, e, actor, tint, a, t, covers)
    local hb = T.bodyHeight(e);
    local lo = math.min(T.bodyLow(e), 0.8 * hb);
    local tall = hb - lo;
    local cz = e.z - lo - tall * T.CHEST;
    -- in front of its body, toward the camera (were the game's characters in its depth, not inside them)
    local px, pz, py = e.x, cz, e.y;
    if cam and cam.view then
        local ex, ez, ey = T.eye(cam.view);
        local dx, dz, dy = ex - e.x, ez - cz, ey - e.y;
        local len = math.sqrt(dx * dx + dz * dz + dy * dy);
        if len > 0.01 then
            local pull = math.min(T.depth(e), len * 0.5);
            px, pz, py = e.x + dx / len * pull, cz + dz / len * pull, e.y + dy / len * pull;
        end
    end
    local cx, cy, cw = project(cam, px, pz, py);
    local _, _, fw = project(cam, e.x, e.z, e.y);
    local kx = T.across(cam, cw or fw);
    local rad = tall * (T.person(e) and 0.24 or 0.35);
    if kx and kx > 0 then rad = math.max(8 * theme.s / kx, rad); end
    local la = a;
    if covers then
        la = la * math.min(1, 2 * T.inView(cam, project, e, hb, fw, covers));
        if cx then la = la * T.shows(cx, cy, fw, covers); end
    end
    if la <= 0.02 then return true; end
    local right, up = axes(cam);
    local ang = t * 0.9;
    local c, s = math.cos(ang), math.sin(ang);
    local ox, oz, oy = px - e.x, pz - e.z, py - e.y;
    -- (x, y) on the screen's plane (y down), in units of rad, turned by ang: a point in the world from e's feet
    local function p(x, y, turned, r)
        r = r or rad;
        local sx, sy = x, y;
        if turned then sx, sy = x * c - y * s, x * s + y * c; end
        sx, sy = sx * r, sy * r;
        return { ox + right[1] * sx - up[1] * sy, oz + right[2] * sx - up[2] * sy, oy + right[3] * sx - up[3] * sy };
    end
    local drew = false;
    local C = T.CURSOR;
    for _, piece in ipairs({ { C.lockGlow, tint, 0.8 }, { C.lockLine, mix(tint, WHITE, 0.4), 1 } }) do
        local tex, u0, v0, u1, v1 = T.sys.cursor(piece[1]);
        if tex and open(S, tex, e, actor) then
            drew = true;
            local col = colour(S, piece[2], piece[3] * la);
            quad(S, p(-1, -1, true), p(1, -1, true), p(1, 1, true), p(-1, 1, true), col, col, col, col,
                { u0, v0, u1, v0, u1, v1, u0, v1 });
        end
    end
    if drew then return true; end
    -- by hand: four points turning round it (as T.brackets)
    if not open(S, nil, e, actor) then return false; end
    local turn = t * 1.1;
    local col = colour(S, mix(tint, WHITE, 0.3), 0.9 * la);
    local br = 0.8;
    for k = 0, 3 do
        local an = turn + k * math.pi / 2;
        local bc, bs = math.cos(an), math.sin(an);
        local tip = p(bc * br, bs * br);
        local bx, by = bc * br * 1.42, bs * br * 1.42;
        local nx, ny = -bs * 0.26 * br, bc * 0.26 * br;
        vert(S, p(bx + nx, by + ny), col, 0, 0); vert(S, tip, col, 0, 0); vert(S, p(bx - nx, by - ny), col, 0, 0);
    end
    return true;
end

return M;
