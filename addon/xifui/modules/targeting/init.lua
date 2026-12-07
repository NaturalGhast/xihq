--[[
* xifui - targeting as in a modern MMO: a click on someone targets them at once (xifui finds who is under
* the cursor itself rather than waiting on the game), Tab / Shift+Tab cycle the enemies in front of you,
* nearest first, and Esc (the game's own Cancel) lets go.
*
* A click on the one you already have targeted goes to the game, which acts on them (talks, attacks): the
* same as the game's own second click.
--]]

local imgui = require('imgui');
local ffi   = require('ffi');
local debug = require('lib.debug');
local okD3d, d3d8 = pcall(require, 'd3d8');

local M = { range = 30, enabled = true };

local VISIBLE, HIDDEN = 0x200, 0x4000;
local SPAWN_PC, SPAWN_NPC, SPAWN_MOB = 0x01, 0x02, 0x10;
local LAST = 0x8FF;

-- ---------------------------------------------------------------- the screen

local device;
local function getDevice()
    if device == nil and okD3d and d3d8 and type(d3d8.get_device) == 'function' then
        local ok, dev = pcall(d3d8.get_device);
        if ok then device = dev; end
    end
    return device;
end
local function pick(a, b) if type(a) == 'number' and b ~= nil then return b; end return a; end

---The camera's matrices and the screen size, read once per use (nil when not available).
function M.camera()
    local dev = getDevice();
    if dev == nil then return nil; end
    local view = pick(dev:GetTransform(ffi.C.D3DTS_VIEW));
    local proj = pick(dev:GetTransform(ffi.C.D3DTS_PROJECTION));
    local vp = pick(dev:GetViewport());
    if view == nil or proj == nil or vp == nil then return nil; end
    local io = imgui.GetIO();
    local cw, ch = io.DisplaySize.x, io.DisplaySize.y;
    return { view = view, proj = proj, vx = vp.X, vy = vp.Y, vw = vp.Width, vh = vp.Height,
        kx = (cw > 0 and vp.Width > 0) and cw / vp.Width or 1, ky = (ch > 0 and vp.Height > 0) and ch / vp.Height or 1 };
end

---Where a point of the world is on the window (client pixels), and how far in front of the camera it is.
---FFXI's world is x, height (negative is up), y: pass them in that order.
function M.project(cam, x, y, z)
    local v, p = cam.view, cam.proj;
    local vx = x * v._11 + y * v._21 + z * v._31 + v._41;
    local vy = x * v._12 + y * v._22 + z * v._32 + v._42;
    local vz = x * v._13 + y * v._23 + z * v._33 + v._43;
    local cx = vx * p._11 + vy * p._21 + vz * p._31 + p._41;
    local cy = vx * p._12 + vy * p._22 + vz * p._32 + p._42;
    local w  = vx * p._14 + vy * p._24 + vz * p._34 + p._44;
    if w <= 0.1 then return nil; end
    local sx = cam.vx + (cx / w + 1) * 0.5 * cam.vw;
    local sy = cam.vy + (1 - cy / w) * 0.5 * cam.vh;
    return sx * cam.kx, sy * cam.ky, w;
end

-- ---------------------------------------------------------------- who is where

local function mm() return AshitaCore:GetMemoryManager(); end

function M.current()
    local t = mm():GetTarget();
    if not t then return 0; end
    local idx = t:GetTargetIndex(t:GetIsSubTargetActive());
    return idx or 0;
end

function M.myIndex()
    local party = mm():GetParty();
    return party and party:GetMemberTargetIndex(0) or 0;
end

---Height of someone, for the box a click must land in (yalms).
local function height(ent, i, spawn)
    if bit.band(spawn, SPAWN_MOB) ~= 0 then
        local size = tonumber(ent:GetModelSize(i)) or 0;
        if size > 0 then return math.max(1.4, math.min(8, size * 2.2)); end
        return 2.4;
    end
    return 2.0;
end

M.UNSEEN = 8;   -- yalms: NPCs the game doesn't draw (an Auction Counter is part of the counter itself) are
                -- clickable this close

---Everyone drawn and targetable within reach: { index, x, y, z, h, dist, spawn, unseen }. unseen: also
---NPCs that aren't drawn (not hidden) within M.UNSEEN yalms.
function M.people(maxDist, mobsOnly, unseen)
    local ent = mm():GetEntity();
    local me = M.myIndex();
    if not ent or me == 0 then return {}; end
    local mx, my = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
    local list = {};
    for i = 0, LAST do
        local flags = ent:GetRenderFlags0(i);
        local spawn = flags and ent:GetSpawnFlags(i) or 0;
        local drawn = flags and bit.band(flags, VISIBLE) ~= 0 and bit.band(flags, HIDDEN) == 0;
        local npc = bit.band(spawn, SPAWN_PC + SPAWN_MOB) == 0 and bit.band(spawn, SPAWN_NPC) ~= 0;
        local hiddenNpc = unseen and not drawn and npc and flags ~= 0 and bit.band(flags, HIDDEN) == 0;
        if drawn or hiddenNpc then
            local isMob = bit.band(spawn, SPAWN_MOB) ~= 0;
            if (not mobsOnly or isMob) and bit.band(spawn, SPAWN_PC + SPAWN_NPC + SPAWN_MOB) ~= 0 then
                local name = ent:GetName(i);
                if name and name ~= '' then
                    local x, y, z = ent:GetLocalPositionX(i), ent:GetLocalPositionY(i), ent:GetLocalPositionZ(i);
                    local d = math.sqrt((x - mx) ^ 2 + (y - my) ^ 2);
                    local alive = not isMob or ((ent:GetHPPercent(i) or 0) > 0 and (ent:GetStatus(i) or 0) ~= 2 and (ent:GetStatus(i) or 0) ~= 3);
                    if d <= (drawn and maxDist or math.min(maxDist, M.UNSEEN)) and alive then
                        list[#list + 1] = { index = i, x = x, y = y, z = z, h = height(ent, i, spawn), dist = d, spawn = spawn,
                            unseen = not drawn or nil };
                    end
                end
            end
        end
    end
    return list;
end

---Of the boxes the point is in, the one nearest the camera; one drawn before one that isn't.
---boxes: { index, l, t, r, b, depth, unseen }.
function M.choose(boxes, px, py)
    local best;
    for _, b in ipairs(boxes) do
        if px >= b.l and px <= b.r and py >= b.t and py <= b.b then
            if not best or (best.unseen and not b.unseen)
                or (not b.unseen == not best.unseen and b.depth < best.depth) then best = b; end
        end
    end
    return best and best.index or nil;
end

---Screen boxes of the people given (their feet to the top of their head, a little wider than them).
function M.boxes(cam, people)
    local out = {};
    for _, e in ipairs(people) do
        local fx, fy, depth = M.project(cam, e.x, e.z, e.y);
        local hx, hy = M.project(cam, e.x, e.z - e.h, e.y);
        if fx and hx then
            local tall = math.max(fy - hy, 18);
            local half = math.max(tall * 0.32, 12);
            out[#out + 1] = { index = e.index, l = fx - half, r = fx + half, t = fy - tall - 4, b = fy + 6, depth = depth,
                sx = fx, sy = fy, unseen = e.unseen };
        end
    end
    return out;
end

---Who is under a point of the window (nil: nobody).
function M.at(px, py)
    local cam = M.camera();
    if not cam then return nil; end
    local idx = M.choose(M.boxes(cam, M.people(50, false, true)), px, py);
    if not idx and debug.on then   -- what was near: NPCs within 10 yalms and their flags
        local ent, me = mm():GetEntity(), M.myIndex();
        local mx, my = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
        for i = 0, LAST do
            local n = ent:GetName(i);
            if n and n ~= '' and i ~= me then
                local d = math.sqrt((ent:GetLocalPositionX(i) - mx) ^ 2 + (ent:GetLocalPositionY(i) - my) ^ 2);
                if d <= 10 then
                    debug.log('target: near %d %s: %.1f yalms, render %08X, spawn %X', i, n, d,
                        ent:GetRenderFlags0(i) or 0, ent:GetSpawnFlags(i) or 0);
                end
            end
        end
    end
    return idx;
end

function M.set(index)
    local t = mm():GetTarget();
    if t and index then t:SetTarget(index, true); end
end

-- ---------------------------------------------------------------- clicking

---A left click on the world (from mouselook, which holds clicks back until it knows they are not drags).
---True when xifui targeted someone (the game doesn't get the click).
function M.onClick(px, py)
    if not M.enabled then return false; end
    local ok, idx = pcall(M.at, px, py);
    if not ok then debug.log('target: click failed: %s', tostring(idx)); return false; end
    if not idx then debug.log('target: nobody at %d,%d', px, py); return false; end
    if idx == M.current() then
        -- The game answers a click on your target with its command menu. On an enemy that's in the way
        -- (attack and act from the hotbars); on an NPC or player it's how you talk or trade, so it stays.
        local spawn = mm():GetEntity():GetSpawnFlags(idx) or 0;
        if bit.band(spawn, SPAWN_MOB) ~= 0 then
            debug.log('target: %d is the target already (an enemy): click kept from the game', idx);
            return true;
        end
        debug.log('target: %d is the target already: the click goes to the game', idx);
        return false;
    end
    M.set(idx);
    debug.log('target: clicked %d', idx);
    return true;
end

local WM_LBUTTONDOWN, WM_LBUTTONUP = 0x201, 0x202;
local swallowUp = false;

---mouse, when mouselook is off: a press on someone targets them straight away.
function M.mouse(e, free)
    if e.message == WM_LBUTTONUP and swallowUp then
        swallowUp = false;
        e.blocked = true;
        return;
    end
    -- a right press on someone acts on them (talk, attack, a menu: modules/ui/interact)
    if e.message == 0x205 and M.swallowRUp then   -- WM_RBUTTONUP
        M.swallowRUp = false;
        e.blocked = true;
        return;
    end
    if e.message == 0x204 and M.enabled and free then   -- WM_RBUTTONDOWN
        local ok, taken = pcall(function () return require('modules.ui.interact').onRightClick(e.x, e.y); end);
        if ok and taken then
            e.blocked = true;
            M.swallowRUp = true;
        end
        return;
    end
    if e.message ~= WM_LBUTTONDOWN or not M.enabled or not free then return; end
    if M.onClick(e.x, e.y) then
        e.blocked = true;
        swallowUp = true;
    end
end

-- ---------------------------------------------------------------- Tab

---The next one in a list ordered nearest first, after the current one (dir 1) or before it (-1).
function M.nextIn(list, cur, dir)
    if #list == 0 then return nil; end
    local at;
    for k, e in ipairs(list) do if e.index == cur then at = k; break; end end
    if not at then return dir < 0 and list[#list].index or list[1].index; end
    local k = ((at - 1 + dir) % #list) + 1;
    return list[k].index;
end

---Tab: the next enemy on screen within range, nearest first.
function M.cycle(dir)
    local cam = M.camera();
    local list = {};
    for _, e in ipairs(M.people(M.range, true)) do
        local sx, sy = nil, nil;
        if cam then sx, sy = M.project(cam, e.x, e.z - e.h * 0.5, e.y); end
        local onScreen = not cam or (sx and sx >= 0 and sy >= 0 and sx <= cam.vw * cam.kx and sy <= cam.vh * cam.ky);
        if onScreen then list[#list + 1] = e; end
    end
    table.sort(list, function (a, b) return a.dist < b.dist; end);
    local idx = M.nextIn(list, M.current(), dir or 1);
    debug.log('target: Tab among %d enemies -> %s', #list, tostring(idx));
    if idx then M.set(idx); end
    return idx;
end

return M;
