--[[
* XIHQ - the Main Menu a gamepad's Start opens (controller mode, modules/pad): a band across the upper screen with the
* main menu's seven categories (the HUD's Main Menu: Character, Duty, Logs, Travel, Party, Social, System) as round
* buttons, the chosen one's entries listed under it, and above the band "MAIN MENU" with a line on the entry the pad
* is on. D-pad left / right: the category; up / down: the entry; confirm opens it (the pad goes to what opens);
* cancel or Start closes the menu. The mouse works it too.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');

local M = { wm = nil, cat = 1, row = 1 };

M.TOP, M.BAND, M.ROW = 64, 52, 32;   -- 1080p: the title above the band, the band, a list row
M.PILL_W, M.PILL_H, M.PILL_GAP = 132, 34, 10;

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
        local c = { id = b.id, label = b.label, entries = {} };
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
    return M.TOP + M.BAND + 12 + most * M.ROW + 16;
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
    -- the band: deep blue, fading out to the sides
    local by0, by1 = y0 + M.TOP * s, y0 + (M.TOP + M.BAND) * s;
    local blue, mid = { 0.08, 0.20, 0.40 }, (x0 + x1) / 2;
    dl:AddRectFilledMultiColor({ x0, by0 }, { mid, by1 }, theme.u32(blue, 0), theme.u32(blue, 0.85),
        theme.u32(blue, 0.85), theme.u32(blue, 0));
    dl:AddRectFilledMultiColor({ mid, by0 }, { x1, by1 }, theme.u32(blue, 0.85), theme.u32(blue, 0),
        theme.u32(blue, 0), theme.u32(blue, 0.85));
    -- the categories, centred in it
    local pw, ph, gap = M.PILL_W * s, M.PILL_H * s, M.PILL_GAP * s;
    local total = #cats * pw + (#cats - 1) * gap;
    local px = mid - total / 2;
    local py = by0 + (M.BAND * s - ph) / 2;
    local listX;
    for i, c in ipairs(cats) do
        local x = px + (i - 1) * (pw + gap);
        local hover, click = button('##padcat' .. i, x, py, pw, ph);
        local on = i == M.cat;
        dl:AddRectFilled({ x, py }, { x + pw, py + ph }, theme.u32(theme.C.bgDark, on and 0.95 or 0.7), ph / 2);
        dl:AddRect({ x, py }, { x + pw, py + ph }, theme.u32(on and theme.C.gold or theme.C.line, on and 1 or 0.6),
            ph / 2, 0, on and 2.5 * s or 1);
        local _, th = W.measure(c.label, 15);
        W.textCentre(dl, x + pw / 2, py + (ph - th) / 2, c.label, (on or hover) and theme.C.title or theme.C.text, 15);
        if click then M.cat, M.row = i, 1; end
        if on then listX = x; end
    end
    -- the chosen one's entries under it
    local lw = math.max(pw + 120 * s, 300 * s);
    local lx = math.max(x0 + 12 * s, math.min(listX or px, x1 - lw - 12 * s));
    local ly = by1 + 12 * s;
    for r, e in ipairs(cat.entries) do
        local y = ly + (r - 1) * M.ROW * s;
        local hover, click = button('##padent' .. r, lx, y, lw, M.ROW * s);
        if hover and not padUsed then M.row = r; end
        local on = r == M.row;
        if on then
            dl:AddRectFilledMultiColor({ lx, y }, { lx + lw, y + M.ROW * s }, theme.u32(theme.C.gold, 0.32),
                theme.u32(theme.C.gold, 0), theme.u32(theme.C.gold, 0), theme.u32(theme.C.gold, 0.32));
        end
        local _, th = W.measure(e.label, 16);
        W.text(dl, lx + 14 * s, y + (M.ROW * s - th) / 2, e.label,
            e.off and theme.C.dim or (on and theme.C.accent or theme.C.text), 16, on, true);
        if click then M.open(e); return; end
    end
    -- above the band: the title, and a line on the entry
    W.text(dl, lx, y0 + 4 * s, 'MAIN MENU', theme.C.title, 22, true, true);
    local e = cat.entries[M.row];
    if e then
        local r, qy = 9 * s, y0 + 36 * s;
        dl:AddCircleFilled({ lx + r, qy + r }, r, theme.u32(theme.C.bgDark, 0.9));
        dl:AddCircle({ lx + r, qy + r }, r, theme.u32(theme.C.gold, 1), 0, 1.5 * s);
        W.textCentre(dl, lx + r, qy + 1 * s, '?', theme.C.gold, 13, true);
        W.text(dl, lx + 2 * r + 8 * s, qy, M.DESC[e.label] or e.label, theme.C.text, 15, false, true);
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
