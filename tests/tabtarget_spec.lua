-- Tests for Tab: what's targetable in front of you, nearest first, of what a filter picks (Tab: monsters;
-- Ctrl+Tab: everything, a ??? the game doesn't draw included when near). The game is a stand-in.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['lib.debug'] = { on = false, log = function () end };
setmetatable(_G, { __index = function (_, k) if type(k) == 'string' and k:match('^ImGui') then return 1; end end });
package.loaded['imgui'] = setmetatable({
    GetIO = function () return { DisplaySize = { x = 1920, y = 1080 } }; end,
}, { __index = function () return function () return false; end; end });

local DRAWN, CULLED, UNDRAWN = 0x40400200, 0x40404000, 0x40400000;
-- index: name, spawn flags, render flags, x (yalms from you along a line), height (negative is up), y
local E = {};
local function reset()
    E = {
        [1]  = { 'Me', 0x01, DRAWN, 0 },
        [5]  = { 'Goblin Thug', 0x10, 0x00402200, 6 },
        [6]  = { 'Bee', 0x10, 0x00402200, 20 },
        [7]  = { 'Perley', 0x02, DRAWN, 3 },
        [8]  = { '_6t2', 0x22, DRAWN, 9 },            -- a door (the game shows its own name)
        [9]  = { '???', 0x02, UNDRAWN, 4 },            -- a ??? with no model: not drawn, not hidden
        [10] = { '???', 0x02, UNDRAWN, 18 },           -- one far off: past M.TAB_UNSEEN
        [11] = { 'Treasure Chest', 0x02, DRAWN, 12 },
        [12] = { 'Baunise', 0x02, CULLED, 25 },        -- out of the game's draw range: hidden
        [13] = { 'Wayfarer', 0x01, DRAWN, 14 },        -- another player
        [14] = { '     ', 0x02, DRAWN, 2 },            -- scenery (a name of blanks)
        [15] = { 'Far Guard', 0x02, DRAWN, 40 },       -- past Tab's range
    };
end
local current, myStatus = 0, 0;
local member1, pets = 0, {};
local entity = setmetatable({
    GetName = function (_, i) return E[i] and E[i][1]; end,
    GetSpawnFlags = function (_, i) return E[i] and E[i][2] or 0; end,
    GetRenderFlags0 = function (_, i) return E[i] and E[i][3] or 0; end,
    GetLocalPositionX = function (_, i) return E[i] and E[i][4] or 0; end,
    GetLocalPositionY = function (_, i) return E[i] and E[i][6] or 0; end,
    GetLocalPositionZ = function (_, i) return E[i] and E[i][5] or 0; end,
    GetHPPercent = function () return 100; end,
    GetStatus = function (_, i) return i == 1 and myStatus or 0; end,
    GetPetTargetIndex = function (_, i) return pets[i] or 0; end,
}, { __index = function () return function () return 0; end; end });
local memory = {
    GetEntity = function () return entity; end,
    GetTarget = function ()
        return { GetTargetIndex = function () return current; end, GetIsSubTargetActive = function () return 0; end,
            SetTarget = function (_, i) current = i; end };
    end,
    GetParty = function () return { GetMemberTargetIndex = function (_, k) return (k == 0 and 1) or (k == 1 and member1) or 0; end }; end,
};
_G.AshitaCore = { GetMemoryManager = function () return memory; end };

local targeting = require('modules.targeting.init');
targeting.camera = function () return nil; end   -- (no screen here: everything counts as on it)
targeting.shape = function () return nil; end

