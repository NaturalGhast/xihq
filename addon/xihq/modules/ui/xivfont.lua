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
    if M.dropPages then M.dropPages(); end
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
-- The sheets' Direct3D format: gfx.A8L8, grey and alpha in 2 bytes a pixel, half the memory (a sheet is white, its
-- alpha the glyphs: the same pixels drawn; 16 MB less for 5 sheets on XI Forever); nil, 32-bit as every picture.
-- A sheet that can't be made in 2 bytes (a card or Wine without the format) is made in 32-bit. /xihq debug glyphs.
M.sheetFormat = gfx.A8L8;
local function sheet(t)
    local path = sheetPath[t];
    if not path or sheetPath.root ~= root then
        if sheetPath.root ~= root then sheetPath = { root = root }; end
        path = (root or '') .. 'fonts\\font' .. (math.floor(t / 4) + 1) .. '_' .. (t % 4) .. '.png';
        sheetPath[t] = path;
    end
    local fmt = M.sheetFormat;
    local tex = gfx.file(path, fmt);
    if not tex and fmt and gfx.files[path .. '|' .. tostring(fmt)] == false then
        tex = gfx.file(path, nil);   -- (tried in 2 bytes and failed, not waiting: 32-bit, as before)
    end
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

-- Ashita's draw list hands out a new function each time a method is looked up on it: AddImage is looked up once
-- a list (a window draws all its text on one), not once a text.
local addDl, addFn;
local function addImageOf(dl)
    if dl ~= addDl then addDl, addFn = dl, dl.AddImage; end
    return addFn;
end
local floor = math.floor;

-- Each glyph sheet's texture, asked of gfx once a frame (memwatch.frameAt, set as each frame starts), not for
-- every glyph: some 5,000 a frame with the chat log up, each a lookup, a call to gfx.file and its prune.
-- (gfx still hears each sheet is drawn, once a frame: it lets go of pictures not drawn for a while.)
local texOf, texAt = {}, {};
local loaded = package.loaded;
local function frameNow()
    local mw = loaded['lib.memwatch'];
    return mw and mw.frameAt;
end
M.sheetAsks = 0;   -- (tests: sheets asked of gfx)
local function sheetFor(t, at)
    if at ~= nil and texAt[t] == at then return texOf[t]; end
    M.sheetAsks = M.sheetAsks + 1;
    local tex = sheet(t);
    texOf[t], texAt[t] = tex, at;
    return tex;
end

---The glyph sheets in another format (nil: 32-bit; gfx.A8L8): the loaded ones let go (made again as drawn),
---and the pages of text made from them.
function M.setSheetFormat(format)
    M.sheetFormat = format;
    if root then gfx.forget(root .. 'fonts\\'); end
    texOf, texAt, failed = {}, {}, {};
    if M.dropPages then M.dropPages(); end
end

