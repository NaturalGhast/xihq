--[[
* xifui - an action's tooltip, the same in Actions & Traits and on the hotbars: its name, what kind it is and
* what it costs, its description, how long until it is ready again, and what a click does there.
--]]

local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');

local M = {};

---The tooltip's lines for an action (a, as game.spells / abilities / resolve give it), with hint at the foot.
function M.lines(a, hint)
    local lines = { { a.name or '', theme.C.title, 16, true } };
    local facts = {};
    if a.kind == 'ma' then
        facts[#facts + 1] = game.SPELL_TYPES[a.type] or 'Magic';
        if a.job then facts[#facts + 1] = ('%s Lv.%d'):format(game.job(a.job), a.level or 0); end
        if a.mp and a.mp > 0 then facts[#facts + 1] = a.mp .. ' MP'; end
        if a.cast and a.cast > 0 then facts[#facts + 1] = ('Cast %.1fs'):format(a.cast); end
        -- the recast it really got when you last cast it, else the game's list's
        local recast = require('modules.ui.casting').recastOf(a.id, a.recastDelay);
        if recast and recast > 0 then facts[#facts + 1] = ('Recast %ss'):format(W.fmtTime(recast)); end
    elseif a.kind == 'ws' then
        facts[#facts + 1] = 'Weapon skill  ·  1000 TP';
    elseif a.kind == 'cmd' then
        facts[#facts + 1] = a.text;
    elseif a.kind == 'macro' then
        facts[#facts + 1] = 'Macro';
        if a.mp and a.mp > 0 then facts[#facts + 1] = a.mp .. ' MP'; end
        if a.tp and a.tp > 0 then facts[#facts + 1] = a.tp .. ' TP'; end
        if a.cooldown and a.cooldown > 0 then facts[#facts + 1] = ('Cooldown %ss'):format(W.fmtTime(a.cooldown)); end
        if a.follow then facts[#facts + 1] = 'Waits on its actions'; end
        if a.sc then facts[#facts + 1] = 'Skillchain: ' .. require('modules.ui.skillchain').ruleName(a.sc); end
    else
        facts[#facts + 1] = a.kind == 'pet' and 'Pet command' or 'Job ability';
        if a.tp and a.tp > 0 then facts[#facts + 1] = a.tp .. ' TP'; end
        if a.mp and a.mp > 0 then facts[#facts + 1] = a.mp .. ' MP'; end
    end
    if #facts > 0 then lines[#lines + 1] = { table.concat(facts, '  ·  '), theme.C.gold, 13 }; end
    local recast = game.recast(a);
    if recast > 0 then lines[#lines + 1] = { 'Ready in ' .. W.fmtTime(recast), theme.C.orange, 13 }; end
    local okSc, sc = pcall(function ()
        local m = require('modules.ui.skillchain');
        return m.describe(m.forAction(a));
    end);
    if okSc and sc then lines[#lines + 1] = { sc, theme.C.accent, 13 }; end
    if a.desc and a.desc ~= '' then
        lines[#lines + 1] = '';
        lines[#lines + 1] = { a.desc, theme.C.text, 14, wrap = true };
    end
    if a.kind == 'macro' and a.lines and #a.lines > 0 then
        lines[#lines + 1] = '';
        for i, line in ipairs(a.lines) do
            if i > 8 then lines[#lines + 1] = { ('... and %d more'):format(#a.lines - 8), theme.C.dim, 13 }; break; end
            lines[#lines + 1] = { line, theme.C.text, 13 };
        end
    end
    if hint then
        lines[#lines + 1] = '';
        lines[#lines + 1] = { hint, theme.C.dim, 12 };
    end
    return lines;
end

---Shows the tooltip for an action.
function M.tip(a, hint)
    W.tip(M.lines(a, hint));
end

return M;
