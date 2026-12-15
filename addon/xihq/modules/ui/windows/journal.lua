--[[
* XIHQ - Journal, in FFXIV's manner: Key Items, Quests and Missions on tabs. A list on the left, what you
* picked on the right, counters in the footer.
*
* Key items: search, grouped, new ones marked (they stop being new once looked at). Quests: areas down the
* left, then Current / Complete, then the one picked: its client and summary from the game's own log.
* Missions: your current mission in each storyline the server reports, picked for its orders, chapter and
* step. Mouse or keys: Up/Down move through a list, Left/Right switch Current / Complete. A picked quest or
* mission has the wiki button (wikibtn, the Duty Tracker's) just after its name; the pad's nav stops on it, A opens
* the page. Key items have none.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local journal = require('modules.ui.journal');
local wikibtn = require('modules.ui.wikibtn');

local M = {};

M.PAGES = { 'Key Items', 'Quests', 'Missions' };
local V = { page = 1, search = { '' }, ki = nil, area = nil, done = 1, quest = nil, mission = nil,
            move = 0, side = 0, follow = false };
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
    if imgui.BeginChild(id, { w, h }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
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

-- The picked row of a list (by key), kept in it: the first when it's gone, moved by the arrow keys.
local function pickIn(list, cur, key)
    local at;
    for n, it in ipairs(list) do if key(it) == cur then at = n; end end
    if V.move ~= 0 and #list > 0 then
        at = math.max(1, math.min(#list, (at or 0) + V.move));
        V.move, V.follow = 0, true;
    end
    if not at and list[1] then at = 1; end
    return at and key(list[at]) or nil, at;
end

-- The picked one's name (20 px, wrapped), its wiki button just after the first line, centred on it (XIV's
-- header buttons). No helper or no kind: the name alone. Returns the next y.
---Where the wiki button goes after a name at x in width w: bx, by offset (from the line's top), the name's width.
function M.titleButton(x, w, name)
    local s = theme.s;
    local b, gap = wikibtn.SIZE * s, 8 * s;
    local room = w - b - gap;
    local first = W.wrap(name, room, 20)[1] or name;
    local tw, th = W.measure(first, 20);
    return x + math.min(tw, room) + gap, ((th > 0 and th or 20 * s) - b) / 2, room;
end
local function title(dl, id, x, y, w, name, kind)
    if not kind or not wikibtn.available() then return para(dl, x, y, w, name, theme.C.title, 20); end
    local bx, oy, room = M.titleButton(x, w, name);
    wikibtn.draw(dl, id, bx, y + oy, wikibtn.SIZE * theme.s, name, kind);
    return para(dl, x, y, room, name, theme.C.title, 20);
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

    -- Recently Obtained: the ones new when the page was opened (and any got since), kept there until the
    -- Journal is closed or the page left, so looking at one (which marks it seen) never moves the rows
    V.kiFresh = V.kiFresh or {};
    for _, k in ipairs(all) do if k.new then V.kiFresh[k.id] = true; end end
    local shown, byGroup, fresh = 0, {}, {};
    for _, k in ipairs(all) do
        if query == '' or k.name:lower():find(query, 1, true) then
            shown = shown + 1;
            if V.kiFresh[k.id] then fresh[#fresh + 1] = k; end
            byGroup[k.group] = byGroup[k.group] or {};
            table.insert(byGroup[k.group], k);
        end
    end
    if not V.ki and all[1] then V.ki = (fresh[1] or all[1]).id; end
    if V.move ~= 0 then   -- the arrows: through the rows as drawn
        local order = {};
        for _, k in ipairs(fresh) do order[#order + 1] = k; end
        for _, g in ipairs(journal.GROUPS) do for _, k in ipairs(byGroup[g] or {}) do order[#order + 1] = k; end end
        V.ki = pickIn(order, V.ki, function (k) return k.id; end);
    end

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
                if V.ki == k.id and V.follow then imgui.SetScrollHereY(0.5); V.follow = false; end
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

-- ---------------------------------------------------------------- what's picked

-- The right-hand panel: { kicker, name, status, statusCol, chapter, steps, blocks, note, kind (the wiki's) }.
local function detail(dl, x, y, w, h, it)
    local s = theme.s;
    panel(dl, x, y, x + w, y + h);
    if not it then
        W.empty(dl, x + w / 2, y + h / 2, 'Nothing here.');
        return;
    end
    scroller('##jdetail', x + 18 * s, y + 14 * s, w - 26 * s, h - 22 * s, function (ldl, px, py, pw)
        local cy = py;
        if it.kicker then W.label(ldl, px, cy, it.kicker:upper(), 12); cy = cy + 22 * s; end
        cy = title(ldl, '##jwiki', px, cy, pw, it.name, it.kind);
        if it.status then
            W.text(ldl, px, cy, it.status, it.statusCol or theme.C.dim, 13);
            cy = cy + 20 * s;
        end
        cy = cy + 4 * s;
        theme.rule(ldl, px, px + pw, cy);
        cy = cy + 12 * s;
        if it.chapter then
            W.label(ldl, px, cy, 'Chapter', 12); cy = cy + 18 * s;
            cy = para(ldl, px, cy, pw, it.chapter, theme.C.text, 14) + 6 * s;
        end
        if it.steps and #it.steps > 0 then
            W.label(ldl, px, cy, 'Step', 12); cy = cy + 18 * s;
            for _, st in ipairs(it.steps) do cy = para(ldl, px, cy, pw, st, theme.C.text, 14); end
            cy = cy + 6 * s;
        end
        local any = false;
        for _, b in ipairs(it.blocks or {}) do
            if b.label then
                W.label(ldl, px, cy, b.label, 12); cy = cy + 18 * s;
            else
                cy = para(ldl, px, cy, pw, b.text, theme.C.text, 14) + 6 * s;
                any = true;
            end
        end
        if not any then cy = para(ldl, px, cy, pw, it.note or 'No description.', theme.C.dim, 14); end
        return cy - py;
    end);
end

-- ---------------------------------------------------------------- quests

local function questKey(it) return ('%d:%d:%s'):format(it.log, it.id, it.done and 'd' or 'c'); end

local function quests(dl, x, y, w, h)
    local s = theme.s;
    local aw = 200 * s;
    if not V.area then V.area = journal.homeArea(); end   -- first look: your nation's (journal.homeArea)
    -- areas
    scroller('##qareas', x, y, aw, h, function (ldl, lx, ly, lww)
        local cy = W.headingAt(ldl, lx, ly, lww, 'Areas', 'shield');
        for n, a in ipairs(journal.AREAS) do
            local q = journal.quests(a);
            local count = q.known and tostring(V.done == 2 and #q.done or #q.current) or nil;   -- the tab's count
            if listRow(ldl, '##qa' .. n, lx, cy, lww, a.name, V.area == n, nil, count) then V.area = n; end
            cy = cy + ROW * s;
        end
        return cy - ly;
    end);

    local qx = x + aw + 16 * s;
    local lw = math.min(LIST_W * s, (x + w - qx) * 0.45);
    local area = journal.AREAS[V.area];
    local q = journal.quests(area);
    imgui.SetCursorScreenPos({ qx, y });
    if V.side ~= 0 then V.done = V.side < 0 and 1 or 2; V.side = 0; end
    V.done = W.segmented('##qdone', { ('Current (%d)'):format(#q.current), ('Complete (%d)'):format(#q.done) }, V.done, lw, true);
    local top = y + 36 * s;
    local list = V.done == 1 and q.current or q.done;
    local pick;
    V.quest, pick = pickIn(list, V.quest, questKey);
    panel(dl, qx, top, qx + lw, y + h);
    scroller('##qlist', qx + 6 * s, top + 8 * s, lw - 10 * s, y + h - top - 16 * s, function (ldl, lx, ly, lww)
        local cy = W.headingAt(ldl, lx, ly, lww, area.name, 'diamond');
        if not q.known then
            cy = para(ldl, lx + 6 * s, cy, lww - 12 * s, 'Not received yet: change zones once.', theme.C.dim, 14);
        elseif #list == 0 then
            W.text(ldl, lx + 6 * s, cy, V.done == 1 and 'No quests under way here.' or 'None completed here yet.', theme.C.dim, 14);
            cy = cy + 24 * s;
        end
        for n, it in ipairs(list) do
            if listRow(ldl, '##q' .. questKey(it), lx, cy, lww, it.name, n == pick, it.done and theme.C.dim or nil) then
                V.quest = questKey(it);
            end
            if n == pick and V.follow then imgui.SetScrollHereY(0.5); V.follow = false; end
            cy = cy + ROW * s;
        end
        return cy - ly;
    end);

    local dx = qx + lw + 12 * s;
    local it = pick and list[pick];
    local info;
    if it then
        local t = journal.questText(it.log, it.id);
        info = { kicker = area.name, name = it.name, blocks = t and t.blocks, kind = 'quest',
                 status = it.done and 'Complete' or 'Current', statusCol = it.done and theme.C.good or theme.C.orange };
    end
    detail(dl, dx, top, x + w - dx, y + h - top, info);
    return #q.current, #q.done;
end

-- ---------------------------------------------------------------- missions

local function missions(dl, x, y, w, h)
    local s = theme.s;
    local m = journal.missions();
    local lw = math.min(LIST_W * s, w * 0.42);
    local pick;
    if not V.mission then   -- first look: your nation's (journal.homeStory)
        local home = journal.homeStory(m.list);
        V.mission = home and m.list[home].story;
    end
    V.mission, pick = pickIn(m.list, V.mission, function (it) return it.story; end);
    panel(dl, x, y, x + lw, y + h);
    scroller('##mlist', x + 6 * s, y + 8 * s, lw - 10 * s, h - 16 * s, function (ldl, lx, ly, lww)
        local cy = W.headingAt(ldl, lx, ly, lww, 'Current Missions', 'star');
        if not m.known then
            return para(ldl, lx + 6 * s, cy, lww - 12 * s, 'Not received yet: change zones once.', theme.C.dim, 14) - ly;
        end
        for n, it in ipairs(m.list) do
            local rh = 44 * s;
            imgui.SetCursorScreenPos({ lx, cy });
            local _, _, hover = W.hit('##m' .. it.story, lww, rh);
            if n == pick then
                if not theme.piece(ldl, theme.P.rowSelect, lx, cy, lx + lww, cy + rh) then
                    ldl:AddRectFilled({ lx, cy }, { lx + lww, cy + rh }, theme.u32(theme.C.select), 4 * s);
                end
            elseif hover then
                if not theme.piece(ldl, theme.P.rowHover, lx, cy, lx + lww, cy + rh) then
                    ldl:AddRectFilled({ lx, cy }, { lx + lww, cy + rh }, theme.u32(theme.C.hover), 4 * s);
                end
            end
            if imgui.IsItemClicked(0) then V.mission = it.story; end
            if n == pick and V.follow then imgui.SetScrollHereY(0.5); V.follow = false; end
            imgui.PushClipRect({ lx, cy }, { lx + lww - 4 * s, cy + rh }, true);
            W.label(ldl, lx + 10 * s, cy + 4 * s, it.story:upper(), 11);
            W.text(ldl, lx + 10 * s, cy + 20 * s, it.name, it.current and (n == pick and theme.C.title or theme.C.text) or theme.C.dim, 14);
            imgui.PopClipRect();
            cy = cy + rh + 2 * s;
        end
        return cy - ly;
    end);

    local dx = x + lw + 12 * s;
    local it = pick and m.list[pick];
    local info;
    if it then
        local t = it.current and journal.missionAt(it.log, it.value) or nil;
        info = { kicker = it.story, name = it.name, chapter = t and t.chapter, steps = t and t.steps, kind = 'mission',
                 blocks = t and t.blocks, status = it.current and 'Current' or 'Not begun',
                 statusCol = it.current and theme.C.orange or theme.C.dim,
                 note = it.current and 'No description.' or 'Not begun.' };
    end
    detail(dl, dx, y, x + w - dx, h, info);
end

-- ---------------------------------------------------------------- keys

-- With the Journal the window in front: Up/Down pick the row above or below, Left/Right Current or Complete
-- (Quests). Kept from the game while so. Read from the game's key events (lib keys); acted on next frame.
local DIK_UP, DIK_DOWN, DIK_LEFT, DIK_RIGHT = 0xC8, 0xD0, 0xCB, 0xCD;
M.focusedAt = nil;   -- os.clock() of the last frame the window had the focus
M.clock = os.clock;

---Whether the Journal takes the arrow keys now.
function M.active()
    return M.focusedAt ~= nil and M.clock() - M.focusedAt < 0.25 and V.page ~= nil;
end

---key_data (DirectInput's buffered keys): the arrows, while the Journal has the focus. True if kept.
function M.keyData(e)
    if not M.active() then return false; end
    local k = e.key;
    if k ~= DIK_UP and k ~= DIK_DOWN and k ~= DIK_LEFT and k ~= DIK_RIGHT then return false; end
    if e.down then
        if k == DIK_UP then V.move = V.move - 1;
        elseif k == DIK_DOWN then V.move = V.move + 1;
        elseif V.page == 2 then V.side = k == DIK_LEFT and -1 or 1; end
    end
    e.blocked = true;
    return true;
end

---key_state (the 256 key bytes): the arrows cleared while the Journal has the focus.
function M.keyState(p)
    if not M.active() then return; end
    p[DIK_UP], p[DIK_DOWN], p[DIK_LEFT], p[DIK_RIGHT] = 0, 0, 0, 0;
end

-- ---------------------------------------------------------------- window

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    if imgui.IsWindowFocused(ImGuiFocusedFlags_RootAndChildWindows) then M.focusedAt = M.clock(); end
    local x, y = win.x, win.y + 6 * s;
    imgui.SetCursorScreenPos({ x, y });
    -- closed since the last frame, or another page: Recently Obtained is looked at afresh
    local now = M.clock();
    if not M.drawnAt or now - M.drawnAt > 0.5 then V.kiFresh = nil; end
    M.drawnAt = now;
    local was = V.page;
    V.page = W.tabs('##jpage', M.PAGES, V.page, win.w);
    if V.page ~= was then V.move, V.side, V.kiFresh = 0, 0, nil; end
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
        W.counter(dl, x + win.w, fy, ('%d current  %d complete'):format(a, b), 15);
    end
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

M.def = { id = 'journal', title = 'Journal', w = 980, h = 600, x = 0.22, y = 0.12, draw = draw };

---Opens on a quest ({ log, id, done }) or a mission (its storyline's name), picked (the Duty Tracker's clicks).
function M.show(what)
    if what.quest then
        local q = what.quest;
        for n, a in ipairs(journal.AREAS) do if a.log == q.log then V.area = n; end end
        V.page, V.done, V.quest = 2, q.done and 2 or 1, questKey(q);
    elseif what.mission then
        V.page, V.mission = 3, what.mission;
    end
    V.move, V.side, V.follow = 0, 0, true;
    require('modules.ui.wm').open('journal');
end

return M;
