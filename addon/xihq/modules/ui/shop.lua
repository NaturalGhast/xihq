--[[
* XIHQ - NPC shops (and the AFK bazaar sellers, which are shops), through the game's own packets (XiPackets),
* in XIHQ's Shop window instead of the game's Buy / Sell menu:
*
*   0x03E in    the shop opens (how many items); kept from the game while XIHQ's shop is on, so its menu
*               doesn't come up
*   0x03C in    its items, 12 bytes each from 0x08: price u32, item u16, (index u8), skill u16, rank u16; the
*               shop's index of each is ShopItemOffsetIndex (0x04) + its place
*   0x083 out   buy: count u32 (0x04), the shop's index u16 (0x0A)
*   0x03F in    bought: the shop's index u16 (0x04), count u32 (0x08)
*   0x084 out   asks what an Inventory item sells for: count u32 (0x04), item u16 (0x08), Inventory index u8 (0x0A)
*   0x085 out   sells what was asked about: 1 u16 (0x04)
*   0x03D in    price u32 (0x04), Inventory index u8 (0x08), 0 the price / 1 sold (0x09), count u32 (0x0C)
*   0x009 in    message 232 (u16 at 0x0A): "you sell ...". This server says a sale went through this way, never
*               with a 0x03D of 1
*
* The server never answers for an item it won't buy (the item's NoSale flag, 0x1000) nor sells one that is
* locked (up in your bazaar, in a trade): XIHQ says why before asking, and says when no answer came.
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = {
    enabled = false,   -- set by the UI (its windows on, and the shop setting)
    open = false,      -- a shop is open now
    vendor = nil,      -- who runs it (the target when it opened)
    count = 0,         -- items the shop said it has
    items = {},        -- by the shop's index: { index, id, price, skill, rank }
    appraisal = nil,   -- { index (Inventory), id, count, price, at }: the answer to "what does it sell for"
    selling = nil,     -- { id, count, price, at }: sold, waiting for the server to say so
    news = {},
    onOpen = nil,      -- the UI: open its window
};

-- The game's own Buy / Sell menus (ROM/0/1.DAT): up only when XIHQ's window is off (M.enabled false: its
-- setting, or XIHQ's windows off), the player's choice then (modules/ui/menugap).
M.NATIVE = { shop = true, shopmain = true, shopbuy = true, shopsell = true };

-- The backstop: the game's Buy / Sell up while XIHQ's Shop is on (0x03E got past it: the Shop turned on with the
-- game's shop open, say). FFXiMain opens shopmain only from its 0x03E handler (dump 2026-12-14); shop, shopbuy
-- and shopsell are shared with guild shops (guildsho, 0x086) and bazaars, so they're the shop's only over a
-- shopmain. Each goes on no layer (ahgame's way: the game draws layers 0-8) and gets the game's own Esc
-- (MenuInput, ahgame's INPUT) till the shop is shut; each gets its layer back as it closes.
M.ROOT = 'shopmain';
M.STEP = 0.2;          -- seconds between Escs
M.ESC_TRIES = 12;
M.held = nil;          -- { [name] = true }: the game's shop menus the backstop has now (modules/ui/menugap)
M.backstop = nil;      -- { at, tries, layers = { [entry] = layer }, said }
M.menus = function () return require('lib.nativehide').menus(); end   -- { { entry, name } }, bottom first
M.mem = {
    r8 = function (a) return ashita.memory.read_uint8(a); end,
    w8 = function (a, v) ashita.memory.write_uint8(a, v); end,
};
M.inputAt = nil;       -- MenuInput's address, once looked for (false: not found)
M.input = function (menu, key)
    if M.inputAt == nil then
        local ah = require('modules.ui.ahgame');
        local ok, at = pcall(ah.find, ah.SIG.INPUT);
        M.inputAt = ok and at and at ~= 0 and at or false;
        if not M.inputAt then debug.log('shop: the game\'s menu input not found: no backstop'); end
    end
    if not M.inputAt then return false; end
    require('modules.ui.ahgame').call.input(M.inputAt, menu, key);
    return true;
end

M.NOSALE = 0x1000;     -- an item's flag: no shop buys it
M.SOLD_MSG = 232;      -- 0x009's "you sell ..."
M.WAIT = 3;            -- seconds without an answer: say so

M.now = function () return os.clock(); end
M.itemName = function (id)
    local game = require('modules.ui.game');
    local r = game.itemRes(id);
    return r and game.text(r.Name) or ('Item ' .. tostring(id));
end
M.vendorName = function ()
    local ok, n = pcall(function ()
        local t = require('modules.targeting.init').current();
        if not t or t == 0 then return nil; end
        return AshitaCore:GetMemoryManager():GetEntity():GetName(t);
    end);
    return ok and n ~= '' and n or nil;
end

local function say(text, ok)
    table.insert(M.news, 1, { text = text, at = M.now(), ok = ok ~= false });
    while #M.news > 12 do table.remove(M.news); end
    debug.log('shop: %s', text);
end
M.say = say;

---The items in the shop's order.
function M.list()
    local out = {};
    for _, it in pairs(M.items) do out[#out + 1] = it; end
    table.sort(out, function (a, b) return a.index < b.index; end);
    return out;
end

---Buys n of the shop's item (its index). True when asked.
function M.buy(index, n)
    local it = M.items[index];
    if not M.open or not it then return false, 'The shop is closed.'; end
    n = math.max(1, math.floor(n or 1));
    local t = pkt.new(0x083, 0x10);
    pkt.u32(t, 0x04, n);
    pkt.u16(t, 0x0A, index);
    pkt.send(0x083, t, ('shop: buy %d of %d (%s)'):format(n, index, M.itemName(it.id)));
    return true;
end

---Why a shop won't take an Inventory item ({ id, flags, price, res }), or nil when it may.
function M.unsellable(it)
    if (it.price or 0) > 0 or (it.flags or 0) == 0x13 then return 'It is for sale in your bazaar.'; end
    if (it.flags or 0) ~= 0 then return 'It is in use.'; end
    local r = it.res;
    if r == nil then
        local ok, res = pcall(function () return require('modules.ui.game').itemRes(it.id); end);
        r = ok and res or nil;
    end
    local flags = r and tonumber(r.Flags) or 0;
    if bit.band(flags, M.NOSALE) ~= 0 then return 'Shops will not buy this.'; end
    return nil;
end

---Where selling the item at Inventory index stands: 'price' (a.price known), 'asking', 'no answer', or nil.
function M.priceState(index)
    local a = M.appraisal;
    if not a or a.index ~= index then return nil; end
    if a.price then return 'price'; end
    if M.now() - (a.at or 0) > M.WAIT then return 'no answer'; end
    return 'asking';
end

---Asks what n of an Inventory item ({ index, id }) sells for (the answer comes as M.appraisal).
function M.appraise(it, n)
    if not M.open then return false, 'The shop is closed.'; end
    local why = M.unsellable(it);
    if why then M.appraisal = nil; return false, why; end
    n = math.max(1, math.floor(n or 1));
    M.appraisal = { index = it.index, id = it.id, count = n, price = nil, at = M.now() };
    local t = pkt.new(0x084, 0x0C);
    pkt.u32(t, 0x04, n);
    pkt.u16(t, 0x08, it.id);
    pkt.u8(t, 0x0A, it.index);
    pkt.send(0x084, t, ('shop: what does %d of %s sell for'):format(n, M.itemName(it.id)));
    return true;
end

---Sells what was appraised (once its price came).
function M.sell()
    local a = M.appraisal;
    if not M.open or not a or not a.price then return false, 'Ask its price first.'; end
    -- the server takes a 0x085 only straight after a 0x084 ("Expected prior packet 0x084"), and with the
    -- game's own menu shut the game sends its position (0x015) in between: ask again, then sell at once
    local q = pkt.new(0x084, 0x0C);
    pkt.u32(q, 0x04, a.count);
    pkt.u16(q, 0x08, a.id);
    pkt.u8(q, 0x0A, a.index);
    pkt.send(0x084, q, ('shop: selling %d of %s'):format(a.count, M.itemName(a.id)));
    local t = pkt.new(0x085, 0x08);
    pkt.u16(t, 0x04, 1);
    pkt.send(0x085, t, ('shop: sell %d of %s for %d'):format(a.count, M.itemName(a.id), a.price));
    M.selling = { id = a.id, count = a.count, price = a.price, at = M.now() };
    M.appraisal = nil;
    return true;
end

local function sold(n, price)
    local s = M.selling or {};
    n, price = (n and n > 0) and n or s.count or 1, price or s.price;
    local name = s.id and M.itemName(s.id) or 'it';
    say(price and ('Sold %s%s for %d gil.'):format(n > 1 and (n .. ' ') or '', name, price)
        or ('Sold %s%s.'):format(n > 1 and (n .. ' ') or '', name));
    M.selling = nil;
end

---The backstop, every frame (see M.ROOT): the game's Buy / Sell kept hidden and shut while XIHQ's Shop is on.
function M.guard()
    local ah = require('modules.ui.ahgame');
    local r8 = M.mem.r8;
    local b = M.backstop;
    local up, root, top = {}, false, nil;   -- entry -> closing
    if M.enabled or b then
        local ok, list = pcall(M.menus);
        for _, m in ipairs(ok and list or {}) do
            if M.NATIVE[m.name] then
                local closing = r8(m.entry + ah.CLOSING) ~= 0 or r8(m.entry + ah.CLOSED) ~= 0;
                up[m.entry] = closing;
                if m.name == M.ROOT then root = true; end
                if not closing then top = m.entry; end
            end
        end
    end
    local want = M.enabled and root;
    if b then   -- layers back: gone (an opening sets its own), closing (it finishes closing only drawn), or let go
        for entry, layer in pairs(b.layers) do
            local closing = up[entry];
            if closing == nil or closing or not want then
                if closing ~= nil then M.mem.w8(entry + ah.LAYER, layer); end
                b.layers[entry] = nil;
            end
        end
    end
    if not want or not top then
        if b and next(b.layers) == nil then M.backstop, M.held = nil, nil; end
        return;
    end
    if not b then
        b = { at = -1, tries = 0, layers = {} };
        M.backstop = b;
        debug.log('shop: the game\'s Buy / Sell came up with XIHQ\'s Shop on: shut');
    end
    local now = M.now();
    if b.tries < M.ESC_TRIES and (b.tries == 0 or now - b.at >= M.STEP or now < b.at) then
        b.at, b.tries = now, b.tries + 1;
        if not M.input(top, ah.ESC) then b.tries = M.ESC_TRIES; end
    end
    if b.tries >= M.ESC_TRIES and (now - b.at >= M.STEP or now < b.at or not M.inputAt) then
        -- not shut (no way to, or it stays): shown again, the game's (a gap) till it closes; never hidden with its keys live
        for entry, layer in pairs(b.layers) do M.mem.w8(entry + ah.LAYER, layer); end
        b.layers, M.held = {}, nil;
        if not b.said then b.said = true; debug.log('shop: the game\'s Buy / Sell did not shut: left shown'); end
        return;
    end
    M.held = M.NATIVE;
    for entry, closing in pairs(up) do
        if not closing and b.layers[entry] == nil then
            local layer = r8(entry + ah.LAYER);
            if layer ~= ah.NO_LAYER then b.layers[entry] = layer; M.mem.w8(entry + ah.LAYER, ah.NO_LAYER); end
        end
    end
end

---Every frame: a sale the server never confirmed is said to have failed.
function M.tick()
    if M.enabled or M.backstop then
        local ok, err = pcall(M.guard);
        if not ok then debug.log('shop: backstop: %s', tostring(err)); M.backstop, M.held = nil, nil; end
    end
    local s = M.selling;
    if s and M.now() - (s.at or 0) > M.WAIT then
        M.selling = nil;
        say(('The shop did not take the %s.'):format(M.itemName(s.id)), false);
    end
end

---The window was closed: the shop is done with.
function M.close()
    M.open, M.appraisal, M.selling = false, nil, nil;
end

function M.packet_in(e)
    local id = e.id;
    if id == 0x009 then
        if M.selling and pkt.r16(e.data or '', 0x0A) == M.SOLD_MSG then sold(); end
        return;
    end
    if id ~= 0x03C and id ~= 0x03D and id ~= 0x03E and id ~= 0x03F then return; end
    local s = e.data or '';
    if id == 0x03E then
        if not M.enabled then
            local g = package.loaded['modules.ui.menugap'];   -- the game's own menu, by the player's choice
            if g and g.choose then pcall(g.choose); end
            M.open = false;
            return;
        end
        e.blocked = true;   -- the game's Buy / Sell menu stays shut: XIHQ's window instead
        M.open, M.count, M.appraisal = true, pkt.r16(s, 0x04), nil;
        M.vendor = M.vendorName();
        debug.log('shop: open, %d items (%s)', M.count, tostring(M.vendor));
        if M.onOpen then M.onOpen(); end
    elseif id == 0x03C then
        if not M.enabled then return; end
        e.blocked = true;
        local base = pkt.r16(s, 0x04);
        if base == 0 then M.items = {}; end   -- a new list
        local n = math.floor((#s - 0x08) / 12);
        for i = 0, n - 1 do
            local o = 0x08 + i * 12;
            local item = pkt.r16(s, o + 0x04);
            if item ~= 0 then
                M.items[base + i] = { index = base + i, id = item, price = pkt.r32(s, o),
                    skill = pkt.r16(s, o + 0x08), rank = pkt.r16(s, o + 0x0A) };
            end
        end
    elseif id == 0x03F then
        if not M.open then return; end
        local idx, n = pkt.r16(s, 0x04), pkt.r32(s, 0x08);
        local it = M.items[idx];
        say(('Bought %s%s.'):format(n > 1 and (n .. ' ') or '', it and M.itemName(it.id) or 'it'));
    elseif id == 0x03D then
        if not M.open then return; end
        local price, kind, n = pkt.r32(s, 0x04), pkt.r8(s, 0x09), pkt.r32(s, 0x0C);
        local a = M.appraisal;
        if kind == 0 then
            if a then
                a.price, a.count = price, n > 0 and n or a.count;
                -- what one sells for, for the item's tooltip
                if a.id and a.count and a.count > 0 then
                    pcall(function () require('modules.ui.windows.itemtip').sellPrice[a.id] = math.floor(price / a.count); end);
                end
            end
        elseif M.selling then
            sold(n, price);
        end
    end
end

return M;
