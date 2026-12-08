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
--]]

local debug = require('lib.debug');

local M = {};
M.MENU = 'playermo';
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
    if not s.on() then M.closing, M.leftBe = nil, nil; return; end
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

return M;
