--[[
* XIHQ - the Character window's other pages, in FFXIV's manner, with what FFXI's Status menu shows:
* Profile (who you are, rank, home point, unity), Classes/Jobs (every job's level, master level and job
* points), Skills (combat, magic and crafts), Merits (merit and limit points, job points) and Reputation
* (your fame in every area, asked of the server: modules/ui/fame.lua).
* Each page draws in a box (x, y, w, h) and returns how tall it was, so the window can scroll it.
--]]

local imgui  = require('imgui');
local theme  = require('modules.ui.theme');
local W      = require('modules.ui.widgets');
local game   = require('modules.ui.game');
local status = require('modules.ui.status');

local M = {};

M.LIMIT_PER_MERIT = 10000;

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

-- A label and its value on one row; returns the next row's y.
local function row(dl, x, y, w, label, value, col)
    if value == nil then return y; end
    W.text(dl, x, y, label, theme.C.dim, 14);
    W.textRight(dl, x + w, y, tostring(value), col or theme.C.text, 14);
    return y + 24 * theme.s;
end

-- A thin bar with a fraction filled.
local function bar(dl, x0, y, x1, frac, col)
    local s = theme.s;
    frac = math.max(0, math.min(1, frac or 0));
    dl:AddRectFilled({ x0, y }, { x1, y + 4 * s }, theme.u32({ 0, 0, 0 }, 0.6), 2 * s);
    if frac > 0 then   -- the fill keeps the track's round ends
        local c = { col[1], col[2], col[3], col[4] or 1 };
        local fx = x0 + (x1 - x0) * frac;
        theme.hGradientFill(dl, x0, y, x1, y + 4 * s, 2 * s, { c[1], c[2], c[3], c[4] * 0.7 }, c, fx, fx);
    end
end

local function commas(n)
    local s = tostring(math.floor(n or 0));
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse();
    return (out:gsub('^,', ''));
end
M.commas = commas;

