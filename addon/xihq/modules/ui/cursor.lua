--[[
* XIHQ - the mouse cursor. XIHQ draws its own over the game: an arrow (XIHQ's, or FFXIV's own when the import
* has it: xiv\cursor\cursors.lua), and over the world what a right-click there would do (interact.hoverKind): a
* speech bubble over someone to talk to, a hand over a door, ???, chest or crystal, a sword over an enemy, a
* pick, axe or sickle over a gathering point. The game's own cursor comes from its DATs (a cursor mod's here); a
* stock client showed none at all (a tester's report), so XIHQ's is the default. ui.game_cursor = true: the
* game's own cursor instead (for cursor mods), with the hover cursors only over what they're for.
*
* While XIHQ's shows, Windows' cursor is hidden (one ShowCursor step, given back the same way, as the camera's
* look does). Not while a look turns the camera (it hides the cursor itself), in an event or a game menu, with
* a button held, or with XIHQ off (classic mode): the game's then. Over a XIHQ window it is XIHQ's arrow while
* ImGui asks for the arrow (a text box's or a resize cursor is Windows'). Over a XIHQ window a cursor always shows:
* where the game hid Windows' (the live game does, in places), XIHQ draws one of the shape ImGui asks for (XIV's
* when imported, else its arrow), in a game menu or a drag too. ui.hover_cursor = false: no hover ones.
*
* Size: fixed with the HUD (BASE_H at 100%, 1080p), times ui.cursor_size (0 or none: 100%; else a percent).
* Drawn last, on the foreground draw list, its hotspot (the arrow's tip) on the mouse.
*
* Windows' show count is the game thread's, but whether the cursor shows (GetCursorInfo) is whoever's window
* has it: from another app it read as shown, XIHQ forgot its step without giving it back, and back in the game
* the cursor was gone (a log, 2026-12-07). So XIHQ's step is always given back by count, never on that reading,
* nothing is hidden while the window is in the background, and a cursor hidden with nothing of XIHQ's drawn or
* turning the camera is shown again (M.fixHidden; /xihq unstick: M.restore).
--]]

local imgui = require('imgui');
local ffi   = require('ffi');
local bit   = require('bit');
local debug = require('lib.debug');

local M = { kind = nil, idx = nil, hid = false };

pcall(ffi.cdef, [[
typedef struct { long x; long y; } xihq_cur_pt;
typedef struct { uint32_t cbSize; uint32_t flags; void* hCursor; xihq_cur_pt pt; } xihq_cur_info;
int xihq_cur_GetCursorInfo(xihq_cur_info* info) __asm__("GetCursorInfo");
int xihq_cur_ShowCursor(int show) __asm__("ShowCursor");
uint32_t xihq_cur_GetCurrentThreadId(void) __asm__("GetCurrentThreadId");
uint32_t xihq_cur_GetWindowThreadProcessId(void* hwnd, uint32_t* pid) __asm__("GetWindowThreadProcessId");
void* xihq_cur_GetForegroundWindow(void) __asm__("GetForegroundWindow");
uint32_t xihq_cur_GetCurrentProcessId(void) __asm__("GetCurrentProcessId");
int xihq_cur_ClipCursor(void* rect) __asm__("ClipCursor");
typedef struct { long l; long t; long r; long b; } xihq_cur_rect;
int xihq_cur_GetClipCursor(xihq_cur_rect* r) __asm__("GetClipCursor");
void* xihq_cur_SetCursor(void* cursor) __asm__("SetCursor");
void* xihq_cur_LoadCursorA(void* instance, uintptr_t name) __asm__("LoadCursorA");
]]);
pcall(ffi.cdef, [[
typedef struct { int fIcon; uint32_t xHotspot; uint32_t yHotspot; void* hbmMask; void* hbmColor; } xihq_cur_iconinfo;
typedef struct { long bmType; long bmWidth; long bmHeight; long bmWidthBytes; uint16_t bmPlanes; uint16_t bmBitsPixel;
    void* bmBits; } xihq_cur_bitmap;
typedef struct { uint32_t biSize; int32_t biWidth; int32_t biHeight; uint16_t biPlanes; uint16_t biBitCount;
    uint32_t biCompression; uint32_t biSizeImage; int32_t biXPelsPerMeter; int32_t biYPelsPerMeter; uint32_t biClrUsed;
    uint32_t biClrImportant; } xihq_cur_bih;
int xihq_cur_GetIconInfo(void* icon, xihq_cur_iconinfo* info) __asm__("GetIconInfo");
int xihq_cur_GetObjectA(void* obj, int size, void* out) __asm__("GetObjectA");
int xihq_cur_DeleteObject(void* obj) __asm__("DeleteObject");
void* xihq_cur_GetDC(void* hwnd) __asm__("GetDC");
int xihq_cur_ReleaseDC(void* hwnd, void* dc) __asm__("ReleaseDC");
void* xihq_cur_CreateCompatibleDC(void* dc) __asm__("CreateCompatibleDC");
int xihq_cur_DeleteDC(void* dc) __asm__("DeleteDC");
void* xihq_cur_CreateCompatibleBitmap(void* dc, int w, int h) __asm__("CreateCompatibleBitmap");
void* xihq_cur_SelectObject(void* dc, void* obj) __asm__("SelectObject");
int xihq_cur_PatBlt(void* dc, int x, int y, int w, int h, uint32_t rop) __asm__("PatBlt");
int xihq_cur_DrawIconEx(void* dc, int x, int y, void* icon, int w, int h, unsigned step, void* brush, unsigned flags) __asm__("DrawIconEx");
int xihq_cur_GetDIBits(void* dc, void* bmp, unsigned start, unsigned lines, void* bits, xihq_cur_bih* bi, unsigned usage) __asm__("GetDIBits");
int xihq_cur_GetClientRect(void* hwnd, xihq_cur_rect* r) __asm__("GetClientRect");
int xihq_cur_GetSystemMetrics(int i) __asm__("GetSystemMetrics");
unsigned xihq_cur_GetDpiForWindow(void* hwnd) __asm__("GetDpiForWindow");
]]);

-- A cursor's solid pixels, as the import's box counts XIV's (alpha at least half; a faint shadow left out):
-- drawn on white and on black, a pixel's alpha is 1 - (on white - on black) / 255; inverted ones count too.
-- { w, h (solid), size (its picture), hx, hy }, or nil.
local function measureCursor(hc)
    if hc == nil then return nil; end
    local ii = ffi.new('xihq_cur_iconinfo');
    if ffi.C.xihq_cur_GetIconInfo(hc, ii) == 0 then return nil; end
    local bm = ffi.new('xihq_cur_bitmap');
    local pic = ii.hbmColor ~= nil and ii.hbmColor or ii.hbmMask;
    local okO = pic ~= nil and ffi.C.xihq_cur_GetObjectA(pic, ffi.sizeof(bm), bm) ~= 0;
    local w, h = tonumber(bm.bmWidth), tonumber(bm.bmHeight);
    if ii.hbmColor == nil then h = math.floor(h / 2); end   -- a mask only: its AND and XOR halves
    if ii.hbmMask ~= nil then ffi.C.xihq_cur_DeleteObject(ii.hbmMask); end
    if ii.hbmColor ~= nil then ffi.C.xihq_cur_DeleteObject(ii.hbmColor); end
    if not okO or w <= 0 or h <= 0 or w > 1024 or h > 1024 then return nil; end
    local screen = ffi.C.xihq_cur_GetDC(nil);
    local dc = ffi.C.xihq_cur_CreateCompatibleDC(screen);
    local bmp = ffi.C.xihq_cur_CreateCompatibleBitmap(screen, w, h);
    local bi = ffi.new('xihq_cur_bih');
    bi.biSize, bi.biWidth, bi.biHeight, bi.biPlanes, bi.biBitCount = ffi.sizeof(bi), w, -h, 1, 32;
    local px = { ffi.new('uint32_t[?]', w * h), ffi.new('uint32_t[?]', w * h) };
    for k, rop in ipairs({ 0x00FF0062, 0x00000042 }) do   -- WHITENESS, BLACKNESS
        local old = ffi.C.xihq_cur_SelectObject(dc, bmp);
        ffi.C.xihq_cur_PatBlt(dc, 0, 0, w, h, rop);
        ffi.C.xihq_cur_DrawIconEx(dc, 0, 0, hc, w, h, 0, nil, 3);   -- DI_NORMAL
        ffi.C.xihq_cur_SelectObject(dc, old);
        ffi.C.xihq_cur_GetDIBits(dc, bmp, 0, h, px[k], bi, 0);
    end
    ffi.C.xihq_cur_DeleteObject(bmp);
    ffi.C.xihq_cur_DeleteDC(dc);
    ffi.C.xihq_cur_ReleaseDC(nil, screen);
    local x0, y0, x1, y1 = w, h, -1, -1;
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local i = y * w + x;
            local wp, bp = px[1][i], px[2][i];
            local diff = 0;   -- (on white - on black), summed over the three channels
            for sh = 0, 16, 8 do diff = diff + bit.band(bit.rshift(wp, sh), 0xFF) - bit.band(bit.rshift(bp, sh), 0xFF); end
            if diff <= 3 * 127 then   -- alpha >= half (an inverted pixel is negative)
                if x < x0 then x0 = x; end
                if x > x1 then x1 = x; end
                if y < y0 then y0 = y; end
                if y > y1 then y1 = y; end
            end
        end
    end
    if x1 < 0 then return nil; end
    return { w = x1 - x0 + 1, h = y1 - y0 + 1, size = h, hx = tonumber(ii.xHotspot), hy = tonumber(ii.yHotspot) };
