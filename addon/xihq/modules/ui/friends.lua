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
*
* Add: the game's own /befriend (everywhere). Remove: FFXI has none (retail removes friends in PlayOnline's
* Friend List). On XI Forever, your own world on this PC (lib/foreverdb), XIHQ deletes the friendship in the
* world's database, both ways, and hides that friend at once. PlayOnline keeps its copy until the game restarts:
* the friend stays hidden (per character) until the game's own list no longer has them.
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

---The list, read again at most twice a second; nil when XIHQ can't find it. Friends removed are left out.
function M.list()
    local t = M.now();
    local c = M.cache;
    if c.at and t >= c.at and t - c.at < M.EVERY then return c.list; end
    c.at, c.list = t, M.readAll();
    if c.list then
        c.list = M.unhidden(c.list);
        for _, e in ipairs(c.list) do M.merge(e); end
        pcall(M.lookups, c.list);
    end
    return c.list;
end

-- ---------------------------------------------------------------- add and remove

M.NOTE = "Remove friends in PlayOnline's Friend List.";   -- where XIHQ can't remove one

-- Seams (tests)
M.db = function () return require('lib.foreverdb'); end
M.me = function ()
    local p = AshitaCore:GetMemoryManager():GetParty();
    return p:GetMemberName(0) or '', p:GetMemberServerId(0) or 0;
end
M.run = function (cmd) AshitaCore:GetChatManager():QueueCommand(1, cmd); end
M.say = function (msg) print('[XIHQ] ' .. msg); end
M.hideFile = function (who)
    return AshitaCore:GetInstallPath() .. 'config\\addons\\xihq\\friends-removed-' .. who:lower() .. '.txt';
end

M.removed = nil;   -- [name, lower case] = true: removed, still in PlayOnline's copy (this character's)
M.removedFor = nil;

local function removedSet()
    local ok, who = pcall(M.me);
    who = ok and who or '';
    if M.removed and M.removedFor == who then return M.removed, who; end
    M.removed, M.removedFor = {}, who;
    if who ~= '' then
        local db = M.db();
        local text = db.read(M.hideFile(who)) or '';
        for n in text:gmatch('[^\r\n]+') do M.removed[n:lower()] = true; end
    end
    return M.removed, who;
end

local function saveRemoved(set, who)
    if who == '' then return; end
    local names = {};
    for n in pairs(set) do names[#names + 1] = n; end
    table.sort(names);
    local db = M.db();
    if #names == 0 then db.delete(M.hideFile(who)); else db.write(M.hideFile(who), table.concat(names, '\n') .. '\n'); end
end

---The list without the friends removed; a removed friend the game's list no longer has is forgotten.
function M.unhidden(list)
    local set, who = removedSet();
    if next(set) == nil then return list; end
    local out, seen = {}, {};
    for _, e in ipairs(list) do
        local k = e.name:lower();
        seen[k] = true;
        if not set[k] then out[#out + 1] = e; end
    end
    local gone = false;
    for k in pairs(set) do if not seen[k] then set[k] = nil; gone = true; end end
    if gone then saveRemoved(set, who); end
    return out;
end

---Their entry when they're on your Friend List (removed ones aren't).
function M.friend(name)
    local k = tostring(name or ''):lower();
    if k == '' then return nil; end
    for _, e in ipairs(M.list() or {}) do if e.name:lower() == k then return e; end end
    return nil;
end

---Whether XIHQ can remove a friend here (XI Forever, your own world on this PC).
function M.canRemove()
    local ok, r = pcall(function () return M.db().available(); end);
    return ok and r == true;
end

---Asks them to be your friend: the game's /befriend.
function M.add(name)
    name = tostring(name or '');
    if not name:match('^%a+$') then return false; end
    pcall(function () require('modules.chat.init').leaveNextLine(); end);   -- its request line stays the game's
    M.run('/befriend ' .. name);
    return true;
end

---Removes a friend (XI Forever only): both ways in the world's database, hidden here at once.
function M.remove(e)
    if not e or not M.canRemove() then return false; end
    local acc = tonumber(e.account);
    local okM, _, myId = pcall(M.me);
    myId = okM and tonumber(myId) or 0;
    if not acc or acc <= 0 or acc % 1 ~= 0 or myId <= 0 or myId % 1 ~= 0 then return false; end
    local me = ('(SELECT accid FROM chars WHERE charid=%d)'):format(myId);
    local sql = ('DELETE FROM accounts_friends WHERE blacklist=0 AND ((accid=%s AND friend_accid=%d) OR '
        .. '(accid=%d AND friend_accid=%s));'):format(me, acc, acc, me);
    local set, who = removedSet();
    local k = e.name:lower();
    set[k] = true;
    saveRemoved(set, who);
    M.cache.at = nil;
    local ok = M.db().run(sql, function (done)
        if done then
            M.say(('%s removed. Both of you restart the game for it to take full effect.'):format(e.name));
        else
            set[k] = nil; saveRemoved(set, who); M.cache.at = nil;
            M.say(("Couldn't remove %s."):format(e.name));
        end
    end);
    if not ok then set[k] = nil; saveRemoved(set, who); M.cache.at = nil; return false; end
    return true;
end

-- /befriend's request: the game opens its line (LINE) with the name in it, sent with Enter, dropped with Esc.
-- It stays open, hidden (modules/ui nativeHidden), while XIHQ's box asks Send / Cancel; the answer is that
-- line's own Enter or Esc (in the game's key state, as the game reads a key).
M.LINE = 'msgline';
M.asking = nil;   -- { name, at } while XIHQ asks
M.menu = function () return require('lib.gamestate').menu(); end
M.tap = function (dik) require('modules.keys.init').tap(dik, 3); end
M.confirm = function () return require('modules.ui.confirm'); end

