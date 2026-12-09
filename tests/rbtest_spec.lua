-- modules/testdrive/rbtest: the readback test (step 0 of balloons hidden by the scene), with a fake DLL.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function ok(v, what) if not v then error(what or 'expected true', 2); end end
local function eq(a, b, what) if a ~= b then error(('%s: expected %s, got %s'):format(what or 'value', tostring(b), tostring(a)), 2); end end

local ffi = require('ffi');
package.loaded['modules.targeting.init'] = { camera = function ()
    return { view = { _11 = 1, _21 = 0, _31 = 0, _12 = 0, _22 = 1, _32 = 0, _13 = 0, _23 = 0, _33 = 1, _41 = 0, _42 = 0, _43 = 0 } };
end };
package.loaded['lib.safemode'] = { log = function () end };
local R = require('modules.testdrive.rbtest');
-- the camera looks along -z (as the game's): a point is on the screen only in front of it
R.project = function (cam, x, h, y) if y < 0 then return 100, 100, 1; end return nil; end
local said = {};
R.say = function (m) said[#said + 1] = m; end
_G.AshitaCore = _G.AshitaCore or { GetInstallPath = function () return os.getenv('TEMP') .. string.char(92); end };

local T = {
    sys = { me = function () return 1; end, entity = function () return { x = 10, y = 20, z = -5 }; end },
    height = function () return 2; end,
    eye = function () return 0, -10, 0; end,   -- (x, height, y)
};

local function fakeLib(old, fail)
    local L = { calls = {} };
    if not old then
        L.xs_rbtest2 = function (p, n, reset, mode)
            L.calls[#L.calls + 1] = { n = n, reset = reset, mode = mode,
                p = n > 0 and { p[0], p[1], p[2], p[3], p[4], p[5], p[9], p[10], p[11] } or nil };
            return n;
        end
        L.xs_rbstats = function (st)
            st.cycles, st.drawn, st.copied = 40, 40, fail and 0 or 40;
            st.failStep, st.lastHr = fail and 5 or 0, fail and 0x8876086C or 0;
            st.copyAvgMs, st.copyMaxMs, st.lockAvgMs, st.lockMaxMs = 0.4, 1.2, 0.1, 0.3;
            st.rtW, st.rtH = 2048, 2048;
            for i = 0, 3 do st.onScreen[i] = 40; end
            st.seen[0], st.seen[1], st.seen[2], st.seen[3] = 40, 38, 0, 1;
        end
    else
        L.xs_rbtest = function () return 0; end   -- (the first test's DLL: no ways)
    end
    return L;
end

test('an older DLL: says to restart; scene off: says so', function ()
    ok(R.start({ lib = fakeLib(true) }, 0):find('Restart the game', 1, true));
    ok(R.start(nil, 0):find('scene drawing is off', 1, true));
end);

test('the points: over the head, in front of the camera (the way it looks), under the feet and the ground ahead', function ()
    local p = R.points(T);
    ok(p[1] == 10 and p[2] == -5 - 2 - 0.4 and p[3] == 20, 'over the head (Direct3D order: x, height, north)');
    ok(p[4] == 0 and p[5] == -10 and p[6] == -4, 'four in front: along -z, where it projects');
    ok(p[7] == 10 and p[8] == -2 and p[9] == 20, '3 under the feet');
    ok(p[10] == 10 and p[11] == -3 and p[12] == 14, '6 ahead along the ground, 2 under it');
end);

test('four ways in turn, five seconds each, fresh counts for each; then one line', function ()
    said = {};
    local L = fakeLib();
    local S = { lib = L };
    ok(R.start(S, 100):find('20 seconds', 1, true));
    local modes = {};
    for k = 0, 42 do
        R.tick(T, S, 100 + k * 0.5);
        local c = L.calls[#L.calls];
        if c and c.n > 0 and modes[#modes] ~= c.mode then modes[#modes + 1] = c.mode; eq(c.reset, 1, 'fresh for way ' .. c.mode); end
    end
    eq(table.concat(modes, ','), '0,1,2,3');
    eq(L.calls[#L.calls].n, 0, 'stopped: its target freed');
    ok(said[#said]:find('0: 4/4 right', 1, true) and said[#said]:find('3: 4/4 right', 1, true), said[#said]);
end);

test('a failure: where it stopped', function ()
    said = {};
    local S = { lib = fakeLib(false, true) };
    R.start(S, 0);
    for k = 0, 42 do R.tick(T, S, k * 0.5); end
    ok(said[#said]:find('failed at CopyRects', 1, true), said[#said]);
end);

return results;
