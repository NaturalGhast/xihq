--[[
* XIHQ - a bag opened from the Moogle's Storage list (Mog Safe, Satchel, a Wardrobe ...), in place of the game's
* item windows: the bag on the left, your Inventory on the right. Double-click an item, right-click it, or drag it
* to the other side (or from XIHQ's Inventory window onto the bag) to move the stack across. The moves are the
* game's own item-move packets (modules/ui/moogle). Both sides show in the order picked in the footer (a view:
* modules/ui/itemsort); its Sort button merges the bag's stacks. The title bar's button shows both as lists.
--]]

local imgui  = require('imgui');
local theme  = require('modules.ui.theme');
local gfx    = require('modules.ui.gfx');
local W      = require('modules.ui.widgets');
local game   = require('modules.ui.game');
local items  = require('modules.ui.windows.itemtip');
local moogle = require('modules.ui.moogle');
local sorter = require('modules.ui.itemsort');
local itemlist = require('modules.ui.itemlist');
local bagfilter = require('modules.ui.bagfilter');

local M = { wm = nil };
M.INV = 0;
M.NOTE_FOR = 6;   -- seconds a note stays

local quiet = false;

function M.show()
    if M.wm and not M.wm.isOpen('mogstore') then M.wm.open('mogstore'); end
end

function M.hide()
    if not M.wm then return; end
    quiet = true;
    pcall(M.wm.close, 'mogstore');
    quiet = false;
end

local function say(text, bad) moogle.note = { text = text, t = moogle.now(), bad = bad }; end

---Moves a stack from one side to the other; refuses (with a note) what can't go.
function M.move(it, to, worn)
    if moogle.lookOnly then say('Look only here.', true); return; end
    if worn then say('Take it off first.', true); return; end
    if it.flags and it.flags ~= 0 then say('That item can\'t be moved now.', true); return; end
    local n, max = game.bagSize(to);
    if max == 0 then return; end
    if n >= max then say(game.bagName(to) .. ' is full.', true); return; end
    if moogle.move(it, to) then say(('%s%s'):format(it.name, (it.count or 1) > 1 and (' x' .. it.count) or ''), false); end
end

---The item at bag/index now, or nil.
function M.find(bag, index)
    for _, it in ipairs(game.bagItems(bag)) do
        if it.index == index then return it; end
    end
    return nil;
end

---Where a dragged thing would come from, for a side showing `bag`: the item and where it goes, nil when the
---drag isn't one this side takes (a drag from the same side, or no item). Bag side: Inventory items (from this
---window's Inventory side or XIHQ's Inventory window). Inventory side: this bag's items.
function M.source(d, bag)
    if not d or d.kind ~= 'item' then return nil; end
    if bag ~= M.INV then
        local g = d.gear;
        if g and g.bag == M.INV and not g.fromSlot then return M.INV, g.index, g.worn; end
    elseif d.store and d.store.bag ~= M.INV then
        return d.store.bag, d.store.index, nil;
    end
    return nil;
end

---Something let go over a side showing `bag`: moves it into that bag. True when it was one this side takes.
function M.drop(d, bag)
    local from, index, worn = M.source(d, bag);
    if not from then return false; end
    local it = M.find(from, index);
    if not it then say('That item moved.', true); return true; end
    M.move(it, bag, worn);
    return true;
end

local HOVER = bit.bor(ImGuiHoveredFlags_ChildWindows or 0, ImGuiHoveredFlags_AllowWhenBlockedByActiveItem or 0);

