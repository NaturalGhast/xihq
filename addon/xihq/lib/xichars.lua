--[[
* XIHQ - the game's own characters past Windows' Shift-JIS (code page 932). FFXI's text is Shift-JIS plus
* codes CP932 leaves empty, which Windows turns into "・": the curly quotes and dashes of English text
* (87 B0..BE), Windows-1252's symbols, Latin-1 and half-width kana (85 40..DE), and accented capitals and
* small letters again (88 40..7F). From the game's tables as POLUtils (PlayOnline.FFXI) has them.
* Pure Lua: the CP932 conversion is passed in.
*
* M.mend and M.fold make any text drawable: Shift-JIS left in it (Ashita's resource text: item and key item
* names and descriptions) decoded, and the characters XIHQ's fonts lack as their plain forms.
--]]

local M = {};

-- Windows-1252's 0x80..0x9F (nil: none there).
local CP1252 = {
    [0x80] = 0x20AC, [0x82] = 0x201A, [0x83] = 0x0192, [0x84] = 0x201E, [0x85] = 0x2026, [0x86] = 0x2020,
    [0x87] = 0x2021, [0x88] = 0x02C6, [0x89] = 0x2030, [0x8A] = 0x0160, [0x8B] = 0x2039, [0x8C] = 0x0152,
    [0x8E] = 0x017D, [0x91] = 0x2018, [0x92] = 0x2019, [0x93] = 0x201C, [0x94] = 0x201D, [0x95] = 0x2022,
    [0x96] = 0x2013, [0x97] = 0x2014, [0x98] = 0x02DC, [0x99] = 0x2122, [0x9A] = 0x0161, [0x9B] = 0x203A,
    [0x9C] = 0x0153, [0x9E] = 0x017E, [0x9F] = 0x0178,
};

-- code (lead * 256 + trail) -> Unicode code point
M.MAP = {};
local function run(from, to, cp) for c = from, to do M.MAP[c] = cp + (c - from); end end
for b = 0x80, 0x9F do M.MAP[0x8540 + b - 0x80] = CP1252[b]; end   -- 85 40..5F: Windows-1252 0x80..0x9F
run(0x8560, 0x857F, 0x00A0);   -- Latin-1  ¡ ¢ £ ... ¿
run(0x8580, 0x859E, 0xFF61);   -- half-width kana
run(0x859F, 0x85DE, 0x00C0);   -- Latin-1 À ... ÿ
for b = 0x91, 0x9F do M.MAP[0x87B0 + b - 0x91] = CP1252[b]; end   -- 87 B0..BE: ‘ ’ “ ” • – — ˜ ™ š › œ ž Ÿ
run(0x8840, 0x887F, 0x00C0);   -- Latin-1 À ... ÿ

-- Codes drawn as text: the element icons of item descriptions (EF 1F..26: "Fire+20"), the auto-translate
-- braces, and the campaign medals' mark (87 93, CP932's ∮: the game draws its own picture there).
M.TEXT = {
    [0xEF1F] = 'Fire', [0xEF20] = 'Ice', [0xEF21] = 'Wind', [0xEF22] = 'Earth',
    [0xEF23] = 'Lightning', [0xEF24] = 'Water', [0xEF25] = 'Light', [0xEF26] = 'Dark',
    [0xEF27] = '{', [0xEF28] = '}',
    [0x8793] = '',
};

---A code point as UTF-8.
function M.utf8(cp)
    if cp < 0x80 then return string.char(cp); end
    if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40); end
    if cp < 0x10000 then
        return string.char(0xE0 + math.floor(cp / 0x1000), 0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40);
    end
    return string.char(0xF0 + math.floor(cp / 0x40000), 0x80 + math.floor(cp / 0x1000) % 0x40,
        0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40);
end

local function isLead(b) return (b >= 0x81 and b <= 0x9F) or (b >= 0xE0 and b <= 0xFC); end

