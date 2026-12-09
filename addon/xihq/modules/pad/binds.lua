--[[
* XIHQ - what a gamepad's buttons do in the field (controller mode, modules/pad): the controls and the buttons
* each is on. A bind is a button ('a'), or a shoulder button held with another ('l1+x', 'l2+r1'). L1 / R1 alone act
* when tapped (let go with nothing else pressed); held, they change what the other buttons do. L2 / R2 held bring up
* the cross hotbar (modules/pad/xbar): its sixteen buttons are its slots, not binds.
*
* Settings (S.binds) keep only what you changed: control id -> its button ('' for none).
--]]

local M = {};
local S;

-- The controls. id: its name in the settings; act: the keyboard control it does the same as (modules/keys), else
-- one of the pad's own (modules/pad/wire). key: the button it's on to start.
M.ACTIONS = {
    { id = 'confirm',    group = 'Targeting', label = 'Target / act on the target', key = 'a' },
    { id = 'cancel',     group = 'Targeting', label = 'Cancel / untarget',          key = 'b' },
    { id = 'sub',        group = 'Targeting', label = "Target's menu / Map",       key = 'x' },
    { id = 'next',       group = 'Targeting', label = 'Next target',                key = 'right' },
    { id = 'prev',       group = 'Targeting', label = 'Previous target',            key = 'left' },
    { id = 'next_b',     group = 'Targeting', label = 'Next target (filter 2)',     key = 'l1+right' },
    { id = 'prev_b',     group = 'Targeting', label = 'Previous target (filter 2)', key = 'l1+left' },
    { id = 'party_next', group = 'Targeting', label = 'Next party member',          key = 'down' },
    { id = 'party_prev', group = 'Targeting', label = 'Previous party member',      key = 'up' },
    { id = 'target_p1',  group = 'Targeting', label = 'Target yourself',            key = 'l1+up' },
    { id = 'enemy_next', group = 'Targeting', label = 'Next enemy (nearest first)', key = 'l2+r1' },
    { id = 'enemy_prev', group = 'Targeting', label = 'Previous enemy',             key = 'l2+l1' },
    { id = 'lock',       group = 'Targeting', label = 'Lock on / off',              key = 'r3' },
    { id = 'attack',     group = 'Targeting', label = 'Attack / disengage',         key = 'l3' },

    { id = 'jump',       group = 'Movement',  label = 'Jump',                       key = 'y' },
    { id = 'autorun',    group = 'Movement',  label = 'Auto-run',                   key = 'l1', key2 = 'l1+l3' },
    { id = 'heal',       group = 'Movement',  label = 'Heal (rest / stand)',        key = 'l1+r1' },
    { id = 'view',       group = 'Movement',  label = 'First person / third',       key = '' },

    { id = 'menu',          group = 'Menus',  label = 'Main menu',                  key = 'start' },
    { id = 'hud_focus',     group = 'Menus',  label = 'HUD focus (the hand on the HUD)', key = 'select' },
    { id = 'windows',       group = 'Menus',  label = 'To the open windows',        key = 'l1+select' },
    { id = 'win_inventory', group = 'Menus',  label = 'Inventory',                  key = 'l1+x' },
    { id = 'win_actions',   group = 'Menus',  label = 'Actions',                    key = 'l1+y' },
    { id = 'win_character', group = 'Menus',  label = 'Character',                  key = 'l1+b' },
    { id = 'win_map',       group = 'Menus',  label = 'Map',                        key = 'l1+down' },
    { id = 'win_journal',   group = 'Menus',  label = 'Journal',                    key = '' },
    { id = 'win_party',     group = 'Menus',  label = 'Party',                      key = '' },

    { id = 'xb_next',    group = 'Cross hotbar', label = 'Next set',                key = 'r1' },
    { id = 'xb_prev',    group = 'Cross hotbar', label = 'Previous set',            key = '' },
    { id = 'xb_edit',    group = 'Cross hotbar', label = 'Cross hotbar settings',   key = 'l2+select' },
    { id = 'input_mode', group = 'Menus',     label = 'Toggle gamepad / mouse mode', key = '' },
};
M.byId = {};
for _, a in ipairs(M.ACTIONS) do M.byId[a.id] = a; end
M.GROUPS = { 'Targeting', 'Movement', 'Menus', 'Cross hotbar' };

-- Buttons a bind may hold first (modifiers), in the order a chord is written.
M.MODS = { 'l2', 'r2', 'l1', 'r1' };
local MOD_RANK = { l2 = 1, r2 = 2, l1 = 3, r1 = 4 };

