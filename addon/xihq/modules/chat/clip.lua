--[[
* XIHQ - selecting text in the chat log, copying it, and making pasted text safe to send.
* Pure Lua (text measuring and the Shift-JIS check are passed in), so tests can load it.
*
* A place in the log is { line = a line from the store, c = caret }: c counts the bytes before it in what the
* line shows, its timestamp first (line.tsLen bytes, 0 without one) and then line.plain. Lines are ordered by
* their id, so a selection survives new lines arriving and old ones being trimmed.
--]]

local M = {};

-- ---------------------------------------------------------------- utf-8

-- The byte length of the UTF-8 character starting with byte b.
local function clen(b)
    return (b >= 0xF0 and 4) or (b >= 0xE0 and 3) or (b >= 0xC0 and 2) or 1;
end
M.clen = clen;

-- The code point of the UTF-8 character at i in s, and its length.
local function decode(s, i)
    local b = s:byte(i);
    local n = clen(b);
    if n == 1 then return (b < 0x80) and b or 0xFFFD, 1; end
    local cp = bit and bit.band(b, (n == 2 and 0x1F) or (n == 3 and 0x0F) or 0x07)
        or b % ((n == 2 and 0x20) or (n == 3 and 0x10) or 0x08);
    for k = 1, n - 1 do
        local c = s:byte(i + k);
        if not c or c < 0x80 or c > 0xBF then return 0xFFFD, 1; end   -- broken: one byte at a time
        cp = cp * 64 + (c - 0x80);
    end
    return cp, n;
end
M.decode = decode;

-- ---------------------------------------------------------------- places

