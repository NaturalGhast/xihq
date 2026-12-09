--[[
* XIHQ - Gear Set, as FFXIV's: your sets in a list, a line each (its number, job, name, the highest level its
* gear needs, its glamour's number, and a warning when a piece isn't with you). Click to choose one,
* double-click to put it on (or drag it onto a hotbar slot), right-click for the rest: Equip Set, Reassign
* Gear (to what you wear now), Move Set Up / Down, Change / Remove Glamour Link, Change Set Name, Delete Set.
* + saves what you wear as a new set.
*
* The sets are the game's own equip sets (modules/ui/gearsets.lua): set 12 here is /equipset 12 in a macro.
* A glamour link (FFXIV's glamour plate) is another set: putting this one on then locks your look to that one.
*
* It is the Character window's Gear Set List: docked to its right edge, as tall as it, moving with it, and in
* the place the Armoury Chest takes there (one closes the other). Opened from Character's Gear Set button, the
* main menu or its key (show / toggle open Character too).
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local sets  = require('modules.ui.gearsets');

local M = {};

local W_PX = 400;   -- the panel's width (1080p px)

local function wm() return require('modules.ui.wm'); end

---Opens the Gear Set List beside the Character window (opening that too; the Armoury Chest makes way).
function M.show()
    local w = wm();
    if not w.isOpen('character') then w.open('character'); end
    if w.isOpen('armoury') then w.close('armoury'); end
    w.open('gearsets');
end

---Opens or closes it (Character's button, the main menu, the key).
function M.toggle()
    if wm().isOpen('gearsets') then wm().close('gearsets'); else M.show(); end
end

---On the Character window's right edge (its left when there is no room), as tall as it.
local function dock(sw)
    local w = wm();
    local ch = w.S and w.S.windows and w.S.windows.character;
    if not ch or not ch.x or not w.isOpen('character') then return nil; end
    local s = theme.s;
    -- where Character was drawn last frame, else where its settings put it
    local f = require('modules.ui.windows.character').frame;
    local cx, cy, cw, chh;
    if f then
        cx, cy, cw, chh = f.x, f.y, f.w, f.h;
    else
        local cdef = w.defs.character;
        cx, cy, cw, chh = ch.x, ch.y, (rawget(ch, 'w') or cdef.w) * s, (rawget(ch, 'h') or cdef.h) * s;
    end
    local pw = W_PX * s;
    local x = cx + cw + 6 * s;
    if x + pw > sw then x = cx - pw - 6 * s; end
    return x, cy, chh;
end
M.dock = dock;

-- What the window is doing: the set chosen, a name being typed ({ n, buf, focus }), a set waiting for its
-- glamour to be picked (the next set clicked is linked).
local V = { sel = nil, rename = nil, pickGlam = nil, missing = {}, missingAt = -100 };
M.V = V;

M.ROW = 40;   -- 1080p

---How many of each set's pieces aren't with you (worked out again every 2 seconds, not every frame).
function M.missing(n)
    local t = sets.now();
    if t - V.missingAt > 2 then V.missing, V.missingAt = {}, t; end
    if V.missing[n] == nil then
        local set = sets.get(n);
        local miss = {};
        if set then local _; _, miss = sets.resolve(set); end
        V.missing[n] = miss;
    end
    return V.missing[n];
end

local function changed() V.missingAt = -100; end

local function itemName(id)
    local r = game.itemRes(id);
    return r and game.text(r.Name) or ('Item ' .. id);
end

---The tooltip of a set: its pieces, slot by slot (those not with you in red), and its glamour.
function M.tipLines(set)
    local lines = { { ('%d  %s'):format(set.n, set.name), theme.C.title, 16 } };
    local miss = {};
    for _, name in ipairs(M.missing(set.n)) do miss[name] = true; end
    for slot = 0, 15 do
        local it = set.items[slot];
        if it then
            local name = itemName(it.id);
            lines[#lines + 1] = { ('%-6s %s'):format(game.SLOTS[slot].label, name), miss[name] and theme.C.bad or theme.C.text, 13 };
        end
    end
    if set.glam then
        local g = sets.get(set.glam);
        lines[#lines + 1] = { ('Glamour: set %d%s'):format(set.glam, g and (' (' .. g.name .. ')') or ' (empty)'), theme.C.accent, 13 };
    end
    if #M.missing(set.n) > 0 then lines[#lines + 1] = { 'Red: not in your inventory or wardrobes.', theme.C.dim, 12 }; end
    lines[#lines + 1] = { 'Double-click: equip  ·  Right-click: more', theme.C.dim, 12 };
    return lines;
end

---The set you wear now (the last put on), else the one chosen in the list.
function M.current()
    return sets.last or V.sel;
end

---Puts on set n. True when asked of the server.
function M.equip(n)
    local ok = sets.equip(n);
    changed();
    return ok;
end

---Saves what you wear as a new set (the first free number). Returns its number.
function M.add()
    local n = sets.firstFree();
    if not n then sets.say('No free gear set.'); return nil; end
    sets.saveCurrent(n);
    V.sel = n;
    changed();
    return n;
end

---Change Icon's choices for set n: its main weapon (the default), its job, any of its pieces, a picture.
function M.iconItems(n)
    local set = sets.get(n);
    if not set then return {}; end
    local cur = set.icon;
    local function pick(spec) return function () sets.setIcon(n, spec); end; end
    local function mark(label, on) return on and (label .. '  *') or label; end
    local out = {
        { mark('Main Weapon', cur == nil), pick(nil) },
        { mark('Job', cur == 'job'), pick('job'), not set.job },
    };
    for slot = 0, 15 do
        local it = set.items[slot];
        if it and it.id then
            local spec = 'item:' .. it.id;
            out[#out + 1] = { mark(('%s: %s'):format(game.SLOTS[slot].label, itemName(it.id)), cur == spec), pick(spec) };
        end
    end
    out[#out + 1] = { mark('Picture...', cur and cur:match('^pic:') ~= nil),
        function () require('modules.ui.windows.iconpick').pick({ kind = 'gs', id = n, name = set.name }); end };
    return out;
end

---What a set is shown by drawn in a box (its own choice, else its main weapon). False when there is nothing.
function M.drawIcon(dl, set, x0, y0, size, s)
    if not set then return false; end
    local how, v = sets.iconOf(set);
    if how == 'job' then require('modules.ui.windows.hud').jobIcon(dl, x0, y0, size, v, s); return true; end
    local tex = (how == 'pic' and require('modules.ui.icons').load(v)) or (how == 'item' and require('modules.ui.gfx').item(v)) or nil;
    if not tex then return false; end
    dl:AddImage(tex.ptr, { x0, y0 }, { x0 + size, y0 + size }, { 0, 0 }, { 1, 1 }, 0xFFFFFFFF);
    return true;
end

---The picture a set is dragged with (its own choice or its main weapon), or nil (its job: a glyph).
function M.dragIcon(set)
    local how, v = sets.iconOf(set);
    if how == 'pic' then return require('modules.ui.icons').load(v) or nil; end
    if how == 'item' then return require('modules.ui.gfx').item(v); end
    return nil;
end

---The right-click menu of set n: { { label, fn, disabled } }.
function M.menuItems(n, prev, nextN)
    local set = sets.get(n);
    return {
        { 'Equip Set', function () M.equip(n); end },
        { 'Reassign Gear (what you wear now)', function () sets.saveCurrent(n); changed(); end },
        { 'Move Set Up', function () sets.swap(n, prev); V.sel = prev; changed(); end, not prev },
        { 'Move Set Down', function () sets.swap(n, nextN); V.sel = nextN; changed(); end, not nextN },
        { set and set.glam and 'Change Glamour Link' or 'Link Glamour', function () V.pickGlam = n; end },
        { 'Remove Glamour Link', function () sets.setGlam(n, nil); end, not (set and set.glam) },
        { 'Change Set Name', function () V.rename = { n = n, buf = { set and set.name or '' }, focus = true }; end },
        { 'Change Icon', function () W.openMenu(('Icon: %d  %s'):format(n, set and set.name or ''), M.iconItems(n)); end },
        { 'Delete Set', function ()
            W.openMenu(('Delete set %d?'):format(n), {
                { 'Delete', function () sets.delete(n); if V.sel == n then V.sel = nil; end changed(); end },
                { 'Cancel', function () end },
            });
            return true;
        end },
    };
end

---A row was clicked: chooses it, or (picking a glamour) links it.
function M.clicked(n)
    if V.pickGlam then
        if V.pickGlam ~= n then sets.setGlam(V.pickGlam, n); end
        V.sel, V.pickGlam = V.pickGlam, nil;
        return;
    end
    V.sel = n;
end

-- A small glamour plate: a framed square with the linked set's number.
local function plate(dl, x, y, n, s)
    local w = 30 * s;
    dl:AddRect({ x, y }, { x + w, y + 20 * s }, theme.u32(theme.C.accent, 0.8), 3 * s, 0, 1.2 * s);
    W.textCentre(dl, x + w / 2, y + 2 * s, tostring(n), theme.C.accent, 13, 'number');
    return w;
end

-- The set you wear now: a gold crescent at the row's left.
local function crescent(dl, cx, cy, r, s)
    dl:AddCircleFilled({ cx, cy }, r, theme.u32(theme.C.accent), 20);
    dl:AddCircleFilled({ cx + r * 0.45, cy }, r * 0.78, theme.u32({ 0.16, 0.15, 0.14 }, 1), 20);
end

-- A warning triangle (a piece is missing).
local function warn(dl, x, y, s)
    local c = theme.u32(theme.C.bad);
    dl:AddTriangleFilled({ x + 9 * s, y }, { x + 18 * s, y + 16 * s }, { x, y + 16 * s }, c);
    W.textCentre(dl, x + 9 * s, y + 2 * s, '!', { 0, 0, 0, 1 }, 13, true);
end

-- The name being typed: Enter, or clicking elsewhere once it was being typed in, keeps it.
local function nameInput(r, x, y, w)
    imgui.SetCursorScreenPos({ x, y });
    imgui.PushItemWidth(w);
    if r.focus then imgui.SetKeyboardFocusHere(0); r.focus = nil; end
    local enter = imgui.InputTextWithHint('##gsname', 'Set name', r.buf, 16, ImGuiInputTextFlags_EnterReturnsTrue);
    local active = imgui.IsItemActive();
    imgui.PopItemWidth();
    if enter or (r.typing and not active) then
        sets.rename(r.n, r.buf[1]);
        V.rename = nil;
    end
    if active then r.typing = true; end
end

-- FFXIV's item-level star.
local function star(dl, cx, cy, r, col)
    local pts = {};
    for k = 0, 9 do
        local an = -math.pi / 2 + k * math.pi / 5;
        local rr = (k % 2 == 0) and r or r * 0.45;
        pts[#pts + 1] = { cx + math.cos(an) * rr, cy + math.sin(an) * rr };
    end
    for k = 1, 10, 2 do   -- the five points, each a triangle from the middle
        dl:AddTriangleFilled({ cx, cy }, pts[k], pts[(k % 10) + 1], col);
        dl:AddTriangleFilled({ cx, cy }, pts[k], pts[((k - 2) % 10) + 1], col);
    end
end

local function row(dl, set, x, y, w, prev, nextN)
    local s = theme.s;
    local h = M.ROW * s;
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover = W.hit('##gs' .. set.n, w, h);
    -- dragged onto a hotbar slot: the slot puts it on
    local how, v = sets.iconOf(set);
    W.dragSource({ kind = 'gs', id = set.n, name = set.name, icon = M.dragIcon(set), iconJob = how == 'job' and v or nil });
    local click, rclick = imgui.IsItemClicked(0), imgui.IsItemClicked(1);
    local dbl = (hover and imgui.IsMouseDoubleClicked(0)) or W.padClicked(2);   -- (a pad's Y)
    local sel = V.sel == set.n;
    if sel then   -- the chosen set lit, as FFXIV's list
        if not theme.piece(dl, theme.P.rowHover, x, y, x + w, y + h) then
            dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.select), 4 * s);
        end
    elseif hover then
        dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.hover), 4 * s);
    end
    if sets.last == set.n then crescent(dl, x + 10 * s, y + h / 2, 8 * s, s); end   -- the set you wear now
    local ty = y + (h - 18 * s) / 2;
    W.textRight(dl, x + 46 * s, ty, tostring(set.n), sets.last == set.n and theme.C.accent or theme.C.dim, 15, 'number');
    local isz = 26 * s;
    -- what it is shown by (as on a hotbar: its own choice, else its main weapon), else its job's
    if not M.drawIcon(dl, set, x + 54 * s, y + (h - isz) / 2, isz, s) and set.job then
        require('modules.ui.windows.hud').jobIcon(dl, x + 54 * s, y + (h - isz) / 2, isz, set.job, s);
    end
    local right = x + w - 8 * s;
    -- from the right: the warning, the glamour plate, the level
    local miss = M.missing(set.n);
    if #miss > 0 then warn(dl, right - 18 * s, y + (h - 16 * s) / 2, s); end
    right = right - 26 * s;
    if set.glam then plate(dl, right - 30 * s, y + (h - 20 * s) / 2, set.glam, s); end
    right = right - 38 * s;
    local lv = sets.level(set);
    if lv > 0 then
        local tw = W.measure(tostring(lv), 15, 'number');
        W.textRight(dl, right, ty, tostring(lv), theme.C.orange, 15, 'number');
        star(dl, right - tw - 9 * s, ty + 9 * s, 7 * s, theme.u32(theme.C.orange));
    end
    local nx = x + 90 * s;
    if V.rename and V.rename.n == set.n then
        nameInput(V.rename, nx, y + (h - 26 * s) / 2, right - 56 * s - nx);
    else
        W.text(dl, nx, ty, set.name, sel and theme.C.title or theme.C.text, 16);
    end

    if click then M.clicked(set.n); end
    if dbl and not V.pickGlam then M.equip(set.n); end
    if rclick then
        V.sel = set.n;
        W.openMenu(('%d  %s'):format(set.n, set.name), M.menuItems(set.n, prev, nextN));
    end
    if hover and not W.menu and not W.drag then W.tip(M.tipLines(set)); end
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 6 * s, win.y + 4 * s, win.w - 12 * s;
    local list = sets.list();

    -- the top: + (a new set) and update (the set you wear now), or the glamour being picked
    if V.pickGlam then
        W.text(dl, x + 4 * s, y + 6 * s, ('Choose the glamour for set %d.'):format(V.pickGlam), theme.C.accent, 15);
        imgui.SetCursorScreenPos({ x + w - 90 * s, y });
        if W.button('##gscancel', 'Cancel', 90 * s, 28 * s) then V.pickGlam = nil; end
    else
        imgui.SetCursorScreenPos({ x, y });
        if W.button('##gsadd', '+', 34 * s, 28 * s) then M.add(); end
        if imgui.IsItemHovered() then W.tip({ 'Save current gear as a new set' }); end
        local cur = M.current();
        imgui.SetCursorScreenPos({ x + 40 * s, y });
        if W.button('##gsupdate', 'Update', 74 * s, 28 * s) and cur then sets.saveCurrent(cur); changed(); end
        if imgui.IsItemHovered() then
            W.tip({ cur and ('Save current gear to set %d'):format(cur) or 'No set worn: choose one first' });
        end
    end
    y = y + 36 * s;

    local footH = 44 * s;
    imgui.SetCursorScreenPos({ x, y });
    local listH = math.max(60 * s, win.y + win.h - footH - y);
    imgui.BeginChild('##gslist', { w, listH }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground);
    local ok, err = pcall(function ()
        local ldl = imgui.GetWindowDrawList();
        local cx, cy = imgui.GetCursorScreenPos();
        local rw = w - 14 * s;
        if #list == 0 then
            W.empty(ldl, cx + rw / 2, cy + 120 * s, 'No gear sets yet: + saves what you wear.');
            return;
        end
        -- only the rows in sight are drawn
        local step = (M.ROW + 2) * s;
        local top, viewH = imgui.GetScrollY() or 0, listH;
        local first = math.max(1, math.floor(top / step) + 1);
        local last = math.min(#list, math.ceil((top + viewH) / step) + 1);
        M.drawn = 0;
        for i = first, last do
            local set = list[i];
            local prev = list[i - 1] and list[i - 1].n or (set.n > 1 and set.n - 1 or nil);
            local nextN = list[i + 1] and list[i + 1].n or (set.n < sets.COUNT and set.n + 1 or nil);
            row(ldl, set, cx, cy + (i - 1) * step, rw, prev, nextN);
            M.drawn = M.drawn + 1;
        end
        imgui.SetCursorScreenPos({ cx, cy + #list * step });
        imgui.Dummy({ 1, 1 });
    end);
    imgui.EndChild();
    if not ok then error(err, 0); end

    -- the foot: Equip Set and how many sets there are
    local fy = win.y + win.h - footH + 8 * s;
    imgui.SetCursorScreenPos({ x, fy });
    if W.button('##gsequip', 'Equip Set', 130 * s, 28 * s) and V.sel then M.equip(V.sel); end
    W.counter(dl, x + w - 4 * s, fy + 5 * s, ('%d/%d'):format(#list, sets.COUNT), 15);
end

M.def = { id = 'gearsets', title = 'Gear Set List', w = W_PX, h = 660, x = 0.55, y = 0.10, minW = 340, minH = 300, draw = draw,
    dock = dock, dockTo = 'character', closeWith = 'character',
    onClose = function () V.rename, V.pickGlam = nil, nil; end };

return M;
