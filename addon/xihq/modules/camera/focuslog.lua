--[[
* XIHQ - how the window came to the front or left it, for the debug log (/xihq debug).
*
* With debug on, the line that says the window went to the background or came back to the front also says
* where the cursor was (over the game or elsewhere), what was held, the last mouse message the window got and
* how long before, and which program had the front: the one it went to, or the one it came back from. A window
* that comes back without a click (a release that lands on it, another program bringing it up) shows there.
* Only the program's file name is logged. Nothing is read with debug off.
--]]

local ffi = require('ffi');
local bit = require('bit');

local F = {
    last = nil,    -- { msg, t }: the last mouse message the window got
    other = nil,   -- the program in front while the window is in the background (its file name)
    otherHwnd = nil,
};

pcall(ffi.cdef, [[
typedef struct { long x; long y; } xihq_fl_pt;
void* xihq_fl_GetForegroundWindow(void) __asm__("GetForegroundWindow");
uint32_t xihq_fl_GetWindowThreadProcessId(void* hwnd, uint32_t* pid) __asm__("GetWindowThreadProcessId");
uint32_t xihq_fl_GetCurrentProcessId(void) __asm__("GetCurrentProcessId");
void* xihq_fl_OpenProcess(uint32_t access, int inherit, uint32_t pid) __asm__("OpenProcess");
int xihq_fl_QueryFullProcessImageNameA(void* h, uint32_t flags, char* name, uint32_t* size) __asm__("QueryFullProcessImageNameA");
int xihq_fl_CloseHandle(void* h) __asm__("CloseHandle");
int xihq_fl_GetCursorPos(xihq_fl_pt* p) __asm__("GetCursorPos");
void* xihq_fl_WindowFromPoint(xihq_fl_pt p) __asm__("WindowFromPoint");
void* xihq_fl_GetAncestor(void* hwnd, uint32_t flags) __asm__("GetAncestor");
short xihq_fl_GetAsyncKeyState(int vKey) __asm__("GetAsyncKeyState");
]]);

local C = ffi.C;

local function num(h) return h == nil and 0 or tonumber(ffi.cast('uintptr_t', h)); end

-- In a table tests replace.
F.sys = {
    now = os.clock,
    -- the window in front (a number, 0 for none)
    fg = function () return num(C.xihq_fl_GetForegroundWindow()); end,
    -- the file name of the program a window belongs to ('the game' for its own, '?' when it can't be read)
    exe = function (hwnd)
        local pid = ffi.new('uint32_t[1]');
        C.xihq_fl_GetWindowThreadProcessId(ffi.cast('void*', hwnd), pid);
        if pid[0] == 0 then return '?'; end
        if pid[0] == C.xihq_fl_GetCurrentProcessId() then return 'the game'; end
        local h = C.xihq_fl_OpenProcess(0x1000, 0, pid[0]);   -- PROCESS_QUERY_LIMITED_INFORMATION
        if h == nil then return ('pid %d'):format(pid[0]); end
        local buf, size = ffi.new('char[520]'), ffi.new('uint32_t[1]', 520);
        local ok = C.xihq_fl_QueryFullProcessImageNameA(h, 0, buf, size) ~= 0;
        C.xihq_fl_CloseHandle(h);
        if not ok then return ('pid %d'):format(pid[0]); end
        return ffi.string(buf, size[0]):match('([^\\/]+)$') or '?';
    end,
    cursor = function ()
        local p = ffi.new('xihq_fl_pt');
        if C.xihq_fl_GetCursorPos(p) == 0 then return nil; end
        return tonumber(p.x), tonumber(p.y);
    end,
    -- the top-level window under a screen point (a number)
    under = function (x, y)
        local p = ffi.new('xihq_fl_pt'); p.x, p.y = x, y;
        local w = C.xihq_fl_WindowFromPoint(p);
        if w == nil then return 0; end
        return num(C.xihq_fl_GetAncestor(w, 2));   -- GA_ROOT
    end,
    game = function () return AshitaCore:GetProperties():GetFinalFantasyHwnd(); end,
    held = function (vk) return bit.band(C.xihq_fl_GetAsyncKeyState(vk), 0x8000) ~= 0; end,
};

local MSG = { [0x200] = 'move', [0x201] = 'L down', [0x202] = 'L up', [0x203] = 'L double', [0x204] = 'R down',
    [0x205] = 'R up', [0x206] = 'R double', [0x207] = 'M down', [0x208] = 'M up', [0x209] = 'M double',
    [0x20A] = 'wheel', [0x20B] = 'X down', [0x20C] = 'X up', [0x20E] = 'wheel' };
local KEYS = { { 0x01, 'LMB' }, { 0x02, 'RMB' }, { 0x04, 'MMB' }, { 0x05, 'X1' }, { 0x06, 'X2' }, { 0x12, 'Alt' },
    { 0x09, 'Tab' }, { 0x5B, 'Win' }, { 0x5C, 'Win' }, { 0x11, 'Ctrl' }, { 0x10, 'Shift' } };

---A mouse message the window got (every one, before XIHQ's handling).
function F.mouse(msg)
    F.last = { msg = msg, t = F.sys.now() };
end

---Each frame with debug on while the window is in the background: which program has the front.
function F.watch()
    local okF, fg = pcall(F.sys.fg);
    if not okF or fg == F.otherHwnd then return; end
    F.otherHwnd = fg;
    if fg == 0 then F.other = 'nothing'; return; end
    local okE, name = pcall(F.sys.exe, fg);
    F.other = okE and name or '?';
end

---What goes after "window in front" / "window in the background" in the debug log.
function F.detail(front)
    local parts = {};
    local okC, x, y = pcall(F.sys.cursor);
    if okC and x then
        local where = '';
        local okU, w = pcall(F.sys.under, x, y);
        local okG, g = pcall(F.sys.game);
        if okU and okG and g then where = (w == tonumber(g)) and ' over the game' or ' elsewhere'; end
        parts[#parts + 1] = ('cursor %d,%d%s'):format(x, y, where);
    end
    local held, seen = {}, {};
    for _, k in ipairs(KEYS) do
        local okH, h = pcall(F.sys.held, k[1]);
        if okH and h and not seen[k[2]] then held[#held + 1] = k[2]; seen[k[2]] = true; end
    end
    parts[#parts + 1] = #held > 0 and ('held ' .. table.concat(held, ' ')) or 'nothing held';
    if F.last then
        local ms = math.floor((F.sys.now() - F.last.t) * 1000 + 0.5);
        parts[#parts + 1] = ('last mouse message %s %d ms before'):format(MSG[F.last.msg] or ('0x%X'):format(F.last.msg), ms);
    else
        parts[#parts + 1] = 'no mouse message yet';
    end
    if front then
        parts[#parts + 1] = 'from ' .. (F.other or '?');
        F.other, F.otherHwnd = nil, nil;
    else
        F.otherHwnd = nil;
        F.watch();
        parts[#parts + 1] = 'to ' .. (F.other or '?');
    end
    return ' (' .. table.concat(parts, '; ') .. ')';
end

return F;
