--[[
* xifui - Jump (Space by default). FFXI has no jump; xifui makes one:
*
*   - The character's height is kept in its entity and in several copies in its model, each one sitting
*     between that model's x and y (modules/jump/probe finds them; nothing else is written).
*   - Lifted, the character stays up while it stands, and walking still works up there: the game moves
*     it about as usual and sends the server the raised height (tried in game, 2026-12-06).
*   - On the way, xifui writes the height along an arc at each scene (where the frame is drawn from) and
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
*   - Optionally (EMOTE, off by default) a jump also has the game play its own /jump emote (motion
*     only; the game plays it only standing). The arc stays the same (a lower arc with it lost the
*     jump's feel, in game 2026-12-06), and the emote's own hop is held in place (HOLD): its lift
*     (modules/jump/hop, recorded) is written as a sink below the arc, so the body draws along the arc
*     and the animation only bends it. Everything the jump decides goes by the arc's height (the game's
*     height less the sink). Landing before the hop is over, the sink goes on to its end on the floor
*     landed on. Moving, or the animation stopping, ends the sink at once. M.sink() tells the camera,
*     so it follows the body, not the sunk position. LEAD seconds hold the arc back for its wind-up.
*   - A jump that ends anywhere but on a floor it found (the game pushing it, nothing below within
*     FALL_MAX) is settled onto the floor the game's fall test finds below: idle, the game leaves a
*     character in the air where it is.
*
* The game keeps height growing downwards: up is a smaller number.
--]]

local probe = require('modules.jump.probe');
local hop = require('modules.jump.hop');
local navfloor = require('lib.navfloor');
local debug = require('lib.debug');

