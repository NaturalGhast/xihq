--[[
* XIHQ - skillchains and magic bursts on your target, for the hotbars: what a weapon skill would make next
* (Liquefaction then Impaction: Fusion), and which spells would burst a skillchain just made.
*
* From the game's action packet (0x028, bits as modules/ui/casting.lua reads them):
*   category 3   a weapon skill landed: its id at bit 86; the first target at 150, its message at 230 (188:
*                it missed); its added effect, when bit 271 is set, has its message at 299 (10 bits)
*   category 13  a pet's move landed (Blood Pacts): its id at bit 86, the rest as a weapon skill's
*   category 11  a pet's move by its mob skill id (Ready moves, automaton weapon skills)
*   any category whose added effect is a skillchain (messages 288-301 and 385-398, 767-770 the level 4
*                ones): a skillchain was made on that target
* A weapon skill opens a chain with its properties (lib/wsprops, from the server's weapon_skills.yaml); the
* next one closes it when the pair makes something (M.COMBOS). A pet's move does the same with its own
* (lib/petsc, from the server's pet_skills and mob_skills): the server runs both through GetSkillChainEffect
* (CPetEntity::OnPetSkillFinished, CBattleEntity::OnMobSkillFinished), so a summoner chains with their avatar
* either way round, and anyone's pet counts as anyone's weapon skill does.
*
* The rules are the server's (LandSandBoat, src/map/utils/battleutils.cpp, GetSkillChainEffect and
* FormSkillchain; magic bursts: scripts/combat/basic/magic_burst.lua):
*   - a weapon skill that lands puts a skillchain effect on the target: 10 s, its properties
*   - the next one chains only when more than 3 s have passed since the last step (GetStartTime() + 3s) and
*     the effect is still on; one too early, or one that makes nothing, starts over (10 s, its properties)
*   - a skillchain made starts the clock again and is 1 s shorter than the step before (10, 9, 8, ... s)
*   - which: the first pair that makes something, the opener's properties in order, then the closer's
*   - a magic burst: while a made skillchain's effect is on, by its elements (skillchainElementTable)
* The effect wears off on the server's status tick, so its end can be a little later than counted here.
*
* Spells and job abilities open chains too (lib/scopeners, from chains' skills.lua):
*   category 4   your spell landed under Chain Affinity or Azure Lore (BLU) or Immanence (SCH), as you began
*                casting it: its properties, as a weapon skill's; a helix's next step waits 5 s
*   category 6, 14  Wild Flourish or Konzen-ittai made the target chainbound (message 529): a chain of their
*                properties, the next step after 2 s, 1 s shorter than a weapon skill's
*   an aeonic weapon skill (its weapon in hand, Aftermath on) opens with Light or Darkness before its own
*   properties. Others' spells open nothing here (their buffs aren't known); what they make still shows.
*
* Other servers' windows differ: the times and level 4 chains come from the server's profile
* (lib/serverprofile; XI: Forever Offline's are the ones above), and each weapon skill that closes, or fails to
* close, a predicted chain is recorded there against the window.
--]]

local M = { chains = {} };

M.OPEN, M.CLOSE, M.STEP = 3, 10, 1;   -- seconds: the wait before a chain goes on, the effect, less per step
M.clock = function () return os.clock(); end
M.last = {};   -- [target] = { at, props, step }: its last step, kept past the window (to learn how long it is)

local function profile()
    local ok, sp = pcall(require, 'lib.serverprofile');
    return ok and sp or nil;
end

---The window on this server: open, close, step (seconds).
function M.timing()
    local sp = profile();
    if not sp then return M.OPEN, M.CLOSE, M.STEP; end
    return sp.rule('sc_open', M.OPEN), sp.rule('sc_close', M.CLOSE), sp.rule('sc_step', M.STEP);
end

M.LEVEL = {
    Transfixion = 1, Compression = 1, Liquefaction = 1, Scission = 1, Reverberation = 1, Detonation = 1,
    Induration = 1, Impaction = 1, Gravitation = 2, Distortion = 2, Fusion = 2, Fragmentation = 2,
    Light = 3, Darkness = 3, ['Light II'] = 4, ['Darkness II'] = 4,
};
M.PROPS = { 'Transfixion', 'Compression', 'Liquefaction', 'Scission', 'Reverberation', 'Detonation', 'Induration',
    'Impaction', 'Gravitation', 'Distortion', 'Fusion', 'Fragmentation', 'Light', 'Darkness' };

-- the elements a skillchain can be burst with (the game's element ids: 0 Fire .. 7 Dark)
M.ELEMENT_NAMES = { [0] = 'Fire', 'Ice', 'Wind', 'Earth', 'Lightning', 'Water', 'Light', 'Dark' };
M.ELEMENT_OF = {};
for id, n in pairs(M.ELEMENT_NAMES) do M.ELEMENT_OF[n] = id; end
M.BURST = {
    Transfixion = { 'Light' }, Compression = { 'Dark' }, Liquefaction = { 'Fire' }, Scission = { 'Earth' },
    Reverberation = { 'Water' }, Detonation = { 'Wind' }, Induration = { 'Ice' }, Impaction = { 'Lightning' },
    Fusion = { 'Fire', 'Light' }, Fragmentation = { 'Wind', 'Lightning' }, Gravitation = { 'Earth', 'Dark' },
    Distortion = { 'Water', 'Ice' }, Light = { 'Fire', 'Wind', 'Lightning', 'Light' },
    Darkness = { 'Earth', 'Water', 'Ice', 'Dark' },
};
M.BURST['Light II'], M.BURST['Darkness II'] = M.BURST.Light, M.BURST.Darkness;

-- a few letters for a hotbar slot
M.SHORT = {
    Transfixion = 'Trans', Compression = 'Comp', Liquefaction = 'Liq', Scission = 'Sciss', Reverberation = 'Reverb',
    Detonation = 'Deton', Induration = 'Indur', Impaction = 'Impact', Gravitation = 'Grav', Distortion = 'Dist',
    Fusion = 'Fusion', Fragmentation = 'Frag', Light = 'Light', Darkness = 'Dark', ['Light II'] = 'Light II',
    ['Darkness II'] = 'Dark II',
};

-- what the last step was and what closes it: [opener .. '>' .. closer] = the skillchain
M.COMBOS = {
    ['Light>Light'] = 'Light II', ['Darkness>Darkness'] = 'Darkness II',
    ['Fusion>Fragmentation'] = 'Light', ['Fragmentation>Fusion'] = 'Light',
    ['Gravitation>Distortion'] = 'Darkness', ['Distortion>Gravitation'] = 'Darkness',
    ['Liquefaction>Impaction'] = 'Fusion', ['Distortion>Fusion'] = 'Fusion',
    ['Induration>Reverberation'] = 'Fragmentation', ['Gravitation>Fragmentation'] = 'Fragmentation',
    ['Detonation>Compression'] = 'Gravitation', ['Fusion>Gravitation'] = 'Gravitation',
    ['Transfixion>Scission'] = 'Distortion', ['Fragmentation>Distortion'] = 'Distortion',
    ['Impaction>Liquefaction'] = 'Liquefaction', ['Scission>Liquefaction'] = 'Liquefaction',
    ['Liquefaction>Scission'] = 'Scission', ['Detonation>Scission'] = 'Scission',
    ['Transfixion>Reverberation'] = 'Reverberation', ['Scission>Reverberation'] = 'Reverberation',
    ['Compression>Detonation'] = 'Detonation', ['Scission>Detonation'] = 'Detonation', ['Impaction>Detonation'] = 'Detonation',
    ['Reverberation>Induration'] = 'Induration',
    ['Induration>Impaction'] = 'Impaction', ['Reverberation>Impaction'] = 'Impaction',
    ['Compression>Transfixion'] = 'Transfixion',
    ['Induration>Compression'] = 'Compression', ['Transfixion>Compression'] = 'Compression',
};

-- the skillchain messages (damage and recovery)
M.MESSAGES = {};
do
    local order = { 'Light', 'Darkness', 'Gravitation', 'Fragmentation', 'Distortion', 'Fusion', 'Compression',
        'Liquefaction', 'Induration', 'Reverberation', 'Transfixion', 'Scission', 'Detonation', 'Impaction' };
    for i, n in ipairs(order) do M.MESSAGES[287 + i] = n; M.MESSAGES[384 + i] = n; end
    M.MESSAGES[767], M.MESSAGES[768], M.MESSAGES[769], M.MESSAGES[770] = 'Light II', 'Darkness II', 'Light II', 'Darkness II';
end

---A weapon skill's properties ({ 'Scission', ... }), or nil.
function M.wsProps(id)
    if not M.ws then
        local ok, t = pcall(require, 'lib.wsprops');
        M.ws = ok and t or {};
    end
    local sp = profile();
    if sp and sp.trust('wsprops') == false then return nil; end
    return M.ws[tonumber(id) or -1];
end

local function petData()
    if M.pets == nil then   -- the profile's patch laid over (retail: automaton weapon skills)
        local sp = profile();
        local ok, t = false, nil;
        if sp then ok, t = pcall(sp.table, 'petsc'); end
        if not ok or type(t) ~= 'table' then ok, t = pcall(require, 'lib.petsc'); end
        M.pets = ok and type(t) == 'table' and t or false;
    end
    local sp = profile();
    if not M.pets or (sp and sp.trust('wsprops') == false) then return nil; end
    return M.pets;
end

---A pet move's properties ({ 'Liquefaction', ... }), by the id the pet bars and macros have it (Punch: 544), or
---nil.
function M.petProps(id)
    local t = petData();
    return t and t.moves and t.moves[tonumber(id) or -1] or nil;
end

---A pet move's properties by its action packet's category (13 or 11) and id, or nil.
function M.petFinish(cat, id)
    local t = petData();
    return t and t[cat] and t[cat][tonumber(id) or -1] or nil;
end

---Spells and job abilities that open chains, and the aeonic weapon skills (lib/scopeners), or {}.
function M.openers()
    if M.open == nil then
        local ok, t = pcall(require, 'lib.scopeners');
        M.open = ok and type(t) == 'table' and t or {};
    end
    return M.open;
end

M.AFFINITY = { [163] = true, [164] = true, [470] = true };   -- Azure Lore, Chain Affinity, Immanence
M.AFTERMATH = { [270] = true, [271] = true, [272] = true };

local function hasBuff(set)
    local ok, list = pcall(function () return require('modules.ui.game').buffs(); end);
    for _, id in ipairs(ok and list or {}) do
        if set[id] then return true; end
    end
    return false;
end
M.hasBuff = hasBuff;

local function myId()
    local ok, id = pcall(function () return require('modules.ui.casting').myId(); end);
    return ok and id or 0;
end

---A spell's properties when it would open or close a chain (a BLU spell under Chain Affinity or Azure Lore, a
---SCH spell under Immanence), or nil. armed: the buff is on (else: is on now).
function M.spellProps(id, armed)
    local o = M.openers();
    local props = o.spells and o.spells[tonumber(id) or -1];
    if not props then return nil; end
    if armed == nil then armed = hasBuff(M.AFFINITY); end
    return armed and props or nil;
end

---A weapon skill's properties with its aeonic one first when it's yours, its weapon in hand and Aftermath on.
function M.aeonic(id, props)
    local a = props and M.openers().aeonic and M.openers().aeonic[tonumber(id) or -1];
    if not a or not hasBuff(M.AFTERMATH) then return props; end
    local ok, hand = pcall(function ()
        local game = require('modules.ui.game');
        local m, r = game.equipped(0), game.equipped(2);
        return (m and m.name == a[2]) or (r and r.name == a[2]);
    end);
    if not (ok and hand) then return props; end
    local out = { a[1] };
    for _, p in ipairs(props) do out[#out + 1] = p; end
    return out;
end

-- a move that missed (or was parried) opens nothing: the server's skillchain step wants it to land
M.MISSED = { [188] = true, [158] = true, [324] = true, [282] = true, [32] = true, [70] = true, [658] = true };

---The skillchain an opener's properties and a closer's make, or nil: as the server picks it, the first pair
---that makes one, the opener's properties in order, then the closer's.
function M.combine(opener, closer)
    local sp = profile();
    local level4 = not sp or sp.rule('sc_level4', true) ~= false;
    for _, o in ipairs(opener or {}) do
        for _, c in ipairs(closer or {}) do
            local r = M.COMBOS[o .. '>' .. c];
            if r and (level4 or M.LEVEL[r] ~= 4) then return r; end
        end
    end
    return nil;
end

local bits = function (s, at, n) return require('modules.ui.casting').bits(s, at, n); end

function M.packet_in(e)
    if e.id ~= 0x028 then return; end
    local s = e.data;
    if type(s) ~= 'string' or #s < 32 then return; end
    local cat = bits(s, 82, 4);
    local actor = bits(s, 40, 32);
    if cat == 8 then   -- a cast begins (or is cut): whether your spell will open a chain is known now
        if actor == myId() then
            M.armed = bits(s, 86, 16) ~= 28787 and hasBuff(M.AFFINITY) or nil;
        end
        return;
    end
    local target = bits(s, 150, 32);
    if target == 0 then return; end
    local made = bits(s, 271, 1) == 1 and M.MESSAGES[bits(s, 299, 10)] or nil;
    local now = M.clock();
    local _, CLOSE, STEP = M.timing();
    local delay = cat == 4 and M.openers().delay and M.openers().delay[bits(s, 86, 32)] or nil;
    if made then
        local was = M.on(target);
        local dur = (was and was.dur or CLOSE) - STEP;
        local OPEN = M.timing();
        M.chains[target] = { props = { made }, made = made, at = now, step = (was and was.step or 1) + 1,
            dur = math.max(STEP, dur) + (delay and delay - OPEN or 0), open = delay };
        if cat == 3 or ((cat == 11 or cat == 13) and M.petFinish(cat, bits(s, 86, 32))) then M.learn(target, true, now); end
        M.last[target] = { at = now, props = { made }, step = M.chains[target].step, dur = M.chains[target].dur };
        return;
    end
    local props, pet;
    local message = bits(s, 230, 10);
    if cat == 3 then
        props = M.wsProps(bits(s, 86, 32));
        if props and actor == myId() then props = M.aeonic(bits(s, 86, 32), props); end
    elseif cat == 11 or cat == 13 then
        props = M.petFinish(cat, bits(s, 86, 32));
        pet = props ~= nil or nil;
    elseif cat == 4 then
        local armed = M.armed;
        if actor == myId() then M.armed = nil; end
        if actor ~= myId() or not armed then return; end
        props = M.spellProps(bits(s, 86, 32), true);
    elseif (cat == 6 or cat == 14) and message == 529 then   -- chainbound
        local o = M.openers();
        props = o.ja and o.ja[bits(s, 86, 32)];
        if props then
            local OPEN = M.timing();
            M.chains[target] = { props = props, at = now, step = 1, dur = CLOSE - 1, open = OPEN - 1, bound = true };
            M.last[target] = nil;
        end
        return;
    else
        return;
    end
    if M.MISSED[message] then return; end   -- missed: nothing on the target
    if props then
        local OPEN = M.timing();
        local dur = CLOSE + (delay and delay - OPEN or 0);
        M.learn(target, false, now, props);
        M.chains[target] = { props = props, at = now, step = 1, ws = bits(s, 86, 32), pet = pet, dur = dur,
            open = delay };
        M.last[target] = { at = now, props = props, step = 1, dur = dur, open = delay };
    end
end

---A weapon skill landed on a target with a step before it: made a skillchain, or made none though the pair
---would and the window was open as predicted (missed): recorded against the time since that step
---(lib/serverprofile learns the window from it).
function M.learn(target, made, now, props)
    local l = M.last[target];
    if not l then return; end
    local t = now - l.at;
    if t > 30 then M.last[target] = nil; return; end
    if not made then
        local OPEN = l.open or M.timing();
        if t <= OPEN or t > (l.dur or M.CLOSE) or not M.combine(l.props, props) then return; end
    end
    local sp = profile();
    if sp then pcall(sp.record, made and 'scmade' or 'scmiss', nil, { t, l.step }); end
end

---The chain on a target (server id) while it can still be closed or burst, or nil.
function M.on(target)
    local c = target and M.chains[target];
    if not c then return nil; end
    local _, CLOSE = M.timing();
    if M.clock() - c.at > (c.dur or CLOSE) then M.chains[target] = nil; return nil; end
    return c;
end

---Your target's server id, or nil.
M.target = function ()
    local game = require('modules.ui.game');
    local ok, e = pcall(function () return game.entity(game.targetIndex()); end);
    return ok and e and e.serverId or nil;
end

-- which spells a burst does something for (lib/burstspells, from the server's spell scripts): true (more damage),
-- 'macc' (enfeebles: more magic accuracy), 'blue' (only under Burst Affinity or Azure Lore). Healing magic lights
-- only on an undead target (lib/undead), where the server's Cure deals damage, burst and all; enhancing magic
-- never.
M.HEALING = 33;
M.NO_BURST_SKILL = { [34] = true };
M.NUKE_SKILL = { [32] = true, [35] = true, [36] = true, [37] = true, [39] = true, [40] = true, [43] = true };   -- without the list
M.BLUE_BURST_BUFFS = { [163] = true, [165] = true };   -- Azure Lore, Burst Affinity
function M.burstList()
    if M.burstSpells == nil then
        local ok, t = pcall(require, 'lib.burstspells');
        M.burstSpells = ok and type(t) == 'table' and t or false;
    end
    return M.burstSpells or nil;
end

---true when a monster (server id) is undead: from lib/undead (made by tools/gen_undead.py from the server's
---ecosystems and spawns) where it fits, or the server's own list (lib/serverprofile: table 'undead').
function M.isUndead(serverId)
    if M.undead == nil then
        local ok, t = pcall(function () return require('lib.serverprofile').table('undead'); end);
        M.undead = ok and type(t) == 'table' and t or false;
        M.undeadRuns = {};
    end
    serverId = tonumber(serverId);
    if not M.undead or not serverId then return false; end
    local b, idx = math.floor(serverId / 4096), serverId % 4096;
    local runs = M.undeadRuns[b];
    if not runs then
        runs = {};
        for first, last in tostring(M.undead[b] or ''):gmatch('(%d+)%-?(%d*)') do
            runs[#runs + 1] = { tonumber(first), tonumber(last) or tonumber(first) };
        end
        M.undeadRuns[b] = runs;
    end
    for _, r in ipairs(runs) do
        if idx >= r[1] and idx <= r[2] then return true; end
    end
    return false;
end

---Whether Cure on an undead target bursts on this server (lib/serverprofile: cure_undead).
function M.cureBursts()
    local sp = profile();
    return not sp or sp.rule('cure_undead', true) ~= false;
end

local function blueReady()
    local ok, list = pcall(function () return require('modules.ui.game').buffs(); end);
    for _, id in ipairs(ok and list or {}) do
        if M.BLUE_BURST_BUFFS[id] then return true; end
    end
    return false;
end

---true when a spell ({ id, element, targets, skill } as game.resolve gives it) would burst a skillchain on a
---target (server id): an element, aimed at enemies, and a spell a burst does something for there.
function M.bursts(a, target)
    local T_ENEMY = 0x20;
    if not (a.element and a.element >= 0 and a.element <= 7) then return false; end
    if a.targets ~= nil and math.floor(a.targets / T_ENEMY) % 2 ~= 1 then return false; end
    if a.skill and M.NO_BURST_SKILL[a.skill] then return false; end
    if a.skill == M.HEALING and not (M.cureBursts() and M.isUndead(target)) then return false; end
    local list = M.burstList();
    if list and a.id then
        local b = list[a.id];
        if b == 'blue' then return blueReady(); end
        return b == true or b == 'macc';
    end
    return a.skill == nil or M.NUKE_SKILL[a.skill] == true;
end
local bursts = function (a, target) return M.bursts(a, target); end

---What a skillchain property / element would do on the chain c: { kind = 'sc' | 'mb', name, open, left,
---window, since, step }: open, the window is open now; left, its seconds still to go (until it opens, when
---not yet); window, how long it is open in all; since, seconds since it opened.
function M.withProps(c, props)
    if not c or not props then return nil; end
    local r = M.combine(c.props, props);
    if not r then return nil; end
    local t = M.clock() - c.at;
    local OPEN, CLOSE = M.timing();
    OPEN = c.open or OPEN;
    local dur = c.dur or CLOSE;
    local open = t > OPEN;
    return { kind = 'sc', name = r, open = open, left = open and (dur - t) or (OPEN - t), window = dur - OPEN,
        since = t - OPEN, step = c.step + 1, likely = M.likely() };
end
function M.withElement(c, element)
    if not c or not c.made or not element then return nil; end
    local name = M.ELEMENT_NAMES[element];
    for _, el in ipairs(M.BURST[c.made] or {}) do
        if el == name then
            local t = M.clock() - c.at;
            local _, CLOSE = M.timing();
            local dur = c.dur or CLOSE;
            local sp = profile();
            local mb = sp and sp.rule('mb_window', false);
            if mb then dur = math.min(dur, mb); if t > dur then return nil; end end
            return { kind = 'mb', name = c.made, open = true, left = dur - t, window = dur, since = t, step = c.step,
                element = element };
        end
    end
    return nil;
end

---What an action ({ kind, id, element, targets, sc } as game.resolve gives it) would do on your target now,
---or nil: { kind = 'sc' (a skillchain, name: which) | 'mb' (a magic burst), name, open (the window is
---open now), left (seconds), step }.
function M.forAction(a, target)
    if not a then return nil; end
    target = target or M.target();
    local c = M.on(target);
    if not c then return nil; end
    if a.kind == 'ws' then return M.withProps(c, M.aeonic(a.id, M.wsProps(a.id))); end
    if a.kind == 'pet' then return M.withProps(c, M.petProps(a.id)); end
    if a.kind == 'ma' then
        local sc = M.withProps(c, M.spellProps(a.id));
        if sc then return sc; end
        return bursts(a, target) and M.withElement(c, a.element) or nil;
    end
    if a.kind == 'macro' and a.sc then
        local how, what = tostring(a.sc):match('^(%a+):?(.*)$');
        if how == 'p' then return M.withProps(c, { what }); end
        if how == 'e' then return M.withElement(c, M.ELEMENT_OF[what]); end
        if how == 'lines' then
            local game = require('modules.ui.game');
            for _, x in ipairs(a.id and game.macroNow(a.id).actions or game.macroActions(a.macroText or '')) do
                if x.kind == 'ws' or x.kind == 'ma' or (x.kind == 'pet' and M.petProps(x.id)) then
                    local r = game.resolve(x);
                    return r and M.forAction(r, target) or nil;
                end
            end
        end
    end
    return nil;
end

---The elements (ids) a highlight is drawn in: a burst, its spell's; a skillchain, the one it makes (Light and
---Darkness their own; Fusion and the other level 2 ones both of theirs, in turn).
function M.elements(h)
    if not h then return {}; end
    if h.kind == 'mb' then return { h.element }; end
    if h.name == 'Light' or h.name == 'Light II' then return { M.ELEMENT_OF.Light }; end
    if h.name == 'Darkness' or h.name == 'Darkness II' then return { M.ELEMENT_OF.Dark }; end
    local out = {};
    for _, e in ipairs(M.BURST[h.name] or {}) do out[#out + 1] = M.ELEMENT_OF[e]; end
    return out;
end

---true when this server's weapon skill data may be wrong: skillchains are shown as likely.
function M.likely()
    local sp = profile();
    return sp ~= nil and sp.trust('wsprops') == 'soft' or nil;
end

---A line for an action's tooltip, or nil.
function M.describe(h)
    if not h then return nil; end
    if h.likely then
        local line = M.describe({ kind = h.kind, name = h.name, open = h.open, left = h.left, step = h.step });
        return line and line:gsub('^Skillchain:', 'Skillchain (likely):') or nil;
    end
    if h.kind == 'mb' then
        return ('Magic burst: %s (%s), %.1fs left'):format(h.name, table.concat(M.BURST[h.name] or {}, ', '), math.max(0, h.left));
    end
    if not h.open then return ('Skillchain: %s, step %d, in %.1fs'):format(h.name, h.step, math.max(0, h.left)); end
    return ('Skillchain: %s, step %d, %.1fs left'):format(h.name, h.step, math.max(0, h.left));
end

---What a macro's skillchain setting is called.
function M.ruleName(sc)
    if not sc or sc == '' then return 'Off'; end
    if sc == 'lines' then return 'From its lines'; end
    local how, what = tostring(sc):match('^(%a+):(.*)$');
    if how == 'p' then return 'As ' .. what; end
    if how == 'e' then return 'Bursts: ' .. what; end
    return 'Off';
end

return M;
