--[[
* XIHQ - the game's own characters past Windows' Shift-JIS (code page 932). FFXI's text is Shift-JIS plus
* codes CP932 leaves empty, which Windows turns into "・": the curly quotes and dashes of English text
* (87 B0..BE), Windows-1252's symbols, Latin-1 and half-width kana (85 40..DE), and accented capitals and
* small letters again (88 40..7F). From the game's tables as POLUtils (PlayOnline.FFXI) has them.
* Pure Lua: the CP932 conversion is passed in.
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
            local cp = M.MAP[b * 256 + s:byte(i + 1)];
            if cp then
                if i > from then out[#out + 1] = convert(s:sub(from, i - 1)); end
                out[#out + 1] = M.utf8(cp);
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

return M;
