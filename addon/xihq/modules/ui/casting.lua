--[[
* XIHQ - who is casting what, from the game's action packet (0x028), for the cast bars (yours and your
* target's): the spell, item or ready move's name, how long it takes, and when it began.
*
* 0x028, bits from the packet's start, low bit first:
*   40 actor (32)  72 targets (6)  78 results (4)  82 category (4)  86 its argument (32; its low 16 bits:
*   24931 "ca" begins, 28787 "sp" interrupted; the high 16 the kind, e.g. "casm" for a spell)  118 info (32)  150 first target (32)  182 its results (4)  then a result: 186 miss
*   (3)  189 kind (2)  191 animation (12)  203 info (5)  208 scale (5)  213 value (17: the spell, item or
*   move)  230 message (10)
*
*   begins   8 a spell, 9 an item, 12 a ranged attack, 7 a weapon skill or a monster's move (message 0:
*            it was interrupted); a monster's move takes as long to ready as the server's mob_skills says
*            (lib/mobskills)
*   ends     4 a spell, 5 an item, 2 a ranged attack, 3 a weapon skill, 11 a monster's move, 6 an ability
*
* What you ask the server for (0x037 use an item, 0x01A cast / shoot / weapon skill / ability) names your bar
* when the game's own bar is up and no packet above has said what it is.
--]]

local M = { casts = {}, done = {}, learned = {} };   -- done: each actor's last cast that ended, and when

M.START, M.INTERRUPT = 24931, 28787;
M.FLASH = 1.0;        -- seconds an interrupted bar stays (flashing)
M.GRACE = 2.0;        -- seconds past its time a bar with no end is kept
M.LINGER = 1.0;       -- seconds after a cast ends that the game's own bar may still be up
M.SHOW_DONE = 0.35;   -- seconds a cast that landed stays up (running to full, then full)
M.GONE = 0.3;         -- seconds the game's own bar may be gone before your cast counts as cut short
M.FILL = 0.15;        -- seconds a landed cast's bar takes to run from where it was to full
M.READY = 1.5;        -- a monster's move not in lib/mobskills: how long it readies

M.clock = function () return os.clock(); end

-- The server's rules (lib/serverprofile).
local function profile()
    local ok, sp = pcall(require, 'lib.serverprofile');
    return ok and sp or nil;
end

local function res() return AshitaCore:GetResourceManager(); end
local function text(t) return require('modules.ui.game').text(t); end

-- Names and cast times (seams for tests).
M.spellInfo = function (id)
    local s = res():GetSpellById(id);
    if not s then return nil; end
    return text(s.Name), (s.CastTime or 0) / 4, s.Element;
end
M.itemInfo = function (id)
    local r = res():GetItemById(id);
    if not r then return nil; end
    return text(r.Name), r.CastTime or 0;
end
-- A move: its name, 'ws' or 'mob', and seconds to ready (a weapon skill: none, it is at once).
M.moveInfo = function (id)
    if id < 256 then
        local a = res():GetAbilityById(id);
        return a and text(a.Name) or nil, 'ws', 0;
    end
    local name = res():GetString('monsters.abilities', id - 256);
    return name ~= '' and name or nil, 'mob', M.readyTime(id);
end

---Seconds a monster's move takes to ready (the server's mob_skills).
function M.readyTime(id)
    if not M.mobskills then
        local ok, t = pcall(require, 'lib.mobskills');
        M.mobskills = ok and t or { default = M.READY * 1000, ready = {} };
    end
    local sp = profile();
    local ok, fits = pcall(function () return not sp or sp.trust('mobskills') ~= false; end);
    local ms = ((not ok or fits) and M.mobskills.ready[id]) or M.mobskills.default;
    return ms / 1000;
end

---Bits of a packet, low bit first, from bit `at` (n of them).
function M.bits(s, at, n)
    local v, mul = 0, 1;
    for i = 0, n - 1 do
        local p = at + i;
        local b = s:byte(math.floor(p / 8) + 1) or 0;
        if math.floor(b / 2 ^ (p % 8)) % 2 == 1 then v = v + mul; end
        mul = mul * 2;
    end
    return v;
end

---The parts of an action packet the cast bars use.
function M.parse(s)
    if type(s) ~= 'string' or #s < 32 then return nil; end
    return {
        actor = M.bits(s, 40, 32), category = M.bits(s, 82, 4), arg = M.bits(s, 86, 32),
        target = M.bits(s, 150, 32), value = M.bits(s, 213, 17), message = M.bits(s, 230, 10),
    };
