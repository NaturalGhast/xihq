--[[
* XIHQ - the system's Open box (comdlg32's GetOpenFileNameW), without stopping the game.
*
* The box is modal: whoever calls GetOpenFileNameW waits until it closes. So it isn't called from the game's
* thread: a thread of its own is started right at GetOpenFileNameW (a thread's start and GetOpenFileNameW
* both take one pointer and return a 32-bit value, both __stdcall), and the game polls that thread each frame.
* No Lua runs on the other thread. The box has no owner window, so the game keeps its input and keeps
* drawing; the box comes up in front (Alt+Tab finds it if the game is full screen).
*
* Everything the box writes into lives in memory from the process heap, not Lua's: if XIHQ is unloaded with
* the box still open, the box still writes somewhere valid (those few KB are left behind).
*
* Works the same under Wine (its comdlg32 has the call).
--]]

local ffi = require('ffi');
local wfs = require('lib.wfs');

for _, d in ipairs({
    [[typedef struct {
        uint32_t lStructSize; void* hwndOwner; void* hInstance; const uint16_t* lpstrFilter; uint16_t* lpstrCustomFilter;
        uint32_t nMaxCustFilter; uint32_t nFilterIndex; uint16_t* lpstrFile; uint32_t nMaxFile; uint16_t* lpstrFileTitle;
        uint32_t nMaxFileTitle; const uint16_t* lpstrInitialDir; const uint16_t* lpstrTitle; uint32_t Flags;
        uint16_t nFileOffset; uint16_t nFileExtension; const uint16_t* lpstrDefExt; intptr_t lCustData; void* lpfnHook;
        const uint16_t* lpTemplateName; void* pvReserved; uint32_t dwReserved; uint32_t FlagsEx;
    } xihq_od_OFN;]],
    'void* xihq_od_LoadLibraryA(const char* name) __asm__("LoadLibraryA");',
    'void* xihq_od_GetProcAddress(void* module, const char* name) __asm__("GetProcAddress");',
    'void* xihq_od_CreateThread(void* attrs, size_t stack, void* start, void* param, uint32_t flags, uint32_t* id) __asm__("CreateThread");',
    'uint32_t xihq_od_WaitForSingleObject(void* h, uint32_t ms) __asm__("WaitForSingleObject");',
    'int xihq_od_GetExitCodeThread(void* h, uint32_t* code) __asm__("GetExitCodeThread");',
    'int xihq_od_CloseHandle(void* h) __asm__("CloseHandle");',
    'void* xihq_od_GetProcessHeap(void) __asm__("GetProcessHeap");',
    'void* xihq_od_HeapAlloc(void* heap, uint32_t flags, size_t n) __asm__("HeapAlloc");',
    'int xihq_od_HeapFree(void* heap, uint32_t flags, void* p) __asm__("HeapFree");',
    'typedef uint32_t (__stdcall *xihq_od_err_f)(void);',
}) do pcall(ffi.cdef, d); end

local C = ffi.C;

local M = { job = nil, PROC = { 'comdlg32.dll', 'GetOpenFileNameW' } };

local OFN_HIDEREADONLY, OFN_NOCHANGEDIR, OFN_ALLOWMULTISELECT = 0x4, 0x8, 0x200;
local OFN_PATHMUSTEXIST, OFN_FILEMUSTEXIST, OFN_EXPLORER, OFN_DONTADDTORECENT = 0x800, 0x1000, 0x80000, 0x2000000;
local FILE_CHARS = 32768;

local function heap(n) return C.xihq_od_HeapAlloc(C.xihq_od_GetProcessHeap(), 0x8, n); end   -- HEAP_ZERO_MEMORY

