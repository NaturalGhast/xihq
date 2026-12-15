--[[
* XIHQ - pictures for ImGui: PNG files and the game's own item icons, made into Direct3D textures once and
* kept. (The same Direct3D call hcicons and craftzilla use.)
*
* Each texture is a managed one: it keeps a copy in the game's own (32-bit) memory. So each is asked of
* lib/memwatch first (M.room): refused (zoning, the game low on memory), the picture is left out for now and
* asked for again a few seconds later (false meanwhile, not kept as failed). While memory is tight a big picture
* (M.HALF_FROM) is made at half its size (its UVs stay the same), and big ones not drawn for a while are let go
* (memwatch's shedders); asked for again, they are made again (only memwatch.FLOOR refuses those).
--]]

local ffi = require('ffi');
local okD3d, d3d8 = pcall(require, 'd3d8');

local M = { files = {}, items = {}, told = false, had = {}, wait = {} };
local mw = require('lib.memwatch');

M.LOW_RETRY = 5;          -- seconds before a picture refused for memory is asked for again
M.HALF_FROM = 8 * 1024;   -- KB: a picture this big or more is made at half size while memory is tight
M.IDLE = { zone = 10, low = 2, tight = 60 };   -- seconds undrawn before a big picture is let go, by why

M.sys = {
    log = function (fmt, ...) pcall(function (...) require('lib.safemode').log(fmt, ...); end, ...); end,
    ---Ashita's Direct3D device (nil: none)
    device = function () return AshitaCore:GetDirect3DDevice(); end,
};

---The first picture that can't be made in a load: why, logged (icons and XIHQ's cursor are pictures).
local function tell(why)
    if M.told then return; end
    M.told = true;
    M.sys.log('Pictures: one could not be made (%s); item icons and the cursor need them.', why);
end

local device;
local function getDevice()
    if device == nil and okD3d and d3d8 and type(d3d8.get_device) == 'function' then
        local ok, dev = pcall(d3d8.get_device);
        if ok then device = dev; end
    end
    return device;
end

---The Direct3D device, from Ashita's d3d8 library or Ashita itself (nil: none yet).
local function findDevice()
    local dev = getDevice();
    if dev == nil then
        local okA, a = pcall(M.sys.device);
        dev = okA and a or nil;
    end
    return dev;
end

