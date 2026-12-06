--[[
* xifui - /xifui jumptest: research for a jump. FFXI has none: every frame the game keeps the character
* on the ground, and the edges of ledges are walls. Before xifui can lift the character off the ground
* and carry it over an edge, it has to know where the game keeps the character's height and which of the
* game's code puts it back on the ground. These tests find that out; none of them is a jump yet.
*
*   /xifui jumptest            where the height is kept (the entity, and each copy in the model)
*   /xifui jumptest lift [y]   lifts the character y yalms once, then logs every frame for a few seconds
*                              which copies the game puts back, and when (does it snap only when moving?)
*   /xifui jumptest hold [y] [s]  holds the character y yalms up for s seconds while you walk about
*                              (does walking still work up there, do the ledge walls still stop you?)
*   /xifui jumptest drop       puts the character back at the height it had before lift/hold
*   /xifui jumptest watch [s]  for s seconds, the processor reports each piece of game code that writes the
*                              character's height or x (its debug registers, on this thread only); the log
*                              lists them by address in FFXiMain.dll, to be read in the dump
*
* Everything goes to Ashita\logs\xifui-debug.log. The height is only written where it sits between that
* same model's x and y (the model keeps its position as x, height, y), never at a place picked because
* its value looks like the height.
*
* The game keeps height growing downwards: up is a smaller number.
--]]

local debug = require('lib.debug');
local okFfi, ffi = pcall(require, 'ffi');
if okFfi then
    pcall(ffi.cdef, [[
        void* VirtualAlloc(void* addr, size_t size, uint32_t type, uint32_t protect);
        int VirtualFree(void* addr, size_t size, uint32_t type);
        void* GetModuleHandleA(const char* name);
        void* AddVectoredExceptionHandler(uint32_t first, void* handler);
        uint32_t RemoveVectoredExceptionHandler(void* handle);
    ]]);
end

local M = {};

local ACTOR_SPAN = 0xC00;   -- how much of the model is searched for position copies
local ENTITY_SPAN = 0x100;
local TOL_XY, TOL_H = 0.01, 0.05;

-- Seams for tests.
M.readFloat = function (a) return ashita.memory.read_float(a); end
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

---/xifui jumptest goto x y h: puts the character there (h a little above the floor; a step lands it).
function M.moveTo(x, y, h)
    if not (x and y and h) then return 'Usage: /xifui jumptest goto x y height (as /xifui jumptest shows them)'; end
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
function M.packet_out(e)
    if not (test or M.watching()) or e.id ~= 0x015 then return; end
    local d = e.data_modified or e.data;
    if not d or #d < 0x10 then return; end
    local x, h, y = struct.unpack('fff', d, 0x05);
    debug.log('jumptest: sent position x %.3f height %.3f y %.3f', x, h, y);
end

-- ---------------------------------------------------------------- watch (debug registers)
--[[
A vectored exception handler of a few bytes, and a stub that runs "ud2". The stub's fault reaches the
handler, which puts the four watch addresses and their switches (Dr0-3, Dr7) into the thread's context:
the only way a thread can set its own debug registers. From then on each write to a watched address
raises a single-step trap after the writing instruction; the handler notes where (Eip) and which (Dr6)
in a ring of 1024 and carries on. Disarming runs the stub again with Dr7 = 0.
--]]
local RING = 1024;
local DATA, TRIGGER = 0x200, 0x100;   -- offsets in the block
local function le(v) v = bit.tobit(v); return string.char(bit.band(v, 0xFF), bit.band(bit.rshift(v, 8), 0xFF),
    bit.band(bit.rshift(v, 16), 0xFF), bit.band(bit.rshift(v, 24), 0xFF)); end
local function hex(s) return (s:gsub('%x%x', function (c) return string.char(tonumber(c, 16)); end)); end

