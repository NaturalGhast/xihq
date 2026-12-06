--[[
* xifui - Character, laid out as FFXIV's: your attributes on a panel to the left; to the right your gear in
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
local HEAD    = 64;    -- name and jobs above everything

local function armoury() return require('modules.ui.windows.armoury'); end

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

local function gearColumn(col, x, y, size, gap)
    local a = armoury();
    local picking = wm.isOpen('armoury');
    for row, slot in ipairs(col) do
        imgui.SetCursorScreenPos({ x, y + (row - 1) * (size + gap) });
        local eq = game.equipped(slot);
        local icon = eq and gfx.item(eq.id) or nil;
        local hover, click, rclick, dbl, box = W.slot('##eq' .. slot, size, icon, {
            selected = picking and a.slot == slot,
            draw = not icon and function (dl, x0, y0, x1, y1, hov)
                theme.slot(dl, x0, y0, x1, y1, nil, hov);
                W.textCentre(dl, (x0 + x1) / 2, (y0 + y1) / 2 - 8 * theme.s, game.SLOTS[slot].label, theme.C.dim, 11);
            end or nil,
        });
        if eq then
            W.dragSource({ kind = 'item', id = eq.id, name = eq.name, icon = icon,
                gear = { bag = eq.bag, index = eq.index, worn = slot, fromSlot = true } });
        end
        if hover and not W.drag then
            if eq then
                items.tip(eq.res, { note = game.SLOTS[slot].label .. ', from ' .. game.bagName(eq.bag),
                    hint = { 'Click: other gear  ·  Double-click: take off  ·  Drag: move or take off', theme.C.dim } });
            else
                W.tip({ { game.SLOTS[slot].label, theme.C.gold, 15, true },
                    { 'Empty. Click for gear that fits, or drop a piece here.', theme.C.dim, 13 } });
            end
        end
        if click or rclick then a.show(slot); end
        if dbl and eq then game.unequip(slot); end
        dropOn(slot, W.dropTarget(box));
    end
end

local function statRow(dl, x, y, w, label, value, bonus)
    W.text(dl, x, y, label, theme.C.dim, 14);
    local v = tostring(value);
    if bonus and bonus ~= 0 then
        local b = (bonus > 0 and '+' or '') .. bonus;
        W.textRight(dl, x + w, y, b, bonus > 0 and theme.C.good or theme.C.bad, 14);
        W.textRight(dl, x + w - W.measure(b .. ' ', 14), y, v, theme.C.text, 14, true);
    else
        W.textRight(dl, x + w, y, v, theme.C.text, 14, true);
    end
end

local function section(dl, x, y, w, title)
    W.text(dl, x, y, title, theme.C.gold, 15, true);
    theme.rule(dl, x, x + w, y + 22 * theme.s);
    return y + 30 * theme.s;
end

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.28), 6 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32(theme.C.line, 0.35), 6 * s, 0, 1 * s);
end

---The attributes panel.
local function stats(dl, me, x, y, w, h)
    local s = theme.s;
    panel(dl, x, y, x + w, y + h);
    local st = game.stats();
    if not st then return; end
    local cx, cw = x + 14 * s, w - 28 * s;
    local half = (cw - 16 * s) / 2;
    local cy = y + 12 * s;

    cy = section(dl, cx, cy, cw, 'Attributes');
    for i, name in ipairs(game.STATS) do
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2);
        statRow(dl, cx + col * (half + 16 * s), cy + row * 22 * s, half, name, st.base[i], st.bonus[i]);
    end
    cy = cy + 4 * 22 * s + 10 * s;

    cy = section(dl, cx, cy, cw, 'Offense & Defense');
    statRow(dl, cx, cy, half, 'Attack', st.attack);
    statRow(dl, cx + half + 16 * s, cy, half, 'Defense', st.defense);
    cy = cy + 22 * s;
    statRow(dl, cx, cy, half, 'HP', me.hpMax);
    statRow(dl, cx + half + 16 * s, cy, half, 'MP', me.mpMax);
    cy = cy + 32 * s;

    cy = section(dl, cx, cy, cw, 'Resistances');
    for i, name in ipairs(game.ELEMENTS) do
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2);
        local c = W.ELEMENT[i - 1];
        local rx, ry = cx + col * (half + 16 * s), cy + row * 22 * s;
        dl:AddCircleFilled({ rx + 6 * s, ry + 9 * s }, 5 * s, theme.u32(c), 12);
        W.text(dl, rx + 16 * s, ry, name, theme.C.dim, 14);
        W.textRight(dl, rx + half, ry, tostring(st.resist[i]), theme.C.text, 14, true);
    end
    cy = cy + 4 * 22 * s + 10 * s;

    if st.expNeeded > 0 then
        cy = section(dl, cx, cy, cw, 'Experience');
        W.text(dl, cx, cy, ('%d / %d'):format(st.exp, st.expNeeded), theme.C.text, 14);
        W.textRight(dl, cx + cw, cy, ('%d to next level'):format(math.max(0, st.expNeeded - st.exp)), theme.C.dim, 13);
        cy = cy + 22 * s;
        theme.gauge(dl, cx, cy, cx + cw, cy + 8 * s, st.exp / st.expNeeded, theme.C.cast);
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
    W.textCentre(dl, cx, cy - 26 * s, game.job(me.job), theme.C.title, 34, true);
    W.textCentre(dl, cx, cy + 16 * s, 'Lv.' .. me.level, theme.C.accent, 15, true);
