--[[
* XIHQ - Social, as FFXIV's: tabs Party Members | Friend List | Blacklist | Player Search, and the Search window
* (the conditions) beside it. The data: modules/ui/social.
*
*   Party Members  the party (windows/members' page).
*   Friend List    PlayOnline's list, read from memory (modules/ui/friends): online or not; job, area, race
*                  from a search for each online friend; sorted, filtered by name or online; click: target (when
*                  near); right-click: their menu (Add to / Remove from Friend List: modules/ui/friends).
*   Blacklist      the server's list, sorted and filtered by name; add by name or your target, remove.
*   Player Search  the last search's results (the server lists 40 at most), each column sorts, filters on top
*                  (a part of the name, job, area, seeking a party); or players near you. Hover: their search
*                  comment; click: target (when near); right-click: their menu. Search Conditions opens the
*                  Search window; Comment sets your own search comment. Your status: Looking for party,
*                  Anonymous and Away, as the server says them. Opened, it searches (anyone, anywhere at first).
--]]

local imgui  = require('imgui');
local theme  = require('modules.ui.theme');
local W      = require('modules.ui.widgets');
local game   = require('modules.ui.game');
local social = require('modules.ui.social');

local M = { targeting = nil, wm = nil };

M.TABS = { 'Party Members', 'Friend List', 'Blacklist', 'Player Search' };
M.TAB = { party = 1, friends = 2, black = 3, search = 4, comment = 4 };
M.TABS_RETAIL = { 'Party Members', 'Friend List', 'Blacklist' };   -- the live game: no Player Search (modules/ui/social)

local function tabs() return social.searchShown() and M.TABS or M.TABS_RETAIL; end
M.tabs = tabs;

local V = {
    tab = 4, view = 1,
    f = { text = { '' }, job = 0, zone = 0, seeking = false, order = 'name', desc = false },
    black = { add = { '' }, find = { '' }, desc = false },
    friends = { find = { '' }, online = false, order = 'status', desc = false },
    comment = { open = false, text = { '' }, kind = 0, loaded = false },
    form = { name = { '' } },
};
M.V = V;

local ROW = 28;
M.NEAR = 50;        -- yalms: who counts as near

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

local function input(id, hint, buf, size, width, flags)
    imgui.PushItemWidth(width);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    local entered = imgui.InputTextWithHint(id, hint, buf, size, flags or ImGuiInputTextFlags_EnterReturnsTrue or 0);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    return entered;
end

local function text(buf) return (tostring(buf[1] or ''):gsub('%z.*$', '')); end

-- Seams for tests.
M.myIndex = function ()
    local ok, i = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0); end);
    return ok and i or 0;
end
M.now = function () return os.clock(); end

---Opens Social at a tab ('party', 'friends', 'black', 'search', 'comment': the comment box on Player Search).
function M.openAt(tab)
    V.tab = M.TAB[tab] or V.tab;
    if V.tab > #tabs() then V.tab = M.TAB.friends; end
    if tab == 'search' then V.view = 1; end
    if tab == 'comment' then V.view, V.comment.open, V.comment.loaded = 1, true, false; end
    if V.tab == 3 then social.blackAsk(); end
    if V.tab == 4 then social.autoSearch(); end   -- (none sent while one is under way or still fresh)
    if M.wm then M.wm.open('social'); end
end

-- ---------------------------------------------------------------- who is near

local near = { at = nil, list = {} };

---Players near you: { index, name, dist }, nearest first. Looked up twice a second, not every frame.
function M.nearby()
    local t = M.now();
    if near.at and t - near.at < 0.5 and t >= near.at then return near.list; end
    near.at, near.list = t, M.nearbyNow();
    return near.list;
end

