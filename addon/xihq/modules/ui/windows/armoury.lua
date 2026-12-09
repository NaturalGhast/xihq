--[[
* XIHQ - the Armoury Chest, as in FFXIV: a panel beside the Character window listing everything in your
* inventory and wardrobes that goes in the slot you clicked there (that slot is lit in Character). What you
* can't wear now (job or level) is greyed; what you're wearing has an E. Double-click to put one on; hover
* to compare it with what you wear.
*
* It is a view of your bags, not a bag of its own: FFXI has no armoury, so nothing is moved.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local items = require('modules.ui.windows.itemtip');
local wm    = require('modules.ui.wm');

local M = { slot = 0 };

local W_PX = 360;   -- the panel's width (1080p px)

---Opens the Armoury on a slot (and the Character window with it, which it sits beside).
function M.show(slot)
    if slot then M.slot = slot; end
    if not wm.isOpen('character') then wm.open('character'); end
    if wm.isOpen('gearsets') then wm.close('gearsets'); end   -- the Gear Set List sits in the same place
    wm.open('armoury');
end

---Beside the Character window: on its right, or its left when there is no room.
local function dock(sw)
    local ch = wm.S and wm.S.windows and wm.S.windows.character;
    if not ch or not ch.x or not wm.isOpen('character') then return nil; end
    local s = theme.s;
    local cdef = wm.defs.character;
    local cw, chh = cdef.w * s, cdef.h * s;
    local aw = W_PX * s;
    local x = ch.x + cw + 6 * s;
    if x + aw > sw then x = ch.x - aw - 6 * s; end
    return x, ch.y, chh;
end

local function equip(it, slot)
    game.equipItem(it, slot or M.slot);
end

local PAIR = { [11] = 12, [12] = 11, [13] = 14, [14] = 13 };

local function gearMenu(it)
    local list;
    if it.worn then
        list = { { 'Take off (' .. game.SLOTS[it.worn].label .. ')', function () game.unequip(it.worn); end } };
        if PAIR[it.worn] then
            list[#list + 1] = { 'Move to ' .. game.SLOTS[PAIR[it.worn]].label, function () equip(it, PAIR[it.worn]); end };
        end
    else
        local act = game.action(it, it.worn);
        list = { { 'Equip (' .. game.SLOTS[M.slot].label .. ')', function () equip(it); end, act ~= 'equip' } };
        if PAIR[M.slot] then
            list[#list + 1] = { 'Equip (' .. game.SLOTS[PAIR[M.slot]].label .. ')', function () equip(it, PAIR[M.slot]); end, act ~= 'equip' };
        end
    end
    list[#list + 1] = require('lib.wiki').menuItem(it.name, 'item');
    W.openMenu(it.name, list);
end

---One piece of gear: its icon, name, level and where it is. Returns hovered, right-clicked, double-clicked.
local function gearRow(it, x, y, w, h, worn)
    local s = theme.s;
    local dl = imgui.GetWindowDrawList();
    imgui.SetCursorScreenPos({ x, y });
    imgui.InvisibleButton('##row' .. it.bag .. '_' .. it.index, { math.max(1, w), h });
    W.navLast('##row' .. it.bag .. '_' .. it.index);
    local hover = W.over();
    -- (a pad: confirm or X its menu, Y as a double-click)
    local rclick = imgui.IsItemClicked(1) or W.padClicked(0);
    local dbl = (hover and imgui.IsMouseDoubleClicked(0)) or W.padClicked(2);
    W.dragSource({ kind = 'item', id = it.id, name = it.name, icon = gfx.item(it.id),
        gear = { bag = it.bag, index = it.index, worn = it.worn } });
    dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(hover and { 0.42, 0.41, 0.39 } or { 0.30, 0.30, 0.29 }, 0.72), 3 * s);
    if it.worn then
        dl:AddRect({ x, y }, { x + w, y + h }, theme.u32(theme.C.accent, 0.85), 3 * s, 0, 1.5 * s);
    else
        dl:AddRect({ x, y }, { x + w, y + h }, theme.u32({ 1, 1, 1 }, hover and 0.20 or 0.07), 3 * s, 0, 1 * s);
    end

    local isz = h - 8 * s;
    theme.slot(dl, x + 4 * s, y + 4 * s, x + 4 * s + isz, y + 4 * s + isz, gfx.item(it.id), false);
    if not it.fits then dl:AddRectFilled({ x + 4 * s, y + 4 * s }, { x + 4 * s + isz, y + 4 * s + isz }, theme.u32({ 0, 0, 0 }, 0.55), 5 * s); end
    if it.worn then W.equippedMark(dl, x + 4 * s, y + 4 * s); end

    local tx = x + isz + 14 * s;
    W.text(dl, tx, y + 7 * s, it.name, it.fits and (hover and theme.C.title or theme.C.text) or theme.C.dim, 15);
    local lv = it.res and (it.res.Level or 0) or 0;
    W.text(dl, tx, y + 28 * s, lv > 0 and ('Lv. ' .. lv) or '', it.fits and theme.C.dim or { 0.45, 0.43, 0.40, 1 }, 13);
    if it.worn then
        W.textRight(dl, x + w - 8 * s, y + 28 * s, 'Worn: ' .. game.SLOTS[it.worn].label, theme.C.accent, 13);
    end

    if hover and not W.drag then
        local act, why = game.action(it, it.worn);
        local hint = act == 'equip' and { 'Double-click: equip  ·  Right-click: more', theme.C.dim }
            or (act == 'unequip' and { 'Double-click: take off  ·  Right-click: more', theme.C.accent })
            or (why and { why, theme.C.bad }) or nil;
        items.tip(it.res, { note = it.worn and ('Equipped: ' .. game.SLOTS[it.worn].label .. ', from ' .. game.bagName(it.bag))
                or game.bagName(it.bag),
            compare = (not it.worn) and worn or false, hint = hint, bag = it.bag, index = it.index, worn = it.worn ~= nil });
    end
    return hover, rclick, dbl;
end

-- The bags gear can be worn from, in the order the game lists them.
M.BAG_ORDER = { 0, 8, 10, 11, 12, 13, 14, 15, 16 };

---The list split by bag: { { bag, name, items }, ... } in BAG_ORDER, empty bags left out; in each, what
---you wear in this slot first.
function M.byBag(list, slot)
    local by = {};
    for _, it in ipairs(list) do
        by[it.bag] = by[it.bag] or {};
        local t = by[it.bag];
        if it.worn == slot then table.insert(t, 1, it); else t[#t + 1] = it; end
    end
    local out = {};
    local seen = {};
    for _, bag in ipairs(M.BAG_ORDER) do
        if by[bag] then out[#out + 1] = { bag = bag, name = game.bagName(bag), items = by[bag] }; seen[bag] = true; end
    end
    for bag, t in pairs(by) do
        if not seen[bag] then out[#out + 1] = { bag = bag, name = game.bagName(bag), items = t }; end
    end
    return out;
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    if not game.me() then imgui.TextColored(theme.C.dim, 'Not in the world.'); return; end
    local x, y, w = win.x, win.y, win.w;
    local label = game.SLOTS[M.slot].label;

    -- the slot (lit in Character) and everything for it, by bag
    local worn = game.equipped(M.slot);
    local list = game.gearFor(M.slot);
    local groups = M.byBag(list, M.slot);
    -- the slot's name over the list, as FFXIV heads its grid; how many pieces fit, in orange
    dl:AddRectFilledMultiColor({ x, y }, { x + w, y + 34 * s }, theme.u32({ 0.20, 0.20, 0.20 }, 0.95),
        theme.u32({ 0.20, 0.20, 0.20 }, 0.95), theme.u32({ 0.12, 0.12, 0.12 }, 0.95), theme.u32({ 0.12, 0.12, 0.12 }, 0.95));
    W.label(dl, x + 12 * s, y + 6 * s, label, 20, theme.C.title);
    W.counter(dl, x + w - 10 * s, y + 7 * s, tostring(#list), 16);
    local note = {};
    for i, line in ipairs(note) do W.text(dl, x + 2 * s, y + 40 * s + (i - 1) * 17 * s, line, theme.C.dim, 13); end
    local gy = y + 40 * s + #note * 17 * s + 8 * s;
    imgui.SetCursorScreenPos({ x, gy });
    local listH = win.h - (gy - win.y);
    imgui.BeginChild('##gear', { w, math.max(60 * s, listH) }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground);
    local ok, err = pcall(function ()
        if #list == 0 then
            local ex, ey = imgui.GetCursorScreenPos();
            local lines = W.wrap('Nothing for this slot.', w - 40 * s, 15);
            for i, line in ipairs(lines) do
                W.empty(imgui.GetWindowDrawList(), ex + (w - 14 * s) / 2, ey + listH * 0.35 + (i - 1) * 20 * s, line);
            end
            return;
        end
        local cx, cy = imgui.GetCursorScreenPos();
        local rh = 52 * s;
        local rw = w - 14 * s;
        local ldl = imgui.GetWindowDrawList();
        for g, group in ipairs(groups) do
            if g > 1 then cy = cy + 10 * s; end
            W.textRight(ldl, cx + rw, cy + 2 * s, tostring(#group.items), theme.C.dim, 13, 'number');
            cy = W.headingAt(ldl, cx, cy, rw, group.name);
            for _, it in ipairs(group.items) do
                local _, rclick, dbl = gearRow(it, cx, cy, rw, rh, worn);
                if rclick then gearMenu(it); end
                local act = dbl and game.action(it, it.worn);
                if act == 'equip' then equip(it); elseif act == 'unequip' then game.unequip(it.worn); end
                cy = cy + rh + 4 * s;
            end
        end
        imgui.SetCursorScreenPos({ cx, cy });
        imgui.Dummy({ 1, 1 });
    end);
    imgui.EndChild();
    if not ok then error(err, 0); end

    -- a piece dragged here from Character comes off
    local d = W.dropped and W.dropped.gear and W.dropped.gear.fromSlot
        and W.dropTarget({ win.x, win.y, win.x + win.w, win.y + win.h });
    if d then game.unequip(d.gear.worn); end
end

M.def = { id = 'armoury', title = 'Armoury Chest', w = W_PX, h = 640, x = 0.55, y = 0.10,
    minW = 300, minH = 380, draw = draw, dock = dock, dockTo = 'character', closeWith = 'character' };

return M;
