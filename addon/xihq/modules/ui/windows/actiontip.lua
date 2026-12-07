--[[
* XIHQ - an action's tooltip, the same in Actions & Traits and on the hotbars, laid out as XIV's: its icon,
* name and kind with its range and radius, the cast, recast and cost as big numbers over bars, its
* description, how long until it is ready again, and the job and level it comes with.
--]]

local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');

local M = {};

M.WIDTH = 380;   -- the least width (1080p px)

local KINDS = { ws = 'Weapon Skill', ja = 'Ability', pet = 'Pet Command', cmd = 'Command', macro = 'Macro' };

---Seconds as XIV shows them: 2.50s under a minute, else 1:30.
function M.secs(t)
    if not t or t <= 0 then return '0s'; end
    if t < 60 then return ('%.2fs'):format(t); end
    return W.fmtTime(t);
end

-- The action's resource: spells by id; job abilities and pet commands at id + 0x200; weapon skills by id.
M.resource = function (a)
    local rm = AshitaCore:GetResourceManager();
    if a.kind == 'ma' then return rm:GetSpellById(a.id); end
    if a.kind == 'ja' or a.kind == 'pet' then return rm:GetAbilityById(a.id + 0x200); end
    if a.kind == 'ws' then return rm:GetAbilityById(a.id); end
    return nil;
end

-- Its reach in yalms from Ashita (nil when it can't say).
M.range = function (a, r)
    local rm = AshitaCore:GetResourceManager();
    local ok, v;
    if a.kind == 'ma' then
        if not rm.GetSpellRange then return nil; end
        ok, v = pcall(rm.GetSpellRange, rm, r.Index or a.id, false);
    else
        if not rm.GetAbilityRange then return nil; end
        ok, v = pcall(rm.GetAbilityRange, rm, r.Id or a.id, false);
    end
    if ok and type(v) == 'number' and v >= 0 and v <= 50 then return v; end
    return nil;
end

local function yalms(v)
    v = math.floor(v * 10 + 0.5) / 10;
    return (v == math.floor(v) and ('%dy'):format(v) or ('%.1fy'):format(v));
end

---The jobs that learn a spell (its LevelRequired), as XIV's Affinity line.
function M.affinity(r)
    local lv = r and r.LevelRequired;
    if not lv then return nil; end
    local out = {};
    for j = 1, #game.JOBS do
        local need = lv[j + 1];
        if need and need > 0 and need < 255 then out[#out + 1] = game.JOBS[j]; end
    end
    return #out > 0 and table.concat(out, ' ') or nil;
end

---The tooltip's rows for an action (a, as game.spells / abilities / resolve give it), with hint at the foot.
---Returns rows, opts for W.tip.
function M.lines(a, hint)
    local lines = {};
    local function add(l) lines[#lines + 1] = l; end
    local okR, r = pcall(M.resource, a);
    r = okR and r or nil;
    -- the head: what it is, and how far it reaches
    local sub = a.kind == 'ma' and (game.SPELL_TYPES[a.type] or 'Spell') or KINDS[a.kind] or 'Ability';
    local reach = {};
    if r then
        local okG, range = pcall(M.range, a, r);
        if okG and range then reach[#reach + 1] = 'Range ' .. yalms(range); end
        if (r.AreaRange or 0) > 0 then reach[#reach + 1] = 'Radius ' .. yalms(r.AreaRange); end
    end
    add({ rich = 'head', glyph = a, name = a.name or '', sub = sub, right = #reach > 0 and table.concat(reach, '   ') or nil });
    -- the numbers
    local stats = { rich = 'stats' };
    if a.kind == 'ma' then
        stats[#stats + 1] = { 'Cast', (a.cast or 0) > 0 and M.secs(a.cast) or 'Instant' };
        local recast = require('modules.ui.casting').recastOf(a.id, a.recastDelay);
        if recast and recast > 0 then stats[#stats + 1] = { 'Recast', M.secs(recast) }; end
        if (a.mp or 0) > 0 then stats[#stats + 1] = { 'MP Cost', tostring(a.mp) }; end
    elseif a.kind == 'ws' then
        stats[#stats + 1] = { 'TP Cost', '1000' };
    elseif a.kind == 'ja' or a.kind == 'pet' or a.kind == 'macro' then
        if a.kind == 'macro' and (a.cooldown or 0) > 0 then stats[#stats + 1] = { 'Cooldown', M.secs(a.cooldown) }; end
        if (a.mp or 0) > 0 then stats[#stats + 1] = { 'MP Cost', tostring(a.mp) }; end
        if (a.tp or 0) > 0 then stats[#stats + 1] = { 'TP Cost', tostring(a.tp) }; end
    end
    if #stats > 0 then add(stats); end
    add({ rich = 'rule' });
    if a.kind == 'cmd' and a.text then add({ a.text, theme.C.gold, 13 }); end
    if a.desc and a.desc ~= '' then add({ a.desc, theme.C.text, 14, wrap = true }); end
    local recast = game.recast(a);
    if recast > 0 then add({ 'Ready in ' .. W.fmtTime(recast), theme.C.orange, 13 }); end
    if a.kind == 'macro' then
        if a.follow then add({ 'Waits on its actions', theme.C.dim, 13 }); end
        if a.sc then add({ 'Skillchain: ' .. require('modules.ui.skillchain').ruleName(a.sc), theme.C.accent, 13 }); end
    end
    local okSc, sc = pcall(function ()
        local m = require('modules.ui.skillchain');
        return m.describe(m.forAction(a));
    end);
    if okSc and sc then add({ sc, theme.C.accent, 13 }); end
    if a.kind == 'macro' and a.lines and #a.lines > 0 then
        add('');
        for i, line in ipairs(a.lines) do
            if i > 8 then add({ ('... and %d more'):format(#a.lines - 8), theme.C.dim, 13 }); break; end
            add({ line, theme.C.text, 13 });
        end
    end
    -- where it comes from: the job and level you have it at, and every job that learns it
    if a.kind == 'ma' then
        if a.job and a.level then
            local okP, mine = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():GetMainJob(); end);
            add({ rich = 'kv', 'Acquired', ('%s Lv. %d'):format(game.job(a.job), a.level),
                vcol = (okP and mine == a.job) and theme.C.good or theme.C.text });
        end
        local aff = M.affinity(r);
        if aff then add({ rich = 'kv', 'Affinity', aff }); end
    end
    if hint then
        add('');
        add({ hint, theme.C.dim, 12 });
    end
    return lines, { width = M.WIDTH };
end

---Shows the tooltip for an action.
function M.tip(a, hint)
    W.tip(M.lines(a, hint));
end

return M;
