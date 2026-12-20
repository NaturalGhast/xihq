--[[
* XIHQ - target markers: an arrow over the target's head and a ring on the ground round its feet, in the
* target's colour (blue for anyone friendly, red for an enemy, gold for a sub target being picked). Locked on,
* brackets turn round the arrow. An optional ring under yourself.
*
* Drawn behind XIHQ's windows and balloons, over the game. XIHQ draws over the finished frame (no depth), so
* the ring is left out wherever someone's body (the target's or anyone standing nearer the camera) covers it
* on screen, and both dim behind a wall (the zone's collision mesh, as balloons). The arrow sits clear above
* the head and the game's name. With XIV's look imported and on, both are drawn with XIV's own art (the
* TargetCursor interface for the arrow; its ground ring's effect textures, in xiv\tex\vfx); otherwise shapes
* are drawn. No ImGui pushes, about a thousand vertices.
*
* Where it can, the ring, the lock ring and the arrow are drawn inside the game's own scene instead (lib/scene,
* modules/ui/targetscene): the game's depth hides them there (walls, terrain, people) and none of the hiding above
* is worked out; the arrow still shows faintly where hidden. Doors and other things keep their markers over the
* screen. Whenever the scene can't be drawn in, all is drawn over the screen as before, and why is said once.
*
* A Mog House's door is no entity (the game's own target, index 0: modules/targeting gameTargetOwn). Its arrow goes
* where the game's own arrow is (its target window's m_AnkX/Y, in the game's menu resolution), over the screen; no
* ring (no ground to put one on).
*
* Settings (settings.ui): target_arrow, target_ring (on), target_self_ring (off), target_mark_size (1),
* target_mark_alpha (0.9), target_draw ('auto': in the scene where it can; 'scene'; 'overlay': over the screen).
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');

local M = { S = nil };

M.COL = {
    friend = { 0.62, 0.86, 1.00 },   -- players, NPCs, yourself
    enemy  = { 1.00, 0.40, 0.26 },
    sub    = { 1.00, 0.82, 0.36 },   -- a sub target being picked (<st>)
};

local SPAWN_MOB, SPAWN_PET = 0x10, 0x100;

-- ---------------------------------------------------------------- the game, as seams (tests replace them)

local function mm() return AshitaCore:GetMemoryManager(); end

-- Where the drawn model stands (x, height, y), taken only while it agrees with the entity's place: the model's own
-- place (+0x34). M.posFrom = 'render' (/xihq targetmark pos, to compare): where TargetRing (Broguypal's
-- FFXIV-inspired target ring for Windower, BSD 3-Clause) has the model drawn (+0x678), doors and lifts still
-- +0x34. Not the default: read in game, +0x678 stood 0.14 to 0.45 yalms off a standing target's feet (a Galka,
-- a Tarutaru NPC) where +0x34 and the entity's own agreed, and on a door it held no place at all.
M.MODEL_POS, M.RENDER_POS = 0x34, 0x678;
M.posFrom = 'model';
local THING_TYPES = { [3] = true, [4] = true };   -- (as M.OBJECT_TYPES, below)
local function readAt(actor, off)
    local okR, mx, mz, my = pcall(function ()
        local rf = ashita.memory.read_float;
        return rf(actor + off), rf(actor + off + 4), rf(actor + off + 8);
    end);
    if okR and type(mx) == 'number' and type(mz) == 'number' and type(my) == 'number'
        and mx == mx and mz == mz and my == my then
        return mx, my, mz;
    end
    return nil;
end
local function place(ent, i)
    local x, y, z = ent:GetLocalPositionX(i), ent:GetLocalPositionY(i), ent:GetLocalPositionZ(i);
    local ok, actor = pcall(function () return ent:GetActorPointer(i); end);
    if ok and actor and actor ~= 0 then
        local okT, kind = pcall(function () return ent:GetType(i); end);
        local offs = (M.posFrom == 'model' or (okT and THING_TYPES[tonumber(kind) or -1])) and { M.MODEL_POS }
            or { M.RENDER_POS, M.MODEL_POS };
        for _, off in ipairs(offs) do
            local mx, my, mz = readAt(actor, off);
            if mx and math.abs(mx - x) < 1.5 and math.abs(my - y) < 1.5 and math.abs(mz - z) < 4 then
                return mx, my, mz;
            end
        end
    end
    return x, y, z;
end

