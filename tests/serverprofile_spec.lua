-- Server profiles (lib/serverprofile): which server, its rules, what's learned in play, and the modules that read
-- them (skillchain windows, rest and regen ticks, cast lengths, the generated tables).
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %s, got %s'):format(what or '?', tostring(b), tostring(a)), 2); end
end
local function near(a, b, what, tol)
    if not a or math.abs(a - b) > (tol or 0.01) then error(('%s: expected %s, got %s'):format(what or '?', tostring(b), tostring(a)), 2); end
end

local W = require('lib.xifoworld');
local SP = require('lib.serverprofile');

-- The disk: a table of path -> text; listed folders from it.
local disk = {};
SP.installPath = function () return [[X:\Ashita\]]; end
SP.readFile = function (p) return disk[p]; end
SP.writeFile = function (p, t) disk[p] = t; return true; end
SP.mkdir = function () end
SP.listFiles = function (dir)
    local out = {};
    for p in pairs(disk) do
        local rest = p:sub(1, #dir) == dir and p:sub(#dir + 1) or nil;
        if rest and not rest:find('\\', 1, true) then out[#out + 1] = rest; end
    end
    return out;
end
W.installPath = function () return [[X:\Ashita\]]; end
local coopBoot;
W.readFile = function (p) return p == [[X:\Ashita\config\boot\xiforever-coop.ini]] and coopBoot or nil; end

-- Plays on a server: the game's command line (nil: none), the co-op boot file's.
local function on(line, coop)
    W.commandLine = function () return line; end
    coopBoot = coop;
    W.reset();
    SP.world = function () return W.identity(); end
    SP.reset();
end
local DIR = [[X:\Ashita\config\addons\xihq\servers\]];

-- ---------------------------------------------------------------- detection

test('detection: this PC, a co-op visit, a known host, an unknown one, none', function ()
    on('pol.exe --server 127.0.0.1 --user a --pass b');
    eq(SP.server().kind, 'loopback'); eq(SP.active().name, 'forever', 'own world'); eq(SP.server().key, 'forever');
    on('pol.exe --server localhost');
    eq(SP.active().name, 'forever', 'localhost');
    on('pol.exe --server 192.168.1.20', 'command = --server 192.168.1.20 --user x');
    eq(SP.server().kind, 'coop'); eq(SP.active().name, 'forever', 'co-op visit'); eq(SP.server().key, 'forever');
    on('pol.exe --server server.catseyexi.com');
    eq(SP.server().kind, 'known'); eq(SP.active().name, 'lsb', 'CatsEyeXI'); eq(SP.server().key, 'catseyexi');
    on('pol.exe --server "play.example.net"');
    eq(SP.server().kind, 'other'); eq(SP.active().name, 'lsb', 'unknown: LandSandBoat');
    eq(SP.server().key:match('^other%-%x+$') ~= nil, true, 'keyed by a hash, not the address');
    eq(SP.server().key:find('example', 1, true), nil, 'no address in the key');
    on(nil);
    eq(SP.server().kind, 'none'); eq(SP.active().name, 'retail', 'the live game');
    on('pol.exe --server 192.168.1.20', 'command = --server 10.0.0.9');
    eq(SP.active().name, 'lsb', 'another address than the co-op one');
    eq(W.check(), false, 'and the jump check agrees');
end);

test('detection: the jump check itself unchanged', function ()
    on('pol.exe --server 127.0.0.1');
    local ok, why = W.check();
    eq(ok, true); eq(why, 'your own world on this PC');
    on('pol.exe --server 10.1.1.1', 'command = --server 10.1.1.1');
    ok, why = W.check();
    eq(ok, true); eq(why, 'a co-op visit set up by the XI: Forever Offline launcher');
    on(nil);
    eq((W.check()), false);
end);

-- ---------------------------------------------------------------- profiles

test('profiles: Forever is the rules XIHQ was built on, exactly', function ()
    on('pol.exe --server 127.0.0.1');
    local P = SP.active();
    eq(P.exact, true); eq(P.serverFiles, true);
    eq(SP.rule('sc_open'), 3); eq(SP.rule('sc_close'), 10); eq(SP.rule('sc_step'), 1);
    eq(SP.rule('sc_level4'), true); eq(SP.rule('mb_window'), false);
    eq(SP.rule('rest_tick'), 10); eq(SP.rule('rest_first'), 2); eq(SP.rule('regen_tick'), 3);
    eq(SP.rule('regen_min'), 2.5); eq(SP.rule('regen_max'), 4); eq(SP.rule('cast_lag'), 0.7);
    for _, k in ipairs(SP.DATA) do eq(SP.trust(k), true, k); end
    eq(SP.feature('xifedit'), true);
end);

test('profiles: era, HorizonXI and retail-like differ where they should', function ()
    on('pol.exe --server 127.0.0.1');
    local era, hz, rt, lsb = SP.build('era'), SP.build('horizon'), SP.build('retail'), SP.build('lsb');
    eq(era.rules.level_cap, 75); eq(era.data.abilityinfo, false); eq(era.data.wsprops, 'soft');
    eq(hz.rules.sc_open, 1); eq(hz.rules.sc_close, 6); eq(hz.rules.level_cap, 75, 'from era');
    eq(rt.data.spelldur, 'soft'); eq(rt.data.moblevels, 'soft'); eq(rt.rules.level_cap, 99);
    eq(rt.tables.spelldur, 'retail_spelldur'); eq(rt.tables.moblevels, 'retail_moblevels');
    eq(rt.patches.petsc, 'retail_petsc'); eq(lsb.tables.spelldur, nil, 'lsb: XIHQ\'s own');
    local unc = ',' .. table.concat(rt.uncertain, ',') .. ',';
    eq(unc:find(',sc_step,', 1, true), nil, 'retail: the step is confirmed');
    eq(unc:find(',mb_window,', 1, true) ~= nil, true);
    eq(rt.rules.mb_window, false, 'retail: bursts for the whole window');
    eq(lsb.data.moblevels, false, 'spawn levels: Forever only'); eq(lsb.features.xifedit, false);
    for _, n in ipairs(SP.ORDER) do eq(SP.build(n) ~= nil, true, n); end
    eq(SP.build('nope'), nil);
end);

test('the pick: kept per server, Auto again, a bad name refused', function ()
    disk = {};
    on('pol.exe --server 127.0.0.1');
    eq(SP.pick('era'), true);
    eq(SP.active().name, 'era'); eq(SP.active().auto, false);
    SP.reset();
    eq(SP.active().name, 'era', 'kept');
    eq(disk[DIR .. [[learned\forever.lua]]] ~= nil, true, 'in the server\'s file');
    eq(SP.pick('nope'), false);
    eq(SP.pick('auto'), true);
    eq(SP.active().name, 'forever'); eq(SP.active().auto, true);
    on('pol.exe --server 10.9.9.9');
    eq(SP.active().name, 'lsb', "another server's pick is its own");
end);

test('profile files: a new profile, its hosts, rules over its base; nothing reachable from them', function ()
    disk = {};
    disk[DIR .. 'myserver.lua'] = [[
        return {
            label = 'My Server', base = 'era', hosts = { 'Play.MyServer.net' },
            rules = { sc_open = 2, sc_close = 8, level_cap = 'x', bogus = 1 },
            data = { mobskills = false },
        }]];
    disk[DIR .. 'evil.lua'] = [[ os.remove('x'); return { label = 'Evil' } ]];
    on('pol.exe --server play.myserver.net');
    local P = SP.active();
    eq(P.name, 'myserver'); eq(P.label, 'My Server');
    eq(SP.rule('sc_open'), 2); eq(SP.rule('sc_close'), 8);
    eq(SP.rule('level_cap'), 75, 'a wrong type ignored: the base\'s');
    eq(P.rules.bogus, nil);
    eq(SP.trust('mobskills'), false); eq(SP.trust('abilityinfo'), false, 'from era');
    eq(SP.files().evil, nil, 'a file that runs code fails');
    local names = table.concat(SP.names(), ',');
    eq(names, 'forever,lsb,era,horizon,retail,myserver');
    disk = {};
end);

-- ---------------------------------------------------------------- learning

test('robust: converges on the beat, outliers left out, too few or too scattered: nothing', function ()
    eq(SP.robust({ 10, 10.1 }), nil, 'too few');
    local m, n = SP.robust({ 15.1, 14.9, 15.0, 30.1, 15.2, 14.8, 2.0 });
    near(m, 15.0, 'median of the kept', 0.11); eq(n, 5, 'a missed tick and a cure left out');
    eq(SP.robust({ 3, 9, 15, 21, 27, 33 }), nil, 'no beat in it');
end);

test('learning: rest and regen gaps used once enough, bounded; Forever shows them only', function ()
    disk = {};
    on('pol.exe --server 10.2.2.2');
    eq(SP.rule('rest_tick'), 10, 'the profile\'s at first');
    for _, g in ipairs({ 15.1, 14.9, 15.0, 29.9, 15.2, 14.8 }) do SP.record('rest', nil, g); end
    near(SP.rule('rest_tick'), 15.0, 'learned', 0.11);
    for _, g in ipairs({ 4.9, 5.0, 5.1, 5.0, 5.0, 1.0, 50 }) do SP.record('regen', nil, g); end
    near(SP.rule('regen_tick'), 5.0, 'regen learned');
    eq(SP.rule('regen_max') >= 5.5, true, 'its bounds widen to it');
    for _ = 1, 10 do SP.record('rest', nil, 100); end
    near(SP.rule('rest_tick'), 15.0, 'out of range: never kept', 0.11);
    SP.save();
    SP.reset();
    near(SP.rule('rest_tick'), 15.0, 'kept across a load', 0.11);
    SP.forget();
    eq(SP.rule('rest_tick'), 10, 'forgotten');
    -- Forever: recorded, not used
    on('pol.exe --server 127.0.0.1');
    for _ = 1, 8 do SP.record('rest', nil, 12); end
    eq(SP.rule('rest_tick'), 10, 'Forever keeps its own');
    eq(SP.learning(), false);
    eq(SP.learnedLine():find('rest 8 (12s)', 1, true) ~= nil, true, 'shown: ' .. SP.learnedLine());
    SP.forget();
end);

test('learning: casts per spell, an outlier left out, within bounds of the listed time', function ()
    disk = {};
    on('pol.exe --server 10.2.2.2');
    eq(SP.castLength('ma144', 5), nil, 'none yet');
    for _, t in ipairs({ 5.4, 5.6, 5.5, 12.0 }) do SP.record('cast', 'ma144', t); end
    local hi, n = SP.castLength('ma144', 5);
    near(hi, 5.6, 'the longest kept'); eq(n, 3);
    for _ = 1, 5 do SP.record('cast', 'ma7', 30); end
    eq(SP.castLength('ma7', 2), nil, 'far past its listed time: not used');
    for _ = 1, 20 do SP.record('cast', 'ma9', 3); end
    eq(#SP.store().cast.ma9, SP.KEEP_CAST, 'kept to the last few');
    SP.forget();
end);

test('learning: skillchains made show where the window really is', function ()
    disk = {};
    on('pol.exe --server 10.2.2.2');
    SP.record('scmade', nil, { 0.1, 1 });
    eq(#SP.store().scmade, 0, 'made 0.1 s after the step before: the same one twice, not kept');
    for _, t in ipairs({ 1.4, 2.0, 4.5, 5.8, 1.2 }) do SP.record('scmade', nil, { t, 1 }); end
    near(SP.rule('sc_open'), 1.4, 'opens by the second made: one odd early one does not move it');
    eq(SP.rule('sc_close'), 10, 'none made late: the profile\'s end');
    SP.record('scmade', nil, { 11.5, 1 });
    eq(SP.rule('sc_close'), 10, 'one made late: not yet');
    SP.record('scmade', nil, { 11.8, 1 });
    near(SP.rule('sc_close'), 11.5, 'two made later: lasts longer');
    SP.forget();
    for _ = 1, 7 do SP.record('scmiss', nil, { 5, 1 }); end
    eq(SP.trust('wsprops'), 'soft', 'most predicted chains missed: shown as likely');
    SP.forget();
end);

-- ---------------------------------------------------------------- the modules

local function bitsSet(s, at, n, v)
    local bytes = { s:byte(1, -1) };
    for i = 0, n - 1 do
        local p = at + i;
        local idx = math.floor(p / 8) + 1;
        local bit = 2 ^ (p % 8);
        local has = math.floor((bytes[idx] or 0) / bit) % 2 == 1;
        local want = math.floor(v / 2 ^ i) % 2 == 1;
        if has and not want then bytes[idx] = bytes[idx] - bit; elseif want and not has then bytes[idx] = (bytes[idx] or 0) + bit; end
    end
    return string.char(unpack(bytes));
end
-- An action packet: a weapon skill (id) landed on target, or made a skillchain (message).
local function wsPacket(id, target, scMessage)
    local s = string.rep('\0', 64);
    s = bitsSet(s, 82, 4, 3); s = bitsSet(s, 86, 32, id); s = bitsSet(s, 150, 32, target);
    if scMessage then s = bitsSet(s, 271, 1, 1); s = bitsSet(s, 299, 10, scMessage); end
    return { id = 0x028, data = s };
end

test('skillchain: the window follows the profile', function ()
    package.loaded['modules.ui.skillchain'] = nil;
    local SC = require('modules.ui.skillchain');
    SC.ws = { [1] = { 'Liquefaction' }, [2] = { 'Impaction' } };
    local now = 0;
    SC.clock = function () return now; end
    on('pol.exe --server 127.0.0.1');
    SC.chains, SC.last = {}, {};
    SC.packet_in(wsPacket(1, 77));
    now = 2;
    local h = SC.withProps(SC.on(77), { 'Impaction' });
    eq(h.name, 'Fusion'); eq(h.open, false, 'Forever: not open at 2 s'); near(h.left, 1, 'opens at 3 s');
    now = 9.5;
    h = SC.withProps(SC.on(77), { 'Impaction' });
    eq(h.open, true); near(h.left, 0.5, 'closes at 10 s'); near(h.window, 7, 'a 7 s window');
    now = 10.5;
    eq(SC.on(77), nil, 'gone after 10 s');
    -- HorizonXI: 1 s to 6 s
    SP.pick('horizon');
    SC.chains, SC.last, now = {}, {}, 0;
    SC.packet_in(wsPacket(1, 77));
    now = 2;
    h = SC.withProps(SC.on(77), { 'Impaction' });
    eq(h.open, true, 'Horizon: open at 2 s'); near(h.left, 4, 'closes at 6 s');
    now = 6.5;
    eq(SC.on(77), nil, 'gone after 6 s');
    -- level 4 off in a profile file
    disk[DIR .. 'nolv4.lua'] = 'return { rules = { sc_level4 = false } }';
    SP.reset();
    SP.pick('nolv4');
    eq(SC.combine({ 'Light' }, { 'Light' }), nil, 'no Light II');
    eq(SC.combine({ 'Fusion' }, { 'Fragmentation' }), 'Light');
    SP.pick('auto');
    eq(SC.combine({ 'Light' }, { 'Light' }), 'Light II');
    disk = {};
    SP.reset();
end);

test('skillchain: made and missed recorded against the window', function ()
    package.loaded['modules.ui.skillchain'] = nil;
    local SC = require('modules.ui.skillchain');
    SC.ws = { [1] = { 'Liquefaction' }, [2] = { 'Impaction' }, [3] = { 'Scission' } };
    local now = 0;
    SC.clock = function () return now; end
    disk = {};
    on('pol.exe --server 10.3.3.3');
    SC.chains, SC.last = {}, {};
    SC.packet_in(wsPacket(1, 77));
    now = 4.2;
    SC.packet_in(wsPacket(2, 77, 293));   -- Fusion made
    eq(#SP.store().scmade, 1); near(SP.store().scmade[1][1], 4.2, 'at 4.2 s');
    eq(SC.on(77).made, 'Fusion');
    SC.chains, SC.last, now = {}, {}, 10;
    SC.packet_in(wsPacket(1, 78));
    now = 15;
    SC.packet_in(wsPacket(2, 78));        -- the pair would chain, the window was open: missed
    eq(#SP.store().scmiss, 1, 'a miss');
    now = 16;
    SC.packet_in(wsPacket(3, 78));        -- too early by the window: not a miss of the window's
    eq(#SP.store().scmiss, 1, 'too early is not counted');
    SP.forget();
    -- soft: tooltips say "likely"
    SP.pick('era');
    local line = SC.describe(SC.withProps({ props = { 'Liquefaction' }, at = now - 4, step = 1 }, { 'Impaction' }));
    eq(line:find('^Skillchain %(likely%): Fusion') ~= nil, true, line);
    SP.pick('auto');
    SP.forget();
end);

test('ticks: rest and regen delays follow the profile; Forever reads its own map.lua', function ()
    package.loaded['modules.ui.ticks'] = nil;
    local T = require('modules.ui.ticks');
    disk = {};
    on('pol.exe --server 10.4.4.4');
    disk[DIR .. 'slow.lua'] = 'return { rules = { rest_tick = 20, regen_tick = 5, regen_max = 6 } }';
    SP.reset();
    SP.pick('slow');
    eq(T.restDelay(), 20, 'the profile\'s rest');
    T.reset();
    eq(T.regen.period, 5, 'the profile\'s regen');
    -- resting: the first heal after two of its ticks (40 s), then every 20 s
    T.update(0, { hp = 400, mp = 50, tp = 0 });
    T.update(0.1, { hp = 400, mp = 50, tp = 0, resting = true });
    local by = {};
    for _, e in ipairs(T.timers(10.1)) do by[e.key] = e; end
    near(by.rest.left, 30, 'first heal at 40 s');
    -- gaps seen while resting are recorded, regen ticks not
    SP.forget();
    for i = 1, 6 do T.update(0.1 + i * 15, { hp = 400 + i, mp = 50, tp = 0, resting = true }); end
    eq(#SP.store().rest, 5, 'five gaps');
    near(SP.rule('rest_tick'), 15, 'learned over the profile');
    SP.forget();
    SP.pick('auto');
    disk = {};
    -- Forever: map.lua beside Ashita, as before
    on('pol.exe --server 127.0.0.1');
    eq(SP.active().serverFiles, true);
    eq(T.restDelay(), 10, 'Forever: its own (10 when not found)');
end);

test('casting: a spell learned on this server is its length next load; Forever keeps listed + lag', function ()
    package.loaded['modules.ui.casting'] = nil;
    local C = require('modules.ui.casting');
    disk = {};
    on('pol.exe --server 10.5.5.5');
    for _, t in ipairs({ 5.4, 5.6, 5.5 }) do SP.record('cast', 'ma144', t); end
    C.learned, C.speed = {}, nil;
    near(C.length({ kind = 'ma', id = 144, total = 5 }), 5.6, 'learned here');
    near(C.length({ kind = 'ma', id = 145, total = 5 }), 5.7, 'not cast: listed + lag');
    SP.forget();
    on('pol.exe --server 127.0.0.1');
    for _, t in ipairs({ 5.4, 5.6, 5.5 }) do SP.record('cast', 'ma144', t); end
    near(C.length({ kind = 'ma', id = 144, total = 5 }), 5.7, 'Forever: as before');
    near(C.lag(), 0.7);
    SP.forget();
end);

test('tables: monster levels, durations and ability info only where they fit; fame not asked elsewhere', function ()
    package.loaded['modules.ui.levels'] = nil;
    local L = require('modules.ui.levels');
    on('pol.exe --server 127.0.0.1');
    L.data, L.blocks = nil, {};
    L.block(1);
    eq(type(L.data), 'table', 'Forever: spawn levels');
    on('pol.exe --server 10.6.6.6');
    SP.onChange();
    L.block(1);
    eq(L.data, false, 'elsewhere: none (/check still)');
    package.loaded['modules.ui.statuses'] = nil;
    local okS, St = pcall(require, 'modules.ui.statuses');
    if okS then
        SP.pick('retail');
        St.durations = nil;
        eq(St.spellDur(58), 120, 'retail: XIUI\'s');
        eq(St.spellDur(278), 90, 'retail: a helix 90 s');
        SP.pick('lsb');
        eq(St.spellDur(58) ~= nil, true, 'lsb: on');
        eq(St.spellDur(278), 30, 'lsb: a helix 30 s');
        SP.pick('auto');
        on('pol.exe --server 127.0.0.1');
        St.durations = nil;
        eq(St.spellDur(278), 30, 'Forever: its own');
        on(nil);
        St.durations = nil;
        eq(SP.active().name, 'retail', 'no --server: retail');
        eq(St.spellDur(278), 90, 'auto on the live game: retail\'s');
    end
    package.loaded['modules.ui.fame'] = nil;
    local okF, F = pcall(require, 'modules.ui.fame');
    if okF then
        local typed = {};
        F.type = function (c) typed[#typed + 1] = c; end
        F.channel = function () typed[#typed + 1] = 'channel'; return true; end
        F.clock = function () return 100; end
        eq(F.ask(), false, 'not asked');
        eq(#typed, 0, 'nothing typed or sent');
        eq((F.status()), F.UNAVAILABLE);
    end
    SP.forget();
end);

test('undead list: XIHQ\'s on Forever, off on unknown servers, a server\'s own list, Cure bursting per profile', function ()
    disk = {};
    on('pol.exe --server 127.0.0.1');
    local list, from = SP.table('undead');
    eq(type(list), 'table', 'Forever: the list'); eq(from, 'xihq');
    eq(SP.rule('cure_undead'), true);
    eq(SP.undeadLine(), "Undead list: XIHQ's. Cure bursts on undead: on.");
    on('pol.exe --server 10.7.7.7');
    eq(SP.table('undead'), nil, 'unknown server: off');
    eq(SP.trust('undead'), false);
    eq(SP.undeadLine(), 'Undead list: off. Cure bursts on undead: off.');
    -- the server's own list, made by tools/gen_undead.py for its profile
    disk[DIR .. [[data\lsb\undead.lua]]] = 'return { [4097] = "14 20-22" }';
    SP.reset();
    list, from = SP.table('undead');
    eq(from, 'own'); eq(list[4097], '14 20-22');
    eq(SP.trust('undead'), true);
    eq(SP.undeadLine(), [[Undead list: servers\data\lsb\undead.lua. Cure bursts on undead: on.]]);
    -- a profile where Cure on undead doesn't burst
    disk[DIR .. 'nocure.lua'] = 'return { base = "lsb", rules = { cure_undead = false } }';
    disk[DIR .. [[data\nocure\undead.lua]]] = 'return { [4097] = "14" }';
    SP.reset();
    SP.pick('nocure');
    eq(SP.rule('cure_undead'), false);
    eq(SP.undeadLine(), [[Undead list: servers\data\nocure\undead.lua. Cure bursts on undead: off.]]);
    eq(SP.build('era').uncertain[1] ~= nil, true);
    local unc = table.concat(SP.build('retail').uncertain, ',');
    eq(unc:find('cure_undead', 1, true) ~= nil, true, 'retail: not confirmed');
    SP.pick('auto');
    disk = {};
    SP.reset();
end);

test('skillchain: undead targets and Cure follow the profile', function ()
    package.loaded['modules.ui.skillchain'] = nil;
    local SC = require('modules.ui.skillchain');
    local ghoul = 4097 * 4096 + 14;
    local cure = { id = 1, element = 6, targets = 0x3F, skill = 33 };
    SC.burstList = function () return { [1] = true }; end
    disk = {};
    on('pol.exe --server 127.0.0.1');
    SC.undead = nil;
    eq(SC.isUndead(ghoul), SC.isUndead(ghoul), 'Forever: from XIHQ\'s list');
    SC.undead = { [4097] = '14' };
    SC.undeadRuns = {};
    eq(SC.isUndead(ghoul), true);
    eq(SC.bursts(cure, ghoul), true, 'Cure on undead: bursts');
    on('pol.exe --server 10.7.7.7');
    SP.onChange();
    eq(SC.isUndead(ghoul), false, 'unknown server: none undead');
    eq(SC.bursts(cure, ghoul), false, 'Cure stays unlit');
    disk[DIR .. [[data\lsb\undead.lua]]] = 'return { [4097] = "14" }';
    SP.reset();
    SP.onChange();
    eq(SC.isUndead(ghoul), true, 'the server\'s own list');
    eq(SC.bursts(cure, ghoul), true);
    disk[DIR .. 'lsb.lua'] = 'return { rules = { cure_undead = false } }';
    SP.reset();
    SP.onChange();
    eq(SC.isUndead(ghoul), true);
    eq(SC.bursts(cure, ghoul), false, 'cure_undead off: unlit');
    disk = {};
    SP.reset();
    SP.onChange();
end);

test('/xihq server: says the server, rules and learned; reset and pick', function ()
    disk = {};
    on('pol.exe --server 127.0.0.1');
    local said = {};
    local say = function (m) said[#said + 1] = m; end
    SP.slash({ '/xihq', 'server' }, say);
    eq(said[1], 'Server: 127.0.0.1, your own world on this PC. Rules: XI: Forever Offline (auto).');
    eq(said[2], 'Skillchain window 3s-10s, 1s less a step. Rest ticks 10s, regen 3s. Level cap 99.');
    eq(said[#said], '/xihq server reset clears it. /xihq server <profile|auto> picks the rules.');
    said = {};
    SP.slash({ '/xihq', 'server', 'horizon' }, say);
    eq(said[1], 'Rules: HorizonXI.');
    said = {};
    SP.slash({ '/xihq', 'server', 'zzz' }, say);
    eq(said[1], 'No profile "zzz". /xihq server list');
    SP.slash({ '/xihq', 'server', 'auto' }, say);
    SP.record('rest', nil, 10);
    said = {};
    SP.slash({ '/xihq', 'server', 'reset' }, say);
    eq(said[1], 'Cleared what was learned on this server.');
    eq(#SP.store().rest, 0);
end);

-- An action packet: category, actor, its argument (a spell, ability or weapon skill), the target, the target's
-- message, and a skillchain made (its message).
local function actPacket(cat, actor, arg, target, message, scMessage)
    local s = string.rep('\0', 64);
    s = bitsSet(s, 40, 32, actor); s = bitsSet(s, 82, 4, cat); s = bitsSet(s, 86, 32, arg);
    s = bitsSet(s, 150, 32, target or 0); s = bitsSet(s, 230, 10, message or 0);
    if scMessage then s = bitsSet(s, 271, 1, 1); s = bitsSet(s, 299, 10, scMessage); end
    return { id = 0x028, data = s };
end

-- Skillchain openers for each profile: the same everywhere (lib/scopeners).
local function openerSetup()
    package.loaded['modules.ui.skillchain'] = nil;
    local SC = require('modules.ui.skillchain');
    local game = require('modules.ui.game');
    local casting = require('modules.ui.casting');
    local saved = { buffs = game.buffs, equipped = game.equipped, myId = casting.myId };
    local env = { buffs = {}, main = nil, now = 0 };
    game.buffs = function () return env.buffs; end
    game.equipped = function (slot) return slot == 0 and env.main and { name = env.main } or nil; end
    casting.myId = function () return 1000; end
    SC.clock = function () return env.now; end
    SC.chains, SC.last, SC.armed = {}, {}, nil;
    env.restore = function ()
        game.buffs, game.equipped, casting.myId = saved.buffs, saved.equipped, saved.myId;
    end
    return SC, env;
end

for _, server in ipairs({ { 'pol.exe --server 127.0.0.1', 'forever' }, { 'pol.exe --server 10.8.8.8', 'lsb' },
    { nil, 'retail' } }) do
    test('skillchain openers on ' .. server[2] .. ': spells under Chain Affinity or Immanence, helixes, chainbound, aeonic', function ()
        disk = {};
        on(server[1]);
        eq(SP.active().name, server[2]);
        local SC, env = openerSetup();
        local O = SC.openers();
        eq(O.spells[278][1], 'Scission', 'Geohelix');
        eq(O.delay[278], 5);
        eq(O.ja[209] ~= nil, true, 'Wild Flourish');
        -- a BLU spell under Chain Affinity: the cast begins with it on, lands after it wore off
        local sickle = 519;   -- a BLU spell
        eq(O.spells[sickle] ~= nil, true, 'in the table');
        local props = O.spells[sickle];
        env.buffs = { 164 };
        SC.packet_in(actPacket(8, 1000, 24931, 77));
        env.buffs = {};
        SC.packet_in(actPacket(4, 1000, sickle, 77, 2));
        local c = SC.on(77);
        eq(c ~= nil, true, 'opened');
        eq(c.props[1], props[1]);
        -- without it: nothing
        SC.chains = {};
        SC.packet_in(actPacket(8, 1000, 24931, 78));
        SC.packet_in(actPacket(4, 1000, sickle, 78, 2));
        eq(SC.on(78), nil, 'no Chain Affinity: no chain');
        -- someone else's: nothing (their buffs aren't known)
        env.buffs = { 164 };
        SC.packet_in(actPacket(8, 2000, 24931, 79));
        SC.packet_in(actPacket(4, 2000, sickle, 79, 2));
        eq(SC.on(79), nil, 'another player\'s spell');
        -- a cast cut short arms nothing
        SC.packet_in(actPacket(8, 1000, 28787, 79));
        env.buffs = {};
        SC.packet_in(actPacket(4, 1000, sickle, 79, 2));
        eq(SC.on(79), nil, 'interrupted');
        -- a helix under Immanence: the next step after 5 s
        env.buffs = { 470 };
        SC.packet_in(actPacket(8, 1000, 24931, 80));
        SC.packet_in(actPacket(4, 1000, 278, 80, 2));
        env.now = 4;
        local h = SC.withProps(SC.on(80), { 'Detonation' });
        eq(h and h.name, SC.combine({ 'Scission' }, { 'Detonation' }), 'Scission > Detonation');
        eq(h.open, false, 'not open at 4 s');
        near(h.left, 1, 'opens at 5 s');
        env.now = 11.5;
        eq(SC.on(80) ~= nil, true, 'still on at 11.5 s (10 + 2)');
        -- on your hotbar: a spell under the buff shows the chain it would make
        env.now, SC.chains = 0, {};
        SC.ws = { [1] = { 'Scission' } };
        SC.packet_in(wsPacket(1, 81));
        env.now = 4;
        local spark = nil;
        for id, p in pairs(O.spells) do if SC.combine({ 'Scission' }, p) then spark = id; break; end end
        env.buffs = { 164 };
        local f = SC.forAction({ kind = 'ma', id = spark, element = 0, targets = 0x20 }, 81);
        eq(f and f.kind, 'sc', 'a spell under Chain Affinity closes it');
        env.buffs = {};
        f = SC.forAction({ kind = 'ma', id = spark, element = 0, targets = 0x20 }, 81);
        eq(f == nil or f.kind ~= 'sc', true, 'without: no skillchain');
        -- chainbound: Wild Flourish, the next step after 2 s, 9 s in all
        env.now, SC.chains = 0, {};
        SC.packet_in(actPacket(14, 1000, 209, 82, 529));
        c = SC.on(82);
        eq(c and c.bound, true, 'chainbound');
        env.now = 1.5;
        h = SC.withProps(c, { 'Impaction' });
        eq(h and h.name, 'Fusion', 'Liquefaction > Impaction');
        eq(h.open, false, 'not yet at 1.5 s');
        env.now = 2.5;
        h = SC.withProps(SC.on(82), { 'Detonation' });
        eq(h and h.open, true, 'open after 2 s');
        env.now = 9.5;
        eq(SC.on(82), nil, 'gone after 9 s');
        -- aeonic: Aftermath and its weapon: Light first
        SC.ws = nil;
        env.buffs, env.main = { 271 }, 'Godhand';
        local p = SC.aeonic(15, SC.wsProps(15));
        eq(p[1], 'Light', 'Shijin Spiral with Godhand');
        env.main = 'Spharai';
        eq(SC.aeonic(15, SC.wsProps(15))[1] ~= 'Light', true, 'another weapon: its own');
        env.buffs, env.main = {}, 'Godhand';
        eq(SC.aeonic(15, SC.wsProps(15))[1] ~= 'Light', true, 'no Aftermath: its own');
        env.restore();
        disk = {};
        SP.reset();
    end);
end

test('retail: automaton weapon skills as chains has them, LandSandBoat\'s elsewhere', function ()
    disk = {};
    package.loaded['modules.ui.skillchain'] = nil;
    local SC = require('modules.ui.skillchain');
    on('pol.exe --server 10.8.8.8');
    SC.pets = nil;
    eq(#SC.petFinish(11, 1941), 1, 'lsb: String Clipper Scission');
    eq(SC.petFinish(11, 1940)[1], 'Detonation', 'lsb: Chimera Ripper');
    on(nil);
    SP.onChange();
    local sc = SC.petFinish(11, 1941);
    eq(#sc, 2, 'retail: Scission, Impaction'); eq(sc[2], 'Impaction');
    eq(SC.petFinish(11, 1940)[1], 'Induration', 'retail: Chimera Ripper');
    eq(SC.petFinish(11, 1942) ~= nil, true, 'the rest as LandSandBoat has them');
    local lib = require('lib.petsc');
    eq(#lib[11][1941], 1, 'lib/petsc itself untouched');
    on('pol.exe --server 127.0.0.1');
    SP.onChange();
    eq(#SC.petFinish(11, 1941), 1, 'Forever: its own');
end);

test('retail: monster levels by zone and name (MobDB\'s); by server id on Forever; none elsewhere', function ()
    disk = {};
    package.loaded['modules.ui.levels'] = nil;
    local L = require('modules.ui.levels');
    L.zone = function () return 100; end   -- West Ronfaure
    on(nil);
    SP.onChange();
    eq(SP.trust('moblevels'), 'soft');
    local lo, hi, nm = L.named('Forest Hare');
    eq(lo ~= nil and hi >= lo, true, 'a range');
    eq(L.of({ isMob = true, serverId = 999999, name = 'Forest Hare', index = 5 }), lo == hi and tostring(lo) or (lo .. '-' .. hi));
    eq(L.of({ isMob = true, serverId = 999999, name = 'Jaggedy-Eared Jack', index = 6 }), '??', 'a notorious monster');
    eq(L.of({ isMob = true, serverId = 999999, name = 'Nobody Here', index = 7 }), nil, 'not listed');
    L.checked[999999] = 12;
    eq(L.of({ isMob = true, serverId = 999999, name = 'Forest Hare', index = 5 }), '12', '/check wins');
    L.checked = {};
    L.scanned[5] = 4;
    eq(L.of({ isMob = true, serverId = 999998, name = 'Forest Hare', index = 5 }), '4', 'widescan wins');
    L.scanned = {};
    on('pol.exe --server 10.8.8.8');
    SP.onChange();
    eq(L.named('Forest Hare'), nil, 'lsb: none');
    on('pol.exe --server 127.0.0.1');
    SP.onChange();
    eq(L.named('Forest Hare'), nil, 'Forever: by server id');
    eq(type(L.table()), 'table');
    eq(L.table().byName, nil);
end);

test('/xihq server on retail: the tables and where they come from', function ()
    disk = {};
    on(nil);
    local said = {};
    SP.slash({ '/xihq', 'server' }, function (m) said[#said + 1] = m; end);
    eq(said[1], 'Server: retail (no --server). Rules: retail (auto).');
    said = {};
    SP.slash({ '/xihq', 'server', 'retail' }, function (m) said[#said + 1] = m; end);
    eq(said[1], 'Rules: retail.');
    SP.pick('auto');
    on('pol.exe --server 10.9.9.9');
    SP.pick('retail');
    eq(SP.label(), 'Retail-like', 'a private server on retail rules');
    said = {};
    SP.slash({ '/xihq', 'server' }, function (m) said[#said + 1] = m; end);
    eq(said[1], 'Server: 10.9.9.9, another server. Rules: Retail-like.');
    SP.pick('auto');
    on(nil);
    said = {};
    SP.slash({ '/xihq', 'server' }, function (m) said[#said + 1] = m; end);
    local all = table.concat(said, '\n');
    eq(all:find("spelldur (likely, XIUI's)", 1, true) ~= nil, true, all);
    eq(all:find("moblevels (likely, MobDB's)", 1, true) ~= nil, true, all);
    eq(all:find('undead (off)', 1, true) ~= nil, true, all);
end);

return results;
