-- The talk box's page closes when the game lets it go some other way than an advance XIHQ saw
-- (modules/ui/windows/talk.lua: M.visible). Run with: .venv\Scripts\python.exe tests\run.py
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['lib.debug'] = package.loaded['lib.debug'] or { on = false, log = function () end };
package.loaded['imgui'] = package.loaded['imgui'] or setmetatable({}, { __index = function () return function () end; end });
-- (each spec runs in its own Lua: what talk.lua leans on, stood in for)
local function loose(t) return setmetatable(t or {}, { __index = function () return function () end; end }); end
for _, name in ipairs({ 'lib.gamestate', 'lib.eventmsg', 'lib.nativehide', 'modules.ui.balloon' }) do
    package.loaded[name] = package.loaded[name] or loose();
end
package.loaded['modules.ui.windows.choice'] = package.loaded['modules.ui.windows.choice'] or { MENU = 'query' };
local talk = require('modules.ui.windows.talk');
local clock, inEvent, menu = 100, true, 'rem4li2';
local saved = { now = talk.now, inEvent = talk.inEvent, menu = talk.menu, S = talk.S, q = talk.choice.q };
local function setup()
    clock, inEvent, menu = 100, true, 'rem4li2';
    talk.now = function () return clock; end
    talk.inEvent = function () return inEvent; end
    talk.menu = function () return menu; end
    talk.S = { enabled = true };
    talk.choice.q = nil;
    talk.page = nil;
    talk.add('Kieran', {}, 'Farewell.', true);   -- waited on
end
local function restore()
    talk.now, talk.inEvent, talk.menu, talk.S, talk.choice.q = saved.now, saved.inEvent, saved.menu, saved.S, saved.q;
    talk.page = nil;
end
-- frames of 1/20 s for secs seconds; true while the box stayed up all along
local function run(secs)
    local up = true;
    for _ = 1, math.floor(secs * 20 + 0.5) do
        clock = clock + 0.05;
        up = talk.visible() and up;
    end
    return up;
end

test('talk close: the event ends with the line still waited on (Esc in the game): gone 0.5 s on', function ()
    setup();
    eq(run(3), true, 'up while the game waits on it, however long');
    inEvent, menu = false, '';
    eq(run(0.4), true, 'not at once (the event flag between parts)');
    eq(run(0.2), false, 'gone');
    eq(talk.page, nil, 'dropped');
    restore();
end);

test('talk close: the game\'s talk window gone mid-event, the line unchanged: gone after 1 s', function ()
    setup();
    eq(run(0.5), true, 'up');
    menu = '';
    eq(run(0.9), true, 'not yet');
    eq(run(0.2), false, 'gone');
    restore();
end);

test('talk close: back within the second: kept; a choice or the map counts as the game\'s talk window', function ()
    setup();
    eq(run(0.2), true);
    menu = '';
    eq(run(0.7), true);
    menu = 'rem4line';
    eq(run(0.1), true, 'back');
    menu = '';
    eq(run(0.9), true, 'counted afresh');
    menu = 'query';
    eq(run(3), true, 'the game asking');
    menu = 'mapframe';
    eq(run(3), true, 'its map');
    menu = '';
    talk.choice.q = { question = 'Where to?', list = {}, cursor = 1 };
    eq(run(3), true, 'XIHQ\'s choice');
    restore();
end);

test('talk close: a talk window never seen for the page (can\'t tell): only the event\'s end closes it', function ()
    setup();
    menu = '';
    eq(run(3), true, 'kept in the event');
    talk.menu = function () error('no menu'); end
    eq(run(3), true, 'the menu unreadable: kept');
    inEvent = false;
    eq(run(0.6), false, 'the event over: gone');
    restore();
end);

test('talk close: one advanced as before still goes 0.6 s after', function ()
    setup();
    eq(run(0.3), true);
    talk.enterPressed();
    eq(run(0.5), true, 'fading');
    eq(run(0.2), false, 'gone');
    restore();
end);

return results;
