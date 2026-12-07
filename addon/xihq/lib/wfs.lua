--[[
* XIHQ - files through Windows' own wide calls (kernel32), so names in any language work and Wine has them
* all: a folder's entries, a file's bytes, a copy, a new folder. Paths are UTF-8 here, either separator.
--]]

local ffi = require('ffi');

-- one at a time, under names of XIHQ's own: another add-on (or another of XIHQ's files) may have declared some
for _, d in ipairs({
    'typedef struct { uint32_t attr; uint32_t t1[2]; uint32_t t2[2]; uint32_t t3[2]; uint32_t sizeHigh; uint32_t sizeLow; uint32_t r0; uint32_t r1; uint16_t name[260]; uint16_t alt[14]; } xihq_wfs_FIND;',
    'void* xihq_wfs_FindFirstFileW(const uint16_t* path, xihq_wfs_FIND* data) __asm__("FindFirstFileW");',
    'int xihq_wfs_FindNextFileW(void* h, xihq_wfs_FIND* data) __asm__("FindNextFileW");',
    'int xihq_wfs_FindClose(void* h) __asm__("FindClose");',
    'int xihq_wfs_CreateDirectoryW(const uint16_t* path, void* sec) __asm__("CreateDirectoryW");',
    'int xihq_wfs_CopyFileW(const uint16_t* from, const uint16_t* to, int failIfExists) __asm__("CopyFileW");',
    'uint32_t xihq_wfs_GetFileAttributesW(const uint16_t* path) __asm__("GetFileAttributesW");',
    'void* xihq_wfs_CreateFileW(const uint16_t* path, uint32_t access, uint32_t share, void* sec, uint32_t disp, uint32_t flags, void* tmpl) __asm__("CreateFileW");',
    'int xihq_wfs_ReadFile(void* h, void* buf, uint32_t n, uint32_t* got, void* ov) __asm__("ReadFile");',
    'uint32_t xihq_wfs_GetFileSize(void* h, uint32_t* high) __asm__("GetFileSize");',
    'int xihq_wfs_CloseHandle(void* h) __asm__("CloseHandle");',
    'int xihq_wfs_MultiByteToWideChar(uint32_t cp, uint32_t flags, const char* s, int n, uint16_t* w, int wn) __asm__("MultiByteToWideChar");',
    'int xihq_wfs_WideCharToMultiByte(uint32_t cp, uint32_t flags, const uint16_t* w, int wn, char* s, int n, const char* d, int* used) __asm__("WideCharToMultiByte");',
}) do pcall(ffi.cdef, d); end

local C = ffi.C;
local CP_ACP, CP_UTF8 = 0, 65001;
local INVALID = ffi.cast('void*', -1);
local NONE = 0xFFFFFFFF;   -- INVALID_FILE_ATTRIBUTES
local DIR, HIDDEN = 0x10, 0x02;

local M = {};

---A UTF-8 (or, with cp, another code page) string as a 0-terminated UTF-16 buffer and its length.
function M.wide(s, cp)
    s = tostring(s or '');
    cp = cp or CP_UTF8;
    local n = C.xihq_wfs_MultiByteToWideChar(cp, 0, s, #s, nil, 0);
    local buf = ffi.new('uint16_t[?]', n + 1);
    if n > 0 then C.xihq_wfs_MultiByteToWideChar(cp, 0, s, #s, buf, n); end
    buf[n] = 0;
    return buf, n;
end

---UTF-16 (n characters, or up to its 0) as UTF-8.
function M.utf8(w, n)
    if w == nil then return ''; end
    if not n then n = 0; while w[n] ~= 0 do n = n + 1; end end
    if n == 0 then return ''; end
    local len = C.xihq_wfs_WideCharToMultiByte(CP_UTF8, 0, w, n, nil, 0, nil, nil);
    if len <= 0 then return ''; end
    local buf = ffi.new('char[?]', len);
    C.xihq_wfs_WideCharToMultiByte(CP_UTF8, 0, w, n, buf, len, nil, nil);
    return ffi.string(buf, len);
end

---A string in the system's code page (Ashita's install path) as UTF-8.
function M.fromAnsi(s)
    if not s or not s:find('[\128-\255]') then return s; end
    local w, n = M.wide(s, CP_ACP);
    return M.utf8(w, n);
end

local function win(path) return (tostring(path):gsub('/', '\\')); end

---What is in a folder: { dirs = { name, ... }, files = { name, ... } } (hidden ones and . / .. left out), or nil.
function M.list(dir)
    local pattern = win(dir):gsub('\\+$', '') .. '\\*';
    local data = ffi.new('xihq_wfs_FIND');
    local h = C.xihq_wfs_FindFirstFileW(M.wide(pattern), data);
    if h == nil or h == INVALID then return nil; end
    local out = { dirs = {}, files = {} };
    repeat
        local name = M.utf8(data.name);
        if name ~= '.' and name ~= '..' and bit.band(data.attr, HIDDEN) == 0 then
            if bit.band(data.attr, DIR) ~= 0 then out.dirs[#out.dirs + 1] = name; else out.files[#out.files + 1] = name; end
        end
    until C.xihq_wfs_FindNextFileW(h, data) == 0;
    C.xihq_wfs_FindClose(h);
    return out;
end

---'file', 'dir' or nil (nothing there).
function M.kind(path)
    local a = C.xihq_wfs_GetFileAttributesW((M.wide(win(path))));
    if a == NONE then return nil; end
    return bit.band(a, DIR) ~= 0 and 'dir' or 'file';
end

---Makes a folder and the folders above it that are missing. True when it is there after.
function M.mkdir(path)
    path = win(path):gsub('\\+$', '');
    if M.kind(path) == 'dir' then return true; end
    local parent = path:match('^(.*)\\[^\\]+$');
    if parent and parent ~= '' and not parent:match('^%a:$') and M.kind(parent) ~= 'dir' then M.mkdir(parent); end
    C.xihq_wfs_CreateDirectoryW(M.wide(path), nil);
    return M.kind(path) == 'dir';
end

---A file's bytes (nil when it can't be read). max: the most it will read (larger files: nil).
function M.read(path, max)
    local h = C.xihq_wfs_CreateFileW(M.wide(win(path)), 0x80000000, 1, nil, 3, 0x80, nil);   -- GENERIC_READ, share read, OPEN_EXISTING
    if h == nil or h == INVALID then return nil; end
    local size = C.xihq_wfs_GetFileSize(h, nil);
    local out;
    if size ~= NONE and size > 0 and size <= (max or 0x4000000) then
        local buf = ffi.new('uint8_t[?]', size);
        local got = ffi.new('uint32_t[1]');
        if C.xihq_wfs_ReadFile(h, buf, size, got, nil) ~= 0 and got[0] == size then out = ffi.string(buf, size); end
    end
    C.xihq_wfs_CloseHandle(h);
    return out;
end

---Copies a file (never over one already there). True when it was copied.
function M.copy(from, to)
    return C.xihq_wfs_CopyFileW(M.wide(win(from)), M.wide(win(to)), 1) ~= 0;
end

return M;