---The handler's bytes for a block at p (data at p+DATA: Dr0-3, Dr7, count, ring at +0x40).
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
    emit(hex('3D1D0000C0'));                    -- cmp eax, C000001D      ; illegal instruction (ud2)
    jcc('74', 'ill');                           -- je ILL
    emit(hex('3D04000080'));                    -- cmp eax, 80000004      ; single step
    jcc('74', 'ss');                            -- je SS
    label('pass');
    emit(hex('31C0'));                          -- xor eax, eax           ; continue search
    emit(hex('C20400'));                        -- ret 4
    label('ill');
    emit(hex('81790C') .. le(p + TRIGGER));     -- cmp [ecx+0C], trigger  ; ExceptionAddress
    jcc('75', 'pass');                          -- jne PASS
    for i, ctx in ipairs({ 0x04, 0x08, 0x0C, 0x10, 0x18 }) do
        emit(hex('A1') .. le(D + (i - 1) * 4)); -- mov eax, [D+..]
        emit(hex('8942') .. string.char(ctx));  -- mov [edx+ctx], eax     ; Dr0-3, Dr7
    end
    emit(hex('C7421400000000'));                -- mov dword [edx+14], 0  ; Dr6
    emit(hex('810A10000100'));                  -- or dword [edx], 10010  ; CONTEXT_DEBUG_REGISTERS
    emit(hex('8382B800000002'));                -- add dword [edx+B8], 2  ; Eip past ud2
    emit(hex('B8FFFFFFFF'));                    -- mov eax, -1            ; continue execution
    emit(hex('C20400'));                        -- ret 4
    label('ss');
    emit(hex('833D') .. le(D + 0x10) .. hex('00'));   -- cmp dword [Dr7 wanted], 0 ; armed?
    jcc('74', 'pass');                          -- je PASS
    emit(hex('8B4A14'));                        -- mov ecx, [edx+14]      ; Dr6
    emit(hex('56'));                            -- push esi
    emit(hex('8B35') .. le(D + 0x14));          -- mov esi, [count]
    emit(hex('81E6') .. le(RING - 1));          -- and esi, RING-1
    emit(hex('C1E603'));                        -- shl esi, 3
    emit(hex('81C6') .. le(D + 0x40));          -- add esi, ring
    emit(hex('8B82B8000000'));                  -- mov eax, [edx+B8]      ; Eip
    emit(hex('8906'));                          -- mov [esi], eax
    emit(hex('894E04'));                        -- mov [esi+4], ecx
    emit(hex('5E'));                            -- pop esi
    emit(hex('FF05') .. le(D + 0x14));          -- inc dword [count]
    emit(hex('C7421400000000'));                -- mov dword [edx+14], 0
    emit(hex('B8FFFFFFFF'));                    -- mov eax, -1
    emit(hex('C20400'));                        -- ret 4
    local code = table.concat(c);
    for _, f in ipairs(fix) do
        local d = labels[f.to] - (f.at + 1);
        assert(d >= -128 and d <= 127, 'short jump out of range');
        code = code:sub(1, f.at) .. string.char(bit.band(d, 0xFF)) .. code:sub(f.at + 2);
    end
    assert(#code < TRIGGER, 'handler too long');
    return code, labels;
end

local W;   -- { block, handle, trigger, untilT, base, labels, last, hits, order, phaseOf }

local function poke32(a, v) ffi.cast('uint32_t*', a)[0] = bit.tobit(v); end
local function peek32(a) return tonumber(ffi.cast('uint32_t*', a)[0]) % 0x100000000; end

function M.watching() return W ~= nil; end

---Watches up to four addresses: list of { addr, label }.
function M.watchStart(list, seconds)
    if W then return 'already watching'; end
    if not okFfi then return 'no ffi'; end
    local block = ffi.C.VirtualAlloc(nil, 0x3000, 0x3000, 0x40);
    if block == nil then return 'VirtualAlloc failed'; end
    local p = tonumber(ffi.cast('uint32_t', block));
    local code = M.handlerCode(p);
    ffi.copy(ffi.cast('void*', p), code, #code);
    ffi.copy(ffi.cast('void*', p + TRIGGER), hex('0F0BC3'), 3);   -- ud2 / ret
    local dr7 = 0;
    for i, w in ipairs(list) do
        poke32(p + DATA + (i - 1) * 4, w.addr);
        -- enable locally, break on write, 4 bytes
        dr7 = bit.bor(dr7, bit.lshift(1, (i - 1) * 2), bit.lshift(0xD, 16 + (i - 1) * 4));
    end
    poke32(p + DATA + 0x10, dr7);
    local handle = ffi.C.AddVectoredExceptionHandler(1, ffi.cast('void*', p));
    if handle == nil then ffi.C.VirtualFree(block, 0, 0x8000); return 'AddVectoredExceptionHandler failed'; end
    W = { block = block, p = p, handle = handle, trigger = ffi.cast('void(*)(void)', p + TRIGGER),
        untilT = M.now() + (seconds or 5), base = M.moduleBase(), labels = list, last = 0, hits = {}, order = {},
        phase = 'logic', total = 0 };
    W.trigger();   -- arms the debug registers of this thread
    debug.log('jumptest watch: armed for %ds, module base 0x%X, dr7 0x%X', seconds or 5, W.base, dr7);
    for i, w in ipairs(list) do debug.log('jumptest watch: DR%d = 0x%X %s', i - 1, w.addr, w.label); end
    return nil;
end

local function drain()
    local count = peek32(W.p + DATA + 0x14);
    local from = math.max(W.last, count - RING);
    if from > W.last then debug.log('jumptest watch: %d hits lost (ring full)', from - W.last); end
    for n = from, count - 1 do
        local e = W.p + DATA + 0x40 + (n % RING) * 8;
        local eip, dr6 = peek32(e), peek32(e + 4);
        local which = {};
        for i = 0, 3 do if bit.band(dr6, bit.lshift(1, i)) ~= 0 then which[#which + 1] = 'DR' .. i; end end
        local rva = eip - W.base;
        local key = (rva >= 0 and rva < 0x1000000) and ('FFXiMain+%06X'):format(rva) or ('%08X'):format(eip);
        key = key .. ' ' .. (#which > 0 and table.concat(which, ',') or ('dr6=%X'):format(dr6)) .. ' ' .. W.phase;
        if not W.hits[key] then W.hits[key] = 0; W.order[#W.order + 1] = key; end
        W.hits[key] = W.hits[key] + 1;
    end
    W.total = W.total + (count - W.last);
    W.last = count;
end

function M.watchStop(why)
    if not W then return; end
    poke32(W.p + DATA + 0x10, 0);
    for i = 0, 3 do poke32(W.p + DATA + i * 4, 0); end
    W.trigger();   -- Dr7 = 0: nothing watched any more
    drain();
    ffi.C.RemoveVectoredExceptionHandler(W.handle);
    -- The block is left allocated (a few KB): a trap already on its way could still come through it.
    debug.log('jumptest watch: stopped (%s), %d writes', why or 'done', W.total);
    for _, k in ipairs(W.order) do debug.log('jumptest watch: %6d  %s', W.hits[k], k); end
    W = nil;
end

---Watches the character's height and x (entity and model) for some seconds.
function M.watch(seconds)
    local r, why = M.locate();
    if not r then return why; end
    local list = {};
    if r.entity then
        list[#list + 1] = { addr = r.entity + r.entityOff, label = 'entity height' };
        list[#list + 1] = { addr = r.entity + r.entityOff - 4, label = 'entity x' };
    end
    if #r.actorOffs > 0 then
        local o = r.actorOffs[1];
        list[#list + 1] = { addr = r.actor + o, label = ('model height +0x%03X'):format(o) };
        list[#list + 1] = { addr = r.actor + o - 4, label = ('model x +0x%03X'):format(o - 4) };
    end
    if #list == 0 then return 'no height copies found to watch'; end
    local err = M.watchStart(list, seconds);
    if err then return err; end
    return ('watching %d places for %d s: walk about, up and down a slope, into a wall and a ledge'):format(#list, seconds or 5);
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
    M.frame(phase);
    M.watchFrame(phase);
end

function M.unload()
    test = nil;
    M.watchStop('unload');
end

---/xifui jumptest ...
function M.command(args)
    local sub = (args[3] or ''):lower();
    local n1, n2 = tonumber(args[4] or ''), tonumber(args[5] or '');
    if sub == '' or sub == 'find' then return M.find(); end
    if sub == 'lift' or sub == 'hold' then return M.start(sub, n1, n2); end
    if sub == 'drop' then return M.drop(); end
    if sub == 'goto' then return M.moveTo(n1, n2, tonumber(args[6] or '')); end
    if sub == 'watch' then return M.watch(n1 or 5); end
    if sub == 'stop' then test = nil; M.watchStop('asked'); return 'stopped'; end
    return 'Usage: /xifui jumptest [find|lift y|hold y s|drop|goto x y h|watch s|stop]';
end

return M;
