--[[
* XIHQ - the Duty List: a HUD element (moved, sized and hidden in HUD Layout) with your current mission and
* the quests under way in one area, each a title in the accent colour with what to do under it.
*
* Arrows on each heading switch the storyline (missions the server reports as begun) and the area (those
* with quests under way). The choice is kept in the settings (settings.ui.duty: story, area, quests).
* A click on an entry opens it in the Journal; the button at its right looks it up on the wiki (wikibtn).
* The text is the Journal's: the game's own log (modules/ui/journal).
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local journal = require('modules.ui.journal');
local wikibtn = require('modules.ui.wikibtn');

local M = {};

M.W = 290;                    -- width at 1080p: the minimap's, so it sits square under the compass
M.PAD, M.HEAD, M.TITLE, M.LINE, M.GAP = 8, 22, 22, 17, 6;
M.ARROW = 18;                 -- a heading arrow's square
M.HEAD_SIZE = 14;             -- a heading's text: about the arrows' height, under the names' 15
M.MISSION_LINES, M.QUEST_LINES = 3, 2;   -- objective lines at most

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

-- What a layout is built from, as one string: the scale, the journal's logs (journal.rev, and whose they are),
-- the Duty List's choices and the typeface. Built again only when it changes, or after M.KEEP seconds: building
-- reads every quest log and wraps the text, too much for every frame (1.5 ms a frame at 4 times a second).
local function inputs(d)
    local j = journal.S and rawget(journal.S, 'journal');
    return table.concat({ tostring(theme.s), journal.rev or 0, tostring(journal.S), tostring(j and rawget(j, 'logs')),
        tostring(rawget(d, 'details')), tostring(rawget(d, 'hide_finished')), tostring(rawget(d, 'story')),
        tostring(rawget(d, 'area')), tostring(rawget(d, 'quests')), tostring(theme.xivFonts),
        tostring(require('modules.ui.xivfont').ready) }, '|');
end

---The layout, at the current scale: { mission = { story, count, entry }, area = { name, count, entries },
---h (1080p px) }. Nil when there's nothing to show. Kept while nothing it's built from changes.
function M.layout()
    local now = M.clock();
    local d = journal.duty();
    local det = rawget(d, 'details') ~= false;   -- off: names only
    local key = inputs(d);
    if M.cache and M.cache.key == key and now - M.cache.at < M.KEEP then return M.cache.out; end
    local s = theme.s or 1;
    local textW = (M.W - 2 * M.PAD - 14) * s;
    local out = { h = M.PAD };
    local function cut(text, most) return det and wrapCut(text, textW, 13, most) or {}; end
    local stories, sAt = M.stories();
    if sAt then
        local it = stories[sAt];
        local m = journal.missionAt(it.log, it.value);
        local steps = m and m.steps or {};
        out.mission = { story = it.story, count = #stories, entry = {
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
    if not out.mission and not out.area then out = nil; end
    if out then out.h = out.h + M.PAD - M.GAP; end
    M.cache = { key = key, at = now, out = out };
    return out;
end

function M.height() local l = M.layout(); return l and l.h or M.HEAD; end
function M.visible() return M.layout() ~= nil; end

-- ---------------------------------------------------------------- drawing

-- An arrow button (dir -1: left, 1: right) at x, y, size b. Returns clicked.
local function arrow(dl, id, x, y, b, dir)
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover = W.hit(id, b, b);
    local cx, cy, r = x + b / 2, y + b / 2, b * 0.28;
    local c = theme.u32(hover and theme.C.accent or theme.C.text, hover and 1 or 0.8);
    if dir < 0 then dl:AddTriangleFilled({ cx + r * 0.6, cy - r }, { cx + r * 0.6, cy + r }, { cx - r * 0.8, cy }, c);
    else dl:AddTriangleFilled({ cx - r * 0.6, cy - r }, { cx + r * 0.8, cy }, { cx - r * 0.6, cy + r }, c); end
    if hover then W.tip({ dir < 0 and 'Previous' or 'Next' }); end
    return imgui.IsItemClicked(0);
end

-- A heading: its arrows together at the left ("< > BASTOK"), the gold label after them. Fixed places: the
-- arrows never move with the label, and the label keeps its x with one choice (no arrows).
function M.labelX(x, s) return x + 2 * (M.ARROW + 2) * s + 4 * s; end
local function heading(dl, x, y, w, text, count, kind)
    local s = theme.s;
    local b, gap = M.ARROW * s, 2 * s;
    local ay = y + 1 * s;
    if count > 1 then
        if arrow(dl, '##dutyp' .. kind, x, ay, b, -1) then M.step(kind, -1); end
        if arrow(dl, '##dutyn' .. kind, x + b + gap, ay, b, 1) then M.step(kind, 1); end
    end
    local label = text:upper();
    local lx = M.labelX(x, s);
    local _, th = W.measure(label, M.HEAD_SIZE, 'label');
    imgui.PushClipRect({ lx, y }, { x + w, y + M.HEAD * s }, true);
    W.label(dl, lx, ay + (b - th) / 2, label, M.HEAD_SIZE);   -- centred on the arrows
    imgui.PopClipRect();
    return y + M.HEAD * s;
end

-- An entry: its mark and title (the accent colour), the wiki button, its step and objective. The whole of it a
-- click target that opens it in the Journal. Returns the next y.
local function entry(dl, id, x, y, w, e)
    local s = theme.s;
    local h = (M.TITLE + (e.step and M.LINE or 0) + #e.lines * M.LINE) * s;
    local wiki = wikibtn.available();
    local bw = wiki and wikibtn.SIZE * s or 0;
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover = W.hit(id, w - (wiki and bw + 4 * s or 0), h);
    if imgui.IsItemClicked(0) then
        pcall(require('modules.ui.windows.journal').show, e.open);
    end
    if hover then
        dl:AddRectFilled({ x - 4 * s, y }, { x + w, y + h }, theme.u32(theme.C.hover), 4 * s);
        W.tip({ 'Open in the Journal' });
    end
    (W.MARKS.diamond)(dl, x + 6 * s, y + 10 * s, 5 * s, theme.u32(theme.C.accent, 0.95));
    imgui.PushClipRect({ x, y }, { x + w - bw - 4 * s, y + h }, true);
    W.text(dl, x + 16 * s, y + 2 * s, e.title, theme.C.accent, 15);
    imgui.PopClipRect();
    if wiki then wikibtn.draw(dl, id .. 'wiki', x + w - bw, y + 2 * s, bw, e.wiki, e.kind); end
    local cy = y + M.TITLE * s;
    if e.step then
        W.text(dl, x + 16 * s, cy, e.step, theme.C.title, 13);
        cy = cy + M.LINE * s;
    end
    for _, line in ipairs(e.lines) do
        W.text(dl, x + 16 * s, cy, line, theme.C.text, 13);
        cy = cy + M.LINE * s;
    end
    return y + h + M.GAP * s;
end

local function draw(win)
    local s = win.s;
    local dl = win.dl or imgui.GetWindowDrawList();
    local l = M.layout();
    if not l then return; end
    -- a faint shade so the text reads over anything
    dl:AddRectFilled({ win.x, win.y }, { win.x + win.w, win.y + win.h }, theme.u32({ 0, 0, 0 }, 0.28), 6 * s);
    local x, w = win.x + M.PAD * s, win.w - 2 * M.PAD * s;
    local y = win.y + M.PAD * s;
    if l.mission then
        y = heading(dl, x, y, w, l.mission.story, l.mission.count, 'story');
        y = entry(dl, '##dutym', x, y, w, l.mission.entry);
    end
    if l.area then
        if l.mission then y = y + M.GAP * s; end
        local name = l.area.total > #l.area.entries and ('%s  %d / %d'):format(l.area.name, #l.area.entries, l.area.total)
            or l.area.name;
        y = heading(dl, x, y, w, name, l.area.count, 'area');
        for k, e in ipairs(l.area.entries) do y = entry(dl, '##dutyq' .. k, x, y, w, e); end
    end
end

M.def = {
    id = 'duty', label = 'Duty List', hud = true, hudKind = 'duty', w = M.W, h = M.HEAD,
    -- home: under the whole minimap (its X / Y, zone and time lines run a few px past its box), right edges
    -- lined up, following it as it's moved or sized; x, y only if there's no minimap
    x = 0.975, anchorX = 1, y = 0.341, below = { id = 'minimap', gap = 20 },
    height = M.height,
    visible = M.visible,
    draw = draw,
};

return M;
