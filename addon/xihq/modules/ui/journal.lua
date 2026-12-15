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
* the settings, so the journal has them after a reload.
*
* Text: the game's own quest and mission logs (what its menus show), read from the client's files when the
* journal first needs them: one d_msg table per quest area and per storyline (file ids below, found through
* FTABLE). An entry is (id, name, text). Quest ids are the log's bit numbers. Missions: the nations, Zilart,
* ToAU, WotG and the add-on scenarios key by mission id; CoP, SoA and RoV by a progress value, the same one
* the server sends, with chapters (no "__") and steps ("__" per level) in file order. Names fall back to the
* server's scripts (lib/journalnames.lua, made by tools/gen_journal_names.py) when the files can't be read.
--]]

local names = require('lib.journalnames');
local debug = require('lib.debug');
local okEv, evdata = pcall(require, 'lib.eventdata');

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
M.rev = 0;   -- counts changes to the logs and choices: what's built from them (the Duty Tracker) is built again
local function changed()
    dirtyAt = dirtyAt or os.clock();
    M.rev = M.rev + 1;
end
M.changed = changed;

---The Duty Tracker's part of the settings: { story (the storyline shown), area (the quest area's log),
---quests (how many shown, 0-5) }.
M.DUTY_QUESTS = 5;
function M.duty()
    local S = M.S;
    if not S then return { quests = M.DUTY_QUESTS }; end
    local d = rawget(S, 'duty');
    if type(d) ~= 'table' then d = {}; S.duty = d; end
    if tonumber(rawget(d, 'quests')) == nil then d.quests = M.DUTY_QUESTS; end
    return d;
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

-- ---------------------------------------------------------------- the game's log text

-- The client's d_msg tables: quest log -> file id, mission log -> file id.
M.QUEST_FILES = { [0] = 55706, 55707, 55708, 55709, 55710, 55711, 55712, 55722, 55713, 55739, 55740 };
M.MISSION_FILES = { [0] = 55715, 55716, 55717, 55718, 55721, 55723, 55719, 55720, 55724, 55735, 55736, 55737,
    55738, 55741, 55742 };
M.PROGRESS = { [6] = true, [12] = true, [13] = true };   -- logs keyed by a progress value, not a mission id

-- Seams (tests): an entry of a d_msg file by index (its fields, text already UTF-8), and that text as XIHQ
-- draws it (lib/encoding.display: full-width and other signs the fonts lack in plain forms).
local okTx, textEnc = pcall(require, 'lib.encoding');
M.entry = function (fid, k) if okEv then return evdata.dmsgEntry(fid, k); end return nil; end
M.plain = function (s)
    if okTx and textEnc.display then return textEnc.display(s); end
    if okEv and evdata.ascii then return evdata.ascii(s); end
    return s;
end

local tables = {};   -- file id -> { list = { {id, name, text, depth} }, byId = { id -> entry } }, or false

