-- Which job an ability is: the client's type when that is one job's, else the server's table (lib/abilityjobs),
-- else its name. Checked against the real table, so a shot, a ward or a Ready move can't land on the wrong job.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

local JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG',
    'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' };
package.loaded['modules.ui.game'] = { JOBS = JOBS,
    text = function (t) if type(t) == 'table' then return t[1] or ''; end return t or ''; end,
    GENERAL = {}, SPELL_TYPES = {} };
package.loaded['modules.ui.journal'] = { keyItems = function () return {}; end };

local actcats = require('modules.ui.actcats');
local function job(name, typ, id)
    local j = actcats.jobOf(name, typ, id);
    return j and JOBS[j] or 'none';
end

test('jobs: Quick Draw shots are Corsair\'s, Phantom Rolls too', function ()
    for i, n in ipairs({ 'Fire Shot', 'Ice Shot', 'Wind Shot', 'Earth Shot', 'Thunder Shot', 'Water Shot',
            'Light Shot', 'Dark Shot' }) do
        eq(job(n, 9, 636 + i), 'COR', n);
    end
    eq(job('Corsair\'s Roll', 8, 626), 'COR');
end);

test('jobs: Blood Pact: Ward is Summoner\'s; Rage too, but the wyverns\' breaths are no job\'s', function ()
    eq(job('Healing Ruby', 10, 1024), 'SMN', 'a ward');
    eq(job('Searing Light', 6, 1030), 'SMN', 'a rage');
    eq(job('Cacodemonia', 6, 1175), 'SMN', 'a rage the server lacks: by its type');
    eq(job('Healing Breath', 6, 1152), 'none', 'a wyvern\'s breath');
    eq(job('Flame Breath', 6, nil), 'SMN', 'no id: by its type');
end);

test('jobs: Ready moves are a beastmaster\'s, pet commands; the server\'s BRD slips put right', function ()
    eq(job('Foot Kick', 18, 1184), 'BST');
    eq(job('Acid Mist', 18, 1252), 'BST');
    eq(actcats.PET_TYPES[18], true, 'Ready: a pet command');
    eq(actcats.PET_TYPES[9], nil, 'Quick Draw: not');
end);

test('jobs: the server\'s table before names; names when it has none', function ()
    eq(job('Provoke', 1, 547), 'WAR');
    eq(job('Stratagems', 1, 735), 'SCH', 'the server\'s, no name rule');
    eq(job('Hover Shot', 1, 907), 'RNG');
    eq(job('Provoke', 1, nil), 'WAR', 'no id: by name');
end);

test('jobs: either id form (the game\'s, below 0x200, or the resource index) finds the same', function ()
    eq(actcats.resIndex(125), 637); eq(actcats.resIndex(637), 637); eq(actcats.resIndex('x'), nil);
    eq(job('Fire Shot', 9, 125), 'COR'); eq(job('Provoke', nil, 35), job('Provoke', nil, 547));
end);

test('jobs: hotbars put a support job\'s ability on its bar by either id', function ()
    local hb = require('modules.ui.hotbars');
    eq(hb.owner({ kind = 'ja', id = 637 }, 1, 17), 'sub', 'Fire Shot as WAR/COR');
    eq(hb.owner({ kind = 'ja', id = 125 }, 1, 17), 'sub', 'by the game\'s id');
    eq(hb.owner({ kind = 'ja', id = 637 }, 17, 15), 'main', 'as COR/SMN');
end);

test('jobs: the export writes them, Ready moves as pet commands', function ()
    local ABILITIES = {
        [637] = { Id = 637, Name = { 'Fire Shot' }, Type = 9 },
        [1024] = { Id = 1024, Name = { 'Healing Ruby' }, Type = 10 },
        [1152] = { Id = 1152, Name = { 'Healing Breath' }, Type = 6 },
        [1184] = { Id = 1184, Name = { 'Foot Kick' }, Type = 18 },
    };
    local rm = { GetSpellById = function () return nil; end,
        GetAbilityById = function (_, id) return ABILITIES[id]; end };
    AshitaCore = { GetResourceManager = function () return rm; end };
    local X = require('modules.ui.actexport');
    local by = {};
    for _, a in ipairs(X.collect()) do by[a.name] = a; end
    eq(by['Fire Shot'].job, 'COR'); eq(by['Fire Shot'].kind, 'ja');
    eq(by['Healing Ruby'].job, 'SMN'); eq(by['Healing Ruby'].kind, 'pet');
    eq(by['Healing Breath'].job, nil, 'no job'); eq(by['Healing Breath'].kind, 'pet');
    eq(by['Foot Kick'].job, 'BST'); eq(by['Foot Kick'].kind, 'pet');
    AshitaCore = nil;
end);

return results;
