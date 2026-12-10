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

-- Ashita reads the game's items (auction.itemsReadable): its own test below turns that off
require('modules.ui.auction').itemRes = function () return { Name = { 'Bronze Axe' } }; end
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

test("Auction House: Ashita can't read the game's items: the game's own menu, said once; back by itself once it can", function ()
    package.loaded['imgui'] = package.loaded['imgui'] or setmetatable({}, { __index = function () return function () return 0; end; end });
    local A = require('modules.ui.auction');
    local G = require('modules.ui.ahgame');
    local win = require('modules.ui.windows.auction');
    local save = { A.itemRes, A.chat, A.zone, A.enabled, A.onOpen, G.ready, A.counterIn, A.now, G.openGame };
    local gameOpens, gameOk = 0, true;
    G.openGame = function () gameOpens = gameOpens + 1; return gameOk, (not gameOk) and 'counter' or nil; end
    local readable, zone, said, opened, asked = false, 245, {}, 0, {};
    A.itemRes = function (id) asked[#asked + 1] = id; return readable and { Name = { 'Bronze Axe' } } or nil; end
    A.chat = function (m) said[#said + 1] = m; end
    A.zone = function () return zone; end
    A.counterIn = function () return false; end
    A.now = function () return 1000; end
    A.enabled, A.onOpen = true, function () opened = opened + 1; end
    G.ready = function () return true; end
    A.readable, A.toldUnreadable, A.hereAt = nil, nil, nil;
    for _, srv in ipairs({ { 'retail', nil, false }, { 'XI Forever', 'pol.exe --server 127.0.0.1', true } }) do
        on(srv[2], srv[3]);
        A.readable = nil;
        readable = false;
        eq(A.available(), false, srv[1] .. ': unreadable: off');
        eq(asked[1], A.PROBE[1], srv[1] .. ': a weapon asked');
        local e = counterOpens(A);
        eq(e.blocked, false, srv[1] .. ': the game\'s menu opens'); eq(opened, 0, srv[1] .. ': XIHQ\'s window not');
        eq(G.active, false, srv[1] .. ': not hidden, nothing browsed');
        local off, why = win.off();
        eq(off, false, srv[1] .. ': not greyed'); eq(why, A.GAME_TIP, srv[1] .. ": its tooltip: the game's");
        local n0 = gameOpens;
        local may, why2 = win.def.canOpen();
        eq(may, false, srv[1] .. ": XIHQ's window not"); eq(why2, nil, srv[1] .. ': nothing said');
        eq(gameOpens, n0 + 1, srv[1] .. ": the game's own menu, from anywhere (as ahgo)");
        gameOk = false;
        may, why2 = win.def.canOpen();
        eq(why2, A.NO_ITEMS, srv[1] .. ": a client that can't: talk to a counter");
        gameOk = true;
        zone = 100;   -- no auction house here: greyed, not opened
        A.hereAt = nil;
        off, why = win.off();
        eq(off, true); eq(why, A.NO_AH);
        n0 = gameOpens;
        may, why2 = win.def.canOpen();
        eq(why2, A.NO_AH); eq(gameOpens, n0, srv[1] .. ': elsewhere: nothing opened');
        zone, A.hereAt = 245, nil;
    end
    eq(#said, 1, 'said once a session'); eq(said[1], A.UNREADABLE);
    local n = #asked;
    A.available(); A.available();
    eq(#asked, n, 'asked once per zone');
    -- an Ashita that reads them: back on the next zone
    readable, zone = true, 246;
    eq(A.available(), true, 'readable: XIHQ\'s window again');
    local e = counterOpens(A);
    eq(e.blocked, true, 'Forever: XIHQ\'s window'); eq(opened, 1);
    eq((win.off()), false, 'not greyed');
    eq(#said, 1, 'nothing more said');
    -- a name that comes back empty counts as unreadable
    A.itemRes = function () return { Name = { '' } }; end
    zone = 247;
    eq(A.itemsReadable(), false, 'empty names');
    A.itemRes, A.chat, A.zone, A.enabled, A.onOpen, G.ready, A.counterIn, A.now = save[1], save[2], save[3], save[4], save[5], save[6], save[7], save[8];
    G.openGame = save[9];
    A.readable, A.toldUnreadable, A.hereAt = nil, nil, nil;
    back();
end);

test('Auction House on the live game: XIHQ\'s window over the game\'s own menu when it can read it, else the game\'s', function ()
    local A = require('modules.ui.auction');
    local G = require('modules.ui.ahgame');
    local opened = 0;
    local save = { A.enabled, A.onOpen, G.ready };
    A.enabled, A.onOpen = true, function () opened = opened + 1; end
    on(nil);
    eq(A.route(), 'game', 'the live game: through the game\'s menu');
    G.ready = function () return false; end
    eq(A.available(), false, 'a client XIHQ can\'t read');
    local e = counterOpens(A);
    eq(e.blocked, false, 'the game\'s menu opens'); eq(opened, 0, 'XIHQ\'s window not'); eq(G.active, false);
    G.ready = function () return true; end
    eq(A.available(), true, 'a client XIHQ can read');
    e = counterOpens(A);
    eq(e.blocked, false, 'the game\'s menu still opens (under XIHQ\'s window)'); eq(opened, 1, 'XIHQ\'s window');
    eq(G.active, true, 'XIHQ browses through it'); eq(G.browsing(), true);
    eq(G.hidden().auc1, true, 'its menus hidden'); eq(G.hidden().auclist, true);
    G.active = false;
    A.enabled = false;
    e = counterOpens(A);
    eq(e.blocked, false, 'own_auction off: the game\'s'); eq(opened, 1); eq(G.active, false);
    A.enabled = true;
    on('pol.exe --server 127.0.0.1', false);
    eq(A.route(), 'own'); eq(A.available(), true, 'another server on this PC: as before');
    on('pol.exe --server 127.0.0.1', true);
    e = counterOpens(A);
    eq(e.blocked, true, 'Forever: XIHQ\'s window, the game\'s menu never sees it'); eq(opened, 2); eq(G.active, false);
    A.forceGame = true;
    eq(A.route(), 'game', '/xihq ahroute game: the live game\'s way on Forever');
    A.forceGame = false;
    A.retail = function () error('broken'); end
    eq(A.route(), 'game', 'unsure: the live game\'s way');
    A.retail = function () return require('lib.xifoworld').retail(); end
    A.enabled, A.onOpen, G.ready = save[1], save[2], save[3];
    back();
end);

test("Auction House on every server: bids, listings and your sales anywhere in a zone with an auction house", function ()
    local A = require('modules.ui.auction');
    local save = { A.counterIn, A.now, A.zone };
    local inZone, zone, clock = false, 100, 100;
    A.counterIn = function () return inZone; end
    A.zone = function () return zone; end
    A.now = function () return clock; end
    local function tryAll()
        clock = clock + 1;   -- (past the half second the answer is kept)
        local n0 = #sent;
        local r = {};
        A.bidding, A.bidLock = nil, nil;   -- (no answers here: each try a bid of its own)
        r[1] = { A.bid(4096, 500, false) };
        r[2] = { A.askFee({ id = 4096, index = 3 }, 600, false) };
        A.salesAt, A.sales = nil, { [0] = { id = 4096, stack = false, price = 600 } };
        r[3] = { A.refresh() };
        A.sales = { [0] = { id = 4096, stack = false, price = 600 } };
        r[4] = { A.take(0) };
        A.fee = { id = 4096, index = 3, stack = false, price = 600, fee = 10 };
        A.sales = {};
        r[5] = { A.list() };
        return r, #sent - n0;
    end
    for _, srv in ipairs({ { 'retail', nil, false }, { 'XI Forever', 'pol.exe --server 127.0.0.1', true },
        { 'an LSB server', 'pol.exe --server 203.0.113.7', false } }) do
        on(srv[2], srv[3]);
        zone, inZone = 100, false;   -- Ronfaure (East): none
        local r, n = tryAll();
        for k = 1, 5 do
            eq(r[k][1], false, srv[1] .. ': no auction house here: refused ' .. k);
            eq(r[k][2], A.NO_AH, srv[1] .. ': why ' .. k);
        end
        eq(n, 0, srv[1] .. ': a zone without one: nothing sent (its server: "temporarily closed")');
        zone = 245;   -- Lower Jeuno, away from its counters
        r, n = tryAll();
        for k = 1, 5 do eq(r[k][1], true, srv[1] .. ': sent ' .. k); end
        eq(n, 5, srv[1] .. ': a zone on the list: anywhere in it');
        for k = #sent - 4, #sent do eq(sent[k].id, 0x04E); end
        zone, inZone = 999, true;
        r, n = tryAll();
        eq(n, 5, srv[1] .. ': a zone with an Auction Counter in it');
    end
    A.counterIn, A.now, A.zone = save[1], save[2], save[3];
    A.sales, A.fee, A.salesAt, A.waiting, A.hereAt = {}, nil, nil, {}, nil;
    back();
end);

test("Auction House on every server: its window opens only in a zone with one; its entries greyed, saying why", function ()
    package.loaded['imgui'] = package.loaded['imgui'] or setmetatable({}, { __index = function () return function () return 0; end; end });
    for _, n in ipairs({ 'ImGuiChildFlags_NavFlattened', 'ImGuiCol_ResizeGrip', 'ImGuiCol_ResizeGripActive', 'ImGuiCol_ResizeGripHovered', 'ImGuiCol_ScrollbarBg', 'ImGuiCol_ScrollbarGrab', 'ImGuiCol_ScrollbarGrabActive', 'ImGuiCol_ScrollbarGrabHovered', 'ImGuiCond_Always', 'ImGuiCond_Appearing', 'ImGuiFocusedFlags_RootAndChildWindows', 'ImGuiHoveredFlags_AllowWhenBlockedByActiveItem', 'ImGuiHoveredFlags_AnyWindow', 'ImGuiHoveredFlags_ChildWindows', 'ImGuiHoveredFlags_RootAndChildWindows', 'ImGuiPopupFlags_AnyPopupId', 'ImGuiPopupFlags_AnyPopupLevel', 'ImGuiStyleVar_ItemSpacing', 'ImGuiStyleVar_ScrollbarSize', 'ImGuiStyleVar_WindowBorderSize', 'ImGuiStyleVar_WindowPadding', 'ImGuiWindowFlags_NoBackground', 'ImGuiWindowFlags_NoBringToFrontOnFocus', 'ImGuiWindowFlags_NoCollapse', 'ImGuiWindowFlags_NoFocusOnAppearing', 'ImGuiWindowFlags_NoInputs', 'ImGuiWindowFlags_NoResize', 'ImGuiWindowFlags_NoSavedSettings', 'ImGuiWindowFlags_NoScrollWithMouse', 'ImGuiWindowFlags_NoScrollbar', 'ImGuiWindowFlags_NoTitleBar' }) do rawset(_G, n, rawget(_G, n) or 0); end   -- (wm's flags)
    local A = require('modules.ui.auction');
    local G = require('modules.ui.ahgame');
    local wm = require('modules.ui.wm');
    local win = require('modules.ui.windows.auction');
    local save = { A.counterIn, A.now, A.zone, G.ready, wm.S, wm.say, wm.defs.auction, A.refresh };
    local zone, clock, said = 100, 100, {};
    A.counterIn = function () return false; end
    A.zone = function () return zone; end
    A.now = function () return clock; end
    A.refresh = function () return true; end
    G.ready = function () return true; end
    wm.S = { windows = {} };
    wm.say = function (m) said[#said + 1] = m; end
    if not wm.defs.auction then wm.register(win.def); end
    for _, srv in ipairs({ { 'retail', nil, false }, { 'XI Forever', 'pol.exe --server 127.0.0.1', true },
        { 'an LSB server', 'pol.exe --server 203.0.113.7', false } }) do
        on(srv[2], srv[3]);
        zone, clock, said = 100, clock + 1, {};
        wm.close('auction');
        local off, why = win.off();
        eq(off, true, srv[1] .. ': greyed'); eq(why, A.NO_AH, srv[1] .. ': its tooltip');
        wm.open('auction');   -- a keybind, /xihq win auction, a menu
        eq(wm.isOpen('auction'), false, srv[1] .. ': not opened');
        eq(said[1], A.NO_AH, srv[1] .. ': the line in chat');
        wm.toggle('auction');
        eq(wm.isOpen('auction'), false, srv[1] .. ': toggled: not opened either'); eq(#said, 2);
        zone, clock = 245, clock + 1;
        off, why = win.off();
        eq(off, false, srv[1] .. ': in Lower Jeuno: not greyed'); eq(why, nil);
        wm.open('auction');
        eq(wm.isOpen('auction'), true, srv[1] .. ': opens anywhere in the zone'); eq(#said, 2, 'nothing said');
        wm.close('auction');
    end
    -- the Main Menu's list carries the why to its greyed row
    local mm = require('modules.ui.windows.mainmenu');
    zone, clock = 100, clock + 1;
    local social;
    for _, b in ipairs(mm.BUTTONS) do if b.id == 'social' then social = b; end end
    eq(social ~= nil, true, 'Social');
    local found;
    for _, it in ipairs(mm.items(social)) do
        if it[1]:find('Auction House', 1, true) then found = it; end
    end
    eq(found ~= nil, true, 'the Main Menu has it');
    eq(found[3], true, 'greyed'); eq(found.tip, A.NO_AH, 'its tooltip');
    A.counterIn, A.now, A.zone, G.ready, wm.S, wm.say, A.refresh = save[1], save[2], save[3], save[4], save[5], save[6], save[8];
    A.hereAt = nil;
    if not save[7] then
        wm.defs.auction = nil;
        for k = #wm.list, 1, -1 do if wm.list[k].id == 'auction' then table.remove(wm.list, k); end end
    end
    back();
end);

-- A pretend client: memory, menus and the game's answers to its keys (modules/ui/ahgame).
local function client()
    local G = require('modules.ui.ahgame');
    local m = { bytes = {}, open = {}, calls = {}, clock = 0 };
    local b = m.bytes;
    local function w8(a, v) b[a] = v % 256; end
    local function w16(a, v) w8(a, v); w8(a + 1, math.floor(v / 256)); end
    local function w32(a, v) w16(a, v % 65536); w16(a + 2, math.floor(v / 65536)); end
    local function wstr(a, s) for i = 1, #s do w8(a + i - 1, s:byte(i)); end w8(a + #s, 0); end
    m.w8, m.w16, m.w32 = w8, w16, w32;
    local function r8(a) return b[a] or 0; end
    local function r16(a) return r8(a) + r8(a + 1) * 256; end
    local function r32(a) return r16(a) + r16(a + 2) * 65536; end
    local A = { INPUT = 1, CURSOR = 2, INDEX = 3, LIST_VT = 0x1000, LIST_SLOT = 0x2000, HIST_VT = 0x1100,
        HIST_SLOT = 0x2004, STATE = 0x2008 };
    w32(A.LIST_VT + 0x5C, 4);   -- the list's OnSelect
    w16(A.STATE, 4);
    local nextMenu = 0x10000;
    function m.show(name)
        local e = nextMenu; nextMenu = nextMenu + 0x100;
        w16(e + 0x4C, 1);
        m.open[#m.open + 1] = { entry = e, name = name };
        return e;
    end
    function m.entry(name) for _, x in ipairs(m.open) do if x.name == name then return x.entry; end end end
    function m.close(name)
        for k, x in ipairs(m.open) do if x.name == name then table.remove(m.open, k); return; end end
    end
    -- category 3 (Swords): one item sold singly (16535: 2 for sale), one also in stacks (17318: 1 / 4)
    function m.list(menu)
        local H = 0x3000;
        w32(A.LIST_SLOT, H); w32(H, A.LIST_VT); w32(H + 8, menu); w8(H + 0x898, 0);
        local rows = { { 3, 16535, 2, 0 }, { 3, 17318, 1, 0 }, { 4, 17318, 0, 4 } };
        w16(H + 0x20, #rows); w32(H + 0x38, 0x4000);
        for i, r in ipairs(rows) do
            local e = 0x5000 + (i - 1) * 0x10;
            w32(0x4000 + (i - 1) * 0x54 + 0x48, e);
            w32(e, r[1]); w16(e + 4, r[2]); w32(e + 8, r[3]); w32(e + 0xC, r[4]);
        end
    end
    function m.history(menu, id, stack)
        local H = 0x3100;
        w32(A.HIST_SLOT, H); w32(H, A.HIST_VT); w32(H + 8, menu); w32(H + 0x58, stack and 7 or 6); w16(H + 0x898, id);
        local sales = { { 900, 1765000000, 'Seller', 'Buyer' }, { 800, 1764000000, 'Abc', 'Def' } };
        w16(H + 0x20, #sales); w32(H + 0x38, 0x6000);
        for i, x in ipairs(sales) do
            local e = 0x7000 + (i - 1) * 0x2C;
            w32(0x6000 + (i - 1) * 0x54 + 0x48, e);
            w32(e + 4, x[1]); w32(e + 8, x[2]); wstr(e + 0x0C, x[3]); wstr(e + 0x1C, x[4]);
        end
    end
    local OPENS = { auc1 = { [1] = 'auc2' }, auc2 = { [1] = 'aucweapo' } };
    G.found = A;
    G.mem = { r8 = r8, r16 = r16, r32 = r32, w8 = w8, str = function (a, n)
        local t = {};
        for i = 0, n - 1 do t[#t + 1] = string.char(r8(a + i)); end
        return table.concat(t);
    end };
    G.menus = function () return m.open; end
    G.inClient = function (x) return x == 4; end
    G.now = function () return m.clock; end
    G.call = {
        input = function (f, menu, key)
            eq(f, A.INPUT, 'MenuInput');
            local name;
            for _, x in ipairs(m.open) do if x.entry == menu then name = x.name; end end
            m.calls[#m.calls + 1] = (key == 5 and 'enter ' or 'esc ') .. tostring(name) .. ' ' .. r16(menu + 0x4C);
            if key == 6 then m.close(name); return 0; end
            local c = r16(menu + 0x4C);
            if OPENS[name] and OPENS[name][c] then m.show(OPENS[name][c]);
            elseif name == 'aucweapo' then
                if not m.entry('auclist') then m.show('auclist'); end
                m.list(m.entry('auclist'));
            elseif name == 'auc3' and c == 1 then
                m.close('auc3'); m.close('auclist');
                local hm = m.show('auchisto');
                m.history(hm, m.chosen.id, m.chosen.stack);
            end
            return 0;
        end,
        cursor = function (f, menu, n) eq(f, A.CURSOR, 'SetCursor'); w16(menu + 0x4C, n); end,
        index = function (f, h, i) eq(f, A.INDEX, 'SetIndex'); m.calls[#m.calls + 1] = 'index ' .. i; end,
        select = function (f, h, i)
            eq(f, 4, 'the list\'s OnSelect');
            local e = r32(0x4000 + i * 0x54 + 0x48);
            m.chosen = { id = r16(e + 4), stack = r32(e) == 4 };
            m.calls[#m.calls + 1] = 'select ' .. i;
            m.show('auc3');
            return 1;
        end,
    };
    function m.run(n) for _ = 1, n or 30 do m.clock = m.clock + 1; G.tick(); end end
    return G, m;
end

test('the live game\'s lists: each category\'s way through the game\'s menus', function ()
    local G = require('modules.ui.ahgame');
    local function way(cat)
        local t = {};
        for _, s in ipairs(G.PATH[cat]) do t[#t + 1] = s[1] .. ' ' .. s[2]; end
        return table.concat(t, ', ');
    end
    eq(way(3), 'auc1 1, auc2 1, aucweapo 3', 'Swords');
    eq(way(15), 'auc1 1, auc2 1, aucweapo 15, aucammo 1', 'Ammunition');
    eq(way(33), 'auc1 1, auc2 4', 'Medicines');
    eq(way(52), 'auc1 1, auc2 7, aucfood 1, aucmeals 1', 'Meat & Eggs');
    eq(way(51), 'auc1 1, auc2 7, aucfood 3', 'Fish');
    eq(way(22), 'auc1 1, auc2 2, aucarmor 3', 'Neck');
    -- every category XIHQ's window lists has a way
    package.loaded['imgui'] = package.loaded['imgui'] or setmetatable({}, { __index = function () return function () return 0; end; end });
    local okW, win = pcall(require, 'modules.ui.windows.auction');
    eq(okW, true, 'the window: ' .. tostring(win));
    do
        for _, grp in ipairs(win.GROUPS) do
            for _, c in ipairs(grp[2]) do eq(G.PATH[c[1]] ~= nil, true, 'a way to ' .. c[2]); end
        end
    end
end);

test('the live game\'s lists: a category through the game\'s menu, read as the search server\'s', function ()
    local G, m = client();
    G.active, G.left, G.goal, G.closing, G.wait = false, false, nil, nil, 0;
    local got, err;
    local saveMay = G.mayOpen;
    G.mayOpen = function () return false; end
    G.ask('list', 3, function (r, e) got, err = r, e; end);
    eq(err, 'zone', 'no game menu open, no auction house in the zone');
    G.mayOpen = saveMay;
    m.show('auc1');
    G.opened();
    G.ask('list', 3, function (r, e) got, err = r, e; end);
    m.run(20);
    eq(err, nil, 'no error');
    eq(table.concat(m.calls, ', '), 'enter auc1 1, enter auc2 1, enter aucweapo 3', 'the game\'s own keys, one per menu');
    eq(#got.items, 2, 'two items');
    eq(got.items[1].id, 16535); eq(got.items[1].single, 2); eq(got.items[1].stacks, false, 'no stacks');
    eq(got.items[2].id, 17318); eq(got.items[2].single, 1); eq(got.items[2].stack, 4); eq(got.items[2].stacks, true);
    eq(G.goal, nil, 'done');
    -- another category of the same menu: Enter on the menu under the list, nothing closed
    m.calls = {};
    G.ask('list', 4, function (r, e) got, err = r, e; end);
    m.run(10);
    eq(table.concat(m.calls, ', '), 'enter aucweapo 4', 'one Enter');
    -- the window closed: the game's menus close (an Esc at a time)
    m.calls = {};
    G.close();
    m.run(10);
    eq(#m.open, 0, 'all closed'); eq(G.active, false);
    eq(m.calls[1], 'esc auclist 1', 'the list first');
end);

test('the live game\'s lists: an item\'s price history through History, oldest first', function ()
    local G, m = client();
    G.active, G.left, G.goal, G.closing, G.wait = false, false, nil, nil, 0;
    m.open = {};
    m.show('auc1');
    G.opened();
    local got, err, listed;
    G.ask('history', { cat = 3, id = 17318, stack = true, onList = function (l) listed = l; end },
        function (r, e) got, err = r, e; end);
    m.run(30);
    eq(err, nil, 'no error');
    eq(listed ~= nil, true, 'the list came on the way');
    eq(table.concat(m.calls, ', '),
        'enter auc1 1, enter auc2 1, enter aucweapo 3, index 2, select 2, enter auc3 1', 'list, the stack row, History');
    eq(got.id, 17318); eq(got.stack, true); eq(got.stock, 4, 'stacks for sale');
    eq(#got.sales, 2);
    eq(got.sales[1].price, 800, 'oldest first'); eq(got.sales[1].seller, 'Abc'); eq(got.sales[2].buyer, 'Buyer');
    -- an item not sold that way
    G.ask('history', { cat = 3, id = 16535, stack = true }, function (r, e) got, err = r, e; end);
    m.run(30);
    eq(err, 'not listed', 'no stack row');
    -- a new pick takes the place of one not answered
    local first;
    G.ask('list', 4, function (r, e) first = e; end);
    G.ask('list', 3, function () end);
    eq(first, 'canceled');
    -- given back to the game: nothing hidden, keys the game's
    G.letGo();
    eq(G.hidden(), nil); eq(G.browsing(), false);
    local p = {}; for k = 0, 255 do p[k] = 0x80; end
    G.keyState(p);
    eq(p[0x1C], 0x80, 'Enter: the game\'s');
    G.active, G.left = false, false;
end);

test('the live game\'s lists: the game\'s item info beside the hidden list is on no layer, its own back as it closes', function ()
    local G, m = client();
    G.active, G.left, G.goal, G.closing, G.wait, G.covered = false, false, nil, nil, 0, nil;
    m.open = {};
    m.show('auc1');
    local info = m.show('iteminfo');
    m.w8(info + 0x60, 3);
    G.opened();
    m.run(1);
    eq(m.bytes[info + 0x60], 0xFF, 'browsing: not drawn');
    m.w8(info + 0x60, 3);   -- the game opens it again for the next item: its layer set anew
    m.run(1);
    eq(m.bytes[info + 0x60], 0xFF, 'again');
    m.w8(info + 0x6E, 1);   -- closing: drawn, so the close can finish
    m.run(1);
    eq(m.bytes[info + 0x60], 3, 'closing: its own layer');
    m.w8(info + 0x6E, 0);
    m.run(1);
    eq(m.bytes[info + 0x60], 0xFF);
    G.letGo();
    m.run(1);
    eq(m.bytes[info + 0x60], 3, 'given back to the game: its own layer');
    G.left = false;
    m.run(1);
    eq(m.bytes[info + 0x60], 0xFF);
    G.coverInfo(false);   -- XIHQ unloaded
    eq(m.bytes[info + 0x60], 3, 'unloaded: its own layer');
    eq(G.covered, nil);
    G.active, G.left = false, false;
end);

test("the live game's lists: away from a counter, the game's menu opened as ahgo does, its check put back", function ()
    local G, m = client();
    G.active, G.left, G.goal, G.closing, G.wait, G.remote = false, false, nil, nil, 0, nil;
    m.open = {};
    local save = { G.mayOpen, G.find, G.inject };
    local here, injected = true, {};
    local STAY = 0x8000;
    m.w8(STAY + 9, 0x75);   -- jnz: the menu closes away from a counter
    G.mayOpen = function () return here; end
    G.find = function (sig) eq(sig, G.STAY[1], "ahgo's pattern"); return STAY; end
    G.inject = function (b) injected[#injected + 1] = b; end
    local got, err;
    G.ask('list', 3, function (r, e) got, err = r, e; end);
    eq(err, nil, 'waits for the menu');
    eq(#injected, 1, "the counter's open answer, to the game only");
    eq(#injected[1], 0x3C); eq(injected[1][1], 0x4C); eq(injected[1][5], 0x02, 'open'); eq(injected[1][11], 0x04);
    eq(m.bytes[STAY + 9], 0xEB, 'stays open away from a counter');
    G.ask('list', 3, function (r, e) got, err = r, e; end);
    eq(#injected, 1, 'opened once'); eq(err, 'canceled', 'the first pick: the second takes its place'); err = nil;
    m.run(2);
    eq(err, nil, 'still waiting'); eq(m.bytes[STAY + 9], 0xEB);
    m.show('auc1');   -- the answer reaches the game: its menu
    G.opened();
    m.run(20);
    eq(err, nil); eq(#got.items, 2, 'browsed through it');
    G.close();
    m.run(15);
    eq(G.active, false); eq(G.remote, nil);
    eq(m.bytes[STAY + 9], 0x75, 'closed: the check back');
    -- no answer: given up, the check back
    G.ask('list', 3, function (r, e) got, err = r, e; end);
    eq(#injected, 2);
    m.run(G.TIMEOUT + 2);
    eq(err, 'no answer'); eq(m.bytes[STAY + 9], 0x75); eq(G.remote, nil);
    -- XIHQ unloads while it is open
    G.ask('list', 3, function () end);
    eq(m.bytes[STAY + 9], 0xEB);
    G.unstay();
    eq(m.bytes[STAY + 9], 0x75, 'unloaded: the check back');
    G.goal = nil;
    -- ahgo loaded too: its jmp stays
    m.w8(STAY + 9, 0xEB);
    G.ask('list', 3, function () end);
    G.goal = nil;
    G.unstay();
    eq(m.bytes[STAY + 9], 0xEB, "ahgo's patch left as it was");
    -- no auction house here, or a client without the pattern
    m.w8(STAY + 9, 0x75);
    here = false;
    G.ask('list', 3, function (r, e) err = e; end);
    eq(err, 'zone'); eq(#injected, 4, 'nothing handed to the game');
    here = true;
    G.find = function () return 0; end
    G.ask('list', 3, function (r, e) err = e; end);
    eq(err, 'counter', "can't here: talk to a counter"); eq(m.bytes[STAY + 9], 0x75);
    G.mayOpen, G.find, G.inject = save[1], save[2], save[3];
    G.remote = nil;
end);

test("the live game's lists: the open answer seen before the game makes its menu is not taken as closed", function ()
    local G, m = client();
    G.active, G.left, G.goal, G.closing, G.wait, G.covered, G.opening = false, false, nil, nil, 0, nil, nil;
    m.open = {};
    G.opened();   -- the counter's answer: the game's menu not made yet
    local got, err;
    G.ask('list', 3, function (r, e) got, err = r, e; end);
    m.run(1);
    eq(G.active, true, "still XIHQ's"); eq(err, nil, 'waiting, not closed'); eq(G.hidden() ~= nil, true, 'kept hidden');
    m.show('auc1');   -- the game made it
    m.run(20);
    eq(err, nil); eq(#got.items, 2, 'the list');
    -- closed for real later: closed at once
    m.open = {};
    m.run(1);
    eq(G.active, false, 'closed');
    -- an answer that never becomes a menu: closed after the wait
    G.opened();
    G.ask('list', 3, function (r, e) got, err = r, e; end);
    m.run(G.OPEN_WAIT + 1);
    eq(err, 'closed'); eq(G.active, false);
end);

test("Auction House window: a category's rows in, no error over them", function ()
    package.loaded['imgui'] = package.loaded['imgui'] or setmetatable({}, { __index = function () return function () return 0; end; end });
    local win = require('modules.ui.windows.auction');
    local A = require('modules.ui.auction');
    local G = require('modules.ui.ahgame');
    local save = { G.ask, A.route };
    local cb;
    G.ask = function (k, cat, done) cb = done; end
    A.route = function () return 'game'; end
    win.lists[3] = nil;
    win.loadCategory(3, true);
    cb({ items = { { id = 16535, single = 1, stack = 0 } }, total = 1 }, 'closed');
    eq(win.lists[3].err, nil, 'items came: no error');
    eq(#win.lists[3].items, 1);
    win.loadCategory(3, true);
    cb(nil, 'closed');
    eq(win.lists[3].err, 'closed', 'nothing came: the error');
    eq(#win.lists[3].items, 1, 'the rows kept');
    G.ask, A.route = save[1], save[2];
    win.lists[3] = nil;
end);

test("Auction House bids: one at a time, the result per item; retail's late purchase and the held gil", function ()
    local A = require('modules.ui.auction');
    local save = { A.counterIn, A.now, A.zone, A.gil, A.stackOf, A.itemName };
    local clock, gil = 1000, 50000;
    A.counterIn = function () return true; end
    A.zone = function () return 252; end   -- Norg: one there
    A.now = function () return clock; end
    A.gil = function () return gil; end
    A.stackOf = function () return 12; end
    A.itemName = function (id) return id == 4096 and 'Fire Crystal' or 'Fire Cluster'; end
    A.bidding, A.bidLock, A.bidResult, A.lastBid, A.bidResults = nil, nil, nil, nil, {};
    local function answer(result)
        local b = { 0x4C, 0x1E, 0, 0, 0x0E, 0, result };
        for i = #b + 1, 0x3C do b[i] = 0; end
        local s = string.char(unpack(b));
        return { id = 0x04C, data = s };
    end
    -- 1. one at a time: no second packet while one waits (a spam click, Enter)
    local n0 = #sent;
    eq(A.bid(4096, 20000, true), true, 'sent');
    eq(A.bidBusy(), true, 'locked');
    local ok2, why2 = A.bid(4096, 20000, true);
    eq(ok2, false, 'a second click'); eq(why2, nil, 'nothing said');
    eq(#sent - n0, 1, 'one bid packet');
    -- retail: the gil held at once; the first answer not a purchase; the purchase's answer a moment later
    gil = 30000;
    eq(A.bidHeld(), 20000, 'gil held for the bid');
    local e1 = answer(0xC5); A.packet_in(e1);
    eq(e1.blocked, true, 'ours');
    eq(A.bidBusy(), true, 'a no waits for a late "bought"');
    clock = clock + 0.3;
    local e2 = answer(1); A.packet_in(e2);
    eq(e2.blocked, true);
    eq(A.bidBusy(), false, 'answered');
    local r = A.bidFor(4096, true);
    eq(r and r.text, 'Bought 12 Fire Crystal for 20,000 gil.'); eq(r and r.ok, true);
    eq(A.bidFor(4104, false), nil, 'another item: no line');
    eq(A.bidFor(4096, false), nil, 'the same item singly: no line');
    -- 2. only a no, gil back: not accepted (the old line replaced)
    clock = clock + 1;
    eq(A.bid(4104, 13000, false), true);
    gil = 17000;
    A.bidTick();   -- (a frame: the held gil seen)
    A.packet_in(answer(0xC5));
    gil = 30000;   -- given back
    A.bidTick();
    eq(A.bidBusy(), false, 'gil back: the no settled');
    eq(A.bidFor(4104, false).text, A.BID_NO);
    eq(A.bidFor(4096, true), nil, 'the purchase line went with its item');
    -- 3. a no, but the gil stays down: it bought
    clock = clock + 1;
    eq(A.bid(4096, 5000, true), true);
    gil = 25000;
    A.packet_in(answer(0xC5));
    clock = clock + A.BID_SETTLE;
    eq(A.bidBusy(), false);
    eq(A.bidFor(4096, true).text, 'Bought 12 Fire Crystal for 5,000 gil.', 'gil kept: bought');
    -- 4. a "bought" after the no had settled (late, the next bid not yet sent): caught
    clock = clock + 1;
    eq(A.bid(4104, 9000, false), true);
    A.packet_in(answer(0xC5));
    clock = clock + A.BID_SETTLE;
    A.bidTick();
    eq(A.bidFor(4104, false).ok, false);
    clock = clock + 2;
    local late = answer(1); A.packet_in(late);
    eq(late.blocked, true, 'late: ours');
    eq(A.bidFor(4104, false).text, 'Bought Fire Cluster for 9,000 gil.');
    -- 5. no answer at all: said, and locked a moment longer
    clock = clock + 40;
    eq(A.bid(4096, 100, true), true);
    clock = clock + A.BID_WAIT;
    eq(A.bidBusy(), true, 'locked a moment longer');
    eq(A.bidFor(4096, true).text, A.BID_NONE);
    clock = clock + A.BID_HOLD;
    eq(A.bidBusy(), false, 'then free');
    -- 6. Inventory full: said at once
    eq(A.bid(4096, 100, true), true);
    A.packet_in(answer(0xE5));
    eq(A.bidBusy(), false); eq(A.bidFor(4096, true).text, A.BID_FULL);
    -- the item's results newest first: the latest always on top
    local list = A.bidsFor(4096, true, 3);
    eq(#list, 3, 'three kept');
    eq(list[1].text, A.BID_FULL, 'newest on top');
    eq(list[2].text, A.BID_NONE);
    eq(list[3].text, 'Bought 12 Fire Crystal for 5,000 gil.', 'oldest below');
    eq(#A.bidsFor(4104, false, 3), 2, 'another item: its own');
    A.counterIn, A.now, A.zone, A.gil, A.stackOf, A.itemName = unpack(save);
    A.bidding, A.bidLock, A.bidResult, A.lastBid = nil, nil, nil, nil;
end);

test("the live game's lists: the hidden auction menus are XIHQ's, not a game menu (cursor, the chat line's keys)", function ()
    local G = require('modules.ui.ahgame');
    local gs = package.loaded['lib.gamestate'];
    if type(gs) ~= 'table' or not gs.rawMenu then   -- (the real one: its patterns not found here)
        package.loaded['lib.gamestate'] = nil;
        local had = rawget(_G, 'ashita');
        rawset(_G, 'ashita', had or { memory = {} });
        local mem = ashita.memory;
        local find0 = mem.find;
        mem.find = function () return 0; end
        local okL, mod = pcall(require, 'lib.gamestate');
        mem.find = find0;
        rawset(_G, 'ashita', had);
        if not okL then error('gamestate: ' .. tostring(mod)); end
        gs = mod;
    end
    local save = { gs.rawMenu, G.active, G.left };
    local focus = 'auchisto';
    gs.rawMenu = function () return focus; end
    G.active, G.left = true, false;
    eq(gs.menu(), '', 'held: no game menu'); eq(gs.noMenu(), true); eq(gs.openPiece(nil, false), nil, 'Esc: XIHQ\'s');
    focus = 'iteminfo';
    eq(gs.menu(), '', 'its item info too');
    focus = 'inventor';
    eq(gs.menu(), 'inventor', 'another game menu: the game\'s');
    focus = 'auc1';
    G.left = true;   -- given back (Game's menu)
    eq(gs.menu(), 'auc1', 'given back: the game\'s');
    G.left, G.active = false, false;
    eq(gs.menu(), 'auc1', 'not XIHQ\'s: the game\'s');
    gs.rawMenu, G.active, G.left = save[1], save[2], save[3];
end);

test("the live game's lists: the hidden auction menus on no layer too (no draw hook needed), each back as it closes", function ()
    local G, m = client();
    G.active, G.left, G.goal, G.closing, G.wait, G.covered = false, false, nil, nil, 0, nil;
    m.open = {};
    local a1 = m.show('auc1');
    local a2 = m.show('auc2');
    local other = m.show('inventor');
    m.w8(a1 + 0x60, 2); m.w8(a2 + 0x60, 3); m.w8(other + 0x60, 4);
    G.opened();
    m.run(1);
    eq(m.bytes[a1 + 0x60], 0xFF, 'auc1 not drawn'); eq(m.bytes[a2 + 0x60], 0xFF, 'auc2 not drawn');
    eq(m.bytes[other + 0x60], 4, 'another menu: untouched');
    G.close();   -- XIHQ's window closed: still not drawn until each closes (the tick: want = not given back)
    G.coverInfo(not G.left);
    eq(m.bytes[a1 + 0x60], 0xFF, 'closing: still hidden');
    m.w8(a2 + 0x6E, 1);   -- auc2 closing: drawn, so its close can finish
    G.coverInfo(true);
    eq(m.bytes[a2 + 0x60], 3, 'closing: its own layer'); eq(m.bytes[a1 + 0x60], 0xFF);
    G.coverInfo(false);   -- XIHQ unloaded
    eq(m.bytes[a1 + 0x60], 2, 'unloaded: its own layer'); eq(G.covered, nil);
    G.active, G.left, G.closing = false, false, nil;
end);

test("the live game's own menu from anywhere (item data unreadable): shown as it is, its check put back as it closes", function ()
    local G, m = client();
    G.active, G.left, G.goal, G.closing, G.wait, G.remote = false, false, nil, nil, 0, nil;
    m.open = {};
    local save = { G.mayOpen, G.find, G.inject };
    local here, injected = true, 0;
    local STAY = 0x8000;
    m.w8(STAY + 9, 0x75);
    G.mayOpen = function () return here; end
    G.find = function () return STAY; end
    G.inject = function () injected = injected + 1; end
    eq(G.openGame(), true);
    eq(injected, 1, "the counter's open answer, to the game only"); eq(m.bytes[STAY + 9], 0xEB, 'stays open away from a counter');
    eq(G.openGame(), true); eq(injected, 1, 'once');
    m.run(2);
    eq(m.bytes[STAY + 9], 0xEB, 'waiting for it');
    m.show('auc1');   -- the game's menu, shown: not XIHQ's
    m.run(20);
    eq(G.active, false, 'not taken'); eq(G.hidden(), nil, 'nothing hidden'); eq(m.bytes[STAY + 9], 0xEB, 'open: kept');
    eq(G.openGame(), true); eq(injected, 1, 'up already: nothing more');
    m.close('auc1');
    m.run(1);
    eq(m.bytes[STAY + 9], 0x75, 'closed: the check back'); eq(G.remote, nil);
    -- never shown: given up
    G.openGame();
    m.run(G.TIMEOUT + 2);
    eq(m.bytes[STAY + 9], 0x75); eq(G.remote, nil);
    here = false;
    local ok, why = G.openGame();
    eq(ok, false); eq(why, 'zone'); eq(injected, 2, 'no auction house here: nothing');
    G.mayOpen, G.find, G.inject = save[1], save[2], save[3];
end);

test('Auction House window: your sales asked once per opening, not again by the close button', function ()
    package.loaded['imgui'] = package.loaded['imgui'] or setmetatable({}, { __index = function () return function () return 0; end; end });
    local win = require('modules.ui.windows.auction');
    win.V.asked = true;
    pcall(win.def.onClose);
    eq(win.V.asked, true, 'closing: not reset (the body still draws in the frame its X is clicked)');
    win.def.onOpen();
    eq(win.V.asked, false, 'opening: asked again');
end);

test('the live game\'s lists: keys kept from the hidden menus while XIHQ browses; Esc is XIHQ\'s', function ()
    local G = require('modules.ui.ahgame');
    G.active, G.left, G.closing = true, false, nil;
    local p = {}; for k = 0, 255 do p[k] = 0x80; end
    G.keyState(p);
    eq(p[0x1C], 0, 'Enter'); eq(p[0xC8], 0, 'Up'); eq(p[0x01], 0x80, "Esc: XIHQ's Esc decides (once per press, kept from the game while held)");
    eq(p[0x11], 0x80, 'W: untouched');
    local e = { key = 0x1C, blocked = false };
    eq(G.keyData(e), true); eq(e.blocked, true);
    e = { key = 0x01, blocked = false };
    eq(G.keyData(e), false, 'Esc goes on to XIHQ (closes its window)'); eq(e.blocked, false);
    G.active = false;
end);

test('the live game\'s window: a category asked once per pick, never again by itself', function ()
    package.loaded['imgui'] = package.loaded['imgui'] or setmetatable({}, { __index = function () return function () return 0; end; end });
    local okW, win = pcall(require, 'modules.ui.windows.auction');
    if not okW then error('window: ' .. tostring(win)); end
    local A = require('modules.ui.auction');
    local G = require('modules.ui.ahgame');
    local asks, cb = 0, nil;
    local save = { G.ask, A.now };
    local clock = 0;
    A.now = function () return clock; end
    G.ask = function (kind, arg, done) asks = asks + 1; cb = done; end
    on(nil);
    win.lists = {};
    win.loadCategory(3);
    eq(asks, 1);
    cb({ items = { { id = 1 } }, total = 1 }, nil);
    clock = 1000;
    win.loadCategory(3);
    eq(asks, 1, 'not again after a while (the live game)');
    win.loadCategory(3, true);
    eq(asks, 2, 'picked again: once more');
    cb(nil, 'canceled');
    eq(#win.lists[3].items, 1, 'canceled: as it was');
    win.loadCategory(3, true);
    cb(nil, 'counter');
    eq(#win.lists[3].items, 1, 'an error keeps what was seen'); eq(win.errText('counter'), 'Talk to an Auction Counter to browse.');
    G.ask, A.now = save[1], save[2];
    win.lists, win.hist = {}, {};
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
