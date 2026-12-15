--[[
* XIHQ - dropping an item from the Inventory window's right-click "Drop...". The game's own drop packet (0x028,
* what its Items menu sends: count u32 +4, bag +8, slot +9); the server removes the item and says so in the chat.
* The game doesn't stop a drop for Rare or Ex (those only bar trading and selling), so neither does this. It
* refuses what the game does: what you wear, what is locked (bazaar, a trade), and anything while trading or
* zoning. A stack asks how many (modules/ui/windows/movecount, its Drop mode), a single item asks to confirm.
* The server drops the whole slot whatever count the packet has (measured on XI Forever), so part of a stack is
* split off into a free slot first, seen in the bag, and that slot dropped (start, then poll each frame).
* One drop per action, and none within GAP of the last. Only from the Inventory and Temporary, as the game's own.
* The slot is read again at the moment of the drop: it must still hold the same item, as many as asked about (a
* dialog left open while the item is used up, sorted or stacked away and the slot refilled must never drop the new
* one).
--]]

local M = {};

M.GAP = 0.5;     -- seconds between two drops

-- Seams (tests set these).
M.now = function () return os.clock(); end
M.game = function () return require('modules.ui.game'); end
M.inWorld = function () return M.game().me() ~= nil; end
M.zoning = function ()
    local ok, z = pcall(require, 'modules.ui.zoning');
    return ok and (z.state == 'out' or z.state == 'loading');
end
M.trading = function ()
    local ok, p = pcall(require, 'modules.ui.ptrade');
    return ok and p.state ~= nil;
end
M.worn = function () return M.game().equippedSet(); end
M.items = function (bag) return M.game().bagItems(bag); end
M.send = function (it, n)
    local pkt = require('modules.ui.pkt');
    local t = pkt.new(0x28, 12);
    pkt.u32(t, 4, n);
    pkt.u8(t, 8, it.bag);
    pkt.u8(t, 9, it.index);
    return pkt.send(0x28, t, ('drop %s x%d, bag %d slot %d'):format(it.name or '?', n, it.bag, it.index));
end

M.last = -1e9;
M.BAGS = { [0] = true, [3] = true };   -- Inventory, Temporary: where the game drops from

---The item now in it's slot when it is still the same item: that entry, else nil and why.
function M.live(it)
    if not it or it.bag == nil or it.index == nil or it.id == nil then return nil, 'No item.'; end
    for _, x in ipairs(M.items(it.bag) or {}) do
        if x.index == it.index then
            if x.id == it.id then return x; end
            break;
        end
    end
    return nil, 'It moved.';
end

---Whether it can be dropped now: true, or false with why.
function M.can(it)
    if not it or not it.bag or not it.index then return false, 'No item.'; end
    if not M.inWorld() then return false, 'Not in the world.'; end
    if M.zoning() then return false, 'Not now.'; end
    if M.trading() then return false, 'Not while trading.'; end
    if not M.BAGS[it.bag] then return false, 'Only from the Inventory.'; end
    local now, gone = M.live(it);
    if not now then return false, gone; end
    local worn = M.worn();
    if worn and worn[now.bag * 1000 + now.index] then return false, 'Take it off first.'; end
    if (now.flags or 0) ~= 0 then return false, 'Can\'t be dropped now.'; end
    return true;
end

---Drops n of it (all when nil): one packet. True when sent; else false and why.
function M.drop(it, n)
    local ok, why = M.can(it);
    if not ok then return false, why; end
    local now = M.live(it);
    -- the server drops the whole slot: it must hold just what was asked about, no more (a stack merged in)
    if (now.count or 1) ~= (it.count or 1) then return false, 'It changed.'; end
    n = math.floor(tonumber(n) or now.count or 1);
    if n < 1 or n > (now.count or 1) then return false, 'Not that many.'; end
    local t = M.now();
    if t - M.last < M.GAP then return false, 'Wait a moment.'; end
    M.last = t;
    if not M.send(now, n) then return false, 'Not sent.'; end
    return true;
end

-- Part of a stack: the server drops the whole slot whatever count the packet gives (measured on XI Forever,
-- 2026-12-11: 3 asked, a stack of 10 gone). So the part is split off into a free slot first (a Split, as the
-- Inventory has it), seen in the bag, and that slot dropped.
M.WAIT = 5;      -- seconds to see the split
M.pending = nil; -- { it, n, before = { [slot] = true }, t }
M.split = function (it, n) return require('modules.ui.bagmove').split(it, n); end

---Starts a drop of n of it. A whole stack goes at once (true, 'sent'); part of one is split off first (true,
---'split': call poll each frame until it says more). Else false and why.
function M.start(it, n)
    n = math.floor(tonumber(n) or it and it.count or 1);
    local count = it and it.count or 1;
    if n >= count then
        local ok, why = M.drop(it, count);
        return ok, ok and 'sent' or why;
    end
    local ok, why = M.can(it);
    if not ok then return false, why; end
    if n < 1 then return false, 'Not that many.'; end
    local canSplit, whySplit = require('modules.ui.bagmove').canSplit(it);
    if not canSplit then return false, whySplit == 'Inventory is full.' and 'No free slot.' or whySplit; end
    local before = {};
    for _, x in ipairs(M.items(it.bag)) do before[x.index] = true; end
    local sent, w = M.split(it, n);
    if not sent then return false, w; end
    M.pending = { it = it, n = n, before = before, t = M.now() };
    return true, 'split';
end

---While a split is awaited: nil (going on), true (the part dropped), or false and why.
function M.poll()
    local p = M.pending;
    if not p then return true; end
    for _, x in ipairs(M.items(p.it.bag)) do
        if x.id == p.it.id and not p.before[x.index] and (x.count or 1) == p.n then
            M.pending = nil;
            M.last = -1e9;   -- (the split's own gap isn't a drop's)
            return M.drop(x, p.n);
        end
    end
    if M.now() - p.t >= M.WAIT then M.pending = nil; return false, 'Not split.'; end
    return nil;
end

function M.reset() M.last = -1e9; M.pending = nil; end

return M;
