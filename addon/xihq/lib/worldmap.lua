--[[
* XIHQ - the map levels above an area: its region, then its continent. Data only, no pictures: the continent
* maps are the game's own files, read from the player's install when shown (lib/maps picture()).
*
* What is here was checked against the game, nothing guessed:
*   - The game has no map picture for a region. Its continent maps (no rows in the map table) are files
*     5312 (the Middle Lands; also 53443), 53416 (the Aradjiah Continent) and 53569 (the Ulbuka Continent).
*   - Region dots: where /regionmap and /besiegemap put each region, on the game's 512-pixel picture
*     (their screens lined up on the pictures, then each dot found on them). Ulbuka has no such screen,
*     so its regions are listed instead of dotted.
*   - Which regions are on which continent: the regions' lists of their areas (region ids: lib/regions).
--]]

local regions = require('lib.regions');

local M = {};

-- In order (the list of top-level maps). dots: [region id] = { x, y, its name's side (right when none) } on the
-- 512-pixel picture.
-- also: the continent's other regions, with no dot.
M.CONTINENTS = {
    {
        key = 'middle', name = 'The Middle Lands', file = 5312,
        dots = {
            [9]  = { 160, 112 },   -- Valdeaunia
            [8]  = { 249, 127 },   -- Fauregandi
            [16] = { 330, 127 },   -- Tu'Lia
            [19] = { 174, 160 },   -- San d'Oria
            [2]  = { 236, 151 },   -- Norvallen
            [10] = { 307, 159 },   -- Qufim
            [0]  = { 174, 178 },   -- Ronfaure
            [22] = { 282, 199 },   -- Jeuno
            [7]  = { 354, 216, 'below' },   -- Aragoneu
            [11] = { 410, 208 },   -- Li'Telor
            [18] = { 73, 232, 'above' },   -- Tavnazian Archipelago
            [1]  = { 179, 233 },   -- Zulkheim
            [4]  = { 248, 229 },   -- Derfland
            [13] = { 93, 256 },    -- Vollbow
            [6]  = { 370, 257 },   -- Kolshushu
            [17] = { 241, 291 },   -- Movalpolos
            [5]  = { 348, 290 },   -- Sarutabaruta
            [20] = { 217, 310 },   -- Bastok
            [3]  = { 166, 312, 'left' },   -- Gustaberg
            [21] = { 344, 325 },   -- Windurst
            [12] = { 84, 349 },    -- Kuzotz
            [15] = { 434, 385, 'above' },   -- Elshimo Uplands
            [14] = { 393, 385, 'left' },   -- Elshimo Lowlands
        },
        also = { 24, 26 },          -- Tavnazian Marquisate, Lumoria
    },
    {
        key = 'aradjiah', name = 'The Aradjiah Continent', file = 53416,
        dots = {
            [31] = { 240, 143 },   -- Arrapago Islands
            [32] = { 260, 224 },   -- Alzadaal
            [30] = { 289, 283 },   -- Halvung
            [28] = { 375, 307 },   -- Aht Urhgan (Whitegate, Al Zahbi, Bhaflau)
            [29] = { 274, 388 },   -- Mamool Ja Savagelands
        },
        also = {},
    },
    {
        key = 'ulbuka', name = 'The Ulbuka Continent', file = 53569,
        dots = {},
        also = { 44, 45 },          -- Adoulin Islands, East Ulbuka
    },
};

M.SIZE = 512;   -- the pictures' size the dots are in

---A continent by key.
function M.continent(key)
    for _, c in ipairs(M.CONTINENTS) do if c.key == key then return c; end end
    return nil;
end

---The continent a region (id) is on, or nil.
function M.continentOf(region)
    if region == nil then return nil; end
    for _, c in ipairs(M.CONTINENTS) do
        if c.dots[region] then return c; end
        for _, r in ipairs(c.also) do if r == region then return c; end end
    end
    return nil;
end

---A continent's regions (ids): dotted ones first (north to south), then the others.
function M.regionsOf(c)
    local out = {};
    for id in pairs(c.dots) do out[#out + 1] = id; end
    table.sort(out, function (a, b)
        local pa, pb = c.dots[a], c.dots[b];
        if pa[2] ~= pb[2] then return pa[2] < pb[2]; end
        return pa[1] < pb[1];
    end);
    for _, id in ipairs(c.also) do out[#out + 1] = id; end
    return out;
end

---A region's name (nil: none).
function M.regionName(id) return regions.NAMES[id]; end

return M;
