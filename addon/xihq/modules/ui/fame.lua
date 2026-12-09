--[[
* XIHQ - your fame, for the Character window's Reputation page.
*
* FFXI never sends fame to the client as such (no packet field, nothing in Ashita's player), so it comes from:
*   * The game's own fame checkers, for every player: talking to one starts an event whose number (or a
*     number parameter) is your fame there (the server's scripts/zones/<zone>/npcs/<name>.lua). XIHQ reads the
*     event packet (S2C 0x032 / 0x034) when you do, and keeps what it learned per character and server.
*   * The server, on XI Forever when the character editor's server half (xifedit.lua, a separate install) is
*     there: "!xifedit query fame" over the add-on channel (packet 0x1F0, no echo in chat) answers
*     "xifedit:fame|<area>=<points>/<level>,..."; an older editor only answers "!xifedit state" (four areas).
*     "!getfame" (the server's GM command) answers "Area N (NAME): points (Level: n)" for GM characters.
*     When neither answers, the server is taken to have neither, and nothing more is asked of it.
* While XIHQ waits for the server's answers they are kept out of the chat log.
--]]

local pkt = require('modules.ui.pkt');

local M = {};

-- FFXI's fame levels, 1 to 9, by points (the server's xi.data.fame.rankPoints).
M.POINTS = { 0, 50, 125, 225, 325, 425, 488, 550, 613 };

M.GROUPS = { 'Nations', 'Other Towns', 'Abyssea', 'Ulbuka' };

-- Every fame area the server keeps (xi.fameArea), with the key the character editor names it by.
M.AREAS = {
    { id = 0,  group = 1, key = 'sandoria', name = "San d'Oria" },
    { id = 1,  group = 1, key = 'bastok',   name = 'Bastok' },
    { id = 2,  group = 1, key = 'windurst', name = 'Windurst' },
    { id = 3,  group = 2,                   name = 'Jeuno' },
    { id = 4,  group = 2,                   name = 'Selbina / Rabao' },
    { id = 5,  group = 2, key = 'norg',     name = 'Norg' },
    { id = 6,  group = 3, name = 'Konschtat' },
    { id = 7,  group = 3, name = 'Tahrongi' },
    { id = 8,  group = 3, name = 'La Theine' },
    { id = 9,  group = 3, name = 'Misareaux' },
    { id = 10, group = 3, name = 'Vunkerl' },
    { id = 11, group = 3, name = 'Attohwa' },
    { id = 12, group = 3, name = 'Altepa' },
    { id = 13, group = 3, name = 'Grauberg' },
    { id = 14, group = 3, name = 'Uleguerand' },
    { id = 15, group = 4, key = 'adoulin', name = 'Adoulin' } };
local BY_KEY = {};
for _, a in ipairs(M.AREAS) do if a.key then BY_KEY[a.key] = a; end end

-- The fame checkers: zone, NPC, the area, and how the event says it (an event number from first to last,
-- the level counted from level1 there; or an event whose parameter holds points or the level).
M.CHECKERS = {
    { zone = 230, npc = 'Namonutice',      place = 'Southern San d\'Oria', area = 0,  event = 31,  points = 0 },
    { zone = 236, npc = 'Flaco',           place = 'Port Bastok',          area = 1,  first = 211, last = 219, level1 = 211 },
    { zone = 238, npc = 'Zabirego-Hajigo', place = 'Windurst Waters',      area = 2,  first = 688, last = 695, level1 = 688, max = 784 },
    { zone = 250, npc = 'Ney Hiparujah',   place = 'Kazham',               area = 2,  first = 252, last = 260, level1 = 252 },
    { zone = 245, npc = 'Mendi',           place = 'Lower Jeuno',          area = 3,  event = 82,  points = 0 },
    { zone = 247, npc = 'Waylea',          place = 'Rabao',                area = 4,  first = 57,  last = 65,  level1 = 57 },
    { zone = 252, npc = 'Vaultimand',      place = 'Norg',                 area = 5,  first = 100, last = 108, level1 = 100 },
    { zone = 257, npc = 'Iyvah Halohm',    place = 'Eastern Adoulin',      area = 15, event = 562, level = 1 },
};

---Who to ask about an area: "Flaco, Port Bastok", or nil when no one says it.
function M.checker(area)
    for _, c in ipairs(M.CHECKERS) do
        if c.area == area then return c.npc .. ', ' .. c.place; end
    end
    return nil;
end

M.WAIT = 6;          -- seconds the server's answers are waited for (and kept out of the chat log)
M.STALE = 120;       -- the page asks again when it opens after this long

-- Seams for tests.
M.clock = os.clock;
-- On XI Forever the server may have the character editor (lib/serverprofile); elsewhere nothing is sent.
M.available = function () return require('lib.serverprofile').feature('xifedit'); end
M.zone = function () return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end
M.npcName = function (index) return AshitaCore:GetMemoryManager():GetEntity():GetName(index); end
M.me = function () return (require('modules.ui.game').me() or {}).name; end
M.serverKey = function () return require('lib.serverprofile').server().key; end
M.root = function () return AshitaCore:GetInstallPath(); end
M.readFile = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local t = f:read('*a');
    f:close();
    return t;
end
M.writeFile = function (path, text)
    local f = io.open(path, 'wb');
    if not f then return false; end
    f:write(text);
    f:close();
    return true;
end
M.mkdir = function (dir) local ok, wfs = pcall(require, 'lib.wfs'); if ok then wfs.mkdir(dir); end end

M.known = {};        -- area id -> { points (nil when only the level is known), level, src = 'xifedit' | 'getfame' | 'npc' }
M.who = nil;         -- the character whose fame is held (and saved)
M.askedAt = nil;     -- when XIHQ last asked the server
M.waitUntil = 0;     -- the server's answers are XIHQ's (hidden) until then
M.heard = false;     -- the server answered since asking
M.serverHas = nil;   -- true once the server has answered, false once it didn't (then it isn't asked again)
M.editorDone = true; -- the character editor has answered (or nothing is waited for)
M.gotFame = false;   -- its "fame|" answer since asking
M.note = nil;        -- the server's refusal, said on the page

