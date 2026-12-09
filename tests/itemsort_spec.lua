-- Tests for the bag windows' item order and Sort button (modules/ui/itemsort).
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['lib.debug'] = { log = function () end };
_G.bit = _G.bit or require('bit');
local sorter = require('modules.ui.itemsort');

local T = { clock = 0, sent = {}, mog = false, mogBag = nil, look = false, world = true };
sorter.now = function () return T.clock; end
sorter.send = function (id, t) T.sent[#T.sent + 1] = { id = id, t = t }; return true; end
sorter.inMogHouse = function () return T.mog; end
sorter.mogBag = function () return T.mogBag, T.look; end
sorter.inWorld = function () return T.world; end
local function reset()
    T.clock, T.sent, T.mog, T.mogBag, T.look, T.world = 100, {}, false, nil, false, true;
    sorter.reset();
end

local function names(list)
    local out = {};
    for i, it in ipairs(list) do out[i] = it.name; end
    return table.concat(out, ',');
end

local function bag()
    return {
        { bag = 0, index = 1, id = 4112, count = 3, name = 'Potion', res = { Slots = 0 } },
        { bag = 0, index = 2, id = 16465, count = 1, name = 'Bronze Knife', res = { Slots = 1, Level = 1 } },
        { bag = 0, index = 3, id = 640, count = 12, name = 'Copper Ore', res = { Slots = 0 } },
        { bag = 0, index = 4, id = 12345, count = 1, name = 'Aketon', res = { Slots = 32, Level = 75, ItemLevel = 119 } },
        { bag = 0, index = 5, id = 16466, count = 1, name = 'Knife', res = { Slots = 1, Level = 30 } },
    };
end

test('orders: type by id, name, level (item level above level), stack, all leaving the list as it was', function ()
    reset();
    local list = bag();
    eq(names(sorter.apply(list, 'type')), 'Copper Ore,Potion,Aketon,Bronze Knife,Knife', 'type');
    eq(names(sorter.apply(list, 'name')), 'Aketon,Bronze Knife,Copper Ore,Knife,Potion', 'name');
    eq(names(sorter.apply(list, 'level')), 'Aketon,Knife,Bronze Knife,Copper Ore,Potion', 'level');
    eq(names(sorter.apply(list, 'count')), 'Copper Ore,Potion,Aketon,Bronze Knife,Knife', 'stack');
    eq(names(list), 'Potion,Bronze Knife,Copper Ore,Aketon,Knife', 'the list itself untouched');
    eq(names(sorter.apply(list, 'nonsense')), 'Copper Ore,Potion,Aketon,Bronze Knife,Knife', 'unknown: type');
end);

test('newest: what came in after the bag was first read, latest first; the rest by slot, last first', function ()
    reset();
    local list = bag();
    sorter.apply(list, 'type');                    -- read at 100: all already there
    T.clock = 200;
    list[#list + 1] = { bag = 0, index = 6, id = 17, count = 1, name = 'Rock', res = {} };
    sorter.apply(list, 'type');
    T.clock = 210;
    list[#list + 1] = { bag = 0, index = 7, id = 18, count = 1, name = 'Stone', res = {} };
    eq(names(sorter.apply(list, 'newest')), 'Stone,Rock,Knife,Aketon,Copper Ore,Bronze Knife,Potion', 'newest');
end);

test('the order is kept in the settings; a bad or missing one reads as Type', function ()
    reset();
    -- Ashita's settings tables carry methods: only the table's own field counts
    local S = setmetatable({}, { __index = { item_sort = function () end } });
    eq(sorter.order(S), 'type', 'unset');
    local saves = 0;
    sorter.setOrder(S, 'name', function () saves = saves + 1; end);
    eq(sorter.order(S), 'name', 'kept');
    eq(saves, 1, 'saved');
    sorter.setOrder(S, 'name', function () saves = saves + 1; end);
    eq(saves, 1, 'same again: not saved again');
    sorter.setOrder(S, 'bogus', function () saves = saves + 1; end);
    eq(sorter.order(S), 'name', 'a bad key is ignored');
    S.item_sort = 'bogus';
    eq(sorter.order(S), 'type', 'a bad stored key reads as Type');
    eq(sorter.order(nil), 'type', 'no settings');
end);

test('Sort: one 0x03A with the bag at 0x04; nothing more until the cooldown is up', function ()
    reset();
    eq(sorter.sort(0), true, 'sent');
    eq(#T.sent, 1, 'one packet');
    eq(T.sent[1].id, 0x3A, 'item stack');
    eq(table.concat(T.sent[1].t, ','), '58,4,0,0,0,0,0,0', 'header, the Inventory');
    local ok, why = sorter.sort(5);
    eq(ok, false, 'held back'); eq(why, 'Wait a moment.', 'said');
    T.clock = T.clock + sorter.COOLDOWN - 0.1;
    eq(sorter.sort(5), false, 'still held');
    T.clock = T.clock + 0.2;
    eq(sorter.sort(5), true, 'after the cooldown');
    eq(T.sent[2].t[5], 5, 'the Satchel');
    eq(#T.sent, 2, 'two in all');
    -- never as fast as the server's lightluggage check (4 inside a second)
    reset();
    for i = 1, 40 do T.clock = 100 + i * 0.05; sorter.sort(0); end
    eq(#T.sent, 1, 'two seconds of clicks: one packet');
end);

test('Sort: the Mog House bags only there or with a moogle\'s bag open; not Temporary, look-only or out of the world', function ()
    reset();
    for _, b in ipairs({ 0, 5, 6, 7, 8, 10, 16 }) do eq(sorter.canSort(b), true, 'bag ' .. b); end
    local ok, why = sorter.canSort(1);
    eq(ok, false, 'Mog Safe outside'); eq(why, 'Only in your Mog House.');
    T.mog = true;
    eq(sorter.canSort(1), true, 'Mog Safe at home');
    eq(sorter.canSort(2), true, 'Storage at home');
    T.mog = false;
    T.mogBag = 9;
    eq(sorter.canSort(9), true, 'Mog Safe 2 from a moogle');
    eq(sorter.canSort(1), false, 'not another of them');
    T.look = true;
    ok, why = sorter.canSort(9);
    eq(ok, false, 'look only'); eq(why, 'Look only.');
    eq(sorter.canSort(3), false, 'Temporary');
    T.world = false;
    eq(sorter.canSort(0), false, 'not in the world');
    eq(sorter.sort(0), false, 'nothing sent');
    eq(#T.sent, 0, 'no packets');
end);

-- ---------------------------------------------------------------- auto-stack

local A = { bags = {}, busy = {}, said = {} };
sorter.items_of = function (b) return A.bags[b] or {}; end
sorter.engaged = function () return A.busy.engaged == true; end
sorter.zoning = function () return A.busy.zoning == true; end
sorter.gameBusy = function () return A.busy.menu == true; end
sorter.trading = function () return A.busy.trade == true; end
sorter.windowOpen = function (id) return A.busy[id] == true; end
sorter.say = function (t) A.said[#A.said + 1] = t; end
local ore = { StackSize = 12 };
local function arrive()
    A.bags = { [0] = {
        { bag = 0, index = 1, id = 640, count = 5, name = 'Copper Ore', res = ore },
        { bag = 0, index = 2, id = 16465, count = 1, name = 'Bronze Knife', res = { StackSize = 1 } },
        { bag = 0, index = 3, id = 640, count = 4, name = 'Copper Ore', res = ore },
    } };
end
local function run(from, to)   -- ticks every half second
    for t = from, to, 0.5 do T.clock = t; sorter.tick(A.S); end
end
local function resetA()
    reset();
    A.bags, A.busy, A.said, A.S = {}, {}, {}, { auto_stack = true };
end

test('auto-stack: part stacks of one item merged once the bag has stayed so; one packet; off: nothing', function ()
    resetA();
    eq(sorter.partials({ { id = 1, count = 12, res = ore }, { id = 1, count = 3, res = ore } }), '', 'a full stack and one part');
    eq(sorter.partials({ { id = 1, count = 3, res = ore, flags = 5 }, { id = 1, count = 3, res = ore } }), '', 'one locked');
    arrive();
    run(100, 103);
    eq(#T.sent, 0, 'not yet: the bag only just changed');
    run(103.5, 106);
    eq(#T.sent, 1, 'merged');
    eq(T.sent[1].t[5], 0, 'the Inventory');
    -- the server merged them: nothing more
    A.bags[0][1].count, A.bags[0][3] = 9, nil;
    run(106.5, 130);
    eq(#T.sent, 1, 'once');
    -- off: never
    resetA();
    A.S.auto_stack = false;
    arrive();
    run(100, 130);
    eq(#T.sent, 0, 'off');
end);

test('auto-stack: never while fighting, zoning, in a menu, a trade or a shop; counted again after', function ()
    for _, k in ipairs({ 'engaged', 'zoning', 'menu', 'trade', 'shop', 'ptrade', 'synth', 'mogstore' }) do
        resetA();
        arrive();
        A.busy[k] = true;
        run(100, 120);
        eq(#T.sent, 0, k);
        A.busy[k] = nil;
        run(120.5, 123);
        eq(#T.sent, 0, k .. ': waits again once it is over');
        run(123.5, 126);
        eq(#T.sent, 1, k .. ': then merges');
    end
end);

test('auto-stack: stacks the server leaves as they were are not tried again; others still are; on again: tried again', function ()
    resetA();
    arrive();
    run(100, 130);
    eq(#T.sent, 1, 'one try for those, no more');
    eq(#A.said, 0, 'nothing said');
    local items = sorter.items(A.S);
    eq(items[#items].note, 'On', 'still on');
    -- other part stacks, in the Satchel: merged
    A.bags[5] = { { bag = 5, index = 1, id = 4112, count = 2, res = ore }, { bag = 5, index = 4, id = 4112, count = 3, res = ore } };
    run(130.5, 136);
    eq(#T.sent, 2, 'the Satchel merged'); eq(T.sent[2].t[5], 5);
    -- those changed: tried again
    A.bags[5] = {};
    A.bags[0][3].count = 3;
    run(136.5, 142);
    eq(#T.sent, 3, 'changed: tried again'); eq(T.sent[3].t[5], 0);
    run(142.5, 160);
    eq(#T.sent, 3, 'and left');
    sorter.setAuto(A.S, true);
    run(160.5, 166);
    eq(#T.sent, 4, 'turned on again: tried again');
end);

-- an item moved from the Inventory into the Mog Case (7); it shows there `lag` seconds later
local function moveIn(case, moved, lag)
    A.bags[7] = case;
    sorter.moved(moved, 7);
    local t0 = T.clock;
    return function (t)
        if t >= t0 + (lag or 0.3) and not moved.landed then
            moved.landed = true;
            table.insert(A.bags[7], { bag = 7, index = 9, id = moved.id, count = moved.count, res = moved.res });
        end
    end
end
local function runWith(f, from, to)   -- ticks every quarter second
    for t = from, to, 0.25 do T.clock = t; f(t); sorter.tick(A.S); end
end

test('auto-stack: a move into a bag holding a part stack of it is merged at once; none there or off: nothing', function ()
    -- on, a part stack of it there: merged as soon as it shows, well before the usual wait
    resetA();
    local land = moveIn({ { bag = 7, index = 1, id = 640, count = 5, res = ore } }, { bag = 0, index = 3, id = 640, count = 4, res = ore });
    runWith(land, 100, 101.5);
    eq(#T.sent, 1, 'merged at once'); eq(T.sent[1].id, 0x3A); eq(T.sent[1].t[5], 7, 'the Mog Case');
    A.bags[7] = { { bag = 7, index = 1, id = 640, count = 9, res = ore } };   -- the server merged them
    runWith(function () end, 101.75, 130);
    eq(#T.sent, 1, 'once');
    -- on, none of it there: nothing
    resetA();
    land = moveIn({ { bag = 7, index = 1, id = 4112, count = 5, res = ore } }, { bag = 0, index = 3, id = 640, count = 4, res = ore });
    runWith(land, 100, 130);
    eq(#T.sent, 0, 'nothing to merge with');
    -- a full stack moved in, or one that doesn't stack: nothing
    resetA();
    land = moveIn({ { bag = 7, index = 1, id = 640, count = 5, res = ore } }, { bag = 0, index = 3, id = 640, count = 12, res = ore });
    runWith(land, 100, 130);
    eq(#T.sent, 0, 'a full stack');
    resetA();
    local one = { StackSize = 1 };
    land = moveIn({ { bag = 7, index = 1, id = 16465, count = 1, res = one } }, { bag = 0, index = 2, id = 16465, count = 1, res = one });
    runWith(land, 100, 130);
    eq(#T.sent, 0, "doesn't stack");
    -- off: nothing
    resetA();
    A.S.auto_stack = false;
    land = moveIn({ { bag = 7, index = 1, id = 640, count = 5, res = ore } }, { bag = 0, index = 3, id = 640, count = 4, res = ore });
    runWith(land, 100, 130);
    eq(#T.sent, 0, 'off');
    -- made in the Moogle's storage window (open): merged all the same
    resetA();
    A.busy.mogstore = true;
    land = moveIn({ { bag = 7, index = 1, id = 640, count = 5, res = ore } }, { bag = 0, index = 3, id = 640, count = 4, res = ore });
    runWith(land, 100, 101.5);
    eq(#T.sent, 1, 'with the storage window open');
    -- trading: waits (the usual way after)
    resetA();
    A.busy.trade = true;
    land = moveIn({ { bag = 7, index = 1, id = 640, count = 5, res = ore } }, { bag = 0, index = 3, id = 640, count = 4, res = ore });
    runWith(land, 100, 110);
    eq(#T.sent, 0, 'not while trading');
end);

test("auto-stack: a Split's two stacks are left apart until they change", function ()
    resetA();
    A.bags[0] = { { bag = 0, index = 1, id = 640, count = 9, res = ore } };
    local it = A.bags[0][1];
    sorter.moved(it, 0);   -- Split 4 off
    T.clock = 100.3;
    A.bags[0] = { { bag = 0, index = 1, id = 640, count = 5, res = ore }, { bag = 0, index = 2, id = 640, count = 4, res = ore } };
    run(100.5, 130);
    eq(#T.sent, 0, 'left apart');
    A.bags[0][2].count = 6;   -- more came in
    run(130.5, 136);
    eq(#T.sent, 1, 'changed: merged as usual');
end);

test('auto-stack: a manual Sort holds it back for the cooldown; one bag at a time', function ()
    resetA();
    arrive();
    A.bags[5] = { { bag = 5, index = 1, id = 640, count = 2, res = ore }, { bag = 5, index = 9, id = 640, count = 2, res = ore } };
    T.clock = 99;
    sorter.sort(6);
    run(100, 104.5);
    eq(#T.sent, 2, 'the manual one, then one bag');
    eq(T.sent[2].t[5], 0, 'the Inventory first');
    A.bags[0][1].count, A.bags[0][3] = 9, nil;   -- merged
    run(105, 112);
    eq(#T.sent, 3, 'then the Satchel');
    eq(T.sent[3].t[5], 5, 'the Satchel');
end);

test('a window keeps its own order once it has one; the others keep the one for all', function ()
    reset();
    local S = {};
    sorter.setOrder(S, 'count', nil);
    eq(sorter.order(S, 'inventory'), 'count', 'none of its own: the one for all');
    sorter.setOrder(S, 'name', nil, 'inventory');
    eq(sorter.order(S, 'inventory'), 'name', 'its own');
    eq(sorter.order(S, 'mogstore'), 'count', 'another window');
    eq(sorter.order(S), 'count', 'the one for all, untouched');
    sorter.byColumn(S, 'name', nil, 'inventory');
    eq(sorter.desc(S, 'inventory'), true, 'the same header again: turned round');
    eq(sorter.desc(S, 'mogstore'), false, 'not the others');
    sorter.byColumn(S, 'level', nil, 'mogstore');
    eq(sorter.order(S, 'mogstore'), 'level', 'a header picks the window\'s own');
    eq(sorter.down('level', false), true, 'level starts high');
    eq(sorter.down('name', true), true, 'Z-A');
    eq(names(sorter.apply(bag(), 'name', true)), 'Potion,Knife,Copper Ore,Bronze Knife,Aketon', 'turned round');
end);

return results;
