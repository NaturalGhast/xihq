--[[
* XIHQ - trading with another player, through the game's own requests (XiPackets), in XIHQ's window
* instead of the game's:
*
*   0x032 (to the server)  ask someone to trade: their server id and index
*   0x021 (from)           someone asks you: their server id and index (XIHQ asks you: Accept / Decline)
*   0x033 (to)             answer / act: kind 0 accept (start), 1 cancel, 2 confirm, 3 take the confirm back;
*                          with the trade's counter (the last 0x023's)
*   0x022 (from)           what happened: kind 0 started, 1 canceled, 2 someone confirmed, 3 a confirm taken
*                          back, 4-8 it couldn't go on (busy, gone, logged out...), 9 done
*   0x034 (to)             put something in a place of yours: count, item, Inventory index, place (0 gil,
*                          1-8 items, as the game's own window and the server have them: the server refuses an
*                          item in place 0); count 0 takes it out
*   0x023 (from)           their place: count, item, counter;   0x025 (from) yours, as the server has it
*
* While XIHQ's trade is on, the game doesn't see 0x021/0x022/0x023/0x025, so its own trade window never opens.
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = {
    enabled = true,
    state = nil,       -- nil, 'asking' (you asked), 'asked' (they asked you), 'open'
    with = nil,        -- { name, index, serverId }
    mine = {},         -- place -> { id, count, index }   (place 0: gil, 1-8: items)
    theirs = {},       -- place -> { id, count }
    counter = 0,
    meOk = false, themOk = false,
    news = nil,        -- { text, at, ok }
};

M.GIL = 0;            -- gil's place; items go in FIRST..LAST
M.FIRST, M.LAST = 1, 8;
M.KINDS = { [0] = 'start', 'cancel', 'confirm', 'unconfirm', 'error', 'not found', 'already asked', 'busy',
    'logged out', 'done' };

-- Seams for tests.
M.now = function () return os.clock(); end
M.myServerId = function ()
    local ok, id = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0); end);
    return ok and id or 0;
end
M.entityByServer = function (serverId, index)
    local game = require('modules.ui.game');
    local e = index and index ~= 0 and game.entity(index) or nil;
    if e and e.serverId == serverId then return e; end
    return e or { name = 'Someone', index = index or 0, serverId = serverId };
end
M.onOpen = function () end    -- set by ui: opens the window
M.tell = function (text) end  -- set by ui: a line in the log

local function say(text, ok)
    M.news = { text = text, at = M.now(), ok = ok ~= false };
    debug.log('ptrade: %s', text);
    M.tell(text);
end
M.say = say;

local function reset()
    M.mine, M.theirs, M.counter, M.meOk, M.themOk = {}, {}, 0, false, false;
end

local function act(kind, what)
    local t = pkt.new(0x033, 0x0C);
    pkt.u32(t, 0x04, kind);
    pkt.u16(t, 0x08, M.counter);
    return pkt.send(0x033, t, what);
end

-- ---------------------------------------------------------------- doing

---Asks someone near you to trade.
function M.request(e)
    if not e or (e.serverId or 0) == 0 then return false, 'Target a player.'; end
    if M.state == 'open' then return false, 'You are trading already.'; end
    local t = pkt.new(0x032, 0x0C);
    pkt.u32(t, 0x04, e.serverId);
    pkt.u16(t, 0x08, e.index);
    pkt.send(0x032, t, 'trade: ask ' .. tostring(e.name));
    M.state, M.with = 'asking', { name = e.name, index = e.index, serverId = e.serverId };
    say(('You asked %s to trade.'):format(e.name));
    return true;
end

function M.accept()
    if M.state ~= 'asked' then return false; end
    return act(0, 'trade: accept');
end

function M.decline()
    if M.state ~= 'asked' then return false; end
    act(1, 'trade: decline');
    say(('You declined %s.'):format(M.with and M.with.name or 'the trade'));
    M.state, M.with = nil, nil;
    return true;
end

---An item's "Trade with <player>": asks them (or, trading with them already, puts it straight in); it goes in
---the first free place once they accept. True when asked or put.
function M.give(e, it)
    if M.state == 'open' and M.with and e and M.with.serverId == e.serverId then
        local place = M.freePlace();
        if not place then return false, 'No room in the trade.'; end
        return M.put(place, it, it.count or 1);
    end
    if M.state then return false, 'You are trading already.'; end
    local ok, why = M.request(e);
    -- (the game's own trade window, by the player's choice: they put it in there)
    if ok and M.enabled then M.pending = { id = it.id, index = it.index, count = it.count or 1 }; end
    return ok, why;
end

---Puts count of an Inventory item ({ id, index }) in a place (1-8; gil: 0). Count 0 takes the place's out.
function M.put(place, it, count)
    if M.state ~= 'open' then return false, 'Not trading.'; end
    local t = pkt.new(0x034, 0x0C);
    pkt.u32(t, 0x04, count or 0);
    -- (gil keeps its id taken out too: the server wants gil, and only gil, in place 0)
    pkt.u16(t, 0x08, ((count or 0) > 0 or place == M.GIL) and it.id or 0);
    pkt.u8(t, 0x0A, (count or 0) > 0 and it.index or 0);
    pkt.u8(t, 0x0B, place);
    pkt.send(0x034, t, ('trade: place %d: %d of %s'):format(place, count or 0, tostring(it and it.id)));
    return true;
