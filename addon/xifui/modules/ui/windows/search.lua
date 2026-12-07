--[[
* xifui - Search, as FFXIV's Player Search: who is near you now (from the world around you: name and
* distance; click to target, right-click for their menu), and a search of the world by name, job, level
* and area, which is the game's own /sea: what the server answers in the log is shown here too.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');

local M = { targeting = nil };

local V = { name = { '' }, area = 1, job = 0, lo = 1, hi = 99, answer = {}, askedAt = nil };
M.V = V;

M.NEAR = 50;        -- yalms: who counts as near
local ROW = 30;

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

-- Seams for tests.
M.myIndex = function ()
    local ok, i = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0); end);
    return ok and i or 0;
end
M.now = function () return os.clock(); end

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

---The /sea command for a search: area 1 here, 2 everywhere; job 0 any, else the job's number.
function M.command(name, area, job, lo, hi)
    local parts = { '/sea' };
    if area == 2 then parts[#parts + 1] = 'all'; end
    name = (name or ''):gsub('[^%w]', '');
    if name ~= '' then parts[#parts + 1] = name; end
    if job and job > 0 then parts[#parts + 1] = game.job(job):lower(); end
    if lo and hi and (lo > 1 or hi < 99) then parts[#parts + 1] = ('%d-%d'):format(math.min(lo, hi), math.max(lo, hi)); end
    return table.concat(parts, ' ');
end

---Runs a search; the log's answer for a few seconds after it is gathered.
function M.search()
    local cmd = M.command(V.name[1], V.area, V.job, V.lo, V.hi);
    V.answer, V.askedAt, V.cmd = {}, M.now(), cmd;
    game.run(cmd);
    return cmd;
end

---A chat line (from the chat module): kept when it comes just after a search and isn't someone talking.
function M.line(mode, text)
    if not V.askedAt or M.now() - V.askedAt > 4 then return; end
    if not text or text == '' then return; end
    if text:match('^[%w%s]+ : ') or text:match('^%(') then return; end   -- people talking
    V.answer[#V.answer + 1] = text;
end

local function nearList(dl, x, y, w, h)
    local s = theme.s;
    panel(dl, x, y, x + w, y + h);
    local list = M.nearby();
    imgui.SetCursorScreenPos({ x + 6 * s, y + 6 * s });
    if imgui.BeginChild('##snear', { w - 12 * s, h - 12 * s }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 26 * s;
        ry = W.headingAt(ldl, lx, ry, lw, ('Near you (%d)'):format(#list), 'diamond');
        local cur = game.targetIndex();
        for n, e in ipairs(list) do
            imgui.SetCursorScreenPos({ lx, ry });
            local _, _, hover = W.hit('##sn' .. n, lw, ROW * s);
            if e.index == cur then
                ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + ROW * s }, theme.u32(theme.C.select), 4 * s);
            elseif hover then
                ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + ROW * s }, theme.u32(theme.C.hover), 4 * s);
            end
            W.text(ldl, lx + 10 * s, ry + 6 * s, e.name, theme.C.player or theme.C.text, 14);
            W.textRight(ldl, lx + lw - 10 * s, ry + 7 * s, ('%.1f y'):format(e.dist), theme.C.dim, 12, 'number');
            if imgui.IsItemClicked(0) and M.targeting then M.targeting.set(e.index); end
            if imgui.IsItemClicked(1) then pcall(function () require('modules.ui.interact').menu(e.index); end); end
            ry = ry + ROW * s;
        end
        if #list == 0 then W.text(ldl, lx + 6 * s, ry, 'Nobody near you.', theme.C.dim, 14); ry = ry + 24 * s; end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
end

local function world(dl, x, y, w, h)
    local s = theme.s;
    local cy = W.headingAt(dl, x, y, w, 'Search the world', 'star');
    W.label(dl, x, cy + 5 * s, 'NAME', 13);
    imgui.SetCursorScreenPos({ x + 70 * s, cy });
    imgui.PushItemWidth(w - 70 * s);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    local entered = imgui.InputTextWithHint('##ssname', 'Any', V.name, 32, ImGuiInputTextFlags_EnterReturnsTrue or 0);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    cy = cy + 38 * s;
    W.label(dl, x, cy + 5 * s, 'AREA', 13);
    imgui.SetCursorScreenPos({ x + 70 * s, cy });
    V.area = W.segmented('##ssarea', { 'This area', 'Everywhere' }, V.area, w - 70 * s);
    cy = cy + 38 * s;
    W.label(dl, x, cy + 5 * s, 'JOB', 13);
    imgui.SetCursorScreenPos({ x + 70 * s, cy });
    local d = W.stepper('##ssjob', V.job == 0 and 'Any' or (game.JOB_NAMES[V.job] or game.job(V.job)), w - 70 * s);
    if d ~= 0 then V.job = (V.job + d) % (#game.JOBS + 1); end
    cy = cy + 34 * s;
    W.label(dl, x, cy + 5 * s, 'LEVEL', 13);
    local half = (w - 70 * s - 10 * s) / 2;
    imgui.SetCursorScreenPos({ x + 70 * s, cy });
    local dl1 = W.stepper('##sslo', ('from %d'):format(V.lo), half);
    imgui.SetCursorScreenPos({ x + 80 * s + half, cy });
    local dh = W.stepper('##sshi', ('to %d'):format(V.hi), half);
    local step = imgui.GetIO().KeyShift and 10 or 1;
    if dl1 ~= 0 then V.lo = math.max(1, math.min(99, V.lo + dl1 * step)); end
    if dh ~= 0 then V.hi = math.max(1, math.min(99, V.hi + dh * step)); end
    cy = cy + 38 * s;
    imgui.SetCursorScreenPos({ x + w - 140 * s, cy });
    if W.button('##ssgo', 'Search', 140 * s, 30 * s) or entered then M.search(); end
    W.text(dl, x, cy + 7 * s, M.command(V.name[1], V.area, V.job, V.lo, V.hi), theme.C.dim, 12);
    cy = cy + 42 * s;
    -- the answer
    panel(dl, x, cy, x + w, y + h);
    imgui.SetCursorScreenPos({ x + 8 * s, cy + 8 * s });
    if imgui.BeginChild('##ssans', { w - 16 * s, y + h - cy - 16 * s }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 36 * s;
        local lines = V.answer;
        if not V.askedAt then
            lines = { 'Results show in the game\'s search list; what the server says in the log appears here.' };
        elseif #lines == 0 then
            lines = { 'Searching...' };
        end
        for _, t in ipairs(lines) do
            for _, l in ipairs(W.wrap(t, lw, 14)) do
                W.text(ldl, lx, ry, l, V.askedAt and #V.answer > 0 and theme.C.text or theme.C.dim, 14);
                ry = ry + 20 * s;
            end
        end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y = win.x, win.y + 4 * s;
    local h = win.y + win.h - y - 4 * s;
    local lw = 300 * s;
    nearList(dl, x, y, lw, h);
    world(dl, x + lw + 16 * s, y, win.w - lw - 16 * s, h);
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

---Listens to the log (for /sea's answer). Called once by ui.init.
function M.listen()
    local ok, chat = pcall(require, 'modules.chat.init');
    if ok and chat.listeners then chat.listeners.search = M.line; end
end

M.def = { id = 'search', title = 'Search', w = 820, h = 560, x = 0.28, y = 0.18, draw = draw };

return M;
