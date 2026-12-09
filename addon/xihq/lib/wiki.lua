--[[
* XIHQ - /wiki: an FFXI wiki in a window (modules/ui/windows/wiki), or in the system's browser.
*
* Pages come from the wiki's MediaWiki API (action=query&list=search, action=parse), fetched by the program
* XIHQ ships (tools\xihq-xivimport.exe --wiki, as the updater's downloads are: its own process, so the game never
* waits). One request at a time, only what the player asks for; pages are kept in memory for this session
* only (the program's file is read and deleted). The HTML is turned into plain blocks here: headings,
* paragraphs, list items and table rows (infoboxes and tables come out as rows of cells), with the wiki's
* own links kept so a click opens them in the window.
--]]

local M = {
    CACHE  = 40,     -- pages and searches kept in memory
    LIMIT  = 35,     -- seconds a fetch may take
    POLL   = 0.1,
    MAXBLOCKS = 5000,
    job = nil,       -- the fetch running: { proc, url, kind, meta, started }
    pending = nil,   -- the next one (a newer ask replaces it)
    cache = {}, order = {},
    view = nil,      -- what the window shows: { kind = 'page'|'results'|'loading'|'error'|'none', ... }
    history = {},    -- views gone back from
};

-- ---------------------------------------------------------------- wikis

M.SITES = {
    { id = 'classic', name = 'Classic FFXI wiki', api = 'https://classicffxi.fandom.com/api.php',
      page = 'https://classicffxi.fandom.com/wiki/{title}', main = 'Classic FFXI community' },
    { id = 'bg', name = 'BG Wiki', api = 'https://www.bg-wiki.com/api.php',
      page = 'https://www.bg-wiki.com/ffxi/{title}', main = 'Main Page' },
    { id = 'ffxiclopedia', name = 'FFXIclopedia', api = 'https://ffxiclopedia.fandom.com/api.php',
      page = 'https://ffxiclopedia.fandom.com/wiki/{title}', main = 'Main Page' },
    { id = 'horizon', name = 'HorizonXI wiki', api = 'https://horizonffxi.wiki/w/api.php',
      page = 'https://horizonffxi.wiki/{title}', main = 'HorizonXI Wiki' },
};

---The wiki in use (s: the wiki settings): a preset, or the custom one ({ name, page, api (may be nil), main }).
function M.site(s)
    s = s or M.settings or {};
    local id = s.site or 'classic';
    if id == 'custom' then
        local page = tostring(s.custom_url or ''):gsub('^%s+', ''):gsub('%s+$', '');
        local api = tostring(s.custom_api or ''):gsub('^%s+', ''):gsub('%s+$', '');
        if page == '' then return M.SITES[1]; end
        if not page:find('{title}', 1, true) then page = page:gsub('/+$', '') .. '/{title}'; end
        return { id = 'custom', name = 'Custom wiki', page = page, main = 'Main Page',
            api = (api:match('^https://') and api) or nil };
    end
    for _, w in ipairs(M.SITES) do if w.id == id then return w; end end
    return M.SITES[1];
end

-- ---------------------------------------------------------------- addresses

---Percent-encodes a value for a URL (keep: characters left as they are).
function M.enc(v, keep)
    return (tostring(v):gsub('[^%w%-%._~' .. (keep or '') .. ']', function (c) return ('%%%02X'):format(c:byte()); end));
end

local function decodeUrl(v)
    return (v:gsub('%%(%x%x)', function (h) return string.char(tonumber(h, 16)); end));
end

---A page's address on the wiki (for the browser).
function M.pageUrl(site, title)
    local t = M.enc(tostring(title):gsub(' ', '_'), ':/');
    return (site.page:gsub('{title}', function () return t; end));
end

---The wiki's own search page for terms (for the browser).
function M.searchUrl(site, terms)
    if site.page:find('{search}', 1, true) then
        return (site.page:gsub('{search}', function () return M.enc(terms); end));
    end
    local q = 'Special:Search?search=' .. M.enc(terms) .. '&go=Go';
    return (site.page:gsub('{title}', function () return q; end));
end

function M.apiSearch(site, terms)
    return site.api .. '?action=query&list=search&srsearch=' .. M.enc(terms) .. '&srlimit=20&srprop=&format=json&formatversion=2';
end

---Whether a page exists (action=query; the wiki's redirects followed): M.found reads the answer.
function M.apiExists(site, title)
    return site.api .. '?action=query&titles=' .. M.enc(title) .. '&redirects=1&format=json&formatversion=2';
end

---The title a query answer found (after redirects), or nil when there's no such page.
function M.found(data)
    local q = type(data) == 'table' and data.query;
    local p = type(q) == 'table' and type(q.pages) == 'table' and q.pages[1];
    if type(p) ~= 'table' or p.missing or p.invalid or type(p.title) ~= 'string' then return nil; end
    return p.title;
end

M.FALLBACK = 'bg';   -- the fullest wiki: where a page the chosen one lacks (all of it after ToAU, on Classic) is looked for

---The wiki to try when site has no page of a name, or nil.
function M.fallbackSite(site)
    if not site or site.id == M.FALLBACK then return nil; end
    for _, w in ipairs(M.SITES) do if w.id == M.FALLBACK then return w; end end
    return nil;
end

function M.apiPage(site, title)
    return site.api .. '?action=parse&page=' .. M.enc(title) .. '&prop=text&redirects=1&format=json&formatversion=2'
        .. '&disableeditsection=1&disablelimitreport=1&disabletoc=1';
end

---The page a link goes to on this wiki, or nil (another site, a file, an anchor, a page that doesn't exist).
function M.linkTarget(site, href, title, class)
    if type(href) ~= 'string' or href == '' or href:sub(1, 1) == '#' then return nil; end
    if class and (' ' .. class .. ' '):find(' new ', 1, true) then return nil; end   -- a red link
    local host, prefix = site.page:match('^(https?://[^/]+)(.-){title}');
    if not host then return nil; end
    local path;
    if href:sub(1, 2) == '//' then href = 'https:' .. href; end
    if href:find('^https?://') then
        local h = href:match('^(https?://[^/]+)');
        if not h or h:gsub('^http:', 'https:'):lower() ~= host:gsub('^http:', 'https:'):lower() then return nil; end
        path = href:sub(#h + 1);
    elseif href:sub(1, 1) == '/' then
        path = href;
    else
        return nil;
    end
    if path:sub(1, #prefix) ~= prefix then return nil; end
    path = path:sub(#prefix + 1);
    if path == '' or path:find('?', 1, true) then return nil; end
    path = path:gsub('#.*$', '');
    local name = decodeUrl(path):gsub('_', ' ');
    local ns = name:match('^(%a+):');
    if ns and ({ File = 1, Image = 1, Media = 1, Special = 1, Category = 1, Template = 1, User = 1, Help = 1,
        MediaWiki = 1, Module = 1, Talk = 1, ['User talk'] = 1 })[ns] then return nil; end
    if type(title) == 'string' and title ~= '' and not title:find('page does not exist', 1, true) then
        return (M.unentity(title));
    end
    return name;
end

-- ---------------------------------------------------------------- HTML to blocks

local function utf8char(n)
    if n < 0x80 then return string.char(n); end
    if n < 0x800 then return string.char(0xC0 + math.floor(n / 64), 0x80 + n % 64); end
    if n < 0x10000 then
        return string.char(0xE0 + math.floor(n / 4096), 0x80 + math.floor(n / 64) % 64, 0x80 + n % 64);
    end
    if n < 0x110000 then
        return string.char(0xF0 + math.floor(n / 262144), 0x80 + math.floor(n / 4096) % 64,
            0x80 + math.floor(n / 64) % 64, 0x80 + n % 64);
    end
    return '?';
end

local NAMED = { amp = '&', lt = '<', gt = '>', quot = '"', apos = "'", nbsp = ' ', ndash = '-', mdash = '-',
    hellip = '...', rsquo = "'", lsquo = "'", ldquo = '"', rdquo = '"', times = 'x', middot = '·', bull = '·',
    rarr = '->', larr = '<-', laquo = '«', raquo = '»', deg = '°', copy = '©', reg = '®', trade = '™' };

---Text with HTML's character references (&amp;, &#160;, &#x27;) turned into characters.
function M.unentity(s)
    return (s:gsub('&(#?[%w]+);', function (e)
        if e:sub(1, 2) == '#x' or e:sub(1, 2) == '#X' then
            local n = tonumber(e:sub(3), 16);
            return n and (n == 160 and ' ' or utf8char(n)) or nil;
        elseif e:sub(1, 1) == '#' then
            local n = tonumber(e:sub(2));
            return n and (n == 160 and ' ' or utf8char(n)) or nil;
        end
        return NAMED[e];
    end));
end

local function set(list) local t = {}; for _, v in ipairs(list) do t[v] = true; end return t; end
local VOID = set({ 'br', 'img', 'hr', 'input', 'meta', 'link', 'wbr', 'source', 'col', 'area', 'base', 'param', 'track', 'embed' });
local SKIP = set({ 'script', 'style', 'figure', 'figcaption', 'svg', 'noscript', 'audio', 'video', 'map', 'button',
    'math', 'select', 'textarea', 'template', 'iframe', 'object' });
-- whole words, except those ending in '-' (any class starting so)
local SKIPCLASS = { 'navbox', 'toc', 'mw-editsection', 'gallery', 'reference', 'noprint', 'printfooter',
    'mw-cite-backlink', 'thumb', 'pi-image', 'wds-', 'mw-empty-elt', 'metadata', 'mw-jump-link', 'navbox-', 'mbox-image' };
local HEAD = { h1 = 1, h2 = 2, h3 = 3, h4 = 4, h5 = 5, h6 = 6 };
local BLOCK = set({ 'p', 'div', 'blockquote', 'pre', 'center', 'section', 'article', 'header', 'footer', 'main',
    'nav', 'caption', 'details', 'summary', 'aside', 'tbody', 'thead', 'tfoot' });

local function hasClass(class, c) return class and (' ' .. class .. ' '):find(' ' .. c .. ' ', 1, true) ~= nil; end

local function attr(tag, name)
    local v = tag:match('[%s]' .. name .. '%s*=%s*"([^"]*)"') or tag:match("[%s]" .. name .. "%s*=%s*'([^']*)'");
    return v;
end

local function skipClass(class)
    if not class then return false; end
    for word in class:gmatch('%S+') do
        for _, c in ipairs(SKIPCLASS) do
            if c:sub(-1) == '-' then
                if word:sub(1, #c) == c then return true; end
            elseif word == c then
                return true;
            end
        end
    end
    return false;
end

---What an element is for the blocks: 'table', 'tr', 'td', 'th', 'h', 'li', 'dt', 'list', 'block', 'a' or 'inline'.
local function roleOf(name, class)
    if class then
        if hasClass(class, 'portable-infobox') then return 'table'; end
        if hasClass(class, 'pi-data') then return 'tr'; end
        if hasClass(class, 'pi-header') then return 'h'; end
        if hasClass(class, 'pi-data-label') then return 'th'; end
        if hasClass(class, 'pi-data-value') then return 'td'; end
        if hasClass(class, 'pi-title') then return 'h'; end
    end
    if name == 'table' then return 'table'; end
    if name == 'tr' then return 'tr'; end
    if name == 'td' then return 'td'; end
    if name == 'th' then return 'th'; end
    if HEAD[name] then return 'h'; end
    if name == 'li' or name == 'dd' then return 'li'; end
    if name == 'dt' then return 'dt'; end
    if name == 'ul' or name == 'ol' or name == 'dl' then return 'list'; end
    if BLOCK[name] then return 'block'; end
    if name == 'a' then return 'a'; end
    return 'inline';
end

---Spans' text, trimmed at both ends, with empty spans dropped. nil if there is no text.
local function trimSpans(spans)
    while spans[1] and spans[1].text:match('^%s*$') do table.remove(spans, 1); end
    while spans[#spans] and spans[#spans].text:match('^%s*$') do table.remove(spans); end
    if #spans == 0 then return nil; end
    spans[1].text = spans[1].text:gsub('^%s+', '');
    spans[#spans].text = spans[#spans].text:gsub('%s+$', '');
    return spans;
end

---A page's HTML (from action=parse) as blocks:
---  { kind = 'h', level, spans } | { kind = 'p', spans, bold } | { kind = 'li', depth, spans }
---  | { kind = 'row', cells = { { spans, th } ... } }
---A span is { text, link } (link: a page title on this wiki, or nil).
function M.toBlocks(html, site)
    local blocks = {};
    local cur;                    -- the block being filled (outside tables)
    local tables = {};            -- open tables: { row, cell }
    local stack = {};             -- open elements: { name, role, extra }
    local links = {};             -- open links' targets (false: not a link here)
    local depth = 0;              -- list depth
    local skipName, skipDepth;

    local function emit(b)
        if #blocks < M.MAXBLOCKS then blocks[#blocks + 1] = b; end
    end
    local function flush()
        if cur then
            local sp = trimSpans(cur.spans);
            if sp then cur.spans = sp; emit(cur); end
        end
        cur = nil;
    end
    local function topTable() return tables[#tables]; end
    local function inCell() local t = topTable(); return t and t.cell ~= nil; end
    local function append(text)
        if text == '' then return; end
        local target;
        local t = topTable();
        if t and t.cell then
            target = t.cell.spans;
        elseif t and t.row then
            return;   -- text between cells (whitespace)
        else
            if not cur then
                if text:match('^%s*$') then return; end
                cur = { kind = 'p', spans = {} };
            end
            target = cur.spans;
        end
        local link = links[#links] or nil;
        local last = target[#target];
        if last and last.text:match('%s$') then text = text:gsub('^%s+', ' '):gsub('^ ', ''); end
        if text == '' then return; end
        if last and last.link == link then last.text = last.text .. text;
        else target[#target + 1] = { text = text, link = link }; end
    end
    local function gap() if inCell() then append(' '); else flush(); end end
    local function finishCell(t)
        if t.cell then
            local sp = trimSpans(t.cell.spans);
            if sp then t.row = t.row or { cells = {} }; t.row.cells[#t.row.cells + 1] = { spans = sp, th = t.cell.th }; end
            t.cell = nil;
        end
    end
    local function finishRow(t)
        finishCell(t);
        if t.row and #t.row.cells > 0 then emit({ kind = 'row', cells = t.row.cells }); end
        t.row = nil;
    end

    -- a heading or paragraph in a cell (an old wiki's layout table): what the cell held so far is a row of its
    -- own, and the rest of the cell is read as if outside the table
    local function breakOut()
        local t = topTable();
        if t then finishRow(t); end
    end

    local function open(role, name, tag, class)
        local extra;
        if role == 'table' then
            flush();
            local t = topTable();
            if t then finishRow(t); end
            tables[#tables + 1] = {};
        elseif role == 'tr' then
            local t = topTable();
            flush();
            if t then finishRow(t); t.row = { cells = {} }; end
        elseif role == 'td' or role == 'th' then
            local t = topTable();
            flush();
            if t then
                finishCell(t);
                t.row = t.row or { cells = {} };
                t.cell = { spans = {}, th = role == 'th' };
            else
                flush();
            end
        elseif role == 'h' then
            breakOut();
            flush();
            cur = { kind = 'h', level = HEAD[name] or 3, spans = {} };
        elseif role == 'block' and name == 'p' and inCell() then
            breakOut();
            flush();
        elseif role == 'li' or role == 'dt' then
            if inCell() then
                local c = topTable().cell.spans;
                if #c > 0 and not M.plain(c):match('^%s*$') then
                    c[#c].text = c[#c].text:gsub('%s+$', '');
                    append('; ');
                end
            else
                flush();
                if role == 'li' then cur = { kind = 'li', depth = math.max(depth, 1), spans = {} };
                else cur = { kind = 'p', bold = true, spans = {} }; end
            end
        elseif role == 'list' then
            depth = depth + 1;
            gap();
        elseif role == 'block' then
            gap();
        elseif role == 'a' then
            links[#links + 1] = M.linkTarget(site, attr(tag, 'href'), attr(tag, 'title'), class) or false;
            extra = true;
        end
        return extra;
    end

    local function close(el)
        local role = el.role;
        if role == 'table' then
            local t = topTable();
            flush();
            if t then finishRow(t); tables[#tables] = nil; end
        elseif role == 'tr' then
            local t = topTable();
            if t then finishRow(t); end
        elseif role == 'td' or role == 'th' then
            local t = topTable();
            if t then finishCell(t); end
        elseif role == 'h' then
            flush();
        elseif role == 'li' or role == 'dt' then
            if inCell() then append(' '); else flush(); end
        elseif role == 'list' then
            depth = math.max(0, depth - 1);
            gap();
        elseif role == 'block' then
            gap();
        elseif role == 'a' then
            links[#links] = nil;
        end
    end

    local pos, len = 1, #html;
    while pos <= len do
        local lt = html:find('<', pos, true);
        local text = html:sub(pos, (lt or len + 1) - 1);
        if text ~= '' and not skipName then append((M.unentity(text):gsub('%s+', ' '))); end
        if not lt then break; end
        if html:sub(lt, lt + 3) == '<!--' then
            local e = html:find('-->', lt + 4, true);
            pos = e and e + 3 or len + 1;
        else
            local gt = html:find('>', lt + 1, true);
            if not gt then break; end
            local tag = html:sub(lt, gt);
            pos = gt + 1;
            local closing, name = tag:match('^<(/?)([%a][%w]*)');
            if name then
                name = name:lower();
                local selfClose = tag:sub(-2) == '/>';
                if skipName then
                    if name == skipName and not VOID[name] and not selfClose then
                        if closing == '/' then
                            skipDepth = skipDepth - 1;
                            if skipDepth == 0 then skipName = nil; end
                        else
                            skipDepth = skipDepth + 1;
                        end
                    end
                elseif closing == '/' then
                    -- close up to the matching element (lenient with unclosed ones)
                    for i = #stack, 1, -1 do
                        if stack[i].name == name then
                            for k = #stack, i, -1 do close(stack[k]); stack[k] = nil; end
                            break;
                        end
                    end
                else
                    local class = attr(tag, 'class');
                    if SKIP[name] or skipClass(class) then
                        if not VOID[name] and not selfClose then skipName, skipDepth = name, 1; end
                    elseif name == 'br' then
                        gap();
                    elseif name == 'hr' then
                        if not inCell() then flush(); end
                    elseif not VOID[name] then
                        local role = roleOf(name, class);
                        open(role, name, tag, class);
                        if not selfClose then stack[#stack + 1] = { name = name, role = role };
                        else close({ role = role }); end
                    end
                end
            end
        end
    end
    for k = #stack, 1, -1 do close(stack[k]); end
    while #tables > 0 do finishRow(tables[#tables]); tables[#tables] = nil; end
    flush();
    return blocks;
end

---A block's spans as one line of text (tests, and what the window measures).
function M.plain(spans)
    local t = {};
    for _, sp in ipairs(spans or {}) do t[#t + 1] = sp.text; end
    return table.concat(t);
end

-- ---------------------------------------------------------------- answers

---Search results (decoded action=query&list=search) as titles.
function M.results(data)
    local out = {};
    local list = type(data) == 'table' and type(data.query) == 'table' and data.query.search;
    for _, r in ipairs(type(list) == 'table' and list or {}) do
        if type(r) == 'table' and type(r.title) == 'string' then out[#out + 1] = r.title; end
    end
    return out;
end

local function norm(s) return (tostring(s):lower():gsub('_', ' '):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')); end

---The result to go straight to for terms: one that matches them exactly (any case), or the only one.
function M.goTo(terms, titles)
    local want = norm(terms);
    for _, t in ipairs(titles) do if norm(t) == want then return t; end end
    if #titles == 1 then return titles[1]; end
    return nil;
end

-- ---------------------------------------------------------------- stand-ins (tests replace them)

M.now = function () return os.clock(); end
M.say = function (m) local chat = require('chat'); print(chat.header('XIHQ'):append(chat.message(m))); end
M.decode = function (text) return require('json').decode(text); end
M.read = function (p)
    local f = io.open(p, 'rb');
    if not f then return nil; end
    local t = f:read('*a');
    f:close();
    return t;
end
M.remove = function (p) os.remove(p); end
M.tempFile = function ()
    local dir = os.getenv('TEMP') or os.getenv('TMP');
    if not dir or dir == '' then dir = AshitaCore:GetInstallPath() .. 'config\\addons\\xihq'; end
    return (dir:gsub('[\\/]+$', '')) .. '\\xihq-wiki.json';
end
M.spawn = function (args)
    local up = require('lib.update');
    if not up.fs.exists(up.program()) then return nil, 'the helper program is missing. Reinstall XIHQ.'; end
    return up.spawn(up.program(), args);
end
M.poll  = function (h) return require('lib.update').poll(h); end
M.kill  = function (h) require('lib.update').kill(h); end
M.close = function (h) require('lib.update').close(h); end
---Opens an address in the system's browser (Wine: its own browser bridge, winebrowser).
M.browser = function (url)
    local ffi = require('ffi');
    pcall(ffi.cdef, 'void* xihq_wk_ShellExecuteA(void* hwnd, const char* op, const char* file, const char* params, const char* dir, int show) __asm__("ShellExecuteA");');
    local okL, shell = pcall(ffi.load, 'shell32');
    if not okL then return false; end
    local r = shell.xihq_wk_ShellExecuteA(nil, 'open', url, nil, nil, 1);   -- SW_SHOWNORMAL
    return (tonumber(ffi.cast('intptr_t', r)) or 0) > 32;
end
M.showWindow = function () require('modules.ui.windows.wiki').show(); end
M.readerOk = function () return true; end

-- ---------------------------------------------------------------- fetching

local function remember(url, data)
    if M.cache[url] == nil then
        M.order[#M.order + 1] = url;
        while #M.order > M.CACHE do M.cache[table.remove(M.order, 1)] = nil; end
    end
    M.cache[url] = data;
end

local deliver;

local function startJob(req)
    local out = M.tempFile();
    M.remove(out);
    M.remove(out .. '.status');
    local h, err = M.spawn({ '--status', out .. '.status', '--wiki', req.url, out });
    if not h then
        M.view = { kind = 'error', text = err or 'The wiki could not be reached.' };
        return;
    end
    req.proc, req.started, req.out, req.lastPoll = h, M.now(), out, -1;
    M.job = req;
end

---Asks for url (kind 'search' or 'page'), from the cache if it's there. meta: what the answer is for.
function M.request(kind, url, meta)
    local req = { kind = kind, url = url, meta = meta or {} };
    if M.cache[url] ~= nil then deliver(req, M.cache[url]); return; end
    if M.job then
        if M.job.url ~= url then M.pending = req; end
        return;
    end
    startJob(req);
end

local function failed(req, why)
    M.view = { kind = 'error', text = why, title = req.meta.title, terms = req.meta.terms };
end

local function finish(req, code)
    local okS, status = pcall(function () return require('lib.update').parseStatus(M.read(req.out .. '.status')); end);
    status = okS and status or nil;
    local text = M.read(req.out);
    M.remove(req.out);
    M.remove(req.out .. '.status');
    if code ~= 0 or not text then
        if req.kind == 'exists' then return M.toBrowser(M.searchUrl(req.meta.from, req.meta.terms)); end
        local msg = status and status.message or '';
        if msg:find('^net') then return failed(req, "Couldn't reach the wiki."); end
        local http = msg:match('^http (%d+)');
        if http then return failed(req, 'The wiki answered ' .. http .. '.'); end
        return failed(req, code == -1 and 'The wiki took too long.' or "Couldn't reach the wiki.");
    end
    local ok, data = pcall(M.decode, text);
    if not ok or type(data) ~= 'table' then
        if req.kind == 'exists' then return M.toBrowser(M.searchUrl(req.meta.from, req.meta.terms)); end
        return failed(req, "The wiki's answer could not be read.");
    end
    remember(req.url, data);
    deliver(req, data);
end

function M.tick()
    local job = M.job;
    if not job then return; end
    local t = M.now();
    if t - job.lastPoll < M.POLL then return; end
    job.lastPoll = t;
    local code = M.poll(job.proc);
    if code == nil then
        if t - job.started <= M.LIMIT then return; end
        pcall(M.kill, job.proc);
        code = -1;
    end
    pcall(M.close, job.proc);
    M.job = nil;
    finish(job, code);
    if not M.job and M.pending then
        local p = M.pending;
        M.pending = nil;
        M.request(p.kind, p.url, p.meta);
    end
end

-- ---------------------------------------------------------------- what the window shows

local function show(view)
    if M.view and M.view.kind ~= 'loading' and M.view.kind ~= 'error' then
        M.history[#M.history + 1] = M.view;
        while #M.history > 50 do table.remove(M.history, 1); end
    end
    M.view = view;
end

deliver = function (req, data)
    local site = req.meta.site or M.site();
    if req.kind == 'exists' then
        -- the browser's lookup: the page where there is one, else the chosen wiki's search
        local m = req.meta;
        local t = M.found(data);
        if t then return M.toBrowser(M.pageUrl(site, t)); end
        if m.also then
            return M.request('exists', M.apiExists(m.also, m.title), { title = m.title, site = m.also, from = m.from, terms = m.terms });
        end
        return M.toBrowser(M.searchUrl(m.from, m.terms));
    end
    if req.kind == 'search' then
        local titles = M.results(data);
        local go = req.meta.go and M.goTo(req.meta.terms, titles);
        if go then return M.open(go, site, true); end
        show({ kind = #titles > 0 and 'results' or 'none', terms = req.meta.terms, titles = titles, site = site });
    else
        local p = data.parse;
        if type(p) ~= 'table' or type(p.text) ~= 'string' then
            local code = type(data.error) == 'table' and data.error.code;
            if code == 'missingtitle' then
                local f = req.meta.fallback;
                if f and f.also then
                    -- not on this wiki: the fullest one's page of that name, else this one's search
                    return M.request('page', M.apiPage(f.also, req.meta.title), { title = req.meta.title, site = f.also,
                        fallback = { terms = f.terms, site = f.site },
                        note = ('Not on the %s: from %s.'):format(f.site.name, f.also.name) });
                end
                if f then return M.search(f.terms, true, f.site); end
                return failed(req, ('No page named "%s".'):format(req.meta.title or ''));
            end
            return failed(req, "The wiki's answer had no page in it.");
        end
        local okB, blocks = pcall(M.toBlocks, p.text, site);
        if not okB then return failed(req, 'The page could not be read: ' .. tostring(blocks)); end
        show({ kind = 'page', title = type(p.title) == 'string' and p.title or req.meta.title, blocks = blocks, site = site,
            note = req.meta.note });
    end
end

---Opens a page by title in the window. fallback, when there's no such page: { terms, site, also }: also's
---page of that name (another wiki), else a search of site for terms (going to a match).
function M.open(title, site, replacing, fallback)
    site = site or M.site();
    if not site.api then return M.toBrowser(M.pageUrl(site, title)); end
    if replacing then M.view = { kind = 'loading', title = title }; else show({ kind = 'loading', title = title }); end
    M.request('page', M.apiPage(site, title), { title = title, site = site, fallback = fallback });
end

---Searches; go: straight to a page that matches the terms.
function M.search(terms, go, site)
    site = site or M.site();
    if not site.api then return M.toBrowser(M.searchUrl(site, terms)); end
    show({ kind = 'loading', terms = terms });
    M.request('search', M.apiSearch(site, terms), { terms = terms, go = go, site = site });
end

---Back to the view before.
function M.back()
    local v = table.remove(M.history);
    if v then M.view = v; end
    return v ~= nil;
end

---The address of what the window shows (for Open in browser).
function M.currentUrl()
    local v, site = M.view, (M.view and M.view.site) or M.site();
    if v and v.kind == 'page' and v.title then return M.pageUrl(site, v.title); end
    if v and v.terms then return M.searchUrl(site, v.terms); end
    if v and v.title then return M.pageUrl(site, v.title); end
    return M.pageUrl(site, site.main);
end

function M.toBrowser(url)
    if not M.browser(url) then M.say("Couldn't open the browser."); return false; end
    return true;
end

-- ---------------------------------------------------------------- /wiki

---s: the wiki settings ({ site, browser, custom_url, custom_api }).
function M.init(s, say, readerOk, save)
    M.settings, M.save = s, save;
    if say then M.say = say; end
    if readerOk then M.readerOk = readerOk; end
end

---True when the browser is to show site (set so, no API, or the window can't be drawn).
local function useBrowser(site)
    if (M.settings and M.settings.browser == true) or not site.api or not M.readerOk() then
        if not site.api and not (M.settings and M.settings.browser) then
            M.say(site.name .. ' has no API address set: opening it in the browser.');
        end
        return true;
    end
    return false;
end

---/wiki [terms]: the search (or the wiki's main page) in the window, or in the browser.
function M.slash(terms)
    terms = tostring(terms or ''):gsub('^%s+', ''):gsub('%s+$', '');
    local site = M.site();
    if useBrowser(site) then
        return M.toBrowser(terms == '' and M.pageUrl(site, site.main) or M.searchUrl(site, terms));
    end
    M.showWindow();
    if terms == '' then M.open(site.main, site); else M.search(terms, true, site); end
    return true;
end

---A name as the game shows it, as a wiki title: typographic quotes plain, spaces single, no "Rank 2-3:" or
---"2-3" before a mission, no "__" levels (the Journal's sub-entries). kind: 'quest', 'mission', 'keyitem',
---'item', 'action', 'mob' or 'npc'.
function M.title(name, kind)
    local t = tostring(name or '');
    t = t:gsub('\226\128\152', "'"):gsub('\226\128\153', "'"):gsub('\226\128\156', '"'):gsub('\226\128\157', '"');
    t = t:gsub('^_+', ''):gsub('[%c]', ' '):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '');
    if kind == 'mission' then
        t = t:gsub('^[Rr]ank %d+%-%d+%s*[:.%-]?%s*', ''):gsub('^%d+%-%d+%s*[:.%-]%s*', '');
    end
    return t;
end

---A wiki button's lookup: the page of that name (the wiki's redirects followed), else a search that goes
---straight to a match; in the window or the browser, as set. Returns true when something opened.
function M.lookup(name, kind)
    local title = M.title(name, kind);
    if title == '' then return false; end
    local site = M.site();
    local also = M.fallbackSite(site);
    if useBrowser(site) then
        -- no API: the wiki's search with go (the page of that name, else the results). Else asked first, so the
        -- browser opens a page: this wiki's, else the fullest one's, else this one's search.
        if not site.api then return M.toBrowser(M.searchUrl(site, title)); end
        M.request('exists', M.apiExists(site, title), { title = title, site = site, also = also, from = site, terms = title });
        return true;
    end
    M.showWindow();
    M.open(title, site, false, { terms = title, site = site, also = also });
    return true;
end

---A right-click menu's entry (widgets.openMenu) that looks name up.
function M.menuItem(name, kind)
    return { 'Wiki', function ()
        local ok, err = pcall(M.lookup, name, kind);
        if not ok then M.say('Wiki: ' .. tostring(err)); end
    end };
end

---/xihq wiki [site <id> | browser on|off]
function M.command(args)
    local a, b = (args[3] or ''):lower(), (args[4] or ''):lower();
    local s = M.settings;
    if a == 'site' and b ~= '' then
        local ids = { custom = true };
        for _, w in ipairs(M.SITES) do ids[w.id] = true; end
        if not ids[b] then
            local names = {};
            for _, w in ipairs(M.SITES) do names[#names + 1] = w.id; end
            M.say('Wikis: ' .. table.concat(names, ', ') .. ', custom.');
            return;
        end
        s.site = b;
        if M.save then M.save(); end
        M.history, M.view = {}, nil;
        M.say('Wiki: ' .. M.site().name .. '.');
    elseif a == 'browser' and (b == 'on' or b == 'off') then
        s.browser = b == 'on';
        if M.save then M.save(); end
        M.say(b == 'on' and '/wiki opens in your browser.' or '/wiki opens in the game.');
    else
        M.say(('Wiki: %s%s. Usage: /wiki [terms], /xihq wiki site <%s> | browser on|off'):format(M.site().name,
            s and s.browser and ' (browser)' or '', 'classic|bg|ffxiclopedia|horizon|custom'));
    end
end

return M;
