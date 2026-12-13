--[[
* XIHQ - where an entity's bones are, read where the game keeps them (reads only), kept a moment for everyone
* who asks (the target markers, the click boxes).
*
* From the game's own bone lookup (FFXiMain+0D4800 -> 02C3E0 -> 02C400 -> 02A750 -> 02A780): the skeleton is
* embedded in the model at +0x674; its first instance is [model+0x674+0x44] (= [model+0x6B8]); that keeps at
* +0x14 an array of 4x4 matrices, one a bone (bone n at n * 0x40), in the world (x, height, y; up is negative).
* A bone's place is the matrix's last row. Read: each block checked readable first, at most M.MAX bones,
* stopping at the first block that isn't a matrix.
--]]

local ffi = require('ffi');
local bit = require('bit');

local M = {};

M.SKELETON = 0x6B8;   -- [model+SKELETON]: the skeleton's first instance
M.MATRICES = 0x14;    -- [instance+MATRICES]: the bones' matrices
M.STRIDE = 0x40;
M.MAX = 256;          -- bones read at most
M.EVERY = 0.25;       -- seconds an entity's bones are kept (unless the asker wants them fresher)
M.FAR = 12;           -- yalms: bones further than this from the entity's feet are not its own (none)
M.REACH_SHARE = 0.9;  -- reach: as far out round the feet as this share of the bones (not a lone wing tip)

-- Seams (tests replace them).
M.sys = {
    readable = function (a, n) return require('modules.jump.probe').readable(a, n); end,
    u32 = function (a) return tonumber(ffi.cast('const uint32_t*', a)[0]) % 0x100000000; end,
    ---16 floats from a (readable), 0-based; NaN and infinity as 1e30 (a NaN can turn into another Lua value).
    ---Into m when given (one table for every bone read: up to 256 a body, for everyone near).
    matrix = function (a, m)
        local u = ffi.cast('const uint32_t*', a);
        local p = ffi.cast('const float*', a);
        m = m or {};
        for i = 0, 15 do
            if bit.band(u[i], 0x7F800000) == 0x7F800000 then m[i] = 1e30; else m[i] = tonumber(p[i]); end
        end
        return m;
    end,
    now = function () return os.clock(); end,
    ---Entity i's model (0: none) and where it stands: actor, x, y, z (height).
    entity = function (i)
        local ent = AshitaCore:GetMemoryManager():GetEntity();
        return ent:GetActorPointer(i) or 0, ent:GetLocalPositionX(i), ent:GetLocalPositionY(i), ent:GetLocalPositionZ(i);
    end,
};

local function near(v, w, d) return type(v) == 'number' and math.abs(v - w) <= d; end

---A 4x4 matrix with a place in its last row (0, 0, 0, 1 down its last column; a sane size).
function M.isMatrix(m)
    if not (near(m[3], 0, 1e-3) and near(m[7], 0, 1e-3) and near(m[11], 0, 1e-3) and near(m[15], 1, 1e-3)) then
        return false;
    end
    for r = 0, 2 do
        local a, b, c = m[r * 4], m[r * 4 + 1], m[r * 4 + 2];
        local len = math.sqrt(a * a + b * b + c * c);
        if not (len > 0.01 and len < 100) then return false; end
    end
    return math.abs(m[12]) < 1e5 and math.abs(m[13]) < 1e5 and math.abs(m[14]) < 1e5;
end

local scratch = {};   -- (sys.matrix fills it: read and done with before the next bone)

