--[[
* XIHQ - Wide Scan: what is around you, as the server lists it, in the game's colours (enemies red, NPCs green,
* players blue). Tabs by kind, a name search, nearest first (or by name); each row its level, distance and way.
* Pick one: it is ringed on the maps; Track (or a double-click) follows it, shown at the top with its distance and
* way, and on the maps (at the minimap's edge when far). Scan asks again. modules/ui/widescan talks to the server.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local ws    = require('modules.ui.widescan');

local M = {};
local V = { tab = 1, pick = nil, find = { '' }, byName = false };
M.V = V;

M.TABS = { { 'All', nil, 'all' }, { 'Enemies', { enemies = true }, 'enemies' }, { 'NPCs', { npcs = true }, 'npcs' },
    { 'Players', { players = true }, 'players' } };
local ROW = 30;

M.here = function () return ws.here(); end
M.isOpen = function () return false; end   -- set by init: whether the window is up
M.open = function () end                    -- set by init: opens it

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

---"12.3 yalms NE" from dx, dy.
function M.far(d, dx, dy)
    if not d then return ''; end
    local p = ws.point(dx, dy);
    return ('%.1f yalms%s'):format(d, p ~= '' and (' ' .. p) or '');
end

---Where a row's level ends (its right edge), from where the distance ends and how wide it is: its column, or
---further left when the distance is wider than its room (three-digit yalms with a long way).
function M.levelRight(right, distW, s)
    return right - math.max(122 * s, distW + 12 * s);
end

---Seconds since the list as text: '', '1 min ago'.
function M.ago(t)
    if not t then return ''; end
    local d = ws.now() - t;
    if d < 60 then return ''; end
    return ('%d min ago'):format(math.floor(d / 60));
end

---A scanned one's distance and way now (from where you are, to where it was scanned).
function M.from(e, x, y)
    if x and e.x then
        local dx, dy = e.x - x, e.y - y;
        return math.sqrt(dx * dx + dy * dy), dx, dy;
    end
    return math.sqrt(e.dx * e.dx + e.dy * e.dy), e.dx, e.dy;
end

local labelled = { v = -1 };
---The tabs' labels with their counts ('Enemies (12)'), made again only as the list changes.
function M.tabLabels()
    if labelled.v == ws.version and labelled.out then return labelled.out; end
    local c = ws.counts();
    local out = {};
    for i, t in ipairs(M.TABS) do
        local n = i == 1 and c.all or c[t[3]];
        out[i] = n > 0 and ('%s (%d)'):format(t[1], n) or t[1];
    end
    labelled.v, labelled.out = ws.version, out;
    return out;
end

local rowIds = {};
local function rowId(i)
    local id = rowIds[i];
    if not id then id = '##wsr' .. i; rowIds[i] = id; end
    return id;
end

local function trackLine(dl, x, y, w)
    local s = theme.s;
    local t = ws.track;
    if not t then return y; end
    local mx, my = M.here();
    local d, dx, dy = ws.trackFrom(mx, my);
    local col = ws.TRACK_COL;
    dl:AddCircle({ x + 8 * s, y + 11 * s }, 6 * s, theme.u32(col), 16, 2 * s);
    local name = t.name or ('#' .. t.index);
    W.text(dl, x + 22 * s, y + 2 * s, 'Tracking: ' .. name, theme.C.title, 15, true);
    local sub = t.state == ws.LOST and 'Lost sight.' or (d and M.far(d, dx, dy) or 'Waiting...');
    W.text(dl, x + 22 * s, y + 22 * s, sub, t.state == ws.LOST and theme.C.orange or theme.C.dim, 13);
    imgui.SetCursorScreenPos({ x + w - 90 * s, y + 6 * s });
    if W.button('##wsstop', 'Stop', 90 * s, 28 * s) then ws.stop(); end
    return y + 46 * s;
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x, win.y + 2 * s, win.w;

    y = trackLine(dl, x, y, w);

    -- Scan, the search, the sort
    imgui.SetCursorScreenPos({ x, y });
    local st = ws.state();
    if W.button('##wsscan', st == 'waiting' and 'Scanning...' or 'Scan', 120 * s, 30 * s, st == 'waiting') then
        local ok, why = ws.scan();
        if not ok and why then ws.say(why, false); end
    end
    imgui.SetCursorScreenPos({ x + 130 * s, y + 2 * s });
    imgui.PushItemWidth(w - 130 * s - 110 * s);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.InputTextWithHint('##wsfind', 'Search names', V.find, 32);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    imgui.SetCursorScreenPos({ x + w - 100 * s, y });
    if W.button('##wssort', V.byName and 'By name' or 'Nearest', 100 * s, 30 * s) then V.byName = not V.byName; end
    y = y + 40 * s;

    -- the tabs, with their counts
    imgui.SetCursorScreenPos({ x, y });
    V.tab = W.tabs('##wstabs', M.tabLabels(), V.tab, w);
    y = y + 40 * s;

    -- the list
    local foot = 34 * s;
    local h = win.y + win.h - y - foot;
    panel(dl, x, y, x + w, y + h);
    local rows = ws.rows(M.TABS[V.tab][2], V.find[1], V.byName);
    local mx, my = M.here();
    imgui.SetCursorScreenPos({ x + 6 * s, y + 6 * s });
    if imgui.BeginChild('##wslist', { w - 12 * s, h - 12 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 26 * s;
        for i, e in ipairs(rows) do
            imgui.SetCursorScreenPos({ lx, ry });
            local _, _, hover = W.hit(rowId(i), lw, (ROW - 2) * s);
            if W.shown() then
                local tracked = ws.track and ws.track.index == e.index;
                if V.pick == e.index then
                    ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + (ROW - 2) * s }, theme.u32(theme.C.select), 4 * s);
                elseif hover then
                    ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + (ROW - 2) * s }, theme.u32(theme.C.hover), 4 * s);
                end
                local cy = ry + (ROW - 2) * s / 2;
                ldl:AddCircleFilled({ lx + 10 * s, cy }, 5.5 * s, theme.u32({ 0, 0, 0 }, 0.7), 12);
                ldl:AddCircleFilled({ lx + 10 * s, cy }, 4.5 * s, theme.u32(ws.COL[e.kind]), 12);
                if tracked then ldl:AddCircle({ lx + 10 * s, cy }, 8 * s, theme.u32(ws.TRACK_COL), 16, 1.6 * s); end
                W.text(ldl, lx + 24 * s, ry + 5 * s, e.name or ('#' .. e.index), theme.C.text, 14);
                local d, dx, dy = M.from(e, mx, my);
                local distW = W.textRight(ldl, lx + lw - 8 * s, ry + 6 * s, M.far(d, dx, dy), theme.C.dim, 13, 'number') or 0;
                if e.kind == 'enemies' and (e.level or 0) > 0 then
                    W.textRight(ldl, M.levelRight(lx + lw - 8 * s, distW, s), ry + 6 * s, 'Lv ' .. e.level, theme.C.accent, 13,
                        'number');
                end
            end
            if imgui.IsItemClicked(0) then
                V.pick = e.index;
                if imgui.IsMouseDoubleClicked(0) then ws.follow(e.index); end
            end
            ry = ry + ROW * s;
        end
        if #rows == 0 then
            local text = st == 'waiting' and 'Scanning...'
                or (next(ws.list) and 'None found.' or 'Press Scan to see what is around you.');
            W.text(ldl, lx + 4 * s, ry + 4 * s, text, theme.C.dim, 14);
            ry = ry + 24 * s;
        end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();

    -- under it: Track, what was said, how old the list is
    local fy = y + h + 4 * s;
    local picked = V.pick and ws.list[V.pick];
    imgui.SetCursorScreenPos({ x, fy });
    local tracking = picked and ws.track and ws.track.index == picked.index;
    if W.button('##wstrack', 'Track', 110 * s, 28 * s, not picked or tracking) then ws.follow(picked.index); end
    local n = ws.news;
    local note = n and ws.now() - n.at < 8 and n.text or M.ago(ws.at);
    if note ~= '' then
        W.text(dl, x + 120 * s, fy + 6 * s, note, n and not n.ok and note == n.text and theme.C.orange or theme.C.dim, 13);
    end
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

M.def = { id = 'widescan', title = 'Wide Scan', w = 460, h = 560, minW = 380, minH = 360, x = 0.62, y = 0.16, draw = draw,
    onOpen = function ()
        if not next(ws.list) and not ws.state() then ws.scan(); end   -- opened with nothing: scan
    end };

---The list came (or the game's own Wide Scan was asked for): the window up.
function M.init(wm)
    M.isOpen = function () return wm.isOpen('widescan'); end
    M.open = function () wm.open('widescan'); end
    ws.onOpen = function () if not wm.isOpen('widescan') then V.pick = nil; wm.open('widescan'); end end
end

return M;
