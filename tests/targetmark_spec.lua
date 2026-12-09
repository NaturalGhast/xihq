-- Target markers: the arrow over the target, the ring round it, their colours, when they hide, the command.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end
local function ok(v, what) if not v then error(what or 'expected true', 2); end end

-- ---------------------------------------------------------------- stand-ins
package.loaded['imgui'] = {};
package.loaded['modules.ui.theme'] = { s = 1, u32 = function (c, a) return { c[1], c[2], c[3], a }; end };
local M = require('modules.ui.targetmark');
local realLocked = M.sys.locked;

local function recorder()
    local dl = { quads = 0, tris = 0, lines = 0, verts = 0, colours = {}, lowest = -math.huge };
    local function low(self, ...) for _, p in ipairs({ ... }) do self.lowest = math.max(self.lowest, p[2]); end end
    function dl:AddQuadFilled(a, b, c, d, col) self.quads = self.quads + 1; self.verts = self.verts + 4; self.colours[#self.colours + 1] = col; low(self, a, b, c, d); end
    function dl:AddTriangleFilled(a, b, c, col) self.tris = self.tris + 1; self.verts = self.verts + 3; self.colours[#self.colours + 1] = col; low(self, a, b, c); end
    function dl:AddLine(a, b, col) self.lines = self.lines + 1; self.verts = self.verts + 4; end
    dl.images, dl.used = 0, {};
    dl.at = {};
    function dl:AddImageQuad(tex, a, b, c, d) self.at[tex] = { (a[1] + c[1]) / 2, (a[2] + c[2]) / 2 }; self.images = self.images + 1; self.verts = self.verts + 4; self.used[tex] = (self.used[tex] or 0) + 1; low(self, a, b, c, d); end
    function dl:AddImage(tex, a, b) self.images = self.images + 1; self.verts = self.verts + 4; self.used[tex] = (self.used[tex] or 0) + 1; low(self, b); end
    return dl;
end

-- A camera looking down the world's y axis from the origin: screen x = world x, screen y = height (z) +
-- 300, depth = world y. Behind the camera (y <= 0.1): nil.
local cam = {};
local function project(_, x, z, y)
    if y <= 0.1 then return nil; end
    return 500 + x * 600 / y, 300 + z * 600 / y, y;
end

local world, shownNow, eventNow, lockedOn, nearList, wallNow, art;
local function reset(S)
    M.S = S or {};
    world = {
        [5]  = { x = 0, y = 10, z = 0, spawn = 0x10, size = 1, hitbox = 1.2 },    -- an enemy in front
        [7]  = { x = 1, y = 12, z = 0, spawn = 0x01, size = 0, hitbox = 0, race = 2 },   -- a player in front
        [9]  = { x = 0, y = -10, z = 0, spawn = 0x10, size = 1, hitbox = 1 },     -- an enemy behind the camera
        [1]  = { x = 0, y = 3, z = 0, spawn = 0x01, size = 0, hitbox = 0.5, race = 2 },   -- you
        [8]  = { x = 0, y = 7, z = 0, spawn = 0x01, size = 0, hitbox = 0, race = 2 },    -- someone nearer than 5
        [10] = { x = 0, y = 20, z = 0, spawn = 0x01, size = 0, hitbox = 0, race = 2 },   -- someone behind 5
    };
    shownNow, eventNow, lockedOn, nearList, wallNow, art = true, false, false, {}, false, nil;
    M.nearCache, M.walls, M.grounds, M.sights = nil, {}, {}, {};
    M.main, M.subIdx = 0, 0;
    M.sys = {
        now = function () return 1.5; end,
        targeting = function () return { camera = function () return cam; end, project = project }; end,
        targets = function () return M.main, M.subIdx; end,
        me = function () return 1; end,
        entity = function (i)
            local e = world[i];
            if not e then return nil; end
            local c = {};
            for k, v in pairs(e) do c[k] = v; end
            return c;
        end,
        nearby = function () return nearList; end,
        where = function (i) local e = world[i]; if e then return e.x, e.y, e.z; end end,
        walled = function () return wallNow; end,
        floor = function () return nil; end,
        hidden = function () return false; end,
        models = function () return '+038 0.00'; end,
        vfx = function (name) return art and art.vfx[name] and { ptr = name } or nil; end,
        cursor = function (n) if art and art.cursor[n] then return { ptr = 'cursor' .. n }, 0, 0, 1, 1, 72, 124; end end,
        locked = function () return lockedOn; end,
        shown = function () return shownNow; end,
        event = function () return eventNow; end,
        strength = function () return 1; end,
        drawList = function () M.dl = recorder(); return M.dl; end,
        screen = function () return 1000, 600; end,
    };
end

-- ---------------------------------------------------------------- what is drawn

test('colours: enemies red, everyone else blue, a sub target gold', function ()
    eq(M.kind(0x10, false), 'enemy');
    eq(M.kind(0x01, false), 'friend');
    eq(M.kind(0x02, false), 'friend');
    eq(M.kind(0x10, true), 'sub');
    ok(M.COL.enemy[1] > M.COL.enemy[3], 'enemy is red');
    ok(M.COL.friend[3] > M.COL.friend[1], 'friend is blue');
end);

test('ring radius: the hitbox, else the model size, within bounds', function ()
    local function near(a, b, what) ok(math.abs(a - b) < 1e-9, ('%s: %s vs %s'):format(what or 'value', a, b)); end
    near(M.radius({ spawn = 0x10, size = 2, hitbox = 3 }), 3 * M.RING_K + 0.15, 'an Ifrit-size hitbox, well inside it');
    near(M.radius({ spawn = 0x10, size = 2, hitbox = 0 }), 1.8 * M.RING_K + 0.15);
    near(M.radius({ spawn = 0x01, size = 0, hitbox = 0 }), 0.55 * M.RING_K + 0.15);
    near(M.radius({ spawn = 0x10, size = 0, hitbox = 999 }), 0.55 * M.RING_K + 0.15, 'a wild hitbox is ignored');
    eq(M.radius({ spawn = 0x10, size = 50, hitbox = 0 }), 6, 'capped');
    ok(M.radius({ spawn = 0x10, hitbox = 0.1 }) >= 0.45, 'at least');
end);

test('the ring has three arcs with gaps', function ()
    local on, runs, was = 0, 0, false;
    for k = 0, M.RING_N - 1 do
        local a = M.inArc(k, M.RING_N);
        if a then on = on + 1; end
        if a and not was then runs = runs + 1; end
        was = a;
    end
    eq(runs, 3, 'arcs');
    ok(on < M.RING_N and on > M.RING_N * 0.7, 'mostly arc, some gap: ' .. on);
end);

test('the crest: its point where asked, symmetric, above the point', function ()
    local c = M.crest(100, 200, 10);
    local minX, maxX, maxY = 1e9, -1e9, -1e9;
    for _, q in ipairs(c.quads) do for _, p in ipairs(q) do
        minX, maxX, maxY = math.min(minX, p[1]), math.max(maxX, p[1]), math.max(maxY, p[2]);
    end end
    for _, tr in ipairs(c.tris) do for _, p in ipairs(tr) do maxY = math.max(maxY, p[2]); end end
    ok(math.abs((100 - minX) - (maxX - 100)) < 1e-6, 'symmetric');
    ok(maxX - minX <= 20 + 1e-6 and maxX - minX > 18, 'width: ' .. (maxX - minX));
    eq(maxY, 200, 'the point is lowest');
    local g = M.crest(100, 200, 10, 1.3);
    local gx = -1e9;
    for _, q in ipairs(g.quads) do for _, p in ipairs(q) do gx = math.max(gx, p[1]); end end
    ok(gx > maxX, 'the glow is bigger');
end);

-- ---------------------------------------------------------------- each frame

test('a target gets its arrow and ring; nothing targeted, nothing drawn', function ()
    reset();
    M.draw();
    eq(M.drawn, 0, 'no target');
    M.main = 5;
    M.draw();
    eq(M.drawn, 1);
    ok(M.dl.quads > 20 and M.dl.lines > 20, 'ring and crest drawn');
    ok(M.dl.verts < 60000 / 20, 'few vertices: ' .. M.dl.verts);
end);

test('arrow only, ring only', function ()
    reset({ target_ring = false });
    M.main = 5;
    M.draw();
    eq(M.dl.lines, 0, 'no ring edge');
    ok(M.dl.quads > 0, 'the arrow');
    reset({ target_arrow = false });
    M.main = 5;
    M.draw();
    ok(M.dl.lines > 0, 'the ring');
    reset({ target_arrow = false, target_ring = false });
    M.main = 5;
    M.draw();
    eq(M.drawn, 0, 'both off');
end);

test('hidden: XIHQ not shown (classic mode, logged out, the HUD hidden), events, a fade out', function ()
    reset();
    M.main = 5;
    shownNow = false;
    M.draw();
    eq(M.drawn, 0, 'not shown');
    reset();
    M.main = 5;
    eventNow = true;
    M.draw();
    eq(M.drawn, 0, 'an event');
    reset();
    M.main = 5;
    M.sys.strength = function () return 0; end
    M.draw();
    eq(M.drawn, 0, 'faded out');
end);

test('a target behind the camera is not drawn', function ()
    reset();
    M.main = 9;
    M.draw();
    eq(M.drawn, 0);
end);

test('a sub target is marked in gold beside the main target', function ()
    reset();
    M.main, M.subIdx = 5, 7;
    M.draw();
    eq(M.drawn, 2);
    local gold = false;
    for _, c in ipairs(M.dl.colours) do
        if math.abs(c[1] - 1) < 0.01 and c[2] > 0.8 and c[2] < 0.95 and c[3] > 0.3 and c[3] < 0.7 then gold = true; end
    end
    ok(gold, 'gold drawn');
end);

test('locked on: brackets round the arrow', function ()
    reset({ target_ring = false });
    M.main = 5;
    M.draw();
    local plain = M.dl.tris;
    lockedOn = true;
    M.draw();
    eq(M.dl.tris, plain + 4, 'four brackets');
end);

test('a door (a thing, by its entity type): no ground ring; a small arrow pointing at its own point', function ()
    reset({ target_ring = true });
    -- a door 10 ahead, its point mid-door 1.2 up: on screen 500, 228 (60 pixels a yalm there)
    world[11] = { x = 0, y = 10, z = -1.2, spawn = 0x02, size = 1, hitbox = 0.5, race = 0, type = 3, name = '_6t2' };
    M.main = 11;
    M.draw();
    eq(M.drawn, 1, 'drawn');
    eq(M.dl.lines, 0, 'no ground ring');
    ok(M.dl.quads > 0, 'the arrow');
    -- (its glow reaches a little under its point)
    ok(M.dl.lowest < 236 and M.dl.lowest > 215, 'its point just over the door\'s: ' .. M.dl.lowest);
    -- the same place as an NPC, a monster or a Moogle (type 2: a model): its ring as ever
    for _, ty in ipairs({ 0, 1, 2 }) do
        world[11].type = ty;
        M.draw();
        ok(M.dl.lines > 0, 'type ' .. ty .. ' keeps its ring');
    end
    -- locked on: a small ring round the point
    world[11].type = 4;
    lockedOn = true;
    M.draw();
    eq(M.dl.lines, 0, 'a lift: no ground ring');
    ok(M.dl.tris >= 4, 'locked: brackets round the point');
end);

test("the arrow's point is where the game puts its own arrow, held still; else the fallback", function ()
    reset({ target_ring = false });
    local now, gz, gx = 10, -2.3, 0;
    M.sys.now = function () return now; end
    M.sys.arrowAt = function (i) if i == 5 then return gx, 10, gz, true; end end
    M.anchors = {};
    M.main = 5;
    M.draw();
    -- the game's point 2.3 up at 10 deep: 300 - 2.3 * 60 = 162; ours just over it (the glow a little under)
    local x, y, z = M.anchor(world[5], 5, now);
    ok(math.abs(z - -2.3) < 1e-6 and x == 0 and y == 10, "the game's point");
    ok(M.dl.lowest < 170 and M.dl.lowest > 150, 'drawn there: ' .. M.dl.lowest);
    -- it sways a little: held
    for k = 1, 20 do now = now + 0.1; gz = -2.3 + 0.05 * (k % 2); M.draw(); end
    local _, _, z2 = M.anchor(world[5], 5, now);
    eq(z2, z, 'held still');
    -- it rises a while (arms up): followed, a moment later
    for _ = 1, 30 do now = now + 0.1; gz = -2.9; M.draw(); end
    local _, _, z3 = M.anchor(world[5], 5, now);
    ok(math.abs(z3 - -2.9) < 1e-6, 'followed: ' .. z3);
    -- nowhere near it (unread, stale, another's): not used
    gx = 40;
    ok(M.anchor(world[5], 5, now) == nil, 'too far: not used');
    M.sys.arrowAt = function () return 0 / 0, 0, 0; end
    ok(M.anchor(world[5], 5, now) == nil, 'not a number: not used');
    M.draw();
    eq(M.drawn, 1, 'the fallback still draws');
end);

test('every arrow one size: 0.16 yalms, 5 to 18 pixels, times the size setting', function ()
    reset();
    ok(math.abs(M.arrowWidth(60) - 9.6) < 1e-9, 'at 60 pixels a yalm');
    eq(M.arrowWidth(1000), 18, 'near: at most');
    eq(M.arrowWidth(1), 5, 'far: at least');
    reset({ target_mark_size = 2 });
    ok(math.abs(M.arrowWidth(60) - 19.2) < 1e-9, 'the size setting multiplies it');
end);

test("a person's ring from bones is never more than M.PERSON_RING", function ()
    reset();
    local savedBones = M.sys.bones;
    local list = {};
    for k = 0, 19 do list[#list + 1] = { x = 3 * math.cos(k), h = -1.6 * k / 19, y = 12 + 3 * math.sin(k) }; end
    M.sys.bones = function () return list; end
    M.shapes, M.settled = {}, {};
    local who = { idx = 15, spawn = 0x02, race = 7, size = -1, hitbox = 0, x = 0, y = 12, z = 0, yaw = 0, name = 'B' };
    eq(M.radius(who), M.PERSON_RING, 'capped');
    M.sys.bones = savedBones;
    M.shapes, M.settled = {}, {};
end);

test('a ??? the game does not draw: targeted, it still gets an arrow at its point', function ()
    reset();
    world[12] = { x = 0.5, y = 8, z = -0.5, spawn = 0x02, size = 0, hitbox = 0, race = 0, type = 0, name = '???' };
    local entity = M.sys.entity;
    M.sys.entity = function (i, undrawn)
        if i == 12 then
            if not undrawn then return nil; end
            local e = entity(i); e.undrawn = true; return e;
        end
        return entity(i, undrawn);
    end
    M.main = 12;
    M.draw();
    eq(M.drawn, 1, 'drawn');
    eq(M.dl.lines, 0, 'no ground ring');
    ok(M.dl.quads > 0, 'the arrow');
end);

test('a door near never hides a ring behind it', function ()
    reset();
    world[11] = { x = 0, y = 6, z = -1.2, spawn = 0x02, size = 1, hitbox = 0.5, race = 0, type = 3 };
    nearList = { 11, 8 };
    local list = M.others(1.5);
    eq(#list, 1, 'only the person');
    eq(list[1].idx, 8);
end);

test('own ring: only when on', function ()
    reset();
    M.draw();
    eq(M.drawn, 0, 'off by default');
    reset({ target_self_ring = true });
    M.draw();
    eq(M.drawn, 1, 'on');
end);

test('/xihq targetmark', function ()
    reset();
    local u = {};
    local line, changed = M.command(u, 'off');
    ok(changed and u.target_arrow == false and u.target_ring == false, 'off');
    ok(line:find('arrow off') and line:find('ring off'), line);
    M.command(u, 'on');
    ok(u.target_arrow == true and u.target_ring == true, 'on');
    M.command(u, 'ring', 'off');
    ok(u.target_arrow == true and u.target_ring == false, 'ring off');
    M.command(u, 'self', 'on');
    eq(u.target_self_ring, true);
    M.command(u, 'size', '1.5');
    eq(u.target_mark_size, 1.5);
    local bad, ch = M.command(u, 'size', '9');
    ok(bad:find('Usage') and not ch, 'out of range');
    local now, ch2 = M.command(u, nil);
    ok(now:find('size 150%%') and not ch2, now);
end);

local function box(near)
    return { fx = 500, fy = 400, hx = 500, hy = 100, kx = 100, bands = { { 1.0, 0.4 } }, feather = 10,
        top = 100, bottom = 400, near = near, left = 450, right = 550 };
end

test('a body hides the ring behind it, not the ring in front of it', function ()
    local c = { box(10) };
    eq(M.shows(500, 380, 12, c), 0, 'behind the legs');
    eq(M.shows(500, 200, 12, c), 0, 'behind the chest');
    eq(M.shows(500, 380, 8, c), 1, 'in front of the body');
    eq(M.shows(600, 380, 12, c), 1, 'beside');
    eq(M.shows(500, 450, 12, c), 1, 'below the feet');
    eq(M.shows(500, 50, 12, c), 1, 'over the head');
    local soft = M.shows(535, 380, 12, c);
    ok(soft > 0 and soft < 1, 'a soft edge: ' .. soft);
    eq(M.shows(541, 380, 12, c), 1, 'nothing hidden past the outline');
    eq(M.shows(500, 99, 12, c), 1, 'nor just over the head');
    eq(M.shows(500, 380, 12, nil), 1, 'no bodies');
    eq(M.shows(500, 380, 12, { box(20), box(10) }), 0, 'the nearer of two');
end);

test('a person is wider at the arms than the legs; a monster by its size', function ()
    local b = M.bands({ spawn = 0x01, race = 2 });
    ok(b[3][2] > b[2][2] * 1.3, 'hands and hips wider than legs');
    local t = M.bands({ spawn = 0x01, race = 5 });
    ok(t[3][2] < b[3][2], 'a Tarutaru narrower');
    local m = M.bands({ spawn = 0x10, size = 2, hitbox = 3 });
    eq(#m, 1);
    ok(m[1][2] > 1, 'a big monster is wide');
    ok(M.height({ spawn = 0x02, race = 0, size = 0.5 }) < 2, 'a Moogle (no race) by its size');
end);

local function ringEdges(main, S)
    M.main = main;
    M.draw();
    return M.dl.lines;
end

test('the target ring: the back half goes behind it, the front half stays', function ()
    reset({ target_arrow = false });
    local whole = ringEdges(7);
    local bands = M.bands;
    M.bands = function () return { { 1, 0 } }; end
    local thin = ringEdges(7);
    M.bands = bands;
    ok(thin > whole, ('fewer edges with the body there: %d vs %d'):format(whole, thin));
    -- the front half alone: nothing in front of the body is hidden
    local depth = M.depth;
    M.depth = function () return -100; end   -- the body as if far behind: hides nothing
    local none = ringEdges(7);
    M.depth = depth;
    ok(none >= thin, 'no body, no gap');
end);

test('someone between the camera and the ring hides it; someone behind does not', function ()
    reset({ target_arrow = false });
    local alone = ringEdges(5);
    nearList = { 10 };
    M.nearCache = nil;
    eq(ringEdges(5), alone, 'behind the target: no change');
    nearList = { 8 };
    M.nearCache = nil;
    local hidden = ringEdges(5);
    ok(hidden < alone, ('in front: fewer edges, %d vs %d'):format(hidden, alone));
    -- they walk away: where they are is read each frame
    world[8].x = 40;
    ok(ringEdges(5) == alone, 'gone from in front');
end);

test('behind a wall the markers dim, and come back', function ()
    reset();
    M.WALL_EVERY = 0;
    wallNow = true;
    eq(M.seen(5, world[5], cam, 10), 1, 'fades from full');
    ok(math.abs(M.seen(5, world[5], cam, 10 + M.WALL_FADE) - M.WALL_A) < 1e-6, 'dimmed');
    wallNow = false;
    M.seen(5, world[5], cam, 11);
    ok(math.abs(M.seen(5, world[5], cam, 11 + M.WALL_FADE) - 1) < 1e-6, 'back');
    M.WALL_EVERY = 0.25;
end);

test('someone between the camera and the target hides the arrow too', function ()
    reset({ target_ring = false });
    M.main = 5;
    M.draw();
    local alone = M.dl.quads + M.dl.tris;
    nearList = { 8 };
    M.nearCache = nil;
    M.draw();
    local hidden = M.dl.quads + M.dl.tris;
    ok(hidden < alone, ('fewer pieces: %d vs %d'):format(hidden, alone));
    nearList = { 10 };
    M.nearCache = nil;
    M.draw();
    eq(M.dl.quads + M.dl.tris, alone, 'someone behind: all of it');
end);

test('the arrow sits just over the head, near or far', function ()
    for _, far in ipairs({ 6, 60 }) do
        reset({ target_ring = false });
        world[11] = { x = 0, y = far, z = 0, spawn = 0x01, size = 0, hitbox = 0, race = 2 };
        M.main = 11;
        M.draw();
        local hy = 300 - M.RACE_H[2] * 600 / far;
        local tall = M.RACE_H[2] * 600 / far;
        local gap = hy - M.dl.lowest;
        ok(gap > 0 and gap < math.max(10, tall * 0.2), ('at %d: %.1f px over a head %.0f px tall'):format(far, gap, tall));
    end
end);

local function imported()
    art = { vfx = {}, cursor = {} };
    for _, n in pairs(M.VFX) do art.vfx[n] = true; end
    for _, n in pairs(M.CURSOR) do art.cursor[n] = true; end
end

test('XIV look imported: the ring and arrow are drawn with its art, nothing drawn by hand', function ()
    reset();
    imported();
    world[5].yaw = math.pi / 2;   -- facing the camera: its sides left and right
    M.main = 5;
    M.draw();
    eq(M.drawn, 1);
    eq(M.dl.lines, 0, 'no drawn ring edge');
    eq(M.dl.quads + M.dl.tris, 0, 'no drawn arrow');
    ok((M.dl.used.uitgl01_o or 0) > 0 and (M.dl.used.uitgl02_o or 0) > 0, 'the band and its glow');
    eq(M.dl.used.uitgl05_o, 1, "the enemy's arrowhead");
    eq(M.dl.used.uitgl10_o, 2, 'a chevron each side');
    ok((M.dl.used.cursor3 or 0) > 0 and (M.dl.used.cursor4 or 0) > 0, 'the arrow: glow and lines');
end);

test('XIV look: an enemy ring is open behind it; a friend gets the whole band and no arrowhead', function ()
    reset();
    imported();
    world[5].yaw = math.pi / 2;
    M.main = 5;
    M.draw();
    local enemyBand = M.dl.used.uitgl01_o;
    ok(enemyBand < M.RING_N, 'open behind: ' .. enemyBand);
    world[5].spawn = 0x02;
    M.draw();
    eq(M.dl.used.uitgl05_o, nil, 'no arrowhead');
    ok(M.dl.used.uitgl01_o > enemyBand, 'the whole band');
end);

test('XIV look: a sub target gets the V arrow, a lock the turning ring; partly imported, drawn by hand', function ()
    reset();
    imported();
    M.main, M.subIdx = 5, 7;
    lockedOn = true;
    M.draw();
    ok((M.dl.used.cursor5 or 0) > 0 and (M.dl.used.cursor6 or 0) > 0, 'the V arrow');
    eq(M.dl.used.cursor1, 1, 'the lock ring');
    -- no ring art (an import from before): the ring drawn by hand, the arrow still XIV's
    reset();
    imported();
    art.vfx = {};
    M.main = 5;
    M.draw();
    ok(M.dl.lines > 0, 'drawn ring');
    ok((M.dl.used.cursor4 or 0) > 0, "XIV's arrow");
end);

test('XIV look: a body in front still hides the ring and the arrow', function ()
    reset({ target_ring = false });
    imported();
    M.main = 5;
    M.draw();
    eq(M.dl.images, 2, 'alone: glow and lines whole');
    nearList = { 8 };
    M.nearCache = nil;
    M.draw();
    ok(M.dl.images < 8, ('some of the 8 pieces hidden: %d'):format(M.dl.images));
end);

test('the arrow sits over the head and the name: heights by race', function ()
    eq(M.height({ spawn = 0x01, race = 2 }), 1.65, 'a Hume');
    ok(M.height({ spawn = 0x01, race = 5 }) < 1.2, 'a Tarutaru is short');
    ok(M.height({ spawn = 0x01, race = 8 }) > M.height({ spawn = 0x01, race = 2 }), 'a Galka is tall');
    eq(M.height({ spawn = 0x02, race = 0 }), 2.0, 'an NPC with no race or size');
    eq(M.height({ spawn = 0x02, race = 0, size = -1, name = 'Moogle' }), M.MOOGLE_H, 'a Mog House Moogle');
    ok(M.MOOGLE_H < 1.6, 'smaller than a Hume');
    ok(M.height({ spawn = 0x10, size = 1 }) > 1.2, 'an enemy');
    ok(math.abs(M.height({ spawn = 0x02, race = 0, size = 1.5 }) - 2.55) < 0.01, 'a Moogle of size 1.5: about 2.6');
end);

test('on a slope the ring lies on the ground: higher uphill, at the feet with no zone mesh', function ()
    reset({ target_arrow = false });
    M.main = 7;
    M.draw();
    local flat = M.dl.lowest;
    -- the ground falls away toward the camera (y less than the target's): those points lower on screen
    M.sys.floor = function (x, z, y) return z + (12 - y) * 0.5; end
    M.grounds = {};
    M.draw();
    ok(M.dl.lowest > flat + 5, ('lower where the ground falls: %.1f vs %.1f'):format(M.dl.lowest, flat));
    -- looked for once while the target stands still
    local n = 0;
    M.sys.floor = function (x, z, y) n = n + 1; return z; end
    M.grounds = {};
    M.draw(); M.draw();
    eq(n, M.GROUND_N, 'once for both frames');
end);

test('a ground height far below the slope (the search missing) does not pull the ring down', function ()
    local function at(fn, edge)
        M.sys.floor = function (x, z, y)
            local a = math.atan2(y - 12, x - 1) % (2 * math.pi);
            return fn(a, z);
        end
        M.grounds = {};
        return M.ground('k', 1, 12, 0, 1, 0);
    end
    -- two points at the search's edge (1.5 under), the rest on a gentle slope
    local slope = function (a, z) return z + math.cos(a) * 0.2; end
    local zf = at(function (a, z)
        if math.abs(a - math.pi / 2) < 0.3 then return z + 1.49; end
        return slope(a, z);
    end);
    ok(math.abs(zf(math.pi / 2) - slope(math.pi / 2, 0)) < 0.1, 'edge readings left out: ' .. zf(math.pi / 2));
    -- one point well off while its neighbours agree
    zf = at(function (a, z)
        if math.abs(a - math.pi) < 0.1 then return z - 0.6; end
        return z;
    end);
    ok(math.abs(zf(math.pi) + M.RING_LIFT) < 0.05, 'a lone spike smoothed: ' .. zf(math.pi));
    -- a real slope is kept (the ring a little over it)
    zf = at(slope);
    ok(math.abs(zf(0) - (0.2 - M.RING_LIFT)) < 0.01, 'the slope kept');
end);

test("a step or ledge round the ring: the ring lies at the target's own height there, not tilted to it", function ()
    M.sys.floor = function (x, z, y) if x > 1.5 then return z + 0.5; end return z + 0.1; end
    M.grounds = {};
    local zf = M.ground('step', 1, 12, 0, 1, 0);
    ok(math.abs(zf(0) - (0 - M.RING_LIFT)) < 1e-6, 'past the margin: its own height: ' .. zf(0));
    ok(math.abs(zf(math.pi) - (0.1 - M.RING_LIFT)) < 1e-6, 'within it: the ground: ' .. zf(math.pi));
    -- no zone mesh: flat at its height, lifted
    M.sys.floor = function () return nil; end
    M.grounds = {};
    zf = M.ground('none', 1, 12, 0, 1, 0);
    ok(math.abs(zf(1) + M.RING_LIFT) < 1e-6, 'flat');
end);

test('a wall between the camera and part of the ring (a fence) hides that part; the arrow stays', function ()
    reset();
    M.main = 7;
    M.draw();
    local whole, arrow = M.dl.lines, M.dl.quads;
    -- a fence in front: the near half of the ring (toward the camera, y < 12) is behind it
    M.sys.hidden = function (_, x, z, y) return y < 12; end
    M.sights = {};
    M.draw();
    ok(M.dl.lines < whole * 0.75 and M.dl.lines > 0, ('near half hidden: %d of %d'):format(M.dl.lines, whole));
    -- all of it behind the fence
    M.sys.hidden = function () return true; end
    M.sights = {};
    M.draw();
    eq(M.dl.lines, 0, 'none of it');
    ok(M.dl.quads > 0, 'the arrow still drawn');
    -- looked at again only after a while
    local n = 0;
    M.sys.hidden = function () n = n + 1; return false; end
    M.sights = {};
    M.draw(); M.draw();
    eq(n, M.SIGHT_N, 'once for both frames');
end);

test('a monster of no model size is as tall as its hitbox says (a rabbit about half a yalm)', function ()
    local h = M.height({ spawn = 0x10, race = 0, size = -1, hitbox = 1.1 });
    ok(h > 0.4 and h < 0.8, 'rabbit: ' .. h);
    eq(M.height({ spawn = 0x02, race = 3, size = -1, hitbox = 0 }), 1.9, 'an Elvaan guard by race');
    local wyvern = { spawn = 0x102, race = 0, size = -1, hitbox = 0.8, ownerJob = 14, name = 'Crackle', x = 0, y = 0, z = 0 };
    eq(M.height(wyvern), M.WYVERN_H, 'a Dragoon pet: a Wyvern');
    eq(M.height({ spawn = 0x102, race = 0, size = -1, hitbox = 0.8, ownerJob = 15, name = 'Carbuncle' }), 1.25,
        'Carbuncle by name, though its hitbox is the Wyvern one');
    eq(M.height({ spawn = 0x102, race = 0, size = -1, hitbox = 0.8, name = 'Ifrit\0\0' }), 2.7, 'a name padded with nulls');
    eq(M.height({ spawn = 0x102, race = 0, size = -1, hitbox = 0.8, ownerJob = 18 }), M.AUTOMATON_H, 'an automaton');
    local jug = M.height({ spawn = 0x102, race = 0, size = -1, hitbox = 1.1, ownerJob = 9, name = 'SheepFamiliar' });
    ok(jug < 1, 'a jug pet as a monster: ' .. jug);
    local s = M.solid(wyvern);
    ok(math.abs(s.z - (0 - M.WYVERN_LIFT)) < 1e-6, 'the Wyvern box starts where it hovers');
end);

test('the arrow fades out behind a wall; the lock ring is hidden by a body in front', function ()
    reset({ target_ring = false });
    imported();
    M.main = 5;
    M.WALL_EVERY = 0;
    M.sys.hidden = function () return true; end
    M.draw();
    M.sys.now = function () return 1.5 + M.WALL_FADE; end
    M.draw();
    eq(M.dl.images, 0, 'gone behind the wall');
    M.WALL_EVERY = 0.25;
    reset({ target_ring = false });
    imported();
    lockedOn = true;
    M.main = 5;
    M.draw();
    local alone = M.dl.used.cursor1 or 0;
    eq(alone, 1, 'the lock ring');
    nearList = { 8 };
    M.nearCache = nil;
    world[8].y = 6; world[8].x = 0;
    M.draw();
    eq(M.dl.used.cursor1, nil, 'behind the one in front');
end);

test('locked on: the ring turns round the target itself, not the arrow', function ()
    reset({ target_ring = false });
    imported();
    lockedOn = true;
    M.main = 7;
    M.draw();
    local c = M.dl.at.cursor1;
    ok(c, 'the lock ring');
    -- the player at (1, 12): feet at y 300, 50 px a yalm there; the ring round the chest
    local chest = 300 - M.height(world[7]) * M.CHEST * 50;
    ok(math.abs(c[2] - chest) < 3 and math.abs(c[1] - 550) < 3, ('round the chest: %.1f, %.1f'):format(c[1], c[2]));
end);

test('a creature body (a wyvern tail toward the camera) hides the ring behind it; people use their outline', function ()
    eq(M.solid({ spawn = 0x01, race = 2, x = 0, y = 0, z = 0 }), nil, 'a person: no box');
    -- a creature 2 tall facing east (+x), the camera behind it (west) and above
    local s = M.solid({ spawn = 0x10, race = 0, size = -1, hitbox = 0, x = 0, y = 0, z = 0, yaw = 0 });
    ok(s and math.abs(s.a - 1.0) < 1e-6 and s.b < s.a, 'longer than wide');
    local ex, ez, ey = -6, -3, 0;
    eq(M.through(s, ex, ez, ey, -0.7, -0.02, 0), 0, 'under the tail, nearest the camera: hidden');
    eq(M.through(s, ex, ez, ey, 0.7, -0.02, 0), 0, 'beyond the body: hidden');
    eq(M.through(s, ex, ez, ey, 0, -0.02, 0.7), 1, 'at its side: shown');
    -- the camera in front (east): the ring there is clear of it
    eq(M.through(s, 6, -3, 0, 1.2, -0.02, 0), 1, 'in front of the head, past the body: shown');
    -- a ray just grazing the box edge: half
    local v = M.through(s, -6, -0.6, 0.46, 0, -0.6, 0.46);
    ok(v == 0.5 or v == 1, 'the edge soft or clear: ' .. v);
    eq(M.through(nil, 0, 0, 0, 1, 1, 1), 1, 'no body');
end);

test('locked on: the game lock counts without XIHQ lock (camera mode off)', function ()
    local was = package.loaded['modules.camera.lock'];
    local flags, li, main = { false, false }, 0, 0;
    package.loaded['modules.camera.lock'] = { on = false, target = 0, sys = {
        flags = function () return flags[1], flags[2]; end,
        lockIndex = function () return li; end,
        target = function () return main; end } };
    eq(realLocked(5), false, 'no lock');
    flags, li, main = { true, true }, 5, 5;
    eq(realLocked(5), true, 'the game locked on 5');
    eq(realLocked(6), false, 'not on 6');
    flags, li, main = { false, true }, 0, 5;
    eq(realLocked(5), true, 'its target flag, on the main target');
    package.loaded['modules.camera.lock'] = { on = true, target = 7, sys = {} };
    eq(realLocked(7), true, 'XIHQ lock');
    package.loaded['modules.camera.lock'] = was;
end);

test('locked on: the ring is small, and in the target kind colour', function ()
    reset({ target_ring = false });
    lockedOn = true;
    M.main = 7;
    local used = {};
    local brackets = M.brackets;
    M.brackets = function (dl, cx, cy, r, tint) used.r, used.tint = r, tint; end
    M.draw();
    M.brackets = brackets;
    ok(used.r and used.r < M.height(world[7]) * 50 * 0.3, 'about the chest: ' .. tostring(used.r));
    eq(used.tint, M.COL[M.kind(world[7].spawn)], 'its kind colour');
end);

test('the ground right round a ring point does not hide it; something low in front does', function ()
    reset({ target_arrow = false });
    M.main = 7;
    M.draw();
    local whole = M.dl.lines;
    M.sys.hidden = function (_, x, z, y) return z > -0.1; end   -- only rays ending right at the ground
    M.sights = {};
    M.draw();
    eq(M.dl.lines, whole, 'all of it: the look stops short of the point, off the ground');
    M.sys.hidden = function (_, x, z, y) return z > -0.6; end   -- a crate half a yalm high in front of it all
    M.sights = {};
    M.draw();
    ok(M.dl.lines < whole, ('a low crate hides it: %d of %d'):format(M.dl.lines, whole));
end);

test('/xihq targetmark probe says what the target is taken for', function ()
    reset();
    eq(M.command({}, 'probe'), 'Target markers: nothing targeted.');
    M.main = 5;
    M.draw();
    local line, changed = M.command({}, 'probe');
    ok(line:find('size 1.00') and line:find('height') and line:find('ring') and line:find('faces') and not changed, line);
end);

-- bones for a shape: a body 1.7 tall standing at (10, 20) on height -5, its hands 0.35 out, one wing tip far out
local function bonesAt(x, y, z, tall, out, tip)
    local list = {};
    for i = 0, 19 do
        local f = i / 19;
        local ang = i * 0.7;
        local r = (i % 4 == 0) and out or out * 0.3;
        list[#list + 1] = { x = x + math.cos(ang) * r, h = z - tall * f, y = y + math.sin(ang) * r };
    end
    if tip then list[#list + 1] = { x = x + tip, h = z - tall * 0.5, y = y }; end
    return list;
end

test('everyone\'s height, ring and box come from their bones; the tables only when they can\'t be read', function ()
    local now, reads = 10, 0;
    local savedNow, savedBones = M.sys.now, M.sys.bones;
    M.sys.now = function () return now; end
    local bones = bonesAt(10, 20, -5, 1.7, 0.35);
    M.sys.bones = function (i) reads = reads + 1; return i == 3 and bones or nil; end
    M.shapes, M.settled = {}, {};
    local hare = { idx = 3, spawn = 0x10, race = 0, size = -1, hitbox = 1.1, x = 10, y = 20, z = -5, yaw = 0 };
    ok(math.abs(M.height(hare) - (1.7 + M.SHAPE_TOP)) < 1e-6, 'height from the bones: ' .. M.height(hare));
    local r = M.radius(hare);
    ok(r >= M.RING_MIN and r <= 0.35 + M.SHAPE_PAD + 1e-6, 'ring just past the bones: ' .. r);
    M.height(hare); M.radius(hare); M.solid(hare);
    eq(reads, 1, 'bones read once while kept');
    now = now + M.SHAPE_EVERY;
    M.height(hare);
    eq(reads, 2, 'and again after');
    -- a long tail behind (along the way it faces) does not grow the ring: its width does
    bones = bonesAt(10, 20, -5, 1.7, 0.35);
    for k = 1, 30 do bones[#bones + 1] = { x = 10 - 0.05 * k, h = -5.2, y = 20 }; end
    now = now + M.SHAPE_EVERY;
    ok(M.radius(hare) < 0.5, 'a tail: ' .. M.radius(hare));
    -- facing unknown: as far out as nine in ten of the bones (a fresh start: what it held is forgotten)
    M.settled = {};
    local noYaw = { idx = 3, spawn = 0x10, race = 0, size = -1, hitbox = 1.1, x = 10, y = 20, z = -5 };
    bones = bonesAt(10, 20, -5, 1.7, 0.35, 3.0);
    now = now + M.SHAPE_EVERY;
    ok(M.radius(noYaw) < 1, 'a lone tip: ' .. M.radius(noYaw));
    -- no bones: the tables
    local other = { idx = 4, spawn = 0x02, race = 3, size = -1, hitbox = 0, x = 0, y = 0, z = 0 };
    eq(M.height(other), 1.9, 'the race table');
    -- bones that are not this one's (far from its feet): the tables
    M.sys.bones = function () return bonesAt(100, 20, -5, 1.7, 0.35); end
    now = now + M.SHAPE_EVERY;
    ok(math.abs(M.height(hare) - 1.1 * M.HITBOX_H) < 1e-6, 'far bones ignored: ' .. M.height(hare));
    M.sys.now, M.sys.bones = savedNow, savedBones;
    M.shapes = {};
end);

test('a creature\'s box from its bones: a tail behind it hides the ring there, not in front', function ()
    local savedNow, savedBones = M.sys.now, M.sys.bones;
    M.sys.now = function () return 50; end
    -- a beast facing east (+x): body 0..1 tall, from 0.6 ahead to a tail 1.6 behind, 0.3 to each side
    local list = {};
    for _, u in ipairs({ -1.6, -0.8, 0, 0.6 }) do
        for _, w in ipairs({ -0.3, 0.3 }) do
            list[#list + 1] = { x = u, h = -0.1, y = w };
            list[#list + 1] = { x = u, h = -1.0, y = w };
        end
    end
    M.sys.bones = function () return list; end
    M.shapes = {};
    local beast = { idx = 9, spawn = 0x10, race = 0, size = -1, hitbox = 3, x = 0, y = 0, z = 0, yaw = 0 };
    local s = M.solid(beast);
    ok(s and math.abs(s.u0 - (-1.6 - M.SHAPE_PAD)) < 1e-6 and math.abs(s.u1 - (0.6 + M.SHAPE_PAD)) < 1e-6,
        'along: ' .. tostring(s and s.u0) .. '..' .. tostring(s and s.u1));
    -- the camera behind it (west) and a little above: the ring past the tail's far side is hidden
    eq(M.through(s, -8, -1.2, 0, -1.2, -0.02, 0), 0, 'under the tail');
    -- the camera ahead (east): the ring ahead of the head is clear
    eq(M.through(s, 8, -1.2, 0, 1.3, -0.02, 0), 1, 'ahead of the head');
    local line = M.command({}, 'probe');
    M.sys.now, M.sys.bones = savedNow, savedBones;
    M.shapes = {};
end);

test('a body in front hides what is behind it by its bones\' outline, softly at the edge, not past it', function ()
    local savedNow, savedBones = M.sys.now, M.sys.bones;
    M.sys.now = function () return 70; end
    -- a person 6 out from the camera: a spine up to 1.7 and the head, arms down at the sides 0.25 out
    local list = {};
    for k = 0, 10 do list[#list + 1] = { x = 0, h = -1.7 * k / 10, y = 6 }; end
    for k = 0, 4 do
        list[#list + 1] = { x = -0.25, h = -0.8 - 0.15 * k, y = 6 };
        list[#list + 1] = { x = 0.25, h = -0.8 - 0.15 * k, y = 6 };
    end
    M.sys.bones = function () return list; end
    M.shapes, M.settled = {}, {};
    local who = { idx = 11, spawn = 0x01, race = 1, size = -1, hitbox = 0.5, x = 0, y = 6, z = 0, yaw = 0 };
    local c = M.cover(cam, project, who);
    ok(c and c.slices, 'an outline from the bones');
    -- its chest (0, -1.2) on screen: 500, 180; something behind it there is hidden, in front of it is not
    eq(M.shows(500, 180, 10, { c }), 0, 'behind its chest');
    eq(M.shows(500, 180, 3, { c }), 1, 'in front of it');
    -- its head (0, -1.7): 500, 130; just over it (hair): hidden; well over it: shown
    eq(M.shows(500, 130, 10, { c }), 0, 'behind its head');
    eq(M.shows(500, 300 - 2.2 * 100, 10, { c }), 1, 'well over its head');
    -- beside its legs (no arm there), past its pad: shown
    eq(M.shows(500 + 0.5 * 100, 280, 10, { c }), 1, 'beside its legs');
    local edge = M.shows(c.slices[5].r - 0.5 * c.feather, c.top + (c.bottom - c.top) * 0.45, 10, { c });
    ok(edge > 0 and edge < 1, 'soft at the edge: ' .. edge);
    M.sys.now, M.sys.bones = savedNow, savedBones;
    M.shapes, M.settled = {}, {};
end);

test('the ring is sized once from the middle of its first reads; the arrow ignores sway and passing poses', function ()
    local savedNow, savedBones = M.sys.now, M.sys.bones;
    local now, tall, wide = 100, 0.7, 0.3;
    M.sys.now = function () return now; end
    M.sys.bones = function () return bonesAt(0, 0, 0, tall, wide); end
    M.shapes, M.settled = {}, {};
    local carby = { idx = 12, spawn = 0x102, race = 0, size = -1, hitbox = 0.8, x = 0, y = 0, z = 0, yaw = 0,
        name = 'Carbuncle' };
    local function step(t2, w2)
        tall, wide = t2, w2; now = now + M.SHAPE_EVERY;
        return M.height(carby), M.radius(carby);
    end
    -- just summoned: a big pose for the first half second, then at rest
    step(2.2, 0.9);
    ok(M.ringIn(carby) < 0.5, 'fading in');
    step(2.2, 0.9);
    local h, r;
    for _ = 1, 6 do h, r = step(0.7 + 0.04 * (_ % 2), 0.3 + 0.02 * (_ % 2)); end
    eq(M.ringIn(carby), 1, 'shown');
    local rest = r;
    ok(rest < 0.5, 'the ring from the rest pose, not the summon: ' .. rest);
    -- idling a long while: the ring never changes, the arrow holds still
    local hs, moves = h, 0;
    for i = 1, 200 do
        local hh, rr = step(0.7 + 0.1 * (i % 2), 0.3 + 0.05 * (i % 3) / 2);
        eq(rr, rest, 'the ring never changes');
        if hh ~= hs then moves = moves + 1; hs = hh; end
    end
    ok(moves <= 1, 'the arrow still: ' .. moves);
    ok(hs < 0.95, 'not at the summon height: ' .. hs);
    local body = M.bodyHeight(carby);
    ok(body < 0.95, "the lock ring's height from the rest pose: " .. body);
    -- arms raised a while: the arrow follows a moment later; the ring and the lock ring don't
    for _ = 1, 12 do h, r = step(1.5, 0.6); end
    ok(math.abs(h - (1.5 + M.SHAPE_TOP)) < 1e-6 and r == rest, ('raised: %.2f, ring %.2f'):format(h, r));
    eq(M.bodyHeight(carby), body, 'the lock ring stays put');
    -- someone else in the slot: sized afresh
    carby.name = 'Ifrit';
    for _ = 1, 8 do h, r = step(3.0, 1.2); end
    ok(r > 1 and math.abs(h - (3.0 + M.SHAPE_TOP)) < 1e-6, ('new one: %.2f, %.2f'):format(h, r));
    M.sys.now, M.sys.bones = savedNow, savedBones;
    M.shapes, M.settled = {}, {};
end);

test("a creature's lock ring comes from its body down the middle, not its raised wings; a person's from the top", function ()
    local savedNow, savedBones = M.sys.now, M.sys.bones;
    local now = 200;
    M.sys.now = function () return now; end
    -- a Wyvern facing +x: its root at the ground, its body hovering 0.7 to 2.1, wings raised to 3.1 out to each side
    local list = { { x = 0, h = 0, y = 0 } };
    for k = 0, 10 do list[#list + 1] = { x = 0.4 - 0.08 * k, h = -0.7 - 1.4 * k / 10, y = 0.05 * (k % 2) }; end
    for k = 1, 6 do
        list[#list + 1] = { x = 0, h = -1.8 - 0.22 * k, y = 0.25 + 0.2 * k };
        list[#list + 1] = { x = 0, h = -1.8 - 0.22 * k, y = -0.25 - 0.2 * k };
    end
    M.sys.bones = function () return list; end
    M.shapes, M.settled = {}, {};
    local wyvern = { idx = 13, spawn = 0x102, race = 0, size = -1, hitbox = 0.8, ownerJob = 14, name = 'Crackle',
        x = 0, y = 0, z = 0, yaw = 0 };
    for _ = 1, 8 do M.shape(wyvern); now = now + M.SHAPE_EVERY; end
    local hb = M.bodyHeight(wyvern);
    ok(math.abs(hb - (2.1 + M.SHAPE_TOP)) < 1e-6, 'the body, not the wings: ' .. hb);
    ok(math.abs(M.bodyLow(wyvern) - 0.7) < 0.2, 'from its belly, where it hovers: ' .. M.bodyLow(wyvern));
    ok(M.shape(wyvern).top > 3, 'the arrow still clears the wings');
    -- a person with arms raised out to the sides keeps the lock ring from the top
    M.shapes, M.settled = {}, {};
    local who = { idx = 14, spawn = 0x01, race = 1, size = -1, hitbox = 0.5, x = 0, y = 0, z = 0, yaw = 0, name = 'A' };
    for _ = 1, 8 do M.shape(who); now = now + M.SHAPE_EVERY; end
    ok(M.bodyHeight(who) > 3, 'a person: the top');
    eq(M.bodyLow(who), 0, 'a person: from the ground');
    M.sys.now, M.sys.bones = savedNow, savedBones;
    M.shapes, M.settled = {}, {};
end);

test('a ring point that projects to something not a number is left out, not drawn', function ()
    local calls = 0;
    local odd = function (_, x, z, y)
        calls = calls + 1;
        if calls == 3 then return true, 5, 1; end
        return 500 + x * 10, 300 + z * 10, 6;
    end
    local pts = M.circle(cam, odd, 0, 6, 0, 1, 1.2, 8, 0, nil);
    local bad = 0;
    for k = 0, 8 do if pts[k] == false then bad = bad + 1; end end
    eq(bad, 1, 'one left out');
end);

test('a target mostly behind someone in front: its lock ring fades out (it would seem to ring their head)', function ()
    local covers = { M.cover(cam, project, { x = 0, y = 7, z = 0, spawn = 0x01, race = 2 }) };
    local hare = { x = 0, y = 9, z = 0, spawn = 0x10, race = 0, size = -1, hitbox = 1.1 };
    local hidden = M.inView(cam, project, hare, 0.7, 9, covers);
    ok(hidden < 0.3, 'a hare right behind a person: ' .. hidden);
    local aside = { x = 2, y = 9, z = 0, spawn = 0x10, race = 0, size = -1, hitbox = 1.1 };
    eq(M.inView(cam, project, aside, 0.7, 9, covers), 1, 'beside them: all of it');
    eq(M.inView(cam, project, hare, 0.7, 5, covers), 1, 'in front of them: all of it');
end);

-- ---------------------------------------------------------------- drawn in the game's scene (lib/scene)

local function fakeScene()
    local S = { state = 'off', starts = 0, stops = 0, resets = 0, DEPTH = 1, ADD = 2, ANCHOR = 4, BEHIND = 8,
        batches = {} };
    function S.start()
        S.starts = S.starts + 1;
        if S.failWith then
            S.state, S.reason = 'failed', S.failWith;
            if S.onFail then S.onFail(S.failWith); end
            return false;
        end
        S.state = 'on';
        return true;
    end
    function S.check() end
    function S.usable() return S.state == 'on' and not S.noDepth; end
    function S.stop() S.stops = S.stops + 1; if S.state ~= 'failed' then S.state = 'off'; end end
    function S.reset() S.resets = S.resets + 1; S.state, S.reason = 'off', nil; end
    function S.argb(r, g, b, a) return { r, g, b, a }; end
    function S.begin() S.batches, S.cur = {}, nil; end
    function S.batch(tex, flags, actor, ax, ay, az)
        local b = { tex = tex, flags = flags, actor = actor, ax = ax, ay = ay, az = az, v = {} };
        S.batches[#S.batches + 1], S.cur = b, b;
        return true;
    end
    function S.vert(x, y, z, c, u, v) S.cur.v[#S.cur.v + 1] = { x, y, z, c, u, v }; end
    function S.commit() S.committed = S.batches; end
    return S;
end
local function inScene(S)
    local sc = fakeScene();
    M.sys.scene = function () return sc; end
    M.sys.actor = function (i) return 0x5000 + i; end
    M.failTold = nil;
    return sc;
end
local function sceneVerts(sc)
    local n, hidden = 0, 0;
    for _, b in ipairs(sc.committed or {}) do
        for _, v in ipairs(b.v) do
            n = n + 1;
            if v[4][4] < 0.005 then hidden = hidden + 1; end
        end
    end
    return n, hidden;
end

local function ringBatches(sc)
    local out = {};
    for _, b in ipairs(sc.committed or {}) do
        local sum = 0;
        for _, v in ipairs(b.v) do sum = sum + v[2]; end
        if #b.v > 0 and sum / #b.v > -0.2 then out[#out + 1] = b; end
    end
    return out;
end

test("drawn in the scene: the ring as triangles round the target's model", function ()
    reset({ target_arrow = false });
    local sc = inScene();
    M.main = 5;
    M.draw();
    ok(M.inScene, 'in the scene');
    eq(M.dl.lines + M.dl.quads + M.dl.tris + M.dl.images, 0, 'nothing over the screen');
    ok(#sc.committed >= 1, 'batches handed over');
    local r = M.radius(M.sys.entity(5));
    for _, b in ipairs(sc.committed) do
        eq(b.flags, sc.DEPTH + sc.ANCHOR, 'walls hide it; it follows the model');
        eq(b.actor, 0x5005, "the target's model");
        ok(b.ax == 0 and b.ay == 0 and b.az == 10, 'round its feet (east, height, north)');
        eq(#b.v % 3, 0, 'whole triangles');
        for _, v in ipairs(b.v) do
            local d = math.sqrt(v[1] * v[1] + v[3] * v[3]);
            ok(d > r * 0.5 and d < r * 1.6, 'round it: ' .. d);
            ok(v[2] < 0 and v[2] > -0.2, 'just over the ground (height negative up): ' .. v[2]);
        end
    end
    local n = sceneVerts(sc);
    ok(n > 300, 'the glow, the arcs and the edge: ' .. n);
end);

test('in the scene none of our own hiding is worked out (its depth hides them): no outlines, walls or dimming', function ()
    reset({ target_lock = true });
    local sc = inScene();
    nearList = { 8 };
    M.nearCache = nil;
    wallNow, lockedOn = true, true;
    local calls = {};
    local saved = {};
    for _, f in ipairs({ 'cover', 'sight', 'solid', 'seen', 'fade', 'inView', 'shows', 'others' }) do
        saved[f] = M[f];
        M[f] = function (...) calls[f] = (calls[f] or 0) + 1; return saved[f](...); end;
    end
    M.main = 5;
    M.draw();
    for f, fn in pairs(saved) do M[f] = fn; end
    eq(next(calls), nil, 'none called: ' .. table.concat((function () local o = {} for k, n in pairs(calls) do o[#o + 1] = k .. ' ' .. n end return o end)(), ', '));
    local n, hidden = sceneVerts(sc);
    ok(n > 0, 'drawn');
    eq(hidden, 0, 'nothing faded by someone in front');
end);

test('in the scene, walls do not dim the ring (its depth hides it)', function ()
    reset({ target_arrow = false });
    local sc = inScene();
    wallNow = true;
    M.main = 5;
    M.draw();
    local alphas = {};
    for _, b in ipairs(sc.committed) do for _, v in ipairs(b.v) do alphas[#alphas + 1] = v[4][4]; end end
    table.sort(alphas);
    ok(alphas[#alphas] > 0.5, 'not dimmed: ' .. alphas[#alphas]);
end);

---The arrow's batches (above the head) in a scene: { depth-tested }, { behind }.
local function arrowBatches(sc)
    local lit, behind = {}, {};
    for _, b in ipairs(sc.committed or {}) do
        local top = 0;
        for _, v in ipairs(b.v) do top = math.min(top, v[2]); end
        if #b.v > 0 and top < -M.height(M.sys.entity(5)) then
            if b.flags == sc.BEHIND + sc.ANCHOR then behind[#behind + 1] = b; else lit[#lit + 1] = b; end
        end
    end
    return lit, behind;
end

test('the arrow in the scene: stood up over the head facing the camera, following the model; faint where hidden', function ()
    reset({ target_ring = false });
    local sc = inScene();
    M.main = 5;
    M.draw();
    eq(M.dl.quads + M.dl.tris + M.dl.images, 0, 'nothing over the screen');
    local lit, behind = arrowBatches(sc);
    ok(#lit >= 1 and #behind >= 1, ('drawn twice: %d, %d'):format(#lit, #behind));
    local nl, nb, maxA, maxB = 0, 0, 0, 0;
    for _, b in ipairs(lit) do
        eq(b.flags, sc.DEPTH + sc.ANCHOR, 'walls hide it');
        eq(b.actor, 0x5005, "the target's model");
        for _, v in ipairs(b.v) do nl = nl + 1; maxA = math.max(maxA, v[4][4]); end
    end
    for _, b in ipairs(behind) do
        eq(b.actor, 0x5005, "the target's model");
        for _, v in ipairs(b.v) do nb = nb + 1; maxB = math.max(maxB, v[4][4]); end
    end
    eq(nl, nb, 'the same triangles');
    ok(maxB < maxA * 0.5 and maxB > 0.05, ('faint behind: %.2f of %.2f'):format(maxB, maxA));
    -- facing the camera (it looks along +y here): flat in y, wide in x, tall in height
    local x0, x1, y0, y1 = 99, -99, 99, -99;
    for _, b in ipairs(lit) do for _, v in ipairs(b.v) do
        x0, x1, y0, y1 = math.min(x0, v[1]), math.max(x1, v[1]), math.min(y0, v[3]), math.max(y1, v[3]);
    end end
    ok(x1 - x0 > 0.1, 'across: ' .. (x1 - x0));
    ok(y1 - y0 < (x1 - x0) * 0.2, 'facing the camera: ' .. (y1 - y0));
    -- a wall in front: still drawn the same (its depth hides it there)
    wallNow = true;
    sc = inScene();
    M.draw();
    lit = arrowBatches(sc);
    ok(#lit >= 1, 'not faded out by our wall test');
end);

test("XIV look: the arrow in the scene with XIV's art (TargetCursor)", function ()
    reset({ target_ring = false });
    imported();
    local sc = inScene();
    M.main = 5;
    M.draw();
    local used = {};
    for _, b in ipairs(sc.committed) do if b.tex then used[b.tex] = (used[b.tex] or 0) + 1; end end
    eq(used.cursor3, 2, 'its glow, twice (lit and faint)');
    eq(used.cursor4, 2, 'its lines, twice');
    eq(M.dl.images + M.dl.quads + M.dl.tris, 0, 'nothing over the screen');
end);

test('no depth buffer in the scene now (a load screen): all over the screen, the hook kept', function ()
    reset();
    local sc = inScene();
    sc.state, sc.noDepth = 'on', true;
    M.main = 5;
    M.draw();
    ok(not M.inScene, 'not in the scene');
    ok(sc.committed == nil, 'nothing handed over');
    ok(M.dl.lines > 0 and M.dl.quads + M.dl.tris > 0, 'ring and arrow over the screen');
    eq(sc.stops, 0, 'not stopped');
    local said = {};
    M.sys.say = function (m) said[#said + 1] = m; end
    M.draw();
    eq(#said, 0, 'nothing said');
end);

test('overlay chosen: nothing in the scene, the ring over the screen', function ()
    reset({ target_draw = 'overlay' });
    local sc = inScene();
    sc.state = 'on';
    M.main = 5;
    M.draw();
    ok(not M.inScene and sc.stops > 0, 'stopped');
    ok(sc.committed == nil, 'nothing handed over');
    ok(M.dl.lines > 0, 'the ring over the screen');
    ok(M.dl.quads + M.dl.tris > 0, 'the arrow over the screen');
end);

test("the scene can't be drawn in: the ring over the screen, and why said once", function ()
    reset();
    local sc = inScene();
    sc.failWith = 'no scene draws';
    local said = {};
    M.sys.say = function (m) said[#said + 1] = m; end
    M.main = 5;
    M.draw();
    M.draw();
    eq(#said, 1, 'said once');
    ok(said[1]:find('no scene draws', 1, true), said[1]);
    ok(M.dl.lines > 0, 'the ring over the screen');
    eq(sc.starts, 1, 'not tried again by itself');
    -- asked for by hand: tried again
    local u = {};
    M.command(u, 'draw', 'scene');
    eq(u.target_draw, 'scene');
    eq(sc.resets, 1, 'tried again');
end);

test('locked on in the scene: the lock ring is in the scene too, round the chest (points drawn by hand)', function ()
    reset({ target_arrow = false });
    local sc = inScene();
    lockedOn = true;
    M.main = 5;
    M.draw();
    local chest;
    for _, b in ipairs(sc.committed) do
        local sum = 0;
        for _, v in ipairs(b.v) do sum = sum + v[2]; end
        if #b.v > 0 and sum / #b.v < -0.2 then chest = b; end
    end
    ok(chest and #chest.v == 12, 'four points turning round it, up at the chest');
    eq(chest.actor, 0x5005, 'following the model');
    eq(chest.flags, sc.DEPTH + sc.ANCHOR, 'walls hide it, no faint pass');
    eq(M.dl.tris + M.dl.quads + M.dl.images, 0, 'none over the screen');
end);

test("locked on in the scene, XIV look: TargetCursor's lock ring there, nothing over the screen", function ()
    reset({ target_arrow = false });
    imported();
    local sc = inScene();
    lockedOn = true;
    M.main = 5;
    M.draw();
    local used = {};
    for _, b in ipairs(sc.committed) do if b.tex then used[b.tex] = (used[b.tex] or 0) + 1; end end
    eq(used.cursor2, 1, 'its glow');
    eq(used.cursor1, 1, 'its lines');
    eq(M.dl.tris + M.dl.quads + M.dl.images, 0, 'none over the screen');
end);

test("XIV look in the scene: the band, its glow, an enemy's arrowhead and chevrons as the game's textures", function ()
    reset({ target_arrow = false });
    imported();
    world[5].yaw = math.pi / 2;
    local sc = inScene();
    M.main = 5;
    M.draw();
    local used = {};
    for _, b in ipairs(sc.committed) do if b.tex then used[b.tex] = (used[b.tex] or 0) + 1; end end
    ok(used.uitgl01_o and used.uitgl02_o, 'band and glow');
    eq(used.uitgl05_o, 1, 'the arrowhead');
    eq(used.uitgl10_o, 2, 'a chevron each side');
    eq(M.dl.images, 0, 'nothing over the screen');
end);

test('/xihq targetmark draw', function ()
    reset();
    local sc = inScene();
    local u = {};
    local line = M.command(u, 'draw', 'overlay');
    eq(u.target_draw, 'overlay');
    ok(line:find('over the screen (overlay)', 1, true), line);
    local usage = M.command(u, 'people', 'off');
    ok(usage:find('Usage', 1, true) and u.target_people == nil, 'no people setting any more');
    M.command(u, 'draw', 'auto');
    eq(u.target_draw, 'auto');
    local usage = M.command(u, 'draw', 'sideways');
    ok(usage:find('Usage', 1, true), usage);
end);

test("a Mog House's door (the game's own target, no entity): the arrow at the game's arrow, gone with it", function ()
    reset();
    local own;
    M.sys.ownArrow = function () return own and own[1], own and own[2]; end
    M.main = 0;
    own = nil;
    local dl = recorder(); M.sys.drawList = function () return dl; end
    M.draw();
    eq(M.drawn, 0, 'no target: none');
    own = { 600, 400 };
    M.draw();
    eq(M.drawn, 1, 'the door: an arrow');
    ok(dl.tris + dl.quads + dl.images > 0, 'drawn');
    ok(dl.lowest <= 400 + 20, "its point at the game's arrow (bobbing a little)");
    own = { -50, 400 };
    M.draw();
    eq(M.drawn, 0, 'off the screen: none');
    own = { 600, 400 };
    M.S.target_arrow = false;
    M.draw();
    eq(M.drawn, 0, 'arrows off: none');
end);

return results;
