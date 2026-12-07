--[[
* xifui - what the game's Status menu shows, read from the client (Ashita's IPlayer): your profile, every
* job's level, master level and job points, your combat, magic and craft skills, merits and unity. No packets:
* the client keeps all of it, so it is read when drawn.
--]]

local game = require('modules.ui.game');

local M = {};

local function player() return AshitaCore:GetMemoryManager():GetPlayer(); end

---Calls p:fn(...) and gives a number (0 when it can't be read).
local function num(p, fn, ...)
    local f = p and p[fn];
    if type(f) ~= 'function' then return 0; end
    local ok, v = pcall(f, p, ...);
    return ok and tonumber(v) or 0;
end
M.num = num;

-- ---------------------------------------------------------------- jobs

-- Jobs as FFXI's menu groups them.
M.JOB_GROUPS = {
    { name = 'Starting Jobs', jobs = { 1, 2, 3, 4, 5, 6 } },
    { name = 'Advanced Jobs', jobs = { 7, 8, 9, 10, 11, 12, 13, 14, 15 } },
    { name = 'Expansion Jobs', jobs = { 16, 17, 18, 19, 20, 21, 22 } },
};

M.JP_MAX = 2100;      -- job points a job can spend
M.CP_PER_JP = 30000;  -- capacity points to a job point

-- Whether the per-job tables are read by job id (1 = WAR) or from 0: found from your main job's level, which
-- must match. nil until a level is known.
M.jobBase = nil;

local function jobIndex(p, job)
    if M.jobBase == nil then
        local main, lvl = num(p, 'GetMainJob'), num(p, 'GetMainJobLevel');
        if main > 0 and lvl > 0 then
            if num(p, 'GetJobLevel', main) == lvl then M.jobBase = 0;
            elseif num(p, 'GetJobLevel', main - 1) == lvl then M.jobBase = -1; end
        end
    end
    return job + (M.jobBase or 0);
end

---Every job: { id, abbr, name, level, master, jp, jpSpent, cp, main, sub }.
function M.jobs()
    local p = player();
    local main, sub = num(p, 'GetMainJob'), num(p, 'GetSubJob');
    local out = {};
    for id = 1, #game.JOBS do
        local i = jobIndex(p, id);
        local j = {
            id = id, abbr = game.JOBS[id], name = game.JOB_NAMES[id],
            level = num(p, 'GetJobLevel', i),
            master = num(p, 'GetJobMasterLevel', i),
            jp = num(p, 'GetJobPoints', i),
            jpSpent = num(p, 'GetJobPointsSpent', i),
            cp = num(p, 'GetCapacityPoints', i),
            main = id == main, sub = id == sub,
        };
        if j.main then j.level = math.max(j.level, num(p, 'GetMainJobLevel')); end
        out[id] = j;
    end
    return out;
end

-- ---------------------------------------------------------------- skills

-- Combat skills by their index in the client's table (Ashita's combatskills_t).
M.COMBAT = {
    { 1, 'Hand-to-Hand' }, { 2, 'Dagger' }, { 3, 'Sword' }, { 4, 'Great Sword' }, { 5, 'Axe' },
    { 6, 'Great Axe' }, { 7, 'Scythe' }, { 8, 'Polearm' }, { 9, 'Katana' }, { 10, 'Great Katana' },
    { 11, 'Club' }, { 12, 'Staff' }, { 25, 'Archery' }, { 26, 'Marksmanship' }, { 27, 'Throwing' },
};
M.DEFENSE = { { 28, 'Guard' }, { 29, 'Evasion' }, { 30, 'Shield' }, { 31, 'Parrying' } };
M.MAGIC = {
    { 32, 'Divine Magic' }, { 33, 'Healing Magic' }, { 34, 'Enhancing Magic' }, { 35, 'Enfeebling Magic' },
    { 36, 'Elemental Magic' }, { 37, 'Dark Magic' }, { 38, 'Summoning Magic' }, { 39, 'Ninjutsu' },
    { 40, 'Singing' }, { 41, 'String Instrument' }, { 42, 'Wind Instrument' }, { 43, 'Blue Magic' },
    { 44, 'Geomancy' }, { 45, 'Handbell' },
};
M.AUTOMATON = { { 22, 'Automaton Melee' }, { 23, 'Automaton Archery' }, { 24, 'Automaton Magic' } };
M.CRAFTS = {
    { 0, 'Fishing' }, { 1, 'Woodworking' }, { 2, 'Smithing' }, { 3, 'Goldsmithing' }, { 4, 'Clothcraft' },
    { 5, 'Leathercraft' }, { 6, 'Bonecraft' }, { 7, 'Alchemy' }, { 8, 'Cooking' }, { 9, 'Synergy' },
};
M.CRAFT_RANKS = { [0] = 'Amateur', 'Recruit', 'Initiate', 'Novice', 'Apprentice', 'Journeyman', 'Craftsman',
    'Artisan', 'Adept', 'Veteran', 'Expert', 'Authority', 'Luminary', 'Master', 'Grandmaster' };

