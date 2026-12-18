--[[
* XIHQ - the mouse buttons as the game sees them.
*
* The game goes into its own button-held state (its corner-arrow cursor, its drag-to-spin camera) on a press
* and stays there until it sees that button's release. A release can miss it: the button let go over another
* window (the game doesn't capture the mouse), the window losing focus with the button down, or a release
* something blocked. Then the game stayed stuck held, as after clicking into another app and coming back.
*
* So XIHQ keeps count of every press the game was let see (B.seen, after XIHQ's own mouse handling) and,
* every frame, gives the game the release of any whose button is no longer held, or all of them when the
* window is no longer in front. A right click that brings the window back to the front is the window's, not
* the game's: its press, its moves while held and its release are kept from the game (B.activation). A left
* one is a click like any other (kept from the game, or only half given, it left the game's cursor stuck).
*
* A release alone puts the game in that state as well (a log, 2026-12-07: the cursor changed 10 ms after one).
* So a release whose press the game never saw (kept from it by XIHQ, or let go over the window after a press
* elsewhere) is kept from it too (B.seen). In classic mode the game still gets its releases on focus loss and
* never a release alone; nothing else is done there.
*
* The click that brings the window back must reach the game whole: kept from it (XIHQ's targeting, the guard
* that keeps clicks on nothing from opening its command menu, a XIHQ window under it), the game stayed in that
* state (98beacd), and only a later whole click got it out. So if the game didn't get it, it is given one at
* that point (B.frame). /xihq unstick gives it one by hand. That click waits while the game would act on it: in an
* event (its Enter), and while it has a target or a sub-target (a click on nothing is a confirm on the target: a
* log, 2026-12-08, the click at the corner started an NPC's dialogue). In an event or with a game menu up, that
* click itself never reaches the game either (in game: with a casket's "Obtain this item?" up, it went to the game
* at the window's foot and its chat line opened): kept, it is given whole at the corner once both are gone.
*
* Keys the same: the game reads them through DirectInput's buffered presses and releases (key_data), and a
* key let go while the window is in the background never gives it a release. Alt-Tab left the game holding
* Alt (its other set of controls, until Alt was pressed again). So XIHQ keeps the keys the game saw go down
* (B.keyData) and, as the window comes back to the front, sends the release of each one no longer held.
--]]

local ffi   = require('ffi');
local bit   = require('bit');
local debug = require('lib.debug');

pcall(ffi.cdef, [[
void* xihq_btn_GetForegroundWindow(void) __asm__("GetForegroundWindow");
uint32_t xihq_btn_GetWindowThreadProcessId(void* hwnd, uint32_t* pid) __asm__("GetWindowThreadProcessId");
uint32_t xihq_btn_GetCurrentProcessId(void) __asm__("GetCurrentProcessId");
]]);
pcall(ffi.cdef, 'short xihq_btn_GetAsyncKeyState(int vKey) __asm__("GetAsyncKeyState");');
pcall(ffi.cdef, [[
typedef struct { uint16_t wVk; uint16_t wScan; uint32_t dwFlags; uint32_t time; uintptr_t dwExtraInfo; } xihq_keybdinput;
typedef struct { long dx; long dy; uint32_t mouseData; uint32_t dwFlags; uint32_t time; uintptr_t dwExtraInfo; } xihq_mouseinput;
typedef struct { uint32_t type; union { xihq_mouseinput mi; xihq_keybdinput ki; } u; } xihq_anyinput;
uint32_t xihq_btn_SendInput(uint32_t count, xihq_anyinput* inputs, int size) __asm__("SendInput");
uint32_t xihq_btn_MapVirtualKeyA(uint32_t code, uint32_t mapType) __asm__("MapVirtualKeyA");
]]);

local WM_MOUSEMOVE = 0x200;
-- (a double click's second press, WM_LBUTTONDBLCLK / WM_RBUTTONDBLCLK, is a press to the game too: uncounted,
-- its release was kept as one with no press and the game stayed in its drag-to-spin)
local DOWN = { [0x201] = 'l', [0x204] = 'r', [0x203] = 'l', [0x206] = 'r' };
local UP   = { [0x202] = 'l', [0x205] = 'r' };
local UP_MSG = { l = 0x202, r = 0x205 };
local VK = { l = 0x01, r = 0x02 };

local B = {
    down  = {},      -- [button] = { x, y }: presses the game saw, whose release it hasn't
    eaten = {},      -- [button] = true: the window's activation press, kept from the game until let go
    front = true,    -- the window was in front at the last frame
    keys  = {},      -- [DIK] = true: keys the game saw go down, whose release it hasn't
    owed  = {},      -- [DIK] = { frames, tries }: keys let go in the background, their release still to send
    on    = true,    -- false while XIHQ is off (classic mode): only the releases are looked after (see the top)
    known = {},      -- [button] = true: a press of it was seen since XIHQ started (so a release alone is one)
    passUp = {},     -- [button] = true: a release XIHQ posted itself, to let by
    actL  = nil,     -- { x, y, gave, up }: the left click that brought the window back, until the game has had it
};

---xihq off (classic mode: false) or back on. Off, no click or key is kept from the game or sent to it, only
---the releases are looked after; the presses counted carry on.
function B.setOn(on)
    on = on ~= false;
    if on == B.on then return; end
    B.on = on;
    B.eaten, B.keys, B.owed = {}, {}, {};
    B.click, B.closing, B.lastMenu = nil, nil, '';
    B.actL = nil;
    pcall(function () require('modules.ui.cursor').restore(); end);   -- Windows' cursor shown, either way
end

-- Windows calls are declared under xihq_btn_ names (__asm__ gives the real one): LuaJIT keeps the first
-- declaration of a name, and one with other argument types (camera's SendInput, choice's GetCursorInfo)
-- made the other module's calls fail.

-- In a table tests replace.
B.sys = {
    held = function (vk) return bit.band(ffi.C.xihq_btn_GetAsyncKeyState(vk), 0x8000) ~= 0; end,
    -- True while the window in front belongs to the game's process (its own windows, ImGui's included).
    front = function ()
        local fg = ffi.C.xihq_btn_GetForegroundWindow();
        if fg == nil then return false; end
        local pid = ffi.new('uint32_t[1]');
        ffi.C.xihq_btn_GetWindowThreadProcessId(fg, pid);
        return pid[0] == ffi.C.xihq_btn_GetCurrentProcessId();
    end,
    -- A mouse message for the game at client point x, y that XIHQ's own handling lets by (set by XIHQ).
    post = function () end,
    -- True while a click given to the game would do something else (an event: it goes on); set by XIHQ.
    holdClick = function () return false; end,
    -- True while the key with this DirectInput code (its scan code, +0x80 for an extended one) is held.
    keyHeld = function (dik)
        local code = dik >= 0x80 and bit.bor(0xE000, dik - 0x80) or dik;
        local vk = ffi.C.xihq_btn_MapVirtualKeyA(code, 3);   -- MAPVK_VSC_TO_VK_EX: left and right Alt, Ctrl, Shift
        return vk ~= 0 and bit.band(ffi.C.xihq_btn_GetAsyncKeyState(vk), 0x8000) ~= 0;
    end,
    -- A key's release, as the keyboard would send it (by scan code, so DirectInput sees it).
    keyUp = function (dik)
        local i = ffi.new('xihq_anyinput');
        i.type = 1;   -- INPUT_KEYBOARD
        i.u.ki.wScan = dik >= 0x80 and dik - 0x80 or dik;
        i.u.ki.dwFlags = 0x0008 + 0x0002 + (dik >= 0x80 and 0x0001 or 0);   -- SCANCODE | KEYUP | EXTENDEDKEY
        if ffi.C.xihq_btn_SendInput(1, i, ffi.sizeof('xihq_anyinput')) ~= 1 then error('SendInput refused'); end
    end,
    -- A key tapped (press and release), as the keyboard would send it.
    keyTap = function (dik)
        local i = ffi.new('xihq_anyinput[2]');
        for k = 0, 1 do
            i[k].type = 1;
            i[k].u.ki.wScan = dik >= 0x80 and dik - 0x80 or dik;
            i[k].u.ki.dwFlags = 0x0008 + (k == 1 and 0x0002 or 0) + (dik >= 0x80 and 0x0001 or 0);
        end
        if ffi.C.xihq_btn_SendInput(2, i, ffi.sizeof('xihq_anyinput')) ~= 2 then error('SendInput refused'); end
    end,
    -- The game's open menu ('' for none) and its target (0 for none).
    menu = function () return require('lib.gamestate').menu(); end,
    -- You fight (engaged).
    engaged = function () return require('lib.gamestate').engaged(); end,
    target = function ()
        return require('lib.gametarget').target(AshitaCore:GetMemoryManager():GetTarget());
    end,
    now = os.clock,
};

local function front()
    local ok, f = pcall(B.sys.front);
    return not ok or f ~= false;   -- unknown counts as in front: never eat clicks on a guess
end

local function release(b, why)
    local p = B.down[b];
    B.down[b] = nil;
    B.passUp[b] = true;   -- it comes back through B.seen: let it by
    local ok, err = pcall(B.sys.post, UP_MSG[b], p.x, p.y);
    if not ok then B.passUp[b] = nil; end
    debug.log('buttons: the game never saw the %s release (%s): given it%s', b, why,
        ok and '' or (': ' .. tostring(err)));
end

-- The window in front or not; going to the background, the game gets every release it is owed (the
-- button may be let go over another window, or still be held there).
local function setFront(f)
    if f == B.front then return; end
    -- with /xihq debug on: where the cursor was, what was held, the last mouse message, the other program
    local detail = '';
    if debug.on then
        local okD, d = pcall(function () return require('modules.camera.focuslog').detail(f); end);
        detail = okD and d or (' (' .. tostring(d) .. ')');
    end
    debug.log('buttons: window %s%s', f and 'in front' or 'in the background', detail);
    B.front = f;
    -- with /xihq debug on: what the game holds a second after it is back (a stuck state shows in the log)
    if f and debug.on then B.snapAt = B.sys.now() + 1; end
    if not f then
        for b in pairs(B.down) do release(b, 'window in the background'); end
    elseif B.on then
        -- Back in front: the keys let go meanwhile are owed their releases (B.frame sends them).
        for dik in pairs(B.keys) do
            local okH, isHeld = pcall(B.sys.keyHeld, dik);
            if not (okH and isHeld) then
                B.keys[dik] = nil;
                B.owed[dik] = { frames = 0, tries = 0 };
            end
        end
    end
end

-- The game takes its keyboard back (DirectInput) a little after the window comes back, so the release is sent
-- KEY_WAIT frames on, once. In practice DirectInput never reports it (25 of 25 in a 2026-12-07 log): taken back,
-- it starts from the keys as they are, with the key already up, and the game read nothing held afterwards (its
-- Alt macro palette closes by itself as the window goes to the background). More tries only sent Windows more
-- lone Alt releases. KEY_WAIT frames after it, the debug log says so only if the game still reads it held.
local KEY_WAIT, KEY_TRIES = 10, 1;

local function readsHeld(dik)
    for _, k in ipairs(B.diKeys or {}) do if k == dik then return true; end end
    return false;
end

local function sendOwed()
    for dik, o in pairs(B.owed) do
        o.frames = o.frames + 1;
        if o.frames >= KEY_WAIT then
            o.frames = 0;
            if o.tries >= KEY_TRIES then
                B.owed[dik] = nil;
                if readsHeld(dik) then
                    debug.log('buttons: key 0x%02X let go in the background: the game still reads it held', dik);
                end
            else
                o.tries = o.tries + 1;
                local ok, err = pcall(B.sys.keyUp, dik);
                if not ok then debug.log('buttons: key 0x%02X: release not sent: %s', dik, tostring(err)); end
            end
        end
    end
end

---After XIHQ's key_data handling: a key press or release (DirectInput, buffered) that reached the game.
function B.keyData(e)
    if not B.on or e.blocked or type(e.key) ~= 'number' then return; end
    if B.owed[e.key] then
        debug.log('buttons: key 0x%02X: the game took a %s', e.key, e.down and 'press (owes nothing now)' or 'release');
        B.owed[e.key] = nil;
    end
    if e.down then B.keys[e.key] = true; else B.keys[e.key] = nil; end
end

---Before XIHQ's mouse handling: true (and blocked) for the click that brings the window back to the front.
---The window was in the background at the last frame or mouse message, so this press is the one that
---activated it (by the time its press arrives the window is in front already). The cursor reached the window
---over it, so its moves say it was in the background even if the game draws no frames there.
function B.activation(e)
    if debug.on then pcall(function () require('modules.camera.focuslog').mouse(e.message); end); end
    if not B.on then return false; end
    local msg = e.message;
    local d = DOWN[msg];
    if d then
        B.eaten[d] = nil;
        local was = B.front;
        setFront(front());
        -- Only a press that finds the window just come to the front: if it reads as in the background even
        -- now, the reading is wrong (some other window counted as in front) and clicks are left alone.
        if was or not B.front then return false; end
        -- A left one is a click like any other (XIHQ's targeting, or a whole click for the game): kept from the
        -- game, press and release, it left the game in its held-button state (98beacd); with only its release
        -- given, the same (a log, 2026-12-07: its cursor changed 10 ms after that release, and stayed so until
        -- the game was next given a whole click).
        -- Every button's, the left's too (2026-12-09, the user's call, to be checked by hand): kept from the game and
        -- from XIHQ, press and release, and no whole click given for it later (at the corner, on nothing, it opened
        -- the game's command menu: Esc after Esc to get to the System menu). If the game's cursor sticks in its
        -- held-button state again (98beacd), this is the commit to revert.
        B.eaten[d] = true;
        e.blocked = true;
        -- a left or right one still held once XIHQ has the window back is a drag or a look: handed on then (B.frame)
        if d == 'l' or d == 'r' then B.actHold = { at = B.sys.now(), x = e.x or 0, y = e.y or 0, b = d }; end
        debug.log('buttons: the press that brought the window to the front (%s) kept from the game', d);
        return true;
    end
    if msg == WM_MOUSEMOVE then setFront(front()); end
    local u = UP[msg];
    if u and B.eaten[u] then
        B.eaten[u] = nil;
        if B.actHold and B.actHold.b == u then B.actHold = nil; end   -- (a quick click: swallowed whole)
        e.blocked = true;
        debug.log('buttons: the release of that press kept from the game');
        return true;
    end
    -- Its moves while held: the game mustn't take them for a drag.
    if msg == WM_MOUSEMOVE and next(B.eaten) ~= nil then
        if B.actHold then B.actHold.x, B.actHold.y = e.x or B.actHold.x, e.y or B.actHold.y; end
        e.blocked = true;
        return true;
    end
    return false;
end

---After XIHQ's mouse handling (and for each message XIHQ posted itself): a press or release that reached
---the game.
---A release whose press the game never saw is kept from it (it puts the game in its held-button state), once a
---press of that button was seen: a release before that may be of a press from before XIHQ started.
function B.seen(e)
    local d, u = DOWN[e.message], UP[e.message];
    if not d and not u then return; end
    local how = e.blocked and 'kept by XIHQ' or 'to the game';
    if d then
        B.known[d] = true;
        if not e.blocked then
            B.down[d] = { x = e.x or 0, y = e.y or 0 };
            if d == 'l' then
                if B.actL then B.actL.gave = true; end
                if B.on then B.clicked(); end
            end
        end
    else
        if u == 'l' and B.actL and not B.actL.up then B.actL.up = 0; end
        if not e.blocked then
            if B.down[u] then B.down[u] = nil;
            elseif B.passUp[u] then B.passUp[u] = nil;
            elseif B.known[u] then
                e.blocked = true;
                how = 'kept: its press never reached the game';
            end
        end
    end
    if debug.on then
        debug.log('buttons: %s %s at %d,%d: %s', d or u, d and 'down' or 'up', e.x or 0, e.y or 0, how);
    end
end

local ACT_FRAMES = 5;   -- frames after its release for the game to have had the activation click
local MENU = 'playermo';   -- the game's command menu

---Why a whole click given to the game now would act (nil: it wouldn't): in an event it is the event's Enter, and
---with a target (or a sub-target) a click on nothing is a confirm on it. A target that can't be read counts.
local function gameBusy()
    local okH, ev = pcall(B.sys.holdClick);
    if okH and ev then return 'the event'; end
    local okM, m = pcall(B.sys.menu);
    -- (the command menu is XIHQ's to close, or left be while you fight: modules/ui/cmdmenu)
    if okM and type(m) == 'string' and m ~= '' and m ~= MENU then return ("the game's menu \"%s\""):format(m); end
    return nil;
end

B.gameBusy = gameBusy;   -- (B.activation, above, calls it)

local function clickWait()
    local busy = gameBusy();
    if busy then return busy; end
    local okT, tgt = pcall(B.sys.target);
    if not okT or (tgt or 0) ~= 0 then return 'the target'; end
    return nil;
end
B.clickWait = clickWait;

---A whole left click for the game at client point x, y (press and release), as a click there would be.
local function giveClick(x, y, why)
    local okD, errD = pcall(B.sys.post, 0x201, x, y);
    local okU, errU = pcall(B.sys.post, 0x202, x, y);
    debug.log('buttons: a whole click given to the game at %d,%d (%s)%s', x, y, why,
        (okD and okU) and '' or (': ' .. tostring(errD or errU)));
end

---/xihq unstick: the game out of its held-button state by hand. Every press it is owed a release for gets it,
---and it is given a whole click at the window's corner (a click on nothing: the command menu that opens is closed),
---once nothing is targeted and no event is on (clickWait). Windows' cursor is shown again too, whatever hid it.
---Returns what it waits for, or nil.
function B.unstick()
    pcall(function () require('modules.ui.cursor').restore(); end);
    for b in pairs(B.down) do release(b, '/xihq unstick'); end
    local wait = clickWait();
    if wait and B.on then
        B.actL = { x = 1, y = 1, gave = false, up = ACT_FRAMES, held = wait, why = '/xihq unstick' };
        debug.log('buttons: /xihq unstick: the click waits for %s', wait);
        return wait;
    end
    B.actL = nil;
    if wait then return wait; end   -- (classic mode: nothing pending)
    giveClick(1, 1, '/xihq unstick');
    return nil;
end

-- ---------------------------------------------------------------- the command menu from a click on nothing
-- The game takes a left click on nothing as Enter: it opens its command menu (playermo: Chat / Magic /
-- Abilities / Items). XIHQ doesn't show that menu, so it looked like a stuck state: another cursor, keys
-- going to the menu (XIHQ's chat wouldn't open), the character walking. Clicks on nothing reach the game
-- from XIHQ (a click its own picking missed, a right click's click for the game), through XIHQ's windows,
-- and from the click that brings the window back (that one even with its press kept from the game). So the
-- menu, opening within CLICK_MENU seconds of a left click the game got with its target not changed to someone
-- new, is closed (Esc). Opened any other way (Enter on a player, the game's own keys) it stays.
-- Never while you fight (2026-12-18, in game): the game opens it by itself as you engage, in its fight form, which
-- Esc doesn't close; and an Esc then disengages (lock.escape). XIHQ's right-click menu's Attack, its click given
-- to the game, then three Escs from here: engaged, and at once disengaged. That form is modules/ui/cmdmenu's,
-- which leaves it be.
local CLICK_MENU = 0.75;
local CLOSE_WAIT = 15;   -- seconds the Esc may wait on XIHQ's own typing before the menu is left be
B.click = nil;        -- { t, target }: the last left click the game got
B.lastMenu = '';
B.closing = nil;      -- { t, tries }: Esc sent, the menu not yet gone

---A left click reached the game (or the game took one: the window's activation).
function B.clicked()
    local okT, tgt = pcall(B.sys.target);
    B.click = { t = B.sys.now(), target = okT and tgt or 0 };
end

local function closeClickMenu()
    local okM, m = pcall(B.sys.menu);
    if not okM then return; end
    local now = B.sys.now();
    local okE, fighting = pcall(B.sys.engaged);
    fighting = okE and fighting == true;
    if fighting and m == MENU and B.lastMenu ~= MENU and B.click and now - B.click.t <= CLICK_MENU then
        debug.log('buttons: the game opened its command menu after a click, as you engage: left be');
    end
    if fighting and B.closing then
        debug.log('buttons: you fight: the command menu left be (an Esc would disengage)');
        B.closing = nil;
    end
    if not fighting and m == MENU and B.lastMenu ~= MENU and B.click and now - B.click.t <= CLICK_MENU then
        local okT, cur = pcall(B.sys.target);
        cur = okT and cur or 0;
        if cur == B.click.target or cur == 0 then
            B.closing = { t = now - 1, tries = 0, since = now };
            debug.log('buttons: the game opened its command menu from a click on nothing (%.2f s after it): closing it',
                now - B.click.t);
        end
    end
    if B.closing then
        if m ~= MENU then
            debug.log('buttons: command menu closed');
            B.closing = nil;
        elseif B.closing.tries >= 3 or now - B.closing.since > CLOSE_WAIT then
            debug.log('buttons: command menu would not close');
            B.closing = nil;
        elseif now - B.closing.t >= 0.3 then
            B.closing.t = now;
            -- Always through B.sys.keyTap: XIHQ wraps it so no Esc lands in its own text box (chat.guardTap
            -- refuses while one has the keyboard). A refused Esc is no try: it is sent once typing is done.
            local ok, err = pcall(B.sys.keyTap, 0x01);   -- Esc (one of XIHQ's own: B.sentEsc, by its wrapper)
            if ok then
                B.closing.tries = B.closing.tries + 1;
            elseif not B.closing.refused then
                B.closing.refused = true;
                debug.log('buttons: Esc: %s (waiting)', tostring(err));
            end
        end
    end
    B.lastMenu = m;
end

-- ---------------------------------------------------------------- XIHQ's own Escs
-- An Esc XIHQ sends the game (B.sys.keyTap: to close a game menu or its chat line) comes back through XIHQ's own
-- keys like one pressed. It is for the game: never XIHQ's Esc (disengage and drop the lock, XIHQ's windows, its
-- System menu). Counted as sent (xihq.lua wraps B.sys.keyTap), and the next Esc presses seen within OWN_ESC are
-- those.
B.OWN_ESC = 0.5;
B.ownEsc = nil;   -- { n, until }

---An Esc of XIHQ's was sent to the game.
function B.sentEsc()
    local now = B.sys.now();
    local o = B.ownEsc;
    if o and now <= o.till then o.n, o.till = o.n + 1, now + B.OWN_ESC;
    else B.ownEsc = { n = 1, till = now + B.OWN_ESC }; end
end

---An Esc press XIHQ is about to act on: true when it is one XIHQ sent (then it is the game's), counted off.
function B.takeOwnEsc()
    local o = B.ownEsc;
    if not o then return false; end
    if B.sys.now() > o.till then B.ownEsc = nil; return false; end
    o.n = o.n - 1;
    if o.n <= 0 then B.ownEsc = nil; end
    return true;
end

-- Frames a press's button must read as up before the game is given its release: a real release can still be
-- waiting in the window's messages when a frame looks (a quick click), and the game mustn't get two.
local UP_FRAMES = 3;

---Every frame: the game gets the release of each press it saw whose button has been up a few frames (let go
---somewhere it didn't see), and of every one as the window goes to the background.

B.HOLD_ON = 0.05;   -- seconds the activating press is held before it counts as a drag (handed on)
B.actHold = nil;    -- { at, x, y, b = 'l' | 'r' }: that press, swallowed, still held
---A held activating press of button b handed to XIHQ's mouse handling as a press at x, y (set by xihq.lua: its
---mouse chain).
---True when XIHQ took it (its look or targeting): then its release is XIHQ's too, and the game gets a whole
---click or nothing, as for any press XIHQ takes. False: kept swallowed, release and all.
B.handOn = function () return false; end

---Each frame: the activating press (left or right) still held HOLD_ON after it, with the window back, is handed on.
local function holdTick()
    local h = B.actHold;
    if not h then return; end
    local b = h.b or 'l';
    if not B.on or not B.eaten[b] or not B.sys.held(VK[b]) then B.actHold = nil; return; end
    if not B.front or B.sys.now() - h.at < B.HOLD_ON then return; end
    B.actHold = nil;
    local ok, taken = pcall(B.handOn, h.x, h.y, b);
    taken = ok and taken == true;
    B.eaten[b] = (not taken) or nil;   -- (the press went through B.activation again, which cleared it)
    debug.log('buttons: the press (%s) that brought the window back, still held: %s', b, taken and 'handed on (a drag)'
        or 'kept swallowed (nothing of XIHQ\'s took it)');
end

function B.frame()
    setFront(front());
    holdTick();
    if not B.front and debug.on then pcall(function () require('modules.camera.focuslog').watch(); end); end
    if B.front and B.on then sendOwed(); closeClickMenu(); end
    local a = B.actL;
    if a and B.on then
        if not a.up and not B.sys.held(VK.l) then a.up = 0; end   -- (let go over another window: no release here)
        if a.up then
            a.up = a.up + 1;
            if a.gave then
                B.actL = nil;
            elseif a.up >= ACT_FRAMES then
                local wait = clickWait();
                if wait then
                    -- it would act (an event's Enter, a confirm on the target): given once that's over
                    if a.held ~= wait then a.held = wait; debug.log('buttons: the window click waits for %s', wait); end
                else
                    B.actL = nil;
                    giveClick(1, 1, a.why or 'the click that brought the window back never reached it');   -- (at the corner)
                end
            end
        end
    elseif a then
        B.actL = nil;
    end
    for b, p in pairs(B.down) do
        if B.sys.held(VK[b]) then
            p.up = 0;
        else
            p.up = (p.up or 0) + 1;
            if p.up >= UP_FRAMES then release(b, 'let go elsewhere'); end
        end
    end
    for b in pairs(B.eaten) do
        if not B.sys.held(VK[b]) then B.eaten[b] = nil; end   -- its release went elsewhere
    end
end

-- ---------------------------------------------------------------- /xihq inputstate
-- What the game's thread believes is held, for finding a stuck state: taken at the next frame (on the game's
-- own thread, whose key state that is), written to the debug log and the chat.

pcall(ffi.cdef, [[
short xihq_btn_GetKeyState(int vKey) __asm__("GetKeyState");
void* xihq_btn_GetCapture(void) __asm__("GetCapture");
void* xihq_btn_LoadCursorA(void* instance, uintptr_t name) __asm__("LoadCursorA");
typedef struct { long x; long y; } xihq_pt2;
typedef struct { uint32_t cbSize; uint32_t flags; void* hCursor; xihq_pt2 ptScreenPos; } xihq_cursorinfo;
int xihq_btn_GetCursorInfo(xihq_cursorinfo* info) __asm__("GetCursorInfo");
typedef struct { long left; long top; long right; long bottom; } xihq_rect2;
int xihq_btn_GetClipCursor(xihq_rect2* r) __asm__("GetClipCursor");
]]);

local CURSORS = { [32512] = 'arrow', [32513] = 'text', [32514] = 'wait', [32515] = 'cross', [32642] = 'size NW-SE',
    [32643] = 'size NE-SW', [32644] = 'size W-E', [32645] = 'size N-S', [32646] = 'size all (4 arrows)',
    [32648] = 'no', [32649] = 'hand', [32650] = 'arrow + wait' };
local VKS = { { 0x01, 'LMB' }, { 0x02, 'RMB' }, { 0x04, 'MMB' }, { 0x05, 'X1' }, { 0x06, 'X2' }, { 0x10, 'Shift' },
    { 0x11, 'Ctrl' }, { 0x12, 'Alt' }, { 0x5B, 'Win' }, { 0x14, 'CapsLock on' } };

B.diKeys = {};   -- DIKs set in the keyboard state the game last read (key_state, after XIHQ's handling)

---After XIHQ's key_state handling: the keys the game reads as held.
function B.keyState(e)
    if not e.data_raw then return; end
    local p = ffi.cast('uint8_t*', e.data_raw);
    local held = {};
    for k = 0, 255 do if p[k] >= 0x80 then held[#held + 1] = k; end end
    B.diKeys = held;
end

local function snapshot()
    local out = {};
    local thread, async = {}, {};
    for _, v in ipairs(VKS) do
        local ks = ffi.C.xihq_btn_GetKeyState(v[1]);
        if v[1] == 0x14 then
            if bit.band(ks, 1) ~= 0 then thread[#thread + 1] = v[2]; end
        else
            if bit.band(ks, 0x8000) ~= 0 then thread[#thread + 1] = v[2]; end
            if bit.band(ffi.C.xihq_btn_GetAsyncKeyState(v[1]), 0x8000) ~= 0 then async[#async + 1] = v[2]; end
        end
    end
    out[#out + 1] = 'game thread holds [' .. table.concat(thread, ' ') .. '], really held [' .. table.concat(async, ' ') .. ']';
    local dik = {};
    for _, k in ipairs(B.diKeys) do dik[#dik + 1] = ('0x%02X'):format(k); end
    out[#out + 1] = 'DirectInput keys the game reads held [' .. table.concat(dik, ' ') .. ']';
    local ci = ffi.new('xihq_cursorinfo'); ci.cbSize = ffi.sizeof('xihq_cursorinfo');
    local shape = '?';
    if ffi.C.xihq_btn_GetCursorInfo(ci) ~= 0 then
        if ci.hCursor == nil then shape = 'none'; else
            shape = ('0x%X'):format(tonumber(ffi.cast('uintptr_t', ci.hCursor)));
            for id, name in pairs(CURSORS) do
                if ffi.C.xihq_btn_LoadCursorA(nil, id) == ci.hCursor then shape = name; break; end
            end
        end
        shape = shape .. (bit.band(ci.flags, 1) ~= 0 and ' (shown)' or ' (hidden)');
    end
    local r = ffi.new('xihq_rect2');
    local clip = ffi.C.xihq_btn_GetClipCursor(r) ~= 0 and ('%d,%d-%d,%d'):format(r.left, r.top, r.right, r.bottom) or '?';
    out[#out + 1] = ('cursor %s, mouse captured %s, cursor kept in %s'):format(shape,
        ffi.C.xihq_btn_GetCapture() ~= nil and 'yes' or 'no', clip);
    local d, ky, ea = {}, {}, {};
    for b in pairs(B.down) do d[#d + 1] = b; end
    for k in pairs(B.keys) do ky[#ky + 1] = ('0x%02X'):format(k); end
    for b in pairs(B.eaten) do ea[#ea + 1] = b; end
    out[#out + 1] = ('XIHQ: presses the game is owed a release for [%s], keys [%s], activation press held [%s], window %s'):format(
        table.concat(d, ' '), table.concat(ky, ' '), table.concat(ea, ' '), B.front and 'in front' or 'in the background');
    return out;
end

local reportTo;
---/xihq inputstate: the snapshot is taken at the next frame and given to say (and the debug log).
function B.report(say) reportTo = say or function () end; end

-- With debug on, each change of the game's cursor is logged (its other cursor marks its held-button state).
local lastCursor;
local function watchCursor()
    if not debug.on then lastCursor = nil; return; end
    local ci = ffi.new('xihq_cursorinfo'); ci.cbSize = ffi.sizeof('xihq_cursorinfo');
    if ffi.C.xihq_btn_GetCursorInfo(ci) == 0 then return; end
    local h = ci.hCursor == nil and 0 or tonumber(ffi.cast('uintptr_t', ci.hCursor));
    if lastCursor and h ~= lastCursor then
        debug.log('buttons: game cursor 0x%X (was 0x%X)%s', h, lastCursor, B.front and '' or ' in the background');
    end
    lastCursor = h;
end

local frame = B.frame;
function B.frame()
    frame();
    pcall(watchCursor);
    if B.snapAt and B.sys.now() >= B.snapAt then
        B.snapAt = nil;
        if not reportTo then reportTo = function () end; end   -- the debug log only
    end
    if reportTo then
        local say = reportTo;
        reportTo = nil;
        local ok, lines = pcall(snapshot);
        if not ok then lines = { 'inputstate: ' .. tostring(lines) }; end
        for _, l in ipairs(lines) do debug.log('inputstate: %s', l); pcall(say, l); end
    end
end

return B;
