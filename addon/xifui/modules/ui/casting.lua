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

local M = { casts = {} };

M.START, M.INTERRUPT = 24931, 28787;
M.FLASH = 1.0;        -- seconds an interrupted bar stays (flashing)
M.GRACE = 2.0;        -- seconds past its time a bar with no end is kept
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
    if cat == 8 or cat == 9 or cat == 7 then
        if a.arg == M.INTERRUPT or (cat == 7 and a.message == 0) then interrupt(a.actor); return; end
        local c = { kind = nil, id = a.value, target = a.target, start = M.clock() };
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
        if c and not c.interrupted then M.casts[a.actor] = nil; end
    end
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

---Seconds left: from the game's own fraction done when given (yours), else the cast's time.
function M.remaining(c, frac)
    local now = M.clock();
    local elapsed = now - c.start;
    if frac and frac > 0.1 and frac < 1 then
        return math.max(0, elapsed * (1 - frac) / frac);
    end
    local total = (c.total and c.total > 0) and c.total or M.READY;
    if frac then return math.max(0, total * (1 - frac)); end
    return math.max(0, total - elapsed);
end

---"00.98": the countdown as FFXIV shows it.
function M.fmt(t)
    return ('%05.2f'):format(math.min(99.99, math.max(0, t or 0)));
end

return M;
