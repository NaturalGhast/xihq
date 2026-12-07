--[[
* xifui - bazaars, through the game's own requests (XiPackets):
*
*   your prices     0x10B (hide the bazaar while prices change), 0x10A per item (Inventory index, price; 0 takes
*                   it off sale), then 0x109 (open it again) when anything is for sale
*   someone else's  0x105 (their server id and index) asks for their goods; each comes back as a 0x105
*                   (price, count, tax, item, its place in the bazaar); 0x106 buys (place, how many) and 0x106
*                   answers (0 bought, 1 not); 0x107 says their bazaar closed; 0x104 when you leave
*   yours, watched  0x108 someone came to look or left; 0x10A someone bought (count, item, buyer)
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = {
    pending = {},      -- Inventory index -> price just set (the game's memory catches up later)
    seller = nil,      -- whose bazaar you look at: { name, index, serverId }
    goods = {},        -- their goods by place: { place, id, count, price, tax }
    news = {},         -- what happened lately: { text, at, ok }
    shoppers = {},     -- name -> true: looking at yours now
};

-- Seams for tests.
M.now = function () return os.clock(); end
M.bag = function () return require('modules.ui.game').bagItems(0); end
M.itemName = function (id)
    local game = require('modules.ui.game');
    local r = game.itemRes(id);
    return r and game.text(r.Name) or ('Item ' .. tostring(id));
end

local function say(text, ok)
    table.insert(M.news, 1, { text = text, at = M.now(), ok = ok ~= false });
    while #M.news > 12 do table.remove(M.news); end
    debug.log('bazaar: %s', text);
end
M.say = say;

-- ---------------------------------------------------------------- yours

---An Inventory item's price now (one just set counts until the game's memory agrees).
function M.priceOf(it)
    local p = M.pending[it.index];
    if p and p.id == it.id then
        if (it.price or 0) == p.price then M.pending[it.index] = nil; else return p.price; end
    end
    return it.price or 0;
end

---Your Inventory with prices: { item, price }.
function M.mine()
    local out = {};
    for _, it in ipairs(M.bag()) do out[#out + 1] = { item = it, price = M.priceOf(it) }; end
    return out;
end

---Sets prices: changes = { [inventory index] = price }. Sends the game's three steps. True when sent.
function M.setPrices(changes)
    local list = {};
    for idx, price in pairs(changes) do list[#list + 1] = { idx, math.max(0, math.floor(price)) }; end
    if #list == 0 then return false, 'No prices changed.'; end
    table.sort(list, function (a, b) return a[1] < b[1]; end);
    local t = pkt.new(0x10B, 0x08);
    pkt.send(0x10B, t, 'bazaar: prices changing');
    local byIndex = {};
    for _, it in ipairs(M.bag()) do byIndex[it.index] = it; end
    for _, c in ipairs(list) do
        local p = pkt.new(0x10A, 0x0C);
        pkt.u8(p, 0x04, c[1]);
        pkt.u32(p, 0x08, c[2]);
        pkt.send(0x10A, p, ('bazaar: index %d at %d'):format(c[1], c[2]));
        local it = byIndex[c[1]];
        if it then M.pending[c[1]] = { id = it.id, price = c[2] }; end
    end
    -- open again when anything is for sale
    local any = false;
    for _, it in ipairs(M.bag()) do if M.priceOf(it) > 0 then any = true; end end
    if any then pkt.send(0x109, pkt.new(0x109, 0x04), 'bazaar: open'); end
    say(any and 'Your bazaar is open.' or 'Nothing of yours is for sale.');
    return true;
end

-- ---------------------------------------------------------------- someone else's

---Asks for someone's goods (a player near you).
function M.view(e)
    if not e or (e.serverId or 0) == 0 then return false, 'Target a player.'; end
    if M.seller then M.leave(); end
    M.seller = { name = e.name, index = e.index, serverId = e.serverId };
    M.goods = {};
    local t = pkt.new(0x105, 0x0C);
    pkt.u32(t, 0x04, e.serverId);
    pkt.u16(t, 0x08, e.index);
    pkt.send(0x105, t, 'bazaar: view ' .. tostring(e.name));
    return true;
end

---Buys n of the goods at a place.
function M.buy(place, n)
    if not M.seller then return false, 'You are not looking at a bazaar.'; end
    local g = M.goods[place];
    if not g then return false, 'That is gone.'; end
    n = math.max(1, math.min(n or 1, g.count));
    local t = pkt.new(0x106, 0x0C);
    pkt.u8(t, 0x04, place);
    pkt.u32(t, 0x08, n);
    M.buying = { place = place, n = n, id = g.id, price = g.price };
    pkt.send(0x106, t, ('bazaar: buy %d of place %d'):format(n, place));
    return true;
end

---Stops looking at someone's bazaar.
function M.leave()
    if not M.seller then return; end
    pkt.send(0x104, pkt.new(0x104, 0x04), 'bazaar: leave');
    M.seller, M.goods, M.buying = nil, {}, nil;
end

---Their goods, in their order: { place, id, count, price, tax }.
function M.goodsList()
    local out = {};
    for _, g in pairs(M.goods) do if g.count > 0 then out[#out + 1] = g; end end
    table.sort(out, function (a, b) return a.place < b.place; end);
    return out;
end

-- ---------------------------------------------------------------- answers

function M.packet_in(e)
    local id = e.id;
    if id < 0x104 or id > 0x10A then return; end
    local s = e.data or '';
    if id == 0x105 then
        local g = { price = pkt.r32(s, 0x04), count = pkt.r32(s, 0x08), tax = pkt.r16(s, 0x0C) / 100,
            id = pkt.r16(s, 0x0E), place = pkt.r8(s, 0x10) };
        M.goods[g.place] = g;
    elseif id == 0x106 then
        local st = pkt.r32(s, 0x04);
        local b = M.buying;
        if st == 0 then
            say(b and ('Bought %d %s.'):format(b.n, M.itemName(b.id)) or 'Bought.');
            if b and M.goods[b.place] then M.goods[b.place].count = math.max(0, M.goods[b.place].count - b.n); end
        else
            say('You could not buy that.', false);
        end
        M.buying = nil;
    elseif id == 0x107 then
        say(('%s closed their bazaar.'):format(pkt.str(s, 0x04, 16)), false);
        M.seller, M.goods = nil, {};
    elseif id == 0x108 then
        local name, st = pkt.str(s, 0x10, 16), pkt.r32(s, 0x08);
        if st == 0 then M.shoppers[name] = true; say(name .. ' is looking at your bazaar.');
        elseif st == 1 then M.shoppers[name] = nil; end
    elseif id == 0x10A then
        local n, item, buyer = pkt.r32(s, 0x04), pkt.r16(s, 0x08), pkt.str(s, 0x0A, 16);
        say(('%s bought %d %s from you.'):format(buyer, n, M.itemName(item)));
    end
end

return M;
