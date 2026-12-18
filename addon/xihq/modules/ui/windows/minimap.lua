--[[
* XIHQ - a minimap in FFXIV's manner, in place of the game's compass (and the Minimap plugin): the zone's
* own map in a ring, turning with the camera (or north up, locked), you in the middle with the way the
* camera looks, dots for your party, alliance, other players, NPCs and enemies (each can be turned off),
* your target ringed, and under it the zone, where you are (X / Y and the grid square), Vana'diel time and
* day, and Earth time. With FFXIV's pieces imported it wears XIV's ring, letters, camera cone and buttons
* (zoom in / out, the cog: lock / unlock the compass), the weather where you are in its socket, a sun going
* round the ring with Vana'diel's time, and XIV's blue arrow for you; without them a drawn ring.
*
* Wide Scan's list (modules/ui/widescan) shows as dots in the game's colours (enemies red, NPCs green, players
* blue) for a while after a scan (as long as its window is open), what is tracked ringed, at the edge when far.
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
    { key = 'scan',     label = 'Wide Scan results', col = { 1.00, 0.86, 0.40, 1 } },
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
M.W, M.H = 290, 330;   -- the ring with the sun's way round it, and the lines under it
M.ZOOM_MIN, M.ZOOM_MAX = 25, 400;   -- yalms from the middle to the ring

-- Seams for tests.
M.now = os.time;
M.mm = function () return AshitaCore:GetMemoryManager(); end
M.zoneName = function (id) return AshitaCore:GetResourceManager():GetString('zones.names', id) or ''; end
M.cameraView = function () return nil; end   -- set by XIHQ: the way the camera looks (radians, X/Y), or nil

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
        target = t and require('lib.gametarget').target(t) or 0,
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
-- one point kept for draws that take one (ImGui copies it); colours and letters that never change
local PT = { 0, 0 };
local function pt(x, y) PT[1], PT[2] = x, y; return PT; end
local BLACK, WHITE, UNLIT = { 0, 0, 0 }, { 1, 1, 1 }, { 0.88, 0.88, 0.88 };
local LETTERS = { { 'N', 0, -1 }, { 'E', 1, 0 }, { 'S', 0, 1 }, { 'W', -1, 0 } };
-- the circle's corners, worked out once: COS[i], SIN[i] at i / SEGMENTS of the way round
local COS, SIN = {}, {};
for i = 0, SEGMENTS do
    local t = i / SEGMENTS * math.pi * 2;
    COS[i], SIN[i] = math.cos(t), math.sin(t);
end
-- the fan's points, kept (ImGui copies them as each quad is drawn): nothing made a frame
local CEN, CUV = { 0, 0 }, { 0, 0 };
local PA, PB, UA, UB = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 };
local uc, us, umx, umy, uk, usize = 1, 0, 0, 0, 1, 1;
-- a screen offset's place on the map, worked back through the turn, into out
local function uv(out, sx, sy)
    local ux, uy = sx * uc - sy * us, sx * us + sy * uc;
    out[1], out[2] = (umx + ux / uk) / usize, (umy + uy / uk) / usize;
end

local function drawMap(dl, tex, cx, cy, r, mx, my, k, a)
    -- a fan of triangles over the circle, each corner's place on the map worked back through the turn
    uc, us, umx, umy, uk, usize = math.cos(-a), math.sin(-a), mx, my, k, maps.MAP_SIZE;
    CEN[1], CEN[2] = cx, cy;
    uv(CUV, 0, 0);
    local p0, p1, puv, nuv = PA, PB, UA, UB;
    p0[1], p0[2] = cx + r, cy;
    uv(puv, r, 0);
    local ptr = tex.ptr;
    for i = 1, SEGMENTS do
        local nx, ny = COS[i] * r, SIN[i] * r;
        uv(nuv, nx, ny);
        p1[1], p1[2] = cx + nx, cy + ny;
        dl:AddImageQuad(ptr, CEN, p0, p1, p1, CUV, puv, nuv, nuv, 0xFFFFFFFF);
        p0, p1, puv, nuv = p1, p0, nuv, puv;
    end
end

local function arrow(dl, cx, cy, ang, size, col, s)
    -- XIV's arrowhead, drawn: solid, notched at the back, lit on one side, a dark edge and a soft shadow
    -- under it so it reads on the parchment. Pointing along ang (screen radians, 0 = right); col: the fill.
    local function at(d, off, dx, dy)
        return { cx + math.cos(ang + off) * d + (dx or 0), cy + math.sin(ang + off) * d + (dy or 0) };
    end
    local sh = 1.2 * s;
    dl:AddTriangleFilled(at(size, 0, sh, sh), at(size * 0.85, 2.45, sh, sh), at(size * 0.3, math.pi, sh, sh),
        theme.u32({ 0, 0, 0 }, 0.35));
    dl:AddTriangleFilled(at(size, 0, sh, sh), at(size * 0.3, math.pi, sh, sh), at(size * 0.85, -2.45, sh, sh),
        theme.u32({ 0, 0, 0 }, 0.35));
    local tip, l, back, r = at(size, 0), at(size * 0.85, 2.45), at(size * 0.3, math.pi), at(size * 0.85, -2.45);
    local lit = { math.min(1, col[1] + 0.12), math.min(1, col[2] + 0.16), math.min(1, col[3] + 0.30), 1 };
    dl:AddTriangleFilled(tip, l, back, theme.u32(lit));
    dl:AddTriangleFilled(tip, back, r, theme.u32(col));
    local edge = theme.u32(M.ME_EDGE);
    dl:AddLine(tip, l, edge, 1.5 * s);
    dl:AddLine(l, back, edge, 1.5 * s);
    dl:AddLine(back, r, edge, 1.5 * s);
    dl:AddLine(r, tip, edge, 1.5 * s);
end

M.arrow = arrow;

---You, at x, y facing ang (screen radians, 0 = right): XIV's blue arrow when imported, else a drawn gold one.
function M.meMark(dl, x, y, ang, size, s)
    if theme.pieceAt(dl, { ICONS, ME_ICON }, 1, x, y, 16, 16, size / 16, ang + math.pi / 2) then return; end
    arrow(dl, x, y, ang, size * 1.1, M.ME, s);
end

---How strong XIV's camera cone is at a fraction t of its length (0 at you, 1 at its end), and how much its
---sides soften at off radians in from its edge: worked out from XIV's own cone (a quarter circle, brightest
---by you, fading out over its last third).
function M.coneAlpha(t, off)
    local a;
    if t < 0.06 then a = 0.30 + (0.58 - 0.30) * t / 0.06;
    elseif t <= 0.7 then a = 0.60 - 0.30 * t;
    else a = 0.39 * (1 - math.min(1, (t - 0.7) / 0.3)) ^ 1.4; end
    local side = math.min(1, off / 0.38);
    return a * (0.55 + 0.45 * side * side * (3 - 2 * side));
