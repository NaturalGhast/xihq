-- Tests for the mouse buttons as the game sees them: every press it saw gets its release (let go over another
-- window, or the window going to the background), and the click that brings the window back is kept from it.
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
local B = require('modules.camera.buttons');

local WM_MOUSEMOVE, WM_LBUTTONDOWN, WM_LBUTTONUP, WM_RBUTTONDOWN, WM_RBUTTONUP = 0x200, 0x201, 0x202, 0x204, 0x205;
local held, inFront, posted;

local keysHeld, keysUp;
local menu, target, clock, taps;
local function reset()
    B.down, B.eaten, B.front, B.keys, B.owed, B.on = {}, {}, true, {}, {}, true;
    B.known, B.passUp, B.actL = {}, {}, nil;
    B.click, B.closing, B.lastMenu = nil, nil, '';
    held, inFront, posted = {}, true, {};
    keysHeld, keysUp = {}, {};
    B.sys.keyHeld = function (dik) return keysHeld[dik] == true; end;
    B.sys.keyUp = function (dik) keysUp[#keysUp + 1] = dik; end;
    menu, target, clock, taps = '', 0, 100, {};
    B.sys.menu = function () return menu; end;
    B.sys.target = function () return target; end;
    B.sys.now = function () return clock; end;
    B.sys.keyTap = function (dik) taps[#taps + 1] = dik; end;
    B.sys.held = function (vk) return held[vk] == true; end;
    B.sys.front = function () return inFront; end;
    B.sys.post = function (msg, x, y) posted[#posted + 1] = { msg = msg, x = x, y = y }; end;
end

-- One message through XIHQ's mouse event: the activation check first, then whatever blocks it, then seen.
local function send(msg, x, y, block)
    local e = { message = msg, x = x or 100, y = y or 200, blocked = false };
    if not B.activation(e) and block then e.blocked = true; end
    B.seen(e);
    return e;
end

test('a press the game saw and let go over another window gets its release', function ()
    reset();
    held[2] = true;
    send(WM_RBUTTONDOWN, 300, 400);
    B.frame();
    eq(#posted, 0, 'still held: nothing posted');
    held[2] = nil;   -- its release went to another window
    B.frame(); B.frame();
    eq(#posted, 0, 'its release may still be on its way');
    B.frame();
    eq(#posted, 1, 'releases posted');
    eq(posted[1].msg, WM_RBUTTONUP, 'the right release');
    eq(posted[1].x, 300, 'at the press'); eq(posted[1].y, 400, 'at the press');
    B.frame();
    eq(#posted, 1, 'only once');
end);

test('a quick click whose release is still on its way gets no second one', function ()
    reset();
    held[1] = true;
    send(WM_LBUTTONDOWN);
    held[1] = nil;   -- let go; its message not handled yet
    B.frame();
    send(WM_LBUTTONUP);
    B.frame(); B.frame(); B.frame();
    eq(#posted, 0, 'nothing posted');
end);

test('a release the game saw needs nothing more', function ()
    reset();
    held[1] = true;
    send(WM_LBUTTONDOWN);
    held[1] = nil;
    send(WM_LBUTTONUP);
    B.frame();
    eq(#posted, 0, 'nothing posted');
end);

test('a press kept from the game is not the game\'s to release', function ()
    reset();
    held[2] = true;
    send(WM_RBUTTONDOWN, 1, 1, true);
    held[2] = nil;
    B.frame();
    eq(#posted, 0, 'nothing posted');
end);

test('a release whose press was kept from the game is kept from it too (alone, it sticks the game)', function ()
    reset();
    send(WM_LBUTTONDOWN, 1, 1, true);          -- kept from the game (a XIHQ menu, a look)
    local e = send(WM_LBUTTONUP);              -- nothing of XIHQ's kept the release
    eq(e.blocked, true, 'release kept');
    send(WM_LBUTTONDOWN);                      -- the next click is the game's, whole
    e = send(WM_LBUTTONUP);
    eq(e.blocked, false, 'a whole click passes');
end);

test('a release before any press was seen (held as XIHQ started) goes to the game', function ()
    reset();
    local e = send(WM_RBUTTONUP);
    eq(e.blocked, false, 'passes');
end);

test('a release let go over the window after a press elsewhere is kept from the game', function ()
    reset();
    send(WM_RBUTTONDOWN); send(WM_RBUTTONUP);  -- presses of it seen
    local e = send(WM_RBUTTONUP);              -- pressed over another window, let go over this one
    eq(e.blocked, true, 'kept');
end);

test('the release XIHQ gives on focus loss reaches the game; the real one after does not', function ()
    reset();
    held[1] = true;
    send(WM_LBUTTONDOWN, 50, 60);
    inFront = false; B.frame();
    eq(#posted, 1, 'posted');
    local e = send(WM_LBUTTONUP, 50, 60);      -- the posted one, back through the mouse event
    eq(e.blocked, false, 'the posted release passes');
    held[1] = nil;
    e = send(WM_LBUTTONUP);                    -- the real one, let go over the window
    eq(e.blocked, true, 'a second release kept');
end);

test('classic mode: releases still given on focus loss, never a release alone, nothing eaten', function ()
    reset();
    B.on = false;
    held[2] = true;
    send(WM_RBUTTONDOWN, 5, 6);
    inFront = false; B.frame();
    eq(#posted, 1, 'released on focus loss');
    send(WM_RBUTTONUP, 5, 6);                  -- the posted one
    held[2] = nil;
    eq(send(WM_RBUTTONUP).blocked, true, 'a release alone kept');
    inFront = true;
    local e = send(WM_LBUTTONDOWN);            -- coming back with a click: the game's, in classic
    eq(e.blocked, false, 'not eaten');
    B.on = true;
end);

test('the window going to the background gives the game its releases at once', function ()
    reset();
    held[1] = true;
    send(WM_LBUTTONDOWN, 50, 60);
    inFront = false;   -- clicked into another app, button still down
    B.frame();
    eq(#posted, 1, 'released while still held');
    eq(posted[1].msg, WM_LBUTTONUP, 'the left release');
end);

test('a move over the window in the background counts as it going there', function ()
    reset();
    held[2] = true;
    send(WM_RBUTTONDOWN);
    inFront = false;
    send(WM_MOUSEMOVE);
    eq(#posted, 1, 'released on the move');
    eq(B.front, false, 'in the background');
end);

-- the window back by a left click: in the background, then that click's press
local function tick(n) for _ = 1, n do B.frame(); end end
local function comeBackWith(x, y, block)
    inFront = false; B.frame(); send(WM_MOUSEMOVE);
    inFront = true; held[1] = true;
    return send(WM_LBUTTONDOWN, x, y, block);
end

test('the click that brought the window back, given to the game later (XIHQ held it back): nothing more', function ()
    reset();
    comeBackWith(300, 400, true);               -- held back until it is clear it is no drag
    held[1] = nil; send(WM_LBUTTONUP, 300, 400, true);
    send(WM_LBUTTONDOWN, 300, 400); send(WM_LBUTTONUP, 300, 400);   -- the click the camera posts
    tick(10);
    eq(#posted, 0, 'nothing posted');
end);

test('/xihq unstick: owed releases, and a whole click at the corner', function ()
    reset();
    held[2] = true; send(WM_RBUTTONDOWN, 5, 5);
    B.unstick();
    eq(#posted, 3, 'the release and a click');
    eq(posted[1].msg, WM_RBUTTONUP, 'owed release first');
    eq(posted[2].msg, WM_LBUTTONDOWN, 'press'); eq(posted[3].msg, WM_LBUTTONUP, 'release');
end);

test('the click that brought the window back, targeted, then a whole click reaches the game: nothing more', function ()
    reset();
    target = 42;
    comeBackWith(300, 400, true);
    held[1] = nil; send(WM_LBUTTONUP, 300, 400, true);
    tick(10);
    held[1] = true; send(WM_LBUTTONDOWN, 50, 60); held[1] = nil; send(WM_LBUTTONUP, 50, 60);   -- one the game got
    target = 0;
    tick(10);
    eq(#posted, 0, 'that click did it');
end);

test('/xihq unstick with something targeted: the releases now, the click once nothing is targeted', function ()
    reset();
    target = 42;
    held[2] = true; send(WM_RBUTTONDOWN, 5, 5); held[2] = nil;
    eq(B.unstick(), 'the target', 'says what it waits for');
    eq(#posted, 1, 'only the owed release');
    eq(posted[1].msg, WM_RBUTTONUP);
    tick(20);
    eq(#posted, 1, 'no click while targeted');
    target = 0;
    B.frame();
    eq(#posted, 3, 'the click once nothing is targeted');
    eq(posted[2].msg, WM_LBUTTONDOWN); eq(posted[2].x, 1);
end);

test('the window back in front by keyboard: the next click is the game\'s', function ()
    reset();
    inFront = false;
    B.frame();
    inFront = true;
    B.frame();
    eq(send(WM_RBUTTONDOWN).blocked, false, 'not eaten');
end);

test('a wrong reading (never in front) never eats clicks', function ()
    reset();
    inFront = false;
    B.frame();
    held[1] = true;
    eq(send(WM_LBUTTONDOWN).blocked, false, 'press goes through');
    held[1] = nil;
    eq(send(WM_LBUTTONUP).blocked, false, 'release goes through');
    held[2] = true;
    send(WM_RBUTTONDOWN);
    B.frame();
    eq(#posted, 0, 'a held press is left alone');
end);

test('a front check that fails counts as in front', function ()
    reset();
    B.sys.front = function () error('no window'); end;
    B.frame();
    eq(B.front, true, 'in front');
    eq(send(WM_LBUTTONDOWN).blocked, false, 'press goes through');
end);

test('coming back with a right click: its release is kept from the game too', function ()
    reset();
    inFront = false;
    send(WM_MOUSEMOVE);
    inFront = true;
    held[2] = true;
    eq(send(WM_RBUTTONDOWN).blocked, true, 'press blocked');
    held[2] = nil;
    eq(send(WM_RBUTTONUP).blocked, true, 'release blocked');
end);

test('an activation press let go over another window stops being eaten', function ()
    reset();
    inFront = false;
    send(WM_MOUSEMOVE);
    inFront = true;
    held[2] = true;
    send(WM_RBUTTONDOWN);
    held[2] = nil;   -- its release never came here
    B.frame();
    eq(send(WM_MOUSEMOVE).blocked, false, 'moves go through');
    eq(send(WM_RBUTTONUP).blocked, true, 'a later release alone is kept (its press never was the game\'s)');
end);

-- ---------------------------------------------------------------- keys
local DIK_LALT, DIK_TAB, DIK_W, DIK_RALT = 0x38, 0x0F, 0x11, 0xB8;
local function key(dik, down, block)
    local e = { key = dik, down = down, blocked = block or false };
    B.keyData(e);
end

test('Alt-Tab: the game gets the Alt release when the window comes back', function ()
    reset();
    keysHeld[DIK_LALT] = true;
    key(DIK_LALT, true);           -- the game sees Alt go down
    inFront = false;               -- Tab switched away; Alt let go over the other window
    keysHeld[DIK_LALT] = nil;
    B.frame();
    eq(#keysUp, 0, 'nothing sent to another window');
    inFront = true;
    B.frame();
    eq(#keysUp, 0, 'not at once: the game takes its keyboard back a little later');
    for _ = 1, 9 do B.frame(); end
    eq(#keysUp, 1, 'one release, ten frames on');
    eq(keysUp[1], DIK_LALT, 'the Alt one');
    for _ = 1, 40 do B.frame(); end
    eq(#keysUp, 1, 'once: DirectInput, taken back, already has it up');
    eq(next(B.owed), nil, 'nothing owed any more');
end);

test('a key still held when the window comes back keeps going', function ()
    reset();
    keysHeld[DIK_W] = true;
    key(DIK_W, true);
    inFront = false; B.frame();
    inFront = true; B.frame();
    eq(#keysUp, 0, 'W still held: no release');
    keysHeld[DIK_W] = nil;
    key(DIK_W, false);             -- its own release comes in front
    inFront = false; B.frame(); inFront = true; B.frame();
    eq(#keysUp, 0, 'nothing owed');
end);

test('keys whose release the game saw, or whose press it never did, are left alone', function ()
    reset();
    key(DIK_TAB, true); key(DIK_TAB, false);
    key(DIK_RALT, true, true);     -- kept from the game
    inFront = false; B.frame(); inFront = true; B.frame();
    eq(#keysUp, 0, 'nothing sent');
end);

test('the click that brings the window back also gives the keys their releases', function ()
    reset();
    key(DIK_LALT, true);
    inFront = false;
    send(WM_MOUSEMOVE);
    inFront = true;
    held[1] = true;
    send(WM_LBUTTONDOWN);
    for _ = 1, 10 do B.frame(); end
    eq(keysUp[1], DIK_LALT, 'Alt released');
end);

-- ---------------------------------------------------------------- Windows declarations
test('no Windows call declared under its own name (the other module declarations must win)', function ()
    local ffi = require('ffi');
    for _, name in ipairs({ 'SendInput', 'GetCursorInfo', 'GetForegroundWindow', 'GetWindowThreadProcessId',
        'MapVirtualKeyA', 'GetKeyState', 'GetCapture', 'LoadCursorA', 'GetClipCursor' }) do
        eq(pcall(function () return ffi.C[name]; end), false, name .. ' left undeclared');
    end
    eq(type(B.sys.keyHeld(0x38)), 'boolean', 'its own calls work');
end);

test('a release the game never takes: sent once, then let be', function ()
    reset();
    key(DIK_LALT, true);
    inFront = false; B.frame(); inFront = true;
    for _ = 1, 100 do B.frame(); end
    eq(#keysUp, 1, 'one release');
    eq(next(B.owed), nil, 'nothing owed any more');
end);

test('the key pressed again meanwhile: nothing owed', function ()
    reset();
    key(DIK_LALT, true);
    inFront = false; B.frame(); inFront = true; B.frame();
    keysHeld[DIK_LALT] = true;
    key(DIK_LALT, true);
    for _ = 1, 30 do B.frame(); end
    eq(#keysUp, 0, 'no release sent');
end);

-- ---------------------------------------------------------------- the command menu from a click on nothing
local function frames(n, dt) for _ = 1, n do clock = clock + (dt or 0.016); B.frame(); end end

test('a click on nothing opens the command menu: it is closed', function ()
    reset();
    B.frame();
    held[1] = true; send(WM_LBUTTONDOWN); held[1] = nil; send(WM_LBUTTONUP);
    clock = clock + 0.03;
    menu = 'playermo';
    B.frame();
    eq(#taps, 1, 'Esc sent');
    eq(taps[1], 0x01, 'Esc');
    menu = '';
    frames(60);
    eq(#taps, 1, 'once: it closed');
end);

test('the menu staying open gets Esc again, three times at most', function ()
    reset();
    B.frame();
    held[1] = true; send(WM_LBUTTONDOWN); held[1] = nil; send(WM_LBUTTONUP);
    menu = 'playermo';
    frames(120);
    eq(#taps, 3, 'three tries');
end);

test('a click that targets someone new: their menu stays', function ()
    reset();
    target = 5;
    B.frame();
    held[1] = true; send(WM_LBUTTONDOWN); held[1] = nil; send(WM_LBUTTONUP);
    target = 7;
    menu = 'playermo';
    frames(30);
    eq(#taps, 0, 'not closed');
end);

test('the menu opened long after a click (Enter, the game keys) stays', function ()
    reset();
    B.frame();
    held[1] = true; send(WM_LBUTTONDOWN); held[1] = nil; send(WM_LBUTTONUP);
    frames(60);
    menu = 'playermo';
    frames(30);
    eq(#taps, 0, 'not closed');
end);

test('a click kept from the game opens nothing of the game', function ()
    reset();
    B.frame();
    held[1] = true; send(WM_LBUTTONDOWN, 1, 1, true);
    menu = 'playermo';
    frames(30);
    eq(#taps, 0, 'not closed');
end);

test('an Esc refused while XIHQ is typing waits: sent once typing is done', function ()
    reset();
    B.frame();
    held[1] = true; send(WM_LBUTTONDOWN); held[1] = nil; send(WM_LBUTTONUP);
    local typing = true;
    B.sys.keyTap = function (dik)
        if typing then error('a XIHQ text box has the keyboard: no key sent'); end
        taps[#taps + 1] = dik;
    end;
    menu = 'playermo';
    frames(300);                   -- five seconds of typing
    eq(#taps, 0, 'nothing sent while typing');
    typing = false;
    frames(30);
    eq(#taps >= 1, true, 'sent after');
    eq(taps[1], 0x01, 'Esc');
end);

test('an Esc refused for good is given up after a while', function ()
    reset();
    B.frame();
    held[1] = true; send(WM_LBUTTONDOWN); held[1] = nil; send(WM_LBUTTONUP);
    B.sys.keyTap = function () error('refused'); end;
    menu = 'playermo';
    frames(1200);                  -- twenty seconds
    eq(B.closing, nil, 'given up');
end);

-- In game: a casket's "Obtain this item?" up, the click that brought the window back went to the game at the
-- window's foot (1846,1741) and its chat line opened. In an event or a game menu it never reaches the game.
test('a double click\'s second press counts as a press: its release reaches the game', function ()
    reset();
    -- a right click kept from the game (XIHQ's), then the double click's press, which got to the game
    send(WM_RBUTTONDOWN, 10, 10, true); send(WM_RBUTTONUP, 10, 10, true);
    send(0x206, 10, 10);
    local up = send(WM_RBUTTONUP, 10, 10);
    eq(up.blocked, false, 'its release goes to the game (it would have stayed in its drag-to-spin)');
    -- the left one alike
    send(WM_LBUTTONDOWN, 10, 10, true); send(WM_LBUTTONUP, 10, 10, true);
    send(0x203, 10, 10);
    up = send(WM_LBUTTONUP, 10, 10);
    eq(up.blocked, false, 'the left release too');
end);

-- 2026-12-09, the user's call (to be checked by hand; revert this if the game's cursor sticks again, 98beacd):
-- the left click that brings the window back is swallowed, press and release, as the other buttons', and no whole
-- click is given for it later (at the corner, on nothing, it opened the game's command menu).
test('the left click that brings the window back: kept from the game and from XIHQ, press and release', function ()
    reset();
    local e = comeBackWith(300, 400);
    eq(e.blocked, true, 'its press kept');
    eq(B.eaten.l, true, 'eaten');
    eq(send(WM_MOUSEMOVE, 310, 400).blocked, true, 'its moves while held: no drag');
    held[1] = nil;
    eq(send(WM_LBUTTONUP, 310, 400).blocked, true, 'its release kept');
    eq(next(B.eaten), nil, 'done');
    eq(next(B.down), nil, 'nothing owed to the game');
    tick(30);
    eq(#posted, 0, 'no whole click given for it later');
    eq(#taps, 0, 'no command menu to close');
    -- the next click is the game's (or XIHQ's) as ever
    held[1] = true;
    eq(send(WM_LBUTTONDOWN, 500, 500).blocked, false, 'the next press: not eaten');
    held[1] = nil;
    eq(send(WM_LBUTTONUP, 500, 500).blocked, false, 'its release');
end);

test('the left click that brings the window back: swallowed the same targeted, in an event, a game menu up, let go elsewhere', function ()
    local cases = {
        { 'targeted', function () target = 42; end },
        { 'an event', function () B.sys.holdClick = function () return true; end; end },
        { 'a Yes / No', function () menu = 'comyn'; end },
        { 'the command menu', function () menu = 'playermo'; end },
    };
    for _, c in ipairs(cases) do
        reset();
        c[2]();
        eq(comeBackWith(300, 400).blocked, true, c[1] .. ': kept');
        held[1] = nil;
        eq(send(WM_LBUTTONUP, 300, 400).blocked, true, c[1] .. ': its release kept');
        target, menu = 0, '';
        B.sys.holdClick = function () return false; end
        tick(30);
        eq(#posted, 0, c[1] .. ': nothing given later');
    end
    reset();
    comeBackWith(10, 20);
    held[1] = nil;                              -- let go over another window: no release here
    tick(30);
    eq(#posted, 0, 'let go elsewhere: nothing given');
    eq(next(B.eaten), nil, 'no longer eaten');
end);

-- The activating left press still held once XIHQ has the window back: a drag, handed on (the user, 2026-12-09).
test('the left press that brings the window back, held: handed on as a press once the window is back', function ()
    reset();
    local handed;
    B.handOn = function (x, y) handed = { x, y }; return true; end
    comeBackWith(300, 400);
    send(WM_MOUSEMOVE, 320, 410);               -- moved while gated: kept, its place noted
    clock = clock + 0.05; B.frame();
    eq(handed, nil, 'not yet');
    clock = clock + B.HOLD_ON; B.frame();
    eq(handed ~= nil, true, 'handed on');
    eq(handed[1], 320, 'where the cursor is'); eq(handed[2], 410);
    eq(B.eaten.l, nil, 'no longer eaten');
    eq(send(WM_MOUSEMOVE, 360, 420).blocked, false, 'its moves now XIHQ\'s (the look)');
    held[1] = nil;
    eq(send(WM_LBUTTONUP, 360, 420, true).blocked, true, 'its release XIHQ\'s too (paired with the press it took)');
    eq(next(B.down), nil, 'nothing owed to the game');
    tick(30);
    eq(#posted, 0, 'no corner click');
    B.handOn = function () return false; end
end);

test('a quick click on the window back stays swallowed; a held press nothing of XIHQ\'s takes stays swallowed whole', function ()
    reset();
    local calls = 0;
    B.handOn = function () calls = calls + 1; return true; end
    comeBackWith(300, 400);
    held[1] = nil;
    eq(send(WM_LBUTTONUP, 300, 400).blocked, true, 'quick: release kept');
    clock = clock + 1; B.frame();
    eq(calls, 0, 'never handed on');
    -- held, but XIHQ doesn't take it (no look, no targeting): the game gets neither press nor release
    reset();
    B.handOn = function () return false; end
    comeBackWith(300, 400);
    clock = clock + 1; B.frame();
    eq(B.eaten.l, true, 'still eaten');
    held[1] = nil;
    eq(send(WM_LBUTTONUP, 300, 400).blocked, true, 'its release kept: the game never had its press');
    eq(next(B.down), nil, 'nothing owed');
    -- the window still in the background: not handed on
    reset();
    calls = 0;
    B.handOn = function () calls = calls + 1; return true; end
    comeBackWith(300, 400);
    inFront = false;
    clock = clock + 1; B.frame();
    eq(calls, 0, 'not while in the background');
    B.handOn = function () return false; end
end);

test('the right press that brings the window back: held, handed on as a right press; quick, swallowed', function ()
    reset();
    local handed;
    B.handOn = function (x, y, b) handed = { x, y, b }; return true; end
    inFront = false; B.frame(); send(WM_MOUSEMOVE);
    inFront = true; held[2] = true;
    eq(send(WM_RBUTTONDOWN, 300, 400).blocked, true, 'its press kept');
    send(WM_MOUSEMOVE, 310, 405);
    clock = clock + 0.02; B.frame();
    eq(handed, nil, 'not yet');
    clock = clock + B.HOLD_ON; B.frame();
    eq(handed ~= nil and handed[3], 'r', 'handed on as a right press');
    eq(handed[1], 310, 'where the cursor is');
    eq(B.eaten.r, nil, 'no longer eaten');
    held[2] = nil;
    eq(send(WM_RBUTTONUP, 320, 410, true).blocked, true, 'its release XIHQ\'s (the look)');
    eq(next(B.down), nil, 'nothing owed to the game');
    -- quick: swallowed with its release, never handed on
    reset();
    handed = nil;
    inFront = false; B.frame(); send(WM_MOUSEMOVE);
    inFront = true; held[2] = true;
    send(WM_RBUTTONDOWN, 300, 400);
    held[2] = nil;
    eq(send(WM_RBUTTONUP, 300, 400).blocked, true, 'quick: release kept');
    clock = clock + 1; B.frame();
    eq(handed, nil, 'never handed on');
    -- held, nothing of XIHQ's takes it: the game gets neither
    reset();
    B.handOn = function () return false; end
    inFront = false; B.frame(); send(WM_MOUSEMOVE);
    inFront = true; held[2] = true;
    send(WM_RBUTTONDOWN, 300, 400);
    clock = clock + 1; B.frame();
    eq(B.eaten.r, true, 'still eaten');
    held[2] = nil;
    eq(send(WM_RBUTTONUP, 300, 400).blocked, true, 'its release kept too');
    eq(B.HOLD_ON, 0.05, 'held 0.05 s counts as a drag');
end);

return results;
