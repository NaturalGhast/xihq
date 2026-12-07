-- Tests for the key remap: what the game sees for the keys you press.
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
local keys = require('modules.keys.init');

local W, A, S, D, Q, E, F, LSHIFT, LCTRL, TAB, F8, ESC, BS = 0x11, 0x1E, 0x1F, 0x20, 0x10, 0x12, 0x21, 0x2A, 0x1D, 0x0F, 0x42, 0x01, 0x0E;

local saves = 0;
local settings = { enabled = true, preset = 'game', turn_rate = 180, binds = {} };
keys.init(settings, function () saves = saves + 1; end);

-- One frame: the keys held, and what the game then reads.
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

test('the game preset changes nothing', function ()
    keys.usePreset('game');
    only(frame({ W, A }), { W, A }, 'W and A');
    only(frame({ TAB }), { TAB }, 'Tab');
    eq(keys.turnAxis, 0);
end);

test('WoW style: A and D turn, Q and E strafe with Shift, S backs up facing ahead', function ()
    keys.usePreset('wow');
    only(frame({ A }), {}, 'A is a turn: the game sees nothing');
    eq(keys.turnAxis, -1, 'turning left');
    only(frame({ D }), {}, 'D');
    eq(keys.turnAxis, 1, 'turning right');
    only(frame({ Q }), { A, LSHIFT }, 'Q strafes left');
    only(frame({ E }), { D, LSHIFT }, 'E strafes right');
    only(frame({ S }), { S, LSHIFT }, 'S backs up');
    only(frame({ W, D }), { W }, 'running and turning');
    eq(keys.turnAxis, 1);
    eq(keys.changed[A], true, 'A means something else now');
    eq(keys.changed[W], nil, 'W does not');
end);

test('WoW style: with the right button steering, A and D strafe', function ()
    keys.usePreset('wow');
    keys.steering = function () return true; end
    only(frame({ A }), { A, LSHIFT }, 'A strafes');
    eq(keys.turnAxis, 0);
    eq(keys.strafing, true, 'xifui holds the strafe');
    keys.steering = function () return false; end
    frame({ D });
    eq(keys.strafing, false, 'turning is no strafe');
    frame({ E });
    eq(keys.strafing, true, 'E strafes');
    keys.steering = function () return false; end
end);

test('Ctrl, Alt, menus and the off switch leave the keyboard alone', function ()
    keys.usePreset('wow');
    only(frame({ LCTRL, A }), { LCTRL, A }, 'Ctrl+A (auto-attack)');
    keys.bypass = function () return true; end
    only(frame({ A }), { A }, 'a menu is open');
    keys.bypass = function () return false; end
    settings.enabled = false;
    only(frame({ A }), { A }, 'turned off');
    settings.enabled = true;
end);

test('buffered presses of keys that mean something else are kept from the game', function ()
    keys.usePreset('wow');
    local e = { key = A, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, true, 'A');
    e = { key = W, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, false, 'W');
end);

test('picking a key: the next press, Esc keeps it, Backspace clears it', function ()
    keys.usePreset('game');
    keys.startCapture('nearest');
    only(frame({}), {}, 'nothing pressed');
    only(frame({ TAB }), {}, 'the press is not seen by the game');
    eq(keys.capturing, nil, 'done');
    eq(keys.keyFor('nearest'), TAB, 'Target nearest on Tab');
    eq(keys.keyFor('cycle'), 0, 'Switch target lost Tab');
    eq(keys.captureNote ~= nil, true, 'and says so');
    only(frame({ TAB }), { F8 }, 'Tab now targets the nearest');
    only(frame({ F8 }), {}, 'F8 no longer does');

    keys.startCapture('nearest'); frame({}); frame({ ESC });
    eq(keys.keyFor('nearest'), TAB, 'Esc kept it');
    keys.startCapture('nearest'); frame({}); frame({ BS });
    eq(keys.keyFor('nearest'), 0, 'Backspace cleared it');
    eq(saves > 0, true, 'saved');
    keys.usePreset('game');
    eq(keys.keyFor('nearest'), F8, 'the preset puts it back');
end);

