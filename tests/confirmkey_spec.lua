-- Tests for "Use Confirm keybind" (modules/ui/confirmask): asked once, the answer kept, and whether a target's
-- Enter is Confirm's rather than chat's.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

local ask = require('modules.ui.confirmask');
local u, saves, rebuilds;
local function reset()
    u = { confirm_target = false, confirm_asked = false };
    saves, rebuilds = 0, 0;
    ask.reset();
    ask.settings = function () return u; end
    ask.save = function () saves = saves + 1; end
    ask.rebuild = function () rebuilds = rebuilds + 1; end
    ask.keyName = function () return 'Enter'; end
end

test('asked once, when free; Yes turns it on, remembered', function ()
    reset();
    ask.tick(false);
    eq(ask.asking, nil, 'not while busy');
    ask.tick(true);
    eq(ask.asking ~= nil, true, 'asking');
    eq(ask.question(), 'Use Enter to interact with your target?', 'the question');
    ask.answer(true);
    eq(u.confirm_target, true, 'on'); eq(u.confirm_asked, true, 'asked');
    eq(saves, 1, 'saved'); eq(rebuilds, 1, 'keys rebuilt');
    ask.tick(true);
    eq(ask.asking, nil, 'never again');
end);

test('No (or closed) keeps it off, asked', function ()
    reset();
    ask.tick(true);
    ask.answer(false);
    eq(u.confirm_target, false, 'off'); eq(u.confirm_asked, true, 'asked');
    ask.tick(true);
    eq(ask.asking, nil, 'never again');
end);

test('the question names the Confirm key as bound', function ()
    reset();
    ask.keyName = function () return 'Num 0'; end
    eq(ask.question(), 'Use Num 0 to interact with your target?');
end);

test("a target's Enter is Confirm's only with the setting on and Confirm on Enter", function ()
    eq(ask.onEnter({ confirm_target = true }, 0x1C), true, 'Enter');
    eq(ask.onEnter({ confirm_target = true }, 0x9C), true, 'the number pad\'s Enter');
    eq(ask.onEnter({ confirm_target = true }, 0x21), false, 'rebound to F: Enter stays chat\'s');
    eq(ask.onEnter({ confirm_target = false }, 0x1C), false, 'off');
    eq(ask.onEnter(nil, 0x1C), false, 'no settings');
end);

test('in the load\'s prompts, after the welcome and before XIUI\'s', function ()
    local prompts = require('modules.ui.prompts');
    local order = table.concat(prompts.ORDER, ' ');
    eq(order, 'others binds unsupported welcome confirm xiui pad tab rclick menugap', 'order');
end);

test('Confirm put on a key in Keybinds turns it on (the prompt goes); cleared or another control: nothing', function ()
    reset();
    local keys = require('modules.keys.init');
    local settings = { enabled = true, preset = 'game', turn_rate = 180, binds = {} };
    keys.init(settings, function () end);
    local wasBound = keys.bound;
    keys.bound = ask.bound;
    eq(ask.note(), 'menus only (Party & Targeting)', 'off: Keybinds says so');
    ask.tick(true);
    eq(ask.asking ~= nil, true, 'the prompt up');
    keys.assign('confirm', 0);
    eq(u.confirm_target, false, 'cleared: still off');
    keys.assign('win_map', 0x32);
    eq(u.confirm_target, false, 'another control: still off');
    keys.assign('confirm', 0x1C);   -- Enter, picked in Keybinds
    eq(u.confirm_target, true, 'Confirm on Enter: on');
    eq(u.confirm_asked, true, 'never asked again');
    eq(ask.asking, nil, 'the prompt gone');
    eq(saves, 1, 'saved');
    eq(ask.onEnter(u, keys.keyFor('confirm')), true, "a target's Enter is Confirm's, not chat's");
    eq(ask.note(), 'acts on your target', 'on: Keybinds says so');
    keys.assign('confirm', 0x21);   -- moved to F
    eq(saves, 1, 'already on: nothing more');
    eq(ask.onEnter(u, keys.keyFor('confirm')), false, 'Confirm on F: Enter on a target is chat\'s again');
    u.confirm_target = false;   -- turned off in Party & Targeting stays off
    eq(ask.note(), 'menus only (Party & Targeting)', 'off again');
    keys.bound = wasBound;
end);

test('settings from before: a Confirm key you picked (Enter) turns it on, once; the default Enter or a No does not', function ()
    -- picked in Keybinds (the tester's: Confirm on Enter, chosen), the setting off
    local s = { ui = { confirm_target = false, confirm_asked = true }, keys = { binds = { confirm = 0x1C, win_inventory = 0x217 } } };
    eq(ask.migrate(s), true, 'turned on');
    eq(s.ui.confirm_target, true, 'on');
    eq(s.ui.confirm_migrated, true, 'once');
    s.ui.confirm_target = false;   -- turned off again by you afterwards
    eq(ask.migrate(s), false, 'never again');
    eq(s.ui.confirm_target, false, 'stays off');
    -- never picked: Confirm on its default Enter (no bind of yours)
    s = { ui = { confirm_target = false, confirm_asked = true }, keys = { binds = { win_inventory = 0x217 } } };
    eq(ask.migrate(s), false, 'the default Enter: left as it was');
    eq(s.ui.confirm_target, false, 'off');
    -- cleared (0): nothing
    s = { ui = { confirm_target = false }, keys = { binds = { confirm = 0 } } };
    eq(ask.migrate(s), false, 'Confirm cleared');
    -- already on: nothing to do
    s = { ui = { confirm_target = true }, keys = { binds = { confirm = 0x1C } } };
    eq(ask.migrate(s), false, 'already on');
    eq(ask.migrate(nil), false, 'no settings');
end);

return results;
