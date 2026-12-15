--[[
* XIHQ - its Lua memory, watched. XIHQ's Lua state lives in the game's 32-bit process. When LuaJIT can't get
* memory it throws an exception Ashita can't treat as a Lua error: a crash report (2026-12-11) had "xihq threw an
* exception in event 'd3d_present'. Exception: (Unknown Exception) (E24C4A04)" (LuaJIT's own exception code,
* 0xE24C4A00, + 4: LUA_ERRMEM), then Ashita's Present an access violation (XIHQ's ImGui frame left half done) and
* every add-on unloaded. So:
*   - each pcall lib/failsafe tracks: one that grew the heap by JUMP or more is logged (its file:line, how much),
*     again only when it grows more than twice that: the part that allocates shows in xihq.log;
*   - each frame (M.frame, at d3d_present's start): the heap's size; each STEP higher is logged; past SOFT a full
*     collection (at most every COLLECT_EVERY seconds); still past HARD after it, M.frame says 'full' and XIHQ
*     stops (lib/failsafe's trip: the game's own UI back) before LuaJIT runs out in the middle of a frame;
*   - XIHQ's frame runs inside one pcall (xihq.lua), so LuaJIT's out of memory is caught there: M.failed collects,
*     and a second within OOM_AGAIN seconds stops XIHQ the same way;
*   - once a second, the game process's free address space (the game is 32-bit): a new low each 64 MB is logged;
*   - /xihq mem: the size now, the most seen, and the parts that grew it most.
*
* The game's address space, budgeted (2026-12-12). On retail the whole game crashed zoning into Adoulin from a Home
* Point: pol.exe is not large-address-aware, so the game has 2 GB in all, and with HD texture packs it sat at 1.89 GB
* before XIHQ made anything. XIHQ's managed textures (each keeps a copy in the game's memory), a zone map's
* buffers and the balloon depth's 64 MB target took it to 70 MB free; the next zone's own loading had no room.
* So nothing of XIHQ's big may go there unasked:
*   - M.room(kb, what): whether a load of kb may be made now. Not while zoning or just after (the game is loading
*     its zone), not when it would leave the game under RESERVE free (FLOOR for small ones), not when no free
*     block is big enough. Refused: the caller goes without for now (no map, a plain look) and asks again later;
*     why is logged, and said in chat once a load.
*   - M.level(): 'ok', 'tight' (under TIGHT free: big pictures made at half size, idle ones let go) or 'low'.
*   - M.shedders: each frees what isn't shown (lib/maps, modules/ui/gfx). Called when a zone change starts, and
*     every few seconds while tight or low.
--]]

local M = {
    JUMP = 8 * 1024,           -- KB: one call growing the heap this much is logged (8 MB)
    STEP = 64 * 1024,          -- KB: the heap's size logged each time it passes another 64 MB
    SOFT = 640 * 1024,         -- KB: past this, a full collection
    HARD = 896 * 1024,         -- KB: still past this after one: XIHQ stops
    COLLECT_EVERY = 5,         -- seconds between full collections past SOFT
    MAX_PARTS = 64,            -- parts remembered for /xihq mem
    peak = 0,                  -- KB: the most seen at a frame
    logged = 0,                -- KB: the last STEP logged
    parts = {},                -- where -> { kb = the most one call grew, n = calls that grew past JUMP }
    nParts = 0,
    lastCollect = nil,
    full = false,              -- stopped for memory this load
};

