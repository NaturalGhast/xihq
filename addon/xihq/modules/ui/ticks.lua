--[[
* XIHQ - when your next resting and regen ticks land.
*
* The server's timing (LandSandBoat, as this install runs it):
*   resting   /heal starts a "healing" effect that ticks every HEALING_TICK_DELAY seconds (server\settings\map.lua,
*             10 by default) from when it began; the first tick heals nothing, so HP and MP first come up after
*             two of them (20 s), then on each one.
*   regen     Regen, Refresh and Regain (spells, songs, Meditate, gear, food, Auto-Regen...) are all the same
*             thing to the server: one clock per character, every 3 s or a little more, adding HP, MP and TP
*             together. So every source on a bar ticks on one beat.
*
* Nothing tells the client when a tick is due, so the times are synced to what it does see: your HP, MP and TP
* coming up. A rise on the expected beat re-anchors the beat (and, for regen, refines its period); two rises a
* beat apart start one when none is known. Before the first heal of a rest the time is counted from when you sat
* down. A regen kind shows while its status is on, or (gear, food) while its ticks are seen: two equal rises a
* beat apart.
*
* Other servers: the delays come from the server's profile (lib/serverprofile); XI: Forever Offline's from its
* own map.lua, as above. The gaps seen between ticks are recorded there, and learned in place of the profile's.
]]--

local M = {};

M.REST_STATUS = 33;       -- the entity status while resting
M.ENGAGED_STATUS = 1;     -- engaged: TP comes from hits, so its rises aren't ticks
M.REST_DEFAULT = 10;
M.REGEN_DEFAULT = 3;
M.TOL = 0.45;             -- a regen rise this near its beat is a tick (seconds)
M.REST_TOL = 1.0;
M.STALE = 30;             -- no tick seen this long: the beat is a guess

M.KINDS = {
    -- the statuses that add it (Paeon, Ballad and Meditate too); gear, food and the rest: seen ticking
    { key = 'regen', stat = 'hp', label = 'Regen', ids = { [42] = true, [195] = true, [233] = true, [539] = true } },
    { key = 'refresh', stat = 'mp', label = 'Refresh', ids = { [43] = true, [196] = true, [234] = true, [541] = true } },
    { key = 'regain', stat = 'tp', label = 'Regain', ids = { [170] = true, [801] = true } },
};

M.clock = function () return os.clock(); end

local function profile()
    local ok, sp = pcall(require, 'lib.serverprofile');
    return ok and sp or nil;
end

---A rule of this server's (lib/serverprofile), else def.
function M.rule(name, def)
    local sp = profile();
    if not sp then return def; end
    local ok, v = pcall(sp.rule, name, def);
    return ok and v or def;
end

---A gap seen between two ticks (kind 'rest' or 'regen'), for the server's profile to learn.
M.record = function (kind, gap)
    local sp = profile();
    if sp then pcall(sp.record, kind, nil, gap); end
end

function M.reset()
    M.prev, M.rest, M.ids, M.seenAt = nil, nil, {}, {};
    M.regen = { period = M.rule('regen_tick', M.REGEN_DEFAULT), cand = {}, last = {}, seen = {}, pulse = {} };
end
M.reset();

-- The server's seconds between resting ticks: on XI: Forever Offline read once from its map.lua
-- (HEALING_TICK_DELAY), else 10; elsewhere the profile's (or what was learned there).
local restRead;
function M.restDelay()
    local sp = profile();
    local okF, files = pcall(function () return sp.active().serverFiles; end);
    if sp and okF and not files then return M.rule('rest_tick', M.REST_DEFAULT); end
    if restRead == nil then
        restRead = false;
        pcall(function ()
            local root = tostring(AshitaCore:GetInstallPath()):gsub('[\\/]+$', '');
            local dir = root:match('^(.*)[\\/][^\\/]+$');
            if not dir then return; end
            local f = io.open(dir .. '\\server\\settings\\map.lua', 'r');
            if not f then return; end
            local text = f:read('*a');
            f:close();
            local n = tonumber(text:match('\n%s*HEALING_TICK_DELAY%s*=%s*(%d+)') or '');
            if n and n > 0 then restRead = n; end
        end);
    end
    return restRead or M.REST_DEFAULT;
