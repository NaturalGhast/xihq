--[[
* XIHQ - hands the game the camera XIHQ wants inside the game's own camera step, just before its wall test, so the
* camera drawn is always the one the game checked against walls (/xihq camgame).
*
* Worked out from FFXiMain.dll's code (2026-12-14). Each frame the game's camera routine turns its camera by its stick
* and keys, keeps it between its nearest and farthest, then casts a line from its look-at to the camera; on a hit it
* puts the camera 0.5 yalm short of what it met. XIHQ writing the camera from outside that routine (at begin) drew its
* own pose, unchecked, and met the game's answer only a frame later: every wall had to be inferred from it, and every
* rule for that clipped, nudged or crept in somewhere. Here XIHQ's pose goes in where the game's own input would have
* put the camera, the game's line test runs on it, and its answer is what is drawn. XIHQ guesses at nothing.
*
* XIHQ puts a call over the routine's "lea eax, [esp+0x5c] / lea ecx, [esp+0xe8]" (the look-at copied for the line
* test) to a few bytes of its own: when on, the camera and the look-at XIHQ wants are copied into the camera and into
* the routine's look-at, and the routine's "the camera was moved by input" count set as its own stick sets it (so it
* doesn't settle the height back, and its line test moves the camera); then the two instructions, as they were.
* Off, the routine runs as it always did.
* Locked on, the routine takes another path (2026-12-18): it puts the camera where its lock wants it, then casts its own
* line, from the character 1 yalm up to the camera, and moves the camera in on a hit (then keeps it off the ground and
* the ceiling). Without a hook there XIHQ wrote the camera as before (camnative), reading the lock's own pose as walls:
* in game it stepped in again and again through a fight, and every lock on or off jumped it 7 to 10 yalms between the
* two (players: "the camera jumps around in battle"). So a second, smaller stub goes over that path's "lea eax,
* [esp+0x28] / lea ecx, [esp+0x38] / lea edi, [ebx+0x44]" (ebx the camera), just before its line: the same camera and
* look-at in (from the first stub's block: one switch, one count), and the game's line answers there too. That path
* only ever sets the camera, never the look-at. Optional: not found, lock-on is written as before.
* Found by their bytes, checked before they are changed, and put back when XIHQ unloads.
--]]

local debug = require('lib.debug');
local safemode = require('lib.safemode');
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

-- "lea eax, [esp+0x5c] / lea ecx, [esp+0xe8] / push eax / push ecx / call (copy) / fld [the auto-camera time]":
-- the look-at copied just before the line test. Found by what follows it (at = where it starts against that), so an
-- earlier load's hook is found too.
M.SITE = { sig = '5051E8????????D905????????D81D????????83C408DFE0F6C4417A208B0D', at = -11,
           orig = '\x8D\x44\x24\x5C\x8D\x8C\x24\xE8\x00\x00\x00' };
-- "xor ebx, ebx / cmp [the input count], ebx / jne / fld": the count of frames since input moved the camera, read
-- after its distance limits (it settles the height back when 0).
M.COUNT = { sig = '33DB391D????????7552D905', off = 4 };
-- The lock path's "lea eax, [esp+0x28] / lea ecx, [esp+0x38] / lea edi, [ebx+0x44] / push eax / push edi / push ecx /
-- mov ecx, [the collision] / call (its line) / test al, al / je": found by what follows it, as SITE.
M.LOCK = { sig = '5057518B0D????????E8????????84C00F84', at = -11,
           orig = '\x8D\x44\x24\x28\x8D\x4C\x24\x38\x8D\x7B\x44', mark = 'XICL' };
M.MARK = 'XICP';
M.FEATURE = 'Camera through the game\'s wall test';
-- Layout: +0 mark, +4 on (u32: 0 off; 1 the camera and look-at put in as they are; 2 the camera put at the routine's
-- own look-at plus +12, which is then the way from the look-at to the camera, and the look-at left to the game), +8
-- runs (u32, counts every time the routine gets here), +12 the camera (3 floats, the game's own axes: x, height down,
-- y), +24 the look-at, +36 the camera as the routine had it (its own keys and stick turned it), +48 the code.
M.CODE_AT = 48;

-- Seams for tests.
M.find = function (sig) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0); end
M.alloc = function (n) return ffi.C.VirtualAlloc(nil, n, 0x3000, 0x40); end   -- commit+reserve, RWX
M.free = function (p) ffi.C.VirtualFree(p, 0, 0x8000); end
M.read = function (at, n) return ffi.string(ffi.cast('const char*', at), n); end
M.read32 = function (at) return ashita.memory.read_uint32(at); end
M.write32 = function (at, v) ashita.memory.write_uint32(at, v); end
M.writeFloat = function (at, v) ashita.memory.write_float(at, v); end
M.readFloat = function (at) return ashita.memory.read_float(at); end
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
M.ptr = function (a) return ffi.cast('void*', a); end
M.patchesAllowed = function () return safemode.patchesAllowed(); end
M.mismatch = function (feature, why) safemode.mismatch(feature, why); end

