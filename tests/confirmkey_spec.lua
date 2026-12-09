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
    eq(order, 'others unsupported welcome confirm xiui pad', 'order');
end);

return results;