end

---The next tick after now on a beat anchored at `at` (ticks at at + n * period, n >= minN).
function M.nextTick(at, period, now, minN)
    local n = math.max(minN or 1, math.floor((now - at) / period) + 1);
    return at + n * period;
end

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)); end
local function regenLo() return M.rule('regen_min', 2.5); end
local function regenHi() return M.rule('regen_max', 4); end

-- A regen tick of stat seen: two equal ones a beat apart show its kind (gear, food) without a status.
local function noteRegen(G, stat, d, now)
    local p = G.last[stat];
    if p and math.abs(now - p.t - G.period) <= 2 * M.TOL and p.d == d then G.seen[stat] = now; end
    G.last[stat] = { t = now, d = d };
end

-- HP / MP / TP came up by d: a rest tick, a regen tick, or neither.
local function rise(stat, d, now, beatOnly)
    local R, G = M.rest, M.regen;
    -- resting: HP and MP come up on its beat
    if R and stat ~= 'tp' then
        if R.synced and math.abs(now - R.at) <= 0.25 then return 'rest'; end   -- the other of HP / MP, same tick
        local n = math.floor((now - R.at) / R.period + 0.5);
        if n >= R.minN and math.abs(now - (R.at + n * R.period)) <= M.REST_TOL then
            R.at, R.minN, R.synced, R.cand, R.pulse = now, 1, true, nil, now;
            return 'rest';
        end
    end
    -- regen: on its beat
    if G.at then
        local n = math.floor((now - G.at) / G.period + 0.5);
        if math.abs(now - (G.at + n * G.period)) <= M.TOL then
            if n >= 1 then
                if n <= 3 then
                    G.period = clamp(G.period + ((now - G.at) / n - G.period) * 0.5, regenLo(), regenHi());
                end
                G.at = now;
            end
            if n ~= 0 or not G.last[stat] or G.last[stat].t < now - 0.5 then noteRegen(G, stat, d, now); end
            G.pulse[stat] = now;
            return 'regen';
        end
    end
    if beatOnly then return nil; end
    -- resting, off the beat (loaded mid-rest, or it slipped): two rises a rest beat apart re-anchor it
    if R and stat ~= 'tp' then
        if R.cand and math.abs(now - R.cand - R.period) <= M.REST_TOL then
            R.at, R.minN, R.synced, R.cand, R.pulse = now, 1, true, nil, now;
            return 'rest';
        end
        if not R.cand or now - R.cand > 0.25 then R.cand = now; end
    end
    -- two rises of stat a regen beat apart start a beat
    local c = G.cand[stat];
    if c and now - c.t >= regenLo() - 0.1 and now - c.t <= regenHi() then
        if not G.at then G.period = clamp(now - c.t, regenLo(), regenHi()); end
        G.at, G.cand[stat] = now, nil;
        G.last[stat] = c;
        noteRegen(G, stat, d, now);
        G.pulse[stat] = now;
        return 'regen';
    end
    G.cand[stat] = { t = now, d = d };
    return nil;
end
M.rise = rise;

---One frame: s = { hp, mp, tp, resting, engaged, ids = { [statusId] = true } } (nil: not in the world).
function M.update(now, s)
    if not s then M.prev, M.rest = nil, nil; return; end
    if not s.resting then M.seenAt.rest = nil; end
    if s.resting then
        if not M.rest then M.rest = { since = now, at = now, period = M.restDelay(), minN = M.rule('rest_first', 2) }; end
    else
        M.rest = nil;
    end
    M.ids = s.ids or {};
    local p = M.prev;
    if p then
        for _, stat in ipairs({ 'hp', 'mp', 'tp' }) do
            local d = (s[stat] or 0) - (p[stat] or 0);
            -- HP from 0 is a raise, not a tick; TP while engaged comes from hits too: only on a known beat
            if d > 0 and not (stat == 'hp' and (p.hp or 0) == 0) then
                local was = rise(stat, d, now, stat == 'tp' and s.engaged);
                M.gap(stat, was, now, s);
            end
        end
    end
    M.prev = { hp = s.hp, mp = s.mp, tp = s.tp };