end

local ENDS = { [2] = true, [3] = true, [4] = true, [5] = true, [6] = true, [11] = true };

local function interrupt(actor)
    local c = M.casts[actor];
    if c and not c.interrupted then
        c.interrupted = M.clock();
        c.stopped = M.progress(c);
        if actor == M.myId() then M.record('cut'); end
    end
end

---A cast's fraction done (by the clock).
function M.progress(c)
    if c.stopped then return c.stopped; end
    local total = c.est or ((c.total and c.total > 0) and c.total or M.READY);   -- yours: its estimated length
    return math.max(0, math.min(1, (M.clock() - c.start) / total));
end

M.interrupt = function (actor) interrupt(actor); end

-- Messages (0x029) the server answers an item use or an action with when it refuses it: no cast starts.
local REFUSED = {};
for _, m in ipairs({ 4, 5, 16, 17, 18, 34, 40, 47, 48, 49, 55, 56, 71, 72, 78, 87, 88, 89, 90, 92, 128, 154, 155,
    190, 191, 192, 193, 198, 217, 219, 313, 316, 328, 338, 445, 446, 517, 579, 580, 801 }) do REFUSED[m] = true; end

local function u32(s, at)
    local a, b, c, d = s:byte(at + 1, at + 4);
    return (a or 0) + (b or 0) * 256 + (c or 0) * 65536 + (d or 0) * 16777216;
end

function M.packet_in(e)
    if e.id == 0x029 and type(e.data) == 'string' and #e.data >= 0x1A then
        -- refused ("Unable to use item.", say): the game's bar may still show; nothing is cast
        local s = e.data;
        local msg = s:byte(0x19) + s:byte(0x1A) * 256;
        if REFUSED[msg] and u32(s, 0x04) == M.myId() then
            M.asked, M.refused, M.lastOut = nil, { at = M.clock() }, nil;
            local dbg = require('lib.debug');
            if dbg.on then dbg.log('refused: message %d', msg); end
        end
        return;
    end
    if e.id ~= 0x028 then return; end
    local a = M.parse(e.data);
    if not a or a.actor == 0 then return; end
    local cat = a.category;
    local dbg = require('lib.debug');
    if dbg.on and cat ~= 1 and a.actor == M.myId() then
        dbg.log('action cat %d arg %d (low %d) value %d message %d target %d', cat, a.arg, a.arg % 65536, a.value,
            a.message, a.target);
    end
    if cat == 8 or cat == 9 or cat == 7 or cat == 12 then
        if a.arg % 65536 == M.INTERRUPT or (cat == 7 and a.message == 0) then interrupt(a.actor); return; end
        local c = { kind = nil, id = a.value, target = a.target, start = M.clock() };
        M.done[a.actor] = nil;
        if a.actor == M.myId() then M.refused = nil; end
        if cat == 8 then
            c.kind = 'ma';
            c.name, c.total, c.element = M.spellInfo(a.value);
        elseif cat == 9 then
            c.kind = 'item';
            c.name, c.total = M.itemInfo(a.value);
        elseif cat == 12 then
            c.kind, c.id, c.name = 'ra', 0, 'Ranged Attack';
        else
            c.name, c.kind, c.total = M.moveInfo(a.value);
            if not c.total or c.total <= 0.3 then return; end   -- at once: no bar
        end
        if c.name and c.name ~= '' then M.casts[a.actor] = c; end
    elseif ENDS[cat] then
        local c = M.casts[a.actor];
        if c and not c.interrupted then
            M.casts[a.actor] = nil;
            -- where its bar was as it landed: it runs from there to full (M.landing)
            local mine = a.actor == M.myId();
            local left, frac = M.remaining(c, nil, mine);
            M.done[a.actor] = { at = M.clock(), cast = c, left = left, frac = frac };
            if mine then M.learn(c); end
        end
        if cat == 4 and a.actor == M.myId() then
            -- your spell landed: watch the recast the server gives it (see M.tick)
            M.watch = { id = a.arg % 65536, till = M.clock() + M.WATCH, most = 0 };
        end
    end
end

-- ---------------------------------------------------------------- what you asked for

M.ASKED = 3.0;        -- seconds what you asked for may name the game's bar
M.HOLD = 0.5;         -- seconds the game's bar shows before the server says what for (or refuses it): no bar yet
M.RESEND = 1.0;       -- seconds the game sends a packet again while the server hasn't acknowledged it (~0.43 s)