end

local function infoRow(dl, x, y, w, label, value)
    if not value then return y; end
    W.text(dl, x, y, label, theme.C.dim, 13);
    W.textRight(dl, x + w, y, value, theme.C.text, 14);
    return y + 22 * theme.s;
end

---The middle, between the gear: crest, job, who you are, your weapon.
local function centrepiece(dl, me, x0, y0, x1, y1)
    local s = theme.s;
    panel(dl, x0, y0, x1, y1);
    dl:AddRectFilledMultiColor({ x0 + 1, y0 + 1 }, { x1 - 1, y0 + (y1 - y0) * 0.45 },
        theme.u32(theme.C.gold, 0.10), theme.u32(theme.C.gold, 0.10), theme.u32(theme.C.gold, 0), theme.u32(theme.C.gold, 0));
    local cx, w = (x0 + x1) / 2, x1 - x0;
    local px, pw = x0 + 16 * s, w - 32 * s;

    local r = math.min(64 * s, w * 0.24);
    crest(dl, cx, y0 + 28 * s + r * 1.2, r, me);
    local y = y0 + 28 * s + r * 2.6;

    W.textCentre(dl, cx, y, game.JOB_NAMES[me.job] or game.job(me.job), theme.C.title, 20, true);
    y = y + 28 * s;
    if me.sub > 0 then
        W.textCentre(dl, cx, y, ('Support: %s Lv.%d'):format(game.JOB_NAMES[me.sub] or game.job(me.sub), me.subLevel), theme.C.gold, 13);
    else
        W.textCentre(dl, cx, y, 'No support job', theme.C.dim, 13);
    end
    y = y + 28 * s;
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
    W.text(dl, px, y, 'Weapon', theme.C.dim, 13);
    y = y + 20 * s;
    if wpn then
        W.text(dl, px, y, wpn.name, theme.C.text, 15, true);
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

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local me = game.me();
    if not me then imgui.TextColored(theme.C.dim, 'Not in the world.'); return; end
    local x, y = win.x, win.y;

    -- name and jobs
    W.text(dl, x, y + 2 * s, me.name, theme.C.title, 22, true);
    local jobs = ('Lv.%d %s'):format(me.level, game.JOB_NAMES[me.job] or game.job(me.job));
    if me.sub > 0 then jobs = jobs .. (' / %s %d'):format(game.job(me.sub), me.subLevel); end
    W.text(dl, x, y + 32 * s, jobs, theme.C.gold, 15);

    local top = y + HEAD * s;
    local bottom = y + win.h - 2 * s;
    local sw = STATS_W * s;
    stats(dl, me, x, top, sw, bottom - top);

    -- the gear either side of the centrepiece
    local size, gap = 52 * s, 8 * s;
    local colH = 8 * size + 7 * gap;
    local gx = x + sw + 16 * s;
    local gw = x + win.w - gx;
    local gy = top + math.max(0, (bottom - top - colH) / 2);
    centrepiece(dl, me, gx + size + 10 * s, gy, gx + gw - size - 10 * s, gy + colH);
    gearColumn(M.LEFT, gx, gy, size, gap);
    gearColumn(M.RIGHT, gx + gw - size, gy, size, gap);

    imgui.SetCursorScreenPos({ x, bottom });
    imgui.Dummy({ 1, 1 });
end

M.def = { id = 'character', title = 'Character', w = 820, h = 640, x = 0.06, y = 0.10, draw = draw };

return M;
