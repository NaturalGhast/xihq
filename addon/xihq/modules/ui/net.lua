--[[
* XIHQ - the windows' packets: Synthesis, bazaars, player trade, party invites, the auction house, shops, guild shops, the Delivery Box, the treasure pool, gear timers and Wide Scan each see what
* comes in and goes out. One fails, the others still run.
--]]

local debug = require('lib.debug');

local M = {};

M.MODS = { 'modules.ui.pkt', 'modules.ui.synth', 'modules.ui.bazaar', 'modules.ui.ptrade', 'modules.ui.pinvite', 'modules.ui.auction', 'modules.ui.shop', 'modules.ui.guild',
    'modules.ui.weather', 'modules.ui.casting', 'modules.ui.skillchain',
    'modules.ui.statuses', 'modules.ui.levels', 'modules.ui.zoning', 'modules.ui.logout', 'lib.session',
    'modules.ui.delivery', 'modules.ui.loot', 'modules.ui.gains', 'modules.ui.fame', 'modules.ui.social', 'modules.ui.linkshell',
    'modules.ui.itemrecast', 'modules.ui.inspect', 'modules.ui.widescan' };

local warned = {};
local function each(fn, e)
    for _, name in ipairs(M.MODS) do
        local mod = require(name);
        if mod[fn] then
            local ok, err = pcall(mod[fn], e);
            if not ok and not warned[name .. fn] then
                warned[name .. fn] = true;
                debug.log('%s.%s: %s', name, fn, tostring(err));
            end
        end
    end
end

function M.packet_in(e) each('packet_in', e); end
function M.packet_out(e) each('packet_out', e); end

return M;
