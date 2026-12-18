--[[
* XIHQ - controller mode: a gamepad plays the game with XIHQ on, its buttons XIHQ's (modules/pad/binds).
*
* Off until a pad's button is pressed (or a stick pushed): a keyboard and mouse player sees no change. Then, each
* frame, the pad is in one of four places (M.context):
*
*   field   you're in the world. The sticks are the game's (move, camera); every button is XIHQ's: confirm targets
*           and acts (talk, attack, a player's menu), cancel untargets, the D-pad cycles targets and party, L2 / R2
*           hold the cross hotbar (modules/pad/xbar), Start the Main Menu. The game never sees them, so none of its
*           own menus open (the command menu on confirm, its macro palettes on L2 / R2, its main menu).
*   windows one of XIHQ's windows has the pad (Start, Select, or one opening while you use the pad): the D-pad and left
*           stick move between its buttons, confirm presses one, X is its right-click, cancel closes it
*           (modules/pad/nav). The game sees nothing of the pad.
*   game    one of the game's own menus or an event has the keys (keys.bypass: NPC talk, a choice, Yes / No, the K.O.
*           box, the game's own main menu): the pad is the keyboard there, as XIHQ knows it: D-pad / left stick the
*           arrow keys, confirm Enter, cancel Esc. XIHQ's own boxes over them follow those keys as they follow the
*           keyboard's.
*   off     XIHQ is off (classic mode), its windows are off, or you're not in the world: the pad is the game's own.
*
* What the game reads is written in the input events (xinput_state, dinput_button): buttons XIHQ takes are taken
* out there. A DirectInput press the game saw always gets its release.
--]]

local input = require('modules.pad.input');
local debug = require('lib.debug');
local ffi   = require('ffi');

pcall(ffi.cdef, [[
typedef struct { uint16_t wButtons; uint8_t bLeftTrigger; uint8_t bRightTrigger;
    int16_t sThumbLX; int16_t sThumbLY; int16_t sThumbRX; int16_t sThumbRY; } xihq_xinput_gamepad;
typedef struct { uint32_t dwPacketNumber; xihq_xinput_gamepad Gamepad; } xihq_xinput_state;
]]);

local M = { S = nil, on = false, context = 'off' };
M.input = input;
M.vcursor = require('modules.pad.vcursor');

M.TAP = 0.45;            -- seconds: a shoulder button let go within this, with nothing else pressed, is a tap
M.TAP_L1 = 0.3;          -- LB's (auto-run): a quicker one; held longer, or the right stick moved, it's no tap
M.XI_FRESH = 0.5;        -- seconds an XInput state counts as the pad's (the game polls every frame)
M.DI_AFTER_XI = 2;       -- seconds after XInput input that DirectInput is ignored (one pad read both ways)
M.STICK_KEYS = 0.55;
M.LATE_EVERY = 3;        -- seconds: how often to look for a pad the game never read (plugged in after it started)     -- the left stick past this is an arrow key (game) or a D-pad press (windows)

-- Seams: set by XIHQ (modules/pad/wire), stand-ins in tests.
M.sys = {
    now = os.clock,
    on = function () return false; end,         -- XIHQ on and its windows on, logged in, in the world
    bypass = function () return false; end,     -- a game menu, an event or its chat line has the keys
    tap = function () end,                      -- (dik, polls) a key pressed for the game
    act = function () end,                      -- (id, ctx) an action (modules/pad/wire)
    navWanted = function () return false; end,  -- a window of XIHQ's wants the pad (opened while it's in use)
    probe = function () return false; end,      -- an XInput pad is plugged in (read by XIHQ itself, not the game)
    gameInvert = function (axis) return false; end, -- the game's camera has left / right ('x'), up / down ('y') reversed
    menu = function () return ''; end,          -- the game's menu with the focus
    event = function () return false; end,      -- an event (NPC talk, cutscene) runs
};

local L = {
    xi = nil,     -- { b, ax, t }: the XInput pad as last polled
    di = { b = {}, ax = {}, t = nil, ranges = {}, passed = {} },
    fake = {},    -- name -> { v, till }: the test driver's
    b = {}, ax = {}, prev = {},
    downAt = {}, used = {},
    keys = {},    -- dik -> true: keys held for the game this frame (context game)
};
M.L = L;

local function log(...) if debug.on then debug.log(...); end end

-- ---------------------------------------------------------------- reading the pad

---The pad the game reads by XInput, polled (b, ax from input.fromXInput).
function M.fromXInput(b, ax)
    L.xi = { b = b, ax = ax, t = M.sys.now() };
    M.xiPolls = (M.xiPolls or 0) + 1;
end

