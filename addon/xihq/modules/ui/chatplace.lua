--[[
* XIHQ - the chat window as a HUD element: sized like the rest of the HUD (the base size times its own size
* from HUD Layout, or the default size) and placed in HUD Layout. The chat (modules/chat) draws its own
* window and asks wm.chatSize for its size; this is what HUD Layout sees of it.
--]]

local wm = require('modules.ui.wm');

local M = {};

M.W, M.H = 560, 300;   -- its box at 100% on a 1080p screen, until the chat has been drawn

local function chat()
    local mod = package.loaded['modules.chat.init'];
    return type(mod) == 'table' and mod or nil;
end

M.def = {
    id = 'chat', label = 'Chat', hud = true, w = M.W, h = M.H, x = 0, y = 0.99,   -- left edge, bottom 1% up
    -- drawn by the chat itself, never by wm; always shown (the chat's own settings turn it off)
    external = true, alwaysShown = true,
};

---Its box at size factor s1 (base size x its size), now drawn at s0: w, h, and x, y keeping its bottom-left
---where it is (or at its home, when the chat hasn't been drawn).
function M.def.box(s1, s0, sw, sh)
    local c = chat();
    local b = c and c.box and c.box();
    if b and b.w and b.h and s0 and s0 > 0 then
        local w, h = b.w * s1 / s0, b.h * s1 / s0;
        return w, h, b.x, b.y + b.h - h;
    end
    local x, y = wm.hudHome(M.def, s1, sw, sh);
    local w, h = wm.hudBox(M.def, s1);
    return w, h, x, y;
end

---Moves the chat window there (its top-left), from HUD Layout's Save or a layout used.
function M.def.moveTo(x, y)
    local c = chat();
    if c and c.placeAt then c.placeAt({ x = x, y = y }); end
end

return M;
