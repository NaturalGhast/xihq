--[[
* XIHQ - trading items and gil to an NPC (quests, crystals to Telepoints, ...).
*
* What the game's own Trade menu sends: packet 0x036 (atom0s's XiPackets / the server's ItemTransfer):
*   0x04 u32     the NPC's server id
*   0x08 u32[10] how many of each
*   0x30 u8[10]  each one's place in the Inventory (0 = gil)
*   0x3A u16     the NPC's index
*   0x3C u8      how many entries
* 0x40 bytes in all (16 four-byte units). Up to 8 items and gil, from the Inventory only, as in the game.
--]]

local bit   = require('bit');
local debug = require('lib.debug');
local game  = require('modules.ui.game');

local M = { offer = {}, gil = 0, MAX = 8 };

---Puts an item (from game.bagItems) in the offer, or adds to it if it's there. Returns false when full.
function M.add(it, count)
    if not it or it.bag ~= 0 then return false; end
    count = math.max(1, math.min(count or it.count or 1, it.count or 1));
    for _, o in ipairs(M.offer) do
        if o.index == it.index then o.count = count; return true; end
    end
    if #M.offer >= M.MAX then return false; end
    M.offer[#M.offer + 1] = { index = it.index, id = it.id, count = count, max = it.count or 1, name = it.name, res = it.res };
    return true;
end

function M.remove(n) table.remove(M.offer, n); end

function M.clear() M.offer, M.gil = {}, 0; end

---Whether an Inventory item is in the offer.
function M.has(index)
    for _, o in ipairs(M.offer) do if o.index == index then return true; end end
    return false;
end

---Drops offered items that have left the Inventory (or changed) since they were picked.
function M.refresh()
    local now = {};
    for _, it in ipairs(game.bagItems(0)) do now[it.index] = it; end
    local keep = {};
    for _, o in ipairs(M.offer) do
        local it = now[o.index];
        if it and it.id == o.id then
            o.max = it.count or 1;
            o.count = math.min(o.count, o.max);
            keep[#keep + 1] = o;
        end
    end
    M.offer = keep;
    M.gil = math.max(0, math.min(M.gil, game.gil()));
end

local function u32(t, at, v)
    for k = 0, 3 do t[at + k + 1] = math.floor(v / 2 ^ (8 * k)) % 256; end
end

---The 0x036 bytes for an NPC (entity from game.entity), or nil and why.
function M.packet(npc)
    if not npc or (npc.serverId or 0) == 0 then return nil, 'Target the NPC to trade with.'; end
    local entries = {};
    if M.gil > 0 then entries[#entries + 1] = { index = 0, count = M.gil }; end
    for _, o in ipairs(M.offer) do entries[#entries + 1] = { index = o.index, count = o.count }; end
    if #entries == 0 then return nil, 'Put something in the trade.'; end
    local t = {};
    for i = 1, 0x40 do t[i] = 0; end
    t[1], t[2] = 0x36, 0x20;   -- id 0x036, 16 units
    u32(t, 0x04, npc.serverId);
    for k, e in ipairs(entries) do
        u32(t, 0x08 + (k - 1) * 4, e.count);
        t[0x30 + (k - 1) + 1] = e.index;
    end
    t[0x3A + 1] = npc.index % 256;
    t[0x3B + 1] = math.floor(npc.index / 256) % 256;
    t[0x3C + 1] = #entries;
    return t;
end

---Sends the trade to the NPC. Returns true, or false and why.
function M.send(npc)
    local t, why = M.packet(npc);
    if not t then return false, why; end
    local ok, pm = pcall(function () return AshitaCore:GetPacketManager(); end);
    if not ok or not pm then return false, 'No packet manager.'; end
    local sent = pcall(pm.AddOutgoingPacket, pm, 0x36, t);
    local parts = {};
    for k = 1, #t do parts[k] = ('%02X'):format(t[k]); end
    debug.log('trade: to %s (%d/%d) %s: %s', tostring(npc.name), npc.serverId, npc.index, sent and 'sent' or 'FAILED',
        table.concat(parts, ' '));
    if not sent then return false, 'The trade could not be sent.'; end
    M.clear();
    return true;
end

---The NPC targeted now (entity), or nil. Players and monsters don't count.
function M.target()
    local e = game.entity(game.targetIndex());
    if not e or e.isPC or e.isMob then return nil; end
    return e;
end

M.EX = 0x4000;   -- an item's Ex flag: no player may take it (an NPC may)

-- Seams (tests set these).
M.kindOf = function (idx)   -- interact's word for an entity: self, pet, enemy, player, trust, npc
    local ok, k = pcall(function () return require('modules.ui.interact').kind(idx); end);
    return ok and k or nil;
end
M.squadTrade = function ()   -- the server takes NPC trades to squad mates (interact.squadTrade)
    local ok, on = pcall(function () return require('modules.ui.interact').squadTrade(); end);
    return ok and on == true;
end
M.doorLike = function (name)
    local ok, d = pcall(function () return require('modules.targeting.init').doorLike(name); end);
    return ok and d == true;
end

---Who an item's Trade would go to now: { kind = 'npc' | 'player', e = the entity }, or nil (nothing targeted,
---yourself, an enemy, a pet, a trust (a squad mate on XI Forever: as an NPC), a door).
function M.partner()
    local idx = game.targetIndex();
    local e = game.entity(idx);
    if not e then return nil; end
    local kind = M.kindOf(idx);
    if kind == 'player' then return { kind = 'player', e = e }; end
    if kind == 'npc' and not M.doorLike(e.name) then return { kind = 'npc', e = e }; end
    if kind == 'trust' and M.squadTrade() then return { kind = 'npc', e = e }; end   -- a squad mate (XI Forever)
    return nil;
end

---Whether a player may take it (not Ex).
function M.toPlayer(it)
    local f = tonumber(it and it.res and it.res.Flags) or 0;
    return bit.band(f, M.EX) == 0;
end

---Trade it to whoever is targeted: an NPC opens XIHQ's NPC trade with it in the offer; a player is asked to
---trade (the game's request), and it goes in once they accept. False and why when it can't.
function M.tradeTo(wm, it, p)
    p = p or M.partner();
    if not p then return false, 'Target an NPC or a player.'; end
    if p.kind == 'npc' then
        require('modules.ui.windows.trade').open(wm, it);
        return true;
    end
    if not M.toPlayer(it) then return false, "Can't be traded to a player."; end
    return require('modules.ui.ptrade').give(p.e, it);
end

return M;
