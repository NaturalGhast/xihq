-- Tests for the camera: the orbit maths, and mouselook run against stand-ins for game memory, the cursor,
-- the mouse buttons and the game's auto-run.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end
local function near(a, b, what, tol)
    if math.abs(a - b) > (tol or 1e-4) then
        error(('%s: expected %.5f, got %.5f'):format(what or 'value', b, a), 2);
    end
end

local ffi = require('ffi');
local orbit = require('modules.camera.orbit');

-- ---------------------------------------------------------------- orbit maths
test('angles and position round-trip', function ()
    local focal = { x = 10, y = -5, z = 2 };
    local p = orbit.position(focal, 0.7, 0.3, 8);
    local yaw, pitch, dist = orbit.angles(p, focal);
    near(yaw, 0.7, 'yaw'); near(pitch, 0.3, 'pitch'); near(dist, 8, 'dist');
end);

test('turn keeps the distance and clamps pitch', function ()
    local focal = { x = 0, y = 0, z = 0 };
    local cam = orbit.position(focal, 0, 0.2, 10);
    local p, yaw, pitch = orbit.turn(cam, focal, 0.5, 5, -0.3, 1.2);
    near(yaw, 0.5, 'yaw'); near(pitch, 1.2, 'pitch clamped');
    local _, _, dist = orbit.angles(p, focal);
    near(dist, 10, 'dist');
end);

test('angle difference wraps', function ()
    near(orbit.angleDiff(0.1, 2 * math.pi - 0.1), 0.2, 'across zero');
    near(orbit.angleDiff(-3.1, 3.1), 2 * math.pi - 6.2, 'across pi');
end);

-- ---------------------------------------------------------------- stand-ins
_G.T = function (t) return t; end
package.loaded['common'] = true;

-- Game memory: a camera struct at 0x5000, found through a slot at 0x4000; connected flag at 0x4100.
local mem = { f = {}, u32 = { [0x4000] = 0x5000 }, u8 = { [0x4100] = 1 } };
-- The game stores height growing downwards; these take and give Z up.
local function setCam(p, f)
    mem.f[0x5044], mem.f[0x5048], mem.f[0x504C] = p.x, -p.z, p.y;
    mem.f[0x5050], mem.f[0x5054], mem.f[0x5058] = f.x, -f.z, f.y;
end
local function getCam()
    return { x = mem.f[0x5044], z = -mem.f[0x5048], y = mem.f[0x504C] },
           { x = mem.f[0x5050], z = -mem.f[0x5054], y = mem.f[0x5058] };
end
local function gameAngles() local c, f = getCam(); return orbit.angles(c, f); end

_G.ashita = {
    memory = {
        find = function (_, _, sig)
            if sig:find('^83C404') then return 0x3000; end
            if sig:find('^80A0B2') then return 0x3100; end
            return 0;
        end,
        read_uint32 = function (a)
            if a == 0x3010 then return 0x4000; end
            if a == 0x3100 then return 0x4100; end
            return mem.u32[a] or 0;
        end,
        read_uint8 = function (a) return mem.u8[a] or 0; end,
        read_float = function (a) return mem.f[a] or 0; end,
        write_float = function (a, v) mem.f[a] = v; end,
        read_uint16 = function (a) return mem.u16 and mem.u16[a] or 0; end,
        write_uint32 = function (a, v) mem.u32[a] = v; end,
        alloc = function () mem.nextAlloc = (mem.nextAlloc or 0x9000 - 0x10) + 0x10; return mem.nextAlloc; end,
        read_string = function () return ''; end,
    },
};
local player = { yaw = 0, heading = 0, status = 0, locked = 0, z = 100 };   -- z: feet, game height (down)
local entity = {
    GetStatus = function (_, i) return player.status; end,
    GetLocalPositionYaw = function (_, i) return player.yaw; end,
    GetLastPositionYaw = function (_, i) return player.yaw; end,
    GetHeading = function (_, i) return player.heading; end,
    GetLocalPositionZ = function (_, i) return player.z; end,
    GetActorPointer = function (_, i) return 0; end,
    SetLocalPositionYaw = function (_, i, v) player.yaw = v; end,
    SetLastPositionYaw = function (_, i, v) player.last = v; end,
    SetHeading = function (_, i, v) player.heading = v; end,
};
local af = { running = 0, dx = 0, dy = 0, dz = 0, dw = 0, firstPerson = 0, lockedOn = 0, locked = 0 };
local autoFollow = {
    GetIsFirstPersonCamera = function () return af.firstPerson; end,
    GetIsCameraLockedOn = function () return af.lockedOn; end,
    GetIsCameraLocked = function () return af.locked; end,
    GetIsAutoRunning = function () return af.running; end,
    SetIsAutoRunning = function (_, v) af.running = v; end,
    SetFollowDeltaX = function (_, v) af.dx = v; end,
    GetFollowDeltaX = function () return af.dx; end,
    GetFollowDeltaY = function () return af.dy; end,
    SetFollowDeltaY = function (_, v) af.dy = v; end,
    SetFollowDeltaZ = function (_, v) af.dz = v; end,
    SetFollowDeltaW = function (_, v) af.dw = v; end,
};
_G.AshitaCore = {
    GetMemoryManager = function ()
        return {
            GetParty = function () return { GetMemberTargetIndex = function () return 1; end }; end,
            GetEntity = function () return entity; end,
            GetTarget = function () return { GetLockedOnFlags = function () return player.locked; end }; end,
            GetAutoFollow = function () return autoFollow; end,
        };
    end,
    GetInstallPath = function () return 'C:\\fake\\'; end,
};
local io = { WantCaptureMouse = false };
package.loaded['imgui'] = { GetIO = function () return io; end };