M.sys = {
    count   = function () return collectgarbage('count'); end,   -- (M.STOCK_COUNT: lib/failsafe asks Lua itself)
    collect = function () collectgarbage('collect'); end,
    now     = function () return os.clock(); end,
    log     = function (fmt, ...) end,   -- set by XIHQ: xihq.log (lib/safemode), always written
    -- the game process's address space: KB in use and KB free (the game is 32-bit: 2 or 4 GB in all), or nil
    space   = function ()
        local ffi = require('ffi');
        pcall(ffi.cdef, [[
typedef struct { uint32_t dwLength; uint32_t dwMemoryLoad; uint64_t ullTotalPhys; uint64_t ullAvailPhys;
  uint64_t ullTotalPageFile; uint64_t ullAvailPageFile; uint64_t ullTotalVirtual; uint64_t ullAvailVirtual;
  uint64_t ullAvailExtendedVirtual; } xihq_mw_status;
int __stdcall xihq_mw_GlobalMemoryStatusEx(xihq_mw_status* s) __asm__("GlobalMemoryStatusEx");
]]);
        local s = ffi.new('xihq_mw_status');
        s.dwLength = ffi.sizeof(s);
        if ffi.C.xihq_mw_GlobalMemoryStatusEx(s) == 0 then return nil; end
        local total, free = tonumber(s.ullTotalVirtual) / 1024, tonumber(s.ullAvailVirtual) / 1024;
        return total - free, free, total;
    end,
    -- the largest free block of the game's address space, KB (a texture needs one piece), or nil
    largest = function ()
        local ffi = require('ffi');
        pcall(ffi.cdef, [[
typedef struct { void* BaseAddress; void* AllocationBase; uint32_t AllocationProtect; size_t RegionSize;
  uint32_t State; uint32_t Protect; uint32_t Type; } xihq_mw_mbi;
size_t __stdcall xihq_mw_VirtualQuery(const void* p, xihq_mw_mbi* b, size_t n) __asm__("VirtualQuery");
]]);
        local b = ffi.new('xihq_mw_mbi');
        local n, at, best, LIMIT = ffi.sizeof(b), 0x10000, 0, 2 ^ 32;
        for _ = 1, 200000 do
            if at >= LIMIT or ffi.C.xihq_mw_VirtualQuery(ffi.cast('const void*', at), b, n) == 0 then break; end
            local size = tonumber(b.RegionSize);
            if b.State == 0x10000 and size > best then best = size; end   -- MEM_FREE
            if size <= 0 then break; end
            at = tonumber(ffi.cast('uintptr_t', b.BaseAddress)) + size;
        end
        return best / 1024;
    end,
    zoning = function () return false; end,   -- set by XIHQ: between zones (modules/ui/zoning)
    -- (Windows' calls are __stdcall on the game's 32-bit x86: declared so, and the two readings kept out of
    -- LuaJIT's compiled traces, where a convention wrong would corrupt the stack instead of failing)
    say    = function (text) end,             -- set by XIHQ: a chat line
};

do
    local okJ, jit = pcall(require, 'jit');
    if okJ and jit and jit.off then pcall(jit.off, M.sys.space); pcall(jit.off, M.sys.largest); end
end

M.STOCK_COUNT = M.sys.count;   -- (lib/failsafe: while sys.count is this, it reads the heap itself)

local function mb(kb) return (tonumber(kb) or 0) / 1024; end

---The heap's size now, KB (nil when it can't be read). No pcall: lib/failsafe's pcall calls this around each call.
function M.count()
    local kb = M.sys.count();
    if type(kb) == 'number' then return kb; end
    return nil;
end

---A tracked call at where grew the heap by grew KB (lib/failsafe calls this past JUMP).
function M.grew(where, grew)
    where = tostring(where);
    local p = M.parts[where];
    if not p then
        if M.nParts >= M.MAX_PARTS then return; end
        M.nParts = M.nParts + 1;
        p = { kb = 0, n = 0 };
        M.parts[where] = p;
    end
    p.n = p.n + 1;
    if grew > p.kb then
        local first = p.kb == 0;
        local tell = first or grew >= p.kb * 2;
        p.kb = grew;
        if tell then
            pcall(M.sys.log, 'memory: %s grew Lua memory by %.1f MB in one call (%.1f MB now)', where, mb(grew),
                mb(M.count()));
        end
    end
end

M.SPACE_EVERY = 1;           -- seconds between looks at the process's address space
M.SPACE_STEP = 64 * 1024;    -- KB: each new low of free address space this much under the last told is logged
M.spaceLow = nil;            -- KB: the least free address space seen
M.spaceTold = nil;

