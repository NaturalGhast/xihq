--[[
* XIHQ - the Log Out / Exit Game box, as FFXIV's: the question, OK and Cancel, an X; once OK'd, the game's
* timer in large orange figures (17/30) with Cancel still there. No title bar; dragged by its top.
* What it follows: modules/ui/logout.
--]]

local imgui  = require('imgui');
local theme  = require('modules.ui.theme');
local W      = require('modules.ui.widgets');
local logout = require('modules.ui.logout');

local M = { wm = nil };

M.BW, M.BH, M.GAP = 120, 30, 22;   -- the buttons, at 1080p

local quiet = false;   -- closing it ourselves (the game cancelled, or it's done): not a Cancel

---The box up, in the middle of the screen (where it is, when it's already up).
function M.show()
    local wm = M.wm;
    if not wm or wm.isOpen('logout') then return; end
    local st = wm.state('logout');
    local io = imgui.GetIO();
    local s = theme.s or 1;
    if io and io.DisplaySize and io.DisplaySize.x > 0 then
        st.x = math.floor((io.DisplaySize.x - M.def.w * s) / 2);
        st.y = math.floor(io.DisplaySize.y * 0.40 - M.def.h * s / 2);
    end
    wm.open('logout');
end

function M.hide()
    if not M.wm then return; end
    quiet = true;
    pcall(M.wm.close, 'logout');
    quiet = false;
end

---A button, dimmed and dead when off.
local function button(id, label, x, y, w, h, on)
    imgui.SetCursorScreenPos({ x, y });
    if on then return W.button(id, label, w, h); end
    local dl = imgui.GetWindowDrawList();
    imgui.InvisibleButton(id, { math.max(1, w), math.max(1, h) });
    W.navLast(id);
    theme.button(dl, x, y, x + w, y + h, nil);
    local tw, th = W.measure(label, 14);
    W.text(dl, x + (w - tw) / 2, y + (h - th) / 2, label, theme.C.dim, 14);
    return false;
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    W.text(dl, win.x + 4 * s, win.y, logout.ASK[logout.kind] or logout.ASK.logout, theme.C.text, 18);
    local going = logout.phase == 'waiting' or logout.phase == 'counting';
    if going then
        local count = logout.counter();
        if count then
            W.textCentre(dl, win.x + win.w / 2, win.y + 36 * s, count, theme.C.orange, 30, 'counter');
        else   -- OK'd, the server's count not started (or none: logged out at once)
            W.textCentre(dl, win.x + win.w / 2, win.y + 44 * s, logout.waitingText(), theme.C.dim, 18);
        end
    end
    local bw, bh, gap = M.BW * s, M.BH * s, M.GAP * s;
    local bx = win.x + (win.w - 2 * bw - gap) / 2;
    local by = win.y + win.h - bh;
    if button('##lo_ok', 'OK', bx, by, bw, bh, logout.phase == 'confirm') then logout.ok(); end
    if button('##lo_cancel', 'Cancel', bx + bw + gap, by, bw, bh, true) then logout.cancel(); end
end

M.chrome = {
    noTitle = true,
    title = 30,                     -- the strip it's dragged by
    close = { 8, 8 },
    inset = { 24, 24, 24, 16 },
    frame = function (dl, x0, y0, x1, y1)
        theme.panel(dl, x0, y0, x1, y1);
        return true;
    end,
};

M.def = {
    id = 'logout', title = 'Log Out', w = 560, h = 170, x = 0.35, y = 0.32, resizable = false,
    chrome = M.chrome, draw = draw,
    visible = function () return logout.phase ~= nil; end,
    -- the X or Esc: Cancel
    onClose = function () if not quiet then logout.cancel(); end end,
};

---Wires the box to the logout it shows.
function M.init(wm)
    M.wm = wm;
    logout.show, logout.hide = M.show, M.hide;
end

return M;
