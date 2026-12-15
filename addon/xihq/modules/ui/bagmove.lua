--[[
* XIHQ - moving items between bags from the Inventory window: its right-click "Move to", and items dragged onto a
* bag's tab. The move is the game's own (0x029, as the Moogle's bag window sends it: modules/ui/moogle), only
* where the server moves items:
*   - any bag to any other, straight (the server takes Sack to Case in one move, no stop in the Inventory);
*   - Satchel, Sack, Case and the Wardrobes anywhere; Mog Safe, Safe 2, Storage and Locker in your Mog House
*     (or while a moogle has that bag open);
*   - the Wardrobes take gear only; nothing goes into, or comes out of, Temporary;
*   - not what you wear or what is locked (bazaar, a trade), not into a full bag.
* Split: some of a stack into a new stack in the same bag (the same packet, its own bag as the target: the server
* splits whenever fewer than all are sent). It needs a free slot in that bag.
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

---The item now in it's slot, when it is still the same item (its id): that entry as the bag has it now, else nil
---and why. Every action re-reads the slot this way: a snapshot from when a menu or dialog opened may be stale
---(the item used up, sorted or stacked away, and the slot refilled by another).
function M.live(it)
    if not it or it.bag == nil or it.index == nil or it.id == nil then return nil, 'No item.'; end
    for _, x in ipairs(M.game().bagItems(it.bag) or {}) do
        if x.index == it.index then
            if x.id == it.id then return x; end
            break;
        end
    end
    return nil, 'It moved.';
end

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
    local now, gone = M.live(it);
    if not now then return false, gone, 'moved'; end
    it = now;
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

---Every bag it might go to: { { bag, name, n, max, ok, why, short } } in the game's order; bags you don't have
---and Temporary left out.
function M.targets(it)
    local out = {};
    for _, bag in ipairs(M.ORDER) do
        if bag ~= it.bag and bag ~= M.TEMP then
            local n, max = M.game().bagSize(bag);
            if max > 0 then
                local ok, why, short = M.can(it, bag);
                out[#out + 1] = { bag = bag, name = M.game().bagName(bag), n = n, max = max, ok = ok, why = why, short = short };
            end
        end
    end
    return out;
end

---Moves n of it (all when nil) to bag `to`: one packet. True when sent; else false and why.
function M.move(it, to, n)
    local ok, why = M.can(it, to);
    if not ok then return false, why; end
    it = M.live(it);   -- (as the slot holds it now: all of it is what is there now)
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

---Whether it can be split now (some of the stack into a new stack in its own bag): true, or false and why.
function M.canSplit(it)
    if not it or (it.count or 1) < 2 then return false, 'Not a stack.'; end
    if not M.inWorld() then return false, 'Not in the world.'; end
    if M.zoning() then return false, 'Not now.'; end
    if M.trading() then return false, 'Not while trading.'; end
    if it.bag == M.TEMP then return false, "Can't be split."; end
    local now, gone = M.live(it);
    if not now then return false, gone; end
    it = now;
    if (it.count or 1) < 2 then return false, 'Not a stack.'; end
    if (it.flags or 0) ~= 0 then return false, "Can't be split now."; end
    local ok, why = reach(it.bag);
    if not ok then return false, why; end
    local n, max = M.game().bagSize(it.bag);
    if n >= max then return false, M.game().bagName(it.bag) .. ' is full.'; end
    return true;
end

---Splits n off it (1 .. its count - 1) into a new stack in its bag: one packet. True when sent; else false and why.
function M.split(it, n)
    local ok, why = M.canSplit(it);
    if not ok then return false, why; end
    it = M.live(it);
    n = math.floor(tonumber(n) or 0);
    if n < 1 or n >= (it.count or 1) then return false, 'Not that many.'; end
    local t = M.now();
    if t - M.last < M.GAP then return false, 'Wait a moment.'; end
    M.last = t;
    if not M.send(it, it.bag, n) then return false, 'Not sent.'; end
    return true;
end

function M.reset() M.last = -1e9; end

return M;
