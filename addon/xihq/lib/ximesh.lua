--[[
* XIHQ - what stands between two points, from the server's collision mesh for the zone (the kit's
* server\ximeshes\<Zone>.ximesh: the walls, floors and props the server tests line of sight against). Balloons
* use it so a speaker behind a wall has none. The game draws through XIris, whose depth XIHQ can't read.
*
* The file is zlib data (lib/inflate.lua). Inside, little-endian:
*   header (20 bytes): u16 grid width, u16 grid height, u32 block section, u32 placement section,
*                      u16 block count, u16 placement count, u32 wide search (cells to search around: 2, else 1)
*   u32 per grid cell: where the cell is (0: empty). Cells are 4 yalms; the grid is centred on 0, 0.
*   cell: u32 (unused), u16 entry count, then entries of u32 block, u32 placement (offsets in the file).
*   block: u16 vertex count, u16 triangle count, u16 barrier flag, u16 (unused); floats x, y, z per vertex;
*          then (at a 4-byte boundary) u16 x 3 per triangle; then (at a 4-byte boundary) a byte per triangle,
*          bit 4 set for an invisible barrier.
*   placement: u32 flags, then 12 floats: a 3x3 matrix by rows and a translation (row vectors: world = v * R + t).
* Axes are the server's: x, y (height, negative is up), z, which are Ashita's X, Z, Y.
*
* M.current() -> the mesh of the zone you are in (loaded over a few frames; nil until then, or when there is none).
* mesh:blocked(ax, ay, az, bx, by, bz, over) -> true when a solid triangle crosses the segment a-b, short of b
* (a hit within M.NEAR of b is b's own surroundings). over: a height (y); a hit near b above it counts all the
* same (a slab just over a head hides it). skip(x, y, z): true for a hit (where it is) that doesn't count.
* mesh:first(ax, ay, az, bx, by, bz) -> how far along a-b (0..1) the nearest solid triangle is, short of b as
* blocked counts it; nil when none is (one walk: the ground under a point in one look, not a search).
--]]

local okFfi, ffi = pcall(require, 'ffi');
local bit = require('bit');
local band = bit.band;
local inflate = require('lib.inflate');
local debug = require('lib.debug');

local M = { CELL = 4, NEAR = 0.3 };   -- NEAR: yalms short of b where a hit doesn't count (b's own surroundings)

-- Seams for tests.
M.readFile = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local d = f:read('*a');
    f:close();
    return d;
end
M.dir = function () return AshitaCore:GetInstallPath() .. '..\\server\\ximeshes\\'; end
M.zone = function ()
    local ok, z = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end);
    return ok and z or nil;
end
M.names = function () return require('lib.zonemeshes'); end

local Mesh = {};
Mesh.__index = Mesh;

---A mesh from the decompressed bytes (buf: uint8_t[], n bytes). nil and why when it isn't one.
function M.parse(buf, n)
    if not okFfi then return nil, 'no ffi'; end
    if n < 20 then return nil, 'too short'; end
    local p = ffi.cast('const uint8_t*', buf);
    local m = setmetatable({ buf = buf, p = p, n = n, blocks = {}, places = {} }, Mesh);
    m.w = ffi.cast('const uint16_t*', p)[0];
    m.h = ffi.cast('const uint16_t*', p + 2)[0];
    m.wide = ffi.cast('const uint32_t*', p + 16)[0] > 0 and 2 or 1;
    if m.w == 0 or m.h == 0 or 20 + m.w * m.h * 4 > n then return nil, 'bad grid'; end
    return m;
end

local function u16(p, o) return ffi.cast('const uint16_t*', p + o)[0]; end
local function u32(p, o) return ffi.cast('const uint32_t*', p + o)[0]; end
local function align4(o) return o + (4 - o % 4) % 4; end

---A block's triangles: vertex, index and meta pointers, and its bounds (in its own space).
function Mesh:block(off)
    local b = self.blocks[off];
    if b then return b; end
    local p = self.p;
    local vc, tc = u16(p, off), u16(p, off + 2);
    local vo = off + 8;
    local xo = align4(vo + vc * 12);
    local mo = align4(xo + tc * 6);
    if mo + tc > self.n then b = { tc = 0 }; self.blocks[off] = b; return b; end
    local v = ffi.cast('const float*', p + vo);
    b = { tc = tc, v = v, i = ffi.cast('const uint16_t*', p + xo), meta = p + mo, barrier = u16(p, off + 4) > 0 };
    local lo, hi = { 1e30, 1e30, 1e30 }, { -1e30, -1e30, -1e30 };
    for k = 0, vc - 1 do
        for j = 1, 3 do
            local c = v[k * 3 + j - 1];
            if c < lo[j] then lo[j] = c; end
            if c > hi[j] then hi[j] = c; end
        end
    end
    b.lo, b.hi = lo, hi;
    self.blocks[off] = b;
    return b;