test('a key held when picking starts does not count until pressed again', function ()
    keys.usePreset('game');
    keys.startCapture('lock');
    frame({ F });
    frame({ F });
    eq(keys.capturing, 'lock', 'still waiting');
    frame({});
    frame({ F });
    eq(keys.keyFor('lock'), F, 'F once pressed again');
    keys.usePreset('game');
end);

test('Enter xifui takes (attacking an enemy target) never reaches the game, release included', function ()
    keys.usePreset('game');
    local ENTER = 0x1C;
    local asked = 0;
    keys.enterTarget = function () asked = asked + 1; return true; end
    local down = { key = ENTER, down = true };
    keys.key_data(down);
    eq(down.blocked, true, 'buffered press kept');
    only(frame({ ENTER }), {}, 'held: the game sees nothing');
    only(frame({ ENTER }), {}, 'still held');
    eq(asked, 1, 'asked once a press');
    local winUp = { lparam = 0xC01C0001 };
    keys.windowKey(winUp);
    eq(winUp.blocked, true, 'window release kept');
    only(frame({}), {}, 'let go');
    local up = { key = ENTER, down = false };
    keys.key_data(up);
    eq(up.blocked, true, 'buffered release kept, even after the state saw it up');
    -- not taken: Enter is the game's as before
    keys.enterTarget = function () return false; end
    local d2 = { key = ENTER, down = true };
    keys.key_data(d2);
    eq(d2.blocked, nil, 'press to the game');
    only(frame({ ENTER }), { ENTER }, 'the game sees Enter');
    frame({});
    local u2 = { key = ENTER, down = false };
    keys.key_data(u2);
    eq(u2.blocked, nil, 'release to the game');
    keys.enterTarget = function () return false; end
end);

test('I opens the Inventory, as in FFXIV; the arrow keys turn the camera', function ()
    eq(keys.keyFor('win_inventory'), 0x17, 'I');
    eq(keys.keyFor('cam_up'), 0xC8, 'Up');
    eq(keys.keyFor('cam_down'), 0xD0, 'Down');
    eq(keys.keyFor('cam_left'), 0xCB, 'Left');
    eq(keys.keyFor('cam_right'), 0xCD, 'Right');
    local onI = 0;
    for _, a in ipairs(keys.ACTIONS) do if keys.keyFor(a.id) == 0x17 then onI = onI + 1; end end
    eq(onI, 1, 'nothing else on I');
end);

