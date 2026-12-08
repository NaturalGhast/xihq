-- Tests for the Moogle's bag window (modules/ui/windows/mogstore): what a drag let go over each side moves.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

local G;
package.loaded['imgui'] = {};
package.loaded['modules.ui.theme'] = { C = {} };
package.loaded['modules.ui.gfx'] = { item = function () return nil; end };
package.loaded['modules.ui.widgets'] = {};
package.loaded['modules.ui.windows.itemtip'] = {};
package.loaded['modules.ui.game'] = {
    bagItems = function (bag) return G.bags[bag] or {}; end,
    bagSize = function (bag) return #(G.bags[bag] or {}), G.max[bag] or 0; end,
    bagName = function (bag) return bag == 1 and 'Mog Safe' or ('bag ' .. bag); end,
};
package.loaded['modules.ui.moogle'] = {
    now = function () return 1; end,
    move = function (it, to) G.moved[#G.moved + 1] = { it = it, to = to }; return true; end,
};
local moogle = package.loaded['modules.ui.moogle'];
local ms = require('modules.ui.windows.mogstore');

local function reset()
    G = { moved = {},
        bags = { [0] = { { index = 3, id = 17, name = 'Rock', count = 2, bag = 0, flags = 0 } },
                 [1] = { { index = 5, id = 18, name = 'Stone', count = 1, bag = 1, flags = 0 } } },
        max = { [0] = 30, [1] = 80 } };
    moogle.lookOnly = false; moogle.note = nil;
end
local inv = function (index, worn) return { kind = 'item', id = 17, gear = { bag = 0, index = index, worn = worn } }; end
local safe = function (index) return { kind = 'item', id = 18, store = { bag = 1, index = index } }; end

test('an Inventory stack let go over the bag side is stored', function ()
    reset();
    eq(ms.drop(inv(3), 1), true, 'taken');
    eq(#G.moved, 1, 'moved'); eq(G.moved[1].it.name, 'Rock', 'which'); eq(G.moved[1].to, 1, 'to the Safe');
end);

test('a bag stack let go over the Inventory side is retrieved', function ()
    reset();
    eq(ms.drop(safe(5), 0), true, 'taken');
    eq(G.moved[1].it.name, 'Stone', 'which'); eq(G.moved[1].to, 0, 'to the Inventory');
end);

test('a drag back onto its own side, or worn gear off a gear slot, is not taken', function ()
    reset();
    eq(ms.drop(inv(3), 0), false, 'Inventory onto Inventory');
    eq(ms.drop(safe(5), 1), false, 'Safe onto Safe');
    eq(ms.drop({ kind = 'item', gear = { bag = 0, index = 3, worn = 4, fromSlot = true } }, 1), false, 'gear slot');
    eq(ms.drop({ kind = 'action' }, 1), false, 'not an item');
    eq(#G.moved, 0, 'nothing moved');
end);

test('worn gear, a full bag and a gone item are refused with a note', function ()
    reset();
    ms.drop(inv(3, 5), 1);
    eq(#G.moved, 0, 'worn'); eq(moogle.note.text, 'Take it off first.', 'said');
    G.max[1] = 1;
    ms.drop(inv(3), 1);
    eq(#G.moved, 0, 'full'); eq(moogle.note.text, 'Mog Safe is full.', 'said');
    eq(ms.drop(inv(9), 1), true, 'taken'); eq(moogle.note.text, 'That item moved.', 'said');
end);

return results;
