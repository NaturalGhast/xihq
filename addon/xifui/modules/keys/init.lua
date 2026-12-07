--[[
* xifui - game key remapping.
*
* The game reads the keyboard as a DirectInput key state (key_state): one byte per key, held or not. Each
* of the game's controls listed here has its own key in the game (its "native" key). You pick the key
* you want for it; each frame xifui rewrites the key state so the game sees the native key held while
* yours is. Keys you haven't changed pass as they are.
*
* Left alone (the game gets the keyboard as it is): while a game menu or an event is open, and while Ctrl
* or Alt is held (macro palettes and the game's Ctrl/Alt shortcuts).
*
* "Turn" is xifui's own control: it turns the character and the camera (as A/D do in WoW). While the
* right button steers, it strafes instead.
*
* Some controls are xifui's alone (own): opening its windows, its hotbars. The game never sees their keys;
* pressing one calls M.onAction. Two of the game's own controls (Switch target, Main menu) become xifui's
* while its windows are on (M.ownActive says so): Tab cycles enemies and '-' opens xifui's menu.
--]]

local dik      = require('modules.keys.dik');
local debug    = require('lib.debug');
local ffi      = require('ffi');

local M = {};
local S;

local W, A, SK, D = 0x11, 0x1E, 0x1F, 0x20;

-- The game's controls. native: the keys the game knows it by. shift: also hold Shift (the game's strafe,
-- which keeps the character facing ahead). turn: xifui turns the character (-1 left, 1 right).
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
    { id = 'autorun',      group = 'Movement', label = 'Auto-run',              native = { 0x47 }, key = 0x45 },   -- Num Lock (as in WoW)
    { id = 'jump',         group = 'Movement', label = 'Jump',                  own = true, key = 0x39 },   -- Space

    { id = 'cam_left',     group = 'Camera',   label = 'Camera left',           native = { 0x24 }, key = 0xCB },   -- the arrow keys turn the camera
    { id = 'cam_right',    group = 'Camera',   label = 'Camera right',          native = { 0x26 }, key = 0xCD },
    { id = 'cam_up',       group = 'Camera',   label = 'Camera up',             native = { 0x17 }, key = 0xC8 },   -- (I is the Inventory, as in FFXIV)
    { id = 'cam_down',     group = 'Camera',   label = 'Camera down',           native = { 0x25 }, key = 0xD0 },
    { id = 'zoom_in',      group = 'Camera',   label = 'Zoom in',               native = { 0x33 } },
    { id = 'zoom_out',     group = 'Camera',   label = 'Zoom out',              native = { 0x34 } },
    { id = 'view',         group = 'Camera',   label = 'First person / third',  native = { 0x2F } },

    { id = 'nearest',      group = 'Targeting', label = 'Target nearest',       native = { 0x42 } },
    { id = 'cycle',        group = 'Targeting', label = 'Switch target',        native = { 0x0F } },
    { id = 'lock',         group = 'Targeting', label = 'Lock on',              native = { 0x23 } },
    { id = 'confirm',      group = 'Targeting', label = 'Select / act',         native = { 0x1C } },
    { id = 'cancel',       group = 'Targeting', label = 'Cancel',               native = { 0x01 } },

    { id = 'menu',         group = 'Menus',    label = 'System menu',           native = { 0x0C }, own = 'dynamic' },
    { id = 'win_character', group = 'Menus',   label = 'Character',             own = true, key = 0x2E },   -- C
    { id = 'win_inventory', group = 'Menus',   label = 'Inventory',             own = true, key = 0x17 },   -- I (as in FFXIV)
    { id = 'win_actions',  group = 'Menus',    label = 'Actions',               own = true, key = 0x19 },   -- P
    { id = 'win_armoury',  group = 'Menus',    label = 'Armoury Chest',         own = true, key = 0x31 },   -- N
    { id = 'win_map',      group = 'Menus',    label = 'Map',                   own = true, key = 0x32 },   -- M
    { id = 'win_journal',  group = 'Menus',    label = 'Journal (key items, quests)', own = true, key = 0x24 },   -- J
    { id = 'win_currency', group = 'Menus',    label = 'Currency',              own = true, key = 0 },
    { id = 'win_gearsets', group = 'Menus',    label = 'Gear Set',              own = true, key = 0 },
    { id = 'win_trade',    group = 'Menus',    label = 'Trade (to the targeted NPC)', own = true, key = 0 },
    { id = 'win_party',    group = 'Menus',    label = 'Party list (show/hide)', own = true, key = 0 },
};
-- Switch target is xifui's (cycles enemies) while its targeting is on.
for _, a in ipairs(M.ACTIONS) do if a.id == 'cycle' then a.own = 'dynamic'; end end
-- Hotbar keys: bar 1's first ten on 1-0, the rest on none until you pick keys (6 bars of 12, as
-- modules/ui/hotbars.lua).
for bar = 1, 6 do
    for n = 1, 12 do
        M.ACTIONS[#M.ACTIONS + 1] = { id = ('hb%d_%d'):format(bar, n), group = 'Hotbars', own = true,
            label = ('Hotbar %d, slot %d'):format(bar, n), key = (bar == 1 and n <= 10) and (n == 10 and 0x0B or n + 1) or 0 };
    end
