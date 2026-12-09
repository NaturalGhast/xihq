-- Tests for the Friend List's reader (modules/ui/friends): PlayOnline's arrays found through its getter's code,
-- entries read from memory (Petpal's and Nyanell's records as the game held them on 2026-12-09), and the tab's
-- sort and filter.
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

local STUB, TBL, FN, ARR, EXTRA = 0x1000, 0x3000, 0x4000, 0x10000, 0x20000;

local function reset(opts)
    opts = opts or {};
    MEM = {};
    friends.at, friends.cache = nil, { at = nil, list = nil };
    friends.find = function (sig) eq(sig, friends.SIG, 'the signature'); return opts.noStub and 0 or STUB; end
    friends.r8 = r8;
    friends.r16 = function (a) return r8(a) + r8(a + 1) * 256; end
    friends.r32 = function (a) return r8(a) + r8(a + 1) * 256 + r8(a + 2) * 65536 + r8(a + 3) * 16777216; end
    friends.rstr = function (a, n) local c = {}; for k = 0, n - 1 do c[#c + 1] = string.char(r8(a + k)); end return table.concat(c); end
    friends.now = function () return opts.now and opts.now() or 0; end
    put(STUB, 'A1'); put32(STUB + 1, 0x2000); put(STUB + 5, 'FFA09C020000');
    put32(0x2000, TBL);
    put32(TBL + 0x29C, FN);
    put(FN + 0x27, opts.badCode and '9090' or '81C1'); put32(FN + 0x29, ARR);
    put(FN + 0x129, '8B97'); put32(FN + 0x12B, EXTRA);
end

-- the records as flprobe read them (14:04:12): Petpal (offline, no presence yet), Nyanell (a presence update)
local function petpal(slot)
    local a = ARR + slot * 0xB0;
    put(a, '8889D16600000000000000C001000000');
    put(a + 0x98, 'D507000000000000'); putStr(a + 0xA0, 'Petpal');
end
local function nyanell(slot)
    local a = ARR + slot * 0xB0;
    put(a, '22E59167000000000428' .. '01C003000000');
    put(a + 0x98, '81DE800200000000'); putStr(a + 0xA0, 'Nyanell');
end

test('located through the getter\'s code: the array and the extra one', function ()
    reset();
    local at = friends.locate();
    eq(at and at.arr, ARR, 'the array'); eq(at.extra, EXTRA, 'the extra array');
    reset({ badCode = true });
    eq(friends.locate(), false, 'other code: not guessed');
    eq(friends.readAll(), nil, 'nothing read');
    reset({ noStub = true });
    eq(friends.locate(), false, 'no stub: none');
end);

test('entries: the names, accounts and presence as the game held them; unused slots skipped', function ()
    reset();
    petpal(0); nyanell(1);
    local list = friends.readAll();
    eq(#list, 2, 'two');
    eq(list[1].name, 'Petpal', 'Petpal'); eq(list[1].account, 1002, 'her account');
    eq(list[1].presence, 0, 'no presence yet');
    eq(list[2].name, 'Nyanell', 'Nyanell'); eq(list[2].account, 21000000, 'a bot account');
    eq(list[2].presence, 1, 'offline'); eq(friends.online(list[2]), false, 'not online');
    eq(list[2].char, nil, 'no character while offline');
    -- a hole in the list: the next slot still read
    put32(ARR + 0x98, 0);
    list = friends.readAll();
    eq(#list, 1, 'one'); eq(list[1].slot, 1, 'slot 1');
end);

test('online: the character part (job, levels, area, race, nation, anonymous)', function ()
    reset();
    nyanell(0);
    local a = ARR;
    put(a + 8, '04480140');                       -- presence 2, a character
    local x = EXTRA;
    put32(x, 1); putStr(x + 4, 'Nyanell');
    MEM[x + 0x1C], MEM[x + 0x1D] = 1, 7;           -- Bastok, Mithra
    MEM[x + 0x20], MEM[x + 0x21], MEM[x + 0x22], MEM[x + 0x23] = 6, 13, 30, 15;
    put(x + 0x28, 'F600');                         -- Port Jeuno (246)
    local e = friends.readAll()[1];
    eq(friends.online(e), true, 'online');
    eq(e.char, 'Nyanell', 'her character');
    eq(e.mjob .. '/' .. e.sjob .. ' ' .. e.mlvl .. '/' .. e.slvl, '6/13 30/15', 'jobs and levels');
    eq(e.zone, 246, 'the area'); eq(e.race, 7, 'race'); eq(e.nation, 1, 'nation'); eq(e.anon, false, 'not anonymous');
    put(x + 0x30, '0040');
    eq(friends.readAll()[1].anon, true, 'anonymous');
end);

test('read twice a second, not every frame; presence changes in place are seen', function ()
    local t = 0;
    reset({ now = function () return t; end });
    nyanell(0);
    eq(friends.list()[1].presence, 1, 'offline');
    put(ARR + 8, '04480140');
    eq(friends.list()[1].presence, 1, 'the same read');
    t = 0.6;
    eq(friends.list()[1].presence, 2, 'online on the next read');
end);

test('the tab\'s view: online first, filters by name and online, sorts by name, job, area', function ()
    local list = {
        { name = 'Petpal', presence = 1 },
        { name = 'Nyanell', presence = 2, char = 'Nyanell', mjob = 6, mlvl = 30, zone = 246 },
        { name = 'Bob', presence = 3, char = 'Bobby', mjob = 1, mlvl = 75, zone = 230 },
    };
    local zn = function (z) return ({ [246] = 'Port Jeuno', [230] = "Southern San d'Oria" })[z] or ''; end
    local v = friends.view(list, {}, zn);
    eq(v[1].name .. v[2].name .. v[3].name, 'BobNyanellPetpal', 'online first (by name), then the rest');
    v = friends.view(list, { online = true }, zn);
    eq(#v, 2, 'online only');
    v = friends.view(list, { text = 'bobby' }, zn);
    eq(#v == 1 and v[1].name, 'Bob', 'by the character too');
    v = friends.view(list, { order = 'name', desc = true }, zn);
    eq(v[1].name, 'Petpal', 'by name, down');
    v = friends.view(list, { order = 'job' }, zn);
    eq(v[1].name .. v[2].name, 'PetpalBob', 'by job');
    v = friends.view(list, { order = 'area' }, zn);
    eq(v[1].name, 'Petpal', 'by area: none first');
    eq(v[2].name .. v[3].name, 'NyanellBob', "Port Jeuno before Southern San d'Oria");
end);

return results;
