--[[
* XIHQ - shapes drawn inside the game's own scene (bin\xihq_scene.dll, built from tools\scene): walls and terrain
* hide them as they hide the game's own. Each frame a module hands over triangles in the world (M.begin, M.batch,
* M.vert, M.commit); the DLL draws them in the next scene pass.
*
* Whenever it can't (the DLL missing or blocked, the game's scene draw not found or someone else's patch there,
* no scene draws arriving, a fault), M.usable() is false from then on in this load, why is logged once, and the
* modules draw over the screen as before. (The approach follows TargetRing's, Broguypal, BSD 3-Clause: see
* tools\scene\xihq_scene.cpp.)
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

M.sys = {
    load = function (path) return ffi.load(path); end,
    device = function ()
        local okD, d3d8 = pcall(require, 'd3d8');
        if not okD or not d3d8 or type(d3d8.get_device) ~= 'function' then return nil; end
        local ok, dev = pcall(d3d8.get_device);
        return ok and dev or nil;
    end,
    now = function () return os.clock(); end,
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
    if not okDef then return fail('ffi definitions failed'); end
    if not M.lib then
        local path = M.path();
        local ok, lib = pcall(M.sys.load, path);
        if not ok or lib == nil then
            M.sys.log('Scene drawing: %s not loaded (%s).', path, tostring(lib));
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

---Stops drawing (unload; the overlay chosen). The hook stays, calling nothing.
function M.stop()
    if M.lib then pcall(M.lib.xs_stop); end
    if M.state ~= 'failed' then M.state = 'off'; end
end

---Lets it start again after a failure (asked for by hand).
function M.reset()
    M.stop();
    M.state, M.reason = 'off', nil;
end

-- ---------------------------------------------------------------- a frame's triangles

---A colour for the DLL (Direct3D's ARGB) from 0-1 parts.
function M.argb(r, g, b, a)
    local function c(v) return math.max(0, math.min(255, math.floor(v * 255 + 0.5))); end
    return c(a) * 0x1000000 + c(r) * 0x10000 + c(g) * 0x100 + c(b);
end

function M.begin()
    if not verts then
        verts = ffi.new('xihq_scene_vert[?]', M.MAX_V);
        batches = ffi.new('xihq_scene_batch[?]', M.MAX_B);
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
    local p = verts[nv];
    p.x, p.y, p.z, p.c, p.u, p.v = x, y, z, c or 0xFFFFFFFF, u or 0, v or 0;
    nv = nv + 1;
    cur.count = cur.count + 1;
    return true;
end

---Hands the frame over (nothing handed: nothing drawn).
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
