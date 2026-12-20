--[[
* XIHQ - other add-ons and plugins that draw what XIHQ replaces, or fight it for the keys (XIUI's party
* list and hotbars, the Minimap plugin, ...). Loaded beside XIHQ, they are asked about: turned off for now,
* kept, or always turned off. What XIHQ turned off stays off: classic mode (Ctrl+Shift+X), unloading or
* reloading XIHQ load nothing again (each load and unload cycle cost XIUI's own ~35 MB leak). The player loads
* one by hand (/addon load name) to have it back; XIHQ then leaves it be.
*
* What is loaded comes from Ashita's own managers (the addons plugin's AddonManager, the plugin manager), asked
* by name only;
* unloading is the Ashita command a player would type. Nothing Windows-only.
*
* A tester's game went black the moment they confirmed "Turn them off" (0.9.0, loaded in game), and two of our
* own sessions hung right after XIHQ unloaded the Minimap plugin (2026-12-07). So:
*   - plugins (Minimap) are never unloaded by XIHQ: they hook Direct3D. The player is told to take them out of
*     the startup script instead;
*   - add-ons are unloaded one at a time, GAP seconds apart, none sooner than START seconds after XIHQ loads,
*     and Ashita's add-on and plugin lists aren't read while any is still to go;
*   - each command is written to Ashita\logs\xihq.log before it runs (the last line says which one hung);
*   - one still waiting when XIHQ unloads is dropped, never run inside XIHQ's own unload.
--]]

local safemode = require('lib.safemode');

local M = {};

---What clashes. kind: 'addon' (/addon load|unload) or 'plugin' (/load|/unload). name: as Ashita knows it,
---any case. why: what it draws or does that XIHQ has too. when (optional): fn(settings), true while it clashes.
---Keep this the one list.
M.LIST = {
    { kind = 'addon',  name = 'xiui',           label = 'XIUI',           why = 'party list, player and target bars, cast bar, hotbars and their keys' },
    { kind = 'addon',  name = 'hxui',           label = 'HXUI',           why = 'party list, player and target bars' },
    { kind = 'addon',  name = 'consolidatedui', label = 'ConsolidatedUI', why = 'party list, player and target bars' },
    { kind = 'addon',  name = 'tparty',         label = 'tparty',         why = 'TP and target HP over the party list' },
    { kind = 'addon',  name = 'distance',       label = 'distance',       why = 'distance to your target' },
    { kind = 'addon',  name = 'thotbar',        label = 'tHotBar',        why = 'hotbars and their keys' },
    { kind = 'addon',  name = 'tcrossbar',      label = 'tCrossBar',      why = 'hotbars and their keys' },
    -- holds the camera's distance (XIHQ's zoom stopped at its 8 yalms on retail, 2026-12-09) and moves the camera too
    { kind = 'addon',  name = 'xicamera',       label = 'XICamera',       why = 'camera distance and zoom' },
    -- XICamera's core under another name (its xicamera_core.lua): the same patched distance limits
    { kind = 'addon',  name = 'vanacam',        label = 'vanacam',        why = 'camera distance and zoom' },
    -- its own chat window: hides every line from the game's log (e.blocked), so XIHQ's chat saw none; only while
    -- XIHQ's chat window is on
    { kind = 'addon',  name = 'fancychat',      label = 'FancyChat',      why = "a second chat window; XIHQ's got no lines",
      when = function (s) local c = s and rawget(s, 'chat'); return c == nil or c.enabled ~= false; end },
    { kind = 'plugin', name = 'minimap',        label = 'Minimap',        why = 'a second minimap' },
    { kind = 'addon',  name = 'minimapmon',     label = 'minimapmon',     why = 'shows and hides the Minimap plugin' },
    -- hides every add-on's drawing once the server says you're in an event (~0.4 s in): XIHQ's dialogue box went
    -- mid-line, for the whole event (a tester's Kaede, 2026-12-09). XIHQ hides its own windows in events.
    { kind = 'addon',  name = 'cleancs',        label = 'cleancs',        why = "hides XIHQ's dialogue box in events" },
    -- its own speech bubble drawn over XIHQ's talk box (retail, 2026-12-09); only while that box is on
    { kind = 'addon',  name = 'balloon',        label = 'Balloon',        why = "a second dialogue box over XIHQ's",
      when = function (s) local u = s and rawget(s, 'ui'); return u == nil or u.talk ~= false; end },
};

