--[[
* XIHQ - K.O.: XIHQ's box in place of the game's ("dead": the time left and Back to Home Point, with its help
* line across the top). The time left to be raised, and Return to Home Point, which asks the game's own
* "Return to Home Point?" (answered in XIHQ's Yes / No box, modules/ui/confirm).
*
* Return to Home Point presses Enter for the game's K.O. menu, as the player would there (it has the one
* button); only while that menu has the game's focus. The time: the server gives an hour from the moment you
* fall; XIHQ counts it from when it saw you fall (loaded while K.O.: not known, not shown).
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local debug = require('lib.debug');

local M = { wm = nil, enabled = false, fellAt = nil, wasDead = false };

M.MENU = 'dead';          -- the game's K.O. menu
M.LIMIT = 3600;           -- seconds to be raised in, from the fall
M.STATUS_DEAD = { [2] = true, [3] = true };   -- the player's status while K.O.
local DIK_RETURN = 0x1C;

-- Seams (the game, for tests).
M.now = function () return os.time(); end
M.open = function () local o = require('modules.ui.windows.talk').openNames; return o ~= nil and o[M.MENU] == true; end
M.focus = function () return require('lib.gamestate').menu(); end
M.status = function ()
    local mm = AshitaCore:GetMemoryManager();
    local idx = mm:GetParty():GetMemberTargetIndex(0);
    return mm:GetEntity():GetStatus(idx);
end
M.tap = function () end   -- set by XIHQ: (dik, polls) presses a key for the game

---Whether XIHQ's K.O. box is up (and the game's not drawn): XIHQ on, the game's K.O. menu open.
function M.up()
    return M.enabled == true and M.open();
end

---Each frame: notes the fall, and puts the box up or away.
function M.tick()
    local okS, st = pcall(M.status);
    local dead = okS and M.STATUS_DEAD[st] == true;
    if dead and not M.wasDead then
        -- seen falling now (not on loading while K.O.: then the time isn't known)
        if M.seen then M.fellAt = M.now(); debug.log('ko: fell (status %s)', tostring(st)); end
    elseif not dead and M.wasDead then
        M.fellAt = nil;
        debug.log('ko: up again');
    end
    if okS then M.wasDead, M.seen = dead, true; end
    local want = M.up();
    if M.wm then
        local isOpen = M.wm.isOpen('ko');
        if want and not isOpen then M.show();
        elseif not want and isOpen then M.wm.close('ko'); end
    end
end

---The time left to be raised, as m:ss (nil when not known).
function M.left()
    if not M.fellAt then return nil; end
    local s = math.max(0, M.LIMIT - (M.now() - M.fellAt));
    return ('%d:%02d'):format(math.floor(s / 60), s % 60);
end

---Return to Home Point: Enter for the game's K.O. menu, which asks "Return to Home Point?". False when that
---menu doesn't have the focus (something else would get the Enter).
function M.home()
    local ok, f = pcall(M.focus);
    if not ok or f ~= M.MENU then
        debug.log('ko: Return to Home Point: the game\'s focus is "%s", not its K.O. menu: no key sent', tostring(f));
        return false;
    end
    M.tap(DIK_RETURN, 2);
    debug.log('ko: Return to Home Point: Enter for the game\'s K.O. menu');
    return true;
end

-- ---------------------------------------------------------------- the box

function M.show()
    local wm = M.wm;
    if not wm then return; end
    local st = wm.state('ko');
    local io = imgui.GetIO();
    local s = theme.s or 1;
    if io and io.DisplaySize and io.DisplaySize.x > 0 then
        st.x = math.floor((io.DisplaySize.x - M.def.w * s) / 2);
        st.y = math.floor(io.DisplaySize.y * 0.16);
    end
    wm.open('ko');
end

M.TEXT = 'Wait to be raised, or return to your home point.';

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local cx = win.x + win.w / 2;
    W.textCentre(dl, cx, win.y, 'K.O.', theme.C.text, 20);
    W.textCentre(dl, cx, win.y + 30 * s, M.TEXT, theme.C.dim, 14);
    local left = M.left();
    if left then W.textCentre(dl, cx, win.y + 52 * s, 'Time left  ' .. left, theme.C.orange, 18, 'ko_left'); end
    local bw, bh = 220 * s, 30 * s;
    imgui.SetCursorScreenPos({ cx - bw / 2, win.y + win.h - bh });
    if W.button('##ko_home', 'Return to Home Point', bw, bh) then M.home(); end
end

M.def = {
    id = 'ko', title = 'K.O.', w = 420, h = 130, x = 0.39, y = 0.16, resizable = false,
    chrome = {
        noTitle = true,
        title = 24,                     -- the strip it's dragged by
        inset = { 24, 18, 24, 16 },
        frame = function (dl, x0, y0, x1, y1) theme.panel(dl, x0, y0, x1, y1); return true; end,
    },
    draw = draw,
    fixed = true,   -- no X, not closed by Esc: it goes when you're raised or back home
    visible = function () return M.up(); end,
};

function M.init(wm)
    M.wm = wm;
end

return M;
