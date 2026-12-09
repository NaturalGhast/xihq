-- Tests for the Help Guide: the Markdown reader (modules/ui/helpdoc) on the real docs, its links and search,
-- and the window's layout and navigation (modules/ui/windows/help) with stand-ins for ImGui.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end
local function yes(v, what) if not v then error((what or 'expected true'), 2); end end

-- the repository, from the add-on's place on package.path
local addon = package.path:match('^([^;]-)/%?%.lua');
local repo = addon .. '/../../';
local function readFile(p)
    local f = io.open(p, 'rb');
    if not f then return nil; end
    local s = f:read('*a');
    f:close();
    return s;
end

-- the guide reads its pages where the install scripts put them; here, from docs/ and the README
local doc = require('modules.ui.helpdoc');
doc.dir = function () return 'HELP/'; end
doc.read = function (path)
    local file = path:match('^HELP/(.+)$');
    if not file then return nil; end
    if file == 'pages.txt' then return readFile(addon .. '/help/pages.txt'); end
    if file == 'README.md' then return readFile(repo .. 'README.md'); end
    return readFile(repo .. 'docs/' .. file);
end

local function spans(t) return doc.inline(t); end

-- ---------------------------------------------------------------- the page list

test('pages.txt lists player docs that exist, the README first', function ()
    local listed = {};
    for line in readFile(addon .. '/help/pages.txt'):gmatch('[^\r\n]+') do
        local f = line:match('^%s*([^#%s]%S*)%s*$');
        if f then listed[#listed + 1] = f; end
    end
    yes(#listed >= 10, 'at least ten pages');
    eq(listed[1], 'README.md', 'first page');
    local notes = { ['development.md'] = true, ['macros-design.md'] = true, ['pet-hotbar.md'] = true,
                    ['xiv-ui-notes.md'] = true, ['phase2-menus.md'] = true, ['README.md#docs'] = true };
    for _, f in ipairs(listed) do
        yes(not notes[f], f .. ' is a design or development note');
        yes(doc.read('HELP/' .. f), f .. ' is listed but not in docs/');
    end
    eq(#doc.pages(), #listed, 'pages read');
end);

-- ---------------------------------------------------------------- inline

test('inline: code, bold, italics, links, escapes', function ()
    local s = spans('Press **Esc**, then `/xihq guide` or *Help* [here](hotbars.md#pages) \\* done');
    eq(doc.plain(s), 'Press Esc, then /xihq guide or Help here * done', 'plain');
    local bold, code, ital, link;
    for _, sp in ipairs(s) do
        if sp[1] == 'Esc' then bold = sp.b; end
        if sp[1] == '/xihq guide' then code = sp.code; end
        if sp[1] == 'Help' then ital = sp.i; end
        if sp[1] == 'here' then link = sp.href; end
    end
    eq(bold, true, 'bold'); eq(code, true, 'code'); eq(ital, true, 'italics'); eq(link, 'hotbars.md#pages', 'link');
end);

test('inline: a link holding code, and a picture as a link', function ()
    local s = spans('([`/xihq import xiui`](docs/hotbars.md#x)) ![A map](https://example.com/a.png)');
    local found = {};
    for _, sp in ipairs(s) do found[sp[1]] = sp; end
    eq(found['/xihq import xiui'].code, true, 'code in the link');
    eq(found['/xihq import xiui'].href, 'docs/hotbars.md#x', 'its link');
    eq(found['Picture: A map'].href, 'https://example.com/a.png', 'picture');
end);

test('inline: a star in a sum is not italics', function ()
    eq(doc.plain(spans('5 * 3 = 15')), '5 * 3 = 15', 'plain');
end);

-- ---------------------------------------------------------------- blocks

test('blocks: headings and their anchors, duplicates numbered', function ()
    local b = doc.parse('# Title\n\n## What if I\'m using XIUI?\n\ntext\n\n## Tips\n\n## Tips\n');
    eq(b[1].kind, 'h', 'heading'); eq(b[1].anchor, 'title', 'anchor');
    eq(b[2].anchor, 'what-if-im-using-xiui', 'punctuation');
    eq(b[4].anchor, 'tips', 'first'); eq(b[5].anchor, 'tips-1', 'second');
    eq(doc.slug('Can I use XI:HQ on another server?'), 'can-i-use-xihq-on-another-server', 'slug');
end);

test('blocks: lists, nested, numbered, continued and with code', function ()
    local b = doc.parse('- one\n  more\n  - two\n1. first\n2. second\n- **Windows**:\n\n  ```powershell\n  tools\\install.ps1\n  ```\n\n  This copies.\n');
    eq(b[1].kind, 'li'); eq(doc.plain(b[1].spans), 'one more', 'continued');
    eq(b[2].depth, 1, 'nested');
    eq(b[3].num, '1', 'numbered');
    eq(b[5].kind, 'li'); eq(b[6].kind, 'code', 'code under the item');
    eq(b[6].lines[1], 'tools\\install.ps1', 'its line, unindented');
    eq(b[6].depth, 1, 'code depth');
end);

test('blocks: a table, | inside code kept', function ()
    local b = doc.parse('| Command | Does |\n| --- | --- |\n| `/xihq cursor size [n\\|auto]` | Size. |\n| `/xihq` | Settings |\n');
    eq(b[1].kind, 'table');
    eq(#b[1].head, 2, 'columns');
    eq(#b[1].rows, 2, 'rows');
    eq(doc.plain(b[1].rows[1][1]), '/xihq cursor size [n|auto]', 'escaped bar');
end);

test('blocks: HTML pictures become links, comments go', function ()
    local b = doc.parse('<!-- IMG: x\n<p>\n-->\n<p align="center">\n  <img src="https://x/y.png" alt="The map" width="100%"><br>\n  <sub>The caption.</sub>\n</p>\n');
    eq(#b, 2, 'blocks');
    eq(b[1].spans[1].href, 'https://x/y.png', 'picture link');
    eq(doc.plain(b[2].spans), 'The caption.', 'caption'); eq(b[2].dim, true, 'dim');
end);

test('blocks: a web-only part (Ko-fi) is left out, the README\'s too', function ()
    local b = doc.parse('# T\n\n<!-- web-only -->\n## Support\n\nKo-fi.\n<!-- /web-only -->\n\nAfter.\n');
    eq(#b, 2, 'blocks'); eq(doc.plain(b[2].spans), 'After.', 'after');
    local readme = readFile(repo .. 'README.md');
    yes(readme:find('ko-fi', 1, true), 'the README has Ko-fi');
    for _, blk in ipairs(doc.parse(readme)) do
        for _, sp in ipairs(blk.spans or {}) do
            yes(not tostring(sp.href or ''):find('ko-fi', 1, true), 'no Ko-fi link in the guide');
        end
    end
end);

-- ---------------------------------------------------------------- the real docs

local ROUTES = 0;
test('every page parses, and every link inside the guide lands on a page and heading', function ()
    local bad = {};
    for _, p in ipairs(doc.pages()) do
        local page = doc.load(p.file);
        yes(page and #page.blocks > 5, p.file .. ' has blocks');
        local function check(sps)
            for _, sp in ipairs(sps or {}) do
                if sp.href then
                    local r = doc.resolve(sp.href, p.file);
                    if r.page then
                        ROUTES = ROUTES + 1;
                        local to = doc.load(r.page);
                        if not to then bad[#bad + 1] = p.file .. ': ' .. sp.href;
                        elseif r.anchor and not to.anchors[r.anchor] then bad[#bad + 1] = p.file .. ': ' .. sp.href .. ' (no such heading)'; end
                    else
                        yes(r.url and r.url:match('^%a+:'), p.file .. ': ' .. sp.href .. ' goes nowhere');
                    end
                end
            end
        end
        for _, b in ipairs(page.blocks) do
            if b.spans then check(b.spans); end
            if b.kind == 'table' then
                for _, c in ipairs(b.head) do check(c); end
                for _, r in ipairs(b.rows) do for _, c in ipairs(r) do check(c); end end
            end
        end
    end
    yes(#bad == 0, 'broken: ' .. table.concat(bad, '; '));
    yes(ROUTES > 30, 'links between pages: ' .. ROUTES);
end);

test('links: pages in the guide stay in it, the rest go to GitHub', function ()
    local r = doc.resolve('docs/hotbars.md#pet-bars', 'README.md');
    eq(r.page, 'hotbars.md'); eq(r.anchor, 'pet-bars');
    r = doc.resolve('../README.md', 'faq.md');
    eq(r.page, 'README.md', 'the README from docs/');
    r = doc.resolve('#tips', 'faq.md');
    eq(r.page, 'faq.md'); eq(r.anchor, 'tips');
    r = doc.resolve('development.md', 'faq.md');
    eq(r.url, doc.REPO .. 'docs/development.md', 'a page not in the guide');
    r = doc.resolve('https://github.com/NaturalGhast/xihq/issues', 'faq.md');
    eq(r.url, 'https://github.com/NaturalGhast/xihq/issues', 'a web address');
end);

test('search: all words, across pages, with where it was found', function ()
    local found = doc.search('treasure pool');
    yes(#found > 0, 'found');
    local f = found[1];
    yes(f.file and f.block and f.snippet ~= '', 'a result');
    yes(f.snippet:lower():find('treasure', 1, true), 'snippet holds the word');
    eq(#doc.search('zzqqxx nothing'), 0, 'nothing');
    eq(#doc.search('   '), 0, 'blank');
end);

-- ---------------------------------------------------------------- the window

local function stub(name, t) package.loaded[name] = t; return t; end
local colour = { 1, 1, 1, 1 };
stub('imgui', {});
stub('modules.ui.theme', {
    s = 1, xivFonts = false, P = {},
    C = setmetatable({}, { __index = function () return colour; end }),
    u32 = function () return 0; end,
});
stub('modules.ui.xivfont', { ready = false });
stub('modules.ui.widgets', {
    measure = function (t, size) return #tostring(t) * (size or 14) * 0.5, size or 14; end,
    wrap = function (t, w, size)
        local out, line = {}, '';
        for word in tostring(t):gmatch('%S+') do
            local try = line == '' and word or (line .. ' ' .. word);
            if line ~= '' and #try * (size or 14) * 0.5 > w then out[#out + 1] = line; line = word; else line = try; end
        end
        out[#out + 1] = line;
        return out;
    end,
});
-- the pictures: a pretend disk and program
local pics = require('modules.ui.helppics');
local disk, spawned, running, made, released = {}, {}, {}, {}, {};
local function resetPics()
    disk, spawned, running, made, released = {}, {}, {}, {}, {};
    pics.pics, pics.queue, pics.job, pics.version = {}, {}, nil, 0;
end
pics.root = function () return 'A/'; end
local clock = 0;
pics.now = function () clock = clock + 1; return clock; end
pics.exists = function (p) return disk[p] ~= nil; end
pics.readHead = function (p, n) local d = disk[p]; if not d then return nil; end return n == '*a' and d or d:sub(1, n); end
pics.remove = function (p) disk[p] = nil; end
pics.mkdir = function () end
pics.spawn = function (args) spawned[#spawned + 1] = args; local h = { args = args }; running[h] = true; return h; end
pics.poll = function (h) if running[h] == true then return nil; end return running[h]; end
pics.close = function () end
pics.kill = function () end
pics.texture = function (data, tw, th) made[#made + 1] = { tw, th }; return { ptr = #made, tw = tw, th = th }; end
pics.release = function (t) released[#released + 1] = t; end
local picsOn = true;
pics.enabled = function () return picsOn; end

local function be32(n) return string.char(math.floor(n / 16777216) % 256, math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256); end
local function png(w, h) return '\137PNG\r\n\26\n' .. be32(13) .. 'IHDR' .. be32(w) .. be32(h) .. ('\0'):rep(20); end
local function jpeg(w, h)
    return '\255\216' .. '\255\224\0\16' .. ('J'):rep(14) .. '\255\192\0\17\8' .. string.char(math.floor(h / 256), h % 256, math.floor(w / 256), w % 256) .. ('\0'):rep(20);
end
local function gif(w, h) return 'GIF89a' .. string.char(w % 256, math.floor(w / 256), h % 256, math.floor(h / 256)) .. ('\0'):rep(20); end

test('pictures: sizes read from PNG, JPEG and GIF headers; texture sizes; file names', function ()
    local k, w, h = pics.info(png(1920, 1080)); eq(k, 'png'); eq(w, 1920, 'png w'); eq(h, 1080, 'png h');
    k, w, h = pics.info(jpeg(1600, 900)); eq(k, 'jpeg'); eq(w, 1600, 'jpeg w'); eq(h, 900, 'jpeg h');
    k, w, h = pics.info(gif(640, 360)); eq(k, 'gif'); eq(w, 640, 'gif w'); eq(h, 360, 'gif h');
    eq(pics.info('<html>not a picture at all</html>'), nil, 'html');
    local tw, th = pics.texSize(1920, 1080); eq(tw, 1024, 'tex w'); eq(th, 512, 'tex h (nearest)');
    tw, th = pics.texSize(300, 900); eq(tw, 512, 'small: its own power of two'); yes(th >= 1024 and th <= 2048, 'tall');
    local a = pics.key('https://github.com/user-attachments/assets/1');
    yes(a:match('^%x+%.img$'), 'hex name');
    eq(a, pics.key('https://github.com/user-attachments/assets/1'), 'stable');
    yes(a ~= pics.key('https://github.com/user-attachments/assets/2'), 'differs');
    yes(pics.file('https://x/y'):find('^A/config\\addons\\xihq\\helppics\\'), 'cached under config, not the add-on');
end);

test('pictures: fetched when wanted, one at a time, into the cache, then a texture', function ()
    resetPics();
    local u1, u2 = 'https://github.com/user-attachments/assets/a', 'https://github.com/user-attachments/assets/b';
    pics.want(u1); pics.want(u2); pics.want(u1);
    eq(#pics.queue, 2, 'queued once each');
    pics.tick();
    eq(#spawned, 1, 'one download');
    local args = table.concat(spawned[1], ' ');
    yes(args:find('--get ' .. u1, 1, true), 'asks for the picture: ' .. args);
    yes(args:find('--status', 1, true), 'with a status file');
    eq(pics.get(u1).st, 'loading');
    pics.tick();
    eq(#spawned, 1, 'the second waits');
    -- done: the program wrote the file
    local h = pics.job.proc;
    yes(table.concat(spawned[1], ' '):find(pics.file(u1), 1, true), 'into the cache');
    disk[pics.file(u1)] = png(1920, 1080);
    running[h] = 0;
    local v = pics.version;
    pics.tick();
    eq(pics.get(u1).st, 'ready', 'ready');
    eq(pics.get(u1).w, 1920, 'its width');
    yes(disk[pics.file(u1)] ~= nil, 'kept in the cache');
    eq(made[1][1], 1024, 'texture w'); eq(made[1][2], 512, 'texture h');
    yes(pics.version > v, 'the page is laid out again');
    pics.tick();
    eq(#spawned, 2, 'then the next');
    running[pics.job.proc] = 1;   -- offline
    pics.tick();
    eq(pics.get(u2).st, 'failed', 'failed: a link');
    pics.want(u2); pics.tick();
    eq(#spawned, 2, 'not asked again this session');
end);

test('pictures: from the cache without a download; GIFs and error pages stay links; off: none', function ()
    resetPics();
    local u = 'https://github.com/user-attachments/assets/c';
    disk[pics.file(u)] = jpeg(1600, 900);
    eq(pics.get(u).w, 1600, 'size known before it is drawn');
    pics.want(u); pics.tick();
    eq(#spawned, 0, 'no download');
    eq(pics.get(u).st, 'ready');
    local g = 'https://github.com/user-attachments/assets/g';
    disk[pics.file(g)] = gif(640, 360);
    eq(pics.get(g).st, 'failed', 'GIF: Direct3D 8 cannot read it');
    local e = 'https://github.com/user-attachments/assets/e';
    disk[pics.file(e)] = '<html>rate limited</html>';
    pics.want(e); pics.tick();
    eq(pics.get(e).st, 'failed', 'not a picture');
    eq(disk[pics.file(e)], nil, 'thrown away, fetched anew next time');
    picsOn = false;
    eq(pics.get(u), nil, 'off');
    pics.want('https://github.com/user-attachments/assets/z'); pics.tick();
    eq(#spawned, 0, 'off: no download');
    picsOn = true;
end);

test('pictures: at most MAX_TEX textures, the oldest let go', function ()
    resetPics();
    for i = 1, pics.MAX_TEX + 2 do
        local u = 'https://x.example/' .. i;
        disk[pics.file(u)] = png(800, 450);
        pics.want(u); pics.tick();
    end
    local held = 0;
    for _, e in pairs(pics.pics) do if e.tex then held = held + 1; end end
    eq(held, pics.MAX_TEX, 'held');
    eq(#released, 2, 'released');
end);

local help = require('modules.ui.windows.help');

test('layout: every page, narrow and wide, inside its width', function ()
    for _, p in ipairs(doc.pages()) do
        for _, width in ipairs({ 420, 900 }) do
            local lay = help.layout(doc.load(p.file), width);
            yes(#lay.ops > 10, p.file .. ' ops');
            yes(lay.h > 100, p.file .. ' height');
            local lastY = -1;
            for _, op in ipairs(lay.ops) do
                yes(op.x == op.x and op.y == op.y and op.h == op.h, p.file .. ': a number is NaN');
                yes(op.x >= 0, p.file .. ': op left of the page');
            end
            for n, y in pairs(lay.blockY) do yes(y <= lay.h, p.file .. ': block ' .. n .. ' below the end'); end
        end
    end
end);

test('layout: a long paragraph wraps', function ()
    local page = { file = 'x.md', blocks = doc.parse(('word '):rep(200)), anchors = {} };
    local lay = help.layout(page, 300);
    local ys = {};
    for _, op in ipairs(lay.ops) do ys[op.y] = true; end
    local n = 0; for _ in pairs(ys) do n = n + 1; end
    yes(n > 10, 'lines: ' .. n);
    for _, op in ipairs(lay.ops) do yes(op.x + op.w <= 300 + 40, 'fits'); end
end);

test('navigation: a link in the guide opens its page, Back returns, web links open the browser', function ()
    local opened = nil;
    help.openUrl = function (u) opened = u; return true; end
    help.V.page, help.V.back = 'README.md', {};
    help.follow('docs/hotbars.md#pet-bars');
    eq(help.V.page, 'hotbars.md', 'page');
    eq(help.V.target.anchor, 'pet-bars', 'anchor');
    help.goBack();
    eq(help.V.page, 'README.md', 'back');
    help.follow('https://github.com/NaturalGhast/xihq/issues');
    eq(opened, 'https://github.com/NaturalGhast/xihq/issues', 'browser');
    eq(help.V.page, 'README.md', 'stayed');
end);

test('layout: a picture is drawn its shape when on, a link when off or failed', function ()
    resetPics();
    local u = 'https://github.com/user-attachments/assets/p';
    local page = { file = 'x.md', blocks = doc.parse('<p>\n<img src="' .. u .. '" alt="A map">\n<sub>Cap.</sub>\n</p>\n'), anchors = {} };
    eq(page.blocks[1].kind, 'img', 'a picture block');
    local lay = help.layout(page, 800);
    eq(lay.ops[1].t, 'img', 'a picture');
    eq(math.floor(lay.ops[1].h), 450, '16:9 till known');
    disk[pics.file(u)] = png(1000, 500);
    pics.pics = {};
    lay = help.layout(page, 800);
    eq(math.floor(lay.ops[1].h), 400, 'its own shape');
    pics.pics[u].st = 'failed';
    lay = help.layout(page, 800);
    eq(lay.ops[1].t, 'text', 'failed: a link');
    eq(lay.ops[1].href, u, 'to the picture');
    picsOn = false;
    lay = help.layout(page, 800);
    eq(lay.ops[1].href, u, 'off: a link');
    picsOn = true;
    local md = doc.parse('![The map](https://x/m.png)\n');
    eq(md[1].kind, 'img', 'a Markdown picture on its own line');
    eq(md[1].src, 'https://x/m.png');
end);

test('pages list: long titles cut short to fit, short ones kept', function ()
    eq(help.listName('The XIV look: import, themes and typefaces', 222), 'The XIV look', 'at the colon');
    eq(help.listName('Linux and the Steam Deck (Wine/Proton)', 222), 'Linux and the Steam Deck', 'at the bracket');
    eq(help.listName('Key binds', 222), 'Key binds', 'fits');
    eq(help.listName('Trading, shops and the auction house', 222), 'Trading, shops and the...', 'else at a word');
    for _, p in ipairs(doc.pages()) do
        yes(#help.listName(p.title, 222) * 7 <= 222, 'fits: ' .. p.title);
    end
end);

test('Esc closes the enlarged picture first, then the window', function ()
    help.V.zoom = { url = 'https://x/y' };
    eq(help.def.escape(), true, 'took it');
    eq(help.V.zoom, nil, 'closed');
    eq(help.def.escape(), false, 'then the window closes');
end);

return results;
