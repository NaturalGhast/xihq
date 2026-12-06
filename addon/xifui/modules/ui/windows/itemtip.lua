--[[
* xifui - an item's tooltip: name, what it is, its description (stats are in the game's description text),
* level and jobs.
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

---Shows an item's tooltip. r: the item's resource; note: a line on top (e.g. the slot or bag).
function M.tip(r, id, note, count, hint)
    if not r then
        W.tip({ { note or 'Unknown item', theme.C.dim } });
        return;
    end
    local lines = {};
    if note then lines[#lines + 1] = { note, theme.C.dim, 12 }; end
    local name = game.text(r.Name);
    if count and count > 1 then name = name .. '  x' .. count; end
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
    local slot = game.slotFor(r);
    if hint then
        lines[#lines + 1] = { hint, theme.C.dim, 12 };
    elseif slot then
        lines[#lines + 1] = { 'Double-click: equip  ·  Right-click: more', theme.C.dim, 12 };
    elseif game.usable(r) then
        lines[#lines + 1] = { 'Double-click: use  ·  Right-click: more', theme.C.dim, 12 };
    end
    W.tip(lines);
end

return M;
