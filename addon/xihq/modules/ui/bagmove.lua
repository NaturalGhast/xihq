--[[
* XIHQ - moving items between bags from the Inventory window: its right-click "Move to", and items dragged onto a
* bag's tab. The move is the game's own (0x029, as the Moogle's bag window sends it: modules/ui/moogle), only
* where the game itself moves items:
*   - in and out of the Inventory: no bag to another bag straight;
*   - Satchel, Sack, Case and the Wardrobes anywhere; Mog Safe, Safe 2, Storage and Locker in your Mog House
*     (or while a moogle has that bag open);
*   - the Wardrobes take gear only; nothing goes into, or comes out of, Temporary;
*   - not what you wear or what is locked (bazaar, a trade), not into a full bag.
* One move per action, and none within GAP of the last.
--]]

local M = {};

M.INV = 0;
M.GAP = 0.5;     -- seconds between two moves
M.TEMP = 3;
M.MOG = { [1] = true, [2] = true, [4] = true, [9] = true };
M.WARDROBE = { [8] = true, [10] = true, [11] = true, [12] = true, [13] = true, [14] = true, [15] = true, [16] = true };
-- The bags in the order the game lists them.
M.ORDER = { 0, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16, 1, 9, 2, 4 };

-- Seams (tests set these).
M.now = function () return os.clock(); end
M.game = function () return require('modules.ui.game'); end
M.inWorld = function () return M.game().me() ~= nil; end
M.inMogHouse = function ()
    local ok, z = pcall(require, 'modules.ui.zoning');
    return ok and z.mog == true;
end
M.zoning = function ()
    local ok, z = pcall(require, 'modules.ui.zoning');
    return ok and (z.state == 'out' or z.state == 'loading');
end
M.mogBag = function ()
    local ok, m = pcall(require, 'modules.ui.moogle');
    if not ok then return nil, false; end
    return m.bag, m.lookOnly == true;
end
M.trading = function ()
    local ok, p = pcall(require, 'modules.ui.ptrade');
    return ok and p.state ~= nil;
end
M.worn = function () return M.game().equippedSet(); end
M.send = function (it, to, n) return require('modules.ui.moogle').move(it, to, n); end

M.last = -1e9;

---Whether a Mog House bag can be reached now.
local function reach(bag)
    if not M.MOG[bag] then return true; end
    local open, look = M.mogBag();
    if open == bag then return not look, 'Look only.'; end
    return M.inMogHouse(), 'Only in your Mog House.';
end

---Whether it can go to bag `to` now: true, or false with why and a short word for a menu row.
function M.can(it, to)
    if not it or it.bag == to then return false, 'Already there.', 'here'; end
    if not M.inWorld() then return false, 'Not in the world.', 'not now'; end
    if M.zoning() then return false, 'Not now.', 'not now'; end
    if M.trading() then return false, 'Not while trading.', 'trading'; end
    if it.bag == M.TEMP or to == M.TEMP then return false, 'Can\'t be moved.', 'no'; end
    if it.bag ~= M.INV and to ~= M.INV then return false, 'Through the Inventory.', 'via Inventory'; end
    local worn = M.worn();
    if worn and worn[it.bag * 1000 + it.index] then return false, 'Take it off first.', 'worn'; end
    if (it.flags or 0) ~= 0 then return false, 'Can\'t be moved now.', 'locked'; end
    for _, bag in ipairs({ it.bag, to }) do
        local ok, why = reach(bag);
        if not ok then return false, why, why == 'Look only.' and 'look only' or 'Mog House only'; end
    end
    if M.WARDROBE[to] and (not it.res or (it.res.Slots or 0) == 0) then return false, 'Gear only.', 'gear only'; end
    local n, max = M.game().bagSize(to);
    if max == 0 then return false, 'Not yours.', 'none'; end
    if n >= max then return false, M.game().bagName(to) .. ' is full.', 'full'; end
    return true;
end

---Every bag it might go to: { { bag, name, n, max, ok, why, short } } in the game's order; bags you don't have,
---Temporary, and (for an item outside the Inventory) the bags it would have to go through the Inventory for left out.
function M.targets(it)
    local out = {};
    for _, bag in ipairs(M.ORDER) do
        if bag ~= it.bag and bag ~= M.TEMP then
            local n, max = M.game().bagSize(bag);
            if max > 0 then
                local ok, why, short = M.can(it, bag);
                if not (it.bag ~= M.INV and bag ~= M.INV) then
                    out[#out + 1] = { bag = bag, name = M.game().bagName(bag), n = n, max = max, ok = ok, why = why, short = short };
                end
            end
        end
    end
    return out;
end

---Moves n of it (all when nil) to bag `to`: one packet. True when sent; else false and why.
function M.move(it, to, n)
    local ok, why = M.can(it, to);
    if not ok then return false, why; end
    n = math.floor(tonumber(n) or it.count or 1);
    if n < 1 or n > (it.count or 1) then return false, 'Not that many.'; end
    local t = M.now();
    if t - M.last < M.GAP then return false, 'Wait a moment.'; end
    M.last = t;
    if not M.send(it, to, n) then return false, 'Not sent.'; end
    return true;
end

---Where a drag came from, for a move: the item now there (nil when it isn't an item from a bag, or it moved).
function M.dragged(d)
    if not d or d.kind ~= 'item' then return nil; end
    local from = (d.gear and not d.gear.fromSlot and d.gear) or d.store;
    if not from or from.bag == nil or from.index == nil then return nil; end
    for _, it in ipairs(M.game().bagItems(from.bag)) do
        if it.index == from.index then return it; end
    end
    return nil;
end

function M.reset() M.last = -1e9; end

return M;
