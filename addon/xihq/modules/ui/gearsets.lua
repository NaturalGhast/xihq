--[[
* XIHQ - gear sets, as FFXIV's, kept as the game's own equip sets: set N here is the game's equip set N,
* so a macro's /equipset N (and /lockstyleset N) still means the same set.
*
*   the game's sets   read from its own files, USER\<character>\es0.dat .. es9.dat (20 sets each, 200 in
*                     all): an 8-byte header, the MD5 of the rest, then 80 bytes a set: its name (16 bytes),
*                     then 16 slots (main .. back) of 4 bytes: bag << 2 | 1 (0: empty), its place in the bag,
*                     the item (u16)
*   XIHQ's changes   a set saved, renamed, linked to a glamour or deleted here is kept in XIHQ's settings
*                     (S.gearsets.sN) and wins over the game's: the game's own files are only ever read (the
*                     game keeps its sets in memory while it runs, so a write wouldn't reach it)
*   equipping         the game's equip-set request (0x051): up to 16 of { place in the bag, slot, bag }; a
*                     piece moved since the set was saved is found again by its item
*   glamour           a set may link another as its glamour (FFXIV's glamour plate): equipping it then locks
*                     the look to that set (0x053, mode 3: the items, as /lockstyleset sends them)
*
* /equipset N and /lockstyleset N go through XIHQ when set N has XIHQ's changes or a glamour link (so the
* game's macros get them); otherwise the game does them itself, as always.
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = { S = nil, saved = nil };

M.COUNT, M.PER_FILE = 200, 20;
M.SET_BYTES, M.HEADER = 80, 0x18;

local function game() return require('modules.ui.game'); end
local function get(t, k) return type(t) == 'table' and rawget(t, k) or nil; end
local function save() if M.saved then M.saved(); end end
M.now = function () return os.clock(); end

-- ------------------------------------------------------------------ the game's files

---The game's folder (where FFXiMain.dll is), or nil.
M.gameDir = function ()
    local ok, dir = pcall(function ()
        local ffi = require('ffi');
        pcall(ffi.cdef, [[
            void* GetModuleHandleA(const char* name);
            uint32_t GetModuleFileNameA(void* module, char* out, uint32_t size);
        ]]);
        local h = ffi.C.GetModuleHandleA('FFXiMain.dll');
        if h == nil then return nil; end
        local buf = ffi.new('char[520]');
        local n = ffi.C.GetModuleFileNameA(h, buf, 520);
        if n == 0 then return nil; end
        return (ffi.string(buf, n):gsub('[^\\/]+$', ''));
    end);
    return ok and dir or nil;
end

---Your character's folder of the game's settings (USER\<your id in hex>\), or nil.
M.userDir = function ()
    local dir = M.gameDir();
    if not dir then return nil; end
    local ok, id = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0); end);
    if not ok or not id or id == 0 then return nil; end
    return ('%sUSER\\%x\\'):format(dir, id);
end

M.readFile = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local s = f:read('*a');
    f:close();
    return s;
end

---The sets in one of the game's files: { [n] = { name, items = { [slot] = { bag, index, id } } } }, n from
---first (the file's first set's number).
function M.parse(s, first)
    local out = {};
    if type(s) ~= 'string' then return out; end
    for k = 0, M.PER_FILE - 1 do
        local o = M.HEADER + k * M.SET_BYTES;
        if #s < o + M.SET_BYTES then break; end
        local name = s:sub(o + 1, o + 16):gsub('%z.*$', '');
        local items, any = {}, false;
        for slot = 0, 15 do
            local p = o + 16 + slot * 4;
            local b0, idx = s:byte(p + 1), s:byte(p + 2);
            local id = s:byte(p + 3) + s:byte(p + 4) * 256;
            if b0 ~= 0 and id ~= 0 then
                items[slot] = { bag = bit.rshift(b0, 2), index = idx, id = id };
                any = true;
            end
        end
        if any then out[first + k] = { name = name, items = items }; end
    end
    return out;
end

local cache = { at = -100, sets = {} };

---The game's own sets (read again every few seconds: the game writes its files when you change a set there).
function M.gameSets(force)
    local t = M.now();
    if not force and t - cache.at < 5 then return cache.sets; end
    cache.at = t;
    local dir = M.userDir();
    local sets = {};
    if dir then
        for f = 0, M.COUNT / M.PER_FILE - 1 do
            for n, set in pairs(M.parse(M.readFile(('%ses%d.dat'):format(dir, f)), f * M.PER_FILE + 1)) do sets[n] = set; end
        end
    end
    cache.sets = sets;
    return sets;
end

-- ------------------------------------------------------------------ sets, with XIHQ's changes

local function mine()
    local t = get(M.S, 'gearsets');
    if type(t) ~= 'table' then t = {}; M.S.gearsets = t; end
    return t;
end
local function key(n) return 's' .. n; end

local function copyItems(items)
    local out = {};
    for slot, it in pairs(items or {}) do
        local s = tonumber(slot) or tonumber(tostring(slot):match('%d+'));
        if s and type(it) == 'table' then
            out[s] = { bag = rawget(it, 'bag'), index = rawget(it, 'index'), id = rawget(it, 'id') };
        end
    end
    return out;
end

---Set n as it stands: { n, name, items = { [slot] = { bag, index, id } }, glam, job, from = 'xihq' | 'game' },
---or nil when empty.
function M.get(n)
    local own = get(mine(), key(n));
    if own then
        if rawget(own, 'deleted') then return nil; end
        local items = copyItems(rawget(own, 'items'));
        local name = rawget(own, 'name');
        if next(items) == nil then
            local g = M.gameSets()[n];
            if not g then return nil; end
            items = g.items;
            name = name or g.name;
        end
        local icon = rawget(own, 'icon');
        return { n = n, name = name or ('Set %03d'):format(n), items = items, glam = tonumber(rawget(own, 'glam')),
            job = tonumber(rawget(own, 'job')), icon = type(icon) == 'string' and icon or nil,
            from = rawget(own, 'items') and 'xihq' or 'game' };
    end
    local g = M.gameSets()[n];
    if not g then return nil; end
    return { n = n, name = g.name, items = g.items, from = 'game' };
end

---The item a set is shown by (its icon on a hotbar): its main weapon, else its first piece. An id, or nil.
function M.iconItem(set)
    if not set or type(set.items) ~= 'table' then return nil; end
    for slot = 0, 15 do
        local it = set.items[slot];
        if it and it.id then return it.id; end
    end
    return nil;
end

---What a set is shown by: 'pic', a picture under the icons folder | 'job', its job | 'item', an item id; nil
---when it has none. Its own choice (set.icon: 'pic:REL', 'job', 'item:ID'), else its main weapon / first piece.
function M.iconOf(set)
    if not set then return nil; end
    local spec = set.icon or '';
    local rel = spec:match('^pic:(.+)$');
    if rel then return 'pic', rel; end
    if spec == 'job' and set.job then return 'job', set.job; end
    local id = tonumber(spec:match('^item:(%d+)$') or '');
    if id then return 'item', id; end
    local it = M.iconItem(set);
    if it then return 'item', it; end
    return nil;
end

---Every set there is, by number.
function M.list()
    local out = {};
    for n = 1, M.COUNT do
        local s = M.get(n);
        if s then out[#out + 1] = s; end
    end
    return out;
end

---The first number with no set.
function M.firstFree()
    for n = 1, M.COUNT do if not M.get(n) then return n; end end
    return nil;
end

local function own(n)
    local t = mine();
    local o = get(t, key(n));
    if type(o) ~= 'table' then o = {}; t[key(n)] = o; end
    o.deleted = nil;
    return o;
end

---Saves what you're wearing as set n (FFXIV's Reassign Gear, or a new set). name: kept if not given.
function M.saveCurrent(n, name)
    local g = game();
    local items = {};
    for slot = 0, 15 do
        local e = g.equipped(slot);
        if e then items['s' .. slot] = { bag = e.bag, index = e.index, id = e.id }; end
    end
    local was = M.get(n);
    local o = own(n);
    o.items = items;
    o.name = name or (was and was.name) or ('Set %03d'):format(n);
    local me = g.me();
    o.job = me and me.job or nil;
    save();
    return M.get(n);
end

function M.rename(n, name)
    local was = M.get(n);
    if not was then return false; end
    local o = own(n);
    o.name = (name or ''):sub(1, 15);
    if not o.items and was.from == 'game' then o.items = nil; end
    save();
    return true;
end

---Links set m as set n's glamour (nil: none).
function M.setGlam(n, m)
    if not M.get(n) then return false; end
    own(n).glam = m;
    save();
    return true;
end

---Sets what set n is shown by ('pic:REL', 'job', 'item:ID'; nil: its main weapon).
function M.setIcon(n, spec)
    if not M.get(n) then return false; end
    own(n).icon = spec;
    save();
    return true;
end

---Deletes set n (the game's own set n is hidden from here on, not changed).
function M.delete(n)
    local t = mine();
    t[key(n)] = { deleted = true };
    save();
end

---Swaps two set numbers (FFXIV's Move Set Up / Down, Reassign Set Number). Both are kept as XIHQ's.
function M.swap(a, b)
    local sa, sb = M.get(a), M.get(b);
    local function store(n, s)
        if not s then M.delete(n); return; end
        local items = {};
        for slot, it in pairs(s.items) do items['s' .. slot] = { bag = it.bag, index = it.index, id = it.id }; end
        mine()[key(n)] = { name = s.name, items = items, glam = s.glam, job = s.job, icon = s.icon };
    end
    store(a, sb);
    store(b, sa);
    save();
end

-- ------------------------------------------------------------------ equipping

---Where a set's piece is now: its saved place if the item is still there, else the first of that item in a bag
---gear can be worn from (and not taken already). nil when it's nowhere to be had.
function M.find(it, taken)
    local g = game();
    taken = taken or {};
    local ok, inv = pcall(function () return AshitaCore:GetMemoryManager():GetInventory(); end);
    if ok and inv then
        local at = inv:GetContainerItem(it.bag or 0, it.index or 0);
        if at and at.Id == it.id and not taken[(it.bag or 0) * 1000 + (it.index or 0)] then return it.bag, it.index; end
    end
    for bag in pairs(g.EQUIP_BAGS) do
        for _, x in ipairs(g.bagItems(bag)) do
            if x.id == it.id and not taken[bag * 1000 + x.index] then return bag, x.index; end
        end
    end
    return nil;
end

---A set's pieces as they can be put on now: { { slot, bag, index, id } }, and the names of those missing.
function M.resolve(set)
    local out, missing, taken = {}, {}, {};
    for slot = 0, 15 do
        local it = set.items[slot];
        if it then
            local bag, index = M.find(it, taken);
            if bag then
                taken[bag * 1000 + index] = true;
                out[#out + 1] = { slot = slot, bag = bag, index = index, id = it.id };
            else
                local r = game().itemRes(it.id);
                missing[#missing + 1] = r and game().text(r.Name) or ('Item ' .. it.id);
            end
        end
    end
    return out, missing;
end

---The equip-set request (0x051) for these pieces.
function M.equipBytes(pieces)
    local t = pkt.new(0x051, 0x48);
    pkt.u8(t, 0x04, math.min(16, #pieces));
    for k, p in ipairs(pieces) do
        if k > 16 then break; end
        local o = 0x08 + (k - 1) * 4;
        pkt.u8(t, o, p.index); pkt.u8(t, o + 1, p.slot); pkt.u8(t, o + 2, p.bag);
    end
    return t;
end

---The lockstyle request (0x053, mode 3) for these pieces.
function M.lockBytes(pieces)
    local t = pkt.new(0x053, 0x88);
    pkt.u8(t, 0x04, math.min(16, #pieces));
    pkt.u8(t, 0x05, 3);
    for k, p in ipairs(pieces) do
        if k > 16 then break; end
        local o = 0x08 + (k - 1) * 8;
        pkt.u8(t, o, p.index); pkt.u8(t, o + 1, p.slot); pkt.u8(t, o + 2, p.bag); pkt.u16(t, o + 4, p.id);
    end
    return t;
end

M.say = function (text) debug.log('gearsets: %s', text); pcall(function () game().say(text); end); end

---Locks your look to set n.
function M.lockstyle(n)
    local set = M.get(n);
    if not set then M.say(('There is no gear set %d.'):format(n)); return false; end
    local pieces = M.resolve(set);
    if #pieces == 0 then M.say(('Gear set %d: none of it is with you.'):format(n)); return false; end
    return pkt.send(0x053, M.lockBytes(pieces), ('lockstyle set %d'):format(n));
end

---Puts on set n (and its glamour, if linked). Returns true when asked of the server.
function M.equip(n)
    local set = M.get(n);
    if not set then M.say(('There is no gear set %d.'):format(n)); return false; end
    local pieces, missing = M.resolve(set);
    if #missing > 0 then M.say(('Gear set %d (%s): not with you: %s.'):format(n, set.name, table.concat(missing, ', '))); end
    local ok = #pieces > 0 and pkt.send(0x051, M.equipBytes(pieces), ('equip set %d (%s)'):format(n, set.name));
    M.last = n;
    if set.glam then M.lockstyle(set.glam); end
    return ok;
end

---True when XIHQ does /equipset n (and /lockstyleset n) rather than the game: the set has XIHQ's changes.
function M.mine(n)
    return get(mine(), key(n)) ~= nil;
end

---A command typed or run by a macro: /equipset N and /lockstyleset N go through XIHQ when the set is XIHQ's.
---True when it took the command.
function M.command(text)
    local cmd, n = (text or ''):lower():match('^%s*(/%a+)%s+(%d+)%s*$');
    n = tonumber(n);
    if not n or n < 1 or n > M.COUNT then return false; end
    if cmd == '/equipset' then
        if not M.mine(n) then M.last = n; return false; end
        M.equip(n);
        return true;
    elseif cmd == '/lockstyleset' then
        if not M.mine(n) then return false; end
        M.lockstyle(n);
        return true;
    end
    return false;
end

---The highest level any of a set's pieces needs (FFXIV shows its item level).
function M.level(set)
    local top = 0;
    for _, it in pairs(set.items) do
        local r = game().itemRes(it.id);
        if r and (r.Level or 0) > top then top = r.Level; end
    end
    return top;
end

function M.init(settings, saveFn)
    M.S, M.saved = settings, saveFn;
end

return M;
