--[[
* XIHQ - item order in the bag windows, and the bag's Sort button.
*
* The server's sort (the client's 0x03A, LandSandBoat's GP_CLI_COMMAND_ITEM_STACK) only merges part stacks
* of one item into one another, in that bag; it never moves items. So every order here is XIHQ's view of the
* bag: the items stay in their slots. The server also drops a player who sends 4 of them inside a second
* (map.lua LIGHTLUGGAGE_BLOCK), so one goes out per click, and none within COOLDOWN of the last.
*
* Packet (8 bytes): header, then the bag at 0x04 (XiPackets: u32 Category; the server reads its low byte).
*
* Auto-stack (setting auto_stack, off at first): when a bag that can be sorted holds two part stacks of one item,
* and it has stayed as it is for QUIET seconds, the same packet goes out for it: never while fighting, zoning, in
* an event, a game menu or a trade, shop, synthesis, bazaar, auction, Delivery Box or Moogle window. It shares
* the Sort button's cooldown. Stacks the server leaves as they were aren't tried again until they change.
* A move into a bag (0x029, modules/ui/moogle) never adds to a stack there: the server puts it in a free slot. So
* with Auto-stack on, a bag something was just moved into is merged as soon as the item shows there, without the
* wait (M.moved). A Split's two stacks are left apart until they change.
* On the live game (lib/xifoworld.retail) it always waits QUIET, and goes no more than once in RETAIL_GAP seconds.
--]]

local M = {};

M.COOLDOWN = 2.0;   -- seconds between two sorts, any bag
M.AUTO = 'auto_stack';
M.QUIET = 4.0;      -- auto-stack: seconds a bag stays the same before its stacks are merged
M.POLL = 1.0;       -- auto-stack: how often the bags are looked at
M.ANSWER = 5.0;     -- auto-stack: seconds the server has to merge them before it counts as refused
M.SOON = 5.0;       -- auto-stack: seconds a moved item has to show in its bag to be merged at once
M.SOON_POLL = 0.25; -- auto-stack: how often the bags are looked at while a move is pending
M.RETAIL_GAP = 15;  -- auto-stack on the live game: seconds between two of its sorts (the Sort button: COOLDOWN)
M.SETTING = 'item_sort';
M.DESC = 'item_sort_desc';   -- the order turned round (the list view's column headers)
M.DEFAULT = 'type';

M.ORDERS = {
    { key = 'type',   label = 'Type' },
    { key = 'name',   label = 'Name' },
    { key = 'level',  label = 'Level' },
    { key = 'count',  label = 'Stack' },
    { key = 'newest', label = 'Newest' },
};
local VALID = {};
for _, o in ipairs(M.ORDERS) do VALID[o.key] = o; end

-- Bags the server sorts from anywhere; the Mog House's own only there (or with a moogle's bag window open).
M.ANYWHERE = { [0] = true, [5] = true, [6] = true, [7] = true, [8] = true, [10] = true, [11] = true, [12] = true,
    [13] = true, [14] = true, [15] = true, [16] = true };
M.MOG = { [1] = true, [2] = true, [4] = true, [9] = true };

-- Seams (tests set these).
M.now = function () return os.clock(); end
M.send = function (id, t, what) return require('modules.ui.pkt').send(id, t, what); end
M.inMogHouse = function ()
    local ok, z = pcall(require, 'modules.ui.zoning');
    return ok and z.mog == true;
end
M.mogBag = function ()   -- the bag a moogle's window has open, and whether it's look-only
    local ok, m = pcall(require, 'modules.ui.moogle');
    if not ok then return nil, false; end
    return m.bag, m.lookOnly == true;
end
M.inWorld = function () return require('modules.ui.game').me() ~= nil; end

M.last = -1e9;   -- when the last sort went out

---The chosen order's key, from the settings (a valid one; the default when unset).
M.PER = 'bag_sorts';   -- { [window id] = { order =, desc = } }: each window's own, once it has one

local function own(S, win)
    local per = S and win and rawget(S, M.PER);
    local t = type(per) == 'table' and rawget(per, win) or nil;
    return type(t) == 'table' and t or nil;
end

local function ownFor(S, win)   -- made as needed
    local per = rawget(S, M.PER);
    if type(per) ~= 'table' then per = {}; S[M.PER] = per; end
    local t = rawget(per, win);
    if type(t) ~= 'table' then t = {}; per[win] = t; end
    return t;
end

