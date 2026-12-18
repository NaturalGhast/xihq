--[[
* XIHQ - controller mode joined to the rest of XIHQ (modules/pad): what each of the pad's controls does, and the
* windows it opens. Called once from xihq.lua's load.
--]]

local debug = require('lib.debug');
local pad   = require('modules.pad.init');
local binds = require('modules.pad.binds');
local xbar  = require('modules.pad.xbar');
local nav   = require('modules.pad.nav');

local M = {};

local o;   -- what XIHQ passed: { xui, keys, ui, targeting, lock, jump, camera, save, say }

local DIK_ESC = 0x01;

local function mm() return AshitaCore:GetMemoryManager(); end
local function game() return require('modules.ui.game'); end
local function interact() return require('modules.ui.interact'); end
local function wm() return require('modules.ui.wm'); end

M.RANGE = 30;   -- yalms: confirm with nothing targeted targets the nearest one on screen within this

---Whether one is a door, gate or lift (the zone's _xyz pieces, or named "Door:...").
function M.isDoor(e, name)
    if e and e.door then return true; end
    return type(name) == 'string' and (name:sub(1, 1) == '_' or name:match('^Door[%s:]') ~= nil);
end

---Everyone on screen within range and on your level, nearest first (doors after the rest: confirm takes a door
---last).
function M.onScreen(range, mobsOnly)
    local t = o.targeting;
    local cam = t.camera();
    local ent = mm():GetEntity();
    local list = {};
    -- closed doors: who is past one is out of sight too (modules/targeting doorBetween)
    local doors, mx, my, mz = {}, nil, nil, nil;
    if t.closedDoors and t.doorBetween then
        local okD = pcall(function ()
            doors = t.closedDoors(range or M.RANGE) or {};
            local me = t.myIndex();
            mx, my, mz = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me), ent:GetLocalPositionZ(me) or 0;
        end);
        if not okD or type(mx) ~= 'number' or type(my) ~= 'number' then doors = {}; end
    end
    for _, e in ipairs(t.people(range or M.RANGE, mobsOnly)) do
        -- (on your level, not the floor under a walkway, and in sight: modules/targeting reachable, inSight)
        if e.index ~= t.myIndex() and not e.unseen and (not t.reachable or t.reachable(e))
            and (not t.inSight or t.inSight(e)) and not (#doors > 0 and t.doorBetween(e, mx, my, mz, doors)) then
            local on = true;
            if cam then
                local sx, sy = t.project(cam, e.x, e.z - (e.h or 1) * 0.5, e.y);
                on = sx and sy and sx >= 0 and sy >= 0 and sx <= cam.vw * cam.kx and sy <= cam.vh * cam.ky;
                e.sx = sx;
            end
            if on then
                e.isDoor = M.isDoor(e, ent and ent:GetName(e.index));
                list[#list + 1] = e;
            end
        end
    end
    table.sort(list, function (a, b)
        if (a.isDoor or false) ~= (b.isDoor or false) then return not a.isDoor; end
        if t.closer then return t.closer(a, b); end   -- the keyboard's Tab order: nearest first, then left to right
        return a.dist < b.dist;
    end);
    return list;
end

---Who confirm targets with nothing targeted: the nearest on screen (enemy, NPC, player; a door only with
---none of those), else nil.
function M.nearest(range, mobsOnly)
    local list = M.onScreen(range, mobsOnly);
    return list[1] and list[1].index or nil;
end

---D-pad right / left (dir 1 / -1): the next target that side of yours on screen (targeting pick: with nothing
---targeted the nearest, or yourself with "D-pad starts on yourself"). which: 'a' the keyboard's Tab filter, 'b' its
---second (the modifier's): the same lists (nothing in a filter: the other's, as Tab, unless that's off: targeting
---cycleList); nil (or no filters): everyone on screen. Doors are where they stand; nothing targeted, the nearest
---that isn't one.
function M.step(dir, which)
    local t = o.targeting;
    local list;
    if which and t.tabList then
        local ok, got = pcall(t.cycleList or t.tabList, which);
        if ok and type(got) == 'table' then
            local okE, ent = pcall(function () return mm():GetEntity(); end);
            if not okE then ent = nil; end
            for _, e in ipairs(got) do
                -- (the Mog House's door, index -1, has no name to read)
                if not e.exit then
                    local okD, door = pcall(function () return M.isDoor(e, ent and ent:GetName(e.index)); end);
                    e.isDoor = okD and door or nil;
                end
            end
            list = got;
        end
    end
    list = list or M.onScreen(M.RANGE);
    local cur = (t.cycleCurrent or t.current)();
    local idx;
    if t.pick then idx = t.pick(list, cur, dir, 'pad');
    else idx = t.nextIn(list, cur, dir); end
    if idx then t.set(idx); end
    return idx;
end

---The party member after (dir 1) or before (-1) your target, in the party list's order; nil with none here.
function M.partyStep(dir)
    local list = {};
    for _, p in ipairs(game().party()) do if p.here and p.index ~= 0 then list[#list + 1] = p.index; end end
    if #list == 0 then return nil; end
    local cur = o.targeting.current();
    local at;
    for k, idx in ipairs(list) do if idx == cur then at = k; end end
    if not at then return dir > 0 and list[1] or list[#list]; end
    return list[((at - 1 + dir) % #list) + 1];
end

---Confirm: with nothing targeted, the nearest one on screen; on a target, acts on it (talk, attack, a menu).
function M.confirm()
    local t = o.targeting;
    local cur = t.current();
    if cur == 0 then
        if t.gameTargetOwn and t.gameTargetOwn() then interact().confirm(); return; end   -- a Mog House's door
        local idx = M.nearest();
        if idx then t.set(idx); end
        return;
    end
    local ia = interact();
    local kind = ia.kind(cur);
    if kind == 'enemy' then
        if not ia.attacking(cur) then ia.toggleAttack(cur); end   -- (again doesn't stop: L1 + A does)
        return;
    end
    if kind == 'self' then ia.menu(cur); return; end
    if not ia.act(cur) then ia.menu(cur); end
end

---Cancel: closes a XIHQ window, else untargets (the game's Esc, as XIHQ handles the keyboard's).
---B in the world, each press the top thing: a menu (the target's, a dropdown), HUD focus (Select), the pad's
---cursor, the top window, the target; with nothing left, the mouse cursor hidden until the mouse moves or clicks
---(modules/ui/cursor: padHidden, its one owner).
M.hudFocusOff = nil;   -- (set by HUD focus: true when it was on and is now off)
function M.cancel()
    local W = require('modules.ui.widgets');
    if (W.menu or W.drop) and wm().escape() then return 'menu'; end
    if M.hudFocusOff and M.hudFocusOff() then return 'focus'; end
    if pad.vcursor and pad.vcursor.on then pad.vcursor.toggle(false); return 'cursor'; end
    if wm().escape() then return 'window'; end
    local t = o.targeting;
    if t.current() ~= 0 or (t.gameTargetOwn and t.gameTargetOwn()) then o.keys.tap(DIK_ESC, 2); return 'target'; end
    local okC, cur = pcall(require, 'modules.ui.cursor');
    if okC then cur.padHidden = true; end
    return 'hidden';
end

---X: on a target, its menu; with none, the Map.
function M.sub()
    local cur = o.targeting.current();
    if cur ~= 0 and interact().menu(cur) then
        -- by the target's name (over its head), not the mouse; the pad takes it, X again closes it
        local W = require('modules.ui.widgets');
        if W.menu then
            local ok, x, y = pcall(interact().screenPoint, cur);
            if ok and x and y then W.menu.x, W.menu.y = x + 24, y - 12; end
            W.menu.world = true;
        end
        nav.here, nav.wantInit = true, true;
        return;
    end
    M.open('areamap');
end

---Opens one of XIHQ's windows, the pad going to it.
function M.open(id)
    local w = wm();
    if not w.defs[id] then return; end
    w.open(id);
    nav.go(id);
end

local function toggleWin(id, keyId)
    local w = wm();
    if w.isOpen(id) then w.close(id); if not nav.wants() then nav.away(); end return; end
    if keyId then o.ui.onAction(keyId, false, o.targeting); else w.open(id); end
    if w.isOpen(id) then nav.go(id); end
end

M.WINDOWS = {
    win_inventory = { 'inventory', 'win_inventory' }, win_actions = { 'actions', 'win_actions' },
    win_character = { 'character', 'win_character' }, win_map = { 'areamap', 'win_map' },
    win_journal = { 'journal', 'win_journal' }, win_party = { 'members' },
};

---A pad control (its id in modules/pad/binds), in the context it came in (pad.context).
function M.act(id, ctx)
    local t = o.targeting;
    if id == 'confirm' then M.confirm();
    elseif id == 'cancel' then M.cancel();
    elseif id == 'sub' then M.sub();
    elseif (id == 'next' or id == 'prev' or id == 'next_b' or id == 'prev_b') and pad.gameTargets() then
        return;   -- "Use the game's targeting": the game's own left / right do it
    elseif id == 'next' then M.step(1, 'a');
    elseif id == 'prev' then M.step(-1, 'a');
    elseif id == 'next_b' then M.step(1, 'b');
    elseif id == 'prev_b' then M.step(-1, 'b');
    elseif id == 'enemy_next' then t.cycle(1, true);
    elseif id == 'enemy_prev' then t.cycle(-1, true);
    elseif id == 'party_next' or id == 'party_prev' then
        local idx = M.partyStep(id == 'party_next' and 1 or -1);
        if idx then t.set(idx); end
    elseif id == 'target_p1' then o.ui.targetMember(1, t);
    elseif id == 'attack' then
        local cur = t.current();
        if interact().attacking(cur) or require('lib.gamestate').engaged() then game().run('/attack off');
        elseif cur ~= 0 and interact().kind(cur) == 'enemy' then interact().toggleAttack(cur); end
    elseif id == 'lock' or id == 'jump' or id == 'heal' then
        o.keys.onAction(id, false);
    elseif id == 'autorun' then o.keys.onAction('autorun', false);   -- (XIHQ's: from standing too, as its key)
    elseif id == 'view' then o.keys.tap(require('modules.keys.init').byId.view.native[1], 3);
    elseif id == 'menu' then
        local w = wm();
        if w.isOpen('padmenu') then w.close('padmenu'); if not nav.wants() then nav.away(); end
        else w.open('padmenu'); nav.go('padmenu'); end
    elseif id == 'hud_focus' then
        local hf = require('modules.pad.hudfocus');
        if hf.toggle() and pad.vcursor and pad.vcursor.on then pad.vcursor.toggle(false); end
    elseif id == 'windows' then
        local g = package.loaded['modules.ui.menugap'];   -- the uncovered-menu hint's Report, while it's up
        if not (g and g.padReport and g.padReport()) and not nav.go() then o.say('No windows open.'); end
    elseif M.WINDOWS[id] then toggleWin(M.WINDOWS[id][1], M.WINDOWS[id][2]);
    elseif id == 'xb_next' then xbar.step(1);
    elseif id == 'xb_prev' then xbar.step(-1);
    elseif id == 'input_mode' then M.flipMode();
    elseif id == 'xb_edit' then
        local ok = pcall(function () require('modules.ui.windows.crossbar').openSettings(); end);
        if not ok then o.say('Cross hotbar settings: /xihq'); end
    end
end

---opts: { xui, keys, ui, targeting, lock, jump, camera, save, say }
---What XIHQ passed, alone (tests).
function M.with(opts) o = opts; end

---The quick switch between Gamepad and Mouse & keyboard (a keybind, the Main Menu), said in the chat log.
function M.flipMode()
    local to = pad.flipInputMode();
    if o and o.say then o.say(to == 'pad' and 'Gamepad mode.' or 'Mouse mode.'); end
    return to;
end

-- An XInput pad plugged in, read by XIHQ itself (xinput1_4: not the one Ashita hooks, so the game's reads aren't
-- touched). Only to tell the player one the game never read.
local xi14;
function M.probe()
    local ffi = require('ffi');
    if xi14 == nil then
        pcall(ffi.cdef, 'uint32_t XInputGetState(uint32_t dwUserIndex, void *pState);');
        local ok, lib = pcall(ffi.load, 'xinput1_4');
        xi14 = ok and lib or false;
    end
    if not xi14 then return false; end
    local buf = ffi.new('uint8_t[16]');
    for i = 0, 3 do
        local ok, r = pcall(xi14.XInputGetState, i, buf);
        if ok and tonumber(r) == 0 then return true; end
    end
    return false;
end

---The pad's corner hint (LB + R3: its cursor), while the pad is in use: drawn over everything at the lower right.
function M.drawHint()
    pcall(function () require('modules.ui.hudmode').frame(); end);   -- the HUD's places for the input in use
    pcall(function ()
        local imgui = require('imgui');
        require('modules.pad.overlay').draw(imgui.GetForegroundDrawList(), os.clock());
    end);
    local pad = require('modules.pad.init');
    if not pad.on or pad.context == 'off' then return; end
    local nav = require('modules.pad.nav');
    if not pad.vcursor.on and (pad.padAt or 0) < (nav.otherAt or -1) then return; end
    local imgui = require('imgui');
    local io = imgui.GetIO();
    if not (io and io.DisplaySize and io.DisplaySize.x > 0) then return; end
    local theme, W = require('modules.ui.theme'), require('modules.ui.widgets');
    local fam;
    if pad.family then local ok, f = pcall(pad.family); if ok then fam = f; end end
    local label = require('modules.pad.binds').label('l1+r3', fam);
    pad.vcursor.drawHint(imgui.GetForegroundDrawList(), io.DisplaySize.x, io.DisplaySize.y, theme.s or 1, label, W, theme);
end

---Whether a window just opened (id, its def) takes the pad: controller mode on, the window framed (not the HUD),
---Gamepad mode (or the mouse not used since the pad was), and the pad in the field, the windows, or with the game
---(a game menu has the keys: the Moogle's Delivery Box and Storage, a shop, the auction house... are XIHQ's
---windows in place of the game's, which the pad as its keys never reached). Not a window that follows the game's
---own cursor (def.gameKeys: the Moogle's menu, Yes / No, K.O.): the pad stays the game's keys there.
function M.takesPad(id, def)
    if not pad.on or type(def) ~= 'table' or def.hud then return false; end
    local ctx = pad.context;
    if ctx ~= 'field' and ctx ~= 'windows' and ctx ~= 'game' then return false; end
    if ctx == 'game' and def.gameKeys then return false; end
    if pad.inputMode() == 'mouse' and (pad.padAt or -1) < (nav.otherAt or 0) then return false; end
    return true;
end

function M.init(opts)
    o = opts;
    local xui = o.xui;
    local S = rawget(xui.settings, 'pad');
    if type(S) ~= 'table' then S = {}; xui.settings.pad = S; end
    pad.S = S;
    pad.save = o.save;
    binds.init(S, o.save);
    xbar.init(S, o.save);
    pad.binds, pad.xbar, pad.nav = binds, xbar, nav;
    pad.hudfocus = require('modules.pad.hudfocus');
    M.hudFocusOff = function () return pad.hudfocus.off(); end
    local ask = require('modules.pad.padask');
    ask.say = o.say;
    pcall(function () require('modules.ui.windows.padask').register(wm()); end);
    pad.assign = function (b, pressed)
        local ok, r = pcall(function () return require('modules.ui.windows.crossbar').assignInput(b, pressed); end);
        return ok and r == true;
    end;
    local gamestate = require('lib.gamestate');
    pad.sys.now = os.clock;
    pad.sys.on = function ()
        local s = xui.settings;
        if rawget(s, 'classic') == true or not s.ui.enabled then return false; end
        return gamestate.loggedIn() and gamestate.inWorld();   -- (events too: the pad is the keyboard there)
    end
    pad.sys.bypass = function () return o.keys.bypass(); end
    pad.sys.menu = function () return gamestate.menu(); end
    pad.sys.event = function () return gamestate.event(); end
    pad.sys.tap = function (dik, polls) o.keys.tap(dik, polls); end
    pad.sys.act = M.act;
    -- "Use the game's targeting" (settings ui.game_target): the D-pad's left / right are the game's own
    pad.gameTargets = function () return rawget(xui.settings.ui, 'game_target') == true; end
    pad.onStart = function (via)
        nav.shim();
        if pad.inputMode() == nil then return; end   -- (the "Gamepad detected" prompt asks)
        o.say(('Controller mode on (%s). Start: Main Menu; hold L2 / R2: cross hotbar.'):format(via));
    end
    pad.onLate = function ()
        local ok, why = pcall(function () return require('modules.pad.gamesetting').problem(); end);
        o.say((ok and why) or 'A controller was plugged in after the game started. Restart the game with it plugged in to use it.');
    end
    pad.sys.probe = M.probe;
    -- LB + the right stick up / down: XIHQ's camera zooms (its wheel's limits); with it off, the game's zoom keys
    local zoomOwed = 0;
    pad.zoom = function (steps)
        local cam = require('modules.camera.init');
        local ok, done = pcall(cam.zoom, steps);
        if ok and done then zoomOwed = 0; return; end
        zoomOwed = zoomOwed + steps;
        local k = require('modules.keys.init').byId;
        while math.abs(zoomOwed) >= 1 do
            local a = k[zoomOwed > 0 and 'zoom_in' or 'zoom_out'];
            if a and a.native then o.keys.tap(a.native[1], 2); end
            zoomOwed = zoomOwed - (zoomOwed > 0 and 1 or -1);
        end
    end
    pad.camHold = function (on)
        local cam = package.loaded['modules.camera.init'];
        if cam then cam.padHold = on == true; end
    end
    pad.vcursor.sys.say = o.say;
    pad.sys.gameInvert = function (axis)
        local gc = require('modules.ui.gameconfig');
        return gc.ready() and gc.get(require('modules.ui.linked').INVERT[axis]) == 1;
    end
    pad.family = function () return require('modules.ui.windows.crossbar').family(); end
    nav.sys.act = function (id) M.act(id, 'windows'); end
    xbar.sys.use = function (set, n)
        return require('modules.ui.windows.crossbar').use(set, n);
    end
    xbar.sys.say = o.say;
    xbar.sys.petOut = function () return require('modules.ui.pethotbar').pet() ~= nil; end
    -- a window opened while the pad is in use (a shop by talking, a trade asked for): the pad goes to it
    local w = wm();
    local open0 = w.open;
    w.open = function (id, ...)
        local was = w.isOpen(id);
        open0(id, ...);
        if not was and M.takesPad(id, w.defs[id]) then
            -- (from a game menu: when it closes with that menu still up, the pad goes back to it, nav.gameReturn)
            if pad.context == 'game' then nav.fromGame = id; end
            nav.go(id);
        end
    end
    pcall(function () require('modules.ui.windows.crossbar').register(w); end);
    pcall(function () require('modules.ui.windows.padmenu').register(w); end);
end

---Settings of another character.
function M.settingsChanged(s)
    local S = rawget(s, 'pad');
    if type(S) ~= 'table' then S = {}; s.pad = S; end
    pad.S = S;
    pcall(function () require('modules.pad.padask').reset(); end);
    binds.init(S, o and o.save);
    xbar.init(S, o and o.save);
end

function M.unload()
    -- the pad cursor's A / X held as a mouse button (Windows-wide): let go, or it stays down on the whole desktop
    -- until a real click (review M3)
    pcall(function () if pad.vcursor then pad.vcursor.letGo(); end end);
    pcall(nav.leave);
    pcall(nav.unshim);
end

return M;