---The caret nearest x in a row (x from the log's left edge, as the row's pieces' x are).
---@param row table A row from layout.wrap (pieces with t, x, o; the row's own o).
---@param x number
---@param measure function measure(text) -> width
function M.caretAt(row, x, measure)
    if #row == 0 then return row.o or 0; end
    local first = row[1];
    if x <= first.x then return first.o; end
    for _, p in ipairs(row) do
        local w = measure(p.t);
        if x < p.x + w then
            if x <= p.x then return p.o; end
            -- inside this piece: before the character x falls in the first half of, after it otherwise
            local i, at = 1, p.x;
            while i <= #p.t do
                local n = clen(p.t:byte(i));
                local cw = measure(p.t:sub(i, i + n - 1));
                if x < at + cw / 2 then return p.o + i - 1; end
                at = at + cw;
                i = i + n;
            end
            return p.o + #p.t;
        end
    end
    local last = row[#row];
    return last.o + #last.t;
end

---The first and last row of a line a caret falls on, and whether it is on a row at all.
---@return number row The row index (1-based) the caret sits on.
function M.rowOf(rows, c)
    for r = #rows, 1, -1 do
        if c >= (rows[r].o or 0) then return r; end
    end
    return 1;
end

-- Characters that make up a word (letters, digits and anything not ASCII, so Japanese runs count).
local function wordy(s, i)
    local b = s:byte(i);
    if not b then return false; end
    if b >= 0x80 then return true; end
    local ch = string.char(b);
    return ch:find('[%w_\'%-]') ~= nil;
end

---The word around a caret in text (a double-click): carets a, b. On a space or a mark: that one character.
function M.word(text, c)
    local n = #text;
    if n == 0 then return 0, 0; end
    -- the character under the caret: the one after it, or the one before at the end
    local i = math.min(c + 1, n);
    while i > 1 and text:byte(i) >= 0x80 and text:byte(i) < 0xC0 do i = i - 1; end
    if not wordy(text, i) then
        return i - 1, i - 1 + clen(text:byte(i));
    end
    local a = i;
    while a > 1 do
        local j = a - 1;
        while j > 1 and text:byte(j) >= 0x80 and text:byte(j) < 0xC0 do j = j - 1; end
        if not wordy(text, j) then break; end
        a = j;
    end
    local b = i;
    while b <= n and wordy(text, b) do b = b + clen(text:byte(b)); end
    return a - 1, b - 1;
end

---True when place p comes before place q.
function M.before(p, q)
    if p.line.id ~= q.line.id then return (p.line.id or 0) < (q.line.id or 0); end
    return p.c < q.c;
end

---The selection's two ends in order (first, last), or nil when nothing is selected.
function M.span(sel)
    if not sel or not sel.a or not sel.b then return nil; end
    local a, b = sel.a, sel.b;
    if M.before(b, a) then a, b = b, a; end
    if a.line == b.line and a.c == b.c then return nil; end
    return a, b;
end

---The part of a line a selection covers: carets a, b, or nil.
function M.lineRange(sel, line)
    local first, last = M.span(sel);
    if not first then return nil; end
    local id = line.id or 0;
    if id < (first.line.id or 0) or id > (last.line.id or 0) then return nil; end
    local whole = (line.tsLen or 0) + #(line.plain or '');
    local a = (line == first.line) and first.c or 0;
    local b = (line == last.line) and last.c or whole;
    if b <= a then return nil; end
    return a, b;
end

---Where a line sits in a view (by id; views are in id order), or nil.
function M.indexOf(view, line)
    local lo, hi = 1, #view;
    local id = line.id or 0;
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2);
        local v = view[mid].id or 0;
        if v == id then return mid; end
        if v < id then lo = mid + 1; else hi = mid - 1; end
    end
    return nil;
end

-- ---------------------------------------------------------------- copying

---The text of part of a line, as plain text.
---@param line table A line (plain, tsLen).
---@param a number|nil From caret (nil: the start).
---@param b number|nil To caret (nil: the end).
---@param opts table|nil { timestamps = true: start with the line's timestamp, tsOf = fn(line) -> '[12:57] ' }
function M.lineText(line, a, b, opts)
    local ts = line.tsLen or 0;
    local plain = line.plain or '';
    a, b = a or 0, b or (ts + #plain);
    local text = plain:sub(math.max(0, a - ts) + 1, math.max(0, b - ts));
    if opts and opts.timestamps and opts.tsOf and (a == 0 or a < ts) and b > a then
        text = opts.tsOf(line) .. text;
    end
    return text;
end

---The text a selection covers in a view, one line of the log to a line of text.
function M.selectionText(view, sel, opts)
    local first, last = M.span(sel);
    if not first then return ''; end
    local i0, i1 = M.indexOf(view, first.line), M.indexOf(view, last.line);
    if not i0 or not i1 then return ''; end
    local out = {};
    for n = i0, i1 do
        local line = view[n];
        local a, b = M.lineRange(sel, line);
        if a then out[#out + 1] = M.lineText(line, a, b, opts); end
    end
    return table.concat(out, '\n');
end

---Whole lines as text (Copy line, Copy tab).
function M.linesText(lines, opts)
    local out = {};
    for k, line in ipairs(lines) do out[k] = M.lineText(line, nil, nil, opts); end
    return table.concat(out, '\n');
end

-- ---------------------------------------------------------------- pasting

-- Letters with accents, to the plain letters (FFXI's text has none of them).
-- U+00C0..U+00FF ('.' = left as it is, '?' = in MULTI)
local LATIN1 = 'AAAAAA?CEEEEIIIIDNOOOOO.OUUUUY??aaaaaa?ceeeeiiiidnooooo.ouuuuy?y';
-- U+0100..U+017F
local LATINA = 'AaAaAa' .. 'CcCcCcCc' .. 'DdDd' .. 'EeEeEeEeEe' .. 'GgGgGgGg' .. 'HhHh' .. 'IiIiIiIiIi' .. '??'
    .. 'Jj' .. 'Kkk' .. 'LlLlLlLlLl' .. 'NnNnNnnNn' .. 'OoOoOo' .. '??' .. 'RrRrRr' .. 'SsSsSsSs' .. 'TtTtTt'
    .. 'UuUuUuUuUuUu' .. 'Ww' .. 'Yy' .. 'Y' .. 'ZzZzZz' .. 's';
M.LATIN1, M.LATINA = LATIN1, LATINA;

-- Characters turned into plain ones.
local MULTI = {
    [0xC6] = 'AE', [0xDE] = 'Th', [0xDF] = 'ss', [0xE6] = 'ae', [0xFE] = 'th',
    [0x132] = 'IJ', [0x133] = 'ij', [0x152] = 'OE', [0x153] = 'oe',
    -- quotes, dashes and marks from word processors and web pages
    [0x2018] = "'", [0x2019] = "'", [0x201A] = "'", [0x201B] = "'", [0x2032] = "'", [0x00B4] = "'",
    [0x201C] = '"', [0x201D] = '"', [0x201E] = '"', [0x201F] = '"', [0x2033] = '"',
    [0x2010] = '-', [0x2011] = '-', [0x2012] = '-', [0x2013] = '-', [0x2014] = '-', [0x2015] = '-', [0x2212] = '-',
    [0x2026] = '...', [0x2022] = '*', [0x2023] = '*', [0x2043] = '-', [0x00B7] = '.',
    [0x00AB] = '<<', [0x00BB] = '>>', [0x2039] = '<', [0x203A] = '>', [0x00A1] = '!', [0x00BF] = '?',
    [0x2122] = 'TM', [0x00A9] = '(c)', [0x00AE] = '(R)', [0x20AC] = 'EUR',
};

-- Characters that become a plain space: tabs, line breaks, and the other spaces.
local function spacey(cp)
    return cp == 0x09 or cp == 0x0A or cp == 0x0D or cp == 0xA0 or (cp >= 0x2000 and cp <= 0x200A)
        or cp == 0x2028 or cp == 0x2029 or cp == 0x202F or cp == 0x205F;
end

-- Characters dropped: control codes (the game's own codes among them), invisible marks, private-use
-- characters (other tools' icons) and anything past U+FFFF (emoji), which Shift-JIS can't hold.
local function dropped(cp)
    return cp < 0x20 or cp == 0x7F or (cp >= 0x80 and cp <= 0x9F) or cp == 0xAD
        or (cp >= 0x200B and cp <= 0x200F) or (cp >= 0x202A and cp <= 0x202E) or (cp >= 0x2060 and cp <= 0x206F)
        or cp == 0xFEFF or (cp >= 0xFE00 and cp <= 0xFE0F) or (cp >= 0xE000 and cp <= 0xF8FF)
        or (cp >= 0xD800 and cp <= 0xDFFF) or cp == 0xFFFD or cp > 0xFFFF;
end

---Makes text safe for FFXI's chat line: one line, no control codes, and only characters the game can send.
---@param text string UTF-8 text (from the clipboard).
---@param canEncode function|nil canEncode(char) -> true when the game can send that (non-ASCII) character.
---@return string text
---@return number changed How many characters were changed or dropped.
function M.sanitize(text, canEncode)
    text = text or '';
    local out, i, n, changed = {}, 1, #text, 0;
    local lastCR = false;
    while i <= n do
        local cp, len = decode(text, i);
        local ch = text:sub(i, i + len - 1);
        if cp == 0x0A and lastCR then
            -- CR LF: one space for both
            changed = changed + 1;
        elseif spacey(cp) then
            out[#out + 1] = ' ';
            if cp ~= 0x20 then changed = changed + 1; end
        elseif dropped(cp) then
            changed = changed + 1;
        elseif cp < 0x80 then
            out[#out + 1] = ch;
        elseif MULTI[cp] then
            out[#out + 1] = MULTI[cp];
            changed = changed + 1;
        else
            local fold;
            if cp >= 0xC0 and cp <= 0xFF then
                fold = LATIN1:sub(cp - 0xBF, cp - 0xBF);
            elseif cp >= 0x100 and cp <= 0x17F then
                fold = LATINA:sub(cp - 0xFF, cp - 0xFF);
            end
            if fold and fold ~= '.' and fold ~= '?' then
                out[#out + 1] = fold;
                changed = changed + 1;
            elseif canEncode == nil or canEncode(ch) then
                out[#out + 1] = ch;
            else
                changed = changed + 1;
            end
        end
        lastCR = cp == 0x0D;
        i = i + len;
    end
    return table.concat(out), changed;
end

-- Words before an item's name in the game's lines ("You obtain a Potion.", "Pal finds 3 Arrows.").
local ITEM_VERBS = { 'obtains? ', 'receives? ', 'finds? ', 'buys? ', 'sells? ', 'trades? ' };

---Where items may be named in a line's plain text: { a, b, name } (bytes a .. b, 0-based, b past the end).
---An auto-translate link ({Name}) and what follows "obtain(s) a", "find(s) 3", ... up to . ! or ,.
function M.itemSpans(plain)
    local out = {};
    plain = plain or '';
    for a, name, b in plain:gmatch('(){([^{}]+)}()') do
        out[#out + 1] = { a = a - 1, b = b - 1, name = name };
    end
    for _, v in ipairs(ITEM_VERBS) do
        local p = 1;
        while true do
            local s, e = plain:find(v, p);
            if not s then break; end
            if s == 1 or plain:sub(s - 1, s - 1) == ' ' then
                local rest = plain:sub(e + 1);
                local art = rest:match('^an? ') or rest:match('^the ') or rest:match('^%d+ ') or '';
                local name = rest:sub(#art + 1):match('^([^%.!,{}]+)[%.!,]');
                if name and #name <= 40 then
                    local a = e + #art;
                    out[#out + 1] = { a = a, b = a + #name, name = name };
                end
            end
            p = e + 1;
        end
    end
    return out;
end

return M;
