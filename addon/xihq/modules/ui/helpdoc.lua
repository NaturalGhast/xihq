--[[
* XIHQ - the Help Guide's pages: the player docs (README.md and docs/*.md, as listed in help\pages.txt), read
* from Ashita\addons\xihq\help. They aren't kept in the add-on's source: tools/package.* and tools/install.*
* copy them there from docs/, so the guide is always the docs as written.
*
* Reads the Markdown the docs use: headings, paragraphs, lists (nested by two spaces), numbered lists,
* tables, fenced code, `code`, **bold**, *italics*, [links](...), and the README's few HTML blocks (a picture
* becomes a link to it). Links between pages stay in the guide; the rest open in the browser.
--]]

local M = {};

M.REPO = 'https://github.com/NaturalGhast/xihq/blob/master/';

-- stand-ins for the tests
M.root = function ()
    local ok, p = pcall(function () return AshitaCore:GetInstallPath(); end);
    return ok and p or '';
end
function M.dir() return M.root() .. 'addons\\xihq\\help\\'; end
M.read = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local s = f:read('*a');
    f:close();
    return s;
end

-- ---------------------------------------------------------------- inline

---GitHub's anchor for a heading: lower case, punctuation gone, spaces as hyphens.
function M.slug(text)
    local s = tostring(text or ''):lower();
    s = s:gsub('[^%w%s%-_]', '');
    s = s:gsub('%s', '-');
    return s;
end