local M = {
    HEIGHT = 1.5,   -- yalms at the top (about FFXIV's)
    RISE   = 0.35,  -- seconds up; as long again down
    LAND   = 'arc', -- 'arc': come down along the arc to the starting height; 'game': moving at the top,
                    -- let go there so the game's own fall finds the floor below (a box top, a ledge)
    EMOTE  = false, -- jumps play the game's /jump emote too (its hop adds to the height seen)
    LEAD   = 0,     -- seconds the arc waits after the emote is asked for (its wind-up)
    HOLD   = true,  -- the emote's hop held in place (its lift written as a sink below the arc)
};

M.EMOTE_CMD = '/jump motion'

---Runs a game command as if typed (seam for tests).
M.command = function (cmd)
    pcall(function () AshitaCore:GetChatManager():QueueCommand(1, cmd); end);
end


---Takes the jump settings (height, rise, land) from xifui's settings.
function M.configure(s)
    if not s then return; end
    M.HEIGHT = tonumber(rawget(s, 'height')) or M.HEIGHT;
    M.RISE = tonumber(rawget(s, 'rise')) or M.RISE;
    local land = rawget(s, 'land');
    if land == 'arc' or land == 'game' then M.LAND = land; end
    local emote = rawget(s, 'emote_anim');
    if type(emote) == 'boolean' then M.EMOTE = emote; end
    M.LEAD = tonumber(rawget(s, 'lead')) or M.LEAD;
end

-- Statuses a jump starts from: standing, fighting, on a chocobo.
local CAN_JUMP = { [0] = true, [1] = true, [5] = true };

local J;   -- { r, base, t0, last }
local E;   -- the emote's hop held in place: { r, v0, asked, on, x, y, sink, applied, base, done }

M.now = function () return os.clock(); end
M.busy = function () return false; end   -- set by xifui: true in an event or a menu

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
    local ok, hit = pcall(probe.fall, fx, fh, fy, tx, th, ty);
    if not ok then return false; end
    return hit;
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

M.HOLD_WAIT = 0.5   -- seconds after asking for the emote its hop may still start
M.HOLD_GONE = -0.3  -- the hop expected 0.8 up or more but the model this little up: the animation stopped

---Yalms the character's position is written below the arc this frame to hold the emote's hop in place
---(0: none). The camera adds it back, so it follows the body.
function M.sink() return E and E.applied or 0; end

---This frame's sink for the emote's hop, from the recorded lift; ends the hold (0 from then on) when the
---character moves, the hop never starts, it is over, or the animation stops.
local function holdSink(x, y)
    if not E or E.done then return 0; end
    local why;
    if math.abs(x - E.x) + math.abs(y - E.y) > 0.001 then
        why = 'moving';
    else
        local raw = probe.readFloat(E.r.actor + hop.OFF) - E.v0;
        local now = M.now();
        if not E.on then
            if raw < hop.ONSET then
                E.on = now;
                if debug.on then debug.log('jump: the emote moved %.3f s after it was asked for: holding it in place', now - E.asked); end
            elseif now - E.asked > M.HOLD_WAIT then
                why = 'the emote never started';
            else
                return 0;   -- not started yet
            end
        end
        if E.on and not why then
            local s = now - E.on + hop.LEAD;
            if s >= hop.END then
                why = 'over';
            else
                local sink = -hop.lift(s);
                if sink > 0.8 and raw > M.HOLD_GONE then why = ('the emote stopped (%+.3f, %.3f expected)'):format(raw, -sink);
                else return sink; end
            end
        end
    end
    E.done = true;
    if debug.on then debug.log('jump: the emote hold ends (%s)', why); end
    return 0;
end

---Writes the height: h along the arc, plus this frame's sink while the emote's hop is held.
local function put(r, h)
    local s = E and E.sink or 0;
    probe.setHeight(r, h + s);
    if E then
        E.applied = s;
        if E.done then E = nil; end
    end
end

---After the jump has landed, the hop held on to its end on the floor landed on (E.base).
local function holdTail()
    local r = E.r;
    local ent = probe.entity();
    if probe.playerIndex() ~= r.idx or ent:GetActorPointer(r.idx) ~= r.actor then E = nil; return; end
    E.sink = holdSink(ent:GetLocalPositionX(r.idx), ent:GetLocalPositionY(r.idx));
    put(r, E.base);
end

---Space: jumps, if standing on something and free to.
function M.press()
    if J then return false, 'already in the air'; end
    if M.busy() then return false, 'busy'; end
    if E then   -- the last jump's hop still held on the floor: let it go
        probe.setHeight(E.r, E.base);
        E = nil;
    end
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
        if M.HOLD then
            E = { r = r, v0 = probe.readFloat(r.actor + hop.OFF), asked = M.now(), x = r.x, y = r.y, sink = 0, applied = 0 };
        end
        M.command(M.EMOTE_CMD);
    end
    J = { r = r, base = r.h, start = r.h, g0 = onMap and g0 or nil, t0 = M.now() + (emote and M.LEAD or 0),
        last = r.h, x = r.x, y = r.y, pulls = 0, ride = 0, pushes = 0, traced = -1, emote = emote };
    -- the game's fall test, if it answers here: from the feet to a little below, it finds the floor
    J.game = M.landTest(r.x, r.h - 0.05, r.y, r.x, r.h + 0.2, r.y) ~= false;
    if not J.game then debug.log("jump: the game's fall test can't be asked: landing by the walking map"); end
    return true;
end

M.SETTLE = 200      -- yalms below that a jump ending in the air looks for a floor to settle on

local function stop(why, settle)
    if not J then return; end
    local ent = probe.entity();
    local h = ent:GetLocalPositionZ(J.r.idx) - (E and E.applied or 0);   -- along the arc
    if settle then
        -- not ended on a floor it found: idle, the game would leave it in the air; put it on the floor
        -- the game's fall test finds below, if any
        local x, y = ent:GetLocalPositionX(J.r.idx), ent:GetLocalPositionY(J.r.idx);
        local hit = M.landTest(x, h - 0.05, y, x, h + M.SETTLE, y);
        if hit and hit > h + 0.02 then
            put(J.r, hit);
            why = ('%s; settled %.3f down onto the floor'):format(why, hit - h);
            h = hit;
        end
    end
    debug.log('jump: landed (%s) at height %.3f', why, h);
    if E then
        if E.done then   -- the hold is over: back to the arc's height
            if E.applied ~= 0 then probe.setHeight(J.r, h); end
            E = nil;
        else
            E.base = h;   -- the hop (started or still to start) is held to its end here
        end
    end
    J = nil;
end

---Each scene: the height along the arc.
function M.frame()
    if not J then
        if E then holdTail(); end
        return;
    end
    local r = J.r;
    local ent = probe.entity();
    if probe.playerIndex() ~= r.idx or ent:GetActorPointer(r.idx) ~= r.actor then E = nil; return stop('character changed'); end
    local now = ent:GetLocalPositionZ(r.idx) - (E and E.applied or 0);   -- along the arc: less the hop's sink
    local t = M.now() - J.t0;
    local x, y = ent:GetLocalPositionX(r.idx), ent:GetLocalPositionY(r.idx);
    local moving = math.abs(x - J.x) + math.abs(y - J.y) > 0.001;
    if moving and E and E.applied ~= 0 then
        -- set off while held below the arc: what the game did to the height came from there, not the
        -- arc (a sunk character walking may be put back up onto the ground); the hold ends this frame
        now = J.last;
    end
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
    local px, py = J.x, J.y;
    J.x, J.y = x, y;
    if E then E.sink = holdSink(x, y); end
    if t <= 0 then   -- the emote's wind-up: still on the ground
        if E and (E.sink ~= 0 or E.applied ~= 0) then put(r, J.base); end
        return;
    end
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
        put(r, land);
        return stop(('down at %.3f after %.2f s, %d pulls down written over, %d pushes ridden'):format(land, t,
            J.pulls, J.pushes));
    end
    if t >= 2 * M.RISE and land == J.base then
        put(r, J.base);
        return stop(('arc done, %d pulls down written over, %d pushes ridden'):format(J.pulls, J.pushes));
    end
    put(r, h);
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
        debug.log('jump: t %.3f game %.3f arc %.3f floor %s xy %.2f,%.2f%s', t, now, h, hit and ('%.3f'):format(hit) or '-', x, y,
            E and E.sink ~= 0 and (' sink %.3f'):format(E.sink) or '');
    end
    if hit then
        put(r, hit);
        return stop(("on the game's floor at %.3f after %.2f s (%+.3f from the start), %d pulls down written over, %d pushes ridden"):format(
            hit, t, hit - J.start, J.pulls, J.pushes));
    end
    if h > J.start + M.FALL_MAX then
        return stop(("no floor within %d yalms below the start: the game's fall from here"):format(M.FALL_MAX), true);
    end
    put(r, h);
    J.last = h;
end

function M.unload()
    if J then probe.setHeight(J.r, J.base);
    elseif E and E.base then probe.setHeight(E.r, E.base); end
    J, E = nil, nil;
end

return M;
