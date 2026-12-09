-- Tests for moving items between bags (modules/ui/bagmove): where the game lets them go, and one packet a move.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

local move = require('modules.ui.bagmove');
local G;
local NAMES = { [0] = 'Inventory', [1] = 'Mog Safe', [2] = 'Storage', [3] = 'Temporary', [4] = 'Mog Locker',
    [5] = 'Mog Satchel', [6] = 'Mog Sack', [7] = 'Mog Case', [8] = 'Mog Wardrobe', [9] = 'Mog Safe 2', [10] = 'Mog Wardrobe 2' };
local fakeGame = {
    me = function () return G.world and {} or nil; end,
    bagSize = function (b) return G.n[b] or 0, G.max[b] or 0; end,
    bagName = function (b) return NAMES[b] or ('bag ' .. b); end,
    equippedSet = function () return G.worn; end,
    bagItems = function (b) return G.items[b] or {}; end,
};
move.game = function () return fakeGame; end
move.now = function () return G.clock; end
move.inMogHouse = function () return G.mog; end
move.zoning = function () return false; end
move.mogBag = function () return G.mogBag, G.look; end
move.trading = function () return G.trading; end
move.send = function (it, to, n) G.sent[#G.sent + 1] = { it = it, to = to, n = n }; return true; end

local ore = { bag = 0, index = 4, id = 640, count = 12, name = 'Copper Ore', flags = 0, res = { Slots = 0 } };
local knife = { bag = 0, index = 5, id = 16465, count = 1, name = 'Bronze Knife', flags = 0, res = { Slots = 1 } };
local function reset()
    G = { world = true, mog = false, mogBag = nil, look = false, trading = false, clock = 100, sent = {}, worn = {},
        n = { [0] = 10, [1] = 5, [2] = 0, [3] = 0, [4] = 0, [5] = 3, [6] = 0, [7] = 0, [8] = 0, [9] = 0, [10] = 0 },
        max = { [0] = 80, [1] = 80, [2] = 80, [3] = 30, [4] = 0, [5] = 80, [6] = 80, [7] = 80, [8] = 80, [9] = 0, [10] = 80 },
        items = { [0] = { ore, knife } } };
    move.reset();
end

test('Satchel, Sack, Case anywhere; the Wardrobes gear only; the Mog House bags only there', function ()
    reset();
    eq(move.can(ore, 5), true, 'Satchel');
    eq(move.can(ore, 7), true, 'Case');
    local ok, why = move.can(ore, 8);
    eq(ok, false, 'ore into a Wardrobe'); eq(why, 'Gear only.');
    eq(move.can(knife, 10), true, 'a knife into Wardrobe 2');
    ok, why = move.can(ore, 1);
    eq(ok, false, 'Mog Safe away from home'); eq(why, 'Only in your Mog House.');
    G.mog = true;
    eq(move.can(ore, 1), true, 'at home');
    eq(move.can(ore, 2), true, 'Storage at home');
    G.mog, G.mogBag = false, 1;
    eq(move.can(ore, 1), true, 'a moogle has the Safe open');
    G.look = true;
    eq(move.can(ore, 1), false, 'look only');
end);

test('bag to bag straight; never Temporary, worn, locked, full, trading or out of the world', function ()
    reset();
    local sat = { bag = 5, index = 1, id = 640, count = 3, name = 'Copper Ore', flags = 0, res = {} };
    local ok, why = move.can(sat, 6);
    eq(ok, true, 'Satchel to Sack, straight');
    eq(move.can(sat, 7), true, 'Satchel to Case');
    eq(move.can(sat, 0), true, 'Satchel to Inventory');
    ok, why = move.can(sat, 8);
    eq(ok, false, 'ore from the Satchel into a Wardrobe'); eq(why, 'Gear only.');
    eq(move.can(sat, 1), false, 'Satchel to Mog Safe away from home');
    eq(move.move(sat, 7, 2), true, 'sent');
    eq(G.sent[#G.sent].to, 7, 'to the Case'); eq(G.sent[#G.sent].n, 2, 'two of three');
    move.reset();
    eq(move.can(ore, 3), false, 'into Temporary');
    eq(move.can({ bag = 3, index = 1, count = 1, flags = 0 }, 0), false, 'out of Temporary');
    G.worn = { [5] = 0 };
    ok, why = move.can(knife, 10);
    eq(ok, false, 'worn'); eq(why, 'Take it off first.');
    G.worn = {};
    eq(move.can({ bag = 0, index = 7, count = 1, flags = 19, res = {} }, 5), false, 'in the bazaar');
    G.n[5] = 80;
    ok, why = move.can(ore, 5);
    eq(ok, false, 'full'); eq(why, 'Mog Satchel is full.');
    G.n[5] = 3;
    G.trading = true;
    eq(move.can(ore, 5), false, 'trading');
    G.trading, G.world = false, false;
    eq(move.can(ore, 5), false, 'not in the world');
    eq(move.can(ore, 0), false, 'its own bag');
end);

test('a move: one packet with the count asked; none too many; none within the gap', function ()
    reset();
    eq(move.move(ore, 5, 5), true, 'sent');
    eq(#G.sent, 1); eq(G.sent[1].to, 5); eq(G.sent[1].n, 5, 'five of twelve');
    local ok, why = move.move(knife, 10);
    eq(ok, false, 'straight after'); eq(why, 'Wait a moment.');
    G.clock = G.clock + move.GAP;
    eq(move.move(knife, 10), true, 'after the gap');
    eq(G.sent[2].n, 1, 'all of it');
    G.clock = G.clock + move.GAP;
    eq(move.move(ore, 5, 13), false, 'more than the stack');
    eq(move.move(ore, 5, 0), false, 'none');
    eq(#G.sent, 2, 'two in all');
    G.clock = G.clock + move.GAP;
    eq(move.move(ore, 1), false, 'refused: Mog Safe away from home');
    eq(#G.sent, 2, 'nothing sent');
end);

test('Move to lists your bags in order, greyed where it can\'t go; from any bag, every other bag', function ()
    reset();
    local t = move.targets(ore);
    local names = {};
    for _, x in ipairs(t) do names[#names + 1] = x.name .. (x.ok and '' or ('(' .. x.short .. ')')); end
    eq(table.concat(names, ','), 'Mog Satchel,Mog Sack,Mog Case,Mog Wardrobe(gear only),Mog Wardrobe 2(gear only),Mog Safe(Mog House only),Storage(Mog House only)',
        'no Locker or Safe 2 (none), no Temporary');
    local sat = { bag = 5, index = 1, id = 640, count = 3, name = 'Copper Ore', flags = 0, res = {} };
    t = move.targets(sat);
    names = {};
    for _, x in ipairs(t) do names[#names + 1] = x.name .. (x.ok and '' or ('(' .. x.short .. ')')); end
    eq(table.concat(names, ','), 'Inventory,Mog Sack,Mog Case,Mog Wardrobe(gear only),Mog Wardrobe 2(gear only),Mog Safe(Mog House only),Storage(Mog House only)',
        'from the Satchel: every other bag');
end);

test('a drag from the grid or a moogle\'s bag window names the item there now; worn gear off a slot doesn\'t', function ()
    reset();
    eq(move.dragged({ kind = 'item', gear = { bag = 0, index = 4 } }), ore, 'from the grid');
    G.items[1] = { { bag = 1, index = 2, id = 1, name = 'x' } };
    eq(move.dragged({ kind = 'item', store = { bag = 1, index = 2 } }).name, 'x', 'from a moogle\'s window');
    eq(move.dragged({ kind = 'item', gear = { bag = 0, index = 5, worn = 0, fromSlot = true } }), nil, 'off a gear slot');
    eq(move.dragged({ kind = 'item', gear = { bag = 0, index = 9 } }), nil, 'gone');
    eq(move.dragged({ kind = 'action' }), nil, 'not an item');
end);

test('Split: some of a stack into a new stack in its own bag; one packet; a free slot needed', function ()
    reset();
    eq(move.canSplit(ore), true, 'twelve ore');
    eq(move.canSplit(knife), false, 'one knife: not a stack');
    eq(move.split(ore, 5), true, 'sent');
    eq(#G.sent, 1); eq(G.sent[1].to, 0, 'to its own bag'); eq(G.sent[1].n, 5, 'five');
    G.clock = G.clock + move.GAP;
    eq(move.split(ore, 12), false, 'all of it: not a split');
    eq(move.split(ore, 0), false, 'none');
    G.n[0] = 80;
    local ok, why = move.canSplit(ore);
    eq(ok, false, 'a full Inventory'); eq(why, 'Inventory is full.');
    G.n[0] = 10;
    ok, why = move.canSplit({ bag = 1, index = 1, count = 4, flags = 0, res = {} });
    eq(ok, false, 'in the Mog Safe away from home'); eq(why, 'Only in your Mog House.');
    eq(move.canSplit({ bag = 0, index = 7, count = 4, flags = 19, res = {} }), false, 'in the bazaar');
    eq(move.canSplit({ bag = 3, index = 1, count = 4, flags = 0, res = {} }), false, 'in Temporary');
    G.trading = true;
    eq(move.canSplit(ore), false, 'trading');
    eq(#G.sent, 1, 'nothing more sent');
end);

return results;
