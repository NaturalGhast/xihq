-- XIUI's hotbars brought over (modules/ui/xiuiimport): its files read as data, its slots mapped to XIHQ's,
-- the sets merged or replaced, the first load's offer once per character. Fixtures of our own; the real XIUI
-- settings on this PC, when there, only read.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

local savedCore = rawget(_G, 'AshitaCore');
_G.AshitaCore = { GetInstallPath = function () return 'C:\\fake\\'; end };

local game = require('modules.ui.game');
local hotbars = require('modules.ui.hotbars');
package.loaded['modules.ui.xiuiimport'] = nil;
local xi = require('modules.ui.xiuiimport');

local files = {};
xi.readFile = function (p) return files[p]; end
xi.itemByName = function (name) return ({ potion = 4112 })[name:lower()]; end
xi.itemName = function (id) return ({ [4112] = 'Potion', [16465] = 'Bronze Knife' })[id]; end
local NAMES = {
    ma = { cure = 1, fire = 144 },
    ja = { provoke = { id = 0x10, pet = false }, punch = { id = 0x220, pet = true } },
    ws = { ['fast blade'] = 1 },
};

local DIR = 'C:\\fake\\config\\addons\\xiui\\';

-- a profile as XIUI writes it (Ashita's settings: settings["a"]["b"] = v; lines), made from a table
local function serialize(t, path, out)
    out = out or {};
    for k, v in pairs(t) do
        local key = path .. (type(k) == 'number' and ('[%d]'):format(k) or ('[%q]'):format(k));
        if type(v) == 'table' then
            out[#out + 1] = key .. ' = {};';
            serialize(v, key, out);
        elseif type(v) == 'string' then
            out[#out + 1] = ('%s = %q;'):format(key, v);
        else
            out[#out + 1] = ('%s = %s;'):format(key, tostring(v));
        end
    end
    return out;
end
local function profileText(us)
    local lines = { "require('common');", '', 'local settings = T{ };', 'settings["userSettings"] = {};' };
    for _, l in ipairs(serialize(us, 'settings["userSettings"]')) do lines[#lines + 1] = l; end
    lines[#lines + 1] = 'return settings;';
    return table.concat(lines, '\n');
end

local function fixture()
    return {
        hotbar = { activePalettePerJob = { ['1:0'] = 'Default' }, paletteOrder = { ['1:0'] = { 'Default', 'AoE' } } },
        hotbarBar1 = { jobSpecific = true, slotActions = {
            ['1:0:palette:Default'] = {
                [1] = { actionType = 'ja', action = 'Provoke', target = '<t>' },
                ['2'] = { actionType = 'ws', action = 'Fast Blade', target = 't' },
                [3] = { macroRef = 7, macroPaletteKey = 1 },
                [4] = { actionType = 'ma', action = 'Cure', target = '<stpc>' },
                [5] = { cleared = true },
                [6] = { actionType = 'item', action = 'Potion', target = '<me>' },
                [7] = { actionType = 'equip', action = 'Bronze Knife', itemId = 16465, equipSlot = 'main' },
                [8] = { actionType = 'ma', action = 'Nonesuch' },
                [9] = { actionType = 'trust', action = 'Shantotto' },
                [10] = { macroRef = 99 },
            },
            ['1:0:palette:AoE'] = { [1] = { actionType = 'ma', action = 'Fire' } },
            ['1:13'] = { [1] = { actionType = 'ma', action = 'Fire', target = '<t>' } },
            ['Fenrir'] = { [1] = { actionType = 'pet', action = 'Moonlit Charge' } },
        } },
        hotbarBar4 = { jobSpecific = false, slotActions = { global = { [12] = { actionType = 'macro', macroText = '/sit', displayName = 'Sit' } } } },
        hotbarCrossbar = { useSharedExpandedBar = true, slotActions = {
            ['1:0'] = { L2 = { [1] = { actionType = 'ja', action = 'Provoke' } },
                Shared = { [7] = { actionType = 'ws', action = 'Fast Blade' } } },
            ['1:0:palette:Tank'] = { R2 = { [3] = { actionType = 'ja', action = 'Provoke' } } },
            Carbuncle = { L2 = { [1] = { actionType = 'pet', action = 'Healing Ruby' } } },
        } },
        macroDB = { [1] = { { id = 7, actionType = 'macro', action = 'Pull', displayName = 'Pull',
            macroText = '/ja "Provoke" <t>\n/wait 1\n/p Pulling <t>' } } },
    };
end

local function setFiles(us, profile)
    files = {};
    files[DIR .. 'Tester_42\\settings.lua'] = "require('common');\nlocal settings = T{ };\nsettings[\"currentProfile\"] = \""
        .. (profile or 'Default') .. "\";\nreturn settings;\n";
    files[DIR .. 'profiles\\' .. (profile or 'Default') .. '.lua'] = profileText(us);
end

test('XIUI files read as data: a profile, a broken file, a missing one, a loop, nothing global', function ()
    setFiles(fixture());
    local us, who = xi.find('Tester', 42);
    eq(type(us), 'table', 'found');
    eq(who, 'Tester (profile Default)');
    eq(us.hotbarBar1.slotActions['1:0:palette:Default'][1].action, 'Provoke');
    files['x'] = 'settings = {';
    local t, why = xi.loadData('x');
    eq(t, nil); eq(why:match('^unreadable') ~= nil, true, 'a broken file: ' .. tostring(why));
    t, why = xi.loadData('nope');
    eq(why, 'missing');
    files['loop'] = 'while true do end';
    t, why = xi.loadData('loop');
    eq(t, nil, 'a file that never ends is stopped');
    files['os'] = 'os.execute("x"); return {}';
    eq(xi.loadData('os'), nil, 'no os, io or require of its own');
    local _, w2 = xi.find('Nobody', 1);
    eq(w2, 'No XIUI settings for Nobody.');
    -- before profiles: the character's file held userSettings itself
    files[DIR .. 'Old_5\\settings.lua'] = 'local s = {}; s["userSettings"] = { hotbarBar1 = {} }; return s;';
    eq(type((xi.find('Old', 5)).hotbarBar1), 'table', 'an older XIUI');
    files[DIR .. 'Odd_6\\settings.lua'] = 'return { currentProfile = "..\\\\..\\\\x" }';
    eq(xi.find('Odd', 6), nil, 'a profile name with a path in it');
end);

test('XIUI slots to XIHQ: by name, macros, unusual targets as macros, the rest listed', function ()
    local data = xi.read(fixture(), NAMES);
    eq(table.concat(data.order, ','), 'WAR_none,WAR_NIN', 'pairs: WAR (any support job) and WAR/NIN');
    local w = data.pairs.WAR_none;
    eq(w.palette, 'Default', 'the palette XIUI had up');
    local s = w.slots;
    eq(s.b1s1.kind .. ' ' .. s.b1s1.id, 'ja 16', 'Provoke: a job ability, by its id');
    eq(s.b1s2.kind .. ' ' .. s.b1s2.id, 'ws 1', 'Fast Blade (a slot kept by its text number)');
    eq(s.b1s3.kind, 'macro', 'a macro from macroDB');
    eq(s.b1s3.name, 'Pull');
    eq(s.b1s3.text:find('/wait 1', 1, true) ~= nil, true, 'its lines as they were');
    eq(s.b1s4.kind .. ' ' .. s.b1s4.text, 'macro /ma "Cure" <stpc>', 'Cure on <stpc>: a one-line macro');
    eq(s.b1s5, nil, 'a cleared slot: empty');
    eq(s.b1s6.kind .. ' ' .. s.b1s6.id, 'item 4112', 'Potion by name, on yourself: the item');
    eq(s.b1s7.kind .. ' ' .. s.b1s7.id .. ' ' .. s.b1s7.name, 'item 16465 Bronze Knife', '/equip: the item (XIHQ equips gear)');
    eq(s.b1s8, nil); eq(s.b1s9, nil); eq(s.b1s10, nil);
    eq(s.b4s12.kind .. ' ' .. s.b4s12.text, 'macro /sit', 'a bar for every job: in each pair');
    eq(data.pairs.WAR_NIN.slots.b4s12 ~= nil, true, 'WAR/NIN too');
    eq(data.pairs.WAR_NIN.slots.b1s1.id, 144, 'WAR/NIN its own: Fire');
    local skipped = table.concat(data.skipped, '\n');
    -- the crossbar: its own to set 1 (L2 + D-pad Up: 1; Shared's A to L2 > R2 and R2 > L2), a palette to set 2
    eq(s.x1s1.kind .. ' ' .. s.x1s1.id, 'ja 16', 'crossbar L2 up');
    eq(s.x1s23.id, 1, 'Shared, its 7th (A): L2 > R2'); eq(s.x1s31.id, 1, 'and R2 > L2');
    eq(s.x2s11.id, 16, 'palette Tank: set 2, R2 + D-pad Down');
    eq(w.cross, 3);
    eq(data.pairs.WAR_NIN.slots.x1s1.id, 16, 'WAR/NIN has no crossbar of its own: the job crossbar, as XIUI');
    for _, want in ipairs({ 'Crossbar pet palette Carbuncle (1 slots).', 'Pet palette Fenrir.', 'WAR/- bar 1 slot 8: Nonesuch: not found.',
        'WAR/- bar 1 slot 9: trust: not a kind XIHQ has.', 'WAR/- bar 1 slot 10: a macro XIUI no longer has.',
        'WAR/-: palette AoE (1 slots).' }) do
        eq(skipped:find(want, 1, true) ~= nil, true, 'listed: ' .. want .. '\n' .. skipped);
    end
end);

-- XIHQ's settings, as the hotbars keep them
local function fakeS()
    return { hotbar_sets = { WAR_NIN = { b1s1 = { kind = 'ja', id = 99, name = 'Berserk' } }, WAR_THF = {} },
        macros = {}, macro_folders = {} };
end

test('merge fills empty slots, replace clears the set, a WAR (any) set fills your other WAR sets', function ()
    local S = fakeS();
    game.S = S;
    local data = xi.read(fixture(), NAMES);
    local plan = xi.plan(data, S);
    eq(plan[1].name .. ' ' .. plan[1].mode .. ' ' .. table.concat(plan[1].targets, ','), 'WAR_none new WAR_none,WAR_THF',
        'WAR (any support job): to WAR/- and your WAR/THF (no XIUI data of its own)');
    eq(plan[2].name .. ' ' .. plan[2].mode .. ' ' .. plan[2].have, 'WAR_NIN merge 1', 'WAR/NIN has a slot already');
    local res = xi.apply(data, plan, S);
    eq(S.hotbar_sets.WAR_NIN.b1s1.id, 99, 'merge: the slot already there kept');
    eq(res.kept, 1);
    eq(S.hotbar_sets.WAR_NIN.b4s12.kind, 'macro', 'and the empty ones filled');
    eq(S.hotbar_sets.WAR_THF.b1s1.id, 16, 'WAR/THF from the WAR (any) set');
    eq(S.hotbar_last.main_WAR, 'WAR_none', 'a WAR pair met later starts from it');
    eq(res.macros, 3, 'Pull, Cure <stpc>, Sit');
    local m = game.macro(S.hotbar_sets.WAR_none.b1s3.id);
    eq(m.name .. ' ' .. tostring(m.folder), 'Pull XIUI', 'in the XIUI folder');
    eq(S.macro_folders[1], 'XIUI');
    -- again: the same macros, nothing new
    local res2 = xi.apply(data, xi.plan(data, S), S);
    eq(res2.macros, 0, 'macros used again');
    eq(res2.slots, 0, 'every slot set already: kept');
    -- replace
    plan = xi.plan(data, S);
    plan[2].mode = 'replace';
    plan[1].mode = 'skip';
    xi.apply(data, plan, S);
    eq(S.hotbar_sets.WAR_NIN.b1s1.id, 144, 'replace: Fire over Berserk');
    -- the mode button
    local p = { have = 3, mode = 'merge' };
    eq(xi.stepMode(p) .. ' ' .. xi.stepMode(p) .. ' ' .. xi.stepMode(p), 'replace skip merge');
    p = { have = 0, mode = 'new' };
    eq(xi.stepMode(p) .. ' ' .. xi.stepMode(p), 'skip new');
end);

test('support job option on: each slot to the main or the support job\'s set; one set for all jobs', function ()
    local S = fakeS();
    S.hotbar_opts = { split = true };
    game.S = S;
    local realOwner = hotbars.owner;
    hotbars.owner = function (slot) return slot.kind == 'ma' and 'sub' or 'main'; end
    local data = xi.read(fixture(), NAMES);
    xi.apply(data, xi.plan(data, S), S);
    hotbars.owner = realOwner;
    eq(S.hotbar_sets.sub_NIN.b1s1.id, 144, 'Fire (the support job\'s) to sub_NIN');
    eq(S.hotbar_sets.main_WAR.b1s1.id, 16, 'Provoke to main_WAR');
    -- per job off: the pair you're on, into the one set
    S = fakeS();
    S.hotbar_opts = { per_job = false };
    game.S = S;
    local realJobs = hotbars.jobs;
    hotbars.jobs = function () return 1, 13; end
    xi.apply(data, xi.plan(data, S), S);
    hotbars.jobs = realJobs;
    eq(S.hotbar.b1s1.id, 144, 'WAR/NIN, into the one set');
end);

test('the first load: offered once per character with XIUI hotbars; Import, then Done', function ()
    setFiles(fixture());
    local S = fakeS();
    game.S = S;
    xi.settings = function () return S; end
    xi.save = function () end;
    xi.names = function () return NAMES; end
    local said = {};
    xi.init(function (t) said[#said + 1] = t; end);
    xi.character = function () return 'Tester', 42; end
    local shown = {};
    xi.showBar = function (b) shown[#shown + 1] = b; end
    xi.tick(false);
    eq(xi.asking, nil, 'not while windows are down');
    xi.tick(true);
    eq(xi.asking and xi.asking.offered, true, 'offered');
    eq(require('modules.ui.prompts').current(), 'xiui', 'its turn among the load\'s prompts');
    local realJobs = hotbars.jobs;
    hotbars.jobs = function () return 1, 13; end
    local res = xi.answer(true);
    hotbars.jobs = realJobs;
    eq(res.slots > 0, true, 'imported');
    eq(S.xiui_import, 'done', 'answered');
    eq(table.concat(shown, ','), '1,4', 'the bars with slots for WAR/NIN shown');
    eq(said[1]:match('^XIUI hotbars: %d+ slots in %d+ sets%.') ~= nil, true, said[1]);
    eq(said[2], 'Not brought over:');
    eq(xi.asking.result ~= nil, true, 'the window stays up with what was done');
    xi.close();
    xi.init();
    xi.tick(true);
    eq(xi.asking, nil, 'never offered again');
    -- "Not now" counts too; a character without XIUI hotbars isn't offered
    S.xiui_import = nil;
    xi.init();
    xi.tick(true);
    xi.answer(false);
    eq(S.xiui_import, 'done', 'Not now: not again');
    S.xiui_import = nil;
    xi.init();
    xi.character = function () return 'Nobody', 1; end
    xi.tick(true);
    eq(xi.asking, nil, 'nothing to offer');
    -- the command and the settings button: asked again, or why not
    xi.character = function () return 'Tester', 42; end
    S.xiui_import = 'done';
    eq(xi.open(), true, 'opened by hand');
    xi.close();
    xi.character = function () return 'Nobody', 1; end
    said = {};
    xi.init(function (t) said[#said + 1] = t; end);
    eq(xi.open(), false);
    eq(said[1], 'No XIUI settings for Nobody.');
end);

test('XIUI macros of their own lines come over, on a bar or only in a palette (/squad and the like)', function ()
    local us = fixture();
    us.macroDB.global = {
        { id = 8, actionType = 'macro', displayName = 'Squad up', macroText = '/squad add Shantotto\n/squad add Ayame' },
        { id = 9, actionType = 'macro', displayName = 'Blank', macroText = '   ' },
        { id = 10, actionType = 'ma', action = 'Cure', displayName = 'Cure' },
    };
    us.macroDB['15:avatar:Carbuncle'] = { [1] = { id = 11, actionType = 'macro', displayName = 'Party chat', macroText = 'hello all' } };
    local data = xi.read(us, NAMES);
    local names = {};
    for _, m in ipairs(data.macros) do names[#names + 1] = m.name; end
    eq(table.concat(names, ','), 'Pull,Party chat,Squad up', 'each XIUI macro once (Pull is on a bar too)');
    eq(data.macros[3].text, '/squad add Shantotto\n/squad add Ayame', 'its lines as they are');
    local skipped = table.concat(data.skipped, '\n');
    eq(skipped:find('Macro Blank: a macro with no lines.', 1, true) ~= nil, true, skipped);
    eq(skipped:find('Macro Cure', 1, true), nil, 'a palette entry for a game action: not a macro of its own');
    local S = fakeS();
    game.S = S;
    local res = xi.apply(data, xi.plan(data, S), S);
    eq(res.macros, 5, 'Pull, Cure <stpc>, Sit on bars; Squad up and Party chat from the palettes');
    local found;
    for _, m in ipairs(game.macroList()) do if m.name == 'Squad up' then found = m; end end
    eq(found and found.folder, 'XIUI', 'in the XIUI folder');
    eq(found.text, '/squad add Shantotto\n/squad add Ayame');
    -- again: nothing new; with every job skipped the macros still come (used again)
    local plan = xi.plan(data, S);
    for _, p in ipairs(plan) do p.mode = 'skip'; end
    eq(xi.apply(data, plan, S).macros, 0, 'used again, not made twice');
    -- a character with macros and no hotbar slots: still something to import
    local only = { macroDB = { global = { { id = 1, actionType = 'macro', displayName = 'Squad up', macroText = '/squad add Ayame' } } } };
    setFiles(only);
    xi.character = function () return 'Tester', 42; end
    local r = xi.look(S);
    eq(r ~= nil, true, 'offered for the macros');
    eq(#r.data.order .. ' ' .. #r.data.macros, '0 1');
    setFiles({});
    local _, why = xi.look(S);
    eq(why, 'No XIUI hotbars or macros for Tester (profile Default).');
end);

test('XIUI Global macros of server commands (!squad attack) come over as typed, on a bar or not', function ()
    local us = fixture();
    us.macroDB.global = {
        { id = 1, actionType = 'macro', displayName = 'Squad attack', macroText = '!squad attack' },
        { id = 2, actionType = 'macro', displayName = 'Squad stop', macroText = '!squad stop' },
        { id = 3, actionType = 'macro', displayName = 'Camp', macroText = '!camp setup\n/wait 2\ncamp setup' },
    };
    us.hotbarBar5 = { jobSpecific = false, slotActions = { global = { [1] = { macroRef = 1, macroPaletteKey = 'global' } } } };
    local data = xi.read(us, NAMES);
    eq(data.pairs.WAR_none.slots.b5s1.text, '!squad attack', 'on a bar for every job');
    eq(data.pairs.WAR_NIN.slots.b5s1.text, '!squad attack');
    local skipped = table.concat(data.skipped, '\n');
    eq(skipped:find('quad', 1, true), nil, 'none of them left out: ' .. skipped);
    eq(skipped:find('Camp', 1, true), nil, skipped);
    local S = fakeS();
    game.S = S;
    xi.apply(data, xi.plan(data, S), S);
    local got = {};
    for _, m in ipairs(game.macroList()) do if m.folder == 'XIUI' then got[m.name] = m.text; end end
    eq(got['Squad attack'], '!squad attack');
    eq(got['Squad stop'], '!squad stop');
    eq(got['Camp'], '!camp setup\n/wait 2\ncamp setup', 'lines as they are');
    eq(game.macro(S.hotbar_sets.WAR_none.b5s1.id).text, '!squad attack', 'the bar slot: the same macro');
end);

test('icons: a slot\'s own (or its macro\'s) onto the action or macro; pictures copied, items the game\'s', function ()
    local icons = require('modules.ui.icons');
    local realFs, realInstall = icons.fs, icons.installPath;
    local disk, copies = {}, {};
    local XA = 'C:\\fake\\addons\\xiui\\assets\\hotbar\\';
    disk[XA .. 'abilities\\00528.png'] = 'file';
    disk[XA .. 'spells\\00001.png'] = 'file';
    disk[XA .. 'custom\\Weapons\\sword.png'] = 'file';
    icons.fs = {
        kind = function (p) return disk[p]; end,
        mkdir = function (p) disk[(p:gsub('\\+$', ''))] = 'dir'; return true; end,
        copy = function (a, b)
            if disk[a] ~= 'file' or disk[b] then return false; end
            disk[b] = 'file'; copies[#copies + 1] = b; return true;
        end,
        list = function () return { dirs = {}, files = {} }; end,
    };
    icons.installPath = function () return 'C:\\fake\\'; end
    -- where each kind comes from
    local v, src = xi.iconSource({ type = 'ability', id = 528 });
    eq(v .. ' ' .. src, 'XIUI/abilities/00528.png ' .. XA .. 'abilities\\00528.png', 'an ability\'s picture');
    v, src = xi.iconSource({ type = 'custom', path = 'submodules\\xiui-icons\\Jobs\\war.png' });
    eq(v .. ' ' .. src, 'XIUI/xiui-icons/Jobs/war.png C:\\fake\\addons\\xiui\\submodules\\xiui-icons\\XIUI\\assets\\hotbar\\Jobs\\war.png',
        'one of the xiui-icons set');
    v, src = xi.iconSource({ type = 'item', id = 4112 });
    eq(tostring(v) .. ' ' .. tostring(src), 'item:4112 nil', 'an item: the game\'s own picture');
    local _, _, why = xi.iconSource({ type = 'custom', path = '..\\..\\evil.png' });
    eq(why, 'a picture outside XIUI');
    _, _, why = xi.iconSource({ type = 'custom', path = 'C:\\evil.png' });
    eq(why, 'a picture outside XIUI', 'a drive');
    -- a profile with icons
    local us = fixture();
    local d = us.hotbarBar1.slotActions['1:0:palette:Default'];
    d[1].customIconType, d[1].customIconId = 'ability', 528;                  -- Provoke
    d['2'].customIconType, d['2'].customIconPath = 'custom', 'gone.png';      -- Fast Blade: file missing
    d[3].customIconType, d[3].customIconId = 'spell', 1;                      -- the slot's own; the macro's wins
    us.macroDB[1][1].customIconType, us.macroDB[1][1].customIconPath = 'custom', 'Weapons/sword.png';
    d[4].customIconType, d[4].customIconId = 'spell', 1;                      -- Cure <stpc>: a macro
    d[6].customIconType, d[6].customIconId = 'spell', 1;                      -- Potion: items show their own
    d[7].customIconType, d[7].customIconId = 'item', 16465;                   -- Bronze Knife: its own, quietly
    us.hotbarBar4.slotActions.global[12].customIconType = 'item';
    us.hotbarBar4.slotActions.global[12].customIconId = 4112;                 -- Sit
    us.hotbarBar1.slotActions['1:13'][1].customIconType = 'spell';
    us.hotbarBar1.slotActions['1:13'][1].customIconId = 1;                    -- Fire: you have your own
    local S = fakeS();
    S.action_icons = { ['ma:144'] = 'Mine/fire.png' };
    S.hotbar_sets.WAR_NIN = {};
    game.S = S;
    local data = xi.read(us, NAMES);
    local res = xi.apply(data, xi.plan(data, S), S);
    local W = S.hotbar_sets.WAR_none;
    eq(S.action_icons['ja:16'], 'XIUI/abilities/00528.png', 'Provoke: its icon');
    eq(disk['C:\\fake\\config\\addons\\xihq\\icons\\XIUI\\abilities\\00528.png'], 'file', 'copied into XIHQ\'s icons folder');
    eq(disk[XA .. 'abilities\\00528.png'], 'file', 'XIUI\'s left as it was');
    eq(game.macro(W.b1s3.id).icon, 'XIUI/custom/Weapons/sword.png', 'the macro: its own icon, on the macro');
    eq(game.macro(W.b1s4.id).icon, 'XIUI/spells/00001.png', 'Cure <stpc>: on its macro');
    eq(game.macro(W.b4s12.id).icon, 'item:4112', 'Sit: a game item\'s picture');
    eq(S.action_icons['ma:144'], 'Mine/fire.png', 'Fire: yours kept');
    eq(res.icons, 4, 'Provoke, Pull, Cure, Sit');
    eq(res.iconsKept, 1);
    local left = table.concat(res.iconsLeft, '\n');
    eq(left:find('Fast Blade: icon (file missing).', 1, true) ~= nil, true, left);
    eq(left:find('Potion: icon (items show their own).', 1, true) ~= nil, true, left);
    eq(left:find('Bronze Knife', 1, true), nil, 'an item shown by its own picture: not listed');
    eq(#res.iconsLeft, 2, 'each once: ' .. left);
    eq(xi.summary(res):find('4 icons.', 1, true) ~= nil, true, xi.summary(res));
    -- again: nothing copied twice, nothing counted
    local n = #copies;
    local res2 = xi.apply(data, xi.plan(data, S), S);
    eq(#copies, n, 'no second copies');
    eq(res2.icons, 0);
    -- the icon store takes an item's picture
    eq(icons.itemOf('item:4112'), 4112);
    eq(icons.set({ kind = 'ma', id = 1 }, 'item:4112'), true);
    eq(S.action_icons['ma:1'], 'item:4112');
    eq(icons.itemOf('Magic/cure.png'), nil);
    icons.fs, icons.installPath = realFs, realInstall;
end);

test('the real XIUI settings on this PC, read only, when there', function ()
    local root = 'D:\\XIForeverOffline\\Ashita\\';
    local f = io.open(root .. 'config\\addons\\xiui\\profiles\\profilelist.lua', 'rb');
    if not f then return; end
    f:close();
    local realRead, realRoot = xi.readFile, xi.root;
    xi.readFile = function (p)
        local h = io.open(p, 'rb');   -- read only
        if not h then return nil; end
        local t = h:read('*a');
        h:close();
        return t;
    end
    xi.root = function () return root; end
    local seen = 0;
    for _, who in ipairs({ { 'Natghast', 3 }, { 'Naturalghast', 2 }, { 'Petbuddy', 4 }, { 'Petpal', 5 }, { 'Soren', 1 } }) do
        local us = xi.find(who[1], who[2]);
        if us then
            seen = seen + 1;
            local ok, data = pcall(xi.read, us, NAMES);
            eq(ok, true, 'read: ' .. tostring(data));
            eq(type(data.order), 'table');
        end
    end
    xi.readFile, xi.root = realRead, realRoot;
    eq(seen > 0, true, 'at least one character read');
end);

_G.AshitaCore = savedCore;
return results;
