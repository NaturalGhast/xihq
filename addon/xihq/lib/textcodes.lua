--[[
* XIHQ - the game's text codes and how many bytes each one takes, in one place for every reader of the
* game's text (chat lines, the talk box, event choices, the casket's hints).
*
* Read from the client's own text: every zone's dialogue file of the retail client (149 files, 1.48 million
* messages, December 2026), each code's bytes checked against what follows it (tools/gen_textcodes.py; the
* table it checks is tests/fixtures/retail_textcodes.lua). A code missing here was a stray glyph in a
* player's log (7F 38 lo hi, Rhapsodies' Iroha): rerun the tool after a game update.
*
* Lengths are the whole code, its first byte included:
*   01 n ...        a named thing (an item, a key item, a zone...): 2 + n
*   02 x y, 03 x y  where a cutscene's narration box sits (the nations' opening narration)
*   04-06, 0A, 0C, 0D-1D  a value from the event (a number, a [a/b] choice, a name from a list)
*   07 a line break, 08 the player's name, 09 the speaker's, 0B the options start, 00 the end
*   1E n, 1F n      a colour
*   7F nn           a text-box code: 7F 31 waits for a key, 7F 33 / 7F 85 / 7F 93 take nothing more,
*                   7F 34 n / 35 n / 36 n a time, 7F 38 lo hi a longer time; every 7F 80-FF takes one byte
*                   (its value slot) but 85 and 93
*   EF n            an icon (elements, the auto-translate braces)
*   FD .. FD        an auto-translate phrase
--]]

local M = {};

M.LOW = {
    [0x00] = 1, [0x02] = 3, [0x03] = 3, [0x04] = 2, [0x05] = 2, [0x06] = 2, [0x07] = 1, [0x08] = 1,
    [0x09] = 1, [0x0A] = 2, [0x0B] = 1, [0x0C] = 2,
    [0x1E] = 2, [0x1F] = 2,
};
for b = 0x0D, 0x1D do M.LOW[b] = 2; end

M.SEVEN_F = { [0x31] = 2, [0x33] = 2, [0x34] = 3, [0x35] = 3, [0x36] = 3, [0x38] = 4, [0x85] = 2, [0x93] = 2 };

---How many bytes 7F nn takes in all.
function M.len7F(nn)
    if nn == nil then return 1; end
    return M.SEVEN_F[nn] or (nn >= 0x80 and 3) or 2;
end

---Whether 7F nn is one the client's text is known to use (the rest are guessed at by the rule above).
function M.known7F(nn)
    return M.SEVEN_F[nn] ~= nil or (nn ~= nil and nn >= 0x80 and nn <= 0xB4);
end

local function isLead(b) return (b >= 0x81 and b <= 0x9F) or (b >= 0xE0 and b <= 0xFC); end
M.isLead = isLead;

---The length of the code at raw's byte i (1-based), or nil when the byte there is no code. Never past the end.
function M.len(raw, i)
    local b = raw:byte(i);
    if not b then return nil; end
    local n = #raw - i + 1;
    local L;
    if b == 0x7F then
        L = M.len7F(raw:byte(i + 1));
    elseif b == 0x01 then
        L = 2 + (raw:byte(i + 1) or 0);
    elseif b == 0xEF then
        L = 2;
    elseif b == 0xFD then
        local close = raw:find('\253', i + 1, true);
        L = close and (close - i + 1) or n;
    elseif b < 0x20 then
        L = M.LOW[b] or 1;
    else
        return nil;
    end
    return math.min(L, n);
end

---The words of a line with every code taken out (with its bytes): line breaks (07, 0A, 0D) as '\n'. For
---readers that only want the words (the casket's hints, the test driver's waits).
function M.strip(raw)
    if type(raw) ~= 'string' then return ''; end
    local out, i, n = {}, 1, #raw;
    while i <= n do
        local b = raw:byte(i);
        if b == 0x07 or b == 0x0A or b == 0x0D then
            out[#out + 1] = '\n';
            i = i + 1;
        elseif b == 0x7F or b == 0xEF or b == 0xFD or b == 0x1E or b == 0x1F or b == 0x02 or b == 0x03 then
            i = i + M.len(raw, i);
        elseif b < 0x20 then
            i = i + 1;
        elseif isLead(b) and i < n then
            out[#out + 1] = raw:sub(i, i + 1);
            i = i + 2;
        else
            out[#out + 1] = string.char(b);
            i = i + 1;
        end
    end
    return table.concat(out);
end

return M;
