--[[
* XIHQ - mouselook camera.
*
* Hold the right mouse button (or drag with the left) over the game world: the cursor hides and the camera
* turns by how far the mouse moves, a fixed amount per pixel, the way FFXIV and WoW do it. The right button
* steers: the character goes where the camera looks. The left button only looks around: the character keeps
* its way (run by the game's auto-run meanwhile), and the camera eases back behind it when let go. Both
* buttons together run forward; the wheel zooms. Over XIHQ windows, during events and with a game menu
* open the mouse is left alone.
*
* While looking, the hidden cursor is kept near the middle of the screen, so it never stops at an edge:
* when it strays far it is sent back, and the next frame checks it got there. Three ways of moving it are
* tried in turn, since the usual one (SetCursorPos) is blocked in game.
*
* The camera is found the way Rad Gamepad (moderncam) finds it: a pointer to the camera, whose position
* is at +0x44 (X, Z, Y) and look-at point at +0x50 (X, Z, Y). The game's height axis grows downwards; it is
* flipped on the way in and out, so everything here has Z up.
--]]

require('common');
local ffi       = require('ffi');
local imgui     = require('imgui');
local orbit     = require('modules.camera.orbit');
local gamestate = require('lib.gamestate');
local debug     = require('lib.debug');
local buttons   = require('modules.camera.buttons');
local push      = require('modules.camera.push');
local trail     = require('modules.camera.trail');
local reach     = require('modules.camera.reach');
local place     = require('modules.camera.place');
local hold      = require('lib.facinghold');

pcall(ffi.cdef, [[
typedef struct { long x; long y; } xihq_point;
typedef struct { long left; long top; long right; long bottom; } xihq_rect;
typedef struct { uint32_t cbSize; xihq_rect rcMonitor; xihq_rect rcWork; uint32_t dwFlags; } xihq_monitorinfo;
typedef struct { uint32_t type; long dx; long dy; uint32_t mouseData; uint32_t dwFlags; uint32_t time; uintptr_t dwExtraInfo; } xihq_input;
int __stdcall xihq_cam_GetCursorPos(xihq_point* p) __asm__("GetCursorPos");
int SetCursorPos(int x, int y);
int SetPhysicalCursorPos(int x, int y);
uint32_t __stdcall xihq_cam_SendInput(uint32_t count, xihq_input* inputs, int size) __asm__("SendInput");
int GetSystemMetrics(int index);
void* MonitorFromPoint(xihq_point pt, uint32_t flags);
int __stdcall xihq_cam_GetMonitorInfoA(void* monitor, xihq_monitorinfo* info) __asm__("GetMonitorInfoA");
int ShowCursor(int show);
short GetAsyncKeyState(int vKey);
uint32_t GetTickCount(void);
uint32_t GetLastError(void);
int PostMessageA(void* hwnd, uint32_t msg, uintptr_t wparam, intptr_t lparam);
]]);

-- A fine clock: GetTickCount moves in 15.6 ms steps, so at more than 64 frames a second every other frame
-- saw no time pass and the next twice as much (keyboard turning and easing stuttered).
pcall(ffi.cdef, [[
int QueryPerformanceCounter(int64_t* count);
int QueryPerformanceFrequency(int64_t* freq);
]]);
local qpc = (function ()
    local ok, f = pcall(function ()
        local freq = ffi.new('int64_t[1]');
        if ffi.C.QueryPerformanceFrequency(freq) == 0 or freq[0] <= 0 then return nil; end
        local hz, c = tonumber(freq[0]), ffi.new('int64_t[1]');
        return function () ffi.C.QueryPerformanceCounter(c); return tonumber(c[0]) / hz; end;
    end);
    return ok and f or nil;
end)();

local M = {};
local S;

-- Camera mode may be held off by XIHQ on another server (modules/unsupported); 'enabled' itself is kept as set.
M.allowed = function () return true; end
---Mouselook on: enabled, and allowed here.
local function on() return S ~= nil and S.enabled == true and M.allowed() == true; end
M.on = on;

local WM_MOUSEMOVE, WM_LBUTTONDOWN, WM_LBUTTONUP, WM_RBUTTONDOWN, WM_RBUTTONUP, WM_MOUSEWHEEL =
    0x200, 0x201, 0x202, 0x204, 0x205, 0x20A;
local WM_RBUTTONDBLCLK = 0x206;
local VK_LBUTTON, VK_RBUTTON = 0x01, 0x02;
local DIK_W = 0x11;

local L = {
    looking  = nil,      -- 'rmb' | 'lmb' while the camera is being turned
    pending  = nil,      -- { x, y } where the left button went down, until it drags far enough
    click    = nil,      -- where the cursor was when looking began (it goes back there after)
    centre   = nil,      -- where the hidden cursor is kept
    reach    = 400,      -- how far it may stray before it is sent back
    last     = nil,      -- the cursor last frame
    warpFrom = nil,      -- where the cursor was when it was sent back (checked next frame)
    hidden   = 0,        -- ShowCursor calls to undo
    lastT    = nil,
    lastHeading = nil,
    free     = nil,      -- free look (left button): { runYaw }
    easing   = nil,      -- the yaw the camera is easing back to
    autoRun  = false,    -- auto-run started for free look
    replay   = 0,        -- left-button messages of a held-back click still to let through
    logged   = {},       -- one-off diagnostics per look
    pSlot    = nil,
    pConn    = nil,
};
M.L = L;

-- ---------------------------------------------------------------- the camera in memory

local function resolve()
    local sig = ashita.memory.find('FFXiMain.dll', 0, '83C40485C974118B116A01FF5218C705', 0, 0);
    if sig ~= 0 then L.pSlot = ashita.memory.read_uint32(sig + 0x10); end
    local conn = ashita.memory.find('FFXiMain.dll', 0, '80A0B2000000FBC605????????00', 0x09, 0);
    if conn ~= 0 then L.pConn = ashita.memory.read_uint32(conn); end
    debug.log('camera: slot=0x%X connected-flag=0x%X', L.pSlot or 0, L.pConn or 0);
end

local function cameraAddr()
    if not L.pSlot or L.pSlot == 0 then return nil; end
    if L.pConn and L.pConn ~= 0 and ashita.memory.read_uint8(L.pConn) == 0 then return nil; end
    local cam = ashita.memory.read_uint32(L.pSlot);
    if cam == 0 then return nil; end
    return cam;
end

local function readCamera(addr)
    local rf = ashita.memory.read_float;
    return { x = rf(addr + 0x44), z = -rf(addr + 0x48), y = rf(addr + 0x4C) },
           { x = rf(addr + 0x50), z = -rf(addr + 0x54), y = rf(addr + 0x58) };
end

local function writePosition(addr, p)
    local wf = ashita.memory.write_float;
    wf(addr + 0x44, p.x);
    wf(addr + 0x48, -p.z);
    wf(addr + 0x4C, p.y);
end

-- The game's look-at point trails the character while it runs (0.7 yalm behind at a run, drawn after it by a
-- slow spring; measured with /xihq camtrace). A spring in the world goes wrong in a sharp turn: a 180 left it
-- ahead of the character, and for half a second the view crept on at under half the running speed. A point
-- trailing along the run fixed that, but the camera then turned about a point behind the character, so sweeping
-- it with the right button swung the character sideways across the view. Locked onto the character with no give
-- at all, the view started at full speed the instant the run did, ahead of the model easing into its stride.
-- So the held camera orbits the character itself, and the give is in its distance: running away from the camera
-- it falls back by FOLLOW_LAG seconds of that speed (eased over FOLLOW_EASE), running toward it closes in the
-- same way. It eases in at a start and glides on at a stop, and any turn pivots exactly on the character.
-- Across the ground only: the game's height is kept, so a jump or stairs still ease. A look-at more than
-- FOLLOW_REACH off the character is somewhere the game chose on purpose and is left alone.
-- In a turn the game moves the character in surges, not in step with the frames (a camtrace: an even 0.060-0.064
-- yalm a frame running straight, 0.042 to 0.080 turning), and a camera pinned to it shook the whole view with
-- them, which looked like the camera leaning in turns (the game's own look-at, a spring, smoothed them away).
-- Smoothing the point in the world brings the spring's fault back, only shorter: after a 180 it carries on the
-- old way and the view stalls while the legs run on (a clip with the game's look-at: the ground moved the wrong
-- way for a third of a second after a 180). So what is smoothed is only how far the character has run (S.smooth
-- seconds, critically damped, no lag at a steady run), and the point sits that far back along the way it runs
-- now: the surges go to about a quarter, while a turn, even a 180, keeps the view moving forward at the
-- running speed (on the trace: 0.014 yalm off the character on average, 0.14 at most). The give reads its speed
-- from the same filter, along the way the character runs, so a 180 doesn't make it dip either.
local FOLLOW_REACH = 2;
local LOOK_HEIGHT = 1.2;   -- yalms over the feet orbited while locked on, before the game's own was seen
local FOLLOW_LAG = 0.08;
local FOLLOW_EASE = 0.15;
local PIVOT_SMOOTH = 0.1;   -- seconds, unless S.smooth says otherwise (0: pinned to the character)
local PIVOT_WARP = 3;       -- yalms in a frame that is a warp (zoning, a teleport), not a run
local F = { lag = 0 };
M.follow = F;
-- Locked on (M.lockFrame): how far the point orbited sits toward the target (bx, by) and the yalms the camera is
-- drawn back (back), all eased; on while there is a target to frame.
M.lockView = { bx = 0, by = 0, back = 0, on = false };
local LEAN_LEFT = 0.02;   -- yalms of lean still easing out after the lock: the camera stays on the character till then

---Yalms the character's body is drawn above its position: a jump holding the /jump emote's hop in place
---writes the position that much below the body (set by XIHQ to the jump's sink). The floor kept under
---the camera goes up by it, and so does the point orbited, so the camera follows the body.
M.bodyLift = function () return 0; end
local function bodyLift()
    local ok, v = pcall(M.bodyLift);
    return (ok and type(v) == 'number') and v or 0;
end

-- The game's look-at height eases after the character's own (a spring, kept from frame to frame in the
-- camera we write back), so a lift can't just be added to it: it would pile up, frame on frame. While there
-- is one, the height of the point orbited is XIHQ's own: the body, plus how high the game's look-at sits
-- over the feet standing still (REST_STILL seconds without the height changing), eased over LIFT_EASE. Once
-- the lift is over the game's spring carries on from where that left it.
local LIFT_EASE = 0.08;
local REST_STILL = 0.3;

local function feetZ()
    local ok, z = pcall(function ()
        local idx = AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0);
        if not idx or idx == 0 then return nil; end
        return -AshitaCore:GetMemoryManager():GetEntity():GetLocalPositionZ(idx);
    end);
    return ok and type(z) == 'number' and z or nil;
end

-- The camera height setting (S.height, /xihq camfeel height): yalms the point orbited is raised (or lowered)
-- over the game's look-at. It goes the way of a lift: the game's look-at is a spring kept in the camera written
-- back, so the height is XIHQ's own while there is one (an offset added to the game's would pile up). A wall
-- holding the camera in close takes a raise down with it (RAISE_ROOM), so a low ceiling doesn't have the view
-- look out from inside it; lowered, it stays HEIGHT_FLOOR over the feet.
local HEIGHT_MIN, HEIGHT_MAX = -1, 1.5;
M.HEIGHT_MIN, M.HEIGHT_MAX = HEIGHT_MIN, HEIGHT_MAX;
local RAISE_ROOM = 2;
local HEIGHT_FLOOR = 0.4;
local REST_DRIFT = 0.01;   -- yalms the game's look-at may move while learning its rest height
local O;   -- the camera XIHQ holds (below)

---Yalms the point orbited goes up (down when below 0): the setting, in range, less near a wall.
local function heightOff()
    local h = tonumber(S and S.height) or 0;
    if h ~= h or h == 0 then return 0; end
    h = math.max(HEIGHT_MIN, math.min(HEIGHT_MAX, h));
    if h > 0 and O and O.near then h = h * math.max(0, math.min(1, O.near / RAISE_ROOM)); end
    return h;
end
M.heightOff = heightOff;

---The height of the point orbited, given the game's look-at height.
local function liftedZ(gameZ)
    local fz, t = feetZ(), M.sys.now();
    if not fz then F.hz = nil; return gameZ; end
    local lift, off = bodyLift(), heightOff();
    -- (camgame: the game's look-at is the one XIHQ put in, never the game's own spring: the height is XIHQ's)
    if lift == 0 and off == 0 and not (O and O.placing) then
        F.hz = nil;
        -- standing still with the game's look-at settled (not still easing back from a height of XIHQ's)
        if F.fz == nil or math.abs(fz - F.fz) > 1e-3 or math.abs(gameZ - F.gz) > REST_DRIFT then
            F.fz, F.gz, F.still = fz, gameZ, t;
        elseif t - F.still >= REST_STILL then F.rest = gameZ - fz; end
        return gameZ;
    end
    F.fz = nil;
    -- the game's look-at over the feet: as learned standing still, else as it was when this began (later
    -- readings hold XIHQ's own height, written back)
    if not F.hz then F.hz, F.ht, F.over = gameZ, t, gameZ - fz; end
    local target = fz + lift + (F.rest or F.over) + off;
    if off < 0 then target = math.max(target, fz + lift + HEIGHT_FLOOR); end
    local dt = math.max(0, math.min(t - F.ht, 0.25));
    F.ht = t;
    F.hz = F.hz + (target - F.hz) * (1 - math.exp(-dt / LIFT_EASE));
    return F.hz;
end

local function playerXY()
    local ok, x, y = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        local idx = mm:GetParty():GetMemberTargetIndex(0);
        if not idx or idx == 0 then return nil; end
        local ent = mm:GetEntity();
        return ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx);
    end);
    if ok and type(x) == 'number' and type(y) == 'number' then return x, y; end
    return nil;
end

local function smoothing()
    local v = S and tonumber(S.smooth);
    if v == nil then return PIVOT_SMOOTH; end
    return math.max(0, math.min(0.5, v));
end

---Brings the point orbited (F.px, F.py) up to now: the character, less how far it has run beyond the smoothed
---distance, back along the way it runs (F.ux, F.uy); F.vx, F.vy is the smoothed speed that way. Returns where the
---character is, nil when there is none.
local function track()
    local x, y = playerXY();
    if not x then F.lx = nil; return nil; end
    local t = M.sys.now();
    local step = F.lx and math.sqrt((x - F.lx) ^ 2 + (y - F.ly) ^ 2) or math.huge;
    if step > PIVOT_WARP then
        F.lx, F.ly, F.t, F.ran, F.smooth, F.speed, F.ux, F.uy = x, y, t, 0, 0, 0, F.ux or 1, F.uy or 0;
    else
        if step > 1e-4 then F.ux, F.uy = (x - F.lx) / step, (y - F.ly) / step; end
        F.ran, F.lx, F.ly = F.ran + step, x, y;
        local dt = math.min(t - F.t, 0.25);
        F.t = t;
        if dt > 0 then
            -- predict by the speed, then correct toward how far it has really run (critically damped: Brown's
            -- double smoothing), so a steady run is tracked with no lag at all
            local th = math.exp(-dt / math.max(smoothing(), 0.02));   -- the speed is smoothed even when the point is not
            local a, b = 1 - th * th, (1 - th) * (1 - th);
            F.smooth = F.smooth + F.speed * dt;
            local r = F.ran - F.smooth;
            F.smooth, F.speed = F.smooth + a * r, F.speed + b * r / dt;
        end
        if F.ran > 1e6 then F.ran, F.smooth = F.ran - 1e6, F.smooth - 1e6; end
    end
    local back = smoothing() > 0 and math.max(-0.3, math.min(0.3, F.ran - F.smooth)) or 0;
    F.px, F.py = x - F.ux * back, y - F.uy * back;
    F.vx, F.vy = F.ux * F.speed, F.uy * F.speed;
    return x, y;
end

---Once a frame: eases F.lag (yalms added to the camera's distance) toward FOLLOW_LAG seconds of how fast the
---character is running away from the camera, whose yaw is given (nil: not held, no lag).
local function follow(dt, yaw)
    if not track() then F.lag = 0; return; end
    if dt and dt > 0 then
        local want = 0;
        if yaw then
            local h = M.headingFor(yaw);                       -- away from the camera: (cos h, -sin h)
            local away = F.vx * math.cos(h) - F.vy * math.sin(h);
            want = math.max(-12, math.min(12, away)) * FOLLOW_LAG;
        end
        F.lag = F.lag + (want - F.lag) * (1 - math.exp(-dt / FOLLOW_EASE));
    end
end

---The camera, and the point it orbits: the character, when the game's look-at is near it. The third value is
---true when that point is not the game's own; the fourth, when it is the game's at a height of XIHQ's (the
---camera height setting), so it is written all the same.
local function readView(addr)
    local cam, focal = readCamera(addr);
    -- locked on, the game looks at the target: XIHQ's camera stays on the character all the same, either pivot (it
    -- orbited the target, and the character could walk out of the view), at the height the game's look-at sits
    -- over its feet standing still, a little way toward the target (M.lockFrame)
    local lv = M.lockView;
    if ((M.lockedOnKept and M.lockedOnKept()) or math.abs(lv.bx) + math.abs(lv.by) > LEAN_LEFT) and track() then
        local fz, off = feetZ(), heightOff();
        local z = fz and (fz + bodyLift() + (F.rest or LOOK_HEIGHT) + off) or focal.z;
        if fz and off < 0 then z = math.max(z, fz + bodyLift() + HEIGHT_FLOOR); end
        return cam, { x = F.px + lv.bx, y = F.py + lv.by, z = z }, true;
    end
    if S and S.pivot == 'game' then   -- /xihq camfeel pivot game: the game's own
        if heightOff() ~= 0 then return cam, { x = focal.x, y = focal.y, z = liftedZ(focal.z) }, false, true; end
        return cam, focal, false;
    end
    local x, y = track();
    if x then
        local dx, dy = x - focal.x, y - focal.y;
        if dx * dx + dy * dy < FOLLOW_REACH * FOLLOW_REACH then
            return cam, { x = F.px, y = F.py, z = liftedZ(focal.z) }, true;
        end
    end
    return cam, focal, false;
end
M.readView = readView;

local function writeFocal(addr, f)
    local wf = ashita.memory.write_float;
    wf(addr + 0x50, f.x);
    wf(addr + 0x54, -f.z);
    wf(addr + 0x58, f.y);
end

M.available = function () return cameraAddr() ~= nil; end

---The way the camera looks across the ground (radians in X/Y: 0 east, pi/2 north), whoever has it; nil
---when it can't be read.
function M.viewAngle()

    local addr = cameraAddr();
    if not addr then return nil; end
    local cam, focal = readCamera(addr);
    local dx, dy = focal.x - cam.x, focal.y - cam.y;
    if dx * dx + dy * dy < 1e-6 then return nil; end
    return math.atan2(dy, dx);
end

-- ---------------------------------------------------------------- Windows calls

