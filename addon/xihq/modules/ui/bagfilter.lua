--[[
* XIHQ - the bag windows' list view filters, as the Auction House's Browse filters (modules/ui/ahfilter, whose
* level, job and race tests these use): what kind of item, a level range, gear your job (or one picked) can
* wear, gear your race can wear, and (where the window has none of its own) a search. Each window keeps its own
* (settings.ui.bag_filters[window id]); Reset puts it back.
--]]

local bit      = require('bit');
local imgui    = require('imgui');
local theme    = require('modules.ui.theme');
local W        = require('modules.ui.widgets');
local ahfilter = require('modules.ui.ahfilter');

local M = {};

M.SETTING = 'bag_filters';
M.DEFAULTS = { kind = 'all', lv_min = 0, lv_max = 0, job_on = false, job_pick = 0, race_on = false, query = '' };

-- What kind of item: { key, label, test(r) }.
M.KINDS = {
    { 'all', 'All items', function () return true; end },
    { 'weapons', 'Weapons', function (r) return r.Type == 4; end },
    { 'armor', 'Armor', function (r) return r.Type == 5; end },
    { 'usable', 'Usable', function (r) return r.Type == 7 and bit.band(r.Flags or 0, 0x0080) == 0; end },
    { 'scrolls', 'Scrolls', function (r) return bit.band(r.Flags or 0, 0x0080) ~= 0; end },
    { 'crystals', 'Crystals', function (r) return r.Type == 8; end },
    { 'furnishings', 'Furnishings', function (r) return r.Type == 10 or r.Type == 12 or r.Type == 14; end },
    { 'other', 'Other', function (r)
        return not (r.Type == 4 or r.Type == 5 or r.Type == 7 or r.Type == 8 or r.Type == 10 or r.Type == 12 or r.Type == 14
            or bit.band(r.Flags or 0, 0x0080) ~= 0);
    end },
};
local KIND = {};
for _, k in ipairs(M.KINDS) do KIND[k[1]] = k; end

M.me = function () return ahfilter.me(); end   -- { job, race } (a seam for tests)

---A window's filters (S: settings.ui), made and filled out with the defaults as needed.
function M.state(S, win)
    if not S then return nil; end
    local per = rawget(S, M.SETTING);
    if type(per) ~= 'table' then per = {}; S[M.SETTING] = per; end
    local f = rawget(per, win);
    if type(f) ~= 'table' then f = {}; per[win] = f; end
    for k, v in pairs(M.DEFAULTS) do
        if type(rawget(f, k)) ~= type(v) then rawset(f, k, v); end
    end
    if not KIND[rawget(f, 'kind')] then rawset(f, 'kind', 'all'); end
    return f;
end

function M.isDefault(f)
    for k, v in pairs(M.DEFAULTS) do if rawget(f, k) ~= v then return false; end end
    return true;
end

function M.reset(f) for k, v in pairs(M.DEFAULTS) do rawset(f, k, v); end end

---Whether an item passes: its kind, the AH's level / job / race tests (gear only), the search.
function M.pass(f, it, me)
    local r = it.res or {};
    local kind = KIND[f.kind];
    if kind and not kind[3](r) then return false; end
    if not ahfilter.passGear(f, r, me) then return false; end
    local q = (f.query or ''):lower();
    if q ~= '' and not (it.name or ''):lower():find(q, 1, true) then return false; end
    return true;
end

