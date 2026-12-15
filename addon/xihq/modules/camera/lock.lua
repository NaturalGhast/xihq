--[[
* XIHQ - the lock-on, kept on through a change of target.
*
* The game's lock-on drops whenever the target changes (Tab, a click on someone, <stnpc>, an assist). XIHQ's lock
* is a mode: on, the game's lock is put back on each new target by pressing the game's own lock key for it (H,
* the game's Lock on). It goes on with the game's lock (engaging locks on) or with XIHQ's Lock on / off key or
* /xihq camfeel lock on, and off with that key, /xihq camfeel lock off, the target cleared, or the target gone
* (dead or out of the world: the lock ends with it, rather than jumping to another enemy unasked).
*
* Esc (XIHQ's windows closed first, as ever), one press, each step once the game has taken the one before:
*   - fighting, or an attack asked for and not taken up (the command menu stuck: modules/ui/cmdmenu): disengage
*     (/attackoff; in game the stuck menu kept every Esc), then as below;
*   - locked on: the lock off (its key: the game doesn't untarget a locked target), then the target (an Esc
*     passed on to the game once it let go);
*   - only a target, or nothing: the game's Esc (it untargets; nothing targeted, XIHQ's System menu).
*
* The game keeps two lock flags: the camera's (AutoFollow) and the target's (Target LockedOnFlags bit 0, the
* one its strafe and facing go by). A lock counts only with both: after a change of target the game was seen
* with the camera's alone (in game: no strafe round the new target until H was pressed off and on again). Such
* a half lock is pressed again, as the player would: off, then on (TRIES).
*
* Both flags weren't enough either: locked on again after a click on someone new, the game's lock camera and
* strafe kept going by the old target (in game: the camera pulled 3.6 yalms off each frame) until H went off and
* on. The game's own lock index (AutoFollow's TargetIndex) is read for it: a lock XIHQ put on a new target is
* checked once settled (CHECK), and pressed off and on again unless that index is the target, and is known to
* follow the lock (seen so on a lock taken from nothing: M.tracks).
*
* sys: the game, as seams (tests replace them).
--]]

local debug = require('lib.debug');

local M = { on = false, target = 0 };

local SETTLE  = 0.15;  -- seconds the game must show no lock on a new target before the key is pressed (it may lock by itself)
local WAIT    = 0.6;   -- seconds to wait for the game to lock after a press
local TRIES   = 3;     -- presses before giving up on a target (a half lock takes two more: off, then on)
local CHECK   = 0.3;   -- seconds a lock must hold before its lock index is read
-- seconds the game's lock may be off on the same target before that is the lock let go: on Tab the game drops its
-- lock a frame or more before the new target shows (in game: "the game let go of the target" right after Tab)
local LOST_GRACE = 0.5;
M.LOST_GRACE = LOST_GRACE;

M.sys = {
    now = function () return os.clock(); end,
    ---The camera's lock flag and the target's (bit 0 of its lock flags).
    flags = function ()
        local mm = AshitaCore:GetMemoryManager();
        local cam = mm:GetAutoFollow():GetIsCameraLockedOn() ~= 0;
        local tgt = bit.band(mm:GetTarget():GetLockedOnFlags() or 0, 1) == 1;
        return cam, tgt;
    end,
    ---The game's own lock index (AutoFollow's TargetIndex; 0: none).
    lockIndex = function () return AshitaCore:GetMemoryManager():GetAutoFollow():GetTargetIndex() or 0; end,
    ---The main target's index (0: none).
    target = function ()
        local idx = AshitaCore:GetMemoryManager():GetTarget():GetTargetIndex(0);
        return idx or 0;
    end,
    ---True while someone can be locked on: in the world, and not dead.
    alive = function (idx)
        local ent = AshitaCore:GetMemoryManager():GetEntity();
        if (ent:GetRenderFlags0(idx) or 0) == 0 then return false; end   -- out of the world
        local status = ent:GetStatus(idx) or 0;
        if status == 2 or status == 3 then return false; end            -- dead
        local mob = bit.band(ent:GetSpawnFlags(idx) or 0, 0x10) ~= 0;
        return not mob or (ent:GetHPPercent(idx) or 0) > 0;
    end,
    press = function () end,   -- set by XIHQ: presses the game's lock key once
    untarget = function () end,   -- set by XIHQ: an Esc for the game (clears the target)
    disengage = function () end,  -- set by XIHQ: /attackoff
    on = function () return true; end,   -- set by XIHQ: XIHQ on (not classic mode)
    ---You fight, or an attack asked for hangs (the command menu up in its fight form, left be).
    fighting = function ()
        if require('lib.gamestate').engaged() then return true; end
        local ok, cm = pcall(require, 'modules.ui.cmdmenu');
        return ok and cm.battle() == true;
    end,
    busy = function () return false; end,   -- set by XIHQ: true while a game menu or an event has the keys (no press then)
    say = function () end,     -- set by XIHQ: a line in the chat
};

