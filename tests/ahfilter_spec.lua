-- Tests for the Auction House's Browse filters (modules/ui/ahfilter): job and race bitmasks, level range,
-- what counts as gear, the sorts, search over several categories, and the settings they're kept in.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

local af = require('modules.ui.ahfilter');
local bit = require('bit');

local function jobs(...)
    local m = 0;
    for _, j in ipairs({ ... }) do m = bit.bor(m, bit.lshift(1, j)); end
    return m;
end
local WAR, MNK, WHM, BLM, RDM, THF, PLD, RUN = 1, 2, 3, 4, 5, 6, 7, 22;
local HUME_M, HUME_F, ELVAAN_M, TARU_M, MITHRA, GALKA = 1, 2, 3, 5, 7, 8;

-- items: id -> resource; names: id -> name
local RES = {
    [1] = { Slots = 0x02, Level = 10, Jobs = jobs(WAR, PLD), Races = af.ALL_RACES },       -- shield
    [2] = { Slots = 0x01, Level = 30, Jobs = jobs(WAR, PLD, RUN), Races = af.ALL_RACES },  -- sword
    [3] = { Slots = 0x20, Level = 50, Jobs = jobs(WHM, BLM, RDM), Races = 0 },             -- body, races 0
    [4] = { Slots = 0x20, Level = 75, Jobs = jobs(THF), Races = bit.lshift(1, MITHRA) },   -- Mithra only
    [5] = { Slots = 0x20, Level = 99, ItemLevel = 119, Jobs = jobs(WAR) },                  -- ilvl
    [6] = { Slots = 0x20, Level = 99, ItemLevel = 109, Jobs = jobs(WAR) },
    [7] = { Slots = 0 },                                                                   -- a potion
    [8] = { Slots = 0x20, Level = 1, Jobs = 0x7FFFFE, Races = bit.bor(bit.lshift(1, HUME_M), bit.lshift(1, ELVAAN_M), bit.lshift(1, TARU_M), bit.lshift(1, GALKA)) },   -- male only
};
local NAMES = { 'Buckler', 'Xiphos', 'Robe', 'Mithran Gilet', 'Ilvl 119 Coat', 'Ilvl 109 Coat', 'Potion', 'Rusty Vest' };
local function res(id) return RES[id]; end
local function name(id) return NAMES[id] or ('Item ' .. id); end
local function item(id, single, stack) return { id = id, single = single or 0, stack = stack or 0 }; end
local function rows(f, me, q, sources)
    return af.rows({ sources = sources or { { cat = 18, items = { item(1, 1), item(2, 0, 2), item(3, 5), item(4), item(5, 2), item(6, 1), item(7, 9), item(8) } } },
        query = q or '', f = f, me = me or { job = WAR, race = HUME_M }, res = res, name = name });