---A DirectInput field changed (its offset, its value).
function M.fromDInput(ofs, value)
    local profile = (M.S and rawget(M.S, 'profile')) or 'standard';
    if profile == 'auto' or not input.PROFILES[profile] then profile = 'standard'; end
    local now = M.sys.now();
    local di = L.di;
    if ofs == input.DI_POV then
        for _, d in ipairs({ 'up', 'down', 'left', 'right' }) do di.b[d] = nil; end
        for d in pairs(input.povDirs(value)) do di.b[d] = true; end
        di.t = now;
        return 'pov';
    end
    local btn = input.diButton(profile, ofs);
    if btn then
        di.b[btn] = (tonumber(value) or 0) >= 0x80 or nil;
        di.t = now;
        return btn;
    end
    local axis = input.DI_AXIS[ofs];
    local to = axis and input.PROFILES[profile].axes[axis];
    if to then
        di.ranges[axis] = di.ranges[axis] or {};
        local v = input.axisValue(di.ranges[axis], value);
        if to == 'ly' or to == 'ry' then v = -v; end   -- DirectInput's Y grows downward
        di.ax[to] = v;
        di.t = now;
        return to;
    end
    return nil;
end

---The test driver holds a button or axis (name: input.name; v: 1 for a button, -1..1 an axis) for secs.
function M.fake(name, v, secs)
    local n = input.name(name);
    if not n then return false, ('no pad button or stick "%s"'):format(tostring(name)); end
    L.fake[n] = { v = v or 1, till = M.sys.now() + (secs or 0.12) };
    return true;
end

---Every button and axis the test driver holds let go.
function M.unfake() L.fake = {}; end

local function fakeSrc(now)
    local b, ax = {}, {};
    for n, f in pairs(L.fake) do
        if now >= f.till then L.fake[n] = nil;
        elseif input.IS_BUTTON[n] then b[n] = f.v ~= 0;
        else ax[n] = f.v; end
    end
    return { b = b, ax = ax };
end
M.fakeSrc = function () return fakeSrc(M.sys.now()); end

-- ---------------------------------------------------------------- what the game sees

---Whether XIHQ's camera takes the right stick (camera.padTakes): the game's copy is then centred, so the game's own
---camera doesn't turn by it as well.
M.cameraTakes = function ()
    local cam = package.loaded['modules.camera.init'];
    return cam ~= nil and cam.padTakes ~= nil and cam.padTakes() == true;
end

-- "Use the game's targeting" (settings ui.game_target; set by XIHQ): in the field the D-pad's left / right, with no
-- shoulder button held, go to the game (its own targeting), not to XIHQ's controls.
M.gameTargets = function () return false; end

local function shoulder(b) return b and (b.l1 or b.r1 or b.l2 or b.r2) and true or false; end

---Whether the game gets the D-pad's left / right now (the field, the game's targeting on, no shoulder held, HUD
---focus off).
function M.passesLR()
    if M.context ~= 'field' or not M.on or M.capturing then return false; end
    if M.hudfocus and M.hudfocus.on then return false; end
    local ok, on = pcall(M.gameTargets);
    return ok and on == true and not shoulder(L.b);
end

---Which buttons the game doesn't see now (a set), whether the sticks are kept from it too, and the right stick
---alone (the pad's cursor, or XIHQ's camera, has it).
function M.hidden()
    local c = M.context;
    if M.capturing then c = 'windows'; end
    local all = {};
    for _, b in ipairs(input.BUTTONS) do all[b] = true; end
    if c == 'off' or not M.on then
        -- XIHQ on with the pad not turned off: no button of it reaches the game, not even the first press (before
        -- controller mode is on): the game's own Select put its log window in focus, and the pad went to it
        local okOn, on = pcall(M.sys.on);
        if okOn and on and not (M.S and rawget(M.S, 'enabled') == false) then return all, false, false; end
        return {}, false, false;
    end
    if c == 'field' then
        if M.passesLR() then all.left, all.right = nil, nil; end
        local okC, cam = pcall(M.cameraTakes);
        -- the right stick: the cursor's or XIHQ's camera's (all of it); LB held: its up / down (the zoom), its
        -- left / right still the game's camera's turn ('y')
        if M.vcursor.on == true or (okC and cam == true) then return all, false, true; end
        return all, false, L.lbStick == true and 'y' or false;
    end
    if c == 'windows' then return all, false, true; end   -- XIHQ's windows: the left stick still walks (as XIV's)
    return all, true, true;   -- game (the pad is the keyboard there)
end