---The bones of a model: list of { x, h, y } (in the world), or nil and why.
function M.read(actor)
    local s = M.sys;
    if not actor or actor == 0 or not s.readable(actor + M.SKELETON, 4) then return nil, 'no model'; end
    local inst = s.u32(actor + M.SKELETON);
    if inst == 0 or not s.readable(inst + M.MATRICES, 4) then return nil, 'no skeleton'; end
    local mats = s.u32(inst + M.MATRICES);
    if mats == 0 or not s.readable(mats, M.STRIDE) then return nil, 'no bones'; end
    local out, ok = {}, false;
    for n = 0, M.MAX - 1 do
        local a = mats + n * M.STRIDE;
        -- (checked 16 bones at a time; one at a time where a block of 16 runs past what can be read)
        if n % 16 == 0 then ok = s.readable(a, 16 * M.STRIDE); end
        if not ok and not s.readable(a, M.STRIDE) then break; end
        local m = s.matrix(a, scratch);
        if not M.isMatrix(m) then break; end
        out[#out + 1] = { x = m[12], h = m[13], y = m[14] };
    end
    if #out == 0 then return nil, 'no matrices'; end
    return out;
end

M.kept = {};

---Entity i's bones now (kept M.EVERY seconds, or every if given): list of { x, h, y }, nil when they can't be
---read or aren't round where it stands.
-- A stray: a bone far out past the rest (one read off a model, a prop's), left out: further from the feet across
-- than M.STRAY_K times where most of the bones reach (and at least M.STRAY_MIN yalms), or as far up or down. One
-- such bone made a Mithra NPC's ring 6 yalms wide.
M.STRAY_K, M.STRAY_MIN = 3, 2.5;

---bones without strays (see M.STRAY_K), round feet at (x, y, z).
function M.unstray(bones, x, y, z)
    local dist, ups = {}, {};
    for k, b in ipairs(bones) do
        dist[k] = math.sqrt((b.x - x) ^ 2 + (b.y - y) ^ 2);
        ups[k] = math.abs(z - b.h);
    end
    local sd, su = {}, {};
    for k = 1, #bones do sd[k], su[k] = dist[k], ups[k]; end
    table.sort(sd); table.sort(su);
    local at = math.max(1, math.ceil(#bones * M.REACH_SHARE));
    local farOut = math.max(M.STRAY_MIN, M.STRAY_K * sd[at]);
    local farUp = math.max(M.STRAY_MIN, M.STRAY_K * su[at]);
    local out = {};
    for k, b in ipairs(bones) do
        if dist[k] <= farOut and ups[k] <= farUp then out[#out + 1] = b; end
    end
    return out;
end

-- Kept a little less than M.EVERY, by index (three quarters to all of it): everyone near is first read in the same
-- frame, and all read again together made a long frame every quarter second in a crowd.
local function keep(i) return M.EVERY * (0.75 + 0.25 * (i % 4) / 4); end

function M.get(i, every)
    if not i or i == 0 then return nil; end
    local t = M.sys.now();
    local c = M.kept[i];
    if c and t - c.at < (every or keep(i)) and t >= c.at then return c.bones; end
    local bones;
    local okE, actor, x, y, z = pcall(M.sys.entity, i);
    if okE and actor and actor ~= 0 and x then
        local okR, list = pcall(M.read, actor);
        if okR and list and #list >= 4 then
            bones = list;
            for _, b in ipairs(list) do
                if math.abs(b.x - x) > M.FAR or math.abs(b.y - y) > M.FAR or math.abs(b.h - z) > M.FAR then
                    bones = nil; break;
                end
            end
            if bones then
                bones = M.unstray(bones, x, y, z);
                if #bones < 4 then bones = nil; end
            end
        end
    end
    M.kept[i] = { at = t, bones = bones };
    return bones;
end

---How bones lie round feet at (x, y, z): top and low (yalms over the feet; low 0 when under hover), reach (out
---round the feet). nil without bones.
M.HOVER = 0.35;      -- yalms: a body whose low bones are under this stands on the ground; over it, it hovers
M.LOW_SHARE = 0.1;   -- low: where this share of the bones lie under (a hovering Wyvern's root bone is at the
                     -- ground, alone)
function M.extents(bones, x, y, z)
    if not bones or #bones < 4 then return nil; end
    local top, ups, dist = -1e9, {}, {};
    for _, b in ipairs(bones) do
        local up = z - b.h;
        if up > top then top = up; end
        ups[#ups + 1] = up;
        dist[#dist + 1] = math.sqrt((b.x - x) ^ 2 + (b.y - y) ^ 2);
    end
    table.sort(dist);
    table.sort(ups);
    local low = ups[math.max(1, math.ceil(#ups * M.LOW_SHARE))];
    return { top = top, low = low < M.HOVER and 0 or low,
        reach = dist[math.max(1, math.ceil(#dist * M.REACH_SHARE))] };
end

return M;
