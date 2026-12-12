--[[
* XIHQ - the Actions window's categories, each with its own kinds under it:
*   Magic           a list per magic skill (Healing, Enhancing, Enfeebling, ..., Songs, Blue Magic, Geomancy)
*   Weapon Skills   a list per weapon type
*   Job Abilities   a list per job
*   Pet Commands    a list per job with a pet
*   Traits, Mounts, General, Macros
*
* A list is active when it's for your main or support job, the weapon you hold, or has something you can use
* now. With "Show inactive" off only active lists are shown, each with what you can use; with it on, every
* list is, with what you can't use now greyed (it still drags onto a hotbar: a hotbar set for another job).
*
* What you can use comes from the game (modules/ui/game: spells, abilities, weapon skills you have). What
* you can't comes from the client's resources, read once: spells by the jobs that learn them, weapon skills
* by weapon, abilities by job (from their names: the client doesn't say whose they are).
--]]

local game = require('modules.ui.game');

local M = {};

local function res() return AshitaCore:GetResourceManager(); end
local function text(t) return game.text(t); end

-- ---------------------------------------------------------------- magic, by skill

M.MAGIC_SKILLS = {
    { 33, 'Healing Magic' }, { 34, 'Enhancing Magic' }, { 35, 'Enfeebling Magic' }, { 32, 'Divine Magic' },
    { 36, 'Elemental Magic' }, { 37, 'Dark Magic' }, { 38, 'Summoning Magic' }, { 39, 'Ninjutsu' },
    { 40, 'Songs' }, { 43, 'Blue Magic' }, { 44, 'Geomancy' },
};
-- songs' instruments and the handbell fold into Songs and Geomancy
local SKILL_ALIAS = { [41] = 40, [42] = 40, [45] = 44 };

---The list a spell goes in: a skill id, 'trust', or 't' .. its type when its skill isn't one of those.
function M.magicGroup(skill, typ)
    if typ == 8 then return 'trust'; end
    skill = SKILL_ALIAS[skill or 0] or skill;
    for _, s in ipairs(M.MAGIC_SKILLS) do if s[1] == skill then return skill; end end
    return 't' .. tostring(typ or 0);
end

local function magicLabel(g)
    if g == 'trust' then return 'Trust'; end
    for _, s in ipairs(M.MAGIC_SKILLS) do if s[1] == g then return s[2]; end end
    local t = tonumber(tostring(g):match('^t(%d+)$'));
    return t and game.SPELL_TYPES[t] or 'Other Magic';
end

local function magicOrder(g)
    for i, s in ipairs(M.MAGIC_SKILLS) do if s[1] == g then return i; end end
    if g == 'trust' then return 90; end
    return 100 + (tonumber(tostring(g):match('^t(%d+)$')) or 0);
end

-- ---------------------------------------------------------------- weapon skills, by weapon

M.WEAPONS = { [0] = 'Hand-to-Hand', 'Dagger', 'Sword', 'Great Sword', 'Axe', 'Great Axe', 'Scythe', 'Polearm',
    'Katana', 'Great Katana', 'Club', 'Staff', 'Archery', 'Marksmanship' };

-- weapon skills past the first blocks of sixteen (ids 224 on), by name
local WS_LATER = {
    [0] = { 'Shijin Spiral', 'Victory Smite', "Ascetic's Fury", 'Stringing Pummel', 'Tornado Kick', 'Final Heaven', 'Asuran Fists' },
    { 'Exenterator', 'Mandalic Stab', 'Mordant Rime', 'Pyrrhic Kleos', "Rudra's Storm", 'Mercy Stroke', 'Aeolian Edge', 'Evisceration' },
    { 'Requiescat', 'Chant du Cygne', 'Knights of Round', 'Death Blossom', 'Atonement', 'Expiacion', 'Sanguine Blade', 'Savage Blade' },
    { 'Resolution', 'Torcleaver', 'Dimidiation', 'Ground Strike', 'Herculean Slash', 'Scourge' },
    { 'Ruinator', 'Cloudsplitter', 'Primal Rend', 'Onslaught', 'Decimation', 'Bora Axe', 'Mistral Axe' },
    { 'Upheaval', "Ukko's Fury", "King's Justice", 'Metatron Torment', 'Fell Cleave', 'Steel Cyclone' },
    { 'Entropy', 'Insurgency', 'Quietus', 'Catastrophe', 'Infernal Scythe', 'Cross Reaper' },
    { 'Stardiver', 'Drakesbane', "Camlann's Torment", 'Geirskogul', 'Sonic Thrust', 'Impulse Drive' },
    {}, {},
    { 'Realmrazer', 'Exudation', 'Dagan', 'Mystic Boon', 'Randgrith', 'Black Halo', 'Judgment', 'Hexa Strike', 'Flash Nova' },
    { 'Shattersoul', 'Myrkr', 'Vidohunir', 'Garland of Bliss', 'Omniscience', 'Gate of Tartarus', 'Cataclysm', 'Retribution' },
    { 'Apex Arrow', "Jishnu's Radiance", 'Empyreal Arrow', 'Refulgent Arrow', 'Namas Arrow', 'Sidewinder' },
    { 'Last Stand', 'Wildfire', 'Trueflight', 'Coronach', 'Leaden Salute', 'Detonator', 'Numbing Shot' },
};
local WS_BY_NAME = {};
for w, names in pairs(WS_LATER) do for _, n in ipairs(names) do WS_BY_NAME[n] = w; end end

---The weapon a weapon skill is for (an index into M.WEAPONS), or nil.
function M.weaponOf(id, name)
    name = name or '';
    if name:find('^Blade: ') then return 8; end
    if name:find('^Tachi: ') then return 9; end
    if WS_BY_NAME[name] then return WS_BY_NAME[name]; end
    if id and id >= 1 and id < 224 then return math.floor(id / 16); end
    return nil;
end

-- ---------------------------------------------------------------- abilities, by job

-- Each job's abilities and pet commands, by name (the client keeps no job with them).
local JA = {
    WAR = 'Mighty Strikes|Berserk|Warcry|Defender|Aggressor|Provoke|Tomahawk|Retaliation|Restraint|Blood Rage|Brazen Rush|Warrior\'s Charge',
    MNK = 'Hundred Fists|Boost|Dodge|Focus|Chakra|Counterstance|Footwork|Formless Strikes|Mantra|Perfect Counter|Impetus|Chi Blast|Inner Strength',
    WHM = 'Benediction|Divine Seal|Afflatus Solace|Afflatus Misery|Martyr|Devotion|Sacrosanctity|Divine Caress|Asylum',
    BLM = 'Manafont|Elemental Seal|Mana Wall|Enmity Douse|Manawell|Subtle Sorcery|Cascade',
    RDM = 'Chainspell|Convert|Composure|Saboteur|Spontaneity|Stymie',
    THF = 'Perfect Dodge|Steal|Sneak Attack|Flee|Trick Attack|Mug|Hide|Accomplice|Collaborator|Despoil|Conspirator|Bully|Feint|Larceny',
    PLD = 'Invincible|Holy Circle|Shield Bash|Sentinel|Cover|Rampart|Fealty|Chivalry|Divine Emblem|Sepulcher|Palisade|Intervene',
    DRK = 'Blood Weapon|Arcane Circle|Last Resort|Weapon Bash|Souleater|Consume Mana|Dark Seal|Diabolic Eye|Nether Void|Arcane Crest|Scarlet Delirium|Soul Enslavement',
    BST = 'Familiar|Charm|Gauge|Tame|Call Beast|Reward|Feral Howl|Killer Instinct|Bestial Loyalty|Unleash|Fight|Heel|Leave|Stay|Sic|Ready|Snarl|Spur|Run Wild',
    BRD = 'Soul Voice|Pianissimo|Nightingale|Troubadour|Tenuto|Marcato|Clarion Call',
    RNG = 'Eagle Eye Shot|Sharpshot|Barrage|Shadowbind|Camouflage|Unlimited Shot|Scavenge|Velocity Shot|Flashy Shot|Stealth Shot|Double Shot|Bounty Shot|Decoy Shot|Hover Shot|Overkill',
    SAM = 'Meikyo Shisui|Warding Circle|Third Eye|Hasso|Meditate|Seigan|Sekkanoki|Konzen-ittai|Hamanoha|Hagakure|Shikikoyo|Blade Bash|Sengikori|Yaegasumi',
    NIN = 'Mijin Gakure|Yonin|Innin|Sange|Futae|Issekigan|Mikage',
    DRG = 'Spirit Surge|Ancient Circle|Jump|High Jump|Super Jump|Spirit Link|Call Wyvern|Deep Breathing|Angon|Spirit Jump|Soul Jump|Dragon Breaker|Fly High|Restoring Breath|Smiting Breath|Dismiss|Steady Wing',
    SMN = 'Astral Flow|Release|Assault|Retreat|Avatar\'s Favor|Elemental Siphon|Apogee|Mana Cede|Astral Conduit|Blood Pact: Rage|Blood Pact: Ward',
    BLU = 'Azure Lore|Chain Affinity|Burst Affinity|Convergence|Diffusion|Efflux|Unbridled Learning|Unbridled Wisdom',
    COR = 'Wild Card|Phantom Roll|Quick Draw|Random Deal|Snake Eye|Fold|Triple Shot|Crooked Cards|Cutting Cards|Double-Up',
    PUP = 'Overdrive|Activate|Repair|Deploy|Deactivate|Retrieve|Role Reversal|Ventriloquy|Tactical Switch|Cooldown|Deus Ex Automata|Heady Artifice|Maintenance',
    DNC = 'Trance|Saber Dance|Fan Dance|No Foot Rise|Presto|Grand Pas|Contradance',
    SCH = 'Tabula Rasa|Light Arts|Dark Arts|Sublimation|Addendum: White|Addendum: Black|Modus Veritas|Enlightenment|Libra|Caper Emissarius|Penury|Celerity|Accession|Rapture|Altruism|Tranquility|Perpetuance|Parsimony|Alacrity|Manifestation|Ebullience|Focalization|Equanimity|Immanence',
    GEO = 'Bolster|Full Circle|Lasting Emanation|Ecliptic Attrition|Collimated Fervor|Life Cycle|Blaze of Glory|Dematerialize|Theurgic Focus|Concentric Pulse|Mending Halation|Radial Arcana|Entrust|Widened Compass',
    RUN = 'Elemental Sforzo|Ignis|Gelus|Flabra|Tellus|Sulpor|Unda|Lux|Tenebrae|Vallation|Swordplay|Swipe|Lunge|Pflug|Valiance|Embolden|Vivacious Pulse|Gambit|Battuta|Rayke|Liement|One for All|Odyllic Subterfuge',
};
-- and by the shape of their names: rolls and shots (COR), maneuvers (PUP), a dancer's steps and the rest
local JA_PATTERNS = {
    { ' Roll$', 'COR' }, { '^%a+ Shot$', 'COR' }, { ' Maneuver$', 'PUP' },
    { 'Samba', 'DNC' }, { 'Waltz', 'DNC' }, { ' Step$', 'DNC' }, { 'Flourish', 'DNC' }, { ' Jig', 'DNC' },
};
local JOB_ID = {};
for i, j in ipairs(game.JOBS) do JOB_ID[j] = i; end
local JA_JOB = {};
for job, list in pairs(JA) do
    for name in list:gmatch('[^|]+') do JA_JOB[name] = JOB_ID[job]; end
end

-- The client's ability types that are one job's (checked against the server's abilities.sql, every one):
-- 8 Phantom Roll and 9 Quick Draw (COR), 10 Blood Pact: Ward (SMN), 11-14, 16, 17 and 19 a dancer's sambas,
-- waltzes, steps, flourishes and jigs (DNC), 15 stratagems (SCH), 18 Ready (BST), 21-23 runes, wards and
-- effusions (RUN). 6 is Blood Pact: Rage (SMN), which the wyverns' breaths share: by id, then SMN.
-- Types 1 and 2 (abilities, pet commands) are many jobs': by id (lib/abilityjobs), then by name.
local TYPE_JOB = { [8] = 'COR', [9] = 'COR', [10] = 'SMN', [11] = 'DNC', [12] = 'DNC', [13] = 'DNC', [14] = 'DNC',
    [15] = 'SCH', [16] = 'DNC', [17] = 'DNC', [18] = 'BST', [19] = 'DNC', [21] = 'RUN', [22] = 'RUN', [23] = 'RUN' };
local RAGE = 6;
-- pet commands: Sic, Fight and the like (2), blood pacts (6, 10), Ready (18)
M.PET_TYPES = { [2] = true, [6] = true, [10] = true, [18] = true };

---An ability's resource index: its own id below 0x200 (as the game keeps it) is at id + 0x200.
function M.resIndex(id)
    id = tonumber(id);
    if not id then return nil; end
    return id < 0x200 and id + 0x200 or id;
end

-- lib/abilityjobs: [resource index] = job id, from the server's data (loaded when first needed)
M.serverJobs = nil;
local function serverJob(id)
    if M.serverJobs == nil then
        local ok, t = pcall(require, 'lib.abilityjobs');
        M.serverJobs = ok and type(t) == 'table' and t or false;
    end
    local i = M.resIndex(id);
    return M.serverJobs and i and M.serverJobs[i] or nil;
end

---The job an ability is for (a job id), or nil: its type when that is one job's, else the server's job for its
---id, else its name; a type 6 one the server has no job for (a wyvern's breath) is no job's.
function M.jobOf(name, typ, id)
    name = name or '';
    if TYPE_JOB[typ or -1] then return JOB_ID[TYPE_JOB[typ]]; end
    local s = id and serverJob(id);
    if s == 0 then return nil; end   -- the server's, no job's: a pet's own move
    if s then return s; end
    if typ == RAGE then return JOB_ID.SMN; end
    if JA_JOB[name] then return JA_JOB[name]; end
    for _, p in ipairs(JA_PATTERNS) do
        if name:find(p[1]) then return JOB_ID[p[2]]; end
    end
    return nil;
end

-- ---------------------------------------------------------------- everything the client knows, read once

local all = nil;

---Every spell, ability and weapon skill a player job can have: { spells, abilities, ws } (read once).
function M.everything()
    if all then return all; end
    local out = { spells = {}, abilities = {}, ws = {}, traits = {} };
    local okR, rm = pcall(res);
    if not okR or not rm then return out; end
    for id = 1, 0x400 do
        local ok, s = pcall(rm.GetSpellById, rm, id);
        local name = ok and s and text(s.Name) or '';
        if ok and s and name ~= '' and (game.SPELL_TYPES[s.Type or 0] or s.Type == 8) then
            -- the jobs that learn it, and the lowest level any does
            local lv, low, lowJob = s.LevelRequired, nil, nil;
            local jobs = {};
            if lv then
                for j = 1, #game.JOBS do
                    local need = lv[j + 1];
                    if need and need > 0 and need < 255 then
                        jobs[j] = need;
                        if not low or need < low then low, lowJob = need, j; end
                    end
                end
            end
            if low or s.Type == 8 then
                out.spells[#out.spells + 1] = { kind = 'ma', id = id, name = name, level = low or 0, job = lowJob,
                    jobs = jobs, type = s.Type, skill = s.Skill, element = s.Element, mp = s.ManaCost or 0,
                    targets = s.Targets or 0, cast = (s.CastTime or 0) / 4, recastDelay = (s.RecastDelay or 0) / 4,
                    desc = text(s.Description) };
            end
        end
    end
    local seen = {};
    for idx = 0x200, 0x6FF do   -- job abilities and pet commands from 0x200, traits from 0x601 (id + 0x600)
        local ok, a = pcall(rm.GetAbilityById, rm, idx);
        local name = ok and a and text(a.Name) or '';
        if ok and a and name ~= '' and not seen[name] then
            if a.Type == 4 then
                seen[name] = true;
                out.traits[#out.traits + 1] = { kind = 'trait', id = a.Id, res = idx, tid = idx - 0x600, name = name,
                    desc = text(a.Description) };
            elseif a.Type ~= 3 and idx <= 0x600 then
                local job = M.jobOf(name, a.Type, a.Id);
                if job then
                    seen[name] = true;
                    out.abilities[#out.abilities + 1] = { kind = M.PET_TYPES[a.Type or 0] and 'pet' or 'ja', id = a.Id,
                        name = name, job = job, targets = a.Targets or 0, timer = a.RecastTimerId, tp = a.TPCost or 0,
                        mp = a.ManaCost or 0, element = a.Element, desc = text(a.Description) };
                end
            end
        end
    end
    seen = {};
    for id = 1, 0x1FF do
        local ok, a = pcall(rm.GetAbilityById, rm, id);
        local name = ok and a and text(a.Name) or '';
        if ok and a and a.Type == 3 and name ~= '' and not seen[name] and M.weaponOf(id, name) then
            seen[name] = true;
            out.ws[#out.ws + 1] = { kind = 'ws', id = id, name = name, targets = a.Targets or 0x20, element = a.Element,
                desc = text(a.Description) };
        end
    end
    all = out;
    return out;
end

---Reads the client's lists again on the next M.everything (tests).
function M.forget() all = nil; end

-- ---------------------------------------------------------------- traits and mounts you have

local ROMAN = { 'I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X' };

---The job traits (lib/jobtraits: id -> job -> { rank, level }), read once; false if the file is missing.
function M.jobTraits()
    if M.jobTraitData == nil then
        local ok, t = pcall(require, 'lib.jobtraits');
        M.jobTraitData = ok and type(t) == 'table' and t or false;
    end
    return M.jobTraitData;
end

-- a copy of a trait for a job, at the rank it has by level `lvl` (nil: the lowest rank, for the list of what you lack)
local function traitFor(t, job, ranks, lvl)
    local pick = nil;
    for _, rl in ipairs(ranks) do
        if lvl == nil then if not pick then pick = rl; end
        elseif rl[2] <= lvl then pick = rl; end
    end
    if not pick then return nil; end
    local c = {};
    for k, v in pairs(t) do c[k] = v; end
    c.job, c.level, c.rank = job, pick[2], pick[1];
    if #ranks > 1 and pick[1] > 1 and not c.name:find('%s[IVX]+$') then c.name = c.name .. ' ' .. (ROMAN[pick[1]] or pick[1]); end
    return c;
end

---What the game says you have: Player:HasTrait(0x600 + the trait's id), read from the list the server sent
---(Merits and Blue Mage's set spells included, on any server). nil when this Ashita can't say.
local function hasTrait(p, t)
    if not p or not p.HasTrait then return nil; end
    local ok, has = pcall(p.HasTrait, p, t.res or (0x600 + (t.tid or 0)));
    if not ok then return nil; end
    return has == true;
end

---The traits you have (the game's own list; the level table only gives a rank and level where it knows one),
---and the rest with the job and level of the lowest one of your jobs gives (else any job's lowest): { have, others }.
---Without the game's list (HasTrait missing), the main and support job's at their levels, by the table.
local function traitsKnown(list, me)
    local data = M.jobTraits() or {};
    local have, others = {}, {};
    local ok, p = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer(); end);
    p = ok and p or nil;
    local job, sub = me and me.job or 0, me and me.sub or 0;
    for _, t in ipairs(list) do
        local per = data[t.tid or -1];
        local best = nil;
        if per then
            for _, js in ipairs({ { job, me and me.level }, { sub, me and me.subLevel } }) do
                local j, lv = js[1], js[2];
                if j and j > 0 and per[j] then
                    local c = traitFor(t, j, per[j], lv or 0);
                    if c and (not best or c.rank > best.rank) then best = c; end
                end
            end
        end
        local has = hasTrait(p, t);
        if has == nil then has = best ~= nil; end
        if has then
            have[#have + 1] = best or t;   -- no rank or level when the table has none: the name alone
        elseif per then
            local low = nil;
            for j, ranks in pairs(per) do
                local c = traitFor(t, j, ranks, nil);
                if c and (not low or c.level < low.level or (c.level == low.level and c.job < low.job)) then low = c; end
            end
            if low then others[#others + 1] = low; end
        end
    end
    return have, others;
end

---Your mounts (from the key items that let you call them), as commands; Chocobo with a chocobo license.
function M.mounts()
    local ok, kis = pcall(function () return require('modules.ui.journal').keyItems(); end);
    local out = {};
    if not ok or type(kis) ~= 'table' then return out; end
    local seen = {};
    for _, ki in ipairs(kis) do
        local n = tostring(ki.name or '');
        local name;
        if n:lower():find('chocobo license') then name = 'Chocobo';
        elseif ki.group == 'Mounts' then name = n:gsub('^\226\153\170', ''):gsub('%s+[Cc]ompanion$', ''); end
        if name and name ~= '' and not seen[name] then
            seen[name] = true;
            out[#out + 1] = { kind = 'cmd', id = 1000 + (tonumber(ki.id) or 0), name = name,
                text = ('/mount "%s"'):format(name), desc = 'Call your mount.' };
        end
    end
    table.sort(out, function (a, b) return a.name < b.name; end);
    return out;
end

-- ---------------------------------------------------------------- the tree

local function sortByName(list) table.sort(list, function (a, b) return a.name < b.name; end); end

-- a list of what you have, and (inactive on) what you don't, greyed
local function merged(have, others, inactive)
    local out, inList = {}, {};
    for _, a in ipairs(have) do out[#out + 1] = a; inList[a.kind .. ':' .. tostring(a.id)] = true; end
    if inactive then
        for _, a in ipairs(others) do
            if not inList[a.kind .. ':' .. tostring(a.id)] then
                local c = {};
                for k, v in pairs(a) do c[k] = v; end
                c.inactive = true;
                out[#out + 1] = c;
            end
        end
    end
    return out;
end

---The categories down the side, for what you know now (K: { spells, abilities, ws }) and your jobs (me).
---Each: { id, label, list, active, kids = { ... } }. Lists left out: inactive ones (with inactive false), and
---active ones with nothing in them.
function M.tree(K, me, inactive)
    local A = M.everything();
    local job, sub = me and me.job or 0, me and me.sub or 0;
    local out = {};
    local function show(c)
        if c.always then return true; end
        if inactive then return c.list == nil or #c.list > 0; end
        return c.active and (c.list == nil or #c.list > 0);
    end
    local function parent(id, label, kids, extra)
        local p = { id = id, label = label, kids = {} };
        for k, v in pairs(extra or {}) do p[k] = v; end
        for _, c in ipairs(kids) do if show(c) then p.kids[#p.kids + 1] = c; c.parent = id; end end
        if #p.kids > 0 then
            p.active = false;
            for _, c in ipairs(p.kids) do if c.active then p.active = true; end end
            out[#out + 1] = p;
        end
    end

    -- Magic, by skill
    local mg, order = {}, {};
    local function group(g)
        if not mg[g] then mg[g] = { have = {}, others = {} }; order[#order + 1] = g; end
        return mg[g];
    end
    local spellById = {};
    for _, x in ipairs(A.spells) do spellById[x.id] = x; end
    for _, sp in ipairs(K.spells or {}) do
        local skill = sp.skill;
        if skill == nil and spellById[sp.id] then skill = spellById[sp.id].skill; end
        table.insert(group(M.magicGroup(skill, sp.type)).have, sp);
    end
    for _, sp in ipairs(A.spells) do
        local mine = (job > 0 and sp.jobs[job]) or (sub > 0 and sp.jobs[sub]);
        local g = group(M.magicGroup(sp.skill, sp.type));
        local c = {};
        for k, v in pairs(sp) do c[k] = v; end
        if mine then c.job, c.level = (job > 0 and sp.jobs[job]) and job or sub, mine; end
        table.insert(g.others, c);
        if mine then g.yours = true; end
    end
    table.sort(order, function (a, b) return magicOrder(a) < magicOrder(b); end);
    local kids = {};
    for _, g in ipairs(order) do
        local list = merged(mg[g].have, mg[g].others, inactive);
        table.sort(list, function (a, b)
            if (a.inactive or false) ~= (b.inactive or false) then return not a.inactive; end
            if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0); end
            return a.name < b.name;
        end);
        kids[#kids + 1] = { id = 'ma:' .. tostring(g), label = magicLabel(g), list = list, magic = true,
            active = #mg[g].have > 0 };
    end
    parent('magic', 'Magic', kids, { magic = true });

    -- Weapon Skills, by weapon: the one in your hand is the one you have skills for
    local ws = {};
    for w = 0, #M.WEAPONS do ws[w] = { have = {}, others = {} }; end
    local other = { have = {}, others = {} };
    for _, a in ipairs(K.ws or {}) do table.insert((ws[M.weaponOf(a.id, a.name) or -1] or other).have, a); end
    for _, a in ipairs(A.ws) do table.insert(ws[M.weaponOf(a.id, a.name)].others, a); end
    kids = {};
    for w = 0, #M.WEAPONS do
        local list = merged(ws[w].have, ws[w].others, inactive);
        sortByName(list);
        kids[#kids + 1] = { id = 'ws:' .. w, label = M.WEAPONS[w], list = list, active = #ws[w].have > 0 };
    end
    if #other.have > 0 then
        sortByName(other.have);
        kids[#kids + 1] = { id = 'ws:other', label = 'Other', list = other.have, active = true };
    end
    parent('ws', 'Weapon Skills', kids);

    -- Job Abilities and Pet Commands, by job
    local abilityById = {};
    for _, a in ipairs(A.abilities) do abilityById[a.id] = a; end
    for _, kind in ipairs({ 'ja', 'pet' }) do
        local by, rest = {}, {};
        for j = 1, #game.JOBS do by[j] = { have = {}, others = {} }; end
        for _, a in ipairs(K.abilities or {}) do
            if a.kind == kind then
                local j = (abilityById[a.id] and abilityById[a.id].job) or M.jobOf(a.name, a.type, a.id);
                if j and by[j] then table.insert(by[j].have, a); else rest[#rest + 1] = a; end
            end
        end
        for _, a in ipairs(A.abilities) do
            if a.kind == kind and by[a.job] then table.insert(by[a.job].others, a); end
        end
        kids = {};
        -- your jobs first
        local jobs = {};
        if job > 0 and by[job] then jobs[#jobs + 1] = job; end
        if sub > 0 and sub ~= job and by[sub] then jobs[#jobs + 1] = sub; end
        for j = 1, #game.JOBS do if j ~= job and j ~= sub then jobs[#jobs + 1] = j; end end
        for _, j in ipairs(jobs) do
            local list = merged(by[j].have, by[j].others, inactive);
            sortByName(list);
            kids[#kids + 1] = { id = kind .. ':' .. j, label = game.JOB_NAMES[j] or game.job(j), list = list, job = j,
                active = j == job or j == sub or #by[j].have > 0 };
        end
        if #rest > 0 then
            sortByName(rest);
            kids[#kids + 1] = { id = kind .. ':other', label = 'Other', list = rest, active = true };
        end
        parent(kind, kind == 'ja' and 'Job Abilities' or 'Pet Commands', kids);
    end

    -- Traits (to read: not used, not dragged)
    local traits, lacking = traitsKnown(A.traits, me);
    local tlist = merged(traits, lacking, inactive);
    table.sort(tlist, function (a, b)
        if (a.inactive or false) ~= (b.inactive or false) then return not a.inactive; end
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0); end
        return a.name < b.name;
    end);
    local t = { id = 'traits', label = 'Traits', list = tlist, active = #traits > 0 };
    if show(t) then out[#out + 1] = t; end

    -- Mounts, General, Macros
    local m = { id = 'mounts', label = 'Mounts', list = K.mounts or {}, active = true };
    if show(m) then out[#out + 1] = m; end
    out[#out + 1] = { id = 'general', label = 'General', list = game.GENERAL, active = true, always = true };
    out[#out + 1] = { id = 'macros', label = 'Macros', active = true, always = true };
    return out;
end

---Finds a category (or a list under one) by id.
function M.find(tree, id)
    for _, c in ipairs(tree) do
        if c.id == id then return c; end
        for _, k in ipairs(c.kids or {}) do if k.id == id then return k; end end
    end
    return nil;
end

---The lists to show for a category: its own, or (one with lists under it) each of those.
function M.lists(c)
    if not c then return {}; end
    if c.kids then return c.kids; end
    return { c };
end

return M;