M.POLL = 2;     -- seconds between looks at what is loaded
M.GAP = 1.5;    -- seconds between XIHQ's unloads (and from the click to the first)
M.START = 3;    -- seconds after XIHQ loads before it unloads anything
M.QUIET = 10;   -- seconds an unload or load XIHQ asked for is given to happen before what is loaded counts

---How XIHQ sees and changes Ashita (replaced in the tests).
M.api = {};

-- Only ever asked by name (IsLoaded), never walked by index: Get(index) one past the end handed back a pointer
-- to nothing, and its GetName() crashed the game's frame (an access violation no pcall catches; retail,
-- 2026-12-09, 7 plugins loaded).
local function byName(mgr, kind)
    local names, n = {}, 0;
    for _, c in ipairs(M.LIST) do
        if c.kind == kind then
            local ok, yes = pcall(function () return mgr:IsLoaded(c.name) or (c.label ~= c.name and mgr:IsLoaded(c.label)); end);
            if ok and yes == true then n = n + 1; names[n] = c.name; end
        end
    end
    return names;
end

---The names of the loaded add-ons XIHQ looks for (Ashita's AddonManager: a global in the addons plugin's Lua).
function M.api.addons()
    local _, am = pcall(function () return AddonManager; end);   -- (a global, however the add-on's globals are kept)
    if am == nil and AshitaCore then
        local ok, got = pcall(function () return AshitaCore:GetAddonManager(); end);
        if ok then am = got; end
    end
    if am == nil then return nil; end
    return byName(am, 'addon');
end

---The names of the loaded plugins XIHQ looks for.
function M.api.plugins()
    if not AshitaCore then return nil; end
    local ok, pm = pcall(function () return AshitaCore:GetPluginManager(); end);
    if not ok or pm == nil then return nil; end
    return byName(pm, 'plugin');
end

---Runs an Ashita command, as typed (mode 1, as XIHQ's other commands). Mode -1 hands the command to Ashita's
---command threads at once: a /load or /addon load there holds Ashita's event lock and waits for the add-ons'
---Lua, while the game's thread, still in XIHQ's Lua, waited for that event lock. The game froze (a hang dump of
---Ctrl+Shift+X, 2026-12-07).
function M.api.run(cmd)
    AshitaCore:GetChatManager():QueueCommand(1, cmd);
end

M.api.clock = os.clock;

local S, save, say = nil, function () end, function () end;

-- The unloads wait for later frames and go GAP seconds apart (M.flush, from M.tick): never from inside the key
-- press, command or prompt click that asked for them. { cmd, at = the earliest clock to run it }
M.pending = {};
local initAt, lastAt, lastRun;   -- XIHQ's load, the last command's turn, the last command run

local function send(cmd)
    local now = M.api.clock();
    local at = math.max(now + M.GAP, (initAt or now) + M.START, lastAt and (lastAt + M.GAP) or 0);
    lastAt = at;
    M.pending[#M.pending + 1] = { cmd = cmd, at = at };
end

local function runOne(item)
    pcall(safemode.mark, item.cmd);   -- written before it runs: a hang here makes the next load safe, saying so
    lastRun = M.api.clock();
    local ok, err = pcall(M.api.run, item.cmd);
    if not ok then say('Could not run ' .. item.cmd .. ': ' .. tostring(err)); end
end

---Runs the next waiting command once its turn has come (all: every one now; only the tests ask that).
function M.flush(all)
    local now = M.api.clock();
    while M.pending[1] and (all or now >= M.pending[1].at) do
        runOne(table.remove(M.pending, 1));
        if not all then return; end
    end
end

---Whether XIHQ's unloads are still going (one waiting, or the last run less than GAP ago).
function M.busy()
    if #M.pending > 0 then return true; end
    return lastRun ~= nil and M.api.clock() - lastRun < M.GAP;
end

M.asking = nil;   -- the clashing ones the prompt is asking about (a list of LIST entries, with the loaded name)
M.off = {};       -- what XIHQ turned off: { key = entry }, in the order turned off (M.order)
M.order = {};
M.kept = {};      -- key -> true: kept this time ("Keep them")
M.quiet = {};     -- key -> clock: an unload or load XIHQ asked for, not counted until it has had time
local lastLook = nil;

local function key(c) return c.kind .. ':' .. c.name:lower(); end
M.key = key;

---The settings: { classic, ui = { enabled }, others = { ask, always } }.
function M.prefs()
    local o = S and rawget(S, 'others');
    if o == nil and S then S.others = { ask = true, always = false }; o = S.others; end
    return o or { ask = true, always = false };
end

function M.init(s, saveFn, sayFn)
    S, save, say = s, saveFn or save, sayFn or say;
    M.asking, M.off, M.order, M.kept, M.quiet, lastLook = nil, {}, {}, {}, {}, nil;
    M.pending, initAt, lastAt, lastRun = {}, M.api.clock(), nil, nil;
    M.prefs();
end

function M.settingsChanged(s) S = s; M.prefs(); end

---Whether XIHQ is on in the parts these clash with (classic mode off and its windows on).
function M.active()
    if not S then return false; end
    if rawget(S, 'classic') == true then return false; end
    local u = rawget(S, 'ui');
    return u ~= nil and u.enabled ~= false;
end

---The clashing ones loaded now: LIST entries, each a copy with 'name' as Ashita has it loaded.
function M.loaded()
    local found = {};
    local lists = { addon = M.api.addons() or {}, plugin = M.api.plugins() or {} };
    local seen = {};
    for _, c in ipairs(M.LIST) do
        for _, name in ipairs((c.when == nil or c.when(S)) and lists[c.kind] or {}) do
            if type(name) == 'string' and name:lower() == c.name:lower() and not seen[key(c)] then
                seen[key(c)] = true;
                found[#found + 1] = { kind = c.kind, name = name, label = c.label, why = c.why };
            end
        end
    end
    return found;
end

local function command(c, load)
    if c.kind == 'plugin' then return (load and '/load ' or '/unload ') .. c.name; end
    return (load and '/addon load ' or '/addon unload ') .. c.name;
end
M.command = command;

local function labels(list)
    local t = {};
    for i, c in ipairs(list) do t[i] = c.label; end
    return table.concat(t, ', ');
end
M.labels = labels;

---The line for plugins XIHQ leaves loaded.
function M.pluginLine(list)
    local names = {};
    for _, c in ipairs(list) do names[#names + 1] = '/load ' .. c.name:lower(); end
    return ('%s left loaded: XIHQ doesn\'t unload plugins. To turn %s off, take %s out of Ashita\\scripts\\default.txt.')
        :format(labels(list), #list == 1 and 'it' or 'them', table.concat(names, ', '));
end

---Unloads these add-ons, remembering each (one loaded again by hand is the player's, and kept). Plugins are left
---loaded and said so (kept: not asked about again this load). Returns the add-ons and the plugins.
function M.turnOff(list)
    local addons, plugins = {}, {};
    for _, c in ipairs(list) do
        local k = key(c);
        if c.kind == 'plugin' then
            M.kept[k] = true;
            plugins[#plugins + 1] = c;
        else
            if not M.off[k] then M.off[k] = c; M.order[#M.order + 1] = k; end
            M.quiet[k] = M.api.clock();
            send(command(c, false));
            addons[#addons + 1] = c;
        end
    end
    if #plugins > 0 then say(M.pluginLine(plugins)); end
    return addons, plugins;
end

---The prompt's answer. off: turn them off now (else keep them). dontAsk: don't ask again. always: turn them off
---whenever XIHQ loads, without asking (with off only).
function M.answer(off, dontAsk, always)
    local list = M.asking or {};
    M.asking = nil;
    local p = M.prefs();
    if off then
        local addons = M.turnOff(list);
        if always then p.always = true; end
        if #addons > 0 then say('Turning off ' .. labels(addons) .. '.'); end
    else
        for _, c in ipairs(list) do M.kept[key(c)] = true; end
    end
    if dontAsk then
        p.ask = false;
        if not off then say('Not asking about other add-ons again.'); end
    end
    save();
end

---A look at what is loaded (each frame; it looks every M.POLL seconds). Asks about, or with 'always' turns
---off, the clashing ones loaded while XIHQ is on.
function M.tick(force)
    M.flush();
    if M.busy() then return; end   -- (Ashita's lists not read while XIHQ's unloads go on)
    if lastRun then lastRun = nil; pcall(safemode.clear); end   -- they're done: the game came through
    local now = M.api.clock();
    if not force and lastLook and now - lastLook < M.POLL then return; end
    lastLook = now;
    if not M.active() then M.asking = nil; return; end
    local p = M.prefs();
    local new = {};
    for _, c in ipairs(M.loaded()) do
        local k = key(c);
        local q = M.quiet[k];
        if q and now - q < M.QUIET then
            -- XIHQ's own unload or load, not done yet
        elseif M.off[k] and not p.always then
            -- turned off by XIHQ and loaded again by hand: the player wants it
            M.off[k] = nil;
            for i = #M.order, 1, -1 do if M.order[i] == k then table.remove(M.order, i); end end
            M.kept[k] = true;
        elseif not M.kept[k] then
            new[#new + 1] = c;
        end
    end
    if #new == 0 then
        if M.asking then   -- gone since asked (unloaded by hand)
            local still = {};
            local here = {};
            for _, c in ipairs(M.loaded()) do here[key(c)] = true; end
            for _, c in ipairs(M.asking) do if here[key(c)] then still[#still + 1] = c; end end
            M.asking = #still > 0 and still or nil;
        end
        return;
    end
    if p.always then
        local addons = M.turnOff(new);
        if #addons > 0 then say('Turning off ' .. labels(addons) .. '.'); end
        return;
    end
    if p.ask == false then
        for _, c in ipairs(new) do M.kept[key(c)] = true; end
        return;
    end
    -- the prompt: what it asked about already, and anything new
    local list, inList = {}, {};
    for _, c in ipairs(M.asking or {}) do list[#list + 1] = c; inList[key(c)] = true; end
    for _, c in ipairs(new) do if not inList[key(c)] then list[#list + 1] = c; end end
    M.asking = list;
end

---Classic mode on or off: the prompt goes away; what XIHQ turned off stays off (and one the player loaded by
---hand meanwhile stays theirs).
function M.classic()
    M.asking = nil;
end

---XIHQ unloading: an unload still waiting is dropped (never run inside XIHQ's own unload); nothing is loaded again.
function M.unload()
    M.asking = nil;
    for _, item in ipairs(M.pending) do pcall(safemode.log, 'others: dropped at unload: %s', item.cmd); end
    M.pending = {};
end

---/xihq others [ask on|off | always on|off]
function M.slash(args)
    local p = M.prefs();
    local what, val = args[3] and args[3]:lower(), args[4] and args[4]:lower();
    local on = val == 'on' or val == '1' or val == 'true';
    if what == 'ask' and val then
        p.ask = on;
        if on then M.kept = {}; end
        save();
        say('Ask about clashing add-ons: ' .. (on and 'on.' or 'off.'));
    elseif what == 'always' and val then
        p.always = on;
        save();
        say('Always turn off clashing add-ons: ' .. (on and 'on.' or 'off.'));
        if on then M.kept = {}; M.tick(true); end   -- kept before: turned off now too
    else
        local here = M.loaded();
        local off = {};
        for _, k in ipairs(M.order) do if M.off[k] then off[#off + 1] = M.off[k]; end end
        say('Clashing add-ons loaded: ' .. (#here > 0 and labels(here) or 'none') .. '. Turned off by XIHQ: '
            .. (#off > 0 and labels(off) or 'none') .. '. Asking: ' .. (p.ask ~= false and 'on' or 'off')
            .. ', always off: ' .. (p.always and 'on' or 'off') .. '.');
        if #here > 0 and M.active() then M.asking = here; end   -- asked, even after "Don't ask again"
    end
end

return M;
