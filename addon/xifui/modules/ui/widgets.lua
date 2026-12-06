--[[
* xifui - the pieces windows are made of: buttons, tabs, slots, rows, tooltips, a right-click menu and
* drag-and-drop between windows (an action or item onto a hotbar). Drawn in the FFXIV look (theme.lua).
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');

local W = {};

local function S() return theme.s; end

-- ---------------------------------------------------------------- text

---Text size at a font size (1080p px).
function W.measure(text, size, bold)
    local w, h = 0, 0;
    theme.withFont(size or 15, bold, function ()
        w, h = imgui.CalcTextSize(text);
    end);
    return w or 0, h or 0;
end

---Draws text at a point.
function W.text(dl, x, y, text, col, size, bold, shadow)
    theme.withFont(size or 15, bold, function ()
        if shadow ~= false then dl:AddText({ x + 1, y + 1 }, theme.u32({ 0, 0, 0 }, 0.75), text); end
        dl:AddText({ x, y }, theme.u32(col or theme.C.text), text);
    end);
end

---Draws text so its right edge is at x.
function W.textRight(dl, x, y, text, col, size, bold)
    local w = W.measure(text, size, bold);
    W.text(dl, x - w, y, text, col, size, bold);
end

function W.textCentre(dl, cx, y, text, col, size, bold)
    local w = W.measure(text, size, bold);
    W.text(dl, cx - w / 2, y, text, col, size, bold);
end

---Splits text into lines no wider than width.
function W.wrap(text, width, size)
    local lines = {};
    for para in (tostring(text) .. '\n'):gmatch('(.-)\n') do
        local line = '';
        for word in para:gmatch('%S+') do
            local try = line == '' and word or (line .. ' ' .. word);
            if line ~= '' and W.measure(try, size) > width then
                lines[#lines + 1] = line;
                line = word;
            else
                line = try;
            end
        end
        lines[#lines + 1] = line;
    end
    return lines;
end

---Seconds as a recast: 42, 1:05.
function W.fmtTime(t)
    if t >= 60 then return ('%d:%02d'):format(math.floor(t / 60), math.floor(t % 60)); end
    return ('%.0f'):format(math.ceil(t));
end

-- ---------------------------------------------------------------- controls

local function hit(id, w, h)
    local x, y = imgui.GetCursorScreenPos();
    imgui.InvisibleButton(id, { math.max(1, w), math.max(1, h) });
    return x, y, imgui.IsItemHovered(), imgui.IsItemActive();
end
W.hit = hit;

---A button with a label. Returns true when clicked.
function W.button(id, label, w, h)
    local s = S();
    h = h or 28 * s;
    local x, y, hover, down = hit(id, w, h);
    local dl = imgui.GetWindowDrawList();
    theme.button(dl, x, y, x + w, y + h, down and 'down' or (hover and 'hover' or nil));
    local tw, th = W.measure(label, 14);
    W.text(dl, x + (w - tw) / 2, y + (h - th) / 2, label, hover and theme.C.title or theme.C.text, 14);
    return imgui.IsItemClicked(0);
end

---A row of tabs, each as wide as its name (wrapping to another row when they don't fit); returns the
---chosen index. labels: strings.
function W.tabs(id, labels, current, width)
    local s = S();
    local h = 26 * s;
    local gap = 3 * s;
    local dl = imgui.GetWindowDrawList();
    local used = 0;
    for i, label in ipairs(labels) do
        local on = i == current;
        local lw, lh = W.measure(label, 13, on);
        local tw = math.max(64 * s, lw + 30 * s);
        if i > 1 then
            if used + gap + tw <= width then imgui.SameLine(0, gap); used = used + gap; else used = 0; end
        end
        used = used + tw;
        local x, y, hover = hit(id .. i, tw, h);
        theme.tab(dl, x, y, x + tw, y + h, on, hover);
        W.text(dl, x + (tw - lw) / 2, y + (h - lh) / 2, label, on and theme.C.title or (hover and theme.C.text or theme.C.dim), 13, on);
        if imgui.IsItemClicked(0) then current = i; end
    end
    return current;
end

---A tick box with a label; returns the new value.
function W.toggle(id, label, on)
    local s = S();
    local lw, lh = W.measure(label, 13);
    local h = 24 * s;
    local x, y, hover = hit(id, 22 * s + lw, h);
    local dl = imgui.GetWindowDrawList();
    local bx, by = x, y + (h - 16 * s) / 2;
    dl:AddRectFilled({ bx, by }, { bx + 16 * s, by + 16 * s }, theme.u32({ 0.05, 0.05, 0.05 }, 0.85), 3 * s);
    dl:AddRect({ bx, by }, { bx + 16 * s, by + 16 * s }, theme.u32(hover and theme.C.accent or theme.C.line), 3 * s, 0, 1.5 * s);
    if on then dl:AddRectFilled({ bx + 4 * s, by + 4 * s }, { bx + 12 * s, by + 12 * s }, theme.u32(theme.C.accent), 2 * s); end
    W.text(dl, x + 22 * s, y + (h - lh) / 2, label, hover and theme.C.title or theme.C.dim, 13);
    if imgui.IsItemClicked(0) then return not on; end
    return on;
end

---The small "E" FFXI puts on gear you're wearing, in a slot's corner.
function W.equippedMark(dl, x0, y0)
    local s = S();
    local r = 8 * s;
    local cx, cy = x0 + r + 2 * s, y0 + r + 2 * s;
    dl:AddCircleFilled({ cx, cy }, r, theme.u32({ 0.12, 0.10, 0.06 }, 0.95), 16);
    dl:AddCircle({ cx, cy }, r, theme.u32(theme.C.accent), 16, 1.5 * s);
    W.textCentre(dl, cx, cy - 7 * s, 'E', theme.C.accent, 11, true);
end

---A square slot. Returns hovered, left-clicked, right-clicked, double-clicked, and its box.
function W.slot(id, size, icon, opts)
    opts = opts or {};
    local x, y, hover = hit(id, size, size);
    local dl = imgui.GetWindowDrawList();
    if opts.draw then
        opts.draw(dl, x, y, x + size, y + size, hover);
    else
        theme.slot(dl, x, y, x + size, y + size, icon, hover);
    end
    if opts.count and opts.count > 1 then
        W.textRight(dl, x + size - 3 * S(), y + size - 17 * S(), tostring(opts.count), theme.C.title, 13, true);
    end
    if opts.dim then dl:AddRectFilled({ x, y }, { x + size, y + size }, theme.u32({ 0, 0, 0 }, 0.55), 5 * S()); end
    if opts.worn then W.equippedMark(dl, x, y); end
    if opts.selected then dl:AddRect({ x, y }, { x + size, y + size }, theme.u32(theme.C.accent), 5 * S(), 0, 2.5 * S()); end
    return hover, imgui.IsItemClicked(0), imgui.IsItemClicked(1), hover and imgui.IsMouseDoubleClicked(0),
        { x, y, x + size, y + size };
end

---A heading with a gold rule under it.
function W.heading(text, width)
    local s = S();
    local x, y = hit('##h_' .. text, width, 26 * s);
    local dl = imgui.GetWindowDrawList();
    W.text(dl, x + 2 * s, y + 2 * s, text, theme.C.gold, 15, true);
    theme.rule(dl, x, x + width, y + 22 * s);
end

-- ---------------------------------------------------------------- an action's picture

-- FFXI's elements: fire, ice, wind, earth, lightning, water, light, dark.
W.ELEMENT = {
    [0] = { 0.95, 0.38, 0.25 }, { 0.45, 0.78, 0.98 }, { 0.45, 0.88, 0.50 }, { 0.82, 0.66, 0.35 },
    { 0.78, 0.50, 0.98 }, { 0.30, 0.55, 0.98 }, { 0.98, 0.95, 0.75 }, { 0.55, 0.35, 0.70 },
};
local KIND = { ja = { 0.92, 0.72, 0.35 }, ws = { 0.95, 0.50, 0.30 }, pet = { 0.60, 0.85, 0.60 }, cmd = { 0.70, 0.70, 0.75 }, macro = { 0.55, 0.75, 0.95 } };

---Draws an action as a glyph: a disc in its element's colour (or its kind's) with its initials.
function W.actionGlyph(dl, x0, y0, x1, y1, a)
    local s = S();
    local c = (a.kind == 'ma' and W.ELEMENT[a.element or -1]) or KIND[a.kind] or { 0.7, 0.7, 0.7 };
    local cx, cy, r = (x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) * 0.40;
    dl:AddCircleFilled({ cx, cy }, r, theme.u32({ c[1] * 0.35, c[2] * 0.35, c[3] * 0.35 }, 0.95), 24);
    dl:AddCircleFilled({ cx, cy - r * 0.15 }, r * 0.82, theme.u32(c, 0.55), 24);
    dl:AddCircle({ cx, cy }, r, theme.u32(c, 0.95), 24, 1.5 * s);
    local name = a.name or '?';
    local init = name:gsub('[^%w%s]', ''):gsub('(%w)%w*%s*', '%1'):sub(1, 2);
    if #init < 2 then init = name:sub(1, 2); end
    local size = math.max(10, (x1 - x0) * 0.42 / s);
    W.textCentre(dl, cx, cy - size * s * 0.62, init, theme.C.title, size, true);
end

-- ---------------------------------------------------------------- tooltip

W.tipLines = nil;

---Shows a tooltip by the cursor this frame. lines: { { text, col, size, bold }, ... } (a string is a line).
function W.tip(lines)
    W.tipLines = lines;
end

function W.drawTip()
    local lines = W.tipLines;
    W.tipLines = nil;
    if not lines then return; end
    local s = S();
    local maxW = 320 * s;
    local rows = {};
    for _, l in ipairs(lines) do
        if type(l) == 'string' then l = { l }; end
        local size = l[3] or 14;
        if l.wrap then
            for _, w in ipairs(W.wrap(l[1], maxW, size)) do rows[#rows + 1] = { w, l[2], size, l[4] }; end
        else
            rows[#rows + 1] = { l[1], l[2], size, l[4] };
        end
    end
    local w, h = 0, 0;
    for _, r in ipairs(rows) do
        local rw, rh = W.measure(r[1] == '' and ' ' or r[1], r[3], r[4]);
        r.h = r[1] == '' and rh * 0.5 or rh;
        w, h = math.max(w, rw), h + r.h + 2 * s;
    end
    local pad = 12 * s;
    local io = imgui.GetIO();
    local mx, my = imgui.GetMousePos();
    local x, y = mx + 18 * s, my + 18 * s;
    if x + w + pad * 2 > io.DisplaySize.x then x = mx - w - pad * 2 - 8 * s; end
    if y + h + pad * 2 > io.DisplaySize.y then y = io.DisplaySize.y - h - pad * 2; end
    local dl = imgui.GetForegroundDrawList();
    theme.panel(dl, x, y, x + w + pad * 2, y + h + pad * 2);
    local cy = y + pad;
    for _, r in ipairs(rows) do
        W.text(dl, x + pad, cy, r[1], r[2] or theme.C.text, r[3], r[4]);
        cy = cy + r.h + 2 * s;
    end
end

-- ---------------------------------------------------------------- right-click menu

W.menu = nil;   -- { x, y, title, items = { { label, fn, disabled } } }

---Opens a menu at the cursor.
function W.openMenu(title, items)
    local mx, my = imgui.GetMousePos();
    W.menu = { x = mx, y = my, title = title, items = items, fresh = true };
end

function W.closeMenu() W.menu = nil; end

function W.drawMenu()
    local m = W.menu;
    if not m then return; end
    local s = S();
    local rowH, pad = 28 * s, 8 * s;
    local w = 160 * s;
    for _, it in ipairs(m.items) do w = math.max(w, W.measure(it[1], 14) + 40 * s); end
    if m.title then w = math.max(w, W.measure(m.title, 13, true) + 30 * s); end
    local titleH = m.title and 26 * s or 0;
    local h = pad * 2 + titleH + rowH * #m.items;
    local io = imgui.GetIO();
    local x, y = math.min(m.x, io.DisplaySize.x - w - 4), math.min(m.y, io.DisplaySize.y - h - 4);
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ w, h }, ImGuiCond_Always);
    imgui.SetNextWindowFocus();
    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoScrollbar,
        ImGuiWindowFlags_NoResize, ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);
    if imgui.Begin('###xifui_menu', { true }, flags) then
        local dl = imgui.GetWindowDrawList();
        theme.panel(dl, x, y, x + w, y + h);
        local cy = y + pad;
        if m.title then
            W.text(dl, x + 14 * s, cy + 2 * s, m.title, theme.C.gold, 13, true);
            theme.rule(dl, x + 10 * s, x + w - 10 * s, cy + titleH - 6 * s);
            cy = cy + titleH;
        end
        for i, it in ipairs(m.items) do
            imgui.SetCursorScreenPos({ x + 4 * s, cy });
            imgui.InvisibleButton('##mi' .. i, { w - 8 * s, rowH });
            local hover = imgui.IsItemHovered() and not it[3];
            if hover and not theme.piece(dl, theme.P.rowHover, x + 4 * s, cy, x + w - 4 * s, cy + rowH) then
                dl:AddRectFilled({ x + 4 * s, cy }, { x + w - 4 * s, cy + rowH }, theme.u32(theme.C.select), 4 * s);
            end
            W.text(dl, x + 18 * s, cy + 5 * s, it[1], it[3] and theme.C.dim or (hover and theme.C.title or theme.C.text), 14);
            if imgui.IsItemClicked(0) and not it[3] then
                W.menu = nil;
                local ok, err = pcall(it[2]);
                if not ok then print('[xifui] ' .. tostring(err)); end
            end
            cy = cy + rowH;
        end
        -- a click anywhere else closes it
        if not m.fresh and (imgui.IsMouseClicked(0) or imgui.IsMouseClicked(1)) and not imgui.IsWindowHovered() then
            W.menu = nil;
        end
        m.fresh = false;
    end
    imgui.End();
end

-- ---------------------------------------------------------------- drag and drop

W.drag = nil;       -- what is being dragged: { kind, id, name, ... , from = { bar, slot } }
W.dropped = nil;    -- what was let go of this frame (a slot under the cursor takes it)

---Call after drawing something that can be dragged (an item just drawn): starts a drag of `what`.
function W.dragSource(what)
    if W.drag == nil and imgui.IsItemActive() and imgui.IsMouseDragging(0, 6 * S()) then
        W.drag = what;
    end
end

---True when the dragged thing was let go over this box this frame; returns it.
function W.dropTarget(box)
    local d = W.dropped;
    if not d then return nil; end
    local mx, my = imgui.GetMousePos();
    if mx >= box[1] and mx <= box[3] and my >= box[2] and my <= box[4] then
        W.dropped = nil;
        d.taken = true;
        return d;
    end
    return nil;
end

---Start of a frame: a drag whose button is up is dropped now.
function W.beginFrame()
    if W.lastDropped and not W.lastDropped.taken and W.lastDropped.onMiss then
        pcall(W.lastDropped.onMiss);
    end
    W.lastDropped = nil;
    W.dropped = nil;
    if W.drag and not imgui.IsMouseDown(0) then
        W.dropped, W.drag = W.drag, nil;
        W.lastDropped = W.dropped;
    end
end

---End of a frame: the dragged thing follows the cursor.
function W.endFrame()
    W.drawMenu();
    local d = W.drag;
    if d then
        local s = S();
        local mx, my = imgui.GetMousePos();
        local x, y = mx - 20 * s, my - 20 * s;
        local dl = imgui.GetForegroundDrawList();
        if d.icon then
            theme.slot(dl, x, y, x + 40 * s, y + 40 * s, d.icon, false);
        else
            W.actionGlyph(dl, x, y, x + 40 * s, y + 40 * s, d);
        end
    end
    W.drawTip();
end

return W;