---KB the glyph sheets loaded now take (/xihq debug glyphs).
function M.sheetsKb()
    local kb, n, prefix = 0, 0, (root or '') .. 'fonts\\';
    for key, t in pairs(gfx.files) do
        if t and key:sub(1, #prefix) == prefix then kb, n = kb + (t.kb or 0), n + 1; end
    end
    return kb, n;
end

---Draws text with its top-left at x, y. Returns false when it can't (draw it another way).
function M.draw(dl, x, y, text, col, px, faceName)
    if not M.ready then return false; end
    local l = layout(tostring(text), px, M.FACES[faceName] and faceName or 'body');
    if not l or not drawable(l) then return false; end
    local top = y + l.h * BASE - l.font.ascent * l.k;
    local q = quads(l);
    local at = frameNow();
    -- The draw list's method fetched once a list, not once a glyph: Ashita's draw list hands out a new function
    -- each time a method is looked up on it (some 50 bytes made a glyph: most of the chat log's 112 KB a frame).
    local addImage = addImageOf(dl);
    for i = 1, #q do
        local g = q[i];
        local tex = sheetFor(g[1], at);
        if not tex then return true; end   -- (let go of since drawable() saw it: the rest next frame)
        local x0, y0 = floor(x + g[2] + 0.5), floor(top + g[3] + 0.5);
        P0[1], P0[2] = x0, y0;
        P1[1], P1[2] = x0 + g[4], y0 + g[5];
        addImage(dl, tex.ptr, P0, P1, g[6], g[7], col);
    end
    return true;
end

-- ---------------------------------------------------------------- text drawn once with its shadow
-- Text with a shadow was drawn twice, glyph by glyph: the shadow's glyphs in black, then the text's (some 2,400
-- pictures a frame with the chat and windows up, each a call into Ashita: a third of XIHQ's frame). Here a text
-- is drawn once into a page (a texture of texts, M.PAGE square) as it would be drawn on screen: every glyph's
-- shadow, then every glyph, blended as the screen blends them, each pixel sampled as the GPU samples the glyph
-- sheet (linear, at the pixel's centre). The page is white where the text is and black where only its shadow
-- is: drawn with the text's colour as the tint, the shadow stays black. One picture a text, not two a glyph.
--   ratio: the shadow's alpha over the text's (the shadow's colour is drawn as ratio x the text's alpha).
-- Pages are asked of lib/memwatch (M.PAGE_KB each, M.PAGES at most: its room, its reserve kept) and made while
-- memory is 'ok' or 'tight' (retail with HD packs sits at tight); while it's low, or at a zone change, they are
-- let go and text goes the two-draw way again. A page full: the one drawn least
-- lately is cleared (never one drawn this frame). M.BUDGET pixels of new text are made a frame; text past it is
-- drawn the two-draw way until its turn.

M.bake = true;                  -- (/xihq debug bake on|off: to compare)
M.PAGE = 1024;                  -- pixels square
M.PAGES = 2;
M.PAGE_KB = M.PAGE * M.PAGE * 4 / 1024;   -- a managed A8R8G8B8 texture's copy in the game's memory
M.BUDGET = 40000;               -- pixels of new text made a frame (about 1 ms: a long chat line is ~0.5 ms)
M.MAX_RATIO = 1;                -- a shadow more opaque than its text (dim text) is drawn the two-draw way

local okFfi, ffi = pcall(require, 'ffi');
M.sys = {
    level = function () return require('lib.memwatch').level(); end,
    room = function (kb, what) return require('lib.memwatch').room(kb, what); end,
    clock = os.clock,
    ---A blank page: { ptr, image } or nil and why.
    newPage = function (size)
        local okD, d3d8 = pcall(require, 'd3d8');
        if not okD or not d3d8 then return nil, 'no d3d8'; end
        local dev = gfx.device and gfx.device();
        if dev == nil then return nil, 'no device'; end
        local raw = ffi.new('IDirect3DTexture8*[1]');
        local hr = ffi.C.D3DXCreateTexture(ffi.cast('IDirect3DDevice8*', dev), size, size, 1, 0, 21, 1, raw);   -- A8R8G8B8, managed
        if hr ~= 0 or raw[0] == nil then return nil, ('D3DX %X'):format(tonumber(hr) or 0); end
        local image = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', raw[0]));
        local res, desc = image:GetLevelDesc(0);
        if res ~= 0 or desc.Width ~= size or desc.Height ~= size or desc.Format ~= 21 then return nil, 'odd texture'; end
        return { image = image, ptr = tonumber(ffi.cast('uint32_t', image)) };
    end,
    ---A page's pixels to write (B, G, R, A rows; the whole page): bits, pitch, or nil.
    lockPage = function (page)
        local hr, lock = page.image:LockRect(0, nil, 0);
        if hr ~= 0 or lock == nil then return nil; end
        return ffi.cast('uint8_t*', lock.pBits), lock.Pitch;
    end,
    unlockPage = function (page) page.image:UnlockRect(0); end,
    ---A glyph sheet's pixels to read (from gfx.file's texture): bits, pitch, width, height, bytes a pixel and
    ---where in it the alpha is (32-bit: B, G, R, A; A8L8: L, A), or nil.
    lockSheet = function (tex)
        local image = tex and tex.image;
        if not image then return nil; end
        local res, desc = image:GetLevelDesc(0);
        if res ~= 0 or not desc or (desc.Format ~= 21 and desc.Format ~= 51) then return nil; end
        local hr, lock = image:LockRect(0, nil, 0x10);   -- (read only)
        if hr ~= 0 or lock == nil then return nil; end
        local two = desc.Format == 51;
        return ffi.cast('const uint8_t*', lock.pBits), lock.Pitch, desc.Width, desc.Height, two and 2 or 4, two and 1 or 3;
    end,
    unlockSheet = function (tex) tex.image:UnlockRect(0); end,
    retire = function (page)   -- (gfx holds it a few seconds: a draw list may still point at it)
        local r = gfx.retired;
        if r then r[#r + 1] = { tex = page, at = (gfx.clock or os.clock)() }; end
    end,
};

M.pages = {};
local bakeNow, spent = nil, 0;   -- the frame, and pixels made in it
M.made, M.cleared = 0, 0;        -- (tests, /xihq mem)

---KB the pages hold now (lib/memwatch's /xihq mem).
function M.heldKb() return #M.pages * M.PAGE_KB; end

---Lets every page go (memory tight or low, the fonts imported again, /xihq debug bake off).
function M.dropPages()
    local n = #M.pages;
    for i = n, 1, -1 do
        local p = M.pages[i];
        pcall(M.sys.retire, p.tex);
        p.tex, M.pages[i] = nil, nil;   -- (texts made on it: made again, or drawn the two-draw way)
    end
    return n;
end

-- room for w x h on a page (rows of texts, left to right): page, x, y; or nil
local function fit(p, w, h)
    if p.sx + w > M.PAGE then p.sy, p.sx, p.rowH = p.sy + p.rowH, 0, 0; end
    if p.sy + h > M.PAGE then return nil; end
    local x, y = p.sx, p.sy;
    p.sx = p.sx + w + 1;   -- (a pixel between texts: linear sampling at an edge reads no neighbour)
    if h + 1 > p.rowH then p.rowH = h + 1; end
    return x, y;
end

local function clearPage(p)
    local bits, pitch = M.sys.lockPage(p.tex);
    if not bits then return false; end
    ffi.fill(bits, pitch * M.PAGE, 0);
    M.sys.unlockPage(p.tex);
    p.gen, p.sx, p.sy, p.rowH = p.gen + 1, 0, 0, 0;
    M.cleared = M.cleared + 1;
    return true;
end

local function place(w, h, now)
    for _, p in ipairs(M.pages) do
        local x, y = fit(p, w, h);
        if x then return p, x, y; end
    end
    if #M.pages < M.PAGES then
        local ok, why = M.sys.room(M.PAGE_KB, 'XIV text');
        if ok then
            local okP, tex = pcall(M.sys.newPage, M.PAGE);
            if okP and tex then
                local p = { tex = tex, gen = 0, sx = 0, sy = 0, rowH = 0, used = now, usedAt = M.sys.clock() };
                if clearPage(p) then
                    M.pages[#M.pages + 1] = p;
                    local x, y = fit(p, w, h);
                    if x then return p, x, y; end
                    return nil;
                end
            end
        end
    end
    -- every page full: the one drawn least lately starts again (never one drawn this frame)
    local old;
    for _, p in ipairs(M.pages) do
        if p.used ~= now and (not old or p.usedAt < old.usedAt) then old = p; end
    end
    if old and clearPage(old) then
        local x, y = fit(old, w, h);
        if x then return old, x, y; end
    end
    return nil;
end

-- (scratch: a text's coverage as it is made, premultiplied: alpha, and white)
local cA, cW, cN = nil, nil, 0;
local function canvas(n)
    if n > cN then
        cN = math.max(n, 4096);
        cA, cW = ffi.new('double[?]', cN), ffi.new('double[?]', cN);
    end
    ffi.fill(cA, n * 8, 0);
    ffi.fill(cW, n * 8, 0);
end

-- Blends a layer of the text's glyphs into the canvas (W x H, its (0, 0) at canvas pixel (ox, oy) of the
-- screen's): every glyph g at its spot, sampled as the GPU samples it, with alpha k; white: the glyph's colour.
local function layer(q, l, sheets, fx, topRel, ox, oy, W, H, alphaK, white)
    local floorf = floor;
    for gi = 1, #q do
        local g = q[gi];
        local sh = sheets[g[1]];
        local bits, pitch, tw, th, bpp, ao = sh[1], sh[2], sh[3], sh[4], sh[5] or 4, sh[6] or 3;
        local X0 = floorf(fx + g[2] + 0.5) + ox;
        local Y0 = floorf(topRel + g[3] + 0.5) + oy;
        local gw, gh = g[4], g[5];
        local su0, sv0 = g[6][1] * tw, g[6][2] * th;
        local kx, ky = (g[7][1] * tw - su0) / gw, (g[7][2] * th - sv0) / gh;   -- sheet pixels a screen pixel
        for j = 0, math.ceil(gh) - 1 do
            local cy = j + 0.5;
            local py = Y0 + j;
            if cy < gh and py >= 0 and py < H then
                local sy = sv0 + cy * ky - 0.5;
                local y0 = floorf(sy);
                local ty = sy - y0;
                local y1 = y0 + 1;
                if y0 < 0 then y0 = 0; elseif y0 > th - 1 then y0 = th - 1; end
                if y1 < 0 then y1 = 0; elseif y1 > th - 1 then y1 = th - 1; end
                local r0, r1 = bits + y0 * pitch, bits + y1 * pitch;   -- (B, G, R, A; or L, A)
                for i = 0, math.ceil(gw) - 1 do
                    local cx = i + 0.5;
                    local px = X0 + i;
                    if cx < gw and px >= 0 and px < W then
                        local sx = su0 + cx * kx - 0.5;
                        local x0 = floorf(sx);
                        local tx = sx - x0;
                        local x1 = x0 + 1;
                        if x0 < 0 then x0 = 0; elseif x0 > tw - 1 then x0 = tw - 1; end
                        if x1 < 0 then x1 = 0; elseif x1 > tw - 1 then x1 = tw - 1; end
                        local i0, i1 = x0 * bpp, x1 * bpp;
                        local a = (r0[i0 + ao] * (1 - tx) + r0[i1 + ao] * tx) * (1 - ty)
                            + (r1[i0 + ao] * (1 - tx) + r1[i1 + ao] * tx) * ty;
                        a = a / 255 * alphaK;
                        if a > 0 then
                            local at = py * W + px;
                            local keep = 1 - a;
                            cA[at] = a + cA[at] * keep;
                            if white then
                                -- (the sheet's own colour, sampled as its alpha is: white in an import, but its
                                -- edges blend as the GPU blends them whatever it is)
                                local wv = (r0[i0] * (1 - tx) + r0[i1] * tx) * (1 - ty) + (r1[i0] * (1 - tx) + r1[i1] * tx) * ty;
                                cW[at] = a * wv / 255 + cW[at] * keep;
                            else
                                cW[at] = cW[at] * keep;
                            end
                        end
                    end
                end
            end
        end
    end
end

-- Makes a text's picture on a page: { page, gen, u0, v0, u1, v1, dx, dy, w, h } or nil (no room, a sheet
-- unreadable). fx, fy: where in its pixel the text starts; o: the shadow's offset (whole pixels); ratio as above.
local function make(l, fx, fy, o, ratio, now)
    local q = quads(l);
    if #q == 0 then return nil; end
    local topRel = fy + l.h * BASE - l.font.ascent * l.k;
    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge;
    for gi = 1, #q do
        local g = q[gi];
        local X0, Y0 = floor(fx + g[2] + 0.5), floor(topRel + g[3] + 0.5);
        if X0 < minX then minX = X0; end
        if Y0 < minY then minY = Y0; end
        if X0 + math.ceil(g[4]) + o > maxX then maxX = X0 + math.ceil(g[4]) + o; end
        if Y0 + math.ceil(g[5]) + o > maxY then maxY = Y0 + math.ceil(g[5]) + o; end
    end
    local W, H = maxX - minX, maxY - minY;
    if W <= 0 or H <= 0 or W > M.PAGE or H > M.PAGE then return nil; end
    if spent + W * H > M.BUDGET then return nil; end
    -- the glyph sheets' pixels
    local sheets, locked, ok = {}, {}, true;
    for gi = 1, #q do
        local t = q[gi][1];
        if not sheets[t] then
            local tex = sheet(t);
            local bits, pitch, tw, th, bpp, ao;
            if tex then bits, pitch, tw, th, bpp, ao = M.sys.lockSheet(tex); end
            if not bits then ok = false; break; end
            sheets[t] = { bits, pitch, tw, th, bpp, ao };
            locked[#locked + 1] = tex;
        end
    end
    local p, x, y;
    if ok then p, x, y = place(W, H, now); end
    if p then
        spent = spent + W * H;
        canvas(W * H);
        local okL, err = pcall(function ()
            layer(q, l, sheets, fx, topRel, o - minX, o - minY, W, H, ratio, false);   -- the shadow, under it all
            layer(q, l, sheets, fx, topRel, -minX, -minY, W, H, 1, true);              -- the text
        end);
        if not okL then ok = false; debug.log('xivfont: a text not made (%s)', tostring(err)); end
    end
    for _, tex in ipairs(locked) do pcall(M.sys.unlockSheet, tex); end
    if not (ok and p) then return nil; end
    local bits, pitch = M.sys.lockPage(p.tex);
    if not bits then return nil; end
    for j = 0, H - 1 do
        local row = bits + (y + j) * pitch + x * 4;
        local base = j * W;
        for i = 0, W - 1 do
            local a = cA[base + i];
            local o4 = i * 4;
            if a > 0 then
                local w = floor(cW[base + i] / a * 255 + 0.5);
                row[o4], row[o4 + 1], row[o4 + 2], row[o4 + 3] = w, w, w, floor(a * 255 + 0.5);
            else
                row[o4], row[o4 + 1], row[o4 + 2], row[o4 + 3] = 0, 0, 0, 0;
            end
        end
    end
    M.sys.unlockPage(p.tex);
    M.made = M.made + 1;
    local S = M.PAGE;
    return { page = p, gen = p.gen, uv0 = { x / S, y / S }, uv1 = { (x + W) / S, (y + H) / S },
        dx = minX, dy = minY, w = W, h = H };
end

local Q0, Q1 = { 0, 0 }, { 0, 0 };
---Draws text with its top-left at x, y and its shadow o pixels down and right, in one picture (as M.draw of the
---shadow, then of the text). col: the text's colour (u32); ratio: the shadow's alpha over the text's. Returns
---false when it isn't drawn so (draw the two the old way).
function M.drawShadowed(dl, x, y, text, col, px, faceName, o, ratio)
    if not (M.bake and M.ready and okFfi) then return false; end
    if not ratio or ratio > M.MAX_RATIO or ratio <= 0 then return false; end
    local l = layout(tostring(text), px, M.FACES[faceName] and faceName or 'body');
    if not l or not drawable(l) then return false; end
    local now = frameNow();
    if now ~= bakeNow then bakeNow, spent = now, 0; end
    local ix, iy = floor(x), floor(y);
    local fxq, fyq = floor((x - ix) * 16), floor((y - iy) * 16);
    local rq = floor(ratio * 64 + 0.5);
    local key = ((rq * 64 + o) * 16 + fxq) * 16 + fyq;
    local made = l.baked;
    if not made then made = {}; l.baked = made; end
    local e = made[key];
    if e and e.gen ~= e.page.gen then e = nil; end   -- (its page started again)
    if e and not e.page.tex then e = nil; end
    if not e then
        if M.sys.level() == 'low' then return false; end
        local okM, made1 = pcall(make, l, (fxq + 0.5) / 16, (fyq + 0.5) / 16, o, rq / 64, now);
        if not okM then
            -- (Direct3D refused something: text goes the two-draw way this load, never a window lost to it)
            M.bake = false;
            pcall(M.dropPages);
            debug.log('xivfont: text no longer drawn once with its shadow (%s)', tostring(made1));
            return false;
        end
        e = made1;
        if not e then return false; end
        made[key] = e;
    end
    local p = e.page;
    p.used, p.usedAt = now, M.sys.clock();
    Q0[1], Q0[2] = ix + e.dx, iy + e.dy;
    Q1[1], Q1[2] = Q0[1] + e.w, Q0[2] + e.h;
    addImageOf(dl)(dl, p.tex.ptr, Q0, Q1, e.uv0, e.uv1, col);
    return true;
end

-- memory low, or a zone change (lib/memwatch): the pages let go; text goes the two-draw way
do
    local okM, mwm = pcall(require, 'lib.memwatch');
    if okM and mwm and mwm.shedders then
        mwm.shedders.xivtext = function (why)
            if why == 'low' or why == 'zone' then return M.dropPages(); end   -- (not 'tight': kept there)
            return 0;
        end
        mwm.holders.xivtext = function () return M.heldKb(); end
    end
end

return M;
