--[[
* XIHQ - pictures for ImGui: PNG files and the game's own item icons, made into Direct3D textures once and
* kept. (The same Direct3D call hcicons and craftzilla use.)
--]]

local ffi = require('ffi');
local okD3d, d3d8 = pcall(require, 'd3d8');

local M = { files = {}, items = {} };

local device;
local function getDevice()
    if device == nil and okD3d and d3d8 and type(d3d8.get_device) == 'function' then
        local ok, dev = pcall(d3d8.get_device);
        if ok then device = dev; end
    end
    return device;
end

local D3DX_FILTER_NONE = 1;
M.FILTER_SMOOTH = 4;   -- D3DX_FILTER_TRIANGLE: the picture scaled to fill the texture, smoothly

---A texture from image bytes. Sizes must already be powers of two for an exact copy (the importer pads them).
---dim: the texture's width and height (the picture scaled to it; give a filter), else the picture's own.
local function fromMemory(data, size, colorKey, filter, dim)
    if not okD3d then return nil; end
    local dev = getDevice() or AshitaCore:GetDirect3DDevice();
    if dev == nil or data == nil or size == nil or size <= 0 then return nil; end
    local raw = ffi.new('IDirect3DTexture8*[1]');
    local ok, result = pcall(ffi.C.D3DXCreateTextureFromFileInMemoryEx, ffi.cast('IDirect3DDevice8*', dev), data, size,
        dim or 0xFFFFFFFF, dim or 0xFFFFFFFF, 1, 0, ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED,
        filter or D3DX_FILTER_NONE, filter or D3DX_FILTER_NONE, colorKey or 0, nil, nil, raw);
    if not ok then return nil, tostring(result); end
    if result ~= 0 or raw[0] == nil then return nil, 'D3DX ' .. bit.tohex(tonumber(result) or 0); end
    local image = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', raw[0]));
    return { image = image, ptr = tonumber(ffi.cast('uint32_t', image)) };
end

M.fromMemory = fromMemory;

---A PNG file as a texture (false when it can't be loaded; tried once).
function M.file(path)
    local t = M.files[path];
    if t ~= nil then return t; end
    t = false;
    local f = io.open(path, 'rb');
    if f then
        local data = f:read('*a');
        f:close();
        if data and #data > 0 then t = fromMemory(data, #data) or false; end
    end
    M.files[path] = t;
    return t;
end

---Lets go of the textures loaded from under a folder, so the next M.file reads them anew (after an import
---rewrote them). The last ones let go are kept a while longer: a draw list made this frame may still use them.
function M.forget(prefix)
    local old = {};
    for path, t in pairs(M.files) do
        if path:sub(1, #prefix) == prefix then
            if t then old[#old + 1] = t; end
            M.files[path] = nil;
        end
    end
    M.retired = old;
end

---An item's own icon from the game's files (false when it has none).
function M.item(id)
    if not id or id == 0 or id == 65535 then return false; end
    local t = M.items[id];
    if t ~= nil then return t; end
    t = false;
    local item = AshitaCore:GetResourceManager():GetItemById(id);
    if item and item.Bitmap and item.ImageSize and item.ImageSize > 0 then
        -- item icons are 32x32 bitmaps whose black is see-through
        t = fromMemory(item.Bitmap, item.ImageSize, 0xFF000000, 3) or false;
    end
    M.items[id] = t;
    return t;
end

return M;
