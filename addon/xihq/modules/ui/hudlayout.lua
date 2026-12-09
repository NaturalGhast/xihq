--[[
* XIHQ - HUD Layout, as FFXIV's: the screen dims under a grid, every HUD element (bars, party list,
* hotbars, menu bar, minimap, hidden ones too) shows as an outlined box with its name, and each is dragged
* straight into place (snapping to the grid) and given its own size. A small dialog, laid out as FFXIV's: one
* of four saved layouts, which kinds of element are shown (System, Hotbars), the element being worked on in a
* dropdown (picking it there is the same as clicking it on the screen), its size and whether it shows, and
* Default All, Default and Save. Nothing changes until Save.
*
* Windows opened by keys (Character, Inventory, ...) aren't part of it: they are dragged anywhere, always.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local wm    = require('modules.ui.wm');

local M = { on = false, draft = {}, sel = nil, layout = 1, dirty = false, snap = true, grid = true,
    drag = nil, dialog = nil, filter = { system = true, hotbars = true, duty = true } };
wm.editor = M;

M.LAYOUTS = 4;
M.SIZES = { 0.5, 0.6, 0.7, 0.8, 0.9, 1.0, 1.1, 1.2, 1.4, 1.6, 1.8, 2.0 };
M.GRID = 8;    -- grid step at 1080p

-- Names for the elements, where their definitions have none.
M.NAMES = {
    parameters = 'HP / MP / TP', target = 'Target', party = 'Party List', menubar = 'Menu Bar',
    minimap = 'Minimap', hotbar1 = 'Hotbar 1', hotbar2 = 'Hotbar 2',
    castbar = 'Cast Bar', targetcast = 'Target Cast Bar',
};

local function S() return wm.S; end

---The HUD elements, in the order they are registered.
function M.elements()
    local out = {};
    for _, def in ipairs(wm.list) do if def.hud and not def.docked then out[#out + 1] = def; end end   -- docked: drawn on another
    return out;
end

function M.name(def) return def.label or M.NAMES[def.id] or def.id; end

-- The kinds of element, as FFXIV's filters.
M.KINDS = { { 'system', 'System' }, { 'hotbars', 'Hotbars' }, { 'duty', 'Duty' } };

-- The dropdown's order within a kind (the rest after these, by name; hotbars by number).
M.ORDER = { exp = 1, parameters = 2, castbar = 3, target = 4, buffs = 5, debuffs = 6, party = 7, chat = 8, minimap = 9,
    menuicons = 10, invgrid = 11, gil = 12, menubar = 13 };

function M.kind(def)
    return def.hudKind or (tostring(def.id):match('^hotbar%d') and 'hotbars') or 'system';
end

---Whether an element's kind is ticked in the filters (unticked: not on the screen to click, nor in the list).
function M.shown(def) return M.filter[M.kind(def)] ~= false; end

local function rank(def)
    local n = tostring(def.id):match('^hotbar(%d+)$');
    if n then return 100 + tonumber(n); end
    return M.ORDER[def.id] or 50;
end

---The dropdown's list: the elements the filters show, a heading per kind, hidden ones greyed.
function M.choices()
    local out = {};
    for _, k in ipairs(M.KINDS) do
        local defs = {};
        for _, def in ipairs(M.elements()) do
            if M.kind(def) == k[1] and M.shown(def) then defs[#defs + 1] = def; end
        end
        table.sort(defs, function (a, b)
            local ra, rb = rank(a), rank(b);
            if ra ~= rb then return ra < rb; end
            return M.name(a) < M.name(b);
        end);
        if #defs > 0 then
            out[#out + 1] = { head = k[2] };
            for _, def in ipairs(defs) do
                local p = M.draft[def.id];
                local hidden = p and p.open == false;
                out[#out + 1] = { key = def.id, label = M.name(def), dim = hidden or nil, note = hidden and 'hidden' or nil };
            end
        end
    end
    return out;
end

---Picks the element being worked on: from the dropdown, the same as clicking it on the screen.
function M.choose(id)
    if id and not (wm.defs[id] and M.draft[id]) then return; end
    M.sel = id;
end

---Ticks or unticks a kind; the element picked goes when its kind is hidden.
function M.setFilter(kind, on)
    M.filter[kind] = on and true or false;
    local def = M.sel and wm.defs[M.sel];
    if def and not M.shown(def) then M.sel = nil; end
end

---What the dropdown's field says.
function M.fieldText()
    local def = M.sel and wm.defs[M.sel];
    return def and M.name(def) or 'Pick an element';
end

local function copy(p) return { x = p.x, y = p.y, size = wm.ownSize(p), open = p.open }; end

---What the windows' states say now, as a layout: { [id] = { x, y, size, open } }.
function M.current()
    local out = {};
    for _, def in ipairs(M.elements()) do
        local st = wm.state(def.id);
        out[def.id] = { x = st.x, y = st.y, size = wm.ownSize(st), open = st.open ~= false };
    end
    return out;
end

---Saved layout n (nil when never saved).
function M.saved(n)
    local all = S().hud_layouts;
    return all and all[n] or nil;
end

-- ---------------------------------------------------------------- open, save, close

function M.open()
    if M.on then return; end
    M.on, M.dirty, M.drag, M.sel = true, false, nil, nil;
    M.layout = tonumber(S().hud_layout) or 1;
    M.draft = M.current();
    M.focus = true;
    W.closeMenu();
end

---Puts a layout into the windows' states (what HUD Layout's Save does, and /xihq hudlayout n).
function M.apply(layout)
    for _, def in ipairs(M.elements()) do
        local p = layout[def.id];
        if p then
            local st = wm.state(def.id);
            if def.external then   -- the chat: its size here, its place its own (moved there if set)
                st.size, st.open = wm.ownSize(p), true;
                if p.x and def.moveTo then
                    -- put back with Default: its window at the default size too (once; a layout used later
                    -- keeps the size it is)
                    local w, h;
                    if p.boxDefault and def.defaultBox then
                        local io = imgui.GetIO();
                        w, h = def.defaultBox(wm.baseS * wm.sizeOf(def.id), io.DisplaySize.x, io.DisplaySize.y);
                    end
                    def.moveTo(p.x, p.y, w, h);
                end
                p.boxDefault = nil;
            else
                st.x, st.y, st.size, st.open = p.x, p.y, wm.ownSize(p), p.open ~= false;
            end
        end
    end
end

function M.save()
    M.apply(M.draft);
    local all = S().hud_layouts or {};
    S().hud_layouts = all;
    local snap = {};
    for id, p in pairs(M.draft) do snap[id] = copy(p); end
    all[M.layout] = snap;
    S().hud_layout = M.layout;
    M.dirty = false;
    if wm.saved then wm.saved(); end
end

function M.close()
    M.on, M.drag, M.draft = false, nil, {};
    if W.drop and tostring(W.drop.id):find('^##hl') then W.closeDrop(); end
end

---Close: asks first when there are changes not saved.
function M.tryClose()
    if not M.dirty then M.close(); return; end
    W.openMenu('Save the changes to the HUD?', {
        { 'Save and close', function () M.save(); M.close(); end },
        { 'Close without saving', function () M.close(); end },
        { 'Keep editing', function () end },
    });
end

function M.escape()
    if M.drag then M.drag = nil; return true; end
    M.tryClose();
    return true;
end

---Switches to layout n while editing (unsaved: picks it up as it was saved, else keeps the one shown).
function M.pick(n)
    if n == M.layout then return; end
    M.layout = n;
    local l = M.saved(n);
    if l then
        local d = {};
        for _, def in ipairs(M.elements()) do d[def.id] = l[def.id] and copy(l[def.id]) or copy(M.draft[def.id]); end
        M.draft = d;
    end
    M.dirty = true;
end

---Outside the editor: uses saved layout n (/xihq hudlayout n). False when there is none.
function M.use(n)
    local l = M.saved(n);
    if not l then return false; end
    M.apply(l);
    S().hud_layout = n;
    if wm.saved then wm.saved(); end
    return true;
end

-- ---------------------------------------------------------------- an element's place

local function sizeOf(p) return wm.ownSize(p) or S().scale or 1; end

---An element's box on screen while editing: x0, y0, x1, y1.
function M.box(def, sw, sh)
    local p = M.draft[def.id];
    local s = wm.baseS * sizeOf(p);
    if def.box then   -- the chat: its own window, scaled from the size it is drawn at (or its default box)
        local w, h, bx, by;
        if p.boxDefault and def.defaultBox then
            w, h, bx, by = def.defaultBox(s, sw, sh);
        else
            w, h, bx, by = def.box(s, wm.baseS * wm.sizeOf(def.id), sw, sh);
        end
        local x, y = p.x or bx, p.y or by;
        return x, y, x + w, y + h;
    end
    local w, h = wm.hudBox(def, s);
    local x, y = p.x, p.y;
    if not x then x, y = wm.hudHome(def, s, sw, sh, function (id) return M.draft[id]; end); end
    return x, y, x + w, y + h;
end

local function grid() return M.GRID * wm.baseS; end

local function snapTo(v)
    if not M.snap then return math.floor(v + 0.5); end
    local g = grid();
    return math.floor(v / g + 0.5) * g;
end

---Moves an element to x, y (its top-left), kept on the screen.
function M.move(id, x, y, sw, sh)
    local def = wm.defs[id];
    local p = M.draft[id];
    local x0, y0, x1, y1 = M.box(def, sw, sh);
    local w, h = x1 - x0, y1 - y0;
    p.x = math.max(0, math.min(sw - w, snapTo(x)));
    p.y = math.max(0, math.min(sh - h, snapTo(y)));
    M.dirty = true;
end

---Sets an element's size, keeping its middle where it was.
function M.resize(id, size, sw, sh)
    local def = wm.defs[id];
    local x0, y0, x1, y1 = M.box(def, sw, sh);
    local p = M.draft[id];
    p.x, p.y = x0, y0;
    p.size = size;
    local nx0, ny0, nx1, ny1 = M.box(def, sw, sh);
    M.move(id, (x0 + x1) / 2 - (nx1 - nx0) / 2, (y0 + y1) / 2 - (ny1 - ny0) / 2, sw, sh);
end

---The next size up (dir 1) or down (dir -1) in SIZES from a size.
function M.step(size, dir)
    if dir > 0 then
        for _, v in ipairs(M.SIZES) do if v > size + 0.001 then return v; end end
        return M.SIZES[#M.SIZES];
    end
    for i = #M.SIZES, 1, -1 do if M.SIZES[i] < size - 0.001 then return M.SIZES[i]; end end
    return M.SIZES[1];
end

---Default: back to its home and the default size. Its home follows the screen and sizes from then on
---(nothing is stored), so a hotbar goes back centred on the stack at the bottom, at any screen size.
function M.default(id)
    local p = M.draft[id];
    if not p then return; end
    p.x, p.y, p.size = nil, nil, nil;
    local def = wm.defs[id];
    if def and def.box then   -- the chat keeps its own place: given its home and size, moved there on Save
        p.boxDefault = def.defaultBox ~= nil;
        local io = imgui.GetIO();
        local sw, sh = io.DisplaySize.x, io.DisplaySize.y;
        local x0, y0, x1, y1 = M.box(def, sw, sh);
        local fx, fy = def.x or 0.01, def.y or 0.92;
        p.x = math.floor(fx * sw - wm.thirdAnchor(fx) * (x1 - x0) + 0.5);
        p.y = math.floor(fy * sh - wm.thirdAnchor(fy) * (y1 - y0) + 0.5);
    end
    M.dirty = true;
end

function M.defaultAll()
    for _, def in ipairs(M.elements()) do M.default(def.id); end
end

---Default All, asked first (every element's place and size go).
function M.askDefaultAll()
    W.openMenu('Put every element back in its default place and size?', {
        { 'Default All', function () M.defaultAll(); end },
        { 'Cancel', function () end },
    });
end

-- ---------------------------------------------------------------- drawing

---Behind everything: the dimmed world and the grid, and a canvas that takes the clicks on elements.
function M.drawBack(sw, sh)
    local s = wm.baseS;
    local bg = imgui.GetBackgroundDrawList();
    bg:AddRectFilled({ 0, 0 }, { sw, sh }, theme.u32({ 0, 0, 0 }, 0.45));
    local g = grid();
    if not (g >= 4) then g = 4; end   -- (a step of 0 or not a number never ended the lines)
    local n = 0;
    local x = M.grid and 0 or sw + 1;
    while x <= sw and n < 4096 do
        bg:AddLine({ x, 0 }, { x, sh }, theme.u32({ 1, 1, 1 }, n % 4 == 0 and 0.08 or 0.035), 1);
        x, n = x + g, n + 1;
    end
    n = 0;
    local y = M.grid and 0 or sh + 1;
    while y <= sh and n < 4096 do
        bg:AddLine({ 0, y }, { sw, y }, theme.u32({ 1, 1, 1 }, n % 4 == 0 and 0.08 or 0.035), 1);
        y, n = y + g, n + 1;
    end
    -- the screen's middle
    bg:AddLine({ sw / 2, 0 }, { sw / 2, sh }, theme.u32(theme.C.accent, 0.18), 1);
    bg:AddLine({ 0, sh / 2 }, { sw, sh / 2 }, theme.u32(theme.C.accent, 0.18), 1);

    -- the canvas: a click picks the element under the mouse (the smallest, when they overlap); a drag moves it
    imgui.SetNextWindowPos({ 0, 0 }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ sw, sh }, ImGuiCond_Always);
    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoResize,
        ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoSavedSettings,
        ImGuiWindowFlags_NoBringToFrontOnFocus, ImGuiWindowFlags_NoFocusOnAppearing);
    if imgui.Begin('###xihq_hudlayout_canvas', { true }, flags) then
        imgui.SetCursorScreenPos({ 0, 0 });
        imgui.InvisibleButton('##hudcanvas', { sw, sh });
        local mx, my = imgui.GetMousePos();
        if imgui.IsItemClicked(0) then
            local pick, area;
            for _, def in ipairs(M.elements()) do
                local x0, y0, x1, y1 = M.box(def, sw, sh);
                if M.shown(def) and mx >= x0 and mx < x1 and my >= y0 and my < y1 then
                    local a = (x1 - x0) * (y1 - y0);
                    if not area or a < area then pick, area = def.id, a; end
                end
            end
            M.sel = pick;
            if pick then
                local x0, y0 = M.box(wm.defs[pick], sw, sh);
                M.drag = { id = pick, dx = mx - x0, dy = my - y0 };
            end
        end
        if M.drag then
            if imgui.IsMouseDown(0) then
                M.move(M.drag.id, mx - M.drag.dx, my - M.drag.dy, sw, sh);
            else
                M.drag = nil;
            end
        end
        -- every element's box and name (selected: orange)
        local dl = imgui.GetWindowDrawList();
        for _, def in ipairs(M.elements()) do
          if M.shown(def) then
            local x0, y0, x1, y1 = M.box(def, sw, sh);
            local sel = def.id == M.sel;
            local shown = M.draft[def.id].open;
            if sel then dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32(theme.C.orange, 0.16)); end
            if not shown then dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.35)); end
            dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32(sel and theme.C.orange or { 0.85, 0.85, 0.85 }, sel and 1 or 0.55),
                0, 0, (sel and 2 or 1) * s);
            local name = M.name(def) .. (shown and '' or '  (hidden)');
            local tw, th = W.measure(name, 13);
            dl:AddRectFilled({ x0, y0 }, { x0 + tw + 10 * s, y0 + th + 4 * s }, theme.u32({ 0, 0, 0 }, 0.6));
            W.text(dl, x0 + 5 * s, y0 + 2 * s, name, sel and theme.C.orange or theme.C.text, 13);
          end
        end
    end
    imgui.End();
