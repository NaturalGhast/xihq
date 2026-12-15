--[[
* XIHQ - the game's command menu, which XIHQ never shows: with XIHQ on, its hotbars, right-click, menus and chat
* do all it does. It is one menu (playermo) in its forms: with nothing targeted (Chat / Magic / Abilities / Trust
* / Items), on a target (Attack / Check ...), and while you fight (Switch Target ... Disengage). The game opens
* it for an Enter or confirm the game gets, for a left click on nothing or on your target, and by itself as
* you engage (however you engaged: right-click, Enter, a hotbar's attack).
*
*   - XIHQ keeps those inputs from the game where it can (keys.enterTarget in xihq.lua, targeting.onClick).
*   - Whatever opens it anyway is never drawn (modules/ui nativeHidden: hidden from the first frame XIHQ sees
*     it) and closed: an Esc the game reads (buttons.sys.keyTap, refused while a XIHQ text box has the keyboard:
*     then it waits, no try counted). A few tries, 0.3 s apart.
*   - Classic mode (XIHQ off) leaves the game's menu as it is.
*   - Its fight form is left be (hidden): the game keeps it up until you disengage, and Esc doesn't close it (in
*     game: three Escs every 10 s, all the fight long). Up while you fight, or not closed by its tries: then it is
*     an attack asked for that the server never took up (/attack on a hare out of sight, far off). Esc then
*     disengages (lock.escape: /attackoff closed it, in game).
*   - Its lists (M.LISTS) open from it, hidden, for keys XIHQ gives the game: its camera keys are the menu's
*     cursor keys too (Down, then Right on Magic, while you fight: magselec, issue #12, in game). Its Abilities
*     opens on a confirm (a click on nothing the game took, a pad's): abiselec (Job Abil. / Weapon Skl. ...), and
*     from that Job Abil. or Weapon Skl.: ability (issue #23, in game). One opened from it, or from one of them, is
*     hidden too and closed with an Esc, back to the menu (the fight form, left be, again).
--]]

local debug = require('lib.debug');

local M = {};
M.MENU = 'playermo';
-- its lists: Magic's (White Magic ...); Abilities' (abiselec), and that one's (ability: job abilities, weapon skills)
M.LISTS = { magselec = true, abiselec = true, ability = true };
M.RETRY, M.TRIES = 0.3, 3;   -- Esc every RETRY s, TRIES at most

-- Seams (tests): set by XIHQ.
M.sys = {
    now = os.clock,
    on = function () return false; end,                -- XIHQ on (not classic mode)
    menu = function () return require('lib.gamestate').menu(); end,
    front = function () return true; end,              -- the game's window has the keyboard
    busy = function () return false; end,              -- something else is closing the menu already
    esc = function () error('no key tap'); end,        -- an Esc the game reads as a key press
    engaged = function () return require('lib.gamestate').engaged(); end,   -- you fight
};

M.closing, M.leftBe = nil, nil;   -- leftBe: 'fight' (you fight) or 'stuck' (it wouldn't close: an attack pending)
M.underAt = nil;   -- when the command menu last had the focus (a list opening within M.FROM s is its own)
M.FROM = 0.5;      -- (the game may give the focus to nothing for a frame between: issue #25)
M.list = nil;      -- its list up (its name), being closed: { t, tries } in M.listClosing
M.listClosing = nil;
M.listAt = nil;    -- when one of its lists last had the focus (a list opening from it within M.FROM s is its own)

---Whether the menu m (the focus) is the command menu's list, up: opened from it or from one of its lists (or
---being closed).
function M.ownList(m, now)
    if not M.LISTS[m] then return false; end
    -- (one up that wouldn't close is shown: what the player opens from it is theirs)
    if M.list ~= nil then return M.list == m or not (M.listClosing and M.listClosing.gaveUp); end
    now = now or M.sys.now();
    return (M.underAt ~= nil and now - M.underAt <= M.FROM) or (M.listAt ~= nil and now - M.listAt <= M.FROM);
end

---The game menu names not to draw (modules/ui nativeHidden): the command menu, and its list while one is up (from
---its first frame), unless it wouldn't close: then the game's list shows, not a hidden one with the keyboard.
function M.hidden(focus)
    local out = { [M.MENU] = true };
    if M.listClosing and M.listClosing.gaveUp then return out; end
    if not focus then local ok, m = pcall(M.sys.menu); focus = ok and m or ''; end
    if M.ownList(focus) then out[focus] = true; end
    return out;
end

---True while the command menu is up in its fight form, left be (you fight, or an attack pending): Esc disengages.
function M.battle()
    if M.leftBe == nil then return false; end
    local okM, m = pcall(M.sys.menu);
    return okM and m == M.MENU;
end

local function log(...) if debug.on then debug.log(...); end end

---Whether XIHQ keeps an Enter (or numpad Enter) from the game. on: XIHQ on; menu: the game's focused menu;
---event: whether an event runs. With XIHQ on Enter never acts on the target (talk, attack, a door, the command
---menu): that's a click's or right-click's. It opens chat (modules/chat) or nothing. The game keeps it only to
---confirm on a menu with the focus (Yes / No, a shop, its chat line) or in an event (its text and choices).
---The command menu itself (hidden) never gets it: its choice would be made unseen.
function M.enterTaken(on, menu, event)
    if not on then return false; end
    local okM, m = pcall(menu);
    m = okM and m or '';
    if m == M.MENU then return true; end
    if m ~= '' then return false; end
    local okE, ev = pcall(event or function () return false; end);
    if okE and ev == true then return false; end
    return true;
end

---Every frame.
function M.tick()
    local s = M.sys;
    local now = s.now();
    local okM, m = pcall(s.menu);
    m = okM and m or '';
    if not s.on() then
        M.closing, M.leftBe, M.underAt, M.list, M.listClosing, M.listAt = nil, nil, nil, nil, nil, nil;
        return;
    end
    if M.ownList(m, now) then return M.closeList(m, now); end
    if M.list then log('cmdmenu: its list closed'); end
    M.list, M.listClosing = nil, nil;
    if m == M.MENU then M.underAt = now; end
    if m ~= M.MENU then
        if M.closing or M.leftBe then log('cmdmenu: closed'); end
        M.closing, M.leftBe = nil, nil;
        return;
    end
    local okE, engaged = pcall(s.engaged);
    if okE and engaged == true then
        if M.leftBe ~= 'fight' then log('cmdmenu: up while you fight: left be (hidden)'); end
        M.closing, M.leftBe = nil, 'fight';
        return;
    end
    if M.leftBe == 'stuck' then return; end
    if M.leftBe == 'fight' then
        M.leftBe = nil;   -- the fight over, the menu still up: closed now
        log('cmdmenu: the fight over, the command menu still up: closing it');
    end
    if not M.closing then
        M.closing = { t = now - M.RETRY - 1, tries = 0 };
        log("cmdmenu: the game's command menu opened: closing it");
    end
    local c = M.closing;
    if c.tries >= M.TRIES then
        log("cmdmenu: won't close (an attack asked for, not taken up?): left be; Esc disengages");
        M.closing, M.leftBe = nil, 'stuck';
    elseif now - c.t >= M.RETRY and s.front() and not s.busy() then
        c.t = now;
        local ok, err = pcall(s.esc);
        if ok then
            c.tries = c.tries + 1;
        elseif not c.refused then
            c.refused = true;   -- a XIHQ text box has the keyboard: no try, sent once typing is done
            log('cmdmenu: Esc: %s (waiting)', tostring(err));
        end
    end
end

---A list of the command menu's up (opened from it, unseen, for a key the game took): an Esc, a few tries, back to
---the menu (closed in turn, or left be while you fight). Fighting or not.
function M.closeList(m, now)
    local s = M.sys;
    if M.list ~= m then
        M.list, M.listClosing = m, { t = now - M.RETRY - 1, tries = 0 };
        log("cmdmenu: its list %s opened (a key the game took): closing it", m);
    end
    local c = M.listClosing;
    if not c.gaveUp then M.listAt = now; end
    if c.tries >= M.TRIES then
        if not c.gaveUp then c.gaveUp = true; log("cmdmenu: its list %s won't close: left be", m); end
        return;
    end
    if now - c.t >= M.RETRY and s.front() and not s.busy() then
        c.t = now;
        local ok = pcall(s.esc);
        if ok then c.tries = c.tries + 1; end
    end
end

return M;
