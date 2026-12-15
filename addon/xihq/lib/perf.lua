--[[
* XIHQ - /xihq perf [seconds]: what each part of XIHQ costs a frame.
*
* The game draws on one thread, and XIHQ's Lua runs inside that thread's frame: every millisecond here is a
* millisecond the game doesn't draw. While the timer runs (M.on):
*   - each call through lib/failsafe's pcall (every part XIHQ runs) is timed with a fine clock: its own time (self,
*     its own tracked calls left out) and all of it (total), and the Lua memory it made (self);
*   - the frame: from one d3d_present to the next, and XIHQ's d3d_present (M.frameStart / M.frameEnd); tracked calls
*     outside it (keys, the mouse, packets) are counted as 'other events';
*   - Lua's garbage collection: its automatic steps stopped, and run at each frame's end instead (timed), as much as
*     was made that frame, waiting after a whole cycle until the heap has doubled (LuaJIT's own pace). The parts'
*     times are then free of collection steps, and the collection's cost is its own line.
* At the end: the whole list to the debug log (written even with /xihq debug off), a short summary in chat.
* Off, it costs lib/failsafe's pcall one table read.
--]]

local M = {
    on = false,
    MAX_SECONDS = 120,
    DEFAULT_SECONDS = 20,
    TOP = 6,          -- parts in the chat summary
};

local ffi = require('ffi');
local qpc;
do
    local ok = pcall(ffi.cdef, [[
int QueryPerformanceCounter(int64_t* count);
int QueryPerformanceFrequency(int64_t* freq);
]]);
    local okF, hz = pcall(function ()
        local f = ffi.new('int64_t[1]');
        if ffi.C.QueryPerformanceFrequency(f) == 0 or f[0] <= 0 then return nil; end
        return tonumber(f[0]);
    end);
    if okF and hz then
        local c = ffi.new('int64_t[1]');
        qpc = function () ffi.C.QueryPerformanceCounter(c); return tonumber(c[0]) / hz; end;
    end
end

M.sys = {
    now     = qpc or os.clock,                                         -- seconds, a fine wall clock
    count   = function () return collectgarbage('count'); end,         -- KB
    gcStop  = function () collectgarbage('stop'); end,
    gcStart = function () collectgarbage('restart'); end,
    gcStep  = function (kb) return collectgarbage('step', kb); end,    -- true: a cycle finished
    log     = function (line) end,                                     -- the debug log (set by xihq.lua)
    say     = function (line) end,
};

-- ---------------------------------------------------------------- state

local parts = {};       -- key -> part
local touched, nTouched = {}, 0;   -- parts with time this frame
local nameOf = setmetatable({}, { __mode = 'k' });   -- function -> key
local named = {};       -- function -> 'module.name' (built at start)
local stackT, stackK, sp = {}, {}, 0;   -- the children's time and memory of each open call
local W;                -- the window

local function part(key)
    local p = parts[key];
    if not p then
        p = { key = key, self = 0, selfMax = 0, tot = 0, totMax = 0, kb = 0, n = 0, curS = 0, curT = 0, curK = 0, curN = 0, live = false };
        parts[key] = p;
    end
    return p;
end

local function touch(p)
    if not p.live then
        p.live = true;
        nTouched = nTouched + 1;
        touched[nTouched] = p;
    end
end

-- the frame's numbers for each part folded into the window's
local function fold()
    for i = 1, nTouched do
        local p = touched[i];
        p.self = p.self + p.curS; if p.curS > p.selfMax then p.selfMax = p.curS; end
        p.tot = p.tot + p.curT;   if p.curT > p.totMax then p.totMax = p.curT; end
        p.kb = p.kb + p.curK;
        p.n = p.n + p.curN;
        p.curS, p.curT, p.curK, p.curN, p.live = 0, 0, 0, 0, false;
        touched[i] = nil;
    end
    nTouched = 0;
end

