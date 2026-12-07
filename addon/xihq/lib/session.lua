--[[
* XIHQ - whether a game session is on: a character in the world and the server still talking. Out of one
* (the title screen, character select, logging in, a lost connection) XIHQ draws nothing and takes no keys,
* so the game's own screens and dialogs (3113 and the like) have them.
*
*   - the game's login state: Ashita's IPlayer:GetLoginStatus() (0 title / character select, 1 loading,
*     2 in the world)
*   - the server gone quiet: nothing from it for SILENT seconds while in the world (the game's own time-out
*     follows). It holds until the server sends again, or the login state changes.
--]]

local M = { lastIn = nil, lost = false };

M.SILENT = 45;   -- seconds without a packet from the server: the connection counts as lost

M.clock = function () return os.clock(); end

---The game's login state (0, 1, 2), or nil when it can't be read.
M.loginStatus = function ()
    local ok, s = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():GetLoginStatus(); end);
    if ok and type(s) == 'number' then return s; end
    return nil;
end

function M.packet_in()
    local t = M.clock();
    if M.lost then
        pcall(function () require('lib.debug').log('session: the server spoke again after %.0f s', t - (M.lastIn or t)); end);
    end
    M.lastIn = t;
    M.lost = false;
end

---Whether a session is on now; when not, why ('login': not in the world; 'silent': the server went quiet).
---With the login state unreadable it counts as on.
function M.active()
    local st = M.loginStatus();
    if st == nil then return true; end
    if st ~= 2 then
        M.lastIn, M.lost = nil, false;   -- the next session starts afresh
        return false, 'login';
    end
    local t = M.clock();
    if not M.lost and M.lastIn and t - M.lastIn >= M.SILENT then M.lost = true; end
    if M.lost then return false, 'silent'; end
    return true;
end

---True at the title screen or character select (the login state says so).
function M.atTitle() return M.loginStatus() == 0; end

---Back to the start (tests).
function M.reset() M.lastIn, M.lost = nil, false; end

return M;
