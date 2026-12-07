--[[
* xifui - the area map (M) in FFXIV's manner: the zone's map in its own window, north up, with you, your
* party and alliance wherever they are in the zone, and markers you place (shown on the minimap too). Any
* other area's maps can be looked at too, from the game's own Map menu groups.
*
* Drag: move the map.  Wheel or the rail: zoom.  Right-click: place or remove markers.  As XIV's: its frame,
* a strip on top (a smaller / bigger map, close), buttons down the left (all areas, back to you, who to show,
* kept on you, the zoom rail), the region / area / map at the top left (click for others), and X / Y under
* it. Opening it again always starts on you.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local maps  = require('lib.maps');
local mini  = require('modules.ui.windows.minimap');

local M = {};

-- What is being looked at. follow: your own map, kept on you.
local V = { follow = true, zoom = 1.6, search = { '' }, browse = false, open = {} };
M.V = V;

M.ZOOM_MIN, M.ZOOM_MAX = 0.8, 10;
M.NATIONS = { [1] = "San d'Oria", [2] = 'Bastok', [3] = 'Windurst', [4] = 'Jeuno' };
M.ELSEWHERE = 'Elsewhere';

M.KINDS = { party = true, alliance = true };   -- who is shown here (of the minimap's kinds)

local function zoneName(id)
    local ok, n = pcall(mini.zoneName, id);
    if ok and n and n ~= '' then return n; end
    return nil;
end

---The areas with maps, in the game's Map menu groups: { { id, name, zones = { { id, name } } } }.
function M.groups()
    if M.list then return M.list; end
    local byGroup, order = {}, {};
    for _, r in ipairs(maps.rows()) do
        if r.zone < 1000 then
            local g = byGroup[r.group];
            if not g then
                g = { id = r.group, zones = {}, seen = {} };
                byGroup[r.group] = g;
                order[#order + 1] = g;
            end
            if not g.seen[r.zone] then
                g.seen[r.zone] = true;
                local n = zoneName(r.zone);
                if n then g.zones[#g.zones + 1] = { id = r.zone, name = n }; end
            end
        end
    end
    -- the Map menu's order, with the areas it doesn't list (group 0: ships and such) last
    table.sort(order, function (a, b)
        if (a.id == 0) ~= (b.id == 0) then return b.id == 0; end
        return a.id < b.id;
    end);
    local list = {};
    for _, g in ipairs(order) do
        if #g.zones > 0 then
            g.name = g.id == 0 and M.ELSEWHERE or (M.NATIONS[g.id] or g.zones[1].name);
            g.seen = nil;
            list[#list + 1] = g;
        end
    end
    if #list > 0 then M.list = list; end   -- kept once the names could be read
    return list;
end

---A zone's maps (floors), by map number.
function M.floors(zone)
    local out = {};
    for _, r in ipairs(maps.rows()) do if r.zone == zone then out[#out + 1] = r; end end
    table.sort(out, function (a, b) return a.map < b.map; end);
    return out;
end

---Look at another area (its first map, or the one you're on there).
function M.show(zone, map)
    local me = mini.here();
    local mine = me and me.zone == zone;
    if map == nil then
        local floors = M.floors(zone);
        map = mine and mini.L.map or (floors[1] and floors[1].map or 0);
    end
    V.zone, V.map, V.cx, V.cy = zone, map, nil, nil;
    V.follow = mine and (mini.L.map or 0) == map;
    V.zoom = V.follow and 1.6 or 1;
end

---Back to your own map, on you.
function M.home()
    V.follow, V.cx, V.cy, V.zoom, V.railDrag = true, nil, nil, 1.6, false;
end

-- ---------------------------------------------------------------- the right-click menu

local function menuItems(row, at, near)
    local m = mini.settings();
    local items = {};
    local function changed() if mini.saved then mini.saved(); end end
    if row and at then
        items[#items + 1] = { 'Place a marker here', function ()
            local x, y = maps.toWorld(row, at[1], at[2]);
            m.markers[#m.markers + 1] = { zone = row.zone, map = row.map, x = x, y = y };
            changed();
        end };
    end
    if near then
        items[#items + 1] = { 'Remove this marker', function ()
            for i, f in ipairs(m.markers) do if f == near then table.remove(m.markers, i); break; end end
            changed();
        end };
    end
    if #mini.markersOn(row) > 0 then
        items[#items + 1] = { 'Remove all markers on this map', function ()
            local keep = {};
            for _, f in ipairs(m.markers) do
                if not (row and f.zone == row.zone and f.map == row.map) then keep[#keep + 1] = f; end
            end
            m.markers = keep;
            changed();
        end };
    end
    for _, k in ipairs(mini.KINDS) do
        if M.KINDS[k.key] then
            items[#items + 1] = { (m.show[k.key] and '[x] ' or '[  ] ') .. k.label, function ()
                m.show[k.key] = not m.show[k.key];
                changed();
                W.openMenu('Map', menuItems(row, at, near));
                if M.menuAt then W.menu.x, W.menu.y = M.menuAt[1], M.menuAt[2]; end
            end };
        end
    end
    return items;
end
M.menuItems = menuItems;

-- ---------------------------------------------------------------- drawing

local function drawBrowser(x0, y0, bw, bh, s, me)
    local dl = imgui.GetWindowDrawList();
    theme.panel(dl, x0, y0, x0 + bw, y0 + bh);
    imgui.SetCursorScreenPos({ x0 + 6 * s, y0 + 6 * s });
    imgui.PushItemWidth(bw - 12 * s);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.InputTextWithHint('##mapsearch', 'Search areas', V.search, 64);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    local query = (V.search[1] or ''):lower();
    local ly = y0 + 40 * s;
    imgui.SetCursorScreenPos({ x0 + 4 * s, ly });
    if imgui.BeginChild('##mapzones', { bw - 8 * s, math.max(20 * s, bh - (ly - y0) - 4 * s) }, ImGuiChildFlags_None,
            ImGuiWindowFlags_NoBackground) then
        local cdl = imgui.GetWindowDrawList();
        local w = bw - 20 * s;
        for _, g in ipairs(M.groups()) do
            local shown = {};
            for _, z in ipairs(g.zones) do
                if query == '' or z.name:lower():find(query, 1, true) then shown[#shown + 1] = z; end
            end
            if #shown > 0 then
                local open = query ~= '' or V.open[g.id];
                local hx, hy, hh = W.hit('##grp' .. g.id, w, 26 * s);
                W.text(cdl, hx + 4 * s, hy + 4 * s, (open and '- ' or '+ ') .. g.name, hh and theme.C.accent or theme.C.gold, 14, true);
                theme.rule(cdl, hx, hx + w, hy + 24 * s);
                if imgui.IsItemClicked(0) and query == '' then V.open[g.id] = not V.open[g.id]; end
                if open then
                    for _, z in ipairs(shown) do
                        local zx, zy, zh = W.hit('##zone' .. g.id .. '_' .. z.id, w, 24 * s);
                        local on = z.id == V.zone;
                        if on or zh then
                            cdl:AddRectFilled({ zx, zy }, { zx + w, zy + 24 * s }, theme.u32(on and theme.C.select or theme.C.hover), 4 * s);
                        end
                        local here = me and me.zone == z.id;
                        W.text(cdl, zx + 16 * s, zy + 4 * s, z.name .. (here and '  (you)' or ''),
                            on and theme.C.title or (zh and theme.C.text or theme.C.dim), 13);
                        if imgui.IsItemClicked(0) then M.show(z.id); end
                    end
                end
            end
        end
    end
    imgui.EndChild();
end

-- FFXIV's area map pieces (imported): its frame, the buttons down its left, the zoom rail
local AM = { 'AreaMap', 6 };
M.PART = { locate = 1, areas = 3, show = 5, rail = 12, knob = 9, frame = 13, size = 15, unlocked = 19, locked = 20 };
local NAVI = { 'NaviMap', 3 };
local PLUS, MINUS = 15, 14;   -- NaviMap's zoom buttons
local CONE_APEX, CONE_DIR = { 18, 78 }, -math.pi / 4;
M.BUTTON = 30;       -- the buttons down the left (1080p)
-- XIV's map frame (AreaMap's one 144 px piece): its corners as drawn, where its gold edge and title strip are
M.FRAME_EDGES = { 24, 34, 24, 24 };
M.COORD_H = 26;      -- the X / Y line under the frame
M.SMALL = { 520, 560 };   -- the small map (the strip's left button)

---A square XIV button with an icon (an imported piece), or a drawn one. Its input is taken now (before the
---map's, which would take the clicks); it's drawn by draw(). Returns { clicked, draw }.
local function iconButton(id, part, x, y, size, tip, label)
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hov, down = W.hit(id, size, size);
    local clicked = imgui.IsItemClicked(0);
    if hov then W.tip({ { tip, theme.C.title, 13 } }); end
    local function draw(dl)
        local col = down and theme.u32({ 0.7, 0.7, 0.7 }) or (hov and 0xFFFFFFFF or theme.u32({ 0.86, 0.86, 0.86 }));
        if not theme.piece(dl, AM, x, y, x + size, y + size, col, part) then
            theme.button(dl, x, y, x + size, y + size, down and 'down' or (hov and 'hover' or nil));
            W.textCentre(dl, x + size / 2, y + size / 2 - 8 * theme.s, label, theme.C.text, 13, true);
        end
    end
    return clicked, draw;
end
M.iconButton = iconButton;

---The small map or the big one (XIV's strip button).
function M.toggleSize()
    local wm = require('modules.ui.wm');
    local st = wm.state(M.def.id);
    local w = tonumber(rawget(st, 'w')) or M.def.w;
    if w > M.SMALL[1] + 20 then
        V.big = { w, tonumber(rawget(st, 'h')) or M.def.h };
        st.w, st.h = M.SMALL[1], M.SMALL[2];
    else
        local b = V.big or { M.def.w, M.def.h };
        st.w, st.h = b[1], b[2];
    end
    if wm.saved then wm.saved(); end
end

-- the window's own look (wm's def.chrome): XIV's map frame, a title strip with no title, X / Y under it
M.chrome = {
    noTitle = true,
    title = 28,
    inset = { 10, 27, 11, 13 + M.COORD_H },
    edge = { 7, 9 + M.COORD_H },
    close = { 6, 3 },
    frame = function (dl, x0, y0, x1, y1, focused, s)
        return theme.nineOf(dl, AM, M.PART.frame, x0, y0, x1, y1 - M.COORD_H * s, M.FRAME_EDGES, s);
    end,
    left = function (x, y, s)
        local b = 20 * s;
        local clicked, draw = iconButton('##am_size', M.PART.size, x + 12 * s, y + 7 * s, b,
            'A smaller or bigger map', '[]');
        draw(imgui.GetWindowDrawList());
        if clicked then M.toggleSize(); end
        return 12 * s + b + 4 * s;
    end,
    after = function (dl, x, y, ww, wh, s)
        if V.coordText then
            local ty = y + wh - M.COORD_H * s + 2 * s;
            W.textCentre(dl, x + ww / 2, ty, V.coordText, V.coordCursor and theme.C.accent or theme.C.title, 16, true);
        end
    end,
};

---Zoom as a place on the rail (0 out .. 1 in) and back.
local function zoomAt(z) return math.log(z / M.ZOOM_MIN) / math.log(M.ZOOM_MAX / M.ZOOM_MIN); end
local function zoomOf(f) return M.ZOOM_MIN * (M.ZOOM_MAX / M.ZOOM_MIN) ^ math.max(0, math.min(1, f)); end
M.zoomAt, M.zoomOf = zoomAt, zoomOf;

---The area's group (its region in the Map menu), and where in it.
local function groupOf(zone)
    for _, g in ipairs(M.groups()) do
        for _, z in ipairs(g.zones) do if z.id == zone then return g; end end
    end
    return nil;
end

---XIV's play button before a breadcrumb line.
local function playMark(dl, cx, cy, r, s, hot)
    dl:AddCircleFilled({ cx, cy }, r, theme.u32({ 0.12, 0.12, 0.12 }, 0.9), 18);
    dl:AddCircle({ cx, cy }, r, theme.u32(hot and { 1, 1, 1 } or { 0.75, 0.75, 0.75 }, 0.9), 18, 1.2 * s);
    local t = r * 0.45;
    dl:AddTriangleFilled({ cx - t * 0.7, cy - t }, { cx - t * 0.7, cy + t }, { cx + t, cy },
        theme.u32(hot and { 1, 1, 1 } or { 0.85, 0.85, 0.85 }));
end

function M.draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local m = mini.settings();
    local me = mini.here();
    local t = os.clock();
    local myRow = me and mini.currentRow(me, t) or nil;
    V.coordText = nil;
    if V.follow or not V.zone then
        if myRow then V.zone, V.map = myRow.zone, myRow.map;
        elseif me then V.zone, V.map = me.zone, 0; end
    end
    if not V.zone then
        W.textCentre(dl, win.x + win.w / 2, win.y + win.h / 2, 'No map', theme.C.dim, 14);
        return;
    end
    local x0, y0, x1, y1 = win.x, win.y, win.x + win.w, win.y + win.h;
    local floors = M.floors(V.zone);

    -- the list of areas on the left, when open (the up button)
    local ax0 = x0;
    if V.browse then
        local bw = math.min(260 * s, win.w * 0.45);
        drawBrowser(x0 + 4 * s, y0 + 4 * s, bw, y1 - y0 - 8 * s, s, me);
        ax0 = x0 + bw + 10 * s;
    end
    local ax1, ay0, ay1 = x1, y0, y1;
    local aw, ah = ax1 - ax0, ay1 - ay0;
    if aw < 40 * s or ah < 40 * s then return; end
    local acx, acy = ax0 + aw / 2, ay0 + ah / 2;

    local row = maps.row(V.zone, V.map);
    local fit = math.min(aw, ah) / maps.MAP_SIZE;
    local k = fit * V.zoom;   -- screen pixels a map pixel
    local onMine = row and myRow and myRow.zone == row.zone and myRow.map == row.map;
    local meX, meY;
    if onMine then meX, meY = maps.toMap(row, me.x, me.y); end
    if V.follow and meX then V.cx, V.cy = meX, meY; end
    if not V.cx then V.cx, V.cy = maps.MAP_SIZE / 2, maps.MAP_SIZE / 2; end
    -- keep the map in the window (or in the middle, when it's smaller)
    local function clamp(c, span)
        local half = span / 2 / k;
        if half * 2 >= maps.MAP_SIZE then return maps.MAP_SIZE / 2; end
        return math.max(half, math.min(maps.MAP_SIZE - half, c));
    end
    local cx, cy = clamp(V.cx, aw), clamp(V.cy, ah);
    local function toScreen(mx, my) return acx + (mx - cx) * k, acy + (my - cy) * k; end
    local function toMapAt(sx, sy) return cx + (sx - acx) / k, cy + (sy - acy) / k; end
    local function setZoom(z)
        z = math.max(M.ZOOM_MIN, math.min(M.ZOOM_MAX, z));
        if not V.follow then V.cx, V.cy = cx, cy; end   -- the middle stays put
        V.zoom = z;
    end
    local mx, my = imgui.GetMousePos();

    -- XIV's buttons down the left, then + / the rail / -: their input first (the map's button would take it)
    local bs, gap = M.BUTTON * s, 3 * s;
    local bx, by = ax0 + 8 * s, ay0 + 8 * s;
    local draws = {};
    local function button(id, part, tip, label)
        local clicked, draw = iconButton(id, part, bx, by, bs, tip, label);
        draws[#draws + 1] = draw;
        by = by + bs + gap;
        return clicked;
    end
    if button('##am_areas', M.PART.areas, V.browse and 'Close the list of areas' or 'All areas', '^') then
        V.browse = not V.browse;
    end
    if button('##am_home', M.PART.locate, 'Your location', 'o') then M.home(); end
    local showAt = { bx + bs + 4 * s, by };
    if button('##am_show', M.PART.show, 'Who to show, markers', 'i') then
        M.menuAt = showAt;
        W.openMenu('Map', menuItems(row, nil, nil));
        W.menu.x, W.menu.y = showAt[1], showAt[2];
    end
    if button('##am_lock', V.follow and M.PART.locked or M.PART.unlocked,
            V.follow and 'Kept on you (drag the map to stop)' or 'Keep the map on you', V.follow and 'L' or 'U') then
        if V.follow then V.follow = false; V.cx, V.cy = cx, cy; else M.home(); end
    end
    -- the zoom rail: + above, - below, the knob between
    local rcx = bx + bs / 2;
    local plusY = by + 6 * s;
    local ry0 = plusY + bs + 4 * s;
    local ry1 = math.min(ry0 + 150 * s, ay1 - bs - 20 * s);
    local railOK = ry1 - ry0 > 40 * s;
    if railOK then
        imgui.SetCursorScreenPos({ bx, plusY });
        local _, _, plusHov = W.hit('##am_plus', bs, bs);
        if imgui.IsItemClicked(0) then setZoom(V.zoom * 1.25); end
        if plusHov then W.tip({ { 'Zoom in', theme.C.title, 13 } }); end
        imgui.SetCursorScreenPos({ bx, ry0 - 2 * s });
        W.hit('##am_rail', bs, ry1 - ry0 + 4 * s);
        local railHov = imgui.IsItemHovered();
        if imgui.IsItemActive() then setZoom(zoomOf((ry1 - my) / (ry1 - ry0))); end
        if railHov then W.tip({ { ('Zoom %.1fx'):format(V.zoom), theme.C.title, 13 } }); end
        imgui.SetCursorScreenPos({ bx, ry1 + 4 * s });
        local _, _, minusHov = W.hit('##am_minus', bs, bs);
        if imgui.IsItemClicked(0) then setZoom(V.zoom / 1.25); end
        if minusHov then W.tip({ { 'Zoom out', theme.C.title, 13 } }); end
    end
    k = fit * V.zoom;
    cx, cy = clamp(V.follow and meX or V.cx, aw), clamp(V.follow and meY or V.cy, ah);

    -- the breadcrumb at the top left (XIV's): the region, the area, the area's map
    local g = groupOf(V.zone);
    local lx, ly = bx + bs + 14 * s, ay0 + 10 * s;
    local lines = {};
    local function crumb(id, text, size, play, onClick)
        local tw = W.measure(text, size) + (play and 26 * s or 14 * s);
        imgui.SetCursorScreenPos({ lx, ly });
        local _, _, hov = W.hit(id, tw, size * 1.5 * s);
        if imgui.IsItemClicked(0) then onClick(lx, ly + size * 1.5 * s); end
        lines[#lines + 1] = { text = text, x = lx, y = ly, size = size, play = play, hov = hov };
        ly = ly + (size + 12) * s;
    end
    crumb('##am_region', g and g.name or (zoneName(V.zone) or '?'), 20, true, function (mx2, my2)
        local items = {};
        for _, gg in ipairs(M.groups()) do
            items[#items + 1] = { gg.name, function () V.browse = true; V.open[gg.id] = true; end };
        end
        W.openMenu('Regions', items);
        W.menu.x, W.menu.y = mx2, my2;
    end);
    crumb('##am_zone', zoneName(V.zone) or ('Area ' .. V.zone), 20, true, function (mx2, my2)
        if not g or #g.zones > 18 then
            V.browse = true;
            if g then V.open[g.id] = true; end
            return;
        end
        local items = {};
        for _, z in ipairs(g.zones) do items[#items + 1] = { z.name, function () M.show(z.id); end }; end
        W.openMenu(g.name, items);
        W.menu.x, W.menu.y = mx2, my2;
    end);
    if #floors > 1 then
        local cur = 1;
        for i, r in ipairs(floors) do if r.map == V.map then cur = i; end end
        crumb('##am_floor', ('> Map %d of %d'):format(cur, #floors), 15, false, function (mx2, my2)
            local items = {};
            for i, r in ipairs(floors) do
                local mine = myRow and myRow.zone == V.zone and myRow.map == r.map;
                items[#items + 1] = { ('Map %d%s'):format(i, mine and '  (you)' or ''), function ()
                    V.map, V.cx, V.cy = r.map, nil, nil;
                    V.follow = mine and true or false;
                end };
            end
            W.openMenu('Maps', items);
            W.menu.x, W.menu.y = mx2, my2;
        end);
    end
    local bandH = ly - ay0 + 26 * s;

    -- input: the rest of the map is one button (drag moves, wheel zooms, right-click opens the menu)
    imgui.SetCursorScreenPos({ ax0, ay0 });
    imgui.InvisibleButton('##xifui_areamap', { aw, ah });
    local hover = imgui.IsItemHovered();
    if hover then
        local wheel = imgui.GetIO().MouseWheel or 0;
        if wheel ~= 0 then
            local z = math.max(M.ZOOM_MIN, math.min(M.ZOOM_MAX, V.zoom * (wheel > 0 and 1.2 or 1 / 1.2)));
            if not V.follow then
                -- the point under the mouse stays put
                local px, py = toMapAt(mx, my);
                local nk = fit * z;
                V.cx, V.cy = px - (mx - acx) / nk, py - (my - acy) / nk;
            end
            V.zoom = z;
        end
        if imgui.IsItemClicked(1) then
            M.menuAt = { mx, my };
            local near, best = nil, (12 * s) ^ 2;
            for _, f in ipairs(mini.markersOn(row)) do
                local fx, fy = toScreen(maps.toMap(row, f.x, f.y));
                local dd = (fx - mx) ^ 2 + (fy - (my + 4 * s)) ^ 2;
                if dd < best then near, best = f, dd; end
            end
            W.openMenu('Map', menuItems(row, row and { toMapAt(mx, my) } or nil, near));
        end
    end
    if imgui.IsItemActive() and imgui.IsMouseDragging(0, 2) and V.last then
        V.cx, V.cy = cx - (mx - V.last[1]) / k, cy - (my - V.last[2]) / k;
        V.follow = false;
    elseif not V.follow then
        V.cx, V.cy = cx, cy;
    end
    V.last = { mx, my };

    -- the map
    dl:AddRectFilled({ ax0, ay0 }, { ax1, ay1 }, theme.u32(theme.C.bgDark, 0.95));
    local tex = row and maps.picture(maps.fileId(row));
    if tex then
        local sx0, sy0 = toScreen(0, 0);
        local sx1, sy1 = toScreen(maps.MAP_SIZE, maps.MAP_SIZE);
        local ix0, iy0, ix1, iy1 = math.max(ax0, sx0), math.max(ay0, sy0), math.min(ax1, sx1), math.min(ay1, sy1);
        if ix0 < ix1 and iy0 < iy1 then
            local u0, v0 = (ix0 - sx0) / (sx1 - sx0), (iy0 - sy0) / (sy1 - sy0);
            local u1, v1 = (ix1 - sx0) / (sx1 - sx0), (iy1 - sy0) / (sy1 - sy0);
            dl:AddImage(tex.ptr, { ix0, iy0 }, { ix1, iy1 }, { u0, v0 }, { u1, v1 }, 0xFFFFFFFF);
        end
    else
        W.textCentre(dl, acx, acy - 8 * s, 'No map for this area', theme.C.dim, 15);
    end
    local function inside(x, y, pad2) return x >= ax0 + pad2 and x <= ax1 - pad2 and y >= ay0 + pad2 and y <= ay1 - pad2; end

    -- markers: XIV's gold pins
    for _, f in ipairs(mini.markersOn(row)) do
        local fx, fy = toScreen(maps.toMap(row, f.x, f.y));
        if inside(fx, fy, 0) then mini.flagGlyph(dl, fx, fy, s, true); end
    end

    -- your party and alliance, wherever they are in the zone, and you (only on the map you're on)
    local near;
    if onMine then
        if not V.partyAt or t - V.partyAt > 0.2 then
            V.partyAt = t;
            local ok, list = pcall(mini.party);
            V.party = ok and list or {};
        end
        for _, d in ipairs(V.party) do
            local dx, dy = toScreen(maps.toMap(row, d.x, d.y));
            if M.KINDS[d.kind] and m.show[d.kind] and inside(dx, dy, 3 * s) then
                local rad = 5.5 * s;
                dl:AddCircleFilled({ dx, dy }, rad + 1.8 * s, theme.u32({ 1, 1, 1 }, 0.9), 14);
                dl:AddCircleFilled({ dx, dy }, rad, theme.u32(mini.byKey[d.kind].col), 14);
                if hover then
                    local dd = (dx - mx) ^ 2 + (dy - my) ^ 2;
                    if dd < (10 * s) ^ 2 and (not near or dd < near.dd) then near = { d = d, dd = dd }; end
                end
            end
        end
        -- you: the camera's cone and your arrow (north is up here)
        local px, py = toScreen(meX, meY);
        if inside(px, py, 0) then
            local view = mini.cameraView();
            if view then
                local look = -view;
                if not theme.pieceAt(dl, NAVI, 17, px, py, CONE_APEX[1], CONE_APEX[2], 70 * s / 78, look - CONE_DIR,
                        theme.u32({ 1, 1, 1 }, 0.8)) then
                    local wedge, len = 0.55, 60 * s;
                    dl:AddTriangleFilled({ px, py }, { px + math.cos(look - wedge) * len, py + math.sin(look - wedge) * len },
                        { px + math.cos(look + wedge) * len, py + math.sin(look + wedge) * len }, theme.u32({ 1, 1, 1 }, 0.12));
                end
            end
            mini.arrow(dl, px, py, me.heading, 14 * s, mini.ME, s);
        end
    end

    -- the frame's inner shade over the map's edges (the frame itself is under the map)
    local ww = win.win;
    if win.own and ww then
        theme.nineOf(dl, AM, M.PART.frame, ww.x, ww.y, ww.x + ww.w, ww.y + ww.h - M.COORD_H * s, M.FRAME_EDGES, s,
            nil, { ax0, ay0, ax1, ay1 });
    end

    -- the breadcrumb's dark band, and its lines
    dl:AddRectFilledMultiColor({ ax0, ay0 }, { ax1, ay0 + bandH }, theme.u32({ 0, 0, 0 }, 0.65), theme.u32({ 0, 0, 0 }, 0.65),
        theme.u32({ 0, 0, 0 }, 0), theme.u32({ 0, 0, 0 }, 0));
    for _, l in ipairs(lines) do
        local tx = l.x;
        if l.play then
            playMark(dl, tx + 9 * s, l.y + l.size * 0.62 * s, 9 * s, s, l.hov);
            tx = tx + 24 * s;
        else
            tx = tx + 16 * s;
        end
        W.text(dl, tx, l.y, l.text, l.hov and theme.C.accent or (l.play and theme.C.title or theme.C.text), l.size, false, true);
    end

    -- the buttons down the left, and the zoom rail
    for _, d in ipairs(draws) do d(dl); end
    if railOK then
        local function round(x, y, part, label)
            if not theme.piece(dl, NAVI, x - bs / 2, y - bs / 2, x + bs / 2, y + bs / 2, nil, part) then
                dl:AddCircleFilled({ x, y }, bs / 2, theme.u32(theme.C.bgDark, 0.9), 16);
                dl:AddCircle({ x, y }, bs / 2, theme.u32(theme.C.gold), 16, 1.5 * s);
                W.textCentre(dl, x, y - 8 * s, label, theme.C.accent, 14, true);
            end
        end
        if not theme.piece(dl, AM, rcx - 4 * s, ry0, rcx + 4 * s, ry1, nil, M.PART.rail) then
            dl:AddRectFilled({ rcx - 2 * s, ry0 }, { rcx + 2 * s, ry1 }, theme.u32(theme.C.gold, 0.8), 2 * s);
        end
        round(rcx, plusY + bs / 2, PLUS, '+');
        round(rcx, ry1 + 4 * s + bs / 2, MINUS, '-');
        local ky = ry1 - zoomAt(V.zoom) * (ry1 - ry0);
        local kh = 9 * s;
        if not theme.piece(dl, AM, rcx - kh, ky - kh, rcx + kh, ky + kh, nil, M.PART.knob) then
            dl:AddCircleFilled({ rcx, ky }, kh * 0.8, theme.u32(theme.C.accent), 16);
        end
    end

    -- X / Y under the frame (wm draws it: def.chrome.after): the mouse's over the map, else yours
    local function coords(mx2, my2)
        local gs = maps.grid(mx2, my2);
        if not gs then return nil; end
        local gx, gy = maps.coords(mx2, my2);
        return ('X: %.1f  Y: %.1f   (%s)'):format(gx, gy, gs);
    end
    V.coordCursor = false;
    if hover and row then
        local cmx, cmy = toMapAt(mx, my);
        V.coordText = coords(cmx, cmy);
        V.coordCursor = V.coordText ~= nil;
    end
    if not V.coordText and meX then V.coordText = coords(meX, meY); end
    if not win.own then   -- no XIV frame: on the map's bottom
        if V.coordText then
            W.textCentre(dl, acx, ay1 - 22 * s, V.coordText, V.coordCursor and theme.C.accent or theme.C.title, 14, true);
        end
    end

    if near then
        local kind = mini.byKey[near.d.kind];
        W.tip({ { near.d.name or '?', theme.C.title, 14 }, { kind and kind.label or '', theme.C.dim, 12 } });
    end
end

M.def = { id = 'areamap', title = 'Map', w = 760, h = 820, minW = 420, minH = 440, x = 0.30, y = 0.08,
    draw = M.draw,
    chrome = M.chrome,
    titleText = function () return V.zone and zoneName(V.zone) or nil; end,   -- the area's name
    onOpen = function () M.home(); end };   -- opened again: back on you, wherever it was left

return M;
