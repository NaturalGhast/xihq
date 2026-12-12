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
    count   = function () return collectgarbage('count'); end,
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
int xihq_mw_GlobalMemoryStatusEx(xihq_mw_status* s) __asm__("GlobalMemoryStatusEx");
]]);
        local s = ffi.new('xihq_mw_status');
        s.dwLength = ffi.sizeof(s);
        if ffi.C.xihq_mw_GlobalMemoryStatusEx(s) == 0 then return nil; end
        local total, free = tonumber(s.ullTotalVirtual) / 1024, tonumber(s.ullAvailVirtual) / 1024;
        return total - free, free;
    end,
};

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
    local ok, used, free = pcall(M.sys.space);
    if not ok or type(free) ~= 'number' then return; end
    if not M.spaceLow or free < M.spaceLow then M.spaceLow = free; end
    if not M.spaceTold or free <= M.spaceTold - M.SPACE_STEP then
        M.spaceTold = free;
        pcall(M.sys.log, 'memory: the game process: %.0f MB of address space in use, %.0f MB free (Lua %.0f MB)',
            mb(used), mb(free), mb(M.count()));
    end
end

---d3d_present starting: nil, or 'full' when XIHQ must stop now (past HARD after a full collection).
function M.frame()
    if M.full then return 'full'; end
    pcall(lookSpace, M.sys.now());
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
    local okS, used, free = pcall(M.sys.space);
    if okS and type(free) == 'number' then
        out[#out + 1] = ('Game process: %.0f MB of address space in use, %.0f MB free (%.0f MB the least seen).'):format(
            mb(used), mb(free), mb(math.min(free, M.spaceLow or free)));
    end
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
end

return M;