end
M.measureCursor = measureCursor;

local function interact() return require('modules.ui.interact'); end
local function targeting() return require('modules.targeting.init'); end

-- In a table tests replace.
pcall(ffi.cdef, [[
int xihq_cur_GetCursorPos(xihq_cur_pt* p) __asm__("GetCursorPos");
int xihq_cur_ScreenToClient(void* hwnd, xihq_cur_pt* p) __asm__("ScreenToClient");
]]);

M.sys = {
    -- True while Windows shows the cursor.
    showing = function ()
        local ci = ffi.new('xihq_cur_info'); ci.cbSize = ffi.sizeof('xihq_cur_info');
        if ffi.C.xihq_cur_GetCursorInfo(ci) == 0 then return true; end
        return bit.band(ci.flags, 1) ~= 0;
    end,
    -- True while Windows shows the cursor with no shape (SetCursor(NULL)): shown, but nothing on screen.
    shapeless = function ()
        local ci = ffi.new('xihq_cur_info'); ci.cbSize = ffi.sizeof('xihq_cur_info');
        if ffi.C.xihq_cur_GetCursorInfo(ci) == 0 then return false; end
        return bit.band(ci.flags, 1) ~= 0 and ci.hCursor == nil;
    end,
    -- The arrow, if Windows' cursor has no shape (set below: arrowIfNone).
    setArrow = function () end,
    -- ShowCursor: returns the new show count.
    show = function (on) return ffi.C.xihq_cur_ShowCursor(on and 1 or 0); end,
    -- True while the window in front is the game's (its process).
    front = function ()
        local fg = ffi.C.xihq_cur_GetForegroundWindow();
        if fg == nil then return false; end
        local pid = ffi.new('uint32_t[1]');
        ffi.C.xihq_cur_GetWindowThreadProcessId(fg, pid);
        return pid[0] == ffi.C.xihq_cur_GetCurrentProcessId();
    end,
    now = os.clock,
    -- Why the cursor is left alone now (nil: it may change).
    busy = function ()
        local gs = require('lib.gamestate');
        if not gs.loggedIn() then return 'not in the world'; end
        if gs.event() then return 'event'; end
        if M.gameMenuUp(gs) then return 'game menu'; end
        local okC, cam = pcall(require, 'modules.camera.init');
        if okC and ((cam.lookActive and cam.lookActive()) or (cam.L and cam.L.looking)) then return 'looking'; end
        return nil;   -- (a button held: M.buttonBusy)
    end,
    -- True when this thread is the game window's: ShowCursor's count is the calling thread's, so it's only
    -- called where the window's messages are handled (else from M.mouse, on that thread).
    windowThread = function ()
        local hwnd = ffi.cast('void*', AshitaCore:GetProperties():GetFinalFantasyHwnd());
        return ffi.C.xihq_cur_GetCurrentThreadId() == ffi.C.xihq_cur_GetWindowThreadProcessId(hwnd, nil);
    end,
    -- Windows' cursor shown, unclipped and with a shape on the window's thread, from another (lib/cursorback).
    restoreOnWindowThread = function ()
        return require('lib.cursorback').restore(ffi.cast('void*', AshitaCore:GetProperties():GetFinalFantasyHwnd()));
    end,
    -- Windows' arrow as it shows now: { w, h (visible px), size, system (the standard arrow), handle }, or nil.
    -- Its current cursor while one shows (the game's, or anything that set one), else the standard arrow.
    arrow = function ()
        local std = ffi.C.xihq_cur_LoadCursorA(nil, 32512);   -- IDC_ARROW
        local ci = ffi.new('xihq_cur_info'); ci.cbSize = ffi.sizeof('xihq_cur_info');
        local hc = nil;
        local okF, front = pcall(M.sys.front);
        if okF and front and ffi.C.xihq_cur_GetCursorInfo(ci) ~= 0 and bit.band(ci.flags, 1) ~= 0 and ci.hCursor ~= nil then
            hc = ci.hCursor;
        end
        if hc == nil then   -- hidden (by XIHQ too), or another app's: the last one the game showed
            if M.lastArrow then return M.lastArrow; end
            hc = std;
        end
        local key = tostring(ffi.cast('uintptr_t', hc));
        M.measured = M.measured or {};
        local m = M.measured[key];
        if m == nil then
            m = measureCursor(hc) or false;
            if m then m.system = hc == std; m.handle = key; end
            M.measured[key] = m;
        end
        if m then M.lastArrow = m; end
        return m or M.lastArrow;
    end,
    -- The game window's client size (as Windows gives it to the game), its DPI, Windows' cursor size.
    window = function ()
        local hwnd = ffi.cast('void*', AshitaCore:GetProperties():GetFinalFantasyHwnd());
        local r = ffi.new('xihq_cur_rect');
        if ffi.C.xihq_cur_GetClientRect(hwnd, r) == 0 then return nil; end
        local okD, dpi = pcall(function () return tonumber(ffi.C.xihq_cur_GetDpiForWindow(hwnd)); end);
        return { w = tonumber(r.r - r.l), h = tonumber(r.b - r.t), dpi = okD and dpi or 96,
            cursor = tonumber(ffi.C.xihq_cur_GetSystemMetrics(14)) };   -- SM_CYCURSOR
    end,
    -- Windows' cursor in the game window, in ImGui's display pixels (nil: not known).
    mousePos = function ()
        local hwnd = ffi.cast('void*', AshitaCore:GetProperties():GetFinalFantasyHwnd());
        local p = ffi.new('xihq_cur_pt');
        if ffi.C.xihq_cur_GetCursorPos(p) == 0 or ffi.C.xihq_cur_ScreenToClient(hwnd, p) == 0 then return nil; end
        local x, y = tonumber(p.x), tonumber(p.y);
        local r = ffi.new('xihq_cur_rect');
        local io = imgui.GetIO();
        if io and ffi.C.xihq_cur_GetClientRect(hwnd, r) ~= 0 and r.r > r.l and r.b > r.t then
            x = x * io.DisplaySize.x / tonumber(r.r - r.l);
            y = y * io.DisplaySize.y / tonumber(r.b - r.t);
        end
        return x, y;
    end,
    -- The import's cursors file (nil: none).
    cursorsFile = function ()
        return AshitaCore:GetInstallPath() .. 'config\\addons\\xihq\\xiv\\cursor\\cursors.lua';
    end,
};

-- ---------------------------------------------------------------- Windows' cursor

M.want = false;           -- XIHQ wants Windows' cursor hidden (its own drawn)
M.onWindowThread = nil;   -- frames run on the window's thread (nil: not known yet)
M.fix = false;            -- Windows' cursor to be shown again (count up to 0) at the next apply
M.HIDDEN_FIX = 0.3;       -- seconds hidden with nothing of XIHQ's drawn before it is shown again
M.REHIDE = 1.0;           -- seconds: hidden again this soon after being shown, it is the game hiding it on purpose
M.gameHides = false;      -- the game hides it (following, auto-run): left hidden until seen shown again
M.padHidden = false;      -- the pad's B hid it (nothing left to cancel): until the mouse moves or clicks

-- One cursor, steadily: whose it is (M.owner: 'xihq', its own drawn and Windows' hidden, or 'windows', Windows'
-- or the game's) changes at once, unless it changed in the last M.CALM seconds: then only once asked for M.STEADY
-- seconds in a row. Something that flips frame to frame (a game menu read on and off, Windows' cursor shown and
-- hidden) never gives two cursors taking turns (a tester on the live game: "oscillating between two mice").
M.owner, M.ownerAt, M.ownerWant, M.ownerSince = 'windows', nil, nil, nil;
M.CALM, M.STEADY = 1.0, 0.3;
-- Windows' cursor shown again by someone (the game) M.CONTEST_N times in M.CONTEST_S seconds while XIHQ hides it:
-- the game keeps showing its own, so XIHQ gives way for M.YIELD seconds (no hiding, nothing of its own drawn over
-- the world) rather than the two taking turns.
M.CONTEST_N, M.CONTEST_S, M.YIELD = 4, 1.0, 30;
M.reshows, M.yieldUntil = {}, nil;
-- Not counted while a mouse button is held or a look turns the camera, nor M.CLICK_QUIET seconds after (M.buttonAt):
-- the game shows its cursor on a press and a release, and the camera's look shows it as it ends; a few clicks or
-- drags gave way to the game's finger for 30 s.
M.CLICK_QUIET, M.buttonAt = 0.5, nil;

---Whether a game menu is up that has the cursor (the game's own then). Its command menu counts (shown in classic
---mode, or up for a moment before XIHQ closes it), but not its fight form: the game keeps that up all the fight
---(as you engage, however you engaged: the right-click menu's Attack, /attack, a pad, a hotbar), hidden and left
---be (modules/ui/cmdmenu), and the game's cursor showed all the fight long in place of XIHQ's (the user, in game).
---The same rule as Esc's (lib/gamestate openPiece). gs: lib/gamestate.
function M.gameMenuUp(gs)
    local menu = gs.menu();
    if menu == 'playermo' then
        -- (XIHQ off, classic mode: the game's menu, shown, is the game's)
        local okC, cm = pcall(require, 'modules.ui.cmdmenu');
        local okO, on = false, false;
        if okC and type(cm) == 'table' and cm.sys then okO, on = pcall(cm.sys.on); end
        if not (okO and on == true) then return true; end
        local okE, engaged = pcall(gs.engaged);
        local okL, leftBe = pcall(gs.cmdmenuLeftBe);
        return not ((okE and engaged == true) or (okL and leftBe == true));
    end
    return not gs.noMenu(menu);
end

---Whether the cursor may be `to`'s now (and it is, then): see M.owner. steady: only once asked for M.STEADY, calm
---or not.
function M.settle(to, immediate, steady)
    if to == M.owner then M.ownerWant = nil; return true; end
    local now = M.sys.now();
    local calm = not steady and (not M.ownerAt or now - M.ownerAt >= M.CALM);
    if not (immediate or calm) then
        if M.ownerWant ~= to then M.ownerWant, M.ownerSince = to, now; return false; end
        if now - M.ownerSince < M.STEADY then return false; end
    end
    M.owner, M.ownerAt, M.ownerWant = to, now, nil;
    return true;
end

-- Windows' shown again while XIHQ hid it: counted; often enough, XIHQ gives way (M.YIELD).
local function reshown()
    local now = M.sys.now();
    local okH, held = pcall(function () return require('modules.ui.init').buttonHeld(); end);
    if (okH and held) or (M.buttonAt and now - M.buttonAt < M.CLICK_QUIET) then return; end
    local list = M.reshows;
    list[#list + 1] = now;
    while #list > 0 and now - list[1] > M.CONTEST_S do table.remove(list, 1); end
    if #list >= M.CONTEST_N then
        M.reshows, M.yieldUntil = {}, now + M.YIELD;
        debug.log("cursor: Windows' shown again %d times in %.1f s while XIHQ hid it: the game's own, for %d s",
            M.CONTEST_N, M.CONTEST_S, M.YIELD);
    end
end

---True while XIHQ gives way to the game's cursor (it kept showing Windows').
function M.yielding()
    return M.yieldUntil ~= nil and M.sys.now() < M.yieldUntil;
end

local function inFront()
    if not M.sys.front then return true; end
    local ok, f = pcall(M.sys.front);
    return not ok or f ~= false;
end

---Windows' cursor shown: its count brought up to 0 (as the camera's look leaves it).
local function countToZero()
    local n, count = 0, M.sys.show(true);
    while count < 0 and n < 20 do count = M.sys.show(true); n = n + 1; end
    if count > 0 then M.sys.show(false); end
end

local function sameThread()
    if M.onWindowThread == nil then
        local ok, same = pcall(M.sys.windowThread);
        M.onWindowThread = not ok or same == true;
        debug.log("cursor: frames are %s the window's thread%s", M.onWindowThread and 'on' or 'NOT on',
            M.onWindowThread and '' or ": Windows' cursor shown and hidden from the mouse event");
    end
    return M.onWindowThread;
end

---Does what M.want says, on the window's thread: hides Windows' cursor while it shows (one step; already
---hidden by the game or the camera, it's left so), or gives back XIHQ's step (the count capped at 0, as the
---camera leaves it).
function M.apply()
    if M.fix then
        M.fix = false;
        if not M.want then
            M.hid = false;
            countToZero();
            -- shown with no shape: the arrow (in front only: in the background GetCursorInfo reads another app's)
            if M.sys.setArrow and inFront() then pcall(M.sys.setArrow); end
            return;
        end
    end
    if M.want then
        if M.hid then
            -- still hidden by XIHQ? By count, never by GetCursorInfo: with the mouse over another app (another
            -- monitor) that reads as shown, and XIHQ hid it a step more every frame; the one step given back on
            -- Alt-Tab then left it hidden over the game until a click (a tester, 2026-12-08)
            local c = M.sys.show(false); M.sys.show(true);   -- the count, unchanged (never crosses 0 while hidden)
            if c + 1 < 0 then return; end
            reshown();
        end
        M.hid = false;                                      -- (shown again by someone: the camera's look ending)
        if not M.sys.showing() then return; end
        M.sys.show(false);
        M.hid = true;
        return;
    end
    if not M.hid then return; end
    M.hid = false;
    -- XIHQ's step back, by count (capped at 0): not on GetCursorInfo, which reads another app's cursor when the
    -- mouse is over it
    local count = M.sys.show(true);
    if count > 0 then M.sys.show(false); end
end

local function want(on)
    M.want = on;
    if sameThread() then M.apply(); end
end

---Hides Windows' cursor; true when XIHQ draws its own (it hid it).
local function hideOs()
    want(true);
    return M.hid and not M.sys.showing();
end

---Gives Windows' cursor back, if XIHQ hid it.
function M.release() want(false); end

---A look ending (the camera letting go, on the window's thread): true when XIHQ's cursor comes back after it. XIHQ
---takes the look's last hiding step as its own then, and the camera leaves the cursor hidden by it: Windows' never
---shows between (shown by the camera and hidden at the next frame, it flashed on every release: a tester, 2026-12-09).
function M.takeLookStep()
    local was = M.lookFromXihq;
    M.lookFromXihq = nil;
    if was == nil then was = M.owner == 'xihq' and M.want == true; end   -- (a look over before a frame saw it)
    if not was or M.yielding() or M.padHidden or not inFront() then return false; end
    M.want, M.hid = true, true;
    return true;
end

---True while XIHQ draws its own cursor (Windows' hidden by XIHQ, not by the game).
function M.drawing() return M.want == true; end

---Windows' cursor shown now, whatever hid it (/xihq unstick; unload). Also at the next mouse message, which
---is on the window's thread whatever thread this runs on.
function M.restore()
    M.want, M.fix, M.fixNext, M.padHidden = false, true, true, false;
    M.hidSince = nil;
    if sameThread() then M.apply(); end
end

---The window gone to the background (Alt-Tab, a click on another monitor): Windows' cursor shown whole, whatever
---hid it, so the mouse over the game unfocused shows the arrow (XIHQ draws nothing then); again at the window's
---next mouse message (over it: its own cursor), where the arrow is set if it has no shape. Back in front, XIHQ's.
function M.toBackground()
    M.wasFront = false;
    M.want, M.fix, M.fixNext, M.hidSince = false, true, true, nil;
    debug.log("cursor: window in the background: Windows' cursor shown");
    if sameThread() then M.apply(); end
end

---What Windows' cursor is now, in a line: shown or hidden, its handle, the show count on this thread, whether it
---is kept in a rectangle, and the thread (the window's or not).
function M.state()
    local ci = ffi.new('xihq_cur_info'); ci.cbSize = ffi.sizeof('xihq_cur_info');
    local okI = ffi.C.xihq_cur_GetCursorInfo(ci) ~= 0;
    local count = M.sys.show(true); M.sys.show(false); count = count - 1;   -- reads the count, leaves it
    local r = ffi.new('xihq_cur_rect');
    local clip = ffi.C.xihq_cur_GetClipCursor(r) ~= 0 and ('%d,%d-%d,%d'):format(r.l, r.t, r.r, r.b) or '?';
    local okT, same = pcall(M.sys.windowThread);
    return ('%s, handle %s, count %d on this thread (%s), kept in %s'):format(
        okI and (bit.band(ci.flags, 1) ~= 0 and 'shown' or 'hidden') or '?',
        okI and (ci.hCursor == nil and 'none' or ('0x%X'):format(tonumber(ffi.cast('uintptr_t', ci.hCursor)))) or '?',
        count, okT and (same and "the window's" or "NOT the window's") or '?', clip);
end

-- The arrow, if Windows' cursor has no shape. SetCursor acts for the thread it runs on: the window's, to count.
local function arrowIfNone()
    local ci = ffi.new('xihq_cur_info'); ci.cbSize = ffi.sizeof('xihq_cur_info');
    if ffi.C.xihq_cur_GetCursorInfo(ci) ~= 0 and ci.hCursor == nil then
        ffi.C.xihq_cur_SetCursor(ffi.C.xihq_cur_LoadCursorA(nil, 32512));   -- IDC_ARROW
    end
end
M.sys.setArrow = arrowIfNone;

---Windows' cursor made whole: the show count up to 0, no rectangle keeping it in, the arrow if it has no shape;
---here, and again on the window's thread at its next mouse message (the count and the shape are that thread's).
---/xihq cursor (say: a line in the chat; the details go to the debug log); load and unload.
function M.normalize(say)
    local okB, before = pcall(M.state);
    debug.log('cursor: before %s', tostring(before));
    M.want, M.hid, M.fixNext, M.hidSince, M.gameHides, M.fixedAt = false, false, true, nil, false, nil;
    M.owner, M.ownerAt, M.ownerWant, M.reshows, M.yieldUntil = 'windows', nil, nil, {}, nil;
    pcall(countToZero);
    pcall(ffi.C.xihq_cur_ClipCursor, nil);
    pcall(arrowIfNone);
    local okA, after = pcall(M.state);
    debug.log("cursor: after %s (the window's thread at its next mouse message)", tostring(after));
    if say then say('Cursor reset.'); end
end

---Nothing of XIHQ's drawn and no look: Windows' cursor hidden over the game window in front for HIDDEN_FIX
---seconds is shown again (a step left over from somewhere).
---Hidden again within REHIDE of being shown, it is the game hiding it (as it does following someone): it is left
---hidden then, until seen shown again (showing it each time made it flicker).
function M.fixHidden()
    local okC, cam = pcall(require, 'modules.camera.init');
    local looking = okC and ((cam.lookActive and cam.lookActive()) or (cam.L and cam.L.looking));
    local io = imgui.GetIO();
    -- seen: shown, with a shape (shown with none, SetCursor(NULL), is nothing on screen: a tester's "no visible
    -- mouse at all"; the arrow is set with the count)
    local okS, none = pcall(function () return M.sys.shapeless and M.sys.shapeless(); end);
    local seen = M.sys.showing() and not (okS and none == true);
    if seen then
        M.gameHides = false;                    -- shown by the game again (or XIHQ's showing it took)
        if M.fixedAt then M.seenShown = true; end
    end
    if M.want or looking or not inFront() or (io and io.MouseDrawCursor) or seen then
        M.hidSince = nil;
        return;
    end
    if M.gameHides then return; end
    local now = M.sys.now();
    if M.fixedAt then
        -- shown and hidden again at once, or never shown at all after a REHIDE: the game hides it (or nothing
        -- XIHQ does shows it): one try, then left alone until it is seen shown (/xihq cursor still forces it)
        local soon = now - M.fixedAt < M.REHIDE;
        if (M.seenShown and soon) or (not M.seenShown and not soon) then
            M.gameHides, M.fixedAt, M.seenShown = true, nil, nil;
            debug.log("cursor: still hidden after showing it: the game's doing, left hidden");
            return;
        end
        if not M.seenShown then return; end   -- the showing waits for the window's next mouse message
        M.fixedAt, M.seenShown = nil, nil;      -- shown a while: that one took
    end
    M.hidSince = M.hidSince or now;
    if now - M.hidSince < M.HIDDEN_FIX then return; end
    M.hidSince, M.fixedAt, M.seenShown = nil, now, nil;
    debug.log("cursor: Windows' %s with nothing of XIHQ's drawn: shown again", (okS and none == true) and 'shown with no shape' or 'hidden');
    M.fix = true;
    if sameThread() then M.apply(); end
end

---The window's mouse messages (on its thread): where the cursor is shown and hidden when frames run on another.
function M.mouse()
    if M.fixNext then
        M.fixNext = false;
        if not M.want then
            pcall(countToZero);
            pcall(ffi.C.xihq_cur_ClipCursor, nil);
            pcall(arrowIfNone);
        end
    end
    -- (with XIHQ's drawn, hidden again at each mouse message too: the game shows Windows' on a press and a release,
    -- and a frame of it was the game's finger beside XIHQ's)
    if M.onWindowThread == false or M.want then M.apply(); end
    -- over the window in the background (its mouse messages come only then): the arrow if it has no shape
    if not M.want and not inFront() then pcall(M.sys.setArrow or arrowIfNone); end
end

-- ---------------------------------------------------------------- who is under it

M.PEOPLE_EVERY, M.PICK_EVERY = 0.3, 0.12;   -- seconds: who is around, re-read; the pick, redone if still
local people, peopleAt = nil, -1;
local last = { x = nil, y = nil, at = -1 };

---What a right-click at x, y would do (interact.hoverKind) and on whom.
function M.under(x, y)
    local now = M.sys.now();
    if not people or now - peopleAt >= M.PEOPLE_EVERY then
        people, peopleAt = targeting().people(50, false, true), now;
    end
    local idx = targeting().at(x, y, people, true);
    if not idx and targeting().doorNear then idx = targeting().doorNear(x, y); end   -- as the clicks do
    return interact().hoverKind(idx), idx;
end

-- ---------------------------------------------------------------- FFXIV's cursors, if imported

local imported, triedAt = nil, -100;   -- { [kind] = { tex, w, h, hx, hy } }

local function loadImported()
    local now = M.sys.now();
    if imported ~= nil or now - triedAt < 5 then return imported or nil; end
    triedAt = now;
    local okF, file = pcall(M.sys.cursorsFile);
    if not okF then return nil; end
    local ok, list = pcall(dofile, file);
    if not ok or type(list) ~= 'table' then return nil; end
    local dir = file:match('^(.*\\)') or '';
    local gfx = require('modules.ui.gfx');
    local out = {};
    for kind, e in pairs(list) do
        if type(e) == 'table' and type(e.file) == 'string' then
            local sets = {};
            for _, v in ipairs({ e, type(e.small) == 'table' and e.small or nil }) do
                local tex = type(v.file) == 'string' and gfx.file(dir .. v.file) or nil;
                if tex then
                    local hot = type(v.hot) == 'table' and v.hot or {};
                    local box = type(v.box) == 'table' and v.box or nil;   -- { x0, y0, x1, y1 }: its solid pixels
                    local w, h = tonumber(v.w) or 32, tonumber(v.h) or 32;
                    sets[#sets + 1] = { tex = tex, w = w, h = h, size = tonumber(v.size) or h,
                        hx = tonumber(hot[1] or hot.x) or 0, hy = tonumber(hot[2] or hot.y) or 0,
                        artH = box and (tonumber(box[4]) or 0) - (tonumber(box[2]) or 0) or nil };
                end
            end
            if #sets > 0 then
                table.sort(sets, function (a, b) return a.size < b.size; end);
                out[kind] = sets;
            end
        end
    end
    imported = out;
    debug.log('cursor: FFXIV cursors imported: %d', (function () local n = 0; for _ in pairs(out) do n = n + 1; end return n; end)());
    return imported;
end

---Forgets the imported cursors (after an import), so they're read again.
function M.reload() imported, triedAt = nil, -100; end

-- ---------------------------------------------------------------- size

-- XIV's arrow is solid over this much of its picture's height (66 of 128), when the import gives no box.
M.ART_FRAC = 66 / 128;
M.DRAWN_H = 25;      -- the drawn arrow's height, in its own units (-2 .. 23)
M.ARROW_H = 19;      -- Windows' standard arrow (32 px cursor at 100%) when it can't be measured

---The height of XIV's arrow art in a picture size's pixels (64, 128): its box, else as the size gives. One
---figure for all kinds of that size, so the cursors keep XIV's sizes to one another.
local function artHeight(list, size)
    local best;
    for _, set in ipairs(list.arrow or {}) do
        if set.size == size and set.artH and set.artH > 0 then return set.artH; end
        if set.artH and set.artH > 0 and not best then best = set.artH * size / set.size; end
    end
    return best or size * M.ART_FRAC;
end

---The picture size to draw from for an arrow h tall: the smallest whose arrow is at least that tall (scaled
---down, never up, while one is), else the largest.
local function pickSize(list, h)
    local sizes, seen = {}, {};
    for _, sets in pairs(list) do
        for _, set in ipairs(sets) do
            if not seen[set.size] then seen[set.size] = true; sizes[#sizes + 1] = set.size; end
        end
    end
    table.sort(sizes);
    for _, sz in ipairs(sizes) do
        if artHeight(list, sz) >= h then return sz; end
    end
    return sizes[#sizes];
end
M.pickSize = function (h) return pickSize(loadImported() or {}, h); end

local lastSaid;
---Windows' arrow height, in the game's drawing pixels (ImGui's): what it is on screen, taken into the size the
---game draws at. info: what it came from.
function M.arrowHeight()
    local io = imgui.GetIO();
    local dh = io and io.DisplaySize and io.DisplaySize.y or 0;
    local okA, a = pcall(M.sys.arrow);
    local okW, win = pcall(M.sys.window);
    a = okA and a or nil; win = okW and win or nil;
    local h = a and a.h or M.ARROW_H;
    local k = (win and win.h > 0 and dh > 0) and dh / win.h or 1;
    local px = h * k;
    if debug.on then
        local said = ('%s|%s|%s'):format(a and a.handle or '-', win and (win.w .. 'x' .. win.h) or '-', dh);
        if said ~= lastSaid then
            lastSaid = said;
            debug.log("cursor: Windows' arrow %s; game window %s (%d dpi, cursor size %s), drawn at %dx%d: %.1f px there",
                a and ('%dx%d px of its %d px picture (%s)'):format(a.w, a.h, a.size,
                    a.system and "Windows' standard arrow" or "a cursor of the game's or an add-on's")
                    or ('not measured: %d px taken'):format(M.ARROW_H),
                win and (win.w .. 'x' .. win.h) or '?', win and win.dpi or 0, win and tostring(win.cursor) or '?',
                io and io.DisplaySize and io.DisplaySize.x or 0, dh, px);
        end
    end
    return px, a, win;
end

---ui.cursor_size as a factor (Auto: 1).
function M.sizeFactor(S)
    local v = type(S) == 'table' and tonumber(rawget(S, 'cursor_size')) or nil;
    if not v or v <= 0 then return 1; end
    return math.max(0.25, math.min(v / 100, 5));
end

-- The arrow's height at the HUD's 100% (1080p): XIHQ's cursors are sized with the HUD, not from Windows' arrow (a
-- cursor mod's, or none at all on a client whose own cursor isn't drawn, measured 0).
M.BASE_H = 24;

---The arrow height XIHQ's cursors are drawn at (ImGui pixels): BASE_H at the HUD's size.
function M.size(S)
    local okT, theme = pcall(require, 'modules.ui.theme');
    local s = okT and tonumber(theme.s) or 1;
    if not s or s <= 0 then s = 1; end
    return M.BASE_H * s * M.sizeFactor(S);
end

---Whether XIHQ draws its own arrow over the game (ui.game_cursor = true: the game's own instead, for cursor mods).
---Without it a client whose own cursor isn't drawn showed none at all (a tester: "no visible mouse at all").
function M.own(S)
    return type(S) == 'table' and S.enabled ~= false and rawget(S, 'game_cursor') ~= true;
end

-- ImGui's cursor asked for over its windows: the arrow (0) can be XIHQ's; another (a text box's, a resize) is
-- Windows' (ImGui gives it its shape).
local function imguiArrow()
    local ok, c = pcall(imgui.GetMouseCursor);
    return ok and c == 0;
end

---The cursor XIHQ draws for ImGui's other shapes, where the game hid Windows' (none showed): XIV's of that shape
---when imported, else XIHQ's arrow; nil when ImGui asks for none.
function M.imguiShape()
    local ok, c = pcall(imgui.GetMouseCursor);
    if not ok or type(c) ~= 'number' or c < 0 then return nil; end   -- (ImGuiMouseCursor_None: none)
    local function enum(name, n) local v = rawget(_G, name); return type(v) == 'number' and v or n; end
    local map = {
        [enum('ImGuiMouseCursor_TextInput', 1)] = 'text', [enum('ImGuiMouseCursor_ResizeAll', 2)] = 'grabbing',
        [enum('ImGuiMouseCursor_ResizeNS', 3)] = 'resize_ns', [enum('ImGuiMouseCursor_ResizeEW', 4)] = 'resize_we',
        [enum('ImGuiMouseCursor_ResizeNESW', 5)] = 'resize_nesw', [enum('ImGuiMouseCursor_ResizeNWSE', 6)] = 'resize_nwse',
        [enum('ImGuiMouseCursor_Hand', 7)] = 'link', [enum('ImGuiMouseCursor_NotAllowed', 10)] = 'no',
    };
    return map[c] or 'arrow';
end

---Windows' cursor on screen now: shown, with a shape.
local function windowsShows()
    if not M.sys.showing() then return false; end
    local ok, none = pcall(function () return M.sys.shapeless and M.sys.shapeless(); end);
    return not (ok and none == true);
end

---For /xihq cursor size: what it is and where that comes from.
function M.describe(S)
    local v = type(S) == 'table' and tonumber(rawget(S, 'cursor_size')) or nil;
    return {
        ('Cursor: %s, %s. Hover cursors: %s.'):format(M.own(S) and "XI:HQ's" or "the game's",
            (v and v > 0) and ('%d%%'):format(v) or 'Auto (with the HUD)',
            (type(S) == 'table' and rawget(S, 'hover_cursor') == false) and 'off' or 'on'),
        ('Drawn %d px tall.'):format(math.floor(M.size(S) + 0.5)),
    };
end

---/xihq cursor hover [on|off]: XIHQ's hover cursors (talk, interact, attack...) on or off (ui.hover_cursor).
---Returns whether it changed the setting, or nil and a usage line for anything else.
function M.hoverSetting(u, v)
    v = v and tostring(v):lower();
    if v == nil then return false; end
    if v == 'on' then u.hover_cursor = true; return true; end
    if v == 'off' then u.hover_cursor = false; return true; end
    return nil, 'Use /xihq cursor hover <on|off>.';
end

-- ---------------------------------------------------------------- drawn cursors

local function col(c, a)
    local theme = require('modules.ui.theme');
    return theme.u32(c, a);
end

-- The arrow: its tip at the point.
local function arrow(dl, x, y, s)
    local C = require('modules.ui.theme').C;
    local p = function (ax, ay) return { x + ax * s, y + ay * s }; end
    local dark, fill = col({ 0.05, 0.04, 0.03, 1 }), col(C.accent);
    dl:AddTriangleFilled(p(-1, -2), p(-1, 20), p(15, 15), dark);
    dl:AddQuadFilled(p(4, 13), p(8, 12), p(12, 21), p(8, 23), dark);
    dl:AddTriangleFilled(p(0, 0), p(0, 17), p(12, 13), fill);
    dl:AddQuadFilled(p(4.6, 13.4), p(7.4, 12.6), p(10.6, 20), p(8.4, 21), fill);
    dl:AddLine(p(0.8, 1.5), p(0.8, 15), col(C.title, 0.9), 1 * s);
end

-- The badge beside the arrow: a dark disc with the kind's mark.
local MARKS = {};
function MARKS.talk(dl, cx, cy, s, fg, dark)
    dl:AddRectFilled({ cx - 6.5 * s, cy - 5 * s }, { cx + 6.5 * s, cy + 3.5 * s }, fg, 3.5 * s);
    dl:AddTriangleFilled({ cx - 3.5 * s, cy + 3 * s }, { cx + 0.5 * s, cy + 3 * s }, { cx - 4.5 * s, cy + 7 * s }, fg);
    for k = -1, 1 do dl:AddCircleFilled({ cx + k * 3.2 * s, cy - 0.8 * s }, 1.1 * s, dark, 8); end
end
function MARKS.interact(dl, cx, cy, s, fg)
    -- a hand, fingers up
    dl:AddRectFilled({ cx - 4 * s, cy - 0.5 * s }, { cx + 4.5 * s, cy + 6.5 * s }, fg, 2 * s);
    local tops = { -4.5, -6.5, -6, -4 };
    for k = 0, 3 do
        local fx = cx - 4 * s + k * 2.2 * s;
        dl:AddRectFilled({ fx, cy + tops[k + 1] * s }, { fx + 1.8 * s, cy + 1 * s }, fg, 0.9 * s);
    end
    dl:AddQuadFilled({ cx - 4 * s, cy + 1 * s }, { cx - 7.5 * s, cy - 1.5 * s }, { cx - 8 * s, cy + 0.2 * s },
        { cx - 4 * s, cy + 4 * s }, fg);
end
function MARKS.attack(dl, cx, cy, s, fg, dark, accent)
    -- a sword, point up and right
    dl:AddLine({ cx - 3 * s, cy + 3 * s }, { cx + 6.5 * s, cy - 6.5 * s }, fg, 2.6 * s);
    dl:AddTriangleFilled({ cx + 5.2 * s, cy - 7.4 * s }, { cx + 7.6 * s, cy - 7.6 * s }, { cx + 7.4 * s, cy - 5.2 * s }, fg);
    dl:AddLine({ cx - 6 * s, cy }, { cx, cy + 6 * s }, accent, 2.2 * s);
    dl:AddLine({ cx - 3 * s, cy + 3 * s }, { cx - 6.5 * s, cy + 6.5 * s }, accent, 2.2 * s);
end
function MARKS.mining(dl, cx, cy, s, fg, dark, accent)
    dl:AddBezierCubic({ cx - 7 * s, cy - 1 * s }, { cx - 3 * s, cy - 7 * s }, { cx + 3 * s, cy - 7 * s },
        { cx + 7 * s, cy - 1 * s }, fg, 2.4 * s);
    dl:AddLine({ cx, cy - 5.5 * s }, { cx, cy + 7 * s }, accent, 2.2 * s);
end
function MARKS.logging(dl, cx, cy, s, fg, dark, accent)
    dl:AddLine({ cx - 4 * s, cy + 7 * s }, { cx + 2 * s, cy - 6 * s }, accent, 2.2 * s);
    dl:AddQuadFilled({ cx + 0.5 * s, cy - 6.5 * s }, { cx + 7 * s, cy - 6 * s }, { cx + 6 * s, cy + 0.5 * s },
        { cx - 0.8 * s, cy - 2 * s }, fg);
end
function MARKS.harvesting(dl, cx, cy, s, fg, dark, accent)
    dl:AddBezierCubic({ cx - 2 * s, cy + 1 * s }, { cx - 6 * s, cy - 7 * s }, { cx + 6 * s, cy - 9 * s },
        { cx + 6 * s, cy - 1 * s }, fg, 2.2 * s);
    dl:AddLine({ cx - 2 * s, cy + 1 * s }, { cx - 6 * s, cy + 7 * s }, accent, 2.4 * s);
end
function MARKS.examine(dl, cx, cy, s, fg, dark, accent)
    -- a lens
    dl:AddCircle({ cx + 1.5 * s, cy - 1.5 * s }, 4.6 * s, fg, 20, 2.2 * s);
    dl:AddLine({ cx - 1.8 * s, cy + 1.8 * s }, { cx - 6.5 * s, cy + 6.5 * s }, accent, 2.6 * s);
end
M.MARKS = MARKS;

---Draws a cursor of a kind with its point at x, y.
-- XIV has no gathering cursors: it shows its interact one there.
M.IMPORTED_AS = { mining = 'interact', logging = 'interact', harvesting = 'interact' };

---h: the arrow's height to match (M.size); every kind is drawn at the scale that gives its arrow that height.
function M.drawCursor(dl, kind, x, y, h)
    local list = loadImported() or {};
    local sets = list[kind] or list[M.IMPORTED_AS[kind] or ''];
    if sets then
        local want = pickSize(list, h);
        local tex = sets[#sets];
        for _, set in ipairs(sets) do if set.size >= want then tex = set; break; end end
        local k = h / artHeight(list, tex.size);
        local x0, y0 = x - tex.hx * k, y - tex.hy * k;
        dl:AddImage(tex.tex.ptr, { x0, y0 }, { x0 + tex.w * k, y0 + tex.h * k }, { 0, 0 }, { 1, 1 }, 0xFFFFFFFF);
        return 'imported';
    end
    local C = require('modules.ui.theme').C;
    local s = h / M.DRAWN_H;
    arrow(dl, x, y, s);
    local mark = MARKS[kind];
    if mark then
        local cx, cy = x + 20 * s, y + 21 * s;
        dl:AddCircleFilled({ cx, cy }, 10.5 * s, col({ 0.05, 0.04, 0.03, 0.92 }), 24);
        dl:AddCircle({ cx, cy }, 10.5 * s, col(C.gold, 0.9), 24, 1.2 * s);
        local fg = kind == 'attack' and col({ 0.92, 0.92, 0.95, 1 }) or col(C.title);
        mark(dl, cx, cy, s, fg, col({ 0.05, 0.04, 0.03, 1 }), col(C.gold));
    end
    return 'drawn';
end

-- ---------------------------------------------------------------- each frame

---Whether the hover cursor is on (XIHQ on with click targeting, and ui.hover_cursor not false).
function M.on(S)
    if not interact().enabled then return false; end
    if type(S) == 'table' and (S.enabled == false or rawget(S, 'hover_cursor') == false) then return false; end
    return true;
end

local function setKind(kind, idx, why)
    if kind == M.kind and idx == M.idx then return; end
    M.kind, M.idx = kind, idx;
    if not debug.on then return; end
    if kind then
        local ent = AshitaCore:GetMemoryManager():GetEntity();
        debug.log('cursor: %s over %d %s (render %08X, spawn %X)', kind, idx or 0, tostring(ent:GetName(idx or 0)),
            ent:GetRenderFlags0(idx or 0) or 0, ent:GetSpawnFlags(idx or 0) or 0);
    else
        debug.log('cursor: Windows\' (%s)', why or 'nothing there');
    end
end

-- A XIHQ control under the mouse asks for a cursor each frame it is hovered (the Main Menu's buttons and their
-- lists: the pointing hand, 'link'). Only XIV's imported one: drawn ones are for the world. Asked while the
-- windows draw, after this frame's M.frame, so the next frame shows it.
M.frames, M.asked = 0, nil;

function M.point(kind) M.asked = { kind = kind or 'link', at = M.frames }; end

-- XIHQ's cursor goes over everything else XIHQ draws in the frame (a dragged item's icon, tooltips, menus, all on the
-- foreground list after M.frame ran: the dragged icon over the cursor, a tester, 2026-12-09). M.frame draws into this
-- queue; M.drawLast, at the frame's end, puts it on the foreground list. M.deferDraw: set by xihq.lua, which calls
-- M.drawLast (left out, it is drawn at once, as the specs that read the draw list after M.frame expect).
M.queue, M.deferDraw = nil, false;
local function layer()
    local q = M.queue;
    if not q then return imgui.GetForegroundDrawList(); end
    return setmetatable({}, { __index = function (_, k)
        return function (_, ...) q[#q + 1] = { k, select('#', ...), ... }; end;
    end });
end
M.layer = layer;

---The frame's end (xihq.lua, after every window, tooltip and dragged icon): XIHQ's cursor drawn, last.
function M.drawLast()
    local q = M.queue;
    M.queue = nil;
    if not q or #q == 0 then return; end
    local dl = imgui.GetForegroundDrawList();
    for _, c in ipairs(q) do dl[c[1]](dl, unpack(c, 3, c[2] + 2)); end
end

---The cursor a control asked for, drawn: true when it was (Windows' hidden meanwhile).
local function asked(S)
    local a = M.asked;
    if not a or a.at < M.frames - 1 then M.asked = nil; return false; end
    if not inFront() then return false; end
    if type(S) ~= 'table' or S.enabled == false or rawget(S, 'hover_cursor') == false then return false; end
    local list = loadImported();
    if not (list and list[a.kind]) then return false; end
    local io = imgui.GetIO();
    if not io then return false; end
    if io.MouseDrawCursor then
        -- the game hid Windows' cursor (an event: the choice box) and XIHQ draws ImGui's: XIV's in its place,
        -- ImGui's left out this frame (given back at the next, M.frame)
        local x, y = imgui.GetMousePos();
        if type(x) == 'table' then x, y = x.x or x[1], x.y or x[2]; end
        if not x or not y then return false; end
        io.MouseDrawCursor = false;
        M.tookImgui = true;
        M.drawCursor(layer(), a.kind, x, y, M.size(S));
        M.saidAsked(a.kind, "in place of ImGui's");
        return true;
    end
    local okC, cam = pcall(require, 'modules.camera.init');
    if okC and ((cam.lookActive and cam.lookActive()) or (cam.L and cam.L.looking)) then return false; end
    if require('modules.ui.init').buttonHeld() then return false; end
    local x, y = imgui.GetMousePos();
    if type(x) == 'table' then x, y = x.x or x[1], x.y or x[2]; end
    if not x or not y then return false; end
    -- Windows' hidden meanwhile; already hidden by the game (the live game, plain D3D8), XIV's is drawn all the
    -- same: left out then, nothing at all showed over a menu's rows (a tester, HUD Layout's menu, 2026-12-09)
    if M.yielding() then return false; end   -- the game's own showing: no hand over it
    hideOs();
    M.owner, M.ownerAt, M.ownerWant = 'xihq', M.owner == 'xihq' and M.ownerAt or M.sys.now(), nil;
    M.drawCursor(layer(), a.kind, x, y, M.size(S));
    M.saidAsked(a.kind, "in place of Windows'");
    return true;
end

---'button held' while a mouse button is held: the game's cursor (S: the ui settings). Never with XIHQ's own (the
---default): a press, a click or a drag keeps it (only a look hides it, the camera's doing); nor for a left press the
---camera holds back over the world (a click or a drag, not known until it moves or is let go). Handed to Windows',
---the game showed its own (a pointing finger) on every click, and beside XIHQ's on a drag (a tester, 2026-12-09).
function M.buttonBusy(S)
    if M.own(S) then return nil; end
    if not require('modules.ui.init').buttonHeld() then return nil; end
    local okC, cam = pcall(require, 'modules.camera.init');
    if okC and cam.pressPending and cam.pressPending() then return nil; end
    return 'button held';
end

---Logs (/xihq debug) a control's cursor once each time it starts showing; nil: none now.
function M.saidAsked(kind, how)
    if kind == M.askedShown then return; end
    M.askedShown = kind;
    if kind then debug.log("cursor: %s over a XIHQ control (XIV's, %s)", kind, how or ''); end
end

---Each frame (from the UI's draw). S: the ui settings.
local frame;
function M.frame(S)
    M.queue = M.deferDraw and {} or nil;
    frame(S);
    -- the lost-cursor fix only where XIHQ hides it: XIHQ on, in the world, no event, game menu, look or held
    -- button (the game hides it on purpose in cutscenes and key-driven menus; classic mode leaves it alone)
    if M.want or not (M.on(S) or M.own(S)) then M.hidSince = nil; return; end
    local okB, busy = pcall(M.sys.busy);
    if okB and not busy then okB, busy = pcall(M.buttonBusy, S); end
    if okB and busy then M.hidSince = nil; return; end
    pcall(M.fixHidden);
end

---Whether XIHQ wants ImGui's own cursor drawn (the game hid Windows'): its windows' or the choice box's.
local function imguiCursorWanted()
    local okU, ui = pcall(require, 'modules.ui.init');
    local okT, talk = pcall(require, 'modules.ui.windows.talk');
    return (okU and ui.drawsCursor == true) or (okT and talk.choice and talk.choice.drawsCursor == true) or false;
end
M.imguiCursorWanted = imguiCursorWanted;

frame = function (S)
    M.frames = M.frames + 1;
    do   -- a button held, or a look: see M.CLICK_QUIET
        local okH, held = pcall(function () return require('modules.ui.init').buttonHeld(); end);
        local okC, cam = pcall(require, 'modules.camera.init');
        if (okH and held) or (okC and cam.lookActive and cam.lookActive()) then M.buttonAt = M.sys.now(); end
    end
    if M.tookImgui then   -- ImGui's cursor, left out last frame for XIV's: back as its owner wants it
        M.tookImgui = false;
        local io = imgui.GetIO();
        if io then io.MouseDrawCursor = M.imguiCursorWanted(); end
    end
    if M.padHidden and inFront() then
        -- B with nothing left to cancel (modules/pad/wire): no cursor, Windows' or XIHQ's or ImGui's, until the mouse
        -- moves or clicks (modules/pad/nav mouseSeen)
        setKind(nil, nil, 'hidden by the pad');
        M.wasFront = true;   -- (in front: going to the background later shows Windows' cursor again)
        local io = imgui.GetIO();
        if io and io.MouseDrawCursor then io.MouseDrawCursor = false; M.tookImgui = true; end
        hideOs();
        return;
    end
    if asked(S) then setKind(nil, nil, 'a XIHQ control'); return; end
    M.saidAsked(nil);
    if not inFront() then
        setKind(nil, nil, 'window in the background');
        M.settle('windows', true);
        M.release();
        if M.wasFront ~= false then M.toBackground(); end
        return;
    end
    M.wasFront = true;
    local hover, own = M.on(S), M.own(S);
    if not hover and not own then setKind(nil, nil, 'off'); M.settle('windows', true); M.release(); return; end
    local io = imgui.GetIO();
    if not io or io.MouseDrawCursor then setKind(nil, nil, 'a window'); M.settle('windows', true); M.release(); return; end
    local x, y = imgui.GetMousePos();
    if type(x) == 'table' then x, y = x.x or x[1], x.y or x[2]; end
    -- a left press the camera holds back: ImGui's mouse stays where it was pressed (XIHQ's stood still while the
    -- mouse moved on): Windows' position then
    local okC, cam = pcall(require, 'modules.camera.init');
    if okC and cam.pressPending and cam.pressPending() and M.sys.mousePos then
        local okP, px, py = pcall(M.sys.mousePos);
        if okP and px and py then x, y = px, py; end
    end
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;
    if not x or not y or x < 0 or y < 0 or x >= sw or y >= sh then
        setKind(nil, nil, 'off the window'); M.settle('windows', true); M.release(); return;
    end
    local now = M.sys.now();
    if windowsShows() then M.shownAt = now; end
    local function draw(kind) M.drawCursor(layer(), kind, x, y, M.size(S)); end
    -- Windows' (the game's). Over a XIHQ window (overXihq), where the game hid it a while, XIHQ draws one all the
    -- same, of the shape ImGui asks for (Windows' not hidden by XIHQ for it): over its own windows a cursor shows.
    local function asWindows(why, overXihq)
        if why then setKind(nil, nil, why); end
        M.release();
        if overXihq and not M.hid and not windowsShows() and now - (M.shownAt or -1e9) >= M.STEADY then
            local shape = M.imguiShape();
            if shape then draw(shape); end
        end
    end
    -- XIHQ's: Windows' hidden, its own drawn (the game's, ui.game_cursor: where the game hid it, hidden it stays)
    local function asXihq(kind)
        M.lastKind = kind;
        if not hideOs() and not own then return; end
        local dl = layer();
        local vc = package.loaded['modules.pad.vcursor'];   -- (the pad's cursor on: XIV's hand for the arrow)
        if kind == 'arrow' and vc and vc.hand and vc.hand(dl, x, y, M.size(S)) then return; end
        M.drawCursor(dl, kind, x, y, M.size(S));
    end
    local function toWindows(why, immediate, overXihq, steady)
        if M.settle('windows', immediate, steady) then asWindows(why, overXihq); else asXihq(M.lastKind or 'arrow'); end
    end
    -- back from a look: XIHQ's at once (the camera showed Windows' as it let go: the game's finger, 0.3 s)
    local afterLook = M.afterLook;
    M.afterLook = nil;
    local function toXihq(kind)
        if M.settle('xihq', afterLook) then asXihq(kind); else asWindows(nil, io.WantCaptureMouse); end
    end
    -- another add-on's window drawn over Ashita's (XIris's panel, lib/overlays) has the mouse: XIHQ's own would be
    -- drawn under it, Windows' shows over it
    local okO, other = pcall(function () return require('lib.overlays').hasMouse(); end);
    if okO and other == true then toWindows("another add-on's window", true, false); return; end
    if M.yielding() then toWindows("the game's own (it kept showing Windows')", true, io.WantCaptureMouse); return; end
    local busy = M.sys.busy() or M.buttonBusy(S);
    if busy then
        -- the game's (a game menu, an event, a button held); at once out of the world or turning the camera. A button
        -- only once held M.STEADY: the camera hears of a press a frame or so after it is down, and then hides the
        -- cursor for a look (Windows' shown meanwhile was the game's finger, a flash)
        local now_ = busy == 'not in the world' or busy == 'looking';
        -- a look begins: whether XIHQ's cursor showed before it (M.takeLookStep: it comes back at its end)
        if busy == 'looking' and not afterLook then M.lookFromXihq = M.owner == 'xihq'; end
        if busy ~= 'looking' then M.lookFromXihq = nil; end
        toWindows(busy, now_, io.WantCaptureMouse and not now_, busy == 'button held');
        M.afterLook = busy == 'looking' or nil;
        return;
    end
    local kind;
    if io.WantCaptureMouse then
        -- over a XIHQ window: XIHQ's arrow while ImGui asks for the arrow; its other shapes (and the arrow with
        -- ui.game_cursor) are Windows', or drawn by XIHQ where the game hid that (asWindows)
        setKind(nil, nil, 'a window');
        if not (own and imguiArrow()) then toWindows('a window', false, true); return; end
        kind = 'arrow';
    else
        if hover then
            if x ~= last.x or y ~= last.y or now - last.at >= M.PICK_EVERY then
                last.x, last.y, last.at = x, y, now;
                local ok, k, idx = pcall(M.under, x, y);
                if not ok then debug.log('cursor: %s', tostring(k)); k, idx = nil, nil; end
                setKind(k, idx);
            end
        else
            setKind(nil, nil, 'hover cursors off');
        end
        kind = M.kind or (own and 'arrow' or nil);
    end
    if not kind then toWindows('nothing there', false, false); return; end
    -- XIHQ's own cursor: drawn whatever the game did with Windows' (a stock client may hide it, or give it no
    -- shape)
    toXihq(kind);
end

---XIHQ going (unload) or off: every cursor as the game has it. Windows' shown (the count at 0, a look's last step
---or a step XIHQ hid dropped), with a shape, kept in no rectangle; ImGui's own off (left on, ImGui's backend takes
---Windows' shape away at each mouse move; no cursor at all after /addon unload on retail, 2026-12-09).
function M.unload()
    M.padHidden, M.lookFromXihq, M.tookImgui, M.asked, M.queue, M.deferDraw = false, nil, false, nil, nil, false;
    setKind(nil, nil, 'unload');
    local okI, io = pcall(imgui.GetIO);
    if okI and io then io.MouseDrawCursor = false; end
    for _, name in ipairs({ 'modules.ui.init', 'modules.ui.windows.choice' }) do   -- (ImGui's cursor, by its owners)
        local m = package.loaded[name];
        if type(m) == 'table' then m.drawsCursor = false; end
    end
    M.release();
    M.apply();   -- now, whatever the thread: no mouse message comes after
    pcall(M.normalize);   -- and whole, whatever left it hidden (the arrow if it has no shape)
    -- Ashita unloads on its command thread: all the above reached that thread's count and shape, not the window's.
    -- The same done there, at the window's next message, by a one-shot window procedure of native code that outlives
    -- XIHQ (lib/cursorback).
    local okT, same = pcall(M.sys.windowThread);
    if not (okT and same) then
        local okR, done, why = pcall(M.sys.restoreOnWindowThread);
        debug.log("cursor: unload off the window's thread: %s", (okR and done) and "given back there at its next message"
            or ('NOT given back there (%s)'):format(tostring(okR and why or done)));
    end
end

-- Loaded (XIHQ loading): Windows' cursor made whole, a count an earlier load or anything else left below 0 included.
pcall(M.normalize);

return M;
