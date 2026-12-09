-- The live game (no --server): XIHQ sends nothing there the game's own menus wouldn't, at that moment and rate.
-- lib/xifoworld tells the live game, this PC's XI: Forever Offline world and another server on this PC apart;
-- server features (fame's 0x1F0), the search server and repeated synthesis's pace follow it.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %s, got %s'):format(what or '?', tostring(b), tostring(a)), 2); end
end

local W = require('lib.xifoworld');
local SP = require('lib.serverprofile');
local pkt = require('modules.ui.pkt');

local line0, install0, read0, exists0 = W.commandLine, W.foreverInstall, W.readFile, W.exists;
local SPread0, SPinstall0, SPwrite0, SPmkdir0 = SP.readFile, SP.installPath, SP.writeFile, SP.mkdir;
SP.readFile = function () return nil; end
SP.installPath = function () return [[X:\Game\Ashita\]]; end

-- Plays on: line (nil: the live game), forever: this Ashita is XI: Forever Offline's.
local function on(line, forever)
    W.commandLine = function () return line; end
    W.foreverInstall = function () return forever == true; end
    W.reset();
    SP.reset();
end
local function back()
    W.commandLine, W.foreverInstall, W.readFile, W.exists = line0, install0, read0, exists0;
    W.reset();
    SP.reset();
end

local sent = {};
pkt.out = function (id, t) sent[#sent + 1] = { id = id, t = t }; return true; end

-- ---------------------------------------------------------------- which server

test('this PC: Forever only with its launcher\'s files beside Ashita; another local server is not', function ()
    on('pol.exe --server 127.0.0.1', true);
    eq(W.identity().kind, 'loopback'); eq(W.check(), true, 'Forever');
    eq(SP.server().key, 'forever'); eq(SP.active().name, 'forever');
    on('pol.exe --server 127.0.0.1', false);
    eq(W.identity().kind, 'local', 'another server on this PC');
    local ok, why = W.check();
    eq(ok, false, 'no jump'); eq(why, 'another server on this PC, not XI: Forever Offline');
    eq(SP.server().kind, 'other'); eq(SP.active().name, 'lsb', 'LandSandBoat rules');
    eq(SP.server().label, 'another server on this PC');
    eq(SP.feature('xifedit'), false, 'no Forever queries');
    eq(W.retail(), false); eq(SP.retail(), false);
    back();
end);

test('Forever\'s files: VERSION.txt naming it, the launcher\'s script or exe, the co-op boot file', function ()
    local files = {};
    local VER = [[X:\XI Forever Offline\VERSION.txt]];
    local CORE = [[X:\XI Forever Offline\launcher_core.py]];
    local EXE = [[X:\XI Forever Offline\XI Forever Offline.exe]];
    local COOP = [[X:\XI Forever Offline\Ashita\config\boot\xiforever-coop.ini]];
    W.installPath = function () return [[X:\XI Forever Offline\Ashita\]]; end
    W.readFile = function (p) return files[p]; end
    W.exists = function (p) return files[p] ~= nil; end
    eq(W.foreverFiles(), false, 'nothing there');
    files[VER] = 'Some other server 1.0\n';
    eq(W.foreverFiles(), false, 'another VERSION.txt');
    files[VER] = 'XI: Forever Offline v0.4.18\ncommit c761dac\n';
    eq(W.foreverFiles(), true, 'VERSION.txt');
    files = { [CORE] = '' };
    eq(W.foreverFiles(), true, 'launcher_core.py (the Linux kit too)');
    files = { [EXE] = '' };
    eq(W.foreverFiles(), true, 'the exe');
    files = { [COOP] = '' };
    eq(W.foreverFiles(), true, 'the co-op boot file');
    W.installPath = function () return [[X:\Ashita\]]; end
    back();
end);

test('the live game: retail, whatever profile is picked; unsure counts as the live game', function ()
    on(nil);
    eq(W.identity().kind, 'none'); eq(W.retail(), true); eq(SP.retail(), true);
    eq(SP.active().name, 'retail');
    eq(SP.feature('xifedit'), false, 'auto');
    SP.writeFile, SP.mkdir = function () return true; end, function () end;
    SP.pick('forever');
    eq(SP.active().name, 'forever', 'picked');
    eq(SP.feature('xifedit'), false, 'picked Forever on the live game: still no server features');
    W.commandLine = function () error('no command line'); end
    W.reset();
    eq(W.retail(), true, 'a command line that cannot be read: the live game');
    back();
end);

-- ---------------------------------------------------------------- fame (0x1F0, the add-on channel)

local function fame()
    package.loaded['modules.ui.fame'] = nil;
    local F = require('modules.ui.fame');
    F.me = function () return nil; end
    F.clock = function () return 1000; end
    return F;
end

test('fame: never asked on the live game, nor on another server on this PC, nor when unsure', function ()
    on(nil);
    local F = fame();
    sent = {};
    eq(F.canAsk(), false); eq(F.ask(), false); F.maybeAsk();
    eq(#sent, 0, 'no 0x1F0 on the live game');
    on('pol.exe --server 127.0.0.1', false);
    F = fame();
    eq(F.ask(), false); eq(#sent, 0, 'another local server');
    on('pol.exe --server 127.0.0.1', true);
    F = fame();
    F.available = function () error('broken'); end
    eq(F.ask(), false); eq(#sent, 0, 'unsure');
    F = fame();
    eq(F.ask(), true, 'Forever');
    eq(#sent > 0 and sent[1].id, 0x1F0, 'asked there');
    back();
end);

-- ---------------------------------------------------------------- the search server

local function searchServer()
    package.loaded['modules.ui.ahsearch'] = nil;
    local A = require('modules.ui.ahsearch');
    local opened = 0;
    A.socket = function ()
        opened = opened + 1;
        return { tcp = function ()
            return { settimeout = function () end, connect = function () return nil, 'refused'; end, close = function () end };
        end };
    end;
    A.now = function () return 0; end
    return A, function () return opened; end;
end

test('the search server: no connection of XIHQ\'s own on the live game; elsewhere as before', function ()
    on(nil);
    local A, opened = searchServer();
    local got = {};
    A.raw({ 0, 0 }, function () end, function (out, err) got[#got + 1] = err; end, 'player search');
    A.ask('list', 3, function (out, err) got[#got + 1] = err; end);
    for _ = 1, 5 do A.tick(); end
    eq(opened(), 0, 'no socket');
    eq(#got, 2, 'both answered'); eq(got[1], A.RETAIL); eq(got[2], A.RETAIL);
    on('pol.exe --server 127.0.0.1', true);
    A, opened = searchServer();
    A.raw({ 0, 0 }, function () end, function () end, 'player search');
    A.tick();
    eq(opened(), 1, 'Forever: connected');
    back();
end);

-- ---------------------------------------------------------------- the Auction House: the game's own menu

local function counterOpens(A)
    local t = pkt.new(0x04C, 0x3C);
    t[0x04 + 1] = A.OPEN;
    local e = { id = 0x04C, data = pkt.bytes(t), blocked = false };
    A.packet_in(e);
    return e;
end

test('Auction House on the live game: the counter opens the game\'s own menu, XIHQ\'s window not; Forever as before', function ()
    local A = require('modules.ui.auction');
    local opened = 0;
    local save = { A.enabled, A.onOpen };
    A.enabled, A.onOpen = true, function () opened = opened + 1; end
    on(nil);
    eq(A.available(), false, 'the live game');
    local e = counterOpens(A);
    eq(e.blocked, false, 'the game\'s menu opens'); eq(opened, 0, 'XIHQ\'s window not');
    on('pol.exe --server 127.0.0.1', false);
    eq(A.available(), true, 'another server on this PC: as before');
    on('pol.exe --server 127.0.0.1', true);
    e = counterOpens(A);
    eq(e.blocked, true, 'Forever: XIHQ\'s window'); eq(opened, 1);
    A.enabled = false;
    e = counterOpens(A);
    eq(e.blocked, false, 'Forever, own_auction off: the game\'s'); eq(opened, 1);
    A.retail = function () error('broken'); end
    eq(A.available(), false, 'unsure: the game\'s menu');
    A.retail = function () return require('lib.xifoworld').retail(); end
    A.enabled, A.onOpen = save[1], save[2];
    back();
end);

-- ---------------------------------------------------------------- Auto-stack (0x03A)

test('auto-stack on the live game: as on Forever, merged at once after a move, COOLDOWN apart', function ()
    local S = require('modules.ui.itemsort');
    local clock, out = 100, {};
    local ore = { StackSize = 12 };
    local bags = {};
    local save = { S.now, S.send, S.inWorld, S.items_of, S.engaged, S.zoning, S.gameBusy, S.trading, S.windowOpen };
    S.now = function () return clock; end
    S.send = function (id, t) out[#out + 1] = { id = id, t = t, at = clock }; return true; end
    S.inWorld = function () return true; end
    S.items_of = function (b) return bags[b] or {}; end
    S.engaged, S.zoning, S.gameBusy, S.trading = function () return false; end, function () return false; end,
        function () return false; end, function () return false; end;
    S.windowOpen = function () return false; end
    local function two() return { { bag = 0, index = 1, id = 640, count = 5, res = ore }, { bag = 0, index = 3, id = 640, count = 4, res = ore } }; end
    local function run(from, to) for t = from, to, 0.25 do clock = t; S.tick({ auto_stack = true }); end end

    on(nil);   -- the live game
    S.reset();
    bags[0] = { { bag = 0, index = 1, id = 640, count = 5, res = ore } };
    S.moved({ bag = 5, index = 2, id = 640, count = 4, res = ore }, 0);
    bags[0] = two();
    run(100, 101);
    eq(#out, 1, 'at once after a move');
    -- refused, and new part stacks show: the next no sooner than COOLDOWN after the last
    bags[0] = { { bag = 0, index = 1, id = 640, count = 5, res = ore }, { bag = 0, index = 2, id = 4112, count = 3, res = ore },
        { bag = 0, index = 3, id = 4112, count = 2, res = ore } };
    run(101.25, 120);
    eq(#out, 2, 'then the next');
    eq(out[2].at - out[1].at >= S.COOLDOWN, true, 'COOLDOWN apart');
    S.now, S.send, S.inWorld, S.items_of, S.engaged, S.zoning, S.gameBusy, S.trading, S.windowOpen = unpack(save);
    S.reset();
    back();
end);

-- ---------------------------------------------------------------- synthesis

test('synthesis repeats: RETAIL_GAP from start to start on the live game, 3 s after the result on Forever', function ()
    local Y = require('modules.ui.synth');
    local save = { Y.bench, Y.packet, Y.retail, Y.itemName, Y.now, Y.myServerId };
    local clock, sent = 0, 0;
    Y.bench = function () return {}; end
    Y.packet = function () return pkt.new(0x096, 0x24); end
    Y.itemName = function () return 'x'; end
    Y.now = function () return clock; end
    Y.myServerId = function () return 7; end
    pkt.out = function (id) if id == 0x096 then sent = sent + 1; end end
    local r = { [6] = { 1 } };

    for _, live in ipairs({ true, false }) do
        Y.retail = function () return live; end
        Y.state, Y.repeats, Y.nextAt, sent, clock = nil, 0, nil, 0, 0;
        eq(Y.start(r, 2), true); eq(Y.repeats, 2, 'as asked');
        Y.state = nil; clock = 5;   -- result 5 s after the start
        Y.result = nil;
        Y.packet_in({ id = 0x06F, data = string.rep(string.char(0), 0x40) });
        if live then
            eq(Y.nextAt, Y.RETAIL_GAP, 'live: no sooner than RETAIL_GAP after the start');
        else
            eq(Y.nextAt, 8, 'Forever: 3 s after the result');
        end
    end
    Y.retail = function () error('broken'); end
    eq(Y.paced(), true, 'unsure: paced');
    Y.bench, Y.packet, Y.retail, Y.itemName, Y.now, Y.myServerId = unpack(save);
    Y.state, Y.repeats, Y.nextAt, Y.startedAt = nil, 0, nil, nil;
    pkt.out = nil;
end);

pkt.out = nil;
SP.readFile, SP.installPath, SP.writeFile, SP.mkdir = SPread0, SPinstall0, SPwrite0, SPmkdir0;
back();
return results;
