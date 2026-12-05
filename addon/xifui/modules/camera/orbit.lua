--[[
* xifui - camera orbit maths. Pure Lua, so tests can load it.
*
* The game stores the camera as a position and a point it looks at (FFXI axes: X and Y across the
* ground, Z up). Turning the camera means moving the position around the look-at point.
--]]

local M = {};

---The camera's angles around its look-at point.
---@return number yaw Angle across the ground (radians).
---@return number pitch Height angle: 0 level, positive above (radians).
---@return number dist Distance to the look-at point.
function M.angles(cam, focal)
    local vx, vy, vz = cam.x - focal.x, cam.y - focal.y, cam.z - focal.z;
    local dist = math.sqrt(vx * vx + vy * vy + vz * vz);
    if dist < 1e-6 then return 0, 0, 0; end
    local pitch = math.asin(math.max(-1, math.min(1, vz / dist)));
    return math.atan2(vy, vx), pitch, dist;
end

---The camera position for given angles.
function M.position(focal, yaw, pitch, dist)
    local c = math.cos(pitch);
    return {
        x = focal.x + dist * c * math.cos(yaw),
        y = focal.y + dist * c * math.sin(yaw),
        z = focal.z + dist * math.sin(pitch),
    };
end

---Turns the camera by dyaw / dpitch, keeping pitch between lo and hi.
---@return table position, number yaw, number pitch
function M.turn(cam, focal, dyaw, dpitch, lo, hi)
    local yaw, pitch, dist = M.angles(cam, focal);
    yaw = yaw + dyaw;
    pitch = math.max(lo, math.min(hi, pitch + dpitch));
    return M.position(focal, yaw, pitch, dist), yaw, pitch;
end

---The shortest signed difference between two angles.
function M.angleDiff(a, b)
    local d = (a - b) % (2 * math.pi);
    if d > math.pi then d = d - 2 * math.pi; end
    return d;
end

return M;
