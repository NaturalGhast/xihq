--[[
* XIHQ - keeps the game from turning the character toward where it walks, while XIHQ backs it up (the right
* button and S): the character walks back facing the way the camera looks, as when locked on.
*
* Worked out from FFXiMain.dll's code (2026-12-08). The player's movement routine turns the character in two
* places: keyed turning, and facing the way it moves (the desired facing, actor +0xE4..+0xF0, the yaw at +0xE8).
* Each runs only when the actor isn't locked on (vtable +0x330, actor +0xF9) and the game's camera-lock key
* isn't held (vtable +0x340, actor +0xFB); otherwise both are skipped and the facing is left as it is. XIHQ puts
* a call over each +0x340 check to a few bytes of its own: the game's check, or'd with XIHQ's flag. With the
* flag set the game skips both, as when locked on, and XIHQ writes the facing itself. Nothing else changes: the
* game's +0xFB and its camera-lock state are left alone.
* Found by their bytes, checked before they are changed, and put back when XIHQ unloads.
--]]

local debug = require('lib.debug');
local okFfi, ffi = pcall(require, 'ffi');
if okFfi then
    pcall(ffi.cdef, [[
        void* VirtualAlloc(void* addr, size_t size, uint32_t type, uint32_t protect);
        int VirtualFree(void* addr, size_t size, uint32_t type);
        int VirtualProtect(void* addr, size_t size, uint32_t protect, uint32_t* old);
        int FlushInstructionCache(void* process, const void* addr, size_t size);
        void* GetCurrentProcess(void);
    ]]);
end

local M = {};

-- "call [vtable+0x330] / test al, al / je / call [vtable+0x340] / test al, al / jne": the +0x340 call (10 bytes)
-- at +0x12, left out of the signature so an earlier load's hook is found too.
M.SITES = {
    { name = 'turn', sig = '8B068BCEFF903003000084C00F84????????????????????????????84C00F85',
      orig = '\x8B\x16\x8B\xCE\xFF\x92\x40\x03\x00\x00' },   -- mov edx, [esi] / mov ecx, esi / call [edx+0x340]
    { name = 'move', sig = '8B168BCEFF923003000084C00F84????????????????????????????84C00F85',
      orig = '\x8B\x06\x8B\xCE\xFF\x90\x40\x03\x00\x00' },   -- mov eax, [esi] / mov ecx, esi / call [eax+0x340]
};
M.AT = 0x12;
M.MARK = 'XIFF';

-- Seams for tests.
M.find = function (sig) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0); end
M.alloc = function (n) return ffi.C.VirtualAlloc(nil, n, 0x3000, 0x40); end   -- commit+reserve, RWX
M.free = function (p) ffi.C.VirtualFree(p, 0, 0x8000); end
M.read = function (at, n) return ffi.string(ffi.cast('const char*', at), n); end
M.writeCode = function (at, bytes)
    local old = ffi.new('uint32_t[1]');
    local p = ffi.cast('void*', at);
    if ffi.C.VirtualProtect(p, #bytes, 0x40, old) == 0 then return false; end
    ffi.copy(p, bytes, #bytes);
    ffi.C.VirtualProtect(p, #bytes, old[0], old);
    pcall(function () ffi.C.FlushInstructionCache(ffi.C.GetCurrentProcess(), p, #bytes); end);
    return true;
end
M.addr = function (p) return tonumber(ffi.cast('uint32_t', p)); end
M.setFlag = function (base, v) ffi.cast('uint8_t*', base + 4)[0] = v; end

local function le(v) return string.char(bit.band(v, 0xFF), bit.band(bit.rshift(v, 8), 0xFF),
    bit.band(bit.rshift(v, 16), 0xFF), bit.band(bit.rshift(v, 24), 0xFF)); end
local function rel(from, to) return le(bit.tobit(to - from)); end
local function u32(s, i) local a, b, c, d = s:byte(i, i + 3); return a + b * 0x100 + c * 0x10000 + d * 0x1000000; end

---The stub's bytes. Layout (base = its address): +0 'XIFF', +4 the flag (one byte; 0 or 1), +8 the code: for
---each site, its own 10 bytes, "or al, [flag]", ret. Returns the bytes and each site's code address.
function M.stub(base)
    local out, n, at = { M.MARK, '\0\0\0\0' }, 8, {};
    for i, s in ipairs(M.SITES) do
        at[i] = base + n;
        local code = s.orig .. '\x0A\x05' .. le(base + 4) .. '\xC3';   -- (the game's check) / or al, [flag] / ret
        out[#out + 1] = code;
        n = n + #code;
    end
    return table.concat(out), at;
end

---Finds the sites and hooks them, once. False when it can't (then the game turns the character as ever).
function M.setup()
    if M.ready ~= nil then return M.ready; end
    M.ready = false;
    if not okFfi then return false; end
    local ok, err = pcall(function ()
        local sites = {};
        for i, s in ipairs(M.SITES) do
            local okF, f = pcall(M.find, s.sig);
            if not okF or not f or f == 0 then debug.log('facinghold: %s NOT found', s.name); return; end
            local at = f + M.AT;
            local now = M.read(at, 10);
            if now ~= s.orig then
                -- left hooked by an earlier load that didn't unload: a call to a stub of ours, then nops
                local to = at + 5 + bit.tobit(u32(now, 2));
                local okM, mark = pcall(M.read, to - 8 - (i - 1) * 17, 4);
                if now:byte(1) ~= 0xE8 or now:sub(6) ~= '\x90\x90\x90\x90\x90' or not okM or mark ~= M.MARK then
                    debug.log('facinghold: %s not as expected', s.name);
                    return;
                end
            end
            sites[i] = at;
        end
        local mem = M.alloc(64);
        if mem == nil then debug.log('facinghold: no memory for the stub'); return; end
        local base = M.addr(mem);
        local bytes, code = M.stub(base);
        M.writeCode(base, bytes);
        local done = {};
        for i, at in ipairs(sites) do
            if not M.writeCode(at, '\xE8' .. rel(at + 5, code[i]) .. '\x90\x90\x90\x90\x90') then
                for j, a in ipairs(done) do M.writeCode(a, M.SITES[j].orig); end
                M.free(mem);
                debug.log('facinghold: could not change %s', M.SITES[i].name);
                return;
            end
            done[i] = at;
        end
        M.hook = { sites = sites, mem = mem, base = base };
        M.on = false;
        debug.log('facinghold: hooked at %08X, %08X', sites[1], sites[2]);
    end);
    if not ok then debug.log('facinghold: %s', tostring(err)); end
    M.ready = M.hook ~= nil;
    return M.ready;
end

---Holds the character's facing against the game's turning (true) or lets the game turn it (false).
---True when it holds.
function M.set(on)
    on = on and true or false;
    if not on and not M.hook then return false; end   -- nothing to let go: no need to hook
    if not M.setup() then return false; end
    if M.on ~= on then
        M.setFlag(M.hook.base, on and 1 or 0);
        M.on = on;
        debug.log('facinghold: %s', on and 'held' or 'let go');
    end
    return on;
end

---Puts the game's code back as it was.
function M.restore()
    local h = M.hook;
    if h then
        M.setFlag(h.base, 0);
        local back = true;
        for i, at in ipairs(h.sites) do back = M.writeCode(at, M.SITES[i].orig) and back; end
        if back then M.free(h.mem); end   -- (left in place if a site could not be put back)
    end
    M.hook, M.on, M.ready = nil, nil, nil;
end

return M;
