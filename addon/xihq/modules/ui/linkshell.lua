--[[
* XIHQ - Linkshells' data: your shells, the members online, the linkshell message, and every action the game's
* linkshell menus have, each with the game's own packets (LandSandBoat's layouts; offsets below from the
* packet's start, header included).
*
* Your shells: linkshell items (512 New Linkshell, 513 Linkshell, 514 Pearlsack, 515 Linkpearl) in your bags.
* Their extra data: 0x00 the shell's id (u32), 0x06 its colour (u16: red, green, blue, alpha, 4 bits each from
* the low end), 0x08 the kind (1 linkshell, 2 pearlsack, 3 linkpearl, 4 broken), 0x09 the name (6 bits a
* letter, most significant bit first: 1-26 a-z, 27-52 A-Z, 53-62 0-9; 0 or 63 ends it). An equipped one has
* flags 19. Which is Linkshell 1 and which 2: the server's 0x0E0 (0x04 the slot 1/2, 0x05 the item's index,
* 0x06 its bag; no item: unequipped), else your own entry in the member list, else in bag order.
*
* Equip, unequip, create: 0x0C4 (0x04 colour, 0x06 index, 0x07 bag, 0x08 1 equip or create / 0 unequip,
* 0x0C the new name (15 bytes), 0x1B the slot 1/2). A New Linkshell equipped this way becomes a Linkshell.
* Make a linkpearl: 0x0C3 (0x05 the slot 1/2): a pearlsack or the shell; the pearl lands in your inventory.
* Kick (breaks their pearl): 0x071 (0x0A the slot 1/2, 0x0C the name): the shell anyone, a sack pearls only.
* Rank: 0x077 (0x04 the name, 0x14 the slot 1/2, 0x15 2 pearl to sack / 3 sack to pearl): the shell only.
*
* The message: 0x0E1 asks (0x05 bits 6-7: 0 Linkshell 1, 1 Linkshell 2); the server answers 0x0CC only when
* there is one. 0x0E2 sets Linkshell 1's (the server takes no other): 0x04 0x40 with the text at 0x10 (128
* bytes), or 0x04 0x20 with who may post at 0x05 bits 2-3 (0 the shell, 1 pearlsacks, 2 everyone; the shell
* only). 0x0CC: 0x04 stat/attr, 0x05 bits 2-3 who may post, bits 6-7 the slot (0/1), 0x08 the text, 0x88 its
* time, 0x8C who posted it, 0x9C 1 posted / 2 loaded / 3 a result (stat 3: refused; attr 3: who may post
* changed), 0xA0 the shell's name (as the items').
*
* The members: the search server's group list (request 0x02, the shell's id at 0x18), answered with 0x82s:
* entries as the player search's (modules/ui/social), with 0x0D ranks (8 + 8 + 8) and shell ids (32 + 32 + 32)
* for the player's slots, 1 shell 2 sack 3 pearl. Only who is online; the server lists 64 at most.
*
* The game's commands (/lsmes, /makelinkpearl, /breaklinkpearl, /sack, ...) typed or from a macro are XIHQ's
* while XIHQ is on (M.command): its Linkshells window opens on them, and nothing is done without a click there.
* The game's own linkshell menus (link1-link14) are never drawn and, should one get the focus, closed with an
* Esc (as Social's): XIHQ's Linkshells opens instead.
--]]

local bit   = require('bit');
local debug = require('lib.debug');

local M = {};

local function log(...) if debug.on then debug.log(...); end end

M.ITEM = { new = 512, shell = 513, sack = 514, pearl = 515 };
M.KIND = { [0] = 'New Linkshell', [1] = 'Linkshell', [2] = 'Pearlsack', [3] = 'Linkpearl', [4] = 'Broken' };
M.RANK = { [1] = 'Shell', [2] = 'Sack', [3] = 'Pearl' };
M.RIGHTS = { [0] = 'Shell only', [1] = 'Pearlsacks', [2] = 'Everyone' };
M.EQUIPPED = 19;     -- an item's flags: an equipped linkshell
M.NAME_MAX = 20;     -- letters in a shell's name
M.MSG_MAX = 120;     -- characters in a message
M.SHOWN = 64;        -- the most members the server lists
M.MSG_WAIT = 4;      -- seconds a message ask waits for an answer (none: no message)

-- Seams (set by XIHQ; the tests replace them).
M.now = function () return os.clock(); end
M.send = function (body, read, done, what, timeout) require('modules.ui.ahsearch').raw(body, read, done, what, timeout); end
M.packet = function (id, t, what) return require('modules.ui.pkt').send(id, t, what); end
M.myName = function () return AshitaCore:GetMemoryManager():GetParty():GetMemberName(0); end
M.zoneName = function (id)
    local ok, n = pcall(function () return AshitaCore:GetResourceManager():GetString('zones.names', id); end);
    return ok and type(n) == 'string' and n or '';
