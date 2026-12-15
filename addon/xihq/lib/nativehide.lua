--[[
* XIHQ - hides the game's own dialogue pieces while XIHQ shows them: the arrow at the end of a line the
* game waits on, and the menus of an event (its choice menu "query", its wait menu "rem4li2").
*
* Worked out from FFXiMain.dll's code (2026-12-05):
*   - The open menus are a list on the game's menu manager; XIHQ reads their names from it, so a menu
*     still opening or closing under another is found too.
*   - Every game menu is drawn by one routine (DRAW below, ecx = the menu). Near its start the game
*     already skips the drawing of a menu, keeping the rest (its layout, timers and keys), when only one
*     menu may show. XIHQ puts a call at that spot to a few bytes of its own: a menu in XIHQ's list goes
*     the same way as one the game skips there. Nothing else about the menu changes, so its keys still
*     work, and XIHQ answers it with them.
*   - A line of text is drawn with an arrow after it when the caller asks (ARROW below: "test al, al /
*     je"); turning that je into jmp draws no arrow.
*   - The choice menu's key handler plays its sounds with three calls; while it is hidden they become a
*     harmless compare (one byte each), and the menu's own sound switches are off.
*   - The compass (the oval with N / E / S / W and the dots, and the "14:19  (K-10)" line under it) is no
*     menu: one object of its own (the one Ashita's mapdot add-on finds the same way), drawn each frame by
*     COMPASS below. Its clock line is drawn by the same routine ("%d:%02d  %s", 2026-12-07). That routine
*     already skips the drawing when the game hides its HUD ("cmp al, 1 / je" to its end); turning that je
*     into jmp skips it always. The compass keeps its state (the call before it still runs).
* All are found by their bytes (the module's address changes from run to run), checked before they are
* changed, and put back when XIHQ unloads.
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

local M = { slots = 16 };   -- menus that can be hidden at once (event boxes, the log, the HUD pieces XIHQ replaces)
M.OLD_SLOTS = { 8 };       -- slot counts of earlier versions, for a stub one of them left behind

-- The menu draw routine's start; +0x1E is "mov eax, [global]" (A1 imm32), +0x33 the je to its end.
M.SIG_DRAW = '83EC24535556578BE9E8????????668B455633FF663BC77E??48668945' ..
    '56A1????????8A484884C974??39680874??F64534400F84';
M.DRAW_HOOK, M.DRAW_SKIP = 0x1E, 0x33;
-- The same, left hooked by an earlier load (+0x1E "call stub" instead): found again and taken over (setupDraw).
M.SIG_DRAW_HOOKED = M.SIG_DRAW:sub(1, 2 * M.DRAW_HOOK) .. 'E8' .. M.SIG_DRAW:sub(2 * M.DRAW_HOOK + 3);
-- The end of the line draw: "test al, al / je" over the arrow; +0xA is the je (left out of the signature, so a
-- je an earlier load left as jmp is found too: review M4; the byte is checked after the find).
M.SIG_ARROW = '5F8A4424345E5D5B84C0??3B8B44242C85C07415';
M.ARROW_JE = 0xA;
-- The compass's frame: "mov ecx, [compass] / test / je / call (update) / mov ecx, ... / call (HUD hidden?) /
-- cmp al, 1 / je (to the ret) / mov ecx, [compass] / jmp (draw)"; +0x1B is that je (left out, as the arrow's).
M.SIG_COMPASS = '8B0D????????85C974??E8????????B9????????E8????????3C01??0B8B0D????????E9';
M.COMPASS_JE = 0x1B;
-- The menu draw loop ("xor bl, bl / mov ecx, manager"): +3 holds the menu manager, whose +0 is the list
-- of open menus (node: +0 next, +0x10 the menu, +0x14 set when dropped).
M.SIG_MENUS = '32DBB9????????E8????????85C08944240C74??8D44240CB9';
-- The choice menu's key handler, and its sound calls (cancel/confirm, confirm, cursor move): while it is
-- hidden each "call" (E8) becomes "cmp eax, imm32" (3D), which does nothing and is undone by one byte.
M.SIG_KEYS = '568BF18B4E0866837956000F8F????????0FBF4424084857668B7E3083F81A0F87';
M.KEY_SOUNDS = { 0x60, 0x67, 0xE9 };
-- A menu's own sound switches (cancel, cursor, confirm), kept off while it is hidden.
M.SOUND_FLAGS = { 0x84, 0x85, 0x86 };

-- Seams for tests.
M.find = function (sig) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0); end
M.alloc = function (n) return ffi.C.VirtualAlloc(nil, n, 0x3000, 0x40); end   -- commit+reserve, RWX
M.free = function (p) ffi.C.VirtualFree(p, 0, 0x8000); end
M.read32 = function (a) return ashita.memory.read_uint32(a); end
M.read8 = function (a) return ashita.memory.read_uint8(a); end
M.write8 = function (a, v) ashita.memory.write_uint8(a, v); end
M.readString = function (a, n) return ashita.memory.read_string(a, n); end
M.patchesAllowed = function () return safemode.patchesAllowed(); end
-- XIHQ drawing its own (lib/failsafe): until then, and whenever it stops, nothing of the game's is hidden
M.drawing = function () local ok, f = pcall(require, 'lib.failsafe'); return not ok or f.drawing() ~= false; end
M.mismatch = function (feature, why) safemode.mismatch(feature, why); end

local function u8(a) return ffi.cast('uint8_t*', a); end
local function addr(p) return tonumber(ffi.cast('uint32_t', p)); end

---Writes bytes over code (unprotecting it for the write).
function M.writeCode(at, bytes)
    local old = ffi.new('uint32_t[1]');
    local p = ffi.cast('void*', at);
    if ffi.C.VirtualProtect(p, #bytes, 0x40, old) == 0 then return false; end
    ffi.copy(p, bytes, #bytes);
    ffi.C.VirtualProtect(p, #bytes, old[0], old);
    pcall(function () ffi.C.FlushInstructionCache(ffi.C.GetCurrentProcess(), p, #bytes); end);
    return true;
end

local function le(v) return string.char(bit.band(v, 0xFF), bit.band(bit.rshift(v, 8), 0xFF),
    bit.band(bit.rshift(v, 16), 0xFF), bit.band(bit.rshift(v, 24), 0xFF)); end
local function rel(from, to) return le(bit.tobit(to - from)); end
local function read(at, n) return ffi.string(ffi.cast('const char*', at), n); end

local MARK = 'XIFH';

local missed;   -- the parts not as expected in this game build (M.setup says so once)
---The one line for the parts not found: what is off, and why. One part not found leaves the others on, so the
---line names only those (all of it when the menus' part is missing).
function M.missLine(missed)
    for _, w in ipairs(missed) do
        if w == 'menus' or w == 'error' then
            return "Hiding the game's menus", 'this game build differs (' .. table.concat(missed, ', ') .. ')';
        end
    end
    return "Hiding the game's " .. table.concat(missed, ', '), 'this game build differs';
end

local function miss(what, fmt, ...)
    debug.log(fmt, ...);
    missed = missed or {};
    missed[#missed + 1] = what;
end

---The few bytes the menu draw calls: menus in the list are skipped. Layout (base = stub):
---  +0 'XIFH', +4 the original 5 bytes, +12 the list (M.slots addresses), then the code; +PALS_AT a switch,
---  +BYNAME_AT a count, +ALIVE_AT a count.
---The alive count: each call takes one; at 0 nothing is skipped. XIHQ sets it each frame it draws (M.beat), so a
---XIHQ that stops (a crash, an unload that never ran) gives the game its menus back by itself.
---The switch: while set, the macro palettes Ctrl / Alt bring up (their names: M.PALETTE_NAMES) are skipped too, by
---their names, from their first frame. The list only has a menu from the frame after XIHQ saw it open (XIHQ reads
---the open menus at Present, after the game drew them), and not while it closes: the palette flashed for a frame as
---Alt was pressed (a player, 2026-12-11). Each such skip adds one to the by-name count (for the debug log).
---Code from code: [alive check] [the list's compares, je hide] [jmp names] hide: [drop the return, jmp to the end]
---names: [the switch, the name's two halves, je byname] pass: [the replaced bytes, ret] byname: [count, jmp hide].
M.SIZE = 512;
M.PALS_AT, M.BYNAME_AT, M.ALIVE_AT, M.ALIVE = 496, 500, 508, 600;
M.NAME_AT = 0x4E;   -- a menu's name in its resource ([menu + 4]): "menu    mcr2long" from +0x46, so its own 8 from here
M.PALETTE_NAMES = { 'mcr1long', 'mcr2long', 'mcr1pall', 'mcr2pall' };
function M.stub(base, orig, skipTo)
    local list = base + 12;
    local code = list + 4 * M.slots;
    local alive, pals, byname = base + M.ALIVE_AT, base + M.PALS_AT, base + M.BYNAME_AT;
    local out, n, at, fix = {}, 0, {}, {};
    local function emit(s) out[#out + 1] = s; n = n + #s; end
    local function label(name) at[name] = n; end
    local function j8(op, to) emit(op .. '\0'); fix[#fix + 1] = { n, to, 1 }; end      -- short jump to a label
    local function j32(op, to) emit(op .. '\0\0\0\0'); fix[#fix + 1] = { n, to, 4 }; end
    emit('\x83\x3D' .. le(alive) .. '\x00');       -- cmp dword [alive], 0
    j32('\x0F\x8E', 'pass');                      -- jle pass: nothing skipped
    emit('\xFF\x0D' .. le(alive));                -- dec dword [alive]
    label('slots');
    for i = 0, M.slots - 1 do
        emit('\x3B\x2D' .. le(list + 4 * i));   -- cmp ebp, [list + 4i]
        j8('\x74', 'hide');                     -- je hide
    end
    j8('\xEB', 'names');                        -- jmp names
    label('hide');
    emit('\x83\xC4\x04');                       -- add esp, 4 (the call's return address)
    emit('\xE9' .. rel(code + n + 5, skipTo));  -- jmp to the end of the menu's drawing
    label('names');
    emit('\x83\x3D' .. le(pals) .. '\x00');       -- cmp dword [pals], 0
    j8('\x74', 'pass');                           -- je pass: palettes not hidden now
    emit('\x8B\x45\x04');                         -- mov eax, [ebp + 4] (the menu's resource; the replaced
    emit('\x85\xC0');                             -- test eax, eax          bytes set eax again after)
    j8('\x74', 'pass');                           -- je pass
    local o = string.char(M.NAME_AT);
    emit('\x81\x78' .. o .. 'mcr1');              -- cmp dword [eax + 4E], 'mcr1'
    j8('\x74', 'kind');                           -- je kind
    emit('\x81\x78' .. o .. 'mcr2');              -- cmp dword [eax + 4E], 'mcr2'
    j8('\x75', 'pass');                           -- jne pass
    label('kind');
    local o2 = string.char(M.NAME_AT + 4);
    emit('\x81\x78' .. o2 .. 'long');             -- cmp dword [eax + 52], 'long'
    j8('\x74', 'byname');                         -- je byname
    emit('\x81\x78' .. o2 .. 'pall');             -- cmp dword [eax + 52], 'pall'
    j8('\x74', 'byname');                         -- je byname
    label('pass');
    emit(orig);                                   -- mov eax, [global] (the bytes the call replaced)
    emit('\xC3');                                 -- ret
    label('byname');
    emit('\xFF\x05' .. le(byname));               -- inc dword [byname]
    j8('\xEB', 'hide');                           -- jmp hide
    local b = { table.concat(out):byte(1, -1) };
    for _, f in ipairs(fix) do
        local after, d = f[1], at[f[2]] - f[1];
        if f[3] == 1 then
            assert(d >= -128 and d <= 127, 'nativehide: short jump out of reach');
            b[after] = bit.band(d, 0xFF);
        else
            for i = 0, 3 do b[after - 3 + i] = bit.band(bit.rshift(d, 8 * i), 0xFF); end
        end
    end
    local s = string.char(unpack(b));
    local head = MARK .. orig .. '\0\0\0' .. string.rep('\0', 4 * M.slots);
    assert(#head + #s <= M.PALS_AT, 'nativehide: stub too long');
    return head .. s, code, at;
end

local function setupDraw()
    local ok, f = pcall(M.find, M.SIG_DRAW);
    if not ok or not f or f == 0 then ok, f = pcall(M.find, M.SIG_DRAW_HOOKED); end   -- (left hooked)
    if not ok or not f or f == 0 then miss('menus', 'nativehide: menu draw NOT found'); return; end
    local hook = f + M.DRAW_HOOK;
    local je = f + M.DRAW_SKIP;
    local skipTo = je + 6 + ffi.cast('int32_t*', je + 2)[0];
    local orig, reuse;
    local first = u8(hook)[0];
    if first == 0xA1 then
        orig = read(hook, 5);
    elseif first == 0xE8 then
        -- left hooked by an earlier load (an unload off the drawing thread leaves it so, review H1, or one that
        -- never unloaded): its stub still holds the original bytes
        local old = hook + 5 + ffi.cast('int32_t*', hook + 1)[0];
        local base, slots;
        for _, n in ipairs({ M.slots, unpack(M.OLD_SLOTS) }) do
            local okR, mark = pcall(read, old - 12 - 4 * n, 4);
            if okR and mark == MARK then base, slots = old - 12 - 4 * n, n; break; end
        end
        if not base then miss('menus', 'nativehide: menu draw already changed by something else'); return; end
        orig = read(base + 4, 5);
        ffi.fill(ffi.cast('void*', base + 12), 4 * slots, 0);   -- nothing hidden by that one any more
        if slots == M.slots then reuse = base; end   -- the same layout: written over, its call kept
    else
        miss('menus', 'nativehide: menu draw not as expected (%02X)', first);
        return;
    end
    -- (a stub taken over is rewritten here, on the drawing thread, the only one that runs it: no new memory each
    -- reload, the game's address space being tight)
    local mem = reuse and ffi.cast('void*', reuse) or M.alloc(M.SIZE);
    if mem == nil then debug.log('nativehide: no memory for the stub'); return; end
    local base = addr(mem);
    local bytes, code = M.stub(base, orig, skipTo);
    if reuse then
        ffi.fill(ffi.cast('void*', base + M.PALS_AT), M.SIZE - M.PALS_AT, 0);   -- its counts and switch: none
        ffi.copy(mem, bytes, #bytes);
    else
        ffi.copy(mem, bytes, #bytes);
        if not M.writeCode(hook, '\xE8' .. rel(hook + 5, code)) then
            M.free(mem);
            debug.log('nativehide: could not change the menu draw');
            return;
        end
    end
    M.draw = { hook = hook, orig = orig, mem = mem, list = ffi.cast('uint32_t*', base + 12),
        alive = ffi.cast('int32_t*', base + M.ALIVE_AT), pals = ffi.cast('int32_t*', base + M.PALS_AT),
        byname = ffi.cast('int32_t*', base + M.BYNAME_AT) };
    debug.log('nativehide: menu draw hooked at %08X (skip to %08X)', hook, skipTo);
end

local function setupArrow()
    local ok, f = pcall(M.find, M.SIG_ARROW);
    if not ok or not f or f == 0 then miss('arrow', 'nativehide: arrow NOT found'); return; end
    M.arrowAt = f + M.ARROW_JE;
    M.arrowOrig = u8(M.arrowAt)[0];
    if M.arrowOrig == 0xEB then M.arrowOrig = 0x74; end   -- left off by an earlier load
    if M.arrowOrig ~= 0x74 then miss('arrow', 'nativehide: arrow not as expected'); M.arrowAt = nil; end
end

local function setupCompass()
    local ok, f = pcall(M.find, M.SIG_COMPASS);
    if not ok or not f or f == 0 then miss('compass', 'nativehide: compass NOT found'); return; end
    M.compassAt = f + M.COMPASS_JE;
    local b = u8(M.compassAt)[0];
    if b ~= 0x74 and b ~= 0xEB then miss('compass', 'nativehide: compass not as expected'); M.compassAt = nil; end
end

local function setupKeys()
    local ok, f = pcall(M.find, M.SIG_KEYS);
    if not ok or not f or f == 0 then miss('choice sounds', 'nativehide: choice keys NOT found'); return; end
    local at = {};
    for _, off in ipairs(M.KEY_SOUNDS) do
        local b = u8(f + off)[0];
        if b ~= 0xE8 and b ~= 0x3D then miss('choice sounds', 'nativehide: choice sounds not as expected'); return; end
        at[#at + 1] = f + off;
    end
    M.soundAt = at;
end

---Finds and hooks what it needs, once. False when it can't (then nothing is hidden).
function M.setup()
    if M.ready ~= nil then return M.ready; end
    M.ready = false;
    if not okFfi then return false; end
    if not M.patchesAllowed() then debug.log('nativehide: patches off'); return false; end
    missed = nil;
    local ok, err = pcall(function () setupDraw(); setupArrow(); setupCompass(); setupKeys(); end);
    if not ok then debug.log('nativehide: %s', tostring(err)); miss('error', 'nativehide: %s', tostring(err)); end
    M.ready = (M.draw ~= nil) or (M.arrowAt ~= nil) or (M.compassAt ~= nil);
    if missed then
        pcall(M.mismatch, M.missLine(missed));
    else
        pcall(safemode.patched, 'nativehide: all parts found');
    end
    return M.ready;
end

---The menus not to draw (their objects, as gamestate.menuObject gives them); up to M.slots, 0 = none.
function M.hide(menus)
    if not M.drawing() then menus = nil; end
    if (not menus or #menus == 0) and not M.ready then return; end   -- nothing to hide: no need to hook
    if not M.setup() or not M.draw then return; end
    for i = 0, M.slots - 1 do
        local v = menus and menus[i + 1] or 0;
        if M.draw.list[i] ~= v then M.draw.list[i] = v; end
    end
end

-- An arrow or compass an earlier load left hidden (its Lua state lost without an unload: a crash, a forced reload)
-- put back once, when this load hasn't hooked anything (review M4).
local leftChecked = false;
function M.leftovers()
    if leftChecked or not okFfi or not M.drawing() then return; end
    leftChecked = true;
    for _, p in ipairs({ { 'arrow', M.SIG_ARROW, M.ARROW_JE }, { 'compass', M.SIG_COMPASS, M.COMPASS_JE } }) do
        local ok, f = pcall(M.find, p[2]);
        if ok and f and f ~= 0 then
            local okB, b = pcall(M.read8, f + p[3]);
            if okB and b == 0xEB and M.writeCode(f + p[3], '\x74') then
                debug.log('nativehide: %s left hidden by an earlier load: shown', p[1]);
            end
        end
    end
end

---Draws the game's line arrow or not.
function M.arrow(off)
    if off and not M.drawing() then off = false; end
    if not off and not M.ready then pcall(M.leftovers); return; end
    if not M.setup() or not M.arrowAt then return; end
    off = off and true or false;
    if M.arrowOff == off then return; end
    if M.writeCode(M.arrowAt, string.char(off and 0xEB or M.arrowOrig)) then
        M.arrowOff = off;
        debug.log('nativehide: arrow %s', off and 'hidden' or 'shown');
    end
end

---Draws the game's compass (and its clock and grid line) or not.
function M.compass(off)
    if off and not M.drawing() then off = false; end
    if not off and not M.ready then pcall(M.leftovers); return; end
    if not M.setup() or not M.compassAt then return; end
    off = off and true or false;
    if M.compassOff == off then return; end
    if M.writeCode(M.compassAt, string.char(off and 0xEB or 0x74)) then
        M.compassOff = off;
        debug.log('nativehide: compass %s', off and 'hidden' or 'shown');
    end
end

---The game's open menus, bottom first: { entry = the menu (as gamestate.menuObject gives it), name }.
function M.menus()
    if M.mgr == nil then
        local ok, f = pcall(M.find, M.SIG_MENUS);
        M.mgr = (ok and f and f ~= 0) and M.read32(f + 3) or 0;
        debug.log('nativehide: menu list %s', M.mgr ~= 0 and ('at %08X'):format(M.mgr) or 'NOT found');
    end
    local out = {};
    if M.mgr == 0 then return out; end
    local node, n = M.read32(M.mgr), 0;
    while node ~= 0 and n < 128 do
        n = n + 1;
        if M.read8(node + 0x14) == 0 then
            local e = M.read32(node + 0x10);
            local res = e ~= 0 and M.read32(e + 4) or 0;
            if res ~= 0 then
                local name = M.readString(res + 0x46, 16):gsub('%z.*', ''):gsub('%s+$', '');
                out[#out + 1] = { entry = e, name = name:match('^menu%s+(.+)') or name };
            end
        end
        node = M.read32(node);
    end
    return out;
end

---Keeps the given menus (entries) quiet: the choice menu's key sounds off, and their own sound switches.
---listed: every open menu's entry -> true; a menu let go is given its switches back only while it is open.
function M.mute(entries, listed)
    entries = (M.drawing() and entries) or {};
    local want = {};
    for _, e in ipairs(entries) do want[e] = true; end
    M.muted = M.muted or {};
    for e, saved in pairs(M.muted) do
        if not want[e] then
            if listed and listed[e] then
                for i, off in ipairs(M.SOUND_FLAGS) do pcall(M.write8, e + off, saved[i]); end
            end
            M.muted[e] = nil;
        end
    end
    for e in pairs(want) do
        if not M.muted[e] then
            local saved = {};
            for i, off in ipairs(M.SOUND_FLAGS) do saved[i] = M.read8(e + off); M.write8(e + off, 0); end
            M.muted[e] = saved;
        end
    end
    local off = #entries > 0;
    if not off and not M.ready then return; end
    if not M.setup() or not M.soundAt then return; end
    if M.soundOff == off then return; end
    for _, at in ipairs(M.soundAt) do M.writeCode(at, string.char(off and 0x3D or 0xE8)); end
    M.soundOff = off;
    debug.log('nativehide: choice sounds %s', off and 'off' or 'on');
end

---The macro palettes skipped by their names (M.stub) while on; off while XIHQ isn't drawing its own.
function M.palettes(on)
    local d = M.draw;
    if not d or not d.pals then return; end
    local v = (on and M.drawing()) and 1 or 0;
    if d.pals[0] ~= v then d.pals[0] = v; end
end

---How many times a macro palette's drawing was skipped by its name (not by the list) since the hook was set.
function M.byName()
    local d = M.draw;
    return d and d.byname and tonumber(d.byname[0]) or 0;
end

---Why a menu asked not to be drawn (its entry) is drawn now anyway; nil when it isn't drawn. For the debug log.
function M.whyDrawn(entry)
    if not M.drawing() then return 'XI:HQ not drawing its own (just loaded, or a frame failed)'; end
    if not M.ready then return 'menu hiding not set up (safe mode, or not found in this game)'; end
    local d = M.draw;
    if not d then return 'the game\'s menu drawing not found'; end
    if d.alive and d.alive[0] <= 0 then return 'hiding ran out (no frame of XI:HQ\'s since)'; end
    for i = 0, M.slots - 1 do if d.list[i] == entry then return nil; end end
    return 'not in the hide list';
end

---Puts the game's code back as it was.
---Each frame XIHQ has drawn its own: the stub may skip menus for a while longer.
function M.beat()
    local d = M.draw;
    if d and d.alive and M.drawing() then d.alive[0] = M.ALIVE; end
end

---All of the game's own shown again (the hooks stay, hiding nothing): XIHQ isn't drawing.
function M.lift()
    local d = M.draw;
    if d then
        for i = 0, M.slots - 1 do if d.list[i] ~= 0 then d.list[i] = 0; end end
        if d.alive then d.alive[0] = 0; end
        if d.pals then d.pals[0] = 0; end
    end
    if M.arrowOff then pcall(M.arrow, false); end
    if M.compassOff then pcall(M.compass, false); end
    if M.soundOff or (M.muted and next(M.muted)) then pcall(M.mute, {}); end
end

---Everything put back. Each part on its own (one that fails leaves the others done); the menus first.
---full: on the drawing thread (lib/drawthread), where the menu draw's call is put back and its stub freed. Off it
---(Ashita's unload thread, while the game draws) the stub is only switched off, hiding nothing, and left in place:
---a thread inside it, or at the call while its five bytes are rewritten, would crash the game (review H1). The next
---load takes it over (SIG_DRAW_HOOKED). The one-byte switches (arrow, compass, sounds) are put back either way.
function M.restore(full)
    local d = M.draw;
    if d then
        pcall(function ()
            for i = 0, M.slots - 1 do d.list[i] = 0; end
            if d.alive then d.alive[0] = 0; end
            if d.pals then d.pals[0] = 0; end
        end);
        if full then
            local ok, back = pcall(M.writeCode, d.hook, d.orig);
            if ok and back then pcall(M.free, d.mem); end   -- (a stub that can't be unhooked stays, hiding nothing)
        end
        M.draw = nil;
    end
    pcall(function ()
        if M.arrowAt and M.arrowOff then M.writeCode(M.arrowAt, string.char(M.arrowOrig)); M.arrowOff = false; end
    end);
    pcall(function ()
        if M.compassAt and M.compassOff ~= false then M.writeCode(M.compassAt, '\x74'); M.compassOff = nil; end
    end);
    pcall(function ()
        if M.soundAt and M.soundOff ~= false then
            for _, at in ipairs(M.soundAt) do M.writeCode(at, string.char(0xE8)); end
            M.soundOff = nil;
        end
    end);
    if M.muted then
        local listed = {};
        pcall(function () for _, m in ipairs(M.menus()) do listed[m.entry] = true; end end);
        for e, saved in pairs(M.muted) do
            if listed[e] then for i, off in ipairs(M.SOUND_FLAGS) do pcall(M.write8, e + off, saved[i]); end end
        end
        M.muted = nil;
    end
    M.soundAt = nil;
    M.compassAt = nil;
    M.ready = nil;
end

return M;