---The right stick turned over on axis 'x' (left / right) or 'y' (up / down) for the game's camera, so it goes as
---the pad's own setting says (invert_x / invert_y: on unless turned off; the mouse has its own). The game's
---camera setting (reversed left/right, up/down: what the mouse's invert is kept as) turns the stick too: flipped
---only when the two differ. Only while controller mode is on.
M.gameInv, M.gameInvAt = {}, {};
function M.invert(axis)
    if not M.on or M.context == 'off' then return false; end
    local want = not (M.S and rawget(M.S, 'invert_' .. axis) == false);
    local now, at = M.sys.now(), M.gameInvAt[axis];
    if not at or now - at > 0.5 or now < at then   -- (read twice a second at most)
        local ok, game = pcall(M.sys.gameInvert, axis);
        M.gameInv[axis], M.gameInvAt[axis] = ok and game == true, now;
    end
    return want ~= M.gameInv[axis];
end
function M.invertX() return M.invert('x'); end
function M.invertY() return M.invert('y'); end

---xinput_state: the pad read; the game's copy (e.state_modified) without what XIHQ takes, the test driver's added,
---the right stick turned over (M.invert).
function M.xinput_state(e)
    local raw = e.state;
    if raw == nil then return; end
    local okR, g = pcall(function () return ffi.cast('xihq_xinput_state*', raw).Gamepad; end);
    if not okR or g == nil then return; end
    local b, ax = input.fromXInput(g.wButtons, g.bLeftTrigger, g.bRightTrigger, g.sThumbLX, g.sThumbLY, g.sThumbRX, g.sThumbRY);
    M.fromXInput(b, ax);
    local out = e.state_modified;
    if out == nil then return; end
    pcall(function ()
        local og = ffi.cast('xihq_xinput_state*', out).Gamepad;
        local f = fakeSrc(M.sys.now());
        if next(f.b) or next(f.ax) then input.addXInput(og, f.b, f.ax); end
        local hide, sticks, right = M.hidden();
        input.maskXInput(og, hide, sticks);
        if M.invertX() then og.sThumbRX = input.flipXInput(og.sThumbRX); end
        if M.invertY() then og.sThumbRY = input.flipXInput(og.sThumbRY); end
        if right == 'y' then og.sThumbRY = 0; elseif right then og.sThumbRX, og.sThumbRY = 0, 0; end
    end);
end

---dinput_button: one field of a DirectInput pad. True when the game isn't to see it.
function M.dinput_button(e)
    local ofs, value = tonumber(e.button), tonumber(e.state);
    if not ofs then return false; end
    if L.xi and M.sys.now() - L.xi.t < M.DI_AFTER_XI then return false; end   -- an XInput pad: read there
    local what = M.fromDInput(ofs, value);
    if not what then return false; end
    local hide, sticks, right = M.hidden();
    local isAxis = input.IS_AXIS[what];
    local passed = L.di.passed;
    local pressing;
    if what == 'pov' then pressing = next(input.povDirs(value)) ~= nil;
    elseif isAxis then pressing = nil;
    else pressing = (value or 0) >= 0x80; end
    local take;
    if isAxis then
        take = sticks or (right == 'y' and what == 'ry') or (right == true and (what == 'rx' or what == 'ry'));
    elseif what == 'pov' then
        take = hide.up == true;
        if take and not hide.left then
            -- the game's targeting: only its left / right reach the game (up / down stay XIHQ's)
            local lr = input.povLR(value);
            if pcall(function () e.state = lr; end) or pcall(function () e.state = 0xFFFFFFFF; end) then
                take = false;
            end
        end
    else
        take = hide[what] == true;
    end
    if pressing == false and passed[ofs] then take = false; end   -- a press the game saw gets its release
    if pressing ~= nil then passed[ofs] = (not take and pressing) or nil; end
    if ((what == 'ry' and M.invertY()) or (what == 'rx' and M.invertX())) and not take then
        local r = L.di.ranges[input.DI_AXIS[ofs]];
        local flipped = input.flipDInput(value, r);
        if flipped and pcall(function () e.state = flipped; end) then return false; end
    end
    if take and isAxis then
        -- (kept as its centre, not blocked: a stick held as it was taken would stay held for the game)
        local r = L.di.ranges[input.DI_AXIS[ofs]];
        if r and pcall(function () e.state = (r.lo or 0) < 0 and 0 or ((r.hi or 0) > 255 and 32767 or 127); end) then
            return false;
        end
    end
    return take == true;
end

