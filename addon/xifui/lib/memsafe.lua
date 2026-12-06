--[[
* xifui - reads only memory Windows says can be read (VirtualQuery), for looking around the game's
* objects without crashing it.
--]]

local M = {};

local okFfi, ffi = pcall(require, 'ffi');
pcall(function ()
    ffi.cdef([[
        typedef struct { void* BaseAddress; void* AllocationBase; uint32_t AllocationProtect; size_t RegionSize;
            uint32_t State; uint32_t Protect; uint32_t Type; } xifui_MBI;
        size_t VirtualQuery(const void* addr, xifui_MBI* info, size_t len);
    ]]);
end);

---True when n bytes at addr can be read.
function M.readable(addr, n)
    if not okFfi or type(addr) ~= 'number' or addr < 0x10000 or addr > 0x7FFE0000 then return false; end
    local ok, res = pcall(function ()
        local mbi = ffi.new('xifui_MBI');
        if ffi.C.VirtualQuery(ffi.cast('const void*', addr), mbi, ffi.sizeof(mbi)) == 0 then return false; end
        if mbi.State ~= 0x1000 then return false; end                      -- committed
        local pr = mbi.Protect;
        if bit.band(pr, 0x101) ~= 0 then return false; end                 -- no access, guard
        if bit.band(pr, 0xEE) == 0 then return false; end                  -- some read right
        local base = tonumber(ffi.cast('uint32_t', mbi.BaseAddress));
        return addr + (n or 1) <= base + tonumber(mbi.RegionSize);
    end);
    return ok and res == true;
end

---A u32 at addr, or 0 when it can't be read.
function M.u32(addr)
    if not M.readable(addr, 4) then return 0; end
    return ashita.memory.read_uint32(addr);
end

---A menu-like object's name (its header's "menu    name"), or nil.
function M.menuName(obj)
    local hdr = M.u32(obj + 4);
    if hdr == 0 or not M.readable(hdr + 0x46, 16) then return nil; end
    local s = ashita.memory.read_string(hdr + 0x46, 16) or '';
    s = s:gsub('%z.*', ''):gsub('%s+$', '');
    return s:match('^menu%s+(.+)');
end

---Visibility bytes (+0x69, +0x6A) of a primitive, as hideparty sets them; nil when not readable.
function M.visBytes(prim)
    if not M.readable(prim + 0x69, 2) then return nil; end
    return ashita.memory.read_uint8(prim + 0x69), ashita.memory.read_uint8(prim + 0x6A);
end

return M;
