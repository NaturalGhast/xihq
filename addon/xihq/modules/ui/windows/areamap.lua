--[[
* XIHQ - the area map (M) in FFXIV's manner: the zone's map in its own window, north up, with you, your
* party and alliance wherever they are in the zone, and markers you place (shown on the minimap too). Any
* other area's maps can be looked at too. Home Points show as crystals (lib/homepoints; "Home Points" on the menu).
* Wide Scan's list and what is tracked show on your own map
* (modules/ui/widescan, as on the minimap).
*
* Drag: move the map.  Wheel or the rail: zoom.  Right-click: place or remove markers.  As XIV's: its frame,
* a strip on top (a smaller / bigger map, close), buttons down the left (back to you, zoom out, who to show,
* kept on you, the zoom rail), the region / area / map at the top left (click for a list of the others), and
* X / Y under it. Opening it again always starts on you.
*
* Zoom out: an area, then its region (its areas, over the continent's map), then its continent (the game's
* own continent map, the regions on it as dots: lib/worldmap). Where the game has no picture, a list.
--]]

local imgui    = require('imgui');
local theme    = require('modules.ui.theme');
local W        = require('modules.ui.widgets');
local maps     = require('lib.maps');
local regions  = require('lib.regions');
local worldmap = require('lib.worldmap');
local mini     = require('modules.ui.windows.minimap');

local M = {};

-- What is being looked at. follow: your own map, kept on you. level: nil (an area), 'region' or 'continent'.
local V = { follow = true, zoom = 1.6 };
M.V = V;

M.ZOOM_MIN, M.ZOOM_MAX = 0.8, 10;
M.OTHER = -1;                -- the region of areas in none
M.ELSEWHERE = 'Elsewhere';
M.OTHER_HEAD = 'Other';      -- the region list's heading for regions on no continent

