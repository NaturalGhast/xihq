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
* A map file comes from XIPivot's overlays when one has it, as the game's own does (Remapster's sharper maps, under
* whatever folder name the pack was put in): the overlays listed in Ashita\config\pivot\pivot.ini ([overlays] 0, 1,
* ... to the first missing number; the first wins), under its root_path (Ashita\polplugins\DATs by default). XIPivot
* hands its files to the game's own reads, not to XIHQ's, so XIHQ looks the same way. Then the kit's
* polplugins\DATs\remapster, pivot or not.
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
M.MAX_TEXTURE = 1024;   -- 'low' quality: bigger pictures (Remapster's are 2048) are made this size
M.SMOOTH = true;         -- take the speckle out of halved 256-colour pictures
-- Map quality (/xihq map quality, Settings > On Screen): the biggest each kind of picture is made at. Smaller
-- steps follow (1024, 512, 256) when the game hasn't room. DXT3 (most of Remapster's) kept as it is: 4 MB at 2048.
M.QUALITY = {
    low    = { dxt = 1024, pal = 1024, smooth = false },
    medium = { dxt = 4096, pal = 1024, smooth = true },
    high   = { dxt = 4096, pal = 4096, smooth = true },
};
M.QUALITIES = { 'low', 'medium', 'high' };
M.DEFAULT_QUALITY = 'medium';
M.qualityOf = function () return M.DEFAULT_QUALITY; end   -- set by XIHQ: the saved setting
M.STRIPE = 64;           -- source rows smoothed at a time (a 2048-wide picture: under 1 MB of buffers)
M.UPGRADE_AFTER = 30;    -- seconds before a picture made smaller than asked is tried at its size again
M.OVERRIDES = { 'remapster' };    -- overlay folders looked in after XIPivot's own list (pivot.ini's or none)
M.PIVOT_INI = 'config\\pivot\\pivot.ini';
M.PIVOT_ROOT = 'polplugins\\DATs';
M.PIVOT_EVERY = 15;      -- seconds pivot.ini's list is kept before it is read again (the launcher may change it)

-- Seams for tests.
M.find = function (sig) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0); end
M.read8 = function (a) return ashita.memory.read_uint8(a); end
M.read16 = function (a) return ashita.memory.read_uint16(a); end
M.read32 = function (a) return ashita.memory.read_uint32(a); end
M.readFile = function (path)
    if M.lastBlob then M.free(M.lastBlob); end   -- (one left by a make that failed with an error: never more than one)
    local d = M.readBlob(path);
    M.lastBlob = d;
    return d or M.readString(path);
end
M.readString = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local d = f:read('*a');
    f:close();
    return d;
end
M.filePath = function (id) return AshitaCore:GetResourceManager():GetFilePath(id); end
M.installPath = function () return AshitaCore:GetInstallPath(); end
M.texture = function (data, size, keep)   -- keep: in the DDS's own format (DXT3 stays compressed)
    local gfx = require('modules.ui.gfx');
    gfx.label, gfx.keepFormat = 'a zone map', keep == true;
    local t, why = gfx.fromMemory(data, size);
    gfx.label, gfx.keepFormat = nil, nil;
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

