-- Tests for lib/wiki (/wiki and the wiki buttons): the wikis and their addresses, names as titles, and the
-- lookup's flow (the page check, BG Wiki's page, the search) with the program, the files and the browser stood in
-- for (no network); the settings' Wiki page.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['lib.wiki'] = nil;
local wiki = require('lib.wiki');
local CLASSIC, BG = wiki.SITES[1], wiki.SITES[2];

-- ---------------------------------------------------------------- wikis and addresses

test('sites: Classic FFXI by default; presets by id; custom with or without {title}', function ()
    eq(wiki.site({}).id, 'classic');
    eq(wiki.site({}).api, 'https://classicffxi.fandom.com/api.php');
    eq(wiki.site({ site = 'bg' }).name, 'BG Wiki');
    eq(wiki.site({ site = 'nope' }).id, 'classic');
    local c = wiki.site({ site = 'custom', custom_url = 'https://w.example/wiki/{title}', custom_api = 'https://w.example/api.php' });
    eq(c.page, 'https://w.example/wiki/{title}'); eq(c.api, 'https://w.example/api.php');
    c = wiki.site({ site = 'custom', custom_url = 'https://w.example/wiki/' });
    eq(c.page, 'https://w.example/wiki/{title}', 'title added');
    eq(c.api, nil, 'no API: no page check');
    eq(wiki.site({ site = 'custom', custom_url = 'https://w.example/', custom_api = 'http://w.example/api.php' }).api, nil, 'https only');
    eq(wiki.site({ site = 'custom', custom_url = '' }).id, 'classic', 'nothing set: the default');
    eq(wiki.site({ site = 'custom', custom_url = 'https://x.example/find?q={search}' }).page, 'https://x.example/find?q={search}');
    eq(wiki.fallbackSite(CLASSIC), BG);
    eq(wiki.fallbackSite(BG), nil, 'BG Wiki has none');
end);

test('addresses: pages, the wiki\'s search with go, and the page check', function ()
    eq(wiki.pageUrl(BG, "Kraken Club"), 'https://www.bg-wiki.com/ffxi/Kraken_Club');
    eq(wiki.pageUrl(CLASSIC, "Garrison/North Gustaberg"), 'https://classicffxi.fandom.com/wiki/Garrison/North_Gustaberg');
    eq(wiki.pageUrl(CLASSIC, "Ru'Lude & Co"), 'https://classicffxi.fandom.com/wiki/Ru%27Lude_%26_Co');
    eq(wiki.searchUrl(BG, 'kraken club'), 'https://www.bg-wiki.com/ffxi/Special:Search?search=kraken%20club&go=Go');
    eq(wiki.searchUrl({ page = 'https://x.example/find?q={search}' }, 'a b'), 'https://x.example/find?q=a%20b');
    eq(wiki.pageUrl({ page = 'https://x.example/find?q={search}' }, 'a b'), 'https://x.example/find?q=a%20b', 'search only');
    local u = wiki.apiExists(CLASSIC, "A Moogle Kupo d'Etat");
    eq(u, "https://classicffxi.fandom.com/api.php?action=query&titles=A%20Moogle%20Kupo%20d%27Etat&redirects=1&format=json&formatversion=2");
    eq(u:find('"', 1, true), nil, 'nothing that breaks the program\'s arguments');
end);

test('the page check\'s answer: the title after redirects, or none', function ()
    eq(wiki.found({ query = { pages = { { title = 'Bastok Mission 2-3', pageid = 5 } } } }), 'Bastok Mission 2-3');
    eq(wiki.found({ query = { pages = { { title = 'Nope', missing = true } } } }), nil);
    eq(wiki.found({ query = { pages = { { title = '<', invalid = true } } } }), nil);
    eq(wiki.found({ error = { code = 'x' } }), nil);
    eq(wiki.found('junk'), nil);
end);

test('titles: names as the game shows them, tidied; a mission\'s rank dropped', function ()
    eq(wiki.title("  A Sentry\226\128\153s   Peril ", 'quest'), "A Sentry's Peril");
    eq(wiki.title('Curses, Foiled Again!', 'quest'), 'Curses, Foiled Again!');
    eq(wiki.title('Escort for Hire (Bastok)', 'quest'), 'Escort for Hire (Bastok)');
    eq(wiki.title('Rank 2-3: The Emissary', 'mission'), 'The Emissary');
    eq(wiki.title('2-3: The Emissary', 'mission'), 'The Emissary');
    eq(wiki.title('__The Rites of Life', 'mission'), 'The Rites of Life', 'a Journal sub-entry');
    eq(wiki.title('Rank 2-3: x', 'quest'), 'Rank 2-3: x', 'only missions');
    eq(wiki.title(nil), '');
end);

