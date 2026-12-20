--[[
* XIHQ - the target's markers drawn inside the game's own scene (lib/scene): the ring, the lock ring and the arrow,
* as triangles in the world round the target, following its model as it moves. The game's depth hides them where
* anything stands in front (walls, terrain, people: the game's characters are in its depth), so nothing here works
* out what is in front; targetmark's own hiding is for drawing over the screen only.
*
* The same shapes as targetmark draws over the screen (M.ring, M.xivRing, M.xivLock, M.brackets, M.arrow,
* M.xivArrow). The arrow is that very drawing, taken down and stood up in the world facing the camera; where it is
* hidden it still shows faintly (a second pass drawn only where something is in front of it), so it can be found.
--]]

local theme = require('modules.ui.theme');

local M = {
    ARROW_BEHIND = 0.3,   -- how much of the arrow shows where something is in front of it
};
local WHITE = { 1, 1, 1 };
local TAU = 2 * math.pi;

local function mix(c, w, f) return { c[1] + (w[1] - c[1]) * f, c[2] + (w[2] - c[2]) * f, c[3] + (w[3] - c[3]) * f }; end

-- ---------------------------------------------------------------- points

---A batch round e (its model's place followed live): points are { x, height, y } from e's feet. tex: its pointer.
local function open(S, tex, e, actor, flags)
    return S.batch(tex, flags or (S.DEPTH + S.ANCHOR), actor or 0, e.x, e.z, e.y);
end

local function colour(S, c, a)
    return S.argb(c[1], c[2], c[3], math.max(0, math.min(1, a)));
end

-- (the DLL takes the game's order: east, height, north)
local function vert(S, p, c, u, v) S.vert(p[1], p[2], p[3], c, u, v); end

-- Texture places that never change, and points written again for each quad (S.vert takes their numbers at once):
-- a ring's 192 quads made ~1000 tables a frame (25 KB) without them.
local UV_FULL = { 0, 0, 1, 0, 1, 1, 0, 1 };
local UV_MID = { 0, 0.45, 1, 0.45, 1, 0.55, 0, 0.55 };   -- along a band: only the strip's middle
local P1, P2, P3, P4 = {}, {}, {}, {};

---A quad as two triangles: corners p1..p4 (in order round), their colours and texture places.
local function quad(S, p1, p2, p3, p4, c1, c2, c3, c4, uv)
    uv = uv or UV_FULL;
    vert(S, p1, c1, uv[1], uv[2]); vert(S, p2, c2, uv[3], uv[4]); vert(S, p3, c3, uv[5], uv[6]);
    vert(S, p1, c1, uv[1], uv[2]); vert(S, p3, c3, uv[5], uv[6]); vert(S, p4, c4, uv[7], uv[8]);
end

---A point round e at angle a, radius r, on the ground there (zf: already lifted; nil: flat, lifted), into p.
local function at(T, e, zf, a, r, p)
    p[1], p[2], p[3] = math.cos(a) * r, (zf and zf(a) or (e.z - T.RING_LIFT)) - e.z, math.sin(a) * r;
    return p;
end

-- ---------------------------------------------------------------- the ring

---The ring drawn by hand (as T.ring): arcs of a band with a soft glow round them and a bright inner edge.
---kx: pixels a yalm at the target (the edge two pixels wide).
function M.ring(S, T, e, actor, r, tint, a, t, zf, kx)
    local n = T.RING_N;
    local turn = t * T.SPIN;
    local band = math.max(0.12, r * 0.13);
    local lit = mix(tint, WHITE, 0.55);
    local pa = a * (0.82 + 0.18 * math.sin(t * 3.2));
    local edge = math.max(0.01, 2 * theme.s / math.max(1, kx or 100));
    if not open(S, nil, e, actor) then return; end
    local function strip(r0, r1, c, alpha, arcs)
        local col = colour(S, c, alpha);
        for k = 0, n - 1 do
            if not arcs or T.inArc(k, n) then
                local a0, a1 = turn + k / n * TAU, turn + (k + 1) / n * TAU;
                quad(S, at(T, e, zf, a0, r0, P1), at(T, e, zf, a0, r1, P2), at(T, e, zf, a1, r1, P3),
                    at(T, e, zf, a1, r0, P4), col, col, col, col);
            end
        end
    end
    strip(r - band * 0.6, r + band * 2.2, tint, 0.13 * pa, false);
    strip(r, r + band, tint, 0.55 * pa, true);
    strip(r - edge / 2, r + edge / 2, lit, 0.95 * pa, true);
end

---A decal's corner (fu, fv: -1 or 1 from its middle) into q.
local function corner(q, e, cx, cy, dz, ux, uy, vx, vy, hs, fu, fv)
    q[1], q[2], q[3] = cx - e.x + (ux * fu + vx * fv) * hs, dz, cy - e.y + (uy * fu + vy * fv) * hs;
    return q;
end

---A picture lying on the ground at (cx, cy) (world), height hz: its right along (ux, uy), its top along (vx, vy),
---hs yalms from its middle to each side.
local function decal(S, e, actor, tex, cx, cy, hz, ux, uy, vx, vy, hs, c, alpha)
    if alpha <= 0.02 or not tex then return; end
    if not open(S, tex.ptr, e, actor) then return; end
    local dz = hz - e.z;
    local col = colour(S, c, alpha);
    quad(S, corner(P1, e, cx, cy, dz, ux, uy, vx, vy, hs, -1, 1), corner(P2, e, cx, cy, dz, ux, uy, vx, vy, hs, 1, 1),
        corner(P3, e, cx, cy, dz, ux, uy, vx, vy, hs, 1, -1), corner(P4, e, cx, cy, dz, ux, uy, vx, vy, hs, -1, -1),
        col, col, col, col, UV_FULL);
end

---The ring with XIV's art (as T.xivRing): its band (lines over a glow); an enemy's open behind it, with the
---arrowhead where it faces and chevrons at its sides. False when the art isn't there.
function M.xivRing(S, T, e, actor, r, tint, a, enemy, zf)
    local band, glow = T.sys.vfx(T.VFX.band), T.sys.vfx(T.VFX.bandGlow);
    if not band then return false; end
    local n = T.RING_N;
    local face = T.facing(e);
    local isOpen = enemy and face ~= nil;
    local turn = face or 0;
    local bw = math.max(0.22, r * 0.24);
    local lit = mix(tint, WHITE, 0.45);
    local lo, hi = math.floor(n * (0.5 - T.REAR / 2)), math.ceil(n * (0.5 + T.REAR / 2));
    local function strip(tex, r0, r1, c, alpha)
        if not open(S, tex.ptr, e, actor) then return; end
        local col = colour(S, c, alpha);
        for k = 0, n - 1 do
            if not (isOpen and k >= lo and k < hi) then
                local a0, a1 = turn + k / n * TAU, turn + (k + 1) / n * TAU;
                -- across the band: the strip's width; along it, only the strip's middle (its ends are capped)
                quad(S, at(T, e, zf, a0, r0, P1), at(T, e, zf, a0, r1, P2), at(T, e, zf, a1, r1, P3),
                    at(T, e, zf, a1, r0, P4), col, col, col, col, UV_MID);
            end
        end
    end
    if glow then strip(glow, r - bw * 1.4, r + bw * 1.4, tint, 0.8 * a); end
    strip(band, r - bw / 2, r + bw / 2, lit, a);
    if isOpen then
        local fx, fy = math.cos(face), math.sin(face);
        local head, headGlow = T.sys.vfx(T.VFX.head), T.sys.vfx(T.VFX.headGlow);
        local hs = math.max(0.3, r * 0.3);
        local cx, cy = e.x + fx * (r + hs * 0.55), e.y + fy * (r + hs * 0.55);
        local hz = zf and zf(face) or (e.z - T.RING_LIFT);
        decal(S, e, actor, headGlow, cx, cy, hz, -fy, fx, fx, fy, hs * 1.15, tint, 0.6 * a);
        decal(S, e, actor, head, cx, cy, hz, -fy, fx, fx, fy, hs, lit, a);
        local chev, chevGlow = T.sys.vfx(T.VFX.chev), T.sys.vfx(T.VFX.chevGlow);
        for side = -1, 1, 2 do
            local ox, oy = -fy * side, fx * side;   -- out from the flank
            local hc = math.max(0.2, r * 0.18);
            local qx, qy = e.x + ox * (r + hc * 0.9), e.y + oy * (r + hc * 0.9);
            local qz = zf and zf(math.atan2(oy, ox)) or (e.z - T.RING_LIFT);
            decal(S, e, actor, chevGlow, qx, qy, qz, ox, oy, fx, fy, hc * 1.15, tint, 0.6 * a);
            decal(S, e, actor, chev, qx, qy, qz, ox, oy, fx, fy, hc, lit, a);
        end
    end
    return true;
end

-- ---------------------------------------------------------------- standing up, facing the camera

---The camera's right and up in the world ({ x, height, y }) at A, checked against the screen: right goes right on
---it, up goes up. nil when A can't be put on the screen.
local function facing(cam, project, A)
    local right, up = { 1, 0, 0 }, { 0, -1, 0 };
    local v = cam and cam.view;
    if v then right, up = { v._11, v._21, v._31 }, { v._12, v._22, v._32 }; end
    local x0, y0 = project(cam, A[1], A[2], A[3]);
    if not x0 then return nil; end
    local xr = project(cam, A[1] + right[1] * 0.5, A[2] + right[2] * 0.5, A[3] + right[3] * 0.5);
    if xr and xr < x0 then right = { -right[1], -right[2], -right[3] }; end
    local _, yu = project(cam, A[1] + up[1] * 0.5, A[2] + up[2] * 0.5, A[3] + up[3] * 0.5);
    if yu and yu > y0 then up = { -up[1], -up[2], -up[3] }; end
    return right, up, x0, y0;
end

---Screen points to the world: a point (sx, sy) on the screen stands at A (where (x0, y0) is) plus its offset
---from there, kx pixels a yalm, on the plane facing the camera; from e's feet.
local function stander(e, A, right, up, x0, y0, kx)
    return function (sx, sy)
        local dx, dy = (sx - x0) / kx, -(sy - y0) / kx;
        return { A[1] + right[1] * dx + up[1] * dy - e.x, A[2] + right[2] * dx + up[2] * dy - e.z,
            A[3] + right[3] * dx + up[3] * dy - e.y };
    end;
end

---ImGui's colour (a number, ABGR; or the parts, as tests give it) as { r, g, b, a } 0-1.
local function parts(c)
    if type(c) == 'table' then return { c[1], c[2], c[3], c[4] or 1 }; end
    c = tonumber(c) or 0;
    if c < 0 then c = c + 4294967296; end
    local function byte(sh) return bit.band(bit.rshift(c, sh), 0xFF) / 255; end
    return { byte(0), byte(8), byte(16), byte(24) };
end

---A draw list that keeps what is drawn on it (triangles, as screen points with colours and texture places).
local function recorder()
    local dl = { prims = {} };
    local function add(tex, pts, uvs, c) dl.prims[#dl.prims + 1] = { tex = tex, pts = pts, uvs = uvs, c = parts(c) }; end
    function dl:AddTriangleFilled(a, b, c, col) add(nil, { a, b, c }, nil, col); end
    function dl:AddQuadFilled(a, b, c, d, col) add(nil, { a, b, c, d }, nil, col); end
    function dl:AddImageQuad(tex, a, b, c, d, ua, ub, uc, ud, col)
        add(tex, { a, b, c, d }, { ua or { 0, 0 }, ub or { 1, 0 }, uc or { 1, 1 }, ud or { 0, 1 } }, col);
    end
    function dl:AddImage(tex, pmin, pmax, uvmin, uvmax, col)
        uvmin, uvmax = uvmin or { 0, 0 }, uvmax or { 1, 1 };
        add(tex, { { pmin[1], pmin[2] }, { pmax[1], pmin[2] }, { pmax[1], pmax[2] }, { pmin[1], pmax[2] } },
            { { uvmin[1], uvmin[2] }, { uvmax[1], uvmin[2] }, { uvmax[1], uvmax[2] }, { uvmin[1], uvmax[2] } }, col);
    end
    return dl;
end

---What draw(dl) draws on the screen, stood up in the world facing the camera at A ({ x, height, y }: the point
---the screen point (x0, y0) is), kx pixels a yalm there; twice: as it is where it shows, behind (faint) where
---something is in front of it. False when A isn't on the screen.
function M.stand(S, cam, project, e, actor, A, kx, draw, behind)
    local right, up, x0, y0 = facing(cam, project, A);
    if not right or not kx or kx <= 0 then return false; end
    local dl = recorder();
    draw(dl, x0, y0);
    local to = stander(e, A, right, up, x0, y0, kx);
    local world = {};
    for i, p in ipairs(dl.prims) do
        local w = {};
        for j, q in ipairs(p.pts) do w[j] = to(q[1], q[2]); end
        world[i] = w;
    end
    local passes = { { S.DEPTH + S.ANCHOR, 1 } };
    if behind and behind > 0 then passes[2] = { S.BEHIND + S.ANCHOR, behind }; end
    for _, pass in ipairs(passes) do
        local cur = false;
        for i, p in ipairs(dl.prims) do
            if cur ~= (p.tex or 0) then
                if not open(S, p.tex, e, actor, pass[1]) then return true; end
                cur = p.tex or 0;
            end
            local c = S.argb(p.c[1], p.c[2], p.c[3], math.max(0, math.min(1, p.c[4] * pass[2])));
            local w, uv = world[i], p.uvs;
            local function V(j) vert(S, w[j], c, uv and uv[j][1] or 0, uv and uv[j][2] or 0); end
            V(1); V(2); V(3);
            if #w == 4 then V(1); V(3); V(4); end
        end
    end
    return true;
end

-- ---------------------------------------------------------------- the lock ring

---Locked on: a small ring turning round the target's chest (T.xivLock's art, else T.brackets' four points),
---facing the camera, in front of its body (it is in the game's depth).
function M.lock(S, T, cam, project, e, actor, tint, a, t)
    local hb = T.bodyHeight(e);
    local lo = math.min(T.bodyLow(e), 0.8 * hb);
    local tall = hb - lo;
    local cz = e.z - lo - tall * T.CHEST;
    -- out of its body toward the camera, so the body doesn't hide its own lock ring
    local A = { e.x, cz, e.y };
    if cam and cam.view then
        local ex, ez, ey = T.eye(cam.view);
        local dx, dz, dy = ex - e.x, ez - cz, ey - e.y;
        local len = math.sqrt(dx * dx + dz * dz + dy * dy);
        if len > 0.01 then
            local pull = T.person(e) and 0.35 or math.max(T.depth(e), 0.8 * T.radius(e));
            pull = math.min(pull, len * 0.5);
            A = { e.x + dx / len * pull, cz + dz / len * pull, e.y + dy / len * pull };
        end
    end
    local cx, cy, cw = project(cam, A[1], A[2], A[3]);
    if not cx then return false; end
    local _, _, fw = project(cam, e.x, e.z, e.y);
    local kx = T.across(cam, cw or fw);
    if not kx then
        -- (no projection to measure: from the body's height on the screen)
        local _, hy = project(cam, e.x, e.z - hb, e.y);
        local _, fy = project(cam, e.x, e.z, e.y);
        kx = (hy and fy and hb > 0) and math.max(1, (fy - hy) / hb) or 100;
    end
    local rad = math.max(8 * theme.s, tall * (T.person(e) and 0.24 or 0.35) * kx);
    return M.stand(S, cam, project, e, actor, A, kx, function (dl, x, y)
        if not T.xivLock(dl, x, y, rad, tint, a, t, nil, nil) then T.brackets(dl, x, y, rad * 0.8, tint, a, t, nil, nil); end
    end);
end

-- ---------------------------------------------------------------- the arrow

---The arrow (T.xivArrow, else T.arrow) with its point at A ({ x, height, y }), w: its half width in pixels; dx, dy:
---pixels it is moved on the screen from there (its bob, kept clear of the head).
function M.arrow(S, T, cam, project, e, actor, A, kx, w, tint, a, sub, dx, dy)
    return M.stand(S, cam, project, e, actor, A, kx, function (dl, x, y)
        local px, py = x + (dx or 0), y + (dy or 0);
        if not T.xivArrow(dl, px, py, w, tint, a, nil, nil, sub) then T.arrow(dl, px, py, w, tint, a, nil, nil); end
    end, M.ARROW_BEHIND);
end

return M;
