--[[
* xifui - the Armoury Chest, as in FFXIV: a panel beside the Character window listing everything in your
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

local BAG_NAME = {};
for _, b in ipairs(game.BAGS) do BAG_NAME[b.id] = b.name; end
for i = 13, 16 do BAG_NAME[i] = BAG_NAME[i] or ('Wardrobe ' .. (i - 8)); end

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
    W.openMenu(it.name, list);
end

---One piece of gear: its icon, name, level and where it is. Returns hovered, right-clicked, double-clicked.
local function gearRow(it, x, y, w, h, worn)
    local s = theme.s;
    local dl = imgui.GetWindowDrawList();
    imgui.SetCursorScreenPos({ x, y });
    imgui.InvisibleButton('##row' .. it.bag .. '_' .. it.index, { math.max(1, w), h });
    local hover = imgui.IsItemHovered();
    local rclick, dbl = imgui.IsItemClicked(1), hover and imgui.IsMouseDoubleClicked(0);
    W.dragSource({ kind = 'item', id = it.id, name = it.name, icon = gfx.item(it.id),
        gear = { bag = it.bag, index = it.index, worn = it.worn } });
    if hover then dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.hover), 5 * s); end
    if it.worn then dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.select), 5 * s); end

    local isz = h - 8 * s;
    theme.slot(dl, x + 4 * s, y + 4 * s, x + 4 * s + isz, y + 4 * s + isz, gfx.item(it.id), false);
    if not it.fits then dl:AddRectFilled({ x + 4 * s, y + 4 * s }, { x + 4 * s + isz, y + 4 * s + isz }, theme.u32({ 0, 0, 0 }, 0.55), 5 * s); end
    if it.worn then W.equippedMark(dl, x + 4 * s, y + 4 * s); end

    local tx = x + isz + 14 * s;
    W.text(dl, tx, y + 6 * s, it.name, it.fits and theme.C.text or theme.C.dim, 15, it.worn ~= nil);
    local lv = it.res and (it.res.Level or 0) or 0;
    local sub = (lv > 0 and ('Lv.' .. lv .. '   ') or '') .. (BAG_NAME[it.bag] or '');
    W.text(dl, tx, y + 27 * s, sub, it.fits and theme.C.gold or theme.C.dim, 12);

    if hover and not W.drag then
        local act, why = game.action(it, it.worn);
        local hint = act == 'equip' and { 'Double-click: equip  ·  Right-click: more', theme.C.dim }
            or (act == 'unequip' and { 'Double-click: take off  ·  Right-click: more', theme.C.accent })
            or (why and { why, theme.C.bad }) or nil;
        items.tip(it.res, { note = it.worn and ('Equipped: ' .. game.SLOTS[it.worn].label) or nil,
            compare = (not it.worn) and worn or nil, hint = hint });
    end
    return hover, rclick, dbl;
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    if not game.me() then imgui.TextColored(theme.C.dim, 'Not in the world.'); return; end
    local x, y, w = win.x, win.y, win.w;
    local label = game.SLOTS[M.slot].label;

    -- what you wear in the slot
    local worn = game.equipped(M.slot);
    W.text(dl, x, y, label, theme.C.title, 19, true);
    theme.rule(dl, x, x + w, y + 28 * s);
    local iy = y + 38 * s;
    imgui.SetCursorScreenPos({ x, iy });
    local wicon = worn and gfx.item(worn.id) or nil;
    local hover = W.slot('##worn', 46 * s, wicon, { worn = worn ~= nil });
    if hover and worn then items.tip(worn.res, { note = 'Wearing (' .. label .. ')' }); end
    W.text(dl, x + 56 * s, iy + 4 * s, worn and worn.name or 'Nothing', worn and theme.C.text or theme.C.dim, 16, true);
    if worn and worn.res and (worn.res.Level or 0) > 0 then
        W.text(dl, x + 56 * s, iy + 26 * s, 'Lv.' .. worn.res.Level, theme.C.gold, 13);
    end

    -- what else goes there
    local list = game.gearFor(M.slot);
    local gy = iy + 62 * s;
    W.text(dl, x, gy, ('In your inventory and wardrobes  (%d)'):format(#list), theme.C.gold, 14, true);
    theme.rule(dl, x, x + w, gy + 22 * s);
    imgui.SetCursorScreenPos({ x, gy + 30 * s });
    local listH = win.h - (gy + 30 * s - win.y);
    imgui.BeginChild('##gear', { w, math.max(60 * s, listH) }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground);
    local ok, err = pcall(function ()
        if #list == 0 then
            for _, line in ipairs(W.wrap('Nothing for this slot in your inventory or wardrobes.', w - 12 * s, 14)) do
                imgui.TextColored(theme.C.dim, line);
            end
            return;
        end
        local cx, cy = imgui.GetCursorScreenPos();
        local rh = 52 * s;
        local rw = w - 14 * s;
        for i, it in ipairs(list) do
            local _, rclick, dbl = gearRow(it, cx, cy + (i - 1) * (rh + 2 * s), rw, rh, worn);
            if rclick then gearMenu(it); end
            local act = dbl and game.action(it, it.worn);
            if act == 'equip' then equip(it); elseif act == 'unequip' then game.unequip(it.worn); end
        end
        imgui.SetCursorScreenPos({ cx, cy + #list * (rh + 2 * s) });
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
