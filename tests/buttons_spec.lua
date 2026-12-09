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

test('a left click that brings the window back is a click like any other (kept or half given, the game stuck)', function ()
    reset();
    inFront = false;
    B.frame();                  -- in the background
    send(WM_MOUSEMOVE);
    inFront = true;             -- the click activates it before its press arrives
    held[1] = true;
    eq(send(WM_LBUTTONDOWN).blocked, false, 'press not eaten (XIHQ click handling has it)');
    eq(next(B.eaten), nil, 'nothing eaten');
    eq(send(WM_MOUSEMOVE).blocked, false, 'moves not eaten');
    held[1] = nil;
    eq(send(WM_LBUTTONUP).blocked, false, 'release not eaten');
    eq(next(B.down), nil, 'nothing owed to the game');
end);

-- the window back by a left click: in the background, then that click's press
local function tick(n) for _ = 1, n do B.frame(); end end
local function comeBackWith(x, y, block)
    inFront = false; B.frame(); send(WM_MOUSEMOVE);
    inFront = true; held[1] = true;
    return send(WM_LBUTTONDOWN, x, y, block);
end

test('the click that brought the window back, kept whole from the game: it is given one, at the corner', function ()
    reset();
    comeBackWith(300, 400, true);               -- XIHQ kept it (a click on nobody, its window under it)
    held[1] = nil; send(WM_LBUTTONUP, 300, 400, true);
    tick(4);
    eq(#posted, 0, 'not yet: a click XIHQ posts for it may be on its way');
    B.frame();
    eq(#posted, 2, 'a whole click posted');
    eq(posted[1].msg, WM_LBUTTONDOWN, 'press'); eq(posted[2].msg, WM_LBUTTONUP, 'release');
    eq(posted[1].x, 1, 'at the corner, never on the target (the game would take it as confirm)'); eq(posted[1].y, 1, 'at the corner');
    tick(10);
    eq(#posted, 2, 'once');
end);

test('the click that brought the window back, given to the game later (XIHQ held it back): nothing more', function ()
    reset();
    comeBackWith(300, 400, true);               -- held back until it is clear it is no drag
    held[1] = nil; send(WM_LBUTTONUP, 300, 400, true);
    send(WM_LBUTTONDOWN, 300, 400); send(WM_LBUTTONUP, 300, 400);   -- the click the camera posts
    tick(10);
    eq(#posted, 0, 'nothing posted');
end);

test('the click that brought the window back, let go over another window: it is given one too', function ()
    reset();
    comeBackWith(10, 20, true);
    held[1] = nil;                              -- no release here
    tick(6);
    eq(#posted, 2, 'a whole click posted');
end);

test('/xihq unstick: owed releases, and a whole click at the corner', function ()
    reset();
    held[2] = true; send(WM_RBUTTONDOWN, 5, 5);
    B.unstick();
    eq(#posted, 3, 'the release and a click');
    eq(posted[1].msg, WM_RBUTTONUP, 'owed release first');
    eq(posted[2].msg, WM_LBUTTONDOWN, 'press'); eq(posted[3].msg, WM_LBUTTONUP, 'release');
end);

test('the click that brought the window back, with something targeted: held until nothing is (a confirm on it)', function ()
    reset();
    target = 42;                                -- an NPC targeted: a click on nothing would talk to it
    comeBackWith(300, 400, true);
    held[1] = nil; send(WM_LBUTTONUP, 300, 400, true);
    tick(30);
    eq(#posted, 0, 'never while targeted');
    target = 0;                                 -- Esc
    B.frame();
    eq(#posted, 2, 'a whole click once nothing is targeted');
    eq(posted[1].x, 1, 'at the corner');
    tick(10);
    eq(#posted, 2, 'once');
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

test('the left click that brings the window back: the game takes it for a click, its menu is closed', function ()
    reset();
    inFront = false;
    B.frame();
    send(WM_MOUSEMOVE);
    inFront = true;
    held[1] = true;
    send(WM_LBUTTONDOWN);
    menu = 'playermo';
    frames(2);
    eq(#taps, 1, 'Esc sent');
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

test('the click that brought the window back, kept during an event: given only once the event is over', function ()
    reset();
    local event = true;
    B.sys.holdClick = function () return event; end
    comeBackWith(300, 400, true);               -- the talk box took it (a page still being written out)
    held[1] = nil; send(WM_LBUTTONUP, 300, 400, true);
    tick(20);
    eq(#posted, 0, 'not in the event: the game would take it as its Enter and go on');
    event = false;
    B.frame();
    eq(#posted, 2, 'a whole click once the event is over');
    tick(10);
    eq(#posted, 2, 'once');
    B.sys.holdClick = function () return false; end
end);

-- In game: a casket's "Obtain this item?" up, the click that brought the window back went to the game at the
-- window's foot (1846,1741) and its chat line opened. In an event or a game menu it never reaches the game.
test('the click that brought the window back, in an event: kept whole, given at the corner once it is over', function ()
    reset();
    local event = true;
    B.sys.holdClick = function () return event; end
    local e = comeBackWith(1846, 1741);         -- nothing of XIHQ's keeps it
    eq(e.blocked, true, 'kept from the game: it would be the Yes / No (or open its chat line)');
    held[1] = nil;
    local up = send(WM_LBUTTONUP, 1846, 1741);
    eq(up.blocked, true, 'its release too');
    tick(20);
    eq(#posted, 0, 'nothing while the event is on');
    event = false;
    B.frame();
    eq(#posted, 2, 'a whole click once the event is over');
    eq(posted[1].x, 1, 'at the corner'); eq(posted[1].y, 1);
    tick(10);
    eq(#posted, 2, 'once');
    B.sys.holdClick = function () return false; end
end);

test('the click that brought the window back, with a game menu up (a Yes / No, its chat line): kept the same', function ()
    for _, m in ipairs({ 'query', 'comyn', 'inline' }) do
        reset();
        menu = m;
        local e = comeBackWith(1846, 1741);
        eq(e.blocked, true, m .. ': kept');
        held[1] = nil; send(WM_LBUTTONUP, 1846, 1741);
        tick(20);
        eq(#posted, 0, m .. ': nothing while it is up');
        menu = '';
        B.frame();
        eq(#posted, 2, m .. ': a whole click at the corner once it is gone');
        eq(posted[1].x, 1, m .. ': at the corner');
    end
end);

test('the click that brought the window back, the command menu up: as before (XIHQ closes that menu)', function ()
    reset();
    menu = 'playermo';
    local e = comeBackWith(300, 400);
    eq(e.blocked, false, 'to the game, whole');
    held[1] = nil; send(WM_LBUTTONUP, 300, 400);
    tick(10);
    eq(#posted, 0, 'it had it: nothing more');
end);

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

return results;