end
local function ids(list)
    local out = {};
    for _, r in ipairs(list) do out[#out + 1] = tostring(r.id); end
    return table.concat(out, ',');
end
local function F(t)
    local f = {};
    for k, v in pairs(af.DEFAULTS) do f[k] = v; end
    for k, v in pairs(t or {}) do f[k] = v; end
    return f;
end

test('job bitmask: bit n is job n; Jobs 0 or an unknown job passes', function ()
    local m = jobs(WAR, PLD);
    eq(af.jobOk(m, WAR), true, 'WAR');
    eq(af.jobOk(m, PLD), true, 'PLD');
    eq(af.jobOk(m, MNK), false, 'MNK');
    eq(af.jobOk(m, THF), false, 'THF');
    eq(af.jobOk(jobs(RUN), RUN), true, 'RUN, bit 22');
    eq(af.jobOk(jobs(RUN), 21), false, 'GEO is not RUN');
    eq(af.jobOk(0, MNK), true, 'no jobs named');
    eq(af.jobOk(m, 0), true, 'job not known');
    eq(af.jobOk(m, nil), true, 'job nil');
    eq(af.jobOk(0x7FFFFE, BLM), true, 'all jobs');
end);

test('race bitmask: bit n is race n (1 Hume male .. 8 Galka); 0 or 0x1FE is everyone', function ()
    local mithra = bit.lshift(1, MITHRA);
    eq(af.raceOk(mithra, MITHRA), true, 'Mithra');
    eq(af.raceOk(mithra, HUME_F), false, 'Hume female');
    eq(af.raceOk(mithra, GALKA), false, 'Galka');
    eq(af.raceOk(af.ALL_RACES, GALKA), true, 'all');
    eq(af.raceOk(0, TARU_M), true, 'none named');
    eq(af.raceOk(mithra, 0), true, 'race not known');
    local male = RES[8].Races;
    eq(af.raceOk(male, HUME_M), true, 'Hume male');
    eq(af.raceOk(male, HUME_F), false, 'Hume female, male only');
    eq(af.raceOk(male, GALKA), true, 'Galka');
end);

test('levels: min and max inclusive, 0 no bound; typed levels clamp to 1-99', function ()
    eq(af.levelOk(30, 0, 0), true, 'no bounds');
    eq(af.levelOk(30, 30, 30), true, 'exactly');
    eq(af.levelOk(29, 30, 0), false, 'under min');
    eq(af.levelOk(31, 0, 30), false, 'over max');
    eq(af.levelOk(75, 70, 0), true, 'min only');
    eq(af.levelOk(nil, 1, 0), false, 'no level under min 1');
    eq(af.parseLevel(''), 0, 'empty');
    eq(af.parseLevel('0'), 0, 'zero');
    eq(af.parseLevel('45'), 45, '45');
    eq(af.parseLevel('150'), 99, 'clamped');
    eq(af.parseLevel('x'), 0, 'not a number');
end);

test('gear: only items with slots are judged by level, job and race', function ()
    eq(af.isGear(RES[1]), true, 'shield');
    eq(af.isGear(RES[7]), false, 'potion');
    eq(af.isGear(nil), false, 'unknown');
    local f = F({ lv_min = 50, job_on = true, race_on = true });
    eq(af.passGear(f, RES[7], { job = WAR, race = HUME_M }), true, 'a potion passes');
    eq(af.passGear(f, nil, { job = WAR }), true, 'no resource passes');
    eq(af.gearActive(F()), false, 'defaults');
    eq(af.gearActive(F({ lv_max = 20 })), true, 'max');
    eq(af.gearActive(F({ race_on = true })), true, 'race');
    eq(af.gearCat(3), true, 'swords');
    eq(af.gearCat(26), true, 'back');
    eq(af.gearCat(62), true, 'grips');
    eq(af.gearCat(33), false, 'medicines');
    eq(af.gearCat(nil), false, 'none');
end);

test('rows: my job, a picked job, my race, level range, for sale only', function ()
    eq(ids(rows(F())), '1,6,5,4,7,3,8,2', 'all, by name');
    eq(ids(rows(F({ job_on = true }))), '1,6,5,7,8,2', 'my job (WAR); the potion stays');
    eq(ids(rows(F({ job_on = true, job_pick = THF }))), '4,7,8', 'THF picked');
    eq(ids(rows(F({ job_on = true }), { job = BLM, race = 0 })), '7,3,8', 'my job BLM');
    eq(ids(rows(F({ job_pick = THF }))), '1,6,5,4,7,3,8,2', 'job picked but off: no filter');
    eq(ids(rows(F({ race_on = true }), { job = WAR, race = HUME_F })), '1,6,5,7,3,2', 'Hume female: no Mithra or male-only');
    eq(ids(rows(F({ race_on = true }), { job = WAR, race = MITHRA })), '1,6,5,4,7,3,2', 'Mithra');
    eq(ids(rows(F({ lv_min = 30, lv_max = 75 }))), '4,7,3,2', '30-75');
    eq(ids(rows(F({ lv_max = 10 }))), '1,7,8', 'up to 10');
    eq(ids(rows(F({ for_sale = true }))), '1,6,5,7,3,2', 'for sale only');
    eq(ids(rows(F({ job_on = true, lv_min = 99 }))), '6,5,7', 'WAR at 99');
end);

test('rows: search; the level kept for sorting; an item listed once across categories', function ()
    eq(ids(rows(F(), nil, 'coat')), '6,5', 'search');
    local r = rows(F(), nil, 'xiphos')[1];
    eq(r.level, 30, 'level'); eq(r.gear, true, 'gear'); eq(r.cat, 18, 'its category'); eq(r.stacks, true, 'stacks');
    eq(rows(F(), nil, 'potion')[1].level, 0, 'not gear: level 0');
    local two = { { cat = 3, items = { item(2, 1) } }, { cat = 33, items = { item(7, 1), item(2, 4) } } };
    local out = rows(F(), nil, '', two);
    eq(ids(out), '7,2', 'once each');
    eq(out[2].cat, 3, 'from the first category');
end);

test('sort by column: name, level (item level breaks ties), single, stack; desc flips; ties by name', function ()
    eq(ids(rows(F({ order = 'name' }))), '1,6,5,4,7,3,8,2', 'name A-Z');
    eq(ids(rows(F({ order = 'name', desc = true }))), '2,8,3,7,4,5,6,1', 'name Z-A');
    eq(ids(rows(F({ order = 'level' }))), '7,8,1,2,3,4,6,5', 'level up; potion 0 first; ilvl 109 before 119');
    eq(ids(rows(F({ order = 'level', desc = true }))), '5,6,4,3,2,1,8,7', 'level down');
    eq(ids(rows(F({ order = 'single', desc = true }))), '7,3,5,1,6,4,8,2', 'most singles first, then name');
    eq(ids(rows(F({ order = 'single' }))), '4,8,2,1,6,5,3,7', 'fewest singles first');
    eq(ids(rows(F({ order = 'stack', desc = true }))), '2,1,6,5,4,7,3,8', 'most stacks first');
    eq(ids(rows(F({ order = 'nonsense' }))), '1,6,5,4,7,3,8,2', 'unknown: by name');
    local nostack = af.sort({ { id = 1, name = 'A', level = 0, ilevel = 0, single = 0, stack = 0, stacks = false },
        { id = 2, name = 'B', level = 0, ilevel = 0, single = 0, stack = 0, stacks = true } }, 'stack', true);
    eq(nostack[1].id, 2, 'not sold in stacks goes after none for sale');
    local same = af.sort({ { id = 9, name = 'A', level = 1, ilevel = 0, single = 0, stack = 0 },
        { id = 3, name = 'A', level = 1, ilevel = 0, single = 0, stack = 0 } }, 'level', true);
    eq(same[1].id, 3, 'same name and level: by id');
end);

test('header clicks: a new column takes its own first way; the same column flips', function ()
    local f = F();
    af.setOrder(f, 'single'); eq(f.order, 'single', 'single'); eq(f.desc, true, 'most first');
    af.setOrder(f, 'single'); eq(f.desc, false, 'flipped');
    af.setOrder(f, 'level'); eq(f.order, 'level', 'level'); eq(f.desc, false, 'low first');
    af.setOrder(f, 'level'); eq(f.desc, true, 'flipped');
    af.setOrder(f, 'name'); eq(f.order, 'name', 'name'); eq(f.desc, false, 'A-Z');
    af.setOrder(f, 'bogus'); eq(f.order, 'name', 'unknown ignored');
end);

test('settings: made with the defaults, filled out, reset', function ()
    local S = {};
    local f = af.state(S);
    eq(S.ah_filter, f, 'kept in settings');
    eq(f.order, 'name', 'default sort'); eq(f.job_pick, 0, 'my job by default'); eq(f.job_on, false, 'job off');
    eq(af.isDefault(f), true, 'default');
    S.ah_filter = { order = 'stack', desc = true, lv_min = 20 };
    f = af.state(S);
    eq(f.order, 'stack', 'kept'); eq(f.desc, true, 'kept'); eq(f.lv_min, 20, 'kept'); eq(f.for_sale, false, 'filled');
    eq(af.isDefault(f), false, 'not default');
    af.reset(f);
    eq(af.isDefault(f), true, 'reset');
    eq(af.state(nil), nil, 'no settings');
    S.ah_filter = { order = 'price', lv_max = 'x' };
    f = af.state(S);
    eq(f.order, 'name', 'unknown order'); eq(f.lv_max, 0, 'wrong type');
end);

test("settings as Ashita's T{}: its methods (min, max, sort, all, ...) aren't taken for values", function ()
    local methods = {};
    for _, k in ipairs({ 'min', 'max', 'sort', 'all', 'any', 'desc', 'order', 'race_on', 'for_sale', 'lv_min', 'job_pick' }) do
        methods[k] = function () end;
    end
    local function T(t) return setmetatable(t or {}, { __index = methods }); end
    local S = T({ ah_filter = T() });
    local f = af.state(S);
    eq(f, S.ah_filter, 'the same table');
    eq(rawget(f, 'lv_min'), 0, 'lv_min filled'); eq(f.lv_min, 0, 'lv_min read');
    eq(f.order, 'name', 'order'); eq(f.desc, false, 'desc'); eq(f.for_sale, false, 'for sale');
    eq(f.all_cats, false, 'all categories off'); eq(f.job_pick, 0, 'job pick');
    eq(af.isDefault(f), true, 'default');
    eq(#rows(f), 8, 'every row, no error');
    af.setOrder(f, 'level'); eq(f.order, 'level', 'set');
    af.reset(f); eq(af.isDefault(f), true, 'reset');
    -- saved values, read back on load as a T{}: kept
    local S2 = T({ ah_filter = T({ lv_min = 30, order = 'single', desc = true, race_on = true }) });
    local g = af.state(S2);
    eq(g.lv_min, 30, 'min kept'); eq(g.order, 'single', 'order kept'); eq(g.desc, true, 'desc kept'); eq(g.race_on, true, 'race kept');
end);

return results;
