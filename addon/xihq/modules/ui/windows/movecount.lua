--[[
* XIHQ - how many of a stack to move to another bag (the Inventory's "Move to"), or to split off into a new stack
* ("Split"): a bar to drag, - and +, 1 / Half / All (a split: up to one fewer than the stack), then Move or Split.
* The move itself: modules/ui/bagmove. Drop mode (the right-click "Drop..."): the same bar, or just a confirm for a
* single item; the drop itself: modules/ui/dropitem.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local move  = require('modules.ui.bagmove');

local M = { wm = nil, it = nil, to = nil, n = 1, note = nil, split = false, drop = false };

---Asks how many of it to move to bag `to`.
function M.ask(it, to)
    M.it, M.to, M.n, M.note, M.split, M.drop = it, to, it.count or 1, nil, false, false;
    if M.wm then M.wm.open('movecount'); end
end

---Asks how many of it to split off into a new stack in its bag (half to start).
function M.askSplit(it)
    M.it, M.to, M.note, M.split, M.drop = it, it.bag, nil, true, false;
    M.n = math.max(1, math.floor((it.count or 2) / 2));
    if M.wm then M.wm.open('movecount'); end
end

---Asks to drop it: how many of a stack (one to start), or to confirm a single item.
function M.askDrop(it)
    M.it, M.to, M.n, M.note, M.split, M.drop, M.waiting = it, nil, 1, nil, false, true, false;
    if M.wm then M.wm.open('movecount'); end
end

local function close() M.it = nil; if M.wm then pcall(M.wm.close, 'movecount'); end end

---The count bar: drag (or click) along it to set n, 1..max.
local function bar(dl, x, y, w, max)
    local s = theme.s;
    local h = 18 * s;
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover, down = W.hit('##mvbar', w, h);
    if down and max > 1 then
        local mx = imgui.GetMousePos();
        if type(mx) == 'table' then mx = mx.x or mx[1]; end
        local f = math.max(0, math.min(1, (mx - x) / w));
        M.n = math.max(1, math.min(max, math.floor(1 + f * (max - 1) + 0.5)));
    end
    local cy = y + h / 2;
    dl:AddRectFilled({ x, cy - 3 * s }, { x + w, cy + 3 * s }, theme.u32({ 0, 0, 0 }, 0.55), 3 * s);
    local f = max > 1 and (M.n - 1) / (max - 1) or 1;
    dl:AddRectFilled({ x, cy - 3 * s }, { x + w * f, cy + 3 * s }, theme.u32(theme.C.accent, 0.85), 3 * s);
    dl:AddCircleFilled({ x + w * f, cy }, 7 * s, theme.u32((hover or down) and theme.C.title or theme.C.gold), 16);
end

local function draw(win)
    local it = M.it;
    if not it then return; end
    if not M.waiting then   -- the slot read again each frame: another item there now (or none) closes this
        local now = move.live(it);
        if not now then close(); return; end
        if now ~= it then it = now; M.it = now; end
    end
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x, win.y, win.w;
    local max = (it.count or 1) - (M.split and 1 or 0);
    if max < 1 then close(); return; end
    M.n = math.max(1, math.min(max, M.n or max));
    -- the item and where it goes
    local icon = gfx.item(it.id);
    theme.slot(dl, x, y, x + 32 * s, y + 32 * s, icon, false);
    W.text(dl, x + 40 * s, y, it.name or '', theme.C.title, 15);
    W.text(dl, x + 40 * s, y + 18 * s, M.drop and 'Drop it?' or M.split and ('A new stack, of %d'):format(it.count or 1)
        or ('To ' .. require('modules.ui.game').bagName(M.to)), M.drop and theme.C.orange or theme.C.dim, 13);
    local cy = y + 44 * s;
    if M.waiting then   -- the part is split off; dropped when it shows in the bag
        local done, why = require('modules.ui.dropitem').poll();
        if done ~= nil then
            M.waiting = false;
            if done then close(); return; end
            M.note = why;
        else
            W.text(dl, x, cy, 'Splitting...', theme.C.dim, 13);
            return;
        end
    end
    if not (M.drop and max == 1) then   -- (one item to drop: just the confirm)
        imgui.SetCursorScreenPos({ x, cy });
        local d = W.stepper('##mvstep', ('%d / %d'):format(M.n, max), w);
        if d ~= 0 then M.n = math.max(1, math.min(max, M.n + d)); end
        cy = cy + 34 * s;
        bar(dl, x + 8 * s, cy, w - 16 * s, max);
        cy = cy + 28 * s;
        local bw = (w - 12 * s) / 3;
        for k, q in ipairs({ { '1', 1 }, { 'Half', math.max(1, math.floor(max / 2)) }, { M.split and tostring(max) or 'All', max } }) do
            imgui.SetCursorScreenPos({ x + (k - 1) * (bw + 6 * s), cy });
            if W.button('##mvq' .. k, q[1], bw, 24 * s) then M.n = q[2]; end
        end
        cy = cy + 34 * s;
    end
    if M.note then W.text(dl, x, cy - 4 * s, M.note, theme.C.orange, 13); end
    local fy = win.y + win.h - 30 * s;
    local hw = (w - 8 * s) / 2;
    imgui.SetCursorScreenPos({ x, fy });
    if W.button('##mvgo', M.drop and 'Drop' or M.split and 'Split' or 'Move', hw, 28 * s) then
        local ok, why;
        if M.drop then
            ok, why = require('modules.ui.dropitem').start(it, M.n);
            if ok and why == 'split' then M.waiting, M.note, ok = true, nil, nil; end   -- (part of a stack: split off first)
        elseif M.split then ok, why = move.split(it, M.n); else ok, why = move.move(it, M.to, M.n); end
        if ok then close(); elseif not M.waiting then M.note = why; end
    end
    imgui.SetCursorScreenPos({ x + hw + 8 * s, fy });
    if W.button('##mvno', 'Cancel', hw, 28 * s) then close(); end
end

M.def = { id = 'movecount', title = 'Move', w = 300, h = 250, x = 0.45, y = 0.40, draw = draw,
    titleText = function () return M.drop and 'Drop' or M.split and 'Split' or 'Move'; end,
    visible = function () return M.it ~= nil; end,
    onClose = function () M.it = nil; end };

function M.init(wm) M.wm = wm; end

return M;
