--[[
* XIHQ - the game's own zone maps: which map you are on, where a point is on it, and its picture.
*
* Worked out from FFXiMain.dll (2026-12-05):
*   - A table of maps (14-byte rows, TABLE below): zone (u16), map number (u8), a flag (u8), the kind of
*     file (low 4 bits), scale (s8), whether there is a map (s8, 0 = none), the image's number (u16 at +8),
*     x and y offsets (s16 at +10 / +12). It ends at the first row with scale 0.
*   - A point (x across, y up the map) is at x * scale / 5 - offset x, -(y * scale / 5) - offset y on the
*     512 x 512 map the game draws (the grid squares are 32 pixels, from 16 in: "(I-9)").
*   - Which map of a zone you are on (floors, areas) the game works out from your 3D position (MAPNUM
*     below, a call on its zone object); XIHQ asks it the same way the compass does.
*   - The image is file 5312 + n (kind 0), 53295 + n (kind 1) or 54295 + n (kind 2); 5522 is "no map". An
*     image chunk holds either 256 colours and a byte a pixel (bottom row first), or DXT3 blocks. The
*     256-colour kind (B1): the 40-byte bitmap header ends at +57, a u32 (10), the palette at +61 (B, G, R,
*     A; alpha 0x80 = solid), then the pixels. Read 3 bytes late, the picture came out 3 pixels west.
* Checked against the server's navmeshes (2026-12-09): walkable ground lands inside the drawn paths on
* every zone, to a third of a pixel.
* Remapster's sharper maps are used when the kit has them (Ashita\polplugins\DATs\remapster).
--]]

local debug = require('lib.debug');
local okFfi, ffi = pcall(require, 'ffi');
if okFfi then
    pcall(ffi.cdef, 'typedef uint32_t (__thiscall* xihq_mapnum_f)(uint32_t, float, float, float);');
end

local M = { rowsRead = nil, cache = {} };

M.SIG_TABLE = '8A0D????????5333C05684C957743A8A5424188B7424148B7C2410B9';
M.TABLE_AT = 0x1C;
M.SIG_MAPNUM = '8B7424148B4424108B7C240C8B0D????????565057E8????????568D4C240C57';
M.MAPNUM_THIS, M.MAPNUM_CALL = 0x0E, 0x15;
M.MAP_SIZE = 512;
M.MAX_TEXTURE = 1024;   -- bigger pictures (Remapster's are 2048) are halved to this
M.SMOOTH = true;         -- take the speckle out of halved pictures
M.OVERRIDES = { 'polplugins\\DATs\\remapster\\' };

-- Seams for tests.
M.find = function (sig) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0); end
M.read8 = function (a) return ashita.memory.read_uint8(a); end
M.read16 = function (a) return ashita.memory.read_uint16(a); end
M.read32 = function (a) return ashita.memory.read_uint32(a); end
M.readFile = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local d = f:read('*a');
    f:close();
    return d;
end
M.filePath = function (id) return AshitaCore:GetResourceManager():GetFilePath(id); end
M.installPath = function () return AshitaCore:GetInstallPath(); end
M.texture = function (data, size)
    local gfx = require('modules.ui.gfx');
    gfx.label = 'a zone map';
    local t, why = gfx.fromMemory(data, size);
    gfx.label = nil;
    return t, why;
end
M.fileSize = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local n = f:seek('end');
    f:close();
    return n;
end
local mw = require('lib.memwatch');

local function s8(v) return v >= 128 and v - 256 or v; end
local function s16(v) return v >= 32768 and v - 65536 or v; end