-- one side: a heading with its count, then the grid. Returns nothing.
local function side(dl, id, x, y, w, h, bag, to, worn, order)
    local s = theme.s;
    local n, max = game.bagSize(bag);
    local name = bag == M.INV and 'Inventory' or game.bagName(bag);
    W.text(dl, x + 2 * s, y, name, theme.C.title, 15);
    W.counter(dl, x + w - 4 * s, y - 2 * s, ('%d/%d'):format(n, max), 15);
    local gy = y + 26 * s;
    local S = M.wm and M.wm.S;
    local asList = itemlist.mode(S, 'mogstore') == 'list';
    local items_ = game.bagItems(bag);
    if asList then items_ = bagfilter.apply(items_, bagfilter.state(S, 'mogstore')); end
    local list = sorter.apply(items_, order, sorter.desc(S, 'mogstore'));
    local top = 26 * s;
    if asList then
        local hy = itemlist.header(dl, x, gy, w - 12 * s, order, sorter.desc(S, 'mogstore'),
            function (k) sorter.byColumn(S, k, M.wm and M.wm.saved, 'mogstore'); end) + 2 * s;
        top, gy = top + (hy - gy), hy;
    end
    -- an item's slot or row: drag, tooltip, double-click and right-click
    local function act(it, wslot, hover, rclick, dbl)
        if bag == M.INV then   -- as XIHQ's Inventory window drags it (hotbar, gear, NPCs take it too)
            W.dragSource({ kind = 'item', id = it.id, name = it.name, icon = gfx.item(it.id),
                gear = { bag = it.bag, index = it.index, worn = wslot } });
        else
            W.dragSource({ kind = 'item', id = it.id, name = it.name, icon = gfx.item(it.id),
                store = { bag = it.bag, index = it.index } });
        end
        if hover and not W.drag then
            items.tip(it.res, { count = it.count, bag = it.bag, index = it.index, worn = wslot ~= nil,
                hint = not moogle.lookOnly and (bag == M.INV and 'Double-click or drag: store' or 'Double-click or drag: retrieve') or nil });
        end
        if dbl then M.move(it, to, wslot); end
        if rclick and not moogle.lookOnly then
            W.openMenu(it.name, { { bag == M.INV and 'Store' or 'Retrieve', function () M.move(it, to, wslot); end } });
        end
    end
    imgui.SetCursorScreenPos({ x, gy });
    imgui.BeginChild('##ms' .. id, { w, h - top }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground);
    local ok, err = pcall(function ()
        if asList then
            if #list == 0 then W.empty(dl, x + w / 2, gy + h * 0.3, 'Empty.'); return; end
            itemlist.rows(list, w - 12 * s, function (it) return '##' .. id .. it.index; end,
                function (it)
                    local wslot = worn and worn[it.bag * 1000 + it.index];
                    return { worn = wslot ~= nil, dim = wslot ~= nil };
                end,
                function (it, hover, _, rclick, dbl) act(it, worn and worn[it.bag * 1000 + it.index], hover, rclick, dbl); end);
            return;
        end
        local size, gap = 40 * s, 5 * s;
        local pitch = size + gap;
        local per = math.max(1, math.floor((w - 12 * s + gap) / pitch));
        local cx, cy = imgui.GetCursorScreenPos();
        local slots = math.max(#list, max);
        if slots == 0 then W.empty(dl, x + w / 2, gy + h * 0.3, 'Empty.'); return; end
        for i = 1, slots do
            local r, c = math.floor((i - 1) / per), (i - 1) % per;
            imgui.SetCursorScreenPos({ cx + c * pitch, cy + r * pitch });
            local it = list[i];
            if it then
                local wslot = worn and worn[it.bag * 1000 + it.index];
                local hover, _, rclick, dbl = W.slot('##' .. id .. it.index, size, gfx.item(it.id),
                    { count = it.count, worn = wslot ~= nil, dim = wslot ~= nil });
                act(it, wslot, hover, rclick, dbl);
            elseif i <= max then
                W.slot('##' .. id .. 'e' .. i, size, nil, { draw = function (d, a, b, c2, e, hov) theme.emptySlot(d, a, b, c2, e, hov); end });
            end
        end
        imgui.SetCursorScreenPos({ cx, cy + math.ceil(slots / per) * pitch });
        imgui.Dummy({ 1, 1 });
    end);
    imgui.EndChild();
    if not ok then error(err, 0); end
    -- drag and drop: a mark on the side while it would take what's dragged; let go over it, it moves
    if moogle.lookOnly then return; end
    local box = { x, y, x + w, y + h };
    if W.drag and M.source(W.drag, bag) then
        local m = 3 * s;
        dl:AddRect({ box[1] - m, box[2] - m }, { box[3] + m, box[4] + m }, theme.u32(theme.C.accent, 0.55), 4 * s, 0, 1.5 * s);
    end
    if W.dropped and M.source(W.dropped, bag) and imgui.IsWindowHovered(HOVER) then
        local d = W.dropTarget(box);
        if d then M.drop(d, bag); end
    end
end

local function draw(win)
    local bag = moogle.bag;
    if not bag then return; end
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local foot = 34 * s;
    local S = M.wm and M.wm.S;
    local order = sorter.order(S, 'mogstore');
    local gap = 18 * s;
    local half = (win.w - gap) / 2;
    -- as lists: the filters (the Auction House's, a search too) over both sides
    local top = win.y;
    if itemlist.mode(S, 'mogstore') == 'list' then
        top = bagfilter.bar(dl, 'mogstore', win.x, win.y, win.w, S, M.wm and M.wm.saved, { search = true }) + 10 * s;
    end
    local h = win.h - foot - (top - win.y);
    local worn = game.equippedSet();
    side(dl, 'b', win.x, top, half, h, bag, M.INV, nil, order);
    side(dl, 'i', win.x + half + gap, top, half, h, M.INV, bag, worn, order);
    dl:AddLine({ win.x + half + gap / 2, top }, { win.x + half + gap / 2, top + h }, theme.u32(theme.C.rule), 1 * s);
    local fy = win.y + win.h - foot + 6 * s;
    theme.rule(dl, win.x, win.x + win.w, fy - 4 * s);
    local dw, dgap, bw = sorter.width();
    sorter.control('ms', win.x + win.w - dw - dgap - bw - 2 * s, fy - 1 * s, 26 * s, bag, S, M.wm and M.wm.saved, 'mogstore');
    -- Grid / List, left of the order (the pad reaches it)
    local vw = W.measure(itemlist.mode(S, 'mogstore') == 'grid' and 'List' or 'Grid', 13) + 30 * s;
    itemlist.footerButton(dl, 'mogstore', win.x + win.w - dw - dgap - bw - 2 * s - vw - 10 * s, fy + 1 * s, S, M.wm and M.wm.saved);
    local note = moogle.note;
    if note and moogle.now() - note.t < M.NOTE_FOR then
        W.text(dl, win.x + 2 * s, fy + 2 * s, note.text, note.bad and theme.C.orange or theme.C.dim, 13);
    elseif moogle.lookOnly then
        W.text(dl, win.x + 2 * s, fy + 2 * s, 'Look only.', theme.C.dim, 13);
    end
end

M.def = {
    id = 'mogstore', title = 'Storage', w = 760, h = 520, x = 0.40, y = 0.20, resizable = true, minW = 560, minH = 360,
    titleText = function () return moogle.bag and game.bagName(moogle.bag) or 'Storage'; end,
    draw = draw,
    visible = function () return moogle.bag ~= nil and moogle.at ~= nil; end,
    -- the X: back to the Storage list
    onClose = function () if not quiet then moogle.closeBag(); end end,
    titleButtons = itemlist.titleButton('mogstore', function () return M.wm and M.wm.S; end,
        function () return M.wm and M.wm.saved; end),
    titleReserve = 30,
};

function M.init(wm)
    M.wm = wm;
    moogle.onBag, moogle.onBagClose = M.show, M.hide;
end

return M;
