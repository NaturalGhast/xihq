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
*     then it waits, no try counted). A few tries, 0.3 s apart; a menu that won't close is tried again later.
*   - Classic mode (XIHQ off) leaves the game's menu as it is.
*   - While you fight it is left be (hidden): the game keeps it up until you disengage, and Esc doesn't close it
*     (in game: three Escs every 10 s, all the fight long).
--]]

local debug = require('lib.debug');

local M = {};
M.MENU = 'playermo';
M.RETRY, M.TRIES, M.WAIT, M.AGAIN = 0.3, 3, 15, 10;   -- Esc every RETRY s, TRIES at most; WAIT s for typing;
                                                      -- one that wouldn't close: tried again after AGAIN s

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

M.closing, M.gaveUp = nil, nil;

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
    if not s.on() then M.closing, M.gaveUp = nil, nil; return; end
    if m ~= M.MENU then
        if M.closing then log('cmdmenu: closed'); end
        M.closing, M.gaveUp = nil, nil;
        return;
    end
    local okE, engaged = pcall(s.engaged);
    if okE and engaged == true then
        if M.closing ~= 'fight' then log('cmdmenu: up while you fight: left be (hidden)'); end
        M.closing, M.gaveUp = 'fight', nil;
        return;
    end
    if M.closing == 'fight' then M.closing = nil; end
    if M.gaveUp and now - M.gaveUp < M.AGAIN then return; end
    if not M.closing then
        M.closing, M.gaveUp = { t = now - M.RETRY - 1, tries = 0, since = now }, nil;
        log('cmdmenu: the game\'s command menu opened: closing it');
    end
    local c = M.closing;
    if c.tries >= M.TRIES or now - c.since > M.WAIT then
        log('cmdmenu: would not close (tried again in %d s)', M.AGAIN);
        M.closing, M.gaveUp = nil, now;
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