---The map table, read once: a list of rows.
function M.rows()
    if M.rowsRead then return M.rowsRead; end
    M.rowsRead = {};
    local ok, f = pcall(M.find, M.SIG_TABLE);
    if not ok or not f or f == 0 then debug.log('maps: table NOT found'); return M.rowsRead; end
    local at = M.read32(f + M.TABLE_AT);
    local rows = {};
    for i = 0, 4095 do
        local r = at + 14 * i;
        local scale = s8(M.read8(r + 5));
        if scale == 0 then break; end
        rows[#rows + 1] = {
            zone = M.read16(r), map = M.read8(r + 2), kind = M.read8(r + 4), scale = scale,
            group = M.read8(r + 6), image = s16(M.read16(r + 8)),
            offX = s16(M.read16(r + 10)), offY = s16(M.read16(r + 12)),
        };
    end
    M.rowsRead = rows;
    debug.log('maps: %d maps in the table at %08X', #rows, at);
    return rows;
end

---The row for a zone's map number (nil when the game has none).
function M.row(zone, map)
    for _, r in ipairs(M.rows()) do
        if r.zone == zone and r.map == map then return r; end
    end
    return nil;
end

local mapnum, mapThis;
---Which of the zone's maps a position (Ashita's x, y across, z height) is on, as the game works it out.
function M.current(x, y, z)
    if mapnum == nil then
        mapnum = false;
        local ok, f = pcall(M.find, M.SIG_MAPNUM);
        if ok and f and f ~= 0 and okFfi then
            mapThis = M.read32(f + M.MAPNUM_THIS);
            local call = f + M.MAPNUM_CALL;
            local target = call + 5 + bit.tobit(M.read32(call + 1));
            local okC, fn = pcall(ffi.cast, 'xihq_mapnum_f', target);
            if okC then mapnum = fn; end
        end
        debug.log('maps: map number call %s', mapnum and 'found' or 'NOT found');
    end
    if not mapnum then return 0; end
    local obj = M.read32(mapThis);
    if obj == 0 then return nil; end
    -- the game keeps positions as x, height, y
    local ok, n = pcall(mapnum, obj, x, z, y);
    if not ok then return nil; end
    return tonumber(n);
end

---Where a point is on a row's map, in the game's 512-pixel map units.
function M.toMap(row, x, y)
    local k = math.abs(row.scale) / 5;
    return x * k - row.offX, -(y * k) - row.offY;
end

