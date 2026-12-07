--[[
* xifui - who is casting what, from the game's action packet (0x028), for the cast bars (yours and your
* target's): the spell, item or ready move's name, how long it takes, and when it began.
*
* 0x028, bits from the packet's start, low bit first:
*   40 actor (32)  72 targets (6)  78 results (4)  82 category (4)  86 its argument (32: 24931 begins,
*   28787 interrupted)  118 info (32)  150 first target (32)  182 its results (4)  then a result: 186 miss
*   (3)  189 kind (2)  191 animation (12)  203 info (5)  208 scale (5)  213 value (17: the spell, item or
*   move)  230 message (10)
*
*   begins   8 a spell, 9 an item, 7 a weapon skill or a monster's move (message 0: it was interrupted);
*            a monster's move takes as long to ready as the server's mob_skills says (lib/mobskills)
*   ends     4 a spell, 5 an item, 3 a weapon skill, 11 a monster's move, 6 an ability
--]]

local M = { casts = {}, done = {}, learned = {} };   -- done: each actor's last cast that ended, and when

M.START, M.INTERRUPT = 24931, 28787;
M.FLASH = 1.0;        -- seconds an interrupted bar stays (flashing)
M.GRACE = 2.0;        -- seconds past its time a bar with no end is kept
M.LINGER = 1.0;       -- seconds after a cast ends that the game's own bar may still be up
M.SHOW_DONE = 0.3;    -- seconds a cast that landed stays up, full
M.READY = 1.5;        -- a monster's move not in lib/mobskills: how long it readies

M.clock = function () return os.clock(); end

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
    local ms = M.mobskills.ready[id] or M.mobskills.default;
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

local ENDS = { [3] = true, [4] = true, [5] = true, [6] = true, [11] = true };

local function interrupt(actor)
    local c = M.casts[actor];
    if c and not c.interrupted then
        c.interrupted = M.clock();
        c.stopped = M.progress(c);
    end
end

---A cast's fraction done (by the clock).
function M.progress(c)
    if c.stopped then return c.stopped; end
    local total = (c.total and c.total > 0) and c.total or M.READY;
    return math.max(0, math.min(1, (M.clock() - c.start) / total));
end

function M.packet_in(e)
    if e.id ~= 0x028 then return; end
    local a = M.parse(e.data);
    if not a or a.actor == 0 then return; end
    local cat = a.category;
    local dbg = require('lib.debug');
    if dbg.on and (cat == 8 or cat == 4) and a.actor == M.myId() then
        dbg.log('cast %s cat %d arg %d value %d message %d', cat == 8 and 'start' or 'end', cat, a.arg, a.value, a.message);
    end
    if cat == 8 or cat == 9 or cat == 7 then
        if a.arg == M.INTERRUPT or (cat == 7 and a.message == 0) then interrupt(a.actor); return; end
        local c = { kind = nil, id = a.value, target = a.target, start = M.clock() };
        M.done[a.actor] = nil;
        if cat == 8 then
            c.kind = 'ma';
            c.name, c.total, c.element = M.spellInfo(a.value);
        elseif cat == 9 then
            c.kind = 'item';
            c.name, c.total = M.itemInfo(a.value);
        else
            c.name, c.kind, c.total = M.moveInfo(a.value);
            if not c.total or c.total <= 0.3 then return; end   -- at once: no bar
        end
        if c.name and c.name ~= '' then M.casts[a.actor] = c; end
    elseif ENDS[cat] then
        local c = M.casts[a.actor];
        if c and not c.interrupted then
            M.casts[a.actor] = nil;
            M.done[a.actor] = { at = M.clock(), cast = c };
            if a.actor == M.myId() then M.learn(c); end
        end
        if cat == 4 and a.actor == M.myId() then
            -- your spell landed: watch the recast the server gives it (see M.tick)
            M.watch = { id = a.arg % 65536, till = M.clock() + M.WATCH, most = 0 };
        end
    end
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

M.SETTLE = 1.5;      -- how fast (per second) your cast's length estimate follows what the game's bar shows
M.speed = nil;       -- your casts' real length / their listed time, as the last one went (fast cast)
M.paceFix = nil;     -- your casts' real length / what the game's bar's pace said, as the last one went

---One of your casts landed: how long it really took is how long that spell or item takes next time, and
---tunes the guess for those not cast yet.
function M.learn(c)
    local took = M.clock() - c.start;
    if took < 0.2 or not c.kind then return; end
    M.learned[c.kind .. (c.id or 0)] = took;
    if c.total and c.total > 0 then M.speed = took / c.total; end
    if c.pace and c.pace > 0 then M.paceFix = took / c.pace; end
end

---Seconds left, and the fraction done to draw, from one clock so the two always agree (the countdown hits
---00.00 just as the bar fills). Anyone else's: the listed time. Yours (mine; frac: the game's own bar, when
---it is up): as long as that spell took you last time; one not cast yet starts at its listed time (scaled as
---your last cast went) and settles smoothly toward the game's bar's pace (it moves in steps), so the
---countdown never jumps.
function M.remaining(c, frac, mine)
    local now = M.clock();
    local elapsed = math.max(0, now - c.start);
    local listed = (c.total and c.total > 0) and c.total or M.READY;
    if not mine then
        return math.max(0, listed - elapsed), math.min(1, elapsed / listed);
    end
    if not c.est then
        local learned = M.learned[(c.kind or '') .. (c.id or 0)];
        if learned then c.est, c.fixed = learned, true;
        else c.est = listed * (M.speed or 1); end
        c.estAt = now;
    end
    if frac then
        -- the game's bar moves in steps: read its pace when it moves, not as it sits between steps
        if frac ~= c.lastFrac then c.lastFrac, c.fracAt = frac, now; end
        local at = c.fracAt - c.start;
        if frac >= 0.1 and frac < 1 and at > 0 then
            c.pace = at / frac;
            if not c.fixed then
                local dt = math.max(0, now - c.estAt);
                local step = (c.pace * (M.paceFix or 1) - c.est) * math.min(1, dt * M.SETTLE);
                -- longer, never faster than time passes: the countdown only goes down and the bar only fills
                c.est = c.est + math.min(step, dt * 0.9);
            end
        end
    end
    c.estAt = now;
    local total = math.max(c.est, elapsed);
    return math.max(0, total - elapsed), math.min(1, elapsed / total);
end

---"00.98": the countdown as FFXIV shows it.
function M.fmt(t)
    return ('%05.2f'):format(math.min(99.99, math.max(0, t or 0)));
end

return M;
