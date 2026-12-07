--[[
* XIHQ - the game's battle command menu (Switch Target / Magic / Abilities / Trust / Items / Disengage / Check),
* which the game opens on its own as you engage, however you engaged (XIHQ's Enter or right-click, a hotbar's
* attack): with XIHQ on, its hotbars and menus do all of that, so the menu is closed as it comes up.
*
*   - It is the command menu (playermo) in its fighting form. It opens in the same moment you engage (your
*     status turns to 1), next to the game's gauge (gaugewin); 4 of 4 engages in the debug log.
*   - Closed as the game closes it: with an Esc it reads as a key press (buttons.sys.keyTap, which XIHQ refuses
*     while one of its own text boxes has the keyboard: then it waits). A few tries; one opened by you (any
*     other time than engaging) is left alone, as is everything in classic mode.
--]]

local debug = require('lib.debug');

local M = {};
M.MENU = 'playermo';
M.WINDOW = 1.0;    -- seconds between engaging and the menu opening (either first) for it to be the game's own
M.RETRY, M.TRIES, M.WAIT = 0.3, 3, 15;   -- Esc every RETRY s, TRIES sent at most, given up after WAIT s

-- Seams (tests): set by XIHQ.
M.sys = {
    now = os.clock,
    on = function () return false; end,                -- XIHQ on (not classic mode)
    menu = function () return require('lib.gamestate').menu(); end,
    engaged = function () return false; end,           -- your status is "engaged"
    front = function () return true; end,              -- the game's window has the keyboard
    busy = function () return false; end,              -- something else is closing the menu already
    esc = function () error('no key tap'); end,        -- an Esc the game reads as a key press
};

M.lastMenu, M.wasEngaged, M.engagedAt, M.openedAt, M.closing = '', false, nil, nil, nil;

local function log(...) if debug.on then debug.log(...); end end

---Every frame.
function M.tick()
    local s = M.sys;
    local now = s.now();
    local okM, m = pcall(s.menu);
    m = okM and m or '';
    local okE, eng = pcall(s.engaged);
    eng = okE and eng == true;
    if eng and not M.wasEngaged then M.engagedAt = now; end
    local opened = m == M.MENU and M.lastMenu ~= M.MENU;
    if opened then M.openedAt = now; end
    local justEngaged = eng and not M.wasEngaged;
    M.wasEngaged, M.lastMenu = eng, m;

    if not s.on() then M.closing = nil; return; end
    if not M.closing and m == M.MENU and eng and (opened or justEngaged)
        and M.engagedAt and M.openedAt and math.abs(M.openedAt - M.engagedAt) <= M.WINDOW then
        M.closing = { t = now - M.RETRY - 1, tries = 0, since = now };
        log('battlemenu: the game opened its battle command menu as you engaged: closing it');
    end
    local c = M.closing;
    if not c then return; end
    if m ~= M.MENU then
        log('battlemenu: closed');
        M.closing = nil;
    elseif c.tries >= M.TRIES or now - c.since > M.WAIT then
        log('battlemenu: would not close');
        M.closing = nil;
    elseif now - c.t >= M.RETRY and s.front() and not s.busy() then
        c.t = now;
        local ok, err = pcall(s.esc);
        if ok then
            c.tries = c.tries + 1;
        elseif not c.refused then
            c.refused = true;   -- a XIHQ text box has the keyboard: no try, sent once typing is done
            log('battlemenu: Esc: %s (waiting)', tostring(err));
        end
    end
end

return M;
