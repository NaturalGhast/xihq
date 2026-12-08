-- Tests for K.O.: XIHQ's box in place of the game's "dead" menu (modules/ui/windows/ko): when it's up, the
-- time left, Return to Home Point (Enter for the game's K.O. menu, only while it has the focus); a raise or
-- tractor answered from it (the game's "resynus": its cursor moved, then Enter, only while it has the focus).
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
package.loaded['imgui'] = setmetatable({}, { __index = function () return function () end; end });
package.loaded['modules.ui.theme'] = { s = 1, C = {}, u32 = function () return 0; end };
package.loaded['modules.ui.widgets'] = {};
local act;   -- the action packet as statuses reads it
package.loaded['modules.ui.statuses'] = { actions = function () return act; end };
local ko = require('modules.ui.windows.ko');

-- the game and the windows, stood in for
local clock, status, open, focus, taps, raising, secs;
local wins;
local function fresh()
    clock, status, open, focus, taps, raising, secs = 1000, 0, false, '', {}, false, 0;
    wins = { open = {} };
    ko.now = function () return clock; end
    ko.status = function () return status; end
    ko.open = function () return open; end
    ko.raiseOpen = function () return raising; end
    ko.clock = function () return secs; end
    ko.myId = function () return 100; end
    ko.nameOf = function (sid) return ({ [200] = 'Petpal', [300] = 'Mob' })[sid]; end
    ko.spellName = function (id) return ({ [140] = 'Raise III', [264] = 'Tractor', [1] = 'Cure' })[id]; end
    ko.itemName = function () return 'Scroll of Raise'; end
    ko.cast, act = nil, nil;
    ko.focus = function () return focus; end
    ko.tap = function (k) taps[#taps + 1] = k; end
    ko.wm = {
        isOpen = function (id) return wins.open[id] == true; end,
        open = function (id) wins.open[id] = true; end,
        close = function (id) wins.open[id] = nil; end,
        state = function () return {}; end,
    };
    ko.fellAt, ko.wasDead, ko.seen, ko.enabled, ko.raise, ko.kind, ko.kindType = nil, false, nil, true, nil, nil, nil;
end

test('up with XIHQ on while the game\'s K.O. menu is open; the time counted from the fall', function ()
    fresh();
    ko.tick();
    eq(wins.open.ko, nil, 'standing: no box');
    status = 2;           -- falls
    clock = 1005;
    ko.tick();
    eq(ko.fellAt, 1005, 'the fall noted');
    eq(wins.open.ko, nil, 'the game\'s menu not open yet: no box');
    open, focus = true, 'dead';
    ko.tick();
    eq(ko.up(), true, 'up');
    eq(wins.open.ko, true, 'the box up');
    eq(ko.left(), '60:00', 'an hour');
    clock = 1005 + 125;
    eq(ko.left(), '57:55', 'counting down');
    clock = 1005 + 4000;
    eq(ko.left(), '0:00', 'not below nothing');
    ko.enabled = false;
    ko.tick();
    eq(wins.open.ko, nil, 'XIHQ off (classic mode): the game\'s');
    ko.enabled = true;
    ko.tick();
    eq(wins.open.ko, true, 'back on: XIHQ\'s');
    -- raised
    status, open, focus = 0, false, '';
    ko.tick();
    eq(wins.open.ko, nil, 'raised: gone');
    eq(ko.fellAt, nil, 'the time forgotten');
end);

test('loaded while K.O.: the box without a time', function ()
    fresh();
    status, open, focus = 3, true, 'dead';
    ko.tick();
    eq(wins.open.ko, true, 'up');
    eq(ko.left(), nil, 'the fall not seen: no time');
end);

test('Return to Home Point: Enter for the game\'s K.O. menu, only while it has the focus', function ()
    fresh();
    status, open, focus = 2, true, 'dead';
    eq(ko.home(), true, 'sent');
    eq(table.concat(taps, ','), tostring(0x1C), 'Enter');
    focus = 'comyn';   -- its question already up
    eq(ko.home(), false, 'not sent');
    eq(#taps, 1, 'no second Enter (it would answer the question)');
    focus = 'inline';
    eq(ko.home(), false, 'the chat line has the focus: not sent');
end);

-- runs the frames an answer takes (its keys a step apart)
local function frames(n) for _ = 1, n do ko.tick(); secs = secs + ko.STEP; end end
local UP, DOWN, ENTER = tostring(0xC8), tostring(0xD0), tostring(0x1C);

test('a raise: offered in the box; Accept: Enter (the cursor starts on Yes); only while its menu has the focus', function ()
    fresh();
    status, open, focus = 2, true, 'dead';
    ko.tick();
    eq(ko.offered(), false, 'no raise yet');
    raising, focus = true, 'resynus';
    ko.tick();
    eq(ko.offered(), true, 'offered');
    eq(ko.ask(), ko.ASK, 'asks revival');
    focus = 'comyn';
    eq(ko.answer(true), false, 'another menu has the focus: not answered');
    eq(#taps, 0, 'no key');
    focus = 'resynus';
    eq(ko.home(), false, 'Return to Home Point: the K.O. menu hasn\'t the focus');
    eq(ko.answer(true), true, 'accepted');
    eq(ko.offered(), false, 'asked no more');
    eq(ko.answer(false), false, 'answered once');
    frames(3);
    eq(table.concat(taps, ','), ENTER, 'Enter only');
    -- raised: the menus close
    raising, open, status, focus = false, false, 0, '';
    ko.tick();
    eq(wins.open.ko, nil, 'gone');
    eq(ko.raise, nil, 'forgotten');
end);

test('Decline: Down then Enter; the plain box after; a second raise asks again; the cursor followed', function ()
    fresh();
    status, open, focus, raising = 2, true, 'resynus', true;
    ko.tick();
    eq(ko.answer(false), true, 'declined');
    frames(1);
    eq(table.concat(taps, ','), DOWN, 'Down first');
    frames(1);
    eq(table.concat(taps, ','), DOWN .. ',' .. ENTER, 'then Enter, a step later');
    raising, focus = false, 'dead';
    ko.tick();
    eq(ko.offered(), false, 'the plain box');
    eq(wins.open.ko, true, 'still up');
    -- a second offer; the player moved the game's cursor to No first
    taps = {};
    raising, focus = true, 'resynus';
    ko.tick();
    eq(ko.offered(), true, 'asked again');
    ko.cursorKey(1);
    eq(ko.raise.cursor, ko.NO, 'followed to No');
    ko.cursorKey(1);
    eq(ko.raise.cursor, ko.YES, 'round to Yes');
    ko.cursorKey(-1);
    eq(ko.answer(true), true);
    frames(3);
    eq(table.concat(taps, ','), UP .. ',' .. ENTER, 'Up to Yes, then Enter');
end);

test('the focus lost mid-answer: no more keys; a tractor asks as one; XIHQ off: the game\'s menu', function ()
    fresh();
    status, open, focus, raising = 2, true, 'resynus', true;
    ko.tick();
    ko.answer(false);
    frames(1);
    focus = 'inline';
    frames(2);
    eq(table.concat(taps, ','), DOWN, 'no Enter for the chat line');
    eq(ko.offered(), true, 'asked again');
    raising, focus = false, 'dead';
    ko.tick();
    -- the server's packet (0x0F9: 0x0A u16, 1 Raise, 2 Tractor), sent twice, then its menu
    local function res(t) return { id = 0x0F9, data = ('\0'):rep(0x0A) .. string.char(t, 0) }; end
    ko.packet_in(res(1)); ko.packet_in(res(1));
    eq(ko.kind, 'raise', 'a raise');
    raising, focus = true, 'resynus';
    ko.tick();
    eq(ko.ask(), ko.ASK, 'asks revival');
    eq(ko.def.h, ko.H_RAISE, 'the box grown');
    raising, focus = false, 'dead';
    ko.tick();
    eq(ko.def.h, ko.H, 'back to its size');
    ko.packet_in(res(2)); ko.packet_in(res(2));
    raising, focus = true, 'resynus';
    ko.tick();
    eq(ko.ask(), ko.ASK_TRACTOR, 'tractor');
    ko.packet_in(res(0));
    eq(ko.ask(), ko.ASK, 'the plain menu again: nothing said of a tractor');
    ko.enabled = false;
    eq(ko.offered(), false, 'classic: not asked');
    eq(ko.up(), false, 'classic: the game\'s');
end);

-- an action on you (statuses.actions' shape): category, its id, actor, targets
local function acted(cat, id, actor, target)
    act = { actor = actor, category = cat, param = id, targets = { { id = target or 100, results = {} } } };
    ko.packet_in({ id = 0x028, data = 'x' });
end

test('who offers it: the cast just before, named; a GM\'s (none) or an old one: Accept revival?', function ()
    fresh();
    status, open, focus = 2, true, 'dead';
    ko.tick();
    acted(4, 1, 200);           -- a Cure: not a raise
    acted(4, 140, 200, 999);    -- on someone else
    acted(4, 140, 100);         -- your own
    eq(ko.cast, nil, 'none of those');
    acted(4, 140, 200);
    ko.packet_in({ id = 0x0F9, data = ('\0'):rep(0x0A) .. string.char(1, 0) });
    raising, focus = true, 'resynus';
    ko.tick();
    eq(ko.ask(), 'Petpal wishes to cast Raise III on you.', 'named');
    raising, focus = false, 'dead';
    ko.tick();
    -- a GM's !raise: no cast before it
    raising, focus = true, 'resynus';
    ko.tick();
    eq(ko.ask(), ko.ASK, 'unnamed');
    raising, focus = false, 'dead';
    ko.tick();
    -- one too long before
    acted(4, 140, 200);
    clock = clock + ko.WITHIN + 1;
    raising, focus = true, 'resynus';
    ko.tick();
    eq(ko.ask(), ko.ASK, 'too old');
    raising, focus = false, 'dead';
    ko.tick();
    -- a tractor, and an item
    acted(4, 264, 200);
    ko.packet_in({ id = 0x0F9, data = ('\0'):rep(0x0A) .. string.char(2, 0) });
    raising, focus = true, 'resynus';
    ko.tick();
    eq(ko.ask(), 'Petpal wishes to cast Tractor on you.', 'tractor');
    raising, focus = false, 'dead';
    ko.tick();
    acted(5, 4321, 200);
    ko.packet_in({ id = 0x0F9, data = ('\0'):rep(0x0A) .. string.char(1, 0) });
    raising, focus = true, 'resynus';
    ko.tick();
    eq(ko.ask(), 'Petpal wishes to use Scroll of Raise on you.', 'an item');
    raising, focus = false, 'dead';
    ko.tick();
    -- the offer before the cast's packet
    raising, focus = true, 'resynus';
    ko.tick();
    eq(ko.ask(), ko.ASK, 'not yet');
    acted(4, 140, 200);
    eq(ko.ask(), 'Petpal wishes to cast Raise III on you.', 'named after');
    -- standing: nothing noted
    raising, open, status, focus = false, false, 0, '';
    ko.tick();
    acted(4, 140, 200);
    eq(ko.cast, nil, 'not K.O.: not noted');
end);

return results;