---A chord's one spelling: 'r1+l1' -> 'l1+r1', 'R2+A' -> 'r2+a'. Nil for one that can't be a bind.
function M.chord(a, b)
    if b == nil then
        if type(a) ~= 'string' or a == '' then return nil; end
        local x, y = a:lower():match('^([%w]+)%+([%w]+)$');
        if not x then return a:lower(); end
        a, b = x, y;
    end
    a, b = a:lower(), b:lower();
    if a == b then return nil; end
    local ra, rb = MOD_RANK[a], MOD_RANK[b];
    if not ra and not rb then return nil; end   -- one of the two must be held first
    if ra and rb then
        -- two shoulders: L1+R1 either way; a trigger with L1 / R1 is the trigger's
        if ra > rb then a, b = b, a; end
        return a .. '+' .. b;
    end
    if rb then a, b = b, a; end
    return a .. '+' .. b;
end

M.SLOTS = 2;   -- a control can be on two buttons (the Keybinds window's Gamepad tab)
local TABLE = { 'binds', 'binds2' };

---The button a control is on now ('' for none); slot 2: its second (key2 to start, if any).
function M.keyFor(id, slot)
    slot = slot or 1;
    local t = S and rawget(S, TABLE[slot]);
    local own = type(t) == 'table' and rawget(t, id);
    if own ~= nil then return own; end
    local a = M.byId[id];
    if slot ~= 1 then return a and a.key2 or ''; end
    return a and a.key or '';
end

local map;   -- chord -> id (rebuilt after a change)

function M.rebuild()
    map = {};
    for slot = 1, M.SLOTS do
        for _, a in ipairs(M.ACTIONS) do
            local k = M.chord(M.keyFor(a.id, slot));
            if k and k ~= '' and not map[k] then map[k] = a.id; end
        end
    end
    -- a trigger chord answers for both triggers (L2+R1 or R2+R1) unless the other has one of its own. (Added after
    -- the walk: a key added to a table while pairs() walks it can make the walk skip others, as its order goes,
    -- which left R2+R1 unbound some runs.)
    local twins = {};
    for k, id in pairs(map) do
        local t, rest = k:match('^([lr]2)%+(.+)$');
        if t then
            local other = (t == 'l2' and 'r2' or 'l2') .. '+' .. rest;
            if map[other] == nil then twins[other] = id; end
        end
    end
    for k, id in pairs(twins) do map[k] = id; end
end

---The control on a chord or button, or nil.
function M.find(chord)
    if not map then M.rebuild(); end
    return chord and map[chord] or nil;
end

---Puts a control on a button ('' for none) in its slot (1 to start, or 2); whatever else was on the button loses
---it. Returns the label of the one moved.
function M.assign(id, key, slot)
    slot = slot or 1;
    S.binds, S.binds2 = S.binds or {}, S.binds2 or {};
    key = M.chord(key) or '';
    local moved;
    if key ~= '' then
        for _, a in ipairs(M.ACTIONS) do
            for sl = 1, M.SLOTS do
                if not (a.id == id and sl == slot) and M.chord(M.keyFor(a.id, sl)) == key then
                    S[TABLE[sl]][a.id] = '';
                    if a.id ~= id then moved = a.label; end
                end
            end
        end
    end
    S[TABLE[slot]][id] = key;
    M.rebuild();
    if M.saved then M.saved(); end
    return moved;
end

---Every control back on its button to start.
function M.reset()
    S.binds, S.binds2 = {}, {};
    M.rebuild();
    if M.saved then M.saved(); end
end

-- Names to show: by the kind of pad.
M.NAMES = {
    xbox = { a = 'A', b = 'B', x = 'X', y = 'Y', l1 = 'LB', r1 = 'RB', l2 = 'LT', r2 = 'RT', l3 = 'LS', r3 = 'RS',
        start = 'Menu', select = 'View' },
    ps = { a = 'Cross', b = 'Circle', x = 'Square', y = 'Triangle', l1 = 'L1', r1 = 'R1', l2 = 'L2', r2 = 'R2',
        l3 = 'L3', r3 = 'R3', start = 'Options', select = 'Touchpad' },
    switch = { a = 'B', b = 'A', x = 'Y', y = 'X', l1 = 'L', r1 = 'R', l2 = 'ZL', r2 = 'ZR', l3 = 'LS', r3 = 'RS',
        start = '+', select = '-' },
};
local DIRS = { up = 'Up', down = 'Down', left = 'Left', right = 'Right' };

---A button or chord as the pad names it ('LB + X', 'Up'); '' for none.
function M.label(chord, family)
    if not chord or chord == '' then return ''; end
    local names = M.NAMES[family or 'xbox'] or M.NAMES.xbox;
    local out = {};
    for part in chord:gmatch('[^+]+') do out[#out + 1] = DIRS[part] and ('D-pad ' .. DIRS[part]) or names[part] or part; end
    return table.concat(out, ' + ');
end

function M.init(settings, saveFn)
    S, M.saved = settings, saveFn;
    if S then S.binds = S.binds or {}; end
    M.rebuild();
end

M.S = function () return S; end

return M;