end

---A placement's world-to-object transform: o = (w - t) * inverse(R). nil when R can't be inverted.
function Mesh:place(off)
    local q = self.places[off];
    if q ~= nil then return q or nil; end
    local f = ffi.cast('const float*', self.p + off + 4);
    local a, b, c, d, e, g, h, i, k = f[0], f[1], f[2], f[3], f[4], f[5], f[6], f[7], f[8];
    local det = a * (e * k - g * i) - b * (d * k - g * h) + c * (d * i - e * h);
    if math.abs(det) < 1e-12 then self.places[off] = false; return nil; end
    local r = 1 / det;
    q = {
        (e * k - g * i) * r, (c * i - b * k) * r, (b * g - c * e) * r,
        (g * h - d * k) * r, (a * k - c * h) * r, (c * d - a * g) * r,
        (d * i - e * h) * r, (b * h - a * i) * r, (a * e - b * d) * r,
        f[9], f[10], f[11],
    };
    self.places[off] = q;
    return q;
end

---Where along the segment from o along d (t in (0, tmax)) it hits triangle p0 p1 p2 (either side): t, or false.
local function hits(ox, oy, oz, dx, dy, dz, tmax, ax, ay, az, bx, by, bz, cx, cy, cz)
    local e1x, e1y, e1z = bx - ax, by - ay, bz - az;
    local e2x, e2y, e2z = cx - ax, cy - ay, cz - az;
    local hx, hy, hz = dy * e2z - dz * e2y, dz * e2x - dx * e2z, dx * e2y - dy * e2x;
    local det = e1x * hx + e1y * hy + e1z * hz;
    if det > -1e-9 and det < 1e-9 then return false; end
    local f = 1 / det;
    local sx, sy, sz = ox - ax, oy - ay, oz - az;
    local u = f * (sx * hx + sy * hy + sz * hz);
    if u < 0 or u > 1 then return false; end
    local qx, qy, qz = sy * e1z - sz * e1y, sz * e1x - sx * e1z, sx * e1y - sy * e1x;
    local v = f * (dx * qx + dy * qy + dz * qz);
    if v < 0 or u + v > 1 then return false; end
    local t = f * (e2x * qx + e2y * qy + e2z * qz);
    return t > 1e-4 and t < tmax and t;
end

---Whether the segment (in object space: o, d, t up to tmax) meets the box lo-hi.
local function meets(ox, oy, oz, dx, dy, dz, tmax, lo, hi)
    local t0, t1 = 0, tmax;
    local o, d = { ox, oy, oz }, { dx, dy, dz };
    for j = 1, 3 do
        if math.abs(d[j]) < 1e-12 then
            if o[j] < lo[j] - 0.01 or o[j] > hi[j] + 0.01 then return false; end
        else
            local a, b = (lo[j] - 0.01 - o[j]) / d[j], (hi[j] + 0.01 - o[j]) / d[j];
            if a > b then a, b = b, a; end
            if a > t0 then t0 = a; end
            if b < t1 then t1 = b; end
            if t0 > t1 then return false; end
        end
    end
    return true;
end

