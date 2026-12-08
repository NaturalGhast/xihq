--[[
* XIHQ - what the game's Key Items, Quests and Missions menus show.
*
* Key items: read from the client (IPlayer:HasKeyItem), names and descriptions from Ashita's resources.
* Ones that appear while you play are marked new until you look at them.
*
* Quests and missions: the server sends its logs in packet 0x056 when you arrive in a zone (and when one
* changes): a type word at 0x24 says which log, and 32 bytes at 0x04 hold it. Quest logs are bit fields (bit n
* = quest n), one packet for current and one for completed per area. Missions: type 0xFFFF carries your
* current ones (nation at 0x04, its mission at 0x08, Rise of the Zilart at 0x0C). The last of each is kept in
* the settings, so the journal has them after a reload. Names come from the server's scripts
* (lib/journalnames.lua, made by tools/gen_journal_names.py).
--]]

local names = require('lib.journalnames');
local debug = require('lib.debug');

local M = { S = nil, saved = nil };

-- Quest areas: the log's name and its two packet types (current, completed).
M.AREAS = {
    { log = 0,  name = "San d'Oria",        cur = 0x0050, done = 0x0090 },
    { log = 1,  name = 'Bastok',            cur = 0x0058, done = 0x0098 },
    { log = 2,  name = 'Windurst',          cur = 0x0060, done = 0x00A0 },
    { log = 3,  name = 'Jeuno',             cur = 0x0068, done = 0x00A8 },
    { log = 4,  name = 'Other Areas',       cur = 0x0070, done = 0x00B0 },
    { log = 5,  name = 'Outlands',          cur = 0x0078, done = 0x00B8 },
    { log = 6,  name = 'Aht Urhgan',        cur = 0x0080, done = 0x00C0 },
    { log = 7,  name = 'Crystal War',       cur = 0x0088, done = 0x00C8 },
    { log = 8,  name = 'Abyssea',           cur = 0x00E0, done = 0x00E8 },
    { log = 9,  name = 'Adoulin',           cur = 0x00F0, done = 0x00F8 },
    { log = 10, name = 'Coalition',         cur = 0x0100, done = 0x0108 },
};
M.CURRENT_MISSIONS = 0xFFFF;
M.NATIONS = { [0] = "San d'Oria", 'Bastok', 'Windurst' };

-- ---------------------------------------------------------------- saved state

-- The journal's part of the settings. Read with rawget: Ashita's settings tables carry methods.
local function J()
    local S = M.S;
    if not S then return {}; end
    local j = rawget(S, 'journal');
    if type(j) ~= 'table' then j = {}; S.journal = j; end
    if type(rawget(j, 'logs')) ~= 'table' then j.logs = {}; end
    if type(rawget(j, 'ki_new')) ~= 'table' then j.ki_new = {}; end
    return j;
end
M.J = J;

local dirtyAt;
local function changed()
    dirtyAt = dirtyAt or os.clock();
end

---Saves a moment after the last change (a zone-in brings a burst of logs).
function M.tick()
    if dirtyAt and os.clock() - dirtyAt > 1.5 then
        dirtyAt = nil;
        if M.saved then M.saved(); end
    end
end

-- ---------------------------------------------------------------- packets

local function hex(s) return (s:gsub('.', function (c) return ('%02X'):format(c:byte()); end)); end
local function unhex(h)
    return (tostring(h or ''):gsub('%x%x', function (b) return string.char(tonumber(b, 16)); end));
end

---packet_in: keeps the quest and mission logs the server sends.
function M.packet_in(e)
    if e.id ~= 0x056 or not e.data or #e.data < 0x26 then return; end
    local kind = e.data:byte(0x25) + e.data:byte(0x26) * 256;
    local body = e.data:sub(0x05, 0x24);
    local key = ('%04X'):format(kind);
    local j = J();
    if j.logs[key] ~= hex(body) then
        j.logs[key] = hex(body);
        changed();
    end
    if debug.on then debug.log('journal: log 0x%s = %s', key, hex(body)); end
end

---A log's 32 bytes (nil until the server has sent it).
function M.log(kind)
    local h = rawget(J().logs, ('%04X'):format(kind));
    if not h then return nil; end
    return unhex(h);
end