end
M.byId = {};
for _, a in ipairs(M.ACTIONS) do M.byId[a.id] = a; end
M.GROUPS = { 'Movement', 'Camera', 'Targeting', 'Menus', 'Hotbars' };

-- Presets: the key each control starts on (0 = none). Anything not listed is on its native key.
M.PRESETS = {
    game = { label = 'FFXI (the game\'s keys)', keys = {
        backpedal = 0, strafe_left = 0, strafe_right = 0, turn_left = 0, turn_right = 0,
    } },
    wow = { label = 'WoW / FFXIV style', keys = {
        back = 0, left = 0, right = 0,
        backpedal = SK, strafe_left = 0x10, strafe_right = 0x12, turn_left = A, turn_right = D,
    } },
};
M.PRESET_ORDER = { 'game', 'wow' };

---The key a control is on now (0: none).
function M.keyFor(id)
    local own = S and S.binds and S.binds[id];
    if own ~= nil then return own; end
    local preset = M.PRESETS[S and S.preset or 'game'] or M.PRESETS.game;
    local p = preset.keys[id];
    if p ~= nil then return p; end
    local a = M.byId[id];
    if a.key ~= nil then return a.key; end
    return a.native and a.native[1] or 0;
end

M.ownActive = function () return false; end   -- set by xifui: true while its windows/targeting take a control

---True when a control is xifui's own right now (its key goes to xifui, not the game).
function M.isOwn(a)
    return a.own == true or (a.own == 'dynamic' and M.ownActive(a.id) == true);
end

-- ---------------------------------------------------------------- the rewrite

local map = {};        -- { key = k, action = a }
local managed = {};    -- keys whose byte xifui writes
M.changed = {};        -- keys whose meaning changed (their window/buffered events are kept from the game)

