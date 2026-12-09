--[[
* XIHQ - a throwaway test (/xihq targetmark rbtest): can xihq_scene.dll ask the game's depth, point by point,
* what hides it, and what does reading the answer back cost? Step 0 of hiding speech balloons by the scene.
*
* Four ways of reading back, M.EACH seconds each, one after another (xs_rbtest2's modes): every 8 scene draws
* copied 2 later; every 16 copied 8 later; drawn once and only copied after (the cost of a copy alone); a
* lockable target locked 8 later. Each frame four points are handed over: above your head and 4 yalms in front
* of the camera (both should be seen), 3 under your feet and 2 under the ground 6 yalms ahead (both hidden).
* Each way's counts and times go to Ashita\logs\xihq-debug.log and xihq.log, and a line to the chat at the end.
* Nothing is drawn on the screen.
--]]

local M = { EACH = 5, until_ = nil };

local okFfi, ffi = pcall(require, 'ffi');
if okFfi then
    pcall(ffi.cdef, [[
        typedef struct {
            uint32_t cycles, drawn, copied, fails, failStep, lastHr;
            float drawAvgMs, drawMaxMs, copyAvgMs, copyMaxMs, lockAvgMs, lockMaxMs;
            uint32_t rtW, rtH, rtFormat, msType, n;
            uint32_t onScreen[16], seen[16];
        } xihq_scene_rb;
        int xs_rbtest(const float* pts, int n, int reset);
        int xs_rbtest2(const float* pts, int n, int reset, int mode);
        void xs_rbstats(xihq_scene_rb* out);
    ]]);
end

M.NAMES = { 'over your head', 'in front of the camera', '3 under your feet', 'under the ground ahead' };
M.EXPECT = { 'seen', 'seen', 'hidden', 'hidden' };
M.MODES = { [0] = 'every 8 draws, copied 2 later', 'every 16, copied 8 later', 'drawn once, then only copied',
    'lockable target, locked 8 later' };
M.STEPS = { [1] = 'reading the transforms or targets', [2] = 'making the target', [3] = 'making the copy surface',
    [4] = 'pointing drawing at it', [5] = 'CopyRects', [6] = 'LockRect', [7] = 'a fault', [8] = 'multisampled depth',
    [9] = "putting the game's target back" };

M.say = function (line) print(line); end   -- (targetmark puts its own in)
M.project = function (cam, x, h, y) return require('modules.targeting.init').project(cam, x, h, y); end
M.camera = function () return require('modules.targeting.init').camera(); end

local function fn(S, name)
    local ok, f = pcall(function () return S.lib[name]; end);
    return ok and f or nil;
end

local function say(fmt, ...)
    local line = fmt:format(...);
    pcall(M.say, line);
    return line;
end

local function writeLog(lines)
    pcall(function ()
        local f = io.open(AshitaCore:GetInstallPath() .. 'logs\\xihq-debug.log', 'a');
        if f then
            f:write(('---- %s readback test\n'):format(os.date('%Y-%m-%d %H:%M:%S')));
            for _, l in ipairs(lines) do f:write(l .. '\n'); end
            f:close();
        end
    end);
    for _, l in ipairs(lines) do pcall(function () require('lib.safemode').log('%s', l); end); end
end

---Starts it (S: lib.scene, when drawing in the scene). Returns what to say.
function M.start(S, now)
    if not okFfi then return 'Readback test: no ffi.'; end
    if not S or not S.lib then return 'Readback test: scene drawing is off (/xihq targetmark draw scene).'; end
    if not fn(S, 'xs_rbtest2') then return 'Readback test: the DLL loaded is older. Restart the game.'; end
    M.mode, M.modeAt, M.until_, M.started, M.results = 0, now, now + M.EACH * 4, false, {};
    return ('Readback test: %d seconds. Stand still.'):format(M.EACH * 4);
end

---The camera's forward in the world ({ x, height, y }), the way that is in front of it on the screen.
function M.forward(cam, ex, ez, ey)
    local v = cam.view;
    local fx, fz, fy = v._13, v._23, v._33;
    if not M.project(cam, ex + fx * 4, ez + fz * 4, ey + fy * 4) then fx, fz, fy = -fx, -fz, -fy; end
    return fx, fz, fy;
end

---The four points (Direct3D's order: x, height, north), or nil.
function M.points(T)
    local me = T.sys.me();
    local e = me and T.sys.entity(me);
    local cam = M.camera();
    if not e or not cam or not cam.view then return nil; end
    local h = T.height(e);
    local ex, ez, ey = T.eye(cam.view);
    local fx, fz, fy = M.forward(cam, ex, ez, ey);
    local gl = math.sqrt(fx * fx + fy * fy);
    local gx, gy = gl > 1e-3 and fx / gl or 0, gl > 1e-3 and fy / gl or 1;   -- (along the ground)
    return {
        e.x, e.z - h - 0.4, e.y,
        ex + fx * 4, ez + fz * 4, ey + fy * 4,
        e.x, e.z + 3, e.y,
        e.x + gx * 6, e.z + 2, e.y + gy * 6,
    };
end

---Each frame while it runs: the points handed over; each way's results at its end. T: targetmark.
function M.tick(T, S, now)
    if not M.until_ then return; end
    if not S or not S.lib then M.until_ = nil; say('Readback test: scene drawing stopped. Not finished.'); return; end
    local rb = fn(S, 'xs_rbtest2');
    if not rb then M.until_ = nil; return; end
    if now - M.modeAt >= M.EACH then
        M.results[#M.results + 1] = M.report(S, M.mode);
        M.mode, M.modeAt, M.started = M.mode + 1, now, false;
        if M.mode > 3 then
            M.until_ = nil;
            pcall(rb, nil, 0, 0, 0);
            M.finish();
            return;
        end
    end
    local pts = M.points(T);
    if not pts then return; end
    pcall(rb, ffi.new('float[12]', pts), 4, M.started and 0 or 1, M.mode);
    M.started = true;
end

---One way's counts: logged; returns { ok, right, worst ms, failed step }.
function M.report(S, mode)
    local st = ffi.new('xihq_scene_rb');
    local f = fn(S, 'xs_rbstats');
    if not f or not pcall(f, st) then return { mode = mode }; end
    local lines = {};
    lines[#lines + 1] = ('Readback test, way %d (%s): %d cycles, %d drawn, %d read back, %d failed%s.'):format(mode,
        M.MODES[mode], st.cycles, st.drawn, st.copied, st.fails,
        st.failStep > 0 and (' (stopped at: %s, hr %08X)'):format(M.STEPS[st.failStep] or tostring(st.failStep), st.lastHr) or '');
    lines[#lines + 1] = ('  target %dx%d format %d multisample %d; draw %.3f ms avg %.3f max; CopyRects %.3f ms avg %.3f max; LockRect %.3f ms avg %.3f max.'):format(
        st.rtW, st.rtH, st.rtFormat, st.msType, st.drawAvgMs, st.drawMaxMs, st.copyAvgMs, st.copyMaxMs, st.lockAvgMs, st.lockMaxMs);
    local right = 0;
    for i = 1, 4 do
        local on, seen = st.onScreen[i - 1], st.seen[i - 1];
        local got = on == 0 and 'off screen' or (seen * 2 >= on and 'seen' or 'hidden');
        if got == M.EXPECT[i] then right = right + 1; end
        lines[#lines + 1] = ('  %s: on screen %d, seen %d of them (%s; should be %s).'):format(M.NAMES[i], on, seen, got, M.EXPECT[i]);
    end
    writeLog(lines);
    return { mode = mode, right = right, worst = st.copyMaxMs + st.lockMaxMs, avg = st.copyAvgMs + st.lockAvgMs,
        failed = st.failStep > 0 and (M.STEPS[st.failStep] or tostring(st.failStep)) or nil, read = st.copied };
end

function M.finish()
    local parts = {};
    for _, r in ipairs(M.results) do
        if r.failed then parts[#parts + 1] = ('%d: failed at %s'):format(r.mode, r.failed);
        elseif r.right then parts[#parts + 1] = ('%d: %d/4 right, %.1f ms worst'):format(r.mode, r.right, r.worst);
        else parts[#parts + 1] = ('%d: no counts'):format(r.mode); end
    end
    say('Readback test done (%s). The details are in xihq-debug.log.', table.concat(parts, '; '));
end

return M;
