--[[
* xifui - acting on people in the world with the mouse, as in modern games.
*
*   right-click an NPC        target it and talk (the game's Enter on it)
*   right-click an enemy      target it and start attacking; again on the one you're attacking stops
*   right-click a player      a menu: Send tell, Trade, Invite to party, Check, Follow, Assist
*   right-click a trust       a menu: Check, Follow, Assist, Dismiss
*   right-click yourself      a menu: Heal, Sit, Dismiss all trusts
*   drop an item on an NPC    the Trade window, with the item offered
*   Enter on an enemy target  start / stop attacking (the game's command menu doesn't open)
*
* Right-clicks come from the camera (a right press that didn't turn it) or, with mouselook off, straight
* from the window's mouse messages (targeting.mouse). Talking is the game's own: the target is set, then
* Enter is held for the game for a moment.
--]]

local debug = require('lib.debug');
local game  = require('modules.ui.game');
local W     = require('modules.ui.widgets');

local M = { keys = nil, wm = nil, enabled = true };

local SPAWN_PC, SPAWN_MOB = 0x01, 0x10;
local DIK_RETURN = 0x1C;

local function mm() return AshitaCore:GetMemoryManager(); end
local function targeting() return require('modules.targeting.init'); end

-- ---------------------------------------------------------------- who

---What kind of someone is: 'self', 'player', 'trust', 'enemy' or 'npc'.
function M.kind(idx)
    local ent = mm():GetEntity();
    local spawn = ent:GetSpawnFlags(idx) or 0;
    if idx == targeting().myIndex() then return 'self'; end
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
function M.tick()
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

---Talks to an NPC: targets it, then Enter for the game.
function M.talk(idx)
    targeting().set(idx);
    after(0.08, function ()
        if targeting().current() == idx and M.keys then M.keys.tap(DIK_RETURN, 2); end
    end);
end

---Starts attacking (targets it first), or stops when already attacking it.
function M.toggleAttack(idx)
    if M.attacking(idx) then run('/attack off'); return; end
    targeting().set(idx);
    after(0.08, function () if targeting().current() == idx then run('/attack <t>'); end end);
end

local function name(idx) return mm():GetEntity():GetName(idx) or ''; end

---The menu for someone (a list for W.openMenu). Commands act on them by name or as the target.
function M.menuFor(idx, kind)
    local n = name(idx);
    local q = game.q(n);
    local function onTarget(cmd)
        return function ()
            targeting().set(idx);
            after(0.08, function () run(cmd); end);
        end;
    end
    local list = {};
    if kind == 'player' then
        list[#list + 1] = { 'Send tell', function ()
            local ok, chat = pcall(require, 'modules.chat.init');
            if ok and chat.open then chat.open('/tell ' .. n .. ' '); end
        end };
        list[#list + 1] = { 'Trade', onTarget('/trade <t>') };
        list[#list + 1] = { 'Invite to party', function () run('/pcmd add ' .. q); end };
    end
    if kind == 'player' or kind == 'trust' then
        list[#list + 1] = { 'Check', onTarget('/check <t>') };
        list[#list + 1] = { 'Follow', onTarget('/follow <t>') };
        list[#list + 1] = { 'Assist', onTarget('/assist <t>') };
    end
    if kind == 'trust' then
        list[#list + 1] = { 'Dismiss', function () run('/refa ' .. q); end };
    end
    if kind == 'self' then
        list[#list + 1] = { 'Heal', function () run('/heal'); end };
        list[#list + 1] = { 'Sit', function () run('/sit'); end };
        local trusts = false;
        for _, p in ipairs(game.party()) do
            if p.slot > 0 and p.index ~= 0 and bit.band(mm():GetEntity():GetSpawnFlags(p.index) or 0, SPAWN_PC) == 0 then trusts = true; end
        end
        if trusts then list[#list + 1] = { 'Dismiss all trusts', function () run('/refa all'); end }; end
    end
    return list, n;
end

---Acts on someone as a right-click does. Returns true when something was done.
function M.act(idx, x, y)
    if not idx or idx == 0 then return false; end
    local kind = M.kind(idx);
    debug.log('interact: right-click on %d (%s, %s)', idx, name(idx), kind);
    if kind == 'npc' then M.talk(idx); return true; end
    if kind == 'enemy' then M.toggleAttack(idx); return true; end
    local list, n = M.menuFor(idx, kind);
    if #list == 0 then return false; end
    if kind ~= 'self' then targeting().set(idx); end
    W.openMenu(n, list);
    if x and y and W.menu then W.menu.x, W.menu.y = x, y; end   -- where the click was (the cursor may be hidden)
    return true;
end

-- ---------------------------------------------------------------- input

---A right-click on the world at a client point (from the camera, or targeting.mouse). True when taken.
function M.onRightClick(x, y)
    debug.log('interact: right click at %s,%s (%s)', tostring(x), tostring(y), M.enabled and 'on' or 'off: click targeting is off');
    if not M.enabled then return false; end
    local ok, idx = pcall(function () return targeting().at(x, y); end);
    if not ok then debug.log('interact: %s', tostring(idx)); return false; end
    if not idx then debug.log('interact: nobody there'); return false; end
    return M.act(idx, x, y);
end

---Enter with a target and no game menu open: on an enemy, attack on / off instead of the command menu.
---True when taken (the game doesn't get this Enter).
function M.enter()
    if not M.enabled then return false; end
    local idx = targeting().current();
    if idx == 0 or M.kind(idx) ~= 'enemy' then return false; end
    M.toggleAttack(idx);
    return true;
end

---Something dragged out of a window was let go over the world (x, y in the window): an item on an NPC
---opens Trade with it. True when taken.
function M.dropped(d, x, y)
    if not M.enabled or not d or d.kind ~= 'item' or not d.gear then return false; end
    local ok, idx = pcall(function () return targeting().at(x, y); end);
    if not ok or not idx or M.kind(idx) ~= 'npc' then return false; end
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

return M;