local camera = require('modules.camera.init');
require('modules.camera.buttons').sys.front = function () return true; end   -- the test runner's window is not in front
-- The camera as drawn (after begin, as the game draws it).
local function drawn() camera.beginScene(true); return gameAngles(); end
local cursor = { x = 1000, y = 600 };
local moveWorks = { true, true, true };   -- which ways of moving the cursor work
local function mover(i) return function (x, y) if moveWorks[i] then cursor.x, cursor.y = x, y; end end; end
local buttons = {};
local shown = 0;
local clock = 100;
local clicks = {};
camera.sys = {
    cursorPos = function () return cursor.x, cursor.y; end,
    move = { { name = 'one', fn = mover(1) }, { name = 'two', fn = mover(2) }, { name = 'three', fn = mover(3) } },
    centre = function () return 1000, 600, 300; end,
    showCursor = function (show) shown = shown + (show and 1 or -1); return shown; end,
    postClick = function (x, y) clicks[#clicks + 1] = { x, y }; end,
    held = function (vk) return buttons[vk] == true; end,
    now = function () return clock; end,
};
local S = {
    enabled = true, sensitivity = 0.2, invert_x = false, invert_y = false, rmb = true, lmb = true,
    drag_px = 6, both_run = true, block_game = true, pitch_min = -60, pitch_max = 75,
    turn_char = true, lmb_free = true, ease_back = true, wheel_zoom = true, zoom_min = 1.5, zoom_max = 30,
    collide = true,
    version = 2,
};
camera.init(S);
local per = 0.2 * math.pi / 180;   -- radians per pixel

local function mouse(msg, x, y, delta)
    local e = { message = msg, x = x or cursor.x, y = y or cursor.y, delta = delta, blocked = false };
    camera.mouse(e);
    return e;
end
local function keys(pressed)
    local k = ffi.new('uint8_t[256]');
    for _, dik in ipairs(pressed or {}) do k[dik] = 0x80; end
    camera.key_state({ data_raw = k });
    return k;
end
-- Starts a test from a clean state: nothing held, the game owns its camera, at the given angles.
local function fresh(yaw, pitch)
    buttons = {};
    camera.stop('test'); camera.endFree(); camera.release('test');
    camera.L.hiddenDown = {};
    cursor.x, cursor.y = 1000, 600;
    local focal = { x = 0, y = 0, z = 0 };
    setCam(orbit.position(focal, yaw or 0, pitch or 0.3, 10), focal);
end

-- ---------------------------------------------------------------- right button
test('a cursor an earlier load left hidden comes back, and a shown one keeps its count', function ()
    fresh(0, 0.3);
    shown = -3;                                                -- the add-on stopped mid-look before
    buttons[2] = true; mouse(0x204); camera.update();
    eq(shown < 0, true, 'hidden while looking');
    buttons[2] = nil; mouse(0x205);
    eq(shown, 0, 'visible again');
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    eq(shown, 0, 'no count left over');
end);


test('camera mode not allowed (another server): mouselook is off, its setting kept; allowed again, back on', function ()
    fresh(0, 0.3);
    camera.allowed = function () return false; end
    camera.settingsChanged(S);
    eq(camera.on(), false, 'off');
    eq(S.enabled, true, 'the setting kept');
    buttons[2] = true;
    local down = mouse(0x204);
    eq(down.blocked, false, "the press is the game's");
    eq(camera.L.looking, nil, 'no look');
    cursor.x = cursor.x + 50;
    camera.update();
    eq(camera.L.looking, nil, 'still none');
    buttons[2] = nil; mouse(0x205);
    camera.allowed = function () return true; end
    camera.settingsChanged(S);
    eq(camera.on(), true, 'on again');
end);


test("camera mode turned off mid-hold: drag, wheel, RMB+S, the arrow keys, lock-on and the facing are all the game's", function ()
    S.steer = 'autorun';
    fresh(2, 0.3);
    af.running, af.lockedOn = 0, 0;
    buttons[2] = true; mouse(0x204);
    cursor.x = cursor.x + 30;
    camera.update();
    eq(camera.O.active, true, 'held to begin with');
    camera.allowed = function () return false; end
    camera.settingsChanged(S);
    eq(camera.O.active, false, 'handed back');
    eq(camera.L.looking, nil, 'the look ended');
    local set = entity.SetLocalPositionYaw;
    local writes = 0;
    entity.SetLocalPositionYaw = function (e, i, v) writes = writes + 1; set(e, i, v); end;
    player.yaw = 0.7;
    -- drag: the right button held, the mouse moving
    eq(mouse(0x204).blocked, false, "the press is the game's");
    local cx = cursor.x + 80;
    cursor.x = cx;
    camera.update();
    eq(cursor.x, cx, 'the cursor left where it is');
    eq(mouse(0x200).blocked, false, "moves are the game's");
    eq(camera.L.looking, nil, 'no look');
    -- the wheel
    eq(mouse(0x20A, nil, nil, -120).blocked, false, "the wheel is the game's");
    -- S and W with the right button
    local k = keys({ 0x1F });
    eq(k[0x1F], 0x80, 'S as it is'); eq(k[0x2A], 0, 'no Shift added'); eq(af.running, 0, 'no auto-run');
    eq(camera.L.backing, nil, 'no back-up of ours');
    k = keys({ 0x11 });
    eq(k[0x11], 0x80, 'W as it is'); eq(af.running, 0, 'no auto-run');
    -- the arrow keys: the game turns and tilts its camera, nothing written over it
    keys({ 0x17, 0x24 });
    camera.update();
    camera.beginScene(true);
    local c, f = getCam();
    local y, p = orbit.angles(c, f);
    setCam(orbit.position(f, y + 0.2, p + 0.1, 12), f);
    camera.endScene(true);
    camera.update();
    camera.beginScene(true);
    local y2, p2, d2 = gameAngles();
    near(y2, y + 0.2, "the game's turn kept", 1e-3); near(p2, p + 0.1, "its tilt", 1e-3); near(d2, 12, 'its zoom', 1e-3);
    eq(camera.O.active, false, 'never taken');
    -- lock-on
    af.lockedOn = 1;
    camera.update();
    eq(camera.lockView.on, false, 'no lock framing of ours');
    af.lockedOn = 0;
    keys({});
    eq(writes, 0, 'the facing never written');
    near(player.yaw, 0.7, "the game's facing");
    entity.SetLocalPositionYaw = set;
    buttons[2] = nil; mouse(0x205);
    camera.allowed = function () return true; end
    camera.settingsChanged(S);
    S.steer = nil;
end);

test('the right button turns the camera by the mouse movement', function ()
    fresh(0, 0.3);
    buttons[2] = true;
    local down = mouse(0x204);
    eq(down.blocked, true, 'press hidden from the game');
    eq(camera.L.looking, 'rmb');
    eq(shown < 0, true, 'cursor hidden');
    cursor.x = cursor.x + 50;
    camera.update();
    local yaw, pitch, dist = drawn();
    near(yaw, -50 * per, 'yaw turned 10 degrees');
    near(pitch, 0.3, 'pitch unchanged'); near(dist, 10, 'distance kept');
    cursor.x = cursor.x + 50;
    camera.update();
    near((drawn()), -100 * per, 'linear');
    eq(mouse(0x200).blocked, true, 'moves hidden from the game');
end);

test('letting go shows the cursor and its release stays hidden', function ()
    buttons[2] = nil;
    local up = mouse(0x205);
    eq(up.blocked, true);
    eq(camera.L.looking, nil);
    eq(shown, 0, 'cursor shown again');
end);

test('steering faces the way the game runs: its run bends with the camera pitch', function ()
    near(camera.runHeading(1, 0), camera.headingFor(1), 'level: straight where the camera looks');
    for _, yaw in ipairs({ 0, 0.5 * math.pi, math.pi, -0.5 * math.pi }) do
        near(orbit.angleDiff(camera.runHeading(yaw, 0.8), camera.headingFor(yaw)), 0, 'along an axis: not bent');
    end
    -- measured in game: pitch 0.78, a heading of pi/4 ran at about 0.6
    local h = camera.runHeading(camera.yawBehind(math.pi / 4), 0.78);
    near(h, math.atan2(math.cos(0.78), 1), 'bent toward the X axis');
    local h2 = camera.runHeading(camera.yawBehind(-3 * math.pi / 4), 0.78);
    near(h2, math.atan2(-math.cos(0.78), -1), 'the same in every quadrant');
end);

test('the camera orbits the character, not the look-at the game trails behind it', function ()
    local gx, gy = entity.GetLocalPositionX, entity.GetLocalPositionY;
    fresh(2, 0.3);
    entity.GetLocalPositionX = function () return 0.6; end;     -- the game's look-at (0, 0) trails 0.6 behind
    entity.GetLocalPositionY = function () return 0.2; end;
    buttons[2] = true; mouse(0x204);
    cursor.x = cursor.x + 30;
    camera.update();
    camera.beginScene(true);
    local c, f = getCam();
    near(f.x, 0.6, 'look-at put on the character'); near(f.y, 0.2);
    near(f.z, 0, 'at the height the game chose');
    local yaw, pitch, dist = orbit.angles(c, f);
    near(dist, camera.O.dist, 'held distance, from the character');
    near(yaw, camera.O.yaw, 'held yaw, around it');
    near(pitch, camera.O.pitch, 'held pitch');
    -- a look-at far from the character is the game's choice: left alone
    entity.GetLocalPositionX = function () return 40; end;
    camera.update();
    local _, f2 = getCam();
    near(f2.x, 0.6, 'not moved onto a character 40 yalms off');
    buttons[2] = nil; mouse(0x205);
    entity.GetLocalPositionX, entity.GetLocalPositionY = gx, gy;
end);

test('locked on, the camera still orbits the character, not the target the game looks at', function ()
    local gx, gy = entity.GetLocalPositionX, entity.GetLocalPositionY;
    fresh(2, 0.3);
    entity.GetLocalPositionX = function () return 0.6; end;
    entity.GetLocalPositionY = function () return 0.2; end;
    buttons[2] = true; mouse(0x204); clock = clock + 0.5;
    cursor.x = cursor.x + 30;
    camera.update();
    buttons[2] = nil; mouse(0x205);
    af.lockedOn = 1;
    local c0, f0 = getCam();
    setCam(c0, { x = 10, y = 5, z = f0.z });                    -- the game looks at the target, 10 yalms off
    camera.update();
    camera.beginScene(true);
    local c, f = getCam();
    near(f.x, 0.6, 'look-at kept on the character'); near(f.y, 0.2);
    local yaw, _, dist = orbit.angles(c, f);
    near(dist, camera.O.dist, 'held distance, from the character');
    near(yaw, camera.O.yaw, 'held yaw, around it');
    af.lockedOn = 0;
    entity.GetLocalPositionX, entity.GetLocalPositionY = gx, gy;
end);

test("a jump holding the emote's hop below the body: the camera orbits the body, and the lift never piles up", function ()
    local gx, gy = entity.GetLocalPositionX, entity.GetLocalPositionY;
    fresh(2, 0.3);
    entity.GetLocalPositionX = function () return 0.6; end;
    entity.GetLocalPositionY = function () return 0.2; end;
    buttons[2] = true; mouse(0x204);
    cursor.x = cursor.x + 30;
    camera.update();
    for _ = 1, 5 do clock = clock + 0.1; camera.beginScene(true); camera.endScene(true); end   -- standing: the rest learnt
    local _, f = getCam();
    near(f.z, 0, 'no lift: the game look-at height');
    camera.bodyLift = function () return 1.2; end;
    for _ = 1, 12 do clock = clock + 0.1; camera.beginScene(true); camera.endScene(true); end
    _, f = getCam();
    near(f.z, 1.2, 'raised to the body, and only once, frame after frame');
    camera.bodyLift = function () error('broken'); end;   -- a failing seam is no lift
    clock = clock + 0.1; camera.beginScene(true);
    _, f = getCam();
    near(f.z, 1.2, "no lift: the game's spring goes on from where it was left");
    camera.bodyLift = function () return 0; end;
    buttons[2] = nil; mouse(0x205);
    entity.GetLocalPositionX, entity.GetLocalPositionY = gx, gy;
end);

test('the camera gives a little with a run, in distance only, and turns right about the character', function ()
    local gx, gy = entity.GetLocalPositionX, entity.GetLocalPositionY;
    local px, py = 0, 0;
    entity.GetLocalPositionX = function () return px; end;
    entity.GetLocalPositionY = function () return py; end;
    fresh(2, 0.3);
    buttons[2] = true; mouse(0x204);
    local function step(speed, dx)
        local h = camera.headingFor(camera.O.yaw);          -- away from the camera
        px, py = px + math.cos(h) * speed * 0.01, py - math.sin(h) * speed * 0.01;
        clock = clock + 0.01;
        setCam(getCam(), { x = px, y = py, z = 0 });        -- the game's look-at, near the character
        if dx then cursor.x = cursor.x + dx; end
        camera.update();
    end
    local function run(speed, seconds, dx)
        for _ = 1, math.floor(seconds / 0.01 + 0.5) do step(speed, dx); end
        local c, f = getCam();
        local _, _, d = orbit.angles(c, f);
        return f, d - camera.O.dist;
    end
    local _, early = run(4, 0.05);
    local f, give = run(4, 1);
    near(give, 0.32, 'running away: 0.08 s of it further off', 0.005);
    eq(early > 0 and early < 0.2, true, 'growing at the start (eases in)');
    near(f.x, px, 'looking right at the character (a steady run: no lag)', 1e-3); near(f.y, py, nil, 1e-3);
    f, give = run(4, 0.3, 4);                                     -- sweeping the camera round mid-run
    near(f.x, px, 'a turn pivots on the character (within the smoothing: 80 deg/s at a run)', 0.08);
    near(f.y, py, nil, 0.08);
    near(give, 0.32, 'and the give holds', 0.01);
    f, give = run(-4, 1);
    near(give, -0.32, 'running toward the camera: it closes in as much', 0.01);
    f, give = run(0, 1);
    near(give, 0, 'stopped: settled at the held distance', 0.005);
    buttons[2] = nil; mouse(0x205);
    entity.GetLocalPositionX, entity.GetLocalPositionY = gx, gy;
end);

test('the point orbited smooths the surges the game moves the character in, and smooth 0 pins it', function ()
    local gx, gy = entity.GetLocalPositionX, entity.GetLocalPositionY;
    local px, py = 0, 0;
    entity.GetLocalPositionX = function () return px; end;
    entity.GetLocalPositionY = function () return py; end;
    fresh(2, 0.3);
    buttons[2] = true; mouse(0x204);
    local function run(steps)
        local most, least, far = 0, math.huge, 0;
        local last;
        for i = 1, steps do
            px = px + ((i % 2 == 0) and 0.06 or 0.02);            -- 4 yalm/s, in surges
            clock = clock + 0.01;
            setCam(getCam(), { x = px, y = py, z = 0 });
            camera.update();
            local _, f = getCam();
            if last and i > steps / 2 then
                most, least = math.max(most, f.x - last), math.min(least, f.x - last);
                far = math.max(far, math.abs(f.x - px));
            end
            last = f.x;
        end
        return most - least, far;
    end
    local spread, far = run(200);
    eq(spread < 0.02, true, ('the view moves evenly: %.3f a frame between steps, not 0.04'):format(spread));
    eq(far < 0.03, true, ('and stays on the character (%.3f off)'):format(far));
    S.smooth = 0;
    spread, far = run(20);
    near(spread, 0.04, 'smooth 0: pinned, surges and all');
    near(far, 0, nil, 1e-9);
    S.smooth = nil;
    buttons[2] = nil; mouse(0x205);
    entity.GetLocalPositionX, entity.GetLocalPositionY = gx, gy;
end);

test('a 180 mid-run: the view goes on forward at the running speed, without carrying on the old way', function ()
    local gx, gy = entity.GetLocalPositionX, entity.GetLocalPositionY;
    local px, py = 0, 0;
    entity.GetLocalPositionX = function () return px; end;
    entity.GetLocalPositionY = function () return py; end;
    fresh(2, 0.3);
    buttons[2] = true; mouse(0x204);
    local function step(v)
        px = px + v * 0.01;
        clock = clock + 0.01;
        setCam(getCam(), { x = px, y = py, z = 0 });
        camera.update();
        local _, f = getCam();
        return f.x;
    end
    for _ = 1, 100 do step(4); end
    local last = step(4);
    local slowest = math.huge;
    for _ = 1, 30 do
        local x = step(-4);                                       -- turned right round
        slowest = math.min(slowest, (last - x) / 0.01);
        last = x;
    end
    eq(slowest > 3, true, ('the view never stalls: at least %.2f yalm/s the new way'):format(slowest));
    near(last, px, 'and is back on the character', 0.01);
    buttons[2] = nil; mouse(0x205);
    entity.GetLocalPositionX, entity.GetLocalPositionY = gx, gy;
end);

test("steering, S walks back as when locked on: S to the game with Shift, its turning held off, facing ahead", function ()
    local hold, calls = camera.hold, {};
    local set = hold.set;
    hold.set = function (actor) calls[#calls + 1] = actor or false; return actor ~= nil; end
    local A = 0x60000;
    local gx, gy, ga = entity.GetLocalPositionX, entity.GetLocalPositionY, entity.GetActorPointer;
    for _, off in ipairs(camera.ACTOR_YAW) do mem.f[A + off] = 1.0; end
    for _, q in ipairs(camera.ACTOR_POS) do mem.f[A + q[1]], mem.f[A + q[2]] = 12.5, -40.25; end
    mem.f[A + camera.ACTOR_FAR[1]], mem.f[A + camera.ACTOR_FAR[2]] = 12.5, -40.25;
    entity.GetActorPointer = function () return A; end;
    entity.GetLocalPositionX = function () return 12.5; end;
    entity.GetLocalPositionY = function () return -40.25; end;
    eq(camera.backMode, 'hook', 'the way by default');
    S.steer = 'autorun';
    fresh(2, 1.1);
    af.running = 0;
    buttons[2] = true; mouse(0x204);
    cursor.x = cursor.x + 30;
    camera.update();
    local k = keys({});
    eq(calls[#calls], false, 'not held standing');
    k = keys({ 0x1F });                                      -- S
    eq(calls[#calls], A, "the game's turning held off, for the player's model");
    eq(k[0x1F], 0x80, 'S to the game'); eq(k[0x2A], 0x80, 'with Shift (its walk back)');
    eq(af.running, 0, 'auto-run stopped');
    eq(camera.L.backing, true);
    for _ = 1, 3 do
        player.yaw = camera.headingFor(camera.O.yaw) + 0.3;  -- (were the game to turn it)
        keys({ 0x1F });
        near(player.yaw, camera.headingFor(camera.O.yaw), 'facing the way the camera looks');
    end
    k = keys({ 0x1F, 0x20 });                                -- S and D: to the game too
    eq(k[0x20], 0x80); eq(calls[#calls], A, 'still held');
    buttons[2] = nil; mouse(0x205);
    k = keys({ 0x1F });
    eq(calls[#calls], false, 'button let go: the game turns the character again');
    eq(k[0x1F], 0x80, "S is the game's own"); eq(k[0x2A], 0, 'no Shift');
    eq(camera.L.backing, nil);
    -- the hook not to be had: straight back with auto-run
    hold.set = function (actor) calls[#calls + 1] = actor or false; return false; end
    buttons[2] = true; mouse(0x204);
    cursor.x = cursor.x + 30;
    camera.update();
    k = keys({ 0x1F });
    eq(af.running, 1, 'no hook: auto-run'); eq(k[0x1F], 0, 'S kept from the game'); eq(k[0x2A], 0, 'no Shift');
    keys({});
    buttons[2] = nil; mouse(0x205);
    keys({});
    hold.set = set;
    entity.GetLocalPositionX, entity.GetLocalPositionY, entity.GetActorPointer = gx, gy, ga;
    for _, off in ipairs(camera.ACTOR_YAW) do mem.f[A + off] = nil; end
    for _, q in ipairs(camera.ACTOR_POS) do mem.f[A + q[1]], mem.f[A + q[2]] = nil, nil; end
    mem.f[A + camera.ACTOR_FAR[1]], mem.f[A + camera.ACTOR_FAR[2]] = nil, nil;
    S.steer = nil;
end);

test("steering, S with backMode autorun goes straight back with auto-run, facing the way the camera looks", function ()
    camera.backMode = 'autorun';
    S.steer = 'autorun';
    fresh(2, 1.1);
    af.running = 0;
    buttons[2] = true; mouse(0x204);
    cursor.x = cursor.x + 30;
    camera.update();
    local k = keys({ 0x11 });
    eq(af.running, 1, 'W runs with auto-run');
    local back = camera.O.yaw;                               -- toward the camera
    k = keys({ 0x1F });                                      -- S
    eq(af.running, 1, 'S: auto-run too');
    near(af.dx, math.cos(back), 'straight back'); near(af.dy, math.sin(back));
    eq(k[0x1F], 0, "S kept from the game (it turns the character round)");
    eq(k[0x2A], 0, 'no Shift');
    eq(camera.L.backing, true);
    near(player.yaw, camera.headingFor(camera.O.yaw), 'facing the way the camera looks');
    k = keys({ 0x1F, 0x20 });                                -- S and D: back and to the right
    near(af.dx, math.cos(back + math.pi / 4), 'a diagonal back'); near(af.dy, math.sin(back + math.pi / 4));
    near(player.yaw, camera.headingFor(camera.O.yaw), 'still facing ahead');
    buttons[2] = nil; mouse(0x205);
    k = keys({ 0x1F });
    eq(af.running, 0, 'button let go: auto-run stops');
    eq(k[0x1F], 0x80, "S is the game's own again"); eq(k[0x2A], 0);
    eq(camera.L.backing, nil);
    -- the probe switch: S to the game with Shift, the facing written each frame (as 8446327)
    camera.backMode = 'game';
    buttons[2] = true; mouse(0x204);
    cursor.x = cursor.x + 30;                                -- held and moved: a steer, not a click
    camera.update();
    k = keys({ 0x1F });
    eq(k[0x1F], 0x80, 'game: S to the game'); eq(k[0x2A], 0x80, 'with Shift'); eq(af.running, 0, 'no auto-run');
    player.yaw = 0.9;
    keys({ 0x1F });
    near(player.yaw, camera.headingFor(camera.O.yaw), 'the facing written');
    keys({});
    buttons[2] = nil; mouse(0x205);
    camera.backMode = 'hook';
    S.steer = nil;
end);

test("backing up: the facing held ahead every frame, the run held as all steering holds it, the wheel zooms", function ()
    local A = 0x60000;
    local gx, gy, ga = entity.GetLocalPositionX, entity.GetLocalPositionY, entity.GetActorPointer;
    for _, off in ipairs(camera.ACTOR_YAW) do mem.f[A + off] = 1.0; end
    for _, q in ipairs(camera.ACTOR_POS) do mem.f[A + q[1]], mem.f[A + q[2]] = 12.5, -40.25; end
    mem.f[A + camera.ACTOR_FAR[1]], mem.f[A + camera.ACTOR_FAR[2]] = 12.5, -40.25;
    entity.GetActorPointer = function () return A; end;
    entity.GetLocalPositionX = function () return 12.5; end;
    entity.GetLocalPositionY = function () return -40.25; end;
    mem.u32[A + 0x7D8], mem.f[A + 0x7DC] = 0x206E7572, 0.8;      -- 'run '
    S.steer = 'autorun';
    camera.backMode = 'autorun';
    fresh(2, 0.4);
    af.running = 0;
    buttons[2] = true; mouse(0x204); clock = clock + 0.5;
    cursor.x = cursor.x + 30;
    camera.update();
    keys({ 0x1F });                                          -- S: backing up
    local ahead = camera.headingFor(camera.O.yaw);
    local function frame()
        camera.update();
        player.yaw = ahead + 0.25;                           -- the game turns it toward where it runs
        mem.f[A + 0x7DC] = 0.3;                              -- and slows the run
        camera.beginScene(true);
        near(player.yaw, ahead, 'facing ahead when drawn', 1e-6);
        for _, off in ipairs(camera.ACTOR_YAW) do near(mem.f[A + off], ahead, 'the model too', 1e-6); end
        near(mem.f[A + 0x7DC], 0.8, 'held at the run it reached (as before 8446327)');
        camera.endScene(true);
        keys({ 0x1F });
        near(player.yaw, ahead, 'and as the game reads the keys', 1e-6);
    end
    for _ = 1, 5 do frame(); end
    local d0 = camera.O.dist;
    mouse(0x20A, nil, nil, -120);                            -- the wheel zooms out, backing up too
    frame(); frame();
    eq(camera.O.dist > d0 + 0.1, true, ('zoomed out: %.2f from %.2f'):format(camera.O.dist, d0));
    local _, _, d = drawn();
    near(d, camera.O.dist, 'and drawn there', 1e-3);
    keys({});
    buttons[2] = nil; mouse(0x205);
    S.steer = nil;
    camera.backMode = 'hook';
    mem.u32[A + 0x7D8], mem.f[A + 0x7DC] = nil, nil;
    entity.GetLocalPositionX, entity.GetLocalPositionY, entity.GetActorPointer = gx, gy, ga;
end);

test('steer autorun: the keys run with auto-run, exactly where the camera looks, and go back to the game after', function ()
    S.steer = 'autorun';
    fresh(2, 1.1);
    af.running = 0;
    buttons[2] = true; mouse(0x204);
    cursor.x = cursor.x + 30;
    camera.update();
    local ahead = camera.O.yaw + math.pi;
    local k = keys({ 0x11 });
    eq(k[0x11], 0, 'W kept from the game (it would run its bent way)');
    eq(af.running, 1, 'auto-run instead');
    near(af.dx, math.cos(ahead), 'straight where the camera looks'); near(af.dy, math.sin(ahead));
    near(player.yaw, camera.headingFor(camera.O.yaw), 'facing that way');
    k = keys({ 0x11, 0x20 });                                -- W and D: forward and to the right
    near(af.dx, math.cos(ahead - math.pi / 4), 'a diagonal'); near(af.dy, math.sin(ahead - math.pi / 4));
    eq(k[0x20], 0, 'D kept from the game too');
    -- Retail: A and D ran it sideways still facing ahead. Faced the way it runs (the run sent a frame before),
    -- turning to it at FACE_RATE: snapped to each way, it jerked.
    local function step(held, n) for _ = 1, n or 1 do clock = clock + 0.05; keys(held); end end
    local turn = camera.FACE_RATE * 0.05;
    step({ 0x11, 0x20 });
    near(player.yaw, camera.headingFor(camera.O.yaw - turn), 'W and D: turning toward the diagonal, not snapped');
    step({ 0x11, 0x20 });
    near(player.yaw, camera.headingFor(camera.O.yaw - math.pi / 4), 'then faced along it');
    step({ 0x20 }, 3);
    near(af.dx, math.cos(ahead - math.pi / 2), 'D alone: to the right'); near(af.dy, math.sin(ahead - math.pi / 2));
    near(player.yaw, camera.headingFor(camera.O.yaw - math.pi / 2), 'and faced to the right');
    step({ 0x1E }, 2);
    eq(math.abs(camera.L.faceOff - math.pi / 2) > 0.5, true, 'A alone: still turning round');
    step({ 0x1E }, 7);
    near(player.yaw, camera.headingFor(camera.O.yaw + math.pi / 2), 'then faced to the left');
    step({ 0x11 }, 6);
    near(player.yaw, camera.headingFor(camera.O.yaw), 'W again: ahead');
    keys({});
    eq(af.running, 0, 'keys let go: stops');
    keys({ 0x11 });
    eq(af.running, 1);
    buttons[2] = nil; mouse(0x205);
    k = keys({ 0x11 });
    eq(af.running, 0, 'button let go: auto-run stops');
    eq(k[0x11], 0x80, 'and W runs the way the game runs it again');
    -- the player's own auto-run is left alone, keys and all
    af.running = 1;
    buttons[2] = true; mouse(0x204); camera.update();
    k = keys({ 0x11 });
    eq(k[0x11], 0x80, 'W left to the game');
    eq(af.running, 1, 'their auto-run kept');
    buttons[2] = nil; mouse(0x205);
    af.running = 0;
    S.steer = nil;
end);

-- The user: auto-running (the game's toggle), the right button turned the character but the run went on its first
-- way, the character looking backwards. It steers the player's own auto-run now, and leaves it running.
test("the player's own auto-run: the right button steers it where the camera looks; let go, it runs on that way", function ()
    fresh(2, 0.6);
    af.running, af.dx, af.dy = 1, 1, 0;                       -- the game's auto-run, its own way
    buttons[2] = true; mouse(0x204); clock = clock + 0.5;
    camera.update();
    for _ = 1, 3 do cursor.x = cursor.x + 200; camera.update(); keys({}); end
    local ahead = camera.O.yaw + math.pi;
    eq(math.abs(camera.O.yaw - 2) > 0.1, true, 'the camera turned');
    near(af.dx, math.cos(ahead), 'the run where the camera looks'); near(af.dy, math.sin(ahead));
    eq(af.running, 1, 'still running');
    camera.holdFacing();
    near(player.yaw, camera.headingFor(camera.L.runYawNow), 'the character faces the way it is run');
    local dx, dy = af.dx, af.dy;
    buttons[2] = nil; mouse(0x205); camera.update(); keys({});
    eq(af.running, 1, 'let go: it runs on');
    near(af.dx, dx, 'the way it was steered'); near(af.dy, dy);
    cursor.x = cursor.x + 200; camera.update(); keys({});
    near(af.dx, dx, 'no longer steered'); near(af.dy, dy);
    eq(camera.L.steerOwn, nil);
    -- without the player's auto-run: nothing started by the button alone
    fresh(2, 0.6);
    af.running, af.dx, af.dy = 0, 0, 0;
    buttons[2] = true; mouse(0x204); clock = clock + 0.5; camera.update();
    cursor.x = cursor.x + 200; camera.update(); keys({});
    eq(af.running, 0, 'standing: not run'); eq(af.dx, 0);
    buttons[2] = nil; mouse(0x205);
end);

-- The user: auto-run should start without already moving. The game's toggle takes only while moving: XIHQ's key
-- holds its forward key a moment, presses the toggle with it, and lets go once it runs.
test("the Auto-run key from standing: the game's forward key, its toggle with it, then the run where the camera looks", function ()
    fresh(2, 0.6);
    af.running, af.dx, af.dy = 0, 0, 0;
    buttons[2] = true; mouse(0x204); cursor.x = cursor.x + 30; camera.update();   -- XIHQ's camera held, by a look
    buttons[2] = nil; mouse(0x205); camera.update(); keys({});
    eq(camera.O.active, true);
    eq(camera.autoRunKey(), 'start');
    local sawW, toggles, firstToggle = 0, 0, nil;
    local t0 = clock;
    for _ = 1, 30 do
        clock = clock + 0.02;
        local k = keys({});
        if k[0x11] == 0x80 then sawW = sawW + 1; end
        if k[0x47] == 0x80 then
            toggles = toggles + 1; firstToggle = firstToggle or (clock - t0);
            eq(k[0x11], 0x80, 'the toggle with the key held');
            af.running = 1;                                    -- the game starts its auto-run
        end
        if af.running == 1 and camera.L.arStart == nil then break; end
    end
    eq(firstToggle >= camera.AR_KEY_FIRST - 1e-9, true, 'the key first, then the toggle');
    eq(toggles, 1, 'pressed once'); eq(sawW > 1, true, 'the key held a moment');
    eq(camera.L.arStart, nil, 'done once it runs');
    local ahead = camera.O.yaw + math.pi;
    near(af.dx, math.cos(ahead), "XIHQ's camera: the run where it looks"); near(af.dy, math.sin(ahead));
    near(player.yaw, camera.headingFor(camera.O.yaw), 'faced along it');
    local k = keys({});
    eq(k[0x11], 0, 'the key let go'); eq(af.running, 1, 'running on');
    eq(camera.autoRunKey(), 'game', "running: the game's toggle stops it");
    -- a movement key: the game's toggle, as before
    af.running = 0; keys({ 0x11 });
    eq(camera.autoRunKey(), 'game', 'moving by the keys: the game takes it');
    keys({});
    -- a key during the start: left to it
    eq(camera.autoRunKey(), 'start');
    clock = clock + 0.02; keys({ 0x1F });
    eq(camera.L.arStart, nil, 'S: the start given up');
    keys({});
    -- the game never starting it: given up, nothing held
    eq(camera.autoRunKey(), 'start');
    for _ = 1, 60 do clock = clock + 0.02; keys({}); end
    eq(camera.L.arStart, nil, 'given up'); k = keys({});
    eq(k[0x11], 0); eq(k[0x47], 0);
end);

test("the Auto-run key while the right button runs with W: kept as the player's, running on when W lets go", function ()
    S.steer = 'autorun';
    fresh(2, 0.6);
    af.running = 0;
    buttons[2] = true; mouse(0x204); clock = clock + 0.5; camera.update();
    camera.L.keyStart = clock - 1;                             -- (the run under way)
    keys({ 0x11 });
    eq(af.running, 1, "the right button's auto-run");
    eq(camera.autoRunKey(), 'kept');
    local k = keys({ 0x11 });
    eq(k[0x11], 0, 'W kept from the game (it would stop the run)');
    eq(af.running, 1);
    keys({});
    eq(af.running, 1, 'W let go: running on');
    cursor.x = cursor.x + 200; camera.update(); keys({});
    local ahead = camera.O.yaw + math.pi;
    near(af.dx, math.cos(ahead), "steered by the right button as the player's"); near(af.dy, math.sin(ahead));
    buttons[2] = nil; mouse(0x205); camera.update(); keys({});
    eq(af.running, 1, 'the button let go: running on');
    k = keys({ 0x11 });
    eq(k[0x11], 0x80, 'a new W goes to the game (it stops it there)');
    af.running = 0; S.steer = nil;
end);

-- The user: W or S didn't stop auto-run (the game stops it on a key only now and then). Any fresh movement
-- input stops the player's auto-run, and the key moves on.
test("auto-run: a fresh W, S, A or D, or the pad's left stick, stops the player's auto-run; the key goes on to the game", function ()
    fresh(2, 0.6);
    for _, key in ipairs({ 0x11, 0x1F, 0x1E, 0x20 }) do
        keys({});
        af.running, af.dx, af.dy = 1, 0.5, 0.5;                -- running (the game's toggle, or XIHQ's start)
        local k = keys({ key });
        eq(af.running, 0, ('0x%02X: stopped'):format(key));
        eq(k[key], 0x80, 'the key goes on to the game');
    end
    keys({});
    -- a standing start, then W
    eq(camera.autoRunKey(), 'start');
    for _ = 1, 20 do clock = clock + 0.02; local k = keys({}); if k[0x47] == 0x80 then af.running = 1; end end
    eq(af.running, 1, 'started');
    keys({ 0x11 }); eq(af.running, 0, 'a standing start: W stops it');
    keys({});
    -- held through: not a fresh press
    keys({ 0x1F }); af.running = 1;
    keys({ 0x1F }); eq(af.running, 1, 'S held from before: not a fresh press');
    keys({}); keys({ 0x1F }); eq(af.running, 0, 'pressed again: stops');
    keys({});
    -- steered by the right button: W stops it, and the right button runs with W as usual
    S.steer = 'autorun';
    af.running, af.dx, af.dy = 1, 1, 0;
    buttons[2] = true; mouse(0x204); clock = clock + 0.5; camera.update(); keys({});
    cursor.x = cursor.x + 200; camera.update(); keys({});
    eq(camera.L.steerOwn, true, 'steered');
    camera.L.keyStart = clock - 1;
    keys({ 0x11 });
    eq(camera.L.steerOwn, nil, "W: the player's run stopped");
    eq(camera.L.autoRun, true, "the right button's run with W instead");
    -- kept as the player's (the Auto-run key with W held): W held on, then let go, then pressed again
    eq(camera.autoRunKey(), 'kept');
    keys({ 0x11 }); eq(af.running, 1, 'W held on: still running');
    keys({}); eq(af.running, 1, 'let go: running on');
    eq(camera.L.autoRun, false, "the player's");
    keys({ 0x11 }); eq(camera.L.autoRun, true, "a fresh W: the player's run stopped, the right button runs with W");
    keys({}); eq(af.running, 0, 'W let go: standing');
    buttons[2] = nil; mouse(0x205); camera.update(); keys({});
    S.steer = nil;
    -- the pad's left stick, pushed out from its middle
    local axes = { lx = 0, ly = 0 };
    package.loaded['modules.pad.init'] = { on = true, state = function () return {}, axes; end };
    af.running = 1; camera.update();
    eq(af.running, 1, 'stick in the middle: running');
    axes.ly = 0.9; camera.update(); eq(af.running, 0, 'pushed: stops');
    af.running = 1; camera.update(); eq(af.running, 1, 'held out from before: not a fresh push');
    axes.ly = 0; camera.update(); axes.lx = -0.8; camera.update(); eq(af.running, 0, 'sideways too');
    package.loaded['modules.pad.init'] = nil;
    af.running = 0; camera.update(); keys({});
end);

test('steer autorun from standing: the game\'s own key starts the run, then auto-run takes it on', function ()
    local A = 0x70000;
    local gx, gy, ga = entity.GetLocalPositionX, entity.GetLocalPositionY, entity.GetActorPointer;
    for _, p in ipairs(camera.ACTOR_POS) do mem.f[A + p[1]], mem.f[A + p[2]] = 12.5, -40.25; end
    entity.GetActorPointer = function () return A; end;
    entity.GetLocalPositionX = function () return 12.5; end;
    entity.GetLocalPositionY = function () return -40.25; end;
    mem.u32[A + 0x7D8], mem.f[A + 0x7DC] = 0x206C6469, 1.0;      -- 'idl ': standing
    S.steer = 'autorun';
    fresh(2, 0.6);
    af.running = 0;
    buttons[2] = true; mouse(0x204); clock = clock + 0.5;   -- held: a steer, not a click
    camera.update();
    local k = keys({ 0x11 });
    eq(k[0x11], 0x80, 'W goes to the game while the model stands');
    eq(af.running, 0, 'no auto-run yet');
    mem.u32[A + 0x7D8], mem.f[A + 0x7DC] = camera.RUN_MOTION, 0.8;   -- the game's key run, at once
    k = keys({ 0x11 });
    eq(k[0x11], 0, 'running: W kept from the game');
    eq(af.running, 1, 'auto-run takes the run on');
    keys({});
    eq(af.running, 0, 'let go: stops');
    -- a run that never comes is left to auto-run soon
    mem.u32[A + 0x7D8] = 0x206B6C77;                              -- 'wlk '
    eq(keys({ 0x11 })[0x11], 0x80, 'the game first');
    clock = clock + 0.5;
    eq(keys({ 0x11 })[0x11], 0, 'then auto-run');
    eq(af.running, 1);
    keys({});
    -- sideways or back: auto-run at once
    eq(keys({ 0x11, 0x20 })[0x11], 0, 'a diagonal runs with auto-run at once');
    keys({});
    buttons[2] = nil; mouse(0x205);
    af.running = 0;
    S.steer = nil;
    mem.u32[A + 0x7D8], mem.f[A + 0x7DC] = nil, nil;
    entity.GetLocalPositionX, entity.GetLocalPositionY, entity.GetActorPointer = gx, gy, ga;
end);

test('steer autorun through a quick turn: the model faces the way the game is running it this frame', function ()
    S.steer = 'autorun';
    fresh(2, 0.9);
    af.running = 0;
    buttons[2] = true; mouse(0x204); clock = clock + 0.5;   -- held: a steer, not a click
    camera.update();
    keys({ 0x11 });
    local before = camera.O.yaw;
    near(player.yaw, camera.headingFor(before), 'running straight: facing the camera');
    cursor.x = cursor.x + 200;                                   -- a flick: 40 degrees in one frame
    camera.update();
    local after = camera.O.yaw;
    eq(math.abs(after - before) > 0.5, true, 'the camera turned at once');
    near(player.yaw, camera.headingFor(before), 'the game still runs it the old way: it faces that way');
    keys({ 0x11 });
    near(af.dx, math.cos(after + math.pi), 'auto-run sent the new way'); near(af.dy, math.sin(after + math.pi));
    camera.beginScene(true);
    near(player.yaw, camera.headingFor(before), 'drawn facing the way it moves this frame');
    camera.update();
    keys({ 0x11 });
    near(player.yaw, camera.headingFor(after), 'a frame on, facing the camera again');
    keys({});
    camera.update();
    near(player.yaw, camera.headingFor(after), 'keys let go: faces the camera');
    buttons[2] = nil; mouse(0x205);
    af.running = 0;
    S.steer = nil;
end);

test('settings brought up: an old default pivot char becomes game, a chosen one stays', function ()
    local old = { enabled = false, pivot = 'char', version = 2, zoom_max = 30, collide = false };
    eq(camera.settingsChanged and true, true, 'settingsChanged there');
    camera.settingsChanged(old);
    eq(old.pivot, 'game', 'old default: game'); eq(old.version, 3, 'brought up to 3');
    local chosen = { enabled = false, pivot = 'char', pivot_set = true, version = 2, zoom_max = 30, collide = false };
    camera.settingsChanged(chosen);
    eq(chosen.pivot, 'char', 'chosen: kept');
    local new = { enabled = false, pivot = 'char', version = 3, zoom_max = 30, collide = false };
    camera.settingsChanged(new);
    eq(new.pivot, 'char', 'set after the change: kept');
    camera.settingsChanged(S);
end);

test('camfeel switches: the game look-at as pivot, no give, the keys left to the game', function ()
    local gx, gy = entity.GetLocalPositionX, entity.GetLocalPositionY;
    entity.GetLocalPositionX = function () return 0.6; end;
    entity.GetLocalPositionY = function () return 0.2; end;
    S.pivot, S.steer = 'game', 'keys';
    fresh(2, 0.9);
    af.running = 0;
    buttons[2] = true; mouse(0x204);
    cursor.x = cursor.x + 30;
    camera.update();
    camera.beginScene(true);
    local _, f = getCam();
    near(f.x, 0, 'the game look-at kept'); near(f.y, 0);
    local k = keys({ 0x11 });
    eq(k[0x11], 0x80, 'W goes to the game');
    eq(af.running, 0, 'no auto-run');
    near(player.yaw, camera.runHeading(camera.O.yaw, camera.O.pitch), 'faced along the bent run');
    buttons[2] = nil; mouse(0x205);
    S.pivot, S.steer = nil, nil;
    entity.GetLocalPositionX, entity.GetLocalPositionY = gx, gy;
end);

test('camera height: the point orbited goes up by it, once, with either pivot, and less by a wall', function ()
    local gx, gy = entity.GetLocalPositionX, entity.GetLocalPositionY;
    entity.GetLocalPositionX = function () return 0.6; end;
    entity.GetLocalPositionY = function () return 0.2; end;
    for _, pivot in ipairs({ 'game', 'char' }) do
        S.pivot, S.height = pivot, 0;
        fresh(2, 0.3);
        buttons[2] = true; mouse(0x204);
        cursor.x = cursor.x + 30;
        camera.update();
        for _ = 1, 5 do clock = clock + 0.1; camera.beginScene(true); end   -- standing: the rest learnt
        local c0, f0 = getCam();
        near(f0.z, 0, pivot .. ': no height: the game look-at height');
        S.height = 0.5;
        for _ = 1, 20 do clock = clock + 0.1; camera.beginScene(true); end   -- read back each frame: never piles up
        local c, f = getCam();
        near(f.z, 0.5, pivot .. ': raised by the setting, only once');
        near(c.z - f.z, c0.z - f0.z, pivot .. ': the camera goes up with it (same angle and distance)');
        S.height = 9;
        for _ = 1, 20 do clock = clock + 0.1; camera.beginScene(true); end
        _, f = getCam();
        near(f.z, camera.HEIGHT_MAX, pivot .. ': kept in range');
        S.height = 1;
        camera.O.near = 1;   -- a wall holding the camera in at 1 yalm: half the raise
        for _ = 1, 20 do clock = clock + 0.1; camera.beginScene(true); end
        _, f = getCam();
        near(f.z, 0.5, pivot .. ': less by a wall (a ceiling)');
        camera.O.near = nil;
        buttons[2] = nil; mouse(0x205);
    end
    S.pivot, S.height = nil, nil;
    entity.GetLocalPositionX, entity.GetLocalPositionY = gx, gy;
end);

test('steer autorun: a turn never slows the run animation the game plays for auto-run', function ()
    local A = 0x60000;
    local gx, gy, ga = entity.GetLocalPositionX, entity.GetLocalPositionY, entity.GetActorPointer;
    for _, off in ipairs(camera.ACTOR_YAW) do mem.f[A + off] = 1.0; end
    for _, p in ipairs(camera.ACTOR_POS) do mem.f[A + p[1]], mem.f[A + p[2]] = 12.5, -40.25; end
    mem.f[A + camera.ACTOR_FAR[1]], mem.f[A + camera.ACTOR_FAR[2]] = 12.5, -40.25;
    entity.GetActorPointer = function () return A; end;
    entity.GetLocalPositionX = function () return 12.5; end;
    entity.GetLocalPositionY = function () return -40.25; end;
    mem.u32[A + 0x7D8], mem.f[A + 0x7DC] = 0x206E7572, 0.8;      -- 'run ' at its full playback
    S.steer = 'autorun';
    fresh(2, 0.6);
    af.running = 0;
    buttons[2] = true; mouse(0x204); clock = clock + 0.5;   -- held: a steer, not a click
    camera.update();
    keys({ 0x11 });
    camera.update();
    mem.f[A + 0x7DC] = 0.62;                                    -- the game slowing it in a turn
    camera.update();
    near(mem.f[A + 0x7DC], 0.8, 'held at the full run before the game updates it');
    mem.f[A + 0x7DC] = 0.75;
    camera.beginScene(true);
    near(mem.f[A + 0x7DC], 0.8, 'and when the frame is drawn');
    mem.u32[A + 0x7D8], mem.f[A + 0x7DC] = 0x206B6C77, 0.3;      -- 'wlk ': another motion
    camera.update();
    near(mem.f[A + 0x7DC], 0.3, 'another motion is left alone');
    mem.u32[A + 0x7D8], mem.f[A + 0x7DC] = 0x206E7572, 0.6;
    keys({});                                                   -- stopped: no longer auto-run
    camera.update();
    near(mem.f[A + 0x7DC], 0.6, 'not running it: left to the game');
    S.steer = 'keys';                                           -- the keys left to the game: its own run
    keys({ 0x11 });
    camera.update();
    near(mem.f[A + 0x7DC], 0.6, 'the key run is left to the game');
    S.steer = nil;
    buttons[2] = nil; mouse(0x205);
    af.running = 0;
    mem.u32[A + 0x7D8], mem.f[A + 0x7DC] = nil, nil;
    entity.GetLocalPositionX, entity.GetLocalPositionY, entity.GetActorPointer = gx, gy, ga;
end);

test('the right button turns the character with the camera', function ()
    fresh(2, 0.3);
    buttons[2] = true; mouse(0x204);
    cursor.x = cursor.x + 30;
    camera.update();
    near(player.yaw, camera.headingFor(camera.O.yaw), 'facing the camera way');
    player.locked = 1;
    local before = player.yaw;
    cursor.x = cursor.x + 30;
    camera.update();
    near(player.yaw, before, 'left alone while locked on');
    player.locked = 0;
end);

test('the model\'s facing copies are written only when it is really the model', function ()
    local A = 0x50000;
    local read = function (a) return mem.f[a] or 0; end
    local function model(yaw, x, y)
        for _, off in ipairs(camera.ACTOR_YAW) do mem.f[A + off] = yaw; end
        for _, p in ipairs(camera.ACTOR_POS) do mem.f[A + p[1]], mem.f[A + p[2]] = x, y; end
        mem.f[A + camera.ACTOR_FAR[1]], mem.f[A + camera.ACTOR_FAR[2]] = x, y;
    end
    model(2.0, 31.3, -78.5);
    eq(camera.isModel(read, A, 31.3, -78.5), true, 'holds where the character stands');
    eq(camera.isModel(read, A, 31.3, -60), false, 'somewhere else');
    eq(camera.isModel(read, 0, 31.3, -78.5), false, 'no model');
    model(0, 0, 0);
    eq(camera.isModel(read, A, 0.2, 0.1), false, 'empty memory, standing at the origin');
    eq(camera.isModel(read, A, 31.3, -78.5), false, 'empty memory');
    model(2.0, 31.3, -78.5); mem.f[A + 0x9C8] = 0;
    eq(camera.isModel(read, A, 31.3, -78.5), false, 'every copy must hold it');
    model(2.0, 31.3, -78.5); mem.f[A + 0xA74], mem.f[A + 0xA7C] = 0, 0;
    eq(camera.isModel(read, A, 31.3, -78.5), true, 'the far end may be empty (as in game)');
    eq(#camera.modelYaws(read, A, 31.3, -78.5), 4, 'and then only the near facing copies are written');
    model(2.0, 31.3, -78.5);
    eq(#camera.modelYaws(read, A, 31.3, -78.5), 7, 'all of them while it holds the position');

    -- through the right button: the model turns with the camera, even with its copies apart; other data never
    entity.GetActorPointer = function () return A; end;
    entity.GetLocalPositionX = function () return 31.3; end;
    entity.GetLocalPositionY = function () return -78.5; end;
    fresh(2, 0.3);
    player.yaw = 1.0; model(1.0, 31.3, -78.5); mem.f[A + 0x048] = 1.4;   -- the game mid-turn
    buttons[2] = true; mouse(0x204);
    cursor.x = cursor.x + 30; camera.update();
    for _, off in ipairs(camera.ACTOR_YAW) do near(mem.f[A + off], player.yaw, 'copy turned'); end
    for _, off in ipairs(camera.ACTOR_YAW) do mem.f[A + off] = 2.9; end   -- the game turns it as it runs
    camera.beginScene(true);
    for _, off in ipairs(camera.ACTOR_YAW) do near(mem.f[A + off], player.yaw, 'facing the camera way when drawn'); end
    buttons[2] = nil; mouse(0x205);
    model(0, 0, 0);
    buttons[2] = true; mouse(0x204);
    cursor.x = cursor.x + 1; camera.update();
    for _, off in ipairs(camera.ACTOR_YAW) do eq(mem.f[A + off], 0, 'other data untouched'); end
    buttons[2] = nil; mouse(0x205);
    -- a model whose far end holds something else: the near copies turn, the far ones are left alone
    model(1.0, 31.3, -78.5);
    mem.f[A + 0xA74], mem.f[A + 0xA7C] = 0, 0;
    for _, off in ipairs({ 0xA68, 0xA88, 0xB34 }) do mem.f[A + off] = 0.01; end
    buttons[2] = true; mouse(0x204);
    cursor.x = cursor.x + 30; camera.update();
    near(mem.f[A + 0x048], player.yaw, 'near copy turned');
    for _, off in ipairs({ 0xA68, 0xA88, 0xB34 }) do eq(mem.f[A + off], 0.01, 'far data untouched'); end
    buttons[2] = nil; mouse(0x205);
    entity.GetActorPointer = function () return 0; end;
end);

test('mouse down raises the camera, mouse up lowers it, within the limits', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204);
    cursor.y = cursor.y + 20; camera.update();
    local _, pitch = drawn();
    eq(pitch > 0.3, true, 'higher');
    for _ = 1, 20 do cursor.y = cursor.y - 250; camera.update(); end
    _, pitch = drawn();
    near(pitch, math.rad(-60), 'lowest');
    for _ = 1, 20 do cursor.y = cursor.y + 250; camera.update(); end
    _, pitch = drawn();
    near(pitch, math.rad(75), 'highest');
end);

-- ---------------------------------------------------------------- holding the camera
test('the camera is held where it was left, against the game drifting it', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204);
    cursor.y = cursor.y - 100; camera.update();               -- lower it
    local _, low = drawn();
    buttons[2] = nil; mouse(0x205);
    local _, f = getCam();                                     -- the game pulls it up and out
    setCam(orbit.position(f, 0, low + 0.05, 11), f);
    camera.update();
    local _, pitch, dist = drawn();
    near(pitch, low, 'pitch held'); near(dist, 10, 'distance held');
    camera.beginScene(true);                                   -- and around each drawn frame
    setCam(orbit.position(f, 0, low + 0.05, 11), f);
    camera.endScene(true);
    _, pitch = drawn();
    near(pitch, low, 'held at endscene');
end);

test('the game\'s strafe locking its camera never takes it from the mouse, or from xihq\'s strafe', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204);
    af.locked = 1;                                             -- A with the right button: the game's Shift strafe
    cursor.x = cursor.x + 50; camera.update();
    near((drawn()), -50 * per, 'still turned by the mouse');
    eq(camera.O.active, true, 'still held');
    camera.turnInput = function () return 3; end;              -- a stale Turn left must not fight the mouse
    cursor.x = cursor.x + 50; camera.update();
    near((drawn()), -100 * per, 'only the mouse turned it');
    camera.turnInput = function () return 0; end;
    buttons[2] = nil; mouse(0x205);
    camera.strafing = function () return true; end;            -- Q/E: XIHQ's strafe, no button
    camera.update();
    eq(camera.O.active, true, 'kept while XIHQ strafes');
    camera.strafing = function () return false; end;
    local held = camera.O.yaw;
    local c, f = getCam();                                     -- the game swings its camera as the strafe ends
    local _, p, d = orbit.angles(c, f);
    setCam(orbit.position(f, held + 1.2, p, d), f);
    clock = clock + 0.5; camera.update();
    eq(camera.O.active, true, 'kept for a moment after: the lock outlasts the strafe');
    near(camera.O.yaw, held, 'the swing is not kept');
    near((drawn()), held, 'and the camera stays where it was');
    clock = clock + 1.0; camera.update();
    eq(camera.O.active, true, 'the game\'s lock alone never takes it');
    af.locked = 0;
end);

test('Shift alone (the game locks its camera) leaves the camera where it is', function ()
    clock = clock + 1.5; camera.update();
    eq(camera.O.active, true, 'held before');
    local held = camera.O.yaw;
    af.locked = 1;                                             -- Shift down, no move key, no button
    local c, f = getCam();
    local _, p, d = orbit.angles(c, f);
    setCam(orbit.position(f, held + 0.8, p, d), f);            -- the game swings its camera behind
    camera.update();
    eq(camera.O.active, true, 'still held while Shift is down');
    near(camera.O.yaw, held, 'the swing is not kept');
    near((drawn()), held, 'the camera stays put');
    af.locked = 0;                                             -- Shift up
    clock = clock + 0.3; camera.update();
    near((drawn()), held, 'still put just after');
    clock = clock + 1.5; camera.update();
    near((drawn()), held, 'and after');
end);

test('a turn the game makes itself (its camera keys) is kept', function ()
    clock = clock + 1.5; camera.update();                     -- not just after looking (see the grace test)
    local yaw0 = camera.O.yaw;
    local c, f = getCam();
    local _, p, d = orbit.angles(c, f);
    setCam(orbit.position(f, yaw0 + 0.3, p, d), f);
    camera.update();
    near((drawn()), yaw0 + 0.3, 'adopted');
    near(camera.O.yaw, yaw0 + 0.3, 'held there');
end);

test("the game's camera up / down (the arrow keys, as its I / K) tilts the held camera; a tilt without them is not kept", function ()
    clock = clock + 1.5; camera.update();
    local yaw0, pitch0 = camera.O.yaw, camera.O.pitch;
    local c, f = getCam();
    local _, _, d = orbit.angles(c, f);
    setCam(orbit.position(f, yaw0, pitch0 + 0.1, d), f);     -- the game moved it, no key held (its ground nudge)
    keys({});
    camera.update();
    near(camera.O.pitch, pitch0, 'not kept');
    c, f = getCam();
    _, _, d = orbit.angles(c, f);
    setCam(orbit.position(f, yaw0, pitch0 - 0.1, d), f);     -- K held: the game tilts its camera
    keys({ 0x25 });
    camera.update();
    near(camera.O.pitch, pitch0 - 0.1, 'kept');
    near(select(2, drawn()), pitch0 - 0.1, 'drawn there');
    keys({});
    camera.update();
    near(camera.O.pitch, pitch0 - 0.1, 'stays');
end);

test("the game's camera up / down tilting between XIHQ's writes (begin to end, as in game) is kept too", function ()
    clock = clock + 1.5; camera.update();
    local pitch0 = camera.O.pitch;
    keys({ 0x17 });                                            -- I held (the up arrow)
    for _ = 1, 5 do
        camera.update();
        camera.beginScene(true);
        local c, f = getCam();                                 -- the game's camera code: up a little
        local yaw, p, d = orbit.angles(c, f);
        setCam(orbit.position(f, yaw, p + 0.02, d), f);
        camera.endScene(true);
    end
    near(camera.O.pitch, pitch0 + 0.1, 'five frames of 0.02 kept', 1e-3);
    keys({});
    camera.update(); camera.beginScene(true);
    local c, f = getCam();
    local yaw, p, d = orbit.angles(c, f);
    setCam(orbit.position(f, yaw, p + 0.02, d), f);            -- the game nudging it with no key held
    camera.endScene(true);
    near(camera.O.pitch, pitch0 + 0.1, 'not kept', 1e-3);
end);

test("the game's camera left / right (the arrow keys, as its J / L) turning between XIHQ's writes is kept; without them not", function ()
    clock = clock + 1.5; camera.update();
    local yaw0 = camera.O.yaw;
    keys({ 0x24 });                                            -- J held (the left arrow)
    for _ = 1, 5 do
        camera.update();
        camera.beginScene(true);
        local c, f = getCam();                                 -- the game's camera code: round a little
        local yaw, p, d = orbit.angles(c, f);
        setCam(orbit.position(f, yaw + 0.03, p, d), f);
        camera.endScene(true);
    end
    near(camera.O.yaw, yaw0 + 0.15, 'five frames of 0.03 kept', 1e-3);
    keys({});
    camera.update(); camera.beginScene(true);
    local c, f = getCam();
    local yaw, p, d = orbit.angles(c, f);
    setCam(orbit.position(f, yaw + 0.03, p, d), f);            -- the game's own swing, no key held
    camera.endScene(true);
    near(camera.O.yaw, yaw0 + 0.15, 'not kept', 1e-3);
end);

test('first person, lock-on and zoning give the camera back to the game', function ()
    eq(camera.O.active, true);
    af.firstPerson = 1;
    camera.update();
    eq(camera.O.active, false, 'first person');
    af.firstPerson = 0;
    local _, f = getCam();
    setCam(orbit.position(f, 1, 0.5, 4), f);                   -- the game's own camera now
    camera.update();
    near((drawn()), 1, 'left to the game');
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    S.battle_keep = false;                                     -- the game's battle camera chosen
    af.lockedOn = 1; camera.update();
    eq(camera.O.active, false, 'locked on');
    af.lockedOn = 0;
    S.battle_keep = nil;
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    camera.packet_in({ id = 0x00A });
    eq(camera.O.active, false, 'zone');
    eq(camera.L.looking, nil, 'look ended');
end);

test('after a zone, XIHQ takes the camera back behind the character once the zone is in, at the zoom it had', function ()
    fresh(0, 0.3);
    player.yaw = camera.headingFor(2);                          -- the character faces away from yaw 2
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    camera.O.dist, camera.O.pitch = 8, 0.4;
    camera.packet_in({ id = 0x00B });                           -- zoning out
    camera.packet_in({ id = 0x00A });                           -- in
    eq(camera.O.active, false, 'the game has it while zoning');
    local _, f = getCam();
    setCam(orbit.position(f, 0.5, 0.1, 31), f);                 -- the game's camera still far off at the zone line
    camera.update();
    eq(camera.O.active, false, 'not at once: the zone is still coming in');
    clock = clock + camera.ZONE_SETTLE + 0.1;
    camera.update();
    eq(camera.O.active, true, 'taken back without a click');
    near(camera.O.dist, 8, 'at the zoom it had, not 31');
    near(camera.O.pitch, 0.4, 'and its angle');
    near(camera.O.yaw, camera.behindCharacter(), 'behind the character');
    near(select(3, drawn()), 8, 'drawn there', 0.3);
end);

test('a zone through a door (out of the world before the zone packet): the camera is taken back the same way', function ()
    fresh(0, 0.3);
    player.yaw = camera.headingFor(2);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    camera.O.dist, camera.O.pitch = 2.22, 0.4;
    local gs = require('lib.gamestate');
    local was = gs.loggedIn;
    local inWorld = false;
    gs.loggedIn = function () return inWorld; end
    camera.update();
    eq(camera.O.active, false, 'out of the world: the game has it');
    camera.packet_in({ id = 0x00B });
    for _ = 1, 20 do clock = clock + 0.1; camera.update(); end
    eq(camera.O.active, false, 'still loading');
    camera.packet_in({ id = 0x00A });
    inWorld = true;
    local _, f = getCam();
    setCam(orbit.position(f, 0.5, 0.1, 3.16), f);              -- the game's own zoom
    camera.update();
    eq(camera.O.active, false, 'not at once');
    clock = clock + camera.ZONE_SETTLE + 0.1;
    camera.update();
    eq(camera.O.active, true, 'taken back');
    near(camera.O.dist, 2.22, 'at the zoom from before, not the game zoom');
    near(camera.O.yaw, camera.behindCharacter(), 'behind the character');
    gs.loggedIn = was;
end);

test('a camera taken from the game far off keeps a zoom within the limits', function ()
    fresh(0, 0.3);
    local _, f = getCam();
    setCam(orbit.position(f, 0.5, 0.1, 50), f);
    mouse(0x20A, nil, nil, -120);                               -- the wheel takes it
    eq(camera.O.dist <= S.zoom_max, true, 'within the farthest zoom: ' .. camera.O.dist);
end);

test('locked on (engaged), XIHQ keeps its camera: mouselook and zoom carry on, the game keeps the facing', function ()
    S.steer = 'autorun';
    fresh(1, 0.3);
    af.running = 0;
    buttons[2] = true; mouse(0x204); clock = clock + 0.5; camera.update();
    af.lockedOn = 1; af.locked = 1;                            -- engaging locks on (and the camera with it)
    player.locked = 1;
    camera.update();
    eq(camera.O.active, true, 'still held by XIHQ');
    local before = player.yaw;
    cursor.x = cursor.x + 50; camera.update();
    near((drawn()), 1 - 50 * per, 'the mouse turns it');
    near(player.yaw, before, 'the character is left facing the target');
    local k = keys({ 0x11 });
    eq(k[0x11], 0x80, 'W goes to the game: it moves around the target');
    eq(af.running, 0, 'no auto-run');
    buttons[2] = nil; mouse(0x205);
    clock = clock + 2; camera.update(); camera.update();
    eq(camera.O.active, true, 'let go: still held by XIHQ');
    af.lockedOn, af.locked, player.locked = 0, 0, 0;
    S.steer = nil;
end);

test('after first person XIHQ takes the camera back at once, at the zoom it had', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();         -- XIHQ holds it (a look)
    buttons = {}; mouse(0x205); camera.update();               -- and lets go
    local _, _, d0 = drawn();
    af.firstPerson = 1;
    camera.update();
    eq(camera.O.active, false, 'the game has it');
    af.firstPerson = 0;
    local _, f = getCam();
    setCam(orbit.position(f, 1, 0.5, 4), f);                   -- the game's camera, at its own zoom
    camera.update();
    eq(camera.O.active, true, 'taken back without a click');
    local y, _, d = drawn();
    near(y, 1, 'facing where the game left it');
    near(d, d0, 'at the zoom it had');
end);

test('the game has the camera in a cutscene; after it the camera eases back to the angle and zoom it had', function ()
    local gs = require('lib.gamestate');
    local ev, hid = gs.event, gs.interfaceHidden;
    fresh(0.5, 0.265);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons = {}; mouse(0x205); camera.update();
    local y0, p0, d0 = drawn();
    gs.event = function () return true; end
    gs.interfaceHidden = function () return true; end          -- a cutscene hides the interface
    camera.update();
    eq(camera.O.active, false, 'the game has it for the cutscene');
    local _, f = getCam();
    setCam(orbit.position(f, 2.0, 0.419, 4), f);                -- the cutscene camera's own angle
    camera.update();
    gs.event, gs.interfaceHidden = ev, hid;
    camera.update();
    eq(camera.O.active, true, 'taken back');
    local y = drawn();
    eq(math.abs(y - y0) > 0.1, true, 'not snapped back');
    for _ = 1, 12 do clock = clock + 0.05; camera.update(); end
    local p, d;
    y, p, d = drawn();
    near(y, y0, 'eased to the yaw it had'); near(p, p0, 'the pitch it had'); near(d, d0, 'the zoom it had');
end);

test('in a plain dialogue XIHQ keeps its camera: the event camera never swings it', function ()
    local gs = require('lib.gamestate');
    local ev = gs.event;
    local gx, gy = entity.GetLocalPositionX, entity.GetLocalPositionY;
    entity.GetLocalPositionX = function () return 0.3; end;
    entity.GetLocalPositionY = function () return 0; end;
    fresh(0.5, 0.265);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons = {}; mouse(0x205); camera.update();
    local y0, p0 = drawn();
    gs.event = function () return true; end                   -- talking to an NPC
    camera.update();
    eq(camera.O.active, true, 'still held by XIHQ');
    local _, f = getCam();
    setCam(orbit.position(f, 2.0, 0.419, 4), f);                -- the event camera swings it
    clock = clock + 2; camera.update();
    local y, p = drawn();
    near(y, y0, 'the yaw stays'); near(p, p0, 'the pitch stays');
    -- turned off: the game's event camera, as before
    S.event_keep = false;
    camera.update();
    eq(camera.O.active, false, 'event_keep off: the game has it');
    S.event_keep = nil;
    gs.event = ev;
    camera.update();
    entity.GetLocalPositionX, entity.GetLocalPositionY = gx, gy;
end);

test('a right press neither turns the camera nor the character until it moves or is held', function ()
    fresh(1, 0.3);
    player.yaw = -0.326;
    buttons[2] = true; mouse(0x204, 640, 360);
    camera.beginScene(true);
    camera.update();
    keys({});
    cursor.x = cursor.x + 3; camera.update();                  -- a twitch, under drag_px
    near(player.yaw, -0.326, 'the character stays (it may be a click on an NPC)');
    near((drawn()), 1, 'the camera stays');
    eq(camera.steering(), false, 'not steering yet');
    cursor.x = cursor.x + 10; camera.update();                 -- now a drag
    eq(camera.steering(), true, 'a drag steers');
    near(player.yaw, camera.headingFor(camera.O.yaw), 'and turns the character');
    buttons[2] = nil; mouse(0x205);
    -- held still past the click time: a steer too
    fresh(1, 0.3);
    player.yaw = -0.326;
    buttons[2] = true; mouse(0x204, 640, 360);
    camera.update();
    near(player.yaw, -0.326, 'not yet');
    clock = clock + 0.5; camera.update();
    near(player.yaw, camera.headingFor(camera.O.yaw), 'held: the character turns');
    buttons[2] = nil; mouse(0x205);
end);

test('the wheel zooms', function ()
    fresh(0, 0.3);
    eq(mouse(0x20A, nil, nil, 120).blocked, true, 'wheel taken');
    camera.update();
    local _, _, d = drawn();
    near(d, 10 * 0.88, 'in a step');
    for _ = 1, 100 do mouse(0x20A, nil, nil, 120); end
    camera.update();
    _, _, d = drawn();
    near(d, 1.5, 'closest');
    io.WantCaptureMouse = true;
    eq(mouse(0x20A, nil, nil, -120).blocked, false, 'over a window: left alone');
    io.WantCaptureMouse = false;
end);

test('the ground brings the camera in along the line of sight, up to behind the feet', function ()
    fresh(0, 0.3);
    player.z = -0;                                             -- feet at height 0; the look-at point is at 0 + 1.5
    local _, f = getCam();
    f.z = 1.5;
    setCam(orbit.position(f, 0, 0.3, 10), f);
    buttons[2] = true; mouse(0x204); camera.update();
    cursor.y = cursor.y - 150; camera.update();                -- a little below level
    local c = getCam();
    local _, pitch, d = drawn();
    near(c.z, 0.3, 'resting on the ground');
    eq(d < 10, true, 'brought in');
    near(pitch, camera.O.pitch, 'at the angle asked for');
    for _ = 1, 20 do cursor.y = cursor.y - 250; camera.update(); end
    c = getCam();
    _, pitch, d = drawn();
    near(pitch, math.rad(-60), 'lowest angle');
    eq(d < 2, true, 'close behind the feet, looking up');
    near(camera.O.dist, 10, 'the zoom is kept for when there is room');
    player.z = 100;
end);

test('the reach patch lets the game camera sit as far out as the zoom, and is undone', function ()
    local reach = require('modules.camera.reach');
    local real = ashita.memory.find;
    local sigs = {
        { 'D905????????D8F1D84C2410D95C2410DDD88B16', 0x02, 0x05D9 }, { 'D905????????D8F1D84C2410D95C2410DDD88B06', 0x02, 0x05D9 },
        { '743CE8????????D95C2410E8????????D80D????????', 0x12, 0x0DD8 }, { '7440E8????????D95C2410E8????????D80D????????', 0x12, 0x0DD8 },
        { '7E3FE8????????D95C2410E8????????D80D????????', 0x12, 0x0DD8 }, { '7D54E8????????D95C2410E8????????D80D????????', 0x12, 0x0DD8 },
        { 'EB24D9442410D81D????????', 0x08, 0x1DD8 }, { 'D9442410D825????????51D80D', 0x06, 0x25D8 },
    };
    local at = {};
    mem.u16 = mem.u16 or {};
    mem.f[0x1B000] = 6.0;
    for i, s in ipairs(sigs) do
        local base = 0xA000 + i * 0x100;
        at[s[1]] = base;
        mem.u16[base + s[2] - 2] = s[3];
        mem.u32[base + s[2]] = 0x1B000;
    end
    ashita.memory.find = function (_, _, sig) return at[sig] or real(_, _, sig); end
    reach.remove();
    eq(reach.install(31), true);
    local slot = mem.u32[0xA100 + 0x02];
    eq(slot ~= 0x1B000, true, 'orbit reads the XIHQ limit');
    eq(mem.u32[0xA800 + 0x06], slot, 'every reader does');
    eq(mem.f[slot], 31, 'which is past the zoom');
    reach.set(21);
    eq(mem.f[slot], 21, 'follows the setting');
    reach.remove();
    eq(mem.u32[0xA100 + 0x02], 0x1B000, 'put back');
    mem.u32[0xA300 + 0x12] = 0x1C000; mem.f[0x1C000] = 15;     -- another tool holds one reader at 15
    eq(reach.install(31), false, 'all or none');
    eq(mem.u32[0xA100 + 0x02], 0x1B000, 'nothing changed');
    mem.f[0x1C000] = 40;                                        -- far enough already
    eq(reach.install(31), true);
    eq(mem.u32[0xA300 + 0x12], 0x1C000, 'the other tool keeps its site');
    reach.remove();
    ashita.memory.find = real;
end);

test('the push patch makes the game push the camera fully out of walls, and is undone', function ()
    local push = require('modules.camera.push');
    local real = ashita.memory.find;
    mem.u16 = { [0x7000 + 0x0F - 2] = 0x0DD8, [0x7000 + 0x1F - 2] = 0x0DD8 };
    mem.u32[0x7000 + 0x0F], mem.u32[0x7000 + 0x1F] = 0x8000, 0x8000;
    mem.f[0x8000] = 0.125;
    ashita.memory.find = function (_, _, sig) if sig == '8D54242C8D44242CD8C9525550' then return 0x7000; end return real(_, _, sig); end
    push.remove();
    eq(push.install(), true);
    local slot = push.slot;
    eq(mem.u32[0x700F], slot, 'x reads the XIHQ factor');
    eq(mem.u32[0x701F], slot, 'z too');
    eq(mem.f[slot], 1.0, 'which is 1');
    push.remove();
    eq(mem.u32[0x700F], 0x8000, 'put back');
    mem.f[0x8000] = 1.0;                                       -- another tool already made it 1.0
    push.install();
    eq(mem.u32[0x700F], 0x8000, 'left alone');
    push.remove();
    mem.u16[0x700D] = 0x1234;                                  -- another tool replaced the instruction
    mem.f[0x8000] = 0.125;
    push.install();
    eq(mem.u32[0x700F], 0x8000, 'left alone');
    push.remove();
    ashita.memory.find = real;
end);

-- ---------------------------------------------------------------- the cursor
test('a cursor that strays far is sent back to the centre, and the turn stays smooth', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204);
    camera.update();
    local y0 = drawn();
    for _ = 1, 10 do cursor.x = cursor.x + 50; camera.update(); end   -- 500 px right: past the reach once
    near((drawn()), y0 - 500 * per, '500 px of turn, none lost or doubled at the jump back');
    eq(math.abs(cursor.x - 1000) <= 300, true, 'kept near the centre');
end);

test('when a way of moving the cursor is blocked, the next one is tried, and nothing spins meanwhile', function ()
    camera.W.method, camera.W.fails, camera.W.proven = 1, 0, false;
    moveWorks[1] = false;
    fresh(0, 0.3);
    cursor.x = 1500;                                           -- press away from the centre
    buttons[2] = true; mouse(0x204);
    local y0 = drawn();
    camera.update();
    near((drawn()), y0, 'still mouse, blocked move: no spin');
    for _ = 1, 4 do camera.update(); end
    eq(camera.W.method, 2, 'moved on to the second way');
    cursor.x = cursor.x + 20; camera.update();
    near((drawn()), y0 - 20 * per, 'turns by the real movement');
    buttons[2] = nil; mouse(0x205);
    eq(cursor.x, 1500, 'put back where it was pressed');
    moveWorks[1] = true;
end);

-- In game: SetCursorPos, proven, stopped moving the cursor in a long right-button look: it ran to the screen's edge
-- (the turn stopping there), and the release came there too.
test('a way that worked stopping mid-look: the next is tried; let go, the cursor is back where the press began', function ()
    camera.W.method, camera.W.fails, camera.W.proven = 1, 0, true;
    fresh(0, 0.3);
    cursor.x, cursor.y = 1300, 500;
    buttons[2] = true; mouse(0x204);
    eq(cursor.x, 1000, 'sent to the centre');
    moveWorks[1] = false;                                      -- it stops working
    for _ = 1, 30 do cursor.x = cursor.x + 40; camera.update(); end
    eq(camera.W.method ~= 1, true, 'moved on from the way that stopped');
    eq(math.abs(cursor.x - 1000) <= 400, true, 'kept near the centre again: ' .. cursor.x);
    buttons[2] = nil; mouse(0x205);
    eq(cursor.x, 1300, 'back where the press began (x)'); eq(cursor.y, 500, '(y)');
    moveWorks[1] = true;
    camera.W.method, camera.W.fails, camera.W.proven = 1, 0, true;
end);

test('let go while the way in use fails: put back by another way all the same', function ()
    camera.W.method, camera.W.fails, camera.W.proven = 1, 0, true;
    fresh(0, 0.3);
    cursor.x, cursor.y = 1200, 650;
    buttons[2] = true; mouse(0x204);
    for _ = 1, 3 do cursor.x = cursor.x + 30; camera.update(); end
    moveWorks[1] = false;
    buttons[2] = nil; mouse(0x205);
    eq(cursor.x, 1200, 'back where the press began'); eq(cursor.y, 650);
    moveWorks[1] = true;
    camera.W.method, camera.W.fails, camera.W.proven = 1, 0, true;
end);

test('a pointer that says where it is (a stream, a pen) puts the cursor back: no spin, and the way that moves it kept', function ()
    camera.W.method, camera.W.fails, camera.W.proven = 1, 0, true;
    fresh(0, 0.3);
    local px = 1500;                                           -- where the pointer is
    cursor.x = px;
    buttons[2] = true; mouse(0x204);
    eq(cursor.x, 1000, 'sent to the centre');
    local y0 = drawn();
    for i = 1, 12 do
        px = px + 10;
        if i % 3 == 0 then cursor.x = px; end                  -- its moves come every few frames: the cursor back where it points
        camera.update();
    end
    near((drawn()), y0 - 120 * per, 'turned by the 120 px it moved, not the jump back');
    eq(cursor.x, px, 'left where it points for this look');
    eq(camera.W.method, 1, 'SetCursorPos kept: it works');
    buttons[2] = nil; mouse(0x205);
    -- a mouse again: the next look sends it to the centre as before
    cursor.x = 1500;
    buttons[2] = true; mouse(0x204);
    eq(cursor.x, 1000, 'sent to the centre again');
    for _ = 1, 10 do cursor.x = cursor.x + 50; camera.update(); end
    eq(math.abs(cursor.x - 1000) <= 300, true, 'kept near the centre');
    buttons[2] = nil; mouse(0x205);
end);

test('the same pointer with a way that moves the cursor later (SendInput, as in game): no spin', function ()
    local pending;
    local savedMove = camera.sys.move;
    camera.sys.move = { { name = 'queued', later = true, fn = function (x, y) pending = { x, y }; end } };
    camera.W.method, camera.W.fails, camera.W.proven = 1, 0, true;
    fresh(0, 0.3);
    local px = 1500;
    cursor.x = px;
    buttons[1] = true; mouse(0x201);                           -- a left drag
    for _ = 1, 3 do cursor.x = cursor.x + 3; mouse(0x200); camera.update(); end
    px = cursor.x;
    local y0 = drawn();
    for i = 1, 12 do
        px = px + 10;
        if pending then cursor.x, cursor.y = pending[1], pending[2]; pending = nil; end   -- the queued move gets there
        if i % 3 == 0 then cursor.x = px; end                  -- the pointer's own move: back where it points
        camera.update();
    end
    near((drawn()), y0 - 120 * per, 'turned by the 120 px it moved, not the jumps back', 1e-3);
    buttons[1] = nil; mouse(0x202);
    camera.sys.move = savedMove;
end);

test('a fast mouse swipe landing near where it was sent from is no pointer put back: the turn never stops', function ()
    -- (a tester's log: reach 270, frames of 140-180 px with SendInput, and the look stopped at the screen's edge)
    local pending;
    local savedMove = camera.sys.move;
    camera.sys.move = { { name = 'queued', later = true, fn = function (x, y) pending = { x, y }; end } };
    camera.W.method, camera.W.fails, camera.W.proven = 1, 0, true;
    fresh(0, 0.3);
    cursor.x = 1000;
    buttons[2] = true; mouse(0x204);
    local was, turned = drawn(), 0;
    for _ = 1, 24 do
        if pending then cursor.x, cursor.y = pending[1], pending[2]; pending = nil; end   -- the queued move gets there
        cursor.x = cursor.x + 170;                             -- then the mouse's own move, from there
        camera.update();
        local now = drawn();
        turned = turned + math.atan2(math.sin(now - was), math.cos(now - was));
        was = now;
    end
    eq(camera.L.absolute, nil, 'still kept near the centre');
    eq(math.abs(cursor.x - 1000) <= 300 + 170, true, 'near the centre, not at the edge');
    near(turned, -24 * 170 * per, 'turned by every px it moved', 1e-3);
    buttons[2] = nil; mouse(0x205);
    camera.sys.move = savedMove;
end);

test('a jump no hand makes in a frame is left out', function ()
    camera.W.method, camera.W.fails, camera.W.proven = 1, 0, true;
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204);
    camera.update();
    local y0 = drawn();
    camera.L.last = { 1000 - 900, 600 };                       -- (as if the cursor had been put 900 px away)
    camera.update();
    near((drawn()), y0, 'no turn');
    buttons[2] = nil; mouse(0x205);
end);

-- ---------------------------------------------------------------- a gamepad
-- A tester broke the right stick's camera: XIHQ's held camera was written every frame, undoing the stick's turn.
local function xstate(rx, ry)
    local s = ffi.new('xihq_xinput_state');
    s.Gamepad.sThumbRX, s.Gamepad.sThumbRY = rx, ry or 0;
    return { state = s };
end

test("a pad's right stick gives the held camera back to the game, and it stays the game's until the mouse takes it", function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    cursor.x = cursor.x + 40; camera.update();
    buttons[2] = nil; mouse(0x205); camera.update();
    eq(camera.O.active, true, 'held after a look');
    camera.xinput_state(xstate(3000));
    eq(camera.O.active, true, 'a stick at rest changes nothing');
    camera.xinput_state(xstate(-30000));
    eq(camera.O.active, false, 'the stick: the game has it');
    -- the game turns its camera by the stick: nothing undoes it, nor takes it back for a height setting
    local focal = { x = 0, y = 0, z = 0 };
    setCam(orbit.position(focal, 1.0, 0.3, 10), focal);
    S.height = 0.5;
    for _ = 1, 5 do clock = clock + 0.1; camera.update(); camera.beginScene(true); camera.endScene(true); end
    near((gameAngles()), 1.0, 'the turn stands', 1e-3);
    eq(camera.O.active, false, 'not taken back for the height setting');
    S.height = nil;
    buttons[2] = true; mouse(0x204); camera.update();
    eq(camera.O.active, true, 'a mouse look takes it again');
    camera.xinput_state(xstate(30000));
    eq(camera.O.active, true, 'the stick during a look: the look keeps it');
    buttons[2] = nil; mouse(0x205);
end);

test('a DirectInput pad: its right stick pushed gives the camera back; drift and the left stick do not', function ()
    fresh(0, 0.3);
    camera.L.di = nil;
    mouse(0x20A, nil, nil, 120);                               -- a wheel zoom holds the camera
    eq(camera.O.active, true, 'held by the zoom');
    camera.dinput_button({ button = 20, state = 32767 });      -- the first: where it is
    camera.dinput_button({ button = 20, state = 32900 });
    clock = clock + 0.5;
    camera.dinput_button({ button = 20, state = 32700 });
    camera.dinput_button({ button = 0, state = 0 });           -- the left stick
    camera.dinput_button({ button = 4, state = 65535 });
    eq(camera.O.active, true, 'drift and the left stick: still held');
    camera.dinput_button({ button = 20, state = 40000 });
    camera.dinput_button({ button = 20, state = 50000 });
    eq(camera.O.active, false, 'pushed: the game has it');
    mouse(0x20A, nil, nil, 120);
    eq(camera.O.active, true, 'the wheel takes it again');
    camera.L.di = nil;
end);

-- The user, with a pad: "the camera is drifting away from the player ala XI's camera in controller mode. If XIHQ
-- camera is enabled, it should feel just as snappy and connected as the KB/Mouse camera."
local padAx = {};
local fakePad = { on = true, context = 'field', vcursor = { on = false }, S = {},
    state = function () return {}, padAx; end };
local function withPad(fn)
    local was = package.loaded['modules.pad.init'];
    package.loaded['modules.pad.init'] = fakePad;
    local ok, err = pcall(fn);
    package.loaded['modules.pad.init'] = was;
    padAx = {};
    fakePad.on, fakePad.context, fakePad.vcursor.on, fakePad.S = true, 'field', false, {};
    if not ok then error(err, 0); end
end
local function frames(n, dt)
    for _ = 1, n do clock = clock + dt; camera.update(); camera.beginScene(true); camera.endScene(true); end
end

-- The user: the right stick didn't steer auto-run in controller mode. It does, as the right button does.
test("controller mode, auto-running: the right stick steers the run where the camera looks; standing, it only turns the camera", function ()
    withPad(function ()
        fresh(0, 0.3);
        camera.L.lastT = nil; frames(1, 0.1);
        af.running, af.dx, af.dy = 1, 1, 0;                    -- the player's auto-run
        padAx.rx = 1; frames(5, 0.1);
        local ahead = camera.O.yaw + math.pi;
        eq(math.abs(camera.O.yaw) > 0.5, true, "XIHQ's camera turned");
        near(af.dx, math.cos(ahead), 'the run where it looks', 1e-6); near(af.dy, math.sin(ahead), nil, 1e-6);
        near(player.yaw, camera.headingFor(camera.O.yaw), 'faced along it', 1e-6);
        padAx.rx = 0; frames(3, 0.1);
        near(af.dx, math.cos(ahead), 'let go: on that way', 1e-6);
        eq(af.running, 1, 'running on');
        -- standing: the stick turns only the camera
        af.running, af.dx, af.dy = 0, 0, 0;
        player.yaw = 0.5;
        padAx.rx = 1; frames(3, 0.1); padAx.rx = 0;
        near(player.yaw, 0.5, 'standing: the character left alone', 1e-9); eq(af.dx, 0, 'nothing run');
        -- the game's camera (XIHQ's off): the stick goes to it; the run follows its look while the stick is out
        camera.allowed = function () return false; end
        camera.release('test');
        af.running, af.dx, af.dy = 1, 1, 0;
        local focal = { x = 0, y = 0, z = 0 };
        padAx.rx = 1;
        setCam(orbit.position(focal, 1.2, 0.3, 10), focal);   -- the game turns its camera by the stick
        frames(1, 0.05);
        near(af.dx, math.cos(1.2 + math.pi), "the run where the game's camera looks", 1e-3);
        near(af.dy, math.sin(1.2 + math.pi), nil, 1e-3);
        padAx.rx = 0;
        setCam(orbit.position(focal, 1.4, 0.3, 10), focal);   -- coming round a moment after
        frames(1, 0.05);
        near(af.dx, math.cos(1.4 + math.pi), 'a moment after the stick: followed', 1e-3);
        frames(8, 0.05);
        setCam(orbit.position(focal, 2.5, 0.3, 10), focal);   -- the game's camera moved later, by something else
        frames(1, 0.05);
        near(af.dx, math.cos(1.4 + math.pi), 'later: left alone', 1e-3);
        camera.allowed = function () return true; end
        af.running, af.dx, af.dy = 0, 0, 0;
    end);
end);

-- The user, locked on in controller mode: panning "very jerky and not smooth at all". The lock's pull undid ~80% of
-- each push every frame (the stick and the lock fighting) and swung back at 3 rad/s on release.
test("controller mode, locked on: the right stick turns the camera as freely as unlocked (the lock leaves it alone); let go, it stays a moment, then eases back to the target gently", function ()
    local gx, gy = entity.GetLocalPositionX, entity.GetLocalPositionY;
    entity.GetLocalPositionX = function () return 0.6; end;
    entity.GetLocalPositionY = function () return 0.2; end;
    local ok, err = pcall(withPad, function ()
        fresh(1.5, 0.3);
        camera.L.lastT = nil; frames(1, 0.05);
        buttons[2] = true; mouse(0x204); clock = clock + 0.5;    -- XIHQ's camera held (a look)
        cursor.x = cursor.x + 30; camera.update();
        buttons[2] = nil; mouse(0x205);
        camera.lockTarget = function () return 20.6, 0.2; end   -- 20 yalms east
        af.lockedOn = 1;
        frames(60, 0.05);
        near(camera.O.yaw, math.pi, 'framed by the lock', 0.02);
        eq(camera.padTakes(), true, "XIHQ's camera takes the stick, locked on");
        -- full right for 0.5 s: the whole turn, as unlocked (180 degrees a second), each frame the same step
        padAx.rx = 1;
        local y0 = camera.O.yaw;
        local steps, last = {}, camera.O.yaw;
        for _ = 1, 10 do
            frames(1, 0.05);
            steps[#steps + 1] = orbit.angleDiff(camera.O.yaw, last); last = camera.O.yaw;
        end
        for i = 2, #steps do near(steps[i], steps[1], 'an even pan, frame to frame', 1e-6); end
        near(orbit.angleDiff(camera.O.yaw, y0), -math.rad(180) * 0.5, 'not pulled back while it turns', 1e-6);
        -- let go: held where it was left, then back, never faster than PAD_LOCK_SPEED
        padAx.rx = 0;
        local left = camera.O.yaw;
        frames(math.floor(camera.PAD_LOCK_HOLD / 0.05) - 1, 0.05);
        near(camera.O.yaw, left, 'let go: stays a moment', 1e-9);
        local fastest, prev = 0, camera.O.yaw;
        for _ = 1, 80 do
            frames(1, 0.05);
            fastest = math.max(fastest, math.abs(orbit.angleDiff(camera.O.yaw, prev)) / 0.05); prev = camera.O.yaw;
        end
        eq(fastest <= camera.PAD_LOCK_SPEED + 1e-6, true, ('eased back gently (%.2f rad/s at most)'):format(fastest));
        eq(fastest > 0.3, true, 'but it does come back');
        near(camera.O.yaw, math.pi, 'back behind, toward the target', 0.02);
        eq(camera.L.padLockAt, nil, 'and the lock frames it as before');
    end);
    af.lockedOn = 0;
    camera.lockTarget = function () return nil; end
    withPad(function () frames(40, 0.05); end);
    entity.GetLocalPositionX, entity.GetLocalPositionY = gx, gy;
    if not ok then error(err, 0); end
end);

test("controller mode: the right stick turns XIHQ's camera at the pad's speeds; let go, it stays put", function ()
    withPad(function ()
        fresh(0, 0.3);
        camera.L.lastT = nil; frames(1, 0.1);
        eq(camera.padTakes(), true, 'XIHQ takes the stick');
        padAx.rx = 1;                                          -- all the way right for half a second
        frames(5, 0.1);
        eq(camera.O.active, true, 'held');
        near(camera.O.yaw, -math.rad(180) * 0.5, 'by default as the mouse moving right, 180 degrees a second', 1e-6);
        near((drawn()), camera.O.yaw, 'drawn so', 1e-3);
        local yaw, pitch = camera.O.yaw, camera.O.pitch;
        padAx.rx = 0.15;                                       -- let go (a stick at rest, inside the dead zone)
        frames(20, 0.1);
        near(camera.O.yaw, yaw, 'no drift', 1e-9); near(camera.O.pitch, pitch, 'nor up or down', 1e-9);
        eq(camera.O.active, true, 'still held: not handed to the game follow camera');
        near((drawn()), yaw, 'still drawn there', 1e-3);
        -- LB + the stick (the pad's zoom chord): its up / down zooms, not the camera's; left / right still turns
        eq(camera.padHold, false, 'there, not held');
        camera.padHold = true; padAx.rx, padAx.ry = 0, 1;
        frames(3, 0.1);
        near(camera.O.yaw, yaw, 'held for the zoom: up / down no turn', 1e-9); near(camera.O.pitch, pitch, 'nor up or down', 1e-9);
        padAx.rx, padAx.ry = 1, 1;
        frames(1, 0.1);
        eq(camera.O.yaw ~= yaw, true, 'a diagonal: still turns left / right'); near(camera.O.pitch, pitch, 'but not up or down', 1e-9);
        yaw = camera.O.yaw;
        camera.padHold = false;
        padAx.rx, padAx.ry = 0, 1;                             -- up, a tenth of a second
        frames(1, 0.1);
        near(camera.O.pitch, pitch - math.rad(110) * 0.1, 'by default as the mouse moving up, 110 degrees a second', 1e-6);
        padAx.ry = 0;
    end);
end);

test('controller mode: dead zone and curve; the pad page\'s speeds and inverts', function ()
    withPad(function ()
        eq(select(1, camera.stickCurve(0.19, 0)), 0, 'dead zone');
        local x = camera.stickCurve(0.6, 0);
        eq(x > 0 and x < 0.6 * 0.9, true, 'gentler near the middle');
        near((camera.stickCurve(1, 0)), 1, 'full at the edge', 1e-9);
        local dx, dy = camera.stickCurve(0.8, 0.6);
        near(dx / dy, 0.8 / 0.6, 'the same direction', 1e-9);
        fresh(0, 0.3);
        camera.L.lastT = nil; frames(1, 0.1);
        fakePad.S = { cam_speed_x = 90, invert_x = false };
        padAx.rx = 1;
        frames(2, 0.1);
        near(camera.O.yaw, math.rad(90) * 0.2, "invert off: the game's own way, at its speed", 1e-6);
        padAx.rx = 0;
        local p0 = camera.O.pitch;
        fakePad.S = { invert_y = false };
        padAx.ry = 1; frames(1, 0.1); padAx.ry = 0;
        near(camera.O.pitch, p0 + math.rad(110) * 0.1, "up / down invert off: the game's own way", 1e-6);
        padAx.ry = 1; for _ = 1, 40 do frames(1, 0.1); end
        near(camera.O.pitch, math.rad(S.pitch_max), 'kept to the angle limits', 1e-6);
    end);
end);

-- The user, after 33f84ea: "got rid of the inversion". Before it the stick went to the game: its copy turned over when
-- the pad's invert and the game's reversed setting differ (pad.invert), and the game reverses by its setting too.
test("controller mode: the stick turns XIHQ's camera as it turned the game's before, whatever the game's setting", function ()
    local realPad = require('modules.pad.init');
    local was = { now = realPad.sys.now, g = realPad.sys.gameInvert, S = realPad.S, on = realPad.on, ctx = realPad.context };
    local gameRev = false;
    realPad.sys.now = function () return clock; end
    realPad.sys.gameInvert = function () return gameRev; end
    realPad.on, realPad.context = true, 'field';
    for _, rev in ipairs({ false, true }) do
        for _, setting in ipairs({ 'nil', false, true }) do
            gameRev = rev;
            realPad.S, realPad.gameInvAt = { invert_x = setting ~= 'nil' and setting or nil,
                invert_y = setting ~= 'nil' and setting or nil }, {};
            local what = ('game reversed %s, pad invert %s'):format(tostring(rev), tostring(setting));
            package.loaded['modules.pad.init'] = realPad;
            local _, _, ix, iy = camera.padFeel();
            -- the old path: the game's own way, reversed by its setting, the copy turned over by pad.invert
            local oldX = camera.GAME_STICK_X * (rev and -1 or 1) * (realPad.invertX() and -1 or 1);
            local oldY = camera.GAME_STICK_Y * (rev and -1 or 1) * (realPad.invertY() and -1 or 1);
            eq(ix, oldX, 'left / right: ' .. what); eq(iy, oldY, 'up / down: ' .. what);
        end
    end
    -- divorced from the game's reversed settings (the user): never read for XIHQ's camera; the pad's setting alone
    for _, setting in ipairs({ 'nil', false }) do
        realPad.S = { invert_x = setting ~= 'nil' and setting or nil, invert_y = setting ~= 'nil' and setting or nil };
        package.loaded['modules.pad.init'] = realPad;
        gameRev = false; realPad.gameInvAt = {};
        local _, _, ax, ay = camera.padFeel();
        gameRev = true; realPad.gameInvAt = {};
        local _, _, bx, by = camera.padFeel();
        realPad.sys.gameInvert = function () error("the game's setting read"); end
        local _, _, cx, cy = camera.padFeel();
        realPad.sys.gameInvert = function () return gameRev; end
        eq(ax, bx, 'left / right: the game reversed or not'); eq(ay, by, 'up / down: the game reversed or not');
        eq(cx, ax, 'never read'); eq(cy, ay);
    end
    -- pinned: the defaults turn as the mouse does (docs/controller: up looks down, left turns right)
    realPad.S = {};
    local _, _, ix, iy = camera.padFeel();
    eq(ix, 1, 'default left / right: as the mouse'); eq(iy, -1, 'default up / down: as the mouse');
    -- apart from the mouse: its invert and sensitivity don't touch the stick, the pad's don't touch the mouse
    local mouseWas = { S.invert_x, S.invert_y, S.sensitivity };
    S.invert_x, S.invert_y, S.sensitivity = true, true, 0.5;
    local sx, sy, jx, jy = camera.padFeel();
    eq(jx, ix, "the mouse's invert: not the stick's"); eq(jy, iy);
    eq(sx, camera.PAD_SPEED_X, "the mouse's speed: not the stick's"); eq(sy, camera.PAD_SPEED_Y);
    S.invert_x, S.invert_y, S.sensitivity = mouseWas[1], mouseWas[2], mouseWas[3];
    package.loaded['modules.pad.init'] = nil;
    realPad.sys.now, realPad.sys.gameInvert, realPad.S, realPad.on, realPad.context, realPad.gameInvAt =
        was.now, was.g, was.S, was.on, was.ctx, {};
end);

test("controller mode: XIHQ's camera takes the stick only in the field, its camera on; otherwise the game's", function ()
    withPad(function ()
        fresh(0, 0.3);
        eq(camera.padTakes(), true, 'the field');
        fakePad.context = 'windows'; eq(camera.padTakes(), false, "XIHQ's windows: the pad's");
        fakePad.context = 'game'; eq(camera.padTakes(), false, 'a game menu');
        fakePad.context = 'field'; fakePad.vcursor.on = true; eq(camera.padTakes(), false, "the pad's cursor");
        fakePad.vcursor.on = false; fakePad.on = false; eq(camera.padTakes(), false, 'no controller mode');
        fakePad.on = true;
        af.firstPerson = 1; eq(camera.padTakes(), false, 'first person: the game\'s'); af.firstPerson = 0;
        camera.allowed = function () return false; end
        eq(camera.padTakes(), false, "XIHQ's camera off: handed to the game as before");
        camera.allowed = function () return true; end
        -- taken: the stick never gives the camera back to the game (it did, and the game's follow drifted)
        mouse(0x20A, nil, nil, 120);
        eq(camera.O.active, true, 'held');
        camera.xinput_state(xstate(-30000));
        eq(camera.O.active, true, 'still held: the stick is XIHQ\'s');
        -- a zoom by the pad (LB + the stick)
        local d = camera.O.dist;
        eq(camera.zoom(1), true); near(camera.O.dist, d * 0.88, 'a notch in', 1e-9);
        camera.zoom(-1000); near(camera.O.dist, S.zoom_max, 'kept to the zoom limits', 1e-9);
    end);
    -- no pad module: as before
    fresh(0, 0.3);
    mouse(0x20A, nil, nil, 120);
    camera.xinput_state(xstate(-30000));
    eq(camera.O.active, false, 'without controller mode: the game has it');
end);

-- In game: a left drag whose look began 263 px from the press (a pointer that jumps) was put back where the look
-- began, not where the button went down.
test('a left drag is put back where the button went down, not where the look began', function ()
    camera.W.method, camera.W.fails, camera.W.proven = 1, 0, true;
    fresh(0, 0.3);
    cursor.x, cursor.y = 1100, 650;
    buttons[1] = true; mouse(0x201);
    cursor.x = 1363; mouse(0x200);                             -- the drag's first move: far past drag_px
    eq(camera.L.looking, 'lmb');
    for _ = 1, 3 do cursor.x = cursor.x + 20; camera.update(); end
    buttons[1] = nil; mouse(0x202);
    eq(cursor.x, 1100, 'back where pressed (x)'); eq(cursor.y, 650, '(y)');
end);

-- In game (30 fps): swipes of 600-900 px a frame were left out as jumps, and the turn stalled.
test('at 30 fps a swipe a frame holds is a move, not a jump', function ()
    camera.W.method, camera.W.fails, camera.W.proven = 1, 0, true;
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204);
    clock = clock + 1 / 30; camera.update();
    local y0 = drawn();
    cursor.x = cursor.x + 700;                                 -- past the 60 fps limit (1.5 x reach 300)
    clock = clock + 1 / 30; camera.update();
    near((drawn()), y0 - 700 * per, 'turned by the swipe', 1e-3);
    local y1 = drawn();
    cursor.x = cursor.x + 700;
    clock = clock + 0.01; camera.update();                     -- the same in a 100th of a second: a jump
    near((drawn()), y1, 'left out');
    buttons[2] = nil; mouse(0x205);
end);

-- In game: every way missed early in a look (a fast mouse at 30 fps), and every look after ran to the screen's ends.
test('no way of moving the cursor working is never for good: tried again next look, and later in this one', function ()
    camera.W.method, camera.W.fails, camera.W.proven, camera.W.gaveUp = 1, 0, false, nil;
    moveWorks[1], moveWorks[2], moveWorks[3] = false, false, false;
    fresh(0, 0.3);
    cursor.x = 1500;
    buttons[2] = true; mouse(0x204);
    for _ = 1, 8 do cursor.x = cursor.x + 10; camera.update(); end
    eq(camera.sys.move[camera.W.method], nil, 'none worked');
    -- later in the same look: one works again
    moveWorks[2] = true;
    cursor.x = cursor.x + 10; camera.update();
    eq(camera.sys.move[camera.W.method], nil, 'not tried again at once');
    clock = clock + 1.1;
    for _ = 1, 4 do cursor.x = cursor.x + 10; camera.update(); end
    eq(camera.W.method, 2, 'tried again: the second way');
    eq(math.abs(cursor.x - 1000) <= 300, true, 'kept near the centre again: ' .. cursor.x);
    buttons[2] = nil; mouse(0x205);
    -- none again, then a new look starts over at once
    moveWorks[2] = false;
    buttons[2] = true; mouse(0x204);
    for _ = 1, 8 do cursor.x = cursor.x + 400; camera.update(); cursor.x = 1500; end
    eq(camera.sys.move[camera.W.method], nil, 'none worked');
    buttons[2] = nil; mouse(0x205);
    moveWorks[1] = true;
    cursor.x = 1500;
    buttons[2] = true; mouse(0x204);
    eq(camera.W.method, 1, 'the next look tries them all again');
    eq(cursor.x, 1000, 'and the cursor goes to the centre');
    buttons[2] = nil; mouse(0x205);
    moveWorks[1], moveWorks[2], moveWorks[3] = true, true, true;
    camera.W.method, camera.W.fails, camera.W.proven, camera.W.gaveUp = 1, 0, true, nil;
end);

-- ---------------------------------------------------------------- left button
-- A tester: "I see the cursor flash again when I release the drag".
test("a look's end with XIHQ's cursor coming back: one hiding step left for it, Windows' never shown between", function ()
    local real = package.loaded['modules.ui.cursor'];
    local take = true;
    package.loaded['modules.ui.cursor'] = { takeLookStep = function () return take; end };
    local ok, err = pcall(function ()
        fresh(0, 0.3);
        shown = 0;
        buttons[2] = true; mouse(0x204);
        eq(shown < 0, true, 'hidden for the look');
        buttons[2] = nil; mouse(0x205);
        eq(camera.L.looking, nil);
        eq(shown, -1, "one step left: the cursor module's");
        take = false;
        buttons[2] = true; mouse(0x204);
        buttons[2] = nil; mouse(0x205);
        eq(shown, 0, "XIHQ's not coming back: shown");
    end);
    package.loaded['modules.ui.cursor'] = real;
    shown = 0;
    if not ok then error(err, 0); end
end);

-- Retail: no mouse cursor after /addon unload xihq.
test('unload mid-look: the cursor shown whole, no step left for the cursor module (going too)', function ()
    local real = package.loaded['modules.ui.cursor'];
    local asked = 0;
    package.loaded['modules.ui.cursor'] = { takeLookStep = function () asked = asked + 1; return true; end };
    local ok, err = pcall(function ()
        fresh(0, 0.3);
        shown = 0;
        buttons[2] = true; mouse(0x204);
        eq(shown < 0, true, 'hidden for the look');
        camera.unload();
        eq(camera.L.looking, nil, 'the look over');
        eq(shown, 0, 'shown whole');
        eq(asked, 0, 'the cursor module not asked for a step');
        eq(camera.L.hidden, 0);
    end);
    buttons[2] = nil;
    package.loaded['modules.ui.cursor'] = real;
    shown = 0;
    if not ok then error(err, 0); end
end);

test('a left press is held back: a plain click is given to the game after, a drag never reaches it', function ()
    fresh(0, 0.3);
    clicks = {};
    buttons[1] = true;
    eq(mouse(0x201, 500, 500).blocked, true, 'press held back (no target picked on press)');
    eq(camera.pressPending(), true, 'a press held back: the cursor module keeps its own cursor');
    eq(mouse(0x200, 502, 501).blocked, false, 'small move: still a click');
    buttons[1] = nil;
    eq(camera.pressPending(), false, 'let go (its release not here yet): none');
    eq(mouse(0x202, 502, 501).blocked, true, 'release held back too');
    eq(camera.pressPending(), false, 'given to the game: none');
    eq(#clicks, 1, 'then the click is sent');
    eq(clicks[1][1], 500); eq(clicks[1][2], 500);
    eq(mouse(0x201, 500, 500).blocked, false, 'the sent press reaches the game');
    eq(mouse(0x202, 500, 500).blocked, false, 'and its release');
    eq(camera.L.looking, nil);
    buttons[1] = true;
    mouse(0x201, 500, 500);
    eq(mouse(0x200, 520, 500).blocked, true, 'drag');
    eq(camera.L.looking, 'lmb');
    eq(camera.pressPending(), false, 'a look now: none pending');
    buttons[1] = nil;
    eq(mouse(0x202).blocked, true, 'its release stays hidden');
    eq(#clicks, 1, 'no click sent for a drag');
    eq(camera.L.looking, nil);
end);

test('a left click on nobody with XIHQ\'s targeting on: kept from the game (it would open its command menu)', function ()
    fresh(0, 0.3);
    clicks = {};
    local realKeep = camera.keepClick;
    camera.keepClick = function () return true; end
    buttons[1] = true;
    eq(mouse(0x201, 500, 500).blocked, true, 'press held back');
    buttons[1] = nil;
    eq(mouse(0x202, 500, 500).blocked, true, 'release held back');
    eq(#clicks, 0, 'no click for the game');
    camera.keepClick = function () return false; end   -- classic mode, or click targeting off: the game's
    buttons[1] = true; mouse(0x201, 500, 500); buttons[1] = nil; mouse(0x202, 500, 500);
    eq(#clicks, 1, 'given to the game');
    camera.keepClick = realKeep;
    mouse(0x201, 500, 500); mouse(0x202, 500, 500);   -- (the replayed click)
end);

test('a left click over a menu or window is the game\'s straight away', function ()
    fresh(0, 0.3);
    io.WantCaptureMouse = true;
    eq(mouse(0x201, 500, 500).blocked, false);
    eq(mouse(0x202, 500, 500).blocked, false);
    io.WantCaptureMouse = false;
end);

local function leftDrag(px)
    buttons[1] = true;
    mouse(0x201, 500, 500);
    mouse(0x200, 520, 500);
    cursor.x = cursor.x + px;
    camera.update();
end

test('the left button looks around while the character keeps running its way', function ()
    fresh(1, 0.3);
    player.yaw = camera.headingFor(1);                         -- facing away from the camera
    leftDrag(200);
    near((drawn()), 1 - 200 * per, 'the camera turns');
    near(player.yaw, camera.headingFor(1), 'the character does not');
    local k = keys({ 0x11 });                                  -- W held
    eq(k[0x11], 0, 'W kept from the game (it would run where the camera looks)');
    eq(af.running, 1, 'auto-run instead');
    near(af.dx, math.cos(1 + math.pi), 'the way it was going, x');
    near(af.dy, math.sin(1 + math.pi), 'and y');
    keys({ 0x11, 0x20 });                                      -- W and D: forward and right
    near(orbit.angleDiff(math.atan2(af.dy, af.dx), 1 + math.pi - math.pi / 4), 0, 'forward-right');
    keys({});
    eq(af.running, 0, 'keys let go: auto-run stops');
end);

test('letting go of the left button while running eases the camera back behind the character', function ()
    keys({ 0x11 });
    buttons[1] = nil; mouse(0x202);
    local start = math.abs(orbit.angleDiff(drawn(), 1));
    clock = clock + 0.05; camera.update();
    local mid = math.abs(orbit.angleDiff(drawn(), 1));
    eq(mid < start and mid > 0.003, true, 'part of the way back');
    eq(af.running, 1, 'still carried by auto-run meanwhile');
    for _ = 1, 40 do clock = clock + 0.05; camera.update(); end
    near((drawn()), 1, 'behind the character');
    eq(af.running, 0, 'then the keys go back to the game');
    eq(camera.L.free, nil);
end);

test('letting go standing still leaves the camera; moving later brings it back behind', function ()
    fresh(1, 0.3);
    player.yaw = camera.headingFor(1);
    leftDrag(200);
    buttons[1] = nil; mouse(0x202);
    for _ = 1, 10 do clock = clock + 0.05; camera.update(); end
    near((drawn()), 1 - 200 * per, 'stays while standing');
    eq(af.running, 0);
    local k = keys({ 0x11 });                                  -- now W
    eq(k[0x11], 0, 'W carried by auto-run');
    near(af.dx, math.cos(1 + math.pi), 'the way the character faces');
    for _ = 1, 40 do clock = clock + 0.05; camera.update(); keys({ 0x11 }); end
    near((drawn()), 1, 'camera back behind');
    eq(camera.L.free, nil);
    eq(keys({ 0x11 })[0x11], 0x80, 'W is the game\'s again');
end);

test('a right click that never turned the camera is given to onRightClick, where it was pressed', function ()
    local got = {};
    camera.onRightClick = function (x, y) got[#got + 1] = { x, y }; return true; end
    fresh(1, 0.3);
    buttons[2] = true;
    eq(mouse(0x204, 640, 360).blocked, true, 'the press is kept from the game, as for any right drag');
    camera.update();
    buttons[2] = nil;
    eq(mouse(0x205, 641, 361).blocked, true, 'and its release');
    eq(#got, 1, 'a click');
    eq(got[1][1], 640); eq(got[1][2], 360, 'at the client point it was pressed');
    -- a drag turns the camera and is no click
    buttons[2] = true; mouse(0x204, 640, 360);
    cursor.x = cursor.x + 40; camera.update();
    buttons[2] = nil; mouse(0x205);
    eq(#got, 1, 'a drag is no click');
    -- a long press is a look, not a click
    buttons[2] = true; mouse(0x204, 640, 360);
    camera.update(); clock = clock + 0.6; camera.update();
    buttons[2] = nil; mouse(0x205);
    eq(#got, 1, 'a long press is no click');
    -- a hook that fails is only logged
    camera.onRightClick = function () error('boom'); end
    buttons[2] = true; mouse(0x204, 640, 360); camera.update();
    buttons[2] = nil; mouse(0x205);
    camera.onRightClick = function () return false; end
end);

test('the right button during free look steers where the camera looks', function ()
    fresh(1, 0.3);
    leftDrag(100);
    keys({ 0x11 });
    eq(af.running, 1);
    buttons[2] = true;
    eq(mouse(0x204).blocked, true);
    camera.update();
    eq(camera.L.free, nil, 'free look over');
    eq(af.running, 1, 'its auto-run runs on into steering (stopping it played a stand, then a walk)');
    eq(keys({ 0x11 })[0x11], 0, 'W runs with auto-run, as the right button steers');
    eq(af.running, 1);
    near(af.dx, math.cos(camera.O.yaw + math.pi), 'where the camera looks');
    near(player.yaw, camera.headingFor(camera.O.yaw), 'character turned to the camera');
end);

test('with easing off, the camera stays where the left button left it', function ()
    S.ease_back = false;
    fresh(1, 0.3);
    leftDrag(100);
    buttons[1] = nil; mouse(0x202);
    for _ = 1, 10 do clock = clock + 0.05; camera.update(); end
    near((drawn()), 1 - 100 * per, 'stays');
    eq(camera.L.free, nil);
    S.ease_back = true;
end);

test('both buttons run forward', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204);
    buttons[1] = true;
    eq(mouse(0x201).blocked, true, 'left press while turning is ours');
    keys({});
    eq(af.running, 1, 'running (auto-run, where the camera looks)');
    near(af.dx, math.cos(camera.O.yaw + math.pi), 'forward');
    buttons[2] = nil; mouse(0x205);
    eq(camera.L.looking, 'rmb', 'still turning on the left button');
    buttons[1] = nil;
    eq(mouse(0x202).blocked, true, 'its release stays hidden too');
    eq(camera.L.looking, nil);
end);

test('no mouselook over a window', function ()
    fresh(0, 0.3);
    io.WantCaptureMouse = true;
    buttons[2] = true;
    eq(mouse(0x204).blocked, false);
    eq(camera.L.looking, nil);
    io.WantCaptureMouse = false;
end);

test('a button let go out of sight stops turning', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204);
    buttons[2] = nil;
    camera.update();
    eq(camera.L.looking, nil);
    eq(shown, 0);
end);

test('walls: the distance the game pushes the camera in to while drawing is used for the next frames', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    camera.update();
    camera.beginScene(true);
    near(select(3, drawn()), 10, 'drawn from the held distance');
    local _, f = getCam();
    setCam(orbit.position(f, 0, 0.3, 6), f);                   -- the game pushes it out of a wall to 6
    camera.endScene(true);
    near(camera.O.near, 6, 'the pushed-in distance is kept');
    camera.update();
    local _, _, d = drawn();
    eq(d < 6.2, true, 'next frame drawn in front of the wall');
    camera.beginScene(true);
    setCam(orbit.position(f, 0, 0.3, 6), f);                   -- still there: pushed in again
    camera.endScene(true);
    near(camera.O.near, 6, 'held at the wall');
    for _ = 1, 60 do                                           -- nothing changes: held, never probed through it
        clock = clock + 0.05;
        camera.update(); camera.beginScene(true); camera.endScene(true);
    end
    near(camera.O.near, 6, 'still held while the view is the same');
    camera.O.yaw = camera.O.yaw + 0.05;                        -- turned a little
    for _ = 1, 60 do                                           -- the wall is gone: back out, bit by bit
        clock = clock + 0.05;
        camera.update(); camera.beginScene(true); camera.endScene(true);
    end
    eq(camera.O.near, nil, 'back out');
    near(select(3, drawn()), 10, 'at the held distance');
end);

test("walls: held at the head, the game easing it out a little every frame is room: it comes out (Home Point map)", function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    local _, f = getCam();
    camera.update(); camera.beginScene(true);
    setCam(orbit.position(f, 0, 0.3, 0.07), f); camera.endScene(true);   -- drawn into the head
    near(camera.O.near, 0.07, 'held at the head');
    for _ = 1, 240 do                                          -- the view never changes; the game eases it out
        clock = clock + 1 / 60;
        camera.update(); camera.beginScene(true);
        local c = getCam();
        local _, _, d = orbit.angles(c, f);
        setCam(orbit.position(f, 0, 0.3, d + 0.08), f);
        camera.endScene(true);
    end
    eq(camera.O.near == nil or camera.O.near > 3, true, 'out again: ' .. tostring(camera.O.near));
end);

test('walls: the game moving the camera in an event is no wall', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    local gs = require('lib.gamestate');
    local was = gs.event;
    local gx, gy = entity.GetLocalPositionX, entity.GetLocalPositionY;
    entity.GetLocalPositionX = function () return 0; end;
    entity.GetLocalPositionY = function () return 0; end;
    gs.event = function () return true; end
    local _, f = getCam();
    camera.update(); camera.beginScene(true);
    eq(camera.O.active, true, 'XIHQ keeps its camera in the dialogue');
    setCam(orbit.position(f, 0, 0.3, 0.07), f); camera.endScene(true);
    eq(camera.O.active, true, 'still');
    eq(camera.O.near, nil, 'not held there');
    gs.event = was;
    entity.GetLocalPositionX, entity.GetLocalPositionY = gx, gy;
    camera.O.near, camera.O.pullView, camera.O.wallAt = nil, nil, nil;
end);

-- A doorway: the game puts the camera right at the head. It must stay there, not grow back out through
-- the building while the game keeps pulling it in.
test('walls: in a doorway the camera stays at the head the game pulls it to', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    local _, f = getCam();
    for _ = 1, 120 do
        clock = clock + 1 / 60;
        camera.update(); camera.beginScene(true);
        setCam(orbit.position(f, 0, 0.3, 0.07), f);            -- the game: blocked right at the head
        camera.endScene(true);
    end
    camera.update(); camera.beginScene(true);
    eq(select(3, drawn()) < 0.2, true, 'drawn at the head, not through the building');
end);

test('walls: the game nudging the camera up, or the character moving, is not a wall', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    local _, f = getCam();
    for _ = 1, 30 do
        clock = clock + 1 / 60;
        camera.update(); camera.beginScene(true);
        local c = getCam();
        setCam({ x = c.x, y = c.y, z = c.z + 0.6 }, f);           -- up by 0.6, as the game does on a slope
        camera.endScene(true);
    end
    eq(camera.O.near, nil, 'an upward nudge is not a wall');
    for i = 1, 30 do
        clock = clock + 1 / 60;
        camera.update(); camera.beginScene(true);
        local c = getCam();
        setCam(c, { x = f.x + 0.2 * i, y = f.y, z = f.z });      -- the character runs toward the camera
        camera.endScene(true);
    end
    eq(camera.O.near, nil, 'the character moving is not a wall');
end);

test('walls: up close, the game nudging the camera a little in and sideways is not a wall', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    local _, f = getCam();
    camera.update(); camera.beginScene(true);
    setCam(orbit.position(f, 0, 0.3, 0.57), f); camera.endScene(true);   -- pulled in to the head once
    near(camera.O.near, 0.57, 'held there at first');
    for i = 1, 240 do                                          -- then, in the open, only the game's nudge
        clock = clock + 1 / 60;
        camera.update(); camera.beginScene(true);
        local c = getCam();
        local yaw, pitch, d = orbit.angles(c, f);
        local p = orbit.position(f, yaw + 0.058 / math.max(d, 0.05), pitch, d - 0.02);   -- 0.02 in, 0.06 across
        setCam(p, f);
        camera.endScene(true);
        if i == 120 then
            near(camera.O.near, 0.57, 'the nudges never pull it closer (it crept to the head, jittering)');
            camera.O.yaw = camera.O.yaw + 0.05;                -- turned: free to ease back out
        end
    end
    eq(camera.O.near, nil, 'back out to the held distance');
    near(select(3, drawn()), 10, 'at the held distance', 0.3);
end);

-- In game: a lock-on swung the camera 16 yalms in a frame, read as a wall (held in at 8.75, looking steeply down
-- on a hare at the feet); locked on, the game then moved the camera 1.7 yalms every frame.
test("walls: the game's lock camera on lock-on, and moving the camera every frame after, is no wall", function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    camera.update(); camera.beginScene(true); camera.endScene(true);
    af.lockedOn = 1;
    local held;
    for i = 1, 60 do
        clock = clock + 1 / 60;
        camera.update(); camera.beginScene(true);
        local c, f = getCam();
        local yaw, pitch, d = orbit.angles(c, f);
        if i == 1 then
            setCam(orbit.position(f, yaw, pitch + 0.8, d * 0.7), f);   -- the swing: up and in
        else
            setCam(orbit.position(f, yaw, pitch, d - 1.7), f);         -- then 1.7 in, every frame
        end
        camera.endScene(true);
        held = held or (camera.O.near and i);
    end
    eq(held, nil, 'never held in by it');
    camera.update(); camera.beginScene(true);
    local c, f = getCam();
    local yaw, pitch, d = orbit.angles(c, f);
    setCam(orbit.position(f, yaw, pitch, d - 4), f);                  -- a wall, locked on
    camera.endScene(true);
    eq(camera.O.near ~= nil, true, 'a wall locked on is still one');
    af.lockedOn = 0;
    camera.O.near, camera.O.pullView, camera.O.wallAt = nil, nil, nil;
    camera.O.nudge, camera.O.lockWas, camera.O.lockSwing = nil, nil, nil;
end);

-- A camtrace (2026-12-09), the user "out in the open": after a lock-on the game pulled the camera in 0.2 to 0.5
-- yalm every frame wherever it was written (more the farther out), and each frame read as a new wall: the view
-- ratcheted from 5.25 yalms into the head in a second.
test("walls: the game pulling the camera in every frame wherever it is, in the open, is no wall; a real one still is", function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    for _ = 1, 30 do                                                -- the open: the game leaves it alone
        clock = clock + 1 / 80;
        camera.update(); camera.beginScene(true); camera.endScene(true);
    end
    eq(camera.O.near, nil, 'in the open: free');
    camera.O.dist = 5.25;                                           -- as in the trace
    local held = camera.O.dist;
    local least = math.huge;
    for i = 1, 240 do
        clock = clock + 1 / 80;
        camera.update(); camera.beginScene(true);
        local c, f = getCam();
        local yaw, pitch, d = orbit.angles(c, f);
        local pull = (0.13 + 0.09 * d) * (1 + 0.35 * math.sin(i * 1.7));   -- its pull, unsteady
        setCam(orbit.position(f, yaw, pitch, d - pull), f);
        camera.endScene(true);
        least = math.min(least, camera.O.near or held);
    end
    eq(least > held - 1, true, ('never drawn in by it (in to %.2f of %.2f)'):format(least, held));
    camera.update(); camera.beginScene(true);
    local c, f = getCam();
    local yaw, pitch, d = orbit.angles(c, f);
    setCam(orbit.position(f, yaw, pitch, d - 3), f);                -- a wall, straight in
    camera.endScene(true);
    eq(camera.O.near ~= nil and camera.O.near < held - 2, true, 'a wall is still one');
    camera.O.near, camera.O.pullView, camera.O.wallAt, camera.O.wallPull = nil, nil, nil, nil;
    camera.O.nudge = nil;
end);

-- A camtrace (2026-12-09): the pad's stick panning locked on, the game's lock camera 5 yalms to the side of the
-- camera held and a little nearer the head, read as a wall frame after frame: the view pulled in from 6.4 to 3.1.
test("walls: locked on, the game's lock camera off to the side is no wall, however near; straight in still is", function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    camera.update(); camera.beginScene(true); camera.endScene(true);
    af.lockedOn = 1;
    for _ = 1, 40 do                                                -- past the lock-on swing
        clock = clock + 1 / 60;
        camera.update(); camera.beginScene(true); camera.endScene(true);
    end
    local held;
    for i = 1, 60 do
        clock = clock + 1 / 60;
        camera.update(); camera.beginScene(true);
        local c, f = getCam();
        local yaw, pitch, d = orbit.angles(c, f);
        setCam(orbit.position(f, yaw + 0.9, pitch, d - 0.17 - 0.01 * i), f);   -- its own place: aside, nearer
        camera.endScene(true);
        held = held or (camera.O.near and i);
    end
    eq(held, nil, 'never held in by it');
    camera.update(); camera.beginScene(true);
    local c, f = getCam();
    local yaw, pitch, d = orbit.angles(c, f);
    setCam(orbit.position(f, yaw, pitch, d - 4), f);                -- a wall, straight in
    camera.endScene(true);
    eq(camera.O.near ~= nil, true, 'a wall locked on is still one');
    af.lockedOn = 0;
    camera.O.near, camera.O.pullView, camera.O.wallAt = nil, nil, nil;
    camera.O.nudge, camera.O.lockWas, camera.O.lockSwing = nil, nil, nil;
end);

test('walls: zoomed out past a steady game nudge (0.14 in, 0.07 across), the camera comes out', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    local _, f = getCam();
    camera.update(); camera.beginScene(true);
    setCam(orbit.position(f, 0, 0.3, 1.7), f); camera.endScene(true);    -- pulled in by a wall once
    near(camera.O.near, 1.7, 'held there');
    camera.O.dist = 12;                                        -- zoomed out: the wall is gone
    for _ = 1, 120 do
        clock = clock + 1 / 60;
        camera.update(); camera.beginScene(true);
        local c = getCam();
        local yaw, pitch, d = orbit.angles(c, f);
        setCam(orbit.position(f, yaw + 0.074 / math.max(d, 0.05), pitch, d - 0.14), f);
        camera.endScene(true);
    end
    eq(camera.O.near, nil, 'out at the zoom (it crept back in to 1.7)');
end);

test('walls: a wall under a sideways nudge is still a wall, and the camera barely goes past it', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    local _, f = getCam();
    local function game()                                      -- the game: nudges 0.16 across, and holds the camera
        local c = getCam();                                    -- at 2.81 once it is past 3.04 (as in a camtrace)
        local yaw, pitch, d = orbit.angles(c, f);
        if d > 3.04 then d = 2.81; end
        setCam(orbit.position(f, yaw + 0.16 / d, pitch, d), f);
    end
    camera.update(); camera.beginScene(true); game(); camera.endScene(true);
    near(camera.O.near, 2.81, 'held at the wall', 0.02);
    for _ = 1, 30 do clock = clock + 1 / 60; camera.update(); camera.beginScene(true); game(); camera.endScene(true); end
    near(camera.O.near, 2.81, 'held there, the nudge never taken for more', 0.02);
    camera.O.dist = camera.O.dist + 2;                         -- zoomed out: eases out to look
    local farthest = 0;
    for _ = 1, 120 do
        clock = clock + 1 / 60;
        camera.update(); camera.beginScene(true);
        farthest = math.max(farthest, select(3, gameAngles()));
        game(); camera.endScene(true);
    end
    eq(farthest < 3.1, true, ('never drawn more than a hair past where the game pulls it (%.2f)'):format(farthest));
    near(camera.O.near, 2.81, 'back at the wall', 0.05);
end);

test('walls: the camera turned along a wall comes back out where it clears', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    local _, f = getCam();
    camera.update(); camera.beginScene(true);
    setCam(orbit.position(f, 0, 0.3, 4), f); camera.endScene(true);
    for _ = 1, 30 do clock = clock + 1 / 60; camera.update(); camera.beginScene(true); camera.endScene(true); end
    near(camera.O.near, 4, 'held');
    for _ = 1, 3 do camera.O.yaw = camera.O.yaw + 0.05; clock = clock + 1 / 60; camera.update(); end
    for _ = 1, 90 do clock = clock + 1 / 60; camera.update(); camera.beginScene(true); camera.endScene(true); end
    eq(camera.O.near, nil, 'turned clear of it: back out');
end);

test('walls: against a wall the camera holds still, then probes back out only by a hair', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    local _, f = getCam();
    camera.update(); camera.beginScene(true);
    setCam(orbit.position(f, 0, 0.3, 6), f); camera.endScene(true);
    local widest = 0;
    for _ = 1, 180 do                                          -- three seconds against the wall
        clock = clock + 1 / 60;
        camera.update(); camera.beginScene(true);
        widest = math.max(widest, select(3, drawn()) - 6);
        setCam(orbit.position(f, 0, 0.3, 6), f); camera.endScene(true);
    end
    eq(widest < 0.05, true, ('never drawn more than a hair past the wall (%.3f)'):format(widest));
end);

test('walls: the game lagging a quick turn (a yalm sideways a frame) is no wall: never drawn into the character', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    camera.O.dist = 4.77;
    local _, f = getCam();
    for i = 1, 120 do
        clock = clock + 1 / 60;
        camera.O.yaw = camera.O.yaw + 0.07;                    -- turning fast, the mouse in bursts
        camera.update(); camera.beginScene(true);
        local c = getCam();
        local yaw, pitch, d = orbit.angles(c, f);
        local lag = (i % 3 == 0) and 1.6 or 0.4;               -- the game: up to a yalm and a half behind, same distance
        setCam(orbit.position(f, yaw - lag / math.max(d, 0.05), pitch, d), f);
        camera.endScene(true);
    end
    eq(camera.O.near, nil, 'no wall taken');
    near(select(3, drawn()), 4.77, 'drawn at the held distance', 0.3);
end);

test('walls: held in close and the game moving the camera well out: it comes out, standing still', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    camera.O.dist = 4.77;
    local _, f = getCam();
    camera.update(); camera.beginScene(true);
    setCam(orbit.position(f, camera.O.yaw, 0.3, 0.05), f); camera.endScene(true);   -- pulled to the head once
    near(camera.O.near, 0.05, 'held at the head');
    for _ = 1, 120 do                                          -- nothing turns or moves; the game puts it at 2.8
        clock = clock + 1 / 60;
        camera.update(); camera.beginScene(true);
        setCam(orbit.position(f, camera.O.yaw, 0.3, 2.8), f);
        camera.endScene(true);
    end
    eq(select(3, drawn()) > 2.4, true, ('out of the character (%.2f)'):format(select(3, drawn())));
end);

test('the held distance never goes to nothing', function ()
    fresh(0, 0.3);
    buttons[2] = true; mouse(0x204); camera.update();
    buttons[2] = nil; mouse(0x205);
    local good = camera.O.dist;
    camera.O.dist = 0 / 0;
    camera.update();
    near(camera.O.dist, good, 'the last good one');
    near(select(3, drawn()), good, 'drawn there', 0.3);
end);

test('keyboard turning turns the character and the camera together', function ()
    fresh(1, 0.3);
    player.yaw = camera.headingFor(1);
    camera.turnInput = function () return math.pi; end        -- turning right at 180 degrees a second
    camera.update();                                           -- takes the camera
    clock = clock + 0.1; camera.update();
    clock = clock + 0.1; camera.update();
    camera.turnInput = function () return 0; end
    near((drawn()), 1 - 0.2 * math.pi, 'camera turned right by 36 degrees');
    near(orbit.angleDiff(player.yaw, camera.headingFor(1 - 0.2 * math.pi)), 0, 'character with it');
    near(select(2, drawn()), 0.3, 'pitch kept');
end);

test('keyboard turning while looking around with the left button turns only the character', function ()
    fresh(1, 0.3);
    player.yaw = camera.headingFor(1);
    leftDrag(100);
    local camYaw = camera.O.yaw;
    local run = camera.L.free.runYaw;
    camera.turnInput = function () return -math.pi; end       -- turning left
    clock = clock + 0.1; camera.update();
    camera.turnInput = function () return 0; end
    near(camera.O.yaw, camYaw, 'the camera stays where it looks');
    near(orbit.angleDiff(camera.L.free.runYaw, run), 0.1 * math.pi, 'the run direction turned left');
    near(orbit.angleDiff(player.yaw, camera.headingFor(camera.L.free.runYaw)), 0, 'the character faces it');
    buttons[1] = nil; mouse(0x202);
end);

test('let go of a left look while turning: the camera eases back behind the character, turning with it', function ()
    fresh(1, 0.3);
    player.yaw = camera.headingFor(1);
    leftDrag(100);
    camera.turnInput = function () return -math.pi; end       -- A held: turning left
    clock = clock + 0.1; camera.update();
    buttons[1] = nil; mouse(0x202);                            -- let go, still turning
    local off0 = math.abs(orbit.angleDiff(camera.O.yaw, camera.behindCharacter()));
    eq(off0 > 0.3, true, 'the look left the camera off behind');
    for _ = 1, 20 do clock = clock + 0.05; camera.update(); end
    eq(math.abs(orbit.angleDiff(camera.O.yaw, camera.behindCharacter())) < 0.05, true, 'back behind while still turning');
    camera.turnInput = function () return 0; end
    for _ = 1, 10 do clock = clock + 0.05; camera.update(); end
    eq(camera.L.free, nil, "free look over: the keys are the game's again");
    near(camera.O.yaw, camera.behindCharacter(), 'behind the character');
end);

test('let go of a left look standing, then turn: that is moving, and the camera comes back', function ()
    fresh(1, 0.3);
    player.yaw = camera.headingFor(1);
    leftDrag(100);
    buttons[1] = nil; mouse(0x202);
    for _ = 1, 5 do clock = clock + 0.05; camera.update(); end
    eq(camera.L.free and camera.L.free.waiting, true, 'standing: the camera stays where it was left');
    camera.turnInput = function () return math.pi; end
    for _ = 1, 20 do clock = clock + 0.05; camera.update(); end
    camera.turnInput = function () return 0; end
    for _ = 1, 10 do clock = clock + 0.05; camera.update(); end
    near(camera.O.yaw, camera.behindCharacter(), 'behind the character');
end);

test('locked on a far target: the camera comes round behind the character, keeps it in view, and follows a new target', function ()
    local gx, gy = entity.GetLocalPositionX, entity.GetLocalPositionY;
    entity.GetLocalPositionX = function () return 0.6; end;
    entity.GetLocalPositionY = function () return 0.2; end;
    for _, pivot in ipairs({ 'game', 'char' }) do
        S.pivot = pivot;
        fresh(1.5, 0.3);
        buttons[2] = true; mouse(0x204); clock = clock + 0.5;
        cursor.x = cursor.x + 30; camera.update();
        buttons[2] = nil; mouse(0x205);
        local tx, ty = 20.6, 0.2;                                  -- 20 yalms east
        camera.lockTarget = function () return tx, ty; end
        af.lockedOn = 1;
        local c0, f0 = getCam();
        setCam(c0, { x = tx, y = ty, z = f0.z });                  -- the game looks at the target
        for _ = 1, 40 do clock = clock + 0.05; camera.update(); camera.beginScene(true); end
        local c, f = getCam();
        near(camera.O.yaw, math.pi, pivot .. ': behind the character, looking toward the target', 0.02);
        eq(c.x < 0.6 and 0.6 < f.x and f.x < tx, true, pivot .. ': the character between the camera and the point it looks at');
        near(f.x - 0.6, math.min(20 * camera.LOCK_LEAN, camera.LOCK_LEAN_MAX, camera.O.dist * 0.5), pivot .. ': leaned toward the target', 0.05);
        local _, _, d = orbit.angles(c, f);
        near(d, camera.O.dist + (20 - camera.LOCK_FAR) * camera.LOCK_BACK, pivot .. ': drawn back for the far target', 0.05);
        tx, ty = 0.6, 20.2;                                        -- a new target, north
        clock = clock + 0.05; camera.update();
        eq(math.abs(orbit.angleDiff(camera.O.yaw, math.pi)) < 0.5, true, pivot .. ': no snap to it');
        for _ = 1, 40 do clock = clock + 0.05; camera.update(); camera.beginScene(true); end
        near(camera.O.yaw, -math.pi / 2, pivot .. ': round to the new one', 0.02);
        buttons[2] = true; mouse(0x204); clock = clock + 0.5;      -- the mouse still turns it
        cursor.x = cursor.x + 100; camera.update();
        eq(math.abs(orbit.angleDiff(camera.O.yaw, -math.pi / 2)) > 0.2, true, pivot .. ': turned by the mouse');
        buttons[2] = nil; mouse(0x205);
        for _ = 1, 40 do clock = clock + 0.05; camera.update(); end
        near(camera.O.yaw, -math.pi / 2, pivot .. ': let go, the lock brings it back', 0.02);
        af.lockedOn = 0;                                           -- unlocked: the lean eases out
        for _ = 1, 40 do clock = clock + 0.05; camera.update(); camera.beginScene(true); end
        near(camera.lockView.bx, 0, pivot .. ': lean gone'); near(camera.lockView.by, 0);
        eq(camera.lockView.on, false);
    end
    camera.lockTarget = function () return nil; end
    S.pivot = nil;
    entity.GetLocalPositionX, entity.GetLocalPositionY = gx, gy;
end);

test('a strafe during a left look stays a strafe (it ran forward), locked on or not; the left button alone never moves', function ()
    local LSHIFT, A, W = 0x2A, 0x1E, 0x11;
    for _, locked in ipairs({ 0, 1 }) do
        fresh(1, 0.3);
        af.running, af.lockedOn = 0, locked;
        player.yaw = camera.headingFor(1);
        leftDrag(100);
        eq(camera.L.looking, 'lmb', 'looking');
        local k = keys({});
        eq(af.running, 0, 'the left button alone: no move');
        k = keys({ A, LSHIFT });                                   -- Q (or A locked on): A with the game's strafe
        eq(k[A], 0x80, 'locked ' .. locked .. ': A reaches the game');
        eq(k[LSHIFT], 0x80, 'with its Shift');
        eq(af.running, 0, 'no auto-run turning the character to run that way');
        if locked == 1 then
            k = keys({ W });
            eq(k[W], 0x80, "locked on: W too is the game's, round the target");
            eq(af.running, 0);
        else
            k = keys({ W });
            eq(k[W], 0, 'not locked, no strafe: free look runs it the way it was going');
            eq(af.running, 1, 'with auto-run');
            k = keys({ W, LSHIFT });
            eq(k[W], 0x80, 'Shift held: the game moves it, keeping its facing');
            eq(af.running, 0, 'auto-run let go');
        end
        keys({});
        buttons[1] = nil; mouse(0x202);
        af.lockedOn = 0;
    end
end);

test('locked on, a left look let go stays where it was left until the character moves; the lock stays on', function ()
    local gx, gy = entity.GetLocalPositionX, entity.GetLocalPositionY;
    local px = 0.6;
    entity.GetLocalPositionX = function () return px; end;
    entity.GetLocalPositionY = function () return 0.2; end;
    fresh(1.5, 0.3);
    camera.lockTarget = function () return 20.6, 0.2; end
    buttons[2] = true; mouse(0x204); clock = clock + 0.5;
    cursor.x = cursor.x + 30; camera.update();
    buttons[2] = nil; mouse(0x205);
    af.lockedOn = 1;
    for _ = 1, 40 do clock = clock + 0.05; camera.update(); end
    near(camera.O.yaw, math.pi, 'framed by the lock', 0.02);
    leftDrag(200);
    buttons[1] = nil; mouse(0x202);
    local left = camera.O.yaw;
    eq(math.abs(orbit.angleDiff(left, math.pi)) > 0.3, true, 'turned away by the look');
    for _ = 1, 40 do clock = clock + 0.05; camera.update(); end
    near(camera.O.yaw, left, 'standing: stays where it was left');
    eq(camera.lockView.on, true, 'still locked on');
    keys({ 0x11 });                                            -- moving
    for _ = 1, 40 do clock = clock + 0.05; keys({ 0x11 }); camera.update(); end
    keys({});
    near(camera.O.yaw, math.pi, 'moving: the lock frames it again', 0.02);
    -- the same with the character moved some other way (pushed, the game's auto-run)
    leftDrag(200);
    buttons[1] = nil; mouse(0x202);
    left = camera.O.yaw;
    for _ = 1, 10 do clock = clock + 0.05; camera.update(); end
    near(camera.O.yaw, left, 'stays');
    px = 1.6;
    for _ = 1, 40 do clock = clock + 0.05; camera.update(); end
    near(camera.O.yaw, math.pi, 'moved: framed again', 0.02);
    af.lockedOn = 0;
    camera.lockTarget = function () return nil; end
    entity.GetLocalPositionX, entity.GetLocalPositionY = gx, gy;
end);

-- camtrace logs the game's camera object once a second, and where it put the camera against where XIHQ wrote it.
test('camtrace: the game camera object and where the game put the camera, from the character, once a second', function ()
    local dbg = require('lib.debug');
    local was, log, tgt = dbg.on, dbg.log, AshitaCore.GetMemoryManager;
    local lines = {};
    dbg.on = true;
    dbg.log = function (fmt, ...) lines[#lines + 1] = fmt:format(...); end
    AshitaCore.GetMemoryManager = function ()
        local m = tgt();
        m.GetTarget = function () return { GetLockedOnFlags = function () return 0; end,
            GetTargetIndex = function () return 92; end }; end
        return m;
    end
    local ok, err = pcall(function ()
        fresh(0, 0.3);
        buttons[2] = true; mouse(0x204); camera.update();
        buttons[2] = nil; mouse(0x205);
        camera.startTrace(5);
        camera.O.dumpAt = nil;
        for _ = 1, 3 do
            clock = clock + 0.1;
            camera.update(); camera.beginScene(true);
            local c, f = getCam();
            local yaw, pitch, d = orbit.angles(c, f);
            setCam(orbit.position(f, yaw, pitch, d - 0.3), f);
            camera.endScene(true);
        end
    end);
    dbg.on, dbg.log, AshitaCore.GetMemoryManager = was, log, tgt;
    camera.trace = nil;
    camera.O.near, camera.O.pullView, camera.O.wallAt, camera.O.wallPull, camera.O.nudge = nil, nil, nil, nil, nil;
    if not ok then error(err, 0); end
    local said, dump, bad = 0, 0, nil;
    for _, l in ipairs(lines) do
        if l:find('^camtrace camera: wrote ahead') then said = said + 1; end
        if l:find('^camtrace camera object 1: ') then dump = dump + 1; end
        if l:find('^camtrace camera: [^w]') then bad = l; end
    end
    eq(bad, nil, 'no error');
    eq(said, 1, 'once in the second');
    eq(dump, 1, 'the object with it');
    local l;
    for _, x in ipairs(lines) do if x:find('^camtrace camera: wrote') then l = x; end end
    eq(l:find('target 92, lock camera 0 target 0', 1, true) ~= nil, true, l);
end);

-- Every debug line runs (a bad format string there unloads the add-on in game).
test('with /xihq debug on, a whole session of looking, free look, zoom and drift logs without error', function ()
    local dbg = require('lib.debug');
    local install = AshitaCore.GetInstallPath;
    local dir = (os.getenv('TEMP') or '.') .. '\\xihq-test-';
    AshitaCore.GetInstallPath = function () return dir; end
    os.execute('mkdir "' .. dir .. 'logs" >nul 2>nul');
    dbg.on = true;
    local ok, err = pcall(function ()
        camera.debugStarted(); camera.startTrace(5);
        fresh(0, 0.3);
        buttons[2] = true; mouse(0x204);
        for _ = 1, 5 do cursor.x = cursor.x + 30; cursor.y = cursor.y - 10; camera.update(); end
        local _, f = getCam();
        setCam(orbit.position(f, 0.2, 0.5, 7), f);             -- the game moves it: logged at each phase
        camera.beginScene(true); setCam(orbit.position(f, 0.2, 0.5, 7), f);
        camera.endScene(true); setCam(orbit.position(f, 0.2, 0.5, 7), f);
        clock = clock + 1; camera.update();
        buttons[2] = nil; mouse(0x205);
        leftDrag(100); keys({ 0x11 }); buttons[1] = nil; mouse(0x202);
        for _ = 1, 5 do clock = clock + 0.05; camera.update(); end
        mouse(0x20A, nil, nil, 120); camera.update();
        camera.faceTest(); camera.faceTest();
        -- backing up: the probe logs its frames, reading only
        S.steer = 'autorun';
        camera.backMode = 'autorun';
        local log, lines = dbg.log, {};
        dbg.log = function (fmt, ...) lines[#lines + 1] = fmt:format(...); end
        fresh(2, 0.4);
        buttons[2] = true; mouse(0x204); cursor.x = cursor.x + 30; camera.update();
        keys({ 0x11 });
        for _ = 1, 35 do keys({ 0x1F }); camera.update(); camera.beginScene(true); camera.endScene(true); end
        keys({});
        buttons[2] = nil; mouse(0x205);
        dbg.log = log;
        S.steer = nil;
        local frames, dumps = 0, 0;
        for _, l in ipairs(lines) do
            if l:find('^backprobe f%d+ rmb: ours') then frames = frames + 1; end
            if l:find('^backprobe f%d+ entity') or l:find('^backprobe f%d+ actor') then dumps = dumps + 1; end
        end
        eq(frames, 35, 'a probe line each frame backing up');
        local way = 0;
        for _, l in ipairs(lines) do if l:find('way %-?%d') then way = way + 1; end end
        eq(way > 0, true, 'with the auto-run way');
        camera.backMode = 'hook';
        -- the game's own back-step, locked on: probed too
        lines = {};
        dbg.log = function (fmt, ...) lines[#lines + 1] = fmt:format(...); end
        af.lockedOn = 1;
        for _ = 1, 4 do keys({ 0x1F }); end
        keys({});
        af.lockedOn = 0;
        dbg.log = log;
        local locks = 0;
        for _, l in ipairs(lines) do if l:find('^backprobe f%d+ lock:') then locks = locks + 1; end end
        eq(locks, 4, 'a probe line each frame of the lock-on back-step');
        eq(lines[#lines - 1] ~= nil, true);
    end);
    dbg.on = false;
    AshitaCore.GetInstallPath = install;
    if not ok then error(err, 0); end
end);

-- The user: running up and down stairs on the right button felt slower. The debug log had no positions to tell.
test('/xihq debug: the speed the character really moves, every half second while it moves, and who runs it', function ()
    local dbg = require('lib.debug');
    local was = { on = dbg.on, log = dbg.log, gx = entity.GetLocalPositionX, gy = entity.GetLocalPositionY,
        ms = entity.GetMovementSpeed, z = player.z };
    local lines, px, py = {}, 10, 20;
    dbg.on = false; camera.traceSpeed();                     -- (no sample left from before)
    dbg.on = true;
    dbg.log = function (fmt, ...) lines[#lines + 1] = fmt:format(...); end
    entity.GetLocalPositionX = function () return px; end
    entity.GetLocalPositionY = function () return py; end
    entity.GetMovementSpeed = function () return 5; end
    local ok, err = pcall(function ()
        camera.traceSpeed();                                   -- the first sample
        for _ = 1, 6 do clock = clock + 0.1; px = px + 0.3; py = py + 0.4; player.z = player.z - 0.1; camera.traceSpeed(); end
        eq(#lines, 1, "one line in about half a second");
        eq(lines[1]:find('^speed: 5%.00 a second level, %+1%.00 up %(the game %(keys, pad%)%); the game: speed 5%.00') ~= nil,
            true, lines[1]);
        lines = {};
        for _ = 1, 5 do clock = clock + 0.1; camera.traceSpeed(); end
        eq(#lines, 0, 'standing: nothing');
        dbg.on = false; camera.traceSpeed(); dbg.on = true;
        clock = clock + 0.5; px = px + 3; camera.traceSpeed();
        eq(#lines, 0, 'debug turned off and on: a first sample again');
    end);
    dbg.on, dbg.log = was.on, was.log;
    entity.GetLocalPositionX, entity.GetLocalPositionY, entity.GetMovementSpeed, player.z = was.gx, was.gy, was.ms, was.z;
    if not ok then error(err, 0); end
end);

return results;
