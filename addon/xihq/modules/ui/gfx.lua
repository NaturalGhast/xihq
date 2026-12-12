--[[
* XIHQ - pictures for ImGui: PNG files and the game's own item icons, made into Direct3D textures once and
* kept. (The same Direct3D call hcicons and craftzilla use.)
--]]

local ffi = require('ffi');
local okD3d, d3d8 = pcall(require, 'd3d8');

local M = { files = {}, items = {}, told = false };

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

local D3DX_FILTER_NONE = 1;
M.FILTER_SMOOTH = 4;   -- D3DX_FILTER_TRIANGLE: the picture scaled to fill the texture, smoothly

---A texture from image bytes. Sizes must already be powers of two for an exact copy (the importer pads them).
---dim: the texture's width and height (the picture scaled to it; give a filter), else the picture's own.
---dimH: its height, when not dim.
local function fromMemory(data, size, colorKey, filter, dim, dimH)
    if not okD3d then tell("no d3d8 library"); return nil; end
    if data == nil or size == nil or size <= 0 then return nil; end
    local dev = findDevice();
    if dev == nil then tell('no Direct3D device from Ashita'); return nil; end
    local raw = ffi.new('IDirect3DTexture8*[1]');
    local ok, result = pcall(ffi.C.D3DXCreateTextureFromFileInMemoryEx, ffi.cast('IDirect3DDevice8*', dev), data, size,
        dim or 0xFFFFFFFF, dimH or dim or 0xFFFFFFFF, 1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED,
        filter or D3DX_FILTER_NONE, filter or D3DX_FILTER_NONE, colorKey or 0, nil, nil, raw);
    if not ok then tell(tostring(result)); return nil, tostring(result); end
    if result ~= 0 or raw[0] == nil then
        local why = 'D3DX ' .. bit.tohex(tonumber(result) or 0);
        tell(why);
        return nil, why;
    end
    local image = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', raw[0]));
    return { image = image, ptr = tonumber(ffi.cast('uint32_t', image)) };
end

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

---A PNG file as a texture (false when it can't be loaded; tried once).
function M.file(path)
    prune();
    local t = M.files[path];
    if t ~= nil then return t; end
    if not ready() then return false; end
    t = false;
    local f = io.open(path, 'rb');
    if f then
        local data = f:read('*a');
        f:close();
        if data and #data > 0 then t = M.fromMemory(data, #data) or false; end
    end
    if t then t.path = path; end
    M.files[path] = t;
    return t;
end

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
    if t ~= nil then return t; end
    if not ready() then return false; end
    t = false;
    local f = io.open(tex.path, 'rb');
    if f then
        local data = f:read('*a');
        f:close();
        local w = data and #data > 0 and M.fromMemory(data, #data) or nil;
        if w and M.whitenTexture(w.image) then t = w; end
    end
    M.files[key] = t;
    return t;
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
    if not ready() then return false; end
    t = false;
    local item = AshitaCore:GetResourceManager():GetItemById(id);
    if item and item.Bitmap and item.ImageSize and item.ImageSize > 0 then
        -- item icons are 32x32 bitmaps whose black is see-through
        t = M.fromMemory(item.Bitmap, item.ImageSize, 0xFF000000, 3) or false;
    end
    M.items[id] = t;
    return t;
end

return M;
