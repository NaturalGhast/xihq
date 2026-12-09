-- Tests for Tab: everything targetable in front of you, nearest first (enemies, NPCs, doors, ???, chests,
-- players, and a ??? the game doesn't draw when near), enemies only while you fight. The game is a stand-in.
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
-- index: name, spawn flags, render flags, x (yalms from you along a line), status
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
local entity = setmetatable({
    GetName = function (_, i) return E[i] and E[i][1]; end,
    GetSpawnFlags = function (_, i) return E[i] and E[i][2] or 0; end,
    GetRenderFlags0 = function (_, i) return E[i] and E[i][3] or 0; end,
    GetLocalPositionX = function (_, i) return E[i] and E[i][4] or 0; end,
    GetLocalPositionY = function () return 0; end,
    GetLocalPositionZ = function () return 0; end,
    GetHPPercent = function () return 100; end,
    GetStatus = function (_, i) return i == 1 and myStatus or 0; end,
}, { __index = function () return function () return 0; end; end });
local memory = {
    GetEntity = function () return entity; end,
    GetTarget = function ()
        return { GetTargetIndex = function () return current; end, GetIsSubTargetActive = function () return 0; end,
            SetTarget = function (_, i) current = i; end };
    end,
    GetParty = function () return { GetMemberTargetIndex = function (_, k) return k == 0 and 1 or 0; end }; end,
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

test('Tab lists everything targetable, nearest first: NPCs, a ??? not drawn, a door, a chest, players, enemies', function ()
    reset(); myStatus = 0;
    eq(order(targeting.tabList(false)), '7 9 5 8 11 13 6', 'the order');
end);

test('never you, scenery, one the game has hidden (out of its draw range), or past range', function ()
    reset(); myStatus = 0;
    local found = {};
    for _, e in ipairs(targeting.tabList(false)) do found[e.index] = true; end
    eq(found[1], nil, 'you'); eq(found[14], nil, 'scenery'); eq(found[12], nil, 'hidden');
    eq(found[15], nil, 'too far'); eq(found[10], nil, 'a ??? not drawn, far off');
end);

test('Tab steps through them and back with Shift+Tab', function ()
    reset(); myStatus = 0; current = 0;
    eq(targeting.cycle(1), 7, 'the nearest first');
    eq(targeting.cycle(1), 9, 'then the ???');
    eq(targeting.cycle(1), 5, 'then the enemy');
    eq(targeting.cycle(-1), 9, 'Shift+Tab: back');
end);

test('fighting: enemies only, as before', function ()
    reset(); myStatus = 1; current = 5;
    eq(order(targeting.tabList(true)), '5 6', 'enemies');
    eq(targeting.cycle(1), 6, 'the next enemy');
    eq(targeting.cycle(1), 5, 'round again');
    myStatus = 0;
end);

test("the pad's L2 + L1 / R1: enemies only, fighting or not", function ()
    reset(); myStatus = 0; current = 0;
    eq(targeting.cycle(1, true), 5, 'the nearest enemy');
    eq(targeting.cycle(1, true), 6, 'the next enemy');
end);

return results;
