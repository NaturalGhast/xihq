--[[
* XIHQ - a party or alliance invite, in the Yes / No box's look (windows/confirm): who asks, Accept and
* Decline. The X only puts it away: the invite waits in Party Members. What it answers: modules/ui/pinvite.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local look    = require('modules.ui.windows.confirm');
local pinvite = require('modules.ui.pinvite');

local M = { wm = nil };

M.W = 520;

---Up, in the middle of the screen.
function M.show()
    local wm = M.wm;
    if not wm or not pinvite.pending then return; end
    local st = wm.state('pinvite');
    local s = theme.s or 1;
    st.h = look.height(1);
    if wm.isOpen('pinvite') then return; end
    local io = imgui.GetIO();
    if io and io.DisplaySize and io.DisplaySize.x > 0 then
        st.x = math.floor((io.DisplaySize.x - M.W * s) / 2);
        st.y = math.floor(io.DisplaySize.y * 0.32 - st.h * s / 2);
    end
    wm.open('pinvite');
end

function M.hide()
    if not M.wm then return; end
    pcall(M.wm.close, 'pinvite');
end

local function draw(win)
    if not pinvite.pending then return; end
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    W.text(dl, win.x, win.y, pinvite.text(), look.LOOK.text, look.SIZE);
    local bw, bh, gap = look.BW * s, look.BH * s, look.GAP * s;
    local bx = win.x + (win.w - 2 * bw - gap) / 2;
    local by = win.y + win.h - bh;
    for i, b in ipairs({ { 'Accept', pinvite.accept }, { 'Decline', pinvite.decline } }) do
        local x = bx + (i - 1) * (bw + gap);
        imgui.SetCursorScreenPos({ x, by });
        local hit = imgui.InvisibleButton('##pinv_' .. b[1], { math.max(1, bw), math.max(1, bh) });
        W.navLast('##pinv_' .. b[1]);
        look.button(dl, x, by, x + bw, by + bh, b[1], imgui.IsItemHovered(), imgui.IsItemActive());
        if hit or W.padClicked(0) then b[2](); end
    end
end

M.def = {
    id = 'pinvite', title = 'Invite', w = M.W, h = look.height(1), x = 0.36, y = 0.30, resizable = false,
    chrome = {
        noTitle = true,
        title = 24,
        close = { 6, 6 },
        inset = { look.PAD, look.TOP, look.PAD, look.BOTTOM },
        frame = function (dl, x0, y0, x1, y1) return look.frame(dl, x0, y0, x1, y1); end,
        closeLook = function (...) return look.closeLook(...); end,
    },
    draw = draw,
    visible = function () return pinvite.pending ~= nil; end,
};

---Wires the box to the invites.
function M.init(wm)
    M.wm = wm;
    pinvite.onOpen, pinvite.onClose = M.show, M.hide;
end

return M;
