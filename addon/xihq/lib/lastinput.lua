--[[
* XIHQ - the last key or pad button pressed, and what it was bound to: what an uncovered-menu report says
* opened the menu (modules/ui/menugap). Only the key's or button's name and its bind: never typed text (the
* keyboard's presses aren't noted while a chat line has it).
--]]

local M = { last = nil };

M.now = function () return os.clock(); end

---A press: device 'key' or 'pad', its name ('Ctrl+I', 'A'), what it's bound to ('inventory', 'game').
function M.note(device, name, bound)
    M.last = { device = device, name = tostring(name or '?'), bound = bound and tostring(bound) or nil, at = M.now() };
end

---"key Ctrl+I (inventory)", "pad A (confirm)", or "none".
function M.text()
    local l = M.last;
    if not l then return 'none'; end
    return ('%s %s%s'):format(l.device, l.name, l.bound and (' (' .. l.bound .. ')') or '');
end

function M.reset() M.last = nil; end

return M;
