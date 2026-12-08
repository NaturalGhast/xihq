--[[
* XIHQ - a tooltip's words in colour, as XIV writes them: XI's description read into a short paragraph and
* labelled lines ("Additional effect: Poison" with its label in green), element words in their element's
* colour, other actions' names in orange and statuses' names in yellow (from XI's own tables), and a
* skillchain's properties with the elements they burst with.
*
* Text comes back as spans: { { text, colour }, ... }, for the tooltip's 'spans' rows (widgets.lua), which wrap
* them. What is read from a description is kept (descriptions don't change), so a tooltip drawn every frame
* reads it once.
--]]

local theme = require('modules.ui.theme');

local M = {};

M.LABEL  = { 0.55, 0.85, 0.35, 1 };   -- a labelled line's label
M.ACTION = { 1.00, 0.58, 0.22, 1 };   -- another action's name
M.STATUS = { 1.00, 0.86, 0.40, 1 };   -- a status's name

-- XI's elements: 0 fire .. 7 dark (the game's ids; W.ELEMENT has their colours)
M.ELEMENT_WORDS = { fire = 0, ice = 1, wind = 2, earth = 3, lightning = 4, thunder = 4, water = 5, light = 6,
    dark = 7, darkness = 7 };
M.ELEMENT_NAMES = { [0] = 'Fire', 'Ice', 'Wind', 'Earth', 'Lightning', 'Water', 'Light', 'Dark' };

function M.elementColour(id)
    local W = require('modules.ui.widgets');
    return W.ELEMENT[id] or theme.C.text;
end

-- ---------------------------------------------------------------- names: actions and statuses

-- words that are status or action names but read as plain words in a description
-- (element words are coloured as elements; these stay plain)
local PLAIN = { attack = true, defense = true, evasion = true, accuracy = true, magic = true, weapon = true,
    light = true, dark = true, fire = true, ice = true, wind = true, earth = true, water = true, lightning = true,
    thunder = true, ['ranged attack'] = true, ['magic attack'] = true, ['magic defense'] = true,
    ['magic accuracy'] = true, ['magic evasion'] = true, store = true, counter = true, shield = true, aura = true,
    ['double attack'] = true, ['triple attack'] = true, ['critical hit'] = true, ['subtle blow'] = true };

M.index = nil;   -- { names = { [lower name] = 'action' | 'status' }, most = the most words in one }

local function addName(idx, name, kind)
    if type(name) ~= 'string' then return; end
    name = name:gsub('^%s+', ''):gsub('%s+$', '');
    if #name < 4 then return; end
    local key = name:lower();
    if PLAIN[key] then return; end
    if idx.names[key] == 'status' then return; end   -- a status first: "Poison" in a line is the status
    idx.names[key] = kind;
    local n = 1;
    for _ in key:gmatch('%s+') do n = n + 1; end
    if n > idx.most then idx.most = n; end
end

---The names to colour: XI's statuses (buffs.names) and every spell, ability and weapon skill, read once.
M.load = function ()
    local idx = { names = {}, most = 1 };
    local game = require('modules.ui.game');
    for id = 1, 1023 do
        local ok, n = pcall(game.buffName, id);
        if ok and n and n ~= '' then addName(idx, n, 'status'); end
    end
    local ok, all = pcall(function () return require('modules.ui.actcats').everything(); end);
    if ok and all then
        for _, list in ipairs({ all.spells or {}, all.abilities or {}, all.ws or {} }) do
            for _, a in ipairs(list) do addName(idx, a.name, 'action'); end
        end
    end
    return idx;
end

function M.names()
    if not M.index then
        local ok, idx = pcall(M.load);
        M.index = ok and idx or { names = {}, most = 1 };
    end
    return M.index;
end

---Reads the names again (tests; a new client language).
function M.forget() M.index = nil; M.cache = {}; M.made = {}; end

-- ---------------------------------------------------------------- spans

-- adds text to spans, joined to the last when it is the same colour
local function push(out, text, col)
    if text == '' then return; end
    local last = out[#out];
    if last and last[2] == col then last[1] = last[1] .. text; return; end
    out[#out + 1] = { text, col };
end

---Text as spans in col, its element words, action names and status names coloured. skip: a name not to
---colour (the action's own).
function M.spans(text, col, skip)
    col = col or theme.C.text;
    local out = {};
    text = tostring(text or '');
    -- words and what is between them
    local toks = {};
    local i = 1;
    while i <= #text do
        local a, b = text:find("[%w][%w'%-]*", i);
        if not a then toks[#toks + 1] = { text:sub(i), false }; break; end
        if a > i then toks[#toks + 1] = { text:sub(i, a - 1), false }; end
        toks[#toks + 1] = { text:sub(a, b), true };
        i = b + 1;
    end
    local idx = M.names();
    skip = skip and skip:lower() or nil;
    local k = 1;
    while k <= #toks do
        local t = toks[k];
        local done = false;
        if t[2] then
            -- the longest name starting here: words with single spaces between them
            local phrase, words, j = t[1], 1, k;
            local best, bestJ, bestKind = nil, nil, nil;
            while true do
                local key = phrase:lower();
                local kind = idx.names[key];
                if kind and key ~= skip then best, bestJ, bestKind = phrase, j, kind; end
                if words >= idx.most then break; end
                local sp, nx = toks[j + 1], toks[j + 2];
                if not (sp and nx and nx[2] and sp[1] == ' ') then break; end
                phrase, words, j = phrase .. ' ' .. nx[1], words + 1, j + 2;
            end
            if best then
                push(out, best, bestKind == 'status' and M.STATUS or M.ACTION);
                k = bestJ + 1;
                done = true;
            else
                local el = M.ELEMENT_WORDS[t[1]:lower()];
                if el then push(out, t[1], M.elementColour(el)); k = k + 1; done = true; end
            end
        end
        if not done then push(out, t[1], col); k = k + 1; end
    end
    return out;
end

-- ---------------------------------------------------------------- a description, read

local SC_LABELS = { ['skillchain attributes'] = true, ['skillchain properties'] = true, ['skillchain'] = true };

-- "Label: rest" when the label is a short name (at most four words, no sentence in it)
local function labelled(s)
    local label, rest = s:match("^([%a][%w' %-/]-):%s+(.+)$");
    if not label or #label > 32 then return nil; end
    local n = 1;
    for _ in label:gmatch('%s+') do n = n + 1; end
    if n > 4 then return nil; end
    return label, rest;
end

-- the sentences of a description (its line breaks end one too)
local function sentences(desc)
    local out = {};
    for line in (tostring(desc or '') .. '\n'):gmatch('(.-)\r?\n') do
        local rest = line;
        while rest ~= '' do
            -- a full stop (or ! ?) and a space, not one in "Lv." or a number
            local a, b = rest:find('[%.!?]%s+');
            while a and (rest:sub(math.max(1, a - 2), a) == 'Lv.' or rest:sub(a - 1, a - 1):match('%d')) do
                a, b = rest:find('[%.!?]%s+', b + 1);
            end
            local s;
            if a then s, rest = rest:sub(1, a), rest:sub(b + 1); else s, rest = rest, ''; end
            s = s:gsub('^%s+', ''):gsub('%s+$', '');
            if s ~= '' then out[#out + 1] = s; end
        end
    end
    return out;
end
M.sentences = sentences;

---A skillchain's properties named in text ("Fragmentation, Scission" / "Light and Fusion"), in order.
function M.scProps(text)
    local sc = require('modules.ui.skillchain');
    local out = {};
    for word in tostring(text or ''):gsub('%.$', ''):gmatch('[^,/]+') do
        for part in (word .. ' and '):gmatch('(.-)%s+and%s+') do
            part = part:gsub('^%s+', ''):gsub('%s+$', '');
            if sc.LEVEL[part] then out[#out + 1] = part; end
        end
    end
    return out;
end

M.cache = {};   -- descriptions read: [text] = what M.read made of it

---XI's description read: { para = the plain sentences, lines = { { label, rest } ... }, sc = { props } or nil }.
function M.read(desc)
    local key = tostring(desc or '');
    local hit = M.cache[key];
    if hit then return hit; end
    local out = { para = {}, lines = {} };
    for _, s in ipairs(sentences(key)) do
        local label, rest = labelled(s);
        if label and SC_LABELS[label:lower()] then
            local props = M.scProps(rest);
            if #props > 0 then out.sc = props; else out.lines[#out.lines + 1] = { label, rest }; end
        elseif label then
            out.lines[#out.lines + 1] = { label, rest };
        else
            out.para[#out.para + 1] = s;
        end
    end
    out.para = table.concat(out.para, ' ');
    M.cache[key] = out;
    return out;
end

---The tooltip rows for a description: the paragraph, then each labelled line (its label in green). skip: the
---action's own name. Returns rows, and the skillchain properties named in it (or nil).
M.made = {};   -- rows made: [desc, name and size] = { rows, props } (a tooltip is drawn every frame)

function M.rows(desc, skip, size)
    size = size or 14;
    local key = tostring(desc) .. '|' .. tostring(skip) .. '|' .. size;
    local hit = M.made[key];
    if hit then return hit[1], hit[2]; end
    local rows, props = M.makeRows(desc, skip, size);
    M.made[key] = { rows, props };
    return rows, props;
end

function M.makeRows(desc, skip, size)
    local d = M.read(desc);
    local rows = {};
    if d.para ~= '' then
        local r = M.spans(d.para, theme.C.text, skip);
        r.rich, r.size = 'spans', size;
        rows[#rows + 1] = r;
    end
    for _, l in ipairs(d.lines) do
        local r = { { l[1] .. ': ', M.LABEL } };
        for _, sp in ipairs(M.spans(l[2], theme.C.text, skip)) do r[#r + 1] = sp; end
        r.rich, r.size = 'spans', size;
        rows[#rows + 1] = r;
    end
    return rows, d.sc;
end

-- ---------------------------------------------------------------- your own tooltips: colour tags

-- [red]words[/] in a colour, [#ff8800]words[/] in any, [br] a new line ([[ a bracket). Names: these, and the
-- elements (fire ice wind earth lightning water light dark) in their colours.
M.MARKUP = {
    red = 'bad', green = 'good', gold = 'gold', orange = 'orange', white = 'title', grey = 'dim', gray = 'dim',
    dim = 'dim', blue = 'tp', pink = 'mp', purple = 'mental', yellow = M.STATUS,
    fire = { 1.00, 0.52, 0.16, 1 },   -- (the element's own red is too near red at a tooltip's size)
};

local function markColour(tag)
    tag = tag:lower();
    local hex = tag:match('^#(%x%x%x%x%x%x)$');
    if hex then
        return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255, 1 };
    end
    local c = M.MARKUP[tag];
    if type(c) == 'string' then return theme.C[c]; end
    if c then return c; end
    local el = M.ELEMENT_WORDS[tag];
    if el then local e = M.elementColour(el); return { e[1], e[2], e[3], 1 }; end
    return nil;
end

---Whether a text has colour tags.
function M.hasMarkup(text)
    for tag in tostring(text or ''):gmatch('%[([^%]]*)%]') do
        if tag == '/' or tag:lower() == 'br' or markColour(tag) then return true; end
    end
    return false;
end

---A text with colour tags as tooltip rows ('spans', one for each [br] line; an empty line is a gap).
function M.markup(text, size)
    size = size or 14;
    text = tostring(text or ''):gsub('%[%[', '\1');
    local rows = {};
    for line in (text:gsub('%[[bB][rR]%]', '\n') .. '\n'):gmatch('(.-)\n') do
        local row, stack, pos = { rich = 'spans', size = size }, {}, 1;
        local gap = '';   -- spaces alone between two tags: put on the next words (wrapping drops a span of only spaces)
        local function put(s)
            if s == '' then return; end
            if not s:find('%S') then gap = gap .. s; return; end
            row[#row + 1] = { gap .. (s:gsub('\1', '[')), stack[#stack] or theme.C.text };
            gap = '';
        end
        while true do
            local a, b, tag = line:find('%[([^%]]*)%]', pos);
            if not a then put(line:sub(pos)); break; end
            local c = tag ~= '/' and markColour(tag);
            if tag == '/' then put(line:sub(pos, a - 1)); stack[#stack] = nil;
            elseif c then put(line:sub(pos, a - 1)); stack[#stack + 1] = c;
            else put(line:sub(pos, b)); end   -- not a tag: as typed
            pos = b + 1;
        end
        rows[#rows + 1] = #row > 0 and row or '';
    end
    return rows;
end

---One line of text read the same way (an item's "Additional effect: ..." line), as a 'spans' row.
function M.line(text, size)
    local key = tostring(text) .. '|' .. tostring(size);
    local hit = M.made[key];
    if hit then return hit[1]; end
    local r = M.makeLine(text, size);
    M.made[key] = { r };
    return r;
end

function M.makeLine(text, size)
    local label, rest = labelled(tostring(text or ''));
    local r;
    if label then
        r = { { label .. ': ', M.LABEL } };
        for _, sp in ipairs(M.spans(rest, theme.C.text)) do r[#r + 1] = sp; end
    else
        r = M.spans(text, theme.C.text);
    end
    r.rich, r.size = 'spans', size or 14;
    return r;
end

---The skillchain row: "Skillchain:" in green, then each property: one element's in its colour (Scission,
---Light, Darkness), a level 2 one with the two it bursts with ("Fragmentation (Wind, Lightning)").
function M.scRow(props, size)
    local sc = require('modules.ui.skillchain');
    local r = { { 'Skillchain: ', M.LABEL } };
    for i, p in ipairs(props or {}) do
        if i > 1 then r[#r + 1] = { '  ', theme.C.text }; end
        local burst = sc.BURST[p] or {};
        if p == 'Light' or p == 'Light II' then
            r[#r + 1] = { p, M.elementColour(6) };
        elseif p == 'Darkness' or p == 'Darkness II' then
            r[#r + 1] = { p, M.elementColour(7) };
        elseif #burst == 1 then
            r[#r + 1] = { p, M.elementColour(sc.ELEMENT_OF[burst[1]]) };
        else
            r[#r + 1] = { p .. ' (', theme.C.title };
            for k, e in ipairs(burst) do
                if k > 1 then r[#r + 1] = { ', ', theme.C.title }; end
                r[#r + 1] = { e, M.elementColour(sc.ELEMENT_OF[e]) };
            end
            r[#r + 1] = { ')', theme.C.title };
        end
    end
    r.rich, r.size = 'spans', size or 14;
    return r;
end

return M;
