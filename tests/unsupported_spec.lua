-- Tests for movement and camera modes on another server (modules/unsupported): off until turned on, warned
-- first; never asked or held on an XI: Forever Offline world.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

_G.AshitaCore = { GetInstallPath = function () return '.\\'; end };
local ffi = require('ffi');
local gate = require('modules.unsupported');
local keys = require('modules.keys.init');

local home = false;
gate.world = function () return home; end
local said, saves, changes = {}, 0, 0;
gate.onChange = function () changes = changes + 1; keys.rebuild(); end
local function fresh(onHome)
    home = onHome == true;
    said, saves, changes = {}, 0, 0;
    local S = {};
    gate.init(S, function () saves = saves + 1; end, function (m) said[#said + 1] = m; end);
    return S;
end

local W, A, S_, D, Q, E, LSHIFT = 0x11, 0x1E, 0x1F, 0x20, 0x10, 0x12, 0x2A;
local ks = { enabled = true, preset = 'wow', turn_rate = 180, binds = {} };
keys.init(ks, function () end);
keys.movementOk = function () return gate.allowed('movement'); end
local function frame(held)
    local buf = ffi.new('uint8_t[256]');
    for _, k in ipairs(held or {}) do buf[k] = 0x80; end
    keys.key_state({ data_raw = buf });
    local seen = {};
    for k = 0, 255 do if buf[k] ~= 0 then seen[k] = true; end end
    return seen;
end
local function only(seen, list, what)
    local want = {};
    for _, k in ipairs(list) do want[k] = true; eq(seen[k], true, what .. ': 0x' .. ('%X'):format(k) .. ' held'); end
    for k in pairs(seen) do eq(want[k], true, what .. ': 0x' .. ('%X'):format(k) .. ' not expected'); end
end

test('the warning reads as agreed', function ()
    eq(gate.TITLE, 'Unsupported controls');
    eq(gate.BODY, 'This server may not allow these controls. Using them could lead to action against your account. '
        .. 'You use them at your own risk; XIHQ and its author accept no liability.');
    eq(gate.ENABLE, 'Enable'); eq(gate.KEEP, 'Keep off');
end);

test('an XI: Forever Offline world: both allowed, never asked', function ()
    local S = fresh(true);
    eq(gate.allowed('movement'), true); eq(gate.allowed('camera'), true);
    gate.tick(true);
    eq(gate.asking, nil, 'no prompt');
    eq(S.unsupported.asked, false, 'nothing kept');
end);

test('another server: both off; the first time XIHQ is on, one prompt about both', function ()
    local S = fresh(false);
    eq(gate.allowed('movement'), false); eq(gate.allowed('camera'), false);
    gate.tick(false);
    eq(gate.asking, nil, 'not while XIHQ is off or not in the world');
    gate.tick(true);
    eq(gate.asking ~= nil, true, 'asked');
    eq(gate.asking.first, true);
    eq(#gate.asking.list, 2, 'both');
    gate.answer(false);                                  -- Keep off (or closed)
    eq(gate.allowed('movement'), false); eq(gate.allowed('camera'), false);
    eq(S.unsupported.asked, true, 'kept as answered');
    eq(saves, 1, 'saved');
    eq(said[#said], 'Movement and camera modes off. Settings can turn them on.');
    gate.tick(true);
    eq(gate.asking, nil, 'never asked again');
end);

test('the prompt: Enable turns on the ones chosen', function ()
    local S = fresh(false);
    gate.tick(true);
    gate.answer(true, { movement = false, camera = true });
    eq(gate.allowed('camera'), true, 'camera on');
    eq(gate.allowed('movement'), false, 'movement left off');
    eq(S.unsupported.asked, true);
    eq(said[#said], 'Camera mode on.');
    eq(changes, 1, 'put into effect');
end);

test("the settings row: on shows the warning first, Keep off leaves it off; off is at once", function ()
    local S = fresh(false);
    S.unsupported.asked = true;
    gate.set('movement', true);
    eq(gate.asking ~= nil, true, 'warned');
    eq(gate.asking.first, nil, 'not the first prompt');
    eq(gate.allowed('movement'), false, 'not yet');
    gate.answer(false);
    eq(gate.allowed('movement'), false, 'kept off');
    gate.set('movement', true);
    gate.answer(true);
    eq(gate.allowed('movement'), true, 'on once enabled');
    eq(said[#said], 'Movement mode on.');
    gate.set('movement', false);
    eq(gate.asking, nil, 'no warning to turn it off');
    eq(gate.allowed('movement'), false, 'off');
    eq(said[#said], 'Movement mode off.');
end);

test('/xihq controls: on with yes when no window can warn; the warning in the chat otherwise', function ()
    fresh(false);
    gate.slash({ 'xihq', 'controls', 'camera', 'on' }, false);
    eq(gate.allowed('camera'), false, 'not on without yes');
    eq(said[#said - 1], gate.BODY, 'the warning said');
    gate.slash({ 'xihq', 'controls', 'camera', 'on', 'yes' }, false);
    eq(gate.allowed('camera'), true, 'on');
    gate.slash({ 'xihq', 'controls', 'movement', 'on' }, true);
    eq(gate.asking ~= nil, true, 'the window warns');
    gate.answer(false);
end);

test('movement mode off: the A / D turn layout is the game\'s keys, binds and layout kept; on, it works again', function ()
    fresh(false);
    keys.usePreset('wow');
    ks.binds.turn_left = Q;                              -- a bind of yours, kept
    keys.rebuild();
    only(frame({ A }), { A }, "A is the game's");
    eq(keys.turnAxis, 0, 'no turn');
    only(frame({ D }), { D }, "D is the game's");
    only(frame({ Q }), { Q }, 'Q passes as it is: no strafe');
    only(frame({ S_ }), { S_ }, 'S backs up the game\'s way');
    eq(ks.preset, 'wow', 'layout kept'); eq(ks.binds.turn_left, Q, 'bind kept');
    eq(keys.movementHeld('turn_left'), true);
    eq(keys.movementHeld('forward'), false, 'other controls are not');
    gate.answer(true);                                   -- (nothing asked: nothing changes)
    gate.set('movement', true); gate.answer(true);
    frame({ Q });
    eq(keys.turnAxis, -1, 'your bind turns again');
    only(frame({ E }), { D, LSHIFT }, 'E strafes again');
    ks.binds.turn_left = nil;
end);

test('/xihq controls pretend other: acts as another server this session, the saved answers untouched', function ()
    local S = fresh(true);
    local xifo = require('lib.xifoworld');
    local check = xifo.check;
    xifo.check = function () return true; end              -- (Jump and the rest ask the world themselves)
    S.unsupported.asked, S.unsupported.movement, S.unsupported.camera = true, true, true;
    gate.slash({ 'xihq', 'controls', 'pretend', 'other' });
    eq(gate.pretending, true);
    eq(changes, 1, 'put into effect');
    eq(gate.allowed('movement'), false); eq(gate.allowed('camera'), false);
    gate.tick(true);
    eq(gate.asking and gate.asking.first, true, 'the first prompt again');
    gate.answer(true, { camera = true });
    eq(gate.allowed('camera'), true); eq(gate.allowed('movement'), false);
    eq(saves, 0, 'nothing saved');
    eq(S.unsupported.movement, true, 'the saved answer kept'); eq(S.unsupported.asked, true);
    gate.tick(true);
    eq(gate.asking, nil, 'asked once');
    gate.slash({ 'xihq', 'controls', 'pretend', 'other' });
    gate.tick(true);
    eq(gate.asking and gate.asking.first, true, 'pretend other again: asked again');
    gate.answer(false);
    eq(xifo.check(), true, 'the world check itself unchanged');
    gate.slash({ 'xihq', 'controls', 'pretend', 'off' });
    eq(gate.pretending, false);
    eq(gate.allowed('movement'), true, 'home again');
    gate.slash({ 'xihq', 'controls', 'pretend', 'other' });
    gate.init(S);                                          -- a reload
    eq(gate.pretending, false, 'gone on reload');
    xifo.check = check;
end);

return results;
