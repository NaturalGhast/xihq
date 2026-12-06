--[[
* xifui - the portrait camera's maths: where to put the camera, and where to point it, so your character
* stands in front of it, whole, inside a given box of the screen (the open middle of the Character window).
* Pure Lua, so tests can load it.
*
* Axes as in modules.camera.orbit: X and Y across the ground, Z up.
--]]

local orbit = require('modules.camera.orbit');

local M = {};

M.FILL  = 0.84;   -- how much of the box's height the character fills
M.PITCH = 0.07;   -- the camera a little above the middle of the character, looking slightly down

local function norm(x, y, z)
    local l = math.sqrt(x * x + y * y + z * z);
    if l < 1e-9 then return 0, 0, 0; end
    return x / l, y / l, z / l;
end

---The camera for a portrait.
---@param o table { feet = {x,y,z}, height, yaw (the camera's angle around the character), rect = {x0,y0,x1,y1}
---  (screen pixels), sw, sh (screen size), px, py (the projection's _11 and _22), right (+1 or -1: which way
---  the screen's right is from the forward direction crossed with up), zoom (1 = whole character) }
---@return table position, table look-at point, number distance
function M.pose(o)
    local px = (o.px and o.px > 0.05) and o.px or 1.0;
    local py = (o.py and o.py > 0.05) and o.py or 1.33;
    local tanX, tanY = 1 / px, 1 / py;
    local r = o.rect;
    local hh = math.max(r[4] - r[2], 1);
    local h = o.height or 1.8;
    local mid = { x = o.feet.x, y = o.feet.y, z = o.feet.z + h * 0.5 };

    -- where the box's middle is on the screen, as a slope off the camera's axis
    local ndx = ((r[1] + r[3]) / 2) / o.sw * 2 - 1;
    local ndy = 1 - ((r[2] + r[4]) / 2) / o.sh * 2;
    local a, b = ndx * tanX, ndy * tanY;

    -- far enough that h takes FILL of the box: the screen shows 2 z tanY of height at depth z, and off the
    -- axis the character is that much less deep than it is far
    local d = h * o.sh / (M.FILL * hh * 2 * tanY) / (o.zoom or 1) * math.sqrt(1 + a * a + b * b);
    local pos = orbit.position(mid, o.yaw, M.PITCH, d);

    -- turn the camera off the character so it lands there: the character's middle must lie along
    -- f + a r + b u (r and u being the turned camera's right and up). Each round moves f by how far that
    -- line still misses the character; a few rounds settle it.
    local tx, ty, tz = norm(mid.x - pos.x, mid.y - pos.y, mid.z - pos.z);
    local fx, fy, fz = tx, ty, tz;
    local sgn = o.right or 1;
    for _ = 1, 8 do
        local rx, ry, rz = norm(fy, -fx, 0);                                        -- across, level
        local ux, uy, uz = ry * fz - rz * fy, rz * fx - rx * fz, rx * fy - ry * fx;  -- up
        rx, ry, rz = rx * sgn, ry * sgn, rz * sgn;
        local cx, cy, cz = norm(fx + a * rx + b * ux, fy + a * ry + b * uy, fz + a * rz + b * uz);
        fx, fy, fz = norm(fx + (tx - cx), fy + (ty - cy), fz + (tz - cz));
    end
    local look = { x = pos.x + fx * d, y = pos.y + fy * d, z = pos.z + fz * d };
    return pos, look, d;
end

---Which way the screen's right is, read from a view matrix (D3D, rows as vectors, FFXI's x, height-down, y):
---+1 if it is forward crossed with up as pose() takes it, -1 if the other way, nil if it can't be told.
function M.handedness(view)
    if not view then return nil; end
    local ok, sign = pcall(function ()
        local rx, ry, rz = view._11, view._31, -view._21;    -- the camera's right, Z up
        local fx, fy = view._13, view._33;                  -- its forward, across the ground
        local cx, cy = norm(fy, -fx, 0);
        local dot = cx * rx + cy * ry;
        if math.abs(dot) < 0.3 then return nil; end
        return dot > 0 and 1 or -1;
    end);
    return ok and sign or nil;
end

---Smooth 0..1.
function M.ease(t)
    t = math.max(0, math.min(1, t));
    return t * t * (3 - 2 * t);
end

function M.lerp(a, b, t)
    return { x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t, z = a.z + (b.z - a.z) * t };
end

return M;