---dinput_state: the pad's whole state as the game polls it; its hat (the D-pad) centred while XIHQ takes it.
function M.dinput_state(e)
    if not M.on then return; end
    if L.xi and M.sys.now() - L.xi.t < M.DI_AFTER_XI then return; end
    local hide = M.hidden();
    if hide.up then
        if hide.left then pcall(function () e.pov = -1; end);
        else pcall(function () e.pov = input.povLR(e.pov); end); end   -- (the game's targeting: its left / right)
    end
end

-- ---------------------------------------------------------------- the frame

M.CTX_LOG = nil;

---Where the pad is now (see the top of this file).
function M.whereNow()
    if not M.on then return 'off'; end
    local okOn, on = pcall(M.sys.on);
    if not okOn or not on then return 'off'; end
    local nav = M.nav;
    local okB, by = pcall(M.sys.bypass);
    by = okB and by;
    if nav and nav.gameReturn then nav.gameReturn(by); end   -- (its window closed: back to the game's menu)
    -- (a game menu up with only windows that follow its cursor left, the Moogle's menu after its Delivery Box
    -- closed: the pad is the game's keys again)
    if nav and nav.wants() and not (by and nav.onlyGameKeys and nav.onlyGameKeys()) then return 'windows'; end
    if by then return 'game'; end
    return 'field';
end

-- the order presses are handled in a frame: the triggers first (a face button pressed with L2 is the cross hotbar's)
-- (the modifiers first: a chord pressed in one frame reads as the chord)
local ORDER = { 'l2', 'r2', 'l1', 'r1' };
for _, n in ipairs(input.BUTTONS) do
    if n ~= 'l2' and n ~= 'r2' and n ~= 'l1' and n ~= 'r1' then ORDER[#ORDER + 1] = n; end
end

local GAME_KEYS = { up = 0xC8, down = 0xD0, left = 0xCB, right = 0xCD, a = 0x1C, b = 0x01 };

M.PUSH = 0.5;   -- a stick pushed this far, from rest (inside STICK_DEAD), is the pad picked up
local STICKS = { 'lx', 'ly', 'rx', 'ry' };

---Whether the pad was picked up this frame (issue 16: a pad plugged in and left alone never turns controller mode
---on, hides the mouse or keeps the pad "in use"): a button pressed, or a stick pushed past M.PUSH from rest.
--- * A stick held out, drifting or sitting off centre counts once at most, till it's back inside STICK_DEAD.
--- * The pad (re)appearing (the game's first XInput read since load or since it was unplugged; a DirectInput axis's
---   first value): what it holds then was held before, no press: its buttons are "stuck" (no press, no release,
---   till let go) and its sticks out (till at rest). A misread axis (one resting at an end), a worn trigger, a
---   button held down as the game starts: none of them ever counts.
--- pressed / released (edges) lose the stuck buttons. xi: the XInput state this frame (nil: none fresh).
local function padMoved(b, ax, xi, pressed, released)
    local di = L.di;
    -- (XInput reads the whole pad each time; DirectInput's fields come as they change: a button's first is a press)
    local came = xi ~= nil and not L.xiWas;
    L.xiWas = xi ~= nil;
    L.stuck, L.stickOut, L.diAxSeen = L.stuck or {}, L.stickOut or {}, L.diAxSeen or {};
    if came then
        for n, v in pairs(xi.b or {}) do if v then L.stuck[n] = true; end end
        local names = {};
        for n in pairs(L.stuck) do names[#names + 1] = n; end
        if #names > 0 then table.sort(names); log('pad: held as it came, not pressed: %s', table.concat(names, ' ')); end
    end
    for n in pairs(L.stuck) do
        if not b[n] then L.stuck[n] = nil; released[n] = nil;   -- (let go: nothing fires; pressed again: a press)
        else pressed[n] = nil; end
    end
    local moved = next(pressed) ~= nil;
    for _, k in ipairs(STICKS) do
        local v = math.abs(ax[k] or 0);
        local first = di.ax[k] ~= nil and not L.diAxSeen[k];
        if di.ax[k] ~= nil then L.diAxSeen[k] = true; end
        if came or first then L.stickOut[k] = v >= input.STICK_DEAD or nil;   -- (as it came: no push)
        elseif v < input.STICK_DEAD then L.stickOut[k] = nil;
        elseif v >= M.PUSH and not L.stickOut[k] then
            L.stickOut[k] = true;   -- (out: not again till it's back at rest)
            moved = true;
        end
    end
    return moved;
end

---The buttons pressed this frame and let go (sets), from the pad's state now.
local function edges(b)
    local pressed, released = {}, {};
    for _, n in ipairs(input.BUTTONS) do
        if b[n] and not L.prev[n] then pressed[n] = true; end
        if L.prev[n] and not b[n] then released[n] = true; end
    end
    return pressed, released;
end

M.binds = nil;   -- modules/pad/binds (set in init)
M.xbar = nil;    -- modules/pad/xbar
M.nav = nil;     -- modules/pad/nav

---A press in the field: what it does, by the shoulder buttons held with it.
local function fieldPress(n, b, pressed)
    local binds, xbar = M.binds, M.xbar;
    -- L1 and R1 pressed in one frame: the pair was read with L1
    if n == 'r1' and pressed and pressed.l1 and not (b.l2 or b.r2) then return nil; end
    -- the cross hotbar: L2 / R2 held
    if (b.l2 or b.r2) and n ~= 'l2' and n ~= 'r2' then
        local mod = b.l2 and 'l2' or 'r2';
        local id = binds.find(mod .. '+' .. n) or binds.find((mod == 'l2' and 'r2' or 'l2') .. '+' .. n);
        if id and (n == 'l1' or n == 'r1' or n == 'select' or n == 'start' or n == 'l3' or n == 'r3') then
            return id;
        end
        if xbar and xbar.press(n) then return nil; end
        return id;
    end
    if n == 'l2' or n == 'r2' then
        if xbar then xbar.trigger(n, true, b); end
        return nil;
    end
    for _, mod in ipairs({ 'l1', 'r1' }) do
        if b[mod] and n ~= mod then
            L.used[mod] = true;
            if n == 'l1' or n == 'r1' then L.used[n] = true; end   -- L1 + R1: neither is a tap
            if mod == 'r1' and xbar and xbar.pickSet(n) then return nil; end   -- R1 + a button: that cross hotbar set
            local id = binds.find(binds.chord(mod, n));
            if id then return id; end
            return nil;
        end
    end
    if n == 'l1' or n == 'r1' then
        L.used[n] = nil;   -- a tap, or a modifier: known when it's let go
        return nil;
    end
    if (n == 'left' or n == 'right') and not shoulder(b) then
        local okG, game = pcall(M.gameTargets);
        if okG and game == true then return nil; end   -- the game's own targeting has them
    end
    return binds.find(n);
end

local function fieldRelease(n, b, now)
    if n == 'l2' or n == 'r2' then
        if M.xbar then M.xbar.trigger(n, false, b); end
        return nil;
    end
    if (n == 'l1' or n == 'r1') and not L.used[n] and not b.l2 and not b.r2 then
        local other = n == 'l1' and 'r1' or 'l1';
        local tap = n == 'l1' and M.TAP_L1 or M.TAP;
        if not b[other] and now - (L.downAt[n] or now) <= tap then return M.binds.find(n); end
    end
    return nil;
end

-- ---------------------------------------------------------------- picking a button (the Controller page)

---Listens for the next button (or pair) pressed for a control.
function M.startCapture(id, slot)
    M.capturing, M.captureNote, L.capMods = id, nil, nil;
    M.captureSlot = slot or 1;
    M.captureAt, M.captureSeenAt = M.sys.now(), M.sys.now();
end

-- A pick nobody can see is dropped: its row not drawn for CAPTURE_UNSEEN seconds (the settings closed, another
-- page), or no button for CAPTURE_MAX. Left running, the game got no button or right stick, and the next button
-- pressed took a control from its owner (review H4, 2026-12-14).
M.CAPTURE_UNSEEN, M.CAPTURE_MAX = 0.5, 10;

---The Controller page drew the row being picked (each frame it does).
function M.captureShown() M.captureSeenAt = M.sys.now(); end

---Drops a pick gone stale (above). True when it did.
function M.captureStale()
    if not M.capturing then return false; end
    local now = M.sys.now();
    if now - (M.captureSeenAt or now) <= M.CAPTURE_UNSEEN and now - (M.captureAt or now) <= M.CAPTURE_MAX then
        return false;
    end
    M.capturing, M.captureNote, L.capMods = nil, nil, nil;
    return true;
end

local MODS = { l1 = true, r1 = true, l2 = true, r2 = true };

-- A press while picking: a button with the shoulder held before it, or a shoulder let go alone.
local function capture(pressed, released, b)
    local binds = M.binds;
    local function done(key)
        local id = M.capturing;
        M.capturing, L.capMods = nil, nil;
        if key == nil then M.captureNote = 'Kept as it was.'; return; end
        local moved = binds.assign(id, key, M.captureSlot or 1);
        local fam = M.family and M.family() or 'xbox';
        M.captureNote = moved and ('%s is on %s now; %s has none.'):format(binds.byId[id].label, binds.label(binds.chord(key) or '', fam), moved)
            or nil;
    end
    if pressed.start then done(nil); return; end
    if pressed.select then done(''); return; end
    for _, n in ipairs(input.BUTTONS) do
        if pressed[n] then
            if MODS[n] then
                L.capMods = L.capMods or {};
                L.capMods[n] = { alone = true };
                for m in pairs(L.capMods) do if m ~= n then L.capMods[m].alone = false; end end
            else
                local mod;
                for _, m in ipairs({ 'l2', 'r2', 'l1', 'r1' }) do if b[m] then mod = m; break; end end
                done(mod and (mod .. '+' .. n) or n);
                return;
            end
        end
    end
    for m in pairs(L.capMods or {}) do
        if released[m] then
            local other;
            for o in pairs(L.capMods) do if o ~= m and b[o] then other = o; end end
            if other then done(other .. '+' .. m); return; end   -- L1 held, R1 pressed and let go: L1+R1
            if L.capMods[m].alone and m ~= 'l2' and m ~= 'r2' then done(m); return; end
            L.capMods[m] = nil;
        end
    end
end

---Every frame (d3d_present, before the windows are drawn).
-- The game looks for pads only as it starts, and only with its gamepad option on (modules/pad/gamesetting): a pad
-- it never reads XIHQ doesn't get either (it reads the pad through the game's reads). Said once (onLate), while
-- nothing of a pad has come in.
local function lateCheck(now)
    if M.on or M.lateSaid or (M.xiPolls or 0) > 0 or L.di.t then return; end
    if M.lateAt and now < M.lateAt then return; end
    M.lateAt = now + M.LATE_EVERY;
    if not M.sys.on() then return; end
    local ok, found = pcall(M.sys.probe);
    if ok and found then
        M.lateSaid = true;
        log('pad: an XInput pad is plugged in but the game never read one');
        if M.onLate then pcall(M.onLate); end
    end
end

---The pad in use: the mouse cursor hidden (Windows', XIHQ's, ImGui's: modules/ui/cursor padHidden, as B with nothing
---left gives), until the mouse moves or clicks (modules/pad/nav mouseSeen). Not while the pad's own cursor is on.
---XIHQ off (or classic) with it hidden by the pad: shown again. used: the pad picked up this frame (padMoved: a
---press, a stick pushed from rest; not a stick held or drifting), XIHQ on.
function M.hideMouse(used)
    local cur = package.loaded['modules.ui.cursor'];
    if not cur then return; end
    if used and not (M.vcursor and M.vcursor.on) then
        if not cur.padHidden then cur.padHidden = true; M.hidMouse = true; end
    elseif M.context == 'off' and M.hidMouse then
        M.hidMouse = nil;
        if cur.padHidden then cur.padHidden = false; pcall(cur.release); end
    end
end

---The windows a HUD element opened all closed (ctx back to 'field'): HUD focus again, on that element (gone: its
---start). Not when the mouse or keyboard was used meanwhile, the pad's cursor is on, or the pad went elsewhere
---(an event, off).
function M.hudBack(ctx, now)
    local r = M.hudReturn;
    if not r or ctx == 'windows' then return false; end
    M.hudReturn = nil;
    local hf = M.hudfocus;
    local other = M.nav and tonumber(M.nav.otherAt) or -1;
    if ctx ~= 'field' or not hf or (M.vcursor and M.vcursor.on) or other > r.at then return false; end
    hf.toggle(true);
    hf.sel = r.sel;   -- (found again by its id and place as the HUD is drawn; gone: the start)
    log('pad: back to the HUD at %s', tostring(r.sel.id));
    return true;
end

M.LOG_MENU, M.LOG_EVERY = 'logwindo', 0.5;

---Backstop: the game's log window (hidden: XIHQ's chat is the log) has the focus while XIHQ is on, outside an event:
---Esc to the game, which takes it back (and the pad isn't left with the game). True when it did.
function M.dropLog(now)
    local okOn, on = pcall(M.sys.on);
    if not okOn or not on then return false; end
    local okM, menu = pcall(M.sys.menu);
    if not okM or menu ~= M.LOG_MENU then return false; end
    local okE, ev = pcall(M.sys.event);
    if okE and ev then return false; end   -- (an event's waiting line is the log's)
    if M.logAt and now - M.logAt < M.LOG_EVERY and now >= M.logAt then return false; end
    M.logAt = now;
    log("pad: the game's log window had the focus: Esc to the game");
    pcall(M.sys.tap, 0x01, 2);
    return true;
end

function M.tick()
    M.ticks = (M.ticks or 0) + 1;
    local now = M.sys.now();
    M.captureStale();
    lateCheck(now);
    M.dropLog(now);
    local xi = (L.xi and now - L.xi.t < M.XI_FRESH) and L.xi or nil;
    local b, ax = input.merge(xi, L.di, fakeSrc(now));
    if debug.on then   -- (/xihq camtrace: the camera a frame, modules/pad/camtrace)
        local okT, ct = pcall(require, 'modules.pad.camtrace');
        if okT then pcall(ct.frame, now, L.xi and L.xi.t, ax); end
    end
    L.b, L.ax = b, ax;
    local pressed, released = edges(b);
    local moved = padMoved(b, ax, xi, pressed, released);   -- (stuck buttons out of pressed / released)
    if not M.on and moved and (not M.S or rawget(M.S, 'enabled') ~= false) then
        M.on = true;
        M.seenVia = xi and 'XInput' or (next(L.fake) and 'test') or 'DirectInput';
        log('pad: controller mode on (%s)', M.seenVia);
        if M.onStart then pcall(M.onStart, M.seenVia); end
    end
    if M.S and rawget(M.S, 'enabled') == false then M.on = false; end
    local was = M.context;
    M.context = M.whereNow();
    if M.context ~= was then
        log('pad: %s -> %s', was, M.context);
        L.keys = {};
        -- what's held as it changes was pressed for the context before: not the game's keys till let go (B that
        -- closed XIHQ's Mog Safe window, still down as the Moogle's menu had the keys again, was the game's Esc
        -- held: it closed the Moogle's menus too; A that talked to an NPC, its Enter on the first line)
        -- (held the frame before too: a press in this very frame, the first that turned the pad on, is the game's)
        L.carry = {};
        for n, v in pairs(b) do if v and L.prev[n] then L.carry[n] = true; end end
        if M.xbar then M.xbar.reset(); end
        if M.nav and was == 'windows' then
            M.nav.leave();
            -- (no window left for it, or only ones that follow the game's cursor: not left "here")
            if M.nav.away and (not M.nav.wants() or M.context == 'game' and M.nav.onlyGameKeys and M.nav.onlyGameKeys()) then
                M.nav.away();
            end
        end
        if M.nav and M.context == 'windows' then M.nav.enter(); end
    end
    for n in pairs(pressed) do L.downAt[n] = now; end
    if moved then M.padAt = now; end   -- (the pad's hints show while it's what's in use)
    M.hideMouse(M.context ~= 'off' and moved);
    -- XIHQ hidden for a screenshot (modules/ui/hideall): a button XIHQ would act on only shows it again (sticks
    -- still move; in the game's own menus the pad is the game's)
    local hidden = package.loaded['modules.ui.hideall'];
    if hidden and hidden.hidden and next(pressed) and M.context ~= 'off' and M.context ~= 'game' then
        hidden.show();
        for n in pairs(pressed) do L.used[n] = true; end   -- (its release fires nothing either)
        L.prev = b;
        return {};
    end
    if M.capturing then
        capture(pressed, released, b);
        L.prev = b;
        return {};
    end
    if M.assign and M.assign(b, pressed) then   -- (Set to cross hotbar: the bar has the pad)
        L.palHeld = {};
        for k, v in pairs(b) do if v then L.palHeld[k] = true; end end
        L.prev = b;
        return {};
    end
    -- what was held as the palette ended (L2 + up, placing): nobody else's till let go, its release either
    local raw = b;
    if L.palHeld and next(L.palHeld) then
        local kept = {};
        for k, v in pairs(b) do if not L.palHeld[k] then kept[k] = v; end end
        for k in pairs(L.palHeld) do
            if not b[k] then L.palHeld[k] = nil; end
            pressed[k], released[k] = nil, nil;
        end
        b = kept;
    end
    local ctx = M.context;
    -- LB + R3: the pad's cursor on / off (any context but off); while it's on, A and X are its clicks
    local vc = M.vcursor;
    if ctx ~= 'off' then
        if pressed.r3 and b.l1 then
            vc.toggle();
            local cur = package.loaded['modules.ui.cursor'];
            if cur and vc.on then cur.padHidden = false; end   -- (the pad's cursor shows)
            pressed.r3, L.used.l1, L.vcChord = nil, true, true;
            if M.nav and M.nav.shoulder then M.nav.shoulder.l1 = false; end
        end
        if L.vcChord and released.r3 then released.r3, L.vcChord = nil, nil; end
        if vc.on then
            vc.frame(ax, pressed, released);
            pressed.a, pressed.x, released.a, released.x = nil, nil, nil, nil;
        end
    elseif vc.on then
        vc.toggle(false);
    end
    local fire = {};
    -- LB held in the field: the right stick's up / down zooms (in proportion); its left / right still turns the
    -- camera (a diagonal does both); either makes LB a modifier, not its tap (auto-run)
    local hold = ctx == 'field' and b.l1 == true and not vc.on;
    if hold then
        local ry = ax.ry or 0;
        if math.abs(ry) > input.STICK_DEAD then
            L.used.l1 = true;
            local dt = math.max(0, math.min(0.1, now - (L.zoomAt or now)));
            local k = (math.abs(ry) - input.STICK_DEAD) / (1 - input.STICK_DEAD);
            if M.zoom and dt > 0 then pcall(M.zoom, (ry > 0 and 1 or -1) * k * M.zoomRate() * dt); end
        end
        if math.abs(ax.rx or 0) > input.STICK_DEAD then L.used.l1 = true; end
    end
    L.zoomAt = now;
    if hold ~= (L.lbStick == true) then
        L.lbStick = hold;
        if M.camHold then pcall(M.camHold, hold); end
    end
    local hf = M.hudfocus;
    if hf and hf.on and (ctx ~= 'field' or vc.on) then
        -- A on a HUD element opened a window (the map, the journal, a menu): backed out of with B (or closed), the
        -- hand goes back where it was (M.hudReturn)
        if ctx == 'windows' and not vc.on and hf.sel then
            local s = hf.sel;
            M.hudReturn = { sel = { id = s.id, x = s.x, y = s.y, w = s.w, h = s.h, group = s.group }, at = now };
        end
        hf.toggle(false);
    end
    M.hudBack(ctx, now);
    if ctx == 'field' and hf and hf.on then   -- HUD focus: the D-pad, A, X are its; Select, B, Start leave
        local left = hf.frame(b, ax, pressed);
        if left == 'start' then fire[#fire + 1] = 'menu'; end
    elseif ctx == 'field' then
        for _, n in ipairs(ORDER) do
            if pressed[n] then local id = fieldPress(n, b, pressed); if id then fire[#fire + 1] = id; end end
        end
        for _, n in ipairs(input.BUTTONS) do
            if released[n] then local id = fieldRelease(n, b, now); if id then fire[#fire + 1] = id; end end
        end
    elseif ctx == 'game' then
        -- the keyboard's keys, held while the button (or the left stick) is
        local keys = {};
        local st = input.stickDirs(ax.lx or 0, ax.ly or 0, M.STICK_KEYS);
        local carry = L.carry or {};
        for n in pairs(carry) do if not b[n] then carry[n] = nil; end end
        for n, k in pairs(GAME_KEYS) do if (b[n] and not carry[n]) or st[n] then keys[k] = true; end end
        L.keys = keys;
    elseif ctx == 'windows' then
        M.nav.frame(b, ax, pressed, released);
    end
    L.prev = raw;
    -- the press, for an uncovered-menu report (lib/lastinput): the button and what it did
    for _, n in ipairs(input.BUTTONS) do
        if pressed[n] then
            pcall(function () require('lib.lastinput').note('pad', n, fire[1] or ctx); end);
            break;
        end
    end
    for _, id in ipairs(fire) do
        log('pad: %s', id);
        local ok, err = pcall(M.sys.act, id, ctx);
        if not ok then debug.log('pad: %s failed: %s', id, tostring(err)); end
    end
    return fire;
end

---key_state, before XIHQ reads the keys: the pad's keys (context game), as the keyboard's.
function M.keyState(p)
    if M.context ~= 'game' then return; end
    for k in pairs(L.keys) do p[k] = 0x80; end
end

---The pad's state now (b, ax).
function M.state() return L.b, L.ax; end

---Whether controller mode is on (a pad has been used).
function M.active() return M.on == true; end

-- Input mode (the switch atop XIHQ Configuration, a keybind, /xihq pad mode): 'mouse' (the HUD the mouse and
-- keyboard's: the keyboard hotbars) or 'pad' (the pad's: the cross hotbar). nil until the "Gamepad detected"
-- prompt is answered (modules/pad/padask): the mouse's meanwhile. Either way the pad moves and turns the camera.
M.INPUT_MODES = { 'mouse', 'pad' };

function M.inputMode()
    local v = M.S and rawget(M.S, 'input_mode');
    if v == 'mouse' or v == 'pad' then return v; end
    if v == 'auto' then   -- (the Auto-detect there was: the pad's once one is here, the mouse's till then)
        if M.on ~= true then return 'mouse'; end
        M.S.input_mode = 'pad';
        if M.save then pcall(M.save); end
        M.modeChanged('pad');
        return 'pad';
    end
    return nil;
end

---The input mode changed (to 'pad' or 'mouse'), however it was: the pad's hold on the windows ends at once (its
---place, ImGui's nav, HUD focus, the bar's side; what it holds kept till let go), so the mouse has them. To the pad
---with windows open: the pad goes to them.
function M.modeChanged(to)
    local real = package.loaded['modules.pad.nav'];
    if type(real) == 'table' and real ~= M.nav then real.focusRect, real.cur, real.focusTo = nil, nil, nil; end
    local nav = M.nav or real;
    if type(nav) == 'table' then
        nav.focusRect, nav.cur, nav.focusTo = nil, nil, nil;   -- (the hand isn't left where the mouse last clicked)
        nav.clickNow, nav.rightNow, nav.yNow = false, false, false;
        if M.context == 'windows' and nav.leave then pcall(nav.leave); end
        if nav.away then nav.away(); end
        if M.context == 'windows' then M.context = 'field'; end
    end
    local hf = package.loaded['modules.pad.hudfocus'];
    if type(hf) == 'table' and hf.off then pcall(hf.off); end
    if M.xbar and M.xbar.reset then pcall(M.xbar.reset); end
    L.keys = {};
    L.palHeld = {};
    for k, v in pairs(L.b or {}) do if v then L.palHeld[k] = true; end end
    if to == 'pad' and M.on == true and type(nav) == 'table' and nav.go then pcall(nav.go); end
    if debug.on then debug.log('pad: input mode %s: the pad left the windows', tostring(to)); end
end

function M.setInputMode(v)
    if not M.S or not (v == 'mouse' or v == 'pad') then return false; end
    local was = rawget(M.S, 'input_mode');
    M.S.input_mode = v;
    -- Gamepad mode chosen (the Settings switch, its key, the prompt) turns the controller on: left off
    -- (/xihq pad off), the pad stayed ignored in Gamepad mode (no zoom, no auto-run from standing).
    if v == 'pad' and rawget(M.S, 'enabled') == false then M.S.enabled = true; end
    if M.save then pcall(M.save); end
    if was ~= v then M.modeChanged(v); end
    return true;
end

---Controller mode on or off (/xihq pad on|off): on is Gamepad mode (the cross hotbar), off Mouse mode; saved.
function M.setEnabled(on)
    if type(M.S) ~= 'table' then return false; end
    M.S.enabled = on == true;
    if not M.S.enabled then M.on = false; end
    M.setInputMode(on and 'pad' or 'mouse');
    if M.save then pcall(M.save); end
    return true;
end

---/xihq pad's chat line: on or off, the input mode, a pad in use or not.
function M.describe()
    local mode = M.inputMode() == 'pad' and 'Gamepad mode' or 'Mouse mode';
    if type(M.S) == 'table' and rawget(M.S, 'enabled') == false then return ('Controller off: %s.'):format(mode); end
    return ('Controller on: %s, %s.'):format(mode, M.on and ('in use (' .. tostring(M.seenVia) .. ')') or 'waiting for a pad');
end

---The quick switch: to Gamepad from the mouse's HUD, else to Mouse & keyboard. Returns the new mode.
function M.flipInputMode()
    local to = M.inUse() and 'mouse' or 'pad';
    M.setInputMode(to);
    return to;
end

M.ZOOM_RATE = 20;   -- LB + the right stick at full tilt: wheel notches a second (about the whole range in one)
---The zoom's speed (Controller > Zoom speed: notches a second at full tilt).
function M.zoomRate()
    local v = tonumber(M.S and rawget(M.S, 'zoom_rate'));
    return v and math.max(2, math.min(60, v)) or M.ZOOM_RATE;
end

---Whether the HUD is the pad's: Gamepad mode (and the pad on); Mouse & keyboard (or not chosen yet): never.
function M.inUse()
    if M.inputMode() == 'pad' then return not M.S or rawget(M.S, 'enabled') ~= false; end
    return false;
end

M.PICKER_AFTER = 0.12;   -- seconds R1 is held before CHANGE SET shows (a tap steps the set)
---Whether CHANGE SET is up: R1 held alone in the field.
function M.picking()
    if M.on ~= true or M.context ~= 'field' then return false; end
    local b = L.b or {};
    if not b.r1 or b.l2 or b.r2 or b.l1 then return false; end
    return M.sys.now() - ((L.downAt or {}).r1 or M.sys.now()) >= M.PICKER_AFTER;
end

function M.reset()
    L.xi, L.di = nil, { b = {}, ax = {}, t = nil, ranges = {}, passed = {} };
    L.fake, L.b, L.ax, L.prev, L.downAt, L.used, L.keys = {}, {}, {}, {}, {}, {}, {};
    L.palHeld, L.stickOut, L.stuck, L.diAxSeen, L.xiWas = nil, nil, nil, nil, nil;
    M.on, M.context = false, 'off';
end

return M;