-- once a second: the game process's free address space; a new low each SPACE_STEP is logged
local function lookSpace(now)
    if M.spaceAt and now - M.spaceAt < M.SPACE_EVERY then return; end
    M.spaceAt = now;
    local ok, used, free, total = pcall(M.sys.space);
    if not ok or type(free) ~= 'number' then return; end
    M.spaceFree, M.spaceTotal = free, total;
    if not M.limitTold and type(total) == 'number' then
        M.limitTold = true;
        pcall(M.sys.log, 'memory: the game process has %.0f MB of address space in all%s', mb(total),
            total <= 2100 * 1024 and ' (not large-address-aware: 2 GB)' or '');
    end
    if not M.spaceLow or free < M.spaceLow then M.spaceLow = free; end
    if not M.spaceTold or free <= M.spaceTold - M.SPACE_STEP then
        M.spaceTold = free;
        pcall(M.sys.log, 'memory: the game process: %.0f MB of address space in use, %.0f MB free (Lua %.0f MB)',
            mb(used), mb(free), mb(M.count()));
    end
end

-- ---------------------------------------------------------------- the game's address space, budgeted

M.RESERVE = 128 * 1024;      -- KB free the game keeps: a big load that would leave less waits
M.FLOOR = 64 * 1024;         -- KB free under which nothing more is made, small or big
M.TIGHT = 384 * 1024;        -- KB free under which big pictures are made at half size and idle ones let go
M.BIG = 1024;                -- KB: a load this size or more is a big one
M.ZONE_SETTLE = 3;           -- seconds after a zone change before big loads again
M.LARGEST_EVERY = 1;         -- seconds the largest free block read is kept
M.SHED_LOW, M.SHED_TIGHT = 2, 10;   -- seconds between sheds while low, while tight
M.TELL_AGAIN = 30;           -- seconds before the same refusal is logged again
M.shedders = {};             -- name -> function (why): lets go of what isn't shown ('zone', 'low', 'tight');
                             -- returns how many it let go
M.holders = {};              -- name -> function (): KB of pictures it holds now (/xihq mem)

---The game's free address space now (KB) and in all, or nil when it can't be read (then nothing is refused).
function M.free()
    local ok, _, free, total = pcall(M.sys.space);
    if not ok or type(free) ~= 'number' then return nil; end
    return free, total;
end

---The largest free block (KB), read at most once a LARGEST_EVERY; nil when it can't be read.
function M.largest()
    local now = M.sys.now();
    if M.largestKb and M.largestAt and now - M.largestAt < M.LARGEST_EVERY then return M.largestKb; end
    local ok, kb = pcall(M.sys.largest);
    M.largestAt, M.largestKb = now, (ok and type(kb) == 'number') and kb or nil;
    return M.largestKb;
end

---'ok', 'tight' or 'low', from the free address space read at the last frame (or now).
function M.level(free)
    free = free or M.spaceFree or M.free();
    if type(free) ~= 'number' then return 'ok'; end
    if free < M.RESERVE then return 'low'; end
    if free < M.TIGHT then return 'tight'; end
    return 'ok';
end

---Whether between zones or just after (the game loading its zone).
function M.zoningNow()
    local ok, z = pcall(M.sys.zoning);
    if ok and z then return true; end
    return M.settleUntil ~= nil and M.sys.now() < M.settleUntil;
end

local function refuse(what, why, free)
    M.refused = (M.refused or 0) + 1;
    M.told = M.told or {};
    local key = tostring(what) .. '|' .. why;
    local now = M.sys.now();
    if not M.told[key] or now - M.told[key] >= M.TELL_AGAIN then
        M.told[key] = now;
        pcall(M.sys.log, 'memory: %s not made now (%s; the game process %s)', tostring(what), why,
            free and ('%.0f MB free'):format(mb(free)) or 'free space unknown');
    end
    if why ~= 'zoning' and not M.said then
        M.said = true;
        pcall(M.sys.say, 'The game is low on memory: some pictures are left out for now.');
    end
    return false, why;
end

---Whether a load of kb KB (what: for the log) may be made now. true, or false and why: 'zoning' (ask again
---after the zone change), 'low' (it would leave the game under RESERVE free, FLOOR for a small one),
---'fragmented' (no free block big enough), 'full' (XIHQ stopped for memory).
function M.room(kb, what)
    kb = tonumber(kb) or 0;
    if M.full then return refuse(what, 'full'); end
    local big = kb >= M.BIG;
    if big and M.zoningNow() then return refuse(what, 'zoning'); end
    local free = M.free();
    if not free then return true; end   -- can't tell: as before
    if free - kb < (big and M.RESERVE or M.FLOOR) then return refuse(what, 'low', free); end
    if big and free < M.TIGHT then
        local largest = M.largest();
        if largest and largest < kb * 2 then return refuse(what, 'fragmented', free); end
        M.largestAt = nil;   -- read again for the next one
    end
    return true;
