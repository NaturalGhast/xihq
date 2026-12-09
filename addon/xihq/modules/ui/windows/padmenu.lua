--[[
* XIHQ - the Main Menu a gamepad's Start opens (gamepad mode, modules/pad), as XIV's for a controller (a cross, as
* the PS3's XMB): a band across the upper screen with the main menu's seven categories (Character, Duty, Logs, Travel,
* Party, Social, System) as their round icons, the chosen one larger with its name under it, and its entries hanging
* straight down beneath it; above the band "MAIN MENU" and a line on the entry the pad is on. D-pad left / right: the
* category; up / down: the entry; confirm opens it (the pad goes to what opens); cancel or Start closes the menu.
* The mouse works it too. XIV's own parts (M.P, from the importer) where imported, else drawn.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');

local M = { wm = nil, cat = 1, row = 1 };

M.TOP, M.BAND, M.ROW = 64, 84, 34;   -- 1080p: the title above the band, the band, a list row
M.ICON, M.ICON_ON, M.ICON_GAP = 44, 62, 30;   -- a category's icon, the chosen one's, between them
M.LABEL, M.LIST_W = 28, 330;                  -- the chosen one's name under the band; the list's width

-- XIV's gamepad main menu parts ({ ULD addon, list, part }: modules/ui/theme), once the importer has them; each
-- drawn instead while nil or not imported.
M.P = { band = nil, catGlow = nil, rowHi = nil, bullet = nil };

local function part(dl, key, x0, y0, x1, y1, col)
    local ref = M.P[key];
    return ref ~= nil and theme.piece(dl, ref, x0, y0, x1, y1, col) == true;
end

-- A line for each entry, shown above the band.
M.DESC = {
    ['Actions & Traits'] = 'Abilities, spells, weapon skills and traits.',
    ['Character'] = 'Your stats, profile, jobs, skills, merits and reputation.',
    ['Skills'] = 'Combat and crafting skill levels.',
    ['Merits'] = 'Merit points and what they are spent on.',
    ['Armoury Chest'] = 'The equipment you carry, by slot.',
    ['Inventory'] = 'Your bags and what is in them.',
    ['Gear Set'] = 'Saved sets of equipment.',
    ['Currency'] = 'Gil, points and other currencies.',
    ['Journal'] = 'Missions and quests.',
    ['Trust'] = 'Your Trusts.',
    ['Reputation'] = 'Fame in each nation and area.',
    ['Conquest'] = 'Conquest points and who holds each region.',
    ['Synthesis'] = 'Recipes and crafting.',
    ['Map'] = 'The map of the area.',
    ['Party Members'] = 'Your party and alliance.',
    ['Search'] = 'Find other players.',
    ['Trade'] = 'The trade under way.',
    ['Bazaar'] = "Your bazaar, or browse others'.",
    ['Auction House'] = 'Buy and sell at the Auction House.',
    ['XIHQ Configuration'] = "XI:HQ's settings.",
    ['Native XI Configuration'] = "The game's own settings.",
    ['HUD Layout'] = 'Move and size the HUD.',
    ['Keybinds'] = 'Keys for actions and windows.',
    ['Gamepad / Mouse Mode'] = 'Switch the HUD between the two.',
    ['Help Guide'] = 'How XI:HQ works.',
    ['Original Main Menu'] = "The game's own main menu.",
    ['Controller'] = 'Pad buttons, the cross hotbar and the camera.',
    ['Log Out'] = 'Back to character select.',
    ['Exit Game'] = 'Close the game.',
};

---The categories: { label, entries = { { label, act, off, win } } } (the HUD Main Menu's, Controller added to System).
function M.cats()
    local mm = require('modules.ui.windows.mainmenu');
    local wm = M.wm or require('modules.ui.wm');
    local out = {};
    for _, b in ipairs(mm.BUTTONS) do
        local c = { id = b.id, label = b.label, entries = {}, b = b };
        for _, e in ipairs(b.entries) do
            local off = false;
            if e.off then local ok, v = pcall(e.off); off = ok and v == true; end
            c.entries[#c.entries + 1] = { label = e.label, act = e.act, off = off, win = e.win };
        end
        if b.id == 'system' then
            table.insert(c.entries, math.min(5, #c.entries + 1), { label = 'Controller', act = function ()
                require('modules.ui.windows.xihqconfig').show(wm, 'Controller');
            end, win = 'xihqconfig' });
        end
        out[#out + 1] = c;
    end
    return out;
end

---The menu's height (1080p): the title, the band, the longest list.
function M.height()
    local most = 1;
    local ok, cats = pcall(M.cats);
    if ok then for _, c in ipairs(cats) do most = math.max(most, #c.entries); end end
    return M.TOP + M.BAND + M.LABEL + most * M.ROW + 16;
end

---Moves the pad's place: dc categories, dr rows (both wrapping), in cats.
function M.move(cats, dc, dr)
    local n = #cats;
    if n == 0 then return; end
    M.cat = math.max(1, math.min(M.cat, n));
    if dc ~= 0 then
        M.cat = (M.cat - 1 + dc) % n + 1;
        M.row = 1;
    end
    local m = #cats[M.cat].entries;
    if dr ~= 0 and m > 0 then M.row = (M.row - 1 + dr) % m + 1; end
    M.row = math.max(1, math.min(M.row, math.max(1, m)));
end

---Opens an entry (the menu closed first: what it opens comes on top and takes the pad).
function M.open(e)
    if not e or e.off then return false; end
    (M.wm or require('modules.ui.wm')).close('padmenu');
    local ok, err = pcall(e.act);
    if not ok then print('[XIHQ] ' .. tostring(err)); end
    if e.win then pcall(function () require('modules.pad.nav').go(e.win); end); end
    return true;
end

---A frame's pad input for the menu (n: modules/pad/nav): the D-pad moves, confirm opens. True when it opened one.
function M.padInput(cats, n)
    local d = n.dirNow;
    n.dirNow = nil;
    if d == 'left' then M.move(cats, -1, 0); elseif d == 'right' then M.move(cats, 1, 0);
    elseif d == 'up' then M.move(cats, 0, -1); elseif d == 'down' then M.move(cats, 0, 1); end
    M.move(cats, 0, 0);
    if n.clickNow then
        n.clickNow = false;
        return M.open(cats[M.cat].entries[M.row]);
    end
    return false;
end

-- A button of the menu's own: not one the pad's nav moves between (the menu moves its own way).
local function button(id, x, y, w, h)
    imgui.SetCursorScreenPos({ x, y });
    imgui.InvisibleButton(id, { math.max(1, w), math.max(1, h) });
    return imgui.IsItemHovered(), imgui.IsItemClicked(0);
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local cats = M.cats();
    if #cats == 0 then return; end
    local n = package.loaded['modules.pad.nav'];
    local mine = n and n.here and imgui.IsWindowFocused(ImGuiFocusedFlags_RootAndChildWindows);
    local padUsed = mine and n.padActive and n.padActive();
    if mine and M.padInput(cats, n) then return; end
    M.move(cats, 0, 0);
    local cat = cats[M.cat];
    local x0, x1, y0 = win.win.x, win.win.x + win.win.w, win.y;
    local mm = require('modules.ui.windows.mainmenu');
    -- the band: deep blue, fading out to the sides
    local by0, by1 = y0 + M.TOP * s, y0 + (M.TOP + M.BAND) * s;
    local mid = (x0 + x1) / 2;
    if not part(dl, 'band', x0, by0, x1, by1) then
        local blue = { 0.08, 0.20, 0.40 };
        dl:AddRectFilledMultiColor({ x0, by0 }, { mid, by1 }, theme.u32(blue, 0), theme.u32(blue, 0.85),
            theme.u32(blue, 0.85), theme.u32(blue, 0));
        dl:AddRectFilledMultiColor({ mid, by0 }, { x1, by1 }, theme.u32(blue, 0.85), theme.u32(blue, 0),
            theme.u32(blue, 0), theme.u32(blue, 0.85));
        dl:AddLine({ x0 + (x1 - x0) * 0.15, by1 }, { x1 - (x1 - x0) * 0.15, by1 }, theme.u32(theme.C.gold, 0.35), 1 * s);
    end
    -- the categories' icons across it, centred, the chosen one larger
    local isz, osz, gap = M.ICON * s, M.ICON_ON * s, M.ICON_GAP * s;
    local total = (#cats - 1) * (isz + gap) + osz;
    local px = mid - total / 2;
    local onX, onSize;
    for i, c in ipairs(cats) do
        local on = i == M.cat;
        local size = on and osz or isz;
        local y = by0 + (M.BAND * s - size) / 2;
        local hover, click = button('##padcat' .. i, px, y, size, size);
        if on and not part(dl, 'catGlow', px - 10 * s, y - 10 * s, px + size + 10 * s, y + size + 10 * s) then
            dl:AddCircleFilled({ px + size / 2, y + size / 2 }, size / 2 + 8 * s, theme.u32(theme.C.gold, 0.16), 40);
        end
        if not pcall(mm.drawButton, dl, c.b or {}, px, y, size, hover, on, s) then
            dl:AddCircleFilled({ px + size / 2, y + size / 2 }, size / 2, theme.u32(theme.C.bgDark, 0.9), 32);
        end
        if not on then dl:AddCircleFilled({ px + size / 2, y + size / 2 }, size / 2, theme.u32({ 0, 0, 0 }, hover and 0.1 or 0.3), 32); end
        if click then M.cat, M.row = i, 1; end
        if on then onX, onSize = px, size; end
        px = px + size + gap;
    end
    -- the chosen one's name under it, and its entries hanging down beneath
    local ocx = onX + onSize / 2;
    W.textCentre(dl, ocx, by1 + 4 * s, cat.label, theme.C.gold, 17, true);
    local lw = M.LIST_W * s;
    local lx = math.max(x0 + 12 * s, math.min(ocx - 40 * s, x1 - lw - 12 * s));
    local ly = by1 + M.LABEL * s;
    for r, e in ipairs(cat.entries) do
        local y = ly + (r - 1) * M.ROW * s;
        local rh = M.ROW * s;
        local hover, click = button('##padent' .. r, lx, y, lw, rh);
        if hover and not padUsed then M.row = r; end
        local on = r == M.row;
        if on and not part(dl, 'rowHi', lx, y, lx + lw, y + rh) then
            dl:AddRectFilledMultiColor({ lx, y }, { lx + lw, y + rh }, theme.u32(theme.C.gold, 0.32),
                theme.u32(theme.C.gold, 0), theme.u32(theme.C.gold, 0), theme.u32(theme.C.gold, 0.32));
            dl:AddLine({ lx, y + rh - 1 * s }, { lx + lw * 0.8, y + rh - 1 * s }, theme.u32(theme.C.gold, 0.5), 1 * s);
        end
        local bx, bcy, k = lx + 14 * s, y + rh / 2, 4 * s;   -- a small diamond before each
        if not part(dl, 'bullet', bx - k, bcy - k, bx + k, bcy + k) then
            local col = theme.u32(on and theme.C.accent or theme.C.gold, e.off and 0.35 or (on and 1 or 0.6));
            dl:AddQuadFilled({ bx, bcy - k }, { bx + k, bcy }, { bx, bcy + k }, { bx - k, bcy }, col);
        end
        local size = on and 17 or 16;
        local _, th = W.measure(e.label, size);
        W.text(dl, lx + 28 * s, y + (rh - th) / 2, e.label,
            e.off and theme.C.dim or (on and theme.C.accent or theme.C.text), size, on, true);
        if click then M.open(e); return; end
    end
    -- above the band: the title, and a line on the entry
    local tx = mid - total / 2;
    W.text(dl, tx, y0 + 4 * s, 'MAIN MENU', theme.C.title, 22, true, true);
    local e = cat.entries[M.row];
    if e then
        local r, qy = 9 * s, y0 + 36 * s;
        dl:AddCircleFilled({ tx + r, qy + r }, r, theme.u32(theme.C.bgDark, 0.9));
        dl:AddCircle({ tx + r, qy + r }, r, theme.u32(theme.C.gold, 1), 0, 1.5 * s);
        W.textCentre(dl, tx + r, qy + 1 * s, '?', theme.C.gold, 13, true);
        W.text(dl, tx + 2 * r + 8 * s, qy, M.DESC[e.label] or e.label, theme.C.text, 15, false, true);
    end
end

-- Across the screen near its top, as tall as its longest list.
M.def = {
    id = 'padmenu', title = 'Main Menu', w = 10000, h = 520, x = 0, y = 0.10, resizable = false,
    dock = function (sw, sh)
        local m = require('modules.ui.wm').MARGIN or 0;
        return m, math.floor(sh * 0.10), M.height() * (theme.s or 1);
    end,
    chrome = {
        noTitle = true,
        title = 1,
        close = { 24, M.TOP + (M.BAND - 26) / 2 },
        inset = { 0, 0, 0, 0 },
        frame = function () return true; end,   -- (no frame: the band is drawn with the body)
    },
    draw = draw,
    onOpen = function () M.cat, M.row = 1, 1; end,   -- opens on Character, its first entry
};

---(every entry of every category in order, { label, act })
function M.items()
    local out = {};
    for _, c in ipairs(M.cats()) do
        for _, e in ipairs(c.entries) do out[#out + 1] = { e.label, e.act }; end
    end
    return out;
end

function M.register(wm)
    M.wm = wm;
    if not wm.defs.padmenu then wm.register(M.def); end
end

return M;
