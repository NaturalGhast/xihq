-- The live game: the windows that ask the search server themselves (Friend List details, Player Search, a
-- linkshell's members) open no connection of XIHQ's own there (modules/ui/ahsearch). On XI Forever, as before.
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
local line0, install0 = W.commandLine, W.foreverInstall;

-- Plays on: line (nil: the live game). A fresh search server whose sockets are counted.
local opened = 0;
local function on(line)
    W.commandLine = function () return line; end
    W.foreverInstall = function () return true; end
    W.reset();
    package.loaded['modules.ui.ahsearch'] = nil;
    local A = require('modules.ui.ahsearch');
    opened = 0;
    A.socket = function ()
        opened = opened + 1;
        return { tcp = function ()
            return { settimeout = function () end, connect = function () return nil, 'refused'; end, close = function () end };
        end };
    end;
    A.now = function () return 0; end
    return A;
end
local function pump(A) for _ = 1, 5 do A.tick(); end end

test('Friend List: no search for online friends on the live game; on XI Forever, one a minute each', function ()
    local F = require('modules.ui.friends');
    local now = 1000;
    F.now = function () return now; end
    local list = { { name = 'Petpal', online = true }, { name = 'Nyanell', online = true } };
    for _, live in ipairs({ true, false }) do
        local A = on((not live) and 'pol.exe --server 127.0.0.1' or nil);
        F.info, F.asking = {}, nil;
        for k = 0, 180, 0.5 do now = 1000 + k; F.lookups(list); pump(A); end
        if live then
            eq(opened, 0, 'the live game: no connection');
        else
            eq(opened > 0, true, 'XI Forever: searched');
        end
    end
    F.now = function () return os.clock(); end
    F.info, F.asking = {}, nil;
end);

test('Player Search and linkshell members: no connection on the live game', function ()
    local A = on(nil);
    local S = require('modules.ui.social');
    S.zone = function () return 0; end
    local res = S.autoSearch();
    pump(A);
    eq(opened, 0, 'Player Search');
    eq(res.busy, false, 'answered'); eq(res.game, true, "the game's /sea instead (modules/ui/seagame)");
    local L = require('modules.ui.linkshell');
    L.lists = {};
    local l = L.ask(1234, true);
    pump(A);
    eq(opened, 0, 'linkshell members');
    eq(l.err, A.RETAIL);
    S.res = nil;
    L.lists = {};
end);

test('the live game: the game\'s search, friend list and linkshell menus stay its own; /sea is the game\'s', function ()
    local S = require('modules.ui.social');
    local L = require('modules.ui.linkshell');
    local onSave, openSave = S.on, S.open;
    S.on, S.open = function () return true; end, function () end;
    S.zone = function () return 0; end
    -- XIHQ's closing of a game menu: counted Escs
    local esc = 0;
    local menu = '';
    local sys = { on = function () return true; end, menu = function () return menu; end, front = function () return true; end,
        busy = function () return false; end, esc = function () esc = esc + 1; end };
    S.sys, L.sys = sys, sys;
    S.now = function () return 1000; end
    L.now = function () return 1000; end

    on(nil);
    eq(S.searchOff(), true);
    for _, m in ipairs({ 'searchma', 'scresult', 'chscjob', 'sccomite', 'friend', 'flistmai' }) do
        eq(S.leftToGame(m), true, m .. ' left to the game');
    end
    eq(S.leftToGame('blklist'), false, 'the blacklist stays XIHQ\'s');
    eq(L.leftToGame('link1'), true, 'linkshell menus left to the game'); eq(L.membersOff(), true);
    eq(S.command('/sea all'), false, '/sea: the game\'s'); eq(S.command('/seacom'), false);
    eq(S.command('/friendlist'), false); eq(S.command('/flist'), false);
    eq(S.command('/blacklist add Foo'), true, '/blacklist still XIHQ\'s');
    menu = 'searchma'; S.closing, S.gaveUp = nil, nil; S.closeNative();
    menu = 'link3'; L.closing, L.gaveUp = nil, nil; L.closeNative();
    eq(esc, 0, 'nothing closed');
    menu = 'blklist'; S.closeNative();
    eq(esc, 1, 'the blacklist is still closed for XIHQ\'s');

    on('pol.exe --server 127.0.0.1');
    esc = 0;
    eq(S.leftToGame('searchma'), false); eq(L.leftToGame('link1'), false); eq(L.membersOff(), false);
    eq(S.command('/sea all'), true, 'Forever: XIHQ\'s search');
    menu = 'searchma'; S.closing, S.gaveUp = nil, nil; S.closeNative();
    eq(esc, 1, 'Forever: the game\'s search closed for XIHQ\'s');

    S.on, S.open, S.sys, L.sys = onSave, openSave, nil, nil;
    S.closing, S.gaveUp, L.closing, L.gaveUp, S.res = nil, nil, nil, nil, nil;
end);

W.commandLine, W.foreverInstall = line0, install0;
W.reset();
package.loaded['modules.ui.ahsearch'] = nil;
return results;
