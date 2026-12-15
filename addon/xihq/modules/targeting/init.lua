--[[
* XIHQ - targeting as in a modern MMO: a click on someone targets them at once (XIHQ finds who is under
* the cursor itself rather than waiting on the game), Tab / Shift+Tab cycle what's in front of you, nearest
* first, of what your Tab filter picks (Ctrl+Tab: the second filter), and Esc (the game's own Cancel) lets go.
*
* A click on the one you already have targeted goes to the game, which acts on them (talks, attacks): the
* same as the game's own second click.
*
* A right CLICK acts on someone (modules/ui/interact); a right DRAG turns the camera. With mouselook on the
* camera tells the two apart; with it off, M.mouse does (the game gets a drag's press late, once it moved).
* Where XIHQ's picking finds nobody (doors, gates, lifts: drawn as part of the zone) the game picks:
* M.gameClick gives it a left click there, and M.passing lets that click by XIHQ's own mouse handling.
--]]

local imgui = require('imgui');
local ffi   = require('ffi');
local debug = require('lib.debug');
local okD3d, d3d8 = pcall(require, 'd3d8');

local M = { range = 30, enabled = true };

---Settings from before 0.9.5.4: "Tab cycles targets" (ui.tab_target) off is "Use the game's targeting" (ui.game_target)
---on, once: the old setting is then back at its default (true), which means nothing now. s: the whole settings.
function M.migrate(s)
    local u = type(s) == 'table' and rawget(s, 'ui') or nil;
    if type(u) ~= 'table' or rawget(u, 'tab_target') ~= false then return; end
    u.game_target, u.tab_target = true, true;
end

---The targeting settings in a line (/xihq target game|tabself|padself). u: the ui settings.
function M.describe(u)
    local function on(k) return type(u) == 'table' and rawget(u, k) == true; end
    if on('game_target') then return "Targeting: the game's own (Tab, D-pad left / right)."; end
    return ("Targeting: XIHQ's, by screen side. Nothing targeted, Tab starts on %s, the D-pad on %s."):format(
        on('tab_self') and 'you' or 'the nearest', on('pad_self') and 'you' or 'the nearest');
end

---Whether a click in the world may land on your own character (xihq.lua reads ui.click_self).
function M.selfClick() return true; end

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

local CELLS = { '_11', '_12', '_13', '_14', '_21', '_22', '_23', '_24', '_31', '_32', '_33', '_34',
    '_41', '_42', '_43', '_44' };
---Whether a matrix holds only real numbers. (A NaN read from the game can come back as some other Lua value
---under LuaJIT, true or nil, and break whatever does sums with it later.)
function M.sane(m)
    for _, k in ipairs(CELLS) do
        local v = m[k];
        if type(v) ~= 'number' or v ~= v or v > 1e15 or v < -1e15 then return false; end
    end
    return true;
end

---A matrix's cells copied into a table of plain numbers, or nil when one isn't a real number. (Read once: the
---device's matrix may be the game's live one, written again between two reads of it, as just after a load.)
local function copyCells(m, t)
    for i = 1, #CELLS do
        local k = CELLS[i];
        local v = m[k];
        if type(v) ~= 'number' or v ~= v or v > 1e15 or v < -1e15 then return nil; end
        t[k] = v;
    end
    return t;
end
function M.copy(m)
    if m == nil then return nil; end
    local okV, t = pcall(copyCells, m, {});   -- (one pcall for the whole: a cell that can't be read, none)
    return okV and t or nil;
end

-- (tests: the device and the transform ids)
M.camSys = { device = function () return getDevice(); end, ts = function (name) return ffi.C[name]; end };

-- The camera read once a frame while XIHQ draws (M.frameBegin and M.frameEnd round d3d_present's work: the
-- device's matrices don't change in it), every ask getting the same table; outside it, read at each ask.
local camKeep, camKept = false, nil;
function M.frameBegin() camKeep, camKept = true, nil; end
function M.frameEnd() camKeep, camKept = false, nil; end

local function readCamera()
    local dev = M.camSys.device();
    if dev == nil then return nil; end
    local view = M.copy(pick(dev:GetTransform(M.camSys.ts('D3DTS_VIEW'))));
    local proj = M.copy(pick(dev:GetTransform(M.camSys.ts('D3DTS_PROJECTION'))));
    local vp = pick(dev:GetViewport());
    if view == nil or proj == nil or vp == nil then return nil; end   -- (a frame with a NaN in them: none this frame)
    local io = imgui.GetIO();
    local cw, ch = io.DisplaySize.x, io.DisplaySize.y;
    return { view = view, proj = proj, vx = vp.X, vy = vp.Y, vw = vp.Width, vh = vp.Height,
        kx = (cw > 0 and vp.Width > 0) and cw / vp.Width or 1, ky = (ch > 0 and vp.Height > 0) and ch / vp.Height or 1 };
end

---The camera's matrices and the screen size (nil when not available): read once a frame while XIHQ draws, else
---once per ask. Read it, never change it.
function M.camera()
    if camKeep and camKept ~= nil then return camKept or nil; end
    local cam = readCamera();
    if camKeep then camKept = cam or false; end
    return cam;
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
    return require('lib.gametarget').target(mm():GetTarget());
end

function M.myIndex()
    local party = mm():GetParty();
    return party and party:GetMemberTargetIndex(0) or 0;
end

M.BONES_TOP = 0.15;   -- yalms over the topmost bone a click box reaches (the head's bone is under hair, a hat)
M.BONES_LOW = 0.1;    -- yalms under the lowest bone of something hovering

---Where someone's body is from their bones (lib.bones): top, low (yalms over the feet), reach; nil when the
---bones can't be read.
function M.shape(i, x, y, z)
    local ok, ex = pcall(function ()
        local B = require('lib.bones');
        return B.extents(B.get(i), x, y, z);
    end);
    if not ok or not ex then return nil; end
    return { top = ex.top + M.BONES_TOP, low = ex.low > 0 and math.max(0, ex.low - M.BONES_LOW) or 0, reach = ex.reach };
end

---Height of someone, for the box a click must land in (yalms), when their bones can't be read.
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

M.DOOR_H = 3.2;   -- yalms: a door's box (door-like NPCs are drawn as part of the zone; see M.doorLike)

---Whether an NPC's name is a door's, gate's or lift's: the zone's own pieces are named _xyz (the client
---shows their own names). Not a name of blanks: those are scenery and the like (Southern San d'Oria's 1822, at
---a tree), no target of XIHQ's clicks (M.named).
function M.doorLike(name)
    return type(name) == 'string' and name:sub(1, 1) == '_';
end

---Whether a name is one XIHQ's clicks may target: anything but empty or blanks.
function M.named(name)
    return type(name) == 'string' and name:match('%S') ~= nil;
end

---Everyone drawn and targetable within reach: { index, x, y, z, h, dist, spawn, unseen }. unseen: also
---NPCs that aren't drawn (not hidden) within M.UNSEEN yalms (or within that many yalms, given a number).
function M.people(maxDist, mobsOnly, unseen)
    local unseenDist = type(unseen) == 'number' and unseen or M.UNSEEN;
    local ent = mm():GetEntity();
    local me = M.myIndex();
    if not ent or me == 0 then return {}; end
    local mx, my, mz = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me), ent:GetLocalPositionZ(me) or 0;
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
                -- (none with no name or one of blanks: scenery and the like; the Mog House's exit is no entity)
                if M.named(name) then
                    local x, y, z = ent:GetLocalPositionX(i), ent:GetLocalPositionY(i), ent:GetLocalPositionZ(i);
                    local d = math.sqrt((x - mx) ^ 2 + (y - my) ^ 2);
                    local alive = not isMob or ((ent:GetHPPercent(i) or 0) > 0 and (ent:GetStatus(i) or 0) ~= 2 and (ent:GetStatus(i) or 0) ~= 3);
                    if d <= (drawn and maxDist or math.min(maxDist, unseenDist)) and alive then
                        local door = npc and M.doorLike(name) or nil;
                        -- the box round the body: by kind, from the ground (a mob's from its model size). Not
                        -- from the bones: reading everyone's near you cost frames in a crowd (/xihq perf, retail:
                        -- spikes of 10-30 ms). A body bigger than its box is the game's pick (interact.viaGame).
                        local dz = (z or 0) - mz;   -- (height: negative is up, so dz > 0 is below you)
                        list[#list + 1] = { index = i, x = x, y = y, z = z,
                            h = (door and M.DOOR_H) or height(ent, i, spawn),
                            dist = d, dz = dz, dist3 = math.sqrt(d * d + dz * dz),
                            spawn = spawn, unseen = not drawn or nil, door = door };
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

---Screen boxes of the people given (the bottom of their body, their feet unless they hover, to its top; a little
---wider than them, or as wide as their bones reach).
function M.boxes(cam, people)
    local out = {};
    for _, e in ipairs(people) do
        local low = e.low or 0;
        local fx, fy, depth = M.project(cam, e.x, e.z - low, e.y);
        local hx, hy = M.project(cam, e.x, e.z - e.h, e.y);
        if fx and hx then
            local tall = math.max(fy - hy, 18);
            local half = math.max(tall * (e.door and 0.45 or 0.32), 12);
            if e.reach then   -- (a long, low creature: as wide as its bones reach)
                half = math.max(half, e.reach * math.max(0, fy - hy) / math.max(0.1, e.h - low));
            end
            -- a door's box gives way to anyone standing in it (unseen: loses to the drawn)
            out[#out + 1] = { index = e.index, l = fx - half, r = fx + half, t = fy - tall - 4, b = fy + 6, depth = depth,
                sx = fx, sy = fy, unseen = (e.unseen or e.door) and true or nil };
        end
    end
    return out;
end

---Who is under a point of the window (nil: nobody). people: a list from M.people to use (the hover cursor
---keeps one a moment); quiet: no "near" lines in the debug log on a miss.
---
---Your own character is skipped unless M.selfClick() (ui.click_self): a click there lands on whoever is behind
---you. The party list, F1, <me> and Tab don't come here.
---withSelf: your own character counts whatever M.selfClick says (a right-click with ui.rclick_self on).
function M.at(px, py, people, quiet, withSelf)
    local cam = M.camera();
    if not cam then return nil; end
    local boxes = M.boxes(cam, people or M.people(50, false, true));
    local okS, mine = pcall(M.selfClick);
    if okS and not mine and not withSelf then
        local me = M.myIndex();
        for k = #boxes, 1, -1 do if boxes[k].index == me then table.remove(boxes, k); end end
    end
    local idx = M.choose(boxes, px, py);
    if not idx and debug.on and not quiet then   -- what was near: NPCs within 10 yalms and their flags
        local ent, me = mm():GetEntity(), M.myIndex();
        local mx, my = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
        for i = 0, LAST do
            local n = ent:GetName(i);
            if n and (n ~= '' or (ent:GetRenderFlags0(i) or 0) ~= 0) and i ~= me then   -- nameless ones too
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

M.NEAR_DIST, M.NEAR_PX = 30, 40;   -- yalms, and pixels of slack: M.near's reach

---Whether anyone or anything is near a point of the window, loosely: any named entity the game has (drawn
---or not, but not hidden) within M.NEAR_DIST yalms whose door-sized box, widened by M.NEAR_PX, holds it.
---A click the game picks with lands on nothing otherwise (its command menu): interact.viaGame asks first.
---Returns the nearest such index, or nil. slack: pixels of slack (M.NEAR_PX unless given).
function M.near(px, py, slack)
    slack = slack or M.NEAR_PX;
    local cam = M.camera();
    if not cam then return nil; end
    local ent, me = mm():GetEntity(), M.myIndex();
    if not ent or me == 0 then return nil; end
    local mx, my = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
    local best, bestDepth;
    for i = 0, LAST do
        local flags = ent:GetRenderFlags0(i) or 0;
        if i ~= me and flags ~= 0 and bit.band(flags, HIDDEN) == 0 then
            local n = ent:GetName(i);
            if n and (n ~= '' or bit.band(ent:GetSpawnFlags(i) or 0, SPAWN_PC + SPAWN_MOB) == 0) then   -- a nameless NPC: a door
                local x, y, z = ent:GetLocalPositionX(i), ent:GetLocalPositionY(i), ent:GetLocalPositionZ(i);
                if (x - mx) ^ 2 + (y - my) ^ 2 <= M.NEAR_DIST ^ 2 then
                    local fx, fy, depth = M.project(cam, x, z, y);
                    -- (by kind, as M.people: no bones read for everyone near)
                    local hx, hy = M.project(cam, x, z - math.max(M.DOOR_H, height(ent, i, ent:GetSpawnFlags(i) or 0)), y);
                    if fx and hx then
                        local tall = math.max(fy - hy, 18);
                        local half = math.max(tall * 0.6, 12) + slack;
                        if px >= fx - half and px <= fx + half and py >= fy - tall - slack and py <= fy + slack
                            and (not bestDepth or depth < bestDepth) then
                            best, bestDepth = i, depth;
                        end
                    end
                end
            end
        end
    end
    return best;
end

---A door (gate, lift: an _xyz name) a little around a point where XIHQ's own box missed: a door is drawn as part
---of the zone, where its entity's spot may not be the middle of what's drawn. M.near's box with no slack (a click
---on open ground beside it isn't on it). Index or nil.
function M.doorNear(px, py)
    local ok, idx = pcall(M.near, px, py, 0);
    if not ok or not idx then return nil; end
    local okN, n = pcall(function () return mm():GetEntity():GetName(idx); end);
    if okN and M.doorLike(n) then return idx; end
    return nil;
end

---/xihq entities [yalms]: every entity slot within reach that holds anything (a name, render or spawn flags),
---whatever XIHQ's clicks make of it: to find what a click misses (a door that's no ordinary NPC). Lines.
function M.dump(range)
    range = tonumber(range) or 15;
    local ent, me = mm():GetEntity(), M.myIndex();
    local out = {};
    if not ent or me == 0 then return out; end
    local mx, my, mz = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me), ent:GetLocalPositionZ(me);
    for i = 0, LAST do
        local n = ent:GetName(i);
        local flags, spawn = ent:GetRenderFlags0(i) or 0, ent:GetSpawnFlags(i) or 0;
        if i ~= me and ((n and n ~= '') or flags ~= 0 or spawn ~= 0) then
            local x, y, z = ent:GetLocalPositionX(i), ent:GetLocalPositionY(i), ent:GetLocalPositionZ(i);
            local d = math.sqrt((x - mx) ^ 2 + (y - my) ^ 2);
            if d <= range then
                local okS, sid = pcall(function () return ent:GetServerId(i); end);
                local okT, st = pcall(function () return ent:GetStatus(i); end);
                out[#out + 1] = ('%d (0x%03X) "%s": %.1f yalms (height %+.1f), render %08X, spawn %X, status %s, server id %08X'):format(
                    i, i, tostring(n), d, (z or 0) - (mz or 0), flags, spawn, okT and tostring(st) or '?', okS and sid or 0);
            end
        end
    end
    return out;
end

---Whether you're in a Mog House (the zone-in said so: modules/ui/zoning). Its exit door is no entity: only the
---game's own pick finds it.
M.MOG_DELAY = 0.1;   -- seconds after a left click its click for the game's pick is sent (in a Mog House)

function M.inMogHouse()
    local ok, z = pcall(require, 'modules.ui.zoning');
    return ok and z.mog == true;
end

---In a Mog House with the room loaded (not between zones): its door can be Tabbed to.
function M.doorReady()
    if not M.inMogHouse() then return false; end
    local ok, z = pcall(require, 'modules.ui.zoning');
    local okZ, zoning = pcall(function () return ok and z.zoning and z.zoning(); end);
    return not (okZ and zoning);
end

---Whether an index is something XIHQ knows as an entity (a name or a server id): not the game's own picks,
---such as the Mog House's door.
function M.known(idx)
    if not idx or idx == 0 then return false; end
    local ok, n, sid = pcall(function () local e = mm():GetEntity(); return e:GetName(idx), e:GetServerId(idx); end);
    return ok and ((n ~= nil and n ~= '') or (tonumber(sid) or 0) ~= 0);
end

---Whether the game has a target of its own that isn't an entity: in a Mog House, its door. Its target index
---stays 0, but its target window (targetwi) is open: among its menus, never the one with the focus (XIHQ
---doesn't draw it). (In game: 2026-12-07.)
M.gameMenu = function () return require('lib.gamestate').menu(); end
M.targetWindowUp = function ()
    for _, m in ipairs(require('lib.nativehide').menus()) do
        if m.name == 'targetwi' then return true; end
    end
    return false;
end
function M.gameTargetOwn()
    if not M.inMogHouse() or M.current() ~= 0 then M.ownSeen = nil; return false; end
    local ok, up = pcall(M.targetWindowUp);
    local own = ok and up == true;
    if own and not M.ownSeen and debug.on then pcall(function () debug.log('target: the game\'s own: %s', M.gameOwnText()); end); end
    M.ownSeen = own or nil;
    return own;
end

---What the game says about its own target (the Mog House door): its target window's name, the arrow's place, the
---entity pointer in its slot 0. For /xihq target info and the log (research: the door as a target).
function M.gameOwnText()
    local t = mm():GetTarget();
    local parts = {};
    local function add(k, f) local ok, v = pcall(f); parts[#parts + 1] = ('%s=%s'):format(k, ok and tostring(v) or '?'); end
    add('window', function () return t:GetWindowName(); end);
    add('last', function () return t:GetLastTargetName(); end);
    add('lastIndex', function () return t:GetLastTargetIndex(); end);
    add('entity0', function () return ('%X'):format(t:GetEntityPointer(0)); end);
    add('windowEntity', function () return ('%X'):format(t:GetWindowEntityPointer()); end);
    add('arrow', function () return ('%.2f,%.2f,%.2f'):format(t:GetArrowPositionX(0), t:GetArrowPositionZ(0), t:GetArrowPositionY(0)); end);
    add('active', function () return t:GetIsActive(0); end);
    add('myroom', function () return ('%X'):format(t:GetMyroomCallback()); end);
    add('sub', function () return t:GetIsSubTargetActive(); end);
    add('arrowUp', function () return t:GetIsArrowActive(0); end);
    -- the game's target window (targetwindow_t): its arrow's place on screen, m_AnkX/Y at +0xBC (Ashita's SDK)
    add('rawWindow', function ()
        local w = t:GetRawStructureWindow();
        local a = tonumber(w) or (type(w) == 'cdata' and tonumber(ffi.cast('uintptr_t', w))) or nil;
        if not a or a == 0 then
            local f = function (k) local ok, v = pcall(function () return w[k]; end); return ok and tostring(v) or '?'; end
            return ('ank %s,%s num %s sub %s,%s loaded %s'):format(f('m_AnkX'), f('m_AnkY'), f('m_AnkNum'), f('m_SubAnkX'),
                f('m_SubAnkY'), f('IsWindowLoaded'));
        end
        local r16 = function (o) return ashita.memory.read_int16(a + o); end
        return ('%X ank %d,%d num %d sub %d,%d loaded %d'):format(a, r16(0xBC), r16(0xBE), ashita.memory.read_uint8(a + 0xBA),
            r16(0xC0), r16(0xC2), ashita.memory.read_uint8(a + 0x6C));
    end);
    add('screen', function ()
        local io = imgui.GetIO();
        return ('%dx%d'):format(io.DisplaySize.x, io.DisplaySize.y);
    end);
    return table.concat(parts, ' ');
end

-- The Mog House's door is no entity (drawn as part of the room): XIHQ can't target it, but the game's own Tab can
-- ("Door: Back to Town": its target index 0 with its target window up, M.gameTargetOwn). In a Mog House, Tab and the
-- pad's D-pad go through the Door after everyone else; landing on it presses the game's Tab, a press at a time, until
-- the game has its door (from the Moogle, one). It is the only way out besides the door's own click: nothing of
-- XIHQ's asks or leaves. Not while the room loads (the game's Tab finds no door yet). In game 2026-12-09: XIHQ's
-- Tab to the Moogle, then the game's Tab: "Door: Back to Town".
M.DOOR = -1;          -- the door in the lists (never given to the game)
M.DOOR_TAPS = 3;      -- the game's Tab, at most this many presses
M.DOOR_EVERY = 0.25;  -- seconds between them (a press takes the game a few frames)
M.gameTab = function () return false; end   -- set by XIHQ: a Tab press for the game (keys.tap)
M.clock = function () return os.clock(); end

function M.set(index)
    if index == M.DOOR then
        if M.gameTargetOwn() then return; end   -- the game has it already
        M.doorTab = { taps = 0, next = M.clock(), cur = M.current() };
        debug.log("target: the Mog House door: the game's Tab");
        M.tickDoor();
        return;
    end
    M.doorTab = nil;
    local t = mm():GetTarget();
    if t and index then t:SetTarget(index, true); end
end

---Each frame: the game's Tab, pressed for the door until the game has it (or gives up: the door isn't in front of
---you, as for the game's own Tab).
function M.tickDoor()
    local d = M.doorTab;
    if not d then return; end
    if M.gameTargetOwn() then
        M.doorTab = nil;
        local okN, n = pcall(M.gameOwnName);
        debug.log('target: the Mog House door: the game has it (%s, %d presses)', okN and tostring(n) or '?', d.taps);
        return;
    end
    local now = M.clock();
    if now < d.next then return; end
    if d.taps >= M.DOOR_TAPS then
        M.doorTab = nil;
        debug.log("target: the Mog House door: the game's Tab didn't reach it (%d presses)", d.taps);
        return;
    end
    d.taps, d.next = d.taps + 1, now + M.DOOR_EVERY;
    pcall(M.gameTab);
end

---The name the game gives its own target (the door: "Door: Back to Town"), or nil when it has none of its own.
function M.gameOwnName()
    if not M.gameTargetOwn() then return nil; end
    local ok, n = pcall(function () return mm():GetTarget():GetWindowName(); end);
    if ok and type(n) == 'string' and n ~= '' then return n; end
    return 'Door';
end

---Where Tab and the pad count from: the door when the game has it, else the target.
function M.cycleCurrent()
    if M.gameTargetOwn() then return M.DOOR; end
    return M.current();
end

-- ---------------------------------------------------------------- clicking

---A left click on the world (from mouselook, which holds clicks back until it knows they are not drags).
---True when XIHQ targeted someone (the game doesn't get the click).
function M.onClick(px, py)
    M.clickedNobody = false;
    if not M.enabled then return false; end
    local ok, idx = pcall(M.at, px, py);
    if not ok then debug.log('target: click failed: %s', tostring(idx)); return false; end
    if not idx then
        idx = M.doorNear(px, py);
        if idx then debug.log('target: a door near %d,%d: %d', px, py, idx); end
    end
    if not idx and M.inMogHouse() then
        -- the Mog House's door is no entity: the game's pick targets it. Not when the game's target is already
        -- one of its own (the door): a click there would be its confirm, which is the right-click's.
        local cur = M.current();
        if M.gameTargetOwn() then
            debug.log('target: Mog House: the door is the game\'s target already: click kept (open it with a right-click)');
            return true;
        end
        if cur == 0 or M.known(cur) then
            debug.log('target: Mog House: nobody XIHQ sees at %d,%d: the game picks (its door); target now %d', px, py, cur);
            -- The game picks at the mouse position it took from a move in an earlier frame, not at the click's: a
            -- move there now, the click a moment later (interact.tick, M.MOG_DELAY). Without the move it picked
            -- wherever the game last had the mouse (in game 2026-12-09: 0 of 4 real clicks; with it, 10 of 10).
            M.post(0x200, 0, px, py);
            M.mogPick = { before = cur, x = px, y = py, at = os.clock() + M.MOG_DELAY, till = os.clock() + M.MOG_DELAY + 0.5 };
            return true;
        end
        debug.log('target: Mog House: the game\'s own target (%d) is had already: click kept (open it with a right-click)', cur);
        return true;
    end
    if not idx then
        debug.log('target: nobody at %d,%d', px, py);
        M.clickedNobody = true;   -- (the game would take it as Enter: its command menu)
        return false;
    end
    if idx == M.current() then
        -- A left click only targets: the game takes a click on its target as confirm (talk, open, attack, its
        -- command menu), and acting is the right-click's (modules/ui/interact). So it's kept from the game.
        debug.log('target: %d is the target already: click kept from the game (acting is a right-click)', idx);
        return true;
    end
    M.set(idx);
    debug.log('target: clicked %d', idx);
    return true;
end

local WM_MOUSEMOVE, WM_LBUTTONDOWN, WM_LBUTTONUP, WM_RBUTTONDOWN, WM_RBUTTONUP = 0x200, 0x201, 0x202, 0x204, 0x205;
local WM_LBUTTONDBLCLK, WM_RBUTTONDBLCLK = 0x203, 0x206;
local swallowUp = false;

-- ---------------------------------------------------------------- messages XIHQ gives the game

pcall(ffi.cdef, 'int PostMessageA(void* hwnd, uint32_t msg, uintptr_t wparam, intptr_t lparam);');

M.sys = {};
M.sys.post = function (msg, wparam, x, y)
    local hwnd = ffi.cast('void*', AshitaCore:GetProperties():GetFinalFantasyHwnd());
    local lp = bit.bor(bit.lshift(bit.band(y, 0xFFFF), 16), bit.band(x, 0xFFFF));
    ffi.C.PostMessageA(hwnd, msg, wparam, lp);
end;
M.sys.now = os.clock;

local passing = {};   -- { msg, x, y, till }: posted by XIHQ, to go straight to the game

---Posts a mouse message to the game window at client point x, y, which XIHQ's own mouse handling lets by.
function M.post(msg, wparam, x, y)
    passing[#passing + 1] = { msg = msg, x = x, y = y, till = M.sys.now() + 1 };
    M.sys.post(msg, wparam, x, y);
end

---A left click for the game at client point x, y: the game picks what's there (it targets it, or acts on
---it when it's the target already).
function M.gameClick(x, y)
    M.post(WM_LBUTTONDOWN, 1, x, y);
    M.post(WM_LBUTTONUP, 0, x, y);
end

---True for a message XIHQ posted itself (M.post): it goes to the game untouched (called first in XIHQ's
---mouse event).
function M.passing(e)
    if #passing == 0 then return false; end
    local now, hit = M.sys.now(), false;
    for k = #passing, 1, -1 do
        local p = passing[k];
        if now > p.till then
            table.remove(passing, k);
        elseif not hit and p.msg == e.message and p.x == e.x and p.y == e.y then
            table.remove(passing, k);
            hit = true;
        end
    end
    return hit;
end

M.DRAG_PX, M.RCLICK_TIME = 6, 0.4;   -- as the camera's: a right press that moves or is held is a drag
local rpress;   -- a right press held from the game until it's clear whether it's a click or a drag

---xihq off (classic mode): a right press held back, or a click's release to swallow, is forgotten.
function M.reset() rpress, swallowUp = nil, false; end

---mouse, when mouselook is off: a press on someone targets them straight away; a right click acts on them.
function M.mouse(e, free)
    if e.message == WM_LBUTTONUP and swallowUp then
        swallowUp = false;
        e.blocked = true;
        return;
    end
    -- A right click acts on what's there (talk, open, attack, a menu: modules/ui/interact). Its press waits:
    -- let go at once, it's a click; moved, it's a drag, and nothing (the game's drag-to-spin is off with XIHQ
    -- on: modules/camera/native). A double click's second press is a press.
    if e.message == WM_RBUTTONDOWN or e.message == WM_RBUTTONDBLCLK then
        rpress = nil;
        if not M.enabled or not free then return; end
        rpress = { x = e.x, y = e.y, t = M.sys.now() };
        e.blocked = true;
        return;
    end
    if e.message == WM_MOUSEMOVE and rpress and not rpress.drag then
        local dx, dy = (e.x or rpress.x) - rpress.x, (e.y or rpress.y) - rpress.y;
        if dx * dx + dy * dy >= M.DRAG_PX * M.DRAG_PX then
            rpress = { drag = true };   -- (its release kept too)
            debug.log('target: right drag: not a click');
        end
        return;
    end
    if e.message == WM_RBUTTONUP and rpress then
        local p = rpress;
        rpress = nil;
        e.blocked = true;
        if p.drag then return; end
        if M.sys.now() - p.t >= M.RCLICK_TIME then debug.log('target: right press held: not a click'); return; end
        local ok, err = pcall(function () return require('modules.ui.interact').onRightClick(p.x, p.y); end);
        if not ok then debug.log('target: right click: %s', tostring(err)); end
        return;
    end
    -- A left press (or a double click's second: the game may take it as confirm) targets, and only that. A
    -- click on nobody XIHQ sees is kept too: the game's pick could land on its target (confirm), or on
    -- nothing (its command menu).
    if (e.message ~= WM_LBUTTONDOWN and e.message ~= WM_LBUTTONDBLCLK) or not M.enabled or not free then return; end
    if M.onClick(e.x, e.y) or M.clickedNobody then
        e.blocked = true;
        swallowUp = true;
    end
end

---A double click's second press with mouselook on (the camera holds back single presses only): kept from the
---game, which may take it as confirm on its target; it targets as a click does. Before the camera's handling.
---True when taken.
function M.doubleClick(e, free)
    if e.message ~= WM_LBUTTONDBLCLK or not M.enabled or not free then return false; end
    pcall(M.onClick, e.x, e.y);
    e.blocked = true;
    debug.log('target: a double click at %d,%d: only targets', e.x or 0, e.y or 0);
    return true;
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

M.TAB_UNSEEN = 15;   -- yalms: NPCs the game doesn't draw (a ??? with no model) Tab reaches this far

-- What Tab, Ctrl+Tab and the pad's D-pad go through stays on your level: height apart within a band that widens
-- with distance (stairs and ramps rise as they go), so the floor under a walkway (Jeuno) isn't picked through it.
-- The game gives no line of sight to read; this and being on screen are the checks.
M.BAND = 4;          -- yalms up or down allowed right beside you
M.BAND_SLOPE = 0.5;  -- yalms more per yalm away (a stair or ramp)
M.BAND_MAX = 7.5;    -- yalms: never more than this apart in height (Port Jeuno's floors are 8 apart: one floor down
                     -- is out even before line of sight, and when the zone's mesh isn't there)

---Whether one from M.people is on your level for cycling targets: its height within the band.
function M.reachable(e)
    local dz = math.abs(tonumber(e.dz) or 0);
    return dz <= M.allowed(e.dist);
end

---The height apart the band allows at a distance (yalms, flat).
function M.allowed(dist)
    return math.min(M.BAND_MAX, M.BAND + M.BAND_SLOPE * (tonumber(dist) or 0));
end

---What the level check makes of one entity (default: your target): { index, name, dist, dz, allowed, reachable,
---myZ, z }, or nil. dz > 0: below you (the game's height is negative up). For /xihq target info.
function M.levelInfo(index)
    index = index or M.current();
    local ent = mm():GetEntity();
    local me = M.myIndex();
    if not ent or me == 0 or not index or index == 0 then return nil; end
    local mx, my, mz = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me), ent:GetLocalPositionZ(me) or 0;
    local x, y, z = ent:GetLocalPositionX(index), ent:GetLocalPositionY(index), ent:GetLocalPositionZ(index) or 0;
    local d = math.sqrt((x - mx) ^ 2 + (y - my) ^ 2);
    local dz = z - mz;
    local allowed = M.allowed(d);
    local e = { x = x, y = y, z = z, h = 2 };
    for _, p in ipairs(M.people(M.range or 50, false, M.TAB_UNSEEN)) do
        if p.index == index then e = p; break; end
    end
    local _, sight = M.inSight(e);
    if e.index and M.doorBetween(e, mx, my, mz, M.closedDoors(M.range)) then sight = 'door'; end
    return { index = index, name = ent:GetName(index), dist = d, dz = dz, allowed = allowed,
        reachable = math.abs(dz) <= allowed, myZ = mz, z = z, sight = sight };
end

-- Line of sight (Tab, Ctrl+Tab, the fallback, the pad's D-pad and Confirm): one is dropped when the server's
-- collision mesh for the zone (lib/ximesh: its walls, floors and props) stands between your eyes and both its chest
-- and its head. It fails open: no mesh (just zoned, none for the zone), an error or odd numbers count as in sight,
-- so the check never leaves Tab with nothing it would have had. Doors are part of the walls: never dropped.
M.mesh = function () return require('lib.ximesh').current(); end   -- (tests swap it)
M.EYE = 1.5;          -- yalms over your feet your eyes are, when your bones can't be read
M.SIGHT_AT = { 0.6, 0.9 };   -- where on someone the rays go (of their height): chest, head

---Your eyes: x, height, y (the game's axes: height negative is up); nil when unknown.
function M.eyes()
    local ent = mm():GetEntity();
    local me = M.myIndex();
    if not ent or me == 0 then return nil; end
    local x, y, z = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me), ent:GetLocalPositionZ(me);
    if type(x) ~= 'number' or type(y) ~= 'number' or type(z) ~= 'number' then return nil; end
    local sh = M.shape(me, x, y, z);
    local up = (sh and sh.top and sh.top > 0.5) and (sh.top - M.BONES_TOP - 0.1) or M.EYE;
    return x, z - up, y;
end

---Whether one from M.people is in sight from your eyes (true when it can't tell). eyes: from M.eyes (read once
---per list); mesh: the zone's (M.mesh). Also says 'blocked' / 'clear' / 'unknown' as its second value.
function M.inSight(e, ex, ez, ey, mesh)
    if e.door then return true, 'unknown'; end
    if ex == nil then
        local okE, a, b, c = pcall(M.eyes);
        if not okE or a == nil then return true, 'unknown'; end
        ex, ez, ey = a, b, c;
    end
    if mesh == nil then
        local okM, m = pcall(M.mesh);
        if not okM or not m then return true, 'unknown'; end
        mesh = m;
    end
    local h = tonumber(e.h) or 2;
    for _, k in ipairs(M.SIGHT_AT) do
        local ok, blocked = pcall(mesh.blocked, mesh, ex, ez, ey, e.x, e.z - h * k, e.y);
        if not ok then return true, 'unknown'; end
        if not blocked then return true, 'clear'; end
    end
    return false, 'blocked';
end

-- Closed doors (gates, lifts: the zone's _xyz pieces) hide who is past them: the server's mesh has no doors (they
-- open), and on retail there is no mesh at all. One is past a door when the line to it on the ground passes within
-- M.DOOR_HALF yalms of the door's spot, M.DOOR_PAST yalms or more short of it. A door the game shows open (its
-- status M.DOOR_OPEN, the animation the server sends as it opens) hides nothing.
M.DOOR_HALF = 2;      -- yalms either side of a door's spot it covers (its entity may not stand at its middle)
M.DOOR_PAST = 0.5;    -- yalms past the door one must be (one standing in the doorway isn't hidden)
M.DOOR_OPEN = 8;      -- a door's status while open
M.SIGHT_EYE, M.SIGHT_CHEST = 1.5, 1.2;   -- yalms over the feet: the line from your eyes to their chest, for its height
                                         -- at the door (a door covers its own height, M.DOOR_H, from its foot)

---The closed doors near you: { index, x, y, z } (none when the entities can't be read).
function M.closedDoors(range)
    local out = {};
    local ok = pcall(function ()
        local ent = mm():GetEntity();
        local me = M.myIndex();
        if not ent or me == 0 then return; end
        local mx, my = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
        local r = (range or M.range or 30) + M.DOOR_HALF;
        for i = 0, LAST do
            local flags = ent:GetRenderFlags0(i) or 0;
            if i ~= me and flags ~= 0 and bit.band(flags, HIDDEN) == 0 and M.doorLike(ent:GetName(i)) then
                local x, y = ent:GetLocalPositionX(i), ent:GetLocalPositionY(i);
                if type(x) == 'number' and type(y) == 'number' and (x - mx) ^ 2 + (y - my) ^ 2 <= r * r
                    and (tonumber(ent:GetStatus(i)) or 0) ~= M.DOOR_OPEN then
                    out[#out + 1] = { index = i, x = x, y = y, z = tonumber(ent:GetLocalPositionZ(i)) or 0 };
                end
            end
        end
    end);
    if not ok then return {}; end
    return out;
end

---The closed door between you (mx, my, mz) and one from M.people, or nil. doors: from M.closedDoors.
function M.doorBetween(e, mx, my, mz, doors)
    if not doors or #doors == 0 or e.door then return nil; end
    local dx, dy = e.x - mx, e.y - my;
    local len = math.sqrt(dx * dx + dy * dy);
    if len < 0.01 then return nil; end
    local ux, uy = dx / len, dy / len;
    for _, d in ipairs(doors) do
        if d.index ~= e.index then
            local along = (d.x - mx) * ux + (d.y - my) * uy;
            local side = math.abs((d.x - mx) * uy - (d.y - my) * ux);
            if along > 0 and along <= len - M.DOOR_PAST and side <= M.DOOR_HALF then
                -- the line's height there (negative is up): from your eyes to their chest
                local a, b = (mz or 0) - M.SIGHT_EYE, (tonumber(e.z) or 0) - M.SIGHT_CHEST;
                local at = a + (b - a) * (along / len);
                local foot = tonumber(d.z) or 0;
                if at <= foot + 0.5 and at >= foot - M.DOOR_H then return d.index; end
            end
        end
    end
    return nil;
end

---Cycling order: nearest first (distance with height counted); the same distance, left to right on screen.
function M.closer(a, b)
    local da, db = a.dist3 or a.dist or 0, b.dist3 or b.dist or 0;
    if math.abs(da - db) > 0.05 then return da < db; end
    if a.sx and b.sx and a.sx ~= b.sx then return a.sx < b.sx; end
    return a.index < b.index;
end

-- ---------------------------------------------------------------- Tab's filters

-- The kinds of target a Tab filter picks from (settings ui.tab_a_<kind> / ui.tab_b_<kind>), and the defaults.
local kinds = require('modules.targeting.kinds');
M.KINDS, M.KIND_LABELS, M.FILTER_DEFAULTS = kinds.KINDS, kinds.LABELS, kinds.DEFAULTS;

-- NPCs that are things to use rather than people to talk to (the hand cursor; Tab's objects): by name.
M.OBJECTS = { '^%?%?%?', 'Treasure', 'Coffer', 'Chest', 'Casket', 'Crate', 'Pyxis', 'Home Point', 'Survival Guide',
    'Waypoint', 'Crystal', 'Door', 'Lever', 'Counter', 'Portal', 'Maw', 'Rift', 'Displacement', 'Apparatus',
    'Cermet', 'Tombstone', 'Monument', 'Signpost', 'Tablet', 'Book', 'Barrel', 'Cauldron', 'Torch', 'Fountain',
    'Elevator', 'Lift', 'Platform' };
M.GATHER = { ['Mining Point'] = 'mining', ['Excavation Point'] = 'mining', ['Logging Point'] = 'logging',
    ['Harvesting Point'] = 'harvesting' };

---Whether an NPC's name is a thing's (door, ???, chest, crystal, gathering point...).
function M.objectName(n)
    if type(n) ~= 'string' then return false; end
    if M.GATHER[n] or M.doorLike(n) then return true; end
    for _, pat in ipairs(M.OBJECTS) do
        if n:find(pat) then return true; end
    end
    return false;
end

---A filter: { [kind] = true } from settings (ui.tab_<which>_<kind>), the defaults where unset.
function M.filterFrom(u, which)
    local def = M.FILTER_DEFAULTS[which] or M.FILTER_DEFAULTS.a;
    local f = {};
    for _, k in ipairs(M.KINDS) do
        local v = u and rawget(u, ('tab_%s_%s'):format(which, k));
        if v == nil then v = def[k]; end
        f[k] = v == true;
    end
    return f;
end

M.filter = function (which) return M.filterFrom(nil, which); end   -- set by XIHQ: from its settings

---Your party and alliance (trusts too) and pets, by index: { [index] = 'party' | 'pet' }. people: a list from
---M.people whose players' pets count too.
function M.groups(people)
    local out = {};
    local ent, party = mm():GetEntity(), mm():GetParty();
    if party then
        for k = 0, 17 do
            local idx = party:GetMemberTargetIndex(k) or 0;
            if idx ~= 0 then out[idx] = 'party'; end
        end
    end
    local owners = {};
    for idx in pairs(out) do owners[#owners + 1] = idx; end
    for _, e in ipairs(people or {}) do
        if bit.band(e.spawn or 0, SPAWN_PC) ~= 0 then owners[#owners + 1] = e.index; end
    end
    if ent and ent.GetPetTargetIndex then
        for _, o in ipairs(owners) do
            local p = ent:GetPetTargetIndex(o) or 0;
            if p ~= 0 and out[p] == nil then out[p] = 'pet'; end
        end
    end
    return out;
end

---The kind of one from M.people: 'party', 'pet', 'mob', 'player', 'object' or 'npc'. groups: from M.groups.
function M.kindOf(e, groups)
    local g = groups and groups[e.index];
    if g then return g; end
    local spawn = e.spawn or 0;
    if bit.band(spawn, SPAWN_MOB) ~= 0 then return 'mob'; end
    if bit.band(spawn, SPAWN_PC) ~= 0 then return 'player'; end
    if e.unseen or e.door or bit.band(spawn, 0x20) ~= 0 then return 'object'; end
    local okN, n = pcall(function () return mm():GetEntity():GetName(e.index); end);
    if okN and M.objectName(n) then return 'object'; end
    return 'npc';
end

---What Tab goes through, nearest first (M.closer), on your level (M.reachable): what the filter picks
---(true: monsters only; else 'a', Tab's, or 'b', Tab's with the modifier) on screen within range; an NPC the
---game doesn't draw (a ??? with no model) within M.TAB_UNSEEN yalms counts as an object,
---as the game's own target cursor finds them. Never yourself.
function M.tabList(which)
    local f;
    if which == true then f = { mob = true };
    else
        local ok, got = pcall(M.filter, which or 'a');
        f = (ok and type(got) == 'table') and got or M.filterFrom(nil, which or 'a');
    end
    local cam = M.camera();
    local okMe, me = pcall(M.myIndex);
    if not okMe then me = 0; end
    local mobsOnly = true;
    for k, on in pairs(f) do if on and k ~= 'mob' then mobsOnly = false; end end
    local people = M.people(M.range, mobsOnly, (f.object or f.npc) and M.TAB_UNSEEN or nil);
    local okG, groups = pcall(M.groups, people);
    if not okG then groups = {}; end
    local list = {};
    -- line of sight: your eyes and the zone's mesh read once for the list
    local okE, ex, ez, ey = pcall(M.eyes);
    if not okE then ex = nil; end
    local okM, mesh = pcall(M.mesh);
    if not okM then mesh = nil; end
    -- closed doors, and where you stand, read once for the list
    local doors = M.closedDoors(M.range);
    local okP, mx, my, mz = pcall(function ()
        local ent = mm():GetEntity();
        return ent:GetLocalPositionX(me), ent:GetLocalPositionY(me), ent:GetLocalPositionZ(me) or 0;
    end);
    if not okP or type(mx) ~= 'number' or type(my) ~= 'number' then doors = {}; end
    M.lastHidden = 0;
    for _, e in ipairs(people) do
        e.kind = M.kindOf(e, groups);
        if e.index ~= me and f[e.kind] and M.reachable(e) then
            local sx, sy = nil, nil;
            if cam then sx, sy = M.project(cam, e.x, e.z - e.h * 0.5, e.y); end
            local onScreen = not cam or (sx and sx >= 0 and sy >= 0 and sx <= cam.vw * cam.kx and sy <= cam.vh * cam.ky);
            if onScreen then
                local seen = true;
                if ex and mesh then seen = M.inSight(e, ex, ez, ey, mesh); end
                if seen and #doors > 0 and M.doorBetween(e, mx, my, mz, doors) then seen = false; end
                if seen then e.sx = sx; list[#list + 1] = e; else M.lastHidden = M.lastHidden + 1; end
            end
        end
    end
    table.sort(list, M.closer);
    return list;
end

---The list a filter cycles: its own, or with nothing in it the other filter's (Tab's and the pad's monsters: the
---second filter's, everything to start; the second filter's: Tab's) unless that's turned off (M.fallback).
---Returns the list and the filter used.
M.fallback = function () return true; end   -- set by XIHQ: settings ui.tab_fallback

local function cycleBase(which)
    local list = M.tabList(which);
    if #list > 0 then return list, which; end
    local okF, on = pcall(M.fallback);
    if okF and on == false then return list, which; end
    local other = (which == 'b') and 'a' or 'b';
    return M.tabList(other), other;
end

function M.cycleList(which)
    which = which or 'a';
    local list, used = cycleBase(which);
    if M.doorReady() then
        list[#list + 1] = { index = M.DOOR, exit = true, name = 'Door', dist = 0, dz = 0, dist3 = 0, h = 0 };
    end
    return list, used;
end

-- Tab / Shift+Tab and the pad's D-pad right / left step through what's on screen by where it is on screen: right
-- goes to the next one to the right of your target, left to the next one to the left, round again at the edge (as
-- the game's own left / right). With nothing targeted the first press picks the nearest, or yourself when "starts
-- on yourself" is on for that key (M.selfFirst; you're then in the round too, as in the game).
M.selfFirst = function (from) return false; end   -- set by XIHQ: settings ui.tab_self ('tab'), ui.pad_self ('pad')

---Where one is across the screen (client pixels) for M.pick; nil without a camera. The Mog House's door: right
---of everyone.
local function across(e)
    if e.exit then return math.huge; end
    return e.sx or math.huge;
end

---Left to right on screen; the same place (no camera): nearest first.
function M.leftToRight(a, b)
    local xa, xb = across(a), across(b);
    if xa ~= xb then return xa < xb; end
    return M.closer(a, b);
end

---Where an entity is across the screen (its middle), or nil. Yourself in first person (behind the camera): the
---middle of the screen.
function M.screenX(index)
    local cam = M.camera();
    if not cam or not index or index <= 0 then return nil; end
    local ent = mm():GetEntity();
    local x, y, z = ent:GetLocalPositionX(index), ent:GetLocalPositionY(index), ent:GetLocalPositionZ(index);
    if type(x) ~= 'number' or type(y) ~= 'number' or type(z) ~= 'number' then return nil; end
    local sx = M.project(cam, x, z - 1, y);
    if not sx and index == M.myIndex() then return cam.vw * cam.kx / 2; end
    return sx;
end

---The next one by screen side: list (from M.cycleList), your target cur, dir 1 right / -1 left, from 'tab' or
---'pad' (which "starts on yourself" counts). Index or nil.
function M.pick(list, cur, dir, from)
    dir = dir or 1;
    local okMe, me = pcall(M.myIndex);
    if not okMe then me = 0; end
    local okS, withSelf = pcall(M.selfFirst, from or 'tab');
    withSelf = okS and withSelf == true and me ~= 0;
    local ring = {};
    for _, e in ipairs(list) do if e.index ~= me then ring[#ring + 1] = e; end end
    if withSelf then
        local okX, sx = pcall(M.screenX, me);
        ring[#ring + 1] = { index = me, sx = okX and sx or nil, dist = 0, dist3 = 0, self = true };
    end
    if #ring == 0 then return nil; end
    table.sort(ring, M.leftToRight);
    if cur and cur ~= 0 then
        for k, e in ipairs(ring) do
            if e.index == cur then return ring[((k - 1 + dir) % #ring) + 1].index; end
        end
        -- your target isn't in the round (another kind, or you): the next one that side of it
        local okC, cx = pcall(M.screenX, cur);
        if okC and cx then
            if dir > 0 then
                for _, e in ipairs(ring) do if across(e) > cx then return e.index; end end
                return ring[1].index;
            end
            for k = #ring, 1, -1 do if across(ring[k]) < cx then return ring[k].index; end end
            return ring[#ring].index;
        end
    end
    if withSelf then return me; end
    -- nothing targeted: the nearest (a door, gate or the Mog House's door only when there's nobody else)
    local best;
    for _, e in ipairs(ring) do
        local doorish = e.door or e.isDoor or e.exit;
        local bestDoor = best and (best.door or best.isDoor or best.exit);
        if not best or (bestDoor and not doorish) or ((not bestDoor == not doorish) and M.closer(e, best)) then best = e; end
    end
    return best and best.index or nil;
end

---Tab: the next one on screen within range, by screen side (M.pick), of what a filter picks (which: 'a' Tab's,
---'b' Tab's with the modifier); nothing in it: the other filter's (M.cycleList). which true (the pad's enemy
---buttons): monsters only, nearest first. from: 'tab' (default) or 'pad'.
function M.cycle(dir, which, from)
    which = which or 'a';
    local list, used = M.cycleList(which);
    local idx;
    if which == true then idx = M.nextIn(list, M.cycleCurrent(), dir or 1);
    else idx = M.pick(list, M.cycleCurrent(), dir or 1, from or 'tab'); end
    debug.log('target: Tab (%s%s) among %d%s -> %s', which == true and 'monsters' or ('filter ' .. which),
        used ~= which and (', none: filter ' .. used) or '', #list,
        (M.lastHidden or 0) > 0 and (', %d out of sight'):format(M.lastHidden) or '', tostring(idx));
    if idx and debug.on then
        for _, e in ipairs(list) do
            if e.index == idx then
                debug.log('target: picked %d: %.1f yalms away, %.1f %s (band allows %.1f)', idx, e.dist or 0,
                    math.abs(e.dz or 0), (e.dz or 0) > 0 and 'below' or 'above', M.allowed(e.dist));
                break;
            end
        end
    end
    if idx then M.set(idx); end
    return idx;
end

return M;
