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

return results;
