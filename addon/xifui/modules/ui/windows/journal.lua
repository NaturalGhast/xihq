--[[
* xifui - Journal, in FFXIV's manner: Key Items, Quests and Missions on tabs. A list on the left, what you
* picked on the right, counters in the footer.
*
* Key items: search, grouped, new ones marked (they stop being new once looked at). Quests: areas down the
* left with Current / Complete. Missions: your current mission in each storyline the server reports.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local journal = require('modules.ui.journal');

local M = {};

M.PAGES = { 'Key Items', 'Quests', 'Missions' };
local V = { page = 1, search = { '' }, ki = nil, area = 1, done = 1 };
M.V = V;

local LIST_W = 300;   -- the list column (1080p px)
local ROW = 26;

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

-- A row in a list: hover and chosen marks, the name, and something at its right. Returns clicked.
local function listRow(dl, id, x, y, w, text, chosen, col, right, rightCol)
    local s = theme.s;
    local h = ROW * s;
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover = W.hit(id, w, h);
    if chosen then
        if not theme.piece(dl, theme.P.rowSelect, x, y, x + w, y + h) then
            dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.select), 4 * s);
        end
    elseif hover then
        if not theme.piece(dl, theme.P.rowHover, x, y, x + w, y + h) then
            dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.hover), 4 * s);
        end
    end
    imgui.PushClipRect({ x, y }, { x + w - (right and 60 * s or 4 * s), y + h }, true);
    W.text(dl, x + 10 * s, y + 4 * s, text, col or (chosen and theme.C.title or theme.C.text), 14);
    imgui.PopClipRect();
    if right then W.textRight(dl, x + w - 8 * s, y + 5 * s, right, rightCol or theme.C.dim, 12, 'number'); end
    return imgui.IsItemClicked(0);
end

-- A scrolling list area: fn(dl, x, y, w) draws rows from the top and returns the height it used.
local function scroller(id, x, y, w, h, fn)
    imgui.SetCursorScreenPos({ x, y });
    if imgui.BeginChild(id, { w, h }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground) then
        local cx, cy = imgui.GetCursorScreenPos();
        local ok, used = pcall(fn, imgui.GetWindowDrawList(), cx, cy, w - 12 * theme.s);
        if not ok then imgui.TextColored(theme.C.bad, tostring(used)); used = 0; end
        W.reach(cx, cy + (tonumber(used) or 0));
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
end

-- Wrapped text in a column; returns the next y.
local function para(dl, x, y, w, text, col, size)
    local s = theme.s;
    for _, line in ipairs(W.wrap(text, w, size or 14)) do
        W.text(dl, x, y, line, col or theme.C.text, size or 14);
        y = y + ((size or 14) + 7) * s;
    end
    return y;
end

-- ---------------------------------------------------------------- key items

