--[[
* xifui - Character, laid out as FFXIV's: your attributes on a panel to the left; to the right your gear
* in two columns either side of your character. The character is the real one: the window leaves that box
* open and the camera goes round in front of you to stand you in it (while you stand still), as the portrait
* camera in modules.camera does. Drag in the box to turn, wheel to come closer.
*
* Click a slot for what else you could wear there (the Armoury Chest opens beside this window).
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

local function chooseSlot(slot)
    local a = armoury();
    if wm.isOpen('armoury') and a.slot == slot then wm.close('armoury'); return; end
    a.show(slot);
end

local function gearColumn(col, x, y, size, gap)
    local a = armoury();
    local picking = wm.isOpen('armoury');
    for row, slot in ipairs(col) do
        imgui.SetCursorScreenPos({ x, y + (row - 1) * (size + gap) });
        local eq = game.equipped(slot);
        local icon = eq and gfx.item(eq.id) or nil;
        local hover, click, rclick = W.slot('##eq' .. slot, size, icon, {
            selected = picking and a.slot == slot,
            draw = not icon and function (dl, x0, y0, x1, y1, hov)
                theme.slot(dl, x0, y0, x1, y1, nil, hov);
                W.textCentre(dl, (x0 + x1) / 2, (y0 + y1) / 2 - 8 * theme.s, game.SLOTS[slot].label, theme.C.dim, 11);
            end or nil,
        });
        if hover then
            if eq then items.tip(eq.res, { note = game.SLOTS[slot].label, hint = 'Click: other gear for this slot' });
            else W.tip({ { game.SLOTS[slot].label, theme.C.gold, 15, true }, { 'Empty. Click for gear that fits.', theme.C.dim, 13 } }); end
        end
        if click or rclick then chooseSlot(slot); end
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

---The attributes panel.
local function stats(dl, me, x, y, w, h)
    local s = theme.s;
    dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32({ 0, 0, 0 }, 0.28), 6 * s);
    dl:AddRect({ x, y }, { x + w, y + h }, theme.u32(theme.C.line, 0.35), 6 * s, 0, 1 * s);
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

---Whether the box shows the character: the setting, a frame that can be opened, and the camera's hooks.
local function wantView()
    return wm.S and wm.S.portrait ~= false and not theme.noHoles and game.view and game.view.ask ~= nil;
end

---The box between the gear: the game shows through it; turned and zoomed with the mouse.
local function viewBox(dl, x0, y0, x1, y1)
    local s = theme.s;
    local io = imgui.GetIO();
    local on, why = false, nil;
    if wantView() then
        game.view.ask({ x0, y0, x1, y1 }, io.DisplaySize.x, io.DisplaySize.y);
        if game.view.on then on, why = game.view.on(); end
    end

    if on then
        -- shade the bottom, so the floor fades into the frame
        local fade = (y1 - y0) * 0.22;
        dl:AddRectFilledMultiColor({ x0, y1 - fade }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0),
            theme.u32({ 0, 0, 0 }, 0), theme.u32({ 0, 0, 0 }, 0.55), theme.u32({ 0, 0, 0 }, 0.55));
    else
        dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32(theme.C.bgDark, 0.9), 6 * s);
        local msg = not wantView() and 'Turn on "Show your character" (/xifui, Windows tab) to see yourself here.'
            or (why == 'moving' and 'Stand still to see your character.')
            or (why == 'looking around' and '')
            or (why == 'game menu' and 'Close the game\'s menu to see your character.')
            or 'Your character appears here.';
        local lines = W.wrap(msg, (x1 - x0) - 40 * s, 14);
        local ty = (y0 + y1) / 2 - #lines * 10 * s;
        for _, line in ipairs(lines) do
            W.textCentre(dl, (x0 + x1) / 2, ty, line, theme.C.dim, 14);
            ty = ty + 20 * s;
        end
    end
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32(theme.C.line, 0.6), 6 * s, 0, 1.2 * s);

    -- drag to turn, wheel to zoom
    imgui.SetCursorScreenPos({ x0, y0 });
    imgui.InvisibleButton('##model', { math.max(1, x1 - x0), math.max(1, y1 - y0) });
    if on and game.view.turn and imgui.IsItemActive() and imgui.IsMouseDragging(0, 1) then
        local dx = wm.dragDelta();
        imgui.ResetMouseDragDelta(0);
        game.view.turn(-dx * 0.012);
    end
    if on and imgui.IsItemHovered() then
        local wheel = io.MouseWheel or 0;
        if wheel ~= 0 and game.view.zoom then game.view.zoom(1.12 ^ wheel); end
        W.textCentre(dl, (x0 + x1) / 2, y1 - 24 * s, 'Drag to turn  ·  Wheel to zoom', theme.C.dim, 12);
    end
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local me = game.me();
    if not me then imgui.TextColored(theme.C.dim, 'Not in the world.'); M.hole = nil; return; end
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

    -- the gear either side of the character
    local size, gap = 52 * s, 8 * s;
    local colH = 8 * size + 7 * gap;
    local gx = x + sw + 16 * s;
    local gw = x + win.w - gx;
    local gy = top + math.max(0, (bottom - top - colH) / 2);
    gearColumn(M.LEFT, gx, gy, size, gap);
    gearColumn(M.RIGHT, gx + gw - size, gy, size, gap);

    local hx0, hx1 = gx + size + 10 * s, gx + gw - size - 10 * s;
    local hy0, hy1 = gy, gy + colH;
    -- the frame's open box (the window manager draws the frame before the body: it uses this next frame)
    M.hole = wantView() and { hx0, hy0, hx1, hy1 } or nil;
    viewBox(dl, hx0, hy0, hx1, hy1);

    imgui.SetCursorScreenPos({ x, bottom });
    imgui.Dummy({ 1, 1 });
end

---The open box in the frame, for the window manager (it draws the frame before the body).
local function hole(x, y)
    if not M.hole or not wantView() then return nil; end
    local frameX, frameY = x - (M.frameX or x), y - (M.frameY or y);
    return { M.hole[1] + frameX, M.hole[2] + frameY, M.hole[3] + frameX, M.hole[4] + frameY };
end

M.def = { id = 'character', title = 'Character', w = 820, h = 640, x = 0.06, y = 0.10, draw = function (win)
    draw(win);
    M.frameX, M.frameY = win.x - 14 * win.s, win.y - 38 * win.s;   -- where the frame was (PAD, TITLE)
end, hole = hole };

return M;
