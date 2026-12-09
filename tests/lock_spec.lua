-- Tests for XIHQ's lock-on (modules/camera/lock): on, it stays on through a change of target (Tab, a left click on
-- someone new), pressing the game's own lock key for the new one; off with its key, a cleared target or one gone.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['lib.debug'] = { on = false, log = function () end };
package.loaded['imgui'] = setmetatable({}, { __index = function () return function () end; end });

-- The game: a target, its lock (dropped when the target changes, as the game does), entities alive or dead.
-- camOnly: the camera's lock flag without the target's (a half lock); halfNext: the next press gives one.
local game = { target = 0, locked = false, presses = 0, dead = {}, gone = {}, lockOnPress = true, camOnly = false, halfNext = false };
local entity = {
    GetRenderFlags0 = function (_, i) return game.gone[i] and 0 or 0x200; end,
    GetSpawnFlags = function () return 0x10; end,
    GetStatus = function (_, i) return game.dead[i] and 2 or 1; end,
    GetHPPercent = function (_, i) return game.dead[i] and 0 or 100; end,
};
_G.AshitaCore = {
    GetMemoryManager = function ()
        return {
            GetTarget = function ()
                return {
                    GetTargetIndex = function (_, sub) return sub == 0 and game.target or 0; end,
                    GetIsSubTargetActive = function () return 0; end,
                    GetLockedOnFlags = function () return (game.locked and not game.camOnly) and 1 or 0; end,
                    SetTarget = function (_, idx) if idx ~= game.target then game.locked = false; end game.target = idx; end,
                };
            end,
            -- the game's lock index: the target locked, unless stuck on an old one (staleNext: the next lock-on press
            -- leaves it on the one before, as seen in game after a click on someone new; off and on clears it)
            GetAutoFollow = function ()
                return {
                    GetIsCameraLockedOn = function () return game.locked and 1 or 0; end,
                    GetTargetIndex = function () if game.stuck then return game.stuck; end return game.locked and game.target or 0; end,
                };
            end,
            GetEntity = function () return entity; end,
            GetParty = function () return { GetMemberTargetIndex = function () return 1; end }; end,
        };
    end,
};

