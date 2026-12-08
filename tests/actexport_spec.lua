-- /xihq export actions: every action the client lists, with its icon key, written as JSON.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end
local function ok(v, what) if not v then error(what or 'expected true', 2); end end

-- ---------------------------------------------------------------- stand-ins
local GENERAL = {
    { kind = 'cmd', id = 1, name = 'Attack', text = '/attack <t>', desc = 'Draw your weapon and attack your target.' },
};
package.loaded['modules.ui.game'] = {
    JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG',
        'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' },
    SPELL_TYPES = { [1] = 'White Magic', [2] = 'Black Magic', [3] = 'Summoning Magic', [4] = 'Ninjutsu',
        [5] = 'Songs', [6] = 'Blue Magic', [7] = 'Geomancy' },
    GENERAL = GENERAL,
    text = function (t) if type(t) == 'table' then return t[1] or ''; end return t or ''; end,
    job = function (id) return ''; end,
    S = nil,
};
package.loaded['modules.ui.gfx'] = {};
package.loaded['modules.ui.journal'] = { keyItems = function ()
    return { { id = 3072, name = 'Chocobo license' }, { id = 3100, name = 'Raptor companion', group = 'Mounts' } };
end };

local SPELLS = {
    [1] = { Name = { 'Cure' }, Description = { 'Restores HP.\nOne target.' }, Type = 1, Skill = 33,
        LevelRequired = { [4] = 1, [6] = 3 }, ManaCost = 8, Targets = 0x1F, Element = 6 },
    [144] = { Name = { 'Fire' }, Description = { 'Deals "fire" damage.' }, Type = 2, Skill = 36,
        LevelRequired = { [5] = 1 }, ManaCost = 7, Targets = 0x20, Element = 0 },
    [300] = { Name = { 'Unused' }, Type = 2, Skill = 36, LevelRequired = {} },   -- no job learns it
    [896] = { Name = { 'Shantotto' }, Description = { 'Calls a trust.' }, Type = 8, Skill = 0 },
};
local ABILITIES = {
    [0x210] = { Id = 0x10, Name = { 'Provoke' }, Type = 1, Targets = 0x20 },
    [0x240] = { Id = 0x40, Name = { 'Searing Light' }, Type = 6, Targets = 0x01, Element = 6 },
    [0x250] = { Id = 0x50, Name = { 'Resist Sleep' }, Type = 4, Description = { 'Resists sleep.' } },
    [0x260] = { Id = 0x60, Name = { 'Provoke' }, Type = 1 },   -- a second id under the same name
    [0x611] = { Id = 0x411, Name = { 'Dual Wield' }, Type = 4, Description = { 'Two weapons.' } },   -- past 0x600
    [0x612] = { Id = 0x412, Name = { 'Dual Wield' }, Type = 4 },   -- the next tier, same name
    [32] = { Id = 32, Name = { 'Fast Blade' }, Type = 3, Targets = 0x20 },
    [230] = { Id = 230, Name = { 'Requiescat' }, Type = 3, Targets = 0x20 },
};
local rm = {
    GetSpellById = function (_, id) return SPELLS[id]; end,
    GetAbilityById = function (_, id) return ABILITIES[id]; end,
};
local tmpdir = (os.getenv('TEMP') or os.getenv('TMPDIR') or '.'):gsub('[\\/]$', '');
AshitaCore = {
    GetResourceManager = function () return rm; end,
    GetInstallPath = function () return tmpdir .. '\\'; end,
};

local X = require('modules.ui.actexport');
-- the server's jobs for these made-up ids (lib/abilityjobs has the real ones; tests/abilityjobs_spec reads it)
require('modules.ui.actcats').serverJobs = { [0x210] = 1, [0x260] = 1 };

local function byKey(list) local t = {}; for _, a in ipairs(list) do t[a.key] = a; end return t; end

-- ---------------------------------------------------------------- the list

test('export: every kind, each with the key its icon is kept by, sorted by kind then id', function ()
    local list = X.collect();
    local keys = {};
    for _, a in ipairs(list) do keys[#keys + 1] = a.key; end
    eq(table.concat(keys, ','), 'ma:1,ma:144,ma:896,ja:16,pet:64,ws:32,ws:230,cmd:1,cmd:4072,cmd:4100,trait:80,trait:1041');
end);

test('export: spells keep their jobs, lowest level, element, skill list; a spell no job learns is left out', function ()
    local a = byKey(X.collect());
    eq(a['ma:1'].jobs.WHM, 1); eq(a['ma:1'].jobs.RDM, 3); eq(a['ma:1'].level, 1);
    eq(a['ma:1'].element, 6); eq(a['ma:1'].group, '33'); eq(a['ma:1'].typeName, 'White Magic');
    eq(a['ma:144'].jobs.BLM, 1);
    eq(a['ma:896'].typeName, 'Trust'); eq(a['ma:896'].group, 'trust');
    eq(a['ma:300'], nil, 'Unused');
end);

test('export: abilities by job, pet commands apart, one per name; weapon skills by weapon with skillchains', function ()
    local a = byKey(X.collect());
    eq(a['ja:16'].job, 'WAR'); eq(a['ja:96'], nil, 'the second Provoke');
    eq(a['pet:64'].job, 'SMN'); eq(a['pet:64'].element, 6);
    eq(a['ws:32'].weapon, 'Sword'); eq(a['ws:230'].weapon, 'Sword', 'Requiescat, by name');
    ok(type(a['ws:32'].skillchain) == 'table' and #a['ws:32'].skillchain > 0, 'Fast Blade has skillchain properties');
    eq(a['trait:80'].desc, 'Resists sleep.');
    eq(a['trait:1041'].res, 0x611, 'traits past 0x600, with where they sit'); eq(a['trait:1042'], nil, 'one per name');
end);

test('export: general actions and mounts as commands', function ()
    local a = byKey(X.collect());
    eq(a['cmd:1'].group, 'General'); eq(a['cmd:1'].text, '/attack <t>');
    eq(a['cmd:4072'].name, 'Chocobo'); eq(a['cmd:4072'].group, 'Mount');
    eq(a['cmd:4100'].name, 'Raptor');
end);

-- ---------------------------------------------------------------- JSON

test('export: JSON escapes quotes, backslashes and control characters, sorts keys', function ()
    eq(X.json('a"b\\c\nd\1'), '"a\\"b\\\\c\\nd\\u0001"');
    eq(X.json({ b = 1, a = true }), '{\n  "a": true,\n  "b": 1\n}');
    eq(X.json({ 1, 2 }), '[\n  1,\n  2\n]');
    eq(X.json({}), '[]');
    eq(X.json(0.5), '0.5');
    eq(X.json(0 / 0), 'null');
end);

test('export: writes actions.json in the config folder and says how many', function ()
    eq(X.path(), tmpdir .. '\\config\\addons\\xihq\\actions.json');
    local path = tmpdir .. '/xihq_actexport_test.json';
    local p, n = X.write(path);
    eq(p, path); eq(n, 12);
    local f = assert(io.open(path, 'rb'));
    local s = f:read('*a');
    f:close();
    os.remove(path);
    ok(s:find('"format": 1', 1, true), 'format');
    ok(s:find('"key": "ma:1"', 1, true), 'a key');
    ok(s:find('"desc": "Restores HP.\\nOne target."', 1, true), 'escaped description');
    ok(s:find('"ma": 3', 1, true), 'counts');
end);

test('export: a folder that can\'t be written says why', function ()
    local p, why = X.write(tmpdir .. '/no such folder/actions.json');
    eq(p, nil);
    ok(type(why) == 'string' and why ~= '', 'a reason');
end);

return results;