end
M.text = function (s)   -- the game's text (Shift-JIS) as UTF-8
    local ok, u = pcall(function () return require('modules.ui.windows.talk').toUtf8(s); end);
    return ok and type(u) == 'string' and u or s;
end
M.open = function (what) end   -- (windows/linkshell) the window at 1, 2 or 'shells', with an ask
M.say = function (msg) print('[XIHQ] ' .. msg); end
M.on = function () return require('modules.ui.cmdmenu').sys.on(); end

-- Bags a linkshell may sit in (equipped only from the inventory).
M.BAGS = { 0, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16, 1, 9, 2, 4 };

---Every linkshell item: { bag, index, id, flags, extra (a string) }.
M.items = function ()
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    local out = {};
    if not inv then return out; end
    for _, bag in ipairs(M.BAGS) do
        local max = inv:GetContainerCountMax(bag) or 0;
        for i = 1, max do
            local it = inv:GetContainerItem(bag, i);
            if it and it.Id >= M.ITEM.new and it.Id <= M.ITEM.pearl then
                out[#out + 1] = { bag = bag, index = i, id = it.Id, flags = it.Flags or 0, extra = it.Extra };
            end
        end
    end
    return out;
end

local function byte(s, o) return type(s) == 'string' and (s:byte(o + 1) or 0) or 0; end
local function u16(p, o) return (p[o + 1] or 0) + (p[o + 2] or 0) * 256; end

-- ---------------------------------------------------------------- names and colours

local CHARS = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

---A shell's name from n bytes of s (a string) at o: 6 bits a letter, most significant first.
function M.decodeName(s, o, n)
    local bits = {};
    for k = 0, n - 1 do
        local b = byte(s, o + k);
        for i = 7, 0, -1 do bits[#bits + 1] = math.floor(b / 2 ^ i) % 2; end
    end
    local function rest0(from)
        for i = from, #bits do if bits[i] ~= 0 then return false; end end
        return true;
    end
    local out = {};
    local i = 1;
    while i + 5 <= #bits and #out < M.NAME_MAX do
        local v = 0;
        for k = 0, 5 do v = v * 2 + bits[i + k]; end
        if v == 0 or v == 63 then break; end
        -- an end mark cut short at a byte's end (some makers write only the byte's last bits): ones, then zeros
        local at = (i - 1) % 8;
        if (at == 4 and v == 0x3C or at == 6 and v == 0x30) and rest0(i + 6) then break; end
        out[#out + 1] = CHARS:sub(v, v);
        i = i + 6;
    end
    return table.concat(out);
end

---A name as a shell takes it: letters only, 20 at most.
function M.cleanName(n)
    return (tostring(n or ''):gsub('[^%a]', ''):sub(1, M.NAME_MAX));
end

---A name's 15 bytes (most significant bit first, an end mark when there's room).
function M.encodeName(name)
    name = M.cleanName(name);
    local bits = {};
    local function put(v) for i = 5, 0, -1 do bits[#bits + 1] = math.floor(v / 2 ^ i) % 2; end end
    for k = 1, #name do put((CHARS:find(name:sub(k, k), 1, true))); end
    if #bits + 6 <= 120 then put(63); end
    local out = {};
    for k = 1, 15 do
        local v = 0;
        for i = 1, 8 do v = v * 2 + (bits[(k - 1) * 8 + i] or 0); end
        out[k] = v;
    end
    return out;
end

---A colour word's red, green and blue, 0-1 each.
function M.rgb(c)
    c = tonumber(c) or 0;
    return { (c % 16) / 15, (math.floor(c / 16) % 16) / 15, (math.floor(c / 256) % 16) / 15 };
end

---The colour word for red, green and blue 0-15 each (alpha full).
function M.colorWord(r, g, b)
    local function c(v) return math.max(0, math.min(15, math.floor(tonumber(v) or 0))); end
    return c(r) + c(g) * 16 + c(b) * 256 + 15 * 4096;
end

---A linkshell item's extra data: { lsid, color, kind, name }.
function M.readExtra(ex)
    return {
        lsid = byte(ex, 0) + byte(ex, 1) * 256 + byte(ex, 2) * 65536 + byte(ex, 3) * 16777216,
        color = byte(ex, 6) + byte(ex, 7) * 256,
        kind = byte(ex, 8),
        name = M.decodeName(ex, 9, 15),
    };
end

-- ---------------------------------------------------------------- your shells

M.at = {};       -- [slot] = { bag, index }: the server's 0x0E0
M.slotOf = {};   -- [lsid] = slot: your own entry in a member list
local cache = { at = nil, list = nil };

---Your linkshell items: { bag, index, id, kind (0 new, 1-4), lsid, color, name, equipped }, the inventory's
---first. Read four times a second at most.
function M.shells()
    local t = M.now();
    if cache.list and cache.at and t - cache.at < 0.25 and t >= cache.at then return cache.list; end
    local out = {};
    local ok, items = pcall(M.items);
    for _, it in ipairs(ok and items or {}) do
        local e = { bag = it.bag, index = it.index, id = it.id, flags = it.flags, kind = 0, lsid = 0, color = 0,
            name = '', equipped = it.flags == M.EQUIPPED };
        if it.id ~= M.ITEM.new then
            local x = M.readExtra(it.extra);
            e.lsid, e.color, e.name = x.lsid, x.color, x.name;
            e.kind = (x.kind >= 1 and x.kind <= 4) and x.kind or (it.id - M.ITEM.shell + 1);
        end
        out[#out + 1] = e;
    end
    cache.at, cache.list = t, out;
    return out;
end

function M.forget() cache.at, cache.list = nil, nil; end

---What you wear in each slot: { [1] = shell, [2] = shell } (guess = true: the slot only guessed).
function M.equipped()
    local eq = {};
    for _, e in ipairs(M.shells()) do if e.equipped and e.kind >= 1 and e.kind <= 3 then eq[#eq + 1] = e; end end
    local out, placed = {}, {};
    for slot = 1, 2 do
        local w = M.at[slot];
        if w then
            for _, e in ipairs(eq) do
                if not placed[e] and e.bag == w.bag and e.index == w.index then out[slot], placed[e] = e, true; end
            end
        end
    end
    for _, e in ipairs(eq) do
        local s = M.slotOf[e.lsid];
        if not placed[e] and s and not out[s] then out[s], placed[e] = e, true; end
    end
    for _, e in ipairs(eq) do
        if not placed[e] then
            local s = not out[1] and 1 or (not out[2] and 2 or nil);
            if s then e.guess, out[s], placed[e] = true, e, true; end
        end
    end
    return out;
end

---The slot a shell is worn in (nil: not worn).
function M.slotFor(e)
    local eq = M.equipped();
    for s = 1, 2 do if eq[s] and eq[s].bag == e.bag and eq[s].index == e.index then return s; end end
    return nil;
end

-- ---------------------------------------------------------------- what your rank allows

---Your rank in a slot: 1 shell, 2 sack, 3 pearl (nil: nothing worn).
function M.rank(slot)
    local e = M.equipped()[slot];
    return e and e.kind or nil;
end

function M.canMakePearl(slot) local r = M.rank(slot); return r == 1 or r == 2; end
function M.canRank(slot) return M.rank(slot) == 1; end

---Whether you may kick someone of rank r (1-3) from the slot's shell.
function M.canKick(slot, r)
    local mine = M.rank(slot);
    if mine == 1 then return r ~= 1; end
    if mine == 2 then return r == 3; end
    return false;
end

---Whether you may post the slot's message: Linkshell 1 only (the server takes no other), as its rights say.
function M.canPost(slot)
    if slot ~= 1 then return false; end
    local mine = M.rank(1);
    if not mine then return false; end
    local m = M.msgs[1];
    local rights = m and m.rights;
    if rights == nil then return true; end   -- not known yet: the server says
    return mine <= rights + 1;
end

-- ---------------------------------------------------------------- the packets

local function pkt() return require('modules.ui.pkt'); end

---The 0x0C4 that equips (on) or unequips a shell in a slot.
function M.activePacket(e, slot, on, name, color)
    local P = pkt();
    local t = P.new(0x0C4, 0x1C);
    P.u16(t, 0x04, color or (e.color ~= 0 and e.color or M.colorWord(15, 15, 15)));
    P.u8(t, 0x06, e.index);
    P.u8(t, 0x07, e.bag);
    P.u8(t, 0x08, on and 1 or 0);
    if name then for k, v in ipairs(M.encodeName(name)) do t[0x0C + k] = v; end end
    P.u8(t, 0x1B, slot);
    return t;
end

---The 0x0C3 that makes a linkpearl from the slot's shell or sack.
function M.makePacket(slot)
    local P = pkt();
    local t = P.new(0x0C3, 0x08);
    P.u8(t, 0x05, slot);
    return t;
end

local function putName(t, o, n, name)
    name = tostring(name or ''):sub(1, n);
    for k = 1, #name do t[o + k] = name:byte(k); end
end

---The 0x071 that kicks a member (their pearl breaks).
function M.kickPacket(slot, name)
    local P = pkt();
    local t = P.new(0x071, 0x1C);
    P.u8(t, 0x0A, slot);
    putName(t, 0x0C, 15, name);
    return t;
end

---The 0x077 that makes a pearl a sack (toSack) or a sack a pearl.
function M.rankPacket(slot, name, toSack)
    local P = pkt();
    local t = P.new(0x077, 0x18);
    putName(t, 0x04, 16, name);
    P.u8(t, 0x14, slot);
    P.u8(t, 0x15, toSack and 2 or 3);
    return t;
end

---The 0x0E1 that asks for a slot's message.
function M.askMsgPacket(slot)
    local P = pkt();
    local t = P.new(0x0E1, 0x90);
    P.u8(t, 0x05, (slot == 2 and 1 or 0) * 64);
    local e = M.equipped()[slot];
    if e then P.u8(t, 0x06, e.bag); P.u8(t, 0x07, e.index); end
    return t;
end

---A message as the server takes it: printable ASCII, M.MSG_MAX at most.
function M.cleanMsg(text)
    return (tostring(text or ''):gsub('[\r\n]+', ' '):gsub('[^\32-\126]', ''):sub(1, M.MSG_MAX));
end

---The 0x0E2 that posts Linkshell 1's message (text), or sets who may post (rights 0-2).
function M.setMsgPacket(text, rights)
    local P = pkt();
    local t = P.new(0x0E2, 0x90);
    local e = M.equipped()[1];
    if e then P.u8(t, 0x06, e.bag); P.u8(t, 0x07, e.index); end
    if rights then
        P.u8(t, 0x04, 0x20);
        P.u8(t, 0x05, rights * 4);
    else
        P.u8(t, 0x04, 0x40);
        putName(t, 0x10, M.MSG_MAX, M.cleanMsg(text));
    end
    return t;
end

-- ---------------------------------------------------------------- actions (true when sent; false and why)

M.note = nil;   -- { text, at, bad }: what the window says after an action
local function note(text, bad) M.note = { text = text, at = M.now(), bad = bad == true }; end
M.setNote = note;

local function sent(id, t, what) return M.packet(id, t, what) ~= false; end
local function done(ok) if ok then return true; end return false, 'Not sent.'; end

---Equips a shell from your inventory in a slot (a New Linkshell can't be: Create it).
function M.equip(e, slot)
    if not e or e.kind < 1 or e.kind > 3 then return false, "Can't be equipped."; end
    if e.bag ~= 0 then return false, 'Move it to your inventory first.'; end
    if M.slotFor(e) then return false, 'Already equipped.'; end
    M.forget();
    return done(sent(0x0C4, M.activePacket(e, slot, true), 'linkshell equip'));
end

---Unequips the slot's shell.
function M.unequip(slot)
    local e = M.equipped()[slot];
    if not e then return false, 'Nothing equipped.'; end
    M.forget();
    return done(sent(0x0C4, M.activePacket(e, slot, false), 'linkshell unequip'));
end

---Makes a New Linkshell (in your inventory) a linkshell named name, its colour r, g, b (0-15 each).
function M.create(e, name, r, g, b)
    if not e or e.id ~= M.ITEM.new then return false, 'Pick a New Linkshell.'; end
    if e.bag ~= 0 then return false, 'Move it to your inventory first.'; end
    name = M.cleanName(name);
    if #name < 3 then return false, 'Name: 3 to 20 letters.'; end
    M.forget();
    return done(sent(0x0C4, M.activePacket(e, 1, true, name, M.colorWord(r, g, b)), 'linkshell create'));
end

---Makes a linkpearl from the slot's shell or sack.
function M.makePearl(slot)
    if not M.canMakePearl(slot) then return false, 'A pearlsack or the linkshell makes pearls.'; end
    return done(sent(0x0C3, M.makePacket(slot), 'linkpearl'));
end

---Kicks a member (r: their rank) from the slot's shell.
function M.kick(slot, name, r)
    if not M.canKick(slot, r) then return false, "Your rank can't."; end
    return done(sent(0x071, M.kickPacket(slot, name), 'linkshell kick'));
end

---Makes a pearl a sack (toSack) or a sack a pearl.
function M.setRank(slot, name, toSack)
    if not M.canRank(slot) then return false, 'Only the linkshell can.'; end
    return done(sent(0x077, M.rankPacket(slot, name, toSack), 'linkshell rank'));
end

-- ---------------------------------------------------------------- the message

M.msgs = {};   -- [slot] = { text, poster, time, rights, name, got, busy, at }

---Asks for a slot's message (at most every 10 s unless forced).
function M.askMsg(slot, force)
    if not M.equipped()[slot] then return false; end
    local m = M.msgs[slot] or {};
    M.msgs[slot] = m;
    if not force and m.at and M.now() - m.at < 10 and M.now() >= m.at then return false; end
    m.at, m.busy = M.now(), true;
    return sent(0x0E1, M.askMsgPacket(slot), 'linkshell message');
end

---Posts Linkshell 1's message.
function M.post(text)
    if not M.equipped()[1] then return false, 'No Linkshell 1.'; end
    if not M.canPost(1) then return false, "Your rank can't post it."; end
    return done(sent(0x0E2, M.setMsgPacket(text), 'linkshell message'));
end

---Sets who may post Linkshell 1's message (0 the shell, 1 pearlsacks, 2 everyone).
function M.setRights(rights)
    if M.rank(1) ~= 1 then return false, 'Only the linkshell can.'; end
    M.pendingRights = rights;
    return done(sent(0x0E2, M.setMsgPacket(nil, rights), 'linkshell post rights'));
end

---Every frame: an ask left unanswered means no message.
function M.msgTick()
    for _, m in pairs(M.msgs) do
        if m.busy and m.at and M.now() - m.at > M.MSG_WAIT then m.busy, m.got = false, true; m.text = m.text or ''; end
    end
end

-- ---------------------------------------------------------------- the members

M.lists = {};   -- [lsid] = { busy, at, items, total, err }

---The group list request's body for a shell's id.
function M.listBody(lsid)
    local b = {};
    for i = 1, 0x20 do b[i] = 0; end
    b[0x0B + 1] = 0x02;
    for k = 0, 3 do b[0x18 + k + 1] = math.floor(lsid / 2 ^ (8 * k)) % 256; end
    return b;
end

---A bit stream to read from bytes p (1-based) at byte o, most significant bit first.
local function reader(p, o)
    local r = { pos = o * 8 };
    function r.get(n)
        local v = 0;
        for _ = 1, n do
            local i = r.pos;
            v = v * 2 + math.floor((p[math.floor(i / 8) + 1] or 0) / 2 ^ (7 - i % 8)) % 2;
            r.pos = i + 1;
        end
        return v;
    end
    return r;
end

local WIDTH = { [0x01] = 10, [0x02] = 2, [0x05] = 4, [0x10] = 8, [0x06] = 16, [0x07] = 16, [0x08] = 20, [0x0E] = 32,
    [0x11] = 32, [0x16] = 32, [0x17] = 16 };
local FIELD = { [0x01] = 'zone', [0x02] = 'nation', [0x05] = 'race', [0x10] = 'nrank', [0x06] = 'flags1',
    [0x08] = 'id', [0x11] = 'comment', [0x16] = 'flags2', [0x17] = 'lang' };

---One member's fields from its bits (p: the answer's bytes; o: the byte after its length; n: its length).
function M.readEntry(p, o, n)
    local r = reader(p, o);
    local stop = (o + n) * 8;
    local e = { name = '' };
    local named = false;
    while r.pos + 5 <= stop do
        local t = r.get(5);
        if t == 0x00 then
            if named then break; end   -- (the padding's zeros)
            named = true;
            local len = r.get(4);
            local chars = {};
            for i = 1, len do chars[i] = string.char(r.get(7)); end
            e.name = table.concat(chars);
        elseif t == 0x03 then e.mjob, e.sjob = r.get(5), r.get(5);
        elseif t == 0x04 then e.mlvl, e.slvl = r.get(8), r.get(8);
        elseif t == 0x0D then
            e.r1, e.r2 = r.get(8), r.get(8);
            r.get(8);
            e.ls1, e.ls2 = r.get(32), r.get(32);
            r.get(32);
        elseif WIDTH[t] then
            local v = r.get(WIDTH[t]);
            if FIELD[t] then e[FIELD[t]] = v; end
        else break; end
    end
    e.flags = e.flags2 or e.flags1 or 0;
    e.anon = bit.band(e.flags, 0x4000) ~= 0;
    e.away = bit.band(e.flags, 0x0100) ~= 0;
    return e;
end

---Reads a group list answer into out = { total, items, done }.
function M.readList(p, out)
    out.items = out.items or {};
    if (p[0x0B + 1] or 0) ~= 0x82 then return out; end
    out.total = u16(p, 0x0E);
    local stop = math.min(u16(p, 0x08), #p);
    local o = 0x18;
    while o < stop do
        local n = p[o + 1] or 0;
        if n == 0 then break; end
        local e = M.readEntry(p, o + 1, n);
        if e.name ~= '' then out.items[#out.items + 1] = e; end
        o = o + 1 + n;
    end
    if bit.band(p[0x0A + 1] or 0, 0x80) ~= 0 then out.done = true; end
    return out;
end

---Each member's rank in the shell lsid; your own entry tells which slot each of yours is in.
function M.settle(items, lsid)
    local okN, me = pcall(M.myName);
    me = okN and type(me) == 'string' and me:lower() or nil;
    for _, e in ipairs(items or {}) do
        if e.ls1 == lsid then e.rank = e.r1; elseif e.ls2 == lsid then e.rank = e.r2; end
        if me and e.name:lower() == me then
            e.me = true;
            if (e.ls1 or 0) ~= 0 then M.slotOf[e.ls1] = 1; end
            if (e.ls2 or 0) ~= 0 then M.slotOf[e.ls2] = 2; end
        end
    end
end

---Asks for a shell's members online (at most every 5 s unless forced). Lands in M.lists[lsid].
function M.ask(lsid, force)
    if not lsid or lsid == 0 then return nil; end
    local l = M.lists[lsid];
    if l and not force and (l.busy or (l.at and M.now() - l.at < 5 and M.now() >= l.at)) then return l; end
    l = l or { items = {}, total = 0 };
    l.busy, l.at, l.err = true, M.now(), nil;
    M.lists[lsid] = l;
    M.send(M.listBody(lsid), M.readList, function (out, err)
        l.busy = false;
        if out then
            l.items = out.items or {};
            l.total = math.max(out.total or 0, #l.items);
            M.settle(l.items, lsid);
        elseif err == 'closed' then
            l.items, l.total = {}, 0;   -- (nobody: the server just closes)
        else
            l.err = err or 'no answer';
        end
        log('linkshell: members of %d: %d%s', lsid, #l.items, l.err and (' (' .. l.err .. ')') or '');
    end, 'linkshell members');
    return l;
end

-- ---------------------------------------------------------------- the list: filters and sorting

local function zoneName(z)
    if not z or z == 0 then return ''; end
    local ok, n = pcall(M.zoneName, z);
    return ok and n or '';
end
M.zoneOf = zoneName;

M.ORDERS = {
    rank = function (e) return ('%d'):format(e.rank or 9); end,
    name = function (e) return e.name:lower(); end,
    job  = function (e) return e.mjob and ('%02d%03d'):format(e.mjob, 99 - (e.mlvl or 0)) or '~'; end,
    area = function (e) return zoneName(e.zone):lower(); end,
};

---Members matching a filter, sorted: f = { text (a part of the name), job (0 any), zone (0 any), order, desc }.
---Ties by name.
function M.view(items, f)
    f = f or {};
    local q = tostring(f.text or ''):lower():gsub('^%s+', ''):gsub('%s+$', '');
    local out = {};
    for _, e in ipairs(items or {}) do
        local ok = q == '' or e.name:lower():find(q, 1, true) ~= nil;
        if ok and (f.job or 0) > 0 and e.mjob ~= f.job then ok = false; end
        if ok and (f.zone or 0) > 0 and e.zone ~= f.zone then ok = false; end
        if ok then out[#out + 1] = e; end
    end
    local key = M.ORDERS[f.order or 'rank'] or M.ORDERS.rank;
    table.sort(out, function (a, b)
        local ka, kb = key(a), key(b);
        if ka == kb then return a.name < b.name; end
        if f.desc then return ka > kb; end
        return ka < kb;
    end);
    return out;
end

-- ---------------------------------------------------------------- what the server sends

function M.packet_in(e)
    local s = e.data;
    if not s then return; end
    local P = pkt();
    if e.id == 0x0E0 then
        local slot = P.r8(s, 0x04);
        if slot ~= 1 and slot ~= 2 then return; end
        local idx, bag = P.r8(s, 0x05), P.r8(s, 0x06);
        local was = M.at[slot];
        M.at[slot] = idx ~= 0 and { bag = bag, index = idx } or nil;
        -- another shell, or none: the old shell's message goes
        if idx == 0 or not was or was.bag ~= bag or was.index ~= idx then M.msgs[slot] = nil; end
        M.forget();
        log('linkshell: slot %d: %s', slot, idx ~= 0 and ('bag %d index %d'):format(bag, idx) or 'none');
    elseif e.id == 0x0CC then
        local flags, b5 = P.r8(s, 0x04), P.r8(s, 0x05);
        local slot = math.floor(b5 / 64) % 4 + 1;
        local op = P.r16(s, 0x9C);
        local m = M.msgs[slot] or {};
        M.msgs[slot] = m;
        if op == 3 then
            local stat, attr = flags % 16, math.floor(flags / 16);
            if stat == 3 then note("The server didn't take it.", true);
            elseif attr == 3 then
                if M.pendingRights then m.rights = M.pendingRights; end
                note('Who may post: changed.');
            end
            M.pendingRights = nil;
            return;
        end
        m.rights = math.floor(b5 / 4) % 4;
        m.text = M.text(P.str(s, 0x08, 128));
        m.time = P.r32(s, 0x88);
        m.poster = P.str(s, 0x8C, 16);
        m.name = M.decodeName(s, 0xA0, 16);
        m.got, m.busy = true, false;
        if op == 1 then note('Message posted.'); end
        log('linkshell: message %d (op %d, by %s)', slot, op, m.poster);
    end
end

-- ---------------------------------------------------------------- the game's commands

---A command typed or from a macro: true when XIHQ took it (the game never sees it). Opens the window, with
---the ask the command would make (nothing is sent without a click).
function M.command(text)
    local okOn, on = pcall(M.on);
    if not okOn or not on then return false; end
    local cmd, rest = tostring(text or ''):match('^%s*(/%S+)%s*(.-)%s*$');
    if not cmd then return false; end
    cmd = cmd:lower();
    local name = rest:match('^(%a+)');
    local function open(what, ask) pcall(M.open, what, ask); return true; end
    if cmd == '/lsmes' or cmd == '/linkshellmes' then return open(1, { kind = 'message', text = rest }); end
    if cmd == '/ls2mes' or cmd == '/linkshell2mes' then return open(2, { kind = 'message', text = rest }); end
    if cmd == '/makelinkpearl' then return open(1, { kind = 'pearl' }); end
    if cmd == '/makelinkpearl2' then return open(2, { kind = 'pearl' }); end
    if cmd == '/makelinkshell' or cmd == '/makelinkshell2' then return open('shells', { kind = 'create' }); end
    if cmd == '/breaklinkpearl' or cmd == '/breaklinkshell' then
        return open(1, name and { kind = 'kick', name = name } or nil);
    end
    if cmd == '/sack' then return open(1, name and { kind = 'rank', name = name } or nil); end
    if cmd == '/xihq' and rest:lower():match('^lsprobe') then M.probe(rest:match('^%S+%s*(.-)$')); return true; end
    return false;
end

-- ---------------------------------------------------------------- /xihq lsprobe (research and the test driver)

local function out(fmt, ...)
    local line = 'lsprobe: ' .. fmt:format(...);
    debug.log('%s', line);
    pcall(M.say, line);
end

---What XIHQ knows, to the chat and the debug log; or, with words, one of the window's actions:
---ask | equip <name> <slot> | unequip <slot> | create <name> <r> <g> <b> | pearl <slot> | post <text> |
---rights <0-2> | kick <slot> <name> | rank <slot> <name> sack|pearl.
function M.probe(args)
    local w = {};
    for a in tostring(args or ''):gmatch('%S+') do w[#w + 1] = a; end
    local verb = (w[1] or ''):lower();
    local function shellNamed(n)
        n = tostring(n or ''):lower();
        for _, e in ipairs(M.shells()) do
            if e.name:lower() == n or (n == 'new' and e.id == M.ITEM.new) then return e; end
        end
        return nil;
    end
    local function said(ok, why) out('%s: %s%s', verb, ok and 'sent' or 'not sent', why and (' (' .. why .. ')') or ''); end
    M.forget();
    if verb == 'ask' then
        for s = 1, 2 do
            local e = M.equipped()[s];
            if e then M.ask(e.lsid, true); M.askMsg(s, true); end
        end
        out('asked');
    elseif verb == 'equip' then said(M.equip(shellNamed(w[2]), tonumber(w[3]) or 1));
    elseif verb == 'unequip' then said(M.unequip(tonumber(w[2]) or 1));
    elseif verb == 'create' then said(M.create(shellNamed('new'), w[2], tonumber(w[3]) or 15, tonumber(w[4]) or 15, tonumber(w[5]) or 15));
    elseif verb == 'pearl' then said(M.makePearl(tonumber(w[2]) or 1));
    elseif verb == 'post' then said(M.post(tostring(args):match('^%S+%s*(.-)$')));
    elseif verb == 'rights' then said(M.setRights(tonumber(w[2]) or 1));
    elseif verb == 'kick' or verb == 'rank' then
        local slot, who = tonumber(w[2]) or 1, w[3];
        local r;
        local e = M.equipped()[slot];
        for _, m in ipairs(e and M.lists[e.lsid] and M.lists[e.lsid].items or {}) do
            if who and m.name:lower() == who:lower() then r = m.rank; end
        end
        if verb == 'kick' then said(M.kick(slot, who, r));
        else said(M.setRank(slot, who, (w[4] or ''):lower() == 'sack')); end
    else
        for _, e in ipairs(M.shells()) do
            out('item bag %d index %d id %d kind %d lsid %d colour %04X "%s"%s', e.bag, e.index, e.id, e.kind, e.lsid,
                e.color, e.name, e.equipped and ' worn' or '');
        end
        local eq = M.equipped();
        for s = 1, 2 do
            local e = eq[s];
            local m = M.msgs[s];
            local l = e and M.lists[e.lsid];
            out('slot %d: %s%s; message %s; members %s', s, e and ('"' .. e.name .. '" rank ' .. e.kind) or 'none',
                e and e.guess and ' (guessed)' or '',
                m and (m.got and ('"' .. tostring(m.text) .. '" by ' .. tostring(m.poster) .. ' rights ' .. tostring(m.rights)) or 'asked')
                    or 'not asked',
                l and (l.busy and 'asked' or (l.err and ('error ' .. l.err) or tostring(#l.items))) or 'not asked');
            if l and not l.busy then
                local names = {};
                for _, x in ipairs(l.items) do names[#names + 1] = ('%s(%s)'):format(x.name, M.RANK[x.rank or 0] or '?'); end
                out('slot %d members: %s', s, table.concat(names, ' '));
            end
        end
        local n = M.note;
        if n then out('note: %s', n.text); end
    end
end

-- ---------------------------------------------------------------- the game's own menus

-- Its linkshell menus (ROM/0/1.DAT's names): the list of shells, each shell's menu, the message and its
-- editor, the member list and the Yes / No each asks.
M.NATIVE = {
    link1 = true, link2 = true, link3 = true, link4 = true, link5 = true, link6 = true, link7 = true,
    link8 = true, link9 = true, link10 = true, link11 = true, link12 = true, link13 = true, link14 = true,
};
M.RETRY, M.TRIES, M.AGAIN = 0.3, 8, 10;
M.sys = nil;            -- when nil: cmdmenu.sys's on, menu, busy; esc: social.menuEsc (the menu's own input)
M.closing, M.gaveUp = nil, nil;
M.MAIN = 'menuwind';    -- the game's main menu
M.retail = function () return require('lib.xifoworld').retail(); end

---The live game: XIHQ can't ask the search server for the members there (modules/ui/ahsearch), so the game's
---linkshell menus stay its own and XIHQ's window shows no member list. Unsure: so.
function M.membersOff()
    local ok, r = pcall(M.retail);
    return not ok or r ~= false;
end

---Whether the game's menu m stays its own (the live game: all the linkshell menus).
function M.leftToGame(m) return M.NATIVE[m] == true and M.membersOff(); end

local function sys()
    if M.sys then return M.sys; end
    local c = require('modules.ui.cmdmenu').sys;
    return { on = c.on, menu = c.menu, busy = c.busy, esc = require('modules.ui.social').menuEsc };
end

---Every frame: one of those with the focus is closed (an Esc to that menu, each client its own, a few tries)
---and XIHQ's opens.
function M.closeNative()
    local s = sys();
    local now = M.now();
    local okM, m = pcall(s.menu);
    m = okM and m or '';
    -- backing out of a linkshell menu can land on the game's main menu (opened with it): that goes too
    local back = M.closing ~= nil and m == M.MAIN;
    if not s.on() or not (back or (M.NATIVE[m] and not M.leftToGame(m))) then M.closing = nil; return; end
    if M.gaveUp and now - M.gaveUp < M.AGAIN then return; end
    if not M.closing then
        M.closing, M.gaveUp = { t = now - M.RETRY - 1, tries = 0 }, nil;
        log('linkshell: the game\'s "%s" opened: closing it', m);
        pcall(M.open, nil);
    end
    local c = M.closing;
    if c.tries >= M.TRIES then
        log('linkshell: the game\'s "%s" would not close', m);
        M.closing, M.gaveUp = nil, now;
    elseif now - c.t >= M.RETRY and not s.busy() then
        c.t = now;
        if pcall(s.esc, m) then c.tries = c.tries + 1; end
    end
end

function M.tick()
    M.closeNative();
    M.msgTick();
end

return M;
