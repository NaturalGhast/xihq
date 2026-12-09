--[[
* XIHQ - your target and sub-target, read from the game's two target slots (Ashita's ITarget).
--]]

local M = {};

---Your target and sub-target (indices, 0: none). While a sub-target is being chosen the game keeps your target
---in its second slot; its sub-target flag left set with nothing there (seen on retail) counts as not choosing.
---t: the game's target (Ashita's ITarget; nil: read now).
function M.targets(t)
    t = t or AshitaCore:GetMemoryManager():GetTarget();
    if not t then return 0, 0; end
    local first = tonumber(t:GetTargetIndex(0)) or 0;
    local v = t:GetIsSubTargetActive();
    if v == true or (tonumber(v) or 0) ~= 0 then
        local second = tonumber(t:GetTargetIndex(1)) or 0;
        if second ~= 0 then return second, first; end
    end
    return first, 0;
end

---Your target (the sub-target being chosen aside): its index, 0 for none.
function M.target(t)
    return (M.targets(t));
end

return M;
