--[[
* xifui - where the ground is, from the server's walking map (its navmesh: server\navmeshes\<Zone>.nav in the
* kit). The game has its own floor test, but xifui doesn't call it; the navmesh is the server's map of where
* one can walk, close to the ground (usually within a fraction of a yalm). Jump uses it so a jump can't come
* down inside rising ground. Props such as boxes are not in it.
*
* The file is a Detour tile set ("TESM" = MSET): a header (magic, version, tile count, 28 bytes of params),
* then per tile its ref, its size and its data: a 100-byte header (poly count at +24, vertex count at +28),
* the vertices (x, y up, z as floats), then the polys (32 bytes: vertex indices at +4, vertex count at +30,
* area and type at +31; type 0 is a ground poly). Detour's axes are the game's x, up (-height), -y.
--]]

local okFfi, ffi = pcall(require, 'ffi');
local debug = require('lib.debug');

local M = { GRID = 8 };

-- Seams for tests.
M.readFile = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local d = f:read('*a');
    f:close();
    return d;
end
M.dir = function () return AshitaCore:GetInstallPath() .. '..\\server\\navmeshes\\'; end
M.zoneName = function (id)
    local ok, n = pcall(function () return AshitaCore:GetResourceManager():GetString('zones.names', id); end);
    return ok and n or nil;
end

---The file names a zone's navmesh may have (the server's zone name, then its number).
function M.fileNames(id, name)
    local out = {};
    if name and name ~= '' then
        out[#out + 1] = name:gsub("'", ''):gsub(' ', '_') .. '.nav';
    end
    out[#out + 1] = tostring(id) .. '.nav';
    return out;
end

---Reads a navmesh into triangles bucketed on a grid. nil and why when it can't.
function M.parse(data)
    if not okFfi then return nil, 'no ffi'; end
    if not data or #data < 40 or data:sub(1, 4) ~= 'TESM' then return nil, 'not a navmesh'; end
    local p = ffi.cast('const uint8_t*', data);
    local function i32(o) return ffi.cast('const int32_t*', p + o)[0]; end
    local function u16(o) return ffi.cast('const uint16_t*', p + o)[0]; end
    local function f32(o) return ffi.cast('const float*', p + o)[0]; end
    local tiles = i32(8);
    local off = 12 + 28;
    local T = {};      -- 9 numbers a triangle: x, y, z of each corner (Detour axes)
    local grid = {};
    local G = M.GRID;
    local function bucket(i, minx, maxx, minz, maxz)
        for gx = math.floor(minx / G), math.floor(maxx / G) do
            for gz = math.floor(minz / G), math.floor(maxz / G) do
                local k = gx * 100000 + gz;
                local b = grid[k];
                if not b then b = {}; grid[k] = b; end
                b[#b + 1] = i;
            end
        end
    end
    for _ = 1, tiles do
        if off + 8 > #data then break; end
        local ref, size = ffi.cast('const uint32_t*', p + off)[0], i32(off + 4);
        off = off + 8;
        if ref == 0 or size <= 0 then break; end
        local d = off;
        local pc, vc = i32(d + 24), i32(d + 28);
        local vbase = d + 100;
        local pbase = vbase + 12 * vc;
        for i = 0, pc - 1 do
            local pp = pbase + 32 * i;
            local n = p[pp + 30];
            if bit.rshift(p[pp + 31], 6) == 0 and n >= 3 then
                local function v(k)
                    local vi = vbase + 12 * u16(pp + 4 + 2 * k);
                    return f32(vi), f32(vi + 4), f32(vi + 8);
                end
                local ax, ay, az = v(0);
                for k = 1, n - 2 do
                    local bx, by, bz = v(k);
                    local cx, cy, cz = v(k + 1);
                    local idx = #T + 1;
                    T[idx], T[idx + 1], T[idx + 2] = ax, ay, az;
                    T[idx + 3], T[idx + 4], T[idx + 5] = bx, by, bz;
                    T[idx + 6], T[idx + 7], T[idx + 8] = cx, cy, cz;
                    bucket(idx, math.min(ax, bx, cx), math.max(ax, bx, cx), math.min(az, bz, cz), math.max(az, bz, cz));
                end
            end
        end
        off = off + size;
    end
    return { T = T, grid = grid, tris = #T / 9 };
end

---Every ground height (the game's height: up is smaller) under the point x, y (the game's x and y).
function M.floors(mesh, x, y)
    local out = {};
    local dx, dz = x, -y;
    local b = mesh.grid[math.floor(dx / M.GRID) * 100000 + math.floor(dz / M.GRID)];
    if not b then return out; end
    local T = mesh.T;
    for _, i in ipairs(b) do
        local ax, ay, az = T[i], T[i + 1], T[i + 2];
        local bx, by, bz = T[i + 3], T[i + 4], T[i + 5];
        local cx, cy, cz = T[i + 6], T[i + 7], T[i + 8];
        local d = (bz - cz) * (ax - cx) + (cx - bx) * (az - cz);
        if math.abs(d) > 1e-9 then
            local l1 = ((bz - cz) * (dx - cx) + (cx - bx) * (dz - cz)) / d;
            local l2 = ((cz - az) * (dx - cx) + (ax - cx) * (dz - cz)) / d;
            local l3 = 1 - l1 - l2;
            if l1 >= -1e-4 and l2 >= -1e-4 and l3 >= -1e-4 then
                out[#out + 1] = -(l1 * ay + l2 * by + l3 * cy);
            end
        end
    end
    return out;
end

---The ground under a character at x, y whose feet are at height h: the highest ground not more than
---reach yalms above the feet (up is smaller). nil when the map has none there.
function M.ground(mesh, x, y, h, reach)
    local best;
    for _, f in ipairs(M.floors(mesh, x, y)) do
        if f >= h - (reach or 1) and (best == nil or f < best) then best = f; end
    end
    return best;
end

local loaded = { zone = nil, mesh = nil };

---The current zone's map, loaded the first time it's asked for (nil when there is none).
function M.forZone(id)
    if not id or id == 0 then return nil; end
    if loaded.zone == id then return loaded.mesh; end
    loaded.zone, loaded.mesh = id, nil;
    local t0 = os.clock();
    for _, name in ipairs(M.fileNames(id, M.zoneName(id))) do
        local data = M.readFile(M.dir() .. name);
        if data then
            local mesh, why = M.parse(data);
            debug.log('navfloor: zone %d %s: %s in %.0f ms', id, name, mesh and (mesh.tris .. ' triangles') or tostring(why),
                (os.clock() - t0) * 1000);
            loaded.mesh = mesh;
            return mesh;
        end
    end
    debug.log('navfloor: zone %d has no navmesh (looked for %s)', id, table.concat(M.fileNames(id, M.zoneName(id)), ', '));
    return nil;
end

return M;
