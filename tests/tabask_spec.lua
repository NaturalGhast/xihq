-- Tests for the one-time "Tab targeting" prompt (modules/ui/tabask and its window): asked once a character (so
-- once after updating too) with what's set now, OK saves the ticks, Settings... opens Party & Targeting, closing
-- leaves things as they were, it waits its turn behind the other load prompts, every control takes the pad. And
-- the pad's D-pad goes through the fallback list as Tab does.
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
setmetatable(_G, { __index = function (_, k) if type(k) == 'string' and k:match('^ImGui') then return 1; end end });
package.loaded['imgui'] = setmetatable({
    GetWindowDrawList = function () return setmetatable({}, { __index = function () return function () end; end }); end,
}, { __index = function () return function () return false; end; end });

-- widgets: what's drawn, and clicks on request
local drawn, click = {}, {};
package.loaded['modules.ui.widgets'] = {
    text = function () end, wrap = function (t) return { t }; end,
    toggle = function (id, _, on) drawn[#drawn + 1] = id; if click[id] then return not on; end return on; end,
    button = function (id) drawn[#drawn + 1] = id; return click[id] == true; end,
};
package.loaded['modules.ui.theme'] = { C = setmetatable({}, { __index = function () return { 1, 1, 1 }; end }) };
package.loaded['modules.pad.nav'] = { go = function (id) _G.__navTo = id; end };

local prompts = require('modules.ui.prompts');
local ask = require('modules.ui.tabask');
local win = require('modules.ui.windows.tabask');

local wm = { defs = {}, open_ = {} };
function wm.register(def) wm.defs[def.id] = def; end
function wm.isOpen(id) return wm.open_[id] == true; end
function wm.open(id) wm.open_[id] = true; end
function wm.close(id) wm.open_[id] = nil; end
function wm.state() return {}; end
win.register(wm);

local u, saves, opened;
local others = {};   -- the other prompts asking
for id in pairs(prompts.asking) do
    if id ~= 'tab' then prompts.asking[id] = function () return others[id] == true; end end
end
local function fresh(settings)
    u = settings or {};
    saves, opened = 0, 0;
    ask.reset();
    ask.settings = function () return u; end
    ask.save = function () saves = saves + 1; end
    ask.openSettings = function () opened = opened + 1; end
    ask.keyNames = function () return 'Tab', 'Ctrl+Tab'; end
    wm.open_ = {};
    others = {};
    prompts.settled, prompts.off = true, false;
    _G.__navTo = nil;
end
-- one frame, as xihq.lua runs it
local function frame()
    ask.tick(prompts.ready('tab'));
    win.sync();
end
local function drawWin()
    drawn = {};
    win.def.draw({ x = 0, y = 0, w = 400, s = 1 });
end

test('a new character: asked once settled, with the defaults; OK saves them and it never comes back', function ()
    fresh();
    prompts.settled = false;
    frame();
    eq(ask.asking, nil, 'not before settled in the world');
    prompts.settled = true;
    frame();
    eq(ask.asking ~= nil, true, 'asking');
    eq(wm.isOpen('tabask'), true, 'shown'); eq(win.def.visible(), true);
    eq(_G.__navTo, 'tabask', 'the pad goes to it');
    eq(ask.asking.a.mob, true, 'Tab: monsters'); eq(ask.asking.a.npc, false);
    eq(ask.asking.b.npc, true, 'the second filter: everything'); eq(ask.asking.fallback, true);
    click = { ['##tabask_ok'] = true };
    drawWin();
    click = {};
    eq(ask.asking, nil, 'answered'); eq(wm.isOpen('tabask'), false, 'closed');
    eq(u.tab_asked, true, 'asked'); eq(u.tab_a_mob, true); eq(u.tab_a_npc, false); eq(u.tab_b_player, true);
    eq(u.tab_fallback, true); eq(saves, 1, 'saved');
    frame(); frame();
    eq(ask.asking, nil, 'never again');
end);

test('the choices: ticks changed in it are what OK saves', function ()
    fresh();
    frame();
    click = { ['##tabask_a_npc'] = true, ['##tabask_b_object'] = true, ['##tabask_fallback'] = true };
    drawWin();
    click = {};
    eq(ask.asking.a.npc, true, 'NPCs ticked for Tab'); eq(ask.asking.b.object, false, 'objects off for the second');
    eq(ask.asking.fallback, false, 'fallback off');
    eq(u.tab_a_npc, nil, 'not saved before OK');
    click = { ['##tabask_ok'] = true };
    drawWin();
    click = {};
    eq(u.tab_a_npc, true); eq(u.tab_a_mob, true); eq(u.tab_b_object, false); eq(u.tab_fallback, false);
    eq(u.tab_asked, true);
end);

test('an existing character (updating): asked once, showing what it has set now', function ()
    fresh({ tab_target = true, tab_a_mob = true, tab_a_player = true, tab_b_pet = false, tab_fallback = false });
    frame();
    eq(ask.asking ~= nil, true, 'asked once after updating (no tab_asked yet)');
    eq(ask.asking.a.player, true, 'its own Tab filter'); eq(ask.asking.b.pet, false, 'its second filter');
    eq(ask.asking.fallback, false, 'its fallback setting');
    click = { ['##tabask_ok'] = true }; drawWin(); click = {};
    eq(u.tab_a_player, true, 'kept'); eq(u.tab_b_pet, false, 'kept'); eq(u.tab_asked, true);
    fresh({ tab_asked = true });
    frame();
    eq(ask.asking, nil, 'answered before: never');
end);

test('Settings...: saved, and Party & Targeting opened; closing it (X, Esc, B) leaves things as they were', function ()
    fresh();
    frame();
    click = { ['##tabask_a_npc'] = true }; drawWin(); click = {};
    click = { ['##tabask_settings'] = true }; drawWin(); click = {};
    eq(opened, 1, 'Settings opened'); eq(u.tab_a_npc, true, 'saved'); eq(u.tab_asked, true);
    fresh();
    frame();
    click = { ['##tabask_a_npc'] = true }; drawWin(); click = {};
    wm.close('tabask');   -- the X, Esc or B
    frame();
    eq(ask.asking, nil, 'gone'); eq(u.tab_asked, true, 'not asked again');
    eq(u.tab_a_npc, nil, 'nothing changed'); eq(opened, 0);
end);

test('one at a time: behind the other load prompts, its question kept; back once they are answered', function ()
    fresh();
    others.confirm = true;
    frame();
    eq(ask.asking, nil, 'not asked while the Confirm question is up');
    others.confirm = false;
    frame();
    eq(wm.isOpen('tabask'), true, 'then it');
    others.pad = true;   -- "Gamepad detected" comes up meanwhile
    frame();
    eq(wm.isOpen('tabask'), false, 'hidden behind it');
    eq(ask.asking ~= nil, true, 'its question kept'); eq(u.tab_asked, nil, 'not answered');
    others.pad = false;
    frame();
    eq(wm.isOpen('tabask'), true, 'back');
    prompts.settled = false;   -- logging out
    frame();
    eq(wm.isOpen('tabask'), false, 'hidden'); eq(u.tab_asked, nil, 'not answered');
end);

test('every control is drawn as one the pad can reach; the keys shown are the binds', function ()
    fresh();
    local heads = {};
    package.loaded['modules.ui.widgets'].text = function (_, _, _, t) heads[#heads + 1] = t; end
    ask.keyNames = function () return 'D-pad Left / D-pad Right', 'LB + D-pad Left / LB + D-pad Right'; end
    frame();
    drawWin();
    eq(#drawn, 15, '12 filter ticks, the fallback, OK and Settings...');
    local seen = {};
    for _, id in ipairs(drawn) do eq(seen[id], nil, 'unique: ' .. id); seen[id] = true; end
    eq(heads[1], 'D-pad Left / D-pad Right goes through', 'the pad names in gamepad mode');
    eq(heads[2], 'LB + D-pad Left / LB + D-pad Right goes through');
    package.loaded['modules.ui.widgets'].text = function () end;
end);

test('the pad: D-pad left / right goes through the fallback list as Tab does', function ()
    _G.AshitaCore = { GetMemoryManager = function () return { GetEntity = function () return {
        GetName = function () return 'Someone'; end }; end }; end };
    local cur = 0;
    local tg = {
        camera = function () return nil; end, myIndex = function () return 1; end,
        current = function () return cur; end, set = function (i) cur = i; end,
        nextIn = require('modules.targeting.init').nextIn, people = function () return {}; end,
        tabList = function () return {}; end,   -- Tab's filter: nobody (a town, monsters only)
        cycleList = function (which) return { { index = 40 }, { index = 41 } }, which == 'a' and 'b' or 'a'; end,
    };
    local wire = require('modules.pad.wire');
    wire.with({ targeting = tg });
    eq(wire.step(1, 'a'), 40, 'the fallback list'); eq(wire.step(1, 'a'), 41);
end);

return results;
