--[[
* Windows' cursor given back on the game window's thread, from any thread (unload: Ashita runs /addon unload on its
* command thread, where ShowCursor and SetCursor reach that thread's count and shape, not the window's; and once
* XIHQ is gone nothing of it runs on the window's thread again).
*
* A one-shot window procedure put in front of the window's own (SetWindowLong GWL_WNDPROC, allowed from any thread of
* the process). At the window's next message (a WM_NULL posted wakes it) it shows the cursor (ShowCursor until the
* count is 0, as cursor.lua's countToZero), lets it out of any rectangle, gives it the arrow if it has no shape (the
* game sets its own), puts the window's procedure back if nobody has put another in front since, and hands the
* message on. All of it native code in memory of its own that outlives the add-on's Lua state (never freed: a few
* hundred bytes, once an unload; left in a chain, it only hands messages on).
*
* Measured in game (XI Forever, 2026-12-11): a WH_GETMESSAGE hook on the window's thread (1c4ff2d) is set but never
* runs there, though the window's messages are taken and handed to its procedure; the count stayed at -1. ShowCursor
* on the window's thread brings it back. (AttachThreadInput is no way round it: ShowCursor while attached is undone
* on detaching, measured 2026-12-09.)
*
* Game calls owed to its own thread go first in the same procedure (M.owe): the game's SetConfig, whose callbacks act
* on the game's state (edge panning back on at unload).
*
* x86 (the game is 32-bit). Block: +0 done (a byte: 1 once run), +4 the window's own procedure, +16 this one.
]]--

local ffi = require('ffi');

local M = {};

pcall(ffi.cdef, [[
void* xihq_cb_VirtualAlloc(void* addr, size_t size, uint32_t type, uint32_t protect) __asm__("VirtualAlloc");
void* xihq_cb_GetModuleHandleA(const char* name) __asm__("GetModuleHandleA");
void* xihq_cb_GetProcAddress(void* module, const char* name) __asm__("GetProcAddress");
int xihq_cb_IsWindowUnicode(void* hwnd) __asm__("IsWindowUnicode");
intptr_t xihq_cb_GetWindowLongA(void* hwnd, int i) __asm__("GetWindowLongA");
intptr_t xihq_cb_GetWindowLongW(void* hwnd, int i) __asm__("GetWindowLongW");
intptr_t xihq_cb_SetWindowLongA(void* hwnd, int i, intptr_t v) __asm__("SetWindowLongA");
intptr_t xihq_cb_SetWindowLongW(void* hwnd, int i, intptr_t v) __asm__("SetWindowLongW");
int xihq_cb_PostMessageA(void* hwnd, uint32_t msg, uintptr_t w, intptr_t l) __asm__("PostMessageA");
]]);

local PROC_AT = 16;   -- this procedure's place in the block
local GWL_WNDPROC = -4;
M.SIZE = 512;
-- user32's, by the window's kind (IsWindowUnicode): the A or W GetWindowLong, SetWindowLong, CallWindowProc
M.USER32 = { 'ShowCursor', 'ClipCursor', 'LoadCursorA', 'SetCursor', 'GetCursor', 'GetWindowLongA', 'GetWindowLongW',
    'SetWindowLongA', 'SetWindowLongW', 'CallWindowProcA', 'CallWindowProcW' };

local function u32(n)
    n = n % 4294967296;
    return string.char(n % 256, math.floor(n / 256) % 256, math.floor(n / 65536) % 256, math.floor(n / 16777216) % 256);
end