---A level and how far toward the next: level, fraction (0..1), points the next level needs (nil at 9 or
---when the points aren't known).
function M.progress(points, level)
    if points == nil then return math.max(1, math.min(9, tonumber(level) or 1)), 0, nil; end
    points = tonumber(points) or 0;
    if not level then
        level = 1;
        for i, p in ipairs(M.POINTS) do if points >= p then level = i; end end
    end
    level = math.max(1, math.min(9, level));
    if level >= 9 then return 9, 1, nil; end
    local lo, hi = M.POINTS[level], M.POINTS[level + 1];
    return level, math.max(0, math.min(1, (points - lo) / (hi - lo))), hi;
end

---An area's fame as known: { points, level, src } or nil.
function M.get(id) M.ensure(); return M.known[id]; end

---True when nothing at all is known yet.
function M.empty() return next(M.known) == nil; end

-- ---------------------------------------------------------------- kept per character

local function path()
    local okK, key = pcall(M.serverKey);
    local name = tostring(M.who or ''):gsub('[^%w_%-]', '');
    if name == '' then return nil; end
    local dir = (tostring(M.root()):gsub('[\\/]+$', '')) .. '\\config\\addons\\xihq\\fame\\';
    return dir, dir .. ((okK and key) and (tostring(key):gsub('[^%w_%-]', '') .. '_') or '') .. name .. '.lua';
end

local function save()
    local dir, file = path();
    if not file then return; end
    local lines = { '-- XIHQ: fame learned from the server and the fame checkers.', 'return {' };
    for id = 0, 15 do
        local f = M.known[id];
        if f then
            lines[#lines + 1] = ('    [%d] = { level = %d%s, src = %q },'):format(id, f.level or 1,
                f.points and (', points = %d'):format(f.points) or '', f.src or 'npc');
        end
    end
    lines[#lines + 1] = '};';
    pcall(M.mkdir, dir);
    pcall(M.writeFile, file, table.concat(lines, '\n') .. '\n');
end

local function load()
    local _, file = path();
    local text = file and M.readFile(file);
    if type(text) ~= 'string' then return; end
    local fn = loadstring(text, '@fame');
    if not fn then return; end
    setfenv(fn, {});
    local ok, t = pcall(fn);
    if not ok or type(t) ~= 'table' then return; end
    for id, f in pairs(t) do
        if type(id) == 'number' and type(f) == 'table' and tonumber(f.level) then
            M.known[id] = { level = tonumber(f.level), points = tonumber(f.points), src = f.src };
        end
    end
end

---Holds the logged-in character's fame (loaded from its file when it changes).
function M.ensure()
    local okN, name = pcall(M.me);
    name = okN and name or nil;
    if not name or name == '' or name == M.who then return; end
    M.reset();
    M.who = name;
    load();
end

local function store(id, points, level, src)
    M.ensure();
    points = tonumber(points);
    level = tonumber(level);
    if not level and points then level = M.progress(points); end
    local cur = M.known[id];
    -- a checker that says only the level keeps the points known before, while they still agree
    if points == nil and cur and cur.points and cur.level == level then points = cur.points; end
    M.known[id] = { points = points, level = level, src = src };
    if not (cur and cur.points == points and cur.level == level) then save(); end
end

-- ---------------------------------------------------------------- the fame checkers

local function u16(s, o) return (s:byte(o + 1) or 0) + (s:byte(o + 2) or 0) * 256; end
local function u32(s, o) return u16(s, o) + u16(s, o + 2) * 65536; end

---packet_in: an event a fame checker starts says your fame there.
function M.packet_in(e)
    if (e.id ~= 0x032 and e.id ~= 0x034) or not e.data then return; end
    local d = e.data;
    local index, event, params;
    if e.id == 0x034 then
        if #d < 0x2E then return; end
        index, event, params = u16(d, 0x28), u16(d, 0x2C), {};
        for i = 0, 7 do params[i] = u32(d, 0x08 + i * 4); end
    else
        if #d < 0x0E then return; end
        index, event, params = u16(d, 0x08), u16(d, 0x0C), {};
    end
    local okZ, zone = pcall(M.zone);
    if not okZ then return; end
    local okN, name = pcall(M.npcName, index);
    name = okN and type(name) == 'string' and name ~= '' and name or nil;
    for _, c in ipairs(M.CHECKERS) do
        if c.zone == zone and (name == nil or name == c.npc) then
            if c.event and event == c.event then
                if c.points and params[c.points] then store(c.area, params[c.points], nil, 'npc'); end
                if c.level and params[c.level] and params[c.level] >= 1 and params[c.level] <= 9 then
                    store(c.area, nil, params[c.level], 'npc');
                end
                return;
            elseif c.first and event >= c.first and event <= c.last then
                store(c.area, nil, event - c.level1 + 1, 'npc');
                return;
            elseif c.max and event == c.max then
                store(c.area, nil, 9, 'npc');
                return;
            end
        end
    end
end

-- ---------------------------------------------------------------- the server

---The add-on channel: [id][size][sync 2][version 1][reserved 3][text NUL], padded to 4 bytes.
function M.channel(text)
    text = tostring(text or ''):gsub('%c', ' ');
    local size = math.ceil((8 + #text + 1) / 4) * 4;
    local t = pkt.new(0x1F0, size);
    pkt.u8(t, 4, 1);
    for i = 1, #text do t[8 + i] = text:byte(i); end
    return pkt.send(0x1F0, t, text);
end

---True when the server may answer: XI Forever, and it hasn't been found silent. Unsure: no (0x1F0 is no packet
---the live game's client sends).
function M.canAsk()
    if M.serverHas == false then return false; end
    local okA, here = pcall(M.available);
    return okA and here == true;
end

---Asks the server for your fame. Not again within 2 seconds, nor of a server found without the means.
function M.ask()
    local now = M.clock();
    if M.askedAt and now - M.askedAt < 2 then return false; end
    if not M.canAsk() then return false; end
    M.ensure();
    M.askedAt, M.editorDone, M.heard, M.gotFame, M.note = now, false, false, false, nil;
    M.waitUntil = now + M.WAIT;
    M.channel('!xifedit query fame');
    M.channel('!getfame');
    return true;
end

---Asks when the page opens: the first time, and when the answer has grown old.
function M.maybeAsk()
    if M.waiting() then return; end
    if M.askedAt == nil or M.clock() - M.askedAt > M.STALE then M.ask(); end
end

---True while XIHQ waits for the server's answers.
function M.waiting() return M.clock() < M.waitUntil; end

---Every frame the page is drawn: a wait with no answer at all means the server has neither way.
function M.tick()
    if M.askedAt and not M.waiting() and not M.heard and M.serverHas == nil then M.serverHas = false; end
end

---What the page says about where the numbers stand: text and tone, or nil.
function M.status()
    if M.note then return M.note, 'bad'; end
    if M.waiting() and not M.heard then return 'Asking...', 'dim'; end
    return nil;
end

local lastKind;   -- the kind of the character editor's last line, for its "more|" lines

local function editorLine(line, mine)
    local kind = line:match('^(%a+)|') or line;
    if kind == 'more' then kind = lastKind; else lastKind = kind; end
    if mine then M.heard, M.serverHas = true, true; end
    if kind == 'fame' then
        for id, pts, lvl in line:gmatch('(%d+)=(%d+)/(%d+)') do store(tonumber(id), pts, lvl, 'xifedit'); end
        if mine then M.gotFame = true; end
    elseif kind == 'nation' then
        for key, pts, lvl in line:gmatch('(%a+)=(%d+)/(%d+)') do
            local a = BY_KEY[key];
            if a then store(a.id, pts, lvl, 'xifedit'); end
        end
    elseif kind == 'refused' and mine then
        local why = line:match('^refused|[^|]*|(.*)$');
        M.note = (why and why ~= '') and why or 'Refused.';
    elseif kind == 'end' and mine then
        if line:find('^end|query') and not M.gotFame and not M.editorDone then
            M.waitUntil = M.clock() + M.WAIT;
            M.channel('!xifedit state');   -- an editor from before "query fame": its state has four areas
        else
            M.editorDone = true;
        end
    end
end

---text_in, before the chat log takes the line: reads (and while asked, hides) the server's answers.
function M.text_in(e)
    if e.blocked then return; end
    local raw = e.message_modified or e.message or '';
    local text = raw:gsub('%c', '');
    local mine = M.waiting();

    local at = text:find('xifedit:', 1, true);
    if at then
        editorLine(text:sub(at + 8), mine);
        if mine then e.blocked = true; end
        return;
    end
    local id, _, pts, lvl = text:match('Area (%d+) %(([%w_]+)%): (%d+) %(Level: (%d+)%)');
    if id then
        if mine then M.heard, M.serverHas = true, true; end
        store(tonumber(id), pts, lvl, 'getfame');
        if mine then e.blocked = true; end
        return;
    end
    if mine and (text:find('Fame Report for player:', 1, true) or text:find('A command error occurred', 1, true)) then
        e.blocked = true;
    end
end

---Forgets what's held (tests; another character). What the server can do stays known.
function M.reset()
    M.known, M.who, M.askedAt, M.waitUntil = {}, nil, nil, 0;
    M.heard, M.editorDone, M.gotFame, M.note = false, true, false, nil;
    lastKind = nil;
end

return M;
