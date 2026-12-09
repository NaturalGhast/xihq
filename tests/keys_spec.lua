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

-- The user: A / D strafe should be the default (set by hand, the right button's strafe was fixed on retail).
test('the game preset: A and D strafe (the game\'s with Shift); a key of yours on A or D is kept', function ()
    keys.usePreset('game');
    only(frame({ W }), { W }, 'W');
    only(frame({ A }), { A, LSHIFT }, 'A strafes left');
    only(frame({ D }), { D, LSHIFT }, 'D strafes right');
    only(frame({ TAB }), { TAB }, 'Tab');
    eq(keys.turnAxis, 0);
    eq(keys.keyFor('left'), 0, 'Move left: none to start');
    -- a config of yours with Turn left / right on A / D (set before this default): kept, no strafe
    settings.binds = { left = 0, right = 0, turn_left = A, turn_right = D };
    keys.rebuild();
    eq(keys.keyFor('strafe_left'), 0, 'gives way to your Turn left');
    only(frame({ A }), {}, 'A turns');
    eq(keys.turnAxis, -1);
    -- Move left put back on A yourself: the game's own A
    settings.binds = { left = A };
    keys.rebuild();
    eq(keys.keyFor('strafe_left'), 0, 'gives way to your Move left');
    only(frame({ A }), { A }, "A is the game's");
    eq(keys.keyFor('strafe_right'), D, 'D still strafes');
    keys.usePreset('game');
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
    eq(keys.strafing, true, 'XIHQ holds the strafe');
    keys.steering = function () return false; end
    frame({ D });
    eq(keys.strafing, false, 'turning is no strafe');
    frame({ E });
    eq(keys.strafing, true, 'E strafes');
    keys.steering = function () return false; end
end);

test('locked on, A and D strafe round the target (the game keeps facing it); unlocked they turn again', function ()
    keys.usePreset('wow');
    keys.lockedOn = function () return true; end
    only(frame({ A }), { A, LSHIFT }, 'A strafes left, as Q does');
    eq(keys.turnAxis, 0, 'no turn');
    only(frame({ D }), { D, LSHIFT }, 'D strafes right');
    keys.lockedOn = function () error('broken'); end   -- a failing seam: not locked
    only(frame({ A }), {}, 'A turns again');
    eq(keys.turnAxis, -1);
    keys.lockedOn = function () return false; end
    keys.usePreset('game');
    keys.lockedOn = function () return true; end
    only(frame({ A }), { A, LSHIFT }, "the game's keys: A strafes round the target, as the WoW keys' does");
    keys.lockedOn = function () return false; end
end);

test("Lock on / off is XIHQ's: its key reaches XIHQ, never the game", function ()
    keys.usePreset('game');
    local got;
    local was = keys.onAction;
    keys.onAction = function (id) got = id; end
    only(frame({ 0x23 }), {}, 'H kept from the game');
    eq(got, 'lock', 'XIHQ toggles the lock');
    frame({});
    keys.tap(0x23, 3);
    only(frame({}), { 0x23 }, "XIHQ presses the game's lock key itself");
    frame({}); frame({}); frame({});
    keys.onAction = was;
end);

test("one Tab press steps the target once, though a window's focus blanks it for a poll", function ()
    keys.usePreset('game');
    local fired = 0;
    local was, own = keys.onAction, keys.ownActive;
    keys.ownActive = function (id) return id == 'cycle'; end
    keys.rebuild();
    keys.onAction = function (id) if id == 'cycle' then fired = fired + 1; end end
    local down = true;
    keys.physical = function (k) if k == TAB then return down; end return false; end
    frame({ TAB });
    frame({});                                   -- ImGui took the focus: Tab blanked for a poll, still held
    frame({ TAB });
    eq(fired, 1, 'once');
    down = false;
    frame({});                                   -- let go
    down = true;
    frame({ TAB });
    eq(fired, 2, 'the next press counts');
    keys.physical = function () return nil; end
    frame({}); frame({ TAB });
    eq(fired, 3, "can't tell: each press as the key state has it");
    frame({});
    keys.onAction, keys.ownActive = was, own;
    keys.rebuild();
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
    only(frame({ TAB }), {}, 'Tab still held from picking it: still kept');
    frame({});
    only(frame({ TAB }), { F8 }, 'pressed again, Tab targets the nearest');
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

test('Enter XIHQ takes (attacking an enemy target) never reaches the game, release included', function ()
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

test("XIHQ's own Enter for the game (a right-click's talk) gets through the Enter guard; yours on a target doesn't", function ()
    keys.usePreset('game');
    local cm = require('modules.ui.cmdmenu');
    local menu = '';
    keys.enterTarget = function ()
        return cm.enterTaken(true, function () return menu; end, function () return false; end);
    end
    -- a right-click's talk: the NPC targeted, Enter tapped for the game for 2 polls
    keys.tap(0x1C, 2);
    only(frame({}), { 0x1C }, 'tapped Enter reaches the game');
    only(frame({}), { 0x1C }, 'and the next poll');
    only(frame({}), {}, 'then let go');
    -- your own Enter, no menu up (an NPC, a door, a mob or nothing targeted): kept (chat's)
    only(frame({ 0x1C }), {}, 'your Enter: kept');
    frame({});
    -- a game menu with the focus (Yes / No): its Enter
    menu = 'comyn';
    only(frame({ 0x1C }), { 0x1C }, 'Enter on Yes / No: the game\'s');
    frame({});
    menu = '';
    -- a tap still goes (XIHQ only taps for an NPC or door it targeted)
    keys.tap(0x1C, 1);
    only(frame({}), { 0x1C }, 'tap always reaches the game');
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
    local LALT, X, ONE, RSHIFT = 0x38, 0x2C, 0x02, 0x36;   -- (X here is Z: X is Heal)
    local fired = {};
    keys.onAction = function (id, shift) fired[#fired + 1] = id .. (shift and '+shift' or ''); end
    keys.assign('win_map', dik.ALT + X);
    eq(dik.name(keys.keyFor('win_map')), 'Alt+Z', 'its name');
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
    keys.assign('view', dik.CTRL + F);
    only(frame({ LCTRL, F }), { 0x2F }, 'Ctrl+F first person (V), Ctrl kept from it');
    only(frame({ F }), { F }, 'F alone passes');

    -- Shift+1 before 1's own bind; 1 with Shift held still slot 1 when Shift+1 is not a bind
    keys.assign('hb2_1', 0);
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
    eq(dik.name(keys.keyFor('win_journal')), 'Ctrl+Alt+Z', 'named');
    eq(keys.keyFor('win_map'), dik.ALT + X, 'Alt+X is still the map');
    keys.startCapture('walk');
    frame({}); frame({ LSHIFT }); frame({});
    eq(keys.keyFor('walk'), LSHIFT, 'Left Shift alone');
    keys.onAction = function () end
    keys.usePreset('game');
end);

test('bar 2 on Shift+1-0 and bar 3 on Ctrl+1-0 to start; your own keys win; the game sees neither', function ()
    local dik = require('modules.keys.dik');
    keys.usePreset('game');
    local ONE, ZERO = 0x02, 0x0B;
    eq(keys.keyFor('hb2_1'), dik.SHIFT + ONE, 'bar 2 slot 1: Shift+1');
    eq(keys.keyFor('hb2_10'), dik.SHIFT + ZERO, 'bar 2 slot 10: Shift+0');
    eq(keys.keyFor('hb3_1'), dik.CTRL + ONE, 'bar 3 slot 1: Ctrl+1');
    eq(keys.keyFor('hb3_10'), dik.CTRL + ZERO, 'bar 3 slot 10: Ctrl+0');
    eq(keys.keyFor('hb2_11') .. ' ' .. keys.keyFor('hb3_12') .. ' ' .. keys.keyFor('hb4_1'), '0 0 0', 'the rest: none');
    eq(dik.name(keys.keyFor('hb3_1')), 'Ctrl+1', 'named');
    -- pressed: the slot, and the game never sees the digit (its Ctrl macro palette doesn't fire)
    local got = {};
    keys.onAction = function (id) got[#got + 1] = id; end
    frame({});
    only(frame({ 0x1D, ONE }), { 0x1D }, 'Ctrl+1: Ctrl alone reaches the game');
    eq(got[1], 'hb3_1', 'Ctrl+1: bar 3 slot 1');
    frame({});
    only(frame({ 0x2A, ONE }), { 0x2A }, 'Shift+1: Shift alone reaches the game');
    eq(got[2], 'hb2_1', 'Shift+1: bar 2 slot 1');
    frame({});
    only(frame({ 0x2A, 0x11 }), { 0x2A, 0x11 }, 'Shift held: W still moves');
    frame({});
    keys.onAction = function () end
    -- no two controls start on one key
    local seen = {};
    for _, a in ipairs(keys.ACTIONS) do
        local k = keys.keyFor(a.id);
        if k ~= 0 and a.own then
            eq(seen[k], nil, ('%s and %s both on %s'):format(tostring(seen[k]), a.id, dik.name(k)));
            seen[k] = a.id;
        end
    end
    -- a key of yours: the default gives way; your own bind on the slot stays
    keys.assign('win_journal', dik.SHIFT + ONE);
    eq(keys.keyFor('hb2_1'), 0, 'Shift+1 is yours for the Journal');
    eq(keys.keyFor('win_journal'), dik.SHIFT + ONE);
    keys.assign('hb3_2', dik.ALT + ONE);
    eq(keys.keyFor('hb3_2'), dik.ALT + ONE, 'a slot you set keeps its key');
    keys.usePreset('game');
    eq(keys.keyFor('hb2_1'), dik.SHIFT + ONE, 'Start from: the defaults again');
end);

test("O is Social (Player Search first): XIHQ's, the game never sees it; a key of yours on O keeps it", function ()
    keys.usePreset('game');
    local O = 0x18;
    eq(keys.keyFor('win_social'), O, 'Social on O');
    local fired, was = {}, keys.onAction;
    keys.onAction = function (id) fired[#fired + 1] = id; end
    frame({});
    only(frame({ O }), {}, 'O kept from the game');
    eq(fired[1], 'win_social', 'O: Social');
    frame({});
    frame({ LCTRL });
    frame({ LCTRL, O });
    eq(fired[2], nil, 'Ctrl+O: not Social');
    frame({});
    -- saved binds: another control of yours on O keeps it, Social has none; your own Social key stays
    keys.assign('win_journal', O);
    eq(keys.keyFor('win_social'), 0, 'O yours for the Journal: Social on none');
    keys.usePreset('game');
    keys.assign('win_social', 0x43);
    eq(keys.keyFor('win_social'), 0x43, 'your own key for Social stays');
    keys.usePreset('game');
    eq(keys.keyFor('win_social'), O, 'back to the defaults: O');
    keys.onAction = was;
end);

test("Alt alone let go: kept from the window (Windows' menu mode); Alt with another key, typing, XIHQ off: not", function ()
    local ALT_DOWN, ALT_REP, ALT_UP = 0x20380001, 0x60380001, 0xC0380001;
    local function msg(vk, lp, blocked) return { wparam = vk, lparam = lp, blocked = blocked or false }; end
    local function press(vk, lp, blocked)
        local e = msg(vk, lp, blocked);
        local kept = keys.altUp(e, false);
        if not kept then keys.altSaw(e); end
        return kept;
    end
    eq(press(0x12, ALT_DOWN), false, 'its press goes on');
    eq(press(0x12, ALT_REP), false);
    eq(press(0x12, ALT_UP), true, 'alone: its release kept');
    -- Alt+P reaching the window (a key of the game's): not alone
    press(0x12, ALT_DOWN);
    press(0x50, 0x20190001);
    eq(press(0x12, ALT_UP), false, 'Alt+P reached the window: Windows has no menu mode to start');
    -- Alt+P kept by XIHQ (its chat shortcut): alone as Windows sees it
    press(0x12, ALT_DOWN);
    press(0x50, 0x20190001, true);
    eq(press(0x12, ALT_UP), true, 'Alt+P kept: the release kept too');
    -- a release of another key while Alt is held doesn't count
    press(0x12, ALT_DOWN);
    press(0x50, 0xE0190001);
    eq(press(0x12, ALT_UP), true, "another key's release: still alone");
    -- typing in a text box: left alone
    press(0x12, ALT_DOWN);
    eq(keys.altUp(msg(0x12, ALT_UP), true), false, 'typing: not kept');
    -- a release with no press seen (Alt-Tab back in): not kept
    eq(press(0x12, ALT_UP), false, 'no press seen');
    -- XIHQ's keys off: the game's as before
    settings.enabled = false;
    press(0x12, ALT_DOWN);
    eq(press(0x12, ALT_UP), false, 'XIHQ off');
    settings.enabled = true;
end);

test("X is Heal: XIHQ's, the game never sees it; Ctrl+Shift+X stays the on / off key", function ()
    keys.usePreset('game');
    local X = 0x2D;
    eq(keys.keyFor('heal'), X, 'X');
    for _, a in ipairs(keys.ACTIONS) do
        if a.id ~= 'heal' then eq(keys.keyFor(a.id) == X, false, a.id .. ' not on X'); end
    end
    local got;
    local was = keys.onAction;
    keys.onAction = function (id) got = id; end
    only(frame({ X }), {}, 'X kept from the game');
    eq(got, 'heal', 'Heal');
    frame({});
    keys.onAction = was;
end);

test('XIHQ on / off: Ctrl+Shift+X, even with xihq\'s keys off and in menus', function ()
    keys.usePreset('game');
    local dik = require('modules.keys.dik');
    local X = 0x2D;
    eq(keys.keyFor('xihq_toggle'), dik.CTRL + dik.SHIFT + X, 'Ctrl+Shift+X');
    eq(dik.name(keys.keyFor('xihq_toggle')), 'Ctrl+Shift+X', 'named');
    local fired = 0;
    keys.onAction = function (id) if id == 'xihq_toggle' then fired = fired + 1; end end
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

-- ---------------------------------------------------------------- classic mode (all of XIHQ off)
local classic = require('modules.classic');
local SPACE, F1, X = 0x39, 0x3B, 0x2D;

test('classic mode: every part off, and each back as it was', function ()
    local s = { chat = { enabled = true }, camera = { enabled = false }, keys = settings, ui = { enabled = true } };
    settings.enabled = true;
    eq(classic.switch(s, true), true, 'off');
    eq(classic.isOff(s), true, 'classic');
    for _, k in ipairs({ 'chat', 'camera', 'keys', 'ui' }) do eq(s[k].enabled, false, k .. ' off'); end
    eq(classic.switch(s, true), false, 'off already');
    eq(classic.switch(s, false), true, 'on');
    eq(s.chat.enabled, true, 'chat back'); eq(s.keys.enabled, true, 'keys back'); eq(s.ui.enabled, true, 'ui back');
    eq(s.camera.enabled, false, 'mouselook stays off: it was');
    eq(classic.switch(s, false), false, 'on already');
end);

test('classic mode: Space, Tab and F1 are the game\'s; only Ctrl+Shift+X is xihq\'s', function ()
    keys.usePreset('game');
    local s = { chat = { enabled = true }, camera = { enabled = true }, keys = settings, ui = { enabled = true } };
    local fired = {};
    keys.onAction = function (id) fired[#fired + 1] = id; end
    keys.ownActive = function () return true; end   -- XIHQ's windows on: Tab is its targeting
    keys.rebuild();
    only(frame({ SPACE }), {}, 'on: Space is the jump');
    eq(fired[1], 'jump', 'jumped'); frame({});
    eq(keys.changed[SPACE], true, 'on: Space\'s press kept from the game');
    only(frame({ TAB }), {}, 'on: Tab is xihq\'s');
    frame({});
    fired = {};
    classic.switch(s, true);
    keys.ownActive = function () return false; end   -- (the windows' part off)
    keys.rebuild();
    only(frame({ SPACE }), { SPACE }, 'off: Space reaches the game');
    frame({});
    only(frame({ TAB }), { TAB }, 'off: Tab'); frame({});
    only(frame({ F1 }), { F1 }, 'off: F1'); frame({});
    only(frame({ W, A }), { W, A }, 'off: movement as it is'); frame({});
    eq(#fired, 0, 'off: nothing of xihq\'s fired');
    local d = { key = SPACE, down = true };
    keys.key_data(d);
    eq(d.blocked, nil, 'off: Space\'s press reaches the game');
    only(frame({ LCTRL, LSHIFT, X }), { LCTRL, LSHIFT }, 'off: the on/off key still taken');
    eq(fired[1], 'xihq_toggle', 'and works'); frame({});
    fired = {};
    classic.switch(s, false);
    keys.ownActive = function () return true; end
    keys.rebuild();
    only(frame({ SPACE }), {}, 'on again: Space jumps');
    eq(fired[1], 'jump', 'jumped again'); frame({});
    keys.onAction = function () end
    keys.ownActive = function () return false; end
    keys.rebuild();
end);

test('classic mode: the jump, buttons, held keys and what waited for the game stand down, and come back', function ()
    local calls = {};
    local function rec(name) return function (...) calls[#calls + 1] = name .. ':' .. tostring((...)); end end
    local B = require('modules.camera.buttons');
    local keypass = { on = true };
    local d = {
        jump = { setOn = rec('jump') }, buttons = B, keypass = keypass, keys = keys,
        chat = { standDown = rec('chat') }, interact = { cancel = rec('interact') },
        targeting = { reset = rec('targeting') },
    };
    -- a press XIHQ still had to make for the game (Enter, a moment after a click)
    keys.tap(0x1C, 3);
    local s = { classic = true };
    classic.apply(s, d);
    eq(table.concat(calls, ' '), 'jump:false chat:nil interact:nil targeting:nil', 'stood down');
    eq(B.on, false, 'buttons off'); eq(keypass.on, false, 'keys over windows off');
    settings.enabled = false;
    only(frame({}), {}, 'no tap left for the game');
    settings.enabled = true;
    -- the buttons: the activation click reaches the game; its release is still looked after (focus loss)
    B.sys.front = function () return false; end
    local e = { message = 0x201, x = 1, y = 2 };
    eq(B.activation(e), false, 'activation click the game\'s'); eq(e.blocked, nil, 'not blocked');
    B.seen({ message = 0x201, x = 1, y = 2 });
    eq(B.down.l ~= nil, true, 'press counted: its release given on focus loss, in classic too');
    B.down = {};
    calls = {};
    s.classic = false;
    classic.apply(s, d);
    eq(table.concat(calls, ' '), 'jump:true', 'jump back, nothing cleared');
    eq(B.on, true, 'buttons back'); eq(keypass.on, true, 'keys over windows back');
end);

test('picking a key: the press, its repeats and release reach neither the game nor XIHQ, modifiers too', function ()
    keys.usePreset('game');
    local dik = require('modules.keys.dik');
    local X, SLASH = 0x2C, 0x35;   -- (Z: X is Heal)
    local fired = {};
    keys.onAction = function (id) fired[#fired + 1] = id; end
    local function ev(k, down) local e = { key = k, down = down, blocked = false }; keys.key_data(e); return e.blocked; end
    local function msg(k, up, rep)
        local lp = bit.lshift(k, 16);
        if rep then lp = bit.bor(lp, 0x40000000); end
        if up then lp = bit.bor(lp, 0x80000000); end
        local e = { lparam = lp, blocked = false };
        keys.windowKey(e);
        return e.blocked;
    end
    keys.startCapture('win_currency');
    frame({});
    -- while picking: any key, as a buffered press and as a window message, is nobody's
    eq(ev(SLASH, true), true, '/ pressed while picking: kept (chat would open)');
    eq(msg(SLASH), true, 'and its window message');
    eq(ev(SLASH, false), true, 'its release');
    eq(msg(SLASH, true), true, 'its release message');
    -- Ctrl+X: picked
    eq(ev(LCTRL, true), true, 'Ctrl');
    frame({ LCTRL });
    eq(ev(X, true), true, 'X');
    only(frame({ LCTRL, X }), {}, 'the game sees nothing as it is picked');
    eq(keys.keyFor('win_currency'), dik.CTRL + X, 'Ctrl+X');
    -- still held after: nobody's, its repeats and release included
    only(frame({ LCTRL, X }), {}, 'still held: kept from the game');
    eq(#fired, 0, 'and Currency did not open');
    eq(msg(X, false, true), true, 'a repeat');
    eq(ev(X, true), true, 'a late press event of the same press');
    eq(ev(X, false), true, 'X let go');
    eq(msg(X, true), true, 'its release message');
    only(frame({ LCTRL }), {}, 'Ctrl still held: kept');
    eq(ev(LCTRL, false), true, 'Ctrl let go');
    frame({});
    -- let go: back to normal, and the bind works
    eq(ev(X, true), false, 'a fresh X reaches the game');
    ev(X, false);
    frame({ LCTRL, X });
    eq(fired[1], 'win_currency', 'Ctrl+X opens Currency now');
    frame({});
    -- a modifier alone: its release, which comes after it is picked, is kept too
    fired = {};
    keys.startCapture('walk');
    frame({});
    eq(ev(LSHIFT, true), true, 'Shift pressed');
    frame({ LSHIFT });
    frame({});
    eq(keys.keyFor('walk'), LSHIFT, 'Left Shift alone');
    eq(keys.capturing, nil, 'done');
    eq(ev(LSHIFT, false), true, 'its release, after: kept');
    eq(keys.pickKeyData({ key = LSHIFT, down = true }), false, 'a new press is not the picking\'s');
    ev(LSHIFT, false);
    -- a release that never comes as an event is forgotten after a while
    keys.startCapture('lock');
    frame({});
    ev(Q, true);
    frame({ Q });
    eq(keys.keyFor('lock'), Q, 'Q');
    for _ = 1, 80 do frame({}); end
    eq(keys.pickKeyData({ key = Q, down = true }), false, 'Q\'s lost release forgotten');
    keys.onAction = function () end
    keys.usePreset('game');
end);

test('the list of keys shows the move / turn pair the layout uses (all with Show every control)', function ()
    local by = keys.byId;
    keys.usePreset('game');
    eq(keys.listed(by.left), true, 'XI: Move left');
    eq(keys.listed(by.turn_left), false, 'XI: Turn left hidden (no key)');
    eq(keys.listed(by.turn_right), false, 'XI: Turn right hidden');
    eq(keys.listed(by.turn_left, true), true, 'shown with Show every control');
    eq(keys.listed(by.forward), true, 'others always');
    keys.usePreset('wow');
    eq(keys.listed(by.turn_left), true, 'WoW: Turn left');
    eq(keys.listed(by.left), false, 'WoW: Move left hidden');
    eq(keys.listed(by.strafe_left), true, 'strafing always');
    -- a key you put on the other pair yourself: that pair shows
    keys.usePreset('game');
    keys.assign('turn_left', 0x10);
    eq(keys.listed(by.turn_left), true, 'bound by you: shown');
    eq(keys.listed(by.turn_right), true, 'with its other half');
    keys.usePreset('game');
    eq(keys.listed(by.turn_left), false, 'the layout again: hidden');
end);

test('Synthesis on N: opens it, in the list of keys, rebindable; the game\'s again in classic mode', function ()
    local N = 0x31;
    keys.usePreset('game');
    eq(keys.keyFor('win_synth'), N, 'Synthesis: N');
    eq(keys.keyFor('win_armoury'), 0, 'the Armoury Chest: no key (N was its)');
    for _, a in ipairs(keys.ACTIONS) do
        if a.id ~= 'win_synth' then eq(keys.keyFor(a.id) == N, false, a.id .. ' not on N'); end
    end
    eq(keys.byId.win_synth.group, 'Menus', 'listed under Menus');
    eq(keys.listed(keys.byId.win_synth), true, 'in the list of keys');
    local fired = {};
    keys.onAction = function (id) fired[#fired + 1] = id; end
    keys.rebuild();
    only(frame({ N }), {}, 'N: the game sees nothing');
    eq(fired[1], 'win_synth', 'N opens Synthesis'); frame({});
    -- classic mode: N is the game's
    fired = {};
    local s = { chat = { enabled = true }, camera = { enabled = true }, keys = settings, ui = { enabled = true } };
    classic.switch(s, true);
    keys.rebuild();
    only(frame({ N }), { N }, 'classic: N reaches the game'); frame({});
    eq(#fired, 0, 'classic: Synthesis not opened');
    classic.switch(s, false);
    keys.rebuild();
    -- rebound
    keys.assign('win_synth', 0x30);
    eq(keys.keyFor('win_synth'), 0x30, 'rebound to B');
    keys.usePreset('game');
    -- a key you put something else on before: the new default gives way
    settings.binds.hb1_11 = N;
    keys.rebuild();
    eq(keys.keyFor('win_synth'), 0, 'N already yours: Synthesis has no key');
    eq(keys.keyFor('hb1_11'), N, 'and yours stays');
    keys.onAction = function () end
    keys.usePreset('game');
    eq(keys.keyFor('win_synth'), N, 'the layout again: N');
end);

test('Use Confirm keybind: Enter (taken from the game) fires Confirm once a press; off: nothing of XIHQ\'s', function ()
    keys.usePreset('game');
    local ENTER = 0x1C;
    local fired = 0;
    local was, own, wasTarget = keys.onAction, keys.ownActive, keys.enterTarget;
    keys.onAction = function (id) if id == 'confirm' then fired = fired + 1; end end
    keys.enterTarget = function () return true; end   -- no menu, no event: XIHQ's (cmdmenu.enterTaken)
    keys.physical = function () return nil; end
    -- on
    keys.ownActive = function (id) return id == 'confirm'; end
    keys.rebuild();
    only(frame({ ENTER }), {}, 'the game sees no Enter');
    only(frame({ ENTER }), {}, 'held');
    eq(fired, 1, 'Confirm once');
    frame({});
    frame({ ENTER });
    eq(fired, 2, 'the next press');
    frame({});
    -- rebound to F: F confirms, Enter doesn't
    settings.binds.confirm = F;
    keys.rebuild();
    only(frame({ F }), {}, 'F: the game sees nothing');
    eq(fired, 3, 'F confirms');
    frame({});
    frame({ ENTER });
    eq(fired, 3, 'Enter no longer');
    frame({});
    settings.binds.confirm = nil;
    -- off: Enter is the game's Select as before (taken: nobody's)
    keys.ownActive = function () return false; end
    keys.rebuild();
    only(frame({ ENTER }), {}, 'taken: kept from the game');
    frame({});
    eq(fired, 3, 'no Confirm of XIHQ\'s');
    keys.enterTarget = function () return false; end
    only(frame({ ENTER }), { ENTER }, 'not taken: the game\'s');
    frame({});
    keys.onAction, keys.ownActive, keys.enterTarget = was, own, wasTarget;
    keys.rebuild();
end);

test('the number pad\'s Enter is Enter: Confirm on it (taken from the game), the game\'s Enter otherwise', function ()
    keys.usePreset('game');
    local ENTER, NUMENTER = 0x1C, 0x9C;
    local fired = {};
    local was, own, wasTarget = keys.onAction, keys.ownActive, keys.enterTarget;
    keys.onAction = function (id) fired[#fired + 1] = id; end
    keys.enterTarget = function () return true; end   -- XIHQ on, no menu: Enter is XIHQ's
    keys.physical = function () return nil; end
    keys.ownActive = function (id) return id == 'confirm'; end   -- Use Confirm keybind on, Confirm on Enter
    keys.rebuild();
    frame({});
    only(frame({ NUMENTER }), {}, 'num Enter kept from the game');
    only(frame({ NUMENTER }), {}, 'held');
    eq(#fired, 1, 'Confirm once a press');
    eq(fired[1], 'confirm', 'num Enter: Confirm (acts on the target)');
    frame({});
    only(frame({ ENTER }), {}, 'Enter');
    eq(fired[2], 'confirm', 'Enter: Confirm, as before');
    frame({});
    local e = { key = NUMENTER, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, true, 'num Enter: its buffered press kept');
    e = { key = NUMENTER, down = false, blocked = false };
    keys.key_data(e);
    eq(e.blocked, true, 'and its release');
    local m = { lparam = 0x1C * 0x10000 + 0x01000000 + 1, blocked = false };   -- VK_RETURN, extended: num Enter
    keys.windowKey(m);
    eq(m.blocked, true, 'num Enter: its WM_KEYDOWN kept');
    m = { lparam = 0xC0000000 + 0x1C * 0x10000 + 0x01000000 + 1, blocked = false };
    keys.windowKey(m);
    eq(m.blocked, true, 'and its WM_KEYUP');
    frame({});
    -- a game menu or event open: the game's Enter, num Enter included
    local wasBy = keys.bypass;
    keys.bypass = function () return true; end
    fired = {};
    only(frame({ NUMENTER }), { NUMENTER }, 'a game menu: num Enter the game\'s');
    eq(#fired, 0, 'nothing of XIHQ\'s');
    frame({});
    keys.bypass = wasBy;
    -- Confirm moved to F: neither Enter confirms
    settings.binds.confirm = F;
    keys.rebuild();
    fired = {};
    frame({ NUMENTER }); frame({});
    eq(#fired, 0, 'Confirm on F: num Enter no longer');
    settings.binds.confirm = nil;
    -- a bind of yours on num Enter wins
    settings.binds.hb1_12 = NUMENTER;
    keys.rebuild();
    fired = {};
    frame({ NUMENTER });
    eq(fired[1], 'hb1_12', 'your num Enter bind');
    eq(#fired, 1, 'only it');
    frame({});
    settings.binds.hb1_12 = nil;
    -- Use Confirm keybind off: num Enter the game's when not taken
    keys.ownActive = function () return false; end
    keys.enterTarget = function () return false; end
    keys.rebuild();
    only(frame({ NUMENTER }), { NUMENTER }, 'Confirm off: the game\'s');
    frame({});
    keys.onAction, keys.ownActive, keys.enterTarget = was, own, wasTarget;
    keys.rebuild();
end);

test('Tab filters: Tab and Shift+Tab, Ctrl+Tab and Ctrl+Shift+Tab; Shift as the modifier moves "back" to Ctrl+Tab', function ()
    keys.usePreset('game');
    local fired = {};
    local was, own = keys.onAction, keys.ownActive;
    keys.onAction = function (id, shift) fired[#fired + 1] = id .. (shift and '+shift' or ''); end
    keys.ownActive = function (id) return id == 'cycle'; end
    keys.physical = function () return nil; end
    keys.rebuild();
    local function press(held) fired = {}; frame(held); frame({}); return table.concat(fired, ' '); end
    eq(keys.tabMod(), 'ctrl', 'Ctrl to start');
    eq(press({ TAB }), 'cycle', 'Tab');
    eq(press({ LSHIFT, TAB }), 'cycle+shift', 'Shift+Tab: back');
    eq(press({ LCTRL, TAB }), 'cycle_b', 'Ctrl+Tab: the second filter');
    eq(press({ LCTRL, LSHIFT, TAB }), 'cycle_b_back', 'Ctrl+Shift+Tab: back through it');
    only(frame({ LCTRL, TAB }), { LCTRL }, 'the game sees no Tab with Ctrl'); frame({});
    -- Shift as the modifier
    keys.setTabMod('shift');
    eq(keys.tabMod(), 'shift');
    eq(press({ TAB }), 'cycle', 'Tab');
    eq(press({ LSHIFT, TAB }), 'cycle_b', 'Shift+Tab: the second filter');
    eq(press({ LCTRL, TAB }), 'cycle_back', 'Ctrl+Tab: back through the first');
    eq(press({ LCTRL, LSHIFT, TAB }), 'cycle_b_back', 'Ctrl+Shift+Tab: back through the second');
    -- Alt
    keys.setTabMod('alt');
    eq(keys.tabMod(), 'alt');
    eq(keys.keyFor('cycle_back'), 0, 'back: Shift+Tab again');
    eq(press({ LSHIFT, TAB }), 'cycle+shift', 'Shift+Tab: back');
    -- a control you'd put on Ctrl+Tab gives it up
    settings.binds.win_map = 0x200 + TAB;
    keys.setTabMod('ctrl');
    eq(keys.keyFor('win_map'), 0, 'the Map gave up Ctrl+Tab');
    eq(keys.keyFor('cycle_b'), 0x200 + TAB, 'Ctrl+Tab');
    keys.onAction, keys.ownActive = was, own;
    keys.usePreset('game');
end);

test('Tab pinned through the keys as they are: Tab, Shift+Tab, Ctrl+Tab, Ctrl+Shift+Tab, with Secondary keys set', function ()
    keys.usePreset('game');
    settings.binds, settings.binds2 = {}, nil;
    local fired = {};
    local was, own = keys.onAction, keys.ownActive;
    keys.onAction = function (id, shift) fired[#fired + 1] = id .. (shift and '+shift' or ''); end
    keys.ownActive = function (id) return id == 'cycle'; end   -- (Switch target on: settings ui.tab_target)
    keys.physical = function () return nil; end
    keys.setTabMod('ctrl');
    keys.rebuild();
    local function press(held) fired = {}; frame(held); frame({}); return table.concat(fired, ' '); end
    local GRAVE, BSL, SEMI = 0x29, 0x2B, 0x27;
    keys.assign('cycle', GRAVE, 2);     -- Switch target's Secondary key
    keys.assign('win_map', BSL, 2);     -- another control's Secondary, a key of its own
    eq(keys.keyFor('cycle', 2), GRAVE, 'the Secondary kept');
    eq(press({ TAB }), 'cycle', 'Tab: Switch target');
    eq(press({ GRAVE }), 'cycle', 'its Secondary key too');
    eq(press({ LSHIFT, TAB }), 'cycle+shift', 'Shift+Tab: back');
    eq(press({ LCTRL, TAB }), 'cycle_b', 'Ctrl+Tab: the second filter');
    eq(press({ LCTRL, LSHIFT, TAB }), 'cycle_b_back', 'Ctrl+Shift+Tab: back through it');
    only(frame({ TAB }), {}, "the game's own Tab never runs"); frame({});
    eq(press({ BSL }), 'win_map', "the other control's Secondary");
    -- a Secondary for the second filter: both its keys work
    keys.assign('cycle_b', SEMI, 2);
    eq(press({ SEMI }), 'cycle_b', "the second filter's Secondary");
    eq(press({ LCTRL, TAB }), 'cycle_b', 'Ctrl+Tab still');
    eq(press({ TAB }), 'cycle', 'Tab still');
    settings.binds, settings.binds2 = {}, nil;
    keys.onAction, keys.ownActive = was, own;
    keys.usePreset('game');
end);

test("Ctrl+Tab never reaches ImGui's window switcher: kept and its queue cleared; Tab, Shift+Tab and typing left alone", function ()
    keys.usePreset('game');
    local cleared = 0;
    local io = { WantTextInput = false, KeyCtrl = false };
    function io:ClearEventsQueue() cleared = cleared + 1; end
    local was = keys.imguiIO;
    keys.imguiIO = function () return io; end
    frame({ LCTRL });
    eq(keys.keepTabFromImGui(TAB, true), true, 'Ctrl+Tab: kept');
    eq(cleared, 1, "ImGui's queue cleared");
    frame({ LCTRL, LSHIFT });
    eq(keys.keepTabFromImGui(TAB, true), true, 'Ctrl+Shift+Tab: kept');
    eq(keys.keepTabFromImGui(TAB, false), false, 'its release: nothing to do');
    frame({});
    eq(keys.keepTabFromImGui(TAB, true), false, "Tab alone: ImGui's and the game's as before");
    io.KeyCtrl = true;
    eq(keys.keepTabFromImGui(TAB, true), true, 'Ctrl as ImGui reads it (the key state not polled yet)');
    io.KeyCtrl = false;
    frame({ LSHIFT });
    eq(keys.keepTabFromImGui(TAB, true), false, 'Shift+Tab: not the switcher');
    frame({ LCTRL });
    eq(keys.keepTabFromImGui(0x10, true), false, 'Ctrl+Q: not Tab');
    io.WantTextInput = true;
    eq(keys.keepTabFromImGui(TAB, true), false, 'typing in a text box: left to it');
    io.WantTextInput = false;
    settings.enabled = false;
    eq(keys.keepTabFromImGui(TAB, true), false, "XIHQ's keys off: left alone");
    settings.enabled = true;
    eq(cleared, 3, 'cleared once a kept press');
    -- the setting off: ImGui keeps its Ctrl+Tab, as before
    frame({ LCTRL });
    settings.block_imgui_tab = false;
    eq(keys.keepTabFromImGui(TAB, true), false, "block off: ImGui's switcher as before");
    eq(cleared, 3, 'nothing cleared');
    settings.block_imgui_tab = nil;
    eq(keys.keepTabFromImGui(TAB, true), true, 'unset: on');
    settings.block_imgui_tab = true;
    frame({});
    keys.deaf = nil;
    keys.imguiIO = was;
end);

test("Ctrl+Tab: ImGui's keyboard off until Ctrl is up and two of its frames have gone by; then back, its keys cleared", function ()
    keys.usePreset('game');
    local io = { WantTextInput = false, KeyCtrl = false, ConfigFlags = 0x1 };   -- (NavEnableKeyboard on: kept)
    local cleared = 0;
    function io:ClearEventsQueue() end
    function io:ClearInputKeys() cleared = cleared + 1; end
    local wasIO, wasF, wasNow = keys.imguiIO, keys.imguiFrame, keys.now;
    local fr, t = 100, 0;
    keys.imguiIO = function () return io; end
    keys.imguiFrame = function () return fr; end
    keys.now = function () return t; end
    keys.deaf = nil;
    frame({ LCTRL });
    eq(keys.keepTabFromImGui(TAB, true), true, 'kept');
    eq(io.ConfigFlags, 0x1 + keys.NO_KEYBOARD, "ImGui's keyboard off (NewFrame drops the Tab Ashita queues after us)");
    fr = 103; keys.imguiTick();
    eq(io.ConfigFlags, 0x1 + keys.NO_KEYBOARD, 'Ctrl still held: still off');
    eq(keys.keepTabFromImGui(TAB, true), true, 'Tab again (or its repeat) with Ctrl held');
    frame({});
    keys.imguiTick();
    eq(io.ConfigFlags, 0x1 + keys.NO_KEYBOARD, 'Ctrl up, but the last press not through two frames yet');
    fr = 105; keys.imguiTick();
    eq(io.ConfigFlags, 0x1, 'back, the other flags as they were');
    eq(cleared, 1, "its keys cleared (it missed Ctrl's release)");
    eq(keys.deaf, nil);
    keys.imguiTick();
    eq(cleared, 1, 'once');
    -- already NoKeyboard (someone else's): left on
    io.ConfigFlags = keys.NO_KEYBOARD;
    frame({ LCTRL });
    keys.keepTabFromImGui(TAB, true);
    frame({}); fr = 200; keys.imguiTick();
    eq(io.ConfigFlags, keys.NO_KEYBOARD, "someone else's NoKeyboard left as it was");
    -- the setting turned off while off: back at once
    io.ConfigFlags = 0;
    frame({ LCTRL });
    keys.keepTabFromImGui(TAB, true);
    settings.block_imgui_tab = false;
    keys.imguiTick();
    eq(io.ConfigFlags, 0, 'setting off: back');
    settings.block_imgui_tab = true;
    -- Ctrl held for ever (or no frames): back after DEAF_MAX
    keys.keepTabFromImGui(TAB, true);
    t = keys.DEAF_MAX + 1; keys.imguiTick();
    eq(io.ConfigFlags, 0, 'back after a while regardless');
    -- unloading
    t = 0; keys.keepTabFromImGui(TAB, true);
    keys.imguiBack();
    eq(io.ConfigFlags, 0, 'unload: back');
    frame({});
    keys.deaf = nil;
    keys.imguiIO, keys.imguiFrame, keys.now = wasIO, wasF, wasNow;
end);

test("the game's Ctrl/Alt menu shortcuts (Items, Equipment, Abilities, Weapon Skills) open XIHQ's windows, never its", function ()
    keys.usePreset('game');
    local dik = require('modules.keys.dik');
    local I, J, LALT = 0x17, 0x24, 0x38;
    local fired = {};
    local was, wasOn, wasTyping = keys.onAction, keys.windowsOn, keys.typing;
    keys.onAction = function (id) fired[#fired + 1] = id; end
    frame({});
    -- XIHQ's windows off (or classic): the game's own shortcuts, as they are
    only(frame({ LCTRL, I }), { LCTRL, I }, 'windows off: Ctrl+I the game\'s');
    frame({});
    eq(#fired, 0, 'nothing of XIHQ\'s');
    keys.windowsOn = function () return true; end
    -- Ctrl+I: Inventory, once a press; the game sees Ctrl alone
    only(frame({ LCTRL, I }), { LCTRL }, 'Ctrl+I kept from the game');
    only(frame({ LCTRL, I }), { LCTRL }, 'held');
    eq(#fired, 1, 'once a press');
    eq(fired[1], 'win_inventory', 'Ctrl+I: Inventory');
    frame({ LCTRL }); frame({ LCTRL, I });
    eq(#fired, 2, 'pressed again');
    frame({});
    only(frame({ LALT, I }), { LALT }, 'Alt+I kept');
    eq(fired[3], 'win_inventory', 'Alt+I: Inventory');
    frame({});
    only(frame({ LALT, E }), { LALT }, 'Alt+E kept');
    eq(fired[4], 'win_character', 'Equipment: Character');
    frame({});
    only(frame({ LCTRL, J }), { LCTRL }, 'Ctrl+J kept');
    eq(fired[5], 'win_actions', 'Abilities: Actions');
    frame({});
    only(frame({ LCTRL, W }), { LCTRL }, 'Ctrl+W kept');
    eq(fired[6], 'win_actions', 'Weapon Skills: Actions');
    frame({});
    -- alongside one of XIHQ's own Ctrl binds (bar 3): both XIHQ's, neither the game's
    fired = {};
    only(frame({ LCTRL, 0x02, I }), { LCTRL }, 'Ctrl+1+I');
    eq(#fired, 2, 'the slot and the Inventory');
    frame({});
    -- buffered presses and window messages of the key, with Ctrl held, are kept too
    frame({ LCTRL });
    local e = { key = I, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, true, 'key_data: Ctrl+I');
    local m = { lparam = 0x17 * 0x10000 + 1, blocked = false };
    keys.windowKey(m);
    eq(m.blocked, true, 'WM_KEYDOWN: Ctrl+I');
    frame({});
    e = { key = I, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, true, 'plain I is XIHQ\'s Inventory key: kept as before');
    e = { key = W, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, false, 'plain W: forward, the game\'s');
    -- a game menu or an event has the keys: still kept from the game, nothing of XIHQ's opens
    fired = {};
    keys.bypass = function () return true; end
    only(frame({ LCTRL, I }), { LCTRL }, 'a menu open: Ctrl+I kept');
    eq(#fired, 0, 'nothing opens over a game menu');
    frame({ LCTRL });
    e = { key = E, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, true, 'a menu open: Ctrl+E buffered press kept');
    only(frame({ I }), { I }, 'a menu open: plain I the game\'s (camera up)');
    keys.bypass = function () return false; end
    frame({});
    -- the game's chat line typed in: its own
    keys.typing = function () return true; end
    only(frame({ LCTRL, I }), { LCTRL, I }, 'typing: the line\'s');
    frame({});
    keys.typing = wasTyping;
    -- a bind of yours on Ctrl+I is yours
    fired = {};
    settings.binds.win_journal = dik.CTRL + I;
    keys.rebuild();
    only(frame({ LCTRL, I }), { LCTRL }, 'your Ctrl+I');
    eq(fired[1], 'win_journal', 'your bind, not the Inventory');
    eq(#fired, 1, 'once');
    frame({});
    settings.binds.win_journal = nil;
    keys.rebuild();
    -- XIHQ's keys off: still kept while its windows are on
    fired = {};
    settings.enabled = false;
    only(frame({ LCTRL, I }), { LCTRL }, 'keys off, windows on: kept');
    eq(#fired, 0, 'keys off: nothing opens');
    settings.enabled = true;
    frame({});
    keys.onAction, keys.windowsOn = was, wasOn;
end);

test("the macro palettes don't take XIHQ's keys (its Ctrl binds work while Ctrl's palette has the focus)", function ()
    _G.ashita = _G.ashita or {};
    _G.ashita.memory = _G.ashita.memory or { find = function () return 0; end };
    local gs = require('lib.gamestate');
    for _, n in ipairs({ 'mcr1long', 'mcr2long', 'mcr1pall', 'mcr2pall' }) do
        eq(gs.keysTaken(n, false), nil, n);
    end
    eq(gs.keysTaken('myroom', false), 'menu "myroom"', 'other menus still take them');
    eq(gs.keysTaken('mcr1long', true), 'its chat line', 'the chat line still does');
    -- the tester's setup: I back on Camera up, Inventory on Ctrl+I; Ctrl held long enough for its palette
    local dik = require('modules.keys.dik');
    local I = 0x17;
    keys.usePreset('game');
    settings.binds.cam_up, settings.binds.win_inventory = I, dik.CTRL + I;
    keys.rebuild();
    local fired = {};
    local was, wasBy, wasOn = keys.onAction, keys.bypass, keys.windowsOn;
    keys.onAction = function (id) fired[#fired + 1] = id; end
    keys.windowsOn = function () return true; end
    local focus = '';
    keys.bypass = function () return gs.keysTaken(focus, false) ~= nil; end
    frame({});
    frame({ LCTRL });
    focus = 'mcr1long';   -- the palette came up
    only(frame({ LCTRL }), { LCTRL }, 'Ctrl held, its palette up');
    local e = { key = I, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, true, 'the Ctrl+I press kept from the game');
    only(frame({ LCTRL, I }), { LCTRL }, 'Ctrl+I: the game sees Ctrl alone');
    eq(fired[1], 'win_inventory', "XIHQ's Inventory");
    eq(#fired, 1, 'once');
    focus = '';
    frame({});
    only(frame({ I }), { I }, 'plain I: Camera up (the game\'s own I)');
    frame({});
    -- unbound, the same: the game's own Ctrl+I shortcut opens XIHQ's Inventory over its palette
    settings.binds.win_inventory = 0;
    keys.rebuild();
    fired = {};
    frame({ LCTRL }); focus = 'mcr1long';
    only(frame({ LCTRL, I }), { LCTRL }, 'unbound Ctrl+I kept');
    eq(fired[1], 'win_inventory', 'unbound: XIHQ\'s Inventory');
    focus = '';
    frame({});
    -- Alt's palette (mcr2long) the same: unbound Alt+I, Alt+E, and a bind of yours on Alt+key, all once it is up
    local LALT, Z = 0x38, 0x2C;
    fired = {};
    frame({ LALT }); focus = 'mcr2long';
    only(frame({ LALT }), { LALT }, 'Alt held, its palette up');
    e = { key = I, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, true, 'the Alt+I press kept from the game');
    only(frame({ LALT, I }), { LALT }, 'unbound Alt+I kept');
    eq(fired[1], 'win_inventory', 'Alt+I: XIHQ\'s Inventory');
    frame({ LALT });
    only(frame({ LALT, E }), { LALT }, 'Alt+E kept');
    eq(fired[2], 'win_character', 'Alt+E: Character');
    frame({ LALT });
    settings.binds.win_inventory, settings.binds.win_journal = dik.ALT + I, dik.ALT + Z;
    keys.rebuild();
    only(frame({ LALT, I }), { LALT }, 'your Alt+I');
    eq(fired[3], 'win_inventory', 'your Alt+I: Inventory');
    frame({ LALT });
    only(frame({ LALT, Z }), { LALT }, 'your Alt+Z kept from the game');
    eq(fired[4], 'win_journal', 'your Alt+Z works over the palette');
    eq(#fired, 4, 'each once');
    focus = '';
    frame({});
    settings.binds.win_journal = nil;
    settings.binds.cam_up, settings.binds.win_inventory = nil, nil;
    keys.rebuild();
    keys.onAction, keys.bypass, keys.windowsOn = was, wasBy, wasOn;
end);


-- The game's own key assignment (USER\<id>\cnf.dat): two tables of 32 keys, plain at 0xF8, Ctrl/Alt at 0x178.
local DEFAULT_PLAIN = { 0x11, 0x1F, 0x1E, 0x20, 0x17, 0x25, 0x24, 0x26, 0, 0, 0, 0, 0x34, 0x33, 0, 0, 0, 0,
    0x15, 0x31, 0x2F, 0x13, 0x23, 0x21, 0x0C, 0x2C, 0x1B, 0x1A, 0x12, 0x10, 0, 0 };
local DEFAULT_MOD = { 0x1E, 0x17, 0x32, 0x24, 0x11, 0x30, 0x15, 0x31, 0x0C, 0x21, 0x1B, 0x1A, 0x2C, 0x34, 0x33, 0, 0,
    0x12, 0x2F, 0x23, 0x2E, 0x1F, 0x19, 0x14, 0x26, 0x13, 0x16, 0x2D, 0x10, 0, 0, 0 };
local function cnf(plain, mod)
    local out = { ('\0'):rep(0xF8) };
    local function dw(k) return string.char(k % 256, math.floor(k / 256) % 256, 0, 0); end
    for _, k in ipairs(plain) do out[#out + 1] = dw(k); end
    for _, k in ipairs(mod) do out[#out + 1] = dw(k); end
    out[#out + 1] = ('\0'):rep(744 - 0x1F8);
    return table.concat(out);
end
local function copy(t) local c = {}; for i, v in ipairs(t) do c[i] = v; end return c; end

test("the game's key assignment file: its defaults are XIHQ's native keys; bad files are refused", function ()
    local gk = require('modules.keys.gamekeys');
    local t = assert(gk.parse(cnf(DEFAULT_PLAIN, DEFAULT_MOD)));
    local lay = gk.layout(t);
    for id, k in pairs(lay.native) do
        local a = keys.byId[id];
        eq(a ~= nil, true, id .. ' is a control');
        eq(a.native[1], k, id .. ': the game\'s default is XIHQ\'s native key');
    end
    eq(lay.windows[0x0C], 'menuwind', '- : the main menu');
    eq(lay.windows[0x21], 'logwindo', 'F: the log window');
    eq(lay.shortcuts[0x17], 'win_inventory', 'Ctrl+I: Items');
    eq(lay.shortcuts[0x12], 'win_character', 'Ctrl+E: Equipment');
    eq(lay.shortcuts[0x24], 'win_actions', 'Ctrl+J: Abilities');
    eq(lay.shortcuts[0x11], 'win_actions', 'Ctrl+W: Weapon Skills');
    eq(gk.parse(nil), nil, 'no file');
    eq(gk.parse(('\0'):rep(100)), nil, 'too short');
    eq(gk.parse(cnf({ 0 }, {})), nil, 'no forward key: not a table');
    local bad = copy(DEFAULT_PLAIN); bad[3] = 0x1234;
    eq(gk.parse(cnf(bad, DEFAULT_MOD)), nil, 'a slot that is not a key');
end);

test("issue 2: the game's main menu moved to R (walk to -) and its log window on F never open with XIHQ's windows on", function ()
    local gk = require('modules.keys.gamekeys');
    local R, MINUS, U, NUMMINUS, O, I = 0x13, 0x0C, 0x16, 0x4A, 0x18, 0x17;
    local plain = copy(DEFAULT_PLAIN);
    plain[22], plain[25] = MINUS, R;   -- walk (slot 21) on -, main menu (slot 24) on R
    local mod = copy(DEFAULT_MOD);
    mod[2] = O;                        -- Items on Ctrl+O
    local lay = gk.layout(assert(gk.parse(cnf(plain, mod))));
    local fired = {};
    local was = { keys.onAction, keys.windowsOn, keys.typing, keys.ownActive, keys.chatOn, keys.gameMenu, keys.gameKeys,
        keys.bypass };
    local menu = '';
    keys.onAction = function (id) fired[#fired + 1] = id; end
    keys.windowsOn = function () return true; end
    keys.typing = function () return false; end
    keys.bypass = function () return false; end
    keys.ownActive = function (id) return id == 'menu'; end   -- XIHQ's windows on: '-'s control is XIHQ's menu
    keys.chatOn = function () return true; end
    keys.gameMenu = function () return menu; end
    keys.gameKeys = function () return lay; end
    keys.usePreset('game');
    keys.rebuild();
    frame({});
    -- R: the game's main menu now; XIHQ's System menu, its default on the game's key, opens; the game sees nothing
    eq(keys.keyFor('menu'), R, 'System menu on the game\'s main menu key');
    only(frame({ R }), {}, 'R kept from the game');
    eq(fired[1], 'menu', 'R: XIHQ\'s System menu');
    frame({});
    local e = { key = R, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, true, 'R: its buffered press kept');
    local m = { lparam = R * 0x10000 + 1, blocked = false };
    keys.windowKey(m);
    eq(m.blocked, true, 'R: its WM_KEYDOWN kept');
    -- -: walk now, the game's
    eq(keys.keyFor('walk'), MINUS, 'walk on the game\'s walk key');
    only(frame({ MINUS }), { MINUS }, '- walks');
    frame({});
    -- F: the log window, kept while XIHQ's chat is the log
    only(frame({ F }), {}, 'F kept from the game');
    e = { key = F, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, true, 'F: its buffered press kept');
    m = { lparam = F * 0x10000 + 1, blocked = false };
    keys.windowKey(m);
    eq(m.blocked, true, 'F: its WM_KEYDOWN kept');
    keys.chatOn = function () return false; end
    only(frame({ F }), { F }, 'the game\'s chat in use: F is its log');
    frame({});
    keys.chatOn = function () return true; end
    keys.typing = function () return true; end
    only(frame({ F }), { F }, 'typing in the game\'s line: F typed');
    frame({});
    keys.typing = function () return false; end
    keys.windowsOn = function () return false; end
    keys.ownActive = function () return false; end
    keys.rebuild();   -- (whose a control is: at a rebuild)
    only(frame({ R }), { R }, 'XIHQ\'s windows off: R the game\'s main menu');
    only(frame({ F }), { F }, 'and F its log');
    frame({});
    keys.windowsOn = function () return true; end
    keys.ownActive = function (id) return id == 'menu'; end
    keys.rebuild();
    -- the Ctrl shortcuts, from the second table: Items on Ctrl+O
    fired = {};
    only(frame({ LCTRL, O }), { LCTRL }, 'Ctrl+O (the game\'s Items) kept');
    eq(fired[1], 'win_inventory', 'Ctrl+O: XIHQ\'s Inventory');
    frame({});
    only(frame({ LCTRL, I }), { LCTRL, I }, 'Ctrl+I is nothing of the game\'s menus now: its own');
    frame({});
    -- the file not read (not logged in, no file): the game's defaults
    keys.gameKeys = function () return nil, 'no file'; end
    keys.rebuild();
    eq(keys.keyFor('menu'), MINUS, 'defaults: - for the menu');
    only(frame({ F }), {}, 'defaults: F kept');
    frame({});
    -- backstop: a key the game opened its main menu on (U here, the file not saying so) is kept from then on
    fired = {};
    e = { key = U, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, false, 'U: not known yet');
    frame({ U });
    menu = 'menuwind';
    only(frame({ U }), { ESC }, 'the main menu opened on U: Esc closes it, U kept at once');
    menu = '';
    frame({});
    only(frame({ U }), {}, 'U kept from now on');
    e = { key = U, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, true, 'U: its press kept');
    keys.rebuild();
    only(frame({ U }), {}, 'still after a rebuild');
    frame({});
    -- the number pad: its - is the System menu's as - is; its digits move and turn the camera, its Enter is Enter
    keys.rebuild();
    fired = {};
    only(frame({ NUMMINUS }), {}, 'num - kept from the game');
    eq(fired[1], 'menu', 'num -: XIHQ\'s System menu');
    frame({});
    e = { key = NUMMINUS, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, true, 'num -: its buffered press kept');
    keys.ownActive = function () return false; end
    keys.rebuild();
    only(frame({ NUMMINUS }), { MINUS }, 'the System menu not XIHQ\'s: num - is the game\'s main menu, by its key');
    frame({});
    keys.ownActive = function (id) return id == 'menu'; end
    keys.rebuild();
    for _, k in ipairs({ 0x48, 0x4B, 0x4D, 0x50, 0x9C }) do
        only(frame({ k }), { k }, ('num key 0x%X: the game\'s'):format(k));
        frame({});
    end
    -- the backstop: a digit (moving) is never put on the menu; another pad key is
    e = { key = 0x48, down = true, blocked = false };
    keys.key_data(e);
    frame({ 0x48 });
    menu = 'menuwind';
    only(frame({ 0x48 }), { 0x48 }, 'num 8 still moves');
    eq(keys.MENU_KEYS[0x48], nil, 'num 8 not learned');
    menu = '';
    frame({});
    e = { key = 0x4E, down = true, blocked = false };
    keys.key_data(e);
    frame({ 0x4E });
    menu = 'menuwind';
    only(frame({ 0x4E }), { ESC }, 'num + opened the main menu: closed, kept');
    eq(keys.MENU_KEYS[0x4E], 'menuwind', 'num + learned');
    menu = '';
    frame({});
    -- a menu that opens long after a press is not put on that key
    e = { key = 0x30, down = true, blocked = false };
    keys.key_data(e);
    local clock = keys.now;
    local t0 = clock();
    keys.now = function () return t0 + 5; end
    menu = 'menuwind';
    frame({});
    eq(keys.MENU_KEYS[0x30], nil, 'B: not the menu\'s');
    menu = '';
    keys.now = clock;
    frame({});
    keys.learned = {};
    keys.onAction, keys.windowsOn, keys.typing, keys.ownActive, keys.chatOn, keys.gameMenu, keys.gameKeys, keys.bypass =
        was[1], was[2], was[3], was[4], was[5], was[6], was[7], was[8];
    keys.rebuild();
end);


test('Hide XIHQ (screenshots): Ctrl+Z, XIHQ\'s own; the game never sees it', function ()
    keys.usePreset('game');
    local dik = require('modules.keys.dik');
    local Z = 0x2C;
    eq(keys.keyFor('ui_hide'), dik.CTRL + Z, 'Ctrl+Z');
    eq(dik.name(keys.keyFor('ui_hide')), 'Ctrl+Z', 'named');
    eq(keys.byId.ui_hide.group, 'Menus', 'with the other XIHQ keys');
    local fired, was = 0, keys.onAction;
    keys.onAction = function (id) if id == 'ui_hide' then fired = fired + 1; end end
    only(frame({ LCTRL, Z }), { LCTRL }, 'Z kept from the game (its own Ctrl+Z shortcut)');
    eq(fired, 1, 'pressed');
    frame({ LCTRL, Z });
    eq(fired, 1, 'once a press');
    frame({});
    only(frame({ Z }), { Z }, 'Z alone is the game\'s');
    eq(fired, 1, 'Z alone: not it');
    frame({});
    keys.onAction = was;
end);

test('the game\'s own Ctrl/Alt+Z shortcut (slot 12) never reaches it while XIHQ\'s windows are on, wherever Hide is', function ()
    keys.usePreset('game');
    local dik = require('modules.keys.dik');
    local Z, K, LALT = 0x2C, 0x25, 0x38;
    local fired, was, wasOn, wasTyping = {}, keys.onAction, keys.windowsOn, keys.typing;
    keys.onAction = function (id) fired[#fired + 1] = id; end
    keys.windowsOn = function () return true; end
    settings.binds.ui_hide = dik.CTRL + K;
    keys.rebuild();
    frame({});
    only(frame({ LCTRL, Z }), { LCTRL }, 'Ctrl+Z kept (Hide is on Ctrl+K)');
    frame({});
    only(frame({ LALT, Z }), { LALT }, 'Alt+Z kept');
    frame({});
    eq(#fired, 0, 'nothing of XIHQ\'s fires for it');
    frame({ LCTRL });
    local e = { key = Z, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, true, 'its buffered press kept');
    local m = { lparam = Z * 0x10000 + 1, blocked = false };
    keys.windowKey(m);
    eq(m.blocked, true, 'its key message kept');
    frame({});
    keys.typing = function () return true; end
    only(frame({ LCTRL, Z }), { LCTRL, Z }, 'typing in the game\'s line: its own (undo)');
    frame({});
    keys.typing = wasTyping;
    keys.windowsOn = function () return false; end
    only(frame({ LCTRL, Z }), { LCTRL, Z }, 'XIHQ\'s windows off: the game\'s again');
    frame({});
    settings.binds.ui_hide = nil;
    keys.rebuild();
    keys.onAction, keys.windowsOn = was, wasOn;
end);

test('the game\'s shortcut moved off Z (its key settings): that key kept, Z free', function ()
    local gk = require('modules.keys.gamekeys');
    local lay = gk.layout({ plain = { [0] = 0x11 }, mod = { [12] = 0x22 } });   -- slot 12 on G
    eq(lay.shortcuts[0x22], 'blocked', 'G: kept');
    eq(lay.shortcuts[0x2C], nil, 'Z: not the game\'s');
end);

test("every Ctrl/Alt menu shortcut slot is XIHQ's window or kept: none opens a game menu", function ()
    local gk = require('modules.keys.gamekeys');
    -- per slot, the game's default key and what it does with XIHQ on
    local WANT = {
        [0] = { 0x1E, 'blocked' }, [1] = { 0x17, 'win_inventory' }, [2] = { 0x32, 'win_actions' },
        [3] = { 0x24, 'win_actions' }, [4] = { 0x11, 'win_actions' }, [5] = { 0x30, 'win_actions' },
        [6] = { 0x15, 'game' }, [7] = { 0x31, 'blocked' }, [8] = { 0x0C, 'menu' }, [9] = { 0x21, 'blocked' },
        [10] = { 0x1B, 'blocked' }, [11] = { 0x1A, 'blocked' }, [12] = { 0x2C, 'blocked' }, [13] = { 0x34, 'blocked' },
        [14] = { 0x33, 'blocked' }, [17] = { 0x12, 'win_character' }, [18] = { 0x2F, 'blocked' },
        [19] = { 0x23, 'blocked' }, [20] = { 0x2E, 'blocked' }, [21] = { 0x1F, 'chat_say' },
        [22] = { 0x19, 'chat_party' }, [23] = { 0x14, 'chat_tell' }, [24] = { 0x26, 'chat_ls' },
        [25] = { 0x13, 'chat_reply' }, [26] = { 0x16, 'chat_unity' }, [27] = { 0x2D, 'chat_ls2' },
        [28] = { 0x10, 'chat_assist' },
    };
    local lay = gk.layout(assert(gk.parse(cnf(DEFAULT_PLAIN, DEFAULT_MOD))));
    local n = 0;
    for slot = 0, 31 do
        local w = WANT[slot];
        if w then
            n = n + 1;
            eq(DEFAULT_MOD[slot + 1], w[1], ('slot %d: its default key'):format(slot));
            eq(lay.shortcuts[w[1]], w[2] ~= 'game' and w[2] or nil, ('slot %d (0x%X)'):format(slot, w[1]));
        else
            eq(DEFAULT_MOD[slot + 1], 0, ('slot %d: no default key'):format(slot));
            eq(gk.slotId(slot), 'blocked', ('slot %d: a key put on it is kept'):format(slot));
        end
    end
    eq(n, 27, 'all 27 default shortcuts');
    local def = gk.defaultShortcuts();
    for k, id in pairs(lay.shortcuts) do eq(def[k], id, ('defaults: 0x%X'):format(k)); end
    -- in play: Ctrl and Alt both; nothing but the modifier reaches the game
    local LALT = 0x38;
    local fired = {};
    local was = { keys.onAction, keys.windowsOn, keys.typing, keys.ownActive, keys.chatOn, keys.gameMenu, keys.gameKeys,
        keys.bypass, keys.imguiIO };
    local menu = '';
    keys.onAction = function (id) fired[#fired + 1] = id; end
    keys.windowsOn = function () return true; end
    keys.typing = function () return false; end
    keys.bypass = function () return false; end
    keys.ownActive = function (id) return id == 'menu'; end
    keys.chatOn = function () return true; end
    keys.gameMenu = function () return menu; end
    keys.gameKeys = function () return lay; end
    keys.usePreset('game');
    keys.rebuild();
    frame({});
    for slot, w in pairs(WANT) do
        for _, mod in ipairs({ LCTRL, LALT }) do
            fired = {};
            frame({ mod });
            local name = ('slot %d with %s'):format(slot, mod == LCTRL and 'Ctrl' or 'Alt');
            if w[2] == 'game' then
                only(frame({ mod, w[1] }), { mod, w[1] }, name .. ": the game's (a target)");
            else
                only(frame({ mod, w[1] }), { mod }, name .. ': kept');
            end
            local want = (w[2] ~= 'blocked' and w[2] ~= 'game') and w[2] or nil;
            if slot == 12 and mod == LCTRL then want = 'ui_hide'; end   -- (Ctrl+Z: XIHQ's Hide, a bind of its own)
            eq(fired[1], want, ('slot %d: opens'):format(slot));
            eq(#fired <= 1, true, ('slot %d: once'):format(slot));
            frame({});
        end
    end
    -- the chat channels' with XIHQ's chat off, or a menu of the game's having the keys: the game's own line
    keys.chatOn = function () return false; end
    for slot = 21, 28 do
        fired = {};
        frame({ LCTRL });
        only(frame({ LCTRL, WANT[slot][1] }), { LCTRL, WANT[slot][1] }, ("slot %d, chat off: the game's"):format(slot));
        eq(fired[1], nil, ("slot %d, chat off: nothing of XIHQ's"):format(slot));
        frame({});
    end
    keys.chatOn = function () return true; end
    keys.bypass = function () return true; end
    frame({ LCTRL });
    only(frame({ LCTRL, 0x19 }), { LCTRL, 0x19 }, "a menu has the keys: Ctrl+P the game's");
    frame({});
    keys.bypass = function () return false; end
    local dik = require('modules.keys.dik');
    -- the Chat controls: on Ctrl+ the slot's key (from the file), each its channel; moved to a key of yours, the
    -- game's key no longer opens it (Ctrl or Alt): kept, nothing
    eq(keys.keyFor('chat_party'), dik.CTRL + 0x19, 'Party on Ctrl+P'); eq(keys.byId.chat_party.chat, '/party ');
    eq(keys.byId.chat_reply.chat, 'reply'); eq(keys.keyFor('chat_open'), 0, 'Open chat: none to start');
    eq(keys.byId.chat_say.group, 'Chat');
    settings.binds.chat_party = 0x43;   -- F9
    keys.rebuild();
    for _, mod in ipairs({ LCTRL, LALT }) do
        fired = {};
        frame({ mod });
        only(frame({ mod, 0x19 }), { mod }, 'Party moved: Ctrl/Alt+P kept');
        eq(fired[1], nil, 'Party moved: Ctrl/Alt+P opens nothing');
        frame({});
    end
    fired = {};
    only(frame({ 0x43 }), {}, 'F9 kept from the game');
    eq(fired[1], 'chat_party', 'F9: Party');
    frame({});
    keys.unbind('chat_party');
    eq(settings.binds.chat_party, nil, 'unbind: back to its default');
    eq(keys.keyFor('chat_party'), dik.CTRL + 0x19, 'unbind: Ctrl+P again');
    -- the game's key for Say moved (its settings: Say on Ctrl+K): Say's default follows
    local mod2 = copy(DEFAULT_MOD); mod2[22] = 0x25;
    local lay2 = gk.layout(assert(gk.parse(cnf(DEFAULT_PLAIN, mod2))));
    keys.gameKeys = function () return lay2; end
    keys.rebuild();
    eq(keys.keyFor('chat_say'), dik.CTRL + 0x25, 'Say on Ctrl+K');
    fired = {};
    frame({ LCTRL });
    frame({ LCTRL, 0x25 });
    eq(fired[1], 'chat_say', 'Ctrl+K: Say');
    frame({});
    keys.gameKeys = function () return lay; end
    keys.rebuild();
    -- its buffered press and window message are kept too (Ctrl+-: the game's main menu)
    frame({ LCTRL });
    local e = { key = 0x0C, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, true, 'Ctrl+-: its buffered press kept');
    local m = { lparam = 0x0C * 0x10000 + 1, blocked = false };
    keys.windowKey(m);
    eq(m.blocked, true, 'Ctrl+-: its WM_KEYDOWN kept');
    -- a text box of XIHQ's typed in: Ctrl+C is its copy (the window message goes by)
    keys.imguiIO = function () return { WantTextInput = true }; end
    m = { lparam = 0x2E * 0x10000 + 1, blocked = false };
    keys.windowKey(m);
    eq(m.blocked, false, 'Ctrl+C in a text box: its own');
    keys.imguiIO = was[9];
    frame({});
    -- XIHQ's windows off: the game's shortcuts are its own
    keys.windowsOn = function () return false; end
    only(frame({ LCTRL, 0x32 }), { LCTRL, 0x32 }, 'windows off: Ctrl+M the game\'s');
    frame({});
    keys.windowsOn = function () return true; end
    -- backstop: a Ctrl key the file doesn't name (G) opens the game's Magic: closed, XIHQ's Actions from then on
    local G = 0x22;
    frame({ LCTRL });
    e = { key = G, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, false, 'Ctrl+G: not known yet');
    frame({ LCTRL, G });
    menu = 'magic';
    only(frame({ LCTRL, G }), { LCTRL, ESC }, 'Magic opened on Ctrl+G: Esc closes it, G kept at once');
    eq(keys.learnedMods[G], 'win_actions', 'learned');
    menu = '';
    frame({});
    fired = {};
    frame({ LALT });
    only(frame({ LALT, G }), { LALT }, 'Alt+G kept from now on');
    eq(fired[1], 'win_actions', 'Alt+G: XIHQ\'s Actions');
    frame({});
    keys.rebuild();
    only(frame({ LCTRL, G }), { LCTRL }, 'still after a rebuild');
    frame({});
    -- an unknown menu: kept, nothing opens; never a digit (a macro), nor the macro palette
    local K = 0x27;   -- (;)
    frame({ LCTRL });
    keys.key_data({ key = K, down = true, blocked = false });
    menu = 'friendli';
    frame({ LCTRL, K });
    eq(keys.learnedMods[K], 'blocked', 'Ctrl+;: some other menu: kept');
    menu = '';
    frame({});
    frame({ LCTRL });
    keys.key_data({ key = 0x02, down = true, blocked = false });
    menu = 'magic';
    frame({ LCTRL, 0x02 });
    eq(keys.learnedMods[0x02], nil, 'Ctrl+1: a macro, never learned');
    menu = '';
    frame({});
    local H = 0x2B;   -- (the backslash)
    frame({ LCTRL });
    keys.key_data({ key = H, down = true, blocked = false });
    menu = 'macro';
    frame({ LCTRL, H });
    eq(keys.learnedMods[H], nil, 'the macro palette: not a shortcut');
    menu = '';
    frame({});
    frame({ LCTRL });
    keys.key_data({ key = H, down = true, blocked = false });
    menu = 'inline';
    frame({ LCTRL, H });
    eq(keys.learnedMods[H], nil, 'the chat line: not a menu');
    menu = '';
    frame({});
    keys.learnedMods = {};
    keys.onAction, keys.windowsOn, keys.typing, keys.ownActive, keys.chatOn, keys.gameMenu, keys.gameKeys, keys.bypass,
        keys.imguiIO = was[1], was[2], was[3], was[4], was[5], was[6], was[7], was[8], was[9];
    keys.rebuild();
end);

test('Screenshot: PrintScreen, XIHQ\'s own', function ()
    local dik = require('modules.keys.dik');
    eq(keys.keyFor('screenshot'), 0xB7);
    eq(dik.name(keys.keyFor('screenshot')), 'Print Screen');
    eq(keys.byId.screenshot.group, 'Menus');
    local fired, was = 0, keys.onAction;
    keys.onAction = function (id) if id == 'screenshot' then fired = fired + 1; end end
    keys.usePreset('game');
    frame({});
    only(frame({ 0xB7 }), {}, 'kept from the game');
    eq(fired, 1);
    frame({});
    keys.onAction = was;
end);

return results;