end

-- A load refused is asked for again later: RETRY_FIRST seconds, twice as long each time it is refused again (at
-- most RETRY_MOST), sooner once the game has RISE more free than when it was refused. Between zones: in a second.
M.RETRY_FIRST, M.RETRY_MOST, M.RISE = 5, 60, 16 * 1024;

---When a load refused (why) is asked for again: a wait { n, at, free } after prev (the last one, or nil).
function M.later(prev, now, why)
    if why == 'zoning' then return { n = prev and prev.n or 0, at = now + 1, free = prev and prev.free }; end
    local n = (prev and prev.n or 0) + 1;
    return { n = n, at = now + math.min(M.RETRY_MOST, M.RETRY_FIRST * 2 ^ (n - 1)), free = M.free() };
end

---Whether a wait from M.later still holds at now (not yet its time, and free space hasn't risen since).
function M.waiting(w, now)
    if not w or now >= w.at then return false; end
    local f = M.spaceFree;
    if w.free and f and f >= w.free + M.RISE then return false; end
    return true;
end

---Every shedder told to let go of what isn't shown (why: 'zone', 'low' or 'tight'). Returns how many went.
function M.shed(why)
    M.shedAt = M.sys.now();
    local n = 0;
    for _, fn in pairs(M.shedders) do
        local ok, k = pcall(fn, why);
        if ok and type(k) == 'number' then n = n + k; end
    end
    return n;
end

-- each frame: a zone change starting sheds; while tight or low, a shed every few seconds
local function budget(now)
    local okZ, z = pcall(M.sys.zoning);
    z = okZ and z == true;
    if z and not M.wasZoning then
        M.settleUntil = nil;
        if M.shed('zone') > 0 then M.collectAt = now + 4; end   -- once what was let go may be freed
    elseif not z and M.wasZoning then
        M.settleUntil = now + M.ZONE_SETTLE;
    end
    M.wasZoning = z;
    local lv = M.level();
    local every = lv == 'low' and M.SHED_LOW or lv == 'tight' and M.SHED_TIGHT or nil;
    if every and not z and (not M.shedAt or now - M.shedAt >= every) then
        if M.shed(lv) > 0 and lv == 'low' then M.collectAt = now + 4; end
    end
    if M.collectAt and now >= M.collectAt then
        M.collectAt = nil;
        pcall(M.sys.collect);
    end
end

-- Lua's collector starts a cycle once the heap has grown to PAUSE% of what it kept after the last one: at
-- LuaJIT's 200 the heap (and the game's address space it takes) runs up to twice XIHQ's live data. While the
-- game is short of memory it starts sooner: a smaller heap at the cost of more collecting (a cycle was about
-- 7 ms, about 20 a minute at 200: 150 about twice as many, 120 five times).
M.PAUSE = { ok = 200, tight = 150, low = 120 };
M.pauseNow = nil;
M.sys.setpause = function (p) return collectgarbage('setpause', p); end
local function pace()
    local level = M.level();
    local want = M.PAUSE[level] or 200;
    if want == M.pauseNow then return; end
    M.pauseNow = want;
    M.sys.setpause(want);
    pcall(M.sys.log, 'memory: Lua collects when its heap reaches %d%% of what it kept (the game process %s)', want, level);
end

---d3d_present starting: nil, or 'full' when XIHQ must stop now (past HARD after a full collection).
function M.frame()
    if M.full then return 'full'; end
    M.frameAt = M.sys.now();   -- (modules/ui/gfx: when each picture was last drawn)
    pcall(lookSpace, M.frameAt);
    pcall(pace);
    pcall(budget, M.frameAt);
    local kb = M.count();
    if not kb then return nil; end
    if kb > M.peak then M.peak = kb; end
    if kb >= M.logged + M.STEP then
        M.logged = kb - kb % M.STEP;
        pcall(M.sys.log, 'memory: Lua memory %.0f MB', mb(kb));
    end
    if kb < M.SOFT then return nil; end
    local now = M.sys.now();
    if M.lastCollect and now - M.lastCollect < M.COLLECT_EVERY and kb < M.HARD then return nil; end
    M.lastCollect = now;
    pcall(M.sys.collect);
    local after = M.count() or kb;
    pcall(M.sys.log, 'memory: Lua memory %.0f MB: collected, %.0f MB after', mb(kb), mb(after));
    if after >= M.HARD then
        M.full = true;
        pcall(M.sys.log, 'memory: still %.0f MB (the most XIHQ lets itself have is %.0f MB): XIHQ stops', mb(after),
            mb(M.HARD));
        return 'full';
    end
    return nil;
