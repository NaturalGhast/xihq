--[[
* XIHQ - guild shops (a crafting guild's merchant: Chomo Jinjahl at the Windurst cooking guild, say), through the
* game's own packets (atom0s's XiPackets), in XIHQ's Guild Shop window instead of the game's guildsho menu:
*
*   0x086 in    GUILD_OPEN: Stat u8 (0x04): 0 open, 1 closed (its hours), 2 closed for its holiday (the day), other:
*               shut; Time u32 (0x08): for 1 a bit per open hour (5..8 set: open 5:00, closes 9:00), for 2 the
*               weekday (0 Firesday); bit 31: a notice for a guild menu already up (the hour it closes), ignored
*               by the game with none up. Stat 0 is kept from the game while XIHQ's window is on, so its menu
*               doesn't come up; 1 and 2 go on to the game as well (it says so in the log, no menu).
*   0x0AB out   asks for what the guild sells (header only)       0x0AD out   asks for what it buys
*   0x083 in    what it sells, 0x085 in what it buys: 30 items of 8 bytes from 0x04 (item u16, its stock u8, the
*               most it holds u8, price i32: bit 31 set on one it buys, the game lists it only to one who has it);
*               count u8 (0xF4); flags u8 (0xF5): 0x40 a new list, 0x80 its last part
*   0x0AA out   buy: item u16 (0x04), 0 (0x06), count u8 (0x07)
*   0x0AC out   sell: item u16 (0x04), Inventory index u8 (0x06), count u8 (0x07)
*   0x082 in    bought, 0x084 in sold: item u16 (0x04; 0: refused), the guild's stock now u8 (0x06), Trade s8
*               (0x07): how many (below 0: only that many, the rest refused), 0 none; refused: -3 too soon, -5 a
*               rare item you have. The game puts its own line in the log for each (they go on to it).
*
* Item and gil safety: every buy and sale is asked (Yes / No) with its total; one at a time (nothing more is sent
* till the server answers, or M.WAIT passes and the lists are asked for again); checked again on Yes (open, price,
* stock, room, gil, the Inventory slot). The server's every refusal is said.
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = {
    enabled = false,   -- set by the UI (its windows on, and the guild setting)
    open = false,      -- XIHQ's window has a guild now (from its 0x086 till the window closes)
    status = nil,      -- 'open', 'closed' (its hours), 'holiday', 'gone' (zoned, shut)
    vendor = nil,      -- who runs it (the target when it opened)
    hours = nil,       -- { open, close } (Vana'diel hours) when known
    holiday = nil,     -- the weekday it closes (0 Firesday) when known
    buys = { items = {}, done = false, asked = nil },    -- what the guild sells (you buy): items[id] = { id, stock, max, price, order }
    sells = { items = {}, done = false, asked = nil },   -- what the guild buys (you sell): the same, and hidden
    ask = nil,         -- { kind 'buy'|'sell', id, n, price, total, index }: waiting for Yes / No
    pending = nil,     -- { kind, id, n, price, at, index }: sent, waiting for the server
    lastSend = nil,
    news = {},
    S = nil,           -- settings.ui (the hours learned, kept: ui.guild_hours[vendor])
    saved = nil,
    onOpen = nil,      -- the UI: open its window
};

-- The game's own guild menus (ROM/0/1.DAT): guildsho, then the list and count menus it shares with NPC shops.
-- Up only when XIHQ's window is off (its setting, or XIHQ's windows off): the player's choice (modules/ui/menugap).
M.NATIVE = { guildsho = true, shop = true, shopbuy = true, shopsell = true };

M.WAIT = 5;          -- seconds without an answer: said, and the lists asked for again
M.GAP = 1;           -- seconds between two sends at least (the server: -3, too soon)
M.LIST_AGAIN = 2;    -- seconds before a list is asked for again
M.MAX_N = 99;        -- the most in one go (count is a byte; the game's own count box stops at a stack)
M.DAYS = { [0] = 'Firesday', 'Earthsday', 'Watersday', 'Windsday', 'Iceday', 'Lightningday', 'Lightsday', 'Darksday' };

M.now = function () return os.clock(); end
M.itemName = function (id)
    local game = require('modules.ui.game');
    local r = game.itemRes(id);
    return r and game.text(r.Name) or ('Item ' .. tostring(id));
end
M.stackOf = function (id)
    local ok, r = pcall(function () return require('modules.ui.game').itemRes(id); end);
    return ok and r and tonumber(r.StackSize) or 1;
end
M.gil = function () return require('modules.ui.game').gil(); end
M.bag = function () return require('modules.ui.game').bagItems(0); end
M.vendorName = function () return require('modules.ui.shop').vendorName(); end
M.vanaHour = function ()
    local ok, h, _, day = pcall(function () return require('modules.ui.windows.minimap').vana(); end);
    if ok then return h, day; end
    return nil;
end

local function say(text, ok)
    table.insert(M.news, 1, { text = text, at = M.now(), ok = ok ~= false });
    while #M.news > 12 do table.remove(M.news); end
    debug.log('guild: %s', text);
end
M.say = say;

local function fmt(v)
    local s = tostring(math.floor(v or 0));
    while true do
        local r, k = s:gsub('^(-?%d+)(%d%d%d)', '%1,%2');
        s = r;
        if k == 0 then break; end
    end
    return s;
end
M.fmt = fmt;

local function counted(n, id)
    return ('%s%s'):format(n > 1 and (n .. ' ') or '', M.itemName(id));
end

-- ---------------------------------------------------------------- hours

---A 0x086 Time's open hours (bit h: open in hour h): open, close; nil when none or all.
function M.parseHours(t)
    t = bit.band(t or 0, 0x7FFFFFFF);
    local function on(h) return bit.band(t, bit.lshift(1, h % 24)) ~= 0; end
    local open;
    for h = 0, 23 do if on(h) and not on(h - 1) then open = h; break; end end
    if not open then return nil; end
    for k = 1, 24 do
        local h = (open + k) % 24;
        if not on(h) then return open, h; end
    end
    return nil;
end

---'5:00-20:00', or nil.
function M.hoursText(h)
    h = h or M.hours;
    if not h then return nil; end
    return ('%d:00-%d:00'):format(h[1], h[2]);
end

local function remember()
    local S, v = M.S, M.vendor;
    if type(S) ~= 'table' or not v or not M.hours then return; end
    local t = rawget(S, 'guild_hours');
    if type(t) ~= 'table' then S.guild_hours = {}; t = S.guild_hours; end
    local old = rawget(t, v);
    if type(old) == 'table' and old[1] == M.hours[1] and old[2] == M.hours[2] and old[3] == M.holiday then return; end
    t[v] = { M.hours[1], M.hours[2], M.holiday };
    if M.saved then pcall(M.saved); end
end

local function recall()
    local S, v = M.S, M.vendor;
    if type(S) ~= 'table' or not v then return; end
    local t = rawget(S, 'guild_hours');
    local h = type(t) == 'table' and rawget(t, v) or nil;
    if type(h) == 'table' and tonumber(h[1]) and tonumber(h[2]) then
        M.hours = M.hours or { tonumber(h[1]), tonumber(h[2]) };
        if M.holiday == nil then M.holiday = tonumber(h[3]); end
    end
end

---The line under the title: 'Open · 5:00-20:00 · closes in 3 h', 'Closed · opens at 5:00', ...
function M.statusLine()
    local hrs = M.hoursText();
    if M.status == 'open' then
        local h = M.vanaHour();
        local left = (h and M.hours) and ((M.hours[2] - h) % 24) or nil;
        if hrs and left and left > 0 then return ('Open %s (closes in %d h)'):format(hrs, left); end
        return hrs and ('Open %s'):format(hrs) or 'Open';
    elseif M.status == 'closed' then
        return hrs and ('Closed. Open %s.'):format(hrs) or 'Closed.';
    elseif M.status == 'holiday' then
        local day = M.holiday and M.DAYS[M.holiday];
        return day and ('Closed for its holiday (%s).'):format(day) or 'Closed for its holiday.';
    elseif M.status == 'gone' then
        return 'Shut. Talk to the guild again.';
    end
    return 'Closed.';
end

-- ---------------------------------------------------------------- the lists

---A list's items in the guild's order.
function M.list(which)
    local L = which == 'sell' and M.sells or M.buys;
    local out = {};
    for _, it in pairs(L.items) do out[#out + 1] = it; end
    table.sort(out, function (a, b) return a.order < b.order; end);
    return out;
end

---Asks for a list ('buy': what the guild sells; 'sell': what it buys) unless asked a moment ago. True when asked.
function M.askList(which, force)
    local L = which == 'sell' and M.sells or M.buys;
    if not M.open or M.status ~= 'open' then return false; end
    local now = M.now();
    if not force and L.asked and now - L.asked < M.LIST_AGAIN and now >= L.asked then return false; end
    L.asked = now;
    local id = which == 'sell' and 0x0AD or 0x0AB;
    local t = pkt.new(id, 0x04);
    return pkt.send(id, t, which == 'sell' and 'guild: what it buys' or 'guild: what it sells');
end

local function readList(L, s)
    local count, flags = pkt.r8(s, 0xF4), pkt.r8(s, 0xF5);
    if bit.band(flags, 0x40) ~= 0 then L.items, L.done, L.n = {}, false, 0; end
    L.n = L.n or 0;
    for i = 0, math.min(count, 30) - 1 do
        local o = 0x04 + i * 8;
        local id = pkt.r16(s, o);
        if id ~= 0 and id ~= 0xFFFF then
            local raw = pkt.r32(s, o + 4);
            local it = L.items[id];
            if not it then L.n = L.n + 1; it = { id = id, order = L.n }; L.items[id] = it; end
            it.stock, it.max = pkt.r8(s, o + 2), pkt.r8(s, o + 3);
            it.hidden = raw >= 0x80000000;
            it.price = it.hidden and raw - 0x80000000 or raw;
        end
    end
    if bit.band(flags, 0x80) ~= 0 then L.done = true; end
end

-- ---------------------------------------------------------------- buying and selling

---The Inventory stack to sell an item from: the biggest one not locked (in the bazaar, in use), or nil.
function M.slotFor(id)
    local best;
    for _, it in ipairs(M.bag()) do
        if it.id == id and it.index ~= 0 and (it.flags or 0) == 0 and (it.price or 0) == 0
                and (not best or it.count > best.count) then
            best = it;
        end
    end
    return best;
end

---How many you have of an item (all Inventory stacks, locked ones too).
function M.have(id)
    local n = 0;
    for _, it in ipairs(M.bag()) do if it.id == id then n = n + (it.count or 1); end end
    return n;
end

---The most of an item you could buy now (stock, a stack, gil), and why not when 0.
function M.buyMax(id)
    local it = M.buys.items[id];
    if not it then return 0, 'The guild does not sell that.'; end
    if (it.stock or 0) <= 0 then return 0, 'Out of stock.'; end
    local n = math.min(it.stock, M.MAX_N, math.max(1, M.stackOf(id)));
    if (it.price or 0) > 0 then
        local afford = math.floor((tonumber(M.gil()) or 0) / it.price);
        if afford <= 0 then return 0, 'Not enough gil.'; end
        n = math.min(n, afford);
    end
    return n;
end

---The most of an item you could sell now (that stack, the guild's room), and why not when 0.
function M.sellMax(id)
    local it = M.sells.items[id];
    if not it then return 0, 'The guild does not buy that.'; end
    local slot = M.slotFor(id);
    if not slot then
        return 0, M.have(id) > 0 and 'Yours is in your bazaar or in use.' or 'You have none.';
    end
    local room = (it.max or 0) - (it.stock or 0);
    if room <= 0 then return 0, 'The guild has all it will take of that.'; end
    return math.min(slot.count, room, M.MAX_N), nil, slot;
end

local function blocked()
    if not M.open then return 'No guild shop is open.'; end
    if M.status ~= 'open' then return M.statusLine(); end
    if M.pending then return 'Waiting for the guild to answer.'; end
    return nil;
end

---Asks before buying n of an item (the window's Buy, /xihq guild buy). True, or false and why.
function M.askBuy(id, n)
    local why = blocked();
    if why then return false, why; end
    local max;
    max, why = M.buyMax(id);
    if max <= 0 then return false, why; end
    n = math.floor(tonumber(n) or 1);
    if n < 1 then return false, 'Buy at least one.'; end
    if n > max then return false, ('You can buy at most %d.'):format(max); end
    local it = M.buys.items[id];
    M.ask = { kind = 'buy', id = id, n = n, price = it.price, total = it.price * n };
    return true;
end

---Asks before selling n of an item (the window's Sell, /xihq guild sell). True, or false and why.
function M.askSell(id, n)
    local why = blocked();
    if why then return false, why; end
    local max, slot;
    max, why, slot = M.sellMax(id);
    if max <= 0 then return false, why; end
    n = math.floor(tonumber(n) or 1);
    if n < 1 then return false, 'Sell at least one.'; end
    if n > max then return false, ('You can sell at most %d.'):format(max); end
    local it = M.sells.items[id];
    M.ask = { kind = 'sell', id = id, n = n, price = it.price, total = it.price * n, index = slot.index };
    return true;
end

---The question, as said: 'Buy 3 Rock Salt for 48 gil?'
function M.askText(a)
    a = a or M.ask;
    if not a then return nil; end
    return ('%s %s for %s gil?'):format(a.kind == 'buy' and 'Buy' or 'Sell', counted(a.n, a.id), fmt(a.total));
end

---No: the question is dropped.
function M.cancel() M.ask = nil; end

---Yes: checked again as things stand now, then sent. True, or false and why.
function M.confirm()
    local a = M.ask;
    M.ask = nil;
    if not a then return false, 'Nothing to confirm.'; end
    local why = blocked();
    if why then return false, why; end
    local now = M.now();
    if M.lastSend and now - M.lastSend < M.GAP and now >= M.lastSend then return false, 'A moment, then again.'; end
    local list = a.kind == 'buy' and M.buys or M.sells;
    local it = list.items[a.id];
    if not it or it.price ~= a.price then return false, 'The price changed. Look again.'; end
    local max, slot;
    if a.kind == 'buy' then max, why = M.buyMax(a.id); else max, why, slot = M.sellMax(a.id); end
    if max < a.n then return false, why or ('Only %d now.'):format(max); end
    if a.kind == 'sell' and (not slot or slot.index ~= a.index) then return false, 'Your Inventory changed. Look again.'; end
    local id = a.kind == 'buy' and 0x0AA or 0x0AC;
    local t = pkt.new(id, 0x08);
    pkt.u16(t, 0x04, a.id);
    pkt.u8(t, 0x06, a.kind == 'sell' and a.index or 0);
    pkt.u8(t, 0x07, a.n);
    if not pkt.send(id, t, ('guild: %s %d of %s for %d'):format(a.kind, a.n, M.itemName(a.id), a.total)) then
        return false, 'It could not be sent.';
    end
    M.lastSend = now;
    M.pending = { kind = a.kind, id = a.id, n = a.n, price = a.price, index = a.index, at = now };
    return true;
end

local function answered(kind, s)
    local id, stock, trade = pkt.r16(s, 0x04), pkt.r8(s, 0x06), pkt.s8(s, 0x07);
    local p = M.pending;
    if p and p.kind == kind then M.pending = nil; else p = nil; end
    local item = id ~= 0 and id or (p and p.id);
    local price = p and p.price or ((kind == 'buy' and M.buys or M.sells).items[item or 0] or {}).price;
    if id ~= 0 then
        for _, L in ipairs({ M.buys, M.sells }) do   -- the guild's stock of it, on both lists
            local it = L.items[id];
            if it then it.stock = stock; end
        end
    end
    if kind == 'buy' then
        if id == 0 then
            if trade == -3 then say('Too soon: wait a moment, then buy again.', false);
            elseif trade == -5 then say('You can only hold one of those.', false);
            else say('The guild would not sell that.', false); end
        elseif trade == 0 then
            say('Not bought: your Inventory is full or the guild is out of stock.', false);
        else
            local n = math.abs(trade);
            local paid = price and (' for %s gil'):format(fmt(price * n)) or '';
            say(('Bought %s%s.'):format(counted(n, id), paid));
            if trade < 0 then say('Only part of it: your Inventory filled up or the guild ran out.', false); end
        end
    else
        if id == 0 then
            say('The guild would not buy that.', false);
        elseif trade == 0 then
            say('Not sold: the guild has all it will take of that.', false);
        else
            local n = math.abs(trade);
            local got = price and (' for %s gil'):format(fmt(price * n)) or '';
            say(('Sold %s%s.'):format(counted(n, id), got));
            if trade < 0 then say('Only part of it: the guild filled up.', false); end
        end
    end
end

-- ---------------------------------------------------------------- the session

local function reset()
    M.buys = { items = {}, done = false, asked = nil };
    M.sells = { items = {}, done = false, asked = nil };
    M.ask, M.pending = nil, nil;
end

local function begin(status)
    local who = M.vendorName();
    local fresh = not M.open or M.status == 'gone' or (who ~= nil and who ~= M.vendor);
    if fresh then
        reset();
        M.vendor = who;
        M.hours, M.holiday = nil, nil;
    end
    M.open, M.status = true, status;
    recall();
    if fresh and M.onOpen then M.onOpen(); end
    return fresh;
end

---The window was closed: the guild is done with.
function M.close()
    M.open, M.status, M.ask = false, nil, nil;
end

---Every frame: an answer that never came is said, and the lists asked for again.
function M.tick()
    local p = M.pending;
    if p and (M.now() - (p.at or 0) > M.WAIT or M.now() < (p.at or 0)) then
        M.pending = nil;
        say(('No answer from the guild about the %s. Check your Inventory and gil.'):format(M.itemName(p.id)), false);
        M.askList('buy', true);
        M.askList('sell', true);
    end
end

function M.packet_in(e)
    local id = e.id;
    if id ~= 0x082 and id ~= 0x083 and id ~= 0x084 and id ~= 0x085 and id ~= 0x086 and id ~= 0x00A then return; end
    local s = e.data or '';
    if id == 0x00A then   -- a zone-in: the guild is left behind
        if M.open then M.status, M.ask, M.pending = 'gone', nil, nil; end
        return;
    end
    if id == 0x086 then
        local stat, time = pkt.r8(s, 0x04), pkt.r32(s, 0x08);
        local notice = time >= 0x80000000;   -- the hour it closes, for a guild menu already up
        if not M.enabled then
            if stat == 0 then
                local g = package.loaded['modules.ui.menugap'];   -- the game's own menu, by the player's choice
                if g and g.choose then pcall(g.choose); end
            end
            M.open = false;
            return;
        end
        if stat == 0 then
            e.blocked = true;   -- the game's guildsho stays shut: XIHQ's window instead
            begin('open');
            M.status = 'open';
            M.askList('buy', true);
            M.askList('sell', true);   -- (the game asks as its Sell opens; both now: the Sell tab is ready)
            debug.log('guild: open (%s)', tostring(M.vendor));
        elseif stat == 1 or stat == 2 then
            if notice and not M.open then return; end   -- (none up: the game ignores it too)
            local was = M.open and M.status;
            begin(stat == 1 and 'closed' or 'holiday');
            if stat == 1 then
                local o, c = M.parseHours(time);
                if o then M.hours = { o, c }; end
            else
                local day = bit.band(time, 0x7FFFFFFF);
                if day < 8 then M.holiday = day; end
            end
            remember();
            M.ask = nil;
            if was == 'open' then say(('The guild has closed. %s'):format(M.statusLine()), false);
            else say(M.statusLine(), false); end
        else
            if M.open then M.status, M.ask = 'gone', nil; end
        end
        return;
    end
    if id == 0x083 or id == 0x085 then
        if not M.open then return; end   -- (the game's own guild menu asked)
        e.blocked = true;
        readList(id == 0x085 and M.sells or M.buys, s);
        return;
    end
    -- 0x082 / 0x084: the answer; on to the game too (its line in the log)
    if not M.open and not M.pending then return; end
    answered(id == 0x082 and 'buy' or 'sell', s);
end

-- ---------------------------------------------------------------- /xihq guild

---The item (on a list) whose name is text (case ignored; a unique start will do), or nil and why.
function M.find(which, text)
    text = (text or ''):lower();
    if text == '' then return nil, 'Which item?'; end
    local hit, many;
    for _, it in ipairs(M.list(which)) do
        local n = M.itemName(it.id):lower();
        if n == text then return it; end
        if n:sub(1, #text) == text then many = hit ~= nil; hit = hit or it; end
    end
    if many then return nil, 'More than one item starts with that.'; end
    if not hit then return nil, which == 'sell' and 'The guild does not buy that.' or 'The guild does not sell that.'; end
    return hit;
end

---/xihq guild [buy|sell <n> <item>|yes|no]: what it said back.
function M.command(args)
    local what = (args[1] or ''):lower();
    if what == 'buy' or what == 'sell' then
        local n = tonumber(args[2]);
        local name = table.concat(args, ' ', n and 3 or 2);
        local it, why = M.find(what, name);
        if not it then return why; end
        local ok;
        if what == 'buy' then ok, why = M.askBuy(it.id, n or 1); else ok, why = M.askSell(it.id, n or 1); end
        if not ok then return why; end
        return M.askText() .. ' (/xihq guild yes|no)';
    elseif what == 'yes' then
        local ok, why = M.confirm();
        return ok and 'Sent.' or why;
    elseif what == 'no' then
        M.cancel();
        return 'Dropped.';
    end
    local okG, g = pcall(M.gil);
    local gil = okG and tonumber(g) and (' You have %s gil.'):format(fmt(g)) or '';
    if not M.open then return 'No guild shop is open.' .. gil; end
    return ('%s: %s. %d to buy, %d it buys.%s%s'):format(M.vendor or 'Guild', (M.statusLine():gsub('%.$', '')), #M.list('buy'),
        #M.list('sell'), M.pending and ' Waiting for an answer.' or '', gil);
end

return M;
