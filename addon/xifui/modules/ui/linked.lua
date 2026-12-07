--[[
* xifui - settings the game and xifui both have, kept as one: set either (System Configuration or xifui
* Configuration) and the other follows.
*
*   chat colours        xifui's chat channel <-> the game's font colour (0x80RRGGBB, 0x80 a channel is full)
*   camera inversion    xifui's mouselook invert <-> the game's third-person camera (139 left/right, 140 up/down)
--]]

local M = {};

-- xifui chat channel -> the game's font colour setting
M.CHAT = { say = 27, shout = 28, yell = 155, tell = 29, party = 30, linkshell1 = 31, linkshell2 = 179, unity = 176,
    emote = 32, npc = 34, assist = 203, battle = 47, system = 49 };
M.CHANNEL_OF = {};
for ch, id in pairs(M.CHAT) do M.CHANNEL_OF[id] = ch; end

M.INVERT = { x = 139, y = 140 };   -- the game's third-person camera: 0 normal, 1 reversed
M.AXIS_OF = { [139] = 'x', [140] = 'y' };

local function gc() return require('modules.ui.gameconfig'); end
local function xifui()
    local ctx = require('modules.ui.windows.xifuiconfig').ctx;
    return ctx and ctx.settings, ctx;
end

---0..1 colour -> the game's 0x80RRGGBB, and back.
function M.toGame(c)
    local function ch(v) return math.max(0, math.min(255, math.floor((v or 0) * 128 + 0.5))); end
    return 0x80000000 + ch(c[1]) * 0x10000 + ch(c[2]) * 0x100 + ch(c[3]);
end
function M.fromGame(v)
    v = v % 0x100000000;
    local r, g, b = math.floor(v / 0x10000) % 256, math.floor(v / 0x100) % 256, v % 256;
    return { math.min(1, r / 128), math.min(1, g / 128), math.min(1, b / 128) };
end

---xifui's chat colour changed (or was reset: c nil, the channel's own): the game's follows.
function M.chatColour(channel, c)
    local id = M.CHAT[channel];
    if not id or not gc().ready() then return false; end
    if not c then
        local info = require('modules.chat.channels').info[channel];
        c = info and info.color;
        if not c then return false; end
    end
    gc().set(id, M.toGame(c));
    return true;
end

---The game's font colour changed: xifui's chat channel follows.
function M.gameColour(id, v)
    local ch = M.CHANNEL_OF[id];
    local S, ctx = xifui();
    if not ch or not S or not S.chat then return false; end
    local cols = rawget(S.chat, 'colors');
    if not cols then S.chat.colors = {}; cols = S.chat.colors; end
    cols[ch] = M.fromGame(v);
    if ctx.chat and ctx.chat.relayout then pcall(ctx.chat.relayout); end
    return true;
end

---xifui's invert changed (axis 'x' or 'y'): the game's third-person camera follows.
function M.invert(axis, on)
    local id = M.INVERT[axis];
    if not id or not gc().ready() then return false; end
    gc().set(id, on and 1 or 0);
    return true;
end

---The game's camera setting changed: xifui's mouselook invert follows.
function M.gameInvert(id, v)
    local axis = M.AXIS_OF[id];
    local S = xifui();
    if not axis or not S or not S.camera then return false; end
    S.camera['invert_' .. axis] = (v == 1);
    return true;
end

---After a game setting was set from System Configuration: the xifui side follows (and is saved).
function M.fromGameSetting(id, v)
    local done = M.gameColour(id, v) or M.gameInvert(id, v);
    if done then M.unsaved = true; end
    return done;
end

---Saves xifui's settings once the mouse is let go (a slider calls the above every frame it moves).
function M.flush(mouseDown)
    if not M.unsaved or mouseDown then return; end
    M.unsaved = false;
    local _, ctx = xifui();
    if ctx and ctx.save then ctx.save(); end
end

return M;