test('binds with modifiers: Alt+X, Ctrl+1, Shift+key; picking one; their names', function ()
    keys.usePreset('game');
    local dik = require('modules.keys.dik');
    local LALT, X, ONE, RSHIFT = 0x38, 0x2D, 0x02, 0x36;
    local fired = {};
    keys.onAction = function (id, shift) fired[#fired + 1] = id .. (shift and '+shift' or ''); end
    keys.assign('win_map', dik.ALT + X);
    eq(dik.name(keys.keyFor('win_map')), 'Alt+X', 'its name');
    eq(dik.short(dik.CTRL + ONE), 'c1', 'short, for a hotbar slot');
    eq(dik.short(ONE), '1', 'short, plain');
    only(frame({ X }), { X }, 'X alone is still X');
    only(frame({ LALT, X }), { LALT }, 'Alt+X: the game sees Alt, not X');
    eq(fired[1], 'win_map', 'Alt+X opens the map');
    only(frame({ LALT, X }), { LALT }, 'held');
    eq(#fired, 1, 'once a press');
    only(frame({ LALT, ONE }), { LALT, ONE }, 'other Alt keys stay the game\'s (macro palette)');
    frame({});
    -- the buffered and window events of Alt+X's X never reach the game; X alone does
    frame({ LALT });
    local d = { key = X, down = true };
    keys.key_data(d);
    eq(d.blocked, true, 'Alt+X press kept');
    local u = { key = X, down = false };
    keys.key_data(u);
    eq(u.blocked, true, 'and its release');
    frame({});
    local d2 = { key = X, down = true };
    keys.key_data(d2);
    eq(d2.blocked, nil, 'X alone to the game');

    -- a game control on Ctrl+F: the game sees its key alone, without Ctrl
    keys.assign('lock', dik.CTRL + F);
    only(frame({ LCTRL, F }), { 0x23 }, 'Ctrl+F locks on (H), Ctrl kept from it');
    only(frame({ F }), { F }, 'F alone passes');

    -- Shift+1 before 1's own bind; 1 with Shift held still slot 1 when Shift+1 is not a bind
    fired = {};
    frame({});
    only(frame({ LSHIFT, ONE }), { LSHIFT }, 'Shift+1 (no bind): slot 1, Shift seen');
    eq(fired[1], 'hb1_1+shift', 'slot 1 with Shift');
    frame({});
    keys.assign('hb2_1', dik.SHIFT + ONE);
    fired = {};
    frame({ RSHIFT, ONE });
    eq(fired[1], 'hb2_1', 'Shift+1 is bar 2 slot 1 now');
    eq(#fired, 1, 'not slot 1 too');
    frame({});
    frame({ ONE });
    eq(fired[2], 'hb1_1', '1 alone is still slot 1');
    frame({});

    -- picking: the modifiers held with the key; a modifier let go alone is the key itself
    keys.startCapture('win_journal');
    frame({}); frame({ LCTRL }); frame({ LCTRL, LALT }); frame({ LCTRL, LALT, X });
    eq(keys.keyFor('win_journal'), dik.CTRL + dik.ALT + X, 'Ctrl+Alt+X');
    eq(dik.name(keys.keyFor('win_journal')), 'Ctrl+Alt+X', 'named');
    eq(keys.keyFor('win_map'), dik.ALT + X, 'Alt+X is still the map');
    keys.startCapture('walk');
    frame({}); frame({ LSHIFT }); frame({});
    eq(keys.keyFor('walk'), LSHIFT, 'Left Shift alone');
    keys.onAction = function () end
    keys.usePreset('game');
end);

test('xifui on / off: Ctrl+Shift+X, even with xifui\'s keys off and in menus', function ()
    keys.usePreset('game');
    local dik = require('modules.keys.dik');
    local X = 0x2D;
    eq(keys.keyFor('xifui_toggle'), dik.CTRL + dik.SHIFT + X, 'Ctrl+Shift+X');
    eq(dik.name(keys.keyFor('xifui_toggle')), 'Ctrl+Shift+X', 'named');
    local fired = 0;
    keys.onAction = function (id) if id == 'xifui_toggle' then fired = fired + 1; end end
    frame({ LCTRL, LSHIFT, X });
    eq(fired, 1, 'on');
    frame({});
    settings.enabled = false;
    only(frame({ LCTRL, LSHIFT, X }), { LCTRL, LSHIFT }, 'keys off: still taken');
    eq(fired, 2, 'keys off: works');
    only(frame({ LCTRL, LSHIFT, X }), { LCTRL, LSHIFT }, 'held');
    eq(fired, 2, 'once a press');
    local d = { key = X, down = true };
    keys.key_data(d);
    eq(d.blocked, true, 'keys off: its press kept from the game');
    frame({});
    only(frame({ A }), { A }, 'everything else the game\'s');
    settings.enabled = true;
    keys.bypass = function () return true; end
    frame({ LCTRL, LSHIFT, X });
    eq(fired, 3, 'in a menu too');
    keys.bypass = function () return false; end
    frame({});
    keys.onAction = function () end
end);

return results;