local function u16(s, at)
    local a, b = s:byte(at + 1, at + 2);
    return (a or 0) + (b or 0) * 256;
end

---The item in a bag's slot (a seam for tests).
M.bagItem = function (bag, slot)
    local ok, id = pcall(function ()
        local it = AshitaCore:GetMemoryManager():GetInventory():GetContainerItem(bag, slot);
        return it and it.Id;
    end);
    return ok and id or nil;
end

---What you asked the server for (outgoing): { kind, id, name, total, at }, kept in M.asked. The game sends a
---packet again (the same sync, 0x02) until the server acknowledges it: one ask, seen once.
function M.packet_out(e)
    local s = e.data;
    if type(s) ~= 'string' then return; end
    if e.id ~= 0x037 and e.id ~= 0x01A then return; end
    local seen = M.lastOut;
    if seen and seen.data == s and M.clock() - seen.at < M.RESEND then return; end
    local ask;
    if e.id == 0x037 and #s >= 0x11 then
        -- use an item: its slot (0x0E) in a bag (0x10)
        local id = M.bagItem(s:byte(0x11), s:byte(0x0F));
        if id and id > 0 and id < 65535 then
            local name, total = M.itemInfo(id);
            ask = { kind = 'item', id = id, name = name, total = total };
        end
    elseif e.id == 0x01A and #s >= 0x0E then
        -- an action: its category (0x0A) and what (0x0C)
        local cat, param = u16(s, 0x0A), u16(s, 0x0C);
        if cat == 0x03 then
            local name, total, element = M.spellInfo(param);
            ask = { kind = 'ma', id = param, name = name, total = total, element = element };
        elseif cat == 0x10 then
            ask = { kind = 'ra', id = 0, name = 'Ranged Attack' };
        elseif cat == 0x07 then
            ask = { kind = 'ws', id = param, name = (M.moveInfo(param)) };
        elseif cat == 0x09 then
            local ok, a = pcall(function () return res():GetAbilityById(param + 0x200); end);
            ask = { kind = 'ja', id = param + 0x200, name = ok and a and text(a.Name) or nil };
        end
    end
    if ask and ask.name and ask.name ~= '' then
        ask.at = M.clock();
        M.asked, M.lastOut = ask, { data = s, at = ask.at };
        local dbg = require('lib.debug');
        if dbg.on then dbg.log('asked 0x%03X: %s %s %s (sync %d)', e.id, ask.kind, tostring(ask.id), ask.name, u16(s, 0x02)); end
    end
end

---Whether the server just refused what you asked for: true while the game's bar (frac) still shows for it,
---or for a few seconds if the bar has not shown yet.
function M.wasRefused(frac)
    local r = M.refused;
    if not r then return false; end
    if frac then r.saw = true; return true; end
    if r.saw or M.clock() - r.at > M.ASKED then M.refused = nil; return false; end
    return true;
end

---What you asked for in the last few seconds, or nil.
function M.recentAsk()
    local a = M.asked;
    if a and M.clock() - a.at <= M.ASKED then return a; end
    return nil;
end

-- ---------------------------------------------------------------- the recasts spells really have

-- The game's spell list gives each spell a recast; the server may give it another (or none, as for an
-- avatar's summoning). After each spell of yours lands, its timer is watched for a moment: what it shows is
-- the recast the tooltip gives from then on (this session).
M.WATCH = 1.5;        -- seconds after a spell lands to watch its recast timer
M.seenRecast = {};    -- [spell id] = seconds (0: none)

M.myId = function ()
    local ok, id = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0); end);
    return ok and id or 0;
end
M.spellTimer = function (id)
    local ok, t = pcall(function () return AshitaCore:GetMemoryManager():GetRecast():GetSpellTimer(id); end);
    return ok and (t or 0) / 60 or 0;
end

---Each frame: reads the watched spell's recast timer; once the watch is over, keeps the longest it showed.
function M.tick()
    local w = M.watch;
    if not w then return; end
    local t = M.spellTimer(w.id);
    if t > 0 and t < 3 * 3600 and t > w.most then w.most = t; end
    if M.clock() >= w.till then
        M.seenRecast[w.id] = math.floor(w.most + 0.5);
        M.watch = nil;
    end
end

---The recast a spell has: what was seen when you last cast it, else the listed one.
function M.recastOf(id, listed)
    local seen = M.seenRecast[id];
    if seen ~= nil then return seen; end
    return listed;
end

