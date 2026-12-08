--[[
* XIHQ - what an event's choice says, read from the game itself: the running event's byte code (to find
* the message its choice shows) and the zone's dialogue file (the message's text).
*
* The event engine: each entity running an event has an XiEvent (IEntity:GetEventPointer). Its layout and
* the query opcode come from atom0s's XiEvents ("Event VM Structures.md", "OpCodes/0x0024.md"):
*   +0x1C References (u32 table; a 0x8000 | n operand reads entry n)   +0x20 EventData (the byte code)
*   +0x256 ExecPointer (u16, index into EventData)
*   +0x25C ExtData[0], +0x260 ExtData[1]: the event's extended data, WorkLocal u32[80] first. [0] is a copy
*          kept as it started; [1] is the one the running event changes (its work, its mask, a message's
*          numbers and zone names: a home point's lists), so that is the one read, as the game's own
*          getworkofs does. +0x264 is a counter of [1]'s changes, not a pointer.
*   0x24 msg:u16 cursor:u16 mask:u16 opens a choice; 0x25 waits on it.
*
* The dialogue file: zone z's English table is file 6420 + z (85591 + z - 256 from zone 256). First dword
* in the clear, the rest XOR 0x80: a u32 offset table (count = first offset / 4, offsets from byte 4),
* then the strings. A choice's string is its question, 0B, then its options ended by 07 (GordianXI notes,
* restated; the code is our own).
--]]

local M = {};

local okEnc, enc = pcall(require, 'lib.encoding');

-- Seams for tests.
M.mem = function () return ashita.memory; end
M.readFile = function (id)
    local ok, path = pcall(function () return AshitaCore:GetResourceManager():GetFilePath(id); end);
    if not ok or not path or path == '' then return nil; end
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local s = f:read('*a');
    f:close();
    return s;
end
M.toUtf8 = function (s) return okEnc and enc.sjis_to_utf8(s) or s; end

