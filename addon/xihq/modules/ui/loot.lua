--[[
* XIHQ - the treasure pool, for XIHQ's Treasure Pool window (windows/loot): what's in it, the time each item has
* left, your lot and the best lot so far. Lot and Pass go to the server as the game sends them; only ever when the
* player clicks (the window's buttons), never by themselves.
*
* The packets (LandSandBoat; atom0s's XiPackets names):
*   0x0D2 in, an item found (GP_SERV_COMMAND_TROPHY_LIST): +0x04 how many (u32), +0x08 the dropper's id, +0x0C gil,
*     +0x10 the item, +0x12 the dropper's index, +0x14 the pool slot (0-9), +0x15 Entry (0 a new drop; 1 an item
*     already in the pool, sent again when you join it or the party changes), +0x18 when it dropped.
*   0x0D3 in, a lot, a pass or the end of an item (GP_SERV_COMMAND_TROPHY_SOLUTION): +0x04 the best lotter's id,
*     +0x08 the id of who just lotted or passed, +0x0C / +0x0E the best lotter's index / lot, +0x10 / +0x12 the
*     lotter's index / lot (0xFFFF: passed), +0x14 the slot, +0x15 0 a lot or pass, anything else the item left
*     the pool (1 won, 2 won but couldn't be carried, 3 nobody lotted: lost), +0x16 the best lotter's name (16),
*     +0x26 the lotter's name (16).
*   0x041 out, lot (GP_CLI_COMMAND_TROPHY_ENTRY) and 0x042 out, pass (GP_CLI_COMMAND_TROPHY_ABSENCE): 8 bytes,
*     +0x04 the slot. The server rolls the lot (1-999) itself.
* The server's rules: an item stays 5 minutes, or until everyone in the pool has lotted or passed. A pool that's
* full (10) makes room for a new drop by giving out its oldest item that is neither Rare nor Ex (the oldest of any
* kind when all are): that one goes as the next item drops, whatever its time.
* The game prints the finds, lots and results in chat itself: XIHQ adds none.
*
* The client keeps the pool in memory too (Ashita's GetTreasurePoolItem): read when XIHQ loads mid-pool, and to
* let go of an item the packets missed.
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = {
    items = {},       -- [slot 0..9] = { slot, id, count, at (when it dropped, M.now's clock; nil unknown),
                      --   mine (nil undecided, a number your lot, M.PASSED), best, bestName, bestId,
                      --   who = { [name] = lot }, asked = { kind, t } (a click on its way) }
    fresh = nil,      -- M.now when the last new drop came
    note = nil,       -- { text, t, bad }: a click refused
    memOk = false,    -- the client's memory has agreed with the packets once (its pool can be trusted)
    missing = {},     -- [slot] = M.now since the memory hasn't had it
    gone = {},        -- [slot] = { id, t }: just left the pool (the memory may still have it a moment)
};

M.SLOTS, M.LIFE = 10, 300;
M.PASSED = 0xFFFF;
M.RARE, M.EX = 0x8000, 0x4000;
M.ASK_FOR = 3;          -- a click's answer waited for this long before it may be clicked again
M.GRACE = 2;            -- an item gone from the memory this long (seconds) is gone
M.LINGER = 3;           -- an item that left the pool isn't read back from the memory for this long
M.VANA = 1009810800;    -- Vana'diel's clock is the Unix one less this
M.OUT = { [1] = 'won', [2] = 'lost', [3] = 'lost' };

-- Seams (tests).
M.now = function () return os.clock(); end
M.unix = function () return os.time(); end
M.send = function (id, t, what) return pkt.send(id, t, what); end
M.myId = function ()
    local party = AshitaCore:GetMemoryManager():GetParty();
    return party and party:GetMemberServerId(0) or 0;
end
M.flags = function (id)
    local r = AshitaCore:GetResourceManager():GetItemById(id);
    return r and r.Flags or 0;
end
M.owned = function (id) return require('modules.ui.windows.itemtip').total(id); end
-- The client's pool: [slot] = { id, lot, best, bestName, dropTime } or false (empty); nil when unreadable.
M.memory = function ()
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    if not inv then return nil; end
    local out = {};
    for slot = 0, M.SLOTS - 1 do
        local it = inv:GetTreasurePoolItem(slot);
        if it and it.ItemId and it.ItemId ~= 0 and it.ItemId ~= 0xFFFF then
            out[slot] = { id = it.ItemId, count = it.Count, lot = it.Lot, best = it.WinningLot,
                bestName = it.WinningEntityName, dropTime = it.DropTime };
        else
            out[slot] = false;
        end
    end
    return out;
end
M.onDrop = nil;   -- fn(item): a new item came (the window opens)

local function log(...) if debug.on then debug.log(...); end end
local function say(text, bad) M.note = { text = text, t = M.now(), bad = bad }; end

function M.reset()
    local now = M.now();
    for slot, it in pairs(M.items or {}) do M.gone[slot] = { id = it.id, t = now }; end
    M.items, M.fresh, M.note, M.memOk, M.missing = {}, nil, nil, false, {};
end

-- ---------------------------------------------------------------- reading the packets

---0x0D2's fields.
function M.parseFind(s)
    return { count = pkt.r32(s, 0x04), dropper = pkt.r32(s, 0x08), gold = pkt.r16(s, 0x0C), id = pkt.r16(s, 0x10),
        slot = pkt.r8(s, 0x14), entry = pkt.r8(s, 0x15), start = pkt.r32(s, 0x18) };
end

---0x0D3's fields.
function M.parseLot(s)
    return { bestId = pkt.r32(s, 0x04), curId = pkt.r32(s, 0x08), bestLot = pkt.r16(s, 0x0E),
        curLot = pkt.r16(s, 0x12), slot = pkt.r8(s, 0x14), judge = pkt.r8(s, 0x15),
        bestName = pkt.str(s, 0x16, 16), curName = pkt.str(s, 0x26, 16) };
end

---How long ago (seconds) an item dropped, from a time the server or client gave: Unix or Vana'diel seconds.
---nil when it is neither (then its time isn't known).
function M.ageOf(t)
    if not t or t == 0 then return nil; end
    local u = M.unix();
    for _, base in ipairs({ u, u - M.VANA }) do
        local age = base - t;
        if age >= 0 and age <= M.LIFE then return age; end
    end
    return nil;
end

---An item found (0x0D2).
function M.found(f)
    if f.slot >= M.SLOTS or f.id == 0 or f.id == 0xFFFF then return; end
    local now = M.now();
    local old = M.items[f.slot];
    if f.entry ~= 0 and old and old.id == f.id then return; end   -- sent again: already known
    local at;
    if f.entry == 0 then at = now;
    else local age = M.ageOf(f.start); at = age and now - age or nil; end
    local it = { slot = f.slot, id = f.id, count = math.max(1, f.count or 1), at = at, who = {} };
    M.items[f.slot] = it;
    M.missing[f.slot], M.gone[f.slot] = nil, nil;
    log('loot: slot %d item %d%s', f.slot, f.id, f.entry == 0 and ' (new)' or ' (in the pool)');
    if f.entry == 0 then
        M.fresh = now;
        if M.onDrop then pcall(M.onDrop, it); end
    end
end

---A lot, a pass or an item's end (0x0D3).
function M.lotted(l)
    if l.slot >= M.SLOTS then return; end
    local it = M.items[l.slot];
    if l.judge ~= 0 then
        if it then log('loot: slot %d %s (%s)', l.slot, M.OUT[l.judge] or 'gone', l.bestName); end
        if it then M.gone[l.slot] = { id = it.id, t = M.now() }; end
        M.items[l.slot] = nil;
        M.missing[l.slot] = nil;
        return;
    end
    if not it then return; end
    if l.bestId ~= 0 and l.bestLot ~= 0 and l.bestLot ~= M.PASSED then
        it.best, it.bestName, it.bestId = l.bestLot, l.bestName, l.bestId;
    end
    if l.curName ~= '' then it.who[l.curName] = l.curLot; end
    local me = M.myId();
    if l.curId ~= 0 and l.curId == me then
        it.mine = l.curLot == M.PASSED and M.PASSED or l.curLot;
        it.asked = nil;
    end
end

function M.packet_in(e)
    local s = e.data;
    if type(s) ~= 'string' then return; end
    if e.id == 0x0D2 and #s >= 0x18 then M.found(M.parseFind(s));
    elseif e.id == 0x0D3 and #s >= 0x36 then M.lotted(M.parseLot(s));
    elseif e.id == 0x00B then M.reset();   -- leaving the zone leaves the pool
    end
end

-- ---------------------------------------------------------------- the client's memory

---Agrees with the client's pool (M.memory()): what XIHQ hadn't heard of is added (loaded mid-pool), what
---the client has let go of goes after M.GRACE seconds (only once the memory has been seen to agree). Sends nothing.
function M.sync(mem)
    if mem == nil then return; end
    local now = M.now();
    for slot = 0, M.SLOTS - 1 do
        local m, it = mem[slot], M.items[slot];
        if m then
            M.missing[slot] = nil;
            local left = M.gone[slot];
            if left and (now - left.t >= M.LINGER or left.id ~= m.id) then M.gone[slot], left = nil, nil; end
            if it and it.id == m.id then
                M.memOk = true;
            elseif it or left then
                it = nil;   -- the packets are newer: the client hasn't caught up yet
            else
                local age = M.ageOf(m.dropTime);
                it = { slot = slot, id = m.id, count = math.max(1, m.count or 1), at = age and now - age or nil, who = {} };
                M.items[slot] = it;
                log('loot: slot %d item %d (read from the client)', slot, m.id);
            end
            -- what the client knows of the lots, where the packets haven't said
            if it and it.mine == nil and m.lot and m.lot ~= 0 then it.mine = m.lot >= M.PASSED and M.PASSED or m.lot; end
            if it and it.best == nil and m.best and m.best ~= 0 and m.best ~= M.PASSED and (m.bestName or '') ~= '' then
                it.best, it.bestName = m.best, m.bestName;
            end
        elseif it and M.memOk then
            M.missing[slot] = M.missing[slot] or now;
            if now - M.missing[slot] >= M.GRACE then
                log('loot: slot %d gone from the client', slot);
                M.items[slot], M.missing[slot] = nil, nil;
            end
        end
    end
end

-- ---------------------------------------------------------------- what the window shows

function M.count()
    local n = 0;
    for _ in pairs(M.items) do n = n + 1; end
    return n;
end

---The items, oldest first (unknown times first, then by slot).
function M.list()
    local out = {};
    for _, it in pairs(M.items) do out[#out + 1] = it; end
    table.sort(out, function (a, b)
        local ta, tb = a.at or -math.huge, b.at or -math.huge;
        if ta ~= tb then return ta < tb; end
        return a.slot < b.slot;
    end);
    return out;
end

---Seconds an item has left (nil when its drop time isn't known).
function M.left(it, now)
    if not it.at then return nil; end
    return math.max(0, M.LIFE - ((now or M.now()) - it.at));
end

local function protected(it)
    local ok, f = pcall(M.flags, it.id);
    return ok and bit.band(tonumber(f) or 0, M.RARE + M.EX) ~= 0;
end

---With the pool full: the item the next drop pushes out (the oldest neither Rare nor Ex; else the oldest).
function M.nextOut()
    if M.count() < M.SLOTS then return nil; end
    local list = M.list();
    for _, it in ipairs(list) do if not protected(it) then return it; end end
    return list[1];
end

function M.rare(id)
    local ok, f = pcall(M.flags, id);
    return ok and bit.band(tonumber(f) or 0, M.RARE) ~= 0;
end

---Whether Lot can be clicked for an item, and why not.
function M.canLot(it)
    if not it then return false; end
    if it.mine == M.PASSED then return false, 'Passed'; end
    if it.mine then return false, 'Lotted'; end
    if it.asked and M.now() - it.asked.t < M.ASK_FOR then return false; end
    if M.rare(it.id) then
        local ok, n = pcall(M.owned, it.id);
        if ok and (n or 0) > 0 then return false, 'Rare: you have one'; end
    end
    return true;
end

---Whether Pass can be clicked (also after lotting: the game takes the lot back).
function M.canPass(it)
    if not it or it.mine == M.PASSED then return false; end
    if it.asked and M.now() - it.asked.t < M.ASK_FOR then return false; end
    return true;
end

-- ---------------------------------------------------------------- the player's clicks

---The 0x041 / 0x042 bytes for a slot.
function M.bytes(id, slot)
    local t = pkt.new(id, 8);
    pkt.u8(t, 4, slot);
    return t;
end

---Lot on an item (a click on its Lot). True when sent.
function M.lot(slot)
    local it = M.items[slot];
    local ok, why = M.canLot(it);
    if not ok then if why then say(why, true); end return false; end
    if not M.send(0x041, M.bytes(0x041, slot), 'lot') then return false; end
    it.asked = { kind = 'lot', t = M.now() };
    return true;
end

---Pass on an item (a click on its Pass). True when sent.
function M.pass(slot)
    local it = M.items[slot];
    if not M.canPass(it) then return false; end
    if not M.send(0x042, M.bytes(0x042, slot), 'pass') then return false; end
    it.asked = { kind = 'pass', t = M.now() };
    return true;
end

---Pass on every item not lotted or passed yet (a click on Pass All). How many were sent.
function M.passAll()
    local n = 0;
    for _, it in ipairs(M.list()) do
        if it.mine == nil and M.canPass(it) and M.pass(it.slot) then n = n + 1; end
    end
    return n;
end

-- ---------------------------------------------------------------- the game's own treasure pool

-- Its menus: the list (loot) and its Lot / Pass box (lootope). With XIHQ on they're never drawn (modules/ui
-- nativeHidden, from the first frame) and, should one get the focus (the game's main menu, a key XIHQ let
-- through), closed with an Esc the game reads, as the command menu is (modules/ui/cmdmenu, whose seams it uses):
-- XIHQ's window opens in its place. Classic mode leaves them be.
M.NATIVE = { loot = true, lootope = true };
M.RETRY, M.TRIES, M.AGAIN = 0.3, 6, 10;
M.sys = nil;            -- cmdmenu.sys when nil: on, menu, front, busy, esc
M.closing, M.gaveUp = nil, nil;
M.onNative = nil;       -- fn(): the game's pool came up (XIHQ's opens instead)

function M.closeNative()
    local s = M.sys or require('modules.ui.cmdmenu').sys;
    local now = M.now();
    local okM, m = pcall(s.menu);
    m = okM and m or '';
    if not s.on() or not M.NATIVE[m] then M.closing = nil; return; end
    if M.gaveUp and now - M.gaveUp < M.AGAIN then return; end
    if not M.closing then
        M.closing, M.gaveUp = { t = now - M.RETRY - 1, tries = 0 }, nil;
        log('loot: the game\'s treasure pool (%s) opened: closing it', m);
        if M.onNative then pcall(M.onNative); end
    end
    local c = M.closing;
    if c.tries >= M.TRIES then
        log('loot: the game\'s treasure pool would not close');
        M.closing, M.gaveUp = nil, now;
    elseif now - c.t >= M.RETRY and s.front() and not s.busy() then
        c.t = now;
        if pcall(s.esc) then c.tries = c.tries + 1; end
    end
end

---Every frame: the client's pool read (once a second; every frame while an item is going), the game's own
---pool kept shut.
M.readEvery, M.readAt = 1, nil;
function M.tick()
    local now = M.now();
    if not M.readAt or now - M.readAt >= M.readEvery or next(M.missing) then
        M.readAt = now;
        local ok, mem = pcall(M.memory);
        if ok then M.sync(mem); end
    end
    M.closeNative();
end

---Lot on every item not lotted or passed yet that can be lotted (a click on Lot All). How many were sent;
---a Rare item you already have is left (and said, when it's all there was).
function M.lotAll()
    local n, skipped = 0, 0;
    for _, it in ipairs(M.list()) do
        if it.mine == nil then
            local ok, why = M.canLot(it);
            if ok then
                if M.lot(it.slot) then n = n + 1; end
            elseif why then
                skipped = skipped + 1;
            end
        end
    end
    if n == 0 and skipped > 0 then say('Rare: you have one', true); end
    return n;
end

---Items Lot All would lot now.
function M.lottable()
    local n = 0;
    for _, it in pairs(M.items) do if it.mine == nil and M.canLot(it) then n = n + 1; end end
    return n;
end

---Items not lotted or passed yet.
function M.undecided()
    local n = 0;
    for _, it in pairs(M.items) do if it.mine == nil then n = n + 1; end end
    return n;
end

return M;
