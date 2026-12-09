--[[
* XIHQ - screenshots with XIHQ's windows in them (/xihq shot).
*
* Ashita's screenshot plugin (/screenshot) reads the back buffer in its Direct3DPresent callback, and Ashita
* draws ImGui, so all of XIHQ's windows, after the plugins' callbacks: its pictures never have them. (Ashita's
* boot script also binds PrintScreen to /screenshot hide, which hides Ashita's text and shapes as well.)
* This reads the frame as it was shown instead:
*   - the front buffer (IDirect3DDevice8::GetFrontBuffer: the last frame shown, everything on it), cut to the
*     game window's client area (in a window, the front buffer is the whole monitor);
*   - under XIris (Ashita\bootloader\d3d8.dll, which exports xi12_look_status) the back buffer at the next
*     BeginScene, still the last frame shown, at the frame's own size. Both were tried under XIris 2026-12-09:
*     XIHQ's windows are in either; the back buffer needs no cut.
* The pixels are copied to process heap and saved as PNG by GDI+ (GdipSaveImageToFile) on a thread of its own
* (lib/offthread), so the game doesn't wait on the encode. It writes <name>.part, renamed to <name>.png when
* done, beside Ashita's own: Ashita\screenshots\<character>_<yyyy.mm.dd_hhmmss>.png. GDI+ is in Windows and Wine.
* Test runs only: with the test driver's marker and a config\addons\xihq\testdrive-shots file naming a folder, the
* shots (and menugap's captures, which use sys.dir) go to that folder instead (M.testDir).
--]]

local ffi = require('ffi');

local M = { wanted = nil, saving = {} };

local A8R8G8B8, X8R8G8B8 = 21, 22;
local PixelFormat32bppRGB = 0x22009;
local D3DLOCK_READONLY = 0x10;
-- {557CF406-1A04-11D3-9A73-0000F81EF32E}: GDI+'s PNG encoder
local CLSID_PNG = { 0x06, 0xF4, 0x7C, 0x55, 0x04, 0x1A, 0xD3, 0x11, 0x9A, 0x73, 0x00, 0x00, 0xF8, 0x1E, 0xF3, 0x2E };

for _, d in ipairs({
    'typedef struct { int32_t left, top, right, bottom; } xihq_sh_RECT;',
    'typedef struct { int32_t x, y; } xihq_sh_POINT;',
    'typedef struct { uint32_t cbSize; xihq_sh_RECT rcMonitor; xihq_sh_RECT rcWork; uint32_t dwFlags; } xihq_sh_MI;',
    'typedef struct { uint32_t version; void* debug; int32_t noThread; int32_t noCodecs; } xihq_sh_GSI;',
    'int xihq_sh_GetClientRect(void* hwnd, xihq_sh_RECT* r) __asm__("GetClientRect");',
    'int xihq_sh_ClientToScreen(void* hwnd, xihq_sh_POINT* p) __asm__("ClientToScreen");',
    'void* xihq_sh_MonitorFromWindow(void* hwnd, uint32_t flags) __asm__("MonitorFromWindow");',
    'int xihq_sh_GetMonitorInfoA(void* mon, xihq_sh_MI* mi) __asm__("GetMonitorInfoA");',
    'int xihq_sh_MoveFileExA(const char* from, const char* to, uint32_t flags) __asm__("MoveFileExA");',
    'int xihq_sh_DeleteFileA(const char* f) __asm__("DeleteFileA");',
    'uint32_t xihq_sh_GetFileAttributesA(const char* f) __asm__("GetFileAttributesA");',
    'void* xihq_sh_GetModuleHandleA(const char* name) __asm__("GetModuleHandleA");',
    'void* xihq_sh_GetProcAddress(void* module, const char* name) __asm__("GetProcAddress");',
    'int xihq_sh_GdiplusStartup(uintptr_t* token, const xihq_sh_GSI* input, void* output) __asm__("GdiplusStartup");',
    'int xihq_sh_GdipCreateBitmapFromScan0(int w, int h, int stride, int format, void* scan0, void** bmp) __asm__("GdipCreateBitmapFromScan0");',
    'int xihq_sh_GdipDisposeImage(void* img) __asm__("GdipDisposeImage");',
}) do pcall(ffi.cdef, d); end

-- ---------------------------------------------------------------- pieces (no system)

---The window's client area on the front buffer: client (left, top, width, height on the desktop) less the
---monitor's corner, cut to the buffer (w x h). Returns x, y, w, h, or nil when nothing of it is on the buffer.
function M.cut(client, monitor, w, h)
    local x0, y0 = client.left - monitor.left, client.top - monitor.top;
    local x1, y1 = math.min(w, x0 + client.width), math.min(h, y0 + client.height);
    x0, y0 = math.max(0, x0), math.max(0, y0);
    if x1 <= x0 or y1 <= y0 then return nil; end
    return x0, y0, x1 - x0, y1 - y0;
end

---Ashita's own naming: <dir><name>_<yyyy.mm.dd_hhmmss>.png, with -2, -3.. if that's taken.
function M.fileName(dir, name, stamp, taken)
    local base = ('%s%s_%s'):format(dir, (name ~= nil and name ~= '') and name or 'xihq', stamp);
    local f, n = base .. '.png', 1;
    while taken(f) or taken(f .. '.part') do n = n + 1; f = ('%s-%d.png'):format(base, n); end
    return f;
end

-- ---------------------------------------------------------------- the system (stand-ins: the tests)

local C = ffi.C;
local gdip, token;

local function release(o) if o ~= nil then pcall(function () o:Release(); end); end end

---Locks surface and copies the rows of x, y, w, h (32-bit pixels) to heap memory of job. Returns it or nil, why.
local function copyOut(surface, job, x, y, w, h)
    local hr, desc = surface:GetDesc();
    if desc == nil then return nil, ('GetDesc %08X'):format(hr % 0x100000000); end
    if desc.Format ~= A8R8G8B8 and desc.Format ~= X8R8G8B8 then return nil, 'format ' .. tostring(desc.Format); end
    local ot = require('lib.offthread');
    local out = ot.mem(job, w * h * 4);
    if not out then return nil, 'out of memory'; end
    local hr2, lock = surface:LockRect(nil, D3DLOCK_READONLY);
    if lock == nil then return nil, ('LockRect %08X'):format(hr2 % 0x100000000); end
    local src, dst = ffi.cast('uint8_t*', lock.pBits), ffi.cast('uint8_t*', out);
    for row = 0, h - 1 do ffi.copy(dst + row * w * 4, src + (y + row) * lock.Pitch + x * 4, w * 4); end
    surface:UnlockRect();
    return out;
end

-- ---------------------------------------------------------------- the folder in test runs

M.TESTDIR_KEEP = 5;   -- seconds the two files' answer is kept (sys.dir is asked often: menugap's recent list)
local testAsk = { at = nil, dir = false };

---While the test driver's marker (config\addons\xihq\testdrive-on) is there: the folder named on the first line
---of config\addons\xihq\testdrive-shots, so test runs' captures stay out of the player's Ashita\screenshots.
---nil (Ashita\screenshots) when either file is missing or the second names nothing. readLine(path): the
---file's first line ('' for an empty file) or nil when there's no file.
function M.testDir(install, readLine, now)
    if testAsk.at ~= nil and now - testAsk.at >= 0 and now - testAsk.at < M.TESTDIR_KEEP then
        return testAsk.dir or nil;
    end
    local dir = false;
    local cfg = install .. 'config\\addons\\xihq\\';
    if readLine(cfg .. 'testdrive-on') ~= nil then
        local d = readLine(cfg .. 'testdrive-shots');
        d = d and d:match('^%s*(.-)%s*$') or '';
        if d ~= '' then dir = d:match('[\\/]$') and d or (d .. '\\'); end
    end
    testAsk.at, testAsk.dir = now, dir;
    return dir or nil;
end

M.sys = {
    ---Whether the game draws through XIris (its d3d8.dll is loaded).
    xiris = function ()
        local mod = C.xihq_sh_GetModuleHandleA('d3d8.dll');
        return mod ~= nil and C.xihq_sh_GetProcAddress(mod, 'xi12_look_status') ~= nil;
    end,
    ---The last frame shown, into heap memory of job: 'back' (the back buffer, now: call at BeginScene) or
    ---'front' (the front buffer, cut to the window). Returns pixels, w, h or nil, why.
    grab = function (how, job)
        local d3d8 = require('d3d8');
        local dev = d3d8.get_device();
        if dev == nil then return nil, 'no device'; end
        if how == 'back' then
            local hr, surface = dev:GetBackBuffer(0, 0);   -- D3DBACKBUFFER_TYPE_MONO
            if surface == nil then return nil, ('GetBackBuffer %08X'):format(hr % 0x100000000); end
            local _, desc = surface:GetDesc();
            if desc == nil then release(surface); return nil, 'GetDesc'; end
            local w, h = desc.Width, desc.Height;
            local px, why = copyOut(surface, job, 0, 0, w, h);
            release(surface);
            return px, px and w or why, h;
        end
        local hr, mode = dev:GetDisplayMode();
        if mode == nil then return nil, ('GetDisplayMode %08X'):format(hr % 0x100000000); end
        local _, cp = dev:GetCreationParameters();
        local hwnd = cp and cp.hFocusWindow;
        if hwnd == nil then return nil, 'no window'; end
        local rc, pt = ffi.new('xihq_sh_RECT[1]'), ffi.new('xihq_sh_POINT[1]');
        C.xihq_sh_GetClientRect(hwnd, rc);
        C.xihq_sh_ClientToScreen(hwnd, pt);
        local mi = ffi.new('xihq_sh_MI[1]');
        mi[0].cbSize = ffi.sizeof('xihq_sh_MI');
        local mon = C.xihq_sh_MonitorFromWindow(hwnd, 2);   -- MONITOR_DEFAULTTONEAREST
        local monitor = { left = 0, top = 0 };
        if mon ~= nil and C.xihq_sh_GetMonitorInfoA(mon, mi) ~= 0 then
            monitor = { left = mi[0].rcMonitor.left, top = mi[0].rcMonitor.top };
        end
        local x, y, w, h = M.cut({ left = pt[0].x, top = pt[0].y, width = rc[0].right, height = rc[0].bottom },
            monitor, mode.Width, mode.Height);
        if not x then return nil, 'the window is off the screen'; end
        local hr2, surface = dev:CreateImageSurface(mode.Width, mode.Height, A8R8G8B8);
        if surface == nil then return nil, ('CreateImageSurface %08X'):format(hr2 % 0x100000000); end
        local hr3 = dev:GetFrontBuffer(surface);
        if hr3 ~= 0 then release(surface); return nil, ('GetFrontBuffer %08X'):format(hr3 % 0x100000000); end
        local px, why = copyOut(surface, job, x, y, w, h);
        release(surface);
        return px, px and w or why, h;
    end,
    ---A GDI+ bitmap over the pixels (they stay the job's). Returns it or nil, why.
    bitmap = function (px, w, h)
        if not gdip then
            local ok, lib = pcall(ffi.load, 'gdiplus');
            if not ok then return nil, 'no GDI+'; end
            gdip = lib;
        end
        if not token then
            local t, si = ffi.new('uintptr_t[1]'), ffi.new('xihq_sh_GSI[1]');
            si[0].version = 1;
            local r = gdip.xihq_sh_GdiplusStartup(t, si, nil);
            if r ~= 0 then return nil, 'GdiplusStartup ' .. r; end
            token = t[0];   -- kept: a save may still run as XIHQ unloads
        end
        local b = ffi.new('void*[1]');
        local r = gdip.xihq_sh_GdipCreateBitmapFromScan0(w, h, w * 4, PixelFormat32bppRGB, px, b);
        if r ~= 0 then return nil, 'GdipCreateBitmapFromScan0 ' .. r; end
        return b[0];
    end,
    dispose = function (bmp) if gdip and bmp ~= nil then gdip.xihq_sh_GdipDisposeImage(bmp); end end,
    taken = function (f) return C.xihq_sh_GetFileAttributesA(f) ~= 0xFFFFFFFF; end,
    rename = function (from, to) return C.xihq_sh_MoveFileExA(from, to, 1) ~= 0; end,   -- REPLACE_EXISTING
    delete = function (f) C.xihq_sh_DeleteFileA(f); end,
    dir = function ()
        local install = AshitaCore:GetInstallPath();
        return M.testDir(install, M.sys.readLine, M.clock()) or (install .. 'screenshots\\');
    end,
    readLine = function (path)
        local f = io.open(path, 'rb');
        if not f then return nil; end
        local s = f:read('*l') or '';
        f:close();
        return s;
    end,
    mkdir = function (d) pcall(ashita.fs.create_directory, d); end,
    name = function () return require('lib.gamestate').playerName(); end,
    stamp = function () return os.date('%Y.%m.%d_%H%M%S'); end,
};

-- ---------------------------------------------------------------- taking one

---UTF-16 (ASCII paths; anything else as '?') in heap memory of job.
local function wide(job, s)
    local ot = require('lib.offthread');
    local p = ot.mem(job, (#s + 1) * 2);
    if not p then return nil; end
    local w = ffi.cast('uint16_t*', p);
    for i = 1, #s do local b = s:byte(i); w[i - 1] = b < 0x80 and b or 0x3F; end
    return p;
end

---Asks for a screenshot: taken at the next BeginScene. how: 'front', 'back' or nil (XIris: back, else front).
---done(file) or done(nil, why) once it's saved or failed. name: the file's name before its time stamp (else the
---character's, as Ashita's own).
function M.take(how, done, name)
    if M.wanted then return false, 'one is being taken'; end
    M.wanted = { how = how, done = done or function () end, wait = 0, name = name };
    -- XIHQ just hidden (Ctrl+Z): its "how to show" line is in the frame last shown; gone, a frame later
    local h = package.loaded['modules.ui.hideall'];
    if h and h.hint() > 0 then h.at = nil; M.wanted.wait = 1; end
    return true;
end

---Each BeginScene: a wanted screenshot is grabbed and its save started.
function M.beginScene(backBuffer)
    if not backBuffer or not M.wanted then return; end
    if M.wanted.wait > 0 then M.wanted.wait = M.wanted.wait - 1; return; end
    local want = M.wanted;
    M.wanted = nil;
    local ot = require('lib.offthread');
    local how = want.how or (M.sys.xiris() and 'back' or 'front');
    local job = ot.new();
    local function fail(why) ot.free(job); pcall(want.done, nil, why); end
    local okG, px, w, h = pcall(M.sys.grab, how, job);
    if not okG then return fail(tostring(px)); end
    if not px then return fail(w); end
    local bmp, why = M.sys.bitmap(px, w, h);
    if not bmp then return fail(why); end
    local dir = M.sys.dir();
    M.sys.mkdir(dir);
    local file = M.fileName(dir, want.name or M.sys.name(), M.sys.stamp(), M.sys.taken);
    local part = file .. '.part';
    local path, clsid = wide(job, part), ot.mem(job, 16);
    if not path or not clsid then M.sys.dispose(bmp); return fail('out of memory'); end
    ffi.copy(clsid, string.char(unpack(CLSID_PNG)), 16);
    local ok, whyGo = ot.go(job, 'gdiplus.dll', 'GdipSaveImageToFile', { bmp, path, clsid, 0 });
    if not ok then M.sys.dispose(bmp); return fail(whyGo); end
    M.saving[#M.saving + 1] = { job = job, bmp = bmp, file = file, part = part, done = want.done, how = how };
end

---Each frame: saves that have finished are renamed to .png and reported.
function M.tick()
    M.sayHeld();
    local ot = require('lib.offthread');
    for i = #M.saving, 1, -1 do
        local s = M.saving[i];
        local r = ot.result(s.job);
        if r ~= nil then
            table.remove(M.saving, i);
            M.sys.dispose(s.bmp);
            ot.free(s.job);
            if r == 0 and M.sys.rename(s.part, s.file) then
                pcall(s.done, s.file);
            else
                M.sys.delete(s.part);
                pcall(s.done, nil, r == 0 and 'could not rename ' .. s.part or ('GdipSaveImageToFile ' .. r));
            end
        end
    end
end

-- ---------------------------------------------------------------- saying so, and the key

M.EVERY = 2;   -- seconds between "saved" lines; more in that time are counted in the next
M.say = function (msg) print('[XIHQ] ' .. msg); end
M.clock = os.clock;
local lastSaid, held, heldName;

local function baseName(f) return (tostring(f):match('[^\\/]+$')) or tostring(f); end

---A save's line, at most one each M.EVERY seconds (those in between: one line after, with the count).
function M.saved(file)
    local now = M.clock();
    if lastSaid and now - lastSaid < M.EVERY then
        held, heldName = (held or 0) + 1, baseName(file);
        return;
    end
    lastSaid = now;
    M.say('Screenshot saved: ' .. baseName(file));
end
---Each frame: the held saves' line, once their time is up.
function M.sayHeld()
    if not held or (lastSaid and M.clock() - lastSaid < M.EVERY) then return; end
    lastSaid = M.clock();
    M.say(('Screenshots saved: %d more (last %s)'):format(held, heldName));
    held, heldName = nil, nil;
end

local function done(file, err)
    if file then M.saved(file); else M.say('Screenshot failed: ' .. tostring(err)); end
end

M.KEY_AGAIN = 0.5;   -- a key's press seen twice (its key message and DirectInput's state): one screenshot
M.GUARD = 1.5;       -- Ashita's own /screenshot (the kit binds PrintScreen to it) this soon after: dropped
local keyAt;

---The Screenshot control's key (Keys & Mouse; PrintScreen): one screenshot a press, whichever way it's seen.
---Returns whether one was asked for.
function M.press()
    local now = M.clock();
    if keyAt and now - keyAt < M.KEY_AGAIN then return false; end
    keyAt = now;
    return (M.take(nil, done));
end

---Whether a /screenshot command now is Ashita's own bind for the same press (kept from Ashita while XIHQ's on).
function M.fromKey()
    return keyAt ~= nil and M.clock() - keyAt < M.GUARD;
end

---/xihq shot [front|back]
function M.slash(args, say)
    if say then M.say = say; end
    local how = args[3] and args[3]:lower() or nil;
    if how ~= nil and how ~= 'front' and how ~= 'back' then M.say('Usage: /xihq shot'); return; end
    local ok, why = M.take(how, done);
    if not ok then M.say('Screenshot: ' .. why .. '.'); end
end

---Forgets the key and the lines (the tests).
function M.reset()
    keyAt, lastSaid, held, heldName = nil, nil, nil, nil;
    M.wanted, M.saving = nil, {};
    testAsk.at, testAsk.dir = nil, false;
end

return M;