local lock = require('modules.camera.lock');
local targeting = require('modules.targeting.init');
local clock, said = 0, {};
lock.sys.now = function () return clock; end
lock.sys.say = function (m) said[#said + 1] = m; end
-- the game's lock key: toggles the lock on the target (a frame later, as a key read next poll)
local pending = false;
lock.sys.press = function () game.presses = game.presses + 1; pending = true; end
local function frames(n, seconds)
    for _ = 1, n do
        clock = clock + (seconds or 0.05);
        if pending then
            pending = false;
            if game.locked then
                game.locked, game.camOnly = false, false;
            elseif game.lockOnPress and game.target ~= 0 then
                game.locked, game.camOnly, game.halfNext = true, game.halfNext, false;
                if game.staleNext then game.stuck, game.staleNext = game.lastLocked, false; else game.stuck = nil; end
            end
        end
        if game.locked then game.lastLocked = game.target; end
        lock.frame();
    end
end
local function fresh()
    lock.reset();
    game.target, game.locked, game.presses, game.dead, game.gone, game.lockOnPress = 0, false, 0, {}, {}, true;
    game.camOnly, game.halfNext, game.staleNext, game.stuck, game.lastLocked = false, false, false, nil, nil;
    lock.tracks = nil;
    pending, said = false, {};
    frames(1);
end

test('engaging (the game locks on by itself) turns the lock on', function ()
    fresh();
    game.target, game.locked = 7, true;
    frames(10);
    eq(lock.on, true, 'on with the game');
    eq(game.presses, 0, 'nothing pressed');
end);

test('Tab while locked: the lock moves to the new target and stays on', function ()
    fresh();
    game.target, game.locked = 7, true;
    frames(10);
    targeting.people = function ()
        return { { index = 7, dist = 3, x = 0, y = 0, z = 0, h = 1, spawn = 0x10 },
            { index = 9, dist = 6, x = 0, y = 0, z = 0, h = 1, spawn = 0x10 } };
    end
    eq(targeting.cycle(1), 9, 'Tab picks the next enemy');
    eq(game.target, 9); eq(game.locked, false, 'the game dropped its lock');
    frames(1);
    eq(game.presses, 0, 'not at once: the game may lock by itself');
    frames(10);
    eq(game.presses, 1, "the game's lock key pressed once");
    eq(game.locked, true, 'locked on the new target');
    eq(lock.on, true); eq(lock.target, 9);
    frames(30);
    eq(game.presses, 1, 'and only once');
end);

test('Tab while locked, the game dropping its lock frames before the new target shows (as in game): the lock moves', function ()
    fresh();
    game.target, game.locked = 8, true;
    frames(10);
    game.locked = false;                             -- the lock goes first...
    frames(3);
    eq(lock.on, true, 'not taken for the lock let go');
    game.target = 9;                                 -- ...the new target shows a few frames later
    frames(10);
    eq(game.presses, 1, "the game's lock key pressed for it");
    eq(game.locked, true, 'locked on the new target');
    eq(lock.on, true); eq(lock.target, 9);
end);

test('the game letting go of the same target for good (no new one): off, after a moment', function ()
    fresh();
    game.target, game.locked = 8, true;
    frames(10);
    game.locked = false;
    frames(20);
    eq(lock.on, false, 'off');
    eq(game.presses, 0, 'nothing pressed');
end);

test('a left click on someone new while locked: the lock moves to them', function ()
    fresh();
    game.target, game.locked = 7, true;
    frames(10);
    targeting.enabled = true;
    targeting.at = function () return 12; end
    eq(targeting.onClick(400, 300), true, 'the click targets');
    eq(game.target, 12);
    frames(10);
    eq(game.locked, true, 'locked on the one clicked');
    eq(lock.on, true); eq(lock.target, 12);
end);

test('a menu or an event has the keys: the lock key waits for it', function ()
    fresh();
    game.target, game.locked = 7, true;
    frames(10);
    local busy = true;
    lock.sys.busy = function () return busy; end
    targeting.set(8);
    frames(20);
    eq(game.presses, 0, 'not pressed into the menu');
    busy = false;
    frames(10);
    eq(game.locked, true, 'locked once it closed');
    lock.sys.busy = function () return false; end
end);

test('a new target the game locks by itself: no press (it would toggle the lock off)', function ()
    fresh();
    game.target, game.locked = 7, true;
    frames(10);
    targeting.set(8);
    game.locked = true;   -- the game moved its lock itself
    frames(20);
    eq(game.presses, 0, 'nothing pressed');
    eq(lock.target, 8);
end);

test('off: the key (and /xihq camfeel lock off), the target cleared, or the target dead or gone', function ()
    fresh();
    game.target, game.locked = 7, true;
    frames(10);
    lock.set();                                      -- the key
    eq(lock.on, false, 'off');
    frames(5);
    eq(game.locked, false, "the game's lock let go (its key pressed)");
    frames(20);
    eq(lock.on, false, 'stays off');
    eq(said[#said], 'Lock off.');

    lock.set(true);                                  -- on again, on the target
    frames(10);
    eq(game.locked, true, 'locked on'); eq(lock.on, true);
    game.target, game.locked = 0, false;             -- Esc: no target
    frames(10);
    eq(lock.on, false, 'target cleared: off');
    eq(game.presses, 2, 'nothing pressed for it');

    game.target, game.locked = 7, true; frames(1);
    game.dead[7], game.locked = true, false;         -- the target dies
    frames(10);
    eq(lock.on, false, 'target dead: off');

    game.target, game.locked, game.dead = 5, true, {}; frames(1);
    game.gone[5], game.locked = true, false;         -- out of the world
    frames(10);
    eq(lock.on, false, 'target gone: off');
end);

test('a change of target leaving half a lock (the camera locked, not the target): pressed off and on, as the player would', function ()
    fresh();
    game.target, game.locked = 7, true;
    frames(10);
    game.halfNext = true;
    targeting.set(9);
    frames(10);
    eq(game.presses, 1, 'the first press');
    eq(game.locked and game.camOnly, true, 'half a lock');
    eq(select(1, lock.locked()), false, 'not taken for a lock');
    frames(40);
    eq(game.presses, 3, 'off, then on again');
    eq(game.locked and not game.camOnly, true, 'locked on, both flags');
    eq(lock.on, true); eq(lock.target, 9);
    frames(30);
    eq(game.presses, 3, 'and left there');
end);

test('off with only half a lock up: the key still lets it go', function ()
    fresh();
    game.target, game.locked = 7, true;
    frames(10);
    game.camOnly = true;
    lock.set(false);
    frames(2);
    eq(game.locked, false, 'let go');
end);

test("a change of target whose lock keeps the game's lock index on the old one: off and on again, then right", function ()
    fresh();
    game.target, game.locked = 7, true;
    frames(10);
    eq(lock.tracks, true, "the game's lock index learned to follow the lock");
    game.staleNext = true;
    targeting.set(9);
    frames(10);
    eq(game.presses, 1, 'locked on 9');
    eq(game.stuck, 7, 'but the lock index still on 7');
    frames(40);
    eq(game.presses, 3, 'off, then on again');
    eq(game.locked, true); eq(game.stuck, nil, 'the lock index on 9 now');
    eq(lock.on, true); eq(lock.target, 9);
    frames(30);
    eq(game.presses, 3, 'and left there');
end);

test("the game's lock index not known to follow the lock: a change of target is pressed off and on once anyway", function ()
    fresh();
    game.target, game.locked = 7, true;
    frames(1);                                       -- (too short a lock to learn from)
    targeting.set(9);
    frames(60);
    eq(game.presses, 3, 'on, off, on');
    eq(game.locked, true); eq(lock.on, true); eq(lock.target, 9);
    frames(30);
    eq(game.presses, 3, 'once');
end);

test('on with nothing targeted says so; a target the game will not lock gives up', function ()
    fresh();
    lock.set(true);
    eq(lock.on, false); eq(said[#said], 'Nothing targeted to lock on.');
    game.target, game.lockOnPress = 4, false;
    lock.set(true);
    frames(60);
    eq(lock.on, false, 'given up');
    eq(game.presses, 3, 'three tries');
    eq(said[#said], "Couldn't lock on.");
end);

test("camera mode off: the lock is the game's own (no presses on Tab, none from the lock key)", function ()
    fresh();
    game.target, game.locked = 7, true;
    frames(10);
    eq(lock.on, true, 'on to begin with');
    lock.allowed = function () return false; end
    frames(1);
    eq(lock.on, false, 'let go of');
    game.target, game.locked = 9, false;                  -- a new target: the game dropped its lock
    frames(30);
    eq(game.presses, 0, 'nothing pressed');
    lock.set(true);
    eq(game.presses, 0, 'the lock key presses nothing of ours'); eq(lock.on, false);
    lock.allowed = function () return true; end
end);

-- Esc: the game doesn't untarget a locked target (in game: Esc after Esc did nothing while locked on).
local function gameEsc() if not game.locked then game.target = 0; end end
test('Esc while locked on: the lock goes, then the target', function ()
    fresh();
    local escs = 0;
    lock.sys.untarget = function () escs = escs + 1; gameEsc(); end
    game.target, game.locked = 7, true;
    frames(10);
    eq(lock.on, true, 'locked on');
    eq(lock.escape(), true, 'Esc taken');
    eq(lock.on, false, 'the lock off at once');
    eq(game.presses, 1, "the game's lock key pressed (off)");
    frames(5);
    eq(game.locked, false, 'the game let go');
    eq(escs, 1, 'then one Esc for the game');
    eq(game.target, 0, 'untargeted');
    frames(20);
    eq(game.presses, 1, 'the lock not put back');
    eq(#said, 0, 'nothing said');
    lock.sys.untarget = function () end
end);

test('Esc with the game locked on by itself (XIHQ lock off) also drops it and the target', function ()
    fresh();
    local escs = 0;
    lock.sys.untarget = function () escs = escs + 1; gameEsc(); end
    game.target, game.locked = 7, true;
    frames(1);
    lock.on = false;
    eq(lock.escape(), true, 'Esc taken');
    frames(5);
    eq(escs, 1); eq(game.target, 0, 'untargeted');
    lock.sys.untarget = function () end
end);

test('Esc not locked on, or nothing targeted, or camera mode off: the game has it', function ()
    fresh();
    game.target = 7;
    eq(lock.escape(), false, 'a target but no lock');
    game.target, game.locked = 0, true;
    eq(lock.escape(), false, 'nothing targeted');
    game.target = 7;
    lock.allowed = function () return false; end
    eq(lock.escape(), false, "camera mode off: the lock is the game's");
    lock.allowed = function () return true; end
    eq(game.presses, 0, 'nothing pressed');
end);

test('Esc while locked, the game keeping its lock: no Esc sent, given up quietly', function ()
    fresh();
    local escs = 0;
    lock.sys.untarget = function () escs = escs + 1; end
    game.target, game.locked = 7, true;
    frames(10);
    lock.sys.press = function () game.presses = game.presses + 1; end   -- the key does nothing
    lock.escape();
    frames(30);
    eq(escs, 0, 'no Esc while it holds');
    eq(lock.on, false, 'the lock off all the same');
    lock.sys.press = function () game.presses = game.presses + 1; pending = true; end
    lock.sys.untarget = function () end
end);

-- Fighting (or an attack asked for and hanging): Esc disengages first (/attackoff), then the lock, then the target.
-- In game /attackoff also dropped the lock.
local function fightSetup(dropsLock)
    local f = { fighting = true, disengages = 0, escs = 0 };
    lock.sys.fighting = function () return f.fighting; end
    lock.sys.disengage = function ()
        f.disengages = f.disengages + 1;
        f.pendingOff = true;
    end
    lock.sys.untarget = function () f.escs = f.escs + 1; gameEsc(); end
    f.step = function (n)
        for _ = 1, n do
            if f.pendingOff and not f.stuck then
                f.pendingOff, f.fighting = false, false;
                if dropsLock then game.locked = false; end
            end
            frames(1);
        end
    end
    return f;
end
local function fightDone()
    lock.sys.fighting = function () return false; end
    lock.sys.disengage = function () end
    lock.sys.untarget = function () end
end

test('Esc fighting, locked on: one Esc disengages, then the lock and the target go', function ()
    fresh();
    game.target, game.locked = 7, true;
    local f = fightSetup(false);
    frames(10);
    eq(lock.escape(), true, 'Esc taken');
    eq(f.disengages, 1, '/attackoff');
    eq(game.presses, 0, 'the lock not yet');
    f.step(30);
    eq(game.presses, 1, 'disengaged, the game still locked: the lock key (off)');
    eq(game.locked, false, 'lock off');
    eq(f.escs, 1, 'then an Esc for the target');
    eq(game.target, 0, 'untargeted');
    eq(lock.on, false);
    fightDone();
end);

test('Esc fighting, the lock dropped with the fight (as in game): disengage, then the target', function ()
    fresh();
    game.target, game.locked = 7, true;
    local f = fightSetup(true);
    frames(10);
    eq(lock.escape(), true);
    f.step(10);
    eq(game.presses, 0, 'no lock key: the game dropped it');
    eq(f.escs, 1); eq(game.target, 0, 'untargeted');
    fightDone();
end);

test('Esc fighting with no lock (or an attack that hangs: the command menu stuck): disengage, then the target', function ()
    fresh();
    game.target = 7;
    local f = fightSetup(false);
    eq(lock.escape(), true, 'taken even without a lock');
    eq(f.disengages, 1);
    f.step(5);
    eq(game.presses, 0); eq(f.escs, 1); eq(game.target, 0, 'untargeted');
    fightDone();
end);

-- In game (5376.98): the game's own lock from engaging went half off the frame it disengaged; the lock key pressed
-- then put it back on ("the game kept its lock", then "on with the game") and the target stayed.
test("Esc fighting with the game's own lock: it lets go over a few frames, and its key is never pressed into that", function ()
    fresh();
    game.target, game.locked = 7, true;
    local f = fightSetup(false);
    frames(10);
    eq(lock.on, true, 'on with the game');
    local release, relocked = nil, false;
    local pressWas = lock.sys.press;
    lock.sys.press = function () game.presses = game.presses + 1; if release then relocked = true; end end
    lock.escape();
    for _ = 1, 40 do
        if f.pendingOff then
            f.pendingOff, f.fighting = false, false;
            game.camOnly, release = true, 4;                  -- half a lock, for a few frames
        elseif release then
            release = release - 1;
            if release == 0 then release = nil; game.locked, game.camOnly = relocked, false; end
        end
        frames(1);
    end
    eq(relocked, false, 'no lock key while the game let go');
    eq(game.presses, 0, 'no lock key at all');
    eq(game.locked, false, 'the lock off');
    eq(game.target, 0, 'untargeted');
    eq(lock.on, false, 'the lock not back on');
    lock.sys.press = pressWas;
    fightDone();
end);

test('Esc fighting, the game keeping its lock after the fight: the lock key once it settled, then the target', function ()
    fresh();
    game.target, game.locked = 7, true;
    local f = fightSetup(false);
    frames(10);
    lock.escape();
    f.step(5);
    eq(game.presses, 0, 'not at once: the game may let go by itself');
    f.step(20);
    eq(game.presses, 1, 'then pressed');
    eq(game.locked, false); eq(game.target, 0, 'untargeted');
    fightDone();
end);

test('Esc fighting, the game never disengaging: given up after a while, nothing else sent', function ()
    fresh();
    game.target, game.locked = 7, true;
    local f = fightSetup(false);
    f.stuck = true;
    frames(10);
    lock.escape();
    f.step(100);   -- 5 s
    eq(f.disengages, 1, 'one /attackoff');
    eq(game.presses, 0); eq(f.escs, 0, 'no Esc');
    eq(game.target, 7);
    fightDone();
end);

test('Esc fighting, classic mode (XIHQ off): the game has it', function ()
    fresh();
    game.target = 7;
    local f = fightSetup(false);
    lock.sys.on = function () return false; end
    eq(lock.escape(), false);
    eq(f.disengages, 0);
    lock.sys.on = function () return true; end
    fightDone();
end);

return results;
