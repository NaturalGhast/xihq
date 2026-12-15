--[[
* XIHQ - acting on people in the world with the mouse, as in modern games.
*
* A right-click either acts at once (Interact, ui.rclick_mode 'interact') or opens XIHQ's menu for what's there
* (Menu, 'menu'); Shift+right-click does the other (M.rightMode). Asked once (modules/ui/rclickask). Interact:
*
*   right-click an NPC        target it and talk (the game's Enter on it); an Auction Counter opens XIHQ's
*                             Auction House; a Mining / Logging / Harvesting / Excavation Point is traded the
*                             tool for it (as the game wants) when it's in the Inventory
*   right-click a door        (and gates, lifts, anything else drawn as part of the zone, or anyone XIHQ's
*                             picking misses) the game picks it: a left click for the game there, which targets
*                             it, then Enter (opens / talks); on your target already, the game's click opens it
*   right-click an enemy      target it and start attacking; again on the one you're attacking stops
*   right-click a player      a menu: Send tell, Trade, View bazaar, Check, Follow, Assist, and Invite to party, or
*                             for a party member (when you lead) Promote to leader / Kick from party
*                             (Trade greyed past M.TRADE_RANGE)
*   right-click a trust       a menu: Check, Follow, Assist, Dismiss; on XI Forever (a squad mate) Trade too:
*                             the NPC trade, in XIHQ's Trade window
*   right-click a pet         a menu: Check; your own: its job's Retreat / Heel / Retrieve and Release / Leave /
*                             Deactivate / Dismiss
*   right-click yourself      your own menu (with Right-click self for your menu, ui.rclick_self, or Click to
*                             target self on: M.rightSelf); on the party list: the same
*   right-click the party list or the target bar: the menu for that one (M.menu), enemies and NPCs too
*
* Menu: the menu for anyone (M.openMenuAt). An NPC's starts with what Interact would do (Talk, Interact, Mine...),
* an enemy's with Attack; one only the game's pick finds gets its menu once targeted; a Mog House's door, Open.
* Every menu for someone in sight (an NPC only while it fights beside you: M.alliedNpc; never a Home Point or a
* door) has Magic, Abilities and Items: what you can use on them, by category, drilled
* down (modules/ui/rclickacts; the game's command menu had them, and XIHQ never shows that menu).
*
*   drop an item on an NPC    the Trade window, with the item offered
*   Confirm (Enter)            with "Use Confirm keybind" on: acts on the target as an Interact right-click does
*                              (M.confirm); else Enter never acts on the target
*   a left click               targets, and only that: on your target (a double click too) it is kept from the
*                              game, which would take it as confirm (talk, open, attack, its command menu)
*
* Right-clicks come from the camera (a right press that didn't turn it) or, with mouselook off, from the
* window's mouse messages (targeting.mouse: a right press let go without moving). Talking (to an NPC, a door, a
* ???) is the game's own action, sent as the game sends it for an Enter on its target: the target is set and the
* action packet (0x01A, category 0) goes to the server. No key is pressed for the game, so nothing can open its
* command menu.
--]]

local debug = require('lib.debug');
local game  = require('modules.ui.game');
local W     = require('modules.ui.widgets');

local M = { keys = nil, wm = nil, enabled = true };

local SPAWN_PC, SPAWN_MOB = 0x01, 0x10;
local DIK_RETURN = 0x1C;

local function mm() return AshitaCore:GetMemoryManager(); end
local function targeting() return require('modules.targeting.init'); end
local function name(idx) return (idx and idx ~= 0) and mm():GetEntity():GetName(idx) or ''; end

-- ---------------------------------------------------------------- who

---Whose pet idx is: the party member's entry (yours: slot 0), or nil.
function M.petOf(idx)
    if not idx or idx == 0 then return nil; end
    local ent = mm():GetEntity();
    for _, p in ipairs(game.party()) do
        if (p.index or 0) ~= 0 then
            local ok, pet = pcall(function () return ent:GetPetTargetIndex(p.index); end);
            if ok and (tonumber(pet) or 0) == idx then return p; end
        end
    end
    return nil;
end

---What kind of someone is: 'self', 'player', 'trust', 'pet' (a party member's), 'enemy' or 'npc'.
function M.kind(idx)
    local ent = mm():GetEntity();
    local spawn = ent:GetSpawnFlags(idx) or 0;
    if idx == targeting().myIndex() then return 'self'; end
    if M.petOf(idx) then return 'pet'; end
    if bit.band(spawn, SPAWN_MOB) ~= 0 then return 'enemy'; end
    local name = ent:GetName(idx);
    for _, p in ipairs(game.party()) do
        if p.index == idx or (name and p.name == name) then
            return bit.band(spawn, SPAWN_PC) ~= 0 and 'player' or 'trust';
        end
    end
    if bit.band(spawn, SPAWN_PC) ~= 0 then return 'player'; end
    return 'npc';
end

-- Trade: how near they must be (yalms; the game's, as windows/trade shows it).
M.TRADE_RANGE = 6;

---Whether the server takes an NPC trade to a party member who isn't a player (XI Forever's squad mates: gear,
---scrolls, juice, medicine). Never on the live game, where a Trust takes nothing. A seam.
M.squadTrade = function ()
    local ok, on = pcall(function () return require('lib.serverprofile').feature('squadtrade'); end);
    return ok and on == true;
end

---Whether an item trade to idx goes as to an NPC (XIHQ's Trade window): an NPC, or a squad mate where the
---server takes those.
function M.tradesAsNpc(idx, kind)
    kind = kind or M.kind(idx);
    return kind == 'npc' or (kind == 'trust' and M.squadTrade());
end

---Too far to trade with idx (in sight): their distance, else nil.
function M.tooFarToTrade(idx)
    local e = game.entity(idx);
    if e and (tonumber(e.dist) or 0) > M.TRADE_RANGE then return e.dist; end
    return nil;
end

---Whether an NPC fights beside you (a mission's ally): a person, not a thing (a Home Point, a door, a ???: see
---M.hoverKind), engaged or hurt. Shopkeepers and Home Points never are; an ally before its fight isn't either.
function M.alliedNpc(idx)
    if not idx or idx == 0 or M.hoverKind(idx) ~= 'talk' then return false; end
    local ent = mm():GetEntity();
    local okS, status = pcall(function () return ent:GetStatus(idx); end);
    if okS and tonumber(status) == 1 then return true; end   -- 1: engaged
    local okH, hpp = pcall(function () return ent:GetHPPercent(idx); end);
    hpp = okH and tonumber(hpp) or 100;
    return hpp > 0 and hpp < 100;
end

---Whether you're attacking that one now.
function M.attacking(idx)
    local me = targeting().myIndex();
    local ent = mm():GetEntity();
    if (ent:GetStatus(me) or 0) ~= 1 then return false; end   -- 1: engaged
    return targeting().current() == idx;
end

-- ---------------------------------------------------------------- doing

local later = {};   -- { at, fn }: a moment after the target is set

local function after(sec, fn) later[#later + 1] = { at = os.clock() + sec, fn = fn }; end

---Runs what waits (called every frame).
---What the game's pick for a left click in a Mog House targeted (logged: targeting.mogPick).
local function mogPicked()
    local t = targeting();
    local p = t.mogPick;
    if not p then return; end
    if p.at then   -- its click, not sent yet
        if os.clock() < p.at then return; end
        p.at = nil;
        t.gameClick(p.x, p.y);
        return;
    end
    local cur = t.current();
    local door = t.gameTargetOwn and t.gameTargetOwn();
    if cur ~= p.before or door or os.clock() > p.till then
        t.mogPick = nil;
        if door then debug.log("target: Mog House: the game's pick has the door (no index; its target window up)"); return; end
        local ent = mm():GetEntity();
        local okM, menu = pcall(t.gameMenu or function () return '?'; end);
        debug.log("target: Mog House: the game's pick: target %d -> %d (%s, render %08X, spawn %X, server id %08X), menu %s",
            p.before, cur, name(cur), ent:GetRenderFlags0(cur) or 0, ent:GetSpawnFlags(cur) or 0, ent:GetServerId(cur) or 0,
            okM and tostring(menu) or '?');
    end
end

function M.tick()
    pcall(mogPicked);
    M.watching();
    if #later == 0 then return; end
    local now, keep = os.clock(), {};
    for _, l in ipairs(later) do
        if now >= l.at then
            local ok, err = pcall(l.fn);
            if not ok then debug.log('interact: %s', tostring(err)); end
        else
            keep[#keep + 1] = l;
        end
    end
    later = keep;
end

local function run(cmd)
    debug.log('interact: %s', cmd);
    game.run(cmd);
end

M.TALK = 0;   -- the action packet's category for talking to / triggering an NPC (doors, ???, chests)

---The game's action packet (0x01A) on someone: server id 0x04, index 0x08, category 0x0A (XiPackets).
function M.actionPacket(idx, category)
    local pkt = require('modules.ui.pkt');
    local t = pkt.new(0x1A, 0x1C);
    pkt.u32(t, 0x04, mm():GetEntity():GetServerId(idx) or 0);
    pkt.u16(t, 0x08, idx);
    pkt.u16(t, 0x0A, category);
    return t;
end

---Talks to an NPC (opens a door, ...): targets it and sends the game's own action for it, no key. Only when
---the packet can't be sent: Enter for the game a moment later (on an NPC that talks; it opens no menu).
function M.talk(idx)
    targeting().set(idx);
    pcall(function () local B = require('modules.ui.balloon'); B.lastTalk = { index = idx, t = B.now() }; end);
    local pkt = require('modules.ui.pkt');
    if pkt.send(0x1A, M.actionPacket(idx, M.TALK), 'talk to ' .. name(idx)) then return; end
    after(0.08, function ()
        if targeting().current() == idx and M.keys then M.keys.tap(DIK_RETURN, 2); end
    end);
end

-- Gathering points want their tool traded to them (talking only says which tool): server helm data.
M.TOOLS = {
    ['Mining Point'] = 605, ['Excavation Point'] = 605,   -- Pickaxe
    ['Logging Point'] = 1021,                             -- Hatchet
    ['Harvesting Point'] = 1020,                          -- Sickle
};

---The Inventory item to trade to a gathering point (nil: not one, or no tool on you).
function M.toolFor(idx)
    local want = M.TOOLS[name(idx)];
    if not want then return nil; end
    for _, it in ipairs(game.bagItems(0)) do
        if it.id == want and (it.flags or 0) == 0 then return it; end   -- not one put up in your bazaar
    end
    return nil;
end

---Trades one of an item to an NPC as the game's Trade does (XIHQ's Trade window keeps its own offer).
function M.give(idx, it)
    local trade = require('modules.ui.trade');
    local offer, gil = trade.offer, trade.gil;
    trade.offer, trade.gil = {}, 0;
    trade.add(it, 1);
    local ok, why = trade.send(game.entity(idx));
    trade.offer, trade.gil = offer, gil;
    if not ok then debug.log('interact: trade to %s: %s', name(idx), tostring(why)); end
    return ok;
end

---Starts attacking (targets it first), or stops when already attacking it.
function M.toggleAttack(idx)
    if M.attacking(idx) then run('/attack off'); return; end
    targeting().set(idx);
    after(0.08, function () if targeting().current() == idx then run('/attack <t>'); end end);
end

-- ---------------------------------------------------------------- the party

---Your party's leader (server id), 0 when none.
function M.leaderId()
    local p = mm():GetParty();
    return p and (p:GetAlliancePartyLeaderServerId1() or 0) or 0;
end

---Whether you lead your party (or have none, so you may invite).
function M.isLeader()
    local list = game.party();
    if #list <= 1 then return true; end
    local me = list[1] and list[1].slot == 0 and list[1].serverId or 0;
    return me ~= 0 and M.leaderId() == me;
end

---The party member that is (index, or name), or nil. Slot 0 is you.
function M.member(idx, n)
    for _, p in ipairs(game.party()) do
        if (idx and idx ~= 0 and p.index == idx) or (n and n ~= '' and p.name == n) then return p; end
    end
    return nil;
end

-- ---------------------------------------------------------------- menus

---The menu for someone (a list for W.openMenu). Commands act on them by name or as the target.
---n: their name when they aren't in sight (a party member in another zone: idx 0).
function M.menuFor(idx, kind, n)
    n = (n and n ~= '') and n or name(idx);
    local q = game.q(n);
    local here = idx and idx ~= 0 and name(idx) ~= '';
    local mem = M.member(idx, n);
    local lead = M.isLeader();
    local party = game.party();
    local function onTarget(cmd)
        return function ()
            targeting().set(idx);
            after(0.08, function () run(cmd); end);
        end;
    end
    local list = {};
    local function add(label, fn) list[#list + 1] = { label, fn }; end
    -- Trade: greyed when they're too far (the server would refuse it)
    local function addTrade(fn)
        local far = M.tooFarToTrade(idx);
        list[#list + 1] = { 'Trade', fn, far and true or nil, tip = far and 'Too far away.' or nil };
    end
    -- Magic, Abilities, Items: what you can use on them (modules/ui/rclickacts), in sight only
    local function acts()
        if not here then return; end
        local ok, rows = pcall(function ()
            local party = mem and 'party' or nil;
            if not party and kind == 'player' then
                for _, a in ipairs(game.alliance()) do
                    for _, p in ipairs(a.members) do if p.name == n then party = 'ally'; end end
                end
            end
            local as = kind;
            if kind == 'npc' then as = M.alliedNpc(idx) and 'allied' or 'npc'; end
            return require('modules.ui.rclickacts').rows(as, party, function (cmd)
                if kind == 'self' then run(cmd); return; end
                targeting().set(idx);
                after(0.08, function () if targeting().current() == idx then run(cmd); end end);
            end);
        end);
        if not ok then debug.log('interact: Magic / Abilities / Items: %s', tostring(rows)); return; end
        for _, r in ipairs(rows) do list[#list + 1] = r; end
    end
    if kind == 'self' then
        acts();
        local trusts, people = 0, 0;
        for _, p in ipairs(party) do
            if p.slot ~= 0 then
                local k = (p.index ~= 0 and name(p.index) ~= '') and M.kind(p.index) or 'player';
                if k == 'trust' then trusts = trusts + 1; else people = people + 1; end
            end
        end
        if people > 0 then
            add('Leave party', function () run('/pcmd leave'); end);
            if lead then add('Disband', function () run('/pcmd breakup'); end); end
        end
        if trusts > 0 then add('Dismiss all trusts', function () run('/refa all'); end); end
        if here then add('Check', onTarget('/check <t>')); end
        return list, n;
    end
    if kind == 'enemy' then
        add(M.attacking(idx) and 'Stop attacking' or 'Attack', function () M.toggleAttack(idx); end);
        acts();
        add('Check', onTarget('/check <t>'));
        list[#list + 1] = require('lib.wiki').menuItem(n, 'mob');
        return list, n;
    end
    if kind == 'npc' then
        local tool = M.toolFor(idx);
        local verb = tool and M.GATHER_VERB[M.GATHER[n] or ''];
        if verb then
            add(verb, function ()
                targeting().set(idx);
                after(0.08, function () if targeting().current() == idx then M.give(idx, tool); end end);
            end);
        else
            add(M.hoverKind(idx) == 'interact' and 'Interact' or 'Talk', function () M.talk(idx); end);
        end
        acts();   -- (only an NPC fighting beside you: M.alliedNpc)
        if M.wm and M.wm.defs and M.wm.defs.auction and n:find('Auction Counter', 1, true)
            and require('modules.ui.auction').available() then
            -- (the live game: XIHQ browses through the game's menu, so the counter is talked to)
            local own = require('modules.ui.auction').route() == 'own';
            add('Auction House', function () if own then M.wm.open('auction'); else M.talk(idx); end end);
        end
        add('Trade', function ()
            targeting().set(idx);
            if M.wm then require('modules.ui.windows.trade').open(M.wm); end
        end);
        list[#list + 1] = require('lib.wiki').menuItem(n, 'npc');
        return list, n;
    end
    if kind == 'player' or kind == 'trust' or kind == 'pet' then acts(); end
    if kind == 'player' then
        add('Send tell', function ()
            local ok, chat = pcall(require, 'modules.chat.init');
            if ok and chat.open then chat.open('/tell ' .. n .. ' '); end
        end);
        if here then
            local ptrade = require('modules.ui.ptrade');
            if ptrade.enabled then   -- XIHQ's Trade window: ask them, and wait there
                addTrade(function ()
                    local ok, why = ptrade.request(game.entity(idx));
                    if not ok then ptrade.say(why or 'You cannot trade now.', false); end
                    if M.wm then M.wm.open('ptrade'); end
                end);
            else
                addTrade(onTarget('/trade <t>'));
            end
            add('View bazaar', function ()
                if M.wm then require('modules.ui.windows.bazaar').view(M.wm, idx); end
            end);
        end
        if mem then
            if lead then
                add('Promote to leader', function () run('/pcmd leader ' .. q); end);
                add('Kick from party', function () run('/pcmd kick ' .. q); end);
            end
        elseif lead then
            add('Invite to party', function () run('/pcmd add ' .. q); end);
        end
        local friends = require('modules.ui.friends');   -- add: the game's /befriend; remove: XI Forever only
        local fe = friends.friend(n);
        if not fe then
            add('Add to Friend List', function () friends.add(n); end);
        elseif friends.canRemove() then
            add('Remove from Friend List', function () friends.remove(fe); end);
        end
        local social = require('modules.ui.social');   -- the server's blacklist (0x03D)
        if social.blacklisted(n) then
            add('Remove from blacklist', function () social.blackEdit(n, true); end);
        else
            add('Add to blacklist', function () social.blackEdit(n); end);
        end
    end
    if (kind == 'player' or kind == 'trust') and here then
        add('Check', onTarget('/check <t>'));
        add('Follow', onTarget('/follow <t>'));
        add('Assist', onTarget('/assist <t>'));
    end
    if kind == 'trust' and here and M.squadTrade() then   -- a squad mate: the NPC trade, in XIHQ's Trade window
        addTrade(function ()
            targeting().set(idx);
            if M.wm then require('modules.ui.windows.trade').open(M.wm); end
        end);
    end
    if kind == 'trust' then
        add('Dismiss', function () run('/refa ' .. q); end);
    end
    if kind == 'pet' then
        if here then add('Check', onTarget('/check <t>')); end
        local owner = M.petOf(idx);
        if owner and owner.slot == 0 then
            for _, verb in ipairs(M.petCommands()) do
                add(verb, function () run(M.petCommand(verb)); end);
            end
        end
    end
    return list, n;
end

-- Your pet's menu: its job's call-back and send-away (modules/ui/pethotbar's names).
M.PET_MENU = { SMN = { 'Retreat', 'Release' }, BST = { 'Heel', 'Leave' }, PUP = { 'Retrieve', 'Deactivate' },
    DRG = { 'Dismiss' } };
M.GATHER_VERB = { mining = 'Mine', logging = 'Log', harvesting = 'Harvest' };

-- seam: your main job's short name ('SMN')
M.mainJob = function ()
    local ok, id = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():GetMainJob(); end);
    return ok and game.job(id) or '';
end

---Your pet's commands for its menu (your main job's).
function M.petCommands()
    local ok, j = pcall(M.mainJob);
    return (ok and M.PET_MENU[j]) or {};
end

---The command for one: /pet for pet commands, else /ja.
function M.petCommand(verb)
    local okP, ph = pcall(require, 'modules.ui.pethotbar');
    local pet = okP and ph.PET_VERBS and ph.PET_VERBS[verb];
    return ('%s %s <me>'):format(pet and '/pet' or '/ja', game.q(verb));
end

---Opens someone's menu at the cursor (the party list, the target bar). Anyone, yourself included.
---p: a party list entry, for members out of sight. True when a menu opened.
function M.menu(idx, p)
    local kind;
    if p and p.slot == 0 then kind = 'self';
    elseif idx and idx ~= 0 and name(idx) ~= '' then kind = M.kind(idx);
    elseif p then kind = 'player';   -- in another zone (trusts never are)
    else return false; end
    local list, n = M.menuFor(idx, kind, p and p.name);
    if #list == 0 then return false; end
    W.openMenu(n, list);
    return true;
end

---Acts on someone as a right-click does. Returns true when something was done.
function M.act(idx, x, y)
    if not idx or idx == 0 then return false; end
    local kind = M.kind(idx);
    debug.log('interact: right-click on %d (%s, %s)', idx, name(idx), kind);
    if kind == 'self' then return M.selfMenu(idx, x, y); end
    if kind == 'npc' then
        -- an auction counter: XIHQ's Auction House instead of the game's menu
        if M.wm and M.wm.defs and M.wm.defs.auction and require('modules.ui.auction').enabled
            and require('modules.ui.auction').available() and require('modules.ui.auction').route() == 'own'
            and name(idx):find('Auction Counter', 1, true) then
            targeting().set(idx);
            M.wm.open('auction');
            return true;
        end
        local tool = M.toolFor(idx);
        if tool then
            targeting().set(idx);
            debug.log('interact: %s: trading it a %s', name(idx), tool.name);
            after(0.08, function () if targeting().current() == idx then M.give(idx, tool); end end);
            return true;
        end
        M.talk(idx);
        return true;
    end
    if kind == 'enemy' then M.toggleAttack(idx); return true; end
    local list, n = M.menuFor(idx, kind);
    if #list == 0 then return false; end
    targeting().set(idx);
    W.openMenu(n, list);
    if x and y and W.menu then W.menu.x, W.menu.y = x, y; end   -- where the click was (the cursor may be hidden)
    return true;
end

---Where a menu for someone opens without a click: over their head, else mid-screen.
function M.screenPoint(idx)
    local ok, x, y = pcall(function ()
        local t = targeting();
        local cam = t.camera();
        if not cam then return nil; end
        local ent = mm():GetEntity();
        local ex, ey, ez = ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx), ent:GetLocalPositionZ(idx);
        local sx, sy = t.project(cam, ex, ez - 2, ey);
        return sx, sy;
    end);
    if ok and x and y then return math.floor(x), math.floor(y); end
    local okIo, io = pcall(function () return require('imgui').GetIO(); end);
    local w, h = 1920, 1080;
    if okIo and io and io.DisplaySize then w, h = io.DisplaySize.x, io.DisplaySize.y; end
    return math.floor(w / 2), math.floor(h / 2);
end

---Confirm (Enter, with "Use Confirm keybind" on): acts on the target as a right-click does: talks to an NPC,
---opens a door, examines a ???, attacks an enemy (again: stops), a player's menu. A Mog House's door (no index,
---the game's own target) gets the game's own Enter. True when something was done.
function M.confirm()
    if not M.enabled then return false; end
    local t = targeting();
    local idx = t.current();
    if idx == 0 then
        if t.gameTargetOwn and t.gameTargetOwn() then
            debug.log("interact: Confirm on the game's own target (a Mog House's door): its Enter");
            if M.keys then M.keys.tap(DIK_RETURN, 2); end
            return true;
        end
        return false;
    end
    local x, y = M.screenPoint(idx);
    debug.log('interact: Confirm on %d (%s)', idx, name(idx));
    if M.kind(idx) == 'self' then return M.selfMenu(idx, x, y); end
    return M.act(idx, x, y);
end

-- ---------------------------------------------------------------- what a right-click would do

-- NPCs that are things to use rather than people to talk to (the hand cursor): by name (targeting's lists, which
-- Tab's "objects" use too).
M.OBJECTS = targeting().OBJECTS;
M.GATHER = targeting().GATHER;

---What a right-click on someone would do, for the cursor: 'talk', 'interact' (a door, ???, chest, crystal...),
---'attack', 'mining' / 'logging' / 'harvesting', or nil (yourself; players and trusts: their menu, the plain
---cursor). Follows M.act.
function M.hoverKind(idx)
    if not idx or idx == 0 then return nil; end
    local kind = M.kind(idx);
    if kind == 'enemy' then return 'attack'; end
    if kind == 'player' or kind == 'trust' or kind == 'pet' then return 'examine'; end   -- XIV's lens (their menu)
    if kind ~= 'npc' then return nil; end
    local n = name(idx);
    if not targeting().named(n) then return nil; end   -- none (blanks): no target of XIHQ's
    if M.GATHER[n] then return M.GATHER[n]; end
    if targeting().doorLike(n) then return 'interact'; end
    for _, pat in ipairs(M.OBJECTS) do
        if n:find(pat) then return 'interact'; end
    end
    return 'talk';
end

-- ---------------------------------------------------------------- input

-- seams (set by XIHQ): the setting ('interact' or 'menu'), and whether Shift is held (the other one)
M.mode = function () return 'interact'; end
-- ui.rclick_self: a right-click on yourself opens your menu even with Click to target self off (left clicks then
-- still go to whoever is behind you)
M.rightSelf = function () return false; end
M.shiftHeld = function ()
    -- the game's keyboard state as XIHQ's keys last read it (a test drive's held keys too), or Windows'
    local k = package.loaded['modules.keys.init'];
    if k and bit.band(tonumber(k.heldMods) or 0, 0x100) ~= 0 then return true; end   -- dik.SHIFT
    local ffi = require('ffi');
    pcall(ffi.cdef, 'int16_t GetAsyncKeyState(int vKey);');
    local ok, v = pcall(function () return ffi.C.GetAsyncKeyState(0x10); end);
    return ok and bit.band(v, 0x8000) ~= 0;
end

---What this right-click does: 'interact' or 'menu' (the setting; Shift held: the other).
function M.rightMode()
    local okM, m = pcall(M.mode);
    m = (okM and m == 'menu') and 'menu' or 'interact';
    local okS, shift = pcall(M.shiftHeld);
    if okS and shift == true then m = (m == 'menu') and 'interact' or 'menu'; end
    return m;
end

---The menu for someone at x, y (Menu's right-click): targets them first. True when one opened.
function M.openMenuAt(idx, x, y)
    if not idx or idx == 0 then return false; end
    local kind = M.kind(idx);
    debug.log('interact: menu for %d (%s, %s)', idx, name(idx), kind);
    if kind == 'self' then return M.selfMenu(idx, x, y); end
    local list, n = M.menuFor(idx, kind);
    if #list == 0 then return false; end
    targeting().set(idx);
    W.openMenu(n, list);
    if x and y and W.menu then W.menu.x, W.menu.y = x, y; end
    return true;
end

---A Mog House's door, the game's target (no index): its menu, Open (the game's click on it, a moment after
---the menu's own click is let go).
function M.doorMenu(x, y)
    W.openMenu('Door', { { 'Open', function ()
        after(0.06, function ()
            if targeting().gameTargetOwn and targeting().gameTargetOwn() then targeting().gameClick(x, y); end
        end);
    end } });
    if x and y and W.menu then W.menu.x, W.menu.y = x, y; end
    return true;
end

---A right-click on the world at a client point (from the camera, or targeting.mouse). True when taken.
function M.onRightClick(x, y)
    local mode = M.rightMode();
    debug.log('interact: right click at %s,%s (%s)', tostring(x), tostring(y),
        M.enabled and mode or 'off: click targeting is off');
    if not M.enabled then return false; end
    local okR, withSelf = pcall(M.rightSelf);   -- (Right-click self for your menu: you count, left clicks or not)
    local ok, idx = pcall(function () return targeting().at(x, y, nil, nil, okR and withSelf == true); end);
    if not ok then debug.log('interact: %s', tostring(idx)); return false; end
    if not idx then
        -- a door near (its box missed): opened as one XIHQ sees; else the game picks
        local okD, door = pcall(function () return targeting().doorNear and targeting().doorNear(x, y); end);
        if okD and door then
            debug.log('interact: a door near %d,%d: %d', x, y, door);
            idx = door;
        else
            return M.viaGame(x, y, mode);
        end
    end
    if mode == 'menu' then return M.openMenuAt(idx, x, y); end
    return M.act(idx, x, y);
end

-- ---------------------------------------------------------------- what XIHQ can't see

M.WATCH = 0.4;   -- seconds to wait for the game's click to target something
local watch;     -- { before, till, x, y }

---Nobody XIHQ sees is at x, y. Doors, gates, lifts and the like are drawn as part of the zone (their entity
---has no body where it stands), and some NPCs and enemies are bigger than XIHQ's boxes; the game's own click
---knows their shapes. So the game gets a left click there: on something new, it targets it, and XIHQ then
---acts on that as on anyone (a door or NPC: Enter, which opens it / talks; an enemy: attack; a player: the
---menu). On your target already, the game's click acts on it itself (a door opens). Only sent where something
---is near (targeting.near): a click on nothing would open the game's command menu.
function M.viaGame(x, y, mode)
    if not (x and y) or not targeting().gameClick then return false; end
    -- In a Mog House its exit door is no entity: the game's pick is the only way to it.
    local mog = targeting().inMogHouse and targeting().inMogHouse();
    if mog and targeting().gameTargetOwn and targeting().gameTargetOwn() then
        if mode == 'menu' then
            debug.log("interact: Mog House: the door is the game's target: its menu");
            return M.doorMenu(x, y);
        end
        -- the door is the game's target already: a click on it is its confirm (its "Heading outside?")
        debug.log('interact: Mog House: the door is the game\'s target: its confirm click at %d,%d', x, y);
        targeting().gameClick(x, y);
        return true;
    end
    -- nothing anywhere near: the game's click would land on nothing (its command menu), so none is sent
    local okN, near = pcall(function () return targeting().near and targeting().near(x, y); end);
    if okN and not near and not mog then
        debug.log("interact: nothing at %d,%d, XIHQ's or the game's: no click for the game", x, y);
        return false;
    end
    local before = targeting().current();
    targeting().gameClick(x, y);
    watch = { before = before, till = os.clock() + M.WATCH, x = x, y = y, mog = mog, menu = mode == 'menu' };
    debug.log('interact: nobody XIHQ sees at %d,%d: a click for the game (target now %d)', x, y, before);
    return true;
end

---Each frame while waiting on the game's click (from M.tick): acts on what it targeted.
function M.watching()
    if not watch then return; end
    local cur = targeting().current();
    if watch.mog and targeting().gameTargetOwn and targeting().gameTargetOwn() then
        -- the game's pick targeted the Mog House's door (no index; its target window up): the second click
        -- that opens it, as the game takes a click on its target
        local w = watch;
        watch = nil;
        if w.menu then
            debug.log("interact: Mog House: the game's pick has the door: its menu");
            M.doorMenu(w.x, w.y);
            return;
        end
        debug.log("interact: Mog House: the game's pick has the door: its confirm click at %d,%d", w.x, w.y);
        targeting().gameClick(w.x, w.y);
        return;
    end
    if cur ~= 0 and cur ~= watch.before then
        local w = watch;
        watch = nil;
        local ent = mm():GetEntity();
        debug.log('interact: the game targeted %d (%s, render %08X, spawn %X): acting on it', cur, name(cur),
            ent:GetRenderFlags0(cur) or 0, ent:GetSpawnFlags(cur) or 0);
        if targeting().known and not targeting().known(cur) then
            -- none XIHQ knows (the Mog House's door): the game's own confirm on it, as Enter does
            debug.log('interact: %d is the game\'s own: Enter for it', cur);
            if M.keys then M.keys.tap(DIK_RETURN, 2); end
            return;
        end
        if w.menu then M.openMenuAt(cur, w.x, w.y); return; end
        M.act(cur, w.x, w.y);
    elseif os.clock() > watch.till then
        debug.log("interact: the game's click targeted nobody new (empty, or it acted on target %d itself)", cur);
        watch = nil;
    end
end

M.gameMenu = function () return require('lib.gamestate').menu(); end   -- the game's menu with the focus ('' none)

---Your own menu (as the party list's on you) at x, y. True when there was one.
function M.selfMenu(idx, x, y)
    local p;
    for _, m in ipairs(game.party()) do if m.slot == 0 then p = m; break; end end
    if not M.menu(idx, p or { slot = 0, name = name(idx) }) then return false; end
    if x and y and W.menu then W.menu.x, W.menu.y = x, y; end
    return true;
end

---A player, trust or yourself: XIHQ's menu at the cursor (as a right-click). No longer a left click's (that only
---targets). True when taken.
function M.clickTarget(idx, x, y)
    if not M.enabled or not idx or idx == 0 then return false; end
    local kind = M.kind(idx);
    if kind == 'self' then M.selfMenu(idx, x, y); return true; end
    if kind == 'player' or kind == 'trust' then M.act(idx, x, y); return true; end
    return false;
end

---Something dragged out of a window was let go over the world (x, y in the window): an item on an NPC
---opens Trade with it. True when taken.
function M.dropped(d, x, y)
    if not M.enabled or not d or d.kind ~= 'item' or not d.gear then return false; end
    local ok, idx = pcall(function () return targeting().at(x, y); end);
    if not ok or not idx or not M.tradesAsNpc(idx) then return false; end
    local g = d.gear;
    if g.bag ~= 0 or g.worn then return false; end
    for _, it in ipairs(game.bagItems(0)) do
        if it.index == g.index then
            targeting().set(idx);
            require('modules.ui.windows.trade').open(M.wm, it);
            debug.log('interact: %s dropped on %s: trade', it.name, name(idx));
            return true;
        end
    end
    return false;
end


---xihq off (classic mode): what waited to be done a moment after targeting (talk, attack) is dropped.
function M.cancel()
    later, watch = {}, nil;
end

return M;
