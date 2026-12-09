-- Tests for modules/ui/hideall (Ctrl+Z: all of XIHQ hidden for a screenshot) and what it does to modules/ui's
-- windows: hidden and shown, the line said, the hint's few seconds, not saved, shown again when XIHQ is needed.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['modules.ui.hideall'] = nil;
local hide = require('modules.ui.hideall');
local said, now = {}, 10;
hide.say = function (m) said[#said + 1] = m; end
hide.clock = function () return now; end

test('starts shown (nothing is saved: a reload shows everything)', function ()
    eq(hide.hidden, false);
end);

test('toggle: hidden with a line saying how back, then shown', function ()
    said = {};
    eq(hide.toggle(), true);
    eq(hide.hidden, true);
    eq(said[1], 'XI:HQ UI hidden (Ctrl+Z to show)');
    eq(hide.toggle(), true);
    eq(hide.hidden, false);
    eq(said[2], 'XI:HQ UI shown.');
end);

test('the key named as bound', function ()
    said = {};
    local was = hide.keyName;
    hide.keyName = function () return 'Ctrl+K'; end
    hide.set(true);
    eq(said[1], 'XI:HQ UI hidden (Ctrl+K to show)');
    hide.set(false, true);
    hide.keyName = was;
end);

test('set: no change says nothing; quiet says nothing', function ()
    said = {};
    eq(hide.set(false), false, 'already shown');
    eq(hide.set(true, true), true);
    eq(#said, 0, 'quiet');
    eq(hide.set(true), false, 'already hidden');
    eq(#said, 0);
    eq(hide.show(), true, 'show: it was hidden');
    eq(hide.show(), false, 'show: it was not');
end);

test('the hint: full for its first seconds, fading over the last half second, gone after', function ()
    now = 10;
    hide.set(true, true);
    eq(hide.hint(), 1);
    now = 12;
    eq(hide.hint(), 1);
    now = 12.75;
    eq(hide.hint(), 0.5);
    now = 13;
    eq(hide.hint(), 0);
    hide.set(false, true);
    eq(hide.hint(), 0, 'shown: none');
end);

test('tick: shown again when something needs XIHQ, left alone otherwise', function ()
    hide.set(true, true);
    eq(hide.tick(nil), false);
    eq(hide.hidden, true);
    said = {};
    eq(hide.tick('the chat'), true);
    eq(hide.hidden, false);
    eq(said[1], 'XI:HQ UI shown.');
    eq(hide.tick('the chat'), false, 'shown: nothing to do');
end);

hide.set(false, true);
return results;
