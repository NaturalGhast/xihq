--[[
* XIHQ - Jump (Space by default). FFXI has no jump; XIHQ makes one:
*
*   - The character's height is kept in its entity and in several copies in its model, each one sitting
*     between that model's x and y (modules/jump/probe finds them; nothing else is written).
*   - Lifted, the character stays up while it stands, and walking still works up there: the game moves
*     it about as usual and sends the server the raised height (tried in game, 2026-12-06).
*   - On the way, XIHQ writes the height along an arc at each scene (where the frame is drawn from) and
*     lets go once the character is back down at the height it jumped from. If it has gone over an edge
*     meanwhile, the game's own fall takes it down to the floor below, as when walking off a ledge.
*   - Coming down, each frame asks the game's own fall test (probe.fall: what the game asks when the
*     character falls) where the line from the last frame's height to this one's meets the floor, and
*     lands there: rock tops, boxes, slopes, and ground below the start (off a rock or a ledge the
*     jump goes on down until it meets the floor; FALL_MAX yalms below the start it lets the game's
*     own fall go on from there).
*   - Without that test (another game build), where the ground is comes from the server's walking map
*     (lib/navfloor): ground rising above the
*     arc, coming down onto it, ends the jump on it (no coming down inside a slope). Only how much it
*     rises from where the jump began counts: the map sits up to most of a yalm off the real ground, and
*     bends up by walls, so its height as such would end jumps where they start. Only from above: ground
*     ahead higher than the arc has reached is a ledge or a rock face it hasn't cleared, and is left to
*     the game (putting the character up on it put it inside rocks, in game 2026-12-06). Only when the
*     jump began on the map's ground: on a rock or a box, the map's ground is somewhere underneath.
*     Never lower than the start: rocks, boxes and other props aren't in that map, and its ground
*     under a rock is inside the rock.
*   - While the character moves, the game sets the height itself every tick: back onto the ground, or
*     its fall. Pulls down are written over (that is what keeps a running jump in the air). A push up
*     on the way up is ground rising underneath (running uphill, a step, a wall's foot): the jump rides
*     it, up to RIDE in all. On the way down it means a floor above the arc (a box top): it lands there.
*
*   - Optionally (EMOTE, on by default) a jump also has the game play its own /jump emote (motion
*     only; the game plays it only standing). The arc stays the same (a lower arc with it lost the
*     jump's feel, in game 2026-12-06), and the emote's own lift is taken out of its motion data: in
*     every 'jmp0' motion the hips' height track rises 1.3 above idle (decoded 2026-12-06, see
*     probe.flattenChunk), and probe's flatten clamps it to idle's level in every copy in memory, so
*     the emote plays in place (tried in game). That runs in the background when the emote is turned
*     on, after a zone change, when a copy changed has gone, and when a jump's emote still lifts the
*     body (the model's bone heights at +0x7F0, probe's hop: more than LIFT_SEEN up); turned off, the
*     motions are put back. LEAD seconds hold the arc back for its wind-up.
*     (Holding the position down under the hop instead, tried first, left the nameplate on the ground
*     and jittered.)
*   - A jump that ends anywhere but on a floor it found (the game pushing it, nothing below within
*     FALL_MAX) is settled onto the floor the game's fall test finds below: idle, the game leaves a
*     character in the air where it is.
*
* Only on an XI: Forever Offline world (lib/xifoworld: your own world on this PC, or a co-op visit the
* launcher set up): the game reports the raised height to the server, and on any other server (the live
* game, another private server) that is a position no one can reach. Elsewhere Space says once that the
* jump is off and does nothing. Others in co-op see the height through the position the game sends; the
* emote's lift is taken out only in games where XIHQ does it, so they need XIHQ too for it to look right.
*
* The game keeps height growing downwards: up is a smaller number.
--]]

local probe = require('modules.jump.probe');
local navfloor = require('lib.navfloor');
local debug = require('lib.debug');
local world = require('lib.xifoworld');

