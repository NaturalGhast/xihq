--[[
* XIHQ - target markers: looking for where the game keeps a character's bones (research, reads only).
*
* /xihq targetmark bones: the target's model and what it points to, two deep (each place checked readable
* first, as the jump's bones probe does), searched for runs of points at a steady stride that lie round the
* target's feet (in the world) or round nothing (the model's own space). A skeleton's bones are such a run:
* its height range and width say how big the model really is, tail and wings included. The best runs go to
* the debug log; the chat gets a line.
--]]

local ffi = require('ffi');
local debug = require('lib.debug');

local M = {};

M.STRIDES = { 0x0C, 0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80 };
M.MIN_RUN = 6;        -- points in a row
M.NEAR_XY = 4.0;      -- yalms from the feet, across the ground
M.UP, M.DOWN = 6.0, 1.0;   -- yalms above and below the feet
M.LOCAL_XY, M.LOCAL_UP = 3.0, 6.0;
M.KEEP = 12;          -- candidates logged

-- Seams (tests replace them).
M.sys = {
    ---Places to search: { { addr, size, name }, ... } (readable).
    places = function (actor) return require('modules.jump.probe').bonePlaces(actor); end,
    ---n floats from a (a readable place).
    floats = function (a, n)
        local p = ffi.cast('const float*', a);
        local out = {};
        for i = 0, n - 1 do out[i] = p[i]; end
        return out;
    end,
};

local function finite(v) return v == v and v > -1e6 and v < 1e6; end

---Runs of points (x, height, y) at a steady stride in floats f (0-based, n of them), each passing test.
---Returns { { start = byte offset, stride, count, pts = { {x, h, y}, ... } }, ... }.
function M.runs(f, n, test)
    local hit = {};
    for i = 0, n - 3 do
        local a, b, c = f[i], f[i + 1], f[i + 2];
        hit[i] = finite(a) and finite(b) and finite(c) and test(a, b, c) or false;
    end
    local out = {};
    for _, stride in ipairs(M.STRIDES) do
        local step = stride / 4;
        for o = 0, step - 1 do
            local i, run = o, nil;
            while i <= n - 3 do
                if hit[i] then
                    run = run or { start = i * 4, stride = stride, count = 0, pts = {} };
                    run.count = run.count + 1;
                    run.pts[#run.pts + 1] = { f[i], f[i + 1], f[i + 2] };
                else
                    if run and run.count >= M.MIN_RUN then out[#out + 1] = run; end
                    run = nil;
                end
                i = i + step;
            end
            if run and run.count >= M.MIN_RUN then out[#out + 1] = run; end
        end
    end
    return out;
end

---How a run's points spread: distinct points, height range, widest across.
local function spread(run, ox, oz, oy)
    local seen, distinct = {}, 0;
    local lo, hi, wide = math.huge, -math.huge, 0;
    for _, p in ipairs(run.pts) do
        local k = ('%.3f,%.3f,%.3f'):format(p[1], p[2], p[3]);
        if not seen[k] then seen[k] = true; distinct = distinct + 1; end
        local up = oz - p[2];   -- height is negative up
        lo, hi = math.min(lo, up), math.max(hi, up);
        wide = math.max(wide, math.sqrt((p[1] - ox) ^ 2 + (p[3] - oy) ^ 2));
    end
    return distinct, lo, hi, wide;
end

---Search the actor of entity e (x, y, z: its place). Returns the line for the chat; logs the candidates.
function M.scan(actor, e, label)
    local okP, places = pcall(M.sys.places, actor);
    if not okP or not places or #places == 0 then return 'Target markers bones: the model is not readable.'; end
    local cands = {};
    for _, pl in ipairs(places) do
        local n = math.floor(pl.size / 4);
        local okF, f = pcall(M.sys.floats, pl.addr, n);
        if okF and f then
            local world = M.runs(f, n, function (a, b, c)
                return math.abs(a - e.x) < M.NEAR_XY and math.abs(c - e.y) < M.NEAR_XY
                    and b < e.z + M.DOWN and b > e.z - M.UP;
            end);
            for _, r in ipairs(world) do r.space = 'world'; r.place = pl.name; cands[#cands + 1] = r; end
            local loc = M.runs(f, n, function (a, b, c)
                return math.abs(a) < M.LOCAL_XY and math.abs(c) < M.LOCAL_XY and b < M.DOWN and b > -M.LOCAL_UP
                    and (math.abs(a) + math.abs(b) + math.abs(c)) > 0.02;
            end);
            for _, r in ipairs(loc) do r.space = 'model'; r.place = pl.name; cands[#cands + 1] = r; end
        end
    end
    -- the best: most distinct points, then the tallest spread
    for _, r in ipairs(cands) do
        local ox, oz, oy = 0, 0, 0;
        if r.space == 'world' then ox, oz, oy = e.x, e.z, e.y; end
        r.distinct, r.lo, r.hi, r.wide = spread(r, ox, oz, oy);
    end
    table.sort(cands, function (p, q)
        if p.distinct ~= q.distinct then return p.distinct > q.distinct; end
        return (p.hi - p.lo) > (q.hi - q.lo);
    end);
    debug.log('targetmark bones: %s, %d places searched, %d runs', label or '?', #places, #cands);
    for i = 1, math.min(M.KEEP, #cands) do
        local r = cands[i];
        debug.log('targetmark bones: %s %s+%X stride %X: %d points (%d distinct), up %.2f..%.2f, out to %.2f',
            r.space, r.place, r.start, r.stride, r.count, r.distinct, r.lo, r.hi, r.wide);
    end
    local best = {};
    for _, r in ipairs(cands) do best[r.space] = best[r.space] or r; end
    local function say(r)
        if not r then return 'none'; end
        return ('%s+%X stride %X, %d points (%d distinct), up %.2f..%.2f, out to %.2f'):format(r.place, r.start,
            r.stride, r.count, r.distinct, r.lo, r.hi, r.wide);
    end
    if #cands == 0 then return ('Target markers bones: %s: no runs of points found (%d places).'):format(label or '?', #places); end
    return ('Target markers bones: %s: in the world %s; in the model %s; %d runs in the debug log.')
        :format(label or '?', say(best.world), say(best.model), #cands);
end

return M;