---Shift-JIS to UTF-8: runs CP932 knows go through convert, the game's own codes come from M.MAP.
---@param s string
---@param convert function CP932 run -> UTF-8
function M.decode(s, convert)
    if s == nil or s == '' then return s or ''; end
    local out, from, i, n = {}, 1, 1, #s;
    while i <= n do
        local b = s:byte(i);
        if isLead(b) and i < n then
            local code = b * 256 + s:byte(i + 1);
            local t = M.TEXT[code];
            local cp = not t and M.MAP[code];
            if t or cp then
                if i > from then out[#out + 1] = convert(s:sub(from, i - 1)); end
                out[#out + 1] = t or M.utf8(cp);
                from = i + 2;
            end
            i = i + 2;
        else
            i = i + 1;
        end
    end
    if from == 1 then return convert(s); end
    if from <= n then out[#out + 1] = convert(s:sub(from)); end
    return table.concat(out);
end

-- ---------------------------------------------------------------- text as it is drawn

-- The length of the UTF-8 character (past ASCII) at i, or nil when none starts there.
local function seqLen(s, i, n)
    local b = s:byte(i);
    local len;
    if b >= 0xC2 and b <= 0xDF then len = 2;
    elseif b >= 0xE0 and b <= 0xEF then len = 3;
    elseif b >= 0xF0 and b <= 0xF4 then len = 4;
    else return nil; end
    if i + len - 1 > n then return nil; end
    for k = 1, len - 1 do
        local c = s:byte(i + k);
        if c < 0x80 or c > 0xBF then return nil; end
    end
    local c = s:byte(i + 1);
    if (b == 0xE0 and c < 0xA0) or (b == 0xED and c > 0x9F) or (b == 0xF0 and c < 0x90)
        or (b == 0xF4 and c > 0x8F) then return nil; end
    return len;
end

---Whether s is well-formed UTF-8.
function M.isUtf8(s)
    local i, n = 1, #s;
    while i <= n do
        if s:byte(i) < 0x80 then
            i = i + 1;
        else
            local len = seqLen(s, i, n);
            if not len then return false; end
            i = i + len;
        end
    end
    return true;
end

---UTF-8 text with the game's Shift-JIS in it (a resource's name, or one put in XIHQ's own text): UTF-8
---characters kept, the bytes left decoded as Shift-JIS (a lead's second byte may be ASCII). Shift-JIS whose
---pairs read as UTF-8 too (kanji, half-width kana) can come out wrong: not in English text.
---@param decode function Shift-JIS -> UTF-8 (encoding.sjis_to_utf8)
function M.mend(s, decode)
    if type(s) ~= 'string' or not s:find('[\128-\255]') or M.isUtf8(s) then return s; end
    local out, sj, i, n = {}, {}, 1, #s;
    local function flush()
        if #sj > 0 then out[#out + 1] = decode(table.concat(sj)); sj = {}; end
    end
    while i <= n do
        local b = s:byte(i);
        local len = b >= 0x80 and seqLen(s, i, n);
        if b < 0x80 or len then
            len = len or 1;
            flush();
            out[#out + 1] = s:sub(i, i + len - 1);
            i = i + len;
        else
            local k = (isLead(b) and i < n) and 2 or 1;
            sj[#sj + 1] = s:sub(i, i + k - 1);
            i = i + k;
        end
    end
    flush();
    return table.concat(out);
end

---A name or line as a list or a title shows it: its first letter a capital. The client's files hold the
---in-sentence form ("job gesture: summoner"); proper nouns are already capitals; nothing else is touched.
function M.capFirst(s)
    return (tostring(s or ''):gsub('^(%l)', string.upper));
end

-- Words a line of the game's text never ends on: the line goes on below.
local GOES_ON = {};
for w in ('of the to a an with in from for and by that is be been or as at on into its their your this these ' ..
    'when while than which who whose can may will'):gmatch('%S+') do GOES_ON[w] = true; end

---An item's description as its lines: the game wraps its text at the window's width ("Resistance to current" /
---"avatar's element +20"), so a line that goes on (the next starts in lower case, or this one ends on a comma or
---a word like "of" or "the") is joined to the next. Each line's first letter a capital (capFirst). Blank lines go.
function M.unwrap(text)
    local out = {};
    for line in (tostring(text or '') .. '\n'):gmatch('(.-)\r?\n') do
        local s = line:gsub('^%s+', ''):gsub('%s+$', '');
        if s ~= '' then
            local prev = out[#out];
            local last = prev and (prev:match('(%S+)$') or ''):lower();
            if prev and (s:match('^%l') or prev:match(',$') or GOES_ON[last]) then
                out[#out] = prev .. ' ' .. s;
            else
                out[#out + 1] = s;
            end
        end
    end
    for i, l in ipairs(out) do out[i] = M.capFirst(l); end
    return out;
end

---Characters XIHQ's typefaces lack (Segoe UI and FFXIV's alike) as their plain forms: full-width letters,
---digits and signs as ASCII ("（" "～"), the full-width space as a space, "・" as "·".
function M.fold(s)
    if type(s) ~= 'string' or not s:find('[\227\239]') then return s; end
    s = s:gsub('\239([\188\189])([\128-\191])', function (a, b)
        local cp = 0xFF00 + (a:byte() - 0xBC) * 64 + (b:byte() - 0x80);
        if cp < 0xFF01 or cp > 0xFF5E then return nil; end
        return string.char(cp - 0xFEE0);
    end);
    s = s:gsub('\227\128\128', ' ');
    return (s:gsub('\227\131\187', '\194\183'));
end

return M;
