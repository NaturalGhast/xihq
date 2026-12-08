--[[
* XIHQ - target markers: looking for where the game keeps a character's bones (research, reads only).
*
* /xihq targetmark bones: the target's model and what it points to, two deep (each place checked readable
* first, as the jump's bones probe does), searched for runs of points at a steady stride that lie round the
* target's feet (in the world) or round nothing (the model's own space). A skeleton's bones are such a run:
* its height range and width say how big the model really is, tail and wings included.
*
* The search runs a little each frame (M.BUDGET seconds), never all at once: it says when it starts and
* puts its result in the chat when done; the best runs go to the debug log.
--]]

local ffi = require('ffi');
local bit = require('bit');
local debug = require('lib.debug');
local okBeat, beat = pcall(require, 'lib.beat');   -- /xihq debug beat: the search's frames show there
if not okBeat then beat = nil; end

local M = {};

M.STRIDES = { 0x0C, 0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80 };
M.MIN_RUN = 6;             -- points in a row
M.MIN_SPAN = 0.2;          -- yalms of height a run must spread over (not one point copied)
M.NEAR_XY = 4.0;           -- yalms from the feet, across the ground
M.UP, M.DOWN = 6.0, 1.0;   -- yalms above and below the feet
M.LOCAL_XY, M.LOCAL_UP = 3.0, 6.0;
M.KEEP = 12;               -- candidates logged
M.BUDGET = 0.004;          -- seconds of searching a frame
M.LIMIT = 20;              -- seconds before a search gives up
M.FRAMES = 3000;           -- frames before it gives up, whatever the clock says

M.SPAN, M.FIRST, M.SECOND, M.PLACES = 0x800, 0x2000, 0x200, 600;   -- bytes per place; the model; pointers read

