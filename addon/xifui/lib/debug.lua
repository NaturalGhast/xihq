--[[
* xifui - troubleshooting log (/xifui debug): Ashita\logs\xifui-debug.log
--]]

local M = { on = false };
local file;

function M.log(fmt, ...)
    if not M.on then return; end
    if not file then
        file = io.open(AshitaCore:GetInstallPath() .. 'logs\\xifui-debug.log', 'a');
        if not file then return; end
        file:write(('---- %s\n'):format(os.date('%Y-%m-%d %H:%M:%S')));
    end
    file:write(('%.3f '):format(os.clock()) .. fmt:format(...) .. '\n');
    file:flush();
end

return M;
