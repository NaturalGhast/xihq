--[[
* XIHQ - gains: what you obtain (items, gil) and earn (EXP, limit, capacity, merit and job points, a level), for
* the pop-ups on the screen (windows/gains). Nothing is sent; only read.
*
* Items and gil, from the bags themselves: whatever adds to how many of an item you have, across every bag, is a
* gain (a drop won, a quest's reward, a purchase, a synthesis, a trade). A move between bags, a sort or a merge adds
* nothing. The slot packets (LandSandBoat; atom0s's XiPackets names):
*   0x01E in, a slot's count (GP_SERV_COMMAND_ITEM_NUM): +0x04 how many (u32), +0x08 the bag, +0x09 the slot.
*   0x01F in, a slot's item (GP_SERV_COMMAND_ITEM_LIST): +0x04 how many, +0x08 the item (u16), +0x0A bag, +0x0B slot.
*   0x020 in, a slot's item and its data (GP_SERV_COMMAND_ITEM_ATTR): +0x04 how many, +0x0C the item, +0x0E bag,
*     +0x0F slot.
*   0x01D in, the bags are up to date (GP_SERV_COMMAND_ITEM_SAME).
* What a slot held before is what the last packet for it said, else the client's memory (the packet isn't read in
* yet when the add-on sees it), so loading mid-session needs nothing. Gil is the inventory's slot 0 (item 0xFFFF).
* Changes are gathered for M.SETTLE seconds and only the net rises shown. Each zone-in sends the bags whole: nothing
* counts from 0x00A until the bags have been quiet a moment after 0x01D.
*
* Points, from the game's messages: 0x02D (GP_SERV_COMMAND_BATTLE_MESSAGE2: +0x04 actor, +0x08 target, +0x10 and
* +0x14 its numbers, +0x18 the message) and 0x029 (GP_SERV_COMMAND_BATTLE_MESSAGE: +0x04 actor, +0x08 target, +0x0C
* and +0x10 its numbers, +0x18 the message). Messages (msg_basic): 8, 105 EXP; 253 EXP chain (number 1 the EXP,
* number 2 the chain); 371 / 372 limit points (chain); 718 / 735 capacity points (chain); 50, 368 a merit point
* (number 1 the total); 719 a job point (the total); 9 a level. Only yours.
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = {
    list = {},        -- on screen, oldest first: { key, kind, id, amount, chain, total, born, at, text, sub }
    pending = {},     -- [item id] = net change not shown yet
    pendingAt = nil,  -- M.now() of the last slot change gathered
    slots = {},       -- [bag * 256 + slot] = { id, count }: what the packets last said
    loading = nil,    -- M.now() of the zone-in while the bags are being sent whole
    quietTo = nil,    -- after them: nothing counts until then (moved on by each slot packet)
    S = nil,          -- XIHQ's ui settings
};

M.MAX = 6;            -- rows on the screen at most (the oldest goes)
M.FOR = 4;            -- seconds a row stays (ui.gains_for)
M.FADE = 0.6;         -- of them, fading out
M.IN = 0.18;          -- seconds coming in
M.SETTLE = 0.35;      -- slot changes gathered this long
M.QUIET = 1.5;        -- after a zone-in's 0x01D, seconds without slot packets before gains count
M.LOAD_MAX = 20;      -- a zone-in's bags never wait longer than this
M.GIL = 0xFFFF;

-- message -> what it is; num: which of the packet's numbers is the amount (1 or 2), chain: which is the chain
M.MESSAGES = {
    [8]   = { kind = 'exp' },                  [105] = { kind = 'exp' },
    [253] = { kind = 'exp', chain = 2 },
    [371] = { kind = 'lp' },                   [372] = { kind = 'lp', chain = 2 },
    [718] = { kind = 'cp' },                   [735] = { kind = 'cp', chain = 2 },
    [50]  = { kind = 'merit', total = true },  [368] = { kind = 'merit', total = true },
    [719] = { kind = 'jp', total = true },
    [9]   = { kind = 'level', level = true },
};
-- each kind's setting (ui.<key>, on unless saved off)
M.SETTING = { item = 'gains_items', gil = 'gains_gil', exp = 'gains_exp', lp = 'gains_exp', cp = 'gains_exp',
    level = 'gains_exp', merit = 'gains_merits', jp = 'gains_merits' };
M.NAMES = { exp = 'EXP', lp = 'Limit Points', cp = 'Capacity Points' };

-- Seams (tests).
M.now = function () return os.clock(); end
M.myId = function ()
    local party = AshitaCore:GetMemoryManager():GetParty();
    return party and party:GetMemberServerId(0) or 0;
end
-- what the client has in a slot now: id, count (0, 0 when empty or unreadable)
M.memSlot = function (bag, slot)
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    local it = inv and inv:GetContainerItem(bag, slot);
    if not it or not it.Id or it.Id == 0 then return 0, 0; end
    return it.Id, it.Count or 0;
end
M.itemName = function (id) return require('modules.ui.game').itemName(id); end

local function log(...) if debug.on then debug.log(...); end end

---Whether a kind is shown (settings).
function M.wants(kind)
    local S = M.S;
    local key = M.SETTING[kind];
    if not (S and key) then return true; end
    return rawget(S, key) ~= false;
end

---Seconds a row stays.
function M.life()
    local v = tonumber(M.S and rawget(M.S, 'gains_for')) or M.FOR;
    return math.max(1, math.min(15, v));
end

---An amount with thousands separators: 12345 -> 12,345.
function M.commas(n)
    local t = tostring(math.max(0, math.floor(tonumber(n) or 0)));
    local out = t:reverse():gsub('(%d%d%d)', '%1,'):reverse();
    return (out:gsub('^,', ''));
end

-- a row's lines, made when it changes (never each frame)
local function words(e)
    local k = e.kind;
    if k == 'item' then
        local name = M.itemName(e.id);
        if not name or name == '' then name = 'Item ' .. e.id; end
        e.text = name;
        e.sub = e.amount > 1 and ('x' .. M.commas(e.amount)) or nil;
    elseif k == 'gil' then
        e.text, e.sub = M.commas(e.amount) .. ' gil', nil;
    elseif k == 'level' then
        e.text, e.sub = 'Level ' .. e.amount .. '!', nil;
    elseif k == 'merit' or k == 'jp' then
        local one = k == 'merit' and 'Merit point' or 'Job point';
        e.text = e.amount > 1 and ('+' .. e.amount .. ' ' .. one .. 's') or ('+1 ' .. one);
        e.sub = e.total and ('Total ' .. e.total) or nil;
    else
        e.text = '+' .. M.commas(e.amount) .. ' ' .. M.NAMES[k];
        e.sub = e.chain and e.chain > 0 and ('Chain #' .. e.chain) or nil;
    end
end
M.words = words;

---Adds a gain: merged into a row of the same thing still up (not fading), else a new row (the oldest dropped
---past M.MAX). kind: item, gil, exp, lp, cp, merit, jp, level. Returns the row (nil when not shown).
function M.add(kind, amount, o)
    if not M.wants(kind) then return nil; end
    amount = math.floor(tonumber(amount) or 0);
    if amount <= 0 then return nil; end
    o = o or {};
    local now = M.now();
    local key = kind == 'item' and o.id or kind;
    if kind ~= 'level' then
        for i = #M.list, 1, -1 do
            local e = M.list[i];
            if e.key == key and e.kind == kind and now - e.at < M.life() - M.FADE then
                e.amount = e.amount + amount;
                if o.chain then e.chain = o.chain; end
                if o.total then e.total = o.total; end
                e.at = now;
                words(e);
                return e;
            end
        end
    end
    local e = { key = key, kind = kind, id = o.id, amount = amount, chain = o.chain, total = o.total, born = now, at = now };
    words(e);
    M.list[#M.list + 1] = e;
    while #M.list > M.MAX do table.remove(M.list, 1); end
    return e;
end

---Rows over now go. Every frame (cheap: nothing made).
function M.expire(now)
    now = now or M.now();
    local life = M.life();
    local n = #M.list;
    local j = 0;
    for i = 1, n do
        local e = M.list[i];
        if now - e.at < life then j = j + 1; M.list[j] = e; end
    end
    for i = j + 1, n do M.list[i] = nil; end
end

---How strongly a row shows now (0-1), and how far it is still coming in (1 just come, 0 in place).
function M.phase(e, now, life)
    life = life or M.life();
    local age, left = now - e.born, life - (now - e.at);
    local a = 1;
    if age < M.IN then a = math.max(0, age / M.IN); end
    if left < M.FADE then a = math.min(a, math.max(0, left / M.FADE)); end
    local k = age < M.IN and (1 - age / M.IN) or 0;
    return a, k * k;
end

-- ---------------------------------------------------------------- the bags

local function settling(now)
    if M.loading then
        if now - M.loading < M.LOAD_MAX then return true; end
        M.loading = nil;
    end
    return M.quietTo ~= nil and now < M.quietTo;
end

---A slot now holds count of item id (0, 0: empty). The change to what you have is gathered.
function M.slot(bag, slot, id, count)
    local k = bag * 256 + slot;
    local was = M.slots[k];
    local oldId, oldCount;
    if was then oldId, oldCount = was[1], was[2];
    else
        local ok, a, b = pcall(M.memSlot, bag, slot);
        oldId, oldCount = ok and a or 0, ok and b or 0;
    end
    if id == nil then id = oldId; end   -- 0x01E: the count only
    if count == 0 then id = 0; end
    if id == 0 then count = 0; end
    if was then was[1], was[2] = id, count; else M.slots[k] = { id, count }; end
    local now = M.now();
    if settling(now) then
        if M.quietTo then M.quietTo = math.max(M.quietTo, now + M.QUIET); end
        return;
    end
    if oldId == id then
        if count ~= oldCount then M.pending[id] = (M.pending[id] or 0) + count - oldCount; end
    else
        if oldId ~= 0 and oldCount > 0 then M.pending[oldId] = (M.pending[oldId] or 0) - oldCount; end
        if id ~= 0 and count > 0 then M.pending[id] = (M.pending[id] or 0) + count; end
    end
    M.pendingAt = now;
end

---The gathered changes, once settled: each item you have more of, shown.
function M.flush(now)
    if not M.pendingAt then return; end
    now = now or M.now();
    if now - M.pendingAt < M.SETTLE then return; end
    M.pendingAt = nil;
    for id, d in pairs(M.pending) do
        if d > 0 then
            if id == M.GIL then M.add('gil', d);
            else M.add('item', d, { id = id }); end
            log('gains: %s +%d', id == M.GIL and 'gil' or ('item ' .. id), d);
        end
        M.pending[id] = nil;
    end
end

---A zone-in: the bags come whole again.
function M.zoned()
    M.slots, M.pending, M.pendingAt = {}, {}, nil;
    M.loading, M.quietTo = M.now(), nil;
end

-- ---------------------------------------------------------------- the messages

---A message packet's fields: actor, target, number 1, number 2, message.
function M.parseMessage(id, s)
    if id == 0x02D then
        return pkt.r32(s, 0x04), pkt.r32(s, 0x08), pkt.r32(s, 0x10), pkt.r32(s, 0x14), pkt.r16(s, 0x18) % 0x8000;
    end
    return pkt.r32(s, 0x04), pkt.r32(s, 0x08), pkt.r32(s, 0x0C), pkt.r32(s, 0x10), pkt.r16(s, 0x18) % 0x8000;
end

---A message: a gain when it's one of M.MESSAGES and yours.
function M.message(actor, target, n1, n2, msg)
    local m = M.MESSAGES[msg];
    if not m then return nil; end
    local okMe, me = pcall(M.myId);
    me = okMe and me or 0;
    if me == 0 or actor ~= me then return nil; end
    if target ~= 0 and target ~= me then return nil; end
    log('gains: message %d (%d, %d)', msg, n1, n2);
    if m.level then
        if n1 <= 0 or n1 > 99 then return nil; end
        return M.add('level', n1);
    elseif m.total then
        return M.add(m.kind, 1, { total = n1 > 0 and n1 or nil });
    end
    return M.add(m.kind, n1, { chain = m.chain and n2 or nil });
end

function M.packet_in(e)
    local s = e.data;
    if type(s) ~= 'string' then return; end
    local id = e.id;
    if id == 0x01E and #s >= 0x0A then
        M.slot(pkt.r8(s, 0x08), pkt.r8(s, 0x09), nil, pkt.r32(s, 0x04));
    elseif id == 0x01F and #s >= 0x0C then
        M.slot(pkt.r8(s, 0x0A), pkt.r8(s, 0x0B), pkt.r16(s, 0x08), pkt.r32(s, 0x04));
    elseif id == 0x020 and #s >= 0x10 then
        M.slot(pkt.r8(s, 0x0E), pkt.r8(s, 0x0F), pkt.r16(s, 0x0C), pkt.r32(s, 0x04));
    elseif id == 0x01D then
        if M.loading then M.loading, M.quietTo = nil, M.now() + M.QUIET; end
    elseif id == 0x00A then
        M.zoned();
    elseif (id == 0x02D or id == 0x029) and #s >= 0x1A then
        M.message(M.parseMessage(id, s));
    end
end

-- ---------------------------------------------------------------- each frame, and a look

---Every frame: settled bag changes shown, rows over gone.
function M.tick()
    local now = M.now();
    if M.quietTo and now >= M.quietTo and not M.loading then M.quietTo = nil; end
    M.flush(now);
    if #M.list > 0 then M.expire(now); end
end

---A few rows to look at (/xihq gains test).
function M.test()
    M.add('item', 1, { id = 4112 });
    M.add('item', 12, { id = 4509 });
    M.add('gil', 1250);
    M.add('exp', 312, { chain = 3 });
    M.add('cp', 900);
    M.add('merit', 1, { total = 12 });
end

---Clears what's shown and gathered (a character change).
function M.reset()
    M.list, M.pending, M.pendingAt = {}, {}, nil;
end

return M;
