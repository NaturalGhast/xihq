-- Tests for K.O.: XIHQ's box in place of the game's "dead" menu (modules/ui/windows/ko): when it's up, the
-- time left, Return to Home Point (Enter for the game's K.O. menu, only while it has the focus).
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
local ko = require('modules.ui.windows.ko');

-- the game and the windows, stood in for
local clock, status, open, focus, taps;
local wins;
local function fresh()
    clock, status, open, focus, taps = 1000, 0, false, '', {};
    wins = { open = {} };
    ko.now = function () return clock; end
    ko.status = function () return status; end
    ko.open = function () return open; end
    ko.focus = function () return focus; end
    ko.tap = function (k) taps[#taps + 1] = k; end
    ko.wm = {
        isOpen = function (id) return wins.open[id] == true; end,
        open = function (id) wins.open[id] = true; end,
        close = function (id) wins.open[id] = nil; end,
        state = function () return {}; end,
    };
    ko.fellAt, ko.wasDead, ko.seen, ko.enabled = nil, false, nil, true;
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

return results;