---Back from the map to the world (Ashita's x, y).
function M.toWorld(row, mx, my)
    local k = math.abs(row.scale) / 5;
    return (mx + row.offX) / k, -(my + row.offY) / k;
end

---Map pixels per yalm.
function M.pixelsPerYalm(row) return math.abs(row.scale) / 5; end

---A point on the map as numbers, in FFXIV's manner: x across, y down, 1.0 at the grid's first square's
---corner, a square each (so X 6.5 is the middle of column F).
function M.coords(mx, my)
    return (mx - 16) / 32 + 1, (my - 16) / 32 + 1;
end

---The grid square of a point on the map, as the game writes it: column letter, row number.
function M.grid(mx, my)
    local col = math.floor((mx - 16) / 32);
    local row = math.floor((my - 16) / 32) + 1;
    if col < 0 or col > 25 then return nil; end
    return ('%s-%d'):format(string.char(65 + col), row);
end

---The file of a row's picture.
function M.fileId(row)
    if not row then return 5522; end
    local kind = bit.band(row.kind, 0x0F);
    if kind == 0 then return 0x14C0 + row.image; end
    if kind == 1 then return 0xD02F + row.image; end
    if kind == 2 then return 0xD417 + row.image; end
    return 5522;
end

-- ---------------------------------------------------------------- pictures

local function u16(s, i) return s:byte(i) + s:byte(i + 1) * 256; end
local function u32(s, i) return u16(s, i) + u16(s, i + 2) * 65536; end
local function le32(v)
    return string.char(bit.band(v, 0xFF), bit.band(bit.rshift(v, 8), 0xFF), bit.band(bit.rshift(v, 16), 0xFF),
        bit.band(bit.rshift(v, 24), 0xFF));
end

---A DDS file header (fourcc nil: 32-bit A8R8G8B8).
function M.ddsHeader(w, h, fourcc)
    local flags = 0x1007 + (fourcc and 0x80000 or 0x8);
    local pitch = fourcc and (w * h) or (w * 4);
    local pf;
    if fourcc then
        pf = le32(32) .. le32(0x4) .. fourcc .. le32(0) .. le32(0) .. le32(0) .. le32(0) .. le32(0);
    else
        pf = le32(32) .. le32(0x41) .. le32(0) .. le32(32) .. le32(0x00FF0000) .. le32(0x0000FF00) ..
            le32(0x000000FF) .. le32(0xFF000000);
    end
    return 'DDS ' .. le32(124) .. le32(flags) .. le32(h) .. le32(w) .. le32(pitch) .. le32(0) .. le32(0) ..
        string.rep('\0', 44) .. pf .. le32(0x1000) .. le32(0) .. le32(0) .. le32(0) .. le32(0);
end

---The first image chunk of a DAT file: { flag, w, h, at (1-based start of its data) } or nil.
function M.imageChunk(d)
    local o = 0;
    while o + 16 <= #d do
        local v = u32(d, o + 5);
        local kind = bit.band(v, 0x7F);
        local size = bit.band(bit.rshift(v, 7), 0x7FFFF) * 16;
        if kind == 0x20 then
            local at = o + 17;
            return { flag = d:byte(at), w = u32(d, at + 0x15), h = u32(d, at + 0x19), at = at, size = size - 16 };
        end
        if size <= 0 then return nil; end
        o = o + size;
    end
    return nil;
end

---A 3x3 median of a w x h byte plane (edges repeat), as a new plane.
function M.median3(a, w, h)
    local o = ffi.new('uint8_t[?]', w * h);
    local min, max = math.min, math.max;
    for y = 0, h - 1 do
        local r0, r1, r2 = a + max(y - 1, 0) * w, a + y * w, a + min(y + 1, h - 1) * w;
        local dst = o + y * w;
        for x = 0, w - 1 do
            local xl, xr = max(x - 1, 0), min(x + 1, w - 1);
            local p0, p1, p2, p3, p4, p5, p6, p7, p8 = r0[xl], r0[x], r0[xr], r1[xl], r1[x], r1[xr], r2[xl], r2[x], r2[xr];
            -- the 19-step median-of-9 network, with min/max (no branches to guess wrong on stippled pictures)
            p1, p2 = min(p1, p2), max(p1, p2); p4, p5 = min(p4, p5), max(p4, p5); p7, p8 = min(p7, p8), max(p7, p8);
            p0, p1 = min(p0, p1), max(p0, p1); p3, p4 = min(p3, p4), max(p3, p4); p6, p7 = min(p6, p7), max(p6, p7);
            p1, p2 = min(p1, p2), max(p1, p2); p4, p5 = min(p4, p5), max(p4, p5); p7, p8 = min(p7, p8), max(p7, p8);
            p3 = max(p0, p3); p5 = min(p5, p8); p4, p7 = min(p4, p7), max(p4, p7);
            p6 = max(p3, p6); p1, p4 = min(p1, p4), max(p1, p4); p2 = min(p2, p5);
            p4 = min(p4, p7); p4, p2 = min(p4, p2), max(p4, p2); p4 = max(p6, p4);
            p4 = min(p4, p2);
            dst[x] = p4;
        end
    end
    return o;
end

---KB a DAT image takes to make into a texture (its buffers and the texture's copy in the game's memory), at most
---maxTex across, smoothed or not; nil when it isn't one toDds makes.
function M.cost(d, maxTex, smooth)
    local c = M.imageChunk(d);
    if not c or c.w <= 0 or c.h <= 0 or c.w > 4096 or c.h > 4096 then return nil; end
    local w, h = c.w, c.h;
    local f = 1;
    while w / f > maxTex or h / f > maxTex do f = f * 2; end
    if c.flag == 0xA1 then
        if maxTex >= M.MAX_TEXTURE then f = 1; end   -- DXT3 kept as it is unless asked smaller
        if f == 1 then return 2 * w * h / 1024; end   -- DXT3 as it is: the DDS string, then the texture
        return (w / f) * (h / f) * 24 / 1024;        -- decoded smaller: sums, the DDS, the texture
    end
    local out = (w / f) * (h / f) * 4;
    return ((f > 1 and smooth) and 7 * w * h or 0) / 1024 + 2 * out / 1024;   -- (planes, medians), DDS, texture
end

---DXT3 blocks (w x h, top row first) made f times smaller as a 32-bit DDS (cdata, its size, its width): each
---block decoded, its texels summed into the pixel they fall in. Without the 16 MB a whole decode would take.
function M.dxt3Small(src, w, h, f)
    local ow, oh = w / f, h / f;
    local sum = ffi.new('uint32_t[?]', ow * oh * 4);   -- B, G, R, A sums
    local pr, pg, pb = ffi.new('uint32_t[4]'), ffi.new('uint32_t[4]'), ffi.new('uint32_t[4]');
    local bw, bh = w / 4, h / 4;
    local band, rshift = bit.band, bit.rshift;
    for by = 0, bh - 1 do
        for bx = 0, bw - 1 do
            local b = src + (by * bw + bx) * 16;
            local c0, c1 = b[8] + b[9] * 256, b[10] + b[11] * 256;
            pr[0], pg[0], pb[0] = rshift(c0, 11) * 255 / 31, band(rshift(c0, 5), 63) * 255 / 63, band(c0, 31) * 255 / 31;
            pr[1], pg[1], pb[1] = rshift(c1, 11) * 255 / 31, band(rshift(c1, 5), 63) * 255 / 63, band(c1, 31) * 255 / 31;
            pr[2], pg[2], pb[2] = (2 * pr[0] + pr[1]) / 3, (2 * pg[0] + pg[1]) / 3, (2 * pb[0] + pb[1]) / 3;
            pr[3], pg[3], pb[3] = (pr[0] + 2 * pr[1]) / 3, (pg[0] + 2 * pg[1]) / 3, (pb[0] + 2 * pb[1]) / 3;
            local idx = b[12] + b[13] * 256 + b[14] * 65536 + b[15] * 16777216;
            for i = 0, 15 do
                local x, y = bx * 4 + i % 4, by * 4 + rshift(i, 2);
                local k = band(rshift(idx, 2 * i), 3);
                local a = band(rshift(b[rshift(i, 1)], (i % 2) * 4), 15) * 17;
                local o = ((y - y % f) / f * ow + (x - x % f) / f) * 4;
                sum[o], sum[o + 1], sum[o + 2], sum[o + 3] = sum[o] + pb[k], sum[o + 1] + pg[k], sum[o + 2] + pr[k],
                    sum[o + 3] + a;
            end
        end
    end
    local head = M.ddsHeader(ow, oh, nil);
    local size = #head + ow * oh * 4;
    local out = ffi.new('uint8_t[?]', size);
    ffi.copy(out, head, #head);
    local n = f * f;
    for i = 0, ow * oh * 4 - 1 do out[#head + i] = sum[i] / n; end
    return out, size, ow;
end

---A DAT image as a DDS file (string or cdata, and its size), or nil and why. maxTex, smooth: M.MAX_TEXTURE,
---M.SMOOTH unless given (smaller, unsmoothed while the game is low on memory).
function M.toDds(d, maxTex, smooth)
    maxTex = maxTex or M.MAX_TEXTURE;
    if smooth == nil then smooth = M.SMOOTH; end
    local c = M.imageChunk(d);
    if not c then return nil, 'no image'; end
    local w, h = c.w, c.h;
    if w <= 0 or h <= 0 or w > 4096 or h > 4096 then return nil, 'odd size'; end
    if c.flag == 0xA1 then
        local fourcc = d:sub(c.at + 57, c.at + 60):reverse();   -- stored backwards: '3TXD'
        local n = u32(d, c.at + 61);
        if #d < c.at + 68 + n - 1 then return nil, 'short DXT data'; end
        local f = 1;   -- (as it is: 4 MB at 2048; smaller only when asked, the game short of memory)
        while maxTex < M.MAX_TEXTURE and (w / f > maxTex or h / f > maxTex) do f = f * 2; end
        if f > 1 and fourcc == 'DXT3' and w % 4 == 0 and h % 4 == 0 and n >= w * h then
            return M.dxt3Small(ffi.cast('const uint8_t*', d) + c.at + 68, w, h, f);
        end
        local data = d:sub(c.at + 69, c.at + 68 + n);
        local dds = M.ddsHeader(w, h, fourcc) .. data;
        return dds, #dds, w;
    end
    if c.flag ~= 0xB1 and c.flag ~= 0x91 then return nil, ('image kind %02X'):format(c.flag); end
    local palAt = c.at + (c.flag == 0xB1 and 61 or 57);
    local pixAt = palAt + 1024;
    if #d < pixAt - 1 + w * h then return nil, 'short image'; end
    local f = 1;
    while w / f > maxTex or h / f > maxTex do f = f * 2; end
    local ow, oh = w / f, h / f;
    local src = ffi.cast('const uint8_t*', d);
    -- palette entries are B, G, R, A (alpha 0x80 = solid)
    local pr, pg, pb, pa = ffi.new('uint32_t[256]'), ffi.new('uint32_t[256]'), ffi.new('uint32_t[256]'), ffi.new('uint32_t[256]');
    for i = 0, 255 do
        local e = palAt - 1 + i * 4;
        pb[i] = src[e]; pg[i] = src[e + 1]; pr[i] = src[e + 2]; pa[i] = math.min(255, src[e + 3] * 2);
    end
    local head = M.ddsHeader(ow, oh, nil);
    local size = #head + ow * oh * 4;
    local out = ffi.new('uint8_t[?]', size);
    ffi.copy(out, head, #head);
    local px = src + pixAt - 1;
    local n = f * f;
    local o = #head;
    if f > 1 and smooth then
        -- Remapster's big pictures are stippled in 256 colours: a 3x3 median per colour takes the speckle out
        -- and keeps the lines, before halving
        local planes = {};
        for c, p in ipairs({ pb, pg, pr, pa }) do
            local plane = ffi.new('uint8_t[?]', w * h);
            for y = 0, h - 1 do
                local row, dst = px + (h - 1 - y) * w, plane + y * w;   -- bottom row first
                for x = 0, w - 1 do dst[x] = p[row[x]]; end
            end
            planes[c] = c < 4 and M.median3(plane, w, h) or plane;
        end
        local b, g, r, a = planes[1], planes[2], planes[3], planes[4];
        for oy = 0, oh - 1 do
            for ox = 0, ow - 1 do
                local sb, sg, sr, sa = 0, 0, 0, 0;
                for dy = 0, f - 1 do
                    local at = (oy * f + dy) * w + ox * f;
                    for dx = at, at + f - 1 do sb, sg, sr, sa = sb + b[dx], sg + g[dx], sr + r[dx], sa + a[dx]; end
                end
                out[o], out[o + 1], out[o + 2], out[o + 3] = sb / n, sg / n, sr / n, sa / n;
                o = o + 4;
            end
        end
        return out, size, ow;
    end
    for oy = 0, oh - 1 do
        for ox = 0, ow - 1 do
            local r, g, b, a = 0, 0, 0, 0;
            for dy = 0, f - 1 do
                local row = px + (h - 1 - (oy * f + dy)) * w + ox * f;   -- bottom row first
                for dx = 0, f - 1 do
                    local i = row[dx];
                    r, g, b, a = r + pr[i], g + pg[i], b + pb[i], a + pa[i];
                end
            end
            out[o], out[o + 1], out[o + 2], out[o + 3] = b / n, g / n, r / n, a / n;
            o = o + 4;
        end
    end
    return out, size, ow;
end

---Where a file is (Remapster's copy first, when the kit has one).
function M.path(id)
    local ok, p = pcall(M.filePath, id);
    if not ok or not p or p == '' then return nil; end
    local rel = p:match('[\\/](ROM%d*[\\/].+)$');
    if rel then
        local okI, root = pcall(M.installPath);
        if okI and root then
            if not root:match('[\\/]$') then root = root .. '\\'; end
            for _, sub in ipairs(M.OVERRIDES) do
                local q = root .. sub .. rel:gsub('/', '\\');
                local f = io.open(q, 'rb');
                if f then f:close(); return q; end
            end
        end
    end
    return p;
end

---A map's picture as a texture ({ image, ptr }), or false when it can't be made. Kept per file.
M.KEEP = 4;          -- pictures kept, the ones looked at last
M.RETIRE_AFTER = 3;  -- seconds a dropped picture is still held (a frame being drawn may still use it)
M.clock = os.clock;

local function used(id)
    M.order = M.order or {};
    for i, v in ipairs(M.order) do if v == id then table.remove(M.order, i); break; end end
    M.order[#M.order + 1] = id;
end

---Drops pictures nobody looked at lately. They are released by Lua's collector, which can run in the middle
---of a frame, so each is held a few seconds more: never freed while a draw list still points at it.
---Pictures kept: M.KEEP, fewer while the game's memory is tight (2) or low (1).
function M.keep()
    local lv = mw.level();
    if lv == 'low' then return 1; end
    if lv == 'tight' then return math.min(2, M.KEEP); end
    return M.KEEP;
end

local function prune(keep)
    local now = M.clock();
    M.retired = M.retired or {};
    M.order = M.order or {};
    keep = keep or M.keep();
    while #M.order > keep do
        local old = table.remove(M.order, 1);
        if M.cache[old] then M.retired[#M.retired + 1] = { tex = M.cache[old], at = now }; end
        M.cache[old] = nil;
    end
    local keep = {};
    for _, r in ipairs(M.retired) do if now - r.at < M.RETIRE_AFTER then keep[#keep + 1] = r; end end
    M.retired = keep;
end

-- A texture that couldn't be made (the game's memory short for a moment: a big picture's buffers not yet
-- collected) is tried again a few times, a while apart; a file that isn't there or can't be read is not.
M.RETRY_AFTER, M.TRIES = 2, 4;
M.failed = {};
-- Refused for the game's memory (lib/memwatch: zoning, too little free): no map for now, asked again after
-- WAIT_AFTER; not a failure. Made smaller and unsmoothed (SMALL across) when only that fits.
M.WAIT_AFTER = 5;
M.SMALL = 512;
M.TINY = 256;
M.wait = {};

---Lets go of the pictures (memwatch's shedder): all of them at a zone change, all but the last looked at while
---low, all but two while tight. Held a few seconds more. Returns how many went.
function M.shed(why)
    local before = M.order and #M.order or 0;
    prune(why == 'zone' and 0 or why == 'low' and 1 or math.min(2, M.KEEP));
    return before - #M.order;
end

---KB the pictures hold now (/xihq mem).
function M.held()
    local kb = 0;
    for _, t in pairs(M.cache) do if t then kb = kb + (t.kb or 0); end end
    return kb;
end

mw.shedders.maps = function (why) return M.shed(why); end
mw.holders.maps = function () return M.held(); end

-- Whether the game has room to make d into a texture: the size and smoothing to make it at, or nil and why.
-- Smoothing (28 MB of buffers for Remapster's 2048) only with room to spare; then each smaller step that costs less,
-- down to M.TINY across, until one fits.
local function fits(d)
    local steps = {};
    if M.SMOOTH and mw.level() == 'ok' then steps[1] = { M.MAX_TEXTURE, true }; end
    steps[#steps + 1] = { M.MAX_TEXTURE, false };
    local size = M.SMALL;
    while size >= M.TINY do
        if size < M.MAX_TEXTURE then steps[#steps + 1] = { size, false }; end
        size = size / 2;
    end
    local first, last;
    for i, st in ipairs(steps) do
        local cost = M.cost(d, st[1], st[2]);
        if not cost then return M.MAX_TEXTURE, false; end   -- (toDds says why it can't)
        if not last or cost < last then
            last = cost;
            local ok, why = mw.room(cost, i == 1 and 'a zone map' or ('a zone map (%d)'):format(st[1]));
            if ok then return st[1], st[2]; end
            first = first or why;
            if why == 'zoning' or why == 'full' then return nil, why; end
        end
    end
    return nil, first;
end

local function wait(id, why)
    M.wait[id] = mw.later(M.wait[id], M.clock(), why);
    debug.log('maps: picture %d not made now (%s); again in %.0f s', id, tostring(why), M.wait[id].at - M.clock());
    return false;
end

function M.picture(id)
    local t = M.cache[id];
    if t ~= nil then
        local f = t == false and M.failed[id];
        if not (f and f.n < M.TRIES and M.clock() - f.at >= M.RETRY_AFTER) then
            if M.order and M.order[#M.order] ~= id then used(id); end
            return t;
        end
    end
    if mw.waiting(M.wait[id], M.clock()) then return false; end
    t = false;
    local path = M.path(id);
    -- the file itself is a few MB: read only when that fits
    local fsize = path and M.fileSize(path);
    if fsize and not mw.room(fsize / 1024, 'a zone map file') then return wait(id, 'its file'); end
    local d = path and M.readFile(path);
    if d then
        local maxTex, smooth = fits(d);
        if not maxTex then return wait(id, smooth); end
        local okD, dds, size = pcall(M.toDds, d, maxTex, smooth);
        d = nil;
        if okD and dds then
            local why;
            t, why = M.texture(dds, size);
            if not t and type(why) == 'string' and why:sub(1, 7) == 'memory:' then
                return wait(id, why:match('^memory: (%a+)') or why);
            end
            if not t then
                collectgarbage('collect');   -- the buffers of pictures made before, then once more
                t, why = M.texture(dds, size);
            end
            if t then
                M.failed[id], M.wait[id] = nil, nil;
                t.small = maxTex < M.MAX_TEXTURE or nil;
            else
                local f = M.failed[id] or { n = 0 };
                f.n, f.at = f.n + 1, M.clock();
                M.failed[id] = f;
                t = false;
            end
            debug.log('maps: picture %d from %s: %s', id, path,
                t and 'made' or ('texture failed (%s), try %d of %d'):format(tostring(why), M.failed[id].n, M.TRIES));
        else
            debug.log('maps: picture %d from %s: %s', id, path, tostring(size or dds));
        end
    else
        debug.log('maps: picture %d not read (%s)', id, tostring(path));
    end
    M.cache[id] = t;
    used(id);
    prune();
    return t;
end

return M;
