-- Tests for Linkshells' data (modules/ui/linkshell): the shells' names and colours as items carry them (extra
-- data copied from this kit's database, 2026-12-09), which shell is in which slot, the packets every action sends
-- (as LandSandBoat reads them), the member list's answer (the search server's 0x82), the message (0x0CC), the
-- game's commands, and its own linkshell menus kept shut and counted as covered.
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
local ls = require('modules.ui.linkshell');
local P = require('modules.ui.pkt');

local function hex(t, from, to)
    local out = {};
    for i = from or 1, to or #t do out[#out + 1] = ('%02x'):format(t[i] or 0); end
    return table.concat(out);
end
local function unhex(h)
    local t = {};
    for b in h:gmatch('%x%x') do t[#t + 1] = tonumber(b, 16); end
    return t;
end
local function str(b) local c = {}; for k = 1, #b do c[k] = string.char(b[k] % 256); end return table.concat(c); end

-- extra data of bots' linkpearls (char_inventory.extra)
local IRON = str(unhex('010000000000F0F0038D23CE70C044153F00000000000000'));      -- IronBlades
local MOOG = str(unhex('050000000000FF000370C0432E73CF1CC153FC0000000000'));      -- BlackMoogles
local TAVERN = str(unhex('060000000000F8F003812245384319B8158548EF00000000'));    -- FriendlyTavern

local G;
local function reset()
    G = { now = 100, sent = {}, packets = {}, opened = {}, items = {}, me = 'Natghast' };
    ls.now = function () return G.now; end
    ls.send = function (body, read, done, what) G.sent[#G.sent + 1] = { body = body, read = read, done = done, what = what }; end
    ls.packet = function (id, t) G.packets[#G.packets + 1] = { id = id, t = t }; return true; end
    ls.items = function () return G.items; end
    ls.myName = function () return G.me; end
    ls.zoneName = function (z) return ({ [246] = 'Port Jeuno', [100] = 'West Ronfaure' })[z] or ''; end
    ls.text = function (s) return s; end
    ls.open = function (what, ask) G.opened[#G.opened + 1] = { what = what, ask = ask }; end
    ls.on = function () return true; end
    ls.at, ls.slotOf, ls.msgs, ls.lists, ls.note, ls.pendingRights = {}, {}, {}, {}, nil, nil;
    ls.closing, ls.gaveUp, ls.sys = nil, nil, nil;
    ls.forget();
end

local function item(bag, index, id, flags, extra) return { bag = bag, index = index, id = id, flags = flags or 0, extra = extra or '' }; end

-- ---------------------------------------------------------------- names and colours

test("names: read as the server's items carry them (an end mark cut short too)", function ()
    eq(ls.decodeName(IRON, 9, 15), 'IronBlades', 'IronBlades (its end mark cut at a byte)');
    eq(ls.decodeName(MOOG, 9, 15), 'BlackMoogles', 'BlackMoogles');
    eq(ls.decodeName(TAVERN, 9, 15), 'FriendlyTavern', 'FriendlyTavern');
end);

test('names: written 6 bits a letter, most significant first, an end mark after', function ()
    local b = ls.encodeName('IronBlades');
    eq(#b, 15, '15 bytes');
    eq(hex(b, 1, 8), '8d23ce70c044153f', 'as the server writes it');
    eq(ls.decodeName(str(b), 0, 15), 'IronBlades', 'reads back');
    eq(ls.decodeName(str(ls.encodeName('Abcdefghijklmnopqrst')), 0, 15), 'Abcdefghijklmnopqrst', '20 letters fill it');
    eq(ls.cleanName('Iron Blades 2!'), 'IronBlades', 'letters only');
    eq(#ls.cleanName(('a'):rep(30)), 20, '20 at most');
end);

test('the extra data: id, colour, kind, name', function ()
    local x = ls.readExtra(IRON);
    eq(x.lsid, 1, 'id'); eq(x.color, 0xF0F0, 'colour'); eq(x.kind, 3, 'a linkpearl'); eq(x.name, 'IronBlades', 'name');
    local c = ls.rgb(0xF0F0);
    eq(c[1], 0, 'no red'); eq(c[2], 1, 'green'); eq(c[3], 0, 'no blue');
    eq(ls.colorWord(15, 0, 15), 0xFF0F, 'red and blue, alpha full');
    eq(ls.colorWord(20, -1, 3), 0xF30F, 'clamped');
end);

-- ---------------------------------------------------------------- your shells and their slots

test('shells: every linkshell item; which slot each worn one is in', function ()
    reset();
    G.items = { item(0, 4, 515, 19, IRON), item(0, 9, 513, 19, MOOG), item(0, 12, 512, 0), item(5, 2, 515, 0, TAVERN) };
    local list = ls.shells();
    eq(#list, 4, 'four');
    eq(list[3].kind, 0, 'the New Linkshell'); eq(list[4].equipped, false, 'not worn');
    local eq1 = ls.equipped();
    eq(eq1[1].name, 'IronBlades', 'no word from the server: bag order'); eq(eq1[1].guess, true, 'guessed');
    -- the server's 0x0E0: Linkshell 1 is the item at index 9
    ls.packet_in({ id = 0x0E0, data = str({ 0xE0, 0x04, 0, 0, 1, 9, 0, 0 }) });
    local e2 = ls.equipped();
    eq(e2[1].name, 'BlackMoogles', 'as the server says'); eq(e2[1].guess, nil, 'known');
    eq(e2[2].name, 'IronBlades', 'the other in 2');
    eq(ls.rank(1), 3, 'your rank there: its kind byte (a pearl)');
end);

test('shells: your own entry in a member list tells the slots too; 0x0E0 with no item clears', function ()
    reset();
    G.items = { item(0, 4, 515, 19, IRON), item(0, 9, 515, 19, MOOG) };
    ls.slotOf[5] = 1;
    ls.forget();
    eq(ls.equipped()[1].name, 'BlackMoogles', 'from the list');
    ls.packet_in({ id = 0x0E0, data = str({ 0xE0, 0x04, 0, 0, 2, 4, 0, 0 }) });
    ls.packet_in({ id = 0x0E0, data = str({ 0xE0, 0x04, 0, 0, 1, 0, 0, 0 }) });
    eq(ls.at[1], nil, 'slot 1 emptied'); eq(ls.at[2].index, 4, 'slot 2 known');
end);

-- ---------------------------------------------------------------- what your rank allows

test('ranks: pearls from a sack or the shell, kicks and ranks as the server allows', function ()
    reset();
    local shell = str(unhex('090000000000FFFF01')) .. str(ls.encodeName('MyShell'));
    local sack = str(unhex('090000000000FFFF02')) .. str(ls.encodeName('MyShell'));
    G.items = { item(0, 1, 513, 19, shell) };
    ls.at[1] = { bag = 0, index = 1 };
    eq(ls.canMakePearl(1), true, 'the shell makes pearls'); eq(ls.canRank(1), true, 'and ranks');
    eq(ls.canKick(1, 3), true, 'kicks a pearl'); eq(ls.canKick(1, 2), true, 'a sack'); eq(ls.canKick(1, 1), false, 'not the shell');
    eq(ls.canPost(1), true, 'posts');
    G.items = { item(0, 1, 514, 19, sack) }; ls.forget();
    eq(ls.canMakePearl(1), true, 'a sack makes pearls'); eq(ls.canRank(1), false, 'no ranks');
    eq(ls.canKick(1, 3), true, 'kicks a pearl'); eq(ls.canKick(1, 2), false, 'not a sack');
    ls.msgs[1] = { rights = 0 };
    eq(ls.canPost(1), false, 'the shell only: no');
    ls.msgs[1].rights = 1;
    eq(ls.canPost(1), true, 'pearlsacks: yes');
    eq(ls.canPost(2), false, "Linkshell 2's: never (the server takes 1's only)");
    G.items = { item(0, 1, 515, 19, IRON) }; ls.forget();
    eq(ls.canMakePearl(1), false, 'a pearl makes none'); eq(ls.canKick(1, 3), false, 'kicks nobody');
    local ok, why = ls.kick(1, 'Petpal', 3);
    eq(ok, false, 'not sent'); eq(#G.packets, 0, 'nothing out'); eq(why ~= nil, true, 'says why');
end);

-- ---------------------------------------------------------------- the packets

test('packets: equip, unequip, create, make a pearl, kick, rank', function ()
    reset();
    G.items = { item(0, 7, 515, 0, IRON), item(0, 8, 512, 0), item(0, 9, 513, 19, MOOG) };
    ls.at[2] = { bag = 0, index = 9 };
    local list = ls.shells();
    eq(ls.equip(list[1], 1), true, 'equip sent');
    local t = G.packets[1].t;
    eq(G.packets[1].id, 0x0C4, '0x0C4'); eq(#t, 0x1C, 'its size');
    eq(hex(t, 1, 2), 'c40e', 'header'); eq(hex(t, 5, 9), 'f0f0070001', 'colour, index, bag, on');
    eq(t[0x1B + 1], 1, 'slot 1');
    eq(ls.unequip(2), true, 'unequip sent');
    t = G.packets[2].t;
    eq(hex(t, 7, 9), '090000', 'index 9, bag 0, off'); eq(t[0x1B + 1], 2, 'slot 2');
    local ok, why = ls.create(list[2], 'ab', 1, 2, 3);
    eq(ok, false, 'a short name: no'); eq(why, 'Name: 3 to 20 letters.', 'why');
    eq(ls.create(ls.shells()[2], 'IronBlades', 15, 0, 15), true, 'create sent');
    t = G.packets[3].t;
    eq(hex(t, 5, 9), '0fff080001', 'its colour, index 8, bag 0, on');
    eq(hex(t, 0x0C + 1, 0x0C + 8), '8d23ce70c044153f', 'the name');
    eq(ls.equip(ls.shells()[3], 1), false, 'already worn: no');
    -- the shell in slot 2 (MOOG reads as a pearl: a shell item instead)
    local shell = str(unhex('050000000000FF000170C0432E73CF1CC153FC0000000000'));
    G.items[3] = item(0, 9, 513, 19, shell); ls.forget();
    eq(ls.makePearl(2), true, 'a pearl made');
    eq(hex(G.packets[4].t), 'c3040000' .. '00020000', '0x0C3, slot 2');
    eq(ls.kick(2, 'Petpal', 3), true, 'kick sent');
    t = G.packets[5].t;
    eq(G.packets[5].id, 0x071, '0x071'); eq(#t, 0x1C, 'size'); eq(t[0x0A + 1], 2, 'slot 2');
    eq(str({ unpack(t, 0x0D, 0x12) }), 'Petpal', 'the name at 0x0C');
    eq(ls.setRank(2, 'Petpal', true), true, 'rank sent');
    t = G.packets[6].t;
    eq(G.packets[6].id, 0x077, '0x077'); eq(#t, 0x18, 'size');
    eq(str({ unpack(t, 0x05, 0x0A) }), 'Petpal', 'the name at 0x04'); eq(hex(t, 0x15, 0x16), '0202', 'slot 2, to a sack');
    ls.setRank(2, 'Petpal', false);
    eq(G.packets[7].t[0x15 + 1], 3, 'to a pearl');
end);

test('packets: the message asked, posted; who may post', function ()
    reset();
    local shell = str(unhex('090000000000FFFF01')) .. str(ls.encodeName('MyShell'));
    G.items = { item(0, 3, 513, 19, shell), item(0, 6, 515, 19, IRON) };
    ls.at[1], ls.at[2] = { bag = 0, index = 3 }, { bag = 0, index = 6 };
    eq(ls.askMsg(2), true, 'asked');
    local t = G.packets[1].t;
    eq(G.packets[1].id, 0x0E1, '0x0E1'); eq(#t, 0x90, 'size'); eq(hex(t, 5, 8), '00400006', 'Linkshell 2: 0x40, its bag and index');
    eq(ls.askMsg(2), false, 'not again so soon');
    eq(ls.post('Hello\nall\1 '), true, 'posted');
    t = G.packets[2].t;
    eq(G.packets[2].id, 0x0E2, '0x0E2'); eq(hex(t, 5, 8), '40000003', 'a message, Linkshell 1');
    eq(str({ unpack(t, 0x11, 0x1A) }), 'Hello all ', 'its text at 0x10, cleaned');
    eq(ls.setRights(2), true, 'rights sent');
    t = G.packets[3].t;
    eq(hex(t, 5, 6), '2008', 'who may post: everyone (2 << 2)');
end);

-- ---------------------------------------------------------------- the member list

local function writer()
    local w = { bits = {} };
    function w.put(v, n) for i = n - 1, 0, -1 do w.bits[#w.bits + 1] = math.floor(v / 2 ^ i) % 2; end end
    function w.bytes()
        local out = {};
        for i, b in ipairs(w.bits) do
            local k = math.floor((i - 1) / 8) + 1;
            out[k] = (out[k] or 0) + b * 2 ^ (7 - (i - 1) % 8);
        end
        return out;
    end
    return w;
end

---An entry as linkshell_list.cpp writes it.
local function entry(m)
    local w = writer();
    w.put(0x00, 5); w.put(#m.name, 4); for i = 1, #m.name do w.put(m.name:byte(i), 7); end
    w.put(0x01, 5); w.put(m.zone, 10);
    if not m.anon then
        w.put(0x02, 5); w.put(1, 2);
        w.put(0x03, 5); w.put(m.mjob, 5); w.put(m.sjob, 5);
        w.put(0x04, 5); w.put(m.mlvl, 8); w.put(m.slvl, 8);
        w.put(0x05, 5); w.put(2, 4);
        w.put(0x10, 5); w.put(5, 8);
    end
    w.put(0x06, 5); w.put(m.flags or 0, 16);
    w.put(0x08, 5); w.put(m.id or 0, 20);
    w.put(0x0D, 5); w.put(m.r1, 8); w.put(m.r2, 8); w.put(0, 8); w.put(m.ls1, 32); w.put(m.ls2, 32); w.put(0, 32);
    w.put(0x0E, 5); w.put(0, 32);
    w.put(0x16, 5); w.put(m.flags or 0, 32);
    w.put(0x17, 5); w.put(2, 16);
    local b = w.bytes();
    table.insert(b, 1, #b);
    return b;
end

local function answer(entries, last, total)
    local p = {};
    for i = 1, 0x18 do p[i] = 0; end
    for _, e in ipairs(entries) do for _, v in ipairs(entry(e)) do p[#p + 1] = v; end end
    p[0x08 + 1], p[0x08 + 2] = #p % 256, math.floor(#p / 256);
    p[0x0A + 1] = last and 0x80 or 0;
    p[0x0B + 1] = 0x82;
    p[0x0E + 1] = total or #entries;
    return p;
end

test('members: the group list asked by shell id; ranks read; your own entry places your shells', function ()
    reset();
    local l = ls.ask(7);
    eq(#G.sent, 1, 'asked'); local body = G.sent[1].body;
    eq(body[0x0B + 1], 0x02, 'a group list'); eq(hex(body, 0x19, 0x1C), '07000000', 'the id at 0x18');
    eq(ls.ask(7), l, 'not again while it waits'); eq(#G.sent, 1, 'once');
    local out = {};
    G.sent[1].read(answer({
        { name = 'Natghast', zone = 246, mjob = 6, sjob = 13, mlvl = 75, slvl = 37, r1 = 3, r2 = 1, ls1 = 9, ls2 = 7, id = 3 },
        { name = 'Petpal', zone = 100, anon = true, flags = 0x4100, r1 = 2, r2 = 0, ls1 = 7, ls2 = 0, id = 5 },
    }, true), out);
    eq(out.done, true, 'the last'); eq(#out.items, 2, 'two');
    eq(out.items[1].mjob, 6, 'THF'); eq(out.items[1].slvl, 37, 'sub level'); eq(out.items[1].ls2, 7, 'their slot 2');
    eq(out.items[2].anon, true, 'anonymous'); eq(out.items[2].away, true, 'away'); eq(out.items[2].zone, 100, 'their area');
    G.sent[1].done(out);
    eq(l.busy, false, 'answered'); eq(#l.items, 2, 'kept');
    eq(l.items[1].rank, 1, "Natghast: the shell (their slot 2's rank)"); eq(l.items[1].me, true, 'you');
    eq(l.items[2].rank, 2, 'Petpal: a sack');
    eq(ls.slotOf[9], 1, 'your 9 is Linkshell 1'); eq(ls.slotOf[7], 2, 'your 7 is Linkshell 2');
    -- nobody: the server just closes
    G.now = G.now + 6; ls.ask(7);
    G.sent[2].done(nil, 'closed');
    eq(#l.items, 0, 'empty'); eq(l.err, nil, 'no error');
    G.now = G.now + 6; ls.ask(7);
    G.sent[3].done(nil, 'no answer');
    eq(l.err, 'no answer', 'an error');
end);

test('members: filtered and sorted (rank first, then by name)', function ()
    reset();
    local items = {
        { name = 'Zed', rank = 3, mjob = 1, mlvl = 10, zone = 246 },
        { name = 'Abe', rank = 3, mjob = 2, mlvl = 20, zone = 100 },
        { name = 'Kim', rank = 1, mjob = 1, mlvl = 30, zone = 100 },
    };
    local v = ls.view(items, {});
    eq(v[1].name, 'Kim', 'the shell first'); eq(v[2].name, 'Abe', 'then by name');
    v = ls.view(items, { order = 'area' });
    eq(v[1].name, 'Zed', 'by area: Port Jeuno before West Ronfaure');
    v = ls.view(items, { job = 1 });
    eq(#v, 2, 'warriors');
    v = ls.view(items, { text = 'ab' });
    eq(#v, 1, 'by name'); eq(v[1].name, 'Abe', 'Abe');
end);

-- ---------------------------------------------------------------- the message

local function msgPacket(slot, op, text, poster, rights, stat, attr)
    local t = P.new(0x0CC, 0xAC);
    t[0x04 + 1] = (stat or 0) + (attr or 0) * 16;
    t[0x05 + 1] = (rights or 0) * 4 + (slot - 1) * 64;
    for k = 1, #(text or '') do t[0x08 + k] = text:byte(k); end
    P.u32(t, 0x88, 1765000000);
    for k = 1, #(poster or '') do t[0x8C + k] = poster:byte(k); end
    P.u16(t, 0x9C, op);
    for k, v in ipairs(ls.encodeName('IronBlades')) do t[0xA0 + k] = v; end
    return str(t);
end

test('message: loaded and posted (0x0CC), a result, none at all', function ()
    reset();
    ls.packet_in({ id = 0x0CC, data = msgPacket(2, 2, 'Meet at Jeuno', 'Petpal', 1) });
    local m = ls.msgs[2];
    eq(m.text, 'Meet at Jeuno', 'text'); eq(m.poster, 'Petpal', 'poster'); eq(m.rights, 1, 'pearlsacks may post');
    eq(m.name, 'IronBlades', "the shell's name"); eq(m.got, true, 'got'); eq(m.time, 1765000000, 'when');
    ls.packet_in({ id = 0x0CC, data = msgPacket(1, 1, 'New', 'Natghast', 0) });
    eq(ls.msgs[1].text, 'New', 'posted'); eq(ls.note.text, 'Message posted.', 'said');
    ls.packet_in({ id = 0x0CC, data = msgPacket(1, 3, '', '', 0, 3, 0) });
    eq(ls.note.bad, true, 'refused'); eq(ls.msgs[1].text, 'New', 'kept');
    ls.pendingRights = 2;
    ls.packet_in({ id = 0x0CC, data = msgPacket(1, 3, '', '', 0, 0, 3) });
    eq(ls.msgs[1].rights, 2, 'who may post: changed'); eq(ls.pendingRights, nil, 'done');
    -- asked, no answer: no message
    G.items = { item(0, 6, 515, 19, IRON) };
    ls.msgs = {};
    ls.askMsg(1);
    G.now = G.now + ls.MSG_WAIT + 0.1; ls.msgTick();
    eq(ls.msgs[1].got, true, 'settled'); eq(ls.msgs[1].text, '', 'no message'); eq(ls.msgs[1].busy, false, 'not waiting');
    -- unequipped or kicked (0x0E0 with no item): the old message goes; the same item again keeps it
    ls.packet_in({ id = 0x0E0, data = str({ 0xE0, 0x04, 0, 0, 2, 4, 0, 0 }) });
    ls.packet_in({ id = 0x0CC, data = msgPacket(2, 2, 'Old', 'Petpal', 1) });
    ls.packet_in({ id = 0x0E0, data = str({ 0xE0, 0x04, 0, 0, 2, 4, 0, 0 }) });
    eq(ls.msgs[2].text, 'Old', 'same shell: kept');
    ls.packet_in({ id = 0x0E0, data = str({ 0xE0, 0x04, 0, 0, 2, 0, 0, 0 }) });
    eq(ls.msgs[2], nil, 'none worn: gone');
end);

-- ---------------------------------------------------------------- the game's commands

test('commands: the game\'s linkshell commands open the window with their ask; nothing sent', function ()
    reset();
    eq(ls.command('/lsmes Hello there'), true, '/lsmes taken');
    eq(G.opened[1].what, 1, 'Linkshell 1'); eq(G.opened[1].ask.kind, 'message', 'the editor'); eq(G.opened[1].ask.text, 'Hello there', 'its text');
    eq(ls.command('/ls2mes'), true, '/ls2mes'); eq(G.opened[2].what, 2, 'Linkshell 2');
    eq(ls.command('/makelinkpearl2'), true, '/makelinkpearl2'); eq(G.opened[3].ask.kind, 'pearl', 'asks first');
    eq(ls.command('/breaklinkpearl Petpal'), true, '/breaklinkpearl'); eq(G.opened[4].ask.name, 'Petpal', 'kick asked');
    eq(ls.command('/sack Petpal'), true, '/sack'); eq(G.opened[5].ask.kind, 'rank', 'rank asked');
    eq(ls.command('/makelinkshell'), true, '/makelinkshell'); eq(G.opened[6].what, 'shells', 'Your Shells');
    eq(ls.command('/linkshell hi'), false, 'chat: not taken');
    eq(#G.packets, 0, 'nothing sent');
    ls.on = function () return false; end
    eq(ls.command('/lsmes'), false, 'XIHQ off: the game\'s');
end);

test('/xihq lsprobe: what XIHQ knows, and the actions by command (the test driver)', function ()
    reset();
    local said = {};
    ls.say = function (m) said[#said + 1] = m; end
    local shell = str(unhex('090000000000FFFF01')) .. str(ls.encodeName('MyShell'));
    G.items = { item(0, 3, 513, 19, shell), item(0, 5, 512, 0) };
    ls.at[1] = { bag = 0, index = 3 };
    eq(ls.command('/xihq lsprobe'), true, 'taken');
    eq(said[1]:find('lsprobe: item bag 0 index 3 id 513 kind 1 lsid 9', 1, true) ~= nil, true, 'the shell: ' .. tostring(said[1]));
    eq(ls.command('/xihq lsprobe pearl 1'), true, 'pearl');
    eq(G.packets[1].id, 0x0C3, 'made');
    ls.command('/xihq lsprobe create Testers 15 0 0');
    eq(G.packets[2].id, 0x0C4, 'created'); eq(G.packets[2].t[0x06 + 1], 5, 'the New Linkshell');
    ls.command('/xihq lsprobe post Hello all');
    eq(str({ unpack(G.packets[3].t, 0x11, 0x19) }), 'Hello all', 'posted');
    eq(ls.command('/xihq help'), false, "other /xihq commands: XIHQ's own");
end);

-- ---------------------------------------------------------------- the game's own menus

test("the game's linkshell menus: closed with Esc, Linkshells opened; covered", function ()
    reset();
    local menu, escs, on = 'link1', 0, true;
    ls.sys = { on = function () return on; end, menu = function () return menu; end, front = function () return true; end,
        busy = function () return false; end, esc = function () escs = escs + 1; end };
    ls.tick();
    eq(escs, 1, 'an Esc'); eq(#G.opened, 1, 'Linkshells instead');
    ls.tick();
    eq(escs, 1, 'not every frame');
    G.now = G.now + 0.31; ls.tick();
    eq(escs, 2, 'again after a moment'); eq(#G.opened, 1, 'opened once');
    menu = ''; ls.tick();
    eq(ls.closing, nil, 'closed');
    menu = 'link14'; ls.tick();
    eq(#G.opened, 2, 'another: again');
    menu = ''; ls.tick();
    -- backed out onto the game's main menu: closed too; the main menu alone is left be
    menu = 'link5'; G.now = G.now + 0.31; ls.tick();
    local n = escs;
    menu = 'menuwind'; G.now = G.now + 0.31; ls.tick();
    eq(escs, n + 1, 'the main menu it backed onto: an Esc');
    menu = ''; ls.tick();
    menu = 'menuwind'; G.now = G.now + 0.31; ls.tick();
    eq(escs, n + 1, 'the main menu alone: not ours');
    menu = ''; ls.tick();
    -- the window not in front: no Esc (it would go to another window) until it is
    local front = false;
    ls.sys.front = function () return front; end
    menu = 'link5'; G.now = G.now + 0.31; ls.tick(); G.now = G.now + 0.31; ls.tick();
    eq(escs, n + 1, 'in the background: waits');
    front = true; G.now = G.now + 0.31; ls.tick();
    eq(escs, n + 2, 'in front: closed');
    menu = ''; ls.tick();
    n = escs;
    on = false; menu = 'link7'; ls.tick();
    eq(escs, n, 'XIHQ off: left be');
    ls.sys = nil;
    local menugap = require('modules.ui.menugap');
    for i = 1, 14 do eq(menugap.covered('link' .. i), true, 'link' .. i .. ' covered'); end
end);

return results;