-- a wide string copied into heap memory (ends in two 0s, as the filter's list needs)
local function heapWide(s)
    local w, n = wfs.wide(s);
    local p = ffi.cast('uint16_t*', heap((n + 2) * 2));
    ffi.copy(p, w, n * 2);
    return p;
end

local function proc(dll, name)
    local mod = C.xihq_od_LoadLibraryA(dll);
    if mod == nil then return nil; end
    local f = C.xihq_od_GetProcAddress(mod, name);
    return f ~= nil and f or nil;
end

---True while the box is open.
function M.busy() return M.job ~= nil; end

---Opens the box. opts: { title, filter = { { 'Images', '*.png;*.jpg' }, ... }, multi }. done(paths) is called
---from M.poll on the game's thread when it closes: the files picked (UTF-8 full paths), or {} if none.
---Returns false and why when the box can't be opened.
function M.open(opts, done)
    if M.job then return false, 'The Open box is already up.'; end
    M.lastError = nil;
    local start = proc(M.PROC[1], M.PROC[2]);
    if not start then return false, 'This system has no Open box (comdlg32).'; end
    local filter = '';
    for _, f in ipairs(opts.filter or { { 'All files', '*.*' } }) do filter = filter .. f[1] .. '\0' .. f[2] .. '\0'; end
    local ofn = ffi.cast('xihq_od_OFN*', heap(ffi.sizeof('xihq_od_OFN')));
    local file = ffi.cast('uint16_t*', heap(FILE_CHARS * 2));
    if ofn == nil or file == nil then return false, 'Out of memory.'; end
    ofn.lStructSize = ffi.sizeof('xihq_od_OFN');
    ofn.lpstrFilter = heapWide(filter);
    ofn.nFilterIndex = 1;
    ofn.lpstrFile = file;
    ofn.nMaxFile = FILE_CHARS;
    ofn.lpstrTitle = heapWide(opts.title or 'Open');
    ofn.Flags = bit.bor(OFN_EXPLORER, OFN_FILEMUSTEXIST, OFN_PATHMUSTEXIST, OFN_HIDEREADONLY, OFN_NOCHANGEDIR,
        OFN_DONTADDTORECENT, opts.multi and OFN_ALLOWMULTISELECT or 0);
    local thread = C.xihq_od_CreateThread(nil, 0, start, ofn, 0, nil);
    if thread == nil then return false, 'Could not start the Open box.'; end
    M.job = { thread = thread, ofn = ofn, file = file, done = done };
    return true;
end

---The files named in the box's answer: one full path, or a folder then the names picked in it.
function M.parse(file)
    local parts, i = {}, 0;
    while true do
        local n = 0;
        while file[i + n] ~= 0 do n = n + 1; end
        if n == 0 then break; end
        parts[#parts + 1] = wfs.utf8(file + i, n);
        i = i + n + 1;
    end
    if #parts <= 1 then return parts; end
    local dir = parts[1]:gsub('[\\/]+$', '');
    local out = {};
    for k = 2, #parts do out[#out + 1] = dir .. '\\' .. parts[k]; end
    return out;
end

---Each frame: when the box has closed, its answer goes to done().
function M.poll()
    local j = M.job;
    if not j then return; end
    if C.xihq_od_WaitForSingleObject(j.thread, 0) ~= 0 then return; end   -- WAIT_OBJECT_0: the thread ended
    local code = ffi.new('uint32_t[1]');
    C.xihq_od_GetExitCodeThread(j.thread, code);
    C.xihq_od_CloseHandle(j.thread);
    M.job = nil;
    local paths = {};
    if code[0] ~= 0 then
        paths = M.parse(j.file);
    else
        local errf = proc('comdlg32.dll', 'CommDlgExtendedError');
        local e = errf and ffi.cast('xihq_od_err_f', errf)() or 0;
        if e ~= 0 then M.lastError = ('The Open box failed (error 0x%X).'):format(e); end
    end
    local h = C.xihq_od_GetProcessHeap();
    for _, p in ipairs({ j.ofn.lpstrFilter, j.ofn.lpstrTitle, j.file, j.ofn }) do
        C.xihq_od_HeapFree(h, 0, ffi.cast('void*', p));
    end
    if j.done then
        local ok, err = pcall(j.done, paths);
        if not ok then print('[XIHQ] ' .. tostring(err)); end
    end
end

return M;