-- A tiny assembler: bytes from `at`, jumps to labels filled in at the end (short: jump8, near: jump32).
local function asm(at)
    local A = { parts = {}, labels = {}, fixes = {}, n = at, at = at };
    function A.emit(s) A.parts[#A.parts + 1] = s; A.n = A.n + #s; end
    function A.label(name) A.labels[name] = A.n; end
    function A.jump8(op, name) A.emit(string.char(op, 0)); A.fixes[#A.fixes + 1] = { at = A.n - 1, name = name, size = 1 }; end
    function A.jump32(op, name)   -- jcc rel32 (0F 8x)
        A.emit(string.char(0x0F, op + 0x10, 0, 0, 0, 0)); A.fixes[#A.fixes + 1] = { at = A.n - 4, name = name, size = 4 };
    end
    function A.call(addr) A.emit('\184' .. u32(addr) .. '\255\208'); end   -- mov eax, addr; call eax
    function A.bytes()
        local code = table.concat(A.parts);
        local b = {};
        for i = 1, #code do b[i] = code:byte(i); end
        for _, f in ipairs(A.fixes) do
            local rel = A.labels[f.name] - (f.at + f.size);
            if f.size == 1 then
                assert(rel >= -128 and rel <= 127, 'short jump out of reach');
                b[f.at - A.at + 1] = rel % 256;
            else
                local s = u32(rel);
                for k = 1, 4 do b[f.at - A.at + k] = s:byte(k); end
            end
        end
        local out = {};
        for i, v in ipairs(b) do out[i] = string.char(v); end
        return table.concat(out);
    end
    return A;
end

---The block's bytes for base (its address), a (the functions' addresses: M.USER32), wide (the window is Unicode: the
---W functions) and calls (__cdecl f(x, y): { { f, x, y } }, made first): the procedure at base + 16.
function M.block(base, a, wide, calls)
    local done, prev, proc = base, base + 4, base + PROC_AT;
    local K = wide and 'W' or 'A';
    -- LRESULT CALLBACK (HWND, UINT, WPARAM, LPARAM)
    local P = asm(PROC_AT);
    P.emit('\85\139\236\86');                                 -- push ebp; mov ebp, esp; push esi
    P.emit('\128\61' .. u32(done) .. '\0'); P.jump32(0x75, 'pass');   -- cmp byte [done], 0; jne pass (once)
    P.emit('\198\5' .. u32(done) .. '\1');                    -- mov byte [done], 1
    for _, c in ipairs(calls or {}) do                        -- the game's calls owed: f(x, y), __cdecl
        P.emit('\104' .. u32(c[3]) .. '\104' .. u32(c[2])); P.call(c[1]); P.emit('\131\196\8');   -- add esp, 8
    end
    P.emit('\190' .. u32(20));                                -- mov esi, 20 (at most 20 steps, as cursor.lua)
    P.label('show');
    P.emit('\106\1'); P.call(a.ShowCursor);                   -- ShowCursor(TRUE)
    P.emit('\133\192'); P.jump8(0x7D, 'shown');               -- test eax, eax; jge shown
    P.emit('\78'); P.jump8(0x75, 'show');                     -- dec esi; jnz show
    P.label('shown');
    P.emit('\133\192'); P.jump8(0x7E, 'clip');                -- test eax, eax; jle clip
    P.emit('\106\0'); P.call(a.ShowCursor);                   -- above 0: one back (it was shown already)
    P.label('clip');
    P.emit('\106\0'); P.call(a.ClipCursor);                   -- ClipCursor(NULL)
    P.call(a.GetCursor);                                      -- a shape? (the game's own, usually)
    P.emit('\133\192'); P.jump8(0x75, 'back');                -- test eax, eax; jnz back
    P.emit('\104' .. u32(32512) .. '\106\0'); P.call(a.LoadCursorA);   -- LoadCursorA(NULL, IDC_ARROW)
    P.emit('\80'); P.call(a.SetCursor);                       -- SetCursor(it)
    P.label('back');                                          -- the window's own procedure back, if still ours
    P.emit('\106\252\255\117\8'); P.call(a['GetWindowLong' .. K]);   -- GetWindowLong(hwnd, GWL_WNDPROC)
    P.emit('\61' .. u32(proc)); P.jump8(0x75, 'pass');        -- cmp eax, proc; jne pass
    P.emit('\255\53' .. u32(prev) .. '\106\252\255\117\8'); P.call(a['SetWindowLong' .. K]);   -- (hwnd, -4, [prev])
    P.label('pass');                                          -- CallWindowProc([prev], hwnd, msg, wparam, lparam)
    P.emit('\255\117\20\255\117\16\255\117\12\255\117\8\255\53' .. u32(prev)); P.call(a['CallWindowProc' .. K]);
    P.emit('\94\93\194\16\0');                                -- pop esi; pop ebp; ret 16
    local block = string.rep('\0', PROC_AT) .. P.bytes();
    assert(#block <= M.SIZE, 'block too long');
    return block;
end

local function addresses()
    local a = {};
    local mod = ffi.C.xihq_cb_GetModuleHandleA('user32.dll');
    if mod == nil then return nil; end
    for _, name in ipairs(M.USER32) do
        local p = ffi.C.xihq_cb_GetProcAddress(mod, name);
        if p == nil then return nil; end
        a[name] = tonumber(ffi.cast('uintptr_t', p));
    end
    return a;
end

-- In a table tests replace.
M.sys = {
    is32 = function () return ffi.abi('32bit'); end,
    addresses = addresses,
    alloc = function (n) return ffi.C.xihq_cb_VirtualAlloc(nil, n, 0x3000, 0x40); end,   -- commit+reserve, RWX
    wide = function (hwnd) return ffi.C.xihq_cb_IsWindowUnicode(hwnd) ~= 0; end,
    -- the window's procedure now, and put in its place (returns the one it replaced; 0: failed)
    getProc = function (hwnd, wide)
        return tonumber(ffi.cast('uint32_t', (wide and ffi.C.xihq_cb_GetWindowLongW or ffi.C.xihq_cb_GetWindowLongA)(hwnd, GWL_WNDPROC)));
    end,
    setProc = function (hwnd, wide, p)
        local v = ffi.cast('intptr_t', ffi.cast('uint32_t', p));
        return tonumber(ffi.cast('uint32_t', (wide and ffi.C.xihq_cb_SetWindowLongW or ffi.C.xihq_cb_SetWindowLongA)(hwnd, GWL_WNDPROC, v)));
    end,
    wake = function (hwnd) return ffi.C.xihq_cb_PostMessageA(hwnd, 0, 0, 0) ~= 0; end,   -- WM_NULL
};

-- Calls owed to the game's thread: { f, x, y, fallback }, made there before the cursor's (M.restore). Not made there
-- (the procedure not put in), each fallback runs here instead.
M.owed = {};

---A __cdecl f(x, y) of the game's to make on its window's thread at the next M.restore; fallback() if it can't be.
function M.owe(f, x, y, fallback)
    M.owed[#M.owed + 1] = { f, x, y, fallback };
end

---Windows' cursor given back on hwnd's thread, from another, after the calls owed: true once the procedure is in,
---or nil and why not (the calls' fallbacks then made here).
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
    if not s.is32() then return nil, 'not 32-bit'; end
    local a = s.addresses();
    if not a then return nil, 'no user32'; end
    local wide = s.wide(hwnd) == true;
    local prev = s.getProc(hwnd, wide);
    if not prev or prev == 0 then return nil, 'no window procedure'; end
    local mem = s.alloc(M.SIZE);
    if mem == nil or not mem then return nil, 'no memory'; end
    local base = tonumber(ffi.cast('uintptr_t', mem));
    local p = ffi.cast('uint8_t*', mem);
    local bytes = M.block(base, a, wide, calls);
    ffi.copy(p, bytes, #bytes);
    ffi.cast('uint32_t*', p + 4)[0] = prev;   -- the window's own, before this one can be called
    local was = s.setProc(hwnd, wide, base + PROC_AT);
    if not was or was == 0 then return nil, 'window procedure not set'; end
    if was ~= prev then ffi.cast('uint32_t*', p + 4)[0] = was; end   -- (changed in between: the one really replaced)
    s.wake(hwnd);
    return true;
end

return M;
