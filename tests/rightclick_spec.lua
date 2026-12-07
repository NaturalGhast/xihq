-- Tests for right-click as the "act on it" click: doors and anything else xifui's picking misses go to the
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

test('right-click a door (nobody xifui sees): the game picks it, then Enter opens it', function ()
    targeting.at = function () return nil; end
    current, posted, taps = 7, {}, {};
    eq(interact.onRightClick(300, 200), true, 'taken');
    eq(#posted, 2, 'a left click for the game');
    eq(posted[1][1], 0x201, 'down'); eq(posted[2][1], 0x202, 'up');
    eq(posted[1][3], 300, 'at the click'); eq(posted[1][4], 200);
    -- the game's click lands: it targets the door
    current = 8;
    interact.tick();
    wait(0.1);
    eq(current, 8, 'the door stays the target');
    eq(taps[1], 0x1C, 'Enter for the game (opens the door)');
end);

test('right-click empty ground, or the targeted door again: nothing more from xifui', function ()
    targeting.at = function () return nil; end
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

test('the game picks an enemy xifui missed: attack', function ()
    targeting.at = function () return nil; end
    current, sent = 0, {};
    interact.onRightClick(50, 50);
    current = 5;
    interact.tick();
    wait(0.1);
    eq(sent[#sent], '/attack <t>', 'attacks');
end);

test('the posted click passes xifui by, once; stale ones expire', function ()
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
    eq(#packets, 0, 'no trade'); eq(taps[1], 0x1C, 'talks');
    trade.clear();
end);

test('mouselook off: a right click acts on release; a right drag is the game\'s', function ()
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
    -- a drag: the game gets the press once it moves, and its release
    e = { message = 0x204, x = 100, y = 100 };
    targeting.mouse(e, true);
    targeting.mouse({ message = 0x200, x = 120, y = 100 }, true);
    eq(#posted, 1, 'the press, given to the game'); eq(posted[1][1], 0x204);
    e = { message = 0x205, x = 120, y = 100 };
    targeting.mouse(e, true);
    eq(e.blocked, nil, 'its release goes to the game');
    eq(#clicks, 1, 'not a click');
    -- held long without moving: not a click
    e = { message = 0x204, x = 100, y = 100 };
    targeting.mouse(e, true);
    clock = clock + 1;
    targeting.mouse({ message = 0x205, x = 100, y = 100 }, true);
    eq(#clicks, 1, 'held: not a click');
    -- over a window: left alone
    e = { message = 0x204, x = 100, y = 100 };
    targeting.mouse(e, false);
    eq(e.blocked, nil, 'ImGui\'s');
    e = { message = 0x205, x = 100, y = 100 };
    targeting.mouse(e, false);
    eq(e.blocked, nil, 'ImGui\'s release');
    interact.onRightClick = real;
end);

return results;
