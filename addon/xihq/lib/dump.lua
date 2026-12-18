--[[
* XIHQ - /xihq dumpgame: writes FFXiMain.dll as it is in memory (unpacked) to Ashita\logs\FFXiMain.mem,
* laid out as in memory (offset = address - module base; pages that can't be read are zeros). For working
* out where the game draws its windows. The file stays on this PC; nothing of it is part of XIHQ.
--]]

local M = {};

local ffi = require('ffi');
pcall(ffi.cdef, [[
    void* GetModuleHandleA(const char* name);
    typedef struct { void* BaseAddress; void* AllocationBase; uint32_t AllocationProtect; size_t RegionSize;
        uint32_t State; uint32_t Protect; uint32_t Type; } xihq_dump_MBI;
    size_t __stdcall xihq_dump_VirtualQuery(const void* addr, xihq_dump_MBI* info, size_t len) __asm__("VirtualQuery");
]]);

---Writes the dump. Returns the path and size, or nil and why.
function M.run()
    local h = ffi.C.GetModuleHandleA('FFXiMain.dll');
    if h == nil then return nil, 'FFXiMain.dll not loaded'; end
    local base = tonumber(ffi.cast('uint32_t', h));
    local pe = base + ffi.cast('int32_t*', base + 0x3C)[0];
    local size = ffi.cast('uint32_t*', pe + 0x50)[0];   -- SizeOfImage
    local path = AshitaCore:GetInstallPath() .. 'logs\\FFXiMain.mem';
    -- written beside it first: a dump that fails leaves the last one as it was
    local part = path .. '.part';
    local f = io.open(part, 'wb');
    if not f then return nil, 'cannot write ' .. part; end
    local okW, why = pcall(function ()
        local at, stop = base, base + size;
        local mbi = ffi.new('xihq_dump_MBI');
        while at < stop do
            local n = 0x1000;
            local readable = false;
            if ffi.C.xihq_dump_VirtualQuery(ffi.cast('const void*', at), mbi, ffi.sizeof(mbi)) ~= 0 then
                local rbase = tonumber(ffi.cast('uint32_t', mbi.BaseAddress));
                n = math.min(rbase + tonumber(mbi.RegionSize), stop) - at;
                local pr = mbi.Protect;
                readable = mbi.State == 0x1000 and bit.band(pr, 0x101) == 0 and bit.band(pr, 0xEE) ~= 0;
            end
            if n <= 0 then n = 0x1000; end
            if readable then
                f:write(ffi.string(ffi.cast('const char*', at), n));
            else
                f:write(string.rep('\0', n));
            end
            at = at + n;
        end
    end);
    f:close();
    if not okW then os.remove(part); return nil, tostring(why); end
    os.remove(path);
    local okR, err = os.rename(part, path);
    if not okR then return nil, tostring(err); end
    return path, size, base;
end

return M;