-- A span: { text, b = bold, i = italics, code = true, href = a link }
local function addSpan(out, text, st)
    if text == '' then return; end
    local last = out[#out];
    if last and last.b == st.b and last.i == st.i and last.code == st.code and last.href == st.href then
        last[1] = last[1] .. text;
    else
        out[#out + 1] = { text, b = st.b, i = st.i, code = st.code, href = st.href };
    end
end

local ENTITIES = { amp = '&', lt = '<', gt = '>', quot = '"', nbsp = ' ', ['#39'] = "'" };
local function entities(s)
    return (s:gsub('&(#?%w+);', function (e) return ENTITIES[e]; end));
end

---Inline Markdown as spans.
function M.inline(text, base)
    local out = {};
    local st = { b = base and base.b or nil, i = base and base.i or nil, href = base and base.href or nil };
    local s = tostring(text or '');
    local i, n, buf = 1, #s, '';
    local function flush() addSpan(out, entities(buf), st); buf = ''; end
    while i <= n do
        local c = s:sub(i, i);
        if c == '\\' and i < n and s:sub(i + 1, i + 1):match('[%p]') then
            buf = buf .. s:sub(i + 1, i + 1);
            i = i + 2;
        elseif c == '`' then
            local ticks = s:match('^`+', i);
            local close = s:find(ticks, i + #ticks, true);
            if close then
                flush();
                local code = s:sub(i + #ticks, close - 1):gsub('^ (.*) $', '%1');
                code = code:gsub('\\|', '|');
                addSpan(out, code, { b = st.b, i = st.i, href = st.href, code = true });
                i = close + #ticks;
            else
                buf = buf .. ticks;
                i = i + #ticks;
            end
        elseif c == '!' and s:sub(i + 1, i + 1) == '[' then
            local alt, url, stop = s:match('^!%[([^%]]*)%]%(([^)%s]+)[^)]*%)()', i);
            if alt then
                flush();
                addSpan(out, 'Picture' .. (alt ~= '' and (': ' .. alt) or ''), { i = true, href = url });
                i = stop;
            else
                buf = buf .. c;
                i = i + 1;
            end
        elseif c == '[' then
            -- [text](href): the text may hold code, bold and brackets of its own
            local depth, j = 1, i + 1;
            while j <= n and depth > 0 do
                local d = s:sub(j, j);
                if d == '\\' then j = j + 1;
                elseif d == '`' then local e = s:find('`', j + 1, true); if e then j = e; end
                elseif d == '[' then depth = depth + 1;
                elseif d == ']' then depth = depth - 1; end
                j = j + 1;
            end
            local href, stop = nil, nil;
            if depth == 0 then href, stop = s:match('^%(<?([^)%s>]+)>?[^)]*%)()', j); end
            if href then
                flush();
                for _, sp in ipairs(M.inline(s:sub(i + 1, j - 2), { b = st.b, i = st.i, href = href })) do
                    out[#out + 1] = sp;
                end
                i = stop;
            else
                buf = buf .. c;
                i = i + 1;
            end
        elseif c == '*' and s:sub(i + 1, i + 1) == '*' then
            flush();
            st.b = not st.b or nil;
            i = i + 2;
        elseif c == '*' and ((not st.i and s:sub(i + 1, i + 1):match('%S')) or (st.i and buf:match('%S$'))) then
            flush();
            st.i = not st.i or nil;
            i = i + 1;
        elseif c == '<' then
            local tag, stop = s:match('^<(/?%a[^>]*)>()', i);
            local url, stop2 = s:match('^<(https?://[^>%s]+)>()', i);
            if url then
                flush();
                addSpan(out, url, { b = st.b, i = st.i, href = url });
                i = stop2;
            elseif tag then
                flush();
                local name = tag:match('^/?(%a+)'):lower();
                if name == 'br' then addSpan(out, ' ', st); end
                if name == 'img' then
                    local src = tag:match('src="([^"]*)"');
                    local alt = tag:match('alt="([^"]*)"') or '';
                    if src then addSpan(out, 'Picture' .. (alt ~= '' and (': ' .. alt) or ''), { i = true, href = src }); end
                end
                i = stop;
            else
                buf = buf .. c;
                i = i + 1;
            end
        else
            buf = buf .. c;
            i = i + 1;
        end
    end
    flush();
    return out;
end

---Spans as plain text.
function M.plain(spans)
    local t = {};
    for _, sp in ipairs(spans or {}) do t[#t + 1] = sp[1]; end
    return table.concat(t);
end

-- ---------------------------------------------------------------- blocks

-- A table row's cells: split at | outside code (\| is a |).
local function cells(line)
    line = line:gsub('^%s*|', ''):gsub('|%s*$', '');
    local out, cur, code, i = {}, '', false, 1;
    while i <= #line do
        local c = line:sub(i, i);
        if c == '\\' and line:sub(i + 1, i + 1) == '|' then
            cur = cur .. '\\|';
            i = i + 2;
        else
            if c == '`' then code = not code; end
            if c == '|' and not code then
                out[#out + 1] = cur:match('^%s*(.-)%s*$');
                cur = '';
            else
                cur = cur .. c;
            end
            i = i + 1;
        end
    end
    out[#out + 1] = cur:match('^%s*(.-)%s*$');
    return out;
end

local function isRule(line) return line:match('^%s*%-%-%-+%s*$') or line:match('^%s*%*%*%*+%s*$'); end
local function listItem(line)
    local ind, mark, rest = line:match('^(%s*)([%-%*%+])%s+(.*)$');
    if ind then return #ind, nil, rest; end
    local ind2, num, rest2 = line:match('^(%s*)(%d+)[%.%)]%s+(.*)$');
    if ind2 then return #ind2, num, rest2; end
end

---A page's Markdown as blocks:
---  { kind = 'h', level, spans, anchor }, { kind = 'p', spans, dim }, { kind = 'li', depth, num, spans },
---  { kind = 'code', lines, depth }, { kind = 'table', head = { spans... }, rows = { { spans... } } },
---  { kind = 'rule' }
function M.parse(text)
    text = tostring(text or ''):gsub('\r\n?', '\n');
    text = text:gsub('<!%-%- web%-only %-%->.-<!%-%- /web%-only %-%->', '');   -- for GitHub only (Ko-fi)
    text = text:gsub('<!%-%-.-%-%->', '');   -- comments (the README's picture placeholders among them)
    local lines = {};
    for l in (text .. '\n'):gmatch('(.-)\n') do lines[#lines + 1] = l; end

    local blocks, seen = {}, {};
    local para, paraDim = nil, false;
    local item = nil;   -- the list item being read: { depth, num, text, indent }
    local function endPara()
        if para then
            local alt, src = para:match('^!%[([^%]]*)%]%(([^)%s]+)[^)]*%)$');
            local spans = M.inline(para);
            if src then blocks[#blocks + 1] = { kind = 'img', src = src, alt = alt, spans = spans };
            elseif #spans > 0 then blocks[#blocks + 1] = { kind = 'p', spans = spans, dim = paraDim or nil }; end
        end
        para, paraDim = nil, false;
    end
    local function endItem()
        if item then
            blocks[#blocks + 1] = { kind = 'li', depth = item.depth, num = item.num, spans = M.inline(item.text) };
        end
        item = nil;
    end
    local function heading(level, t)
        local spans = M.inline(t);
        local base = M.slug(M.plain(spans));
        local a = base;
        if seen[base] then a = base .. '-' .. seen[base]; seen[base] = seen[base] + 1; else seen[base] = 1; end
        blocks[#blocks + 1] = { kind = 'h', level = level, spans = spans, anchor = a };
    end

    local i = 1;
    while i <= #lines do
        local line = lines[i];
        local fenceInd, fence = line:match('^(%s*)(```+)');
        if fence then
            -- fenced code, kept as written (inside a list item: its depth)
            local depth = item and (item.depth + 1) or 0;
            endPara(); endItem();
            local code = {};
            i = i + 1;
            while i <= #lines and not lines[i]:match('^%s*' .. fence) do
                local l = lines[i];
                if #fenceInd > 0 and l:sub(1, #fenceInd):match('^%s*$') then l = l:sub(#fenceInd + 1); end
                code[#code + 1] = l;
                i = i + 1;
            end
            blocks[#blocks + 1] = { kind = 'code', lines = code, depth = depth > 0 and depth or nil };
            i = i + 1;
        elseif line:match('^%s*$') then
            endPara();
            -- a list goes on past a blank line when the next line is indented under it or another item
            if item then
                local nxt = lines[i + 1] or '';
                if not (nxt:match('^%s%s') or listItem(nxt)) then endItem(); end
            end
            i = i + 1;
        elseif line:match('^#+%s') then
            endPara(); endItem();
            local hashes, t = line:match('^(#+)%s+(.-)%s*#*%s*$');
            heading(#hashes, t);
            i = i + 1;
        elseif line:match('^%s*|') and (lines[i + 1] or ''):match('^%s*|[%s:|%-]+$') and (lines[i + 1] or ''):find('-', 1, true) then
            endPara(); endItem();
            local head = {};
            for _, c in ipairs(cells(line)) do head[#head + 1] = M.inline(c); end
            local rows = {};
            i = i + 2;
            while i <= #lines and lines[i]:match('^%s*|') do
                local row = {};
                for _, c in ipairs(cells(lines[i])) do row[#row + 1] = M.inline(c); end
                rows[#rows + 1] = row;
                i = i + 1;
            end
            blocks[#blocks + 1] = { kind = 'table', head = head, rows = rows };
        elseif isRule(line) and not para then
            endItem();
            blocks[#blocks + 1] = { kind = 'rule' };
            i = i + 1;
        elseif listItem(line) and not (para and line:match('^%d')) then
            endPara(); endItem();
            local ind, num, rest = listItem(line);
            item = { depth = math.floor(ind / 2), num = num, text = rest, indent = ind };
            i = i + 1;
        elseif item and line:match('^%s') then
            -- a list item's next line (or a paragraph under it)
            item.text = item.text .. ' ' .. line:match('^%s*(.-)%s*$');
            i = i + 1;
        elseif line:match('^%s*</?%a') and not line:match('^%s*<https?:') then
            -- an HTML block (the README's pictures): a picture (with its link, shown when it can't be), a <sub>
            -- caption as dim text
            endPara(); endItem();
            local src = line:match('<img[^>]-src="([^"]*)"');
            local alt = line:match('<img[^>]-alt="([^"]*)"');
            if src then
                blocks[#blocks + 1] = { kind = 'img', src = src, alt = alt or '',
                    spans = { { 'Picture' .. (alt and alt ~= '' and (': ' .. alt) or ''), i = true, href = src } } };
            end
            local sub = line:match('<sub>(.-)</sub>');
            if sub then blocks[#blocks + 1] = { kind = 'p', spans = M.inline(sub), dim = true }; end
            i = i + 1;
        else
            endItem();
            local t = line:match('^%s*(.-)%s*$');
            local quote = t:match('^>%s?(.*)$');
            if quote then t = quote; end
            if para then para = para .. ' ' .. t; else para, paraDim = t, quote ~= nil; end
            i = i + 1;
        end
    end
    endPara(); endItem();
    return blocks;
end

-- ---------------------------------------------------------------- pages

M.cache = {};
M.list = nil;

---A title short enough for the pages list: cut at its first ': ', ' (' or ' - ' when it is longer than fits
---(fits(text): whether it does), else at a word, with '...'.
function M.short(title, fits)
    if fits(title) then return title; end
    for _, sep in ipairs({ ': ', ' (', ' - ' }) do
        local at = title:find(sep, 1, true);
        if at and at > 1 and fits(title:sub(1, at - 1)) then return title:sub(1, at - 1); end
    end
    local t = title;
    while t:find('%s') do
        t = t:gsub('%s+%S*$', ''):gsub('[,:;%s]+$', '');
        if fits(t .. '...') then return t .. '...'; end
    end
    return title;
end

---The pages, in order: { { file, title } }. Empty when the help folder isn't there.
function M.pages()
    if M.list then return M.list; end
    local out = {};
    local txt = M.read(M.dir() .. 'pages.txt');
    for line in tostring(txt or ''):gmatch('[^\r\n]+') do
        local file = line:match('^%s*([^#%s][^%s]*)%s*$');
        if file then
            local doc = M.load(file);
            if doc then out[#out + 1] = { file = file, title = doc.title }; end
        end
    end
    M.list = out;
    return out;
end

---A page's blocks and title (its first heading), or nil when it isn't there.
function M.load(file)
    if M.cache[file] ~= nil then return M.cache[file] or nil; end
    local txt = M.read(M.dir() .. file);
    if not txt then M.cache[file] = false; return nil; end
    local blocks = M.parse(txt);
    local title = file;
    for _, b in ipairs(blocks) do
        if b.kind == 'h' then title = M.plain(b.spans); break; end
    end
    if file == 'README.md' then title = 'XI:HQ'; end
    local doc = { file = file, title = title, blocks = blocks, anchors = {} };
    for n, b in ipairs(blocks) do if b.anchor then doc.anchors[b.anchor] = n; end end
    M.cache[file] = doc;
    return doc;
end

---Forgets what was read (after an update or install).
function M.reset() M.cache, M.list = {}, nil; end

local function inGuide(file)
    for _, p in ipairs(M.pages()) do if p.file == file then return true; end end
    return false;
end

---Where a link goes, from a page: { page = file, anchor } in the guide, or { url } for the browser.
function M.resolve(href, from)
    href = tostring(href or '');
    if href:match('^%a[%w+.-]*:') then return { url = href }; end
    if href:sub(1, 1) == '#' then return { page = from, anchor = href:sub(2) }; end
    local path, anchor = href:match('^([^#]*)#?(.*)$');
    -- the repository path, from where the page lives (README at the top, the rest in docs/)
    local base = (from == 'README.md' or not from) and '' or 'docs/';
    local full = base .. path;
    local parts = {};
    for part in full:gmatch('[^/]+') do
        if part == '..' then parts[#parts] = nil; elseif part ~= '.' then parts[#parts + 1] = part; end
    end
    full = table.concat(parts, '/');
    local file = full:match('^docs/([^/]+%.md)$') or (full == 'README.md' and 'README.md') or nil;
    if file and inGuide(file) then return { page = file, anchor = anchor ~= '' and anchor or nil }; end
    return { url = M.REPO .. full .. (anchor ~= '' and ('#' .. anchor) or '') };
end

-- ---------------------------------------------------------------- search

-- A block's words, for the search.
local function blockText(b)
    if b.kind == 'code' then return table.concat(b.lines, ' '); end
    if b.kind == 'table' then
        local t = {};
        for _, c in ipairs(b.head) do t[#t + 1] = M.plain(c); end
        for _, r in ipairs(b.rows) do for _, c in ipairs(r) do t[#t + 1] = M.plain(c); end end
        return table.concat(t, ' ');
    end
    return M.plain(b.spans);
end
M.blockText = blockText;

---Every block whose text holds all the query's words: { { file, title, block, heading, snippet } }, by page.
function M.search(query, max)
    local words = {};
    for w in tostring(query or ''):lower():gmatch('%S+') do words[#words + 1] = w; end
    if #words == 0 then return {}; end
    local out = {};
    for _, p in ipairs(M.pages()) do
        local doc = M.load(p.file);
        local head = nil;
        for n, b in ipairs(doc and doc.blocks or {}) do
            if b.kind == 'h' then head = M.plain(b.spans); end
            local text = blockText(b);
            local low = text:lower();
            local all = true;
            for _, w in ipairs(words) do if not low:find(w, 1, true) then all = false; break; end end
            if all then
                local at = low:find(words[1], 1, true) or 1;
                local a = math.max(1, at - 30);
                local snip = text:sub(a, a + 90):gsub('%s+', ' ');
                if a > 1 then snip = '...' .. snip:gsub('^%S*%s', ''); end
                if a + 90 < #text then snip = snip:gsub('%s%S*$', '') .. '...'; end
                out[#out + 1] = { file = p.file, title = p.title, block = n, heading = head, snippet = snip };
                if #out >= (max or 200) then return out; end
            end
        end
    end
    return out;
end

return M;