---The ids whose bits are set in a log.
function M.bits(body)
    local out = {};
    if not body then return out; end
    for i = 1, #body do
        local b = body:byte(i);
        for bit0 = 0, 7 do
            if bit.band(b, bit.lshift(1, bit0)) ~= 0 then out[#out + 1] = (i - 1) * 8 + bit0; end
        end
    end
    return out;
end

local function questName(log, id)
    local t = names.QUESTS[log];
    return (t and t[id]) or ('Quest ' .. id);
end

---An area's quests: { current = { {id, name}... }, done = {...}, known = whether the server sent them }.
function M.quests(area)
    local cur, done = M.log(area.cur), M.log(area.done);
    local out = { current = {}, done = {}, known = cur ~= nil or done ~= nil };
    for _, id in ipairs(M.bits(cur)) do out.current[#out.current + 1] = { id = id, name = questName(area.log, id) }; end
    for _, id in ipairs(M.bits(done)) do out.done[#out.done + 1] = { id = id, name = questName(area.log, id) }; end
    table.sort(out.current, function (a, b) return a.name < b.name; end);
    table.sort(out.done, function (a, b) return a.name < b.name; end);
    return out;
end

local function u16(s, o) return s:byte(o + 1) + s:byte(o + 2) * 256; end
local function u32(s, o) return u16(s, o) + u16(s, o + 2) * 65536; end

local function missionName(log, id)
    if id == 0xFFFF then return nil; end
    local t = names.MISSIONS[log];
    return (t and t[id]) or ('Mission ' .. id);
end

---Your current missions: { known, list = { { story, name } } } (from the server's 0xFFFF log; offsets in the
---packet start at 0x04, so body offset = packet offset - 4).
function M.missions()
    local body = M.log(M.CURRENT_MISSIONS);
    local out = { known = body ~= nil, list = {} };
    if not body or #body < 12 then return out; end
    local nation = u32(body, 0x04 - 4);
    local nm = u16(body, 0x08 - 4);
    local zm = u16(body, 0x0C - 4);
    if M.NATIONS[nation] then
        out.list[#out.list + 1] = { story = M.NATIONS[nation] .. ' Missions', name = missionName(nation, nm) or 'None' };
    end
    out.list[#out.list + 1] = { story = 'Rise of the Zilart', name = missionName(3, zm) or 'None' };
    return out;
end

-- ---------------------------------------------------------------- key items

M.KI_MAX = 4096;

local scan = { at = -10, owned = {}, list = {}, first = true };

local function rm() return AshitaCore:GetResourceManager(); end

-- Ashita gives the game's Shift-JIS: as UTF-8 (lib/encoding.display), so the note of mounts' names matches.
local okEnc, enc = pcall(require, 'lib.encoding');
local function kiString(tbl, id)
    local ok, v = pcall(function () return rm():GetString(tbl, id); end);
    if ok and type(v) == 'string' and v ~= '' then return okEnc and enc.display(v) or v; end
    return nil;
end

-- Groups as FFXI's key item menu roughly sorts them, from the item's name.
local function group(name)
    local n = name:lower();
    if n:find('^map of') or n:find(' map$') then return 'Maps'; end
    if n:find('claim slip') then return 'Claim Slips'; end
    if name:find('^\226\153\170') or n:find('companion') then return 'Mounts'; end   -- names starting with a note
    if n:find('pass$') or n:find('permit') or n:find('pass ') or n:find('gate crystal') then return 'Passes and Permits'; end
    return 'Other';
end
M.group = group;
M.GROUPS = { 'Other', 'Passes and Permits', 'Maps', 'Mounts', 'Claim Slips' };

---Every key item you have: { id, name, desc, group, new }, sorted by name. Read again once a second.
function M.keyItems()
    local now = os.clock();
    if now - scan.at < 1 then return scan.list; end
    scan.at = now;
    local p = AshitaCore:GetMemoryManager():GetPlayer();
    if not p then return scan.list; end
    local j = J();
    local owned, list = {}, {};
    for id = 1, M.KI_MAX - 1 do
        local ok, has = pcall(p.HasKeyItem, p, id);
        if ok and has == true then
            owned[id] = true;
            -- one that wasn't there at the last look (not on the first look after loading)
            if not scan.first and not scan.owned[id] then
                j.ki_new[tostring(id)] = os.time();
                changed();
            end
            local name = kiString('keyitems.names', id) or ('Key item ' .. id);
            -- mounts' names start with a note the fonts don't have
            list[#list + 1] = { id = id, name = (name:gsub('^\226\153\170', '')), group = group(name),
                new = rawget(j.ki_new, tostring(id)) ~= nil };
        end
    end
    scan.first = false;
    scan.owned = owned;
    table.sort(list, function (a, b) return a.name:lower() < b.name:lower(); end);
    scan.list = list;
    return list;
end

---A key item's description (nil when the resources have none).
function M.kiDescription(id)
    return kiString('keyitems.descriptions', id);
end

---You've looked at a new key item: no longer new.
function M.seen(id)
    local j = J();
    if rawget(j.ki_new, tostring(id)) then
        j.ki_new[tostring(id)] = nil;
        for _, k in ipairs(scan.list) do if k.id == id then k.new = false; end end
        changed();
    end
end

return M;
