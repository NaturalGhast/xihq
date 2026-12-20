--[[
* XIHQ - shapes drawn inside the game's own scene (bin\xihq_scene.dll, built from tools\scene): walls and terrain
* hide them as they hide the game's own. Each frame a module hands over triangles in the world (M.begin, M.batch,
* M.vert, M.commit); the DLL draws them in the next scene pass.
*
* Whenever it can't (the DLL missing or blocked, the game's scene draw not found or someone else's patch there,
* no scene draws arriving, a fault), M.usable() is false from then on in this load, why is logged once, and the
* modules draw over the screen as before. (The approach follows TargetRing's, Broguypal, BSD 3-Clause: see
* tools\scene\xihq_scene.cpp.)
*
* It also asks the game's depth what it hides (M.occlude, M.occSeen): points handed over each frame are tested
* there at most twice a second (a lockable target locked: about 4 ms each time), and how much of each key's
* points was seen is kept for M.OCC_FRESH seconds. Unknown (nil) whenever it can't say: modules then decide as
* before. Once a minute while in use, the cost and the gaps between scene draws are logged.
--]]

local ffi = require('ffi');

local M = {
    state = 'off',     -- off | starting | on | failed
    reason = nil,      -- why it failed
    CHECK_EVERY = 1,   -- seconds between checks of how it goes
    NO_DRAWS = 2,      -- seconds started with no scene draw: failed
    MAX_V = 16384, MAX_B = 64,
    DEPTH = 1, ADD = 2, ANCHOR = 4,   -- batch flags: walls hide it; added light; round a model's live place
    BEHIND = 8,        -- drawn only where something is in front of it (a faint pass for what is hidden)
    depthOk = nil,     -- the game's depth buffer bound in its scene pass (read there every 30 draws; nil: not yet)
    onFail = nil,      -- function (reason): told once, when it fails
    OCC_MAX = 64,      -- probe points a frame
    OCC_FRESH = 0.75,  -- seconds a depth reading counts (one comes about every 0.5 s while points are handed over)
    OCC_LOG_EVERY = 60,
    occOff = nil,      -- why the depth can't be asked in this load (nil: it can)
    occ = {},          -- key -> { seen = 0-1, at = when read }
};

local okDef = pcall(ffi.cdef, [[
    typedef struct { float x, y, z; uint32_t c; float u, v; } xihq_scene_vert;
    typedef struct { uint32_t tex, actor, first, count, flags; float ax, ay, az; } xihq_scene_batch;
    typedef struct { int32_t hook; uint32_t calls, drawn, faults, skipped, tris, lastHr; float costAvgMs, costMaxMs;
        uint32_t zenable, depthBound, depthFormat, vpW, vpH, probed; } xihq_scene_stats;
    int xs_start(void* device);
    void xs_stop(void);
    int xs_submit(const xihq_scene_batch* b, int nb, const xihq_scene_vert* v, int nv);
    void xs_stats(xihq_scene_stats* out);
    int xs_status(char* buf, int len);
]]);
pcall(ffi.cdef, [[
    typedef struct { uint32_t key, actor; float ax, ay, az; float ox, oy, oz; } xihq_scene_probe;
    typedef struct { uint32_t key, state; } xihq_scene_seen;
    typedef struct { uint32_t on, locks, fails, failStep, lastHr; float lockAvgMs, lockMaxMs, gapLockMaxMs, gapMaxMs,
        gapAvgMs; uint32_t gaps; } xihq_scene_occstats;
    int xs_occlude(const xihq_scene_probe* p, int n);
    int xs_occluded(xihq_scene_seen* out, int max, uint32_t* serial);
    void xs_occstats(xihq_scene_occstats* out);
    int xs_occbpp(void);
]]);
pcall(ffi.cdef, [[ int xs_devcheck(void); ]]);

pcall(ffi.cdef, [[
    uint32_t GetLastError(void);
    uint32_t GetFileAttributesA(const char* path);
]]);

