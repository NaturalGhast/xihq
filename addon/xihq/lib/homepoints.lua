--[[
* XIHQ - where each Home Point is: its zone, its number there ("Home Point #n") and its x, y (Ashita's, across).
* Made by tools/gen_homepoints.py from the server's scripts/globals/homepoint.lua (LandSandBoat).
--]]

local M = {};

-- [home point index] = { zone, n, x, y }
M.LIST = {
    [0] = { zone = 230, n = 1, x = -85.554, y = -64.554 },  -- Southern San d'Oria #1
    [1] = { zone = 230, n = 2, x = 44.1, y = -34.5 },  -- Southern San d'Oria #2
    [2] = { zone = 230, n = 3, x = 140.5, y = 121 },  -- Southern San d'Oria #3
    [3] = { zone = 231, n = 1, x = -178, y = 71 },  -- Northern San d'Oria #1
    [4] = { zone = 231, n = 2, x = 10, y = 95 },  -- Northern San d'Oria #2
    [5] = { zone = 231, n = 3, x = 70, y = 10 },  -- Northern San d'Oria #3
    [6] = { zone = 232, n = 1, x = -66.077, y = -104.948 },  -- Port San d'Oria #1
    [7] = { zone = 232, n = 2, x = 48, y = -105 },  -- Port San d'Oria #2
    [8] = { zone = 232, n = 3, x = -6, y = -150 },  -- Port San d'Oria #3
    [9] = { zone = 234, n = 1, x = 39, y = -43 },  -- Bastok Mines #1
    [10] = { zone = 234, n = 2, x = 118, y = -58 },  -- Bastok Mines #2
    [11] = { zone = 235, n = 1, x = -293.791, y = -102.539 },  -- Bastok Markets #1
    [12] = { zone = 235, n = 2, x = -328, y = -33 },  -- Bastok Markets #2
    [13] = { zone = 235, n = 3, x = -189, y = 26 },  -- Bastok Markets #3
    [14] = { zone = 236, n = 1, x = 53.645, y = -28.682 },  -- Port Bastok #1
    [15] = { zone = 236, n = 2, x = 42, y = -244 },  -- Port Bastok #2
    [16] = { zone = 237, n = 1, x = 46, y = -19 },  -- Metalworks #1
    [17] = { zone = 238, n = 1, x = -32, y = 132 },  -- Windurst Waters #1
    [18] = { zone = 238, n = 2, x = 138.5, y = -14 },  -- Windurst Waters #2
    [19] = { zone = 239, n = 1, x = -72, y = 125 },  -- Windurst Walls #1
    [20] = { zone = 239, n = 2, x = -212, y = -99 },  -- Windurst Walls #2
    [21] = { zone = 239, n = 3, x = 31, y = -40 },  -- Windurst Walls #3
    [22] = { zone = 240, n = 1, x = -67.980, y = 110.675 },  -- Port Windurst #1
    [23] = { zone = 240, n = 2, x = -207, y = 210 },  -- Port Windurst #2
    [24] = { zone = 240, n = 3, x = 180, y = 226 },  -- Port Windurst #3
    [25] = { zone = 241, n = 1, x = 9, y = 0 },  -- Windurst Woods #1
    [26] = { zone = 241, n = 2, x = 107, y = -56 },  -- Windurst Woods #2
    [27] = { zone = 241, n = 3, x = -92, y = 62 },  -- Windurst Woods #3
    [28] = { zone = 241, n = 4, x = 74, y = -139 },  -- Windurst Woods #4
    [29] = { zone = 243, n = 1, x = -6, y = 0 },  -- Ru'Lude Gardens #1
    [30] = { zone = 243, n = 2, x = 53, y = -57 },  -- Ru'Lude Gardens #2
    [31] = { zone = 243, n = 3, x = -67, y = -25 },  -- Ru'Lude Gardens #3
    [32] = { zone = 244, n = 1, x = -99, y = 167 },  -- Upper Jeuno #1
    [33] = { zone = 244, n = 2, x = 32, y = -44 },  -- Upper Jeuno #2
    [34] = { zone = 244, n = 3, x = -52, y = 16 },  -- Upper Jeuno #3
    [35] = { zone = 245, n = 1, x = -99, y = -183 },  -- Lower Jeuno #1
    [36] = { zone = 245, n = 2, x = 18, y = 54 },  -- Lower Jeuno #2
    [37] = { zone = 246, n = 1, x = 37, y = 9 },  -- Port Jeuno #1
    [38] = { zone = 246, n = 2, x = -155, y = -4 },  -- Port Jeuno #2
    [39] = { zone = 250, n = 1, x = 78, y = -94 },  -- Kazham #1
    [40] = { zone = 249, n = 1, x = -13, y = 87 },  -- Mhaura #1
    [41] = { zone = 252, n = 1, x = -27, y = -47 },  -- Norg #1
    [42] = { zone = 247, n = 1, x = -29, y = -76 },  -- Rabao #1
    [43] = { zone = 248, n = 1, x = 36, y = 35 },  -- Selbina #1
    [44] = { zone = 256, n = 1, x = -84, y = -32 },  -- Western Adoulin #1
    [45] = { zone = 257, n = 1, x = -51, y = 59 },  -- Eastern Adoulin #1
    [46] = { zone = 261, n = 1, x = -107, y = 295 },  -- Ceizak Battlegrounds #1
    [47] = { zone = 262, n = 1, x = -193, y = -252 },  -- Foret de Hennetiel #1
    [48] = { zone = 265, n = 1, x = -415, y = 409 },  -- Morimar Basalt Fields #1
    [49] = { zone = 263, n = 1, x = -420, y = -62 },  -- Yorcia Weald #1
    [50] = { zone = 266, n = 1, x = -23, y = 174 },  -- Marjami Ravine #1
    [51] = { zone = 267, n = 1, x = 210, y = 315 },  -- Kamihr Drifts #1
    [52] = { zone = 142, n = 1, x = 434, y = 171 },  -- Yughott Grotto #1
    [53] = { zone = 143, n = 1, x = 109, y = -147 },  -- Palborough Mines #1
    [54] = { zone = 145, n = 1, x = -132, y = -303 },  -- Giddeus #1
    [55] = { zone = 204, n = 1, x = 243, y = 62 },  -- Fei'Yin #1
    [56] = { zone = 208, n = 1, x = -984, y = -289 },  -- Quicksand Caves #1
    [57] = { zone = 160, n = 1, x = -80, y = 62 },  -- Den of Rancor #1
    [58] = { zone = 162, n = 1, x = -554, y = 66 },  -- Castle Zvahl Keep #1
    [59] = { zone = 130, n = 1, x = 5, y = 526 },  -- Ru'Aun Gardens #1
    [60] = { zone = 130, n = 3, x = -312, y = -422 },  -- Ru'Aun Gardens #3
    [61] = { zone = 130, n = 2, x = -499, y = 167 },  -- Ru'Aun Gardens #2
    [62] = { zone = 130, n = 4, x = 500, y = 158 },  -- Ru'Aun Gardens #4
    [63] = { zone = 130, n = 5, x = 305, y = -427 },  -- Ru'Aun Gardens #5
    [64] = { zone = 26, n = 1, x = -1, y = 107 },  -- Tavnazian Safehold #1
    [65] = { zone = 50, n = 1, x = -21, y = -21 },  -- Aht Urhgan Whitegate #1
    [66] = { zone = 53, n = 1, x = -20, y = -25 },  -- Nashmau #1
    [67] = { zone = 48, n = 1, x = 0, y = 0 },  -- Al Zahbi #1
    [68] = { zone = 80, n = 1, x = -85, y = -66 },  -- Southern San d'Oria [ S] #1
    [69] = { zone = 87, n = 1, x = -293, y = -102 },  -- Bastok Markets [S] #1
    [70] = { zone = 94, n = 1, x = -32, y = 131 },  -- Windurst Waters [S] #1
    [71] = { zone = 158, n = 1, x = -365, y = -36 },  -- Upper Delkfutt's Tower #1
    [72] = { zone = 178, n = 1, x = -13, y = 61 },  -- The Shrine of Ru'Avitau #1
    [73] = { zone = 29, n = 1, x = -520, y = 505 },  -- Riverne - Site #B01 #1
    [74] = { zone = 52, n = 1, x = -98, y = -493 },  -- Bhaflau Thickets #1
    [75] = { zone = 79, n = 1, x = -449, y = -497 },  -- Caedarva Mire #1
    [76] = { zone = 5, n = 1, x = 64, y = 181 },  -- Uleguerand Range #1
    [77] = { zone = 5, n = 2, x = 380, y = -62 },  -- Uleguerand Range #2
    [78] = { zone = 5, n = 3, x = 424, y = 221 },  -- Uleguerand Range #3
    [79] = { zone = 5, n = 4, x = 64, y = 461 },  -- Uleguerand Range #4
    [80] = { zone = 5, n = 5, x = -220, y = -62 },  -- Uleguerand Range #5
    [81] = { zone = 7, n = 1, x = -200, y = 342 },  -- Attohwa Chasm #1
    [82] = { zone = 9, n = 1, x = -58, y = 14 },  -- Pso'Xja #1
    [83] = { zone = 12, n = 1, x = 445, y = -22 },  -- Newton Movalpolos #1
    [84] = { zone = 30, n = 1, x = 189, y = 362 },  -- Riveren - Site #A01 #1
    [85] = { zone = 33, n = 1, x = 7, y = 709 },  -- Al'Taieu #1
    [86] = { zone = 33, n = 2, x = -532, y = 447 },  -- Al'Taieu #2
    [87] = { zone = 33, n = 3, x = 569, y = 410 },  -- Al'Taieu #3
    [88] = { zone = 34, n = 1, x = -12, y = -288 },  -- Grand Palace of Hu'Xzoi #1
    [89] = { zone = 35, n = 1, x = -426, y = 368 },  -- The Garden of Ru'Hmet #1
    [90] = { zone = 61, n = 1, x = -540.844, y = 70.809 },  -- Mount Zhayolm #1
    [91] = { zone = 113, n = 1, x = -303, y = 526 },  -- Cape Teriggan #1
    [92] = { zone = 153, n = 1, x = 88, y = -217 },  -- The Boyahda Tree #1
    [93] = { zone = 160, n = 2, x = 182, y = -62 },  -- Den of Rancor #2
    [94] = { zone = 204, n = 2, x = 102, y = 269 },  -- Fei'Yin #2
    [95] = { zone = 205, n = 1, x = -63, y = 81 },  -- Ifrit's Cauldron #1
    [96] = { zone = 208, n = 2, x = 573, y = -500 },  -- Quicksand Caves #2
    [97] = { zone = 230, n = 4, x = -165, y = 12 },  -- Southern San d'Oria #4
    [98] = { zone = 231, n = 4, x = -132, y = 194 },  -- Northern San d'Oria #4
    [99] = { zone = 234, n = 3, x = 87, y = 1 },  -- Bastok Mines #3
    [100] = { zone = 235, n = 4, x = -192, y = -69 },  -- Bastok Markets #4
    [101] = { zone = 236, n = 3, x = -127, y = 8 },  -- Port Bastok #3
    [102] = { zone = 237, n = 2, x = -76, y = 3 },  -- Metalworks #2
    [103] = { zone = 238, n = 3, x = 5, y = -175 },  -- Windurst Waters #3
    [104] = { zone = 252, n = 2, x = -65, y = 54 },  -- Norg #2
    [105] = { zone = 247, n = 2, x = -21, y = 110 },  -- Rabao #2
    [106] = { zone = 50, n = 2, x = 130, y = -16 },  -- Aht Urhgan Whitegate #2
    [107] = { zone = 50, n = 3, x = -108, y = 108 },  -- Aht Urhgan Whitegate #3
    [108] = { zone = 50, n = 4, x = -99, y = -68 },  -- Aht Urhgan Whitegate #4
    [109] = { zone = 256, n = 2, x = 32, y = -164 },  -- Western Adoulin #2
    [110] = { zone = 257, n = 2, x = -51, y = -96 },  -- Eastern Adoulin #2
    [111] = { zone = 137, n = 1, x = 223, y = -254 },  -- Xarcabard [S] #1
    [112] = { zone = 281, n = 1, x = 5.539, y = 8.133 },  -- Leafallia #1
    [113] = { zone = 155, n = 1, x = -554, y = 66 },  -- Castle Zvahl Keep [S] #1
    [114] = { zone = 126, n = 1, x = -212, y = 93 },  -- Qufim Island #1
    [115] = { zone = 169, n = 1, x = -257.5, y = 82 },  -- Toraimorai Canal #1
    [116] = { zone = 276, n = 1, x = 757, y = 17.5 },  -- Ra'Kaznar Inner Court #1
    [117] = { zone = 25, n = 1, x = -65, y = 563 },  -- Misareaux Coast #1
    [118] = { zone = 238, n = 4, x = -92, y = 54 },  -- Windurst Waters #4
    [119] = { zone = 241, n = 5, x = -43.5, y = -145 },  -- Windurst Woods #5
    [120] = { zone = 26, n = 2, x = 14, y = -5 },  -- Tavnazian Safehold #2
    [121] = { zone = 26, n = 3, x = 73.59, y = 38.87 },  -- Tavnazian Safehold #3
};

---A zone's Home Point #n, or nil.
function M.find(zone, n)
    for _, h in pairs(M.LIST) do
        if h.zone == zone and h.n == n then return h; end
    end
    return nil;
end

return M;
