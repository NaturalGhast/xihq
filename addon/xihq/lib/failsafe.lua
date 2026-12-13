--[[
* XIHQ - a part that crashes the game's frame (an access violation: a read at an address this game build or
* setup doesn't have) is found and turned off, never crashed into again; the game's own UI comes back when
* XIHQ can't go on drawing its own.
*
* pcall can't catch an access violation: Ashita catches it around the whole event, and that frame's XIHQ is gone
* (its ImGui frame half done, the game's UI still hidden). So:
*   - every pcall XIHQ makes is tracked as it runs (M.install: the global pcall, a few table writes a call);
*     a crash leaves the chain of parts it was in;
*   - d3d_present opens (M.open) and closes (M.close) each frame; one left open is noticed at the next frame,
*     or at the next scene (M.check) if Ashita stops calling it;
*   - then the innermost part it was in is turned off for this load (the wrapper doesn't call it again), logged
*     with its file and line. A core part (the windows, the chat), none to name, or too many: M.onTrip, which
*     turns all of XIHQ off as an unload does.
--]]

local M = {
    STALL = 2,      -- seconds a frame may stay open before a scene says it died
    MAX_OFF = 3,    -- parts turned off in a load before all of XIHQ goes
    GOOD = 3,       -- frames XIHQ must draw its own before anything of the game's is hidden
    good = 0,       -- frames in a row drawn
    gate = false,   -- hiding waits on drawing (set by xihq.lua; off in tests of other parts)
    off = {},       -- function -> why (turned off)
    offAt = {},     -- file:line -> why (a closure made anew each frame is off by where it is)
    offN = 0,
    tripped = false,
    stopped = false,  -- unloading: handlers must stop at once
    core = {},      -- function -> true: losing it leaves the screen without XIHQ (M.markCore)
};

-- ---------------------------------------------------------------- the pcall chain

local stack, depth = {}, 0
local raw = pcall;

local function popped(d, ...)
    depth = d - 1;
    return ...;
end

-- The heap's size (KB) for lib/memwatch, or nil. Every pcall XIHQ makes asks it twice: Lua's own count when
-- memwatch's is the stock one (no pcall and two calls of memwatch's around it), else memwatch's.
local gcount = collectgarbage;
local function heap(mem)
    local sys = mem.sys;
    if sys and sys.count == mem.STOCK_COUNT and sys.count ~= nil then return gcount('count'); end
    local okN, now = raw(mem.count);
    return okN and now or nil;
end

-- (M.mem set) as popped, and a call that grew Lua's heap by mem.JUMP or more is told to it (lib/memwatch)
local function measured(d, f, mem, before, ...)
    depth = d - 1;
    if before then
        local now = heap(mem);
        if now and now - before >= mem.JUMP then raw(mem.grew, M.where(f), now - before); end
    end
    return ...;
end

M.mem = nil;   -- lib/memwatch (set by xihq.lua): each tracked call's growth of the heap
M.perf = nil;  -- lib/perf (set by xihq.lua): /xihq perf times each tracked call while it runs

-- (M.perf on) as measured, and the call's time and memory told to lib/perf
local function timed(d, f, perf, mem, t0, k0, ...)
    depth = d - 1;
    raw(perf.leave, f, t0, k0);
    if mem and k0 then
        local now = heap(mem);
        if now and now - k0 >= mem.JUMP then raw(mem.grew, M.where(f), now - k0); end
    end
    return ...;
end

---pcall, tracked: the chain of parts being run, left as it was if a crash ends them.
function M.pcall(f, ...)
    if M.offN > 0 and (M.off[f] or M.offAt[M.where(f)]) then return false, 'turned off after a crash'; end
    local d = depth + 1;
    depth = d;
    stack[d] = f;
    local perf = M.perf;
    if perf and perf.timing then
        local okE, t0, k0 = raw(perf.enter);
        if okE then return timed(d, f, perf, M.mem, t0, k0, raw(f, ...)); end
    end
    local mem = M.mem;
    if mem then
        return measured(d, f, mem, heap(mem), raw(f, ...));
    end
    return popped(d, raw(f, ...));
end

---Every pcall XIHQ makes goes through M.pcall from here on (env: the table holding pcall, _G by default).
function M.install(env)
    env = env or _G;
    if env.pcall ~= M.pcall then raw = env.pcall; env.pcall = M.pcall; end
end

---Where a function is: file:line.
function M.where(f)
    if type(f) ~= 'function' then return tostring(f); end
    local ok, info = raw(debug.getinfo, f, 'S');
    if not ok or not info then return '?'; end
    -- (Ashita's paths double some separators: addons\xihq\\xihq.lua)
    local src = tostring(info.short_src or info.source or '?'):gsub('^@', ''):gsub('([\\/])[\\/]+', '%1');
    src = src:match('([^\\/]+[\\/][^\\/]+)$') or src;
    return ('%s:%d'):format(src, tonumber(info.linedefined) or 0);
end

---The chain now: { f, ... } outermost first.
function M.chain()
    local out = {};
    for i = 1, depth do out[i] = stack[i]; end
    return out;
end

---A frame starting: the chain from here.
function M.reset() depth = 0; end

-- ---------------------------------------------------------------- the frame

M.now = function () return os.clock(); end
M.onTrip = function (why) end          -- all of XIHQ off (set by xihq.lua)
M.onPartOff = function (where, why) end -- one part off (set by xihq.lua: the log line and a word in chat)
M.markOf = function () return nil; end -- the frame's last heartbeat mark (lib/beat), for the log

local openAt;

---Marks a function whose loss leaves XIHQ unable to draw (the windows, the chat).
function M.markCore(f) if f then M.core[f] = true; end end

---The frame that died, dealt with: its innermost part off, or all of XIHQ.
local function died(how)
    local chain = M.chain();
    local names = {};
    for i, f in ipairs(chain) do names[i] = M.where(f); end
    local path = #names > 0 and table.concat(names, ' > ') or 'XIHQ\'s own frame code';
    local okM, mark = raw(M.markOf);
    local why = ('%s (in %s; last mark %s)'):format(how, path, tostring(okM and mark or nil));
    local f = chain[#chain];
    depth = 0;
    M.good = 0;
    openAt = nil;
    if f == nil or M.core[f] or M.offN >= M.MAX_OFF then
        M.tripped = true;
        pcall(M.onTrip, why);
        return 'tripped', why;
    end
    M.off[f] = why;
    M.offAt[M.where(f)] = why;
    M.offN = M.offN + 1;
    pcall(M.onPartOff, M.where(f), why);
    return 'part', why;
end

---d3d_present starting. Returns 'tripped' or 'part' (and why) when the last frame died, else nil.
function M.open()
    if M.tripped then return 'tripped'; end
    local r, why;
    if openAt then r, why = died('a frame stopped'); end
    if M.tripped then return r, why; end
    depth = 0;
    openAt = M.now();
    return r, why;
end

---d3d_present done. drew: XIHQ's own windows and chat drew (false: they failed this frame).
function M.close(drew)
    openAt = nil;
    if drew == false then M.good = 0; else M.good = M.good + 1; end
end

---Whether XIHQ is drawing its own: only then is anything of the game's hidden.
function M.drawing()
    if not M.gate then return true; end
    return not M.tripped and M.good >= M.GOOD;
end

---Another event (a scene starting): a frame left open more than STALL seconds died. As M.open.
function M.check()
    if M.tripped then return 'tripped'; end
    if openAt and M.now() - openAt > M.STALL then return died('a frame stopped (no frame since)'); end
    return nil;
end

---All of XIHQ off now, as after a crash (lib/memwatch: Lua's memory about to run out). Returns 'tripped'.
function M.trip(why)
    if M.tripped then return 'tripped'; end
    M.tripped = true;
    depth, openAt, M.good = 0, nil, 0;
    pcall(M.onTrip, why);
    return 'tripped';
end

---Unloading starts: handlers must stop at once.
function M.stop()
    M.stopped = true;
end

---Wrap an event handler: it stops running when XIHQ is tripped or unloading.
function M.guard(ev, fn)
    if ev == 'unload' or ev == 'command' or type(fn) ~= 'function' then return fn; end
    return function (...)
        if M.tripped or M.stopped then return; end
        return fn(...);
    end;
end

---Tests.
function M.clear()
    M.off, M.offAt, M.offN, M.tripped, M.core, openAt, depth = {}, {}, 0, false, {}, nil, 0;
    M.good, M.gate, M.stopped = 0, false, false;
end

return M;
