--[[
* XIHQ - the Friend List, read from PlayOnline's own copy of it in memory (polcore.dll). Nothing is called and
* nothing is drawn by the game: XIHQ only reads.
*
* Worked out from the game's code (memory dumps, 2026-12-09):
*   - FFXiMain reaches PlayOnline's friend list through a stub, `A1 <table> FF A0 9C 02 00 00` (SIG): the table
*     is polcore's, its +0x29C the getter, cdecl get(i, dst) for i < 200: a lock, then 0xB0 bytes copied from a
*     static array. The getter's own code names the array (+0x27: `81 C1 <array>`); the next getter's (+0x129:
*     `8B 97 <extra>`) the second array, 0x84 bytes each, the in-game part (FFXiMain's menu reads it at +0xB0
*     of the record it builds). Both are read from the code, never guessed; other bytes there: nothing is read.
*   - A record (0xB0): +0x08 u32 state: bits 13-15 presence (FFXiMain's icons 0-4), bit 16 a character is known,
*     bits 17-19 its sub-record; +0x0C bits 1-10 the world; +0x18 + 16k sub-records (+2 u16 kind, 1 = in this
*     game; +4 u32; +6 byte the world); +0x98 bit 0 the entry is used, >> 1 the account; +0xA0 the name it was
*     registered as (16).
*   - The extra (0x84): +0x00 flags (bit 0: the character name is there); +0x04 the character's name (0x18);
*     +0x1C nation; +0x1D race (1-8); +0x20 main job, +0x21 sub job, +0x22 main level, +0x23 sub level;
*     +0x28 u16 zone; +0x30 u16 flags (0x4000 anonymous).
* Confirmed in the game: the arrays, names, accounts, presence updates. Not yet seen with a friend online: the
* extra's offsets and which presence is online (taken from FFXiMain's own list code: its sorts, filter and icons).
* The list is PlayOnline's: it comes at login and its presence updates arrive by themselves (an entry's state
* changes in place), so reading it twice a second keeps the tab current.
--]]

local bit = require('bit');

local M = {};

M.SIG = 'A1????????FFA09C020000';
M.MAX, M.SIZE, M.XSIZE = 200, 0xB0, 0x84;
M.EVERY = 0.5;      -- seconds between reads

-- Seams (tests replace them): the game's memory.
M.find = function (sig) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0); end
M.r8 = function (a) return ashita.memory.read_uint8(a); end
M.r16 = function (a) return ashita.memory.read_uint16(a); end
M.r32 = function (a) return ashita.memory.read_uint32(a); end
M.rstr = function (a, n) return ashita.memory.read_string(a, n); end
M.now = function () return os.clock(); end

M.at = nil;   -- { arr, extra } once found; false when not (looked for once)

---Where PlayOnline keeps the list, from its getter's code; false when the code isn't what was worked out.
function M.locate()
    if M.at ~= nil then return M.at; end
    M.at = false;
    local ok, stub = pcall(M.find, M.SIG);
    if not ok or not stub or stub == 0 then return false; end
    local okT, tbl = pcall(function () return M.r32(M.r32(stub + 1)); end);
    if not okT or not tbl or tbl == 0 then return false; end
    local fn = M.r32(tbl + 0x29C);
    if not fn or fn == 0 then return false; end
    if M.r8(fn + 0x27) ~= 0x81 or M.r8(fn + 0x28) ~= 0xC1 then return false; end
    if M.r8(fn + 0x129) ~= 0x8B or M.r8(fn + 0x12A) ~= 0x97 then return false; end
    local arr, extra = M.r32(fn + 0x29), M.r32(fn + 0x12B);
    if not arr or arr == 0 or not extra or extra == 0 then return false; end
    M.at = { arr = arr, extra = extra };
    return M.at;
end

local function cstr(s) return (tostring(s or ''):gsub('%z.*$', '')); end

