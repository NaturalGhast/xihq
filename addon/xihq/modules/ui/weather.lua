--[[
* XIHQ - the weather where you are, from the game's own packets (as the XIFO weather add-on reads it):
*
*   0x00A in    zone-in: the weather at 0x68 (u16)
*   0x057 in    the weather changed: the weather at 0x08 (u16)
*
* Loaded in the middle of a zone, it isn't known until the next change or zone.
--]]

local M = { now = nil, at = 0 };

-- the game's weathers (0 .. 19), each with its element and FFXIV's icon (ui/icon/060000, imported) for it
M.LIST = {
    [0] = { 'Clear',         nil,         60202 },   -- XIV's Fair Skies
    [1] = { 'Sunshine',      nil,         60201 },   -- XIV's Clear Skies: the full sun
    [2] = { 'Clouds',        nil,         60203 },
    [3] = { 'Fog',           nil,         60204 },
    [4] = { 'Hot Spell',     'Fire',      60213 },
    [5] = { 'Heat Wave',     'Fire',      60214 },
    [6] = { 'Rain',          'Water',     60207 },
    [7] = { 'Squall',        'Water',     60208 },
    [8] = { 'Dust Storm',    'Earth',     60211 },
    [9] = { 'Sand Storm',    'Earth',     60212 },
    [10] = { 'Wind',         'Wind',      60205 },
    [11] = { 'Gales',        'Wind',      60206 },
    [12] = { 'Snow',         'Ice',       60215 },
    [13] = { 'Blizzards',    'Ice',       60216 },
    [14] = { 'Thunder',      'Lightning', 60209 },
    [15] = { 'Thunderstorms', 'Lightning', 60210 },
    [16] = { 'Auroras',      'Light',     60218 },
    [17] = { 'Stellar Glare', 'Light',    60232 },
    [18] = { 'Gloom',        'Dark',      60217 },
    [19] = { 'Darkness',     'Dark',      60222 },
};

M.clock = function () return os.clock(); end

local function u16(s, at)
    local a, b = s:byte(at + 1, at + 2);
    if not a or not b then return nil; end
    return a + b * 256;
end

local function set(wx)
    if wx and M.LIST[wx] then M.now, M.at = wx, M.clock(); end
end

---What it is now: { id, name, element, icon } or nil when not known yet.
function M.current()
    local w = M.now and M.LIST[M.now];
    if not w then return nil; end
    return { id = M.now, name = w[1], element = w[2], icon = w[3] };
end

function M.packet_in(e)
    local s = e.data;
    if type(s) ~= 'string' then return; end
    if e.id == 0x00A then
        M.now = nil;   -- a new zone: its weather, or not known
        set(u16(s, 0x68));
    elseif e.id == 0x057 then
        set(u16(s, 0x08));
    end
end

return M;
