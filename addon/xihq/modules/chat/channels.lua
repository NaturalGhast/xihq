--[[
* XIHQ - chat channels.
* Maps the game's chat modes (the low byte of text_in's mode) to channels, and holds each channel's
* label, colour and the command that speaks on it. Pure Lua: no Ashita calls, so tests can load it.
--]]

local M = {};

-- Channel ids, in the order the filter lists show them.
M.order = {
    'say', 'shout', 'yell', 'tell', 'party', 'linkshell1', 'linkshell2', 'unity', 'assist', 'emote',
    'npc', 'battle', 'system', 'echo',
};

-- label: shown in menus. short: the tag before a line. speak: the command that sends on it (nil = can't).
-- color: r, g, b (0..1). Our own palette, not a copy of any other game's.
M.info = {
    say        = { label = 'Say',          short = 'S',   speak = '/say',        color = { 0.96, 0.96, 0.94 } },
    shout      = { label = 'Shout',        short = 'Sh',  speak = '/shout',      color = { 1.00, 0.62, 0.35 } },
    yell       = { label = 'Yell',         short = 'Y',   speak = '/yell',       color = { 1.00, 0.80, 0.30 } },
    tell       = { label = 'Tell',         short = 'T',   speak = '/tell',       color = { 1.00, 0.56, 0.82 } },
    party      = { label = 'Party',        short = 'P',   speak = '/party',      color = { 0.45, 0.85, 1.00 } },
    linkshell1 = { label = 'Linkshell 1',  short = 'LS1', speak = '/linkshell',  color = { 0.62, 0.95, 0.52 } },
    linkshell2 = { label = 'Linkshell 2',  short = 'LS2', speak = '/linkshell2', color = { 0.80, 1.00, 0.68 } },
    unity      = { label = 'Unity',        short = 'U',   speak = '/unity',      color = { 0.92, 0.88, 0.55 } },
    assist     = { label = 'Assist',       short = 'A',   speak = nil,           color = { 0.70, 0.78, 1.00 } },
    emote      = { label = 'Emotes',       short = 'E',   speak = '/emote',      color = { 0.82, 0.82, 0.78 } },
    npc        = { label = 'NPC dialogue', short = 'NPC', speak = nil,           color = { 0.98, 0.93, 0.80 } },
    battle     = { label = 'Battle',       short = 'B',   speak = nil,           color = { 0.78, 0.80, 0.84 } },
    system     = { label = 'System',       short = 'Sys', speak = nil,           color = { 0.90, 0.90, 0.88 } },
    echo       = { label = 'Echo & add-ons', short = 'Ec', speak = '/echo',      color = { 0.75, 0.90, 0.90 } },
};

-- The channels you can type on, in the order the channel picker shows them.
M.speakable = { 'say', 'party', 'linkshell1', 'linkshell2', 'tell', 'shout', 'yell', 'unity', 'emote' };

-- Exact modes. "self" marks the line as something you said yourself.
local exact = {
    [1]   = { 'say', true },        [9]   = { 'say', false },
    [2]   = { 'shout', true },      [10]  = { 'shout', false },
    [3]   = { 'yell', true },       [11]  = { 'yell', false },
    [4]   = { 'tell', true },       [12]  = { 'tell', false },
    [5]   = { 'party', true },      [13]  = { 'party', false },
    [6]   = { 'linkshell1', true }, [14]  = { 'linkshell1', false },
    [7]   = { 'emote', true },      [15]  = { 'emote', false },
    [213] = { 'linkshell2', true }, [214] = { 'linkshell2', false },
    [211] = { 'unity', true },      [212] = { 'unity', false },
    [220] = { 'assist', false },    [221] = { 'assist', true },
    [222] = { 'assist', false },    [223] = { 'assist', true },
    [142] = { 'npc', false },       [144] = { 'npc', false },
    [150] = { 'npc', false },       [151] = { 'npc', false },
    [190] = { 'npc', false },
    [205] = { 'linkshell1', false }, -- linkshell message of the day
    [206] = { 'echo', true },       [207] = { 'echo', false },
    [200] = { 'echo', false },
};

-- Battle and action messages: melee, ranged, spells, abilities, effects, defeats, drops of HP.
local battleRanges = {
    { 20, 69 }, { 100, 114 }, { 160, 191 },
};

---Returns the channel for a game chat mode, and whether you said it yourself.
---@param mode number The low byte of the chat mode.
---@return string channel, boolean self
function M.classify(mode)
    local e = exact[mode];
    if e then return e[1], e[2]; end
    for _, r in ipairs(battleRanges) do
        if mode >= r[1] and mode <= r[2] then return 'battle', false; end
    end
    return 'system', false;
end

-- What the sender looks like at the start of a line, per channel (on text without colour codes).
local senderPatterns = {
    say        = { '^([%w_]+) ?: ' },
    shout      = { '^([%w_]+) ?: ' },
    yell       = { '^([%w_]+)%[[^%]]*%]: ', '^([%w_]+) ?: ' },
    tell       = { '^([%w_]+)>> ', '^>>([%w_]+) ?: ' },
    party      = { '^%(([%w_]+)%) ' },
    linkshell1 = { '^<([%w_]+)> ' },
    linkshell2 = { '^%[2%]<([%w_]+)> ' },
    unity      = { '^{([%w_]+)} ' },
    assist     = { '^%[[^%]]*%]%s*([%w_]+) ?: ', '^([%w_]+) ?: ' },
};

-- Channels whose lines start "Name : " in XI; the log shows "Name: ".
M.SPEAKER = { say = true, shout = true, yell = true, tell = true, npc = true, assist = true };

---A line's "Name : words" (at its start only) as "Name: words": the space taken out of the run that holds it.
---segs are changed in place; returns them and the new plain text (as they were when there's no such name).
function M.tidySpeaker(channel, segs, plain)
    if not M.SPEAKER[channel] or type(plain) ~= 'string' or type(segs) ~= 'table' then return segs, plain; end
    local name = plain:match('^([^:%s][^:\n]-) : ');
    if not name or #name > 40 or name:find('%s$') then return segs, plain; end
    local at, pos = 0, #name + 1;   -- the space before the colon
    for _, seg in ipairs(segs) do
        local t = seg.t or '';
        if pos <= at + #t then
            local i = pos - at;
            seg.t = t:sub(1, i - 1) .. t:sub(i + 1);
            return segs, plain:sub(1, pos - 1) .. plain:sub(pos + 1);
        end
        at = at + #t;
    end
    return segs, plain;
end

---Finds who spoke a line, from its plain text.
---@return string|nil
function M.sender(channel, plain)
    local pats = senderPatterns[channel];
    if not pats or not plain then return nil; end
    for _, p in ipairs(pats) do
        local name = plain:match(p);
        if name then return name; end
    end
    return nil;
end

-- Colour table 1 (the \30 codes). Codes Ashita names; others fall back to the line's channel colour.
M.palette1 = {
    [2]   = { 0.49, 0.99, 0.00 }, [3]  = { 0.48, 0.41, 0.93 }, [5]  = { 1.00, 0.00, 1.00 },
    [6]   = { 0.00, 1.00, 1.00 }, [7]  = { 1.00, 0.89, 0.71 }, [8]  = { 1.00, 0.50, 0.31 },
    [65]  = { 0.41, 0.41, 0.41 }, [67] = { 0.60, 0.60, 0.60 }, [68] = { 0.98, 0.50, 0.45 },
    [69]  = { 1.00, 1.00, 0.00 }, [71] = { 0.25, 0.41, 0.88 }, [72] = { 0.55, 0.00, 0.55 },
    [73]  = { 0.93, 0.51, 0.93 }, [76] = { 1.00, 0.39, 0.28 }, [77] = { 1.00, 0.89, 0.88 },
    [78]  = { 0.93, 0.91, 0.67 }, [79] = { 0.00, 1.00, 0.00 }, [80] = { 0.60, 0.98, 0.60 },
    [81]  = { 0.60, 0.20, 0.80 }, [82] = { 0.00, 1.00, 1.00 }, [83] = { 0.00, 1.00, 0.50 },
    [85]  = { 0.91, 0.59, 0.48 }, [88] = { 0.00, 0.98, 0.60 }, [89] = { 0.58, 0.44, 0.86 },
    [90]  = { 0.94, 1.00, 1.00 }, [92] = { 0.88, 1.00, 1.00 }, [96] = { 0.98, 0.98, 0.82 },
    [104] = { 1.00, 0.90, 0.40 }, [105] = { 0.87, 0.63, 0.87 }, [106] = { 1.00, 0.97, 0.86 },
};

---The colour of a run of text: its code if it has one, else its line's channel colour.
---@param seg table A segment from parse (fields c1 or c2).
---@param channel string The line's channel.
---@param colors table|nil Per-channel colour overrides from settings.
function M.color(seg, channel, colors)
    if seg.c1 then
        local c = M.palette1[seg.c1];
        if c then return c; end
    elseif seg.c2 then
        -- Colour table 2 uses chat modes: show it in that mode's channel colour.
        local ch = M.classify(seg.c2);
        return (colors and colors[ch]) or M.info[ch].color;
    end
    return (colors and colors[channel]) or M.info[channel].color;
end

return M;
