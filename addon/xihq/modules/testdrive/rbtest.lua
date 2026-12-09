--[[
* XIHQ - a throwaway test (/xihq targetmark rbtest): can xihq_scene.dll ask the game's depth, point by point,
* what hides it, and what does reading the answer back cost? Step 0 of hiding speech balloons by the scene.
*
* For 10 seconds, each frame, four points are handed to the DLL (xs_rbtest): above your head and 4 yalms in front
* of the camera (both should be seen), 3 and 20 yalms under your feet (both hidden by the ground). The DLL draws
* them depth-tested into a target of its own every 8 scene draws, copies those pixels back two draws later
* (CopyRects) and reads them. Then the counts and times go to Ashita\logs\xihq-debug.log and xihq.log, and a
* line to the chat. Nothing is drawn on the screen.
--]]

local M = { SECONDS = 10, until_ = nil };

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
        void xs_rbstats(xihq_scene_rb* out);
    ]]);
end

M.NAMES = { 'over your head', 'in front of the camera', '3 under your feet', '20 under your feet' };
M.EXPECT = { 'seen', 'seen', 'hidden', 'hidden' };
M.STEPS = { [1] = 'reading the transforms or targets', [2] = 'making the target', [3] = 'making the copy surface',
    [4] = 'pointing drawing at it', [5] = 'CopyRects', [6] = 'LockRect', [7] = 'a fault', [8] = 'multisampled depth',
    [9] = "putting the game's target back" };

local function fn(S, name)
    local ok, f = pcall(function () return S.lib[name]; end);
    return ok and f or nil;
end

M.say = function (line) print(line); end   -- (targetmark puts its own in)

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
    if not fn(S, 'xs_rbtest') then return 'Readback test: the DLL loaded is older. Restart the game.'; end
    M.until_ = now + M.SECONDS;
    M.started = false;
    return ('Readback test: %d seconds. Stand still.'):format(M.SECONDS);
end

---Each frame while it runs: the points handed over; at the end, the results. T: targetmark.
function M.tick(T, S, now)
    if not M.until_ then return; end
    if not S or not S.lib then M.until_ = nil; say('Readback test: scene drawing stopped. Not finished.'); return; end
    local rb = fn(S, 'xs_rbtest');
    if not rb then M.until_ = nil; return; end
    if now >= M.until_ then
        M.until_ = nil;
        pcall(rb, nil, 0, 0);
        M.report(S);
        return;
    end
    local me = T.sys.me();
    local e = me and T.sys.entity(me);
    local cam = require('modules.targeting.init').camera();
    if not e or not cam or not cam.view then return; end
    local h = T.height(e);
    local ex, ez, ey = T.eye(cam.view);
    local v = cam.view;
    local fx, fz, fy = v._13, v._23, v._33;
    local p = ffi.new('float[12]', {
        e.x, e.z - h - 0.4, e.y,
        ex + fx * 4, ez + fz * 4, ey + fy * 4,
        e.x, e.z + 3, e.y,
        e.x, e.z + 20, e.y,
    });
    pcall(rb, p, 4, M.started and 0 or 1);
    M.started = true;
end

function M.report(S)
    local st = ffi.new('xihq_scene_rb');
    local f = fn(S, 'xs_rbstats');
    if not f or not pcall(f, st) then say('Readback test: no counts.'); return; end
    local lines = {};
    lines[#lines + 1] = ('Readback test: %d cycles, %d drawn, %d read back, %d failed%s.'):format(st.cycles, st.drawn,
        st.copied, st.fails, st.failStep > 0 and (' (stopped at: %s, hr %08X)'):format(M.STEPS[st.failStep] or tostring(st.failStep), st.lastHr) or '');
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
    if st.failStep > 0 then
        say('Readback test failed at %s. The details are in xihq-debug.log.', M.STEPS[st.failStep] or tostring(st.failStep));
    else
        say('Readback test: %d of 4 points right; read back %.2f ms avg, %.2f ms worst. The details are in xihq-debug.log.',
            right, st.copyAvgMs + st.lockAvgMs, st.copyMaxMs + st.lockMaxMs);
    end
end

return M;
