-- Run from the repository root with LuaJIT: luajit tests/mouse_bindings.lua
package.path = './addon/xihq/?.lua;' .. package.path;
package.loaded['lib.debug'] = { log = function () end };

local ffi = require('ffi');
local keys = require('modules.keys.init');
local dik = require('modules.keys.dik');
local settings = { enabled = true, binds = {}, binds2 = {} };
keys.init(settings);

local ready, physical, calls, saved = true, {}, {}, 0;
keys.mouseReady = function () return ready; end;
keys.mouseHeld = function (vk) return physical[vk] == true; end;
keys.onAction = function (id) calls[#calls + 1] = id; end;
keys.saved = function () saved = saved + 1; end;

local function mouse(message, button, modifiers, blocked)
    local e = { message = message, wparam = 65536 * button + (modifiers or 0), blocked = blocked or false };
    local handled = keys.mouse(e);
    return handled, e.blocked;
end

local function poll(scan)
    local state = ffi.new('uint8_t[256]');
    if scan then state[scan] = 0x80; end
    keys.key_state({ data_raw = state });
    return state;
end

local DOWN, UP = 0x20B, 0x20C;
assert(not mouse(DOWN, 1), 'an unbound button passes through');
keys.startCapture('win_inventory', 2);
assert(mouse(DOWN, 1, 0, true), 'the picker captures a button over its own window');
assert(settings.binds2.win_inventory == dik.MOUSE4 and dik.name(dik.MOUSE4) == 'Mouse4' and saved == 1);
assert(mouse(UP, 1));
poll();
assert(#calls == 0, 'picking a binding does not run it');

physical[5] = true;
assert(mouse(DOWN, 1));
assert(poll()[dik.MOUSE4] == 0, 'virtual mouse codes stay out of keyboard state');
poll();
assert(#calls == 1 and calls[1] == 'win_inventory', 'holding a button fires an own action once');
physical[5] = false;
assert(mouse(UP, 1));
poll();
assert(mouse(DOWN, 1));
assert(mouse(UP, 1));
poll();
assert(#calls == 2, 'a quick tap still runs the action');
poll();

keys.startCapture('win_map', 1);
assert(mouse(DOWN, 2, 8));
assert(settings.binds.win_map == dik.CTRL + dik.MOUSE5);
assert(mouse(UP, 2));
physical[6] = true;
assert(not mouse(DOWN, 2), 'an unmatched modifier passes through');
assert(mouse(DOWN, 2, 8));
poll(0x1D);
assert(calls[3] == 'win_map');
ready = false;
poll(0x1D);
ready = true;
poll(0x1D);
assert(#calls == 3, 'a held button does not resume after focus is lost');
assert(mouse(UP, 2));

keys.assign('walk', dik.MOUSE5, 2);
assert(mouse(DOWN, 2));
local state = poll();
assert(state[0x13] == 0x80 and state[dik.MOUSE5] == 0, 'a native action gets its game key');
assert(mouse(UP, 2));
assert(poll()[0x13] == 0);
print('Mouse keybind tests passed.');