-- The jump's shape is designer-tuned, not a player setting: saved settings never change it. /xihq jumptest tune
-- tries other values for research (until a reload).
local M = {
    HEIGHT = 1.5,   -- yalms at the top (about FFXIV's)
    RISE   = 0.35,  -- seconds up; as long again down
    LAND   = 'arc', -- 'arc': come down along the arc to the starting height; 'game': moving at the top,
                    -- let go there so the game's own fall finds the floor below (a box top, a ledge)
    EMOTE  = true,  -- jumps play the game's /jump emote too (its hop adds to the height seen); a player setting
    LEAD   = 0,     -- seconds the arc waits after the emote is asked for (its wind-up)
};
M.TUNED = { HEIGHT = M.HEIGHT, RISE = M.RISE, LAND = M.LAND, LEAD = M.LEAD };

M.EMOTE_CMD = '/jump motion'

-- False while XIHQ is off (classic mode, M.setOn): no jump, and the jump motions as the game has them.
M.on = true

---Tells the player something in the chat log (set by XIHQ).
M.say = function () end
local toldOff = false;   -- the jump being off here has been said (once a load)

---Runs a game command as if typed (seam for tests).
M.command = function (cmd)
    pcall(function () AshitaCore:GetChatManager():QueueCommand(1, cmd); end);
end


---Takes the player's jump setting (the emote) from XIHQ's settings. Height, rise, land and lead in an older
---settings file are not read: the jump's shape is fixed (M.TUNED).
function M.configure(s)
    if not s then return; end
    M.enabled = rawget(s, 'enabled') ~= false;
    local emote = rawget(s, 'emote_anim');
    if type(emote) == 'boolean' and emote ~= M.EMOTE then
        M.EMOTE = emote;
        if emote then M.ensureFlat(true, 'the emote turned on');
        else
            local n = probe.unflatten();
            debug.log('jump: the emote turned off: %d jump motions put back', n);
        end
    end
end

---Research only (/xihq jumptest tune): tries another height, time up, landing or lead until a reload (never
---saved), or 'reset' puts the designed values back. Returns what it says.
function M.tune(what, v)
    what = (what or ''):lower();
    local n = tonumber(v or '');
    if what == 'height' and n and n > 0 and n <= 10 then M.HEIGHT = n;
    elseif what == 'time' and n and n >= 0.1 and n <= 2 then M.RISE = n;
    elseif what == 'land' and (v == 'arc' or v == 'game') then M.LAND = v;
    elseif what == 'lead' and n and n >= 0 and n <= 1 then M.LEAD = n;
    elseif what == 'reset' then for k, d in pairs(M.TUNED) do M[k] = d; end
    elseif what ~= '' then
        return 'tune [height y (0-10) | time s (0.1-2) | land arc|game | lead s (0-1) | reset] (until a reload)';
    end
    local changed = M.HEIGHT ~= M.TUNED.HEIGHT or M.RISE ~= M.TUNED.RISE or M.LAND ~= M.TUNED.LAND
        or M.LEAD ~= M.TUNED.LEAD;
    return ('%.2f yalms up in %.2f s, land %s, lead %.2f s%s'):format(M.HEIGHT, M.RISE, M.LAND, M.LEAD,
        changed and ' (tuned until a reload)' or ' (as designed)');
end

-- Statuses a jump starts from: standing, fighting, on a chocobo.
local CAN_JUMP = { [0] = true, [1] = true, [5] = true };

local J;   -- { r, base, t0, last }

M.FLAT_CHECK = 1.0   -- seconds between checks that the jump motions are still flattened
M.LIFT_SEEN = -0.8   -- model+0x7F0 this far up (up is smaller) in a jump: the emote still lifted the body
M.TRACE_TIME = 2.0   -- seconds the motion played is logged after a jump with the emote (/xihq debug)
local flat = { checked = -1 };   -- { zone, checked }
local T;   -- the motion trace: { r, untilT, name, v0, lifted }

---Has the jump motions flattened when the emote is on: now (force), or when the zone has changed or a
---copy changed has gone (checked every FLAT_CHECK seconds).
local function ensureFlat(force, why)
    if not M.on or not M.EMOTE or probe.flattening() or not world.check() then return; end
    -- due once a second: the safety check asked only then (jump.frame runs each scene, some 26 a frame, and the
    -- check made ~1.4 KB each time: 36 KB a frame). Unsafe stays so 2 s and more after a zone-in, past a due check.
    local now = M.now();
    if not force and now - flat.checked < M.FLAT_CHECK then return; end
    -- never while a zone loads or just after (its loading changes memory under a look through it): later
    local okU, unsafe = pcall(M.unsafe);
    if not okU or (unsafe and unsafe ~= 'in a Mog House' and unsafe ~= 'in a Mog House (by the look of it)') then
        flat.zone = nil;   -- (looked at again once it's safe)
        return;
    end
    flat.checked = now;
    local z = probe.zone();
    if not force then
        if z == flat.zone and (probe.flatCount() == 0 or probe.flatIntact()) then return; end
        why = z ~= flat.zone and 'zone' or 'a changed motion has gone';
    end
    flat.zone = z;
    if probe.flattenStart() then debug.log("jump: taking the lift out of the jump motions (%s)", why or 'asked'); end
end
M.ensureFlat = ensureFlat;

---The model's motion name (model+0x7D8: 'idl ', 'jmp ') and bone height (+0x7F0), for the trace.
local function motionName(actor)
    local ok, v = pcall(probe.readU32, actor + 0x7D8);
    if not ok or not v then return '?'; end
    local cs = {};
    for i = 0, 3 do
        local c = math.floor(v / 2 ^ (8 * i)) % 0x100;
        cs[#cs + 1] = (c >= 0x20 and c < 0x7F) and string.char(c) or '.';
    end
    return table.concat(cs);
end

local function traceFrame()
    local now = M.now();
    if now > T.untilT then T = nil; return; end
    local name = motionName(T.r.actor);
    local up = probe.readFloat(T.r.actor + 0x7F0) - T.v0;
    if name ~= T.name then
        if debug.on then debug.log("jump: motion '%s' at %.3f s", name, now - T.t0); end
        T.name = name;
    end
    if not T.lifted and up < M.LIFT_SEEN then
        T.lifted = true;
        debug.log('jump: the emote lifted the body %.3f: the jump motions again', -up);
        ensureFlat(true, 'the emote lifted the body');
    end
end

---Yalms the body is drawn above the position (the camera's seam): none, the lift is out of the motion.
function M.sink() return 0; end

M.now = function () return os.clock(); end
M.busy = function () return false; end   -- set by XIHQ: true in an event or a menu

M.STEP = 0.3        -- map ground this much above the start counts as rising ground
M.REACH = 1.5       -- ground up to this far above the feet is ground underfoot (more is a roof)
M.ON_MAP = 0.5      -- a start this close to the map's ground is on it (else on a prop, or the map is off)
M.FALL_MAX = 30     -- yalms below the start the arc goes on down looking for the floor, then lets go
M.RIDE = 1.5        -- yalms the game may push a jump up on its way up before that counts as a landing

---The ground under x, y for feet at h (seam for tests); nil when the zone has no map there.
M.ground = function (x, y, h)
    local ok, g = pcall(function ()
        local mesh = navfloor.forZone(probe.zone());
        if not mesh then return nil; end
        return navfloor.ground(mesh, x, y, h, M.REACH);
    end);
    return ok and g or nil;
end

---Where a fall from one place to another meets the floor (the game's own test): its height, nil for no
---floor between, false when the game can't be asked (seam for tests).
M.landTest = function (fx, fh, fy, tx, th, ty)
    local ok, hit, why = pcall(probe.fall, fx, fh, fy, tx, th, ty);
    if not ok then return false, tostring(hit); end
    return hit, why;
end

---Height above the start t seconds in (a parabola: up for RISE to H (HEIGHT unless given), back to the
---start at 2 * RISE, and on down after that).
function M.arc(t, H)
    local T = M.RISE;
    H = H or M.HEIGHT;
    if t <= 0 then return 0; end
    local v0, g = 2 * H / T, 2 * H / (T * T);
    return v0 * t - 0.5 * g * t * t;
end

function M.jumping() return J ~= nil; end

-- ---------------------------------------------------------------- where a jump is safe
-- A jump in a Mog House crashed the game (0.9.2.1): there the world the fall test is called on isn't the
-- room the character stands in. So no jump there, nor between zones, and the fall test is never called
-- then (probe.unsafe: every caller, the research commands too).

M.MOG_NEAR, M.MOG_CROWD = 20, 3;   -- loaded in a Mog House: a Moogle this near, and at most this many others
M.SETTLE_AFTER = 2.0   -- seconds after a zone's load ends before a jump (or the fall test, or a look through memory)
M.UNKNOWN_FOR = 10     -- seconds "nobody about" stays not known; then it's no Mog House (a Mog House's Moogle loads
                       -- in sooner: an empty field or dungeon never would)
local unknownSince;    -- when "nobody about" was first seen (nil: it wasn't, or something is about now)

---The zone-in said Mog House or not (modules/ui/zoning); nil when none was seen since XIHQ loaded (seam).
M.zoning = function ()
    local ok, z = pcall(require, 'modules.ui.zoning');
    if not ok or type(z) ~= 'table' then return nil; end
    return z;
end

---XIHQ loaded inside a Mog House saw no zone-in: one looks like it there (a Moogle near, hardly anyone else
---about: no town has so few); nil while nobody is about yet (not known). Seam.
M.mogLike = function ()
    local ent = probe.entity();
    local me = probe.playerIndex();
    if not ent or not me then return false; end
    local mx, my = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
    local moogle, others = false, 0;
    for i = 0, 0x8FF do
        if i ~= me and (ent:GetRenderFlags0(i) or 0) ~= 0 then
            local n = ent:GetName(i);
            if n and n:match('%S') then
                local d = math.sqrt((ent:GetLocalPositionX(i) - mx) ^ 2 + (ent:GetLocalPositionY(i) - my) ^ 2);
                if n == 'Moogle' and d <= M.MOG_NEAR then moogle = true; else others = others + 1; end
            end
        end
    end
    if not moogle and others == 0 then return nil; end   -- nobody loaded yet: can't tell
    return moogle and others <= M.MOG_CROWD;
end

---Why a jump (and the game's fall test) is unsafe now, or nil.
function M.unsafe()
    local z = M.zoning();
    if z then
        if z.mog == true then return 'in a Mog House'; end
        local okZ, zoning = pcall(function () return z.zoning and z.zoning(); end);
        if okZ and zoning then return 'between zones'; end
        local at = z.arrivedAt;
        local okC, now = pcall(function () return z.clock and z.clock() or os.clock(); end);
        if at and okC and now - at < M.SETTLE_AFTER then return 'just arrived'; end
        if z.zone ~= nil then return nil; end   -- a zone-in seen: not a Mog House
        -- no zone-in seen (XIHQ loaded mid-session): a zone with no Mog House needs no look round
        local okH, none = pcall(function () return z.hasMogHouse and z.currentZone and not z.hasMogHouse(z.currentZone()); end);
        if okH and none then return nil; end
    end
    local okM, mog = pcall(M.mogLike);
    if not okM then return 'not known (' .. tostring(mog) .. ')'; end
    if mog == nil then
        local now = M.now();
        unknownSince = unknownSince or now;
        if now - unknownSince < M.UNKNOWN_FOR then return 'not known yet (nobody loaded about)'; end
        return nil;   -- nobody about for that long: no Mog House
    end
    unknownSince = nil;
    if mog then return 'in a Mog House (by the look of it)'; end
    return nil;
end
probe.unsafe = M.unsafe;

---Space: jumps, if standing on something and free to.
function M.press()
    if not M.on then return false, 'XIHQ off'; end
    if M.enabled == false then return false, 'turned off'; end
    if J then return false, 'already in the air'; end
    local unsafe = M.unsafe();
    if unsafe then return false, unsafe; end
    local here, whyNot = world.check();
    if not here then
        if not toldOff then
            toldOff = true;
            M.say('Jump disabled. Unsupported on this server.');
        end
        return false, 'not an XI: Forever Offline world';
    end
    if M.busy() then return false, 'busy'; end
    local idx = probe.playerIndex();
    if not idx then return false, 'no character'; end
    local ent = probe.entity();
    local status = ent.GetStatus and ent:GetStatus(idx) or 0;
    if not CAN_JUMP[status] then return false, 'status ' .. tostring(status); end
    local r, why = probe.locate();
    if not r then return false, why; end
    if #r.actorOffs == 0 then return false, 'model copies not found'; end
    local g0 = M.ground(r.x, r.y, r.h);
    local onMap = g0 and math.abs(r.h - g0) <= M.ON_MAP;
    debug.log('jump: from height %.3f (%d model copies), map ground %s%s', r.h, #r.actorOffs,
        g0 and ('%.3f%s'):format(g0, onMap and '' or ' (not on it: not used)') or 'none',
        (M.EMOTE and status == 0) and ', with the emote' or '');
    local emote = M.EMOTE and status == 0;   -- not fighting, not on a chocobo
    if emote then
        M.command(M.EMOTE_CMD);
        T = { r = r, t0 = M.now(), untilT = M.now() + M.TRACE_TIME, name = motionName(r.actor),
            v0 = probe.readFloat(r.actor + 0x7F0) };
    end
    J = { r = r, base = r.h, start = r.h, g0 = onMap and g0 or nil, t0 = M.now() + (emote and M.LEAD or 0),
        last = r.h, x = r.x, y = r.y, pulls = 0, ride = 0, pushes = 0, traced = -1, emote = emote };
    -- Whether the game's fall test answers here is asked at the jump's first frame, on the thread the game draws
    -- on: not here, in the key handler (probe.fallRefused).
    J.game = nil;
    return true;
end

---The jump's first frame: does the game's fall test answer here (from the feet to a little below, it finds the
---floor)? Asked once a jump.
local function askGame()
    local r = J.r;
    local hit, why = M.landTest(r.x, r.h - 0.05, r.y, r.x, r.h + 0.2, r.y);
    J.game = hit ~= false;
    if not J.game then
        debug.log("jump: the game's fall test can't be asked (%s): landing by the walking map", tostring(why));
    end
end

M.SETTLE = 200      -- yalms below that a jump ending in the air looks for a floor to settle on

local function stop(why, settle)
    if not J then return; end
    local ent = probe.entity();
    local h = ent:GetLocalPositionZ(J.r.idx);
    if settle then
        -- not ended on a floor it found: idle, the game would leave it in the air; put it on the floor
        -- the game's fall test finds below, if any
        local x, y = ent:GetLocalPositionX(J.r.idx), ent:GetLocalPositionY(J.r.idx);
        local hit = M.landTest(x, h - 0.05, y, x, h + M.SETTLE, y);
        if hit and hit > h + 0.02 then
            probe.setHeight(J.r, hit);
            why = ('%s; settled %.3f down onto the floor'):format(why, hit - h);
            h = hit;
        end
    end
    debug.log('jump: landed (%s) at height %.3f', why, h);
    J = nil;
end

---Each scene: the height along the arc.
function M.frame()
    pcall(probe.markScene);   -- (the thread the game's fall test may be asked on)
    if not M.on then return; end
    ensureFlat();
    if T then
        local ok = pcall(traceFrame);
        if not ok then T = nil; end
    end
    if not J then return; end
    local z = M.zoning();
    if z and (z.mog == true or (z.zoning and z.zoning())) then
        J = nil;   -- (gone from under it: nothing written, no fall test)
        debug.log('jump: ended: left the zone');
        return;
    end
    if J.game == nil then askGame(); end
    local r = J.r;
    local ent = probe.entity();
    if probe.playerIndex() ~= r.idx or ent:GetActorPointer(r.idx) ~= r.actor then return stop('character changed'); end
    local now = ent:GetLocalPositionZ(r.idx);
    local t = M.now() - J.t0;
    if now < J.last - 0.001 then   -- the game pushed it up
        local up = J.last - now;
        if t < M.RISE and J.ride + up <= M.RIDE then
            J.ride, J.pushes, J.base = J.ride + up, J.pushes + 1, J.base - up;   -- rising ground: ride it
            if debug.on then debug.log('jump: the game pushed it up %.3f on the way up: rides it (%.3f in all)', up, J.ride); end
        else
            J.last = now;
            return stop(('the game put it higher: a floor (%d pulls down written over, %d pushes ridden)'):format(
                J.pulls, J.pushes), true);
        end
    end
    if now > J.last + 0.001 then J.pulls = J.pulls + 1; end
    local x, y = ent:GetLocalPositionX(r.idx), ent:GetLocalPositionY(r.idx);
    local px, py = J.x, J.y;
    local moving = math.abs(x - J.x) + math.abs(y - J.y) > 0.001;
    J.x, J.y = x, y;
    if t <= 0 then return; end   -- the emote's wind-up: still on the ground
    if M.LAND == 'game' and t >= M.RISE and moving then
        return stop("let go at the top, moving: the game's fall from here");
    end
    if J.game then return M.gameFrame(r, t, now, px, py, x, y); end
    -- where this jump comes down: the start (raised by what it rode), or higher where the map's ground has
    -- risen since the start: by how much it rose, not the map's own height (it's off by up to most of a
    -- yalm). Never lower than the start: rocks aren't on the map, and its ground under one is inside it
    -- (in game, 2026-12-06). Lower ground is left to the game's own fall, which knows them.
    local land = J.base;
    local g = M.ground(x, y, J.last);
    if g and J.g0 and J.g0 - g > M.STEP then
        local risen = J.start - (J.g0 - g);
        -- only ground the arc is above (up is smaller): what it hasn't cleared is the game's to deal with
        if risen < land and J.last <= risen + 0.001 then land = risen; end
    end
    local h = J.base - M.arc(t);
    if debug.on and t - J.traced >= 0.03 then
        J.traced = t;
        debug.log('jump: t %.3f game %.3f arc %.3f land %.3f ground %s xy %.2f,%.2f', t, now, h, land,
            g and ('%.3f'):format(g) or '-', x, y);
    end
    if h >= land then   -- down to the ground (up is smaller)
        probe.setHeight(r, land);
        return stop(('down at %.3f after %.2f s, %d pulls down written over, %d pushes ridden'):format(land, t,
            J.pulls, J.pushes));
    end
    if t >= 2 * M.RISE and land == J.base then
        probe.setHeight(r, J.base);
        return stop(('arc done, %d pulls down written over, %d pushes ridden'):format(J.pulls, J.pushes));
    end
    probe.setHeight(r, h);
    J.last = h;
end

---A frame of a jump landing by the game's fall test: up along the arc; coming down, the line from the
---last frame's height to this one's is asked for the floor, and the jump lands where it meets it.
function M.gameFrame(r, t, now, px, py, x, y)
    local h = J.base - M.arc(t);
    local hit;
    if t >= M.RISE and h > J.last then   -- coming down (up is smaller): a line from above
        hit = M.landTest(px, J.last, py, x, h, y);
        if hit == false then   -- stopped answering: come down where it began
            J.game = false;
            hit = h >= J.base and J.base or nil;
        end
    end
    if debug.on and t - J.traced >= 0.03 then
        J.traced = t;
        debug.log('jump: t %.3f game %.3f arc %.3f floor %s xy %.2f,%.2f', t, now, h, hit and ('%.3f'):format(hit) or '-', x, y);
    end
    if hit then
        probe.setHeight(r, hit);
        return stop(("on the game's floor at %.3f after %.2f s (%+.3f from the start), %d pulls down written over, %d pushes ridden"):format(
            hit, t, hit - J.start, J.pulls, J.pushes));
    end
    if h > J.start + M.FALL_MAX then
        return stop(("no floor within %d yalms below the start: the game's fall from here"):format(M.FALL_MAX), true);
    end
    probe.setHeight(r, h);
    J.last = h;
end

---xihq off (classic mode: on false) or back on. Off: a jump in the air is put on the floor below it at
---once (the game's fall test; where it can't be asked, the height it jumped from), a flatten under way
---stops and every jump motion changed is put back (the game's own /jump emote, lift and all), a jumptest
---lift, hold or watch ends, and nothing more is written. On: the emote's motions are flattened again if
---the emote is on.
function M.setOn(on)
    on = on ~= false;
    if on == M.on then return; end
    M.on = on;
    if on then
        flat.checked = -1;
        ensureFlat(true, 'XIHQ on');
        return;
    end
    if J then
        local r, base = J.r, J.base;
        J = nil;
        local ok, err = pcall(function ()
            local ent = probe.entity();
            local x, h, y = ent:GetLocalPositionX(r.idx), ent:GetLocalPositionZ(r.idx), ent:GetLocalPositionY(r.idx);
            local hit = M.landTest(x, h - 0.05, y, x, h + M.SETTLE, y);
            if hit and hit > h + 0.02 then probe.setHeight(r, hit);
            elseif hit == false and h < base then probe.setHeight(r, base); end   -- (up is smaller)
        end);
        debug.log('jump: XIHQ off in the air: %s', ok and 'put down' or tostring(err));
    end
    T = nil;
    flat.zone = nil;
    local ok, n = pcall(probe.standDown);
    debug.log('jump: XIHQ off: %s', ok and (tostring(n) .. ' jump motions put back') or tostring(n));
end

function M.unload()
    if J then probe.setHeight(J.r, J.base); end
    J, T = nil, nil;
    toldOff = false;
end

return M;
