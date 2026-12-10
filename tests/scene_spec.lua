-- lib.scene: shapes drawn in the game's scene by bin\xihq_scene.dll; on any trouble, off (the overlay draws).
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function ok(v, what) if not v then error(what or 'expected true', 2); end end
local function eq(a, b, what) if a ~= b then error(('%s: expected %s, got %s'):format(what or 'value', tostring(b), tostring(a)), 2); end end

local ffi = require('ffi');
local S = require('lib.scene');

-- a fake DLL: counts what it is given
local t, lib, logs, told;
local function fresh(startCode)
    t, logs, told = 100, {}, {};
    lib = { code = startCode or 1, calls = 0, faults = 0, hook = nil, submitted = nil, stopped = 0 };
    lib.xs_start = function (dev) return lib.code; end
    lib.xs_stop = function () lib.stopped = lib.stopped + 1; end
    lib.xs_status = function (buf, n) ffi.copy(buf, 'draw_scene at 1234 hooked'); return 25; end
    lib.xs_stats = function (st)
        st.hook = lib.hook or (lib.code == 1 and 1 or lib.code);
        st.calls, st.faults, st.vpW, st.vpH = lib.calls, lib.faults, 2048, 2048;
        st.depthBound, st.depthFormat = lib.depth == false and 0 or 1, lib.depth == false and 0 or 75;
        st.probed = (lib.calls > 0 and not lib.oldDll) and 1 or 0;
    end
    lib.xs_submit = function (b, nb, v, nv)
        local got = { nb = nb, nv = nv, batches = {} };
        for i = 0, nb - 1 do
            got.batches[i + 1] = { first = b[i].first, count = b[i].count, flags = b[i].flags, tex = b[i].tex,
                actor = b[i].actor, ax = b[i].ax };
        end
        got.v0 = nv > 0 and { v[0].x, v[0].y, v[0].z, v[0].c, v[0].u, v[0].v } or nil;
        lib.submitted = got;
        return nb;
    end
    S.lib = nil;
    S.state, S.reason = 'off', nil;
    S.onFail = function (r) told[#told + 1] = r; end
    S.sys.load = function () return lib; end
    S.sys.device = function () return ffi.cast('void*', 0x1000); end
    S.sys.now = function () return t; end
    S.sys.log = function (fmt, ...) logs[#logs + 1] = fmt:format(...); end
end

test('started, it is usable once the first scene draw is seen', function ()
    fresh();
    ok(S.start(), 'start');
    eq(S.state, 'starting');
    ok(not S.usable(), 'not before a draw');
    lib.calls = 3; t = t + 1.1;
    S.check();
    ok(S.usable(), 'on');
    ok(logs[1]:find('Scene drawing on') and logs[1]:find('bound (format 75)', 1, true) and logs[1]:find('2048x2048'), logs[1]);
end);

test('an older DLL still loaded (the depth never read): failed, restart the game', function ()
    fresh();
    lib.oldDll = true;
    S.start();
    lib.calls = 3; t = t + 1.1; S.check();
    eq(S.state, 'starting', 'not yet');
    for i = 2, 3 do lib.calls = 3 * i; t = t + 1.1; S.check(); end
    eq(S.state, 'failed');
    ok(tostring(S.reason):find('restart the game', 1, true), tostring(S.reason));
end);

test('no depth buffer in the scene pass (a load screen): over the screen meanwhile, back when it is', function ()
    fresh();
    S.start();
    lib.calls, lib.depth = 3, false;
    t = t + 1.1; S.check();
    ok(not S.usable(), 'no depth: not usable');
    eq(S.state, 'on', 'not a failure');
    lib.calls, lib.depth = 6, true;
    t = t + 1.1; S.check();
    ok(S.usable(), 'depth back');
    ok(logs[#logs]:find('Scene drawing on', 1, true), logs[#logs]);
    lib.calls, lib.depth = 9, false;
    t = t + 1.1; S.check();
    ok(not S.usable() and logs[#logs]:find('paused', 1, true), logs[#logs]);
end);

test('the DLL missing or blocked: off, why told once', function ()
    fresh();
    S.sys.load = function () error('cannot load module'); end
    local good, why = S.start();
    ok(not good and why:find('missing or blocked'), tostring(why));
    ok(logs[1]:find('not loaded', 1, true), 'the details in the log: ' .. tostring(logs[1]));
    eq(S.state, 'failed');
    eq(#told, 1);
    ok(not S.start(), 'stays off');
    eq(#told, 1, 'told once');
end);

test("the game's scene draw not found, or someone else's patch there: off", function ()
    fresh(-3);
    lib.xs_status = function (buf) ffi.copy(buf, 'draw_scene not found (this game build differs)'); return 0; end
    local good, why = S.start();
    ok(not good and why:find('not found'), tostring(why));
    eq(#told, 1);
end);

test('no scene draws for a while, or a fault: off', function ()
    fresh();
    S.start();
    lib.calls = 1; t = t + 1.1; S.check();
    ok(S.usable());
    t = t + 1.1; S.check();   -- (1.1 s without: still on)
    ok(S.usable(), 'a moment without');
    t = t + 1.1; S.check();
    ok(not S.usable() and S.reason == 'no scene draws', tostring(S.reason));
    ok(lib.stopped > 0, 'stopped');

    fresh();
    S.start();
    lib.calls = 5; lib.faults = 1; t = t + 1.1; S.check();
    ok(not S.usable() and S.reason:find('fault'), tostring(S.reason));
    -- reset by hand: tries again
    S.reset();
    lib.faults = 0;
    ok(S.start(), 'again');
end);

test('a frame: batches and points handed over whole triangles, colours as Direct3D has them', function ()
    fresh();
    S.start();
    S.begin();
    ok(S.batch(nil, S.DEPTH + S.ANCHOR, 0x5000, 1.5, 2, 3));
    for k = 1, 7 do S.vert(k, 0, 0, S.argb(1, 0.5, 0, 1), 0.25, 0.75); end   -- 7: the last one dropped
    ok(S.batch(0x7000, S.DEPTH + S.ADD));
    for k = 1, 3 do S.vert(k, 0, 0); end
    S.commit();
    local got = lib.submitted;
    eq(got.nb, 2);
    eq(got.batches[1].count, 6, 'whole triangles');
    eq(got.batches[1].flags, 5);
    eq(got.batches[1].actor, 0x5000);
    eq(got.batches[1].ax, 1.5);
    eq(got.batches[2].first, 7);
    eq(got.batches[2].tex, 0x7000);
    eq(got.v0[4], 0xFFFF8000, 'ARGB');
    eq(got.v0[5], 0.25);
    -- nothing handed over while off
    S.stop();
    lib.submitted = nil;
    S.begin(); S.batch(nil, 1); S.vert(0, 0, 0); S.commit();
    ok(lib.submitted == nil, 'not while off');
end);

test('full: further batches and points are refused, not overrun', function ()
    fresh();
    S.start();
    S.begin();
    for k = 1, S.MAX_B do ok(S.batch(nil, 0)); end
    ok(not S.batch(nil, 0), 'batches full');
    ok(not S.vert(0, 0, 0), 'no batch to add to');
end);

-- ---------------------------------------------------------------- what the depth hides (balloons)

local function onWithDepth(opts)
    fresh();
    S.reset();
    opts = opts or {};
    lib.serial, lib.res, lib.given = 0, {}, nil;
    if not opts.old then
        lib.xs_occlude = function (p, n)
            if lib.occFail then return -1; end
            lib.given = {};
            for i = 0, n - 1 do lib.given[i + 1] = { key = p[i].key, actor = p[i].actor, ax = p[i].ax, oy = p[i].oy }; end
            return n;
        end
        lib.xs_occluded = function (out, max, serial)
            for i, r in ipairs(lib.res) do out[i - 1].key, out[i - 1].state = r[1], r[2]; end
            serial[0] = lib.serial;
            return #lib.res;
        end
        lib.xs_occstats = function (st)
            st.on, st.locks, st.failStep, st.lastHr = lib.occFail and 0 or 1, lib.locks or 0, lib.occFail and 6 or 0, 0;
            st.lockAvgMs, st.lockMaxMs, st.gapLockMaxMs, st.gapMaxMs, st.gapAvgMs = 4.0, 4.8, 21.5, 17.0, 16.7;
        end
    end
    S.start();
    lib.calls = 3; t = t + 1.1; S.check();
    ok(S.usable(), 'on');
end

local function probe(key) return { key = key, actor = 0x5000 + key, ax = 1, ay = 2, az = 3, ox = 0, oy = -2.4, oz = 0 }; end

test('the depth asked: points handed over; a new reading gives each key the share of its points seen', function ()
    onWithDepth();
    ok(S.occlude({ probe(7), probe(7), probe(9) }), 'asked');
    eq(#lib.given, 3);
    ok(lib.given[1].key == 7 and lib.given[1].actor == 0x5007 and lib.given[1].ax == 1, 'key, model, place');
    eq(S.occSeen(7), nil, 'no reading yet');
    lib.serial, lib.res = 1, { { 7, 2 }, { 7, 1 }, { 9, 1 }, { 11, 0 } };
    S.occlude({ probe(7) });
    eq(S.occSeen(7), 0.5, 'half of 7 seen');
    eq(S.occSeen(9), 0, '9 hidden');
    eq(S.occSeen(11), nil, 'off the screen: not known');
    t = t + S.OCC_FRESH + 0.01;
    eq(S.occSeen(7), nil, 'too old: not known');
end);

test('the same reading is not taken again (its time kept)', function ()
    onWithDepth();
    lib.serial, lib.res = 1, { { 7, 2 } };
    S.occlude({ probe(7) });
    t = t + 0.5;
    S.occlude({ probe(7) });   -- (no new reading)
    t = t + 0.3;
    eq(S.occSeen(7), nil, 'its reading is 0.8 s old');
end);

test('an older DLL, a failure, no depth now, scene drawing off: not known (the mesh decides), said once', function ()
    onWithDepth({ old = true });
    eq(S.occlude({ probe(7) }), false);
    ok(logs[#logs]:find('older (restart the game)', 1, true), logs[#logs]);
    local n = #logs;
    S.occlude({ probe(7) });
    eq(#logs, n, 'said once');
    onWithDepth();
    lib.occFail = true;
    eq(S.occlude({ probe(7) }), false);
    ok(logs[#logs]:find('Balloon depth off: locking it', 1, true), logs[#logs]);
    eq(S.occSeen(7), nil);
    onWithDepth();
    lib.calls, lib.depth = 6, false; t = t + 1.1; S.check();
    eq(S.occlude({ probe(7) }), false, 'no depth now');
    onWithDepth();
    S.stop();
    eq(S.occlude({ probe(7) }), false, 'off');
end);

test('once a minute while in use: the cost and the gaps between scene draws', function ()
    onWithDepth();
    lib.locks = 0;
    S.occlude({ probe(7) });
    t = t + 61; S.occlude({ probe(7) });
    local n = #logs;
    lib.locks = 110;
    t = t + 61; S.occlude({ probe(7) });
    eq(#logs, n + 1);
    ok(logs[#logs]:find('110 locks, 4.00 ms avg 4.80 max', 1, true) and logs[#logs]:find('21.5 ms after a lock, 17.0 ms otherwise', 1, true), logs[#logs]);
end);

test("after /xihq update, 0.9.3's DLL still loaded (no depth exports; ffi throws on them): markers on, balloons on the mesh, one line", function ()
    onWithDepth({ old = true });
    -- as ffi.load's library: a missing symbol is an error, not nil
    local real = lib;
    S.lib = setmetatable({}, { __index = function (_, k)
        if k == 'xs_occlude' or k == 'xs_occluded' or k == 'xs_occstats' then error('cannot resolve symbol ' .. k); end
        return real[k];
    end });
    local n = #logs;
    for _ = 1, 300 do
        eq(S.occlude({ probe(7) }), false);
        eq(S.occSeen(7), nil);
        t = t + 0.25;
    end
    lib.calls = lib.calls + 30; S.check();
    ok(S.usable(), 'markers still drawn in the scene');
    eq(S.state, 'on');
    eq(#logs, n + 1, 'one line');
    ok(logs[#logs]:find('Balloon depth off: the DLL loaded is older (restart the game)', 1, true), logs[#logs]);
    local B = require('modules.ui.balloonscene');
    local saved = B.sys.scene;
    B.sys.scene = function () return S; end
    B.sys.actor = function () return 0; end
    B.sys.camera = function () return nil; end
    B.want({ index = 7 }, 0, 0, 0, 2);
    eq(B.flush(), false);
    eq(B.hidden({ index = 7 }), nil, 'balloons: the mesh decides');
    B.sys.scene = saved;
end);

test("the DLL not loaded: Windows' error and whether the file is there, logged", function ()
    fresh();
    S.reset();
    S.sys.load = function () error("cannot load module 'x.dll': The specified module could not be found.\n"); end
    local le, ex = S.sys.lastError, S.sys.exists;
    S.sys.lastError = function () return 126; end
    S.sys.exists = function () return true; end
    eq(S.start(), false);
    local line;
    for _, l in ipairs(logs) do if l:find('not loaded', 1, true) then line = l; end end
    ok(line and line:find('Windows error 126; the file is there).', 1, true) and not line:find('\n', 1, true), tostring(line));
    S.sys.lastError, S.sys.exists = le, ex;
end);

return results;
