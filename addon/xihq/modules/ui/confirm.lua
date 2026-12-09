--[[
* XIHQ - the game's Yes / No boxes (its "comyn" menu: throwing an item away, trades, leaving a party, and
* every other "Are you sure?" it asks) shown in XIHQ's look, and answered as the game's own box would be.
*
* Worked out from FFXiMain.dll's code (2026-12-07):
*   - One helper object asks every such question. It is made once, at start-up, for the menu named
*     "menu    comyn" ([global] below; the signature finds where it's stored, and the name is checked).
*   - Opening (its method at +0x212440): +0x14 the function to call with the answer (0 while nothing is
*     asked), +0x18 its value, +0x1C the question (the game's text, Shift-JIS with its codes), +0x08 the
*     box itself (a menu: the cursor at +0x4C, 1 = Yes, 2 = No; Yes/No count at +0x58), +0x39 set when
*     Esc may answer No, +0x40 a mode (0: plain Yes / No; others work with a target and stay the game's).
*   - Enter answers "the cursor is on Yes"; Esc answers No when the box allows it. Nothing else.
* So XIHQ reads the question and the cursor, and answers by moving the game's own cursor (Left/Right) and
* pressing Enter, as a player would. Nothing is written. The game's box isn't drawn meanwhile (its keys
* still work: Left/Right/Enter/Esc go to it as before, and XIHQ's box follows its cursor). When anything
* doesn't read as expected, or the answer doesn't take, the game's own box is left as it is.
--]]

local debug = require('lib.debug');

local M = {
    enabled  = false,   -- XIHQ's windows on (not classic mode): ui sets it each frame
    q        = nil,     -- the question up: { text, cursor, cancel, key }
    answering = nil,    -- answering: { want, t0, next, last, same, axis, entered }
    leftToGame = nil,   -- the question (key) left to the game's own box
};

-- Where the helper is kept: "push 0x44 / call new / ... / push 1 / push 'menu    comyn' / mov ecx, eax /
-- call ctor / mov [global], eax". +0x11: the name pushed; +0x1D: the global.
M.SIG = '6A44E8????????83C4043BC374156A0168????????8BC8E8????????A3';
M.SIG_NAME, M.SIG_GLOBAL = 0x11, 0x1D;
M.NAME = 'menu    comyn';
M.MENU = 'comyn';
M.CB, M.TEXT, M.BOX, M.CANCEL, M.MODE = 0x14, 0x1C, 0x08, 0x39, 0x40;
M.CURSOR, M.COUNT = 0x4C, 0x58;
M.YES, M.NO = 1, 2;

local DIK_UP, DIK_DOWN, DIK_LEFT, DIK_RIGHT, DIK_RETURN = 0xC8, 0xD0, 0xCB, 0xCD, 0x1C;
M.STEP  = 0.12;   -- seconds between presses
M.SETTLE = 0.8;   -- after Enter: the box should be gone by then (or it's asking again)
M.GIVE_UP = 2.5;  -- an answer that hasn't taken by then: the game's box is left to the player

-- Seams (the game, for tests).
M.mem = {
    read32 = function (a) return ashita.memory.read_uint32(a); end,
    read16 = function (a) return ashita.memory.read_uint16(a); end,
    read8  = function (a) return ashita.memory.read_uint8(a); end,
    str    = function (a, n) return ashita.memory.read_string(a, n); end,
};
M.find = function (sig, n) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, n); end
M.menu = function () return require('lib.gamestate').menu(); end
M.now = function () return os.clock(); end
M.tap = function () end           -- set by XIHQ: (dik, polls) presses a key for the game
M.toUtf8 = function (s)
    local ok, enc = pcall(require, 'lib.encoding');
    if ok and enc then return enc.sjis_to_utf8(s); end
    return s;
end
M.onOpen, M.onClose = nil, nil;   -- the window (windows/confirm)

---Where the helper is kept (0 when not found).
function M.global()
    if M.at ~= nil then return M.at; end
    M.at = 0;
    for n = 0, 3 do
        local ok, f = pcall(M.find, M.SIG, n);
        if not ok or not f or f == 0 then break; end
        local okN, name = pcall(function ()
            return (M.mem.str(M.mem.read32(f + M.SIG_NAME), 16) or ''):gsub('%z.*', ''):gsub('%s+$', '');
        end);
        if okN and name == M.NAME then
            M.at = M.mem.read32(f + M.SIG_GLOBAL);
            break;
        end
    end
    debug.log('confirm: the game\'s Yes/No helper %s', M.at ~= 0 and ('kept at %08X'):format(M.at) or 'NOT found');
    return M.at;
end

---The game's text, as plain UTF-8 (its codes dropped, its line breaks kept).
function M.plain(raw)
    raw = (raw or ''):gsub('%z.*', '');
    local _, plain = require('modules.chat.parse').parse(raw, M.toUtf8);
    return plain or '';
end

---What the game asks now: { text, cursor, cancel, key }, or nil (nothing, or one XIHQ leaves to the game).
function M.read()
    local g = M.global();
    if g == 0 then return nil; end
    local mem = M.mem;
    local h = mem.read32(g);
    if not h or h == 0 then return nil; end
    local cb = mem.read32(h + M.CB);
    if not cb or cb == 0 then return nil; end
    if mem.read32(h + M.MODE) ~= 0 then return nil; end    -- one that works with a target: the game's
    if M.menu() ~= M.MENU then return nil; end             -- not up (or something else over it)
    local box = mem.read32(h + M.BOX);
    local tp = mem.read32(h + M.TEXT);
    if not box or box == 0 or not tp or tp == 0 then return nil; end
    local count = mem.read16(box + M.COUNT);
    if count ~= 2 then return nil; end                     -- not a Yes / No
    local text = M.plain(mem.str(tp, 512));
    if text == '' then return nil; end
    return {
        text = text,
        cursor = mem.read16(box + M.CURSOR),
        cancel = mem.read8(h + M.CANCEL) ~= 0,
        key = ('%08X:%08X:%s'):format(cb, tp, text),
    };
end

local function close()
    local was = M.q;
    M.q, M.answering = nil, nil;
    if was and M.onClose then pcall(M.onClose); end
end

-- XIHQ's own question in the same box (not the game's): { text, yes, no, done(yes) }; while up, the game's
-- Yes / No boxes wait. Used for /befriend's request (modules/ui/friends).
M.own = nil;

---Asks XIHQ's own question: done(true) for yes ('Send', say), done(false) for no (or the X).
function M.ask(text, yes, no, done)
    M.own = { text = text, cursor = M.YES, cancel = true, key = 'own', own = true, yes = yes, no = no, done = done };
end

---Takes XIHQ's own question down unanswered.
function M.dropOwn()
    M.own = nil;
    if M.q and M.q.own then close(); end
end

---Back to nothing.
function M.reset()
    close();
    M.leftToGame = nil;
end

---Whether XIHQ shows the question (and so the game's own box isn't drawn).
function M.shown() return M.enabled and M.q ~= nil; end

---Answers: yes (true) or no. The game's cursor is moved there, then Enter.
function M.answer(yes)
    if M.q and M.q.own then
        local o = M.q;
        M.own = nil;
        close();
        debug.log('confirm: answered %s to "%s"', yes and (o.yes or 'Yes') or (o.no or 'No'), o.text);
        if o.done then pcall(o.done, yes == true); end
        return true;
    end
    if not M.q or M.answering then return false; end
    local now = M.now();
    M.answering = { want = yes and M.YES or M.NO, t0 = now, next = now, axis = 1, same = 0 };
    debug.log('confirm: answering %s to "%s"', yes and 'Yes' or 'No', M.q.text);
    return true;
end

local function step(a, now)
    if now < a.next then return; end
    if now - a.t0 > M.GIVE_UP then
        debug.log('confirm: the answer didn\'t take: the game\'s box is left to you');
        M.leftToGame = M.q and M.q.key;
        close();
        return;
    end
    if a.entered then
        -- Enter pressed and still asking: the same box asking again (some do), shown afresh
        M.answering = nil;
        return;
    end
    local cur = M.q.cursor;
    if cur == a.want then
        M.tap(DIK_RETURN, 1);
        a.entered, a.next = now, now + M.SETTLE;
        return;
    end
    -- Up / Down; if the cursor doesn't move, Left / Right
    if a.last == cur then a.same = a.same + 1; else a.same = 0; end
    if a.same >= 2 and a.axis == 1 then a.axis, a.same = 2, 0; end
    local back = cur > a.want;
    if a.axis == 1 then M.tap(back and DIK_UP or DIK_DOWN, 2); else M.tap(back and DIK_LEFT or DIK_RIGHT, 2); end
    a.last, a.next = cur, now + M.STEP;
end

---Each frame: what the game asks, the box up or down, and an answer on its way.
function M.tick()
    if not M.enabled then
        if M.q then close(); end
        M.leftToGame, M.own = nil, nil;
        return;
    end
    if M.own then
        if not (M.q and M.q.own) then
            M.q, M.answering = M.own, nil;
            if M.onOpen then pcall(M.onOpen); end
        end
        return;
    end
    if M.q and M.q.own then close(); end
    local ok, q = pcall(M.read);
    if not ok then
        if not M.warned then M.warned = true; debug.log('confirm: %s', tostring(q)); end
        q = nil;
    end
    if not q then
        M.leftToGame = nil;   -- that box is gone: the next is XIHQ's again
        close();
        return;
    end
    if q.key == M.leftToGame then close(); return; end   -- the game's own, until it goes
    local fresh = M.q == nil or M.q.key ~= q.key;
    if fresh and M.q then M.answering = nil; end
    M.q = q;
    if fresh then
        debug.log('confirm: the game asks "%s" (cursor %d%s)', q.text, q.cursor, q.cancel and ', Esc = No' or '');
        if M.onOpen then pcall(M.onOpen); end
    end
    if M.answering then step(M.answering, M.now()); end
end

return M;
