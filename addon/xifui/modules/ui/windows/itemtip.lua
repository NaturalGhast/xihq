--[[
* xifui - an item's tooltip: name, Rare/Ex, its description (FFXI keeps an item's stats there), level and
* jobs, and what you can do with it now (or why you can't).
--]]

local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');

local M = {};

local function jobList(mask)
    if not mask or mask == 0 then return nil; end
    local all, out = true, {};
    for j = 1, #game.JOBS do
        if bit.band(mask, bit.lshift(1, j)) ~= 0 then out[#out + 1] = game.JOBS[j]; else all = false; end
    end
    if all then return 'All jobs'; end
    return table.concat(out, ' ');
end

---The tooltip's last line for an item in a bag: what a double-click does, or why it does nothing.
function M.hintFor(it, worn)
    local act, why = game.action(it, worn);
    if act == 'equip' then return { 'Double-click: equip  ·  Right-click: more', theme.C.dim }; end
    if act == 'use' then return { 'Double-click: use  ·  Right-click: more', theme.C.dim }; end
    if act == 'unequip' then return { 'Double-click: take off  ·  Right-click: more', theme.C.accent }; end
    if why then return { why, worn and theme.C.accent or theme.C.bad }; end
    return nil;
end

---Shows an item's tooltip. r: the item's resource. o: { note (a line on top), count, hint = text or
---{ text, colour }, compare = the item worn in that slot now }.
function M.tip(r, o)
    o = o or {};
    if not r then
        W.tip({ { o.note or 'Unknown item', theme.C.dim } });
        return;
    end
    local lines = {};
    if o.note then lines[#lines + 1] = { o.note, theme.C.dim, 12 }; end
    local name = game.text(r.Name);
    if o.count and o.count > 1 then name = name .. '  x' .. o.count; end
    lines[#lines + 1] = { name, theme.C.title, 16, true };
    local flags = r.Flags or 0;
    local tags = {};
    if bit.band(flags, 0x8000) ~= 0 then tags[#tags + 1] = 'Rare'; end
    if bit.band(flags, 0x4000) ~= 0 then tags[#tags + 1] = 'Ex'; end
    if #tags > 0 then lines[#lines + 1] = { table.concat(tags, '  '), theme.C.accent, 12, true }; end
    local desc = game.text(r.Description);
    if desc ~= '' then
        lines[#lines + 1] = '';
        lines[#lines + 1] = { desc, theme.C.text, 14, wrap = true };
    end
    local lvl, jobs = r.Level or 0, jobList(r.Jobs);
    if lvl > 0 or jobs then
        lines[#lines + 1] = '';
        lines[#lines + 1] = { ('%s%s'):format(lvl > 0 and ('Lv.' .. lvl .. '  ') or '', jobs or ''), theme.C.gold, 13 };
    end
    if o.compare then
        lines[#lines + 1] = '';
        lines[#lines + 1] = { 'Wearing now: ' .. o.compare.name, theme.C.dim, 13 };
        local cd = game.text(o.compare.res and o.compare.res.Description);
        if cd ~= '' then lines[#lines + 1] = { cd, theme.C.dim, 13, wrap = true }; end
    end
    local h = o.hint;
    if h then
        if type(h) == 'string' then h = { h, theme.C.dim }; end
        lines[#lines + 1] = '';
        lines[#lines + 1] = { h[1], h[2] or theme.C.dim, 12 };
    end
    W.tip(lines);
end

return M;