---Locked on (both flags), and either flag up (a half lock too).
function M.locked()
    local ok, cam, tgt = pcall(M.sys.flags);
    if not ok then return false, false; end
    return cam == true and tgt == true, cam == true or tgt == true;
end

local was = false;    -- the game locked last frame
local halfSeen;       -- a half lock logged (once until it changes)
local press;          -- { at = time pressed, n = presses } while XIHQ waits for the game to lock
local away;           -- the time the game was first seen unlocked on the target to lock
local lost;           -- the time the game's lock was first seen off on the same target
local redo;           -- a lock XIHQ put on a new target, to check: { target, fullAt, offAt, cycled }
local origin;         -- how the lock now came: 'fresh' (from nothing: the key, engaging) or 'retarget'
local freshTarget;    -- the target a fresh lock was taken on
local fullAt;         -- when the lock now was first seen full
local lastState;      -- the flags and indexes last logged
local esc;            -- Esc's steps: { step = 'disengage' | 'release' | 'lock' | 'target', at = time the step began }
local ESC_DISENGAGE = 3;   -- seconds the game may take to disengage
local ESC_RELEASE = 0.5;   -- seconds after it the game may take to let go of its lock by itself
M.tracks = nil;       -- the game's lock index follows the lock (seen on a fresh lock); nil: not known yet

local function lockIndex()
    local ok, li = pcall(M.sys.lockIndex);
    return ok and tonumber(li) or 0;
end

-- Off by itself (the target cleared or gone): quietly, unless a line is given.
local function off(why, line)
    if not M.on then return; end
    M.on, M.target, press, away, lost, redo = false, 0, nil, nil, nil, nil;
    debug.log('lock: off (%s)', why);
    if line then M.sys.say(line); end
end

-- Seam (XIHQ: camera mode on). Off, the lock is the game's own: nothing pressed, nothing kept.
M.allowed = function () return true; end

