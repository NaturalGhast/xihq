--[[
* XIHQ - the Friend List, read from PlayOnline's own copy of it in memory (polcore.dll): nothing is called and
* nothing is drawn by the game. What a friend is doing (job, level, area, race, nation) comes from the search
* server, a search for their name, as the game's own player search gets it.
*
* Worked out from the game's code (memory dumps, 2026-12-09) and checked with friends online and off:
*   - FFXiMain reaches PlayOnline's friend list through a stub, `A1 <table> FF A0 9C 02 00 00` (SIG): the table
*     is polcore's, its +0x29C the getter, cdecl get(i, dst) for i < 200: a lock, then 0xB0 bytes copied from a
*     static array. The getter's own code names the array (+0x27: `81 C1 <array>`); other code there: nothing
*     is read.
*   - A record (0xB0): +0x08 u32 state (bits 13-15 a presence, bit 16 a character is known, bits 17-19 which
*     sub-record), +0x0C, +0x18 + 16k sub-records (+0x02 u16 kind: 1 playing this game; +0x08 u32 the
*     character's id), +0x98 bit 0 the entry is used, >> 1 the account, +0xA0 the name (16).
*   - Online: the character's sub-record, kind 1 with an id (a friend logged out keeps the bit, not the id).
*     XI Forever's profile server sends presence only: the in-game part PlayOnline keeps beside it (FFXiMain's
*     list reads job and area there) stays empty, hence the search.
* Presence updates land in the array by themselves, so reading it twice a second keeps the tab current; each
* online friend is searched for once a minute at most, one search at a time.
--]]

local bit = require('bit');

local M = {};

M.SIG = 'A1????????FFA09C020000';
M.MAX, M.SIZE = 200, 0xB0;
M.LOOK = 60;       -- seconds between searches for one friend
M.EVERY = 0.5;      -- seconds between reads

-- Seams (tests replace them): the game's memory.
M.find = function (sig) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0); end
M.r8 = function (a) return ashita.memory.read_uint8(a); end
M.r16 = function (a) return ashita.memory.read_uint16(a); end
M.r32 = function (a) return ashita.memory.read_uint32(a); end
M.rstr = function (a, n) return ashita.memory.read_string(a, n); end
M.now = function () return os.clock(); end

M.at = nil;   -- { arr } once found; false when not (looked for once)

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
    local arr = M.r32(fn + 0x29);
    if not arr or arr == 0 then return false; end
    M.at = { arr = arr };
    return M.at;
end

local function cstr(s) return (tostring(s or ''):gsub('%z.*$', '')); end

---One entry from the game's memory, or nil when unused: slot, name, account, presence, online, charid.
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
        presence = bit.band(bit.rshift(st, 13), 7),
        online = false,
    };
    if bit.band(st, 0x10000) ~= 0 then
        local sub = a + 0x18 + bit.band(bit.rshift(st, 17), 7) * 16;
        local id = M.r32(sub + 8) or 0;
        if M.r16(sub + 2) == 1 and id ~= 0 then e.online, e.charid = true, id; end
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
    if c.list then
        for _, e in ipairs(c.list) do M.merge(e); end
        pcall(M.lookups, c.list);
    end
    return c.list;
end

-- ---------------------------------------------------------------- what they're doing: the search server

M.info = {};       -- [name, lower case] = { at, busy, entry (a search answer's) }
M.asking = nil;    -- the name searched for now
M.search = function (name, done)
    local social = require('modules.ui.social');
    local c = social.defaults();
    c.name = name;
    social.send(social.searchBody(c, 0), social.readSearch, done, 'friend ' .. name);
end

local FIELDS = { 'mjob', 'sjob', 'mlvl', 'slvl', 'zone', 'race', 'nation', 'rank', 'anon', 'flags' };

---A friend's entry with what the search said about them (online only).
function M.merge(e)
    local i = M.info[e.name:lower()];
    if not e.online or not i or not i.entry then return e; end
    for _, k in ipairs(FIELDS) do e[k] = i.entry[k]; end
    return e;
end

---Searches for one online friend not seen for M.LOOK seconds (one at a time).
function M.lookups(list)
    if M.asking then return; end
    local t = M.now();
    for _, e in ipairs(list or {}) do
        local key = e.name:lower();
        local i = M.info[key];
        if e.online and (not i or not i.at or t < i.at or t - i.at >= M.LOOK) then
            M.info[key] = { at = t, entry = i and i.entry };
            M.asking = key;
            M.search(e.name, function (out)
                M.asking = nil;
                local found;
                for _, it in ipairs(out and out.items or {}) do
                    if tostring(it.name):lower() == key then found = it; end
                end
                M.info[key].entry = found or M.info[key].entry;
            end);
            return;
        end
    end
end

function M.online(e) return e.online == true; end

---Sorted and filtered for the tab: f = { text, online, order ('name', 'status', 'job', 'area'), desc }.
function M.view(list, f, zoneName)
    f = f or {};
    local text = tostring(f.text or ''):lower();
    local out = {};
    for _, e in ipairs(list or {}) do
        local keep = true;
        if text ~= '' and not e.name:lower():find(text, 1, true) then keep = false; end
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
