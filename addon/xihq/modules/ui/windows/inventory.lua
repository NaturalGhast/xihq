--[[
* XIHQ - Inventory: your bags as tabs, items as a grid of icons. Hover for details, double-click to use or
* equip, right-click for more, drag one onto a hotbar. A search box narrows every bag at once. Items show in
* the order picked beside it (a view: modules/ui/itemsort); its Sort button is the server's, merging stacks.
* Items go to another bag by "Move to" on the right-click menu (a stack: how many; "Split" makes a new stack of some of
* it in the same bag), or dragged onto the bag's tab
* or button (the whole stack): modules/ui/bagmove. The title bar's button shows it as a list instead (one row an
* item, sorted by its column headers): modules/ui/itemlist.
* Stack (the footer, while any item is in part stacks that could be one): shows those items from every bag that can
* be reached now, with Stack all; an item's menu has Stack too. Merged by the game's own moves and sorts, one at a
* time: modules/ui/stacker.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local items = require('modules.ui.windows.itemtip');
local wm    = require('modules.ui.wm');
local sorter = require('modules.ui.itemsort');
local mover  = require('modules.ui.bagmove');
local itemlist = require('modules.ui.itemlist');
local bagfilter = require('modules.ui.bagfilter');
local stacker = require('modules.ui.stacker');

local V = { tab = 1, sub = {}, search = { '' }, note = nil, stacks = false };   -- stacks: the split stacks shown   -- note: the last move's line, { text, t, bad }
V.NOTE_FOR = 4;

-- The tabs: one a bag, or a group of bags behind one tab with a small row of buttons to pick from it.
local GROUPS = {
    { name = 'Inventory', bags = { 0 } }, { name = 'Satchel', bags = { 5 } }, { name = 'Sack', bags = { 6 } },
    { name = 'Case', bags = { 7 } },
    { name = 'Wardrobe', bags = { 8, 10, 11, 12, 13, 14, 15, 16 },
        short = { [8] = '1', [10] = '2', [11] = '3', [12] = '4', [13] = '5', [14] = '6', [15] = '7', [16] = '8' } },
    { name = 'Mog House', bags = { 1, 9, 2, 4 }, short = { [1] = 'Safe', [9] = 'Safe 2', [2] = 'Storage', [4] = 'Locker' } },
    { name = 'Temporary', bags = { 3 } },
};

---The tabs there are now: { name, short, bags = { { id, name, n, max } } }, empty groups left out.
local function groups()
    local out = {};
    for _, g in ipairs(GROUPS) do
        local list = {};
        for _, id in ipairs(g.bags) do
            local n, max = game.bagSize(id);
            if max > 0 then list[#list + 1] = { id = id, name = game.bagName(id), n = n, max = max }; end
        end
        if #list > 0 then out[#out + 1] = { name = g.name, short = g.short, bags = list }; end
    end
    return out;
end

local function useItem(it)
    game.use({ kind = 'item', name = it.name, targets = it.res and it.res.Targets or 0 });
end

local function equipItem(it, slot)
    game.equipItem(it, slot);
end

---Moves n of it (all when nil) to a bag, with a line in the footer saying so (or why not).
local function moveTo(it, to, n)
    local ok, why = mover.move(it, to, n);
    n = n or it.count or 1;
    V.note = ok and { text = ('%s%s to %s'):format(it.name, n > 1 and (' x' .. n) or '', game.bagName(to)), t = mover.now() }
        or { text = why, t = mover.now(), bad = true };
    return ok;
end

---"Move to": the bags it might go to, greyed with why where it can't; a stack asks how many.
local function moveMenu(it)
    local rows = {};
    for _, t in ipairs(mover.targets(it)) do
        local label = t.ok and ('%s  %d/%d'):format(t.name, t.n, t.max) or ('%s (%s)'):format(t.name, t.short);
        rows[#rows + 1] = { label, function ()
            if (it.count or 1) > 1 then require('modules.ui.windows.movecount').ask(it, t.bag); else moveTo(it, t.bag); end
        end, not t.ok };
    end
    if #rows == 0 then rows[1] = { 'No other bags', function () end, true }; end
    W.openMenu('Move ' .. it.name, rows);
end

---While an item is dragged over a bag's tab or button (x0..x1 by y0..y1): a ring, gold where it can go; let go
---there, the whole stack goes to that bag.
local function dropOn(dl, x0, y0, x1, y1, bag)
    local d = W.drag or W.dropped;
    if not d or d.kind ~= 'item' then return; end
    local mx, my = imgui.GetMousePos();
    if type(mx) == 'table' then mx, my = mx.x or mx[1], mx.y or mx[2]; end
    if not (mx >= x0 and mx <= x1 and my >= y0 and my <= y1) then return; end
    local it = mover.dragged(d);
    if not it or it.bag == bag then return; end
    local ok, why = mover.can(it, bag);
    local s = theme.s;
    dl:AddRect({ x0 - 1 * s, y0 - 1 * s }, { x1 + 1 * s, y1 + 1 * s }, theme.u32(ok and theme.C.accent or theme.C.bad, 0.8),
        4 * s, 0, 1.5 * s);
    if W.drag and not ok then W.tip({ { why, theme.C.bad, 12 } }); end
    if W.dropped and W.dropTarget({ x0, y0, x1, y1 }) then moveTo(it, bag); end
end

local function itemMenu(it, worn)
    local list = {};
    local slot = game.slotFor(it.res);
    local act = game.action(it, worn);
    if slot and worn then
        list[#list + 1] = { 'Take off (' .. game.SLOTS[worn].label .. ')', function () game.unequip(worn); end };
        local other = ({ [11] = 12, [12] = 11, [13] = 14, [14] = 13 })[worn];
        if other then
            list[#list + 1] = { 'Move to ' .. game.SLOTS[other].label, function () equipItem(it, other); end };
        end
    elseif slot then
        list[#list + 1] = { 'Equip', function () equipItem(it); end, act ~= 'equip' };
        if slot == 11 or slot == 13 then
            list[#list + 1] = { 'Equip (other ' .. (slot == 11 and 'ear' or 'ring') .. ')', function ()
                equipItem(it, slot + 1);
            end, act ~= 'equip' };
        end
        list[#list + 1] = { 'Open in the Armoury Chest', function ()
            local armoury = require('modules.ui.windows.armoury');
            armoury.show(slot);
        end };
    end
    if game.usable(it.res) then
        list[#list + 1] = { 'Use', function () useItem(it); end, act ~= 'use' and not (worn and game.charged(it.res)) };
    end
    if it.bag == 0 and not worn and (it.flags or 0) == 0 then   -- Trade only with an NPC or a player targeted (Ex: not to a player); not what is locked (bazaar)
        local trade = require('modules.ui.trade');
        local p = trade.partner();
        if p and (p.kind == 'npc' or trade.toPlayer(it)) then
            list[#list + 1] = { 'Trade with ' .. p.e.name, function ()
                local ok, why = trade.tradeTo(wm, it, p);
                if not ok and why then V.note = { text = why, t = mover.now(), bad = true }; end
            end };
        end
    end
    pcall(function () require('modules.ui.windows.linkshell').itemRows(it, list); end);   -- a linkshell: equip, create
    if not worn then list[#list + 1] = { 'Move to...', function () moveMenu(it); end }; end
    if not worn and (it.count or 1) > 1 then   -- some of the stack into a new stack here
        local can = mover.canSplit(it);
        list[#list + 1] = { 'Split...', function () require('modules.ui.windows.movecount').askSplit(it); end, not can };
    end
    if not worn then   -- its part stacks merged (modules/ui/stacker)
        local g = stacker.groupOf(it);
        if g then
            list[#list + 1] = { ('Stack (%d slot%s freed)'):format(g.freed, g.freed == 1 and '' or 's'), function ()
                local ok, why = stacker.start({ g.id });
                if not ok then V.note = { text = why, t = mover.now(), bad = true }; end
            end, stacker.busy() };
        end
    end
    if not worn then   -- Drop: greyed where the game won't (modules/ui/dropitem)
        local can = require('modules.ui.dropitem').can(it);
        list[#list + 1] = { 'Drop...', function () require('modules.ui.windows.movecount').askDrop(it); end, not can };
    end
    -- gamepad mode: onto the cross hotbar, as Actions does it (the Hotbar Palette); what can be used or worn.
    -- With the mouse it is dragged onto a hotbar, so no row.
    local okP, padm = pcall(require, 'modules.pad.init');
    if okP and padm.inputMode and padm.inputMode() == 'pad' then
        local drag = { kind = 'item', id = it.id, name = it.name, icon = gfx.item(it.id) };
        local okA, hb = pcall(require, 'modules.ui.windows.hotbar');
        if okA and hb.accepts(drag) then
            list[#list + 1] = { 'Set to cross hotbar...', function () require('modules.ui.windows.crossbar').placeMenu(drag); end };
        end
    end
    -- every row acts on the item only while its slot still holds it (a menu left open can outlive it there)
    for _, row in ipairs(list) do
        local fn = row[2];
        if type(fn) == 'function' then
            row[2] = function (...)
                local _, why = mover.live(it);
                if why then V.note = { text = why, t = mover.now(), bad = true }; return; end
                return fn(...);
            end;
        end
    end
    list[#list + 1] = require('lib.wiki').menuItem(it.name, 'item');
    W.openMenu(it.name, list);
end

-- ---------------------------------------------------------------- the header's controls

---The tabs across width at x, y: in one row if they fit (closer together if need be), else in rows of as
---near the same count as can be; each row's spare width shared out. Returns the tab chosen and the bottom.
local function tabs(dl, x, y, width, names, current, dropBag)
    local s = theme.s;
    local h, gap = 24 * s, 2 * s;
    local live;
    current, live = W.padTabs(#names, current);   -- L1 / R1 with the pad
    local room = W.badgeRoom();   -- (gamepad mode: LB / RB at the first row's ends)
    if room > 0 then W.tabEnds(dl, x, x + width, y + h / 2, live); x, width = x + room, width - 2 * room; end
    local function widths(pad)
        local out, sum = {}, -gap;
        for i, name in ipairs(names) do
            out[i] = math.max(56 * s, W.measure(name, 13) + pad);
            sum = sum + out[i] + gap;
        end
        return out, sum;
    end
    local ws, need = widths(40 * s);
    if need > width then ws, need = widths(28 * s); end
    local rows;
    for n = 1, #names do
        local per = math.ceil(#names / n);
        rows = {};
        local fits = true;
        for r = 1, n do
            local row, used = {}, -gap;
            for i = (r - 1) * per + 1, math.min(#names, r * per) do
                row[#row + 1] = { i = i, w = ws[i] };
                used = used + ws[i] + gap;
            end
            if #row > 0 then rows[#rows + 1] = row; end
            if used > width + 0.5 then fits = false; end
        end
        if fits then break; end
    end
    for r, list in ipairs(rows) do
        local need = -gap;
        for _, t in ipairs(list) do need = need + t.w + gap; end
        local extra = (width - need) / #list;
        local tx, ty = x, y + (r - 1) * (h + 3 * s);
        for _, t in ipairs(list) do
            local tw = t.w + extra;
            imgui.SetCursorScreenPos({ tx, ty });
            local _, _, hover = W.hit('##bagtab' .. t.i, tw, h);
            local on = t.i == current;
            local l0, l1 = theme.bagTab(dl, tx, ty, tx + tw, ty + h, on, hover);
            local lw, lh = W.measure(names[t.i], 13);
            W.text(dl, l0 + math.max(0, (l1 - l0 - lw) / 2), ty + (h - lh) / 2, names[t.i],
                (on or hover) and theme.C.title or theme.C.dim, 13);
            if imgui.IsItemClicked(0) then current = t.i; end
            if dropBag then dropOn(dl, tx, ty, tx + tw, ty + h, dropBag(t.i)); end
            tx = tx + tw + gap;
        end
    end
    return current, y + #rows * (h + 3 * s) - 3 * s;
end

---A group's row of small buttons, one a bag (hover: its name and how full). Returns the one chosen.
local function subRow(dl, x, y, g, current)
    local s = theme.s;
    local h = 22 * s;
    local live;
    current, live = W.padSubTabs(#g.bags, current);   -- L2 / R2 + L1 / R1 with the pad
    local badges = W.padBadges();   -- (gamepad mode: LT+LB before the bags, LT+RB after)
    if badges then x = x + W.padBadge(dl, x, y + h / 2, 'l2+l1', live) + 6 * s; end
    for i, b in ipairs(g.bags) do
        local label = g.short and g.short[b.id] or b.name;
        local bw = math.max(28 * s, W.measure(label, 13) + 18 * s);
        imgui.SetCursorScreenPos({ x, y });
        local _, _, hover = W.hit('##bagsub' .. b.id, bw, h);
        local on = i == current;
        theme.numButton(dl, x, y, x + bw, y + h, on, hover);
        local _, lh = W.measure(label, 13);
        W.textCentre(dl, x + bw / 2, y + (h - lh) / 2, label,
            on and { 0.12, 0.08, 0.02, 1 } or (hover and theme.C.title or theme.C.text), 13);
        if hover then W.tip({ { b.name, theme.C.title, 13 }, { ('%d/%d'):format(b.n, b.max), theme.C.dim, 12 } }); end
        if imgui.IsItemClicked(0) then current = i; end
        dropOn(dl, x, y, x + bw, y + h, b.id);
        x = x + bw + 4 * s;
    end
    if badges then W.padBadge(dl, x + 2 * s, y + h / 2, 'l2+r1', live); end
    return current;
end

---A tick box with its label at x, y (h high). Returns the new value and its width.
local function check(dl, id, x, y, h, label, on)
    local s = theme.s;
    local lw, lh = W.measure(label, 13);
    local b = 16 * s;
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover = W.hit(id, b + 8 * s + lw, h);
    theme.check(dl, x, y + (h - b) / 2, x + b, y + (h + b) / 2, on, hover);
    W.text(dl, x + b + 8 * s, y + (h - lh) / 2, label, hover and theme.C.title or theme.C.text, 13);
    if imgui.IsItemClicked(0) then on = not on; end
    return on, b + 8 * s + lw;
end

---A slim button at x, y. Returns true when clicked.
local function pill(dl, id, x, y, w, h, label)
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover, down = W.hit(id, w, h);
    theme.pill(dl, x, y, x + w, y + h, down and 'down' or (hover and 'hover' or nil));
    local lw, lh = W.measure(label, 13);
    W.text(dl, x + (w - lw) / 2, y + (h - lh) / 2, label, hover and theme.C.title or theme.C.text, 13);
    return imgui.IsItemClicked(0);
end

-- ---------------------------------------------------------------- the window

-- (the grid draws up to 80 slots a frame: their ids made once, one options table for each kind)
local AT = { 0, 0 };
local ITEM_OPTS = { count = 0, worn = false, dim = false };
local EMPTY_OPTS = { draw = function (d, a, b, c2, e, hov) theme.emptySlot(d, a, b, c2, e, hov); end };
local slotIds, emptyIds = {}, {};
local function slotId(bag, index)
    local byBag = slotIds[bag];
    if not byBag then byBag = {}; slotIds[bag] = byBag; end
    local id = byBag[index];
    if not id then id = '##it' .. bag .. '_' .. index; byBag[index] = id; end
    return id;
end
local function emptyId(i)
    local id = emptyIds[i];
    if not id then id = '##empty' .. i; emptyIds[i] = id; end
    return id;
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local list = groups();
    if #list == 0 then imgui.TextColored(theme.C.dim, 'Not in the world.'); return; end
    if V.tab > #list then V.tab = 1; end
    local x0, y0 = win.x, win.y;
    local right = x0 + win.w - 4 * s;

    -- the header, fixed: tabs, a group's buttons, the search and Hide equipped
    local names = {};
    for _, g in ipairs(list) do names[#names + 1] = g.name; end
    local cy;
    -- a tab takes a dragged item into its bag (a group's: the one picked in it)
    local function dropBag(i)
        local g = list[i];
        return g.bags[math.min(V.sub[g.name] or 1, #g.bags)].id;
    end
    V.tab, cy = tabs(dl, x0, y0, right - x0, names, V.tab, dropBag);
    local group = list[V.tab];
    local pick = math.min(V.sub[group.name] or 1, #group.bags);
    if #group.bags > 1 then
        pick = subRow(dl, x0 + 2 * s, cy + 6 * s, group, pick);
        V.sub[group.name] = pick;
        cy = cy + 6 * s + 22 * s;
    end
    local bag = group.bags[pick];

    local rowY, rowH = cy + 7 * s, 26 * s;
    local hideLabel = 'Hide equipped';
    local hideW = 16 * s + 8 * s + W.measure(hideLabel, 13);
    -- the order and Sort: beside the search when there's room for both, else on a row of their own under it
    local dw, dgap, bw = sorter.width();
    local sortW = dw + dgap + bw;
    local inline = right - x0 - hideW - sortW - 28 * s >= 140 * s;
    local sw = math.max(120 * s, right - x0 - hideW - 18 * s - (inline and (sortW + 10 * s) or 0));
    -- the search field: a dark capsule, the field itself laid in it with no frame of its own
    dl:AddRectFilled({ x0, rowY }, { x0 + sw, rowY + rowH }, theme.u32({ 0.04, 0.04, 0.04 }, 0.85), rowH / 2);
    dl:AddLine({ x0 + rowH / 2, rowY + rowH - 0.5 * s }, { x0 + sw - rowH / 2, rowY + rowH - 0.5 * s },
        theme.u32({ 1, 1, 1 }, 0.10), 1 * s);
    local fh = math.min(rowH, imgui.GetFrameHeight and tonumber(imgui.GetFrameHeight()) or rowH);
    imgui.SetCursorScreenPos({ x0 + 10 * s, rowY + math.floor((rowH - fh) / 2) });
    imgui.PushItemWidth(sw - 20 * s);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0, 0, 0, 0 });
    imgui.PushStyleColor(ImGuiCol_FrameBgHovered, { 0, 0, 0, 0 });
    imgui.PushStyleColor(ImGuiCol_FrameBgActive, { 0, 0, 0, 0 });
    imgui.InputTextWithHint('##search', 'Search all bags', V.search, 64);
    imgui.PopStyleColor(3);
    imgui.PopItemWidth();
    local query = (V.search[1] or ''):lower();
    local hide = check(dl, '##hideeq', right - hideW, rowY, rowH, hideLabel, wm.S and wm.S.hide_equipped == true);
    if wm.S and hide ~= (wm.S.hide_equipped == true) then wm.S.hide_equipped = hide; if wm.saved then wm.saved(); end end
    local order;
    if inline then
        order = sorter.control('inv', x0 + sw + 10 * s, rowY, rowH, bag.id, wm.S, wm.saved, 'inventory');
        cy = rowY + rowH + 8 * s;
    else
        order = sorter.control('inv', right - sortW, rowY + rowH + 6 * s, rowH, bag.id, wm.S, wm.saved, 'inventory');
        cy = rowY + 2 * rowH + 14 * s;
    end

    local shown = {};
    local splits, freedAll = stacker.find();
    if #splits == 0 and not stacker.busy() then V.stacks = false; end
    if V.stacks then   -- the split stacks, an item's together, from every bag that can be reached now
        for _, g in ipairs(splits) do
            for _, it in ipairs(g.parts) do
                if query == '' or it.name:lower():find(query, 1, true) then
                    it.bagName = game.bagName(it.bag); shown[#shown + 1] = it;
                end
            end
        end
        -- the bar over them: how much merging frees, and Stack all
        local bh = 22 * s;
        local label = stacker.busy() and 'Stop' or 'Stack all';
        local bw = W.measure(label, 13) + 30 * s;
        local text = #splits == 0 and 'No split stacks.'
            or ('%d item%s in split stacks: %d slot%s to free'):format(#splits, #splits == 1 and '' or 's', freedAll,
                freedAll == 1 and '' or 's');
        local _, th = W.measure(text, 13);
        W.text(dl, x0 + 4 * s, cy + (bh - th) / 2, text, theme.C.text, 13);
        if pill(dl, '##stackall', right - bw, cy, bw, bh, label) then
            if stacker.busy() then stacker.stop();
            else
                local ok, why = stacker.start();
                if not ok then V.note = { text = why, t = mover.now(), bad = true }; end
            end
        end
        cy = cy + bh + 8 * s;
    elseif query ~= '' then
        for _, g in ipairs(list) do
            for _, b in ipairs(g.bags) do
                for _, it in ipairs(game.bagItems(b.id)) do
                    if it.name:lower():find(query, 1, true) then it.bagName = b.name; shown[#shown + 1] = it; end
                end
            end
        end
    else
        shown = game.bagItems(bag.id);
    end
    local worn = game.equippedSet();
    if hide and not V.stacks then
        local keep = {};
        for _, it in ipairs(shown) do if not worn[it.bag * 1000 + it.index] then keep[#keep + 1] = it; end end
        shown = keep;
    end
    local asList = itemlist.mode(wm.S, 'inventory') == 'list';
    if asList then   -- the list's filters (the Auction House's), under the search
        cy = bagfilter.bar(dl, 'inventory', x0, cy, win.w - 14 * s, wm.S, wm.saved) + 8 * s;
        shown = bagfilter.apply(shown, bagfilter.state(wm.S, 'inventory'));
    end
    if not V.stacks then shown = sorter.apply(shown, order, sorter.desc(wm.S, 'inventory')); end

    -- the grid (or list): the only part that scrolls, its bar beside it; only rows in sight are drawn
    local size, gap = 44 * s, 6 * s;
    local footer = 34 * s;
    if asList then   -- the list's headers, fixed over it
        cy = itemlist.header(dl, x0, cy, win.w - 14 * s, order, sorter.desc(wm.S, 'inventory'),
            function (k) sorter.byColumn(wm.S, k, wm.saved, 'inventory'); end) + 2 * s;
    end
    -- an item's slot or row: its tooltip, drag, right-click menu (or the pad's confirm) and double-click (or Y)
    local function act(it, w, hover, rclick, dbl)
        if not W.drag and imgui.IsItemActive() then   -- (its table made only once pressed: every slot, each frame)
            W.dragSource({ kind = 'item', id = it.id, name = it.name, icon = gfx.item(it.id),
                gear = { bag = it.bag, index = it.index, worn = w } });
        end
        if hover and not W.drag then
            items.tip(it.res, { note = w and ('Equipped: ' .. game.SLOTS[w].label) or it.bagName, count = it.count,
                hint = items.hintFor(it, w), bag = it.bag, index = it.index, worn = w ~= nil });
        end
        if rclick or W.padClicked(0) then itemMenu(it, w); end   -- (a pad: confirm too)
        if dbl then
            local a = game.action(it, w);
            if a == 'equip' then equipItem(it); elseif a == 'use' then useItem(it);
            elseif a == 'unequip' then game.unequip(w); end
        end
    end
    local gh = math.max(60 * s, y0 + win.h - footer - cy);
    imgui.SetCursorScreenPos({ x0, cy });
    imgui.BeginChild('##grid', { win.w, gh }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground);
    local okGrid, errGrid = pcall(function ()
    local gdl = imgui.GetWindowDrawList();
    ITEM_OPTS.dl, EMPTY_OPTS.dl = gdl, gdl;   -- (the grid's own: each slot needn't ask ImGui for it again)
    local gx, gy = imgui.GetCursorScreenPos();
    local pitch = size + gap;
    local per = math.max(1, math.floor((win.w - 14 * s + gap) / pitch));
    local slots = (query ~= '' or V.stacks) and #shown or math.max(#shown, bag.max);
    if asList and #shown == 0 then slots = 0; end
    if slots == 0 then
        W.empty(gdl, gx + (win.w - 14 * s) / 2, gy + gh * 0.35,
            V.stacks and 'No split stacks.' or (query ~= '' and 'Nothing found.' or 'Empty.'));
        return;
    end
    if asList then
        itemlist.rows(shown, win.w - 14 * s, function (it) return '##it' .. it.bag .. '_' .. it.index; end,
            function (it)
                local w = worn[it.bag * 1000 + it.index];
                return { worn = w ~= nil, dim = w ~= nil };
            end,
            function (it, hover, _, rclick, dbl) act(it, worn[it.bag * 1000 + it.index], hover, rclick, dbl); end);
        return;
    end
    local rows = math.ceil(slots / per);
    for r = 0, rows - 1 do
        local ry = gy + r * pitch;
        imgui.SetCursorScreenPos({ gx, ry });
        imgui.Dummy({ per * pitch - gap, size });
        if W.shown() then
            for c = 0, per - 1 do
                local i = r * per + c + 1;
                if i > slots then break; end
                AT[1], AT[2] = gx + c * pitch, ry;
                imgui.SetCursorScreenPos(AT);
                local it = shown[i];
                if it then
                    local w = worn[it.bag * 1000 + it.index];
                    ITEM_OPTS.count, ITEM_OPTS.worn, ITEM_OPTS.dim = it.count, w ~= nil, w ~= nil;
                    local hover, _, rclick, dbl = W.slot(slotId(it.bag, it.index), size, gfx.item(it.id), ITEM_OPTS);
                    act(it, w, hover, rclick, dbl);
                else
                    W.slot(emptyId(i), size, nil, EMPTY_OPTS);
                end
            end
        end
    end
    end);
    ITEM_OPTS.dl, EMPTY_OPTS.dl = nil, nil;
    imgui.EndChild();
    if not okGrid then error(errGrid, 0); end

    -- gear dragged here from Character (or the Armoury) comes off
    local d = W.dropped and W.dropped.gear and W.dropped.gear.worn and W.dropped.gear.fromSlot
        and W.dropTarget({ win.x, win.y, win.x + win.w, win.y + win.h });
    if d then game.unequip(d.gear.worn); end

    -- the footer, fixed, under a rule: gil and the Currency button on the left, how full the bag is on the right
    local fy = y0 + win.h - footer;
    theme.rule(dl, x0, right, fy + 3 * s);
    local gil = game.gil();
    local g = tostring(gil):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '');
    local ly = fy + 9 * s;
    W.label(dl, x0 + 4 * s, ly + 2 * s, 'GIL', 14);
    local gx = x0 + 4 * s + W.measure('GIL', 14, 'label') + 8 * s;
    W.text(dl, gx, ly + 1 * s, g, theme.C.accent, 15, 'number');
    local cx = gx + W.measure(g, 15, 'number') + 14 * s;
    if pill(dl, '##invcur', cx, ly, 80 * s, 22 * s, 'Currency') then wm.toggle('currency'); end
    local lx = cx + 86 * s + itemlist.footerButton(dl, 'inventory', cx + 86 * s, ly, wm.S, wm.saved) + 6 * s;   -- Grid / List
    -- Stack: while any item is in part stacks that could be one (or they're being merged); shows them
    if #splits > 0 or stacker.busy() or V.stacks then
        local label = V.stacks and 'Bags' or ('Stack +' .. freedAll);
        local bw = W.measure(label, 13) + 26 * s;
        if pill(dl, '##invstack', lx, ly, bw, 22 * s, label) then V.stacks = not V.stacks; end
        if imgui.IsItemHovered() and not V.stacks then
            W.tip({ { 'Split stacks', theme.C.title, 13 },
                { ('%d item%s in part stacks; merged, %d slot%s free.'):format(#splits, #splits == 1 and '' or 's',
                    freedAll, freedAll == 1 and '' or 's'), theme.C.dim, 12 } });
        end
        lx = lx + bw + 6 * s;
    end
    local note, sn = V.note, stacker.note;
    if sn and (not note or sn.t > note.t) then note = sn; end
    local done, all = stacker.progress();
    local function fits(text, size) return right - 4 * s - W.measure(text, size) >= lx; end
    if done then
        local job = stacker.job;
        local text = job.held and ('Waiting: ' .. job.held) or ('Stacking %d/%d...'):format(done, all);
        if fits(text, 13) then W.textRight(dl, right - 4 * s, ly + 2 * s, text, theme.C.dim, 13); end
    elseif note and mover.now() - note.t < V.NOTE_FOR then
        if fits(note.text, 13) then
            W.textRight(dl, right - 4 * s, ly + 2 * s, note.text, note.bad and theme.C.orange or theme.C.dim, 13);
        end
    elseif V.stacks then
        local text = ('%d in split stacks'):format(#shown);
        if fits(text, 14) then W.textRight(dl, right - 4 * s, ly + 2 * s, text, theme.C.dim, 14); end
    elseif query ~= '' then
        W.textRight(dl, right - 4 * s, ly + 2 * s, ('%d found in all bags'):format(#shown), theme.C.dim, 14);
    else
        W.counter(dl, right - 4 * s, ly, ('%d/%d'):format(bag.n, bag.max), 16);
    end
end

return { id = 'inventory', title = 'Inventory', w = 540, h = 560, x = 0.62, y = 0.18, resizable = true,
    minW = 380, minH = 320, draw = draw, view = V,
    titleButtons = itemlist.titleButton('inventory', function () return wm.S; end, function () return wm.saved; end),
    titleReserve = 30 };
