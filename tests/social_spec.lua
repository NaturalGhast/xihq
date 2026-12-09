-- Tests for Social's data (modules/ui/social): the search server's player search (its bit stream both ways, a
-- request and answer captured from xi_search on 2026-12-09), the list's filters and sorts, search comments, the
-- blacklist's packets (0x03C / 0x03D out, 0x041 / 0x042 in, as LandSandBoat makes them), /sea, /blacklist and
-- /friendlist, and the game's own search, blacklist and friend list menus kept shut and counted as covered.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['lib.debug'] = { on = false, log = function () end };
local social = require('modules.ui.social');
local xc = require('lib.xicrypt');

local function hex(t, from, to)
    local out = {};
    for i = from or 1, to or #t do out[#out + 1] = ('%02x'):format(t[i]); end
    return table.concat(out);
end
local function unhex(h)
    local t = {};
    for b in h:gmatch('%x%x') do t[#t + 1] = tonumber(b, 16); end
    return t;
end
local function str(b) local c = {}; for k = 1, #b do c[k] = string.char(b[k]); end return table.concat(c); end
local function bytes(n) local b = {}; for k = 1, n do b[k] = 0; end return b; end
local function u32(b, o, v) for k = 0, 3 do b[o + k + 1] = math.floor(v / 256 ^ k) % 256; end end
local function name(b, o, s) for k = 1, #s do b[o + k] = s:byte(k); end end

local G;
local function reset()
    G = { now = 100, sent = {}, packets = {}, opened = {}, zone = 246, said = {} };
    social.now = function () return G.now; end
    social.send = function (body, read, done, what, timeout)
        G.sent[#G.sent + 1] = { body = body, read = read, done = done, what = what, timeout = timeout };
    end
    social.packet = function (id, t) G.packets[#G.packets + 1] = { id = id, t = t }; return true; end
    social.zone = function () return G.zone; end
    social.myId = function () return 3; end
    social.zoneName = function (z) return ({ [246] = 'Port Jeuno', [118] = 'Buburimu Peninsula', [100] = 'West Ronfaure' })[z] or ''; end
    social.open = function (tab) G.opened[#G.opened + 1] = tab; end
    social.on = function () return true; end
    social.say = function (m) G.said[#G.said + 1] = m; end
    social.res, social.cond, social.comments = nil, social.defaults(), {};
    social.black = { list = {}, got = false, building = false };
    social.closing, social.gaveUp = nil, nil;
end

-- ---------------------------------------------------------------- bits

test('bits: written and read most significant bit first, as the server packs them', function ()
    local w = social.bitWriter();
    w.put(0x13, 5); w.put(0x2A, 7);
    local b = w.bytes();
    eq(hex(b), '9aa0', '0x13 in 5 bits, then 0x2A in 7');
    local r = social.bitReader({ 0xAB, 0xCD, 0xEF }, 0);
    r.get(3);
    eq(r.get(10), 0x179, '10 bits at bit 3 of AB CD EF');
    eq(r.pos, 13, 'where it stopped');
    local w2 = social.bitWriter();
    w2.put(0xDEADBEEF, 32); w2.put(5, 3);
    local r2 = social.bitReader(w2.bytes(), 0);
    eq(r2.get(32), 0xDEADBEEF, '32 bits'); eq(r2.get(3), 5, 'and 3');
end);

-- ---------------------------------------------------------------- the request

test('search request: a name as the server took it (captured)', function ()
    reset();
    local c = social.defaults();
    c.name = 'nat';
    eq(hex(social.searchBody(c, 0)), '00000000000000000000000300000000050239d87a000000', 'name "Nat": type 0x03, 5 bytes of bits');
end);

test('search request: each condition, in the order the server reads them', function ()
    reset();
    local c = { name = 'Pal', where = 'here', job = 6, lo = 40, hi = 30, race = 4, nation = 1, seeking = true };
    local b = social.searchBody(c, 246);
    eq(b[0x0B + 1], 0x03, 'a player search');
    eq(#b % 4, 0, 'whole words'); eq(#b >= 0x18, true, 'at least the header');
    local r = social.bitReader(b, 0x11);
    local function rec(t, what) eq(r.get(5), t, what); eq(r.get(1), 0, what .. ': sort'); eq(r.get(1), 1, what .. ': present'); end
    rec(0x00, 'name'); eq(r.get(5), 3, 'its length');
    eq(string.char(r.get(7), r.get(7), r.get(7)), 'Pal', 'its letters');
    rec(0x01, 'zone'); eq(r.get(10), 246, 'yours');
    rec(0x02, 'nation'); eq(r.get(2), 1, 'Bastok');
    rec(0x03, 'job'); eq(r.get(5), 6, 'THF');
    rec(0x04, 'levels'); eq(r.get(8), 30, 'in order: from'); eq(r.get(8), 40, 'to');
    rec(0x05, 'race'); eq(r.get(4), 4, 'Galka');
    rec(0x06, 'flags'); eq(r.get(16), 0x8000, 'seeking a party');
    eq(b[0x10 + 1], math.ceil(r.pos / 8) - 0x11, 'the length byte');
end);

test('search request: nothing asked is the whole world; levels 1-99 are any; names cleaned', function ()
    reset();
    local b = social.searchBody(social.defaults(), 246);
    eq(b[0x10 + 1], 0, 'no conditions');
    eq(social.zonesFor({ where = 'world' }, 246), nil, 'the world');
    eq(social.zonesFor({ where = 'here' }, 0), nil, 'your zone unknown: the world');
    eq(social.cleanName("o'NEILL-x 2"), 'Oneillx', 'letters only, capitalised');
    eq(social.cleanName('abcdefghijklmnopqrst'), 'Abcdefghijklmno', '15 at most');
    local z = social.zonesFor({ where = 'region', region = 0 }, 246);
    eq(#z > 0 and #z <= social.MAX_ZONES, true, "Ronfaure's zones");
    for _, id in ipairs(z) do eq(require('lib.regions').ZONES[id], 0, 'zone ' .. id .. ' in Ronfaure'); end
    local most = 0;
    for r in pairs(require('lib.regions').NAMES) do
        local zs = social.zonesFor({ where = 'region', region = r }, 0) or {};
        most = math.max(most, #zs);
    end
    eq(most <= 16, true, 'never more than 16 zones');
end);

-- ---------------------------------------------------------------- the answer

-- the answer to the captured request (key 01 02 03 04), as it came over the wire
local WIRE = '970000004958464653edbf38f0c4883dfac69c6e1a36459cc4afe2865b7726bc4b2cca6ec0bbf0fc5505509e57e3773bbbb7697' ..
    '02a78afeebda085f0de7b90331d6c1198f6e6deeb20d501ef2695916b0dfb0a88376dd12ecf27a9a0d8b96d1caf76439ff40feef2003505b46bc' ..
    '39159dc5f062cdab49479bbb769702a78afee5d04ce790322f1f0b29b8cc7d371e4d243e4ab01020304';

test('search answer: the captured one read (three players, a level 75 summoner among them)', function ()
    reset();
    local c = social.defaults();
    c.name = 'Nat';
    local _, akey = xc.request(social.searchBody(c, 0), { 1, 2, 3, 4 });
    local p, ok = xc.answer(unhex(WIRE), akey);
    eq(ok, true, 'its check holds');
    local out = social.readSearch(p, {});
    eq(out.total, 3, 'three match'); eq(out.done, true, 'the last page');
    eq(#out.items, 3, 'three listed');
    local names = {};
    for _, e in ipairs(out.items) do names[#names + 1] = e.name; end
    eq(table.concat(names, ','), 'Natata,Natghast,Natoto', 'names (the padding read as no name)');
    local n = out.items[2];
    eq(n.zone, 246, 'zone'); eq(n.mjob, 15, 'SMN'); eq(n.mlvl, 75, 'level'); eq(n.sjob, 3, 'WHM'); eq(n.slvl, 37, 'sub level');
    eq(n.race, 8, 'Galka'); eq(n.nation, 2, 'Windurst'); eq(n.id, 3, 'id'); eq(social.langs(n.lang), 'E', 'English');
    eq(n.anon, false, 'not anonymous');
    eq(out.items[1].flags, 0x2000, 'in a party');
end);

-- an answer as the server packs it (search_list.cpp): entries of a length byte and bits
local function answer(entries, total, last)
    local p = bytes(0x18);
    local o = 0x18;
    for _, e in ipairs(entries) do
        local w = social.bitWriter();
        w.put(0x00, 5); w.put(#e.name, 4); for i = 1, #e.name do w.put(e.name:byte(i), 7); end
        w.put(0x01, 5); w.put(e.zone or 0, 10);
        if not e.anon then
            w.put(0x02, 5); w.put(e.nation or 0, 2);
            w.put(0x03, 5); w.put(e.mjob or 1, 5); w.put(e.sjob or 0, 5);
            w.put(0x04, 5); w.put(e.mlvl or 1, 8); w.put(e.slvl or 0, 8);
            w.put(0x05, 5); w.put(e.race or 1, 4);
            w.put(0x10, 5); w.put(e.rank or 1, 8);
        end
        w.put(0x06, 5); w.put((e.flags or 0) % 65536, 16);
        w.put(0x08, 5); w.put(e.id or 1, 20);
        w.put(0x0E, 5); w.put(0, 32);
        if e.comment then w.put(0x11, 5); w.put(e.comment, 32); end
        w.put(0x16, 5); w.put(e.flags or 0, 32);
        w.put(0x17, 5); w.put(e.lang or 2, 16);
        local b = w.bytes();
        p[o + 1] = #b;
        for i, v in ipairs(b) do p[o + 1 + i] = v; end
        o = o + 1 + #b;
    end
    p[0x08 + 1], p[0x09 + 1] = o % 256, math.floor(o / 256);
    p[0x0A + 1] = last and 0x80 or 0;
    p[0x0B + 1] = 0x80;
    p[0x0E + 1], p[0x0F + 1] = total % 256, math.floor(total / 256);
    for _ = 1, 0x14 do p[#p + 1] = 0; end
    return p;
end

test('search answer: two pages; anonymous players without jobs; flags; comments', function ()
    reset();
    local out = {};
    social.readSearch(answer({ { name = 'Pal', zone = 118, mjob = 6, mlvl = 12, race = 6, flags = 0x8010, comment = 0x11, id = 9 },
        { name = 'Ayame', zone = 100, anon = true, flags = 0x4000 } }, 120, false), out);
    eq(out.done, nil, 'not the last page');
    social.readSearch(answer({ { name = 'Zed', zone = 246, mjob = 1, mlvl = 75, sjob = 13, slvl = 37 } }, 120, true), out);
    eq(out.done, true, 'the last');
    eq(#out.items, 3, 'both pages'); eq(out.total, 120, 'how many match (more than shown)');
    local pal, ay = out.items[1], out.items[2];
    eq(pal.flags, 0x8010, 'flags (the 32-bit field)'); eq(pal.comment, 0x11, 'comment type');
    eq(ay.anon, true, 'anonymous'); eq(ay.mjob, nil, 'no job'); eq(ay.race, nil, 'no race');
    eq(social.raceName(pal.race), 'Tarutaru (F)', 'race'); eq(social.raceName(nil), '', 'none');
    local wrong = answer({ { name = 'X' } }, 1, true);
    wrong[0x0B + 1] = 0x95;
    eq(#social.readSearch(wrong, {}).items, 0, 'not a search answer');
end);

test('search: asked through the search server; the result kept; an error kept', function ()
    reset();
    social.cond.name = 'Pal';
    local res = social.search();
    eq(#G.sent, 1, 'asked'); eq(G.sent[1].body[0x0B + 1], 0x03, 'a player search');
    eq(res.busy, true, 'waiting'); eq(social.res, res, 'the last search');
    local out = social.readSearch(answer({ { name = 'Pal', zone = 118 } }, 1, true), {});
    G.sent[1].done(out);
    eq(res.busy, false, 'answered'); eq(#res.items, 1, 'one'); eq(res.total, 1, 'of one');
    local r2 = social.search({ name = 'Nobody', where = 'here' });
    G.sent[2].done(nil, 'no answer');
    eq(r2.err, 'no answer', 'why not');
    eq(r2.cond.where, 'here', 'its conditions kept');
end);

test('search: over a socket (ahsearch.raw), answered and decrypted as the server does', function ()
    reset();
    local ahs = require('modules.ui.ahsearch');
    local realSock, realNow, realSend = ahs.socket, ahs.now, social.send;
    social.send = function (...) ahs.raw(...); end
    ahs.now = function () return 0; end
    local sentData, chunks = {}, {};
    local conn = {
        settimeout = function () end,
        connect = function () return 1; end,
        send = function (_, d, i) sentData[#sentData + 1] = d:sub(i or 1); return #d; end,
        receive = function () local c = table.remove(chunks, 1); if c then return nil, 'timeout', c; end return nil, 'timeout', ''; end,
        close = function () end,
    };
    ahs.socket = function () return { tcp = function () return conn; end, select = function () return nil, { conn }; end }; end
    ahs.queue, ahs.cur = {}, nil;
    local c = social.defaults();
    c.name = 'Pal';
    local res = social.search(c);
    ahs.tick(); ahs.tick();
    eq(#sentData, 1, 'sent');
    local req = { sentData[1]:byte(1, -1) };
    local key4 = { req[#req - 3], req[#req - 2], req[#req - 1], req[#req] };
    local body = social.searchBody(c, G.zone);
    local key = {};
    for i = 1, 16 do key[i] = xc.KEY[i]; end
    for i = 1, 4 do key[16 + i] = key4[i]; end
    for i = 1, 4 do key[20 + i] = body[#body - 4 + i]; end
    local w = xc.wrapAnswer(answer({ { name = 'Pal', zone = 118 }, { name = 'Palpal', zone = 100 } }, 2, true), xc.md5(key, 0, 24), key4);
    chunks[1] = str(w);
    ahs.tick();
    eq(res.busy, false, 'answered'); eq(#res.items, 2, 'both'); eq(res.err, nil, 'no error');
    ahs.socket, ahs.now, social.send = realSock, realNow, realSend;
    ahs.queue, ahs.cur = {}, nil;
end);

test("closing the Auction House doesn't cancel a player search", function ()
    local ahs = require('modules.ui.ahsearch');
    ahs.queue, ahs.cur = {}, nil;
    ahs.raw(bytes(0x18), function () end, function () end, 'player search');
    ahs.ask('list', 22, function () end);
    ahs.clear();
    eq(#ahs.queue, 1, 'the search stays'); eq(ahs.queue[1].kind, 'raw', 'it is the search');
    ahs.queue, ahs.cur = {}, nil;
end);

-- ---------------------------------------------------------------- the list

local LIST = {
    { name = 'Pal', zone = 118, mjob = 6, mlvl = 12, race = 6, nation = 2, rank = 3, lang = 2, flags = 0x8000 },
    { name = 'Ayame', zone = 100, anon = true, flags = 0x4000, lang = 1 },
    { name = 'Zed', zone = 246, mjob = 1, mlvl = 75, race = 8, nation = 1, rank = 10, lang = 3, flags = 0 },
    { name = 'Bob', zone = 118, mjob = 1, mlvl = 30, race = 1, nation = 0, rank = 1, lang = 2, flags = 0x2000 },
};
local function names(list) local t = {}; for _, e in ipairs(list) do t[#t + 1] = e.name; end return table.concat(t, ','); end

test('list: filters (a part of the name, job, area, seeking a party)', function ()
    reset();
    eq(names(social.view(LIST, {})), 'Ayame,Bob,Pal,Zed', 'all, by name');
    eq(names(social.view(LIST, { text = 'A' })), 'Ayame,Pal', 'a part of the name, any case');
    eq(names(social.view(LIST, { text = '  ed ' })), 'Zed', 'trimmed');
    eq(names(social.view(LIST, { job = 1 })), 'Bob,Zed', 'warriors');
    eq(names(social.view(LIST, { zone = 118 })), 'Bob,Pal', 'Buburimu');
    eq(names(social.view(LIST, { seeking = true })), 'Pal', 'seeking a party');
    eq(names(social.view(LIST, { job = 1, zone = 246 })), 'Zed', 'together');
    eq(names(social.view(nil, {})), '', 'no list');
end);

test('list: each column sorts, both ways; ties by name', function ()
    reset();
    eq(names(social.view(LIST, { order = 'name', desc = true })), 'Zed,Pal,Bob,Ayame', 'Z-A');
    eq(names(social.view(LIST, { order = 'job' })), 'Zed,Bob,Pal,Ayame', 'by job, higher level first; anonymous last');
    eq(names(social.view(LIST, { order = 'level' })), 'Ayame,Pal,Bob,Zed', 'by level');
    eq(names(social.view(LIST, { order = 'level', desc = true })), 'Zed,Bob,Pal,Ayame', 'high first');
    eq(names(social.view(LIST, { order = 'area' })), 'Bob,Pal,Zed,Ayame', 'by area name (Buburimu x2, Port Jeuno, West Ronfaure)');
    eq(names(social.view(LIST, { order = 'race' })), 'Bob,Pal,Zed,Ayame', 'by race');
    eq(names(social.view(LIST, { order = 'nation' })), 'Bob,Zed,Pal,Ayame', "San d'Oria, Bastok, Windurst");
    eq(names(social.view(LIST, { order = 'lang' })), 'Bob,Pal,Ayame,Zed', 'by language (E, E, J, JE)');
    eq(names(social.view(LIST, { order = 'nonsense' })), 'Ayame,Bob,Pal,Zed', 'unknown: by name');
end);

test('list: the filters offer the jobs and areas in it', function ()
    reset();
    local jobs, zones = social.choices(LIST);
    local function labels(t) local o = {}; for _, x in ipairs(t) do o[#o + 1] = x[2]; end return table.concat(o, ','); end
    eq(labels(jobs), 'Any job,WAR,THF', 'jobs, once each');
    eq(labels(zones), 'Any area,Buburimu Peninsula,Port Jeuno,West Ronfaure', 'areas, by name');
    eq(social.langs(3), 'JE', 'languages');
end);

-- ---------------------------------------------------------------- comments

test('search comments: asked by id, read, kept a minute; yours set with 0x0E0', function ()
    reset();
    local b = social.commentBody(0x12345);
    eq(b[0x0B + 1], 0x08, 'a comment request'); eq(hex(b, 0x11, 0x14), '45230100', 'the id at 0x10');
    local c = social.comment(9);
    eq(c.busy, true, 'asked'); eq(#G.sent, 1, 'once');
    social.comment(9);
    eq(#G.sent, 1, 'not again while waiting');
    local p = bytes(0x9C);
    p[0x0B + 1] = 0x88; u32(p, 0x18, 9);
    name(p, 0x1E, 'Need a healer for Valkurm   ');
    for i = 0x1E + 29, 0x98 do p[i] = 0x20; end
    local out = social.readComment(p, {});
    eq(out.text, 'Need a healer for Valkurm', 'padding trimmed'); eq(out.id, 9, 'whose'); eq(out.done, true, 'one page');
    G.sent[1].done(out);
    eq(c.text, 'Need a healer for Valkurm', 'kept'); eq(c.busy, false, 'answered');
    G.now = G.now + 30; social.comment(9); eq(#G.sent, 1, 'kept a minute');
    G.now = G.now + 31; social.comment(9); eq(#G.sent, 2, 'then asked again');
    G.sent[2].done(nil, 'no answer');
    eq(c.text, '', 'no answer: no comment');
    eq(social.comment(0), nil, 'no id');
    local t = social.commentPacket('Selling crystals', 0x41);
    eq(#t, 0x98, 'size'); eq(t[1], 0xE0, 'id'); eq(t[2], (0x98 / 4) * 2, 'header size');
    local txt = {};
    for i = 0x04 + 1, 0x04 + 16 do txt[#txt + 1] = t[i]; end
    eq(str(txt), 'Selling crystals', 'the text at 0x04');
    eq(t[0x94 + 1], 0x41, 'its type at 0x94');
    eq(social.commentPacket('', 0x41)[0x94 + 1], 0, 'an empty comment has no type');
    local long = social.commentPacket(('x'):rep(200), 0);
    eq(long[0x04 + 123], 0x78, 'the 123rd byte'); eq(long[0x04 + 124], 0, '123 bytes at most');
    eq(social.setComment('Selling crystals', 0x41), true, 'sent');
    eq(G.packets[#G.packets].id, 0x0E0, 'as 0x0E0');
    eq(social.comments[3].text, 'Selling crystals', 'yours known at once');
    eq(social.commentType(0x52), 'Linkshell: recruiting', 'type names');
end);

-- ---------------------------------------------------------------- the blacklist

local function list041(entries, flags)
    local b = bytes(0xF8);
    b[1] = 0x41; b[2] = (0xF8 / 4) * 2;
    for k, e in ipairs(entries) do
        local o = 0x04 + (k - 1) * 20;
        u32(b, o, e[1]); name(b, o + 4, e[2]);
    end
    b[0xF4 + 1], b[0xF5 + 1] = flags, #entries;
    social.packet_in({ id = 0x041, data = str(b) });
end
local function edit042(id, n, mode)
    local b = bytes(0x1C);
    b[1] = 0x42; b[2] = (0x1C / 4) * 2;
    u32(b, 0x04, id); name(b, 0x08, n); b[0x18 + 1] = mode;
    social.packet_in({ id = 0x042, data = str(b) });
end

test('blacklist: asked with 0x03C; the 0x041s read (12 a packet, the last marked)', function ()
    reset();
    eq(social.blackAsk(), true, 'asked');
    eq(G.packets[1].id, 0x03C, '0x03C'); eq(#G.packets[1].t, 0x1C, 'its size');
    eq(social.blackAsk(), false, 'not again within 10 s');
    G.now = G.now + 11;
    eq(social.blackAsk(), true, 'again later');
    local first = {};
    for k = 1, 12 do first[k] = { 100 + k, 'Name' .. string.char(64 + k) }; end
    list041(first, 0x00);
    eq(social.black.got, false, 'more to come');
    list041({ { 200, 'Zz' }, { 201, 'Aa' } }, 0x02);
    eq(social.black.got, true, 'the last'); eq(#social.black.list, 14, 'both packets');
    eq(social.blacklisted('namec'), true, 'any case'); eq(social.blacklisted('Nobody'), false, 'not on it');
    list041({ { 300, 'Only' } }, 0x03);
    eq(#social.black.list, 1, 'a new list replaces the old');
    list041({}, 0x03);
    eq(#social.black.list, 0, 'an empty list');
end);

test('blacklist: add and remove with 0x03D; the 0x042 answers', function ()
    reset();
    list041({ { 1, 'Bob' } }, 0x02);
    local ok = social.blackEdit('pal');
    eq(ok, true, 'sent');
    local t = G.packets[#G.packets].t;
    eq(G.packets[#G.packets].id, 0x03D, '0x03D'); eq(#t, 0x1C, 'size');
    eq(str({ t[0x08 + 1], t[0x08 + 2], t[0x08 + 3] }), 'Pal', 'the name at 0x08'); eq(t[0x08 + 4], 0, 'ended');
    eq(t[0x18 + 1], 0, 'add');
    edit042(77, 'Pal', 0);
    eq(social.blacklisted('Pal'), true, 'added'); eq(social.black.msg, 'Pal added.', 'said');
    local again, why = social.blackEdit('Pal');
    eq(again, false, 'already on it'); eq(why, 'Pal is already on it.', 'why');
    eq(social.blackEdit('Bob', true), true, 'remove');
    eq(G.packets[#G.packets].t[0x18 + 1], 1, 'remove: 1');
    edit042(5, 'Bob', 1);
    eq(social.blacklisted('Bob'), false, 'removed'); eq(social.black.msg, 'Bob removed.', 'said');
    local gone, why2 = social.blackEdit('Bob', true);
    eq(gone, false, 'not on it'); eq(why2, 'Bob is not on it.', 'why');
    social.blackEdit('Ghost');
    edit042(0, '', 2);
    eq(social.blacklisted('Ghost'), false, 'refused'); eq(social.black.msg, 'Could not add Ghost.', 'why');
    eq(select(2, social.blackEdit('  ')), 'No name.', 'no name');
    eq(names(social.blackView('', false)), 'Pal', 'the list');
    list041({ { 1, 'Cid' }, { 2, 'adam' }, { 3, 'Bea' } }, 0x02);
    eq(names(social.blackView('', false)), 'adam,Bea,Cid', 'by name, any case');
    eq(names(social.blackView('', true)), 'Cid,Bea,adam', 'Z-A');
    eq(names(social.blackView('e', false)), 'Bea', 'filtered');
end);

-- ---------------------------------------------------------------- the game's commands

test('/sea: its words as conditions', function ()
    reset();
    local c = social.parseSea('');
    eq(c.where, 'here', 'your area'); eq(c.name, '', 'anyone');
    c = social.parseSea('all whm 30-40 natghast');
    eq(c.where, 'world', 'all'); eq(c.job, 3, 'WHM'); eq(c.lo, 30, 'from'); eq(c.hi, 40, 'to'); eq(c.name, 'Natghast', 'name');
    c = social.parseSea('ALL Galka Bastok 75');
    eq(c.race, 4, 'Galka'); eq(c.nation, 1, 'Bastok'); eq(c.lo, 75, 'level'); eq(c.hi, 75, 'one level');
    c = social.parseSea('all taru windurst pal extra');
    eq(c.race, 2, 'taru'); eq(c.nation, 2, 'Windurst'); eq(c.name, 'Pal', 'the first name only');
end);

test('commands: /sea and /search search and open Player Search; /blacklist edits and opens Blacklist', function ()
    reset();
    eq(social.command('/sea all thf'), true, 'taken');
    eq(#G.sent, 1, 'searched'); eq(G.opened[1], 'search', 'Player Search');
    eq(social.cond.job, 6, 'the form has it');
    eq(social.command('/search Pal'), true, '/search too');
    eq(social.command('/SEA'), true, 'any case');
    eq(social.command('/blacklist'), true, '/blacklist'); eq(G.opened[#G.opened], 'black', 'the Blacklist tab');
    eq(social.command('/blacklist add Pal'), true, 'add');
    eq(G.packets[#G.packets].id, 0x03D, 'sent'); eq(G.packets[#G.packets].t[0x18 + 1], 0, 'as an add');
    edit042(9, 'Pal', 0);
    eq(social.command('/blacklist delete pal'), true, 'delete');
    eq(G.packets[#G.packets].t[0x18 + 1], 1, 'as a removal');
    social.command('/blacklist add Pal');
    eq(#G.said, 1, 'already on it: said'); eq(G.said[1], 'Blacklist: Pal is already on it.', 'why');
    eq(social.command('/seacom'), true, '/seacom'); eq(G.opened[#G.opened], 'comment', 'the comment box');
    eq(social.command('/seacomup'), false, "/seacomup: the game's");
    eq(social.command('/tell Pal hi'), false, 'others: the game\'s');
    eq(social.command('/friendlist'), true, '/friendlist'); eq(G.opened[#G.opened], 'friends', 'the Friend List tab');
    eq(social.command('/flist'), true, '/flist (its short form)'); eq(G.opened[#G.opened], 'friends', 'the same tab');
    social.on = function () return false; end
    eq(social.command('/sea all'), false, "XIHQ off: the game's");
end);

test('Player Search opened: anyone, anywhere searched; not again while under way or fresh; again on new conditions', function ()
    reset();
    social.res, social.cond = nil, social.defaults();
    social.autoSearch();
    eq(#G.sent, 1, 'searched at once'); eq(social.res.cond.where, 'world', 'anywhere'); eq(social.res.cond.job, 0, 'any job');
    social.autoSearch();
    eq(#G.sent, 1, 'not while under way');
    G.sent[1].done({ items = {}, total = 0 });
    G.now = G.now + 5; social.autoSearch();
    eq(#G.sent, 1, 'fresh: kept');
    social.cond.job = 3; social.autoSearch();
    eq(#G.sent, 2, 'new conditions: at once');
    G.sent[2].done(nil, 'timeout');
    social.autoSearch();
    eq(#G.sent, 3, 'no answer last time: again');
    G.sent[3].done({ items = {}, total = 0 });
    G.now = G.now + social.FRESH; social.autoSearch();
    eq(#G.sent, 4, 'stale: again');
    social.cond = social.defaults();
    social.res = nil;
end);

test("your status: 0x0DC as the game builds it (seeking, anonymous; set or clear); the server's 0x0B4 read", function ()
    reset();
    social.me = nil;
    eq(social.setMine('seeking', true), true, 'sent');
    local p = G.packets[#G.packets];
    eq(p.id, 0x0DC, '0x0DC'); eq(#p.t, 0x14, '0x14 bytes'); eq(p.t[2], (0x14 / 4) * 2, 'its size');
    eq(p.t[0x04 + 1], 0x01, 'the seeking bit'); eq(p.t[0x10 + 1], 1, 'set');
    social.setMine('anon', false);
    p = G.packets[#G.packets];
    eq(p.t[0x04 + 1], 0x04, 'the anonymous bit'); eq(p.t[0x10 + 1], 2, 'cleared');
    social.setMine('away', true);
    p = G.packets[#G.packets];
    eq(p.t[0x04 + 1], 0x02, 'the away bit (as /away)'); eq(p.t[0x10 + 1], 1, 'set');
    eq(social.setMine('nonsense', true), false, 'nothing else');
    eq(social.me, nil, 'not guessed from the click');
    local b = bytes(0x18); b[1] = 0xB4; b[2] = (0x18 / 4) * 2; b[0x04 + 1] = 0x05;
    social.packet_in({ id = 0x0B4, data = str(b) });
    eq(social.me.seeking, true, 'seeking'); eq(social.me.anon, true, 'anonymous'); eq(social.me.away, false, 'not away');
    b[0x04 + 1] = 0; social.packet_in({ id = 0x0B4, data = str(b) });
    eq(social.me.seeking, false, 'cleared');
    social.me = nil;
end);

-- ---------------------------------------------------------------- the game's own menus

test("the game's menus left open under its search (main menu, Region Info): each closed too; later, its own", function ()
    reset();
    local menu, escs = 'searchma', {};
    social.sys = { on = function () return true; end, menu = function () return menu; end,
        busy = function () return false; end, esc = function (m) escs[#escs + 1] = m; end };
    social.under = nil;
    social.tick();
    eq(escs[1], 'searchma', 'an Esc for its search'); eq(#G.opened, 1, 'Player Search');
    menu = ''; G.now = G.now + 0.2; social.tick();
    menu = 'region'; G.now = G.now + 0.2; social.tick();
    eq(escs[2], 'region', 'the menu under it: an Esc for it too'); eq(#G.opened, 1, 'no tab for it');
    menu = ''; G.now = G.now + 0.2; social.tick();
    menu = 'menuwind'; G.now = G.now + 0.2; social.tick();
    eq(escs[3], 'menuwind', 'and the one under that');
    menu = ''; G.now = G.now + 0.2; social.tick();
    menu = 'inline'; G.now = G.now + 0.2; social.tick();
    eq(#escs, 3, "the game's chat line: not this");
    menu = ''; G.now = G.now + 5; social.tick();
    menu = 'menuwind'; social.tick();
    eq(#escs, 3, 'the main menu opened on its own later: left be');
    social.sys, social.under = nil, nil; social.closing = nil;
end);

test("an Esc for a menu goes to that menu's own input (the game's MenuInput); a key when it can't", function ()
    local ag = require('modules.ui.ahgame');
    local real = { a = ag.addresses, m = ag.menus, i = ag.call.input, t = social.escTap };
    local got, taps = {}, 0;
    ag.addresses = function () return { INPUT = 0x1234 }; end
    ag.menus = function () return { { entry = 0x10, name = 'logwindo' }, { entry = 0x20, name = 'menuwind' } }; end
    ag.call.input = function (f, menu, key) got[#got + 1] = ('%X:%X:%d'):format(f, menu, key); end
    social.escTap = function () taps = taps + 1; end
    eq(social.menuEsc('menuwind'), 'menu'); eq(got[1], '1234:20:6', 'MenuInput(its entry, Esc)');
    eq(social.menuEsc('searchma'), 'key', 'not listed: a key'); eq(taps, 1);
    ag.addresses = function () return false; end
    eq(social.menuEsc('menuwind'), 'key', 'not found on this client: a key');
    ag.addresses, ag.menus, ag.call.input, social.escTap = real.a, real.m, real.i, real.t;
end);

test("the game's search, blacklist and friend list menus: closed with Esc, Social opened; covered", function ()
    reset();
    local menu, escs, on = 'scresult', 0, true;
    social.sys = { on = function () return on; end, menu = function () return menu; end, front = function () return true; end,
        busy = function () return false; end, esc = function () escs = escs + 1; end };
    social.tick();
    eq(escs, 1, 'an Esc'); eq(G.opened[1], 'search', 'Player Search instead');
    social.tick();
    eq(escs, 1, 'not every frame');
    G.now = G.now + 0.31; social.tick();
    eq(escs, 2, 'again after a moment'); eq(#G.opened, 1, 'opened once');
    menu = ''; social.tick();
    eq(social.closing, nil, 'closed');
    menu = 'blklist'; social.tick();
    eq(G.opened[2], 'black', 'the blacklist: Blacklist');
    menu = ''; social.tick();
    -- it won't close: given up a while
    menu = 'searchma';
    for _ = 1, 40 do G.now = G.now + 0.31; social.tick(); if social.gaveUp then break; end end
    eq(social.gaveUp ~= nil, true, 'given up'); local n = escs;
    G.now = G.now + 1; social.tick();
    eq(escs, n, 'resting');
    menu = 'friend'; social.closing, social.gaveUp = nil, nil; n = escs; social.tick();
    eq(escs, n + 1, 'the friend list: closed too'); eq(G.opened[#G.opened], 'friends', 'the Friend List tab');
    menu = ''; social.tick(); n = escs;
    on = false; menu = 'scresult'; social.tick();
    eq(escs, n, 'XIHQ off: left be');
    social.sys = nil;
    -- the game's window in the background (as in the runner's check: closing logged, no Esc sent, the menu left
    -- open and hidden): the Esc goes in the game's key state all the same
    local taps = {};
    package.loaded['modules.keys.init'] = { tap = function (k, n) taps[#taps + 1] = k .. 'x' .. n; end };
    local cm = require('modules.ui.cmdmenu');
    local was = { cm.sys.on, cm.sys.menu, cm.sys.busy, cm.sys.front };
    cm.sys.on, cm.sys.menu = function () return true; end, function () return 'searchma'; end;
    cm.sys.busy, cm.sys.front = function () return false; end, function () return false; end;
    social.closing, social.gaveUp = nil, nil;
    social.tick();
    eq(table.concat(taps, ','), '1x3', 'an Esc in the key state of the game, its window behind');
    cm.sys.on, cm.sys.menu, cm.sys.busy, cm.sys.front = was[1], was[2], was[3], was[4];
    package.loaded['modules.keys.init'] = nil; social.closing, social.gaveUp = nil, nil;
    local menugap = require('modules.ui.menugap');
    for _, m in ipairs({ 'scresult', 'blklist', 'blkmain', 'searchma', 'scsibori', 'sccomls', 'friend', 'flistmai', 'flmes' }) do
        eq(menugap.covered(m), true, m .. ' covered');
    end
end);

-- ---------------------------------------------------------------- the live game: Player Search through its /sea

-- A fake of the game's memory: the search store as dumped from XI Forever's client on 2026-12-09 (/sea all,
-- 1298 found): the "[1298]" row, then players 0x4C bytes apart.
local function fakeGame(players, total, pending)
    local M = { b = {}, pending = pending or 0 };
    local function put(a, v, n) for k = 0, n - 1 do M.b[a + k] = math.floor(v / 256 ^ k) % 256; end end
    local function puts(a, s) for k = 1, #s do M.b[a + k - 1] = s:byte(k); end end
    local SIG, GLOBAL, PEND, STORE, ENT = 0x1000, 0x2000, 0x2100, 0x3000, 0x4000;
    put(SIG + 0x0C, PEND, 4); put(SIG + 0x13, GLOBAL, 4); put(GLOBAL, STORE, 4);
    put(STORE + 0x08, #players + 1, 2); put(STORE + 0x0C, total, 4); put(STORE + 0x20, ENT, 4);
    put(ENT, 1, 1); puts(ENT + 5, ('[%d]'):format(total));
    for i, p in ipairs(players) do
        local e = ENT + i * 0x4C;
        puts(e + 8, p[1]); put(e + 0x20, p[2], 1); put(e + 0x21, p[3], 1); put(e + 0x22, 1, 1);
        put(e + 0x24, p[4], 1); put(e + 0x25, p[5], 1); put(e + 0x26, p[6], 1); put(e + 0x27, p[7], 1);
        put(e + 0x2C, p[8], 2); put(e + 0x34, p[9] or 0, 4);
    end
    local function r(a, n) local v = 0; for k = n - 1, 0, -1 do v = v * 256 + (M.b[a + k] or 0); end return v; end
    M.mem = {
        find = function () return SIG; end,
        r8 = function (a) return r(a, 1); end,
        r16 = function (a) if a == PEND then return M.pending; end return r(a, 2); end,
        r32 = function (a) return r(a, 4); end,
        str = function (a, n) local c = {}; for k = 0, n - 1 do c[#c + 1] = string.char(M.b[a + k] or 0); end return table.concat(c); end,
    };
    return M;
end

local DUMP = {   -- (name, nation, race, mjob, sjob, mlvl, slvl, zone, flags) as the dump has them
    { 'Alan', 2, 1, 1, 2, 5, 2, 238 }, { 'Alard', 2, 2, 3, 0, 16, 0, 193, 0x2000 },
    { 'Aldor', 1, 6, 3, 0, 10, 0, 234 }, { 'Alel', 1, 2, 6, 0, 14, 0, 118, 0x2000 },
};

local function liveGame(fake)
    local sg = require('modules.ui.seagame');
    sg.mem, sg.found, sg.ask, sg.onDone = fake.mem, nil, nil, nil;
    sg.now = function () return G.now; end
    local lines = {};
    sg.queue = function (l) lines[#lines + 1] = l; end
    social.retail = function () return true; end
    return sg, lines;
end
local function forever()
    social.retail = function () return require('lib.xifoworld').retail(); end
    local sg = require('modules.ui.seagame');
    sg.found, sg.ask, sg.onDone = nil, nil, nil;
    social.ownLine = nil;
end

test("the live game's search store read as the game lists it (the dump's fields)", function ()
    reset();
    local fake = fakeGame(DUMP, 1298);
    local sg = liveGame(fake);
    local out = sg.read();
    eq(out.total, 1298); eq(#out.items, 4, 'the [1298] row left out');
    local a = out.items[1];
    eq(a.name, 'Alan'); eq(a.mjob, 1); eq(a.sjob, 2); eq(a.mlvl, 5); eq(a.slvl, 2); eq(a.zone, 238);
    eq(a.race, 1); eq(a.nation, 2); eq(a.rank, 1);
    eq(out.items[2].flags, 0x2000, 'in a party');
    forever();
end);

test('the live game: a typed /sea is the game\'s, its results XIHQ\'s; its results menu read, then closed', function ()
    reset();
    local fake = fakeGame(DUMP, 1298, 1);
    local sg = liveGame(fake);
    local menu, escs = '', {};
    social.sys = { on = function () return true; end, menu = function () return menu; end,
        busy = function () return false; end, esc = function (m) escs[#escs + 1] = m; end };
    eq(social.leftToGame('scresult'), false, 'its results menu: XIHQ\'s');
    eq(social.leftToGame('sccompar'), true, 'comments stay the game\'s');
    eq(social.searchShown(), true, 'Player Search shown');
    eq(social.command('/sea all war'), false, 'the game gets the line');
    eq(G.opened[1], 'search'); eq(social.res.busy, true); eq(social.res.cond.job, 1);
    menu = 'scresult'; social.tick();
    eq(#escs, 0, 'the game still waits for its rows: not closed yet');
    fake.pending = 0; G.now = G.now + 0.1; social.tick();
    eq(social.res.busy, false); eq(#social.res.items, 4); eq(social.res.total, 1298);
    eq(escs[1], 'scresult', 'then closed');
    eq(sg.ask, nil, 'answered');
    eq(social.command('/sea'), true, 'bare /sea: XIHQ\'s form, not the game\'s menu');
    social.sys = nil; forever();
end);

test('the live game: XIHQ\'s own search goes as the game\'s /sea; what it can\'t ask is filtered', function ()
    reset();
    local fake = fakeGame(DUMP, 1298, 0);
    local sg, lines = liveGame(fake);
    social.search({ name = 'al', where = 'world', job = 3, lo = 10, hi = 20, nation = 1 });
    eq(lines[1], '/sea all whm 10-20', 'the line');
    eq(social.command(lines[1]), false, 'it comes back: the game\'s'); eq(social.ownLine, nil);
    eq(sg.ask ~= nil, true, 'waiting');
    fake.pending = 1; social.tick(); fake.pending = 0;
    social.tick(); G.now = G.now + 2; social.tick();   -- answered, no results menu: read a moment later
    local names = {};
    for _, e in ipairs(social.res.items) do names[#names + 1] = e.name; end
    eq(table.concat(names, ' '), 'Aldor Alel', 'nation 1 only'); eq(social.res.total, 2, 'counted as shown');
    -- never answered
    social.search({ where = 'here', job = 0, lo = 1, hi = 99 });
    eq(lines[2], '/sea', 'your area');
    G.now = G.now + 11; social.tick();
    eq(social.res.err, 'no answer');
    forever();
end);

test('the live game without the known search store: the game\'s own, no Player Search', function ()
    reset();
    local fake = fakeGame(DUMP, 1);
    fake.mem.find = function () return 0; end
    liveGame(fake);
    eq(social.viaGame(), false); eq(social.searchShown(), false);
    eq(social.leftToGame('scresult'), true);
    eq(social.command('/sea all'), false);
    eq(#G.opened, 0, 'nothing of XIHQ\'s');
    forever();
end);

return results;
