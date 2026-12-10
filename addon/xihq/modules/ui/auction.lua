--[[
* XIHQ - the auction house's actions, through the game's own request (XiPackets 0x004E) and its answer
* (0x004C); both are 0x3C bytes:
*
*   0x04 what   0x05 sale slot (0-6, -1 none)   0x06 result   0x07 result detail
*   0x08 twelve bytes that depend on what:
*        ask the fee (0x04)   price u32, Inventory index u16, item u16, 0 a stack / 1 one u32
*                             (the answer: the fee where the price was)
*        list it (0x0B)       price u32, Inventory index u16, -, 0 a stack / 1 one u32
*        bid (0x0E)           price u32, item u16, -, 0 a stack / 1 one u32
*   0x14 a sale slot as the answers give it: 0x28 item u16, 0x2A 1 one / 0 a stack, 0x2C price u32
*
*   0x02 (from the server only) open the auction menu: what talking to an Auction Counter sends. XIHQ opens
*        its own window instead while M.enabled. On XI Forever the game's menu never sees it (XIHQ asks its
*        own search server, modules/ui/ahsearch). On the live game (M.route 'game') the game's menu opens,
*        hidden under XIHQ's window, which browses through it (modules/ui/ahgame); a client XIHQ can't read
*        that way gets the game's own menu.
*
* On every server these are sent only in a zone with an auction house (M.here, M.AH_ZONES): the server takes
* them anywhere there (retail, tried with Ashita's ahgo, 2026-12-09); elsewhere it answers "Auction house is
* temporarily closed for trading", so nothing is sent. The window opens only there too (its def's canOpen).
*   0x05 your sales: the server answers 0x05, then 0x0C per sale slot (result 1, the slot at 0x14)
*   0x0C take one back (by slot): result 0 done, 0xE5 not (Inventory full, or a rare one you have)
*   0x0B answers result 1 listed, 0xC5 not;   0x0E answers 1 bought, 0xC5 not (too low, or not enough gil),
*   0xE5 not (Inventory full, or a rare one you have)
*
* Bids buy the cheapest one listed at or below the bid, for the bid. The server answers only in a zone with
* an auction house. While XIHQ waits for an answer the game doesn't see it (its own menu isn't open).
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = {
    sales = {},        -- slot (0-6) -> { id, stack, price }   your sales, as the server last said
    salesAt = nil,     -- when they were asked for
    fee = nil,         -- { id, index, stack, price, fee }   the answer to "what is the fee"
    waiting = {},      -- what -> when asked (its answer is XIHQ's)
    news = {},         -- { text, at, ok }
};

M.SLOTS = 7;
M.ASK, M.SALES, M.LIST, M.TAKE, M.CHECK, M.BID = 0x04, 0x05, 0x0B, 0x0C, 0x0D, 0x0E;

-- Seams for tests.
M.now = function () return os.clock(); end
M.itemName = function (id)
    local game = require('modules.ui.game');
    local r = game.itemRes(id);
    return r and game.text(r.Name) or ('Item ' .. tostring(id));
end

local function say(text, ok)
    table.insert(M.news, 1, { text = text, at = M.now(), ok = ok ~= false });
    while #M.news > 12 do table.remove(M.news); end
    debug.log('auction: %s', text);
end
M.say = say;

local function request(what, slot)
    local t = pkt.new(0x04E, 0x3C);
    pkt.u8(t, 0x04, what);
    pkt.u8(t, 0x05, slot or 0xFF);
    return t;
end

local function send(what, t, text)
    M.waiting[what] = M.now();
    return pkt.send(0x04E, t, text);
end

-- ---------------------------------------------------------------- doing

---Asks the fee for selling an Inventory item ({ id, index }) at a price, one (stack false) or a stack.
function M.askFee(it, price, stack)
    price = math.floor(price or 0);
    if price < 1 then return false, 'Type a price.'; end
    local may, why = M.mayTrade();
    if not may then return false, why; end
    local t = request(M.ASK);
    pkt.u32(t, 0x08, price);
    pkt.u16(t, 0x0C, it.index);
    pkt.u16(t, 0x0E, it.id);
    pkt.u32(t, 0x10, stack and 0 or 1);
    M.fee = { id = it.id, index = it.index, stack = stack, price = price, fee = nil };
    send(M.ASK, t, ('auction: fee for %d at %d%s'):format(it.id, price, stack and ' (stack)' or ''));
    return true;
end

---Lists what the fee was asked for (after the answer).
function M.list()
    local f = M.fee;
    if not f or not f.fee then return false, 'Ask the fee first.'; end
    local may, why = M.mayTrade();
    if not may then return false, why; end
    local used = 0;
    for _ in pairs(M.sales) do used = used + 1; end
    if used >= M.SLOTS then return false, 'All 7 sale slots are in use.'; end
    local t = request(M.LIST, math.min(used, M.SLOTS - 1));
    pkt.u32(t, 0x08, f.price);
    pkt.u16(t, 0x0C, f.index);
    pkt.u32(t, 0x10, f.stack and 0 or 1);
    send(M.LIST, t, ('auction: list %d at %d'):format(f.id, f.price));
    return true;
end

---Bids on an item: one (stack false) or a stack, at a price.
function M.bid(id, price, stack)
    if M.bidBusy() then return false, nil; end   -- one bid at a time: no second while one waits for its answer
    price = math.floor(price or 0);
    if price < 1 then return false, 'Type your bid.'; end
    local may, why = M.mayTrade();
    if not may then return false, why; end
    local t = request(M.BID, 0);
    pkt.u32(t, 0x08, price);
    pkt.u16(t, 0x0C, id);
    pkt.u32(t, 0x10, stack and 0 or 1);
    local okG, g0 = pcall(M.gil);
    M.bidding = { id = id, price = price, stack = stack, at = M.now(), gil0 = okG and g0 or nil };
    M.bidResult = nil;
    send(M.BID, t, ('auction: bid %d on %d%s'):format(price, id, stack and ' (stack)' or ''));
    return true;
end

---Asks for your sales (the server answers at most every 5 seconds).
function M.refresh()
    local may, why = M.mayTrade();
    if not may then return false, why; end
    if M.salesAt and M.now() - M.salesAt < 5 and M.now() >= M.salesAt then return false; end
    M.salesAt = M.now();
    M.sales = {};
    send(M.SALES, request(M.SALES), 'auction: your sales');
    return true;
end

---Takes a sale back (its slot).
function M.take(slot)
    if not M.sales[slot] then return false, 'Nothing in that slot.'; end
    local may, why = M.mayTrade();
    if not may then return false, why; end
    send(M.TAKE, request(M.TAKE, slot), 'auction: take back slot ' .. slot);
    M.taking = slot;
    return true;
end

-- ---------------------------------------------------------------- answers

local function mine(what)
    local at = M.waiting[what];
    return at ~= nil and M.now() - at < 6 and M.now() >= at;
end

local function slotOf(s)
    local id = pkt.r16(s, 0x28);
    if pkt.r8(s, 0x14) == 0 or id == 0 then return nil; end
    return { id = id, stack = pkt.r8(s, 0x2A) == 0, price = pkt.r32(s, 0x2C) };
end

M.OPEN = 0x02;
M.enabled = false;   -- XIHQ's window instead of the game's menu (settings.own_auction)
M.onOpen = nil;      -- opens the window
M.retail = function () return require('lib.xifoworld').retail(); end
M.game = function () return require('modules.ui.ahgame'); end
M.forceGame = false; -- /xihq ahroute game: the live game's way on XI Forever too (for trying it)
M.NO_AH = 'No Auction House in this zone.';
-- The zones with an auction house (the server's own list: zone misc auction_house, as LandSandBoat has it).
M.AH_ZONES = {
    [26] = true,  [48] = true,  [50] = true,  [53] = true,                  -- Tavnazian Safehold, Al Zahbi, Whitegate, Nashmau
    [230] = true, [232] = true,                                             -- Southern / Port San d'Oria
    [234] = true, [235] = true, [236] = true,                               -- Bastok Mines / Markets / Port Bastok
    [239] = true, [241] = true,                                             -- Windurst Walls / Woods
    [243] = true, [244] = true, [245] = true, [246] = true,                 -- Ru'Lude, Upper / Lower / Port Jeuno
    [247] = true, [250] = true, [252] = true,                               -- Rabao, Kazham, Norg
    [256] = true, [257] = true,                                             -- Western / Eastern Adoulin
};
M.zone = function () return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end

---How the lists come: 'own' (XIHQ's own search server: XI Forever) or 'game' (through the game's menu: the
---live game). Unsure: 'game'.
function M.route()
    if M.forceGame then return 'game'; end
    local ok, r = pcall(M.retail);
    return (ok and r == false) and 'own' or 'game';
end

---Whether XIHQ's Auction House can serve here: XI Forever, or a client whose menu XIHQ can read.
function M.available()
    if not M.itemsReadable() then return false; end
    if M.route() == 'own' then return true; end
    local ok, ready = pcall(function () return M.game().ready(); end);
    return ok and ready == true;
end

-- The items' names, levels and icons come from Ashita's resources (GetItemById). An Ashita that can't parse the
-- game's item files (retail's of 2026-12-03 under Ashita 4.3: GetItemById nil) leaves XIHQ's window nameless,
-- so the game's own menu is used until it can (tried again on every zone).
M.PROBE = { 16640, 12576 };   -- Bronze Axe (weapons), Bronze Harness (armour)
M.UNREADABLE = "Auction House: Ashita can't read this game's item data yet. Using the game's own menu.";
M.NO_ITEMS = "Ashita can't read item data yet: talk to an Auction Counter.";
M.GAME_TIP = "Game's Auction House (item data unreadable)";
M.itemRes = function (id) return require('modules.ui.game').itemRes(id); end
M.chat = function (msg) local chat = require('chat'); print(chat.header('XIHQ'):append(chat.message(msg))); end

---Whether Ashita reads the game's items (M.PROBE named). Asked once per zone; the first no says so in chat,
---once a session.
function M.itemsReadable()
    local okZ, zone = pcall(M.zone);
    zone = okZ and zone or -1;
    if M.readable ~= nil and M.readZone == zone then return M.readable; end
    local yes = true;
    for _, id in ipairs(M.PROBE) do
        local ok, r = pcall(M.itemRes, id);
        local name = ok and r and require('modules.ui.game').text(r.Name) or '';
        if name == '' then yes = false; end
    end
    M.readable, M.readZone = yes, zone;
    debug.log('auction: item data %s (zone %s)', yes and 'readable' or "NOT readable: the game's own menu", tostring(zone));
    if not yes and not M.toldUnreadable then
        M.toldUnreadable = true;
        pcall(M.chat, M.UNREADABLE);
    end
    return yes;
end

---An Auction Counter in the zone (an entity by that name).
M.counterIn = function ()
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    for i = 1, 0x3FF do
        local n = ent:GetName(i);
        if n and n:find('Auction Counter', 1, true) then return true; end
    end
    return false;
end

---Whether this zone has an auction house: the list, or an Auction Counter in it.
function M.ahZone()
    local ok, z = pcall(M.zone);
    if ok and M.AH_ZONES[z] then return true; end
    local okC, c = pcall(M.counterIn);
    return okC and c == true;
end

---Whether the Auction House works here (every server): anywhere in a zone with one. Returns false and why
---when not. (Asked every frame by the menus: the answer is kept half a second.)
function M.here()
    local t = M.now();
    if not (M.hereAt and t - M.hereAt < 0.5 and t >= M.hereAt) then
        local ok, yes = pcall(M.ahZone);
        M.isHere, M.hereAt = ok and yes == true, t;
    end
    if M.isHere then return true; end
    return false, M.NO_AH;
end

---Whether bids, listings and your sales may be asked now (M.here). Returns false and why when not.
function M.mayTrade() return M.here(); end

-- ---------------------------------------------------------------- bids
-- One bid at a time, its button locked from the send to its answer. Retail answers a bid that buys late (seen
-- 2026-12-09: a 20,000 gil stack bought, its first answer read as "not accepted", the purchase's line in the
-- game's chat a moment after): an answer that isn't "bought" waits BID_SETTLE for one that is; none at all in
-- BID_WAIT says so and keeps the button locked BID_HOLD longer.
M.BID_WAIT, M.BID_SETTLE, M.BID_HOLD, M.BID_LATE = 10, 5, 3, 30;
M.BID_NONE = 'No answer from the auction house. Check your inventory before bidding again.';
M.BID_NO = 'Your bid was not accepted: none listed at that price, or not enough gil.';
M.BID_FULL = 'Your bid did not go through: your Inventory is full, or that is rare and you have one.';
M.gil = function () return require('modules.ui.game').gil(); end
-- The server holds a bid's gil till it decides (retail: it drops, then comes back on a no). Gil down by the
-- bid at the end of the wait says it bought, whatever the answers said.
local function gilKept(b)
    if not b.gil0 then return false; end
    local ok, g = pcall(M.gil);
    return ok and type(g) == 'number' and g <= b.gil0 - b.price;
end
local function gilBack(b)
    if not b.gil0 or not b.gilDown then return false; end
    local ok, g = pcall(M.gil);
    return ok and type(g) == 'number' and g >= b.gil0;
end
M.stackOf = function (id)
    local r = require('modules.ui.game').itemRes(id);
    return r and r.StackSize or 12;
end

local function gil(n)
    local s = tostring(math.floor(n or 0));
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse();
    return (out:gsub('^,', ''));
end
M.gilText = gil;

---What a bid bought, as said: "Bought 12 Fire Crystal for 20,000 gil."
function M.boughtText(b)
    local okN, name = pcall(M.itemName, b.id);
    name = okN and name or ('Item ' .. tostring(b.id));
    local okS, n = pcall(M.stackOf, b.id);
    local what = b.stack and ('%d %s'):format(okS and n or 12, name) or name;
    return ('Bought %s for %s gil.'):format(what, gil(b.price));
end

local function bidDone(b, ok, text)
    b.done = true;
    M.bidding = nil;
    M.lastBid = b;
    M.bidResult = { id = b.id, stack = b.stack == true, text = text, ok = ok, at = M.now() };
    b.result = M.bidResult;
    M.keepResult(M.bidResult);
    say(text, ok);
end

---A bid's answer (0x004C, 0x0E): ours while one waits (or late, for the one before); else the game's.
function M.bidAnswer(e, s, result)
    local b = M.bidding;
    debug.log('auction: bid answer %d (0x%02X)%s: %s', result, result, b and '' or ' (none waiting)',
        (s:sub(1, 0x18):gsub('.', function (c) return ('%02X '):format(c:byte()); end)));
    local t = M.now();
    if not b then
        local l = M.lastBid;   -- the purchase after its first answer, once that was taken as a no
        if l and result == 1 and l.ok ~= true and t - l.at < M.BID_LATE and t >= l.at then
            e.blocked = true;
            l.ok = true;
            M.bidResult = { id = l.id, stack = l.stack == true, text = M.boughtText(l), ok = true, at = t };
            for k = #M.bidResults, 1, -1 do   -- the same bid's "not accepted" goes: it bought
                if M.bidResults[k] == l.result then table.remove(M.bidResults, k); end
            end
            l.result = M.bidResult;
            M.keepResult(M.bidResult);
            say(M.bidResult.text, true);
        end
        return;
    end
    e.blocked = true;
    M.waiting[M.BID] = nil;
    if result == 1 then b.ok = true; bidDone(b, true, M.boughtText(b));
    elseif result == 0xE5 then bidDone(b, false, M.BID_FULL);
    else b.noAt = b.noAt or t; end   -- not yet a no: a "bought" may follow (retail)
end

---Each frame (and as asked): a bid's wait ends with its no, or with no answer at all.
function M.bidTick()
    local b = M.bidding;
    if not b then return; end
    local t = M.now();
    if t < b.at then b.at = t; end
    if gilKept(b) then b.gilDown = true; end
    if b.noAt and (t - b.noAt >= M.BID_SETTLE or gilBack(b)) then
        if gilKept(b) then b.ok = true; return bidDone(b, true, M.boughtText(b)); end
        return bidDone(b, false, M.BID_NO);
    end
    if t - b.at >= M.BID_WAIT then
        if gilKept(b) then b.ok = true; M.waiting[M.BID] = nil; return bidDone(b, true, M.boughtText(b)); end
        M.waiting[M.BID] = nil;
        M.bidLock = t + M.BID_HOLD;
        bidDone(b, false, M.BID_NONE);
    end
end

---Gil the server holds for the bid that waits (0 when none).
function M.bidHeld()
    local b = M.bidding;
    if not b or not b.gil0 then return 0; end
    local ok, g = pcall(M.gil);
    if not ok or type(g) ~= 'number' or g >= b.gil0 then return 0; end
    return b.gil0 - g;
end

---Whether a bid waits for its answer (or the button stays locked a moment after none came).
function M.bidBusy()
    M.bidTick();
    if M.bidding then return true; end
    local t = M.now();
    return M.bidLock ~= nil and t < M.bidLock and t >= M.bidLock - M.BID_HOLD - 1;
end

-- Bid results, newest first (the newest always on top, never added below).
M.bidResults = {};
function M.keepResult(r)
    table.insert(M.bidResults, 1, r);
    while #M.bidResults > 12 do table.remove(M.bidResults); end
end

---This item's (id, stack) last bid results, newest first, at most n (3).
function M.bidsFor(id, stack, n)
    local out = {};
    for _, r in ipairs(M.bidResults) do
        if r.id == id and r.stack == (stack == true) then
            out[#out + 1] = r;
            if #out >= (n or 3) then break; end
        end
    end
    return out;
end

---The last bid's result for this item (id, stack), or nil.
function M.bidFor(id, stack)
    local r = M.bidResult;
    if r and r.id == id and r.stack == (stack == true) then return r; end
    return nil;
end

function M.packet_in(e)
    if e.id ~= 0x04C then return; end
    local s = e.data or '';
    local what, slot, result = pkt.r8(s, 0x04), pkt.s8(s, 0x05), pkt.r8(s, 0x06);
    if what == M.BID then return M.bidAnswer(e, s, result); end
    if what == M.OPEN then
        local own = M.enabled and M.available();
        local route = M.route();
        debug.log('auction: the counter opens the menu (%s)', own and ('XIHQ window, ' .. route) or 'the game menu');
        if not own then
            local g = package.loaded['modules.ui.menugap'];   -- the game's own menu, by the player's choice
            if g and g.choose then pcall(g.choose); end
        end
        if own and route == 'game' then   -- the game's menu opens, under XIHQ's window
            pcall(function () M.game().opened(); end);
            if M.onOpen then M.onOpen(); end
        elseif own and M.onOpen then
            e.blocked = true;
            M.onOpen();
        end
        return;
    end
    -- a sale slot (after your sales were asked for, or something listed): result 1
    if what == M.TAKE and result == 1 then
        if not (M.slotsUntil and M.now() < M.slotsUntil) then return; end
        e.blocked = true;
        if slot >= 0 and slot < M.SLOTS then M.sales[slot] = slotOf(s); end
        return;
    end
    if not mine(what) then return; end
    e.blocked = true;
    M.waiting[what] = nil;
    if what == M.ASK then
        if result == 1 and M.fee then
            M.fee.fee = pkt.r32(s, 0x08);
            say(('The fee to list %s: %d gil.'):format(M.itemName(M.fee.id), M.fee.fee));
        else
            M.fee = nil;
            say('That cannot be put up for auction.', false);
        end
    elseif what == M.LIST then
        if result == 1 then
            say(('%s is up for auction.'):format(M.itemName(M.fee and M.fee.id or 0)));
            M.slotsUntil = M.now() + 3;   -- its slot follows
        else
            say('It could not be put up (the fee, the 7 slots, or the item).', false);
        end
        M.fee = nil;
    elseif what == M.BID then   -- (M.bidAnswer takes them first)
    elseif what == M.SALES then
        if result == 246 then say('The auction house asks you to wait a moment.', false);
        else M.slotsUntil = M.now() + 3; end   -- a slot each follows
    elseif what == M.TAKE then
        local t = M.taking;
        if result == 0 then
            if t and M.sales[t] then say(('%s came back to you.'):format(M.itemName(M.sales[t].id))); M.sales[t] = nil; end
        else
            say('It could not come back: your Inventory is full, or that is rare and you have one.', false);
        end
        M.taking = nil;
    end
end

---Your sales in slot order: { slot, id, stack, price }.
function M.salesList()
    local out = {};
    for k = 0, M.SLOTS - 1 do
        local v = M.sales[k];
        if v then out[#out + 1] = { slot = k, id = v.id, stack = v.stack, price = v.price }; end
    end
    return out;
end

---Whether nothing answered what was asked (likely: not in a town with an auction house).
function M.unanswered()
    local t = M.now();
    for _, at in pairs(M.waiting) do
        if t - at > 5 and t - at < 30 then return true; end
    end
    return false;
end

return M;
