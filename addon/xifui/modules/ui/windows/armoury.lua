--[[
* xifui - the Armoury Chest, as in FFXIV: pick a slot (laid out as FFXI's own equipment grid) and see
* everything in your inventory and wardrobes that goes there. What you can't wear now (job or level) is
* greyed; what you're wearing has an E. Double-click to put one on. Hover to compare with what you wear.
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

-- FFXI's equipment grid: main sub ranged ammo / head neck ear ear / body hands ring ring / back waist legs feet
local GRID = { 0, 1, 2, 3, 4, 9, 11, 12, 5, 6, 13, 14, 15, 10, 7, 8 };

---Opens the Armoury on a slot (next to the Character window the first time).
function M.show(slot)
    if slot then M.slot = slot; end
    local st = wm.S and wm.S.windows and wm.S.windows.armoury;
    local ch = wm.S and wm.S.windows and wm.S.windows.character;
    if (not st or not st.x) and ch and ch.x and wm.isOpen('character') then
        wm.S.windows.armoury = wm.S.windows.armoury or {};
        local a = wm.S.windows.armoury;
        a.x, a.y = ch.x + 620 * require('modules.ui.theme').s + 12, ch.y;
    end
    wm.open('armoury');
end

local function equip(it)
    game.run(game.equipCommand(M.slot, it.name));
end

local function gearMenu(it)
    local act = game.action(it, it.worn);
    local list = { { 'Equip (' .. game.SLOTS[M.slot].label .. ')', function () equip(it); end, act ~= 'equip' } };
    if M.slot == 11 or M.slot == 12 or M.slot == 13 or M.slot == 14 then
        local other = (M.slot == 11 and 12) or (M.slot == 12 and 11) or (M.slot == 13 and 14) or 13;
        list[#list + 1] = { 'Equip (' .. game.SLOTS[other].label .. ')', function ()
            game.run(game.equipCommand(other, it.name));
        end, act ~= 'equip' };
    end
    W.openMenu(it.name, list);
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    if not game.me() then imgui.TextColored(theme.C.dim, 'Not in the world.'); return; end
    local x, y = imgui.GetCursorScreenPos();

    -- the slots, as FFXI lays them out
    local cs, cg = 46 * s, 6 * s;
    for i, slot in ipairs(GRID) do
        local col, row = (i - 1) % 4, math.floor((i - 1) / 4);
        imgui.SetCursorScreenPos({ x + col * (cs + cg), y + row * (cs + cg) });
        local eq = game.equipped(slot);
        local icon = eq and gfx.item(eq.id) or nil;
        local hover, click = W.slot('##as' .. slot, cs, icon, {
            selected = slot == M.slot,
            draw = not icon and function (d, x0, y0, x1, y1, hov)
                theme.slot(d, x0, y0, x1, y1, nil, hov);
                W.textCentre(d, (x0 + x1) / 2, (y0 + y1) / 2 - 7 * s, game.SLOTS[slot].label, theme.C.dim, 10);
            end or nil,
        });
        if hover then
            W.tip({ { game.SLOTS[slot].label, theme.C.gold, 14, true }, { eq and eq.name or 'Empty', eq and theme.C.text or theme.C.dim, 13 } });
        end
        if click then M.slot = slot; end
    end
    local gridW = 4 * cs + 3 * cg;

    -- the chosen slot: what you wear there, then what else goes there
    local rx = x + gridW + 18 * s;
    local rw = win.w - (rx - win.x) - 4 * s;
    local label = game.SLOTS[M.slot].label;
    W.text(dl, rx, y, label, theme.C.title, 19, true);
    theme.rule(dl, rx, rx + rw, y + 28 * s);
    local worn = game.equipped(M.slot);
    local iy = y + 38 * s;
    imgui.SetCursorScreenPos({ rx, iy });
    local wicon = worn and gfx.item(worn.id) or nil;
    local hover = W.slot('##worn', 46 * s, wicon, { worn = worn ~= nil });
    if hover and worn then items.tip(worn.res, { note = 'Wearing (' .. label .. ')' }); end
    W.text(dl, rx + 56 * s, iy + 4 * s, worn and worn.name or 'Nothing', worn and theme.C.text or theme.C.dim, 16, true);
    if worn and worn.res and (worn.res.Level or 0) > 0 then
        W.text(dl, rx + 56 * s, iy + 26 * s, 'Lv.' .. worn.res.Level, theme.C.gold, 13);
    end

    local list = game.gearFor(M.slot);
    local gy = iy + 60 * s;
    W.text(dl, rx, gy, ('In your inventory and wardrobes  (%d)'):format(#list), theme.C.gold, 14, true);
    theme.rule(dl, rx, rx + rw, gy + 22 * s);
    imgui.SetCursorScreenPos({ rx, gy + 30 * s });
    local listH = win.h - (gy + 30 * s - win.y);
    imgui.BeginChild('##gear', { rw, math.max(60 * s, listH) }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground);
    local ok, err = pcall(function ()
        if #list == 0 then imgui.TextColored(theme.C.dim, 'Nothing for this slot in your inventory or wardrobes.'); return; end
        local size, gap = 46 * s, 6 * s;
        local per = math.max(1, math.floor((rw - 12 * s + gap) / (size + gap)));
        for i, it in ipairs(list) do
            if (i - 1) % per ~= 0 then imgui.SameLine(0, gap); end
            local h, _, rclick, dbl = W.slot('##g' .. it.bag .. '_' .. it.index, size, gfx.item(it.id),
                { worn = it.worn ~= nil, dim = not it.fits });
            W.dragSource({ kind = 'item', id = it.id, name = it.name, icon = gfx.item(it.id) });
            if h and not W.drag then
                local act, why = game.action(it, it.worn);
                local hint = act == 'equip' and { 'Double-click: equip  ·  Right-click: more', theme.C.dim }
                    or (why and { why, it.worn and theme.C.accent or theme.C.bad }) or nil;
                items.tip(it.res, { note = it.worn and ('Equipped: ' .. game.SLOTS[it.worn].label) or nil,
                    compare = (not it.worn) and worn or nil, hint = hint });
            end
            if rclick then gearMenu(it); end
            if dbl and game.action(it, it.worn) == 'equip' then equip(it); end
        end
    end);
    imgui.EndChild();
    if not ok then error(err, 0); end
end

M.def = { id = 'armoury', title = 'Armoury Chest', w = 640, h = 520, x = 0.40, y = 0.14, resizable = true,
    minW = 520, minH = 380, draw = draw };

return M;
