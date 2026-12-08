--[[
* XIHQ - target markers: a character's bones, read where the game keeps them (research, reads only).
*
* From the game's own bone lookup (FFXiMain+0D4800 -> 02C3E0 -> 02C400 -> 02A750 -> 02A780): the skeleton is
* embedded in the model at +0x674; its first instance is [model+0x674+0x44] (= [model+0x6B8]); that keeps at
* +0x14 an array of 4x4 matrices, one a bone (bone n at n * 0x40). A bone's place is the matrix's last row.
*
* The model's box: 8 corners (x, h, y, w; 0x10 apart) at model+0x918, in the world (found by the bones search on
* people, avatars and mobs alike: heights right, the same mid-emote).
*
* /xihq targetmark bones: reads the box and the bones for the target (each place checked readable first, at most M.MAX bones,
* stopping at the first block that isn't a matrix), says how many there are and where they reach, and puts
* every bone's place in the debug log.
--]]

local ffi = require('ffi');
local bit = require('bit');
local debug = require('lib.debug');

local M = {};

M.SKELETON = 0x6B8;   -- [model+SKELETON]: the skeleton's first instance
M.MATRICES = 0x14;    -- [instance+MATRICES]: the bones' matrices
M.STRIDE = 0x40;
M.MAX = 256;          -- bones read at most
M.BOX = 0x918;        -- model+BOX: the box's 8 corners

-- Seams (tests replace them).
M.sys = {
    readable = function (a, n) return require('modules.jump.probe').readable(a, n); end,
    u32 = function (a) return tonumber(ffi.cast('const uint32_t*', a)[0]) % 0x100000000; end,
    ---16 floats from a (readable), 0-based; NaN and infinity as 1e30 (a NaN can turn into another Lua value).
    matrix = function (a)
        local u = ffi.cast('const uint32_t*', a);
        local p = ffi.cast('const float*', a);
        local m = {};
        for i = 0, 15 do
            if bit.band(u[i], 0x7F800000) == 0x7F800000 then m[i] = 1e30; else m[i] = tonumber(p[i]); end
        end
        return m;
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

---The bones of a model: list of { x, h, y } (as the matrices have them), or nil and why.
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
        local m = s.matrix(a);
        if not M.isMatrix(m) then break; end
        out[#out + 1] = { x = m[12], h = m[13], y = m[14] };
    end
    if #out == 0 then return nil, 'no matrices'; end
    return out;
end

---The model's box: 8 corners { x, h, y, w } as the model has them, or nil and why.
function M.box(actor)
    local s = M.sys;
    if not actor or actor == 0 or not s.readable(actor + M.BOX, 0x80) then return nil, 'no model'; end
    local m1, m2 = s.matrix(actor + M.BOX), s.matrix(actor + M.BOX + 0x40);
    local out = {};
    for i = 0, 7 do
        local m, k = i < 4 and m1 or m2, (i % 4) * 4;
        local c = { x = m[k], h = m[k + 1], y = m[k + 2], w = m[k + 3] };
        for _, v in pairs(c) do if type(v) ~= 'number' or math.abs(v) > 1e5 then return nil, 'not a box'; end end
        out[#out + 1] = c;
    end
    return out;
end

local function span(list, label, what)
    local lo = { x = 1e9, h = 1e9, y = 1e9 };
    local hi = { x = -1e9, h = -1e9, y = -1e9 };
    for i, b in ipairs(list) do
        for _, k in ipairs({ 'x', 'h', 'y' }) do
            if b[k] < lo[k] then lo[k] = b[k]; end
            if b[k] > hi[k] then hi[k] = b[k]; end
        end
        debug.log('targetmark bones: %s %s %d: %.3f %.3f %.3f%s', label, what, i - 1, b.x, b.h, b.y,
            b.w and (' w %.3f'):format(b.w) or '');
    end
    return ('x %.2f..%.2f, height %.2f..%.2f, y %.2f..%.2f'):format(lo.x, hi.x, lo.h, hi.h, lo.y, hi.y);
end

---The line for the chat (and every bone in the debug log). e: the entity (x, y; z = height).
function M.report(actor, e, label)
    label = label or '?';
    local okB, box, whyB = pcall(M.box, actor);
    local boxSaid = okB and box and span(box, label, 'corner') or tostring(okB and whyB or box);
    local okR, bones, why = pcall(M.read, actor);
    local bonesSaid;
    if not okR then bonesSaid = 'failed (' .. tostring(bones) .. ')';
    elseif not bones then bonesSaid = why;
    else bonesSaid = ('%d, %s'):format(#bones, span(bones, label, 'bone')); end
    local line = ('Target markers bones: %s stands at %.2f %.2f %.2f. Box: %s. Bones: %s.')
        :format(label, e.x, e.z, e.y, boxSaid, bonesSaid);
    debug.log('%s', line);
    return line;
end

return M;
