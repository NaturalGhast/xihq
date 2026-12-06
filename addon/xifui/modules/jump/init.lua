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
*   - Where the ground is comes from the server's walking map (lib/navfloor): ground rising above the
*     arc ends the jump on it (no coming down inside a slope), and over lower ground the arc keeps falling
*     down to it. Boxes and other props aren't in that map; jumping from one, the arc ends where it began.
*   - While the character moves, the game sets the height itself every tick: back onto the ground, or
*     its fall. Pulls down are written over (that is what keeps a running jump in the air); a push up
*     means the game found a floor above the arc (a box top, a rising slope): the jump lands there.
*
* The game keeps height growing downwards: up is a smaller number.
--]]

local probe = require('modules.jump.probe');
local navfloor = require('lib.navfloor');
local debug = require('lib.debug');

local M = {
    HEIGHT = 1.5,   -- yalms at the top (about FFXIV's)
    RISE   = 0.35,  -- seconds up; as long again down
    LAND   = 'arc', -- 'arc': come down along the arc to the starting height; 'game': moving at the top,
                    -- let go there so the game's own fall finds the floor below (a box top, a ledge)
};

---Takes the jump settings (height, rise, land) from xifui's settings.
function M.configure(s)
    if not s then return; end
    M.HEIGHT = tonumber(rawget(s, 'height')) or M.HEIGHT;
    M.RISE = tonumber(rawget(s, 'rise')) or M.RISE;
    local land = rawget(s, 'land');
    if land == 'arc' or land == 'game' then M.LAND = land; end
end

-- Statuses a jump starts from: standing, fighting, on a chocobo.
local CAN_JUMP = { [0] = true, [1] = true, [5] = true };

local J;   -- { r, base, t0, last }

M.now = function () return os.clock(); end
M.busy = function () return false; end   -- set by xifui: true in an event or a menu

M.STEP = 0.3        -- ground this much above or below the start counts as higher or lower ground
M.REACH = 1.5       -- ground up to this far above the feet is ground underfoot (more is a roof)
M.FALL_MAX = 40     -- lower ground further down than this: the game's own fall takes over
M.ON_MAP = 0.8      -- a start within this of the map's ground is on it (else on a prop, e.g. a box)

---The ground under x, y for feet at h (seam for tests); nil when the zone has no map there.
M.ground = function (x, y, h)
    local ok, g = pcall(function ()
        local mesh = navfloor.forZone(probe.zone());
        if not mesh then return nil; end
        return navfloor.ground(mesh, x, y, h, M.REACH);
    end);
    return ok and g or nil;
end

---Height above the start t seconds in (a parabola: up for RISE, back to the start at 2 * RISE, and on
---down after that).
function M.arc(t)
    local T, H = M.RISE, M.HEIGHT;
    if t <= 0 then return 0; end
    local v0, g = 2 * H / T, 2 * H / (T * T);
    return v0 * t - 0.5 * g * t * t;
end

function M.jumping() return J ~= nil; end

---Space: jumps, if standing on something and free to.
function M.press()
    if J then return false, 'already in the air'; end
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
    J = { r = r, base = r.h, t0 = M.now(), last = r.h, x = r.x, y = r.y, pulls = 0, traced = -1,
        onMap = g0 ~= nil and math.abs(g0 - r.h) <= M.ON_MAP };
    debug.log('jump: from height %.3f (%d model copies), map ground %s%s', r.h, #r.actorOffs,
        g0 and ('%.3f'):format(g0) or 'none', J.onMap and '' or ' (not on it: a prop?)');
    return true;
end

local function stop(why)
    if J then debug.log('jump: landed (%s) at height %.3f', why, probe.entity():GetLocalPositionZ(J.r.idx)); end
    J = nil;
end

---Each scene: the height along the arc.
function M.frame()
    if not J then return; end
    local r = J.r;
    local ent = probe.entity();
    if probe.playerIndex() ~= r.idx or ent:GetActorPointer(r.idx) ~= r.actor then return stop('character changed'); end
    local now = ent:GetLocalPositionZ(r.idx);
    if now < J.last - 0.001 then
        J.last = now;
        return stop(('the game put it higher: a floor (%d pulls down written over)'):format(J.pulls));
    end
    if now > J.last + 0.001 then J.pulls = J.pulls + 1; end
    local t = M.now() - J.t0;
    local x, y = ent:GetLocalPositionX(r.idx), ent:GetLocalPositionY(r.idx);
    local moving = math.abs(x - J.x) + math.abs(y - J.y) > 0.001;
    J.x, J.y = x, y;
    if M.LAND == 'game' and t >= M.RISE and moving then
        return stop("let go at the top, moving: the game's fall from here");
    end
    -- where this jump comes down: the start, ground rising above it, or (from the map's ground) lower ground
    local land = J.base;
    local g = M.ground(x, y, J.last);
    if g then
        if g < J.base - M.STEP then land = g;
        elseif J.onMap and g > J.base + M.STEP and g - J.base <= M.FALL_MAX then land = g; end
    end
    local h = J.base - M.arc(t);
    if debug.on and t - J.traced >= 0.03 then
        J.traced = t;
        debug.log('jump: t %.3f game %.3f arc %.3f land %.3f ground %s xy %.2f,%.2f', t, now, h, land,
            g and ('%.3f'):format(g) or '-', x, y);
    end
    if h >= land then   -- down to the ground (up is smaller)
        probe.setHeight(r, land);
        return stop(('down at %.3f after %.2f s, %d pulls down written over'):format(land, t, J.pulls));
    end
    if t >= 2 * M.RISE and land == J.base then
        probe.setHeight(r, J.base);
        return stop(('arc done, %d pulls down written over'):format(J.pulls));
    end
    probe.setHeight(r, h);
    J.last = h;
end

function M.unload()
    if J then probe.setHeight(J.r, J.base); end
    J = nil;
end

return M;
