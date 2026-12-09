-- The first load's welcome: XIV looked for in the background, the prompt once per install ("Not now" kept),
-- the theme set, and the load's prompts one at a time (clash, controls, welcome).
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

local saved = {};
for _, k in ipairs({ 'modules.ui.welcome', 'modules.ui.prompts', 'modules.ui.themes', 'modules.others', 'modules.unsupported' }) do
    saved[k] = package.loaded[k];
end
local savedCore = rawget(_G, 'AshitaCore');
_G.AshitaCore = { GetInstallPath = function () return 'C:\\fake\\'; end };

package.loaded['modules.ui.welcome'] = nil;
local wel = require('modules.ui.welcome');
local imp = require('modules.ui.xivimport');

-- a fake install: files by path, a clock, the importer started
local files, now, unix, launched, imported, importedWith;
local function reset()
    files, now, unix, launched, imported, importedWith = {}, 0, 1000, {}, false, nil;
    files[imp.program()] = 'exe';
    wel.exists = function (p) return files[p] ~= nil; end
    wel.readFile = function (p) return files[p]; end
    wel.writeFile = function (p, t) files[p] = t; return true; end
    wel.now = function () return now; end
    wel.time = function () return unix; end
    wel.launch = function (file, params) launched[#launched + 1] = params; return true; end
    wel.imported = function () return imported; end
    wel.startImport = function (dir) importedWith = dir; return true; end
end
local saves = 0;
local function settings() return { ui = { xiv_dir = 'X:\\XIV' } }; end

test('the detect file: found and its folder, missing, or not a detect', function ()
    local f = wel.parse('found\n1234\nC:\\Games\\XIV\\game');
    eq(f.state, 'found'); eq(f.at, 1234); eq(f.path, 'C:\\Games\\XIV\\game');
    local m = wel.parse('missing\n99\n');
    eq(m.state, 'missing'); eq(m.path, nil);
    eq(wel.parse('\239\187\191found\r\n5\r\nD:\\XIV\r\n').path, 'D:\\XIV', 'a BOM and CRLF');
    eq(wel.parse('running\n5\nCopying'), nil, 'an import\'s status: not a detect');
    eq(wel.parse(nil), nil);
    eq(wel.parse(''), nil);
end);

test('first load: XIV looked for in the background, then the prompt with where it is', function ()
    reset();
    wel.init(settings(), function () saves = saves + 1; end);
    wel.tick(false);
    eq(#launched, 0, 'not while XIHQ\'s windows are down');
    wel.tick(true);
    eq(wel.state, 'detecting');
    eq(#launched, 1, 'the importer started');
    eq(launched[1]:find('--detect', 1, true) ~= nil, true, 'in detect mode');
    eq(launched[1]:find(wel.detectFile(), 1, true) ~= nil, true, 'told where to say');
    wel.tick(true);
    eq(wel.asking, nil, 'no answer yet: no prompt');
    files[wel.detectFile()] = 'found\n1000\nC:\\Games\\XIV\\game';
    now = 1;
    wel.tick(true);
    eq(wel.asking and wel.asking.found, 'C:\\Games\\XIV\\game', 'asked, with the folder');
    eq(#launched, 1, 'started once');
end);

test('an old detect file from before this load is not the answer; no answer in time: not found', function ()
    reset();
    unix = 5000;
    files[wel.detectFile()] = 'found\n1000\nC:\\Old';
    wel.init(settings());
    wel.tick(true);
    now = 1; wel.tick(true);
    eq(wel.asking, nil, 'the old one ignored');
    now = wel.WAIT + 1; wel.tick(true);
    eq(wel.asking ~= nil, true, 'asked anyway');
    eq(wel.asking.found, nil, 'as not found');
end);

test('"Not now": kept, never asked again (a reload neither)', function ()
    reset();
    wel.init(settings());
    wel.tick(true);
    files[wel.detectFile()] = 'missing\n1000\n'; now = 1;
    wel.tick(true);
    eq(wel.asking ~= nil, true);
    wel.answer(false);
    eq(wel.asking, nil);
    eq(files[wel.marker()] ~= nil, true, 'the marker written');
    eq(importedWith, nil, 'nothing imported');
    wel.init(settings());   -- the next load
    local before = #launched;
    for i = 1, 5 do now = now + 10; wel.tick(true); end
    eq(wel.asking, nil, 'not asked again');
    eq(#launched, before, 'not even looked for');
end);

test('"Import XIV look" runs the import with the XIV folder setting; a theme picked is put on and saved', function ()
    reset();
    local S = settings();
    saves = 0;
    wel.init(S, function () saves = saves + 1; end);
    wel.tick(true);
    files[wel.detectFile()] = 'found\n1000\nC:\\XIV'; now = 1;
    wel.tick(true);
    eq(wel.currentTheme(), 'dark', 'starts on the chosen theme (Dark)');
    eq(wel.chooseTheme('classic'), true);
    eq(S.ui.xiv_theme, 'classic', 'the theme put on');
    eq(saves >= 1, true, 'saved');
    eq(wel.currentTheme(), 'classic');
    wel.answer(true);
    eq(importedWith, 'X:\\XIV', 'the import started, given the XIV folder setting');
end);

test('the themes offered: XIHQ\'s built-ins, more than one', function ()
    local list = wel.themes();
    local themes = require('modules.ui.themes');
    eq(#list, #themes.BUILTIN);
    eq(#list > 1, true, 'a choice to make');
    eq(list[1].id, 'dark');
end);

test('the look imported already: XIHQ was set up, no welcome; /xihq welcome reset brings it back', function ()
    reset();
    imported = true;
    wel.init(settings());
    wel.tick(true);
    eq(wel.state, 'done');
    eq(#launched, 0, 'not looked for');
    eq(files[wel.marker()] ~= nil, true, 'and never again');
    wel.reset();
    files[wel.marker()] = nil;   -- (os.remove can't reach the fake)
    wel.tick(true);
    eq(wel.state, 'detecting', 'after a reset: asked even imported');
end);

test('no importer: the prompt comes at once, for the theme', function ()
    reset();
    files[imp.program()] = nil;
    wel.init(settings());
    wel.tick(true);
    eq(#launched, 0);
    eq(wel.asking ~= nil and wel.asking.found == nil, true);
end);

test('the load\'s prompts one at a time: clash first, then controls, then the welcome', function ()
    package.loaded['modules.ui.prompts'] = nil;
    local p = require('modules.ui.prompts');
    p.settled = true;
    local up = { others = false, unsupported = false, welcome = false };
    for id in pairs(up) do p.asking[id] = function () return up[id]; end end
    eq(p.current(), nil, 'none');
    up.welcome = true;
    eq(p.mayShow('welcome'), true, 'the welcome alone: shown');
    up.unsupported = true;
    eq(p.current(), 'unsupported', 'controls before the welcome');
    eq(p.mayShow('welcome'), false, 'the welcome waits');
    eq(p.ahead('welcome'), true);
    up.others = true;
    eq(p.current(), 'others', 'the clash first (its answer may unload add-ons)');
    eq(p.mayShow('unsupported'), false);
    eq(p.ahead('unsupported'), true, 'controls wait too');
    eq(p.ahead('others'), false, 'nothing before the clash');
    up.others = false;
    eq(p.current(), 'unsupported', 'the clash answered: the next');
    up.unsupported = false;
    eq(p.current(), 'welcome');
    p.asking.unsupported = function () error('broken'); end
    eq(p.current(), 'welcome', 'a broken check doesn\'t hold the rest');
end);

for k, v in pairs(saved) do package.loaded[k] = v; end
_G.AshitaCore = savedCore;
return results;
