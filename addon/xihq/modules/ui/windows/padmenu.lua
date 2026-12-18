--[[
* XIHQ - the Main Menu a gamepad's Start opens (gamepad mode, modules/pad), as XIV's for a controller: "MAIN MENU"
* centred at the top, under it a dark strip with a "?" and a line on the entry lit, then a translucent blue band with
* the seven categories (Character, Duty, Logs, Travel, Party, Social, System) as pills with a glowing blue edge, the
* chosen one raised, edged in gold. The chosen one's entries are one column under its pill that scrolls: the lit entry
* just under the band, gold on a glow that fades to the right, those before it going up behind the band, those after
* it below. Nothing else: the world shows through. D-pad left / right: the category; up / down: the entry; confirm
* opens it (the pad goes to what opens); cancel or Start closes the menu. The mouse works it too (a click opens).
* XIV's own parts (M.P, from the importer) where imported, else drawn.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');

local M = { wm = nil, cat = 1, row = 1 };

-- At 1080p, from the window's top (XIV's, measured): the title, the strip, the band, the pills, a list row.
M.TITLE_Y = 58;
M.DESC_Y, M.DESC_H = 100, 52;
M.TOP, M.BAND = 172, 106;                      -- the band's top, its height
M.PILL_W, M.PILL_H, M.PILL_GAP, M.RAISE = 182, 41, 17, 26;
M.ROW, M.LIT = 42, 32;                         -- a row; the lit row's middle, under the band
M.INDENT = 33;                                 -- the list's text, in from its pill's left

-- XIV's gamepad main menu parts ({ ULD addon, list, part }: modules/ui/theme), once the importer has them; each
-- drawn instead while nil or not imported.
-- (MainCross: the band's soft blue, the tab's blue ring, the chosen one's gold, the chosen row's soft orange glow,
-- the gold "?"; shade: the strip's dark, dark in its middle along its length, laid across.)
M.P = { band = { 'MainCross', 2, 4 }, pill = { 'MainCross', 2, 1 }, pillOn = { 'MainCross', 2, 2 },
    rowHi = { 'MainCross', 2, 5 }, help = { 'MainCross', 2, 6 }, shade = { 'MainCross', 1, 1 } };
M.RING = { 48, 44, 22 };   -- the rings' size at 100%, and the round ends kept as they are (a pill's ends)

