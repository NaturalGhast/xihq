--[[
* XIHQ - an action's tooltip, the same in Actions & Traits and on the hotbars, laid out as XIV's: its icon,
* name and kind with its range and radius, the cast, recast and cost as big numbers over bars (the recast's
* filling while it runs), its description (modules/ui/tiptext: a paragraph and green-labelled lines, element
* words, actions and statuses in colour), its skillchain properties with their elements, and the job and
* level it comes with.
--]]

local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local tiptext = require('modules.ui.tiptext');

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
    if a.kind == 'ja' or a.kind == 'pet' then return rm:GetAbilityById(require('modules.ui.actcats').resIndex(a.id)); end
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

-- A job ability's level and recast (lib/abilityinfo, from the server's data): { level, recast } or nil (also
-- on a server it may not fit: lib/serverprofile).
M.abilityInfo = function (a)
    if a.kind ~= 'ja' and a.kind ~= 'pet' then return nil; end
    if M.info == nil then
        local okP, fits = pcall(function () return require('lib.serverprofile').trust('abilityinfo'); end);
        local ok, t = false, nil;
        if not okP or fits ~= false then ok, t = pcall(require, 'lib.abilityinfo'); end
        M.info = ok and t or false;
    end
    local i = require('modules.ui.actcats').resIndex(a.id);
    return M.info and i and M.info[i] or nil;
end

-- A job ability's job: its own, else lib/abilityjobs.
local function abilityJob(a)
    if a.job then return a.job; end
    local okC, actcats = pcall(require, 'modules.ui.actcats');
    if not okC then return nil; end
    return actcats.jobOf(a.name, nil, a.id);
end