-- In a table tests replace (so a test run never moves the real cursor).
M.sys = {
    cursorPos = function ()
        local p = ffi.new('xihq_point');
        ffi.C.xihq_cam_GetCursorPos(p);
        return tonumber(p.x), tonumber(p.y);
    end,
    -- The ways of moving the cursor, tried in this order until one works. SendInput first: in game it is the one
    -- that works (a day's log: SendInput worked 45 times in 50, SetCursorPos 7 in 62).
    move = {
        { name = 'SendInput', later = true, fn = function (x, y)   -- (queued: the cursor gets there later)
            -- An absolute move over the whole virtual desktop, in 0..65535.
            local vx, vy = ffi.C.GetSystemMetrics(76), ffi.C.GetSystemMetrics(77);
            local vw, vh = ffi.C.GetSystemMetrics(78), ffi.C.GetSystemMetrics(79);
            local i = ffi.new('xihq_input');
            i.type = 0;
            i.dx = math.floor((x - vx) * 65535 / math.max(vw - 1, 1) + 0.5);
            i.dy = math.floor((y - vy) * 65535 / math.max(vh - 1, 1) + 0.5);
            i.dwFlags = 0x0001 + 0x8000 + 0x4000;   -- MOVE | ABSOLUTE | VIRTUALDESK
            if ffi.C.xihq_cam_SendInput(1, i, ffi.sizeof('xihq_input')) ~= 1 then return ffi.C.GetLastError(); end
        end },
        { name = 'SetCursorPos', fn = function (x, y)
            if ffi.C.SetCursorPos(x, y) == 0 then return ffi.C.GetLastError(); end
        end },
        { name = 'SetPhysicalCursorPos', fn = function (x, y)
            if ffi.C.SetPhysicalCursorPos(x, y) == 0 then return ffi.C.GetLastError(); end
        end },
    },
    -- The middle of the monitor a point is on, and how far from it the cursor may stray.
    centre = function (x, y)
        local pt = ffi.new('xihq_point'); pt.x, pt.y = x, y;
        local mon = ffi.C.MonitorFromPoint(pt, 2);   -- MONITOR_DEFAULTTONEAREST
        local mi = ffi.new('xihq_monitorinfo'); mi.cbSize = ffi.sizeof('xihq_monitorinfo');
        if mon == nil or ffi.C.xihq_cam_GetMonitorInfoA(mon, mi) == 0 then return x, y, 200; end
        local r = mi.rcMonitor;
        local w, h = tonumber(r.right - r.left), tonumber(r.bottom - r.top);
        return tonumber(r.left) + math.floor(w / 2), tonumber(r.top) + math.floor(h / 2), math.floor(math.min(w, h) / 4);
    end,
    showCursor = function (show) return ffi.C.ShowCursor(show and 1 or 0); end,
    -- A left click sent to the game window at client point x, y (a press XIHQ held back, given back).
    postClick = function (x, y)
        local hwnd = ffi.cast('void*', AshitaCore:GetProperties():GetFinalFantasyHwnd());
        local lp = bit.bor(bit.lshift(bit.band(y, 0xFFFF), 16), bit.band(x, 0xFFFF));
        ffi.C.PostMessageA(hwnd, 0x201, 1, lp);
        ffi.C.PostMessageA(hwnd, 0x202, 0, lp);
    end,
    held = function (vk) return bit.band(ffi.C.GetAsyncKeyState(vk), 0x8000) ~= 0; end,
    now = qpc or function () return ffi.C.GetTickCount() / 1000; end,
};
local function cursorPos() return M.sys.cursorPos(); end
local function held(vk) return M.sys.held(vk); end

local function hideCursor()
    local n = 0;
    while M.sys.showCursor(false) >= 0 and n < 20 do n = n + 1; end
    L.hidden = n + 1;
end

---Shows the cursor: Windows keeps a hide count, so this shows until the count says it is visible. That
---also mends a cursor left hidden by an earlier load that stopped mid-look (a crash or a reload).
---upTo: the count to bring it up to (0, shown; -1: one step left, the cursor module's).
local function showCursor(upTo)
    upTo = upTo or 0;
    local n, count = 0, M.sys.showCursor(true);
    while count < upTo and n < 20 do count = M.sys.showCursor(true); n = n + 1; end
    if count > upTo then count = M.sys.showCursor(false); end   -- it was there already: leave the count as it was
    L.hidden = 0;
    return count;
end

-- ---------------------------------------------------------------- moving the hidden cursor

-- Which way of moving the cursor is in use (kept between looks); past the end: none works.
local W = { method = 1, fails = 0, proven = false };
M.W = W;

local function dist2(x, y, p) local dx, dy = x - p[1], y - p[2]; return dx * dx + dy * dy; end

-- None working is never for good: in game every way missed in the first half second of a look (a fast mouse, 30
-- fps), and every look after had none (the cursor ran to the ends of the screens until a reload). They are all
-- tried again at the next look, and RETRY after giving up in this one.
local RETRY = 1;

---(where: sent to x, y; read at rx, ry)
local function nextMethod(x, y, rx, ry)
    debug.log('cursor: %s did not move it (sent to %d,%d, read %d,%d, %d ms into the look)', M.sys.move[W.method].name,
        x, y, rx, ry, L.began and math.floor((M.sys.now() - L.began) * 1000 + 0.5) or -1);
    W.method, W.fails = W.method + 1, 0;
    if not M.sys.move[W.method] then
        W.gaveUp = M.sys.now();
        debug.log('cursor: no way of moving it works; it may stop at the screen edge (tried again in %ds, and next look)', RETRY);
    end
end

---All the ways again, after none worked (now: at the start of a look; else once RETRY has passed).
local function tryAgain(now)
    if M.sys.move[W.method] or not W.gaveUp then return; end
    if not now and M.sys.now() - W.gaveUp < RETRY then return; end
    W.method, W.fails, W.proven, W.gaveUp = 1, 0, false, nil;
    debug.log('cursor: trying every way of moving it again');
end
M.tryAgain = tryAgain;

---Sends the cursor to x, y. 'moved': seen there at once; 'sent': by a way that gets there later (checked next
---frame, in motion); nil: it didn't move (blocked), or no way works.
local LOST = 3;   -- a proven way failing this many times in a row has stopped working

---Whether the game's window is in front now (camera/buttons' check). The cursor is everyone's: XIHQ moves it only
---then, never while another program has it (a look ended by Alt-Tab put it back over the game, in the user's
---other window). Unknown counts as in front, as in camera/buttons.
local function gameInFront()
    local ok, f = pcall(buttons.sys.front);
    return not ok or f ~= false;
end
M.gameInFront = gameInFront;

local function warp(x, y)
    local m = M.sys.move[W.method];
    if not m then return nil; end
    if not gameInFront() then return nil; end   -- (not a failure of the way: nothing sent)
    local err = m.fn(x, y);
    if err and debug.on then debug.log('cursor: %s failed (error %d)', m.name, err); end
    if m.later then return 'sent'; end
    -- Checked at once: a pointer that puts the cursor back later (below) mustn't make a way that works look blocked
    -- (in game it did: SetCursorPos was given up after the cursor was put back twice).
    local nx, ny = cursorPos();
    if dist2(nx, ny, { x, y }) <= 4 then
        if not W.proven then W.proven = true; debug.log('cursor: %s works', m.name); end
        W.fails = 0;
        return 'moved';
    end
    W.fails = W.fails + 1;
    if not W.proven and W.fails >= 2 then
        nextMethod(x, y, nx, ny);
    elseif W.proven and W.fails >= LOST then
        -- a way that worked stopped (in game: SetCursorPos, proven, then the cursor ran to the screen's edge in a
        -- long right-button look, and came back there): the others tried in turn
        debug.log('cursor: %s stopped moving it (%d times): trying the next way', m.name, W.fails);
        W.method, W.fails, W.proven = W.method % #M.sys.move + 1, 0, false;
    end
    return nil;
end

---Puts the cursor at x, y (the end of a look: where the press began), by any way that does it.
local function putBack(x, y)
    if not gameInFront() then
        debug.log('cursor: not put back at %d,%d: another program is in front', x, y);
        return false;
    end
    if warp(x, y) then return true; end
    for i, m in ipairs(M.sys.move) do
        if i ~= W.method then
            m.fn(x, y);
            local nx, ny = cursorPos();
            if m.later or dist2(nx, ny, { x, y }) <= 4 then
                debug.log('cursor: put back at %d,%d by %s', x, y, m.name);
                return true;
            end
        end
    end
    debug.log('cursor: could not put it back at %d,%d', x, y);
    return false;
end

-- A pointer that says where it is, not how far it moved (a pen or touch screen, a remote desktop or game stream
-- such as Moonlight, automation) puts the cursor back where it points at its next move: sent to the centre, the
-- cursor came back to where it was, and that read as a move of the whole way (in game: +717 px a few times a
-- second, and the camera spun round). Seen back within SNAP_NEAR of where it was, SNAP_TIME after a move to the
-- centre, it is such a pointer: the move is measured from there, and after SNAPS of them the cursor is left where
-- it is for the rest of the look (L.absolute: it may stop at the screen's edge). A fast swipe of a mouse can land
-- near where it was too (reach 270, two frames of 170 px: in game the look stopped at the screen's edge): it is a
-- put back only when measured from there the move goes on as the last frame's did, better than measured from the
-- centre.
local SNAP_NEAR, SNAP_TIME, SNAPS = 150, 0.5, 2;
local JUMP, JUMP_SLOW = 1.5, 4;   -- a 60th of a second's move past this many times the reach is no move (see motion)

---Keeps the cursor near the centre: sends it there from x, y.
local function recentre(x, y)
    tryAgain();
    local r = warp(L.centre[1], L.centre[2]);
    if r == 'moved' then
        L.snap = { x, y, till = M.sys.now() + SNAP_TIME };
        L.last = { L.centre[1], L.centre[2] };
    elseif r == 'sent' then
        L.warpFrom = { x, y };
    elseif not (L.logged and L.logged.recentre) then
        L.logged = L.logged or {};
        L.logged.recentre = true;
        debug.log('cursor: not brought back to the centre from %d,%d (%s)', x, y,
            M.sys.move[W.method] and M.sys.move[W.method].name or 'no way works');
    end
end

---How far the mouse moved since last frame; keeps the cursor near the centre.
local function motion()
    local x, y = cursorPos();
    local dx, dy;
    if L.warpFrom then
        -- The cursor was sent to the centre last frame: it is either near there now, or still near
        -- where it was (the move was blocked). Measure from whichever it is.
        if dist2(x, y, L.centre) <= dist2(x, y, L.warpFrom) then
            dx, dy = x - L.centre[1], y - L.centre[2];
            -- (got there: a pointer may still put it back, as after SetCursorPos; in game SendInput was the way in use)
            L.snap = { L.warpFrom[1], L.warpFrom[2], till = M.sys.now() + SNAP_TIME };
            if not W.proven then
                W.proven = true;
                debug.log('cursor: %s works', M.sys.move[W.method].name);
            end
            W.fails = 0;
        else
            dx, dy = x - L.warpFrom[1], y - L.warpFrom[2];
            W.fails = W.fails + 1;
            if not W.proven and W.fails >= 2 then
                nextMethod(L.centre[1], L.centre[2], x, y);
            elseif W.proven and W.fails >= LOST then
                debug.log('cursor: %s stopped moving it (%d times): trying the next way', M.sys.move[W.method].name, W.fails);
                W.method, W.fails, W.proven = W.method % #M.sys.move + 1, 0, false;
            end
        end
        L.warpFrom = nil;
    else
        dx, dy = x - L.last[1], y - L.last[2];
        local s = L.snap;
        local p = L.prev or { 0, 0 };
        if s and M.sys.now() < s.till and dist2(x, y, s) <= SNAP_NEAR * SNAP_NEAR
            and dx * dx + dy * dy > (L.reach / 2) ^ 2
            and dist2(x - s[1], y - s[2], p) < dist2(dx, dy, p) then
            -- put back where it was: a pointer that says where it is (above)
            dx, dy = x - s[1], y - s[2];
            L.snaps = (L.snaps or 0) + 1;
            if L.snaps >= SNAPS and not L.absolute then
                L.absolute = true;
                debug.log('cursor: put back where it was after a move to the centre (%d,%d), %d times: a pointer that says where it is; left where it is for this look', x, y, L.snaps);
            end
        end
    end
    -- A move no hand makes in a frame: the cursor put somewhere (a pointer, another program), not moved. Left out.
    -- A slow frame holds more of a swipe (at 30 fps a swipe was 600-900 px a frame, and left out): the limit is a
    -- 60th of a second's, up to JUMP_SLOW times it.
    local now = M.sys.now();
    local long = math.min(math.max((now - (L.at or now)) * 60, 1), JUMP_SLOW);
    L.at = now;
    if dx * dx + dy * dy > (L.reach * JUMP * long) ^ 2 then
        debug.log('cursor: a jump of %+d,%+d in a frame, left out', dx, dy);
        dx, dy = 0, 0;
    end
    if L.snap and (L.absolute or M.sys.now() >= L.snap.till) then L.snap = nil; end
    L.last, L.prev = { x, y }, { dx, dy };
    if not L.absolute and dist2(x, y, L.centre) > L.reach * L.reach then recentre(x, y); end
    return dx, dy;
end

-- ---------------------------------------------------------------- look on / off

-- Menus that leave the mouse to the camera (the chat line, the player and target menus).
local FREE_MENUS = gamestate.FREE_MENUS;

local function canLook()
    if not on() then return false, 'camera off'; end
    if not gamestate.loggedIn() then return false, 'not in the world'; end
    if gamestate.event() then return false, 'event running'; end
    local menu = gamestate.menu();
    if not FREE_MENUS[menu] then return false, 'menu open: ' .. menu; end
    local io = imgui.GetIO();
    if io and io.WantCaptureMouse then return false, 'over a window'; end
    if not cameraAddr() then return false, 'camera not found'; end
    return true;
end

-- ---------------------------------------------------------------- the camera XIHQ holds
-- Once you turn it, XIHQ holds the camera: its angle, height and distance are written every frame (and
-- around each drawn frame, as Rad Gamepad does), since the game otherwise drifts it back towards its own
-- height. The look-at point stays the game's, so the camera follows the character. Events, first person,
-- lock-on and the shift camera lock give it back to the game.

O = { active = false, yaw = 0, pitch = 0, dist = 0, wroteYaw = nil };
M.O = O;

local function autoFollow() return AshitaCore:GetMemoryManager():GetAutoFollow(); end

---True while the game's lock-on holds a target (as engaging does) and XIHQ keeps its camera through it
---(S.battle_keep, on by default): the game's battle camera would take the mouselook, zoom and steering away.
---The game keeps the character facing the target meanwhile.
function M.lockedOnKept()
    return S ~= nil and S.battle_keep ~= false and autoFollow():GetIsCameraLockedOn() ~= 0;
end

---True while the game's lock-on holds a target (XIHQ's camera or not).
function M.lockedOn()
    local ok, v = pcall(function () return autoFollow():GetIsCameraLockedOn() ~= 0; end);
    return ok and v == true;
end

-- Locked on, XIHQ's camera keeps the character in the frame (a far target left it off the screen, the camera
-- orbiting the target): it comes round behind the character looking toward the target (unless the mouse is
-- turning it: let go, it comes back), and the point it orbits leans toward the target, LOCK_LEAN of the way, at
-- most LOCK_LEAN_MAX and half the camera's distance, so the character stays well in front of the camera. A target
-- farther than LOCK_FAR draws the camera back, LOCK_BACK a yalm, up to LOCK_BACK_MAX. All eased over LOCK_EASE,
-- so a new target swings the view round to it.
local LOCK_EASE = 0.3;
local LOCK_LEAN, LOCK_LEAN_MAX = 0.3, 4;
local LOCK_FAR, LOCK_BACK, LOCK_BACK_MAX = 8, 0.3, 6;
M.LOCK_LEAN, M.LOCK_LEAN_MAX, M.LOCK_FAR, M.LOCK_BACK = LOCK_LEAN, LOCK_LEAN_MAX, LOCK_FAR, LOCK_BACK;
-- The pad's right stick while locked on (the user: "very jerky"): the lock's pull undid about 80% of each push every
-- frame, the stick and the lock fighting, and on release it swung back at 3 rad/s. As XIV's: while the stick turns
-- the camera the lock leaves it alone; let go, the view stays PAD_LOCK_HOLD seconds, then eases back to the target
-- over PAD_LOCK_EASE, at most PAD_LOCK_SPEED radians a second.
M.PAD_LOCK_HOLD, M.PAD_LOCK_EASE, M.PAD_LOCK_SPEED = 0.6, 0.5, 1.2;

---The pad's right stick turning XIHQ's camera now (as M.padTurn takes it): past its dead zone, and XIHQ's.
function M.padStickOut()
    local p = package.loaded['modules.pad.init'];
    if not p or type(p.state) ~= 'function' then return false; end
    local _, ax = p.state();
    if type(ax) ~= 'table' then return false; end
    local x, y = M.stickCurve(ax.rx, M.padHold == true and 0 or ax.ry);
    if x == 0 and y == 0 then return false; end
    local ok, takes = pcall(M.padTakes);
    return ok and takes == true;
end

---Where the target the game is locked on stands: X, Y across the ground (nil when it can't be read).
M.lockTarget = function ()
    local mm = AshitaCore:GetMemoryManager();
    local idx = mm:GetTarget():GetTargetIndex(0);
    if not idx or idx == 0 then return nil; end
    local ent = mm:GetEntity();
    return ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx);
end

---Once a frame: the lock-on framing (M.lockView), and the camera brought round behind the character.
function M.lockFrame(dt)
    local v = M.lockView;
    local a = (dt and dt > 0) and (1 - math.exp(-dt / LOCK_EASE)) or 0;
    local tx, ty;
    if O.active and M.lockedOnKept() and track() then
        local ok, x, y = pcall(M.lockTarget);
        if ok and type(x) == 'number' and type(y) == 'number' then tx, ty = x, y; end
    end
    v.on = tx ~= nil;
    if not tx then L.padLockAt = nil; end
    local bx, by, back = 0, 0, 0;
    if tx then
        local dx, dy = tx - F.px, ty - F.py;
        local d = math.sqrt(dx * dx + dy * dy);
        if d > 0.3 then
            local lean = math.min(d * LOCK_LEAN, LOCK_LEAN_MAX, O.dist * 0.5);
            bx, by = dx / d * lean, dy / d * lean;
            back = math.max(0, math.min(LOCK_BACK_MAX, (d - LOCK_FAR) * LOCK_BACK));
            local now = M.sys.now();
            if M.padStickOut() then L.padLockAt = now; end   -- (the stick turning it: left alone, M.PAD_LOCK_*)
            local padWait = L.padLockAt and now - L.padLockAt < M.PAD_LOCK_HOLD;
            if not L.looking and not L.lockHeld and not padWait then
                local diff = orbit.angleDiff(math.atan2(-dy, -dx), O.yaw);   -- behind, toward it
                local step = diff * a;
                if L.padLockAt then   -- back from the stick: gently, and not too fast
                    local cap = M.PAD_LOCK_SPEED * (dt or 0);
                    step = diff * ((dt and dt > 0) and (1 - math.exp(-dt / M.PAD_LOCK_EASE)) or 0);
                    step = math.max(-cap, math.min(cap, step));
                    if math.abs(diff) < 0.01 then L.padLockAt = nil; end
                end
                local y = O.yaw + step;
                O.yaw = math.atan2(math.sin(y), math.cos(y));
            end
        end
    end
    v.bx, v.by = v.bx + (bx - v.bx) * a, v.by + (by - v.by) * a;
    v.back = v.back + (back - v.back) * a;
    if not tx and math.abs(v.bx) + math.abs(v.by) <= LEAN_LEFT then v.bx, v.by = 0, 0; end
end

-- Events: talking to an NPC runs one, and the game's event camera swung the view (and left it at its angle).
-- In a plain dialogue XIHQ keeps its camera (S.event_keep, on by default); a cutscene is the game's. A cutscene
-- is told by the interface being hidden, or the game's camera looking well away from the character (its
-- look-at over CUTSCENE_AWAY yalms off); once seen, the rest of that event is the game's.
local CUTSCENE_AWAY = 8;

---Why the event running looks like a cutscene (nil: a plain dialogue, as far as can be told).
local function cutsceneWhy()
    if gamestate.interfaceHidden() then return 'interface hidden'; end
    local ok, d = pcall(function ()
        local addr = cameraAddr();
        local idx = AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0);
        if not addr or not idx or idx == 0 then return nil; end
        local _, raw = readCamera(addr);
        local ent = AshitaCore:GetMemoryManager():GetEntity();
        local dx, dy = raw.x - ent:GetLocalPositionX(idx), raw.y - ent:GetLocalPositionY(idx);
        return math.sqrt(dx * dx + dy * dy);
    end);
    if ok and d and d > CUTSCENE_AWAY then return ('the game looks %.1f yalms from the character'):format(d); end
    return nil;
end

---Whether a cutscene runs: an event that looked like one (above) at any point so far. For anyone (names over
---heads), whether or not XIHQ keeps its camera in dialogues.
local cutSeen = false;
function M.cutscene()
    if not gamestate.event() then cutSeen = false; return false; end
    if cutSeen or L.cutscene then return true; end
    if cutsceneWhy() then cutSeen = true; end
    return cutSeen;
end

local function eventKept()
    if not S or S.event_keep == false or L.cutscene then return false; end
    local why = cutsceneWhy();
    if why then
        L.cutscene = true;
        debug.log('event: a cutscene (%s): the game has the camera', why);
        return false;
    end
    if not L.eventSeen then
        L.eventSeen = true;
        debug.log('event: a dialogue: XIHQ keeps the camera');
    end
    return true;
end
M.eventKept = eventKept;

local function gameNeedsCamera()
    if not gamestate.loggedIn() then return 'not in the world'; end
    if gamestate.event() then
        if not eventKept() then return 'event'; end
    else
        L.cutscene, L.eventSeen = nil, nil;
    end
    local af = autoFollow();
    if af:GetIsFirstPersonCamera() ~= 0 then return 'first person'; end
    if af:GetIsCameraLockedOn() ~= 0 then
        if not M.lockedOnKept() then return 'locked on'; end
        return nil;   -- its camera lock goes with it: kept too
    end
    -- The game's camera lock (set by Shift alone, or its Shift strafe) is not a reason to give the camera
    -- back: giving it back moved the camera to wherever the game had it. XIHQ keeps it, and M.update keeps
    -- any swing the game makes meanwhile from being taken as a turn.
    return nil;
end

local function clampPitch(p) return math.max(math.rad(S.pitch_min), math.min(math.rad(S.pitch_max), p)); end

