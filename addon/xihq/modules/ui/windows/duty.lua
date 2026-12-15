--[[
* XIHQ - the Duty Tracker: a HUD element (moved, sized and hidden in HUD Layout) with your current mission and
* the quests under way in one area, each a title in the accent colour with what to do under it.
*
* Arrows on each heading switch the storyline (missions the server reports as begun) and the area (those
* with quests under way). The choice is kept in the settings (settings.ui.duty: story, area, quests).
* A click on an entry opens it in the Journal; the button at its right looks it up on the wiki (wikibtn).
* The text is the Journal's: the game's own log (modules/ui/journal).
*
* Under them, Records of Eminence: the objectives you've set (settings.ui.duty.roe of them, 0-5), each with its
* progress, in the server's order; one untracked in the Records of Eminence window is left out. A click opens it
* there.
*
* Never taller than the room above the HUD elements drawn under it (the Main Menu and inventory grid, say:
* where they were drawn last frame, so it follows HUD Layout); past that the list scrolls with the mouse wheel,
* a thin bar at its right while the mouse is on it.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local journal = require('modules.ui.journal');
local wikibtn = require('modules.ui.wikibtn');
local roe     = require('modules.ui.roe');

local M = {};

M.W = 290;                    -- width at 1080p: the minimap's, so it sits square under the compass
M.PAD, M.HEAD, M.TITLE, M.LINE, M.GAP = 8, 22, 22, 17, 6;
M.ARROW = 18;                 -- a heading arrow's square
M.HEAD_SIZE = 14;             -- a heading's text: about the arrows' height, under the names' 15
M.MISSION_LINES, M.QUEST_LINES = 3, 2;   -- objective lines at most
M.ROE_MAX, M.ROE_DEFAULT = 5, 3;         -- Records of Eminence shown: at most, unless set

-- Seam (tests): the clock the layout is kept by.
M.clock = os.clock;

-- ---------------------------------------------------------------- what's shown

---The storylines begun (journal.missions(), current ones; finished ones left out unless the setting says
---otherwise), and the one shown: list, index.
function M.stories()
    local all = {};
    local hide = rawget(journal.duty(), 'hide_finished') ~= false;
    for _, it in ipairs(journal.missions().list) do
        if it.current and not (hide and journal.finished(it)) then all[#all + 1] = it; end
    end
    local want, at = rawget(journal.duty(), 'story'), nil;
    for n, it in ipairs(all) do if it.story == want then at = n; end end
    return all, at or journal.homeStory(all);   -- nothing picked (or gone): your nation's, else the earliest
end

---The quest areas with quests under way ({ area, quests }), and the one shown: list, index.
function M.areas()
    local all = {};
    for _, a in ipairs(journal.AREAS) do
        local q = journal.quests(a);
        if #q.current > 0 then all[#all + 1] = { area = a, quests = q.current }; end
    end
    local want, at = tonumber(rawget(journal.duty(), 'area')), nil;
    for n, it in ipairs(all) do if it.area.log == want then at = n; end end
    if not at and all[1] then   -- nothing picked (or gone): your nation's, else the first in release order
        local home = journal.AREAS[journal.homeArea()];
        at = 1;
        for n, it in ipairs(all) do if it.area == home then at = n; end end
    end
    return all, at;
end

---How many quests are shown (the setting, 0-5).
function M.count()
    local n = tonumber(rawget(journal.duty(), 'quests')) or journal.DUTY_QUESTS;
    return math.max(0, math.min(journal.DUTY_QUESTS, math.floor(n)));
end

---How many Records of Eminence objectives are shown (the setting, 0-5).
function M.roeCount()
    local n = tonumber(rawget(journal.duty(), 'roe')) or M.ROE_DEFAULT;
    return math.max(0, math.min(M.ROE_MAX, math.floor(n)));
end

---The objectives set and tracked, named (roe.info), in the server's order.
function M.roeTracked()
    local out = {};
    for _, it in ipairs(roe.set()) do
        if roe.tracked(it.id) then out[#out + 1] = roe.info(it.id); end
    end
    return out;
end

---"12 / 200" for an objective set (nil when it has no count).
function M.roeStep(it)
    if not it.goal or it.goal <= 1 then return nil; end
    return ('%d / %d'):format(math.min(it.progress or 0, it.goal), it.goal);
end

---Steps a storyline (kind 'story') or an area ('area') by dir (-1 / 1), wrapping round. Kept in the settings.
function M.step(kind, dir)
    local list, at;
    if kind == 'story' then list, at = M.stories(); else list, at = M.areas(); end
    if not at or #list < 2 then return; end
    local it = list[(at - 1 + dir) % #list + 1];
    local d = journal.duty();
    if kind == 'story' then d.story = it.story; else d.area = it.area.log; end
    journal.changed();
    M.cache = nil;
end

-- One entry: { title, step, lines (objective, wrapped and cut), open (for the Journal), wiki (its title), kind }.
local function wrapCut(text, width, size, most)
    if not text or text == '' or most < 1 then return {}; end
    local lines = W.wrap(text, width, size);
    if #lines > most then
        local cut = {};
        for k = 1, most do cut[k] = lines[k]; end
        lines = cut;
        local last = lines[most];
        while #last > 1 and W.measure(last .. '...', size) > width do last = last:sub(1, -2); end
        lines[most] = last:gsub('%s+$', '') .. '...';
    end
    return lines;
end

M.KEEP = 5;   -- seconds a layout is kept while nothing it's built from changes

-- What a layout is built from: the scale, the journal's logs (journal.rev, and whose they are), the Duty Tracker's
-- choices and the typeface. Built again only when one changes, or after M.KEEP seconds: building reads every
-- quest log and wraps the text, too much for every frame (1.5 ms a frame at 4 times a second). Compared one by one
-- with those it was built from (asked three times a frame: a string of them all was made each time).
local N_INPUTS = 13;
local NOW, BUILT = {}, {};
local xivfont;
local function readInputs(d, t)
    local j = journal.S and rawget(journal.S, 'journal');
    xivfont = xivfont or require('modules.ui.xivfont');
    t[1], t[2], t[3], t[4] = theme.s, journal.rev or 0, journal.S, j and rawget(j, 'logs');
    t[5], t[6], t[7] = rawget(d, 'details'), rawget(d, 'hide_finished'), rawget(d, 'story');
    t[8], t[9], t[10], t[11] = rawget(d, 'area'), rawget(d, 'quests'), theme.xivFonts, xivfont.ready;
    t[12], t[13] = roe.rev or 0, rawget(d, 'roe');
end
local function sameInputs()
    for i = 1, N_INPUTS do if NOW[i] ~= BUILT[i] then return false; end end
    return true;
end

---The layout, at the current scale: { mission = { story, count, entry }, area = { name, count, entries },
---h (1080p px) }. Nil when there's nothing to show. Kept while nothing it's built from changes.
function M.layout()
    local now = M.clock();
    local d = journal.duty();
    local det = rawget(d, 'details') ~= false;   -- off: names only
    readInputs(d, NOW);
    if M.cache and sameInputs() and now - M.cache.at < M.KEEP and now >= M.cache.at then return M.cache.out; end
    local s = theme.s or 1;
    local textW = (M.W - 2 * M.PAD - 14) * s;
    local out = { h = M.PAD };
    local function cut(text, most) return det and wrapCut(text, textW, 13, most) or {}; end
    local stories, sAt = M.stories();
    if sAt then
        local it = stories[sAt];
        local m = journal.missionAt(it.log, it.value);
        local steps = m and m.steps or {};
        out.mission = { story = it.story, label = tostring(it.story):upper(), count = #stories, entry = {
            title = it.name, step = det and steps[#steps] or nil, open = { mission = it.story },
            wiki = it.name, kind = 'mission',
            lines = cut(m and journal.objective(m.blocks), M.MISSION_LINES) } };
        local e = out.mission.entry;
        out.h = out.h + M.HEAD + M.TITLE + (e.step and M.LINE or 0) + #e.lines * M.LINE + M.GAP;
    end
    local areas, aAt = M.areas();
    local n = M.count();
    if aAt and n > 0 then
        local a = areas[aAt];
        out.area = { name = a.area.name, count = #areas, total = #a.quests, entries = {} };
        local shown = math.min(n, #a.quests);
        out.area.label = (#a.quests > shown and ('%s  %d / %d'):format(a.area.name, shown, #a.quests)
            or tostring(a.area.name)):upper();
        out.h = out.h + (out.mission and M.GAP or 0) + M.HEAD;
        for k = 1, math.min(n, #a.quests) do
            local q = a.quests[k];
            local t = journal.questText(q.log, q.id);
            local e = { title = q.name, open = { quest = q }, wiki = q.name, kind = 'quest',
                lines = cut(t and journal.objective(t.blocks), M.QUEST_LINES) };
            out.area.entries[#out.area.entries + 1] = e;
            out.h = out.h + M.TITLE + #e.lines * M.LINE + M.GAP;
        end
    end
    local rn = M.roeCount();
    local tracked = rn > 0 and M.roeTracked() or {};
    if #tracked > 0 then
        local shown = math.min(rn, #tracked);
        out.roe = { count = 1, entries = {}, label = (#tracked > shown
            and ('RECORDS OF EMINENCE  %d / %d'):format(shown, #tracked) or 'RECORDS OF EMINENCE') };
        out.h = out.h + ((out.mission or out.area) and M.GAP or 0) + M.HEAD;
        for k = 1, shown do
            local it = tracked[k];
            local e = { title = it.name, step = M.roeStep(it), open = { roe = it.id }, kind = 'roe', lines = {} };
            out.roe.entries[k] = e;
            out.h = out.h + M.TITLE + (e.step and M.LINE or 0) + M.GAP;
        end
    end
    if not out.mission and not out.area and not out.roe then out = nil; end
    if out then out.h = out.h + M.PAD - M.GAP; end
    for i = 1, N_INPUTS do BUILT[i] = NOW[i]; end
    M.cache = { at = now, out = out };
    return out;
end

-- ---------------------------------------------------------------- the room it has

-- Not in the way: what comes and goes (pop-ups, cast bars), and what is placed under the Duty Tracker itself.
M.PASS = { gains = true, castbar = true, targetcast = true, loot = true };
M.GAP_BELOW = 10;    -- 1080p px kept above what's under it
M.MIN_H = 60;        -- never shorter than this (a heading and an entry)
M.scroll = 0;        -- 1080p px scrolled down
M.wm = function () return require('modules.ui.wm'); end   -- (seam: tests)
M.screenH = function ()
    local ok, io = pcall(imgui.GetIO);
    return ok and io and io.DisplaySize and io.DisplaySize.y or nil;
end

---The most height it has (1080p px): to the top of the nearest HUD element drawn under it, or the screen's
---bottom. Nil until it has been drawn once (where it is isn't known before).
function M.maxHeight()
    local info = M.wm().hudInfo or {};
    local me = info.duty;
    if not (me and me.x and me.y and me.w and me.s and me.s > 0) then return nil; end
    local top = me.y + M.HEAD * me.s;   -- (something beside its heading isn't under it)
    local limit = M.screenH();
    for id, i in pairs(info) do
        if id ~= 'duty' and not M.PASS[id] and i.show and i.x and i.y and i.w and i.h and i.w > 0 and i.h > 0
           and i.x < me.x + me.w and i.x + i.w > me.x and i.y >= top then
            if not limit or i.y < limit then limit = i.y; end
        end
    end
    if not limit then return nil; end
    return math.max(M.MIN_H, (limit - me.y) / me.s - M.GAP_BELOW);
end

---Its whole height (1080p px), and the height shown.
function M.fullHeight() local l = M.layout(); return l and l.h or M.HEAD; end
function M.height()
    local full = M.fullHeight();
    local cap = M.maxHeight();
    if cap and full > cap then return cap; end
    return full;
end

---How far it can scroll (1080p px): 0 when all of it shows.
function M.maxScroll() return math.max(0, M.fullHeight() - M.height()); end

---Scrolls by wheel notches (up: positive, as ImGui's), kept within what there is.
M.NOTCH = 40;
function M.wheel(n)
    M.scroll = math.max(0, math.min(M.maxScroll(), M.scroll - (n or 0) * M.NOTCH));
end
function M.visible() return M.layout() ~= nil; end

-- ---------------------------------------------------------------- drawing

-- An arrow button (dir -1: left, 1: right) at x, y, size b. Returns clicked.
local T1, T2, T3 = { 0, 0 }, { 0, 0 }, { 0, 0 };
local function arrow(dl, id, x, y, b, dir)
    T1[1], T1[2] = x, y;
    imgui.SetCursorScreenPos(T1);
    local _, _, hover = W.hit(id, b, b);
    local cx, cy, r = x + b / 2, y + b / 2, b * 0.28;
    local c = theme.u32(hover and theme.C.accent or theme.C.text, hover and 1 or 0.8);
    if dir < 0 then
        T1[1], T1[2], T2[1], T2[2], T3[1], T3[2] = cx + r * 0.6, cy - r, cx + r * 0.6, cy + r, cx - r * 0.8, cy;
    else
        T1[1], T1[2], T2[1], T2[2], T3[1], T3[2] = cx - r * 0.6, cy - r, cx + r * 0.8, cy, cx - r * 0.6, cy + r;
    end
    dl:AddTriangleFilled(T1, T2, T3, c);
    if hover then W.tip({ dir < 0 and 'Previous' or 'Next' }); end
    return imgui.IsItemClicked(0);
end

-- A heading: its arrows together at the left ("< > BASTOK"), the gold label after them. Fixed places: the
-- arrows never move with the label, and the label keeps its x with one choice (no arrows).
function M.labelX(x, s) return x + 2 * (M.ARROW + 2) * s + 4 * s; end
local PREV, NEXT = { story = '##dutypstory', area = '##dutyparea' }, { story = '##dutynstory', area = '##dutynarea' };
local A, B = { 0, 0 }, { 0, 0 };   -- (places for ImGui: read as each call is made)
local function heading(dl, x, y, w, label, count, kind)   -- label: upper case already
    local s = theme.s;
    local b, gap = M.ARROW * s, 2 * s;
    local ay = y + 1 * s;
    if count > 1 then
        if arrow(dl, PREV[kind], x, ay, b, -1) then M.step(kind, -1); end
        if arrow(dl, NEXT[kind], x + b + gap, ay, b, 1) then M.step(kind, 1); end
    end
    local lx = M.labelX(x, s);
    local _, th = W.measure(label, M.HEAD_SIZE, 'label');
    A[1], A[2], B[1], B[2] = lx, y, x + w, y + M.HEAD * s;
    imgui.PushClipRect(A, B, true);
    W.label(dl, lx, ay + (b - th) / 2, label, M.HEAD_SIZE);   -- centred on the arrows
    imgui.PopClipRect();
    return y + M.HEAD * s;
end

-- An entry: its mark and title (the accent colour), the wiki button, its step and objective. The whole of it a
-- click target that opens it in the Journal. Returns the next y.
local wikiIds = {};
local function entry(dl, id, x, y, w, e)
    local s = theme.s;
    local h = (M.TITLE + (e.step and M.LINE or 0) + #e.lines * M.LINE) * s;
    local wiki = e.kind ~= 'roe' and wikibtn.available();
    local bw = wiki and wikibtn.SIZE * s or 0;
    A[1], A[2] = x, y;
    imgui.SetCursorScreenPos(A);
    local _, _, hover = W.hit(id, w - (wiki and bw + 4 * s or 0), h);
    if imgui.IsItemClicked(0) then
        if e.open.roe then pcall(require('modules.ui.windows.roe').show, e.open.roe);
        else pcall(require('modules.ui.windows.journal').show, e.open); end
    end
    if hover then
        dl:AddRectFilled({ x - 4 * s, y }, { x + w, y + h }, theme.u32(theme.C.hover), 4 * s);
        W.tip({ e.open.roe and 'Open in Records of Eminence' or 'Open in the Journal' });
    end
    (W.MARKS.diamond)(dl, x + 6 * s, y + 10 * s, 5 * s, theme.u32(theme.C.accent, 0.95));
    A[1], A[2], B[1], B[2] = x, y, x + w - bw - 4 * s, y + h;
    imgui.PushClipRect(A, B, true);
    W.text(dl, x + 16 * s, y + 2 * s, e.title, theme.C.accent, 15);
    imgui.PopClipRect();
    if wiki then
        local wid = wikiIds[id];
        if not wid then wid = id .. 'wiki'; wikiIds[id] = wid; end
        wikibtn.draw(dl, wid, x + w - bw, y + 2 * s, bw, e.wiki, e.kind);
    end
    local cy = y + M.TITLE * s;
    if e.step then
        W.text(dl, x + 16 * s, cy, e.step, e.kind == 'roe' and theme.C.orange or theme.C.title, 13);
        cy = cy + M.LINE * s;
    end
    local lines = e.lines;
    for i = 1, #lines do
        local line = lines[i];
        W.text(dl, x + 16 * s, cy, line, theme.C.text, 13);
        cy = cy + M.LINE * s;
    end
    return y + h + M.GAP * s;
end

local SHADE, QUEST_IDS, ROE_IDS = { 0, 0, 0 }, {}, {};
local function draw(win)
    local s = win.s;
    local dl = win.dl or imgui.GetWindowDrawList();
    local l = M.layout();
    if not l then return; end
    -- a faint shade so the text reads over anything
    A[1], A[2], B[1], B[2] = win.x, win.y, win.x + win.w, win.y + win.h;
    dl:AddRectFilled(A, B, theme.u32(SHADE, 0.28), 6 * s);
    -- more than fits: the wheel scrolls it while the mouse is on it, a thin bar at its right shows where
    local over = M.maxScroll();
    M.scroll = math.max(0, math.min(over, M.scroll));
    local barW = 0;
    if over > 0 then
        local mx, my = imgui.GetMousePos();
        local on = mx and mx >= win.x and mx < win.x + win.w and my >= win.y and my < win.y + win.h
            and not M.wm().overFramed();
        if on then
            local wheel = imgui.GetIO().MouseWheel or 0;
            if wheel ~= 0 then M.wheel(wheel); end
            barW = 6 * s;
            local full = M.fullHeight();
            local ry0, ry1 = win.y + 4 * s, win.y + win.h - 4 * s;
            local th = math.max(16 * s, (ry1 - ry0) * (win.h / s) / full);
            local ty = ry0 + (M.scroll / over) * (ry1 - ry0 - th);
            local mid = win.x + win.w - 4 * s;
            A[1], A[2], B[1], B[2] = mid - 1.5 * s, ry0, mid + 1.5 * s, ry1;
            dl:AddRectFilled(A, B, theme.u32(SHADE, 0.45), 1.5 * s);
            A[1], A[2], B[1], B[2] = mid - 2 * s, ty, mid + 2 * s, ty + th;
            dl:AddRectFilled(A, B, theme.u32(theme.C.gold, 0.9), 2 * s);
        end
    end
    A[1], A[2], B[1], B[2] = win.x, win.y, win.x + win.w - barW, win.y + win.h;
    imgui.PushClipRect(A, B, true);
    local x, w = win.x + M.PAD * s, win.w - 2 * M.PAD * s - barW;
    local y = win.y + M.PAD * s - M.scroll * s;
    if l.mission then
        y = heading(dl, x, y, w, l.mission.label, l.mission.count, 'story');
        y = entry(dl, '##dutym', x, y, w, l.mission.entry);
    end
    if l.area then
        if l.mission then y = y + M.GAP * s; end
        y = heading(dl, x, y, w, l.area.label, l.area.count, 'area');
        local es = l.area.entries;
        for k = 1, #es do
            local qid = QUEST_IDS[k];
            if not qid then qid = '##dutyq' .. k; QUEST_IDS[k] = qid; end
            y = entry(dl, qid, x, y, w, es[k]);
        end
    end
    if l.roe then
        if l.mission or l.area then y = y + M.GAP * s; end
        y = heading(dl, x, y, w, l.roe.label, 1, 'roe');
        for k, e in ipairs(l.roe.entries) do
            local rid = ROE_IDS[k];
            if not rid then rid = '##dutyr' .. k; ROE_IDS[k] = rid; end
            y = entry(dl, rid, x, y, w, e);
        end
    end
    imgui.PopClipRect();
end

M.def = {
    id = 'duty', label = 'Duty Tracker', hud = true, hudKind = 'duty', w = M.W, h = M.HEAD,
    -- home: under the whole minimap (its X / Y, zone and time lines run a few px past its box), right edges
    -- lined up, following it as it's moved or sized; x, y only if there's no minimap
    x = 0.975, anchorX = 1, y = 0.341, below = { id = 'minimap', gap = 20 },
    height = M.height,
    visible = M.visible,
    draw = draw,
};

return M;
