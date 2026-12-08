--[[
* XIHQ - a Home Point's map while its "Teleport where?(Zone)" choice is asked: the zone's map beside XIHQ's
* choice box, on the Home Point of the row you're on (under the mouse, or moved to with Up / Down), the
* zone's other Home Points in the list as small dots. The game shows its own map there; XIHQ hides it while
* its box asks (modules/ui/windows/talk M.MAP).
*
* Which Home Point: the zone named in the question's brackets and the row's "Home Point #n", found in
* lib/homepoints (the server's list).
--]]

local imgui  = require('imgui');
local theme  = require('modules.ui.theme');
local W      = require('modules.ui.widgets');
local maps   = require('lib.maps');
local hps    = require('lib.homepoints');
local choice = require('modules.ui.windows.choice');
local area   = require('modules.ui.windows.areamap');

local M = {};

M.SIZE = 440;       -- the map's square (1080p)
M.ZOOM = 1.6;       -- the map's zoom on the Home Point
M.GAP = 24;         -- between the choice box and the map
M.GOLD = { 1.00, 0.78, 0.30 };
M.zoneName = function (id)
    local ok, n = pcall(function () return AshitaCore:GetResourceManager():GetString('zones.names', id); end);
    return (ok and n and n ~= '') and n or nil;
end

local function norm(s) return (s or ''):lower():gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', ''); end

---The zone a question names in brackets ("Teleport where?(Windurst Woods)"), among the Home Points' zones.
function M.zoneOf(question)
    local name = question and question:match('%(([^()]+)%)');
    if not name then return nil; end
    name = norm(name);
    local seen = {};
    for _, h in pairs(hps.LIST) do
        if not seen[h.zone] then
            seen[h.zone] = true;
            if norm(M.zoneName(h.zone)) == name then return h.zone; end
        end
    end
    return nil;
end

---A row's Home Point number ("Home Point #2"), or nil.
function M.number(label)
    return tonumber(label and label:match('Home Point%s*#%s*(%d+)'));
end

---The row you're on: under the mouse (until a key moves the cursor), else the game's cursor.
function M.rowOn(c, q)
    if not q.keyed and not q.chosen and c.rows then
        local mx, my = imgui.GetMousePos();
        for pos, r in ipairs(c.rows) do
            if mx >= r[1] and mx <= r[3] and my >= r[2] and my <= r[4] then return pos; end
        end
    end
    return q.cursor;
end

---What to show for the open choice: { zone, hp, others = { hp... }, n } or nil.
function M.target(q, pos)
    if not q or q.server or q.chosen or not q.list then return nil; end
    local zone = M.zoneOf(q.question);
    if not zone then return nil; end
    local it = q.list[pos];
    local n = it and M.number(it[1]);
    local hp = n and hps.find(zone, n);
    if not hp then return nil; end
    local others = {};
    for p, o in ipairs(q.list) do
        local m = p ~= pos and M.number(o[1]);
        local h = m and hps.find(zone, m);
        if h then others[#others + 1] = h; end
    end
    return { zone = zone, hp = hp, others = others, n = n };
end

---The zone's map a point is on (its first one with the point inside), or its first.
function M.rowFor(zone, x, y)
    local floors = area.floors(zone);
    for _, r in ipairs(floors) do
        local mx, my = maps.toMap(r, x, y);
        if mx >= 0 and mx <= maps.MAP_SIZE and my >= 0 and my <= maps.MAP_SIZE then return r; end
    end
    return floors[1];
end

---Where the map goes: beside the choice box (right, else left), kept on the screen.
function M.place(box, sw, sh, size, s)
    local x = box[3] + M.GAP * s;
    if x + size > sw - 12 * s then x = box[1] - M.GAP * s - size; end
    x = math.max(12 * s, math.min(x, sw - size - 12 * s));
    local y = math.max(12 * s, math.min((box[2] + box[4]) / 2 - size / 2, sh - size - 12 * s));
    return x, y;
end

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration or 0, ImGuiWindowFlags_NoBackground or 0,
    ImGuiWindowFlags_NoSavedSettings or 0, ImGuiWindowFlags_NoMove or 0, ImGuiWindowFlags_NoInputs or 0,
    ImGuiWindowFlags_NoFocusOnAppearing or 0);

-- the frame's map inside (area map's chrome): left, top, right, bottom
local INSET = { 10, 27, 11, 13 };

