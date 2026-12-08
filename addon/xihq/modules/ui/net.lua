--[[
* XIHQ - the windows' packets: Synthesis, bazaars, player trade, the auction house, shops and the Delivery Box each see what
* comes in and goes out. One fails, the others still run.
--]]

local debug = require('lib.debug');

local M = {};

M.MODS = { 'modules.ui.synth', 'modules.ui.bazaar', 'modules.ui.ptrade', 'modules.ui.auction', 'modules.ui.shop',
    'modules.ui.weather', 'modules.ui.casting', 'modules.ui.skillchain',
    'modules.ui.statuses', 'modules.ui.levels', 'modules.ui.zoning', 'modules.ui.logout', 'lib.session',
    'modules.ui.delivery' };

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