M.RANK_POINTS_MAX = 4000;   -- the rank bar full (the server's cap)

---Rank points as FFXI shows them: a bar (full at the cap), the numbers on hover. Returns the next row's y.
function M.rankBar(dl, x, y, w, points)
    if points == nil then return y; end
    local s = theme.s;
    W.text(dl, x, y, 'Rank points', theme.C.dim, 14);
    local x0, x1 = x + math.max(120 * s, w * 0.4), x + w;
    local gy = y + 6 * s;
    theme.gauge(dl, x0, gy, x1, gy + 8 * s, points / M.RANK_POINTS_MAX, { 0.95, 0.74, 0.30 });
    local mx, my = imgui.GetMousePos();
    if mx >= x and mx <= x1 and my >= y and my <= y + 22 * s then
        W.tip({ { ('Rank points: %s / %s'):format(commas(points), commas(M.RANK_POINTS_MAX)), theme.C.title, 13 } });
    end
    return y + 24 * s;
end

-- ---------------------------------------------------------------- Profile

function M.profile(dl, x, y, w, h)
    local s = theme.s;
    local p = status.profile();
    local me = game.me() or {};
    local gap = 18 * s;
    local cw = (w - gap) / 2;
    local pad = 16 * s;

    -- left: who you are
    local lx, ly = x, y;
    panel(dl, lx, ly, lx + cw, y + h);
    local cx, iw = lx + pad, cw - pad * 2;
    local cy = ly + pad;
    W.text(dl, cx, cy, me.name or '', theme.C.title, 26, 'label');
    cy = cy + 34 * s;
    if p.title then W.text(dl, cx, cy, p.title, theme.C.gold, 15); cy = cy + 24 * s; end
    cy = cy + 6 * s;
    cy = W.headingAt(dl, cx, cy, iw, 'Character', 'figure');
    cy = row(dl, cx, cy, iw, 'Race', p.race and (p.race .. (p.gender and (' (' .. p.gender .. ')') or '')) or nil);
    cy = row(dl, cx, cy, iw, 'Job', me.job and ('%s %d%s'):format(game.JOB_NAMES[me.job] or '', me.level or 0,
        (me.sub or 0) > 0 and (' / %s %d'):format(game.job(me.sub), me.subLevel or 0) or '') or nil);
    cy = row(dl, cx, cy, iw, 'Item level', p.itemLevel);
    cy = row(dl, cx, cy, iw, 'Superior level', p.superior);
    cy = cy + 10 * s;
    cy = W.headingAt(dl, cx, cy, iw, 'Nation', 'shield');
    cy = row(dl, cx, cy, iw, 'Nation', p.nation);
    cy = row(dl, cx, cy, iw, 'Rank', p.rank);
    cy = M.rankBar(dl, cx, cy, iw, p.rankPoints);
    cy = row(dl, cx, cy, iw, 'Home point', p.homepoint or 'Unknown');

    -- right: unity, mastery, play time
    local rx = x + cw + gap;
    panel(dl, rx, y, rx + cw, y + h);
    cx = rx + pad;
    cy = y + pad;
    cy = W.headingAt(dl, cx, cy, iw, 'Unity', 'star');
    if p.unity then
        cy = row(dl, cx, cy, iw, 'Leader', p.unity, theme.C.gold);
        cy = row(dl, cx, cy, iw, 'Accolades', commas(p.unityPoints));
        cy = row(dl, cx, cy, iw, 'Evaluation', commas(p.unityEval));
    else
        W.text(dl, cx, cy, 'Not in a Unity.', theme.C.dim, 14);
        cy = cy + 24 * s;
    end
    cy = cy + 10 * s;
    if p.mastery then
        cy = W.headingAt(dl, cx, cy, iw, 'Mastery', 'star');
        cy = row(dl, cx, cy, iw, p.mastery.job, 'Rank ' .. p.mastery.level, theme.C.gold);
        if p.mastery.need > 0 then
            bar(dl, cx, cy, cx + iw, p.mastery.exp / p.mastery.need, theme.C.cast);
            cy = cy + 12 * s;
        end
        cy = cy + 10 * s;
    end
    cy = W.headingAt(dl, cx, cy, iw, 'Play Time', 'orb');
    W.text(dl, cx, cy, 'The server says it in the chat log.', theme.C.dim, 13);
    cy = cy + 24 * s;
    imgui.SetCursorScreenPos({ cx, cy });
    if W.button('##playtime', 'Ask', 110 * s, 28 * s) then game.run('/playtime'); end
    return h;
end

-- ---------------------------------------------------------------- Classes/Jobs

-- One job as a tile: its letters in a ring, name, level; master level and job points under it.
local function jobTile(dl, j, x, y, w, h)
    local s = theme.s;
    local on = j.main or j.sub;
    dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(j.main and theme.C.select or { 0, 0, 0 }, j.main and 1 or 0.25), 5 * s);
    dl:AddRect({ x, y }, { x + w, y + h }, theme.u32(on and theme.C.gold or { 1, 1, 1 }, on and 0.8 or 0.08), 5 * s, 0, 1 * s);
    local r = h * 0.36;
    local cx, cy = x + 9 * s + r, y + h / 2;
    local has = j.level > 0;
    dl:AddCircleFilled({ cx, cy }, r, theme.u32({ 0.09, 0.08, 0.07 }, 0.95), 24);
    dl:AddCircle({ cx, cy }, r, theme.u32(has and theme.C.gold or theme.C.dim, has and 0.9 or 0.4), 24, 1.5 * s);
    W.textCentre(dl, cx, cy - 7 * s, j.abbr, has and theme.C.title or theme.C.dim, 11, 'number');
    local tx = cx + r + 9 * s;
    W.text(dl, tx, y + 7 * s, j.name, has and theme.C.text or theme.C.dim, 15);
    local ly = y + h - 24 * s;
    local lx = tx;
    if has then
        W.text(dl, tx, ly, 'Lv.', theme.C.dim, 12, 'number');
        W.text(dl, tx + 24 * s, ly - 3 * s, tostring(j.level), theme.C.title, 17, 'number');
        lx = tx + 24 * s + W.measure(tostring(j.level), 17, 'number') + 10 * s;
    else
        W.text(dl, tx, ly, 'Not yet unlocked', theme.C.dim, 12);
    end
    local extra = {};
    if j.master > 0 then extra[#extra + 1] = 'ML ' .. j.master; end
    if j.level >= 99 and (j.jp > 0 or j.jpSpent > 0) then extra[#extra + 1] = ('JP %d'):format(j.jp); end
    if #extra > 0 then W.text(dl, lx, ly, table.concat(extra, '  '), theme.C.gold, 12, 'number'); end
    if j.main then W.textRight(dl, x + w - 8 * s, ly, 'MAIN', theme.C.accent, 11, 'number');
    elseif j.sub then W.textRight(dl, x + w - 8 * s, ly, 'SUPPORT', theme.C.gold, 11, 'number'); end
end

function M.jobs(dl, x, y, w, h)
    local s = theme.s;
    local jobs = status.jobs();
    local cols = 4;
    local gap = 8 * s;
    local tw = (w - gap * (cols - 1)) / cols;
    local th = 56 * s;
    local cy = y;
    for _, g in ipairs(status.JOB_GROUPS) do
        cy = W.headingAt(dl, x, cy, w, g.name, 'sword');
        for n, id in ipairs(g.jobs) do
            local c, r = (n - 1) % cols, math.floor((n - 1) / cols);
            jobTile(dl, jobs[id], x + c * (tw + gap), cy + r * (th + gap), tw, th);
        end
        cy = cy + math.ceil(#g.jobs / cols) * (th + gap) + 6 * s;
    end
    -- your job's experience, as FFXIV puts it under the list
    local st = game.stats();
    if st and st.expNeeded > 0 then
        W.text(dl, x, cy + 2 * s, 'EXP', theme.C.dim, 13, 'number');
        W.textRight(dl, x + w, cy, ('%s / %s'):format(commas(st.exp), commas(st.expNeeded)), theme.C.text, 14, 'number');
        bar(dl, x + 44 * s, cy + 9 * s, x + w - 150 * s, st.exp / st.expNeeded, theme.C.cast);
        cy = cy + 26 * s;
    end
    return cy - y;
end

-- ---------------------------------------------------------------- Skills

-- A list of skills; zero ones dim. Returns the next y.
local function skillRows(dl, x, y, w, list, crafts)
    local s = theme.s;
    for _, sk in ipairs(list) do
        local has = sk.level > 0;
        W.text(dl, x, y, sk.name, has and theme.C.text or theme.C.dim, 14);
        local right = x + w;
        if sk.capped and has then
            W.textRight(dl, right, y + 2 * s, 'MAX', theme.C.good, 11, 'number');
            right = right - 34 * s;
        end
        W.textRight(dl, right, y, has and tostring(sk.level) or '-', has and theme.C.title or theme.C.dim, 14, 'number');
        if crafts and has and sk.rankName then
            W.textRight(dl, right - 44 * s, y + 1 * s, sk.rankName, theme.C.gold, 12);
        end
        y = y + 22 * s;
    end
    return y;
end

local function anyUp(list)
    for _, sk in ipairs(list) do if sk.level > 0 then return true; end end
    return false;
end

function M.skills(dl, x, y, w, h)
    local s = theme.s;
    local sk = status.skills();
    local gap = 22 * s;
    local cw = (w - gap * 2) / 3;
    local tall = 0;

    local cy = W.headingAt(dl, x, y, cw, 'Combat Skills', 'sword');
    cy = skillRows(dl, x + 4 * s, cy, cw - 8 * s, sk.combat);
    cy = cy + 8 * s;
    cy = W.headingAt(dl, x, cy, cw, 'Defense', 'shield');
    cy = skillRows(dl, x + 4 * s, cy, cw - 8 * s, sk.defense);
    tall = math.max(tall, cy - y);

    local mx = x + cw + gap;
    cy = W.headingAt(dl, mx, y, cw, 'Magic Skills', 'orb');
    cy = skillRows(dl, mx + 4 * s, cy, cw - 8 * s, sk.magic);
    if anyUp(sk.automaton) then
        cy = cy + 8 * s;
        cy = W.headingAt(dl, mx, cy, cw, 'Automaton', 'figure');
        cy = skillRows(dl, mx + 4 * s, cy, cw - 8 * s, sk.automaton);
    end
    tall = math.max(tall, cy - y);

    local fx = x + (cw + gap) * 2;
    cy = W.headingAt(dl, fx, y, cw, 'Crafts', 'star');
    cy = skillRows(dl, fx + 4 * s, cy, cw - 8 * s, sk.crafts, true);
    tall = math.max(tall, cy - y);
    return tall;
end

-- ---------------------------------------------------------------- Merits

function M.merits(dl, x, y, w, h)
    local s = theme.s;
    local p = status.profile();
    local gap = 18 * s;
    local cw = (w - gap) / 2;
    local pad = 16 * s;

    -- left: merit points and limit points
    panel(dl, x, y, x + cw, y + 190 * s);
    local cx, iw = x + pad, cw - pad * 2;
    local cy = W.headingAt(dl, cx, y + pad, iw, 'Merit Points', 'star');
    W.text(dl, cx, cy + 6 * s, 'Merits', theme.C.dim, 14);
    W.counter(dl, cx + iw, cy, ('%d / %d'):format(p.merits or 0, math.max(p.meritsMax or 0, p.merits or 0)), 20);
    cy = cy + 34 * s;
    W.text(dl, cx, cy, 'Limit points', theme.C.dim, 14);
    W.textRight(dl, cx + iw, cy, ('%s / %s'):format(commas(p.limit), commas(M.LIMIT_PER_MERIT)), theme.C.text, 14, 'number');
    cy = cy + 24 * s;
    bar(dl, cx, cy, cx + iw, (p.limit or 0) / M.LIMIT_PER_MERIT, theme.C.tp);
    cy = cy + 14 * s;
    local mode = p.limitMode and 'Limit points (merits)' or 'Experience points';
    W.text(dl, cx, cy, 'Earning', theme.C.dim, 14);
    W.textRight(dl, cx + iw, cy, mode, p.limitMode and theme.C.accent or theme.C.text, 14);
    if not p.limitBreaker then
        cy = cy + 24 * s;
        W.text(dl, cx, cy, 'Merits open after the Limit Breaker quest.', theme.C.dim, 12);
    end

    -- right: job points, every job at 99
    local rx = x + cw + gap;
    cy = W.headingAt(dl, rx, y, cw, 'Job Points', 'sword');
    local any = false;
    local jobs = status.jobs();
    for id = 1, #jobs do
        local j = jobs[id];
        if j.level >= 99 or j.jp > 0 or j.jpSpent > 0 or j.cp > 0 then
            any = true;
            local col = j.main and theme.C.accent or theme.C.text;
            W.text(dl, rx + 4 * s, cy, j.name, col, 14);
            W.textRight(dl, rx + cw, cy, ('%d JP   %d / %d spent'):format(j.jp, j.jpSpent, status.JP_MAX), theme.C.text, 13, 'number');
            cy = cy + 21 * s;
            bar(dl, rx + 4 * s, cy, rx + cw, j.cp / status.CP_PER_JP, theme.C.cast);
            cy = cy + 12 * s;
        end
    end
    if not any then
        W.text(dl, rx + 4 * s, cy, 'Job points come at level 99.', theme.C.dim, 14);
        cy = cy + 24 * s;
    end
    return math.max(190 * s, cy - y);
end

-- ---------------------------------------------------------------- Reputation

M.FAME_BAR = { 0.95, 0.74, 0.30 };

-- What an unknown area's tooltip says: who tells it, if anyone does.
local function unknownWhy(fame, area)
    local who = fame.checker(area);
    return who and ('Ask ' .. who .. '.') or 'Not known.';
end

---One area as FFXIV's Reputation lists a tribe: name, a thin bar, the level in gold, the points.
function M.fameRow(dl, a, x, y, w)
    local s = theme.s;
    local fame = require('modules.ui.fame');
    local f = fame.get(a.id);
    local tx, right = x + 2 * s, x + w;
    W.text(dl, tx, y, a.name, f and theme.C.text or theme.C.dim, 15);
    local by = y + 23 * s;
    local level, frac, need;
    if f then level, frac, need = fame.progress(f.points, f.level); end
    theme.gauge(dl, tx, by, right, by + 7 * s, frac or 0, M.FAME_BAR);
    local ly = by + 11 * s;
    if f then
        W.text(dl, tx, ly, 'Fame ' .. level, theme.C.gold, 13);
        if need then
            W.textRight(dl, right, ly, ('%d / %d'):format(f.points, need), theme.C.text, 13, 'number');
        elseif level >= 9 then
            W.textRight(dl, right, ly, 'MAX', theme.C.good, 12, 'number');
        end
    else
        W.text(dl, tx, ly, 'Not known', theme.C.dim, 13);
        local who = fame.checker(a.id);
        if who then W.textRight(dl, right, ly, 'Ask ' .. who, theme.C.accent, 13); end
    end
    local mx, my = imgui.GetMousePos();
    if mx >= x and mx <= right and my >= y and my < y + 52 * s then
        local lines = { { a.name, theme.C.gold, 15, true } };
        if f and f.points then
            lines[#lines + 1] = { ('Fame %d of 9  ·  %d points'):format(level, f.points), theme.C.text, 13 };
            if need then
                lines[#lines + 1] = { ('%d more to fame %d'):format(need - f.points, level + 1), theme.C.dim, 13 };
            end
        elseif f then
            lines[#lines + 1] = { ('Fame %d of 9'):format(level), theme.C.text, 13 };
        else
            lines[#lines + 1] = { unknownWhy(fame, a.id), theme.C.dim, 13 };
        end
        W.tip(lines);
    end
    return y + 52 * s;
end

-- Abyssea and Ulbuka show only once something in them is known.
local function groupShown(fame, g)
    if g <= 2 then return true; end
    for _, a in ipairs(fame.AREAS) do
        if a.group == g and fame.get(a.id) ~= nil then return true; end
    end
    return false;
end

M.FAME_HELP = 'To fill in a place, talk to the fame checker named under it.';

---The help line while a place shown is not known, else nil.
function M.fameHelp()
    local fame = require('modules.ui.fame');
    for _, a in ipairs(fame.AREAS) do
        if groupShown(fame, a.group) and fame.get(a.id) == nil then return M.FAME_HELP; end
    end
    return nil;
end

-- A group's rows. Abyssea and Ulbuka only once something in them is known.
local function fameGroup(dl, g, x, y, w)
    local s = theme.s;
    local fame = require('modules.ui.fame');
    if not groupShown(fame, g) then return y; end
    local list = {};
    for _, a in ipairs(fame.AREAS) do if a.group == g then list[#list + 1] = a; end end
    y = W.headingAt(dl, x, y, w, fame.GROUPS[g], g <= 2 and 'shield' or 'star');
    for _, a in ipairs(list) do y = M.fameRow(dl, a, x + 4 * s, y, w - 8 * s); end
    return y + 6 * s;
end

function M.reputation(dl, x, y, w, h)
    local s = theme.s;
    local fame = require('modules.ui.fame');
    fame.ensure();
    fame.maybeAsk();
    fame.tick();

    -- across the top: what to do while a place isn't known, where the numbers stand, and Refresh where the
    -- server can answer
    local help = M.fameHelp();
    W.text(dl, x, y + 5 * s, help or 'Fame in each place.', help and theme.C.text or theme.C.dim, help and 14 or 13);
    local right = x + w;
    if fame.canAsk() then
        local bw = 110 * s;
        imgui.SetCursorScreenPos({ x + w - bw, y });
        if W.button('##fame_refresh', fame.waiting() and 'Asking...' or 'Refresh', bw, 28 * s) then
            fame.askedAt = nil;
            fame.ask();
        end
        right = x + w - bw - 12 * s;
    end
    local say, tone = fame.status();
    if say then W.textRight(dl, right, y + 5 * s, say, theme.C[tone] or theme.C.dim, 13); end
    local top = y + 40 * s;

    local gap = 22 * s;
    local cw = (w - gap) / 2;
    -- left: the nations, the other towns and Ulbuka; right: Abyssea's nine (those two once known)
    local ly = fameGroup(dl, 1, x, top, cw);
    ly = fameGroup(dl, 2, x, ly + 4 * s, cw);
    ly = fameGroup(dl, 4, x, ly + 4 * s, cw);
    local ry = fameGroup(dl, 3, x + cw + gap, top, cw);
    return math.max(ly, ry) - y;
end

return M;
