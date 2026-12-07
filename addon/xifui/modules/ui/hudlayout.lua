--[[
* xifui - HUD Layout, as FFXIV's: the screen dims under a grid, every HUD element (bars, party list,
* hotbars, menu bar, minimap, hidden ones too) shows as an outlined box with its name, and each is dragged
* straight into place (snapping to the grid) and given its own size. A small dialog picks the element, its
* size and whether it shows, and one of four saved layouts. Nothing changes until Save.
*
* Windows opened by keys (Character, Inventory, ...) aren't part of it: they are dragged anywhere, always.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local wm    = require('modules.ui.wm');

local M = { on = false, draft = {}, sel = nil, layout = 1, dirty = false, snap = true,
    drag = nil, dialog = nil };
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

---Puts a layout into the windows' states (what HUD Layout's Save does, and /xifui hudlayout n).
function M.apply(layout)
    for _, def in ipairs(M.elements()) do
        local p = layout[def.id];
        if p then
            local st = wm.state(def.id);
            st.x, st.y, st.size, st.open = p.x, p.y, wm.ownSize(p), p.open ~= false;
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

---Outside the editor: uses saved layout n (/xifui hudlayout n). False when there is none.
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
    local w, h = wm.hudBox(def, s);
    local x, y = p.x, p.y;
    if not x then x, y = wm.hudHome(def, s, sw, sh); end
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

function M.default(id)
    local p = M.draft[id];
    p.x, p.y, p.size = nil, nil, nil;
    M.dirty = true;
end

function M.defaultAll()
    for _, def in ipairs(M.elements()) do M.default(def.id); end
end

-- ---------------------------------------------------------------- drawing

---Behind everything: the dimmed world and the grid, and a canvas that takes the clicks on elements.
function M.drawBack(sw, sh)
    local s = wm.baseS;
    local bg = imgui.GetBackgroundDrawList();
    bg:AddRectFilled({ 0, 0 }, { sw, sh }, theme.u32({ 0, 0, 0 }, 0.45));
    local g = grid();
    local n = 0;
    local x = 0;
    while x <= sw do
        bg:AddLine({ x, 0 }, { x, sh }, theme.u32({ 1, 1, 1 }, n % 4 == 0 and 0.08 or 0.035), 1);
        x, n = x + g, n + 1;
    end
    n = 0;
    local y = 0;
    while y <= sh do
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
    if imgui.Begin('###xifui_hudlayout_canvas', { true }, flags) then
        imgui.SetCursorScreenPos({ 0, 0 });
        imgui.InvisibleButton('##hudcanvas', { sw, sh });
        local mx, my = imgui.GetMousePos();
        if imgui.IsItemClicked(0) then
            local pick, area;
            for _, def in ipairs(M.elements()) do
                local x0, y0, x1, y1 = M.box(def, sw, sh);
                if mx >= x0 and mx < x1 and my >= y0 and my < y1 then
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
    imgui.End();
end

-- the dialog's place (screen px), kept while xifui runs
local DLG_W, DLG_H = 340, 506;

local function layoutButtons(dl, x, y, s)
    W.label(dl, x, y + 8 * s, 'LAYOUT', 15);
    local bx = x + 86 * s;
    for n = 1, M.LAYOUTS do
        local b = 38 * s;
        imgui.SetCursorScreenPos({ bx, y });
        local _, _, hover = W.hit('##lay' .. n, b, b);
        local on = n == M.layout;
        dl:AddRectFilled({ bx, y }, { bx + b, y + b }, theme.u32(on and { 0.34, 0.28, 0.16 } or { 0.16, 0.16, 0.16 }, 0.95), 4 * s);
        dl:AddRect({ bx, y }, { bx + b, y + b }, theme.u32(on and theme.C.accent or { 1, 1, 1 }, on and 1 or (hover and 0.4 or 0.15)), 4 * s, 0, (on and 2 or 1) * s);
        W.textCentre(dl, bx + b / 2, y + 7 * s, tostring(n), on and theme.C.accent or theme.C.text, 22, 'number');
        if imgui.IsItemClicked(0) then M.pick(n); end
        if hover then W.tip({ { 'Layout ' .. n, theme.C.title, 14 }, { M.saved(n) and 'Saved.' or 'Not saved yet: starts as the one shown.', theme.C.dim, 13 } }); end
        bx = bx + b + 8 * s;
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
    if imgui.Begin('HUD Layout###xifui_hudlayout', { true }, flags) then
        local ok, err = pcall(M.dialogBody, d.x, d.y, w, h, s, sw, sh);
        if not ok then imgui.TextColored(theme.C.bad, tostring(err)); end
    end
    imgui.End();
end

