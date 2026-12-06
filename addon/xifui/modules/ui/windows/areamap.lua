--[[
* xifui - the area map (M) in FFXIV's manner: the zone's map in its own window, north up, with you, your
* party and alliance wherever they are in the zone, and markers you place (shown on the minimap too). Any
* other area's maps can be looked at too, from the game's own Map menu groups.
*
* Drag: move the map.  Wheel: zoom.  Right-click: place or remove markers, who to show.  "Areas": elsewhere.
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
    V.follow, V.cx, V.cy, V.zoom = true, nil, nil, 1.6;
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

function M.draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local m = mini.settings();
    local me = mini.here();
    local t = os.clock();
    local myRow = me and mini.currentRow(me, t) or nil;
    if V.follow or not V.zone then
        if myRow then V.zone, V.map = myRow.zone, myRow.map;
        elseif me then V.zone, V.map = me.zone, 0; end
    end
    if not V.zone then
        W.textCentre(dl, win.x + win.w / 2, win.y + win.h / 2, 'No map', theme.C.dim, 14);
        return;
    end

    -- the top: Areas, the area's name, its maps, back to you
    local x0, y0 = win.x, win.y;
    imgui.SetCursorScreenPos({ x0, y0 });
    if W.button('##areas', V.browse and 'Close list' or 'Areas', 96 * s, 28 * s) then V.browse = not V.browse; end
    W.text(dl, x0 + 108 * s, y0 + 4 * s, zoneName(V.zone) or ('Area ' .. V.zone), theme.C.title, 17, true);
    local homeW = 120 * s;
    imgui.SetCursorScreenPos({ x0 + win.w - homeW, y0 });
    if W.button('##home', 'Your location', homeW, 28 * s) then M.home(); end
    local top = y0 + 34 * s;

    local floors = M.floors(V.zone);
    if #floors > 1 then
        local labels, cur = {}, 1;
        for i, r in ipairs(floors) do
            labels[i] = ('Map %d'):format(i);
            if r.map == V.map then cur = i; end
        end
        imgui.SetCursorScreenPos({ x0, top });
        local pick = W.tabs('##floors', labels, cur, win.w);
        if pick ~= cur then
            V.map, V.cx, V.cy = floors[pick].map, nil, nil;
            V.follow = myRow ~= nil and myRow.zone == V.zone and myRow.map == V.map;
        end
        local _, cy = imgui.GetCursorScreenPos();
        top = math.max(top + 30 * s, cy + 4 * s);
    end

    -- the list of areas on the left, when open
    local footer = 24 * s;
    local ax0 = x0;
    if V.browse then
        local bw = math.min(260 * s, win.w * 0.45);
        drawBrowser(x0, top, bw, win.h - (top - y0), s, me);
        ax0 = x0 + bw + 8 * s;
    end
    local ax1, ay0, ay1 = x0 + win.w, top, y0 + win.h - footer;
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

    -- input: the map is one button (drag moves, wheel zooms, right-click opens the menu)
    imgui.SetCursorScreenPos({ ax0, ay0 });
    imgui.InvisibleButton('##xifui_areamap', { aw, ah });
    local hover = imgui.IsItemHovered();
    local mx, my = imgui.GetMousePos();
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
            local near, best = nil, (10 * s) ^ 2;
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
    dl:AddRectFilled({ ax0, ay0 }, { ax1, ay1 }, theme.u32(theme.C.bgDark, 0.95), 4 * s);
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
    local function inside(x, y, pad) return x >= ax0 + pad and x <= ax1 - pad and y >= ay0 + pad and y <= ay1 - pad; end

    -- markers
    for _, f in ipairs(mini.markersOn(row)) do
        local fx, fy = toScreen(maps.toMap(row, f.x, f.y));
        if inside(fx, fy, 0) then mini.flagGlyph(dl, fx, fy, s); end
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
                dl:AddCircleFilled({ dx, dy }, rad + 1.5 * s, theme.u32({ 0, 0, 0 }, 0.75), 14);
                dl:AddCircleFilled({ dx, dy }, rad, theme.u32(mini.byKey[d.kind].col), 14);
                if hover then
                    local dd = (dx - mx) ^ 2 + (dy - my) ^ 2;
                    if dd < (10 * s) ^ 2 and (not near or dd < near.dd) then near = { d = d, dd = dd }; end
                end
            end
        end
        -- you: the camera's look and your facing (north is up here)
        local px, py = toScreen(meX, meY);
        if inside(px, py, 0) then
            local view = mini.cameraView();
            if view then
                local look, wedge, len = -view, 0.55, 60 * s;
                dl:AddTriangleFilled({ px, py }, { px + math.cos(look - wedge) * len, py + math.sin(look - wedge) * len },
                    { px + math.cos(look + wedge) * len, py + math.sin(look + wedge) * len }, theme.u32({ 1, 1, 1 }, 0.12));
            end
            mini.arrow(dl, px, py, me.heading, 11 * s, theme.C.title, s);
        end
    end
    dl:AddRect({ ax0, ay0 }, { ax1, ay1 }, theme.u32(theme.C.line), 4 * s, 0, 1.5 * s);

    if near then
        local kind = mini.byKey[near.d.kind];
        W.tip({ { near.d.name or '?', theme.C.title, 14 }, { kind and kind.label or '', theme.C.dim, 12 } });
    end

    -- the bottom: where you are and where the mouse is, as grid squares
    local parts = {};
    if meX then
        local g = maps.grid(meX, meY);
        if g then parts[#parts + 1] = 'You: ' .. g; end
    end
    if hover and row then
        local g = maps.grid(toMapAt(mx, my));
        if g then parts[#parts + 1] = 'Cursor: ' .. g; end
    end
    if myRow and not onMine and me and me.zone == V.zone then parts[#parts + 1] = "You're on another of this area's maps"; end
    W.text(dl, ax0 + 4 * s, ay1 + 5 * s, table.concat(parts, '    '), theme.C.text, 13);
    W.textRight(dl, ax1 - 4 * s, ay1 + 5 * s, 'Drag: move   Wheel: zoom   Right-click: markers, who to show', theme.C.dim, 12);
end

M.def = { id = 'areamap', title = 'Map', w = 760, h = 820, minW = 460, minH = 420, x = 0.30, y = 0.08,
    resizable = true, draw = M.draw };

return M;