local function le(v) return string.char(bit.band(v, 0xFF), bit.band(bit.rshift(v, 8), 0xFF),
    bit.band(bit.rshift(v, 16), 0xFF), bit.band(bit.rshift(v, 24), 0xFF)); end
local function rel(from, to) return le(bit.tobit(to - from)); end
local function u32(s, i) local a, b, c, d = s:byte(i, i + 3); return a + b * 0x100 + c * 0x10000 + d * 0x1000000; end

---The stub's bytes, for a stub at base, the input count at count. (In the stub esp is 4 lower than at the site: the
---routine's [esp+0x5c] is [esp+0x60] there.)
function M.stub(base, count)
    local function mov(from, to) return '\xA1' .. le(base + from) .. to; end   -- mov eax, [base+from] / mov <to>, eax
    local function keep(off, to) return '\x8B\x47' .. string.char(off) .. '\xA3' .. le(base + to); end   -- mov eax, [edi+off] / mov [base+to], eax
    -- fld dword [esp+at] / fadd dword [base+from] / fstp dword [edi+to]: the routine's look-at plus the way out
    local function add(at, from, to) return '\xD9\x44\x24' .. string.char(at) .. '\xD8\x05' .. le(base + from) .. '\xD9\x5F' .. string.char(to); end
    local put = table.concat({
        mov(12, '\x89\x47\x44'), mov(16, '\x89\x47\x48'), mov(20, '\x89\x47\x4C'),                 -- the camera
        mov(24, '\x89\x44\x24\x60\x89\x47\x50'), mov(28, '\x89\x44\x24\x64\x89\x47\x54'),
        mov(32, '\x89\x44\x24\x68\x89\x47\x58'),                                                   -- the look-at
    });
    local out = add(0x60, 12, 0x44) .. add(0x64, 16, 0x48) .. add(0x68, 20, 0x4C);
    put = put .. '\xEB' .. string.char(#out);                                                     -- jmp past out
    local place = table.concat({
        keep(0x44, 36), keep(0x48, 40), keep(0x4C, 44),                                            -- the routine's
        '\x83\x3D' .. le(base + 4) .. '\x02', '\x74' .. string.char(#put),                          -- on 2: out
        put, out,
        '\xC7\x05' .. le(count) .. '\x0A\x00\x00\x00',                                             -- input count 10
    });
    local code = table.concat({
        '\xFF\x05' .. le(base + 8),                          -- inc dword [runs]
        '\x83\x3D' .. le(base + 4) .. '\x00',                -- cmp dword [on], 0
        '\x0F\x84' .. le(#place),                            -- je past the placing
        place,
        '\x8D\x44\x24\x60', '\x8D\x8C\x24\xEC\x00\x00\x00',  -- lea eax, [esp+0x60] / lea ecx, [esp+0xec] (as found)
        '\xC3',
    });
    return M.MARK .. '\0\0\0\0' .. '\0\0\0\0' .. string.rep('\0', M.CODE_AT - 12) .. code;
end

---The lock path's stub, for the stub's code at at, the first stub's block at base: it counts as the first does, and
---puts the same camera in (ebx is the camera there; in the stub esp is 4 lower than at the site).
function M.lockStub(at, base)
    local function mov(from, off) return '\xA1' .. le(base + from) .. '\x89\x43' .. string.char(off); end   -- mov eax, [base+from] / mov [ebx+off], eax
    local function keep(off, to) return '\x8B\x43' .. string.char(off) .. '\xA3' .. le(base + to); end      -- mov eax, [ebx+off] / mov [base+to], eax
    -- fld dword [ebx+0x50+i] / fadd dword [base+from] / fstp dword [ebx+to]: its look-at plus the way out
    local function add(i, from, to) return '\xD9\x43' .. string.char(0x50 + i) .. '\xD8\x05' .. le(base + from) .. '\xD9\x5B' .. string.char(to); end
    local put = mov(12, 0x44) .. mov(16, 0x48) .. mov(20, 0x4C) .. mov(24, 0x50) .. mov(28, 0x54) .. mov(32, 0x58);
    local out = add(0, 12, 0x44) .. add(4, 16, 0x48) .. add(8, 20, 0x4C);
    put = put .. '\xEB' .. string.char(#out);
    local place = table.concat({
        keep(0x44, 36), keep(0x48, 40), keep(0x4C, 44),
        '\x83\x3D' .. le(base + 4) .. '\x02', '\x74' .. string.char(#put),
        put, out,
    });
    local code = table.concat({
        '\xFF\x05' .. le(base + 8),                          -- inc dword [runs] (the first stub's)
        '\x83\x3D' .. le(base + 4) .. '\x00',                -- cmp dword [on], 0
        '\x0F\x84' .. le(#place),
        place,
        '\x8D\x44\x24\x2C', '\x8D\x4C\x24\x3C', '\x8D\x7B\x44',  -- lea eax, [esp+0x2c] / lea ecx, [esp+0x3c] / lea edi, [ebx+0x44]
        '\xC3',
    });
    return M.LOCK.mark .. le(base) .. string.rep('\0', M.CODE_AT - 8) .. code;
end

-- The site in front of a hook: the stub's code it calls, when that is ours (marked), else nil and why.
local function ours(f, orig, mark)
    local now = M.read(f, #orig);
    if now == orig then return nil, 'as found'; end
    local to = f + 5 + bit.tobit(u32(now, 2));
    local okM, m = pcall(M.read, to - M.CODE_AT, 4);
    if now:byte(1) ~= 0xE8 or now:sub(6) ~= string.rep('\x90', #orig - 5) or not okM or m ~= mark then return nil, 'changed'; end
    return to - M.CODE_AT;
end

---The lock path's hook, after the first: optional (not found, lock-on is written as before).
local function setupLock(base)
    local okL, l = pcall(M.find, M.LOCK.sig);
    if not okL or not l or l == 0 then debug.log('camgame: the lock path NOT found: locked on, written as before'); return; end
    l = l + M.LOCK.at;
    local at, why = ours(l, M.LOCK.orig, M.LOCK.mark);
    if at then
        M.writeCode(at, M.lockStub(at, base));
        M.hook.lock = { site = l, mem = M.ptr(at), base = at };
        debug.log('camgame: lock path taken over (%08X)', at);
        return;
    end
    if why ~= 'as found' then debug.log('camgame: the lock path is not as expected: locked on, written as before'); return; end
    local mem = M.alloc(256);
    if mem == nil then return; end
    at = M.addr(mem);
    M.writeCode(at, M.lockStub(at, base));
    if not M.writeCode(l, '\xE8' .. rel(l + 5, at + M.CODE_AT) .. string.rep('\x90', #M.LOCK.orig - 5)) then M.free(mem); return; end
    M.hook.lock = { site = l, mem = mem, base = at };
    debug.log('camgame: lock path hooked at %08X (stub %08X)', l, at);
end

---Finds the site and hooks it, once. False when it can't (then XIHQ writes the camera as before).
function M.setup()
    if M.ready ~= nil then return M.ready; end
    M.ready = false;
    if not okFfi then return false; end
    if not M.patchesAllowed() then debug.log('camgame: patches off'); return false; end
    local ok, err = pcall(function ()
        local okF, f = pcall(M.find, M.SITE.sig);
        local okC, c = pcall(M.find, M.COUNT.sig);
        if not okF or not f or f == 0 or not okC or not c or c == 0 then
            debug.log('camgame: the camera routine NOT found (%s)', (okF and f and f ~= 0) and 'count' or 'site');
            pcall(M.mismatch, M.FEATURE, 'this game build differs');
            return;
        end
        f = f + M.SITE.at;
        local count = M.read32(c + M.COUNT.off);
        -- an earlier load's hook (left by an unload off the drawing thread): a call to a stub of ours, then nops
        local now = M.read(f, #M.SITE.orig);
        if now ~= M.SITE.orig then
            local to = f + 5 + bit.tobit(u32(now, 2));
            local okM, mark = pcall(M.read, to - M.CODE_AT, 4);
            if now:byte(1) ~= 0xE8 or now:sub(6) ~= string.rep('\x90', #M.SITE.orig - 5) or not okM or mark ~= M.MARK then
                debug.log('camgame: the site is not as expected');
                pcall(M.mismatch, M.FEATURE, 'this game build differs, or another tool changed it');
                return;
            end
            local base = to - M.CODE_AT;
            M.writeCode(base, M.stub(base, count));   -- (rewritten off: the routine runs as it did meanwhile)
            M.hook = { site = f, mem = M.ptr(base), base = base };
            debug.log('camgame: taken over (%08X)', base);
            pcall(safemode.patched, 'camgame: taken over');
            setupLock(base);
            return;
        end
        local mem = M.alloc(256);
        if mem == nil then debug.log('camgame: no memory for the stub'); return; end
        local base = M.addr(mem);
        M.writeCode(base, M.stub(base, count));
        if not M.writeCode(f, '\xE8' .. rel(f + 5, base + M.CODE_AT) .. string.rep('\x90', #M.SITE.orig - 5)) then
            M.free(mem);
            debug.log('camgame: could not change the site');
            return;
        end
        M.hook = { site = f, mem = mem, base = base };
        debug.log('camgame: hooked at %08X (stub %08X, input count %08X)', f, base, count);
        pcall(safemode.patched, 'camgame: hooked');
        setupLock(base);
    end);
    if not ok then debug.log('camgame: %s', tostring(err)); end
    M.ready = M.hook ~= nil;
    return M.ready;
end

---How many times the routine has reached the line test (nil: not hooked).
function M.runs()
    if not M.hook then return nil; end
    return M.read32(M.hook.base + 8);
end

---The camera and look-at (XIHQ's axes: z up) the routine is to take from now on; nil to leave it to the game.
---fromGame: the look-at stays the game's own (it eases toward the head inside the routine, after XIHQ read it): the
---camera goes where cam is from focal, from the routine's look-at.
function M.set(cam, focal, fromGame)
    if not M.hook then return false; end
    local b = M.hook.base;
    if not cam then
        if M.on then M.write32(b + 4, 0); M.on = nil; end
        return true;
    end
    local mode = fromGame and 2 or 1;
    if fromGame then
        M.writeFloat(b + 12, cam.x - focal.x); M.writeFloat(b + 16, focal.z - cam.z); M.writeFloat(b + 20, cam.y - focal.y);
    else
        M.writeFloat(b + 12, cam.x); M.writeFloat(b + 16, -cam.z); M.writeFloat(b + 20, cam.y);
    end
    M.writeFloat(b + 24, focal.x); M.writeFloat(b + 28, -focal.z); M.writeFloat(b + 32, focal.y);
    if M.on ~= mode then M.write32(b + 4, mode); M.on = mode; end
    return true;
end

---The camera as the routine had it before XIHQ's went in this frame (XIHQ's axes), nil when none.
function M.before()
    if not M.hook or not M.on then return nil; end
    local rf = M.readFloat;
    local b = M.hook.base;
    return { x = rf(b + 36), z = -rf(b + 40), y = rf(b + 44) };
end

---Puts the game's code back. full: on the drawing thread (lib/drawthread). Off it the stub is only switched off (the
---routine then runs as it always did) and stays: eleven bytes rewritten there could be run half-written, and a freed
---stub could be inside a call (review H1). The next load takes it over (its mark).
function M.restore(full)
    local h = M.hook;
    if h then
        M.write32(h.base + 4, 0);
        local l = h.lock;   -- (its own block reads the first's: the first freed last)
        if full and l and M.writeCode(l.site, M.LOCK.orig) then M.free(l.mem); end
        if full and M.writeCode(h.site, M.SITE.orig) then M.free(h.mem); end
    end
    M.hook, M.on, M.ready = nil, nil, nil;
end

return M;
