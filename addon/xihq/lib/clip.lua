--[[
* XIHQ - a picture on the clipboard (an uncovered-menu report's screenshot, modules/ui/menugap), and whether
* the game runs under Wine or Proton.
*
* The PNG file goes on in two forms: its own bytes as the registered "PNG" format (what browsers read first:
* a paste into a GitHub issue keeps the file as it is) and as CF_DIB (32-bit, bottom-up rows), which every
* program reads. The DIB's pixels come from GDI+ (in Windows and in Wine): the file decoded, its rows locked as
* 32bppRGB (B, G, R, unused: a DIB's own order) and copied bottom row first. The clipboard needs a window to own
* it (OpenClipboard(NULL) then EmptyClipboard leaves no owner and SetClipboardData fails): the game's.
*
* Under Wine the clipboard is the X11 / Wayland one, through Wine's driver; when it can't take the picture the
* caller says where the file is instead.
--]]

local okFfi, ffi = pcall(require, 'ffi');

local M = {};

if okFfi then
    for _, d in ipairs({
        'typedef struct { int32_t x, y, w, h; } xihq_cl_RECT;',
        'typedef struct { uint32_t w, h; int32_t stride; int32_t format; void* scan0; uintptr_t reserved; } xihq_cl_BD;',
        'typedef struct { uint32_t size; int32_t w, h; uint16_t planes, bits; uint32_t compression, image; int32_t xppm, yppm; uint32_t used, important; } xihq_cl_BIH;',
        'typedef struct { uint32_t version; void* debug; int32_t noThread; int32_t noCodecs; } xihq_cl_GSI;',
        'int xihq_cl_OpenClipboard(void* hwnd) __asm__("OpenClipboard");',
        'int xihq_cl_EmptyClipboard(void) __asm__("EmptyClipboard");',
        'int xihq_cl_CloseClipboard(void) __asm__("CloseClipboard");',
        'void* xihq_cl_SetClipboardData(uint32_t fmt, void* h) __asm__("SetClipboardData");',
        'uint32_t xihq_cl_RegisterClipboardFormatA(const char* name) __asm__("RegisterClipboardFormatA");',
        'void* xihq_cl_GetForegroundWindow(void) __asm__("GetForegroundWindow");',
        'void* xihq_cl_GlobalAlloc(uint32_t flags, size_t size) __asm__("GlobalAlloc");',
        'void* xihq_cl_GlobalLock(void* h) __asm__("GlobalLock");',
        'int xihq_cl_GlobalUnlock(void* h) __asm__("GlobalUnlock");',
        'void* xihq_cl_GlobalFree(void* h) __asm__("GlobalFree");',
        'void* xihq_cl_GetModuleHandleA(const char* name) __asm__("GetModuleHandleA");',
        'void* xihq_cl_GetProcAddress(void* module, const char* name) __asm__("GetProcAddress");',
        'int xihq_cl_MultiByteToWideChar(uint32_t cp, uint32_t flags, const char* s, int n, uint16_t* w, int wn) __asm__("MultiByteToWideChar");',
        'int xihq_cl_GdiplusStartup(uintptr_t* token, const xihq_cl_GSI* input, void* output) __asm__("GdiplusStartup");',
        'int xihq_cl_GdipCreateBitmapFromFile(const uint16_t* file, void** bmp) __asm__("GdipCreateBitmapFromFile");',
        'int xihq_cl_GdipGetImageWidth(void* img, uint32_t* w) __asm__("GdipGetImageWidth");',
        'int xihq_cl_GdipGetImageHeight(void* img, uint32_t* h) __asm__("GdipGetImageHeight");',
        'int xihq_cl_GdipBitmapLockBits(void* bmp, const xihq_cl_RECT* r, uint32_t flags, int32_t format, xihq_cl_BD* data) __asm__("GdipBitmapLockBits");',
        'int xihq_cl_GdipBitmapUnlockBits(void* bmp, xihq_cl_BD* data) __asm__("GdipBitmapUnlockBits");',
        'int xihq_cl_GdipDisposeImage(void* img) __asm__("GdipDisposeImage");',
    }) do pcall(ffi.cdef, d); end
end

M.CF_DIB = 8;
local GMEM_MOVEABLE = 0x2;
local ImageLockModeRead, PixelFormat32bppRGB = 1, 0x22009;
local HEADER = 40;   -- BITMAPINFOHEADER

-- ---------------------------------------------------------------- pieces (no system)

---A DIB's header fields for a w x h picture, 32 bits a pixel, rows bottom-up.
function M.header(w, h)
    return { size = HEADER, w = w, h = h, planes = 1, bits = 32, compression = 0, image = w * h * 4 };
end

---The source row (from the top) of a DIB's row n (from 0, bottom-up): the picture's last row first.
function M.sourceRow(n, h) return h - 1 - n; end

-- ---------------------------------------------------------------- the system (stand-ins: the tests)

local gdip, token;
local function gdiplus()
    if gdip and token then return gdip; end
    if not gdip then
        local ok, lib = pcall(ffi.load, 'gdiplus');
        if not ok then return nil, 'no GDI+'; end
        gdip = lib;
    end
    local t, si = ffi.new('uintptr_t[1]'), ffi.new('xihq_cl_GSI[1]');
    si[0].version = 1;
    local r = gdip.xihq_cl_GdiplusStartup(t, si, nil);
    if r ~= 0 then return nil, 'GdiplusStartup ' .. r; end
    token = t[0];
    return gdip;
end

local function wide(s)
    local n = ffi.C.xihq_cl_MultiByteToWideChar(0, 0, s, -1, nil, 0);   -- CP_ACP
    if n <= 0 then return nil; end
    local w = ffi.new('uint16_t[?]', n);
    ffi.C.xihq_cl_MultiByteToWideChar(0, 0, s, -1, w, n);
    return w;
end

local function global(size)
    local h = ffi.C.xihq_cl_GlobalAlloc(GMEM_MOVEABLE, size);
    if h == nil then return nil; end
    local p = ffi.C.xihq_cl_GlobalLock(h);
    if p == nil then ffi.C.xihq_cl_GlobalFree(h); return nil; end
    return h, p;
end

---The file as a CF_DIB in global memory (unlocked, not yet the clipboard's). Returns the handle or nil, why.
local function dibOf(file)
    local gp, why = gdiplus();
    if not gp then return nil, why; end
    local path = wide(file);
    if not path then return nil, 'bad path'; end
    local img = ffi.new('void*[1]');
    local r = gp.xihq_cl_GdipCreateBitmapFromFile(path, img);
    if r ~= 0 or img[0] == nil then return nil, 'GdipCreateBitmapFromFile ' .. r; end
    local bmp = img[0];
    local wv, hv = ffi.new('uint32_t[1]'), ffi.new('uint32_t[1]');
    gp.xihq_cl_GdipGetImageWidth(bmp, wv);
    gp.xihq_cl_GdipGetImageHeight(bmp, hv);
    local w, h = tonumber(wv[0]), tonumber(hv[0]);
    local rect, bd = ffi.new('xihq_cl_RECT[1]'), ffi.new('xihq_cl_BD[1]');
    rect[0].x, rect[0].y, rect[0].w, rect[0].h = 0, 0, w, h;
    r = gp.xihq_cl_GdipBitmapLockBits(bmp, rect, ImageLockModeRead, PixelFormat32bppRGB, bd);
    if r ~= 0 then gp.xihq_cl_GdipDisposeImage(bmp); return nil, 'GdipBitmapLockBits ' .. r; end
    local hd, p = global(HEADER + w * h * 4);
    if not hd then
        gp.xihq_cl_GdipBitmapUnlockBits(bmp, bd);
        gp.xihq_cl_GdipDisposeImage(bmp);
        return nil, 'out of memory';
    end
    local bih = ffi.cast('xihq_cl_BIH*', p);
    for k, v in pairs(M.header(w, h)) do bih[k] = v; end
    bih.xppm, bih.yppm, bih.used, bih.important = 0, 0, 0, 0;
    local dst, src, stride = ffi.cast('uint8_t*', p) + HEADER, ffi.cast('uint8_t*', bd[0].scan0), bd[0].stride;
    for n = 0, h - 1 do ffi.copy(dst + n * w * 4, src + M.sourceRow(n, h) * stride, w * 4); end
    ffi.C.xihq_cl_GlobalUnlock(hd);
    gp.xihq_cl_GdipBitmapUnlockBits(bmp, bd);
    gp.xihq_cl_GdipDisposeImage(bmp);
    return hd;
end

local function pngOf(bytes)
    local hp, p = global(#bytes);
    if not hp then return nil; end
    ffi.copy(p, bytes, #bytes);
    ffi.C.xihq_cl_GlobalUnlock(hp);
    return hp;
end

M.sys = {
    read = function (file)
        local f = io.open(file, 'rb');
        if not f then return nil; end
        local s = f:read('*a');
        f:close();
        return s;
    end,
    ---The game's window (the clipboard's owner).
    window = function ()
        local ok, h = pcall(function () return AshitaCore:GetProperties():GetFinalFantasyHwnd(); end);
        if ok and h ~= nil and h ~= 0 then return ffi.cast('void*', h); end
        return ffi.C.xihq_cl_GetForegroundWindow();
    end,
    ---Puts the file on the clipboard (PNG and DIB). Returns true or nil, why.
    put = function (file, bytes)
        local hd, whyD = dibOf(file);
        local hp = pngOf(bytes);
        if not hd and not hp then return nil, whyD or 'out of memory'; end
        if ffi.C.xihq_cl_OpenClipboard(M.sys.window()) == 0 then
            if hd then ffi.C.xihq_cl_GlobalFree(hd); end
            if hp then ffi.C.xihq_cl_GlobalFree(hp); end
            return nil, 'the clipboard is busy';
        end
        ffi.C.xihq_cl_EmptyClipboard();
        local okD, okP = false, false;
        if hd then
            okD = ffi.C.xihq_cl_SetClipboardData(M.CF_DIB, hd) ~= nil;
            if not okD then ffi.C.xihq_cl_GlobalFree(hd); end   -- (taken: the clipboard's now)
        end
        if hp then
            local fmt = ffi.C.xihq_cl_RegisterClipboardFormatA('PNG');
            okP = fmt ~= 0 and ffi.C.xihq_cl_SetClipboardData(fmt, hp) ~= nil;
            if not okP then ffi.C.xihq_cl_GlobalFree(hp); end
        end
        ffi.C.xihq_cl_CloseClipboard();
        if not (okD or okP) then return nil, 'SetClipboardData'; end
        return true;
    end,
    wine = function ()
        local nt = ffi.C.xihq_cl_GetModuleHandleA('ntdll.dll');
        return nt ~= nil and ffi.C.xihq_cl_GetProcAddress(nt, 'wine_get_version') ~= nil;
    end,
};

---Puts a PNG file on the clipboard. Returns true, or nil and why.
function M.copyPng(file)
    if not okFfi then return nil, 'no FFI'; end
    local bytes = M.sys.read(file);
    if not bytes or #bytes == 0 then return nil, "couldn't read the file"; end
    local ok, r, why = pcall(M.sys.put, file, bytes);
    if not ok then return nil, tostring(r); end
    return r, why;
end

---True under Wine or Proton (its ntdll has wine_get_version).
function M.wine()
    if M.wineKnown == nil then
        local ok, w = pcall(M.sys.wine);
        M.wineKnown = ok and w == true;
    end
    return M.wineKnown;
end

return M;