end

---The first free item place (1-8), or nil.
function M.freePlace()
    for p = M.FIRST, M.LAST do if not M.mine[p] then return p; end end
    return nil;
end

---Gil to give (0 takes it out).
function M.gil(n)
    return M.put(M.GIL, { id = 0xFFFF, index = 0 }, math.max(0, math.floor(n or 0)));
end

function M.confirm()
    if M.state ~= 'open' then return false; end
    return act(M.meOk and 3 or 2, M.meOk and 'trade: unconfirm' or 'trade: confirm');
end

function M.cancel()
    if M.state ~= 'open' and M.state ~= 'asking' then return false; end
    M.pending = nil;
    act(1, 'trade: cancel');
    say('Trade canceled.', false);
    M.state, M.with = nil, nil;
    reset();
    return true;
end

-- ---------------------------------------------------------------- answers

function M.packet_in(e)
    local id = e.id;
    if id ~= 0x021 and id ~= 0x022 and id ~= 0x023 and id ~= 0x025 then return; end
    if not M.enabled then
        local g = package.loaded['modules.ui.menugap'];   -- the game's own menu, by the player's choice
        if g and g.choose then pcall(g.choose); end
        return;
    end
    local s = e.data or '';
    e.blocked = true;   -- XIHQ's window, not the game's
    if id == 0x021 then
        local who = M.entityByServer(pkt.r32(s, 0x04), pkt.r16(s, 0x08));
        M.state, M.with = 'asked', { name = who.name, index = who.index, serverId = pkt.r32(s, 0x04) };
        reset();
        say(('%s wants to trade with you.'):format(who.name));
        M.onOpen();
    elseif id == 0x022 then
        local who, kind = pkt.r32(s, 0x04), pkt.r32(s, 0x08);
        local name = M.with and M.with.name or 'They';
        debug.log('ptrade: action %d (%s) from %d', kind, M.KINDS[kind] or '?', who);
        if kind == 0 then
            if not M.with or M.with.serverId == 0 then
                local w = M.entityByServer(who, pkt.r16(s, 0x0C));
                M.with = { name = w.name, index = w.index, serverId = who };
            end
            M.state = 'open';
            reset();
            say(('Trading with %s.'):format(M.with.name));
            M.onOpen();
            local p = M.pending;   -- the item whose Trade asked them
            M.pending = nil;
            if p then M.put(M.freePlace() or M.FIRST, p, p.count); end
        elseif kind == 1 then
            M.pending = nil;
            if M.state then say(('%s canceled the trade.'):format(who == M.myServerId() and 'You' or name), false); end
            M.state, M.with = nil, nil;
            reset();
        elseif kind == 2 then
            if who == M.myServerId() then M.meOk = true; else M.themOk = true; say(name .. ' confirmed.'); end
        elseif kind == 3 then
            if who == M.myServerId() then M.meOk = false; else M.themOk = false; end
        elseif kind == 9 then
            say('Trade complete.');
            M.state, M.with = nil, nil;
            reset();
        else
            M.pending = nil;
            say(('The trade could not go on (%s).'):format(M.KINDS[kind] or tostring(kind)), false);
            M.state, M.with = nil, nil;
            reset();
        end
    elseif id == 0x023 then
        local n, place = pkt.r32(s, 0x04), pkt.r8(s, 0x0D);
        M.counter = pkt.r16(s, 0x08);
        M.theirs[place] = n > 0 and { id = pkt.r16(s, 0x0A), count = n } or nil;
        M.meOk, M.themOk = false, false;   -- a change undoes confirms
    elseif id == 0x025 then
        local n, place = pkt.r32(s, 0x04), pkt.r8(s, 0x0A);
        M.mine[place] = n > 0 and { id = pkt.r16(s, 0x08), count = n, index = pkt.r8(s, 0x0B) } or nil;
        M.meOk, M.themOk = false, false;
    end
end

---Seen going out: the game's own /trade asks someone (0x032): note who.
function M.packet_out(e)
    if e.id ~= 0x032 then return; end
    if not M.enabled then
        local g = package.loaded['modules.ui.menugap'];   -- the game's own menu, by the player's choice
        if g and g.choose then pcall(g.choose); end
        return;
    end
    if M.state == 'open' then return; end
    local s = e.data or '';
    local w = M.entityByServer(pkt.r32(s, 0x04), pkt.r16(s, 0x08));
    M.state, M.with = 'asking', { name = w.name, index = w.index, serverId = pkt.r32(s, 0x04) };
end

---Unloading mid-trade: cancel it (the game never saw it start).
function M.unload()
    if M.state == 'open' or M.state == 'asking' then pcall(M.cancel); end
    if M.state == 'asked' then pcall(M.decline); end
end

return M;
