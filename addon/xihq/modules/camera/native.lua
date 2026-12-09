--[[
* XIHQ - the game's own mouse camera, off while XIHQ is on (classic mode keeps it).
*
*   - Its drag-to-spin starts on a right press the game sees. With XIHQ on no right press reaches the game in
*     the field: its press (and a double click's second, WM_RBUTTONDBLCLK, which the game takes as a press) is
*     kept (M.keepRight). A game menu or an event up keeps the game's (a right click there cancels); so do
*     XIHQ's windows under the cursor (blocked, ImGui wouldn't get it either).
*   - Its Screen Edge Panning (Config > Mouse/Cam., setting 143) turns the camera while the cursor is at the
*     screen's edge: kept off while XIHQ is on, put back as it was when XIHQ goes off (M.tick, M.restore).
*     What it was is kept in camera.edge_pan_was, so a crash or a reload doesn't lose it.
*
* (0.9.2.1: a right double click got to the game as a press while its release was kept as one with no press,
* so the game stayed in its drag-to-spin and the camera spun.)
--]]

local debug = require('lib.debug');

local M = {};

M.EDGE_PAN = 143;   -- the game's Config > Mouse/Cam. > Screen Edge Panning (0 off, 1 on)
M.CHECK = 2;        -- seconds between looks at it

local WM_RBUTTONDOWN, WM_RBUTTONDBLCLK = 0x204, 0x206;

-- seams (tests replace them)
M.sys = {
    config = function () return require('modules.ui.gameconfig'); end,
    now = os.clock,
    -- not on the game window's thread (Ashita unloads on its command thread)
    offThread = function () return require('modules.ui.cursor').sys.windowThread() ~= true; end,
    -- a call made on the game window's thread with the cursor's give-back (lib/cursorback), fallback() if not
    owe = function (f, x, y, fallback) require('lib.cursorback').owe(f, x, y, fallback); end,
};

---Whether a mouse message is a right press (a double click's second too).
function M.rightPress(msg) return msg == WM_RBUTTONDOWN or msg == WM_RBUTTONDBLCLK; end

---A right press still going to the game (no part of XIHQ took it) is kept from it when XIHQ is on (on) and the
---game has no menu or event up (field). True when kept.
function M.keepRight(e, on, field)
    if not on or e.blocked or not M.rightPress(e.message) or not field then return false; end
    e.blocked = true;
    debug.log('camera: a right press kept from the game (its drag-to-spin is off with XIHQ on)');
    return true;
end

local nextLook = 0;

---Every frame while XIHQ is on and you're in the world: the game's edge panning kept off. s: camera settings.
---True when it was turned off now (the settings changed: save them).
function M.tick(s, now)
    now = now or M.sys.now();
    if now < nextLook then return false; end
    nextLook = now + M.CHECK;
    local ok, gc = pcall(M.sys.config);
    if not ok or not gc then return false; end
    local v = gc.get(M.EDGE_PAN);
    if v ~= 1 then return false; end
    if not gc.set(M.EDGE_PAN, 0) then return false; end
    s.edge_pan_was = 1;
    debug.log("camera: the game's screen edge panning off while XIHQ is on");
    return true;
end

---XIHQ off (classic mode) or unloading: the game's edge panning back as it was. True when the settings changed.
---Off the game's thread (unload), the setting is made there, with the cursor given back (lib/cursorback): its
---callbacks act on the game's state, and run from Ashita's thread the cursor was gone after (retail, 2026-12-09).
function M.restore(s)
    nextLook = 0;
    if rawget(s, 'edge_pan_was') ~= 1 then return false; end
    local ok, gc = pcall(M.sys.config);
    local function here()
        if ok and gc and gc.set(M.EDGE_PAN, 1) then debug.log("camera: the game's screen edge panning back on"); end
    end
    local okT, off = pcall(M.sys.offThread);
    local at = (okT and off and ok and gc and gc.setAddress) and gc.setAddress() or nil;
    if at then
        M.sys.owe(at, M.EDGE_PAN, 1, here);
        debug.log("camera: the game's screen edge panning back on, on the game's thread");
    else
        here();
    end
    s.edge_pan_was = 0;
    return true;
end

return M;
