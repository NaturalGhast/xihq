--[[
* XIHQ - a gamepad read as one pad: its buttons and sticks by position, whichever way the game reads it.
*
*   XInput      (Xbox pads, and most others through Steam / Proton): xinput_state, every time the game polls
*   DirectInput (PlayStation, Switch, older pads): dinput_button, a field of the pad's state as it changes
*   test        the test driver's `pad` steps (modules/testdrive): held for a while, as if pressed
*
* Buttons are named by position, with the Xbox letters: a (bottom face: A / Cross / B on a Switch pad), b (right),
* x (left), y (top), up / down / left / right (the D-pad), l1 r1 l2 r2 l3 r3, start, select. Sticks: lx ly rx ry
* (-1..1, up and right positive); triggers lt rt (0..1).
*
* DirectInput pads number their buttons their own way (M.PROFILES): 'standard' (PlayStation, Logitech and most
* others) or 'switch'. Their axes' ranges differ too (0..65535, or signed): each axis's range is learned from the
* values seen (M.axisValue).
--]]

local M = {};

M.BUTTONS = { 'a', 'b', 'x', 'y', 'up', 'down', 'left', 'right', 'l1', 'r1', 'l2', 'r2', 'l3', 'r3', 'start', 'select' };
M.AXES = { 'lx', 'ly', 'rx', 'ry', 'lt', 'rt' };
M.IS_BUTTON, M.IS_AXIS = {}, {};
for _, b in ipairs(M.BUTTONS) do M.IS_BUTTON[b] = true; end
for _, a in ipairs(M.AXES) do M.IS_AXIS[a] = true; end

-- Other names a step file or a setting may use.
M.ALIAS = {
    cross = 'a', circle = 'b', square = 'x', triangle = 'y',
    lb = 'l1', rb = 'r1', lt2 = 'l2', zl = 'l2', zr = 'r2', ls = 'l3', rs = 'r3',
    back = 'select', view = 'select', share = 'select', create = 'select', touchpad = 'select', minus = 'select',
    menu = 'start', options = 'start', plus = 'start',
    dup = 'up', ddown = 'down', dleft = 'left', dright = 'right',
};

---A button's or axis's own name ('cross' -> 'a'), or nil.
function M.name(s)
    if type(s) ~= 'string' then return nil; end
    s = s:lower();
    s = M.ALIAS[s] or s;
    if M.IS_BUTTON[s] or M.IS_AXIS[s] then return s; end
    return nil;
end

-- ---------------------------------------------------------------- XInput

