-- Tests for lib/wiki (/wiki): the wikis and their addresses, which links stay in the window, HTML turned into
-- blocks (hand-written HTML in the shapes the wikis use; no wiki's pages are kept here), and /wiki's flow with
-- the program, the files and the browser stood in for (no network).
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
local CLASSIC, BG, HORIZON = wiki.SITES[1], wiki.SITES[2], wiki.SITES[4];

local function plain(b)
    if b.kind == 'row' then
        local t = {};
        for _, c in ipairs(b.cells) do t[#t + 1] = (c.th and '*' or '') .. wiki.plain(c.spans); end
        return 'row:' .. table.concat(t, '|');
    end
    return b.kind .. ':' .. wiki.plain(b.spans);
end
local function dump(blocks)
    local t = {};
    for _, b in ipairs(blocks) do t[#t + 1] = plain(b); end
    return table.concat(t, '\n');
end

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
    eq(c.api, nil, 'no API: browser only');
    eq(wiki.site({ site = 'custom', custom_url = 'https://w.example/', custom_api = 'http://w.example/api.php' }).api, nil, 'https only');
    eq(wiki.site({ site = 'custom', custom_url = '' }).id, 'classic', 'nothing set: the default');
end);

test('addresses: pages, the wiki\'s search, and the API', function ()
    eq(wiki.pageUrl(BG, "Kraken Club"), 'https://www.bg-wiki.com/ffxi/Kraken_Club');
    eq(wiki.pageUrl(CLASSIC, "Garrison/North Gustaberg"), 'https://classicffxi.fandom.com/wiki/Garrison/North_Gustaberg');
    eq(wiki.pageUrl(CLASSIC, "Ru'Lude & Co"), 'https://classicffxi.fandom.com/wiki/Ru%27Lude_%26_Co');
    eq(wiki.searchUrl(BG, 'kraken club'), 'https://www.bg-wiki.com/ffxi/Special:Search?search=kraken%20club&go=Go');
    eq(wiki.searchUrl({ page = 'https://x.example/find?q={search}' }, 'a b'), 'https://x.example/find?q=a%20b');
    eq(wiki.apiSearch(BG, 'kraken & club'),
        'https://www.bg-wiki.com/api.php?action=query&list=search&srsearch=kraken%20%26%20club&srlimit=20&srprop=&format=json&formatversion=2');
    local u = wiki.apiPage(CLASSIC, 'South Gustaberg');
    eq(u:find('action=parse&page=South%20Gustaberg&prop=text&redirects=1&format=json&formatversion=2', 1, true) ~= nil, true);
    eq(u:find('"', 1, true), nil, 'nothing that breaks the program\'s arguments');
end);

test('links: this wiki\'s pages stay in the window; files, specials, red links, anchors and other sites don\'t', function ()
    eq(wiki.linkTarget(CLASSIC, '/wiki/Bastok', 'Bastok'), 'Bastok');
    eq(wiki.linkTarget(CLASSIC, '/wiki/Quadav', 'Quadav', 'mw-redirect'), 'Quadav', 'a redirect is fine');
    eq(wiki.linkTarget(CLASSIC, '/wiki/North_Gustaberg'), 'North Gustaberg', 'from the address');
    eq(wiki.linkTarget(CLASSIC, '/wiki/Ru%27Lude_Gardens'), "Ru'Lude Gardens");
    eq(wiki.linkTarget(CLASSIC, '/wiki/Bastok#History', 'Bastok'), 'Bastok');
    eq(wiki.linkTarget(BG, '/ffxi/Warrior', 'Warrior'), 'Warrior');
    eq(wiki.linkTarget(BG, '/wiki/Warrior'), nil, 'not where BG Wiki keeps pages');
    eq(wiki.linkTarget(BG, 'https://www.bg-wiki.com/ffxi/Monk'), 'Monk', 'its own host, written out');
    eq(wiki.linkTarget(HORIZON, '/Main_Page'), 'Main Page', 'pages at the root');
    eq(wiki.linkTarget(CLASSIC, '/wiki/File:South_Gustaberg.jpg'), nil);
    eq(wiki.linkTarget(BG, '/ffxi/Special:WhatLinksHere/Kraken_Club'), nil);
    eq(wiki.linkTarget(CLASSIC, '/wiki/Category:Zones'), nil);
    eq(wiki.linkTarget(CLASSIC, '/wiki/Nope?action=edit&redlink=1', 'Nope (page does not exist)', 'new'), nil);
    eq(wiki.linkTarget(CLASSIC, '#Weather'), nil);
    eq(wiki.linkTarget(CLASSIC, 'https://static.wikia.nocookie.net/x.png'), nil);
    eq(wiki.linkTarget(CLASSIC, 'https://www.bg-wiki.com/ffxi/Monk'), nil, 'another wiki');
    eq(wiki.linkTarget(CLASSIC, '/wiki/A', 'A &amp; B'), 'A & B');
end);

test('entities', function ()
    eq(wiki.unentity([[a&amp;b &lt;c&gt; &quot;d&quot; &#39;e&#39; &#x41;&#66; &#160;x &nbsp;y]]), [[a&b <c> "d" 'e' AB  x  y]]);
    eq(wiki.unentity('&bogus; &#9733;'), '&bogus; ★');
end);

-- ---------------------------------------------------------------- HTML to blocks

test('blocks: headings, paragraphs with links, lists; scripts, images, edit links and footnote marks dropped', function ()
    local html = [[<div class="mw-parser-output"><p>Spreading south of <a href="/wiki/Bastok" title="Bastok">Bastok</a>
        is rock.<sup class="reference"><a href="#cite-1">[1]</a></sup></p>
        <script>alert(1)</script><style>p{}</style>
        <figure class="thumb"><img src="x.png"/><figcaption>A map</figcaption></figure>
        <h2><span class="mw-headline" id="Areas">Connecting Areas</span><span class="mw-editsection">[edit]</span></h2>
        <ul><li><a href="/wiki/Bastok_Markets" title="Bastok Markets">Bastok Markets</a>: J-7</li>
        <li>Deeper<ul><li>nested</li></ul></li></ul>
        <p>One<br/>Two</p><!-- a comment <b>not</b> text --></div>]];
    local b = wiki.toBlocks(html, CLASSIC);
    eq(dump(b), table.concat({
        'p:Spreading south of Bastok is rock.',
        'h:Connecting Areas',
        'li:Bastok Markets: J-7',
        'li:Deeper',
        'li:nested',
        'p:One', 'p:Two' }, '\n'));
    eq(b[1].spans[2].link, 'Bastok');
    eq(b[1].spans[2].text, 'Bastok');
    eq(b[2].level, 2);
    eq(b[3].spans[1].link, 'Bastok Markets');
    eq(b[5].depth, 2, 'a nested list is deeper');
end);

test('blocks: a table is rows of cells, header cells marked; empty cells dropped', function ()
    local html = [[<table class="wikitable"><tbody><tr><th>Item</th><th>Abundance</th></tr>
        <tr><td><a href="/wiki/Bone_Chip" title="Bone Chip">Bone Chip</a></td><td>Very Common</td></tr>
        <tr><td>Pebble</td><td></td></tr></tbody></table>]];
    local b = wiki.toBlocks(html, CLASSIC);
    eq(dump(b), 'row:*Item|*Abundance\nrow:Bone Chip|Very Common\nrow:Pebble');
    eq(b[2].cells[1].spans[1].link, 'Bone Chip');
end);

test('blocks: a list in a cell stays in the cell, joined', function ()
    local b = wiki.toBlocks('<table><tr><td>Drops</td><td><ul><li>Pebble</li><li>Bone Chip</li></ul></td></tr></table>', CLASSIC);
    eq(dump(b), 'row:Drops|Pebble; Bone Chip');
end);

test('blocks: an old wiki\'s layout table: headings and paragraphs in a cell come out as their own', function ()
    local html = [[<table><tr><td><b>Contents:</b><table><tr><td>Map</td></tr></table>
        <p>Intro text with <a href="/wiki/Hume" title="Hume">Humes</a>.</p>
        <h2>Connecting Areas</h2><dl><dd>Bastok Mines: L-8</dd></dl>
        </td><td>right</td></tr></table><h2>After</h2>]];
    eq(dump(wiki.toBlocks(html, CLASSIC)), table.concat({
        'row:Contents:', 'row:Map', 'p:Intro text with Humes.', 'h:Connecting Areas', 'li:Bastok Mines: L-8',
        'row:right', 'h:After' }, '\n'));
end);

test('blocks: a Fandom infobox (aside) is rows of label and value', function ()
    local html = [[<aside class="portable-infobox pi-theme-item"><h2 class="pi-item pi-title">Kraken Club</h2>
        <figure class="pi-item pi-image"><img src="k.png"/></figure>
        <section class="pi-item pi-group"><h2 class="pi-item pi-header">Stats</h2>
        <div class="pi-item pi-data"><h3 class="pi-data-label">Level</h3><div class="pi-data-value">63</div></div>
        <div class="pi-item pi-data"><h3 class="pi-data-label">Jobs</h3><div class="pi-data-value"><a href="/wiki/WAR" title="WAR">WAR</a> / MNK</div></div>
        </section></aside><p>Body.</p>]];
    eq(dump(wiki.toBlocks(html, CLASSIC)), table.concat({
        'h:Kraken Club', 'h:Stats', 'row:*Level|63', 'row:*Jobs|WAR / MNK', 'p:Body.' }, '\n'));
end);

test('blocks: navboxes and the contents box go; a toccolours infobox stays', function ()
    local html = [[<table class="navbox"><tr><td>Every zone ever</td></tr></table>
        <div id="toc" class="toc"><ul><li>1 Areas</li></ul></div>
        <table class="toccolours"><tr><th>Type:</th><td>Weapon</td></tr></table>]];
    eq(dump(wiki.toBlocks(html, BG)), 'row:*Type:|Weapon');
end);

test('blocks: unclosed and stray tags don\'t lose text', function ()
    local b = wiki.toBlocks('<p>one <b>two</p><p>three</i> four<div>five', CLASSIC);
    eq(dump(b), 'p:one two\np:three four\np:five');
    eq(#wiki.toBlocks('', CLASSIC), 0);
    eq(#wiki.toBlocks('<<<>>> < p', CLASSIC) >= 0, true, 'no error');
end);

test('blocks: a huge page stops at the block limit', function ()
    local old = wiki.MAXBLOCKS;
    wiki.MAXBLOCKS = 10;
    local b = wiki.toBlocks(('<p>x</p>'):rep(50), CLASSIC);
    eq(#b, 10);
    wiki.MAXBLOCKS = old;
end);

test('results and going straight to a page', function ()
    local titles = wiki.results({ query = { search = { { title = 'South Gustaberg' }, { title = 'North Gustaberg' } } } });
    eq(#titles, 2);
    eq(wiki.goTo('south   gustaberg', titles), 'South Gustaberg', 'any case and spacing');
    eq(wiki.goTo('South_Gustaberg', titles), 'South Gustaberg');
    eq(wiki.goTo('gustaberg', titles), nil, 'two: a choice');
    eq(wiki.goTo('xyz', { 'Only One' }), 'Only One', 'only one: straight there');
    eq(#wiki.results({ error = { code = 'x' } }), 0);
end);

-- ---------------------------------------------------------------- the flow

local spawned, procs, files, said, opened, clock, windowShown, readerOk, decodeCalls;
local OUT = 'C:\\T\\xihq-wiki.json';
local function fresh(s)
    spawned, procs, files, said, opened, clock, windowShown, readerOk, decodeCalls = {}, {}, {}, {}, {}, 0, 0, true, 0;
    wiki.job, wiki.pending, wiki.cache, wiki.order, wiki.view, wiki.history = nil, nil, {}, {}, nil, {};
    wiki.now = function () return clock; end
    wiki.say = function (m) said[#said + 1] = m; end
    wiki.decode = function (t) decodeCalls = decodeCalls + 1; return load('return ' .. t)(); end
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
    wiki.showWindow = function () windowShown = windowShown + 1; end
    local saved = 0;
    wiki.init(s or { site = 'classic' }, nil, function () return readerOk; end, function () saved = saved + 1; end);
    package.loaded['lib.update'] = { parseStatus = function (text)
        if not text then return nil; end
        local st, msg = text:match('^(%a+)\n%d*\n?(.*)$');
        return st and { state = st, message = msg } or nil;
    end };
end
-- the running fetch finishing with this answer (a Lua table's text stands in for JSON)
local function answer(code, body, status)
    local h; for k, v in pairs(procs) do if v == 'running' then h = k; end end
    assert(h, 'nothing running');
    files[OUT] = body;
    files[OUT .. '.status'] = status or (code == 0 and 'done\n1\n200' or 'failed\n1\nnet dns');
    procs[h] = code;
    clock = clock + 1;
    wiki.tick();
end
local SEARCH2 = "{ query = { search = { { title = 'South Gustaberg' }, { title = 'North Gustaberg' } } } }";
local PAGE = "{ parse = { title = 'South Gustaberg', text = '<p>Rocky. <a href=\"/wiki/Bastok\" title=\"Bastok\">Bastok</a></p>' } }";

test('/wiki words: one search, straight to the page that matches, then the page; files cleaned up', function ()
    fresh();
    eq(wiki.slash('  south gustaberg '), true);
    eq(windowShown, 1);
    eq(#spawned, 1);
    eq(spawned[1][3], '--wiki');
    eq(spawned[1][4], wiki.apiSearch(CLASSIC, 'south gustaberg'));
    eq(spawned[1][5], OUT);
    eq(wiki.view.kind, 'loading');
    answer(0, SEARCH2);
    eq(#spawned, 2, 'then the page');
    eq(spawned[2][4], wiki.apiPage(CLASSIC, 'South Gustaberg'));
    answer(0, PAGE);
    eq(wiki.view.kind, 'page');
    eq(wiki.view.title, 'South Gustaberg');
    eq(wiki.view.blocks[1].spans[2].link, 'Bastok');
    eq(files[OUT], nil, 'the page file is deleted once read');
    eq(files[OUT .. '.status'], nil);
    eq(wiki.currentUrl(), 'https://classicffxi.fandom.com/wiki/South_Gustaberg');
end);

test('/wiki words with several matches: a list; a click opens one; Back returns to the list', function ()
    fresh();
    wiki.slash('gustaberg');
    answer(0, SEARCH2);
    eq(wiki.view.kind, 'results');
    eq(#wiki.view.titles, 2);
    eq(#spawned, 1, 'nothing more fetched');
    wiki.open('North Gustaberg');
    answer(0, "{ parse = { title = 'North Gustaberg', text = '<p>North.</p>' } }");
    eq(wiki.view.title, 'North Gustaberg');
    eq(wiki.back(), true);
    eq(wiki.view.kind, 'results');
end);

test('/wiki alone: the wiki\'s main page', function ()
    fresh();
    wiki.slash('');
    eq(spawned[1][4], wiki.apiPage(CLASSIC, 'Classic FFXI community'));
end);

test('one request at a time: a newer one waits, and replaces any other waiting', function ()
    fresh();
    wiki.open('A');
    wiki.open('B');
    wiki.open('C');
    eq(#spawned, 1, 'one running');
    answer(0, "{ parse = { title = 'A', text = '<p>a</p>' } }");
    eq(#spawned, 2);
    eq(spawned[2][4], wiki.apiPage(CLASSIC, 'C'), 'only the newest');
    answer(0, "{ parse = { title = 'C', text = '<p>c</p>' } }");
    eq(wiki.view.title, 'C');
end);

test('cache: a page seen this session isn\'t fetched again; the oldest are let go', function ()
    fresh();
    wiki.open('A');
    answer(0, "{ parse = { title = 'A', text = '<p>a</p>' } }");
    wiki.open('B');
    answer(0, "{ parse = { title = 'B', text = '<p>b</p>' } }");
    wiki.open('A');
    eq(#spawned, 2, 'from memory');
    eq(wiki.view.title, 'A');
    local old = wiki.CACHE;
    wiki.CACHE = 1;
    wiki.open('C');
    answer(0, "{ parse = { title = 'C', text = '<p>c</p>' } }");
    eq(#wiki.order, 1);
    wiki.open('A');
    eq(#spawned, 4, 'let go, fetched again');
    wiki.CACHE = old;
end);

test('failures: no network, an HTTP error, a timeout, an unreadable answer, no such page', function ()
    fresh();
    wiki.open('A');
    answer(1, nil, 'failed\n1\nnet dns error');
    eq(wiki.view.kind, 'error'); eq(wiki.view.text, "Couldn't reach the wiki.");
    wiki.open('A');
    answer(1, nil, 'failed\n1\nhttp 503');
    eq(wiki.view.text, 'The wiki answered 503.');
    wiki.open('A');
    clock = clock + wiki.LIMIT + 1; wiki.tick();
    eq(wiki.view.text, 'The wiki took too long.');
    eq(wiki.job, nil);
    wiki.open('A');
    answer(0, 'not json (');
    eq(wiki.view.text, "The wiki's answer could not be read.");
    wiki.open('Nope');
    answer(0, "{ error = { code = 'missingtitle' } }");
    eq(wiki.view.text, 'No page named "Nope".');
    eq(#said, 0, 'in the window, not the chat');
end);

test('browser: the setting, a wiki with no API, and XIHQ\'s windows off all open the browser', function ()
    fresh({ site = 'bg', browser = true });
    wiki.slash('kraken club');
    eq(opened[1], 'https://www.bg-wiki.com/ffxi/Special:Search?search=kraken%20club&go=Go');
    eq(#spawned, 0); eq(windowShown, 0); eq(#said, 0);
    wiki.slash('');
    eq(opened[2], 'https://www.bg-wiki.com/ffxi/Main_Page');
    fresh({ site = 'custom', custom_url = 'https://w.example/wiki/{title}' });
    wiki.slash('thing');
    eq(opened[1], 'https://w.example/wiki/Special:Search?search=thing&go=Go');
    eq(said[1], 'Custom wiki has no API address set: opening it in the browser.');
    fresh();
    readerOk = false;
    wiki.slash('thing');
    eq(#opened, 1); eq(#spawned, 0);
    fresh();
    wiki.browser = function () return false; end
    wiki.toBrowser('https://x');
    eq(said[1], "Couldn't open the browser.");
end);

-- ---------------------------------------------------------------- wiki buttons (lookup)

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

test('lookup: the page of that name in the window, no search first', function ()
    fresh();
    eq(wiki.lookup('The Emissary', 'mission'), true);
    eq(windowShown, 1);
    eq(#spawned, 1);
    eq(spawned[1][4], wiki.apiPage(CLASSIC, 'The Emissary'));
    answer(0, "{ parse = { title = 'The Emissary', text = '<p>Bastok 2-3.</p>' } }");
    eq(wiki.view.kind, 'page');
    eq(wiki.view.title, 'The Emissary');
    eq(wiki.lookup('  ', 'quest'), false, 'no name: nothing');
end);

test('lookup: not on the chosen wiki: BG Wiki\'s page of that name, marked so', function ()
    fresh();
    wiki.lookup("A Moogle Kupo d'Etat", 'mission');
    answer(0, "{ error = { code = 'missingtitle' } }");
    eq(#spawned, 2);
    eq(spawned[2][4], wiki.apiPage(BG, "A Moogle Kupo d'Etat"), 'the fullest wiki next, not a search');
    answer(0, "{ parse = { title = \"A Moogle Kupo d'Etat\", text = '<p>AMK.</p>' } }");
    eq(wiki.view.kind, 'page');
    eq(wiki.view.site.id, 'bg', 'its links stay on BG Wiki');
    eq(wiki.view.note, 'Not on the Classic FFXI wiki: from BG Wiki.');
    eq(#wiki.history, 0);
end);

test('lookup: on neither, the chosen wiki\'s search, which goes to the match; several, the list', function ()
    fresh();
    wiki.lookup('Ancient Flames Beckon', 'mission');
    answer(0, "{ error = { code = 'missingtitle' } }");
    answer(0, "{ error = { code = 'missingtitle' } }");
    eq(#spawned, 3, 'then the search');
    eq(spawned[3][4], wiki.apiSearch(CLASSIC, 'Ancient Flames Beckon'));
    answer(0, "{ query = { search = { { title = 'Promathia Mission 1-1' } } } }");
    eq(spawned[4][4], wiki.apiPage(CLASSIC, 'Promathia Mission 1-1'), 'the only result');
    answer(0, "{ parse = { title = 'Promathia Mission 1-1', text = '<p>CoP.</p>' } }");
    eq(wiki.view.title, 'Promathia Mission 1-1');
    eq(wiki.view.note, nil);
    eq(#wiki.history, 0, 'nothing in between to go back to');
    fresh();
    wiki.lookup('Gustaberg', 'npc');
    answer(0, "{ error = { code = 'missingtitle' } }");
    answer(0, "{ error = { code = 'missingtitle' } }");
    answer(0, SEARCH2);
    eq(wiki.view.kind, 'results');
    eq(wiki.view.site.id, 'classic');
    eq(#said, 0);
    fresh({ site = 'bg' });
    wiki.lookup('Nope', 'item');
    answer(0, "{ error = { code = 'missingtitle' } }");
    eq(spawned[2][4], wiki.apiSearch(BG, 'Nope'), 'BG Wiki itself: straight to its search');
end);

test('lookup: in the browser, asked first: the page (after redirects), else BG Wiki\'s, else the search', function ()
    fresh({ site = 'classic', browser = true });
    eq(wiki.lookup('The Emissary', 'mission'), true);
    eq(windowShown, 0);
    eq(spawned[1][4], wiki.apiExists(CLASSIC, 'The Emissary'));
    eq(#opened, 0, 'not before the answer');
    answer(0, "{ query = { pages = { { title = 'The Emissary', pageid = 1 } } } }");
    eq(opened[1], 'https://classicffxi.fandom.com/wiki/The_Emissary');
    fresh({ site = 'classic', browser = true });
    wiki.lookup("A Moogle Kupo d'Etat", 'mission');
    answer(0, "{ query = { pages = { { title = \"A Moogle Kupo d'Etat\", missing = true } } } }");
    eq(spawned[2][4], wiki.apiExists(BG, "A Moogle Kupo d'Etat"));
    answer(0, "{ query = { pages = { { title = \"A Moogle Kupo d'Etat\", pageid = 9 } } } }");
    eq(opened[1], 'https://www.bg-wiki.com/ffxi/A_Moogle_Kupo_d%27Etat');
    fresh({ site = 'bg', browser = true });
    wiki.lookup('Curses, Foiled Again!', 'quest');
    answer(0, "{ query = { pages = { { title = 'Curses, Foiled Again!', missing = true } } } }");
    eq(#spawned, 1, 'BG Wiki has no fallback');
    eq(opened[1], 'https://www.bg-wiki.com/ffxi/Special:Search?search=Curses%2C%20Foiled%20Again%21&go=Go');
    fresh({ site = 'classic', browser = true });
    wiki.lookup('Thing', 'item');
    answer(1, nil, 'failed\n1\nnet dns');
    eq(opened[1], wiki.searchUrl(CLASSIC, 'Thing'), 'no answer: the search, no error');
    eq(wiki.view, nil);
    fresh({ site = 'custom', custom_url = 'https://w.example/wiki/{title}' });
    wiki.lookup('Thing', 'item');
    eq(#spawned, 0); eq(opened[1], 'https://w.example/wiki/Special:Search?search=Thing&go=Go', 'no API: the search');
end);

test('menu entry: Wiki, which looks the name up; an error is said, not thrown', function ()
    fresh();
    local e = wiki.menuItem('Kraken Club', 'item');
    eq(e[1], 'Wiki');
    e[2]();
    eq(spawned[1][4], wiki.apiPage(CLASSIC, 'Kraken Club'));
    local old = wiki.lookup;
    wiki.lookup = function () error('boom'); end
    wiki.menuItem('x', 'item')[2]();
    eq(said[1]:find('^Wiki: ') ~= nil, true);
    wiki.lookup = old;
end);

test('/xihq wiki: site and browser switches', function ()
    fresh({ site = 'classic' });
    wiki.command({ '/xihq', 'wiki', 'site', 'bg' });
    eq(wiki.settings.site, 'bg');
    eq(said[1], 'Wiki: BG Wiki.');
    wiki.command({ '/xihq', 'wiki', 'site', 'nope' });
    eq(wiki.settings.site, 'bg');
    eq(said[2]:find('classic, bg, ffxiclopedia, horizon, custom', 1, true) ~= nil, true);
    wiki.command({ '/xihq', 'wiki', 'browser', 'on' });
    eq(wiki.settings.browser, true);
    wiki.command({ '/xihq', 'wiki' });
    eq(said[#said]:find('Usage', 1, true) ~= nil, true);
end);

-- ---------------------------------------------------------------- the window, drawn with stand-ins

setmetatable(_G, { __index = function (_, k) if type(k) == 'string' and k:match('^ImGui') then return 1; end end });
local frame = { mouse = { -1, -1 }, clicked = false, hovered = true, begun = 0, pushed = 0, texts = {}, inputs = {} };
local any = setmetatable({}, { __index = function () return function () end; end });
package.loaded['imgui'] = setmetatable({
    GetMousePos = function () return frame.mouse[1], frame.mouse[2]; end,
    IsWindowHovered = function () return frame.hovered; end,
    IsMouseClicked = function () return frame.clicked; end,
    IsItemClicked = function () return false; end,
    IsItemDeactivatedAfterEdit = function () return frame.edited == true; end,
    GetWindowPos = function () return 0, 0; end,
    GetCursorScreenPos = function () return 10, 100; end,
    GetWindowDrawList = function () return any; end,
    BeginChild = function () frame.begun = frame.begun + 1; return true; end,
    EndChild = function () frame.begun = frame.begun - 1; end,
    PushItemWidth = function () frame.pushed = frame.pushed + 1; end,
    PopItemWidth = function () frame.pushed = frame.pushed - 1; end,
    PushStyleColor = function () frame.pushed = frame.pushed + 1; end,
    PopStyleColor = function (n) frame.pushed = frame.pushed - (n or 1); end,
    InputTextWithHint = function (id, _, buf) frame.inputs[id] = buf; return frame.enter == true; end,
}, { __index = function () return function () return false; end; end });
package.loaded['modules.ui.theme'] = { s = 1, u32 = function () return 0; end,
    C = { title = { 1, 1, 1 }, text = { 0.9, 0.9, 0.9 }, dim = { 0.5, 0.5, 0.5 }, bad = { 1, 0, 0 }, hover = { 0, 0, 0 } } };
local W = {
    measure = function (t, size) return #tostring(t) * 7 * ((size or 14) / 14), 16; end,
    text = function (_, x, y, t) frame.texts[#frame.texts + 1] = { x = x, y = y, text = t }; end,
    button = function (id) return frame.press == id; end,
    hit = function () return 0, 0, false; end,
    headingAt = function (_, _, y) return y + 30; end,
    reach = function () end,
};
W.wrap = function (t) return { t }; end
package.loaded['modules.ui.widgets'] = W;
local win = require('modules.ui.windows.wiki');
local function draw()
    frame.texts = {};
    win.def.draw({ s = 1, x = 0, y = 0, w = 600, h = 700 });
    eq(frame.begun, 0, 'every child ended');
    eq(frame.pushed, 0, 'every push popped');
end
local function shown(text)
    for _, t in ipairs(frame.texts) do if t.text == text then return t; end end
    return nil;
end

test('window: each view draws; a page lays out with its link, and a click on it opens that page', function ()
    fresh();
    draw();
    wiki.view = { kind = 'loading' }; draw();
    eq(shown('Loading...') ~= nil, true);
    wiki.view = { kind = 'error', text = 'No.' }; draw();
    wiki.view = { kind = 'none', terms = 'x' }; draw();
    wiki.view = { kind = 'results', terms = 'g', titles = { 'A', 'B' } }; draw();
    eq(shown('B') ~= nil, true);
    wiki.view = { kind = 'page', title = 'P', site = CLASSIC,
        blocks = wiki.toBlocks('<h2>Head</h2><p>See <a href="/wiki/Bastok" title="Bastok">Bastok</a> now.</p>'
            .. '<ul><li>one</li></ul><table><tr><th>K</th><td>V</td></tr><tr><td>a</td><td>b</td><td>c</td></tr></table>', CLASSIC) };
    draw();
    for _, w in ipairs({ 'Head', 'See', 'Bastok', 'now.', 'one', 'K', 'V', '|' }) do eq(shown(w) ~= nil, true, w); end
    local b = shown('Bastok');
    frame.mouse, frame.clicked = { b.x + 3, b.y + 3 }, true;
    draw();
    frame.mouse, frame.clicked = { -1, -1 }, false;
    eq(#spawned, 1, 'the link fetched');
    eq(spawned[1][4], wiki.apiPage(CLASSIC, 'Bastok'));
    eq(wiki.view.kind, 'loading');
end);

test('window: the search box and Open in browser', function ()
    fresh();
    draw();
    frame.inputs['##wkq'][1] = 'kraken club';
    frame.enter = true; draw(); frame.enter = false;
    eq(spawned[1][4], wiki.apiSearch(CLASSIC, 'kraken club'));
    frame.press = '##wkweb'; draw(); frame.press = nil;
    eq(opened[1], wiki.searchUrl(CLASSIC, 'kraken club'));
    eq(win.def.titleText(), 'Classic FFXI wiki');
end);

test('settings page: the wiki chosen, the browser switch, the custom addresses', function ()
    local page = require('modules.ui.wikipage');
    local s = { site = 'custom', custom_url = '', custom_api = '' };
    local saves, menu = 0, nil;
    local rows = {
        heading = function () end, note = function () end, toggle = function () end, action = function () end,
        label = function () return 0; end,
        choice = function (_, _, _, _, current, opts) menu = { current = current, opts = opts }; end,
        save = function () saves = saves + 1; end,
    };
    local ctx = { x = 0, y = 0, w = 500, cx = 260, cw = 240 };
    page.draw(ctx, rows, s);
    eq(menu.current, 'Custom');
    eq(#menu.opts, #wiki.SITES + 1);
    frame.inputs['##xc_wiki_url'][1] = 'https://w.example/wiki/{title}';
    frame.edited = true; page.draw(ctx, rows, s); frame.edited = false;
    eq(s.custom_url, 'https://w.example/wiki/{title}');
    eq(saves >= 1, true);
    menu.opts[2][2]();
    eq(s.site, 'bg');
    eq(frame.pushed, 0);
end);

package.loaded['lib.update'] = nil;
return results;
