--[[
* XIHQ - the status effects on someone, for the target bar and the party list: what they are, who put them
* there and how long they have left.
*
*   your own        the game's list (GetBuffs); timers from 0x063 (type 9: each status and when it ends), else
*                   from the game's own timers (its memory: there even when XIHQ was loaded after the packet),
*                   both read against the game's own clock
*   party members   the game's party status memory (what 0x076 filled, even before XIHQ was loaded), else
*                   0x076 itself (each member's list, 2 high bits and a low byte per status). The server sends
*                   no times for them: a time shows only where XIHQ saw the status land (as for anyone else).
*   anyone else     what the action packets (0x028) said landed, until it wears off (0x029, 0x028), they die
*                   or it runs out. A spell's status lasts as long as the server's base time (lib/spelldur);
*                   anything else shows no timer.
*
* Who put a status there is known when we saw it land (0x028): "only mine" filters on that.
--]]

local M = { on = {}, party = {}, self = {}, seq = 0 };

M.clock = function () return os.clock(); end
M.KEEP = 300;          -- seconds a status with no timer is kept with no word of it wearing off
M.VANA_BASE = 0x3C307D70;
M.NEVER = 0x7FFFFFFF;     -- a timer that never runs out
M.CLOCK_SIG = '8B0D????????8B410C8B49108D04808D04808D04808D04C1C3';   -- the game's clock (its +0x0C: the time)

-- The game's own clock, in seconds since 1970 as the server set it: the time its status timers count from
-- (the PC's clock may differ). nil when it can't be found.
local clockAt;
function M.gameTime()
    if clockAt == nil then
        clockAt = false;
        pcall(function ()
            local p = ashita.memory.find('FFXiMain.dll', 0, M.CLOCK_SIG, 2, 0);
            if not p or p == 0 then return; end
            local a = ashita.memory.read_uint32(p);
            if a and a ~= 0 then a = ashita.memory.read_uint32(a); end
            if a and a ~= 0 then clockAt = a; end
        end);
    end
    if not clockAt then return nil; end
    local ok, v = pcall(ashita.memory.read_uint32, clockAt + 0x0C);
    if ok and type(v) == 'number' and v > M.VANA_BASE then return v; end
    return nil;
end

---Whether a raw status timer says it never runs out (0x7FFFFFFF: the server's permanent effects).
function M.isNever(raw)
    raw = tonumber(raw);
    if not raw then return false; end
    if raw < 0 then raw = raw + 0x100000000; end
    return raw == M.NEVER;
end

---Seconds left on a status timer as the game keeps it (sixtieths of a second since VANA_BASE), by the game's
---clock (else the PC's): nil when it never runs out or can't be read.
function M.timerLeft(raw, now)
    raw = tonumber(raw);
    if not raw or raw == 0 or raw == -1 then return nil; end
    if raw < 0 then raw = raw + 0x100000000; end
    if raw == M.NEVER or raw >= 0xFFFFFFFF then return nil; end
    now = now or M.gameTime() or os.time();
    local r = (raw - (now - M.VANA_BASE) * 60) % 0x100000000;
    if r >= 0x80000000 then r = r - 0x100000000; end
    if r <= 0 or r > 60 * 60 * 24 * 30 * 60 then return nil; end   -- run out (or not a time)
    return r / 60;
end

local function set(list)
    local t = {};
    for _, v in ipairs(list) do t[v] = true; end
    return t;
end

-- Message ids (the game's message table), as xiui's debuff handler has them.
M.ON = set { 127, 160, 164, 166, 186, 194, 203, 205, 230, 236, 237, 266, 267, 268, 269, 271, 272, 277, 278, 279,
    280, 319, 320, 375, 412, 645, 754, 755, 804 };
M.OFF = set { 64, 159, 168, 204, 206, 321, 322, 341, 342, 343, 344, 350, 378, 531, 647, 805, 806 };
M.DEATH = set { 6, 20, 97, 113, 406, 605, 646 };
M.DAMAGE = set { 1, 2, 67, 252, 264, 317 };
M.SLEEP = { 2, 19 };

-- Spells whose status comes with their damage message (no status message of its own): spell -> status.
M.DOT = {};
for _, id in ipairs({ 23, 24, 25, 26, 27, 33, 34, 35 }) do M.DOT[id] = 134; end          -- Dia, Diaga
for _, id in ipairs({ 230, 231, 232, 233, 234 }) do M.DOT[id] = 135; end                  -- Bio
for id = 278, 285 do M.DOT[id] = 186; end                                                  -- Helix
for id = 885, 892 do M.DOT[id] = 186; end                                                  -- Helix II

local function bits(s, at, n) return require('modules.ui.casting').bits(s, at, n); end

local function u32(s, at)
    local a, b, c, d = s:byte(at + 1, at + 4);
    return (a or 0) + (b or 0) * 256 + (c or 0) * 65536 + (d or 0) * 16777216;
end
local function u16(s, at)
    local a, b = s:byte(at + 1, at + 2);
    return (a or 0) + (b or 0) * 256;
end

---Your server id (a seam for tests).
M.myId = function ()
    local ok, id = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0); end);
    return ok and id or 0;
end

---Base seconds the status a spell leaves lasts (lib/spelldur, or the one this server's profile has in its
---place: lib/serverprofile), or nil (also on a server it may not fit).
function M.spellDur(id)
    if not M.durations then
        local okP, t = pcall(function () return require('lib.serverprofile').table('spelldur'); end);
        if not okP then okP, t = pcall(require, 'lib.spelldur'); end
        M.durations = okP and type(t) == 'table' and t or {};
    end
    return M.durations[id];
end

---An action packet (0x028) in full: actor, category, param (the spell, ability or move) and each target's
---results { message, value, procMessage, procValue }.
function M.actions(s)
    if type(s) ~= 'string' or #s < 24 then return nil; end
    local a = { actor = bits(s, 40, 32), category = bits(s, 82, 4), param = bits(s, 86, 16), targets = {} };
    local limit = #s * 8;
    local pos = 150;
    for _ = 1, bits(s, 72, 6) do
        if pos + 36 > limit then break; end
        local t = { id = bits(s, pos, 32), results = {} };
        local n = bits(s, pos + 32, 4);
        pos = pos + 36;
        for _ = 1, n do
            if pos + 87 > limit then break; end
            local r = { value = bits(s, pos + 27, 17), message = bits(s, pos + 44, 10) };
            pos = pos + 85;
            if bits(s, pos, 1) == 1 then
                r.procValue, r.procMessage = bits(s, pos + 11, 17), bits(s, pos + 28, 10);
                pos = pos + 37;
            end
            pos = pos + 1;
            if bits(s, pos, 1) == 1 then pos = pos + 34; end
            pos = pos + 1;
            t.results[#t.results + 1] = r;
        end
        a.targets[#a.targets + 1] = t;
    end
    return a;
end

-- ---------------------------------------------------------------- the record

---A status landed on someone (server id): by `from`, for `dur` seconds (nil: unknown).
function M.add(target, id, from, dur)
    if not target or target == 0 or not id or id <= 0 or id == 255 then return; end
    local list = M.on[target] or {};
    M.on[target] = list;
    M.seq = M.seq + 1;
    local now = M.clock();
    list[id] = { id = id, from = from, start = now, ends = dur and (now + dur) or nil, seq = M.seq };
end

function M.remove(target, id)
    local list = M.on[target];
    if not list then return; end
    if id == 2 or id == 19 then
        for _, s in ipairs(M.SLEEP) do list[s] = nil; end
    else
        list[id] = nil;
    end
end

function M.clear(target) M.on[target] = nil; end

local function result(a, target, message, value)
    if not message then return; end
    if M.ON[message] then
        M.add(target, value, a.actor, a.category == 4 and M.spellDur(a.param) or nil);
    elseif M.OFF[message] then
        M.remove(target, value);
    elseif M.DEATH[message] then
        M.clear(target);
    elseif M.DAMAGE[message] and (value or 0) > 0 then
        local list = M.on[target];
        if list then for _, s in ipairs(M.SLEEP) do list[s] = nil; end end   -- damage wakes
    end
end

function M.packet_in(e)
    local s = e.data;
    if type(s) ~= 'string' then return; end
    if e.id == 0x028 then
        local a = M.actions(s);
        if not a or a.actor == 0 then return; end
        for _, t in ipairs(a.targets) do
            for _, r in ipairs(t.results) do
                result(a, t.id, r.message, r.value);
                result(a, t.id, r.procMessage, r.procValue);
                if a.category == 4 and M.DOT[a.param] and M.DAMAGE[r.message] then
                    M.add(t.id, M.DOT[a.param], a.actor, M.spellDur(a.param));
                end
            end
        end
    elseif e.id == 0x029 and #s >= 0x1A then
        local target, param, message = u32(s, 0x08), u32(s, 0x0C), u16(s, 0x18) % 0x8000;
        if M.DEATH[message] then M.clear(target);
        elseif M.OFF[message] then M.remove(target, param); end
    elseif e.id == 0x076 and #s >= 0x04 + 0x30 then
        local party = {};
        for i = 0, 4 do
            local at = 0x04 + 0x30 * i;
            if #s < at + 0x30 then break; end
            local id = u32(s, at);
            if id ~= 0 then
                local list = {};
                for j = 0, 31 do
                    local low = s:byte(at + 0x10 + j + 1) or 255;
                    local buff = bits(s, (at + 8) * 8 + j * 2, 2) * 256 + low;
                    if buff == 255 then break; end
                    if buff > 0 then list[#list + 1] = buff; end
                end
                party[id] = list;
            end
        end
        M.party = party;
    elseif e.id == 0x063 and #s >= 0xC8 and s:byte(5) == 9 then
        -- your statuses (u16 each from 0x08) and when each ends (u32 each from 0x48, 1/60 s since VANA_BASE)
        local now, wall = M.clock(), M.gameTime() or os.time();
        local list = {};
        for i = 0, 31 do
            local id = u16(s, 0x08 + i * 2);
            if id ~= 0 and id ~= 0xFF then
                local raw = u32(s, 0x48 + i * 4);
                local left = M.timerLeft(raw, wall);
                list[#list + 1] = { id = id, ends = left and (now + left) or nil, raw = raw };
            end
        end
        M.self, M.selfAt = list, now;
    elseif e.id == 0x00A then
        M.on, M.party = {}, {};
    end
end

-- ---------------------------------------------------------------- reading it

---A party member's statuses as the game keeps them (its party status memory, filled from 0x076, so they are
---there even when XIHQ was loaded after the packet): { id, ... }, or nil when the game has none for them.
---Each is a low byte plus 2 high bits from the slot's mask, as in the packet.
function M.fromMemory(target)
    if not target or target == 0 then return nil; end
    local game = require('modules.ui.game');
    local ok, out = pcall(function ()
        local party = AshitaCore:GetMemoryManager():GetParty();
        for slot = 0, 4 do
            if tonumber(party:GetStatusIconsServerId(slot)) == target then
                local low = game.listValues(party:GetStatusIcons(slot), 32);
                if not low then return nil; end
                local mask = party:GetStatusIconsBitMask(slot);
                local list = {};
                for j = 0, 31 do
                    local v = low[j + 1];
                    if v == nil then break; end
                    local high;
                    if type(mask) == 'number' then high = math.floor(mask / 4 ^ j) % 4;
                    elseif mask ~= nil then high = tonumber(bit.band(bit.rshift(mask, j * 2), 3)) or 0;
                    else high = 0; end
                    local id = high * 256 + v;
                    if v == 255 and high == 0 then break; end
                    if id > 0 then list[#list + 1] = id; end
                end
                return list;
            end
        end
        return nil;
    end);
    return ok and out or nil;
end

local function entry(id, rec, me)
    local now = M.clock();
    local left = rec and rec.ends and math.max(0, rec.ends - now) or nil;
    return { id = id, left = left, mine = rec ~= nil and rec.from == me, from = rec and rec.from or nil };
end

---The statuses on someone (server id), in the order they came: { { id, left, mine, from }, ... }.
---opts.mine: only those you put there.
function M.of(target, opts)
    local out = {};
    if not target or target == 0 then return out; end
    local me = M.myId();
    local tracked = M.on[target] or {};
    local now = M.clock();
    local function push(e)
        if opts and opts.mine and not e.mine then return; end
        out[#out + 1] = e;
    end
    if target == me then return M.mine(opts); end
    local party = M.fromMemory(target) or M.party[target];
    if party then
        for _, id in ipairs(party) do push(entry(id, tracked[id], me)); end
        return out;
    end
    local list = {};
    for id, rec in pairs(tracked) do
        if rec.ends and rec.ends < now - 0.5 then tracked[id] = nil;
        elseif not rec.ends and now - rec.start > M.KEEP then tracked[id] = nil;
        else list[#list + 1] = rec; end
    end
    table.sort(list, function (a, b) return a.seq < b.seq; end);
    for _, rec in ipairs(list) do push(entry(rec.id, rec, me)); end
    return out;
end

---Your statuses and their timers as the game keeps them: { { id, left, raw }, ... } (left nil: no end), or {}.
function M.memoryTimers()
    local out = {};
    pcall(function ()
        local game = require('modules.ui.game');
        local p = AshitaCore:GetMemoryManager():GetPlayer();
        local ids = game.listValues(p:GetStatusIcons(), 32);
        local raw = game.listValues(p:GetStatusTimers(), 32);
        if not ids or not raw then return; end
        local now = M.gameTime() or os.time();
        for i = 1, 32 do
            local id = tonumber(ids[i]);
            if id and id > 0 and id ~= 255 and id < 0x400 then out[#out + 1] = { id = id, left = M.timerLeft(raw[i], now), raw = raw[i] }; end
        end
    end);
    return out;
end

---Your own statuses (the game's list, in its order), with the time left where 0x063 told it (else the game's
---own timers); noEnd where the server holds it with no end (permanent):
---{ { id, left, mine, from, noEnd }, ... }. opts.mine: only those you put there.
function M.mine(opts)
    local out = {};
    local me = M.myId();
    local tracked = (me ~= 0 and M.on[me]) or {};
    local now = M.clock();
    local used, usedMem = {}, {};
    local mem;
    for _, id in ipairs(require('modules.ui.game').buffs()) do
        local timer;
        for k, rec in ipairs(M.self) do
            if not used[k] and rec.id == id then used[k] = true; timer = rec; break; end
        end
        local e = entry(id, tracked[id], me);
        e.self = true;
        if timer and timer.ends then
            e.left = math.max(0, timer.ends - now);
        elseif timer then
            e.noEnd = M.isNever(timer.raw) or nil;
        else
            -- no 0x063 for it since XIHQ loaded: the game's own timer
            mem = mem or M.memoryTimers();
            for k, rec in ipairs(mem) do
                if not usedMem[k] and rec.id == id then
                    usedMem[k] = true;
                    e.left = rec.left;
                    if not rec.left then e.noEnd = M.isNever(rec.raw) or nil; end
                    break;
                end
            end
        end
        if not (opts and opts.mine and not e.mine) then out[#out + 1] = e; end
    end
    return out;
end

---What XIHQ sees of everyone's statuses, for /xihq statuscheck (to find why one is missing): lines of text.
function M.check(ask)
    local lines = {};
    local function say(t) lines[#lines + 1] = t; end
    local game = require('modules.ui.game');
    for _, id in ipairs(ask or {}) do
        local okI, icon = pcall(function () return AshitaCore:GetResourceManager():GetStatusIconById(id); end);
        local sum = '?';   -- a checksum of the picture: two statuses with the same one share a picture
        if okI and icon then
            local okS, s = pcall(function ()
                local ffi = require('ffi');
                local bytes = ffi.cast('const uint8_t*', icon.Bitmap);
                local h = 5381;
                for i = 0, (icon.ImageSize or 0) - 1 do h = (h * 33 + bytes[i]) % 4294967296; end
                return ('%08X'):format(h);
            end);
            if okS then sum = s; end
        end
        say(('Status %d: name "%s", description "%s", icon %s, picture %s'):format(id, game.buffName(id), game.buffDesc(id),
            (okI and icon) and ('%d bytes, id %s'):format(icon.ImageSize or 0, tostring(icon.Id)) or 'none', sum));
    end
    local ok, err = pcall(function ()
        local p = AshitaCore:GetMemoryManager():GetPlayer();
        for _, fn in ipairs({ 'GetBuffs', 'GetStatusIcons' }) do
            local okR, raw = pcall(function () return p[fn](p); end);
            local vals = okR and game.listValues(raw, 32) or nil;
            local shown = {};
            if vals then for i = 1, 32 do if vals[i] and vals[i] ~= 255 and vals[i] > 0 then shown[#shown + 1] = vals[i]; end end end
            local okZ, z = pcall(function () return raw[0]; end);
            say(('%s: %s%s, from %s: %s'):format(fn, okR and type(raw) or ('error ' .. tostring(raw)),
                vals and '' or ' (unreadable)', (okZ and z ~= nil) and '0' or '1', table.concat(shown, ' ')));
        end
        local mem, timed = M.memoryTimers(), 0;
        for _, r in ipairs(mem) do if r.left then timed = timed + 1; end end
        say(('You: server id %s, %d timers from 0x063, %d of %d in game memory; game clock %s.'):format(
            tostring(M.myId()), #M.self, timed, #mem, M.gameTime() and 'found' or 'not found (the PC clock used)'));
        -- each of your statuses: what 0x063 said, what the game's memory holds, what's shown
        local gt = M.gameTime();
        say(('Clocks: game %s, PC %d (game - PC %s); 0x063 last seen %s.'):format(tostring(gt), os.time(),
            gt and tostring(gt - os.time()) or '?', M.selfAt and ('%.0f s ago'):format(M.clock() - M.selfAt) or 'never'));
        local function hex(v)
            v = tonumber(v);
            if not v then return '-'; end
            if v < 0 then v = v + 0x100000000; end
            return ('%08X'):format(v);
        end
        local shown = M.mine();
        for i, e in ipairs(shown) do
            local pk, mm;
            for _, r in ipairs(M.self) do if r.id == e.id and not pk then pk = r; end end
            for _, r in ipairs(mem) do if r.id == e.id and not mm then mm = r; end end
            say(('  %d %s: 0x063 %s (%s), memory %s (%s), shown %s'):format(e.id, game.buffName(e.id),
                pk and hex(pk.raw) or 'none', pk and (pk.ends and M.fmt(pk.ends - M.clock()) or 'no end') or '-',
                mm and hex(mm.raw) or 'none', mm and (mm.left and M.fmt(mm.left) or 'no end') or '-',
                e.left and M.fmt(e.left) or (e.noEnd and 'no end' or 'no time')));
            if i >= 32 then break; end
        end
        for _, m in ipairs(game.party()) do
            local list = m.slot == 0 and M.mine() or M.of(m.serverId);
            local ids = {};
            for _, e in ipairs(list) do
                local icon = require('modules.ui.windows.hud').statusIconState(e.id);
                ids[#ids + 1] = ('%d(%s%s)'):format(e.id, icon, e.left and (' ' .. M.fmt(e.left)) or '');
            end
            local mem = m.slot ~= 0 and M.fromMemory(m.serverId) or nil;
            say(('%s [slot %d, id %d]: %d shown: %s%s%s'):format(m.name, m.slot, m.serverId, #list, table.concat(ids, ' '),
                m.slot ~= 0 and (mem and ' (game memory)' or (M.party[m.serverId] and ' (0x076)' or ' (none known)')) or '',
                m.here and '' or ' (elsewhere)'));
        end
    end);
    if not ok then say('error: ' .. tostring(err)); end
    return lines;
end

---"28s", "4m", "1h": the time left as FFXIV shows it under an icon ('' when unknown).
function M.fmt(left)
    if not left then return ''; end
    if left >= 3600 then return ('%dh'):format(math.floor(left / 3600)); end
    if left >= 60 then return ('%dm'):format(math.floor(left / 60)); end
    return ('%ds'):format(math.ceil(left));
end

-- ---------------------------------------------------------------- buffs and debuffs

-- The statuses that harm you (the game's resources don't say which): the ailments, damage over time, stats
-- and gauges lowered, restrictions and the bard songs and spells foes put on you. Everything else is a buff.
M.DEBUFFS = set { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 28, 29,
    30, 31, 128, 129, 130, 131, 132, 133, 134, 135, 136, 137, 138, 139, 140, 141, 142, 143, 144, 145, 146, 147,
    148, 149, 155, 156, 157, 167, 168, 174, 175, 177, 186, 189, 192, 193, 194, 223, 259, 260, 261, 262, 263, 404,
    572, 597 };

function M.isDebuff(id) return M.DEBUFFS[id] == true; end

---Your statuses split in two, each in the game's order with its time left: buffs, debuffs.
local function readSplit()
    local good, bad = {}, {};
    for _, e in ipairs(M.mine()) do
        local into = M.isDebuff(e.id) and bad or good;
        into[#into + 1] = e;
    end
    return { good, bad };
end
---Your statuses, the good and the bad (kept for the frame while XIHQ draws: modules/ui/game frameKept).
function M.split()
    local two = require('modules.ui.game').frameKept('statusSplit', readSplit);
    return two[1], two[2];
end

return M;