---A d_msg table's entries in file order, or nil when the file can't be read.
function M.table(fid)
    if not fid then return nil; end
    local t = tables[fid];
    if t ~= nil then return t or nil; end
    t = { list = {}, byId = {} };
    for k = 0, 4095 do
        local ok, f = pcall(M.entry, fid, k);
        if not ok or not f then break; end
        if type(f[1]) == 'number' and type(f[2]) == 'string' then
            local raw = M.plain(f[2]);
            local lead = raw:match('^[_+]*');
            local e = { id = f[1], name = raw:sub(#lead + 1), text = type(f[3]) == 'string' and M.plain(f[3]) or '',
                        depth = select(2, lead:gsub('__', '')), k = #t.list + 1 };
            t.list[#t.list + 1] = e;
            t.byId[e.id] = t.byId[e.id] or e;
        end
    end
    if #t.list == 0 then t = false; end
    tables[fid] = t;
    if debug.on then debug.log('journal: file %d %s', fid, t and (#t.list .. ' entries') or 'not read'); end
    return t or nil;
end
function M.forget() tables = {}; M.rev = M.rev + 1; end

---The game's text cut into blocks: { { label = 'Summary' } | { text = '...' } }. A line starting with a space
---goes on the one before (a hyphen at a line's end joins without one); "Word:" alone on a line is a label.
function M.blocks(text)
    local out, cur = {}, nil;
    local function flush()
        if not cur then return; end
        local label = cur:match('^([%a][%w ]*):$');
        out[#out + 1] = label and { label = label } or { text = cur };
        cur = nil;
    end
    for line in ((text or '') .. '\n'):gmatch('([^\n]*)\n') do
        line = line:gsub('%s+$', '');
        local body = line:match('^%s+(.*)$');
        if line == '' then
            flush();
        elseif body and cur and not cur:match('^[%a][%w ]*:$') then
            cur = cur:match('%a%-$') and (cur .. body) or (cur .. ' ' .. body);
        else
            flush();
            cur = body or line;
        end
    end
    flush();
    return out;
end

---What to do, in a line or two: the text after the first label (Summary, Mission Orders, Objective,
---Assignment), else the first text. Nil when there is none.
function M.objective(blocks)
    local first, afterLabel;
    for _, b in ipairs(blocks or {}) do
        if b.label then afterLabel = true;
        elseif b.text then
            if afterLabel then return b.text; end
            first = first or b.text;
        end
    end
    return first;
end

local function questName(log, id)
    local t = M.table(M.QUEST_FILES[log]);
    local e = t and t.byId[id];
    if e and e.name ~= '' then return e.name; end
    local n = names.QUESTS[log];
    return n and n[id] or nil;
end
M.questName = questName;

---A quest's text from the game's log: { name, blocks }, or nil (no file, or no entry for it).
function M.questText(log, id)
    local t = M.table(M.QUEST_FILES[log]);
    local e = t and t.byId[id];
    if not e then return nil; end
    return { name = e.name, blocks = M.blocks(e.text) };
end

---An area's quests: { current = { {id, name}... }, done = {...}, known = whether the server sent them }.
---Bits with no quest in the game's log (Adoulin 39-45 on retail: flags the server keeps) are left out, as the
---game's own menu does.
function M.quests(area)
    local cur, done = M.log(area.cur), M.log(area.done);
    local out = { current = {}, done = {}, known = cur ~= nil or done ~= nil };
    local function add(list, id, isDone)
        local name = questName(area.log, id);
        if name then list[#list + 1] = { id = id, log = area.log, name = name, done = isDone or nil }; end
    end
    for _, id in ipairs(M.bits(cur)) do add(out.current, id); end
    for _, id in ipairs(M.bits(done)) do add(out.done, id, true); end
    table.sort(out.current, function (a, b) return a.name < b.name; end);
    table.sort(out.done, function (a, b) return a.name < b.name; end);
    return out;
end

local function u16(s, o) return s:byte(o + 1) + s:byte(o + 2) * 256; end
local function u32(s, o) return u16(s, o) + u16(s, o + 2) * 65536; end

---A mission from the game's log: { name, blocks, chapter, steps = { names under the mission } }, or nil.
---Logs keyed by id need that id; progress logs take the last entry at or before the value (a chapter's
---heading, which has no text, only when nothing else is there).
function M.missionAt(log, value)
    local t = M.table(M.MISSION_FILES[log]);
    if not t or not value or value == 0xFFFF then return nil; end
    local pick;
    if M.PROGRESS[log] then
        for _, e in ipairs(t.list) do
            if e.id <= value and (not pick or e.id >= pick.id) then
                if not pick or e.id > pick.id or e.depth > 0 or e.text:match('%S') then pick = e; end
            end
        end
    else
        pick = t.byId[value];
    end
    if not pick then return nil; end
    -- what it's under: the nearest entry before it at each lower depth
    local chain, want = { pick }, pick.depth;
    for k = pick.k - 1, 1, -1 do
        if want <= 0 then break; end
        local e = t.list[k];
        if e.depth < want then table.insert(chain, 1, e); want = e.depth; end
    end
    local out = { blocks = {}, steps = {} };
    local first = 1;
    if #chain > 1 and chain[1].depth == 0 then out.chapter = chain[1].name; first = 2; end
    out.name = chain[first].name;
    for k = first + 1, #chain do out.steps[#out.steps + 1] = chain[k].name; end
    for k = #chain, first, -1 do   -- the most particular text there is
        if chain[k].text:match('%S') then out.blocks = M.blocks(chain[k].text); break; end
    end
    return out;
end

local function missionName(log, id)
    if id == 0xFFFF then return nil; end
    local m = M.missionAt(log, id);
    if m then return m.name; end
    local t = names.MISSIONS[log];
    return (t and t[id]) or ('Mission ' .. id);
end

-- Current missions, as the server packs them (packet offsets; the body starts at 0x04). 0xFFFF: nation (u32
-- 0x04) and its mission 0x08, Zilart 0x0C, CoP 0x10, the add-on scenarios 0x18 (ACP, AMK and ASA four bits
-- each, low first), SoA 0x1C (110 + 2 x id), RoV 0x20 (108 + id). 0xFFFE: ToAU 0x04, WotG 0x08.
M.CURRENT_EXP = 0xFFFE;
M.STORIES = {
    { log = 3,  name = 'Rise of the Zilart',           pkt = 0xFFFF, at = 0x0C },
    { log = 6,  name = 'Chains of Promathia',          pkt = 0xFFFF, at = 0x10 },
    { log = 4,  name = 'Treasures of Aht Urhgan',      pkt = 0xFFFE, at = 0x04 },
    { log = 5,  name = 'Wings of the Goddess',         pkt = 0xFFFE, at = 0x08 },
    { log = 9,  name = 'A Crystalline Prophecy',       pkt = 0xFFFF, at = 0x18, nib = 0 },
    { log = 10, name = "A Moogle Kupo d'Etat",         pkt = 0xFFFF, at = 0x18, nib = 1 },
    { log = 11, name = 'A Shantotto Ascension',        pkt = 0xFFFF, at = 0x18, nib = 2 },
    { log = 12, name = 'Seekers of Adoulin',           pkt = 0xFFFF, at = 0x1C },
    { log = 13, name = "Rhapsodies of Vana'diel",      pkt = 0xFFFF, at = 0x20 },
};

---Your current missions: { known, list = { { story, log, value, name, current } } }; current is nil when
---that story hasn't begun. Stories whose packet hasn't come are left out.
function M.missions()
    local body = M.log(M.CURRENT_MISSIONS);
    local out = { known = body ~= nil, list = {} };
    if not body or #body < 12 then return out; end
    local nation = u32(body, 0x04 - 4);
    local function add(story, log, value)
        local name = missionName(log, value);
        out.list[#out.list + 1] = { story = story, log = log, value = value, name = name or 'None', current = name ~= nil };
    end
    if M.NATIONS[nation] then add(M.NATIONS[nation] .. ' Missions', nation, u16(body, 0x08 - 4)); end
    local exp = M.log(M.CURRENT_EXP);
    for _, st in ipairs(M.STORIES) do
        local b = st.pkt == M.CURRENT_EXP and exp or body;
        if b and #b >= st.at - 4 + 2 then
            local v = u16(b, st.at - 4);
            if st.nib then v = bit.band(bit.rshift(v, 4 * st.nib), 0x0F); end
            add(st.name, st.log, v);
        end
    end
    return out;
end

-- ---------------------------------------------------------------- finished storylines

-- A storyline is finished by the game's own mission log (read from the client's files, kept here):
-- - lines keyed by a value end on an entry of their own (no orders): Zilart 31 (The Last Verse), Promathia 850
--   (The Last Verse), the add-on scenarios 11 / 14 / 14 ("(Fin.)"), Adoulin 999 ("fin"); Rhapsodies has none
--   (still running), so it never ends;
-- - the nations, Aht Urhgan and Goddess end when their last mission is complete: the completed-missions logs
--   (0x00D0: San d'Oria, Bastok, Windurst, Zilart, 8 bytes each; 0x00D8: Aht Urhgan at 0, Goddess at 0x10),
--   last missions 23 (each nation's 9-2), 30 (Zilart: Awakening), 47 (Eternal Mercenary), 53 (Lest We Forget).
M.END_VALUE = { [3] = 31, [6] = 850, [9] = 11, [10] = 14, [11] = 14, [12] = 999 };
M.LAST_MISSION = {
    [0] = { kind = 0x00D0, at = 0x00, id = 23 }, [1] = { kind = 0x00D0, at = 0x08, id = 23 },
    [2] = { kind = 0x00D0, at = 0x10, id = 23 }, [3] = { kind = 0x00D0, at = 0x18, id = 30 },
    [4] = { kind = 0x00D8, at = 0x00, id = 47 }, [5] = { kind = 0x00D8, at = 0x10, id = 53 },
};

---Whether a storyline (a missions().list entry: log, value) is finished.
function M.finished(it)
    if not it then return false; end
    if M.END_VALUE[it.log] and it.value == M.END_VALUE[it.log] then return true; end
    local last = M.LAST_MISSION[it.log];
    if not last then return false; end
    local body = M.log(last.kind);
    local byte = body and body:byte(last.at + math.floor(last.id / 8) + 1);
    return byte ~= nil and bit.band(byte, bit.lshift(1, last.id % 8)) ~= 0;
end

-- ---------------------------------------------------------------- first choices

---Your nation (0 San d'Oria, 1 Bastok, 2 Windurst): the game's own player data, else the current missions'
---packet; nil when neither knows. A seam for the tests.
M.nation = function ()
    local ok, n = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer():GetNation(); end);
    n = ok and tonumber(n) or nil;
    if n and M.NATIONS[n] then return n; end
    local body = M.log(M.CURRENT_MISSIONS);
    if body and #body >= 4 then
        n = u32(body, 0);
        if M.NATIONS[n] then return n; end
    end
    return nil;
end

---With nothing picked yet: the storyline to show from list (missions().list entries, in release order: your
---nation's first): yours, else the first. Its index, or nil for an empty list.
function M.homeStory(list)
    if not list or #list == 0 then return nil; end
    local n = M.nation();
    for i, it in ipairs(list) do if n and it.log == n and it.story:find(' Missions$') then return i; end end
    return 1;
end

---With nothing picked yet: the quest area to show (an index into AREAS, release order): your nation's when it
---has quests under way, else the first that has, else your nation's (or the first).
function M.homeArea()
    local n = M.nation();
    local home;
    for i, a in ipairs(M.AREAS) do if n and a.log == n then home = i; end end
    if home and #M.quests(M.AREAS[home]).current > 0 then return home; end
    for i, a in ipairs(M.AREAS) do if #M.quests(a).current > 0 then return i; end end
    return home or 1;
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

---A key item's name for a list: the client's files hold only the in-sentence form ("job gesture: summoner",
---"Holla gate crystal"), so its first letter is made a capital, as a list or a title shows it. Proper nouns are
---already capitals; nothing else is touched. The mounts' note is left off.
function M.kiName(raw)
    return require('lib.xichars').capFirst((tostring(raw or ''):gsub('^\226\153\170', '')));
end

---Read the key items again on the next look (tests).
function M.forgetKeyItems() scan.at = -10; end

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
            list[#list + 1] = { id = id, name = M.kiName(name), group = group(name),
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
