--[[
* XIHQ - speech balloons hidden by the game's own depth (lib/scene: M.occlude, M.occSeen), where the game draws its
* walls, floors and people, not by the zone's collision mesh alone.
*
* Each frame the balloon module says which balloons it draws (M.want) and hands them over (M.flush); each gets a
* few points round its anchor (where its tail meets the speaker, over the head), spread across and up the screen
* and pulled a little toward the camera so the speaker's own head doesn't hide them. The DLL tests them at most
* twice a second. M.hidden(b): true or false from a fresh reading (most of its points hidden: hidden); nil when
* there is none (no DLL or an older one, scene drawing off, no depth now, the reading too old), and the balloon
* module decides by the mesh as before.
--]]

local M = {
    LIFT = 0.25,          -- yalms over the anchor's height the middle point sits
    SPREAD = 0.3,         -- yalms across (and up) to the others
    PULL = 0.3,           -- yalms toward the camera
    HIDDEN_BELOW = 0.4,   -- seen less than this share of its points: hidden
    PER = 5,              -- points a balloon
};

M.sys = {
    scene = function () return require('lib.scene'); end,
    camera = function () return require('modules.targeting.init').camera(); end,
    actor = function (i)
        local ok, a = pcall(function () return AshitaCore:GetMemoryManager():GetEntity():GetActorPointer(i); end);
        return ok and tonumber(a) or 0;
    end,
};

local wanted = {};

---A balloon drawn this frame: b.index its speaker; x, h, y their feet (as targeting.project takes them: x, height
---(negative up), y); top: how far over the feet its tail points; px, ph, py (optional): where the balloon is in the
---world (balloon.anchorAt: what its middle covers), used instead.
function M.want(b, x, h, y, top, px, ph, py)
    if not b or not b.index or type(x) ~= 'number' or type(h) ~= 'number' or type(y) ~= 'number' then return; end
    local w = { key = b.index, x = x, h = h, y = y, top = tonumber(top) or 2 };
    if type(px) == 'number' and type(ph) == 'number' and type(py) == 'number' then w.px, w.ph, w.py = px, ph, py; end
    wanted[#wanted + 1] = w;
end

---The camera's place (x, height, y) from its view matrix.
local function eye(v)
    local tx, ty, tz = v._41, v._42, v._43;
    return -(tx * v._11 + ty * v._12 + tz * v._13), -(tx * v._21 + ty * v._22 + tz * v._23),
        -(tx * v._31 + ty * v._32 + tz * v._33);
end

---The points for one balloon (offsets from its speaker's feet, in Direct3D's order: x, height, north).
function M.points(w, cam)
    local ax, ah, ay = w.x, w.h - w.top - M.LIFT, w.y;
    if w.px then ax, ah, ay = w.px, w.ph, w.py; end
    local rx, rh, ry = 1, 0, 0;
    if cam and cam.view then
        local v = cam.view;
        rx, rh, ry = v._11, v._21, v._31;
        local ex, eh, ey = eye(v);
        local dx, dh, dy = ex - ax, eh - ah, ey - ay;
        local len = math.sqrt(dx * dx + dh * dh + dy * dy);
        if len > 0.01 then
            local pull = math.min(M.PULL, len * 0.5);
            ax, ah, ay = ax + dx / len * pull, ah + dh / len * pull, ay + dy / len * pull;
        end
    end
    local S = M.SPREAD;
    local pts = {
        { 0, 0, 0 }, { rx * S, rh * S, ry * S }, { -rx * S, -rh * S, -ry * S }, { 0, -S, 0 }, { 0, S * 0.5, 0 },
    };
    local out = {};
    for i = 1, M.PER do
        local o = pts[i];
        out[i] = { ax + o[1] - w.x, ah + o[2] - w.h, ay + o[3] - w.y };
    end
    return out;
end

---Hands this frame's balloons over (once a frame, after M.want for each). Nothing when the depth can't be asked.
local NONE = {};   -- (a frame with no balloons: nothing made for it)
function M.flush()
    local list = wanted;
    if #list > 0 then wanted = {}; else list = NONE; end
    local okS, S = pcall(M.sys.scene);
    if not okS or not S or not S.occlude or not S.usable() then return false; end
    if #list == 0 then return S.occlude(NONE); end
    local cam = M.sys.camera();
    local probes = {};
    for _, w in ipairs(list) do
        if #probes + M.PER > (S.OCC_MAX or 64) then break; end
        local actor = M.sys.actor(w.key);
        for _, o in ipairs(M.points(w, cam)) do
            probes[#probes + 1] = { key = w.key, actor = actor, ax = w.x, ay = w.h, az = w.y, ox = o[1], oy = o[2], oz = o[3] };
        end
    end
    return S.occlude(probes);
end

---Whether the game's depth hides b's balloon: true, false, or nil when it can't say now.
function M.hidden(b)
    if not b or not b.index then return nil; end
    local okS, S = pcall(M.sys.scene);
    if not okS or not S or not S.occSeen then return nil; end
    local seen = S.occSeen(b.index);
    if seen == nil then return nil; end
    return seen < M.HIDDEN_BELOW;
end

return M;
