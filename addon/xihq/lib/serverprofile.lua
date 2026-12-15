--[[
* XIHQ - the server's rules: the timings XIHQ counts with (skillchain windows, resting and regen ticks, the
* level cap, how late a cast lands) and which of its generated tables fit this server.
*
* A profile is a table of rules. XI: Forever Offline's is the default, and the rules XIHQ was built on. The
* others start from LandSandBoat's defaults (settings/default/*.lua, src/map/utils/battleutils.cpp), which most
* private servers run, with what their era or their own wiki says changed. Values not confirmed for a profile
* are listed in its `uncertain`.
*
* Which one: Auto picks by the server the game was started for (lib/xifoworld reads --server; nothing else of
* the command line is read, and nothing is sent anywhere):
*   no --server (the live game, through PlayOnline)   retail
*   this PC (Forever's Ashita), or a co-op visit        forever
*   this PC, another server                             as any other host
*   a host in M.KNOWN or a profile file's `hosts`       that profile
*   any other host                                      lsb
* Or the player picks one (/xihq server <name>, the settings' Server page): kept per server.
*
* Learning: XIHQ measures what it can see (your casts from start to landing, the gaps between resting and regen
* ticks, skillchains made and missed against the window it predicted) and keeps it per server in
* Ashita\config\addons\xihq\servers\learned\<server>.lua. Once there are enough samples, outliers rejected,
* they are used in place of the profile's values, within bounds. Forever's rules are its own server's files,
* so there they are only shown.
*
* Profile files: Ashita\config\addons\xihq\servers\<name>.lua, docs/servers.md has the format.
--]]

local M = {};

M.MIN = 5;            -- samples before a learned value is used
M.MIN_CAST = 3;       -- a spell's casts before its learned length is used
M.SPREAD = 0.25;      -- a sample further than this from the median (a fraction of it) is an outlier
M.KEEP = 40;          -- samples kept of each kind
M.KEEP_CAST = 12;     -- of each spell
M.CASTS = 400;        -- spells kept
M.SAVE_EVERY = 60;    -- seconds between saves while learning

-- Every rule, with LandSandBoat's defaults.
M.RULES = {
    sc_open = 3,          -- seconds after a weapon skill before the next can chain (battleutils: GetStartTime + 3s)
    sc_close = 10,        -- seconds the skillchain effect lasts (the window's end)
    sc_step = 1,          -- seconds less each step of a chain
    sc_level4 = true,     -- Light + Light and Darkness + Darkness make Light II / Darkness II
    mb_window = false,    -- seconds a burst can follow a skillchain (false: while its effect is on)
    rest_tick = 10,       -- seconds between resting ticks (map.lua HEALING_TICK_DELAY)
    rest_first = 2,       -- ticks before the first heal (the first heals nothing)
    regen_tick = 3,       -- seconds between Regen / Refresh / Regain ticks
    regen_min = 2.5,      -- the beat is learned in play within these
    regen_max = 4,
    level_cap = 99,       -- main.lua MAX_LEVEL
    cast_lag = 0.7,       -- seconds a cast lands after its listed time, before yours are learned
    cure_undead = true,   -- Cure on an undead target deals damage and can burst (cure*.lua: isUndead)
};

-- The generated tables (lib/*), each true (fits), 'soft' (shown as likely) or false (not used).
M.DATA = { 'wsprops', 'mobskills', 'spelldur', 'abilityinfo', 'moblevels', 'undead' };

M.PROFILES = {
    forever = {
        label = 'XI: Forever Offline',
        exact = true,         -- its rules are its own server's: learning is shown, not used
        serverFiles = true,   -- HEALING_TICK_DELAY and MAX_LEVEL read from the server beside Ashita
        rules = {},
        data = { wsprops = true, mobskills = true, spelldur = true, abilityinfo = true, moblevels = true, undead = true },
        features = { xifedit = true, squadtrade = true },   -- squadtrade: squad mates take NPC trades
        source = "This server's own files; the tables were made from them.",
    },
    lsb = {
        label = 'LandSandBoat',
        rules = {},
        -- monster levels and the undead list: by server id, and servers change spawns; /check and widescan still
        -- give levels. A server's own undead list can be made for its profile (M.table)
        data = { wsprops = true, mobskills = true, spelldur = true, abilityinfo = true, moblevels = false,
            undead = false },
        features = { xifedit = false },
        uncertain = { 'spelldur', 'abilityinfo' },
        source = 'LandSandBoat defaults.',
    },
    era = {
        label = '75 era',
        base = 'lsb',
        rules = { level_cap = 75 },
        -- later updates changed some weapon skills' properties, ability levels and recasts, spell durations
        data = { wsprops = 'soft', abilityinfo = false, spelldur = false },
        uncertain = { 'sc_open', 'sc_close', 'sc_step', 'sc_level4', 'wsprops', 'mobskills', 'cure_undead' },
        source = 'LandSandBoat defaults, level cap 75.',
    },
    horizon = {
        label = 'HorizonXI',
        base = 'era',
        rules = { sc_open = 1, sc_close = 6 },
        uncertain = { 'sc_step', 'sc_level4', 'mb_window', 'wsprops', 'mobskills' },
        source = 'horizonffxi.wiki (Skillchains): a 5 s window from 1 s after the last weapon skill.',
    },
    retail = {
        label = 'Retail-like',
        base = 'lsb',
        rules = {},
        -- spell durations (XIUI's, helixes 90 s) and monster levels by zone and name (MobDB's), as likely: gear
        -- and job points change durations, updates change spawns; automaton weapon skills as chains has them
        data = { spelldur = 'soft', moblevels = 'soft' },
        tables = { spelldur = 'retail_spelldur', moblevels = 'retail_moblevels' },
        patches = { petsc = 'retail_petsc' },
        uncertain = { 'sc_open', 'sc_close', 'mb_window', 'abilityinfo', 'cure_undead' },
        source = 'LandSandBoat follows retail; bg-wiki: a 3-10 s window, as chains and XIUI count it.',
    },
};
M.ORDER = { 'forever', 'lsb', 'era', 'horizon', 'retail' };

-- Where a profile's `tables` come from, for /xihq server.
M.TABLE_SOURCES = { retail_spelldur = "XIUI's", retail_moblevels = "MobDB's" };

-- Login hosts of public servers, as their own guides give them. Only ones checked are here: add others to a
-- profile file's `hosts` (docs/servers.md).
M.KNOWN = {
    ['server.catseyexi.com'] = { label = 'CatsEyeXI', profile = 'lsb' },   -- bg-wiki: CatsEyeXI Tech Document
};

-- ---------------------------------------------------------------- seams (tests replace them)

M.installPath = function () return AshitaCore:GetInstallPath(); end
M.world = function () return require('lib.xifoworld').identity(); end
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
M.listFiles = function (dir)
    local ok, wfs = pcall(require, 'lib.wfs');
    local l = ok and wfs.list(dir) or nil;
    return l and l.files or {};
end
M.mkdir = function (dir)
    local ok, wfs = pcall(require, 'lib.wfs');
    if ok then wfs.mkdir(dir); end
end
M.clock = function () return os.clock(); end
-- [profile .. '/' .. name] = a table with the profile's patch laid over it (M.table)
local patched = {};
-- A new pick: the tables loaded under the old one are read again as they're next needed.
M.onChange = function ()
    local L = package.loaded;
    local lv, st, tip = L['modules.ui.levels'], L['modules.ui.statuses'], L['modules.ui.windows.actiontip'];
    if type(lv) == 'table' then lv.data, lv.blocks = nil, {}; end
    if type(st) == 'table' then st.durations = nil; end
    patched = {};
    if type(tip) == 'table' then tip.info = nil; end
    local sc = L['modules.ui.skillchain'];
    if type(sc) == 'table' then sc.undead, sc.undeadRuns, sc.pets = nil, {}, nil; end
end

local function dir() return (tostring(M.installPath()):gsub('[\\/]+$', '')) .. '\\config\\addons\\xihq\\servers\\'; end
M.dir = dir;

-- ---------------------------------------------------------------- reading and writing tables

-- A Lua table file's table, run with nothing reachable (no globals): nil when it isn't one.
local function loadTable(text, name)
    if type(text) ~= 'string' then return nil; end
    local fn = loadstring(text, name);
    if not fn then return nil; end
    setfenv(fn, {});
    local ok, t = pcall(fn);
    return ok and type(t) == 'table' and t or nil;
end
M.loadTable = loadTable;

local function num(v)
    if v == math.floor(v) and math.abs(v) < 1e15 then return ('%d'):format(v); end
    return (('%.3f'):format(v):gsub('0+$', ''));
end

local function dump(v, indent)
    local t = type(v);
    if t == 'number' then return num(v); end
    if t == 'boolean' then return tostring(v); end
    if t == 'string' then return ('%q'):format(v); end
    if t ~= 'table' then return 'nil'; end
    indent = indent or '';
    local inner = indent .. '    ';
    local parts, n = {}, #v;
    for i = 1, n do parts[#parts + 1] = dump(v[i], inner); end
    local keys = {};
    for k in pairs(v) do
        if not (type(k) == 'number' and k >= 1 and k <= n and k == math.floor(k)) then keys[#keys + 1] = k; end
    end
    table.sort(keys, function (a, b) return tostring(a) < tostring(b); end);
    for _, k in ipairs(keys) do
        local key = (type(k) == 'string' and k:match('^[%a_][%w_]*$')) and k or ('[' .. dump(k) .. ']');
        parts[#parts + 1] = inner .. key .. ' = ' .. dump(v[k], inner);
    end
    if #keys == 0 then return '{ ' .. table.concat(parts, ', ') .. (#parts > 0 and ' }' or '}'); end
    for i = 1, n do parts[i] = inner .. parts[i]; end
    return '{\n' .. table.concat(parts, ',\n') .. ',\n' .. indent .. '}';
end
M.dump = dump;

-- ---------------------------------------------------------------- profiles

local files;   -- profile files: [name] = table (read once a load)

local function cleanFile(t)
    local out = { label = type(t.label) == 'string' and t.label or nil, rules = {}, data = {}, features = {},
        hosts = {}, uncertain = {}, source = type(t.source) == 'string' and t.source or 'A profile file.' };
    out.base = type(t.base) == 'string' and M.PROFILES[t.base:lower()] and t.base:lower() or nil;
    for k, def in pairs(M.RULES) do
        local v = type(t.rules) == 'table' and t.rules[k];
        if v ~= nil and (type(v) == type(def) or (k == 'mb_window' and type(v) == 'number')) then
            out.rules[k] = v;
        end
    end
    for _, k in ipairs(M.DATA) do
        local v = type(t.data) == 'table' and t.data[k];
        if v == true or v == false or v == 'soft' then out.data[k] = v; end
    end
    if type(t.hosts) == 'table' then
        for _, h in ipairs(t.hosts) do if type(h) == 'string' then out.hosts[#out.hosts + 1] = h:lower(); end end
    end
    if type(t.uncertain) == 'table' then
        for _, u in ipairs(t.uncertain) do if type(u) == 'string' then out.uncertain[#out.uncertain + 1] = u; end end
    end
    return out;
end

---The profile files in Ashita\config\addons\xihq\servers: [name] = profile (read once).
function M.files()
    if files then return files; end
    files = {};
    pcall(function ()
        for _, f in ipairs(M.listFiles(dir())) do
            local name = f:lower():match('^([%w_%-]+)%.lua$');
            if name then
                local t = loadTable(M.readFile(dir() .. f), '@servers\\' .. f);
                if t then files[name] = cleanFile(t); end
            end
        end
    end);
    return files;
end

---Every profile's name, built-in first.
function M.names()
    local out, seen = {}, {};
    for _, n in ipairs(M.ORDER) do out[#out + 1] = n; seen[n] = true; end
    local extra = {};
    for n in pairs(M.files()) do if not seen[n] then extra[#extra + 1] = n; end end
    table.sort(extra);
    for _, n in ipairs(extra) do out[#out + 1] = n; end
    return out;
end

---A profile in full (its base's and the defaults' rules filled in), or nil when there is none so named.
function M.build(name, depth)
    depth = depth or 0;
    local own, file = M.PROFILES[name], M.files()[name];
    if not own and not file then return nil; end
    local baseName = (file and file.base) or (own and own.base) or (name ~= 'lsb' and not own and 'lsb') or nil;
    if baseName == name then baseName = nil; end
    local P = baseName and depth < 4 and M.build(baseName, depth + 1) or
        { rules = {}, data = {}, features = {}, uncertain = {}, tables = {}, patches = {} };
    if not baseName then
        for k, v in pairs(M.RULES) do P.rules[k] = v; end
        for _, k in ipairs(M.DATA) do P.data[k] = true; end
        P.features.xifedit = false;
    end
    local unc = {};
    for _, layer in ipairs({ own or {}, file or {} }) do
        for k, v in pairs(layer.rules or {}) do P.rules[k] = v; end
        for k, v in pairs(layer.data or {}) do P.data[k] = v; end
        for k, v in pairs(layer.features or {}) do P.features[k] = v; end
        for _, u in ipairs(layer.uncertain or {}) do unc[u] = true; end
        if layer == own then   -- built-in profiles only: a file can't name what's loaded
            for k, v in pairs(layer.tables or {}) do P.tables[k] = v; end
            for k, v in pairs(layer.patches or {}) do P.patches[k] = v; end
        end
        if layer.label then P.label = layer.label; end
        if layer.source then P.source = layer.source; end
    end
    if not next(unc) then for _, u in ipairs(P.uncertain or {}) do unc[u] = true; end end
    P.uncertain = {};
    for u in pairs(unc) do P.uncertain[#P.uncertain + 1] = u; end
    table.sort(P.uncertain);
    P.name = name;
    P.label = P.label or name;
    P.exact = own and own.exact or false;
    P.serverFiles = own and own.serverFiles or false;
    if file and (file.rules and next(file.rules)) then P.exact, P.serverFiles = false, false; end
    P.fromFile = file ~= nil;
    return P;
end

-- ---------------------------------------------------------------- the server

local function hash(s)
    local h = 5381;
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296; end
    return ('%06x'):format(h % 16777216);
end

---Which server, and the profile Auto picks: { host, kind ('none' | 'loopback' | 'coop' | 'known' | 'other'; a
---server on this PC that isn't Forever's, lib/xifoworld's 'local', is matched as any other host),
---key (the learned file's name), label, profile }.
function M.identify(w)
    w = w or {};
    local host, kind = w.host, w.kind;
    if kind == 'none' or not host then
        return { kind = 'none', key = 'retail', label = 'the live game (no --server)', profile = 'retail' };
    end
    if kind == 'loopback' then
        return { host = host, kind = kind, key = 'forever', label = 'your own world on this PC', profile = 'forever' };
    end
    if kind == 'coop' then
        return { host = host, kind = kind, key = 'forever', label = 'a co-op visit', profile = 'forever' };
    end
    for name, f in pairs(M.files()) do
        for _, h in ipairs(f.hosts or {}) do
            if h == host then
                return { host = host, kind = 'known', key = name, label = f.label or name, profile = name };
            end
        end
    end
    local k = M.KNOWN[host];
    if k then
        local key = k.label:lower():gsub('[^%w]', '');
        return { host = host, kind = 'known', key = key, label = k.label, profile = k.profile };
    end
    return { host = host, kind = 'other', key = 'other-' .. hash(host),
        label = kind == 'local' and 'another server on this PC' or 'another server', profile = 'lsb' };
end

local ident, store, active, dirty, savedAt;
local ruleCache, cacheFor, cacheStore = {}, nil, nil;   -- rules worked out, for this profile and store
local fromFiles = {};   -- Forever's own settings read (serverSetting)
local ownData = {};     -- profiles' own copies of tables (own)

---This game's server (worked out once a load).
function M.server()
    if not ident then
        local ok, w = pcall(M.world);
        ident = M.identify(ok and w or nil);
    end
    return ident;
end

local function learnedPath() return dir() .. 'learned\\' .. M.server().key .. '.lua'; end

local function blank() return { profile = 'auto', cast = {}, rest = {}, regen = {}, scmade = {}, scmiss = {}, cut = 0 }; end

---What's kept for this server: { profile, cast = { [key] = { seconds... } }, rest, regen, scmade, scmiss, cut }.
function M.store()
    if store then return store; end
    local t = nil;
    pcall(function () t = loadTable(M.readFile(learnedPath()), '@learned'); end);
    store = blank();
    if t then
        if type(t.profile) == 'string' then store.profile = t.profile; end
        for _, k in ipairs({ 'rest', 'regen', 'scmade', 'scmiss' }) do
            if type(t[k]) == 'table' then store[k] = t[k]; end
        end
        if type(t.cast) == 'table' then store.cast = t.cast; end
        store.cut = tonumber(t.cut) or 0;
    end
    return store;
end

---The profile in use: the player's pick for this server, else Auto's.
function M.active()
    if active then return active; end
    local st, id = M.store(), M.server();
    local pick = st.profile;
    if pick == 'auto' or not M.build(pick) then pick = id.profile; end
    active = M.build(pick) or M.build('lsb');
    active.auto = st.profile == 'auto' or not M.build(st.profile);
    return active;
end

---Forgets what was worked out (tests; the settings' pick).
function M.reset()
    ident, store, active, files, dirty, savedAt = nil, nil, nil, nil, false, nil;
    fromFiles, ownData, patched = {}, {}, {};
end

---Picks the profile for this server ('auto' or a name). False when there is none so named.
function M.pick(name)
    name = tostring(name or 'auto'):lower();
    if name ~= 'auto' and not M.build(name) then return false; end
    M.store().profile = name;
    active = nil;
    dirty = true;
    M.save();
    pcall(M.onChange);
    return true;
end

-- ---------------------------------------------------------------- learning

local function sorted(list)
    local s = {};
    for i, v in ipairs(list) do s[i] = v; end
    table.sort(s);
    return s;
end
local function median(s)
    local n = #s;
    if n == 0 then return nil; end
    if n % 2 == 1 then return s[(n + 1) / 2]; end
    return (s[n / 2] + s[n / 2 + 1]) / 2;
end

---Samples with outliers left out: their median, how many were kept, the largest kept, the smallest kept; nil
---when fewer than `min` are left, or the outliers are too many (four in ten) to trust the rest.
function M.robust(list, min)
    min = min or M.MIN;
    if type(list) ~= 'table' or #list < min then return nil; end
    local s = sorted(list);
    local med = median(s);
    local kept = {};
    for _, v in ipairs(s) do if math.abs(v - med) <= M.SPREAD * math.abs(med) then kept[#kept + 1] = v; end end
    if #kept < min or #kept < 0.6 * #s then return nil; end
    return median(kept), #kept, kept[#kept], kept[1];
end

local function push(list, v, keep)
    list[#list + 1] = v;
    while #list > keep do table.remove(list, 1); end
end

local RANGE = { rest = { 5, 40 }, regen = { 1.5, 8 } };

---Something seen in play. kind: 'cast' (key: the spell or item, v: seconds), 'cut' (a cast of yours cut
---short), 'rest' / 'regen' (seconds between ticks), 'scmade' / 'scmiss' (v: { seconds since the step before,
---its step }).
function M.record(kind, key, v)
    local st = M.store();
    if kind == 'cast' then
        if type(key) ~= 'string' or type(v) ~= 'number' or v < 0.2 or v > 60 then return; end
        if not st.cast[key] then
            local n = 0;
            for _ in pairs(st.cast) do n = n + 1; end
            if n >= M.CASTS then return; end
            st.cast[key] = {};
        end
        push(st.cast[key], v, M.KEEP_CAST);
    elseif kind == 'cut' then
        st.cut = (st.cut or 0) + 1;
    elseif RANGE[kind] then
        if type(v) ~= 'number' or v < RANGE[kind][1] or v > RANGE[kind][2] then return; end
        push(st[kind], v, M.KEEP);
    elseif kind == 'scmade' or kind == 'scmiss' then
        if type(v) ~= 'table' or type(v[1]) ~= 'number' or v[1] < 0 or v[1] > 30 then return; end
        -- no weapon skill closes a chain this soon after the step before: the same one seen twice
        if kind == 'scmade' and v[1] < 0.5 then return; end
        push(st[kind], { v[1], tonumber(v[2]) or 1 }, M.KEEP);
    else
        return;
    end
    dirty = true;
    ruleCache = {};
end

---Learned values are used (not on Forever, whose rules are its own server's).
function M.learning() return not M.active().exact; end

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)); end

-- Learned in place of a rule, or nil.
local function learnedRule(name, P)
    local st = M.store();
    if name == 'rest_tick' then
        local v = M.robust(st.rest);
        return v and clamp(v, 5, 30) or nil;
    elseif name == 'regen_tick' or name == 'regen_min' or name == 'regen_max' then
        local v = M.robust(st.regen);
        if not v then return nil; end
        v = clamp(v, 1.5, 8);
        if name == 'regen_tick' then return v; end
        if name == 'regen_min' then return math.min(P.rules.regen_min, v * 0.85); end
        return math.max(P.rules.regen_max, v * 1.15);
    elseif name == 'sc_open' or name == 'sc_close' then
        if #st.scmade < M.MIN then return nil; end
        local at, upto = {}, {};
        local step = P.rules.sc_step or 1;
        for i, m in ipairs(st.scmade) do
            at[i], upto[i] = m[1], m[1] + ((m[2] or 1) - 1) * step;
        end
        table.sort(at);
        table.sort(upto);
        -- open: a chain is never made before it opens; close: made later than the effect lasts shows it lasts
        -- longer (none made late shows nothing). The second earliest and latest: one odd sample doesn't move it
        if name == 'sc_open' then return clamp(math.floor(at[2] * 10) / 10, 0.5, 8); end
        local hi = upto[#upto - 1];
        return hi > P.rules.sc_close and math.min(20, hi) or nil;
    end
    return nil;
end

-- XI: Forever Offline's own settings, beside the Ashita folder (server\settings\<file>.lua): what
-- modules/ui/ticks and the HUD read there themselves. [rule] = { file, setting }.
M.SERVER_FILES = { rest_tick = { 'map', 'HEALING_TICK_DELAY' }, level_cap = { 'main', 'MAX_LEVEL' } };
local function serverSetting(name)
    local where = M.SERVER_FILES[name];
    if not where then return nil; end
    if fromFiles[name] == nil then
        fromFiles[name] = false;
        pcall(function ()
            local root = tostring(M.installPath()):gsub('[\\/]+$', '');
            local up = root:match('^(.*)[\\/][^\\/]+$');
            local text = up and M.readFile(up .. '\\server\\settings\\' .. where[1] .. '.lua');
            local n = text and tonumber(text:match('\n%s*' .. where[2] .. '%s*=%s*(%d+)') or '');
            if n and n > 0 then fromFiles[name] = n; end
        end);
    end
    return fromFiles[name] or nil;
end

---A rule's value: learned when there's enough of it (not on Forever, whose own settings files win), else the
---profile's; fallback when the profile has none.
function M.rule(name, fallback)
    local P = M.active();
    local st = M.store();
    if cacheFor ~= P or cacheStore ~= st then ruleCache, cacheFor, cacheStore = {}, P, st; end
    local c = ruleCache[name];
    if not c then
        local v = P.rules[name];
        if P.serverFiles then v = serverSetting(name) or v; end
        if not P.exact then
            local ok, l = pcall(learnedRule, name, P);
            if ok and l ~= nil then v = l; end
        end
        c = { v };
        ruleCache[name] = c;
    end
    if c[1] == nil then return fallback; end
    return c[1];
end

-- A profile's own copy of a generated table, made for its server (tools/gen_undead.py and the like):
-- Ashita\config\addons\xihq\servers\data\<profile>\<name>.lua. [profile .. '/' .. name] = table or false.

---Where a profile's own copy of a table is looked for.
function M.dataPath(name, profile)
    return dir() .. 'data\\' .. (profile or M.active().name) .. '\\' .. name .. '.lua';
end

local function own(name)
    local P = M.active();
    local k = P.name .. '/' .. name;
    if ownData[k] == nil then
        local t = nil;
        pcall(function () t = loadTable(M.readFile(M.dataPath(name, P.name)), '@data\\' .. name); end);
        ownData[k] = t or false;
    end
    return ownData[k] or nil;
end

local function lay(base, patch)
    local out = {};
    for k, v in pairs(base) do out[k] = v; end
    for k, v in pairs(patch) do
        out[k] = (type(v) == 'table' and type(out[k]) == 'table') and lay(out[k], v) or v;
    end
    return out;
end

---A generated table for this server: the profile's own copy when there is one ('own'), else the one its
---profile ships in its place (lib/<tables[name]>, that name) or XIHQ's (lib/<name>, 'xihq') when it fits
---here (M.trust), with the profile's patch for it laid over; nil when none.
function M.table(name)
    local mine = own(name);
    if mine then return mine, 'own'; end
    if M.trust(name) == false then return nil; end
    local P = M.active();
    local libName = P.tables and P.tables[name] or name;
    local ok, lib = pcall(require, 'lib.' .. libName);
    if not ok or type(lib) ~= 'table' then return nil; end
    local patch = P.patches and P.patches[name];
    if patch then
        local k = P.name .. '/' .. name;
        if not patched[k] then
            local okP, over = pcall(require, 'lib.' .. patch);
            patched[k] = okP and type(over) == 'table' and lay(lib, over) or lib;
        end
        lib = patched[k];
    end
    return lib, libName == name and 'xihq' or libName;
end

---Whether a generated table fits this server: true, 'soft' (shown as likely) or false; true also when the
---profile has its own copy. Weapon skills turn soft when most chains predicted here were not made.
function M.trust(name)
    local P = M.active();
    if own(name) then return true; end
    local v = P.data[name];
    if v == nil then v = true; end
    if name == 'wsprops' and v == true and not P.exact then
        local st = M.store();
        local miss, made = #st.scmiss, #st.scmade;
        if miss >= 6 and miss > made then v = 'soft'; end
    end
    return v;
end

---The live game (no --server): nothing goes out there that the game's own menus wouldn't send at that moment
---and rate (no searches of its own, no server features, whatever profile was picked).
function M.retail()
    local ok, id = pcall(M.server);
    return not ok or type(id) ~= 'table' or id.kind == 'none';
end

---A profile's name as shown: on the live game the retail profile is retail itself, not "Retail-like".
function M.label(P)
    P = P or M.active();
    if P.name == 'retail' and M.retail() then return 'retail'; end
    return P.label;
end

---The server, as shown: "127.0.0.1, your own world on this PC"; the live game: "retail (no --server)".
function M.where(id)
    id = id or M.server();
    if id.kind == 'none' then return 'retail (no --server)'; end
    return (id.host and (id.host .. ', ') or '') .. id.label;
end

---Whether a server feature is there (xifedit: XI Forever's character editor answers "!xifedit"). Never on the
---live game, whatever profile is picked.
function M.feature(name)
    if M.retail() then return false; end
    return M.active().features[name] == true;
end

---A cast's learned length (seconds; the longest kept), when learning is used and there are enough; nil else.
---listed: its listed time, the bounds' guide.
function M.castLength(key, listed)
    if not M.learning() then return nil; end
    local list = M.store().cast[key];
    local med, n, hi = M.robust(list, M.MIN_CAST);
    if not med then return nil; end
    if listed and listed > 0 and (hi < listed * 0.3 or hi > listed * 3 + 2) then return nil; end
    return hi, n;
end

-- ---------------------------------------------------------------- saving

---Writes what's kept for this server.
function M.save()
    if not dirty or not store then return; end
    dirty = false;
    savedAt = M.clock();
    pcall(function ()
        M.mkdir(dir() .. 'learned');
        local ident = M.server();
        local head = ('-- XIHQ: what was learned on %s (/xihq server). /xihq server reset clears it.\n'):format(ident.label);
        M.writeFile(learnedPath(), head .. 'return ' .. dump(store) .. ';\n');
    end);
end

---Each frame: saves now and then while learning.
function M.tick()
    if dirty and (not savedAt or M.clock() - savedAt >= M.SAVE_EVERY) then M.save(); end
end

---Clears what was learned on this server (the pick stays).
function M.forget()
    local pick = M.store().profile;
    store = blank();
    store.profile = pick;
    dirty = true;
    M.save();
end

-- ---------------------------------------------------------------- telling

local function secs(v) return (v == math.floor(v) and '%d' or '%.1f'):format(v) .. 's'; end

---What's learned, in a line.
function M.learnedLine()
    local st = M.store();
    local spells, casts = 0, 0;
    for _, l in pairs(st.cast) do spells = spells + 1; casts = casts + #l; end
    local parts = { ('%d casts of %d spells and items'):format(casts, spells) };
    if (st.cut or 0) > 0 then parts[#parts] = parts[#parts] .. (' (%d cut short)'):format(st.cut); end
    local r = M.robust(st.rest);
    parts[#parts + 1] = ('rest %d%s'):format(#st.rest, r and (' (' .. secs(math.floor(r * 10 + 0.5) / 10) .. ')') or '');
    local g = M.robust(st.regen);
    parts[#parts + 1] = ('regen %d%s'):format(#st.regen, g and (' (' .. secs(math.floor(g * 10 + 0.5) / 10) .. ')') or '');
    local sc = ('skillchains %d made, %d missed'):format(#st.scmade, #st.scmiss);
    if #st.scmade > 0 then
        local lo, hi = math.huge, 0;
        for _, m in ipairs(st.scmade) do lo, hi = math.min(lo, m[1]), math.max(hi, m[1]); end
        sc = sc .. (' (made at %.1f-%.1fs)'):format(lo, hi);
    end
    parts[#parts + 1] = sc;
    return table.concat(parts, '; ') .. '.';
end

---The rules in use, in a line.
function M.rulesLine()
    local r = function (n) return M.rule(n); end
    local open, close, step = r('sc_open'), r('sc_close'), r('sc_step');
    local mb = r('mb_window');
    return ('Skillchain window %s-%s, %s less a step%s. Rest ticks %s, regen %s. Level cap %d.'):format(
        secs(open), secs(close), secs(step), mb and (', bursts ' .. secs(mb)) or '',
        secs(r('rest_tick')), secs(r('regen_tick')), r('level_cap'));
end

---Where the undead list comes from, and whether Cure bursts on undead targets, in a line.
function M.undeadLine()
    local list, from = M.table('undead');
    local where = 'off';
    if list then
        where = from == 'own' and ('servers\\data\\' .. M.active().name .. '\\undead.lua') or "XIHQ's";
    end
    local cure = list ~= nil and M.rule('cure_undead') ~= false;
    return ('Undead list: %s. Cure bursts on undead: %s.'):format(where, cure and 'on' or 'off');
end

---/xihq server [reset | auto | <profile> | list]
function M.slash(args, say)
    local v = (args[3] or ''):lower();
    if v == 'reset' then
        M.forget();
        say('Cleared what was learned on this server.');
        return;
    end
    if v == 'list' then
        say('Profiles: ' .. table.concat(M.names(), ', ') .. '.');
        return;
    end
    if v ~= '' then
        if not M.pick(v) then say('No profile "' .. v .. '". /xihq server list'); return; end
        say(('Rules: %s%s.'):format(M.label(), v == 'auto' and ' (auto)' or ''));
        return;
    end
    local id, P = M.server(), M.active();
    say(('Server: %s. Rules: %s%s.'):format(M.where(id), M.label(P), P.auto and ' (auto)' or ''));
    say(M.rulesLine());
    if #P.uncertain > 0 then say('Not confirmed here: ' .. table.concat(P.uncertain, ', ') .. '.'); end
    local off = {};
    for _, k in ipairs(M.DATA) do
        local t = M.trust(k);
        local src = P.tables and M.TABLE_SOURCES[P.tables[k] or ''];
        if t ~= true then off[#off + 1] = k .. (t == 'soft' and ' (likely' .. (src and ', ' .. src or '') .. ')' or ' (off)'); end
    end
    if #off > 0 then say('Tables: ' .. table.concat(off, ', ') .. '.'); end
    say(M.undeadLine());
    say('Learned: ' .. M.learnedLine() .. (M.learning() and '' or " Shown only: this server's rules are exact."));
    say('/xihq server reset clears it. /xihq server <profile|auto> picks the rules.');
end

return M;
