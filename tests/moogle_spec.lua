-- Tests for the Mog House Moogle's menus in XIHQ (modules/ui/moogle): the game's windows read (rows, greyed,
-- cursor), answered by putting the game's cursor on a row as its own move does and pressing Enter; Storage's
-- rows open XIHQ's bag window instead (its Enter too); Esc closes that first; anything that doesn't read as
-- expected is left to the game. The game is a stand-in: its memory as bytes.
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
package.loaded['modules.ui.pkt'] = nil;
local mg = require('modules.ui.moogle');

-- the game's memory, a byte at a time
local B;
local function r8(a) return B[a] or 0; end
local function w8(a, v) B[a] = v % 256; end
local function r16(a) return r8(a) + r8(a + 1) * 256; end
local function w16(a, v) w8(a, v); w8(a + 1, math.floor(v / 256)); end
local function r32(a) return r16(a) + r16(a + 2) * 65536; end
local function w32(a, v) w16(a, v % 65536); w16(a + 2, math.floor(v / 65536)); end
local function rstr(a, n)
    local out = {};
    for k = 0, (n or 64) - 1 do
        local c = r8(a + k);
        if c == 0 then break; end
        out[#out + 1] = string.char(c);
    end
    return table.concat(out);
end
mg.mem = { r8 = r8, r16 = r16, r32 = r32, w8 = w8, w16 = w16, w32 = w32, str = rstr };
mg.decode = function (s) return s; end

local nextAddr;
local function alloc(n) local a = nextAddr; nextAddr = nextAddr + n + 0x10; return a; end

---A game window with rows 1..n (greyed: { [id] = true }), the cursor on row cur.
local function window(n, cur, greyed)
    local e = alloc(0x100);
    w16(e + 0x58, n);
    w16(e + 0x4C, cur);
    local prev = e + 0x14;
    -- a node that isn't a row first (a frame part), and a dropped one
    local junk = alloc(0x40); local jit = alloc(0x40); w16(jit, 2); w32(junk + 0x10, jit);
    w32(prev, junk); prev = junk;
    for id = 1, n do
        local node, it = alloc(0x20), alloc(0x40);
        w32(node + 0x10, it);
        w16(it, 1); w16(it + 0x3A, id);
        local st = (greyed and greyed[id]) and 5 or 0;
        w32(it + 0x18, st); w32(it + 0x10, (id == cur and st ~= 5) and 3 or st);
        if id == cur then w8(it + 0x24, 1); end
        w32(prev, node); prev = node;
    end
    w32(prev, 0);
    return e;
end
local function rowItem(e, id) return mg.rows(e)[id]; end

local G;
local function reset()
    B, nextAddr = {}, 0x1000;
    G = { now = 10, list = {}, focus = '', taps = {}, sent = {}, bags = {} };
    mg.menus = function () return G.list; end
    mg.focus = function () return G.focus; end
    mg.now = function () return G.now; end
    mg.tap = function (dik) G.taps[#G.taps + 1] = dik; end
    mg.send = function (id, t) G.sent[#G.sent + 1] = { id = id, t = t }; return true; end
    mg.bagSize = function (bag) local b = G.bags[bag]; if b then return b[1], b[2]; end return 0, 80; end
    mg.jobs = function () return { main = 1, sub = 4, levels = { [1] = 30, [3] = 10, [4] = 15 } }; end
    mg.jobName = function (id) return ({ 'Warrior', 'Monk', 'White Mage', 'Black Mage' })[id]; end
    mg.onShow, mg.onHide, mg.onBag, mg.onBagClose = nil, nil, nil, nil;
    mg.find = function () return 0; end
    mg.resetFound();
    mg.enabled = true;
    mg.reset();
    mg.enabled = true;
    mg.held = {};
end
local function open(name, e) G.list[#G.list + 1] = { name = name, entry = e }; G.focus = name; end
local function frames(n) for _ = 1, n or 1 do mg.tick(); G.now = G.now + 0.05; end end

test('the Moogle\'s menu: its seven rows read, the greyed one greyed, the cursor where the game has it', function ()
    reset();
    local e = window(7, 1, { [7] = true });
    open('myroom', e);
    frames(1);
    local v = mg.at;
    assert(v, 'shown');
    eq(#v.rows, 7, 'rows'); eq(v.rows[1].label, 'Storage', 'row 1'); eq(v.rows[3].label, 'Change Jobs', 'row 3');
    eq(v.rows[7].off, true, 'Remodel greyed'); eq(v.rows[2].off, false, 'Delivery Box not');
    eq(v.cursor, 1, 'cursor');
    eq(mg.hidden().myroom, true, 'the game\'s not drawn');
    -- the game moves its cursor (its own keys): XIHQ follows
    w16(e + 0x4C, 4);
    frames(1);
    eq(mg.at.cursor, 4, 'followed');
end);

test('a row clicked: the game\'s cursor put there as its own move does, then one Enter', function ()
    reset();
    local e = window(7, 1);
    open('myroom', e);
    frames(1);
    eq(mg.choose(3), true, 'taken');
    eq(r16(e + 0x4C), 3, 'cursor');
    local old, new = rowItem(e, 1), rowItem(e, 3);
    eq(r8(old + 0x24), 0, 'old row unlit'); eq(r32(old + 0x10), 0, 'old row at rest');
    eq(r8(new + 0x24), 1, 'new row lit'); eq(r32(new + 0x10), 3, 'new row state');
    eq(#G.taps, 1, 'one key'); eq(G.taps[1], 0x1C, 'Enter');
    -- not twice while that one is on its way
    eq(mg.choose(2), false, 'busy');
    frames(10);
    eq(mg.choose(2), true, 'later, yes');
end);

test('a greyed row does nothing', function ()
    reset();
    open('myroom', window(7, 1, { [7] = true }));
    frames(1);
    eq(mg.choose(7), false, 'refused'); eq(#G.taps, 0, 'no key');
end);

test('a menu that doesn\'t read as expected is the game\'s until it closes', function ()
    reset();
    local e = window(5, 1);
    open('myroom', e);
    frames(2);
    eq(mg.at, nil, 'not shown');
    eq(mg.hidden(), nil, 'the game draws it');
    -- it closes; the next one is XIHQ's again
    G.list, G.focus = {}, '';
    frames(1);
    open('myroom', window(7, 1));
    frames(1);
    assert(mg.at, 'shown again');
end);

test('Storage: its rows are the bags; a row clicked opens XIHQ\'s bag window, no Enter for the game', function ()
    reset();
    G.bags[1] = { 12, 80 };
    open('myroom', window(7, 1));
    local st = window(15, 1);
    open('storage', st);
    frames(1);
    eq(mg.at.name, 'storage', 'storage up');
    eq(#mg.at.rows, 15, 'rows');
    eq(mg.at.rows[1].bag, 1, 'Mog Safe'); eq(mg.at.rows[2].bag, 9, 'Safe 2'); eq(mg.at.rows[3].bag, 2, 'Storage');
    eq(mg.at.rows[4].bag, 4, 'Locker'); eq(mg.at.rows[8].bag, 8, 'Wardrobe'); eq(mg.at.rows[15].bag, 16, 'Wardrobe 8');
    eq(mg.at.rows[1].right, '12/80', 'how full');
    local opened;
    mg.onBag = function (b) opened = b; end
    eq(mg.choose(2), true, 'taken');
    eq(opened, 9, 'Safe 2 opened'); eq(mg.bag, 9, 'bag');
    eq(#G.taps, 0, 'no key for the game');
    eq(r16(st + 0x4C), 2, 'the game\'s cursor followed');
    eq(mg.hidden().storage and mg.hidden().myroom, true, 'both hidden');
end);

test('Storage: Enter is kept from the game and opens the bag at its cursor; the arrows too under the bag window', function ()
    reset();
    open('myroom', window(7, 1));
    open('storage', window(15, 3));
    frames(1);
    local p = {};
    for k = 0, 255 do p[k] = 0; end
    p[0x1C] = 0x80;
    mg.keyState(p);
    eq(p[0x1C], 0, 'kept'); eq(mg.bag, 2, 'Storage opened');
    mg.keyState(p);   -- held: once
    p[0x1C] = 0; mg.keyState(p);
    p[0xD0] = 0x80; mg.keyState(p);
    eq(p[0xD0], 0, 'Down kept under the bag window');
    local e = { key = 0x1C };
    eq(mg.keyData(e), true, 'key event kept'); eq(e.blocked, true, 'blocked');
    -- the top menu: keys are the game's
    reset();
    open('myroom', window(7, 1));
    frames(1);
    p[0x1C] = 0x80; mg.keyState(p);
    eq(p[0x1C], 0x80, 'the game\'s Enter');
end);

test('XIHQ\'s window keys open its windows on any Moogle menu, never move the hidden menu', function ()
    reset();
    local fired = {};
    mg.winKeys = function () return { [0x17] = 'win_inventory' }; end
    mg.modsHeld = function () return false; end
    mg.fire = function (id) fired[#fired + 1] = id; end
    open('myroom', window(7, 1));
    open('storage', window(15, 3));
    frames(1);
    local p = {};
    for k = 0, 255 do p[k] = 0; end
    p[0x17] = 0x80;
    mg.keyState(p);
    eq(p[0x17], 0, 'I kept from the game'); eq(fired[1], 'win_inventory', 'Inventory opened');
    mg.keyState(p);
    eq(#fired, 1, 'held: once');
    local e = { key = 0x17 };
    eq(mg.keyData(e), true, 'key event kept');
    -- the top menu too; with Ctrl held it's the game's
    reset();
    mg.winKeys = function () return { [0x17] = 'win_inventory' }; end
    mg.fire = function (id) fired[#fired + 1] = id; end
    open('myroom', window(7, 1));
    frames(1);
    p[0x17] = 0x80; mg.keyState(p);
    eq(p[0x17], 0, 'kept on the top menu'); eq(#fired, 2, 'opened');
    mg.held = {};
    mg.modsHeld = function () return true; end
    p[0x17] = 0x80; mg.keyState(p);
    eq(p[0x17], 0x80, 'Ctrl+I: the game\'s');
    mg.winKeys, mg.modsHeld = function () return {}; end, function () return false; end
end);

test('Esc: the bag window first (back to the list); then the game\'s', function ()
    reset();
    open('myroom', window(7, 1));
    open('storage', window(15, 1));
    frames(1);
    mg.choose(1);
    eq(mg.escape(), true, 'bag closed'); eq(mg.bag, nil, 'none');
    eq(mg.escape(), false, 'then the game\'s');
    -- the Storage list closed by the game: the bag window goes with it
    mg.choose(1);
    table.remove(G.list); G.focus = 'myroom';
    frames(1);
    eq(mg.bag, nil, 'closed'); eq(mg.at.name, 'myroom', 'back to the top');
end);

test('moving an item: the game\'s item-move packet, the whole stack, anywhere there\'s room', function ()
    reset();
    mg.move({ bag = 0, index = 7, count = 12, name = 'Arrow' }, 1);
    eq(#G.sent, 1, 'sent'); eq(G.sent[1].id, 0x29, 'id');
    local t = G.sent[1].t;
    eq(#t, 12, 'size'); eq(t[1], 0x29, 'id byte'); eq(t[2], 6, 'size byte');
    eq(t[5], 12, 'count'); eq(t[9], 0, 'from'); eq(t[10], 1, 'to'); eq(t[11], 7, 'slot'); eq(t[12], 0x52, 'anywhere');
end);

test('Change Jobs, then the job list: Main or Support from the row under it, levels and the jobs you have', function ()
    reset();
    open('myroom', window(7, 3));
    local jc = window(2, 2);
    open('jobchang', jc);
    frames(1);
    eq(mg.at.title, 'Change Jobs', 'title'); eq(mg.at.rows[2].label, 'Support Job', 'row 2');
    open('jobcsel', window(4, 1, { [2] = true }));
    frames(1);
    eq(mg.at.title, 'Support Job', 'support');
    eq(mg.at.rows[1].now, 'Main', 'WAR is main'); eq(mg.at.rows[4].now, 'Support', 'BLM is sub');
    eq(mg.at.rows[3].right, 'Lv. 10', 'level'); eq(mg.at.rows[2].off, true, 'MNK greyed');
    eq(mg.choose(3), true, 'WHM');
    eq(G.taps[1], 0x1C, 'Enter');
end);

test('the X: an Esc at a time until none of the Moogle\'s menus is left', function ()
    reset();
    open('myroom', window(7, 1));
    open('storage', window(15, 1));
    frames(1);
    mg.closeAll();
    frames(1);
    eq(#G.taps, 1, 'one Esc'); eq(G.taps[1], 0x01, 'Esc');
    table.remove(G.list); G.focus = 'myroom';
    frames(8);
    eq(#G.taps, 2, 'another');
    G.list, G.focus = {}, '';
    frames(10);
    eq(#G.taps, 2, 'no more');
    eq(mg.at, nil, 'gone');
end);

test('XIHQ off: nothing shown, nothing hidden, no keys kept', function ()
    reset();
    open('myroom', window(7, 1));
    open('storage', window(15, 1));
    frames(1);
    mg.enabled = false;
    frames(1);
    eq(mg.at, nil, 'not shown'); eq(mg.hidden(), nil, 'nothing hidden'); eq(mg.keys(), nil, 'keys the game\'s');
end);

test('Delivery Box: Receive / Send read from the game menu; a row opens the XIHQ box, no Enter; Esc closes it first', function ()
    reset();
    local asked = {};
    mg.delivery = function () return { open = function (b) asked[#asked + 1] = 'open' .. b; end,
        close = function () asked[#asked + 1] = 'close'; end, tick = function () end }; end
    open('myroom', window(7, 2));
    open('mogpost', window(2, 1));
    frames(1);
    eq(mg.at.title, 'Delivery Box', 'title'); eq(mg.at.rows[2].label, 'Send', 'row 2');
    eq(mg.hidden().mogpost, true, 'not drawn');
    local p = {};
    for k = 0, 255 do p[k] = 0; end
    p[0x1C] = 0x80;
    mg.keyState(p);
    eq(p[0x1C], 0, 'Enter kept'); eq(mg.post, 1, 'Receive'); eq(asked[1], 'open1', 'box opened');
    eq(#G.taps, 0, 'no key for the game');
    eq(mg.escape(), true, 'Esc: the box'); eq(mg.post, nil, 'closed'); eq(asked[2], 'close', 'box closed');
    mg.choose(2);
    eq(mg.post, 2, 'Send');
    -- the game's menu goes: the box with it
    table.remove(G.list); G.focus = 'myroom';
    frames(1);
    eq(mg.post, nil, 'gone'); eq(asked[#asked], 'close', 'closed');
    mg.delivery = function () return require('modules.ui.delivery'); end
end);

test('a flowerpot: its rows, Enter on one through the game; a different count is left to the game', function ()
    reset();
    open('plnt4', window(5, 1));
    frames(1);
    eq(mg.at.title, 'Flowerpot', 'title');
    eq(mg.at.rows[2].label, 'Harvest', 'row 2'); eq(mg.at.rows[4].label, 'Uproot', 'row 4');
    eq(mg.hidden().plnt4, true, 'not drawn');
    eq(mg.choose(4), true, 'chosen');
    eq(r16(mg.at.entry + 0x4C), 4, 'the game\'s cursor'); eq(G.taps[1], 0x1C, 'Enter for the game');
    reset();
    open('plnt4', window(4, 1));
    frames(1);
    eq(mg.at, nil, 'not shown');
    eq(mg.hidden(), nil, 'the game draws it');
end);

test('the Moogle away from home, the Mog Safe choice and the layout menus read as fixed rows', function ()
    reset();
    open('mogext', window(3, 2));
    frames(1);
    eq(mg.at.title, 'Mog House', 'title'); eq(mg.at.rows[3].label, 'Change Jobs', 'row 3'); eq(mg.at.cursor, 2, 'cursor');
    reset();
    open('rmlo1', window(3, 1));
    open('bankmenu', window(2, 1));
    frames(1);
    eq(mg.at.name, 'bankmenu', 'the focused one'); eq(mg.at.rows[2].label, 'Mog Safe 2', 'row 2');
    eq(mg.hidden().rmlo1 and mg.hidden().bankmenu, true, 'both hidden');
    reset();
    open('rmlo4', window(5, 1));
    frames(1);
    eq(mg.at.rows[1].label, 'Equipment', 'row 1'); eq(mg.at.rows[5].label, 'Remove All', 'row 5');
    reset();
    open('rmlo1', window(3, 1));
    frames(1);
    eq(mg.at.rows[1].label, 'Layout', 'row 1'); eq(mg.at.rows[3].label, 'Back', 'row 3');
    eq(mg.at.rows[1].help, 'Place a piece of furniture in your Mog House.', 'the game\'s help');
end);

-- The house: its controller (mode at +0x1C) and the player's object (open to visitors at +0x40CF0).
local function house(mode, opened)
    local hs, hg, h = alloc(0x20), alloc(4), alloc(0x40);
    w32(hs + 1, hg); w32(hg, h); w16(h + 0x1C, mode or 0);
    local ps, pg, pl = alloc(0x20), alloc(4), 0x100000;
    w32(ps + 9, pg); w32(pg, pl); w8(pl + 0x40CF0, opened and 1 or 0);
    mg.find = function (sig)
        if sig == mg.HOUSE.sig then return hs; end
        if sig == mg.OPENED.sig then return ps; end
        return 0;
    end
    mg.resetFound();
    return h, pl;
end

test('Open Mog House: the row says Close once the house is open', function ()
    reset();
    local _, pl = house(0, false);
    open('myroom', window(7, 1));
    frames(1);
    eq(mg.at.rows[6].label, 'Open Mog House', 'closed');
    w8(pl + 0x40CF0, 1);
    frames(1);
    eq(mg.at.rows[6].label, 'Close Mog House', 'open'); eq(mg.at.rows[6].help, 'Close your Mog House to visitors.', 'help');
end);

test('the game\'s Layout picker (no menu up): a title and a line once it\'s been up a moment; Esc is the game\'s', function ()
    reset();
    local h = house(1);
    frames(1);
    eq(mg.at, nil, 'not at once');
    frames(6);
    eq(mg.at.kind, 'picker', 'shown'); eq(mg.at.title, 'Layout', 'title'); eq(#mg.at.rows, 0, 'no rows');
    eq(mg.escToGame(), true, 'Esc to the game');
    mg.closeAll();
    eq(G.taps[1], 0x01, 'the X: one Esc');
    -- a menu up (rmlo1): that menu, not the picker
    open('rmlo1', window(3, 1));
    frames(1);
    eq(mg.at.name, 'rmlo1', 'the menu'); eq(mg.escToGame(), false, 'Esc as before');
    -- another game menu focused (an item list): no picker
    G.list, G.focus = {}, 'itemlist';
    frames(10);
    eq(mg.at, nil, 'not over another menu');
    -- out of Layout
    G.focus = ''; w16(h + 0x1C, 0);
    frames(10);
    eq(mg.at, nil, 'gone'); eq(mg.escToGame(), false, 'Esc as before');
end);

-- Remodel: the game's list helper, found through its signature; its rows' text, colour and style.
local function remodel(n, cur, o)
    o = o or {};
    local e = window(n, cur);
    local sig, glob, h, base = alloc(0x40), alloc(4), alloc(0x80), alloc(0x54 * n);
    w32(sig + 0x16, glob); w32(glob, h);
    w32(h + 0x08, o.other or e); w16(h + 0x1E, o.scroll or 0); w8(h + 0x51, o.can == false and 0 or 1);
    w32(h + 0x58, n); w32(h + 0x5C, base);
    for i = 0, n - 1 do
        local en = base + i * 0x54;
        local txt = alloc(32);
        local name = (o.names or {})[i + 1] or ('Style ' .. i);
        for k = 1, #name do w8(txt + k - 1, name:byte(k)); end
        w32(en + 0x28, txt);
        w32(en + 0x08, (o.grey and o.grey[i + 1]) and 0x80404040 or 0x80808080);
        local vp = alloc(4); w16(vp + 2, i == 0 and 0 or 0x266 + i); w32(en + 0x48, vp);
    end
    mg.find = function () return sig; end
    mg.remodelAt = nil;
    return e;
end

test('Remodel: the game\'s own row text; a style the house can\'t take, or a greyed one, is off', function ()
    reset();
    local e = remodel(5, 1, { names = { 'Leave as is', 'Bastok', 'San d\'Oria', 'Windurst', 'Jeuno' }, grey = { [5] = true } });
    open('roomlist', e);
    frames(1);
    eq(mg.at.title, 'Remodel', 'title');
    eq(mg.at.rows[2].label, 'Bastok', 'row 2'); eq(mg.at.rows[5].off, true, 'greyed');
    eq(mg.at.rows[3].off, false, 'can');
    eq(mg.choose(3), true, 'chosen');
    eq(r16(e + 0x4C), 3, 'the game\'s cursor'); eq(G.taps[1], 0x1C, 'Enter: the game asks Yes / No');
    -- the house can't take a new style: only "as it is"
    reset();
    open('roomlist', remodel(5, 1, { can = false }));
    frames(1);
    eq(mg.at.rows[1].off, false, 'as it is'); eq(mg.at.rows[2].off, true, 'a style');
end);

test('Remodel: another window, a scrolled list or no helper is left to the game', function ()
    reset();
    open('roomlist', remodel(5, 1, { other = 0x1234 }));
    frames(1);
    eq(mg.at, nil, 'other window');
    reset();
    open('roomlist', remodel(5, 1, { scroll = 1 }));
    frames(1);
    eq(mg.at, nil, 'scrolled');
    reset();
    local e = remodel(5, 1);
    mg.find = function () return 0; end
    mg.remodelAt = nil;
    open('roomlist', e);
    frames(1);
    eq(mg.at, nil, 'no helper'); eq(mg.hidden(), nil, 'drawn by the game');
end);

test('a greyed row chosen: nothing for the game, and why for the help line', function ()
    reset();
    open('myroom', window(7, 1, { [5] = true, [6] = true, [7] = true }));
    frames(1);
    eq(mg.at.rows[5].off, true, 'Layout greyed');
    eq(mg.choose(5), false, 'refused');
    eq(#G.taps, 0, 'no Enter'); eq(r16(mg.at.entry + 0x4C), 1, 'cursor stays');
    eq(mg.refused.text, 'Not available here.', 'said');
    eq(mg.choose(2), true, 'Delivery Box still works'); eq(mg.refused, nil, 'cleared');
end);

-- The exit door: its helper (level, areas, the Mog Garden and floors flags) behind "mogdoor".
local function door(e, o)
    o = o or {};
    local ds, dg, h = alloc(0x20), alloc(4), alloc(0x40);
    w32(ds + 2, dg); w32(dg, h);
    w32(h + 0x08, e); w8(h + 0x18, o.level or 0); w8(h + 0x19, o.garden and 1 or 0); w8(h + 0x1A, o.floors and 1 or 0);
    local zones = o.zones or { 238, 0x118 };
    local list = alloc(2 * #zones + 2);
    for i, z in ipairs(zones) do w16(list + (i - 1) * 2, z); end
    w32(h + 0x1C, list); w8(h + 0x16, #zones);
    local ps, pg, pl = alloc(0x20), alloc(4), 0x200000;
    w32(ps + 9, pg); w32(pg, pl);
    w32(pl + 0x3C400, o.zone or 238); w8(pl + 0x40CF1, o.entered == false and 0 or 1); w32(pl + 0x40CEC, o.owner or 0);
    mg.find = function (sig)
        if sig == mg.DOOR.sig then return ds; end
        if sig == mg.OPENED.sig then return ps; end
        return 0;
    end
    mg.zoneName = function (z) return ({ [238] = 'Windurst Waters', [0x118] = 'Mog Garden', [240] = 'Port Windurst' })[z]; end
    mg.resetFound();
    return h;
end

test('the exit door: its four, then the areas by name; the Mog Garden and floors greyed when the game says', function ()
    reset();
    local e = window(4, 1);
    local h = door(e);
    open('mogdoor', e);
    frames(1);
    eq(mg.at.title, 'Exit', 'title'); eq(mg.at.line, 'Which area do you want to exit to?', 'line');
    eq(mg.at.rows[1].label, 'Stay in your room', 'row 1'); eq(mg.at.rows[2].label, 'Area you entered from', 'row 2');
    eq(mg.at.rows[3].off, true, 'no other floor'); eq(mg.at.rows[4].label, 'Select an area', 'row 4');
    eq(mg.choose(4), true, 'chosen'); eq(G.taps[1], 0x1C, 'Enter for the game');
    -- the game goes to its areas (same window, now two rows)
    reset();
    e = window(2, 1);
    door(e, { level = 1 });
    open('mogdoor', e);
    frames(1);
    eq(mg.at.rows[1].label, 'Windurst Waters', 'area'); eq(mg.at.rows[2].label, 'Mog Garden', 'garden');
    eq(mg.at.rows[2].off, true, 'garden greyed'); eq(mg.at.line, 'Select an area to exit to.', 'line');
    reset();
    e = window(2, 1);
    door(e, { level = 1, garden = true });
    open('mogdoor', e);
    frames(1);
    eq(mg.at.rows[2].off, false, 'garden open');
    -- someone else's house: Leave Mog House
    reset();
    e = window(4, 1);
    door(e, { owner = 1234, floors = true });
    open('mogdoor', e);
    frames(1);
    eq(mg.at.rows[2].label, 'Leave Mog House', 'not yours'); eq(mg.at.rows[3].off, false, 'floors');
    -- a count that doesn't match, or another window: the game's
    reset();
    e = window(3, 1);
    door(e);
    open('mogdoor', e);
    frames(1);
    eq(mg.at, nil, 'left to the game');
end);

return results;
