-- Tests for the Friend List's reader (modules/ui/friends): PlayOnline's array found through its getter's code,
-- entries read from memory (Petpal's and Nyanell's records as the game held them on 2026-12-09, online and off),
-- the search for what online friends are doing, and the tab's sort and filter.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

local friends = require('modules.ui.friends');

local MEM;
local function put(a, hex)
    for b in hex:gmatch('%x%x') do MEM[a] = tonumber(b, 16); a = a + 1; end
end
local function put32(a, v) for k = 0, 3 do MEM[a + k] = math.floor(v / 256 ^ k) % 256; end end
local function putStr(a, s) for k = 1, #s do MEM[a + k - 1] = s:byte(k); end end
local function r8(a) return MEM[a] or 0; end

local STUB, TBL, FN, ARR = 0x1000, 0x3000, 0x4000, 0x10000;

local function reset(opts)
    opts = opts or {};
    MEM = {};
    friends.at, friends.cache, friends.info, friends.asking = nil, { at = nil, list = nil }, {}, nil;
    friends.find = function (sig) eq(sig, friends.SIG, 'the signature'); return opts.noStub and 0 or STUB; end
    friends.r8 = r8;
    friends.r16 = function (a) return r8(a) + r8(a + 1) * 256; end
    friends.r32 = function (a) return r8(a) + r8(a + 1) * 256 + r8(a + 2) * 65536 + r8(a + 3) * 16777216; end
    friends.rstr = function (a, n) local c = {}; for k = 0, n - 1 do c[#c + 1] = string.char(r8(a + k)); end return table.concat(c); end
    friends.now = function () return opts.now and opts.now() or 0; end
    friends.searches = {};
    friends.search = function (name, done) friends.searches[#friends.searches + 1] = { name = name, done = done }; end
    put(STUB, 'A1'); put32(STUB + 1, 0x2000); put(STUB + 5, 'FFA09C020000');
    put32(0x2000, TBL);
    put32(TBL + 0x29C, FN);
    put(FN + 0x27, opts.badCode and '9090' or '81C1'); put32(FN + 0x29, ARR);
end

-- the records as flprobe read them: online at 14:28:29 (Petpal in a second client, Nyanell a bot); offline,
-- Petpal at login (14:02:08) and Nyanell after the friendship came in (14:04:12)
local function petpal(slot, online)
    local a = ARR + slot * 0xB0;
    if online then
        put(a, '8889D16600000000002801C003000000' .. '18DE455CA2010000010001000500000005000000');
    else
        put(a, '8889D16600000000000000C001000000');
    end
    put(a + 0x98, 'D507000000000000'); putStr(a + 0xA0, 'Petpal');
end
local function nyanell(slot, online)
    local a = ARR + slot * 0xB0;
    if online then
        put(a, '22E5916700000000042801C003000000E8263F5CA201000001000100002400F40024F400');
    else
        put(a, '22E5916700000000042801C003000000');
    end
    put(a + 0x98, '81DE800200000000'); putStr(a + 0xA0, 'Nyanell');
end

test("located through the getter's code; other code: not guessed", function ()
    reset();
    local at = friends.locate();
    eq(at and at.arr, ARR, 'the array');
    reset({ badCode = true });
    eq(friends.locate(), false, 'other code: not guessed');
    eq(friends.readAll(), nil, 'nothing read');
    reset({ noStub = true });
    eq(friends.locate(), false, 'no stub: none');
end);

test('entries as the game held them: names, accounts; online by the character sub-record; holes skipped', function ()
    reset();
    petpal(0, false); nyanell(1, false);
    local list = friends.readAll();
    eq(#list, 2, 'two');
    eq(list[1].name, 'Petpal', 'Petpal'); eq(list[1].account, 1002, 'her account');
    eq(list[2].name, 'Nyanell', 'Nyanell'); eq(list[2].account, 21000000, 'a bot account');
    eq(list[1].online, false, 'Petpal offline (no presence yet)');
    eq(list[2].online, false, 'Nyanell offline (the bit, no character)');
    petpal(0, true); nyanell(1, true);
    list = friends.readAll();
    eq(list[1].online and list[1].charid, 5, 'Petpal online, her character');
    eq(list[2].online and list[2].charid, 16000000, 'Nyanell online');
    put32(ARR + 0x98, 0);
    list = friends.readAll();
    eq(#list, 1, 'one'); eq(list[1].slot, 1, 'slot 1');
end);

test('online friends searched for by name (one at a time, once a minute); the answer fills job, area, race', function ()
    local t = 0;
    reset({ now = function () return t; end });
    petpal(0, true); nyanell(1, false);
    local list = friends.list();
    eq(#friends.searches, 1, 'one search'); eq(friends.searches[1].name, 'Petpal', 'for the online one');
    t = 0.6; friends.list();
    eq(#friends.searches, 1, 'not while one is out');
    friends.searches[1].done({ items = {
        { name = 'Petpalx', mjob = 1, mlvl = 1 },
        { name = 'Petpal', mjob = 14, mlvl = 75, sjob = 0, zone = 100, race = 1, nation = 2 } } });
    t = 1.2; list = friends.list();
    local e = list[1];
    eq(e.mjob .. ' ' .. e.mlvl .. ' ' .. e.zone .. ' ' .. e.race .. ' ' .. e.nation, '14 75 100 1 2', 'her own entry');
    eq(list[2].mjob, nil, 'offline: nothing');
    eq(#friends.searches, 1, 'not again within the minute');
    t = 61.3; friends.list();
    eq(#friends.searches, 2, 'again after a minute');
    friends.searches[2].done(nil, 'timeout');
    t = 62; list = friends.list();
    eq(list[1].mjob, 14, 'no answer: the last one kept');
    petpal(0, false); t = 63; list = friends.list();
    eq(list[1].online, false, 'logged out'); eq(list[1].mjob, nil, 'nothing shown');
end);

test("read twice a second, not every frame; a friend logging in is seen on the next read", function ()
    local t = 0;
    reset({ now = function () return t; end });
    petpal(0, false);
    eq(friends.list()[1].online, false, 'offline');
    petpal(0, true);
    eq(friends.list()[1].online, false, 'the same read');
    t = 0.6;
    eq(friends.list()[1].online, true, 'online on the next read');
end);

test("the tab's view: online first, filters by name and online, sorts by name, job, area", function ()
    local list = {
        { name = 'Petpal', online = false },
        { name = 'Nyanell', online = true, mjob = 6, mlvl = 30, zone = 246 },
        { name = 'Bob', online = true, mjob = 1, mlvl = 75, zone = 230 },
    };
    local zn = function (z) return ({ [246] = 'Port Jeuno', [230] = "Southern San d'Oria" })[z] or ''; end
    local v = friends.view(list, {}, zn);
    eq(v[1].name .. v[2].name .. v[3].name, 'BobNyanellPetpal', 'online first (by name), then the rest');
    v = friends.view(list, { online = true }, zn);
    eq(#v, 2, 'online only');
    v = friends.view(list, { text = 'nya' }, zn);
    eq(#v == 1 and v[1].name, 'Nyanell', 'by a part of the name');
    v = friends.view(list, { order = 'name', desc = true }, zn);
    eq(v[1].name, 'Petpal', 'by name, down');
    v = friends.view(list, { order = 'job' }, zn);
    eq(v[1].name .. v[2].name, 'PetpalBob', 'by job');
    v = friends.view(list, { order = 'area' }, zn);
    eq(v[1].name, 'Petpal', 'by area: none first');
    eq(v[2].name .. v[3].name, 'NyanellBob', "Port Jeuno before Southern San d'Oria");
end);

-- ---------------------------------------------------------------- remove: XI Forever's own database only

local db = require('lib.foreverdb');
local NET = "    SQL_HOST     = '127.0.0.1',\n    SQL_PORT     = 3306,\n    SQL_LOGIN    = 'xi',\n"
    .. "    SQL_PASSWORD = 'pw',\n    SQL_DATABASE = 'xiforever',\n";
local FILES, SPAWNED, EXIT;
local function dbReset(kind, net)
    FILES, SPAWNED, EXIT = {}, {}, nil;
    FILES['D:\\XIF\\server\\settings\\network.lua'] = net or NET;
    FILES['D:\\XIF\\mariadb\\bin\\mysql.exe'] = 'MZ';
    db.jobs = {};
    db.root = function () return 'D:\\XIF\\Ashita\\'; end
    db.kind = function () return kind; end
    db.read = function (path) return FILES[path]; end
    db.write = function (path, text) FILES[path] = text; return true; end
    db.delete = function (path) FILES[path] = nil; end
    db.exists = function (path) return FILES[path] ~= nil; end
    db.shell = function () return 'C:\\W\\cmd.exe'; end
    db.spawn = function (program, args) SPAWNED[#SPAWNED + 1] = { program = program, args = args }; return {}; end
    db.poll = function () return EXIT; end
    db.kill = function () end
    db.close = function () end
    db.now = function () return 0; end
end

test("the world's database: only your own world on this PC, its files beside Ashita, a login for this PC", function ()
    dbReset('loopback');
    eq(db.home(), 'D:\\XIF\\', "Forever's folder");
    eq(db.available(), true, 'your own world');
    for _, k in ipairs({ 'none', 'coop', 'local', 'remote', 'known', 'other' }) do
        dbReset(k); eq(db.available(), false, k);
    end
    dbReset('loopback'); FILES['D:\\XIF\\mariadb\\bin\\mysql.exe'] = nil; eq(db.available(), false, 'no mysql.exe');
    dbReset('loopback', NET:gsub('127.0.0.1', '10.0.0.5')); eq(db.available(), false, 'a login for another PC');
    dbReset('loopback', ''); eq(db.available(), false, 'no login');
    dbReset('loopback'); db.kind = function () error('no world'); end; eq(db.available(), false, 'unsure');
end);

test('a query: its login in a file for mysql.exe (not the command line), deleted when done', function ()
    dbReset('loopback');
    local got;
    eq(db.run("DELETE FROM t WHERE a=1;", function (ok) got = ok; end), true, 'started');
    local s = SPAWNED[1];
    eq(s.program, 'D:\\XIF\\mariadb\\bin\\mysql.exe', 'the world\'s client');
    local cnf = s.args[1]:match('^%-%-defaults%-extra%-file=(.+)$');
    eq(cnf ~= nil and FILES[cnf] ~= nil, true, 'its login file');
    eq(FILES[cnf]:find('password=pw', 1, true) ~= nil, true, 'the password there');
    eq(table.concat(s.args, ' '):find('pw', 1, true), nil, 'never on the command line');
    eq(s.args[3] .. '|' .. s.args[5], 'xiforever|DELETE FROM t WHERE a=1;', 'the database, the query');
    db.tick(); eq(got, nil, 'still running');
    EXIT = 0; db.tick();
    eq(got, true, 'done'); eq(FILES[cnf], nil, 'its login file deleted'); eq(#db.jobs, 0);
    eq(db.run('x "y"'), false, 'double quotes refused');
    dbReset('coop'); eq(db.run('DELETE FROM t;'), false, 'a co-op visit: nothing sent'); eq(#SPAWNED, 0);
end);

test('Remove (XI Forever): the friendship deleted both ways, hidden at once, kept hidden until the game drops it', function ()
    reset(); dbReset('loopback');
    petpal(0, true); nyanell(1, true);
    friends.removed, friends.removedFor = nil, nil;
    friends.me = function () return 'Natghast', 3; end
    friends.hideFile = function (who) return 'H:\\' .. who; end
    local said = {};
    friends.say = function (m) said[#said + 1] = m; end
    eq(friends.canRemove(), true, 'offered');
    local pal = friends.friend('petpal');
    eq(pal and pal.account, 1002, 'her account');
    eq(friends.remove(pal), true, 'sent');
    eq(friends.friend('Petpal'), nil, 'hidden at once');
    eq(#friends.list(), 1, 'one left');
    eq(FILES['H:\\Natghast'], 'petpal\n', 'kept for this character');
    local sql = SPAWNED[1].args[5];
    eq(sql, 'DELETE FROM accounts_friends WHERE blacklist=0 AND ((accid=(SELECT accid FROM chars WHERE charid=3) '
        .. 'AND friend_accid=1002) OR (accid=1002 AND friend_accid=(SELECT accid FROM chars WHERE charid=3)));', 'both ways');
    EXIT = 0; friends.tick();
    eq(said[1], 'Petpal removed. Both of you restart the game for it to take full effect.', 'said');
    -- a reload: still hidden (the file)
    friends.removed, friends.cache.at = nil, nil;
    eq(friends.friend('Petpal'), nil, 'still hidden after a reload');
    -- the game restarted, its list without her: forgotten
    MEM = {}; reset(); nyanell(1, true);
    eq(#friends.list(), 1); eq(FILES['H:\\Natghast'], nil, 'forgotten');
    -- the database refused: shown again, said
    petpal(0, true); friends.cache.at = nil;
    eq(friends.remove(friends.friend('Petpal')), true);
    EXIT = 1; friends.tick();
    eq(said[#said], "Couldn't remove Petpal.", 'said'); friends.cache.at = nil;
    eq(friends.friend('Petpal') ~= nil, true, 'shown again');
end);

test('Remove elsewhere (retail, other servers, unsure): not offered, nothing sent; Add is /befriend everywhere', function ()
    for _, k in ipairs({ 'none', 'coop', 'other' }) do
        reset(); dbReset(k); petpal(0, true);
        friends.removed, friends.removedFor = nil, nil;
        friends.me = function () return 'Natghast', 3; end
        eq(friends.canRemove(), false, k);
        eq(friends.remove(friends.friend('Petpal')), false, k .. ': refused');
        eq(#SPAWNED, 0, k .. ': nothing sent'); eq(friends.friend('Petpal') ~= nil, true, k .. ': still listed');
    end
    local ran = {};
    friends.run = function (c) ran[#ran + 1] = c; end
    eq(friends.add('Petpal'), true); eq(ran[1], '/befriend Petpal');
    eq(friends.add('Pet pal; /x'), false, 'a name only');
    eq(friends.NOTE, "Remove friends in PlayOnline's Friend List.");
end);

test("/befriend's line: XIHQ's box asks Send / Cancel; the answer is the line's own Enter or Esc", function ()
    local confirm = require('modules.ui.confirm');
    local taps, menu, clock = {}, 'msgline', 10;
    friends.tap = function (k) taps[#taps + 1] = k; end
    friends.menu = function () return menu; end
    friends.now = function () return clock; end
    db.jobs = {};
    confirm.enabled, confirm.q, confirm.own = true, nil, nil;
    friends.lineOpened('Natghast');
    eq(friends.asking and friends.asking.name, 'Natghast', 'asking');
    confirm.tick();
    eq(confirm.q and confirm.q.text, 'Send a friend request to Natghast?', 'the question in XIHQ\'s box');
    eq(confirm.q.yes .. '/' .. confirm.q.no, 'Send/Cancel');
    eq(confirm.shown(), true, 'shown');
    confirm.answer(true);
    eq(taps[1], 0x1C, 'Send: the line\'s Enter'); eq(friends.asking, nil); eq(confirm.q, nil, 'box gone');
    friends.lineOpened('Natghast'); confirm.tick();
    confirm.answer(false);
    eq(taps[2], 0x01, 'Cancel: its Esc');
    -- the line closed at the keyboard: the box goes, nothing pressed
    friends.lineOpened('Natghast'); confirm.tick();
    clock = clock + 1; menu = '';
    friends.tick();
    eq(friends.asking, nil, 'forgotten'); eq(confirm.q, nil, 'box gone'); eq(#taps, 2, 'no key');
    confirm.enabled = false;
end);

-- ---------------------------------------------------------------- requests to you (XI Forever's database)

local function outOf(s) return s.args:match('> "([^"]+)"'); end

test("a SELECT: run under cmd.exe, its rows to a file beside the login's, read and both deleted", function ()
    dbReset('loopback');
    local got = false;
    eq(db.query("SELECT a, b FROM t WHERE c='x';", function (rows) got = rows; end), true, 'started');
    local s = SPAWNED[1];
    eq(s.program, 'C:\\W\\cmd.exe', 'the shell');
    eq(s.args:find('/d /s /c ""D:\\XIF\\mariadb\\bin\\mysql.exe" "--defaults-extra-file=', 1, true), 1, 'mysql.exe under it');
    eq(s.args:find('-N -B -D xiforever -e "SELECT a, b FROM t WHERE c=\'x\';" > "', 1, true) ~= nil, true, 'the query, its rows to a file');
    eq(s.args:find('pw', 1, true), nil, 'the password never on the command line');
    local out = outOf(s);
    FILES[out] = '21000000\tNyanell\n1002\tPetpal\r\n';
    EXIT = 0; db.tick();
    eq(type(got), 'table'); eq(#got, 2); eq(got[1][1], '21000000'); eq(got[1][2], 'Nyanell'); eq(got[2][2], 'Petpal');
    eq(FILES[out], nil, 'its rows deleted'); eq(#db.jobs, 0);
    eq(db.query('SELECT 1 LIKE 1%;'), false, '% refused (cmd.exe)');
    dbReset('loopback'); got = false;
    db.query('SELECT 1;', function (rows) got = rows; end);
    EXIT = 1; db.tick();
    eq(got, nil, 'failed: no rows');
end);

test('friend requests to you (XI Forever): asked every minute, Accept adds both ways, Decline deletes theirs', function ()
    reset(); dbReset('loopback');
    local clock = 0;
    friends.now = function () return clock; end
    friends.me = function () return 'Natghast', 3; end
    local said = {};
    friends.say = function (m) said[#said + 1] = m; end
    friends.req = { list = {}, at = nil, busy = false };
    friends.tick();
    eq(#SPAWNED, 1, 'asked');
    eq(SPAWNED[1].args:find('WHERE f.blacklist=0 AND f.pending=1 AND f.friend_accid=(SELECT accid FROM chars WHERE charid=3);', 1, true) ~= nil,
        true, 'pending rows naming you');
    FILES[outOf(SPAWNED[1])] = '21000000\tNyanell\n';
    EXIT = 0; friends.tick();
    eq(friends.waiting(), true, 'a request waits'); eq(friends.requests()[1].name, 'Nyanell');
    EXIT = nil; clock = 30; friends.tick();
    eq(#SPAWNED, 1, 'not again within a minute');
    -- Accept
    eq(friends.accept(friends.requests()[1]), true);
    eq(friends.waiting(), false, 'gone at once');
    local sql = SPAWNED[2].args[5];
    eq(sql:find('UPDATE accounts_friends SET pending=0 WHERE blacklist=0 AND ((accid=21000000 AND friend_accid=(SELECT accid FROM chars WHERE charid=3)) OR (accid=(SELECT accid FROM chars WHERE charid=3) AND friend_accid=21000000));', 1, true), 1, 'theirs (and yours) no longer pending');
    eq(sql:find("21000000,0,'Nyanell',0 FROM chars c WHERE c.charid=3;", 1, true) ~= nil, true, 'yours added');
    EXIT = 0; friends.tick();
    eq(said[1], 'Nyanell added. Both of you restart the game for it to take full effect.');
    -- Decline
    friends.req.list = { { account = 1002, name = 'Petpal' } };
    EXIT = nil;
    eq(friends.decline(friends.requests()[1]), true);
    eq(SPAWNED[#SPAWNED].args[5], 'DELETE FROM accounts_friends WHERE blacklist=0 AND pending=1 AND accid=1002 '
        .. 'AND friend_accid=(SELECT accid FROM chars WHERE charid=3);', 'theirs deleted');
    EXIT = 1; friends.tick();
    eq(said[#said], "Couldn't decline Petpal's request.", 'refused: said');
    eq(friends.accept({ account = 1002, name = "x'; DROP" }), false, 'a name not a name: nothing sent');
    friends.req = { list = {}, at = nil, busy = false };
end);

test('friend requests elsewhere (retail, other servers, unsure): no database, no dot', function ()
    for _, k in ipairs({ 'none', 'coop', 'other' }) do
        reset(); dbReset(k);
        friends.me = function () return 'Natghast', 3; end
        friends.req = { list = {}, at = nil, busy = false };
        friends.tick(); friends.pollRequests(true);
        eq(#SPAWNED, 0, k .. ': nothing sent'); eq(friends.waiting(), false, k);
        eq(friends.accept({ account = 1002, name = 'Petpal' }), false, k .. ': Accept refused');
    end
    friends.req = { list = {}, at = nil, busy = false };
end);

return results;
