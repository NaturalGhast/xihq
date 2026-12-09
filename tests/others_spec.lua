-- Tests for other add-ons that clash with XIHQ (modules/others) and the prompt about them.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

-- ---------------------------------------------------------------- a stand-in Ashita
local addons, plugins, ran, said, saves, now = {}, {}, {}, {}, 0, 100;
local function has(list, name)
    for i, n in ipairs(list) do if n:lower() == name:lower() then return i; end end
end
-- the commands do what Ashita would: the add-on or plugin is loaded or unloaded
local function run(cmd)
    ran[#ran + 1] = cmd;
    local verb, name = cmd:match('^/addon (%a+) (%S+)$');
    local list = addons;
    if not verb then verb, name = cmd:match('^/(%a+) (%S+)$'); list = plugins; end
    if verb == 'load' and not has(list, name) then list[#list + 1] = name; end
    if verb == 'unload' then local i = has(list, name); if i then table.remove(list, i); end end
end

local others = require('modules.others');
others.api.addons = function () return addons; end
others.api.plugins = function () return plugins; end
others.api.run = run;
others.api.clock = function () return now; end
-- Loads and unloads wait for later frames (others.flush, from tick). Here they run straight after the call that
-- asked for them, so each test reads what was run; the test of the waiting uses the raw calls.
local raw = { classic = others.classic, tick = others.tick, answer = others.answer, turnOff = others.turnOff };
for _, name in ipairs({ 'answer', 'classic', 'slash', 'turnOff', 'tick' }) do
    local fn = others[name];
    others[name] = function (...) local r = { fn(...) }; others.flush(true); return unpack(r); end
end

local S;
local function fresh(prefs)
    addons = { 'distance', 'fps', 'XIUI', 'xiris', 'Gambits', 'checker', 'hcicons', 'timestamp' };
    plugins = { 'addons', 'thirdparty', 'Minimap', 'Nameplate', 'screenshot' };
    ran, said, saves, now = {}, {}, 0, 100;
    S = { classic = false, ui = { enabled = true }, others = prefs or { ask = true, always = false } };
    others.init(S, function () saves = saves + 1; end, function (m) said[#said + 1] = m; end);
end
local function labels(list)
    local t = {};
    for i, c in ipairs(list or {}) do t[i] = c.label; end
    return table.concat(t, ',');
end
local function later(sec) now = now + sec; others.tick(); end

-- ---------------------------------------------------------------- what clashes
test('the list: XIUI, Minimap and the add-ons that draw what XIHQ draws; not the ones that do not', function ()
    local want = { ['addon:xiui'] = true, ['plugin:minimap'] = true, ['addon:tparty'] = true, ['addon:distance'] = true,
        ['addon:cleancs'] = true, ['addon:xicamera'] = true, ['addon:balloon'] = true };
    local not_ = { 'nameplate', 'hcicons', 'timestamp', 'checker', 'gambits', 'servermenu', 'xiris', 'fps', 'move',
        'chains', 'mobdb', 'drawdistance', 'allmaps', 'crystalboy', 'tetramaster', 'squadpass' };
    local inList = {};
    for _, c in ipairs(others.LIST) do
        inList[c.name] = true;
        assert(c.kind == 'addon' or c.kind == 'plugin', c.name .. ': kind');
        assert(c.label and c.why and c.why ~= '', c.name .. ': label and why');
        eq(c.name, c.name:lower(), 'names in lower case');
    end
    for k in pairs(want) do assert(inList[k:match(':(.+)')], k .. ' listed'); end
    for _, n in ipairs(not_) do assert(not inList[n], n .. ' not listed'); end
end);

test('what is loaded: found in any case, with the name Ashita has', function ()
    fresh();
    local found = others.loaded();
    eq(labels(found), 'XIUI,distance,Minimap');
    eq(found[1].name, 'XIUI');
    eq(others.command(found[1], false), '/addon unload XIUI');
    eq(others.command(found[3], true), '/load Minimap');
end);

test('Balloon: turned off at load with the rest while XIHQ\'s talk box is on; left alone with it off', function ()
    fresh({ ask = true, always = true });
    addons[#addons + 1] = 'balloon';
    others.tick(true);
    local line = said[#said] or '';
    assert(line:find('Turning off XIUI, distance, Balloon.', 1, true), line);
    assert(has(ran, '/addon unload balloon'), 'unloaded');

    fresh({ ask = true, always = true });
    addons[#addons + 1] = 'balloon';
    S.ui.talk = false;
    others.tick(true);
    eq(has(ran, '/addon unload balloon'), nil, 'XIHQ\'s talk box off: Balloon is the player\'s');
    eq(labels(others.loaded()):find('Balloon', 1, true), nil, 'not counted as clashing');
    eq(has(addons, 'balloon') ~= nil, true, 'still loaded');
end);

-- ---------------------------------------------------------------- asking
test('loaded beside XIHQ: asked about; nothing is unloaded until answered', function ()
    fresh();
    others.tick();
    eq(labels(others.asking), 'XIUI,distance,Minimap');
    others.flush(true);
    eq(#ran, 0, 'nothing run');
end);

test('not asked in classic mode, nor with XIHQ\'s windows off', function ()
    fresh();
    S.classic = true;
    others.tick();
    eq(others.asking, nil, 'classic');
    S.classic = false;
    S.ui.enabled = false;
    later(5);
    eq(others.asking, nil, 'windows off');
end);

test('"Turn them off": each unloaded the way Ashita unloads it, and not asked about again', function ()
    fresh();
    others.tick();
    others.answer(true, false, false);
    others.flush(true);
    eq(table.concat(ran, ';'), '/addon unload XIUI;/addon unload distance', 'add-ons only');
    eq(others.asking, nil);
    eq(has(addons, 'xiui'), nil, 'XIUI gone');
    eq(has(plugins, 'minimap') ~= nil, true, 'Minimap left loaded: XIHQ never unloads a plugin');
    local line = table.concat(said, ' | ');
    assert(line:find('Minimap left loaded', 1, true) and line:find('/load minimap', 1, true), line);
    assert(line:find('Turning off XIUI, distance.', 1, true), line);
    later(5); later(20);
    eq(others.asking, nil, 'not asked again');
    eq(S.others.always, false, 'always not set');
    eq(saves, 1);
end);

test('an unload not done yet is not asked about again', function ()
    fresh();
    others.tick();
    others.api.run = function (cmd) ran[#ran + 1] = cmd; end   -- Ashita is slow: still loaded
    others.answer(true, false, false);
    later(3);
    eq(others.asking, nil, 'given time');
    others.api.run = run;
end);

test('"Keep them": not asked again while XIHQ is loaded, asked again on the next load', function ()
    fresh();
    others.tick();
    others.answer(false, false, false);
    others.flush(true);
    eq(#ran, 0, 'nothing unloaded');
    later(5);
    eq(others.asking, nil, 'kept');
    others.init(S, function () end, function () end);   -- the next load
    others.tick();
    eq(labels(others.asking), 'XIUI,distance,Minimap');
end);

test('"Don\'t ask again": not asked on later loads', function ()
    fresh();
    others.tick();
    others.answer(false, true, false);
    eq(S.others.ask, false);
    others.init(S, function () end, function () end);
    others.tick();
    eq(others.asking, nil);
    others.flush(true);
    eq(#ran, 0);
end);

test('"Always turn them off": saved, and on the next load they are turned off without asking', function ()
    fresh();
    others.tick();
    others.answer(true, false, true);
    eq(S.others.always, true);
    -- the next launch: the startup script loads them again, then XIHQ
    addons[#addons + 1] = 'xiui';
    plugins[#plugins + 1] = 'minimap';
    others.init(S, function () end, function (m) said[#said + 1] = m; end);
    ran = {};
    others.tick();
    eq(others.asking, nil, 'not asked');
    others.flush(true);
    eq(table.concat(ran, ';'), '/addon unload xiui', 'the plugin left loaded');
end);

test('loaded after XIHQ (a later line of the startup script): asked about then', function ()
    fresh();
    addons, plugins = { 'fps' }, { 'addons' };
    others.tick();
    eq(others.asking, nil);
    addons[#addons + 1] = 'xiui';
    later(1);
    eq(others.asking, nil, 'looked at every few seconds');
    later(2);
    eq(labels(others.asking), 'XIUI');
    plugins[#plugins + 1] = 'minimap';
    later(3);
    eq(labels(others.asking), 'XIUI,Minimap', 'added to the same prompt');
end);

test('turned off, then loaded again by hand: the player wants it, so it is kept', function ()
    fresh();
    others.tick();
    others.answer(true, false, false);
    later(20);
    run('/addon load xiui');
    ran = {};
    later(3);
    eq(others.asking, nil, 'not asked');
    eq(#ran, 0, 'not unloaded');
    S.classic = true; others.classic(true);
    S.classic = false; others.classic(false);
    later(3); later(20);
    eq(#ran, 0, 'classic mode on and off: still the player\'s');
end);

-- ---------------------------------------------------------------- classic mode and unloading
test('what XIHQ turned off stays off: classic mode, XIHQ on again and unloading load nothing', function ()
    fresh();
    others.tick();
    others.answer(true, false, false);
    later(20);
    ran = {};
    S.classic = true;
    others.classic(true);
    later(20);
    eq(#ran, 0, 'classic mode loads nothing');
    eq(has(addons, 'xiui'), nil, 'XIUI still off');
    eq(others.asking, nil, 'not asked in classic mode');
    S.classic = false;
    others.classic(false);
    later(3); later(20);
    eq(#ran, 0, 'XIHQ on again: nothing to turn off');
    eq(others.asking, nil, 'not asked');
    others.unload();
    eq(#ran, 0, 'unloading XIHQ loads nothing');
    -- XIHQ loaded again: they are not loaded, so nothing is asked or run
    fresh();
    addons = { 'fps', 'xiris' }; plugins = { 'addons', 'Nameplate' };
    others.tick();
    eq(others.asking, nil, 'reloaded: nothing to ask about');
    eq(#ran, 0, 'reloaded: nothing run');
end);

test('unloads go from later frames, GAP seconds apart, never inside the click (a tester\'s game went black)', function ()
    fresh();
    raw.tick();
    local wrapped = others.turnOff;
    others.turnOff = raw.turnOff;   -- (the answer's own unloads, unflushed)
    now = now + others.START;       -- (XIHQ loaded a while ago)
    raw.answer(true, false, false);
    others.turnOff = wrapped;
    eq(#ran, 0, 'nothing run inside the click');
    raw.tick();
    eq(#ran, 0, 'nor the next frame');
    local looked = 0;
    local realAddons = others.api.addons;
    others.api.addons = function () looked = looked + 1; return addons; end
    now = now + others.GAP; raw.tick();
    eq(table.concat(ran, ';'), '/addon unload XIUI', 'one, GAP after the click');
    raw.tick(); raw.tick();
    eq(#ran, 1, 'then nothing for a while');
    now = now + others.GAP - 0.01; raw.tick();
    eq(#ran, 1, 'not before GAP');
    now = now + 0.01; raw.tick();
    eq(table.concat(ran, ';'), '/addon unload XIUI;/addon unload distance', 'the next, GAP after');
    eq(looked, 0, "Ashita's lists not read while they go on");
    now = now + others.GAP; raw.tick();
    eq(#ran, 2, 'no more (the plugin left loaded)');
    eq(others.busy(), false);
    now = now + others.POLL; raw.tick();
    eq(looked > 0, true, 'looked at again after');
    others.api.addons = realAddons;
end);

test('none sooner than START seconds after XIHQ loads ("always", in the first frames)', function ()
    fresh({ ask = true, always = true });
    local wrapped = others.turnOff;
    others.turnOff = raw.turnOff;   -- (unflushed)
    raw.tick();
    others.turnOff = wrapped;
    eq(#ran, 0, 'the first frame: nothing');
    now = now + others.GAP; raw.tick();
    eq(#ran, 0, 'GAP in: still nothing');
    now = now + others.START - others.GAP; raw.tick();
    eq(table.concat(ran, ';'), '/addon unload XIUI', 'START in: the first');
    now = now + others.GAP; raw.tick();
    eq(table.concat(ran, ';'), '/addon unload XIUI;/addon unload distance');
end);

test('XIHQ unloading with an unload still waiting: dropped, never run inside the unload', function ()
    fresh();
    raw.tick();
    local wrapped = others.turnOff;
    others.turnOff = raw.turnOff;
    raw.answer(true, false, false);
    others.turnOff = wrapped;
    eq(#ran, 0, 'waiting');
    others.unload();
    eq(#ran, 0, 'dropped');
    eq(#others.pending, 0);
end);

test('nothing turned off: classic mode and unloading load nothing', function ()
    fresh();
    others.tick();
    others.answer(false, false, false);
    others.classic(true);
    others.classic(false);
    others.unload();
    others.flush(true);
    eq(#ran, 0);
end);

-- ---------------------------------------------------------------- /xihq others
test('/xihq others: the list, the prompt even after "Don\'t ask again", ask and always', function ()
    fresh({ ask = false, always = false });
    others.tick();
    eq(others.asking, nil);
    others.slash({ '/xihq', 'others' });
    assert(said[#said]:find('XIUI, distance, Minimap', 1, true), 'listed: ' .. said[#said]);
    eq(labels(others.asking), 'XIUI,distance,Minimap', 'asked');
    others.slash({ '/xihq', 'others', 'ask', 'on' });
    eq(S.others.ask, true);
    others.answer(false, false, false);
    others.slash({ '/xihq', 'others', 'always', 'on' });
    eq(S.others.always, true);
    eq(has(addons, 'xiui'), nil, 'always on: turned off at once');
    others.slash({ '/xihq', 'others', 'always', 'off' });
    eq(S.others.always, false);
end);

-- ---------------------------------------------------------------- Ashita's managers
test('the managers: asked by name only, never walked by index (one past the end crashed retail)', function ()
    local real = require('modules.others');
    package.loaded['modules.others'] = nil;
    local o = require('modules.others');
    package.loaded['modules.others'] = real;
    local byIndex = function () error('walked by index'); end
    _G.AddonManager = { Count = byIndex, Get = byIndex, IsLoaded = function (_, n) return n == 'xiui'; end };
    _G.AshitaCore = { GetPluginManager = function ()
        return { Count = byIndex, Get = byIndex, IsLoaded = function (_, n) return n == 'minimap'; end };
    end };
    o.init({ classic = false, ui = { enabled = true } }, function () end, function () end);
    eq(labels(o.loaded()), 'XIUI,Minimap');
    _G.AddonManager = { IsLoaded = function (_, n) return n == 'tparty'; end };
    eq(labels(o.loaded()), 'tparty,Minimap');
    -- XICamera (retail's startup script): asked about as XIUI is
    _G.AddonManager = { IsLoaded = function (_, n) return n == 'XICamera'; end };   -- (by its label too)
    eq(labels(o.loaded()), 'XICamera,Minimap');
    eq(o.command(o.loaded()[1], false), '/addon unload xicamera', 'unloaded the way Ashita does');
    -- no AddonManager at all: plugins only, no error
    _G.AddonManager = nil;
    eq(labels(o.loaded()), 'Minimap');
    _G.AshitaCore = nil;
    eq(labels(o.loaded()), '');
end);

-- ---------------------------------------------------------------- the prompt
local imgui = setmetatable({}, { __index = function () return function () return false; end; end });
imgui.GetWindowDrawList = function () return setmetatable({}, { __index = function () return function () end; end }); end
package.loaded['imgui'] = imgui;
local press = {};
package.loaded['modules.ui.theme'] = { C = setmetatable({}, { __index = function () return { 1, 1, 1, 1 }; end }) };
package.loaded['modules.ui.widgets'] = {
    wrap = function (t) return { t }; end,
    text = function () end,
    toggle = function (id, _, on) if press[id] then return not on; end return on; end,
    button = function (id) return press[id] == true; end,
};
local win = require('modules.ui.windows.others');
local wm = { defs = {}, open_ = {} };
function wm.register(def) wm.defs[def.id] = def; end
function wm.isOpen(id) return wm.open_[id] == true; end
function wm.open(id) wm.open_[id] = true; end
function wm.close(id) wm.open_[id] = nil; end
function wm.state(id) return { open = wm.open_[id] }; end
win.register(wm);
require('modules.ui.prompts').settled = true;   -- settled in the world (modules/ui/prompts)
local function draw() win.def.draw({ x = 0, y = 0, w = 440, s = 1 }); end

test('the prompt opens when asked, and its buttons answer', function ()
    fresh();
    win.sync();
    eq(wm.isOpen('others'), false, 'closed with nothing to ask');
    others.tick();
    win.sync();
    eq(wm.isOpen('others'), true, 'open');
    eq(win.def.visible(), true);
    press = { ['##others_always'] = true, ['##others_off'] = true };
    draw();
    press = {};
    eq(wm.isOpen('others'), false, 'closed');
    eq(S.others.always, true, 'always saved');
    others.flush(true);
    eq(table.concat(ran, ';'), '/addon unload XIUI;/addon unload distance');
    assert(win.def.h > 150, 'sized to what it shows');
end);

test('the prompt: "Keep them" with "Don\'t ask again", and closing it keeps them', function ()
    fresh();
    others.tick();
    win.sync();
    press = { ['##others_dontask'] = true, ['##others_keep'] = true };
    draw();
    press = {};
    eq(S.others.ask, false);
    others.flush(true);
    eq(#ran, 0);
    fresh();
    others.tick();
    win.sync();
    wm.close('others');   -- its X, or Esc
    win.sync();
    eq(others.asking, nil, 'kept');
    others.flush(true);
    eq(#ran, 0, 'nothing unloaded');
    eq(S.others.ask, true, 'still asks next time');
end);

test('classic mode while the prompt is up: it goes away', function ()
    fresh();
    others.tick();
    win.sync();
    S.classic = true;
    others.classic(true);
    win.sync();
    eq(wm.isOpen('others'), false);
    others.flush(true);
    eq(#ran, 0);
end);

return results;
