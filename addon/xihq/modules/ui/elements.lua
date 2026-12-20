--[[
* XIHQ - XI's own element icons (Fire, Ice, Wind, Earth, Lightning, Water, Light, Dark): the 16 x 16 pictures
* the game's menus and item descriptions draw, read from the game's own file and made into textures once.
* Nothing of them is kept in XIHQ.
*
* Where they are: ROM/0/1.DAT (beside the game's FFXiMain.dll), image chunks (kind 0x20) named
* "font    elfire" .. "font    eldark", DXT3 (flag 0xA1, laid out as lib/maps reads the zone maps). Their alpha
* runs 0..8 (8 solid, as all the game's art): doubled here.
*
* In the XIV look, XIV's own where its import has them (tools/xivimport): Eureka's painted element art, cut tight
* and made small by the importer at M.HQ_SIZES px (its "ElementsHQ": tools/xivimport/src/elementhq.rs); the
* smallest size at least as big as the icon is drawn (UI scale counts). An import from before that: XIV's element
* glyphs (ui/icon 060651 .. 060656, in the import's "Icons"). XIV has neither for Light or Dark, so those two
* stay XI's; so does any one an import lacks.
*
* Drop-in art (none ships yet): PNGs in addons\xihq\icons\element\, used where present:
* - fire.png .. dark.png (M.FILES): XI's eight redrawn, in place of the game's 16 x 16 ones (the classic look,
*   and wherever XI's are drawn in the XIV look);
* - xiv-light.png, xiv-dark.png (M.XIV_FILES): Light and Dark in the XIV look, in Eureka's style.
* Each may come with copies made small at the M.HQ_SIZES steps, name@16.png and so on: the one at the smallest
* step at least as big as the icon is drawn, else name.png (for over 64 px, and where there's no copy).
* Where the game's file can't be read either, a dot in the element's colour (widgets W.ELEMENT).
*
* Use: elements.draw(dl, x, y, size, e [, alpha]) at x, y (top left), size across; e is the game's id (0 Fire ..
* 7 Dark) or a name ('Fire', 'Lightning' or 'Thunder', 'Light', 'Dark', ...). elements.id(e) gives the id.
--]]

local M = {};

M.FILE = 'ROM\\0\\1.DAT';
M.IMAGES = { [0] = 'elfire', 'elice', 'elwind', 'elearth', 'elthunde', 'elwater', 'elholy', 'eldark' };
M.NAMES = { [0] = 'Fire', 'Ice', 'Wind', 'Earth', 'Lightning', 'Water', 'Light', 'Dark' };
M.XIV = { [0] = 60651, 60652, 60653, 60654, 60655, 60656 };   -- XIV's ui/icon ids (no Light, no Dark)
-- the sizes the importer makes Eureka's art at (elementhq.rs SIZES): part lists of "ElementsHQ", Fire .. Water
M.HQ_SIZES = { 12, 14, 16, 18, 20, 22, 24, 26, 28, 32, 36, 40, 48, 56, 64 };
M.FILES = { [0] = 'fire', 'ice', 'wind', 'earth', 'lightning', 'water', 'light', 'dark' };
M.XIV_FILES = { [6] = 'xiv-light', [7] = 'xiv-dark' };
local WORDS = { fire = 0, ice = 1, wind = 2, earth = 3, lightning = 4, thunder = 4, water = 5, light = 6, holy = 6,
    dark = 7, darkness = 7 };

M.dds = nil;        -- id -> a DDS file (string), read once; {} when the file couldn't be read
M.textures = {};    -- id -> texture ({ image, ptr }) or false (couldn't be made)

-- Seams (tests set these).
M.gameDir = function () return require('modules.chat.autotrans').gameDir(); end
M.readFile = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local d = f:read('*a');
    f:close();
    return d;
end
M.texture = function (dds, size) return require('modules.ui.gfx').fromMemory(dds, size); end
-- A piece of XIV's import (false when the XIV look is off or its import lacks it)
M.xivPiece = function (dl, ref, index, x, y, size, col)
    return require('modules.ui.theme').piece(dl, ref, x, y, x + size, y + size, col, index) == true;
end
-- A drop-in picture (icons\element\<name>.png): a texture, or false when there's none (tried once a path)
M.dropIn = function (name)
    local dir = require('lib.update').addonDir() .. 'icons\\element\\';
    return require('modules.ui.gfx').file(dir .. name .. '.png');
end

---The game's id (0 .. 7) for an id or a name; nil when it's neither.
function M.id(e)
    if type(e) == 'number' then return M.NAMES[e] and e or nil; end
    if type(e) == 'string' then return WORDS[e:lower()]; end
    return nil;
end

local function u32(s, i)
    local a, b, c, d = s:byte(i, i + 3);
    return a + b * 0x100 + c * 0x10000 + d * 0x1000000;
end

-- DXT3 alpha 0..8 (8 solid) as 0..15: each block's first 8 bytes are 16 alpha nibbles.
local function solid(data)
    local out = {};
    for b = 1, #data, 16 do
        local block = { data:byte(b, b + 15) };
        for i = 1, 8 do
            local v = block[i] or 0;
            local lo, hi = math.min(15, (v % 16) * 2), math.min(15, math.floor(v / 16) * 2);
            block[i] = lo + hi * 16;
        end
        out[#out + 1] = string.char(unpack(block));
    end
    return table.concat(out);
end

---The icons in the file's bytes: { [id] = a DDS file } (those found).
function M.parse(d)
    local want = {};
    for id, name in pairs(M.IMAGES) do want[name] = id; end
    local found, left = {}, 8;
    local maps = require('lib.maps');
    local o = 0;
    while o + 16 <= #d and left > 0 do
        local v = u32(d, o + 5);
        local kind = v % 0x80;
        local size = math.floor(v / 0x80) % 0x80000 * 16;
        if size <= 0 then break; end
        if kind == 0x20 then
            local at = o + 17;   -- the image's data (1-based): flag, a 16-byte name, a bitmap header
            local name = d:sub(at + 1, at + 16):match('^font    (%w+)');
            local id = name and want[name];
            if id and not found[id] and d:byte(at) == 0xA1 then
                local w, h = u32(d, at + 0x15), u32(d, at + 0x19);
                local fourcc = d:sub(at + 57, at + 60):reverse();   -- stored backwards
                local n = u32(d, at + 61);
                local data = d:sub(at + 69, at + 68 + n);
                if w > 0 and h > 0 and w <= 64 and h <= 64 and #data == n and fourcc == 'DXT3' then
                    found[id] = maps.ddsHeader(w, h, fourcc) .. solid(data);
                    left = left - 1;
                end
            end
        end
        o = o + size;
    end
    return found;
end

local function load()
    if M.dds then return M.dds; end
    M.dds = {};
    local ok, found = pcall(function ()
        local dir = M.gameDir();
        if not dir then return nil; end
        local d = M.readFile(require('lib.datpath').at(dir, M.FILE));   -- an overlay's copy first
        return d and M.parse(d) or nil;
    end);
    if ok and found then M.dds = found; end
    return M.dds;
end

---An element's icon as a texture ({ image, ptr }), or false when it can't be had.
function M.icon(e)
    local id = M.id(e);
    if not id then return false; end
    local t = M.textures[id];
    if t ~= nil then return t; end
    local dds = load()[id];
    t = false;
    if dds then
        local okT, tex = pcall(M.texture, dds, #dds);
        t = okT and tex or false;
    end
    M.textures[id] = t;
    return t;
end

local function image(dl, t, x, y, size, col)
    if not (t and t.ptr) then return false; end
    dl:AddImage(t.ptr, { x, y }, { x + size, y + size }, { 0, 0 }, { 1, 1 }, col);
    return true;
end

---The size of Eureka's art to draw at size px: the smallest made at least that big (the largest past them).
function M.hqSize(size)
    for _, n in ipairs(M.HQ_SIZES) do
        if n >= size then return n; end
    end
    return M.HQ_SIZES[#M.HQ_SIZES];
end

-- A drop-in at size px: its copy made at that size step (name@<n>.png, n = hqSize), else the one picture
-- (name.png), which the GPU shrinks with no mip levels (grainy far down).
local function dropIn(name, size)
    if not name then return false; end
    local function get(n)
        local ok, t = pcall(M.dropIn, n);
        return ok and t or false;
    end
    local step = M.hqSize(size);
    return (step >= size and get(name .. '@' .. step)) or get(name);
end

---Draws an element's icon at x, y (top left), size across (drawn pixels): in the XIV look XIV's (Eureka's art
---made small, else the glyphs), else XI's (a drop-in redraw, else the game's own), else a dot in its colour.
---False when e isn't an element.
function M.draw(dl, x, y, size, e, alpha)
    local id = M.id(e);
    if not id then return false; end
    local theme = require('modules.ui.theme');
    local col = theme.u32({ 1, 1, 1 }, alpha or 1);
    local function piece(ref, index)
        local okX, drawn = pcall(M.xivPiece, dl, ref, index, x, y, size, col);
        return okX and drawn;
    end
    if theme.ready then
        if M.XIV[id] and piece({ 'ElementsHQ', M.hqSize(size) }, id + 1) then return true; end
        if image(dl, dropIn(M.XIV_FILES[id], size), x, y, size, col) then return true; end
        if M.XIV[id] and piece({ 'Icons', M.XIV[id] }, 1) then return true; end
    end
    if image(dl, dropIn(M.FILES[id], size), x, y, size, col) then return true; end
    local t = M.icon(id);
    if not image(dl, t, x, y, size, col) then
        local c = require('modules.ui.widgets').ELEMENT[id] or { 0.7, 0.7, 0.7 };
        dl:AddCircleFilled({ x + size / 2, y + size / 2 }, size * 0.32, theme.u32(c, alpha or 1), 12);
    end
    return true;
end

---Read again (tests; another client).
function M.reset() M.dds, M.textures = nil, {}; end

return M;
