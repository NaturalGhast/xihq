--[[
* XIHQ - Character, laid out as FFXIV's: your attributes on a panel to the left; to the right your gear in
* two columns either side of a centrepiece (your job's crest, who you are, your weapon).
*
* Gear slots: click for other gear for that slot (the Armoury Chest opens beside this window); double-click
* to take a piece off; drag a piece onto another slot (a ring to the other hand), onto the Inventory or the
* Armoury to take it off, or onto a hotbar. Drop gear from the Inventory or the Armoury on a slot to wear it.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local items = require('modules.ui.windows.itemtip');
local wm    = require('modules.ui.wm');

local M = {};

M.LEFT  = { 0, 4, 5, 6, 15, 10, 7, 8 };    -- main, head, body, hands, back, waist, legs, feet
M.RIGHT = { 1, 2, 3, 9, 11, 12, 13, 14 };   -- sub, ranged, ammo, neck, ears, rings

local STATS_W = 330;   -- the attributes panel (1080p px)

local function armoury() return require('modules.ui.windows.armoury'); end

-- A gear set card: two cards fanned.
local function cardsGlyph(dl, cx, cy, r, c, s)
    dl:AddRect({ cx - r * 0.75, cy - r * 0.55 }, { cx + r * 0.15, cy + r * 0.75 }, c, 2 * s, 0, 1.6 * s);
    dl:AddRectFilled({ cx - r * 0.2, cy - r * 0.8 }, { cx + r * 0.75, cy + r * 0.5 }, c, 2 * s);
end

---Over the gear: the Gear Set List button, and the set you wear now.
local function gearSetBar(dl, x, y, w, h)
    local s = theme.s;
    local gs = require('modules.ui.windows.gearsets');
    local open = wm.isOpen('gearsets');
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover, down = W.hit('##chgearsets', h, h);
    theme.button(dl, x, y, x + h, y + h, (down or open) and 'down' or (hover and 'hover' or nil));
    cardsGlyph(dl, x + h / 2, y + h / 2, h * 0.32, theme.u32((hover or open) and theme.C.title or theme.C.text), s);
    if hover then W.tip({ 'Gear Set List' }); end
    if imgui.IsItemClicked(0) then gs.toggle(); end
    local sets = require('modules.ui.gearsets');
    local n = sets.last;
    local set = n and sets.get(n);
    local tx = x + h + 10 * s;
    W.text(dl, tx, y - 1 * s, 'GEAR SET', theme.C.dim, 12, 'number');
    W.text(dl, tx, y + 14 * s, set and ('%d  %s'):format(n, set.name) or 'None', set and theme.C.text or theme.C.dim, 15);
end

-- An empty gear slot's picture: grey line art of what goes there (a hat for the head, ...), in a box of
-- radius r about cx, cy.
local SLOT_ART = {
    [0] = function (dl, cx, cy, r, c, t)   -- main: a sword
        dl:AddLine({ cx - r * 0.55, cy + r * 0.55 }, { cx + r * 0.6, cy - r * 0.6 }, c, t * 1.6);
        dl:AddLine({ cx - r * 0.55, cy + r * 0.05 }, { cx - r * 0.05, cy + r * 0.55 }, c, t);
        dl:AddLine({ cx - r * 0.55, cy + r * 0.55 }, { cx - r * 0.78, cy + r * 0.78 }, c, t * 1.6);
    end,
    [1] = function (dl, cx, cy, r, c, t)   -- sub: a shield
        dl:AddBezierCubic({ cx - r * 0.6, cy - r * 0.55 }, { cx - r * 0.6, cy + r * 0.2 }, { cx - r * 0.3, cy + r * 0.55 }, { cx, cy + r * 0.75 }, c, t, 14);
        dl:AddBezierCubic({ cx + r * 0.6, cy - r * 0.55 }, { cx + r * 0.6, cy + r * 0.2 }, { cx + r * 0.3, cy + r * 0.55 }, { cx, cy + r * 0.75 }, c, t, 14);
        dl:AddBezierQuadratic({ cx - r * 0.6, cy - r * 0.55 }, { cx, cy - r * 0.8 }, { cx + r * 0.6, cy - r * 0.55 }, c, t, 12);
    end,
    [2] = function (dl, cx, cy, r, c, t)   -- ranged: a bow
        dl:AddBezierQuadratic({ cx - r * 0.2, cy - r * 0.75 }, { cx + r * 0.75, cy }, { cx - r * 0.2, cy + r * 0.75 }, c, t * 1.3, 16);
        dl:AddLine({ cx - r * 0.2, cy - r * 0.75 }, { cx - r * 0.2, cy + r * 0.75 }, c, t * 0.7);
    end,
    [3] = function (dl, cx, cy, r, c, t)   -- ammo: an arrow
        dl:AddLine({ cx - r * 0.6, cy + r * 0.6 }, { cx + r * 0.55, cy - r * 0.55 }, c, t);
        dl:AddTriangleFilled({ cx + r * 0.7, cy - r * 0.7 }, { cx + r * 0.2, cy - r * 0.5 }, { cx + r * 0.5, cy - r * 0.2 }, c);
        dl:AddLine({ cx - r * 0.6, cy + r * 0.6 }, { cx - r * 0.6, cy + r * 0.25 }, c, t);
        dl:AddLine({ cx - r * 0.6, cy + r * 0.6 }, { cx - r * 0.25, cy + r * 0.6 }, c, t);
    end,
    [4] = function (dl, cx, cy, r, c, t)   -- head: a hat
        dl:AddBezierCubic({ cx - r * 0.45, cy + r * 0.25 }, { cx - r * 0.45, cy - r * 0.65 }, { cx + r * 0.45, cy - r * 0.65 }, { cx + r * 0.45, cy + r * 0.25 }, c, t, 16);
        dl:AddLine({ cx - r * 0.75, cy + r * 0.3 }, { cx + r * 0.75, cy + r * 0.3 }, c, t);
    end,
    [5] = function (dl, cx, cy, r, c, t)   -- body: a tunic
        local p = { { -0.3, -0.65 }, { -0.75, -0.35 }, { -0.55, 0.0 }, { -0.4, -0.12 }, { -0.4, 0.7 }, { 0.4, 0.7 },
            { 0.4, -0.12 }, { 0.55, 0.0 }, { 0.75, -0.35 }, { 0.3, -0.65 }, { 0, -0.45 } };
        for k = 1, #p do
            local a, b = p[k], p[k % #p + 1];
            dl:AddLine({ cx + a[1] * r, cy + a[2] * r }, { cx + b[1] * r, cy + b[2] * r }, c, t);
        end
    end,
    [6] = function (dl, cx, cy, r, c, t)   -- hands: a glove
        dl:AddRect({ cx - r * 0.35, cy - r * 0.1 }, { cx + r * 0.35, cy + r * 0.7 }, c, r * 0.15, 0, t);
        for k = -1, 1 do dl:AddLine({ cx + k * r * 0.22, cy - r * 0.1 }, { cx + k * r * 0.22, cy - r * 0.65 }, c, t); end
        dl:AddLine({ cx - r * 0.35, cy + r * 0.15 }, { cx - r * 0.65, cy - r * 0.2 }, c, t);
    end,
    [7] = function (dl, cx, cy, r, c, t)   -- legs: trousers
        local p = { { -0.45, -0.65 }, { 0.45, -0.65 }, { 0.5, 0.7 }, { 0.12, 0.7 }, { 0, -0.15 }, { -0.12, 0.7 }, { -0.5, 0.7 } };
        for k = 1, #p do
            local a, b = p[k], p[k % #p + 1];
            dl:AddLine({ cx + a[1] * r, cy + a[2] * r }, { cx + b[1] * r, cy + b[2] * r }, c, t);
        end
    end,
    [8] = function (dl, cx, cy, r, c, t)   -- feet: a boot
        local p = { { -0.35, -0.7 }, { 0.1, -0.7 }, { 0.1, 0.2 }, { 0.7, 0.35 }, { 0.7, 0.65 }, { -0.35, 0.65 } };
        for k = 1, #p do
            local a, b = p[k], p[k % #p + 1];
            dl:AddLine({ cx + a[1] * r, cy + a[2] * r }, { cx + b[1] * r, cy + b[2] * r }, c, t);
        end
    end,
    [9] = function (dl, cx, cy, r, c, t)   -- neck: a pendant on a chain
        dl:AddBezierQuadratic({ cx - r * 0.55, cy - r * 0.6 }, { cx, cy + r * 0.35 }, { cx + r * 0.55, cy - r * 0.6 }, c, t, 14);
        dl:AddQuadFilled({ cx, cy + r * 0.1 }, { cx + r * 0.2, cy + r * 0.38 }, { cx, cy + r * 0.66 }, { cx - r * 0.2, cy + r * 0.38 }, c);
    end,
    [10] = function (dl, cx, cy, r, c, t)   -- waist: a belt and buckle
        dl:AddLine({ cx - r * 0.8, cy - r * 0.15 }, { cx + r * 0.8, cy - r * 0.15 }, c, t);
        dl:AddLine({ cx - r * 0.8, cy + r * 0.2 }, { cx + r * 0.8, cy + r * 0.2 }, c, t);
        dl:AddRect({ cx - r * 0.22, cy - r * 0.32 }, { cx + r * 0.22, cy + r * 0.37 }, c, 0, 0, t);
    end,
    [11] = function (dl, cx, cy, r, c, t)   -- ear: an earring
        dl:AddCircle({ cx, cy - r * 0.35 }, r * 0.18, c, 12, t);
        dl:AddLine({ cx, cy - r * 0.17 }, { cx, cy + r * 0.1 }, c, t);
        dl:AddCircle({ cx, cy + r * 0.38 }, r * 0.28, c, 16, t);
    end,
    [13] = function (dl, cx, cy, r, c, t)   -- ring: a band and its stone
        dl:AddCircle({ cx, cy + r * 0.15 }, r * 0.45, c, 20, t);
        dl:AddQuadFilled({ cx, cy - r * 0.62 }, { cx + r * 0.2, cy - r * 0.42 }, { cx, cy - r * 0.22 }, { cx - r * 0.2, cy - r * 0.42 }, c);
    end,
    [15] = function (dl, cx, cy, r, c, t)   -- back: a cape
        dl:AddLine({ cx - r * 0.3, cy - r * 0.65 }, { cx + r * 0.3, cy - r * 0.65 }, c, t);
        dl:AddBezierQuadratic({ cx - r * 0.3, cy - r * 0.65 }, { cx - r * 0.55, cy }, { cx - r * 0.65, cy + r * 0.7 }, c, t, 12);
        dl:AddBezierQuadratic({ cx + r * 0.3, cy - r * 0.65 }, { cx + r * 0.55, cy }, { cx + r * 0.65, cy + r * 0.7 }, c, t, 12);
        dl:AddBezierQuadratic({ cx - r * 0.65, cy + r * 0.7 }, { cx, cy + r * 0.55 }, { cx + r * 0.65, cy + r * 0.7 }, c, t, 12);
    end,
};
SLOT_ART[12], SLOT_ART[14] = SLOT_ART[11], SLOT_ART[13];
M.SLOT_ART = SLOT_ART;

-- XIV's own empty-slot silhouettes (Character's part list 12: 18 weapon, 19 shield, 20 head, 21 body,
-- 22 hands, 23 waist, 24 legs, 25 feet, 26 earring, 27 neck, 28 wrists, 29 ring), by XI's slot. Both
-- earrings share one, both rings one, as in XIV; ranged, ammo and back have none: XIHQ's line art.
local XIV_SLOT = {
    [0] = 18, [1] = 19, [4] = 20, [5] = 21, [6] = 22, [7] = 24, [8] = 25,
    [9] = 27, [10] = 23, [11] = 26, [12] = 26, [13] = 29, [14] = 29,
};
M.XIV_SLOT = XIV_SLOT;
M.XIV_SLOT_SIZE = 0.67;   -- the silhouette's share of the slot (32 in XIV's 48)
-- XIV's silhouettes are black shadows; drawn white instead (gfx.white), as light as the line art beside them
M.XIV_SLOT_ALPHA, M.XIV_SLOT_ALPHA_HOVER = 0.62, 0.85;

---An empty gear slot: sunk into the panel, the slot's picture in faint grey (XIV's own, when imported).
local function emptyGear(dl, slot, x0, y0, x1, y1, hover)
    theme.emptySlot(dl, x0, y0, x1, y1, hover);
    local n = XIV_SLOT[slot];
    local tex, u0, v0, u1, v1;
    if n then tex, u0, v0, u1, v1 = theme.raw({ 'Character', 12, n }); end
    if tex then
        local half = (x1 - x0) * M.XIV_SLOT_SIZE / 2;
        local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2;
        local white = gfx.white(tex);
        local col = white and theme.u32({ 1, 1, 1 }, hover and M.XIV_SLOT_ALPHA_HOVER or M.XIV_SLOT_ALPHA)
            or (hover and 0xFFFFFFFF or 0xE6FFFFFF);
        dl:AddImage((white or tex).ptr, { cx - half, cy - half }, { cx + half, cy + half }, { u0, v0 }, { u1, v1 }, col);
        return;
    end
    local art = SLOT_ART[slot];
    if art then
        local r = (x1 - x0) * 0.34;
        art(dl, (x0 + x1) / 2, (y0 + y1) / 2, r, theme.u32({ 1, 1, 1 }, hover and 0.42 or 0.30), math.max(1, 1.6 * theme.s));
    end
end
M.emptyGear = emptyGear;   -- (the Check window's empty slots too)

---Something dropped on a gear slot: wear it there, if it goes there.
local function dropOn(slot, d)
    if not d or d.kind ~= 'item' or not d.gear then return; end
    if d.gear.worn == slot then return; end
    local r = game.itemRes(d.id);
    if not game.goesIn(r, slot) then
        game.say(('%s doesn\'t go in %s.'):format(d.name or 'That', game.SLOTS[slot].label));
        return;
    end
    local it = { id = d.id, name = d.name, bag = d.gear.bag, index = d.gear.index, res = r };
    local act, why = game.action(it, nil);
    if act ~= 'equip' and not d.gear.worn then
        if why then game.say(why); end
        return;
    end
    game.equipItem(it, slot);
end

-- (16 gear slots a frame: one options table, one empty-slot face, their ids made once)
local AT = { 0, 0 };
local GEAR_OPTS = { selected = false, draw = nil };
local emptySlot;
local function emptyFace(dl, x0, y0, x1, y1, hov) emptyGear(dl, emptySlot, x0, y0, x1, y1, hov); end
local gearIds = {};
local function gearId(slot)
    local id = gearIds[slot];
    if not id then id = '##eq' .. slot; gearIds[slot] = id; end
    return id;
end

local function gearColumn(col, x, y, size, gap)
    local a = armoury();
    local picking = wm.isOpen('armoury');
    for row, slot in ipairs(col) do
        AT[1], AT[2] = x, y + (row - 1) * (size + gap);
        imgui.SetCursorScreenPos(AT);
        local eq = game.equipped(slot);
        local icon = eq and gfx.item(eq.id) or nil;
        GEAR_OPTS.selected = picking and a.slot == slot;
        GEAR_OPTS.draw = not icon and emptyFace or nil;
        emptySlot = slot;
        local hover, click, rclick, dbl, box = W.slot(gearId(slot), size, icon, GEAR_OPTS);
        if eq and not W.drag and imgui.IsItemActive() then   -- (its table made only once pressed)
            W.dragSource({ kind = 'item', id = eq.id, name = eq.name, icon = icon,
                gear = { bag = eq.bag, index = eq.index, worn = slot, fromSlot = true } });
        end
        if hover and not W.drag then
            if eq then
                items.tip(eq.res, { note = game.SLOTS[slot].label .. ', from ' .. game.bagName(eq.bag), bag = eq.bag,
                    index = eq.index, worn = true,
                    hint = { 'Click: other gear  ·  Double-click: take off  ·  Drag: move or take off', theme.C.dim } });
            else
                W.tip({ { game.SLOTS[slot].label, theme.C.gold, 15, true },
                    { 'Empty', theme.C.dim, 13 } });
            end
        end
        if click or rclick then a.show(slot); end
        if dbl and eq then game.unequip(slot); end
        dropOn(slot, W.dropTarget(box));
    end
end

-- FFXI's attributes by name, in FFXIV's colours (body green, mind pink).
local STAT_NAMES = { 'Strength', 'Dexterity', 'Vitality', 'Agility', 'Intelligence', 'Mind', 'Charisma' };
local function statColour(i) return i <= 4 and theme.C.phys or theme.C.mental; end

local function statRow(dl, x, y, w, label, value, bonus, col)
    W.text(dl, x, y, label, col or theme.C.text, 14);
    local v = tostring(value);
    if bonus and bonus ~= 0 then
        local b = (bonus > 0 and '+' or '') .. bonus;
        W.textRight(dl, x + w, y, b, bonus > 0 and theme.C.good or theme.C.bad, 12);
        W.textRight(dl, x + w - W.measure(b, 12) - 5 * theme.s, y, v, theme.C.text, 14);
    else
        W.textRight(dl, x + w, y, v, theme.C.text, 14);
    end
end

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

---HP and MP as FFXIV shows them: a label, the amount over a thin coloured bar, the most under it.
local function vital(dl, x, y, w, label, cur, max, col)
    local s = theme.s;
    W.text(dl, x, y + 4 * s, label, theme.C.text, 15, 'number');
    W.textRight(dl, x + w, y - 4 * s, tostring(cur), theme.C.text, 26);
    local by = y + 26 * s;
    dl:AddRectFilled({ x, by }, { x + w, by + 3 * s }, theme.u32({ 0, 0, 0 }, 0.6));
    local f = max > 0 and math.max(0, math.min(1, cur / max)) or 0;
    dl:AddRectFilledMultiColor({ x, by }, { x + w * f, by + 3 * s },
        theme.u32(col, 0.75), theme.u32(col), theme.u32(col), theme.u32(col, 0.75));
    W.textRight(dl, x + w, y + 28 * s, tostring(max), theme.C.accent, 26);
end

local function vitals(dl, me, x, y, w, h)
    local s = theme.s;
    panel(dl, x, y, x + w, y + h);
    local cw = (w - 3 * 18 * s) / 2;
    vital(dl, x + 18 * s, y + 10 * s, cw, 'HP', me.hp, me.hpMax, theme.C.hp);
    vital(dl, x + 18 * s * 2 + cw, y + 10 * s, cw, 'MP', me.mp, me.mpMax, theme.C.mp);
end

---The attributes, under headings, as FFXIV's Character window lists them.
local function stats(dl, me, x, y, w, h)
    local s = theme.s;
    local st = game.stats();
    if not st then return; end
    local cx, cw = x + 4 * s, w - 8 * s;
    local gap = 22 * s;
    local half = (cw - gap) / 2;
    local cy = y;
    local row = 23 * s;

    cy = W.headingAt(dl, cx, cy, cw, 'Attributes', 'figure');
    for i, name in ipairs(STAT_NAMES) do
        local col, r = (i <= 4) and 0 or 1, (i <= 4) and (i - 1) or (i - 5);
        statRow(dl, cx + 6 * s + col * (half + gap), cy + r * row, half - 6 * s, name, st.base[i], st.bonus[i], statColour(i));
    end
    cy = cy + 4 * row + 12 * s;

    local left = W.headingAt(dl, cx, cy, half, 'Offensive Properties', 'sword');
    W.headingAt(dl, cx + half + gap, cy, half, 'Defensive Properties', 'shield');
    statRow(dl, cx + 6 * s, left, half - 6 * s, 'Attack', st.attack);
    statRow(dl, cx + half + gap + 6 * s, left, half - 6 * s, 'Defense', st.defense);
    cy = left + row + 12 * s;

    cy = W.headingAt(dl, cx, cy, cw, 'Elemental Resistance', 'orb');
    for i, name in ipairs(game.ELEMENTS) do
        local col, r = (i - 1) % 2, math.floor((i - 1) / 2);
        local rx, ry = cx + 6 * s + col * (half + gap), cy + r * row;
        require('modules.ui.elements').draw(dl, rx - 1 * s, ry + 2 * s, 16 * s, i - 1);   -- the game's own icon
        W.text(dl, rx + 21 * s, ry, name, theme.C.text, 14);
        W.textRight(dl, rx + half - 6 * s, ry, tostring(st.resist[i]), theme.C.text, 14);
    end
    cy = cy + 4 * row + 12 * s;

    if st.expNeeded > 0 then
        cy = W.headingAt(dl, cx, cy, cw, 'Experience', 'star');
        W.text(dl, cx + 6 * s, cy, 'EXP', theme.C.text, 14, 'number');
        W.textRight(dl, cx + cw, cy, ('%d / %d'):format(st.exp, st.expNeeded), theme.C.text, 14, 'number');
        cy = cy + 22 * s;
        theme.gauge(dl, cx + 6 * s, cy, cx + cw, cy + 7 * s, st.exp / st.expNeeded, theme.C.cast);
        W.textRight(dl, cx + cw, cy + 12 * s, ('%d to the next level'):format(math.max(0, st.expNeeded - st.exp)), theme.C.dim, 13);
    end
end

---The level and job over the gear, as FFXIV's: crest, LEVEL n, the job's name in gold.
local function banner(dl, me, x, y, w, h)
    local s = theme.s;
    panel(dl, x, y, x + w, y + h);
    local r = h * 0.36;
    local cx, cy = x + 12 * s + r, y + h / 2;
    dl:AddCircleFilled({ cx, cy }, r, theme.u32({ 0.10, 0.09, 0.08 }, 0.95), 32);
    dl:AddCircle({ cx, cy }, r, theme.u32(theme.C.gold, 0.9), 32, 1.5 * s);
    W.textCentre(dl, cx, cy - 8 * s, game.job(me.job), theme.C.title, 18, 'title');
    local tx = cx + r + 14 * s;
    W.text(dl, tx, y + 6 * s, 'LEVEL ' .. me.level, theme.C.text, 15, 'number');
    W.text(dl, tx, y + 22 * s, (game.JOB_NAMES[me.job] or game.job(me.job)), theme.C.gold, 25, 'label');
    if me.sub > 0 then
        local sub = ('%s %d'):format(game.JOB_NAMES[me.sub] or game.job(me.sub), me.subLevel);
        W.textRight(dl, x + w - 14 * s, y + 6 * s, 'SUPPORT', theme.C.dim, 13, 'number');
        W.textRight(dl, x + w - 14 * s, y + 24 * s, sub, theme.C.gold, 18, 'label');
    end
end

---Your job's crest: a ringed medallion with the job's letters and your level.
local function crest(dl, cx, cy, r, me)
    local s = theme.s;
    -- rays behind it
    for k = 0, 7 do
        local a = k * math.pi / 4 + math.pi / 8;
        local len = (k % 2 == 0) and r * 1.38 or r * 1.18;
        dl:AddTriangleFilled(
            { cx + math.cos(a) * len, cy + math.sin(a) * len },
            { cx + math.cos(a + 0.16) * r * 0.8, cy + math.sin(a + 0.16) * r * 0.8 },
            { cx + math.cos(a - 0.16) * r * 0.8, cy + math.sin(a - 0.16) * r * 0.8 },
            theme.u32(theme.C.gold, k % 2 == 0 and 0.45 or 0.25));
    end
    dl:AddCircleFilled({ cx, cy }, r, theme.u32({ 0.09, 0.08, 0.07 }, 0.97), 48);
    dl:AddCircleFilled({ cx, cy - r * 0.25 }, r * 0.72, theme.u32({ 1, 0.9, 0.7 }, 0.04), 48);
    dl:AddCircle({ cx, cy }, r, theme.u32(theme.C.accent, 0.9), 48, 2.5 * s);
    dl:AddCircle({ cx, cy }, r - 6 * s, theme.u32(theme.C.gold, 0.45), 48, 1 * s);
    W.textCentre(dl, cx, cy - 26 * s, game.job(me.job), theme.C.title, 30, 'title');
    W.textCentre(dl, cx, cy + 14 * s, 'Lv.' .. me.level, theme.C.accent, 15, 'number');
end

local function infoRow(dl, x, y, w, label, value)
    if not value then return y; end
    W.text(dl, x, y, label, theme.C.dim, 13);
    W.textRight(dl, x + w, y, value, theme.C.text, 14);
    return y + 23 * theme.s;
end

---The middle, between the gear: crest, job, who you are, your weapon.
local function centrepiece(dl, me, x0, y0, x1, y1)
    local s = theme.s;
    panel(dl, x0, y0, x1, y1);
    -- a faint gold glow fading down, in the panel's rounded shape
    local g, gy = theme.C.gold, y0 + (y1 - y0) * 0.45;
    theme.roundFill(dl, x0 + 1, y0 + 1, x1 - 1, y1 - 1, 5 * s - 1, { g[1], g[2], g[3], 0 },
        { top = { g[1], g[2], g[3], 0.10 }, till = gy, cut = { x0, y0, x1, gy } });
    local cx, w = (x0 + x1) / 2, x1 - x0;
    local px, pw = x0 + 16 * s, w - 32 * s;

    local r = math.min(64 * s, w * 0.24);
    crest(dl, cx, y0 + 28 * s + r * 1.2, r, me);
    local y = y0 + 28 * s + r * 2.7;

    theme.rule(dl, px, px + pw, y);
    y = y + 10 * s;

    local p = game.profile();
    y = infoRow(dl, px, y, pw, 'Race', p.race and (p.race .. (p.gender and (' (' .. p.gender .. ')') or '')) or nil);
    y = infoRow(dl, px, y, pw, 'Nation', p.nation);
    y = infoRow(dl, px, y, pw, 'Rank', p.rank and tostring(p.rank) or nil);
    y = infoRow(dl, px, y, pw, 'Title', p.title);
    y = y + 6 * s;
    theme.rule(dl, px, px + pw, y);
    y = y + 10 * s;

    -- the weapon in hand
    local wpn = game.equipped(0);
    W.label(dl, px, y, 'WEAPON', 13);
    y = y + 20 * s;
    if wpn then
        W.text(dl, px, y, wpn.name, theme.C.title, 15);
        local dmg, delay = game.weaponStats(wpn.res);
        if dmg then
            y = y + 22 * s;
            W.text(dl, px, y, ('DMG %d   Delay %s'):format(dmg, delay and tostring(delay) or '-'), theme.C.gold, 13);
        end
    else
        W.text(dl, px, y, 'Bare hands', theme.C.dim, 14);
    end

    -- how much you wear
    local worn = 0;
    for slot = 0, 15 do if game.equipped(slot) then worn = worn + 1; end end
    W.textCentre(dl, cx, y1 - 28 * s, ('Gear: %d of 16 slots'):format(worn), theme.C.dim, 13);
end

local function attributes(win, x, y, bottom)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local me = game.me();
    local sw = STATS_W * s;

    -- left: HP and MP, then the attributes
    local vh = 80 * s;
    vitals(dl, me, x, y, sw, vh);
    stats(dl, me, x, y + vh + 12 * s, sw, bottom - y - vh - 12 * s);

    -- right: level and job, then the gear either side of the centrepiece
    local gx = x + sw + 18 * s;
    local gw = x + win.w - gx;
    local bh = 58 * s;
    local barH = 32 * s;
    gearSetBar(dl, gx, y, gw, barH);
    y = y + barH + 8 * s;
    banner(dl, me, gx, y, gw, bh);
    local top = y + bh + 12 * s;
    local gap = 8 * s;
    local size = math.max(36 * s, math.min(52 * s, (bottom - top - 7 * gap) / 8));   -- eight slots fit the height
    local colH = 8 * size + 7 * gap;
    local gy = top + math.max(0, (bottom - top - colH) / 2);
    local lx, rx = gx, gx + gw - size;
    centrepiece(dl, me, lx + size + 10 * s, gy, rx - 10 * s, gy + colH);
    gearColumn(M.LEFT, lx, gy, size, gap);
    gearColumn(M.RIGHT, rx, gy, size, gap);
end

-- The pages, as FFXIV's Character window's tabs (FFXI's Status menu's contents).
M.PAGES = { 'Attributes', 'Profile', 'Classes/Jobs', 'Skills', 'Merits', 'Reputation' };
M.page = 1;

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    M.frame = win.win;   -- where the window is drawn (the Gear Set List docks to it)
    if not game.me() then W.empty(dl, win.x + win.w / 2, win.y + win.h / 2, 'Not in the world.'); return; end
    local x, y = win.x, win.y + 6 * s;
    imgui.SetCursorScreenPos({ x, y });
    M.page = W.tabs('##charpage', M.PAGES, M.page, win.w);
    y = y + 42 * s;
    local bottom = win.y + win.h - 8 * s;
    if M.page == 1 then
        attributes(win, x, y, bottom);
        W.reach(x, bottom);
        imgui.Dummy({ 1, 1 });
        return;
    end
    -- the other pages scroll when they run longer than the window
    local pages = require('modules.ui.windows.charpages');
    local fn = ({ pages.profile, pages.jobs, pages.skills, pages.merits, pages.reputation })[M.page - 1];
    imgui.SetCursorScreenPos({ x, y });
    if imgui.BeginChild('##charpage' .. M.page, { win.w, bottom - y }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local cx, cy = imgui.GetCursorScreenPos();
        local cdl = imgui.GetWindowDrawList();
        local ok, used = pcall(fn, cdl, cx, cy, win.w - 12 * s, bottom - y - 4 * s);
        if not ok then imgui.TextColored(theme.C.bad, tostring(used)); used = 0; end
        W.reach(cx, cy + (tonumber(used) or 0));
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
end

M.def = { id = 'character', title = 'Character', w = 840, h = 660, x = 0.06, y = 0.10, draw = draw,
    subtitle = function () local me = game.me(); return me and me.name or nil; end };

return M;
