--[[
* Windows' cursor given back on the game window's thread, from any thread (unload: Ashita runs /addon unload on its
* command thread, where ShowCursor and SetCursor reach that thread's count and shape, not the window's; and once
* XIHQ is gone nothing of it runs on the window's thread again).
*
* A one-shot message hook (WH_GETMESSAGE) on the window's thread. At the window's next message it shows the cursor
* (ShowCursor until the count is 0, as cursor.lua's countToZero), lets it out of any rectangle, gives it the arrow
* (the game sets its own at the next WM_SETCURSOR), and takes itself off. Set from a thread of its own (CreateThread)
* that waits up to 10 s for it to have run: a hook goes with the thread that set it, and Ashita's may not stay. A
* WM_NULL posted wakes the window's thread at once. All of it native code in memory of its own that outlives the
* add-on's Lua state (never freed: a few hundred bytes, once an unload).
* (AttachThreadInput is no way round it: ShowCursor while attached is undone on detaching, measured 2026-12-09.)
*
* Game calls owed to its own thread go first in the same hook (M.owe): the game's SetConfig, whose callbacks act on
* the game's state (edge panning back on at unload: run on Ashita's thread, the cursor was gone after).
*
* x86 (the game is 32-bit). Block: +0 done (a byte: 1 until armed, 1 again once run), +4 the hook's handle,
* +16 the hook procedure, then the thread's.
]]--

local ffi = require('ffi');

local M = {};

pcall(ffi.cdef, [[
void* xihq_cb_VirtualAlloc(void* addr, size_t size, uint32_t type, uint32_t protect) __asm__("VirtualAlloc");
void* xihq_cb_GetModuleHandleA(const char* name) __asm__("GetModuleHandleA");
void* xihq_cb_GetProcAddress(void* module, const char* name) __asm__("GetProcAddress");
void* xihq_cb_CreateThread(void* attr, size_t stack, void* proc, void* param, uint32_t flags, uint32_t* id) __asm__("CreateThread");
int xihq_cb_CloseHandle(void* h) __asm__("CloseHandle");
uint32_t xihq_cb_GetWindowThreadProcessId(void* hwnd, uint32_t* pid) __asm__("GetWindowThreadProcessId");
]]);

local HOOK_AT = 16;   -- the hook procedure's place in the block
M.SIZE = 512;
M.USER32 = { 'ShowCursor', 'ClipCursor', 'LoadCursorA', 'SetCursor', 'UnhookWindowsHookEx', 'CallNextHookEx',
    'SetWindowsHookExA', 'PostMessageA' };
M.KERNEL32 = { 'Sleep' };

local function u32(n)
    n = n % 4294967296;
    return string.char(n % 256, math.floor(n / 256) % 256, math.floor(n / 65536) % 256, math.floor(n / 16777216) % 256);
end

-- A tiny assembler: bytes from `at`, short jumps to labels filled in at the end.
local function asm(at)
    local A = { parts = {}, labels = {}, fixes = {}, n = at, at = at };
    function A.emit(s) A.parts[#A.parts + 1] = s; A.n = A.n + #s; end
    function A.label(name) A.labels[name] = A.n; end
    function A.jump8(op, name) A.emit(string.char(op, 0)); A.fixes[#A.fixes + 1] = { at = A.n - 1, name = name }; end
    function A.call(addr) A.emit('\184' .. u32(addr) .. '\255\208'); end   -- mov eax, addr; call eax
    function A.bytes()
        local code = table.concat(A.parts);
        local b = {};
        for i = 1, #code do b[i] = code:byte(i); end
        for _, f in ipairs(A.fixes) do
            local rel = A.labels[f.name] - (f.at + 1);
            assert(rel >= -128 and rel <= 127, 'short jump out of reach');
            b[f.at - A.at + 1] = rel % 256;
        end
        local out = {};
        for i, v in ipairs(b) do out[i] = string.char(v); end
        return table.concat(out);
    end
    return A;
end

---The block's bytes for base (its address), a (the functions' addresses: M.USER32, M.KERNEL32), the window's thread,
---the window, and calls (__cdecl f(x, y): { { f, x, y } }, made first): the hook procedure at base + 16, the thread's
---at base + the second value returned.
function M.block(base, a, thread, hwnd, calls)
    local done, hook = base, base + 4;
    -- the hook: LRESULT CALLBACK (int code, WPARAM, LPARAM)
    local H = asm(HOOK_AT);
    H.emit('\85\139\236\86');                                 -- push ebp; mov ebp, esp; push esi
    H.emit('\131\125\8\0'); H.jump8(0x7C, 'pass');            -- cmp dword [ebp+8], 0; jl pass (code < 0: not ours)
    H.emit('\128\61' .. u32(done) .. '\0'); H.jump8(0x75, 'pass');   -- cmp byte [done], 0; jne pass (once, armed)
    for _, c in ipairs(calls or {}) do                        -- the game's calls owed: f(x, y), __cdecl
        H.emit('\104' .. u32(c[3]) .. '\104' .. u32(c[2])); H.call(c[1]); H.emit('\131\196\8');   -- add esp, 8
    end
    H.emit('\190' .. u32(20));                                -- mov esi, 20 (at most 20 steps, as cursor.lua)
    H.label('show');
    H.emit('\106\1'); H.call(a.ShowCursor);                   -- ShowCursor(TRUE)
    H.emit('\133\192'); H.jump8(0x7D, 'shown');               -- test eax, eax; jge shown
    H.emit('\78'); H.jump8(0x75, 'show');                     -- dec esi; jnz show
    H.label('shown');
    H.emit('\133\192'); H.jump8(0x7E, 'clip');                -- test eax, eax; jle clip
    H.emit('\106\0'); H.call(a.ShowCursor);                   -- above 0: one back (it was shown already)
    H.label('clip');
    H.emit('\106\0'); H.call(a.ClipCursor);                   -- ClipCursor(NULL)
    H.emit('\104' .. u32(32512) .. '\106\0'); H.call(a.LoadCursorA);   -- LoadCursorA(NULL, IDC_ARROW)
    H.emit('\80'); H.call(a.SetCursor);                       -- SetCursor(it)
    H.emit('\255\53' .. u32(hook)); H.call(a.UnhookWindowsHookEx);   -- off again
    H.emit('\198\5' .. u32(done) .. '\1');                    -- mov byte [done], 1 (its thread may go)
    H.label('pass');
    H.emit('\255\117\16\255\117\12\255\117\8\255\53' .. u32(hook)); H.call(a.CallNextHookEx);
    H.emit('\94\93\194\12\0');                                -- pop esi; pop ebp; ret 12
    local hookCode = H.bytes();
    -- the thread: DWORD WINAPI (LPVOID)
    local T0 = HOOK_AT + #hookCode;
    T0 = T0 + (16 - T0 % 16) % 16;
    local T = asm(T0);
    T.emit('\86');                                            -- push esi
    T.emit('\104' .. u32(thread) .. '\106\0\104' .. u32(base + HOOK_AT) .. '\106\3');   -- (thread, NULL, proc, WH_GETMESSAGE)
    T.call(a.SetWindowsHookExA);
    T.emit('\163' .. u32(hook));                              -- mov [hook], eax
    T.emit('\133\192'); T.jump8(0x74, 'out');                 -- test eax, eax; jz out
    T.emit('\198\5' .. u32(done) .. '\0');                    -- mov byte [done], 0 (armed: its handle is there)
    T.emit('\106\0\106\0\106\0\104' .. u32(hwnd)); T.call(a.PostMessageA);   -- PostMessageA(hwnd, WM_NULL, 0, 0)
    T.emit('\190' .. u32(200));                               -- mov esi, 200 (10 s)
    T.label('wait');
    T.emit('\128\61' .. u32(done) .. '\0'); T.jump8(0x75, 'out');   -- cmp byte [done], 0; jne out (it ran)
    T.emit('\106\50'); T.call(a.Sleep);                       -- Sleep(50)
    T.emit('\78'); T.jump8(0x75, 'wait');                     -- dec esi; jnz wait
    T.label('out');
    T.emit('\94\51\192\194\4\0');                             -- pop esi; xor eax, eax; ret 4
    local threadCode = T.bytes();
    local block = '\1' .. string.rep('\0', HOOK_AT - 1) .. hookCode .. string.rep('\204', T0 - HOOK_AT - #hookCode)
        .. threadCode;
    assert(#block <= M.SIZE, 'block too long');
    return block, T0;
end

local function addresses()
    local a = {};
    for dll, names in pairs({ ['user32.dll'] = M.USER32, ['kernel32.dll'] = M.KERNEL32 }) do
        local mod = ffi.C.xihq_cb_GetModuleHandleA(dll);
        if mod == nil then return nil; end
        for _, name in ipairs(names) do
            local p = ffi.C.xihq_cb_GetProcAddress(mod, name);
            if p == nil then return nil; end
            a[name] = tonumber(ffi.cast('uintptr_t', p));
        end
    end
    return a;
end

-- In a table tests replace.
M.sys = {
    is32 = function () return ffi.abi('32bit'); end,
    addresses = addresses,
    alloc = function (n) return ffi.C.xihq_cb_VirtualAlloc(nil, n, 0x3000, 0x40); end,   -- commit+reserve, RWX
    thread = function (hwnd) return ffi.C.xihq_cb_GetWindowThreadProcessId(hwnd, nil); end,
    start = function (proc)
        local h = ffi.C.xihq_cb_CreateThread(nil, 0, proc, nil, 0, nil);
        if h == nil then return false; end
        ffi.C.xihq_cb_CloseHandle(h);
        return true;
    end,
};

-- Calls owed to the game's thread: { f, x, y, fallback }, made there before the cursor's (M.restore). Not made there
-- (no hook set), each fallback runs here instead.
M.owed = {};

---A __cdecl f(x, y) of the game's to make on its window's thread at the next M.restore; fallback() if it can't be.
function M.owe(f, x, y, fallback)
    M.owed[#M.owed + 1] = { f, x, y, fallback };
end

---Windows' cursor given back on hwnd's thread, from another, after the calls owed: true once its thread is going, or
---nil and why not (the calls' fallbacks then made here).
function M.restore(hwnd)
    local owed = M.owed;
    M.owed = {};
    local ok, why = M.restoreWith(hwnd, owed);
    if not ok then
        for _, c in ipairs(owed) do if c[4] then pcall(c[4]); end end
    end
    return ok, why;
end

function M.restoreWith(hwnd, calls)
    local s = M.sys;
    if hwnd == nil then return nil, 'no window'; end
    local thread = s.thread(hwnd);
    if not thread or thread == 0 then return nil, 'no thread'; end
    if not s.is32() then return nil, 'not 32-bit'; end
    local a = s.addresses();
    if not a then return nil, 'no user32'; end
    local mem = s.alloc(M.SIZE);
    if mem == nil or not mem then return nil, 'no memory'; end
    local p = ffi.cast('uint8_t*', mem);
    local bytes, at = M.block(tonumber(ffi.cast('uintptr_t', mem)), a, thread, tonumber(ffi.cast('uintptr_t', hwnd)), calls);
    ffi.copy(p, bytes, #bytes);
    if not s.start(p + at) then return nil, 'no thread started'; end
    return true;
end

return M;
