--[[
* XIHQ - whether a game session is on: a character in the world. Out of one (the title screen, character
* select, logging in) XIHQ draws nothing and takes no keys, so the game's own screens have them.
*
*   the game's login state: Ashita's IPlayer:GetLoginStatus() (0 title / character select, 1 loading,
*   2 in the world)
*
* The server going quiet is not a lost connection: a Mog House or a quiet zone can go well over a minute
* with no packet while all is well (seen: 87 s idle in a Mog House). Long quiet spells are only logged
* (/xihq debug), as is the game's menu with the focus (modules/ui/zoning), to learn the game's own time-out
* dialog (3113) and key on it instead.
--]]

local M = { lastIn = nil, quiet = false };

M.QUIET = 45;   -- seconds without a packet from the server worth a line in the debug log

M.clock = function () return os.clock(); end

---The game's login state (0, 1, 2), or nil when it can't be read.
M.loginStatus = function ()
    local ok, s = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():GetLoginStatus(); end);
    if ok and type(s) == 'number' then return s; end
    return nil;
end

local function log(fmt, ...)
    local args = { ... };
    pcall(function () require('lib.debug').log(fmt, unpack(args)); end);
end

function M.packet_in()
    local t = M.clock();
    if M.quiet then log('session: the server spoke again after %.0f s', t - (M.lastIn or t)); end
    M.lastIn, M.quiet = t, false;
end

---Whether a session is on now; when not, why ('login N': not in the world, N the login state). With the login state
---unreadable it counts as on.
function M.active()
    local st = M.loginStatus();
    if st == nil then return true; end
    if st ~= 2 then
        M.lastIn, M.quiet = nil, false;   -- the next session starts afresh
        return false, 'login ' .. st;
    end
    if not M.quiet and M.lastIn and M.clock() - M.lastIn >= M.QUIET then
        M.quiet = true;
        log('session: the server quiet for %d s (still on)', M.QUIET);
    end
    return true;
end

---True at the title screen or character select (the login state says so).
function M.atTitle() return M.loginStatus() == 0; end

---Back to the start (tests).
function M.reset() M.lastIn, M.quiet = nil, false; end

return M;