-- module tables' functions by name: 'ui.loot.tick'
local function buildNames()
    named = {};
    for mod, t in pairs(package.loaded) do
        if type(mod) == 'string' and type(t) == 'table' and (mod:find('^modules%.') or mod:find('^lib%.')) then
            local short = mod:gsub('^modules%.', ''):gsub('%.init$', '');
            for k, v in pairs(t) do
                if type(v) == 'function' and type(k) == 'string' and not named[v] then named[v] = short .. '.' .. k; end
                if type(v) == 'table' and type(k) == 'string' and k ~= 'sys' then   -- one level down: talk.choice.mouse
                    for k2, v2 in pairs(v) do
                        if type(v2) == 'function' and type(k2) == 'string' and not named[v2] then
                            named[v2] = short .. '.' .. k .. '.' .. k2;
                        end
                    end
                end
            end
        end
    end
end

M.where = function (f) return tostring(f); end   -- file:line (set by lib/failsafe)

local function keyOf(f)
    local k = nameOf[f];
    if k then return k; end
    k = named[f];
    local w = M.where(f);
    k = k and (k .. ' (' .. w .. ')') or w;
    nameOf[f] = k;
    return k;
end

-- ---------------------------------------------------------------- the calls (lib/failsafe)

---A tracked call starting: its clock and memory now.
function M.enter()
    sp = sp + 1;
    stackT[sp], stackK[sp] = 0, 0;
    return M.sys.now(), M.sys.count();
end

---A tracked call done (started at t0, k0 from M.enter).
function M.leave(f, t0, k0)
    local dt = M.sys.now() - t0;
    local dk = (M.sys.count() or 0) - (k0 or 0);
    local childT, childK = stackT[sp] or 0, stackK[sp] or 0;
    stackT[sp], stackK[sp] = nil, nil;
    sp = sp - 1;
    if sp > 0 then
        stackT[sp] = stackT[sp] + dt;
        stackK[sp] = stackK[sp] + dk;
    elseif W and not W.inFrame then
        W.otherCur = W.otherCur + dt;   -- a part outside d3d_present: keys, the mouse, packets
    end
    if not W then return; end
    local p = part(keyOf(f));
    touch(p);
    p.curS = p.curS + (dt - childT);
    p.curT = p.curT + dt;
    local selfK = dk - childK;
    if selfK > 0 then p.curK = p.curK + selfK; end
    p.curN = p.curN + 1;
end