function M.dialogBody(x, y, w, h, s, sw, sh)
    local dl = imgui.GetWindowDrawList();
    theme.window(dl, x, y, x + w, y + h, true);
    W.text(dl, x + 14 * s, y + 4 * s, 'HUD Layout', theme.C.title, 20, 'title');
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
    imgui.InvisibleButton('##hldrag', { w - cs - 20 * s, 36 * s });
    if imgui.IsItemActive() and imgui.IsMouseDragging(0, 1) then
        local dx, dy = wm.dragDelta();
        imgui.ResetMouseDragDelta(0);
        M.dialog.x, M.dialog.y = M.dialog.x + dx, M.dialog.y + dy;
    end

    local px, pw = x + 14 * s, w - 28 * s;
    local cy = y + 46 * s;
    layoutButtons(dl, px, cy, s);
    cy = cy + 50 * s;

    -- the elements: tick to show, click to pick
    cy = W.headingAt(dl, px, cy, pw, 'Elements');
    for _, def in ipairs(M.elements()) do
        local p = M.draft[def.id];
        local rh = 26 * s;
        local sel = def.id == M.sel;
        imgui.SetCursorScreenPos({ px, cy });
        local _, _, th = W.hit('##hs' .. def.id, 24 * s, rh);
        if imgui.IsItemClicked(0) then p.open = not p.open; M.dirty = true; end
        W.tick(dl, px + 2 * s, cy + 5 * s, 16 * s, p.open, th);
        imgui.SetCursorScreenPos({ px + 28 * s, cy });
        local _, _, hover = W.hit('##he' .. def.id, pw - 28 * s, rh);
        if sel then
            dl:AddRectFilledMultiColor({ px + 26 * s, cy }, { px + pw, cy + rh }, theme.u32({ 0.62, 0.45, 0.22 }, 0.75),
                theme.u32({ 0.62, 0.45, 0.22 }, 0), theme.u32({ 0.62, 0.45, 0.22 }, 0), theme.u32({ 0.62, 0.45, 0.22 }, 0.75));
        elseif hover then
            dl:AddRectFilled({ px + 26 * s, cy }, { px + pw, cy + rh }, theme.u32({ 1, 1, 1 }, 0.06), 3 * s);
        end
        if imgui.IsItemClicked(0) then M.sel = def.id; end
        W.text(dl, px + 34 * s, cy + 4 * s, M.name(def), sel and theme.C.title or (p.open and theme.C.text or theme.C.dim), 14);
        W.textRight(dl, px + pw - 6 * s, cy + 5 * s, ('%d%%'):format(math.floor(sizeOf(p) * 100 + 0.5)), theme.C.dim, 13, 'number');
        cy = cy + rh + 2 * s;
    end
    cy = cy + 8 * s;

    -- the one picked: its size
    local def = M.sel and wm.defs[M.sel];
    cy = W.headingAt(dl, px, cy, pw, def and M.name(def) or 'Pick an element', def and 'diamond' or false);
    if def then
        local p = M.draft[def.id];
        W.label(dl, px, cy + 4 * s, 'SIZE', 14);
        imgui.SetCursorScreenPos({ px + 60 * s, cy });
        local dir = W.stepper('##hsize', ('%d%%'):format(math.floor(sizeOf(p) * 100 + 0.5)), 130 * s);
        if dir ~= 0 then M.resize(def.id, M.step(sizeOf(p), dir), sw, sh); end
        local x0, y0 = M.box(def, sw, sh);
        W.textRight(dl, px + pw, cy + 5 * s, ('X %d  Y %d'):format(x0, y0), theme.C.dim, 13, 'number');
    else
        W.text(dl, px, cy + 2 * s, 'Click one on the screen, or in the list.', theme.C.dim, 13);
    end
    cy = cy + 34 * s;

    imgui.SetCursorScreenPos({ px, cy });
    M.snap = W.toggle('##hsnap', 'Snap to the grid', M.snap);
    cy = cy + 32 * s;

    -- Default (the one picked), Default All; Save, Close
    local bw = (pw - 8 * s) / 2;
    imgui.SetCursorScreenPos({ px, cy });
    if W.button('##hdef', 'Default', bw) and M.sel then M.default(M.sel); end
    imgui.SetCursorScreenPos({ px + bw + 8 * s, cy });
    if W.button('##hdefall', 'Default All', bw) then M.defaultAll(); end
    cy = cy + 36 * s;
    imgui.SetCursorScreenPos({ px, cy });
    if W.button('##hsave', 'Save', bw) then M.save(); end
    imgui.SetCursorScreenPos({ px + bw + 8 * s, cy });
    if W.button('##hclose', 'Close', bw) then M.tryClose(); end
end

return M;