M.XI_MASK = {
    up = 0x0001, down = 0x0002, left = 0x0004, right = 0x0008, start = 0x0010, select = 0x0020,
    l3 = 0x0040, r3 = 0x0080, l1 = 0x0100, r1 = 0x0200, a = 0x1000, b = 0x2000, x = 0x4000, y = 0x8000,
};
M.TRIGGER_ON, M.TRIGGER_OFF = 0.5, 0.3;   -- a trigger pressed past half way, let go under 0.3 (a half-let-go
                                          -- trigger isn't pressed again)
local trigDown = {};
---Whether trigger 'name' (l2 / r2) is pressed at v (0..1), with hysteresis.
function M.triggerOn(name, v)
    local on = (tonumber(v) or 0) >= (trigDown[name] and M.TRIGGER_OFF or M.TRIGGER_ON);
    trigDown[name] = on or nil;
    return on;
end
function M.resetTriggers() trigDown = {}; end
M.STICK_DEAD = 0.25;        -- a stick this far out is pushed (XInput's dead zones are ~0.24 and ~0.27)

---An XInput pad's state as buttons and axes.
function M.fromXInput(buttons, lt, rt, lx, ly, rx, ry)
    local b = {};
    for name, mask in pairs(M.XI_MASK) do
        if bit.band(buttons or 0, mask) ~= 0 then b[name] = true; end
    end
    local function s(v) v = (tonumber(v) or 0) / 32767; return math.max(-1, math.min(1, v)); end
    local ax = { lx = s(lx), ly = s(ly), rx = s(rx), ry = s(ry), lt = (tonumber(lt) or 0) / 255, rt = (tonumber(rt) or 0) / 255 };
    if M.triggerOn('l2', ax.lt) then b.l2 = true; end
    if M.triggerOn('r2', ax.rt) then b.r2 = true; end
    return b, ax;
end

---What of an XInput state the game is to see: buttons in hide (a set) taken out; triggers with l2 / r2; the
---sticks with sticks = true. g: the XINPUT_GAMEPAD the game reads (written in place).
function M.maskXInput(g, hide, sticks)
    local keep = 0xFFFF;
    for name, mask in pairs(M.XI_MASK) do
        if hide[name] then keep = bit.band(keep, bit.bnot(mask)); end
    end
    g.wButtons = bit.band(tonumber(g.wButtons) or 0, keep);
    if hide.l2 then g.bLeftTrigger = 0; end
    if hide.r2 then g.bRightTrigger = 0; end
    if sticks then g.sThumbLX, g.sThumbLY, g.sThumbRX, g.sThumbRY = 0, 0, 0, 0; end
end

---An XInput stick axis turned over (-32768..32767: the far end stays in range).
function M.flipXInput(v)
    v = tonumber(v) or 0;
    return math.max(-32768, math.min(32767, -v));
end

---A DirectInput axis value turned over within its range (r: the learned { lo, hi }): signed (-32768..32767),
---0..65535 or 0..255, as the axis reads. nil when there's no value.
function M.flipDInput(v, r)
    v = tonumber(v);
    if not v then return nil; end
    if (r and r.lo or 0) < 0 or v < 0 then return math.max(-32768, math.min(32767, -v)); end
    if v > 255 or (r and (r.hi or 0) > 255) then return math.max(0, math.min(65535, 65535 - v)); end
    return 255 - v;
end

---Adds the test driver's presses to what the game reads (a pad it doesn't have, pressed for it).
function M.addXInput(g, b, ax)
    local add = 0;
    for name, mask in pairs(M.XI_MASK) do if b[name] then add = bit.bor(add, mask); end end
    g.wButtons = bit.bor(tonumber(g.wButtons) or 0, add);
    local function s(v) return math.floor(math.max(-1, math.min(1, v)) * 32767); end
    if ax.lx and ax.lx ~= 0 then g.sThumbLX = s(ax.lx); end
    if ax.ly and ax.ly ~= 0 then g.sThumbLY = s(ax.ly); end
    if ax.rx and ax.rx ~= 0 then g.sThumbRX = s(ax.rx); end
    if ax.ry and ax.ry ~= 0 then g.sThumbRY = s(ax.ry); end
    if b.l2 or (ax.lt or 0) > 0 then g.bLeftTrigger = math.floor(math.max(ax.lt or 0, b.l2 and 1 or 0) * 255); end
    if b.r2 or (ax.rt or 0) > 0 then g.bRightTrigger = math.floor(math.max(ax.rt or 0, b.r2 and 1 or 0) * 255); end
end

-- ---------------------------------------------------------------- DirectInput

-- DIJOYSTATE: axes X Y Z Rx Ry Rz at 0..20, sliders 24 28, the hat (POV) at 32, buttons from 48.
M.DI_AXIS = { [0] = 'X', [4] = 'Y', [8] = 'Z', [12] = 'Rx', [16] = 'Ry', [20] = 'Rz' };
M.DI_POV, M.DI_BUTTON0 = 32, 48;

-- Buttons by number (from 0) and the sticks' axes, per kind of pad.
M.PROFILES = {
    -- PlayStation (DualShock 4, DualSense), Logitech and most DirectInput pads: Square Cross Circle Triangle
    standard = {
        label = 'PlayStation / most pads',
        buttons = { [0] = 'x', 'a', 'b', 'y', 'l1', 'r1', 'l2', 'r2', 'select', 'start', 'l3', 'r3', nil, 'select' },
        axes = { X = 'lx', Y = 'ly', Z = 'rx', Rz = 'ry' },
    },
    -- Nintendo Switch Pro: B A Y X (bottom right left top)
    switch = {
        label = 'Nintendo Switch',
        buttons = { [0] = 'a', 'b', 'x', 'y', 'l1', 'r1', 'l2', 'r2', 'select', 'start', 'l3', 'r3' },
        axes = { X = 'lx', Y = 'ly', Rx = 'rx', Ry = 'ry' },
    },
    -- an Xbox pad read through DirectInput: A B X Y LB RB Back Start LS RS; both triggers on Z
    xbox = {
        label = 'Xbox (DirectInput)',
        buttons = { [0] = 'a', 'b', 'x', 'y', 'l1', 'r1', 'select', 'start', 'l3', 'r3' },
        axes = { X = 'lx', Y = 'ly', Rx = 'rx', Ry = 'ry' },
    },
};
M.PROFILE_ORDER = { 'standard', 'switch', 'xbox' };

---The button a DirectInput field is (by its offset), or nil.
function M.diButton(profile, ofs)
    local p = M.PROFILES[profile] or M.PROFILES.standard;
    if ofs < M.DI_BUTTON0 then return nil; end
    return p.buttons[ofs - M.DI_BUTTON0];
end

---The D-pad's directions for a hat angle (hundredths of a degree; -1 / 65535 / 0xFFFFFFFF: centred).
function M.povDirs(v)
    v = tonumber(v) or -1;
    if v < 0 or v >= 36000 then return {}; end
    local d = {};
    local deg = v / 100;
    if deg >= 292.5 or deg < 67.5 then d.up = true; end
    if deg >= 22.5 and deg < 157.5 then d.right = true; end
    if deg >= 112.5 and deg < 247.5 then d.down = true; end
    if deg >= 202.5 and deg < 337.5 then d.left = true; end
    return d;
end

---A hat angle with only its left / right kept (up / down taken out): 27000, 9000, or -1 (centred).
function M.povLR(v)
    local d = M.povDirs(v);
    if d.left then return 27000; end
    if d.right then return 9000; end
    return -1;
end

---An axis's value as -1..1, its range learned from what has been seen (r: { lo, hi } kept per axis): 0..65535,
---0..255, or signed (-32768..32767, -128..127).
function M.axisValue(r, v)
    v = tonumber(v) or 0;
    if v > 0x7FFFFFFF then v = v - 0x100000000; end   -- (a DWORD holding a negative)
    r.lo = math.min(r.lo or v, v);
    r.hi = math.max(r.hi or v, v);
    local lo, hi;
    if r.lo < 0 then
        local m = math.max(-r.lo, r.hi, 127);
        m = (m > 128) and 32767 or 127;
        lo, hi = -m - 1, m;
    elseif r.hi > 255 then
        lo, hi = 0, 65535;
    else
        lo, hi = 0, 255;
    end
    local mid = (lo + hi) / 2;
    return math.max(-1, math.min(1, (v - mid) / ((hi - lo) / 2)));
end

-- ---------------------------------------------------------------- the pad, merged

---A pad's state: what XInput, DirectInput and the test driver hold, together. Buttons held by any; each axis the
---one pushed furthest.
function M.merge(...)
    local b, ax = {}, { lx = 0, ly = 0, rx = 0, ry = 0, lt = 0, rt = 0 };
    for i = 1, select('#', ...) do
        local src = select(i, ...);
        if src then
            for k, v in pairs(src.b or {}) do if v then b[k] = true; end end
            for k, v in pairs(src.ax or {}) do
                if ax[k] ~= nil and math.abs(v) > math.abs(ax[k]) then ax[k] = v; end
            end
        end
    end
    if M.triggerOn('l2', ax.lt) then b.l2 = true; end
    if M.triggerOn('r2', ax.rt) then b.r2 = true; end
    return b, ax;
end

---The left stick as D-pad directions (pushed past the dead zone).
function M.stickDirs(x, y, dead)
    dead = dead or 0.5;
    local d = {};
    if y > dead then d.up = true; elseif y < -dead then d.down = true; end
    if x > dead then d.right = true; elseif x < -dead then d.left = true; end
    return d;
end

return M;