local function takeOver(addr)
    F.lx = nil;   -- start on the character
    F.hz = nil;   -- and at the game's height: a camera height setting eases in from there
    local cam, focal = readView(addr);
    O.yaw, O.pitch, O.dist = orbit.angles(cam, focal);
    O.pitch = clampPitch(O.pitch);
    if S.hold_zoom and (tonumber(S.selected_zoom) or 0) > 0 then O.dist = tonumber(S.selected_zoom); end
    O.dist = math.max(S.zoom_min, math.min(S.zoom_max, O.dist));   -- never a zoom past the limits (the game's camera far off)
    O.active, O.wroteYaw = true, nil;
    O.near, O.pulledAt, O.growSpeed, O.wrote, O.wroteDist = nil, nil, 0, nil, nil;   -- walls seen before no longer apply
    O.pullView, O.wallAt, O.lockNudge, O.lastWd, O.wroteHeld, O.lag = nil, nil, nil, nil, nil, nil;
    O.offShare, O.lastOut, O.lastPull, O.lastWd2 = nil, nil, nil, nil;
    O.ease, O.lastPose, O.easeRun, O.easeStep, O.stepRun, O.lastWd, O.lastGd, O.stillSince = nil, nil, nil, nil, nil, nil, nil, nil;
    O.liftCap, O.lifting, O.endGame, O.endWrote, O.liftLast, O.liftStuck = nil, nil, nil, nil, nil, nil;
    O.liftPrev, O.liftHold, O.liftGround = nil, nil, nil;
    debug.log('camera held: yaw %.3f pitch %.3f dist %.2f', O.yaw, O.pitch, O.dist);
end

-- Seconds in the world after a zone before XIHQ takes the camera back: the game puts its camera behind the
-- character once the zone is in. Taken at once, it was read from the old zone (31 yalms off); not taken back at
-- all, the game's camera stayed at the zone line while the character ran on.
local ZONE_SETTLE = 1.0;
M.ZONE_SETTLE = ZONE_SETTLE;

local function release(why)
    if not O.active then return; end
    O.active = false;
    hold.set(nil);
    place.set(nil); O.placing, O.placeRuns = nil, nil;
    -- the game wants it for a while (an event, first person...): take it back after, at this zoom; after an
    -- event (talking to an NPC) at this angle too, not the one the game's event camera left it at
    L.resume = (why == 'event' or why == 'first person' or why == 'locked on' or why == 'camera locked')
        and { dist = O.dist } or nil;
    if why == 'event' then L.resume.yaw, L.resume.pitch = O.yaw, O.pitch; end
    -- out of the world (a door to another zone: the session drops before the zone packet comes): as a zone
    if why == 'not in the world' or why == 'zone' then
        L.resume = { dist = O.dist, pitch = O.pitch, zone = true };
    end
    debug.log('camera back to the game (%s)', why);
end
M.release = release;

-- ---------------------------------------------------------------- a gamepad's right stick
-- The game turns its camera by a pad's right stick, but the camera XIHQ holds is written every frame: the stick's
-- turn was undone, and the stick did nothing until a reload (a tester: "very good at somehow breaking the right
-- stick camera control"; held after a mouse look, a wheel zoom, a camera height setting). The stick gives the camera
-- back to the game, and it stays the game's (not taken back for a height setting or after an event) until the mouse
-- or the turn keys take it (L.pad).
local PAD_DEAD = 12000;        -- of 32767: an XInput right stick pushed this far is in use
local PAD_TRAVEL = 8192;       -- a DirectInput axis moved this far (of 65535) within PAD_TIME is in use
local PAD_TIME = 0.25;
local DI_AXES = { [8] = 'Z', [12] = 'Rx', [16] = 'Ry', [20] = 'Rz' };   -- the right stick's (and an Xbox pad's triggers: Z)
M.PAD_DEAD, M.PAD_TRAVEL = PAD_DEAD, PAD_TRAVEL;

pcall(ffi.cdef, [[
typedef struct { uint16_t wButtons; uint8_t bLeftTrigger; uint8_t bRightTrigger;
    int16_t sThumbLX; int16_t sThumbLY; int16_t sThumbRX; int16_t sThumbRY; } xihq_xinput_gamepad;
typedef struct { uint32_t dwPacketNumber; xihq_xinput_gamepad Gamepad; } xihq_xinput_state;
]]);

-- In controller mode (modules/pad) the right stick turns XIHQ's own camera instead, as the mouse does: the game's
-- lazy follow camera drifted behind and lagged ("it should feel just as snappy and connected as the KB/Mouse
-- camera", the user, 2026-12-08). The pad keeps the stick from the game meanwhile (pad.hidden: centred).
M.PAD_STICK_DEAD = 0.2;     -- of the stick's reach (radial): less is no turn (a worn stick rests off centre)
M.PAD_CURVE = 1.7;          -- the response past the dead zone: fine near the middle, full speed at the edge
M.PAD_SPEED_X = 180;        -- degrees a second, the stick all the way left / right (settings.pad.cam_speed_x)
M.PAD_SPEED_Y = 110;        -- up / down (settings.pad.cam_speed_y)
-- The way the game's own camera turns by a push (in padTurn's signs: + turns as the mouse moving left / down does).
-- Before 33f84ea the stick went to the game, its copy turned over when the pad's invert and the game's reversed
-- setting differ, and the game reverses by its setting too: so with the pad's invert on the camera turned against
-- the game's own way, whatever the game's setting; off, the game's own way. XIHQ's camera turns the same now (with
-- 33f84ea it turned the other way on both, the user: "got rid of the inversion"). On (the default) is as the mouse
-- turns it, docs/controller's "up looks down and left turns right".
M.GAME_STICK_X, M.GAME_STICK_Y = -1, 1;

local function pad() return package.loaded['modules.pad.init']; end

-- Set by the pad each frame LB is held (LB + up / down zooms, camera.zoom): the stick's up / down isn't the turn's
-- then; its left / right still is.
M.padHold = false;

---True when XIHQ's camera takes the right stick now: its camera on, controller mode in the field (not the
---pad's cursor, its windows or a game menu), and nothing the game needs its own camera for.
function M.padTakes()
    if not on() then return false; end
    local p = pad();
    if not p or p.on ~= true or p.context ~= 'field' then return false; end
    if p.vcursor and p.vcursor.on then return false; end
    if L.looking then return false; end   -- the mouse has it
    local okN, why = pcall(gameNeedsCamera);
    if not okN or why then return false; end
    return cameraAddr() ~= nil;
end

---The stick (x, y: -1..1) past its dead zone and through the response curve, the same direction.
function M.stickCurve(x, y)
    x, y = tonumber(x) or 0, tonumber(y) or 0;
    local m = math.sqrt(x * x + y * y);
    if m <= M.PAD_STICK_DEAD then return 0, 0; end
    local k = ((math.min(m, 1) - M.PAD_STICK_DEAD) / (1 - M.PAD_STICK_DEAD)) ^ M.PAD_CURVE / m;
    return x * k, y * k;
end

---The pad's camera speeds (degrees a second) and inverts (1 or -1): settings.pad, as the Controller page sets them.
function M.padFeel()
    local p = pad();
    local PS = p and type(p.S) == 'table' and p.S or {};
    local sx = tonumber(rawget(PS, 'cam_speed_x')) or M.PAD_SPEED_X;
    local sy = tonumber(rawget(PS, 'cam_speed_y')) or M.PAD_SPEED_Y;
    -- (on unless turned off; the pad's own settings: the mouse's invert and the game's reversed setting don't count)
    local ix = rawget(PS, 'invert_x') == false and 1 or -1;
    local iy = rawget(PS, 'invert_y') == false and 1 or -1;
    return sx, sy, ix * M.GAME_STICK_X, iy * M.GAME_STICK_Y;
end

---Zooms XIHQ's camera (steps: + in, - out; one is a wheel notch), e.g. the pad's LB + right stick per frame.
function M.zoom(steps)
    steps = tonumber(steps) or 0;
    if steps == 0 or not on() then return false; end
    local okN, why = pcall(gameNeedsCamera);
    if not okN or why then return false; end
    local addr = cameraAddr();
    if not addr then return false; end
    L.pad = nil;
    if not O.active then takeOver(addr); end
    O.dist = math.max(S.zoom_min, math.min(S.zoom_max, O.dist * (1 - 0.12 * steps)));
    S.selected_zoom = O.dist;
    return true;
end

---/xihq camzoom: the zoom set to d yalms (tests: the test driver can't turn the mouse wheel). True when set.
function M.zoomTo(d)
    d = tonumber(d);
    if not d or not on() then return false; end
    local addr = cameraAddr();
    if not addr then return false; end
    if not O.active then takeOver(addr); end
    O.dist = math.max(S.zoom_min, math.min(S.zoom_max, d));
    S.selected_zoom = O.dist;
    return true;
end

---/xihq camturn: the view swung deg degrees (+ right, as the mouse moved right) over secs seconds (tests: the test
---driver can't move the mouse). True when started.
function M.turnTo(deg, secs, up)
    deg, secs, up = tonumber(deg), tonumber(secs) or 1, tonumber(up) or 0;
    if not deg or not on() then return false; end
    local addr = cameraAddr();
    if not addr then return false; end
    if not O.active then takeOver(addr); end
    local rad = -math.rad(deg);   -- (the mouse to the right takes from the yaw)
    local secsN = math.max(secs, 0.01);
    L.turnBy = { left = rad, rate = rad / secsN, upLeft = math.rad(up), upRate = math.rad(up) / secsN };
    return true;
end

---The right stick is in use (how: which pad, for the log): the camera is the game's.
function M.padStick(how)
    if L.looking then return; end   -- the mouse has it
    if M.padTakes() then return; end   -- XIHQ's camera turns by it (M.padTurn)
    L.resume, L.resumeEase = nil, nil;
    if not L.pad then
        L.pad = true;
        debug.log("camera: a gamepad's right stick (%s): the camera is the game's until the mouse takes it", how);
    end
    if O.active then release('right stick'); end
end

---The mouse or the turn keys take the camera again.
local function padDone() L.pad = nil; end

local function padState(s)
    local gp;
    if type(s) == 'cdata' then
        local ok, g = pcall(function () return s.Gamepad; end);
        if ok and g then gp = g; end
    end
    gp = gp or ffi.cast('xihq_xinput_state*', s).Gamepad;
    return tonumber(gp.sThumbRX), tonumber(gp.sThumbRY);
end

---xinput_state (every frame an XInput pad is read).
function M.xinput_state(e)
    if not on() or e == nil or e.state == nil then return; end
    local ok, rx, ry = pcall(padState, e.state);
    if not ok or not rx then
        if not L.padBad then L.padBad = true; debug.log('camera: an XInput state not read: %s', tostring(rx)); end
        return;
    end
    if math.abs(rx) > PAD_DEAD or math.abs(ry) > PAD_DEAD then M.padStick(('XInput %d,%d'):format(rx, ry)); end
end

---dinput_button (a DirectInput pad's change: e.button is the field's offset, e.state its value).
function M.dinput_button(e)
    if not on() or e == nil then return; end
    local axis = DI_AXES[tonumber(e.button)];
    local v = tonumber(e.state);
    if not axis or not v then return; end
    L.di = L.di or {};
    local a = L.di[axis];
    local t = M.sys.now();
    if not a then
        L.di[axis] = { v = v, t = t, travel = 0, logged = 0 };
        debug.log('camera: a DirectInput pad: axis %s at %d', axis, v);
        return;
    end
    a.travel = a.travel * math.exp(-math.max(t - a.t, 0) / PAD_TIME) + math.abs(v - a.v);
    a.v, a.t = v, t;
    if debug.on and a.logged < 5 and a.travel >= PAD_TRAVEL / 4 then
        a.logged = a.logged + 1;
        debug.log('camera: DirectInput axis %s at %d (moved %d)', axis, v, math.floor(a.travel));
    end
    if a.travel >= PAD_TRAVEL then M.padStick(('DirectInput %s'):format(axis)); end
end

-- The ground the character stands on (Z up), so the camera can be kept above it.
local function floorZ()
    local z = feetZ();
    return z and z + bodyLift();
end

local FLOOR_GAP = 0.3;   -- how far above the character's feet the camera stays
local NEAREST = 0.6;     -- how close the ground may bring the camera

---The distance to draw at: pulled in along the line of sight when the camera would go under the ground
---the character stands on, so it slides along the ground up to behind the feet, looking up (as in WoW
---and FFXIV), instead of stopping.
local function groundDist(focal, pitch, dist)
    if pitch >= 0 then return dist; end
    local fz = floorZ();
    if not fz then return dist; end
    local room = focal.z - (fz + FLOOR_GAP);           -- how far the look-at point is above the lowest allowed
    if room <= 0 then return math.min(dist, NEAREST); end
    local fits = room / -math.sin(pitch);               -- the distance at which the camera touches it
    return math.max(math.min(dist, fits), math.min(dist, NEAREST));
end

-- Keep the chosen radius. Stop tilting down when the camera reaches foot level.
function M.floorPitch(pitch, dist, focalZ, floor)
    if pitch >= 0 or not floor or dist <= 0 then return pitch; end
    local limit = math.max(-1, math.min(0, (floor + FLOOR_GAP - focalZ) / dist));
    return math.max(pitch, math.asin(limit));
end

-- Walls: the game runs its camera collision while a frame is drawn (between beginscene and endscene), but the frame
-- is drawn from where the camera was put at beginscene. So where the game put it is read at endscene, and the next
-- frames are drawn no farther out than that (O.near): the game's own collision, a frame late. It keeps a camera of its
-- own and brings it in to where its collision wants it a share of the way each frame, from its own last place, not
-- from where XIHQ writes it (a camtrace, the XIForever test drive, 2026-12-14: written at 5.00 every frame, the game
-- answered 4.29, 3.83 ... 2.18, then 2.18 every frame), so its answer is already eased: followed as it is.
-- (0.9.5.6 to 44e5375 tried to tell the game's "own" pulls from walls, by how they repeated; at a wall its approach
-- repeats just so, and the camera sat inside walls: removed.)
-- Followed out too: the game putting it farther out than it is held is room there. After a short hold with nothing
-- in the way it eases back out, slowly at first, once the view has changed (turned, zoomed, or the character moved).
-- The pose a wall was met in, still the pose now: the view (yaw, pitch, zoom) and the character where they were.
local POSE_TURN, POSE_MOVE = 0.01, 0.05;   -- radians, yalms
local EASE_MAX, EASE_RUN, STEP_MIN, STEP_MAX, STILL_TAKE = 0.04, 3, 0.08, 0.4, 0.3;
local LIFT_MIN, LIFT_GAP, LIFT_SPEED = 0.3, 0.3, 4;   -- (yalms a second: the fastest a lift brings the camera in)
local LIFT_VIEW, LIFT_MOVE = 0.03, 0.3;   -- radians, yalms: the view risen, turned or moved this far, the cap goes   -- the game lifting the camera this far is ground; come in this far short of it
function M.samePose(v, turn, move)
    turn, move = turn or POSE_TURN, move or POSE_MOVE;
    if not v or not v.yaw then return false; end
    if math.abs(orbit.angleDiff(O.yaw, v.yaw)) > turn or math.abs(O.pitch - v.pitch) > turn then return false; end
    if math.abs(O.dist - (v.dist or O.dist)) > 1e-3 then return false; end
    local px, py = playerXY();
    if v.x and px and math.sqrt((px - v.x) ^ 2 + (py - v.y) ^ 2) > move then return false; end
    return true;
end

-- The game's own collision (the default; /xihq camnative off for XIHQ's older one, walls inferred at end): XIHQ writes
-- the camera once a frame, at begin, and takes the game's answer to it at the next begin (see apply). Driven by walls
-- in game (2026-12-14), the camera stepped in at most once, under 0.2 yalms, after each turn stopped; the older one 2-8
-- times, up to 3.8 yalms.
M.native = true;
local ADOPT_EPS = 0.02;   -- yalms in or out of the written distance the game's answer must be to be taken on
M.ADOPT_EPS = ADOPT_EPS;
local FOLLOW_EPS = 0.08;  -- yalms in (or out) the game must move it: it answers 0.02 to 0.05 in from the write, always
M.FOLLOW_EPS = FOLLOW_EPS;
local ROOM_EPS = 0.05;    -- yalms out the game must move a held camera: room (it eased one out of the head 0.06 a frame)
-- But its answer lags the camera easing out (a step and 0.04 behind), and when the camera stops it goes on answering
-- that far in from the write for a while, a little less each frame (a camtrace, the XIForever test drive after
-- 508df30: eased out to 4.99, the game answered 0.16, 0.13, 0.12 ... 0.10 in, each taken for a wall, and the camera
-- went back in to 1.5 yalms, again and again: "it just keeps zooming in on the character"). That lag (O.lag) is
-- measured while the camera moves out, fades over LAG_FADE seconds, and is no wall.
local LAG_FADE = 0.3;
M.LAG_FADE = LAG_FADE;
-- And it answers a share of the distance in from the write, always, held still (a camtrace, 2026-12-14, zoomed out
-- to 30: 0.19 in at 14.96, 0.14 at 12.77, 0.10 at 11.19, 0.05 at 9.59, frame after frame), so a fixed 0.08 was a wall
-- at every step and the camera went in to 9.5 a step at a time. The share grows with the distance (about
-- OFF_SQUARE of its square, in that trace); it is also learnt (O.offShare) from frames the camera is held still and
-- the game's answer steady. The larger of the two, no more than OFF_MAX of the distance, is no wall.
local OFF_SQUARE, OFF_MAX, OFF_EASE, OFF_STEADY = 0.0009, 0.025, 0.2, 0.01;
M.OFF_MAX = OFF_MAX;
local WALL_NEAR  = 0.6;   -- yalms past where a wall last held the camera that it eases out slowly
local WALL_SPEED = 1.5;   -- yalms a second there
local NEAR_MIN   = 0.05;  -- the game puts the camera at the head in a doorway: follow it there
local NEAR_HOLD  = 0.25;  -- seconds the camera stays where the game pulled it before moving back out
local NEAR_ACCEL = 20;    -- yalms a second, each second, it speeds up moving back out
-- seconds after the game's lock-on goes on or off in which its moving the camera is its lock camera, not a wall (in
-- game: a lock-on swung the camera 16 yalms in a frame, read as a wall at 8.75: the view pulled in over the
-- character, looking steeply down on a hare at its feet). Locked on, the game then moves the camera every frame
-- (1.7 yalms, where in the open it moved it not at all): learnt meanwhile (O.lockNudge), so locked on only a pull
-- LOCK_SLACK of it further in is a wall.
local LOCK_SWING = 0.3;
M.LOCK_SWING = LOCK_SWING;
local LOCK_SLACK = 0.5;
-- Locked on, the game's lock camera sets the camera where it wants it each frame, between XIHQ's writes at begin
-- and end (only XIHQ's is drawn). Off to the side of the camera held, that is no wall, and no room either: its
-- distance from the head says nothing about XIHQ's line (a camtrace, 2026-12-09: the pad's stick panning locked on,
-- the game's camera 5 yalms to the side and a little nearer, read as a wall 43 frames running: the view pulled in
-- from 6.4 to 3.1 yalms). Only a move under LOCK_ACROSS yalms off the line is read, locked on.
local LOCK_ACROSS = 0.5;
M.LOCK_ACROSS = LOCK_ACROSS;
local NEAR_SPEED = 10;    -- and no faster than this
-- camnative: the game answers each frame where the camera may be, so it comes back out faster (10 took 2.5 s back out
-- after the camera dipped to the ground and was raised again, a camtrace in Qufim, 2026-12-14)
local NATIVE_ACCEL, NATIVE_SPEED = 60, 25;
local VIEW_TURN  = 0.01;  -- radians of turn, yalms of zoom or of the character moving that change the view
M.VIEW_TURN = VIEW_TURN;

---True once the view has changed since the camera was last pulled in to a wall (and from then on).
function M.viewChanged()
    local v = O.pullView;
    if not v then return true; end
    local px, py = playerXY();
    local moved = (px and v.x) and math.sqrt((px - v.x) ^ 2 + (py - v.y) ^ 2) or math.huge;
    if math.abs(orbit.angleDiff(O.yaw, v.yaw)) > VIEW_TURN or math.abs(O.pitch - v.pitch) > VIEW_TURN
        or math.abs(O.dist - v.dist) > VIEW_TURN or moved > VIEW_TURN then
        O.pullView = nil;
        return true;
    end
    return false;
end

-- /xihq camgame: XIHQ's camera goes into the game's own camera routine just before its wall test (modules/camera/place),
-- and the game's answer to it is what is drawn: no write at begin, no wall read from the game's answer, nothing to
-- infer. On (driven on XI Forever 2026-12-14: walls, ground, zoom 30, turning, lock-on); /xihq camgame off: camnative
-- (below).
M.camgame = true;

---/xihq camgame on|off.
function M.setCamgame(on)
    M.camgame = on == true;
    if not M.camgame then place.set(nil); O.placing, O.placeRuns = nil, nil; end
end

---camgame: hands the routine the camera for this frame. True when that is all (the game's answer is drawn); false to
---write the camera as camnative does (the routine didn't reach either wall test last frame: another camera of the
---game's, or its lock path not hooked (modules/camera/place: locked on, the camera goes through that path's own);
---or the game's look-at raised by the camera height setting, which XIHQ can't put in without stopping the game's own
---look-at following the character).
---With the game's look-at as the pivot (the default), the look-at stays the game's: it follows the head inside the
---routine, after XIHQ read it, and the camera goes the way XIHQ wants from it (place.set's fromGame).
local function placeCamera(phase, addr, cam, focal, ours, raised)
    if phase ~= 'begin' then return O.placing == true; end
    local why = (raised and not ours) and 'the camera height setting with the game\'s look-at'
        or (gamestate.event() and 'an event') or (not place.setup() and 'not hooked') or nil;
    if why then
        if O.placing then place.set(nil); O.placing = nil; end
        if O.placeWhy ~= why then O.placeWhy = why; debug.log('camgame: written as before (%s)', why); end
        return false;
    end
    O.placeWhy = nil;
    local runs = place.runs();
    local reached = O.placeRuns ~= nil and runs ~= O.placeRuns;
    O.placeRuns = runs;
    -- never a distance that is no number (as below)
    if type(O.dist) ~= 'number' or O.dist ~= O.dist or O.dist < NEAR_MIN then O.dist = O.goodDist or 6; end
    O.goodDist = O.dist;
    local dist = (ours and S.give ~= false) and math.max(O.dist + F.lag, NEAR_MIN) or O.dist;   -- the give (FOLLOW_LAG)
    dist = groundDist(focal, O.pitch, dist + M.lockView.back);
    local pos = orbit.position(focal, O.yaw, O.pitch, dist);
    place.set(pos, focal, not ours);
    if not reached then O.placing = nil; return false; end   -- (this frame written at begin as well)
    if not O.placing then
        debug.log('camgame: the game\'s wall test takes the camera (look-at: %s)', ours and 'XIHQ\'s' or 'the game\'s');
    end
    O.placing = true;
    O.routineFrom = { x = cam.x, y = cam.y, z = cam.z };   -- (the routine starts from the camera drawn)
    O.near, O.pullView, O.endGame, O.endWrote = nil, nil, nil, nil;
    O.wroteFocal = { x = focal.x, y = focal.y, z = focal.z };
    O.wroteBefore = O.wroteDist;
    O.wroteYaw, O.wrote, O.wrotePhase, O.wroteDist = O.yaw, pos, 'begin', dist;
    pcall(trail.clear, addr);
    if M.trace and M.sys.now() < M.trace then
        local _, _, gd = orbit.angles(cam, focal);
        debug.log('trace: camgame placed %.2f, drawn %.2f', dist, gd);
    end
    return true;
end

---Writes the held camera.
---@param phase string 'present' (takes on turns made with the game's camera keys), 'begin' or 'end'
---(reads the game's collision first).
local function apply(phase)
    if not O.active then return; end
    local addr = cameraAddr();
    if not addr then release('camera gone'); return; end
    local why = gameNeedsCamera();
    if why then release(why); return; end
    local cam, focal, ours, raised = readView(addr);
    local own = ours or raised == true;   -- the point orbited is written
    -- (camnative: the camera isn't written back at end, so at present it still shows the turn the game made between
    -- begin and end; that turn is taken at end, once)
    if phase == 'present' and not M.native then
        if O.adopt and O.wroteYaw then
            local yaw = orbit.angles(cam, focal);
            local turned = orbit.angleDiff(yaw, O.wroteYaw);
            if math.abs(turned) > 0.001 then O.yaw = O.yaw + turned; end
        end
    end
    -- The game's camera up / down (the arrow keys, as its I / K) tilt the held camera too: the game moves its camera
    -- up or down by them between XIHQ's writes (in game: 0.056 a frame, between begin and end), so the tilt is the
    -- angle the camera is at now against the one written, both seen from the point orbited now. Only while those
    -- keys are held: the game also nudges the camera up and down over the ground, which would creep the pitch (in
    -- game: a steep pitch held after a reload, that only a mouse look could level).
    -- So do its camera left / right (the arrow keys, as its J / L): the turn it makes there is taken at end too (at
    -- present it's already undone; in game Left didn't turn the camera at all).
    if ((phase == 'present' and not M.native) or phase == 'end') and O.adopt and (L.camKeys or L.camTurnKeys) and O.wrote then
        -- (camgame: the routine's camera before XIHQ's went in, against the one it started from, the one drawn)
        local before = O.placing and O.routineFrom and place.before();
        local yawNow, now = orbit.angles(before or cam, focal);
        local yawWrote, wrote = orbit.angles(before and O.routineFrom or O.wrote, focal);
        local tilted = now - wrote;
        if L.camKeys and math.abs(tilted) > 0.001 and math.abs(tilted) < 0.2 then O.pitch = clampPitch(O.pitch + tilted); end
        local turned = orbit.angleDiff(yawNow, yawWrote);
        if phase == 'end' and L.camTurnKeys and math.abs(turned) > 0.001 and math.abs(turned) < 0.3 then
            O.yaw = math.atan2(math.sin(O.yaw + turned), math.cos(O.yaw + turned));
        end
    end
    -- How far the game's camera has turned from the one written, after its own code ran: held Shift (the walk back
    -- when backing up) the game keeps its camera where it was and turns it no more (M.key_state).
    if phase == 'end' and O.wrote then
        local gy = orbit.angles(cam, focal);
        local wy = orbit.angles(O.wrote, focal);
        L.gameYawOff = orbit.angleDiff(gy, wy);
    end
    -- camtrace while steering: which way the game's camera looks after its own code ran (its heading),
    -- against ours, and how far it moved the camera sideways across the ground (+ left of the view).
    if phase == 'end' and M.trace and M.sys.now() < M.trace and M.steering() and O.wrote then
        local gy, gp = orbit.angles(cam, focal);
        local fx, fy = math.cos(O.yaw), math.sin(O.yaw);
        local side = (cam.x - O.wrote.x) * -fy + (cam.y - O.wrote.y) * fx;
        debug.log('steer end: game camera yaw %.3f pitch %.3f (ours %.3f %.3f) heading %.3f (ours %.3f) side %+.3f up %+.3f',
            gy, gp, O.yaw, O.pitch, M.headingFor(gy), M.headingFor(O.yaw), side, cam.z - O.wrote.z);
        -- Did the game put its own look-at back after we wrote ours (and so aim the view off the character)?
        if O.wroteFocal then
            local _, raw = readCamera(addr);
            local h = M.headingFor(O.yaw);
            local ax, ay = math.cos(h), -math.sin(h);
            local dx, dy = raw.x - O.wroteFocal.x, raw.y - O.wroteFocal.y;
            local ry = orbit.angles(cam, raw);
            debug.log("steer look-at: the game's now %+.3f ahead %+.3f left %+.3f up of ours (aims yaw %.3f, ours %.3f)",
                dx * ax + dy * ay, -dx * ay + dy * ax, raw.z - O.wroteFocal.z, ry, O.yaw);
        end
    end
    -- camtrace, once a second: the game's camera object, and where it put the camera against where XIHQ wrote it,
    -- seen from the character (M.traceCameraObject). In the open after a lock-on the game pulled the camera in every
    -- frame until a game restart (2026-12-09); this is to find the state it was in.
    if phase == 'end' and M.trace and M.sys.now() < M.trace and O.wrote
        and (not O.dumpAt or M.sys.now() - O.dumpAt >= 1) then
        O.dumpAt = M.sys.now();
        local okD, errD = pcall(M.traceCameraObject, addr, cam, focal);
        if not okD then debug.log('camtrace camera: %s', tostring(errD)); end
    end
    -- How far the game's camera code moved it since present (its collision push), for /xihq debug.
    if debug.on and O.wrote then
        local dx, dy, dz = cam.x - O.wrote.x, cam.y - O.wrote.y, cam.z - O.wrote.z;
        local moved = math.sqrt(dx * dx + dy * dy + dz * dz);
        local t = M.sys.now();
        O.pushLog = O.pushLog or {};
        if moved > 0.005 and (not O.pushLog[phase] or t - O.pushLog[phase] > 0.5) then
            O.pushLog[phase] = t;
            local _, _, gd = orbit.angles(cam, focal);
            debug.log('collision: at %s the game had moved the camera %.3f since we wrote it at %s (%+.3f %+.3f %+.3f), dist %.2f of %.2f',
                phase, moved, O.wrotePhase or '?', dx, dy, dz, gd, O.dist);
        end
    end
    -- (not in an event: the game's event camera moves the camera itself, and a Home Point's map read as a wall
    -- that drew the camera into the head, there after the menu closed)
    local lockNow = M.lockedOn();
    if lockNow ~= (O.lockWas == true) then
        O.lockWas, O.lockSwing = lockNow, M.sys.now() + LOCK_SWING;
    end
    local lockSwing = O.lockSwing ~= nil and M.sys.now() < O.lockSwing;
    -- The game's camera keeps no angles or distance of its own: each frame it takes the camera where it is, turns it
    -- by its stick and keys, keeps it between its nearest (3) and farthest (reach.lua) and pushes it out of what it
    -- hits (the camera routine in FFXiMain.dll, read from a dump of it running, 2026-12-14). So XIHQ writes the camera
    -- once a frame, at begin (the pose drawn), and leaves the game's answer alone until the next: the distance it
    -- comes to is the game's own, and the next begin takes it on (O.near). XIHQ never guesses at walls from it.
    -- (On trial: /xihq camnative. Without it, XIHQ writes at present, begin and end and reads what the game did in
    -- between, below; every rule built on that has clipped or nudged the camera in.)
    local fixed = S.hold_zoom and not lockNow and not M.lockView.on;
    local collide = S.collide and not fixed;
    if fixed then
        -- The hook can have a queued position even before O.placing becomes true.
        if O.placeRuns ~= nil or O.placing then
            place.set(nil);
            O.placing, O.placeRuns, O.routineFrom = nil, nil, nil;
        end
        O.near, O.wallAt, O.pullView, O.liftCap, O.endGame, O.endWrote = nil, nil, nil, nil, nil, nil;
    end
    if M.camgame and collide and placeCamera(phase, addr, cam, focal, ours, raised) then return; end
    if O.endGame then   -- (put back on the line at end, see apply: the game's own answer is the one read)
        local e = O.endWrote;
        if phase == 'begin' and e and math.abs(cam.x - e.x) + math.abs(cam.y - e.y) + math.abs(cam.z - e.z) < 1e-3 then
            cam = O.endGame;
        end
        if phase == 'begin' then O.endGame, O.endWrote = nil, nil; end
    end
    if M.native and phase == 'begin' and collide and O.wrote and O.wroteDist and not gamestate.event() then
        local wx, wy, wz = O.wrote.x - focal.x, O.wrote.y - focal.y, O.wrote.z - focal.z;
        local wd = math.sqrt(wx * wx + wy * wy + wz * wz);   -- written, from the head now (its moving is no pull)
        local gx, gy, gz = cam.x - focal.x, cam.y - focal.y, cam.z - focal.z;
        local gameDist = math.sqrt(gx * gx + gy * gy + gz * gz);
        if wd > 1e-3 and gameDist == gameDist then
            local ux, uy, uz = wx / wd, wy / wd, wz / wd;
            local cx, cy, cz = cam.x - O.wrote.x, cam.y - O.wrote.y, cam.z - O.wrote.z;
            local along = cx * ux + cy * uy + cz * uz;
            local px, py, pz = cx - along * ux, cy - along * uy, cz - along * uz;
            local across = math.sqrt(px * px + py * py + pz * pz);
            local pull = gameDist - wd;                         -- negative: in toward the head
            local grew = math.max(0, O.wroteDist - (O.wroteBefore or O.wroteDist));
            -- locked on, its lock camera puts the camera where it wants, off to the side: not its collision
            local lockCam = lockSwing or (lockNow and across > LOCK_ACROSS);
            -- One step in a pose: a wall answers a pose once (the game puts the camera at it in one frame). The game
            -- pulling the same pose in again and again, the view and the character still, is no wall: after a
            -- relogin it eased the camera in to the head ~2.4% a frame (see reach.check).
            local samePose = O.pullView and M.samePose(O.pullView);
            -- The game's ease: at times (after a birds-eye view, after a relogin, out in the open) it moves the camera
            -- in a steady share of its distance every frame (2.4% in Qufim, 2026-12-14), the pose still or not; taken
            -- frame by frame while turning, it dragged the camera to the head. A wall puts the camera at it in one
            -- frame. The share is learnt from frames the pose did not change (the pure ease) and allowed for.
            local still = O.lastPose and M.samePose(O.lastPose, 1e-4, 0.002);   -- truly still: a slow turn is not
            -- Learnt only from frames where the camera was written elsewhere than the frame before and the game's
            -- answer moved with it: written the same, a wall gives the same pull every frame too (driven, Qufim: a
            -- wall at 13.31 answered 13.31 to 13.65 written, 0.34 every frame, and was learnt as a step). A wall's
            -- answer stays put whatever is written.
            local dW, dG = wd - (O.lastWd or wd), gameDist - (O.lastGd or gameDist);
            local tracks = math.abs(dW) > 0.03 and math.abs(dG - dW) < 0.35 * math.abs(dW);
            local steady = math.abs(dW) <= 0.03;   -- written the same: neither for the ease nor against it
            O.lastWd, O.lastGd = wd, gameDist;
            if still and tracks and not lockCam and wd > 0.5 then
                local share = -pull / wd;
                if share > 0.002 and share < EASE_MAX then O.ease = (O.ease or share) * 0.8 + share * 0.2; end
            end
            -- no pull at all: the game has stopped easing (still or not), and the share learnt fades
            if not lockCam and math.abs(pull) < 0.005 and O.ease then O.ease = O.ease * 0.7; if O.ease < 0.002 then O.ease = nil; end end
            if not lockCam and math.abs(pull) < 0.005 and O.easeStep then
                O.easeStep = O.easeStep * 0.7; if O.easeStep < STEP_MIN * 0.5 then O.easeStep = nil; end
            end
            -- Running, the pose is never still: there the ease shows as the same share frame after frame (a camtrace,
            -- Qufim, 2026-12-14: running through a tunnel 2.6%, 2.7%, 2.8% ... from 6.6 yalms down to the head). The
            -- game bringing the camera to a wall takes a falling share of what is left (5.00, 4.29, 3.83 ... 2.18).
            -- EASE_RUN frames of the same share (within a quarter) are learnt as the ease.
            if steady and O.easeRun then
                -- (written the same: the run waits)
            elseif tracks and not lockCam and wd > 0.5 and grew < 0.005 and -pull / wd > 0.005 and -pull / wd < EASE_MAX then
                local share, run = -pull / wd, O.easeRun;
                if run and math.abs(share - run.share) < run.share * 0.25 then
                    run.n, run.share = run.n + 1, share;
                    if run.n >= EASE_RUN then O.ease = math.max(O.ease or 0, share); end
                else
                    O.easeRun = { share = share, n = 1 };
                end
            else
                O.easeRun = nil;
            end
            -- A wall alongside: steering with the right button through a tunnel (a camtrace, Qufim, 2026-12-14), the
            -- game moved the camera in the same 0.21 yalms every frame, 0.2 off to the side of the line, from 4.5 to
            -- the head: a wall running along the line of sight, which moving in never clears. A wall across the line
            -- gives the same answer whatever is written, so refused it is soon a bigger pull, and taken. EASE_RUN
            -- frames of the same step (within a quarter, STEP_MIN to STEP_MAX) are learnt as such a step (a bigger one
            -- is a share of a long distance: the game bringing it in to a limit as the view turns).
            if steady and O.stepRun then
                -- (written the same: the run waits)
            elseif tracks and not lockCam and grew < 0.005 and -pull >= STEP_MIN and -pull <= STEP_MAX then
                local run = O.stepRun;
                if run and math.abs(-pull - run.step) < run.step * 0.25 then
                    run.n, run.step = run.n + 1, -pull;
                    if run.n >= EASE_RUN then O.easeStep = math.max(O.easeStep or 0, -pull); end
                else
                    O.stepRun = { step = -pull, n = 1 };
                end
            elseif -pull < ADOPT_EPS then
                O.stepRun = nil;
            end
            -- Standing still, a pull the allowance refuses is a wall (or the game's still ease, which the same-pose
            -- guard takes only once): held out past where the game put it, the two fought every frame and the view
            -- shook (idle in Qufim, 2026-12-14: written 8.82, the game 8.48 to 8.55, 4 s). After STILL_TAKE seconds
            -- still, the pull is taken (once: the same-pose guard), what was learnt kept for when the view moves.
            local now = M.sys.now();
            if O.lastPose and M.samePose(O.lastPose, 1e-4, 0.002) then O.stillSince = O.stillSince or now;
            else O.stillSince, O.stillTook = nil, nil; end
            local stillTake = O.stillSince and now - O.stillSince >= STILL_TAKE;
            local easeAllow = stillTake and 0 or math.max((O.ease or 0) * wd, O.easeStep or 0) * 1.5;
            -- (still, one more pull is taken past the same-pose guard: once a still spell, so it cannot creep)
            local inTo = not lockCam and (not samePose or (stillTake and not O.stillTook))
                and pull < -(ADOPT_EPS + grew + easeAllow);
            if inTo and stillTake then O.stillTook = true; end
            -- Rising ground behind: the game does not pull the camera in, it lifts it (a hillside behind, Qufim,
            -- 2026-12-14: the view lowered from 0.58 to 0.16, the game held its camera up to 9 yalms above the line,
            -- at its old height, and that is what was drawn). The camera comes in by what it was lifted: no further
            -- than ground on a slope from the character's feet up to the lifted point would bring it. (Taken whole,
            -- that slope cut 17.66 to 13.6 for a 0.33 lift, where the game took 17.3 approached along the line; and
            -- the game sweeps its camera from where it last drew it, so a big step in reads as a bigger lift: it
            -- cascaded to the head.)
            local lift = cam.z - O.wrote.z;
            local liftTo;
            -- (not the frame after a lift was taken: a hit, the game moves the camera in level and keeps its old
            -- height (0x1fe57 in its camera routine), so a step in reads as a bigger lift the next frame; driven, it
            -- cascaded 0.30, 0.75, 1.48 ... 7.84 to the head)
            -- A lift grown since the last one taken, nearer in: coming in only lowers the camera under what the game
            -- keeps it above, so it is not ground to come in to (steering with the right button, Qufim, 2026-12-14:
            -- lifted 0.31, 0.41 ... 0.57 as it came in, 5.5 to 3 yalms in 0.8 s, again and again). Not taken until
            -- the game stops lifting or the view rises or falls.
            -- A height the game only keeps is no ground either: turned down from high above a hill, the game kept its
            -- camera 13 yalms up wherever XIHQ put it along the ground, and each frame that was taken as ground: 17.66
            -- crept in to 3.3 (Qufim, driven, 2026-12-14). Ground lifts it higher or lower as it goes further out or
            -- nearer in; a kept height stays where it was.
            -- (against how far XIHQ put it along the ground, not the game: some frames the game kept the whole
            -- camera where it was, and the creep went on, 2026-12-14)
            -- A kept height is the game leaving the camera where XIHQ put it along the ground, only higher: one it
            -- also brought in along the ground is ground (retail, Mhaura, 2026-12-14: stairs behind, the game came in
            -- 13.58 to 12.27 and up 6 onto the landing; the landing is flat, so its height did not change as the
            -- camera moved, and it was drawn on XIHQ's line, 3 yalms down in the stairs, for 15 s).
            local wr = math.sqrt((O.wrote.x - focal.x) ^ 2 + (O.wrote.y - focal.y) ^ 2);
            local gr = math.sqrt((cam.x - focal.x) ^ 2 + (cam.y - focal.y) ^ 2);
            local prev = O.liftPrev;
            local moved = prev and math.abs(wr - prev.r) or 0;
            local kept = prev and math.abs(cam.x - prev.gx) + math.abs(cam.y - prev.gy) + math.abs(cam.z - prev.z) < 0.005;
            local along_ = math.abs(gr - wr) <= 0.05;   -- (left where XIHQ put it along the ground)
            if lift <= LIFT_MIN then O.liftHold = nil;
            elseif prev and moved > 0.02 and along_ then O.liftHold = math.abs(cam.z - prev.z) < 0.25 * moved;
            elseif prev and moved > 0.02 and kept then
                -- (the game kept its whole camera where it was, some frames: as it was)
            elseif not along_ then O.liftHold = false;
            end
            -- (brought in along the ground and lifted: ground, but only with the camera where it was put the frame
            -- before and no lift taken then: after a step in, the game's answer is its own settling from where it
            -- was, and read as ground it cascaded 16.7, 15.1, 12.3, 8.3, 2.5 in 0.14 s, retail, Mhaura, 2026-12-14; so not within
            -- 0.3 s of a lift taken)
            local still = prev and prev.wx and math.abs(O.wrote.x - prev.wx) + math.abs(O.wrote.y - prev.wy)
                + math.abs(O.wrote.z - prev.wz) < 0.02;
            local sinceLift = O.liftT and M.sys.now() - O.liftT or math.huge;
            O.liftGround = lift > LIFT_MIN and not along_ and still and sinceLift >= 0.3 or nil;
            if O.liftGround then O.liftStuck = nil; end   -- (ground, standing: whatever held it before)   -- (not put further out or in: as it was, or a lift taken would show it moved the next frame: half the creep)
            O.liftPrev = { r = wr, z = cam.z, gx = cam.x, gy = cam.y, wx = O.wrote.x, wy = O.wrote.y, wz = O.wrote.z };
            local last = O.liftLast;
            if last and (lift <= LIFT_MIN and not O.lifting or math.abs(O.pitch - last.pitch) > LIFT_VIEW and O.liftStuck) then
                O.liftLast, O.liftStuck, last = nil, nil, nil;
            end
            if last and not O.lifting and not O.liftGround and lift > last.lift + 0.01 and wd < last.wd - 0.01 and O.pitch >= last.pitch - 0.002 then
                O.liftStuck = true;   -- (the view lowered, the lift grows of itself: not this)
                -- (not when the game brought it in along the ground as well: ground, flat, a landing on stairs, lifts
                -- it more the nearer in XIHQ's line comes, down to where the line clears it)
            end
            if not inTo and not lockCam and not O.lifting and not O.liftStuck and not O.liftHold and O.pitch > 0.02
                and lift > LIFT_MIN and (along > -ADOPT_EPS or O.liftGround) then
                -- (brought in as well and lifted: the step in not taken, standing still, the lift is: Mhaura's stairs)
                local fz = feetZ();
                local R = math.sqrt((O.wrote.x - focal.x) ^ 2 + (O.wrote.y - focal.y) ^ 2);
                if fz and R > 0.5 then
                    local H, hf, tp = cam.z - fz, focal.z - fz, math.tan(O.pitch);
                    if H / R > tp + 0.01 and hf > 0 then
                        local floor = (hf / (H / R - tp)) / math.cos(O.pitch) - LIFT_GAP;
                        -- no faster than LIFT_SPEED: each step in the game raised its camera again and the view tipped
                        -- up, read as more ground (running about Qufim, 2026-12-14: 12.8 to 2.1 in 0.16 s, abrupt)
                        local t = M.sys.now();
                        local dt = math.min(math.max(t - (O.liftT or t), 1 / 120), 0.1);
                        O.liftT = t;
                        local d = math.max(floor, wd - lift - LIFT_GAP, O.liftGround and 0 or wd - LIFT_SPEED * dt);
                        -- (brought in along the ground as well, it is ground: in at once, not slid in through it)
                        if d < wd - ADOPT_EPS then
                            liftTo = math.max(d, NEAR_MIN);
                            O.liftLast = { lift = lift, wd = wd, pitch = O.pitch };
                        end
                    end
                end
            end
            if liftTo then
                inTo, gameDist = true, liftTo;
                -- The hold grows back no further than where the game lifted it, while the view does not rise, turn
                -- or move (lowering it only brings the ground closer). Not from a lift the frame after one: that is
                -- the game's sweep from where it lifted the camera, no ground there.
                local px3, py3 = playerXY();
                local cap = O.liftCap;
                if not cap or not O.lifting then
                    if not cap or wd - LIFT_GAP < cap.at then
                        O.liftCap = { at = wd - LIFT_GAP, yaw = O.yaw, pitch = O.pitch, x = px3, y = py3 };
                    end
                end
            end
            O.lifting = liftTo ~= nil;
            local outTo = not lockCam and O.near ~= nil and O.wroteHeld and pull > ADOPT_EPS and lift <= LIFT_MIN;   -- (a lift is no room)   -- (only from the hold: review M1)
            if M.trace and M.sys.now() < M.trace then
                debug.log('trace: wrote %.2f%s (held %.2f near %s) game at %.2f (%+.3f) in %+.3f across %.3f (grew %.3f)%s%s%s',
                    wd, O.wroteHeld and ' at the hold' or '', O.dist, O.near and ('%.2f'):format(O.near) or '-', gameDist,
                    pull, along, across, grew, liftTo and (' IN (lifted %.2f: ground at %.2f)'):format(lift, liftTo) or inTo and ' IN' or (outTo and ' OUT' or (lockCam and ' (lock camera)' or '')),
                    (samePose and pull < -(ADOPT_EPS + grew)) and ' (same pose: not taken)'
                        or ((not inTo and pull < -(ADOPT_EPS + grew)) and (' (the game\'s ease %.3f step %.2f: not taken)'):format(O.ease or 0, O.easeStep or 0) or ''),
                    O.liftHold and (' (kept %.2f up: no ground)'):format(lift) or '');
            end
            if inTo then
                local gd = math.max(gameDist, NEAR_MIN);
                if debug.on and not O.near then debug.log('collision: the game brought the camera in to %.2f (held %.2f)', gd, O.dist); end
                O.near, O.pulledAt, O.growSpeed, O.wallAt = gd, M.sys.now(), 0, gd;
                local px2, py2 = playerXY();
                O.pullView = { yaw = O.yaw, pitch = O.pitch, dist = O.dist, x = px2, y = py2 };
                if liftTo then O.wallAt = nil; end   -- (the lift cap bounds it, not a wall's slow approach)
            elseif outTo then
                if gameDist >= O.dist then
                    O.near, O.growSpeed, O.wallAt, O.pullView = nil, 0, nil, nil;
                else
                    O.near = math.max(O.near, gameDist);
                end
            end
        end
    end
    if phase == 'end' and collide and not M.native and O.wrote and O.wroteDist and not gamestate.event() then
        -- What the game did to the camera we wrote, measured from where the head is now (so the character
        -- moving meanwhile is not taken for a pull). A wall brings the camera in along the line to the head;
        -- the game also nudges it up or sideways (its own height over the ground), which is not a wall.
        local wx, wy, wz = O.wrote.x - focal.x, O.wrote.y - focal.y, O.wrote.z - focal.z;
        local wd = math.sqrt(wx * wx + wy * wy + wz * wz);
        if wd > 1e-3 then
            local ux, uy, uz = wx / wd, wy / wd, wz / wd;
            local cx, cy, cz = cam.x - O.wrote.x, cam.y - O.wrote.y, cam.z - O.wrote.z;
            local along = cx * ux + cy * uy + cz * uz;                       -- negative: in toward the head
            local px, py, pz = cx - along * ux, cy - along * uy, cz - along * uz;
            local across = math.sqrt(px * px + py * py + pz * pz);
            -- How much nearer the head the game put it: its distance from the head, against the one written. Not the
            -- move along the old line: in a quick turn the game moves the camera a yalm or so sideways in a frame,
            -- and that read as a small pull in that grew as the camera came closer, until it was drawn inside the
            -- character (a camtrace, 2026-12-07: 4.71 down to 0.05 in one turn).
            local gx, gy, gz = cam.x - focal.x, cam.y - focal.y, cam.z - focal.z;
            local gameDist = math.sqrt(gx * gx + gy * gy + gz * gz);
            local pull = gameDist - wd;                                       -- negative: in toward the head
            -- zooming out (or the give drawing it back) moves the camera written out this frame: the game's answer
            -- behind it by no more than that is the game catching up, not a wall
            local outStep = math.max(0, wd - (O.lastWd or wd));
            O.lastWd = wd;
            local tNow = M.sys.now();
            local lag = (O.lag or 0) * math.exp(-math.max(0, tNow - (O.lagAt or tNow)) / LAG_FADE);
            if outStep > 0 then lag = math.max(lag, math.min(-pull, outStep + FOLLOW_EPS)); end
            O.lag, O.lagAt = lag, tNow;
            -- the game's own share in, learnt held still with its answer steady (and not locked on)
            local share = O.offShare;
            local stillWrite = outStep == 0 and (O.lastOut or 0) == 0 and O.lastPull
                and math.abs(pull - O.lastPull) < OFF_STEADY and math.abs(wd - (O.lastWd2 or -1)) < 1e-3;
            if stillWrite and not lockNow and not lockSwing and wd > 1 and pull < 0 then
                share = math.min(OFF_MAX, share and share + (-pull / wd - share) * OFF_EASE or -pull / wd);
                O.offShare = share;
            end
            O.lastOut, O.lastPull, O.lastWd2 = outStep, pull, wd;
            local offset = math.min(OFF_MAX * wd, math.max((share or 0) * wd, OFF_SQUARE * wd * wd));
            local lockCam = lockNow and across > LOCK_ACROSS;   -- the game's lock camera off to the side
            local wall, room = false, false;
            if lockCam then
                wall = false;
            elseif lockSwing then
                O.lockNudge = O.lockNudge and math.min(0, O.lockNudge + (pull - O.lockNudge) * 0.3) or math.min(pull, 0);
            elseif lockNow and O.lockNudge then
                -- locked on: the lock camera's own pull in, learnt in the swing, is no wall
                wall = pull - O.lockNudge < -math.max(FOLLOW_EPS, LOCK_SLACK * -O.lockNudge);
            else
                O.lockNudge = nil;
                wall = pull < -(FOLLOW_EPS + offset + math.max(outStep, lag));
                room = O.near ~= nil and O.wroteHeld and pull > ROOM_EPS;   -- room only out of the hold (review M1)
            end
            if M.trace and M.sys.now() < M.trace then
                debug.log('trace: wrote %.2f%s (held %.2f near %s) game at %.2f (%+.3f) in %+.3f across %.3f (out %.3f)%s',
                    wd, O.wroteHeld and ' at the hold' or '', O.dist, O.near and ('%.2f'):format(O.near) or '-', gameDist,
                    pull, along, across, offset + math.max(outStep, lag),
                    wall and ' WALL' or (room and ' room' or (lockCam and ' (lock camera)' or '')));
            end
            if wall then
                local gd = math.max(gameDist, NEAR_MIN);
                if debug.on and not O.near then debug.log('collision: the game pulled the camera in to %.2f (held %.2f)', gd, O.dist); end
                O.near, O.pulledAt, O.growSpeed, O.wallAt = gd, M.sys.now(), 0, gd;
                local px, py = playerXY();
                O.pullView = { yaw = O.yaw, pitch = O.pitch, dist = O.dist, x = px, y = py };
            elseif room then
                -- the game moved it out: its collision has room there; on from there as it goes
                if gameDist >= O.dist then
                    if debug.on then debug.log('collision: the game moved the camera out to %.2f: free again', gameDist); end
                    O.near, O.growSpeed, O.wallAt, O.pullView = nil, 0, nil, nil;
                else
                    O.near = math.max(O.near, gameDist);   -- never in on room
                end
            end
        end
    end
    -- never a distance that is no number: the last good one (or the game's own) instead
    if type(O.dist) ~= 'number' or O.dist ~= O.dist or O.dist < NEAR_MIN then
        local _, _, gd = orbit.angles(cam, focal);
        O.dist = O.goodDist or ((gd == gd and gd >= NEAR_MIN) and gd or 6);
        debug.log('camera: held distance was not usable: %.2f instead', O.dist);
    end
    O.goodDist = O.dist;
    local dist = (ours and S.give ~= false) and math.max(O.dist + F.lag, NEAR_MIN) or O.dist;   -- the give (FOLLOW_LAG)
    dist = dist + M.lockView.back;   -- locked on a far target: drawn back
    local held = nil;
    if fixed then
        dist = O.dist;
        if S.collide and O.pitch < 0 then O.pitch = M.floorPitch(O.pitch, dist, focal.z, floorZ()); end
    elseif collide then
        if O.near and dist >= O.near then dist, held = O.near, true; end
        local free = dist;
        dist = groundDist(focal, O.pitch, dist);
        held = held and dist >= free - 1e-6 or nil;   -- where a wall held it, not the ground (for camtrace)
    end
    -- Backing up, Shift held (the game's walk back): the game keeps its camera where it was and takes no turn written
    -- at begin (a camtrace, 2026-12-14: the mouse turned the character and not the view, 3.1 rad apart after 8 s;
    -- driven: Shift alone does it, and XIHQ's older mode, writing at end too, turned it). So at end the game's camera
    -- is turned to the one written, at the distance it came to (its walls kept). (Dropping Shift for a frame to let
    -- it catch up switched the walk back to a run for that frame: the character and the view jittered.)
    if M.native and collide and phase == 'end' and L.backing and O.wrote and math.abs(L.gameYawOff or 0) > 0.001 then
        local _, gp, gd = orbit.angles(cam, focal);   -- (turned only: its pitch and distance stay the game's)
        if gd == gd and gd > 0.1 then writePosition(addr, orbit.position(focal, O.yaw, gp, gd)); end
        return;
    end
    -- Turned down from above with something behind, the game brings its camera in to what it met and puts it back at
    -- the height it had: the view stayed up and dropped later at once (a camtrace, 2026-12-14: the mouse took the view
    -- 0.47 to 0.08 rad above level, the game's stayed at 0.58, then fell to -0.12 in a frame). So at end it is put on
    -- the line written, as far out as the game came (its distance along the ground kept), short of what it met.
    if M.native and collide and phase == 'end' and O.wrote and O.pitch > 0 and not M.lockView.on then
        local _, gp, gd = orbit.angles(cam, focal);
        if gd == gd and gp - O.pitch > LIFT_VIEW then
            -- (a lift not taken, see liftStuck: the height the game keeps, no ground, so no gap short of it; left
            -- at the game's height instead, the view jumped between it and the mouse's as the pitch moved, 2026-12-14)
            local gap = (O.liftStuck or O.liftHold) and 0 or LIFT_GAP;
            local d = math.min(gd * math.cos(gp) / math.cos(O.pitch) - gap, O.wroteDist or gd);
            if d > NEAR_MIN then
                local pos = orbit.position(focal, O.yaw, O.pitch, d);
                writePosition(addr, pos);
                O.endGame, O.endWrote = { x = cam.x, y = cam.y, z = cam.z }, pos;
            end
        end
        return;
    end
    if M.native and collide and phase ~= 'begin' and O.wrote then return; end   -- the game's answer stands until begin
    local yaw = O.yaw;
    local pos = orbit.position(focal, yaw, O.pitch, dist);
    writePosition(addr, pos);
    if own then writeFocal(addr, focal); end
    O.wroteFocal = own and { x = focal.x, y = focal.y, z = focal.z } or nil;
    O.wroteBefore = O.wroteDist;
    O.wroteYaw, O.wrote, O.wrotePhase, O.wroteDist = yaw, pos, phase, dist;
    if phase == 'begin' then
        -- camnative: the game answers a wall at once, never by easing back along its trail (modules/camera/trail)
        if M.native and collide then pcall(trail.clear, addr); end
        local lx, ly = playerXY();
        O.lastPose = { yaw = O.yaw, pitch = O.pitch, dist = O.dist, x = lx, y = ly };   -- (the game's ease is learnt against it)
    end
    O.wroteHeld = held;
end

---/xihq camtrace: logs what the game does to the camera every frame for a few seconds.
function M.startTrace(seconds)
    M.trace = M.sys.now() + (seconds or 5);
    L.tracePos, L.tracedActor = nil, nil;
end

function M.beginScene(backBuffer) if backBuffer then apply('begin'); M.holdFacing(); end end

function M.endScene(backBuffer)
    if backBuffer then
        apply('end');
        if L.backing and M.traceBacking then M.traceBacking('end'); end
    end
end

-- ---------------------------------------------------------------- the character

-- Statuses the character may be turned in: idle, engaged, and riding.
local TURN_STATUS = { [0] = true, [1] = true, [5] = true, [85] = true };

local function wrapAngle(a) return math.atan2(math.sin(a), math.cos(a)); end

---The game's heading for a character facing away from a camera at this yaw. A heading h faces
---(cos h, -sin h) in X/Y (as Rad Gamepad and Windower's turn() use it).
function M.headingFor(yaw) return wrapAngle(-(yaw + math.pi)); end
---The camera yaw behind a character with this heading.
function M.yawBehind(heading) return wrapAngle(-heading - math.pi); end

---The way the game really runs the character forward from a camera at this yaw and pitch. The game bends it:
---along the Y axis it runs only cos(pitch) as far as it should (measured with /xihq camtrace: at pitch 0.43
---a run 45 degrees off an axis went 2.6 degrees off the camera's way, at 0.78 ten, and looking steeply down,
---as at 1.13, over twenty). Facing the model that bent way left the run cutting across the view and the model
---turning unevenly with the camera; facing the camera's way left it crabbing along. So while the right button
---steers, the keys run with auto-run instead (see M.key_state), which goes exactly the way it is given.
function M.runHeading(yaw, pitch)
    local h = M.headingFor(yaw);
    return math.atan2(math.max(math.cos(pitch or 0), 0.05) * math.sin(h), math.cos(h));
end

local function playerIndex()
    local idx = AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0);
    if not idx or idx == 0 then return nil; end
    return idx;
end

---camtrace: where XIHQ wrote the camera and where the game's code put it, from the character's head along its
---facing (ahead, left, up), the target and both lock flags; then every word of the game's camera object, +0x000 to
---+0x1FC (a float where it reads as one), to compare a camera the game keeps pulling with one it leaves alone.
function M.traceCameraObject(addr, cam, focal)
    local mm = AshitaCore:GetMemoryManager();
    local idx = playerIndex();
    local h = idx and mm:GetEntity():GetLocalPositionYaw(idx) or 0;
    local fx, fy = math.cos(h), -math.sin(h);   -- ahead (see M.headingFor)
    local function rel(p)
        local dx, dy = p.x - focal.x, p.y - focal.y;
        return dx * fx + dy * fy, -dx * fy + dy * fx, p.z - focal.z;
    end
    local wa, wl, wu = rel(O.wrote);
    local ga, gl, gu = rel(cam);
    local af = autoFollow();
    debug.log('camtrace camera: wrote ahead %+.2f left %+.2f up %+.2f; the game put it ahead %+.2f left %+.2f up %+.2f; '
        .. 'facing %.3f yaw %.3f; target %d, lock camera %d target %d, near %s lock nudge %+.3f',
        wa, wl, wu, ga, gl, gu, h, O.yaw, mm:GetTarget():GetTargetIndex(0) or 0, af:GetIsCameraLockedOn() or 0,
        bit.band(mm:GetTarget():GetLockedOnFlags() or 0, 1), O.near and ('%.2f'):format(O.near) or '-', O.lockNudge or 0);
    local words, line = {}, 0;
    for off = 0, 0x1FC, 4 do
        local v = ashita.memory.read_uint32(addr + off);
        local f = ashita.memory.read_float(addr + off);
        if v ~= 0 or f ~= 0 then
            local a = math.abs(f);
            words[#words + 1] = (a >= 1e-4 and a < 1e5) and ('%03X=%.4f'):format(off, f) or ('%03X=%08X'):format(off, v);
        end
        if #words >= 16 or (off == 0x1FC and #words > 0) then
            line = line + 1;
            debug.log('camtrace camera object %d: %s', line, table.concat(words, ' '));
            words = {};
        end
    end
end

local ACTOR_YAW_NEAR = { 0x048, 0x0E8, 0x620, 0x68C };
local ACTOR_YAW_FAR = { 0xA68, 0xA88, 0xB34 };
local ACTOR_YAW = { 0x048, 0x0E8, 0x620, 0x68C, 0xA68, 0xA88, 0xB34 };
M.ACTOR_YAW = ACTOR_YAW;

-- Where the model keeps the character's position (x, y): copies spread through it that every model has had
-- (found with /xihq facetest and the jump's search: they move with the character, as its position).
local ACTOR_POS = { { 0x034, 0x03C }, { 0x5C4, 0x5CC }, { 0x9C8, 0x9D0 } };
M.ACTOR_POS = ACTOR_POS;
-- The far end of the model, where the last facing copies are, holds the position too, but not always: in
-- game, after a while, a model held 0,0 there (a camtrace, 2026-12-06) while its other copies held it. Its
-- facing copies are written only while it holds the position.
local ACTOR_FAR = { 0xA74, 0xA7C };
M.ACTOR_FAR = ACTOR_FAR;

local function holds(read, actor, p, x, y)
    return math.abs(read(actor + p[1]) - x) < 2 and math.abs(read(actor + p[2]) - y) < 2;
end

---True when the pointer really is the character's model: it holds where the character stands (x, y within
---a couple of yalms, at each copy). Nothing else holds that, so other data (as while the game reloads the model
---after a gear change) is never written; a model's facing copies need not agree for it, as they don't while
---the game is turning it. Next to the origin the check means nothing, so it fails there.
function M.isModel(read, actor, x, y)
    if not actor or actor == 0 or not x or not y then return false; end
    if math.abs(x) < 1 and math.abs(y) < 1 then return false; end
    for _, p in ipairs(ACTOR_POS) do
        if not holds(read, actor, p, x, y) then return false; end
    end
    return true;
end

---The model's facing copies to write (offsets), for a pointer M.isModel took for the model: the far ones only
---while the far end holds the position as well.
function M.modelYaws(read, actor, x, y)
    if not holds(read, actor, ACTOR_FAR, x, y) then return ACTOR_YAW_NEAR; end
    return ACTOR_YAW;
end

-- Where the drawn model keeps its own yaw, if found.
local actorYaw = { off = nil, searched = false };

local function findActorYaw(actor, yaw)
    actorYaw.searched = true;
    if not actor or actor == 0 then return; end
    local found = {};
    for off = 0x684, 0x6B4, 4 do
        if math.abs(wrapAngle(ashita.memory.read_float(actor + off) - yaw)) < 0.002 then found[#found + 1] = off; end
    end
    if #found == 1 then actorYaw.off = found[1]; end
    debug.log('actor yaw for %.3f at: %s', yaw, #found > 0 and table.concat(found, ',') or 'none');
end

---With /xihq camfeel steer keys, the movement keys go to the game, which bends their run by the camera's pitch
---(M.runHeading): the character is faced along that bent run. With auto-run (the default) it runs straight.
function M.steerPitch() return (S and S.steer == 'keys') and O.pitch or nil; end

-- The game moves the character along the auto-run way set the frame before (a camtrace: each frame's move
-- went exactly where the camera looked a frame earlier), while a facing written shows at once. Faced along
-- the camera, in a quick turn the model looked up to 44 degrees off the way it was going for a frame or two,
-- and the game played its feet coming together before running on (a clip, 0.45 s, after a 180), though it
-- never stopped moving. So while steering runs it, the model faces the way it is being run this frame.
-- Retail: run sideways (A / D), the character snapped to each way. The keys' part of the facing (the run's angle off
-- the camera it was sent from) turns at FACE_RATE (radians a second); the mouse's part stays exact. A new steer,
-- after FACE_GAP without one, starts where it should face.
M.FACE_RATE, M.FACE_GAP = 3 * math.pi, 0.25;

---The camera yaw the character faces while the right button steers.
function M.steerFacing()
    local run = (L.steerRun or L.steerOwn) and L.runYawNow;
    local want = run and (L.runKeyNow or 0) or 0;
    local base = run and wrapAngle(run - want) or O.yaw;
    local t = M.sys.now();
    local f, dt = L.faceOff, t - (L.faceT or -math.huge);
    if f == nil or dt > M.FACE_GAP then
        f = want;
    else
        local d = wrapAngle(want - f);
        local step = M.FACE_RATE * dt;
        f = (math.abs(d) <= step) and want or wrapAngle(f + (d > 0 and step or -step));
    end
    L.faceOff, L.faceT = f, t;
    return wrapAngle(base + f);
end

---How the right button and S back up: 'hook' (S to the game with Shift, its turning held off by lib/facinghold
---as when locked on: it walks back, facing the way the camera looks), 'autorun' (runs straight back; also when the
---hook can't be made) or, to probe, 'game' (as 'hook' without it: the game turns the character round against the
---facing written). /xihq camfeel back; not saved.
M.backMode = 'hook';
M.hold = hold;

---The player's actor (the model), or nil.
local function playerActor()
    local idx = playerIndex();
    if not idx then return nil; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local a = ent.GetActorPointer and ent:GetActorPointer(idx) or 0;
    return a ~= 0 and a or nil;
end

---Turns the character to face where the camera looks (standing still: the game may turn it back). While the
---right button steers, the keys run it that way too (with auto-run: see M.key_state).
local function turnCharacter(yaw, when, pitch)
    local idx = playerIndex();
    if not idx then return; end
    local mm = AshitaCore:GetMemoryManager();
    local ent = mm:GetEntity();
    if not TURN_STATUS[ent:GetStatus(idx)] then return; end
    if bit.band(mm:GetTarget():GetLockedOnFlags(), 1) == 1 then return; end
    local h = pitch and M.runHeading(yaw, pitch) or M.headingFor(yaw);
    local was = ent:GetLocalPositionYaw(idx);
    local actor = ent.GetActorPointer and ent:GetActorPointer(idx) or 0;
    if not actorYaw.searched then findActorYaw(actor, was); end
    if debug.on and L.lastHeading and not L.logged['turn' .. when] then
        L.logged['turn' .. when] = true;
        debug.log('turn character (%s): yaw now %.3f, we wrote %.3f last; writing %.3f (%s)', when, was, L.lastHeading, h,
            math.abs(wrapAngle(was - L.lastHeading)) < 0.01 and 'kept' or 'the game put it back');
    end
    ent:SetLocalPositionYaw(idx, h);
    ent:SetLastPositionYaw(idx, h);
    ent:SetHeading(idx, h);
    -- The drawn model keeps its own copies of the facing (found with /xihq facetest: every one of these
    -- held the yaw, and changed with it, when the game turned the character). They are written only when
    -- the pointer is the model (M.isModel), so other data is never mistaken for them.
    if actor ~= 0 and M.isModel(ashita.memory.read_float, actor, ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx)) then
        local x, y = ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx);
        for _, off in ipairs(M.modelYaws(ashita.memory.read_float, actor, x, y)) do
            ashita.memory.write_float(actor + off, h);
        end
    elseif debug.on and actor ~= 0 and L.loggedActor ~= actor then
        L.loggedActor = actor;
        debug.log('turn character: actor 0x%X does not hold the position; model left alone', actor);
    end
    L.lastHeading = h;
end

---Backing up, for /xihq debug: the game turning the character away from the facing XIHQ wrote last (each frame:
---how far it gets between XIHQ's writes).
local function traceBacking(when)
    if not debug.on or not L.lastHeading then return; end
    local idx = playerIndex();
    if not idx then return; end
    local was = AshitaCore:GetMemoryManager():GetEntity():GetLocalPositionYaw(idx);
    local off = wrapAngle(was - L.lastHeading);
    if math.abs(off) > 0.005 then
        debug.log('backing up (%s): the game has the facing at %.3f, %+.3f off ours %.3f', when, was, off, L.lastHeading);
    end
    if M.backProbe then pcall(M.backProbe, when, idx); end
end

M.traceBacking = traceBacking;

local function characterHeading()
    local idx = playerIndex();
    if not idx then return nil; end
    return AshitaCore:GetMemoryManager():GetEntity():GetLocalPositionYaw(idx);
end

---The camera yaw behind the character (or, if it can't be read, the one free look began from).
function M.behindCharacter()
    local h = characterHeading();
    return h and M.yawBehind(h) or (L.free and L.free.runYaw) or O.yaw;
end

-- ---------------------------------------------------------------- free look (left button)
-- The game runs the character the way its camera faces. While the left button looks around, the movement
-- keys are kept from the game and the character is run with the game's auto-run instead, the way it was
-- going (L.free.runYaw is the camera yaw behind that way). Letting go eases the camera back behind the
-- character, then the keys go back to the game.

local EASE_TIME = 0.12;   -- seconds for the camera to come about two thirds of the way back

local DIK_A, DIK_S, DIK_D = 0x1E, 0x1F, 0x20;
local DIK_LSHIFT, DIK_RSHIFT = 0x2A, 0x36;
local DIK_CAM_UP, DIK_CAM_DOWN = 0x17, 0x25;   -- the game's camera up / down (I, K)
local DIK_CAM_LEFT, DIK_CAM_RIGHT = 0x24, 0x26;   -- and left / right (J, L)
local CAM_DEFAULT = { up = { DIK_CAM_UP }, down = { DIK_CAM_DOWN }, left = { DIK_CAM_LEFT }, right = { DIK_CAM_RIGHT } };

-- The game's camera keys as its own key settings have them (set by XIHQ: keys' native keys for Camera up / down /
-- left / right): { up = { dik }, down, left, right }. Moved there (to the arrows), J / L / I / K turned nothing.
M.cameraKeys = function () return CAM_DEFAULT; end

-- Whether any of a control's keys is held (only key codes 1-255 read; not a list: its default; empty: the game has
-- no key for it).
local function camHeld(p, list, default)
    if type(list) ~= 'table' then list = default; end
    for _, k in ipairs(list) do
        if type(k) == 'number' and k >= 1 and k <= 255 and k == math.floor(k) and p[k] >= 0x80 then return true; end
    end
    return false;
end

local function stopAutoRun(why)
    L.steerRun, L.runYawNow, L.runYawSent = nil, nil, nil;
    if not L.autoRun then return; end
    L.autoRun = false;
    if M.trace and M.sys.now() < M.trace then debug.log('steer auto-run off (%s)', why or 'free look'); end
    local af = autoFollow();
    af:SetIsAutoRunning(0);
    af:SetFollowDeltaX(0); af:SetFollowDeltaY(0); af:SetFollowDeltaZ(0);
end

---Ends free look. keepRun: the right button takes over a run free look started, and steers it on with the
---same auto-run (stopping it there played a frame of standing, then the game's auto-run start, a walk).
local function endFree(keepRun)
    L.free, L.easing = nil, nil;
    if not keepRun then stopAutoRun(); end
end
M.endFree = endFree;

local function autoRun(angle)
    local af = autoFollow();
    if not L.autoRun and af:GetIsAutoRunning() ~= 0 then return false; end   -- the player's own auto-run: leave it
    af:SetFollowDeltaX(math.cos(angle));
    af:SetFollowDeltaY(math.sin(angle));
    af:SetFollowDeltaZ(0);
    af:SetFollowDeltaW(1);
    af:SetIsAutoRunning(1);
    L.autoRun = true;
    return true;
end

-- ---------------------------------------------------------------- look on / off

---(at: where on the screen the press was, when the look begins later: put back there at the end)
local function begin(which, at)
    L.mouseX, L.mouseY = 0, 0;
    L.looking = which;
    local x, y = cursorPos();
    L.click = at or { x, y };
    local cx, cy, reach = M.sys.centre(x, y);
    L.centre, L.reach = { cx, cy }, reach;
    L.last, L.warpFrom, L.snap, L.absolute, L.snaps, L.prev = { x, y }, nil, nil, nil, nil, nil;
    L.logged = {};
    L.began = M.sys.now();
    L.at = L.began;
    tryAgain(true);
    padDone();
    hideCursor();
    -- Start from the middle, so the cursor has room every way.
    if dist2(x, y, L.centre) > 4 then recentre(x, y); end
    local addr = cameraAddr();
    if addr and not O.active then takeOver(addr); end
    if which == 'lmb' and S.lmb_free and not L.free then
        L.free = { runYaw = O.yaw };
    end
    if L.free then L.free.waiting = nil; end
    L.easing, L.lockHeld = nil, nil;
    debug.log('look on (%s) at %d,%d (pressed at %d,%d); centre %d,%d reach %d; moving the cursor with %s', which, x, y,
        L.click[1], L.click[2], cx, cy, reach, M.sys.move[W.method] and M.sys.move[W.method].name or 'nothing');
end

-- Save a fraction for the next frame only. Keep the remainder in pixels
-- and drain it on reversal or release so short drags keep their full travel.
function M.mouseStep(dx, dy, dt)
    local px, py = L.mouseX or 0, L.mouseY or 0;
    local share = S.mouse_smooth and dt > 0 and math.min(0.42, 0.007 / dt) or 0;
    if dx * px + dy * py < 0 then share = 0; end
    L.mouseX, L.mouseY = dx * share, dy * share;
    local rad = S.sensitivity * math.pi / 180;
    O.yaw = wrapAngle(O.yaw - (dx + px - L.mouseX) * rad * (S.invert_x and -1 or 1));
    O.pitch = clampPitch(O.pitch + (dy + py - L.mouseY) * rad * (S.invert_y and -1 or 1));
end

local function stop(why)
    if not L.looking then return; end
    debug.log('look off (%s)', why);
    if O.active and (L.mouseX ~= 0 or L.mouseY ~= 0)
        and (why == 'l button up' or why == 'r button up' or why == 'no button held') then
        M.mouseStep(0, 0, 0);
    end
    L.mouseX, L.mouseY = 0, 0;
    local was = L.looking;
    L.looking = nil;
    -- back where the press began, before it shows (it never seems to have moved)
    if L.click then putBack(L.click[1], L.click[2]); end
    -- XIHQ's own cursor back after it: the last hiding step is the cursor module's, Windows' never shows between
    -- (shown here and hidden again at the next frame, it flashed on every release: a tester, 2026-12-09)
    local okC, cur = pcall(require, 'modules.ui.cursor');
    local okT, take = false, false;
    if why ~= 'unload' and okC and type(cur) == 'table' and cur.takeLookStep then okT, take = pcall(cur.takeLookStep); end
    showCursor((okT and take) and -1 or 0);
    -- a button let go where its release never came here: its release is no longer to keep from the game
    if not held(VK_LBUTTON) then L.hiddenDown.l = nil; end
    if not held(VK_RBUTTON) then L.hiddenDown.r = nil; end
    L.click, L.last, L.warpFrom, L.snap, L.absolute, L.snaps, L.prev = nil, nil, nil, nil, nil, nil, nil;
    if was == 'lmb' and M.lockView.on then
        -- locked on: the camera stays where the left button left it until the character moves (M.update), then
        -- the lock's framing comes back; the lock itself stays on
        endFree();
        local x, y = playerXY();
        L.lockHeld = { at = x and { x = x, y = y } or nil };
    elseif L.free then
        if not S.ease_back then
            endFree();
        elseif L.autoRun then
            -- Let go while running: the camera comes back behind the character.
            L.easing = M.behindCharacter();
        else
            -- Let go standing still: the camera stays, until the character moves (keys, turning, auto-run, a
            -- jump, or being moved).
            L.free.waiting = true;
            local x, y = playerXY();
            L.free.at = x and { x = x, y = y } or nil;
        end
    end
end
M.stop = stop;

-- ---------------------------------------------------------------- events

-- Each button's release goes where its press went: a press hidden from the game has its release hidden too.
L.hiddenDown = {};

local function buttonUp(e, which)
    if L.hiddenDown[which] then
        L.hiddenDown[which] = nil;
        e.blocked = true;
    end
    if L.looking and not held(VK_LBUTTON) and not held(VK_RBUTTON) then stop(which .. ' button up'); end
end

-- A plain left click on the world, before it goes to the game: true when XIHQ used it (set by XIHQ).
M.onClick = function () return false; end
-- Set by XIHQ: true while a left click on nobody is kept from the game (XIHQ's targeting on): the game takes it
-- as Enter and opens its command menu, which XIHQ never shows (modules/ui/cmdmenu).
M.keepClick = function () return false; end
-- A plain right click on the world (a press that never turned the camera), at the client point it was pressed
-- (set by XIHQ). Its press and release stay kept from the game, as for any right drag.
M.onRightClick = function () return false; end
local RCLICK_TIME = 0.4;   -- seconds: a longer press is a look, even if it barely moved

---mouse: window mouse messages.
function M.mouse(e)
    if not on() then return; end
    local msg = e.message;
    if msg == WM_RBUTTONDBLCLK then msg = WM_RBUTTONDOWN; end   -- (a double click's second press: a press)

    -- A click XIHQ held back and has now sent: let it through to the game.
    if L.replay > 0 and (msg == WM_LBUTTONDOWN or msg == WM_LBUTTONUP) then
        L.replay = L.replay - 1;
        return;
    end

    if msg == WM_RBUTTONDOWN then
        if L.looking then                       -- already turning (left drag): this press is ours
            L.hiddenDown.r = true; e.blocked = true;
            -- Both buttons are the right button's look, running forward: steered by the view. Free look (the
            -- left button's) kept the run its own way and the camera apart from it (a camtrace, 2026-12-14).
            if L.looking == 'lmb' and S.rmb then
                L.looking = 'rmb';
                if L.free then endFree(true); end
                debug.log('look: both buttons (steering)');
            end
            return;
        end
        if not S.rmb then return; end
        local ok, why = canLook();
        if not ok then debug.log('right button: no look (%s)', why); return; end
        L.pending = nil;
        begin('rmb');
        L.rclick = { x = e.x, y = e.y, t = M.sys.now(), moved = 0 };
        if S.block_game then L.hiddenDown.r = true; e.blocked = true; end
    elseif msg == WM_RBUTTONUP then
        local rc = L.rclick;
        L.rclick = nil;
        -- the left button still held: its own look again (free look, where that is on)
        if L.looking == 'rmb' and held(VK_LBUTTON) then
            L.looking = 'lmb';
            if S.lmb_free and not L.free then L.free = { runYaw = O.yaw }; end
            debug.log('look: left button only again');
        end
        buttonUp(e, 'r');
        if rc and rc.moved < S.drag_px and M.sys.now() - rc.t < RCLICK_TIME then
            local ok, err = pcall(M.onRightClick, rc.x, rc.y);
            if not ok then debug.log('right click: %s', tostring(err)); end
        end
    elseif msg == WM_LBUTTONDOWN then
        if L.looking then                       -- already turning (right button): this press is ours
            L.hiddenDown.l = true; e.blocked = true;
            return;
        end
        -- A left press over the world is held back until it is clear whether it is a click (targeting)
        -- or a drag (turning the camera): released without moving, it is given to the game then.
        if S.lmb and canLook() then
            L.pending = { e.x, e.y, at = { cursorPos() } };
            e.blocked = true;
        end
    elseif msg == WM_LBUTTONUP then
        if L.pending then
            local x, y = L.pending[1], L.pending[2];
            L.pending = nil;
            e.blocked = true;
            -- XIHQ's own targeting first: a click on someone targets them without waiting on the game.
            local okClick, taken = pcall(M.onClick, x, y);
            if okClick and taken then return; end
            local okKeep, keep = pcall(M.keepClick);
            if okKeep and keep then
                debug.log('left click at %d,%d on nobody: kept from the game (its command menu)', x, y);
                return;
            end
            L.replay = 2;
            M.sys.postClick(x, y);
            debug.log('left click at %d,%d given to the game', x, y);
            return;
        end
        buttonUp(e, 'l');
    elseif msg == WM_MOUSEMOVE then
        if L.looking then
            e.blocked = true;
        elseif L.pending then
            -- A left click becomes a camera drag once it moves a little; a plain click stays a click.
            local dx, dy = e.x - L.pending[1], e.y - L.pending[2];
            if dx * dx + dy * dy >= S.drag_px * S.drag_px then
                local at = L.pending.at;   -- (the look begins here, the drag already under way: put back where pressed)
                L.pending = nil;
                L.hiddenDown.l = true;   -- its press never reached the game; nor will its release
                begin('lmb', at);
                e.blocked = true;
            end
        end
    elseif msg == WM_MOUSEWHEEL and S.wheel_zoom then
        local delta = tonumber(e.delta) or 0;
        if delta == 0 or not canLook() then return; end
        local addr = cameraAddr();
        padDone();
        if not O.active then takeOver(addr); end
        local steps = delta / 120;
        if math.abs(steps) < 0.01 then steps = delta > 0 and 1 or -1; end
        O.dist = math.max(S.zoom_min, math.min(S.zoom_max, O.dist * (1 - 0.12 * steps)));
        S.selected_zoom = O.dist;
        e.blocked = true;
    end
end

local function now() return M.sys.now(); end
local RESUME_EASE = 0.5;   -- seconds the camera takes to come back to its angle after a cutscene
local GRACE = 1.0;   -- seconds after looking or strafing ends (see M.update)

-- Keyboard turning (the key editor's Turn left / Turn right): radians a second, positive turns right.
M.turnInput = function () return 0; end
-- True while XIHQ holds the game's strafe (Shift) for a key (set by XIHQ).
M.strafing = function () return false; end

---True while a look owns the Windows cursor (hidden from the press, shown again with the count at 0 on release).
function M.lookActive()
    return L.looking ~= nil;
end

---True while a left press over the world is held back from the game (a click or a look: not known until it moves or
---is let go).
function M.pressPending()
    return on() and L.pending ~= nil and held(VK_LBUTTON);
end

---True while a right press may still be a click (M.onRightClick): until it moves drag_px or is held RCLICK_TIME,
---it neither turns the camera nor the character (turning the character on the press swung it to the camera's
---way before an NPC was even talked to).
function M.rightPending()
    local rc = L.rclick;
    if not rc or rc.live then return false; end
    if rc.moved >= S.drag_px or M.sys.now() - rc.t >= RCLICK_TIME or held(VK_LBUTTON) then
        rc.live = true;
        return false;
    end
    return true;
end

---True while the right button steers (the key editor makes Turn strafe then, as in WoW).
function M.steering()
    return on() and L.looking ~= nil and S.rmb and held(VK_RBUTTON) and not M.rightPending();
end

---/xihq camtrace while the right button steers: per frame, how fast and which way the character really
---moved (from its position), the facing the game had, and the facing XIHQ wrote. A slide shows as the
---movement's heading off the facing; lost distance as the speed dropping while turning.
local function traceSteer(phase, dt)
    if not (M.trace and M.sys.now() < M.trace) then return; end   -- steering or not: a stop may come from it ending
    local idx = playerIndex();
    if not idx then return; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local x, y = ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx);
    local game = ent:GetLocalPositionYaw(idx);
    local p = L.tracePos;
    local moved, speed, dir = 0, 0, nil;
    if p and dt and dt > 0 then
        local dx, dy = x - p.x, y - p.y;
        moved = math.sqrt(dx * dx + dy * dy);
        speed = moved / dt;
        if moved > 1e-4 then dir = math.atan2(-dy, dx); end   -- as a heading: h faces (cos h, -sin h)
    end
    L.tracePos = { x = x, y = y };
    local okX, errX = pcall(function ()
        -- what the game keeps about the move (none of it written by XIHQ)
        local af = autoFollow();
        debug.log('steer move: move %.3f,%.3f delta %.4f,%.4f deltaYaw %.4f heading %.3f speed %.2f/%.2f status %s; auto-run %d (%.3f,%.3f) ours %s; steering %s',
            ent:GetMoveX(idx), ent:GetMoveY(idx), ent:GetMoveDeltaX(idx), ent:GetMoveDeltaY(idx), ent:GetMoveDeltaYaw(idx),
            ent:GetHeading(idx), ent:GetMovementSpeed(idx), ent:GetMovementSpeed2(idx), tostring(ent:GetStatus(idx)),
            af:GetIsAutoRunning(), af:GetFollowDeltaX(), af:GetFollowDeltaY(), tostring(L.autoRun), tostring(M.steering()));
        -- the motion the model plays: its name at model+0x7D8 ('idl ', 'jmp ', found by jumptest players), and the
        -- words after it, to see what a quick turn plays while the character runs on
        local actor = ent.GetActorPointer and ent:GetActorPointer(idx) or 0;
        if actor ~= 0 and M.isModel(ashita.memory.read_float, actor, x, y) then
            local ru = ashita.memory.read_uint32;
            local v = ru(actor + 0x7D8);
            local name = {};
            for i = 0, 3 do
                local c = bit.band(bit.rshift(v, i * 8), 0xFF);
                name[#name + 1] = (c >= 0x20 and c <= 0x7E) and string.char(c) or '.';
            end
            debug.log("steer motion: '%s' %08X %08X %08X %08X%s", table.concat(name), ru(actor + 0x7DC), ru(actor + 0x7E0),
                ru(actor + 0x7E4), ru(actor + 0x8B4),
                L.runHeldFrom and (' (run held at %.3f from %.3f)'):format(L.runPlay or 0, L.runHeldFrom) or '');
            L.runHeldFrom = nil;
        elseif actor ~= 0 and L.tracedActor ~= actor then
            -- not known as the model: where it holds the character's x and y (read only), once a pointer
            L.tracedActor = actor;
            local rf = ashita.memory.read_float;
            local xs, ys = {}, {};
            for off = 0, 0xBFC, 4 do
                local v = rf(actor + off);
                if math.abs(v - x) < 0.5 then xs[#xs + 1] = ('%X'):format(off); end
                if math.abs(v - y) < 0.5 then ys[#ys + 1] = ('%X'):format(off); end
            end
            local at = {};
            for _, p in ipairs(ACTOR_POS) do at[#at + 1] = ('%.3f,%.3f'):format(rf(actor + p[1]), rf(actor + p[2])); end
            debug.log('steer model: actor 0x%X at %.3f,%.3f holds %s (far %.3f,%.3f); x at [%s] y at [%s]',
                actor, x, y, table.concat(at, ' / '), rf(actor + ACTOR_FAR[1]), rf(actor + ACTOR_FAR[2]),
                table.concat(xs, ','), table.concat(ys, ','));
        end
    end);
    if not okX then debug.log('steer extras: %s', tostring(errX)); end
    -- Where the game's camera looks (its look-at point) against where the character stands, along the way it
    -- faces (+ ahead) and across it (+ left): a look-at that trails the character would stall the view after a turn.
    local addr = cameraAddr();
    if addr then
        local _, focal = readCamera(addr);
        local fx, fy = focal.x - x, focal.y - y;
        local c, sn = math.cos(game), -math.sin(game);
        debug.log('steer focus: ahead %+.3f left %+.3f height %.3f', fx * c + fy * sn, -fx * sn + fy * c,
            focal.z - (ent.GetLocalPositionZ and ent:GetLocalPositionZ(idx) or 0));
    end
    debug.log('steer %s: dt %.3f moved %.3f speed %.2f dir %s game facing %.3f wrote %s yaw %.3f off %s',
        phase, dt or 0, moved, speed, dir and ('%.3f'):format(dir) or '-', game,
        L.lastHeading and ('%.3f'):format(L.lastHeading) or '-', O.yaw,
        dir and ('%+.3f'):format(wrapAngle(dir - game)) or '-');
end
M.traceSteer = traceSteer;

-- /xihq debug: how fast the character really moves (from its position), every half second while it moves, and
-- who runs it then, so a run on the right button can be set beside one on the keys (stairs, slopes, turns).
local SPEED_EVERY = 0.5;

local function traceSpeed()
    if not debug.on then L.speed = nil; return; end
    local idx = playerIndex();
    if not idx then L.speed = nil; return; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local t = M.sys.now();
    local x, y, z = ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx), -ent:GetLocalPositionZ(idx);
    local s = L.speed;
    if not s or t - s.t > 2 then L.speed = { t = t, x = x, y = y, z = z }; return; end
    local dt = t - s.t;
    if dt < SPEED_EVERY then return; end
    L.speed = { t = t, x = x, y = y, z = z };
    local level = math.sqrt((x - s.x) ^ 2 + (y - s.y) ^ 2) / dt;
    local up = (z - s.z) / dt;
    if level < 0.2 and math.abs(up) < 0.2 then return; end   -- standing
    local who = (L.steerRun and 'right button, auto-run') or (L.steerOwn and "right button, the player's auto-run")
        or (L.free and L.autoRun and 'left look, auto-run')
        or (L.autoRun and 'auto-run') or (M.steering() and 'right button, the keys to the game')
        or (L.padTurning and 'pad, the camera by XIHQ') or 'the game (keys, pad)';
    local play = '-';
    local actor = ent.GetActorPointer and ent:GetActorPointer(idx) or 0;
    if actor ~= 0 and M.isModel(ashita.memory.read_float, actor, x, y) then
        play = ('%.2f'):format(ashita.memory.read_float(actor + 0x7DC));
    end
    debug.log('speed: %.2f a second level, %+.2f up (%s); the game: speed %.2f, auto-run %d, run playback %s',
        level, up, who, ent:GetMovementSpeed(idx), autoFollow():GetIsAutoRunning(), play);
end
M.traceSpeed = traceSpeed;

-- Auto-run's run playback (model+0x7DC, beside the motion's name at +0x7D8) eases from its own last value, and
-- the game swaps the run for a walk where it drops below about 0.52 (and back where it rises past it): in a quick
-- turn it fell from 0.80 and the feet came together. While steering runs the character with auto-run, it is held
-- at the most it reached in this run (0.80 at a full run, as the game's key run plays it), before the game's
-- update and before the frame is drawn, so a turn never slows it.
local RUN_MOTION = 0x206E7572;   -- 'run ' as the model keeps it
M.RUN_MOTION = RUN_MOTION;

---The motion the character's model plays (its name as a number, as model+0x7D8 keeps it), or nil if unknown.
function M.motionName()
    local idx = playerIndex();
    if not idx then return nil; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local actor = ent.GetActorPointer and ent:GetActorPointer(idx) or 0;
    if actor == 0 or not M.isModel(ashita.memory.read_float, actor, ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx)) then return nil; end
    return ashita.memory.read_uint32(actor + 0x7D8);
end

-- Auto-run started from standing begins as a walk (playback from 0.07) and takes over a second to reach a full
-- run; the game's own forward key starts at a full run at once (a camtrace: 'idl ', then 'run ' at 0.80 the next
-- frame). So steering from standing, forward alone, the key goes to the game until the model runs, then auto-run
-- takes the run on (a handover from the key's run keeps its playback). Not for long: a run that never comes
-- (as where the game walks) is left to auto-run after KEY_START seconds.
local KEY_START = 0.3;

local function startByKey(fwd, side)
    if L.autoRun or fwd ~= 1 or side ~= 0 then L.keyStart = nil; return false; end
    local name = M.motionName();
    if not name or name == RUN_MOTION then L.keyStart = nil; return false; end
    L.keyStart = L.keyStart or M.sys.now();
    if M.sys.now() - L.keyStart < KEY_START then return true; end
    L.keyStart = nil;
    return false;
end

function M.holdRun()
    if not ((L.steerRun or (L.steerOwn and M.steering())) and S and S.steer ~= 'keys') then L.runPlay = nil; return; end
    local idx = playerIndex();
    if not idx then return; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local actor = ent.GetActorPointer and ent:GetActorPointer(idx) or 0;
    if actor == 0 or not M.isModel(ashita.memory.read_float, actor, ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx)) then return; end
    if ashita.memory.read_uint32(actor + 0x7D8) ~= RUN_MOTION then return; end
    local v = ashita.memory.read_float(actor + 0x7DC);
    if not (v == v and v > 0 and v < 2) then return; end
    if not L.runPlay or v > L.runPlay then L.runPlay = v;
    elseif v < L.runPlay then
        ashita.memory.write_float(actor + 0x7DC, L.runPlay);
        L.runHeldFrom = v;
    end
end

---Just before a frame is drawn: while the right button steers, the character faces where the camera looks,
---whatever the game's movement did to it since (strafing, it turns the model toward where it runs).
function M.holdFacing()
    if S and S.turn_char and O.active and M.steering() then
        if M.trace and M.sys.now() < M.trace then
            local idx = playerIndex();
            if idx then
                debug.log('steer begin: game facing %.3f (wrote %s at present)',
                    AshitaCore:GetMemoryManager():GetEntity():GetLocalPositionYaw(idx),
                    L.lastHeading and ('%.3f'):format(L.lastHeading) or '-');
            end
        end
        if L.backing then traceBacking('begin'); end
        turnCharacter(M.steerFacing(), 'begin', M.steerPitch());
    end
    M.holdRun();
end

---Turns the character, and the camera with it, by d radians (negative turns right).
local function keyTurn(d)
    local addr = cameraAddr();
    if not addr or gameNeedsCamera() then return; end
    padDone();
    if L.free then
        -- Looking around with the left button: the character turns, the camera stays where it looks. The look over,
        -- turning is moving: the camera comes back behind the character (as a run brings it), turning with it.
        L.free.runYaw = wrapAngle(L.free.runYaw + d);
        if not L.looking and not M.lockView.on then
            if L.free.waiting then
                L.free.waiting = nil;
                L.easing = L.free.runYaw;
                debug.log('turning after a look: the camera comes back behind');
            elseif L.easing then
                L.easing = L.free.runYaw;
                O.yaw = wrapAngle(O.yaw + d);
            end
        end
        if not L.autoRun then turnCharacter(L.free.runYaw, 'keys'); end
        return;
    end
    if not O.active then takeOver(addr); end
    O.yaw = wrapAngle(O.yaw + d);
    if L.easing then L.easing = wrapAngle(L.easing + d); end
    local h = characterHeading();
    turnCharacter(h and wrapAngle(M.yawBehind(h) + d) or O.yaw, 'keys');
end

-- How far the character may be moved after a look, standing (a nudge, a slope), before that is moving.
local MOVED_AFTER_LOOK = 0.1;

---True when the character moves after a look let go standing still (at: where it stood then), other than by the
---movement keys (M.key_state sees those): the game's auto-run, a jump, being moved.
local function movedSinceLook(at)
    local okR, running = pcall(function () return autoFollow():GetIsAutoRunning() ~= 0; end);
    if okR and running and not L.autoRun then return true; end
    if bodyLift() ~= 0 then return true; end
    local x, y = playerXY();
    return at ~= nil and x ~= nil and (x - at.x) ^ 2 + (y - at.y) ^ 2 > MOVED_AFTER_LOOK * MOVED_AFTER_LOOK;
end

---The right stick turns XIHQ's camera this frame (dt seconds), as the mouse does: true when it did.
function M.padTurn(dt)
    if not dt or dt <= 0 or not M.padTakes() then return false; end
    local _, ax = pad().state();
    ax = type(ax) == 'table' and ax or {};
    local x, y = M.stickCurve(ax.rx, M.padHold == true and 0 or ax.ry);   -- (LB held: up / down zooms)
    if x == 0 and y == 0 then return false; end
    local addr = cameraAddr();
    L.pad, L.resume, L.resumeEase, L.easing = nil, nil, nil, nil;
    if L.free then endFree(); end
    if not O.active then takeOver(addr); end
    local sx, sy, ix, iy = M.padFeel();
    O.yaw = wrapAngle(O.yaw - x * math.rad(sx) * dt * ix);
    O.pitch = clampPitch(O.pitch + y * math.rad(sy) * dt * iy);
    return true;
end

-- The user: the right stick didn't steer auto-run in controller mode. While the player's auto-run is on (the pad's
-- auto-run, the Auto-run key), the right stick turning the camera steers it as the right button does with the mouse:
-- the run where the camera looks, the character faced along it. XIHQ's camera turned by the stick (padTurn), or the
-- game's own turned by it (XIHQ's camera off): followed while the stick is out and a moment after, as the game's
-- camera comes round. Standing, the stick only turns the camera.
M.PAD_STEER_AFTER = 0.3;

---Each frame, after padTurn (turned: it turned XIHQ's camera this frame): true when it steered the run.
function M.padSteersRun(turned)
    local P = pad();
    local af = autoFollow();
    if not (P and P.on == true and P.context == 'field') or (P.vcursor and P.vcursor.on) or L.looking
        or L.autoRun or af:GetIsAutoRunning() == 0 or af:GetIsCameraLockedOn() ~= 0 then
        L.padSteerUntil = nil;
        return false;
    end
    local yaw;
    if turned then
        yaw = O.yaw;
    elseif not M.padTakes() then
        -- the stick went to the game's camera: its look, while the stick is out and a moment after
        local okS, _, ax = pcall(P.state);
        ax = (okS and type(ax) == 'table') and ax or {};
        local x, y = M.stickCurve(ax.rx, ax.ry);
        local t = M.sys.now();
        if x ~= 0 or y ~= 0 then L.padSteerUntil = t + M.PAD_STEER_AFTER; end
        if not L.padSteerUntil or t > L.padSteerUntil then L.padSteerUntil = nil; return false; end
        local addr = cameraAddr();
        if not addr then return false; end
        local cam, focal = readCamera(addr);
        yaw = orbit.angles(cam, focal);
        if yaw ~= yaw then return false; end
    else
        return false;
    end
    local a = yaw + math.pi;
    af:SetFollowDeltaX(math.cos(a)); af:SetFollowDeltaY(math.sin(a));
    if S and S.turn_char then turnCharacter(yaw, 'pad'); end
    return true;
end

---d3d_present: turns the camera by how far the mouse moved since last frame, and holds it.
function M.update()
    local okB, errB = pcall(buttons.frame);   -- releases the game never saw
    if not okB then debug.log('buttons: %s', tostring(errB)); end
    -- the window gone to the background (Alt-Tab, the Win key) with a button still down: the look ends there
    if L.looking and buttons.front == false then stop('window in the background'); end
    if on() then reach.set(S.zoom_max + 1); end   -- follows the Farthest zoom slider
    -- the patches as they should be, once a second (a server logout and relogin changed something under them:
    -- the game eased the camera in to the head until XIHQ was reloaded; see reach.check)
    local tc = now();
    if on() and (not L.patchCheck or tc - L.patchCheck >= 1) then
        L.patchCheck = tc;
        pcall(reach.check); pcall(push.check);
    end
    local t = now();
    local dt = L.lastT and math.min(math.max(t - L.lastT, 0), 0.1) or 0;
    L.lastT = t;
    follow(dt, O.active and O.yaw or nil);
    -- /xihq camturn (tests): the view swung as a mouse look swings it, a share each frame
    if L.turnBy and O.active then
        local tb = L.turnBy;
        local step, up = tb.rate * dt, (tb.upRate or 0) * dt;
        if math.abs(step) >= math.abs(tb.left) then step = tb.left; end
        if math.abs(up) >= math.abs(tb.upLeft or 0) then up = tb.upLeft or 0; end
        tb.left, tb.upLeft = tb.left - step, (tb.upLeft or 0) - up;
        O.yaw = wrapAngle(O.yaw + step);
        O.pitch = clampPitch(O.pitch + up);   -- (+ up: the camera higher, looking down)
        if math.abs(tb.left) < 1e-9 and math.abs(tb.upLeft) < 1e-9 then L.turnBy = nil; end
    end
    -- locked on, a left look let go: held where it was left until the character moves (keys, turning, auto-run, a
    -- jump, being moved) or the lock ends
    if L.lockHeld and (not M.lockView.on or L.moveKeys or M.turnInput() ~= 0 or movedSinceLook(L.lockHeld.at)) then
        L.lockHeld = nil;
        debug.log('locked on: moving, the lock frames the view again');
    end
    M.lockFrame(dt);
    traceSteer('present', dt);
    pcall(M.padStopsAutoRun);
    local okS, errS = pcall(traceSpeed);
    if not okS and not L.speedErr then L.speedErr = true; debug.log('speed: %s', tostring(errS)); end

    if L.looking then
        -- A button let go where we didn't see it (another window, a blocked message): stop.
        if not (held(VK_RBUTTON) or held(VK_LBUTTON)) then stop('no button held');
        else
            local dx, dy = motion();
            if L.rclick then L.rclick.moved = L.rclick.moved + math.sqrt(dx * dx + dy * dy); end
            if M.rightPending() then dx, dy = 0, 0; end   -- maybe a click: the camera stays
            local addr = cameraAddr();
            if not addr then stop('camera gone'); release('camera gone'); return; end
            if not O.active then takeOver(addr); end

            if debug.on and (dx ~= 0 or dy ~= 0) then
                local cam, focal = readView(addr);
                local gy, gp, gd = orbit.angles(cam, focal);
                debug.log('frame: mouse %+d,%+d held yaw %.3f pitch %.3f dist %.2f near %s; game now %.3f %.3f %.2f%s',
                    dx, dy, O.yaw, O.pitch, O.dist, O.near and ('%.2f'):format(O.near) or '-', gy, gp, gd,
                    L.free and ' (free look)' or '');
            end

            M.mouseStep(dx, dy, dt);

            -- The right button steers: the character goes where the camera looks.
            if M.steering() then
                if L.free then endFree(S.turn_char and S.steer ~= 'keys'); end
                if S.turn_char then turnCharacter(M.steerFacing(), 'present', M.steerPitch()); end
                M.holdRun();
            end
        end
    elseif M.lockView.on then
        -- locked on: the lock brings the camera round (M.lockFrame), and the game moves the character round the target
        if L.free then endFree(); end
    elseif L.free and L.free.waiting and movedSinceLook(L.free.at) then
        L.free.waiting = nil;
        L.free.runYaw = M.behindCharacter();
        L.easing = L.free.runYaw;
        debug.log('moving after a look: the camera comes back behind');
    elseif L.easing then
        local diff = orbit.angleDiff(L.easing, O.yaw);
        if math.abs(diff) < 0.003 then
            O.yaw = L.easing;
            endFree();
        else
            O.yaw = wrapAngle(O.yaw + diff * (1 - math.exp(-dt / EASE_TIME)));
        end
    end
    -- the pad's right stick (not while the mouse turns it)
    L.padTurning = (not L.looking and M.padTurn(dt)) or nil;
    local okP, errP = pcall(M.padSteersRun, L.padTurning);
    if not okP and not L.padSteerErr then L.padSteerErr = true; debug.log('pad steer: %s', tostring(errP)); end
    -- the mouse turning the camera always wins over Turn left / Turn right (they strafe meanwhile)
    local rate = (on() and not M.steering()) and M.turnInput() or 0;
    if rate ~= 0 and dt > 0 then keyTurn(-rate * dt); end
    -- (after a lift, back out to where the game lifted it without waiting for the view to change: the step in was a guess)
    local lifting = O.liftT and t - O.liftT < 0.3;   -- (still being lifted in: no growing back meanwhile)
    if O.near and t - (O.pulledAt or 0) >= NEAR_HOLD and not lifting
        and ((O.liftCap and O.near < O.liftCap.at) or M.viewChanged()) then
        O.growSpeed = M.native and math.min((O.growSpeed or 0) + NATIVE_ACCEL * dt, NATIVE_SPEED)
            or math.min((O.growSpeed or 0) + NEAR_ACCEL * dt, NEAR_SPEED);
        -- near where a wall last held it, slowly: the game reports a wall only once the camera is in it (a frame
        -- late), so the camera should be only a little way past where it was held by then
        if O.wallAt and O.near < O.wallAt + WALL_NEAR then O.growSpeed = math.min(O.growSpeed, WALL_SPEED); end
        O.near = O.near + O.growSpeed * dt;
        local cap = O.liftCap;
        if cap then
            local px, py = playerXY();
            local moved = (px and cap.x) and math.sqrt((px - cap.x) ^ 2 + (py - cap.y) ^ 2) or math.huge;
            if O.pitch > cap.pitch + LIFT_VIEW or math.abs(orbit.angleDiff(O.yaw, cap.yaw)) > LIFT_VIEW or moved > LIFT_MOVE then
                O.liftCap = nil;
            elseif O.near > cap.at then
                O.near, O.growSpeed = math.max(cap.at, NEAR_MIN), 0;
            end
        end
        if O.near and O.near >= O.dist then O.near, O.growSpeed = nil, 0; end
    end
    -- back from an event (or first person, lock-on): the camera is XIHQ's again at once, at the zoom it had
    if L.resume and not O.active and not L.looking and not L.pad and on() then
        local addr = cameraAddr();
        local okNeed, why = pcall(gameNeedsCamera);
        -- after a zone, in the world again for ZONE_SETTLE first (the game puts its camera behind the character)
        local ready = not L.resume.zone or (okNeed and not why and playerXY() ~= nil);
        if L.resume.zone then
            if not ready then L.resume.inSince = nil; else L.resume.inSince = L.resume.inSince or t; end
            ready = ready and t - L.resume.inSince >= ZONE_SETTLE;
        end
        if addr and okNeed and not why and ready then
            takeOver(addr);
            local dist = math.max(S.zoom_min, math.min(S.zoom_max, L.resume.dist or O.dist));
            if L.resume.zone then
                -- after a zone: behind the character, at the zoom and angle from before (the game's camera may be
                -- anywhere yet)
                O.yaw, O.pitch, O.dist = M.behindCharacter(), clampPitch(L.resume.pitch or O.pitch), dist;
            elseif L.resume.yaw then
                -- after a cutscene: eased back from where the game left it to the angle and zoom from before
                L.resumeEase = { t0 = t, yaw = O.yaw, pitch = O.pitch, dist = O.dist,
                    toYaw = L.resume.yaw, toPitch = clampPitch(L.resume.pitch), toDist = dist };
            else
                O.dist = dist;
            end
            L.resume = nil;
            debug.log('camera taken back after the game had it, at %.2f (yaw %.3f pitch %.3f)', O.dist, O.yaw, O.pitch);
        end
    end
    -- a camera height set: it is XIHQ's camera that has it, so it is held from the start, not only once turned
    if heightOff() ~= 0 and not O.active and not L.resume and not L.looking and not L.pad and on() then
        local addr = cameraAddr();
        local okNeed, why = pcall(gameNeedsCamera);
        if addr and okNeed and not why then
            takeOver(addr);
            debug.log('camera held for its height setting (%+.2f)', heightOff());
        end
    end
    if L.resumeEase then
        local e = L.resumeEase;
        if L.looking or not O.active then
            L.resumeEase = nil;   -- the mouse takes it from here (or the game has it again)
        else
            local k = math.min((t - e.t0) / RESUME_EASE, 1);
            k = k * k * (3 - 2 * k);
            O.yaw = wrapAngle(e.yaw + orbit.angleDiff(e.toYaw, e.yaw) * k);
            O.pitch = e.pitch + (e.toPitch - e.pitch) * k;
            O.dist = e.dist + (e.toDist - e.dist) * k;
            if k >= 1 then L.resumeEase = nil; end
        end
    end
    -- After the mouse turned the camera or XIHQ strafed, the game may swing its camera (behind the character)
    -- for a moment: for GRACE seconds that is neither a turn to keep nor a reason to give the camera back.
    -- So may its camera lock (Shift): it outlasts the key by a frame or so.
    local okLock, locked = pcall(function () return autoFollow():GetIsCameraLocked() ~= 0; end);
    if L.looking or L.padTurning or M.strafing() or (okLock and locked) then L.graceUntil = t + GRACE; end
    -- (and in a dialogue XIHQ keeps, the event camera's swing is not a turn to keep either)
    O.adopt = not L.looking and not L.easing and not L.resumeEase and not (L.graceUntil and t < L.graceUntil)
        and not gamestate.event() and not M.lockView.on;   -- (locked on, the game's camera swings to the target)
    apply('present');
end

---key_state: both buttons run forward; during free look the movement keys run with auto-run instead.
function M.key_state(e)
    if not e.data_raw or not S then return; end
    local p = ffi.cast('uint8_t*', e.data_raw);
    M.watchRun(p, 'start');
    if L.looking and S.both_run and held(VK_LBUTTON) and held(VK_RBUTTON) then
        p[DIK_W] = 0x80;
    end

    L.moveKeys = p[DIK_W] >= 0x80 or p[DIK_S] >= 0x80 or p[DIK_A] >= 0x80 or p[DIK_D] >= 0x80;
    M.moveStopsAutoRun(p);
    M.keysSteerRun(p);
    -- the game's camera up / down held (its I / K: the arrow keys reach it so; XIHQ's own keys never do)
    local okC, ck = pcall(M.cameraKeys);
    if not okC or type(ck) ~= 'table' then ck = CAM_DEFAULT; end
    L.camKeys = camHeld(p, ck.up, CAM_DEFAULT.up) or camHeld(p, ck.down, CAM_DEFAULT.down);
    L.camTurnKeys = camHeld(p, ck.left, CAM_DEFAULT.left) or camHeld(p, ck.right, CAM_DEFAULT.right);
    -- During free look a strafe (Shift with a movement key: XIHQ's Q/E, its back-up, the game's own) and any move
    -- while locked on stay the game's: run with auto-run they turned the character to run that way (it ran
    -- "forward" instead of sideways, and off its circle round the target).
    local gameMoves = L.free and (M.lockedOn() or M.strafing() or p[DIK_LSHIFT] >= 0x80 or p[DIK_RSHIFT] >= 0x80);
    if gameMoves then
        if L.free.waiting and L.moveKeys then
            L.free.waiting = nil;
            if not M.lockView.on then L.free.runYaw = M.behindCharacter(); L.easing = L.free.runYaw; end
        end
        if L.autoRun then stopAutoRun('free look: a strafe or the lock moves the character'); end
    elseif L.free then
        local fwd = (p[DIK_W] >= 0x80 and 1 or 0) - (p[DIK_S] >= 0x80 and 1 or 0);
        local side = (p[DIK_D] >= 0x80 and 1 or 0) - (p[DIK_A] >= 0x80 and 1 or 0);
        p[DIK_W], p[DIK_S], p[DIK_A], p[DIK_D] = 0, 0, 0, 0;
        if (fwd ~= 0 or side ~= 0) and L.free.waiting then
            -- Moving after looking around: run the way the character faces, and bring the camera back behind.
            L.free.waiting = nil;
            L.free.runYaw = M.behindCharacter();
            L.easing = L.free.runYaw;
        end
        if fwd == 0 and side == 0 then
            stopAutoRun();
        else
            -- Forward is away from the camera the character was run from; right is a quarter turn clockwise.
            local ahead = L.free.runYaw + math.pi;
            autoRun(ahead + math.atan2(-side, fwd));
        end
    end
    -- Steering with the right button: the keys run with auto-run, exactly the way the camera looks (right is a
    -- quarter turn clockwise). Left to the game (S.steer 'keys') they run its own camera-relative way, bent by the
    -- camera's pitch (M.runHeading: a few degrees at the usual pitch; looking steeply down the run, and the model
    -- faced along it, turned at a third of the camera's rate some ways), and the camera it reads then is not the one
    -- XIHQ holds (it lifts and moves it after begin), so no camera written beforehand straightens it. The game
    -- animates auto-run like a stick pushed in, slowing its run in turns: M.holdRun keeps it at a full run.
    if not L.free then
        local fwd = (p[DIK_W] >= 0x80 and 1 or 0) - (p[DIK_S] >= 0x80 and 1 or 0);
        local side = (p[DIK_D] >= 0x80 and 1 or 0) - (p[DIK_A] >= 0x80 and 1 or 0);
        local tracing = M.trace and M.sys.now() < M.trace;
        -- locked on, the game keeps the character facing the target and its keys move around it: left to it
        local steer = M.steering() and S.turn_char and S.steer ~= 'keys' and (fwd ~= 0 or side ~= 0)
            and autoFollow():GetIsCameraLockedOn() == 0;
        -- Backing up walks back facing the way the camera looks, as the game does locked on: S goes to the game with
        -- Shift (its walk back), and lib/facinghold keeps the game from turning the character toward the way it
        -- walks (left to it, S turned the character round to run at the camera; written back each frame, it tilted
        -- left and right). The facing is written below. Without the hook it runs straight back with auto-run.
        -- With /xihq debug, M.backProbe logs the first frames.
        local backing = steer and fwd < 0;
        if backing ~= (L.backing == true) then
            L.backing = backing or nil;
            L.probeFrame = 0;
            debug.log(backing and ('backing up (%s)'):format(M.backMode) or 'backing up: done');
        end
        local holding = backing and M.backMode == 'hook' and hold.set(playerActor());
        if not holding then hold.set(nil); end
        if holding or (backing and M.backMode == 'game') then
            steer = false;
            p[DIK_LSHIFT] = 0x80;   -- (Shift held, the game keeps its camera: turned at end too, see apply)
        end
        -- The player's own auto-run (the game's toggle) with no movement key: the right button steers it as it steers
        -- the keys' run, where the camera looks, the character facing the way it runs. It stays the player's: let go,
        -- it runs on the way it was steered (left alone, it ran on its first way while the facing turned).
        local ownRun = not steer and fwd == 0 and side == 0 and M.steering() and S.turn_char and S.steer ~= 'keys'
            and not L.autoRun and autoFollow():GetIsAutoRunning() ~= 0 and autoFollow():GetIsCameraLockedOn() == 0;
        if ownRun then
            local af = autoFollow();
            local a = O.yaw + math.pi;
            af:SetFollowDeltaX(math.cos(a)); af:SetFollowDeltaY(math.sin(a));
            if not L.steerOwn then debug.log("steer: the player's auto-run, where the camera looks"); end
            L.steerOwn = true;
            L.runYawNow, L.runYawSent = L.runYawSent or O.yaw, O.yaw;   -- the game moves along the one sent before
            L.runKeyNow, L.runKeySent = 0, 0;
        elseif L.steerOwn then
            L.steerOwn = nil;
            if not L.steerRun then L.runYawNow, L.runYawSent = nil, nil; end
        end
        if steer and startByKey(fwd, side) then
            if tracing then debug.log('steer keys: fwd %d side %d: the game starts the run', fwd, side); end
        elseif steer and autoRun(O.yaw + math.pi + math.atan2(-side, fwd)) then
            p[DIK_W], p[DIK_S], p[DIK_A], p[DIK_D] = 0, 0, 0, 0;
            L.steerRun = true;
            -- faced the way it runs (a strafe turns it sideways, as XIV's): faced along the camera, A and D ran it
            -- sideways facing ahead (retail, 2026-12-09). Backing up still faces ahead. The game moves along the one
            -- sent before.
            local key = fwd < 0 and 0 or math.atan2(-side, fwd);
            local runYaw = wrapAngle(O.yaw + key);
            L.runKeyNow, L.runKeySent = L.runYawSent and (L.runKeySent or 0) or key, key;
            L.runYawNow, L.runYawSent = L.runYawSent or runYaw, runYaw;
            if tracing then
                debug.log('steer keys: fwd %d side %d: auto-run toward %.3f (camera yaw %.3f)', fwd, side,
                    wrapAngle(O.yaw + math.pi + math.atan2(-side, fwd)), O.yaw);
            end
        elseif L.steerRun or L.autoRun then
            L.keyStart = nil;
            stopAutoRun(('keys fwd %d side %d, steering %s'):format(fwd, side, tostring(M.steering())));
        elseif tracing and (fwd ~= 0 or side ~= 0) then
            debug.log('steer keys: fwd %d side %d left to the game (steering %s, looking %s)', fwd, side,
                tostring(M.steering()), tostring(L.looking));
        end
    end
    if L.free then L.backing = nil; hold.set(nil); end   -- (a left look took over)
    if L.backing then traceBacking('input'); end
    -- the game's own back-step (locked on, S to the game): probed too, to learn how it keeps the facing
    local lockBack = debug.on and p[DIK_S] >= 0x80 and not L.backing and M.lockedOn();
    if lockBack ~= (L.lockBack == true) then
        L.lockBack, L.probeFrame = lockBack or nil, 0;
        debug.log(lockBack and 'locked on, S: the game backs up' or 'locked on, S: done');
    end
    if L.lockBack and M.backProbe then
        local idx = playerIndex();
        if idx then pcall(M.backProbe, 'input', idx); end
    end
    if S.turn_char and M.steering() then
        turnCharacter(M.steerFacing(), 'input', M.steerPitch());
    end
    M.autoRunStep(p);
    M.watchRun(p, 'end');
end

-- ---------------------------------------------------------------- the Auto-run key
-- The game's auto-run toggle (its Num 7) takes only while the character moves. XIHQ's Auto-run key and the pad's
-- button start it from standing as well: the game's forward key for a moment (its run, the way its camera looks),
-- its toggle pressed with it, the key let go once it runs: the game's own auto-run. XIHQ's camera held, the run
-- is then set exactly where it looks and the character faced along it. Pressed again, W or S: the game stops it.
local DIK_AUTORUN = 0x47;
M.AR_KEY_FIRST, M.AR_TOGGLE_POLLS, M.AR_GIVE_UP = 0.12, 3, 1.0;

---The Auto-run key pressed: 'start' (from standing, M.autoRunStep runs it), 'kept' (the right button's run with the
---keys becomes the player's, running on when they let go) or 'game' (the caller hands the game its toggle: it is
---running, or the keys move it).
function M.autoRunKey()
    if L.autoRun and L.steerRun then
        L.autoRun, L.steerRun, L.keyStart = false, nil, nil;
        L.arSwallow = true;   -- the keys still held: kept from the game (they would stop it) until let go
        debug.log("auto-run: the right button's run kept as the player's");
        return 'kept';
    end
    if autoFollow():GetIsAutoRunning() ~= 0 or L.moveKeys then L.arStart = nil; return 'game'; end
    L.arStart = { t = M.sys.now(), polls = 0 };
    debug.log('auto-run: starting from standing');
    return 'start';
end

-- The game stops its auto-run on a movement key only now and then (a log: W tapped, S held 0.7 s, both ran on).
-- A fresh press of forward or back, or the pad's left stick pushed forward or back, stops the player's auto-run here, and the key
-- moves on as usual. (Not XIHQ's own runs for the right button or a left look: the keys run those. Not the keys a
-- kept run holds back until they let go.) Not A or D, nor the stick left or right: Move left / right steer the
-- game's auto-run, turning it while it runs on (they stopped it from 0.9.3 to 0.9.5.3).
local MOVE_KEYS = { DIK_W, DIK_S };
M.PAD_MOVE_STOP = 0.3;

local function stopPlayersRun(why)
    local af = autoFollow();
    if L.autoRun or af:GetIsAutoRunning() == 0 then return false; end
    af:SetIsAutoRunning(0);
    af:SetFollowDeltaX(0); af:SetFollowDeltaY(0); af:SetFollowDeltaZ(0);
    L.steerOwn, L.arStart = nil, nil;
    if not L.steerRun then L.runYawNow, L.runYawSent = nil, nil; end
    debug.log('auto-run: stopped by %s', why);
    return true;
end

---Each key poll, as the keys first reach M.key_state: a fresh movement key stops the player's auto-run.
function M.moveStopsAutoRun(p)
    local was = L.moveDown or {};
    local now = {};
    local fresh;
    for _, k in ipairs(MOVE_KEYS) do
        if p[k] >= 0x80 then
            now[k] = true;
            if not was[k] then fresh = fresh or k; end
        end
    end
    L.moveDown = now;
    if fresh and not L.arSwallow then stopPlayersRun(('a movement key (0x%02X)'):format(fresh)); end
end

-- The user: A or D turned the run until the character ran camera-left or -right, then the other key (the way
-- back, to the game) stopped it. While the player's own auto-run is on, Move left / right (the A / D the game gets,
-- whatever keys are yours) turn the run here, at Turn's speed, the character faced along it, and are kept from the
-- game, which so never sees a key against the run. Not with W or S, Shift (the game's strafe), the right button or
-- a left look (they run it their own ways), nor locked on.
M.runSteerRate = function () return math.rad(180); end   -- set by XIHQ: the Turn speed (radians a second)

---Each key poll, after moveStopsAutoRun: A / D steer the player's auto-run (true when they did).
function M.keysSteerRun(p)
    local side = (p[DIK_D] >= 0x80 and 1 or 0) - (p[DIK_A] >= 0x80 and 1 or 0);
    local t = M.sys.now();
    local last = L.runSteerT;
    L.runSteerT = nil;
    if p[DIK_A] < 0x80 and p[DIK_D] < 0x80 then return false; end
    if p[DIK_W] >= 0x80 or p[DIK_S] >= 0x80 or p[DIK_LSHIFT] >= 0x80 or p[DIK_RSHIFT] >= 0x80
        or L.free or L.looking or M.steering() or L.autoRun or L.arStart or L.arSwallow then return false; end
    local af = autoFollow();
    if af:GetIsAutoRunning() == 0 or af:GetIsCameraLockedOn() ~= 0 then return false; end
    p[DIK_A], p[DIK_D] = 0, 0;
    L.runSteerT = t;
    if side == 0 then return true; end   -- both held: kept from the game, the run straight on
    local dx, dy = af:GetFollowDeltaX(), af:GetFollowDeltaY();
    if dx * dx + dy * dy < 1e-6 then return true; end
    local dt = last and math.min(math.max(t - last, 0), 0.1) or (1 / 60);
    local okR, rate = pcall(M.runSteerRate);
    rate = (okR and tonumber(rate)) or math.rad(180);
    local a = math.atan2(dy, dx) - side * rate * dt;   -- right is clockwise
    af:SetFollowDeltaX(math.cos(a)); af:SetFollowDeltaY(math.sin(a));
    if S.turn_char then turnCharacter(a - math.pi, 'auto-run keys'); end
    if not L.logged.runSteer then L.logged.runSteer = true; debug.log("auto-run: A / D steer the player's run"); end
    return true;
end

-- /xihq debug: when the player's auto-run ends, what it was just before (the run's way, where the game's camera
-- and XIHQ's look, the facing, the keys the game got), to learn what the game ends it on.
local function runWatchNow(p)
    local af = autoFollow();
    local w = { running = af:GetIsAutoRunning(), dx = af:GetFollowDeltaX(), dy = af:GetFollowDeltaY(),
        ours = L.autoRun == true, keys = {} };
    for k = 0, 255 do if p[k] >= 0x80 then w.keys[#w.keys + 1] = ('%02X'):format(k); end end
    local addr = cameraAddr();
    if addr then
        local cam, focal = readCamera(addr);
        local gy = orbit.angles(cam, focal);
        if gy == gy then w.look = wrapAngle(gy + math.pi); end   -- the way the game's camera looks, as a run's way
    end
    if O.active then w.ourLook = wrapAngle(O.yaw + math.pi); end
    local idx = playerIndex();
    if idx then w.heading = AshitaCore:GetMemoryManager():GetEntity():GetLocalPositionYaw(idx); end
    return w;
end

---Each key poll, as the keys reach M.key_state (debug only): logs the end of an auto-run, then notes this poll.
function M.watchRun(p, phase)
    if not debug.on then L.runWatch = nil; return; end
    local okN, w = pcall(runWatchNow, p);
    if not okN then return; end
    if phase == 'start' then
        local was = L.runWatch;
        if was and was.running ~= 0 and w.running == 0 then
            local way = math.atan2(was.dy, was.dx);
            local function f(v) return v and ('%.3f'):format(v) or '-'; end
            local function off(v) return v and ('%+.3f'):format(wrapAngle(way - v)) or '-'; end
            debug.log('auto-run: ended (%s): its way %s (%.3f,%.3f); the camera looks %s (off %s), XIHQ\'s %s (off %s); heading %s; keys to the game [%s]',
                was.ours and "XIHQ's" or "the player's", f(way), was.dx, was.dy, f(was.look), off(was.look),
                f(was.ourLook), off(was.ourLook), f(was.heading), table.concat(was.keys, ' '));
        end
        return;
    end
    L.runWatch = w;
end

---Each frame: the pad's left stick pushed forward or back (out of its dead zone, more up or down than sideways)
---stops the player's auto-run. Pushed left or right it steers the run, as A and D do.
function M.padStopsAutoRun()
    local P = pad();
    if not (P and P.on and P.state) then L.padMoving = nil; return; end
    local okS, _, ax = pcall(P.state);
    if not okS or type(ax) ~= 'table' then return; end
    local x, y = math.abs(ax.lx or 0), math.abs(ax.ly or 0);
    local out = y > M.PAD_MOVE_STOP and y >= x;
    if out and not L.padMoving then stopPlayersRun("the pad's left stick"); end
    L.padMoving = out or nil;
end

---Each key poll (the end of M.key_state): the start from standing, and keys kept after the run was kept.
function M.autoRunStep(p)
    if L.arSwallow then
        if L.moveKeys then p[DIK_W], p[DIK_S], p[DIK_A], p[DIK_D] = 0, 0, 0, 0; else L.arSwallow = nil; end
    end
    local st = L.arStart;
    if not st then return; end
    if L.moveKeys then L.arStart = nil; debug.log('auto-run: a movement key: left to it'); return; end
    local af = autoFollow();
    local t = M.sys.now() - st.t;
    if st.polls > 0 and af:GetIsAutoRunning() ~= 0 then
        L.arStart = nil;
        if O.active and on() then
            local a = O.yaw + math.pi;
            af:SetFollowDeltaX(math.cos(a)); af:SetFollowDeltaY(math.sin(a));
            if S.turn_char then turnCharacter(O.yaw, 'auto-run'); end
        elseif af:GetFollowDeltaX() ^ 2 + af:GetFollowDeltaY() ^ 2 < 1e-6 then
            -- XIHQ's camera not held (off, or not taken yet): the game started it with no way to run (0, 0) and
            -- ended it the next moment (the test driver's runs, 2026-12-11). The way its camera looks instead.
            local addr = cameraAddr();
            local yaw = addr and orbit.angles(readCamera(addr));
            if yaw and yaw == yaw then
                local a = yaw + math.pi;
                af:SetFollowDeltaX(math.cos(a)); af:SetFollowDeltaY(math.sin(a));
                debug.log('auto-run: no way to run: the way the camera looks (%.3f)', wrapAngle(a));
            end
        end
        debug.log('auto-run: running from standing after %.2f s', t);
        return;
    end
    if t > M.AR_GIVE_UP then L.arStart = nil; debug.log('auto-run: the game did not start it'); return; end
    p[DIK_W] = 0x80;
    if t >= M.AR_KEY_FIRST and st.polls < M.AR_TOGGLE_POLLS then
        p[DIK_AUTORUN] = 0x80;
        st.polls = st.polls + 1;
    end
end

---packet_in: zoning hands the camera back, and XIHQ takes it again behind the character once the zone is in, at
---the zoom and height angle it had.
function M.packet_in(e)
    if e.id == 0x00A or e.id == 0x00B then
        local held = O.active and { dist = O.dist, pitch = O.pitch } or (L.resume and L.resume.zone and L.resume);
        stop('zone');
        endFree();
        release('zone');
        if held then
            L.resume = { dist = held.dist, pitch = held.pitch, zone = true };   -- (in the world again: M.update)
        end
    end
end

-- Settings from older versions: the camera could not go below -20 degrees before the height axis was fixed.
local function migrate(settings)
    local changed = false;
    if (settings.version or 1) < 2 then
        if settings.pitch_min == -20 then settings.pitch_min = -60; end
        settings.version, changed = 2, true;
    end
    if settings.version < 3 then
        -- the pivot is the game's look-at by default now: a saved 'char' is the old default unless chosen
        if settings.pivot == 'char' and settings.pivot_set ~= true then settings.pivot = 'game'; end
        settings.version, changed = 3, true;
    end
    return changed;
end

local function syncPush()
    if on() and S.collide then push.install(); else push.remove(); end
    -- The game's own pull toward its farthest zoom would read as a wall: let it reach XIHQ's.
    if on() then reach.install(S.zoom_max + 1); else reach.remove(); end
end

function M.init(settings)
    S = settings;
    local count = showCursor();   -- a cursor an earlier load left hidden comes back
    debug.log('cursor: shown on load (count %d)', count);
    local changed = migrate(S);
    resolve();
    syncPush();
    return changed;
end

function M.settingsChanged(settings)
    S = settings;
    migrate(S);
    if not on() then stop('turned off'); endFree(); release('turned off'); end
    syncPush();
end

---For /xihq debug: logs the state worth knowing.
function M.debugStarted()
    for _, line in ipairs(push.status()) do debug.log('%s', line); end
    for _, line in ipairs(reach.status()) do debug.log('%s', line); end
    debug.log('camera: held=%s yaw %.3f pitch %.3f dist %.2f', tostring(O.active), O.yaw, O.pitch, O.dist);
end

-- /xihq facetest: snapshots the character's data, then on the second call lists what changed, to find
-- where the game keeps the facing it draws the model with.
local faceSnap;
local function snapRegion(base, size)
    local t = {};
    for off = 0, size - 4, 4 do t[off] = ashita.memory.read_float(base + off); end
    return t;
end
local function entityBase(idx)
    local ok, addr = pcall(function ()
        local raw = AshitaCore:GetMemoryManager():GetEntity():GetRawEntity(idx);
        return tonumber(ffi.cast('uint32_t', ffi.cast('void*', raw)));
    end);
    return ok and addr or nil;
end
-- Backing up with /xihq debug (the right button and S, or the game's own back-step locked on), the first
-- PROBE_FRAMES frames: what the game turns the character toward, and how its back-step keeps it. Reads only.
-- Each frame (as the game reads the keys, before XIHQ writes the facing): ours, the game's facing, the entity's
-- heading, the auto-run way and the heading that faces along it (toward), the run playback, and every float of the
-- entity and the model within 0.01 of that heading. Every PROBE_ALL frames, all their floats that could be angles.
local PROBE_FRAMES, PROBE_ALL = 120, 30;
local function probeNear(name, base, size, want, out)
    if not base or base == 0 then return; end
    for off = 0, size - 4, 4 do
        local v = ashita.memory.read_float(base + off);
        if v == v and math.abs(wrapAngle(v - want)) < 0.01 and math.abs(v) <= math.pi + 0.01 then
            out[#out + 1] = ('%s+0x%03X=%.4f'):format(name, off, v);
        end
    end
end
local function probeAll(name, base, size, f)
    if not base or base == 0 then return; end
    local parts = {};
    for off = 0, size - 4, 4 do
        local v = ashita.memory.read_float(base + off);
        if v == v and v ~= 0 and math.abs(v) <= math.pi + 0.01 and math.abs(v) > 1e-4 then
            parts[#parts + 1] = ('%03X=%.4f'):format(off, v);
        end
        if #parts == 24 or (off == size - 4 and #parts > 0) then
            debug.log('backprobe f%d %s: %s', f, name, table.concat(parts, ' '));
            parts = {};
        end
    end
end
function M.backProbe(when, idx)
    if when ~= 'input' or not debug.on then return; end
    L.probeFrame = (L.probeFrame or 0) + 1;
    local f = L.probeFrame;
    if f > PROBE_FRAMES then return; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local okD, dx, dy = pcall(function () return autoFollow():GetFollowDeltaX(), autoFollow():GetFollowDeltaY(); end);
    local way = (okD and dx and dy and (dx ~= 0 or dy ~= 0)) and math.atan2(dy, dx) or nil;
    local toward = way and wrapAngle(-way) or nil;   -- the heading that faces along it
    local actor = ent.GetActorPointer and ent:GetActorPointer(idx) or 0;
    local model = actor ~= 0 and M.isModel(ashita.memory.read_float, actor, ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx));
    local eb = entityBase(idx);
    local near = {};
    if toward then
        probeNear('entity', eb, 0x400, toward, near);
        if model then probeNear('actor', actor, 0xC00, toward, near); end
    end
    local mot = model and ashita.memory.read_uint32(actor + 0x7D8) or nil;
    local okL, cam, flags, tgt = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        return autoFollow():GetIsCameraLockedOn(), mm:GetTarget():GetLockedOnFlags(), mm:GetTarget():GetTargetIndex(0);
    end);
    local lockInfo = okL and ('lock cam %s flags %s target %s'):format(tostring(cam), tostring(flags), tostring(tgt)) or 'lock ?';
    local okR, running = pcall(function () return autoFollow():GetIsAutoRunning(); end);
    debug.log('backprobe f%d %s: ours %s game %.4f heading %.4f way %s toward %s camera %.4f autorun %s motion %s "%s" play %s %s | near toward: %s',
        f, L.lockBack and 'lock' or 'rmb', L.lastHeading and ('%.4f'):format(L.lastHeading) or '-', ent:GetLocalPositionYaw(idx),
        ent:GetHeading(idx), way and ('%.4f'):format(way) or '-', toward and ('%.4f'):format(toward) or '-', O.yaw,
        okR and tostring(running) or '?', mot and ('0x%08X'):format(mot) or '-',
        mot and string.char(bit.band(mot, 0xFF), bit.band(bit.rshift(mot, 8), 0xFF), bit.band(bit.rshift(mot, 16), 0xFF),
            bit.band(bit.rshift(mot, 24), 0xFF)):gsub('[^%w ]', '?') or '-',
        model and ('%.3f'):format(ashita.memory.read_float(actor + 0x7DC)) or '-', lockInfo,
        #near > 0 and table.concat(near, ' ') or 'none');
    if f == 1 or f % PROBE_ALL == 0 then
        probeAll('entity', eb, 0x400, f);
        if model then probeAll('actor', actor, 0xC00, f); end
        -- the entity's whole words too (flags, states, indexes), at the first frame and the 60th
        if eb and (f == 1 or f == 60) then
            local parts = {};
            for off = 0, 0x400 - 4, 4 do
                local v = ashita.memory.read_uint32(eb + off);
                if v ~= 0 then parts[#parts + 1] = ('%03X=%08X'):format(off, v); end
                if #parts == 16 or (off == 0x3FC and #parts > 0) then
                    debug.log('backprobe f%d entity words: %s', f, table.concat(parts, ' '));
                    parts = {};
                end
            end
        end
    end
end

function M.faceTest()
    local idx = playerIndex();
    if not idx then return 'no character'; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local actor = ent:GetActorPointer(idx);
    local eb = entityBase(idx);
    local yaw = ent:GetLocalPositionYaw(idx);
    if not faceSnap then
        faceSnap = { yaw = yaw, actor = actor, eb = eb,
            a = actor ~= 0 and snapRegion(actor, 0xC00) or {}, e = eb and snapRegion(eb, 0x400) or {} };
        debug.log('facetest: snapshot at yaw %.4f (actor 0x%X, entity %s)', yaw, actor, eb and ('0x%X'):format(eb) or '?');
        return 'snapshot taken: now walk a step another way, stop, and run /xihq facetest again';
    end
    local s = faceSnap; faceSnap = nil;
    debug.log('facetest: yaw %.4f -> %.4f (sin %.4f->%.4f cos %.4f->%.4f)', s.yaw, yaw,
        math.sin(s.yaw), math.sin(yaw), math.cos(s.yaw), math.cos(yaw));
    local function diff(name, base, before, size)
        if not base or base == 0 then return; end
        local n = 0;
        for off = 0, size - 4, 4 do
            local now = ashita.memory.read_float(base + off);
            local was = before[off];
            if was and now == now and was == was and math.abs(now - was) > 1e-4 and math.abs(now) < 1e6 then
                debug.log('facetest: %s+0x%03X %.4f -> %.4f', name, off, was, now);
                n = n + 1;
            end
        end
        debug.log('facetest: %s: %d floats changed', name, n);
    end
    diff('actor', actor == s.actor and actor or 0, s.a, 0xC00);
    diff('entity', eb == s.eb and eb or nil, s.e, 0x400);
    return 'done: written to the debug log';
end

---full: on the drawing thread (lib/drawthread); off it the code patches are only switched off (review H1).
function M.unload(full)
    stop('unload');   -- (shown whole: no step left for the cursor module, going too)
    if (L.hidden or 0) > 0 then showCursor(0); end
    endFree();
    release('unload');
    hold.restore(full);
    place.restore(full);
    push.remove(not full);
    reach.remove(not full);
end

return M;
