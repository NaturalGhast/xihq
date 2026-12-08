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
};

M.closing, M.gaveUp = nil, nil;

local function log(...) if debug.on then debug.log(...); end end

---Whether XIHQ keeps an Enter (or numpad Enter) from the game. act: XIHQ's own Enter on a target
---(interact.enter, true when it acted); on: XIHQ on; menu, target, kind: the game's focused menu, your target
---and what it is. With XIHQ on an Enter that would open the command menu is kept: with nothing targeted, on
---the command menu itself (hidden: its choice would be made unseen), on anyone but an NPC (talking to one, or
---opening a door, stays the game's). Any other game menu with the focus has its Enter. own: whether the game
---has a target of its own with no index (a Mog House's door: its Enter is the door's "Heading outside?").
function M.enterTaken(act, on, menu, target, kind, own)
    local okA, took = pcall(act);
    if okA and took then return true; end
    if not on then return false; end
    local okM, m = pcall(menu);
    m = okM and m or '';
    if m == M.MENU then return true; end
    if m ~= '' then return false; end
    if own then
        local okO, o = pcall(own);
        if okO and o == true then return false; end
    end
    local okT, idx = pcall(target);
    if not okT or not idx or idx == 0 then return true; end
    local okK, k = pcall(kind, idx);
    return not (okK and k == 'npc');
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