-- ---------------------------------------------------------------- the frame (xihq.lua's d3d_present)

local function gcFrame(now)
    local kb = M.sys.count() or 0;
    local made = kb - (W.gcLast or kb);
    if made > 0 then W.madeKB = W.madeKB + made; end
    local spent = 0;
    if kb >= (W.gcNext or 0) then
        local t0 = M.sys.now();
        local done = M.sys.gcStep(math.max(1, math.floor(made > 0 and made or 1)));
        spent = M.sys.now() - t0;
        local after = M.sys.count() or kb;
        if done then
            W.gcCycles = W.gcCycles + 1;
            W.gcNext = after * 2;   -- LuaJIT's pause (200): the next cycle once the heap has doubled
        else
            W.gcNext = 0;
        end
        kb = after;
    end
    W.gcLast = kb;
    W.gc = W.gc + spent;
    if spent > W.gcMax then W.gcMax = spent; end
    return spent;
end

---XIHQ's d3d_present starting.
function M.frameStart()
    if not W then return; end
    sp = 0;   -- (a frame starts outside every tracked call: a crash's leftovers dropped)
    local now = M.sys.now();
    if W.lastStart then
        local ft = now - W.lastStart;
        W.frames = W.frames + 1;
        W.frameSum = W.frameSum + ft;
        if ft > W.frameMax then W.frameMax = ft; end
        local x = W.xihqCur + W.otherCur;   -- the frame just ended: XIHQ's share of it
        W.xihq = W.xihq + W.xihqCur;
        W.other = W.other + W.otherCur;
        if W.xihqCur > W.xihqMax then W.xihqMax = W.xihqCur; end
        if x > W.allMax then W.allMax = x; end
        W.all = W.all + x;
        fold();
    else
        fold();   -- (half a frame's numbers before the first: dropped)
        for _, p in pairs(parts) do p.self, p.selfMax, p.tot, p.totMax, p.kb, p.n = 0, 0, 0, 0, 0, 0; end
    end
    W.xihqCur, W.otherCur = 0, 0;
    W.lastStart = now;
    W.inFrame = true;
    W.frameT0 = now;
end

---XIHQ's d3d_present done: the collection's step, and the window's end.
function M.frameEnd()
    if not W then return; end
    gcFrame();
    local now = M.sys.now();
    W.xihqCur = W.xihqCur + (now - (W.frameT0 or now));   -- (the collection's step in XIHQ's frame)
    W.inFrame = false;
    if now >= W.untilAt then M.finish(); end
end

-- ---------------------------------------------------------------- start, stop, report

-- ---------------------------------------------------------------- lines (LuaJIT's sampling profiler)

M.LINES = 60;   -- lines in the log
M.DEPTH = 12;   -- frames read a sample, to see past the wrappers
-- Frames that only pass calls on (failsafe's pcall and its event guard; frames read as 'file:line' or
-- 'failsafe.lua:pcall'): a sample is put on the first frame under them that isn't one. A sample with nothing
-- under them came in as an event began: time spent outside XIHQ's Lua (the game, other add-ons) since the
-- last sample, which the profiler's own timer counts too.
M.WRAPPERS = { 'failsafe%.lua' };
M.sys.profile = function () return require('jit.profile'); end
M.sys.jit = function () return require('jit'); end
-- A lines run turns the JIT compiler off (its traces flushed) and back on at its end: a dump of the game frozen
-- in a lines run (2026-12-14) had LuaJIT recording a trace across a profiler sample. On again only if it was on.
local jitWasOn = false;
local function jitOff()
    jitWasOn = false;
    local ok, jit = pcall(M.sys.jit);
    if not ok or type(jit) ~= 'table' or not jit.off then return; end
    local okS, on = pcall(jit.status);
    jitWasOn = okS and on and true or false;
    if jitWasOn then pcall(jit.off); pcall(jit.flush); end
end
local function jitBack()
    if not jitWasOn then return; end
    jitWasOn = false;
    local ok, jit = pcall(M.sys.jit);
    if ok and type(jit) == 'table' and jit.on then pcall(jit.on); end
end
M.jitBack = jitBack;   -- (tests)
local prof;     -- the running profiler's state (see profStart)

local function wrapper(frame)
    for _, pat in ipairs(M.WRAPPERS) do if frame:find(pat) then return true; end end
    return false;
end
-- the first frames of a stack ('a;b;c', innermost first) that aren't wrappers: the line, and its caller
local function ownFrames(stack)
    local first, second;
    for frame in stack:gmatch('[^;]+') do
        if not wrapper(frame) then
            if not first then first = frame; else second = frame; break; end
        end
    end
    return first, second;
end
M.ownFrames = ownFrames;   -- (tests)

-- The profiler's timer runs on a thread of its own and keeps counting while the game (and other add-ons) run
-- between XIHQ's events; those samples all arrive at once at the first line XIHQ runs next (failsafe's event
-- guard: 36.6% of a retail run went there). A sample is put on its line once; the rest that came with it are
-- counted apart, as time outside XIHQ's Lua (or one long call into the game).
local function profStart()
    local okP, profile = pcall(M.sys.profile);
    if not okP or type(profile) ~= 'table' or not profile.start then return false; end
    local p = { counts = {}, fn = {}, pairs = {}, n = 0, bunched = 0, outside = 0, profile = profile, on = true };
    local function sample(th, samples)
        local stack = profile.dumpstack(th, 'plZ;', M.DEPTH);
        local line, caller = ownFrames(stack);
        if not line then   -- nothing of XIHQ's under the event guard: the game's time, not XIHQ's
            p.outside = p.outside + samples;
            return;
        end
        local fstack = profile.dumpstack(th, 'FZ;', M.DEPTH);
        local fn = ownFrames(fstack) or line;
        p.counts[line] = (p.counts[line] or 0) + 1;
        p.fn[fn] = (p.fn[fn] or 0) + 1;
        if caller then
            local k = line .. '  <  ' .. caller;
            p.pairs[k] = (p.pairs[k] or 0) + 1;
        end
        p.n = p.n + 1;
        if samples > 1 then p.bunched = p.bunched + samples - 1; end
    end
    -- The callback runs in the middle of whatever XIHQ was running: it must never raise there (a part would
    -- fail, and failsafe turn it off), and once stopped it does nothing (it closes over its own state).
    p.cb = function (th, samples)
        if not p.on then return; end
        local ok = pcall(sample, th, tonumber(samples) or 1);
        if not ok then p.errors = (p.errors or 0) + 1; end
    end
    jitOff();
    local okS = pcall(profile.start, 'li1', p.cb);
    if not okS then jitBack(); return false; end
    prof = p;
    return true;
end

-- the profiler stopped: its lines for the log
local function profStop()
    local p = prof;
    if not p then jitBack(); return nil; end
    prof = nil;
    p.on = false;
    pcall(p.profile.stop);
    jitBack();
    local out = {};
    local all = p.n + p.bunched + p.outside;
    local function top(t, title)
        local list = {};
        for k, v in pairs(t) do list[#list + 1] = { k = k, v = v }; end
        table.sort(list, function (a, b) return a.v > b.v; end);
        out[#out + 1] = ('  %s (%d samples in XIHQ, 1 ms apart):'):format(title, p.n);
        for i = 1, math.min(M.LINES, #list) do
            out[#out + 1] = ('    %5.1f%%  %s'):format(list[i].v / math.max(1, p.n) * 100, list[i].k);
        end
    end
    out[#out + 1] = ('  profiler: %d samples. Outside XIHQ\'s Lua (the game, other add-ons; seen as an event began): %d (%.0f%%). Bunched (outside too, or one long call into the game): %d (%.0f%%). In XIHQ: %d (%.0f%%), shared out below. (Parts aren\'t timed in this mode: the table above stays empty.)%s')
        :format(all, p.outside, p.outside / math.max(1, all) * 100, p.bunched, p.bunched / math.max(1, all) * 100,
            p.n, p.n / math.max(1, all) * 100, p.errors and (' (%d samples not read)'):format(p.errors) or '');
    top(p.fn, 'functions');
    top(p.counts, 'lines');
    top(p.pairs, 'lines, with the line that called them');
    return out;
end
M.profiling = function () return prof ~= nil; end   -- (tests)

---/xihq perf [seconds] [lines]: the timer on for that long (lines: LuaJIT's profiler too, each line's share).
---Returns the seconds, or nil and why.
-- Lines (LuaJIT's sampling profiler) is off: twice on 2026-12-14 the game froze during it, a few seconds after a
-- jump (XI Forever's), one core busy. Until that's understood, /xihq perf N lines says so and times nothing.
M.LINES_OFF = true;
M.LINES_OFF_WHY = 'Lines profiling is off for now: it can freeze the game.';

function M.start(seconds, mode)
    if mode == 'lines' and M.LINES_OFF then return nil, M.LINES_OFF_WHY; end
    if M.on then return nil, 'already running'; end
    seconds = tonumber(seconds) or M.DEFAULT_SECONDS;
    seconds = math.max(2, math.min(M.MAX_SECONDS, math.floor(seconds)));
    parts, touched, nTouched, sp, stackT, stackK = {}, {}, 0, 0, {}, {};
    nameOf = setmetatable({}, { __mode = 'k' });
    pcall(buildNames);
    do   -- the timer's own cost a call (for the report: it's in the parts' times)
        local f0 = function () end;
        local t0 = M.sys.now();
        for _ = 1, 2000 do local a, b = M.enter(); M.leave(f0, a, b); end
        M.callCost = (M.sys.now() - t0) / 2000;
    end
    local now = M.sys.now();
    W = { seconds = seconds, untilAt = now + seconds, frames = 0, frameSum = 0, frameMax = 0,
          xihq = 0, xihqMax = 0, xihqCur = 0, other = 0, otherCur = 0, all = 0, allMax = 0,
          gc = 0, gcMax = 0, gcCycles = 0, madeKB = 0, gcLast = M.sys.count(), gcNext = 0,
          heapStart = M.sys.count() };
    pcall(M.sys.gcStop);
    M.on = true;
    M.timing = mode ~= 'lines';   -- lines: the profiler alone (the totals near what they are untimed)
    if mode == 'lines' and not profStart() then return seconds, 'no profiler here'; end
    return seconds;
end

local function ms(s) return (s or 0) * 1000; end

---The window's numbers (nil before a frame).
function M.results()
    if not W or W.frames == 0 then return nil; end
    local n = W.frames;
    local list = {};
    for _, p in pairs(parts) do
        if p.n > 0 then
            list[#list + 1] = { key = p.key, self = ms(p.self / n), selfMax = ms(p.selfMax), tot = ms(p.tot / n),
                totMax = ms(p.totMax), kb = p.kb / n, calls = p.n / n };
        end
    end
    table.sort(list, function (a, b) return a.self > b.self; end);
    local calls = 0;
    for _, p in ipairs(list) do calls = calls + p.calls; end
    local frame = ms(W.frameSum / n);
    local all = ms(W.all / n);
    return {
        seconds = W.seconds, frames = n, frame = frame, frameMax = ms(W.frameMax), fps = frame > 0 and 1000 / frame or 0,
        xihq = ms(W.xihq / n), xihqMax = ms(W.xihqMax), other = ms(W.other / n), all = all, allMax = ms(W.allMax),
        share = frame > 0 and all / frame * 100 or 0,
        gc = ms(W.gc / n), gcMax = ms(W.gcMax), gcCycles = W.gcCycles, madeKB = W.madeKB / n,
        heap = (M.sys.count() or 0) / 1024, parts = list, calls = calls, timerCost = ms((M.callCost or 0) * calls),
    };
end

---The report's lines: all (the debug log) or the summary (chat).
function M.lines(r, all)
    local out = {};
    if not r then return { 'XI:HQ perf: no frames timed.' }; end
    out[#out + 1] = ('XI:HQ perf, %d s, %d frames: a frame %.2f ms (%.0f fps), XI:HQ %.2f ms of it (%.0f%%), worst %.2f ms.')
        :format(r.seconds, r.frames, r.frame, r.fps, r.all, r.share, r.allMax);
    out[#out + 1] = ('  drawing (d3d_present) %.2f ms, worst %.2f; keys, mouse and packets %.2f ms; garbage collection %.2f ms, worst %.2f (%.0f KB made a frame, %d cycles, heap %.0f MB).')
        :format(r.xihq, r.xihqMax, r.other, r.gc, r.gcMax, r.madeKB, r.gcCycles, r.heap);
    local n = all and #r.parts or math.min(M.TOP, #r.parts);
    if all then
        out[#out + 1] = ('  the timer itself: about %.2f ms a frame of that (%.0f timed calls a frame).'):format(r.timerCost, r.calls);
        out[#out + 1] = '  part: self ms a frame (worst) / with its own parts (worst) / KB made / calls a frame';
    end
    for i = 1, n do
        local p = r.parts[i];
        if all then
            out[#out + 1] = ('  %s: %.3f (%.2f) / %.3f (%.2f) / %.1f KB / %.1f'):format(p.key, p.self, p.selfMax, p.tot,
                p.totMax, p.kb, p.calls);
        else
            out[#out + 1] = ('  %.2f ms  %s'):format(p.self, (p.key:gsub(' %(.*%)$', '')));
        end
    end
    return out;
end

---The window's end: the collector back as it was, the report out.
function M.finish()
    if not M.on then return nil; end
    M.on, M.timing = false, false;
    local okL, lines = pcall(profStop);
    pcall(M.sys.gcStart);
    local r = M.results();
    W = nil;
    for _, l in ipairs(M.lines(r, true)) do pcall(M.sys.log, l); end
    if okL and lines then for _, l in ipairs(lines) do pcall(M.sys.log, l); end end
    for _, l in ipairs(M.lines(r, false)) do pcall(M.sys.say, l); end
    if r then pcall(M.sys.say, '  (all parts: Ashita\\logs\\xihq-debug.log)'); end
    return r;
end

---Called from another event (a scene starting): a window past its end with no frame to end it (d3d_present no
---longer running XIHQ's frame) is ended now: the collector back on, the profiler stopped.
function M.overdue()
    if not (M.on and W) then return nil; end
    if M.sys.now() < W.untilAt + M.OVERDUE then return nil; end
    M.finish();
    return true;
end
M.OVERDUE = 2;   -- seconds

---Stopped early (/xihq perf stop, an unload): the collector back on, the report out.
function M.stop()
    if not M.on then return nil; end
    return M.finish();
end

---Tests.
function M.clear()
    if prof then pcall(profStop); end
    M.on, M.timing = false, false;
    W = nil;
    parts, touched, nTouched, sp, stackT, stackK, named = {}, {}, 0, 0, {}, {}, {};
    nameOf = setmetatable({}, { __mode = 'k' });
end

return M;