M.KINDS = { party = true, alliance = true, scan = true };   -- who is shown here (of the minimap's kinds)

local function zoneName(id)
    local ok, n = pcall(mini.zoneName, id);
    if ok and n and n ~= '' then return n; end
    return nil;
end

---The areas with maps, by region: { { id, name, cont (continent key or nil), zones = { { id, name } } } }.
---Continent by continent (north to south), then regions on none, then areas in no region (Elsewhere).
function M.regions()
    if M.list then return M.list; end
    local byId, seen = {}, {};
    for _, r in ipairs(maps.rows()) do
        if r.zone < 1000 and not seen[r.zone] then
            local n = zoneName(r.zone);
            if n then
                seen[r.zone] = true;
                local id = regions.of(r.zone) or M.OTHER;
                local g = byId[id];
                if not g then
                    local c = worldmap.continentOf(id);
                    g = { id = id, name = id == M.OTHER and M.ELSEWHERE or (regions.NAMES[id] or ('Region ' .. id)),
                        cont = c and c.key, zones = {} };
                    byId[id] = g;
                end
                g.zones[#g.zones + 1] = { id = r.zone, name = n };
            end
        end
    end
    local list, used = {}, {};
    for _, c in ipairs(worldmap.CONTINENTS) do
        for _, id in ipairs(worldmap.regionsOf(c)) do
            if byId[id] and not used[id] then list[#list + 1] = byId[id]; used[id] = true; end
        end
    end
    local rest = {};
    for id, g in pairs(byId) do if not used[id] and id ~= M.OTHER then rest[#rest + 1] = g; end end
    table.sort(rest, function (a, b) return a.id < b.id; end);
    for _, g in ipairs(rest) do list[#list + 1] = g; end
    if byId[M.OTHER] then list[#list + 1] = byId[M.OTHER]; end
    if #list > 0 then M.list = list; end   -- kept once the names could be read
    return list;
end

local function regionById(id)
    for _, g in ipairs(M.regions()) do if g.id == id then return g; end end
    return nil;
end
M.regionById = regionById;

---The region an area is in (Elsewhere when none).
local function regionOfZone(zone)
    if not zone then return nil; end
    return regionById(regions.of(zone) or M.OTHER);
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
    V.zone, V.map, V.cx, V.cy, V.level = zone, map, nil, nil, nil;
    V.follow = mine and (mini.L.map or 0) == map;
    V.zoom = V.follow and 1.6 or 1;
end

---Back to your own map, on you.
function M.home()
    V.follow, V.cx, V.cy, V.zoom, V.railDrag, V.level = true, nil, nil, 1.6, false, nil;
end

---A region's areas (the level above an area).
function M.openRegion(id) V.level, V.region, V.scroll = 'region', id, 0; end

---A continent's map (the top).
function M.openContinent(key) V.level, V.cont, V.scroll = 'continent', key, 0; end

---Whether there is a level above this one.
function M.canZoomOut()
    if V.level == 'continent' then return false; end
    if V.level == 'region' then return worldmap.continentOf(V.region) ~= nil; end
    return V.zone ~= nil;
end

---Up a level: an area to its region, a region to its continent.
function M.zoomOut()
    if not M.canZoomOut() then return; end
    if V.level == 'region' then M.openContinent(worldmap.continentOf(V.region).key);
    else M.openRegion(regions.of(V.zone) or M.OTHER); end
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
    items[#items + 1] = { (m.show.homepoints ~= false and '[x] ' or '[  ] ') .. 'Home Points', function ()
        m.show.homepoints = m.show.homepoints == false;
        changed();
        W.openMenu('Map', menuItems(row, at, near));
        if M.menuAt then W.menu.x, W.menu.y = M.menuAt[1], M.menuAt[2]; end
    end };
    items[#items + 1] = { 'Open Wide Scan', function () require('modules.ui.windows.widescan').open(); end };
    return items;
end
M.menuItems = menuItems;

-- ---------------------------------------------------------------- drawing

-- The region, area and map lists: XIHQ's dropdown list under their line of the breadcrumb, a few rows tall,
-- scrolled.
M.LIST_ROWS = 14;

---The regions, as list items, under their continents' names.
function M.regionItems()
    local items, head = {}, nil;
    for _, g in ipairs(M.regions()) do
        local c = g.cont and worldmap.continent(g.cont);
        local h = c and c.name or M.OTHER_HEAD;
        if h ~= head then items[#items + 1] = { head = h }; head = h; end
        items[#items + 1] = { key = g.id, label = g.name };
    end
    return items;
end

---The continents, as list items; yours marked.
function M.continentItems(me)
    local mine = me and worldmap.continentOf(regions.of(me.zone));
    local items = {};
    for _, c in ipairs(worldmap.CONTINENTS) do
        items[#items + 1] = { key = c.key, label = c.name, note = (mine and mine.key == c.key) and '(you)' or nil };
    end
    return items;
end

---A region's areas, as list items (its name on top when asked); yours marked.
function M.areaItems(g, me, head)
    local items = {};
    if head then items[1] = { head = g.name }; end
    for _, z in ipairs(g.zones) do
        items[#items + 1] = { key = z.id, label = z.name, note = (me and me.zone == z.id) and '(you)' or nil };
    end
    return items;
end

---Opens a list under a breadcrumb line (box: x, y, w, h), as wide as its longest item.
local function openList(id, box, items, current, pick)
    local s = theme.s or 1;
    local w = box.w;
    for _, it in ipairs(items) do
        local tw = W.measure(it.head or it.label, 14) + 48 * s;
        if it.note then tw = tw + W.measure(it.note, 12) + 16 * s; end
        w = math.max(w, tw);
    end
    W.drop = { id = id, fresh = true, drawn = true, items = items, current = current, pick = pick, rows = M.LIST_ROWS,
        x = box.x, y = box.y, fh = box.h, w = math.min(w, 360 * s) };
end
M.openList = openList;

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
---map's, which would take the clicks); it's drawn by draw(). off: greyed, takes no clicks.
---Returns { clicked, draw }.
local function iconButton(id, part, x, y, size, tip, label, off)
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hov, down = W.hit(id, size, size);
    local clicked = not off and imgui.IsItemClicked(0);
    if hov then W.tip({ { tip, off and theme.C.dim or theme.C.title, 13 } }); end
    if off then hov, down = false, false; end
    local function draw(dl)
        local col = off and theme.u32({ 0.45, 0.45, 0.45 }, 0.7)
            or (down and theme.u32({ 0.7, 0.7, 0.7 }) or (hov and 0xFFFFFFFF or theme.u32({ 0.86, 0.86, 0.86 })));
        if not theme.piece(dl, AM, x, y, x + size, y + size, col, part) then
            theme.button(dl, x, y, x + size, y + size, down and 'down' or (hov and 'hover' or nil));
            W.textCentre(dl, x + size / 2, y + size / 2 - 8 * theme.s, label, off and theme.C.dim or theme.C.text, 13, true);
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

---XIV's play button before a breadcrumb line.
local function playMark(dl, cx, cy, r, s, hot)
    dl:AddCircleFilled({ cx, cy }, r, theme.u32({ 0.12, 0.12, 0.12 }, 0.9), 18);
    dl:AddCircle({ cx, cy }, r, theme.u32(hot and { 1, 1, 1 } or { 0.75, 0.75, 0.75 }, 0.9), 18, 1.2 * s);
    local t = r * 0.45;
    dl:AddTriangleFilled({ cx - t * 0.7, cy - t }, { cx - t * 0.7, cy + t }, { cx + t, cy },
        theme.u32(hot and { 1, 1, 1 } or { 0.85, 0.85, 0.85 }));
end

---The breadcrumb at the top left (XIV's): lines taken now (before the map's button), drawn later.
local function newCrumbs(s, lx, ly)
    local C = { lines = {}, boxes = {}, x = lx, y = ly, top = ly };
    ---A line: clicked, its list opens under it (onClick(box)), or closes.
    function C.add(id, text, size, play, onClick)
        local tw = W.measure(text, size) + (play and 26 * s or 14 * s);
        imgui.SetCursorScreenPos({ C.x, C.y });
        local _, _, hov = W.hit(id, tw, size * 1.5 * s);
        local box = { x = C.x, y = C.y, w = tw, h = size * 1.5 * s };
        C.boxes[id] = box;
        if imgui.IsItemClicked(0) then
            if W.drop and W.drop.id == id then W.closeDrop(); else onClick(box); end
        end
        local open = W.drop ~= nil and W.drop.id == id;
        C.lines[#C.lines + 1] = { text = text, x = C.x, y = C.y, size = size, play = play, hov = hov or open };
        C.y = C.y + (size + 12) * s;
    end
    ---An open list stays under its line (the window may move); gone with it.
    function C.keep()
        local d = W.drop;
        local b = d and C.boxes[d.id];
        if b then d.drawn, d.x, d.y, d.fh = true, b.x, b.y, b.h; end
    end
    ---The band's height under the map's top.
    function C.band(ay0) return C.y - ay0 + 26 * s; end
    ---Its dark band, and its lines.
    function C.draw(dl, ax0, ay0, ax1)
        local bh = C.band(ay0);
        dl:AddRectFilledMultiColor({ ax0, ay0 }, { ax1, ay0 + bh }, theme.u32({ 0, 0, 0 }, 0.65), theme.u32({ 0, 0, 0 }, 0.65),
            theme.u32({ 0, 0, 0 }, 0), theme.u32({ 0, 0, 0 }, 0));
        for _, l in ipairs(C.lines) do
            local tx = l.x;
            if l.play then
                playMark(dl, tx + 9 * s, l.y + l.size * 0.62 * s, 9 * s, s, l.hov);
                tx = tx + 24 * s;
            else
                tx = tx + 16 * s;
            end
            W.text(dl, tx, l.y, l.text, l.hov and theme.C.accent or (l.play and theme.C.title or theme.C.text), l.size, false, true);
        end
    end
    return C;
end

-- the zoomed-out maps' marks: XIV's light teal names with a dark edge, orange-red dots, your blue pin
M.TEAL = { 0.62, 0.93, 0.90 };
M.TEAL_HOT = { 0.90, 1.00, 0.98 };
M.EDGE = { 0.02, 0.09, 0.11, 0.9 };
M.DOT = { 0.93, 0.36, 0.22 };
M.PIN = { 0.30, 0.62, 1.00 };
M.NAME_SIZE = 14;

---Text with a dark edge all round.
local function edged(dl, x, y, text, col, size, s)
    local o = math.max(1, math.floor(s + 0.5));
    for _, d in ipairs({ { -o, 0 }, { o, 0 }, { 0, -o }, { 0, o }, { -o, -o }, { o, -o }, { -o, o }, { o, o } }) do
        W.text(dl, x + d[1], y + d[2], text, M.EDGE, size, true, false);
    end
    W.text(dl, x, y, text, col, size, true, false);
end
M.edged = edged;

---Your place on a zoomed-out map: a blue pin (or col), its point at x, y.
function M.pin(dl, x, y, s, col)
    local r = 6.5 * s;
    local cy = y - 14 * s;
    local white = theme.u32({ 1, 1, 1 }, 0.95);
    local fill = theme.u32(col or M.PIN);
    dl:AddCircleFilled({ x, cy }, r + 1.6 * s, white, 18);
    dl:AddTriangleFilled({ x - r * 0.95, cy + r * 0.45 }, { x + r * 0.95, cy + r * 0.45 }, { x, y + 1.2 * s }, white);
    dl:AddCircleFilled({ x, cy }, r, fill, 18);
    dl:AddTriangleFilled({ x - r * 0.8, cy + r * 0.55 }, { x + r * 0.8, cy + r * 0.55 }, { x, y - 1 * s }, fill);
    dl:AddCircleFilled({ x, cy }, r * 0.4, white, 12);
end

---Where a dot's name goes: its top left, and its size.
local function namePlace(x, y, side, tw, th, s)
    if side == 'left' then return x - 8 * s - tw, y - th / 2; end
    if side == 'above' then return x - tw / 2, y - 8 * s - th; end
    if side == 'below' then return x - tw / 2, y + 6 * s; end
    return x + 8 * s, y - th / 2;
end

---The regions on a continent's map: { id, x, y, name, nx, ny, nw, nh } on screen.
function M.dotsOn(c, ox, oy, k, s)
    local out = {};
    for _, id in ipairs(worldmap.regionsOf(c)) do
        local p = c.dots[id];
        if p then
            local name = worldmap.regionName(id) or '?';
            local x, y = ox + p[1] * k, oy + p[2] * k;
            local tw, th = W.measure(name, M.NAME_SIZE, true);
            th = (th and th > 0) and th or M.NAME_SIZE * s;
            local nx, ny = namePlace(x, y, p[3], tw, th, s);
            out[#out + 1] = { id = id, x = x, y = y, name = name, nx = nx, ny = ny, nw = tw, nh = th };
        end
    end
    return out;
end

---The zoomed-out levels: a region's areas or a continent's map, the continents at the top right.
local function drawOut(win, me)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local ax0, ay0, ax1, ay1 = win.x, win.y, win.x + win.w, win.y + win.h;
    local aw, ah = ax1 - ax0, ay1 - ay0;
    if aw < 40 * s or ah < 40 * s then return; end
    local mx, my = imgui.GetMousePos();
    local myRegion = me and (regions.of(me.zone) or M.OTHER) or nil;
    local myCont = me and worldmap.continentOf(regions.of(me.zone)) or nil;
    local cont, g;
    if V.level == 'continent' then
        cont = worldmap.continent(V.cont);
        if not cont then V.level = nil; return; end
    else
        g = regionById(V.region);
        cont = worldmap.continentOf(V.region);
    end

    -- the buttons down the left: back to you, zoom out (greyed at the top)
    local bs, gap = M.BUTTON * s, 3 * s;
    local bx, by = ax0 + 8 * s, ay0 + 8 * s;
    local homeClicked, homeDraw = iconButton('##am_home', M.PART.locate, bx, by, bs, 'Your location', 'o');
    local outClicked, outDraw = iconButton('##am_out', M.PART.areas, bx, by + bs + gap, bs, 'Zoom out', '^',
        not M.canZoomOut());

    -- the breadcrumb: the continent, the region
    local C = newCrumbs(s, bx + bs + 14 * s, ay0 + 10 * s);
    if cont then
        C.add('##am_cont', cont.name, 20, true, function (box)
            openList('##am_cont', box, M.continentItems(me), cont.key, M.openContinent);
        end);
    end
    if V.level == 'region' then
        C.add('##am_region', g and g.name or (worldmap.regionName(V.region) or M.ELSEWHERE), 20, true, function (box)
            openList('##am_region', box, M.regionItems(), V.region, M.openRegion);
        end);
    end
    C.keep();
    local bandH = C.band(ay0);

    -- the top-level maps at the top right (a gold dot on the one shown); on a continent, its regions with no dot
    local tex = cont and maps.picture(cont.file);
    local rows = {};
    for _, c in ipairs(worldmap.CONTINENTS) do
        rows[#rows + 1] = { label = c.name, on = cont and cont.key == c.key, pick = function () M.openContinent(c.key); end };
    end
    if V.level == 'continent' and tex then
        local first = true;
        for _, id in ipairs(cont.also) do
            local rg = regionById(id);
            if rg then
                rows[#rows + 1] = { label = rg.name, region = true, gap = first, mine = myRegion == id,
                    pick = function () M.openRegion(id); end };
                first = false;
            end
        end
    end
    local rowH, pad = 24 * s, 8 * s;
    local pw = 0;
    for _, r in ipairs(rows) do pw = math.max(pw, W.measure(r.label, 14) + (r.mine and 22 or 0) * s); end
    pw = pw + 34 * s;
    local ph = pad * 2;
    for _, r in ipairs(rows) do ph = ph + rowH + (r.gap and 8 * s or 0); end
    local px1, py0 = ax1 - 10 * s, ay0 + 10 * s;
    local px0, py1 = px1 - pw, py0 + ph;

    -- the rest is one button: hover and clicks on dots, names, tiles and the list are worked out here
    imgui.SetCursorScreenPos({ ax0, ay0 });
    imgui.InvisibleButton('##xihq_areamap', { math.max(1, aw), math.max(1, ah) });
    local hover = imgui.IsItemHovered();
    local click = hover and imgui.IsItemClicked(0);
    local wheel = hover and (imgui.GetIO().MouseWheel or 0) or 0;
    local inList = hover and mx >= px0 and mx <= px1 and my >= py0 and my <= py1;
    local free = hover and not inList;
    local picked;

    -- the continent's picture (dim behind a region's areas)
    dl:AddRectFilled({ ax0, ay0 }, { ax1, ay1 }, theme.u32(theme.C.bgDark, 0.95));
    local k = math.min(aw, ah) / worldmap.SIZE;
    local ox, oy = ax0 + (aw - worldmap.SIZE * k) / 2, ay0 + (ah - worldmap.SIZE * k) / 2;
    if tex then
        dl:AddImage(tex.ptr, { ox, oy }, { ox + worldmap.SIZE * k, oy + worldmap.SIZE * k }, { 0, 0 }, { 1, 1 },
            V.level == 'region' and theme.u32({ 0.36, 0.36, 0.36 }) or 0xFFFFFFFF);
    end

    -- a list of tiles (a region's areas, or a continent's regions where the game has no picture)
    local function tiles(items)
        local gx0, gx1 = bx + bs + 14 * s, px0 - 12 * s;
        local gy0, gy1 = ay0 + bandH, ay1 - 12 * s;
        if #items == 0 then
            W.textCentre(dl, (gx0 + gx1) / 2, gy0 + 20 * s, 'No maps here', theme.C.dim, 15);
            return;
        end
        local th, tg = 34 * s, 8 * s;
        local tw = 220 * s;
        local cols = math.max(1, math.floor((gx1 - gx0 + tg) / (tw + tg)));
        tw = math.min(280 * s, (gx1 - gx0 - tg * (cols - 1)) / cols);
        local full = math.ceil(#items / cols) * (th + tg) - tg;
        local maxTop = math.max(0, full - (gy1 - gy0));
        V.scroll = math.max(0, math.min(maxTop, (V.scroll or 0) - (free and wheel or 0) * (th + tg)));
        dl:PushClipRect({ gx0 - 2 * s, gy0 }, { gx1 + 2 * s, gy1 }, true);
        for i, it in ipairs(items) do
            local x0 = gx0 + ((i - 1) % cols) * (tw + tg);
            local y0 = gy0 + math.floor((i - 1) / cols) * (th + tg) - V.scroll;
            local x1, y1 = x0 + tw, y0 + th;
            if y1 > gy0 and y0 < gy1 then
                local over = free and mx >= x0 and mx < x1 and my >= math.max(y0, gy0) and my < math.min(y1, gy1);
                theme.button(dl, x0, y0, x1, y1, over and 'hover' or nil);
                if it.cur then dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32(theme.C.gold), th / 2, 0, 1.5 * s); end
                W.text(dl, x0 + 16 * s, y0 + (th - 15 * s) / 2 - 1 * s, it.label,
                    over and theme.C.accent or theme.C.text, 15);
                if it.pin then M.pin(dl, x1 - 16 * s, y0 + th - 7 * s, s * 0.8); end
                if over then picked = it.pick; end
            end
        end
        dl:PopClipRect();
        if maxTop > 0 then   -- how far down
            local rx = gx1 + 4 * s;
            local span = gy1 - gy0;
            local tH = math.max(20 * s, span * span / (full + 1));
            local tY = gy0 + (span - tH) * (V.scroll / maxTop);
            dl:AddRectFilled({ rx, gy0 }, { rx + 4 * s, gy1 }, theme.u32({ 0, 0, 0 }, 0.45), 2 * s);
            dl:AddRectFilled({ rx, tY }, { rx + 4 * s, tY + tH }, theme.u32(theme.C.gold, 0.85), 2 * s);
        end
    end

    local hot;
    if V.level == 'region' then
        -- the region's dot under its areas, and its areas
        local p = cont and tex and cont.dots[V.region];
        if p then
            local x, y = ox + p[1] * k, oy + p[2] * k;
            dl:AddCircleFilled({ x, y }, 6 * s, theme.u32(M.DOT), 16);
            dl:AddCircle({ x, y }, 9 * s, theme.u32({ 1, 1, 1 }, 0.8), 18, 1.5 * s);
        end
        local items = {};
        for _, z in ipairs(g and g.zones or {}) do
            items[#items + 1] = { label = z.name, pin = me and me.zone == z.id, cur = z.id == V.zone,
                pick = function () M.show(z.id); end };
        end
        tiles(items);
    elseif tex then
        -- the continent's regions as dots with their names; you, a pin on yours
        local dots = M.dotsOn(cont, ox, oy, k, s);
        for _, d in ipairs(dots) do
            if free and ((mx - d.x) ^ 2 + (my - d.y) ^ 2 < (11 * s) ^ 2
                    or (mx >= d.nx - 2 * s and mx <= d.nx + d.nw + 2 * s and my >= d.ny - 2 * s and my <= d.ny + d.nh + 2 * s)) then
                hot = d;
            end
        end
        for _, d in ipairs(dots) do
            local on = hot == d;
            dl:AddCircleFilled({ d.x, d.y }, (on and 6.5 or 4.5) * s + 1.5 * s, theme.u32(M.EDGE), 16);
            dl:AddCircleFilled({ d.x, d.y }, (on and 6.5 or 4.5) * s, theme.u32(on and { 1, 0.55, 0.35 } or M.DOT), 16);
            if on then dl:AddCircle({ d.x, d.y }, 10 * s, theme.u32({ 1, 1, 1 }, 0.85), 18, 1.5 * s); end
            edged(dl, d.nx, d.ny, d.name, on and M.TEAL_HOT or M.TEAL, M.NAME_SIZE, s);
        end
        if myCont and myCont.key == cont.key and cont.dots[myRegion] then
            local p = cont.dots[myRegion];
            M.pin(dl, ox + p[1] * k, oy + p[2] * k, s);
        end
        if hot then
            local rg = regionById(hot.id);
            local n = rg and #rg.zones or 0;
            W.tip({ { hot.name, theme.C.title, 14 }, { n == 1 and '1 area' or (n .. ' areas'), theme.C.dim, 12 } });
            picked = function () M.openRegion(hot.id); end;
        end
    else
        -- no picture: the continent's regions as a list
        local items = {};
        for _, id in ipairs(worldmap.regionsOf(cont)) do
            local rg = regionById(id);
            if rg then
                items[#items + 1] = { label = rg.name, pin = myRegion == id, pick = function () M.openRegion(id); end };
            end
        end
        tiles(items);
    end

    -- the frame's inner shade over the map's edges
    local ww = win.win;
    if win.own and ww then
        theme.nineOf(dl, AM, M.PART.frame, ww.x, ww.y, ww.x + ww.w, ww.y + ww.h - M.COORD_H * s, M.FRAME_EDGES, s,
            nil, { ax0, ay0, ax1, ay1 });
    end

    -- the list at the top right
    dl:AddRectFilled({ px0, py0 }, { px1, py1 }, theme.u32({ 0.04, 0.04, 0.04 }, 0.78), 6 * s);
    dl:AddRect({ px0, py0 }, { px1, py1 }, theme.u32(theme.C.line, 0.7), 6 * s, 0, 1 * s);
    local ry = py0 + pad;
    for _, r in ipairs(rows) do
        if r.gap then
            dl:AddLine({ px0 + 10 * s, ry + 4 * s }, { px1 - 10 * s, ry + 4 * s }, theme.u32(theme.C.rule), 1 * s);
            ry = ry + 8 * s;
        end
        local over = inList and my >= ry and my < ry + rowH;
        local dx, dy = px0 + 16 * s, ry + rowH / 2;
        if r.region then
            dl:AddCircleFilled({ dx, dy }, 4 * s, theme.u32(M.DOT), 12);
        else
            dl:AddCircleFilled({ dx, dy }, 4.5 * s, theme.u32(r.on and theme.C.accent or { 0.45, 0.45, 0.45 }), 12);
        end
        local tc = over and theme.C.accent or (r.region and M.TEAL or (r.on and theme.C.title or theme.C.dim));
        W.text(dl, px0 + 28 * s, ry + (rowH - 15 * s) / 2, r.label, tc, 14);
        if r.mine then M.pin(dl, px1 - 14 * s, ry + rowH - 3 * s, s * 0.7); end
        if over then picked = r.pick; end
        ry = ry + rowH;
    end

    -- the breadcrumb, the buttons
    C.draw(dl, ax0, ay0, ax1);
    homeDraw(dl);
    outDraw(dl);

    if click and picked then picked(); end
    if homeClicked then M.home(); end
    if outClicked then M.zoomOut(); end
end
M.drawOut = drawOut;

-- Home Points: by zone, each with the map it is drawn on (worked out once)
local hpByZone = {};
---A zone's Home Points: { { n, x, y, map } }, the map each is on (the first of the zone's maps it is inside).
function M.homePoints(zone)
    local list = hpByZone[zone];
    if list then return list; end
    list = {};
    local okH, hps = pcall(require, 'lib.homepoints');
    local floors = M.floors(zone);
    for _, h in pairs(okH and hps.LIST or {}) do
        if h.zone == zone then
            local on = floors[1];
            for _, r in ipairs(floors) do
                local mx, my = maps.toMap(r, h.x, h.y);
                if mx >= 0 and mx <= maps.MAP_SIZE and my >= 0 and my <= maps.MAP_SIZE then on = r; break; end
            end
            list[#list + 1] = { n = h.n, x = h.x, y = h.y, map = on and on.map or 0 };
        end
    end
    table.sort(list, function (a, b) return a.n < b.n; end);
    if #floors > 0 then hpByZone[zone] = list; end   -- (kept once the maps could be read)
    return list;
end

local HP_TOP, HP_LOW, HP_EDGE = { 0.55, 0.85, 1.00 }, { 0.30, 0.62, 0.95 }, { 0.05, 0.10, 0.20 };
local TA, TB, TC = { 0, 0 }, { 0, 0 }, { 0, 0 };   -- (ImGui copies them: the same three every crystal)
local function tri(dl, ax, ay, bx, by, cx, cy, col)
    TA[1], TA[2], TB[1], TB[2], TC[1], TC[2] = ax, ay, bx, by, cx, cy;
    dl:AddTriangleFilled(TA, TB, TC, col);
end
---A Home Point's crystal at x, y: a dark edge, a light top, a deeper bottom.
function M.crystal(dl, x, y, s)
    local w, h, e = 5 * s, 8 * s, 1.5 * s;
    local edge = theme.u32(HP_EDGE, 0.85);
    tri(dl, x, y - h - e, x + w + e, y, x - w - e, y, edge);
    tri(dl, x - w - e, y, x + w + e, y, x, y + h + e, edge);
    tri(dl, x, y - h, x + w, y, x - w, y, theme.u32(HP_TOP));
    tri(dl, x - w, y, x + w, y, x, y + h, theme.u32(HP_LOW));
end

---Wide Scan's dots on the area map; the nearest under the mouse ({ d, dd, scan }) or nil. at(x, y): on screen.
function M.scanOn(dl, s, inside, at, hover, mx, my)
    local ws = require('modules.ui.widescan');
    local win = package.loaded['modules.ui.windows.widescan'];
    local open = win and win.isOpen() or false;
    local pick = open and win.V.pick or nil;
    local near;
    local function hovered(d, dx, dy)
        if not hover then return; end
        local dd = (dx - mx) ^ 2 + (dy - my) ^ 2;
        if dd < (9 * s) ^ 2 and (not near or dd < near.dd) then near = { d = d, dd = dd, scan = true }; end
    end
    if ws.fresh(open) then
        for _, e in pairs(ws.list) do
            if e.x then
                local dx, dy = at(e.x, e.y);
                if inside(dx, dy, 3 * s) then
                    dl:AddCircleFilled({ dx, dy }, 4.6 * s, theme.u32({ 0, 0, 0 }, 0.75), 12);
                    dl:AddCircleFilled({ dx, dy }, 3.4 * s, theme.u32(ws.COL[e.kind]), 12);
                    if e.index == pick then dl:AddCircle({ dx, dy }, 8 * s, theme.u32({ 1, 1, 1 }, 0.95), 16, 2 * s); end
                    hovered(e, dx, dy);
                end
            end
        end
    end
    local t = ws.track;
    if t and t.x then
        local dx, dy = at(t.x, t.y);
        if inside(dx, dy, 3 * s) then
            dl:AddCircleFilled({ dx, dy }, 4.6 * s, theme.u32(ws.COL[t.kind] or ws.TRACK_COL), 12);
            dl:AddCircle({ dx, dy }, 10 * s, theme.u32(ws.TRACK_COL), 18, 2.4 * s);
            hovered(t, dx, dy);
        end
    end
    return near;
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
    if V.level then return drawOut(win, me); end
    if not V.zone then
        W.textCentre(dl, win.x + win.w / 2, win.y + win.h / 2, 'No map', theme.C.dim, 14);
        return;
    end
    local x0, y0, x1, y1 = win.x, win.y, win.x + win.w, win.y + win.h;
    local floors = M.floors(V.zone);

    local ax0 = x0;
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
    if button('##am_home', M.PART.locate, 'Your location', 'o') then M.home(); end
    local zoomedOut = button('##am_out', M.PART.areas, 'Zoom out', '^');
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
    local g = regionOfZone(V.zone);
    local C = newCrumbs(s, bx + bs + 14 * s, ay0 + 10 * s);
    local crumb = C.add;
    local boxes = C.boxes;
    local function showArea(zone) M.show(zone); end
    crumb('##am_region', g and g.name or (zoneName(V.zone) or '?'), 20, true, function (box)
        openList('##am_region', box, M.regionItems(), g and g.id, function (id)
            local gg = regionById(id);
            if not gg then return; end
            if #gg.zones == 1 then M.show(gg.zones[1].id); else V.pickRegion = id; end   -- then its areas
        end);
    end);
    crumb('##am_zone', zoneName(V.zone) or ('Area ' .. V.zone), 20, true, function (box)
        if g then openList('##am_zone', box, M.areaItems(g, me, false), V.zone, showArea); end
    end);
    if #floors > 1 then
        local cur = 1;
        for i, r in ipairs(floors) do if r.map == V.map then cur = i; end end
        crumb('##am_floor', ('> Map %d of %d'):format(cur, #floors), 15, false, function (box)
            local items = {};
            for i, r in ipairs(floors) do
                local mine = myRow and myRow.zone == V.zone and myRow.map == r.map;
                items[#items + 1] = { key = r.map, label = ('Map %d'):format(i), note = mine and '(you)' or nil };
            end
            openList('##am_floor', box, items, V.map, function (map)
                local mine = myRow and myRow.zone == V.zone and myRow.map == map;
                V.map, V.cx, V.cy = map, nil, nil;
                V.follow = mine and true or false;
            end);
        end);
    end
    -- a region just picked: its areas, under the area's line
    if V.pickRegion then
        local gg = regionById(V.pickRegion);
        V.pickRegion = nil;
        if gg then openList('##am_zone', boxes['##am_zone'], M.areaItems(gg, me, gg ~= g), V.zone, showArea); end
    end
    C.keep();

    -- input: the rest of the map is one button (drag moves, wheel zooms, right-click opens the menu)
    imgui.SetCursorScreenPos({ ax0, ay0 });
    imgui.InvisibleButton('##xihq_areamap', { math.max(1, aw), math.max(1, ah) });   -- a small window: never zero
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
    -- Home Points on the map being looked at: a crystal each, "Home Point #n" under the mouse
    if row and m.show.homepoints ~= false then
        for _, h in ipairs(M.homePoints(row.zone)) do
            if h.map == row.map then
                local hx, hy = toScreen(maps.toMap(row, h.x, h.y));
                if inside(hx, hy, 6 * s) then
                    M.crystal(dl, hx, hy, s);
                    if hover then
                        local dd = (hx - mx) ^ 2 + (hy - my) ^ 2;
                        if dd < (10 * s) ^ 2 and (not near or dd < near.dd) then
                            near = { d = { name = 'Home Point #' .. h.n }, dd = dd, what = 'Home Point' };
                        end
                    end
                end
            end
        end
    end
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
        -- Wide Scan: the list (while fresh), the one picked ringed white, the one tracked ringed gold
        if m.show.scan then
            local hit = M.scanOn(dl, s, inside, function (x, y) return toScreen(maps.toMap(row, x, y)); end, hover, mx, my);
            if hit and (not near or hit.dd < near.dd) then near = hit; end
        end
        -- you: the camera's cone and your arrow (north is up here)
        local px, py = toScreen(meX, meY);
        if inside(px, py, 0) then
            local view = mini.cameraView();
            if view then
                local look = -view;
                if not theme.pieceAt(dl, NAVI, 17, px, py, CONE_APEX[1], CONE_APEX[2], 70 * s / 78, look - CONE_DIR,
                        theme.u32({ 1, 1, 1 }, 0.8)) then
                    mini.cone(dl, px, py, look, 70 * s, 0.8);
                end
            end
            mini.meMark(dl, px, py, me.heading, 14 * s, s);
        end
    end

    -- the frame's inner shade over the map's edges (the frame itself is under the map)
    local ww = win.win;
    if win.own and ww then
        theme.nineOf(dl, AM, M.PART.frame, ww.x, ww.y, ww.x + ww.w, ww.y + ww.h - M.COORD_H * s, M.FRAME_EDGES, s,
            nil, { ax0, ay0, ax1, ay1 });
    end

    -- the breadcrumb's dark band, and its lines
    C.draw(dl, ax0, ay0, ax1);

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
        local ws = require('modules.ui.widescan');
        local what = near.what or (near.scan and (ws.LABEL[near.d.kind] or '') or (kind and kind.label or ''));
        if near.scan and near.d.kind == 'enemies' and (near.d.level or 0) > 0 then what = what .. '  Lv ' .. near.d.level; end
        W.tip({ { near.d.name or '?', theme.C.title, 14 }, { what, theme.C.dim, 12 } });
    end
    if zoomedOut then M.zoomOut(); end
end

M.def = { id = 'areamap', title = 'Map', w = 760, h = 820, minW = 420, minH = 440, x = 0.30, y = 0.08,
    draw = M.draw,
    chrome = M.chrome,
    titleText = function ()   -- the area's name, or the region's or continent's
        if V.level == 'continent' then local c = worldmap.continent(V.cont); return c and c.name or nil; end
        if V.level == 'region' then local g = regionById(V.region); return g and g.name or nil; end
        return V.zone and zoneName(V.zone) or nil;
    end,
    onOpen = function () M.home(); end };   -- opened again: back on you, wherever it was left

return M;
