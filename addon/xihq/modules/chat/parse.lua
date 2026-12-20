--[[
* XIHQ - turns a game chat line (Shift-JIS bytes with the game's control codes) into coloured runs.
* Pure Lua: the Shift-JIS to UTF-8 conversion is passed in, so tests can run it outside the game.
*
* Codes handled:
*   1E nn   colour from table 1 (1E 01 = back to the line's colour)
*   1F nn   colour from table 2 (a chat mode's colour)
*   EF 1F..26  element icons; EF 27 / EF 28 the auto-translate braces; other EF nn (a mentor's flag) dropped
*   FD .. FD   an unexpanded auto-translate phrase (6 bytes)
*   7F nn   text-box control codes, dropped with the bytes they take (lib/textcodes: 7F 34 / 35 / 36 n,
*           7F 38 lo hi as Iroha's farewell in Rhapsodies has, one byte after 7F 80-FF but 85 and 93)
*   02 x y, 03 x y  a cutscene narration box's place (dropped, with its two bytes)
*   07, 0A, 0D line breaks
--]]

local textcodes = require('lib.textcodes');

local M = {};

local elements = {
    [0x1F] = 'Fire', [0x20] = 'Ice', [0x21] = 'Wind', [0x22] = 'Earth',
    [0x23] = 'Lightning', [0x24] = 'Water', [0x25] = 'Light', [0x26] = 'Dark',
};

local function isLead(b)
    return (b >= 0x81 and b <= 0x9F) or (b >= 0xE0 and b <= 0xFC);
end

local identity = function (s) return s; end

-- Text-box codes (7F nn): how many bytes follow each comes from lib/textcodes (the client's own text).

---Parses a raw line.
---@param raw string The message bytes.
---@param to_utf8 function|nil Converts a Shift-JIS run to UTF-8.
---@return table segments { { t = text, c1 = n | nil, c2 = n | nil }, ... }
---@return string plain All the text with no codes, as UTF-8.
function M.parse(raw, to_utf8)
    to_utf8 = to_utf8 or identity;
    local segs, buf = {}, {};
    local c1, c2 = nil, nil;
    local n, i = #raw, 1;

    local function flush()
        if #buf == 0 then return; end
        local t = to_utf8(table.concat(buf));
        buf = {};
        if t == '' then return; end
        local last = segs[#segs];
        if last and last.c1 == c1 and last.c2 == c2 then
            last.t = last.t .. t;
        else
            segs[#segs + 1] = { t = t, c1 = c1, c2 = c2 };
        end
    end
    -- Text we make ourselves (already UTF-8 / ASCII) goes in as its own run.
    local function literal(s)
        flush();
        local last = segs[#segs];
        if last and last.c1 == c1 and last.c2 == c2 then
            last.t = last.t .. s;
        else
            segs[#segs + 1] = { t = s, c1 = c1, c2 = c2 };
        end
    end

    while i <= n do
        local b = raw:byte(i);
        local nx = raw:byte(i + 1);
        if b == 0x1E and nx then
            flush();
            if nx == 0x01 then c1, c2 = nil, nil; else c1, c2 = nx, nil; end
            i = i + 2;
        elseif b == 0x1F and nx then
            flush();
            c1, c2 = nil, nx;
            i = i + 2;
        elseif b == 0xEF and nx then   -- an icon, whatever its byte (a mentor's flag is EF 43): never a character
            if nx == 0x27 then literal('{');
            elseif nx == 0x28 then literal('}');
            elseif elements[nx] then literal('[' .. elements[nx] .. ']'); end
            i = i + 2;
        elseif b == 0xFD then
            -- An auto-translate phrase the game didn't expand: FD tt xx xx xx FD.
            local close = raw:find('\xFD', i + 1, true);
            literal('{?}');
            i = close and close + 1 or n + 1;
        elseif b == 0x7F or b == 0x02 or b == 0x03 then
            i = i + textcodes.len(raw, i);
        elseif b == 0x07 or b == 0x0A or b == 0x0D then
            literal('\n');
            i = i + 1;
            -- CR LF counts once.
            if b == 0x0D and raw:byte(i) == 0x0A then i = i + 1; end
        elseif isLead(b) and nx then
            buf[#buf + 1] = raw:sub(i, i + 1);
            i = i + 2;
        elseif b < 0x20 then
            i = i + 1;
        else
            buf[#buf + 1] = string.char(b);
            i = i + 1;
        end
    end
    flush();

    -- Drop line breaks at the very end (the game ends some lines with one).
    while #segs > 0 do
        local last = segs[#segs];
        local trimmed = last.t:gsub('\n+$', '');
        if trimmed == '' then
            segs[#segs] = nil;
        else
            last.t = trimmed;
            break;
        end
    end

    local plain = {};
    for k, s in ipairs(segs) do plain[k] = s.t; end
    return segs, table.concat(plain);
end

return M;
