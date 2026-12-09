-- Tests for each control's two keys (Primary and Secondary), both live.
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

local I, J, K, L, UP, LEFT, A, D, Q, TAB, F8, BS = 0x17, 0x24, 0x25, 0x26, 0xC8, 0xCB, 0x1E, 0x20, 0x10, 0x0F, 0x42, 0x0E;
local CAM_UP, CAM_LEFT, CAM_DOWN = 0x17, 0x24, 0x25;   -- the game's own camera keys (I, J, K)

local saves = 0;
local settings = { enabled = true, preset = 'game', turn_rate = 180, binds = {} };   -- an old save: no binds2
keys.init(settings, function () saves = saves + 1; end);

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
local function pick(id, slot, key)
    keys.startCapture(id, slot);
    frame({});
    frame({ key });
    frame({});
end

test('an old save: Primary as it was, Secondary none; the arrow keys turn the camera', function ()
    keys.usePreset('game');
    settings.binds2 = nil;
    keys.rebuild();
    eq(keys.SLOTS, 2, 'two slots');
    eq(keys.keyFor('cam_up'), UP, 'Camera up: Up');
    eq(keys.keyFor('cam_up', 2), 0, 'no Secondary');
    eq(keys.keyFor('win_inventory'), I, 'I: Inventory');
    eq(keys.keyFor('win_journal'), J, 'J: Journal');
    for _, a in ipairs(keys.ACTIONS) do eq(keys.keyFor(a.id, 2), 0, a.id .. ': no Secondary to start'); end
end);

test('both keys live: arrows and IJKL turn the camera', function ()
    keys.usePreset('game');
    pick('cam_up', 2, I);
    pick('cam_left', 2, J);
    pick('cam_down', 2, K);
    eq(keys.keyFor('cam_up', 2), I, 'Camera up Secondary: I');
    eq(keys.keyFor('cam_up'), UP, 'Primary kept');
    eq(keys.keyFor('win_inventory'), 0, 'Inventory lost I');
    eq(keys.keyFor('win_journal'), 0, 'Journal lost J');
    eq(keys.captureNote, nil, 'K was free');
    only(frame({ UP }), { CAM_UP }, 'Up: camera up');
    frame({});
    only(frame({ I }), { CAM_UP }, 'I: camera up too');
    frame({});
    only(frame({ J }), { CAM_LEFT }, 'J: camera left');
    frame({});
    only(frame({ LEFT }), { CAM_LEFT }, 'Left: camera left');
    frame({});
    only(frame({ UP, I }), { CAM_UP }, 'both at once: still one control');
    frame({});
    eq(saves > 0, true, 'saved');
    eq(settings.binds2.cam_up, I, 'stored in binds2');
end);

test('a conflict is per key: a key moves from the other slot, and the note says who lost it', function ()
    keys.usePreset('game');
    pick('cam_up', 2, I);
    eq(keys.captureNote, 'Camera up is on I now; Inventory lost it.', 'note');
    pick('win_inventory', 1, I);   -- I back on the Inventory: Camera up's Secondary loses it
    eq(keys.keyFor('win_inventory'), I, 'Inventory on I');
    eq(keys.keyFor('cam_up', 2), 0, "Camera up's Secondary lost it");
    eq(keys.keyFor('cam_up'), UP, 'its Primary kept');
    -- a control's own other slot: no key twice
    pick('cam_up', 2, UP);
    eq(keys.keyFor('cam_up', 2), UP, 'Secondary: Up');
    eq(keys.keyFor('cam_up'), 0, 'Primary gave it up');
    eq(keys.captureNote, nil, 'nothing of another control moved');
    only(frame({ UP }), { CAM_UP }, 'Up still turns the camera');
    frame({});
end);

test('clearing either slot: Backspace while picking, or assign 0; the other slot stays', function ()
    keys.usePreset('game');
    pick('nearest', 2, Q);
    eq(keys.keyFor('nearest', 2), Q, 'Q');
    pick('nearest', 2, BS);
    eq(keys.keyFor('nearest', 2), 0, 'Backspace cleared Secondary');
    eq(keys.keyFor('nearest'), F8, 'Primary kept');
    pick('nearest', 2, Q);
    keys.assign('nearest', 0, 1);
    eq(keys.keyFor('nearest'), 0, 'Primary cleared');
    eq(keys.keyFor('nearest', 2), Q, 'Secondary kept');
    only(frame({ Q }), { F8 }, 'Q targets the nearest');
    frame({});
    only(frame({ F8 }), {}, 'F8 does nothing now');
    frame({});
end);

test('a default gives way to your Secondary on its key; a preset clears both slots', function ()
    keys.usePreset('game');
    keys.assign('nearest', TAB, 2);
    eq(keys.keyFor('cycle'), 0, 'Switch target lost Tab');
    keys.usePreset('game');
    eq(keys.keyFor('nearest', 2), 0, 'Secondary cleared');
    eq(keys.keyFor('cycle'), TAB, 'Switch target back on Tab');
end);

test('turn keys on two slots: holding both still turns once', function ()
    keys.usePreset('wow');
    keys.assign('turn_left', LEFT, 2);
    frame({ A });
    eq(keys.turnAxis, -1, 'A turns');
    frame({});
    frame({ LEFT });
    eq(keys.turnAxis, -1, 'Left turns');
    frame({ A, LEFT });
    eq(keys.turnAxis, -1, 'both: once');
    frame({});
    keys.usePreset('game');
end);

test('movement held off on this server: no Secondary for its controls', function ()
    keys.usePreset('wow');
    keys.assign('turn_right', L, 2);
    local was = keys.movementOk;
    keys.movementOk = function () return false; end
    keys.rebuild();
    eq(keys.keyFor('turn_right', 2), 0, 'held');
    keys.movementOk = was;
    keys.rebuild();
    eq(keys.keyFor('turn_right', 2), L, 'kept as set');
    keys.usePreset('game');
end);

test('keyShown: Primary, else Secondary', function ()
    keys.usePreset('game');
    keys.assign('win_currency', Q, 2);
    eq(keys.keyShown('win_currency'), Q, 'Secondary shown');
    eq(keys.keyShown('win_inventory'), I, 'Primary shown');
    keys.usePreset('game');
end);

return results;
