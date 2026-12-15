--[[
* XIHQ - the pad's cursor: LB + R3 (controller mode) turns it on and off. The right stick moves the mouse cursor (the
* real one, so XIHQ's arrow and everything under it see it as the mouse), A is a left click and X a right click,
* held as long as the button is. The right stick doesn't turn the camera meanwhile (modules/pad: kept from the
* game). A corner hint says how, while the pad is in use.
*
* Its clicks are real ones (mouse_event: they land on whatever is under the cursor, in any program), so they only
* start while the game's process owns the window in front, and the stick only moves the cursor then. A click the
* pad holds is let go as the game leaves the front, and a release owed is always given, in front or not.
--]]

local ffi = require('ffi');

local M = { on = false };

M.SPEED = 1500;      -- pixels a second at full tilt, at 1080p (scaled by the window's height)
M.DEAD = 0.18;       -- the stick's share that moves nothing
M.CURVE = 2.2;       -- fine near the centre, fast at the edge

pcall(ffi.cdef, [[
typedef struct { long x; long y; } xihq_vc_point;
typedef struct { long left; long top; long right; long bottom; } xihq_vc_rect;
int xihq_vc_GetCursorPos(xihq_vc_point* p) __asm__("GetCursorPos");
int xihq_vc_SetCursorPos(int x, int y) __asm__("SetCursorPos");
int xihq_vc_GetClientRect(void* hwnd, xihq_vc_rect* r) __asm__("GetClientRect");
int xihq_vc_ClientToScreen(void* hwnd, xihq_vc_point* p) __asm__("ClientToScreen");
void xihq_vc_mouse_event(uint32_t flags, uint32_t dx, uint32_t dy, uint32_t data, uintptr_t extra) __asm__("mouse_event");
void* xihq_vc_GetForegroundWindow(void) __asm__("GetForegroundWindow");
uint32_t xihq_vc_GetWindowThreadProcessId(void* hwnd, uint32_t* pid) __asm__("GetWindowThreadProcessId");
uint32_t xihq_vc_GetCurrentProcessId(void) __asm__("GetCurrentProcessId");
]]);

local FLAGS = { left = { 0x0002, 0x0004 }, right = { 0x0008, 0x0010 } };   -- down, up

M.sys = {
    now = os.clock,
    getPos = function ()
        local p = ffi.new('xihq_vc_point');
        if ffi.C.xihq_vc_GetCursorPos(p) == 0 then return nil; end
        return tonumber(p.x), tonumber(p.y);
    end,
    setPos = function (x, y) ffi.C.xihq_vc_SetCursorPos(math.floor(x + 0.5), math.floor(y + 0.5)); end,
    -- the game window's inside on the screen: x0, y0, x1, y1
    area = function ()
        local hwnd = ffi.cast('void*', AshitaCore:GetProperties():GetFinalFantasyHwnd());
        local r = ffi.new('xihq_vc_rect');
        if ffi.C.xihq_vc_GetClientRect(hwnd, r) == 0 then return nil; end
        local p = ffi.new('xihq_vc_point');
        if ffi.C.xihq_vc_ClientToScreen(hwnd, p) == 0 then return nil; end
        return tonumber(p.x), tonumber(p.y), tonumber(p.x + r.right), tonumber(p.y + r.bottom);
    end,
    button = function (which, down) ffi.C.xihq_vc_mouse_event(FLAGS[which][down and 1 or 2], 0, 0, 0, 0); end,
    -- True while the window in front belongs to the game's process (as modules/camera/buttons B.sys.front).
    front = function ()
        local fg = ffi.C.xihq_vc_GetForegroundWindow();
        if fg == nil then return false; end
        local pid = ffi.new('uint32_t[1]');
        ffi.C.xihq_vc_GetWindowThreadProcessId(fg, pid);
        return pid[0] == ffi.C.xihq_vc_GetCurrentProcessId();
    end,
    say = function () end,
};

local pos, lastT;
local held = {};   -- 'left' / 'right' -> true while the pad holds it down

local function log(...)
    local ok, debug = pcall(require, 'lib.debug');
    if ok and debug.on then debug.log(...); end
end

---Whether the game is in front. Unknown (an error) counts as not: a click sent to another program is worse than
---one the game misses.
local function inFront()
    local ok, f = pcall(M.sys.front);
    return ok and f == true;
end

---Lets go of a click the pad holds (turned off, or controller mode left).
function M.letGo()
    for which in pairs(held) do pcall(M.sys.button, which, false); end
    held = {};
end

---On or off (onOff: true / false; nil: the other way).
function M.toggle(onOff)
    if onOff == nil then onOff = not M.on; end
    if onOff == M.on then return M.on; end
    M.on = onOff;
    if onOff then
        local ok, x, y = pcall(M.sys.getPos);
        pos = (ok and x) and { x, y } or nil;
        lastT = nil;
        M.sys.say('Cursor on: right stick moves it, A clicks, X right-clicks. LB + R3 again to turn it off.');
    else
        M.letGo();
        M.sys.say('Cursor off.');
    end
    log('pad: cursor %s', onOff and 'on' or 'off');
    return M.on;
end

---Where the stick (rx, ry: -1..1, up positive) takes the cursor in dt seconds, from x, y, in area a (x0, y0, x1, y1).
function M.step(x, y, rx, ry, dt, a)
    local mag = math.sqrt(rx * rx + ry * ry);
    if mag <= M.DEAD or dt <= 0 then return x, y; end
    local k = ((math.min(mag, 1) - M.DEAD) / (1 - M.DEAD)) ^ M.CURVE;
    local h = a and (a[4] - a[2]) or 1080;
    local speed = M.SPEED * (h / 1080) * k;
    x = x + rx / mag * speed * dt;
    y = y - ry / mag * speed * dt;
    if a then
        x = math.max(a[1], math.min(a[3] - 1, x));
        y = math.max(a[2], math.min(a[4] - 1, y));
    end
    return x, y;
end

---Every frame while it's on (modules/pad tick): ax the sticks, pressed / released this frame. Takes A and X.
function M.frame(ax, pressed, released)
    if not M.on then return; end
    local now = M.sys.now();
    local dt = lastT and math.min(0.1, now - lastT) or 0;
    lastT = now;
    if not inFront() then
        -- another program in front: the pad's clicks and its stick leave the mouse alone
        if next(held) then M.letGo(); log('pad: cursor let go of its click (the game left the front)'); end
        pos = nil;   -- (back in front: from wherever the mouse is then)
        return;
    end
    local okA, x0, y0, x1, y1 = pcall(M.sys.area);
    local a = (okA and x0) and { x0, y0, x1, y1 } or nil;
    if not pos then
        local ok, x, y = pcall(M.sys.getPos);
        if ok and x then pos = { x, y }; end
    end
    if pos then
        local rx, ry = ax.rx or 0, ax.ry or 0;
        local nx, ny = M.step(pos[1], pos[2], rx, ry, dt, a);
        if nx ~= pos[1] or ny ~= pos[2] then
            pos = { nx, ny };
            pcall(M.sys.setPos, nx, ny);
        end
    end
    for btn, which in pairs({ a = 'left', x = 'right' }) do
        if pressed[btn] and not held[which] then held[which] = true; pcall(M.sys.button, which, true); end
        if released[btn] and held[which] then held[which] = nil; pcall(M.sys.button, which, false); end
    end
end

---While on: the mouse cursor's arrow drawn as XIV's hand, turned, its fingertip on the point (modules/ui/cursor
---asks; h: the arrow's height). False: the arrow as ever (off, or XIV's hand not imported).
function M.hand(dl, x, y, h)
    if not M.on then return false; end
    local okO, ov = pcall(require, 'modules.pad.overlay');
    local okT, theme = pcall(require, 'modules.ui.theme');
    if not (okO and okT and ov.handTurned) then return false; end
    return ov.handTurned(dl, x, y, h * 2, theme, M.sys.now()) == 'xiv';
end

---The cursor's place as the pad keeps it (tests).
function M.pos() return pos and pos[1], pos and pos[2]; end

-- ---------------------------------------------------------------- the corner hint

M.HINT = 'Toggle Cursor';

---"LB + RS  Toggle Cursor" at the screen's lower right while the pad is in use (dl: a foreground draw list; sw, sh
---the display; s the UI scale; label: the chord as the pad names it).
function M.drawHint(dl, sw, sh, s, label, W, theme)
    local keyW, keyH = W.measure(label, 13);
    local textW = W.measure(M.HINT, 13);
    local padX, gap = 8 * s, 8 * s;
    local w = padX + keyW + 12 * s + gap + textW + padX;
    local h = keyH + 10 * s;
    local x1, y1 = sw - 12 * s, sh - 10 * s;
    local x0, y0 = x1 - w, y1 - h;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32(theme.C.bgDark, 0.75), h / 2);
    local kx = x0 + padX;
    dl:AddRectFilled({ kx, y0 + 3 * s }, { kx + keyW + 12 * s, y1 - 3 * s }, theme.u32(theme.C.bg, 1), (h - 6 * s) / 2);
    dl:AddRect({ kx, y0 + 3 * s }, { kx + keyW + 12 * s, y1 - 3 * s }, theme.u32(theme.C.line, 1), (h - 6 * s) / 2);
    W.text(dl, kx + 6 * s, y0 + (h - keyH) / 2, label, theme.C.title, 13);
    W.text(dl, kx + keyW + 12 * s + gap, y0 + (h - keyH) / 2, M.HINT, M.on and theme.C.accent or theme.C.text, 13);
end

return M;
