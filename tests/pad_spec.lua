-- Tests for controller mode (modules/pad): the pad read, its contexts, binds, the cross hotbar, the test driver's steps.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end
local function near(a, b, what)
    if math.abs(a - b) > 0.02 then error(('%s: expected ~%s, got %s'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

_G.AshitaCore = { GetInstallPath = function () return '.\\'; end };
local ffi = require('ffi');
local input = require('modules.pad.input');
local binds = require('modules.pad.binds');
local xbar = require('modules.pad.xbar');
local pad = require('modules.pad.init');

-- ---------------------------------------------------------------- the pad read

test('XInput buttons, triggers and sticks by position', function ()
    local b, ax = input.fromXInput(0x1000 + 0x0001 + 0x0100, 200, 10, 32767, -32768, 0, 16000);
    eq(b.a, true, 'A'); eq(b.up, true, 'up'); eq(b.l1, true, 'LB'); eq(b.b, nil, 'B');
    eq(b.l2, true, 'LT past 30'); eq(b.r2, nil, 'RT under 30');
    near(ax.lx, 1, 'lx'); near(ax.ly, -1, 'ly'); near(ax.ry, 0.49, 'ry');
end);

test('the game copy: buttons taken out, sticks kept or zeroed, test presses added', function ()
    ffi.cdef('typedef struct { uint16_t wButtons; uint8_t bLeftTrigger; uint8_t bRightTrigger; int16_t sThumbLX; int16_t sThumbLY; int16_t sThumbRX; int16_t sThumbRY; } t_gp;');
    local g = ffi.new('t_gp');
    g.wButtons, g.bLeftTrigger, g.sThumbLX = 0x1000 + 0x0010, 255, 9000;
    input.maskXInput(g, { a = true, l2 = true }, false);
    eq(g.wButtons, 0x0010, 'A gone, Start kept'); eq(g.bLeftTrigger, 0, 'LT gone'); eq(g.sThumbLX, 9000, 'stick kept');
    input.maskXInput(g, {}, true);
    eq(g.sThumbLX, 0, 'stick zeroed');
    input.addXInput(g, { y = true }, { lx = 0.5 });
    eq(bit.band(g.wButtons, 0x8000), 0x8000, 'Y added'); eq(g.sThumbLX, 16383, 'lx added');
end);

test('DirectInput: buttons by profile, the hat, axis ranges learned', function ()
    eq(input.diButton('standard', 48), 'x', 'PlayStation Square'); eq(input.diButton('standard', 49), 'a', 'Cross');
    eq(input.diButton('switch', 48), 'a', 'Switch B (bottom)'); eq(input.diButton('standard', 57), 'start', 'Options');
    eq(input.diButton('standard', 61), 'select', 'touchpad');
    local d = input.povDirs(9000); eq(d.right, true, 'hat right');
    d = input.povDirs(4500); eq(d.up and d.right, true, 'hat up-right');
    eq(next(input.povDirs(-1)), nil, 'centred'); eq(next(input.povDirs(65535)), nil, 'centred (65535)');
    local r = {};
    near(input.axisValue(r, 32767), 0, 'mid of 0..65535'); near(input.axisValue(r, 65535), 1, 'top');
    local r2 = {};
    near(input.axisValue(r2, -128), -1, 'signed low'); near(input.axisValue(r2, 127), 1, 'signed high');
end);

test('names and aliases', function ()
    eq(input.name('Cross'), 'a'); eq(input.name('RB'), 'r1'); eq(input.name('touchpad'), 'select'); eq(input.name('lx'), 'lx');
    eq(input.name('nope'), nil);
end);

-- ---------------------------------------------------------------- binds

local padS = { binds = {} };
binds.init(padS, function () end);

test('chords spelt one way, and found', function ()
    eq(binds.chord('r1+l1'), 'l1+r1'); eq(binds.chord('L1', 'X'), 'l1+x'); eq(binds.chord('x', 'l1'), 'l1+x');
    eq(binds.chord('a+b'), nil, 'no shoulder: not a bind'); eq(binds.chord('l2', 'r1'), 'l2+r1');
    eq(binds.find('a'), 'confirm'); eq(binds.find('l1+r1'), 'heal'); eq(binds.find('r2+r1'), 'enemy_next', 'R2 answers as L2');
    eq(binds.find('start'), 'menu');
end);

test("every trigger chord answers for both triggers, however many (the twins added after the walk: a key added while pairs() walks a table can make it skip others, R2+R1 left unbound some runs)", function ()
    local rest = { 'a', 'b', 'x', 'y', 'up', 'down', 'left', 'right', 'l1', 'r1', 'select', 'start', 'l3', 'r3' };
    local n = 0;
    for i, a in ipairs(binds.ACTIONS) do
        if rest[i] then binds.assign(a.id, 'l2+' .. rest[i]); n = n + 1; end
    end
    eq(n > 8, true, 'many');
    for i, a in ipairs(binds.ACTIONS) do
        if rest[i] then
            eq(binds.find('l2+' .. rest[i]), a.id, 'L2 + ' .. rest[i]);
            eq(binds.find('r2+' .. rest[i]), a.id, 'R2 + ' .. rest[i] .. ': the same');
        end
    end
    binds.reset();
    eq(binds.find('r2+r1'), 'enemy_next');
end);

test('moving a control takes the button from another', function ()
    local moved = binds.assign('jump', 'x');
    eq(moved, "Target's menu / Map", 'sub lost X'); eq(binds.find('x'), 'jump'); eq(binds.keyFor('sub'), '');
    binds.reset();
    eq(binds.find('x'), 'sub'); eq(binds.find('y'), 'jump');
end);

test('labels by kind of pad', function ()
    eq(binds.label('l1+x', 'xbox'), 'LB + X'); eq(binds.label('l1+x', 'ps'), 'L1 + Square'); eq(binds.label('up', 'ps'), 'D-pad Up');
end);

-- ---------------------------------------------------------------- the cross hotbar's hold

local used = {};
local clock = 0;
xbar.sys.now = function () return clock; end
xbar.sys.use = function (set, n) used[#used + 1] = set .. ':' .. n; return true; end
local xS = {};
xbar.init(xS, function () end);

test('L2 and R2: their eights, expanded holds', function ()
    xbar.reset();
    xbar.S = xbar.S or {}; xbar.S.xb_double = false;   -- (quick presses here: not double taps)
    xbar.trigger('l2', true, { l2 = true }); eq(xbar.side, 'L');
    eq(xbar.slotFor('L', 'up'), 1); eq(xbar.slotFor('L', 'x'), 8); eq(xbar.slotFor('R', 'a'), 15);
    xbar.trigger('r2', true, { l2 = true, r2 = true }); eq(xbar.side, 'LR', 'L2 then R2');
    eq(xbar.slotFor('LR', 'up'), 17);
    xbar.trigger('r2', false, { l2 = true }); eq(xbar.side, 'L', 'R2 let go: L2 again');
    xbar.trigger('l2', false, {}); eq(xbar.side, nil);
    xbar.trigger('r2', true, { r2 = true }); xbar.trigger('l2', true, { l2 = true, r2 = true }); eq(xbar.side, 'RL');
    xbar.trigger('r2', false, { l2 = true }); eq(xbar.side, 'L', 'the first let go: the other\'s own');
    xbar.trigger('l2', false, {}); eq(xbar.side, nil);
end);

test('expanded hold off; double tap on', function ()
    xbar.reset();
    xS.xb_expanded, xS.xb_double = false, true;
    clock = 10;
    xbar.trigger('l2', true, { l2 = true }); xbar.trigger('r2', true, { l2 = true, r2 = true });
    eq(xbar.side, 'L', 'no expanded hold');
    xbar.trigger('r2', false, { l2 = true }); xbar.trigger('l2', false, {});
    clock = 10.2;
    xbar.trigger('l2', true, { l2 = true }); eq(xbar.side, 'L', 'R2 pressed during that hold: no tap');
    clock = 10.3; xbar.trigger('l2', false, {});
    clock = 10.5;
    xbar.trigger('l2', true, { l2 = true }); eq(xbar.side, 'LL', 'a double tap');
    xbar.trigger('l2', false, {});
    clock = 11;
    xbar.trigger('l2', true, { l2 = true }); eq(xbar.side, 'L', 'too slow: L2');
    xbar.trigger('l2', false, {});
    xS.xb_expanded, xS.xb_double = nil, nil;
end);

test("the double tap as XIV's: only a quick tap, nothing pressed meanwhile, starts it; a hold (or one that used the bar) never does; the second press within the window; the triggers' press with hysteresis", function ()
    xbar.reset();
    xS.xb_double = nil; xS.xb_wx_timer = nil;
    eq(xbar.doubleWindow(), 0.3, 'the window: 0.3 s to start');
    -- held (0.6 s), let go, pressed again soon: the normal bar
    clock = 20; xbar.trigger('l2', true, { l2 = true });
    clock = 20.6; xbar.trigger('l2', false, {});
    clock = 20.7; xbar.trigger('l2', true, { l2 = true }); eq(xbar.side, 'L', 'a hold, then a press: L2');
    clock = 20.8; xbar.trigger('l2', false, {});
    -- held, let go, pressed again after 0.4 s: the normal bar
    clock = 21; xbar.trigger('l2', true, { l2 = true }); clock = 21.5; xbar.trigger('l2', false, {});
    clock = 21.9; xbar.trigger('l2', true, { l2 = true }); eq(xbar.side, 'L', 'after 0.4 s: L2');
    clock = 22; xbar.trigger('l2', false, {});
    -- tap-tap within the window: the WXHB
    clock = 23; xbar.trigger('l2', true, { l2 = true }); clock = 23.1; xbar.trigger('l2', false, {});
    clock = 23.3; xbar.trigger('l2', true, { l2 = true }); eq(xbar.side, 'LL', 'tap, tap: the WXHB');
    clock = 23.5; xbar.trigger('l2', false, {}); eq(xbar.side, nil);
    clock = 23.6; xbar.trigger('l2', true, { l2 = true }); eq(xbar.side, 'L', 'the WXHB let go: no third');
    clock = 23.7; xbar.trigger('l2', false, {});
    -- a quick hold that fired a slot, then a quick press: the normal bar
    local used = 0; local use0 = xbar.sys.use; xbar.sys.use = function () used = used + 1; end
    clock = 25; xbar.trigger('l2', true, { l2 = true }); clock = 25.05; xbar.press('a'); eq(used, 1);
    clock = 25.1; xbar.trigger('l2', false, {});
    clock = 25.2; xbar.trigger('l2', true, { l2 = true }); eq(xbar.side, 'L', 'a slot fired: no tap');
    clock = 25.3; xbar.trigger('l2', false, {});
    xbar.sys.use = use0;
    -- the press: past half way; let go: under 0.3 (half let go: still pressed, no new press)
    local input = require('modules.pad.input');
    input.resetTriggers();
    eq(input.triggerOn('l2', 0.4), false, 'not half way: not pressed');
    eq(input.triggerOn('l2', 0.6), true, 'past half: pressed');
    eq(input.triggerOn('l2', 0.35), true, 'half let go: still pressed');
    eq(input.triggerOn('l2', 0.2), false, 'let go');
    eq(input.triggerOn('l2', 0.45), false, 'and needs half way again');
    input.resetTriggers();
    xbar.reset();
end);

test('a slot pressed uses that slot of the set shown; R1 picks a set', function ()
    xbar.reset(); used = {};
    xbar.setSet(3);
    xbar.trigger('r2', true, { r2 = true });
    eq(xbar.press('b'), true); eq(used[1], 'x3:14', 'R2 + B: slot 14 of set 3');
    xbar.trigger('r2', false, {});
    eq(xbar.press('b'), false, 'no trigger: not the bar\'s');
    xbar.pickSet('a'); eq(xbar.set(), 3, 'A is the third'); xbar.pickSet('y'); eq(xbar.set(), 1, 'Y the first');
    xbar.pickSet('up'); eq(xbar.set(), 5, 'the D-pad: 5 up'); xbar.pickSet('left'); eq(xbar.set(), 8, '8 left');
    xbar.step(1); eq(xbar.set(), 1, 'wraps');
end);

-- ---------------------------------------------------------------- controller mode

local fired = {};
local state = { on = true, bypass = false };
local now = 100;
pad.sys.now = function () return now; end
pad.sys.on = function () return state.on; end
pad.sys.bypass = function () return state.bypass; end
pad.sys.act = function (id, ctx) fired[#fired + 1] = id .. '@' .. ctx; end
pad.binds, pad.xbar = binds, xbar;
local navState = { here = false, frames = 0 };
pad.nav = { wants = function () return navState.here; end, enter = function () end, leave = function () end,
    frame = function () navState.frames = navState.frames + 1; end };
pad.S = {};

-- A frame with these buttons held (from XInput).
local function frame(held, axes)
    local b = {};
    for _, n in ipairs(held or {}) do b[n] = true; end
    pad.fromXInput(b, axes or { lx = 0, ly = 0, rx = 0, ry = 0, lt = 0, rt = 0 });
    now = now + 0.016;
    return pad.tick();
end

test('off until a pad is used; keyboard players see nothing; its buttons kept from the game all the same (the first press too)', function ()
    pad.reset();
    frame({});
    eq(pad.on, false, 'no input: off'); eq(pad.context, 'off');
    local hide, sticks = pad.hidden(); eq(hide.select, true, 'its buttons kept from the game'); eq(sticks, false, 'the sticks pass');
    frame({ 'a' });
    eq(pad.on, true, 'a press: on'); eq(pad.context, 'field');
    frame({});
end);

test("/xihq pad on is Gamepad mode (the cross hotbar), off is Mouse mode; saved; the chat line says which", function ()
    local nav = pad.nav;
    local had = { away = nav.away, go = nav.go, leave = nav.leave, S = pad.S, save = pad.save, on = pad.on };
    local saves = 0;
    nav.away, nav.go, nav.leave = function () end, function () return true; end, function () end;
    local ok, err = pcall(function ()
        pad.S, pad.save, pad.on = { input_mode = 'mouse' }, function () saves = saves + 1; end, false;
        eq(pad.setEnabled(true), true);
        eq(pad.S.enabled, true); eq(pad.S.input_mode, 'pad', 'on: Gamepad mode'); eq(pad.inUse(), true, 'the cross hotbar');
        eq(saves > 0, true, 'saved');
        eq(pad.describe(), 'Controller on: Gamepad mode, waiting for a pad.');
        pad.on, pad.seenVia = true, 'XInput';
        eq(pad.describe(), 'Controller on: Gamepad mode, in use (XInput).');
        pad.setEnabled(false);
        eq(pad.S.enabled, false); eq(pad.S.input_mode, 'mouse', 'off: Mouse mode'); eq(pad.on, false);
        eq(pad.describe(), 'Controller off: Mouse mode.');
        pad.S = nil;
        eq(pad.setEnabled(true), false, 'no settings: nothing');
    end);
    nav.away, nav.go, nav.leave = had.away, had.go, had.leave;
    pad.S, pad.save, pad.on = had.S, had.save, had.on;
    eq(ok, true, tostring(err));
end);

test("an input mode change ends the pad's hold on the windows at once (to the mouse: its place, nav, what it holds; to the pad: the windows again); the old auto too", function ()
    local nav = pad.nav;
    local had = { away = nav.away, go = nav.go, leave = nav.leave, S = pad.S };
    local left, went = 0, 0;
    nav.away = function () navState.here = false; end
    nav.go = function () navState.here = true; went = went + 1; return true; end
    nav.leave = function () left = left + 1; end
    local ok, err = pcall(function ()
        pad.reset(); pad.S = { input_mode = 'pad' };
        frame({ 'a' }); frame({});
        navState.here = true; frame({}); eq(pad.context, 'windows', 'the pad in the windows');
        nav.cur, nav.rightNow = '##aja1', true;
        frame({ 'x' });
        local n = #fired;
        eq(pad.setInputMode('mouse'), true);
        eq(navState.here, false, 'to the mouse: the pad out of the windows'); eq(pad.context, 'field', 'at once');
        eq(left > 0, true, "ImGui's nav let go"); eq(nav.cur, nil, 'its place gone'); eq(nav.rightNow, false);
        frame({ 'x' }); frame({});
        eq(#fired, n, 'X held through the switch: nothing when let go');
        eq(pad.setInputMode('mouse'), true); eq(went, 0, 'the same mode again: nothing');
        eq(pad.setInputMode('pad'), true); eq(navState.here, true, 'to the pad: the windows again');
        frame({}); eq(pad.context, 'windows');
        -- the old Auto-detect, a pad here: the pad's, the same way
        pad.S = { input_mode = 'auto' }; navState.here = false; went = 0;
        eq(pad.inputMode(), 'pad'); eq(went, 1, 'auto to the pad: the windows');
    end);
    nav.away, nav.go, nav.leave, pad.S = had.away, had.go, had.leave, had.S;
    nav.cur, nav.rightNow, navState.here = nil, nil, false;
    frame({});
    if not ok then error(err, 0); end
end);

test("the Hotbar Palette's last press (L2 + up, placing) stays its own: not the window's D-pad nor the field's L2 till let go", function ()
    pad.reset(); frame({ 'a' }); frame({});
    local hadAssign, hadFrame = pad.assign, pad.nav.frame;
    local placing, seen = true, {};
    pad.assign = function (b, pressed)
        if not placing then return false; end
        if pressed.up and b.l2 then placing = false; end   -- (placed: the palette ends this frame)
        return true;
    end
    pad.nav.frame = function (b, ax, pressed, released)
        seen[#seen + 1] = { up = b.up, l2 = b.l2, pup = pressed.up, rup = released.up, rl2 = released.l2 };
    end
    navState.here = true;
    local ok, err = pcall(function ()
        frame({ 'l2' }); frame({ 'l2', 'up' });
        eq(placing, false, 'placed'); eq(#seen, 0, 'the palette had those frames');
        frame({ 'l2', 'up' }); frame({ 'l2', 'up' });
        eq(seen[1].up, nil, "up still held: not the window's"); eq(seen[2].l2, nil, 'nor L2');
        frame({ 'l2' }); eq(seen[3].rup, nil, 'up let go: no release either');
        frame({}); eq(seen[4].rl2, nil, 'L2 let go: no release');
        frame({ 'up' }); eq(seen[5].pup, true, "a new up: the window's");
        frame({}); eq(seen[6].rup, true, 'and its release');
    end);
    pad.assign, pad.nav.frame, navState.here = hadAssign, hadFrame, false;
    frame({});
    if not ok then error(err, 0); end
end);

test("the pad in use hides the mouse cursor (as B with nothing left): any button or stick; a real mouse move or click shows it; XIHQ off shows it; not while the pad's own cursor is on", function ()
    local cur0 = package.loaded['modules.ui.cursor'];
    local released = 0;
    local cur = { padHidden = false, release = function () released = released + 1; end };
    package.loaded['modules.ui.cursor'] = cur;
    local imgui0, nav0 = package.loaded['imgui'], package.loaded['modules.pad.nav'];
    package.loaded['imgui'] = imgui0 or {};
    local nav = require('modules.pad.nav');
    pad.reset(); state.on = true;
    frame({}); eq(cur.padHidden, false, 'no input: shown');
    frame({ 'a' }); frame({});
    eq(cur.padHidden, true, 'a button: hidden');
    nav.mouseSeen(0x200, 500, 500); nav.mouseSeen(0x200, 502, 501);
    eq(cur.padHidden, true, 'a jitter: still hidden');
    nav.mouseSeen(0x200, 560, 540);
    eq(cur.padHidden, false, 'a real move: shown');
    frame({}, { lx = 0.9, ly = 0, rx = 0, ry = 0, lt = 0, rt = 0 }); frame({});
    eq(cur.padHidden, true, 'the left stick: hidden');
    nav.mouseSeen(0x201, 560, 540);
    eq(cur.padHidden, false, 'a click: shown');
    frame({ 'b' }); frame({}); eq(cur.padHidden, true);
    state.on = false; frame({});
    eq(cur.padHidden, false, 'XIHQ off: shown'); eq(released, 1, "Windows' cursor given back");
    state.on = true;
    pad.vcursor.on = true; cur.padHidden = false;
    frame({ 'a' }); frame({});
    eq(cur.padHidden, false, "the pad's own cursor on: it shows");
    pad.vcursor.on = false;
    pad.reset();
    package.loaded['modules.ui.cursor'] = cur0;
    package.loaded['imgui'], package.loaded['modules.pad.nav'] = imgui0, nav0;
end);

test('field: buttons act, taps, chords; the game sees no button, the sticks pass', function ()
    fired = {};
    frame({ 'a' }); frame({});
    eq(fired[1], 'confirm@field');
    frame({ 'l1' }); frame({});
    eq(fired[2], 'autorun@field', 'L1 tapped: auto-run (first / third person: none to start)');
    frame({ 'l1' }); frame({ 'l1', 'x' }); frame({ 'l1' }); frame({});
    eq(fired[3], 'win_inventory@field', 'L1 + X'); eq(fired[4], nil, 'L1 used: no view switch on its release');
    frame({ 'l1' }); frame({ 'l1', 'r1' }); frame({});
    eq(fired[4], 'heal@field', 'L1 + R1');
    frame({ 'l1', 'x' }); frame({});
    eq(fired[5], 'win_inventory@field', 'L1 + X in one frame'); eq(fired[6], nil);
    frame({ 'l1', 'r1' }); frame({});
    eq(fired[6], 'heal@field', 'L1 + R1 in one frame'); eq(fired[7], nil, 'once, and no tap on release');
    local hide, sticks = pad.hidden();
    eq(hide.a and hide.start and hide.l2, true, 'buttons taken'); eq(sticks, false, 'sticks the game\'s');
end);

test("LB held + the right stick: up zooms in, down out, in proportion, never LB's tap; left / right still turns (a diagonal both); the stick's up / down kept from the game and the camera's turn. L3: attack; LB + L3, LB tapped: auto-run", function ()
    fired = {};
    local zoomed, holds = {}, {};
    pad.zoom = function (st) zoomed[#zoomed + 1] = st; end
    pad.camHold = function (on) holds[#holds + 1] = on; end
    local up = { lx = 0, ly = 0, rx = 0, ry = 32767, lt = 0, rt = 0 };
    local half = { lx = 0, ly = 0, rx = 0, ry = -16000, lt = 0, rt = 0 };
    local side = { lx = 0, ly = 0, rx = 30000, ry = 0, lt = 0, rt = 0 };
    frame({ 'l1' }); eq(holds[1], true, 'LB held: the camera keeps off the stick');
    local _, _, right = pad.hidden(); eq(right, 'y', "and the game's: its up / down only (left / right still turns)");
    frame({ 'l1' }, up); frame({ 'l1' }, up);
    eq(#zoomed >= 1 and zoomed[#zoomed] > 0, true, 'up: in');
    local full = zoomed[#zoomed];
    frame({ 'l1' }, half);
    eq(zoomed[#zoomed] < 0 and math.abs(zoomed[#zoomed]) < full, true, 'half down: out, slower');
    frame({}); eq(#fired, 0, 'no tap after a zoom'); eq(holds[#holds], false, 'let go: the camera has it');
    local n = #zoomed;
    frame({ 'l1' }); frame({ 'l1' }, side); frame({});
    eq(#zoomed, n, 'left / right: no zoom (the camera turns)'); eq(#fired, 0, 'nor a tap');
    local diag = { lx = 0, ly = 0, rx = 30000, ry = 30000, lt = 0, rt = 0 };
    frame({ 'l1' }); frame({ 'l1' }, diag); frame({});
    eq(#zoomed, n + 1, 'a diagonal: zooms too'); eq(#fired, 0, 'and no tap');
    n = #zoomed;
    frame({ 'l1' }); now = now + 0.4; frame({ 'l1' }); frame({}); eq(#fired, 0, 'LB held long: no tap');
    frame({}, up); eq(#zoomed, n, 'the stick alone: the camera');
    frame({ 'l3' }); frame({}); eq(fired[1], 'attack@field', 'L3: attack / disengage');
    frame({ 'l1' }); frame({ 'l1', 'l3' }); frame({}); eq(fired[2], 'autorun@field', 'LB + L3: auto-run'); eq(fired[3], nil);
    frame({ 'l1' }); frame({ 'l1', 'right' }); frame({}); eq(fired[3], 'next_b@field', 'LB + right: filter 2'); eq(fired[4], nil, 'no tap');
    frame({ 'right' }); frame({}); eq(fired[4], 'next@field');
    frame({ 'l1' }); frame({}); eq(fired[5], 'autorun@field', 'LB tapped: auto-run');
    eq(pad.zoomRate(), 20, 'the zoom: 20 notches a second at full tilt, to start');
    pad.S = pad.S or {}; local zr = pad.S.zoom_rate; pad.S.zoom_rate = 8; eq(pad.zoomRate(), 8, 'Zoom speed'); pad.S.zoom_rate = zr;
    pad.zoom, pad.camHold = nil, nil;
end);

test('field: L2 held is the cross hotbar; L2 + R1 the next enemy', function ()
    fired, used = {}, {};
    xbar.S = xbar.S or {}; xbar.S.xb_double = false;
    xbar.setSet(1);
    frame({ 'l2' }); eq(xbar.side, 'L');
    frame({ 'l2', 'a' }); eq(used[1], 'x1:7', 'L2 + A: slot 7');
    frame({ 'l2' }); frame({ 'l2', 'r1' }); eq(fired[1], 'enemy_next@field');
    frame({}); eq(xbar.side, nil, 'let go');
    frame({ 'l2', 'up' }); eq(used[2], 'x1:1', 'pressed in the same frame');
    frame({});
end);

test('game: the pad is the keyboard (arrows, Enter, Esc); every button and the sticks kept from the game', function ()
    state.bypass = true;
    frame({ 'down', 'a' });
    eq(pad.context, 'game');
    local p = ffi.new('uint8_t[256]');
    pad.keyState(p);
    eq(p[0xD0], 0x80, 'Down'); eq(p[0x1C], 0x80, 'Enter'); eq(p[0x01], 0, 'no Esc');
    frame({}, { lx = 0, ly = -0.9, rx = 0, ry = 0, lt = 0, rt = 0 });
    p = ffi.new('uint8_t[256]'); pad.keyState(p);
    eq(p[0xD0], 0x80, 'the stick down: Down');
    local _, sticks = pad.hidden(); eq(sticks, true);
    frame({});
    state.bypass = false;
    frame({}); eq(pad.context, 'field');
    p = ffi.new('uint8_t[256]'); pad.keyState(p); eq(p[0xD0], 0, 'field: no keys');
end);

test('windows: the nav has the pad; nothing fires in the field', function ()
    fired = {}; navState.here = true; navState.frames = 0;
    frame({ 'a' }); frame({});
    eq(pad.context, 'windows'); eq(navState.frames >= 2, true, 'nav fed'); eq(fired[1], nil, 'no field action');
    navState.here = false;
    frame({});
    eq(pad.context, 'field');
end);

test('XIHQ off: the pad is the game\'s', function ()
    state.on = false;
    frame({ 'a' });
    eq(pad.context, 'off'); local h = pad.hidden(); eq(next(h), nil);
    frame({}); state.on = true; frame({});
end);

test('DirectInput: a press the game saw gets its release', function ()
    pad.reset(); pad.S = { profile = 'standard' };
    state.on = true;
    -- XIHQ off: Cross reaches the game
    state.on = false;
    eq(pad.dinput_button({ button = 49, state = 0x80 }), false, 'off: the game gets it');
    now = now + 0.02; pad.tick();   -- (a press: controller mode on, but XIHQ is off)
    state.on = true;
    now = now + 0.02; pad.tick();
    eq(pad.context, 'field');
    eq(pad.dinput_button({ button = 49, state = 0 }), false, 'its release still reaches the game');
    eq(pad.dinput_button({ button = 49, state = 0x80 }), true, 'a new press in the field: taken');
    eq(pad.dinput_button({ button = 49, state = 0 }), true, 'and its release');
end);

test('a button picked for a control: plain, with a shoulder, a shoulder alone; Start cancels', function ()
    pad.reset(); pad.S = {}; binds.reset();
    frame({ 'a' }); frame({});
    pad.startCapture('jump');
    frame({ 'l1' }); frame({ 'l1', 'b' }); frame({});
    eq(binds.keyFor('jump'), 'l1+b', 'L1 + B');
    pad.startCapture('jump');
    frame({ 'r1' }); frame({});
    eq(binds.keyFor('jump'), 'r1', 'R1 alone');
    pad.startCapture('jump');
    frame({ 'start' }); frame({});
    eq(binds.keyFor('jump'), 'r1', 'kept'); eq(pad.captureNote, 'Kept as it was.');
    binds.reset();
end);

-- ---------------------------------------------------------------- cross hotbar slots in the hotbar sets

test('cross hotbar sets are kept beside the bars, per job', function ()
    local hb = require('modules.ui.hotbars');
    local S = {};
    hb.init(S, function () end);
    hb.jobs = function () return 1, 3; end   -- WAR / WHM
    package.loaded['modules.ui.game'] = package.loaded['modules.ui.game'] or { JOBS = { 'WAR', 'MNK', 'WHM' },
        me = function () return { job = 1, sub = 3 }; end };
    eq(hb.key('x2', 5), 'x2s5');
    hb.put('x2', 5, { kind = 'ma', id = 1, name = 'Cure' });
    eq(hb.get('x2', 5).name, 'Cure');
    eq(rawget(S.hotbar_sets.WAR_WHM, 'x2s5').name, 'Cure', 'in the pair\'s set');
    eq(hb.get(2, 5), nil, 'not bar 2');
    hb.clearCross(2);
    eq(hb.get('x2', 5), nil, 'cleared');
end);

-- ---------------------------------------------------------------- test driver steps

local steps = require('modules.testdrive.steps');

test('pad, stick, check and waitfor steps parse', function ()
    local s = steps.line('pad l2+a 0.3');
    eq(s.op, 'pad'); eq(s.buttons[1], 'l2'); eq(s.buttons[2], 'a'); eq(s.hold, 0.3);
    eq(steps.line('pad cross').buttons[1], 'a', 'alias');
    s = steps.line('stick ly -1 2'); eq(s.axis, 'ly'); eq(s.value, -1); eq(s.hold, 2);
    s = steps.line('check window inventory open'); eq(s.check.what, 'window'); eq(s.check.args[2], 'open');
    s = steps.line('waitfor 3 context windows'); eq(s.secs, 3); eq(s.check.args[1], 'windows');
    s = steps.line('check target Moogle Gaz'); eq(s.check.args[1], 'Moogle Gaz');
    local _, why = steps.line('pad zz'); eq(why ~= nil, true, 'unknown button');
    _, why = steps.line('stick lx 3'); eq(why ~= nil, true, 'out of range');
    _, why = steps.line('check flavour sweet'); eq(why ~= nil, true, 'unknown check');
    _, why = steps.line('check window inventory ajar'); eq(why ~= nil, true, 'open|closed');
end);

test('a pad step holds the buttons through the pad, then lets go', function ()
    local td = require('modules.testdrive.init');
    local files, written = {}, {};
    local t = 0;
    td.sys.now = function () return t; end
    td.sys.dir = function () return 'td\\'; end
    td.sys.list = function (dir, ext) local out = {}; for n in pairs(files) do if n:sub(-#ext) == ext then out[#out + 1] = n; end end return out; end
    td.sys.read = function (p) return files[p:gsub('^td\\', '')]; end
    td.sys.write = function (p, text) written[p:gsub('^td\\', '')] = text; return true; end
    td.sys.rename = function (a, b) a, b = a:gsub('^td\\', ''), b:gsub('^td\\', ''); files[b] = files[a]; files[a] = nil; return true; end
    td.sys.loggedIn = function () return true; end
    td.sys.player = function () return 'Natghast'; end
    td.sys.log = function () end
    local seen = {};
    local fake = { ticks = 0, xiPolls = 0 };
    fake.fake = function (n, v) seen[n] = (seen[n] or 0) + 1; end
    fake.unfake = function () end
    td.sys.pad = function () return fake; end
    td.sys.look = function (what) if what == 'context' then return 'field'; end return '?'; end
    files['p.txt'] = 'char Natghast\npad l2+a 0.1\ncheck context field\n';
    td.on = true; td.reset();
    for _ = 1, 40 do t = t + 0.02; fake.ticks = fake.ticks + 1; td.tick(); end
    local res = written['p.result'] or '';
    eq(res:find('end pass', 1, true) ~= nil, true, 'passes: ' .. res);
    eq((seen.l2 or 0) > 2 and (seen.a or 0) > 2, true, 'both held');
    td.on = false;
end);

-- ---------------------------------------------------------------- windows: ImGui's nav and the click shim

test('in the windows: ImGui gets the pad, IsItemClicked answers for the nav item, flags put back', function ()
    local events = {};
    local io = { ConfigFlags = 0, BackendFlags = 0 };
    function io:AddKeyEvent(k, down) events[#events + 1] = k .. (down and '+' or '-'); end
    function io:AddKeyAnalogEvent(k, down, v) events[#events + 1] = k .. (down and '+' or '-'); end
    local focused = false;
    local imgui = { GetIO = function () return io; end, IsItemClicked = function () return false; end,
        IsItemFocused = function () return focused; end, SetNavCursorVisible = function () end };
    package.loaded['imgui'] = imgui;
    _G.ImGuiKey_Space, _G.ImGuiKey_DownArrow = 524, 516;
    _G.ImGuiConfigFlags_NavEnableKeyboard = 1;
    for _, k in ipairs({ 'ImGuiKey_UpArrow', 'ImGuiKey_LeftArrow', 'ImGuiKey_RightArrow' }) do
        _G[k] = 700 + #k;
    end
    package.loaded['modules.pad.nav'] = nil;
    local nav = require('modules.pad.nav');
    local closed = 0;
    local wm = { stack = { 'inventory' }, defs = { inventory = {} }, isOpen = function () return true; end,
        escape = function () closed = closed + 1; return true; end };
    nav.sys.wm = function () return wm; end
    nav.sys.W = function () return {}; end
    nav.shim();
    eq(nav.go(), true); eq(wm.focusNext, 'inventory'); eq(nav.wants(), true);
    nav.enter();
    eq(io.ConfigFlags, 1, 'keyboard nav on (the backend never sees a test pad: gamepad nav would stay off)');
    nav.frame({ down = true, a = true }, {}, { a = true, down = true }, {});
    eq(imgui.IsItemClicked(0), false, 'not on the nav item');
    focused = true;
    eq(imgui.IsItemClicked(0), true, 'confirm: a click on the nav item');
    eq(imgui.IsItemClicked(1), false, 'not a right-click');
    nav.frame({}, {}, { b = true }, {});
    eq(closed, 1, 'cancel: Esc for the windows');
    eq(imgui.IsItemClicked(0), false, 'the press is over');
    nav.leave();
    eq(io.ConfigFlags, 0, 'nav flag back');
    nav.away();
    eq(imgui.IsItemClicked(0), false, 'away: as before');
    nav.unshim();
end);

test("the pad in use: B closes the top ImGui popup first (the chat's channel list, a tab's menu), the focus staying; ImGui's tooltips beside the focused element, never at the mouse; the mouse's hover counts for nothing meanwhile", function ()
    local imgui0, nav0 = package.loaded['imgui'], package.loaded['modules.pad.nav'];
    local frameNo, open, closed, nextPos, tipped = 1, { ['##xihq_chpick'] = true }, {}, nil, nil;
    local mouseOver, focused = true, false;
    local io = { ConfigFlags = 0, BackendFlags = 0, DisplaySize = { x = 1920, y = 1080 } };
    local current;
    local imgui = {
        GetIO = function () return io; end, GetFrameCount = function () return frameNo; end,
        IsItemClicked = function () return false; end, IsItemFocused = function () return focused; end,
        IsItemHovered = function () return mouseOver; end, SetNavCursorVisible = function () end,
        BeginPopup = function (id) current = id; return open[id] == true; end,
        CloseCurrentPopup = function () closed[#closed + 1] = current; open[current] = nil; end,
        CalcTextSize = function (t) return #t * 7, 14; end,
        SetNextWindowPos = function (p) nextPos = p; end,
        SetTooltip = function (t) tipped = { t, nextPos }; nextPos = nil; end,
    };
    package.loaded['imgui'] = imgui;
    package.loaded['modules.pad.nav'] = nil;
    local nav = require('modules.pad.nav');
    local escaped = 0;
    local wm = { stack = { 'chat' }, defs = {}, isOpen = function () return true; end,
        escape = function () escaped = escaped + 1; return true; end };
    nav.sys.wm = function () return wm; end
    local Wst = { padTipAt = function (tw, th, sw, sh) return { 600, 300 }; end };
    nav.sys.W = function () return Wst; end
    nav.shim();
    -- a popup drawn open this frame
    eq(imgui.BeginPopup('##xihq_chpick'), true);
    eq(nav.popupTop(), 'BeginPopup:##xihq_chpick');
    frameNo = 2;
    nav.frame({}, {}, { b = true }, {});
    eq(escaped, 0, 'B: the popup first, not the window');
    imgui.BeginPopup('##xihq_chpick');
    eq(closed[1], '##xihq_chpick', 'closed as it was begun');
    frameNo = 3;
    eq(imgui.BeginPopup('##xihq_chpick'), false);
    frameNo = 4;
    eq(nav.popupTop(), nil, 'none open');
    nav.frame({}, {}, { b = true }, {});
    eq(escaped, 1, 'no popup: B as before');
    -- HUD focus: B closes the popup, stays on
    local hf = require('modules.pad.hudfocus');
    hf.toggle(false); hf.toggle(true);
    open['##tabctx1'] = true; frameNo = 5; imgui.BeginPopup('##tabctx1');
    eq(hf.frame({}, {}, { b = true }), nil, "HUD focus: B closes the tab's menu");
    eq(hf.on, true, 'and stays');
    eq(hf.frame({}, {}, { b = true }), 'b', 'then B leaves');
    -- tooltips
    nav.padActive = function () return true; end
    imgui.SetTooltip('Chat settings');
    eq(tipped[2] and tipped[2][1], 600, "beside the focused element (widgets' place), not the mouse");
    Wst.padTipAt = function () return nil; end
    imgui.SetTooltip('Chat settings');
    eq(tipped[2], nil, "the mouse's: where ImGui puts it");
    Wst.padTipAt = function () return false; end
    tipped = nil; imgui.SetTooltip('x');
    eq(tipped, nil, 'the focus just moved: none yet');
    -- hover
    eq(imgui.IsItemHovered(), false, 'the pad in use: the mouse over an item is no hover');
    focused = true; eq(imgui.IsItemHovered(), true, 'the focused one is');
    nav.padActive = function () return false; end
    local cur0 = package.loaded['modules.ui.cursor'];
    package.loaded['modules.ui.cursor'] = { padHidden = false };
    focused = false; eq(imgui.IsItemHovered(), true, "the mouse's again");
    package.loaded['modules.ui.cursor'].padHidden = true;
    eq(imgui.IsItemHovered(), false, 'the mouse hidden by the pad: nothing under it');
    package.loaded['modules.ui.cursor'] = cur0;
    nav.unshim();
    hf.toggle(false);
    package.loaded['imgui'], package.loaded['modules.pad.nav'] = imgui0, nav0;
end);

test("HUD focus draws no button hints (as XIV's): the hand and the element's tooltip only", function ()
    local ov = require('modules.pad.overlay');
    local hf = { on = true, rect = function () return { id = '##x', x = 100, y = 100, w = 40, h = 40 }; end };
    local hf0 = package.loaded['modules.pad.hudfocus'];
    package.loaded['modules.pad.hudfocus'] = hf;
    local pill0, hand0, frame0, pills, hands = ov.pill, ov.hand, ov.frame, 0, 0;
    ov.pill = function () pills = pills + 1; end
    ov.hand = function () hands = hands + 1; end
    ov.frame = function () end
    local dl = setmetatable({}, { __index = function () return function () end; end });
    local ok, err = pcall(ov.draw, dl, 1);
    ov.pill, ov.hand, ov.frame = pill0, hand0, frame0;
    package.loaded['modules.pad.hudfocus'] = hf0;
    eq(ok, true, tostring(err));
    eq(hands, 1, 'the hand'); eq(pills, 0, 'no hints');
end);

test('Start: the Main Menu lists the windows, then the System lines', function ()
    package.loaded['modules.ui.windows.padmenu'] = nil;
    local pm = require('modules.ui.windows.padmenu');
    pm.wm = { open = function () end, close = function () end, defs = {} };
    local names = {};
    for i, it in ipairs(pm.items()) do names[it[1]] = i; end
    eq(names['Inventory'] ~= nil, true); eq(names['Controller'] ~= nil, true);
    eq(names['Exit Game'] ~= nil, true, 'the System menu lines');
    eq(names['Inventory'] < names['Exit Game'], true);
end);

test('pad targeting: confirm takes a door last; left / right go through everyone on screen', function ()
    local names = { [10] = 'Door:Departures Entrance', [11] = 'Gavin', [12] = '_6t2', [13] = 'Pal' };
    local saved = _G.AshitaCore;
    _G.AshitaCore = { GetMemoryManager = function () return { GetEntity = function () return {
        GetName = function (_, i) return names[i]; end }; end }; end };
    local cur = 0;
    local tg = {
        camera = function () return nil; end, myIndex = function () return 1; end,
        current = function () return cur; end, set = function (i) cur = i; end,
        people = function () return { { index = 10, dist = 2 }, { index = 11, dist = 5 }, { index = 12, dist = 1, door = true },
            { index = 13, dist = 8 }, { index = 1, dist = 0 } }; end,
    };
    tg.nextIn = require('modules.targeting.init').nextIn;
    local wire = require('modules.pad.wire');
    wire.with({ targeting = tg });
    eq(wire.nearest(), 11, 'Gavin over the nearer doors');
    cur = 11;
    eq(wire.step(1), 13); eq(wire.step(1), 12, 'then the doors, nearest first'); eq(wire.step(1), 10);
    eq(wire.step(1), 11, 'round again'); eq(wire.step(-1), 10);
    _G.AshitaCore = saved;
end);

test('pad targeting: left / right and confirm stay on your level (not the floor under a walkway)', function ()
    local T = require('modules.targeting.init');
    local saved = _G.AshitaCore;
    _G.AshitaCore = { GetMemoryManager = function () return { GetEntity = function () return {
        GetName = function () return 'Someone'; end }; end }; end };
    local cur = 0;
    local tg = {
        camera = function () return nil; end, myIndex = function () return 1; end,
        current = function () return cur; end, set = function (i) cur = i; end,
        people = function () return {
            { index = 20, dist = 1, dz = 7, dist3 = 7.1 },        -- right below
            { index = 22, dist = 3, dz = -2, dist3 = 3.6 },       -- a stair step up
            { index = 23, dist = 6, dz = 0, dist3 = 6 } }; end,
        nextIn = T.nextIn, reachable = T.reachable, closer = T.closer,
    };
    local wire = require('modules.pad.wire');
    wire.with({ targeting = tg });
    eq(wire.nearest(), 22, 'confirm: the stair step, not the one below');
    cur = 22;
    eq(wire.step(1), 23); eq(wire.step(1), 22, 'round again: never 20');
    _G.AshitaCore = saved;
end);

test("pad left / right: the keyboard's Tab filter (LB: the second), doors after the rest; no filters: everyone on screen", function ()
    local saved = _G.AshitaCore;
    local names = { [30] = 'Door', [31] = 'Goblin', [32] = 'Bat' };
    _G.AshitaCore = { GetMemoryManager = function () return { GetEntity = function () return {
        GetName = function (_, i) return names[i]; end }; end }; end };
    local cur, asked = 0, {};
    local tg = {
        camera = function () return nil; end, myIndex = function () return 1; end,
        current = function () return cur; end, set = function (i) cur = i; end,
        people = function () return { { index = 40, dist = 1 } }; end,
        nextIn = require('modules.targeting.init').nextIn,
        tabList = function (which)
            asked[#asked + 1] = which;
            if which == 'a' then return { { index = 31, dist = 2 }, { index = 32, dist = 4 } }; end
            return { { index = 30, dist = 1, door = true }, { index = 31, dist = 2 } };
        end,
    };
    local wire = require('modules.pad.wire');
    wire.with({ targeting = tg });
    eq(wire.step(1, 'a'), 31); eq(asked[1], 'a', 'the first filter');
    eq(wire.step(1, 'a'), 32);
    cur = 0; eq(wire.step(1, 'b'), 31, 'second: the door after the rest'); eq(wire.step(1, 'b'), 30);
    tg.tabList = nil; cur = 0;
    eq(wire.step(1, 'a'), 40, 'no filters: everyone on screen');
    _G.AshitaCore = saved;
end);

test("B in the world: the menu, the pad's cursor, the top window, the target, then the mouse cursor hidden until the mouse moves or clicks", function ()
    local wire = require('modules.pad.wire');
    local W = require('modules.ui.widgets');
    local wm0, cur0 = package.loaded['modules.ui.wm'], package.loaded['modules.ui.cursor'];
    local wmod, cur = { escape = function () return false; end }, { padHidden = false };
    package.loaded['modules.ui.wm'], package.loaded['modules.ui.cursor'] = wmod, cur;
    local nav = require('modules.pad.nav');
    local target, taps, windows = 5, {}, 1;
    wire.with({ targeting = { current = function () return target; end },
        keys = { tap = function (k) taps[#taps + 1] = k; target = 0; end } });
    local esc0, menu0, vc0 = wmod.escape, W.menu, pad.vcursor;
    wmod.escape = function ()
        if W.menu then W.menu = nil; return true; end
        if windows > 0 then windows = windows - 1; return true; end
        return false;
    end
    local vcOn = true;
    pad.vcursor = { on = true, toggle = function (v) vcOn = v == true; pad.vcursor.on = vcOn; end };
    W.menu = { world = true };
    eq(wire.cancel(), 'menu');
    eq(wire.cancel(), 'cursor', "the pad's cursor off"); eq(vcOn, false);
    eq(wire.cancel(), 'window');
    eq(wire.cancel(), 'target'); eq(#taps, 1, 'Esc for the target');
    cur.padHidden = false;
    eq(wire.cancel(), 'hidden'); eq(cur.padHidden, true, 'nothing left: the cursor hidden');
    nav.mouseSeen(0x200, 100, 100); nav.mouseSeen(0x200, 102, 101);
    eq(cur.padHidden, true, 'a nudge: still hidden');
    nav.mouseSeen(0x200, 140, 120); eq(cur.padHidden, false, 'a real move: back');
    cur.padHidden = true; nav.mouseSeen(0x201, 140, 120); eq(cur.padHidden, false, 'a click: back');
    W.menu, pad.vcursor = menu0, vc0;
    package.loaded['modules.ui.wm'], package.loaded['modules.ui.cursor'] = wm0, cur0;
end);

test("Select in the world: HUD focus. The hand on the HUD's elements (not windows'), top-left first; the D-pad to the nearest that way; A / X click the focused one only; Select, B, Start or the mouse leave", function ()
    local hf = require('modules.pad.hudfocus');
    local nav = require('modules.pad.nav');
    local W = require('modules.ui.widgets');
    local wm0 = package.loaded['modules.ui.wm'];
    local wmod = { drawingHud = false };
    package.loaded['modules.ui.wm'] = wmod;
    hf.toggle(false);
    local function draw()   -- a frame of the HUD: the Duty List top left, the party list right, a window's button
        wmod.drawingHud = true;
        W.navItem('##duty1', 20, 100, 200, 20); W.navItem('##duty2', 20, 124, 200, 20);
        W.navItem('##party1', 1500, 600, 200, 30);
        wmod.drawingHud = false;
        W.navItem('##inv_slot', 600, 400, 40, 40);
    end
    local none = {};
    eq(hf.toggle(), true);
    draw(); hf.frame({}, {}, none);
    eq(hf.sel and hf.sel.id, '##duty1', 'top-left first');
    for _, it in ipairs(hf.last) do eq(it.id ~= '##inv_slot', true, "a window's: not the HUD's"); end
    draw(); hf.frame({ down = true }, {}, { down = true }); eq(hf.sel.id, '##duty2', 'down');
    draw(); hf.frame({}, {}, none);
    draw(); hf.frame({ right = true }, {}, { right = true }); eq(hf.sel.id, '##party1', 'right: the party list');
    -- A: the focused element's click, no other's
    draw(); hf.frame({}, {}, { a = true });
    eq(hf.isFocused('##party1', 1500, 600), true); eq(hf.isFocused('##duty1', 20, 100), false);
    eq(hf.clickNow, true); eq(hf.rect() ~= nil, true, 'the hand has a place');
    eq(nav.offerFrame(), 'h' .. hf.frameNo, 'offers kept by its frames');
    draw(); eq(hf.frame({}, {}, { b = true }), 'b'); eq(hf.on, false, 'B leaves');
    hf.toggle(true); draw(); hf.frame({}, {}, none); draw(); eq(hf.frame({}, {}, { select = true }), nil);
    eq(hf.on, true, 'Select steps on (B leaves)');
    hf.toggle(true); eq(hf.frame({}, {}, { select = true }), 'select'); eq(hf.on, false, 'nothing on the HUD: Select leaves');
    hf.toggle(true); nav.mouseSeen(0x201, 5, 5); eq(hf.on, false, 'a click: the mouse has it');
    package.loaded['modules.ui.wm'] = wm0;
end);

test("HUD focus leaves the cross hotbar (and the WXHB) out: their slots are drawn as the hotbars' are, but their own triggers drive them; D-pad steps go the HUD's elements only", function ()
    local hf = require('modules.pad.hudfocus');
    local W = require('modules.ui.widgets');
    local wm0 = package.loaded['modules.ui.wm'];
    local wmod = { drawingHud = false };
    package.loaded['modules.ui.wm'] = wmod;
    hf.toggle(false);
    local function hud(id, fn) wmod.drawingHud, wmod.drawingHudId = true, id; fn(); wmod.drawingHud, wmod.drawingHudId = false, nil; end
    local function draw()
        hud('duty', function () W.navItem('##duty_next', 20, 100, 30, 20); W.navItem('##duty_wiki', 60, 100, 20, 20); end);
        hud('crossbar', function ()   -- the cross hotbar at the bottom, between the Duty List and the chat log
            for i = 1, 8 do W.navItem('##slot' .. i, 700 + i * 50, 300, 44, 44); end
        end);
        hud('crossbar_wxl', function () W.navItem('##wx1', 400, 300, 44, 44); end);
        hud('chat', function () W.navItem('##chat_tab', 20, 900, 80, 24); end);
        hud('minimap', function () W.navItem('##mm_gear', 1800, 40, 24, 24); end);
    end
    eq(hf.toggle(), true);
    draw(); hf.frame({}, {}, {});
    for _, it in ipairs(hf.last) do
        eq(it.id:match('^##slot') == nil and it.id ~= '##wx1', true, 'no cross hotbar slot: ' .. it.id);
    end
    eq(#hf.last, 4, "the HUD's four");
    eq(hf.sel.id, '##chat_tab', 'the chat first');
    draw(); hf.frame({}, {}, { select = true }); draw(); hf.frame({}, {}, { select = true });
    eq(hf.sel.id, '##duty_next', 'Select, Select: the Duty List (past the minimap)');
    draw(); hf.frame({ down = true }, {}, { down = true });
    eq(hf.sel.id, '##chat_tab', 'down: past the cross hotbar to the chat log');
    eq(hf.skipped('crossbar'), true); eq(hf.skipped('crossbar_wxr'), true); eq(hf.skipped('hotbar1'), false);
    hf.toggle(false);
    package.loaded['modules.ui.wm'] = wm0;
end);

test("HUD focus reaches the chat's parts (it draws itself, outside the window manager): each tab, the channel, the gear and close buttons a stop; A clicks the one focused", function ()
    local hf = require('modules.pad.hudfocus');
    local W = require('modules.ui.widgets');
    local wm0 = package.loaded['modules.ui.wm'];
    package.loaded['modules.ui.wm'] = { drawingHud = false };
    local imgui = require('imgui');
    local rmin, rmax = imgui.GetItemRectMin, imgui.GetItemRectMax;
    local box;
    imgui.GetItemRectMin = function () return { x = box[1], y = box[2] }; end
    imgui.GetItemRectMax = function () return { x = box[1] + box[3], y = box[2] + box[4] }; end
    local function button(id, x, y, w, h) box = { x, y, w, h }; hf.stop(id); end
    local function draw()
        package.loaded['modules.ui.wm'].drawingHud = true;
        W.navItem('##duty_next', 20, 100, 30, 20);
        package.loaded['modules.ui.wm'].drawingHud = false;
        hf.drawing = 'chat';
        button('##xihq_tab1', 20, 760, 70, 24); button('##xihq_tab2', 95, 760, 70, 24);
        button('##xihq_addtab', 400, 760, 24, 24); button('##xihq_chatcfg', 430, 760, 24, 24);
        button('##xihq_hidelog', 460, 760, 24, 24);
        button('##xihq_ch', 20, 1000, 24, 24); button('##xihq_chlabel', 50, 990, 60, 20);
        hf.drawing = nil;
        button('##not_hud', 600, 400, 40, 40);   -- (a window's, not the HUD's)
    end
    hf.toggle(false); hf.toggle(true);
    draw(); hf.frame({}, {}, {});
    local ids = {};
    for _, it in ipairs(hf.last) do ids[it.id] = true; end
    for _, id in ipairs({ '##xihq_tab1', '##xihq_tab2', '##xihq_chatcfg', '##xihq_hidelog', '##xihq_chlabel', '##xihq_ch' }) do
        eq(ids[id], true, 'a stop: ' .. id);
    end
    eq(ids['##not_hud'], nil, "a window's: not one");
    eq(hf.sel.id, '##xihq_tab1', 'it starts on the chat');
    draw(); hf.frame({}, {}, {});
    draw(); hf.frame({ right = true }, {}, { right = true }); eq(hf.sel.id, '##xihq_tab2', 'right: the next tab');
    draw(); hf.frame({}, {}, {});
    draw(); hf.frame({ down = true }, {}, { down = true });
    eq(hf.sel.id == '##xihq_chlabel' or hf.sel.id == '##xihq_ch', true, 'down: the channel');
    -- A: the focused one's click (the shim), no other's
    draw(); hf.frame({}, {}, { a = true });
    eq(hf.clicking(), true);
    local at = hf.sel;
    eq(hf.isFocused(at.id, at.x, at.y), true, 'the focused stop answers');
    eq(hf.isFocused('##xihq_tab1', 20, 760), false, 'another does not');
    W.lastNav = nil; box = { at.x, at.y, at.w, at.h }; hf.drawing = 'chat'; hf.stop(at.id); hf.drawing = nil;
    eq(W.lastNav and W.lastNav.id, at.id, "a stop is the click shim's item just drawn");
    hf.toggle(false);
    eq(hf.clicking(), false);
    imgui.GetItemRectMin, imgui.GetItemRectMax = rmin, rmax;
    package.loaded['modules.ui.wm'] = wm0;
end);

test("Select's HUD focus starts on the chat (its tab shown) and Select steps chat, minimap, Duty List, then the rest top-left first, round again; the D-pad as before", function ()
    local hf = require('modules.pad.hudfocus');
    local W = require('modules.ui.widgets');
    local wm0 = package.loaded['modules.ui.wm'];
    local wmod = { drawingHud = false };
    package.loaded['modules.ui.wm'] = wmod;
    local function hud(id, fn) wmod.drawingHud, wmod.drawingHudId = true, id; fn(); wmod.drawingHud, wmod.drawingHudId = false, nil; end
    local function draw()
        hud('party', function () W.navItem('##party1', 1500, 600, 200, 30); end);
        hud('duty', function () W.navItem('##duty_prev', 1600, 300, 30, 20); W.navItem('##duty_next', 1640, 300, 30, 20); end);
        hud('mainmenu', function () W.navItem('##mm_bar', 600, 1040, 300, 30); end);
        hud('minimap', function () W.navItem('##mini_gear', 1800, 40, 24, 24); end);
        hf.drawing = 'chat';   -- (it draws itself)
        hf.item('##xihq_tab1', 20, 760, 70, 24); hf.item('##xihq_tab2', 95, 760, 70, 24, true); hf.item('##xihq_chatcfg', 430, 760, 24, 24);
        hf.drawing = nil;
    end
    hf.toggle(false); eq(hf.toggle(), true);
    draw(); hf.frame({}, {}, {});
    eq(hf.sel.id, '##xihq_tab2', 'first: the chat, on its tab shown');
    local seen = {};
    for _ = 1, 5 do draw(); hf.frame({}, {}, { select = true }); seen[#seen + 1] = hf.sel.id; end
    eq(table.concat(seen, ' '), '##mini_gear ##duty_prev ##party1 ##mm_bar ##xihq_tab2',
        'Select: the minimap, the Duty List (its top-left), the party list, the Main Menu bar, the chat again');
    draw(); hf.frame({ right = true }, {}, { right = true });
    eq(hf.sel.id, '##xihq_chatcfg', "the D-pad: the chat's next stop that way");
    eq(hf.on, true);
    draw(); eq(hf.frame({}, {}, { b = true }), 'b'); eq(hf.on, false, 'B leaves');
    package.loaded['modules.ui.wm'] = wm0;
end);

test("the game never gets the pad's buttons while XIHQ is on (not even the press that turns controller mode on: the game's Select put its log window in focus); its log taking the focus anyway: Esc to the game, not in an event", function ()
    local pad = require('modules.pad.init');
    local sys0 = {};
    for k, v in pairs(pad.sys) do sys0[k] = v; end
    local on0, ctx0, S0, logAt0 = pad.on, pad.context, pad.S, pad.logAt;
    pad.on, pad.context, pad.S = false, 'off', {};
    pad.sys.on = function () return true; end
    local hide = pad.hidden();
    eq(hide.select, true, 'Select kept from the game before controller mode is on'); eq(hide.a, true);
    pad.S = { enabled = false };
    eq(next((pad.hidden())), nil, 'the pad turned off in XIHQ: the game has it');
    pad.S = {};
    pad.sys.on = function () return false; end
    eq(next((pad.hidden())), nil, 'XIHQ off (or classic): the game has it');
    -- the backstop
    local taps = {};
    pad.sys.tap = function (dik, n) taps[#taps + 1] = dik; end
    local menu, ev = 'logwindo', false;
    pad.sys.menu = function () return menu; end
    pad.sys.event = function () return ev; end
    pad.logAt = nil;
    eq(pad.dropLog(10), false, 'XIHQ off: left be');
    pad.sys.on = function () return true; end
    eq(pad.dropLog(10), true); eq(taps[1], 0x01, 'Esc to the game');
    eq(pad.dropLog(10.1), false, 'not again at once');
    eq(pad.dropLog(10.6), true, 'again, if it kept it');
    ev = true; eq(pad.dropLog(20), false, "an event: its waiting line is the log's");
    ev, menu = false, 'equip'; eq(pad.dropLog(30), false, 'another menu: not this');
    for k, v in pairs(sys0) do pad.sys[k] = v; end
    pad.on, pad.context, pad.S, pad.logAt = on0, ctx0, S0, logAt0;
end);

test("HUD focus in the pad's tick: Select turns it on, the D-pad and A are its (no target steps), Start leaves to the Main Menu", function ()
    local hf = require('modules.pad.hudfocus');
    pad.reset(); fired = {}; state.on = true; navState.here = false;
    pad.hudfocus = hf; hf.toggle(false);
    frame({}); frame({ 'y' }); frame({});
    eq(pad.context, 'field'); fired = {};
    frame({ 'select' }); frame({});
    eq(fired[1], 'hud_focus@field', 'Select: HUD focus');
    hf.toggle(true); fired = {};
    frame({ 'right' }); frame({}); frame({ 'a' }); frame({});
    eq(#fired, 0, 'its, not the field binds');
    frame({ 'start' }); frame({});
    eq(fired[1], 'menu@field', 'Start: the Main Menu'); eq(hf.on, false);
    pad.hudfocus = nil;
end);

test("a window opened from HUD focus (A on the minimap, a Duty List entry...): backed out of (B, or closed), HUD focus again on that element; opened some other way, or the mouse used meanwhile: as before", function ()
    local hf = require('modules.pad.hudfocus');
    pad.reset(); fired = {}; state.on = true; navState.here = false;
    pad.hudfocus = hf; hf.toggle(false);
    pad.nav.otherAt = nil;
    frame({}); frame({ 'y' }); frame({});
    local function onElement(id)
        hf.toggle(true);
        hf.sel = { id = id, x = 1800, y = 40, w = 24, h = 24, group = 'minimap' };
    end
    -- A on the minimap's button: a window opens (the pad goes to the windows)
    onElement('##mini_map');
    navState.here = true; frame({});
    eq(pad.context, 'windows'); eq(hf.on, false, 'the window has the pad');
    eq(pad.hudReturn and pad.hudReturn.sel.id, '##mini_map', 'where it came from, kept');
    frame({}); frame({});
    -- B, B: backed out (a window it opened, then the first): the last one closed
    navState.here = false; frame({});
    eq(pad.context, 'field'); eq(hf.on, true, 'HUD focus again');
    eq(hf.sel and hf.sel.id, '##mini_map', 'on the same element');
    eq(pad.hudReturn, nil);
    -- the element gone: its start (hudfocus finds nothing by id, so it starts over)
    hf.last, hf.items = {}, {};
    hf.frame({}, {}, {});
    eq(hf.sel.id, '##mini_map', 'kept while the HUD is not drawn yet');
    hf.items = { { id = '##xihq_tab1', x = 20, y = 760, w = 70, h = 24, group = 'chat' },
        { id = '##mini_map', x = 1800, y = 40, w = 24, h = 24, group = 'minimap' } };
    hf.frame({}, {}, {});
    eq(hf.sel.id, '##mini_map', 'found again as the HUD is drawn');
    hf.items = { { id = '##xihq_tab1', x = 20, y = 760, w = 70, h = 24, group = 'chat' } };
    hf.sel = { id = '##gone', x = 1, y = 1, w = 9, h = 9 };
    hf.frame({}, {}, {});
    eq(hf.sel.id, '##xihq_tab1', 'gone: the start');
    -- the mouse used in the window: closed, the world as before
    onElement('##mini_map');
    navState.here = true; frame({});
    pad.nav.otherAt = now + 1;
    navState.here = false; frame({});
    eq(hf.on, false, 'the mouse was used: not back to HUD focus');
    pad.nav.otherAt = nil;
    -- a window opened some other way (HUD focus off): nothing kept
    hf.toggle(false);
    navState.here = true; frame({}); eq(pad.hudReturn, nil);
    navState.here = false; frame({}); eq(hf.on, false, 'as before');
    pad.hudfocus = nil;
end);

test("two D-pad directions held (a diagonal): the same one every run (up, down, left, right first), not pairs() order", function ()
    local src = io.open('addon/xihq/modules/pad/nav.lua'):read('*a') .. io.open('addon/xihq/modules/pad/hudfocus.lua'):read('*a');
    eq(src:find('for n in pairs(DIRS)', 1, true), nil, 'no direction picked in pairs() order');
    local hf = require('modules.pad.hudfocus');
    hf.toggle(false); hf.toggle(true);
    hf.items = { { id = 'm', x = 500, y = 500, w = 20, h = 20, group = 'g' }, { id = 'u', x = 500, y = 300, w = 20, h = 20, group = 'g' },
        { id = 'r', x = 700, y = 500, w = 20, h = 20, group = 'g' } };
    hf.sel = { id = 'm', x = 500, y = 500, w = 20, h = 20, group = 'g' };
    hf.frame({ up = true, right = true }, {}, { up = true, right = true });
    eq(hf.sel.id, 'u', 'up before right');
    hf.toggle(false);
end);

test('a target check: changed only when another one is targeted', function ()
    local td = require('modules.testdrive.init');
    local idx = 0;
    td.sys.look = function (what) if what == 'targetidx' then return idx; end
        if what == 'target' then return idx == 0 and 'none' or ('n' .. idx); end end
    local c = steps.check('target none'); eq(td.checkNow(c), true);
    idx = 5; eq(td.checkNow(steps.check('target any')), true);
    local ch = steps.check('target changed');
    eq(td.checkNow(ch), false, 'still 5');
    idx = 6; eq(td.checkNow(ch), true);
    eq(td.checkNow(ch), false, 'the last check saw 6');
end);

test('L1 / R1 in the settings: its pages; elsewhere the windows', function ()
    local nav = require('modules.pad.nav');
    local stepped, raised = {}, nil;
    local wm = { stack = { 'inventory', 'xihqconfig' }, defs = { inventory = {}, xihqconfig = {} },
        isOpen = function () return true; end, escape = function () return false; end };
    local oldWm, oldPages = nav.sys.wm, nav.sys.pages;
    nav.sys.wm = function () return wm; end
    nav.sys.pages = function (id, dir) if id == 'xihqconfig' then stepped[#stepped + 1] = dir; return true; end return false; end
    nav.here = true;
    nav.frame({ r1 = true }, {}, { r1 = true }, {});
    eq(stepped[1], nil, 'on the release, not the press');
    nav.frame({}, {}, {}, { r1 = true });
    eq(stepped[1], 1, 'next page'); eq(wm.focusNext, nil, 'no other window');
    wm.stack = { 'xihqconfig', 'inventory' };
    nav.frame({ l1 = true }, {}, { l1 = true }, {});
    nav.frame({}, {}, {}, { l1 = true });
    eq(#stepped, 1); eq(wm.focusNext, 'xihqconfig', 'the window before');
    nav.leave(); nav.away();
    nav.sys.wm, nav.sys.pages = oldWm, oldPages;
end);

test('a slider under the pad: left / right step it, held faster; elsewhere they move the nav', function ()
    local fed = {};
    local io = { ConfigFlags = 0, BackendFlags = 0, AddKeyEvent = function (_, k, d) fed[k] = d; end,
        AddKeyAnalogEvent = function () end };
    local focused = true;
    local realImgui = package.loaded['imgui'];
    local stub = setmetatable({ GetIO = function () return io; end, IsItemFocused = function () return focused; end,
        SetNavCursorVisible = function () end }, { __index = realImgui });
    package.loaded['imgui'] = stub;
    package.loaded['modules.pad.nav'], package.loaded['modules.ui.widgets'] = nil, nil;
    local nav = require('modules.pad.nav');
    local W = require('modules.ui.widgets');
    local t = 0;
    nav.sys.now = function () return t; end
    nav.sys.wm = function () return { stack = {}, defs = {}, isOpen = function () return false; end }; end
    nav.here = true;
    nav.items = { { id = 'a', x = 0, y = 0, w = 10, h = 10, focused = true }, { id = 'b', x = 20, y = 0, w = 10, h = 10 } };
    nav.frame({ right = true }, {}, { right = true }, {});
    eq(nav.focusTo, 'b', 'not on a slider yet: the pad moves');
    nav.focusTo = nil;
    eq(W.nudge(5, 0, 10, 1), 5, 'no step this frame'); eq(nav.holdLR, true);
    nav.frame({}, {}, {}, {});
    eq(W.nudge(5, 0, 10, 1), 5);
    nav.items = { { id = 'a', x = 0, y = 0, w = 10, h = 10, focused = true }, { id = 'b', x = 20, y = 0, w = 10, h = 10 } };
    t = 1; nav.frame({ right = true }, {}, { right = true }, {});
    eq(nav.focusTo, nil, 'on a slider: the pad keeps still');
    local v = W.nudge(5, 0, 10, 1); eq(v, 6, 'one step');
    t = 1.1; nav.frame({ right = true }, {}, {}, {}); eq(W.nudge(v, 0, 10, 1), v, 'held: waits');
    t = 1.4; nav.frame({ right = true }, {}, {}, {}); eq(W.nudge(v, 0, 10, 1), 7, 'then again');
    t = 3; nav.frame({ right = true }, {}, {}, {}); eq(W.nudge(100, 0, 255, 1), 106, 'held long: faster');
    t = 3.1; nav.frame({}, { lx = -1 }, {}, {}); eq(W.nudge(9, 0, 255, 1), 9, 'the left stick: never the slider (it walks)');
    focused = false; nav.frame({}, {}, {}, {}); eq(W.nudge(4, 0, 10, 1), 4); eq(nav.holdLR, false, 'not on it');
    nav.leave(); nav.away();
    package.loaded['imgui'] = realImgui;
    package.loaded['modules.pad.nav'], package.loaded['modules.ui.widgets'] = nil, nil;
end);

test("tab rows: LB / RB at both ends in gamepad mode only (lit on the row L1 / R1 step); L1 / R1 step the Actions categories", function ()
    require('modules.ui.theme'); require('modules.pad.overlay');   -- (loaded with the real imgui, not this test's)
    local realImgui = package.loaded['imgui'];
    local focused = true;
    package.loaded['imgui'] = setmetatable({ IsWindowFocused = function () return focused; end }, { __index = realImgui });
    package.loaded['modules.pad.nav'], package.loaded['modules.ui.widgets'] = nil, nil;
    local nav = require('modules.pad.nav');
    local W = require('modules.ui.widgets');
    local padm = require('modules.pad.init');
    local wasUse = padm.inUse;
    padm.inUse = function () return false; end
    eq(W.padBadges(), false, 'mouse mode: none'); eq(W.badgeRoom(), 0, 'nor room for them');
    padm.inUse = function () return true; end
    eq(W.padBadges(), true, 'gamepad mode');
    eq(W.badgeRoom() > 0, true, 'room at each end');
    nav.here, nav.frameNo, nav.tabsAt, nav.tabStep = true, 7, nil, 1;
    local cur, live = W.padTabs(3, 3); eq(cur, 1, 'R1: the next, wrapping'); eq(live, true, 'its badges lit');
    cur, live = W.padTabs(2, 1); eq(cur, 1, 'a second row: not stepped'); eq(live, false, 'its badges dim');
    nav.frameNo = 8; focused = false;
    cur, live = W.padTabs(2, 1); eq(live, false, 'a window without the focus: dim');
    -- the windows with pages of their own
    local got;
    local real = package.loaded['modules.ui.windows.actions'];
    package.loaded['modules.ui.windows.actions'] = { step = function (d) got = d; return true; end };
    eq(nav.sys.pages('actions', -1), true, 'Actions: its categories'); eq(got, -1);
    package.loaded['modules.ui.windows.actions'] = { step = function () return false; end };
    eq(nav.sys.pages('actions', 1), false, 'none to step: the next window');
    eq(nav.sys.pages('inventory', 1), false, 'a window without pages');
    package.loaded['modules.ui.windows.actions'] = real;
    padm.inUse = wasUse;
    nav.leave(); nav.away();
    package.loaded['imgui'] = realImgui;
    package.loaded['modules.pad.nav'], package.loaded['modules.ui.widgets'] = nil, nil;
end);

test('set to cross hotbar with the mouse: a menu of the 16 slots of the set shown, each putting it there', function ()
    local cb = require('modules.ui.windows.crossbar');
    local padm = require('modules.pad.init');
    local wasUse = padm.inUse;
    padm.inUse = function () return false; end
    local W = require('modules.ui.widgets');
    local hb = { slots = {} };
    hb.get = function (set, n) return hb.slots[set .. ':' .. n]; end
    hb.put = function (set, n, what) hb.slots[set .. ':' .. n] = what; end
    local savedHb = package.loaded['modules.ui.windows.hotbar'];
    package.loaded['modules.ui.windows.hotbar'] = hb;
    local savedOpen, opened = W.openMenu, nil;
    W.openMenu = function (title, items) opened = { title = title, items = items }; end
    xbar.setSet(2);
    hb.slots['x2:1'] = { name = 'Fire' };
    cb.placeMenu({ kind = 'ma', id = 1, name = 'Cure', from = { 1, 3 } });
    eq(#opened.items, 16); eq(opened.title:find('set 2', 1, true) ~= nil, true);
    eq(opened.items[1][1]:find('Fire', 1, true) ~= nil, true, 'what is on it now');
    opened.items[15][2]();
    eq(hb.slots['x2:15'].name, 'Cure', 'R2 + A'); eq(hb.slots['x2:15'].from, nil, 'not a move');
    W.openMenu = savedOpen;
    package.loaded['modules.ui.windows.hotbar'] = savedHb;
    padm.inUse = wasUse;
    xbar.setSet(1);
end);

test('popup and page checks: open, by title, changed', function ()
    local td = require('modules.testdrive.init');
    local seen = { popup = 'closed', page = 'none' };
    td.sys.look = function (what) return seen[what] or '?'; end
    eq(td.checkNow(steps.check('popup closed')), true);
    eq(td.checkNow(steps.check('popup open')), false);
    seen.popup = 'open: Cure';
    eq(td.checkNow(steps.check('popup open')), true); eq(td.checkNow(steps.check('popup cure')), true, 'by its title');
    seen.page = 'controller.main';
    eq(td.checkNow(steps.check('page controller.main')), true);
    eq(td.checkNow(steps.check('page changed')), false, 'the same page');
    seen.page = 'chat.window';
    eq(td.checkNow(steps.check('page changed')), true);
end);

test('a window the pad is sent to: its first button takes the pad, once it holds it no more asks', function ()
    local realImgui = package.loaded['imgui'];
    local focused, asked = false, {};
    local stub = setmetatable({ IsItemFocused = function () return focused; end, IsWindowFocused = function () return true; end,
        SetKeyboardFocusHere = function (o) asked[#asked + 1] = o; end }, { __index = realImgui });
    package.loaded['imgui'] = stub;
    package.loaded['modules.pad.nav'], package.loaded['modules.ui.widgets'] = nil, nil;
    local nav = require('modules.pad.nav');
    local W = require('modules.ui.widgets');
    nav.sys.wm = function () return { stack = { 'padmenu' }, defs = { padmenu = {} }, isOpen = function () return true; end }; end
    nav.frameNo = 1;
    eq(nav.go('padmenu'), true); eq(nav.wantInit, true);
    W.navItem('r1', 0, 0, 100, 30); W.navItem('r2', 0, 30, 100, 30);
    eq(#asked, 1, 'the first button, once a frame'); eq(asked[1], -1);
    nav.frameNo = 2; focused = true;
    W.navItem('r1', 0, 0, 100, 30); eq(nav.wantInit, false, 'it has the pad'); eq(#asked, 1);
    focused = false; W.navItem('r2', 0, 30, 100, 30);
    -- next frame: down from r1 goes to r2, which takes the focus as it's drawn
    nav.sys.now = function () return 5; end
    nav.frame({ down = true }, {}, { down = true }, {});
    eq(nav.focusTo, 'r2', 'down: the one below');
    focused = true; W.navItem('r1', 0, 0, 100, 30); eq(#asked, 1, 'not r1');
    focused = false; W.navItem('r2', 0, 30, 100, 30); eq(#asked, 2, 'r2 takes it'); eq(nav.focusTo, nil);
    nav.here = false;
    package.loaded['imgui'] = realImgui;
    package.loaded['modules.pad.nav'], package.loaded['modules.ui.widgets'] = nil, nil;
end);

test('the D-pad: the nearest button its way, on the line first; nothing past the edge', function ()
    local nav = require('modules.pad.nav');
    local cur = { id = 'c', x = 100, y = 100, w = 40, h = 40 };
    local items = { cur,
        { id = 'below', x = 100, y = 150, w = 40, h = 40 }, { id = 'belowfar', x = 100, y = 300, w = 40, h = 40 },
        { id = 'diag', x = 160, y = 145, w = 40, h = 40 }, { id = 'right', x = 150, y = 100, w = 40, h = 40 },
        { id = 'above', x = 100, y = 40, w = 40, h = 40 } };
    eq(nav.nearest(items, cur, 'down').id, 'below');
    eq(nav.nearest(items, cur, 'right').id, 'right');
    eq(nav.nearest(items, cur, 'up').id, 'above');
    eq(nav.nearest(items, cur, 'left'), nil, 'none that way');
end);

test('a pad plugged in after the game started: said once, only while no pad input came in', function ()
    local pad = require('modules.pad.init');
    local t, said, probes = 100, 0, 0;
    local was = { now = pad.sys.now, on = pad.sys.on, probe = pad.sys.probe };
    pad.sys.now = function () return t; end
    pad.sys.on = function () return true; end
    pad.sys.probe = function () probes = probes + 1; return probes >= 2; end
    pad.onLate = function () said = said + 1; end
    pad.on, pad.lateSaid, pad.lateAt, pad.xiPolls = false, nil, nil, 0;
    pad.L.di.t = nil;
    pad.tick(); eq(probes, 1); eq(said, 0, 'none plugged in');
    t = 101; pad.tick(); eq(probes, 1, 'not every frame');
    t = 103.5; pad.tick(); eq(probes, 2); eq(said, 1, 'one now');
    t = 110; pad.tick(); eq(probes, 2, 'said: no more looking'); eq(said, 1);
    pad.lateSaid, pad.lateAt, pad.xiPolls = nil, nil, 5;
    t = 120; pad.tick(); eq(probes, 2, 'the game reads a pad: never asked');
    pad.sys.now, pad.sys.on, pad.sys.probe = was.now, was.on, was.probe;
    pad.onLate, pad.lateSaid, pad.lateAt, pad.xiPolls = nil, nil, nil, 0;
end);

test("the game's gamepad option: the boot config first, else the registry by language", function ()
    local g = require('modules.pad.gamesetting');
    local was = { boot = g.sys.boot, lang = g.sys.lang, registry = g.sys.registry };
    eq(g.parse('-1'), nil); eq(g.parse(nil), nil);
    local m = g.parse('1,1,0,0,1,1'); eq(m.gamepad, true); eq(m.xinput, true);
    local asked = {};
    g.sys.lang = function () return 3; end
    g.sys.registry = function (k) asked[#asked + 1] = k; if k == 'PlayOnlineUS' then return '0,0,0,0,0,1'; end end
    g.sys.boot = function () return '-1'; end
    g.reset(); eq(g.problem(), g.OFF, 'registry: gamepad off'); eq(asked[1], 'PlayOnlineEU', 'its language first');
    g.sys.boot = function () return '1,0,0,0,0,0'; end
    g.reset(); eq(g.problem(), g.NO_XINPUT, 'the boot config wins');
    g.sys.boot = function () return '1,0,0,0,0,1'; end
    g.reset(); eq(g.problem(), nil, 'fine');
    g.sys.boot = function () error('no ashita'); end
    g.sys.registry = function () return nil; end
    g.reset(); eq(g.problem(), nil, 'unknown: says nothing');
    g.sys.boot, g.sys.lang, g.sys.registry = was.boot, was.lang, was.registry; g.reset();
end);

test('the right stick up / down: turned over for the game by default, the pad setting decides over the game setting', function ()
    local pad = require('modules.pad.init');
    local input = require('modules.pad.input');
    eq(input.flipXInput(1000), -1000); eq(input.flipXInput(-32768), 32767); eq(input.flipXInput(32767), -32767);
    eq(input.flipDInput(0, { lo = 0, hi = 65535 }), 65535); eq(input.flipDInput(40000, nil), 25535);
    eq(input.flipDInput(-500, { lo = -32768 }), 500); eq(input.flipDInput(200, { lo = 0, hi = 255 }), 55);
    local was = { now = pad.sys.now, g = pad.sys.gameInvert, S = pad.S, on = pad.on, ctx = pad.context };
    local t, game, gameX = 0, false, false;
    pad.sys.now = function () return t; end
    pad.sys.gameInvert = function (axis) if axis == 'x' then return gameX; end return game; end
    pad.S, pad.on, pad.context, pad.gameInvAt = {}, true, 'field', {};
    eq(pad.invertX(), true, 'left / right: on by default too');
    pad.S.invert_x = false; eq(pad.invertX(), false, 'left / right turned off'); eq(pad.invertY(), true, 'up / down its own');
    pad.S.invert_x = nil; gameX = true; t = 0.7; eq(pad.invertX(), false, "the game's left / right reversed: left as it is");
    gameX, pad.gameInvAt = false, {};
    eq(pad.invertY(), true, 'on by default');
    pad.S.invert_y = false; eq(pad.invertY(), false, 'turned off');
    pad.S.invert_y = nil; game = true; t = 1.5;
    eq(pad.invertY(), false, 'the game already turns it over: left as it is');
    pad.S.invert_y = false; eq(pad.invertY(), true, 'off, the game turning it over: turned back');
    pad.context = 'off'; eq(pad.invertY(), false, 'not while controller mode is off');
    -- the game's copy of an XInput read
    pad.context, pad.S.invert_y, game, t, pad.gameInvAt = 'field', nil, false, 2, {};
    local ffi = require('ffi');
    local raw, out = ffi.new('xihq_xinput_state'), ffi.new('xihq_xinput_state');
    raw.Gamepad.sThumbRY, out.Gamepad.sThumbRY = 20000, 20000;
    raw.Gamepad.sThumbRX, out.Gamepad.sThumbRX = -9000, -9000;
    pad.xinput_state({ state = raw, state_modified = out });
    eq(tonumber(out.Gamepad.sThumbRY), -20000, 'the game reads it turned over');
    eq(tonumber(out.Gamepad.sThumbRX), 9000, 'left / right too');
    eq(tonumber(raw.Gamepad.sThumbRY), 20000, 'XIHQ reads it as it is'); eq(tonumber(raw.Gamepad.sThumbRX), -9000);
    pad.sys.now, pad.sys.gameInvert, pad.S, pad.on, pad.context, pad.gameInvAt = was.now, was.g, was.S, was.on, was.ctx, {};
end);

-- XIHQ's camera turns by the right stick in the field (camera.padTakes): the game's copy reaches it centred, or the
-- game's own camera turned as well. With XIHQ's camera off: handed to the game, turned over, as before.
test("the right stick: centred for the game while XIHQ's camera takes it, handed over otherwise", function ()
    local pad = require('modules.pad.init');
    local ffi = require('ffi');
    local was = { now = pad.sys.now, g = pad.sys.gameInvert, S = pad.S, on = pad.on, ctx = pad.context,
        cam = package.loaded['modules.camera.init'] };
    local takes = true;
    package.loaded['modules.camera.init'] = { padTakes = function () return takes; end };
    pad.sys.now = function () return 5; end
    pad.sys.gameInvert = function () return false; end
    pad.S, pad.on, pad.context, pad.gameInvAt = {}, true, 'field', {};
    local _, sticks, right = pad.hidden();
    eq(sticks, false, "the left stick still the game's"); eq(right, true, "the right stick XIHQ's camera's");
    local raw, out = ffi.new('xihq_xinput_state'), ffi.new('xihq_xinput_state');
    raw.Gamepad.sThumbRX, out.Gamepad.sThumbRX = 25000, 25000;
    raw.Gamepad.sThumbRY, out.Gamepad.sThumbRY = -12000, -12000;
    raw.Gamepad.sThumbLX, out.Gamepad.sThumbLX = 30000, 30000;
    pad.xinput_state({ state = raw, state_modified = out });
    eq(tonumber(out.Gamepad.sThumbRX), 0, 'centred for the game'); eq(tonumber(out.Gamepad.sThumbRY), 0);
    eq(tonumber(out.Gamepad.sThumbLX), 30000, 'the left stick moves the character');
    eq(tonumber(raw.Gamepad.sThumbRX), 25000, 'XIHQ reads it as it is');
    takes = false;
    _, _, right = pad.hidden(); eq(right, false, "XIHQ's camera off: the game's");
    out.Gamepad.sThumbRX = 25000;
    pad.xinput_state({ state = raw, state_modified = out });
    eq(tonumber(out.Gamepad.sThumbRX), -25000, 'handed over, turned over as before');
    package.loaded['modules.camera.init'] = nil;
    _, _, right = pad.hidden(); eq(right, false, "no camera module: the game's");
    package.loaded['modules.camera.init'] = was.cam;
    pad.sys.now, pad.sys.gameInvert, pad.S, pad.on, pad.context, pad.gameInvAt = was.now, was.g, was.S, was.on, was.ctx, {};
end);

test('L1 / R1 step the tabs of a window (wrapping), L2 + L1 / R1 the windows; LB / RB hints while the pad is in use', function ()
    local realImgui = package.loaded['imgui'];
    local stub = setmetatable({ IsWindowFocused = function () return true; end }, { __index = realImgui });
    package.loaded['imgui'] = stub;
    package.loaded['modules.pad.nav'], package.loaded['modules.ui.widgets'] = nil, nil;
    local nav = require('modules.pad.nav');
    local W = require('modules.ui.widgets');
    local t = 10;
    nav.sys.now = function () return t; end
    local cycled = {};
    nav.cycle = function (dir) cycled[#cycled + 1] = dir; end
    nav.sys.pages = function () return false; end
    nav.sys.wm = function () return { stack = { 'character' }, defs = { character = {} }, isOpen = function () return true; end,
        escape = function () end }; end
    nav.here = true;
    -- a frame: no tabs drawn yet, R1 goes to the next window
    nav.frame({ r1 = true }, {}, { r1 = true }, {});
    nav.frame({}, {}, {}, { r1 = true });
    eq(cycled[1], 1, 'no tabs: the next window');
    local cur, hints = W.padTabs(6, 1); eq(cur, 1); eq(hints, true, 'the row L1 / R1 step: lit');
    eq(select(1, W.padTabs(3, 2)), 2, 'a second tab bar the same frame: left be');
    -- next frame: the window has tabs, R1 steps them
    nav.frame({ r1 = true }, {}, { r1 = true }, {}); W.padTabs(6, 6);
    nav.frame({}, {}, {}, { r1 = true });
    eq(#cycled, 1, 'tabs: not the windows'); eq(nav.tabStep, 1);
    eq(select(1, W.padTabs(6, 6)), 1, 'past the last: the first');
    nav.frame({ l1 = true }, {}, { l1 = true }, {}); W.padTabs(6, 1);
    nav.frame({}, {}, {}, { l1 = true });
    eq(select(1, W.padTabs(6, 1)), 6, 'before the first: the last');
    nav.frame({ l2 = true, r1 = true }, {}, { r1 = true }, {}); W.padTabs(6, 3);
    nav.frame({ l2 = true }, {}, {}, { r1 = true });
    eq(cycled[2], 1, 'L2 + R1: the next window'); eq(nav.tabStep, 0);
    nav.frame({ l1 = true }, {}, { l1 = true }, {}); W.padTabs(6, 3);
    nav.frame({ l1 = true, r3 = true }, {}, { r3 = true }, {}); W.padTabs(6, 3);
    nav.frame({}, {}, {}, { l1 = true, r3 = true });
    eq(nav.tabStep, 0, 'L1 with another button (LB + R3): no tab'); eq(#cycled, 2);
    eq(select(1, W.padTabs(6, 3)), 3, 'and the tab stays');
    -- its LB / RB lit: the row the shoulders step (shown by the input mode: W.padBadges), a click or not
    t = 12; nav.mouseSeen(0x201, 101, 100);
    nav.frame({}, {}, {}, {}); eq(select(2, W.padTabs(6, 3)), true, 'still the row L1 / R1 step');
    -- a second row (Inventory's bags, the Journal's Current / Complete): L2 or R2 held + L1 / R1
    local n0 = #cycled;
    nav.frame({}, {}, {}, {}); W.padTabs(6, 3); eq(select(2, W.padSubTabs(3, 1)), true, 'a second row: stepped');
    eq(select(2, W.padSubTabs(2, 1)), false, 'a third: not');
    nav.frame({ l2 = true, r1 = true }, {}, { r1 = true }, {}); W.padTabs(6, 3); W.padSubTabs(3, 1);
    nav.frame({ l2 = true }, {}, {}, { r1 = true });
    eq(nav.subStep, 1, 'L2 + R1: the second row'); eq(nav.tabStep, 0, 'not the first'); eq(#cycled, n0, 'nor the windows');
    eq(select(1, W.padTabs(6, 3)), 3, 'the first row stays');
    eq(select(1, W.padSubTabs(3, 3)), 1, 'past the last: the first');
    nav.frame({ r2 = true, l1 = true }, {}, { l1 = true }, {}); W.padTabs(6, 3); W.padSubTabs(3, 1);
    nav.frame({ r2 = true }, {}, {}, { l1 = true });
    eq(select(1, W.padSubTabs(3, 1)), 3, 'R2 + L1: the one before, wrapping');
    nav.frame({ l2 = true, r1 = true }, {}, { r1 = true }, {}); W.padTabs(6, 3);
    nav.frame({ l2 = true }, {}, {}, { r1 = true });
    eq(#cycled, n0 + 1, 'no second row: L2 + R1 the next window, as before'); eq(nav.subStep, 0);
    nav.here = false;
    package.loaded['imgui'] = realImgui;
    package.loaded['modules.pad.nav'], package.loaded['modules.ui.widgets'] = nil, nil;
end);

test('R1 held alone in the field: CHANGE SET up after a moment, a button picks the set, nothing else fires; the pad or the mouse, whichever was used last, with a hold against flicker', function ()
    pad.reset(); fired = {}; state.on = true; navState.here = false;
    xbar.S = xbar.S or {}; xbar.setSet(1);
    frame({}); frame({ 'y' }); frame({});   -- (on, in the field)
    eq(pad.context, 'field'); fired = {};
    now = now + 1; frame({ 'r1' });
    eq(pad.picking(), false, 'not at once: a tap steps');
    now = now + 0.2; frame({ 'r1' });
    eq(pad.picking(), true, 'held: CHANGE SET');
    frame({ 'r1', 'b' });
    eq(xbar.set(), 2, 'R1 + B: set 2'); eq(#fired, 0, 'nothing else fired');
    frame({ 'r1' }); frame({ 'r1', 'left' });
    eq(xbar.set(), 8, 'R1 + left: set 8');
    now = now + 0.5; frame({});
    eq(pad.picking(), false, 'let go: gone'); eq(xbar.set(), 8, 'held: no step on letting go');
    -- the input in use: by the mode alone, whatever was used last
    local nav = { otherAt = -1 };
    local had, hadS = pad.nav, pad.S;
    pad.S = { input_mode = 'pad' };
    pad.nav = setmetatable(nav, { __index = had });
    nav.otherAt = now + 1; now = now + 2;
    eq(pad.inUse(), true, 'gamepad mode: the mouse used since, still the pad');
    pad.S = { input_mode = 'mouse' }; frame({ 'a' }); frame({});
    eq(pad.inUse(), false, 'mouse mode: the pad pressed, still the mouse');
    pad.nav, pad.S = had, hadS;
end);

test("input mode: mouse (and not chosen) keeps the HUD the mouse's, gamepad always the pad's, auto by the last input; the first pad asks once, through the prompts guard", function ()
    local hadS, hadOn, hadNav = pad.S, pad.on, pad.nav;
    local nav = { otherAt = 1e9, here = true };
    pad.nav = nav;
    pad.S = {}; pad.on = true;
    local saves = 0; pad.save = function () saves = saves + 1; end
    eq(pad.inputMode(), nil, 'not chosen'); eq(pad.inUse(), false, 'not chosen: the mouse');
    pad.setInputMode('pad'); eq(pad.inUse(), true, 'gamepad, the mouse used since: still the pad'); eq(saves, 1);
    local realNav = require('modules.pad.nav');
    local wasHere, wasPad, wasOther = realNav.here, realNav.padAt, realNav.otherAt;
    realNav.here, realNav.padAt, realNav.otherAt = true, 0, 1e9;
    eq(realNav.padActive(), true, 'gamepad: the hand stays');
    pad.setInputMode('mouse'); eq(pad.inUse(), false, 'mouse');
    eq(realNav.padActive(), false, 'mouse used last');
    realNav.here, realNav.padAt, realNav.otherAt = wasHere, wasPad, wasOther;
    eq(pad.setInputMode('nonsense'), false);
    local realNav2 = require('modules.pad.nav');
    realNav2.focusRect = { id = 'x' }; pad.setInputMode('pad');
    eq(realNav2.focusRect, nil, 'a switch: the hand not left where the mouse clicked');
    pad.setInputMode('mouse');
    eq(pad.flipInputMode(), 'pad', 'flip from the mouse: gamepad'); eq(pad.flipInputMode(), 'mouse', 'and back');

    -- the prompt
    local ask = require('modules.pad.padask');
    local said = {};
    ask.say = function (t) said[#said + 1] = t; end
    ask.reset(); pad.S = {}; pad.on = false;
    ask.tick(true); eq(ask.asking, nil, 'no pad used yet');
    pad.on = true;
    ask.tick(false); eq(ask.asking, nil, 'not settled');
    local prompts = require('modules.ui.prompts');
    eq(prompts.ORDER[#prompts.ORDER - 3], 'pad', 'last of the load prompts but Tab targeting, right-click and menu reports');
    ask.tick(true); eq(ask.asking ~= nil, true, 'asks');
    eq(ask.QUESTION, 'Use gamepad mode?'); eq(ask.YES, 'Yes'); eq(ask.NO, 'No'); eq(ask.AUTO, nil, 'no Auto box');
    ask.answer(true); eq(pad.inputMode(), 'pad', 'Yes: gamepad');
    ask.tick(true); eq(ask.asking, nil, 'answered: once');
    pad.S = {}; ask.tick(true); ask.answer(false); eq(pad.inputMode(), 'mouse', 'No: mouse');
    -- Auto-detect is gone: saved as auto, the pad's once one is here, the mouse's till then
    pad.S = { input_mode = 'auto' }; pad.on = false;
    eq(pad.inputMode(), 'mouse', 'auto, no pad yet: mouse'); eq(pad.S.input_mode, 'auto', '(kept till one is)');
    pad.on = true; eq(pad.inputMode(), 'pad', 'a pad here: gamepad'); eq(pad.S.input_mode, 'pad', 'and saved');
    eq(pad.setInputMode('auto'), false, 'no auto to set');
    pad.S = { input_mode = 'mouse' };
    eq(#said, 1, 'and where to change it');
    pad.S, pad.on, pad.nav, pad.save = hadS, hadOn, hadNav, nil;
end);

test("Set to cross hotbar with the pad (the Hotbar Palette): the windows step aside, no menu with it; L2 / R2 + a button puts it there at once; both held: the expanded half, the first held picks; R1 + a button the set first; B leaves; nothing reaches the windows", function ()
    local cb = require('modules.ui.windows.crossbar');
    local put = {};
    local savedHb = package.loaded['modules.ui.windows.hotbar'];
    package.loaded['modules.ui.windows.hotbar'] = { put = function (name, n, v) put[#put + 1] = { name, n, v.name }; end };
    xbar.S = xbar.S or {}; xbar.setSet(2);
    local W = require('modules.ui.widgets');
    W.menu = { title = 'something' };
    cb.placeMenu({ name = 'Cure', kind = 'ma', id = 1, from = 'x' }, true);
    eq(cb.assigning ~= nil, true, 'the pad: the palette'); eq(W.menu, nil, 'no menu with it');
    eq(cb.visible(), true, 'the bar up'); eq(cb.placing(), true, 'the windows step aside');
    cb.placeMenu({ name = 'Other' }); eq(cb.assigning.what.name, 'Cure', 'one at a time');
    eq(cb.assignInput({}, { up = true }), true, 'a D-pad press alone: taken, nothing put'); eq(#put, 0);
    eq(cb.assignInput({}, { a = true }), true, 'A alone: nothing'); eq(#put, 0);
    eq(cb.assignInput({ r2 = true }, { r2 = true }), true); eq(cb.assigning.side, 'R', 'R2 held: its half');
    cb.assignInput({ r2 = true, up = true }, { up = true });
    eq(put[1][1], 'x2'); eq(put[1][2], 9, 'R2 + up: slot 9 of set 2'); eq(put[1][3], 'Cure'); eq(cb.assigning, nil, 'back to the window');
    -- both held: the expanded hold's half (set 8 Left to start, L2 first)
    cb.assign({ name = 'Fire' });
    cb.assignInput({ l2 = true }, { l2 = true }); cb.assignInput({ l2 = true, r2 = true }, { r2 = true });
    eq(cb.assigning.side, 'LR');
    cb.assignInput({ l2 = true, r2 = true, a = true }, { a = true });
    eq(put[2][1], 'x8'); eq(put[2][2], 7, 'L2 > R2 + A: set 8 Left, its A');
    -- R1: the set first
    cb.assign({ name = 'Stone' });
    cb.assignInput({ r1 = true }, { r1 = true }); eq(cb.assigning.r1, true, 'CHANGE SET up');
    cb.assignInput({ r1 = true, x = true }, { x = true }); eq(xbar.set(), 4, 'R1 + X: set 4');
    cb.assignInput({}, {}); eq(xbar.set(), 4, 'let go: no step');
    cb.assignInput({ l2 = true }, { l2 = true }); cb.assignInput({ l2 = true, b = true }, { b = true });
    eq(put[3][1], 'x4'); eq(put[3][2], 6, 'L2 + B: into set 4');
    cb.assign({ name = 'Water' });
    cb.assignInput({}, { b = true }); eq(cb.assigning, nil, 'B: out'); eq(#put, 3);
    eq(cb.assignInput({}, { a = true }), false, "not placing: not the bar's");
    eq(cb.placing(), false);
    package.loaded['modules.ui.windows.hotbar'] = savedHb;
end);

test("the Hotbar Palette always ends: X that opened it never reopens it (B, placed); Esc; the window it stepped aside from closed; the set changed but by its R1; off screen; an error", function ()
    local cb = require('modules.ui.windows.crossbar');
    local put = {};
    local savedHb, savedWm, savedNav = package.loaded['modules.ui.windows.hotbar'], package.loaded['modules.ui.wm'], package.loaded['modules.pad.nav'];
    local hb = { put = function (name, n, v) put[#put + 1] = { name, n, v.name }; end, get = function () return nil; end };
    package.loaded['modules.ui.windows.hotbar'] = hb;
    local open = { actions = true };
    package.loaded['modules.ui.wm'] = { isOpen = function (id) return open[id] == true; end };
    local nav = { windows = function () local o = {}; for id in pairs(open) do o[#o + 1] = id; end return o; end };
    package.loaded['modules.pad.nav'] = nav;
    cb.assigning = nil;
    local ok, err = pcall(function ()
        xbar.S = xbar.S or {}; xbar.setSet(1);
        -- X on an action: nav read X this frame, the row opened the palette
        nav.rightNow, nav.cur, nav.focusTo = true, '##act:Cure', nil;
        cb.placeMenu({ name = 'Cure', kind = 'ma', id = 1 }, true);
        eq(nav.rightNow, false, 'the X that opened it: let go at once');
        nav.rightNow = true;   -- (as before: the frames the palette takes never reach nav)
        cb.assignInput({}, { b = true });
        eq(cb.assigning, nil, 'B: out'); eq(nav.rightNow, false, 'and X not still pressed for the window');
        eq(nav.focusTo, '##act:Cure', 'back on the action it came from');
        nav.focusTo = nil;
        nav.rightNow = true; cb.assign({ name = 'Fire' });
        cb.assignInput({ l2 = true }, { l2 = true }); cb.assignInput({ l2 = true, up = true }, { up = true });
        eq(#put, 1); eq(cb.assigning, nil, 'placed: out'); eq(nav.rightNow, false, 'placed: X not still pressed');
        -- Esc
        cb.assign({ name = 'Stone' });
        eq(cb.endAssign('Esc'), true, 'Esc: out'); eq(cb.assigning, nil); eq(cb.endAssign('Esc'), false, "not up: not Esc's");
        -- the window it stepped aside from closed
        cb.assign({ name = 'Aero' }); eq(cb.assigning.windows[1], 'actions');
        nav.focusTo = nil; open.actions = nil;
        eq(cb.assignInput({}, { a = true }), false, 'its window closed: out, the press goes on'); eq(cb.assigning, nil);
        eq(nav.focusTo, nil, 'its window closed: no focus sent');
        open.actions = true;
        -- the set changed (not by its R1): out; by its R1: stays
        cb.assign({ name = 'Water' });
        cb.assignInput({ r1 = true }, { r1 = true }); cb.assignInput({ r1 = true, y = true }, { y = true });
        cb.assignInput({}, {}); eq(cb.assigning ~= nil, true, 'R1 + Y: set 1, still placing');
        cb.assignInput({ r1 = true }, { r1 = true }); cb.assignInput({}, {});
        eq(xbar.set(), 2, 'R1 tapped: set 2'); eq(cb.assigning ~= nil, true, 'still placing');
        xbar.setSet(5);
        eq(cb.assignInput({}, {}), false); eq(cb.assigning, nil, 'set changed elsewhere: out');
        -- the input mode switched (pad to mouse, mouse to pad): out
        local padm = require('modules.pad.init');
        local hadS = padm.S;
        padm.S = { input_mode = 'pad' };
        cb.assign({ name = 'Dia' }); eq(cb.assigning.mode, 'pad');
        cb.assignInput({}, {}); eq(cb.assigning ~= nil, true, 'same mode: stays');
        padm.S.input_mode = 'mouse';
        eq(cb.assignInput({}, {}), false); eq(cb.assigning, nil, 'to the mouse: out');
        cb.assign({ name = 'Banish' }); eq(cb.assigning.mode, 'mouse');
        padm.S.input_mode = 'pad';
        cb.assignInput({}, {}); eq(cb.assigning, nil, 'to the pad: out');
        -- Mouse mode: right-click's Set to cross hotbar... is a menu of the slots, no palette (Esc closes menus)
        padm.S.input_mode = 'mouse';
        local Wd = require('modules.ui.widgets');
        local hadOpen = Wd.openMenu;
        local menu;
        Wd.openMenu = function (title, items) menu = { title = title, items = items }; end
        cb.placeMenu({ name = 'Holy', kind = 'ma', id = 2 });
        Wd.openMenu = hadOpen;
        eq(cb.assigning, nil, 'mouse: no palette'); eq(menu ~= nil and #menu.items, 16, 'the 16 slots');
        padm.S = hadS;
        -- not drawn (the bar hidden): out after ASSIGN_UNSEEN frames, never before
        cb.assign({ name = 'Thunder' });
        for _ = 1, cb.ASSIGN_UNSEEN do cb.assignInput({}, {}); end
        eq(cb.assigning ~= nil, true, 'undrawn a moment: stays');
        cb.assignInput({}, {}); eq(cb.assigning, nil, 'undrawn longer: out');
        -- an error placing: out, never stuck
        hb.put = function () error('boom'); end
        cb.assign({ name = 'Blizzard' });
        cb.assignInput({ r2 = true }, { r2 = true });
        eq(cb.assignInput({ r2 = true, a = true }, { a = true }), true, 'the press taken');
        eq(cb.assigning, nil, 'an error: out');
    end);
    cb.assigning = nil;
    package.loaded['modules.ui.windows.hotbar'], package.loaded['modules.ui.wm'], package.loaded['modules.pad.nav'] = savedHb, savedWm, savedNav;
    if not ok then error(err, 0); end
end);

test('cross hotbar controls: toggle (a tap up, again down), mixed (a tap stays, a hold lets go); the WXHB timer and return; pet rows; display types; WXHB boxes', function ()
    local t = 0;
    local wasNow = xbar.sys.now;
    xbar.sys.now = function () return t; end
    xbar.S = xbar.S or {}; xbar.reset();
    xbar.S.xb_mode = 'toggle';
    xbar.trigger('l2', true, { l2 = true }); t = 0.1; xbar.trigger('l2', false, {});
    eq(xbar.side, 'L', 'toggle: up after a tap');
    t = 1; xbar.trigger('r2', true, { r2 = true }); xbar.trigger('r2', false, {});
    eq(xbar.side, 'R', 'the other trigger: its own');
    t = 2; xbar.trigger('r2', true, { r2 = true }); xbar.trigger('r2', false, {});
    eq(xbar.side, nil, 'the same again: down');
    xbar.S.xb_mode = 'mixed';
    t = 3; xbar.trigger('l2', true, { l2 = true }); t = 3.1; xbar.trigger('l2', false, {});
    eq(xbar.side, 'L', 'mixed: a tap stays');
    t = 4; xbar.trigger('l2', true, { l2 = true }); xbar.trigger('l2', false, {});
    eq(xbar.side, nil, 'tapped again: down');
    t = 5; xbar.trigger('l2', true, { l2 = true }); t = 5.6; xbar.trigger('l2', false, {});
    eq(xbar.side, nil, 'held: let go, as hold');
    xbar.S.xb_mode = nil;
    -- the double tap's window and going back after a WXHB slot
    xbar.S.xb_double, xbar.S.xb_wx_timer = true, 20;
    t = 10; xbar.trigger('l2', true, { l2 = true }); xbar.trigger('l2', false, {});
    t = 10.25; xbar.trigger('l2', true, { l2 = true });
    eq(xbar.side, 'L', 'past 0.2 s: not a double tap'); xbar.trigger('l2', false, {});
    t = 11; xbar.trigger('l2', true, { l2 = true }); xbar.trigger('l2', false, {});
    t = 11.15; xbar.trigger('l2', true, { l2 = true });
    eq(xbar.side, 'LL', 'within it: the WXHB eight');
    xbar.S.xb_wx_return = true;
    local wasUse = xbar.sys.use; local usedAt = {};
    xbar.sys.use = function (set, n) usedAt[#usedAt + 1] = set .. ':' .. n; end
    xbar.press('a'); eq(usedAt[1], 'x8:7', 'L2 x2 + A: set 8 Left, its A'); eq(xbar.side, 'L', 'back to L2');
    xbar.trigger('l2', false, {});
    -- pet rows
    xbar.S.xb_pet = true;
    local wasPet = xbar.sys.petOut;
    xbar.sys.petOut = function () return true; end
    eq(select(1, xbar.ref('L', 3)), 'pet1'); eq(select(1, xbar.ref('R', 2)), 'pet2'); eq(select(2, xbar.ref('R', 2)), 2);
    eq(select(1, xbar.ref('LR', 2)), 'x8', 'the expanded hold: its source, not the pet');
    -- the pet set is a set of its own: R1 to yours and back; a set picked leaves it
    local setWas = xbar.set();
    xbar.step(1); eq(select(1, xbar.ref('L', 3)), xbar.setName(), 'R1: your set'); eq(xbar.set(), setWas, 'the same set');
    xbar.step(1); eq(select(1, xbar.ref('L', 3)), 'pet1', 'R1 again: the pet set');
    xbar.pickSet('b'); eq(xbar.set(), 2, 'a set picked'); eq(select(1, xbar.ref('L', 3)), 'x2', 'yours, not the pet');
    xbar.sys.petOut = function () return false; end
    eq(select(2, xbar.ref('R', 2)), 10, 'no pet: the set');
    xbar.step(1); eq(xbar.set(), 3, 'no pet: R1 steps the sets');
    xbar.sys.petOut = function () return true; end
    eq(select(1, xbar.ref('R', 2)), 'pet2', 'out again: the pet set is up');
    xbar.S.xb_pet = nil;
    eq(select(1, xbar.ref('R', 2)), 'x3', 'the option off: never the pet');
    xbar.setSet(setWas);
    xbar.sys.petOut, xbar.S.xb_pet, xbar.S.xb_wx_return, xbar.sys.use = wasPet, nil, nil, wasUse;
    -- display types
    local cb = require('modules.ui.windows.crossbar');
    eq(select(1, cb.place('R', false)), 1); eq(select(2, cb.place('R', true)), 1);
    xbar.S.xb_layout = 'paired';
    eq(select(1, cb.place('R', false)), 0, 'paired: the D-pads left'); eq(select(2, cb.place('R', false)), 1);
    eq(select(1, cb.place('L', true)), 1, 'the buttons right');
    xbar.S.xb_layout = nil;
    -- the WXHB boxes
    eq(cb.wxSeparate(), true);
    local padm = require('modules.pad.init'); local wasUse2 = padm.inUse;
    padm.inUse = function () return true; end
    xbar.S.xb_wx_always = false;
    xbar.side = 'LL'; eq(cb.wxVisible('LL'), true); eq(cb.wxVisible('RR'), false, 'only the one held');
    xbar.S.xb_wx_always = nil; eq(cb.wxVisible('RR'), true, 'always, to start');
    xbar.S.xb_double = false; eq(cb.wxVisible('LL'), false, 'no double tap: none');
    eq(cb.opacity(true, false), 1); xbar.S.xb_alpha_inactive = 40; eq(cb.opacity(false, true), 0.4);
    padm.inUse = wasUse2;
    xbar.S.xb_wx_always, xbar.S.xb_double, xbar.S.xb_wx_timer, xbar.S.xb_alpha_inactive = nil, nil, nil, nil;
    xbar.reset(); xbar.sys.now = wasNow;
end);

test('a control on two buttons: the second slot binds and finds, taking the button from whatever had it; cleared; reset', function ()
    binds.reset();
    eq(binds.keyFor('jump', 2), '', 'none to start');
    binds.assign('jump', 'l1+down', 2);
    eq(binds.find('l1+down'), 'jump', 'the second button works'); eq(binds.find('y'), 'jump', 'and the first');
    local moved = binds.assign('menu', 'y', 2);
    eq(moved, 'Jump', 'Y taken from Jump'); eq(binds.keyFor('jump', 1), ''); eq(binds.find('y'), 'menu');
    binds.assign('menu', 'start', 2);
    eq(binds.keyFor('menu', 1), '', 'its own first slot gives it up too'); eq(binds.find('start'), 'menu');
    binds.assign('jump', '', 2); eq(binds.find('l1+down'), nil, 'cleared');
    binds.reset(); eq(binds.keyFor('jump', 1), 'y'); eq(binds.keyFor('menu', 2), '');
end);

test('B in a window that takes it (Actions: from its list) goes back instead of closing; with a menu up, the menu goes', function ()
    package.loaded['modules.pad.nav'] = nil;
    local nav = require('modules.pad.nav');
    local escaped, back = 0, true;
    local Wst = { menu = nil };
    local wm = { stack = { 'actions' }, defs = { actions = { padBack = function () return back; end } },
        isOpen = function () return true; end, escape = function () escaped = escaped + 1; return true; end };
    nav.sys.wm = function () return wm; end
    nav.sys.W = function () return Wst; end
    nav.here = true;
    nav.frame({ b = true }, {}, { b = true }, {});
    eq(escaped, 0, 'taken: not closed'); eq(nav.here, true, 'the pad stays');
    Wst.menu = { items = {} };
    nav.frame({}, {}, {}, {}); nav.frame({ b = true }, {}, { b = true }, {});
    eq(escaped, 1, 'a menu up: Esc for it');
    Wst.menu, back = nil, false;
    nav.frame({}, {}, {}, {}); nav.frame({ b = true }, {}, { b = true }, {});
    eq(escaped, 2, 'not taken: closed');
    -- X again on the target's menu from the world closes it
    Wst.menu = { world = true, items = {} };
    nav.frame({}, {}, {}, {}); nav.frame({ x = true }, {}, { x = true }, {});
    eq(Wst.menu, nil, 'X: the world menu closed'); eq(nav.rightNow, false, 'and not a right-click');
    nav.here = false;
    package.loaded['modules.pad.nav'] = nil;
end);

test("the HUD's places by input: the pad's kept apart from the mouse's, put back as the input changes; none while HUD Layout is open", function ()
    local states = { party = { x = 10, y = 10, open = true }, chat = { x = 1, y = 1 } };
    local saves = 0;
    local fakeWm = { S = { pad = {} }, state = function (id) return states[id]; end, ownSize = function (st) return st.size or 1; end,
        saved = function () saves = saves + 1; end };
    local fakeHl = { on = false, elements = function () return { { id = 'party' }, { id = 'chat', external = true } }; end };
    local savedWm, savedHl = package.loaded['modules.ui.wm'], package.loaded['modules.ui.hudlayout'];
    package.loaded['modules.ui.wm'], package.loaded['modules.ui.hudlayout'] = fakeWm, fakeHl;
    package.loaded['modules.ui.hudmode'] = nil;
    local hm = require('modules.ui.hudmode');
    local padOn, using = true, false;
    hm.sys.padOn = function () return padOn; end
    hm.sys.inUse = function () return using; end
    hm.frame(); eq(hm.mode, 'mouse');
    using = true; hm.frame(); eq(hm.mode, 'pad'); eq(states.party.x, 10, 'nothing kept for the pad yet: as it was');
    states.party.x = 500;   -- moved in HUD Layout with the pad
    using = false; hm.frame();
    eq(states.party.x, 10, 'the mouse: its own place back'); eq(saves, 2, 'each kept once');
    using = true; hm.frame(); eq(states.party.x, 500, 'the pad: its place');
    eq(states.chat.x, 1, 'the chat stays its own');
    fakeHl.on = true; using = false; hm.frame(); eq(states.party.x, 500, 'HUD Layout open: nothing moves');
    fakeHl.on = false; hm.frame(); eq(states.party.x, 10);
    eq(hm.tag(), 'Mouse & keyboard');
    fakeWm.S.pad.hud_own = false; using = true; hm.frame(); eq(states.party.x, 10, 'off: one layout'); eq(hm.tag(), nil);
    package.loaded['modules.ui.wm'], package.loaded['modules.ui.hudlayout'] = savedWm, savedHl;
    package.loaded['modules.ui.hudmode'] = nil;
end);

test("the left stick is never the windows': with a window focused it doesn't move the hand (nor a slider, nor HUD focus) and still reaches the game; the D-pad does move it", function ()
    local nav = require('modules.pad.nav');
    nav.last = { { id = 'a', x = 0, y = 0, w = 100, h = 30, focused = true }, { id = 'b', x = 0, y = 40, w = 100, h = 30 } };
    nav.items = nav.last;
    nav.focusTo = nil;
    nav.frame({}, { lx = 0, ly = -1 }, {}, {});   -- the left stick down, full
    eq(nav.focusTo, nil, 'the stick: the hand stays');
    nav.items = { { id = 'a', x = 0, y = 0, w = 100, h = 30, focused = true }, { id = 'b', x = 0, y = 40, w = 100, h = 30 } };
    nav.frame({}, { lx = 1 }, {}, {}); eq(nav.nudge, 0, 'nor steps a slider');
    nav.items = { { id = 'a', x = 0, y = 0, w = 100, h = 30, focused = true }, { id = 'b', x = 0, y = 40, w = 100, h = 30 } };
    nav.frame({ down = true }, {}, { down = true }, {}); eq(nav.focusTo, 'b', 'the D-pad does');
    nav.focusTo = nil;
    local hf = require('modules.pad.hudfocus');
    if hf.frame then
        local was = hf.sel;
        pcall(hf.frame, {}, { ly = -1 }, {});
        eq(hf.sel, was, 'HUD focus: the stick leaves it be');
    end
    -- and the game keeps it: in the windows the left stick isn't taken (the right still is)
    local ctx0, on0 = pad.context, pad.on;
    pad.context, pad.on = 'windows', true;
    local hide, sticks, right = pad.hidden();
    eq(sticks, false, "the left stick: the game's (it walks)"); eq(right, true, 'the right: kept'); eq(hide.a, true, "buttons: the windows'");
    pad.context, pad.on = ctx0, on0;
end);

test("settings levels: inside a page the D-pad stays in it (up from the first row: nowhere, left / right never to the list); the list a level (a category open: up / down through its pages in order); B steps back out", function ()
    local nav = require('modules.pad.nav');
    local items = {
        { id = '##xcc_general', x = 20, y = 60, w = 190, h = 30, scope = 'xc_cat' },
        { id = '##xcc_chat', x = 20, y = 90, w = 190, h = 30, scope = 'xc_cat' },
        { id = '##xcp_chat.window', x = 34, y = 120, w = 176, h = 30, scope = 'xc_cat' },
        { id = '##xcp_chat.text', x = 34, y = 150, w = 176, h = 30, scope = 'xc_cat' },
        { id = '##xcc_party', x = 20, y = 180, w = 190, h = 30, scope = 'xc_cat' },
        { id = '##xc_resetpage', x = 700, y = 46, w = 150, h = 26, scope = 'xc_head' },
        { id = '##xc_font', x = 500, y = 100, w = 240, h = 28, scope = 'xc_page' },
        { id = '##xc_size', x = 500, y = 140, w = 330, h = 22, scope = 'xc_page' },
        { id = '##xc_shadow', x = 500, y = 180, w = 46, h = 24, scope = 'xc_page' },
    };
    local first = items[7];
    eq(nav.target(items, first, 'up'), nil, 'up from the first setting: stays');
    eq(nav.target(items, items[9], 'left'), nil, "left from the page's leftmost: never to the list");
    eq(nav.target(items, first, 'down').id, '##xc_size');
    eq(nav.target(items, items[9], 'down'), nil, 'down from the last: stays');
    eq(nav.target(items, items[2], 'down').id, '##xcp_chat.window', "an open category's down: its first page");
    eq(nav.target(items, items[3], 'down').id, '##xcp_chat.text');
    eq(nav.target(items, items[4], 'down').id, '##xcc_party', 'its last page: the next category');
    eq(nav.target(items, items[5], 'up').id, '##xcp_chat.text', 'and back up the same way');
    eq(nav.target(items, items[2], 'right'), nil, 'right from the list: nowhere');
    eq(nav.target(items, items[4], 'up').id, '##xcp_chat.window', 'its pages among themselves');
    eq(nav.target(items, items[3], 'up').id, '##xcc_chat', 'its first page: up to its category');
    eq(nav.nearest(items, first, 'up') ~= nil, true, '(without levels it would have left)');
    local cfg = require('modules.ui.windows.xihqconfig');
    cfg.go('chat.text');
    eq(cfg.padBack('##xc_font'), true); eq(nav.focusTo, '##xcp_chat.text', 'B: back to its page in the list');
    eq(cfg.padBack('##xcp_chat.text'), true); eq(nav.focusTo, '##xcc_chat', 'B: its category');
    nav.focusTo = nil;
end);

test("the D-pad walks a settings page row by row: tick boxes (on or off), dropdowns, sliders and key slots, none skipped", function ()
    local nav = require('modules.pad.nav');
    local cx = 500;
    local items = {
        { id = 'show', x = cx, y = 100, w = 300, h = 28 },    -- a dropdown
        { id = 'kbbars', x = cx, y = 140, w = 50, h = 24 },   -- "Off": a tick box
        { id = 'controls', x = cx, y = 180, w = 300, h = 28 },
        { id = 'help', x = cx, y = 220, w = 46, h = 24 },     -- "On"
        { id = 'marks', x = cx, y = 260, w = 50, h = 24 },    -- "Off"
        { id = 'list', x = 20, y = 150, w = 180, h = 30 },    -- the list on the left
        -- the WXHB part: three dropdowns between two tick boxes, then a slider and a key slot
        { id = 'double', x = cx, y = 300, w = 46, h = 24 },
        { id = 'buttons', x = cx, y = 340, w = 240, h = 28 },
        { id = 'ldouble', x = cx, y = 380, w = 240, h = 28 },
        { id = 'rdouble', x = cx, y = 420, w = 240, h = 28 },
        { id = 'apart', x = cx, y = 460, w = 50, h = 24 },
        { id = 'timer', x = cx, y = 500, w = 330, h = 20 },   -- a slider
        { id = 'key', x = cx, y = 540, w = 140, h = 28 },     -- a key slot
    };
    local at, order = items[1], {};
    for _ = 1, 11 do at = nav.nearest(items, at, 'down'); order[#order + 1] = at.id; end
    eq(table.concat(order, ' '), 'kbbars controls help marks double buttons ldouble rdouble apart timer key',
        'every row, none skipped');
    for _ = 1, 11 do at = nav.nearest(items, at, 'up'); end
    eq(at.id, 'show', 'and back up');
    eq(nav.nearest(items, items[#items], 'down'), nil, 'nothing below the last');
    eq(nav.nearest(items, items[2], 'left').id, 'list', 'left: the list');
end);

test("the cross hotbar's held set sits on XIV's soft backing (ActionCross; the WXHB's own copy), under its slots; assign mode's Hotbar Palette on ActionCrossEditor's glow; not imported: drawn", function ()
    local cb = require('modules.ui.windows.crossbar');
    local theme = require('modules.ui.theme');
    local raw0, piece0, u320 = theme.raw, theme.piece, theme.u32;
    local pieces, rects = {}, 0;
    theme.raw = function (ref) return { ptr = 1 }, 0, 0, 1, 1, ref[1] == 'ActionCrossEditor' and 128 or 104, 104; end
    theme.piece = function (dl, ref, x0, y0, x1, y1, col) pieces[#pieces + 1] = { ref = ref, x0 = x0, y0 = y0, x1 = x1, y1 = y1, col = col }; return true; end
    theme.u32 = function () return 0; end
    local dl = { AddRect = function () rects = rects + 1; end, AddRectFilled = function () rects = rects + 1; end };
    eq(cb.litDiamond(dl, 100, 200, 1), 'xiv');
    local p = pieces[1];
    eq(p.ref[1], 'ActionCross'); eq(p.ref[2], 7);
    eq(p.x0 < 96 and p.y0 < 196, true, 'its soft edge outside the diamond');
    eq(p.x1 > 100 + cb.DIAMOND + 4 and p.y1 > 200 + cb.DH + 4, true);
    eq(math.floor(p.col / 0x1000000), math.floor(cb.LIT_ALPHA * 255 + 0.5), 'faint');
    cb.litDiamond(dl, 100, 200, 1, cb.LIT_WX.LL);
    eq(pieces[2].ref[1], 'ActionDoubleCrossLeft', "the WXHB's own"); eq(pieces[2].ref[2], 6);
    eq(cb.LIT_WX.RR[1], 'ActionDoubleCrossRight');
    eq(cb.paletteBack(dl, 700, 100, 1160, 250, 1), 'xiv');
    p = pieces[3];
    eq(p.ref[1], 'ActionCrossEditor'); eq(p.ref[2], 2);
    eq(p.x0 < 700 and p.x1 > 1160 and p.y0 < 100 and p.y1 > 250, true, 'past the box: its body under the text');
    eq(rects, 0, 'nothing drawn over');
    -- not imported
    theme.raw = function () return nil; end
    theme.piece = function () return false; end
    eq(cb.litDiamond(dl, 100, 200, 1), 'drawn'); eq(rects, 1, 'the outline');
    eq(cb.paletteBack(dl, 700, 100, 1160, 250, 1), 'drawn'); eq(rects, 3, 'the panel');
    -- the backing goes under the slots: drawn before them
    local src = io.open('addon/xihq/modules/ui/windows/crossbar.lua'):read('*a');
    local a, b = src:find('if lit then M.litDiamond(dl, x, top, s, M.LIT_WX[side]); end', 1, true), src:find('diamond(win, ctx, side, face, x, top, dim);', 1, true);
    eq(a ~= nil and b ~= nil and a < b, true, 'under its slots');
    theme.raw, theme.piece, theme.u32 = raw0, piece0, u320;
end);

test("the cross hotbar's name pills never overlap: long names (Natghast's SMN / WHM set 1) pushed apart in their rows, shrunk, else cut short; WXHB beside it too", function ()
    local cb = require('modules.ui.windows.crossbar');
    local function measure(t, sz) return #t * sz * 0.56, sz * 1.15; end   -- (a font's widths, about)
    local function overlap(a, b) return a.x0 < b.x1 and b.x0 < a.x1 and a.y0 < b.y1 and b.y0 < a.y1; end
    local sets = {
        -- ORDER: up, right, down, left, y, b, a, x (the screenshots' L2 and R2 sides)
        L2 = { 'Cure III', 'Cure II', 'Cure', 'Regen', 'Protect II', 'Shell II', 'Stoneskin', 'Blink' },
        R2 = { 'Ifrit', 'Garuda', 'Titan', 'Shiva', 'Blood Pact: Rage', 'Blood Pact: Ward', 'Assault', 'Release' },
        long = { 'Blood Pact: Ward', 'Blood Pact: Rage', 'Elemental Siphon', "Avatar's Favor", 'Healing Ruby II',
            'Spirit Taker', 'Blood Pact: Rage', 'Mana Cede' },
    };
    for _, sc in ipairs({ 1, 1.5, 2 }) do
        local gapX = (cb.DIAMOND + cb.PAIR) * sc;
        for name, names in pairs(sets) do
            local list = cb.pillLayout({ { 400, false }, { 400 + gapX, true } }, 300, sc, function (i) return names[i]; end, measure);
            eq(#list, 8, name .. ': all eight');
            for i = 1, #list do
                local a = list[i];
                eq(a.x1 - a.x0 <= cb.PILL_MAXW * sc + 1e-6, true, name .. ': no wider than its most: ' .. a.name);
                eq(a.y1 <= 300, true, name .. ': above the bar');
                for j = i + 1, #list do
                    eq(overlap(a, list[j]), false, ('%s at %s: "%s" over "%s"'):format(name, sc, a.name, list[j].name));
                end
            end
        end
        -- with a WXHB's two diamonds beside: four in a row
        local four = cb.pillLayout({ { 400, false }, { 400 + gapX, true }, { 400 + 2 * gapX, false }, { 400 + 3 * gapX, true } },
            300, sc, function (i) return sets.long[i]; end, measure);
        for i = 1, #four do for j = i + 1, #four do eq(overlap(four[i], four[j]), false, 'four diamonds'); end end
    end
    -- short names stay where they were (each at its arm)
    local list = cb.pillLayout({ { 400, false } }, 300, 1, function (i) return ({ 'Cure', 'Blink', 'Regen', 'Haste' })[i]; end, measure);
    for _, p in ipairs(list) do
        local cx = (p.x0 + p.x1) / 2;
        eq(cx == 400 or math.abs(math.abs(cx - 400) - cb.PILL_DX) < 1e-6, true, 'in its place: ' .. p.name);
    end
    local t, sz = cb.fitName('Blood Pact: Ward', 60, 1, measure);
    eq(sz, cb.PILL_SIZES[#cb.PILL_SIZES], 'smaller first'); eq(t:sub(-3), '...', 'then cut short');
    eq(cb.fitName('Cure', 136, 1, measure), 'Cure', 'a short one whole');
end);

test("the pad's own button names in the cross hotbar's labels: LT / RT on an Xbox pad, L2 / R2 on a PlayStation's", function ()
    local cb = require('modules.ui.windows.crossbar');
    local fam0 = cb.family;
    cb.family = function () return 'xbox'; end
    eq(cb.sideName('LR'), 'LT > RT'); eq(cb.sideName('LL'), 'LT x2');
    cb.family = function () return 'ps'; end
    eq(cb.sideName('R'), 'R2');
    cb.family = fam0;
end);

test("WXHB shown with Always show on and nothing set in its halves (the double tap on to start); the set label is SET and its digit, 1-8", function ()
    local cb = require('modules.ui.windows.crossbar');
    local padm = require('modules.pad.init');
    local inUse0 = padm.inUse;
    padm.inUse = function () return true; end
    xbar.S = { xb_wx_always = true };   -- (as the user's: the double tap never touched)
    eq(cb.wxSeparate(), true, 'the double tap on to start');
    eq(cb.wxVisible('LL'), true); eq(cb.wxVisible('RR'), true, 'both, with empty halves');
    xbar.S.xb_double = false; eq(cb.wxVisible('LL'), false, 'the double tap turned off: none');
    for n = 1, 8 do eq(cb.setLabel(n), 'SET ' .. n); end
    padm.inUse = inUse0; xbar.S = {};
end);

test("the expanded holds and the WXHB show half of a set (set 8's to start), or the older own eight; the WXHB's D-pad is the trigger's own unless both are picked", function ()
    xbar.S = xbar.S or {}; xbar.setSet(2);
    eq(select(1, xbar.ref('LR', 1)), 'x8'); eq(select(2, xbar.ref('LR', 1)), 1, 'L2 > R2: set 8 Left');
    eq(select(2, xbar.ref('RL', 6)), 14, 'R2 > L2: set 8 Right');
    eq(select(1, xbar.ref('LL', 2)), 'x2'); eq(select(2, xbar.ref('LL', 2)), 2, "WXHB, face only: its D-pad is L2's own");
    eq(select(1, xbar.ref('LL', 6)), 'x8'); eq(select(2, xbar.ref('LL', 6)), 6, 'its face buttons: set 8 Left');
    xbar.S.xb_wx_buttons = 'both';
    eq(select(2, xbar.ref('RR', 2)), 10, 'both: the D-pad too, set 8 Right');
    xbar.setSource('LR', 's3R'); eq(select(1, xbar.ref('LR', 1)), 'x3'); eq(select(2, xbar.ref('LR', 1)), 9, 'picked: set 3 Right');
    xbar.setSource('RR', 'own'); eq(select(1, xbar.ref('RR', 1)), 'x2'); eq(select(2, xbar.ref('RR', 1)), 41, 'own: the older slots, kept');
    xbar.setSource('LL', 's9Q'); eq(select(1, xbar.ref('LL', 5)), 'x8', 'nonsense: the start');
    xbar.S.xb_src, xbar.S.xb_wx_buttons = nil, nil; xbar.setSet(1);
end);

test("the button hints sit on XIV's OperationGuide (one whole pill: its ends, its flat middle stretched, its soft edge outside); not imported: the drawn pill", function ()
    local ov = require('modules.pad.overlay');
    local imgs, rects = {}, 0;
    local dl = { AddImage = function (_, tex, p0, p1, uv0, uv1) imgs[#imgs + 1] = { p0, p1, uv0, uv1 }; end,
        AddRectFilled = function () rects = rects + 1; end, AddRect = function () end };
    local tex = { ptr = 7 };
    local U1, V1 = 120 / 128, 56 / 64;   -- (the part: the whole pill, hi-res, in a 128 x 64 texture)
    local theme = { raw = function (ref) if ref[1] == 'OperationGuide' then return tex, 0, 0, U1, V1, 60, 28; end end,
        white = function () return 0xFFFFFFFF; end };
    eq(ov.guide(dl, 100, 200, 300, 228, theme), 'xiv');
    eq(#imgs, 3, 'left end, flat middle, right end: once, not mirrored quarters');
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge;
    for _, it in ipairs(imgs) do
        x0, y0 = math.min(x0, it[1][1], it[2][1]), math.min(y0, it[1][2], it[2][2]);
        x1, y1 = math.max(x1, it[1][1], it[2][1]), math.max(y1, it[1][2], it[2][2]);
    end
    eq(x0 < 100 and x1 > 300 and y0 < 200 and y1 > 228, true, 'the soft edge outside the box');
    eq(math.abs((x0 + x1) / 2 - 200) < 0.01 and math.abs((y0 + y1) / 2 - 214) < 0.01, true, 'centred on it');
    eq(imgs[1][3][1], 0, 'the left end from its left'); eq(imgs[3][4][1], U1, 'the right end from its right');
    eq(imgs[1][4][1], imgs[2][3][1], 'the middle goes on from the left end'); eq(imgs[2][4][1], imgs[3][3][1], 'to the right one');
    for _, it in ipairs(imgs) do
        eq(it[3][2], 0, 'its whole height'); eq(it[4][2], V1);
        eq(it[1][2] < 200 and it[2][2] > 228, true, 'top to foot over the box');
        eq(math.max(it[3][1], it[4][1]) <= U1, true, 'never past the part');
    end
    -- the body (inside the soft edge) is the box's height: the soft edge 5 of its 28 above and below
    local k = 28 / (28 - 10);
    eq(math.abs(imgs[1][1][2] - (200 - 5 * k)) < 0.01, true, 'the soft edge above');
    -- short: the two ends meet, no flat part
    imgs = {};
    ov.guide(dl, 100, 200, 110, 228, theme);
    eq(#imgs, 2, 'no flat part');
    -- not imported
    theme.raw = function () return nil; end
    eq(ov.guide(dl, 100, 200, 300, 228, theme), nil);
    imgs = {};
    local W = { measure = function (t) return #t * 7, 14; end, text = function () end };
    theme.s, theme.C, theme.u32 = 1, { line = { 1, 1, 1 }, text = { 1, 1, 1 } }, function () return 0; end
    local face0 = ov.face; ov.face = function () end
    ov.pill(dl, 200, 300, { { 'a', 'Select' } }, 'xbox', theme, W);
    eq(rects, 1, 'not imported: drawn'); eq(#imgs, 0);
    theme.raw = function (ref) if ref[1] == 'OperationGuide' then return tex, 0, 0, U1, V1, 60, 28; end end
    ov.pill(dl, 200, 300, { { 'a', 'Select' } }, 'xbox', theme, W);
    eq(rects, 1, "imported: XIV's"); eq(#imgs, 3);
    ov.face = face0;
end);

test("an open menu or list: the pad's hints and hand never draw over it; the pad in it: its hints under it", function ()
    local ov = require('modules.pad.overlay');
    local navStub = { here = true, padActive = function () return true; end, frameNo = 5,
        windows = function () return { 'inventory' }; end, offers = { a = { frame = 5, label = 'Select' } } };
    local wmStub = { frames = 9, framedAt = { inventory = { 100, 100, 500, 600 } }, closeAt = { inventory = { 470, 104, 24 } } };
    local Wst = { measure = function (t) return #(t or '') * 7, 14; end, text = function () end };
    local saved = { nav = package.loaded['modules.pad.nav'], wm = package.loaded['modules.ui.wm'], W = package.loaded['modules.ui.widgets'],
        pad = package.loaded['modules.pad.init'], pill = ov.pill, hand = ov.hand, frame = ov.frame, face = ov.face, fam = ov.family };
    package.loaded['modules.pad.nav'], package.loaded['modules.ui.wm'] = navStub, wmStub;
    package.loaded['modules.ui.widgets'], package.loaded['modules.pad.init'] = Wst, { context = 'windows' };
    local pills, hands, faces;
    ov.pill = function (_, cx, cy) pills[#pills + 1] = { cx, cy }; end
    ov.hand = function () hands = hands + 1; end
    ov.frame = function () end
    ov.face = function () faces = faces + 1; end
    ov.family = function () return 'xbox'; end
    local dl = setmetatable({}, { __index = function () return function () end; end });
    local function draw() pills, hands, faces = {}, 0, 0; ov.draw(dl, 1); end
    local ok, err = pcall(function ()
        -- no popup: the pill on the window's bottom edge, B on its close button, the hand on the item
        navStub.focusRect = { x = 120, y = 400, w = 100, h = 32, frame = 5, drawn = 9 };
        draw();
        eq(#pills, 1); eq(pills[1][2], 600, "on the window's edge"); eq(faces, 1, 'B'); eq(hands, 1);
        -- a menu (opened by the mouse) over the pill's place and the item: neither drawn over it
        Wst.menu = { drawnAt = { 200, 380, 160, 260 } };
        draw();
        eq(#pills, 0, 'the pill kept off the menu'); eq(hands, 0, 'no hand on the item under it');
        -- one clear of them: both drawn
        Wst.menu.drawnAt = { 700, 100, 160, 200 };
        draw();
        eq(#pills, 1); eq(hands, 1);
        -- over the close button: no B there
        Wst.menu.drawnAt = { 440, 90, 160, 100 };
        draw();
        eq(faces, 0, 'B kept off it');
        -- the pad in the menu (its row): the hand on the row, the hints just under the menu
        Wst.menu.drawnAt = { 200, 380, 160, 260 };
        navStub.focusRect = { x = 204, y = 420, w = 152, h = 28, frame = 5, drawn = 9 };
        draw();
        eq(hands, 1, "the row's hand"); eq(#pills, 1);
        eq(pills[1][1], 280, 'centred under the menu'); eq(pills[1][2] > 640, true, 'below its foot, not over it');
        -- a dropdown's list counts too
        Wst.menu = nil; Wst.drop = { drawnAt = { 200, 380, 160, 260 } };
        navStub.focusRect = { x = 120, y = 400, w = 100, h = 32, frame = 5, drawn = 9 };
        draw();
        eq(#pills, 0); eq(hands, 0);
    end);
    package.loaded['modules.pad.nav'], package.loaded['modules.ui.wm'] = saved.nav, saved.wm;
    package.loaded['modules.ui.widgets'], package.loaded['modules.pad.init'] = saved.W, saved.pad;
    ov.pill, ov.hand, ov.frame, ov.face, ov.family = saved.pill, saved.hand, saved.frame, saved.face, saved.fam;
    eq(ok, true, tostring(err));
end);

test("the pad's look in windows: the hand at the focused element, sliding; the pill names what A / X / Y do there; tooltips beside the window", function ()
    local realImgui = package.loaded['imgui'];
    local focused = false;
    local stub = setmetatable({ IsWindowFocused = function () return true; end, IsItemFocused = function () return focused; end,
        IsItemClicked = function () return false; end, IsItemHovered = function () return false; end,
        GetColorU32 = function () return 0; end },
        { __index = realImgui });
    package.loaded['imgui'] = stub;
    package.loaded['modules.pad.nav'], package.loaded['modules.ui.widgets'] = nil, nil;
    local nav = require('modules.pad.nav');
    local W = require('modules.ui.widgets');
    local ov = require('modules.pad.overlay');
    local t = 10;
    nav.sys.now = function () return t; end
    local wm = { stack = { 'inventory' }, defs = { inventory = {} }, isOpen = function () return true; end,
        escape = function () end, framedAt = { inventory = { 100, 100, 500, 600 } } };
    nav.sys.wm = function () return wm; end
    package.loaded['modules.ui.wm'] = wm;
    nav.here = true;
    nav.shim();
    nav.frame({ down = true }, {}, { down = true }, {});
    -- an element drawn, the pad on it: the hand's place, A offered by its click check, X by the right-click one
    nav.item('a', 120, 200, 80, 30, true);
    eq(nav.focusRect.id, 'a'); eq(nav.focusRect.frame, nav.frameNo, 'this frame');
    focused = true;
    stub.IsItemClicked(0); stub.IsItemClicked(1);
    W.padOffer(2, 'Equip');
    local o = ov.offers(nav);
    eq(#o, 3); eq(o[1][1], 'x'); eq(o[1][2], 'Menu'); eq(o[2][1], 'y'); eq(o[2][2], 'Equip'); eq(o[3][1], 'a');
    W.padOffer(1, 'Set to Hotbar'); stub.IsItemClicked(1);
    eq(ov.offers(nav)[1][2], 'Set to Hotbar', 'a name given stands over the plain check');
    eq(stub.IsItemHovered(), true, 'the focused element is hovered while the pad is the input');
    nav.frame({}, {}, {}, {});
    eq(#ov.offers(nav), 0, 'next frame: nothing until drawn again');
    W.padTabs(4, 1);   -- (LB / RB: the tab row's own, W.tabEnds)
    -- drawn: the hand, LB / RB, B on the close button, the pill (a draw list that takes anything)
    nav.item('a', 120, 200, 80, 30, true); stub.IsItemClicked(0);
    wm.closeAt = { inventory = { 460, 108, 24 } };
    local calls = 0;
    local had = {};
    local fakes = { GetColorU32 = function () return 0; end, CalcTextSize = function (t) return #t * 7, 14; end,
        PushFont = function () end, PopFont = function () end, GetFont = function () return {}; end,
        GetFontSize = function () return 14; end };
    for k, f in pairs(fakes) do had[k] = realImgui[k]; realImgui[k] = had[k] or f; end   -- (theme holds its imgui)
    local dl = setmetatable({}, { __index = function () return function () calls = calls + 1; end; end });
    for _, fam in ipairs({ 'xbox', 'ps', 'switch' }) do
        ov.family = function () return fam; end
        ov.draw(dl, 1); ov.draw(dl, 1.016);
    end
    eq(calls > 30, true, 'drawn');
    for k in pairs(fakes) do realImgui[k] = had[k]; end
    -- the slide: part way in a frame, there at once from far off
    local h = ov.slide({ 0, 0 }, { 100, 0 }, 1 / 60);
    eq(h[1] > 0 and h[1] < 100, true, 'part way'); eq(ov.slide(nil, { 5, 6 }, 0.016)[1], 5, 'first: at it');
    eq(ov.slide({ 0, 0 }, { 900, 0 }, 0.016)[1], 900, 'far: no slide across the screen');
    -- a tooltip: none at first, then beside the window (right if room, else left), level with the element
    nav.item('a', 120, 200, 80, 30, true);
    W.PAD_TIP_DELAY = 0.3;
    eq(W.padTipAt(200, 100, 1920, 1080), false, 'not yet');
    local c0 = os.clock(); while os.clock() - c0 < 0.32 do end
    local at = W.padTipAt(200, 100, 1920, 1080);
    eq(at[1] > 500, true, 'right of the window'); eq(at[2], 200, 'level with it');
    wm.framedAt.inventory = { 300, 100, 700, 600 };
    at = W.padTipAt(200, 100, 760, 1080);
    eq(at[1] + 200 <= 300, true, 'no room right: left of it');
    t = 20; nav.mouseSeen(0x201, 5, 5);
    eq(W.padTipAt(200, 100, 1920, 1080), nil, 'the mouse: at the mouse');
    eq(stub.IsItemHovered(), false, 'and only what the mouse is on is hovered');
    nav.unshim();
    nav.here = false;
    package.loaded['imgui'] = realImgui;
    package.loaded['modules.ui.wm'] = nil;
    package.loaded['modules.pad.nav'], package.loaded['modules.ui.widgets'] = nil, nil;
end);

test("the hand: XIV's own picture where imported, poking right as its timeline does (out at frame 2, back by 12, a loop of 20 at 30 a second); else drawn", function ()
    local ov = require('modules.pad.overlay');
    near(ov.poke(0), -4, 'frame 1: back', 1e-9);
    near(ov.poke(1 / 30), 0, 'frame 2: out', 1e-9);
    near(ov.poke(7 / 30), -2.4, 'going back', 1e-9);
    near(ov.poke(15 / 30), -4, 'held', 1e-9);
    near(ov.poke(20 / 30 + 1 / 30), 0, 'and again', 1e-9);
    local box;
    local th = { raw = function (ref) return ref == ov.HAND and {} or nil; end,
        piece = function (_, ref, x0, y0, x1, y1) box = { x0, y0, x1, y1 }; return true; end,
        u32 = function () return 0; end };
    local dl = setmetatable({}, { __index = function () return function () end; end });
    eq(ov.hand(dl, 100, 50, 25, th, 1 / 30), 'xiv', "XIV's");
    local k = (box[3] - box[1]) / 64;
    near(box[1] + ov.TIP[1] * k, 100, 'its fingertip (where it is in the picture) at the element (the poke out)', 1e-9);
    near(box[2] + ov.TIP[2] * k, 50, 'level with it', 1e-9);
    ov.hand(dl, 100, 50, 25, th, 0); eq(box[1] + ov.TIP[1] * k < 100, true, 'drawn back a little');
    th.raw = function () return nil; end
    eq(ov.hand(dl, 100, 50, 25, th, 0), nil, 'not imported: drawn');
end);

test("the pad's cursor: XIV's hand turned 45 degrees for the arrow, its fingertip on the point, poking along the diagonal; the arrow as ever when off or not imported", function ()
    local ov = require('modules.pad.overlay');
    local quad;
    local dl = setmetatable({ AddImageQuad = function (_, _, a, b, c, d) quad = { a, b, c, d }; end },
        { __index = function () return function () end; end });
    local th = { raw = function (ref) if ref == ov.HAND then return { ptr = 1 }, 0, 0, 1, 1; end end,
        white = function () return 0; end };
    -- a point of the picture (its 64 px) where the quad puts it
    local function place(px, py)
        local a, b, d = quad[1], quad[2], quad[4];
        return a[1] + (b[1] - a[1]) * px / 64 + (d[1] - a[1]) * py / 64, a[2] + (b[2] - a[2]) * px / 64 + (d[2] - a[2]) * py / 64;
    end
    eq(ov.handTurned(dl, 200, 100, 64, th, 1 / 30), 'xiv');
    local tx, ty = place(ov.TIP[1], ov.TIP[2]);
    near(tx, 200, 'the fingertip on the point (poked out)', 1e-9); near(ty, 100, nil, 1e-9);
    local bx, by = place(0, ov.TIP[2]);
    near(bx - tx, by - ty, 'pointing along the diagonal', 1e-9);
    eq(bx < tx, true, 'the hand up and left of the point, pointing down and right');
    ov.handTurned(dl, 200, 100, 64, th, 0);
    tx, ty = place(ov.TIP[1], ov.TIP[2]);
    near(tx, 196, 'drawn back 4 px each way', 1e-9); near(ty, 96, nil, 1e-9);
    eq(ov.handTurned(dl, 200, 100, 64, { raw = function () end }, 0), nil, 'not imported');
    local vc = require('modules.pad.vcursor');
    local wasOn = vc.on;
    vc.on = false;
    eq(vc.hand(dl, 1, 1, 24), false, 'off: the arrow');
    vc.on = wasOn;
end);

test("the focus frame only on icon-like elements (slots, action icons, tiles), as XIV's: list rows, tabs, text buttons, settings rows and small round buttons have the hand alone", function ()
    local ov = require('modules.pad.overlay');
    eq(ov.framed(40, 40, 1), true, 'an inventory slot');
    eq(ov.framed(44, 44, 1), true, 'a hotbar slot');
    eq(ov.framed(64, 56, 1), true, 'a tile');
    eq(ov.framed(80, 80, 2), true, 'a slot at 2x');
    eq(ov.framed(220, 30, 1), false, 'a list row (Healing Magic)');
    eq(ov.framed(90, 28, 1), false, 'a tab');
    eq(ov.framed(120, 32, 1), false, 'a text button');
    eq(ov.framed(400, 36, 1), false, 'a settings row');
    eq(ov.framed(24, 24, 1), false, 'a small round button');
    eq(ov.framed(40, 40, 2), false, 'small at 2x');
end);

test("the focus frame: XIV's gold corners (CursorRect, a nine, its corners whole) a little out from the element, never smaller than its corners; else drawn gold corners", function ()
    local ov = require('modules.pad.overlay');
    local got;
    local th = { nineOf = function (_, ref, _, x0, y0, x1, y1, e, s) got = { ref = ref, x0 = x0, y0 = y0, x1 = x1, y1 = y1, e = e, s = s }; return true; end,
        u32 = function () return 0; end, C = { gold = { 1, 0.8, 0.3 } } };
    local dl = setmetatable({}, { __index = function () return function () end; end });
    eq(ov.frame(dl, 100, 50, 300, 80, 1.5, th), 'xiv');
    eq(got.ref, ov.FRAME); eq(got.s, 1.5, 'at the UI scale');
    near(got.x0, 100 - ov.FRAME_OUT * 1.5, 'out from it', 1e-9); near(got.y1, 80 + ov.FRAME_OUT * 1.5, nil, 1e-9);
    eq(got.e[1], ov.FRAME_E);
    ov.frame(dl, 100, 50, 104, 54, 1, th);
    near(got.x1 - got.x0, 2 * ov.FRAME_E, 'a small one: its corners side by side', 1e-9);
    near((got.x0 + got.x1) / 2, 102, 'round its middle', 1e-9);
    local lines = 0;
    local dl2 = setmetatable({ AddLine = function () lines = lines + 1; end }, { __index = function () return function () end; end });
    th.nineOf = function () return false; end
    eq(ov.frame(dl2, 100, 50, 300, 80, 1, th), 'drawn', 'not imported');
    eq(lines, 16, 'four corners, two strokes each, edged');
end);

test("the pad's Main Menu draws as XIV's controller one: the categories as pills across the band, the chosen raised; its entries one scrolling column, the lit one under the band", function ()
    local realImgui = package.loaded['imgui'];
    local pm = require('modules.ui.windows.padmenu');
    local calls, ids = 0, {};
    local dl = setmetatable({}, { __index = function () return function () calls = calls + 1; end; end });
    local fakes = { GetColorU32 = function () return 0; end, CalcTextSize = function (t) return #t * 7, 14; end,
        PushFont = function () end, PopFont = function () end, GetFont = function () return {}; end,
        GetFontSize = function () return 14; end, GetWindowDrawList = function () return dl; end,
        SetCursorScreenPos = function () end, InvisibleButton = function (id) ids[id] = true; end,
        IsItemHovered = function () return false; end, IsItemClicked = function () return false; end,
        IsWindowFocused = function () return false; end };
    local had = {};
    for k, f in pairs(fakes) do had[k] = realImgui[k]; realImgui[k] = f; end
    pm.wm = { open = function () end, close = function () end, defs = {}, isOpen = function () return false; end };
    pm.cat, pm.row = 2, 1;
    local ok, err = pcall(pm.def.draw, { s = 1, y = 100, win = { x = 0, w = 1920 } });
    for k in pairs(fakes) do realImgui[k] = had[k]; end
    eq(ok, true, tostring(err));
    eq(calls > 20, true, 'drawn');
    for i = 1, 7 do eq(ids['##padcat' .. i], true, 'category ' .. i); end
    eq(ids['##padent1'], true, "the chosen one's entries");
    -- the lit one deep in a list: those before it drawn up behind the band, the window's top the limit
    ids = {}; for k, f in pairs(fakes) do realImgui[k] = f; end
    pm.cat, pm.row = 1, 3;
    ok, err = pcall(pm.def.draw, { s = 1, y = 100, win = { x = 0, w = 1920 } });
    for k in pairs(fakes) do realImgui[k] = had[k]; end
    eq(ok, true, tostring(err));
    eq(ids['##padent1'] and ids['##padent3'] and ids['##padent4'], true, 'before it and after it');
    eq(pm.height() > pm.TOP + pm.BAND, true);
end);

test("the pad's Main Menu: D-pad left / right the category, up / down its entries, wrapping; confirm opens", function ()
    local pm = require('modules.ui.windows.padmenu');
    local opened = {};
    local cats = {
        { label = 'Character', entries = { { label = 'A1', act = function () opened[#opened + 1] = 'A1'; end },
            { label = 'A2', act = function () opened[#opened + 1] = 'A2'; end } } },
        { label = 'Duty', entries = { { label = 'B1', act = function () opened[#opened + 1] = 'B1'; end } } },
        { label = 'System', entries = { { label = 'C1', act = function () end }, { label = 'C2', act = function () end },
            { label = 'Off', off = true, act = function () opened[#opened + 1] = 'off'; end } } } };
    local wm = { close = function () end };
    pm.wm, pm.cat, pm.row = wm, 1, 1;
    local n = {};
    n.dirNow = 'down'; pm.padInput(cats, n); eq(pm.row, 2);
    n.dirNow = 'down'; pm.padInput(cats, n); eq(pm.row, 1, 'wraps');
    n.dirNow = 'up'; pm.padInput(cats, n); eq(pm.row, 2);
    n.dirNow = 'right'; pm.padInput(cats, n); eq(pm.cat, 2); eq(pm.row, 1, 'a new category: its first');
    n.dirNow = 'left'; pm.padInput(cats, n); n.dirNow = 'left'; pm.padInput(cats, n);
    eq(pm.cat, 3, 'wraps to the last');
    n.dirNow = 'up'; pm.padInput(cats, n); eq(pm.row, 3);
    n.clickNow = true; eq(pm.padInput(cats, n), false, 'greyed: not opened'); eq(#opened, 0);
    pm.cat, pm.row = 1, 2; n.clickNow = true;
    eq(pm.padInput(cats, n), true); eq(opened[1], 'A2'); eq(n.clickNow, false);
    -- the real categories: the HUD Main Menu's seven, Controller in System, every entry described
    local real = pm.cats();
    eq(#real, 7); eq(real[1].label, 'Character'); eq(real[7].label, 'System');
    local found;
    for _, e in ipairs(real[7].entries) do if e.label == 'Controller' then found = true; end end
    eq(found, true, 'Controller in System');
    for _, c in ipairs(real) do for _, e in ipairs(c.entries) do
        eq(pm.DESC[e.label] ~= nil, true, 'described: ' .. e.label);
    end end
    pm.wm = nil;
end);

test('LB + R3: the pad\'s cursor; the right stick moves it in the window, A / X click, held as long', function ()
    local pad = require('modules.pad.init');
    local vc = pad.vcursor;
    local was = { sys = vc.sys };
    local t, at, clicks, said = 0, { 500, 400 }, {}, nil;
    vc.sys = { now = function () return t; end, getPos = function () return at[1], at[2]; end,
        setPos = function (x, y) at = { x, y }; end, area = function () return 0, 0, 1920, 1080; end,
        button = function (w, d) clicks[#clicks + 1] = w .. (d and ' down' or ' up'); end,
        say = function (m) said = m; end };
    eq(vc.toggle(), true); eq(said ~= nil, true);
    vc.frame({ rx = 1, ry = 0 }, {}, {});   -- (the first frame: no time yet)
    t = 0.1; vc.frame({ rx = 1, ry = 0 }, {}, {});
    eq(math.floor(at[1]), 650, 'full right: 1500 px a second'); eq(at[2], 400);
    t = 0.2; vc.frame({ rx = 0, ry = 1 }, {}, {}); eq(math.floor(at[2] + 0.5), 250, 'up is up');
    t = 0.3; vc.frame({ rx = 0.1, ry = 0.1 }, {}, {}); eq(math.floor(at[2] + 0.5), 250, 'inside the dead zone: still');
    for i = 1, 10 do t = 0.3 + i * 0.1; vc.frame({ rx = -1, ry = 0 }, {}, {}); end
    eq(at[1], 0, 'kept in the window (dt capped at 0.1 s a frame)');
    vc.frame({}, { a = true }, {}); eq(clicks[1], 'left down');
    vc.frame({}, {}, { a = true }); eq(clicks[2], 'left up');
    vc.frame({}, { x = true }, {});
    vc.toggle(); eq(clicks[3], 'right down'); eq(clicks[4], 'right up', 'turned off: let go');
    eq(vc.on, false);
    vc.sys = was.sys;
end);

test('LB + R3 in the field: the cursor, not lock-on; A is its click, the right stick kept from the game', function ()
    local pad = require('modules.pad.init');
    local vc = pad.vcursor;
    local was = { sys = vc.sys, on = pad.sys.on, act = pad.sys.act, now = pad.sys.now };
    local t, fired, clicks = 50, {}, {};
    vc.sys = { now = function () return t; end, getPos = function () return 10, 10; end, setPos = function () end,
        area = function () return 0, 0, 100, 100; end, button = function (w, d) clicks[#clicks + 1] = w; end,
        say = function () end };
    pad.sys.on = function () return true; end
    pad.sys.now = function () return t; end
    pad.sys.act = function (id) fired[#fired + 1] = id; end
    pad.on = true;
    pad.fake('l1', 1, 0.2); pad.tick();
    t = 50.05; pad.fake('l1', 1, 0.2); pad.fake('r3', 1, 0.2); pad.tick();
    eq(vc.on, true, 'on'); eq(#fired, 0, 'not lock-on: ' .. tostring(fired[1]));
    t = 50.3; pad.tick(); t = 50.6; pad.tick();
    eq(#fired, 0, 'L1 let go: no auto-run tap');
    local hide, sticks, right = pad.hidden(); eq(right, true, 'the right stick: the cursor\'s');
    t = 51; pad.fake('a', 1, 0.2); pad.tick(); eq(clicks[1], 'left'); eq(#fired, 0, 'A: a click, not a target');
    t = 51.5; pad.tick();
    t = 52; pad.fake('l1', 1, 0.2); pad.tick(); t = 52.05; pad.fake('l1', 1, 0.2); pad.fake('r3', 1, 0.2); pad.tick();
    eq(vc.on, false, 'off again');
    t = 53; pad.tick();
    vc.sys, pad.sys.on, pad.sys.act, pad.sys.now = was.sys, was.on, was.act, was.now;
    pad.on = false; pad.tick();
end);

test('XIHQ hidden for a screenshot (Ctrl+Z): a button only shows it again, its release fires nothing; sticks still move', function ()
    local hide = require('modules.ui.hideall');
    hide.say = function () end
    pad.reset(); state.on = true; navState.here = false;
    frame({}); frame({ 'a' }); frame({});
    eq(pad.context, 'field');
    fired = {};
    frame({ 'a' }); frame({});
    local normal = #fired;
    assert(normal > 0, 'A acts in the field');
    hide.set(true, true);
    fired = {};
    frame({}, { lx = 0.9, ly = 0, rx = 0, ry = 0, lt = 0, rt = 0 });
    eq(hide.hidden, true, 'a stick: still hidden');
    frame({ 'a' });
    eq(hide.hidden, false, 'a button: shown');
    frame({});
    eq(#fired, 0, 'that press did nothing else');
    hide.set(true, true);
    fired = {};
    frame({ 'l1' }); frame({});
    eq(hide.hidden, false, 'LB too');
    eq(#fired, 0, 'its tap (on release) fired nothing');
    pad.reset();
end);

return results;
