--[[
* XIHQ - other add-ons and plugins that draw what XIHQ replaces, or fight it for the keys (XIUI's party
* list and hotbars, the Minimap plugin, ...). Loaded beside XIHQ, they are asked about: turned off for now,
* kept, or always turned off. Classic mode (Ctrl+Shift+X) loads again what XIHQ turned off, so the game's
* own UI is whole; XIHQ back on turns them off again; XIHQ unloaded loads them again.
*
* What is loaded comes from Ashita's own managers (the addons plugin's AddonManager, the plugin manager);
* loading and unloading is the Ashita commands a player would type. Nothing Windows-only.
--]]

local M = {};

---What clashes. kind: 'addon' (/addon load|unload) or 'plugin' (/load|/unload). name: as Ashita knows it,
---any case. why: what it draws or does that XIHQ has too. Keep this the one list.
M.LIST = {
    { kind = 'addon',  name = 'xiui',           label = 'XIUI',           why = 'party list, player and target bars, cast bar, hotbars and their keys' },
    { kind = 'addon',  name = 'hxui',           label = 'HXUI',           why = 'party list, player and target bars' },
    { kind = 'addon',  name = 'consolidatedui', label = 'ConsolidatedUI', why = 'party list, player and target bars' },
    { kind = 'addon',  name = 'tparty',         label = 'tparty',         why = 'TP and target HP over the party list' },
    { kind = 'addon',  name = 'distance',       label = 'distance',       why = 'distance to your target' },
    { kind = 'addon',  name = 'thotbar',        label = 'tHotBar',        why = 'hotbars and their keys' },
    { kind = 'addon',  name = 'tcrossbar',      label = 'tCrossBar',      why = 'hotbars and their keys' },
    { kind = 'plugin', name = 'minimap',        label = 'Minimap',        why = 'a second minimap' },
    { kind = 'addon',  name = 'minimapmon',     label = 'minimapmon',     why = 'shows and hides the Minimap plugin' },
};

M.POLL = 2;     -- seconds between looks at what is loaded
M.QUIET = 10;   -- seconds an unload or load XIHQ asked for is given to happen before what is loaded counts

---How XIHQ sees and changes Ashita (replaced in the tests).
M.api = {};

---The names of the loaded add-ons (Ashita's AddonManager: a global in the addons plugin's Lua).
function M.api.addons()
    local _, am = pcall(function () return AddonManager; end);   -- (a global, however the add-on's globals are kept)
    if am == nil and AshitaCore then
        local ok, got = pcall(function () return AshitaCore:GetAddonManager(); end);
        if ok then am = got; end
    end
    if am == nil then return nil; end
    local names, n = {}, 0;
    local okC, count = pcall(function () return am:Count(); end);
    if okC and type(count) == 'number' then
        for k = 0, count do   -- 0- or 1-based: either way every index is looked at
            local ok, name = pcall(function () return am:Get(k); end);
            if ok and type(name) == 'string' and name ~= '' then n = n + 1; names[n] = name; end
        end
    end
    if n == 0 then   -- no list: ask by name
        for _, c in ipairs(M.LIST) do
            if c.kind == 'addon' then
                local ok, yes = pcall(function () return am:IsLoaded(c.name); end);
                if ok and yes then n = n + 1; names[n] = c.name; end
            end
        end
    end
    return names;
end

---The names of the loaded plugins.
function M.api.plugins()
    if not AshitaCore then return nil; end
    local ok, pm = pcall(function () return AshitaCore:GetPluginManager(); end);
    if not ok or pm == nil then return nil; end
    local names, n = {}, 0;
    local okC, count = pcall(function () return pm:Count(); end);
    if okC and type(count) == 'number' then
        for k = 0, count do
            local okG, p = pcall(function () return pm:Get(k); end);
            local okN, name = false, nil;
            if okG and p ~= nil then okN, name = pcall(function () return p:GetName(); end); end
            if okN and type(name) == 'string' and name ~= '' then n = n + 1; names[n] = name; end
        end
    end
    for _, c in ipairs(M.LIST) do
        if c.kind == 'plugin' then
            local okL, yes = pcall(function () return pm:IsLoaded(c.name); end);
            if okL and yes then n = n + 1; names[n] = c.name; end
        end
    end
    return names;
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

-- The loads and unloads wait for the next frame and go one a frame (M.flush, from M.tick): never from inside
-- the key press, command or prompt click that asked for them.
M.pending = {};

local function send(cmd) M.pending[#M.pending + 1] = cmd; end

---Runs the next waiting command (all: every one, as when XIHQ unloads and there is no next frame).
function M.flush(all)
    repeat
        local cmd = table.remove(M.pending, 1);
        if cmd == nil then return; end
        local ok, err = pcall(M.api.run, cmd);
        if not ok then say('Could not run ' .. cmd .. ': ' .. tostring(err)); end
    until not all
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
    M.pending = {};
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
        for _, name in ipairs(lists[c.kind]) do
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

---Unloads these, remembering each so classic mode and unloading XIHQ can load it again.
function M.turnOff(list)
    for _, c in ipairs(list) do
        local k = key(c);
        if not M.off[k] then M.off[k] = c; M.order[#M.order + 1] = k; end
        M.quiet[k] = M.api.clock();
        send(command(c, false));
    end
end

---Loads again what XIHQ turned off (plugins first: an add-on may drive one, as minimapmon does Minimap).
local function loadBack()
    local done = {};
    for pass = 1, 2 do
        for _, k in ipairs(M.order) do
            local c = M.off[k];
            if c and (c.kind == 'plugin') == (pass == 1) then
                M.quiet[k] = M.api.clock();
                send(command(c, true));
                done[#done + 1] = c;
            end
        end
    end
    return done;
end

---The prompt's answer. off: turn them off now (else keep them). dontAsk: don't ask again. always: turn them off
---whenever XIHQ loads, without asking (with off only).
function M.answer(off, dontAsk, always)
    local list = M.asking or {};
    M.asking = nil;
    local p = M.prefs();
    if off then
        M.turnOff(list);
        if always then p.always = true; end
        if #list > 0 then say('Turned off ' .. labels(list) .. '.'); end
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
        M.turnOff(new);
        say('Turned off ' .. labels(new) .. '.');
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

---Classic mode turned on (off = true: load again what XIHQ turned off) or off (turn them off again).
function M.classic(off)
    M.asking = nil;
    if off then
        local done = loadBack();
        if #done > 0 then say('Loaded ' .. labels(done) .. ' again.'); end
        return;
    end
    local list = {};
    local here = {};
    for _, c in ipairs(M.loaded()) do here[key(c)] = c; end
    for _, k in ipairs(M.order) do
        local c = M.off[k];
        if c then list[#list + 1] = here[k] or c; end
    end
    if #list > 0 then
        M.turnOff(list);
        say('Turned off ' .. labels(list) .. ' again.');
    end
end

---XIHQ unloading: what it turned off is loaded again (unless classic mode already did).
function M.unload()
    M.asking = nil;
    if S and rawget(S, 'classic') == true then M.flush(true); return; end
    loadBack();
    M.flush(true);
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