---Draws the map of the Home Point the choice is on (nothing when it isn't on one).
function M.draw()
    M.shown = nil;
    local q, box = choice.q, choice.box;
    if not q or not box then return; end
    local t = M.target(q, M.rowOn(choice, q));
    if not t then return; end
    local row = M.rowFor(t.zone, t.hp.x, t.hp.y);
    if not row then return; end
    local s = theme.s or 1;
    local io = imgui.GetIO();
    local size = math.min(M.SIZE * s, io.DisplaySize.y * 0.6);
    local x0, y0 = M.place(box, io.DisplaySize.x, io.DisplaySize.y, size, s);
    local x1, y1 = x0 + size, y0 + size;
    M.shown = { zone = t.zone, n = t.n, map = row.map, at = { x0, y0, x1, y1 } };

    imgui.SetNextWindowPos({ x0, y0 }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ size, size }, ImGuiCond_Always);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, 0);
    local began = imgui.Begin('###xihq_hpmap', { true }, FLAGS);
    local ok, err = pcall(function ()
        if not began then return; end
        local dl = imgui.GetWindowDrawList();
        local ax0, ay0, ax1, ay1 = x0 + INSET[1] * s, y0 + INSET[2] * s, x1 - INSET[3] * s, y1 - INSET[4] * s;
        local framed = theme.nineOf(dl, { 'AreaMap', 6 }, area.PART.frame, x0, y0, x1, y1, area.FRAME_EDGES, s);
        if not framed then
            dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32(theme.C.bgDark, 0.92), 6 * s);
            dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32(theme.C.line), 6 * s, 0, 1 * s);
        end
        dl:AddRectFilled({ ax0, ay0 }, { ax1, ay1 }, theme.u32(theme.C.bgDark, 0.95));
        -- the map, on the Home Point (kept inside the map's edges)
        local aw, ah = ax1 - ax0, ay1 - ay0;
        local k = math.min(aw, ah) / maps.MAP_SIZE * M.ZOOM;
        local px, py = maps.toMap(row, t.hp.x, t.hp.y);
        local function clamp(c, span)
            local half = span / 2 / k;
            return math.max(half, math.min(maps.MAP_SIZE - half, c));
        end
        local cx, cy = clamp(px, aw), clamp(py, ah);
        local acx, acy = ax0 + aw / 2, ay0 + ah / 2;
        local function toScreen(mx, my) return acx + (mx - cx) * k, acy + (my - cy) * k; end
        local tex = maps.picture(maps.fileId(row));
        if tex then
            local sx0, sy0 = toScreen(0, 0);
            local sx1, sy1 = toScreen(maps.MAP_SIZE, maps.MAP_SIZE);
            local ix0, iy0, ix1, iy1 = math.max(ax0, sx0), math.max(ay0, sy0), math.min(ax1, sx1), math.min(ay1, sy1);
            if ix0 < ix1 and iy0 < iy1 then
                dl:AddImage(tex.ptr, { ix0, iy0 }, { ix1, iy1 },
                    { (ix0 - sx0) / (sx1 - sx0), (iy0 - sy0) / (sy1 - sy0) },
                    { (ix1 - sx0) / (sx1 - sx0), (iy1 - sy0) / (sy1 - sy0) }, 0xFFFFFFFF);
            end
        else
            W.textCentre(dl, acx, acy - 8 * s, 'No map', theme.C.dim, 15);
        end
        local function inside(x, y) return x >= ax0 and x <= ax1 and y >= ay0 and y <= ay1; end
        -- the zone's other Home Points in the list
        for _, h in ipairs(t.others) do
            local ox, oy = maps.toMap(row, h.x, h.y);
            local sx, sy = toScreen(ox, oy);
            if inside(sx, sy) then
                dl:AddCircleFilled({ sx, sy }, 5.5 * s, theme.u32(area.EDGE), 14);
                dl:AddCircleFilled({ sx, sy }, 4 * s, theme.u32(M.GOLD, 0.75), 14);
            end
        end
        -- this one: a gold pin and its name
        local sx, sy = toScreen(px, py);
        if inside(sx, sy) then
            dl:AddCircle({ sx, sy }, 11 * s, theme.u32(M.GOLD, 0.9), 20, 2 * s);
            area.pin(dl, sx, sy, s, M.GOLD);
            local label = ('Home Point #%d'):format(t.n);
            local tw = W.measure(label, 14, true);
            local lx = math.max(ax0 + 4 * s, math.min(sx - tw / 2, ax1 - tw - 4 * s));
            local ly = sy - 40 * s;
            if ly < ay0 + 4 * s then ly = sy + 10 * s; end
            area.edged(dl, lx, ly, label, M.GOLD, 14, s);
        end
        if framed then   -- the frame's inner shade over the map's edges
            theme.nineOf(dl, { 'AreaMap', 6 }, area.PART.frame, x0, y0, x1, y1, area.FRAME_EDGES, s, nil,
                { ax0, ay0, ax1, ay1 });
        end
        -- the zone's name along the top, on a dark band
        dl:AddRectFilledMultiColor({ ax0, ay0 }, { ax1, ay0 + 34 * s }, theme.u32({ 0, 0, 0 }, 0.6),
            theme.u32({ 0, 0, 0 }, 0.6), theme.u32({ 0, 0, 0 }, 0), theme.u32({ 0, 0, 0 }, 0));
        W.text(dl, ax0 + 10 * s, ay0 + 6 * s, M.zoneName(t.zone) or '', theme.C.title, 16, false, true);
    end);
    imgui.End();
    imgui.PopStyleVar(2);
    if not ok then error(err, 0); end
end

return M;