local function keyItems(dl, x, y, w, h)
    local s = theme.s;
    local all = journal.keyItems();
    local query = (V.search[1] or ''):lower();

    -- the list: search on top, then new ones, then each group
    local lw = LIST_W * s;
    imgui.SetCursorScreenPos({ x, y });
    imgui.PushItemWidth(lw);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.InputTextWithHint('##kisearch', 'Search key items', V.search, 64);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    local top = y + 34 * s;

    local shown, byGroup, fresh = 0, {}, {};
    for _, k in ipairs(all) do
        if query == '' or k.name:lower():find(query, 1, true) then
            shown = shown + 1;
            if k.new then fresh[#fresh + 1] = k; end
            byGroup[k.group] = byGroup[k.group] or {};
            table.insert(byGroup[k.group], k);
        end
    end
    if not V.ki and all[1] then V.ki = (fresh[1] or all[1]).id; end

    scroller('##kilist', x, top, lw, h - (top - y), function (ldl, lx, ly, lww)
        local cy = ly;
        local function section(title, list, mark)
            if not list or #list == 0 then return; end
            cy = W.headingAt(ldl, lx, cy, lww, title, mark);
            for _, k in ipairs(list) do
                if listRow(ldl, '##ki' .. title .. k.id, lx, cy, lww, k.name, V.ki == k.id, nil,
                        k.new and 'NEW' or nil, theme.C.orange) then
                    V.ki = k.id;
                end
                cy = cy + ROW * s;
            end
            cy = cy + 8 * s;
        end
        section('Recently Obtained', fresh, 'star');
        for _, g in ipairs(journal.GROUPS) do section(g, byGroup[g], 'diamond'); end
        if shown == 0 then
            W.text(ldl, lx + 6 * s, cy, query ~= '' and 'Nothing matches.' or 'You have no key items.', theme.C.dim, 14);
            cy = cy + 24 * s;
        end
        return cy - ly;
    end);

    -- the one picked
    local dx = x + lw + 16 * s;
    local dw = x + w - dx;
    panel(dl, dx, y, dx + dw, y + h);
    local pick;
    for _, k in ipairs(all) do if k.id == V.ki then pick = k; end end
    if not pick then
        W.empty(dl, dx + dw / 2, y + h / 2, 'Pick a key item.');
        return shown, #all;
    end
    if pick.new then journal.seen(pick.id); end
    local px, pw = dx + 18 * s, dw - 36 * s;
    local cy = y + 16 * s;
    W.label(dl, px, cy, pick.group:upper(), 12);
    cy = cy + 22 * s;
    cy = para(dl, px, cy, pw, pick.name, theme.C.title, 20);
    cy = cy + 6 * s;
    theme.rule(dl, px, px + pw, cy);
    cy = cy + 12 * s;
    local desc = journal.kiDescription(pick.id);
    para(dl, px, cy, pw, desc or 'No description.', desc and theme.C.text or theme.C.dim, 14);
    return shown, #all;
end

-- ---------------------------------------------------------------- quests

local function quests(dl, x, y, w, h)
    local s = theme.s;
    local lw = 230 * s;
    -- areas
    scroller('##qareas', x, y, lw, h, function (ldl, lx, ly, lww)
        local cy = W.headingAt(ldl, lx, ly, lww, 'Areas', 'shield');
        for n, a in ipairs(journal.AREAS) do
            local q = journal.quests(a);
            local count = q.known and ('%d / %d'):format(#q.current, #q.done) or nil;
            if listRow(ldl, '##qa' .. n, lx, cy, lww, a.name, V.area == n, nil, count) then V.area = n; end
            cy = cy + ROW * s;
        end
        return cy - ly;
    end);

    local qx = x + lw + 16 * s;
    local qw = x + w - qx;
    local area = journal.AREAS[V.area];
    local q = journal.quests(area);
    imgui.SetCursorScreenPos({ qx, y });
    V.done = W.segmented('##qdone', { ('Current (%d)'):format(#q.current), ('Complete (%d)'):format(#q.done) }, V.done, math.min(320 * s, qw));
    local top = y + 36 * s;
    panel(dl, qx, top, qx + qw, y + h);
    local list = V.done == 1 and q.current or q.done;
    scroller('##qlist', qx + 8 * s, top + 8 * s, qw - 16 * s, y + h - top - 16 * s, function (ldl, lx, ly, lww)
        local cy = W.headingAt(ldl, lx, ly, lww, area.name, 'diamond');
        if not q.known then
            cy = para(ldl, lx + 6 * s, cy, lww - 12 * s, 'Not sent yet: the server sends your quest log when you arrive in a zone. Zone once and it stays here.', theme.C.dim, 14);
        elseif #list == 0 then
            W.text(ldl, lx + 6 * s, cy, V.done == 1 and 'No quests under way here.' or 'None completed here yet.', theme.C.dim, 14);
            cy = cy + 24 * s;
        end
        for _, it in ipairs(list) do
            W.text(ldl, lx + 10 * s, cy + 4 * s, it.name, V.done == 1 and theme.C.text or theme.C.dim, 14);
            cy = cy + ROW * s;
        end
        return cy - ly;
    end);
    return #q.current, #q.done;
end

-- ---------------------------------------------------------------- missions

local function missions(dl, x, y, w, h)
    local s = theme.s;
    local m = journal.missions();
    panel(dl, x, y, x + w, y + h);
    local px, pw = x + 18 * s, w - 36 * s;
    local cy = W.headingAt(dl, px, y + 16 * s, pw, 'Current Missions', 'star');
    if not m.known then
        para(dl, px + 6 * s, cy, pw - 12 * s, 'Not sent yet: the server sends your missions when you arrive in a zone. Zone once and they stay here.', theme.C.dim, 14);
        return;
    end
    for _, it in ipairs(m.list) do
        W.label(dl, px + 6 * s, cy, it.story:upper(), 12);
        cy = cy + 20 * s;
        W.text(dl, px + 6 * s, cy, it.name, it.name == 'None' and theme.C.dim or theme.C.title, 17);
        cy = cy + 34 * s;
    end
    cy = cy + 8 * s;
    para(dl, px + 6 * s, cy, pw - 12 * s, 'Chains of Promathia, Treasures of Aht Urhgan and the later stories are not read yet.', theme.C.dim, 13);
end

-- ---------------------------------------------------------------- window

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y = win.x, win.y + 6 * s;
    imgui.SetCursorScreenPos({ x, y });
    V.page = W.tabs('##jpage', M.PAGES, V.page, win.w);
    y = y + 42 * s;
    local footer = 30 * s;
    local h = win.y + win.h - footer - y;
    local a, b;
    if V.page == 1 then a, b = keyItems(dl, x, y, win.w, h);
    elseif V.page == 2 then a, b = quests(dl, x, y, win.w, h);
    else missions(dl, x, y, win.w, h); end

    -- footer: a rule and counters at the right
    local fy = win.y + win.h - footer + 6 * s;
    theme.rule(dl, x, x + win.w, fy - 4 * s);
    if V.page == 1 and b then
        W.text(dl, x, fy + 2 * s, 'Key items', theme.C.dim, 13);
        W.counter(dl, x + win.w, fy, a == b and tostring(b) or ('%d / %d'):format(a, b), 15);
    elseif V.page == 2 and a then
        W.text(dl, x, fy + 2 * s, 'Quest names are from the server\'s scripts.', theme.C.dim, 12);
        W.counter(dl, x + win.w, fy, ('%d current  %d complete'):format(a, b), 15);
    end
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

M.def = { id = 'journal', title = 'Journal', w = 860, h = 600, x = 0.22, y = 0.12, draw = draw };

return M;