---The chosen order's key: a window's own (win: its id) if it has one, else the one for all (the default when unset).
function M.order(S, win)
    local t = own(S, win);
    local v = t and rawget(t, 'order');
    if VALID[v] then return v; end
    v = S and rawget(S, M.SETTING);
    return VALID[v] and v or M.DEFAULT;
end

function M.label(key) return (VALID[key] or VALID[M.DEFAULT]).label; end

---Keeps a new order in the settings.
function M.setOrder(S, key, saved, win)
    if not S or not VALID[key] then return; end
    if win then
        local t = ownFor(S, win);
        if rawget(t, 'order') == key and rawget(t, 'desc') ~= true then return; end
        t.order, t.desc = key, false;
    else
        if rawget(S, M.SETTING) == key and rawget(S, M.DESC) ~= true then return; end
        S[M.SETTING], S[M.DESC] = key, false;
    end
    if saved then saved(); end
end

---Whether the server would sort this bag now. False with a short reason.
function M.canSort(bag)
    if not M.inWorld() then return false, 'Not in the world.'; end
    if M.ANYWHERE[bag] then return true; end
    if M.MOG[bag] then
        local open, look = M.mogBag();
        if open == bag and look then return false, 'Look only.'; end
        if M.inMogHouse() or open == bag then return true; end
        return false, 'Only in your Mog House.';
    end
    return false, 'Can\'t be sorted.';
end

---Seconds left before the next sort may go out (0: now).
function M.wait()
    return math.max(0, M.COOLDOWN - (M.now() - M.last));
end

---The server's sort for a bag: one packet, never within COOLDOWN of the last. True when sent; else false, why.
function M.sort(bag)
    local ok, why = M.canSort(bag);
    if not ok then return false, why; end
    if M.wait() > 0 then return false, 'Wait a moment.'; end
    local pkt = require('modules.ui.pkt');
    local t = pkt.new(0x3A, 8);
    pkt.u8(t, 4, bag);
    M.last = M.now();
    if not M.send(0x3A, t, 'sort') then return false, 'Not sent.'; end
    return true;
end

-- ---------------------------------------------------------------- newest: when XIHQ first saw each item

M.seen = {};      -- 'bag:index:id' -> number, higher newer (0: there when the bag was first read)
M.firstAt = {};   -- bag -> when it was first read
M.SETTLE = 10;    -- seconds after a bag's first read that items still count as already there (it loads in parts)
local counter = 0;

---Notes when each item in list was first seen.
function M.stamp(list)
    local t = M.now();
    for _, it in ipairs(list) do
        local bag = it.bag or 0;
        M.firstAt[bag] = M.firstAt[bag] or t;
        local k = bag .. ':' .. (it.index or 0) .. ':' .. (it.id or 0);
        if not M.seen[k] then
            if t - M.firstAt[bag] < M.SETTLE then
                M.seen[k] = 0;
            else
                counter = counter + 1;
                M.seen[k] = counter;
            end
        end
    end
end

function M.reset()
    M.seen, M.firstAt, counter, M.last = {}, {}, 0, -1e9;
    M.watch, M.tried, M.lastPoll = {}, nil, -1e9;
    M.refused, M.kept, M.soon = {}, {}, {};
end

-- ---------------------------------------------------------------- the orders

local function level(it)
    local r = it.res;
    if not r or (r.Slots or 0) == 0 then return 0; end
    local il = tonumber(r.ItemLevel) or 0;
    if il > 0 then return 1000 + il; end   -- item level above any plain level
    return tonumber(r.Level) or 0;
end

local function newer(it)
    return M.seen[(it.bag or 0) .. ':' .. (it.index or 0) .. ':' .. (it.id or 0)] or 0;
end

