--[[
* xifui - Character: your gear either side (as FFXIV lays it out) and your attributes between.
* Hover a piece for its details; click a slot for what else you could wear there.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local items = require('modules.ui.windows.itemtip');

local LEFT  = { 0, 4, 5, 6, 10, 7, 8, 15 };    -- main, head, body, hands, waist, legs, feet, back
local RIGHT = { 1, 2, 3, 9, 11, 12, 13, 14 };   -- sub, ranged, ammo, neck, ears, rings

local function slotMenu(slot)
    local list = game.candidates(slot);
    local menuItems = {};
    for k, it in ipairs(list) do
        if k > 14 then break; end
        local lvl = it.res and it.res.Level or 0;
        menuItems[#menuItems + 1] = { ('%s%s'):format(it.name, lvl > 0 and ('  (Lv.' .. lvl .. ')') or ''), function ()
            game.run(game.equipCommand(slot, it.name));
        end };
    end
    if #menuItems == 0 then menuItems[1] = { 'Nothing in your bags fits here.', function () end, true }; end
    W.openMenu(game.SLOTS[slot].label, menuItems);
end

local function gearColumn(col, x, y, size, gap)
    for row, slot in ipairs(col) do
        imgui.SetCursorScreenPos({ x, y + (row - 1) * (size + gap) });
        local eq = game.equipped(slot);
        local icon = eq and gfx.item(eq.id) or nil;
        local hover, click, rclick, _, box = W.slot('##eq' .. slot, size, icon, {
            draw = not icon and function (dl, x0, y0, x1, y1, hov)
                theme.slot(dl, x0, y0, x1, y1, nil, hov);
                W.textCentre(dl, (x0 + x1) / 2, (y0 + y1) / 2 - 8 * theme.s, game.SLOTS[slot].label, theme.C.dim, 11);
            end or nil,
        });
        if hover then
            if eq then items.tip(eq.res, eq.id, game.SLOTS[slot].label, nil, 'Click: change');
            else W.tip({ { game.SLOTS[slot].label, theme.C.gold, 15, true }, { 'Empty. Click for gear that fits.', theme.C.dim, 13 } }); end
        end
        if click or rclick then slotMenu(slot); end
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

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local me = game.me();
    if not me then imgui.TextColored(theme.C.dim, 'Not in the world.'); return; end
    local x, y = imgui.GetCursorScreenPos();

    -- name and jobs
    W.text(dl, x, y + 2 * s, me.name, theme.C.title, 22, true);
    local jobs = ('Lv.%d %s'):format(me.level, game.JOB_NAMES[me.job] or game.job(me.job));
    if me.sub > 0 then jobs = jobs .. (' / %s %d'):format(game.job(me.sub), me.subLevel); end
    W.text(dl, x, y + 32 * s, jobs, theme.C.gold, 15);
    theme.rule(dl, x, x + win.w - 4 * s, y + 56 * s);

    local size, gap = 50 * s, 8 * s;
    local top = y + 68 * s;
    gearColumn(LEFT, x, top, size, gap);
    gearColumn(RIGHT, x + win.w - size - 4 * s, top, size, gap);

    -- attributes between the columns
    local st = game.stats();
    local cx = x + size + 22 * s;
    local cw = win.w - (size + 22 * s) * 2 - 4 * s;
    local cy = top;
    if st then
        W.text(dl, cx, cy, 'Attributes', theme.C.gold, 15, true);
        theme.rule(dl, cx, cx + cw, cy + 22 * s);
        cy = cy + 30 * s;
        local half = (cw - 16 * s) / 2;
        for i, name in ipairs(game.STATS) do
            local col = (i - 1) % 2;
            local row = math.floor((i - 1) / 2);
            statRow(dl, cx + col * (half + 16 * s), cy + row * 22 * s, half, name, st.base[i], st.bonus[i]);
        end
        cy = cy + 4 * 22 * s + 10 * s;

        W.text(dl, cx, cy, 'Offense & Defense', theme.C.gold, 15, true);
        theme.rule(dl, cx, cx + cw, cy + 22 * s);
        cy = cy + 30 * s;
        statRow(dl, cx, cy, half, 'Attack', st.attack);
        statRow(dl, cx + half + 16 * s, cy, half, 'Defense', st.defense);
        cy = cy + 22 * s;
        statRow(dl, cx, cy, half, 'HP', me.hpMax);
        statRow(dl, cx + half + 16 * s, cy, half, 'MP', me.mpMax);
        cy = cy + 32 * s;

        W.text(dl, cx, cy, 'Resistances', theme.C.gold, 15, true);
        theme.rule(dl, cx, cx + cw, cy + 22 * s);
        cy = cy + 30 * s;
        for i, name in ipairs(game.ELEMENTS) do
            local col = (i - 1) % 2;
            local row = math.floor((i - 1) / 2);
            local c = W.ELEMENT[i - 1];
            local rx, ry = cx + col * (half + 16 * s), cy + row * 22 * s;
            dl:AddCircleFilled({ rx + 6 * s, ry + 9 * s }, 5 * s, theme.u32(c), 12);
            W.text(dl, rx + 16 * s, ry, name, theme.C.dim, 14);
            W.textRight(dl, rx + half, ry, tostring(st.resist[i]), theme.C.text, 14, true);
        end
        cy = cy + 4 * 22 * s + 10 * s;

        if st.expNeeded > 0 then
            W.text(dl, cx, cy, ('EXP  %d / %d'):format(st.exp, st.expNeeded), theme.C.dim, 13);
            cy = cy + 20 * s;
            theme.gauge(dl, cx, cy, cx + cw, cy + 8 * s, st.exp / st.expNeeded, theme.C.cast);
        end
    end
    imgui.SetCursorScreenPos({ x, top + 8 * (size + gap) });
    imgui.Dummy({ 1, 1 });
end

return { id = 'character', title = 'Character', w = 620, h = 600, x = 0.08, y = 0.12, draw = draw };