end

M.CONE_WIDTH = math.pi / 2;
local CONE_RINGS, CONE_STEPS = 12, 12;

---The camera's cone drawn (no XIV pieces): a soft white quarter circle from x, y the way look points
---(screen radians), len long; alpha scales it (XIV's piece is drawn at 0.8 - 0.85).
function M.cone(dl, x, y, look, len, alpha)
    local half = M.CONE_WIDTH / 2;
    local function at(d, th) return { x + math.cos(th) * d, y + math.sin(th) * d }; end
    for i = 1, CONE_RINGS do
        local d0, d1 = len * (i - 1) / CONE_RINGS, len * i / CONE_RINGS;
        local t = (i - 0.5) / CONE_RINGS;
        for j = 1, CONE_STEPS do
            local th0 = look - half + M.CONE_WIDTH * (j - 1) / CONE_STEPS;
            local th1 = look - half + M.CONE_WIDTH * j / CONE_STEPS;
            local mid = (th0 + th1) / 2;
            local a = M.coneAlpha(t, half - math.abs(mid - look)) * alpha;
            if a > 0.004 then
                local col = theme.u32({ 1, 1, 1 }, a);
                if i == 1 then
                    dl:AddTriangleFilled({ x, y }, at(d1, th0), at(d1, th1), col);
                else
                    dl:AddQuadFilled(at(d0, th0), at(d1, th0), at(d1, th1), at(d0, th1), col);
                end
            end
        end
    end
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
    items[#items + 1] = { 'Open Wide Scan', function () require('modules.ui.windows.widescan').open(); end };
    return items;
end
M.menuItems = menuItems;

-- FFXIV's minimap pieces (imported): the ring, its letters, the camera's cone, the buttons on the ring
local NAVI = { 'NaviMap', 3 };
M.PART = { ring = 1, sun = 3, socket = 5, letterX = 6, letterY = 7, N = 8, W = 9, E = 10, S = 11, cog = 12,
    minus = 14, plus = 15, cone = 17, edge = { party = 21, alliance = 20, marker = 25 } };
M.RING_HOLE = 73 / 88;   -- the map's radius, of the ring piece's half size
M.RING_MID = { 86.75, 85.5 };   -- the middle of the ring piece's hole (a little up and left of the piece's)
local CONE_APEX, CONE_DIR = { 18, 78 }, -math.pi / 4;   -- where the cone piece's point is, and the way it opens

-- Each piece's size, and where its visible part is: its middle (x, y) and height, in the piece's 100%
-- pixels. Pieces are placed by that middle; the drawn look uses the same numbers.
M.PIECE = {
    [3]  = { w = 36, h = 36, x = 17.75, y = 17,    vh = 27 },     -- sun
    [5]  = { w = 36, h = 36, x = 18,    y = 17.25, vh = 29 },     -- the weather's globe
    [8]  = { w = 32, h = 32, x = 15.25, y = 14,    vh = 20 },     -- N
    [9]  = { w = 32, h = 32, x = 16.5,  y = 15.25, vh = 17.5 },   -- W
    [10] = { w = 20, h = 32, x = 10.25, y = 16,    vh = 14 },     -- E
    [11] = { w = 20, h = 32, x = 9.5,   y = 16,    vh = 14 },     -- S
    [12] = { w = 32, h = 32, x = 15.5,  y = 13.75, vh = 19.5 },   -- cog
    [14] = { w = 28, h = 28, x = 14,    y = 11,    vh = 16 },     -- minus
    [15] = { w = 28, h = 28, x = 14,    y = 11,    vh = 16 },     -- plus
};

-- Where things sit round the ring: angle (screen radians, clockwise from east), distance from the middle
-- (d: shares of H, the ring piece's half size) and scale (k: of the ring's own scale).
M.LETTER_D, M.LETTER_H = 0.95, 20;    -- the four letters: one distance, one height (the N's)
M.N_TINT = { 1.00, 0.42, 0.26 };      -- the gold N in red
M.SUN_D = 1.035;                      -- the sun or moon, just outside the ring and behind it
M.WEATHER = { ang = math.rad(-43), d = 1.10, k = 1 };   -- the globe, upper right
M.BUTTONS = {
    { key = 'plus',  part = 15, ang = math.rad(-12.5), d = 0.973, k = 1,    tip = 'Zoom in' },
    { key = 'minus', part = 14, ang = math.rad(12.5),  d = 0.973, k = 1,    tip = 'Zoom out' },
    { key = 'lock',  part = 12, ang = math.rad(27.4),  d = 1.044, k = 1.15, tip = 'Lock/unlock minimap compass.' },
};
M.TOP, M.COORDS_D = 1.2, 1.15;   -- the ring's middle below the box's top, and the X / Y line's middle below it (H)
M.COORD_SIZE, M.DECIMAL_SIZE = 17, 12;

---Where everything round the ring goes for a ring at cx, cy whose piece is half wide: { k (screen pixels a
---piece pixel), buttons = { { b, x, y, d (visible size) } }, wx, wy, wd (the globe), coordsY }.
function M.layout(cx, cy, half)
    local k = half / 88;
    local function at(ang, d) return cx + math.cos(ang) * d * half, cy + math.sin(ang) * d * half; end
    local out = { k = k, buttons = {} };
    for _, b in ipairs(M.BUTTONS) do
        local x, y = at(b.ang, b.d);
        out.buttons[#out.buttons + 1] = { b = b, x = x, y = y, d = M.PIECE[b.part].vh * b.k * k };
    end
    out.wx, out.wy = at(M.WEATHER.ang, M.WEATHER.d);
    out.wd = M.PIECE[M.PART.socket].vh * M.WEATHER.k * k;
    out.coordsY = cy + M.COORDS_D * half;
    return out;
end

---A ring piece with its visible middle on x, y, at sc screen pixels a piece pixel. False when not imported.
local function placed(dl, part, x, y, sc, col)
    local p = M.PIECE[part];
    local w, h = theme.size(NAVI, part);
    if not w then return false; end
    local x0, y0 = x - p.x * sc, y - p.y * sc;
    return theme.piece(dl, NAVI, x0, y0, x0 + w * sc, y0 + h * sc, col, part);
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

---Wide Scan on the ring: the list's dots while it is fresh, the one picked in its window ringed white, the one
---tracked ringed gold (a chevron at the edge when beyond it). place(x, y): screen offset and its distance.
function M.scanDots(dl, place, cx, cy, r, edge, s)
    local ws = require('modules.ui.widescan');
    local win = package.loaded['modules.ui.windows.widescan'];
    local open = win and win.isOpen() or false;
    local pick = open and win.V.pick or nil;
    if ws.fresh(open) then
        for _, e in pairs(ws.list) do
            if e.x then
                local sx, sy, dist = place(e.x, e.y);
                if dist <= edge then
                    dl:AddCircleFilled(pt(cx + sx, cy + sy), 3.6 * s, theme.u32(BLACK, 0.75), 10);
                    dl:AddCircleFilled(pt(cx + sx, cy + sy), 2.6 * s, theme.u32(ws.COL[e.kind]), 10);
                    if e.index == pick then dl:AddCircle(pt(cx + sx, cy + sy), 6 * s, theme.u32(WHITE, 0.95), 14, 1.6 * s); end
                end
            end
        end
    end
    local t = ws.track;
    if t and t.x then
        local sx, sy, dist = place(t.x, t.y);
        if dist > edge then
            edgeMark(dl, cx + sx / dist * (r - 7 * s), cy + sy / dist * (r - 7 * s), math.atan2(sy, sx),
                M.PART.edge.marker, ws.TRACK_COL, s);
        else
            dl:AddCircleFilled(pt(cx + sx, cy + sy), 3.6 * s, theme.u32(ws.COL[t.kind] or ws.TRACK_COL), 10);
            dl:AddCircle(pt(cx + sx, cy + sy), 7 * s, theme.u32(ws.TRACK_COL), 16, 2 * s);
        end
    end
end

-- The drawn look's pieces (nothing imported), the same sizes and places.
local N_RED = { 0.92, 0.34, 0.22, 1 };

---The weather as a symbol (the classic look, and the XIV look where its import lacks the icon), in a circle d
---across at x, y: XI's element icon, two of them for the double weathers; Clear, Sunshine, Clouds and Fog
---(no element) drawn.
function M.weatherGlyph(dl, x, y, d, wx, s)
    if not wx then return; end
    local elements = require('modules.ui.elements');
    if wx.element then
        if wx.id % 2 == 1 then
            local sz, o = d * 0.5, d * 0.13;
            elements.draw(dl, x - o - sz / 2, y - o - sz / 2, sz, wx.element);
            elements.draw(dl, x + o - sz / 2, y + o - sz / 2, sz, wx.element);
        else
            local sz = d * 0.62;
            elements.draw(dl, x - sz / 2, y - sz / 2, sz, wx.element);
        end
        return;
    end
    local edge = theme.u32({ 0, 0, 0 }, 0.55);
    if wx.id == 0 or wx.id == 1 then
        -- Clear: the sun; Sunshine: the sun with its rays
        local sun = theme.u32({ 1.00, 0.82, 0.36 });
        local sr = d * (wx.id == 1 and 0.16 or 0.2);
        if wx.id == 1 then
            for i = 0, 7 do
                local an = i * math.pi / 4;
                dl:AddLine({ x + math.cos(an) * d * 0.23, y + math.sin(an) * d * 0.23 },
                    { x + math.cos(an) * d * 0.34, y + math.sin(an) * d * 0.34 }, sun, 2 * s);
            end
        end
        dl:AddCircleFilled({ x, y }, sr, sun, 20);
        dl:AddCircle({ x, y }, sr, edge, 20, 1 * s);
    elseif wx.id == 2 then
        -- Clouds: a grey cloud
        local c = theme.u32({ 0.80, 0.82, 0.86 });
        for _, p in ipairs({ { -0.12, 0.04, 0.12 }, { 0.0, -0.05, 0.16 }, { 0.13, 0.04, 0.12 } }) do
            dl:AddCircleFilled({ x + p[1] * d, y + p[2] * d }, p[3] * d, c, 16);
        end
        dl:AddRectFilled({ x - 0.12 * d, y + 0.02 * d }, { x + 0.13 * d, y + 0.16 * d }, c);
    else
        -- Fog: three grey banks
        local c = theme.u32({ 0.78, 0.80, 0.84 });
        for i = -1, 1 do
            local w = d * (0.26 - math.abs(i) * 0.05);
            dl:AddLine({ x - w, y + i * d * 0.13 }, { x + w, y + i * d * 0.13 }, c, d * 0.07);
        end
    end
end

---The weather's socket in the classic look: a dark disc in a gold ring, the weather's symbol in it.
function M.weatherSocket(dl, x, y, d, wx, s)
    dl:AddCircleFilled({ x, y }, d / 2, theme.u32({ 0.10, 0.08, 0.06 }, 0.92), 24);
    dl:AddCircle({ x, y }, d / 2, theme.u32(theme.C.gold), 24, 1.5 * s);
    M.weatherGlyph(dl, x, y, d * 0.9, wx, s);
end

local function drawnButton(dl, key, x, y, d, lit)
    local s = theme.s or 1;
    local h = d / 2;
    if key == 'lock' then
        theme.gearButton(dl, x - h, y - h, x + h, y + h, lit);
        return;
    end
    dl:AddRectFilled({ x - h, y - h }, { x + h, y + h }, theme.u32(lit and { 0.86, 0.70, 0.44 } or { 0.70, 0.56, 0.34 }), 4 * s);
    dl:AddRect({ x - h, y - h }, { x + h, y + h }, theme.u32({ 0, 0, 0 }, 0.6), 4 * s, 0, 1 * s);
    local c, t, l = theme.u32({ 0.16, 0.12, 0.08 }), 2.5 * s, h * 0.55;
    dl:AddLine({ x - l, y }, { x + l, y }, c, t);
    if key == 'plus' then dl:AddLine({ x, y - l }, { x, y + l }, c, t); end
end

-- The lines under the ring, kept: their tables filled again each frame, their words made only when they change.
local LINE_A, LINE_B = {}, {};
local function piece(line, n, text, col)
    n = n + 1;
    local p = line[n];
    if not p then p = {}; line[n] = p; end
    p[1], p[2] = text, col;
    return n;
end
local gridAt = {};
local function gridText(mx, my)
    local c, r = math.floor((mx - 16) / 32), math.floor((my - 16) / 32);
    if gridAt.c ~= c or gridAt.r ~= r then gridAt.c, gridAt.r, gridAt.t = c, r, '(' .. maps.grid(mx, my) .. ')'; end
    return gridAt.t;
end
local clockAt = {};
local function clockText(h, mi)
    if clockAt.h ~= h or clockAt.mi ~= mi then clockAt.h, clockAt.mi, clockAt.t = h, mi, ('%02d:%02d'):format(h, mi); end
    return clockAt.t;
end
local earthAt = {};
local function earthText()
    local min = math.floor(os.time() / 60);   -- (a new line each minute: no string made between)
    if earthAt.min ~= min then earthAt.min, earthAt.t = min, os.date('%H:%M') .. ' Earth'; end
    return earthAt.t;
end

function M.draw(win)
    local s, dl = win.s, win.dl;
    local m = M.settings();
    local me = M.here();
    if not me then return; end
    local t = os.clock();
    local r = M.RADIUS * s;
    local xiv = theme.ready and theme.size(NAVI, M.PART.ring) ~= nil;
    local half = r / M.RING_HOLE;   -- the ring's box, half
    local cx, cy = win.x + win.w / 2, win.y + M.TOP * half;
    local lay = M.layout(cx, cy, half);
    local k = lay.k;

    -- input: the ring's box is one button (wheel zooms, right-click opens the menu, its buttons)
    imgui.SetCursorScreenPos({ cx - half, cy - half });
    imgui.InvisibleButton('##xihq_minimap', { math.max(1, half * 2), math.max(1, half * 2) });
    W.navLast('##xihq_minimap');   -- (the pad's HUD focus: one element; X its menu)
    local hover = imgui.IsItemHovered();
    local mxs, mys = imgui.GetMousePos();
    local function near(px, py, d) return hover and (mxs - px) ^ 2 + (mys - py) ^ 2 <= (d / 2) ^ 2; end
    local onButton;
    for _, b in ipairs(lay.buttons) do
        if near(b.x, b.y, b.d) then onButton = b; end
    end
    local vh, vm, vday = M.vana();
    local sunAng, isDay = M.sunAt(vh, vm);
    local sunX, sunY = cx + math.cos(sunAng) * M.SUN_D * half, cy + math.sin(sunAng) * M.SUN_D * half;
    local sunD = M.PIECE[M.PART.sun].vh * k;
    local onSun = not onButton and near(sunX, sunY, sunD);
    local onWeather = not onButton and not onSun and near(lay.wx, lay.wy, lay.wd);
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

    -- the sun (or the moon at night) round the ring with Vana'diel's time, behind the ring
    local sunCol = isDay and 0xFFFFFFFF or theme.u32({ 0.72, 0.78, 0.96 });
    if not (xiv and placed(dl, M.PART.sun, sunX, sunY, k, sunCol)) then
        dl:AddCircleFilled({ sunX, sunY }, sunD * 0.4, theme.u32(isDay and { 1.00, 0.80, 0.40 } or { 0.80, 0.84, 0.95 }), 20);
        dl:AddCircle({ sunX, sunY }, sunD * 0.4, theme.u32({ 0, 0, 0 }, 0.6), 20, 1.5 * s);
    end

    -- the back, the map
    dl:AddCircleFilled(pt(cx, cy), r + 2 * s, theme.u32(theme.C.bgDark, 0.92), SEGMENTS);
    local mx, my, mk;
    if row then
        mx, my = maps.toMap(row, me.x, me.y);
        mk = r / (m.zoom * maps.pixelsPerYalm(row));   -- screen pixels a map pixel
        local tex = maps.picture(maps.fileId(row));
        if tex then drawMap(dl, tex, cx, cy, r, mx, my, mk, a); end
    else
        W.textCentre(dl, cx, cy - 8 * s, 'No map', theme.C.dim, 14);
    end
    -- a soft shade inside the ring's edge, as XIV's
    for i = 1, 4 do
        dl:AddCircle(pt(cx, cy), r - (i - 1) * 2.5 * s, theme.u32(BLACK, 0.22 - i * 0.045), SEGMENTS, 2.5 * s);
    end

    -- the way the camera looks: XIV's cone from you (up, or turned when north is kept up)
    local look = (view and m.lock) and (-view) or (-math.pi / 2);
    if view then
        local coneK = r * 0.62 / 78;
        if not theme.pieceAt(dl, NAVI, M.PART.cone, cx, cy, CONE_APEX[1], CONE_APEX[2], coneK, look - CONE_DIR,
                theme.u32(WHITE, 0.85)) then
            M.cone(dl, cx, cy, look, r * 0.62, 0.85);
        end
    end

    -- dots
    if mk then
        local dots = M.dots(t);
        local edge = r - 5 * s;
        local function place(x, y)
            local ex, ey = maps.toMap(row, x, y);
            local sx, sy = turn((ex - mx) * mk, (ey - my) * mk, a);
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
                    dl:AddCircleFilled(pt(cx + sx, cy + sy), rad + 1.2 * s,
                        theme.u32(keep and WHITE or BLACK, keep and 0.9 or 0.7), 12);
                    dl:AddCircleFilled(pt(cx + sx, cy + sy), rad, theme.u32(col), 12);
                end
            end
            if d.index == me.target then targetDot = d; end
        end
        if m.show.scan then M.scanDots(dl, place, cx, cy, r, edge, s); end
        if m.show.target and targetDot then
            local sx, sy, dist = place(targetDot.x, targetDot.y);
            if dist > edge then sx, sy = sx / dist * edge, sy / dist * edge; end
            dl:AddCircle(pt(cx + sx, cy + sy), 7 * s, theme.u32(M.byKey.target.col), 16, 2 * s);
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

    -- the ring, its letters (upright, where the compass points are, all one height, N in red) and its buttons
    local letters = LETTERS;
    if xiv then
        local rx, ry = cx - M.RING_MID[1] * k, cy - M.RING_MID[2] * k;   -- its hole on the map
        theme.piece(dl, NAVI, rx, ry, rx + 176 * k, ry + 176 * k, nil, M.PART.ring);
        for _, l in ipairs(letters) do
            local lx, ly = turn(l[2], l[3], a);
            local part = M.PART[l[1]];
            placed(dl, part, cx + lx * M.LETTER_D * half, cy + ly * M.LETTER_D * half, M.LETTER_H / M.PIECE[part].vh * k,
                l[1] == 'N' and theme.u32(M.N_TINT) or 0xFFFFFFFF);
        end
        -- the weather where you are, in its globe
        placed(dl, M.PART.socket, lay.wx, lay.wy, M.WEATHER.k * k);
        local wx = weather.current();
        if wx then
            local isz = lay.wd / 2 * 0.85;
            if not theme.piece(dl, { ICONS, wx.icon }, lay.wx - isz, lay.wy - isz, lay.wx + isz, lay.wy + isz, nil, 1) then
                M.weatherGlyph(dl, lay.wx, lay.wy, isz * 2, wx, s);
            end
        end
    else
        local band = half * 0.9 - r;
        dl:AddCircle({ cx, cy }, r + band / 2, theme.u32({ 0.10, 0.08, 0.06 }, 0.85), SEGMENTS, band);
        dl:AddCircle({ cx, cy }, r + 1 * s, theme.u32(theme.C.gold), SEGMENTS, 2.5 * s);
        dl:AddCircle({ cx, cy }, half * 0.9, theme.u32(theme.C.gold), SEGMENTS, 1.5 * s);
        for _, l in ipairs(letters) do
            local lx, ly = turn(l[2], l[3], a);
            local px, py = cx + lx * M.LETTER_D * half, cy + ly * M.LETTER_D * half;
            local tw, th = W.measure(l[1], M.LETTER_FONT, 'label');
            W.text(dl, px - tw / 2, py - th / 2, l[1], l[1] == 'N' and N_RED or theme.C.accent, M.LETTER_FONT, 'label');
        end
        M.weatherSocket(dl, lay.wx, lay.wy, lay.wd * 0.8, weather.current(), s);
    end
    for _, b in ipairs(lay.buttons) do
        local lit = onButton == b or (b.b.key == 'lock' and m.lock);
        if not (xiv and placed(dl, b.b.part, b.x, b.y, b.b.k * k, lit and 0xFFFFFFFF or theme.u32(UNLIT))) then
            drawnButton(dl, b.b.key, b.x, b.y, b.d, lit);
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

    -- under the ring: X / Y, then the zone and grid square, then the time and day
    local y = lay.coordsY;
    if mx then
        local gx, gy = maps.coords(mx, my);
        y = M.coordsLine(dl, cx, y, gx, gy);
    else
        y = y + 10 * s;
    end
    y = y + 2 * s;
    local place, n = LINE_A, 0;
    if m.info.zone then
        local okZ, name = pcall(M.zoneName, me.zone);
        if okZ and name and name ~= '' then n = piece(place, n, name, theme.C.title); end
    end
    if m.info.grid and mx then n = piece(place, n, gridText(mx, my), theme.C.dim); end
    for i = n + 1, #place do place[i] = nil; end
    y = M.centredLine(dl, cx, y, place, 13, s);
    local parts = LINE_B;
    n = 0;
    if m.info.vana then
        local h, mi, wd = M.vana();
        n = piece(parts, n, clockText(h, mi), theme.C.title);
        n = piece(parts, n, DAYS[wd], DAY_COL[wd]);
    end
    if m.info.earth then n = piece(parts, n, earthText(), theme.C.dim); end
    for i = n + 1, #parts do parts[i] = nil; end
    M.centredLine(dl, cx, y, parts, 13, s);
end

M.LETTER_FONT = 26;   -- the drawn look's letters

local lineWidths = {};
---Pieces of text in a row centred at cx, from y; returns the next line's y (y when empty).
function M.centredLine(dl, cx, y, parts, size, s)
    if #parts == 0 then return y; end
    local widths, total, lh = lineWidths, 0, 0;
    for i, p in ipairs(parts) do
        local w, h = W.measure(p[1], size, true);
        widths[i], total, lh = w, total + w, math.max(lh, h or 0);
    end
    local gap = 8 * s;
    total = total + gap * (#parts - 1);
    local x = cx - total / 2;
    for i, p in ipairs(parts) do W.text(dl, x, y, p[1], p[2], size, true, true); x = x + widths[i] + gap; end
    return y + lh + 1 * s;
end

M.ME = { 0.96, 0.74, 0.20, 1 };   -- your arrow, drawn: XIV's gold
M.ME_EDGE = { 0.22, 0.13, 0.04, 0.95 };   -- and its dark edge

---"X: 11.3 Y: 11.9" as pieces: { text, small } (small: the decimals).
function M.coordParts(gx, gy)
    local function num(v)
        local str = ('%.1f'):format(v);
        local whole, dec = str:match('^(%-?%d+)(%.%d)$');
        return whole or str, dec or '';
    end
    local xw, xd = num(gx);
    local yw, yd = num(gy);
    return { { 'X: ' }, { xw }, { xd, true }, { ' Y: ' }, { yw }, { yd, true } };
end

---X / Y centred at cx with its middle at y, the decimals smaller; returns the y under it.
local coordAt, coordWidths = {}, {};
function M.coordsLine(dl, cx, y, gx, gy)
    if coordAt.x ~= gx or coordAt.y ~= gy then coordAt.x, coordAt.y, coordAt.parts = gx, gy, M.coordParts(gx, gy); end
    local parts = coordAt.parts;
    local big, small = M.COORD_SIZE, M.DECIMAL_SIZE;
    local _, hb = W.measure('X', big, true);
    local _, hs = W.measure('1', small, true);
    hb, hs = hb or 0, hs or 0;
    local widths, total = coordWidths, 0;
    for i, p in ipairs(parts) do
        widths[i] = W.measure(p[1], p[2] and small or big, true);
        total = total + widths[i];
    end
    local top = y - hb / 2;
    local x = cx - total / 2;
    for i, p in ipairs(parts) do
        -- the decimals on the same baseline (about 0.8 of a line down)
        local py = p[2] and top + (hb - hs) * 0.8 or top;
        W.text(dl, x, py, p[1], theme.C.title, p[2] and small or big, true, true);
        x = x + widths[i];
    end
    return top + hb;
end

M.byKey = {};
for _, k in ipairs(M.KINDS) do M.byKey[k.key] = k; end

function M.def()
    return { id = 'minimap', label = 'Minimap', hud = true, w = M.W, h = M.H, x = 0.995, anchorX = 1, y = 0.04, draw = M.draw };
end

return M;
