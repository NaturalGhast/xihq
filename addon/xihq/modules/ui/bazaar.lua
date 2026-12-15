--[[
* XIHQ - bazaars, through the game's own requests (XiPackets):
*
*   your prices     0x10B (hide the bazaar while prices change), 0x10A per item (Inventory index, price; 0 takes
*                   it off sale), then 0x109 (open it again) when anything is for sale
*   someone else's  0x105 (their server id and index) asks for their goods; each comes back as a 0x105
*                   (price, count, tax, item, its place in the bazaar); 0x106 buys (place, how many) and 0x106
*                   answers (0 bought, 1 not); 0x107 says their bazaar closed; 0x104 when you leave
*   yours, watched  0x108 someone came to look or left; 0x10A someone bought (count, item, buyer)
*
* The game's own way in (its player menu's Bazaar) is XIHQ's too while its windows are on: the game's 0x105 goes
* to the server as it is (one request, as the server wants), XIHQ takes the browse as its own (M.adopt: its window
* shows the goods). Whenever the game's own list comes up while XIHQ's window has a browse (the game's request, or
* XIHQ's own if the game shows its list for the goods coming) it is kept hidden and shut (M.guard; FFXiMain draws a
* bazaar's goods in its shop list, "shop", and asks how many in "shopbuy": dump 2026-12-14). Shutting it, the game
* says it's leaving (0x104): that is kept from the server (a browse the game asked for, or within M.SHUT_FOR of an
* Esc of XIHQ's), since XIHQ has the browse and leaves it itself (its window, Leave).
*
* Browsing ends however it ends, and the window goes with it (M.onEnd): you leave or close the window, the
* game sends its own 0x104 (or looks at another bazaar, 0x105), the seller closes or reprices (0x107), the
* seller walks off, logs out or zones (gone from the entity list, or too far: M.tick), or you zone (0x00B).
* The server keeps whose bazaar you look at until a 0x104 and turns a second 0x105 away while it does,
* so XIHQ sends one whenever browsing ends, unless the game just sent its own.
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = {
    pending = {},      -- Inventory index -> price just set (the game's memory catches up later)
    seller = nil,      -- whose bazaar you look at: { name, index, serverId }
    goods = {},        -- their goods by place: { place, id, count, price, tax }
    news = {},         -- what happened lately: { text, at, ok }
    shoppers = {},     -- name -> true: looking at yours now
    onEnd = nil,       -- called when browsing someone's bazaar ends (the window closes)
    enabled = false,   -- XIHQ's windows on: the game's own way into a bazaar comes to XIHQ's window (ui.ownWindows)
    adopted = false,   -- the browse now came from the game's own request (its 0x104 is kept from the server)
    onAdopt = nil,     -- the UI: show the goods in XIHQ's window
    held = nil,        -- { [name] = true }: the game's bazaar menus the backstop has now (modules/ui/menugap)
    backstop = nil,    -- { at, tries, layers = { [entry] = layer }, said }
};

M.BUY_WAIT = 5;        -- seconds a purchase may go unanswered: then said, and another may be asked
-- The game's bazaar list and its count box (FFXiMain's shop list, shared with NPC and guild shops); theirs when a
-- shopmain or guildsho is under them (modules/ui/shop, the guild's).
M.LISTS = { shop = true, shopbuy = true };
M.NOT_OURS = { shopmain = true, guildsho = true };
M.STEP, M.ESC_TRIES = 0.2, 12;
M.SHUT_FOR = 2;        -- seconds after an Esc of XIHQ's to the game's list: the game's leave is that Esc's
M.shutAt = nil;

M.RANGE = 10;          -- yalms: farther from the seller than this (or than where you started) ends browsing
M.SLACK = 3;           -- yalms past where you started, when you started farther than RANGE
M.LOST_FRAMES = 15;    -- the seller unseen this many checks in a row: gone (logged out, zoned)

-- Seams for tests.
M.now = function () return os.clock(); end
M.entity = function (index) return require('modules.ui.game').entity(index); end   -- { name, dist, serverId, ... }
M.gil = function () return require('modules.ui.game').gil(); end
M.bag = function () return require('modules.ui.game').bagItems(0); end
M.itemName = function (id)
    local game = require('modules.ui.game');
    local r = game.itemRes(id);
    return r and game.text(r.Name) or ('Item ' .. tostring(id));
end
---The seller as the client sees them now: { serverId, dist, shown }, or nil when not there.
M.where = function (sel)
    local e = require('modules.ui.game').entity(sel.index);
    if not e then return nil; end
    local ok, flags = pcall(function ()
        return AshitaCore:GetMemoryManager():GetEntity():GetRenderFlags0(sel.index);
    end);
    e.shown = not ok or flags == nil or bit.band(flags, 0x200) == 0x200;
    return e;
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
    if M.seller then M.ended(nil, true, true); end   -- another seller: the window stays
    M.seller = { name = e.name, index = e.index, serverId = e.serverId, far = tonumber(e.dist) or 0, lost = 0 };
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
    if M.buying then return false, 'Wait for the last purchase.'; end   -- one at a time: never sent twice
    local g = M.goods[place];
    if not g or g.count < 1 then return false, 'That is gone.'; end
    n = math.max(1, math.min(n or 1, g.count));
    local okG, gil = pcall(M.gil);
    gil = okG and tonumber(gil) or nil;
    if gil and gil < n * g.price then return false, 'You do not have enough gil.'; end
    local t = pkt.new(0x106, 0x0C);
    pkt.u8(t, 0x04, place);
    pkt.u32(t, 0x08, n);
    M.buying = { place = place, n = n, id = g.id, price = g.price, at = M.now() };
    pkt.send(0x106, t, ('bazaar: buy %d of place %d'):format(n, place));
    return true;
end

---Browsing someone's bazaar ended. why: a line for the news (nil: none). tell: send the game's 0x104 so
---the server lets go too. stay: the window stays open (looking at another bazaar next).
function M.ended(why, tell, stay)
    local sel = M.seller;
    if not sel then return false; end
    if tell then pkt.send(0x104, pkt.new(0x104, 0x04), 'bazaar: leave ' .. tostring(sel.name)); end
    M.seller, M.goods, M.buying, M.adopted, M.shutAt = nil, {}, nil, false, nil;
    if why then say(why, false); end
    if not stay and M.onEnd then
        local ok, err = pcall(M.onEnd);
        if not ok then debug.log('bazaar: onEnd: %s', tostring(err)); end
    end
    return true;
end

---Stops looking at someone's bazaar (Leave, closing the window, unloading).
function M.leave() return M.ended(nil, true); end

---Every frame: the seller gone (logged out, zoned) or too far away ends browsing.
function M.tick()
    if (M.enabled and M.seller) or M.backstop then
        local ok, err = pcall(M.guard);
        if not ok then debug.log('bazaar: backstop: %s', tostring(err)); M.backstop, M.held = nil, nil; end
    end
    local b = M.buying;
    if b and (M.now() - (b.at or 0) > M.BUY_WAIT or M.now() < (b.at or 0)) then
        M.buying = nil;
        say('No answer from the bazaar. Check your Inventory before buying again.', false);
    end
    local sel = M.seller;
    if not sel then return; end
    local e = M.where(sel);
    if not e or (e.serverId or 0) ~= sel.serverId or e.shown == false then
        sel.lost = (sel.lost or 0) + 1;
        if sel.lost >= M.LOST_FRAMES then M.ended(('%s left.'):format(sel.name), true); end
        return;
    end
    sel.lost = 0;
    local limit = math.max(M.RANGE, (sel.far or 0) + M.SLACK);
    if (tonumber(e.dist) or 0) > limit then
        M.ended(("You moved away from %s's bazaar."):format(sel.name), true);
    end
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
    if id == 0x00B then M.ended(nil, true); return; end   -- you're leaving the zone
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
        local name = pkt.str(s, 0x04, 16);
        if name == '' and M.seller then name = M.seller.name; end
        if not M.ended(('%s closed their bazaar.'):format(name), true) then
            say(('%s closed their bazaar.'):format(name), false);
        end
    elseif id == 0x108 then
        local name, st = pkt.str(s, 0x10, 16), pkt.r32(s, 0x08);
        if st == 0 then M.shoppers[name] = true; say(name .. ' is looking at your bazaar.');
        elseif st == 1 then M.shoppers[name] = nil; end
    elseif id == 0x10A then
        local n, item, buyer = pkt.r32(s, 0x04), pkt.r16(s, 0x08), pkt.str(s, 0x0A, 16);
        say(('%s bought %d %s from you.'):format(buyer, n, M.itemName(item)));
    end
end

---The game's own request for someone's goods (its player menu's Bazaar), e its packet_out event: the browse is
---XIHQ's. With none under way the game's request goes as it is. Already looking at someone's, the server would
---turn a second request away: the game's is kept back, and XIHQ leaves the last (0x104) and asks itself (0x105),
---in that order; the same seller's again changes nothing but the window.
function M.adopt(e)
    local s = e.data or '';
    local serverId, index = pkt.r32(s, 0x04), pkt.r16(s, 0x08);
    if serverId == 0 then return false; end
    local same = M.seller and M.seller.serverId == serverId;
    if M.seller then
        e.blocked = true;
        if same then
            M.adopted = true;
            debug.log('bazaar: the game asked again for %s\'s goods: XIHQ\'s window', tostring(M.seller.name));
            if M.onAdopt then pcall(M.onAdopt); end
            return true;
        end
        M.ended(nil, true, true);
    end
    local ent = M.entity(index);
    local e2 = ent;
    local name = e2 and e2.name or nil;
    if not name or name == '' then name = 'Their bazaar'; end
    M.seller = { name = name, index = index, serverId = serverId, far = e2 and tonumber(e2.dist) or 0, lost = 0 };
    M.goods, M.buying, M.adopted = {}, nil, true;
    if e.blocked then   -- (the game's kept back: XIHQ's own, after its leave)
        local t = pkt.new(0x105, 0x0C);
        pkt.u32(t, 0x04, serverId);
        pkt.u16(t, 0x08, index);
        pkt.send(0x105, t, 'bazaar: view ' .. tostring(name));
    end
    debug.log('bazaar: the game asked for %s\'s goods: XIHQ\'s window', tostring(name));
    if M.onAdopt then
        local ok, err = pcall(M.onAdopt);
        if not ok then debug.log('bazaar: onAdopt: %s', tostring(err)); end
    end
    return true;
end

---Seen going out: the game's own leave (0x104), or the game looking at another bazaar (0x105), ends ours.
---XIHQ's own packets come back here too (injected); those change nothing. With XIHQ's windows on, the game's own
---request becomes XIHQ's browse (M.adopt), and while XIHQ has it the game's leave (its hidden list shut) is kept
---from the server.
function M.packet_out(e)
    local id = e.id;
    if e.injected or (id ~= 0x104 and id ~= 0x105) then return; end
    if id == 0x104 and M.seller and (M.adopted or (M.shutAt and math.abs(M.now() - M.shutAt) < M.SHUT_FOR)) then
        e.blocked = true;   -- (the game leaving its list XIHQ shut: XIHQ's window still has the browse)
        return;
    end
    if id == 0x105 and M.enabled then M.adopt(e); return; end
    if not M.seller then return; end
    if id == 0x105 and pkt.r32(e.data or '', 0x04) == M.seller.serverId then return; end
    M.ended(nil, false);
end

-- ---------------------------------------------------------------- the game's list, kept shut

-- Seams (tests): the game's menus and its menu input (modules/ui/shop's).
M.menus = function () return require('modules.ui.shop').menus(); end
M.mem = { r8 = function (a) return require('modules.ui.shop').mem.r8(a); end,
    w8 = function (a, v) require('modules.ui.shop').mem.w8(a, v); end };
M.input = function (menu, key) return require('modules.ui.shop').input(menu, key); end
M.canInput = function () return require('modules.ui.shop').inputAt ~= false; end

---The backstop, every frame while XIHQ's window has a browse: the game's bazaar list (a shop list with
---no shopmain or guildsho under it) hidden and Esc'd till shut; each gets its layer back as it closes. One that
---can't be shut is shown again (never hidden with its keys live): the game's, beside XIHQ's window.
function M.guard()
    local ah = require('modules.ui.ahgame');
    local r8 = M.mem.r8;
    local b = M.backstop;
    local up, theirs, top = {}, false, nil;   -- entry -> closing
    local ok, list = pcall(M.menus);
    for _, m in ipairs(ok and list or {}) do
        if M.NOT_OURS[m.name] then theirs = true; end
        if M.LISTS[m.name] then
            local closing = r8(m.entry + ah.CLOSING) ~= 0 or r8(m.entry + ah.CLOSED) ~= 0;
            up[m.entry] = closing;
            if not closing then top = m.entry; end
        end
    end
    local want = M.enabled and M.seller ~= nil and not theirs;
    if b then
        for entry, layer in pairs(b.layers) do
            local closing = up[entry];
            if closing == nil or closing or not want then
                if closing ~= nil then M.mem.w8(entry + ah.LAYER, layer); end
                b.layers[entry] = nil;
            end
        end
    end
    if not want or not top then   -- (shut, or not up: done once each has its layer back)
        if b and next(b.layers) == nil then M.backstop, M.held = nil, nil; end
        return;
    end
    if not b then
        b = { at = -1, tries = 0, layers = {} };
        M.backstop = b;
        debug.log('bazaar: the game\'s bazaar list: shut, XIHQ\'s window has it');
    end
    local now = M.now();
    if b.tries < M.ESC_TRIES and (b.tries == 0 or now - b.at >= M.STEP or now < b.at) then
        b.at, b.tries = now, b.tries + 1;
        if M.input(top, ah.ESC) then M.shutAt = now; else b.tries = M.ESC_TRIES; end
    end
    if b.tries >= M.ESC_TRIES and (now - b.at >= M.STEP or now < b.at or not M.canInput()) then
        for entry, layer in pairs(b.layers) do M.mem.w8(entry + ah.LAYER, layer); end
        b.layers, M.held = {}, nil;
        if not b.said then b.said = true; debug.log('bazaar: the game\'s bazaar list did not shut: left shown'); end
        return;
    end
    M.held = M.LISTS;
    for entry, closing in pairs(up) do
        if not closing and b.layers[entry] == nil then
            local layer = r8(entry + ah.LAYER);
            if layer ~= ah.NO_LAYER then b.layers[entry] = layer; M.mem.w8(entry + ah.LAYER, ah.NO_LAYER); end
        end
    end
end

return M;
