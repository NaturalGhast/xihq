--[[
* XIHQ - what the windows show, read from the game: you, your party, your target, your bags and gear,
* the spells and abilities you know and their recasts. And the commands the windows send to act.
*
* Everything is read through Ashita's memory and resource managers. Calls that can fail (zoning, not
* logged in) are guarded so a window shows nothing rather than breaking.
--]]

local M = {};

local function mm() return AshitaCore:GetMemoryManager(); end
local function res() return AshitaCore:GetResourceManager(); end

M.JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG',
    'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' };
M.JOB_NAMES = { 'Warrior', 'Monk', 'White Mage', 'Black Mage', 'Red Mage', 'Thief', 'Paladin', 'Dark Knight',
    'Beastmaster', 'Bard', 'Ranger', 'Samurai', 'Ninja', 'Dragoon', 'Summoner', 'Blue Mage', 'Corsair',
    'Puppetmaster', 'Dancer', 'Scholar', 'Geomancer', 'Rune Fencer' };
function M.job(id) return M.JOBS[id or 0] or ''; end

---Text from a resource's name/description table (the client's language first).
---(Ashita gives these as userdata indexed like a table, from 1; the first entry is the client's language.)
local TEXT_KEYS = { 1, 2, 0 };
local function field(t, k) return t[k]; end
function M.text(t)
    local kind = type(t);
    if kind == 'string' then return t; end
    if kind ~= 'table' and kind ~= 'userdata' then return ''; end
    -- (no table or closures: asked for every item, spell and name drawn, a hundred times a frame and more)
    for i = 1, 3 do
        local ok, v = pcall(field, t, TEXT_KEYS[i]);
        if ok and type(v) == 'string' and v ~= '' then return v; end
    end
    return '';
end

-- ---------------------------------------------------------------- commands

---Sends a command as if typed (e.g. '/ma "Cure" <t>').
function M.run(cmd)
    AshitaCore:GetChatManager():QueueCommand(1, cmd);
end

---A short note in the chat log.
function M.say(msg)
    local okC, chat = pcall(require, 'chat');   -- Ashita's: the XIHQ tag in its colour, as /xihq's own lines
    if okC and type(chat) == 'table' and chat.header then
        local okP = pcall(function () print(chat.header('XIHQ'):append(chat.message(tostring(msg)))); end);
        if okP then return; end
    end
    print('[XIHQ] ' .. tostring(msg));
end

---Quotes a name for a command.
function M.q(name) return '"' .. tostring(name):gsub('"', '') .. '"'; end

-- Valid-target bits of spells, abilities and items.
M.T_SELF, M.T_PLAYER, M.T_PARTY, M.T_ALLY, M.T_NPC, M.T_ENEMY = 0x01, 0x02, 0x04, 0x08, 0x10, 0x20;

---The target to name for an action, from what it may be used on and what you have targeted.
function M.targetFor(targets, current)
    targets = targets or 0;
    local onlySelf = targets ~= 0 and bit.band(targets, bit.bnot(M.T_SELF)) == 0;
    if onlySelf then return '<me>'; end
    if bit.band(targets, M.T_ENEMY) ~= 0 then return '<t>'; end
    if current and current ~= 0 then return '<t>'; end
    if bit.band(targets, M.T_SELF) ~= 0 then return '<me>'; end
    return '<t>';
end

---Whether a target index is another player (PCs are 0x400..0x6FF; mobs and NPCs below, pets and trusts above).
function M.isPlayerIndex(i)
    return i ~= nil and i >= 0x400 and i < 0x700;
end

---The target to name for an item: an enemy only when it can be used on one, another player only when it can
---be used on players and a player is targeted; otherwise you.
function M.itemTarget(targets, current)
    targets = targets or 0;
    if bit.band(targets, M.T_ENEMY) ~= 0 then return '<t>'; end
    local others = bit.bor(M.T_PLAYER, M.T_PARTY, M.T_ALLY);
    if bit.band(targets, others) ~= 0 and M.isPlayerIndex(current) then return '<t>'; end
    if bit.band(targets, M.T_NPC) ~= 0 and current and current ~= 0 and not M.isPlayerIndex(current) then return '<t>'; end
    return '<me>';
end

---The command that uses an action. a: { kind = 'ma'|'ja'|'ws'|'pet'|'item'|'cmd', name, targets, text }
function M.command(a, current)
    if a.kind == 'cmd' then return a.text; end
    local verb = ({ ma = '/ma', ja = '/ja', ws = '/ws', pet = '/pet', item = '/item' })[a.kind];
    if not verb or not a.name or a.name == '' then return nil; end
    local tgt = (a.kind == 'ws' and '<t>') or (a.kind == 'item' and M.itemTarget(a.targets, current))
        or M.targetFor(a.targets, current);
    return ('%s %s %s'):format(verb, M.q(a.name), tgt);
end

-- /xihq debug: what an item or gear slot sent, and on what (the game makes the packet from the command).
local function logUse(cmd, cur)
    local ok, dbg = pcall(require, 'lib.debug');
    if ok and dbg and dbg.on then pcall(dbg.log, 'use: %s (target index %s)', tostring(cmd), tostring(cur)); end
end

function M.use(a)
    if a.kind == 'gs' then   -- a gear set: put on as the Gear Set List does
        local n = tonumber(a.id);
        if not n then return nil; end
        if not require('modules.ui.windows.gearsets').equip(n) then return nil; end
        return a.name or ('gear set ' .. n);
    end
    if a.kind == 'macro' then
        local m = M.macro(a.id);
        if not m then return nil; end
        local why = M.macroBlocked(a.id);
        local ml = require('modules.ui.macrolang');
        if why then
            ml.log(('macro: %s refused: %s'):format((m.name and m.name ~= '') and m.name or ('Macro ' .. a.id), why));
            M.say(why);
            return nil;
        end
        if not ml.start(a.id, a.args) then return nil; end
        M.macroRan[a.id] = M.now();
        return m.name or 'macro';
    end
    -- a pet move (a Blood Pact, a Ready move) or a summon, through the macro the Hotbars page names for it
    if not a.direct and (a.kind == 'pet' or a.kind == 'ma') then
        local okT, through = pcall(function () return require('modules.ui.macrolang').throughFor(a); end);
        if okT and through and M.macro(through) then
            return M.use({ kind = 'macro', id = through, args = { a.name } }) and a.name or nil;
        end
    end
    if a.kind == 'item' and a.id then
        local act, why = M.itemAction(a.id, true);
        if not act then M.say(why); logUse('none: ' .. tostring(why), 0); return nil; end
        if act == 'equip' then
            local cmd = M.equipCommand(M.slotFor(M.itemRes(a.id)), a.name or '');
            if cmd then M.run(cmd); end
            logUse(cmd, 0);
            return cmd;
        end
    end
    local cur = 0;
    pcall(function ()
        cur = require('lib.gametarget').target(mm():GetTarget());
    end);
    local cmd = M.command(a, cur);
    if cmd then M.run(cmd); end
    if a.kind == 'item' then logUse(cmd, cur); end
    return cmd;
end

-- ---------------------------------------------------------------- you

local readMe;
---You: { index, name, hp, hpMax, mp, mpMax, tp, hpp, mpp, job, level, sub, subLevel } or nil (kept for the frame
---while XIHQ draws, as M.party: the HUD asked dozens of times a frame).
function M.me()
    local v = M.frameKept('me', readMe);
    return v or nil;
end
readMe = function ()
    local p, party = mm():GetPlayer(), mm():GetParty();
    if not p or not party then return false; end
    local idx = party:GetMemberTargetIndex(0) or 0;
    if idx == 0 then return false; end
    return {
        index = idx,
        name = party:GetMemberName(0) or '',
        hp = party:GetMemberHP(0) or 0, hpMax = p:GetHPMax() or 0,
        mp = party:GetMemberMP(0) or 0, mpMax = p:GetMPMax() or 0,
        tp = party:GetMemberTP(0) or 0,
        hpp = party:GetMemberHPPercent(0) or 0, mpp = party:GetMemberMPPercent(0) or 0,
        job = p:GetMainJob() or 0, level = p:GetMainJobLevel() or 0,
        sub = p:GetSubJob() or 0, subLevel = p:GetSubJobLevel() or 0,
    };
end

M.STATS = { 'STR', 'DEX', 'VIT', 'AGI', 'INT', 'MND', 'CHR' };
M.ELEMENTS = { 'Fire', 'Ice', 'Wind', 'Earth', 'Lightning', 'Water', 'Light', 'Dark' };

function M.stats()
    local p = mm():GetPlayer();
    if not p then return nil; end
    local out = { base = {}, bonus = {}, resist = {} };
    for i = 1, 7 do
        out.base[i] = p:GetStat(i - 1) or 0;
        out.bonus[i] = p:GetStatModifier(i - 1) or 0;
    end
    for i = 1, 8 do out.resist[i] = p:GetResist(i - 1) or 0; end
    out.attack, out.defense = p:GetAttack() or 0, p:GetDefense() or 0;
    out.exp, out.expNeeded = p:GetExpCurrent() or 0, p:GetExpNeeded() or 0;
    out.merits, out.limit = p:GetMeritPoints() or 0, p:GetLimitPoints() or 0;
    return out;
end

---The n values of a list the SDK hands back, whatever it is (a Lua table counted from 0 or from 1, or an
---array it can index): { v1, ..., vn } in order, or nil when it can't be read.
local function indexOf(raw, i) return raw[i]; end
function M.listValues(raw, n)
    if raw == nil or type(raw) == 'number' or type(raw) == 'string' or type(raw) == 'boolean' then return nil; end
    -- (no closures: read for your statuses and the party's, several times a frame)
    local function at(i)
        local ok, v = pcall(indexOf, raw, i);
        if ok and v ~= nil then return tonumber(v); end
        return nil;
    end
    local from = at(0) ~= nil and 0 or 1;
    local out, any = {}, false;
    for i = 0, n - 1 do
        local v = at(from + i);
        out[i + 1] = v;
        if v ~= nil then any = true; end
    end
    if not any and type(raw) ~= 'table' then return nil; end
    return out;
end

---Your status effects: { id, ... } (255, 0 and -1 are empty slots). From the game's list (GetBuffs), else its
---status icons.
local readBuffs;
function M.buffs()
    return M.frameKept('buffs', readBuffs);
end
readBuffs = function ()
    local p = mm():GetPlayer();
    local out = {};
    if not p then return out; end
    local vals;
    for _, fn in ipairs({ 'GetBuffs', 'GetStatusIcons' }) do
        local ok, raw = pcall(function () return p[fn](p); end);
        vals = ok and M.listValues(raw, 32) or nil;
        if vals then break; end
    end
    if not vals then return out; end
    for i = 1, 32 do
        local id = vals[i];
        if id and id ~= 255 and id > 0 and id < 0x400 then out[#out + 1] = id; end
    end
    return out;
end

---A status's name ("Protect"), from the game's resources; '' when there is none.
function M.buffName(id)
    local ok, v = pcall(function () return res():GetString('buffs.names', id); end);
    if ok and type(v) == 'string' and v ~= '' then return v; end
    return '';
end

---What a status does ("Defense is enhanced."), from its icon's entry; '' when there is none.
function M.buffDesc(id)
    local ok, icon = pcall(function () return res():GetStatusIconById(id); end);
    if ok and icon then return M.text(icon.Description); end
    return '';
end

---Your own cast bar: fraction done (nil when not casting).
local lastCast = { pct = -1, at = 0 };
function M.castProgress()
    local cb = mm():GetCastBar();
    if not cb then return nil; end
    local pct = cb:GetPercent() or 0;
    local now = os.clock();
    if pct ~= lastCast.pct then lastCast.pct, lastCast.at = pct, now; end
    if pct > 0 and pct < 1 and now - lastCast.at < 0.6 then return pct; end
    return nil;
end

-- ---------------------------------------------------------------- party

---Your party (slots 0-5), or another party of the alliance (from, to: slots 6-11 or 12-17).
---Each: { slot, name, index, hp, mp, tp, hpp, mpp, job, level, sub, subLevel, here, zone, serverId, trust }.
-- ---------------------------------------------------------------- one frame's reads
-- The party, the alliance and your statuses are asked for many times a frame (the party list's height, whether
-- it shows, its rows, the menus...), each a few dozen calls into the game and new tables. While XIHQ's windows
-- draw (M.beginFrame .. M.endFrame, from ui.draw) the first answer is kept for the rest of the frame; outside
-- it every call reads anew. What is kept is shared: callers read it, never change it.
M.memo = nil;
function M.beginFrame()
    M.frameNo = (M.frameNo or 0) + 1;
    local m = M.memo or M.spareMemo or {};
    for k in pairs(m) do m[k] = nil; end
    M.memo, M.spareMemo = m, nil;
end
function M.endFrame()
    if M.memo then M.spareMemo = M.memo; end
    M.memo = nil;
end
---(for statuses and others) a value kept for this frame under key, made by make(...) the first time.
function M.frameKept(key, make, ...)
    local m = M.memo;
    if not m then return make(...); end
    local v = m[key];
    if v == nil then v = make(...); m[key] = v; end
    return v;
end

local function readParty(from, to)
    local party = mm():GetParty();
    local out = {};
    if not party then return out; end
    local myZone = party:GetMemberZone(0);
    for i = from or 0, to or 5 do
        if (party:GetMemberIsActive(i) or 0) ~= 0 then
            local name = party:GetMemberName(i) or '';
            if name ~= '' then
                out[#out + 1] = {
                    slot = i, name = name, index = party:GetMemberTargetIndex(i) or 0,
                    hp = party:GetMemberHP(i) or 0, mp = party:GetMemberMP(i) or 0, tp = party:GetMemberTP(i) or 0,
                    hpp = party:GetMemberHPPercent(i) or 0, mpp = party:GetMemberMPPercent(i) or 0,
                    job = party:GetMemberMainJob(i) or 0, level = party:GetMemberMainJobLevel(i) or 0,
                    sub = party:GetMemberSubJob(i) or 0, subLevel = party:GetMemberSubJobLevel(i) or 0,
                    here = party:GetMemberZone(i) == myZone, zone = party:GetMemberZone(i) or 0,
                    serverId = party:GetMemberServerId(i) or 0,
                };
                -- a Trust: an NPC (server ids of 0x1000000 and up are the zone's NPCs)
                out[#out].trust = out[#out].serverId >= 0x1000000;
            end
        end
    end
    return out;
end
local partyKeys = {};
function M.party(from, to)
    from, to = from or 0, to or 5;
    if not M.memo then return readParty(from, to); end
    local key = partyKeys[from * 64 + to];
    if not key then key = 'party' .. from .. ':' .. to; partyKeys[from * 64 + to] = key; end
    return M.frameKept(key, readParty, from, to);
end

---The other parties of your alliance: { { letter = 'B', members = { ... } }, { letter = 'C', ... } }, only
---those with someone in them.
local readAlliance;
function M.alliance()
    return M.frameKept('alliance', readAlliance);
end
readAlliance = function ()
    local out = {};
    for k, letter in ipairs({ 'B', 'C' }) do
        local members = M.party(k * 6, k * 6 + 5);
        if #members > 0 then out[#out + 1] = { letter = letter, members = members }; end
    end
    return out;
end

---Your party's leader's server id (0: none known).
function M.partyLeader()
    local ok, id = pcall(function () return mm():GetParty():GetAlliancePartyLeaderServerId1(); end);
    return ok and tonumber(id) or 0;
end

-- ---------------------------------------------------------------- target

-- (kept for the frame while XIHQ draws, as the party is: each hotbar and the target's windows ask; XIHQ only ever
-- changes the target by a command, run after the frame)
local function readTargetIndex() return require('lib.gametarget').target(mm():GetTarget()); end
function M.targetIndex()
    return M.frameKept('targetIndex', readTargetIndex);
end

local function readEntity(idx)
    local ent = mm():GetEntity();
    local name = ent:GetName(idx);
    if not name or name == '' then return false; end
    local spawn = ent:GetSpawnFlags(idx) or 0;
    local d = ent:GetDistance(idx) or 0;
    return {
        index = idx, name = name, hpp = ent:GetHPPercent(idx) or 0, spawn = spawn,
        dist = math.sqrt(math.max(0, d)), claim = ent:GetClaimStatus(idx) or 0,
        serverId = ent:GetServerId(idx) or 0, status = ent:GetStatus(idx) or 0,
        isMob = bit.band(spawn, 0x10) ~= 0, isPC = bit.band(spawn, 0x01) ~= 0,
        targets = (ent.GetTargetedIndex and ent:GetTargetedIndex(idx)) or 0,
    };
end

---An entity's facts (read-only: kept for the frame while XIHQ draws, the HUD asks for its target's several times).
function M.entity(idx)
    if not idx or idx == 0 then return nil; end
    return M.frameKept(idx, readEntity, idx) or nil;
end

-- ---------------------------------------------------------------- items

M.BAGS = {
    { id = 0, name = 'Inventory' }, { id = 5, name = 'Satchel' }, { id = 6, name = 'Sack' }, { id = 7, name = 'Case' },
    { id = 8, name = 'Wardrobe' }, { id = 10, name = 'Wardrobe 2' }, { id = 11, name = 'Wardrobe 3' },
    { id = 12, name = 'Wardrobe 4' }, { id = 1, name = 'Mog Safe', home = true }, { id = 9, name = 'Mog Safe 2', home = true },
    { id = 2, name = 'Storage', home = true }, { id = 4, name = 'Mog Locker', home = true },
    { id = 3, name = 'Temporary' },
};

local BAG_NAME = {};
for _, b in ipairs(M.BAGS) do BAG_NAME[b.id] = b.name; end
for i = 13, 16 do BAG_NAME[i] = BAG_NAME[i] or ('Wardrobe ' .. (i - 8)); end

---A bag's name (Inventory, Wardrobe 2, ...).
function M.bagName(id) return BAG_NAME[id] or ('Bag ' .. tostring(id)); end

-- Equipment slots, as the game numbers them and as /equip names them.
M.SLOTS = {
    [0] = { key = 'main', label = 'Main' }, { key = 'sub', label = 'Sub' }, { key = 'range', label = 'Ranged' },
    { key = 'ammo', label = 'Ammo' }, { key = 'head', label = 'Head' }, { key = 'body', label = 'Body' },
    { key = 'hands', label = 'Hands' }, { key = 'legs', label = 'Legs' }, { key = 'feet', label = 'Feet' },
    { key = 'neck', label = 'Neck' }, { key = 'waist', label = 'Waist' }, { key = 'ear1', label = 'Ear 1' },
    { key = 'ear2', label = 'Ear 2' }, { key = 'ring1', label = 'Ring 1' }, { key = 'ring2', label = 'Ring 2' },
    { key = 'back', label = 'Back' },
};
-- Bags gear can be put on from.
M.EQUIP_BAGS = { [0] = true, [8] = true, [10] = true, [11] = true, [12] = true, [13] = true, [14] = true, [15] = true, [16] = true };

function M.bagSize(bag)
    local inv = mm():GetInventory();
    if not inv then return 0, 0; end
    local max = inv:GetContainerCountMax(bag) or 0;
    return inv:GetContainerCount(bag) or 0, max;
end

-- An item's resource and name never change in a session: read once for each id (the inventory read its whole bag,
-- each frame, with both).
local itemResKept, itemNameKept = {}, {};
function M.itemRes(id)
    if not id or id == 0 or id == 65535 then return nil; end
    local r = itemResKept[id];
    if r == nil then
        r = res():GetItemById(id) or false;
        itemResKept[id] = r;
    end
    return r or nil;
end
---An item's name ('' unknown), as M.text(M.itemRes(id).Name), kept.
function M.itemName(id)
    local n = itemNameKept[id];
    if n == nil then
        local r = M.itemRes(id);
        n = r and M.text(r.Name) or '';
        if id ~= nil then itemNameKept[id] = n; end
    end
    return n;
end
---Forgets what was kept of items (tests change the resources).
function M.forgetItems() itemResKept, itemNameKept = {}, {}; end

---Items in a bag: { bag, index, id, count, name, res }.
function M.bagItems(bag)
    local inv = mm():GetInventory();
    local out = {};
    if not inv then return out; end
    local max = inv:GetContainerCountMax(bag) or 0;
    for i = 1, max do
        local it = inv:GetContainerItem(bag, i);
        if it and it.Id ~= 0 and it.Id ~= 65535 then
            local r = M.itemRes(it.Id);
            local nm = r and M.itemName(it.Id) or '';
            out[#out + 1] = { bag = bag, index = i, id = it.Id, count = it.Count or 1, flags = it.Flags or 0,
                price = it.Price or 0, name = r and nm or ('Item ' .. it.Id), res = r };
        end
    end
    return out;
end

function M.gil()
    local inv = mm():GetInventory();
    local it = inv and inv:GetContainerItem(0, 0);
    return it and it.Count or 0;
end

local readEquipped;
local equippedKeys = {};
---What is in an equipment slot: { id, bag, index, name, res } or nil (kept for the frame while XIHQ draws).
function M.equipped(slot)
    if not M.memo or type(slot) ~= 'number' then return readEquipped(slot) or nil; end
    local key = equippedKeys[slot];
    if not key then key = 'equipped' .. slot; equippedKeys[slot] = key; end
    return M.frameKept(key, readEquipped, slot) or nil;
end
readEquipped = function (slot)
    local inv = mm():GetInventory();
    if not inv then return false; end
    local eq = inv:GetEquippedItem(slot);
    if not eq or not eq.Index or eq.Index == 0 then return false; end
    local bag = bit.rshift(bit.band(eq.Index, 0xFF00), 8);
    local index = bit.band(eq.Index, 0xFF);
    local it = inv:GetContainerItem(bag, index);
    if not it or it.Id == 0 or it.Id == 65535 then return false; end
    local r = M.itemRes(it.Id);
    return { id = it.Id, bag = bag, index = index, name = r and M.text(r.Name) or '', res = r };
end

---True when an item can go in an equipment slot for your job and level.
function M.fits(r, slot, job, level)
    if not r or (r.Slots or 0) == 0 then return false; end
    if bit.band(r.Slots, bit.lshift(1, slot)) == 0 then return false; end
    if job and job > 0 and (r.Jobs or 0) ~= 0 and bit.band(r.Jobs, bit.lshift(1, job)) == 0 then return false; end
    if level and (r.Level or 0) > level then return false; end
    return true;
end

---Gear you could put in a slot now, from the bags you can equip from.
function M.candidates(slot)
    local me = M.me();
    local out, seen = {}, {};
    for bag in pairs(M.EQUIP_BAGS) do
        local _, max = M.bagSize(bag);
        if max > 0 then
            for _, it in ipairs(M.bagItems(bag)) do
                if M.fits(it.res, slot, me and me.job, me and me.level) and not seen[it.name] then
                    seen[it.name] = true;
                    out[#out + 1] = it;
                end
            end
        end
    end
    table.sort(out, function (a, b)
        local la, lb = a.res and a.res.Level or 0, b.res and b.res.Level or 0;
        if la ~= lb then return la > lb; end
        return a.name < b.name;
    end);
    return out;
end

---What you're wearing, by where it is: [bag * 1000 + index] = equipment slot.
function M.equippedSet()
    local set = {};
    for slot = 0, 15 do
        local e = M.equipped(slot);
        if e then set[e.bag * 1000 + e.index] = slot; end
    end
    return set;
end

---Everything in your equip bags that goes in a slot, wearable or not: items with .fits (your job and level
---can wear it) and .worn (the slot it's in now, if any). Wearable first, then by level.
function M.gearFor(slot)
    local me = M.me();
    local worn = M.equippedSet();
    local out = {};
    for bag in pairs(M.EQUIP_BAGS) do
        local _, max = M.bagSize(bag);
        if max > 0 then
            for _, it in ipairs(M.bagItems(bag)) do
                local r = it.res;
                if r and (r.Slots or 0) ~= 0 and bit.band(r.Slots, bit.lshift(1, slot)) ~= 0 then
                    it.fits = M.fits(r, slot, me and me.job, me and me.level);
                    it.worn = worn[it.bag * 1000 + it.index];
                    out[#out + 1] = it;
                end
            end
        end
    end
    table.sort(out, function (a, b)
        if a.fits ~= b.fits then return a.fits; end
        local la, lb = a.res.Level or 0, b.res.Level or 0;
        if la ~= lb then return la > lb; end
        return a.name < b.name;
    end);
    return out;
end

---What can be done with an item now: 'equip', 'use', or nil, and why not (a short sentence) when nil.
function M.action(it, worn)
    local r = it and it.res;
    if not r then return nil, nil; end
    local slot = M.slotFor(r);
    if slot then
        if worn then return 'unequip'; end
        local me = M.me();
        if not M.fits(r, slot, me and me.job, nil) then return nil, "Your job can't wear this."; end
        if me and (r.Level or 0) > me.level then return nil, ('Needs level %d.'):format(r.Level); end
        if not M.EQUIP_BAGS[it.bag] then return nil, 'Move it to your inventory or a wardrobe to wear it.'; end
        return 'equip';
    end
    if M.usable(r) then
        if it.bag ~= 0 and it.bag ~= 3 then return nil, 'Move it to your inventory to use it.'; end
        return 'use';
    end
    return nil, nil;
end

---The first equipment slot an item goes in (nil: not gear).
function M.slotFor(r)
    if not r or (r.Slots or 0) == 0 then return nil; end
    for s = 0, 15 do if bit.band(r.Slots, bit.lshift(1, s)) ~= 0 then return s; end end
    return nil;
end

function M.equipCommand(slot, name)
    local s = M.SLOTS[slot];
    if not s then return nil; end
    return ('/equip %s %s'):format(s.key, M.q(name));
end

---Sends the game's equip request (0x050): this piece (bag, index) into this slot; index 0 takes the slot off.
---It names the exact piece, where /equip takes the first of that name. True if it went.
function M.equipPacket(slot, bag, index)
    return require('modules.ui.pkt').send(0x50, { 0x50, 0x04, 0x00, 0x00, index or 0, slot, bag or 0, 0x00 },
        ('equip bag %d index %d in slot %d'):format(bag or 0, index or 0, slot)) == true;
end

---Puts a piece on (into slot, or the first slot it goes in).
function M.equipItem(it, slot)
    slot = slot or M.slotFor(it.res);
    if not slot then return; end
    if it.bag and it.index and M.equipPacket(slot, it.bag, it.index) then return; end
    M.run(M.equipCommand(slot, it.name));
end

---Takes off what is in a slot.
function M.unequip(slot)
    if not M.SLOTS[slot] then return; end
    if not M.equipPacket(slot, 0, 0) then M.run(('/equip %s'):format(M.SLOTS[slot].key)); end
end

---True when this piece can go in this slot at all (whatever your job or level).
function M.goesIn(r, slot)
    return r ~= nil and (r.Slots or 0) ~= 0 and bit.band(r.Slots, bit.lshift(1, slot)) ~= 0;
end

M.RACES = { 'Hume', 'Hume', 'Elvaan', 'Elvaan', 'Tarutaru', 'Tarutaru', 'Mithra', 'Galka' };
M.GENDER = { 'Male', 'Female', 'Male', 'Female', 'Male', 'Female', 'Female', 'Male' };
M.NATIONS = { [0] = "San d'Oria", 'Bastok', 'Windurst' };

local function str(table, id)
    for _, name in ipairs({ table .. '.names', table }) do
        local ok, v = pcall(function () return AshitaCore:GetResourceManager():GetString(name, id); end);
        if ok and type(v) == 'string' and v ~= '' then return v; end
    end
    return nil;
end

---Who you are, beyond job and level: race, nation, rank, title (each nil when it can't be read).
function M.profile()
    local out = {};
    pcall(function ()
        local p = mm():GetPlayer();
        local idx = mm():GetParty():GetMemberTargetIndex(0);
        local race = idx and idx > 0 and mm():GetEntity():GetRace(idx) or 0;
        if M.RACES[race] then out.race, out.gender = M.RACES[race], M.GENDER[race]; end
        local n = p:GetNation();
        out.nation = M.NATIONS[n];
        local rank = p:GetRank();
        if rank and rank > 0 then out.rank = rank; end
        local t = p:GetTitle();
        if t and t > 0 then out.title = str('titles', t); end
    end);
    return out;
end

---A weapon's damage and delay, read from its description (nil when it has none).
function M.weaponStats(r)
    if not r then return nil; end
    local d = M.text(r.Description);
    local dmg = d:match('DMG:%s*(%d+)');
    local delay = d:match('Delay:%s*(%d+)');
    if not dmg then return nil; end
    return tonumber(dmg), tonumber(delay);
end

-- Item types (resource Type) that /item uses.
local USABLE = { [7] = true };   -- usable items; medicines, food and scrolls are type 7 in the resources
M.FLAG_CANUSE = 0x0200;          -- the items' "can use" flag (0x0400 is "can trade to an NPC")
function M.usable(r)
    if not r then return false; end
    if USABLE[r.Type or 0] then return true; end
    if r.Flags and bit.band(r.Flags, M.FLAG_CANUSE) ~= 0 then return true; end
    return M.charged(r);
end

---Gear with charges (Warp Ring, Instant Reraise items...): equipped first, then used with /item while worn.
function M.charged(r)
    return r ~= nil and (r.MaxCharges or 0) > 0 and (r.Slots or 0) ~= 0;
end

---Whether you are wearing an item (by id).
function M.wearing(id)
    for slot = 0, 15 do
        local e = M.equipped(slot);
        if e and e.id == id then return true; end
    end
    return false;
end

---What a hotbar slot with an item does: 'equip' (gear; gear with charges until it is worn), 'use' (/item), or
---nil and why not (none left; gear not in your inventory or wardrobes).
function M.itemAction(id, fresh)
    local r = M.itemRes(id);
    if M.slotFor(r) then
        if M.charged(r) and M.wearing(id) then
            if M.itemTimers().empty(id) then return nil, 'No charges left.'; end
            return 'use';
        end
        if M.itemCount(id, fresh) == 0 then return nil, 'Not in your inventory or wardrobes.'; end
        return 'equip';
    end
    if M.itemCount(id, fresh) == 0 then return nil, 'None left.'; end
    return 'use';
end

---The timers of gear you use (modules/ui/itemrecast).
function M.itemTimers() return require('modules.ui.itemrecast'); end

---Why an item on a hotbar can't be used now (nil: it can).
function M.itemBlocked(id)
    local act, why = M.itemAction(id);
    if act then return nil; end
    return why;
end

-- ---------------------------------------------------------------- what you know

local SPELL_TYPES = { [1] = 'White Magic', [2] = 'Black Magic', [3] = 'Summoning Magic', [4] = 'Ninjutsu',
    [5] = 'Songs', [6] = 'Blue Magic', [7] = 'Geomancy' };
M.SPELL_TYPES = SPELL_TYPES;
local PET_TYPES = { [2] = true, [6] = true, [10] = true, [18] = true };   -- as modules/ui/actcats: Ready too

---Spells you can cast now (main or support job), by type.
function M.spells()
    local p = mm():GetPlayer();
    local out = {};
    if not p then return out; end
    local job, lvl, sub, slvl = p:GetMainJob() or 0, p:GetMainJobLevel() or 0, p:GetSubJob() or 0, p:GetSubJobLevel() or 0;
    for id = 1, 0x400 do
        if p:HasSpell(id) then
            local s = res():GetSpellById(id);
            local name = s and M.text(s.Name) or '';
            if s and name ~= '' and SPELL_TYPES[s.Type or 0] then
                local lv = s.LevelRequired;
                local need, from;
                if lv then
                    local m = lv[job + 1];
                    if m and m > 0 and m < 255 and lvl >= m then need, from = m, job; end
                    local sm = sub > 0 and lv[sub + 1];
                    if not need and sm and sm > 0 and sm < 255 and slvl >= sm then need, from = sm, sub; end
                else
                    need, from = 0, job;
                end
                if need then
                    out[#out + 1] = { kind = 'ma', id = id, name = name, level = need, job = from, type = s.Type, element = s.Element,
                        mp = s.ManaCost or 0, targets = s.Targets or 0, cast = (s.CastTime or 0) / 4,
                        recastDelay = (s.RecastDelay or 0) / 4, desc = M.text(s.Description) };
                end
            end
        end
    end
    table.sort(out, function (a, b) if a.type ~= b.type then return a.type < b.type; end return a.level < b.level or (a.level == b.level and a.name < b.name); end);
    return out;
end

---Job abilities and pet commands you have now.
function M.abilities()
    local p = mm():GetPlayer();
    local out, seen = {}, {};
    if not p then return out; end
    for idx = 0x200, 0x600 do
        local a = res():GetAbilityById(idx);
        local name = a and M.text(a.Name) or '';
        if a and name ~= '' and not seen[name] and a.Type ~= 3 and a.Type ~= 4 then
            local known = p:HasAbility(a.Id) or (p.HasPetCommand and p:HasPetCommand(a.Id));
            if known then
                seen[name] = true;
                out[#out + 1] = { kind = PET_TYPES[a.Type or 0] and 'pet' or 'ja', id = a.Id, name = name,
                    targets = a.Targets or 0, timer = a.RecastTimerId, tp = a.TPCost or 0, mp = a.ManaCost or 0,
                    element = a.Element, desc = M.text(a.Description) };
            end
        end
    end
    table.sort(out, function (a, b) if a.kind ~= b.kind then return a.kind < b.kind; end return a.name < b.name; end);
    return out;
end

---Weapon skills you have now.
function M.weaponSkills()
    local p = mm():GetPlayer();
    local out, seen = {}, {};
    if not p then return out; end
    for id = 1, 0x1FF do
        if p:HasAbility(id) then
            local a = res():GetAbilityById(id);
            local name = a and M.text(a.Name) or '';
            if a and a.Type == 3 and name ~= '' and not seen[name] then
                seen[name] = true;
                out[#out + 1] = { kind = 'ws', id = id, name = name, targets = a.Targets or 0x20, element = a.Element,
                    desc = M.text(a.Description) };
            end
        end
    end
    table.sort(out, function (a, b) return a.name < b.name; end);
    return out;
end

-- ---------------------------------------------------------------- general actions and macros

-- What everyone can do, as FFXIV's "General" actions: each is a command.
M.GENERAL = {
    { name = 'Attack', text = '/attack <t>', desc = 'Draw your weapon and attack your target.' },
    { name = 'Ranged Attack', text = '/ra <t>', desc = 'Shoot or throw at your target with your ranged weapon.' },
    { name = 'Rest', text = '/heal', desc = 'Sit and rest to recover HP and MP faster (again to stand).' },
    { name = 'Check', text = '/check <t>', desc = 'How tough your target is, or what a player is wearing.' },
    { name = 'Assist', text = '/assist <t>', desc = 'Target what your target is targeting.' },
    { name = 'Follow', text = '/follow <t>', desc = 'Follow your target.' },
    { name = 'Lock On', text = '/lockon <t>', desc = 'Keep facing your target.' },
    { name = 'Trade', text = '/trade <t>', desc = 'Open a trade with your target.' },
    { name = 'Sit', text = '/sit', desc = 'Sit down.' },
    { name = 'Dismount', text = '/dismount', desc = 'Get off your chocobo or mount.' },
};
for k, g in ipairs(M.GENERAL) do g.kind, g.id = 'cmd', k; end

M.S = nil;   -- XIHQ's ui settings (macros live in S.macros), set by ui.init

-- Macros: S.macros['m' .. id] = { name, text, folder, job }, as many as you make (ids only grow, so a hotbar
-- slot keeps pointing at its macro). Folders are yours: S.macro_folders lists them in order; a macro in no
-- folder (or one since deleted) is in M.NO_FOLDER, shown first. job: the job it belongs to (a job id), or nil
-- for any job; with the hotbars' support job option on, a macro of your support job follows it as that job's
-- actions do (modules/ui/hotbars.lua). Its own rules, all optional: tip (its tooltip's text), mp and tp (it
-- isn't run with less), cooldown (seconds after it runs before it runs again) and follow (it also waits on
-- the recasts of the spells and abilities its lines use). sc: what it does in a skillchain, for the hotbars'
-- highlight (modules/ui/skillchain): 'lines' (its first /ws or /ma line), 'p:Fusion' (as a weapon skill with
-- that property), 'e:Fire' (it bursts that element).
M.NO_FOLDER = 'General';

function M.macro(n)
    local t = M.S and M.S.macros;
    return t and rawget(t, 'm' .. tostring(n)) or nil;
end

function M.setMacro(n, m)
    M.S.macros = M.S.macros or {};
    M.S.macros['m' .. n] = m;
end

---Your folders, in order, M.NO_FOLDER first.
function M.macroFolders()
    local out, seen = { M.NO_FOLDER }, { [M.NO_FOLDER] = true };
    for _, f in ipairs(M.S and M.S.macro_folders or {}) do
        if type(f) == 'string' and f ~= '' and not seen[f] then seen[f] = true; out[#out + 1] = f; end
    end
    return out;
end

---Every macro: { id, name, text, folder }, by folder (in folder order), then by name.
---A macro renamed: the other macros' calls to old now call new (none when another macro still has the old
---name). How many lines changed.
function M.renameMacroCalls(old, new, selfId)
    old, new = tostring(old or ''), tostring(new or '');
    if old == '' or new == '' or old:lower() == new:lower() then return 0; end
    local list = M.macroList();
    for _, m in ipairs(list) do
        if m.id ~= selfId and m.name:lower() == old:lower() then return 0; end
    end
    local ml = require('modules.ui.macrolang');
    local total = 0;
    for _, e in ipairs(list) do
        local m = e.id ~= selfId and M.macro(e.id);
        if m and m.text then
            local text, k = ml.renameCalls(m.text, old, new);
            if k > 0 then m.text = text; total = total + k; end
        end
    end
    if total > 0 then
        M.nowCache = {};
        if M.saved then M.saved(); end
    end
    return total;
end

function M.macroList()
    local order = {};
    for i, f in ipairs(M.macroFolders()) do order[f] = i; end
    local out = {};
    for k, m in pairs(M.S and M.S.macros or {}) do
        local id = type(k) == 'string' and tonumber(k:match('^m(%d+)$'));
        if id and type(m) == 'table' then
            local folder = order[m.folder] and m.folder or M.NO_FOLDER;
            out[#out + 1] = { id = id, name = (m.name and m.name ~= '') and m.name or ('Macro ' .. id), text = m.text or '',
                folder = folder, job = M.macroJob(m) };
        end
    end
    table.sort(out, function (a, b)
        if a.folder ~= b.folder then return order[a.folder] < order[b.folder]; end
        if a.name:lower() ~= b.name:lower() then return a.name:lower() < b.name:lower(); end
        return a.id < b.id;
    end);
    return out;
end

---A new, empty macro in a folder; returns its id.
function M.newMacro(folder)
    local top = 0;
    for k in pairs(M.S.macros or {}) do
        local id = type(k) == 'string' and tonumber(k:match('^m(%d+)$'));
        if id and id > top then top = id; end
    end
    -- never an id used before: a hotbar slot left pointing at a deleted macro mustn't wake up as another
    local id = math.max(top, tonumber(rawget(M.S, 'macro_next')) or 0) + 1;
    M.S.macro_next = id;
    M.setMacro(id, { name = '', text = '', folder = folder ~= M.NO_FOLDER and folder or nil });
    return id;
end

function M.deleteMacro(id) M.setMacro(id, nil); end

---The job a macro belongs to (a job id), or nil: any job.
function M.macroJob(m)
    local j = type(m) == 'table' and tonumber(rawget(m, 'job'));
    return (j and M.JOBS[j]) and j or nil;
end

M.now = function () return os.clock(); end
M.macroRan = {};   -- [id] = M.now() when it last ran (from a hotbar or Actions), this session

local function amount(m, k)
    local v = type(m) == 'table' and tonumber(rawget(m, k));
    return (v and v > 0) and v or 0;
end

---A macro's rules: { mp, tp, cooldown, follow, tip } (0 / false / nil: none).
function M.macroRules(m)
    local tip = type(m) == 'table' and rawget(m, 'tip');
    return { mp = amount(m, 'mp'), tp = amount(m, 'tp'), cooldown = amount(m, 'cooldown'), range = amount(m, 'range'),
        follow = type(m) == 'table' and rawget(m, 'follow') == true, tip = (type(tip) == 'string' and tip ~= '') and tip or nil };
end

-- Your spells and abilities by name (for a macro's lines), made again every few seconds.
local byName = { at = -100, ma = {}, ab = {} };
M.VERBS = { ma = 'ma', magic = 'ma', song = 'ma', ninjutsu = 'ma', ja = 'ab', jobability = 'ab', pet = 'ab',
    ws = 'ab', weaponskill = 'ab' };

function M.actionByName(class, name)
    if M.now() - byName.at > 5 then
        byName = { at = M.now(), ma = {}, ab = {} };
        for _, a in ipairs(M.spells()) do byName.ma[a.name:lower()] = a; end
        for _, a in ipairs(M.abilities()) do byName.ab[a.name:lower()] = a; end
        for _, a in ipairs(M.weaponSkills()) do byName.ab[a.name:lower()] = byName.ab[a.name:lower()] or a; end
    end
    return byName[class] and byName[class][tostring(name):lower()];
end
function M.forgetNames() byName.at = -100; end

---The spells and abilities you have that a macro's lines use (/ma "Cure" <t>, /ja Provoke <t>, ...).
function M.macroActions(text)
    local out = {};
    for line in tostring(text or ''):gmatch('[^\r\n]+') do
        local verb, rest = line:match('^%s*/(%a+)%s+(.+)$');
        local class = verb and M.VERBS[verb:lower()];
        if class then
            local name = rest:match('^"([^"]+)"') or rest:match('^(%S+)');
            local a = name and M.actionByName(class, name);
            if a then out[#out + 1] = a; end
        end
    end
    return out;
end

-- What each macro would do now (its lines resolved: modules/ui/macrolang), kept a moment: [id] = { at, actions,
-- why (where it would stop), rows }.
M.nowCache = {};
M.NOW_FOR = 0.25;

---What macro id would do if pressed now: { actions = { action, ... } (the spells and abilities it would use),
---why (where it would stop, or nil), rows (Preview's) }.
function M.macroNow(id)
    local c = M.nowCache[id];
    local t = M.now();
    if c and t - c.at >= 0 and t - c.at < M.NOW_FOR then return c; end
    local m = M.macro(id);
    c = { at = t, actions = {}, rows = {} };
    M.nowCache[id] = c;   -- (first: a macro calling back into this one, with its recasts followed, finds it)
    if m then
        local ml = require('modules.ui.macrolang');
        local ok, p = pcall(ml.preview, m.text or '', (m.name ~= '' and m.name) or ('Macro ' .. id), id);
        local okB, e = pcall(ml.blocking, m.text or '', id);
        if okB and e then c.why, c.blocked = ('line %d: %s.'):format(e.n, e.msg), true; end
        if ok and p then
            c.why, c.rows = c.why or p.why, p.rows;
            for _, r in ipairs(p.rows) do
                local a = r.action;
                if not a then
                    local verb, rest = (r.cmd or ''):match('^/(%a+)%s+(.+)$');
                    local class = verb and M.VERBS[verb:lower()];
                    local name = class and (rest:match('^"([^"]+)"') or rest:match('^(.-)%s+<') or rest);
                    a = name and M.actionByName(class, name);
                    if not a and verb and verb:lower() == 'item' then   -- gear with a timer (/item "Warp Ring" <me>)
                        local nm = rest:match('^"([^"]+)"') or rest:match('^(.-)%s+<') or rest;
                        local okI, iid = pcall(function () return M.itemTimers().idByName(nm); end);
                        if okI and iid then a = { kind = 'item', id = iid, name = nm }; end
                    end
                    if not a and verb and verb:lower() == 'pet' and name then
                        local okP, e = pcall(function () return require('modules.ui.pethotbar').abilities().byName[name]; end);
                        if okP and e then a = { kind = 'pet', id = e.id, name = e.name, timer = e.timer }; end
                    end
                end
                if a then c.actions[#c.actions + 1] = a; end
            end
        end
    end
    M.nowCache[id] = c;
    return c;
end

---Your target's distance in yalms, or nil with none.
function M.targetDistance()
    local okE, e = pcall(function () return M.entity(M.targetIndex()); end);
    return okE and e and e.dist or nil;
end

---Whether a macro's Range rule rules out your target now (none: not out of range): distance, range.
function M.macroOutOfRange(id)
    local m = M.macro(id);
    local range = m and amount(m, 'range') or 0;   -- (each macro slot, each frame: no table of its rules)
    if range <= 0 then return nil; end
    local d = M.targetDistance();
    if d and d > range then return d, range; end
    return nil;
end

---Seconds until a macro can run again: its own cooldown, and (follow) its actions' recasts.
function M.macroRecast(id)
    local m = M.macro(id);
    if not m then return 0; end
    local cooldown = amount(m, 'cooldown');   -- (each macro slot, each frame: no table of its rules)
    local left = 0;
    local ran = M.macroRan[id];
    if cooldown > 0 and ran then left = math.max(0, cooldown - (M.now() - ran)); end
    if type(m) == 'table' and rawget(m, 'follow') == true then
        for _, a in ipairs(M.macroNow(id).actions) do
            local ok, t = pcall(M.recast, a);
            if ok and t > left then left = t; end
        end
    end
    return left;
end

---Seconds until the gear with a timer a macro uses (/item "Warp Ring" <me>) can be used: shown on its slot,
---whether it waits on its actions' recasts or not.
function M.macroItemWait(id)
    local left = 0;
    for _, a in ipairs(M.macroNow(id).actions) do
        if a.kind == 'item' then
            local ok, t = pcall(M.recast, a);
            if ok and t > left then left = t; end
        end
    end
    return left;
end

---Why a macro can't run now (a line to say), or nil.
function M.macroBlocked(id)
    local m = M.macro(id);
    if not m then return nil; end
    local name = (m.name and m.name ~= '') and m.name or ('Macro ' .. id);
    local r = M.macroRules(m);
    local okB, e = pcall(require('modules.ui.macrolang').blocking, m.text or '', id);
    if okB and e then return ('%s: line %d: %s.'):format(name, e.n, e.msg); end
    local wait = M.macroRecast(id);
    if wait > 0 then return ('%s is not ready (%s).'):format(name, require('modules.ui.widgets').fmtTime(wait)); end
    local me = (r.mp > 0 or r.tp > 0) and M.me() or nil;
    if me and r.mp > 0 and (me.mp or 0) < r.mp then return ('Not enough MP for %s (%d).'):format(name, r.mp); end
    if me and r.tp > 0 and (me.tp or 0) < r.tp then return ('Not enough TP for %s (%d).'):format(name, r.tp); end
    if M.macroOutOfRange(id) then return ('Target out of range for %s.'):format(name); end
    return nil;
end

---Adds a folder; false when the name is empty or taken.
function M.addFolder(name)
    name = tostring(name or ''):gsub('^%s+', ''):gsub('%s+$', '');
    for _, f in ipairs(M.macroFolders()) do if f:lower() == name:lower() then return false; end end
    if name == '' then return false; end
    M.S.macro_folders = M.S.macro_folders or {};
    table.insert(M.S.macro_folders, name);
    return true;
end

---Renames a folder (its macros go with it); false when the new name is empty or taken.
function M.renameFolder(old, new)
    new = tostring(new or ''):gsub('^%s+', ''):gsub('%s+$', '');
    if old == M.NO_FOLDER or new == '' then return false; end
    for _, f in ipairs(M.macroFolders()) do if f ~= old and f:lower() == new:lower() then return false; end end
    for i, f in ipairs(M.S.macro_folders or {}) do if f == old then M.S.macro_folders[i] = new; end end
    for _, m in pairs(M.S.macros or {}) do if type(m) == 'table' and m.folder == old then m.folder = new; end end
    return true;
end

---Deletes a folder; its macros move to M.NO_FOLDER (none is lost).
function M.deleteFolder(name)
    if name == M.NO_FOLDER then return; end
    local keep = {};
    for _, f in ipairs(M.S.macro_folders or {}) do if f ~= name then keep[#keep + 1] = f; end end
    M.S.macro_folders = keep;
    for _, m in pairs(M.S.macros or {}) do if type(m) == 'table' and m.folder == name then m.folder = nil; end end
end

---Moves a folder up (-1) or down (1) the list.
function M.moveFolder(name, dir)
    local list = M.S.macro_folders or {};
    for i, f in ipairs(list) do
        local j = i + dir;
        if f == name and j >= 1 and j <= #list then list[i], list[j] = list[j], list[i]; return; end
    end
end

-- Commands waiting their turn: { at = os.clock() time, cmd }.
M.pending = {};

---Splits a macro into commands and waits: "/wait 2" (or "<wait 2>" at a line's end) holds the rest.
function M.macroSteps(text)
    local steps, delay = {}, 0;
    for line in (tostring(text or '') .. '\n'):gmatch('(.-)\r?\n') do
        line = line:gsub('^%s+', ''):gsub('%s+$', '');
        local w = line:match('^/wait%s+([%d%.]+)$');
        if w then
            delay = delay + (tonumber(w) or 0);
        elseif line ~= '' then
            local inlineWait = line:match('<wait%s+([%d%.]+)>%s*$');
            line = line:gsub('%s*<wait%s+[%d%.]+>%s*$', '');
            steps[#steps + 1] = { delay = delay, cmd = line };
            if inlineWait then delay = delay + (tonumber(inlineWait) or 0); end
        end
    end
    return steps;
end

---Runs a macro now, whatever its rules say (the editor's and Actions' Run).
function M.runMacroId(id)
    return require('modules.ui.macrolang').start(id);
end

---Sends a text's lines on their waits (no directives: XIHQ's own lines are macrolang's, by id).
function M.runMacro(text)
    local now = os.clock();
    local steps = M.macroSteps(text);
    for _, st in ipairs(steps) do
        if st.delay <= 0 then M.run(st.cmd); else M.pending[#M.pending + 1] = { at = now + st.delay, cmd = st.cmd }; end
    end
    return #steps;
end

---Sends the commands whose wait is over (every frame).
function M.tick()
    pcall(function () require('modules.ui.casting').tick(); end);   -- the recasts your spells really get
    pcall(function () require('modules.ui.macrolang').tick(); end);   -- macros running
    if #M.pending == 0 then return; end
    local now, keep = os.clock(), {};
    for _, p in ipairs(M.pending) do
        if now >= p.at then M.run(p.cmd); else keep[#keep + 1] = p; end
    end
    M.pending = keep;
end

-- The longest real recast (two-hour abilities, with room). Longer is not a countdown: the game reports
-- nonsense for abilities you can't use yet (Astral Flow at level 1 showed 93028 minutes).
M.MAX_RECAST = 3 * 3600;

local function real(t) return (t > 0 and t <= M.MAX_RECAST) and t or 0; end

-- (recast) the ability timers, read once a frame while XIHQ draws: timer id -> its seconds left, the first slot
-- with that id and time left (each ability slot on a bar asked all 32 before)
local abilityLeft = {};
local function readAbilityTimers()
    for k in pairs(abilityLeft) do abilityLeft[k] = nil; end
    local r = mm():GetRecast();
    if not r then return abilityLeft; end
    for slot = 0, 31 do
        local id = r:GetAbilityTimerId(slot);
        if id ~= nil and abilityLeft[id] == nil then
            local t = real((r:GetAbilityTimer(slot) or 0) / 60);
            if t > 0 then abilityLeft[id] = t; end
        end
    end
    return abilityLeft;
end
local function itemLeft(id) return M.itemTimers().left(id); end

---Seconds until an action can be used again (0: ready).
local function readRecast() return mm():GetRecast(); end
function M.recast(a)
    if a and a.kind == 'macro' then return M.macroRecast(a.id); end
    if a and a.kind == 'item' then   -- gear with a timer (Warp Ring...): its reuse, and its wait once put on
        local ok, t = pcall(itemLeft, a.id);
        return (ok and t) or 0;
    end
    local r = M.frameKept('recast', readRecast);   -- (asked by every slot on the bars: kept for the frame)
    if not r or not a then return 0; end
    if a.kind == 'ma' then
        return real((r:GetSpellTimer(a.id) or 0) / 60);
    elseif (a.kind == 'ja' or a.kind == 'pet') and a.timer then
        return M.frameKept('abilityTimers', readAbilityTimers)[a.timer] or 0;
    end
    return 0;
end

---Looks up an action saved on a hotbar ({ kind, id, name }) with what it needs to be used and shown.
function M.resolve(slot)
    if not slot or not slot.kind then return nil; end
    local out = { kind = slot.kind, id = slot.id, name = slot.name, text = slot.text };
    if slot.kind == 'macro' then
        local m = M.macro(slot.id);
        if not m then return nil; end
        out.name = m.name ~= '' and m.name or ('Macro ' .. slot.id);
        local r = M.macroRules(m);
        out.mp, out.tp, out.cooldown, out.follow, out.desc = r.mp, r.tp, r.cooldown, r.follow, r.tip;
        out.range = r.range;
        out.sc, out.macroText = rawget(m, 'sc'), m.text;
        out.lines = {};
        for line in tostring(m.text or ''):gmatch('[^\r\n]+') do out.lines[#out.lines + 1] = line; end
    elseif slot.kind == 'cmd' then
        local g = M.GENERAL[slot.id or 0];
        if g and not slot.text then out.text = g.text; end
        if g and g.name == slot.name then out.desc = g.desc; end
    elseif slot.kind == 'ma' then
        local s = res():GetSpellById(slot.id);
        if s then
            out.targets, out.element, out.mp, out.type, out.skill = s.Targets, s.Element, s.ManaCost, s.Type, s.Skill;
            out.cast, out.recastDelay, out.desc = (s.CastTime or 0) / 4, (s.RecastDelay or 0) / 4, M.text(s.Description);
            -- the level your jobs learn it at, as Actions & Traits shows it
            local p = mm():GetPlayer();
            local lv = s.LevelRequired;
            if p and lv then
                for _, j in ipairs({ p:GetMainJob() or 0, p:GetSubJob() or 0 }) do
                    local need = j > 0 and lv[j + 1];
                    if need and need > 0 and need < 255 then out.level, out.job = need, j; break; end
                end
            end
        end
    elseif slot.kind == 'ja' or slot.kind == 'pet' or slot.kind == 'ws' then
        -- weapon skills by id; job abilities and pet commands are kept by their own id (a.Id) and their
        -- resource is at id + 0x200 (below that is the weapon skills')
        local rid = slot.id;
        if slot.kind ~= 'ws' and rid and rid < 0x200 then rid = rid + 0x200; end
        local a = rid and res():GetAbilityById(rid);
        if a then
            out.targets, out.element, out.timer, out.tp = a.Targets, a.Element, a.RecastTimerId, a.TPCost;
            out.mp, out.desc = a.ManaCost, M.text(a.Description);
        end
        if slot.kind == 'ws' then out.targets = 0x20; end
    elseif slot.kind == 'item' then
        local r = M.itemRes(slot.id);
        if r then out.targets, out.charged, out.gear = r.Targets, M.charged(r), M.slotFor(r) ~= nil; end
    elseif slot.kind == 'gs' then
        -- a gear set (modules/ui/gearsets): its name now and the item it is shown by; gone when emptied
        local gs = require('modules.ui.gearsets');
        local ok, set = pcall(gs.get, tonumber(slot.id));
        if ok and set then
            out.name = set.name;
            local how, v = gs.iconOf(set);   -- an item's icon, its job's, or a picture of your own
            if how == 'item' then out.icon = v; elseif how == 'job' then out.iconJob = v; elseif how == 'pic' then out.pic = v; end
        else
            out.gone = true;
        end
    end
    return out;
end

-- What slots on screen show, resolved: kept a moment (slot table -> { at, kind, id, name, text, out }). Every slot
-- of every bar is drawn each frame, and resolving reads the game's resources (a spell's description, the levels
-- its jobs learn it at; a macro's lines and rules): 1.4 ms a frame across three bars. Using one resolves anew.
M.SHOWN_KEEP = 0.5;   -- seconds (each slot's a little more or less: M.resolveShown)
M.SHOWN_PER_FRAME = 4;   -- slots whose time is up resolved again in one frame, at most (the rest: the next frames)
M.clock = os.clock;
local shownCache = setmetatable({}, { __mode = 'k' });
local shownN, renewFrame, renewed = 0, nil, 0;

---game.resolve for drawing a slot: the same, kept about M.SHOWN_KEEP seconds while the slot holds the same thing.
---(Don't change what it returns: it's shared until then.) The slots drawn together were all resolved in one
---frame and all came due again in one frame (a macro parsed, a spell's text read, for each: frames of 17-25 ms on
---retail every half second). Each slot's time is its own now (0.75 to 1.25 of M.SHOWN_KEEP), and no more than
---M.SHOWN_PER_FRAME whose time is up are done in a frame; a slot holding something else is resolved at once.
function M.resolveShown(slot)
    if type(slot) ~= 'table' or not slot.kind then return nil; end
    local now = M.clock();
    local c = shownCache[slot];
    if c and c.kind == slot.kind and c.id == slot.id and c.name == slot.name and c.text == slot.text then
        if now - c.at < c.keep and now >= c.at then return c.out; end
        local frame = M.frameNo or now;
        if renewFrame ~= frame then renewFrame, renewed = frame, 0; end
        if renewed >= M.SHOWN_PER_FRAME then return c.out; end
        renewed = renewed + 1;
        c.at, c.out = now, M.resolve(slot);
        return c.out;
    end
    local out = M.resolve(slot);
    shownN = shownN + 1;
    shownCache[slot] = { at = now, keep = M.SHOWN_KEEP * (0.75 + 0.5 * ((shownN * 7) % 16) / 15),
        kind = slot.kind, id = slot.id, name = slot.name, text = slot.text, out = out };
    return out;
end

---Slots shown are resolved again at once (a macro, gear set or job changed).
function M.forgetShown() shownCache = setmetatable({}, { __mode = 'k' }); end

M.COUNT_KEEP = 0.25;   -- seconds a count drawn is kept (each one read up to 720 slots; every hotbar item, a frame)
local counts = {};
local readCount;
---How many of an item you carry (in bags you can use items from; gear: the bags you wear from). Kept
---M.COUNT_KEEP seconds for drawing; fresh: read now (using it).
function M.itemCount(id, fresh)
    local now = M.clock();
    local c = counts[id];
    if not fresh and c and now - c.at < M.COUNT_KEEP and now >= c.at then return c.n; end
    local n = readCount(id);
    if id ~= nil then counts[id] = { at = now, n = n }; end
    return n;
end
local COUNT_BAGS, GEAR_BAGS = { 0, 3 }, { 0, 8, 10, 11, 12, 13, 14, 15, 16 };
readCount = function (id)
    local inv = mm():GetInventory();
    local n = 0;
    if not inv then return 0; end
    local bags = COUNT_BAGS;
    if M.slotFor(M.itemRes(id)) then bags = GEAR_BAGS; end
    -- (the method looked up once a count: Ashita makes a function each time one is, and this reads up to 720 slots)
    local getItem = inv.GetContainerItem;
    for _, bag in ipairs(bags) do
        local max = inv:GetContainerCountMax(bag) or 0;
        for i = 1, max do
            local it = getItem(inv, bag, i);
            if it and it.Id == id then n = n + (it.Count or 0); end
        end
    end
    return n;
end

return M;