end

-- the dialog's size at 1080p; its place (screen px) is kept while XIHQ runs
local DLG_W, DLG_H = 440, 272;

---The four layouts (FFXIV's numbered buttons, the one in use gold) and the gear for the editor's settings.
local function layoutRow(dl, x, y, w, s)
    local gs = 28 * s;
    local gap = 10 * s;
    local bw = (w - gs - 12 * s - gap * (M.LAYOUTS - 1)) / M.LAYOUTS;
    local bh = 30 * s;
    for n = 1, M.LAYOUTS do
        local bx = x + (n - 1) * (bw + gap);
        imgui.SetCursorScreenPos({ bx, y });
        local _, _, hover = W.hit('##lay' .. n, bw, bh);
        local on = n == M.layout;
        theme.numButton(dl, bx, y, bx + bw, y + bh, on, hover);
        W.textCentre(dl, bx + bw / 2, y + 2 * s, tostring(n), on and theme.C.title or (hover and theme.C.title or theme.C.text), 24, 'number', true);
        if imgui.IsItemClicked(0) then M.pick(n); end
        if hover then W.tip({ { 'Layout ' .. n, theme.C.title, 14 }, { M.saved(n) and 'Saved.' or 'Not saved yet: starts as the one shown.', theme.C.dim, 13 } }); end
    end
    imgui.SetCursorScreenPos({ x + w - gs, y + (bh - gs) / 2 });
    if W.gear('##hlgear', gs) then
        W.openMenu('HUD Layout', {
            { 'Snap to the grid: ' .. (M.snap and 'On' or 'Off'), function () M.snap = not M.snap; end },
            { 'Show the grid: ' .. (M.grid and 'On' or 'Off'), function () M.grid = not M.grid; end },
        });
    end
end

---In front: the dialog.
function M.drawFront(sw, sh)
    local s = wm.baseS;
    local w, h = DLG_W * s, DLG_H * s;
    if not M.dialog then M.dialog = { x = math.floor((sw - w) / 2), y = math.floor(sh * 0.12) }; end
    local d = M.dialog;
    d.x, d.y = math.max(0, math.min(sw - w, d.x)), math.max(0, math.min(sh - h, d.y));
    imgui.SetNextWindowPos({ d.x, d.y }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ w, h }, ImGuiCond_Always);
    if M.focus then imgui.SetNextWindowFocus(); M.focus = false; end
    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoResize,
        ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoScrollWithMouse, ImGuiWindowFlags_NoSavedSettings);
    if imgui.Begin('HUD Layout###xihq_hudlayout', { true }, flags) then
        local ok, err = pcall(M.dialogBody, d.x, d.y, w, h, s, sw, sh);
        if not ok then imgui.TextColored(theme.C.bad, tostring(err)); end
    end
    imgui.End();
