-- Tests for right-click as the "act on it" click: doors and anything else XIHQ's picking misses go to the
-- game's own pick (a left click posted for it, then Enter), gathering points get their tool traded, and with
-- mouselook off a right press is a click only when let go without moving. The game is a stand-in.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

-- ---------------------------------------------------------------- stand-ins
_G.T = function (t) return t; end
string.fmt = string.format;
package.loaded['common'] = true;
setmetatable(_G, { __index = function (_, k) if type(k) == 'string' and k:match('^ImGui') then return 1; end end });
package.loaded['imgui'] = setmetatable({
    GetIO = function () return { DisplaySize = { x = 1920, y = 1080 }, WantCaptureMouse = false }; end,
    CalcTextSize = function (t) return #tostring(t) * 7, 16; end,
}, { __index = function () return function () return false; end; end });

local NAMES = { [1] = 'Tester', [5] = 'Goblin', [7] = 'Perley', [8] = '_6t2', [9] = 'Mining Point', [10] = 'Logging Point' };
local SPAWN = { [1] = 0x01, [5] = 0x10 };
local current, sent, packets = 0, {}, {};
local bag = { [1] = { Id = 4112, Count = 3, Flags = 0 }, [2] = { Id = 605, Count = 2, Flags = 0 } };
local entity = setmetatable({
    GetName = function (_, i) return NAMES[i]; end,
    GetSpawnFlags = function (_, i) return SPAWN[i] or 0x02; end,
    GetServerId = function (_, i) return 0x01000000 + i; end,
    GetHPPercent = function () return 100; end,
    GetStatus = function () return 0; end,
}, { __index = function () return function () return 0; end; end });
local memory = {
    GetEntity = function () return entity; end,
    GetTarget = function ()
        return { GetTargetIndex = function () return current; end, GetIsSubTargetActive = function () return 0; end,
            SetTarget = function (_, i) current = i; end };
    end,
    GetParty = function ()
        return setmetatable({ GetMemberTargetIndex = function (_, k) return k == 0 and 1 or 0; end,
            GetMemberIsActive = function (_, k) return k == 0 and 1 or 0; end,
            GetMemberName = function (_, k) return k == 0 and 'Tester' or ''; end },
            { __index = function () return function () return 0; end; end });
    end,
    GetInventory = function ()
        return { GetContainerCountMax = function (_, b) return b == 0 and 30 or 0; end,
            GetContainerItem = function (_, b, i) return (b == 0 and bag[i]) or { Id = 0 }; end };
    end,
};
_G.AshitaCore = {
    GetMemoryManager = function () return memory; end,
    GetResourceManager = function () return { GetItemById = function (_, id) return { Name = { 'Item ' .. id } }; end }; end,
    GetChatManager = function () return { QueueCommand = function (_, _, cmd) sent[#sent + 1] = cmd; end }; end,
    GetPacketManager = function ()
        return { AddOutgoingPacket = function (_, id, data) packets[#packets + 1] = { id = id, data = data }; end };
    end,
};
_G.ashita = { memory = { find = function () return 0; end }, fs = { exists = function () return false; end } };

local targeting = require('modules.targeting.init');
local interact  = require('modules.ui.interact');
local realShiftHeld = interact.shiftHeld;   -- (it reads the real keyboard: Shift up unless a test holds it)
interact.shiftHeld = function () return false; end
local realNear  = targeting.near;
local realAt    = targeting.at;
local posted = {};
local clock = 0;
targeting.sys = { post = function (msg, wp, x, y) posted[#posted + 1] = { msg, wp, x, y }; end, now = function () return clock; end };
local taps = {};
interact.keys = { tap = function (k) taps[#taps + 1] = k; end };

local function wait(sec)
    local t0 = os.clock(); while os.clock() - t0 < sec do end
    interact.tick();
end

-- ---------------------------------------------------------------- tests

test('right-click something XIHQ has no box for: the game picks it, then its talk action', function ()
    targeting.at = function () return nil; end
    targeting.near = function () return 7; end   -- something there for the game's pick (not a door)
    current, posted, taps = 7, {}, {};
    eq(interact.onRightClick(300, 200), true, 'taken');
    eq(#posted, 2, 'a left click for the game');
    eq(posted[1][1], 0x201, 'down'); eq(posted[2][1], 0x202, 'up');
    eq(posted[1][3], 300, 'at the click'); eq(posted[1][4], 200);
    -- the game's click lands: it targets the door
    packets = {};
    current = 8;
    interact.tick();
    wait(0.1);
    eq(current, 8, 'the door stays the target');
    eq(packets[1] and packets[1].id, 0x1A, 'the game\'s talk action on it (opens the door), no Enter');
    eq(#taps, 0, 'no key');
end);

test('right-click empty ground, or the targeted door again: nothing more from XIHQ', function ()
    targeting.at = function () return nil; end
    targeting.near = function () return 8; end   -- something there for the game's pick
    current, posted, taps = 8, {}, {};
    interact.WATCH = 0.05;
    eq(interact.onRightClick(10, 10), true, 'the game gets its click');
    wait(0.1); wait(0.1);
    eq(#taps, 0, 'no Enter: the game acted on its target itself, or there was nothing');
    -- a target change after the watch is over isn't the click's
    current = 7;
    wait(0.1);
    eq(#taps, 0, 'too late');
    interact.WATCH = 0.4;
end);

test('the game picks an enemy XIHQ missed: attack', function ()
    targeting.at = function () return nil; end
    targeting.near = function () return 7; end   -- something there for the game's pick
    current, sent = 0, {};
    interact.onRightClick(50, 50);
    current = 5;
    interact.tick();
    wait(0.1);
    eq(sent[#sent], '/attack <t>', 'attacks');
end);

test('right-click on nothing near: no click for the game (it would open its command menu)', function ()
    targeting.at = function () return nil; end
    targeting.near = function () return nil; end
    current, posted, taps = 7, {}, {};
    eq(interact.onRightClick(5, 5), false, 'not taken');
    eq(#posted, 0, 'nothing posted');
    interact.tick();
    eq(#taps, 0);
end);

test("near: an entity's loose box around the point, drawn or not; hidden ones and far ones don't count", function ()
    local cam = { view = { _11 = 1, _12 = 0, _13 = 0, _21 = 0, _22 = 1, _23 = 0, _31 = 0, _32 = 0, _33 = 1, _41 = 0, _42 = 0, _43 = 0 },
        proj = { _11 = 10, _12 = 0, _14 = 0, _21 = 0, _22 = -10, _24 = 0, _31 = 0, _32 = 0, _34 = 1, _41 = 0, _42 = 0, _44 = 0 },
        vx = 0, vy = 0, vw = 1000, vh = 1000, kx = 1, ky = 1 };
    local realCam, realGet = targeting.camera, rawget(entity, 'GetRenderFlags0');
    local pos = { [8] = { 0, 10 }, [7] = { 0, 50 } };   -- the door in front; Perley 50 yalms off
    local flags = { [8] = 0x40400200, [7] = 0x40400200, [5] = 0x40404000 };   -- 5: hidden
    targeting.camera = function () return cam; end
    rawset(entity, 'GetRenderFlags0', function (_, i) return flags[i] or 0; end);
    rawset(entity, 'GetLocalPositionX', function (_, i) return pos[i] and pos[i][1] or 0; end);
    rawset(entity, 'GetLocalPositionY', function (_, i) return pos[i] and pos[i][2] or (i == 5 and 10 or 0); end);
    eq(realNear(500, 450), 8, 'the door');
    eq(realNear(500 + 1200, 450), nil, 'far to the side: nothing');
    flags[8] = 0;
    eq(realNear(500, 450), nil, 'not there (no render flags)');
    targeting.camera = realCam;
    rawset(entity, 'GetRenderFlags0', realGet);
    rawset(entity, 'GetLocalPositionX', nil); rawset(entity, 'GetLocalPositionY', nil);
end);

test('the posted click passes XIHQ by, once; stale ones expire', function ()
    posted = {};
    targeting.gameClick(40, 60);
    eq(targeting.passing({ message = 0x201, x = 40, y = 60 }), true, 'down passes');
    eq(targeting.passing({ message = 0x201, x = 40, y = 60 }), false, 'only once');
    eq(targeting.passing({ message = 0x202, x = 41, y = 60 }), false, 'not another point');
    clock = clock + 5;
    eq(targeting.passing({ message = 0x202, x = 40, y = 60 }), false, 'expired');
    eq(targeting.passing({ message = 0x202, x = 40, y = 60 }), false, 'and gone');
end);

test('gathering points: right-click trades the tool; without one it talks', function ()
    targeting.at = function () return 9; end
    current, packets, taps = 0, {}, {};
    local trade = require('modules.ui.trade');
    trade.clear();
    trade.offer[1] = { index = 1, id = 4112, count = 1, max = 3 };   -- the Trade window's own offer
    eq(interact.onRightClick(1, 1), true, 'taken');
    eq(current, 9, 'targeted');
    wait(0.1);
    eq(#packets, 1, 'a trade'); eq(packets[1].id, 0x36);
    local d = packets[1].data;
    eq(d[0x08 + 1], 1, 'one'); eq(d[0x30 + 1], 2, 'the Pickaxe (Inventory place 2)');
    eq(d[0x3A + 1], 9, 'to the point');
    eq(#trade.offer, 1, 'the Trade window keeps its offer'); eq(trade.offer[1].id, 4112);
    eq(#taps, 0, 'no talk');
    -- a Logging Point with no Hatchet: talk (the game says which tool)
    targeting.at = function () return 10; end
    packets = {};
    interact.onRightClick(1, 1);
    wait(0.1);
    eq(#packets, 1, 'no trade'); eq(packets[1].id, 0x1A, 'talks (the game\'s action)');
    trade.clear();
end);

test('mouselook off: a right click acts on release; a right drag is nobody\'s (no drag-to-spin)', function ()
    targeting.enabled = true;
    local clicks = {};
    local real = interact.onRightClick;
    interact.onRightClick = function (x, y) clicks[#clicks + 1] = { x, y }; return true; end
    posted = {};
    local e = { message = 0x204, x = 100, y = 100 };
    targeting.mouse(e, true);
    eq(e.blocked, true, 'the press waits');
    eq(#clicks, 0, 'nothing yet');
    e = { message = 0x200, x = 102, y = 101 };
    targeting.mouse(e, true);
    e = { message = 0x205, x = 102, y = 101 };
    targeting.mouse(e, true);
    eq(e.blocked, true, 'the release kept from the game');
    eq(#clicks, 1, 'a click'); eq(clicks[1][1], 100, 'where it was pressed');
    -- a drag: nothing reaches the game (its drag-to-spin is off with XIHQ on), press or release
    e = { message = 0x204, x = 100, y = 100 };
    targeting.mouse(e, true);
    targeting.mouse({ message = 0x200, x = 120, y = 100 }, true);
    targeting.mouse({ message = 0x200, x = 140, y = 100 }, true);
    eq(#posted, 0, 'no press given to the game');
    e = { message = 0x205, x = 140, y = 100 };
    targeting.mouse(e, true);
    eq(e.blocked, true, 'its release kept too');
    eq(#clicks, 1, 'not a click');
    -- a double click's second press is a press: kept, and a click
    e = { message = 0x206, x = 100, y = 100 };
    targeting.mouse(e, true);
    eq(e.blocked, true, 'the double click\'s press kept from the game');
    e = { message = 0x205, x = 100, y = 100 };
    targeting.mouse(e, true);
    eq(e.blocked, true, 'its release kept'); eq(#clicks, 2, 'a click');
    -- held long without moving: not a click
    e = { message = 0x204, x = 100, y = 100 };
    targeting.mouse(e, true);
    clock = clock + 1;
    targeting.mouse({ message = 0x205, x = 100, y = 100 }, true);
    eq(#clicks, 2, 'held: not a click');
    -- over a window: left alone
    e = { message = 0x204, x = 100, y = 100 };
    targeting.mouse(e, false);
    eq(e.blocked, nil, 'ImGui\'s');
    e = { message = 0x205, x = 100, y = 100 };
    targeting.mouse(e, false);
    eq(e.blocked, nil, 'ImGui\'s release');
    interact.onRightClick = real;
end);

-- ---------------------------------------------------------------- the hover cursor

test('hover: the cursor kind is what a right-click would do', function ()
    NAMES[11], NAMES[12], NAMES[13], NAMES[14] = '???', 'Home Point #1', '   ', 'Auction Counter';
    SPAWN[2] = 0x01;
    NAMES[2] = 'Stranger';
    eq(interact.hoverKind(5), 'attack', 'an enemy');
    eq(interact.hoverKind(7), 'talk', 'an NPC');
    eq(interact.hoverKind(8), 'interact', 'a door (_xyz)');
    eq(interact.hoverKind(13), nil, 'a blank-named thing: nothing (scenery, no target)');
    eq(interact.hoverKind(11), 'interact', '???');
    eq(interact.hoverKind(12), 'interact', 'a Home Point');
    eq(interact.hoverKind(14), 'interact', 'the Auction Counter');
    eq(interact.hoverKind(9), 'mining', 'a Mining Point');
    eq(interact.hoverKind(10), 'logging', 'a Logging Point');
    eq(interact.hoverKind(1), nil, 'yourself');
    eq(interact.hoverKind(2), 'examine', "a player: XIV's lens (a right-click: their menu)");
    eq(interact.hoverKind(nil), nil, 'nobody');
    eq(targeting.doorLike('_6t2'), true); eq(targeting.doorLike('Perley'), false); eq(targeting.doorLike(''), false);
    eq(targeting.doorLike('   '), false, 'blanks: no door');
end);

test('hover: doors get a door-sized box that gives way to anyone in it', function ()
    local cam = { view = { _11 = 1, _12 = 0, _13 = 0, _21 = 0, _22 = 1, _23 = 0, _31 = 0, _32 = 0, _33 = 1, _41 = 0, _42 = 0, _43 = 0 },
        proj = { _11 = 10, _12 = 0, _14 = 0, _21 = 0, _22 = -10, _24 = 0, _31 = 0, _32 = 0, _34 = 1, _41 = 0, _42 = 0, _44 = 0 },
        vx = 0, vy = 0, vw = 1000, vh = 1000, kx = 1, ky = 1 };
    local list = { { index = 8, x = 0, y = 10, z = 0, h = targeting.DOOR_H, door = true },
        { index = 7, x = 0, y = 10, z = 0, h = 2 } };
    local boxes = targeting.boxes(cam, list);
    eq(boxes[1].unseen, true, 'the door gives way');
    eq(boxes[1].r - boxes[1].l > boxes[2].r - boxes[2].l, true, 'wider than a person');
    eq(targeting.choose(boxes, 500, 490), 7, 'the NPC standing in the door');
    eq(targeting.choose({ boxes[1] }, 500, 490), 8, 'the door alone');
end);

test('hover cursor: Windows\' hidden once over an NPC, drawn by XIHQ, given back after', function ()
    local cursor = require('modules.ui.cursor');
    local calmWas = cursor.CALM; cursor.CALM = 0;   -- (owner changes at once: held changes have their own test)
    local imgui = package.loaded['imgui'];
    local io = { DisplaySize = { x = 1920, y = 1080 }, WantCaptureMouse = false };
    local mx, my = 400, 300;
    local drawn = {};
    local dl = setmetatable({}, { __index = function (_, k) return function () drawn[#drawn + 1] = k; end; end });
    rawset(imgui, 'GetIO', function () return io; end);
    rawset(imgui, 'GetMousePos', function () return mx, my; end);
    rawset(imgui, 'GetForegroundDrawList', function () return dl; end);
    local count, busy, now = 0, nil, 0;
    cursor.sys = {
        showing = function () return count >= 0; end,
        show = function (on) count = count + (on and 1 or -1); return count; end,
        now = function () return now; end,
        busy = function () return busy; end,
        cursorsFile = function () return 'Z:\\nowhere\\cursors.lua'; end,
    };
    local realPeople, realAt = targeting.people, targeting.at;
    local under = 7;
    targeting.people = function () return {}; end
    targeting.at = function (_, _, _, quiet) eq(quiet, true, 'no debug dump each frame'); return under; end
    interact.enabled = true;
    cursor.frame({ enabled = true, game_cursor = true });
    eq(cursor.kind, 'talk', 'talk over the NPC');
    eq(count, -1, 'Windows\' hidden');
    eq(#drawn > 0, true, 'XIHQ draws its own');
    cursor.frame({ enabled = true, game_cursor = true });
    eq(count, -1, 'hidden once only');
    -- a look starts: the camera hides it further and XIHQ lets go of its step
    count = count - 1; busy = 'looking';
    drawn = {};
    cursor.frame({ enabled = true, game_cursor = true });
    eq(count, -1, 'XIHQ\'s step given back'); eq(#drawn, 0, 'nothing drawn while looking');
    count = 0; busy = nil;   -- the look ends: the camera shows it
    mx = 401;
    cursor.frame({ enabled = true, game_cursor = true });
    eq(count, -1, 'hidden again, still over the NPC');
    -- off the NPC: back to Windows'
    under = nil; mx = 600;
    cursor.frame({ enabled = true, game_cursor = true });
    eq(cursor.kind, nil); eq(count, 0, 'shown');
    -- over an enemy: a sword
    under = 5; mx = 610;
    cursor.frame({ enabled = true, game_cursor = true });
    eq(cursor.kind, 'attack');
    -- over a XIHQ window: Windows'
    io.WantCaptureMouse = true;
    cursor.frame({ enabled = true, game_cursor = true });
    eq(count, 0, 'a window: shown'); eq(cursor.kind, nil);
    io.WantCaptureMouse = false;
    -- the game hid the cursor itself: left hidden, nothing drawn, nothing to give back
    count = -1; drawn = {}; mx = 620;
    cursor.frame({ enabled = true, game_cursor = true });
    eq(#drawn, 0, 'nothing drawn over the game\'s hiding'); eq(count, -1);
    count = 0;
    -- turned off (classic mode, or ui.hover_cursor = false): Windows' at once
    cursor.frame({ enabled = true, game_cursor = true });
    eq(count, -1);
    interact.enabled = false;
    cursor.frame({ enabled = true, game_cursor = true });
    eq(count, 0, 'off: shown'); eq(cursor.kind, nil);
    interact.enabled = true;
    cursor.frame({ enabled = true, game_cursor = true, hover_cursor = false });
    eq(count, 0, 'hover_cursor off');
    -- unload gives it back
    mx = 630;
    cursor.frame({ enabled = true, game_cursor = true });
    eq(count, -1);
    cursor.unload();
    eq(count, 0, 'unload: shown');
    targeting.people, targeting.at = realPeople, realAt;
    cursor.CALM = calmWas;
end);

test('hover cursor: every kind draws; FFXIV\'s imported cursors are used when there', function ()
    local cursor = require('modules.ui.cursor');
    local calls = 0;
    local dl = setmetatable({}, { __index = function () return function () calls = calls + 1; end; end });
    for _, kind in ipairs({ 'talk', 'interact', 'attack', 'examine', 'mining', 'logging', 'harvesting' }) do
        calls = 0;
        eq(cursor.drawCursor(dl, kind, 10, 10, 1), 'drawn', kind);
        eq(calls > 5, true, kind .. ' marks');
    end
    local path = os.tmpname();
    local f = io.open(path, 'w');
    f:write("return { talk = { file = 'talk.png', w = 32, h = 32, hot = { 2, 3 } } }");
    f:close();
    local gfx = require('modules.ui.gfx');
    local realFile = gfx.file;
    gfx.file = function (p) return p:find('talk.png', 1, true) and { ptr = 7 } or false; end
    cursor.sys.cursorsFile = function () return path; end
    cursor.reload();
    local img;
    dl = setmetatable({ AddImage = function (_, ptr, p0) img = { ptr, p0[1], p0[2] }; end },
        { __index = function () return function () end; end });
    -- (no box: the art is taken as 66/128 of the picture, 16.5 of 32; drawn for an arrow 16.5 tall: at 1:1)
    eq(cursor.drawCursor(dl, 'talk', 100, 100, 16.5), 'imported');
    eq(img[1], 7, 'the imported texture'); eq(img[2], 98, 'hotspot x'); eq(img[3], 97, 'hotspot y');
    eq(cursor.drawCursor(dl, 'attack', 100, 100, 16.5), 'drawn', 'not imported: drawn');
    -- the import's own: 128 px pictures, the art 66 of them: for an arrow 33 tall, drawn at half; gathering
    -- points get its interact cursor
    f = io.open(path, 'w');
    f:write("-- Written by xihq-xivimport" .. string.char(10) .. "return { talk = { file = 'talk.png', hot = { 64, 48 }, w = 128, h = 128, scale = 2 },"
        .. " interact = { file = 'interact.png', hot = { 64, 48 }, w = 128, h = 128, scale = 2 } }");
    f:close();
    gfx.file = function (p) return { ptr = p:find('interact', 1, true) and 9 or 7 }; end
    cursor.reload();
    local box;
    dl = setmetatable({ AddImage = function (_, ptr, p0, p1) box = { ptr, p0[1], p0[2], p1[1] - p0[1] }; end },
        { __index = function () return function () end; end });
    eq(cursor.drawCursor(dl, 'talk', 100, 100, 33), 'imported');
    eq(box[2], 68, 'hotspot x / 2'); eq(box[3], 76, 'hotspot y / 2'); eq(box[4], 64, 'drawn at half size');
    eq(cursor.drawCursor(dl, 'mining', 100, 100, 33), 'imported', 'no mining cursor in XIV');
    eq(box[1], 9, 'its interact cursor');
    eq(cursor.drawCursor(dl, 'talk', 100, 100, 49.5), 'imported'); eq(box[4], 96, 'for a taller arrow');
    gfx.file = realFile;
    cursor.reload();
    os.remove(path);
end);

test("hover cursor: frames on another thread than the window's: shown and hidden from its mouse messages", function ()
    local tick = 100;
    local cursor = require('modules.ui.cursor');
    local imgui = package.loaded['imgui'];
    local io = { DisplaySize = { x = 1920, y = 1080 }, WantCaptureMouse = false };
    rawset(imgui, 'GetIO', function () return io; end);
    rawset(imgui, 'GetMousePos', function () return 700, 300; end);
    rawset(imgui, 'GetForegroundDrawList', function () return setmetatable({}, { __index = function () return function () end; end }); end);
    local count = 0;
    cursor.sys = {
        showing = function () return count >= 0; end,
        show = function (on) count = count + (on and 1 or -1); return count; end,
        now = function () tick = tick + 1; return tick; end,
        busy = function () return nil; end,
        windowThread = function () return false; end,
        cursorsFile = function () return 'Z:/nowhere/cursors.lua'; end,
    };
    cursor.onWindowThread = nil;
    local realPeople, realAt = targeting.people, targeting.at;
    targeting.people = function () return {}; end
    targeting.at = function () return 7; end
    interact.enabled = true;
    cursor.frame({ enabled = true, game_cursor = true });
    eq(cursor.onWindowThread, false, 'found out');
    eq(count, 0, 'not from the frame');
    cursor.mouse();
    eq(count, -1, 'hidden from the mouse event');
    targeting.at = function () return nil; end
    cursor.frame({ enabled = true, game_cursor = true });
    eq(count, -1, 'still hidden until a message');
    cursor.mouse();
    eq(count, 0, 'shown from the mouse event');
    -- unload: at once
    targeting.at = function () return 7; end
    cursor.frame({ enabled = true, game_cursor = true }); cursor.mouse();
    eq(count, -1);
    cursor.unload();
    eq(count, 0, 'unload shows it at once');
    cursor.onWindowThread = nil;
    targeting.people, targeting.at = realPeople, realAt;
end);

-- A tester on a stock client: "I don't seem to have a visible mouse at all." XIHQ's own arrow by default.
test("XIHQ's own arrow by default: over the world, over its windows' arrow, drawn even where the game hid Windows'", function ()
    local cursor = require('modules.ui.cursor');
    local calmWas = cursor.CALM; cursor.CALM = 0;   -- (owner changes at once: held changes have their own test)
    local imgui = package.loaded['imgui'];
    local io = { DisplaySize = { x = 1920, y = 1080 }, WantCaptureMouse = false };
    local mx, my = 400, 300;
    local drawn, imguiCursor = {}, 0;
    local dl = setmetatable({}, { __index = function (_, k) return function () drawn[#drawn + 1] = k; end; end });
    rawset(imgui, 'GetIO', function () return io; end);
    rawset(imgui, 'GetMousePos', function () return mx, my; end);
    rawset(imgui, 'GetForegroundDrawList', function () return dl; end);
    rawset(imgui, 'GetMouseCursor', function () return imguiCursor; end);
    local count, busy = 0, nil;
    cursor.sys = {
        showing = function () return count >= 0; end,
        show = function (on) count = count + (on and 1 or -1); return count; end,
        now = function () return 0; end,
        busy = function () return busy; end,
        windowThread = function () return true; end,
        cursorsFile = function () return 'Z:\\nowhere\\cursors.lua'; end,
    };
    cursor.onWindowThread = true;
    local realPeople, realAt = targeting.people, targeting.at;
    targeting.people = function () return {}; end
    targeting.at = function () return nil; end
    interact.enabled = true;
    local S = { enabled = true };
    cursor.frame(S);
    eq(cursor.kind, nil, 'nothing under it');
    eq(count, -1, "Windows' hidden");
    eq(#drawn > 0, true, "XIHQ's arrow drawn");
    -- the hotspot: the arrow's tip on the mouse
    local tip;
    dl = setmetatable({ AddTriangleFilled = function (_, a) tip = tip or a; end },
        { __index = function () return function () end; end });
    eq(cursor.drawCursor(dl, 'arrow', 400, 300, 25), 'drawn');
    eq(tip[1] < 400 and tip[2] < 300 and tip[1] > 398 and tip[2] > 297, true, 'its dark edge just up-left of the point');
    -- over a XIHQ window asking for the arrow: XIHQ's; asking for another shape: Windows'
    dl = setmetatable({}, { __index = function (_, k) return function () drawn[#drawn + 1] = k; end; end });
    io.WantCaptureMouse = true; drawn = {};
    cursor.frame(S);
    eq(count, -1, 'still hidden over a window'); eq(#drawn > 0, true, 'the arrow over a window');
    imguiCursor = 1; drawn = {};
    cursor.frame(S);
    eq(count, 0, "a text box's cursor: Windows'"); eq(#drawn, 0);
    io.WantCaptureMouse, imguiCursor = false, 0;
    -- the game hid Windows' itself (a stock client): XIHQ's drawn all the same
    cursor.frame(S); count = count - 1; drawn = {};
    cursor.frame(S);
    eq(#drawn > 0, true, 'drawn over the game hiding it');
    count = count + 1;
    -- a look, an event, a game menu: the game's
    busy = 'looking'; drawn = {};
    cursor.frame(S);
    eq(count, 0, 'given back while looking'); eq(#drawn, 0);
    busy = nil;
    -- the game's own cursor (ui.game_cursor, for cursor mods): Windows' over the world
    cursor.frame({ enabled = true, game_cursor = true });
    eq(count, 0, "the game's cursor: Windows' shown");
    -- classic mode
    cursor.frame(S); eq(count, -1);
    cursor.frame({ enabled = false });
    eq(count, 0, "classic: the game's");
    -- sized with the HUD
    local theme = require('modules.ui.theme');
    local was = theme.s;
    theme.s = 2;
    eq(cursor.size({ enabled = true }), cursor.BASE_H * 2, 'twice at a 200% HUD');
    eq(cursor.size({ enabled = true, cursor_size = 150 }), cursor.BASE_H * 3, 'and the size setting');
    theme.s = was;
    cursor.unload();
    rawset(imgui, 'GetMouseCursor', nil);
    targeting.people, targeting.at = realPeople, realAt;
    cursor.CALM = calmWas;
end);

test('right-click an NPC, a door, an enemy: each acts (talk / open: the target and Enter; attack: /attack)', function ()
    -- an NPC XIHQ sees: targeted, then the game's talk action (packet 0x01A, category 0): no key
    current, posted, taps, sent, packets = 0, {}, {}, {}, {};
    targeting.at = function () return 7; end
    eq(interact.onRightClick(400, 300), true, 'NPC: taken');
    eq(current, 7, 'NPC targeted');
    wait(0.1);
    eq(#packets, 1, 'NPC: one action'); eq(packets[1].id, 0x1A, 'the action packet');
    local d = packets[1].data;
    eq(d[1], 0x1A, 'id'); eq(d[2], 0x0E, 'size: 7 units (28 bytes)'); eq(#d, 28);
    eq(d[5] + d[6] * 256 + d[7] * 65536 + d[8] * 16777216, 0x01000007, 'its server id');
    eq(d[9] + d[10] * 256, 7, 'its index'); eq(d[11] + d[12] * 256, 0, 'category 0: talk');
    eq(#taps, 0, 'no Enter (it could open the command menu)');
    eq(#posted, 0, 'no click for the game');
    -- a door XIHQ doesn't see: the game's pick, then the same action on what it picked
    current, posted, taps, packets = 0, {}, {}, {};
    targeting.at = function () return nil; end
    targeting.near = function () return 8; end
    eq(interact.onRightClick(300, 200), true, 'door: taken');
    current = 8; interact.tick(); wait(0.1);
    eq(#packets, 1, 'door: the talk action'); eq(packets[1].data[9], 8, 'on the door');
    eq(#taps, 0, 'door: no Enter');
    -- no packet manager: Enter, as before (an NPC's Enter talks; it opens no menu)
    current, taps = 0, {};
    local realPm = AshitaCore.GetPacketManager;
    AshitaCore.GetPacketManager = function () return nil; end
    targeting.at = function () return 7; end
    interact.onRightClick(400, 300);
    wait(0.1);
    AshitaCore.GetPacketManager = realPm;
    eq(taps[1], 0x1C, 'fallback: Enter');
    -- an enemy: attack, no key
    current, taps, sent = 0, {}, {};
    targeting.at = function () return 5; end
    eq(interact.onRightClick(200, 200), true, 'enemy: taken');
    wait(0.1);
    eq(sent[#sent], '/attack <t>', 'enemy: /attack');
    eq(#taps, 0, 'no Enter for an enemy');
end);

test('a left click only targets: on the target it does nothing, a double click neither; a right click acts', function ()
    targeting.enabled = true;
    targeting.near = realNear;
    local function nothing(what)
        eq(#packets, 0, what .. ': no action packet'); eq(#posted, 0, what .. ': nothing posted to the game');
        eq(#sent, 0, what .. ': no command'); eq(#taps, 0, what .. ': no key');
    end
    -- someone else: targeted, and nothing more
    current, posted, taps, sent, packets = 7, {}, {}, {}, {};
    targeting.at = function () return 5; end
    local e = { message = 0x201, x = 400, y = 300 };
    targeting.mouse(e, true);
    eq(e.blocked, true, 'the press kept'); eq(current, 5, 'targeted');
    e = { message = 0x202, x = 400, y = 300 };
    targeting.mouse(e, true);
    eq(e.blocked, true, 'its release kept');
    wait(0.1); nothing('a click on someone new');
    -- the target again (an NPC): kept from the game, which would take it as confirm (talk)
    current = 7;
    targeting.at = function () return 7; end
    e = { message = 0x201, x = 400, y = 300 };
    targeting.mouse(e, true);
    eq(e.blocked, true, 'a click on the target: kept'); eq(current, 7, 'still the target');
    e = { message = 0x202, x = 400, y = 300 };
    targeting.mouse(e, true);
    eq(e.blocked, true, 'its release kept');
    wait(0.1); nothing('a click on the target');
    -- a double click on it (mouselook off): the same
    e = { message = 0x203, x = 400, y = 300 };
    targeting.mouse(e, true);
    eq(e.blocked, true, 'a double click: kept');
    targeting.mouse({ message = 0x202, x = 400, y = 300 }, true);
    wait(0.1); nothing('a double click on the target');
    -- mouselook on: the double click is taken before the camera, the same way
    e = { message = 0x203, x = 400, y = 300 };
    eq(targeting.doubleClick(e, true), true, 'mouselook: the double click taken');
    eq(e.blocked, true, 'and kept from the game'); eq(current, 7, 'target unchanged');
    wait(0.1); nothing('a double click with mouselook');
    eq(targeting.doubleClick({ message = 0x201, x = 1, y = 1 }, true), false, 'a single press is the camera\'s');
    eq(targeting.doubleClick({ message = 0x203, x = 1, y = 1 }, false), false, 'over a window: ImGui\'s');
    -- an enemy you have: the same (no attack from a left click)
    current = 5;
    targeting.at = function () return 5; end
    e = { message = 0x201, x = 200, y = 200 };
    targeting.mouse(e, true);
    targeting.mouse({ message = 0x202, x = 200, y = 200 }, true);
    eq(e.blocked, true, 'the enemy you have: kept');
    wait(0.1); nothing('a click on the enemy you have');
    -- nobody under it: kept as well (the game's pick could land on the target, or open its command menu)
    targeting.at = function () return nil; end
    e = { message = 0x201, x = 10, y = 10 };
    targeting.mouse(e, true);
    eq(e.blocked, true, 'a click on nobody: kept');
    targeting.mouse({ message = 0x202, x = 10, y = 10 }, true);
    wait(0.1); nothing('a click on nobody');
    -- XIHQ off: the click is the game's
    targeting.enabled = false;
    targeting.at = function () return 7; end
    e = { message = 0x201, x = 400, y = 300 };
    targeting.mouse(e, false);
    eq(e.blocked, nil, 'off: the game\'s');
    targeting.mouse({ message = 0x202, x = 400, y = 300 }, false);
    targeting.enabled = true;
    -- a right click on the target still acts
    current, packets = 7, {};
    eq(interact.onRightClick(400, 300), true, 'right-click on the target: taken');
    wait(0.1);
    eq(#packets, 1, 'right-click: the talk action'); eq(packets[1].data[9], 7, 'on the target');
end);

test("hover cursor size: Windows' arrow as it shows, in the game's pixels; hotspots exact at every size", function ()
    local cursor = require('modules.ui.cursor');
    local imgui = package.loaded['imgui'];
    local realSys, realIO = cursor.sys, rawget(imgui, 'GetIO');
    local dio = { DisplaySize = { x = 3840, y = 2160 } };
    rawset(imgui, 'GetIO', function () return dio; end);
    local arrowNow, win = { w = 12, h = 19, size = 32, system = true, handle = '1' }, { w = 3840, h = 2160, dpi = 96 };
    cursor.sys = setmetatable({ arrow = function () return arrowNow; end, window = function () return win; end },
        { __index = realSys });
    -- 4K drawn in a 4K window at 100%: the arrow is 19 px, and so are the hover cursors
    eq(cursor.arrowHeight(), 19, '4K in 4K');
    -- XIHQ's cursors are sized with the HUD, not from Windows' arrow (a cursor mod's, or none on a stock client)
    local theme = require('modules.ui.theme');
    local wasS = theme.s;
    theme.s = 1;
    eq(cursor.size({}), cursor.BASE_H, 'Auto: the HUD at 100%');
    eq(cursor.size({ cursor_size = 0 }), cursor.BASE_H, '0 is Auto');
    eq(cursor.size({ cursor_size = 150 }), cursor.BASE_H * 1.5, '150% of it');
    theme.s = wasS;
    -- 4K drawn in a window half that: Windows stretches it down, so the arrow is twice as many of its pixels
    win = { w = 1920, h = 1080, dpi = 96 };
    eq(cursor.arrowHeight(), 38, 'drawn at twice the window');
    -- a bigger Windows pointer: bigger cursors
    win = { w = 3840, h = 2160, dpi = 96 }; arrowNow = { w = 24, h = 38, size = 64, system = true, handle = '2' };
    eq(cursor.arrowHeight(), 38, 'pointer size 64');
    -- not measurable: Windows' standard 19
    cursor.sys = setmetatable({ arrow = function () error('no'); end, window = function () return nil; end },
        { __index = realSys });
    eq(cursor.arrowHeight(), 19, 'fallback');
    -- XIV's arrow art: the import's box when it has one; one scale for every kind (XIV's sizes to each other)
    local path = os.tmpname();
    local f = io.open(path, 'w');
    f:write("return { arrow = { file = 'arrow.png', hot = { 64, 48 }, w = 128, h = 128, box = { 59, 41, 109, 121 } },"
        .. " attack = { file = 'attack.png', hot = { 64, 48 }, w = 128, h = 128 } }");
    f:close();
    local gfx = require('modules.ui.gfx');
    local realFile = gfx.file;
    gfx.file = function () return { ptr = 5 }; end
    cursor.sys = setmetatable({ cursorsFile = function () return path; end, now = function () return 1000; end },
        { __index = realSys });
    cursor.reload();
    local box;
    local dl = setmetatable({ AddImage = function (_, _, p0, p1) box = { p0[1], p0[2], p1[1] - p0[1], p1[2] - p0[2] }; end },
        { __index = function () return function () end; end });
    for _, h in ipairs({ 19, 38, 57 }) do
        eq(cursor.drawCursor(dl, 'attack', 500, 300, h), 'imported', 'attack at ' .. h);
        local k = h / 80;   -- the arrow art is 80 px of the picture (121 - 41)
        eq(math.abs(box[3] - 128 * k) < 1e-9, true, 'width at ' .. h);
        -- the hotspot lands on the point: picture x 64, y 48 at the scale
        eq(math.abs(box[1] + 64 * k - 500) < 1e-9 and math.abs(box[2] + 48 * k - 300) < 1e-9, true, 'hotspot at ' .. h);
    end
    gfx.file = realFile;
    os.remove(path);
    cursor.reload();
    cursor.sys = realSys;
    rawset(imgui, 'GetIO', realIO);
end);

-- The user: players can turn XIHQ's special cursors off and have the plain XI one.
test("Game's cursor on, Hover cursors off: nothing of XIHQ's drawn, over an NPC or anywhere; /xihq cursor hover", function ()
    local cursor = require('modules.ui.cursor');
    local calmWas = cursor.CALM; cursor.CALM = 0;   -- (owner changes at once: held changes have their own test)
    local imgui = package.loaded['imgui'];
    local io = { DisplaySize = { x = 1920, y = 1080 }, WantCaptureMouse = false };
    local drawn = {};
    local dl = setmetatable({}, { __index = function (_, k) return function () drawn[#drawn + 1] = k; end; end });
    rawset(imgui, 'GetIO', function () return io; end);
    local mx = 450;
    rawset(imgui, 'GetMousePos', function () mx = mx + 1; return mx, 333; end);   -- moved each frame: picked afresh
    rawset(imgui, 'GetForegroundDrawList', function () return dl; end);
    rawset(imgui, 'GetMouseCursor', function () return 0; end);
    local count = 0;
    local realSys = cursor.sys;
    cursor.sys = {
        showing = function () return count >= 0; end,
        show = function (on) count = count + (on and 1 or -1); return count; end,
        now = function () return 0; end,
        busy = function () return nil; end,
        windowThread = function () return true; end,
        cursorsFile = function () return 'Z:/nowhere/cursors.lua'; end,
    };
    cursor.onWindowThread = true;
    local realPeople, realAt = targeting.people, targeting.at;
    targeting.people = function () return {}; end
    targeting.at = function () return 7; end   -- an NPC under the mouse
    interact.enabled = true;
    local u = { enabled = true, game_cursor = true };
    cursor.frame(u);
    eq(cursor.kind, 'talk', 'hover cursors on: the talk cursor'); eq(count, -1);
    -- /xihq cursor hover off
    eq(cursor.hoverSetting(u, 'off'), true); eq(u.hover_cursor, false);
    drawn = {};
    cursor.frame(u);
    eq(count, 0, "the game's own"); eq(#drawn, 0, 'nothing drawn over the NPC'); eq(cursor.kind, nil);
    targeting.at = function () return nil; end
    cursor.frame(u);
    eq(count, 0); eq(#drawn, 0, 'nor over the world');
    io.WantCaptureMouse = true;
    cursor.frame(u);
    eq(count, 0); eq(#drawn, 0, 'nor over a XIHQ window');
    io.WantCaptureMouse = false;
    -- Hover cursors off alone: XIHQ's arrow, no talk cursor
    u.game_cursor = nil; targeting.at = function () return 7; end
    cursor.frame(u);
    eq(cursor.kind, nil, 'no hover cursor'); eq(count, -1, "XIHQ's arrow"); eq(#drawn > 0, true);
    -- the status line and the command
    local line = cursor.describe(u)[1];
    eq(line:find('Hover cursors: off', 1, true) ~= nil, true, line);
    eq(cursor.hoverSetting(u, 'on'), true); eq(u.hover_cursor, true);
    eq(cursor.describe(u)[1]:find('Hover cursors: on', 1, true) ~= nil, true);
    eq(cursor.hoverSetting(u, nil), false, 'alone: nothing changed');
    local bad, usage = cursor.hoverSetting(u, 'maybe');
    eq(bad, nil); eq(usage, 'Use /xihq cursor hover <on|off>.');
    cursor.unload();
    eq(count, 0);
    rawset(imgui, 'GetMouseCursor', nil);
    cursor.sys = realSys;
    targeting.people, targeting.at = realPeople, realAt;
    cursor.CALM = calmWas;
end);

test('click to target self: off, a click on you lands on whoever is behind you; on, on you', function ()
    local realCam, realBoxes, realMe, realSelf = targeting.camera, targeting.boxes, targeting.myIndex, targeting.selfClick;
    targeting.at = realAt;
    targeting.camera = function () return {}; end
    targeting.myIndex = function () return 1; end
    -- you (1) in front, an NPC (7) behind you, both under the point
    targeting.boxes = function () return {
        { index = 1, l = 0, r = 100, t = 0, b = 100, depth = 5 },
        { index = 7, l = 0, r = 100, t = 0, b = 100, depth = 9 } }; end
    targeting.selfClick = function () return false; end
    eq(targeting.at(50, 50, {}), 7, 'off: the NPC behind you');
    targeting.boxes = function () return { { index = 1, l = 0, r = 100, t = 0, b = 100, depth = 5 } }; end
    eq(targeting.at(50, 50, {}, true), nil, 'off, nobody behind: nobody');
    targeting.selfClick = function () return true; end
    eq(targeting.at(50, 50, {}), 1, 'on: you');
    -- the hover cursor asks the same way
    targeting.selfClick = function () return false; end
    local cursor = require('modules.ui.cursor');
    local _, idx = cursor.under(50, 50);
    eq(idx, nil, 'no hover cursor over yourself');
    targeting.camera, targeting.boxes, targeting.myIndex, targeting.selfClick = realCam, realBoxes, realMe, realSelf;
end);

test("hover cursor size: XIV's 64 px pictures below their arrow's height, the 128 px ones above; hotspots exact", function ()
    local cursor = require('modules.ui.cursor');
    local realSys = cursor.sys;
    local path = os.tmpname();
    local f = io.open(path, 'w');
    f:write("return { arrow = { file = 'arrow.png', hot = { 64, 48 }, w = 128, h = 128, size = 128, box = { 63, 45, 99, 111 },"
        .. " small = { file = 'arrow_64.png', hot = { 32, 24 }, w = 64, h = 64, size = 64, box = { 31, 21, 49, 54 } } },"
        .. " attack = { file = 'attack.png', hot = { 64, 48 }, w = 128, h = 128, size = 128,"
        .. " small = { file = 'attack_64.png', hot = { 32, 24 }, w = 64, h = 64, size = 64 } },"
        .. " talk = { file = 'talk.png', hot = { 64, 48 }, w = 128, h = 128, size = 128 } }");
    f:close();
    local gfx = require('modules.ui.gfx');
    local realFile = gfx.file;
    gfx.file = function (p) return { ptr = p:find('_64', 1, true) and 64 or 128 }; end
    cursor.sys = setmetatable({ cursorsFile = function () return path; end, now = function () return 2000; end },
        { __index = realSys });
    cursor.reload();
    local got;
    local dl = setmetatable({ AddImage = function (_, ptr, p0, p1) got = { ptr, p0[1], p0[2], p1[1] - p0[1] }; end },
        { __index = function () return function () end; end });
    -- Windows' arrow 19 tall: the 64 px set (its arrow 33 solid), scaled down
    eq(cursor.pickSize(19), 64, 'small set for 19');
    cursor.drawCursor(dl, 'attack', 500, 300, 19);
    local k = 19 / 33;
    eq(got[1], 64, 'the 64 px picture');
    eq(math.abs(got[4] - 64 * k) < 1e-9, true, 'its width');
    eq(math.abs(got[2] + 32 * k - 500) < 1e-9 and math.abs(got[3] + 24 * k - 300) < 1e-9, true, 'hotspot on the point');
    -- 50 tall: more than the small arrow, so the 128 px set (its arrow 66), scaled down
    eq(cursor.pickSize(50), 128, 'big set for 50');
    cursor.drawCursor(dl, 'attack', 500, 300, 50);
    k = 50 / 66;
    eq(got[1], 128, 'the 128 px picture');
    eq(math.abs(got[2] + 64 * k - 500) < 1e-9 and math.abs(got[3] + 48 * k - 300) < 1e-9, true, 'hotspot on the point (128)');
    -- taller than both: the biggest, scaled up
    eq(cursor.pickSize(90), 128, 'the biggest for 90');
    -- a kind with no small picture: its 128 one, at the 128 set's scale
    cursor.drawCursor(dl, 'talk', 500, 300, 19);
    k = 19 / 66;
    eq(got[1], 128, 'talk: only 128');
    eq(math.abs(got[4] - 128 * k) < 1e-9, true, 'talk: at the same size as the arrow would be');
    gfx.file = realFile;
    os.remove(path);
    cursor.reload();
    cursor.sys = realSys;
end);

test("a door its box misses (a Mog House's double door): left click targets it, right click opens it, the cursor shows", function ()
    targeting.enabled = true;
    targeting.at = function () return nil; end
    targeting.near = function () return 8; end   -- '_6t2': door-like, loosely there
    -- left click: targeted, kept from the game
    current, posted, taps, packets, sent = 0, {}, {}, {}, {};
    eq(targeting.onClick(300, 200), true, 'left click: taken');
    eq(current, 8, 'the door targeted'); eq(#posted, 0, 'no click for the game');
    eq(targeting.clickedNobody, false, 'not nobody');
    -- again, on the target: kept, nothing more (acting is the right-click's)
    eq(targeting.onClick(300, 200), true, 'again: kept'); eq(#packets, 0, 'no action');
    -- right click: the talk action on it, no game click
    current, packets = 0, {};
    eq(interact.onRightClick(300, 200), true, 'right click: taken');
    wait(0.1);
    eq(current, 8, 'targeted'); eq(#posted, 0, 'no click for the game');
    eq(#packets, 1, 'one action'); eq(packets[1].data[9], 8, 'on the door'); eq(packets[1].data[11], 0, 'talk');
    -- the hover cursor: the hand there
    local cursor = require('modules.ui.cursor');
    local kind, idx = cursor.under(300, 200);
    eq(idx, 8, 'hover: the door'); eq(kind, 'interact', 'the hand');
    -- a loose box round an NPC isn't taken: only doors
    targeting.near = function () return 7; end
    current = 0;
    eq(targeting.onClick(300, 200), false, 'not a door: nobody');
    eq(current, 0, 'not targeted');
    targeting.near = realNear;
end);

test("pointing hand: a row asks for it; in an event (ImGui's cursor drawn) XIV's takes its place, given back after", function ()
    local cursor = require('modules.ui.cursor');
    local imgui = package.loaded['imgui'];
    local realSys, realIO, realPos, realDL = cursor.sys, rawget(imgui, 'GetIO'), rawget(imgui, 'GetMousePos'),
        rawget(imgui, 'GetForegroundDrawList');
    local realWanted = cursor.imguiCursorWanted;
    local io = { DisplaySize = { x = 1920, y = 1080 }, MouseDrawCursor = true, WantCaptureMouse = true };
    rawset(imgui, 'GetIO', function () return io; end);
    rawset(imgui, 'GetMousePos', function () return 400, 300; end);
    local images = 0;
    local dl = setmetatable({ AddImage = function () images = images + 1; end }, { __index = function () return function () end; end });
    rawset(imgui, 'GetForegroundDrawList', function () return dl; end);
    local path = os.tmpname();
    local f = _G.io.open(path, 'w');   -- (io here is ImGui's)
    f:write("return { link = { file = 'link.png', hot = { 64, 48 }, w = 128, h = 128 } }");
    f:close();
    local gfx = require('modules.ui.gfx');
    local realFile = gfx.file;
    gfx.file = function () return { ptr = 3 }; end
    cursor.sys = setmetatable({ cursorsFile = function () return path; end, now = function () return 3000; end,
        front = function () return true; end, showing = function () return false; end,
        show = function () return -1; end, busy = function () return 'event'; end },
        { __index = realSys });
    cursor.reload();
    cursor.imguiCursorWanted = function () return true; end   -- the choice box wants ImGui's drawn
    -- a row of the choice box asks for the hand
    cursor.point('link');
    cursor.frame({ enabled = true, game_cursor = true });
    eq(images, 1, "XIV's hand drawn");
    eq(io.MouseDrawCursor, false, "ImGui's left out this frame");
    -- the mouse leaves the row: ImGui's cursor back
    cursor.frame({ enabled = true, game_cursor = true });
    eq(io.MouseDrawCursor, true, "ImGui's back");
    eq(images, 1, 'no hand');
    -- hover_cursor off: ImGui's stays
    cursor.point('link');
    cursor.frame({ enabled = true, game_cursor = true, hover_cursor = false });
    eq(io.MouseDrawCursor, true, 'off: ImGui\'s stays'); eq(images, 1);
    gfx.file = realFile;
    os.remove(path);
    cursor.reload();
    cursor.sys, cursor.imguiCursorWanted = realSys, realWanted;
    rawset(imgui, 'GetIO', realIO); rawset(imgui, 'GetMousePos', realPos); rawset(imgui, 'GetForegroundDrawList', realDL);
end);

test("over XIHQ's windows a cursor always shows, where the game hid Windows' (the live game: HUD Layout's menu had none)", function ()
    local cursor = require('modules.ui.cursor');
    local calmWas = cursor.CALM; cursor.CALM = 0;   -- (owner changes at once: held changes have their own test)
    local ui = require('modules.ui.init');
    local imgui = package.loaded['imgui'];
    local realSys, realIO, realPos, realDL, realMC = cursor.sys, rawget(imgui, 'GetIO'), rawget(imgui, 'GetMousePos'),
        rawget(imgui, 'GetForegroundDrawList'), rawget(imgui, 'GetMouseCursor');
    local realHeld = ui.buttonHeld;
    local io = { DisplaySize = { x = 1920, y = 1080 }, MouseDrawCursor = false, WantCaptureMouse = true };
    local shape = 0;   -- ImGui's arrow
    rawset(imgui, 'GetIO', function () return io; end);
    rawset(imgui, 'GetMousePos', function () return 400, 300; end);
    rawset(imgui, 'GetMouseCursor', function () return shape; end);
    local drawn = {};
    local dl = setmetatable({ AddImage = function (_, tex) drawn[#drawn + 1] = tex; end },
        { __index = function () return function () end; end });
    rawset(imgui, 'GetForegroundDrawList', function () return dl; end);
    local path = os.tmpname();
    local f = _G.io.open(path, 'w');
    f:write("return { arrow = { file = 'arrow.png', hot = { 0, 0 }, w = 64, h = 64 }, "
        .. "link = { file = 'link.png', hot = { 20, 4 }, w = 64, h = 64 }, text = { file = 'text.png', hot = { 32, 32 }, w = 64, h = 64 } }");
    f:close();
    local gfx = require('modules.ui.gfx');
    local realFile = gfx.file;
    gfx.file = function (file) return { ptr = file:match('(%a+)%.png$') }; end
    local showing, busy, clock = false, nil, 3000;   -- the game hid Windows' cursor (its count below 0)
    cursor.sys = setmetatable({ cursorsFile = function () return path; end, now = function () return clock; end,
        front = function () return true; end, showing = function () return showing; end,
        shapeless = function () return false; end, windowThread = function () return true; end,
        show = function () return -1; end, busy = function () return busy; end, setArrow = function () end },
        { __index = realSys });
    ui.buttonHeld = function () return false; end
    cursor.onWindowThread = nil;
    cursor.reload();
    local S = { enabled = true };
    local ok, err = pcall(function ()
        -- a menu's row asks for the hand: drawn, though the game had already hidden Windows'
        cursor.point('link');
        cursor.frame(S);
        eq(drawn[#drawn], 'link', "a menu row: XIV's hand drawn");
        -- off the rows, on the menu: the arrow
        cursor.frame(S);
        eq(drawn[#drawn], 'arrow', 'the menu: the arrow');
        -- a text box: ImGui's text cursor is Windows', hidden by the game: XIV's text cursor drawn
        local n = #drawn;
        shape = 1;   -- ImGuiMouseCursor_TextInput
        cursor.frame(S);
        eq(#drawn, n + 1, 'a text box: one drawn'); eq(drawn[#drawn], 'text', "XIV's text cursor");
        -- with Windows' shown, it is Windows'
        showing = true;
        cursor.frame(S);
        eq(#drawn, n + 1, "Windows' shown: none drawn");
        -- a game menu up, or a button held (a drag), over a XIHQ window with Windows' hidden: drawn all the same
        showing, shape, clock = false, 0, clock + 1;   -- (hidden a while)
        for _, why in ipairs({ 'game menu', 'event', 'button held' }) do
            busy = why;
            cursor.frame(S);
            eq(#drawn, n + 2, why .. ': drawn'); eq(drawn[#drawn], 'arrow', why .. ': the arrow');
            n = n + 1;
        end
        -- not over XIHQ's windows: the game's then
        io.WantCaptureMouse = false;
        cursor.frame(S);
        eq(#drawn, n + 1, 'over the world in a game menu: none');
        -- looking: none
        io.WantCaptureMouse, busy = true, 'looking';
        cursor.frame(S);
        eq(#drawn, n + 1, 'looking: none');
    end);
    gfx.file = realFile;
    os.remove(path);
    cursor.reload();
    cursor.sys, ui.buttonHeld, cursor.onWindowThread = realSys, realHeld, nil;
    cursor.want, cursor.hid = false, false;
    rawset(imgui, 'GetIO', realIO); rawset(imgui, 'GetMousePos', realPos); rawset(imgui, 'GetForegroundDrawList', realDL);
    rawset(imgui, 'GetMouseCursor', realMC);
    if not ok then error(err, 0); end
    cursor.CALM = calmWas;
end);

-- The live game, first load (the welcome up, no XIV import yet): "my mouse cursor looked a little weird? Like it was
-- maybe oscillating between two mice displays".
test('one cursor, steadily: the game showing Windows\' again and again, a state read on and off, the import arriving', function ()
    local cursor = require('modules.ui.cursor');
    local ui = require('modules.ui.init');
    local choice = require('modules.ui.windows.talk').choice;
    local imgui = package.loaded['imgui'];
    local realSys, realIO, realPos, realDL, realMC = cursor.sys, rawget(imgui, 'GetIO'), rawget(imgui, 'GetMousePos'),
        rawget(imgui, 'GetForegroundDrawList'), rawget(imgui, 'GetMouseCursor');
    local realHeld, realDraw, realRaw, realNow = ui.buttonHeld, cursor.drawCursor, choice.rawCursorShown, choice.now;
    local io = { DisplaySize = { x = 1920, y = 1080 }, MouseDrawCursor = false, WantCaptureMouse = true };
    rawset(imgui, 'GetIO', function () return io; end);
    rawset(imgui, 'GetMousePos', function () return 700, 400; end);
    rawset(imgui, 'GetMouseCursor', function () return 0; end);
    rawset(imgui, 'GetForegroundDrawList', function ()
        return setmetatable({}, { __index = function () return function () end; end }); end);
    local drawn = 0;
    cursor.drawCursor = function (_, kind) drawn = drawn + 1; return kind; end
    local clock, count, busy, gameShows = 100, 0, nil, false;
    local path = os.tmpname();
    cursor.sys = setmetatable({
        cursorsFile = function () return path; end, now = function () return clock; end,
        front = function () return true; end, windowThread = function () return true; end,
        showing = function () return count >= 0; end, shapeless = function () return false; end,
        show = function (on) count = count + (on and 1 or -1); return count; end,
        busy = function () return busy; end, setArrow = function () end },
        { __index = realSys });
    ui.buttonHeld = function () return false; end
    cursor.normalize();
    cursor.onWindowThread, cursor.wasFront = true, true;
    cursor.reload();
    local S = { enabled = true };
    -- one frame (60 a second): what showed then, XIHQ's (drawn) and Windows' (count >= 0)
    local function frame()
        clock = clock + 1 / 60;
        if gameShows then count = math.max(count, 0); end   -- the game shows Windows' cursor again
        drawn = 0;
        cursor.frame(S);
        local mine, os_ = drawn > 0, count >= 0;
        return (mine and 1 or 0) + (os_ and 2 or 0), mine, os_;
    end
    -- flips of what showed over n frames, the last one's state, and frames with both
    local function run(n, each)
        local flips, last, both = 0, nil, 0;
        for i = 1, n do
            if each then each(i); end
            local st, mine, os_ = frame();
            if last and st ~= last then flips = flips + 1; end
            if mine and os_ then both = both + 1; end
            last = st;
        end
        return flips, last, both;
    end
    local ok, err = pcall(function ()
        -- settled: XIHQ's arrow over its window, Windows' hidden
        local flips, last, both = run(30);
        eq(flips, 0, 'steady'); eq(last, 1, "XIHQ's, Windows' hidden"); eq(both, 0);
        -- the game shows Windows' cursor again every other frame while XIHQ hides it: XIHQ soon gives way to it
        gameShows = false;
        run(10, function (i) gameShows = i % 2 == 0; end);
        eq(cursor.yielding(), true, "XIHQ gives way to the game's");
        flips, last, both = run(60, function (i) gameShows = i % 2 == 0; end);
        eq(flips, 0, "then steady: the game's alone"); eq(last, 2, "Windows' shown, nothing of XIHQ's"); eq(both, 0, 'never both');
        -- after a while XIHQ tries again; the game no longer shows it: XIHQ's again, steadily
        gameShows = false;
        clock = clock + cursor.YIELD;
        flips, last, both = run(30);
        eq(last, 1, "XIHQ's again"); eq(flips <= 1, true, 'one change'); eq(both, 0);
        -- a state read on and off each frame (a game menu): one change at most, never taking turns
        flips, last, both = run(60, function (i) busy = (i % 2 == 0) and 'game menu' or nil; end);
        eq(flips <= 1, true, 'no turns taken (' .. flips .. ' changes)'); eq(both, 0, 'never both');
        busy = nil;
        run(60);
        -- XIV's cursors imported meanwhile: still one drawn a frame
        local f = _G.io.open(path, 'w');
        f:write("return { arrow = { file = 'arrow.png', hot = { 0, 0 }, w = 64, h = 64 } }");
        f:close();
        cursor.reload();
        flips, last, both = run(30);
        eq(flips, 0, 'the import: steady'); eq(last, 1, "XIHQ's (now XIV's arrow)");
        -- ImGui's cursor (a window open, the game hid Windows'): Windows' read shown and hidden in turns doesn't
        -- turn it on and off
        local raw = false;
        choice.rawCursorShown = function () return raw; end
        local t = 0;
        choice.now = function () return t; end
        local changes, lastV = 0, nil;
        for i = 1, 60 do
            t = t + 1 / 60;
            raw = i % 2 == 0;
            local v = choice.cursorShown();
            if lastV ~= nil and v ~= lastV then changes = changes + 1; end
            lastV = v;
        end
        eq(changes <= 1, true, "Windows' read shown, hidden, shown: steady (" .. changes .. ')');
        raw = true;
        for _ = 1, 30 do t = t + 1 / 60; choice.cursorShown(); end
        eq(choice.cursorShown(), true, 'shown for good: taken');
    end);
    os.remove(path);
    cursor.reload();
    cursor.drawCursor, ui.buttonHeld = realDraw, realHeld;
    choice.rawCursorShown, choice.now = realRaw, realNow;
    cursor.sys = realSys;
    cursor.normalize();
    cursor.onWindowThread = nil;
    rawset(imgui, 'GetIO', realIO); rawset(imgui, 'GetMousePos', realPos); rawset(imgui, 'GetForegroundDrawList', realDL);
    rawset(imgui, 'GetMouseCursor', realMC);
    if not ok then error(err, 0); end
end);

-- Petpal: "when I hold LMB/RMB, my mouse cursor changes to a finger (I think the .dat default...) briefly before it
-- disappears for the camera panning"; "its showing that finger even on individual clicks"; on a drag, "XIHQ's stays
-- in one spot, XI .dat drags down a bit, and then eventually hides".
test("clicks and camera drags: one cursor, XIHQ's following the mouse, never the game's, and no giving way to it", function ()
    local cursor = require('modules.ui.cursor');
    local ui = require('modules.ui.init');
    local imgui = package.loaded['imgui'];
    local realSys, realIO, realPos, realDL, realMC = cursor.sys, rawget(imgui, 'GetIO'), rawget(imgui, 'GetMousePos'),
        rawget(imgui, 'GetForegroundDrawList'), rawget(imgui, 'GetMouseCursor');
    local realHeld, realDraw, realCam = ui.buttonHeld, cursor.drawCursor, package.loaded['modules.camera.init'];
    local io = { DisplaySize = { x = 1920, y = 1080 }, MouseDrawCursor = false, WantCaptureMouse = false };
    local imx, imy, mx, my = 700, 400, 700, 400;   -- ImGui's mouse, and Windows' (they part while a press is held back)
    rawset(imgui, 'GetIO', function () return io; end);
    rawset(imgui, 'GetMousePos', function () return imx, imy; end);
    rawset(imgui, 'GetMouseCursor', function () return 0; end);
    rawset(imgui, 'GetForegroundDrawList', function ()
        return setmetatable({}, { __index = function () return function () end; end }); end);
    local drawn, drawnAt = 0, nil;
    cursor.drawCursor = function (_, kind, x, y) drawn = drawn + 1; drawnAt = { x, y }; return kind; end
    local clock, count, looking, pending, down = 100, 0, false, false, false;
    cursor.sys = setmetatable({
        cursorsFile = function () return 'Z:/nowhere/cursors.lua'; end, now = function () return clock; end,
        front = function () return true; end, windowThread = function () return true; end,
        showing = function () return count >= 0; end, shapeless = function () return false; end,
        show = function (on) count = count + (on and 1 or -1); return count; end,
        mousePos = function () return mx, my; end,
        busy = function () return looking and 'looking' or nil; end, setArrow = function () end },
        { __index = realSys });
    ui.buttonHeld = function () return down; end
    package.loaded['modules.camera.init'] = { pressPending = function () return pending; end,
        lookActive = function () return looking; end, L = {} };
    cursor.normalize();
    cursor.onWindowThread, cursor.wasFront = true, true;
    cursor.reload();
    local S = { enabled = true, hover_cursor = false };
    -- frames at 60 a second; counted: frames left with Windows' (the game's) cursor showing, and XIHQ's drawn
    local game, mine;
    local function run(n, each)
        game, mine = 0, 0;
        for i = 1, n do
            clock = clock + 1 / 60;
            if each then each(i); end
            drawn = 0;
            cursor.frame(S);
            if count >= 0 then game = game + 1; end
            if drawn > 0 then mine = mine + 1; end
        end
    end
    -- the game shows its own cursor on a press and on a release (as it does on Petpal); a mouse message follows
    local function gameShows() count = math.max(count, 0); cursor.mouse(); end
    -- a look ends: the camera brings the count up to 0, or to -1 when the cursor module takes its last step
    local function lookEnds()
        count = cursor.takeLookStep() and math.min(count, -1) or 0;
        eq(count < 0, true, "the look's end: Windows' not shown in between");
    end
    local ok, err = pcall(function ()
        run(120);
        eq(game, 0, "settled: XIHQ's arrow, Windows' hidden"); eq(mine, 120);
        -- clicks, left and right, as fast as one can: 6 in a second, the game showing its cursor at each
        for _ = 1, 6 do
            down, pending = true, true; gameShows();
            eq(count < 0, true, "the game's shown cursor hidden again at its mouse message, not a frame later");
            run(4);
            eq(game, 0, 'a left press: no game cursor'); eq(mine, 4, "XIHQ's stays");
            down, pending = false, false; gameShows();
            run(6);
            eq(game, 0, 'its release: no game cursor'); eq(mine, 6);
        end
        eq(cursor.yielding(), false, "clicks don't make XIHQ give way to the game's cursor");
        for _ = 1, 6 do
            down = true; gameShows();
            run(2);   -- the camera has not had the press yet
            eq(game, 0, 'a right press: no game cursor'); eq(mine, 2);
            looking = true; count = count - 1;   -- its look hides the cursor
            run(4);
            eq(game, 0, 'the right click as a look: hidden');
            down, looking = false, false; lookEnds(); gameShows();   -- let go
            run(4);
            eq(game, 0, "let go: XIHQ's at once"); eq(mine, 4);
        end
        eq(cursor.yielding(), false, "right clicks don't either");
        -- a left drag: until it is a look, XIHQ's follows the mouse (ImGui's position stays at the press)
        run(60);
        down, pending = true, true; gameShows();
        run(10, function (i) mx, my = 700 + i, 400 + 2 * i; end);
        eq(game, 0, 'a drag under way: no game cursor'); eq(mine, 10, "XIHQ's");
        eq(drawnAt[1], 710, "XIHQ's follows the mouse"); eq(drawnAt[2], 420);
        pending, looking = false, true; count = count - 1;   -- a look: the camera hides it
        run(30);
        eq(game, 0, 'turning: hidden'); eq(mine, 0, 'nothing drawn');
        down, looking = false, false; lookEnds(); gameShows();
        mx, my = 700, 400;
        run(1);
        eq(game, 0, "let go: XIHQ's at once"); eq(mine, 1); eq(drawnAt[1], 700, "at ImGui's mouse again");
        -- a button held with no look (over the game's own UI, say): XIHQ's stays
        down = true; gameShows();
        run(60);
        eq(game, 0, "held, no look: XIHQ's"); eq(mine, 60);
        down = false; gameShows();
        run(60);
        eq(game, 0); eq(cursor.yielding(), false, 'no giving way after all that');
        -- and the game showing its own again and again with no button (the 6839729 case): XIHQ still gives way
        clock = clock + 1;
        run(30, function (i) if i % 2 == 0 then count = math.max(count, 0); end end);
        eq(cursor.yielding(), true, "the game's own, no clicks: XIHQ gives way");
    end);
    package.loaded['modules.camera.init'] = realCam;
    cursor.reload();
    cursor.drawCursor, ui.buttonHeld = realDraw, realHeld;
    cursor.sys = realSys;
    cursor.normalize();
    cursor.onWindowThread = nil;
    rawset(imgui, 'GetIO', realIO); rawset(imgui, 'GetMousePos', realPos); rawset(imgui, 'GetForegroundDrawList', realDL);
    rawset(imgui, 'GetMouseCursor', realMC);
    if not ok then error(err, 0); end
end);

-- Retail: after /addon unload xihq, no mouse cursor at all.
test('unload hands every cursor back: with XIHQ\'s owning, mid-look, after a click', function ()
    local cursor = require('modules.ui.cursor');
    local ui = require('modules.ui.init');
    local choice = require('modules.ui.windows.choice');
    local imgui = package.loaded['imgui'];
    local realSys, realIO, realPos, realDL, realMC = cursor.sys, rawget(imgui, 'GetIO'), rawget(imgui, 'GetMousePos'),
        rawget(imgui, 'GetForegroundDrawList'), rawget(imgui, 'GetMouseCursor');
    local realHeld, realDraw, realCam = ui.buttonHeld, cursor.drawCursor, package.loaded['modules.camera.init'];
    local realUiDraws, realChoiceDraws = ui.drawsCursor, choice.drawsCursor;
    local io = { DisplaySize = { x = 1920, y = 1080 }, MouseDrawCursor = false, WantCaptureMouse = false };
    rawset(imgui, 'GetIO', function () return io; end);
    rawset(imgui, 'GetMousePos', function () return 700, 400; end);
    rawset(imgui, 'GetMouseCursor', function () return 0; end);
    rawset(imgui, 'GetForegroundDrawList', function ()
        return setmetatable({}, { __index = function () return function () end; end }); end);
    cursor.drawCursor = function (_, kind) return kind; end
    local clock, count, looking, pending, down = 100, 0, false, false, false;
    cursor.sys = setmetatable({
        cursorsFile = function () return 'Z:/nowhere/cursors.lua'; end, now = function () return clock; end,
        front = function () return true; end, windowThread = function () return true; end,
        showing = function () return count >= 0; end, shapeless = function () return false; end,
        show = function (on) count = count + (on and 1 or -1); return count; end,
        mousePos = function () return 700, 400; end,
        busy = function () return looking and 'looking' or nil; end, setArrow = function () end },
        { __index = realSys });
    ui.buttonHeld = function () return down; end
    package.loaded['modules.camera.init'] = { pressPending = function () return pending; end,
        lookActive = function () return looking; end, L = {} };
    local S = { enabled = true, hover_cursor = false };
    local function run(n) for _ = 1, n do clock = clock + 1 / 60; cursor.frame(S); end end
    local function start()
        cursor.normalize();
        cursor.onWindowThread, cursor.wasFront = true, true;
        cursor.reload();
        count, looking, pending, down = 0, false, false, false;
        run(120);
        eq(count < 0, true, "XIHQ's arrow: Windows' hidden");
    end
    local function handedBack(what)
        eq(count, 0, what .. ": Windows' shown");
        eq(cursor.want, false, what .. ': XIHQ wants none'); eq(cursor.hid, false, what .. ': no step of XIHQ\'s');
        eq(cursor.lookFromXihq, nil, what .. ': no look step pending');
        eq(cursor.takeLookStep(), false, what .. ': a look ending after takes no step');
        eq(io.MouseDrawCursor, false, what .. ": ImGui's off");
        eq(ui.drawsCursor, false, what); eq(choice.drawsCursor, false, what);
    end
    local ok, err = pcall(function ()
        -- XIHQ's owning, ImGui's on as well (a XIHQ window or the choice box had it)
        start();
        io.MouseDrawCursor, ui.drawsCursor, choice.drawsCursor = true, true, true;
        cursor.unload();
        handedBack('owning');
        -- mid-look: the camera's step and XIHQ's; the camera (going first) shows it whole, never leaving a step
        io.MouseDrawCursor, ui.drawsCursor, choice.drawsCursor = false, false, false;
        start();
        down, looking = true, true; count = count - 1;
        run(10);
        eq(cursor.lookFromXihq, true, 'the look began over XIHQ\'s');
        count = 0;   -- camera.unload: shown whole
        cursor.unload();
        handedBack('mid-look');
        -- mid-look, its end taking XIHQ's step just before (a release the same moment)
        start();
        down, looking = true, true; count = count - 1;
        run(10);
        down, looking = false, false;
        count = cursor.takeLookStep() and -1 or 0;
        eq(count, -1, "the look's last step XIHQ's");
        cursor.unload();
        handedBack('a look just ended');
        -- after a click (the game shows its own at the press and release; XIHQ hides it again)
        start();
        down, pending = true, true; count = math.max(count, 0); cursor.mouse();
        run(4);
        down, pending = false, false; count = math.max(count, 0); cursor.mouse();
        run(4);
        eq(count < 0, true, "after the click: XIHQ's");
        cursor.unload();
        handedBack('after a click');
        -- Ashita's command thread (retail's log): given back on the window's thread by the hook, once; never otherwise
        local asked = 0;
        cursor.sys.restoreOnWindowThread = function () asked = asked + 1; return true; end
        start();
        cursor.unload();
        eq(asked, 0, "unload on the window's thread: no hook");
        cursor.sys.windowThread = function () return false; end
        start();
        cursor.unload();
        eq(asked, 1, "off it: given back there");
        cursor.sys.restoreOnWindowThread = function () error('no'); end
        cursor.unload();   -- (a failure there is logged, never thrown)
    end);
    package.loaded['modules.camera.init'] = realCam;
    cursor.drawCursor, ui.buttonHeld = realDraw, realHeld;
    ui.drawsCursor, choice.drawsCursor = realUiDraws, realChoiceDraws;
    cursor.sys = realSys;
    cursor.reload();
    cursor.normalize();
    cursor.onWindowThread = nil;
    rawset(imgui, 'GetIO', realIO); rawset(imgui, 'GetMousePos', realPos); rawset(imgui, 'GetForegroundDrawList', realDL);
    rawset(imgui, 'GetMouseCursor', realMC);
    if not ok then error(err, 0); end
end);

-- The hook that gives Windows' cursor back on the window's thread (lib/cursorback): its x86 code and how it is set.
-- (Run for real in a 32-bit process, 2026-12-09: a count of -3 back to 0, the hook off, its thread ended.)
test('cursorback: one block of x86 code, armed after its hook is set; restore starts its thread with it', function ()
    local cb = require('lib.cursorback');
    local ffi = require('ffi');
    local a = {};
    for i, name in ipairs(cb.USER32) do a[name] = 0x75000000 + i * 0x100; end
    for i, name in ipairs(cb.KERNEL32) do a[name] = 0x76000000 + i * 0x100; end
    local base, thread, hwnd = 0x01230000, 0x1A2B, 0x000C0FFE;
    local block, at = cb.block(base, a, thread, hwnd);
    eq(block:byte(1), 1, 'not armed until its handle is there');
    eq(block:sub(17, 20), '\85\139\236\86', 'the hook procedure at +16');
    eq(at % 16, 0, "the thread's aligned"); eq(at > 16, true);
    eq(block:sub(at + 1, at + 1), '\86', "the thread's at the place given");
    eq(block:sub(-6), '\94\51\192\194\4\0', 'the thread returns 0 (ret 4)');
    eq(#block <= cb.SIZE, true, 'fits');
    local function le(n) return string.char(n % 256, math.floor(n / 256) % 256, math.floor(n / 65536) % 256, math.floor(n / 16777216) % 256); end
    eq(block:find('\104' .. le(thread), 1, true) ~= nil, true, "the window's thread hooked");
    eq(block:find('\104' .. le(hwnd), 1, true) ~= nil, true, 'WM_NULL posted to the window');
    for _, name in ipairs(cb.USER32) do eq(block:find('\184' .. le(a[name]), 1, true) ~= nil, true, name .. ' called'); end
    eq(block:find('\184' .. le(a.Sleep), 1, true) ~= nil, true, 'Sleep called');
    -- restore, the system stood in for
    local realSys = cb.sys;
    local mem = ffi.new('uint8_t[?]', cb.SIZE);
    local started;
    cb.sys = { is32 = function () return true; end, addresses = function () return a; end,
        alloc = function () return mem; end, thread = function () return thread; end,
        start = function (p) started = p; return true; end };
    local ok, err = pcall(function ()
        eq(cb.restore(ffi.cast('void*', hwnd)), true, 'started');
        eq(started ~= nil and tonumber(ffi.cast('uintptr_t', started)) - tonumber(ffi.cast('uintptr_t', mem)) ~= nil, true);
        local off = tonumber(ffi.cast('uintptr_t', started)) - tonumber(ffi.cast('uintptr_t', mem));
        eq(mem[off], 86, "its thread's code where it starts");
        eq(mem[0], 1, 'not armed by Lua: its thread arms it');
        eq(mem[16], 85, 'the hook copied');
        cb.sys.is32 = function () return false; end
        local r, why = cb.restore(ffi.cast('void*', hwnd));
        eq(r, nil); eq(why, 'not 32-bit');
        cb.sys.is32 = function () return true; end
        cb.sys.start = function () return false; end
        r, why = cb.restore(ffi.cast('void*', hwnd));
        eq(why, 'no thread started');
        r, why = cb.restore(nil);
        eq(why, 'no window');
        -- a game call owed to its thread (the edge panning's SetConfig): made first in the hook, __cdecl
        local f = 0x00AB1230;
        local withCall = cb.block(base, a, thread, hwnd, { { f, 143, 1 } });
        eq(withCall:find('\104' .. le(1) .. '\104' .. le(143) .. '\184' .. le(f) .. '\255\208\131\196\8', 1, true) ~= nil,
            true, 'push 1, push 143, call it, add esp 8');
        eq(withCall:find('\104' .. le(1), 1, true) < withCall:find('\184' .. le(a.ShowCursor), 1, true), true,
            "before the cursor's");
        -- not made there (no hook): its fallback here, once; made there: no fallback, nothing left owed
        local fell = 0;
        cb.owe(f, 143, 1, function () fell = fell + 1; end);
        cb.restore(ffi.cast('void*', hwnd));   -- (start still fails)
        eq(fell, 1, 'the fallback');
        eq(#cb.owed, 0, 'nothing left owed');
        cb.sys.start = function (p) started = p; return true; end
        cb.owe(f, 143, 1, function () fell = fell + 1; end);
        eq(cb.restore(ffi.cast('void*', hwnd)), true);
        eq(fell, 1, 'made there: no fallback'); eq(#cb.owed, 0);
        local off = tonumber(ffi.cast('uintptr_t', started)) - tonumber(ffi.cast('uintptr_t', mem));
        eq(mem[off], 86, 'its thread started');
    end);
    cb.owed = {};
    cb.sys = realSys;
    if not ok then error(err, 0); end
end);

-- A tester: "when I try to drag and drop items (e.g. from inventory), the item icon draws over the mouse cursor".
test("XIHQ's cursor is drawn last, over a dragged item's icon and tooltips drawn after its frame", function ()
    local cursor = require('modules.ui.cursor');
    local ui = require('modules.ui.init');
    local imgui = package.loaded['imgui'];
    local realSys, realIO, realPos, realDL, realMC = cursor.sys, rawget(imgui, 'GetIO'), rawget(imgui, 'GetMousePos'),
        rawget(imgui, 'GetForegroundDrawList'), rawget(imgui, 'GetMouseCursor');
    local realHeld = ui.buttonHeld;
    local io = { DisplaySize = { x = 1920, y = 1080 }, MouseDrawCursor = false, WantCaptureMouse = true };
    local calls = {};
    local dl = setmetatable({}, { __index = function (_, k)
        return function (_, ...) calls[#calls + 1] = { k, ... }; end;
    end });
    rawset(imgui, 'GetIO', function () return io; end);
    rawset(imgui, 'GetMousePos', function () return 700, 400; end);
    rawset(imgui, 'GetMouseCursor', function () return 0; end);
    rawset(imgui, 'GetForegroundDrawList', function () return dl; end);
    local count = 0;
    cursor.sys = setmetatable({
        cursorsFile = function () return 'Z:/nowhere/cursors.lua'; end, now = function () return 500; end,
        front = function () return true; end, windowThread = function () return true; end,
        showing = function () return count >= 0; end, shapeless = function () return false; end,
        show = function (on) count = count + (on and 1 or -1); return count; end,
        busy = function () return nil; end, setArrow = function () end },
        { __index = realSys });
    ui.buttonHeld = function () return true; end   -- an item dragged with the left button
    cursor.normalize();
    cursor.onWindowThread, cursor.wasFront = true, true;
    cursor.reload();
    local ok, err = pcall(function ()
        cursor.deferDraw = true;
        cursor.frame({ enabled = true });
        eq(#calls, 0, 'nothing on the list yet');
        dl:AddImage('the dragged item');            -- the windows draw after (W.endFrame: the drag, then tooltips)
        dl:AddRectFilled('a tooltip');
        cursor.drawLast();
        eq(calls[1][2], 'the dragged item'); eq(calls[2][2], 'a tooltip');
        eq(#calls > 2, true, "XIHQ's arrow drawn, after them");
        local n = #calls;
        cursor.drawLast();
        eq(#calls, n, 'once a frame');
        -- unset (the specs, or before xihq.lua sets it): drawn at once, as before
        cursor.deferDraw = false;
        calls = {};
        cursor.frame({ enabled = true });
        eq(#calls > 0, true, 'drawn during the frame');
    end);
    cursor.deferDraw, cursor.queue = false, nil;
    cursor.reload();
    ui.buttonHeld = realHeld;
    cursor.sys = realSys;
    cursor.normalize();
    cursor.onWindowThread = nil;
    rawset(imgui, 'GetIO', realIO); rawset(imgui, 'GetMousePos', realPos); rawset(imgui, 'GetForegroundDrawList', realDL);
    rawset(imgui, 'GetMouseCursor', realMC);
    if not ok then error(err, 0); end
end);

test("a drawn NPC with no name or one of blanks (scenery: San d'Oria's 1822 at a tree) is no target: not listed, no door near, no hand", function ()
    local realR, realName, realName22 = rawget(entity, 'GetRenderFlags0'), NAMES[20], NAMES[22];
    NAMES[20], NAMES[22] = '', '        ';
    rawset(entity, 'GetRenderFlags0', function (_, i) return (i == 1 or i == 20 or i == 21 or i == 22) and 0x40400200 or 0; end);
    SPAWN[21] = 0x01;   -- 21: a nameless player slot
    SPAWN[22] = 0x02;
    local list = targeting.people(50, false, true);
    local found = {};
    for _, e in ipairs(list) do found[e.index] = true; end
    eq(found[20], nil, 'no name: not listed');
    eq(found[21], nil, 'a nameless player slot: not listed');
    eq(found[22], nil, 'blanks: not listed');
    eq(interact.hoverKind(20), nil, 'no hand');
    eq(interact.hoverKind(22), nil, 'no hand (blanks)');
    -- a click near it on open ground: no "door near"
    targeting.near = function () return 22; end
    eq(targeting.doorNear(100, 100), nil, 'blanks: no door near');
    targeting.near = realNear;
    rawset(entity, 'GetRenderFlags0', realR); NAMES[20], NAMES[22] = realName, realName22; SPAWN[21], SPAWN[22] = nil, nil;
end);

test("Mog House: its door is no entity: the game's pick targets it (index 0, its target window up); a right click opens it", function ()
    local zoning = require('modules.ui.zoning');
    local realMog, realUp = zoning.mog, targeting.targetWindowUp;
    local menu = '';
    zoning.mog = true;
    targeting.targetWindowUp = function () return menu == 'targetwi'; end
    targeting.enabled = true;
    targeting.at = function () return nil; end
    targeting.near = function () return nil; end
    -- left click on nothing XIHQ sees: the game's pick (its door), the press itself kept
    current, posted, taps, packets = 0, {}, {}, {};
    eq(targeting.onClick(2900, 520), true, 'taken');
    eq(#posted, 1, 'a mouse move there first (the game picks where it last had the mouse)');
    eq(posted[1][1], 0x200, 'a move'); eq(posted[1][3], 2900, 'where it was'); eq(posted[1][4], 520);
    eq(targeting.clickedNobody, false, 'not nobody');
    wait(0.05);
    eq(#posted, 1, 'no click while the button goes up');
    wait(0.07);
    eq(#posted, 3, "then a click for the game's pick"); eq(posted[2][1], 0x201); eq(posted[3][1], 0x202);
    eq(posted[2][3], 2900, 'where it was');
    menu = 'targetwi';   -- the game targeted the door: index 0, its target window up
    interact.tick();
    eq(targeting.mogPick, nil, 'what it picked: logged');
    eq(targeting.gameTargetOwn(), true, "the door: the game's own target");
    -- again: kept (that click would be the game's confirm; a left click only targets)
    posted = {};
    eq(targeting.onClick(2900, 520), true, 'kept'); eq(#posted, 0, 'no click for the game');
    -- right click with the door targeted: the game's confirm click, no Enter (with no index, Enter is chat's)
    eq(interact.onRightClick(2900, 520), true, 'right click: taken');
    eq(#posted, 2, 'its confirm click'); eq(#taps, 0, 'no Enter'); eq(#packets, 0, 'no talk packet');
    -- right click first, nothing targeted: the game's pick, then, once it has the door, the confirm click
    menu, posted = '', {};
    interact.WATCH = 0.2;
    eq(interact.onRightClick(2900, 520), true, 'right click: taken');
    eq(#posted, 2, "a click for the game's pick");
    interact.tick();
    eq(#posted, 2, 'not yet: the game has nothing');
    menu = 'targetwi';
    interact.tick();
    eq(#posted, 4, 'then its confirm click'); eq(posted[3][3], 2900, 'at the same spot'); eq(#taps, 0, 'no Enter');
    -- right click with someone else targeted (its target window up for them): the pick, then the confirm
    current, menu, posted = 1024, 'targetwi', {};
    eq(targeting.gameTargetOwn(), false, 'someone targeted: not the door');
    eq(interact.onRightClick(2900, 520), true, 'right click: taken');
    eq(#posted, 2, "a click for the game's pick");
    current = 0;   -- the game took the door
    interact.tick();
    eq(#posted, 4, 'then its confirm click'); eq(#taps, 0, 'no Enter');
    interact.WATCH = 0.4;
    -- out of the Mog House: nothing near, no click (its command menu)
    zoning.mog, menu = false, '';
    current, posted = 0, {};
    eq(targeting.onClick(2900, 520), false, 'not taken'); eq(#posted, 0, 'no click');
    eq(interact.onRightClick(2900, 520), false, 'right: not taken'); eq(#posted, 0, 'no click');
    eq(targeting.gameTargetOwn(), false, 'not in a Mog House');
    zoning.mog, targeting.targetWindowUp = realMog, realUp;
    targeting.near = realNear;
end);

-- ---------------------------------------------------------------- Confirm (Use Confirm keybind)

test('Confirm acts on the target as a right-click: talks to an NPC, attacks an enemy; nothing targeted: nothing', function ()
    interact.enabled = true;
    local zoning = require('modules.ui.zoning');
    local realMog = zoning.mog;
    zoning.mog = false;
    -- an NPC: its talk action
    current, packets, sent = 7, {}, {};
    eq(interact.confirm(), true, 'taken');
    eq(packets[1] and packets[1].id, 0x1A, "the game's talk action on it");
    -- a door: opened the same way
    current, packets = 8, {};
    eq(interact.confirm(), true, 'a door');
    eq(packets[1] and packets[1].id, 0x1A, 'opened');
    -- an enemy: attack
    current, sent = 5, {};
    interact.confirm();
    wait(0.1);
    eq(sent[#sent], '/attack <t>', 'attacks');
    -- nothing targeted
    current, packets, sent = 0, {}, {};
    eq(interact.confirm(), false, 'nothing to act on');
    eq(#packets + #sent, 0, 'nothing sent');
    -- off with click targeting
    interact.enabled = false;
    current = 7;
    eq(interact.confirm(), false, 'off');
    interact.enabled = true;
    current = 0;
    zoning.mog = realMog;
end);

test("Confirm on a Mog House's door (the game's own target, no index): the game's Enter", function ()
    local zoning = require('modules.ui.zoning');
    local realMog, realUp = zoning.mog, targeting.targetWindowUp;
    zoning.mog = true;
    targeting.targetWindowUp = function () return true; end
    current, taps = 0, {};
    eq(interact.confirm(), true, 'taken');
    eq(taps[1], 0x1C, 'Enter for the game');
    zoning.mog, targeting.targetWindowUp = realMog, realUp;
end);

test("right-click mode: Interact acts, Menu opens the menu; Shift does the other; the game's picks and a Mog House's door too", function ()
    local W = require('modules.ui.widgets');
    local realMode, realShift = interact.mode, interact.shiftHeld;
    local shift = false;
    interact.shiftHeld = function () return shift; end
    local function labels()
        local l = {};
        for _, it in ipairs((W.menu and W.menu.items) or {}) do l[#l + 1] = it[1]; end
        return table.concat(l, ',');
    end
    targeting.enabled, interact.enabled = true, true;
    -- Menu: an NPC's menu starts with Talk; nothing is sent
    interact.mode = function () return 'menu'; end
    eq(interact.rightMode(), 'menu');
    targeting.at = function () return 7; end
    current, packets, sent, W.menu = 0, {}, {}, nil;
    eq(interact.onRightClick(100, 100), true, 'taken');
    eq(labels():sub(1, 10), 'Talk,Trade', "Perley's menu"); eq(#packets, 0, 'no talk yet'); eq(current, 7, 'targeted');
    W.menu.items[1][2]();
    eq(#packets, 1, 'Talk from the menu: the talk action');
    -- a door's: Interact
    targeting.at = function () return 8; end
    W.menu = nil; interact.onRightClick(100, 100);
    eq(W.menu.items[1][1], 'Interact', "a door's");
    -- an enemy's: Attack, not sent
    targeting.at = function () return 5; end
    W.menu = nil; interact.onRightClick(100, 100);
    eq(W.menu.items[1][1], 'Attack'); eq(#sent, 0, 'no /attack');
    -- Shift: the other (Interact): attacks
    shift = true;
    eq(interact.rightMode(), 'interact', 'Shift: the other');
    W.menu = nil; interact.onRightClick(100, 100);
    wait(0.1);
    eq(sent[#sent], '/attack <t>', 'Shift+right-click attacks'); eq(W.menu, nil, 'no menu');
    -- Interact, Shift: the menu
    interact.mode = function () return 'interact'; end
    eq(interact.rightMode(), 'menu');
    targeting.at = function () return 7; end
    W.menu, packets = nil, {};
    interact.onRightClick(100, 100);
    eq(W.menu ~= nil, true, 'the menu'); eq(#packets, 0, 'no talk');
    shift = false;
    -- Menu: something only the game's pick finds: its menu once targeted
    interact.mode = function () return 'menu'; end
    targeting.at = function () return nil; end
    targeting.near = function () return 7; end
    current, posted, W.menu = 0, {}, nil;
    eq(interact.onRightClick(300, 300), true, 'a click for the game');
    eq(#posted, 2, "the game's pick");
    current = 7;
    interact.tick();
    eq(W.menu ~= nil and W.menu.items[1][1], 'Talk', 'its menu');
    targeting.near = realNear;
    -- Menu: a Mog House's door, the game's target: Open
    local zoning = require('modules.ui.zoning');
    local realMog, realUp = zoning.mog, targeting.targetWindowUp;
    zoning.mog = true;
    targeting.targetWindowUp = function () return true; end
    current, posted, W.menu = 0, {}, nil;
    eq(interact.onRightClick(300, 300), true, 'taken');
    eq(W.menu and W.menu.title, 'Door'); eq(labels(), 'Open'); eq(#posted, 0, 'no click yet');
    W.menu.items[1][2]();
    wait(0.1);
    eq(#posted, 2, "Open: the game's click on it");
    zoning.mog, targeting.targetWindowUp = realMog, realUp;
    targeting.at, interact.mode, interact.shiftHeld, W.menu = realAt, realMode, realShift, nil;
end);

test("your pet: its menu (Check, your job's call-back and send-away); the lens over it", function ()
    local W = require('modules.ui.widgets');
    local realP, realJob, realName = rawget(entity, 'GetPetTargetIndex'), interact.mainJob, NAMES[20];
    rawset(entity, 'GetPetTargetIndex', function (_, i) return i == 1 and 20 or 0; end);
    NAMES[20] = 'Carbuncle';
    interact.mainJob = function () return 'SMN'; end
    eq(interact.kind(20), 'pet');
    eq(interact.hoverKind(20), 'examine', 'the lens');
    local list = interact.menuFor(20, 'pet');
    local l = {};
    for _, it in ipairs(list) do l[#l + 1] = it[1]; end
    eq(table.concat(l, ','), 'Check,Retreat,Release');
    sent = {};
    list[3][2]();
    eq(sent[#sent], '/pet "Release" <me>', 'a pet command');
    interact.mainJob = function () return 'DRG'; end
    eq(interact.petCommand('Dismiss'), '/ja "Dismiss" <me>', "DRG's is an ability");
    -- a right-click on it, Interact: its menu too (nothing to do at once)
    targeting.at = function () return 20; end
    W.menu = nil;
    eq(interact.onRightClick(100, 100), true); eq(W.menu ~= nil, true, 'its menu');
    targeting.at, W.menu = realAt, nil;
    rawset(entity, 'GetPetTargetIndex', realP); interact.mainJob, NAMES[20] = realJob, realName;
end);

test('the Right-click question: once a character; Interact or Menu; closed: left as it is', function ()
    local ask = require('modules.ui.rclickask');
    local u = {};
    ask.settings = function () return u; end
    ask.reset();
    ask.tick(false); eq(ask.asking, nil, 'not while not free');
    ask.tick(true); eq(ask.asking ~= nil, true, 'asks');
    ask.answer('menu');
    eq(u.rclick_mode, 'menu'); eq(u.rclick_asked, true); eq(ask.mode(u), 'menu');
    ask.tick(true); eq(ask.asking, nil, 'once');
    u = {};
    ask.tick(true); ask.answer(nil);
    eq(u.rclick_mode, nil, 'closed: unchanged'); eq(ask.mode(u), 'interact', 'Interact unless chosen');
    local prompts = require('modules.ui.prompts');
    local order = table.concat(prompts.ORDER, ' ');
    eq(order:find('tab rclick menugap', 1, true) ~= nil, true, 'after Tab targeting, before menu reports');
    ask.settings = function () return nil; end
end);

test("Shift for a right-click: the game's keyboard state as XIHQ's keys read it (a test drive's held Shift too)", function ()
    local realKeys = package.loaded['modules.keys.init'];
    package.loaded['modules.keys.init'] = { heldMods = 0x100 };
    eq(realShiftHeld(), true, 'Shift in the keys');
    package.loaded['modules.keys.init'] = realKeys;
end);

return results;