local function order(list)
    local out = {};
    for _, e in ipairs(list) do out[#out + 1] = tostring(e.index); end
    return table.concat(out, ' ');
end

test('Ctrl+Tab (filter b) lists everything targetable, nearest first: NPCs, a ??? not drawn, a door, a chest, players, enemies', function ()
    reset();
    eq(order(targeting.tabList('b')), '7 9 5 8 11 13 6', 'the order');
end);

test('Tab (filter a) picks monsters only, to start', function ()
    reset();
    eq(order(targeting.tabList('a')), '5 6', 'monsters');
    eq(order(targeting.tabList(true)), '5 6', 'monsters only (the pad)');
end);

test('never you, scenery, one the game has hidden (out of its draw range), or past range', function ()
    reset();
    local found = {};
    for _, e in ipairs(targeting.tabList('b')) do found[e.index] = true; end
    eq(found[1], nil, 'you'); eq(found[14], nil, 'scenery'); eq(found[12], nil, 'hidden');
    eq(found[15], nil, 'too far'); eq(found[10], nil, 'a ??? not drawn, far off');
end);

test('kinds: NPC, object (door, chest, a ??? not drawn), player, monster', function ()
    reset();
    local kinds = {};
    for _, e in ipairs(targeting.tabList('b')) do kinds[e.index] = e.kind; end
    eq(kinds[7], 'npc'); eq(kinds[9], 'object', 'a ??? not drawn'); eq(kinds[8], 'object', 'a door');
    eq(kinds[11], 'object', 'a chest'); eq(kinds[13], 'player'); eq(kinds[5], 'mob');
end);

test('party (trusts too) and pets are their own kinds', function ()
    reset();
    E[16] = { 'Kupipi', 0x02, DRAWN, 5 };          -- a trust in your party
    E[17] = { 'Carbuncle', 0x02, DRAWN, 7 };       -- your pet
    member1, pets[1] = 16, 17;
    local kinds = {};
    for _, e in ipairs(targeting.tabList('b')) do kinds[e.index] = e.kind; end
    eq(kinds[16], 'party'); eq(kinds[17], 'pet');
    local was = targeting.filter;
    targeting.filter = function () return { party = true }; end
    eq(order(targeting.tabList('a')), '16', 'party only');
    targeting.filter = function () return { pet = true, mob = true }; end
    eq(order(targeting.tabList('a')), '5 17 6', 'pets and monsters');
    targeting.filter = was;
    member1, pets[1] = 0, nil;
end);

test('a filter picks its kinds; a ??? not drawn only when objects or NPCs are picked', function ()
    reset();
    local was = targeting.filter;
    targeting.filter = function () return { object = true }; end
    eq(order(targeting.tabList('a')), '9 8 11', 'objects');
    targeting.filter = function () return { npc = true }; end
    eq(order(targeting.tabList('a')), '7', 'NPCs');
    targeting.filter = function () return { player = true, mob = true }; end
    eq(order(targeting.tabList('a')), '5 13 6', 'players and monsters: no ??? not drawn');
    targeting.filter = function () return {}; end
    eq(order(targeting.tabList('a')), '', 'nothing picked');
    eq(targeting.cycle(1), nil, 'Tab: nothing');
    targeting.filter = was;
end);

test('filters from settings: ui.tab_<a|b>_<kind>, the defaults where unset', function ()
    local f = targeting.filterFrom({ tab_a_npc = true, tab_a_mob = false }, 'a');
    eq(f.npc, true); eq(f.mob, false); eq(f.object, false);
    local b = targeting.filterFrom({}, 'b');
    for _, k in ipairs(targeting.KINDS) do eq(b[k], true, 'b: ' .. k); end
end);

test('Tab steps through them and back with Shift+Tab; Ctrl+Tab through everything', function ()
    reset(); current = 0;
    eq(targeting.cycle(1), 5, 'Tab: the nearest monster');
    eq(targeting.cycle(1), 6, 'the next');
    eq(targeting.cycle(-1), 5, 'Shift+Tab: back');
    current = 0;
    eq(targeting.cycle(1, 'b'), 7, 'Ctrl+Tab: the nearest of all');
    eq(targeting.cycle(1, 'b'), 9, 'then the ???');
    eq(targeting.cycle(-1, 'b'), 7, 'Ctrl+Shift+Tab: back');
end);

test("the pad's L2 + L1 / R1: enemies only, fighting or not", function ()
    reset(); myStatus = 0; current = 0;
    eq(targeting.cycle(1, true), 5, 'the nearest enemy');
    eq(targeting.cycle(1, true), 6, 'the next enemy');
end);

test('on your level: one right under a walkway is skipped (Jeuno), one on a stair step or a ramp is not', function ()
    reset();
    E[20] = { 'Under the Walkway', 0x02, DRAWN, 2, 7 };      -- 2 yalms along, 7 below: the floor under you
    E[21] = { 'Below Too', 0x02, DRAWN, 4, 9, 1 };           -- 4 along, 9 below
    E[22] = { 'On the Stairs', 0x02, DRAWN, 3, -2 };         -- a stair step up
    E[23] = { 'Down the Ramp', 0x02, DRAWN, 13, 6 };         -- down a ramp, further off
    E[24] = { 'Far Below', 0x02, DRAWN, 16, 11 };            -- the level below, across the hall: past BAND_MAX
    local got = ' ' .. order(targeting.tabList('b')) .. ' ';
    eq(got:find(' 20 ') == nil, true, 'right below: skipped');
    eq(got:find(' 21 ') == nil, true, 'below, near: skipped');
    eq(got:find(' 24 ') == nil, true, 'far below: skipped');
    eq(got:find(' 22 ') ~= nil, true, 'a stair step: kept');
    eq(got:find(' 23 ') ~= nil, true, 'down a ramp: kept');
    -- Tab (monsters) and the pad's monsters too
    E[25] = { 'Goblin Below', 0x10, 0x00402200, 1, 8 };
    eq(order(targeting.tabList('a')), '5 6', 'a monster on the floor below: skipped');
    eq(order(targeting.tabList(true)), '5 6', 'and for the pad');
end);

test('the order: nearest first, height counted; the same distance, left to right on screen', function ()
    reset();
    E = { [1] = { 'Me', 0x01, DRAWN, 0 },
        [30] = { 'Level', 0x02, DRAWN, 5 },              -- 5 yalms
        [31] = { 'Up a Step', 0x02, DRAWN, 4, -3.5 },    -- 4 along, 3.5 up: 5.3
        [32] = { 'Beside', 0x02, DRAWN, 3 } };
    eq(order(targeting.tabList('b')), '32 30 31', 'height counts in the distance');
    local a = { index = 40, dist = 5, dist3 = 5, sx = 900 };
    local b = { index = 41, dist = 5, dist3 = 5, sx = 300 };
    eq(targeting.closer(b, a), true, 'left before right'); eq(targeting.closer(a, b), false);
end);

test("nothing in a filter's range: Tab goes through the other filter's list; back to its own once there is", function ()
    reset();
    local wasF, wasSet = targeting.filter, targeting.set;
    targeting.filter = function (which) return targeting.filterFrom(nil, which); end   -- Tab: monsters; Ctrl+Tab: all
    local set = {};
    targeting.set = function (i) set[#set + 1] = i; current = i; end
    -- a town: no monsters
    E[5], E[6] = nil, nil;
    current = 0;
    local list, used = targeting.cycleList('a');
    eq(used, 'b', 'Tab: none, so the second filter'); eq(order(list), '7 9 8 11 13', 'everything');
    eq(targeting.cycle(1, 'a'), 7, 'Tab targets the nearest of everything');
    eq(targeting.cycle(1, 'a'), 9, 'and on through it');
    eq(targeting.cycle(-1, 'a'), 7, 'Shift+Tab back');
    eq(targeting.cycle(1, true), 9, "the pad's enemy buttons too");
    -- a monster comes in range: Tab's own again
    reset();
    list, used = targeting.cycleList('a');
    eq(used, 'a', 'its own filter'); eq(order(list), '5 6', 'monsters only');
    eq(targeting.cycle(1, 'a'), 5, 'the monster');
    eq(select(2, targeting.cycleList(true)), true, 'the pad: monsters');
    -- the second filter set to something not in range while Tab's has some: Tab's list
    targeting.filter = function (which) if which == 'b' then return { party = true }; end return { mob = true }; end
    list, used = targeting.cycleList('b');
    eq(used, 'a', "Ctrl+Tab: none, so Tab's"); eq(order(list), '5 6');
    -- both empty: nothing
    targeting.filter = function () return { party = true }; end
    current = 0;
    eq(targeting.cycle(1, 'a'), nil, 'nobody at all');
    targeting.filter, targeting.set = wasF, wasSet;
end);

test("the fallback off (Nothing in filter: use everything): an empty filter is nothing, as before", function ()
    reset();
    local wasF, wasSet, wasFb = targeting.filter, targeting.set, targeting.fallback;
    targeting.filter = function (which) return targeting.filterFrom(nil, which); end
    targeting.set = function (i) current = i; end
    E[5], E[6] = nil, nil;   -- a town
    current = 0;
    targeting.fallback = function () return false; end
    local list, used = targeting.cycleList('a');
    eq(used, 'a'); eq(#list, 0, 'off: nothing');
    eq(targeting.cycle(1, 'a'), nil, 'Tab does nothing');
    eq(targeting.cycle(1, true), nil, "nor the pad's enemy buttons");
    eq(current, 0, 'no target');
    targeting.fallback = function () return true; end
    eq(select(2, targeting.cycleList('a')), 'b', 'on: everything');
    eq(targeting.cycle(1, true), 7, 'the pad too');
    targeting.filter, targeting.set, targeting.fallback = wasF, wasSet, wasFb;
end);

test("levelInfo (/xihq target info): distance, height apart and the band's verdict for your target", function ()
    reset();
    E[20] = { 'Under the Walkway', 0x02, DRAWN, 3, 7, 4 };   -- 3 along, 4 across (5 flat), 7 below
    E[22] = { 'On the Stairs', 0x02, DRAWN, 3, -2 };
    current = 20;
    local i = targeting.levelInfo();
    eq(i.index, 20); eq(i.name, 'Under the Walkway');
    eq(i.dist, 5, 'flat distance'); eq(i.dz, 7, 'below: positive'); eq(i.allowed, targeting.allowed(5));
    eq(i.reachable, false, 'Tab skips it');
    i = targeting.levelInfo(22);
    eq(i.dz, -2, 'above: negative'); eq(i.reachable, true, 'Tab can pick it');
    current = 0;
    eq(targeting.levelInfo(), nil, 'nothing targeted');
end);

-- A stand-in for the zone's collision mesh (lib/ximesh), in the server's axes (x, height, y): the walkway you stand
-- on (a slab just under your feet, x -5..5) and a wall at x = 10.5 (y -2..2).
local function slabMesh()
    local m = { calls = 0 };
    function m:blocked(ax, ay, az, bx, by, bz)
        self.calls = self.calls + 1;
        local H = 0.2;
        if (ay - H) * (by - H) < 0 then
            local t = (H - ay) / (by - ay);
            local x = ax + (bx - ax) * t;
            if x >= -5 and x <= 5 then return true; end
        end
        local W = 10.5;
        if (ax - W) * (bx - W) < 0 then
            local t = (W - ax) / (bx - ax);
            local y = az + (bz - az) * t;
            if y >= -2 and y <= 2 then return true; end
        end
        return false;
    end
    return m;
end

test('line of sight: under the walkway and behind a wall dropped; the stairs, a door and open ground kept', function ()
    reset();
    local wasMesh = targeting.mesh;
    local mesh = slabMesh();
    targeting.mesh = function () return mesh; end
    E[20] = { 'Under the Walkway', 0x02, DRAWN, 6, 6 };      -- passes the band (6 along, 6 below) but the floor is between
    E[22] = { 'On the Stairs', 0x02, DRAWN, 3, -2 };         -- a step up: in sight
    E[26] = { 'Behind the Wall', 0x02, DRAWN, 11.5 };        -- same level, the wall between
    E[27] = { 'Round the Corner', 0x02, DRAWN, 11.5, 0, 3 }; -- past the wall's end: in sight
    E[28] = { '_6t9', 0x22, DRAWN, 12 };                     -- a door in the wall: never dropped
    E[11], E[13], E[6] = nil, nil, nil;                      -- (the others past the wall out of the way)
    local got = ' ' .. order(targeting.tabList('b')) .. ' ';
    eq(got:find(' 20 ') == nil, true, 'under the walkway: dropped');
    eq(got:find(' 26 ') == nil, true, 'behind the wall: dropped');
    eq(got:find(' 22 ') ~= nil, true, 'the stairs: kept');
    eq(got:find(' 27 ') ~= nil, true, "round the wall's end: kept");
    eq(got:find(' 28 ') ~= nil, true, 'a door: kept');
    eq(got:find(' 7 ') ~= nil, true, 'open ground: kept');
    eq(targeting.lastHidden, 2, 'two out of sight (the debug line says so)');
    -- the head clear, the chest not (over a low wall): kept
    local low = { blocked = function (_, ax, ay, az, bx, by) return by > -1.5; end };   -- (only rays to below -1.5 high clear)
    eq((targeting.inSight({ x = 4, y = 0, z = 0, h = 2 }, 0, -1.5, 0, low)), true, 'its head seen over a low wall');
    targeting.mesh = wasMesh;
end);

test('line of sight fails open: no mesh (just zoned), an error, or no eyes keeps everyone', function ()
    reset();
    local wasMesh, wasEyes = targeting.mesh, targeting.eyes;
    E[26] = { 'Behind the Wall', 0x02, DRAWN, 11.5 };
    targeting.mesh = function () return nil; end
    eq(order(targeting.tabList('b')):find('26') ~= nil, true, 'no mesh: kept');
    targeting.mesh = function () return { blocked = function () error('bad mesh'); end }; end
    eq(order(targeting.tabList('b')):find('26') ~= nil, true, 'an error: kept');
    targeting.mesh = function () error('no file'); end
    eq(order(targeting.tabList('b')):find('26') ~= nil, true, 'the mesh not to be had: kept');
    targeting.mesh = function () return slabMesh(); end
    targeting.eyes = function () return nil; end
    eq(order(targeting.tabList('b')):find('26') ~= nil, true, 'your eyes unknown: kept');
    targeting.mesh, targeting.eyes = wasMesh, wasEyes;
end);

test('line of sight in the fallback, the pad (D-pad, Confirm) and /xihq target info', function ()
    reset();
    local wasMesh, wasF, wasSet = targeting.mesh, targeting.filter, targeting.set;
    local mesh = slabMesh();
    targeting.mesh = function () return mesh; end
    targeting.filter = function (which) return targeting.filterFrom(nil, which); end
    targeting.set = function (i) current = i; end
    E[5], E[6] = nil, nil;   -- a town: Tab falls back to everything
    E[20] = { 'Under the Walkway', 0x02, DRAWN, 6, 6 };
    local list, used = targeting.cycleList('a');
    eq(used, 'b'); eq((' ' .. order(list) .. ' '):find(' 20 '), nil, 'the fallback: dropped too');
    -- the pad: its onScreen (D-pad, Confirm with nothing targeted) with targeting's own checks
    local wire = require('modules.pad.wire');
    wire.with({ targeting = targeting });
    local seen = {};
    for _, e in ipairs(wire.onScreen(30)) do seen[e.index] = true; end
    eq(seen[20], nil, "the pad's D-pad: dropped"); eq(seen[7], true, 'and the rest kept');
    -- /xihq target info says so
    current = 20;
    local i = targeting.levelInfo();
    eq(i.sight, 'blocked', 'target info: behind a floor');
    current = 7;
    eq(targeting.levelInfo().sight, 'clear');
    targeting.mesh = function () return nil; end
    eq(targeting.levelInfo().sight, 'unknown', 'no mesh');
    current = 0;
    targeting.mesh, targeting.filter, targeting.set = wasMesh, wasF, wasSet;
end);

test("a floor down (Port Jeuno: 0 and 8, measured) is off your level at any distance, with no mesh too", function ()
    reset();
    local wasMesh = targeting.mesh;
    targeting.mesh = function () return nil; end
    E[30] = { 'Narsha', 0x02, DRAWN, 26.6, 8 };    -- as measured: 26.6 away, 8.0 below
    E[31] = { 'Futri', 0x02, DRAWN, 15.9, 8 };     -- 15.9 away, 8.0 below
    E[32] = { 'Falak', 0x02, DRAWN, 20, 0 };       -- on your floor, well off
    E[33] = { 'Halfway Down', 0x02, DRAWN, 12, 4 }; -- half a floor down a ramp, 12 away
    local got = ' ' .. order(targeting.tabList('b')) .. ' ';
    eq(got:find(' 30 '), nil, '8 below at 26.6: skipped'); eq(got:find(' 31 '), nil, '8 below at 15.9: skipped');
    eq(got:find(' 32 ') ~= nil, true, 'your floor, far off: kept'); eq(got:find(' 33 ') ~= nil, true, 'halfway down a ramp: kept');
    targeting.mesh = wasMesh;
end);

test("a Mog House: Tab and the D-pad go Moogle, the door (the game's Tab), Moogle; nothing of XIHQ's asks", function ()
    reset();
    for k in pairs(E) do if k ~= 1 then E[k] = nil; end end
    E[114] = { 'Moogle', 0x02, DRAWN, 3 };
    local zoning = require('modules.ui.zoning');
    local was = { mog = zoning.mog, tab = targeting.gameTab, up = targeting.targetWindowUp, clock = targeting.clock,
        zoning = zoning.zoning };
    local tabs, now, up = 0, 100, false;
    local gameTakes = true;   -- the game's Tab reaches the door
    targeting.gameTab = function () tabs = tabs + 1; if gameTakes then current = 0; up = true; end end
    targeting.targetWindowUp = function () return up; end
    targeting.clock = function () return now; end
    zoning.mog = true;
    local function fresh() current = 0; up = false; targeting.doorTab = nil; end
    fresh();
    eq(targeting.cycle(1, 'a'), 114, 'Tab: the Moogle first');
    eq(current, 114);
    eq(targeting.cycle(1, 'a'), targeting.DOOR, "Tab again: the door");
    eq(tabs, 1, "the game's Tab, once"); eq(current, 0, 'the game has its door (never -1)');
    eq(targeting.gameTargetOwn(), true); eq(targeting.gameOwnName() ~= nil, true, 'a name for the target bar');
    targeting.tickDoor();
    eq(targeting.doorTab, nil, 'done');
    -- from the door, Tab: the Moogle (the game's target window goes with SetTarget)
    eq(targeting.cycleCurrent(), targeting.DOOR, 'Tab counts from the door');
    eq(targeting.cycle(1, 'a'), 114, 'Tab again: the Moogle'); up = false;
    -- the game's Tab misses: pressed a few times, then nothing (no question of XIHQ's), the Moogle still targeted
    gameTakes = false;
    eq(targeting.cycle(1, 'a'), targeting.DOOR);
    for _ = 1, 10 do now = now + 0.3; targeting.tickDoor(); end
    eq(tabs, 1 + targeting.DOOR_TAPS, "the game's Tab, DOOR_TAPS times");
    eq(targeting.doorTab, nil, 'given up'); eq(current, 114, 'the Moogle still');
    eq(targeting.cycleCurrent(), 114, 'Tab counts from the Moogle');
    eq(package.loaded['modules.ui.mogexit'], nil, 'no exit question of its own');
    -- the room still loading (between zones): no door to Tab to
    current = 0; zoning.zoning = function () return true; end
    eq(targeting.cycle(1, 'a'), 114); eq(targeting.cycle(1, 'a'), 114, 'loading: no door');
    zoning.zoning = was.zoning;
    -- the pad's D-pad, through the same list
    gameTakes = true; fresh();
    local wire = require('modules.pad.wire');
    wire.with({ targeting = targeting });
    eq(wire.step(1, 'a'), 114, 'D-pad: the Moogle');
    eq(wire.step(1, 'a'), targeting.DOOR, 'D-pad: the door');
    eq(current, 0); eq(up, true);
    up = false; current = 114;
    eq(wire.step(1, 'a'), targeting.DOOR, 'D-pad from the Moogle again: the door');
    -- out of a Mog House: no door
    zoning.mog = false; fresh();
    eq(targeting.cycle(1, 'a'), 114); eq(targeting.cycle(1, 'a'), 114, 'outside: no door');
    zoning.mog, targeting.gameTab, targeting.targetWindowUp, targeting.clock = was.mog, was.tab, was.up, was.clock;
    fresh();
end);

return results;