-- The game's own order is the items' ids (they're numbered by kind); then bigger stacks first.
local function byType(a, b)
    if a.id ~= b.id then return (a.id or 0) < (b.id or 0); end
    if (a.count or 1) ~= (b.count or 1) then return (a.count or 1) > (b.count or 1); end
    return nil;
end

local LESS = {
    type = byType,
    name = function (a, b)
        local x, y = (a.name or ''):lower(), (b.name or ''):lower();
        if x ~= y then return x < y; end
        return byType(a, b);
    end,
    level = function (a, b)
        local x, y = level(a), level(b);
        if x ~= y then return x > y; end
        return byType(a, b);
    end,
    count = function (a, b)
        local x, y = a.count or 1, b.count or 1;
        if x ~= y then return x > y; end
        return byType(a, b);
    end,
    newest = function (a, b)
        local x, y = newer(a), newer(b);
        if x ~= y then return x > y; end
        -- both there from the start: by bag, then the later slot first (a consistent order, bags mixed or not)
        if (a.bag or 0) ~= (b.bag or 0) then return (a.bag or 0) < (b.bag or 0); end
        if (a.index or 0) ~= (b.index or 0) then return (a.index or 0) > (b.index or 0); end
        return nil;
    end,
};

---A copy of list in an order (stable: ties keep bag, then slot).
function M.desc(S, win)
    local t = own(S, win);
    if t and VALID[rawget(t, 'order')] then return rawget(t, 'desc') == true; end
    return S ~= nil and rawget(S, M.DESC) == true;
end

---Whether a list in this order and way runs high to low (Z-A): Level, Stack and Newest start high.
function M.down(key, desc)
    return (key == 'level' or key == 'count' or key == 'newest') ~= (desc == true);
end

---A column header clicked (the list view): its order, or the same one turned round. win: the window's own.
function M.byColumn(S, key, saved, win)
    if not S or not VALID[key] then return; end
    local order, desc = M.order(S, win), M.desc(S, win);
    if win then
        local t = ownFor(S, win);
        if order == key then t.order, t.desc = key, not desc; else t.order, t.desc = key, false; end
    elseif order == key then S[M.DESC] = not desc;
    else S[M.SETTING], S[M.DESC] = key, false; end
    if saved then saved(); end
end

function M.apply(list, key, desc)
    M.stamp(list);   -- always, so Newest knows what came in before it was picked
    local less = LESS[key] or LESS[M.DEFAULT];
    local out = {};
    for i, it in ipairs(list) do out[i] = it; end
    table.sort(out, function (a, b)
        local r = less(a, b);
        if r ~= nil then return r; end
        if (a.bag or 0) ~= (b.bag or 0) then return (a.bag or 0) < (b.bag or 0); end
        return (a.index or 0) < (b.index or 0);
    end);
    if desc then
        local n = #out;
        for i = 1, math.floor(n / 2) do out[i], out[n + 1 - i] = out[n + 1 - i], out[i]; end
    end
    return out;
end

---The dropdown's items.
function M.items(S)
    local out = { { head = 'Order (view)' } };
    for _, o in ipairs(M.ORDERS) do out[#out + 1] = { key = o.key, label = o.label }; end
    out[#out + 1] = { head = 'Stacks' };
    out[#out + 1] = { key = 'autostack', label = 'Auto-stack', note = M.autoOn(S) and 'On' or 'Off' };
    return out;
end

-- ---------------------------------------------------------------- auto-stack

M.watch = {};        -- bag -> { sig, since }: what it held when last looked at, and since when
M.tried = nil;       -- the last auto-stack sent: { bag, sig, at }
M.lastPoll = -1e9;
M.refused = {};      -- bag -> { [key] = true }: part stacks the server left as they were (key: M.partials' piece)
M.kept = {};         -- bag -> { [id] = { before, after, at } }: a Split's stacks, left apart until they change
M.soon = {};         -- bag -> { ids = { [id] = true }, at }: just moved into: merged once the item shows there
M.BAGS = { 0, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16, 1, 9, 2, 4 };
M.BUSY_WINDOWS = { 'trade', 'ptrade', 'shop', 'synth', 'bazaar', 'auction', 'delivery', 'moogle', 'mogstore' };

-- Seams (tests set these).
M.items_of = function (bag) return require('modules.ui.game').bagItems(bag); end
M.engaged = function ()
    local ok, r = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        local idx = mm:GetParty():GetMemberTargetIndex(0);
        return idx ~= 0 and mm:GetEntity():GetStatus(idx) == 1;
    end);
    return ok and r == true;
end
M.zoning = function ()
    local ok, z = pcall(require, 'modules.ui.zoning');
    return ok and (z.state == 'out' or z.state == 'loading');
end
M.gameBusy = function ()   -- an event, or a game menu that isn't the chat line or the command menu
    local ok, r = pcall(function ()
        local gs = require('lib.gamestate');
        return gs.event() or not gs.noMenu();
    end);
    return not ok or r == true;
end
M.windowOpen = function (id)
    local ok, r = pcall(function () return require('modules.ui.wm').isOpen(id); end);
    return ok and r == true;
end
M.trading = function ()
    local ok, p = pcall(require, 'modules.ui.ptrade');
    return ok and p.state ~= nil;
end
M.say = function (text) print('[XIHQ] ' .. text); end
M.retail = function () return require('lib.xifoworld').retail(); end

local function live()
    local ok, r = pcall(M.retail);
    return not ok or r ~= false;
end

function M.autoOn(S) return S ~= nil and rawget(S, M.AUTO) == true; end

function M.setAuto(S, on, saved)
    if not S then return; end
    S[M.AUTO] = on == true;
    if on then M.refused = {}; end
    if saved then saved(); end
end

---Why auto-stacking waits now (nil: it may go).
function M.busy()
    if not M.inWorld() then return 'not in the world'; end
    if M.zoning() then return 'zoning'; end
    if M.engaged() then return 'fighting'; end
    if M.gameBusy() then return 'a menu'; end
    if M.trading() then return 'trading'; end
    for _, id in ipairs(M.BUSY_WINDOWS) do
        if M.windowOpen(id) then return id; end
    end
    return nil;
end

-- A part stack the server's sort would take: it stacks, isn't full, isn't locked (bazaar, a trade).
local function part(it)
    local max = it.res and tonumber(it.res.StackSize) or 1;
    return max > 1 and (it.count or 1) < max and (it.flags or 0) == 0;
end

-- One item's part stacks in a list: 'id:slotxcount,...'.
local function idKey(list, id)
    local t = {};
    for _, it in ipairs(list) do
        if it.id == id and part(it) then t[#t + 1] = (it.index or 0) .. 'x' .. (it.count or 1); end
    end
    table.sort(t);
    return id .. ':' .. table.concat(t, ',');
end

---Whether the part stacks key names (one item's, in bag) are left as they are: the server refused them, or they
---are a Split's (until they change).
function M.skip(bag, id, key)
    if bag == nil then return false; end
    local r = M.refused[bag];
    if r and r[key] then return true; end
    local ks = M.kept[bag];
    local k = ks and ks[id];
    if not k then return false; end
    if not k.after then
        if key ~= k.before then k.after = key; end   -- the Split has landed
        return true;
    end
    if key == k.after then return true; end
    ks[id] = nil;   -- changed since: merged like any others
    return false;
end

-- By item: the part stacks the server would merge (two or more of one item), less those left as they are.
local function keysOf(list, bag)
    local by = {};
    for _, it in ipairs(list) do
        if part(it) then
            by[it.id] = by[it.id] or {};
            local t = by[it.id];
            t[#t + 1] = (it.index or 0) .. 'x' .. (it.count or 1);
        end
    end
    local out = {};
    for id, t in pairs(by) do
        if #t > 1 then
            table.sort(t);
            local key = id .. ':' .. table.concat(t, ',');
            if not M.skip(bag, id, key) then out[id] = key; end
        end
    end
    return out;
end

---The part stacks in a list that the server would merge: a key naming them ('' when none). bag: leaves out
---those the server refused there and a Split's.
function M.partials(list, bag)
    local keys = {};
    for _, k in pairs(keysOf(list, bag)) do keys[#keys + 1] = k; end
    table.sort(keys);
    return table.concat(keys, ';');
end

---An item was just moved (modules/ui/moogle.move): into another bag, that bag is merged as soon as it shows
---there; into its own (a Split), its two stacks are left apart.
function M.moved(it, to)
    if not it or it.id == nil or to == nil then return; end
    local t = M.now();
    if to == it.bag then
        M.kept[to] = M.kept[to] or {};
        M.kept[to][it.id] = { before = idKey(M.items_of(to), it.id), at = t };
        return;
    end
    local s = M.soon[to] or { ids = {} };
    s.ids[it.id], s.at = true, t;
    M.soon[to] = s;
end

-- Why a merge right after a move waits now (nil: it may go): the move was the player's, so only what the
-- server would refuse.
local function soonBusy()
    if not M.inWorld() then return 'not in the world'; end
    if M.zoning() then return 'zoning'; end
    if M.trading() then return 'trading'; end
    return nil;
end

---Each frame: looks at the bags now and then, and merges a bag's part stacks once it has stayed the same.
function M.tick(S)
    if not M.autoOn(S) then return; end
    local t = M.now();
    if t - M.lastPoll < (next(M.soon) and M.SOON_POLL or M.POLL) then return; end
    M.lastPoll = t;
    if live() then
        M.soon = {};   -- no merge right after a move: the usual wait
        if t - M.last < M.RETAIL_GAP then return; end
    end
    for _, ks in pairs(M.kept) do   -- a Split that never landed
        for id, k in pairs(ks) do
            if not k.after and t - k.at > M.SOON then ks[id] = nil; end
        end
    end
    -- the last one sent: the server merged them (they changed), or it didn't (then not those again)
    local tried = M.tried;
    if tried then
        local now = M.partials(M.items_of(tried.bag), tried.bag);
        if now ~= tried.sig then
            M.tried = nil;
        elseif t - tried.at >= M.ANSWER then
            M.tried = nil;
            local r = M.refused[tried.bag] or {};
            for key in tried.sig:gmatch('[^;]+') do r[key] = true; end
            M.refused[tried.bag] = r;
            return;
        else
            return;
        end
    end
    -- a bag something was just moved into: merged as soon as it shows there
    for bag, s in pairs(M.soon) do
        local hit = false;
        if M.canSort(bag) then
            local by = keysOf(M.items_of(bag), bag);
            for id in pairs(s.ids) do if by[id] then hit = true; end end
        end
        if hit and not soonBusy() and M.wait() == 0 then
            local sig = M.partials(M.items_of(bag), bag);
            if M.sort(bag) then
                M.tried = { bag = bag, sig = sig, at = t };
                M.soon[bag], M.watch[bag] = nil, nil;
            end
            return;
        elseif t - s.at > M.SOON then
            M.soon[bag] = nil;   -- nothing to merge it with (or not now): the usual wait
        end
    end
    if M.busy() then
        M.watch = {};   -- counted again from when it's over
        return;
    end
    for _, bag in ipairs(M.BAGS) do
        if M.canSort(bag) then
            local sig = M.partials(M.items_of(bag), bag);
            local w = M.watch[bag];
            if not w or w.sig ~= sig then
                M.watch[bag] = { sig = sig, since = t };
            elseif sig ~= '' and t - w.since >= M.QUIET and M.wait() == 0 then
                if M.sort(bag) then
                    M.tried = { bag = bag, sig = sig, at = t };
                    M.watch[bag] = nil;
                end
                return;   -- one bag at a time
            end
        end
    end
end

-- ---------------------------------------------------------------- the control: order dropdown, Sort button

---How wide the control is (dropdown, gap, button).
function M.width()
    local theme = require('modules.ui.theme');
    local W = require('modules.ui.widgets');
    local s = theme.s;
    local dw = 0;
    for _, o in ipairs(M.ORDERS) do dw = math.max(dw, W.measure(o.label, 14)); end
    return dw + 34 * s, 6 * s, W.measure('Sort', 13) + 26 * s;
end

---The order dropdown and the Sort button at x, y, h high (26 at 100%). id: unique per window. bag: the bag
---Sort merges. Returns the order's key and the width used.
function M.control(id, x, y, h, bag, S, saved, win)
    local imgui = require('imgui');
    local theme = require('modules.ui.theme');
    local W = require('modules.ui.widgets');
    local s = theme.s;
    local dw, gap, bw = M.width();
    local key = M.order(S, win);
    imgui.SetCursorScreenPos({ x, y + (h - 26 * s) / 2 });
    W.dropdown('##order' .. id, M.label(key), dw, M.items(S), key, function (k)
        if k == 'autostack' then M.setAuto(S, not M.autoOn(S), saved); else M.setOrder(S, k, saved, win); end
    end);
    if W.drop and W.drop.id == '##order' .. id then W.drop.w = math.max(W.drop.w or 0, 170 * s); end   -- room for notes
    -- the button: grey while the server wouldn't take it
    local dl = imgui.GetWindowDrawList();
    local bx, bh = x + dw + gap, 22 * s;
    local by = y + (h - bh) / 2;
    local ok, why = M.canSort(bag);
    local wait = M.wait();
    imgui.SetCursorScreenPos({ bx, by });
    local _, _, hover, down = W.hit('##sort' .. id, bw, bh);
    local live = ok and wait == 0;
    theme.pill(dl, bx, by, bx + bw, by + bh, live and (down and 'down' or (hover and 'hover' or nil)) or 'down');
    local lw, lh = W.measure('Sort', 13);
    W.text(dl, bx + (bw - lw) / 2, by + (bh - lh) / 2, 'Sort',
        live and (hover and theme.C.title or theme.C.text) or theme.C.dim, 13);
    if hover then
        local name = require('modules.ui.game').bagName(bag);
        W.tip({ { 'Sort', theme.C.title, 13 },
            { ok and ('Merges stacks in ' .. name .. '.') or why, ok and theme.C.dim or theme.C.bad, 12 } });
    end
    if imgui.IsItemClicked(0) and live then M.sort(bag); end
    return key, dw + gap + bw;
end

return M;
