--[[
* XIHQ - the HUD's lower right corner, as XIV's: three elements, each moved and sized in HUD Layout.
*   Main Menu: XIV's seven round red-and-gold buttons (Character, Duty, Logs, Travel, Party, Social, System).
*     A click opens its list above it, each entry with its key bind; one with a single entry opens it at once.
*   Inventory Grid: each bag you carry as blocks of dots, one dot a slot, as many lit as the bag holds, from
*     the front (XIHQ's Sort orders the window's view; the server never moves items, so slots stay scattered).
*     Hover: "Inventory 52/80"; click: the Inventory; right-click: which bags it shows.
*   Gil: how much you have, in XIV's gold digits, by a gil coin. Click: Currency.
* The icons and digits are XIV's when imported (ActionMenu's main menu icons, Money's digits); drawn otherwise.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');

local M = {};

local function wm() return require('modules.ui.wm'); end
local function hud() return require('modules.ui.windows.hud'); end

-- ---------------------------------------------------------------- the main menu

M.ICON, M.ICON_GAP = 30, 4;    -- at 1080p
M.CATEGORY = { 'ActionMenu', 18 };   -- XIV's main menu icons: 1 Character, 2 Duty, 3 Logs, 4 Travel, 5 Party, 6 Social, 7 System

local function toggle(id) return function () wm().toggle(id); end; end
local function settings(page)
    return function () local sys = require('modules.ui.windows.system'); if sys.openSettings then sys.openSettings(page); end end;
end
local function leave(kind) return function () require('modules.ui.logout').ask(kind); end; end

-- A window opened at one of its pages (the page set before it opens; open already: that page shown).
local function atPage(id, set)
    return function () set(); wm().open(id); end;
end
local function charPage(n) return atPage('character', function () require('modules.ui.windows.character').page = n; end); end
local function membersTab(n) return atPage('members', function () require('modules.ui.windows.members').V.tab = n; end); end
local function socialTab(tab) return function () require('modules.ui.windows.social').openAt(tab); end; end
local function gameMenu()
    local sys = require('modules.ui.windows.system');
    if sys.gameMenu then sys.gameMenu(); end
end
-- Player Search: XIHQ's tab; on the live game the game's own main menu (its Search: modules/ui/social.searchOff)
local function searchEntry()
    return function ()
        if require('modules.ui.social').searchOff() then gameMenu(); else socialTab('search')(); end
    end;
end

-- XIV's seven buttons, each a list of what it opens in XI (entry: label, key = its keybind's id, win = the window
-- it toggles, act, off = fn -> true while it can't be used: greyed). One with a single entry opens it at once.
-- icon: XIV's main command icon in the import's Icons; cat: its main menu icon, when that isn't imported;
-- glyph: hud.GLYPH's, when neither is.
M.BUTTONS = {
    { id = 'character', label = 'Character', cat = 1, icon = 1, glyph = 'character', entries = {
        { label = 'Actions & Traits', key = 'win_actions', win = 'actions' },
        { label = 'Character', key = 'win_character', win = 'character' },
        { label = 'Skills', act = charPage(4) },
        { label = 'Merits', act = charPage(5) },
        { label = 'Armoury Chest', key = 'win_armoury', win = 'armoury', act = function ()
            if wm().isOpen('armoury') then wm().close('armoury'); else require('modules.ui.windows.armoury').show(); end
        end },
        { label = 'Inventory', key = 'win_inventory', win = 'inventory' },
        { label = 'Gear Set', key = 'win_gearsets', win = 'gearsets', act = function ()
            require('modules.ui.windows.gearsets').toggle();   -- docked to Character: opens it too
        end },
        { label = 'Currency', key = 'win_currency', win = 'currency' },
    } },
    { id = 'duty', label = 'Duty', cat = 2, icon = 5, glyph = 'journal', entries = {
        { label = 'Journal', key = 'win_journal', win = 'journal' },
        { label = 'Records of Eminence', key = 'win_roe', win = 'roe' },
        { label = 'Trust', act = membersTab(2) },
    } },
    { id = 'logs', label = 'Logs', cat = 3, icon = 21, glyph = 'synth', entries = {
        { label = 'Reputation', act = charPage(6) },
        { label = 'Conquest', act = atPage('currency', function () require('modules.ui.windows.currency').V.group = 1; end) },
        { label = 'Synthesis', key = 'win_synth', win = 'synth' },
    } },
    { id = 'travel', label = 'Travel', cat = 4, icon = 7, glyph = 'map', entries = {
        { label = 'Map', key = 'win_map', win = 'areamap' },
        { label = 'Wide Scan', win = 'widescan' },
    } },
    { id = 'party', label = 'Party', cat = 5, icon = 17, glyph = 'members', entries = {
        { label = 'Party Members', act = membersTab(1) },
    } },
    { id = 'social', label = 'Social', cat = 6, icon = 18, glyph = 'search', entries = {
        { label = 'Player Search', act = searchEntry() },
        { label = 'Blacklist', act = socialTab('black') },
        { label = 'Friend List', act = socialTab('friends'),   -- (modules/ui/friends: a request to you waits)
          dot = function () return require('modules.ui.friends').waiting(); end },
        { label = 'Linkshells', key = 'win_linkshell', win = 'linkshell' },
        { label = 'Bazaar', win = 'bazaar' },
        { label = 'Auction House', win = 'auction', off = function () return require('modules.ui.windows.auction').off(); end },
    } },
    { id = 'system', label = 'System', cat = 7, icon = 29, glyph = 'settings', key = 'menu', entries = {
        { label = 'XIHQ Configuration', act = settings() },
        { label = 'Native XI Configuration', win = 'sysconfig' },
        { label = 'HUD Layout', act = function () require('modules.ui.hudlayout').open(); end },
        { label = 'Keybinds', act = settings('Keybind') },
        { label = 'XIHQ Help Guide', win = 'help' },
        { label = 'Unsupported Menu Reporter', win = 'menuqueue',   -- (modules/ui/menugap: its dot here and on this button)
          dot = function () return require('modules.ui.menugap').waiting(); end },
        { label = 'Original Main Menu', act = gameMenu },
        { label = 'Log Out', act = leave('logout') },
        { label = 'Exit Game', act = leave('shutdown') },
    } },
};
for _, b in ipairs(M.BUTTONS) do
    for _, e in ipairs(b.entries) do e.act = e.act or toggle(e.win); end
end

local GOLD, GOLD_DARK, GOLD_LIGHT = { 0.86, 0.69, 0.36 }, { 0.40, 0.28, 0.10 }, { 1.00, 0.90, 0.62 };
local RED, RED_LIGHT = { 0.50, 0.09, 0.07 }, { 0.70, 0.18, 0.12 };

---A keybind's name ('' when it has none). key: the bind's id.
function M.keyName(key)
    local keys = hud().keys;
    local f = keys and (keys.keyShown or keys.keyFor);
    local k = key and f and f(key) or 0;
    if not k or k == 0 then return ''; end
    return require('modules.keys.dik').name(k);
end

---An entry as its list shows it: "Inventory [I]" (the bind as it is now), or its name alone.
function M.entryLabel(e)
    local k = M.keyName(e.key);
    return k ~= '' and (e.label .. ' [' .. k .. ']') or e.label;
end

---A button's list: { label, act } for W.openMenu.
function M.items(b)
    local out = {};
    for _, e in ipairs(b.entries) do
        local off, tip = false, nil;
        if e.off then local ok, v, why = pcall(e.off); off = ok and v == true; tip = ok and why or nil; end
        out[#out + 1] = { M.entryLabel(e), e.act, off or nil, dot = e.dot, tip = tip };
    end
    return out;
end

---Whether a button's list is the one open.
function M.listOpen(b) return W.menu ~= nil and W.menu.mainMenu == b.id; end

---A click on a button: its list opens above it (its left edge at the button's; closed by a click elsewhere or
---Esc), or closes when it was open. A button with one entry opens that at once. x, top: the button's.
function M.press(b, x, top, gap)
    if M.listOpen(b) then W.closeMenu(); return 'closed'; end
    if #b.entries == 1 then
        W.closeMenu();
        b.entries[1].act();
        return 'opened';
    end
    W.openMenu(b.label, M.items(b));
    local m = W.menu;
    m.mainMenu, m.x, m.bottom, m.titleCol = b.id, x, top - (gap or 0), theme.C.title;
    m.hover = function () M.hand(); end   -- a row under the mouse: the pointing hand
    return 'list';
end

---The picture inside a button's ring: XIV's icon cut round, else a red face with its glyph in gold.
function M.face(dl, b, cx, cy, r, s)
    -- XIV's main command icon (a red tile, its art clear of the edge): cut round just inside its bevel
    local tex, u0, v0, u1, v1 = theme.raw({ 'Icons', b.icon or -1 }, 1);
    if tex and theme.roundIcon(dl, tex, u0, v0, u1, v1, cx, cy, r, 0.06) then return 'icon'; end
    -- else the category icon (its art to the tile's edge): cut deeper, past the tile's dark border
    tex, u0, v0, u1, v1 = theme.raw(M.CATEGORY, b.cat);
    if tex and theme.roundIcon(dl, tex, u0, v0, u1, v1, cx, cy, r, 0.14) then return 'icon'; end
    dl:AddCircleFilled({ cx, cy }, r, theme.u32(RED), 32);
    dl:AddCircleFilled({ cx - r * 0.15, cy - r * 0.2 }, r * 0.7, theme.u32(RED_LIGHT, 0.55), 32);
    local g = hud().GLYPH[b.glyph];
    if g then g(dl, cx, cy, r * 0.85, theme.u32(GOLD_LIGHT), s); end
    return 'drawn';
end

local BTN_AT, BLACK, WHITE3 = { 0, 0 }, { 0, 0, 0 }, { 1, 1, 1 };
---One round button: a shadow, the gold ring, the face. hover: lit; open: its list is up (a glow).
function M.drawButton(dl, b, x, y, size, hover, open, s)
    local r = size / 2;
    local cx, cy = x + r, y + r;
    local C = BTN_AT;   -- (one point kept: ImGui copies it each draw)
    C[1], C[2] = cx + 1 * s, cy + 1.5 * s;
    dl:AddCircleFilled(C, r, theme.u32(BLACK, 0.55), 32);
    C[1], C[2] = cx, cy;
    if open then dl:AddCircle(C, r + 1.5 * s, theme.u32(theme.C.accent, 0.9), 32, 2 * s); end
    dl:AddCircleFilled(C, r, theme.u32(GOLD_DARK), 32);
    dl:AddCircleFilled(C, r * 0.93, theme.u32(hover and GOLD_LIGHT or GOLD), 32);
    dl:AddCircleFilled(C, r * 0.84, theme.u32(GOLD_DARK), 32);
    local how = M.face(dl, b, cx, cy, r * 0.8, s);
    C[1], C[2] = cx, cy;
    if hover then dl:AddCircleFilled(C, r * 0.8, theme.u32(WHITE3, 0.16), 32); end
    return how;
end

---The System button's glowing green dot (upper left): while any unsupported menu waits for review.
function M.badge(dl, x, y, s)
    local g = package.loaded['modules.ui.menugap'];
    if not (g and g.waiting and g.waiting()) then return false; end
    local r = 4 * s;
    W.glowDot(dl, x + 4 * s, y + 4 * s, r);
    return true;
end

---The Social button's glowing green dot: while a friend request to you waits (XI Forever: modules/ui/friends).
function M.requestBadge(dl, x, y, s)
    local f = package.loaded['modules.ui.friends'];
    if not (f and f.waiting and f.waiting()) then return false; end
    W.glowDot(dl, x + 4 * s, y + 4 * s, 4 * s);
    return true;
end

function M.menuWidth() return #M.BUTTONS * (M.ICON + M.ICON_GAP) - M.ICON_GAP; end

---The pointing hand while the mouse is on a button or a row of its list (XIV's, when imported).
function M.hand()
    local ok, cursor = pcall(require, 'modules.ui.cursor');
    if ok and cursor.point then pcall(cursor.point, 'link'); end
end

---A button's name floating over it, centred, in white with a shadow (no box). cx: the button's middle.
function M.label(b, cx, top, s)
    local dl = imgui.GetForegroundDrawList();
    local w, h = W.measure(b.label, 16);
    W.text(dl, cx - w / 2, top - h - 6 * s, b.label, { 1, 1, 1, 1 }, 16);
    return b.label;
end

local function drawMenu(win)
    local s, dl = win.s, win.dl;
    M.hovered = nil;
    local size, gap = M.ICON * s, M.ICON_GAP * s;
    for i, b in ipairs(M.BUTTONS) do
        local x = win.x + (i - 1) * (size + gap);
        imgui.SetCursorScreenPos({ x, win.y });
        local _, y, hover = W.hit('##mm' .. b.id, size, size);
        local one = #b.entries == 1 and b.entries[1];
        local open = M.listOpen(b) or (one and one.win and wm().isOpen(one.win));
        M.drawButton(dl, b, x, y, size, hover, open, s);
        if b.id == 'system' then M.badge(dl, x, y, s); end
        if b.id == 'social' then M.requestBadge(dl, x, y, s); end
        if hover then
            M.hovered = b.id;
            M.hand();
            if not M.listOpen(b) then M.label(b, x + size / 2, y, s); end
        end
        if imgui.IsItemClicked(0) then M.press(b, x, y, 6 * s); end
    end
end

-- ---------------------------------------------------------------- the inventory grid

M.DOT, M.COLS, M.ROWS = 8, 5, 8;   -- a dot's pitch at 1080p; a block of 40 slots
M.GRID_GAP = 22;   -- the grid's bottom over the Main Menu's top, at 1080p (the default layout's 0.876 / 0.924)
M.BLOCK_GAP, M.BAG_GAP = 5, 10;
M.CARRIED = { 0, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16 };   -- Inventory, Satchel, Sack, Case, Wardrobes 1-8
local USED, EMPTY, FULL = { 0.36, 0.74, 0.88 }, { 0.80, 0.80, 0.78 }, { 1.00, 0.55, 0.22 };

local function S() return wm().S; end

---Whether the grid shows a bag (Inventory unless switched off; the others when switched on).
function M.showsBag(bag)
    local t = S() and rawget(S(), 'invgrid_bags');
    local v = nil;
    if type(t) == 'table' then v = rawget(t, 'b' .. bag); end
    if v == nil then return bag == 0; end
    return v == true;
end

function M.setBag(bag, on)
    local st = S();
    local t = rawget(st, 'invgrid_bags');
    if type(t) ~= 'table' then t = {}; st.invgrid_bags = t; end
    t['b' .. bag] = on and true or false;
    if wm().saved then wm().saved(); end
end

local occupied = {};   -- bag -> { at, slots = { [i] = true }, filled, n, max }
M.REFRESH = 0.25;
M.now = function () return os.clock(); end

---Which slots of a bag hold something: { n, max, filled (how many of 1..max), slots = { [i] = true } } (read at
---most every REFRESH).
function M.bagSlots(bag)
    local now = M.now();
    local c = occupied[bag];
    if c and now >= c.at and now - c.at < M.REFRESH then return c; end
    local n, max = game.bagSize(bag);
    c = { at = now, bag = bag, n = n, max = max, slots = {}, filled = n };
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    if inv and inv.GetContainerItem then
        c.filled = 0;
        for i = 1, max do
            local it = inv:GetContainerItem(bag, i);
            if it and it.Id and it.Id ~= 0 and it.Id ~= 65535 then c.slots[i] = true; c.filled = c.filled + 1; end
        end
    end
    occupied[bag] = c;
    return c;
end

function M.forget() occupied = {}; grid = nil; end

-- The grid's last list and the bag reads it was made from: the same list again while those are the same.
local grid, gridFrom, gridN = nil, {}, 0;
local seen = {};

---The bags the grid shows now, in order: { bag, name, n, max, blocks }. Bags not unlocked are left out. The same
---list while no bag has been read again (asked a few times a frame): read it, never change it.
function M.gridBags()
    local n, same = 0, grid ~= nil;
    for _, bag in ipairs(M.CARRIED) do
        if M.showsBag(bag) then
            local c = M.bagSlots(bag);
            if c.max > 0 then
                n = n + 1;
                seen[n] = c;
                if gridFrom[n] ~= c then same = false; end
            end
        end
    end
    if same and n == gridN then return grid; end
    local out = {};
    for i = 1, n do
        local c = seen[i];
        out[i] = { bag = c.bag, name = game.bagName(c.bag), n = c.n, max = c.max, slots = c.slots, filled = c.filled,
            blocks = math.ceil(c.max / (M.COLS * M.ROWS)) };
        gridFrom[i], seen[i] = c, nil;
    end
    for i = n + 1, gridN do gridFrom[i] = nil; end
    grid, gridN = out, n;
    return out;
end

---Whether a slot's dot is lit: the first as many as the bag holds, whichever slots they are in.
function M.lit(b, slot) return slot <= (b.filled or b.n or 0); end

local function blockW() return M.COLS * M.DOT; end

---The grid's width at 1080p (never less than one block, so it can be found in HUD Layout).
function M.gridWidth()
    local w = 0;
    for i, b in ipairs(M.gridBags()) do
        if i > 1 then w = w + M.BAG_GAP; end
        w = w + b.blocks * blockW() + (b.blocks - 1) * M.BLOCK_GAP;
    end
    return math.max(w, blockW());
end

---A line for a bag: "Inventory 52/80".
function M.bagLine(b) return ('%s %d/%d'):format(b.name, b.n, b.max); end

local DOT_AT = { 0, 0 };
local function drawGrid(win)
    local s, dl = win.s, win.dl;
    local d = M.DOT * s;
    local r = math.max(1, d * 0.32);
    local bags = M.gridBags();
    local x = win.x;
    local over;
    local mx, my = imgui.GetMousePos();
    -- the dots' colours, once a frame (ImGui's fade read with them); one point kept for every dot
    local cFull, cUsed, cEmpty = theme.u32(FULL), theme.u32(USED), theme.u32(EMPTY, 0.45);
    local P = DOT_AT;
    local addCircle = dl.AddCircleFilled;   -- (looked up once: in Ashita each lookup makes a function, and a bag has 80 dots)
    for i, b in ipairs(bags) do
        if i > 1 then x = x + M.BAG_GAP * s; end
        local x0 = x;
        local full = b.n >= b.max;
        local cLit = full and cFull or cUsed;
        local per = M.COLS * M.ROWS;
        for k = 1, b.blocks do
            local bx = x + (k - 1) * (blockW() + M.BLOCK_GAP) * s;
            for j = 0, per - 1 do
                local slot = (k - 1) * per + j + 1;
                if slot > b.max then break; end
                local cx = bx + (j % M.COLS) * d + d / 2;
                local cy = win.y + math.floor(j / M.COLS) * d + d / 2;
                P[1], P[2] = cx, cy;
                if M.lit(b, slot) then
                    addCircle(dl, P, r, cLit, 12);
                else
                    addCircle(dl, P, r * 0.8, cEmpty, 12);
                end
            end
        end
        x = x + (b.blocks * blockW() + (b.blocks - 1) * M.BLOCK_GAP) * s;
        if mx >= x0 and mx < x and my >= win.y and my < win.y + win.h then over = b; end
    end
    imgui.SetCursorScreenPos({ win.x, win.y });
    local _, _, hover = W.hit('##invgrid', win.w, win.h);
    if hover then
        local lines = {};
        for _, b in ipairs(bags) do
            local hi = b == over or #bags == 1;
            lines[#lines + 1] = { M.bagLine(b), b.n >= b.max and theme.C.orange or (hi and theme.C.title or theme.C.text), 14, hi };
        end
        if #lines == 0 then lines[1] = { 'No bags shown', theme.C.dim, 13 }; end
        W.tip(lines);
    end
    if imgui.IsItemClicked(0) then wm().toggle('inventory'); end
    if imgui.IsItemClicked(1) then M.bagMenu(); end
end

---Right-click on the grid: which bags it shows.
function M.bagMenu()
    local items = {};
    for _, bag in ipairs(M.CARRIED) do
        local _, max = game.bagSize(bag);
        if max > 0 or bag == 0 then
            local on = M.showsBag(bag);
            items[#items + 1] = { (on and 'Hide ' or 'Show ') .. game.bagName(bag), function () M.setBag(bag, not on); end };
        end
    end
    W.openMenu('Inventory Grid', items);
    return items;
end

-- ---------------------------------------------------------------- gil

M.DIGIT = 1.4;          -- XIV's Money digits, drawn this much bigger than their 100%
M.COIN = 28;            -- at 1080p
M.GIL_H = 31;
M.GIL_MAX = '999,999,999';
-- where the glyphs are in Money_Number (100% px): digits in the second row, 22 apart; ',' and '.' above
M.GLYPH_SRC = { [','] = { 264, 0, 2, 7.5, 4.5 }, ['.'] = { 308, 0, 3, 7, 4 } };   -- { cell x, cell y, ink from, to, advance }
for d = 0, 9 do M.GLYPH_SRC[tostring(d)] = { d * 22, 22, 1.5, 13.5, 10 }; end

---An amount with thousands separators: 56733198 -> 56,733,198.
function M.commas(n)
    local t = tostring(math.max(0, math.floor(tonumber(n) or 0)));
    local out = t:reverse():gsub('(%d%d%d)', '%1,'):reverse();
    return (out:gsub('^,', ''));
end

---The width of an amount in the gold digits at s (screen px).
function M.numberWidth(text, s)
    local w = 0;
    for ch in text:gmatch('.') do
        local g = M.GLYPH_SRC[ch];
        if g then w = w + g[5] * M.DIGIT * s; end
    end
    return w;
end

---Draws an amount in XIV's gold digits, its right edge at x. False when they aren't imported.
function M.drawNumber(dl, x, y, text, s)
    local tex, u0, v0, u1, v1, pw, ph = theme.raw({ 'Money', 1 }, 1);
    if not tex or not pw or pw <= 0 then return false; end
    local du, dv = (u1 - u0) / pw, (v1 - v0) / ph;   -- texture per 100% px
    local k = M.DIGIT * s;
    local px = x - M.numberWidth(text, s);
    for ch in text:gmatch('.') do
        local g = M.GLYPH_SRC[ch];
        if g then
            local a0, a1 = g[1] + g[3], g[1] + g[4];
            local qx = px + (g[5] - (g[4] - g[3])) / 2 * k;
            dl:AddImage(tex.ptr, { qx, y }, { qx + (a1 - a0) * k, y + 22 * k },
                { u0 + a0 * du, v0 + g[2] * dv }, { u0 + a1 * du, v0 + (g[2] + 22) * dv }, 0xFFFFFFFF);
            px = px + g[5] * k;
        end
    end
    return true;
end

---The gil coin: XIV's icon when imported, else a drawn gold coin.
function M.drawCoin(dl, cx, cy, r)
    if theme.piece(dl, { 'Icons', 65002 }, cx - r, cy - r, cx + r, cy + r, nil, 1) then return 'icon'; end
    dl:AddCircleFilled({ cx + r * 0.06, cy + r * 0.1 }, r, theme.u32({ 0, 0, 0 }, 0.5), 32);
    dl:AddCircleFilled({ cx, cy }, r, theme.u32(GOLD_DARK), 32);
    dl:AddCircleFilled({ cx, cy }, r * 0.9, theme.u32(GOLD), 32);
    dl:AddCircleFilled({ cx - r * 0.12, cy - r * 0.14 }, r * 0.62, theme.u32(GOLD_LIGHT, 0.75), 32);
    dl:AddCircle({ cx, cy }, r * 0.72, theme.u32(GOLD_DARK, 0.7), 32, math.max(1, r * 0.08));
    return 'drawn';
end

function M.gilWidth() return M.COIN + 6 + M.numberWidth(M.GIL_MAX, 1); end

local function drawGil(win)
    local s, dl = win.s, win.dl;
    local text = M.commas(game.gil());
    local coin = M.COIN * s;
    local right = win.x + win.w - coin - 6 * s;
    if not M.drawNumber(dl, right, win.y + (win.h - 22 * M.DIGIT * s) / 2, text, s) then
        W.textRight(dl, right, win.y + 4 * s, text, theme.C.gold, 20, 'number');
    end
    M.drawCoin(dl, win.x + win.w - coin / 2, win.y + win.h / 2, coin / 2);
    imgui.SetCursorScreenPos({ win.x, win.y });
    local _, _, hover = W.hit('##gil', win.w, win.h);
    if hover then W.tip({ { 'Gil', theme.C.title, 14, true }, { text, theme.C.text, 14 } }); end
    if imgui.IsItemClicked(0) then wm().toggle('currency'); end
end

-- ---------------------------------------------------------------- the elements

-- Homes from XIV's default layout (shares of the screen, by the elements' right and bottom edges): the grid,
-- then the main menu, then gil, down the bottom right corner.
function M.defs()
    return {
        -- over the Main Menu, right edges lined up, at its size: it moves with it (not placed on its own)
        { id = 'invgrid', label = 'Inventory Grid', hud = true, w = blockW(), h = M.ROWS * M.DOT,
          width = M.gridWidth, x = 0.975, anchorX = 1, y = 0.876, anchorY = 1, draw = drawGrid,
          inPlaceOf = { id = 'menuicons', align = 'right', above = M.GRID_GAP }, follows = true, docked = 'menuicons' },
        { id = 'menuicons', label = 'Main Menu', hud = true, w = M.menuWidth(), h = M.ICON,
          x = 0.975, anchorX = 1, y = 0.924, anchorY = 1, draw = drawMenu },
        { id = 'gil', label = 'Gil', hud = true, w = M.gilWidth(), h = M.GIL_H,
          x = 0.975, anchorX = 1, y = 0.978, anchorY = 1, draw = drawGil },
    };
end

---Registers the three. The Main Menu takes the old Menu Bar's place: that one starts hidden (HUD Layout shows it).
function M.register(w)
    for _, d in ipairs(M.defs()) do w.register(d); end
    if w.defs.menubar then w.defs.menubar.startClosed = true; end
end

---Before the windows' states load: the first time with the Main Menu, the Menu Bar is hidden once.
function M.init(settings)
    local wins = settings and rawget(settings, 'windows');
    if type(wins) ~= 'table' or rawget(wins, 'menuicons') ~= nil then return false; end
    local mb = rawget(wins, 'menubar');
    if type(mb) == 'table' then mb.open = false; return true; end
    return false;
end

return M;
