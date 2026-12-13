--[[
* XIHQ - text in FFXIV's own typefaces, when they have been imported from your own FFXIV client
* (tools\import-xiv.ps1 writes fonts.lua and fonts\font<N>_<plane>.png into Ashita\config\addons\xihq\xiv).
* XIHQ carries no FFXIV files; without them text stays in Segoe UI (theme.lua).
*
* Each glyph is a rectangle of a glyph sheet, drawn as an image. Sizes are given like ImGui's: the pixel
* height of a line. The nearest typeface size at or above it is drawn scaled down, so text stays sharp.
--]]

local gfx = require('modules.ui.gfx');
local debug = require('lib.debug');

local M = { ready = false, fonts = nil };

-- The faces windows use, and the FFXIV typeface each is drawn in. scale: how much bigger than an ImGui
-- font of the same size it is drawn (FFXIV's titles and labels run larger than its body text).
-- min: the fewest glyphs a size needs to count (some sizes only carry digits).
M.FACES = {
    body    = { family = 'AXIS',         scale = 1.00, min = 100, next = nil },
    title   = { family = 'TrumpGothic',  scale = 1.53, min = 100, next = 'body' },
    label   = { family = 'Jupiter',      scale = 1.05, min = 100, next = 'body' },
    number  = { family = 'MiedingerMid', scale = 1.00, min = 100, next = 'body' },
    counter = { family = 'Meidinger',    scale = 1.15, min = 10,  next = 'number' },
};

-- An ImGui font of size px has its em at about 0.75 px and its baseline at about 0.81 px from the top.
local EM, BASE = 0.75, 0.81;

local root;
local sizes = {};      -- family -> { font, ... } sorted by size
local cache, cached = {}, 0;
local failed = {};     -- glyph sheets that didn't load (logged once)

---Loads the imported font tables (once per call; call again after an import).
function M.init(dir)
    root = dir;
    M.ready, M.fonts, sizes, cache, cached, failed = false, nil, {}, {}, 0, {};
    local ok, t = pcall(dofile, dir .. 'fonts.lua');
    if not ok or type(t) ~= 'table' then return false; end
    M.use(t);
    return M.ready;
end

---Takes a fonts table (fonts.lua's contents).
function M.use(t)
    M.fonts, sizes, cache, cached = t, {}, {}, 0;
    for name, f in pairs(t) do
        local family = name:match('^(.-)_%d+$');
        if family and type(f.g) == 'table' then
            local n = 0;
            for _ in pairs(f.g) do n = n + 1; end
            f.count, f.name = n, name;
            sizes[family] = sizes[family] or {};
            table.insert(sizes[family], f);
        end
    end
    for _, list in pairs(sizes) do table.sort(list, function (a, b) return a.size < b.size; end); end
    M.ready = next(sizes) ~= nil;
end

---The UTF-8 text's code points.
local function codepoints(text)
    local out, i, n = {}, 1, #text;
    while i <= n do
        local c = text:byte(i);
        local cp, len;
        if c < 0x80 then cp, len = c, 1;
        elseif c >= 0xF0 then cp, len = c % 0x08, 4;
        elseif c >= 0xE0 then cp, len = c % 0x10, 3;
        elseif c >= 0xC0 then cp, len = c % 0x20, 2;
        else cp, len = 0xFFFD, 1; end
        for k = 1, len - 1 do
            local b = text:byte(i + k);
            if not b then return out; end
            cp = cp * 64 + b % 64;
        end
        out[#out + 1] = cp;
        i = i + len;
    end
    return out;
end
M.codepoints = codepoints;

---The typeface size to draw a face at: the nearest to the em wanted. Shrinking stays sharper than growing,
---so growing counts double and a half (an 18 drawn at 19.5 beats a 36 drawn at half size, which flickers).
local function pick(face, em)
    local list = sizes[face.family];
    if not list then return nil; end
    local best, bestCost;
    for _, f in ipairs(list) do
        if f.count >= face.min then
            local k = em / f.size;
            local cost = k <= 1 and -math.log(k) or math.log(k) * 2.5;
            if not bestCost or cost < bestCost then best, bestCost = f, cost; end
        end
    end
    return best;
end

---How text is laid out in a face at a size: { font, k (scale), w, h, cps } or false (a glyph is missing).
---(Kept by face, size and text: no key string made each call; text is drawn every frame.)
local function layout(text, px, faceName)
    local byFace = cache[faceName];
    if not byFace then byFace = {}; cache[faceName] = byFace; end
    local byPx = byFace[px];
    if not byPx then byPx = {}; byFace[px] = byPx; end
    local l = byPx[text];
    if l ~= nil then return l; end
    l = false;
    local face = M.FACES[faceName];
    local cps = codepoints(text);
    while face do
        local h = px * face.scale;
        local f = pick(face, h * EM);
        if f then
            local k = h * EM / f.size;
            local w, prev, ok = 0, nil, true;
            for _, cp in ipairs(cps) do
                local gl = f.g[cp];
                if not gl then ok = false; break; end
                if prev and f.k then w = w + (f.k[prev * 65536 + cp] or 0) * k; end
                w = w + gl[6] * k;
                prev = cp;
            end
            if ok then l = { font = f, k = k, w = w, h = h, cps = cps }; break; end
        end
        face = face.next and M.FACES[face.next] or nil;
    end
    if cached > 4000 then
        cache, cached = {}, 0;
        byPx = {};
        cache[faceName] = { [px] = byPx };
    end
    byPx[text], cached = l, cached + 1;
    return l;
end

local sheetPath = {};   -- sheet number -> its file (made once, not for each glyph drawn)
local function sheet(t)
    local path = sheetPath[t];
    if not path or sheetPath.root ~= root then
        if sheetPath.root ~= root then sheetPath = { root = root }; end
        path = (root or '') .. 'fonts\\font' .. (math.floor(t / 4) + 1) .. '_' .. (t % 4) .. '.png';
        sheetPath[t] = path;
    end
    local tex = gfx.file(path);
    if not tex and not failed[path] then
        failed[path] = true;   -- (gfx.file tries a file once: out of video memory, it stays failed this load)
        debug.log('xivfont: glyph sheet %s failed to load: its text is measured and drawn in the ImGui font', path);
    end
    return tex;
end

-- A layout whose glyph sheets are all loaded (else its text goes the ImGui way, measured and drawn alike).
local function drawable(l)
    if l.texOk == nil then
        l.texOk = true;
        for _, cp in ipairs(l.cps) do
            if not sheet(l.font.g[cp][1]) then l.texOk = false; break; end
        end
    end
    return l.texOk;
end

---Text's width and line height in a face at a size (px: ImGui-like size in screen pixels); nil when the
---fonts aren't imported, a character isn't in them, or a glyph sheet it needs didn't load (M.draw would
---refuse it: measured here, drawn there in another font, the pieces of a line would part).
function M.measure(text, px, faceName)
    if not M.ready then return nil; end
    local l = layout(tostring(text), px, M.FACES[faceName] and faceName or 'body');
    if not l or not drawable(l) then return nil; end
    return l.w, l.h;
end

---The typeface a face draws the text in ('Jupiter'; 'AXIS' where it falls back), and the font of it
---('Jupiter_46'), or nil as M.measure.
function M.familyOf(text, px, faceName)
    if not M.ready then return nil; end
    local l = layout(tostring(text), px, M.FACES[faceName] and faceName or 'body');
    if not l or not drawable(l) then return nil; end
    return l.font.name and l.font.name:match('^(.-)_%d+$'), l.font.name;
end

-- A layout's glyphs as drawn, made once: { sheet, dx (from the pen's start), dy (from the top), w, h, uv0, uv1 }.
local function quads(l)
    if l.q then return l.q; end
    local f, k = l.font, l.k;
    local tw, th = f.tw or 1024, f.th or 1024;
    local q, pen, prev = {}, 0, nil;
    for _, cp in ipairs(l.cps) do
        local gl = f.g[cp];
        if prev and f.k then pen = pen + (f.k[prev * 65536 + cp] or 0) * k; end
        local w, h = gl[4], gl[5];
        if w > 0 and h > 0 and cp ~= 32 then
            q[#q + 1] = { gl[1], pen, gl[7] * k, w * k, h * k,
                { gl[2] / tw, gl[3] / th }, { (gl[2] + w) / tw, (gl[3] + h) / th } };
        end
        pen = pen + gl[6] * k;
        prev = cp;
    end
    l.q = q;
    return q;
end

-- (ImGui reads the corners as each image is added: the same two tables serve every glyph)
local P0, P1 = { 0, 0 }, { 0, 0 };
local floor = math.floor;

---Draws text with its top-left at x, y. Returns false when it can't (draw it another way).
function M.draw(dl, x, y, text, col, px, faceName)
    if not M.ready then return false; end
    local l = layout(tostring(text), px, M.FACES[faceName] and faceName or 'body');
    if not l or not drawable(l) then return false; end
    local top = y + l.h * BASE - l.font.ascent * l.k;
    local q = quads(l);
    for i = 1, #q do
        local g = q[i];
        local tex = sheet(g[1]);
        local x0, y0 = floor(x + g[2] + 0.5), floor(top + g[3] + 0.5);
        P0[1], P0[2] = x0, y0;
        P1[1], P1[2] = x0 + g[4], y0 + g[5];
        dl:AddImage(tex.ptr, P0, P1, g[6], g[7], col);
    end
    return true;
end

return M;
