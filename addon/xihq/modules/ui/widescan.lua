--[[
* XIHQ - Wide Scan: what the server lists around you, and the one you track. Layouts are atom0s's XiPackets
* (the filterscan add-on reads the same 0x0F4):
*
*   0x0F4 out   scan: 1 u32 (0x04), as the game sends it
*   0x0F5 out   track: the target index u32 (0x04)
*   0x0F6 out   stop tracking: 0 u32 (0x04)
*   0x0F6 in    the list: 1 it starts (the 0x0F4s follow), 2 it is whole, 0x0A it failed
*   0x0F4 in    one of it: target index u16 (0x04), level u8 (0x06), type (0x07, low 3 bits: 0 a player, 1 an NPC,
*               2 an enemy), x / z from you s16 (0x08, 0x0A: yalms), a name (0x0C, 16 bytes; a player's only:
*               the game names the others from the zone's NPC list, ROM's zone DAT, as filterscan does)
*   0x0F5 in    the one tracked: x, height, z f32 (0x04-0x0F), level u8 (0x10), target index u16 (0x12), state
*               u32 (0x14: 1 tracking, 2 lost sight, 3 ended)
*
* While XIHQ's windows are on (M.enabled) the list is kept from the game: its own Wide Scan menu (scanlist) never
* fills and XIHQ's Wide Scan window opens instead. The game's map is the player's choice: a scan asked from it (its
* 0x0F4 out) opens XIHQ's window too, and the game's scan menus that come up anyway are shut (M.guard, the shop's
* backstop). Tracking stays the game's as well as XIHQ's (the server's 0x0F5 goes on to it: <scan> still works).
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = {
    enabled = false,   -- set by the UI (its windows on, and the setting)
    list = {},         -- by target index: { index, level, kind, dx, dy, x, y, name }
    order = {},        -- the indexes in the order they came
    scanning = false,  -- a list is coming
    asked = nil,       -- when a scan was asked for (by XIHQ or the game)
    at = nil,          -- when the last list was whole
    track = nil,       -- { index, x, y, z, level, state, name, at }
    news = nil,        -- { text, at, ok }
    onOpen = nil,      -- the UI: open the Wide Scan window
    npcs = nil,        -- the zone's NPC list: { [index] = name } (false: none)
    version = 0,       -- goes up as the list changes (what is worked out from it is kept till then)
};

M.KIND = { [0] = 'players', [1] = 'npcs', [2] = 'enemies' };
M.LABEL = { players = 'Player', npcs = 'NPC', enemies = 'Enemy' };
-- the game's own colours: players blue, NPCs green, enemies red
M.COL = { players = { 0.42, 0.64, 1.00, 1 }, npcs = { 0.46, 0.88, 0.42, 1 }, enemies = { 0.98, 0.38, 0.33, 1 } };
M.TRACK_COL = { 1.00, 0.86, 0.40, 1 };

M.START, M.DONE, M.FAILED = 1, 2, 0x0A;       -- 0x0F6's states
M.TRACKING, M.LOST, M.ENDED = 1, 2, 3;        -- 0x0F5's
M.WAIT = 4;        -- seconds with no list: say so
M.GAP = 2;         -- seconds between scans XIHQ asks for
M.KEEP = 90;       -- seconds a list's dots stay on the maps (longer while the window is open)
M.GUARD_FOR = 5;   -- seconds after a scan the game's scan menus are shut (M.guard)
M.STOP_HOLD = 5;   -- seconds after Stop the server's late tracking updates are let go

M.now = function () return os.clock(); end
---Where you are: x, y (yalms; the map's X / Y), or nil.
M.here = function ()
    local ok, x, y = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        local idx = mm:GetParty():GetMemberTargetIndex(0) or 0;
        if idx == 0 then return nil; end
        local ent = mm:GetEntity();
        return ent:GetLocalPositionX(idx), ent:GetLocalPositionY(idx);
    end);
    if ok then return x, y; end
    return nil;
end
---Someone's name from the game's entity list, or nil.
M.entityName = function (index)
    local ok, n = pcall(function () return AshitaCore:GetMemoryManager():GetEntity():GetName(index); end);
    return ok and type(n) == 'string' and n ~= '' and n or nil;
end
M.zone = function ()
    local ok, z = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end);
    return ok and z or 0;
end
---A DAT's path by its file id (the game's own tables), or nil.
M.filePath = function (id)
    local ok, p = pcall(function () return AshitaCore:GetResourceManager():GetFilePath(id); end);
    return ok and type(p) == 'string' and p ~= '' and p or nil;
end
M.readFile = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local s = f:read('*a');
    f:close();
    return s;
end

local function say(text, ok)
    M.news = { text = text, at = M.now(), ok = ok ~= false };
    debug.log('widescan: %s', text);