M.sys = {
    load = function (path) return ffi.load(path); end,
    ---Windows' last error (just after a failed load: why).
    lastError = function () return tonumber(ffi.C.GetLastError()) or 0; end,
    ---Whether a file is at path (nil: can't tell).
    exists = function (path) return ffi.C.GetFileAttributesA(path) ~= 0xFFFFFFFF; end,
    device = function ()
        local okD, d3d8 = pcall(require, 'd3d8');
        if not okD or not d3d8 or type(d3d8.get_device) ~= 'function' then return nil; end
        local ok, dev = pcall(d3d8.get_device);
        return ok and dev or nil;
    end,
    now = function () return os.clock(); end,
    patchesAllowed = function () return require('lib.safemode').patchesAllowed(); end,
    ---the add-on's own folder (…\addons\xihq\)
    dir = function ()
        local src = debug.getinfo(1, 'S').source or '';
        return (src:gsub('^@', ''):gsub('[^\\/]+[\\/][^\\/]+$', ''));
    end,
    log = function (fmt, ...) pcall(require('lib.safemode').log, fmt, ...); end,
};

function M.path() return M.sys.dir() .. 'bin\\xihq_scene.dll'; end

local verts, batches, nv, nb, cur;
local started, lastCheck, lastCalls, lastSeen = 0, 0, 0, 0;

local function text()
    if not M.lib then return ''; end
    local buf = ffi.new('char[256]');
    local ok = pcall(M.lib.xs_status, buf, 256);
    return ok and ffi.string(buf) or '';
end

function M.stats()
    if not M.lib then return nil; end
    local st = ffi.new('xihq_scene_stats');
    if not pcall(M.lib.xs_stats, st) then return nil; end
    return st;
end

local function fail(reason)
    if M.lib then pcall(M.lib.xs_stop); end
    M.state, M.reason = 'failed', reason;
    M.sys.log('Scene drawing off: %s.', reason);
    if M.onFail then pcall(M.onFail, reason); end
    return false, reason;
end

---Starts it (once a load: a failure stands until M.reset). true, or false and why.
function M.start()
    if M.state == 'on' or M.state == 'starting' then return true; end
    if M.state == 'failed' then return false, M.reason; end
    -- safe mode (/xihq patches off): the DLL patches the game's scene draw, so it never starts (review M5)
    local okP, allowed = pcall(M.sys.patchesAllowed);
    if not okP or allowed ~= true then return fail('patches off'); end
    if not okDef then return fail('ffi definitions failed'); end
    if not M.lib then
        local path = M.path();
        local ok, lib = pcall(M.sys.load, path);
        if not ok or lib == nil then
            local okE, code = pcall(M.sys.lastError);
            local okX, there = pcall(M.sys.exists, path);
            M.sys.log('Scene drawing: %s not loaded (%s; Windows error %s; the file %s).', path,
                tostring(lib):gsub('%s+$', ''), okE and tostring(code) or '?',
                not okX and 'unknown' or (there and 'is there' or 'is not there'));
            return fail('its DLL is missing or blocked');
        end
        M.lib = lib;   -- kept: LuaJIT frees it with the Lua state (its DllMain then unhooks)
    end
    local dev = M.sys.device();
    if dev == nil then return fail('no Direct3D device'); end
    local ok, r = pcall(M.lib.xs_start, ffi.cast('void*', dev));
    if not ok then return fail('start failed: ' .. tostring(r)); end
    if r ~= 1 then return fail(text() ~= '' and text() or ('start ' .. tostring(r))); end
    local now = M.sys.now();
    M.state, M.reason, M.depthOk = 'starting', nil, nil;
    started, lastCheck, lastCalls, lastSeen = now, now, 0, now;
    return true;
end

---Each frame (from d3d_present): whether it still draws. Once a second: its counts.
function M.check()
    if M.state ~= 'starting' and M.state ~= 'on' then return; end
    local now = M.sys.now();
    if now - lastCheck < M.CHECK_EVERY then return; end
    lastCheck = now;
    local st = M.stats();
    if not st then return fail('no counts'); end
    M.vpW, M.vpH = st.vpW, st.vpH;
    if st.hook ~= 1 then return fail(text() ~= '' and text() or ('hook ' .. tostring(st.hook))); end
    if st.faults > 0 then return fail('a fault while drawing'); end
    if st.calls > lastCalls then
        lastCalls, lastSeen = st.calls, now;
        if M.state == 'starting' and st.probed > 0 then M.state = 'on'; end
        -- drawn in, but the depth never read: an older DLL still loaded in the game (a reload keeps it)
        if M.state == 'starting' and now - started > M.NO_DRAWS then return fail('its DLL is out of date: restart the game'); end
        -- no depth buffer in the scene pass (a load screen, a zone change): drawn over the screen meanwhile
        local ok = st.probed > 0 and st.depthBound == 1;
        if M.state == 'on' and ok ~= M.depthOk then
            M.depthOk = ok;
            M.sys.log('Scene drawing %s: %s; depth %s (format %d), %dx%d.', ok and 'on' or 'paused', text(),
                ok and 'bound' or 'not bound', st.depthFormat, st.vpW, st.vpH);
        end
    elseif now - lastSeen > M.NO_DRAWS then
        return fail('no scene draws');
    end
end

function M.usable() return M.state == 'on' and M.depthOk == true; end

-- ---------------------------------------------------------------- what the depth hides

M.OCC_STEPS = { [2] = 'making its target', [4] = 'pointing drawing at it', [6] = 'locking it', [7] = 'a fault',
    [8] = 'multisampled depth', [9] = "putting the game's target back" };
local occSerial, occLogAt, occProbes, occOut, occSer = nil, nil, nil, nil, nil;

local function occFn(name)
    local ok, f = pcall(function () return M.lib[name]; end);
    return ok and f or nil;
end

local function occStats()
    local f = occFn('xs_occstats');
    if not f then return nil; end
    local st = ffi.new('xihq_scene_occstats');
    if not pcall(f, st) then return nil; end
    return st;
end

local function occStop(why)
    if M.occOff then return; end
    M.occOff = why;
    M.occ = {};
    M.sys.log('Balloon depth off: %s. Balloons are hidden by the zone mesh instead.', why);
end

-- The DLL reads the depth through a lockable target as big as the game's depth buffer, in the game's own memory:
-- at 4096 x 4096 32 MB (16-bit; xs_occbpp says), 64 MB from a DLL before that or where 16-bit isn't taken. It is made when points are first handed over and let go 10 s (OCC_HELD) after the last.
-- So lib/memwatch is asked before it is made, and while the game is low on memory none are handed over (it goes);
-- meanwhile balloons are hidden by the mesh as before. Asked again OCC_RETRY seconds after a refusal.
M.OCC_HELD = 10;
M.OCC_RETRY = 10;
M.mem = function () return require('lib.memwatch'); end
local occHandedAt, occWaitUntil;

---Bytes a pixel the depth's target takes: the DLL's word (xs_occbpp), else 4 (a DLL from before it).
function M.occBpp()
    local f = occFn('xs_occbpp');
    if not f then return 4; end
    local ok, n = pcall(f);
    n = ok and tonumber(n) or nil;
    return (n == 2 or n == 4) and n or 4;
end

---KB the depth's target takes (its width x height, from the scene pass's viewport, x M.occBpp()), or nil when not
---known.
function M.occCost()
    local w, h = tonumber(M.vpW) or 0, tonumber(M.vpH) or 0;
    if w <= 0 or h <= 0 then return nil; end
    return w * h * M.occBpp() / 1024;