local GOLD = { 1.00, 0.84, 0.48 };
local BLUE_EDGE = { 0.40, 0.72, 1.00 };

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
    ['Records of Eminence'] = 'Objectives, progress and Sparks.',
    ['Trust'] = 'Your Trusts.',
    ['Reputation'] = 'Fame in each nation and area.',
    ['Conquest'] = 'Conquest points and who holds each region.',
    ['Synthesis'] = 'Recipes and crafting.',
    ['Map'] = 'The map of the area.',
    ['Wide Scan'] = 'What is around you, and tracking one.',
    ['Party Members'] = 'Your party and alliance.',
    ['Player Search'] = 'Find other players.',
    ['Blacklist'] = 'Players whose words you never see.',
    ['Friend List'] = "Your friends (the game's own list).",
    ['Linkshells'] = 'Your linkshells: members, message, pearls.',
    ['Trade'] = 'The trade under way.',
    ['Bazaar'] = "Your bazaar, or browse others'.",
    ['Auction House'] = 'Buy and sell at the Auction House.',
    ['XIHQ Configuration'] = "XI:HQ's settings.",
    ['Native XI Configuration'] = "The game's own settings.",
    ['HUD Layout'] = 'Move and size the HUD.',
    ['Keybinds'] = 'Keys for actions and windows.',
    ['Gamepad / Mouse Mode'] = 'Switch the HUD between the two.',
    ['XIHQ Help Guide'] = 'How XI:HQ works.',
    ['Unsupported Menu Reporter'] = "Game menus XI:HQ doesn't support yet, to report.",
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
            c.entries[#c.entries + 1] = { label = e.label, act = e.act, off = off, win = e.win, dot = e.dot };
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
    return M.TOP + M.BAND + M.LIT + most * M.ROW;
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

-- A pill with a glowing edge (blue; the chosen one gold).
local function pill(dl, x0, y0, x1, y1, on, hover, s)
    local r = (y1 - y0) / 2;
    local ref = M.P[on and 'pillOn' or 'pill'];
    if ref and theme.raw and theme.raw(ref) then   -- XIV's ring, its ends kept round, its middle stretched
        dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0.03, 0.07, 0.15 }, hover and 0.75 or 0.6), r);
        local k = (y1 - y0) / M.RING[2];
        if theme.nineOf(dl, ref, nil, x0, y0, x1, y1, { M.RING[3], 0, M.RING[3], 0 }, k) then return; end
    end
    local edge = on and GOLD or BLUE_EDGE;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0.03, 0.07, 0.15 }, hover and 0.75 or 0.6), r);
    for k, a in ipairs({ 0.10, 0.18, 0.30 }) do   -- the glow, from wide and faint in
        local g = (4 - k) * 1.6 * s;
        dl:AddRect({ x0 - g, y0 - g }, { x1 + g, y1 + g }, theme.u32(edge, a), r + g, 0, 2 * s);
    end
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32(edge, 1), r, 0, 2.2 * s);
    dl:AddRect({ x0 + 2 * s, y0 + 2 * s }, { x1 - 2 * s, y1 - 2 * s }, theme.u32({ 1, 1, 1 }, on and 0.35 or 0.18), r - 2 * s, 0, 1 * s);
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local cats = M.cats();
    if #cats == 0 then return; end
    local n = package.loaded['modules.pad.nav'];
    local mine = n and n.here and imgui.IsWindowFocused(ImGuiFocusedFlags_RootAndChildWindows);
    if mine and M.padInput(cats, n) then return; end
    M.move(cats, 0, 0);
    local cat = cats[M.cat];
    local x0, x1, y0 = win.win.x, win.win.x + win.win.w, win.y;
    local mid = (x0 + x1) / 2;
    local by0, by1 = y0 + M.TOP * s, y0 + (M.TOP + M.BAND) * s;
    local pw, ph, gap = M.PILL_W * s, M.PILL_H * s, M.PILL_GAP * s;
    local total = #cats * pw + (#cats - 1) * gap;
    local px = mid - total / 2;
    local py = by0 + (M.BAND * s - ph) / 2;
    local onX = px + (M.cat - 1) * (pw + gap);
    -- the chosen one's entries, one column under its pill, the lit one just under the band (drawn first: the
    -- band and the strip go over those before it)
    local rh = M.ROW * s;
    local lx = onX + M.INDENT * s;
    local litY = by1 + M.LIT * s - rh / 2;
    local bottom = win.win.h and ((win.win.y or y0) + win.win.h) or math.huge;
    for r, e in ipairs(cat.entries) do
        local y = litY + (r - M.row) * rh;
        if y >= y0 and y + rh <= bottom then
            local on = r == M.row;
            if on and not part(dl, 'rowHi', onX, y, onX + 300 * s, y + rh) then
                local glow = { 0.95, 0.55, 0.12 };
                local gx = lx - 26 * s;
                dl:AddRectFilledMultiColor({ gx, y + 4 * s }, { gx + 300 * s, y + rh - 4 * s }, theme.u32(glow, 0.55),
                    theme.u32(glow, 0), theme.u32(glow, 0), theme.u32(glow, 0.55));
            end
            local _, th = W.measure(e.label, 20);
            local col = e.off and theme.C.dim or (on and GOLD or { 0.96, 0.94, 0.90, r < M.row and 0.85 or 1 });
            W.text(dl, lx, y + (rh - th) / 2, e.label, col, 20, false, true);
            if W.dotOn(e) then W.glowDot(dl, lx + W.measure(e.label, 20) + 14 * s, y + rh / 2, 5 * s); end
            local hover, click = button('##padent' .. r, lx - 26 * s, y, 300 * s, rh);
            if click then M.row = r; M.open(e); return; end
        end
    end
    -- the strip under the title: a "?" and a line on the lit entry
    local sy0, sy1 = y0 + M.DESC_Y * s, y0 + (M.DESC_Y + M.DESC_H) * s;
    local stex, su0, sv0, su1, sv1;
    if M.P.shade and theme.raw then stex, su0, sv0, su1, sv1 = theme.raw(M.P.shade); end
    if stex then   -- XIV's shade laid across: its length along the strip
        dl:AddImageQuad(stex.ptr, { x0, sy0 }, { x1, sy0 }, { x1, sy1 }, { x0, sy1 }, { su0, sv0 }, { su0, sv1 },
            { su1, sv1 }, { su1, sv0 }, theme.white());
    else
        dl:AddRectFilledMultiColor({ x0, sy0 }, { mid, sy1 }, theme.u32({ 0, 0, 0 }, 0.15), theme.u32({ 0, 0, 0 }, 0.6),
            theme.u32({ 0, 0, 0 }, 0.6), theme.u32({ 0, 0, 0 }, 0.15));
        dl:AddRectFilledMultiColor({ mid, sy0 }, { x1, sy1 }, theme.u32({ 0, 0, 0 }, 0.6), theme.u32({ 0, 0, 0 }, 0.15),
            theme.u32({ 0, 0, 0 }, 0.15), theme.u32({ 0, 0, 0 }, 0.6));
    end
    local e = cat.entries[M.row];
    if e then
        local r, qx, qy = 13 * s, px + 70 * s, (sy0 + sy1) / 2;
        if not part(dl, 'help', qx - r, qy - r, qx + r, qy + r) then
            dl:AddCircle({ qx, qy }, r, theme.u32({ 1, 1, 1 }, 0.9), 0, 2 * s);
            local _, qh = W.measure('?', 18);
            W.textCentre(dl, qx, qy - qh / 2, '?', { 1, 1, 1 }, 18, true);
        end
        local _, dh = W.measure(M.DESC[e.label] or e.label, 18);
        W.text(dl, qx + r + 10 * s, qy - dh / 2, M.DESC[e.label] or e.label, { 1, 1, 1 }, 18, false, true);
    end
    -- the band: translucent blue, lighter at its edges' lines
    if not part(dl, 'band', x0, by0, x1, by1) then
        local blue, deep = { 0.16, 0.36, 0.62 }, { 0.06, 0.16, 0.32 };
        local bm = (by0 + by1) / 2;
        dl:AddRectFilledMultiColor({ x0, by0 }, { x1, bm }, theme.u32(blue, 0.55), theme.u32(blue, 0.55),
            theme.u32(deep, 0.55), theme.u32(deep, 0.55));
        dl:AddRectFilledMultiColor({ x0, bm }, { x1, by1 }, theme.u32(deep, 0.55), theme.u32(deep, 0.55),
            theme.u32(blue, 0.55), theme.u32(blue, 0.55));
        dl:AddLine({ x0, by0 }, { x1, by0 }, theme.u32({ 0.55, 0.75, 1.0 }, 0.45), 1.5 * s);
        dl:AddLine({ x0, by1 }, { x1, by1 }, theme.u32({ 0.55, 0.75, 1.0 }, 0.45), 1.5 * s);
    end
    -- the categories' pills across it, the chosen one raised, edged in gold
    for i, c in ipairs(cats) do
        local x = px + (i - 1) * (pw + gap);
        local on = i == M.cat;
        local y = on and py - M.RAISE * s or py;
        local hover, click = button('##padcat' .. i, x, y, pw, ph);
        pill(dl, x, y, x + pw, y + ph, on, hover, s);
        local _, th = W.measure(c.label, 19);
        W.textCentre(dl, x + pw / 2, y + (ph - th) / 2, c.label, { 1, 1, 1 }, 19, false, true);
        if click then M.cat, M.row = i, 1; end
    end
    -- the title, centred over all
    local tw, tht = W.measure('MAIN MENU', 26, 'number');
    W.text(dl, mid - tw / 2, y0 + M.TITLE_Y * s - tht / 2, 'MAIN MENU', { 1, 1, 1 }, 26, 'number', true);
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