-- The longest segment looked along (yalms): past it, or with an end that isn't a number, a segment is taken as
-- not blocked. An endless or huge end (a camera's eye read from a bad matrix) made the walk along its cells
-- below go on for ever.
M.MAX_LEN = 400;
local function finite(v) return v == v and v > -1e7 and v < 1e7; end

---The cells the segment's ground track passes, and those around them (wide: how many around).
function Mesh:cells(ax, az, bx, bz)
    local C, w, h, r = M.CELL, self.w, self.h, self.wide;
    local seen, out = {}, {};
    local len = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2);
    if not finite(len) then return out; end
    local steps = math.min(math.max(1, math.ceil(len / (C / 2))), math.ceil(2 * M.MAX_LEN / (C / 2)) + 1);
    for s = 0, steps do
        local x, z = ax + (bx - ax) * s / steps, az + (bz - az) * s / steps;
        local cx, cz = math.floor(x / C) + math.floor(w / 2), math.floor(z / C) + math.floor(h / 2);
        for gz = math.max(0, cz - r), math.min(h - 1, cz + r) do
            for gx = math.max(0, cx - r), math.min(w - 1, cx + r) do
                local k = gz * w + gx;
                if not seen[k] then seen[k] = true; out[#out + 1] = k; end
            end
        end
    end
    return out;
end

-- blocked and first: one walk. nearest: go on past a hit for the nearest one (its t), the segment cut short to it.
local function walk(self, ax, ay, az, bx, by, bz, over, skip, nearest)
    if not (finite(ax) and finite(ay) and finite(az) and finite(bx) and finite(by) and finite(bz)) then return false; end
    if over ~= nil and not finite(over) then over = nil; end
    local p, n = self.p, self.n;
    local dxw, dyw, dzw = bx - ax, by - ay, bz - az;
    local len = math.sqrt(dxw * dxw + dyw * dyw + dzw * dzw);
    if len <= M.NEAR or len > M.MAX_LEN then return false; end
    local near = 1 - M.NEAR / len;   -- past it, a hit is b's own surroundings (unless over says otherwise)
    local tmax = over and 1 or near;
    local best = false;
    local done = {};
    for _, k in ipairs(self:cells(ax, az, bx, bz)) do
        local co = u32(p, 20 + k * 4);
        if co ~= 0 and co + 6 <= n then
            local count = u16(p, co + 4);
            for e = 0, count - 1 do
                local eo = co + 6 + e * 8;
                if eo + 8 > n then break; end
                local bo, po = u32(p, eo), u32(p, eo + 4);
                local key = bo * 67108864 + po;
                if not done[key] and bo + 8 <= n and po + 52 <= n then
                    done[key] = true;
                    local b, q = self:block(bo), self:place(po);
                    if q and b.tc > 0 then
                        -- the segment in the block's own space
                        local sx, sy, sz = ax - q[10], ay - q[11], az - q[12];
                        local ox = sx * q[1] + sy * q[4] + sz * q[7];
                        local oy = sx * q[2] + sy * q[5] + sz * q[8];
                        local oz = sx * q[3] + sy * q[6] + sz * q[9];
                        local dx = dxw * q[1] + dyw * q[4] + dzw * q[7];
                        local dy = dxw * q[2] + dyw * q[5] + dzw * q[8];
                        local dz = dxw * q[3] + dyw * q[6] + dzw * q[9];
                        if b.tc <= 4 or meets(ox, oy, oz, dx, dy, dz, tmax, b.lo, b.hi) then
                            local v, ix, meta = b.v, b.i, b.meta;
                            for tri = 0, b.tc - 1 do
                                if not (b.barrier and band(meta[tri], 0x10) ~= 0) then
                                    local i0, i1, i2 = ix[tri * 3] * 3, ix[tri * 3 + 1] * 3, ix[tri * 3 + 2] * 3;
                                    local t = hits(ox, oy, oz, dx, dy, dz, tmax,
                                        v[i0], v[i0 + 1], v[i0 + 2], v[i1], v[i1 + 1], v[i1 + 2], v[i2], v[i2 + 1], v[i2 + 2]);
                                    if t and (t < near or ay + dyw * t < over)
                                        and not (skip and skip(ax + dxw * t, ay + dyw * t, az + dzw * t)) then
                                        if not nearest then return true; end
                                        best, tmax = t, t;   -- (only nearer ones from here)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return best;
end

function Mesh:blocked(ax, ay, az, bx, by, bz, over, skip)
    return walk(self, ax, ay, az, bx, by, bz, over, skip, false);
end

function Mesh:first(ax, ay, az, bx, by, bz)
    return walk(self, ax, ay, az, bx, by, bz, nil, nil, true) or nil;
end

---A mesh from the file's bytes (zlib); step: as inflate.zlib's.
function M.load(data, step)
    local ok, buf, n = pcall(inflate.zlib, data, step);
    if not ok then return nil, tostring(buf); end
    return M.parse(buf, n);
end

local state = { zone = nil, mesh = nil, job = nil };

---The mesh of the zone you are in: nil while it loads (a little each frame) and when there is none.
function M.current()
    local zone = M.zone();
    if not zone or zone == 0 then return nil; end
    if state.zone ~= zone then
        state.zone, state.mesh, state.job = zone, nil, nil;
        local name = M.names()[zone];
        if not name then return nil; end
        local data = M.readFile(M.dir() .. name .. '.ximesh');
        if not data then debug.log('ximesh: zone %d: no %s.ximesh', zone, name); return nil; end
        state.job = coroutine.create(function ()
            local mesh, why = M.load(data, coroutine.yield);
            if not mesh then debug.log('ximesh: zone %d %s: %s', zone, name, tostring(why)); end
            return mesh;
        end);
    end
    if state.job then
        local ok, mesh = coroutine.resume(state.job);
        if not ok then
            debug.log('ximesh: zone %d: %s', zone, tostring(mesh));
            state.job = nil;
        elseif coroutine.status(state.job) == 'dead' then
            state.mesh, state.job = mesh, nil;
        end
    end
    return state.mesh;
end

---Forgets the loaded mesh (tests).
function M.reset()
    state.zone, state.mesh, state.job = nil, nil, nil;
end

return M;
