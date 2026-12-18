--[[
* XIHQ - /xihq jumptest: research for a jump. FFXI has none: every frame the game keeps the character
* on the ground, and the edges of ledges are walls. Before XIHQ can lift the character off the ground
* and carry it over an edge, it has to know where the game keeps the character's height and which of the
* game's code puts it back on the ground. These tests find that out; none of them is a jump yet.
*
*   /xihq jumptest            where the height is kept (the entity, and each copy in the model)
*   /xihq jumptest lift [y]   lifts the character y yalms once, then logs every frame for a few seconds
*                              which copies the game puts back, and when (does it snap only when moving?)
*   /xihq jumptest hold [y] [s]  holds the character y yalms up for s seconds while you walk about
*                              (does walking still work up there, do the ledge walls still stop you?)
*   /xihq jumptest drop       puts the character back at the height it had before lift/hold
*   /xihq jumptest watch [s]  for s seconds, the processor reports each piece of game code that writes the
*                              character's height or x (its debug registers, on this thread only); the log
*                              lists them by address in FFXiMain.dll, to be read in the dump
*
* Everything goes to Ashita\logs\xihq-debug.log. The height is only written where it sits between that
* same model's x and y (the model keeps its position as x, height, y), never at a place picked because
* its value looks like the height.
*
* The game keeps height growing downwards: up is a smaller number.
--]]

local debug = require('lib.debug');
local safemode = require('lib.safemode');
local okFfi, ffi = pcall(require, 'ffi');
if okFfi then
    -- one at a time: another add-on may have declared some already
    for _, d in ipairs({
        'void* VirtualAlloc(void* addr, size_t size, uint32_t type, uint32_t protect);',
        'int VirtualFree(void* addr, size_t size, uint32_t type);',
        'void* GetModuleHandleA(const char* name);',
        'void* GetProcAddress(void* module, const char* name);',
        'void* AddVectoredExceptionHandler(uint32_t first, void* handler);',
        'uint32_t RemoveVectoredExceptionHandler(void* handle);',
        'uint32_t GetCurrentThreadId(void);',
        'uint32_t GetCurrentProcessId(void);',
        'void* OpenThread(uint32_t access, int inherit, uint32_t id);',
        'uint32_t SuspendThread(void* thread);',
        'uint32_t ResumeThread(void* thread);',
        'int SetThreadContext(void* thread, void* context);',
        'int CloseHandle(void* handle);',
        'void* CreateThread(void* attrs, size_t stack, void* start, void* param, uint32_t flags, uint32_t* id);',
        'uint32_t WaitForSingleObject(void* handle, uint32_t ms);',
        'void* CreateToolhelp32Snapshot(uint32_t flags, uint32_t pid);',
        'typedef struct { uint32_t dwSize, cntUsage, th32ThreadID, th32OwnerProcessID; int32_t tpBasePri, tpDeltaPri; uint32_t dwFlags; } THREADENTRY32;',
        'int Thread32First(void* snap, THREADENTRY32* e);',
        'int Thread32Next(void* snap, THREADENTRY32* e);',
        'int GetModuleHandleExA(uint32_t flags, const void* addr, void** module);',
        'uint32_t GetModuleFileNameA(void* module, char* name, uint32_t size);',
        'typedef uint32_t (__thiscall *xihq_walk_t)(void* world, const float* from, const float* to, float* out);',
        'typedef struct { void* BaseAddress; void* AllocationBase; uint32_t AllocationProtect; size_t RegionSize; uint32_t State; uint32_t Protect; uint32_t Type; } xihq_probe_MBI;',
        -- (its own name: another add-on file's VirtualQuery, declared first with its own struct, would be kept)
        'size_t __stdcall xihq_probe_VirtualQuery(const void* addr, xihq_probe_MBI* info, size_t len) __asm__("VirtualQuery");',
    }) do pcall(ffi.cdef, d); end
end

local M = {};

local ACTOR_SPAN = 0xC00;   -- how much of the model is searched for position copies
local ENTITY_SPAN = 0x100;
local TOL_XY, TOL_H = 0.01, 0.05;

-- Seams for tests.
M.readFloat = function (a) return ashita.memory.read_float(a); end
M.patchesAllowed = function () return safemode.patchesAllowed(); end
M.mismatch = function (feature, why) safemode.mismatch(feature, why); end
M.readU32 = function (a) return ashita.memory.read_uint32(a); end
M.writeFloat = function (a, v) ashita.memory.write_float(a, v); end
M.read32 = function (a) return ashita.memory.read_uint32(a); end
M.now = function () return os.clock(); end
M.entity = function () return AshitaCore:GetMemoryManager():GetEntity(); end
M.playerIndex = function ()
    local idx = AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0);
    if not idx or idx == 0 then return nil; end
    return idx;
end
M.rawEntity = function (idx)
    local ok, a = pcall(function ()
        return tonumber(ffi.cast('uint32_t', ffi.cast('void*', M.entity():GetRawEntity(idx))));
    end);
    return ok and a ~= 0 and a or nil;
end
M.moduleBase = function ()
    local h = ffi.C.GetModuleHandleA('FFXiMain.dll');
    return h ~= nil and tonumber(ffi.cast('uint32_t', h)) or 0;
end

local function near(a, b, tol) return a == a and math.abs(a - b) <= tol; end

---Offsets in [base, base+span) where the position is kept as x, height, y. Returns the offsets of the
---height (x is 4 before it, y 4 after).
function M.findTriples(base, span, x, h, y, read)
    read = read or M.readFloat;
    local out = {};
    for off = 4, span - 8, 4 do
        if near(read(base + off), h, TOL_H) and near(read(base + off - 4), x, TOL_XY)
            and near(read(base + off + 4), y, TOL_XY) then
            out[#out + 1] = off;
        end
    end
    return out;
end

---Where the character's height is kept now: { idx, x, h, y, entity = addr or nil, entityOff = off of
---the height in the entity, actor = addr, actorOffs = { heights in the model } }. nil and why if none.
function M.locate()
    local idx = M.playerIndex();
    if not idx then return nil, 'no character'; end
    local ent = M.entity();
    local x, h, y = ent:GetLocalPositionX(idx), ent:GetLocalPositionZ(idx), ent:GetLocalPositionY(idx);
    local r = { idx = idx, x = x, h = h, y = y, actorOffs = {} };
    local eb = M.rawEntity(idx);
    if eb then
        local t = M.findTriples(eb, ENTITY_SPAN, x, h, y);
        if #t > 0 then r.entity, r.entityOff = eb, t[1]; end
    end
    local actor = ent.GetActorPointer and ent:GetActorPointer(idx) or 0;
    if actor and actor ~= 0 then
        r.actor = actor;
        r.actorOffs = M.findTriples(actor, ACTOR_SPAN, x, h, y);
        M.addKnown(actor, r, x, h, y);
    end
    return r;
end

