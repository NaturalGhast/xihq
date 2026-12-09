--[[
* XIHQ - the prompts XIHQ can raise as it loads, one at a time, in this order:
*   others       add-ons that clash (modules/others): first, as its answer can unload them
*   unsupported  movement and camera modes on another server (modules/unsupported)
*   welcome      the first load's XIV import and theme (modules/ui/welcome)
*   confirm      Enter (Confirm) to interact with your target, asked once (modules/ui/confirmask)
*   xiui         XIUI's hotbars to import, once per character (modules/ui/xiuiimport)
* A later one waits (its window hidden, its question kept) while one before it is up.
--]]

local M = {};

M.ORDER = { 'others', 'unsupported', 'welcome', 'confirm', 'xiui' };

-- Whether each is asking now (seams: tests replace them).
M.asking = {
    others      = function () return require('modules.others').asking ~= nil; end,
    unsupported = function () return require('modules.unsupported').asking ~= nil; end,
    welcome     = function () return require('modules.ui.welcome').asking ~= nil; end,
    confirm     = function () return require('modules.ui.confirmask').asking ~= nil; end,
    xiui        = function () return require('modules.ui.xiuiimport').asking ~= nil; end,
};

---The prompt whose turn it is: the first in ORDER that is asking, or nil.
function M.current()
    for _, id in ipairs(M.ORDER) do
        local f = M.asking[id];
        local ok, yes = pcall(f);
        if ok and yes then return id; end
    end
    return nil;
end

---Whether id may show now: it is asking and none before it is.
function M.mayShow(id) return M.current() == id; end

---Whether a prompt before id is up (so id shouldn't even ask yet).
function M.ahead(id)
    for _, other in ipairs(M.ORDER) do
        if other == id then return false; end
        local ok, yes = pcall(M.asking[other]);
        if ok and yes then return true; end
    end
    return false;
end

return M;