-- ---------------------------------------------------------------- the flow

local spawned, procs, files, said, opened, clock;
local OUT = 'C:\\T\\xihq-wiki.json';
local function fresh(s)
    spawned, procs, files, said, opened, clock = {}, {}, {}, {}, {}, 0;
    wiki.job, wiki.pending, wiki.cache, wiki.order = nil, nil, {}, {};
    wiki.now = function () return clock; end
    wiki.say = function (m) said[#said + 1] = m; end
    wiki.decode = function (t) return load('return ' .. t)(); end
    wiki.read = function (p) return files[p]; end
    wiki.remove = function (p) files[p] = nil; end
    wiki.tempFile = function () return OUT; end
    wiki.spawn = function (args)
        spawned[#spawned + 1] = args;
        local h = { n = #spawned };
        procs[h] = 'running';
        return h;
    end
    wiki.poll = function (h) local c = procs[h]; if c == 'running' then return nil; end return c; end
    wiki.kill = function (h) procs[h] = 1; end
    wiki.close = function () end
    wiki.browser = function (url) opened[#opened + 1] = url; return true; end
    wiki.init(s or { site = 'classic' }, nil, nil, function () end);
end
-- the running check finishing with this answer (a Lua table's text stands in for JSON)
local function answer(code, body)
    local h; for k, v in pairs(procs) do if v == 'running' then h = k; end end
    assert(h, 'nothing running');
    files[OUT] = body;
    files[OUT .. '.status'] = code == 0 and 'done\n1\n200' or 'failed\n1\nnet dns';
    procs[h] = code;
    clock = clock + 1;
    wiki.tick();
end
local function page(t) return ("{ query = { pages = { { title = %q, pageid = 1 } } } }"):format(t); end
local function missing(t) return ("{ query = { pages = { { title = %q, missing = true } } } }"):format(t); end

test('lookup: the chosen wiki\'s page, as the check names it (redirects followed); files cleaned up', function ()
    fresh();
    eq(wiki.lookup('The Emissary', 'mission'), true);
    eq(#spawned, 1);
    eq(spawned[1][1], '--status'); eq(spawned[1][2], OUT .. '.status');
    eq(spawned[1][3], '--wiki');
    eq(spawned[1][4], wiki.apiExists(CLASSIC, 'The Emissary'));
    eq(spawned[1][5], OUT);
    eq(#opened, 0, 'not before the answer');
    answer(0, page('The Emissary'));
    eq(opened[1], 'https://classicffxi.fandom.com/wiki/The_Emissary');
    eq(#said, 0, 'nothing said');
    eq(files[OUT], nil); eq(files[OUT .. '.status'], nil);
    fresh({ site = 'bg' });
    wiki.lookup('The Emissary', 'mission');
    answer(0, page('Bastok Mission 2-3'));
    eq(opened[1], 'https://www.bg-wiki.com/ffxi/Bastok_Mission_2-3', 'the redirect\'s target');
    eq(wiki.lookup('  ', 'quest'), false, 'no name: nothing');
end);

test('lookup: not on the chosen wiki: BG Wiki\'s page, said so', function ()
    fresh();
    wiki.lookup("A Moogle Kupo d'Etat", 'mission');
    answer(0, missing("A Moogle Kupo d'Etat"));
    eq(spawned[2][4], wiki.apiExists(BG, "A Moogle Kupo d'Etat"));
    answer(0, page("A Moogle Kupo d'Etat"));
    eq(opened[1], 'https://www.bg-wiki.com/ffxi/A_Moogle_Kupo_d%27Etat');
    eq(said[1], 'Not on the Classic FFXI wiki: opened BG Wiki.');
end);

test('lookup: on neither, the chosen wiki\'s search with go; BG Wiki chosen: no second check', function ()
    fresh();
    wiki.lookup('Ancient Flames Beckon', 'mission');
    answer(0, missing('Ancient Flames Beckon'));
    answer(0, missing('Ancient Flames Beckon'));
    eq(opened[1], 'https://classicffxi.fandom.com/wiki/Special:Search?search=Ancient%20Flames%20Beckon&go=Go');
    eq(#said, 0);
    fresh({ site = 'bg' });
    wiki.lookup('Curses, Foiled Again!', 'quest');
    answer(0, missing('Curses, Foiled Again!'));
    eq(#spawned, 1);
    eq(opened[1], 'https://www.bg-wiki.com/ffxi/Special:Search?search=Curses%2C%20Foiled%20Again%21&go=Go');
end);

test('lookup: no answer (network, timeout, junk, no program): the search, no error', function ()
    fresh();
    wiki.lookup('Thing', 'item');
    answer(1, nil);
    eq(opened[1], wiki.searchUrl(CLASSIC, 'Thing'));
    wiki.lookup('Thing2', 'item');
    clock = clock + wiki.LIMIT + 1; wiki.tick();
    eq(opened[2], wiki.searchUrl(CLASSIC, 'Thing2'), 'took too long');
    eq(wiki.job, nil);
    wiki.lookup('Thing3', 'item');
    answer(0, 'not json (');
    eq(opened[3], wiki.searchUrl(CLASSIC, 'Thing3'));
    wiki.spawn = function () return nil, 'missing'; end
    wiki.lookup('Thing4', 'item');
    eq(opened[4], wiki.searchUrl(CLASSIC, 'Thing4'), 'no program');
    eq(#said, 0);
end);

test('lookup: a custom wiki with no API: its search at once', function ()
    fresh({ site = 'custom', custom_url = 'https://w.example/wiki/{title}' });
    wiki.lookup('Thing', 'item');
    eq(#spawned, 0);
    eq(opened[1], 'https://w.example/wiki/Special:Search?search=Thing&go=Go');
end);

test('one check at a time: a newer ask waits, and the older one opens nothing', function ()
    fresh();
    wiki.lookup('A');
    wiki.lookup('B');
    wiki.lookup('C');
    eq(#spawned, 1, 'one running');
    answer(0, page('A'));
    eq(#opened, 0, 'A was overtaken');
    eq(spawned[2][4], wiki.apiExists(CLASSIC, 'C'), 'only the newest');
    answer(0, page('C'));
    eq(opened[1], wiki.pageUrl(CLASSIC, 'C'));
end);

test('memory: a name checked this session opens at once', function ()
    fresh();
    wiki.lookup('Bastok');
    answer(0, page('Bastok'));
    wiki.lookup('Bastok');
    eq(#spawned, 1);
    eq(opened[2], wiki.pageUrl(CLASSIC, 'Bastok'));
end);

test('/wiki: words look up; alone, the main page; a browser that won\'t open is said', function ()
    fresh({ site = 'bg' });
    eq(wiki.slash('  kraken club '), true);
    eq(spawned[1][4], wiki.apiExists(BG, 'kraken club'));
    answer(0, page('Kraken Club'));
    eq(opened[1], 'https://www.bg-wiki.com/ffxi/Kraken_Club');
    wiki.slash('');
    eq(opened[2], 'https://www.bg-wiki.com/ffxi/Main_Page');
    fresh();
    wiki.slash();
    eq(opened[1], 'https://classicffxi.fandom.com/wiki/Classic_FFXI_community');
    wiki.browser = function () return false; end
    wiki.slash('');
    eq(said[1], "Couldn't open the browser.");
end);

test('/wiki <t> and the other target tokens: the name looked up; a player or no target is said', function ()
    -- the game's memory stood in for: 0x10 a goblin (claimed by the party), 0x11 its sub-target, 0x420 you, 0x421 a
    -- party member, 0x430 an alliance member, 0x700 your pet
    local NAMES = { [0x10] = 'Goblin Smithy', [0x11] = 'Moogle', [0x20] = 'Bat', [0x420] = 'Natghast', [0x421] = 'Petpal',
                    [0x430] = 'Ally', [0x700] = 'FunguarFamiliar' };
    local st = { target = { [0] = 0x10, [1] = 0 }, sub = 0 };
    local party = { [0] = { idx = 0x420, id = 1001 }, [1] = { idx = 0x421, id = 1002 }, [7] = { idx = 0x430, id = 1003 } };
    local ent = {
        GetName = function (_, i) return NAMES[i] or ''; end,
        GetClaimStatus = function (_, i) return (i == 0x10 and 1002) or (i == 0x20 and 9999) or 0; end,
        GetHPPercent = function () return 50; end, GetDistance = function (_, i) return i; end,
        GetPetTargetIndex = function (_, i) return i == 0x420 and 0x700 or 0; end,
    };
    local mm = {
        GetTarget = function () return {
            GetIsSubTargetActive = function () return st.sub; end,
            GetTargetIndex = function (_, k) return st.target[k] or 0; end }; end,
        GetParty = function () return {
            GetMemberIsActive = function (_, n) return party[n] and 1 or 0; end,
            GetMemberServerId = function (_, n) return party[n] and party[n].id or 0; end,
            GetMemberTargetIndex = function (_, n) return party[n] and party[n].idx or 0; end }; end,
        GetEntity = function () return ent; end,
    };
    local realMm = wiki.mm;
    wiki.mm = function () return mm; end
    eq(wiki.expand('<t>'), 'Goblin Smithy');
    eq(wiki.expand('<T> drops'), 'Goblin Smithy drops', 'any case, inside other words');
    eq(wiki.expand('<bt>'), 'Goblin Smithy', "the party's claim (not the bat someone else has)");
    eq(wiki.expand('<pet>'), 'FunguarFamiliar');
    local n, why = wiki.expand('<st>');
    eq(n, nil); eq(why, 'Wiki: no target.', 'no sub-target up');
    st.sub, st.target = 1, { [0] = 0x11, [1] = 0x10 };   -- sub-targeting: the main target in the second slot
    eq(wiki.expand('<st>'), 'Moogle'); eq(wiki.expand('<stnpc>'), 'Moogle');
    eq(wiki.expand('<t>'), 'Goblin Smithy', 'the main target while sub-targeting');
    n, why = wiki.expand('<me>');
    eq(why, 'Wiki: Natghast is a player.');
    n, why = wiki.expand('<p1>');
    eq(why, 'Wiki: Petpal is a player.');
    n, why = wiki.expand('<a11>');
    eq(why, 'Wiki: Ally is a player.', 'the alliance');
    n, why = wiki.expand('<p3>');
    eq(why, 'Wiki: no target.', 'nobody in that slot');
    n, why = wiki.expand('<lastst>');
    eq(why, 'Wiki: no target.', 'not in memory');
    eq(wiki.expand('Goblin Smithy'), 'Goblin Smithy', 'a name the game already put in');
    eq(wiki.expand('<b>old</b>'), '<b>old</b>', 'other angle brackets left as typed');
    -- through /wiki
    fresh({ site = 'bg' });
    st.sub, st.target = 0, { [0] = 0x10 };
    eq(wiki.slash('<t>'), true);
    eq(spawned[1][4], wiki.apiExists(BG, 'Goblin Smithy'), "the mob's page asked for");
    st.target = { [0] = 0 };
    eq(wiki.slash('<t>'), false);
    eq(said[1], 'Wiki: no target.');
    st.target = { [0] = 0x421 };
    eq(wiki.slash('<t>'), false);
    eq(said[2], 'Wiki: Petpal is a player.');
    wiki.mm = realMm;
end);

test('menu entry: Wiki, which looks the name up; an error is said, not thrown', function ()
    fresh();
    local e = wiki.menuItem('Kraken Club', 'item');
    eq(e[1], 'Wiki');
    e[2]();
    eq(spawned[1][4], wiki.apiExists(CLASSIC, 'Kraken Club'));
    local old = wiki.lookup;
    wiki.lookup = function () error('boom'); end
    wiki.menuItem('x', 'item')[2]();
    eq(said[1]:find('^Wiki: ') ~= nil, true);
    wiki.lookup = old;
end);

test('/xihq wiki: the site switch', function ()
    local s = { site = 'classic' };
    fresh(s);
    local saved = 0;
    wiki.init(s, nil, nil, function () saved = saved + 1; end);
    wiki.command({ '/xihq', 'wiki', 'site', 'bg' });
    eq(s.site, 'bg'); eq(saved, 1);
    eq(said[#said], 'Wiki: BG Wiki.');
    wiki.command({ '/xihq', 'wiki', 'site', 'nope' });
    eq(s.site, 'bg');
    eq(said[#said], 'Wikis: auto, classic, bg, ffxiclopedia, horizon, custom.');
    wiki.command({ '/xihq', 'wiki' });
    eq(said[#said]:find('^Wiki: BG Wiki%. Usage') ~= nil, true);
end);

test("auto: the server's wiki until one is chosen; the old default classic counts as auto", function ()
    local W = require('lib.xifoworld');
    local SP = require('lib.serverprofile');
    local line = W.commandLine;
    local function on(cmd)
        W.commandLine = function () return cmd; end
        W.reset(); SP.world = function () return W.identity(); end; SP.reset();
    end
    on(nil);
    eq(SP.active().name, 'retail');
    eq(wiki.site({ site = 'auto' }).id, 'bg', 'retail: BG Wiki');
    eq(wiki.site({}).id, 'bg', 'never set');
    eq(wiki.site({ site = 'classic' }).id, 'bg', 'a saved classic, the old default');
    eq(wiki.site({ site = 'classic', chosen = true }).id, 'classic', 'chosen: it stays');
    eq(wiki.site({ site = 'ffxiclopedia' }).id, 'ffxiclopedia', 'any other saved wiki stays');
    eq(wiki.label({ site = 'auto' }), 'Auto: BG Wiki');
    eq(wiki.label({ site = 'classic', chosen = true }), 'Classic FFXI wiki');
    SP.pick('horizon');
    eq(wiki.site({ site = 'auto' }).id, 'horizon', 'HorizonXI');
    SP.pick('auto');
    on('pol.exe --server 10.1.2.3');
    eq(wiki.site({ site = 'auto' }).id, 'classic', 'a private server');
    on('pol.exe --server 127.0.0.1');
    eq(wiki.site({ site = 'auto' }).id, 'classic', 'XI: Forever Offline');
    local s = { site = 'classic' };
    fresh(s);
    wiki.init(s, nil, nil, function () end);
    wiki.command({ '/xihq', 'wiki', 'site', 'classic' });
    eq(s.chosen, true);
    eq(said[#said], 'Wiki: Classic FFXI wiki.');
    wiki.command({ '/xihq', 'wiki', 'site', 'auto' });
    eq(s.site, 'auto'); eq(s.chosen, nil);
    eq(said[#said], 'Wiki: Auto: Classic FFXI wiki.');
    W.commandLine = line;
    on('pol.exe --server 127.0.0.1');
end);

-- ---------------------------------------------------------------- the settings page, drawn with stand-ins

setmetatable(_G, { __index = function (_, k) if type(k) == 'string' and k:match('^ImGui') then return 1; end end });
local frame = { pushed = 0, inputs = {} };
package.loaded['imgui'] = setmetatable({
    IsItemDeactivatedAfterEdit = function () return frame.edited == true; end,
    PushItemWidth = function () frame.pushed = frame.pushed + 1; end,
    PopItemWidth = function () frame.pushed = frame.pushed - 1; end,
    PushStyleColor = function () frame.pushed = frame.pushed + 1; end,
    PopStyleColor = function (n) frame.pushed = frame.pushed - (n or 1); end,
    InputTextWithHint = function (id, _, buf) frame.inputs[id] = buf; return false; end,
}, { __index = function () return function () return false; end; end });
package.loaded['modules.ui.theme'] = { s = 1, u32 = function () return 0; end, C = {} };

test('settings page: the wiki chosen and the custom addresses; no reader switch', function ()
    package.loaded['modules.ui.wikipage'] = nil;
    local pg = require('modules.ui.wikipage');
    local s = { site = 'custom', custom_url = '', custom_api = '' };
    local saves, menu, toggles = 0, nil, 0;
    local rows = {
        heading = function () end, note = function () end, action = function () end,
        toggle = function () toggles = toggles + 1; end,
        label = function () return 0; end,
        choice = function (_, _, _, _, current, opts) menu = { current = current, opts = opts }; end,
        save = function () saves = saves + 1; end,
    };
    local ctx = { x = 0, y = 0, w = 500, cx = 260, cw = 240 };
    pg.draw(ctx, rows, s);
    eq(menu.current, 'Custom');
    eq(#menu.opts, #wiki.SITES + 2);
    eq(menu.opts[1][1], 'Auto: Classic FFXI wiki', 'XI: Forever Offline: the Classic wiki');
    eq(toggles, 0, 'no in-game reader to switch to');
    frame.inputs['##xc_wiki_url'][1] = 'https://w.example/wiki/{title}';
    frame.edited = true; pg.draw(ctx, rows, s); frame.edited = false;
    eq(s.custom_url, 'https://w.example/wiki/{title}');
    eq(saves >= 1, true);
    menu.opts[3][2]();
    eq(s.site, 'bg'); eq(s.chosen, true);
    pg.draw(ctx, rows, s);
    eq(menu.current, 'BG Wiki');
    menu.opts[1][2]();
    eq(s.site, 'auto'); eq(s.chosen, nil);
    pg.draw(ctx, rows, s);
    eq(menu.current, 'Auto: Classic FFXI wiki');
    eq(frame.pushed, 0);
end);

return results;
