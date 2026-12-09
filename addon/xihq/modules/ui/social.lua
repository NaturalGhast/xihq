--[[
* XIHQ - Social's data: player search, search comments and the blacklist, as the game gets them.
*
* Player search: the search server (xi_search, port 54002, as the Auction House's lists: modules/ui/ahsearch),
* request 0x03. Its body from 0x11 is a bit stream (most significant bit first), 0x10 its length in bytes; each
* condition a 5-bit code, a sort bit, a present bit, then its value: 0x00 name (5-bit length, 7-bit letters; the
* server matches the start), 0x01 a zone (10 bits, one record each, 16 at most), 0x02 nation (2), 0x03 main job
* (5), 0x04 levels (8 + 8), 0x05 race (4: 0 Hume, 1 Elvaan, 2 Tarutaru, 3 Mithra, 4 Galka), 0x06 status flags
* (16: all of them set). Answers 0x80: 0x0E how many match, 0x0A 0x80 on the last; from 0x18 one entry each, a
* length byte and then bits: 0x00 name (4-bit length), 0x01 zone (10), 0x02 nation (2), 0x03 jobs (5 + 5),
* 0x04 levels (8 + 8), 0x05 race (4: 1-8, Hume male to Galka), 0x10 rank (8), 0x06 flags (16), 0x08 id (20, the
* low bits), 0x0E (32), 0x11 comment type (32), 0x16 flags (32), 0x17 languages (16). The server shows 40 at most.
* Anonymous players come without nation, jobs, levels, race and rank.
*
* Search comments: request 0x08 (0x10: the id), answer 0x88 (0x18: the id, from 0x1E the text, 123 bytes at most,
* padded with spaces); no comment, no answer. Your own is set with 0x0E0 to the map server (text at 0x04, its
* type at 0x94).
*
* The blacklist: 0x03C asks for it, the server answers with 0x041s (12 entries of 20 bytes from 0x04: id, name;
* 0xF4 flags, 0x02 on the last; 0xF5 how many). 0x03D adds (0x18: 0) or removes (1) a name (0x08); the server
* answers 0x042 (the same entry, 0x18: 0 added, 1 removed, 2 refused). The game takes those answers too.
*
* /sea, /search, /blacklist, /seacom and /friendlist (/flist) typed or from a macro are XIHQ's while XIHQ is on
* (M.command). The game's own search, blacklist and friend list menus are never drawn and,
* should one get the focus, closed with an Esc (as the treasure pool's): XIHQ's Social opens instead.
--]]

local bit   = require('bit');
local debug = require('lib.debug');
local game  = require('modules.ui.game');

local M = {};

local function log(...) if debug.on then debug.log(...); end end

-- Seams (set by XIHQ; the tests replace them).
M.now = function () return os.clock(); end
M.send = function (body, read, done, what, timeout) require('modules.ui.ahsearch').raw(body, read, done, what, timeout); end
M.packet = function (id, t, what) return require('modules.ui.pkt').send(id, t, what); end
M.zone = function () return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end
M.myId = function () return AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0); end
M.zoneName = function (id)
    local ok, n = pcall(function () return AshitaCore:GetResourceManager():GetString('zones.names', id); end);
    return ok and type(n) == 'string' and n or '';
end
M.open = function (tab) end   -- (windows/social) Social at a tab: 'party', 'friends', 'black', 'search'
M.say = function (msg) print('[XIHQ] ' .. msg); end

local function u16(p, o) return (p[o + 1] or 0) + (p[o + 2] or 0) * 256; end
local function u32(p, o) return u16(p, o) + u16(p, o + 2) * 65536; end

-- ---------------------------------------------------------------- what the game calls things

M.RACES = { 'Hume', 'Hume', 'Elvaan', 'Elvaan', 'Tarutaru', 'Tarutaru', 'Mithra', 'Galka' };   -- an answer's 1-8
M.SEXES = { 'M', 'F', 'M', 'F', 'M', 'F', 'F', 'M' };
M.RACE_PICK = { 'Hume', 'Elvaan', 'Tarutaru', 'Mithra', 'Galka' };                         -- a request's 0-4
M.NATIONS = { [0] = "San d'Oria", 'Bastok', 'Windurst' };
M.LANGS = { { 0x01, 'J' }, { 0x02, 'E' }, { 0x04, 'D' }, { 0x08, 'F' } };
M.FLAG = { mentor = 0x0001, leader = 0x0008, comment = 0x0010, away = 0x0100, party = 0x2000, anon = 0x4000,
    seeking = 0x8000 };
-- a comment's type (0x0E0's, the search server's 0x11)
M.COMMENT_TYPES = {
    { 0x00, 'None' },
    { 0x11, 'EXP party: seeking a party' }, { 0x12, 'EXP party: seeking members' }, { 0x13, 'EXP party: other' },
    { 0x21, 'Battle content: seeking a party' }, { 0x22, 'Battle content: seeking members' }, { 0x23, 'Battle content: other' },
    { 0x31, 'Missions & quests: seeking a party' }, { 0x32, 'Missions & quests: seeking members' }, { 0x33, 'Missions & quests: other' },
    { 0x41, 'Items: want to sell' }, { 0x42, 'Items: want to buy' }, { 0x43, 'Items: other' },
    { 0x51, 'Linkshell: looking for one' }, { 0x52, 'Linkshell: recruiting' }, { 0x53, 'Linkshell: other' },
    { 0x61, 'Looking for friends' }, { 0x73, 'Other' },
};
M.COMMENT_MAX = 123;

function M.commentType(k)
    for _, t in ipairs(M.COMMENT_TYPES) do if t[1] == k then return t[2]; end end
    return nil;
end

---"Hume (M)" for an answer's race; '' when not sent (anonymous).
function M.raceName(r)
    if not M.RACES[r or 0] then return ''; end
    return ('%s (%s)'):format(M.RACES[r], M.SEXES[r]);
end

---"JE" for a languages field.
function M.langs(v)
    local out = {};
    for _, l in ipairs(M.LANGS) do if bit.band(v or 0, l[1]) ~= 0 then out[#out + 1] = l[2]; end end
    return table.concat(out);
end

-- ---------------------------------------------------------------- bits

---A bit stream to write, most significant bit first: put(value, bits), bytes().
function M.bitWriter()
    local w = { bits = {} };
    function w.put(v, n)
        for i = n - 1, 0, -1 do w.bits[#w.bits + 1] = math.floor(v / 2 ^ i) % 2; end
    end
    function w.bytes()
        local out = {};
        for i, b in ipairs(w.bits) do
            local k = math.floor((i - 1) / 8) + 1;
            out[k] = (out[k] or 0) + b * 2 ^ (7 - (i - 1) % 8);
        end
        return out;
    end
    return w;
end

---A bit stream to read from bytes p (1-based) at byte o: get(bits), pos (in bits from p's start).
function M.bitReader(p, o)
    local r = { pos = o * 8 };
    function r.get(n)
        local v = 0;
        for _ = 1, n do
            local i = r.pos;
            v = v * 2 + math.floor((p[math.floor(i / 8) + 1] or 0) / 2 ^ (7 - i % 8)) % 2;
            r.pos = i + 1;
        end
        return v;
    end
    return r;
end

-- ---------------------------------------------------------------- player search: the request

M.MAX_ZONES = 16;
M.SHOWN = 40;    -- the most the server lists

---A search's conditions as nothing is asked: anyone, anywhere.
function M.defaults()
    return { name = '', where = 'world', region = nil, job = 0, lo = 1, hi = 99, race = nil, nation = nil,
        seeking = false, party = false };
end

function M.copy(c)
    local out = {};
    for k, v in pairs(c or {}) do out[k] = v; end
    return out;
end

---A name as the server takes it: letters only, 15 at most, capitalised. '' for none.
function M.cleanName(n)
    n = tostring(n or ''):gsub('[^%a]', ''):sub(1, 15);
    if n == '' then return ''; end
    return n:sub(1, 1):upper() .. n:sub(2):lower();
end

---The zones a search asks for (nil: the world): your own (where = 'here'), or a region's (16 at most).
function M.zonesFor(c, here)
    if c.where == 'here' then return (here and here > 0) and { here } or nil; end
    if c.where == 'region' and c.region then
        local list = {};
        for z, r in pairs(require('lib.regions').ZONES) do if r == c.region then list[#list + 1] = z; end end
        table.sort(list);
        while #list > M.MAX_ZONES do table.remove(list); end
        return #list > 0 and list or nil;
    end
    return nil;
end

---The levels asked (in order, 1-99), or nil for any.
local function levels(c)
    local lo, hi = tonumber(c.lo) or 1, tonumber(c.hi) or 99;
    lo, hi = math.max(1, math.min(99, lo)), math.max(1, math.min(99, hi));
    if lo > hi then lo, hi = hi, lo; end
    if lo == 1 and hi == 99 then return nil; end
    return lo, hi;
end

---A search request's body (bytes from 0x00) for conditions c; here: your zone (for where = 'here').
function M.searchBody(c, here)
    local w = M.bitWriter();
    local function rec(t) w.put(t, 5); w.put(0, 1); w.put(1, 1); end
    local name = M.cleanName(c.name);
    if name ~= '' then
        rec(0x00); w.put(#name, 5);
        for i = 1, #name do w.put(name:byte(i), 7); end
    end
    for _, z in ipairs(M.zonesFor(c, here) or {}) do rec(0x01); w.put(z, 10); end
    if c.nation then rec(0x02); w.put(c.nation, 2); end
    if (c.job or 0) > 0 then rec(0x03); w.put(c.job, 5); end
    local lo, hi = levels(c);
    if lo then rec(0x04); w.put(lo, 8); w.put(hi, 8); end
    if c.race then rec(0x05); w.put(c.race, 4); end
    local flags = (c.seeking and M.FLAG.seeking or 0) + (c.party and M.FLAG.party or 0);
    if flags > 0 then rec(0x06); w.put(flags, 16); end
    local bits = w.bytes();
    local b = {};
    for i = 1, 0x11 do b[i] = 0; end
    for i, v in ipairs(bits) do b[0x11 + i] = v; end
    while #b < 0x18 or #b % 4 ~= 0 do b[#b + 1] = 0; end
    b[0x0B + 1] = 0x03;
    b[0x10 + 1] = #bits;
    return b;
end

-- ---------------------------------------------------------------- player search: the answer

local TWO = { [0x01] = 10, [0x02] = 2, [0x05] = 4, [0x10] = 8, [0x06] = 16, [0x08] = 20, [0x0E] = 32,
    [0x11] = 32, [0x16] = 32, [0x17] = 16 };
local FIELD = { [0x01] = 'zone', [0x02] = 'nation', [0x05] = 'race', [0x10] = 'rank', [0x06] = 'flags1',
    [0x08] = 'id', [0x0E] = 'lsrank', [0x11] = 'comment', [0x16] = 'flags2', [0x17] = 'lang' };

---One entry's fields from its bits (p: the answer's bytes; o: the byte after its length; n: its length).
function M.readEntry(p, o, n)
    local r = M.bitReader(p, o);
    local stop = (o + n) * 8;
    local e = { name = '' };
    local named = false;
    while r.pos + 5 <= stop do
        local t = r.get(5);
        if t == 0x00 then
            if named then break; end   -- (the padding's zeros)
            named = true;
            local len = r.get(4);
            local chars = {};
            for i = 1, len do chars[i] = string.char(r.get(7)); end
            e.name = table.concat(chars);
        elseif t == 0x03 then e.mjob, e.sjob = r.get(5), r.get(5);
        elseif t == 0x04 then e.mlvl, e.slvl = r.get(8), r.get(8);
        elseif t == 0x07 then r.get(16);
        elseif TWO[t] then e[FIELD[t]] = r.get(TWO[t]);
        else break; end
    end
    e.flags = e.flags2 or e.flags1 or 0;
    e.anon = bit.band(e.flags, M.FLAG.anon) ~= 0;
    return e;
end

---Reads a search answer into out = { total, items, done }.
function M.readSearch(p, out)
    out.items = out.items or {};
    if (p[0x0B + 1] or 0) ~= 0x80 then return out; end
    out.total = u16(p, 0x0E);
    local stop = math.min(u16(p, 0x08), #p);
    local o = 0x18;
    while o < stop do
        local n = p[o + 1] or 0;
        if n == 0 then break; end
        local e = M.readEntry(p, o + 1, n);
        if e.name ~= '' then out.items[#out.items + 1] = e; end
        o = o + 1 + n;
    end
    if bit.band(p[0x0A + 1] or 0, 0x80) ~= 0 then out.done = true; end
    return out;
end

-- The last search: { cond, at, busy, items, total, err }.
M.res = nil;
M.cond = M.defaults();   -- the Search window's form

---Runs a search for conditions c (the form's when nil). The result lands in M.res.
function M.search(c)
    if M.searchOff() then return M.searchGame(c); end
    c = M.copy(c or M.cond);
    local okZ, here = pcall(M.zone);
    local res = { cond = c, at = M.now(), busy = true, items = {}, total = 0 };
    M.res = res;
    M.send(M.searchBody(c, okZ and here or 0), M.readSearch, function (out, err)
        res.busy = false;
        if out then
            res.items, res.total = out.items or {}, math.max(out.total or 0, #(out.items or {}));
        else
            res.err = err or 'no answer';
        end
        log('social: search: %d of %d%s', #res.items, res.total, res.err and (' (' .. res.err .. ')') or '');
    end, 'player search');
    return res;
end

M.FRESH = 10;   -- seconds: Player Search opened again within this keeps the last results (same conditions)

local function sameCond(a, b)
    if not a or not b then return false; end
    for k, v in pairs(a) do if b[k] ~= v then return false; end end
    for k, v in pairs(b) do if a[k] ~= v then return false; end end
    return true;
end

---Player Search opened: the form's search runs (anyone, anywhere at first), unless one is under way or the
---last, for the same conditions, is still fresh.
function M.autoSearch()
    local r, t = M.res, M.now();
    if r and r.busy then return r; end
    if r and not r.err and r.at and t >= r.at and t - r.at < M.FRESH and sameCond(r.cond, M.cond) then return r; end
    return M.search(M.cond);
end

-- ---------------------------------------------------------------- the list: filters and sorting

local function zoneName(z)
    if not z or z == 0 then return ''; end
    local ok, n = pcall(M.zoneName, z);
    return ok and n or '';
end
M.zoneOf = zoneName;

M.ORDERS = {
    name   = function (e) return e.name:lower(); end,
    job    = function (e) return e.mjob and ('%02d%03d'):format(e.mjob, 99 - (e.mlvl or 0)) or '~'; end,
    level  = function (e) return e.mlvl and ('%03d'):format(e.mlvl) or ''; end,
    area   = function (e) return zoneName(e.zone):lower(); end,
    race   = function (e) return e.race and ('%d'):format(e.race) or '~'; end,
    nation = function (e) return e.nation and ('%d%03d'):format(e.nation, 255 - (e.rank or 0)) or '~'; end,
    lang   = function (e) return M.langs(e.lang); end,
};

---Entries matching a filter, sorted: f = { text (a part of the name), job (0 any), zone (0 any), seeking,
---order (M.ORDERS' key), desc }. Ties by name.
function M.view(items, f)
    f = f or {};
    local q = tostring(f.text or ''):lower():gsub('^%s+', ''):gsub('%s+$', '');
    local out = {};
    for _, e in ipairs(items or {}) do
        local ok = q == '' or e.name:lower():find(q, 1, true) ~= nil;
        if ok and (f.job or 0) > 0 and e.mjob ~= f.job then ok = false; end
        if ok and (f.zone or 0) > 0 and e.zone ~= f.zone then ok = false; end
        if ok and f.seeking and bit.band(e.flags or 0, M.FLAG.seeking) == 0 then ok = false; end
        if ok then out[#out + 1] = e; end
    end
    local key = M.ORDERS[f.order or 'name'] or M.ORDERS.name;
    table.sort(out, function (a, b)
        local ka, kb = key(a), key(b);
        if ka == kb then return a.name < b.name; end
        if f.desc then return ka > kb; end
        return ka < kb;
    end);
    return out;
end

---The jobs and zones in a list, for its filters: { { key, label } } each, 'Any' first.
function M.choices(items)
    local jobs, zones, seenJ, seenZ = { { 0, 'Any job' } }, { { 0, 'Any area' } }, {}, {};
    for _, e in ipairs(items or {}) do
        if e.mjob and not seenJ[e.mjob] then seenJ[e.mjob] = true; jobs[#jobs + 1] = { e.mjob, game.job(e.mjob) }; end
        if e.zone and e.zone > 0 and not seenZ[e.zone] then
            seenZ[e.zone] = true;
            local n = zoneName(e.zone);
            zones[#zones + 1] = { e.zone, n ~= '' and n or ('Zone ' .. e.zone) };
        end
    end
    table.sort(jobs, function (a, b) return a[1] < b[1]; end);
    table.sort(zones, function (a, b) if a[1] == 0 or b[1] == 0 then return a[1] == 0 and b[1] ~= 0; end return a[2] < b[2]; end);
    return jobs, zones;
end

-- ---------------------------------------------------------------- search comments

M.comments = {};   -- [id] = { text, busy, at }
M.COMMENT_WAIT = 4;

function M.commentBody(id)
    local b = {};
    for i = 1, 0x18 do b[i] = 0; end
    b[0x0B + 1] = 0x08;
    for k = 0, 3 do b[0x10 + k + 1] = math.floor(id / 2 ^ (8 * k)) % 256; end
    return b;
end

---Reads a comment answer into out = { id, text, done }.
function M.readComment(p, out)
    if (p[0x0B + 1] or 0) ~= 0x88 then return out; end
    out.id = u32(p, 0x18);
    local chars = {};
    for i = 0, M.COMMENT_MAX - 1 do
        local c = p[0x1E + i + 1] or 0;
        if c == 0 then break; end
        chars[#chars + 1] = string.char(c);
    end
    out.text = table.concat(chars):gsub('%s+$', '');
    out.items, out.done = { out.text }, true;
    return out;
end

---Someone's search comment: { text ('' none yet), busy }; asked once a minute at most.
function M.comment(id)
    if not id or id == 0 then return nil; end
    local c = M.comments[id];
    if c and (c.busy or M.now() - c.at < 60) then return c; end
    c = c or { text = '' };
    c.busy, c.at = true, M.now();
    M.comments[id] = c;
    M.send(M.commentBody(id), M.readComment, function (out)
        c.busy, c.at = false, M.now();
        c.text = out and out.text or '';
    end, 'search comment', M.COMMENT_WAIT);
    return c;
end

---Your own comment (asked as anyone's).
function M.myComment()
    local ok, id = pcall(M.myId);
    return ok and id and id ~= 0 and M.comment(id) or nil;
end

---The 0x0E0 that sets your comment: text (123 bytes at most) and its type (M.COMMENT_TYPES).
function M.commentPacket(text, kind)
    local pkt = require('modules.ui.pkt');
    local t = pkt.new(0x0E0, 0x98);
    text = tostring(text or ''):gsub('[%c]', ' '):sub(1, M.COMMENT_MAX);
    for i = 1, #text do t[0x04 + i] = text:byte(i); end
    pkt.u32(t, 0x94, text == '' and 0 or (kind or 0));
    return t;
end

---Sets your comment. True when sent.
function M.setComment(text, kind)
    local ok = M.packet(0x0E0, M.commentPacket(text, kind), 'search comment') ~= false;
    if ok then
        local okI, id = pcall(M.myId);
        if okI and id then M.comments[id] = { text = tostring(text or ''):sub(1, M.COMMENT_MAX), at = M.now() }; end
    end
    return ok;
end

-- ---------------------------------------------------------------- the blacklist

M.black = { list = {}, got = false, building = false, msg = nil, msgAt = nil };

local function clean(s) return (tostring(s or ''):gsub('%z.*$', '')); end

---The 0x03C that asks for the list.
function M.blackListPacket()
    return require('modules.ui.pkt').new(0x03C, 0x1C);
end

---The 0x03D that adds a name (remove: takes it off).
function M.blackEditPacket(name, remove)
    local pkt = require('modules.ui.pkt');
    local t = pkt.new(0x03D, 0x1C);
    name = M.cleanName(name);
    for i = 1, #name do t[0x08 + i] = name:byte(i); end
    t[0x18 + 1] = remove and 1 or 0;
    return t;
end

---Asks the server for the list (the Blacklist tab opening; at most every 10 s).
function M.blackAsk(force)
    local b = M.black;
    if not force and b.askedAt and M.now() - b.askedAt < 10 and M.now() >= b.askedAt then return false; end
    b.askedAt = M.now();
    return M.packet(0x03C, M.blackListPacket(), 'blacklist') ~= false;
end

---Whether a name is on the list.
function M.blacklisted(name)
    name = tostring(name or ''):lower();
    for _, e in ipairs(M.black.list) do if e.name:lower() == name then return true; end end
    return false;
end

local function note(msg) M.black.msg, M.black.msgAt = msg, M.now(); end

---Adds a name (remove: takes it off). False (and why) when it can't be sent.
function M.blackEdit(name, remove)
    local n = M.cleanName(name);
    if n == '' then return false, 'No name.'; end
    if not remove and M.blacklisted(n) then return false, n .. ' is already on it.'; end
    if remove and not M.blacklisted(n) and M.black.got then return false, n .. ' is not on it.'; end
    if M.packet(0x03D, M.blackEditPacket(n, remove), 'blacklist') == false then return false, 'Not sent.'; end
    M.black.pending = { name = n, remove = remove == true };
    return true;
end

---The list, sorted by name (desc: Z-A), filtered by a part of the name.
function M.blackView(text, desc)
    local q = tostring(text or ''):lower();
    local out = {};
    for _, e in ipairs(M.black.list) do
        if q == '' or e.name:lower():find(q, 1, true) then out[#out + 1] = e; end
    end
    table.sort(out, function (a, b) if desc then return a.name:lower() > b.name:lower(); end return a.name:lower() < b.name:lower(); end);
    return out;
end

-- ---------------------------------------------------------------- your own status

-- Seeking a party, away, anonymous: the game sets them with 0x0DC (0x14 bytes; FFXiMain's own builder: +0x04
-- bit 0 seeking a party, bit 1 away, bit 2 anonymous; +0x10 1 to set the bits given, 2 to clear them). The server
-- answers, and tells them at every zone, with 0x0B4: the same bits at +0x04 (LandSandBoat's party tests read
-- seeking there). M.me holds what it last said (nil: not yet).
M.ME_BIT = { seeking = 0x01, away = 0x02, anon = 0x04 };
M.me = nil;

function M.configPacket(what, on)
    local pkt = require('modules.ui.pkt');
    local t = pkt.new(0x0DC, 0x14);
    pkt.u8(t, 0x04, M.ME_BIT[what] or 0);
    pkt.u8(t, 0x10, on and 1 or 2);
    return t;
end

---Sets one of your flags ('seeking', 'away', 'anon'). True when sent; the server's 0x0B4 shows it.
function M.setMine(what, on)
    if not M.ME_BIT[what] then return false; end
    return M.packet(0x0DC, M.configPacket(what, on), 'status') ~= false;
end

function M.packet_in(e)
    local s = e.data;
    if not s then return; end
    local pkt = require('modules.ui.pkt');
    if e.id == 0x0B4 then
        local f = pkt.r8(s, 0x04);
        M.me = { seeking = bit.band(f, 0x01) ~= 0, away = bit.band(f, 0x02) ~= 0, anon = bit.band(f, 0x04) ~= 0 };
        log('social: your status: flags 0x%02X', f);
    elseif e.id == 0x041 then
        local b = M.black;
        if not b.building then b.list, b.building = {}, true; end
        local n = math.min(pkt.r8(s, 0xF5), 12);
        for k = 0, n - 1 do
            local o = 0x04 + k * 20;
            local name = clean(pkt.str(s, o + 4, 16));
            if name ~= '' then b.list[#b.list + 1] = { id = pkt.r32(s, o), name = name }; end
        end
        if bit.band(pkt.r8(s, 0xF4), 0x02) ~= 0 then b.building, b.got = false, true; end
        log('social: blacklist: %d (flags 0x%02X)', #b.list, pkt.r8(s, 0xF4));
    elseif e.id == 0x042 then
        local b = M.black;
        local name = clean(pkt.str(s, 0x08, 16));
        local mode = pkt.r8(s, 0x18);
        local asked = b.pending;
        b.pending = nil;
        if mode == 0 and name ~= '' then
            if not M.blacklisted(name) then b.list[#b.list + 1] = { id = pkt.r32(s, 0x04), name = name }; end
            note(name .. ' added.');
        elseif mode == 1 and name ~= '' then
            for i = #b.list, 1, -1 do if b.list[i].name:lower() == name:lower() then table.remove(b.list, i); end end
            note(name .. ' removed.');
        else
            note(asked and ('Could not ' .. (asked.remove and 'remove ' or 'add ') .. asked.name .. '.') or 'Not changed.');
        end
    end
end

-- ---------------------------------------------------------------- the game's commands

local JOB_OF = {};
for i, j in ipairs(game.JOBS) do JOB_OF[j:lower()] = i; end
local RACE_OF = { hume = 0, elvaan = 1, tarutaru = 2, taru = 2, mithra = 3, galka = 4 };
local NATION_OF = { sandoria = 0, ["san d'oria"] = 0, bastok = 1, windurst = 2 };

---/sea's words as conditions: all (the world; else your area), a job, a level or levels (30, 30-40), a race,
---a nation, a name.
function M.parseSea(text)
    local c = M.defaults();
    c.where = 'here';
    for tok in tostring(text or ''):gmatch('%S+') do
        local t = tok:lower();
        local lo, hi = t:match('^(%d+)%-(%d+)$');
        if t == 'all' then c.where = 'world';
        elseif JOB_OF[t] then c.job = JOB_OF[t];
        elseif lo then c.lo, c.hi = tonumber(lo), tonumber(hi);
        elseif t:match('^%d+$') then c.lo, c.hi = tonumber(t), tonumber(t);
        elseif RACE_OF[t] then c.race = RACE_OF[t];
        elseif NATION_OF[t] then c.nation = NATION_OF[t];
        elseif c.name == '' and t:match('^%a+$') then c.name = M.cleanName(tok);
        end
    end
    return c;
end

local RACE_WORD = { [0] = 'hume', 'elvaan', 'tarutaru', 'mithra', 'galka' };

---Conditions as the game's /sea takes them (the live game: XIHQ searches through the game's own /sea). Returns
---the line and what of the conditions /sea can't ask ({ 'name', 'region', ... }; those are left out).
function M.seaLine(c)
    c = c or M.defaults();
    local words, missing = { '/sea' }, {};
    if c.where ~= 'here' then words[2] = 'all'; end
    if c.where == 'region' then missing[#missing + 1] = 'region'; end
    if (c.job or 0) > 0 and game.JOBS[c.job] then words[#words + 1] = game.JOBS[c.job]:lower(); end
    local lo, hi = c.lo or 1, c.hi or 99;
    if lo > 1 or hi < 99 then words[#words + 1] = lo == hi and tostring(lo) or ('%d-%d'):format(lo, hi); end
    if c.race and RACE_WORD[c.race] then words[#words + 1] = RACE_WORD[c.race]; end
    if (c.name or '') ~= '' then missing[#missing + 1] = 'name'; end
    if c.nation then missing[#missing + 1] = 'nation'; end
    if c.seeking then missing[#missing + 1] = 'seeking'; end
    if c.party then missing[#missing + 1] = 'party'; end
    return table.concat(words, ' '), missing;
end

M.on = function () return require('modules.ui.cmdmenu').sys.on(); end
M.retail = function () return require('lib.xifoworld').retail(); end

---The live game: XIHQ can't ask the search server there (modules/ui/ahsearch), so Player Search, comments and
---the Friend List are the game's own menus (M.TO_GAME) and XIHQ's Search tab isn't shown. Unsure: so.
function M.searchOff()
    local ok, r = pcall(M.retail);
    return not ok or r ~= false;
end

M.seagame = function () return require('modules.ui.seagame'); end

---The live game with the game's search store found (modules/ui/seagame): Player Search goes through its /sea.
function M.viaGame()
    if not M.searchOff() then return false; end
    local ok, r = pcall(function () return M.seagame().ready(); end);
    return ok and r == true;
end

---Whether Social shows Player Search: XI Forever's search server, or the live game's own /sea.
function M.searchShown() return not M.searchOff() or M.viaGame(); end

M.ownLine = nil;   -- the /sea XIHQ gave the game (its command comes back through M.command)

---The live game: the search as the game's /sea (M.seaLine); what /sea can't ask is filtered from what it
---lists (M.narrow). typed: the player's own /sea, already the game's (its answer only is XIHQ's).
function M.searchGame(c, typed)
    c = M.copy(c or M.cond);
    local res = { cond = c, at = M.now(), busy = true, items = {}, total = 0, game = true };
    M.res = res;
    if not M.viaGame() then res.busy, res.err = false, 'not found on this client'; return res; end
    local sg = M.seagame();
    sg.onDone = function (out, err) M.gameDone(res, out, err); end
    if typed then
        sg.expect();
    else
        M.ownLine = (M.seaLine(c));
        sg.send(M.ownLine);
    end
    return res;
end

---The game's answer (modules/ui/seagame read) into res.
function M.gameDone(res, out, err)
    res.busy = false;
    if not out then
        res.err = err or 'no answer';
    else
        local items, narrowed = M.narrow(out.items or {}, res.cond);
        for _, e in ipairs(items) do e.anon = bit.band(e.flags or 0, M.FLAG.anon) ~= 0; end
        res.items = items;
        res.total = narrowed and #items or math.max(out.total or 0, #items);
    end
    log('social: search (the game\'s /sea): %d of %d%s', #res.items, res.total, res.err and (' (' .. res.err .. ')') or '');
end

---What the game's /sea can't ask (M.seaLine's missing), kept from its list: items, and whether any was.
function M.narrow(items, c)
    local _, missing = M.seaLine(c);
    if #missing == 0 then return items, false; end
    local want = {};
    for _, k in ipairs(missing) do want[k] = true; end
    local name = M.cleanName(c.name):lower();
    local zones = require('lib.regions').ZONES;
    local out = {};
    for _, e in ipairs(items) do
        local keep = true;
        if want.name and not e.name:lower():find(name, 1, true) then keep = false; end
        if want.nation and e.nation ~= c.nation then keep = false; end
        if want.region and zones[e.zone or 0] ~= c.region then keep = false; end
        if want.seeking and bit.band(e.flags or 0, M.FLAG.seeking) == 0 then keep = false; end
        if want.party and bit.band(e.flags or 0, M.FLAG.party) == 0 then keep = false; end
        if keep then out[#out + 1] = e; end
    end
    return out, true;
end

---A command typed or from a macro: true when XIHQ took it (the game never sees it).
function M.command(text)
    local okOn, on = pcall(M.on);
    if not okOn or not on then return false; end
    local cmd, rest = tostring(text or ''):match('^%s*(/%S+)%s*(.-)%s*$');
    if not cmd then return false; end
    cmd = cmd:lower();
    if cmd == '/befriend' then   -- the game's: its request line (msgline) stays the game's
        pcall(function () require('modules.chat.init').leaveNextLine(); end);
        return false;
    end
    if (cmd == '/sea' or cmd == '/search') and M.viaGame() then   -- the live game: through the game's /sea
        if M.ownLine and text:match('^%s*(.-)%s*$') == M.ownLine then M.ownLine = nil; return false; end
        if rest == '' then pcall(M.open, 'search'); return true; end   -- (its conditions menu: XIHQ's form)
        M.cond = M.parseSea(rest);
        M.searchGame(M.cond, true);
        pcall(M.open, 'search');
        log('social: %s: the game\'s, its answer XIHQ\'s', cmd);
        return false;
    end
    if M.TO_GAME_CMD[cmd] and M.searchOff() then return false; end   -- the live game: the game's own
    if cmd == '/sea' or cmd == '/search' then
        M.cond = M.parseSea(rest);
        M.search(M.cond);
        pcall(M.open, 'search');
        log('social: %s: searched', cmd);
        return true;
    end
    if cmd == '/blacklist' then
        local verb, name = rest:match('^(%S+)%s+(%S+)');
        verb = verb and verb:lower();
        if verb == 'add' or verb == 'delete' or verb == 'remove' then
            local ok, why = M.blackEdit(name, verb ~= 'add');
            if not ok then note(why); M.say('Blacklist: ' .. why); end
        end
        pcall(M.open, 'black');
        return true;
    end
    if cmd == '/seacom' then
        pcall(M.open, 'comment');
        return true;
    end
    if cmd == '/friendlist' or cmd == '/flist' then
        pcall(M.open, 'friends');
        return true;
    end
    return false;
end

-- ---------------------------------------------------------------- the game's own menus

-- Its player search (the conditions, the list of results, comments), blacklist and friend list menus
-- (ROM/0/1.DAT's names).
-- Not its "arealist" and "comment": names other screens may share, and only reached from these (or /seacom).
M.NATIVE = {
    searchma = true, searchna = true, searchjo = true, searchle = true, searchra = true,
    scindex = true, scchar = true, scresult = true, scsibori = true, scname = true, scoption = true,
    sccompar = true, sccomite = true, sccomls = true,
    chsclev = true, chscarea = true, chscrace = true, chscnati = true, chscjob = true,
    blklist = true, blkmain = true,
    friend = true, flistmai = true, flmes = true,
};
-- Left to the game on the live game (M.searchOff): all but the blacklist's.
M.TO_GAME = {};
for n in pairs(M.NATIVE) do if n ~= 'blklist' and n ~= 'blkmain' then M.TO_GAME[n] = true; end end
M.TO_GAME_CMD = { ['/sea'] = true, ['/search'] = true, ['/seacom'] = true, ['/friendlist'] = true, ['/flist'] = true };

-- The live game's search menus XIHQ's Player Search takes over when it goes through the game's /sea.
M.VIA_GAME = {};
for n in pairs(M.TO_GAME) do
    if not n:match('^sccom') and n ~= 'friend' and n ~= 'flistmai' and n ~= 'flmes' then M.VIA_GAME[n] = true; end
end

---Whether the game's menu m stays its own (the live game: comments, the friend list; searches unless through
---its /sea: M.viaGame).
function M.leftToGame(m)
    if M.TO_GAME[m] ~= true or not M.searchOff() then return false; end
    return not (M.VIA_GAME[m] and M.viaGame());
end

M.TAB_OF = { blklist = 'black', blkmain = 'black', sccompar = 'comment', sccomite = 'comment',
    friend = 'friends', flistmai = 'friends', flmes = 'friends' };
M.RETRY, M.TRIES, M.AGAIN = 0.3, 8, 10;
M.sys = nil;            -- when nil: cmdmenu.sys's on, menu, busy; esc: M.escTap
M.closing, M.gaveUp = nil, nil;
-- The game's menus left open under one of these (its main menu, Region Info...: one Esc steps back to the one
-- under it): each closed too if it has the focus within UNDER_FOR s of the one over it closing (else it stays
-- open, hidden, taking the game's keys). Not its chat lines or command menu (theirs to close).
M.UNDER_FOR = 2;
M.NOT_UNDER = { inline = true, msgline = true, playermo = true };
M.under = nil;   -- until when

---An Esc put in the game's own key state (modules/keys tap), as the game reads a key: it lands with the game's
---window in the background too (an Esc sent as a key press lands only in front: none was, and the menu stayed
---open, hidden, taking the game's keys).
M.escTap = function () require('modules.keys.init').tap(0x01, 3); end

---An Esc for the game's menu name: its own input function (MenuInput(menu, Esc), modules/ui/ahgame's, as the
---game's key does), on that menu; a key in the game's key state (M.escTap) when that isn't found. (The key
---alone didn't reach the game's main menu under its search: it stayed open, hidden.)
M.menuEsc = function (name)
    local ag = require('modules.ui.ahgame');
    local okA, a = pcall(ag.addresses);
    if okA and a and a.INPUT then
        local entry;
        local okL, list = pcall(ag.menus);
        for _, e in ipairs(okL and list or {}) do if e.name == name then entry = e.entry; end end
        if entry then ag.call.input(a.INPUT, entry, ag.ESC); return 'menu'; end
    end
    M.escTap();
    return 'key';
end

local function sys()
    if M.sys then return M.sys; end
    local c = require('modules.ui.cmdmenu').sys;
    return { on = c.on, menu = c.menu, busy = c.busy, esc = M.menuEsc };
end

---Every frame: one of those with the focus is closed (an Esc the game reads, a few tries) and XIHQ's opens.
function M.closeNative()
    local s = sys();
    local now = M.now();
    local okM, m = pcall(s.menu);
    m = okM and m or '';
    local under = M.under ~= nil and now < M.under and m ~= '' and not M.NOT_UNDER[m] and not M.NATIVE[m];
    if not s.on() or (not M.NATIVE[m] and not under) or M.leftToGame(m) then
        if M.closing then M.under = now + M.UNDER_FOR; end   -- closed: the one under it next
        M.closing = nil;
        return;
    end
    if M.gaveUp and now - M.gaveUp < M.AGAIN then return; end
    -- the live game's results (XIHQ's /sea through the game's): its rows read first, once the game has them
    if m == 'scresult' and not M.closing and M.searchOff() then
        local okT, took = pcall(function () return M.seagame().take(); end);
        if okT and took == false then return; end
    end
    if not M.closing then
        M.closing, M.gaveUp = { t = now - M.RETRY - 1, tries = 0, under = under }, nil;
        if under then
            log("social: the game's \"%s\" left open under it: closing it too", m);
        else
            log("social: the game's \"%s\" opened: closing it", m);
            pcall(M.open, M.TAB_OF[m] or 'search');
        end
    end
    local c = M.closing;
    if c.tries >= M.TRIES then
        log('social: the game\'s "%s" would not close', m);
        M.closing, M.gaveUp = nil, now;
    elseif now - c.t >= M.RETRY and not s.busy() then
        c.t = now;
        if pcall(s.esc, m) then c.tries = c.tries + 1; end
    end
end

function M.tick()
    local sg = package.loaded['modules.ui.seagame'];
    if sg and sg.ask then
        local okM, m = pcall(sys().menu);
        pcall(sg.tick, okM and m or '');
    end
    M.closeNative();
    pcall(function () require('modules.ui.friends').tick(); end);   -- a friend's removal (XI Forever)
end

return M;