---Full-width letters, digits and signs (U+FF01-FF5E, as in a message's "(Windurst Woods)"), the full-width
---space and "・" in plain forms: XIHQ's fonts have no glyphs for them (lib/xichars.fold).
M.ascii = function (s) return require('lib.xichars').fold(s); end

M.params = {};   -- the number parameters of the event that started last (S2C 0x034)

M.actor = nil;   -- the event's NPC as its start packet (0x032/0x033/0x034) names it: id, index, name, seen
-- Seams: whether idx holds server id id in the world; an entity's name.
M.inWorld = function (idx, id)
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    return ent:GetRawEntity(idx) ~= nil and (tonumber(ent:GetRenderFlags0(idx)) or 0) ~= 0
        and tonumber(ent:GetServerId(idx)) == id;
end
M.entityName = function (idx) return AshitaCore:GetMemoryManager():GetEntity():GetName(idx); end

---The NPC that started the running event at idx, when it was in the world then: its server id and name.
---nil for another index, or one never in the world (an event's own entity: nothing to watch).
function M.startedBy(idx)
    local a = M.actor;
    if a and a.seen and a.index == idx then return a.id, a.name; end
    return nil;
end

---packet_in: keeps the number parameters an event starts with (its text's 0A n numbers).
M.updated = nil;   -- the last event update's numbers (S2C 0x05C, u32[8] from 0x04): for /xihq debug

---An event's four 16-byte strings from at (0-based in data): each printable text, then NULs, or nil when a
---block isn't that (then none is kept: a wrong name is worse than the game's menu).
local function strings(data, at)
    local out = {};
    for n = 0, 3 do
        local b = data:sub(at + 16 * n + 1, at + 16 * n + 16);
        if #b < 16 then return nil; end
        local t, rest = b:match('^([\32-\126]*)(.*)$');
        if not rest:match('^%z*$') then return nil; end
        out[n] = t ~= '' and t or nil;
    end
    return out;
end

local function u32le(data, at)   -- at: 0-based
    local b1, b2, b3, b4 = data:byte(at + 1, at + 4);
    return b1 + b2 * 0x100 + b3 * 0x10000 + b4 * 0x1000000;
end

-- An event's start: its NPC (UniqueNo at 0x04, ActIndex at idxAt), and whether it stands in the world now.
local function started(data, idxAt)
    local b1, b2 = data:byte(idxAt + 1, idxAt + 2);
    local id, idx = u32le(data, 0x04), b1 + b2 * 0x100;
    local okW, seen = pcall(M.inWorld, idx, id);
    local okN, name = pcall(M.entityName, idx);
    M.actor = { id = id, index = idx, seen = okW and seen == true, name = okN and name or nil };
end

function M.packet_in(e)
    -- an event with strings (0x033: UniqueNo, ActIndex, EventNum, EventPara, Mode, String[4][16] at 0x10,
    -- Data[8] at 0x50), and their update (0x05D: num[8] at 0x04, then the strings at 0x24)
    if e.id == 0x033 and e.data and #e.data >= 0x70 then
        M.strings = strings(e.data, 0x10) or {};
        local p = {};
        for i = 0, 7 do p[i] = u32le(e.data, 0x50 + i * 4); end
        M.params = p;
        started(e.data, 0x08);
        return;
    end
    if e.id == 0x05D and e.data and #e.data >= 0x64 then
        M.strings = strings(e.data, 0x24) or {};
        return;
    end
    if e.id == 0x032 then
        M.strings = {};
        if e.data and #e.data >= 0x0A then started(e.data, 0x08); end
        return;
    end
    if e.id == 0x05C and e.data and #e.data >= 0x24 then
        local u = {};
        for i = 0, 7 do
            local o = 0x04 + i * 4 + 1;
            local b1, b2, b3, b4 = e.data:byte(o, o + 3);
            u[i] = b1 + b2 * 0x100 + b3 * 0x10000 + b4 * 0x1000000;
        end
        M.updated = u;
        return;
    end
    if e.id ~= 0x034 or not e.data or #e.data < 0x28 then return; end
    local p = {};
    for i = 0, 7 do
        local o = 0x08 + i * 4 + 1;
        local b1, b2, b3, b4 = e.data:byte(o, o + 3);
        p[i] = b1 + b2 * 0x100 + b3 * 0x10000 + b4 * 0x1000000;
    end
    M.params = p;
    M.strings = {};
    if #e.data >= 0x2A then started(e.data, 0x28); end
end

-- ---------------------------------------------------------------- the event engine

M.EXT0, M.EXT1 = 0x25C, 0x260;

---The event's work (its extended data): the running copy (ExtData[1]), else the first.
function M.ext(ev, which)
    local mem = M.mem();
    if which then return mem.read_uint32(ev + (which == 0 and M.EXT0 or M.EXT1)); end
    local e = mem.read_uint32(ev + M.EXT1);
    if e == 0 then e = mem.read_uint32(ev + M.EXT0); end
    return e;
end

-- The game's own event variables, as its operand reader (FFXiMain.dll, memory dump 2026-12-07) reads them:
-- 0x1000 + n (n < 0x60), 0x1100 + n (n < 0x40) and 0x1700 + n (n < 0x20) are u32 tables of their own; the
-- reader's instructions hold each table's address (+0x18, +0x4C, +0x80 from VARS_SIG's start).
M.VARS_SIG = '3D001100007D2D0500F0FFFF83F8607D0F85C07C0B8B0485????????5EC208005068????????E8????????83C40833C05EC20800'
    .. '3D001200007D2D0500EFFFFF83F8407D0F85C07C0B8B0485????????5EC208005068????????E8????????83C40833C05EC20800'
    .. '3D001800007D2D0500E9FFFF83F8207D0F85C07C0B8B0485????????';
M.VARS = { { 0x1000, 0x60, 0x18 }, { 0x1100, 0x40, 0x4C }, { 0x1700, 0x20, 0x80 } };
M.findVars = function () return ashita.memory.find('FFXiMain.dll', 0, M.VARS_SIG, 0, 0); end
M.vars = nil;   -- { { first, count, table }, ... } once found; false when not
local function vars()
    if M.vars ~= nil then return M.vars; end
    M.vars = false;
    local ok, f = pcall(M.findVars);
    if not ok or not f or f == 0 then return false; end
    local mem, out = M.mem(), {};
    for _, v in ipairs(M.VARS) do
        local t = mem.read_uint32(f + v[3]);
        if not t or t == 0 then return false; end
        out[#out + 1] = { v[1], v[2], t };
    end
    M.vars = out;
    return out;
end

---An operand's value: a reference (0x8000 | n), a local work slot (below 80) or one of the game's event
---variables (above). Nil when it is none of those (the zone's work: its place is not known).
function M.work(ev, v)
    local mem = M.mem();
    if v >= 0x8000 then
        local refs = mem.read_uint32(ev + 0x1C);
        return refs ~= 0 and mem.read_uint32(refs + 4 * (v - 0x8000)) or nil;
    end
    if v < 80 then
        local ext = M.ext(ev);
        return ext ~= 0 and mem.read_uint32(ext + 4 * v) or nil;
    end
    for _, t in ipairs(vars() or {}) do
        if v >= t[1] and v < t[1] + t[2] then return mem.read_uint32(t[3] + 4 * (v - t[1])); end
    end
    return nil;
end

---The choice an event engine is on (its 0x24, or the 0x25 waiting after it): { msg, cursor, mask }.
---Also D4 00 / D4 02 ("open the map and ask", XiEvents 0x00D4): the same choice as 0x24 with the map
---beside it (a home point's favourites), its operands two bytes on, 8 bytes in all.
function M.queryAt(ev)
    local mem = M.mem();
    local code = mem.read_uint32(ev + 0x20);
    if code == 0 then return nil; end
    local exec = mem.read_uint16(ev + 0x256);
    local function at(back, ops)   -- the operands start at ops (from the instruction's start)
        local a = exec - back;
        if a < 0 then return nil; end
        local m, c, k = mem.read_uint16(code + a + ops), mem.read_uint16(code + a + ops + 2), mem.read_uint16(code + a + ops + 4);
        return { msg = M.work(ev, m), cursor = M.work(ev, c) or 0, mask = M.work(ev, k) or 0, ops = { m, c, k }, ev = ev };
    end
    local waits = mem.read_uint8(code + exec) == 0x25;
    -- 0x24: on it, or the 0x25 after it
    if mem.read_uint8(code + exec) == 0x24 then return at(0, 1); end
    if waits and exec >= 7 and mem.read_uint8(code + exec - 7) == 0x24 then return at(7, 1); end
    -- D4 00 / D4 02: on it, or the 0x25 after it
    local function d4(a)
        if a < 0 or mem.read_uint8(code + a) ~= 0xD4 then return false; end
        local sub = mem.read_uint8(code + a + 1);
        return sub == 0x00 or sub == 0x02;
    end
    if d4(exec) then return at(0, 2); end
    if waits and d4(exec - 8) then return at(8, 2); end
    return nil;
end

---For /xihq debug, when a choice can't be read: every event engine with code, and the bytes around
---where it is (the opcode it waits on). A list of lines.
function M.dumpEngines(max)
    local out = {};
    local mem = M.mem();
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    for i = 0, 2303 do
        local ok, ev = pcall(ent.GetEventPointer, ent, i);
        if ok and ev and ev ~= 0 then
            local code = mem.read_uint32(ev + 0x20);
            if code ~= 0 then
                local exec = mem.read_uint16(ev + 0x256);
                local bytes = {};
                for at = math.max(0, exec - 16), exec + 15 do
                    bytes[#bytes + 1] = (at == exec and '[%02X]' or '%02X'):format(mem.read_uint8(code + at));
                end
                out[#out + 1] = ('engine %d (%s) exec %04X: %s'):format(i, tostring(ent:GetName(i)), exec,
                    table.concat(bytes, ' '));
                if #out >= (max or 8) then break; end
            end
        end
    end
    return out;
end

---The event engine's own slot n (WorkLocal, below 80), or nil. which: 0 or 1 for that copy (debug).
function M.workLocal(ev, n, which)
    if not ev or not n or n < 0 or n >= 80 then return nil; end
    local mem = M.mem();
    local ext = M.ext(ev, which);
    return ext ~= 0 and mem.read_uint32(ext + 4 * n) or nil;
end

---Every entity's event engine, to find the one on a choice. Returns the choice and the entity's index.
function M.findQuery()
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    for i = 0, 2303 do
        local ok, ev = pcall(ent.GetEventPointer, ent, i);
        if ok and ev and ev ~= 0 then
            local q = M.queryAt(ev);
            if q then return q, i; end
        end
    end
    return nil;
end

-- ---------------------------------------------------------------- the dialogue file

local tables = {};   -- zone -> file bytes

function M.fileId(zone)
    if zone < 256 then return 6420 + zone; end
    return 85591 + (zone - 256);
end

local function dword(s, at)   -- at: 1-based; XOR 0x80 undone
    local b1, b2, b3, b4 = s:byte(at, at + 3);
    if not b4 then return nil; end
    b1, b2, b3, b4 = bit.bxor(b1, 0x80), bit.bxor(b2, 0x80), bit.bxor(b3, 0x80), bit.bxor(b4, 0x80);
    return b1 + b2 * 0x100 + b3 * 0x10000 + b4 * 0x1000000;
end

---Message id of zone's dialogue table, as its bytes (XOR undone). Nil when it can't be read.
function M.message(zone, id)
    local s = tables[zone];
    if s == nil then
        s = M.readFile(M.fileId(zone)) or false;
        tables[zone] = s;
    end
    if not s then return nil; end
    local first = dword(s, 5);
    if not first then return nil; end
    local count = math.floor(first / 4);
    if id < 0 or id >= count then return nil; end
    local from = dword(s, 5 + id * 4);
    local to = id + 1 < count and dword(s, 5 + (id + 1) * 4) or (#s - 4);
    if not from or not to or to < from then return nil; end
    local raw = s:sub(5 + from, 4 + to);
    local out = {};
    for i = 1, #raw do out[i] = string.char(bit.bxor(raw:byte(i), 0x80)); end
    return table.concat(out);
end

-- ---------------------------------------------------------------- the text

local function isLead(b) return (b >= 0x81 and b <= 0x9F) or (b >= 0xE0 and b <= 0xFC); end

-- 7F codes that take a third byte (or a fourth).
local LONG7F = { [0x34] = 3, [0x35] = 3, [0x36] = 3, [0x38] = 4 };

-- A placeholder XIHQ can't fill is marked in the text (M.UNREAD): a choice whose shown lines have one is
-- left to the game's own menu (M.unread), rather than showing a blank. Found by going through every
-- choice in the zones' dialogue files (149 zones, ~18,500 choices): the named things in M.NAMED are read;
-- other tables' names (01 05 40: Unity objectives), 19 n / 1C n (players' names), 7F 81/94/A0-A2/AB
-- (linkshell, quest, Unity) are not.
-- EF n (icons), 1E n (colours) and 7F 80 / 7F 31 draw nothing in a list and are skipped.
M.UNREAD = '\2';
M.UNREAD_7F = { [0x81] = true, [0x94] = true, [0xA0] = true, [0xA1] = true, [0xA2] = true, [0xAB] = true };

-- A named thing: 01 len <table> then its values, each a byte 8N and N+1 bytes of 7 bits, low first
-- (82 81 80 80 = 1, 82 E2 98 80 = 3170). Which table holds what, from the text around each one in every
-- zone's dialogue file and the ids checked against the server's data:
--   20  an item by id          "Receive a <20 10193>." (cipher of Monberaux), "<8711> x7" (copper voucher)
--   23  an item (its name)     "Obtained: <23>.", "You cannot obtain the <23>.", crafting "Confirm: <23>"
--   24  an item ("a <24>")     "<player> caught <24>!", "A <24 1454>!?" (ranperre goldpiece, by id)
--   25  items (plural)         "<n> <25> have been successfully synergized!", "Purchase <25>."
--   29  n items: n's slot, then the item's: "Deliver <0A 01> <29 1 0> to ..."
--   30  a key item by id       A.M.A.N. vouchers 3170.. (deed voucher, +1 head ...), "The <30 275> jumps" (star seeker)
--   33  a key item             "Obtained key item: <33>.", "Lost key item: <33>."
--   36  a key item ("a <36>")  "<player> obtained <36>!", Abyssea's "Discard which one?" (abyssites)
--   12  a title                "Which title do you return to?", "The title you need is <12>."
--   37  a zone by id           "the watch tower in <37 100>" (West Ronfaure)
--   38  a zone                 a home point's lists
--   35  key items (plural)     "Use how many <35>?" (traverser stones: the server sends key item 1271)
--   81, 83  an objective: a list (literal) and its id (slot), from file 55715 + list: 7 Crystal War
--          quests, 8 WotG missions. "Attempt which objective?": (7, 19) Light in the Darkness, (8, 23)
--          Distorter of Time, as the server's instance entrances send them
--   84  a chocobo's name: the event's string n (not its work) "Retire <84 0>?": the trainer sends the name first
--   86  a chocobo name word    "Choose a word.": file 55474, all 827 of the server's names in that order
--   01 01 01  (no values) the article of the item named next: "Trade for <01> <24>?", a Treasure Casket's
--          "Which item will you obtain?" (<01> <24 n>.): a, an, a pair of, a suit of (the item's own article)
-- Not here, so the game's: 40 (Unity objectives: no Ethereal Junction script, Records of Eminence off),
-- 85 and 87 (a chocobo's sex, a race: never in a choice), 17/18 (weather).
-- A value names a slot of the event's work (the message's numbers, see value below); a table "by id" holds
-- the id itself, as does any value past the work's 80 slots (24's 1454).
M.NAMED = {
    [0x20] = { kind = 'item', form = 'name', byId = true },
    [0x23] = { kind = 'item', form = 'name' },
    [0x24] = { kind = 'item', form = 'singular' },
    [0x25] = { kind = 'item', form = 'plural' },
    [0x29] = { kind = 'item', form = 'count' },
    [0x30] = { kind = 'keyitem', byId = true },
    [0x33] = { kind = 'keyitem' },
    [0x36] = { kind = 'keyitem' },
    [0x12] = { kind = 'title' },
    [0x37] = { kind = 'zone', byId = true },
    [0x38] = { kind = 'zone' },
    [0x35] = { kind = 'keyitems' },
    [0x81] = { kind = 'objective', form = 'list' },
    [0x83] = { kind = 'objective', form = 'list' },
    [0x84] = { kind = 'chocobo', form = 'string' },
    [0x86] = { kind = 'chocoword' },
};

-- An item's article (its resource's Article): the words before its log name.
M.ARTICLES = { [0] = 'a', [1] = 'an', [2] = 'a pair of', [3] = 'a suit of' };
---The article for an item named name, its kind n from the item (nil: by the name's first letter).
function M.article(n, name)
    if n and M.ARTICLES[n] then return M.ARTICLES[n]; end
    return (type(name) == 'string' and name:match('^[AEIOUaeiou]')) and 'an' or 'a';
end

-- ---------------------------------------------------------------- the game's name files (d_msg)

-- "d_msg", u16 at 0x0A: 1 when the rest is XOR 0xFF; header size at 0x18, its index's size at 0x1C (0:
-- fixed entries), an entry's size at 0x20, the count at 0x28. An index holds (offset, length) pairs. An
-- entry: its field count, then (offset, type) pairs from its start; type 0 is a string 28 bytes on.
local dmsgs = {};   -- file id -> parsed, or false

local function u32(s, at, x)   -- at: 1-based
    local b1, b2, b3, b4 = s:byte(at, at + 3);
    if not b4 then return nil; end
    if x then b1, b2, b3, b4 = bit.bxor(b1, 0xFF), bit.bxor(b2, 0xFF), bit.bxor(b3, 0xFF), bit.bxor(b4, 0xFF); end
    return b1 + b2 * 0x100 + b3 * 0x10000 + b4 * 0x1000000;
end

local function dmsgFile(fid)
    local d = dmsgs[fid];
    if d ~= nil then return d or nil; end
    local s = M.readFile(fid);
    d = false;
    if s and s:sub(1, 5) == 'd_msg' and #s >= 0x40 then
        local lo, hi = s:byte(0x0B, 0x0C);
        d = { s = s, x = (lo + hi * 256) == 1, hs = u32(s, 0x19), ts = u32(s, 0x1D), es = u32(s, 0x21),
              n = u32(s, 0x29) };
    end
    dmsgs[fid] = d;
    return d or nil;
end

local function entryAt(d, k)   -- k from 0: the entry's start (1-based) and its end
    if k < 0 or k >= d.n then return nil; end
    if d.es > 0 then
        local at = 1 + d.hs + k * d.es;
        return at, at + d.es - 1;
    end
    local off, len = u32(d.s, 1 + d.hs + 8 * k, d.x), u32(d.s, 5 + d.hs + 8 * k, d.x);
    if not off or not len then return nil; end
    local at = 1 + d.hs + d.ts + off;
    return at, at + len - 1;
end

local function fieldsAt(d, at, stop)
    local nf = u32(d.s, at, d.x);
    if not nf or nf > 32 then return nil; end
    local out = {};
    for f = 1, nf do
        local off, typ = u32(d.s, at + 4 + 8 * (f - 1), d.x), u32(d.s, at + 8 + 8 * (f - 1), d.x);
        if not off or at + off > stop then return nil; end
        if typ == 0 then
            local b = {};
            for p = at + off + 28, stop do
                local c = d.s:byte(p);
                if d.x then c = bit.bxor(c, 0xFF); end
                if c == 0 then break; end
                b[#b + 1] = string.char(c);
            end
            out[f] = M.toUtf8(table.concat(b));
        else
            out[f] = u32(d.s, at + off, d.x);
        end
    end
    return out;
end

---A d_msg file's entry: by its index, or (byId) by its first field. Its fields (numbers and strings), or nil.
function M.dmsgEntry(fid, key, byId)
    local d = dmsgFile(fid);
    if not d or not key then return nil; end
    local k = key;
    if byId then
        if not d.ids then
            d.ids = {};
            for i = 0, d.n - 1 do
                local at = entryAt(d, i);
                local off = at and u32(d.s, at + 4, d.x);
                local id = off and u32(d.s, at + off, d.x);
                if id and d.ids[id] == nil then d.ids[id] = i; end
            end
        end
        k = d.ids[key];
        if not k then return nil; end
    end
    local at, stop = entryAt(d, k);
    if not at or stop > #d.s then return nil; end
    return fieldsAt(d, at, stop);
end

M.FILE_KEYITEMS, M.FILE_CHOCOBO_NAMES, M.FILE_OBJECTIVES = 55695, 55474, 55715;
M.OBJECTIVE_LISTS = { [7] = true, [8] = true };   -- the lists seen in a choice, checked against the server

---A key item's plural ("traverser stones").
function M.keyItemPlural(id)
    local f = M.dmsgEntry(M.FILE_KEYITEMS, id, true);
    return f and type(f[6]) == 'string' and f[6] or nil;
end

---A chocobo name word by its number (the naming menu's).
function M.chocoboWord(n)
    local f = M.dmsgEntry(M.FILE_CHOCOBO_NAMES, n);
    return f and type(f[1]) == 'string' and f[1] or nil;
end

---An objective's name: list 7 (Crystal War quests) or 8 (WotG missions), and its id.
function M.objectiveName(list, id)
    if not M.OBJECTIVE_LISTS[list] then return nil; end
    local f = M.dmsgEntry(M.FILE_OBJECTIVES + list, id, true);
    return f and type(f[2]) == 'string' and f[2] or nil;
end

---The running event's string n (0-3), from the server (S2C 0x033, its updates 0x05D).
M.strings = {};
function M.eventString(n) return M.strings[n]; end

---A named thing's table and values (raw from i, its 01). Nil when the bytes are not that shape.
function M.namedValues(raw, i)
    local len = raw:byte(i + 1);
    if not len or len < 2 or i + 1 + len > #raw then return nil; end
    local tbl, vals = raw:byte(i + 2), {};
    local j, stop = i + 3, i + 1 + len;
    while j <= stop do
        local mode = raw:byte(j);
        if mode < 0x80 or mode > 0x83 then return nil; end
        local nb = mode - 0x80 + 1;
        if j + nb > stop then return nil; end
        local v = 0;
        for k = nb, 1, -1 do v = v * 128 + bit.band(raw:byte(j + k), 0x7F); end
        vals[#vals + 1] = v;
        j = j + 1 + nb;
    end
    return tbl, vals;
end

---A choice's text: { question = text, options = { text, ... } } (UTF-8). ctx: player, npc names and the
---number parameters (params[n]); what is not known is marked M.UNREAD.
function M.decodeQuery(raw, ctx)
    ctx = ctx or {};
    local params = ctx.params or {};
    -- a message's number n: the event's work slot base + n. Seen in game: a home point's lists keep their
    -- names and numbers from slot 37 on ("Current region": 38 = 240 Port Windurst, 39 = 2, its Home
    -- Point #), so M.decodeBest tries 37 first; base 0 (the slot itself, else the parameter) otherwise.
    local base = ctx.base or 0;
    ctx.zonesFound, ctx.zonesMissed, ctx.namesFound, ctx.numbersSet = 0, 0, 0, 0;
    local function value(n)
        if base + n >= 80 then return nil; end
        local w = ctx.work and ctx.work(base + n);
        if w ~= nil then return w; end
        return base == 0 and params[n] or nil;
    end
    local parts, buf = {}, {};
    local cur = {};          -- the text being built (a list of strings, UTF-8)
    local question, options = nil, {};
    local pick;              -- a selector's choice for the next [a/b] list
    local articleAt;         -- where the next item's article goes (01 01 01), in cur
    local items, rowItem = {}, nil;   -- each option's item (its id: the first one it names), for its tooltip
    local function flushSjis()
        if #buf > 0 then cur[#cur + 1] = M.ascii(M.toUtf8(table.concat(buf))); buf = {}; end
    end
    local function lit(t) flushSjis(); cur[#cur + 1] = t; end
    local function finish()
        flushSjis();
        local t = table.concat(cur);
        cur = {};
        t = t:gsub('\1(%d+)\1([^%[]-)%[([^%]]*)%]', function (n, before, list)
            local alts = {};
            for a in (list .. '/'):gmatch('([^/]*)/') do alts[#alts + 1] = a; end
            return before .. (alts[(tonumber(n) or 0) + 1] or alts[#alts] or '');
        end);
        t = t:gsub('\1%d+\1', ''):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '');
        return t;
    end
    local i, n = 1, #raw;
    while i <= n do
        local b = raw:byte(i);
        local nx = raw:byte(i + 1);
        if b == 0x00 then
            break;
        elseif b == 0x0B then
            question = finish();
            rowItem = nil;
            i = i + 1;
        elseif b == 0x07 then
            if question then
                local t = finish();
                if t ~= '' then options[#options + 1] = t; items[#options] = rowItem; end
                rowItem = nil;
            else
                lit(' ');
            end
            i = i + 1;
        elseif b == 0x08 then lit(ctx.player or ''); i = i + 1;
        elseif b == 0x09 then lit(ctx.npc or ''); i = i + 1;
        elseif (b == 0x0A or b == 0x12) and nx then
            local v = value(nx);
            if v and v ~= 0 then ctx.numbersSet = ctx.numbersSet + 1; end
            if ctx.trace then ctx.trace(('number slot %d = %s'):format(nx, tostring(v))); end
            lit(v and tostring(v) or '');
            i = i + 2;
        elseif b == 0x0C and nx then
            lit('\1' .. tostring(value(nx) or 0) .. '\1');
            i = i + 2;
        elseif b == 0x01 and nx == 0x01 and raw:byte(i + 2) == 0x01 then
            -- the article of the item named next ("a", "an", "a pair of"): filled in when that one is read
            flushSjis();
            cur[#cur + 1] = '';
            articleAt = #cur;
            i = i + 3;
        elseif b == 0x01 and nx then
            -- a named thing (M.NAMED): a zone, an item, a key item or a title, by id or from the event's work
            local tbl, vals = M.namedValues(raw, i);
            local spec = tbl and M.NAMED[tbl];
            local want = spec and ((spec.form == 'count' or spec.form == 'list') and 2 or 1);
            if spec and #vals == want then
                local function get(v)   -- a value: the id it holds (and where it came from, for the trace)
                    if spec.form == 'string' then return v, 'string'; end
                    if spec.byId or v >= 80 then return v, 'id'; end
                    return value(v), ('slot %d (work %d)'):format(v, base + v);
                end
                local id, from = get(vals[want]);
                local count, form = nil, spec.form;
                if form == 'count' then
                    count = get(vals[1]);
                    form = count == 1 and 'singular' or 'plural';
                elseif form == 'list' then
                    count = vals[1];   -- the list, as written (shown in the trace as xN)
                end
                local okN, name = pcall(function ()
                    if spec.kind == 'chocobo' then
                        return (ctx.eventString or M.eventString)(id);
                    end
                    if spec.kind == 'chocoword' then   -- word 0 is "G": a real one
                        return id and id >= 0 and id < 0x80000000 and (ctx.chocoboWord or M.chocoboWord)(id) or nil;
                    end
                    if not id or id <= 0 or id >= 0x80000000 then return nil; end
                    if spec.kind == 'zone' then return ctx.zoneName and ctx.zoneName(id); end
                    if spec.kind == 'item' then return ctx.itemName and ctx.itemName(id, form); end
                    if spec.kind == 'keyitem' then return ctx.keyItemName and ctx.keyItemName(id); end
                    if spec.kind == 'keyitems' then return (ctx.keyItemPlural or M.keyItemPlural)(id); end
                    if spec.kind == 'objective' then return (ctx.objectiveName or M.objectiveName)(count, id); end
                    if spec.kind == 'title' then return ctx.titleName and ctx.titleName(id); end
                end);
                if not (okN and type(name) == 'string' and name:find('%w')) then name = nil; end   -- unused ids are "."
                if spec.kind == 'zone' then
                    if name then ctx.zonesFound = ctx.zonesFound + 1; else ctx.zonesMissed = ctx.zonesMissed + 1; end
                elseif name then
                    ctx.namesFound = ctx.namesFound + 1;
                end
                if spec.kind == 'item' and articleAt and name and cur[articleAt] == '' then
                    local okA, n = pcall(function () return ctx.itemArticle and ctx.itemArticle(id); end);
                    cur[articleAt] = M.article(okA and tonumber(n) or nil, name);
                end
                if spec.kind == 'item' and name and not rowItem then rowItem = id; end
                articleAt = nil;
                if ctx.trace then
                    ctx.trace(('%s (%02X) %s = %s (%s)%s -> %s'):format(spec.kind, tbl, from, tostring(id),
                        id and ('%08X'):format(id) or '-', count and (' x' .. tostring(count)) or '', tostring(name)));
                end
                lit(name or M.UNREAD);
            else
                -- another table's name (Unity objectives...: see M.NAMED's notes)
                lit(M.UNREAD);
                if ctx.trace then
                    local b = {};
                    for k = i, math.min(n, i + 1 + nx) do b[#b + 1] = ('%02X'):format(raw:byte(k)); end
                    ctx.trace('named thing not read: ' .. table.concat(b, ' '));
                end
            end
            i = i + 2 + nx;
        elseif (b == 0x02 or b == 0x03) then
            i = i + 3;
        elseif b == 0x7F and nx then
            if nx == 0x92 or nx == 0x86 then
                lit('\1' .. ((params[raw:byte(i + 2) or 0] or 1) == 1 and '0' or '1') .. '\1');
                i = i + 3;
            elseif nx == 0x85 then
                lit('\1' .. (ctx.female and '1' or '0') .. '\1');
                i = i + 2;
            else
                -- names XIHQ can't fill (a Unity leader, a quest, a linkshell's details): the game's
                if M.UNREAD_7F[nx] then lit(M.UNREAD); end
                i = i + (LONG7F[nx] or (nx >= 0x80 and 3) or 2);
            end
        elseif b == 0xEF or b == 0x1E or b == 0x1F then
            i = i + 2;
        elseif b == 0xFD then
            local close = raw:find('\253', i + 1, true);
            i = close and close + 1 or n + 1;
        elseif b == 0x19 or b == 0x1C then
            lit(M.UNREAD);   -- a player's name from a list (Mog Gardens), a name being entered
            i = i + 2;
        elseif b < 0x20 then
            i = i + 2;
        elseif isLead(b) and nx then
            buf[#buf + 1] = raw:sub(i, i + 1);
            i = i + 2;
        else
            buf[#buf + 1] = string.char(b);
            i = i + 1;
        end
    end
    local rest = finish();
    if question then
        if rest ~= '' then options[#options + 1] = rest; items[#options] = rowItem; end
    else
        question = rest;
    end
    return { question = question, options = options, items = items };
end

M.MESSAGE_BASE = 37;   -- where a choice's names and numbers start in the event's work (see value above)

---decodeQuery with the numbers' start found: work slot 37 on, unless slot 0 on names more zones, or as
---many zones and more other things (a Treasure Casket's items, slots 0 to 7), or names as many and has more
---numbers set (a Treasure Casket's "(n chances remaining.)"). ctx.trace, when set, follows the one chosen.
---Returns the text and the base.
function M.decodeBest(raw, ctx, visibleMask)
    local trace = ctx.trace;
    ctx.trace = nil;
    local function score(b)
        ctx.base = b;
        local t = M.decodeQuery(raw, ctx);
        return t, ctx.zonesFound, ctx.namesFound, ctx.numbersSet;
    end
    local t37, f37, n37, k37 = score(M.MESSAGE_BASE);
    local _, f0, n0, k0 = score(0);
    local base = (f0 > f37 or (f0 == f37 and (n0 > n37 or (n0 == n37 and k0 > k37)))) and 0 or M.MESSAGE_BASE;
    ctx.trace, ctx.base = trace, base;
    if trace then
        trace(('numbers from work slot %d on (zone names found: %d from 37, %d from 0; other names %d, %d)')
            :format(base, f37, f0, n37, n0));
        return M.decodeQuery(raw, ctx), base;
    end
    if base == M.MESSAGE_BASE then return t37, base; end
    return M.decodeQuery(raw, ctx), base;
end

---The options shown, with the mask's skipped ones left out: { { text, index, item }, ... } (index from 0; item:
---the id of the item the option names, when it names one).
function M.visible(q, mask)
    local out = {};
    for idx, t in ipairs(q.options) do
        if bit.band(bit.rshift(mask or 0, idx - 1), 1) == 0 then
            out[#out + 1] = { t, idx - 1, q.items and q.items[idx] or nil };
        end
    end
    return out;
end

---Whether the question or a shown option has something XIHQ can't fill (then the game shows it), and
---the text with the marks taken out.
function M.unread(q, list)
    local any = q.question:find(M.UNREAD, 1, true) ~= nil;
    for _, it in ipairs(list) do
        if it[1]:find(M.UNREAD, 1, true) then any = true; end
        it[1] = it[1]:gsub(M.UNREAD, '');
    end
    q.question = q.question:gsub(M.UNREAD, '');
    for i, t in ipairs(q.options) do q.options[i] = t:gsub(M.UNREAD, ''); end
    return any;
end

return M;