-- A map's file read into C's heap, not Lua's: read as a Lua string (Remapster's are several MB) it sat in Lua's
-- heap until the collector came round to it, about 12 MB a map on retail. A blob reads as the string did
-- (d:byte(i), d:sub(i, j), M.len(d), M.bytes(d)), past its end as nil, and is freed once the picture is made
-- or given up (M.free). Strings (the tests' files; no kernel32) work as before.
pcall(ffi.cdef, [[
    void* __stdcall xihq_mp_CreateFileA(const char* name, uint32_t access, uint32_t share, void* sa, uint32_t how,
        uint32_t flags, void* tmpl) __asm__("CreateFileA");
    int __stdcall xihq_mp_ReadFile(void* h, void* buf, uint32_t n, uint32_t* read, void* ov) __asm__("ReadFile");
    int __stdcall xihq_mp_CloseHandle(void* h) __asm__("CloseHandle");
]]);
local Blob = {};
Blob.__index = Blob;
function Blob:byte(i)
    if not self.p or i < 1 or i > self.n then return nil; end
    return self.p[i - 1];
end
function Blob:sub(i, j)
    if not self.p then return ''; end
    i, j = math.max(1, i), math.min(self.n, j);
    if j < i then return ''; end
    return ffi.string(self.p + i - 1, j - i + 1);
end
function M.len(d) return type(d) == 'string' and #d or d.n; end
function M.bytes(d) return type(d) == 'string' and ffi.cast('const uint8_t*', d) or d.p; end
M.blobs = 0;   -- (tests: blobs held now)
---Frees a blob (a string: nothing).
function M.free(d)
    if type(d) ~= 'table' or not d.raw then return; end
    pcall(function () ffi.C.xihq_mp_HeapFree(ffi.C.xihq_mp_GetProcessHeap(), 0, d.raw); end);
    d.raw, d.p, d.n = nil, nil, 0;
    M.blobs = M.blobs - 1;
    if M.lastBlob == d then M.lastBlob = nil; end
end
---A file's bytes in C's heap (a blob), or nil (none, or no kernel32: read it as a string).
M.readBlob = function (path)
    local size = M.fileSize(path);
    if not okFfi or not size or size <= 0 then return nil; end
    local okH, h = pcall(ffi.C.xihq_mp_CreateFileA, path, 0x80000000, 3, nil, 3, 0x80, nil);   -- read, shared, existing
    if not okH or h == nil or ffi.cast('intptr_t', h) == -1 then return nil; end
    local okA, raw = pcall(function () return ffi.C.xihq_mp_HeapAlloc(ffi.C.xihq_mp_GetProcessHeap(), 0, size); end);
    local got = ffi.new('uint32_t[1]');
    local okR = okA and raw ~= nil and ffi.C.xihq_mp_ReadFile(h, raw, size, got, nil) ~= 0 and got[0] == size;
    ffi.C.xihq_mp_CloseHandle(h);
    if not okR then
        if okA and raw ~= nil then ffi.C.xihq_mp_HeapFree(ffi.C.xihq_mp_GetProcessHeap(), 0, raw); end
        return nil;
    end
    M.blobs = M.blobs + 1;
    return setmetatable({ raw = raw, p = ffi.cast('const uint8_t*', raw), n = size }, Blob);
end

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
    local n = M.len(d);
    while o + 16 <= n do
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

-- The big buffers a picture is made in (the planes, the sums, the DDS: tens of MB for one of Remapster's) come
-- from C's heap, not Lua's, and are freed as soon as the texture is made (M.release). Made with ffi.new they
-- sat in Lua's heap until the collector came round to them: opening the area map doubled XIHQ's memory.
-- (kernel32's heap: always there on Windows and under Wine, whichever C runtime Lua was built with)
pcall(ffi.cdef, [[
    void* __stdcall xihq_mp_GetProcessHeap(void) __asm__("GetProcessHeap");
    void* __stdcall xihq_mp_HeapAlloc(void* heap, uint32_t flags, size_t n) __asm__("HeapAlloc");
    int __stdcall xihq_mp_HeapFree(void* heap, uint32_t flags, void* p) __asm__("HeapFree");
]]);
local held = {};
local function cAlloc(n) local hp = ffi.C.xihq_mp_GetProcessHeap(); return ffi.C.xihq_mp_HeapAlloc(hp, 8, n), hp; end   -- (8: zeroed)
function M.buffer(ctype, n)
    local okC, raw = pcall(cAlloc, n * ffi.sizeof(ctype));
    if not okC or raw == nil then return ffi.new(ctype .. '[?]', n); end   -- (no such heap here: Lua's, as before)
    held[#held + 1] = raw;
    return ffi.cast(ctype .. '*', raw);
end
---Frees the buffers of the pictures made since the last call (their textures made, or given up on).
function M.release()
    if #held == 0 then return; end
    local hp = ffi.C.xihq_mp_GetProcessHeap();
    for i = #held, 1, -1 do ffi.C.xihq_mp_HeapFree(hp, 0, held[i]); held[i] = nil; end
end
M.buffers = function () return #held; end   -- (tests)

---A 3x3 median of a w x h byte plane (edges repeat), as a new plane.
function M.median3(a, w, h, o)
    o = o or M.buffer('uint8_t', w * h);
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

---The quality in use: its name and its { dxt, pal, smooth }.
function M.quality()
    local q = M.qualityOf and M.qualityOf();
    if not M.QUALITY[q] then q = M.DEFAULT_QUALITY; end
    return q, M.QUALITY[q];
end

---The biggest across and whether to smooth, for d at the quality in use (q: its { dxt, pal, smooth }).
function M.top(d, q)
    local c = M.imageChunk(d);
    if not c then return M.MAX_TEXTURE, false; end
    if c.flag == 0xA1 then return q.dxt, false; end
    return q.pal, q.smooth;
end

---KB a DAT image takes to make into a texture (its buffers and the texture's copy in the game's memory), at most
---maxTex across, smoothed or not; nil when it isn't one toDds makes.
---  DXT3 as it is: its DDS (w*h bytes) and the texture, still compressed: 8 MB at 2048.
---  DXT3 or 256-colour made s across: the 32-bit DDS and texture, 8*s*s (8 MB at 1024, 2 at 512).
---  256-colour smoothed: a stripe's planes besides (under 1 MB at 2048 wide).
function M.cost(d, maxTex, smooth)
    local c = M.imageChunk(d);
    if not c or c.w <= 0 or c.h <= 0 or c.w > 4096 or c.h > 4096 then return nil; end
    local w, h = c.w, c.h;
    local f = 1;
    while w / f > maxTex or h / f > maxTex do f = f * 2; end
    if c.flag == 0xA1 then
        if f == 1 then return 2 * w * h / 1024; end
        return 8 * (w / f) * (h / f) / 1024;
    end
    local scratch = (f > 1 and smooth) and 7 * w * (M.STRIPE + 2) / 1024 or 0;
    return scratch + 8 * (w / f) * (h / f) / 1024;
end

---What a make at maxTex, smooth comes to: the size across, the kind, and how (the log's words).
function M.describe(d, maxTex, smooth)
    local c = M.imageChunk(d);
    if not c then return '?'; end
    local f = 1;
    while c.w / f > maxTex or c.h / f > maxTex do f = f * 2; end
    local kind = c.flag == 0xA1 and 'DXT3' or '256-colour';
    local how = f == 1 and (c.flag == 0xA1 and 'as it is' or 'full size') or
        ((f > 1 and smooth and c.flag ~= 0xA1) and 'smoothed' or 'unsmoothed');
    return ('%dx%d %s of %dx%d, %s'):format(c.w / f, c.h / f, kind, c.w, c.h, how), c.w / f;
end

---DXT3 blocks (w x h, top row first) made f times smaller as a 32-bit DDS (cdata, its size, its width): each
---block decoded, its texels summed into the pixel they fall in, a band of rows at a time.
function M.dxt3Small(src, w, h, f)
    local ow, oh = w / f, h / f;
    local rows = math.max(1, 4 / f);                  -- output rows one row of blocks reaches
    local sum = M.buffer('uint32_t', ow * rows * 4);   -- B, G, R, A sums
    local pr, pg, pb = ffi.new('uint32_t[4]'), ffi.new('uint32_t[4]'), ffi.new('uint32_t[4]');
    local bw, bh = w / 4, h / 4;
    local band, rshift = bit.band, bit.rshift;
    local head = M.ddsHeader(ow, oh, nil);
    local size = #head + ow * oh * 4;
    local out = M.buffer('uint8_t', size);
    ffi.copy(out, head, #head);
    local n = f * f;
    for by = 0, bh - 1 do
        local base = math.floor(by * 4 / f);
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
                local o = (((y - y % f) / f - base) * ow + (x - x % f) / f) * 4;
                sum[o], sum[o + 1], sum[o + 2], sum[o + 3] = sum[o] + pb[k], sum[o + 1] + pg[k], sum[o + 2] + pr[k],
                    sum[o + 3] + a;
            end
        end
        if (by * 4 + 4) % f == 0 then   -- the band's rows are whole: out, and the sums cleared
            local at = #head + base * ow * 4;
            for i = 0, ow * rows * 4 - 1 do out[at + i] = sum[i] / n; end
            ffi.fill(sum, ow * rows * 4 * 4);
        end
    end
    return out, size, ow;
end

---A DAT image as a DDS file (cdata, its size, its width), or nil and why. maxTex, smooth: M.MAX_TEXTURE,
---M.SMOOTH unless given. DXT3 no wider than maxTex is kept as it is (the texture stays compressed).
function M.toDds(d, maxTex, smooth)
    maxTex = maxTex or M.MAX_TEXTURE;
    if smooth == nil then smooth = M.SMOOTH; end
    local c = M.imageChunk(d);
    if not c then return nil, 'no image'; end
    local w, h = c.w, c.h;
    if w <= 0 or h <= 0 or w > 4096 or h > 4096 then return nil, 'odd size'; end
    local src = M.bytes(d);
    if c.flag == 0xA1 then
        local fourcc = d:sub(c.at + 57, c.at + 60):reverse();   -- stored backwards: '3TXD'
        local n = u32(d, c.at + 61);
        if M.len(d) < c.at + 68 + n - 1 then return nil, 'short DXT data'; end
        local f = 1;
        while w / f > maxTex or h / f > maxTex do f = f * 2; end
        if f > 1 and fourcc == 'DXT3' and w % 4 == 0 and h % 4 == 0 and n >= w * h then
            return M.dxt3Small(src + c.at + 68, w, h, f);
        end
        local head = M.ddsHeader(w, h, fourcc);
        local size = #head + n;
        local out = M.buffer('uint8_t', size);   -- (no copies of the 4 MB as strings; freed by M.release)
        ffi.copy(out, head, #head);
        ffi.copy(out + #head, src + c.at + 68, n);
        return out, size, w, true;
    end
    if c.flag ~= 0xB1 and c.flag ~= 0x91 then return nil, ('image kind %02X'):format(c.flag); end
    local palAt = c.at + (c.flag == 0xB1 and 61 or 57);
    local pixAt = palAt + 1024;
    if M.len(d) < pixAt - 1 + w * h then return nil, 'short image'; end
    local f = 1;
    while w / f > maxTex or h / f > maxTex do f = f * 2; end
    local ow, oh = w / f, h / f;
    -- palette entries are B, G, R, A (alpha 0x80 = solid)
    local pr, pg, pb, pa = ffi.new('uint32_t[256]'), ffi.new('uint32_t[256]'), ffi.new('uint32_t[256]'), ffi.new('uint32_t[256]');
    for i = 0, 255 do
        local e = palAt - 1 + i * 4;
        pb[i] = src[e]; pg[i] = src[e + 1]; pr[i] = src[e + 2]; pa[i] = math.min(255, src[e + 3] * 2);
    end
    local head = M.ddsHeader(ow, oh, nil);
    local size = #head + ow * oh * 4;
    local out = M.buffer('uint8_t', size);
    ffi.copy(out, head, #head);
    local px = src + pixAt - 1;
    local n = f * f;
    local o = #head;
    local function row(y) return px + (h - 1 - y) * w; end   -- (bottom row first)
    if f > 1 and smooth then
        -- Remapster's big pictures are stippled in 256 colours: a 3x3 median per colour takes the speckle out
        -- and keeps the lines, before halving. A stripe of rows at a time (and a row each side), not the whole.
        local k = math.max(1, math.floor(M.STRIPE / f));   -- output rows a stripe
        local sh = k * f + 2;
        local planes, meds = {}, {};
        for ch = 1, 3 do planes[ch] = M.buffer('uint8_t', w * sh); meds[ch] = M.buffer('uint8_t', w * sh); end
        local pal = { pb, pg, pr };
        for oy0 = 0, oh - 1, k do
            local rowsOut = math.min(k, oh - oy0);
            local y0 = oy0 * f - 1;
            local hh = rowsOut * f + 2;
            for ly = 0, hh - 1 do
                local r = row(math.min(math.max(y0 + ly, 0), h - 1));
                for ch = 1, 3 do
                    local p, dst = pal[ch], planes[ch] + ly * w;
                    for x = 0, w - 1 do dst[x] = p[r[x]]; end
                end
            end
            for ch = 1, 3 do M.median3(planes[ch], w, hh, meds[ch]); end
            local b, g, r = meds[1], meds[2], meds[3];
            for oy = oy0, oy0 + rowsOut - 1 do
                for ox = 0, ow - 1 do
                    local sb, sg, sr, sa = 0, 0, 0, 0;
                    for dy = 0, f - 1 do
                        local y = oy * f + dy;
                        local at = (y - y0) * w + ox * f;
                        local srow = row(y) + ox * f;
                        for dx = 0, f - 1 do
                            sb, sg, sr, sa = sb + b[at + dx], sg + g[at + dx], sr + r[at + dx], sa + pa[srow[dx]];
                        end
                    end
                    out[o], out[o + 1], out[o + 2], out[o + 3] = sb / n, sg / n, sr / n, sa / n;
                    o = o + 4;
                end
            end
        end
        return out, size, ow;
    end
    for oy = 0, oh - 1 do
        for ox = 0, ow - 1 do
            local r, g, b, a = 0, 0, 0, 0;
            for dy = 0, f - 1 do
                local rw = row(oy * f + dy) + ox * f;
                for dx = 0, f - 1 do
                    local i = rw[dx];
                    r, g, b, a = r + pr[i], g + pg[i], b + pb[i], a + pa[i];
                end
            end
            out[o], out[o + 1], out[o + 2], out[o + 3] = b / n, g / n, r / n, a / n;
            o = o + 4;
        end
    end
    return out, size, ow;
end

local function slash(dir) return dir:match('[\\/]$') and dir or (dir .. '\\'); end

---XIPivot's settings (pivot.ini's text): its root folder (or nil) and its overlays, the winner first.
function M.parsePivot(text)
    local root, list, section = nil, {}, nil;
    local byNum = {};
    for line in (text or ''):gmatch('[^\r\n]+') do
        line = line:gsub('^%s+', ''):gsub('%s+$', '');
        local sec = line:match('^%[([^%]]+)%]$');
        if sec then
            section = sec:lower();
        elseif line ~= '' and not line:match('^[;#]') then
            local k, v = line:match('^([^=]-)%s*=%s*(.-)$');
            if k then
                if section == 'settings' and k:lower() == 'root_path' and v ~= '' then root = v; end
                if section == 'overlays' and tonumber(k) and v ~= '' then byNum[tonumber(k)] = v; end
            end
        end
    end
    local n = 0;
    while byNum[n] do list[#list + 1] = byNum[n]; n = n + 1; end   -- (XIPivot stops at the first missing number)
    return root, list;
end

local pivot = { at = nil, dirs = nil };
M.pivotCache = pivot;
---The folders a game file may be overlaid from, the winner first: XIPivot's, then M.OVERRIDES under the kit.
function M.overlayDirs()
    local now = M.clock();
    if pivot.dirs and pivot.at and now - pivot.at < M.PIVOT_EVERY and now >= pivot.at then return pivot.dirs; end
    local okI, install = pcall(M.installPath);
    local dirs, seen = {}, {};
    if okI and type(install) == 'string' and install ~= '' then
        install = slash(install);
        local text = M.readString(install .. M.PIVOT_INI);
        local root, list = M.parsePivot(text);
        if root and not (root:match('^%a:') or root:match('^[\\/]')) then root = install .. root; end   -- (relative)
        root = slash(root or (install .. M.PIVOT_ROOT));
        local function add(dir)
            local key = dir:lower():gsub('/', '\\');
            if not seen[key] then seen[key] = true; dirs[#dirs + 1] = dir; end
        end
        for _, name in ipairs(list) do add(slash(root .. name)); end
        for _, name in ipairs(M.OVERRIDES) do add(slash(install .. M.PIVOT_ROOT .. '\\' .. name)); end
        if text and not pivot.said then
            pivot.said = true;
            debug.log('maps: XIPivot overlays: %s', #list > 0 and table.concat(list, ', ') or 'none');
        end
    end
    pivot.at, pivot.dirs = now, dirs;
    return dirs;
end

M.exists = function (path)
    local f = io.open(path, 'rb');
    if f then f:close(); return true; end
    return false;
end

---Where a file is: an overlay's copy (XIPivot's list, the winner first; Remapster's maps), else the game's own.
function M.path(id)
    local ok, p = pcall(M.filePath, id);
    if not ok or not p or p == '' then return nil; end
    local rel = p:match('[\\/](ROM%d*[\\/].+)$');
    if rel then
        rel = rel:gsub('/', '\\');
        for _, dir in ipairs(M.overlayDirs()) do
            local q = dir .. rel;
            if M.exists(q) then return q; end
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

-- Whether the game has room to make d into a texture: the size across and smoothing to make it at, or nil and
-- why. The quality's size first (M.top), then each smaller step that costs less (1024, 512, 256), until one fits.
-- only: just the first (a picture made smaller tried at its size again).
local function fits(d, only)
    local _, q = M.quality();
    local top, smooth = M.top(d, q);
    local steps = { { top, smooth } };
    if smooth and not only then steps[2] = { top, false }; end
    local size = M.MAX_TEXTURE;
    while not only and size >= M.TINY do
        if size < top then steps[#steps + 1] = { size, smooth and size == M.MAX_TEXTURE }; end
        size = size / 2;
    end
    local first, last;
    for i, st in ipairs(steps) do
        local cost = M.cost(d, st[1], st[2]);
        if not cost then return top, false; end   -- (toDds says why it can't)
        if not last or cost < last then
            last = cost;
            local ok, why = mw.room(cost, i == 1 and 'a zone map' or ('a zone map (%d)'):format(st[1]));
            if ok then return st[1], st[2], i > 1; end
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

---Made into a DDS and a texture: the texture (with what it is), or nil and why; d is the file's bytes.
local function make(d, maxTex, smooth)
    local okD, dds, size, _, keep = pcall(M.toDds, d, maxTex, smooth);
    if not okD or not dds then M.release(); return nil, tostring(size or dds), true; end
    local t, why = M.texture(dds, size, keep);
    if not t and not (type(why) == 'string' and why:sub(1, 7) == 'memory:') then
        collectgarbage('collect');   -- the buffers of pictures made before, then once more
        t, why = M.texture(dds, size, keep);
    end
    dds = nil;
    M.release();   -- (D3DX has its own copy now, or none was made)
    return t, why;
end

---A picture made smaller than its quality asks (the game short of room then), tried at its size again now and
---then: the new one in its place once made.
local function upgrade(id, t)
    local now = M.clock();
    if not t.below or now < (t.tryAt or 0) or mw.level() == 'low' then return t; end
    t.tries = (t.tries or 0) + 1;
    t.tryAt = now + math.min(300, M.UPGRADE_AFTER * 2 ^ (t.tries - 1));
    local path = M.path(id);
    local fsize = path and M.fileSize(path);
    if not fsize or not mw.room(fsize / 1024, 'a zone map file') then return t; end
    local d = M.readFile(path);
    if not d then return t; end
    local maxTex, smooth = fits(d, true);
    if not maxTex then M.free(d); return t; end
    local what = M.describe(d, maxTex, smooth);
    local n, why = make(d, maxTex, smooth);
    M.free(d);
    d = nil;
    if not n then
        debug.log('maps: picture %d at its size not made now (%s)', id, tostring(why));
        return t;
    end
    M.retired = M.retired or {};
    M.retired[#M.retired + 1] = { tex = t, at = now };
    M.cache[id] = n;
    debug.log('maps: picture %d made again: %s (%s)', id, what, (M.quality()));
    return n;
end

---Lets every picture go (the quality changed: each made again at the new one when next drawn).
function M.remake()
    prune(0);
    M.wait, M.failed = {}, {};
end

M.QUALITY_MB = { low = 'up to 8 MB a map', medium = 'DXT3 maps 2048 (8 MB), others 1024 smoothed (9 MB)',
    high = 'every map 2048 (8 MB, or 32 MB for 256-colour ones)' };

---/xihq map quality [low|medium|high]: (u: XIHQ's ui settings) the line to show and whether it changed.
function M.command(u, what, v)
    what = what and what:lower() or nil;
    if what ~= 'quality' then return 'Usage: /xihq map quality [low|medium|high]', false; end
    if v == nil then
        local q = M.quality();
        return ('Map quality: %s (%s).'):format(q, M.QUALITY_MB[q]), false;
    end
    v = v:lower();
    if not M.QUALITY[v] then return 'Usage: /xihq map quality [low|medium|high]', false; end
    u.map_quality = v;
    M.remake();
    return ('Map quality: %s (%s).'):format(v, M.QUALITY_MB[v]), true;
end

function M.picture(id)
    local t = M.cache[id];
    if t then t = upgrade(id, t); end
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
        local maxTex, smooth, below = fits(d);
        if not maxTex then M.free(d); return wait(id, smooth); end
        local what = M.describe(d, maxTex, smooth);
        local why, bad;
        t, why, bad = make(d, maxTex, smooth);
        M.free(d);
        d = nil;
        if not t and not bad and type(why) == 'string' and why:sub(1, 7) == 'memory:' then
            return wait(id, why:match('^memory: (%a+)') or why);
        end
        if bad then
            debug.log('maps: picture %d from %s: %s', id, path, tostring(why));
            t = false;
        elseif t then
            M.failed[id], M.wait[id] = nil, nil;
            t.small = maxTex < M.MAX_TEXTURE or nil;
            t.below = below or nil;
            if below then t.tryAt = M.clock() + M.UPGRADE_AFTER; end
            debug.log('maps: picture %d from %s: made %s (%s%s)', id, path, what, (M.quality()),
                below and '; smaller: no room for its size now' or '');
        else
            local f = M.failed[id] or { n = 0 };
            f.n, f.at = f.n + 1, M.clock();
            M.failed[id] = f;
            t = false;
            debug.log('maps: picture %d from %s: texture failed (%s), try %d of %d', id, path, tostring(why), f.n, M.TRIES);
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
