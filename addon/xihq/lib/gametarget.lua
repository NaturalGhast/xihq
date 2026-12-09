--[[
* XIHQ - your target and sub-target, read from the game's two target slots (Ashita's ITarget).
--]]

local M = {
    MAX_INDEX = 2303,   -- the game's highest entity index
    warned = false,     -- told once a load that the data looks wrong
};

M.sys = {
    say = function (msg)
        local chat = require('chat');
        print(chat.header('XIHQ'):append(chat.message(msg)));
    end,
};

---Data no client gives (Ashita's offsets for an older client): said once a load; nothing is targeted then.
local function bad()
    if not M.warned then
        M.warned = true;
        pcall(M.sys.say, "Ashita's game data looks out of date: update Ashita.");
    end
    return 0, 0;
end

---Your target and sub-target (indices, 0: none). While a sub-target is being chosen the game keeps your target
---in its second slot; its sub-target flag left set with nothing there (seen on retail) counts as not choosing.
---t: the game's target (Ashita's ITarget; nil: read now).
function M.targets(t)
    t = t or AshitaCore:GetMemoryManager():GetTarget();
    if not t then return 0, 0; end
    local first = tonumber(t:GetTargetIndex(0)) or 0;
    local v = t:GetIsSubTargetActive();
    local flag = v == true and 1 or (v == false and 0) or tonumber(v) or 0;
    if (flag ~= 0 and flag ~= 1) or first < 0 or first > M.MAX_INDEX then return bad(); end
    if flag == 1 then
        local second = tonumber(t:GetTargetIndex(1)) or 0;
        if second < 0 or second > M.MAX_INDEX then return bad(); end
        if second ~= 0 then return second, first; end
    end
    return first, 0;
end

---Your target (the sub-target being chosen aside): its index, 0 for none.
function M.target(t)
    return (M.targets(t));
end

return M;
