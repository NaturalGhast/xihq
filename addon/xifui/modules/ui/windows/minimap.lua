--[[
* xifui - a minimap in FFXIV's manner, in place of the game's compass (and the Minimap plugin): the zone's
* own map in a ring, turning with the camera (or north up, locked), you in the middle with the way the
* camera looks, dots for your party, alliance, other players, NPCs and enemies (each can be turned off),
* your target ringed, and under it the zone, where you are (X / Y and the grid square), Vana'diel time and
* day, and Earth time. With FFXIV's pieces imported it wears XIV's ring, letters, camera cone and buttons
* (zoom in / out, the cog: lock / unlock the compass), the weather where you are in its socket, a sun (a moon
* at night) going round the ring with Vana'diel's time, and XIV's blue arrow for you; without them a drawn ring.
*
* Wheel over it: zoom. Right-click: what to show. HUD Layout: move or size it.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local maps  = require('lib.maps');
local weather = require('modules.ui.weather');
local ICONS = 'Icons';    -- FFXIV's map icons (imported): you, the weather
local ME_ICON = 60443;    -- you: the blue arrow (its point up, turning on its ring at 16, 16)

local M = { S = nil };

M.COMPASS = { compass = true, compassd = true, compassf = true };   -- the game's own, hidden while this is up

-- What can be shown, in the menu's order.
M.KINDS = {
    { key = 'party',    label = 'Party',          col = { 0.40, 0.72, 1.00, 1 } },
    { key = 'alliance', label = 'Alliance',       col = { 0.35, 0.86, 0.80, 1 } },
    { key = 'players',  label = 'Other players',  col = { 0.88, 0.88, 0.95, 1 } },
    { key = 'npcs',     label = 'NPCs',           col = { 0.50, 0.86, 0.45, 1 } },
    { key = 'enemies',  label = 'Enemies',        col = { 0.98, 0.72, 0.30, 1 } },
    { key = 'target',   label = 'Your target',    col = { 1.00, 0.86, 0.40, 1 } },
};
local CLAIMED_MINE  = { 0.95, 0.32, 0.30, 1 };   -- an enemy you or your party claimed
local CLAIMED_OTHER = { 0.72, 0.50, 1.00, 1 };   -- claimed by someone else
M.INFO = {
    { key = 'zone',  label = 'Zone name' },
    { key = 'vana',  label = "Vana'diel time and day" },
    { key = 'earth', label = 'Earth time' },
    { key = 'grid',  label = 'Grid square' },
};

local DAYS = { [0] = 'Firesday', 'Earthsday', 'Watersday', 'Windsday', 'Iceday', 'Lightningday', 'Lightsday', 'Darksday' };
local DAY_COL = { [0] = { 1.00, 0.42, 0.24 }, { 0.85, 0.64, 0.25 }, { 0.31, 0.64, 1.00 }, { 0.37, 0.83, 0.42 },
    { 0.62, 0.91, 1.00 }, { 0.77, 0.55, 1.00 }, { 1.00, 0.95, 0.66 }, { 0.66, 0.60, 0.85 } };
local BASE = 1009810800;   -- Earth 2002-01-01 00:00 JST: Vana'diel day 0, a Firesday (as the weather add-on has it)

M.RADIUS = 100;     -- the ring's inner radius at 1080p
M.W, M.H = 290, 312;
M.ZOOM_MIN, M.ZOOM_MAX = 25, 400;   -- yalms from the middle to the ring

-- Seams for tests.
M.now = os.time;
M.mm = function () return AshitaCore:GetMemoryManager(); end
M.zoneName = function (id) return AshitaCore:GetResourceManager():GetString('zones.names', id) or ''; end
M.cameraView = function () return nil; end   -- set by xifui: the way the camera looks (radians, X/Y), or nil

---Its settings (made on first use).
function M.settings()
    local u = M.S or {};
    M.S = u;
    u.minimap = u.minimap or {};
    local m = u.minimap;
    if m.zoom == nil then m.zoom = 90; end
    if m.lock == nil then m.lock = false; end
    m.show = m.show or {};
    for _, k in ipairs(M.KINDS) do if m.show[k.key] == nil then m.show[k.key] = true; end end
    m.markers = m.markers or {};
    if m.flag then m.markers[#m.markers + 1] = m.flag; m.flag = nil; end
    m.info = m.info or {};
    for _, k in ipairs(M.INFO) do if m.info[k.key] == nil then m.info[k.key] = true; end end
    return m;
end

---Vana'diel time: hour, minute, weekday (0 = Firesday).
function M.vana(t)
    local vmin = ((t or M.now()) - BASE) / 60 * 25;
    local day = math.floor(vmin / 1440);
    local inDay = vmin - day * 1440;
    return math.floor(inDay / 60), math.floor(inDay % 60), day % 8;
end

-- ---------------------------------------------------------------- what is around

local function partySets(mm)
    local party = mm:GetParty();
    local p, a = {}, {};
    for i = 0, 17 do
        if (party:GetMemberIsActive(i) or 0) ~= 0 then
            local idx = party:GetMemberTargetIndex(i) or 0;
            local sid = party:GetMemberServerId(i) or 0;
            if idx ~= 0 then if i < 6 then p[idx] = true; else a[idx] = true; end end
            if sid ~= 0 then p['s' .. sid] = true; end
        end
    end
    return p, a;
end

---Everything worth a dot: { x, y, kind, col, index }. Read ten times a second.
function M.scan()
    local mm = M.mm();
    local ent = mm:GetEntity();
    local me = mm:GetParty():GetMemberTargetIndex(0) or 0;
    local inParty, inAlliance = partySets(mm);
    local out = {};
    for i = 0, 2303 do
        if i ~= me and ent:GetRawEntity(i) ~= nil and bit.band(ent:GetRenderFlags0(i) or 0, 0x200) ~= 0 then
            local spawn = ent:GetSpawnFlags(i) or 0;
            local status = ent:GetStatus(i) or 0;
            local kind, col;
            if inParty[i] or inAlliance[i] then
                -- from the party list below, seen or not
            elseif bit.band(spawn, 0x01) ~= 0 then kind = 'players';
            elseif bit.band(spawn, 0x10) ~= 0 then
                if status ~= 2 and status ~= 3 and (ent:GetHPPercent(i) or 0) > 0 then
                    kind = 'enemies';
                    local claim = ent:GetClaimStatus(i) or 0;
                    if claim ~= 0 then col = inParty['s' .. claim] and CLAIMED_MINE or CLAIMED_OTHER; end
                end
            elseif bit.band(spawn, 0x02) ~= 0 then
                local name = ent:GetName(i) or '';
                if name ~= '' then kind = 'npcs'; end
            end
            if kind then
                out[#out + 1] = { x = ent:GetLocalPositionX(i), y = ent:GetLocalPositionY(i), kind = kind, col = col, index = i };
            end
        end
    end
    for _, d in ipairs(M.party(mm)) do out[#out + 1] = d; end
    return out;
end

---Your party and alliance in your zone, wherever they are in it (the game keeps their places even when
---they are too far to be drawn): { x, y, kind, index, name }.
function M.party(mm)
    mm = mm or M.mm();
    local party, ent = mm:GetParty(), mm:GetEntity();
    local zone = party:GetMemberZone(0) or 0;
    local out = {};
    for i = 1, 17 do
        if (party:GetMemberIsActive(i) or 0) ~= 0 and (party:GetMemberZone(i) or 0) == zone then
            local idx = party:GetMemberTargetIndex(i) or 0;
            if idx ~= 0 and ent:GetRawEntity(idx) ~= nil then
                local x, y = ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx);
                if x ~= 0 or y ~= 0 then
                    out[#out + 1] = { x = x, y = y, kind = i < 6 and 'party' or 'alliance', index = idx,
                        name = party:GetMemberName(i) };
                end
            end
        end
    end
    return out;
end

---Where you are: x, y, height, heading, zone, target index.
function M.here()
    local mm = M.mm();
    local party = mm:GetParty();
    local idx = party:GetMemberTargetIndex(0) or 0;
    if idx == 0 then return nil; end
    local ent = mm:GetEntity();
    local t = mm:GetTarget();
    return {
        x = ent:GetLocalPositionX(idx), y = ent:GetLocalPositionY(idx), z = ent:GetLocalPositionZ(idx),
        heading = ent:GetLocalPositionYaw(idx), zone = party:GetMemberZone(0) or 0,
        target = t and (t:GetTargetIndex(t:GetIsSubTargetActive()) or 0) or 0,
    };
end

-- ---------------------------------------------------------------- the map

local L = { scanAt = 0, dots = {}, mapAt = 0 };
M.L = L;

---The map you are on (its row), worked out a few times a second.
function M.currentRow(me, t)
    if t - L.mapAt > 0.25 or L.zone ~= me.zone then
        L.mapAt, L.zone = t, me.zone;
        local n = maps.current(me.x, me.y, me.z);
        if n then L.map = n; end
        L.row = maps.row(me.zone, L.map or 0) or maps.row(me.zone, 0);
    end
    return L.row;
end

---Screen rotation: the map turns so the camera looks up the screen (or north is up when locked).
function M.rotation(view, lock)
    if lock or not view then return 0; end
    return view - math.pi / 2;
end

---A world offset (map pixels, east / south) on screen, turned by a.
local function turn(dx, dy, a)
    local c, s = math.cos(a), math.sin(a);
    return dx * c - dy * s, dx * s + dy * c;
end
M.turn = turn;

local SEGMENTS = 64;

local function drawMap(dl, tex, cx, cy, r, mx, my, k, a)
    -- a fan of triangles over the circle, each corner's place on the map worked back through the turn
    local c, s = math.cos(-a), math.sin(-a);
    local function uv(sx, sy)
        local ux, uy = sx * c - sy * s, sx * s + sy * c;
        return { (mx + ux / k) / maps.MAP_SIZE, (my + uy / k) / maps.MAP_SIZE };
    end
    local centre, cuv = { cx, cy }, uv(0, 0);
    local px, py = r, 0;
    local puv = uv(px, py);
    for i = 1, SEGMENTS do
        local t = i / SEGMENTS * math.pi * 2;
        local nx, ny = math.cos(t) * r, math.sin(t) * r;
        local nuv = uv(nx, ny);
        local p0, p1 = { cx + px, cy + py }, { cx + nx, cy + ny };
        dl:AddImageQuad(tex.ptr, centre, p0, p1, p1, cuv, puv, nuv, nuv, 0xFFFFFFFF);
        px, py, puv = nx, ny, nuv;
    end
end

local function arrow(dl, cx, cy, ang, size, col, s)
    -- pointing along ang (screen radians, 0 = right)
    local function at(d, off) return { cx + math.cos(ang + off) * d, cy + math.sin(ang + off) * d }; end
    local tip, l, back, r = at(size, 0), at(size * 0.8, 2.5), at(size * 0.35, math.pi), at(size * 0.8, -2.5);
    dl:AddTriangleFilled(tip, l, back, theme.u32(col));
    dl:AddTriangleFilled(tip, back, r, theme.u32(col));
    dl:AddTriangle(tip, l, back, theme.u32({ 0, 0, 0 }, 0.6), 1 * s);
    dl:AddTriangle(tip, back, r, theme.u32({ 0, 0, 0 }, 0.6), 1 * s);
end

M.arrow = arrow;

---You, at x, y facing ang (screen radians, 0 = right): XIV's blue arrow when imported, else a drawn one.
function M.meMark(dl, x, y, ang, size, s)
    if theme.pieceAt(dl, { ICONS, ME_ICON }, 1, x, y, 16, 16, size / 16, ang + math.pi / 2) then return; end
    arrow(dl, x, y, ang, size, M.ME, s);
end

---Where the sun (or the moon) is on the ring at a Vana'diel hour: an angle (screen, clockwise from east):
---midnight at the bottom, 6:00 on the left, noon at the top, 18:00 on the right. And whether it is day.
function M.sunAt(h, mi)
    local f = ((h or 0) + (mi or 0) / 60) / 24;
    return math.pi / 2 + f * math.pi * 2, (h or 0) >= 6 and (h or 0) < 18;
end

---Everything around worth a dot, read again ten times a second (shared with the area map).
function M.dots(t)
    if t - L.scanAt > 0.1 then
        L.scanAt = t;
        local ok, dots = pcall(M.scan);
        if ok then L.dots = dots; end
    end
    return L.dots;
end

---A marker (placed on the area map) at x, y on screen: XIV's gold pin when imported.
function M.flagGlyph(dl, x, y, s, big)
    if theme.pieceAt(dl, { 'AreaMap', 3 }, 2, x, y + 6 * s, 16, 39, (big and 0.75 or 0.5) * s, 0) then return; end   -- the pin
    dl:AddLine({ x - 3 * s, y + 7 * s }, { x - 3 * s, y - 9 * s }, theme.u32({ 0, 0, 0 }, 0.8), 3.5 * s);
    dl:AddTriangleFilled({ x - 3 * s, y - 9 * s }, { x + 8 * s, y - 5 * s }, { x - 3 * s, y - 1 * s }, theme.u32({ 0, 0, 0 }, 0.8));
    dl:AddLine({ x - 3 * s, y + 6 * s }, { x - 3 * s, y - 8 * s }, theme.u32(theme.C.title), 1.5 * s);
    dl:AddTriangleFilled({ x - 2 * s, y - 8 * s }, { x + 6 * s, y - 5 * s }, { x - 2 * s, y - 2 * s }, theme.u32(theme.C.bad));
end

---The markers on this zone's map.
function M.markersOn(row)
    local out = {};
    if not row then return out; end
    for _, f in ipairs(M.settings().markers) do
        if f.zone == row.zone and f.map == row.map then out[#out + 1] = f; end
    end
    return out;
end

local function menuItems()
    local m = M.settings();
    local items = {};
    -- a click toggles and leaves the menu open where it was
    local function toggle(tbl, key)
        return function ()
            tbl[key] = not tbl[key];
            if M.saved then M.saved(); end
            W.openMenu('Minimap', menuItems());
            if M.menuAt then W.menu.x, W.menu.y = M.menuAt[1], M.menuAt[2]; end
        end;
    end
    for _, k in ipairs(M.KINDS) do
        items[#items + 1] = { (m.show[k.key] and '[x] ' or '[  ] ') .. k.label, toggle(m.show, k.key) };
    end
    for _, k in ipairs(M.INFO) do
        items[#items + 1] = { (m.info[k.key] and '[x] ' or '[  ] ') .. k.label, toggle(m.info, k.key) };
    end
    items[#items + 1] = { m.lock and 'Turn with the camera' or 'Keep north up', toggle(m, 'lock') };
    return items;
end
M.menuItems = menuItems;

-- FFXIV's minimap pieces (imported): the ring, its letters, the camera's cone, the buttons on the ring
local NAVI = { 'NaviMap', 3 };
M.PART = { ring = 1, sun = 3, moon = 4, socket = 5, letterX = 6, letterY = 7, N = 8, W = 9, E = 10, S = 11, cog = 12,
    minus = 14, plus = 15, cone = 17, edge = { party = 21, alliance = 20, marker = 25 } };
M.RING_HOLE = 73 / 88;   -- the map's radius, of the ring piece's half size
local CONE_APEX, CONE_DIR = { 18, 78 }, -math.pi / 4;   -- where the cone piece's point is, and the way it opens

---The buttons on the ring (XIV's): where, by angle (clockwise from east) and size. Click: what they do.
M.BUTTONS = {
    { key = 'plus',  part = 15, ang = math.rad(-20), size = 26, tip = 'Zoom in' },
    { key = 'minus', part = 14, ang = math.rad(4), size = 26, tip = 'Zoom out' },
    { key = 'lock',  part = 12, ang = math.rad(26), size = 28, tip = 'Lock/unlock minimap compass.' },
};
M.WEATHER_ANG, M.WEATHER_SIZE = math.rad(-52), 34;   -- the weather's socket (not a button)

local function ringButtons(cx, cy, half)
    local out = {};
    for _, b in ipairs(M.BUTTONS) do
        local d = half * 0.93;
        out[#out + 1] = { b = b, x = cx + math.cos(b.ang) * d, y = cy + math.sin(b.ang) * d };
    end
    return out;
end

---A ring button clicked (by key): zoom, the menu, the north lock.
function M.press(key)
    local m = M.settings();
    if key == 'plus' then m.zoom = math.max(M.ZOOM_MIN, m.zoom * 0.8);
    elseif key == 'minus' then m.zoom = math.min(M.ZOOM_MAX, m.zoom / 0.8);
    elseif key == 'lock' then m.lock = not m.lock;
    end
    if M.saved then M.saved(); end
end

---A chevron at the ring's edge pointing out toward someone or something beyond it.
local function edgeMark(dl, x, y, ang, part, col, s)
    if theme.pieceAt(dl, NAVI, part, x, y, 12, 12, 0.85 * s, ang + math.pi / 2) then return; end
    local function at(d, off) return { x + math.cos(ang + off) * d, y + math.sin(ang + off) * d }; end
    dl:AddTriangleFilled(at(7 * s, 0), at(6 * s, 2.3), at(6 * s, -2.3), theme.u32(col));
end

function M.draw(win)
    local s, dl = win.s, win.dl;
    local m = M.settings();
    local me = M.here();
    if not me then return; end
    local t = os.clock();
    local r = M.RADIUS * s;
    local xiv = theme.ready and theme.size(NAVI, M.PART.ring) ~= nil;
    local half = xiv and r / M.RING_HOLE or r + 6 * s;   -- the ring's box, half
    local cx, cy = win.x + win.w / 2, win.y + 24 * s + half;

    -- input: the ring's box is one button (wheel zooms, right-click opens the menu, its buttons)
    imgui.SetCursorScreenPos({ cx - half, cy - half });
    imgui.InvisibleButton('##xifui_minimap', { half * 2, half * 2 });
    local hover = imgui.IsItemHovered();
    local mxs, mys = imgui.GetMousePos();
    local buttons = xiv and ringButtons(cx, cy, half) or {};
    local onButton;
    for _, b in ipairs(buttons) do
        if hover and (mxs - b.x) ^ 2 + (mys - b.y) ^ 2 <= (b.b.size * s / 2) ^ 2 then onButton = b; end
    end
    local function near(px, py, size) return hover and (mxs - px) ^ 2 + (mys - py) ^ 2 <= (size * s / 2) ^ 2; end
    local vh, vm, vday = M.vana();
    local sunAng, isDay = M.sunAt(vh, vm);
    local sunX, sunY = cx + math.cos(sunAng) * half * 0.95, cy + math.sin(sunAng) * half * 0.95;
    local wxX, wxY = cx + math.cos(M.WEATHER_ANG) * half * 0.97, cy + math.sin(M.WEATHER_ANG) * half * 0.97;
    local onSun = xiv and not onButton and near(sunX, sunY, 24);
    local onWeather = xiv and not onButton and not onSun and near(wxX, wxY, M.WEATHER_SIZE);
    if hover then
        local wheel = imgui.GetIO().MouseWheel or 0;
        if wheel ~= 0 then
            m.zoom = math.max(M.ZOOM_MIN, math.min(M.ZOOM_MAX, m.zoom * (wheel > 0 and 0.85 or 1 / 0.85)));
            M.zoomChanged = true;
        end
        if imgui.IsItemClicked(1) then
            M.menuAt = { mxs, mys };
            W.openMenu('Minimap', menuItems());
        elseif onButton and imgui.IsItemClicked(0) then
            M.press(onButton.b.key);
        end
    elseif M.zoomChanged then
        M.zoomChanged = false;
        if M.saved then M.saved(); end
    end

    local row = M.currentRow(me, t);
    local view = M.cameraView();
    local a = M.rotation(view, m.lock);

    -- the back, the map
    dl:AddCircleFilled({ cx, cy }, r + 2 * s, theme.u32(theme.C.bgDark, 0.92), SEGMENTS);
    local mx, my, k;
    if row then
        mx, my = maps.toMap(row, me.x, me.y);
        k = r / (m.zoom * maps.pixelsPerYalm(row));   -- screen pixels a map pixel
        local tex = maps.picture(maps.fileId(row));
        if tex then drawMap(dl, tex, cx, cy, r, mx, my, k, a); end
    else
        W.textCentre(dl, cx, cy - 8 * s, 'No map', theme.C.dim, 14);
    end
    -- a soft shade inside the ring's edge, as XIV's
    for i = 1, 4 do
        dl:AddCircle({ cx, cy }, r - (i - 1) * 2.5 * s, theme.u32({ 0, 0, 0 }, 0.22 - i * 0.045), SEGMENTS, 2.5 * s);
    end

    -- the way the camera looks: XIV's cone from you (up, or turned when north is kept up)
    local look = (view and m.lock) and (-view) or (-math.pi / 2);
    if view then
        local coneK = r * 0.62 / 78;
        if not theme.pieceAt(dl, NAVI, M.PART.cone, cx, cy, CONE_APEX[1], CONE_APEX[2], coneK, look - CONE_DIR,
                theme.u32({ 1, 1, 1 }, 0.85)) then
            local wedge = 0.55;
            local p0 = { cx + math.cos(look - wedge) * r * 0.75, cy + math.sin(look - wedge) * r * 0.75 };
            local p1 = { cx + math.cos(look + wedge) * r * 0.75, cy + math.sin(look + wedge) * r * 0.75 };
            dl:AddTriangleFilled({ cx, cy }, p0, p1, theme.u32({ 1, 1, 1 }, 0.10));
        end
    end

    -- dots
    if k then
        local dots = M.dots(t);
        local edge = r - 5 * s;
        local function place(x, y)
            local ex, ey = maps.toMap(row, x, y);
            local sx, sy = turn((ex - mx) * k, (ey - my) * k, a);
            local d = math.sqrt(sx * sx + sy * sy);
            return sx, sy, d;
        end
        local targetDot;
        for _, d in ipairs(dots) do
            if m.show[d.kind] then
                local sx, sy, dist = place(d.x, d.y);
                local keep = d.kind == 'party' or d.kind == 'alliance';
                local col = d.col or (M.byKey[d.kind] and M.byKey[d.kind].col) or theme.C.text;
                if dist > edge and keep then
                    -- beyond the ring: XIV's chevron at its edge, pointing their way
                    edgeMark(dl, cx + sx / dist * (r - 7 * s), cy + sy / dist * (r - 7 * s), math.atan2(sy, sx),
                        M.PART.edge[d.kind], col, s);
                elseif dist <= edge then
                    local rad = (keep and 4 or 3) * s;
                    dl:AddCircleFilled({ cx + sx, cy + sy }, rad + 1.2 * s,
                        theme.u32(keep and { 1, 1, 1 } or { 0, 0, 0 }, keep and 0.9 or 0.7), 12);
                    dl:AddCircleFilled({ cx + sx, cy + sy }, rad, theme.u32(col), 12);
                end
            end
            if d.index == me.target then targetDot = d; end
        end
        if m.show.target and targetDot then
            local sx, sy, dist = place(targetDot.x, targetDot.y);
            if dist > edge then sx, sy = sx / dist * edge, sy / dist * edge; end
            dl:AddCircle({ cx + sx, cy + sy }, 7 * s, theme.u32(M.byKey.target.col), 16, 2 * s);
        end
        -- markers: the pin on the map, a chevron at the edge when far
        for _, f in ipairs(M.markersOn(row)) do
            local sx, sy, dist = place(f.x, f.y);
            if dist > edge then
                edgeMark(dl, cx + sx / dist * (r - 7 * s), cy + sy / dist * (r - 7 * s), math.atan2(sy, sx),
                    M.PART.edge.marker, theme.C.accent, s);
            else
                M.flagGlyph(dl, cx + sx, cy + sy, s);
            end
        end
    end

    -- you: XIV's blue arrow the way you face (heading h faces (cos h, -sin h) in X/Y: east / south on the map)
    local fx, fy = turn(math.cos(me.heading), math.sin(me.heading), a);
    M.meMark(dl, cx, cy, math.atan2(fy, fx), 10 * s, s);

    -- the ring, its letters (upright, where the compass points are) and its buttons
    local letters = { { 'N', 0, -1 }, { 'E', 1, 0 }, { 'S', 0, 1 }, { 'W', -1, 0 } };
    if xiv then
        theme.piece(dl, NAVI, cx - half, cy - half, cx + half, cy + half, nil, M.PART.ring);
        for _, l in ipairs(letters) do
            local lx, ly = turn(l[2], l[3], a);
            local w, h = theme.size(NAVI, M.PART[l[1]]);
            local px, py = cx + lx * (r + 6 * s), cy + ly * (r + 6 * s);
            local sc = (l[1] == 'N' and 0.95 or 0.75) * s;
            theme.piece(dl, NAVI, px - w * sc / 2, py - h * sc / 2, px + w * sc / 2, py + h * sc / 2,
                l[1] == 'N' and 0xFFFFFFFF or theme.u32({ 0.85, 0.85, 0.85 }), M.PART[l[1]]);
        end
        -- the sun by day, the moon by night, round the ring with the time (under the buttons)
        local sz = (isDay and 13 or 9) * s;
        theme.piece(dl, NAVI, sunX - sz, sunY - sz, sunX + sz, sunY + sz,
            isDay and 0xFFFFFFFF or theme.u32({ 0.78, 0.80, 0.95 }, 0.95), isDay and M.PART.sun or M.PART.moon);
        -- the weather where you are, in its socket
        local wsz = M.WEATHER_SIZE * s / 2;
        theme.piece(dl, NAVI, wxX - wsz, wxY - wsz, wxX + wsz, wxY + wsz, nil, M.PART.socket);
        local wx = weather.current();
        if wx then
            local isz = wsz * 0.80;
            theme.piece(dl, { ICONS, wx.icon }, wxX - isz, wxY - isz, wxX + isz, wxY + isz, nil, 1);
        end
        for _, b in ipairs(buttons) do
            local bs = b.b.size * s / 2;
            local lit = onButton == b or (b.b.key == 'lock' and m.lock);
            theme.piece(dl, NAVI, b.x - bs, b.y - bs, b.x + bs, b.y + bs,
                lit and 0xFFFFFFFF or theme.u32({ 0.80, 0.80, 0.80 }), b.b.part);
        end
    else
        dl:AddCircle({ cx, cy }, r + 1 * s, theme.u32(theme.C.gold), SEGMENTS, 3 * s);
        dl:AddCircle({ cx, cy }, r + 5 * s, theme.u32({ 0, 0, 0 }, 0.8), SEGMENTS, 2 * s);
        for _, l in ipairs(letters) do
            local lx, ly = turn(l[2], l[3], a);
            local px, py = cx + lx * (r + 1 * s), cy + ly * (r + 1 * s);
            dl:AddCircleFilled({ px, py }, 8 * s, theme.u32(theme.C.bgDark), 16);
            local tw, th = W.measure(l[1], 12, true);
            W.text(dl, px - tw / 2, py - th / 2, l[1], l[1] == 'N' and theme.C.bad or theme.C.accent, 12, true);
        end
    end
    if onButton then
        local tip = onButton.b.tip;
        if onButton.b.key == 'lock' then tip = tip .. (m.lock and '  (locked: north up)' or '  (turns with the camera)'); end
        W.tip({ { tip, theme.C.title, 13 } });
    elseif onWeather then
        local wx = weather.current();
        W.tip(wx and { { wx.name, theme.C.title, 13 }, wx.element and { wx.element .. ' weather', theme.C.dim, 12 } or nil }
            or { { 'Weather', theme.C.title, 13 }, { 'Shows at the next change, or when you zone.', theme.C.dim, 12 } });
    elseif onSun then
        W.tip({ { ('%02d:%02d  %s'):format(vh, vm, DAYS[vday]), DAY_COL[vday], 13 },
            { isDay and "Vana'diel time: day" or "Vana'diel time: night", theme.C.dim, 12 } });
    elseif hover then
        W.tip({ { ('Zoom: %d yalms'):format(math.floor(m.zoom + 0.5)), theme.C.title, 13 },
            { 'Wheel: zoom.  Right-click: what to show.', theme.C.dim, 12 } });
    end

    -- above: the zone on a soft dark band; below: where you are (X / Y), the time and day
    if m.info.zone then
        local okZ, name = pcall(M.zoneName, me.zone);
        if okZ and name and name ~= '' then
            local tw = W.measure(name, 15, true);
            local bx0, bx1 = cx - tw / 2 - 26 * s, cx + tw / 2 + 26 * s;
            dl:AddRectFilledMultiColor({ bx0, win.y }, { cx, win.y + 22 * s }, theme.u32({ 0, 0, 0 }, 0),
                theme.u32({ 0, 0, 0 }, 0.6), theme.u32({ 0, 0, 0 }, 0.6), theme.u32({ 0, 0, 0 }, 0));
            dl:AddRectFilledMultiColor({ cx, win.y }, { bx1, win.y + 22 * s }, theme.u32({ 0, 0, 0 }, 0.6),
                theme.u32({ 0, 0, 0 }, 0), theme.u32({ 0, 0, 0 }, 0), theme.u32({ 0, 0, 0 }, 0.6));
            W.textCentre(dl, cx, win.y + 2 * s, name, theme.C.title, 15, true, true);
        end
    end
    local y = cy + half + 2 * s;
    if m.info.grid and mx then
        local gx, gy = maps.coords(mx, my);
        local g = maps.grid(mx, my);
        M.coordsLine(dl, cx, y, gx, gy, g, s);
        y = y + 22 * s;
    end
    local parts = {};
    if m.info.vana then
        local h, mi, wd = M.vana();
        parts[#parts + 1] = { ('%02d:%02d'):format(h, mi), theme.C.title };
        parts[#parts + 1] = { DAYS[wd], DAY_COL[wd] };
    end
    if m.info.earth then parts[#parts + 1] = { os.date('%H:%M') .. ' Earth', theme.C.dim }; end
    if #parts > 0 then
        local widths, total = {}, 0;
        for i, p in ipairs(parts) do widths[i] = W.measure(p[1], 13, true); total = total + widths[i]; end
        local gap = 10 * s;
        total = total + gap * (#parts - 1);
        local x = cx - total / 2;
        for i, p in ipairs(parts) do W.text(dl, x, y, p[1], p[2], 13, true, true); x = x + widths[i] + gap; end
    end
end

M.ME = { 1.00, 0.90, 0.62, 1 };   -- your arrow: XIV's pale gold

---"X 6.4  Y 7.2  (F-7)" centred at cx, with XIV's X and Y letters when imported.
function M.coordsLine(dl, cx, y, gx, gy, grid, s)
    local xs, ys = ('%.1f'):format(gx), ('%.1f'):format(gy);
    local gs = grid and ('(' .. grid .. ')') or '';
    local glyph = theme.ready and theme.size(NAVI, M.PART.letterX) ~= nil;
    local gw = glyph and 18 * s or W.measure('X ', 14, true);
    local w1, w2, w3 = W.measure(xs, 14, true), W.measure(ys, 14, true), W.measure(gs, 12);
    local gap = 8 * s;
    local total = gw + w1 + gap + gw + w2 + (gs ~= '' and gap + w3 or 0);
    local x = cx - total / 2;
    local function letter(l, part)
        if glyph then
            theme.piece(dl, NAVI, x - 4 * s, y - 4 * s, x + 22 * s, y + 22 * s, nil, part);
        else
            W.text(dl, x, y, l, theme.C.accent, 14, true, true);
        end
        x = x + gw;
    end
    letter('X', M.PART.letterX);
    W.text(dl, x, y, xs, theme.C.title, 14, true, true); x = x + w1 + gap;
    letter('Y', M.PART.letterY);
    W.text(dl, x, y, ys, theme.C.title, 14, true, true); x = x + w2 + gap;
    if gs ~= '' then W.text(dl, x, y + 2 * s, gs, theme.C.dim, 12, false, true); end
end

M.byKey = {};
for _, k in ipairs(M.KINDS) do M.byKey[k.key] = k; end

function M.def()
    return { id = 'minimap', label = 'Minimap', hud = true, w = M.W, h = M.H, x = 0.985, anchorX = 1, y = 0.03, draw = M.draw };
end

return M;
