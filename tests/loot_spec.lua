-- Tests for XIHQ's treasure pool (modules/ui/loot): the 0x0D2 / 0x0D3 packets read into the pool, the 0x041 lot and
-- 0x042 pass it sends (only for a click), the client's memory read when it loads mid-pool, the pool-full rule, and
-- the game's own pool menus kept shut. The packets are built as LandSandBoat sends them.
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
local loot = require('modules.ui.loot');

local ME = 0x01001234;
local FLAGS = { [4112] = 0x0400, [13014] = 0x8000 + 0x4000, [1126] = 0x8000, [17440] = 0 };
local G;
local function reset()
    G = { now = 100, unix = 1765000000, sent = {}, drops = 0, owned = {}, mem = nil };
    loot.now = function () return G.now; end
    loot.unix = function () return G.unix; end
    loot.send = function (id, t) G.sent[#G.sent + 1] = { id = id, t = t }; return true; end
    loot.myId = function () return ME; end
    loot.flags = function (id) return FLAGS[id] or 0; end
    loot.owned = function (id) return G.owned[id] or 0; end
    loot.memory = function () return G.mem; end
    loot.onDrop = function () G.drops = G.drops + 1; end
    loot.closing, loot.gaveUp, loot.readAt = nil, nil, nil;
    loot.reset();
    loot.gone = {};
end

local function bytes(n)
    local b = {};
    for k = 1, n do b[k] = 0; end
    return b;
end
local function u8(b, o, v) b[o + 1] = v % 256; end
local function u16(b, o, v) u8(b, o, v % 256); u8(b, o + 1, math.floor(v / 256)); end
local function u32(b, o, v) u16(b, o, v % 65536); u16(b, o + 2, math.floor(v / 65536)); end
local function str(b) local c = {}; for k = 1, #b do c[k] = string.char(b[k]); end return table.concat(c); end
local function name(b, o, s) for k = 1, #s do b[o + k] = s:byte(k); end end

-- 0x0D2 as LandSandBoat sends it (0x40 bytes)
local function find(slot, id, o)
    o = o or {};
    local b = bytes(0x40);
    b[1] = 0xD2; b[2] = (0x40 / 4) * 2;
    u32(b, 0x04, o.count or 1); u32(b, 0x08, 0x010000AB); u16(b, 0x0C, o.gold or 0);
    u16(b, 0x10, id); u16(b, 0x12, 0xAB); u8(b, 0x14, slot); u8(b, 0x15, o.entry or 0); u32(b, 0x18, o.start or 0);
    local e = { id = 0x0D2, data = str(b) };
    loot.packet_in(e);
    return e;
end

-- 0x0D3: who lotted / passed (cur), the best so far, and judge (0 a lot or pass, 1 won, 3 lost)
local function lot(slot, o)
    local b = bytes(0x38);
    b[1] = 0xD3; b[2] = (0x38 / 4) * 2;
    u32(b, 0x04, o.bestId or 0); u32(b, 0x08, o.curId or 0);
    u16(b, 0x0C, 0x10); u16(b, 0x0E, o.best or 0); u16(b, 0x10, 0x11); u16(b, 0x12, o.cur or 0);
    u8(b, 0x14, slot); u8(b, 0x15, o.judge or 0);
    name(b, 0x16, o.bestName or ''); name(b, 0x26, o.curName or '');
    loot.packet_in({ id = 0x0D3, data = str(b) });
end

test('0x0D2 read: slot, item, how many, Entry, the drop time', function ()
    reset();
    local e = find(3, 17440, { count = 2, entry = 1, start = 1234 });
    local f = loot.parseFind(e.data);
    eq(f.slot, 3, 'slot'); eq(f.id, 17440, 'item'); eq(f.count, 2, 'count'); eq(f.entry, 1, 'entry');
    eq(f.start, 1234, 'start'); eq(f.dropper, 0x010000AB, 'dropper');
end);

test('a new drop: in the pool, 5:00 left, the window told; nothing sent', function ()
    reset();
    find(0, 4112);
    eq(loot.count(), 1, 'one item');
    local it = loot.items[0];
    eq(it.id, 4112, 'item'); eq(it.mine, nil, 'undecided');
    eq(loot.left(it), 300, '5 minutes');
    eq(G.drops, 1, 'onDrop');
    G.now = G.now + 61;
    eq(loot.left(it), 239, 'counting down');
    G.now = G.now + 1000;
    eq(loot.left(it), 0, 'never below 0');
    eq(#G.sent, 0, 'no packet sent');
end);

test('an item sent again (Entry 1): no new drop, its time kept', function ()
    reset();
    find(2, 4112);
    G.now = G.now + 50;
    find(2, 4112, { entry = 1 });
    eq(G.drops, 1, 'not a new drop');
    eq(loot.left(loot.items[2]), 250, 'time kept');
    -- one never heard of (joined the party mid-pool): its time from the packet (Unix or Vana time), else unknown
    find(4, 17440, { entry = 1, start = G.unix - 100 });
    eq(loot.left(loot.items[4]), 200, 'Unix drop time');
    find(5, 17440, { entry = 1, start = G.unix - loot.VANA - 40 });
    eq(loot.left(loot.items[5]), 260, 'Vana drop time');
    find(6, 17440, { entry = 1, start = 0 });
    eq(loot.left(loot.items[6]), nil, 'unknown');
    eq(G.drops, 1, 'still no new drops');
end);

test('gil and slots out of range are not pool items', function ()
    reset();
    find(0xFF, 0, { gold = 120 });
    find(10, 4112);
    find(1, 0xFFFF);
    eq(loot.count(), 0);
end);

test('0x0D3: lots, passes, the best lotter, and yours', function ()
    reset();
    find(1, 17440);
    lot(1, { curId = 0x0100AAAA, cur = 412, curName = 'Pal', bestId = 0x0100AAAA, best = 412, bestName = 'Pal' });
    local it = loot.items[1];
    eq(it.best, 412, 'best'); eq(it.bestName, 'Pal', 'best name'); eq(it.mine, nil, 'not yours');
    eq(it.who.Pal, 412, 'who');
    lot(1, { curId = ME, cur = 0xFFFF, curName = 'Tester', bestId = 0x0100AAAA, best = 412, bestName = 'Pal' });
    eq(it.mine, loot.PASSED, 'you passed');
    eq(it.who.Tester, 0xFFFF, 'passed in who');
    -- a pass when nobody has lotted: no best
    find(2, 4112);
    lot(2, { curId = 0x0100AAAA, cur = 0xFFFF, curName = 'Pal' });
    eq(loot.items[2].best, nil, 'no best yet');
    lot(2, { curId = ME, cur = 777, curName = 'Tester', bestId = ME, best = 777, bestName = 'Tester' });
    eq(loot.items[2].mine, 777, 'your lot'); eq(loot.items[2].bestId, ME, 'you are best');
    eq(#G.sent, 0, 'no packet sent');
end);

test('won or lost: out of the pool', function ()
    reset();
    find(1, 17440); find(2, 4112);
    lot(1, { judge = 1, bestId = ME, best = 777, bestName = 'Tester' });
    eq(loot.items[1], nil, 'won: gone');
    lot(2, { judge = 3 });
    eq(loot.count(), 0, 'lost: gone');
    lot(7, { judge = 1 });   -- one never seen: nothing breaks
    eq(loot.count(), 0);
end);

test('Lot and Pass: the packets, only on a click', function ()
    reset();
    find(3, 17440);
    eq(loot.lot(3), true, 'lot sent');
    eq(#G.sent, 1);
    local p = G.sent[1];
    eq(p.id, 0x041, 'id'); eq(#p.t, 8, '8 bytes'); eq(p.t[1], 0x41, 'id byte'); eq(p.t[2], 0x04, 'size byte');
    eq(p.t[5], 3, 'slot at +4');
    -- waiting for the answer: not again
    eq(loot.lot(3), false, 'not twice'); eq(loot.pass(3), false, 'nor pass meanwhile');
    eq(#G.sent, 1);
    lot(3, { curId = ME, cur = 500, curName = 'Tester', bestId = ME, best = 500, bestName = 'Tester' });
    eq(loot.canLot(loot.items[3]), false, 'lotted');
    eq(loot.canPass(loot.items[3]), true, 'may still pass (the game takes the lot back)');
    eq(loot.pass(3), true);
    eq(G.sent[2].id, 0x042, 'pass id'); eq(G.sent[2].t[1], 0x42); eq(G.sent[2].t[5], 3, 'slot');
    lot(3, { curId = ME, cur = 0xFFFF, curName = 'Tester' });
    eq(loot.pass(3), false, 'passed: not again'); eq(loot.lot(3), false, 'nor lot');
    eq(loot.lot(9), false, 'an empty slot: nothing'); eq(loot.pass(9), false);
    eq(#G.sent, 2, 'two clicks, two packets');
end);

test('a Rare item you have: Lot refused, nothing sent', function ()
    reset();
    find(0, 1126);
    G.owned[1126] = 1;
    local ok, why = loot.canLot(loot.items[0]);
    eq(ok, false); eq(why, 'Rare: you have one');
    eq(loot.lot(0), false);
    eq(#G.sent, 0);
    eq(loot.note.text, 'Rare: you have one', 'said why');
    G.owned[1126] = 0;
    eq(loot.lot(0), true, 'none in your bags: may lot');
end);

test('Pass All: every item not lotted or passed yet, nothing else', function ()
    reset();
    find(0, 4112); find(1, 17440); find(2, 1126); find(3, 13014);
    lot(1, { curId = ME, cur = 300, curName = 'Tester' });
    lot(2, { curId = ME, cur = 0xFFFF, curName = 'Tester' });
    eq(loot.undecided(), 2);
    eq(loot.passAll(), 2, 'two passed');
    local slots = {};
    for _, p in ipairs(G.sent) do eq(p.id, 0x042, 'passes only'); slots[#slots + 1] = p.t[5]; end
    table.sort(slots);
    eq(table.concat(slots, ','), '0,3', 'the undecided ones');
    eq(loot.passAll(), 0, 'waiting for answers: none again');
end);

test('Lot All: every item not lotted or passed yet that can be lotted, nothing else', function ()
    reset();
    find(0, 4112); find(1, 17440); find(2, 1126); find(3, 13014); find(4, 4112);
    G.owned[1126] = 1;   -- a Rare one you have: left
    lot(1, { curId = ME, cur = 300, curName = 'Tester' });
    lot(4, { curId = ME, cur = 0xFFFF, curName = 'Tester' });
    eq(loot.lottable(), 2, 'two can be lotted');
    eq(loot.lotAll(), 2, 'two lotted');
    local slots = {};
    for _, p in ipairs(G.sent) do eq(p.id, 0x041, 'lots only'); slots[#slots + 1] = p.t[5]; end
    table.sort(slots);
    eq(table.concat(slots, ','), '0,3', 'the undecided ones you can lot');
    eq(loot.lotAll(), 0, 'waiting for answers: none again');
    eq(loot.lottable(), 0);
    -- only the Rare one left: nothing sent, and why
    reset();
    find(0, 1126);
    G.owned[1126] = 1;
    eq(loot.lotAll(), 0);
    eq(#G.sent, 0, 'nothing sent');
    eq(loot.note.text, 'Rare: you have one', 'said why');
end);

test('the pool full: the oldest that is neither Rare nor Ex goes on the next drop', function ()
    reset();
    eq(loot.nextOut(), nil, 'not full');
    find(0, 13014);   -- Rare / Ex, the oldest
    for slot = 1, 9 do G.now = G.now + 5; find(slot, slot == 4 and 1126 or 17440); end
    eq(loot.count(), 10);
    eq(loot.nextOut().slot, 1, 'the oldest plain one');
    -- all Rare or Ex: the oldest of all
    for slot = 1, 9 do loot.items[slot].id = 1126; end
    eq(loot.nextOut().slot, 0, 'the oldest');
    -- the list: oldest first
    eq(loot.list()[1].slot, 0); eq(loot.list()[10].slot, 9);
end);

test('loaded mid-pool: the items read from the client, with their lots', function ()
    reset();
    G.mem = { [0] = false, [1] = { id = 17440, lot = 0, best = 640, bestName = 'Pal', dropTime = G.unix - 30 },
        [2] = { id = 4112, lot = 0xFFFF }, [3] = { id = 1126, lot = 215 } };
    for s = 4, 9 do G.mem[s] = false; end
    loot.tick();
    eq(loot.count(), 3, 'three read');
    eq(loot.items[1].best, 640); eq(loot.items[1].bestName, 'Pal');
    eq(loot.left(loot.items[1]), 270, 'its time from the client');
    eq(loot.items[2].mine, loot.PASSED, 'passed');
    eq(loot.items[3].mine, 215, 'lotted');
    eq(loot.left(loot.items[2]), nil, 'time unknown');
    eq(G.drops, 0, 'not new drops: the window not opened');
    eq(#G.sent, 0, 'nothing sent');
end);

test('the client a moment behind: a new drop kept, a won item not brought back', function ()
    reset();
    G.mem = {}; for s = 0, 9 do G.mem[s] = false; end
    find(0, 4112);
    loot.sync(G.mem);
    eq(loot.items[0] ~= nil, true, 'kept (the memory not trusted yet)');
    G.mem[0] = { id = 4112, lot = 0 };
    loot.sync(G.mem);
    eq(loot.memOk, true, 'the memory agrees');
    -- won: the packet first, the memory still has it for a moment
    lot(0, { judge = 1, bestId = ME, best = 700, bestName = 'Tester' });
    loot.sync(G.mem);
    eq(loot.items[0], nil, 'not read back');
    -- a new drop in the same slot while the client still shows the old one
    find(0, 17440);
    loot.sync(G.mem);
    eq(loot.items[0].id, 17440, 'the packet is newer');
    -- one the packets missed: gone from the client, gone here after a moment
    G.mem[0] = { id = 17440 };
    loot.sync(G.mem);
    G.mem[0] = false;
    loot.sync(G.mem);
    eq(loot.items[0] ~= nil, true, 'not at once');
    G.now = G.now + loot.GRACE;
    loot.sync(G.mem);
    eq(loot.items[0], nil, 'gone');
    eq(loot.sync(nil), nil, 'unreadable: nothing changes');
end);

test('leaving the zone empties the pool', function ()
    reset();
    find(0, 4112); find(1, 17440);
    loot.packet_in({ id = 0x00B, data = str(bytes(0x30)) });
    eq(loot.count(), 0);
    -- the client still has them a moment: not read back
    G.mem = { [0] = { id = 4112 }, [1] = { id = 17440 } };
    for s = 2, 9 do G.mem[s] = false; end
    loot.sync(G.mem);
    eq(loot.count(), 0, 'not read back');
end);

test("the game's own pool: hidden, closed with Esc, XIHQ's opened; left alone in classic mode", function ()
    reset();
    local menu, on, escs, natives = '', true, 0, 0;
    loot.sys = { on = function () return on; end, menu = function () return menu; end,
        front = function () return true; end, busy = function () return false; end,
        esc = function () escs = escs + 1; end };
    loot.onNative = function () natives = natives + 1; end
    loot.closeNative();
    eq(escs, 0, 'nothing open');
    menu = 'loot';
    loot.closeNative();
    eq(escs, 1, 'Esc'); eq(natives, 1, "XIHQ's window told");
    loot.closeNative();
    eq(escs, 1, 'not every frame');
    G.now = G.now + loot.RETRY + 0.01;
    menu = 'lootope';
    loot.closeNative();
    eq(escs, 2, 'its Lot / Pass box too');
    menu = '';
    loot.closeNative();
    eq(loot.closing, nil, 'closed');
    on, menu = false, 'loot';
    G.now = G.now + 1;
    loot.closeNative();
    eq(escs, 2, 'classic mode: the game\'s');
    eq(loot.NATIVE.loot and loot.NATIVE.lootope, true, 'both hidden by name');
    eq(#G.sent, 0, 'no lot or pass');
    loot.sys, loot.onNative = nil, nil;
end);

return results;
