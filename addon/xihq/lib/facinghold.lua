--[[
* XIHQ - keeps the game from turning the character toward where it walks, while XIHQ backs it up (the right
* button and S): the character walks back facing the way the camera looks, as when locked on.
*
* Worked out from FFXiMain.dll's code (2026-12-08). Three places turn the character, and each acts as locked on
* when the actor isn't free (vtable +0x330, actor +0xF9: 0 locked on) or the game's camera-lock key is held
* (vtable +0x340, actor +0xFB):
*   - turn, move: the player's movement routine sets the desired facing (actor +0xE4..+0xF0, the yaw at +0xE8)
*     from keyed turning and toward the way it moves. Held or locked on, it leaves it as it is.
*   - draw: the actors' update eases the drawn facing (actor +0x61C.., the yaw at +0x620) toward the way it moves
*     when free, and toward the desired facing when locked on.
* XIHQ puts a call over each check to a few bytes of its own: the game's check, then, for the one actor XIHQ
* names (the player's, while it backs up), the answer locked on would give: +0x340 true, +0x330 false. Every
* other actor, and the player's when none is named, gets the game's own answer. XIHQ writes the facing itself.
* Nothing else changes: the actor's flags and the game's lock state are left alone.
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

-- Each site: the vtable call (10 bytes) at `at` in the signature, left out of it so an earlier load's hook is found
-- too; `answer` the al a named actor gets (1: +0x340, "lock key held"; 0: +0x330, "free").
M.SITES = {
    -- "call [+0x330] / test al, al / je / call [+0x340] / test al, al / jne" (keyed turning)
    { name = 'turn', at = 0x12, answer = 1, orig = '\x8B\x16\x8B\xCE\xFF\x92\x40\x03\x00\x00',
      sig = '8B068BCEFF903003000084C00F84????????????????????????????84C00F85' },
    -- the same, before facing the way it moves
    { name = 'move', at = 0x12, answer = 1, orig = '\x8B\x06\x8B\xCE\xFF\x90\x40\x03\x00\x00',
      sig = '8B168BCEFF923003000084C00F84????????????????????????????84C00F85' },
    -- "call [+0x340] / je / (two motion checks) / call [+0x330] / test al, al / jne" (the drawn facing)
    { name = 'draw', at = 0x34, answer = 0, orig = '\x8B\x16\x8B\xCE\xFF\x92\x30\x03\x00\x00',
      sig = '8B068BCEFF904003000084C074??8BCEE8????????508BCEE8????????84C075??8BCEE8????????508BCEE8????????' ..
            '84C075??????????????????????84C00F85' },
};
M.MARK = 'XIFF';
M.CODE = 21;   -- bytes of stub code per site
-- The actor's vtable +0x330: "mov al, [ecx+0xF9] / ret" (checked, so the pointer named is an actor).
M.FREE_FN = '\x8A\x81\xF9\x00\x00\x00\xC3';

-- Seams for tests.
M.find = function (sig) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0); end
M.alloc = function (n) return ffi.C.VirtualAlloc(nil, n, 0x3000, 0x40); end   -- commit+reserve, RWX
M.free = function (p) ffi.C.VirtualFree(p, 0, 0x8000); end
M.read = function (at, n) return ffi.string(ffi.cast('const char*', at), n); end
M.read32 = function (at) return ashita.memory.read_uint32(at); end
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
M.FEATURE = 'Facing held while backing up';
M.setActor = function (base, v) ffi.cast('uint32_t*', base + 4)[0] = v; end

local function le(v) return string.char(bit.band(v, 0xFF), bit.band(bit.rshift(v, 8), 0xFF),
    bit.band(bit.rshift(v, 16), 0xFF), bit.band(bit.rshift(v, 24), 0xFF)); end
local function rel(from, to) return le(bit.tobit(to - from)); end
local function u32(s, i) local a, b, c, d = s:byte(i, i + 3); return a + b * 0x100 + c * 0x10000 + d * 0x1000000; end

---The stub's bytes. Layout (base = its address): +0 'XIFF', +4 the actor named (0: none), +8 the code: for each
---site, its own 10 bytes, "cmp esi, [actor] / jne +2 / mov al, answer / ret". Returns the bytes and each site's
---code address.
function M.stub(base)
    local out, n, at = { M.MARK, '\0\0\0\0' }, 8, {};
    for i, s in ipairs(M.SITES) do
        at[i] = base + n;
        local answer = s.answer == 1 and '\xB0\x01' or '\x30\xC0';   -- mov al, 1 / xor al, al
        local code = s.orig .. '\x3B\x35' .. le(base + 4) .. '\x75\x02' .. answer .. '\xC3';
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
    if not M.patchesAllowed() then debug.log('facinghold: patches off'); return false; end
    local ok, err = pcall(function ()
        local sites, olds = {}, {};
        for i, s in ipairs(M.SITES) do
            local okF, f = pcall(M.find, s.sig);
            if not okF or not f or f == 0 then
                debug.log('facinghold: %s NOT found', s.name);
                pcall(M.mismatch, M.FEATURE, 'this game build differs (' .. s.name .. ')');
                return;
            end
            local at = f + s.at;
            local now = M.read(at, 10);
            if now ~= s.orig then
                -- left hooked by an earlier load that didn't unload: a call to a stub of ours, then nops
                local to = at + 5 + bit.tobit(u32(now, 2));
                local okM, mark = pcall(M.read, to - 8 - (i - 1) * M.CODE, 4);
                if now:byte(1) ~= 0xE8 or now:sub(6) ~= '\x90\x90\x90\x90\x90' or not okM or mark ~= M.MARK then
                    debug.log('facinghold: %s not as expected', s.name);
                    pcall(M.mismatch, M.FEATURE, 'this game build differs (' .. s.name .. ')');
                    return;
                end
                olds[i] = to - 8 - (i - 1) * M.CODE;
            end
            sites[i] = at;
        end
        -- every site calling one stub left by an earlier load (an unload off the drawing thread leaves it, review
        -- H1): that stub rewritten and its calls kept, no new memory each reload (the game's address space is tight)
        local reuse = olds[1];
        for i = 1, #M.SITES do if olds[i] == nil or olds[i] ~= reuse then reuse = nil; end end
        if reuse then
            local bytes = M.stub(reuse);
            M.writeCode(reuse, bytes);
            M.hook = { sites = sites, mem = M.ptr(reuse), base = reuse };
            M.actor = 0;
            debug.log('facinghold: taken over (%08X)', reuse);
            pcall(safemode.patched, 'facinghold: taken over');
            return;
        end
        local mem = M.alloc(128);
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
        M.actor = 0;
        local where = {};
        for i, at in ipairs(sites) do where[i] = ('%s %08X'):format(M.SITES[i].name, at); end
        debug.log('facinghold: hooked at %s', table.concat(where, ', '));
        pcall(safemode.patched, 'facinghold: hooked');
    end);
    if not ok then debug.log('facinghold: %s', tostring(err)); end
    M.ready = M.hook ~= nil;
    return M.ready;
end

---True when the pointer is a game actor (its vtable's +0x330 is the one read above).
function M.isActor(actor)
    local ok, yes = pcall(function ()
        local vt = M.read32(actor);
        return vt ~= 0 and M.read(M.read32(vt + 0x330), #M.FREE_FN) == M.FREE_FN;
    end);
    return ok and yes == true;
end

---Holds this actor's facing against the game's turning (an actor pointer), or lets the game turn it (nil).
---True when it holds.
function M.set(actor)
    actor = actor or 0;
    if actor == 0 and not M.hook then return false; end   -- nothing to let go: no need to hook
    if actor ~= 0 and actor ~= M.actor and not M.isActor(actor) then
        if M.badActor ~= actor then debug.log('facinghold: %08X is no actor', actor); M.badActor = actor; end
        actor = 0;
    end
    if actor ~= 0 and not M.setup() then return false; end
    if not M.hook then return false; end
    if M.actor ~= actor then
        M.setActor(M.hook.base, actor);
        M.actor = actor;
        debug.log('facinghold: %s', actor ~= 0 and ('held (%08X)'):format(actor) or 'let go');
    end
    return actor ~= 0;
end

---Puts the game's code back as it was. full: on the drawing thread (lib/drawthread). Off it (Ashita's unload
---thread, while every actor's update runs through the 'draw' site) the stub only names no actor, so each site gives
---the game's own answer, and stays: ten bytes rewritten there could be run half-written, or a return land inside
---them, and a freed stub could be inside a call (review H1). The next load takes the sites over (their mark).
function M.restore(full)
    local h = M.hook;
    if h then
        M.setActor(h.base, 0);
        if full then
            local back = true;
            for i, at in ipairs(h.sites) do back = M.writeCode(at, M.SITES[i].orig) and back; end
            if back then M.free(h.mem); end   -- (left in place if a site could not be put back)
        end
    end
    M.hook, M.actor, M.ready = nil, nil, nil;
end

return M;
