--[[
* XIHQ - pet bars: hotbars that follow your pet (docs/pet-hotbar.md).
*
*   pet bars    any of the ten bars can be marked Pet (S.pet_bars.bN). The pet bars are rows of the pet's
*               layout, in bar order: the first shows row 1, the next row 2. hotbars.lua asks shown(bar) and
*               gets 'pet1', 'pet2' ...; get / put with such a set come here.
*   layouts     one per pet (S.pet_layouts['SMN:Ifrit'], 'BST:CourierCarrie', 'PUP:Valoredge/Sharpshot',
*               'DRG:wyvern') and one per job with no pet out ('SMN:none': the summon list). Made the first
*               time they are needed: the pet's commands, then its own moves. A pet action not seen before
*               (a new Blood Pact at a new level) goes in the first empty slot, once (S.pet_seen).
*   switching   read each frame (throttled): your pet job (main, else support), your pet and its name. No pet
*               job: pet bars hide. No pet: hidden, or (S.pet_opts.nopet) 'summons' the no-pet layout, or
*               'dim' the last pet's.
*   PUP         the automaton's head and frame from packet 0x044 (S.pet_pup), for its layout's key.
*   first time  on your first pet job, the first hotbar that is off is marked Pet and turned on.
*   buttons     the commands every pet of a job shares (SMN: Assault, Retreat, Release, Astral Flow...) are
*               small buttons above the first pet bar (S.pet_strip.SMN), never put on a pet bar for you. Each
*               pet bar's buttons turn on and off (S.pet_opts.strip_bars.bN; the first on to start) and hold
*               their own (set 'strip', 'strip2'...); S.pet_opts.strip_align: left, centre or right. Off: no
*               buttons; you place the commands yourself.
*   categories  'Blood Pact: Rage' / 'Ward' and BST's 'Ready' are menus, not commands: never placed.
--]]

local M = {};

