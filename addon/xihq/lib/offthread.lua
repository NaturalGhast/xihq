--[[
* XIHQ - a Windows call made on a thread of its own, so the game never waits on it.
*
* Starting a program (CreateProcessA) can hold whoever calls it: an antivirus checking a program it hasn't seen
* before (seconds; minutes for some). From the game's thread that is a frozen game. So the call runs on a thread
* started at a few bytes of x86 (CODE, below): it calls the function with up to ten 32-bit arguments from a
* block, keeps its result and GetLastError there, and ends. The game looks at the thread each frame (WaitForSingleObject, 0 ms). No Lua
* runs on the other thread.
*
*   block: +0 the function, +4 how many arguments, +8.. the arguments (first to last), +48 its result,
*          +52 GetLastError, +56 the last error.
*
* The block, and every string and struct handed to a call (M.str, M.mem), is process heap, not Lua's memory: if
* XIHQ unloads while a call is still going, it still reads and writes somewhere valid (left behind, a few
* hundred bytes). The code is put in memory once a load and never freed, for the same reason.
*
* Works the same under Wine. In a process that isn't 32-bit (the tests) nothing is started: M.go says so.
--]]

local ffi = require('ffi');

local M = { MAX_ARGS = 10 };

-- push esi / mov esi,[esp+8] / mov ecx,[esi+4] / jecxz +7 / l: push [esi+ecx*4+4] / dec ecx / jnz l /
-- call [esi] / mov [esi+48],eax / call [esi+52] / mov [esi+56],eax / mov eax,[esi+48] / pop esi / ret 4
M.CODE = string.char(
    0x56, 0x8B, 0x74, 0x24, 0x08, 0x8B, 0x4E, 0x04, 0xE3, 0x07, 0xFF, 0x74, 0x8E, 0x04, 0x49, 0x75, 0xF9,
    0xFF, 0x16, 0x89, 0x46, 0x30, 0xFF, 0x56, 0x34, 0x89, 0x46, 0x38, 0x8B, 0x46, 0x30, 0x5E, 0xC2, 0x04, 0x00);
local BLOCK = 64;

for _, d in ipairs({
    'void* xihq_ot_LoadLibraryA(const char* name) __asm__("LoadLibraryA");',
    'void* xihq_ot_GetProcAddress(void* module, const char* name) __asm__("GetProcAddress");',
    'void* xihq_ot_VirtualAlloc(void* at, size_t n, uint32_t type, uint32_t protect) __asm__("VirtualAlloc");',
    'void* xihq_ot_CreateThread(void* attrs, size_t stack, void* start, void* param, uint32_t flags, uint32_t* id) __asm__("CreateThread");',
    'uint32_t xihq_ot_WaitForSingleObject(void* h, uint32_t ms) __asm__("WaitForSingleObject");',
    'int xihq_ot_CloseHandle(void* h) __asm__("CloseHandle");',
    'void* xihq_ot_GetProcessHeap(void) __asm__("GetProcessHeap");',
    'void* xihq_ot_HeapAlloc(void* heap, uint32_t flags, size_t n) __asm__("HeapAlloc");',
    'int xihq_ot_HeapFree(void* heap, uint32_t flags, void* p) __asm__("HeapFree");',
}) do pcall(ffi.cdef, d); end

-- ---------------------------------------------------------------- the system (stand-ins: the tests)

local C = ffi.C;
local code;   -- the code's address, once a load

M.sys = {
    is32 = function () return ffi.abi('32bit'); end,
    alloc = function (n) local p = C.xihq_ot_HeapAlloc(C.xihq_ot_GetProcessHeap(), 0x8, n); return p ~= nil and p or nil; end,
    free = function (p) C.xihq_ot_HeapFree(C.xihq_ot_GetProcessHeap(), 0, p); end,
    proc = function (dll, name)
        local mod = C.xihq_ot_LoadLibraryA(dll);
        if mod == nil then return nil; end
        local f = C.xihq_ot_GetProcAddress(mod, name);
        return f ~= nil and f or nil;
    end,
    code = function ()
        if code then return code; end
        local p = C.xihq_ot_VirtualAlloc(nil, 4096, 0x3000, 0x40);   -- MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE
        if p == nil then return nil; end
        ffi.copy(p, M.CODE, #M.CODE);
        code = p;
        return p;
    end,
    thread = function (start, param)
        local t = C.xihq_ot_CreateThread(nil, 0, start, param, 0, nil);
        return t ~= nil and t or nil;
    end,
    ended = function (t) return C.xihq_ot_WaitForSingleObject(t, 0) == 0; end,
    close = function (t) C.xihq_ot_CloseHandle(t); end,
};

local function u32(v)
    if v == nil or v == false then return 0; end
    if type(v) == 'number' then return v % 0x100000000; end
    return tonumber(ffi.cast('uint32_t', ffi.cast('uintptr_t', v)));
end

-- ---------------------------------------------------------------- a call

---A call being put together: memory for it comes from M.mem and M.str.
function M.new() return { mem = {} }; end

---n bytes of zeroed heap memory, kept until the call is freed (nil: out of memory).
function M.mem(job, n)
    local p = M.sys.alloc(n);
    if p then job.mem[#job.mem + 1] = p; end
    return p;
end

---A string as heap memory (a C string), kept until the call is freed.
function M.str(job, s)
    s = tostring(s);
    local p = M.mem(job, #s + 1);
    if p then ffi.copy(p, s, #s); end
    return p;
end

---Starts dll's function name with args (numbers, pointers; false: 0; no gaps) on a thread of its own.
---Returns true, or false and why (then nothing runs).
function M.go(job, dll, name, args)
    if not M.sys.is32() then return false, 'not a 32-bit process'; end
    if #args > M.MAX_ARGS then return false, 'too many arguments'; end
    local fn = M.sys.proc(dll, name);
    if not fn then return false, name .. ' not found'; end
    local gle = M.sys.proc('kernel32.dll', 'GetLastError');
    local start = M.sys.code();
    local b = M.mem(job, BLOCK);
    if not start or not b or not gle then return false, 'out of memory'; end
    local w = ffi.cast('uint32_t*', b);
    w[0], w[1] = u32(fn), #args;
    for i = 1, M.MAX_ARGS do
        local a = args[i];
        if a ~= nil and type(a) ~= 'number' and type(a) ~= 'boolean' and type(a) ~= 'cdata' then
            return false, 'argument ' .. i .. ' is a ' .. type(a);
        end
        if i <= #args then w[1 + i] = u32(a); end
    end
    w[13] = u32(gle);
    local t = M.sys.thread(start, b);
    if not t then return false, 'could not start a thread'; end
    job.block, job.thread = w, t;
    return true;
end

---nil while the call runs; then its result and the last error (32-bit numbers).
function M.result(job)
    if job.done then return job.result, job.err; end
    if not job.thread then return nil; end
    if not M.sys.ended(job.thread) then return nil; end
    M.sys.close(job.thread);
    job.thread, job.done = nil, true;
    job.result, job.err = tonumber(job.block[12]), tonumber(job.block[14]);
    return job.result, job.err;
end

---Gives the call's memory back. A call still running keeps it (left behind): returns false then.
function M.free(job)
    if job.thread and not M.result(job) then
        M.sys.close(job.thread);
        job.thread = nil;
        job.mem = {};
        return false;
    end
    for _, p in ipairs(job.mem) do M.sys.free(p); end
    job.mem, job.block = {}, nil;
    return true;
end

return M;
