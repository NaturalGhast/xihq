--[[
* XIHQ - the kinds of target Tab's filters pick from (modules/targeting), their labels and the two filters'
* defaults (settings ui.tab_a_<kind> for Tab, ui.tab_b_<kind> for Tab with the modifier). Data only: the
* settings registry reads it too.
--]]

local M = {};

M.KINDS = { 'mob', 'npc', 'object', 'player', 'party', 'pet' };
M.LABELS = { mob = 'Monsters', npc = 'NPCs', object = 'Objects (doors, ???, chests, crystals)',
    player = 'Players', party = 'Party and alliance', pet = 'Pets' };
-- Filter a (Tab): monsters. Filter b (Tab with the modifier, Ctrl): everything.
M.DEFAULTS = {
    a = { mob = true, npc = false, object = false, player = false, party = false, pet = false },
    b = { mob = true, npc = true, object = true, player = true, party = true, pet = true },
};

return M;