-- Where the model keeps its x, height, y (the heights' offsets), as found in game standing still
-- (2026-12-06). While the character moves some of them lag a tick behind, so the exact search above
-- misses them, and the model is drawn from those; they are taken when they still hold a position near
-- the character's own (within LAG yalms each way).
M.KNOWN = { 0x038, 0x0C8, 0x0D8, 0x5C8, 0x600, 0x650, 0x67C, 0x9CC, 0x9DC, 0xA58, 0xA78, 0xA98 };
M.LAG = 2;
local learned = {};   -- offsets the exact search has found this session

function M.addKnown(actor, r, x, h, y)
    local have = {};
    for _, o in ipairs(r.actorOffs) do have[o] = true; learned[o] = true; end
    local function try(o)
        if have[o] then return; end
        if near(M.readFloat(actor + o), h, M.LAG) and near(M.readFloat(actor + o - 4), x, M.LAG)
            and near(M.readFloat(actor + o + 4), y, M.LAG) then
            have[o] = true;
            r.actorOffs[#r.actorOffs + 1] = o;
        end
    end
    for _, o in ipairs(M.KNOWN) do try(o); end
    for o in pairs(learned) do try(o); end
    table.sort(r.actorOffs);
end

local function fmtOffs(t)
    local s = {};
    for _, o in ipairs(t) do s[#s + 1] = ('+0x%03X'):format(o); end
    return #s > 0 and table.concat(s, ' ') or 'none';
end

---Every copy of the height, as now: 'entity -12.300 actor+0x038 -12.300 ...'
function M.heights(r)
    local parts = { ('ent %.3f'):format(M.entity():GetLocalPositionZ(r.idx)) };
    if r.entity then parts[#parts + 1] = ('raw+0x%02X %.3f'):format(r.entityOff, M.readFloat(r.entity + r.entityOff)); end
    for _, o in ipairs(r.actorOffs) do parts[#parts + 1] = ('a+0x%03X %.3f'):format(o, M.readFloat(r.actor + o)); end
    local ent = M.entity();
    parts[#parts + 1] = ('xy %.3f,%.3f'):format(ent:GetLocalPositionX(r.idx), ent:GetLocalPositionY(r.idx));
    return table.concat(parts, ' ');
end

---Writes height h into every copy found.
function M.setHeight(r, h)
    M.entity():SetLocalPositionZ(r.idx, h);
    if r.entity then M.writeFloat(r.entity + r.entityOff, h); end
    for _, o in ipairs(r.actorOffs) do M.writeFloat(r.actor + o, h); end
end

---Moves the character to x, h, y in the same zone: every copy found as x, height, y gets all three.
---The game then sends the new place to the server as if walked there.
function M.setPosition(r, x, h, y)
    local ent = M.entity();
    ent:SetLocalPositionX(r.idx, x); ent:SetLocalPositionY(r.idx, y); ent:SetLocalPositionZ(r.idx, h);
    local function put(base, off)
        M.writeFloat(base + off - 4, x); M.writeFloat(base + off, h); M.writeFloat(base + off + 4, y);
    end
    if r.entity then put(r.entity, r.entityOff); end
    for _, o in ipairs(r.actorOffs) do put(r.actor, o); end
end

M.zone = function ()
    local ok, z = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end);
    return ok and z or 0;
end

---/xihq jumptest goto x y h: puts the character there (h a little above the floor; a step lands it).
function M.moveTo(x, y, h)
    if not (x and y and h) then return 'Usage: /xihq jumptest goto x y height (as /xihq jumptest shows them)'; end
    test = nil;
    local r, why = M.locate();
    if not r then return why; end
    debug.log('jumptest goto: zone %d from x %.3f h %.3f y %.3f to x %.3f h %.3f y %.3f', M.zone(), r.x, r.h, r.y, x, h, y);
    M.setPosition(r, x, h, y);
    debug.log('jumptest goto: now %s', M.heights(r));
    return ('moved to %.1f, %.1f (height %.1f) - take a step to land'):format(x, y, h);
end

-- ---------------------------------------------------------------- lift / hold
local test;   -- { kind = 'lift'|'hold', r, base, target, untilT, frames, lastLog }

function M.find()
    local r, why = M.locate();
    if not r then return why; end
    debug.log('jumptest: player %d at x %.3f height %.3f y %.3f', r.idx, r.x, r.h, r.y);
    debug.log('jumptest: entity 0x%X height at %s; model 0x%X heights at %s', r.entity or 0,
        r.entityOff and ('+0x%02X'):format(r.entityOff) or 'none', r.actor or 0, fmtOffs(r.actorOffs));
    -- the server's walking map here (what Jump goes by): every ground height under this spot
    local map = 'no walking map for this zone';
    local okN, nf = pcall(require, 'lib.navfloor');
    local okM, mesh = false, nil;
    if okN then okM, mesh = pcall(nf.forZone, M.zone()); end
    if not okM then mesh = nil; end
    if mesh then
        local fl = nf.floors(mesh, r.x, r.y);
        local s = {};
        for _, f in ipairs(fl) do s[#s + 1] = ('%.2f'):format(f); end
        map = #s > 0 and ('map ground here ' .. table.concat(s, ', ')) or 'not on the walking map here';
    end
    debug.log('jumptest: zone %d, %s', M.zone(), map);
    return ('zone %d at x %.2f y %.2f height %.2f; %d model copies; %s'):format(M.zone(), r.x, r.y, r.h,
        #r.actorOffs, map);
end

local saved;   -- the height before lift/hold, for drop

function M.start(kind, yalms, seconds)
    local r, why = M.locate();
    if not r then return why; end
    yalms = yalms or (kind == 'lift' and 2 or 1.5);
    seconds = seconds or (kind == 'lift' and 3 or 15);
    saved = { r = r, h = r.h };
    test = { kind = kind, r = r, base = r.h, target = r.h - yalms, untilT = M.now() + seconds, frames = 0, lastLog = 0 };
    debug.log('jumptest %s: %.2f yalms for %ds from height %.3f (copies: entity %s, model %s)', kind, yalms,
        seconds, r.h, r.entityOff and ('+0x%02X'):format(r.entityOff) or 'none', fmtOffs(r.actorOffs));
    debug.log('jumptest %s: before  %s', kind, M.heights(r));
    M.setHeight(r, test.target);
    debug.log('jumptest %s: written %s', kind, M.heights(r));
    return ('%s: %.1f yalms up for %d s%s'):format(kind, yalms, seconds,
        kind == 'hold' and ' - walk about, and try to walk off a ledge' or ' - stand still first, then take a step');
end

function M.drop()
    if not saved then return 'nothing to put back'; end
    test = nil;
    local r = M.locate();
    if r then M.setHeight(r, saved.h); debug.log('jumptest drop: %s', M.heights(r)); end
    saved = nil;
    return 'put back';
end

---Called at each point of the frame: logs the copies (lift: every frame; hold: what the game did to the
---height since the last write, then writes it again at beginscene).
function M.frame(phase)
    if not test then return; end
    local r = test.r;
    if M.playerIndex() ~= r.idx or (r.actor and M.entity():GetActorPointer(r.idx) ~= r.actor) then
        debug.log('jumptest %s: the character changed (zone?), stopped', test.kind);
        test = nil; return;
    end
    if M.now() > test.untilT then
        debug.log('jumptest %s: done after %d frames: %s', test.kind, test.frames, M.heights(r));
        test = nil; return;
    end
    if phase == 'begin' then test.frames = test.frames + 1; end
    if test.kind == 'lift' then
        debug.log('jumptest lift f%d %s: %s', test.frames, phase, M.heights(r));
    elseif phase == 'begin' then
        local h = M.entity():GetLocalPositionZ(r.idx);
        local moved = not near(h, test.target, 0.001);
        if moved or M.now() - test.lastLog > 0.5 then
            test.lastLog = M.now();
            debug.log('jumptest hold f%d: %s%s', test.frames, moved and 'game changed it: ' or '', M.heights(r));
        end
        M.setHeight(r, test.target);
    end
end

---packet_out: the position the game sends the server while a test runs (0x015: x, height, y at 4, 8, 12).
local function packetHex(d, n)
    local t = {};
    for i = 1, math.min(#d, n) do t[#t + 1] = ('%02X'):format(d:byte(i)); end
    return table.concat(t, ' ');
end

---Emotes, both ways, while debugging: the game's own /jump plays an animation, and its number and
---mode are what a jump would send (0x05D out: target id +4, index +8, emote +0x0A, mode +0x0B;
---0x05A in: the server's echo that plays it).
local function logEmote(dir, e)
    if not debug.on or (e.id ~= 0x05D and e.id ~= 0x05A) then return; end
    local d = e.data_modified or e.data;
    if not d then return; end
    debug.log('jumptest: emote packet %s 0x%03X at %.3f: %s', dir, e.id, M.now(), packetHex(d, 0x20));
end

function M.packet_in(e) logEmote('in', e); end

function M.packet_out(e)
    logEmote('out', e);
    if not (test or M.watching()) or e.id ~= 0x015 then return; end
    local d = e.data_modified or e.data;
    if not d or #d < 0x10 then return; end
    local x, h, y = struct.unpack('fff', d, 0x05);
    debug.log('jumptest: sent position x %.3f height %.3f y %.3f', x, h, y);
end

-- ---------------------------------------------------------------- the game's walking test
--[[
Found with the watch (2026-12-06): the model's position is set each frame by the actor's movement step
(FFXiMain+0A4ED0). It takes where the model was and where the character is going, and asks the world
(the object at [FFXiMain+6330DC]) FFXiMain+182FE0(from, to, out): a thiscall that walks from one to the
other in steps and answers whether it found ground, with the place it ends up in out (x, height, y).
With no ground the movement step runs the fall instead (+0xF4 of the actor: 0.4 a step at first, up to
1.0). Positions are 4 floats: x, height (up is smaller), y, and a spare.

jumptest ground asks it, at the start of the next frame (the thread the game asks it on), from and to
the character's place raised by several heights, and logs the answers: what it does with a place in the
air, on a rock, beside one, tells whether a jump can ask it where to land.
--]]
-- Both are found by their bytes, not at fixed offsets: XI Forever's game moved to the retail build (FFXiMain 3.0.0.0,
-- 2026-12-18) and everything after +0A5000 shifted (the walking test +182FE0 -> +1830D0, the call +0A52A1 -> +0A5391).
-- The walking test: "mov eax,[esp+c] / mov edx,[esp+8] / push eax / mov eax,[esp+8] / push edx / push eax / add ecx,
-- 178h / call / and eax,0FFh / ret 0Ch", then padding and a lone "ret". The same bytes but the call come just before it
-- (another test, the one at +16FDA0): the padding and "ret" after are only this one's. 2026-12-06 build +182FE0.
-- The fall's test: the movement step's "mov ecx, [the world] / call" (from, to = lowered by the fall speed, out),
-- landed if it answers non-zero. In memory that call leads out of FFXiMain on XI Forever (XIris's hook).
M.WALK = { sig = '8B44240C8B542408508B442408525081C178010000E8????????25FF000000C20C00' .. ('90'):rep(14) .. 'C3' };
M.SITE = { sig = 'C686E005000000D95C24??518B0D????????E8????????85C0', mov = 12, call = 18 };

-- Seam for tests: where the bytes are in FFXiMain (0: not found).
M.memFind = function (sig) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0) or 0; end

local found;   -- { base, walk, world (the address the world is kept at), call } or { base, why }

---The walking test, the movement step's call and where the world is kept, in this game build: a table, or nil and why.
function M.places()
    local base = M.moduleBase();
    if base == 0 then return nil, 'no FFXiMain'; end
    if found and found.base == base then return found.walk and found or nil, found.why; end
    found = { base = base };
    local okW, walk = pcall(M.memFind, M.WALK.sig);
    local okS, site = pcall(M.memFind, M.SITE.sig);
    if not okW or not walk or walk == 0 then found.why = "FFXiMain's walking test is not found in this game build";
    elseif not okS or not site or site == 0 then found.why = "the movement step's fall test is not found in this game build";
    elseif not M.readable(site + M.SITE.mov, M.SITE.call - M.SITE.mov + 5) then found.why = 'its call is not readable';
    else
        local world = M.read32(site + M.SITE.mov + 2);
        if not M.readable(world, 4) then found.why = 'the world is not readable';
        else found.walk, found.world, found.call = walk, world, site + M.SITE.call; end
    end
    if found.why then return nil, found.why; end
    return found;
end

local walkBufs;

---Where the movement step's fall test call leads: address, or nil and why.
function M.fallTarget()
    local pl, why = M.places();
    if not pl then return nil, why; end
    local rel = bit.tobit(M.read32(pl.call + 1));
    return (pl.call + 5 + rel) % 0x100000000;
end
---The walking test, if this game build has it: fn, world. nil and why if not.
function M.walkTest()
    if not okFfi then return nil, 'no ffi'; end
    local okU, unsafe = pcall(M.unsafe);
    if not okU or unsafe then return nil, okU and unsafe or 'safety check failed'; end
    local pl, why = M.places();
    if not pl then return nil, why; end
    local world = M.worldAt(pl.world);
    if world == nil then return nil, 'no world yet'; end
    return M.walkFn(pl.walk), world;
end

---Asks the game's walking test from (fx, fh, fy) to (tx, th, ty): found ground?, and where it ends up.
function M.walk(fx, fh, fy, tx, th, ty)
    local fn, world = M.walkTest();
    if not fn then return nil, world; end
    walkBufs = walkBufs or { ffi.new('float[4]'), ffi.new('float[4]'), ffi.new('float[16]') };
    local a, b, out = walkBufs[1], walkBufs[2], walkBufs[3];
    a[0], a[1], a[2], a[3] = fx, fh, fy, 0;
    b[0], b[1], b[2], b[3] = tx, th, ty, 0;
    out[0], out[1], out[2], out[3] = tx, th, ty, 0;
    local found = bit.band(fn(world, a, b, out), 0xFF) ~= 0;
    return found, out[0], out[1], out[2];
end

local fallCache;   -- { base, fn }

-- Seams for tests: the walking test at an address as a function, the world kept at one (nil: none).
M.walkFn = function (a) return ffi.cast('xihq_walk_t', a); end
M.worldAt = function (a)
    local w = ffi.cast('void**', a)[0];
    if w == nil then return nil; end
    return w;
end

---The fall's test, ready to ask: fn, world; nil and why when it can't be (another game build, no world).
---Why the fall test must not be called now (nil: it may), set by modules/jump: in a Mog House and between zones
---the world it is called on isn't the one the character walks in, and the call crashed the game (0.9.2.1).
M.unsafe = function () return nil; end

-- What is asked is FFXiMain's own walking test (M.WALK, checked by its bytes), not whatever the movement step's call
-- (M.SITE) leads to. On XI Forever that call leads into XIris (its d3d8.dll: 1.0.8 scales the fall by the frame
-- rate, then calls the walking test, and sets its frame-rate factor back to 1 on every call), and other XIris versions
-- or other tools put their own code there: code made for the game's own movement step, once a tick, not for XIHQ's
-- asks. A jump froze the game for a player on 0.9.5.7 (2026-12-16) at a Space press, on XI Forever: that hook is the
-- one native call a jump makes that differs from setup to setup. The walking test is what the hook itself calls; at
-- the frame rate it was made for (factor 1) the answer is the same.
function M.fallTest()
    if not okFfi then return nil, 'no ffi'; end
    if not M.patchesAllowed() then return nil, 'patches off'; end
    local okU, unsafe = pcall(M.unsafe);
    if not okU then return nil, 'safety check failed: ' .. tostring(unsafe); end
    if unsafe then return nil, unsafe; end
    local base = M.moduleBase();
    if base == 0 then return nil, 'no FFXiMain'; end
    if not fallCache or fallCache.base ~= base then
        local pl, why = M.places();
        if not pl then
            debug.log('jump: fall test: %s', why);
            pcall(M.mismatch, "Landing on the game's floor", 'this game build differs');
            return nil, why;
        end
        fallCache = { base = base, fn = M.walkFn(pl.walk), world = pl.world };
    end
    local world = M.worldAt(fallCache.world);
    if world == nil then return nil, 'no world yet'; end
    return fallCache.fn, world;
end

-- The walking test goes along the line in 1 + length/4 steps, adding 1/steps to a float until it reaches 1: a line
-- millions of yalms long never gets there (FFXiMain+16FDB0, read 2026-12-16). Zones are a few thousand across.
M.FALL_COORD = 1e5    -- no coordinate further from 0 than this is asked about
M.FALL_LEN = 400      -- nor a line longer than this (a jump's longest: 200 down, jump.SETTLE)

-- The thread the jump's frames run on (d3d_beginscene: the game's own frame, where its movement step asks too), as
-- jump.frame marks it (rather than lib/drawthread's d3d_present). XIHQ asks the game nothing from another thread: a
-- key handler, a command, while the game may be asking too.
M.sys = M.sys or {};
M.sys.tid = function () return tonumber(ffi.C.GetCurrentThreadId()); end
M.sceneTid = nil;

---jump.frame: this is the scene's thread.
function M.markScene()
    local ok, t = pcall(M.sys.tid);
    if ok and t then M.sceneTid = t; end
end

---True on the scene's thread (seam); false and the two threads when not.
M.onDrawThread = function ()
    local ok, t = pcall(M.sys.tid);
    if not ok or not t or not M.sceneTid then return false, ok and t or nil; end
    return t == M.sceneTid, t;
end

local function sane(v) return type(v) == 'number' and v == v and math.abs(v) <= M.FALL_COORD; end

---Whether a fall from (fx, fh, fy) to (tx, th, ty) may be asked about: nil, or why not.
function M.fallRefused(fx, fh, fy, tx, th, ty)
    if not (sane(fx) and sane(fh) and sane(fy) and sane(tx) and sane(th) and sane(ty)) then
        return 'not a place in a zone';
    end
    if math.sqrt((tx - fx) ^ 2 + (th - fh) ^ 2 + (ty - fy) ^ 2) > M.FALL_LEN then return 'too long a line'; end
    local okT, here, tid = pcall(M.onDrawThread);
    if not okT or not here then
        return ("not the game's scene thread (thread %s, scene %s)"):format(tostring(tid), tostring(M.sceneTid));
    end
    return nil;
end

---Asks the game where a fall from (fx, fh, fy) to (tx, th, ty) meets the floor, as the movement step
---does: the floor's height if it does (rocks and boxes too), nil if not; false and why when it can't ask.
---In game (2026-12-06): from the feet to 0.2 lower it answers the floor (on a rock: its top); from higher,
---with no floor between, it doesn't.
function M.fall(fx, fh, fy, tx, th, ty)
    local refused = M.fallRefused(fx, fh, fy, tx, th, ty);
    if refused then return false, refused; end
    local fn, world = M.fallTest();
    if not fn then return false, world; end
    walkBufs = walkBufs or { ffi.new('float[4]'), ffi.new('float[4]'), ffi.new('float[16]') };
    local a, b, out = walkBufs[1], walkBufs[2], walkBufs[3];
    a[0], a[1], a[2], a[3] = fx, fh, fy, 0;
    b[0], b[1], b[2], b[3] = tx, th, ty, 0;
    out[0], out[1], out[2], out[3] = tx, th, ty, 0;
    if fn(world, a, b, out) == 0 then return nil; end
    return out[1];
end

local groundAsk;   -- set by jumptest ground, run at the next frame's start
local where;       -- (from the watch) an address as module+offset

M.say = function (msg) debug.log('%s', msg); end   -- XIHQ puts it in the chat log

local function hexAt(a, n)
    local p = ffi.cast('const uint8_t*', a);
    local t = {};
    for i = 0, n - 1 do t[#t + 1] = ('%02X'):format(p[i]); end
    return table.concat(t);
end

local function runGround()
    local r = M.locate();
    if not r then M.say('ground: no character'); return; end
    local function tell(fmt, ...) debug.log('jumptest ground at x %.2f y %.2f height %.3f: ' .. fmt, r.x, r.y, r.h, ...); end
    local summary = {};
    -- 1. the walking test, a small step east
    for _, up in ipairs({ 0, 0.25, 0.5, 1, 2, 5 }) do
        local h = r.h - up;
        local ok, found, ox, oh, oy = pcall(M.walk, r.x, h, r.y, r.x + 0.05, h, r.y);
        if not ok or found == nil then tell('walk +%.2f: %s', up, tostring(found)); break; end
        tell('walk +%.2f: %s, out height %.3f (%+.3f from asked) x %+.3f y %+.3f', up, found and 'ground' or 'no ground',
            oh, oh - h, ox - r.x, oy - r.y);
        summary[#summary + 1] = ('w+%.2g %s %.2f'):format(up, found and 'G' or '-', oh);
    end
    -- 2. the fall's test: where its call leads, and its answers from each height to 0.2 lower
    local T, why = M.fallTarget();
    if not T then tell('fall test: %s', why); M.say(table.concat(summary, ' | ') .. ' | fall: ' .. why); return; end
    local name = where and where(T) or ('%08X'):format(T);
    tell('fall test: the call leads to 0x%08X (%s), starting %s', T, name, hexAt(T, 24));
    summary[#summary + 1] = 'fall test at ' .. name;
    local fn, world = M.walkTest();
    if not fn then tell('fall test: %s', world); return; end
    local f = ffi.cast('xihq_walk_t', T);
    walkBufs = walkBufs or { ffi.new('float[4]'), ffi.new('float[4]'), ffi.new('float[16]') };
    local a, b, out = walkBufs[1], walkBufs[2], walkBufs[3];
    for _, up in ipairs({ 0, 0.25, 0.5, 1, 2, 5 }) do
        local h = r.h - up;
        a[0], a[1], a[2], a[3] = r.x, h, r.y, 0;
        b[0], b[1], b[2], b[3] = r.x, h + 0.2, r.y, 0;
        out[0], out[1], out[2], out[3] = r.x, h + 0.2, r.y, 0;
        local ok, res = pcall(f, world, a, b, out);
        if not ok then tell('fall +%.2f: error %s', up, tostring(res)); break; end
        tell('fall +%.2f: answer %d, out height %.3f (%+.3f from asked) x %+.3f y %+.3f', up, res, out[1], out[1] - (h + 0.2),
            out[0] - r.x, out[2] - r.y);
        summary[#summary + 1] = ('f+%.2g %d %.2f'):format(up, res, out[1]);
    end
    M.say(('ground at %.2f: %s'):format(r.h, table.concat(summary, ' | ')));
end

function M.ground()
    local fn, why = M.walkTest();
    if not fn then return why; end
    groundAsk = true;
    return 'asking the game at the next frame (answers in the chat log and the debug log)';
end

-- ---------------------------------------------------------------- the emote's hop (bones)
--[[
The game's /jump emote lifts the body by the model's animation, not its position. To hold it in place,
the lift has to be read each frame and taken off the height written. jumptest bones finds where it is:
standing still, it plays /jump motion itself, and for BONES_TIME seconds samples every float of the model
and of what it points to, two pointers deep (each place checked readable first), noting how far each
moved from where it began, each way, and when. It then lists the ones that swing like a hop (BONES_MIN
to BONES_MAX yalms, back where they began at the end). Nothing is written.
--]]
M.BONES_TIME = 2.0
M.BONES_MIN, M.BONES_MAX = 0.1, 5
M.BONES_SPAN = 0x800       -- bytes looked at in each place pointed to
M.BONES_PLACES = 600       -- at most this many places

M.gameCommand = function (cmd)
    pcall(function () AshitaCore:GetChatManager():QueueCommand(1, cmd); end);
end

local function peekU32(a) return tonumber(ffi.cast('const uint32_t*', a)[0]) % 0x100000000; end

local mbiBuf;
---Whether [a, a + n) is committed, readable memory (one region).
M.ADDR_MAX = 0x7FFF0000   -- the top of the game's (32-bit) address space
function M.readable(a, n)
    if a < 0x10000 or a >= M.ADDR_MAX then return false; end
    mbiBuf = mbiBuf or ffi.new('xihq_probe_MBI');
    if ffi.C.xihq_probe_VirtualQuery(ffi.cast('const void*', a), mbiBuf, ffi.sizeof(mbiBuf)) == 0 then return false; end
    local pr = mbiBuf.Protect;
    if mbiBuf.State ~= 0x1000 or bit.band(pr, 0x101) ~= 0 or bit.band(pr, 0xEE) == 0 then return false; end
    local rbase = tonumber(ffi.cast('uintptr_t', mbiBuf.BaseAddress));
    return a + n <= rbase + tonumber(mbiBuf.RegionSize);
end

---The places to watch: the model, and what it points to, two deep. List of { addr, size, name }.
function M.bonePlaces(actor)
    local places, seen = {}, {};
    local function add(a, size, name)
        if #places >= M.BONES_PLACES or seen[a] or not M.readable(a, size) then return false; end
        seen[a] = true;
        places[#places + 1] = { addr = a, size = size, name = name };
        return true;
    end
    if not add(actor, 0x2000, 'model') then return places; end   -- the model itself not readable: nothing
    local first = {};
    for off = 0, 0x2000 - 4, 4 do
        local v = peekU32(actor + off);
        if v ~= actor and add(v, M.BONES_SPAN, ('[model+%X]'):format(off)) then first[#first + 1] = places[#places]; end
    end
    for _, pl in ipairs(first) do
        for off = 0, 0x200 - 4, 4 do
            add(peekU32(pl.addr + off), M.BONES_SPAN, ('[%s+%X]'):format(pl.name, off));
        end
    end
    return places;
end

local BR;   -- the bones run (the watch below has its own B): { places, n, base, lo, hi, tlo, thi, t0, r }

local function bonesSample()
    local t = M.now() - BR.t0;
    local base, lo, hi, tlo, thi = BR.base, BR.lo, BR.hi, BR.tlo, BR.thi;
    local j = 0;
    for _, pl in ipairs(BR.places) do
        -- each frame again: a place the game frees meanwhile would end the add-on (the second run, in game)
        if not pl.gone and not M.readable(pl.addr, pl.size) then pl.gone = true; BR.gone = BR.gone + 1; end
        if pl.gone then j = j + pl.size / 4; goto next; end
        local f = ffi.cast('const float*', pl.addr);
        for i = 0, pl.size / 4 - 1 do
            local d = f[i] - base[j];
            if d < lo[j] then lo[j] = d; tlo[j] = t; end
            if d > hi[j] then hi[j] = d; thi[j] = t; end
            j = j + 1;
        end
        ::next::
    end
end

local function bonesReport()
    local out = {};
    local j = 0;
    for _, pl in ipairs(BR.places) do
        if pl.gone or not M.readable(pl.addr, pl.size) then j = j + pl.size / 4; goto next; end
        local f = ffi.cast('const float*', pl.addr);
        for i = 0, pl.size / 4 - 1 do
            local b = BR.base[j];
            if b == b and math.abs(b) < 1e4 then
                local amp = math.max(-BR.lo[j], BR.hi[j]);
                local back = f[i] - b;
                if amp >= M.BONES_MIN and amp <= M.BONES_MAX and math.abs(back) < 0.05 then
                    out[#out + 1] = { name = pl.name, off = i * 4, b = b, lo = BR.lo[j], hi = BR.hi[j], tlo = BR.tlo[j], thi = BR.thi[j], amp = amp };
                end
            end
            j = j + 1;
        end
        ::next::
    end
    table.sort(out, function (a, b) return a.amp > b.amp; end);
    local ent = M.entity();
    debug.log('jumptest bones: %d places (%d went away during the run), %d floats; %d swung %.1f-%.1f and came back; the character stayed at height %.3f (began %.3f)',
        #BR.places, BR.gone, BR.n, #out, M.BONES_MIN, M.BONES_MAX, ent:GetLocalPositionZ(BR.r.idx), BR.r.h);
    for k = 1, math.min(#out, 80) do
        local c = out[k];
        debug.log('jumptest bones: %s+%03X  from %8.3f  down %+.3f at %.2f s  up %+.3f at %.2f s', c.name, c.off, c.b,
            c.lo, c.tlo, c.hi, c.thi);
    end
    M.say(('bones: %d candidates (the debug log lists the first 80)'):format(#out));
end

---Each frame of a bones run.
local function bonesFrame()
    if not BR then return; end
    if M.playerIndex() ~= BR.r.idx or M.entity():GetActorPointer(BR.r.idx) ~= BR.r.actor then
        M.say('bones: the character changed, stopped'); BR = nil; return;
    end
    bonesSample();
    if M.now() - BR.t0 >= M.BONES_TIME then bonesReport(); BR = nil; end
end

local bonesAsk;
local function bonesStart()
    local r = M.locate();
    if not r then M.say('bones: no character'); return; end
    local places = M.bonePlaces(r.actor);
    local n = 0;
    for _, pl in ipairs(places) do n = n + pl.size / 4; end
    BR = { places = places, n = n, r = r, gone = 0, base = ffi.new('float[?]', n), lo = ffi.new('float[?]', n),
        hi = ffi.new('float[?]', n), tlo = ffi.new('float[?]', n), thi = ffi.new('float[?]', n) };
    local j = 0;
    for _, pl in ipairs(places) do
        local f = ffi.cast('const float*', pl.addr);
        for i = 0, pl.size / 4 - 1 do BR.base[j] = f[i]; j = j + 1; end
    end
    BR.t0 = M.now();
    M.gameCommand('/jump motion');
    debug.log('jumptest bones: watching %d places (%d floats) for %.1f s from height %.3f', #places, n, M.BONES_TIME, r.h);
end

function M.bones()
    if BR or bonesAsk then return 'already watching'; end
    if not okFfi then return 'no ffi'; end
    bonesAsk = true;
    return ('playing /jump motion and watching the model for %.0f s: stand still'):format(M.BONES_TIME);
end

-- ---------------------------------------------------------------- the hop held in place
--[[
Found by jumptest bones (2026-12-06): during /jump motion, model+0x7F0 (and +0x7F4, in step) goes from
about -0.91 (the body's centre, 0.91 above the feet; up is smaller) to 1.57 higher at 0.36 s and is back
by about 0.8 s; model+0x7E8/+0x7EC do much the same from 0. The character's position doesn't move: it's
the animation's lift.

Taking the live value off the position each frame ("live") does not work: once the position moves, those
values move with it a few frames late, and the hop rings on (+-0.2 to 0.4) long after the animation
ends. So the default plays back HOP_CURVE, the lift recorded by "jumptest hop off" (watched only), from
the frame model+0x7F0 first moves (nothing is written until then, so that frame is the animation's own).
It logs all four values, and puts the height back at the end. Stand still for it. The curve lives in
modules/jump/hop, which the jump uses too.
--]]
M.HOP_TIME = 2.0
M.HOP_OFFS = { 0x7E8, 0x7EC, 0x7F0, 0x7F4 };
local hop = require('modules.jump.hop');
M.HOP_ONSET = hop.ONSET;
M.HOP_LEAD = hop.LEAD;
M.HOP_CURVE = hop.CURVE;
M.hopLift = hop.lift;

local HP;   -- the hop test: { r, mode, off, v0, v0s, base, t0, on, traced }

-- ---------------------------------------------------------------- the emote's motion data
--[[
The lift is in the emote's motion (keyframes per bone), played by the skeleton embedded in the model at
+0x674 (the bone position method, vtable +0x1C8 = FFXiMain+0D4800, asks it). jumptest motion takes the
model's MO_FROM..MO_TO and the MO_SPAN bytes each pointer there leads to, just before /jump motion and
MO_MID seconds into it, and logs what changed: fields that now lead somewhere new, and what is there
(dwords and floats), to find the motion being played. Reads only.
--]]
M.MO_FROM, M.MO_TO, M.MO_SPAN, M.MO_MID, M.MO_DUMP = 0x600, 0x900, 0x100, 0.25, 0x80;
local MO;       -- { r, t0, before, mid }
local moAsk;

local function moSnap(actor)
    local snap = { model = {}, at = {} };
    if not M.readable(actor + M.MO_FROM, M.MO_TO - M.MO_FROM) then return nil; end
    for o = M.MO_FROM, M.MO_TO - 4, 4 do
        local v = peekU32(actor + o);
        snap.model[o] = v;
        if snap.at[v] == nil and v % 4 == 0 and M.readable(v, M.MO_SPAN) then
            local t = {};
            for k = 0, M.MO_SPAN - 4, 4 do t[k] = peekU32(v + k); end
            snap.at[v] = t;
        end
    end
    return snap;
end

local function moDump(a, why)
    if not M.readable(a, M.MO_DUMP) then debug.log('jumptest motion: %s 0x%08X (not readable)', why, a); return; end
    debug.log('jumptest motion: %s 0x%08X:', why, a);
    for row = 0, M.MO_DUMP - 0x10, 0x10 do
        local hx, fl = {}, {};
        for k = 0, 0xC, 4 do
            local v = peekU32(a + row + k);
            hx[#hx + 1] = ('%08X'):format(v);
            local f = M.readFloat(a + row + k);
            fl[#fl + 1] = (f == f and math.abs(f) < 1e6) and ('%9.3f'):format(f) or '        -';
        end
        debug.log('jumptest motion:   +%02X  %s  |%s', row, table.concat(hx, ' '), table.concat(fl, ' '));
    end
end

local function moReport()
    local b, m = MO.before, MO.mid;
    local dumped, n = {}, 0;
    local function dump(a, why)
        if dumped[a] or n >= 40 then return; end
        dumped[a] = true; n = n + 1;
        moDump(a, why);
    end
    local changed = 0;
    for o = M.MO_FROM, M.MO_TO - 4, 4 do
        local v0, v1 = b.model[o], m.model[o];
        if v0 ~= v1 then
            changed = changed + 1;
            debug.log('jumptest motion: model+0x%03X %08X -> %08X%s', o, v0, v1, m.at[v1] and ' (leads somewhere)' or '');
            if m.at[v1] and not b.at[v1] then dump(v1, ('model+0x%03X now leads to'):format(o)); end
        end
    end
    -- what the unchanged fields lead to, changed inside: new pointers there
    for o = M.MO_FROM, M.MO_TO - 4, 4 do
        local v = b.model[o];
        if v == m.model[o] and b.at[v] and m.at[v] then
            for k = 0, M.MO_SPAN - 4, 4 do
                local x0, x1 = b.at[v][k], m.at[v][k];
                if x0 ~= x1 and x1 % 4 == 0 and x1 >= 0x10000 and x1 < 0x7FFF0000 and M.readable(x1, M.MO_DUMP) then
                    debug.log('jumptest motion: [model+0x%03X]+0x%02X %08X -> %08X', o, k, x0, x1);
                    dump(x1, ('[model+0x%03X]+0x%02X now leads to'):format(o, k));
                end
            end
        end
    end
    M.say(('motion: %d model fields changed, %d places dumped to the log'):format(changed, n));
end

local function moFrame()
    local t = M.now() - MO.t0;
    if t >= M.MO_MID then
        MO.mid = moSnap(MO.r.actor);
        if MO.mid then moReport(); else M.say('motion: the model is gone'); end
        MO = nil;
    end
end

local function moStart()
    local r = M.locate();
    if not r then M.say('motion: no character'); return; end
    local before = moSnap(r.actor);
    if not before then M.say('motion: the model is not readable'); return; end
    MO = { r = r, t0 = M.now(), before = before };
    M.gameCommand('/jump motion');
    debug.log('jumptest motion: model 0x%08X, before taken, /jump motion asked for', r.actor);
end

-- The motion players (from the dump): the skeleton at model+0x674 keeps at +0x44 (model+0x6B8) a pointer to
-- a block with PL_SLOTS slots of 0x14 from +0x24; each slot's +4 starts a list of player objects (next at
-- +4; FFXiMain+01B1A0 takes the last). model+0x7D8 is the name of the motion playing ('idl ', 'jmp ').
-- jumptest players logs each player (PL_DUMP bytes), and for each pointer in one, the 16 bytes before
-- where it leads when they start with a name (a game data chunk's header), standing and 0.25 s into the
-- emote.
M.PL_SLOTS, M.PL_DUMP, M.PL_LIST = 7, 0x60, 8;
local PL, plAsk;

local function printable4(v)
    local cs = {};
    for i = 0, 3 do
        local c = bit.band(bit.rshift(v, i * 8), 0xFF);
        if c < 0x20 or c > 0x7E then return nil; end
        cs[#cs + 1] = string.char(c);
    end
    return table.concat(cs);
end

local function plWalk(actor, when)
    local name = printable4(peekU32(actor + 0x7D8)) or '?';
    if not M.readable(actor + 0x6B8, 4) then debug.log('jumptest players: %s: model not readable', when); return; end
    local blk = peekU32(actor + 0x6B8);
    debug.log("jumptest players: %s: motion '%s', block 0x%08X", when, name, blk);
    if not M.readable(blk, 0x24 + M.PL_SLOTS * 0x14) then debug.log('jumptest players:   block not readable'); return; end
    for i = 0, M.PL_SLOTS - 1 do
        local slot = blk + 0x24 + i * 0x14;
        local w = {};
        for k = 0, 0x10, 4 do w[#w + 1] = ('%08X'):format(peekU32(slot + k)); end
        debug.log('jumptest players:   slot %d: %s', i, table.concat(w, ' '));
        local obj, n = peekU32(slot + 4), 0;
        while obj ~= 0 and n < M.PL_LIST and M.readable(obj, M.PL_DUMP) do
            n = n + 1;
            debug.log('jumptest players:     player %d.%d at 0x%08X (vtable %s):', i, n, obj, where(peekU32(obj)));
            for row = 0, M.PL_DUMP - 0x10, 0x10 do
                local hx, fl = {}, {};
                for k = 0, 0xC, 4 do
                    hx[#hx + 1] = ('%08X'):format(peekU32(obj + row + k));
                    local f = M.readFloat(obj + row + k);
                    fl[#fl + 1] = (f == f and math.abs(f) < 1e6 and math.abs(f) > 1e-6) and ('%9.3f'):format(f) or '        .';
                end
                debug.log('jumptest players:       +%02X  %s  |%s', row, table.concat(hx, ' '), table.concat(fl, ' '));
            end
            for k = 4, M.PL_DUMP - 4, 4 do
                local v = peekU32(obj + k);
                if v % 4 == 0 and v >= 0x10010 and M.readable(v - 0x10, 0x50) then
                    local nm = printable4(peekU32(v - 0x10));
                    if nm then
                        local d = {};
                        for j = -0x10, 0x3C, 4 do d[#d + 1] = ('%08X'):format(peekU32(v + j)); end
                        debug.log("jumptest players:       +%02X leads to 0x%08X, named '%s': %s", k, v, nm, table.concat(d, ' '));
                    end
                end
            end
            obj = peekU32(obj + 4);
        end
    end
end

local function plFrame()
    if M.now() - PL.t0 >= M.MO_MID then
        plWalk(PL.actor, 'during');
        M.say('players: logged standing and during the emote');
        PL = nil;
    end
end

local function plStart()
    local r = M.locate();
    if not r then M.say('players: no character'); return; end
    if not M.readable(r.actor + 0x6B8, 4) then M.say('players: the model is not readable'); return; end
    plWalk(r.actor, 'standing');
    PL = { actor = r.actor, t0 = M.now() };
    M.gameCommand('/jump motion');
end

-- jumptest motionfind: the motions are found by name ('jmp0', 'jmp1', 'jmp2': the players at +0x30 name
-- them, and hold no pointer to them), so the data must sit under a game data chunk header of that name:
-- name, then a word with the type in its low 7 bits and the size in 16-byte units above. This looks through
-- the game's memory for those names (MF_STEP bytes a frame, reading in place, no copies), logs each with a
-- header that makes sense, and saves the chunk to Ashita\logs\xihq-motion-<name>-<address>.bin.
M.MF_STEP, M.MF_MAXSIZE, M.MF_MAXFOUND = 0x1000000, 0x40000, 24;
M.MF_NAMES = { 'jmp0', 'jmp1', 'jmp2', 'idl0' };
local MF, mfAsk;

local function le4(str)
    local b1, b2, b3, b4 = str:byte(1, 4);
    return b1 + b2 * 0x100 + b3 * 0x10000 + b4 * 0x1000000;
end

local function mfSave(a, name, bytes)
    local path = AshitaCore:GetInstallPath() .. ('logs\\xihq-motion-%s-%08X.bin'):format(name, a);
    local f = io.open(path, 'wb');
    if not f then return nil; end
    f:write(ffi.string(ffi.cast('const void*', a), bytes));
    f:close();
    return path;
end

--[[
The motion chunk (type 0x2B, decoded from the saved ones, 2026-12-06): after the 16-byte header, u16
version 0x100, u16 bones, u16 frames, f32 speed; then from +0x1A one 84-byte entry a bone: i32 bone,
u32 rotation tracks[4], f32 rotation[4], u32 position tracks[3], f32 position[3], u32 scale tracks[3],
f32 scale[3]. A track is an index in floats from +0x1A to frames + 1 values; 0 or the top bit set: the
constant is used. In every jmp0, bone 2 (the hips) has a height track (position 1, up is smaller) from
0.43 down (a crouch) to 1.3 up and back: the emote's lift. Idle keeps bone 2 at about 0. Nothing else
in jmp0/1/2 or idl0 moves anywhere near as far.
jumptest flatten clamps that track to idle's level where it goes up (the crouches stay: feet on the
ground), in every jmp0 in memory, keeping what was there; unflatten (and unloading) puts it back.
--]]
M.LIFT_BONE = 2;
local FL = {};      -- the tracks changed: { chunk, at, n, orig = {}, new = {} } by track address

local function writable(a, n)
    if not M.readable(a, n) then return false; end
    return bit.band(mbiBuf.Protect, 0x44) ~= 0;   -- read/write
end

local function rdF(a) return tonumber(ffi.cast('const float*', a)[0]); end
local function wrF(a, v) ffi.cast('float*', a)[0] = v; end

---Checks a 'jmp0' chunk at a (size bytes) and clamps its hips lift; why not, when it doesn't.
function M.flattenChunk(a, size)
    if peekU32(a + 4) % 0x80 ~= 0x2B then return 'not a motion'; end
    local ver = peekU32(a + 0x10) % 0x10000;
    local nel = math.floor(peekU32(a + 0x10) / 0x10000);
    local nfr = peekU32(a + 0x14) % 0x10000;
    if ver ~= 0x100 or nel < 1 or nel > 256 or nfr < 1 or nfr > 1000 then return 'header'; end
    local base = a + 0x1A;
    if 0x1A + nel * 84 > size then return 'bones past the end'; end
    for e = 0, nel - 1 do
        local el = base + e * 84;
        if peekU32(el) == M.LIFT_BONE then
            local idx = peekU32(el + 40);   -- position track 1: height
            if idx == 0 or idx >= 0x80000000 then return 'hips height not animated'; end
            local at, n = base + idx * 4, nfr + 1;
            if at + n * 4 > a + size then return 'track past the end'; end
            if FL[at] then
                local f, same = FL[at], true;
                for k = 0, f.n - 1 do if rdF(at + k * 4) ~= f.new[k] then same = false; break; end end
                if same then return 'already done'; end
                FL[at] = nil;   -- the memory has been used again since: new data there
            end
            if not writable(at, n * 4) then return 'not writable'; end
            local orig, new, lowest = {}, {}, 0;
            for k = 0, n - 1 do
                orig[k] = rdF(at + k * 4);
                lowest = math.min(lowest, orig[k]);
                new[k] = math.max(orig[k], 0);   -- up is smaller: no higher than idle
            end
            if lowest > -0.5 then return 'no lift in it'; end
            for k = 0, n - 1 do wrF(at + k * 4, new[k]); end
            FL[at] = { chunk = a, at = at, n = n, orig = orig, new = new };
            debug.log('jumptest flatten: jmp0 at 0x%08X: hips height track 0x%08X (%d frames) clamped, it rose %.3f', a, at, n, -lowest);
            return nil;
        end
    end
    return 'no hips entry';
end

---Whether a jump motion changed by flatten still holds what was written (none: false).
function M.flatIntact()
    for at, f in pairs(FL) do
        if peekU32(f.chunk) == 0x30706D6A and M.readable(at, f.n * 4) then
            local same = true;
            for k = 0, f.n - 1 do if rdF(at + k * 4) ~= f.new[k] then same = false; break; end end
            if same then return true; end
        end
    end
    return false;
end

---Starts flattening every jump motion in memory, in the background (false: a look through memory is
---already under way).
function M.flattenStart()
    if MF or mfAsk then return false; end
    if not M.patchesAllowed() then return false; end
    M.motionFind(nil, nil, true);
    if MF then MF.quiet = true; end   -- the jump's own: only the log hears of it
    return MF ~= nil;
end

function M.flattening() return MF ~= nil and MF.flatten == true; end

---How many motion tracks flatten has changed (and not put back).
function M.flatCount()
    local n = 0;
    for _ in pairs(FL) do n = n + 1; end
    return n;
end

---Puts every changed track back, where it still holds what was written; how many.
function M.unflatten()
    local n = 0;
    for at, f in pairs(FL) do
        local same = peekU32(f.chunk) == 0x30706D6A and writable(at, f.n * 4);
        for k = 0, f.n - 1 do if not same or rdF(at + k * 4) ~= f.new[k] then same = false; break; end end
        if same then
            for k = 0, f.n - 1 do wrF(at + k * 4, f.orig[k]); end
            n = n + 1;
        end
        FL[at] = nil;
    end
    return n;
end

local function mfHit(a, name)
    if #MF.found >= M.MF_MAXFOUND then return; end
    local w = peekU32(a + 4);
    local typ, size = w % 0x80, math.floor(w / 0x80) % 0x80000 * 16;
    if size < 0x20 or size > M.MF_MAXSIZE then return; end
    if not M.readable(a, size) then return; end
    if MF.flatten then
        if name ~= 'jmp0' then return; end
        MF.found[#MF.found + 1] = a;
        local why = M.flattenChunk(a, size);
        if why then debug.log('jumptest flatten: jmp0 at 0x%08X left alone: %s', a, why); else MF.done = MF.done + 1; end
        return;
    end
    MF.found[#MF.found + 1] = a;
    local d = {};
    for k = 0, 0x3C, 4 do d[#d + 1] = ('%08X'):format(peekU32(a + k)); end
    local path = mfSave(a, name, size);
    debug.log("jumptest motionfind: '%s' at 0x%08X type 0x%02X size 0x%X%s: %s", name, a, typ, size,
        path and ' (saved)' or ' (not saved)', table.concat(d, ' '));
end

local function mfFrame()
    local mbi = ffi.new('xihq_probe_MBI');
    local budget = M.MF_STEP;
    while budget > 0 do
        local a = MF.addr;
        if a >= MF.stop then
            if MF.flatten then
                if not MF.quiet then M.say(('flatten: %d of %d jump motions changed (see the log)'):format(MF.done, #MF.found)); end
                debug.log('jumptest flatten: done, %d of %d changed', MF.done, #MF.found);
                MF = nil; return;
            end
            M.say(('motionfind: done, %d found (see the log)'):format(#MF.found));
            debug.log('jumptest motionfind: done, %d found, %.1f MB looked through', #MF.found, MF.seen / 0x100000);
            MF = nil; return;
        end
        if ffi.C.xihq_probe_VirtualQuery(ffi.cast('const void*', a), mbi, ffi.sizeof(mbi)) == 0 then MF.addr = MF.stop; return; end
        local rbase = tonumber(ffi.cast('uintptr_t', mbi.BaseAddress));
        local rend = rbase + tonumber(mbi.RegionSize);
        local pr = mbi.Protect;
        local ok = mbi.State == 0x1000 and bit.band(pr, 0x101) == 0 and bit.band(pr, 0x66) ~= 0
            and bit.band(pr, 0x600) == 0 and mbi.Type == 0x20000;   -- not uncached or write-combined; private only
            -- (the game's loaded data is in its heap; mapped views, modules and the renderer's shared memory
            -- can go from under a read on another thread)
        if not ok then
            MF.addr = rend;
        else
            local stop = math.min(rend, a + budget, MF.stop);
            local from = a - a % 4;
            local n = math.floor((stop - from) / 4);
            local q = ffi.cast('const uint32_t*', from);
            local t = MF.targets;
            for i = 0, n - 2 do
                local v = q[i];
                if v == t[1] or v == t[2] or v == t[3] or v == t[4] then
                    local at = from + i * 4;
                    mfHit(at, MF.byWord[tonumber(v)]);
                end
            end
            MF.seen = MF.seen + (stop - from);
            budget = budget - (stop - from);
            MF.addr = stop;
        end
    end
end

---jumptest motionfind: finds the motion chunks by name in memory and saves them (from, to: the range
---looked through; all of the game's by default).
function M.motionFind(from, to, flatten)
    if MF or mfAsk then return 'already running'; end
    if not okFfi then return 'no ffi'; end
    local targets, byWord = {}, {};
    for i, n in ipairs(M.MF_NAMES) do
        local w = le4(n);
        targets[i] = bit.tobit(w);   -- as the uint32_t reads compare (LuaJIT: numbers)
        byWord[w] = n;
    end
    for i, w in ipairs(targets) do targets[i] = w % 0x100000000; end
    MF = { addr = from or 0x10000, stop = to or M.ADDR_MAX, found = {}, seen = 0, targets = targets, byWord = byWord,
        flatten = flatten, done = 0 };
    if flatten then return "flattening the jump motion's lift wherever it is loaded (a second or two)"; end
    return "looking through the game's memory for the jump motion (a few seconds); the log says when done";
end

---jumptest players: the skeleton's motion players, standing and during /jump motion.
function M.players()
    if PL or plAsk then return 'already running'; end
    plAsk = true;
    return "logging the skeleton's motion players, standing and during /jump motion: stand still";
end

---jumptest motion: what in the model's skeleton switches to new data when /jump motion plays.
function M.motion()
    if MO or moAsk then return 'already running'; end
    moAsk = true;
    return 'playing /jump motion and looking for its motion data: stand still';
end

local function hopFrame()
    if not HP then return; end
    local r = HP.r;
    if M.playerIndex() ~= r.idx or M.entity():GetActorPointer(r.idx) ~= r.actor then
        M.say('hop: the character changed, stopped'); HP = nil; return;
    end
    local t = M.now() - HP.t0;
    if t >= M.HOP_TIME then
        M.setHeight(r, HP.base);
        M.say('hop: done, height put back');
        debug.log('jumptest hop: done, height put back to %.3f', HP.base);
        HP = nil; return;
    end
    local raw = M.readFloat(r.actor + HP.off) - HP.v0;   -- negative: the body raised (up is smaller)
    local lift = 0;
    if HP.mode == 'live' then
        lift = raw;
    elseif HP.mode == 'curve' then
        if not HP.on and M.readFloat(r.actor + hop.OFF) - HP.v0s[hop.OFF] < M.HOP_ONSET then
            HP.on = t;
            debug.log('jumptest hop: the animation moved at t %.3f', t);
        end
        if HP.on then lift = M.hopLift(t - HP.on + M.HOP_LEAD); end
    end
    if HP.mode ~= 'off' then M.setHeight(r, HP.base - lift); end
    if t - HP.traced >= 0.02 then
        HP.traced = t;
        local vals = {};
        for _, o in ipairs(M.HOP_OFFS) do vals[#vals + 1] = ('%03X %+.3f'):format(o, M.readFloat(r.actor + o) - HP.v0s[o]); end
        debug.log('jumptest hop: t %.3f lift %+.3f written %.3f (%s)', t, lift, HP.base - lift, table.concat(vals, ', '));
    end
end

local hopAsk;
local function hopStart()
    local r = M.locate();
    if not r then M.say('hop: no character'); return; end
    HP = { r = r, mode = hopAsk.mode, off = hopAsk.off, base = r.h, t0 = M.now(), traced = -1, v0s = {} };
    for _, o in ipairs(M.HOP_OFFS) do HP.v0s[o] = M.readFloat(r.actor + o); end
    HP.v0 = HP.v0s[HP.off];
    M.gameCommand('/jump motion');
    debug.log('jumptest hop: %s (model+0x%03X from %.3f), height %.3f',
        HP.mode == 'curve' and 'held in place by the recorded lift' or HP.mode == 'live' and 'held in place by the live value'
        or 'watched only', HP.off, HP.v0, r.h);
end

---jumptest hop [off|live [offset]|offset]: the emote with its lift taken off the position: the recorded
---lift by default, the live value with live (or an offset), only watched with off.
function M.hop(arg, arg2)
    if HP or hopAsk then return 'already running'; end
    local mode, off = 'curve', 0x7F0;
    if arg == 'off' then mode = 'off';
    elseif arg == 'live' then mode = 'live'; if arg2 and tonumber(arg2, 16) then off = tonumber(arg2, 16); end
    elseif arg and tonumber(arg, 16) then mode = 'live'; off = tonumber(arg, 16);
    elseif arg then return 'hop takes off, live, or one of 7E8 7EC 7F0 7F4'; end
    local ok = false;
    for _, o in ipairs(M.HOP_OFFS) do if o == off then ok = true; end end
    if not ok then return 'offset must be one of 7E8 7EC 7F0 7F4'; end
    hopAsk = { mode = mode, off = off };
    if mode == 'curve' then
        return ('playing /jump motion held in place by the recorded lift for %.0f s: stand still'):format(M.HOP_TIME);
    elseif mode == 'live' then
        return ('playing /jump motion held in place by model+0x%03X for %.0f s: stand still'):format(off, M.HOP_TIME);
    end
    return ('playing /jump motion, only watching, for %.0f s: stand still'):format(M.HOP_TIME);
end

-- ---------------------------------------------------------------- watch (debug registers)
--[[
The processor's four watch registers (Dr0-3, switched on in Dr7) are set on every thread of the game:
SetThreadContext on each one, suspended. A thread can't do that to itself, so for the thread XIHQ runs
on a few bytes of machine code run on a helper thread while this one waits (the documented way). From
then on each write to a watched address raises a single-step trap after the writing instruction; a
vectored exception handler of a few bytes notes where (Eip), which (Dr6), on which thread, and the top
four words of the stack (a return address and arguments, in a small routine such as the game's copies
of positions), in a ring of 1024, and carries on. Disarming sets Dr7 = 0 the same way. Arming ends with a write of XIHQ's own to
the first address: the log says at once whether the registers took.
--]]
local RING = 1024;
local ENTRY = 32;                            -- eip, dr6, thread id, [esp], [esp+4], [esp+8], [esp+C], esp
local HELPER, DATA = 0x100, 0x200;           -- offsets in the block: helper code, data (Dr0-3, Dr7 +0x10, count +0x14)
local RINGAT = DATA + 0x40;
local PARAMS = RINGAT + RING * ENTRY + 0x40;  -- helper's: thread, context, Suspend, SetContext, Resume, results
local CONTEXT = PARAMS + 0x40;               -- a CONTEXT (0x2CC bytes)
local BLOCK = 0x9000;
local function le(v) v = bit.tobit(v); return string.char(bit.band(v, 0xFF), bit.band(bit.rshift(v, 8), 0xFF),
    bit.band(bit.rshift(v, 16), 0xFF), bit.band(bit.rshift(v, 24), 0xFF)); end
local function hex(s) return (s:gsub('%x%x', function (c) return string.char(tonumber(c, 16)); end)); end
M.layout = { ENTRY = ENTRY, RING = RING, HELPER = HELPER, DATA = DATA, RINGAT = RINGAT, PARAMS = PARAMS, CONTEXT = CONTEXT, BLOCK = BLOCK };

---The handler's bytes for a block at p. Single-step traps only: from a watch register (Dr6 bits 0-3), or
---any while armed. Noted when armed; carried on from either way (an unhandled one would end the game).
function M.handlerCode(p)
    local D = p + DATA;
    local c, n, labels, fix = {}, 0, {}, {};
    local function emit(s) c[#c + 1] = s; n = n + #s; end
    local function label(name) labels[name] = n; end
    local function jcc(op, name) emit(hex(op) .. string.char(0)); fix[#fix + 1] = { at = n - 1, to = name }; end   -- short jump
    emit(hex('8B442404'));                      -- mov eax, [esp+4]       ; EXCEPTION_POINTERS
    emit(hex('8B08'));                          -- mov ecx, [eax]         ; record
    emit(hex('8B5004'));                        -- mov edx, [eax+4]       ; context
    emit(hex('8B01'));                          -- mov eax, [ecx]         ; code
    emit(hex('3D04000080'));                    -- cmp eax, 80000004      ; single step
    jcc('75', 'pass');                          -- jne PASS
    emit(hex('833D') .. le(D + 0x10) .. hex('00'));   -- cmp dword [armed Dr7], 0
    label('armedTest');
    jcc('75', 'ours');                          -- jne OURS               ; armed: note it
    emit(hex('F642140F'));                      -- test byte [edx+14], 0F ; Dr6: a watch register?
    jcc('75', 'done');                          -- jnz DONE               ; a late one: carry on
    label('pass');
    emit(hex('31C0'));                          -- xor eax, eax           ; continue search
    emit(hex('C20400'));                        -- ret 4
    label('ours');
    emit(hex('56'));                            -- push esi
    emit(hex('8B35') .. le(D + 0x14));          -- mov esi, [count]
    emit(hex('81E6') .. le(RING - 1));          -- and esi, RING-1
    emit(hex('C1E605'));                        -- shl esi, 5             ; 32 bytes an entry
    emit(hex('81C6') .. le(p + RINGAT));        -- add esi, ring
    emit(hex('8B82B8000000'));                  -- mov eax, [edx+B8]      ; Eip
    emit(hex('8906'));                          -- mov [esi], eax
    emit(hex('8B4214'));                        -- mov eax, [edx+14]      ; Dr6
    emit(hex('894604'));                        -- mov [esi+4], eax
    emit(hex('64A124000000'));                  -- mov eax, fs:[24]       ; thread id
    emit(hex('894608'));                        -- mov [esi+8], eax
    emit(hex('8B82C4000000'));                  -- mov eax, [edx+C4]      ; Esp
    emit(hex('89461C'));                        -- mov [esi+1C], eax
    for k = 0, 3 do                             -- the top four words of the stack
        emit(hex('8B48') .. string.char(k * 4));        -- mov ecx, [eax+4k]
        emit(hex('894E') .. string.char(0x0C + k * 4)); -- mov [esi+0C+4k], ecx
    end
    emit(hex('5E'));                            -- pop esi
    emit(hex('FF05') .. le(D + 0x14));          -- inc dword [count]
    label('done');
    emit(hex('C7421400000000'));                -- mov dword [edx+14], 0  ; Dr6
    emit(hex('B8FFFFFFFF'));                    -- mov eax, -1            ; continue execution
    emit(hex('C20400'));                        -- ret 4
    local code = table.concat(c);
    for _, f in ipairs(fix) do
        local d = labels[f.to] - (f.at + 1);
        assert(d >= -128 and d <= 127, 'short jump out of range');
        code = code:sub(1, f.at) .. string.char(bit.band(d, 0xFF)) .. code:sub(f.at + 2);
    end
    assert(#code <= HELPER, 'handler too long');
    return code, labels;
end

---The helper thread's bytes: its parameter points at { thread, context, SuspendThread, SetThreadContext,
---ResumeThread, set result (+0x14), suspend result (+0x18) }.
function M.helperCode()
    return hex(table.concat({
        '56',            -- push esi
        '8B742408',      -- mov esi, [esp+8]
        'FF36',          -- push dword [esi]       ; thread
        'FF5608',        -- call [esi+8]           ; SuspendThread
        '894618',        -- mov [esi+18], eax
        'FF7604',        -- push dword [esi+4]     ; context
        'FF36',          -- push dword [esi]
        'FF560C',        -- call [esi+C]           ; SetThreadContext
        '894614',        -- mov [esi+14], eax
        'FF36',          -- push dword [esi]
        'FF5610',        -- call [esi+10]          ; ResumeThread
        '5E',            -- pop esi
        '31C0',          -- xor eax, eax
        'C20400',        -- ret 4
    }));
end

local function poke32(a, v) ffi.cast('uint32_t*', a)[0] = bit.tobit(v); end
local function peek32(a) return tonumber(ffi.cast('uint32_t*', a)[0]) % 0x100000000; end

-- The block, once made, stays for good with its handler in place (a reload makes another): a thread the
-- disarming missed would otherwise trap into nothing and end the game.
local B;   -- { p, handle }
local function block()
    if B then return B; end
    local mem = ffi.C.VirtualAlloc(nil, BLOCK, 0x3000, 0x40);
    if mem == nil then return nil, 'VirtualAlloc failed'; end
    local p = tonumber(ffi.cast('uint32_t', mem));
    local code = M.handlerCode(p);
    ffi.copy(ffi.cast('void*', p), code, #code);
    local helper = M.helperCode();
    ffi.copy(ffi.cast('void*', p + HELPER), helper, #helper);
    local k32 = ffi.C.GetModuleHandleA('kernel32.dll');
    for i, name in ipairs({ 'SuspendThread', 'SetThreadContext', 'ResumeThread' }) do
        local f = ffi.C.GetProcAddress(k32, name);
        if f == nil then return nil, name .. ' not found'; end
        poke32(p + PARAMS + 4 + 4 * i, tonumber(ffi.cast('uint32_t', f)));
    end
    local handle = ffi.C.AddVectoredExceptionHandler(1, ffi.cast('void*', p));
    if handle == nil then return nil, 'AddVectoredExceptionHandler failed'; end
    B = { p = p, handle = handle };
    return B;
end

---Puts addrs (up to four) and dr7 into the context in the block.
local function fillContext(p, addrs, dr7)
    ffi.fill(ffi.cast('void*', p + CONTEXT), 0x2CC);
    poke32(p + CONTEXT, 0x10010);   -- CONTEXT_DEBUG_REGISTERS: only these are set
    for i = 0, 3 do poke32(p + CONTEXT + 4 + 4 * i, addrs[i + 1] or 0); end
    poke32(p + CONTEXT + 0x18, dr7);
end

---Sets the context in the block on every thread of the game; how many took, and the failures.
local function setAll(p)
    local me, pid = ffi.C.GetCurrentThreadId(), ffi.C.GetCurrentProcessId();
    local ok, failed = 0, {};
    local ctx = ffi.cast('void*', p + CONTEXT);
    -- this thread: through the helper
    local h = ffi.C.OpenThread(0x1A, 0, me);
    if h == nil then failed[#failed + 1] = 'own thread: OpenThread';
    else
        poke32(p + PARAMS, tonumber(ffi.cast('uint32_t', h)));
        poke32(p + PARAMS + 4, p + CONTEXT);
        poke32(p + PARAMS + 0x14, 0); poke32(p + PARAMS + 0x18, 0xFFFFFFFF);
        local t = ffi.C.CreateThread(nil, 0, ffi.cast('void*', p + HELPER), ffi.cast('void*', p + PARAMS), 0, nil);
        if t == nil then failed[#failed + 1] = 'own thread: CreateThread';
        else
            local w = ffi.C.WaitForSingleObject(t, 3000);
            ffi.C.CloseHandle(t);
            if w ~= 0 then failed[#failed + 1] = 'own thread: helper did not finish';
            elseif peek32(p + PARAMS + 0x14) == 0 then
                failed[#failed + 1] = ('own thread: SetThreadContext failed (suspend %d)'):format(peek32(p + PARAMS + 0x18));
            else ok = ok + 1; end
        end
        ffi.C.CloseHandle(h);
    end
    -- the others: directly
    local snap = ffi.C.CreateToolhelp32Snapshot(4, 0);   -- TH32CS_SNAPTHREAD
    if snap == nil or tonumber(ffi.cast('intptr_t', snap)) == -1 then
        failed[#failed + 1] = 'no thread list';
        return ok, failed;
    end
    local te = ffi.new('THREADENTRY32');
    te.dwSize = ffi.sizeof(te);
    local more = ffi.C.Thread32First(snap, te) ~= 0;
    while more do
        if te.th32OwnerProcessID == pid and te.th32ThreadID ~= me then
            local th = ffi.C.OpenThread(0x1A, 0, te.th32ThreadID);
            if th ~= nil then
                if ffi.C.SuspendThread(th) ~= 0xFFFFFFFF then
                    if ffi.C.SetThreadContext(th, ctx) ~= 0 then ok = ok + 1;
                    else failed[#failed + 1] = ('thread %d: SetThreadContext'):format(te.th32ThreadID); end
                    ffi.C.ResumeThread(th);
                else failed[#failed + 1] = ('thread %d: SuspendThread'):format(te.th32ThreadID); end
                ffi.C.CloseHandle(th);
            else failed[#failed + 1] = ('thread %d: OpenThread'):format(te.th32ThreadID); end
        end
        more = ffi.C.Thread32Next(snap, te) ~= 0;
    end
    ffi.C.CloseHandle(snap);
    return ok, failed;
end

local W;   -- { p, untilT, base, labels, last, hits, order, phase, total, me }

function M.watching() return W ~= nil; end

local modules = {};   -- module name of an address outside FFXiMain (cached by page)
where = function (a)
    local rva = a - (W and W.base or M.moduleBase());
    if rva >= 0 and rva < 0x1000000 then return ('FFXiMain+%06X'):format(rva); end
    local page = a - a % 0x1000;
    if modules[page] == nil then
        modules[page] = false;
        local h = ffi.new('void*[1]');
        if ffi.C.GetModuleHandleExA(6, ffi.cast('const void*', a), h) ~= 0 then   -- from address, no ref
            local buf = ffi.new('char[260]');
            local n = ffi.C.GetModuleFileNameA(h[0], buf, 260);
            local base = tonumber(ffi.cast('uint32_t', h[0]));
            modules[page] = { name = ffi.string(buf, n):match('[^\\]+$') or '?', base = base };
        end
    end
    local m = modules[page];
    return m and ('%s+%X'):format(m.name, a - m.base) or ('%08X'):format(a);
end

---An address as a place: in the character's model, or plain.
local function place(a)
    if W.actor and a >= W.actor and a < W.actor + ACTOR_SPAN then return ('model+0x%03X'):format(a - W.actor); end
    return ('0x%08X'):format(a);
end

local rearm;

---A write by a small copy (arguments: where to, where from) into watched slot i: watch where it came from.
---Never a place on a stack (near the writer's esp): the exception handling itself writes there, so a
---watch on it traps inside its own handling until the game falls over (in game, 2026-12-06). The
---routine that wrote it there, the copy's caller, is the answer then.
function M.onStack(src, esp) return src >= esp - 0x10000 and src < esp + 0x100000; end
local function follow(i, eip, a1, a2, ret, esp)
    if W.followed[i] or #W.slots >= 4 then return; end
    local off = W.slots[i].addr - a1;
    if off < 0 or off >= 0x10 or a2 < 0x10000 or a2 >= 0x80000000 then return; end
    local src = a2 + off;
    if M.onStack(src, esp) or (src >= W.p and src < W.p + BLOCK) then
        W.followed[i] = true;
        debug.log('jumptest watch: DR%d is copied from the stack (0x%X, esp 0x%X) by %s, called from %s: not followed',
            i - 1, src, esp, where(eip), where(ret));
        return;
    end
    for _, w in ipairs(W.slots) do if w.addr == src then return; end end
    W.followed[i] = true;
    W.slots[#W.slots + 1] = { addr = src, label = ('%s, copied into DR%d by %s'):format(place(src), i - 1, where(eip)) };
    rearm();
    debug.log('jumptest watch: following: DR%d = 0x%X (%s)', #W.slots - 1, src, W.slots[#W.slots].label);
end

local function drain()
    local p = W.p;
    local count = peek32(p + DATA + 0x14);
    local from = math.max(W.last, count - RING);
    if from > W.last then debug.log('jumptest watch: %d hits lost (ring full)', from - W.last); end
    for n = from, count - 1 do
        local e = p + RINGAT + (n % RING) * ENTRY;
        local eip, dr6, tid = peek32(e), peek32(e + 4), peek32(e + 8);
        local ret, a1, a2, esp = peek32(e + 0x0C), peek32(e + 0x10), peek32(e + 0x14), peek32(e + 0x1C);
        local which, first = {}, nil;
        for i = 0, 3 do
            if bit.band(dr6, bit.lshift(1, i)) ~= 0 then which[#which + 1] = 'DR' .. i; first = first or i + 1; end
        end
        local key = where(eip) .. ' ' .. (#which > 0 and table.concat(which, ',') or ('dr6=%X'):format(dr6)) .. ' '
            .. W.phase .. (tid == W.me and '' or (' thread %d'):format(tid)) .. ', back to ' .. where(ret);
        if not W.hits[key] then
            W.hits[key] = 0; W.order[#W.order + 1] = key;
            W.args[key] = ('stack %s %s %s'):format(place(ret), place(a1), place(a2));
        end
        W.hits[key] = W.hits[key] + 1;
        if first and W.slots[first] and not W.phase:find('arming') then follow(first, eip, a1, a2, ret, esp); end
    end
    W.total = W.total + (count - W.last);
    W.last = count;
end

---Arms the registers on the slots (Dr7: each enabled locally, break on write, 4 bytes).
rearm = function ()
    local dr7, addrs = 0, {};
    for i, w in ipairs(W.slots) do
        addrs[i] = w.addr;
        dr7 = bit.bor(dr7, bit.lshift(1, (i - 1) * 2), bit.lshift(0xD, 16 + (i - 1) * 4));
    end
    poke32(W.p + DATA + 0x10, dr7);   -- armed: the handler notes hits
    fillContext(W.p, addrs, dr7);
    local ok, failed = setAll(W.p);
    for _, f in ipairs(failed) do debug.log('jumptest watch: %s', f); end
    return ok, dr7;
end

---Watches up to four addresses: list of { addr, label }; with follow, small copies into them are
---followed to where they come from, while slots are free.
function M.watchStart(list, seconds, actor)
    if W then return 'already watching'; end
    if not okFfi then return 'no ffi'; end
    local b, why = block();
    if not b then return why; end
    local p = b.p;
    local slots = {};
    for i, w in ipairs(list) do slots[i] = { addr = w.addr, label = w.label }; end
    W = { p = p, untilT = M.now() + (seconds or 5), base = M.moduleBase(), slots = slots, actor = actor,
        last = peek32(p + DATA + 0x14), hits = {}, order = {}, args = {}, followed = {}, phase = 'arming',
        total = 0, me = ffi.C.GetCurrentThreadId() };
    local ok, dr7 = rearm();
    debug.log('jumptest watch: armed on %d threads for %ds, module base 0x%X, dr7 0x%X, XIHQ on thread %d',
        ok, seconds or 5, W.base, dr7, W.me);
    for i, w in ipairs(slots) do debug.log('jumptest watch: DR%d = 0x%X %s', i - 1, w.addr, w.label); end
    -- the self-test: XIHQ writes the first address with what's there
    local a = ffi.cast('float*', slots[1].addr);
    a[0] = a[0];
    local before = W.last;
    drain();
    debug.log('jumptest watch: self-test %s', W.last > before and 'caught (the registers work)'
        or 'NOT caught: the registers did not take on this thread');
    W.hits, W.order, W.args, W.total = {}, {}, {}, 0;
    W.phase = 'logic';
    return nil;
end

function M.watchStop(why)
    if not W then return; end
    local p = W.p;
    poke32(p + DATA + 0x10, 0);
    fillContext(p, {}, 0);
    local ok, failed = setAll(p);
    drain();
    debug.log('jumptest watch: stopped (%s), %d writes; cleared on %d threads', why or 'done', W.total, ok);
    for _, f in ipairs(failed) do debug.log('jumptest watch: %s', f); end
    for i, w in ipairs(W.slots) do debug.log('jumptest watch: DR%d was 0x%X %s', i - 1, w.addr, w.label); end
    for _, k in ipairs(W.order) do debug.log('jumptest watch: %6d  %s; %s', W.hits[k], k, W.args[k]); end
    W = nil;
end

---Watches the character's height for some seconds, following where the game copies it from.
function M.watch(seconds)
    local r, why = M.locate();
    if not r then return why; end
    local list = {};
    if r.entity then list[#list + 1] = { addr = r.entity + r.entityOff, label = 'entity height' }; end
    if #r.actorOffs > 0 then
        local o = r.actorOffs[1];
        list[#list + 1] = { addr = r.actor + o, label = ('model height +0x%03X'):format(o) };
    end
    if #list == 0 then return 'no height copies found to watch'; end
    local err = M.watchStart(list, seconds, r.actor);
    if err then return err; end
    return ('watching the height for %d s: walk about, up and down a slope, onto and off a rock'):format(seconds or 5);
end

---Watches the emote's lift (model+0x7F0 and +0x7E8, modules/jump/hop) while /jump motion plays: which
---code writes them, and where small copies into them come from. Stand still for it.
function M.liftWatch(seconds)
    if W then return 'already watching'; end
    local r, why = M.locate();
    if not r then return why; end
    local err = M.watchStart({
        { addr = r.actor + 0x7F0, label = "model+0x7F0 (the emote's lift)" },
        { addr = r.actor + 0x7E8, label = 'model+0x7E8 (rises with it)' },
    }, seconds, r.actor);
    if err then return err; end
    M.gameCommand('/jump motion');
    return ("watching the emote's lift for %d s: stand still"):format(seconds);
end

---Each point of the frame: hits since the last point belong to the stretch before it.
function M.watchFrame(phase)
    if not W then return; end
    drain();
    W.phase = ({ begin = 'scene', ['end'] = 'after-scene', present = 'logic' })[phase] or phase;
    if M.now() > W.untilT then M.watchStop('time'); return; end
    if M.playerIndex() == nil then M.watchStop('no character'); end
end

function M.event(phase)
    if phase == 'begin' and bonesAsk then
        bonesAsk = nil;
        local ok, err = pcall(bonesStart);
        if not ok then M.say('bones: ' .. tostring(err)); BR = nil; end
    elseif phase == 'begin' and BR then
        local ok, err = pcall(bonesFrame);
        if not ok then M.say('bones: ' .. tostring(err)); BR = nil; end
    end
    if phase == 'begin' and moAsk then
        moAsk = nil;
        local ok, err = pcall(moStart);
        if not ok then M.say('motion: ' .. tostring(err)); MO = nil; end
    elseif phase == 'begin' and MO then
        local ok, err = pcall(moFrame);
        if not ok then M.say('motion: ' .. tostring(err)); MO = nil; end
    end
    if phase == 'begin' and MF then
        local ok, err = pcall(mfFrame);
        if not ok then M.say('motionfind: ' .. tostring(err)); MF = nil; end
    end
    if phase == 'begin' and plAsk then
        plAsk = nil;
        local ok, err = pcall(plStart);
        if not ok then M.say('players: ' .. tostring(err)); PL = nil; end
    elseif phase == 'begin' and PL then
        local ok, err = pcall(plFrame);
        if not ok then M.say('players: ' .. tostring(err)); PL = nil; end
    end
    if phase == 'begin' and hopAsk then
        local ok, err = pcall(hopStart);
        hopAsk = nil;
        if not ok then M.say('hop: ' .. tostring(err)); HP = nil; end
    elseif phase == 'begin' and HP then
        local ok, err = pcall(hopFrame);
        if not ok then M.say('hop: ' .. tostring(err)); HP = nil; end
    end
    if phase == 'begin' and groundAsk then
        groundAsk = nil;
        local ok, err = pcall(runGround);
        if not ok then M.say('ground: ' .. tostring(err)); end
    end
    M.frame(phase);
    M.watchFrame(phase);
end

---xihq off (classic mode): a flatten under way stops, every jump motion changed is put back, and a
---jumptest lift, hold or watch ends. How many motions were put back.
function M.standDown()
    if MF and MF.flatten then MF = nil; end
    test = nil;
    pcall(M.watchStop, 'XIHQ off');
    return M.unflatten();
end

function M.unload()
    test = nil;
    M.watchStop('unload');
    M.unflatten();
end

---/xihq jumptest ...
-- Tests that write the character's position or the motion data: only on an XI: Forever Offline world.
local WRITES = { lift = true, hold = true, drop = true, ['goto'] = true, hop = true, flatten = true };

function M.command(args)
    local sub = (args[3] or ''):lower();
    if WRITES[sub] then
        local here, whyNot = require('lib.xifoworld').check();
        if not here then return ('not here: %s'):format(whyNot); end
    end
    local n1, n2 = tonumber(args[4] or ''), tonumber(args[5] or '');
    if sub == '' or sub == 'find' then return M.find(); end
    if sub == 'lift' or sub == 'hold' then return M.start(sub, n1, n2); end
    if sub == 'drop' then return M.drop(); end
    if sub == 'goto' then return M.moveTo(n1, n2, tonumber(args[6] or '')); end
    if sub == 'watch' then return M.watch(n1 or 5); end
    if sub == 'liftwatch' then return M.liftWatch(n1 or 3); end
    if sub == 'motion' then return M.motion(); end
    if sub == 'players' then return M.players(); end
    if sub == 'motionfind' then return M.motionFind(); end
    if sub == 'flatten' then return M.motionFind(nil, nil, true); end
    if sub == 'unflatten' then return ('put back %d jump motions'):format(M.unflatten()); end
    if sub == 'ground' then return M.ground(); end
    if sub == 'bones' then return M.bones(); end
    if sub == 'hop' then
        local a, b = (args[4] or ''):lower(), (args[5] or ''):lower();
        return M.hop(a ~= '' and a or nil, b ~= '' and b or nil);
    end
    if sub == 'stop' then test = nil; M.watchStop('asked'); return 'stopped'; end
    return 'Usage: /xihq jumptest [tune ...|find|lift y|hold y s|drop|goto x y h|watch s|ground|bones|hop [off|live]|liftwatch s|motion|players|motionfind|flatten|unflatten|stop]';
end

return M;
