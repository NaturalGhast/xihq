-- Tests for the HUD's Inventory Grid (modules/ui/windows/mainmenu): each bag's dots lit from the front, as many as
-- it holds, wherever the game keeps the items (XIHQ's Sort only orders its window's view).
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

_G.bit = _G.bit or require('bit');
local G = { slots = {}, max = {}, S = {} };
_G.AshitaCore = { GetMemoryManager = function () return {
    GetInventory = function () return {
        GetContainerItem = function (_, bag, i) return (G.slots[bag] or {})[i] and { Id = 17, Count = 1 } or { Id = 0 }; end,
    }; end,
}; end };
package.loaded['imgui'] = {};
package.loaded['modules.ui.theme'] = { C = {} };
package.loaded['modules.ui.widgets'] = {};
package.loaded['modules.ui.game'] = {
    bagSize = function (bag)
        local n = 0;
        for _ in pairs(G.slots[bag] or {}) do n = n + 1; end
        return n, G.max[bag] or 0;
    end,
    bagName = function (bag) return ({ [0] = 'Inventory', [5] = 'Mog Satchel', [8] = 'Mog Wardrobe' })[bag] or ('bag ' .. bag); end,
};
package.loaded['modules.ui.wm'] = { S = G.S };
local mm = require('modules.ui.windows.mainmenu');
local t = 0;
mm.now = function () t = t + 1; return t; end   -- never a cached read

local function lit(b)
    local out = {};
    for slot = 1, b.max do if mm.lit(b, slot) then out[#out + 1] = slot; end end
    return table.concat(out, ',');
end

test('every bag the grid shows lights its first dots, as many as it holds, wherever the items are', function ()
    G.max = { [0] = 80, [5] = 80, [8] = 80 };
    G.slots = { [0] = { [3] = true, [40] = true, [77] = true }, [5] = { [80] = true }, [8] = {} };
    G.S.invgrid_bags = { b5 = true, b8 = true };
    mm.forget();
    local bags = mm.gridBags();
    eq(#bags, 3, 'Inventory, Satchel, Wardrobe');
    eq(lit(bags[1]), '1,2,3', 'Inventory: three, from the front');
    eq(bags[1].n, 3, 'the tooltip\'s count'); eq(mm.bagLine(bags[1]), 'Inventory 3/80', 'its line');
    eq(lit(bags[2]), '1', 'Satchel: the one in slot 80 lights slot 1');
    eq(lit(bags[3]), '', 'an empty Wardrobe: none');
end);

test('a full bag lights every dot', function ()
    G.max = { [0] = 30 };
    G.slots = { [0] = {} };
    for i = 1, 30 do G.slots[0][i] = true; end
    G.S.invgrid_bags = nil;
    mm.forget();
    local b = mm.gridBags()[1];
    eq(b.filled, 30); eq(mm.lit(b, 30), true, 'the last'); eq(mm.lit(b, 31), false, 'past the bag');
end);

return results;
