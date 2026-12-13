--[[
* XIHQ - what is on the hotbars, and how they are laid out (windows/hotbar.lua draws them).
*
*   bars        M.BARS bars of M.SLOTS slots; each on or off (its HUD element), and laid out 12x1, 6x2, 4x3,
*               3x4, 2x6 or 1x12 (S.hotbar_layout.bN = its columns)
*   pages       as FFXIV's: there are M.BARS hotbar sets, and each bar shows one of them (its own to start,
*               S.hotbar_page.bN). A bar with paging on (S.hotbar_cycle.bN; bar 1's to start) has arrows to
*               step through the sets, and follows the next / previous page keys. Slots are kept by set
*               (the 'bar' of get / put); hotbar.lua asks shown(bar) which set a bar has up.
*   per job     (on unless S.hotbar_opts.per_job is false) each main / support job pair has its own set
*               (S.hotbar_sets.WAR_NIN); a pair met for the first time starts as the main job's last set
*   split       (S.hotbar_opts.split) a support job's actions are kept with the support job instead
*               (sub_NIN, wherever NIN is your support job) and the rest with the main job (main_WAR): change
*               support job and only its actions change. Who owns an action: a spell, the jobs that learn
*               it (the game's own data); a job ability, lib/abilityjobs; a macro, the job it was given in
*               its editor; anything else is the main job's.
*
* Without a job (not logged in) the bars are S.hotbar, as before there were sets; the first set made starts
* from it.
--]]

local M = { S = nil, saved = nil };

M.BARS = 10;
M.SLOTS = 12;
M.LAYOUTS = { 12, 6, 4, 3, 2, 1 };   -- columns: 12x1 .. 1x12
M.DEFAULT_ON = { true, true };       -- bars shown to start (the rest off)
M.CROSS_SETS, M.CROSS_SLOTS = 8, 48; -- the cross hotbar's (modules/pad/xbar)

local function get(t, k) if type(t) ~= 'table' then return nil; end return rawget(t, k); end   -- false stays false
local function game() return require('modules.ui.game'); end
-- pet bars (modules/ui/pethotbar.lua): a bar marked Pet shows a row of your pet's layout ('pet1' ...)
local function pets() local ok, p = pcall(require, 'modules.ui.pethotbar'); return ok and p or nil; end

local function tbl(name)
    local t = get(M.S, name);
    if type(t) ~= 'table' then t = {}; M.S[name] = t; end
    return t;
end

-- a cross hotbar set (modules/pad/xbar) is 'x1'..'x8': its slots kept beside the bars' ('x3s12')
local function isCross(bar) return type(bar) == 'string' and bar:match('^x%d+$') ~= nil; end
M.isCross = isCross;
local keys = {};   -- (made once: every slot drawn asks, every frame)
local function key(bar, n)
    local kb = keys[bar];
    if not kb then kb = {}; keys[bar] = kb; end
    local k = kb[n];
    if k then return k; end
    if isCross(bar) then k = bar .. 's' .. n; else k = ('b%ds%d'):format(bar, n); end
    kb[n] = k;
    return k;
end
M.key = key;

local function copy(slot)
    if type(slot) ~= 'table' then return nil; end
    return { kind = rawget(slot, 'kind'), id = rawget(slot, 'id'), name = rawget(slot, 'name'), text = rawget(slot, 'text') };
end

local function copyAll(from)
    local out = {};
    for k, v in pairs(from or {}) do
        if type(k) == 'string' and (k:match('^b%d+s%d+$') or k:match('^x%d+s%d+$')) then out[k] = copy(v); end
    end
    return out;
end

local function save() if M.saved then M.saved(); end end

-- ------------------------------------------------------------------ options and layout

---An option (S.hotbar_opts[k]), or def when it was never set.
function M.opt(k, def)
    local v = get(get(M.S, 'hotbar_opts'), k);
    if v == nil then return def; end
    return v;
end

---True when a bar leaves its empty slots undrawn now: "Hide empty slots" is on and nothing is being dragged.
---While something is dragged they show as drop targets, and in the frame it is let go (drag already cleared,
---dropped not yet taken: widgets.beginFrame) they still do, or the drop would land on nothing.
function M.hideEmpty(drag, dropped)
    return M.opt('hide_empty', false) == true and not drag and not dropped;
end

function M.setOpt(k, v)
    local was = M.opt(k);
    tbl('hotbar_opts')[k] = v;
    if k == 'split' and was ~= v then M.convert(v); end
    save();
end

---A bar's columns (12, 6, 4, 3, 2 or 1).
local barKeys = {};
function M.cols(bar)
    local bk = barKeys[bar];
    if not bk then bk = 'b' .. bar; barKeys[bar] = bk; end
    local c = tonumber(get(get(M.S, 'hotbar_layout'), bk));
    for _, v in ipairs(M.LAYOUTS) do if v == c then return c; end end
    return 12;
end

function M.setCols(bar, c)
    tbl('hotbar_layout')['b' .. bar] = c;
    save();
end

---The set (1..M.BARS) a bar shows now.
function M.shown(bar)
    local pt = pets();
    local pid = pt and pt.setId(bar);
    if pid then return pid; end
    local p = tonumber(get(get(M.S, 'hotbar_page'), 'b' .. bar));
    if p and p >= 1 and p <= M.BARS and p == math.floor(p) then return p; end
    return bar;
end

function M.setShown(bar, set)
    tbl('hotbar_page')['b' .. bar] = ((set - 1) % M.BARS) + 1;
    save();
end

---Whether a bar pages (has arrows, follows the page keys): bar 1 to start.
function M.cycles(bar)
    local pt = pets();
    if pt and pt.isPetBar(bar) then return false; end
    local v = get(get(M.S, 'hotbar_cycle'), 'b' .. bar);
    if v == nil then return bar == 1; end
    return v == true;
end

function M.setCycles(bar, on)
    tbl('hotbar_cycle')['b' .. bar] = on and true or false;
    if not on then tbl('hotbar_page')['b' .. bar] = nil; end   -- back to its own set
    save();
end

---A bar to the next set (dir 1) or the one before (-1).
function M.step(bar, dir)
    if type(M.shown(bar)) ~= 'number' then return; end   -- a pet bar doesn't page
    M.setShown(bar, M.shown(bar) + (dir or 1));
end

---Every bar that pages, a set on (the page keys).
function M.stepAll(dir)
    local n = 0;
    for bar = 1, M.BARS do
        if M.cycles(bar) then M.step(bar, dir); n = n + 1; end
    end
    return n;
end

---Where slot n of a bar is: its column and row from 0.
function M.place(bar, n)
    local c = M.cols(bar);
    return (n - 1) % c, math.floor((n - 1) / c);
end

---A layout's name ('6x2').
function M.layoutName(c) return ('%dx%d'):format(c, M.SLOTS / c); end

-- ------------------------------------------------------------------ who owns an action

M.abilityJobs = nil;   -- lib/abilityjobs, loaded when first needed

---The levels a spell is learned at, by job (LevelRequired: [job + 1]), or nil.
M.spellLevels = function (id)
    local ok, lv = pcall(function ()
        local s = AshitaCore:GetResourceManager():GetSpellById(id);
        return s and s.LevelRequired;
    end);
    return ok and lv or nil;
end

local function learns(lv, job)
    if not lv or not job or job == 0 then return false; end
    local m = lv[job + 1];
    return m ~= nil and m > 0 and m < 255;
end

---'sub' when only the support job has this action, else 'main'.
function M.owner(slot, main, sub)
    if not slot or not sub or sub == 0 or sub == main then return 'main'; end
    local kind, id = slot.kind, tonumber(slot.id);
    if kind == 'ma' and id then
        local lv = M.spellLevels(id);
        if lv and not learns(lv, main) and learns(lv, sub) then return 'sub'; end
    elseif (kind == 'ja' or kind == 'pet') and id then
        if not M.abilityJobs then
            local ok, t = pcall(require, 'lib.abilityjobs');
            M.abilityJobs = ok and t or {};
        end
        -- (its id as the game keeps it, below 0x200, or its resource index: the table is by index)
        local okA, actcats = pcall(require, 'modules.ui.actcats');
        local idx = okA and actcats.resIndex(id) or id;
        if M.abilityJobs[idx] == sub then return 'sub'; end
    elseif kind == 'macro' and id then
        local g = game();
        if g.macroJob(g.macro(id)) == sub then return 'sub'; end
    end
    return 'main';
end

-- ------------------------------------------------------------------ the sets

---Your main and support job now (ids), or nil when not known.
M.jobs = function ()
    local me = game().me();
    if not me or (me.job or 0) == 0 then return nil; end
    return me.job, me.sub or 0;
end

local function jobName(j) return game().JOBS[j] or ('J' .. tostring(j)); end

---The sets' names for these jobs: the pair ('WAR_NIN'), the main job's and the support job's (split).
function M.names(main, sub)
    local m = jobName(main);
    local sn = (sub and sub > 0) and jobName(sub) or nil;
    return m .. '_' .. (sn or 'none'), 'main_' .. m, sn and ('sub_' .. sn) or nil;
end

local function sets() return tbl('hotbar_sets'); end

-- A pair's set, made when first needed: the main job's last set, else (the first set of all) the bars as
-- they were before sets.
local function pairSet(main, sub)
    local all = sets();
    local name, mainName, subName = M.names(main, sub);
    local t = get(all, name);
    if t then return t, name; end
    local last = get(get(M.S, 'hotbar_last'), mainName);
    local from = last and get(all, last);
    if from then
        t = copyAll(from);
    elseif get(all, mainName) then
        t = copyAll(get(all, mainName));
        for k, v in pairs(subName and get(all, subName) or {}) do t[k] = copy(v); end
    elseif next(all) == nil then
        t = copyAll(get(M.S, 'hotbar'));
    else
        t = {};
    end
    all[name] = t;
    save();
    return t, name;
end

-- Split: the main job's set and the support job's, made when first needed (from the pair's set: what the
-- support job owns goes to its set, the rest to the main job's).
local function splitSets(main, sub)
    local all = sets();
    local _, mainName, subName = M.names(main, sub);
    local mt, st = get(all, mainName), subName and get(all, subName);
    if mt and (st or not subName) then return mt, st; end
    local from = pairSet(main, sub);
    local newMain, newSub = not mt, subName and not st;
    if newMain then mt = {}; all[mainName] = mt; end
    if newSub then st = {}; all[subName] = st; end
    for k, v in pairs(from) do
        if M.owner(v, main, sub) == 'sub' then
            if newSub then st[k] = copy(v); end
        elseif newMain then
            mt[k] = copy(v);
        end
    end
    save();
    return mt, st;
end

---The table a slot is read from now, and (split) the support job's. nil, nil: the bars before sets.
local function currentNow()
    if M.opt('per_job', true) == false then return nil; end
    local main, sub = M.jobs();
    if not main then return nil; end
    local name = M.names(main, sub);
    local t, st;
    if M.opt('split', false) then t, st = splitSets(main, sub); else t = pairSet(main, sub); end
    -- the main job's last pair (after making this one: a new pair starts from the one before)
    tbl('hotbar_last')['main_' .. jobName(main)] = name;
    return t, st, main, sub;
end
local function packCurrent()
    local t, st, main, sub = currentNow();
    return { t, st, main, sub, n = t and 4 or 0 };
end
---The sets the bars use now: t (the pair's or main job's), st (the support job's, split), main, sub; nil when
---one set serves every job. Worked out once a frame while XIHQ draws (game.frameKept): every slot drawn asked.
local function current()
    local g = game();
    if not (g and g.memo) then return currentNow(); end
    local c = g.frameKept('hotbarsCurrent', packCurrent);
    if c.n == 0 then return nil; end
    return c[1], c[2], c[3], c[4];
end

---Which set the bars show now ('WAR/NIN', 'WAR + NIN (support)', or nil: one set for every job).
function M.showing()
    if M.opt('per_job', true) == false then return nil; end
    local main, sub = M.jobs();
    if not main then return nil; end
    local sn = (sub and sub > 0) and jobName(sub) or nil;
    if M.opt('split', false) then
        return jobName(main) .. (sn and (' + ' .. sn .. ' (support)') or '');
    end
    return jobName(main) .. '/' .. (sn or '-');
end

function M.get(bar, n)
    if type(bar) == 'string' and not isCross(bar) then local pt = pets(); return pt and pt.get(bar, n) or nil; end
    local k = key(bar, n);
    local t, st = current();
    if not t then return get(get(M.S, 'hotbar'), k); end
    return get(st, k) or get(t, k);
end

function M.put(bar, n, what)
    if type(bar) == 'string' and not isCross(bar) then local pt = pets(); if pt then pt.put(bar, n, what); end return; end
    local k = key(bar, n);
    local t, st, main, sub = current();
    if not t then
        tbl('hotbar')[k] = copy(what);
    elseif st or M.opt('split', false) then
        -- split: to whoever owns it; the slot holds one thing, so the other set's is taken away
        local toSub = what and st and M.owner(what, main, sub) == 'sub';
        if toSub then st[k], t[k] = copy(what), nil;
        else t[k] = copy(what); if st then st[k] = nil; end end
    else
        t[k] = copy(what);
    end
    save();
end

---The split option changed: the bars you see now are kept (made into the main / support sets, or back into
---the pair's set).
function M.convert(on)
    if M.opt('per_job', true) == false then return; end
    local main, sub = M.jobs();
    if not main then return; end
    local all = sets();
    local name, mainName, subName = M.names(main, sub);
    if on then
        local from = copyAll(get(all, name) or {});
        local mt, st = {}, subName and {} or nil;
        for k, v in pairs(from) do
            if st and M.owner(v, main, sub) == 'sub' then st[k] = v; else mt[k] = v; end
        end
        all[mainName] = mt;
        if subName then all[subName] = st; end
    else
        local t = copyAll(get(all, mainName) or {});
        for k, v in pairs(subName and get(all, subName) or {}) do t[k] = copy(v); end
        all[name] = t;
    end
end

---Empties every slot of the bars you see now.
function M.clear()
    for bar = 1, M.BARS do
        for n = 1, M.SLOTS do if M.get(bar, n) then M.put(bar, n, nil); end end
    end
end

---Copies the bars of another pair ('WAR_NIN') onto the ones you see now (the cross hotbar's sets too).
function M.copyFrom(name)
    local from = get(sets(), name);
    if not from then return false; end
    for bar = 1, M.BARS do
        for n = 1, M.SLOTS do M.put(bar, n, get(from, key(bar, n))); end
    end
    for x = 1, M.CROSS_SETS do
        for n = 1, M.CROSS_SLOTS do
            local k = key('x' .. x, n);
            if get(from, k) or M.get('x' .. x, n) then M.put('x' .. x, n, get(from, k)); end
        end
    end
    return true;
end

---Empties every slot of a cross hotbar set you see now.
function M.clearCross(x)
    for n = 1, M.CROSS_SLOTS do if M.get('x' .. x, n) then M.put('x' .. x, n, nil); end end
end

---The pairs that have sets ('WAR_NIN', ...), sorted.
function M.pairs()
    local out = {};
    for k in pairs(sets()) do
        if type(k) == 'string' and not k:match('^main_') and not k:match('^sub_') then out[#out + 1] = k; end
    end
    table.sort(out);
    return out;
end

function M.init(settings, saveFn)
    M.S, M.saved = settings, saveFn;
end

return M;
