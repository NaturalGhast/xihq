--[[
* XIHQ - a Treasure Casket's lock: the hints the game gives (examining the lock, a wrong guess, a thief's
* tools) read from its lines, and the combinations they leave (10 to 99).
*
* The lines are the zones' own (their dialogue files, from PLAYER_OBTAINS_TEMP_ITEM + 7 on, as the server's
* scripts/globals/caskets.lua sends them):
*   "You have a hunch that the lock's combination is greater than 45."   (a wrong guess of 45: and not 45)
*   "You have a hunch that the combination is greater than 31 and less than 58."   (a hint, Thief's Tools:
*        the server's range can be the answer itself at 10 and 99, so both ends are kept)
*   "... the combination is less than N." / "... greater than N."
*   "... the first digit is even." / "... the second digit is odd."
*   "... the first digit is 3, 4, or 5." / "... the second digit is 7, 8, or 9."
*   "... one of the two digits is 4."
*   "It appears that the correct combination was 45." / "... succeeded in opening the lock!" /
*   "... failed to open the lock."   (the lock is done with)
--]]

local M = {};

M.LO, M.HI = 10, 99;

local function digits(n) return math.floor(n / 10), n % 10; end

---What a line says about the lock: a hint { kind, ... }, { kind = 'done' }, or nil when it is not the lock's.
function M.parse(line)
    if type(line) ~= 'string' then return nil; end
    -- the line's own codes with their bytes (colours, the log's ends: lib/textcodes) and anything past ASCII
    -- left out
    local s = require('lib.textcodes').strip(line):gsub('[%z\1-\31\127-\255]', ''):lower();
    if s:find('correct combination was', 1, true) or s:find('succeeded in opening the lock', 1, true)
        or s:find('failed to open the lock', 1, true) then
        return { kind = 'done', text = line };
    end
    if not s:find('you have a hunch that', 1, true) then
        if s:find('unable to glean anything', 1, true) then return { kind = 'none', text = line }; end
        return nil;
    end
    local a, b = s:match("combination is greater than (%d+) and less than (%d+)");
    if a then return { kind = 'range', lo = tonumber(a), hi = tonumber(b), text = line }; end
    local way, n = s:match('combination is (%a+) than (%d+)');
    if way == 'greater' or way == 'less' then
        if s:find('lock.-combination is') then   -- a wrong guess: "the lock's combination is ..."
            return { kind = 'guess', guess = tonumber(n), more = way == 'greater', text = line };
        end
        return { kind = 'bound', n = tonumber(n), more = way == 'greater', text = line };
    end
    local which, parity = s:match('the (%a+) digit is (%a+)');
    if (which == 'first' or which == 'second') and (parity == 'even' or parity == 'odd') then
        return { kind = 'parity', first = which == 'first', odd = parity == 'odd', text = line };
    end
    local x, y, z;
    which, x, y, z = s:match('the (%a+) digit is (%d), (%d), or (%d)');
    if which == 'first' or which == 'second' then
        return { kind = 'digits', first = which == 'first', set = { tonumber(x), tonumber(y), tonumber(z) }, text = line };
    end
    n = s:match('one of the two digits is (%d)');
    if n then return { kind = 'either', d = tonumber(n), text = line }; end
    return nil;
end

---Whether combination c fits a hint.
function M.fits(c, h)
    local d1, d2 = digits(c);
    local k = h.kind;
    if k == 'range' then return c >= h.lo and c <= h.hi; end
    if k == 'guess' then return c ~= h.guess and ((h.more and c > h.guess) or (not h.more and c < h.guess)); end
    if k == 'bound' then return (h.more and c > h.n) or (not h.more and c < h.n); end
    if k == 'parity' then
        local d = h.first and d1 or d2;
        return (d % 2 == 1) == h.odd;
    end
    if k == 'digits' then
        local d = h.first and d1 or d2;
        for _, v in ipairs(h.set) do if v == d then return true; end end
        return false;
    end
    if k == 'either' then return d1 == h.d or d2 == h.d; end
    return true;
end

---The combinations left by the hints: { [c] = true } for c in 10..99, and how many.
function M.left(hints)
    local out, n = {}, 0;
    for c = M.LO, M.HI do
        local ok = true;
        for _, h in ipairs(hints or {}) do
            if not M.fits(c, h) then ok = false; break; end
        end
        if ok then out[c], n = true, n + 1; end
    end
    return out, n;
end

-- ---------------------------------------------------------------- the casket being worked on

M.hints = {};       -- the hints for the lock now
M.key = nil;        -- which casket they are for (zone and entity index)
M.at = nil;         -- where it stands (a new casket can take a despawned one's index)
M.chances = nil;    -- its chances when last seen, less those spent since
M.CASKET = 'Treasure Casket';
M.where = function () return nil; end   -- set by XIHQ: the zone, the player's target (index, name), where it is

-- Lines only a spent chance gives (a wrong guess, examining the lock). A range can be a Thief's Tools' (free).
M.SPENDS = { guess = true, parity = true, digits = true, either = true };

---The casket the hints are for: a new one starts afresh (hints read before any was known are its own).
---A casket in the same index is new when it stands elsewhere, or has more chances than the last one had left.
function M.track(zone, index, chances, at)
    local key = tostring(zone) .. ':' .. tostring(index);
    local fresh = (M.key ~= nil and key ~= M.key)
        or (at ~= nil and M.at ~= nil and at ~= M.at)
        or (chances ~= nil and M.chances ~= nil and chances > M.chances);
    if fresh then M.hints, M.at, M.chances = {}, nil, nil; end
    M.key = key;
    if at ~= nil then M.at = at; end
    if chances ~= nil then M.chances = chances; end
end

---Forgets the lock (it was opened or failed, or its casket left).
function M.forget() M.hints, M.key, M.at, M.chances = {}, nil, nil, nil; end

---A line of the game's: kept when it is the lock's (for the casket targeted, when one is).
function M.line(text)
    local h = M.parse(text);
    if not h then return nil; end
    local ok, zone, index, name, at = pcall(M.where);
    if ok and index and name == M.CASKET then M.track(zone, index, nil, at); end
    if h.kind == 'done' then M.forget(); return h; end
    if h.kind ~= 'none' then M.hints[#M.hints + 1] = h; end
    if M.SPENDS[h.kind] and M.chances then M.chances = M.chances - 1; end
    return h;
end

return M;
