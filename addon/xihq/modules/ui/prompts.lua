--[[
* XIHQ - the prompts XIHQ can raise as it loads, one at a time, in this order:
*   others       add-ons that clash (modules/others): first, as its answer can unload them
*   binds        Ashita binds on XIHQ's keys (modules/ui/bindask)
*   unsupported  movement and camera modes on another server (modules/unsupported)
*   welcome      the first load's XIV import and theme (modules/ui/welcome)
*   confirm      Enter (Confirm) to interact with your target, asked once (modules/ui/confirmask)
*   xiui         XIUI's hotbars to import, once per character (modules/ui/xiuiimport)
*   pad          "Gamepad detected", the first pad input with no input mode chosen (modules/pad/padask)
*   tab          "Tab targeting": Tab's filters, once per character (modules/ui/tabask)
*   rclick       "Right-click": Interact or Menu, once per character (modules/ui/rclickask)
*   menugap      uncovered-menu reports, once (modules/ui/menugap)
* A later one waits (its window hidden, its question kept) while one before it is up.
*
* None of them asks or shows by itself until the player has been settled in the world for M.SETTLE seconds
* (M.free: logged in with a character's settings, XIHQ's windows on, not between zones, not logging out), and
* none while XIHQ unloads. At logout Ashita switches to the default settings, where nothing was ever answered,
* while the game still reads as in the world: without this, a prompt flashed up as the game closed.
--]]

local M = {};

M.SETTLE = 3;   -- seconds free before a prompt may ask or show
M.now = function () return os.clock(); end
M.free = function () return false; end   -- set by XIHQ: in the world as above
M.since = nil;      -- when free began
M.settled = false;  -- free for M.SETTLE seconds
M.off = false;      -- unloading: nothing shows again

---Each frame, before the prompts' own ticks: whether they're settled.
function M.tick()
    local ok, free = pcall(M.free);
    if M.off or not (ok and free == true) then M.since, M.settled = nil, false; return; end
    local t = M.now();
    if M.since == nil then M.since = t; end
    M.settled = t - M.since >= M.SETTLE;
end

---Another character's settings (and the defaults at logout): settled again from now.
function M.reset() M.since, M.settled = nil, false; end

---Unloading: no prompt shows again; their windows close (the questions not answered).
function M.unload(wm)
    M.off, M.since, M.settled = true, nil, false;
    for _, id in ipairs(M.WINDOWS) do
        pcall(function () if wm and wm.isOpen(id) then wm.close(id); end end);
    end
end

---Whether id may ask now (its tick): settled and none before it up.
function M.ready(id) return M.settled == true and not M.ahead(id); end

---Each prompt's window sync, first: while not settled its window is closed (unanswered: asked again later).
---True: hold (the sync does nothing more).
function M.hold(wm, win)
    if M.settled then return false; end
    pcall(function () if wm and wm.isOpen(win) then wm.close(win); end end);
    return true;
end

M.ORDER = { 'others', 'binds', 'unsupported', 'welcome', 'confirm', 'xiui', 'pad', 'tab', 'rclick', 'menugap' };
-- their windows (wm ids)
M.WINDOWS = { 'others', 'bindask', 'unsupported', 'welcome', 'confirmask', 'xiuiimport', 'padask', 'tabask', 'rclickask',
    'menugapask' };

-- Whether each is asking now (seams: tests replace them).
M.asking = {
    others      = function () return require('modules.others').asking ~= nil; end,
    binds       = function () return require('modules.ui.bindask').asking ~= nil; end,
    unsupported = function () return require('modules.unsupported').asking ~= nil; end,
    welcome     = function () return require('modules.ui.welcome').up(); end,   -- (its import's progress too)
    confirm     = function () return require('modules.ui.confirmask').asking ~= nil; end,
    xiui        = function () return require('modules.ui.xiuiimport').asking ~= nil; end,
    pad         = function () return require('modules.pad.padask').asking ~= nil; end,
    tab         = function () return require('modules.ui.tabask').asking ~= nil; end,
    rclick      = function () return require('modules.ui.rclickask').asking ~= nil; end,
    menugap     = function () return require('modules.ui.menugap').asking ~= nil; end,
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

---Whether id may show now: settled, it is asking and none before it is.
function M.mayShow(id) return M.settled == true and M.current() == id; end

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
