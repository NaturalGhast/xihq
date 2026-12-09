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

return results;