function M.nearbyNow()
    local out = {};
    local me = M.myIndex();
    for idx = 0x400, 0x8FF do
        if idx ~= me then
            local ok, e = pcall(game.entity, idx);
            if ok and e and e.isPC and e.dist > 0 and e.dist <= M.NEAR then out[#out + 1] = e; end
        end
    end
    table.sort(out, function (a, b) return a.dist < b.dist; end);
    return out;
end

---Someone's index in the world around you (0: not here).
M.indexOf = function (name)
    name = tostring(name or ''):lower();
    if name == '' then return 0; end
    for idx = 0x400, 0x8FF do
        local ok, e = pcall(game.entity, idx);
        if ok and e and e.isPC and e.name:lower() == name then return idx; end
    end
    return 0;
end

---Someone's menu (tell, invite, trade, blacklist...): at their index when here, by name otherwise.
local function menuFor(name)
    local idx = M.indexOf(name);
    pcall(function () require('modules.ui.interact').menu(idx, { name = name, index = idx }); end);
end
M.menuFor = menuFor;

-- ---------------------------------------------------------------- Player Search

---A row's status marks: { text, colour, what } (seeking a party, away, leader, in a party, mentor, anonymous).
function M.marks(e)
    local f, F = e.flags or 0, social.FLAG;
    local out = {};
    local function on(b) return bit.band(f, b) ~= 0; end
    if on(F.seeking) then out[#out + 1] = { 'LFP', theme.C.good, 'Seeking a party' }; end
    if on(F.away) then out[#out + 1] = { 'AFK', theme.C.dim, 'Away' }; end
    if on(F.leader) then out[#out + 1] = { 'LDR', theme.C.gold, 'Party leader' };
    elseif on(F.party) then out[#out + 1] = { 'PT', theme.C.dim, 'In a party' }; end
    if on(F.mentor) then out[#out + 1] = { 'M', theme.C.accent, 'Mentor' }; end
    if e.anon then out[#out + 1] = { 'ANON', theme.C.dim, 'Anonymous' }; end
    return out;
end

---"WAR75/NIN37" (or "WAR75"), '' when anonymous.
function M.jobText(e)
    if not e.mjob or e.mjob == 0 then return ''; end
    local t = ('%s%d'):format(game.job(e.mjob), e.mlvl or 0);
    if e.sjob and e.sjob > 0 then t = t .. ('/%s%d'):format(game.job(e.sjob), e.slvl or 0); end
    return t;
end

function M.nationText(e)
    if not e.nation or not social.NATIONS[e.nation] then return ''; end
    return e.rank and e.rank > 0 and ('%s %d'):format(social.NATIONS[e.nation], e.rank) or social.NATIONS[e.nation];
end

local function columns(x, w)
    local s = theme.s;
    local c = {
        { key = 'name', label = 'NAME', w = 0.30 }, { key = 'job', label = 'JOB', w = 0.17 },
        { key = 'area', label = 'LOCATION', w = 0.23 }, { key = 'race', label = 'RACE', w = 0.12 },
        { key = 'nation', label = 'NATION', w = 0.12 }, { key = 'lang', label = 'LANG.', w = 0.06 },
    };
    local cx = x;
    for _, col in ipairs(c) do col.x0 = cx; cx = cx + w * col.w; col.x1 = cx; end
    c[#c].x1 = x + w - 4 * s;
    return c;
end

local function tipFor(e)
    local lines = { { e.name, theme.C.title, 15, true } };
    local j = M.jobText(e);
    if j ~= '' then lines[#lines + 1] = { j, theme.C.text, 13 }; end
    local where = social.zoneOf(e.zone);
    if where ~= '' then lines[#lines + 1] = { where, theme.C.dim, 13 }; end
    for _, m in ipairs(M.marks(e)) do lines[#lines + 1] = { m[3], m[2], 12 }; end
    if bit.band(e.flags or 0, social.FLAG.comment) ~= 0 and e.id then
        local c = social.comment(e.id);
        local kind = social.commentType(e.comment or 0);
        if kind and (e.comment or 0) ~= 0 then lines[#lines + 1] = { kind, theme.C.gold, 12 }; end
        if c and c.text ~= '' then lines[#lines + 1] = { c.text, theme.C.text, 13 };
        elseif c and c.busy then lines[#lines + 1] = { '...', theme.C.dim, 12 }; end
    end
    lines[#lines + 1] = { 'Right-click: menu', theme.C.dim, 12 };
    return lines;
end

local function resultRows(ldl, lx, ry, lw, list, cols)
    local s = theme.s;
    local cur = game.targetIndex();
    local okT, te = pcall(game.entity, cur);
    local targetName = okT and te and te.name or nil;
    for n, e in ipairs(list) do
        imgui.SetCursorScreenPos({ lx, ry });
        local _, _, hover = W.hit('##scr' .. n, lw, ROW * s);
        if W.shown() then
            if targetName == e.name then ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + ROW * s }, theme.u32(theme.C.select), 4 * s);
            elseif hover then ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + ROW * s }, theme.u32(theme.C.hover), 4 * s); end
            local ty = ry + 6 * s;
            local nx = cols[1].x0 + 6 * s;
            W.text(ldl, nx, ty, e.name, theme.C.player, 14);
            local mx = nx + W.measure(e.name, 14) + 6 * s;
            for _, m in ipairs(M.marks(e)) do
                if mx + W.measure(m[1], 10, true) > cols[1].x1 - 4 * s then break; end
                W.text(ldl, mx, ty + 3 * s, m[1], m[2], 10, true);
                mx = mx + W.measure(m[1], 10, true) + 5 * s;
            end
            if bit.band(e.flags or 0, social.FLAG.comment) ~= 0 then
                ldl:AddCircleFilled({ cols[1].x1 - 8 * s, ry + ROW * s / 2 }, 3 * s, theme.u32(theme.C.accent), 8);
            end
            W.text(ldl, cols[2].x0 + 6 * s, ty, M.jobText(e), theme.C.text, 13, 'number');
            W.text(ldl, cols[3].x0 + 6 * s, ty, social.zoneOf(e.zone), theme.C.text, 13);
            W.text(ldl, cols[4].x0 + 6 * s, ty, social.raceName(e.race), theme.C.dim, 13);
            W.text(ldl, cols[5].x0 + 6 * s, ty, M.nationText(e), theme.C.dim, 13);
            W.text(ldl, cols[6].x0 + 6 * s, ty, social.langs(e.lang), theme.C.dim, 13);
            if hover then W.tip(tipFor(e)); end
        end
        if imgui.IsItemClicked(0) and M.targeting then
            local idx = M.indexOf(e.name);
            if idx ~= 0 then M.targeting.set(idx); end
        end
        if imgui.IsItemClicked(1) then menuFor(e.name); end
        ry = ry + ROW * s;
    end
    return ry;
end

local function nearRows(ldl, lx, ry, lw)
    local s = theme.s;
    local list = M.nearby();
    local cur = game.targetIndex();
    for n, e in ipairs(list) do
        imgui.SetCursorScreenPos({ lx, ry });
        local _, _, hover = W.hit('##sn' .. n, lw, ROW * s);
        if e.index == cur then
            ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + ROW * s }, theme.u32(theme.C.select), 4 * s);
        elseif hover then
            ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + ROW * s }, theme.u32(theme.C.hover), 4 * s);
        end
        W.text(ldl, lx + 10 * s, ry + 6 * s, e.name, theme.C.player, 14);
        W.textRight(ldl, lx + lw - 10 * s, ry + 7 * s, ('%.1f y'):format(e.dist), theme.C.dim, 12, 'number');
        if imgui.IsItemClicked(0) and M.targeting then M.targeting.set(e.index); end
        if imgui.IsItemClicked(1) then pcall(function () require('modules.ui.interact').menu(e.index); end); end
        ry = ry + ROW * s;
    end
    if #list == 0 then W.text(ldl, lx + 6 * s, ry + 4 * s, 'Nobody near you.', theme.C.dim, 14); ry = ry + 28 * s; end
    return ry;
end

---The comment box: your search comment's type and text; Set, Clear, Close. Its height.
local function commentBox(dl, x, y, w)
    local s = theme.s;
    local c = V.comment;
    if not c.loaded then
        local mine = social.myComment();
        if mine and not mine.busy then c.text[1], c.loaded = mine.text or '', true; end
        if not mine then c.loaded = true; end
    end
    local h = 78 * s;
    panel(dl, x, y, x + w, y + h);
    W.label(dl, x + 10 * s, y + 12 * s, 'COMMENT', 13);
    local items = {};
    for _, t in ipairs(social.COMMENT_TYPES) do items[#items + 1] = { t[1], t[2] }; end
    imgui.SetCursorScreenPos({ x + 90 * s, y + 8 * s });
    W.dropdown('##sccomkind', social.commentType(c.kind) or 'None', 280 * s, M.items(items), c.kind, function (k) c.kind = k; end);
    imgui.SetCursorScreenPos({ x + 10 * s, y + 42 * s });
    local entered = input('##sccomtext', 'Your search comment', c.text, social.COMMENT_MAX + 1, w - 20 * s - 3 * 86 * s);
    local bw = 80 * s;
    local bx = x + w - 3 * (bw + 6 * s) - 4 * s;
    imgui.SetCursorScreenPos({ bx, y + 40 * s });
    if W.button('##sccomset', 'Set', bw, 28 * s) or entered then
        local t = text(c.text);
        social.setComment(t, t == '' and 0 or (c.kind ~= 0 and c.kind or 0x73));
    end
    imgui.SetCursorScreenPos({ bx + bw + 6 * s, y + 40 * s });
    if W.button('##sccomclr', 'Clear', bw, 28 * s) then c.text[1] = ''; social.setComment('', 0); end
    imgui.SetCursorScreenPos({ bx + 2 * (bw + 6 * s), y + 40 * s });
    if W.button('##sccomx', 'Close', bw, 28 * s) then c.open = false; end
    return h + 8 * s;
end

local function searchPage(dl, x, y, w, h)
    local s = theme.s;
    local f = V.f;
    local res = social.res;
    local items = res and res.items or {};
    -- the top: Results / Near you, then the filters
    imgui.SetCursorScreenPos({ x, y });
    V.view = W.segmented('##scview', { 'Results', 'Near you' }, V.view, 200 * s);
    if V.view == 1 then
        local fx = x + 212 * s;
        imgui.SetCursorScreenPos({ fx, y });
        input('##scfind', 'Filter names', f.text, 16, 150 * s, 0);
        local jobs, zones = social.choices(items);
        local jt, zt = 'Any job', 'Any area';
        for _, j in ipairs(jobs) do if j[1] == f.job then jt = j[2]; end end
        for _, z in ipairs(zones) do if z[1] == f.zone then zt = z[2]; end end
        imgui.SetCursorScreenPos({ fx + 158 * s, y });
        W.dropdown('##scjob', jt, 110 * s, M.items(jobs), f.job, function (k) f.job = k; end);
        imgui.SetCursorScreenPos({ fx + 274 * s, y });
        W.dropdown('##sczone', zt, 170 * s, M.items(zones), f.zone, function (k) f.zone = k; end);
        imgui.SetCursorScreenPos({ fx + 452 * s, y + 1 * s });
        f.seeking = W.toggle('##scseek', 'LFP', f.seeking);
        if imgui.IsItemHovered() then W.tip({ { 'Seeking a party only', theme.C.dim, 12 } }); end
    end
    local top = y + 36 * s;
    if V.comment.open then top = top + commentBox(dl, x, top, w); end
    local footer = 40 * s;
    local list = V.view == 1 and social.view(items, { text = text(f.text), job = f.job, zone = f.zone,
        seeking = f.seeking, order = f.order, desc = f.desc }) or nil;
    -- the headers
    local cols = columns(x + 6 * s, w - 12 * s);
    if V.view == 1 then
        W.sortHeaders(dl, top + 4 * s, cols, f.order, f.desc, function (key)
            if f.order == key then f.desc = not f.desc; else f.order, f.desc = key, false; end
        end);
    else
        W.text(dl, x + 12 * s, top + 4 * s, 'NAME', theme.C.head, 12, true);
        W.textRight(dl, x + w - 16 * s, top + 4 * s, 'DISTANCE', theme.C.head, 12, true);
    end
    local ly = top + 24 * s;
    dl:AddLine({ x, ly - 2 * s }, { x + w, ly - 2 * s }, theme.u32(theme.C.rule), 1 * s);
    imgui.SetCursorScreenPos({ x, ly });
    if imgui.BeginChild('##sclist', { w, y + h - footer - ly }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 14 * s;
        if V.view == 2 then
            ry = nearRows(ldl, lx, ry, lw);
        else
            ry = resultRows(ldl, lx, ry, lw, list, columns(lx, lw));
            local msg;
            if not res then msg = 'Searching...';
            elseif res.busy then msg = 'Searching...';
            elseif res.err and res.game then msg = 'The game\'s search did not answer (' .. tostring(res.err) .. ').';
            elseif res.err then msg = 'The search server did not answer (' .. tostring(res.err) .. ').';
            elseif #items == 0 then msg = 'Nobody found.';
            elseif #list == 0 then msg = 'Nothing matches the filters.'; end
            if msg then
                W.textCentre(ldl, lx + lw / 2, ry + 40 * s, msg, theme.C.dim, 14);
                ry = ry + 70 * s;
            end
        end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    -- the footer
    local fy = y + h - footer + 8 * s;
    dl:AddLine({ x, fy - 6 * s }, { x + w, fy - 6 * s }, theme.u32(theme.C.rule), 1 * s);
    imgui.SetCursorScreenPos({ x, fy });
    if W.button('##sccond', 'Search Conditions', 180 * s, 28 * s) and M.wm then M.wm.toggle('searchcond'); end
    if not social.searchOff() then   -- (the live game: its comments and status are its own, /seacom)
        imgui.SetCursorScreenPos({ x + 188 * s, fy });
        if W.button('##sccom', 'Comment', 110 * s, 28 * s) then
            V.comment.open = not V.comment.open;
            V.comment.loaded = false;
        end
        M.myStatus(x + 312 * s, fy + 2 * s);
    end
    if V.view == 1 and res and not res.busy and not res.err then
        local counter = ('%d/%d'):format(#items, res.total or #items);
        W.counter(dl, x + w - 10 * s, fy + 4 * s, counter, 16);
        if (res.total or 0) > #items then
            W.textRight(dl, x + w - 10 * s - W.measure(counter, 16, 'counter') - 12 * s, fy + 7 * s,
                ('Up to %d shown.'):format(social.SHOWN), theme.C.dim, 12);
        end
    end
end

---Your own search status, as the server last told it: Looking for party, Anonymous, Away (each a toggle the
---game's own 0x0DC sets, as its menus and /anon, /away do; drawn from the server's answer, not from the click).
M.MINE = { { 'seeking', 'Looking for party', 'Shown as seeking a party' }, { 'anon', 'Anonymous', 'Job, level and nation hidden' },
    { 'away', 'Away', 'Shown as away' } };
function M.myStatus(x, y)
    local s = theme.s;
    local me = social.me;
    for k, m in ipairs(M.MINE) do
        imgui.SetCursorScreenPos({ x, y });
        local was = me and me[m[1]] or false;
        local now = W.toggle('##scme' .. m[1], m[2], was);
        if imgui.IsItemHovered() then
            W.tip({ { m[3], theme.C.text, 12 }, me == nil and { 'Not known yet: shown after a zone or a change.', theme.C.dim, 12 } or nil });
        end
        if now ~= was then social.setMine(m[1], now); end
        x = x + 24 * s + W.measure(m[2], 13) + 18 * s;
    end
end

-- ---------------------------------------------------------------- Blacklist

---Your target when it is another player: its name, else nil.
M.targetName = function ()
    local idx = game.targetIndex();
    if not idx or idx == 0 or idx == M.myIndex() then return nil; end
    local e = game.entity(idx);
    return e and e.isPC and e.name or nil;
end

local function blackPage(dl, x, y, w, h)
    local s = theme.s;
    local b = V.black;
    local list = social.blackView(text(b.find), b.desc);
    -- add
    W.label(dl, x, y + 5 * s, 'ADD', 13);
    imgui.SetCursorScreenPos({ x + 48 * s, y });
    local entered = input('##blkadd', 'A name', b.add, 16, w - 48 * s - 2 * 116 * s - 12 * s);
    imgui.SetCursorScreenPos({ x + w - 2 * 116 * s - 6 * s, y - 2 * s });
    if W.button('##blkaddb', 'Add', 116 * s, 28 * s) or entered then
        local ok, why = social.blackEdit(text(b.add));
        if ok then b.add[1] = ''; elseif why then social.black.msg, social.black.msgAt = why, social.now(); end
    end
    local tn = M.targetName();
    imgui.SetCursorScreenPos({ x + w - 116 * s, y - 2 * s });
    if W.button('##blkaddt', 'Add target', 116 * s, 28 * s, tn == nil) and tn then
        local ok, why = social.blackEdit(tn);
        if not ok and why then social.black.msg, social.black.msgAt = why, social.now(); end
    end
    if tn == nil and imgui.IsItemHovered() then W.tip({ { 'Target a player first.', theme.C.dim, 12 } }); end
    -- filter
    local fy = y + 38 * s;
    imgui.SetCursorScreenPos({ x, fy });
    input('##blkfind', 'Filter names', b.find, 16, 220 * s, 0);
    -- the list
    local top = fy + 36 * s;
    W.sortHeaders(dl, top, { { key = 'name', label = 'NAME', x0 = x + 6 * s, x1 = x + w - 6 * s } }, 'name', b.desc,
        function () b.desc = not b.desc; end);
    local ly = top + 20 * s;
    dl:AddLine({ x, ly - 2 * s }, { x + w, ly - 2 * s }, theme.u32(theme.C.rule), 1 * s);
    local footer = 34 * s;
    imgui.SetCursorScreenPos({ x, ly });
    if imgui.BeginChild('##blklist', { w, y + h - footer - ly }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 14 * s;
        for n, e in ipairs(list) do
            imgui.SetCursorScreenPos({ lx, ry });
            local _, _, hover = W.hit('##blk' .. n, lw - 96 * s, ROW * s);
            if hover then ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + ROW * s }, theme.u32(theme.C.hover), 4 * s); end
            W.text(ldl, lx + 10 * s, ry + 6 * s, e.name, theme.C.text, 14);
            if imgui.IsItemClicked(1) then menuFor(e.name); end
            imgui.SetCursorScreenPos({ lx + lw - 90 * s, ry + 1 * s });
            if W.button('##blkrm' .. n, 'Remove', 90 * s, (ROW - 2) * s) then social.blackEdit(e.name, true); end
            ry = ry + ROW * s;
        end
        if #list == 0 then
            local msg = not social.black.got and 'Asking the server...'
                or (#social.black.list == 0 and 'Nobody on your blacklist.' or 'Nothing matches.');
            W.textCentre(ldl, lx + lw / 2, ry + 30 * s, msg, theme.C.dim, 14);
            ry = ry + 60 * s;
        end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    local by = y + h - footer + 8 * s;
    dl:AddLine({ x, by - 6 * s }, { x + w, by - 6 * s }, theme.u32(theme.C.rule), 1 * s);
    local bl = social.black;
    if bl.msg and bl.msgAt and social.now() - bl.msgAt < 6 then W.text(dl, x, by + 4 * s, bl.msg, theme.C.text, 13); end
    local counter = tostring(#bl.list);
    W.counter(dl, x + w - 10 * s, by + 2 * s, counter, 16);
end

-- ---------------------------------------------------------------- Friend List

---A friend's status: { text, colour }.
function M.friendStatus(e)
    if e.online then return { 'Online', theme.C.good }; end
    return { 'Offline', theme.C.dim };
end

local function friendCols(x, w)
    local c = {
        { key = 'name', label = 'NAME', w = 0.28 }, { key = 'status', label = 'STATUS', w = 0.14 },
        { key = 'job', label = 'JOB', w = 0.17 }, { key = 'area', label = 'LOCATION', w = 0.27 },
        { key = 'race', label = 'RACE', w = 0.14 },
    };
    local cx = x;
    for _, col in ipairs(c) do col.x0 = cx; cx = cx + w * col.w; col.x1 = cx; end
    c[#c].x1 = x + w - 4 * theme.s;
    return c;
end

local function friendTip(e)
    local st = M.friendStatus(e);
    local lines = { { e.name, theme.C.title, 15, true }, { st[1], st[2], 13 } };
    if e.anon then lines[#lines + 1] = { 'Anonymous', theme.C.dim, 12 };
    else
        local j = M.jobText(e);
        if j ~= '' then lines[#lines + 1] = { j, theme.C.text, 13 }; end
    end
    local where = e.zone and social.zoneOf(e.zone) or '';
    if where ~= '' then lines[#lines + 1] = { where, theme.C.dim, 13 }; end
    lines[#lines + 1] = { 'Right-click: menu', theme.C.dim, 12 };
    return lines;
end

---The requests to you (XI Forever), above the list: a name, Accept, Decline. Returns the y below them.
function M.requestRows(ldl, lx, ry, lw)
    local s = theme.s;
    local friends = require('modules.ui.friends');
    local reqs = friends.requests();
    if #reqs == 0 then return ry; end
    W.text(ldl, lx + 6 * s, ry + 4 * s, 'REQUESTS', theme.C.head, 12, true);
    ry = ry + 22 * s;
    for n, r in ipairs(reqs) do
        W.glowDot(ldl, lx + 9 * s, ry + ROW * s / 2, 3.5 * s);
        W.text(ldl, lx + 20 * s, ry + 6 * s, r.name, theme.C.player, 14);
        local bw = 90 * s;
        imgui.SetCursorScreenPos({ lx + lw - 2 * bw - 8 * s, ry + 2 * s });
        if W.button('##flacc' .. n, 'Accept', bw, ROW * s - 4 * s) then friends.accept(r); end
        imgui.SetCursorScreenPos({ lx + lw - bw, ry + 2 * s });
        if W.button('##fldec' .. n, 'Decline', bw, ROW * s - 4 * s) then friends.decline(r); end
        ry = ry + ROW * s;
    end
    ldl:AddLine({ lx, ry + 3 * s }, { lx + lw, ry + 3 * s }, theme.u32(theme.C.rule), 1 * s);
    return ry + 8 * s;
end

local function friendsPage(dl, x, y, w, h)
    local s = theme.s;
    local fv = V.friends;
    local friends = require('modules.ui.friends');
    local all = friends.list();
    -- filters
    imgui.SetCursorScreenPos({ x, y });
    input('##flfind', 'Filter names', fv.find, 16, 220 * s, 0);
    imgui.SetCursorScreenPos({ x + 232 * s, y + 1 * s });
    fv.online = W.toggle('##flon', 'Online', fv.online);
    if imgui.IsItemHovered() then W.tip({ { 'Online friends only', theme.C.dim, 12 } }); end
    local list = friends.view(all, { text = text(fv.find), online = fv.online, order = fv.order, desc = fv.desc },
        social.zoneOf);
    -- headers
    local top = y + 36 * s;
    local cols = friendCols(x + 6 * s, w - 12 * s);
    W.sortHeaders(dl, top + 4 * s, cols, fv.order, fv.desc, function (key)
        if fv.order == key then fv.desc = not fv.desc; else fv.order, fv.desc = key, false; end
    end);
    local ly = top + 24 * s;
    dl:AddLine({ x, ly - 2 * s }, { x + w, ly - 2 * s }, theme.u32(theme.C.rule), 1 * s);
    local footer = 34 * s;
    imgui.SetCursorScreenPos({ x, ly });
    if imgui.BeginChild('##fllist', { w, y + h - footer - ly }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 14 * s;
        local rc = friendCols(lx, lw);
        ry = M.requestRows(ldl, lx, ry, lw);
        for n, e in ipairs(list) do
            imgui.SetCursorScreenPos({ lx, ry });
            local _, _, hover = W.hit('##fl' .. n, lw, ROW * s);
            if W.shown() then
                if hover then ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + ROW * s }, theme.u32(theme.C.hover), 4 * s); end
                local ty = ry + 6 * s;
                local st = M.friendStatus(e);
                local on = friends.online(e);
                ldl:AddCircleFilled({ rc[1].x0 + 9 * s, ry + ROW * s / 2 }, 4 * s, theme.u32(st[2]), 10);
                W.text(ldl, rc[1].x0 + 20 * s, ty, e.name, on and theme.C.player or theme.C.dim, 14);
                W.text(ldl, rc[2].x0 + 6 * s, ty, st[1], st[2], 13);
                if on then
                    W.text(ldl, rc[3].x0 + 6 * s, ty, e.anon and 'Anon.' or M.jobText(e), theme.C.text, 13, 'number');
                    W.text(ldl, rc[4].x0 + 6 * s, ty, e.zone and social.zoneOf(e.zone) or '', theme.C.text, 13);
                    W.text(ldl, rc[5].x0 + 6 * s, ty, e.anon and '' or social.raceName(e.race), theme.C.dim, 13);
                end
                if hover then W.tip(friendTip(e)); end
            end
            local who = e.name;
            if imgui.IsItemClicked(0) and M.targeting then
                local idx = M.indexOf(who);
                if idx ~= 0 then M.targeting.set(idx); end
            end
            if imgui.IsItemClicked(1) then menuFor(who); end
            ry = ry + ROW * s;
        end
        if #list == 0 then
            local msg = not all and "XI:HQ can't read the friend list."
                or (#all == 0 and 'Nobody on your friend list.' or 'Nothing matches.');
            W.textCentre(ldl, lx + lw / 2, ry + 30 * s, msg, theme.C.dim, 14);
            ry = ry + 60 * s;
        end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    local by = y + h - footer + 8 * s;
    dl:AddLine({ x, by - 6 * s }, { x + w, by - 6 * s }, theme.u32(theme.C.rule), 1 * s);
    if all then
        local n = 0;
        for _, e in ipairs(all) do if friends.online(e) then n = n + 1; end end
        local counter = ('%d/%d'):format(n, #all);
        W.counter(dl, x + w - 10 * s, by + 2 * s, counter, 16);
        W.textRight(dl, x + w - 10 * s - W.measure(counter, 16, 'counter') - 12 * s, by + 5 * s, 'Online', theme.C.dim, 12);
    end
    if not friends.canRemove() then W.text(dl, x + 10 * s, by + 5 * s, friends.NOTE, theme.C.dim, 12); end
end

-- ---------------------------------------------------------------- the window

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    imgui.SetCursorScreenPos({ win.x, win.y + 2 * s });
    local list = tabs();
    if V.tab > #list then V.tab = M.TAB.friends; end
    local was = V.tab;
    V.tab = W.tabs('##soctabs', list, V.tab, win.w,
        { [M.TAB.friends] = require('modules.ui.friends').waiting() });
    if V.tab == 3 and was ~= 3 then social.blackAsk(); end
    if V.tab == 4 and was ~= 4 then social.autoSearch(); end
    local x, y = win.x, win.y + 42 * s;
    local h = win.y + win.h - y - 4 * s;
    if V.tab == 1 then require('modules.ui.windows.members').partyPage(dl, x, y, win.w, h);
    elseif V.tab == 2 then friendsPage(dl, x, y, win.w, h);
    elseif V.tab == 3 then blackPage(dl, x, y, win.w, h);
    else searchPage(dl, x, y, win.w, h); end
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

M.def = { id = 'social', title = 'Social', w = 860, h = 600, x = 0.26, y = 0.16, draw = draw,
    onOpen = function ()
        pcall(function () require('modules.ui.friends').pollRequests(true); end);   -- (XI Forever: requests to you)
        if V.tab > #tabs() then V.tab = M.TAB.friends; end
        if V.tab == 3 then social.blackAsk(); end
        if V.tab == 4 then social.autoSearch(); end
    end };

-- ---------------------------------------------------------------- the Search window (conditions)

local WHERE = { 'world', 'here', 'region' };

---{ { key, label } } pairs as the dropdown's items ({ key =, label = }).
function M.items(list)
    local out = {};
    for i, p in ipairs(list) do out[i] = { key = p[1], label = tostring(p[2] or ''), note = p[3] }; end
    return out;
end

---Every job, 'Any' first: names, the short form on the right.
function M.jobItems()
    local out = { { key = 0, label = 'Any' } };
    for i, j in ipairs(game.JOBS) do out[#out + 1] = { key = i, label = game.JOB_NAMES[i] or j, note = j }; end
    return out;
end

function M.regions()
    local out = {};
    for id, n in pairs(require('lib.regions').NAMES) do out[#out + 1] = { id, n }; end
    table.sort(out, function (a, b) return a[2] < b[2]; end);
    return out;
end

---Runs the form's search and shows it.
function M.execute()
    local c = social.cond;
    c.name = social.cleanName(text(V.form.name));
    social.search(c);
    V.tab, V.view = 4, 1;
    if M.wm then M.wm.open('social'); M.wm.close('searchcond'); end
end

local function formDraw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local c = social.cond;
    local x, y, w = win.x, win.y + 6 * s, win.w;
    local lx, fx = x, x + 150 * s;
    local fw = w - 150 * s;
    local row = 40 * s;
    -- name
    W.label(dl, lx, y + 5 * s, 'NAME', 14);
    imgui.SetCursorScreenPos({ fx, y });
    local entered = input('##sfname', 'Any (the start of a name)', V.form.name, 16, math.min(fw, 260 * s));
    y = y + row;
    -- job
    W.label(dl, lx, y + 5 * s, 'JOB', 14);
    imgui.SetCursorScreenPos({ fx, y });
    W.dropdown('##sfjob', c.job == 0 and 'Any' or (game.JOB_NAMES[c.job] or game.job(c.job)), 220 * s, M.jobItems(), c.job,
        function (k) c.job = k; end, { search = true, rows = 12 });
    y = y + row;
    -- level
    W.label(dl, lx, y + 5 * s, 'LEVEL', 14);
    local step = imgui.GetIO().KeyShift and 10 or 1;
    W.text(dl, fx, y + 5 * s, 'Min', theme.C.dim, 13);
    imgui.SetCursorScreenPos({ fx + 36 * s, y });
    local d1 = W.stepper('##sflo', tostring(c.lo), 110 * s);
    W.text(dl, fx + 160 * s, y + 5 * s, 'Max', theme.C.dim, 13);
    imgui.SetCursorScreenPos({ fx + 196 * s, y });
    local d2 = W.stepper('##sfhi', tostring(c.hi), 110 * s);
    if d1 ~= 0 then c.lo = math.max(1, math.min(99, c.lo + d1 * step)); end
    if d2 ~= 0 then c.hi = math.max(1, math.min(99, c.hi + d2 * step)); end
    y = y + row;
    -- location
    W.label(dl, lx, y + 5 * s, 'LOCATION', 14);
    imgui.SetCursorScreenPos({ fx, y });
    local wi = 1;
    for i, v in ipairs(WHERE) do if c.where == v then wi = i; end end
    wi = W.segmented('##sfwhere', { 'World', 'This area', 'Region' }, wi, math.min(fw, 330 * s));
    c.where = WHERE[wi];
    y = y + 34 * s;
    if c.where == 'region' then
        local regions = M.regions();
        local rn = c.region and require('lib.regions').NAMES[c.region] or 'Pick a region';
        imgui.SetCursorScreenPos({ fx, y });
        W.dropdown('##sfregion', rn, 260 * s, M.items(regions), c.region, function (k) c.region = k; end, { search = true, rows = 12 });
        y = y + 34 * s;
    end
    y = y + 6 * s;
    -- race
    W.label(dl, lx, y + 5 * s, 'RACE', 14);
    local races = { { -1, 'Any' } };
    for i, r in ipairs(social.RACE_PICK) do races[#races + 1] = { i - 1, r }; end
    imgui.SetCursorScreenPos({ fx, y });
    W.dropdown('##sfrace', c.race and social.RACE_PICK[c.race + 1] or 'Any', 160 * s, M.items(races), c.race or -1,
        function (k) c.race = k >= 0 and k or nil; end);
    y = y + row;
    -- nation
    W.label(dl, lx, y + 5 * s, 'NATION', 14);
    local nations = { { -1, 'Any' } };
    for i = 0, 2 do nations[#nations + 1] = { i, social.NATIONS[i] }; end
    imgui.SetCursorScreenPos({ fx, y });
    W.dropdown('##sfnation', c.nation and social.NATIONS[c.nation] or 'Any', 160 * s, M.items(nations), c.nation or -1,
        function (k) c.nation = k >= 0 and k or nil; end);
    y = y + row;
    -- status
    W.label(dl, lx, y + 5 * s, 'STATUS', 14);
    imgui.SetCursorScreenPos({ fx, y + 1 * s });
    c.seeking = W.toggle('##sfseek', 'Seeking a party', c.seeking == true);
    y = y + row;
    -- Reset, Execute, Cancel
    local by = win.y + win.h - 40 * s;
    dl:AddLine({ x, by - 10 * s }, { x + w, by - 10 * s }, theme.u32(theme.C.rule), 1 * s);
    local bw = 140 * s;
    imgui.SetCursorScreenPos({ x, by });
    if W.button('##sfreset', 'Reset', bw, 30 * s) then
        social.cond = social.defaults();
        V.form.name[1] = '';
    end
    imgui.SetCursorScreenPos({ x + w - 2 * bw - 10 * s, by });
    local go = W.button('##sfgo', 'Execute', bw, 30 * s, c.where == 'region' and not c.region);
    imgui.SetCursorScreenPos({ x + w - bw, by });
    if W.button('##sfcancel', 'Cancel', bw, 30 * s) and M.wm then M.wm.close('searchcond'); end
    if go or (entered and not (c.where == 'region' and not c.region)) then M.execute(); end
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

M.formDef = { id = 'searchcond', title = 'Search', w = 560, h = 460, x = 0.30, y = 0.10, draw = formDraw,
    onOpen = function () V.form.name[1] = social.cond.name or ''; end };

return M;