M.device = function () return findDevice(); end   -- (xivfont's text pages)

local D3DX_FILTER_NONE = 1;
M.FILTER_SMOOTH = 4;   -- D3DX_FILTER_TRIANGLE: the picture scaled to fill the texture, smoothly

---A texture from image bytes. Sizes must already be powers of two for an exact copy (the importer pads them).
---dim: the texture's width and height (the picture scaled to it; give a filter), else the picture's own.
---dimH: its height, when not dim.
local function p2(v) local n = 1; while n < v do n = n * 2; end return n; end

---The width and height of a PNG or DDS file's picture, and bytes a pixel (nil when it is neither: a bitmap).
function M.dims(data, size)
    if type(data) == 'cdata' and tonumber(size) and size >= 24 then   -- (lib/maps' buffers)
        data = ffi.string(data, math.min(size, 128));
    end
    if type(data) ~= 'string' or #data < 24 then return nil; end
    local function be(i) local a, b, c, d = data:byte(i, i + 3); return ((a * 256 + b) * 256 + c) * 256 + d; end
    local function le(i) local a, b, c, d = data:byte(i, i + 3); return ((d * 256 + c) * 256 + b) * 256 + a; end
    if data:sub(1, 8) == '\137PNG\r\n\26\n' then return be(17), be(21), 4; end
    if data:sub(1, 4) == 'DDS ' and #data >= 88 then
        local fourcc = data:sub(85, 88);
        return le(17), le(13), (fourcc == 'DXT1' and 0.5) or ((fourcc == 'DXT3' or fourcc == 'DXT5') and 1) or 4;
    end
    return nil;
end

---KB the texture of a picture takes in the game's memory (its managed copy); dim / dimH as fromMemory takes them.
---keep: made in the file's own format (a compressed DDS stays compressed); else 32-bit, whatever the file.
function M.estimate(data, size, dim, dimH, keep)
    local w, h, bpp = M.dims(data, size);
    if not keep then bpp = 4; end
    if dim then w, h, bpp = dim, dimH or dim, 4; end
    if not w or not h then return math.max(4, (tonumber(size) or 0) * 4 / 1024); end   -- (a bitmap: about that)
    return p2(w) * p2(h) * (bpp or 4) / 1024;
end

M.label, M.again = nil, nil;   -- the next picture: what it is (memwatch's log); made before and let go
M.keepFormat = nil;            -- the next picture: in its file's format (lib/maps: DXT3 stays 4 MB at 2048, not 16)
M.format = nil;                -- the next picture: in this Direct3D format (M.A8L8: half the memory), not 32-bit
M.A8L8 = 51;                   -- grey and alpha, 2 bytes a pixel: XIV's glyph sheets (white, their alpha the glyphs)
local BYTES = { [51] = 2 };

local function fromMemory(data, size, colorKey, filter, dim, dimH)
    if not okD3d then tell("no d3d8 library"); return nil; end
    if data == nil or size == nil or size <= 0 then return nil; end
    local dev = findDevice();
    if dev == nil then tell('no Direct3D device from Ashita'); return nil; end
    -- the game's memory first: a texture it has no room for is a crash it can't take. (One made before and let
    -- go is asked for as a small one: whoever drew it counts on it.)
    local keep = M.keepFormat == true and dim == nil;
    local want = not keep and M.format or nil;
    local kb = M.estimate(data, size, dim, dimH, keep);
    if want then kb = kb * (BYTES[want] or 4) / 4; end
    local roomOk, why = mw.room(M.again and math.min(kb, mw.BIG - 1) or kb, M.label or 'a picture');
    if not roomOk then return nil, 'memory: ' .. tostring(why); end
    local raw = ffi.new('IDirect3DTexture8*[1]');
    local fmt = keep and 0 or ffi.C.D3DFMT_A8R8G8B8;
    if want then fmt = want; end
    local ok, result = pcall(ffi.C.D3DXCreateTextureFromFileInMemoryEx, ffi.cast('IDirect3DDevice8*', dev), data, size,
        dim or 0xFFFFFFFF, dimH or dim or 0xFFFFFFFF, 1, 0, fmt, ffi.C.D3DPOOL_MANAGED,
        filter or D3DX_FILTER_NONE, filter or D3DX_FILTER_NONE, colorKey or 0, nil, nil, raw);
    if want and ok and (result ~= 0 or raw[0] == nil) then
        -- (a card without that format: 32-bit, as before)
        M.format = nil;
        local t2, why2 = fromMemory(data, size, colorKey, filter, dim, dimH);
        M.format = want;
        return t2, why2;
    end
    if keep and ok and (result ~= 0 or raw[0] == nil) then
        -- (a card without that format: 32-bit, as memory allows)
        local kb4 = M.estimate(data, size, nil, nil, false);
        roomOk, why = mw.room(kb4, M.label or 'a picture');
        if not roomOk then return nil, 'memory: ' .. tostring(why); end
        kb = kb4;
        ok, result = pcall(ffi.C.D3DXCreateTextureFromFileInMemoryEx, ffi.cast('IDirect3DDevice8*', dev), data, size,
            0xFFFFFFFF, 0xFFFFFFFF, 1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED,
            filter or D3DX_FILTER_NONE, filter or D3DX_FILTER_NONE, colorKey or 0, nil, nil, raw);
    end
    if not ok then tell(tostring(result)); return nil, tostring(result); end
    if result ~= 0 or raw[0] == nil then
        local why = 'D3DX ' .. bit.tohex(tonumber(result) or 0);
        tell(why);
        return nil, why;
    end
    local image = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', raw[0]));
    return { image = image, ptr = tonumber(ffi.cast('uint32_t', image)), kb = kb };
end

---Whether fromMemory's why says memory refused it (ask again later; not a failure).
function M.refused(why) return type(why) == 'string' and why:sub(1, 7) == 'memory:'; end

M.fromMemory = fromMemory;

-- Textures let go of, held a while: { { tex, at }, ... }, oldest first. Lua's collector releases a texture
-- (its Direct3D object) whenever it runs, mid-frame too, and a draw list made this frame may still point at
-- it: freed before Present, the game dies.
M.retired = {};
M.RETIRE_AFTER = 3;   -- seconds
M.clock = os.clock;

-- A picture asked for before there is a Direct3D device is asked for again, not kept as failed.
M.DEVICE_RETRY = 1;   -- seconds between looks for one
local noDeviceAt = nil;

---Whether pictures can be tried now (looks for a device once a second while there is none).
local function ready()
    if not okD3d then return true; end   -- never any device: fromMemory says so, kept as failed
    local now = M.clock();
    if noDeviceAt and now - noDeviceAt < M.DEVICE_RETRY then return false; end
    if findDevice() == nil then
        noDeviceAt = now;
        tell('no Direct3D device from Ashita');
        return false;
    end
    noDeviceAt = nil;
    return true;
end

local function prune()
    local r = M.retired;
    if #r == 0 or M.clock() - r[1].at < M.RETIRE_AFTER then return; end
    local now, keep = M.clock(), {};
    for _, e in ipairs(r) do if now - e.at < M.RETIRE_AFTER then keep[#keep + 1] = e; end end
    M.retired = keep;
end

---Holds textures let go of (a list of them; false entries skipped) for a few seconds before they may be
---released. Each call adds to what is held.
function M.retire(list)
    local now = M.clock();
    for _, t in ipairs(list) do
        if t then M.retired[#M.retired + 1] = { tex = t, at = now }; end
    end
end

-- A picture's bytes made into a texture as memory allows: at half size while tight when it is big (a power of
-- two each way, so its UVs stay the same). Returns the texture, or nil and why.
local function make(data, key)
    local w, h = M.dims(data, #data);
    local full = M.estimate(data, #data);
    M.label, M.again = key, M.had[key] == true;
    local t, why;
    if w and h and full >= M.HALF_FROM and mw.level() ~= 'ok' and w >= 2 and h >= 2 and p2(w) == w and p2(h) == h then
        t, why = M.fromMemory(data, #data, 0, M.FILTER_SMOOTH, w / 2, h / 2);
        if t then t.half = true; end
    else
        t, why = M.fromMemory(data, #data);
    end
    M.label, M.again = nil, nil;
    return t, why;
end

-- Refused for memory: false for now, asked for again later (memwatch.later: LOW_RETRY seconds, longer each time
-- it is refused again, sooner once the game has more free); not kept as failed.
local function waiting(key)
    return mw.waiting(M.wait[key], M.clock());
end

local function hold(key, t, why)
    if not t and M.refused(why) then
        local w = mw.later(M.wait[key], M.clock(), tostring(why):match('^memory: (%a+)'));
        if w.n <= 1 and w.at > M.clock() + 1 then w.at = M.clock() + M.LOW_RETRY; end
        M.wait[key] = w;
        return false;
    end
    M.wait[key] = nil;
    if t then t.used = mw.frameAt; end
    return t or false;
end

---A PNG file as a texture (false when it can't be loaded, tried once; refused for memory, tried again later).
local keyIn = {};   -- format -> { path -> path|format } (made once, not each time a picture is asked for)
function M.file(path, format)
    prune();
    local key = path;
    if format then
        local k = keyIn[format];
        if not k then k = {}; keyIn[format] = k; end
        key = k[path];
        if not key then key = path .. '|' .. tostring(format); k[path] = key; end
    end
    local t = M.files[key];
    if t ~= nil then
        if t then t.used = mw.frameAt; end
        return t;
    end
    if waiting(key) or not ready() then return false; end
    local why;
    t = false;
    local f = io.open(path, 'rb');
    if f then
        local data = f:read('*a');
        f:close();
        if data and #data > 0 then
            M.format = format;
            local okM, made, w = pcall(make, data, key);
            M.format = nil;   -- (never left set for the next picture)
            if okM then t, why = made, w; else why = tostring(made); end
        end
    end
    t = hold(key, t, why);
    if not t and M.refused(why) then return false; end
    if t then t.path = path; end
    M.files[key] = t;
    return t;
end

---Lets go of big textures not drawn for M.IDLE[why] seconds (memwatch's shedder); made again when asked for.
---Held a few seconds more (M.retire): a draw list may still use them. Returns how many went.
function M.shed(why)
    local idle = M.IDLE[why] or M.IDLE.tight;
    local now = mw.frameAt or 0;
    local old = {};
    for path, t in pairs(M.files) do
        if t and (((t.kb or 0) >= mw.BIG and now - (t.used or now) >= idle) or (t.tiles and why ~= 'zone')) then
            old[#old + 1] = t;
            M.files[path] = nil;
            M.had[path] = true;
        end
    end
    if #old > 0 then
        M.retire(old);
        M.sys.log('Pictures: %d not drawn lately let go (%s).', #old, tostring(why));
    end
    return #old;
end

---KB the pictures hold now (/xihq mem).
function M.held()
    local kb = 0;
    for _, t in pairs(M.files) do if t then kb = kb + (t.kb or 0); end end
    for _, t in pairs(M.items) do if t then kb = kb + (t.kb or 0); end end
    return kb;
end

mw.shedders.pictures = function (why) return M.shed(why); end
mw.holders.pictures = function () return M.held(); end

---Makes a texture's pixels white, keeping their alpha (Direct3D 8: a managed A8R8G8B8 texture, locked).
M.whitenTexture = function (image)
    local okD, res, desc = pcall(function () return image:GetLevelDesc(0); end);
    if not okD or res ~= 0 or not desc then return false; end
    local okL, lr, lock = pcall(function () return image:LockRect(0, nil, 0); end);
    if not okL or lr ~= 0 or not lock then return false; end
    local w, h, pitch = desc.Width, desc.Height, lock.Pitch;
    local bits = ffi.cast('uint8_t*', lock.pBits);
    for y = 0, h - 1 do
        local row = bits + y * pitch;
        for x = 0, w - 1 do
            local p = row + x * 4;   -- B, G, R, A
            p[0], p[1], p[2] = 255, 255, 255;
        end
    end
    image:UnlockRect(0);
    return true;
end

---A white copy of a texture from M.file, its alpha kept: dark art (XIV's black silhouettes) drawn in any
---colour. False when it can't be made. Read anew with the file after M.forget.
function M.white(tex)
    if not tex or not tex.path then return false; end
    local key = tex.path .. '|white';
    local t = M.files[key];
    if t ~= nil then
        if t then t.used = mw.frameAt; end
        return t;
    end
    if waiting(key) or not ready() then return false; end
    t = false;
    local why;
    local f = io.open(tex.path, 'rb');
    if f then
        local data = f:read('*a');
        f:close();
        local w;
        if data and #data > 0 then
            M.label, M.again = key, M.had[key] == true;
            w, why = M.fromMemory(data, #data);
            M.label, M.again = nil, nil;
        end
        if w and M.whitenTexture(w.image) then t = w; end
    end
    t = hold(key, t, why);
    if not t and M.refused(why) then return false; end
    M.files[key] = t;
    return t;
end

-- ---------------------------------------------------------------- repeating pieces, made once
-- A piece FFXIV repeats (a window's grain, its edges) is drawn tile by tile: a big window took about 500 draws
-- a frame, about 0.6 ms. M.tiled makes a texture of the piece repeated TILE_TO texels across and/or down, once,
-- so the same box takes a few draws: the same pixels at the same places. Only a saving of time, never needed:
-- made only while the game has plenty of memory (memwatch.level 'ok'), let go when it is tight or low (M.shed),
-- so it never takes room icons and other pictures need; the piece is drawn tile by tile meanwhile.

M.TILE_TO = 256;   -- texels: a repeating piece made out to this, across and/or down
M.sys.newTexture = function (w, h)   -- a blank managed A8R8G8B8 texture: { image, ptr } or nil
    local dev = findDevice();
    if not okD3d or dev == nil then return nil; end
    local raw = ffi.new('IDirect3DTexture8*[1]');
    local hr = ffi.C.D3DXCreateTexture(ffi.cast('IDirect3DDevice8*', dev), w, h, 1, 0, 21, 1, raw);
    if hr ~= 0 or raw[0] == nil then return nil; end
    local image = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', raw[0]));
    local res, desc = image:GetLevelDesc(0);
    if res ~= 0 or desc.Width ~= w or desc.Height ~= h or desc.Format ~= 21 then return nil; end
    return { image = image, ptr = tonumber(ffi.cast('uint32_t', image)) };
end
M.sys.lock = function (tex, read)   -- an A8R8G8B8 texture's pixels: bits, pitch, width, height (nil: not one)
    local image = tex and tex.image;
    if not image then return nil; end
    local res, desc = image:GetLevelDesc(0);
    if res ~= 0 or not desc or desc.Format ~= 21 then return nil; end
    local hr, lock = image:LockRect(0, nil, read and 0x10 or 0);
    if hr ~= 0 or lock == nil then return nil; end
    return ffi.cast('uint8_t*', lock.pBits), lock.Pitch, desc.Width, desc.Height;
end
M.sys.unlock = function (tex) tex.image:UnlockRect(0); end

local function pow2(v) return v >= 1 and p2(v) == v; end

-- the piece u0..v1 of src repeated nx across, ny down, into a new texture: it, or nil and why
local function bakeTiles(src, u0, v0, u1, v1, rx, ry, key)
    local bits, pitch, W, H = M.sys.lock(src, true);
    if not bits then return nil, 'not readable'; end
    local px0, py0 = math.floor(u0 * W + 0.5), math.floor(v0 * H + 0.5);
    local pw, ph = math.floor(u1 * W + 0.5) - px0, math.floor(v1 * H + 0.5) - py0;
    local nx = (rx and pow2(pw) and pw < M.TILE_TO) and M.TILE_TO / pw or 1;
    local ny = (ry and pow2(ph) and ph < M.TILE_TO) and M.TILE_TO / ph or 1;
    if nx * ny <= 1 or px0 < 0 or py0 < 0 or px0 + pw > W or py0 + ph > H or not pow2(pw) or not pow2(ph) then
        M.sys.unlock(src);
        return nil, 'no gain';
    end
    local tw, th = pw * nx, ph * ny;
    local kb = tw * th * 4 / 1024;
    local roomOk, why = mw.room(kb, key);
    if not roomOk then M.sys.unlock(src); return nil, 'memory: ' .. tostring(why); end
    local t = M.sys.newTexture(tw, th);
    local dst, dpitch;
    if t then dst, dpitch = M.sys.lock(t, false); end
    if not dst then M.sys.unlock(src); return nil, 'not made'; end
    local row = pw * 4;
    for y = 0, th - 1 do
        local from = bits + (py0 + y % ph) * pitch + px0 * 4;
        local to = dst + y * dpitch;
        for i = 0, nx - 1 do ffi.copy(to + i * row, from, row); end
    end
    M.sys.unlock(t);
    M.sys.unlock(src);
    t.kb, t.nx, t.ny, t.tiles = kb, nx, ny, true;
    return t;
end

local tileKeys = setmetatable({}, { __mode = 'k' });   -- src texture -> { { u0, v0, u1, v1, rx, ry, key }, ... }
M.tilesMade = 0;   -- (tests)

---A texture of src's piece u0..v1 repeated (rx: across, ry: down), made once and kept with src's pictures
---(forgotten with them); then how many times across and down. False when it can't be (draw the piece itself).
function M.tiled(src, u0, v0, u1, v1, rx, ry)
    if not src or not src.path or mw.level() ~= 'ok' then return false; end
    local list = tileKeys[src];
    if not list then list = {}; tileKeys[src] = list; end
    local e;
    for i = 1, #list do
        local c = list[i];
        if c[1] == u0 and c[2] == v0 and c[3] == u1 and c[4] == v1 and c[5] == rx and c[6] == ry then e = c; break; end
    end
    if not e then
        e = { u0, v0, u1, v1, rx, ry, ('%s|tiles|%.6f,%.6f,%.6f,%.6f|%s%s'):format(src.path, u0, v0, u1, v1,
            rx and 'x' or '', ry and 'y' or '') };
        list[#list + 1] = e;
    end
    local key = e[7];
    local t = M.files[key];
    if t == nil then
        if waiting(key) or not ready() then return false; end
        local ok, made, why = pcall(bakeTiles, src, u0, v0, u1, v1, rx, ry, key);
        if not ok then why, made = made, nil; end
        t = hold(key, made or false, why);
        if not t and M.refused(why) then return false; end
        M.files[key] = t;
        if t then M.tilesMade = M.tilesMade + 1; end
    elseif t then
        t.used = mw.frameAt;
    end
    if not t then return false; end
    return t, t.nx, t.ny;
end

---Lets go of the textures loaded from under a folder, so the next M.file reads them anew (after an import
---rewrote them). They are held a few seconds more (M.retire): a draw list made this frame may still use them.
function M.forget(prefix)
    local old = {};
    for path, t in pairs(M.files) do
        if path:sub(1, #prefix) == prefix then
            if t then old[#old + 1] = t; end
            M.files[path] = nil;
        end
    end
    M.retire(old);
    prune();
end

---An item's own icon from the game's files (false when it has none).
function M.item(id)
    if not id or id == 0 or id == 65535 then return false; end
    local t = M.items[id];
    if t ~= nil then return t; end
    if waiting(id) or not ready() then return false; end
    t = false;
    local why;
    local item = AshitaCore:GetResourceManager():GetItemById(id);
    if item and item.Bitmap and item.ImageSize and item.ImageSize > 0 then
        -- item icons are 32x32 bitmaps whose black is see-through
        t, why = M.fromMemory(item.Bitmap, item.ImageSize, 0xFF000000, 3);
    end
    t = hold(id, t, why);
    if not t and M.refused(why) then return false; end
    M.items[id] = t;
    return t;
end

return M;