---The model and what it points to, two deep: { { addr, size, name }, ... }, each checked readable first.
---tick(): called often, to let the frame go on.
local function collect(actor, tick)
    local probe = require('modules.jump.probe');
    local places, seen = {}, {};
    local function u32(a) return tonumber(ffi.cast('const uint32_t*', a)[0]) % 0x100000000; end
    local function add(a, size, name)
        if #places >= M.PLACES or seen[a] or a % 4 ~= 0 or not probe.readable(a, size) then return false; end
        seen[a] = true;
        places[#places + 1] = { addr = a, size = size, name = name };
        return true;
    end
    if not add(actor, M.FIRST, 'model') then return places; end
    local first = {};
    for off = 0, M.FIRST - 4, 4 do
        if off % 0x100 == 0 then tick(); end
        local v = u32(actor + off);
        if v ~= actor and add(v, M.SPAN, ('[model+%X]'):format(off)) then first[#first + 1] = places[#places]; end
    end
    for _, pl in ipairs(first) do
        tick();
        for off = 0, M.SECOND - 4, 4 do add(u32(pl.addr + off), M.SPAN, ('[%s+%X]'):format(pl.name, off)); end
    end
    return places;
end

-- Seams (tests replace them).
M.sys = {
    ---Places to search: { { addr, size, name }, ... } (readable).
    places = function (actor, tick) return collect(actor, tick); end,
    ---n floats from a (a readable place), 0-based. NaN and infinity come back as 1e30: a NaN read straight into a
    ---table can turn into some other Lua value (true, nil) under LuaJIT, so the bits are looked at first.
    floats = function (a, n)
        local u = ffi.cast('const uint32_t*', a);
        local p = ffi.cast('const float*', a);
        local out = {};
        for i = 0, n - 1 do
            if bit.band(u[i], 0x7F800000) == 0x7F800000 then out[i] = 1e30; else out[i] = tonumber(p[i]); end
        end
        return out;
    end,
    now = function () return os.clock(); end,
    say = function (m) require('lib.safemode').say(m); end,
};

local function finite(v) return type(v) == 'number' and v == v and v > -1e6 and v < 1e6; end

---Runs of points (a, b, c) at a steady stride in floats f (0-based, n of them), each passing test; only their
---sums are kept: { start = byte offset, stride, count, moves (points unlike the one before), lo, hi (of b),
---far (the most of dist(a, c)) }. dist(a, c): how far a point is out across the ground.
function M.runs(f, n, test, dist)
    local hit = {};
    for i = 0, n - 3 do
        local a, b, c = f[i], f[i + 1], f[i + 2];
        hit[i] = finite(a) and finite(b) and finite(c) and test(a, b, c) or false;
    end
    local out = {};
    for _, stride in ipairs(M.STRIDES) do
        local step = stride / 4;
        for o = 0, step - 1 do
            local i, run, pa, pb, pc = o, nil, nil, nil, nil;
            local function close()
                if run and run.count >= M.MIN_RUN and run.moves >= M.MIN_RUN - 1 and run.hi - run.lo >= M.MIN_SPAN then
                    out[#out + 1] = run;
                end
                run = nil;
            end
            while i <= n - 3 do
                if hit[i] then
                    local a, b, c = f[i], f[i + 1], f[i + 2];
                    if not run then
                        run = { start = i * 4, stride = stride, count = 0, moves = 0, lo = b, hi = b, far = 0 };
                        pa, pb, pc = nil, nil, nil;
                    end
                    run.count = run.count + 1;
                    if pa and (a ~= pa or b ~= pb or c ~= pc) then run.moves = run.moves + 1; end
                    pa, pb, pc = a, b, c;
                    if b < run.lo then run.lo = b; end
                    if b > run.hi then run.hi = b; end
                    local d = dist(a, c);
                    if d > run.far then run.far = d; end
                else
                    close();
                end
                i = i + step;
            end
            close();
        end
    end
    return out;
end

local job;   -- the search under way: { co, t0, label }

local function search(actor, e, label)
    local slice = M.sys.now();
    local function tick()
        if M.sys.now() - slice >= M.BUDGET then coroutine.yield(); slice = M.sys.now(); end
    end
    local places = M.sys.places(actor, tick);
    if not places or #places == 0 then return 'the model is not readable.'; end
    local cands = {};
    for _, pl in ipairs(places) do
        tick();
        local n = math.floor(pl.size / 4);
        local okF, f = pcall(M.sys.floats, pl.addr, n);
        if okF and f then
            local world = M.runs(f, n, function (a, b, c)
                return math.abs(a - e.x) < M.NEAR_XY and math.abs(c - e.y) < M.NEAR_XY
                    and b < e.z + M.DOWN and b > e.z - M.UP;
            end, function (a, c) return math.sqrt((a - e.x) ^ 2 + (c - e.y) ^ 2); end);
            for _, r in ipairs(world) do
                r.space, r.place, r.up0, r.up1 = 'world', pl.name, e.z - r.hi, e.z - r.lo;
                cands[#cands + 1] = r;
            end
            local loc = M.runs(f, n, function (a, b, c)
                return math.abs(a) < M.LOCAL_XY and math.abs(c) < M.LOCAL_XY and b < M.DOWN and b > -M.LOCAL_UP;
            end, function (a, c) return math.sqrt(a * a + c * c); end);
            for _, r in ipairs(loc) do
                r.space, r.place, r.up0, r.up1 = 'model', pl.name, -r.hi, -r.lo;
                cands[#cands + 1] = r;
            end
        end
    end
    -- the best: the most points that differ, then the tallest
    table.sort(cands, function (p, q)
        if p.moves ~= q.moves then return p.moves > q.moves; end
        return (p.hi - p.lo) > (q.hi - q.lo);
    end);
    debug.log('targetmark bones: %s, %d places searched, %d runs', label, #places, #cands);
    for i = 1, math.min(M.KEEP, #cands) do
        local r = cands[i];
        debug.log('targetmark bones: %s %s+%X stride %X: %d points (%d moves), up %.2f..%.2f, out to %.2f',
            r.space, r.place, r.start, r.stride, r.count, r.moves, r.up0, r.up1, r.far);
    end
    if #cands == 0 then return ('no runs of points found (%d places).'):format(#places); end
    local best = {};
    for _, r in ipairs(cands) do best[r.space] = best[r.space] or r; end
    local function say(r)
        if not r then return 'none'; end
        return ('%s+%X stride %X, %d points (%d moves), up %.2f..%.2f, out to %.2f'):format(r.place, r.start,
            r.stride, r.count, r.moves, r.up0, r.up1, r.far);
    end
    return ('in the world %s; in the model %s; %d runs in the debug log.'):format(say(best.world), say(best.model), #cands);
end

---Start a search of the actor of entity e (x, y, z: its place). Returns the line for the chat now.
function M.start(actor, e, label)
    if job then return 'Target markers bones: a search is already running.'; end
    label = label or '?';
    job = { co = coroutine.create(search), t0 = M.sys.now(), label = label, first = true, actor = actor, e = e };
    return ('Target markers bones: searching %s, a little each frame.'):format(label);
end

---A little more of the search (each frame). Says the result when done.
function M.step()
    if not job then return; end
    local j = job;
    j.frames = (j.frames or 0) + 1;
    if M.sys.now() - j.t0 > M.LIMIT or j.frames > M.FRAMES then
        job = nil;
        M.sys.say(('Target markers bones: %s: gave up after %d seconds.'):format(j.label, M.LIMIT));
        return;
    end
    if beat then pcall(beat.mark, 'targetmark bones', j.frames); end
    local ok, res;
    if j.first then
        j.first = false;
        ok, res = coroutine.resume(j.co, j.actor, j.e, j.label);
    else
        ok, res = coroutine.resume(j.co);
    end
    if not ok then
        job = nil;
        debug.log('targetmark bones: %s', tostring(res));
        M.sys.say(('Target markers bones: %s: failed (%s).'):format(j.label, tostring(res)));
    elseif coroutine.status(j.co) == 'dead' then
        job = nil;
        M.sys.say(('Target markers bones: %s: %s'):format(j.label, tostring(res)));
    end
end

function M.busy() return job ~= nil; end
function M.cancel() job = nil; end

return M;
