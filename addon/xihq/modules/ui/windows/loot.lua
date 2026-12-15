--[[
* XIHQ - the Treasure Pool: what's in the pool, oldest first, each with its icon (its tooltip on hover), the time
* it has left, your lot and the best lot so far; Lot and Pass on each, Lot All and Pass All under them. A HUD
* element (moved and sized in HUD Layout), shown while the pool has something. It opens by itself when something drops (unless
* that's turned off: then it stays a one-line notice, clicked to open), and its title bar folds it back to that.
* The pool and the clicks are modules/ui/loot's; the game prints the results in chat.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local items = require('modules.ui.windows.itemtip');
local loot  = require('modules.ui.loot');

local M = { S = nil };
local V = { open = false, gen = 0 };   -- open: the list shown (else the one-line notice); gen: its ImGui window
M.V = V;

M.W, M.HEAD, M.ROW, M.FOOT = 400, 30, 41, 34;
M.ICON, M.BTN_W, M.BTN_H = 34, 54, 22;
M.NOTE_FOR = 5;

---With XIHQ on, and its window wanted on a drop (settings.ui.loot_open, on unless turned off).
function M.autoOpen()
    local S = M.S;
    return S ~= nil and S.enabled == true and rawget(S, 'loot_open') ~= false;
end

function M.height()
    if not V.open then return M.HEAD; end
    return M.HEAD + math.max(1, loot.count()) * M.ROW + M.FOOT;
end

local function shorten(text, w, size)
    if W.measure(text, size) <= w then return text; end
    local n = #text;
    while n > 1 and W.measure(text:sub(1, n) .. '…', size) > w do n = n - 1; end
    return text:sub(1, n) .. '…';
end

local function itemName(id)
    local r = game.itemRes(id);
    return r and game.text(r.Name) or ('Item ' .. id), r;
end

-- who lotted and passed, for the tooltip
local function lotsNote(it)
    local parts = {};
    for name, lot in pairs(it.who or {}) do
        parts[#parts + 1] = lot == loot.PASSED and (name .. ' passed') or (name .. ' ' .. lot);
    end
    table.sort(parts);
    return #parts > 0 and ('Lots: ' .. table.concat(parts, ', ')) or nil;
end

local function fmtLeft(t) return t and W.fmtTime(t) or '—'; end
local function urgent(t) return t ~= nil and t < 60; end

local function header(dl, x, y, w)
    local s = theme.s;
    local h = M.HEAD * s;
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover = W.hit('##loothead', w, h);
    if hover then dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.hover), 6 * s); end
    if imgui.IsItemClicked(0) then V.open = not V.open; end
    -- a fold mark: down when open, right when folded
    local cx, cy, r = x + 14 * s, y + h / 2, 5 * s;
    local col = theme.u32(theme.C.accent);
    if V.open then dl:AddTriangleFilled({ cx - r, cy - r * 0.5 }, { cx + r, cy - r * 0.5 }, { cx, cy + r * 0.6 }, col);
    else dl:AddTriangleFilled({ cx - r * 0.5, cy - r }, { cx - r * 0.5, cy + r }, { cx + r * 0.6, cy }, col); end
    W.text(dl, x + 26 * s, y + 6 * s, 'Treasure Pool', theme.C.title, 15);
    local n = loot.count();
    local right = x + w - 10 * s;
    W.counter(dl, right, y + 6 * s, ('%d/%d'):format(n, loot.SLOTS), 14);
    if not V.open and n > 0 then
        -- folded: the soonest to go
        local soon;
        for _, it in ipairs(loot.list()) do
            local t = loot.left(it);
            if t and (not soon or t < soon) then soon = t; end
        end
        if soon then
            local tx = right - W.measure('10/10', 14, 'counter') - 14 * s;
            W.textRight(dl, tx, y + 7 * s, fmtLeft(soon), urgent(soon) and theme.C.orange or theme.C.dim, 13, 'number');
        end
    end
    if hover then W.tip({ { V.open and 'Click: fold' or 'Click: open', theme.C.dim } }); end
    return y + h;
end

local function row(dl, it, x, y, w, now, out, me)
    local s = theme.s;
    local pad = 8 * s;
    local icon = M.ICON * s;
    local name, r = itemName(it.id);
    -- the icon, with the item's tooltip
    imgui.SetCursorScreenPos({ x + pad, y + (M.ROW * s - icon) / 2 });
    local hover = W.slot('##lootic' .. it.slot, icon, gfx.item(it.id), { count = it.count });
    if hover and r then
        items.tip(r, { count = it.count, note = lotsNote(it) });
    end
    -- the buttons on the right
    local bw, bh = M.BTN_W * s, M.BTN_H * s;
    local bx = x + w - pad - 2 * bw - 6 * s;
    local by = y + (M.ROW * s - bh) / 2;
    local canLot, whyNot = loot.canLot(it);
    imgui.SetCursorScreenPos({ bx, by });
    if W.button('##lootlot' .. it.slot, 'Lot', bw, bh, not canLot) then loot.lot(it.slot); end
    if whyNot and imgui.IsItemHovered() then W.tip({ { whyNot, theme.C.dim } }); end
    imgui.SetCursorScreenPos({ bx + bw + 6 * s, by });
    if W.button('##lootpass' .. it.slot, 'Pass', bw, bh, not loot.canPass(it)) then loot.pass(it.slot); end
    -- the name, the time bar, the lots
    local tx = x + pad + icon + 10 * s;
    local tw = bx - 10 * s - tx;
    W.text(dl, tx, y + 2 * s, shorten(name, tw, 14), theme.C.title, 14);
    local left = loot.left(it, now);
    local going = out == it;
    local timeCol = (going or urgent(left)) and theme.C.orange or theme.C.dim;
    local tt = fmtLeft(left);
    local tsw = W.measure('0:00', 12, 'number') + 4 * s;
    local barW = tw - tsw - 6 * s;
    local barY = y + 21 * s;
    dl:AddRectFilled({ tx, barY }, { tx + barW, barY + 4 * s }, theme.u32({ 0, 0, 0 }, 0.5), 2 * s);
    if left then
        local frac = math.max(0, math.min(1, left / loot.LIFE));
        dl:AddRectFilled({ tx, barY }, { tx + barW * frac, barY + 4 * s }, theme.u32(going and theme.C.orange or theme.C.gold), 2 * s);
    end
    W.textRight(dl, tx + tw, barY - 6 * s, tt, timeCol, 12, 'number');
    -- yours, then the best (or that it goes on the next drop)
    local ly = y + 27 * s;
    local mine, mineCol;
    if it.mine == loot.PASSED then mine, mineCol = 'Passed', theme.C.dim;
    elseif it.mine then mine, mineCol = 'Lot ' .. it.mine, theme.C.good;
    elseif it.asked then mine, mineCol = '…', theme.C.dim;
    end
    local lx = tx;
    if mine then
        W.text(dl, lx, ly, mine, mineCol, 12);
        lx = lx + W.measure(mine, 12) + 10 * s;
    end
    local best;
    if going then best = 'Out on next drop';
    elseif it.best and it.bestName and it.bestName ~= '' then
        best = ('Best: %s %d'):format(it.bestName, it.best);
    end
    if best then
        local col = going and theme.C.orange or ((it.bestId and it.bestId ~= 0 and it.bestId == me) and theme.C.good or theme.C.text);
        W.text(dl, lx, ly, shorten(best, tx + tw - lx, 12), col, 12);
    end
    return y + M.ROW * s;
end

local function draw(win)
    local s = win.s;
    local dl = win.dl or imgui.GetWindowDrawList();
    -- solid under the panel: nothing beneath shows through
    dl:AddRectFilled({ win.x + 2 * s, win.y + 2 * s }, { win.x + win.w - 2 * s, win.y + win.h - 2 * s },
        theme.u32(theme.C.bgDark, 0.97), 6 * s);
    theme.panel(dl, win.x, win.y, win.x + win.w, win.y + win.h);
    local y = header(dl, win.x, win.y, win.w);
    if not V.open then return; end
    theme.rule(dl, win.x + 8 * s, win.x + win.w - 8 * s, y);
    local now = loot.now();
    local out = loot.nextOut();
    local okMe, me = pcall(loot.myId);
    for _, it in ipairs(loot.list()) do
        y = row(dl, it, win.x, y, win.w, now, out, okMe and me or 0);
    end
    -- Lot All and Pass All, and why a click did nothing
    local fy = win.y + win.h - M.FOOT * s;
    theme.rule(dl, win.x + 8 * s, win.x + win.w - 8 * s, fy);
    local bw, bh = 96 * s, M.BTN_H * s;
    local by = fy + (M.FOOT * s - bh) / 2;
    imgui.SetCursorScreenPos({ win.x + win.w - 8 * s - 2 * bw - 6 * s, by });
    if W.button('##lootlotall', 'Lot All', bw, bh, loot.lottable() == 0) then loot.lotAll(); end
    imgui.SetCursorScreenPos({ win.x + win.w - 8 * s - bw, by });
    if W.button('##lootpassall', 'Pass All', bw, bh, loot.undecided() == 0) then loot.passAll(); end
    local note = loot.note;
    if note and loot.now() - note.t < M.NOTE_FOR then
        W.text(dl, win.x + 10 * s, fy + 9 * s, note.text, note.bad and theme.C.orange or theme.C.dim, 13);
    end
end

M.def = {
    id = 'loot', label = 'Treasure Pool', hud = true, w = M.W, h = M.HEAD,
    -- under the Duty Tracker, or the minimap (its zone and clock lines too) when that isn't showing; right edges
    -- lined up
    x = 0.985, anchorX = 1, y = 0.37, anchorY = 0,
    below = { { id = 'duty', gap = 12 }, { id = 'minimap', gap = 12 } },
    -- a click brings it in front of what covers it (another add-on's window)
    raise = true,
    height = M.height,
    draw = draw,
    visible = function () return loot.count() > 0; end,
    -- Esc folds it (the list goes; the line stays)
    escape = function () if V.open then V.open = false; return true; end return false; end,
    -- above the HUD: a new ImGui window each time something drops
    imguiId = function () return 'loot' .. V.gen; end,
};

local function toFront() V.gen = V.gen + 1; end

---settings: XIHQ's ui settings. A drop opens the list (unless turned off); the pool emptied folds it again.
function M.init(settings)
    M.S = settings;
    loot.onDrop = function () toFront(); if M.autoOpen() then V.open = true; end end
    -- the game's own pool came up anyway (closed): XIHQ's list instead
    loot.onNative = function () toFront(); V.open = true; end
end

---Every frame: an empty pool folds the list, so the next drop follows the setting.
function M.tick()
    if V.open and loot.count() == 0 then V.open = false; end
end

return M;