---What an actor (server id) is casting now: { kind, id, name, total, start, target, interrupted, element },
---or nil. Finished, long-gone and flashed-out casts are dropped here.
function M.of(actor)
    local c = actor and M.casts[actor];
    if not c then return nil; end
    local now = M.clock();
    if c.interrupted then
        if now - c.interrupted > M.FLASH then M.casts[actor] = nil; return nil; end
        return c;
    end
    local total = (c.total and c.total > 0) and c.total or M.READY;
    if now - c.start > total + M.GRACE then M.casts[actor] = nil; return nil; end
    return c;
end

-- Your casts' length. The game's own bar is no guide: it runs a third longer than the listed cast time
-- (Ramuh, listed 5 s: the game's bar took 6.7 s) and knows nothing of fast cast. The server ends a cast on
-- its next check, so the same spell lands a quarter second sooner or later (Ramuh: 5.43 s, 5.66 s): the
-- guess is the longest of the last few times, so a cast lands a little before the countdown ends (the
-- last of it runs down quickly, M.landing) rather than sitting at 00.00. One not cast yet: its listed time
-- scaled as your last cast went, or plus LAG before any has.
--
-- Each of your casts that lands is also kept per server (lib/serverprofile): on another server than XI: Forever
-- Offline, a spell's earlier casts there are its length before you cast it this session, and LAG is the
-- server's profile's.
M.LAG = 0.7;

---How late a cast lands after its listed time, before yours are learned (the server's profile).
function M.lag()
    local sp = profile();
    if not sp then return M.LAG; end
    local ok, v = pcall(sp.rule, 'cast_lag', M.LAG);
    return ok and tonumber(v) or M.LAG;
end

---A cast of yours seen to its end (kind 'cast', key, seconds) or cut short ('cut'), for the server's profile.
M.record = function (kind, key, v)
    local sp = profile();
    if sp then pcall(sp.record, kind, key, v); end
end
M.KEEP = 3;          -- how many of a spell's last times are kept
M.speed = nil;       -- your last cast's real length (its longest) / its listed time

---One of your casts landed: how long it really took is how long that spell or item takes next time, and
---scales the guess for those not cast yet.
function M.learn(c)
    local took = M.clock() - c.start;
    if took < 0.2 or not c.kind then return; end
    local key = c.kind .. (c.id or 0);
    local times = M.learned[key] or {};
    table.insert(times, 1, took);
    times[M.KEEP + 1] = nil;
    M.learned[key] = times;
    if c.total and c.total > 0 then M.speed = math.max(unpack(times)) / c.total; end
    if c.kind == 'ma' or c.kind == 'item' then M.record('cast', key, took); end
end

---How long one of your casts should take (seconds).
function M.length(c)
    local times = M.learned[(c.kind or '') .. (c.id or 0)];
    if times and #times > 0 then return math.max(unpack(times)); end
    local listed = (c.total and c.total > 0) and c.total or M.READY;
    local sp = profile();
    if sp then
        local ok, kept = pcall(sp.castLength, (c.kind or '') .. (c.id or 0), listed);
        if ok and kept then return kept; end
    end
    if M.speed then return listed * M.speed; end
    return listed + M.lag();
end

---A cast that just landed, as its bar shows it: { frac, left } running from where it was to full over
---FILL seconds, then full; nil once SHOW_DONE is over. d: M.done's entry.
function M.landing(d)
    local since = M.clock() - d.at;
    if since >= M.SHOW_DONE then return nil; end
    local t = math.min(1, since / M.FILL);
    local from, left = d.frac or 1, d.left or 0;
    return from + (1 - from) * t, left * (1 - t);
end

---Seconds left, and the fraction done to draw, from one clock so the two agree and the countdown runs at
---the speed of time. Yours (mine): as long as M.length says; it holds at 00.00, full, if the spell has not
---landed yet. Anyone else's: the listed time.
function M.remaining(c, frac, mine)
    local now = M.clock();
    local elapsed = math.max(0, now - c.start);
    local total;
    if mine then
        if c.kind == 'ra' and not M.learned.ra0 then
            if frac then return nil, frac; end
            return nil, M.progress(c);
        end
        c.est = c.est or M.length(c);
        total = c.est;
    else
        total = ((c.total and c.total > 0) and c.total or M.READY) + (c.kind == 'mob' and 0 or M.lag());
    end
    return math.max(0, total - elapsed), math.min(1, elapsed / total);
end

---"00.98": the countdown as FFXIV shows it.
function M.fmt(t)
    return ('%05.2f'):format(math.min(99.99, math.max(0, t or 0)));
end

return M;