end
M.say = say;

-- ---------------------------------------------------------------- names

M.zoneSub = 0;   -- 0x00A's zone sub id (an instance's NPC list is its own)

---The zone's NPC list's file id (Ashita's ffxi.dats has the same sums).
function M.npcFile(zone, sub)
    if sub and sub >= 1000 and sub <= 1299 then return sub + 66911; end
    if zone < 256 then return zone + 6720; end
    return zone + 86235;
end

---The zone's NPC list: 32-byte records, a name (28 bytes) then the server id (u32; its low 12 bits the index).
function M.parseNpcs(s)
    local out = {};
    if type(s) ~= 'string' or #s == 0 or #s % 0x20 ~= 0 then return out; end
    for o = 1, #s, 0x20 do
        local name = s:sub(o, o + 27):gsub('%z.*$', '');
        local a, b = s:byte(o + 28, o + 29);
        local index = (a or 0) + (b or 0) * 256;
        index = index % 4096;
        if name ~= '' and index > 0 then out[index] = name; end
    end
    return out;
end

---A scanned one's name: the packet's, the game's entity list's, the zone's NPC list's.
function M.nameOf(index, given)
    if given and given ~= '' then return given; end
    local n = M.entityName(index);
    if n then return n; end
    if M.npcs == nil then
        local path = M.filePath(M.npcFile(M.zone(), M.zoneSub));
        M.npcs = path and M.parseNpcs(M.readFile(path)) or false;
    end
    return M.npcs and M.npcs[index] or nil;
end

-- ---------------------------------------------------------------- asking

---Scans (the game's own request). True when asked.
function M.scan()
    local t = M.now();
    if M.asked and t - M.asked < M.GAP and t >= M.asked then return false, 'Scanning...'; end
    local p = pkt.new(0x0F4, 0x08);
    pkt.u32(p, 0x04, 1);
    if not pkt.send(0x0F4, p, 'widescan: scan') then return false, 'Could not scan.'; end
    M.asked, M.mine, M.waitSaid = t, t, nil;
    M.news = nil;
    return true;
end

---Tracks a scanned one (its target index).
function M.follow(index)
    local e = M.list[index];
    local p = pkt.new(0x0F5, 0x08);
    pkt.u32(p, 0x04, index);
    if not pkt.send(0x0F5, p, ('widescan: track %d'):format(index)) then return false; end
    M.track = { index = index, name = e and e.name, level = e and e.level, kind = e and e.kind,
        x = e and e.x, y = e and e.y, state = 0, at = M.now() };
    return true;
end

---Stops tracking.
function M.stop()
    local p = pkt.new(0x0F6, 0x08);
    pkt.send(0x0F6, p, 'widescan: stop tracking');
    M.track, M.stopped = nil, M.now();
    return true;
end

-- ---------------------------------------------------------------- what is known

---Whether a scan is under way with no answer yet ('waiting'), or no answer came ('no answer'), or nil.
function M.state()
    if M.scanning then return 'waiting'; end
    local a = M.asked;
    if a and (not M.at or M.at < a) then
        if M.now() - a > M.WAIT then return 'no answer'; end
        return 'waiting';
    end
    return nil;
end

---The list, nearest first (kinds: a set to keep, or nil for all; find: a name's part, any case).
local kept = { v = -1 };
function M.rows(kinds, find, byName)
    if kept.v == M.version and kept.kinds == kinds and kept.find == find and kept.byName == byName then return kept.out; end
    local out = {};
    local q = find and find ~= '' and find:lower() or nil;
    for _, idx in ipairs(M.order) do
        local e = M.list[idx];
        if e and (not kinds or kinds[e.kind]) and (not q or (e.name or ''):lower():find(q, 1, true)) then
            out[#out + 1] = e;
        end
    end
    table.sort(out, function (a, b)
        if byName then
            local na, nb = (a.name or '~'):lower(), (b.name or '~'):lower();
            if na ~= nb then return na < nb; end
        end
        local da, db = a.dx * a.dx + a.dy * a.dy, b.dx * b.dx + b.dy * b.dy;
        if da ~= db then return da < db; end
        return a.index < b.index;
    end);
    kept.v, kept.kinds, kept.find, kept.byName, kept.out = M.version, kinds, find, byName, out;
    return out;
end

---How many of each kind: { players, npcs, enemies, all }.
local counted = { v = -1 };
function M.counts()
    if counted.v == M.version and counted.c then return counted.c; end
    local c = { players = 0, npcs = 0, enemies = 0, all = 0 };
    for _, e in pairs(M.list) do c[e.kind] = (c[e.kind] or 0) + 1; c.all = c.all + 1; end
    counted.v, counted.c = M.version, c;
    return c;
end

---Whether the list's dots belong on the maps now (windowOpen: the Wide Scan window is up).
function M.fresh(windowOpen)
    if not next(M.list) then return false; end
    if windowOpen then return true; end
    return M.at ~= nil and M.now() - M.at <= M.KEEP and M.now() >= M.at;
end

---The way from dx, dy (world yalms: east, north; the maps turn y over) as a compass point.
local POINTS = { 'E', 'NE', 'N', 'NW', 'W', 'SW', 'S', 'SE' };
function M.point(dx, dy)
    if dx == 0 and dy == 0 then return ''; end
    local a = math.atan2(dy, dx);   -- 0 east, pi/2 north
    local i = math.floor((a / (math.pi / 4)) + 0.5) % 8;
    return POINTS[i + 1];
end

---Where the tracked one is from you: distance (yalms), dx, dy; nil when not known.
function M.trackFrom(x, y)
    local t = M.track;
    if not t or not t.x or not x then return nil; end
    local dx, dy = t.x - x, t.y - y;
    return math.sqrt(dx * dx + dy * dy), dx, dy;
end

local function clear()
    M.list, M.order, M.scanning, M.at, M.asked, M.track, M.mine, M.stopped = {}, {}, false, nil, nil, nil, nil, nil;
    M.version = M.version + 1;
end
M.clear = clear;

-- ---------------------------------------------------------------- the game's menus (the backstop)

M.NATIVE = { scanlist = true, mapscan = true };
M.STEP, M.ESC_TRIES = 0.2, 12;
M.held = nil;          -- { [name] = true }: the game's scan menus the backstop has now (modules/ui/menugap)
M.backstop = nil;      -- { at, tries, layers = { [entry] = layer }, said }
M.menus = function () return require('lib.nativehide').menus(); end
M.mem = {
    r8 = function (a) return ashita.memory.read_uint8(a); end,
    w8 = function (a, v) ashita.memory.write_uint8(a, v); end,
};
M.input = function (menu, key) return require('modules.ui.shop').input(menu, key); end

---Every frame, while XIHQ's Wide Scan is on: the game's scan menus that come up with a scan are hidden and shut
---(Esc, the game's own input, as the shop's backstop), XIHQ's window in their place.
function M.guard()
    local ah = require('modules.ui.ahgame');
    local r8 = M.mem.r8;
    local b = M.backstop;
    local up, top = {}, nil;
    local ok, list = pcall(M.menus);
    for _, m in ipairs(ok and list or {}) do
        if M.NATIVE[m.name] then
            local closing = r8(m.entry + ah.CLOSING) ~= 0 or r8(m.entry + ah.CLOSED) ~= 0;
            up[m.entry] = closing;
            if not closing then top = m.entry; end
        end
    end
    local t = M.now();
    local recent = M.gameAsked and t - M.gameAsked <= M.GUARD_FOR and t >= M.gameAsked;
    local want = M.enabled and (recent or b ~= nil);
    if b then
        for entry, layer in pairs(b.layers) do
            local closing = up[entry];
            if closing == nil or closing or not want then
                if closing ~= nil then M.mem.w8(entry + ah.LAYER, layer); end
                b.layers[entry] = nil;
            end
        end
    end
    if not want or not top then
        if b and next(b.layers) == nil and not top then M.backstop, M.held = nil, nil; end
        return;
    end
    if not b then
        b = { at = -1, tries = 0, layers = {} };
        M.backstop = b;
        debug.log('widescan: the game\'s Wide Scan came up with XIHQ\'s on: shut');
        if M.onOpen then pcall(M.onOpen); end
    end
    if b.tries < M.ESC_TRIES and (b.tries == 0 or t - b.at >= M.STEP or t < b.at) then
        b.at, b.tries = t, b.tries + 1;
        if not M.input(top, ah.ESC) then b.tries = M.ESC_TRIES; end
    end
    if b.tries >= M.ESC_TRIES and (t - b.at >= M.STEP or t < b.at) then
        -- not shut: shown again, the game's till it closes (never hidden with its keys live)
        for entry, layer in pairs(b.layers) do M.mem.w8(entry + ah.LAYER, layer); end
        b.layers, M.held = {}, nil;
        if not b.said then b.said = true; debug.log('widescan: the game\'s Wide Scan did not shut: left shown'); end
        return;
    end
    M.held = M.NATIVE;
    for entry, closing in pairs(up) do
        if not closing and b.layers[entry] == nil then
            local layer = r8(entry + ah.LAYER);
            if layer ~= ah.NO_LAYER then b.layers[entry] = layer; M.mem.w8(entry + ah.LAYER, ah.NO_LAYER); end
        end
    end
end

---Every frame: a scan with no answer is said; the backstop.
function M.tick()
    if M.enabled or M.backstop then
        local ok, err = pcall(M.guard);
        if not ok then debug.log('widescan: backstop: %s', tostring(err)); M.backstop, M.held = nil, nil; end
    end
    if M.asked and not M.scanning and (not M.at or M.at < M.asked) and M.now() - M.asked > M.WAIT
            and not M.waitSaid then
        M.waitSaid = true;
        say('No answer to the scan.', false);
    end
end

-- ---------------------------------------------------------------- packets

function M.packet_out(e)
    if e.id == 0x0F4 then
        -- the game's own scan (its map's Wide Scan): XIHQ's window shows the list
        local t = M.now();
        local ours = e.injected or (M.mine and t - M.mine <= 1 and t >= M.mine);
        if not ours then
            M.asked, M.gameAsked = t, t;
            if M.enabled and M.onOpen then pcall(M.onOpen); end
        end
        M.mine, M.waitSaid = nil, nil;
    elseif e.id == 0x0F6 and M.track and not e.injected then
        M.track, M.stopped = nil, M.now();   -- the game stopped tracking
    end
end

function M.packet_in(e)
    local id = e.id;
    local s = e.data;
    if type(s) ~= 'string' then return; end
    if id == 0x00A then
        clear();
        M.zoneSub, M.npcs = #s >= 0xA0 and pkt.r16(s, 0x9E) or 0, nil;
        return;
    elseif id == 0x00B then
        clear();
        M.npcs = nil;
        return;
    end
    if id == 0x0F6 then
        local state = pkt.r32(s, 0x04);
        if state == M.START then
            M.list, M.order, M.scanning = {}, {}, true;
            M.version = M.version + 1;
            M.asked = M.asked or M.now();
        elseif state == M.DONE then
            M.scanning, M.at = false, M.now();
            M.waitSaid = nil;
            local c = M.counts();
            debug.log('widescan: list whole: %d (%d enemies, %d NPCs, %d players)', c.all, c.enemies, c.npcs, c.players);
            if M.enabled and M.onOpen then pcall(M.onOpen); end
        elseif state == M.FAILED then
            M.scanning, M.asked = false, nil;
            say('Wide Scan failed.', false);
        end
        if M.enabled then e.blocked = true; end
    elseif id == 0x0F4 and #s >= 0x0C then
        local index, level, kind = pkt.r16(s, 0x04), pkt.r8(s, 0x06), M.KIND[pkt.r8(s, 0x07) % 8];
        local name = #s >= 0x0D and pkt.str(s, 0x0C, 16) or '';
        if kind and index > 0 and not (kind == 'players' and name == '') then
            local dx, dy = pkt.r16(s, 0x08), pkt.r16(s, 0x0A);
            if dx >= 32768 then dx = dx - 65536; end
            if dy >= 32768 then dy = dy - 65536; end
            local x, y = M.here();
            if not M.list[index] then M.order[#M.order + 1] = index; end
            M.list[index] = { index = index, level = level, kind = kind, dx = dx, dy = dy,
                x = x and x + dx, y = y and y + dy, name = M.nameOf(index, name) };
            M.version = M.version + 1;
        end
        if M.enabled then e.blocked = true; end
    elseif id == 0x0F5 and #s >= 0x18 then
        local state, index = pkt.r32(s, 0x14), pkt.r16(s, 0x12);
        local t = M.track;
        local late = not t and M.stopped and M.now() - M.stopped <= M.STOP_HOLD and M.now() >= M.stopped;
        if late then
            -- sent before the server had the Stop: not a new track
        elseif state == M.TRACKING then
            if not t or t.index ~= index then
                local e2 = M.list[index];
                t = { index = index, name = e2 and e2.name or M.nameOf(index), kind = e2 and e2.kind };
                M.track = t;
            end
            t.x, t.z, t.y = M.f32(s, 0x04), M.f32(s, 0x08), M.f32(s, 0x0C);
            t.level, t.state, t.at = pkt.r8(s, 0x10), state, M.now();
        elseif state == M.LOST then
            if t then
                t.state = state;
                say('Lost sight of what you were tracking.', false);
            end
        elseif state == M.ENDED then
            M.track = nil;
        end
    end
end

---A little-endian float32 from a packet (offset from 0).
function M.f32(s, o)
    local b1, b2, b3, b4 = s:byte(o + 1, o + 4);
    if not b4 then return 0; end
    local sign = b4 >= 128 and -1 or 1;
    local ex = (b4 % 128) * 2 + math.floor(b3 / 128);
    local man = (b3 % 128) * 65536 + b2 * 256 + b1;
    if ex == 0 then
        if man == 0 then return 0; end
        return sign * man * 2 ^ -149;
    elseif ex == 255 then
        return 0;   -- inf / NaN: no place
    end
    return sign * (1 + man / 8388608) * 2 ^ (ex - 127);
end

return M;