end

function M.dialogBody(x, y, w, h, s, sw, sh)
    local dl = imgui.GetWindowDrawList();
    theme.window(dl, x, y, x + w, y + h, true);
    W.text(dl, x + 14 * s, y + 4 * s, 'HUD Layout', theme.C.title, 20, 'title');
    local hm = package.loaded['modules.ui.hudmode'];   -- which input's places (the pad's are its own)
    local tag = hm and hm.tag and hm.tag();
    if tag then W.text(dl, x + 26 * s + W.measure('HUD Layout', 20, 'title'), y + 10 * s, tag, theme.C.accent, 13); end
    if M.dirty then W.textRight(dl, x + w - 46 * s, y + 10 * s, 'not saved', theme.C.orange, 13); end
    theme.titleRule(dl, x + 8 * s, x + w - 8 * s, y + 35 * s);
    -- close, and the title bar drags the dialog
    local cs = 24 * s;
    imgui.SetCursorScreenPos({ x + w - cs - 10 * s, y + 8 * s });
    imgui.InvisibleButton('##hlclose', { cs, cs });
    local ch = imgui.IsItemHovered();
    if imgui.IsItemClicked(0) then M.tryClose(); end
    theme.closeButton(dl, x + w - cs - 10 * s, y + 8 * s, x + w - 10 * s, y + 8 * s + cs, ch);
    imgui.SetCursorScreenPos({ x, y });
    imgui.InvisibleButton('##hldrag', { math.max(1, w - cs - 20 * s), 36 * s });
    if imgui.IsItemActive() and imgui.IsMouseDragging(0, 1) then
        local dx, dy = wm.dragDelta();
        imgui.ResetMouseDragDelta(0);
        M.dialog.x, M.dialog.y = M.dialog.x + dx, M.dialog.y + dy;
    end

    local px, pw = x + 16 * s, w - 32 * s;
    local cy = y + 48 * s;
    layoutRow(dl, px, cy, pw, s);
    cy = cy + 42 * s;

    -- which kinds of element are shown, in columns as FFXIV's (System, Hotbars, Duty)
    local col = (pw + 8 * s) / 3;
    for i, k in ipairs(M.KINDS) do
        imgui.SetCursorScreenPos({ px + (i - 1) * col, cy });
        local on = W.toggle('##hlk' .. k[1], k[2], M.filter[k[1]] ~= false);
        if on ~= (M.filter[k[1]] ~= false) then M.setFilter(k[1], on); end
    end
    cy = cy + 32 * s;
    theme.rule(dl, px - 4 * s, px + pw + 4 * s, cy);
    cy = cy + 8 * s;

    -- the element being worked on: a dropdown of them all (clicking one on the screen picks it there too)
    W.text(dl, px, cy, 'Current UI Element', theme.C.text, 14);
    cy = cy + 22 * s;
    local gs = 28 * s;
    imgui.SetCursorScreenPos({ px, cy });
    W.dropdown('##hlelem', M.fieldText(), pw - gs - 12 * s, M.choices(), M.sel, M.choose);
    local def = M.sel and wm.defs[M.sel];
    imgui.SetCursorScreenPos({ px + pw - gs, cy - 1 * s });
    if W.gear('##hlelemgear', gs) then
        if def then
            local p = M.draft[def.id];
            local items = { { 'Default (place and size)', function () M.default(def.id); end } };
            if not def.alwaysShown then
                table.insert(items, 1, { p.open and 'Hide it' or 'Show it', function () p.open = not p.open; M.dirty = true; end });
            end
            W.openMenu(M.name(def), items);
        else
            W.openMenu('Current UI Element', { { 'Pick one from the list, or on the screen', function () end, true } });
        end
    end
    cy = cy + 36 * s;

    -- its size, whether it shows, and where it is
    if def then
        local p = M.draft[def.id];
        W.label(dl, px, cy + 4 * s, 'SIZE', 14);
        imgui.SetCursorScreenPos({ px + 50 * s, cy });
        local dir = W.stepper('##hsize', ('%d%%'):format(math.floor(sizeOf(p) * 100 + 0.5)), 130 * s);
        if dir ~= 0 then M.resize(def.id, M.step(sizeOf(p), dir), sw, sh); end
        if not def.alwaysShown then
            imgui.SetCursorScreenPos({ px + 196 * s, cy + 1 * s });
            local open = W.toggle('##hshow', 'Shown', p.open ~= false);
            if open ~= (p.open ~= false) then p.open = open; M.dirty = true; end
        end
        local x0, y0 = M.box(def, sw, sh);
        W.textRight(dl, px + pw, cy + 5 * s, ('X %d  Y %d'):format(x0, y0), theme.C.dim, 13, 'number');
    else
        W.text(dl, px, cy + 4 * s, 'Pick one from the list, or click it on the screen.', theme.C.dim, 13);
    end
    cy = cy + 38 * s;

    -- Default All, Default (the one picked), Save (FFXIV's three; close with the X or Esc)
    local bw = (pw - 24 * s) / 3;
    imgui.SetCursorScreenPos({ px, cy });
    if W.button('##hdefall', 'Default All', bw) then M.askDefaultAll(); end
    imgui.SetCursorScreenPos({ px + bw + 12 * s, cy });
    if W.button('##hdef', 'Default', bw, nil, not def) and def then M.default(def.id); end
    imgui.SetCursorScreenPos({ px + (bw + 12 * s) * 2, cy });
    if W.button('##hsave', 'Save', bw, nil, not M.dirty) then M.save(); end
end

return M;