-- A skill as the client stores it: a 16-bit word (Ashita gives an object with GetSkill/IsCapped, or the word).
local function skillOf(v, craft)
    if v == nil then return 0, false, 0; end
    if type(v) == 'number' then
        if craft then return bit.rshift(bit.band(v, 0x1FE0), 5), bit.band(v, 0x8000) ~= 0, bit.band(v, 0x1F); end
        return bit.band(v, 0x7FFF), bit.band(v, 0x8000) ~= 0, 0;
    end
    local okS, s = pcall(function () return v:GetSkill(); end);
    local okC, c = pcall(function () return v:IsCapped(); end);
    local okR, r = pcall(function () return craft and v:GetRank() or 0; end);
    return okS and tonumber(s) or 0, okC and c == true, okR and tonumber(r) or 0;
end
M.skillOf = skillOf;

local function list(defs, craft)
    local p = player();
    local out = {};
    for _, d in ipairs(defs) do
        local v;
        if p then
            local ok, r = pcall(function ()
                if craft then return p:GetCraftSkill(d[1]); end
                return p:GetCombatSkill(d[1]);
            end);
            if ok then v = r; end
        end
        local level, capped, rank = skillOf(v, craft);
        out[#out + 1] = { id = d[1], name = d[2], level = level, capped = capped, rank = rank,
            rankName = craft and M.CRAFT_RANKS[rank] or nil };
    end
    return out;
end

---Skills: { combat, defense, magic, automaton, crafts }, each a list of { name, level, capped, rank, rankName }.
function M.skills()
    return {
        combat = list(M.COMBAT), defense = list(M.DEFENSE), magic = list(M.MAGIC),
        automaton = list(M.AUTOMATON), crafts = list(M.CRAFTS, true),
    };
end

-- ---------------------------------------------------------------- profile

-- Unity leaders, by the client's faction number.
M.UNITY = { 'Pieuje', 'Ayame', 'Invincible Shield', 'Apururu', 'Maat', 'Aldo', 'Jakoh Wahcondalo',
    'Naja Salaheem', 'Flaviria', 'Yoran-Oran', 'Sylvie' };

local function zoneName(id)
    if not id or id <= 0 then return nil; end
    local ok, v = pcall(function () return AshitaCore:GetResourceManager():GetString('zones.names', id); end);
    if ok and type(v) == 'string' and v ~= '' then return v; end
    return nil;
end

---The Profile page: game.profile() plus home point, rank points, item level, unity, mastery, merits.
function M.profile()
    local out = game.profile();
    local p = player();
    if not p then return out; end
    out.rankPoints = num(p, 'GetRankPoints');
    out.homepoint = zoneName(num(p, 'GetHomepoint'));
    local il = num(p, 'GetItemLevel');
    if il > 0 then out.itemLevel = il + 99; end
    local su = bit.band(num(p, 'GetSuLevel'), 0xFF);
    if su > 0 then out.superior = su; end
    local f = num(p, 'GetUnityFaction');
    if f > 0 then
        out.unity = M.UNITY[f] or ('Unity ' .. f);
        out.unityPoints = num(p, 'GetUnityPoints');
        out.unityEval = num(p, 'GetUnityPersonalEvaluationPoints');
    end
    local mj = num(p, 'GetMasteryJob');
    if mj > 0 then
        out.mastery = { job = game.JOB_NAMES[mj] or game.job(mj), level = num(p, 'GetMasteryJobLevel'),
            exp = num(p, 'GetMasteryExp'), need = num(p, 'GetMasteryExpNeeded') };
    end
    out.merits = num(p, 'GetMeritPoints');
    out.meritsMax = num(p, 'GetMeritPointsMax');
    out.limit = num(p, 'GetLimitPoints');
    local okM, mode = pcall(function () return p:GetIsLimitModeEnabled(); end);
    out.limitMode = okM and mode == true;
    local okB, lb = pcall(function () return p:GetIsLimitBreaker(); end);
    out.limitBreaker = okB and lb == true;
    return out;
end

return M;