end

-- Whether points may be handed over now (the target there already, or room for it).
local function occRoom(n)
    local now = M.sys.now();
    local okM, mw = pcall(M.mem);
    if not okM or not mw then return true; end
    local held = occHandedAt ~= nil and now - occHandedAt < M.OCC_HELD;
    if held then
        if n > 0 and mw.level() == 'low' then occHandedAt, occWaitUntil = nil, now + M.OCC_RETRY; return false; end
        return true;
    end
    if n == 0 then return true; end
    if occWaitUntil and now < occWaitUntil then return false; end
    local kb = M.occCost();
    if kb and not mw.room(kb, 'the balloon depth') then occWaitUntil = now + M.OCC_RETRY; return false; end
    occWaitUntil = nil;
    return true;
end

---This frame's probe points: list of { key, actor, ax, ay, az (a model's place, Direct3D's order: x, height,
---north), ox, oy, oz (the point, from there) }. False when the depth can't be asked.
function M.occlude(list)
    if M.occOff or not M.usable() or not M.lib then return false; end
    if not occRoom(math.min(#list, M.OCC_MAX)) then return false; end
    local occ, seen = occFn('xs_occlude'), occFn('xs_occluded');
    if not occ or not seen then occStop('the DLL loaded is older (restart the game)'); return false; end
    local n = math.min(#list, M.OCC_MAX);
    occProbes = occProbes or ffi.new('xihq_scene_probe[?]', M.OCC_MAX);
    for i = 1, n do
        local q, p = occProbes[i - 1], list[i];
        q.key, q.actor = p.key, p.actor or 0;
        q.ax, q.ay, q.az, q.ox, q.oy, q.oz = p.ax, p.ay, p.az, p.ox, p.oy, p.oz;
    end
    local ok, r = pcall(occ, occProbes, n);
    if not ok then occStop('a call failed'); return false; end
    if n > 0 and r >= 0 then occHandedAt = M.sys.now(); end
    if r < 0 then
        local st = occStats();
        occStop(st and ((M.OCC_STEPS[st.failStep] or ('step ' .. st.failStep)) .. (' (hr %08X)'):format(st.lastHr))
            or 'it failed');
        return false;
    end
    -- a new reading: how much of each key's points on the screen were seen
    occOut = occOut or ffi.new('xihq_scene_seen[?]', M.OCC_MAX);
    occSer = occSer or ffi.new('uint32_t[1]');
    local okR, m = pcall(seen, occOut, M.OCC_MAX, occSer);
    if okR and occSer[0] ~= occSerial then
        occSerial = occSer[0];
        local now, sum, cnt = M.sys.now(), {}, {};
        for i = 0, m - 1 do
            local k, st = occOut[i].key, occOut[i].state;
            if st > 0 then
                sum[k], cnt[k] = (sum[k] or 0) + (st == 2 and 1 or 0), (cnt[k] or 0) + 1;
            end
        end
        for k, c in pairs(cnt) do M.occ[k] = { seen = sum[k] / c, at = now }; end
    end
    M.occLog();
    return true;
end

---How much of key's points the depth saw (0-1), from a reading under M.OCC_FRESH seconds old; nil: not known.
function M.occSeen(key)
    if M.occOff then return nil; end
    local r = M.occ[key];
    if not r or M.sys.now() - r.at > M.OCC_FRESH then return nil; end
    return r.seen;
end

---Once a minute while in use: its cost, and the gaps between the game's scene draws with and without a lock.
function M.occLog()
    local now = M.sys.now();
    if not occLogAt then occLogAt = now; return; end
    if now - occLogAt < M.OCC_LOG_EVERY then return; end
    occLogAt = now;
    local st = occStats();
    if not st or st.locks == 0 then return; end
    M.sys.log('Balloon depth: %d locks, %.2f ms avg %.2f max; the longest gap between scene draws %.1f ms after a lock, %.1f ms otherwise (avg %.1f).',
        st.locks, st.lockAvgMs, st.lockMaxMs, st.gapLockMaxMs, st.gapMaxMs, st.gapAvgMs);
end

---Each frame (d3d_present, whatever draws): the depth's target let go while the device is lost (a lock screen, a
---fullscreen Alt+Tab), so the game's Reset isn't blocked by it (it is made again after). A DLL from before it: nothing.
function M.devcheck()
    if not M.lib then return false; end
    local f = occFn('xs_devcheck');
    if not f then return false; end
    local ok, r = pcall(f);
    if ok and r == 1 then
        M.sys.log('Balloon depth: the device was lost; its target let go for the game\'s reset.');
        return true;
    end
    return false;
end

---Stops drawing (unload; the overlay chosen). The hook stays, calling nothing.
function M.stop()
    if M.lib then pcall(M.lib.xs_stop); end
    if M.state ~= 'failed' then M.state = 'off'; end
end

---Lets it start again after a failure (asked for by hand).
function M.reset()
    M.stop();
    M.state, M.reason = 'off', nil;
    M.occOff, M.occ, occSerial = nil, {}, nil;
end

-- ---------------------------------------------------------------- a frame's triangles

---A colour for the DLL (Direct3D's ARGB) from 0-1 parts.
local function byte(v) return math.max(0, math.min(255, math.floor(v * 255 + 0.5))); end
function M.argb(r, g, b, a)
    return byte(a) * 0x1000000 + byte(r) * 0x10000 + byte(g) * 0x100 + byte(b);
end

-- The points written straight into the array as floats and whole numbers (six to a point, as the struct lays
-- them out): verts[i] made a reference to the struct each point, 24 bytes (~21 KB a ring, ~60 KB a frame).
local vf, vu;
function M.begin()
    if not verts then
        verts = ffi.new('xihq_scene_vert[?]', M.MAX_V);
        batches = ffi.new('xihq_scene_batch[?]', M.MAX_B);
        if ffi.sizeof('xihq_scene_vert') == 24 and ffi.offsetof('xihq_scene_vert', 'c') == 12
            and ffi.offsetof('xihq_scene_vert', 'v') == 20 then
            vf, vu = ffi.cast('float*', verts), ffi.cast('uint32_t*', verts);
        end
    end
    nv, nb, cur = 0, 0, nil;
end

---A run of triangles with one texture (its pointer, or nil) and flags (M.DEPTH, M.ADD, M.ANCHOR). Anchored:
---actor is its model and (ax, ay, az) where it stands now, in the game's order (east, height, north), and the
---points that follow are round it. false when full.
function M.batch(tex, flags, actor, ax, ay, az)
    if not verts then M.begin(); end
    if nb >= M.MAX_B then cur = nil; return false; end
    local b = batches[nb];
    b.tex, b.actor, b.first, b.count, b.flags = tex or 0, actor or 0, nv, 0, flags or 0;
    b.ax, b.ay, b.az = ax or 0, ay or 0, az or 0;
    nb, cur = nb + 1, b;
    return true;
end

---A point (three to a triangle): x, y, z in the game's order (round the anchor when anchored), colour (M.argb),
---texture place.
function M.vert(x, y, z, c, u, v)
    if not cur or nv >= M.MAX_V then return false; end
    if vf then
        local o = nv * 6;
        vf[o], vf[o + 1], vf[o + 2], vu[o + 3], vf[o + 4], vf[o + 5] = x, y, z, c or 0xFFFFFFFF, u or 0, v or 0;
    else
        local p = verts[nv];
        p.x, p.y, p.z, p.c, p.u, p.v = x, y, z, c or 0xFFFFFFFF, u or 0, v or 0;
    end
    nv = nv + 1;
    cur.count = cur.count + 1;
    return true;
end

---Hands the frame over (nothing handed: nothing drawn).
---Nothing handed over from now: the DLL draws a hand-over in the scene passes after it, and through a zone change
---(no scene draws while it loads) the last one would wait, its textures' pointers with it, for the first draws in the
---new zone, by which time lib/memwatch's shed may have let those textures go. So a zone change clears it.
function M.clear()
    if not M.lib or (M.state ~= 'on' and M.state ~= 'starting') then return 0; end
    pcall(M.lib.xs_submit, nil, 0, nil, 0);
    return 0;
end

do
    local okM, mw = pcall(require, 'lib.memwatch');
    if okM and mw and mw.shedders then
        mw.shedders.scene = function (why) if why == 'zone' then return M.clear(); end return 0; end
    end
end

function M.commit()
    if M.state ~= 'on' and M.state ~= 'starting' then return; end
    if not verts then M.begin(); end
    for i = 0, nb - 1 do
        local b = batches[i];
        b.count = b.count - b.count % 3;
    end
    pcall(M.lib.xs_submit, batches, nb, verts, nv);
end

---How many batches and points are in hand (for tests).
function M.counts() return nb or 0, nv or 0; end

return M;