local function outputs(pressed, steering)
    local out, turn = {}, 0;
    for _, m in ipairs(map) do
        if pressed[m.key] then
            local a = m.action;
            if m.own then
                -- xifui's: the game sees nothing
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
    for _, a in ipairs(M.ACTIONS) do
        for _, g in ipairs(a.native or a.steer or {}) do managed[g] = true; end
        local k = M.keyFor(a.id);
        if k and k ~= 0 then
            managed[k] = true;
            map[#map + 1] = { key = k, action = a, own = M.isOwn(a) };
        end
    end
    -- A key whose output, pressed alone, is not itself has a new meaning.
    for k in pairs(managed) do
        local out = outputs({ [k] = true }, false);
        local same = out[k] == true;
        for g in pairs(out) do if g ~= k then same = false; end end
        if not same then M.changed[k] = true; end
    end
end

M.turnAxis = 0;
M.steering = function () return false; end   -- set by xifui: true while the right button steers
M.bypass = function () return false; end     -- set by xifui: true while a menu or an event has the keys

local function modifierHeld(p)
    for _, k in ipairs(dik.MODIFIERS) do if p[k] ~= 0 then return true; end end
    return false;
end

local lastLog;
local taps = {};       -- native key -> polls left to hold it (a press xifui makes for the game)
local ownDown = {};    -- own keys held last poll (a press counts once)

---Holds a native key for the game for a few polls (e.g. the game's main menu, from xifui's menu).
function M.tap(k, polls) taps[k] = polls or 3; end

local function applyTaps(p)
    for k, n in pairs(taps) do
        p[k] = 0x80;
        if n <= 1 then taps[k] = nil; else taps[k] = n - 1; end
    end
end

M.onAction = function () end   -- set by xifui: called with (id, shift) when an own key is pressed

-- Enter on the target: xifui may take it (attack an enemy instead of the game's command menu). Decided once a
-- press, by whichever key event sees it first; a taken press and its release never reach the game.
M.enterTarget = function () return false; end   -- set by xifui: true when xifui acted on this Enter
local DIK_ENTER, DIK_NUMENTER = 0x1C, 0x9C;
local enterFor;   -- nil (up), 'xifui' or 'game'
local enterUps = { dik = false, vk = false };   -- a taken press's releases still to swallow
local function enterPressed()
    if enterFor == nil then
        local ok, taken = pcall(M.enterTarget);
        enterFor = (ok and taken) and 'xifui' or 'game';
        if enterFor == 'xifui' then enterUps.dik, enterUps.vk = true, true; end
        if debug.on then debug.log('keys: Enter %s', enterFor == 'xifui' and 'taken by xifui' or 'to the game'); end
    end
    return enterFor == 'xifui';
end

---key_state: rewrites the key state the game reads.
function M.key_state(e)
    M.turnAxis, M.strafing = 0, false;
    if not e.data_raw or not S then return; end
    local p = ffi.cast('uint8_t*', e.data_raw);
    if M.capturing then M.capture(p); return; end
    M.modHeld = modifierHeld(p);
    if not S.enabled or M.bypass() or M.modHeld then
        for k in pairs(ownDown) do ownDown[k] = p[k] >= 0x80 or nil; end
        applyTaps(p);
        return;
    end
    if p[DIK_ENTER] >= 0x80 or p[DIK_NUMENTER] >= 0x80 then
        if enterPressed() then p[DIK_ENTER], p[DIK_NUMENTER] = 0, 0; end
    else
        enterFor = nil;
    end
    local shift = p[dik.LSHIFT] >= 0x80 or p[0x36] >= 0x80;
    local pressed = {};
    for k in pairs(managed) do
        if p[k] >= 0x80 then pressed[k] = true; end
        p[k] = 0;
    end
    local fire;
    for _, m in ipairs(map) do
        if m.own then
            if pressed[m.key] and not ownDown[m.key] then fire = fire or {}; fire[#fire + 1] = m.action.id; end
        end
    end
    for k in pairs(ownDown) do if not pressed[k] then ownDown[k] = nil; end end
    for _, m in ipairs(map) do if m.own and pressed[m.key] then ownDown[m.key] = true; end end
    local out, turn = outputs(pressed, M.steering());
    for g in pairs(out) do p[g] = 0x80; end
    M.turnAxis = turn;
    M.strafing = out[dik.LSHIFT] == true;
    applyTaps(p);
    if fire then
        for _, id in ipairs(fire) do
            local ok, err = pcall(M.onAction, id, shift);
            if not ok then debug.log('keys: %s failed: %s', id, tostring(err)); end
        end
    end
    if debug.on then
        local s = {};
        for g in pairs(out) do s[#s + 1] = dik.name(g); end
        table.sort(s);
        local line = table.concat(s, '+') .. (turn ~= 0 and (' turn ' .. turn) or '');
        if line ~= lastLog then lastLog = line; debug.log('keys: game sees [%s]', line); end
    end
end

---key_data: a key whose meaning changed doesn't also reach the game as a buffered press.
function M.key_data(e)
    if not S or not S.enabled or M.bypass() then return; end
    if M.capturing then e.blocked = true; return; end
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
end

---key (window messages): the same keys' WM_KEYDOWN/UP don't reach the game either, in case it reads a key
---there as well as from DirectInput. The scan code is the DirectInput key (extended keys + 0x80).
function M.windowKey(e)
    if not S or not S.enabled or M.capturing or M.modHeld or M.bypass() then return; end
    local lp = e.lparam or 0;
    local scan = bit.band(bit.rshift(lp, 16), 0xFF);
    if bit.band(lp, 0x01000000) ~= 0 then scan = scan + 0x80; end
    if scan ~= 0 and M.changed[scan] then e.blocked = true; end
    if scan == DIK_ENTER or scan == DIK_NUMENTER then
        local up = bit.band(lp, 0x80000000) ~= 0;
        if not up and enterPressed() then e.blocked = true; end
        if up and enterUps.vk then enterUps.vk = false; e.blocked = true; end
    end
end

-- ---------------------------------------------------------------- picking a key (the settings window)

local before = {};

---Starts listening for the next key press for a control.
function M.startCapture(id)
    M.capturing, M.captureNote = id, nil;
    before = {};
end

function M.capture(p)
    for k = 1, 255 do
        local down = p[k] >= 0x80;
        if down and before[k] == false then
            local id = M.capturing;
            M.capturing = nil;
            if k == dik.ESC then
                M.captureNote = 'Kept as it was.';
            else
                local key = (k == dik.BACKSPACE or k == dik.DELETE) and 0 or k;
                M.assign(id, key);
            end
            break;
        end
        before[k] = down;
    end
    for k = 0, 255 do p[k] = 0; end   -- the game sees nothing while a key is being picked
end

---Puts a control on a key (0: none); another control on that key loses it.
function M.assign(id, key)
    S.binds = S.binds or {};
    local moved;
    if key ~= 0 then
        for _, a in ipairs(M.ACTIONS) do
            if a.id ~= id and M.keyFor(a.id) == key then
                S.binds[a.id] = 0;
                moved = a.label;
            end
        end
    end
    S.binds[id] = key;
    M.captureNote = moved and ('%s is on %s now; %s has no key.'):format(M.byId[id].label, dik.name(key), moved) or nil;
    M.rebuild();
    if M.saved then M.saved(); end
end

---Back to a preset's keys.
function M.usePreset(name)
    S.preset = name;
    S.binds = {};
    M.rebuild();
    if M.saved then M.saved(); end
end

function M.init(settings, saveFn)
    S, M.saved = settings, saveFn;
    S.binds = S.binds or {};
    M.rebuild();
end

function M.settingsChanged(settings)
    S = settings;
    S.binds = S.binds or {};
    M.capturing = nil;
    M.rebuild();
end

M.S = function () return S; end

return M;
