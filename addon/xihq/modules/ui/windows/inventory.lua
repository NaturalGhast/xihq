--[[
* XIHQ - Inventory: your bags as tabs, items as a grid of icons. Hover for details, double-click to use or
* equip, right-click for more, drag one onto a hotbar. A search box narrows every bag at once.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local items = require('modules.ui.windows.itemtip');
local wm    = require('modules.ui.wm');

local V = { tab = 1, search = { '' } };

local function bags()
    local out = {};
    for _, b in ipairs(game.BAGS) do
        local n, max = game.bagSize(b.id);
        if max > 0 then out[#out + 1] = { id = b.id, name = b.name, n = n, max = max, home = b.home }; end
    end
    return out;
end

local function useItem(it)
    game.use({ kind = 'item', name = it.name, targets = it.res and it.res.Targets or 0 });
end

local function equipItem(it, slot)
    game.equipItem(it, slot);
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
        list[#list + 1] = { 'Use', function () useItem(it); end, act ~= 'use' };
    end
    if it.bag == 0 and not worn then
        local npc = require('modules.ui.trade').target();
        list[#list + 1] = { npc and ('Trade to ' .. npc.name) or 'Trade (target an NPC)', function ()
            require('modules.ui.windows.trade').open(wm, it);
        end, npc == nil };
    end
    list[#list + 1] = { 'Put on a hotbar (drag it)', function () end, true };
    W.openMenu(it.name, list);
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local list = bags();
    if #list == 0 then imgui.TextColored(theme.C.dim, 'Not in the world.'); return; end
    if V.tab > #list then V.tab = 1; end

    local labels = {};
    for _, b in ipairs(list) do labels[#labels + 1] = b.name; end
    local x0 = imgui.GetCursorScreenPos();
    V.tab = W.tabs('##bag', labels, V.tab, win.w - 4 * s);

    -- search
    imgui.Dummy({ 1, 4 * s });
    imgui.PushItemWidth(math.min(240 * s, win.w * 0.5));
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.InputTextWithHint('##search', 'Search all bags', V.search, 64);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    local query = (V.search[1] or ''):lower();
    local bag = list[V.tab];
    imgui.SameLine(0, 14 * s);
    local hide = W.toggle('##hideeq', 'Hide equipped', wm.S and wm.S.hide_equipped == true);
    if wm.S and hide ~= (wm.S.hide_equipped == true) then wm.S.hide_equipped = hide; if wm.saved then wm.saved(); end end
    imgui.Dummy({ 1, 4 * s });

    local shown = {};
    if query ~= '' then
        for _, b in ipairs(list) do
            for _, it in ipairs(game.bagItems(b.id)) do
                if it.name:lower():find(query, 1, true) then it.bagName = b.name; shown[#shown + 1] = it; end
            end
        end
    else
        shown = game.bagItems(bag.id);
    end
    local worn = game.equippedSet();
    if hide then
        local keep = {};
        for _, it in ipairs(shown) do if not worn[it.bag * 1000 + it.index] then keep[#keep + 1] = it; end end
        shown = keep;
    end

    -- the grid (scrolls with the window)
    local size, gap = 44 * s, 6 * s;
    local _, gy = imgui.GetCursorScreenPos();
    local footer = 30 * s;
    imgui.BeginChild('##grid', { win.w, math.max(60 * s, win.h - (gy - win.y) - footer) }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground);
    local okGrid, errGrid = pcall(function ()
    local per = math.max(1, math.floor((win.w - 14 * s + gap) / (size + gap)));
    local slots = query ~= '' and #shown or math.max(#shown, bag.max);
    for i = 1, slots do
        if (i - 1) % per ~= 0 then imgui.SameLine(0, gap); end
        local it = shown[i];
        if it then
            local w = worn[it.bag * 1000 + it.index];
            local hover, _, rclick, dbl = W.slot('##it' .. it.bag .. '_' .. it.index, size, gfx.item(it.id),
                { count = it.count, worn = w ~= nil, dim = w ~= nil });
            W.dragSource({ kind = 'item', id = it.id, name = it.name, icon = gfx.item(it.id),
                gear = { bag = it.bag, index = it.index, worn = w } });
            if hover and not W.drag then
                items.tip(it.res, { note = w and ('Equipped: ' .. game.SLOTS[w].label) or it.bagName, count = it.count,
                    hint = items.hintFor(it, w), bag = it.bag, index = it.index, worn = w ~= nil });
            end
            if rclick then itemMenu(it, w); end
            if dbl then
                local act = game.action(it, w);
                if act == 'equip' then equipItem(it); elseif act == 'use' then useItem(it);
                elseif act == 'unequip' then game.unequip(w); end
            end
        else
            W.slot('##empty' .. i, size, nil, { draw = function (d, a, b, c, e) theme.slot(d, a, b, c, e, nil, false); end });
        end
    end
    end);
    imgui.EndChild();
    if not okGrid then error(errGrid, 0); end

    -- gear dragged here from Character (or the Armoury) comes off
    local d = W.dropped and W.dropped.gear and W.dropped.gear.worn and W.dropped.gear.fromSlot
        and W.dropTarget({ win.x, win.y, win.x + win.w, win.y + win.h });
    if d then game.unequip(d.gear.worn); end

    -- the footer, under a rule: gil on the left, how full the bag is on the right (FFXIV's orange count)
    local _, fy = imgui.GetCursorScreenPos();
    theme.rule(dl, x0, x0 + win.w - 4 * s, fy + 2 * s);
    local gil = game.gil();
    local g = tostring(gil):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '');
    W.label(dl, x0 + 4 * s, fy + 8 * s, 'GIL', 14);
    local gx = x0 + 4 * s + W.measure('GIL', 14, 'label') + 8 * s;
    W.text(dl, gx, fy + 7 * s, g, theme.C.accent, 15, 'number');
    -- the other currencies: their own window (as FFXIV's Currency button)
    local cx = gx + W.measure(g, 15, 'number') + 14 * s;
    imgui.SetCursorScreenPos({ cx, fy + 5 * s });
    if W.button('##invcur', 'Currency', 84 * s, 22 * s) then wm.toggle('currency'); end
    if query ~= '' then
        W.textRight(dl, x0 + win.w - 8 * s, fy + 7 * s, ('%d found in all bags'):format(#shown), theme.C.dim, 14);
    else
        if bag.home then W.textRight(dl, x0 + win.w - 8 * s - W.measure(('%d/%d'):format(bag.n, bag.max), 16, 'counter') - 12 * s,
            fy + 8 * s, 'Mog House', theme.C.dim, 13); end
        W.counter(dl, x0 + win.w - 8 * s, fy + 6 * s, ('%d/%d'):format(bag.n, bag.max), 16);
    end
end

return { id = 'inventory', title = 'Inventory', w = 540, h = 560, x = 0.62, y = 0.18, resizable = true,
    minW = 380, minH = 320, draw = draw };
