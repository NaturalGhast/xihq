-- Tests for the load's prompts' guard (modules/ui/prompts): none asks or shows until the player is settled in the
-- world, none at logout (the settings switch to the defaults, never answered), between zones or while unloading;
-- a prompt held back keeps its question, unanswered.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['imgui'] = setmetatable({}, { __index = function () return function () return false; end; end });
package.loaded['modules.ui.prompts'] = nil;
local p = require('modules.ui.prompts');
local ask = require('modules.ui.confirmask');
local win = require('modules.ui.windows.confirmask');

local clock, free = 0, false;
p.now = function () return clock; end
p.free = function () return free; end
local wm = { defs = {}, open_ = {} };
function wm.register(def) wm.defs[def.id] = def; end
function wm.isOpen(id) return wm.open_[id] == true; end
function wm.open(id) wm.open_[id] = true; end
function wm.close(id) wm.open_[id] = nil; end
function wm.state() return {}; end
win.register(wm);

local u;
local function fresh()
    clock, free = 0, false;
    p.off = false; p.reset();
    u = { confirm_target = false, confirm_asked = false };
    ask.reset();
    ask.settings = function () return u; end
    ask.save = function () end
    ask.rebuild = function () end
    wm.open_ = {};
end
-- one frame, as xihq.lua runs them
local function frame()
    p.tick();
    ask.tick(p.ready('confirm'));
    win.sync();
end

test('nothing asks until settled in the world for a few seconds', function ()
    fresh();
    frame();
    eq(ask.asking, nil, 'at the title screen / character select');
    free = true;
    frame();
    eq(p.settled, false, 'just in'); eq(ask.asking, nil, 'not at once');
    clock = clock + p.SETTLE + 0.5;
    frame();
    eq(p.settled, true); eq(ask.asking ~= nil, true, 'asks');
    eq(wm.isOpen('confirmask'), true, 'shown'); eq(win.def.visible(), true);
end);

test('logging out or a zone: the window goes, its question kept unanswered; back once settled', function ()
    fresh();
    free = true; frame(); clock = clock + p.SETTLE + 1; frame();
    eq(wm.isOpen('confirmask'), true, 'shown');
    free = false;   -- the logout box, the countdown, a zone-out
    frame();
    eq(wm.isOpen('confirmask'), false, 'hidden');
    eq(u.confirm_asked, false, 'not answered');
    eq(ask.asking ~= nil, true, 'still to ask');
    free = true; frame();
    eq(wm.isOpen('confirmask'), false, 'not straight back');
    clock = clock + p.SETTLE + 1; frame();
    eq(wm.isOpen('confirmask'), true, 'back once settled');
    ask.answer(true);
    frame();
    eq(wm.isOpen('confirmask'), false, 'answered: gone');
    clock = clock + 100; frame();
    eq(ask.asking, nil, 'never again');
end);

test('logout: the settings switch to the defaults (never answered) while still in the world: nothing shows', function ()
    fresh();
    u.confirm_asked = true;   -- this character answered
    free = true; frame(); clock = clock + p.SETTLE + 1; frame();
    eq(ask.asking, nil, 'answered');
    -- Ashita's settings callback at logout: the defaults
    u = { confirm_target = false, confirm_asked = false };
    ask.reset(); p.reset();
    frame();
    eq(wm.isOpen('confirmask'), false, 'not shown');
    clock = clock + 1; free = false; frame();   -- then the game leaves the world
    clock = clock + p.SETTLE + 1; frame();
    eq(wm.isOpen('confirmask'), false, 'never shown');
    eq(u.confirm_asked, false, 'nothing answered for the defaults');
end);

test('unloading: every prompt window closed, unanswered, and none shows again', function ()
    fresh();
    free = true; frame(); clock = clock + p.SETTLE + 1; frame();
    eq(wm.isOpen('confirmask'), true, 'shown');
    wm.open_.xiuiimport, wm.open_.welcome = true, true;
    p.unload(wm);
    eq(wm.isOpen('confirmask'), false); eq(wm.isOpen('xiuiimport'), false); eq(wm.isOpen('welcome'), false);
    eq(u.confirm_asked, false, 'not answered');
    clock = clock + 100; frame();
    eq(wm.isOpen('confirmask'), false, 'not again');
    eq(p.mayShow('confirm'), false);
    p.off = false;
end);

test('every self-raised prompt is listed with its window', function ()
    eq(#p.ORDER, #p.WINDOWS, 'one window each');
    for _, id in ipairs(p.ORDER) do eq(type(p.asking[id]), 'function', id .. ': asking'); end
end);

return results;
