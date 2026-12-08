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

return results;
