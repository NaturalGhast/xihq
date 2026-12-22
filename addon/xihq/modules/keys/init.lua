--[[
* XIHQ - game key remapping.
*
* The game reads the keyboard as a DirectInput key state (key_state): one byte per key, held or not. Each
* of the game's controls listed here has its own key in the game (its "native" key). You pick the key
* you want for it; each frame XIHQ rewrites the key state so the game sees the native key held while
* yours is. Keys you haven't changed pass as they are.
*
* Left alone (the game gets the keyboard as it is): while a game menu or an event is open, and while Ctrl
* or Alt is held (macro palettes and the game's Ctrl/Alt shortcuts), unless that is one of your binds. Not its
* menu shortcuts (Ctrl/Alt + I, M, J, W, B, E, -, ...) while XIHQ's windows are on: those open XIHQ's window
* for that menu, or nothing (M.GAME_SHORTCUTS, modules/keys/gamekeys); its chat-line ones stay the game's.
*
* A bind can hold modifiers: Ctrl+, Alt+ and Shift+ a key (dik.SHIFT/CTRL/ALT bits over the key, Alt+X =
* 0x42D). Ctrl/Alt binds need exactly those modifiers; a plain bind also works with Shift held (strafe,
* Shift-clicks), unless Shift+that key is a bind of its own. The game never sees a bind's key; for one of
* its own controls on a Ctrl/Alt/Shift bind it sees the control's key alone.
*
* Each control has two keys, both live: Primary (S.binds, as ever) and Secondary (S.binds2, none to start). A key
* is on one slot of one control at a time: putting it on another control takes it from the first (on this control's
* other slot it stays where it is).
*
* "always" controls (XIHQ on / off) work while XIHQ's keys are off too, menus and events included.
*
* "Turn" is XIHQ's own control: it turns the character and the camera (as A/D do in WoW). While the
* right button steers, or the game's lock-on holds a target, it strafes instead (round the target, locked on).
*
* Some controls are XIHQ's alone (own): opening its windows, its hotbars. The game never sees their keys;
* pressing one calls M.onAction. Two of the game's own controls (Switch target, Main menu) become XIHQ's
* while its windows are on (M.ownActive says so): Tab cycles targets and '-' opens XIHQ's menu.
--]]

local dik      = require('modules.keys.dik');
local debug    = require('lib.debug');
local ffi      = require('ffi');

local M = {};
local S;

local W, A, SK, D = 0x11, 0x1E, 0x1F, 0x20;

-- The game's controls. native: the keys the game knows it by. shift: also hold Shift (the game's strafe,
-- which keeps the character facing ahead). turn: XIHQ turns the character (-1 left, 1 right).
M.ACTIONS = {
    { id = 'forward',      group = 'Movement', label = 'Move forward',          native = { W } },
    { id = 'back',         group = 'Movement', label = 'Move back',             native = { SK } },
    { id = 'left',         group = 'Movement', label = 'Move left (turns to run)', native = { A } },
    { id = 'right',        group = 'Movement', label = 'Move right (turns to run)', native = { D } },
    { id = 'backpedal',    group = 'Movement', label = 'Back up (keep facing)',  native = { SK }, shift = true },
    { id = 'strafe_left',  group = 'Movement', label = 'Strafe left',           native = { A }, shift = true },
    { id = 'strafe_right', group = 'Movement', label = 'Strafe right',          native = { D }, shift = true },
    { id = 'turn_left',    group = 'Movement', label = 'Turn left',             turn = -1, steer = { A } },
    { id = 'turn_right',   group = 'Movement', label = 'Turn right',            turn = 1,  steer = { D } },
    { id = 'walk',         group = 'Movement', label = 'Walk / run',            native = { 0x13 } },
    { id = 'autorun',      group = 'Movement', label = 'Auto-run',              native = { 0x47 }, own = true, key = 0x45 },   -- Num Lock (as in WoW); XIHQ's: starts it from standing too (camera.autoRunKey)
    { id = 'jump',         group = 'Movement', label = 'Jump',                  own = true, key = 0x39 },   -- Space
    { id = 'heal',         group = 'Movement', label = 'Heal (rest / stand)',   own = true, key = 0x2D },   -- X: /heal

    { id = 'cam_left',     group = 'Camera',   label = 'Camera left',           native = { 0x24 }, key = 0xCB },   -- the arrow keys turn the camera
    { id = 'cam_right',    group = 'Camera',   label = 'Camera right',          native = { 0x26 }, key = 0xCD },
    { id = 'cam_up',       group = 'Camera',   label = 'Camera up',             native = { 0x17 }, key = 0xC8 },   -- (I is the Inventory, as in FFXIV)
    { id = 'cam_down',     group = 'Camera',   label = 'Camera down',           native = { 0x25 }, key = 0xD0 },
    { id = 'zoom_in',      group = 'Camera',   label = 'Zoom in',               native = { 0x33 } },
    { id = 'zoom_out',     group = 'Camera',   label = 'Zoom out',              native = { 0x34 } },
    { id = 'view',         group = 'Camera',   label = 'First person / third',  native = { 0x2F } },

    { id = 'nearest',      group = 'Targeting', label = 'Target nearest',       native = { 0x42 } },
    { id = 'cycle',        group = 'Targeting', label = 'Switch target',        native = { 0x0F } },
    -- XIHQ's Tab filters (modules/targeting): Switch target uses the first, these the second; "back" steps the
    -- other way (Shift+Tab does that for Switch target, unless Shift is the second filter's modifier)
    { id = 'cycle_back',   group = 'Targeting', label = 'Switch target back',   own = true, key = 0 },
    { id = 'cycle_b',      group = 'Targeting', label = 'Switch target (filter 2)', own = true, key = dik.CTRL + 0x0F },
    { id = 'cycle_b_back', group = 'Targeting', label = 'Switch target back (filter 2)', own = true,
      key = dik.CTRL + dik.SHIFT + 0x0F },
    -- XIHQ's: lock on / off, and it stays on through a change of target (the game's own lock key, H, is pressed
    -- for it: modules/camera/lock)
    { id = 'lock',         group = 'Targeting', label = 'Lock on / off',        native = { 0x23 }, own = true },
    -- Confirm: the game's Enter (menus); with "Use Confirm keybind" on, XIHQ's: it interacts with the target
    { id = 'confirm',      group = 'Targeting', label = 'Confirm',              native = { 0x1C } },
    { id = 'cancel',       group = 'Targeting', label = 'Cancel',               native = { 0x01 } },
    -- F1 you, F2-F6 your party, in the party list's order (as FFXIV and the game's own F-keys)
    { id = 'target_p1',    group = 'Targeting', label = 'Target yourself',      own = true, key = 0x3B },
    { id = 'target_p2',    group = 'Targeting', label = 'Target party member 2', own = true, key = 0x3C },
    { id = 'target_p3',    group = 'Targeting', label = 'Target party member 3', own = true, key = 0x3D },
    { id = 'target_p4',    group = 'Targeting', label = 'Target party member 4', own = true, key = 0x3E },
    { id = 'target_p5',    group = 'Targeting', label = 'Target party member 5', own = true, key = 0x3F },
    { id = 'target_p6',    group = 'Targeting', label = 'Target party member 6', own = true, key = 0x40 },
    -- Check (consider) the target: the game's own /check <t>. Ctrl+C
    { id = 'check',        group = 'Targeting', label = 'Check target',         own = true, key = dik.CTRL + 0x2E },

    { id = 'menu',         group = 'Menus',    label = 'System menu',           native = { 0x0C }, own = 'dynamic' },
    { id = 'input_mode',   group = 'Menus',    label = 'Toggle gamepad / mouse mode', own = true, key = 0 },
    { id = 'win_character', group = 'Menus',   label = 'Character',             own = true, key = 0x2E },   -- C
    { id = 'win_inventory', group = 'Menus',   label = 'Inventory',             own = true, key = 0x17 },   -- I (as in FFXIV)
    { id = 'win_actions',  group = 'Menus',    label = 'Actions',               own = true, key = 0x19 },   -- P
    { id = 'win_armoury',  group = 'Menus',    label = 'Armoury Chest',         own = true, key = 0 },
    { id = 'win_map',      group = 'Menus',    label = 'Map',                   own = true, key = 0x32 },   -- M
    { id = 'win_journal',  group = 'Menus',    label = 'Journal (key items, quests)', own = true, key = 0x24 },   -- J
    { id = 'win_synth',    group = 'Menus',    label = 'Synthesis',             own = true, key = 0x31 },   -- N (FFXIV's Crafting Log)
    { id = 'win_currency', group = 'Menus',    label = 'Currency',              own = true, key = 0 },
    { id = 'win_roe',      group = 'Menus',    label = 'Records of Eminence',   own = true, key = 0 },
    { id = 'win_gearsets', group = 'Menus',    label = 'Gear Set',              own = true, key = 0 },
    { id = 'win_trade',    group = 'Menus',    label = 'Trade (to the targeted NPC)', own = true, key = 0 },
    { id = 'win_social',   group = 'Menus',    label = 'Social',                own = true, key = 0x18 },   -- O: Player Search first
    { id = 'win_linkshell', group = 'Menus',   label = 'Linkshells',            own = true, key = 0 },
    -- everything of XIHQ off (the game's own UI, camera, keys and chat) and back: Ctrl+Shift+X
    { id = 'xihq_toggle', group = 'Menus',    label = 'XIHQ on / off (classic UI)', own = true, always = true,
      key = dik.CTRL + dik.SHIFT + 0x2D },
    -- all of XIHQ's drawing hidden and back, for screenshots (modules/ui/hideall): Ctrl+Z
    { id = 'ui_hide',     group = 'Menus',    label = 'Hide XIHQ (screenshots)', own = true, key = dik.CTRL + 0x2C },
    -- a screenshot with XIHQ's windows (lib/shot): PrintScreen, kept from Ashita's own /screenshot bind. Windows
    -- may send PrintScreen as a key message alone: xihq.lua's key event takes that, in menus and classic mode too
    { id = 'screenshot',  group = 'Menus',    label = 'Screenshot', own = true, key = 0xB7 },
};
-- Switch target is XIHQ's (cycles targets) while its targeting is on; Confirm, while "Use Confirm keybind" is.
for _, a in ipairs(M.ACTIONS) do if a.id == 'cycle' or a.id == 'confirm' then a.own = 'dynamic'; end end
-- Hotbar keys: the first ten slots of bar 1 on 1-0, of bar 2 on Shift+1-0, of bar 3 on Ctrl+1-0; the rest on
-- none until you pick keys (10 bars of 12, as modules/ui/hotbars.lua). A key is the bar's slot: it uses what
-- the set the bar shows has there. (Defaults: a key you put on another control yourself takes it from them.)
local BAR_MODS = { [1] = 0, [2] = dik.SHIFT, [3] = dik.CTRL };
M.ACTIONS[#M.ACTIONS + 1] = { id = 'hb_next', group = 'Hotbars', own = true, label = 'Next hotbar page', key = 0 };
M.ACTIONS[#M.ACTIONS + 1] = { id = 'hb_prev', group = 'Hotbars', own = true, label = 'Previous hotbar page', key = 0 };
for bar = 1, 10 do
    for n = 1, 12 do
        M.ACTIONS[#M.ACTIONS + 1] = { id = ('hb%d_%d'):format(bar, n), group = 'Hotbars', own = true,
            label = ('Hotbar %d, slot %d'):format(bar, n),
            key = (BAR_MODS[bar] and n <= 10) and (BAR_MODS[bar] + (n == 10 and 0x0B or n + 1)) or 0 };
    end
end
-- Chat: XIHQ's chat input opened on a channel (chat: its prefix, as the game puts it in its own line; 'reply': a
-- tell to the last tell's sender). XIHQ's while its chat and windows are on (else not keys of XIHQ's at all: the
-- game's). Each starts on the game's own Ctrl shortcut for it (slot: its Ctrl/Alt slot in your key settings,
-- modules/keys/gamekeys); Alt+ that key works too until you move the control.
local CHAT = {
    { 'chat_open', 'Open chat', '' },
    { 'chat_say', 'Say', '/say ', 21 }, { 'chat_party', 'Party', '/party ', 22 }, { 'chat_tell', 'Tell', '/tell ', 23 },
    { 'chat_reply', 'Reply', 'reply', 25 }, { 'chat_ls', 'Linkshell', '/linkshell ', 24 },
    { 'chat_ls2', 'Linkshell 2', '/linkshell2 ', 27 }, { 'chat_unity', 'Unity', '/unity ', 26 },
    { 'chat_assist', 'Assist', '/assiste ', 28 },
};
local MOD_DEFAULT = require('modules.keys.gamekeys').MOD_DEFAULT;
local function chatKey(slot, mod)
    if not slot then return 0; end
    local k = mod and mod[slot];
    if k == nil then k = MOD_DEFAULT[slot + 1] or 0; end
    return k ~= 0 and (dik.CTRL + k) or 0;
end
for _, c in ipairs(CHAT) do
    M.ACTIONS[#M.ACTIONS + 1] = { id = c[1], group = 'Chat', label = c[2], own = 'dynamic', chat = c[3], slot = c[4],
        key = chatKey(c[4]) };
end
M.byId = {};
for _, a in ipairs(M.ACTIONS) do M.byId[a.id] = a; end
M.GROUPS = { 'Movement', 'Camera', 'Targeting', 'Menus', 'Chat', 'Hotbars' };

-- Presets: the key each control starts on (0 = none). Anything not listed is on its native key.
M.PRESETS = {
    game = { label = "The game's keys", keys = {
        backpedal = 0, strafe_left = 0, strafe_right = 0, turn_left = 0, turn_right = 0,
    } },
    wow = { label = 'A / D turn, Q / E strafe', keys = {
        back = 0, left = 0, right = 0,
        backpedal = SK, strafe_left = 0x10, strafe_right = 0x12, turn_left = A, turn_right = D,
    } },
};
M.PRESET_ORDER = { 'game', 'wow' };

-- Movement mode (the A / D turn layout's controls) may be held off by XIHQ on another server (modules/unsupported):
-- these controls are then on the game's own keys, whatever the layout or your binds say (both kept as set).
M.movementOk = function () return true; end
M.MOVEMENT = {};
for id in pairs(M.PRESETS.wow.keys) do M.MOVEMENT[id] = true; end
local function gated(id) return M.MOVEMENT[id] == true and M.movementOk() ~= true; end
M.movementHeld = gated;

-- Move left / right (the game's A / D: the character turns to run that way) and Turn left / right (XIHQ turns it
-- in place) are two ways to use the same keys: each layout uses one pair and leaves the other without keys, so
-- the list of keys shows the pair in use (both kept: the XI layout needs Move left / right).
M.PAIRS = { left = 'move', right = 'move', turn_left = 'turn', turn_right = 'turn' };
M.PRESET_PAIR = { game = 'move', wow = 'turn' };

---Whether a control is in the list of keys: all with showAll; of the two pairs, the one the layout uses, and
---the other once you've put a key on either of it yourself.
function M.listed(a, showAll)
    local pair = M.PAIRS[a.id];
    if not pair or showAll then return true; end
    local preset = S and rawget(S, 'preset') or 'game';
    if M.movementOk() ~= true then preset = 'game'; end
    if pair == (M.PRESET_PAIR[preset] or 'move') then return true; end
    for _, t in ipairs({ S and rawget(S, 'binds'), S and rawget(S, 'binds2') }) do
        for id, p in pairs(M.PAIRS) do
            if p == pair and type(t) == 'table' and (tonumber(rawget(t, id)) or 0) ~= 0 then return true; end
        end
    end
    return false;
end

M.SLOTS = 2;   -- Primary and Secondary
local TABLE = { 'binds', 'binds2' };

---Whether v is a key a control can be on: 0 (none), or a key 1-255 with Shift / Ctrl / Alt bits over it.
function M.validKey(v)
    if type(v) ~= 'number' or v ~= v or v < 0 or v > 0x7FF or v ~= math.floor(v) then return false; end
    return v == 0 or v % 256 ~= 0;
end

---Saved keys made safe (settings edited by hand, or written by an older or broken build): a number saved as text
---read as the number; anything else not a key dropped (the control back on its default); a table that isn't one
---replaced. Says in the log what it dropped.
function M.clean(s)
    if type(s) ~= 'table' then return; end
    for _, name in ipairs(TABLE) do
        local t = rawget(s, name);
        if t ~= nil and type(t) ~= 'table' then
            debug.log('keys: saved %s is not a list (%s): cleared', name, tostring(t));
            t = {};
            s[name] = t;
        end
        if t then
            local fix = {};
            for id, v in pairs(t) do
                local n = tonumber(v);
                if type(id) ~= 'string' then   -- (not a control's name; a name not known now is kept)
                    fix[#fix + 1] = { id, nil, v };
                elseif type(v) ~= 'number' and n and M.validKey(n) then
                    fix[#fix + 1] = { id, n, v };
                elseif not M.validKey(type(v) == 'number' and v or nil) then
                    fix[#fix + 1] = { id, nil, v };
                end
            end
            for _, f in ipairs(fix) do
                t[f[1]] = f[2];
                debug.log('keys: saved %s.%s = %s %s', name, tostring(f[1]), tostring(f[3]),
                    f[2] and ('read as ' .. f[2]) or 'is not a key: dropped');
            end
        end
    end
end

---Your keys for a slot (S.binds, S.binds2), made if missing.
local function slotTable(slot)
    local name = TABLE[slot] or 'binds';
    local t = rawget(S, name);
    if type(t) ~= 'table' then t = {}; S[name] = t; end
    return t;
end

---The key a control is on now (0: none). slot 2: its Secondary key (none to start; none while movement is held).
function M.keyFor(id, slot)
    if (slot or 1) ~= 1 then
        if gated(id) then return 0; end
        local t = S and rawget(S, 'binds2');
        local own = type(t) == 'table' and rawget(t, id) or nil;
        return tonumber(own) or 0;
    end
    if gated(id) then
        local g = M.PRESETS.game.keys[id];
        if g ~= nil then return g; end
        local a = M.byId[id];
        return a.native and a.native[1] or 0;
    end
    local own = S and S.binds and S.binds[id];
    if own ~= nil then return own; end
    local preset = M.PRESETS[S and S.preset or 'game'] or M.PRESETS.game;
    local p = preset.keys[id];
    if p ~= nil then return p; end
    local a = M.byId[id];
    if a.key ~= nil then
        -- a default gives way to a key you put another control on yourself (a default new since you did)
        if a.key ~= 0 then
            for _, name in ipairs(TABLE) do
                local b = S and rawget(S, name);
                if type(b) == 'table' then
                    for other, k in pairs(b) do
                        if k == a.key and (other ~= id or name ~= 'binds') then return 0; end
                    end
                end
            end
        end
        return a.key;
    end
    return a.native and a.native[1] or 0;
end

---The key to show for a control (its Primary, else its Secondary; 0: none).
function M.keyShown(id)
    local k = M.keyFor(id);
    if k and k ~= 0 then return k; end
    return M.keyFor(id, 2);
end

M.ownActive = function () return false; end   -- set by XIHQ: true while its windows/targeting take a control

---True when a control is XIHQ's own right now (its key goes to XIHQ, not the game).
function M.isOwn(a)
    if a.chat then return M.chatOn() == true and M.windowsOn() == true; end
    return a.own == true or (a.own == 'dynamic' and M.ownActive(a.id) == true);
end

---Whether a control is on its default keys (none of yours on either slot).
function M.isDefault(id)
    for _, name in ipairs(TABLE) do
        local t = S and rawget(S, name);
        if type(t) == 'table' and rawget(t, id) ~= nil then return false; end
    end
    return true;
end

-- ---------------------------------------------------------------- the rewrite

local map = {};        -- { key = bind, base = its key, mods = its modifiers, action = a, own = XIHQ's }
local fullNow = false;   -- the game's Full keyboard at the last rebuild (M.fullKeyboard)
local chatOwn;         -- XIHQ's chat and windows on at the last rebuild (its Chat controls in the map)
local managed = {};    -- keys whose byte XIHQ writes (plain binds' and the game's own)
M.changed = {};        -- keys whose meaning changed (their window/buffered events are kept from the game)

---XIHQ's keys now (its keymap): { { key, id, label } } (key: dik with its modifier bits). For lib/ashitabinds.
function M.bindList()
    local out = {};
    for _, m in ipairs(map) do
        if m.key and m.key ~= 0 and m.action then
            out[#out + 1] = { key = m.key, id = m.action.id, label = m.action.label or m.action.id };
        end
    end
    return out;
end

-- What the game sees for the binds hit (a list of map entries).
local function outputs(hits, steering)
    local out, turn, seen = {}, 0, {};
    for _, m in ipairs(hits) do
        if not seen[m.action] then   -- (a control's two keys held at once: still one control)
            seen[m.action] = true;
            local a = m.action;
            if m.own then
                -- XIHQ's: the game sees nothing
            elseif a.turn then
                if steering then
                    for _, g in ipairs(a.steer) do out[g] = true; end
                    out[dik.LSHIFT] = true;
                else
                    turn = turn + a.turn;
                end
            else
                for _, g in ipairs(a.native) do out[g] = true; end
                if a.shift then out[dik.LSHIFT] = true; end
            end
        end
    end
    return out, turn;
end

---Works out what each key does, after a settings change.
function M.rebuild()
    map, managed, M.changed = {}, {}, {};
    if not S then return; end
    local okG, gk, why = pcall(M.gameKeys);
    if not okG then gk, why = nil, gk; end
    M.useGameKeys(gk);
    if debug.on then
        local s = {};
        for k, m in pairs(M.MENU_KEYS) do s[#s + 1] = ('%s %s'):format(m, dik.name(k)); end
        table.sort(s);
        debug.log('keys: the game\'s keys %s; its window keys: %s', gk and 'read from its settings'
            or ('are its defaults (%s)'):format(tostring(why or 'not read')), table.concat(s, ', '));
    end
    chatOwn = M.chatOn() == true and M.windowsOn() == true;
    for _, a in ipairs(M.ACTIONS) do
        for _, g in ipairs(a.native or a.steer or {}) do managed[g] = true; end
        local first;
        if a.id == 'jump' and M.jumpOn() == false then goto next; end   -- (jump off: Space is chat's or the game's)
        if a.chat and not chatOwn then goto next; end   -- (XIHQ's chat off: its keys the game's)
        for slot = 1, M.SLOTS do
            local k = M.keyFor(a.id, slot);
            if k and k ~= 0 and k ~= first then
                first = first or k;
                local base, mods = dik.split(k);
                if mods == 0 then managed[base] = true; end
                map[#map + 1] = { key = k, base = base, mods = mods, action = a, own = M.isOwn(a) };
            end
        end
        ::next::
    end
    -- the number pad's - (the game's main menu in its own pad layout, which its key settings don't hold): the
    -- System menu's as well, as - is (XIHQ's menu, or the game's through its key), unless a control of yours is on it
    local menuA, onNum = M.byId.menu, false;
    for _, m in ipairs(map) do if m.key == M.NUM_MENU then onNum = true; end end
    if menuA and not onNum then
        managed[M.NUM_MENU] = true;
        map[#map + 1] = { key = M.NUM_MENU, base = M.NUM_MENU, mods = 0, action = menuA, own = M.isOwn(menuA) };
    end
    -- the number pad's Enter is Enter, as in the game: what is on Enter (Confirm) is on it too, unless a control of
    -- yours is on it (a press of either is kept from the game alike: enterPressed)
    local onNumEnter, viaEnter = false, {};
    for _, m in ipairs(map) do
        if m.key == M.NUM_ENTER then onNumEnter = true; end
        if m.key == M.ENTER then viaEnter[#viaEnter + 1] = m; end
    end
    if not onNumEnter then
        for _, m in ipairs(viaEnter) do
            map[#map + 1] = { key = M.NUM_ENTER, base = M.NUM_ENTER, mods = 0, action = m.action, own = m.own };
        end
    end
    -- A key whose output, pressed alone, is not itself has a new meaning.
    for k in pairs(managed) do
        local hits = {};
        for _, m in ipairs(map) do if m.key == k then hits[#hits + 1] = m; end end
        local out = outputs(hits, false);
        local same = out[k] == true;
        for g in pairs(out) do if g ~= k then same = false; end end
        if not same then M.changed[k] = true; end
    end
    -- the Full keyboard: these are letters to the game (typed in its chat): their presses kept from it
    local okF, full = pcall(M.fullKeyboard);
    fullNow = okF and full == true;
    if fullNow then
        for k in pairs(M.fullKeys()) do if managed[k] then M.changed[k] = true; end end
    end
end

M.turnAxis = 0;
M.steering = function () return false; end   -- set by XIHQ: true while the right button steers
M.lockedOn = function () return false; end   -- set by XIHQ: true while the game's lock-on holds a target
M.bypass = function () return false; end     -- set by XIHQ: true while a menu or an event has the keys

M.mouseReady = function () return false; end;
M.mouseHeld = function () return nil; end;
local mousePress, mouseUp, mousePoll = {}, {}, {};

local function inputDown(p, key)
    if dik.MOUSE[key] then return mousePoll[key] == true; end
    return p[key] >= 0x80;
end

local function clearInput(p, key)
    if not dik.MOUSE[key] then p[key] = 0; end
end

-- Binds with modifiers (Ctrl/Alt/Shift) whose key is down with exactly those held. only: a filter.
-- True while one of XIHQ's text boxes has the keyboard: Ctrl+C, V, X, A, Z are its editing keys, not binds.
local function inTextBox()
    if M.typing() == true then return true; end   -- (the game's chat line too)
    local ok, io = pcall(M.imguiIO);
    return ok and io ~= nil and io.WantTextInput == true;
end
local function comboHits(p, held, only)
    local hits = {};
    for _, m in ipairs(map) do
        if m.mods ~= 0 and m.mods == held and inputDown(p, m.base) and (not only or only(m)) then
            if m.action.id == 'check' and inTextBox() then return {}; end
            hits[#hits + 1] = m;
        end
    end
    return hits;
end
local function always(m) return m.action.always == true; end

local function mouseBinding(key, mods, free)
    local plain;
    for _, m in ipairs(map) do
        if m.base == key and (free or always(m)) then
            if m.mods == mods then return m; end
            if mods == dik.SHIFT and m.mods == 0 then plain = m; end
        end
    end
    return plain;
end

---Hold a side button through the same key-state path as a keyboard bind. Queue the first poll
---even when the release is delivered before the game polls DirectInput.
local function sampleMouse(held, free)
    mousePoll[dik.MOUSE4], mousePoll[dik.MOUSE5] = nil, nil;
    if not next(mousePress) then return; end
    if M.capturing or not M.mouseReady() then mousePress = {}; return; end
    for key, press in pairs(mousePress) do
        if mouseBinding(key, held, free) then
            local down = press.down and M.mouseHeld(dik.MOUSE[key]) ~= false;
            mousePoll[key] = press.queued or down;
            press.down, press.queued = down, false;
            if not down then mousePress[key] = nil; end
        else
            mousePress[key] = nil;
        end
    end
end

-- The game's own Ctrl/Alt shortcuts to its menus: Items (I), Equipment (E), Abilities (J), Weapon Skills (W).
-- While XIHQ's windows are on they never reach the game (its menus mustn't open); with XIHQ's keys free they
-- open XIHQ's windows instead. A bind of yours on the same Ctrl/Alt+key comes first. The game's chat line
-- being typed in keeps them. 'blocked': kept from the game, nothing of XIHQ's opens (its Z shortcut: Ctrl+Z
-- is XIHQ's Hide).
M.GAME_SHORTCUTS = require('modules.keys.gamekeys').defaultShortcuts();   -- (the game's defaults: all its slots)
M.windowsOn = function () return false; end   -- set by XIHQ: true while its windows stand in for the game's menus
M.typing = function () return false; end      -- set by XIHQ: true while the game's chat line has the keys

-- The game's own key assignment (its Config > Keyboard settings: modules/keys/gamekeys): its controls' keys are
-- read from your character's settings, not taken as the defaults above, so a key you moved in the game's settings
-- (the main menu from - to R) is the one XIHQ presses for that control, and the one it keeps from the game.
M.gameKeys = function () return nil; end   -- set by XIHQ: gamekeys.load (nil and why: the defaults)
-- The game's Full keyboard (its Keyboard Size setting): its controls are on the number pad and the arrows, and the
-- letters that are its controls on the Compact sizes type in its chat. XIHQ works with the Compact keys throughout
-- (the camera reads them after this module); M.toFull turns them into Full's last of all. Checked in game 2026-12-11,
-- but for the lock's.
M.fullKeyboard = function () return false; end   -- set by XIHQ: true on the Full keyboard
M.FULL = {
    forward = 0x48, back = 0x50, left = 0x4B, right = 0x4D,              -- Num 8 2 4 6
    cam_up = 0xC8, cam_down = 0xD0, cam_left = 0xCB, cam_right = 0xCD,   -- the arrows
    zoom_in = 0x49, zoom_out = 0x51, view = 0x4C,                        -- Num 9 3, Num 5
    walk = 0xB5, lock = 0x37,                                            -- Num /, Num *
};

---{ [the game's Compact key] = its Full key } for its controls.
function M.fullKeys()
    local out = {};
    for id, full in pairs(M.FULL) do
        local a = M.byId[id];
        local k = a.native and a.native[1];
        if k then out[k] = full; end
    end
    return out;
end

---key_state, after everything that reads or writes the game's keys: on the Full keyboard, what XIHQ presses for the
---game becomes the Full keys. Not while XIHQ's keys stand aside (off, a menu, an event, Ctrl or Alt held, typing).
function M.toFull(e)
    if not fullNow or not M.writing or not e.data_raw then return; end
    local p = ffi.cast('uint8_t*', e.data_raw);
    local press = {};
    for k, full in pairs(M.fullKeys()) do
        if p[k] >= 0x80 then press[full] = true; p[k] = 0; end
    end
    for k in pairs(press) do p[k] = 0x80; end
end
M.writing = false;   -- this poll's keys are XIHQ's remap (M.toFull)

M.jumpOn = function () return true; end   -- set by XIHQ: false when the jump is turned off (its key then goes unbound)
M.chatOn = function () return false; end   -- set by XIHQ: true while XIHQ's chat stands in for the game's log
M.gameMenu = function () return ''; end    -- set by XIHQ: the game's menu with the focus (gamestate.menu)
M.now = os.clock;
local DEFAULT = { native = {}, steer = {}, shortcuts = {} };
for _, a in ipairs(M.ACTIONS) do DEFAULT.native[a.id], DEFAULT.steer[a.id] = a.native, a.steer; end
for k, id in pairs(M.GAME_SHORTCUTS) do DEFAULT.shortcuts[k] = id; end
-- the game's plain keys that open one of its windows (main menu, log window): kept from it while XIHQ's
-- windows are on (and, for the log, its chat), unless one of the game's controls of yours presses that key
M.DEFAULT_MENU_KEYS = { [0x0C] = 'menuwind', [0x21] = 'logwindo' };
M.ENTER, M.NUM_ENTER = 0x1C, 0x9C;
M.NUM_MENU = 0x4A;   -- the number pad's -: the game's main menu in its pad layout (fixed: not in its key settings)
M.MENU_KEYS = {};
for k, m in pairs(M.DEFAULT_MENU_KEYS) do M.MENU_KEYS[k] = m; end
-- controls that use another's key (with Shift, or steering): { id = the control whose key it is }
local SAME_KEY = { backpedal = 'back', strafe_left = 'left', strafe_right = 'right' };
local STEER_KEY = { turn_left = 'left', turn_right = 'right' };
M.learned = {};   -- keys found opening a game window this session (the backstop): kept from it as well
M.learnedMods = {};   -- Ctrl/Alt keys found opening one of the game's menus (the backstop): XIHQ id or 'blocked'

---Takes the game's key assignment (gamekeys.layout, nil: the game's defaults) for the controls' native keys,
---the menu shortcuts and the window keys.
function M.useGameKeys(gk)
    for _, a in ipairs(M.ACTIONS) do a.native, a.steer = DEFAULT.native[a.id], DEFAULT.steer[a.id]; end
    for _, a in ipairs(M.ACTIONS) do if a.slot then a.key = chatKey(a.slot, gk and gk.mod); end end
    M.GAME_SHORTCUTS = {};
    for k, id in pairs(DEFAULT.shortcuts) do M.GAME_SHORTCUTS[k] = id; end
    M.MENU_KEYS = {};
    for k, m in pairs(M.DEFAULT_MENU_KEYS) do M.MENU_KEYS[k] = m; end
    if gk then
        local function key(id) local k = gk.native[id]; return (k and k ~= 0) and { k } or {}; end
        for _, a in ipairs(M.ACTIONS) do
            if gk.native[a.id] ~= nil and a.native then a.native = key(a.id); end
            if SAME_KEY[a.id] and gk.native[SAME_KEY[a.id]] ~= nil then a.native = key(SAME_KEY[a.id]); end
            if STEER_KEY[a.id] and gk.native[STEER_KEY[a.id]] ~= nil then a.steer = key(STEER_KEY[a.id]); end
        end
        M.GAME_SHORTCUTS = {};
        for k, id in pairs(gk.shortcuts or {}) do M.GAME_SHORTCUTS[k] = id; end
        M.MENU_KEYS = {};
        for k, m in pairs(gk.windows or {}) do M.MENU_KEYS[k] = m; end
    end
    for k, m in pairs(M.learned) do if not M.MENU_KEYS[k] then M.MENU_KEYS[k] = m; end end
    for k, id in pairs(M.learnedMods) do if not M.GAME_SHORTCUTS[k] then M.GAME_SHORTCUTS[k] = id; end end
end

-- one of the game's controls of yours (not XIHQ's own) whose native key is k: the game gets k for it
local function gameControlOn(k)
    for _, a in ipairs(M.ACTIONS) do
        if not M.isOwn(a) then
            for _, g in ipairs(a.native or {}) do if g == k then return true; end end
        end
    end
    return false;
end

---True while a plain press of key k is the game's key for one of its windows that XIHQ keeps from it (main menu,
---log window), with XIHQ's windows on and the game's chat line not being typed in.
function M.menuKeyKept(k)
    local m = k and M.MENU_KEYS[k];
    if not m or (M.heldMods or 0) >= dik.CTRL then return false; end
    if M.windowsOn() ~= true or M.typing() == true then return false; end
    if m == 'logwindo' and M.chatOn() ~= true then return false; end   -- (the game's log is your chat)
    return not gameControlOn(k);
end

-- Backstop: a plain key the game got, then within WATCH_FOR one of its windows (BACKSTOP) took the focus: the key
-- is the game's for it (its own key assignment, read or not), kept from it from now on; the main menu is closed
-- (Esc to the game; the log window: modules/pad dropLog). Never the number pad's digits (its movement and camera)
-- or its Enter. A Ctrl/Alt key the game got that opened any menu of its own (not its macro palette): one of its
-- menu shortcuts, closed and kept from now on (M.GAME_SHORTCUTS: XIHQ's window for it, gamekeys.NATIVE).
M.WATCH_FOR = 0.4;
M.BACKSTOP = { menuwind = true, logwindo = true };
local NO_LEARN = { [0x9C] = true };
for _, k in ipairs({ 0x47, 0x48, 0x49, 0x4B, 0x4C, 0x4D, 0x4F, 0x50, 0x51, 0x52 }) do NO_LEARN[k] = true; end
local watch;   -- { key, at, before, mod }

---A press that reached the game (key_data): watched for a game window opening on it. Plain, or with Ctrl/Alt
---(not Shift alone).
function M.watchPress(k)
    local held = M.heldMods or 0;
    local mod = held >= dik.CTRL;
    if not k or dik.IS_MOD[k] or k == 0x01 or k == 0x1C then return; end
    if not mod and (NO_LEARN[k] or held ~= 0) then return; end
    -- with Ctrl/Alt: the letter and sign keys only (its shortcuts); never digits (macros) or arrows (macro sets)
    if mod and (k < 0x0C or k > 0x35) then return; end
    local okM, before = pcall(M.gameMenu);
    watch = { key = k, at = M.now(), before = okM and before or '', mod = mod };
end

-- a Ctrl/Alt press opened one of the game's menus: learned as its shortcut (true when it was)
local function learnMod(w, menu)
    -- (holding Ctrl or Alt: its macro palette; the chat line is typing, not a menu)
    if type(menu) ~= 'string' or menu == '' or menu:sub(1, 3) == 'mac' or menu == 'inline' then return false; end
    local id = require('modules.keys.gamekeys').NATIVE[menu] or 'blocked';
    M.learnedMods[w.key] = id;
    if not M.GAME_SHORTCUTS[w.key] then M.GAME_SHORTCUTS[w.key] = id; end
    M.tap(0x01, 2);
    debug.log('keys: the game\'s "%s" opened on Ctrl/Alt+%s (one of its menu shortcuts): closed, %s from now on',
        menu, dik.name(w.key), id == 'blocked' and 'kept from it' or ('XIHQ\'s ' .. id));
    return true;
end

---Each poll: a watched press opened one of the game's windows. True when it did (and the key is kept from now).
function M.watchMenus()
    local w = watch;
    if not w then return false; end
    if M.now() - w.at > M.WATCH_FOR then watch = nil; return false; end
    local okM, menu = pcall(M.gameMenu);
    if not okM or menu == w.before then return false; end
    watch = nil;
    if M.windowsOn() ~= true or M.typing() == true then return false; end
    if w.mod then return learnMod(w, menu); end
    if not M.BACKSTOP[menu] then return false; end
    if menu == 'logwindo' and M.chatOn() ~= true then return false; end
    if gameControlOn(w.key) then return false; end   -- (a control of yours on it: that's the game's to do)
    M.learned[w.key] = menu;
    if not M.MENU_KEYS[w.key] then M.MENU_KEYS[w.key] = menu; end
    if menu == 'menuwind' then M.tap(0x01, 2); end
    debug.log('keys: the game\'s "%s" opened on %s (its own key for it): %skept from it from now on',
        menu, dik.name(w.key), menu == 'menuwind' and 'closed, ' or '');
    return true;
end

---True while a Ctrl/Alt press of key k (with mods held) is one of the game's menu shortcuts XIHQ keeps from it.
---free: XIHQ's keys are on (a bind of yours on it is then handled as a bind, not here).
function M.shortcutKept(k, held, free)
    if not k or not M.GAME_SHORTCUTS[k] or (held or 0) < dik.CTRL then return false; end
    if M.windowsOn() ~= true or M.typing() == true then return false; end
    -- a chat channel's: XIHQ's Chat control's, with XIHQ's chat on and its keys free (else the game's line)
    local ca = M.byId[M.GAME_SHORTCUTS[k]];
    if ca and ca.chat and (not free or not M.isOwn(ca)) then return false; end
    if free then
        for _, m in ipairs(map) do
            if m.mods == held and m.base == k then return false; end   -- a bind of yours: its own
        end
    end
    return true;
end

-- The shortcut keys held with Ctrl/Alt now (map-like entries, own, for fireOwn), cleared from the game's state.

local function shortcuts(p, held, free)
    local hits = {};
    for k, id in pairs(M.GAME_SHORTCUTS) do
        if p[k] >= 0x80 and M.shortcutKept(k, held, free) then
            p[k] = 0;
            local a = M.byId[id];   -- (none: 'blocked')
            -- a Chat control moved to a key of yours: the game's key no longer opens it (kept, nothing)
            if a and a.chat and not M.isDefault(a.id) then a = nil; end
            if a then hits[#hits + 1] = { key = held + k, base = k, mods = held, own = true, action = a }; end
        end
    end
    return hits;
end

local lastLog;
local taps = {};       -- native key -> polls left to hold it (a press XIHQ makes for the game)
local ownDown = {};    -- own keys held last poll (a press counts once)

---Holds a native key for the game for a few polls (e.g. the game's main menu, from XIHQ's menu).
function M.tap(k, polls) taps[k] = polls or 3; end

---Presses XIHQ still had to make for the game are dropped (XIHQ off: the game's keys are its own).
function M.clearTaps() taps = {}; end

local function applyTaps(p)
    for k, n in pairs(taps) do
        p[k] = 0x80;
        if n <= 1 then taps[k] = nil; else taps[k] = n - 1; end
    end
end

M.onAction = function () end   -- set by XIHQ: called with (id, shift) when an own key is pressed
-- set by XIHQ: whether a key (DirectInput) is down on the keyboard now (nil: can't tell). An own key's press counts
-- once while it is: a window taking the focus for a moment (Tab) blanks the key state for a poll, and the same
-- press fired twice (one Tab stepped the target twice, skipping one).
M.physical = function () return nil; end
local function stillDown(k)
    if dik.MOUSE[k % 256] then return mousePoll[k % 256] == true; end
    local ok, down = pcall(M.physical, k % 256);
    return ok and down == true;
end

-- Enter: XIHQ may keep it from the game (with XIHQ on it never acts on the target: cmdmenu.enterTaken). Decided
-- once a press, by whichever key event sees it first; a kept press and its release never reach the game.
M.enterTarget = function () return false; end   -- set by XIHQ: true when the game doesn't get this Enter
local DIK_ENTER, DIK_NUMENTER = 0x1C, 0x9C;
local enterFor;   -- nil (up), 'xihq' or 'game'
local enterUps = { dik = false, vk = false };   -- a taken press's releases still to swallow
local function enterPressed()
    if enterFor == nil then
        local ok, taken = pcall(M.enterTarget);
        enterFor = (ok and taken) and 'xihq' or 'game';
        if enterFor == 'xihq' then enterUps.dik, enterUps.vk = true, true; end
        if debug.on then debug.log('keys: Enter %s', enterFor == 'xihq' and 'taken by XIHQ' or 'to the game'); end
    end
    return enterFor == 'xihq';
end

-- Own binds hit: each fires once a press (ownDown), in the order hit.
local function fireOwn(hits, shift, keep)
    local fire, now = nil, {};
    for _, m in ipairs(hits) do
        if m.own then
            now[m.key] = true;
            -- Shift as a bind's own modifier is not "with Shift" (a plain bind's Shift-press)
            if not ownDown[m.key] then fire = fire or {}; fire[#fire + 1] = { m.action.id, shift and m.mods == 0 }; end
        end
    end
    for k in pairs(ownDown) do if not now[k] and not (keep and keep(k)) then ownDown[k] = nil; end end
    for k in pairs(now) do ownDown[k] = true; end
    if fire then
        for _, f in ipairs(fire) do
            local ok, err = pcall(M.onAction, f[1], f[2]);
            if not ok then debug.log('keys: %s failed: %s', f[1], tostring(err)); end
        end
    end
end

local function clearMods(p)
    for k in pairs(dik.IS_MOD) do p[k] = 0; end
end

---key_state: rewrites the key state the game reads.
function M.key_state(e)
    M.turnAxis, M.strafing, M.writing = 0, false, false;
    if not e.data_raw or not S then return; end
    local p = ffi.cast('uint8_t*', e.data_raw);
    -- a key being picked (or the picked one still held): XIHQ handled this poll first (M.pickState), or does it here
    if M.pollPicked then M.pollPicked = false; else M.pickState(e); M.pollPicked = false; end
    if M.capturing then mousePress, mousePoll = {}, {}; return; end
    local held = dik.held(p);
    M.heldMods = held;
    if chatOwn ~= nil and chatOwn ~= (M.chatOn() == true and M.windowsOn() == true) then M.rebuild(); end
    local okF, full = pcall(M.fullKeyboard);
    if (okF and full == true) ~= fullNow then M.rebuild(); end   -- the game's Keyboard Size changed
    M.modHeld = held >= dik.CTRL;   -- Ctrl or Alt
    local okW, errW = pcall(M.watchMenus);
    if not okW then debug.log('keys: watching the game\'s windows: %s', tostring(errW)); end
    local free = S.enabled and not M.bypass();
    sampleMouse(held, free);
    if not free then
        -- XIHQ's keys are off, or a menu or an event has them: only the "always" binds (XIHQ on / off)
        local hits = comboHits(p, held, always);
        for _, m in ipairs(hits) do clearInput(p, m.base); end
        for key in pairs(mousePoll) do
            local m = mousePoll[key] and mouseBinding(key, held, false);
            if m and m.mods == 0 then hits[#hits + 1] = m; end
        end
        shortcuts(p, held, false);   -- the game's menu shortcuts: kept from it, nothing of XIHQ's opens
        fireOwn(hits, false, function (k) return inputDown(p, k % 256); end);
        applyTaps(p);
        return;
    end
    local combos = comboHits(p, held);
    if M.modHeld and #combos == 0 then
        -- the game's own Ctrl/Alt shortcuts and macro palettes (its menu shortcuts: XIHQ's windows)
        for k in pairs(ownDown) do ownDown[k] = inputDown(p, k % 256) or nil; end
        local sc = shortcuts(p, held, true);
        if #sc > 0 then fireOwn(sc, false, function (k) return ownDown[k] ~= nil; end); end
        applyTaps(p);
        return;
    end
    if M.modHeld then
        -- a Ctrl/Alt bind: only it; its key (and, for one of the game's controls, the modifiers) kept
        -- from the game
        local game = false;
        for _, m in ipairs(combos) do
            clearInput(p, m.base);
            if not m.own then game = true; end
        end
        if not game then
            for _, m in ipairs(shortcuts(p, held, true)) do combos[#combos + 1] = m; end
        end
        if game then clearMods(p); end
        M.writing = game;
        local out = outputs(combos, false);
        for g in pairs(out) do p[g] = 0x80; end
        applyTaps(p);
        fireOwn(combos, false);
        return;
    end
    -- (an own bind on Enter, Confirm's, still fires when the game doesn't get the press)
    local rawEnter = { [DIK_ENTER] = p[DIK_ENTER] >= 0x80, [DIK_NUMENTER] = p[DIK_NUMENTER] >= 0x80 };
    if p[DIK_ENTER] >= 0x80 or p[DIK_NUMENTER] >= 0x80 then
        if enterPressed() then p[DIK_ENTER], p[DIK_NUMENTER] = 0, 0; end
    else
        enterFor = nil;
    end
    local shift = held == dik.SHIFT;
    -- Shift+key binds (combos, here only Shift's) come before that key's plain bind
    local taken = {};
    local gameShift = false;
    for _, m in ipairs(combos) do
        taken[m.base] = true;
        clearInput(p, m.base);
        if not m.own then gameShift = true; end
    end
    local pressed = {};
    for k in pairs(managed) do
        if inputDown(p, k) and not taken[k] then pressed[k] = true; end
        clearInput(p, k);
    end
    local hits = {};
    for _, m in ipairs(map) do
        if m.mods == 0 and (pressed[m.key] or (m.own and rawEnter[m.key] and not taken[m.key])) then
            hits[#hits + 1] = m;
        end
    end
    for _, m in ipairs(combos) do hits[#hits + 1] = m; end
    if gameShift then clearMods(p); end   -- one of the game's controls on Shift+key: its key alone
    local okL, locked = pcall(M.lockedOn);
    local out, turn = outputs(hits, M.steering() or (okL and locked == true));
    for g in pairs(out) do p[g] = 0x80; end
    -- the game's own keys to its main menu and log window: never the game's while XIHQ's windows are on
    for k in pairs(M.MENU_KEYS) do
        if p[k] >= 0x80 and not out[k] and M.menuKeyKept(k) then p[k] = 0; end
    end
    M.turnAxis = turn;
    M.writing = true;
    M.strafing = out[dik.LSHIFT] == true;
    applyTaps(p);
    fireOwn(hits, shift, stillDown);
    if debug.on then
        local s = {};
        for g in pairs(out) do s[#s + 1] = dik.name(g); end
        table.sort(s);
        local line = table.concat(s, '+') .. (turn ~= 0 and (' turn ' .. turn) or '');
        if line ~= lastLog then lastLog = line; debug.log('keys: game sees [%s]', line); end
    end
end

-- A bind with modifiers: its key's press (and that press's release) never reach the game as an event.
local comboUps = { dik = {}, vk = {} };
local function comboEvent(ch, base, down, free)
    if down then
        local held = M.heldMods or 0;
        if held == 0 then return false; end
        for _, m in ipairs(map) do
            if m.mods ~= 0 and m.base == base and m.mods == held and (free or m.action.always)
                and not (m.action.id == 'check' and inTextBox()) then
                comboUps[ch][base] = true;
                return true;
            end
        end
        return false;
    end
    if comboUps[ch][base] then comboUps[ch][base] = nil; return true; end
    return false;
end

---key_data: a key whose meaning changed doesn't also reach the game as a buffered press.
---A press noted for an uncovered-menu report (lib/lastinput): the key with its modifiers and its bind. Not while
---a text box (XIHQ's chat) has the keyboard.
function M.noteInput(k)
    local io = M.imguiIO();
    if io and io.WantTextInput then return; end
    local held = M.heldMods or 0;
    local bound;
    for _, m in ipairs(map) do
        if m.base == k and (m.mods or 0) == held and m.action then bound = m.action.id; break; end
    end
    if not bound then bound = M.MENU_KEYS[k] and ('game: ' .. M.MENU_KEYS[k]) or 'game'; end
    require('lib.lastinput').note('key', dik.name(held + k), bound);
end

function M.key_data(e)
    if not S then return; end
    if M.pickKeyData(e) then return; end
    local free = S.enabled and not M.bypass();
    if e.key and not M.capturing and comboEvent('dik', e.key, e.down, free) then e.blocked = true; return; end
    if e.down and not M.capturing and M.shortcutKept(e.key, M.heldMods, free) then e.blocked = true; return; end
    if not free then return; end
    if e.down and e.key and not dik.IS_MOD[e.key] and M.typing() ~= true then pcall(M.noteInput, e.key); end
    if (e.key == DIK_ENTER or e.key == DIK_NUMENTER) and not M.modHeld then
        if e.down then
            if enterPressed() then e.blocked = true; end
        elseif enterUps.dik then
            enterUps.dik = false;
            e.blocked = true;
        end
        return;
    end
    if e.key and M.changed[e.key] then e.blocked = true; end
    if e.down and not e.blocked and not M.capturing and not M.modHeld then
        if M.menuKeyKept(e.key) then e.blocked = true; else M.watchPress(e.key); end
    elseif e.down and not e.blocked and not M.capturing and M.typing() ~= true then
        M.watchPress(e.key);   -- a Ctrl/Alt press the game gets: one of its menu shortcuts not known yet?
    end
end

-- Ctrl+Tab and Ctrl+Shift+Tab (the second Tab filter, or "back" with Shift as its key) are also Dear ImGui's own
-- window switcher, in the context all add-ons share: its list of windows would come up over the game. While
-- XIHQ's keys are on and no text box is typed in, the press is kept from it. The setting keys.block_imgui_tab
-- off leaves ImGui its Ctrl+Tab (for other add-ons' windows).
-- Its keys can't be changed from Lua (ImGui 1.92 keeps them in its context), and Ashita queues the key for ImGui
-- after the add-ons' key event, so clearing its queue there is too early. So ImGui's keyboard is turned off
-- (io.ConfigFlags NoKeyboard: its NewFrame then drops key events) from the press until Ctrl is let go and two of
-- its frames have gone by; then its keys are cleared (it missed Ctrl's release) and the flag put back as it was.
M.imguiIO = function () return require('imgui').GetIO(); end   -- (tests swap this)
M.imguiFrame = function () return require('imgui').GetFrameCount(); end
M.now = function () return os.clock(); end
M.NO_KEYBOARD = 64;   -- ImGuiConfigFlags_NoKeyboard (1 << 6)
M.DEAF_FRAMES = 2;    -- ImGui frames after the last Ctrl+Tab before its keyboard is back
M.DEAF_MAX = 20;      -- seconds: back regardless (Ctrl held a long time, or no frames)
M.deaf = nil;         -- { frame, since, had } while ImGui's keyboard is off for a Ctrl+Tab

local function frameNow()
    local ok, f = pcall(M.imguiFrame);
    return ok and tonumber(f) or nil;
end

---Turns ImGui's keyboard off (kept off from this frame on).
local function deafen(io)
    local cfg = tonumber(io.ConfigFlags) or 0;
    if not M.deaf then
        M.deaf = { had = bit.band(cfg, M.NO_KEYBOARD) ~= 0, since = M.now() };
        if not M.deaf.had then io.ConfigFlags = bit.bor(cfg, M.NO_KEYBOARD); end
    end
    M.deaf.frame = frameNow();
end

---ImGui's keyboard back (its keys cleared; the flag as it was before).
function M.imguiBack()
    local d = M.deaf;
    if not d then return; end
    M.deaf = nil;
    local ok, io = pcall(M.imguiIO);
    if not ok or io == nil then return; end
    pcall(function ()
        if not d.had then io.ConfigFlags = bit.band(tonumber(io.ConfigFlags) or 0, bit.bnot(M.NO_KEYBOARD)); end
        io:ClearInputKeys();
    end);
    if debug.on then debug.log('keys: ImGui\'s keyboard back after Ctrl+Tab'); end
end

---Each frame (after ImGui's NewFrame): its keyboard back once Ctrl is up and the press has passed it by.
function M.imguiTick()
    local d = M.deaf;
    if not d then return; end
    if not S or rawget(S, 'block_imgui_tab') == false or M.now() - (d.since or 0) > M.DEAF_MAX then M.imguiBack(); return; end
    if bit.band(M.heldMods or 0, dik.CTRL) ~= 0 then return; end
    local f = frameNow();
    if f and d.frame and f < d.frame + M.DEAF_FRAMES then return; end
    M.imguiBack();
end

---A Tab press (DirectInput key or scan code) seen by a key event: true when kept from ImGui (block it).
function M.keepTabFromImGui(key, down)
    if key ~= 0x0F or not down or not S or not S.enabled or M.capturing or M.bypass() then return false; end
    if rawget(S, 'block_imgui_tab') == false then return false; end
    local ok, io = pcall(M.imguiIO);
    if not ok or io == nil or io.WantTextInput == true then return false; end
    if bit.band(M.heldMods or 0, dik.CTRL) == 0 and io.KeyCtrl ~= true then return false; end
    local okC, err = pcall(function () io:ClearEventsQueue(); deafen(io); end);
    if debug.on then debug.log('keys: Ctrl+Tab kept from ImGui\'s window switcher%s', okC and '' or (': ' .. tostring(err))); end
    return true;
end

-- Alt alone: its release reaching the window as WM_SYSKEYUP puts Windows in menu mode (SC_KEYMENU, as for a
-- window's menu bar): the mouse cursor becomes Windows' arrow, and the game's isn't set again. With XIHQ on, the
-- release of an Alt pressed alone (no other key reaching the window meanwhile: one XIHQ kept, its Alt+P, counts as
-- alone, as Windows sees it) is kept from the window; DirectInput still sees it go up (key_data / key_state are
-- separate). Alt-Tab, Alt+F4 and Alt+Enter act at their key's press: untouched. Not while typing in a text box.
local VK_MENU = 0x12;
local altAlone = false;

---key, first: true to keep this message (an Alt release, Alt pressed alone). typing: a text box has the keys.
function M.altUp(e, typing)
    if (e.wparam or 0) ~= VK_MENU then return false; end
    local lp = e.lparam or 0;
    if bit.band(lp, 0x80000000) == 0 then
        if bit.band(lp, 0x40000000) == 0 then altAlone = true; end   -- (a repeat keeps what it was)
        return false;
    end
    local alone = altAlone;
    altAlone = false;
    if not alone or typing or not S or S.enabled ~= true then return false; end
    if debug.on then debug.log("keys: Alt alone let go: kept from the window (Windows' menu mode takes the cursor)"); end
    return true;
end

---key, last: another key's press that reached the window (not kept): the Alt held isn't alone.
function M.altSaw(e)
    if (e.wparam or 0) == VK_MENU or e.blocked then return; end
    if bit.band(e.lparam or 0, 0x80000000) == 0 then altAlone = false; end
end

---key (window messages): the same keys' WM_KEYDOWN/UP don't reach the game either, in case it reads a key
---there as well as from DirectInput. The scan code is the DirectInput key (extended keys + 0x80).
function M.windowKey(e)
    if not S or M.pickWindowKey(e) then return; end
    local lp = e.lparam or 0;
    local scan = bit.band(bit.rshift(lp, 16), 0xFF);
    if bit.band(lp, 0x01000000) ~= 0 then scan = scan + 0x80; end
    local free = S.enabled and not M.bypass();
    if scan ~= 0 and comboEvent('vk', scan, bit.band(lp, 0x80000000) == 0, free) then e.blocked = true; return; end
    local okT, io = pcall(M.imguiIO);
    local textBox = okT and io ~= nil and io.WantTextInput == true;   -- (Ctrl+C, V, X, A, Z are a text box's)
    if bit.band(lp, 0x80000000) == 0 and not M.capturing and not textBox and M.shortcutKept(scan, M.heldMods, free) then
        e.blocked = true;
        return;
    end
    if not free or M.modHeld then return; end
    if scan ~= 0 and M.changed[scan] then e.blocked = true; end
    if scan ~= 0 and bit.band(lp, 0x80000000) == 0 and M.menuKeyKept(scan) then e.blocked = true; end
    if scan == DIK_ENTER or scan == DIK_NUMENTER then
        local up = bit.band(lp, 0x80000000) ~= 0;
        if not up and enterPressed() then e.blocked = true; end
        if up and enterUps.vk then enterUps.vk = false; e.blocked = true; end
    end
end

-- ---------------------------------------------------------------- picking a key (the settings window)
-- While a key is being picked nothing pressed reaches the game or acts in XIHQ (its chat, Esc, its keys): not
-- in the key state the game reads, not as a buffered press, not as a window message. Keys still held once it
-- is picked (the bind itself, its modifiers) stay kept from both, repeats and release included, until let go.
-- Run first in each of the three, before anything else of XIHQ's sees the key (xihq.lua).
local picked = { state = {}, dik = {}, vk = {} };   -- keys kept until let go, per way the game reads them
M.picked = picked;
M.pollPicked = false;   -- this poll's key state was handled already (xihq.lua calls pickState first)
local UP_POLLS = 60;    -- a key the key state reads as up this long has no release still to come

---key_state, first of all: while picking, the picked key is found and the game sees no key; after, the keys
---still held from it stay unseen until let go. True while picking (every key cleared).
function M.pickState(e)
    if not e.data_raw then return false; end
    local p = ffi.cast('uint8_t*', e.data_raw);
    M.pollPicked = true;
    M.captureStale();
    if M.capturing then
        for k = 1, 255 do
            if p[k] >= 0x80 then picked.state[k], picked.dik[k], picked.vk[k] = true, 0, 0;
            else picked.state[k] = nil; end
        end
        M.capture(p);   -- clears every key
        return true;
    end
    for k in pairs(picked.state) do
        if p[k] >= 0x80 then p[k] = 0; else picked.state[k] = nil; end
    end
    -- a release the events never brought (let go in another window): forgotten after a while
    for _, ch in ipairs({ 'dik', 'vk' }) do
        for k, n in pairs(picked[ch]) do
            if p[k] >= 0x80 or picked.state[k] then picked[ch][k] = 0;
            elseif n + 1 >= UP_POLLS then picked[ch][k] = nil;
            else picked[ch][k] = n + 1; end
        end
    end
    return false;
end

-- A key event (ch: 'dik' or 'vk'): true when it is kept from the game and from XIHQ.
local function pickEvent(ch, k, down)
    if not k or k == 0 then return M.capturing ~= nil; end
    if M.capturing then
        picked[ch][k] = down and 0 or nil;
        return true;
    end
    if picked[ch][k] == nil then return false; end
    if not down then picked[ch][k] = nil; end   -- its release: the last of it
    return true;
end

---key_data, first of all: true (and blocked) for a key being picked, or the picked key's repeats and release.
function M.pickKeyData(e)
    if not S or not pickEvent('dik', e.key, e.down) then return false; end
    e.blocked = true;
    return true;
end

---key (window messages), first of all: the same for their WM_KEYDOWN / UP (by scan code, as DirectInput's).
function M.pickWindowKey(e)
    if not S then return false; end
    local lp = e.lparam or 0;
    local scan = bit.band(bit.rshift(lp, 16), 0xFF);
    if bit.band(lp, 0x01000000) ~= 0 then scan = scan + 0x80; end
    if not pickEvent('vk', scan, bit.band(lp, 0x80000000) == 0) then return false; end
    e.blocked = true;
    return true;
end


local before = {};
local modOnly;   -- a modifier pressed with nothing else yet: let go alone, it is the key itself

---Starts listening for the next key press for a control (slot 2: its Secondary key).
function M.startCapture(id, slot)
    M.capturing, M.captureSlot, M.captureNote = id, slot or 1, nil;
    before, modOnly = {}, nil;
    M.captureAt, M.captureSeenAt = M.now(), M.now();
end

-- A pick nobody can see is dropped: its row not drawn for CAPTURE_UNSEEN seconds (the settings closed, another
-- page), or no key for CAPTURE_MAX. Left running, every key stayed from the game and the next one pressed took a
-- control from its owner (W: Move forward's), with nothing on the screen to say why (review H4, 2026-12-14).
M.CAPTURE_UNSEEN, M.CAPTURE_MAX = 0.5, 10;

---The Keys page drew the row being picked (each frame it does).
function M.captureShown() M.captureSeenAt = M.now(); end

---Drops a pick gone stale (above). True when it did.
function M.captureStale()
    if not M.capturing then return false; end
    local now = M.now();
    if now - (M.captureSeenAt or now) <= M.CAPTURE_UNSEEN and now - (M.captureAt or now) <= M.CAPTURE_MAX then
        return false;
    end
    M.capturing, modOnly, M.captureNote = nil, nil, nil;
    return true;
end

---The next key pressed, with the modifiers held (Ctrl+Alt+X); a modifier pressed and let go alone is
---itself the key.
function M.capture(p)
    local held = dik.held(p);
    for k = 1, 255 do
        local down = p[k] >= 0x80;
        local key;
        if down and before[k] == false then
            if dik.IS_MOD[k] then modOnly = modOnly or k; else key = k; end
        elseif not down and before[k] == true and k == modOnly then
            key, held = k, 0;
        end
        if key then
            local id = M.capturing;
            M.capturing, modOnly = nil, nil;
            if key == dik.ESC then
                M.captureNote = 'Kept as it was.';
            else
                M.assign(id, (key == dik.BACKSPACE or key == dik.DELETE) and 0 or (key + held), M.captureSlot);
            end
            break;
        end
        before[k] = down;
    end
    for k = 0, 255 do p[k] = 0; end   -- the game sees nothing while a key is being picked
end

M.bound = function () end   -- set by XIHQ: (id, key, slot) once you put a control on a key (Confirm: confirmask.bound)

---Puts a control on a key (0: none) in a slot (1: Primary, 2: Secondary); another control on that key loses it. A
---key already on this control's other slot stays there (nothing changes; the note says so).
function M.assign(id, key, slot)
    slot = (slot == 2) and 2 or 1;
    if not M.validKey(key) or not M.byId[id] then
        M.captureNote = 'Not a key: kept as it was.';
        return;
    end
    -- already this control's on its other slot: left there (taking it emptied that slot, which read as lost)
    local other = 3 - slot;
    if key ~= 0 and M.keyFor(id, other) == key then
        M.captureNote = ('%s is already on %s (%s).'):format(M.byId[id].label, dik.name(key),
            other == 1 and 'Primary' or 'Secondary');
        return;
    end
    local moved;
    if key ~= 0 then
        for _, a in ipairs(M.ACTIONS) do
            for sl = 1, M.SLOTS do
                if not (a.id == id and sl == slot) and M.keyFor(a.id, sl) == key then
                    slotTable(sl)[a.id] = 0;
                    if a.id ~= id then moved = a.label; end
                end
            end
        end
    end
    slotTable(slot)[id] = key;
    M.captureNote = moved and ('%s is on %s now; %s lost it.'):format(M.byId[id].label, dik.name(key), moved) or nil;
    pcall(M.bound, id, key, slot);
    M.rebuild();
    if M.saved then M.saved(); end
end

---WM_XBUTTON events carry the side-button number in the high word of wParam.
function M.mouse(e)
    if not S then return false; end
    local msg = e.message;
    if msg ~= 0x20B and msg ~= 0x20C and msg ~= 0x20D then return false; end
    local wp = tonumber(e.wparam) or 0;
    local button = bit.band(bit.rshift(wp, 16), 0xFFFF);
    local key = button == 1 and dik.MOUSE4 or button == 2 and dik.MOUSE5;
    if not key then return false; end
    if msg == 0x20C then
        if mousePress[key] then mousePress[key].down = false; end
        if not mouseUp[key] then return false; end
        mouseUp[key], e.blocked = nil, true;
        return true;
    end
    mouseUp[key] = nil;
    M.captureStale();
    if not M.mouseReady() or (e.blocked and not M.capturing) then return false; end
    local mods = (bit.band(wp, 4) ~= 0 and dik.SHIFT or 0)
        + (bit.band(wp, 8) ~= 0 and dik.CTRL or 0)
        + (M.mouseHeld(0x12) and dik.ALT or 0);
    if M.capturing then
        local id = M.capturing;
        M.capturing, modOnly = nil, nil;
        mousePress[key] = nil;
        M.assign(id, key + mods, M.captureSlot);
    elseif mouseBinding(key, mods, S.enabled and not M.bypass()) then
        if not (mousePress[key] and mousePress[key].down) then
            mousePress[key] = { down = true, queued = true };
        end
    else
        return false;
    end
    mouseUp[key], e.blocked = true, true;
    return true;
end

function M.clearMousePresses()
    for key in pairs(dik.MOUSE) do
        mousePress[key], mousePoll[key], mouseUp[key] = nil, nil, nil;
    end
end

---A control back on its default keys: one slot (1 Primary, 2 Secondary: none), or both with no slot.
function M.unbind(id, slot)
    for i, name in ipairs(TABLE) do
        local t = S and rawget(S, name);
        if type(t) == 'table' and (slot == nil or slot == i) then t[id] = nil; end
    end
    M.captureNote = nil;
    M.rebuild();
    if M.saved then M.saved(); end
end

-- Tab's modifier: the key held with Tab for the second filter (Switch target (filter 2)). Shift picked, Shift+Tab
-- is that filter's and Switch target back goes on Ctrl+Tab.
local TAB = 0x0F;
M.TAB_MODS = { { id = 'ctrl', label = 'Ctrl', mod = dik.CTRL }, { id = 'shift', label = 'Shift', mod = dik.SHIFT },
    { id = 'alt', label = 'Alt', mod = dik.ALT } };

---The modifier the second Tab filter is on: 'ctrl', 'shift', 'alt', or nil (another key).
function M.tabMod()
    local base, mods = dik.split(M.keyFor('cycle_b'));
    if base ~= TAB then return nil; end
    for _, m in ipairs(M.TAB_MODS) do if m.mod == mods then return m.id; end end
    return nil;
end

---Puts the second Tab filter on modifier+Tab, and the "back" controls where they don't clash with it.
function M.setTabMod(id)
    local mod;
    for _, m in ipairs(M.TAB_MODS) do if m.id == id then mod = m.mod; end end
    if not mod or not S then return; end
    S.binds = S.binds or {};
    local want = {
        cycle_b = mod + TAB,
        cycle_b_back = (id == 'shift') and (dik.CTRL + dik.SHIFT + TAB) or (mod + dik.SHIFT + TAB),
        cycle_back = (id == 'shift') and (dik.CTRL + TAB) or 0,
    };
    local taken = {};
    for _, k in pairs(want) do if k ~= 0 then taken[k] = true; end end
    for _, a in ipairs(M.ACTIONS) do
        if want[a.id] == nil and taken[M.keyFor(a.id)] then S.binds[a.id] = 0; end
        if taken[M.keyFor(a.id, 2)] then slotTable(2)[a.id] = 0; end
    end
    for aid, k in pairs(want) do S.binds[aid] = k; end
    M.rebuild();
    if M.saved then M.saved(); end
end

---Back to a preset's keys.
function M.usePreset(name)
    S.preset = name;
    S.binds, S.binds2 = {}, {};
    M.rebuild();
    if M.saved then M.saved(); end
end

function M.init(settings, saveFn)
    S, M.saved = settings, saveFn;
    M.clean(S);
    S.binds = S.binds or {};
    M.rebuild();
end

function M.settingsChanged(settings)
    S = settings;
    M.clean(S);
    S.binds = S.binds or {};
    M.capturing = nil;
    M.rebuild();
end

M.S = function () return S; end

return M;