M.SLOTS = 12;
M.ROWS = 2;              -- rows a new layout is filled to
M.READY_CHARGE = 30;     -- seconds a Ready charge takes
M.READY_MAX = 3;
M.THROTTLE = 0.25;       -- seconds between reads of the pet
M.FILL_EVERY = 1.0;      -- seconds between looks for new pet actions
M.FILL_DELAY = 1.5;      -- a pet just out: seconds before its moves are looked for (the server's list follows it)
M.MANEUVER_BUFF = 300;   -- Fire Maneuver; Ice 301 .. Dark 307
M.ELEMENTS = { 'Fire', 'Ice', 'Wind', 'Earth', 'Thunder', 'Water', 'Light', 'Dark' };

M.PET_JOBS = { [9] = 'BST', [14] = 'DRG', [15] = 'SMN', [18] = 'PUP' };

local MANEUVERS = {};
for _, e in ipairs(M.ELEMENTS) do MANEUVERS[#MANEUVERS + 1] = e .. ' Maneuver'; end

-- With a pet out: what goes on the pet bar before the pet's own moves (those you know). The commands every
-- pet shares are the buttons' (M.STRIP), never put here for you.
M.COMMANDS = {
    SMN = {},
    BST = {},
    PUP = MANEUVERS,
    DRG = { 'Restoring Breath', 'Smiting Breath' },
};
-- The menus the game files with the abilities: not commands, never placed (and taken off a layout).
M.CATEGORIES = { ['Blood Pact: Rage'] = true, ['Blood Pact: Ward'] = true, ['Ready'] = true };

-- The buttons above the first pet bar: what every pet of the job shares (those you know), in order.
M.STRIP_SLOTS = 10;
M.STRIP = {
    SMN = { 'Assault', 'Retreat', 'Release', 'Astral Flow', 'Divine Seal', "Avatar's Favor", 'Apogee', 'Mana Cede',
        'Elemental Siphon' },
    BST = { 'Fight', 'Heel', 'Stay', 'Leave', 'Sic', 'Reward', 'Familiar', 'Snarl', 'Spur', 'Run Wild' },
    PUP = { 'Deploy', 'Retrieve', 'Deactivate', 'Repair', 'Overdrive', 'Maintenance', 'Role Reversal', 'Ventriloquy',
        'Tactical Switch', 'Cooldown' },
    DRG = { 'Spirit Link', 'Steady Wing', 'Deep Breathing', 'Dismiss', 'Spirit Surge' },
};

-- With no pet out (SMN: the summons you know, then these).
M.NOPET = {
    SMN = {},
    BST = { 'Call Beast', 'Bestial Loyalty', 'Charm', 'Gauge' },
    PUP = { 'Activate', 'Deus Ex Automata' },
    DRG = { 'Call Wyvern' },
};
-- Sent with /pet (the rest of the commands are /ja).
M.PET_VERBS = {};
for _, n in ipairs({ 'Fight', 'Heel', 'Stay', 'Leave', 'Sic', 'Ready', 'Snarl', 'Spur', 'Run Wild', 'Assault',
    'Retreat', 'Release', 'Deploy', 'Retrieve', 'Deactivate' }) do M.PET_VERBS[n] = true; end
-- BST commands that use no Ready charge.
local NO_CHARGE = { Fight = true, Heel = true, Stay = true, Leave = true, Snarl = true, Spur = true, ['Run Wild'] = true,
    Reward = true };

M.now = os.clock;
M.state = { at = -1, key = nil, job = nil, pet = nil, nextFill = 0 };

-- ------------------------------------------------------------------ settings

local function rget(t, k) if type(t) ~= 'table' then return nil; end return rawget(t, k); end
local function hb() return require('modules.ui.hotbars'); end
local function game() return require('modules.ui.game'); end
local function S() return hb().S; end
local function save() local f = hb().saved; if f then f(); end end

local function tbl(name)
    local s = S();
    if not s then return {}; end
    local t = rawget(s, name);
    if type(t) ~= 'table' then t = {}; s[name] = t; end
    return t;
end

local function copy(slot)
    if type(slot) ~= 'table' then return nil; end
    return { kind = rawget(slot, 'kind'), id = rawget(slot, 'id'), name = rawget(slot, 'name'), text = rawget(slot, 'text') };
end

local function copyAll(from)
    local out = {};
    for k, v in pairs(from or {}) do if type(k) == 'string' then out[k] = copy(v); end end
    return out;
end

local function slotKey(row, n) return ('r%ds%d'):format(row, n); end
local function actKey(a) return tostring(a.kind) .. ':' .. tostring(a.id); end

---What happens with no pet out: 'hide' (to start), 'summons' (the no-pet layout) or 'dim'.
function M.noPet()
    local v = rget(rget(S(), 'pet_opts'), 'nopet');
    if v == 'dim' or v == 'summons' then return v; end
    return 'hide';
end

function M.setNoPet(v)
    tbl('pet_opts').nopet = v;
    save();
end

---Whether a pet bar has buttons above it: the first pet bar to start; each turns on and off on its own.
function M.barStrip(bar)
    if not M.isPetBar(bar) then return false; end
    local v = rget(rget(rget(S(), 'pet_opts'), 'strip_bars'), 'b' .. tostring(bar));
    if v ~= nil then return v == true; end
    return M.row(bar) == 1 and rget(rget(S(), 'pet_opts'), 'strip') ~= false;   -- 'strip': one switch for them all
end

function M.setBarStrip(bar, on)
    local o = tbl('pet_opts');
    if type(rget(o, 'strip_bars')) ~= 'table' then o.strip_bars = {}; end
    o.strip_bars['b' .. bar] = on and true or false;
    save();
end

---Whether any pet bar has buttons.
function M.stripOn()
    for b = 1, hb().BARS do if M.barStrip(b) then return true; end end
    return false;
end

---Buttons over the first pet bar only (on), or over none (off).
function M.setStrip(on)
    local o = tbl('pet_opts');
    o.strip = on and true or false;
    o.strip_bars = nil;
    save();
end

---Where the buttons sit over the bar: 'left' (to start), 'centre' or 'right'.
function M.stripAlign()
    local v = rget(rget(S(), 'pet_opts'), 'strip_align');
    if v == 'centre' or v == 'right' then return v; end
    return 'left';
end

function M.setStripAlign(v)
    tbl('pet_opts').strip_align = v;
    save();
end

-- ------------------------------------------------------------------ which bars are pet bars

function M.isPetBar(bar)
    return rget(rget(S(), 'pet_bars'), 'b' .. tostring(bar)) == true;
end

function M.setPetBar(bar, on)
    tbl('pet_bars')['b' .. bar] = on and true or nil;
    tbl('pet_opts').setup = true;   -- chosen by you: never marked for you again
    save();
end

---Which row of the pet's layout a pet bar shows (1 for the first pet bar), or nil.
function M.row(bar)
    if not M.isPetBar(bar) then return nil; end
    local r = 0;
    for b = 1, bar do if M.isPetBar(b) then r = r + 1; end end
    return r;
end

---The set a pet bar shows ('pet1' ...), or nil when it is not a pet bar.
function M.setId(bar)
    local r = M.row(bar);
    return r and ('pet' .. r) or nil;
end

function M.isSet(set) return type(set) == 'string' and set:match('^pet%d+$') ~= nil; end
local function rowOf(set) return tonumber(set:match('^pet(%d+)$')); end

local function petBarCount()
    local n = 0;
    for b = 1, hb().BARS do if M.isPetBar(b) then n = n + 1; end end
    return n;
end

-- ------------------------------------------------------------------ the game: abilities, your pet

M.res = nil;   -- every ability by name: { id, type, timer }, and the list

---The game's abilities (id = the ability id, as the hotbars keep it), read once.
function M.abilities()
    if M.res then return M.res; end
    local byName, list = {}, {};
    pcall(function ()
        local rm = AshitaCore:GetResourceManager();
        for idx = 0x200, 0x600 do
            local ok, a = pcall(rm.GetAbilityById, rm, idx);
            local name = ok and a and game().text(a.Name) or '';
            if name ~= '' and not byName[name] and a.Type ~= 3 and a.Type ~= 4 then
                local e = { id = a.Id or (idx - 0x200), name = name, type = a.Type or 0, timer = a.RecastTimerId };
                byName[name] = e;
                list[#list + 1] = e;
            end
        end
    end);
    M.res = { byName = byName, list = list };
    return M.res;
end

local function player()
    local ok, p = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer(); end);
    return ok and p or nil;
end

---Whether you know an ability now (a job ability, or a pet command or move the server lists).
M.knows = function (id)
    local p = player();
    if not p then return false; end
    local ok, r = pcall(function () return p:HasAbility(id) or (p.HasPetCommand and p:HasPetCommand(id)) or false; end);
    return ok and r == true;
end

---Whether the pet you have out can use this now (the server's list of your pet's moves).
M.petHas = function (id)
    local p = player();
    if not p or not p.HasPetCommand then return false; end
    local ok, r = pcall(function () return p:HasPetCommand(id); end);
    return ok and r == true;
end

M.summonList = nil;   -- every summon in the game (Summoning Magic), read once

---The summons you know (SMN): { kind = 'ma', id, name } in the game's order.
M.summons = function ()
    if not M.summonList then
        local list = {};
        pcall(function ()
            local rm = AshitaCore:GetResourceManager();
            for id = 1, 0x3FF do
                local s = rm:GetSpellById(id);
                local name = s and s.Skill == 38 and game().text(s.Name) or '';
                if name ~= '' then list[#list + 1] = { kind = 'ma', id = id, name = name }; end
            end
        end);
        M.summonList = list;
    end
    local out, p = {}, player();
    for _, s in ipairs(M.summonList) do
        local ok, has = pcall(function () return p:HasSpell(s.id); end);
        if ok and has then out[#out + 1] = s; end
    end
    return out;
end

---Your pet job ('SMN', 'BST', 'PUP', 'DRG'): your main job when it is one, else your support job. nil: none.
M.petJob = function ()
    local main, sub = hb().jobs();
    if not main then return nil; end
    return M.PET_JOBS[main] or M.PET_JOBS[sub or 0];
end

---Your pet: { index, name } (name '' while it is still loading), or nil.
M.pet = function ()
    local ok, r = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        local ent, party = mm:GetEntity(), mm:GetParty();
        local me = party:GetMemberTargetIndex(0) or 0;
        if me == 0 then return nil; end
        local idx = ent:GetPetTargetIndex(me) or 0;
        if idx == 0 then return nil; end
        return { index = idx, name = ent:GetName(idx) or '' };
    end);
    return ok and r or nil;
end

-- ------------------------------------------------------------------ PUP: head and frame

---An attachment's name from its item (0x2000 + id), without ' Head' / ' Frame'.
M.partName = function (id, what)
    local ok, n = pcall(function ()
        local r = AshitaCore:GetResourceManager():GetItemById(0x2000 + id);
        return r and game().text(r.Name);
    end);
    n = ok and n or '';
    local short = n:match('^(.-) ' .. what .. '$');
    if short and short ~= '' then return short; end
    return what .. ' ' .. tostring(id);
end

---Packet 0x044 (job data): for PUP, the automaton's head (0x08) and frame (0x09).
function M.packet_in(e)
    if e.id ~= 0x044 or type(e.data) ~= 'string' or #e.data < 0x0A then return; end
    if e.data:byte(0x04 + 1) ~= 18 then return; end
    local head, frame = e.data:byte(0x08 + 1), e.data:byte(0x09 + 1);
    if not head or head == 0 then return; end
    local p = tbl('pet_pup');
    if p.head ~= head or p.frame ~= frame then
        p.head, p.frame = head, frame;
        M.state.at = -1;
        save();
    end
end

-- ------------------------------------------------------------------ which layout

local function petKey(job, pet)
    if job == 'PUP' then
        local p = rget(S(), 'pet_pup');
        local head, frame = rget(p, 'head'), rget(p, 'frame');
        if not head then return 'PUP:automaton'; end
        return ('PUP:%s/%s'):format(M.partName(head, 'Head'), frame and M.partName(frame, 'Frame') or '?');
    end
    if job == 'DRG' then return 'DRG:wyvern'; end
    return job .. ':' .. pet.name;
end

---Reads your pet (a few times a second): the layout key now, or nil (no pet job). The same key while a
---new pet's name loads.
function M.update()
    local st = M.state;
    local t = M.now();
    if t >= st.at and t - st.at < M.THROTTLE then return st.key; end
    st.at = t;
    local job = M.petJob();
    st.job = job;
    if not job then st.key, st.pet = nil, nil; return nil; end
    M.firstTime();
    local pet = M.pet();
    st.pet = pet;
    local key;
    if pet and pet.name == '' then
        key = (st.key and st.key:sub(1, #job + 1) == job .. ':') and st.key or (job .. ':none');
    elseif pet then
        key = petKey(job, pet);
        tbl('pet_last')[job] = key;   -- for 'dim'
    else
        key = job .. ':none';
    end
    if key ~= st.key then
        st.key = key;
        st.nextFill = (pet and not key:match(':none$')) and t + M.FILL_DELAY or t;
    end
    if t >= st.nextFill or st.nextFill - t > M.FILL_DELAY then
        st.nextFill = t + M.FILL_EVERY;
        if petBarCount() > 0 and (pet or M.noPet() == 'summons') then M.fill(key, job, pet ~= nil); end
    end
    return key;
end

---The layout the pet bars show now (and whether it is dimmed), or nil.
function M.showingKey()
    local key = M.update();
    if not key then return nil; end
    local job = M.state.job;
    if key == job .. ':none' and M.noPet() == 'dim' then
        local last = rget(rget(S(), 'pet_last'), job);
        return last or key, true;
    end
    return key, false;
end

-- ------------------------------------------------------------------ the defaults

local function ability(name)
    local e = M.abilities().byName[name];
    if not e then return nil; end
    return { kind = M.PET_VERBS[name] and 'pet' or 'ja', id = e.id, name = name };
end

---What a layout starts with: the actions you know now, in order.
function M.defaults(job, withPet)
    local out = {};
    local placed = {};
    local function add(a) if a and not placed[a.name] then placed[a.name] = true; out[#out + 1] = a; end end
    if not withPet then
        if job == 'SMN' then for _, s in ipairs(M.summons()) do add(s); end end
        for _, n in ipairs(M.NOPET[job] or {}) do
            local a = ability(n);
            if a and M.knows(a.id) then add(a); end
        end
        return out;
    end
    local cmds = {};
    local onStrip = {};   -- the buttons' commands: never placed on a pet bar for you
    for _, n in ipairs(M.STRIP[job] or {}) do onStrip[n] = true; cmds[n] = true; end
    for _, n in ipairs(M.COMMANDS[job] or {}) do
        cmds[n] = true;
        local a = ability(n);
        if a and not onStrip[n] and M.knows(a.id) then add(a); end
    end
    -- the pet's own moves: Blood Pacts (Rage, then Ward), Ready moves; by kind, then level (id)
    local moves = {};
    for _, e in ipairs(M.abilities().list) do
        if not cmds[e.name] and not placed[e.name] and not M.CATEGORIES[e.name] and M.petHas(e.id) then
            moves[#moves + 1] = e;
        end
    end
    table.sort(moves, function (a, b) if a.type ~= b.type then return a.type < b.type; end return a.id < b.id; end);
    for _, e in ipairs(moves) do add({ kind = 'pet', id = e.id, name = e.name }); end
    return out;
end

local function layouts() return tbl('pet_layouts'); end
local function seenOf(key)
    local all = tbl('pet_seen');
    local t = rget(all, key);
    if type(t) ~= 'table' then t = {}; all[key] = t; end
    return t;
end

-- The first empty slot of a layout, rows 1..max(M.ROWS, pet bars).
local function firstEmpty(t)
    local rows = math.max(M.ROWS, petBarCount());
    for r = 1, rows do
        for n = 1, M.SLOTS do
            local k = slotKey(r, n);
            if rget(t, k) == nil then return k; end
        end
    end
    return nil;
end

---A layout, made when first needed. A PUP head and frame met for the first time starts as your last layout
---with that head.
function M.layout(key)
    local all = layouts();
    local t = rget(all, key);
    if type(t) == 'table' then return t; end
    t = {};
    local head = key:match('^PUP:([^/]+)/');
    local from = head and rget(rget(S(), 'pet_last'), 'PUP_head_' .. head);
    if from and type(rget(all, from)) == 'table' then
        t = copyAll(rget(all, from));
        local seen = seenOf(key);
        for k, v in pairs(rget(tbl('pet_seen'), from) or {}) do seen[k] = v; end
    end
    all[key] = t;
    save();
    return t;
end

---Puts the pet actions this layout hasn't seen yet in its first empty slots (once each).
function M.fill(key, job, withPet)
    local t = M.layout(key);
    local seen = seenOf(key);
    local head = key:match('^PUP:([^/]+)/');
    if head then tbl('pet_last')['PUP_head_' .. head] = key; end
    local changed = M.tidy(t, seen, job);
    if withPet then M.stripFill(job); end
    for _, a in ipairs(M.defaults(job, withPet)) do
        local k = actKey(a);
        if not seen[k] then
            seen[k] = true;
            changed = true;
            local free = firstEmpty(t);
            if free then t[free] = copy(a); end
        end
    end
    if changed then save(); end
end

---A layout put right: the menus (Blood Pact: Rage...) taken off; and, once, the shared commands placed before
---there were buttons (they are on the buttons now). True when it changed.
function M.tidy(t, seen, job)
    local changed = false;
    local strip = {};
    local once = M.stripOn() and not seen['strip:moved'];
    for _, n in ipairs(M.STRIP[job] or {}) do strip[n] = true; end
    for k, v in pairs(t) do
        local name = type(v) == 'table' and rawget(v, 'name') or nil;
        if name and (M.CATEGORIES[name] or (once and strip[name])) then
            t[k] = nil;
            changed = true;
        end
    end
    if once then seen['strip:moved'] = true; changed = true; end
    return changed;
end

-- ------------------------------------------------------------------ the buttons above the pet bar

local function strips() return tbl('pet_strip'); end

---The buttons' set over a bar: 'strip' over the first pet bar, 'strip2'... over the others.
function M.stripSet(bar)
    local r = M.row(bar);
    if not r then return nil; end
    return r == 1 and 'strip' or ('strip' .. r);
end

local function stripRow(set)
    if set == 'strip' then return 1; end
    return type(set) == 'string' and tonumber(set:match('^strip(%d+)$')) or nil;
end
function M.isStrip(set) return stripRow(set) ~= nil; end

-- the buttons over the first pet bar keep 's1'...; the others 'r2s1'...
local function stripKey(set, n)
    local r = stripRow(set) or 1;
    return r == 1 and ('s' .. n) or ('r%ds%d'):format(r, n);
end

---The buttons of a job (made when first needed).
function M.strip(job)
    local all = strips();
    local t = rget(all, job);
    if type(t) ~= 'table' then t = {}; all[job] = t; end
    return t;
end

---Puts the shared commands you know and the buttons haven't had yet on them (once each), on the buttons of the
---first pet bar that has them.
function M.stripFill(job)
    if not M.STRIP[job] then return; end
    local set;
    for b = 1, hb().BARS do if M.barStrip(b) then set = M.stripSet(b); break; end end
    if not set then return; end
    local t = M.strip(job);
    local seen = seenOf('strip:' .. job);
    local changed = false;
    for _, n in ipairs(M.STRIP[job]) do
        local a = ability(n);
        if a and not seen[actKey(a)] and M.knows(a.id) then
            seen[actKey(a)] = true;
            changed = true;
            for k = 1, M.STRIP_SLOTS do
                local sk = stripKey(set, k);
                if rget(t, sk) == nil then t[sk] = copy(a); break; end
            end
        end
    end
    if changed then save(); end
end

---Whether a bar has buttons above it: a pet bar with its buttons on, on a pet job.
function M.hasStrip(bar)
    return M.barStrip(bar) and M.state.job ~= nil and M.STRIP[M.state.job] ~= nil;
end

---How many buttons to lay out over a bar: up to the last one there (one more while something is dragged).
function M.stripCount(dragging, bar)
    local job = M.state.job;
    if not job then return 0; end
    local set = bar and M.stripSet(bar) or 'strip';
    local t = rget(strips(), job);
    local last = 0;
    for k = 1, M.STRIP_SLOTS do if rget(t, stripKey(set, k)) ~= nil then last = k; end end
    if dragging then last = math.min(M.STRIP_SLOTS, last + 1); end
    return last;
end

---Builds a layout's defaults again (the one the pet bars show now unless key is given).
function M.reset(key)
    key = key or M.showingKey();
    if not key then return false; end
    local job = key:match('^(%u+):');
    layouts()[key] = {};
    tbl('pet_seen')[key] = {};
    M.fill(key, job, not key:match(':none$'));
    return true;
end

---Puts another layout ('SMN:Ifrit') on the one the pet bars show now.
function M.copyFrom(from)
    local key = M.showingKey();
    local src = rget(layouts(), from);
    if not key or type(src) ~= 'table' or from == key then return false; end
    layouts()[key] = copyAll(src);
    save();
    return true;
end

---The layouts there are ('BST:CourierCarrie' ...), sorted.
function M.keys()
    local out = {};
    for k in pairs(layouts()) do if type(k) == 'string' then out[#out + 1] = k; end end
    table.sort(out);
    return out;
end

---What a layout key reads as ('Ifrit', 'No pet (SMN)', 'Valoredge / Sharpshot').
function M.label(key)
    if not key then return nil; end
    local job, rest = key:match('^(%u+):(.*)$');
    if not job then return key; end
    if rest == 'none' then return ('No pet (%s)'):format(job); end
    if rest == 'wyvern' then return 'Wyvern'; end
    if job == 'PUP' then return (rest:gsub('/', ' / ')); end
    return rest;
end

-- ------------------------------------------------------------------ the first time

---On your first pet job: the first hotbar that is off becomes your pet bar, and is turned on.
function M.firstTime()
    if rget(rget(S(), 'pet_opts'), 'setup') then return; end
    local o = tbl('pet_opts');
    o.setup = true;
    for b = 1, hb().BARS do if M.isPetBar(b) then save(); return; end end
    local ok, wm = pcall(require, 'modules.ui.wm');
    for b = 3, hb().BARS do
        if not (ok and wm.isOpen('hotbar' .. b)) then
            tbl('pet_bars')['b' .. b] = true;
            if ok then pcall(wm.open, 'hotbar' .. b); end
            game().say(('Hotbar %d is your pet bar.'):format(b));
            break;
        end
    end
    save();
end

-- ------------------------------------------------------------------ the slots

---What is in a pet bar's slot (set 'pet1', ...).
function M.get(set, n)
    if M.isStrip(set) then
        local job = M.state.job;
        return job and rget(rget(strips(), job), stripKey(set, n)) or nil;
    end
    local key = M.showingKey();
    if not key then return nil; end
    if key == M.state.job .. ':none' and M.noPet() == 'hide' then return nil; end   -- hidden: its keys do nothing
    return rget(M.layout(key), slotKey(rowOf(set), n));
end

function M.put(set, n, what)
    if M.isStrip(set) then
        local job = M.state.job;
        if not job then return; end
        M.strip(job)[stripKey(set, n)] = copy(what);
        if what then seenOf('strip:' .. job)[actKey(what)] = true; end
        save();
        return;
    end
    local key = M.showingKey();
    if not key then return; end
    local t = M.layout(key);
    t[slotKey(rowOf(set), n)] = copy(what);
    if what then seenOf(key)[actKey(what)] = true; end
    save();
end

---Whether a bar is hidden: a pet bar with no pet job, or no pet with 'hide'. (Asked by every bar drawn: it is
---also what reads your pet, and marks your first pet bar, before any bar is one.)
function M.hidden(bar)
    local ok, key = pcall(M.update);
    if not ok then key = M.state.key; end
    if not M.isPetBar(bar) then return false; end
    if not key then return true; end
    return key == M.state.job .. ':none' and M.noPet() == 'hide';
end

---Whether the pet bars are dimmed (no pet, 'dim').
function M.dimmed()
    local _, dim = M.showingKey();
    return dim == true;
end

---Ready charges now (BST): 0 .. M.READY_MAX, or nil when there is no Ready.
M.readyCharges = function ()
    local e = M.abilities().byName['Sic'] or M.abilities().byName['Ready'];
    if not e then return nil; end
    local left = game().recast({ kind = 'pet', id = e.id, timer = e.timer });
    return math.max(0, M.READY_MAX - math.ceil(left / M.READY_CHARGE));
end

local function usesCharge(a)
    if a.kind ~= 'pet' or NO_CHARGE[a.name or ''] then return false; end
    if a.name == 'Sic' then return true; end
    return M.state.job == 'BST' and not M.PET_VERBS[a.name or ''];
end

---Whether a Ready move has a charge left (its recast then isn't swept over the slot: it is only the next charge).
function M.hasCharge(a)
    if not a or M.state.job ~= 'BST' or not usesCharge(a) then return false; end
    return (M.readyCharges() or 0) > 0;
end

---How many of a maneuver are up (its element's status icons).
M.maneuvers = function (name)
    local el = (name or ''):match('^(%a+) Maneuver$');
    if not el then return nil; end
    local id;
    for i, e in ipairs(M.ELEMENTS) do if e == el then id = M.MANEUVER_BUFF + i - 1; end end
    if not id then return nil; end
    local n = 0;
    for _, b in ipairs(game().buffs()) do if b == id then n = n + 1; end end
    return n;
end

---A count for a slot's top right: Ready charges, maneuvers up. nil: none.
function M.badge(a)
    if not a or not M.state.job then return nil; end
    if M.state.job == 'BST' and usesCharge(a) then
        local c = M.readyCharges();
        return c and tostring(c) or nil;
    end
    if M.state.job == 'PUP' and a.kind == 'ja' then
        local n = M.maneuvers(a.name);
        if n and n > 0 then return tostring(n); end
    end
    return nil;
end

---Whether a slot is dimmed: a pet action with no pet out, a move your pet doesn't have now, no Ready charge.
function M.unusable(a)
    if not a or a.kind ~= 'pet' or not M.state.job then return false; end
    if not M.state.pet then return true; end
    if M.state.job == 'BST' and usesCharge(a) and (M.readyCharges() or 1) == 0 then return true; end
    if not M.PET_VERBS[a.name or ''] and not M.petHas(a.id) then return true; end
    return false;
end

---What the pet bars show now, for the Hotbars page ('Ifrit (SMN)'), or nil.
function M.showing()
    local key, dim = M.showingKey();
    if not key then return nil; end
    return M.label(key) .. (dim and ' (dimmed)' or '');
end

return M;
