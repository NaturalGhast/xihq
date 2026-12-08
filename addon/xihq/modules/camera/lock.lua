--[[
* XIHQ - the lock-on, kept on through a change of target.
*
* The game's lock-on drops whenever the target changes (Tab, a click on someone, <stnpc>, an assist). XIHQ's lock
* is a mode: on, the game's lock is put back on each new target by pressing the game's own lock key for it (H,
* the game's Lock on). It goes on with the game's lock (engaging locks on) or with XIHQ's Lock on / off key or
* /xihq camfeel lock on, and off with that key, /xihq camfeel lock off, the target cleared, or the target gone
* (dead or out of the world: the lock ends with it, rather than jumping to another enemy unasked).
*
* The game keeps two lock flags: the camera's (AutoFollow) and the target's (Target LockedOnFlags bit 0, the
* one its strafe and facing go by). A lock counts only with both: after a change of target the game was seen
* with the camera's alone (in game: no strafe round the new target until H was pressed off and on again). Such
* a half lock is pressed again, as the player would: off, then on (TRIES).
*
* sys: the game, as seams (tests replace them).
--]]

local debug = require('lib.debug');

local M = { on = false, target = 0 };

local SETTLE  = 0.15;  -- seconds the game must show no lock on a new target before the key is pressed (it may lock by itself)
local WAIT    = 0.6;   -- seconds to wait for the game to lock after a press
local TRIES   = 3;     -- presses before giving up on a target (a half lock takes two more: off, then on)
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

-- Off by itself (the target cleared or gone): quietly, unless a line is given.
local function off(why, line)
    if not M.on then return; end
    M.on, M.target, press, away, lost = false, 0, nil, nil, nil;
    debug.log('lock: off (%s)', why);
    if line then M.sys.say(line); end
end

---Turns the lock on or off (XIHQ's key, /xihq camfeel lock). want: true / false; nil toggles.
function M.set(want)
    if want == nil then want = not M.on; end
    local locked, any = M.locked();
    local tgt = M.sys.target();
    if not want then
        if not M.on and not any then return; end
        M.on, M.target, press, away = false, 0, nil, nil;
        if any then M.sys.press(); end
        debug.log('lock: off (asked)');
        M.sys.say('Lock off.');
        return;
    end
    if tgt == 0 then M.sys.say('Nothing targeted to lock on.'); return; end
    M.on, M.target = true, tgt;
    if not locked then
        M.sys.press();
        press, away = { at = M.sys.now(), n = 1 }, nil;
    end
    debug.log('lock: on (asked), target %d', tgt);
    M.sys.say('Lock on.');
end

---Once a frame (XIHQ on): follows the game's lock, and puts it back on a new target.
function M.frame()
    local locked, any = M.locked();
    local okT, tgt = pcall(M.sys.target);
    tgt = okT and tonumber(tgt) or 0;
    local t = M.sys.now();
    local half = any and not locked;
    if half ~= (halfSeen ~= nil) then
        halfSeen = half or nil;
        if half then
            local _, cam = pcall(M.sys.flags);
            debug.log('lock: half a lock on target %d (%s flag only)', tgt, cam and "the camera's" or "the target's");
        end
    end
    if locked then
        if not M.on and not was then
            M.on = true;   -- the game locked by itself (engaging) or its own key: the lock is on
            debug.log('lock: on with the game, target %d', tgt);
        end
        if M.on then M.target, press, away, lost = tgt, nil, nil, nil; end
        was = true;
        return;
    end
    was = false;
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
    debug.log('lock: target %d, pressing the game\'s lock key (%d)', tgt, press.n);
end

---Off without a word (XIHQ turned off, zoning).
function M.reset()
    M.on, M.target, press, away, was, lost, halfSeen = false, 0, nil, nil, false, nil, nil;
end

return M;