-- The longest a recast was seen at while it ran (an ability's own can be shorter than the data's, by merits).
M.longest = {};
local function recastFill(key, total, left)
    if not left or left <= 0 then M.longest[key] = nil; return nil; end
    local most = math.max(total or 0, M.longest[key] or 0, left);
    M.longest[key] = most;
    return 1 - left / most;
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
    if a.kind == 'macro' and (a.range or 0) > 0 then reach[#reach + 1] = 'Range ' .. yalms(a.range); end
    add({ rich = 'head', glyph = a, name = a.name or '', sub = sub, right = #reach > 0 and table.concat(reach, '   ') or nil });
    -- the numbers: cast, recast (its bar filling while it runs), cost
    local left = game.recast(a);
    local key = (a.kind or '') .. ':' .. tostring(a.id);
    local stats = { rich = 'stats' };
    if a.kind == 'ma' then
        stats[#stats + 1] = { 'Cast', (a.cast or 0) > 0 and M.secs(a.cast) or 'Instant' };
        local recast = require('modules.ui.casting').recastOf(a.id, a.recastDelay);
        if recast and recast > 0 then
            stats[#stats + 1] = { 'Recast', M.secs(recast), fill = recastFill(key, recast, left) };
        end
        if (a.mp or 0) > 0 then stats[#stats + 1] = { 'MP Cost', tostring(a.mp) }; end
    elseif a.kind == 'ws' then
        stats[#stats + 1] = { 'TP Cost', '1000' };
    elseif a.kind == 'ja' or a.kind == 'pet' or a.kind == 'macro' then
        local info = M.abilityInfo(a);
        if a.kind ~= 'macro' then stats[#stats + 1] = { 'Cast', 'Instant' }; end
        if info and info[2] > 0 then
            stats[#stats + 1] = { 'Recast', M.secs(info[2]), fill = recastFill(key, info[2], left) };
        end
        if a.kind == 'macro' and (a.cooldown or 0) > 0 then
            stats[#stats + 1] = { 'Cooldown', M.secs(a.cooldown), fill = recastFill(key, a.cooldown, left) };
        end
        if (a.mp or 0) > 0 then stats[#stats + 1] = { 'MP Cost', tostring(a.mp) }; end
        if (a.tp or 0) > 0 then stats[#stats + 1] = { 'TP Cost', tostring(a.tp) }; end
    end
    if #stats > 0 then add(stats); end
    add({ rich = 'rule' });
    if a.kind == 'cmd' and a.text then add({ a.text, theme.C.gold, 13 }); end
    -- the description: a paragraph, then its labelled lines
    local scProps;
    if a.desc and a.desc ~= '' and a.kind == 'macro' and tiptext.hasMarkup(a.desc) then
        for _, r in ipairs(tiptext.markup(a.desc)) do add(r); end
    elseif a.desc and a.desc ~= '' then
        local okD, rows, props = pcall(tiptext.rows, a.desc, a.name);
        if okD then
            for _, r in ipairs(rows) do add(r); end
            scProps = props;
        else
            add({ a.desc, theme.C.text, 14, wrap = true });
        end
    end
    if left > 0 then add({ 'Ready in ' .. W.fmtTime(left), theme.C.orange, 13 }); end
    -- its skillchain properties: from the weapon skills' data, else as its description names them
    if a.kind == 'ws' then
        local okW, props = pcall(function () return require('modules.ui.skillchain').wsProps(a.id); end);
        if okW and props and #props > 0 then scProps = props; end
    elseif a.kind == 'macro' and a.sc then
        local p = tostring(a.sc):match('^p:(.+)$');
        if p then scProps = { p }; end
    end
    if scProps and #scProps > 0 then
        local okS, row = pcall(tiptext.scRow, scProps);
        if okS then add(row); end
    end
    if a.kind == 'macro' then
        if a.follow then add({ 'Waits on its actions', theme.C.dim, 13 }); end
        if a.sc and not tostring(a.sc):match('^p:') then
            add({ 'Skillchain: ' .. require('modules.ui.skillchain').ruleName(a.sc), theme.C.accent, 13 });
        end
    end
    -- what it would do on your target now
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
    -- what it would send now, when its lines are XIHQ's (a /call, a placeholder...): and where it would stop
    if a.kind == 'macro' and a.id then
        local okN, now = pcall(game.macroNow, a.id);
        local plain = true;
        for _, line in ipairs(a.lines or {}) do
            if line:find('[{$]') or line:find('<bp%.') or line:find('<ready%.') or line:find('<pet>') or line:find('<spirit%.')
                or line:lower():match('^%s*/(%a+)') and ({ call = 1, slot = 1, ['if'] = 1, first = 1, gear = 1 })[line:lower():match('^%s*/(%a+)')] then
                plain = false; break;
            end
        end
        if okN and now and (now.blocked or (not plain and now.why)) then
            add('');
            add({ "Won't run: " .. now.why, theme.C.bad, 13 });
        elseif okN and now and not plain then
            local rows = now.rows or {};
            add('');
            if #rows > 0 then
                add({ 'A press sends:', theme.C.title, 13 });
                for i, r in ipairs(rows) do
                    if i > 6 then add({ ('... and %d more'):format(#rows - 6), theme.C.dim, 13 }); break; end
                    add({ r.cmd .. (r.note and ('  (' .. r.note .. ')') or ''), theme.C.text, 13 });
                end
            end
            if now.why then add({ (#rows > 0 and 'Then stops: ' or "Won't run: ") .. now.why, theme.C.bad, 13 }); end
        end
    end
    -- where it comes from: the job and level you have it at (green once yours), and every job that learns it
    local okP, mine, myLevel = pcall(function ()
        local p = AshitaCore:GetMemoryManager():GetPlayer();
        return p:GetMainJob(), p:GetMainJobLevel();
    end);
    if not okP then mine, myLevel = nil, nil; end
    local function acquired(job, level)
        local have = mine == job and (not level or (tonumber(myLevel) or 0) >= level);
        local spans = { { game.job(job), theme.C.title } };
        if level then spans[#spans + 1] = { ('  Lv. %d'):format(level), have and theme.C.good or theme.C.text }; end
        add({ rich = 'kv', 'Acquired', spans = spans });
    end
    if a.kind == 'ma' then
        if a.job and a.level then acquired(a.job, a.level); end
        local aff = M.affinity(r);
        if aff then add({ rich = 'kv', 'Affinity', aff }); end
    elseif a.kind == 'ja' or a.kind == 'pet' then
        local job = abilityJob(a);
        local info = M.abilityInfo(a);
        if job then
            acquired(job, info and info[1] or nil);
            add({ rich = 'kv', 'Affinity', game.job(job) });
        end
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