end

-- The gaps between rises, as they came (not as the beat expected them), for the server's profile to learn its
-- delays from: resting, HP or MP up and not a regen tick (HP and MP the same tick count once); with a Regen,
-- Refresh or Regain status on and not resting, each stat's own. One missed (full HP) or a cure between is an
-- outlier the profile leaves out.
function M.gap(stat, was, now, s)
    local key;
    if s.resting then
        if stat == 'tp' or was == 'regen' then return; end
        key = 'rest';
    else
        if stat == 'tp' and s.engaged then return; end
        local on = false;
        for _, k in ipairs(M.KINDS) do
            if k.stat == stat then for id in pairs(k.ids) do if M.ids[id] then on = true; end end end
        end
        if not on then M.seenAt[stat] = nil; return; end
        key = stat;
    end
    local last = M.seenAt[key];
    if last and now - last <= 0.25 then return; end
    if last then M.record(key == 'rest' and 'rest' or 'regen', now - last); end
    M.seenAt[key] = now;
end

---What's ticking: { { key, label, stat, left (nil: beat unknown), frac (0..1 toward the tick), sure,
---pulse (seconds since its last tick was seen, nil: none) }, ... }; rest first, then Regen, Refresh, Regain.
function M.timers(now)
    local out = {};
    local R, G = M.rest, M.regen;
    if R then
        local nx = M.nextTick(R.at, R.period, now, R.minN);
        local span = (R.minN > 1 and nx <= R.at + R.minN * R.period + 1e-6) and R.minN * R.period or R.period;
        local left = nx - now;
        out[#out + 1] = { key = 'rest', label = 'Rest', left = left, frac = clamp(1 - left / span, 0, 1), sure = true,
            pulse = R.pulse and now - R.pulse or nil };
    end
    for _, k in ipairs(M.KINDS) do
        local on = false;
        for id in pairs(k.ids) do if M.ids[id] then on = true; break; end end
        local seen = G.seen[k.stat];
        if on or (seen and now - seen <= 2 * G.period + 0.5) then
            local e = { key = k.key, label = k.label, stat = k.stat, pulse = G.pulse[k.stat] and now - G.pulse[k.stat] or nil };
            if G.at then
                local nx = M.nextTick(G.at, G.period, now, 1);
                e.left = nx - now;
                e.frac = clamp(1 - e.left / G.period, 0, 1);
                e.sure = now - G.at <= M.STALE;
            end
            out[#out + 1] = e;
        end
    end
    return out;
end

---Your HP / MP / TP, whether you're resting or engaged, and your statuses, from the game.
function M.read()
    local game = require('modules.ui.game');
    local me = game.me();
    if not me then return nil; end
    local st = 0;
    pcall(function () st = AshitaCore:GetMemoryManager():GetEntity():GetStatus(me.index) or 0; end);
    local ids = {};
    for _, id in ipairs(game.buffs()) do ids[id] = true; end
    return { hp = me.hp, mp = me.mp, tp = me.tp, resting = st == M.REST_STATUS, engaged = st == M.ENGAGED_STATUS, ids = ids };
end

local polled;
---Reads the game and updates, once a frame; then what's ticking.
function M.poll()
    local now = M.clock();
    if polled ~= now then
        polled = now;
        local ok, s = pcall(M.read);
        M.update(now, ok and s or nil);
    end
    return M.timers(now);
end

return M;
