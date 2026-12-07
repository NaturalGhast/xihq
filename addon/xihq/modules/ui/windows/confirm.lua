--[[
* XIHQ - the game's Yes / No questions in XIHQ's box: the question, Yes and No (the one the game's cursor
* is on marked), an X (No). Up/Down, Enter and Esc still work as in the game's own box.
* What it shows and how it answers: modules/ui/confirm.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local confirm = require('modules.ui.confirm');

local M = { wm = nil };

M.W, M.BW, M.BH, M.GAP, M.SIZE, M.LINE = 520, 120, 30, 22, 18, 24;   -- at 1080p

local quiet = false;   -- closing it ourselves (answered, or the game's box went): not a No

---How tall the box is for this many lines of question (1080p).
function M.height(lines) return 24 + 16 + math.max(1, lines) * M.LINE + 22 + M.BH; end

local function lines(text)
    local s = theme.s or 1;
    return W.wrap(text or '', (M.W - 48) * s, M.SIZE);
end

---Up, in the middle of the screen, as tall as the question needs.
function M.show()
    local wm = M.wm;
    if not wm or not confirm.q then return; end
    local st = wm.state('confirm');
    local s = theme.s or 1;
    st.h = M.height(#lines(confirm.q.text));
    if wm.isOpen('confirm') then return; end
    local io = imgui.GetIO();
    if io and io.DisplaySize and io.DisplaySize.x > 0 then
        st.x = math.floor((io.DisplaySize.x - M.W * s) / 2);
        st.y = math.floor(io.DisplaySize.y * 0.40 - st.h * s / 2);
    end
    wm.open('confirm');
end

function M.hide()
    if not M.wm then return; end
    quiet = true;
    pcall(M.wm.close, 'confirm');
    quiet = false;
end

local function draw(win)
    local q = confirm.q;
    if not q then return; end
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local y = win.y;
    for _, l in ipairs(lines(q.text)) do
        W.text(dl, win.x + 4 * s, y, l, theme.C.text, M.SIZE);
        y = y + M.LINE * s;
    end
    local bw, bh, gap = M.BW * s, M.BH * s, M.GAP * s;
    local bx = win.x + (win.w - 2 * bw - gap) / 2;
    local by = win.y + win.h - bh;
    for i, b in ipairs({ { 'Yes', true, confirm.YES }, { 'No', false, confirm.NO } }) do
        local x = bx + (i - 1) * (bw + gap);
        imgui.SetCursorScreenPos({ x, by });
        if W.button('##cf_' .. b[1], b[1], bw, bh) then confirm.answer(b[2]); end
        if q.cursor == b[3] then   -- where the game's cursor is: Enter picks it
            dl:AddRect({ x - 2 * s, by - 2 * s }, { x + bw + 2 * s, by + bh + 2 * s }, theme.u32(theme.C.accent), bh / 2, 0, 1.5 * s);
        end
    end
end

M.def = {
    id = 'confirm', title = 'Confirm', w = M.W, h = M.height(1), x = 0.36, y = 0.35, resizable = false,
    chrome = require('modules.ui.windows.logout').chrome, draw = draw,
    visible = function () return confirm.q ~= nil; end,
    -- the X: No (Esc goes to the game's own box first, which answers as it would)
    onClose = function () if not quiet and confirm.q then confirm.answer(false); end end,
};

---Wires the box to the game's questions.
function M.init(wm)
    M.wm = wm;
    confirm.onOpen, confirm.onClose = M.show, M.hide;
end

return M;