M.sys = {
    now = function () return os.clock(); end,
    targeting = function () return require('modules.targeting.init'); end,
    ---The main target, and the sub target while one is picked (0: none). While picking, the game keeps the
    ---one being picked first and the main target second.
    targets = function ()
        return require('lib.gametarget').targets(mm():GetTarget());
    end,
    me = function () return require('modules.targeting.init').myIndex(); end,
    ---{ x, y, z, spawn, size, hitbox, type } of someone drawn in the world (nil: not there). undrawn: also one
    ---there but not drawn (a ??? with no model: then e.undrawn).
    entity = function (i, undrawn)
        local ent = mm():GetEntity();
        if not ent or i == 0 then return nil; end
        local flags = ent:GetRenderFlags0(i) or 0;
        if bit.band(flags, 0x4000) ~= 0 then return nil; end
        local drawn = bit.band(flags, 0x200) ~= 0;
        if not drawn and not (undrawn and flags ~= 0) then return nil; end
        local okT, kind = pcall(function () return ent:GetType(i); end);
        local okD, door = pcall(function () return ent:GetDoorId(i); end);
        local okH, hb = pcall(function () return ent:GetModelHitboxSize(i); end);
        local okR, race = pcall(function () return ent:GetRace(i); end);
        local okY, yaw = pcall(function () return ent:GetLocalPositionYaw(i); end);
        local x, y, z = place(ent, i);
        local spawn = ent:GetSpawnFlags(i) or 0;
        local okN, name = pcall(function () return ent:GetName(i); end);
        local job;
        if bit.band(spawn, SPAWN_PET) ~= 0 then   -- a pet: its owner's main job, when the owner is in the party
            pcall(function ()
                local party = mm():GetParty();
                for m = 0, 17 do
                    local o = party:GetMemberTargetIndex(m) or 0;
                    if o ~= 0 and (ent:GetPetTargetIndex(o) or 0) == i then job = party:GetMemberMainJob(m); break; end
                end
            end);
        end
        return { idx = i, x = x, y = y, z = z, posZ = ent:GetLocalPositionZ(i),
            spawn = spawn, size = tonumber(ent:GetModelSize(i)) or 0, name = okN and name or nil, ownerJob = job,
            hitbox = okH and tonumber(hb) or 0, race = okR and tonumber(race) or 0, yaw = okY and tonumber(yaw) or nil,
            type = okT and tonumber(kind) or nil, door = okD and tonumber(door) or nil, undrawn = not drawn or nil };
    end,
    ---Where the game puts its own target arrow over entity i (one of its two targets): x, y, z (height), and
    ---whether its arrow is up; nil when i isn't one of them.
    arrowAt = function (i)
        local t = mm():GetTarget();
        if not t or i == 0 then return nil; end
        for k = 0, 1 do
            if (t:GetTargetIndex(k) or 0) == i then
                local x, z, y = t:GetArrowPositionX(k), t:GetArrowPositionZ(k), t:GetArrowPositionY(k);
                local okA, up = pcall(function () return t:GetIsArrowActive(k); end);
                return tonumber(x), tonumber(y), tonumber(z), okA and (tonumber(up) or 0) ~= 0;
            end
        end
        return nil;
    end,
    ---For the probe: where entity i is by each reckoning, as text (the entity's; the model's +0x34; drawn +0x678).
    places = function (i)
        local ent = mm():GetEntity();
        local function f(x, y, z) return x and ('%.2f %.2f %.2f'):format(x, z, y) or '?'; end
        local out = { 'entity ' .. f(ent:GetLocalPositionX(i), ent:GetLocalPositionY(i), ent:GetLocalPositionZ(i)) };
        local ok, actor = pcall(function () return ent:GetActorPointer(i); end);
        if ok and actor and actor ~= 0 then
            out[#out + 1] = '+34 ' .. f(readAt(actor, M.MODEL_POS));
            out[#out + 1] = '+678 ' .. f(readAt(actor, M.RENDER_POS));
        end
        return table.concat(out, ', ');
    end,
    ---The model of entity i (its address; 0: none).
    actor = function (i) return mm():GetEntity():GetActorPointer(i) or 0; end,
    ---Drawing in the game's scene (lib/scene).
    scene = function () return require('lib.scene'); end,
    ---A line in the chat (as XIHQ's own).
    say = function (msg)
        local chat = require('chat');
        print(chat.header('XIHQ'):append(chat.message(msg)));
    end,
    ---Where entity i's bones are now: list of { x, h, y } (nil: not read).
    bones = function (i) return require('lib.bones').get(i, M.fast[i] and M.FAST_EVERY or nil); end,
    ---One of XIV's ground ring textures (imported into xiv\tex\vfx; nil when not, or XIV's look is off).
    vfx = function (name)
        if not theme.ready then return nil; end
        local t = require('modules.ui.gfx').file(AshitaCore:GetInstallPath() .. 'config\\addons\\xihq\\xiv\\tex\\vfx\\'
            .. name .. '.png');
        return t or nil;
    end,
    ---A piece of XIV's TargetCursor interface: tex, u0, v0, u1, v1, w, h (nil when not imported or the look off).
    cursor = function (n) return theme.raw({ 'TargetCursor', 1, n }); end,
    ---True while locked on to idx (XIHQ's lock, or the game's own).
    locked = function (idx)
        local lock = require('modules.camera.lock');
        if lock.on and lock.target == idx then return true; end
        -- the game's own lock (XIHQ's is off without camera mode): its flags, on its lock target or the main one
        local ok, cam, tgt = pcall(lock.sys.flags);
        if not ok or not (cam or tgt) then return false; end
        local okI, li = pcall(lock.sys.lockIndex);
        if okI and tonumber(li) and li ~= 0 then return li == idx; end
        local okT, ti = pcall(lock.sys.target);
        return okT and ti == idx;
    end,
    ---Everyone else drawn near you, who may stand between the camera and a ring: their indices.
    nearby = function ()
        local out = {};
        for _, p in ipairs(require('modules.targeting.init').people(M.NEAR, false, false)) do
            if not p.door then out[#out + 1] = p.index; end
        end
        return out;
    end,
    ---Where someone is now: x, y, z (nil: gone or not drawn).
    where = function (i)
        local ent = mm():GetEntity();
        if not ent then return nil; end
        local flags = ent:GetRenderFlags0(i) or 0;
        if bit.band(flags, 0x200) == 0 or bit.band(flags, 0x4000) ~= 0 then return nil; end
        return place(ent, i);
    end,
    ---Whether a wall stands between the camera and e (head, middle and feet all hidden). False when unknown.
    walled = function (e, cam)
        local mesh = require('lib.ximesh').current();
        if not mesh or not cam or not cam.view then return false; end
        local ex, ey, ez = M.eye(cam.view);
        local h = M.height(e);
        for _, f in ipairs({ 0.9, 0.5, 0.08 }) do
            if not mesh:blocked(ex, ey, ez, e.x, e.z - h * f, e.y) then return false; end
        end
        return true;
    end,
    ---The height of the ground under (x, y), within M.GROUND_SPAN of height z (the zone mesh's topmost surface
    ---there); nil when unknown. Kept by place (M.floorKept: x, y to M.FLOOR_GRID, z to M.FLOOR_Z, looked for
    ---at those): the same ground asked for again (a ring round someone hovering, standing, turning) is no look.
    floor = function (x, z, y)
        local mesh = require('lib.ximesh').current();
        if not mesh then return nil; end
        local G, Z = M.FLOOR_GRID, M.FLOOR_Z;
        local ix, iy, iz = math.floor(x / G + 0.5), math.floor(y / G + 0.5), math.floor(z / Z + 0.5);
        local kept = M.floorKept;
        if kept.mesh ~= mesh or kept.n >= M.FLOOR_KEEP then
            kept = { mesh = mesh, n = 0, h = {} };
            M.floorKept = kept;
        end
        -- (a number, no string made: x and y within 2^17 steps of 0, z within 2^12)
        local key = ((ix + 131072) * 262144 + (iy + 131072)) * 8192 + (iz + 4096);
        local h = kept.h[key];
        if h == nil then
            h = M.floorLook(mesh, ix * G, iz * Z, iy * G) or false;
            kept.h[key], kept.n = h, kept.n + 1;
        end
        return h or nil;
    end,
    ---For the probe: the heights the model keeps (where the jump found copies of a character's place), as text.
    models = function (i)
        local ent = mm():GetEntity();
        local ok, actor = pcall(function () return ent:GetActorPointer(i); end);
        if not ok or not actor or actor == 0 then return 'no model'; end
        local out = {};
        for _, o in ipairs({ 0x038, 0x0C8, 0x0D8, 0x5C8, 0x600, 0x650, 0x67C, 0x9CC, 0x9DC, 0xA58, 0xA78, 0xA98 }) do
            local okR, v = pcall(ashita.memory.read_float, actor + o);
            out[#out + 1] = ('+%03X %s'):format(o, (okR and v == v) and ('%.2f'):format(v) or '?');
        end
        return table.concat(out, ' ');
    end,
    ---Whether a wall stands between the camera and the point (x, height z, y). False when unknown.
    hidden = function (cam, x, z, y)
        local mesh = require('lib.ximesh').current();
        if not mesh or not cam or not cam.view then return false; end
        local ex, ey, ez = M.eye(cam.view);
        return mesh:blocked(ex, ey, ez, x, z, y);
    end,
    ---Whether XIHQ's UI is drawn now (classic mode, logged out, the HUD hidden, a zone change, ...).
    shown = function () return require('modules.ui.init').shown(); end,
    event = function () return require('lib.gamestate').event(); end,
    strength = function () return require('modules.ui.zoning').strength(); end,
    drawList = function () return (imgui.GetBackgroundDrawList and imgui.GetBackgroundDrawList()) or imgui.GetForegroundDrawList(); end,
    screen = function () local io = imgui.GetIO(); return io.DisplaySize.x, io.DisplaySize.y; end,
    ---The game's own target with no entity (a Mog House's door): where its arrow is on the screen, x, y; nil else.
    ownArrow = function ()
        local tg = require('modules.targeting.init');
        if not tg.gameTargetOwn or not tg.gameTargetOwn() then return nil; end
        local w = mm():GetTarget():GetRawStructureWindow();
        local ax, ay = tonumber(w and w.m_AnkX), tonumber(w and w.m_AnkY);
        local mw, mh = M.sys.menuSize();
        if not (ax and ay and mw and mh) then return nil; end
        local sw, sh = M.sys.screen();
        return ax * sw / mw, ay * sh / mh;
    end,
    ---The game's menu resolution (its settings, 0037 x 0038: what its menus and target arrow are placed in).
    menuSize = function ()
        if M.menuWH == nil then
            local ok, w, h = pcall(function ()
                local c = AshitaCore:GetConfigurationManager();
                return tonumber(c:GetString('boot', 'ffxi.registry', '0037')), tonumber(c:GetString('boot', 'ffxi.registry', '0038'));
            end);
            M.menuWH = (ok and w and h and w > 0 and h > 0) and { w, h } or false;
            pcall(function () require('lib.debug').log("targetmark: the game's menu resolution %s", M.menuWH
                and ('%dx%d'):format(w, h) or ('not read (' .. tostring(ok and 'not set' or w) .. '): no arrow on a Mog House door')); end);
        end
        if M.menuWH then return M.menuWH[1], M.menuWH[2]; end
        return nil;
    end,
};

-- ---------------------------------------------------------------- settings

local function opt(k, def)
    local S = M.S;
    local v = S and rawget(S, k);
    if v == nil then return def; end
    return v;
end
function M.arrowOn() return opt('target_arrow', true) ~= false; end
function M.ringOn() return opt('target_ring', true) ~= false; end
function M.selfOn() return opt('target_self_ring', false) == true; end
function M.size() return math.max(0.5, math.min(2, tonumber(opt('target_mark_size', 1)) or 1)); end
function M.alpha() return math.max(0.1, math.min(1, tonumber(opt('target_mark_alpha', 0.9)) or 0.9)); end
---Where the ring is drawn: 'auto' (in the scene where it can), 'scene' (the same; asked for again after a failure),
---'overlay' (over the screen).
function M.drawMode()
    local v = opt('target_draw', 'auto');
    if v == 'scene' or v == 'overlay' then return v; end
    return 'auto';
end

-- ---------------------------------------------------------------- in the scene

---lib.scene, ready for this frame's triangles; nil: draw over the screen (the overlay chosen, or it can't).
function M.sceneReady()
    local okS, S = pcall(function () return M.sys.scene and M.sys.scene(); end);
    if not okS or not S then return nil; end
    if M.drawMode() == 'overlay' then
        if S.state == 'on' or S.state == 'starting' then S.stop(); end
        return nil;
    end
    if S.state == 'off' then
        S.onFail = M.sceneFailed;
        S.start();
    end
    S.check();
    return S.usable() and S or nil;
end

---It couldn't (lib.scene's onFail): said once.
function M.sceneFailed(reason)
    if M.failTold then return; end
    M.failTold = true;
    pcall(M.sys.say, ('Target ring: drawn over the screen (%s).'):format(tostring(reason)));
end

---Where the ring is drawn now, as text.
function M.drawText()
    local mode = M.drawMode();
    if mode == 'overlay' then return 'over the screen (overlay)'; end
    local okS, S = pcall(function () return M.sys.scene and M.sys.scene(); end);
    if not okS or not S then return 'over the screen'; end
    if S.usable() then return ('in the scene (%s)'):format(mode); end
    if S.state == 'failed' then return ('over the screen (%s: %s)'):format(mode, tostring(S.reason)); end
    if S.state == 'on' then return ('over the screen (%s: no depth buffer now)'):format(mode); end
    return ('over the screen (%s, starting)'):format(mode);
end

---The model of idx (0: none, or unknown).
local function actorOf(idx)
    if not idx or not M.sys.actor then return 0; end
    local ok, a = pcall(M.sys.actor, idx);
    return ok and tonumber(a) or 0;
end

-- ---------------------------------------------------------------- what is drawn

---The colour a target is marked in: 'sub', 'enemy' or 'friend'.
function M.kind(spawn, sub)
    if sub then return 'sub'; end
    if bit.band(spawn or 0, SPAWN_MOB) ~= 0 then return 'enemy'; end
    return 'friend';
end

-- The top of the head by race (yalms, from the feet): an Elvaan guard measured about 1.87 in game; the
-- others in proportion.
M.RACE_H = { [1] = 1.7, [2] = 1.65, [3] = 1.9, [4] = 1.8, [5] = 1.0, [6] = 1.0, [7] = 1.6, [8] = 1.9 };
M.CHEST = 0.68;   -- the lock-on ring's middle, as a share of the height
M.HITBOX_H = 0.55;   -- monsters: their hitbox times this (a Wild Rabbit, hitbox 1.1, is about 0.5 tall)
-- Pets, whose hitboxes are all alike (a Wyvern and Carbuncle both 0.8): an avatar or spirit by its name; a
-- Dragoon's (a Wyvern, hovering) and a Puppetmaster's (an automaton) by the owner's job; others as monsters.
-- Avatar heights are estimates; Carbuncle's is its upright tail's top (its head about 0.75), so its arrow clears
-- the tail and its box covers it.
M.AVATAR_H = { Carbuncle = 1.25, ['Cait Sith'] = 1.1, Fenrir = 1.7, Ifrit = 2.7, Titan = 2.7, Leviathan = 2.6,
    Garuda = 2.4, Shiva = 2.2, Ramuh = 2.5, Diabolos = 2.8, Siren = 2.2, Atomos = 1.6, Alexander = 3.2, Odin = 3.0,
    ['Fire Spirit'] = 1.6, ['Ice Spirit'] = 1.6, ['Air Spirit'] = 1.6, ['Earth Spirit'] = 1.6,
    ['Thunder Spirit'] = 1.6, ['Water Spirit'] = 1.6, ['Light Spirit'] = 1.6, ['Dark Spirit'] = 1.6 };
M.WYVERN_H, M.WYVERN_LIFT = 2.1, 0.7;   -- a Wyvern's top, and how high its body hovers (its box starts there)
M.AUTOMATON_H = 1.3;
M.MOOGLE_H = 1.4;   -- the top of a Moogle's pom (measured in a Mog House)
local DRG, PUP = 14, 18;
M.SIZE_H = 1.7;   -- monsters and NPCs of no race: their model size times this (when the game gives one)

-- ---------------------------------------------------------------- its shape, from its bones

-- Everyone's shape comes from their bones (read where the game keeps them, see targetbones): how tall, how far
-- out round the feet, where the body lies along and across the way it faces, and how high it hovers. The tables
-- above are only for when the bones can't be read.
M.SHAPE_EVERY = 0.25;   -- seconds a shape is kept
M.SHAPE_TOP = 0.05;     -- yalms over the topmost bone (the skin over the head's bone)
M.SHAPE_PAD = 0.1;      -- yalms past the outermost bones, round the body
M.SHAPE_FAR = 12;       -- yalms: bones further from the feet than this are not this one's (no shape)
M.REACH_SHARE = 0.9;    -- reach: as far out as this share of the bones (not a lone wing tip)
M.HOVER = 0.35;         -- yalms: a lowest bone under this stands on the ground (ankles); over it, it hovers
M.CORE_W = 0.3;         -- yalms to each side of the middle: the body; wings and arms out past it aren't (lock ring)
-- The ring's size: the middle of what the bones read over someone's first M.RING_WINDOW seconds (a summon's or
-- a cast's pose that comes and goes doesn't set it), the ring fading in meanwhile; then it never changes while
-- they are there. The arrow's height: the middle of the last M.TOP_WINDOW seconds, moved only when that is
-- M.TOP_STILL or more from where it is (an idle tail, ears or wings swaying don't move it; arms raised in an
-- emote, a summon's rise and fall, do, a moment later). The box that hides the ring follows the bones as read.
M.RING_WINDOW = 1.5;
M.TOP_WINDOW, M.TOP_STILL = 2, 0.15;
M.settled = {};
M.shapes = {};

---e's shape from its bones, nil when they can't be read: { top, low (yalms over the feet), u0, u1 (behind and
---ahead, along the way it faces), w0, w1 (to its right and left), reach (out round the feet) }.
function M.shapeOf(e, bones)
    if not bones or #bones < 4 then return nil; end
    local face = M.facing(e) or 0;
    local fx, fy = math.cos(face), math.sin(face);
    local sh = { top = -1e9, u0 = 1e9, u1 = -1e9, w0 = 1e9, w1 = -1e9 };
    local dist, ups = {}, {};
    local core = -1e9;
    for _, b in ipairs(bones) do
        local dx, dy, up = b.x - e.x, b.y - e.y, e.z - b.h;
        local u, w = dx * fx + dy * fy, -dx * fy + dy * fx;
        if math.abs(u) > M.SHAPE_FAR or math.abs(w) > M.SHAPE_FAR or math.abs(up) > M.SHAPE_FAR then return nil; end
        sh.top = math.max(sh.top, up);
        if math.abs(w) <= M.CORE_W then core = math.max(core, up); end
        ups[#ups + 1] = up;
        sh.u0, sh.u1, sh.w0, sh.w1 = math.min(sh.u0, u), math.max(sh.u1, u), math.min(sh.w0, w), math.max(sh.w1, w);
        dist[#dist + 1] = math.sqrt(dx * dx + dy * dy);
    end
    if sh.top < 0.2 then return nil; end
    table.sort(dist);
    sh.reach = dist[math.max(1, math.ceil(#dist * M.REACH_SHARE))];
    -- how wide it is to each side of the way it faces (a tail or a snout behind or ahead doesn't widen it)
    sh.across = M.facing(e) and math.max(-sh.w0, sh.w1) or nil;
    -- the body's own top, down its middle (a Wyvern's raised wings out to the sides aren't)
    sh.core = M.facing(e) and core > 0.2 and core + M.SHAPE_TOP or nil;
    sh.top = sh.top + M.SHAPE_TOP;
    -- (as lib.bones: low where a tenth of the bones lie under; a hovering Wyvern's root bone is alone at the ground)
    table.sort(ups);
    local low = ups[math.max(1, math.ceil(#ups * 0.1))];
    sh.low = low < M.HOVER and 0 or low;
    sh.u0, sh.u1, sh.w0, sh.w1 = sh.u0 - M.SHAPE_PAD, sh.u1 + M.SHAPE_PAD, sh.w0 - M.SHAPE_PAD, sh.w1 + M.SHAPE_PAD;
    return sh;
end

local function middle(list, k)
    local v = {};
    for _, x in ipairs(list) do if x[k] then v[#v + 1] = x[k]; end end
    if #v == 0 then return nil; end
    table.sort(v);
    return v[math.floor((#v + 1) / 2)];
end

---Hold sh's ring (across, reach) and top still (see M.RING_WINDOW): sh changed in place.
function M.steady(e, sh, t)
    local owner = tostring(e.name) .. ':' .. tostring(e.spawn);
    local s = M.settled[e.idx];
    if not s or s.owner ~= owner or t < s.from then
        s = { owner = owner, from = t, ring = {}, tops = {} };
        M.settled[e.idx] = s;
    end
    -- the ring: the middle of the first reads, then kept
    if not s.ringDone then
        s.ring[#s.ring + 1] = { across = sh.across, reach = sh.reach, top = sh.top, core = sh.core, low = sh.low };
        s.across, s.reach, s.body = middle(s.ring, 'across'), middle(s.ring, 'reach'), middle(s.ring, 'top');
        s.core, s.low = middle(s.ring, 'core'), middle(s.ring, 'low');
        if t - s.from >= M.RING_WINDOW then s.ringDone, s.ring = true, nil; end
    end
    sh.across, sh.reach, sh.body, sh.core, sh.bodyLow = s.across, s.reach, s.body, s.core, s.low;
    -- the arrow: the middle of the last few seconds, moved only past a little
    s.tops[#s.tops + 1] = { at = t, top = sh.top };
    while #s.tops > 1 and t - s.tops[1].at > M.TOP_WINDOW do table.remove(s.tops, 1); end
    local mid = middle(s.tops, 'top');
    if not s.top or math.abs(mid - s.top) >= M.TOP_STILL then s.top = mid; end
    sh.top = s.top;
end

---How tall someone is for the lock-on ring (its place and size): taken once, as the ring's size is (the arrow's
---height may move with an emote; the lock ring stays put). Not a person: its body down the middle, without wings.
function M.bodyHeight(e)
    local sh = M.shape(e);
    if sh and sh.core and not M.person(e) then return math.min(sh.core, sh.body or sh.core); end
    return sh and sh.body or M.height(e);
end

---Where someone's body starts over the ground for the lock-on ring (a hovering Wyvern's, its belly): taken once.
function M.bodyLow(e)
    if M.person(e) then return 0; end
    local sh = M.shape(e);
    return sh and sh.bodyLow or 0;
end

---How much of someone's ring shows as it is first sized (0 to 1 over M.RING_WINDOW).
function M.ringIn(e)
    local s = e and e.idx and M.settled[e.idx];
    if not s or s.ringDone then return 1; end
    return math.max(0, math.min(1, (M.sys.now() - s.from) / M.RING_WINDOW));
end

---e's shape (kept M.SHAPE_EVERY seconds), nil when its bones can't be read.
function M.shape(e)
    if not e or not e.idx then return nil; end
    local t = M.sys.now();
    local c = M.shapes[e.idx];
    if not c or t - c.at >= M.SHAPE_EVERY or t < c.at then
        local ok, bones = pcall(M.sys.bones, e.idx);
        local okS, sh = pcall(M.shapeOf, e, ok and bones or nil);
        sh = okS and sh or nil;
        if sh then M.steady(e, sh, t); end
        c = { at = t, sh = sh };
        M.shapes[e.idx] = c;
    end
    return c.sh;
end

-- Things, not someone: doors, gates, lifts (the game's entity type), and anything targeted the game doesn't draw (a
-- ??? with no model). No ground ring; a smaller arrow pointing at the thing's own point, where the game's own
-- cursor goes (a door's middle, a ??? on a wall), not over a head. The types, as seen in game: 0 a player, 1 an
-- NPC dressed as one, 2 a model (every monster, a Moogle, a chocobo), 3 a door ("Door:Chocobo Stables"); 4 is
-- taken for a lift (not seen yet).
M.OBJECT_TYPES = THING_TYPES;
M.ARROW_W = 0.16;   -- every arrow's size (half its width), yalms: smaller far off, at least 5 and at most 18 pixels
M.OBJECT_GAP = 0.08;     -- yalms between the arrow's point and the thing's
M.OBJECT_PULL = 0.5;     -- yalms toward the camera the wall test looks from (the point is on its own face)
M.OBJECT_LOCK = 0.3;     -- the lock ring's radius, yalms

-- The arrow's point: where the game puts its own target arrow (read each frame), when that reads as a place at e
-- (near it, over its feet or, a thing, about its point); else over the head (people) or at the thing's own point.
-- Held as the arrow's height is (the middle of the last M.TOP_WINDOW seconds, moved only past M.TOP_STILL).
M.ANCHOR_NEAR = 2.5;   -- yalms: further from e than this (across, or under its feet) is not its place
M.ANCHOR_GAP = 0.05;   -- yalms between the arrow's point and the game's
M.anchors = {};

local function finite(v) return type(v) == 'number' and v == v and v > -1e6 and v < 1e6; end

---The game's arrow point for e, held still: x, y, z (height), or nil (not read or not at e).
function M.anchor(e, idx, t)
    if not idx or not M.sys.arrowAt then return nil; end
    local ok, x, y, z = pcall(M.sys.arrowAt, idx);
    if not ok or not finite(x) or not finite(y) or not finite(z) then return nil; end
    local dx, dy, up = x - e.x, y - e.y, e.z - z;
    if math.sqrt(dx * dx + dy * dy) > M.ANCHOR_NEAR then return nil; end
    if M.object(e) then
        if math.abs(up) > M.ANCHOR_NEAR then return nil; end
    elseif up < 0.1 or up > 12 then
        return nil;
    end
    local owner = tostring(e.name) .. ':' .. tostring(e.spawn);
    local a = M.anchors[idx];
    if not a or a.owner ~= owner or t < (a.last or t) then a = { owner = owner, list = {} }; M.anchors[idx] = a; end
    a.last = t;
    a.list[#a.list + 1] = { at = t, dx = dx, dy = dy, up = up };
    while #a.list > 1 and t - a.list[1].at > M.TOP_WINDOW do table.remove(a.list, 1); end
    local function mid(k)
        local v = {};
        for _, s in ipairs(a.list) do v[#v + 1] = s[k]; end
        table.sort(v);
        return v[math.floor((#v + 1) / 2)];
    end
    local mx, my, mu = mid('dx'), mid('dy'), mid('up');
    if not a.up or math.abs(mu - a.up) >= M.TOP_STILL or math.abs(mx - a.dx) >= M.TOP_STILL
        or math.abs(my - a.dy) >= M.TOP_STILL then
        a.dx, a.dy, a.up = mx, my, mu;
    end
    return e.x + a.dx, e.y + a.dy, e.z - a.up;
end

---The arrow's half width in pixels at kx pixels a yalm (times the size setting).
function M.arrowWidth(kx)
    local s = theme.s;
    return math.max(5 * s, math.min(18 * s, M.ARROW_W * kx)) * M.size();
end

---Whether e is a thing (a door, a lift, a ??? not drawn), not someone standing on the ground.
function M.object(e)
    return e ~= nil and (e.undrawn == true or M.OBJECT_TYPES[e.type or -1] == true);
end

---Whether e is built as a person (one of the races), not a monster or a Moogle.
function M.person(e)
    return bit.band(e.spawn or 0, SPAWN_MOB) == 0 and M.RACE_H[e.race or 0] ~= nil;
end

---The top of someone's head (the game's units from the feet). Monsters and NPCs of no race (a Moogle): by
---their model's size.
function M.height(e)
    local sh = M.shape(e);
    if sh then return sh.top; end
    if M.person(e) then return M.RACE_H[e.race]; end
    if (e.size or 0) > 0 then return math.max(0.8, math.min(8, e.size * M.SIZE_H)); end
    local name = e.name and tostring(e.name):gsub('%z.*', ''):gsub('^%s+', ''):gsub('%s+$', '');
    if bit.band(e.spawn or 0, SPAWN_PET) ~= 0 and bit.band(e.spawn or 0, SPAWN_MOB) == 0 then
        if name and M.AVATAR_H[name] then return M.AVATAR_H[name]; end
        if e.ownerJob == DRG then return M.WYVERN_H; end
        if e.ownerJob == PUP then return M.AUTOMATON_H; end
    end
    -- a Moogle (a Mog House's, a Nomad Moogle): small, its pom the top
    if name and bit.band(e.spawn or 0, SPAWN_MOB) == 0 and name:find('Moogle$') then return M.MOOGLE_H; end
    -- (the game gives model size -1 for everyone met so far: monsters go by their hitbox instead)
    if (e.hitbox or 0) > 0.1 and e.hitbox < 15 then return math.max(0.5, math.min(6, e.hitbox * M.HITBOX_H)); end
    return 2.0;
end

M.CLEAR = 0.2;    -- the arrow's point this far over the head (in yalms, so the gap shrinks with distance)

-- A person's outline from the feet up: { up to this share of the height, half the width there as a share
-- of the height }: boots, legs, hips and hands, chest and arms, head.
M.BODY = { { 0.10, 0.145 }, { 0.45, 0.145 }, { 0.62, 0.21 }, { 0.86, 0.19 }, { 1.0, 0.09 } };   -- (legs apart)

---e's outline: { { share of the height, half width (units) }, ... } from the feet up.
function M.bands(e)
    if M.person(e) then
        local h, out = M.height(e), {};
        for i, b in ipairs(M.BODY) do out[i] = { b[1], b[2] * h }; end
        return out;
    end
    return { { 1.0, math.max(0.3, (M.radius(e) - 0.15) * 0.6) } };
end

---How far e's body reaches toward the camera from where it stands (units).
function M.depth(e)
    if M.person(e) then return 0.1 * M.height(e); end
    return math.max(0.3, (M.radius(e) - 0.15) * 0.6);
end

local function bandAt(bands, f)
    for _, b in ipairs(bands) do if f <= b[1] then return b[2]; end end
    return bands[#bands][2];
end

M.NEAR = 40;   -- yalms from you: anyone further never stands in front of a ring

---The screen pixels a unit across at depth w (nil: unknown).
function M.across(cam, w)
    local p = cam and cam.proj;
    if not p or not cam.vw or not w or w <= 0 then return nil; end
    return math.abs(p._11) * cam.vw * 0.5 * (cam.kx or 1) / w;
end

-- A body on the screen, from its bones: the screen cut into M.SIL_N bands from its top to its bottom; in each, from
-- its leftmost bone to its rightmost, M.SIL_PAD yalms more each side (flesh, clothes, hair round the bones), and
-- how near the camera its nearest bone there is. Follows every pose (arms up, a lunge, a tail).
M.SIL_N = 10;
M.SIL_PAD = 0.1;    -- yalms round the bones
M.SIL_HAIR = 0.1;   -- yalms more over the topmost bone (hair, a hat, ears)

local PX, PY, PW = {}, {}, {};   -- (the bones on the screen: kept between calls, none made a frame)

---e's body on the screen from its bones (nil: too few of them in front of the camera).
function M.silhouette(cam, project, e, bones)
    local np, top, bottom = 0, math.huge, -math.huge;
    for _, b in ipairs(bones) do
        local px, py, pw = project(cam, b.x, b.h, b.y);
        if type(px) == 'number' and type(py) == 'number' and px == px and py == py then
            np = np + 1;
            PX[np], PY[np], PW[np] = px, py, (type(pw) == 'number' and pw == pw) and pw or false;
            if py < top then top = py; end
            if py > bottom then bottom = py; end
        end
    end
    if np < 3 then return nil; end
    local _, _, fw = project(cam, e.x, e.z, e.y);
    local kx = M.across(cam, fw or (PW[1] or nil)) or 50;
    local pad = M.SIL_PAD * kx;
    top, bottom = top - pad - M.SIL_HAIR * kx, bottom + pad * 0.5;
    local n, span = M.SIL_N, math.max(1, bottom - top);
    local slices = {};
    for k = 1, np do
        local qx, qy, qw = PX[k], PY[k], PW[k] or nil;
        local i = math.max(1, math.min(n, math.floor((qy - top) / span * n) + 1));
        local sl = slices[i];
        if not sl then sl = { l = qx, r = qx, near = qw }; slices[i] = sl;
        else
            if qx < sl.l then sl.l = qx; end
            if qx > sl.r then sl.r = qx; end
            if qw and (not sl.near or qw < sl.near) then sl.near = qw; end
        end
    end
    -- a band with no bone in it (hair over the head, a gap between joints): as its nearest neighbours
    for i = 1, n do
        if not slices[i] then
            local up, dn;
            for j = i - 1, 1, -1 do if slices[j] and not slices[j].fill then up = slices[j]; break; end end
            for j = i + 1, n do if slices[j] and not slices[j].fill then dn = slices[j]; break; end end
            local a2, b2 = up or dn, dn or up;
            if a2 then
                slices[i] = { l = math.min(a2.l, b2.l), r = math.max(a2.r, b2.r),
                    near = math.min(a2.near or math.huge, b2.near or math.huge), fill = true };
                if slices[i].near == math.huge then slices[i].near = nil; end
            end
        end
    end
    local left, right, nearest = math.huge, -math.huge, math.huge;
    for i = 1, n do
        local sl = slices[i];
        if sl then
            sl.l, sl.r = sl.l - pad, sl.r + pad;
            left, right = math.min(left, sl.l), math.max(right, sl.r);
            if sl.near and sl.near < nearest then nearest = sl.near; end
        end
    end
    return { slices = slices, n = n, top = top, bottom = bottom, left = left, right = right,
        near = nearest < math.huge and nearest or nil, feather = math.max(2 * theme.s, 0.03 * kx) };
end

---Where e's body covers the screen, for M.shows: nil when behind the camera. From its bones (M.silhouette);
---without them, an outline by kind and height.
function M.cover(cam, project, e)
    if M.shape(e) then
        local ok, bones = pcall(M.sys.bones, e.idx);
        local c = ok and bones and M.silhouette(cam, project, e, bones);
        if c then return c; end
    end
    local h = M.height(e);
    local fx, fy, fw = project(cam, e.x, e.z, e.y);
    local hx, hy = project(cam, e.x, e.z - h, e.y);
    if not fx or not hx then return nil; end
    local k = math.max(1, (fy - hy) / h);
    local kx = M.across(cam, fw) or k;
    local bands = M.bands(e);
    local wide = 0;
    for _, b in ipairs(bands) do wide = math.max(wide, b[2]); end
    local feather = math.max(2 * theme.s, 0.03 * kx);   -- (inside the outline: nothing past it is hidden)
    local reach = wide * kx;
    return { fx = fx, fy = fy, hx = hx, hy = hy, kx = kx, bands = bands, feather = feather,
        top = hy, bottom = fy + 0.1 * k, near = fw and (fw - M.depth(e)) or nil,
        left = math.min(fx, hx) - reach, right = math.max(fx, hx) + reach };
end

---How much of a ring point at (x, y), d deep, shows, 0-1: none where a body nearer the camera than the
---point covers it (covers: from M.cover), fading out over a few pixels just inside its outline.
function M.shows(x, y, d, covers)
    if not covers then return 1; end
    local v = 1;
    for _, c in ipairs(covers) do
        if c.slices then
            if x > c.left and x < c.right and y > c.top and y < c.bottom then
                local i = math.max(1, math.min(c.n, math.floor((y - c.top) / math.max(1, c.bottom - c.top) * c.n) + 1));
                local sl = c.slices[i];
                if sl and (not d or not sl.near or d > sl.near) then
                    local m = 1 + math.max((sl.l - x) / c.feather, (x - sl.r) / c.feather, (c.top - y) / c.feather,
                        (y - c.bottom) / c.feather);
                    m = math.max(0, math.min(1, m));
                    if m < v then v = m; end
                end
            end
        elseif (not d or not c.near or d > c.near) and x > c.left and x < c.right
            and y > c.top and y < c.bottom then
            local span = c.fy - c.hy;
            local f = span > 0 and (c.fy - y) / span or 0;
            local cx = c.fx + (c.hx - c.fx) * math.max(0, math.min(1, f));
            local half = bandAt(c.bands, f) * c.kx;
            local m = 1 + math.max((math.abs(x - cx) - half) / c.feather, (y - c.bottom) / c.feather,
                (c.top - y) / c.feather);
            m = math.max(0, math.min(1, m));
            if m < v then v = m; end
        end
    end
    return v;
end

---The camera's place in the world (x, height, y, as targeting.project takes them), from its view matrix.
function M.eye(v)
    local tx, ty, tz = v._41, v._42, v._43;
    return -(tx * v._11 + ty * v._12 + tz * v._13), -(tx * v._21 + ty * v._22 + tz * v._23),
        -(tx * v._31 + ty * v._32 + tz * v._33);
end

M.WALL_EVERY, M.WALL_FADE, M.WALL_A = 0.25, 0.2, 0.25;   -- seconds between looks, to fade; how much shows
M.walls = {};

---How much of idx's markers show for walls (M.WALL_A behind one, 1 not), looking every M.WALL_EVERY seconds.
function M.seen(idx, e, cam, t)
    local f = M.fade(idx, t, M.sys.walled, e, cam);
    return M.WALL_A + (1 - M.WALL_A) * f;
end

---1 while test(...) says no wall, 0 while it says one, fading between over M.WALL_FADE seconds; test looked at
---every M.WALL_EVERY seconds (key: whose).
function M.fade(key, t, test, ...)
    local w = M.walls[key];
    if not w then w = {}; M.walls[key] = w; end
    if not w.at or t - w.at >= M.WALL_EVERY or t < w.at then
        w.at = t;
        local ok, b = pcall(test, ...);
        b = ok and b == true;
        if b ~= (w.walled or false) then
            local k = w.since and math.min(1, (t - w.since) / M.WALL_FADE) or 1;
            w.walled, w.since = b, t - (1 - k) * M.WALL_FADE;
        end
    end
    local k = w.since and math.max(0, math.min(1, (t - w.since) / M.WALL_FADE)) or 1;
    return w.walled and 1 - k or k;
end

M.RING_K = 0.6;   -- the ring's radius: this share of the hitbox (or a person's 0.55), plus 0.15
M.RING_MIN = 0.4;   -- the smallest ring (from bones: just past them)
M.PERSON_RING = 1.2;   -- the largest a person's ring is (a Galka's, arms out, about 0.9)

---The ring's radius (yalms): from the bones; without them the hitbox, else the model's size, else a person's.
function M.radius(e)
    local sh = M.shape(e);
    -- from the bones: as wide as the body is to each side (Carbuncle's tail, a hare's ears don't grow it);
    -- facing unknown, as far as most of them reach
    if sh then
        return math.max(M.RING_MIN, math.min(M.person(e) and M.PERSON_RING or 6, (sh.across or sh.reach) + M.SHAPE_PAD));
    end
    local r;
    if (e.hitbox or 0) > 0.1 and e.hitbox < 15 then r = e.hitbox;
    elseif bit.band(e.spawn or 0, SPAWN_MOB) ~= 0 and (e.size or 0) > 0 then r = e.size * 0.9;
    else r = 0.55; end
    -- (the hitbox reaches well past the body: an Ifrit's 3.0, a Carbuncle's 0.8)
    return math.max(0.45, math.min(6, r * M.RING_K + 0.15));
end

-- A creature's body as a box on the ground, by its height: half as long as it is tall each way along the way
-- it faces (head and tail), a fifth as wide each side, up to most of its height. People: their outline.
M.SOLID = { along = 0.5, across = 0.22, up = 0.85, on = true };

---e's body as a box (nil for people): middle x, y; feet z and top (height is negative up); facing (fx, fy);
---half length a and half width b.
function M.solid(e)
    if M.person(e) then return nil; end
    local sh = M.shape(e);
    if sh then
        local face = M.facing(e) or 0;
        return { x = e.x, y = e.y, z = e.z - math.max(0.05, sh.low), top = e.z - sh.top,
            fx = math.cos(face), fy = math.sin(face), u0 = sh.u0, u1 = sh.u1, w0 = sh.w0, w1 = sh.w1 };
    end
    local h = M.height(e);
    local face = M.facing(e);
    local a, b = M.SOLID.along * h, M.SOLID.across * h;
    if not face then a = math.max(a, b); b = a; face = 0; end
    -- a hovering Wyvern: its body from where it hovers up, not from the ground
    local lift = (bit.band(e.spawn or 0, SPAWN_PET) ~= 0 and e.ownerJob == DRG) and M.WYVERN_LIFT or 0.05;
    return { x = e.x, y = e.y, z = e.z - lift, top = e.z - M.SOLID.up * h, fx = math.cos(face), fy = math.sin(face),
        a = a, b = b };
end

-- Whether the segment from the eye (ex, ez, ey) to (px, pz, py) passes through box s grown by g (0..1).
local function cuts(s, g, ex, ez, ey, px, pz, py)
    local function loc(x, z, y)
        local dx, dy = x - s.x, y - s.y;
        return dx * s.fx + dy * s.fy, -dx * s.fy + dy * s.fx, z;
    end
    local au, aw, az = loc(ex, ez, ey);
    local bu, bw, bz = loc(px, pz, py);
    local top = s.z + (s.top - s.z) * g;   -- (grown or shrunk from the ground up: a tail lies low)
    local u0, u1, w0, w1 = s.u0 or -s.a, s.u1 or s.a, s.w0 or -s.b, s.w1 or s.b;
    local uc, wc = (u0 + u1) / 2, (w0 + w1) / 2;   -- (grown or shrunk round its middle)
    local uh, wh = (u1 - u0) / 2 * g, (w1 - w0) / 2 * g;
    local t0, t1 = 0, 1;
    for _, ax in ipairs({ { au, bu, uc - uh, uc + uh }, { aw, bw, wc - wh, wc + wh }, { az, bz, top, s.z } }) do
        local p0, d, lo, hi = ax[1], ax[2] - ax[1], ax[3], ax[4];
        if math.abs(d) < 1e-9 then
            if p0 < lo or p0 > hi then return false; end
        else
            local ta, tb = (lo - p0) / d, (hi - p0) / d;
            if ta > tb then ta, tb = tb, ta; end
            t0, t1 = math.max(t0, ta), math.min(t1, tb);
            if t0 > t1 then return false; end
        end
    end
    return t0 < 0.999;
end

---How much of a ring point (px, pz, py) shows past body s seen from the eye: 0 behind its core, 0.5 behind
---its edge, 1 clear.
function M.through(s, ex, ez, ey, px, pz, py)
    if not s then return 1; end
    if not cuts(s, 1, ex, ez, ey, px, pz, py) then return 1; end
    return cuts(s, 0.85, ex, ez, ey, px, pz, py) and 0 or 0.5;
end

---Whether markers are drawn now: XIHQ's UI shown, no event or cutscene, not faded out.
function M.visible()
    if not M.arrowOn() and not M.ringOn() and not M.selfOn() then return false; end
    local okS, shown = pcall(M.sys.shown);
    if not okS or not shown then return false; end
    local okE, ev = pcall(M.sys.event);
    if okE and ev then return false; end
    return true;
end

local function col(c, a) return theme.u32(c, math.max(0, math.min(1, a))); end
local function mix(c, w, f) return { c[1] + (w[1] - c[1]) * f, c[2] + (w[2] - c[2]) * f, c[3] + (w[3] - c[3]) * f }; end
local WHITE = { 1, 1, 1 };

-- ---------------------------------------------------------------- the ring

M.RING_N = 96;                       -- points round the circle (fine enough to pass behind legs)
M.ARCS, M.GAP = 3, 0.16;             -- arcs, and the share of each third left as a gap
M.SPIN = 0.35;                       -- radians a second

-- ---------------------------------------------------------------- the ground

M.GROUND_N = 16;       -- heights round a ring, laid on the ground between them (a slope, steps)
M.GROUND_SPAN = 1.5;   -- yalms up and down from the feet the ground is looked for
M.GROUND_SLOPE = 0.7;  -- the most the ground rises or falls a yalm out from the feet (heights past it: none)
M.GROUND_EVERY = 1;    -- seconds a ring's ground is kept while its target stands still
-- A height round the ring further than this from the target's own (where its model is drawn) is not taken: the
-- ring lies at the target's height there (lifted M.RING_LIFT), not tilted up or down to it. (As TargetRing, which
-- lays its ring at the drawn model's height: the zone mesh can be a step, a ledge or a wall's foot.)
M.GROUND_TRUST = 0.25;
M.GROUND_STEP = 8;     -- heights looked for a frame when a ring's ground is looked for again (the old one shown meanwhile)
M.FLOOR_GRID = 0.0625; -- yalms: grounds kept by place, x and y to this
M.FLOOR_Z = 0.25;      -- and the height they were looked for from to this
M.FLOOR_KEEP = 4096;   -- places kept, then all let go
M.floorKept = { n = 0, h = {} };

---The ground under (x, y) from height z: the zone mesh's topmost surface within M.GROUND_SPAN up or down; nil
---when none. One walk down the mesh (mesh:first); a mesh without it: halved 7 times (8 walks).
function M.floorLook(mesh, x, z, y)
    local near = require('lib.ximesh').NEAR or 0.3;   -- (a hit this close to a segment's end doesn't count)
    local top, bot = z - M.GROUND_SPAN, z + M.GROUND_SPAN;
    if mesh.first then
        local t = mesh:first(x, top, y, x, bot + near, y);
        return t and top + (bot + near - top) * t or nil;
    end
    if not mesh:blocked(x, top, y, x, bot + near, y) then return nil; end
    local lo, hi = top, bot;
    for _ = 1, 7 do
        local mid = (lo + hi) / 2;
        if mesh:blocked(x, lo, y, x, mid + near, y) then hi = mid; else lo = mid; end
    end
    return (lo + hi) / 2;
end
M.RING_LIFT = 0.05;    -- yalms the ring lies over the ground
M.grounds = {};
M.groundsNext = {};    -- a ring's ground being looked for again, M.GROUND_STEP heights a frame

---The ground round (x, y) at radius r: a function from an angle to a height, from M.GROUND_N heights
---(looked for again when the target moves, the ring changes size or M.GROUND_EVERY seconds pass). nil
---when the ground isn't known (the ring stays flat at z). A ring's first ground is looked for at once; looked
---for again, M.GROUND_STEP heights a frame, the one before shown until it's done (no frame does all of it).
function M.ground(key, x, y, z, r, t)
    local g = M.grounds[key];
    if not g or math.abs(g.x - x) + math.abs(g.y - y) > 0.15 or math.abs(g.z - z) > 0.15 or g.r ~= r
        or t - g.at >= M.GROUND_EVERY or t < g.at then
        local p = M.groundsNext[key];
        if not p then
            p = { x = x, y = y, z = z, r = r, at = t, h = {}, raw = {}, i = 0, found = 0 };
            M.groundsNext[key] = p;
        end
        local n, raw = M.GROUND_N, p.raw;
        local x, y, z, r = p.x, p.y, p.z, p.r;   -- (where it was when the look began)
        -- a height at the search's edge (nothing found nearer) or steeper than ground goes: none
        local far = math.min(M.GROUND_SPAN - 0.1, math.max(0.4, r * M.GROUND_SLOPE));
        local last = g and math.min(n, p.i + M.GROUND_STEP) or n;
        for i = p.i, last - 1 do
            local a = i / n * 2 * math.pi;
            local ok, h = pcall(M.sys.floor, x + math.cos(a) * r, z, y + math.sin(a) * r);
            h = ok and tonumber(h) or nil;
            if h and math.abs(h - z) > far then h = nil; end
            if h and math.abs(h - z) > M.GROUND_TRUST then h = z; end
            raw[i] = h;
            if h then p.found = p.found + 1; end
        end
        p.i = last;
        if last >= n then
            M.groundsNext[key] = nil;
            g = p;
            g.none = p.found == 0;
            -- one height off from both neighbours, which agree: theirs
            for i = 0, n - 1 do
                local h, u, v = raw[i], raw[(i - 1) % n], raw[(i + 1) % n];
                g.h[i] = (h and u and v and math.abs(u - v) < 0.3 and math.abs(h - (u + v) / 2) > 0.4) and (u + v) / 2 or h;
            end
            -- a gap: between the nearest heights found on either side
            for i = 0, n - 1 do
                if not raw[i] and not g.none then
                    local b, f = 1, 1;
                    while not raw[(i - b) % n] and b < n do b = b + 1; end
                    while not raw[(i + f) % n] and f < n do f = f + 1; end
                    local hb, hf = raw[(i - b) % n], raw[(i + f) % n];
                    if hb and hf then g.h[i] = hb + (hf - hb) * b / (b + f); end
                end
                g.h[i] = g.h[i] or z;
            end
            g.raw = nil;
            M.grounds[key] = g;
        end
    end
    local lift = M.RING_LIFT;
    if g.none then return function () return z - lift; end; end
    local n, h = M.GROUND_N, g.h;
    return function (a)
        local f = (a / (2 * math.pi)) % 1 * n;
        local i = math.floor(f);
        local w = f - i;
        return h[i % n] * (1 - w) + h[(i + 1) % n] * w - lift;
    end;
end

M.SIGHT_N = 24;        -- points round a ring looked at from the camera for walls (a fence in front of it)
M.SIGHT_EVERY = 0.2;   -- seconds between looks
M.SIGHT_LOW = { 0.12, 0.35 };   -- yalms over the ground a ring point is looked at (hidden only when both are)
M.SIGHT_SKIP = 0.6;    -- yalms short of the point the look stops (its own ground)
M.sights = {};

---How much of a ring shows past walls, by angle: a function from an angle to 0..1, from M.SIGHT_N points on it
---(each hidden when the zone mesh stands between the camera and it), looked at again every M.SIGHT_EVERY
---seconds. nil when nothing hides it.
function M.sight(key, cam, x, y, z, r, zf, t)
    local g = M.sights[key];
    if not g or g.r ~= r or math.abs(g.x - x) + math.abs(g.y - y) > 1 then
        g = { x = x, y = y, r = r, want = {}, cur = {} };
        M.sights[key] = g;
    end
    if not g.at or t - g.at >= M.SIGHT_EVERY or t < g.at or math.abs(g.x - x) + math.abs(g.y - y) > 0.15 then
        g.at, g.x, g.y = t, x, y;
        local ex, ez, ey;
        if cam and cam.view then ex, ez, ey = M.eye(cam.view); end
        for i = 0, M.SIGHT_N - 1 do
            local a = i / M.SIGHT_N * 2 * math.pi;
            local px, py, gz = x + math.cos(a) * r, y + math.sin(a) * r, zf and zf(a) or z;
            -- looked at low (a rock or a crate hides it too), but the last M.SIGHT_SKIP of the way to it left out:
            -- the ground right round a point brushes a low ray without standing in front of it
            local function hid(up)
                local bx, bz, by = px, gz - up, py;
                if ex then
                    local dx, dz, dy = ex - bx, ez - bz, ey - by;
                    local len = math.sqrt(dx * dx + dz * dz + dy * dy);
                    if len <= M.SIGHT_SKIP + 0.1 then return false; end
                    local f = M.SIGHT_SKIP / len;
                    bx, bz, by = bx + dx * f, bz + dz * f, by + dy * f;
                end
                local ok, b = pcall(M.sys.hidden, cam, bx, bz, by);
                return ok and b == true;
            end
            local want = (hid(M.SIGHT_LOW[1]) and hid(M.SIGHT_LOW[2])) and 0 or 1;
            g.want[i] = want;
            if g.cur[i] == nil then g.cur[i] = want; end
        end
    end
    -- each point eases to what it should be (no flicker as the camera moves)
    local dt = g.last and math.max(0, t - g.last) or 0;
    g.last = t;
    local step = math.min(1, dt / M.WALL_FADE);
    local any = false;
    for i = 0, M.SIGHT_N - 1 do
        local c = g.cur[i];
        c = c + (g.want[i] - c) * step;
        g.cur[i] = c;
        if c < 0.99 then any = true; end
    end
    if not any then return nil; end
    local n, v = M.SIGHT_N, g.cur;
    return function (a)
        local f = (a / (2 * math.pi)) % 1 * n;
        local i = math.floor(f);
        local w = f - i;
        return v[i % n] * (1 - w) + v[(i + 1) % n] * w;
    end;
end

---Screen points round a circle on the ground: { { ix, iy, ox, oy, depth } per step } for the inner (r) and
---outer (r2) edge, nil where one falls behind the camera. project: targeting.project. zf: the ground's height
---at an angle (M.ground; nil: flat at z).
---pool (optional): a table kept by the caller, its points written again (no tables made); the result is only good
---until the next call with the same pool.
function M.circle(cam, project, x, y, z, r, r2, n, turn, zf, pool)
    local pts, keep = pool and pool.pts or {}, pool and pool.q;
    if pool and not keep then keep = {}; pool.q, pool.pts = keep, pts; end
    for k = 0, n do
        local a = turn + k / n * 2 * math.pi;
        local c, s = math.cos(a), math.sin(a);
        local gz = zf and zf(a) or z;
        local ix, iy, iw = project(cam, x + c * r, gz, y + s * r);
        local ox, oy = project(cam, x + c * r2, gz, y + s * r2);
        -- (only real numbers: a NaN can come back from the game as another Lua value)
        local okP = type(ix) == 'number' and type(iy) == 'number' and type(ox) == 'number' and type(oy) == 'number'
            and ix == ix and iy == iy and ox == ox and oy == oy;
        local w = type(iw) == 'number' and iw == iw and iw or nil;
        if not okP then pts[k] = false;
        elseif keep then
            local q = keep[k];
            if not q then q = {}; keep[k] = q; end
            q[1], q[2], q[3], q[4], q[5] = ix, iy, ox, oy, w;
            pts[k] = q;
        else pts[k] = { ix, iy, ox, oy, w }; end
    end
    return pts;
end

-- Points kept for the rings over the screen (each written again a frame; ImGui takes the numbers at once).
local RING_A, RING_B = {}, {};
local V1, V2, V3, V4 = {}, {}, {}, {};
local U1, U2, U3, U4 = { 0, 0.45 }, { 1, 0.45 }, { 1, 0.55 }, { 0, 0.55 };   -- along a band: its middle
local UV00, UV10, UV11, UV01 = { 0, 0 }, { 1, 0 }, { 1, 1 }, { 0, 1 };
local function v2(v, x, y) v[1], v[2] = x, y; return v; end

---Whether step k of n is in one of the arcs (not a gap).
function M.inArc(k, n)
    local per = n / M.ARCS;
    local f = (k % per) / per;
    return f < 1 - M.GAP;
end

---Only the covers that can reach the ring's points (pts: from M.circle).
local function reaching(pts, n, covers)
    if not covers or #covers == 0 then return nil; end
    local l, rt, tp, bt, far = math.huge, -math.huge, math.huge, -math.huge, -math.huge;
    for k = 0, n do
        local q = pts[k];
        if q and q[1] and q[2] and q[3] and q[4] then
            l, rt = math.min(l, q[1], q[3]), math.max(rt, q[1], q[3]);
            tp, bt = math.min(tp, q[2], q[4]), math.max(bt, q[2], q[4]);
            if q[5] then far = math.max(far, q[5]); end
        end
    end
    local out = {};
    for _, c in ipairs(covers) do
        if c.right > l and c.left < rt and c.bottom + c.feather > tp and c.top - c.feather < bt
            and (not c.near or far == -math.huge or c.near < far) then
            out[#out + 1] = c;
        end
    end
    return #out > 0 and out or nil;
end
M.reaching = reaching;

---The ring round (x, y, z): arcs of a band with a soft glow round them and a bright inner edge, left out
---where a body nearer the camera covers it (covers: from M.cover).
function M.ring(dl, cam, project, x, y, z, r, tint, a, t, pulse, covers, zf, seen)
    local n = M.RING_N;
    local turn = t * M.SPIN;
    local band = math.max(0.12, r * 0.13);
    local p = M.circle(cam, project, x, y, z, r, r + band, n, turn, zf, RING_A);
    local glow = M.circle(cam, project, x, y, z, r - band * 0.6, r + band * 2.2, n, turn, zf, RING_B);
    covers = reaching(glow, n, covers);
    local lit = mix(tint, WHITE, 0.55);
    local pa = a * (pulse and (0.82 + 0.18 * math.sin(t * 3.2)) or 1);
    local function mid(q0, q1) return (q0[1] + q1[1]) / 2, (q0[2] + q1[2]) / 2, q0[5] and q1[5] and (q0[5] + q1[5]) / 2; end
    for k = 0, n - 1 do
        local g0, g1 = glow[k], glow[k + 1];
        local v = 0;
        if g0 and g1 then
            local mx, my, md = mid(g0, g1);
            v = M.shows(mx, my, md, covers) * (seen and seen(turn + (k + 0.5) / n * 2 * math.pi) or 1);
        end
        if v > 0.02 then
            dl:AddQuadFilled(v2(V1, g0[1], g0[2]), v2(V2, g0[3], g0[4]), v2(V3, g1[3], g1[4]), v2(V4, g1[1], g1[2]),
                col(tint, 0.13 * pa * v));
        end
    end
    for k = 0, n - 1 do
        local q0, q1 = p[k], p[k + 1];
        local v = 0;
        if q0 and q1 and M.inArc(k, n) then
            local mx, my, md = mid(q0, q1);
            v = M.shows(mx, my, md, covers) * (seen and seen(turn + (k + 0.5) / n * 2 * math.pi) or 1);
        end
        if v > 0.02 then
            dl:AddQuadFilled(v2(V1, q0[1], q0[2]), v2(V2, q0[3], q0[4]), v2(V3, q1[3], q1[4]), v2(V4, q1[1], q1[2]),
                col(tint, 0.55 * pa * v));
            dl:AddLine(v2(V1, q0[1], q0[2]), v2(V2, q1[1], q1[2]), col(lit, 0.95 * pa * v), 2 * theme.s);
        end
    end
end

-- ---------------------------------------------------------------- the arrow

-- The arrow, in units of half its width, y down, its point at (0, 0): a slim dart pointing down, its top cut in
-- by a shallow notch. Drawn as a soft glow, a rim in the target's colour, a lighter body and a bright streak.
M.DART = { top = -3.0, notch = -2.45, rows = 4 };
M.MID_Y = -1.5;   -- the dart's middle, which it is grown round

---The dart as convex pieces in screen space: { quads = { {p1, p2, p3, p4}, ... }, tris = {} }, in rows from its top to
---its point (so a body in front can hide part of it). (px, py): its point; w: half its width in pixels; grow:
---scale about its middle.
function M.crest(px, py, w, grow)
    grow = grow or 1;
    local my, D = M.MID_Y, M.DART;
    local function at(u, v) return { px + u * w * grow, py + (my + (v - my) * grow) * w }; end
    local out = { quads = {}, tris = {} };
    local function row(f)
        return at(-1 + f, D.top * (1 - f)), at(0, D.notch * (1 - f)), at(1 - f, D.top * (1 - f));
    end
    local l0, c0, r0 = row(0);
    for k = 1, D.rows do
        local l1, c1, r1 = row(k / D.rows);
        out.quads[#out.quads + 1] = { l0, c0, c1, l1 };
        out.quads[#out.quads + 1] = { c0, r0, r1, c1 };
        l0, c0, r0 = l1, c1, r1;
    end
    return out;
end

---How much of a piece (its corners) shows past the bodies in front of it (covers, d: as M.shows).
local function piece(pts, covers, d)
    if not covers then return 1; end
    local x, y = 0, 0;
    for _, q in ipairs(pts) do x, y = x + q[1], y + q[2]; end
    return M.shows(x / #pts, y / #pts, d, covers);
end

local function fill(dl, shape, tint, a, covers, d)
    for _, q in ipairs(shape.quads) do
        local v = piece(q, covers, d);
        if v > 0.02 then dl:AddQuadFilled(q[1], q[2], q[3], q[4], col(tint, a * v)); end
    end
    for _, tr in ipairs(shape.tris) do
        local v = piece(tr, covers, d);
        if v > 0.02 then dl:AddTriangleFilled(tr[1], tr[2], tr[3], col(tint, a * v)); end
    end
end

---The arrow, its point at (px, py), w: half its width; left out where a body nearer the camera than d (the
---arrow's depth) covers it (covers: from M.cover).
function M.arrow(dl, px, py, w, tint, a, covers, d)
    fill(dl, M.crest(px, py, w, 1.45), tint, 0.10 * a, covers, d);                 -- glow
    fill(dl, M.crest(px, py, w, 1.2), tint, 0.22 * a, covers, d);
    fill(dl, M.crest(px, py, w, 1), mix(tint, WHITE, 0.15), 0.95 * a, covers, d);  -- rim
    fill(dl, M.crest(px, py - 0.12 * w, w, 0.72), mix(tint, WHITE, 0.55), 0.9 * a, covers, d);   -- body
    -- a bright streak down its middle
    local streak = { quads = {}, tris = {} };
    local y0, y1 = py + (M.DART.notch + 0.25) * w, py - 0.55 * w;
    for k = 0, 2 do
        local f0, f1 = k / 3, (k + 1) / 3;
        local h0, h1 = 0.1 * w * (1 - f0), 0.1 * w * (1 - f1);
        local a0, a1 = y0 + (y1 - y0) * f0, y0 + (y1 - y0) * f1;
        streak.quads[#streak.quads + 1] = { { px - h0, a0 }, { px + h0, a0 }, { px + h1, a1 }, { px - h1, a1 } };
    end
    fill(dl, streak, WHITE, 0.7 * a, covers, d);
    return { px, py + M.MID_Y * w };
end

---Locked on: four brackets turning round the arrow, pointing in.
function M.brackets(dl, cx, cy, r, tint, a, t, covers, d)
    local turn = t * 1.1;
    for k = 0, 3 do
        local ang = turn + k * math.pi / 2;
        local c, s = math.cos(ang), math.sin(ang);
        local tx, ty = cx + c * r, cy + s * r;   -- the point, nearest the arrow
        local bx, by = cx + c * (r + 0.42 * r), cy + s * (r + 0.42 * r);
        local nx, ny = -s * 0.26 * r, c * 0.26 * r;
        local tri = { { bx + nx, by + ny }, { tx, ty }, { bx - nx, by - ny } };
        local v = piece(tri, covers, d);
        if v > 0.02 then dl:AddTriangleFilled(tri[1], tri[2], tri[3], col(mix(tint, WHITE, 0.3), 0.9 * a * v)); end
    end
end

-- ---------------------------------------------------------------- XIV's art

M.VFX = { band = 'uitgl01_o', bandGlow = 'uitgl02_o', head = 'uitgl05_o', headGlow = 'uitgl06_o',
    chev = 'uitgl10_o', chevGlow = 'uitgl11_o' };
M.CURSOR = { glow = 3, line = 4, subGlow = 5, subLine = 6, lockLine = 1, lockGlow = 2 };
M.REAR = 0.25;   -- the share of an enemy's ring left open behind it

---The way e faces on the ground, as an angle in x, y (nil: unknown). The game's heading turns clockwise.
function M.facing(e)
    if not e.yaw then return nil; end
    return -e.yaw;
end

---A picture lying on the ground at (cx, cy, z): its right (+u) along (ux, uy), its top along (vx, vy), hs
---yalms from its middle to each side. Hidden as the ring is (covers).
local function decal(dl, tex, cam, project, cx, cy, z, ux, uy, vx, vy, hs, c, alpha, covers)
    if alpha <= 0.02 then return; end
    -- (corners fu, fv: -1..1 from the middle, fv 1 the top)
    local ax, ay = project(cam, cx + (ux * -1 + vx * 1) * hs, z, cy + (uy * -1 + vy * 1) * hs);
    local bx, by = project(cam, cx + (ux * 1 + vx * 1) * hs, z, cy + (uy * 1 + vy * 1) * hs);
    local qx, qy = project(cam, cx + (ux * 1 + vx * -1) * hs, z, cy + (uy * 1 + vy * -1) * hs);
    local dx, dy = project(cam, cx + (ux * -1 + vx * -1) * hs, z, cy + (uy * -1 + vy * -1) * hs);
    local mx, my, mw = project(cam, cx, z, cy);
    if not (ax and bx and qx and dx and mx) then return; end
    local v = M.shows(mx, my, mw, covers);
    if v <= 0.02 then return; end
    dl:AddImageQuad(tex.ptr, v2(V1, ax, ay), v2(V2, bx, by), v2(V3, qx, qy), v2(V4, dx, dy), UV00, UV10, UV11, UV01,
        col(c, alpha * v));
end

---The ring with XIV's art: its band (lines over a glow) round the target; an enemy's open behind it, with
---the arrowhead where it faces and chevrons at its sides. False when the art isn't there (draw M.ring).
function M.xivRing(dl, cam, project, e, r, tint, a, covers, enemy, zf, seen)
    local band, glow = M.sys.vfx(M.VFX.band), M.sys.vfx(M.VFX.bandGlow);
    if not band then return false; end
    local n = M.RING_N;
    local face = M.facing(e);
    local open = enemy and face ~= nil;
    local bw = math.max(0.22, r * 0.24);
    local lines = M.circle(cam, project, e.x, e.y, e.z, r - bw / 2, r + bw / 2, n, face or 0, zf, RING_A);
    local soft = glow and M.circle(cam, project, e.x, e.y, e.z, r - bw * 1.4, r + bw * 1.4, n, face or 0, zf, RING_B);
    covers = reaching(soft or lines, n, covers);
    local lit = mix(tint, WHITE, 0.45);
    local lo, hi = math.floor(n * (0.5 - M.REAR / 2)), math.ceil(n * (0.5 + M.REAR / 2));
    local function strip(pts, tex, c, alpha)
        for k = 0, n - 1 do
            local q0, q1 = pts[k], pts[k + 1];
            if q0 and q1 and not (open and k >= lo and k < hi) then
                local v = M.shows((q0[1] + q1[1]) / 2, (q0[2] + q1[2]) / 2, q0[5] and q1[5] and (q0[5] + q1[5]) / 2, covers)
                    * (seen and seen((face or 0) + (k + 0.5) / n * 2 * math.pi) or 1);
                if v > 0.02 then
                    -- across the band: the strip's width; along it, only the strip's middle (its ends are capped)
                    dl:AddImageQuad(tex.ptr, v2(V1, q0[1], q0[2]), v2(V2, q0[3], q0[4]), v2(V3, q1[3], q1[4]),
                        v2(V4, q1[1], q1[2]), U1, U2, U3, U4, col(c, alpha * v));
                end
            end
        end
    end
    if soft then strip(soft, glow, tint, 0.8 * a); end
    strip(lines, band, lit, a);
    if open then
        local fx, fy = math.cos(face), math.sin(face);
        local head, headGlow = M.sys.vfx(M.VFX.head), M.sys.vfx(M.VFX.headGlow);
        local hs = math.max(0.3, r * 0.3);
        local cx, cy = e.x + fx * (r + hs * 0.55), e.y + fy * (r + hs * 0.55);
        local hz = zf and zf(face) or e.z;
        local hv = seen and seen(face) or 1;
        if headGlow then decal(dl, headGlow, cam, project, cx, cy, hz, -fy, fx, fx, fy, hs * 1.15, tint, 0.6 * a * hv, covers); end
        if head then decal(dl, head, cam, project, cx, cy, hz, -fy, fx, fx, fy, hs, lit, a * hv, covers); end
        local chev, chevGlow = M.sys.vfx(M.VFX.chev), M.sys.vfx(M.VFX.chevGlow);
        for side = -1, 1, 2 do
            local ox, oy = -fy * side, fx * side;   -- out from the flank
            local hc = math.max(0.2, r * 0.18);
            local qx, qy = e.x + ox * (r + hc * 0.9), e.y + oy * (r + hc * 0.9);
            local qz = zf and zf(math.atan2(oy, ox)) or e.z;
            local qv = seen and seen(math.atan2(oy, ox)) or 1;
            if chevGlow then decal(dl, chevGlow, cam, project, qx, qy, qz, ox, oy, fx, fy, hc * 1.15, tint, 0.6 * a * qv, covers); end
            if chev then decal(dl, chev, cam, project, qx, qy, qz, ox, oy, fx, fy, hc, lit, a * qv, covers); end
        end
    end
    return true;
end

---A piece drawn in bands top to bottom, each hidden as the arrow is: its middle bottom at (px, py), hgt
---pixels tall. ang: turned about (rx, ry) (lock-on ring).
local function cursorPiece(dl, n, px, py, hgt, c, alpha, covers, d)
    local tex, u0, v0, u1, v1, w, h = M.sys.cursor(n);
    if not tex then return false; end
    local wid = hgt * w / h;
    local bands = covers and 4 or 1;
    for i = 0, bands - 1 do
        local f0, f1 = i / bands, (i + 1) / bands;
        local y0, y1 = py - hgt + hgt * f0, py - hgt + hgt * f1;
        local va, vb = v0 + (v1 - v0) * f0, v0 + (v1 - v0) * f1;
        local v = covers and M.shows(px, (y0 + y1) / 2, d, covers) or 1;
        if v > 0.02 then
            dl:AddImage(tex.ptr, { px - wid / 2, y0 }, { px + wid / 2, y1 }, { u0, va }, { u1, vb }, col(c, alpha * v));
        end
    end
    return true;
end

---The arrow with XIV's art (TargetCursor): glow under lines, its point at (px, py), w: the drawn arrow's
---half width (it stands as tall). sub: the V-shaped arrow. Returns its middle, or nil when not imported.
function M.xivArrow(dl, px, py, w, tint, a, covers, d, sub)
    local C = M.CURSOR;
    local hgt = 3.4 * w;
    if not cursorPiece(dl, sub and C.subGlow or C.glow, px, py, hgt, tint, 0.9 * a, covers, d) then return nil; end
    cursorPiece(dl, sub and C.subLine or C.line, px, py, hgt, mix(tint, WHITE, 0.5), a, covers, d);
    return { px, py - hgt * 0.55 };
end

---Locked on, with XIV's art: TargetCursor's ring turning round the arrow. False when not imported.
function M.xivLock(dl, cx, cy, rad, tint, a, t, covers, d)
    local C = M.CURSOR;
    local ok = false;
    a = a * (covers and M.shows(cx, cy, d, covers) or 1);
    for _, piece in ipairs({ { C.lockGlow, tint, 0.8 }, { C.lockLine, mix(tint, WHITE, 0.4), 1 } }) do
        local tex, u0, v0, u1, v1 = M.sys.cursor(piece[1]);
        if tex then
            ok = true;
            local ang = t * 0.9;
            local c, s = math.cos(ang), math.sin(ang);
            local function at(x, y) return { cx + (x * c - y * s) * rad, cy + (x * s + y * c) * rad }; end
            if a > 0.02 then
                dl:AddImageQuad(tex.ptr, at(-1, -1), at(1, -1), at(1, 1), at(-1, 1), { u0, v0 }, { u1, v0 }, { u1, v1 },
                    { u0, v1 }, col(piece[2], piece[3] * a));
            end
        end
    end
    return ok;
end

-- ---------------------------------------------------------------- each frame

---How much of e shows past the bodies in front of it (covers), 0-1: points up its middle, feet to top (hb).
function M.inView(cam, project, e, hb, d, covers)
    local seen, n = 0, 0;
    for _, f in ipairs({ 0.1, 0.3, 0.5, 0.7, 0.9 }) do
        local px, py = project(cam, e.x, e.z - hb * f, e.y);
        if px then seen, n = seen + M.shows(px, py, d, covers), n + 1; end
    end
    return n > 0 and seen / n or 1;
end

-- Someone near is worked out as a cover (their outline, from their bones) only where they could reach the
-- markers on the screen: a cheap test from where they stand, taking them as big as any body is taken to be (bones
-- past M.SHAPE_FAR are no one's). In a crowd most stand nowhere near the target's part of the screen, and reading
-- their bones a few times a second each cost frames (/xihq perf: bones.read up to 10 ms).
local AREA = { l = 0, t = 0, r = 0, b = 0, far = nil };
local function areaOf(l, t, r, b, far)
    AREA.l, AREA.t, AREA.r, AREA.b, AREA.far = l, t, r, b, far;
    return AREA;
end
---Whether o could cover any of area { l, t, r, b, far (depth: past it, nothing it covers is nearer) }. True when
---unknown (then worked out in full).
function M.mayCover(cam, project, o, area)
    local ox, oy, ow = project(cam, o.x, o.z, o.y);
    if type(ox) ~= 'number' or type(oy) ~= 'number' or ox ~= ox or oy ~= oy then return true; end
    if type(area.far) == 'number' and type(ow) == 'number' and ow > area.far then return false; end
    local big = M.SHAPE_FAR;
    local _, hy = project(cam, o.x, o.z - big, o.y);
    if type(hy) ~= 'number' or hy ~= hy then return true; end
    -- pixels a yalm where they stand: across the screen, else up it
    local k = M.across(cam, ow) or math.abs(oy - hy) / big;
    if k ~= k then return true; end
    local reach = big * k + 4;
    local top, bottom = math.min(oy, hy) - reach, math.max(oy, hy) + reach;
    return ox + reach >= area.l and ox - reach <= area.r and bottom >= area.t and top <= area.b;
end

---One target's markers. e: from sys.entity. opts.others: everyone else near (from M.others), whose bodies
---may cover the ring. Returns true when drawn.
function M.mark(dl, cam, project, e, opts, t, sw, sh)
    if M.object(e) then return M.markObject(dl, cam, project, e, opts, t, sw, sh); end
    local tint = M.COL[opts.kind] or M.COL.friend;
    -- in the game's scene its depth hides them: none of the hiding below is worked out there
    local scene = opts.scene;
    local TS = scene and require('modules.ui.targetscene');
    local a = opts.alpha * ((not scene and opts.idx) and M.seen(opts.idx, e, cam, t) or 1);
    local h = M.height(e);
    local fx, fy = project(cam, e.x, e.z, e.y);
    local hx, hy = project(cam, e.x, e.z - h, e.y);
    if not fx or not hx then return false; end
    local margin = 200;
    if (fx < -margin and hx < -margin) or (fx > sw + margin and hx > sw + margin)
        or (fy < -margin and hy < -margin) or (fy > sh + margin and hy > sh + margin) then return false; end
    local s = theme.s;
    local k = math.max(1, (fy - hy) / h);   -- pixels a unit, there
    -- anyone else's body standing nearer the camera hides both; the target's own, the ring behind it
    local others = {};
    if not scene and opts.others and #opts.others > 0 then
        -- (the markers' part of the screen, generously: the ring round the feet, the arrow over the head)
        local _, _, fw0 = project(cam, e.x, e.z, e.y);
        local rw = M.radius(e) * (opts.ringScale or 1);
        local rr = (rw * 1.5 + 1) * k + 40 * s;
        local area = areaOf(math.min(fx, hx) - rr, math.min(fy, hy) - 3 * k - 160 * s, math.max(fx, hx) + rr, fy + rr,
            type(fw0) == 'number' and (fw0 + rw + M.SHAPE_FAR) or nil);
        for _, o in ipairs(opts.others) do
            if o.idx ~= opts.idx and M.mayCover(cam, project, o, area) then others[#others + 1] = M.cover(cam, project, o); end
        end
    end
    if opts.ring then
        local r = M.radius(e) * (opts.ringScale or 1);
        local zf = M.ground(opts.idx or 'self', e.x, e.y, e.z, r, t);
        if scene then
            local _, _, fw0 = project(cam, e.x, e.z, e.y);
            local ra = opts.alpha * M.ringIn(e);
            local actor = actorOf(opts.idx);
            if not TS.xivRing(scene, M, e, actor, r, tint, ra, opts.kind == 'enemy', zf) then
                TS.ring(scene, M, e, actor, r, tint, ra, t, zf, M.across(cam, fw0) or k);
            end
        else
            -- the target's own body: a person's outline; a creature's box is looked through in the world below
            local covers = {};
            covers[1] = M.cover(cam, project, e);
            for _, c in ipairs(others) do covers[#covers + 1] = c; end
            -- a wall (a fence) between the camera and part of the ring hides that part
            local seen = M.sight(opts.idx or 'self', cam, e.x, e.y, e.z, r, zf, t);
            -- a creature's own body (a tail low along the ground) between the camera and part of the ring hides it
            local body = M.SOLID.on and not M.shape(e) and M.solid(e);   -- (with bones: its silhouette, above)
            if body and cam.view then
                local ex, ez, ey = M.eye(cam.view);
                local walls = seen;
                seen = function (ang)
                    local gz = zf and zf(ang) or e.z;
                    return M.through(body, ex, ez, ey, e.x + math.cos(ang) * r, gz - 0.02, e.y + math.sin(ang) * r)
                        * (walls and walls(ang) or 1);
                end;
            end
            local ra = a * M.ringIn(e);   -- (fading in while its size is first taken)
            if not M.xivRing(dl, cam, project, e, r, tint, ra, covers, opts.kind == 'enemy', zf, seen) then
                M.ring(dl, cam, project, e.x, e.y, e.z, r, tint, ra, t, true, covers, zf, seen);
            end
        end
    end
    if opts.arrow then
        -- the same size for everyone and everything (smaller far off); placed where the game puts its own
        local _, _, fw0 = project(cam, e.x, e.z, e.y);
        local w = M.arrowWidth(M.across(cam, fw0) or k);
        local bob = math.sin(t * 2.4) * 0.15 * w;
        local gx, gy, gz = M.anchor(e, opts.idx, t);
        local ax, az, ay = e.x, e.z - h - M.CLEAR, e.y;
        if gx then ax, az, ay = gx, gz - M.ANCHOR_GAP, gy; end
        local tx, ty, tw = project(cam, ax, az, ay);
        local tx0, ty0 = tx, ty;
        if not tx then tx, ty = hx, hy; end
        if not gx then ty = math.min(ty, hy - 3 * s - 0.5 * w); end   -- (the glow reaches half a width under the point)
        local px, py = tx, ty + bob;
        if scene then
            -- stood up in the world at its point, facing the camera; faint where something is in front of it
            if tx0 and py > -margin and py < sh + margin and px > -margin and px < sw + margin then
                TS.arrow(scene, M, cam, project, e, actorOf(opts.idx), { ax, az, ay }, M.across(cam, tw) or k, w, tint,
                    opts.alpha, opts.kind == 'sub', 0, py - ty0);
            end
        end
        -- behind a wall (the arrow's own place hidden from the camera) it fades out
        local aa = (not scene) and a * M.fade('arrow' .. tostring(opts.idx or 'self'), t, M.sys.hidden, cam, ax, az, ay) or 0;
        if aa > 0.02 and py > -margin and py < sh + margin and px > -margin and px < sw + margin then
            local covers = #others > 0 and others or nil;
            if not M.xivArrow(dl, px, py, w, tint, aa, covers, tw, opts.kind == 'sub') then
                M.arrow(dl, px, py, w, tint, aa, covers, tw);
            end
        end
    end
    if opts.locked and scene then
        -- locked on, in the game's scene: its depth hides it
        TS.lock(scene, M, cam, project, e, actorOf(opts.idx), tint, opts.alpha, t);
    elseif opts.locked then
        -- locked on: a small ring turning round the target's chest, in its colour, hidden by bodies in front
        local hb = M.bodyHeight(e);   -- (taken once: the lock ring neither moves nor resizes with idle sway)
        local lo = math.min(M.bodyLow(e), 0.8 * hb);   -- (one that hovers: its body, from its belly up)
        local tall = hb - lo;
        local cx, cy, cw = project(cam, e.x, e.z - lo - tall * M.CHEST, e.y);
        if not cx then cx, cy = (fx + hx) / 2, (fy + hy) / 2; end
        local _, _, fw = project(cam, e.x, e.z, e.y);
        local kx = M.across(cam, cw or fw) or k;
        local rad = math.max(8 * s, tall * (M.person(e) and 0.24 or 0.35) * kx);
        local covers = #others > 0 and others or nil;
        local la = a * M.fade('lock' .. tostring(opts.idx or 'self'), t, M.sys.walled, e, cam);
        -- a target behind someone (you, the camera behind you): the ring would seem to ring their head, not the
        -- target; it fades out as the target goes behind them (gone when most of it is hidden)
        if covers then la = la * math.min(1, 2 * M.inView(cam, project, e, hb, fw, covers)); end
        if la > 0.02 and not M.xivLock(dl, cx, cy, rad, tint, la, t, covers, fw) then
            M.brackets(dl, cx, cy, rad * 0.8, tint, la, t, covers, fw);
        end
    end
    return true;
end

---A thing's markers (M.object): the arrow pointing at its own point, smaller; locked on, a small ring round that
---point. No ground ring (a door's point is mid-door, a ???'s on a wall). Returns true when drawn.
function M.markObject(dl, cam, project, e, opts, t, sw, sh)
    local tint = M.COL[opts.kind] or M.COL.friend;
    local gx, gy, gz = M.anchor(e, opts.idx, t);
    if gx then
        local p = {};
        for k, v in pairs(e) do p[k] = v; end
        p.x, p.y, p.z = gx, gy, gz;
        e = p;
    end
    local px, py, pw = project(cam, e.x, e.z, e.y);
    if type(px) ~= 'number' or type(py) ~= 'number' or px ~= px or py ~= py then return false; end
    local margin = 200;
    if px < -margin or px > sw + margin or py < -margin or py > sh + margin then return false; end
    local s = theme.s;
    local _, uy = project(cam, e.x, e.z - 1, e.y);
    local kx = M.across(cam, pw) or (type(uy) == 'number' and uy == uy and math.abs(py - uy)) or 50;
    local others = {};
    if opts.others and #opts.others > 0 then
        local reach = 4 * kx + 160 * s;
        local area = areaOf(px - reach, py - reach, px + reach, py + reach,
            type(pw) == 'number' and (pw + M.SHAPE_FAR) or nil);
        for _, o in ipairs(opts.others) do
            if o.idx ~= opts.idx and M.mayCover(cam, project, o, area) then others[#others + 1] = M.cover(cam, project, o); end
        end
    end
    local covers = #others > 0 and others or nil;
    -- walls: looked for from just in front of the point, toward the camera
    local tx, tz, ty = e.x, e.z, e.y;
    if cam and cam.view then
        local ex, ez, ey = M.eye(cam.view);
        local dx, dz, dy = ex - e.x, ez - e.z, ey - e.y;
        local d = math.sqrt(dx * dx + dz * dz + dy * dy);
        if d == d and d > M.OBJECT_PULL then
            local f = M.OBJECT_PULL / d;
            tx, tz, ty = e.x + dx * f, e.z + dz * f, e.y + dy * f;
        end
    end
    local key = tostring(opts.idx or 'self');
    local a = opts.alpha * M.fade('arrow' .. key, t, M.sys.hidden, cam, tx, tz, ty);
    local drawn = false;
    if opts.arrow and a > 0.02 then
        local w = M.arrowWidth(kx);
        local bob = math.sin(t * 2.4) * 0.15 * w;
        local ax, ay = px, py - M.OBJECT_GAP * kx + bob;
        if not M.xivArrow(dl, ax, ay, w, tint, a, covers, pw, opts.kind == 'sub') then
            M.arrow(dl, ax, ay, w, tint, a, covers, pw);
        end
        drawn = true;
    end
    if opts.locked and a > 0.02 then
        local rad = math.max(8 * s, M.OBJECT_LOCK * kx);
        if not M.xivLock(dl, px, py, rad, tint, a, t, covers, pw) then
            M.brackets(dl, px, py, rad * 0.8, tint, a, t, covers, pw);
        end
        drawn = true;
    end
    return drawn;
end

M.drawn = 0;   -- markers drawn last frame (for tests and /xihq debug)
M.fast, M.FAST_EVERY = {}, 0.1;   -- the targets and you: bones read this often (their outlines follow their poses)
M.NEAR_EVERY = 0.5;   -- seconds between looks for who is near (where each is: every frame)

---Everyone near, as M.cover takes them: who from M.sys.nearby (looked for every M.NEAR_EVERY seconds),
---where from M.sys.where (now).
function M.others(t)
    local c = M.nearCache;
    if not c or t - c.at >= M.NEAR_EVERY or t < c.at then
        c = { at = t, list = {} };
        local ok, idxs = pcall(M.sys.nearby);
        for _, i in ipairs(ok and idxs or {}) do
            local e = M.sys.entity(i);
            if e and not M.object(e) then e.idx = i; c.list[#c.list + 1] = e; end
        end
        M.nearCache = c;
    end
    local out = {};
    for _, e in ipairs(c.list) do
        local x, y, z = M.sys.where(e.idx);
        if x then e.x, e.y, e.z = x, y, z; out[#out + 1] = e; end
    end
    return out;
end

local drawMarks;

---Each frame: the markers; the ring and the lock ring in the game's scene where it can (M.sceneReady).
function M.draw()
    local S = M.sceneReady();
    M.inScene = S ~= nil;
    if S then S.begin(); end
    local ok, err = pcall(drawMarks, S);
    if S then S.commit(); end   -- (nothing handed over: nothing drawn there)
    if not ok then error(err, 0); end
end

drawMarks = function (scene)
    M.drawn = 0;
    if not M.visible() then return; end
    local okF, fade = pcall(M.sys.strength);
    fade = okF and tonumber(fade) or 1;
    if fade <= 0.01 then return; end
    local tg = M.sys.targeting();
    local cam = tg.camera();
    if not cam then return; end
    local dl = M.sys.drawList();
    if not dl then return; end
    local sw, sh = M.sys.screen();
    local t = M.sys.now();
    local a = M.alpha() * fade;
    local main, sub = M.sys.targets();
    local me = M.sys.me();
    M.fast = { [main] = true, [sub] = true, [me] = true };
    local others;
    local function near()
        if not others then
            local ok, o = pcall(M.others, t);
            others = ok and o or {};
        end
        return others;
    end
    if M.selfOn() and me ~= 0 then
        local e = M.sys.entity(me);
        if e and M.mark(dl, cam, tg.project, e, { kind = 'friend', alpha = a * 0.6, ring = true, idx = me,
            others = (not scene) and near() or nil, scene = scene }, t, sw, sh) then
            M.drawn = M.drawn + 1;
        end
    end
    local function one(idx, isSub)
        if idx == 0 then return; end
        local e = M.sys.entity(idx, true);
        if not e then return; end
        local okL, locked = pcall(M.sys.locked, idx);
        local opts = { kind = M.kind(e.spawn, isSub), alpha = isSub and a * 0.85 or a, arrow = M.arrowOn(),
            -- (never under you as your own target: "Ring under yourself" alone draws that one)
            ring = M.ringOn() and idx ~= me, locked = not isSub and okL and locked == true,
            idx = idx, scene = scene };
        -- (in the game's scene its depth hides them: nobody near is looked for, but for a thing's, over the screen)
        if (opts.ring or opts.arrow) and not (scene and not M.object(e)) then opts.others = near(); end
        if M.mark(dl, cam, tg.project, e, opts, t, sw, sh) then M.drawn = M.drawn + 1; end
    end
    one(main, false);
    if sub ~= 0 and sub ~= main then one(sub, true); end
    if main == 0 and M.sys.ownArrow and M.arrowOn() then
        local okO, ox, oy = pcall(M.sys.ownArrow);
        if okO and M.markOwn(dl, ox, oy, a, t, sw, sh) then M.drawn = M.drawn + 1; end
    end
end

---The arrow over the game's own target (a Mog House's door) with its point at x, y (the game's arrow), bobbing
---as a thing's. False when it's off the screen or not known.
function M.markOwn(dl, x, y, a, t, sw, sh)
    if not finite(x) or not finite(y) then return false; end
    if x < 0 or x > sw or y < 0 or y > sh then return false; end
    local w = M.arrowWidth(math.huge);   -- (near, as a Mog House's door always is: the largest)
    local bob = math.sin(t * 2.4) * 0.15 * w;
    local tint = M.COL.friend;
    if not M.xivArrow(dl, x, y + bob, w, tint, a, nil, nil, false) then M.arrow(dl, x, y + bob, w, tint, a, nil, nil); end
    return true;
end

-- ---------------------------------------------------------------- /xihq targetmark

---/xihq targetmark probe: what the markers make of the target (to fit heights and sizes to the game).
function M.probe()
    local ok, main = pcall(M.sys.targets);
    if not ok or not main or main == 0 then return 'Target markers: nothing targeted.'; end
    local e = M.sys.entity(main, true);
    if not e then return ('Target markers: %d is not drawn.'):format(main); end
    e.idx = main;
    local g = M.grounds[main];
    local lo, hi;
    if g and not g.none then
        for _, h in pairs(g.h) do lo, hi = math.min(lo or h, h), math.max(hi or h, h); end
    end
    -- the ground straight under, looked for further down (0 to 4.5 yalms under the feet)
    local okD, deep = pcall(M.sys.floor, e.x, (e.z or 0) + 2.25, e.y);
    deep = okD and tonumber(deep) or nil;
    local okP, me = pcall(M.sys.me);
    local mine = okP and me and me ~= 0 and M.sys.entity(me);
    -- which way it faces from the camera's view (0: away from the camera), and the camera's place from it
    local faces, from = '?', '?';
    local okC, cam = pcall(function () return M.sys.targeting().camera(); end);
    if okC and cam and cam.view then
        local ex, ez, ey = M.eye(cam.view);
        local dx, dy = e.x - ex, e.y - ey;
        from = ('%.1f back, %.1f up'):format(math.sqrt(dx * dx + dy * dy), e.z - ez);
        local f = M.facing(e);
        if f then
            local d = math.deg(f - math.atan2(dy, dx)) % 360;
            if d > 180 then d = d - 360; end
            faces = ('%.0f deg'):format(d);
        end
    end
    local okG, gx, gy, gz, up = pcall(M.sys.arrowAt or function () end, main);
    local game = (okG and finite(gx) and finite(gy) and finite(gz))
        and ('%.2f across, %.2f up%s'):format(math.sqrt((gx - e.x) ^ 2 + (gy - e.y) ^ 2), e.z - gz, up and '' or ' (its arrow off)')
        or 'unread';
    local held = M.anchor(e, main, M.sys.now());
    local s = M.solid(e);
    local sh = M.shape(e);
    local body = s and (s.u0 and ('%.2f..%.2f along, %.2f..%.2f across'):format(s.u0, s.u1, s.w0, s.w1)
        or ('%.2f long, %.2f wide each way'):format(s.a, s.b)) or 'outline';
    body = body .. (sh and ' (bones)' or ' (no bones: tables)');
    local okW, where = pcall(M.sys.places or function () return '?'; end, main);
    return ('Target markers: drawn %s; place from %s (%s); game arrow %s%s; %d type %s door %s%s%s spawn %02X race %d size %.2f hitbox %.2f yaw %s faces %s from the camera; camera %s; height %.2f, ring %.2f, body %s; drawn at %.2f (position %.2f); ground %s; under %s; you at %s.')
        :format(M.drawText(), M.posFrom, okW and tostring(where) or '?', game, held and ' (used)' or ' (not used)', main, tostring(e.type), tostring(e.door), e.undrawn and ' (not drawn)' or '',
            M.object(e) and ' (a thing: arrow at its point, no ring)' or '', e.spawn or 0, e.race or 0, e.size or 0, e.hitbox or 0, e.yaw and ('%.2f'):format(e.yaw) or '?',
            faces, from, M.height(e), M.radius(e), body,
            e.z or 0, e.posZ or e.z or 0, lo and ('%.2f..%.2f'):format(lo, hi) or 'flat (no zone mesh)',
            deep and ('%.2f'):format(deep) or 'none', mine and ('%.2f'):format(mine.z) or '?');
end

---/xihq targetmark bones: the target's bones, read from its model (research; reads only; see targetbones).
function M.bones()
    local ok, main = pcall(M.sys.targets);
    if not ok or not main or main == 0 then return 'Target markers bones: nothing targeted.'; end
    local e = M.sys.entity(main);
    if not e then return ('Target markers bones: %d is not drawn.'):format(main); end
    local okA, actor = pcall(M.sys.actor, main);
    if not okA or not actor or actor == 0 then return 'Target markers bones: no model.'; end
    local name = e.name and tostring(e.name):gsub('%z.*', '') or tostring(main);
    return require('modules.ui.targetbones').report(actor, e, ('%s (%d, height taken %.2f)'):format(name, main, M.height(e)));
end

---/xihq targetmark [on|off | arrow on|off | ring on|off | self on|off | size 0.5-2 | opacity 0.1-1].
---u: settings.ui. Returns the line to say, and whether anything changed.
function M.command(u, what, v)
    what, v = (what or ''):lower(), (v or ''):lower();
    local function onOff(x) if x == 'on' then return true; elseif x == 'off' then return false; end return nil; end
    local changed = true;
    if onOff(what) ~= nil then
        u.target_arrow, u.target_ring = onOff(what), onOff(what);
    elseif what == 'arrow' and onOff(v) ~= nil then u.target_arrow = onOff(v);
    elseif what == 'ring' and onOff(v) ~= nil then u.target_ring = onOff(v);
    elseif what == 'self' and onOff(v) ~= nil then u.target_self_ring = onOff(v);
    elseif what == 'size' and tonumber(v) and tonumber(v) >= 0.5 and tonumber(v) <= 2 then u.target_mark_size = tonumber(v);
    elseif what == 'opacity' and tonumber(v) and tonumber(v) >= 0.1 and tonumber(v) <= 1 then u.target_mark_alpha = tonumber(v);
    elseif what == 'probe' or what == 'bones' then
        -- (also into Ashita\logs\xihq.log, always written: the lines can be read back without the chat)
        local line = what == 'probe' and M.probe() or M.bones();   -- (bones: research, where the game keeps them)
        pcall(function () require('lib.safemode').log('%s', line); end);
        return line, false;
    elseif what == 'draw' and (v == 'auto' or v == 'scene' or v == 'overlay') then
        u.target_draw = v;
        local okS, S = pcall(function () return M.sys.scene and M.sys.scene(); end);
        if okS and S then
            if v == 'overlay' then S.stop();
            elseif v == 'scene' and S.state == 'failed' then S.reset(); M.failTold = nil; end   -- (tried again)
        end
    elseif what == 'pos' and (v == 'render' or v == 'model') then   -- (research: which place the markers follow)
        M.posFrom = v;
        return ('Target markers: place from %s.'):format(v == 'render' and 'where the model is drawn (+0x678)'
            or "the model's own (+0x34)"), false;
    elseif what == '' then changed = false;
    else
        return 'Usage: /xihq targetmark [on|off | arrow on|off | ring on|off | self on|off | size 0.5-2 | opacity 0.1-1 | draw auto|scene|overlay | probe]', false;
    end
    local S = M.S;
    M.S = u;
    local line = ('Target markers: arrow %s, ring %s, own ring %s, size %d%%, opacity %d%%; drawn %s.'):format(
        M.arrowOn() and 'on' or 'off', M.ringOn() and 'on' or 'off', M.selfOn() and 'on' or 'off',
        math.floor(M.size() * 100 + 0.5), math.floor(M.alpha() * 100 + 0.5), M.drawText());
    M.S = S or u;
    return line, changed;
end

return M;