---The items that pass (a new list; the order kept).
function M.apply(list, f, me)
    if not f or M.isDefault(f) then return list; end
    me = me or M.me();
    local out = {};
    for _, it in ipairs(list) do if M.pass(f, it, me) then out[#out + 1] = it; end end
    return out;
end

-- ---------------------------------------------------------------- the bar

local bufs = {};   -- win -> { lvMin, lvMax, query }: the boxes' text, from the settings once

---A small box for a level (1-99, empty: none), as the Auction House's; returns the level when it changed.
local function levelBox(id, buf, x, y, w)
    imgui.SetCursorScreenPos({ x, y });
    imgui.PushItemWidth(w);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    local before = buf[1];
    imgui.InputTextWithHint(id, '-', buf, 3, ImGuiInputTextFlags_CharsDecimal or 0);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    if buf[1] ~= before then return ahfilter.parseLevel(buf[1]); end
    return nil;
end

---The filters at x, y across w, laid left to right and onto another row when full. opts: { search = true }.
---Returns the y under them.
function M.bar(dl, win, x, y, w, S, saved, opts)
    opts = opts or {};
    local s = theme.s;
    local f = M.state(S, win);
    if not f then return y; end
    local b = bufs[win];
    if not b then
        b = { lvMin = { f.lv_min > 0 and tostring(f.lv_min) or '' }, lvMax = { f.lv_max > 0 and tostring(f.lv_max) or '' },
            query = { f.query } };
        bufs[win] = b;
    end
    local changed = false;
    local rowH, gap = 26 * s, 10 * s;
    local cx, cy = x, y;
    local function place(pw)   -- where the next piece goes, pw wide
        if cx > x and cx + pw > x + w then cx, cy = x, cy + rowH + 6 * s; end
        local px = cx;
        cx = cx + pw + gap;
        return px, cy;
    end
    if opts.search then   -- as wide as the rest leaves on the row (wider than 120, narrower than 240)
        local rest = 130 * s + (24 * s + 36 * s * 2 + 14 * s) + (24 * s + W.measure('Job', 13) + 8 * s + 120 * s)
            + (24 * s + W.measure('My race', 13)) + 56 * s + gap * 6;
        local sw = math.max(120 * s, math.min(240 * s, w - rest));
        if sw > w then sw = w; end
        local px, py = place(sw);
        imgui.SetCursorScreenPos({ px, py });
        imgui.PushItemWidth(sw);
        imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
        local before = b.query[1];
        imgui.InputTextWithHint('##bfq' .. win, 'Search', b.query, 48);
        imgui.PopStyleColor(1);
        imgui.PopItemWidth();
        if b.query[1] ~= before then f.query, changed = b.query[1] or '', true; end
    end
    -- what kind of item
    local kinds = {};
    for _, k in ipairs(M.KINDS) do kinds[#kinds + 1] = { key = k[1], label = k[2] }; end
    local kw = 130 * s;
    local px, py = place(kw);
    imgui.SetCursorScreenPos({ px, py });
    W.dropdown('##bfkind' .. win, KIND[f.kind][2], kw, kinds, f.kind, function (k) f.kind = k; if saved then saved(); end end);
    -- level range
    local bw = 36 * s;
    px, py = place(24 * s + bw * 2 + 14 * s);
    W.label(dl, px + 2 * s, py + 6 * s, 'LV', 12);
    local v = levelBox('##bflvmin' .. win, b.lvMin, px + 24 * s, py, bw);
    if v then f.lv_min, changed = v, true; end
    W.text(dl, px + 24 * s + bw + 4 * s, py + 4 * s, '-', theme.C.dim, 14);
    v = levelBox('##bflvmax' .. win, b.lvMax, px + 24 * s + bw + 14 * s, py, bw);
    if v then f.lv_max, changed = v, true; end
    -- job: on, and which (your main job, or one picked)
    local game = require('modules.ui.game');
    local me = M.me();
    local mine = game.job(me.job);
    local jw = 24 * s + W.measure('Job', 13) + 8 * s + 120 * s;
    px, py = place(jw);
    imgui.SetCursorScreenPos({ px, py + 1 * s });
    local jobOn = W.toggle('##bfjob' .. win, 'Job', f.job_on);
    if jobOn ~= f.job_on then f.job_on, changed = jobOn, true; end
    local jobs = { { key = 0, label = 'My job', note = mine ~= '' and mine or nil } };
    for j = 1, #game.JOBS do jobs[#jobs + 1] = { key = j, label = game.JOB_NAMES[j], note = game.JOBS[j] }; end
    local text = f.job_pick > 0 and (game.JOBS[f.job_pick] or '?') or ('My job' .. (mine ~= '' and (' (' .. mine .. ')') or ''));
    imgui.SetCursorScreenPos({ px + 24 * s + W.measure('Job', 13) + 8 * s, py });
    W.dropdown('##bfjobpick' .. win, text, 120 * s, jobs, f.job_pick,
        function (k) f.job_pick, f.job_on = k, true; if saved then saved(); end end);
    -- race
    px, py = place(24 * s + W.measure('My race', 13));
    imgui.SetCursorScreenPos({ px, py + 1 * s });
    local race = W.toggle('##bfrace' .. win, 'My race', f.race_on);
    if race ~= f.race_on then f.race_on, changed = race, true; end
    -- reset
    px, py = place(56 * s);
    imgui.SetCursorScreenPos({ px, py });
    if W.button('##bfreset' .. win, 'Reset', 56 * s, 26 * s, M.isDefault(f)) then
        M.reset(f);
        b.lvMin[1], b.lvMax[1], b.query[1] = '', '', '';
        changed = true;
    end
    if changed and saved then saved(); end
    return cy + rowH;
end

function M.forget() bufs = {}; end

return M;
