--[[
* XIHQ - auto-translate phrases for the input line: the game's own list, read from its file, offered as
* you type, and sent as the game's codes.
*
* The file (ROM\76\23.DAT, English) is plain: one block a category, then the Japanese ones (left out):
*   02 02 GG 00              the category's id
*   32 bytes                 its name in brackets, 32 bytes its plain name (zero-padded)
*   u32 count, u32 size      how many phrases follow, and their bytes
*   then each phrase:        02 02 GG II, a length byte, the text with a zero at its end
* A phrase is sent as FD 02 02 GG II FD in the line; in what you type it is {its text}.
*
* Pure Lua, so tests can load it (the file is read by whoever calls parse).
--]]

local M = {};

M.FILE = 'ROM\\76\\23.DAT';
M.MAX = 40;   -- matches offered at most

local function u32(s, o)
    local a, b, c, d = s:byte(o, o + 3);
    return a + b * 256 + c * 65536 + d * 16777216;
end

---The phrases in the file's bytes.
---@param s string The file.
---@param toUtf8 function|nil Shift-JIS to UTF-8 (the text as it is when nil).
---@param clean function|nil What the input line makes of a text (also looked up when sending).
---@param resolve function|nil code -> the game's text for a phrase naming another table's entry (Shift-JIS);
---those are left out without it.
---@return table db { cats = { { g, name, items } }, list = { entry }, byText = { lower text = entry } }
function M.parse(s, toUtf8, clean, resolve)
    local db = { cats = {}, list = {}, byText = {} };
    if type(s) ~= 'string' then return db; end
    local function conv(t)
        if toUtf8 then
            local ok, u = pcall(toUtf8, t);
            if ok and type(u) == 'string' then return u; end
        end
        return t;
    end
    local n, o = #s, 1;
    while o + 75 <= n do
        local b1, b2, g = s:byte(o, o + 2);
        if b1 ~= 2 or b2 ~= 2 then break; end   -- the Japanese blocks start
        local size = u32(s, o + 72);
        local e = o + 76 + size;
        if e - 1 > n then break; end
        local cat = { g = g, name = conv((s:sub(o + 36, o + 67):gsub('%z.*$', ''))), items = {} };
        db.cats[#db.cats + 1] = cat;
        local p = o + 76;
        while p + 4 < e do
            local len = s:byte(p + 4);
            local code = '\253' .. s:sub(p, p + 3) .. '\253';
            local raw = s:sub(p + 5, p + 4 + len):gsub('%z.*$', '');
            -- '@C2B', '@J6', '@A68', '@Y23': a name from another of the game's tables (a spell, job, place,
            -- ability): the game itself says what it is
            if raw:sub(1, 1) == '@' then
                local okR, r = false, nil;
                if resolve then okR, r = pcall(resolve, code); end
                raw = (okR and type(r) == 'string' and not r:find('[\253@]')) and r or '';
            end
            local text = conv(raw):gsub('^%s+', ''):gsub('%s+$', '');
            if text ~= '' then
                local entry = { g = g, i = s:byte(p + 3), code = code, text = text, lower = text:lower(), cat = cat };
                cat.items[#cat.items + 1] = entry;
                db.list[#db.list + 1] = entry;
                if db.byText[entry.lower] == nil then db.byText[entry.lower] = entry; end
                if clean then
                    local okC, c = pcall(clean, text);
                    if okC and type(c) == 'string' and db.byText[c:lower()] == nil then db.byText[c:lower()] = entry; end
                end
            end
            p = p + 5 + len;
        end
        o = e;
    end
    return db;
end

---Phrases matching what was typed, best first: those starting with it, then those with a word starting
---with it, then (3 letters or more) those holding it. Shorter first within each; the same text once.
---@param db table From parse.
---@param query string
---@param cat table|nil Only this category's.
---@return table entries
function M.find(db, query, cat, max)
    max = max or M.MAX;
    local q = (query or ''):lower():gsub('^%s+', '');
    local pool = cat and cat.items or db.list;
    if q == '' then
        if not cat then return {}; end
        local out = {};
        for _, e in ipairs(pool) do out[#out + 1] = e; end
        return out;
    end
    local hits = {};
    for n, e in ipairs(pool) do
        local at = e.lower:find(q, 1, true);
        local score;
        if at == 1 then
            score = 0;
        elseif at then
            -- a word starting with it, anywhere
            local s = e.lower:find('[%s%-%(/]' .. q:gsub('%p', '%%%0'));
            score = s and 1 or (#q >= 3 and 2 or nil);
        end
        if score then hits[#hits + 1] = { e = e, s = score, n = n }; end
    end
    table.sort(hits, function (a, b)
        if a.s ~= b.s then return a.s < b.s; end
        if #a.e.text ~= #b.e.text then return #a.e.text < #b.e.text; end
        return a.n < b.n;
    end);
    local out, seen = {}, {};
    for _, h in ipairs(hits) do
        if not seen[h.e.lower] then
            seen[h.e.lower] = true;
            out[#out + 1] = h.e;
            if #out >= max then break; end
        end
    end
    return out;
end

---What is being looked up at the cursor: after an open { (to the cursor, spaces and all), or (word) the
---last word before it.
---@param text string The line.
---@param cursor number Bytes before the cursor.
---@param word boolean|nil Take the last word when there's no open brace.
---@return number|nil from Where it starts (its {, or the word's first byte).
---@return string query
---@return string mode 'brace' or 'word'
function M.query(text, cursor, word)
    text = text or '';
    cursor = math.max(0, math.min(cursor or #text, #text));
    local before = text:sub(1, cursor);
    local open = before:match('.*(){[^{}]*$');
    if open then return open, before:sub(open + 1), 'brace'; end
    if word then
        local at, w = before:match('()(%S+)$');
        if at then return at, w, 'word'; end
    end
    return nil;
end

---The line with a phrase put in place of what was typed (from .. cursor), and where the cursor goes.
function M.insert(text, from, cursor, entry)
    text = text or '';
    local head, rest = text:sub(1, from - 1), text:sub(cursor + 1);
    rest = rest:gsub('^[^%s{]*}', '');   -- the rest of a phrase being replaced, up to its }
    local put = '{' .. entry.text .. '}';
    if rest:sub(1, 1) ~= ' ' then put = put .. ' '; end
    local out = head .. put .. rest;
    return out, #head + #put + (rest:sub(1, 1) == ' ' and 1 or 0);
end

---The command as the game takes it: {phrase} as the phrase's code, everything else through toSjis.
---@param text string UTF-8.
---@param db table|nil From parse (nil: no phrases).
---@param toSjis function UTF-8 to Shift-JIS.
---@param picked table|nil text -> entry, the phrases picked from the list (they win over the same text
---elsewhere).
---@return string
---@return number count Phrases put in.
function M.toGame(text, db, toSjis, picked)
    if not db or not text:find('{', 1, true) then return toSjis(text), 0; end
    local out, pos, count = {}, 1, 0;
    for a, inner, b in text:gmatch('(){([^{}]+)}()') do
        local e = (picked and picked[inner]) or db.byText[inner:lower()];
        if e then
            if a > pos then out[#out + 1] = toSjis(text:sub(pos, a - 1)); end
            out[#out + 1] = e.code;
            pos = b;
            count = count + 1;
        end
    end
    if pos <= #text then out[#out + 1] = toSjis(text:sub(pos)); end
    return table.concat(out), count;
end

-- ------------------------------------------------------------------ the game's folder (not for tests)

---The game's folder (where FFXiMain.dll is), or nil.
function M.gameDir()
    local ok, dir = pcall(function ()
        local ffi = require('ffi');
        pcall(ffi.cdef, [[
            void* GetModuleHandleA(const char* name);
            uint32_t GetModuleFileNameA(void* module, char* out, uint32_t size);
        ]]);
        local h = ffi.C.GetModuleHandleA('FFXiMain.dll');
        if h == nil then return nil; end
        local buf = ffi.new('char[520]');
        local n = ffi.C.GetModuleFileNameA(h, buf, 520);
        if n == 0 then return nil; end
        return (ffi.string(buf, n):gsub('[^\\/]+$', ''));
    end);
    return ok and dir or nil;
end

-- Where the file is: an overlay's copy first, as the game reads it (seam for tests).
M.at = function (dir, rel)
    local ok, p = pcall(function () return require('lib.datpath').at(dir, rel); end);
    return ok and p or (dir .. rel);
end

---Reads and parses the game's file (nil and why when it can't).
function M.load(toUtf8, clean, resolve, dir)
    dir = dir or M.gameDir();
    if not dir then return nil, 'game folder not found'; end
    local f = io.open(M.at(dir, M.FILE), 'rb');
    if not f then return nil, 'no ' .. M.FILE; end
    local s = f:read('*a');
    f:close();
    local db = M.parse(s, toUtf8, clean, resolve);
    if #db.list == 0 then return nil, 'no phrases in ' .. M.FILE; end
    return db;
end

return M;
