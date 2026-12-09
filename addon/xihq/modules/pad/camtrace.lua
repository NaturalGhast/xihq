--[[
* The pad's camera trace (debug only): while /xihq camtrace runs (camera.trace), one line a frame of what turned the
* camera: the stick, the frame's dt, the lock, and the yaw before and after each writer of it (the lock-on framing,
* camera.lockFrame; the stick, camera.padTurn), with the game's own view and what XIHQ wrote last. Wraps those two
* while it runs, and puts them back after.
]]--

local debug = require('lib.debug');

local M = {};

local real;     -- { lockFrame, padTurn } while wrapped
local rec;      -- this frame's: what each writer did

local function wrap(cam)
    real = { lockFrame = cam.lockFrame, padTurn = cam.padTurn };
    cam.lockFrame = function (dt)
        local y0 = cam.O.yaw;
        local r = real.lockFrame(dt);
        rec = rec or {};
        rec.dt, rec.lock0, rec.lock1 = dt, y0, cam.O.yaw;
        return r;
    end
    cam.padTurn = function (dt)
        local y0 = cam.O.yaw;
        local r = real.padTurn(dt);
        rec = rec or {};
        rec.pad0, rec.pad1, rec.padDid = y0, cam.O.yaw, r;
        return r;
    end
end

local function unwrap(cam)
    if not real then return; end
    cam.lockFrame, cam.padTurn = real.lockFrame, real.padTurn;
    real, rec = nil, nil;
end

local function d(a, b)
    if not a or not b then return 0; end
    local x = a - b;
    return math.atan2(math.sin(x), math.cos(x));
end

---Every pad tick (now: seconds; xiAt: when the pad's XInput state was last read; ax: the axes in use).
function M.frame(now, xiAt, ax)
    local cam = package.loaded['modules.camera.init'];
    if not cam then return; end
    local tracing = debug.on and cam.trace and cam.sys.now() < cam.trace;
    if not tracing then unwrap(cam); return; end
    if not real then wrap(cam); return; end   -- (the first frame: wrapped, from the next it logs)
    local r = rec or {};
    rec = nil;
    local O, lv = cam.O, cam.lockView;
    local okV, view = pcall(cam.viewAngle);   -- the way the game's camera looks now (its yaw + pi)
    local gameYaw = okV and view and math.atan2(math.sin(view + math.pi), math.cos(view + math.pi)) or nil;
    local okL, locked = pcall(cam.lockedOn);
    ax = ax or {};
    local F = cam.follow or {};
    local okT, tx, ty = pcall(cam.lockTarget);
    debug.log('padcam pos player %s orbit %s target %s lean %+.3f %+.3f back %.2f',
        F.lx and ('%.3f %.3f'):format(F.lx, F.ly) or '-', F.px and ('%.3f %.3f'):format(F.px, F.py) or '-',
        okT and tx and ('%.3f %.3f'):format(tx, ty) or '-', lv and lv.bx or 0, lv and lv.by or 0, lv and lv.back or 0);
    debug.log('padcam t %.3f dt %.4f xi %.3f rx %+.2f ry %+.2f lock %s/%s active %s yaw %.4f: lock %+.4f pad %+.4f%s wrote %s game %s (game-wrote %+.4f)',
        now, r.dt or -1, xiAt and (now - xiAt) or -1, ax.rx or 0, ax.ry or 0,
        tostring(okL and locked), tostring(lv and lv.on), tostring(O.active), O.yaw or 0,
        d(r.lock1, r.lock0), d(r.pad1, r.pad0), r.padDid and '' or ' (no pad turn)',
        O.wroteYaw and ('%.4f'):format(O.wroteYaw) or '-', gameYaw and ('%.4f'):format(gameYaw) or '-',
        d(gameYaw, O.wroteYaw));
end

return M;
