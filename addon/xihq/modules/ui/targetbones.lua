--[[
* XIHQ - target markers: a character's bones, read where the game keeps them (research, reads only).
*
* The bones: lib.bones (where the game keeps them).
*
* The model's box: 8 corners (x, h, y, w; 0x10 apart) at model+0x918, in the world (found by the bones search on
* people, avatars and mobs alike: heights right, the same mid-emote).
*
* /xihq targetmark bones: reads the box and the bones for the target (each place checked readable first, at most M.MAX bones,
* stopping at the first block that isn't a matrix), says how many there are and where they reach, and puts
* every bone's place in the debug log.
--]]

local debug = require('lib.debug');
local Bones = require('lib.bones');

local M = {};

M.BOX = 0x918;        -- model+BOX: the box's 8 corners
M.sys = Bones.sys;    -- (the same seams: tests replace them)
M.read, M.isMatrix = Bones.read, Bones.isMatrix;
M.MAX = Bones.MAX;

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