-- Presence (the record's bits 13-15), as FFXiMain's list picks its icon from it.
M.PRESENCE = { [0] = 'unknown', 'offline', 'online', 'away', 'playing' };

---One entry from the game's memory, or nil when unused. Fields: slot, name, account, presence, world, char,
---and when in this game: nation, race, mjob, sjob, mlvl, slvl, zone, anon.
function M.readSlot(at, i)
    local a = at.arr + i * M.SIZE;
    local used = M.r32(a + 0x98);
    if not used or bit.band(used, 1) == 0 then return nil; end
    local hi = M.r32(a + 0x9C) or 0;
    local st = M.r32(a + 0x08) or 0;
    local e = {
        slot = i,
        name = cstr(M.rstr(a + 0xA0, 16)),
        account = bit.rshift(used, 1) + bit.band(hi, 0xFFF) * 0x80000000,
        state = st,
        presence = bit.band(bit.rshift(st, 13), 7),
        world = bit.band(bit.rshift(M.r32(a + 0x0C) or 0, 1), 0x3FF),
    };
    if bit.band(st, 0x10000) ~= 0 then
        local sub = a + 0x18 + bit.band(bit.rshift(st, 17), 7) * 16;
        e.kind = M.r16(sub + 2);
        e.world = M.r8(sub + 6) or e.world;
    end
    local x = at.extra + i * M.XSIZE;
    local xf = M.r32(x) or 0;
    if bit.band(xf, 1) ~= 0 then
        e.char = cstr(M.rstr(x + 4, 0x18));
        e.nation = M.r8(x + 0x1C);
        e.race = M.r8(x + 0x1D);
        e.mjob, e.sjob = M.r8(x + 0x20), M.r8(x + 0x21);
        e.mlvl, e.slvl = M.r8(x + 0x22), M.r8(x + 0x23);
        e.zone = M.r16(x + 0x28);
        e.anon = bit.band(M.r16(x + 0x30) or 0, 0x4000) ~= 0;
    end
    return e;
end

---The list now: { entries }, in the game's slot order.
function M.readAll()
    local at = M.locate();
    if not at then return nil; end
    local out = {};
    for i = 0, M.MAX - 1 do
        local ok, e = pcall(M.readSlot, at, i);
        if ok and e and e.name ~= '' then out[#out + 1] = e; end
    end
    return out;
end

M.cache = { at = nil, list = nil };

---The list, read again at most twice a second; nil when XIHQ can't find it.
function M.list()
    local t = M.now();
    local c = M.cache;
    if c.at and t >= c.at and t - c.at < M.EVERY then return c.list; end
    c.at, c.list = t, M.readAll();
    return c.list;
end

---Online: PlayOnline says so (FFXiMain counts these presences as on).
function M.online(e) return e.presence == 2 or e.presence == 3 or e.presence == 4; end

---Sorted and filtered for the tab: f = { text, online, order ('name', 'status', 'job', 'area'), desc }.
function M.view(list, f, zoneName)
    f = f or {};
    local text = tostring(f.text or ''):lower();
    local out = {};
    for _, e in ipairs(list or {}) do
        local keep = true;
        if text ~= '' and not e.name:lower():find(text, 1, true) and not (e.char or ''):lower():find(text, 1, true) then keep = false; end
        if f.online and not M.online(e) then keep = false; end
        if keep then out[#out + 1] = e; end
    end
    local order = f.order or 'status';
    local function key(e)
        if order == 'job' then return (e.mjob or 0) * 1000 + (e.mlvl or 0); end
        if order == 'area' then return zoneName and zoneName(e.zone) or tostring(e.zone or ''); end
        if order == 'status' then return M.online(e) and 0 or 1; end
        return e.name:lower();
    end
    table.sort(out, function (a, b)
        local ka, kb = key(a), key(b);
        if ka ~= kb then
            if type(ka) ~= type(kb) then ka, kb = tostring(ka), tostring(kb); end
            if f.desc then return ka > kb; end
            return ka < kb;
        end
        return a.name:lower() < b.name:lower();
    end);
    return out;
end

return M;