end

M.OOM_AGAIN = 10;   -- seconds: out of memory twice within this, XIHQ stops
M.oomAt = nil;

---Whether an error is LuaJIT's out of memory ("not enough memory").
function M.isOom(err) return tostring(err):find('not enough memory', 1, true) ~= nil; end

---XIHQ's frame failed with err (caught by its pcall). Out of memory: a full collection, and 'full' (XIHQ must
---stop) when it happened before within OOM_AGAIN seconds. Anything else: nil.
function M.failed(err)
    if not M.isOom(err) then return nil; end
    local now = M.sys.now();
    local again = M.oomAt ~= nil and now - M.oomAt <= M.OOM_AGAIN;
    M.oomAt = now;
    pcall(M.sys.collect);
    local okS, used, free = pcall(M.sys.space);
    pcall(M.sys.log, 'memory: out of memory in a frame (Lua %.0f MB after a collection; the game process %s)%s',
        mb(M.count()), (okS and free) and ('%.0f MB free'):format(mb(free)) or '?', again and ': again, XIHQ stops' or '');
    if again then M.full = true; return 'full'; end
    return nil;
end

---/xihq mem: lines to say.
function M.report()
    local out = {};
    out[#out + 1] = ('XI:HQ Lua memory: %.0f MB now, %.0f MB at most this load.'):format(mb(M.count()), mb(M.peak));
    local okS, used, free, total = pcall(M.sys.space);
    if okS and type(free) == 'number' then
        out[#out + 1] = ('Game process: %.0f MB of address space in use, %.0f MB free (%.0f MB the least seen).'):format(
            mb(used), mb(free), mb(math.min(free, M.spaceLow or free)));
        local okL, largest = pcall(M.largest);   -- (read at most once a second)
        out[#out + 1] = ('  %s in all; largest free block %s; %s.'):format(
            type(total) == 'number' and ('%.0f MB'):format(mb(total)) or '?',
            okL and type(largest) == 'number' and ('%.0f MB'):format(mb(largest)) or '?',
            ({ ok = 'room to spare', tight = 'tight: big pictures at half size',
               low = 'low: big pictures left out' })[M.level(free)]);
    end
    local held = {};
    for name, fn in pairs(M.holders or {}) do
        local ok, kb = pcall(fn);
        if ok and type(kb) == 'number' then held[#held + 1] = ('%s %.1f MB'):format(name, mb(kb)); end
    end
    if #held > 0 then
        table.sort(held);
        out[#out + 1] = '  XI:HQ pictures: ' .. table.concat(held, ', ') .. '.';
    end
    if (M.refused or 0) > 0 then out[#out + 1] = ('  Loads held back for memory: %d.'):format(M.refused); end
    local list = {};
    for where, p in pairs(M.parts) do list[#list + 1] = { where = where, kb = p.kb, n = p.n }; end
    table.sort(list, function (a, b) return a.kb > b.kb; end);
    for i = 1, math.min(5, #list) do
        local p = list[i];
        out[#out + 1] = ('  %s: %.1f MB in one call (%d times past %d MB)'):format(p.where, mb(p.kb), p.n, mb(M.JUMP));
    end
    return out;
end

---Tests.
function M.clear()
    M.peak, M.logged, M.parts, M.nParts, M.lastCollect, M.full = 0, 0, {}, 0, nil, false;
    M.spaceLow, M.spaceTold, M.spaceAt, M.oomAt = nil, nil, nil, nil;
    M.spaceFree, M.spaceTotal, M.limitTold, M.largestAt, M.largestKb = nil, nil, nil, nil, nil;
    M.settleUntil, M.wasZoning, M.shedAt, M.collectAt, M.refused, M.told, M.said = nil, nil, nil, nil, nil, nil, nil;
    M.pauseNow = nil;
end

return M;