---The game's line for /befriend opened (its text: the name): XIHQ asks.
function M.lineOpened(text)
    local name = tostring(text or ''):match('^%s*(%a+)') or '';
    M.asking = { name = name, at = M.now() };
    local q = name ~= '' and ('Send a friend request to %s?'):format(name) or 'Send the friend request?';
    M.confirm().ask(q, 'Send', 'Cancel', function (yes)
        M.asking = nil;
        M.tap(yes and 0x1C or 0x01);   -- Enter sends it, Esc drops it
    end);
end

-- ---------------------------------------------------------------- requests to you (XI Forever)

-- Someone's /befriend leaves a row on their list only (pending); the game doesn't tell you. XIHQ asks the
-- world's database (lib/foreverdb, your own world on this PC only) every M.POLL s and when Social opens.
M.POLL = 60;
M.req = { list = {}, at = nil, busy = false };   -- list: { { account, name } }

local function myChar()
    local ok, _, id = pcall(M.me);
    id = ok and tonumber(id) or 0;
    return (id > 0 and id % 1 == 0) and id or nil;
end
local function meSql(id) return ('(SELECT accid FROM chars WHERE charid=%d)'):format(id); end

---Asks the database for requests to you (force: now; else when M.POLL s have gone). True when asked.
function M.pollRequests(force)
    local t = M.now();
    if M.req.busy or (not force and M.req.at and t - M.req.at < M.POLL) then return false; end
    M.req.at = t;
    local id = myChar();
    if not id or not M.canRemove() then M.req.list = {}; return false; end
    local sql = ('SELECT f.accid, (SELECT charname FROM chars WHERE accid=f.accid ORDER BY lastupdate DESC LIMIT 1) '
        .. 'FROM accounts_friends f WHERE f.blacklist=0 AND f.pending=1 AND f.friend_accid=%s;'):format(meSql(id));
    M.req.busy = true;
    local ok = M.db().query(sql, function (rows)
        M.req.busy = false;
        if not rows then return; end
        local list = {};
        for _, r in ipairs(rows) do
            local acc, name = tonumber(r[1]), r[2] or '';
            if acc and acc > 0 and name:match('^%a+$') then list[#list + 1] = { account = acc, name = name }; end
        end
        M.req.list = list;
    end);
    if not ok then M.req.busy = false; end
    return ok;
end

---The requests to you ({ { account, name } }); none off XI Forever.
function M.requests() return M.req.list; end

---Whether a request waits (Social's and the Friend List's dot).
function M.waiting() return #M.req.list > 0; end

local function answered(r, sql, done, fail)
    local id = myChar();
    local acc = tonumber(r and r.account);
    if not id or not acc or acc <= 0 or acc % 1 ~= 0 or not tostring(r.name):match('^%a+$') or not M.canRemove() then
        return false;
    end
    local list = {};
    for _, e in ipairs(M.req.list) do if e.account ~= acc then list[#list + 1] = e; end end
    M.req.list = list;
    local ok = M.db().run(sql(id, acc), function (good)
        M.cache.at, M.req.at = nil, nil;
        M.say(good and done or fail);
    end);
    if not ok then M.req.at = nil; return false; end
    return true;
end

---Accepts a request: both of you friends (theirs no longer pending, yours added).
function M.accept(r)
    return answered(r, function (id, acc)
        return ('UPDATE accounts_friends SET pending=0 WHERE blacklist=0 AND ((accid=%d AND friend_accid=%s) OR '
            .. '(accid=%s AND friend_accid=%d)); INSERT IGNORE INTO accounts_friends '
            .. '(accid,blacklist,list_index,friend_accid,display_order,name,pending) SELECT c.accid,0,'
            .. '(SELECT COALESCE(MAX(f.list_index)+1,0) FROM accounts_friends f WHERE f.accid=c.accid AND f.blacklist=0),'
            .. "%d,0,'%s',0 FROM chars c WHERE c.charid=%d;"):format(acc, meSql(id), meSql(id), acc, acc, r.name, id);
    end, ('%s added. Both of you restart the game for it to take full effect.'):format(tostring(r and r.name)),
        ("Couldn't add %s."):format(tostring(r and r.name)));
end

---Declines a request: their pending row deleted.
function M.decline(r)
    return answered(r, function (id, acc)
        return ('DELETE FROM accounts_friends WHERE blacklist=0 AND pending=1 AND accid=%d AND friend_accid=%s;')
            :format(acc, meSql(id));
    end, ('Request from %s declined.'):format(tostring(r and r.name)),
        ("Couldn't decline %s's request."):format(tostring(r and r.name)));
end

function M.tick()
    if #M.db().jobs > 0 then M.db().tick(); end
    if not M.req.busy and (M.req.at == nil or M.now() - M.req.at >= M.POLL) then pcall(M.pollRequests); end
    if M.asking then   -- the line closed some other way (Enter or Esc at the keyboard): the box goes too
        local ok, m = pcall(M.menu);
        if ok and m ~= M.LINE and M.now() - M.asking.at > 0.5 then
            M.asking = nil;
            pcall(function () M.confirm().dropOwn(); end);
        end
    end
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