---Turns the lock on or off (XIHQ's key, /xihq camfeel lock). want: true / false; nil toggles (the key).
---The key with nothing targeted is the game's own: its lock key pressed for it (with no target, /heal).
function M.set(want)
    if not M.allowed() then return; end
    local key = want == nil;
    if want == nil then want = not M.on; end
    local locked, any = M.locked();
    local tgt = M.sys.target();
    if not want then
        if not M.on and not any then return; end
        M.on, M.target, press, away, redo = false, 0, nil, nil, nil;
        if any then M.sys.press(); end
        debug.log('lock: off (asked)');
        M.sys.say('Lock off.');
        return;
    end
    if tgt == 0 then
        if key then
            M.sys.press();
            debug.log('lock: the key with nothing targeted: the game\'s (heal)');
        else
            M.sys.say('Nothing targeted to lock on.');
        end
        return;
    end
    M.on, M.target, redo = true, tgt, nil;
    if not locked then
        origin, freshTarget = 'fresh', tgt;
        M.sys.press();
        press, away = { at = M.sys.now(), n = 1 }, nil;
    end
    debug.log('lock: on (asked), target %d', tgt);
    M.sys.say('Lock on.');
end

local function fighting()
    local ok, f = pcall(M.sys.fighting);
    return ok and f == true;
end

---Esc (nothing of the game's or XIHQ's open for it to close): fighting, disengage; locked on, the lock; then the
---target (each step in M.frame, once the game took the last). True when XIHQ took this Esc (false: the game's).
function M.escape()
    local okO, on = pcall(M.sys.on);
    if not okO or on ~= true then return false; end
    local t = M.sys.now();
    if fighting() then
        M.on, M.target, press, away, lost, redo = false, 0, nil, nil, nil, nil;
        esc = { step = 'disengage', at = t };
        M.sys.disengage();
        debug.log('lock: Esc: fighting: disengaging (/attackoff), then the lock and the target');
        return true;
    end
    if not M.allowed() then return false; end   -- camera mode off: the lock is the game's own
    local _, any = M.locked();
    if not any then return false; end
    local okT, tgt = pcall(M.sys.target);
    if not okT or (tonumber(tgt) or 0) == 0 then return false; end
    M.on, M.target, press, away, lost, redo = false, 0, nil, nil, nil, nil;
    M.sys.press();
    esc = { step = 'lock', at = t };
    debug.log('lock: Esc: off, the target next');
    return true;
end

-- Esc's steps, once a frame.
local function escSteps(t, any, tgt)
    if not esc then return; end
    if esc.step == 'disengage' then
        if fighting() then
            if t - esc.at > ESC_DISENGAGE then
                debug.log('lock: Esc: still fighting %.1f s after /attackoff: given up', t - esc.at);
                esc = nil;
            end
            return;
        end
        debug.log('lock: Esc: disengaged (%.2f s)', t - esc.at);
        esc = { step = 'release', at = t };
    end
    -- the game lets go of its lock as the fight ends, over a few frames (in game: half a lock the frame it
    -- disengaged): its key pressed then put the lock back on. Pressed only if it holds on past ESC_RELEASE.
    if esc.step == 'release' then
        if any then
            if t - esc.at < ESC_RELEASE then return; end
            if M.allowed() then
                M.sys.press();
                esc = { step = 'lock', at = t };
                debug.log('lock: Esc: the game kept its lock after the fight: the lock off');
                return;
            end
        else
            debug.log('lock: Esc: the game let go of its lock with the fight');
        end
        esc.step = 'target';
    end
    if esc.step == 'lock' then
        if any then
            if t - esc.at > WAIT then esc = nil; debug.log('lock: Esc: the game kept its lock'); end
            return;
        end
        esc.step = 'target';
    end
    esc = nil;
    if tgt ~= 0 then
        M.sys.untarget();
        debug.log('lock: Esc: the game let go: Esc for the target');
    end
end

---Once a frame (XIHQ on): follows the game's lock, and puts it back on a new target.
function M.frame()
    local locked, any = M.locked();
    local okT, tgt = pcall(M.sys.target);
    tgt = okT and tonumber(tgt) or 0;
    local t = M.sys.now();
    escSteps(t, any, tgt);
    if not M.allowed() then
        if M.on then M.reset(); end
        return;
    end
    local li = lockIndex();
    if debug.on then
        local okF, cam, tf = pcall(M.sys.flags);
        local state = ('%s %s %d %d'):format(tostring(okF and cam), tostring(okF and tf), li, tgt);
        if state ~= lastState then
            lastState = state;
            debug.log("lock: flags camera %s target %s, the game's lock index %d, target %d%s", tostring(okF and cam),
                tostring(okF and tf), li, tgt, (any and not locked) and ' (half a lock)' or '');
        end
    end
    if locked then
        if not M.on and not was then
            M.on, origin, freshTarget, redo = true, 'fresh', tgt, nil;   -- the game locked by itself (engaging) or its own key: the lock is on
            debug.log('lock: on with the game, target %d', tgt);
        end
        if not was then fullAt = t; end
        was = true;
        if not M.on then return; end
        if redo and redo.offAt and t - redo.offAt < WAIT then return; end   -- the off press still to take
        M.target, away, lost = tgt, nil, nil;
        press = nil;
        if t - fullAt < CHECK then return; end
        if origin == 'fresh' and not redo and tgt == freshTarget then
            local tracks = li ~= 0 and li == tgt;
            if M.tracks ~= tracks then
                M.tracks = tracks;
                debug.log("lock: the game's lock index %s the lock (%d, target %d)", tracks and 'follows' or 'does not follow', li, tgt);
            end
        end
        if redo and redo.target == tgt then
            if redo.cycled or (M.tracks == true and li == tgt) then
                debug.log("lock: on target %d (the game's lock index %d)", tgt, li);
                redo = nil;
                return;
            end
            -- as the player would: off, then on again
            local okB, busy = pcall(M.sys.busy);
            if okB and busy then return; end
            debug.log("lock: target %d locked, but the game's lock index is %d%s: off and on again", tgt, li,
                M.tracks == nil and ' (not known to follow it)' or '');
            M.sys.press();
            redo.cycled, redo.offAt = true, t;
            press, away = { at = t, n = 0 }, nil;
        elseif redo then
            redo = nil;
        end
        return;
    end
    was = false;
    if redo and redo.offAt and not press then press = { at = redo.offAt, n = 0 }; end
    if not M.on then return; end
    if tgt == 0 then off('target cleared'); return; end
    local okA, alive = pcall(M.sys.alive, tgt);
    if okA and alive == false then off('target gone'); return; end
    if press then
        if t - press.at < WAIT then return; end   -- waiting for the game to lock
        if press.n >= TRIES then off('the game did not lock on', "Couldn't lock on."); return; end
    end
    -- a new target: once the game has shown no lock on it for a moment, press (again, after a press that didn't take)
    if tgt ~= M.target then M.target, away, press, lost = tgt, t, nil, nil; end
    if not away and not press then
        lost = lost or t;
        if t - lost < LOST_GRACE then return; end   -- a new target may be on its way (Tab)
        off('the game let go of the target');
        return;
    end
    away = away or t;
    if t - away < SETTLE then return; end
    local okB, busy = pcall(M.sys.busy);
    if okB and busy then return; end   -- a menu or an event would take the key: after it
    M.sys.press();
    press = { at = t, n = (press and press.n or 0) + 1 };
    origin = 'retarget';
    if not redo or redo.target ~= tgt then redo = { target = tgt }; end
    debug.log('lock: target %d, pressing the game\'s lock key (%d)', tgt, press.n);
end

---Off without a word (XIHQ turned off, zoning).
function M.reset()
    M.on, M.target, press, away, was, lost, halfSeen, redo, origin, lastState = false, 0, nil, nil, false, nil, nil, nil, nil, nil;
    esc = nil;
end

return M;
