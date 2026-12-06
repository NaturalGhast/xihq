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
*   - While the character moves, the game sets the height itself every tick: back onto the ground, or
*     its fall. Pulls down are written over (that is what keeps a running jump in the air); a push up
*     means the game found a floor above the arc (a box top, a rising slope): the jump lands there.
*
* The game keeps height growing downwards: up is a smaller number.
--]]

local probe = require('modules.jump.probe');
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

---Height above the start t seconds in (a parabola: up for RISE, down for RISE).
function M.arc(t)
    local T, H = M.RISE, M.HEIGHT;
    if t <= 0 or t >= 2 * T then return 0; end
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
    J = { r = r, base = r.h, t0 = M.now(), last = r.h, x = r.x, y = r.y, pulls = 0 };
    debug.log('jump: from height %.3f (%d model copies)', r.h, #r.actorOffs);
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
    if t >= 2 * M.RISE then
        probe.setHeight(r, J.base);
        return stop(('arc done, %d pulls down written over'):format(J.pulls));
    end
    local h = J.base - M.arc(t);
    probe.setHeight(r, h);
    J.last = h;
end

function M.unload()
    if J then probe.setHeight(J.r, J.base); end
    J = nil;
end

return M;
