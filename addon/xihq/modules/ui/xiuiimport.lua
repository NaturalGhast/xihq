--[[
* XIHQ - XIUI's hotbars brought over to XIHQ's (modules/ui/hotbars), read from XIUI's own saved settings and
* never written to:
*
*   config\addons\xiui\<Name>_<server id>\settings.lua   the character's: currentProfile (older XIUI kept its
*                                                        userSettings here itself)
*   config\addons\xiui\profiles\<profile>.lua            userSettings: hotbarBar1..10, hotbarCrossbar,
*                                                        macroDB, hotbar.paletteOrder / activePalettePerJob
*
* A bar's slots are hotbarBarN.slotActions[key][slot]. key: 'job:sub' (FFXI job ids; sub 0 is the main job's,
* for any support job without its own), 'job:sub:palette:Name' (a named palette: XIUI's alternative set of
* every bar for the job), 'global' (a bar that isn't per job) or a pet's name (a pet-aware bar). A slot is
* { actionType = 'ma' | 'ja' | 'ws' | 'pet' | 'item' | 'equip' | 'macro', action = name, target, macroText,
* itemId, ... }, { cleared = true }, or { macroRef = id, macroPaletteKey = key }: a macro in macroDB[key] (a
* list of { id, actionType, action, ... }).
*
* Into XIHQ: bar N to hotbar set N, by job pair (WAR_NIN; 'job:0' to WAR_none, and to each of your XIHQ
* pairs for that job without data of their own). Of a job's palettes, the one XIUI has up (else its first,
* else 'Default') comes over. Spells, abilities, weapon skills, pet commands and items by name (from the
* game's own data, not the jobs you have now); /equip slots as items (XIHQ equips gear); macros as XIHQ
* macros in a folder 'XIUI'; an action aimed at an unusual target (<stpc>, <p1>, a name) as a one-line macro.
* Every macro of XIUI's own lines in macroDB (on a bar or only in its palettes) comes over too, lines as they
* are (add-on and server commands included).
* The crossbar (hotbarCrossbar.slotActions[key][mode][slot], key as a bar's; mode L2, R2, L2R2, R2L2, L2x2, R2x2 or
* Shared, slot 1..8: the D-pad's up, right, down, left, then the face buttons' top, right, bottom, left) to XIHQ's
* cross hotbar (modules/pad/xbar) of the same pair (a pair without one: its job's 'job:0' one, as XIUI): its own slots to set 1, then its palettes (Default first, then
* by name) to sets 2..8; Shared to both L2 > R2 and R2 > L2.
* Left out, and listed: pet palettes, other palettes, crossbar palettes past 8 sets, names the game doesn't know.
*
* A slot's own icon (customIconType / customIconId / customIconPath, on the slot or its macro; the macro's
* first, as XIUI draws it) comes over as the action's or the macro's XIHQ icon (modules/ui/icons): a spell's
* or ability's picture and a custom picture are copied from XIUI's folder into XIHQ's icons folder
* (icons\XIUI\...), an item's is the game's own ('item:<id>'). An action or macro with an icon of its own in
* XIHQ keeps it; items show their own picture (listed); a file that's gone is listed.
*
* Each pair: 'new' (nothing there), 'merge' (fills empty slots only), 'replace' or 'skip'. Nothing is written
* until apply().
--]]

local M = {};

M.FOLDER = 'XIUI';
M.BARS, M.SLOTS = 10, 12;
M.CROSS_SETS = 8;
-- an XIUI crossbar mode's eight in XIHQ's 48 (modules/pad/xbar: L 0, R 8, LR 16, RL 24, LL 32, RR 40)
M.CROSS_MODES = { L2 = { 0 }, R2 = { 8 }, L2R2 = { 16 }, R2L2 = { 24 }, L2x2 = { 32 }, R2x2 = { 40 }, Shared = { 16, 24 } };
M.CROSS_ORDER = { 'L2', 'R2', 'L2R2', 'R2L2', 'Shared', 'L2x2', 'R2x2' };
M.PLAIN_TARGETS = { [''] = true, t = true, me = true };   -- targets XIHQ picks itself

-- Seams (tests replace them).
M.root = function () return AshitaCore:GetInstallPath(); end
M.readFile = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local text = f:read('*a');
    f:close();
    return text;
end
M.character = function ()
    local party = AshitaCore:GetMemoryManager():GetParty();
    local name = party and party:GetMemberName(0) or '';
    local id = party and party:GetMemberServerId(0) or 0;
    if name == '' or not id or id == 0 then return nil; end
    return name, id;
end

local function game() return require('modules.ui.game'); end
local function icons() return require('modules.ui.icons'); end
local function hotbars() return require('modules.ui.hotbars'); end

-- ------------------------------------------------------------------ reading XIUI's files

---A settings file's table, read as data: run with nothing but T{} (no require, io or os), a bound on its
---steps. nil, why: missing or unreadable.
function M.loadData(path)
    local text = M.readFile(path);
    if not text then return nil, 'missing'; end
    text = text:gsub('^\239\187\191', '');   -- a UTF-8 mark
    local fn, err = loadstring(text, '=' .. path);
    if not fn then return nil, 'unreadable (' .. tostring(err) .. ')'; end
    local env = {
        T = function (t) return t; end,
        require = function () return nil; end,
        pairs = pairs, ipairs = ipairs, tonumber = tonumber, tostring = tostring, type = type,
        string = { format = string.format }, table = { insert = table.insert }, math = { floor = math.floor },
    };
    setfenv(fn, env);
    -- the bound on its steps is a hook, which compiled code never calls: run it uncompiled
    if rawget(_G, 'jit') and jit.off then pcall(jit.off, fn, true); end
    local steps = 0;
    local hooked = pcall(debug.sethook, function ()
        steps = steps + 1;
        if steps > 2000 then error('too long', 2); end
    end, '', 10000);
    local ok, res = pcall(fn);
    if hooked then debug.sethook(); end
    if not ok then return nil, 'unreadable (' .. tostring(res) .. ')'; end
    if type(res) ~= 'table' then return nil, 'unreadable (not a table)'; end
    return res;
end

local function at(t, ...)
    for _, k in ipairs({ ... }) do
        if type(t) ~= 'table' then return nil; end
        t = t[k];
    end
    return t;
end

local function xiuiDir() return M.root() .. 'config\\addons\\xiui\\'; end

---A character's XIUI settings (its userSettings), where they came from, or nil and why.
function M.find(name, id)
    if not name then name, id = M.character(); end
    if not name then return nil, 'Not logged in.'; end
    local dir = xiuiDir();
    local char, why = M.loadData(('%s%s_%s\\settings.lua'):format(dir, name, tostring(id)));
    if not char then
        if why == 'missing' then return nil, 'No XIUI settings for ' .. name .. '.'; end
        return nil, 'XIUI settings for ' .. name .. ': ' .. why .. '.';
    end
    if type(char.userSettings) == 'table' then return char.userSettings, name; end   -- before profiles
    local profile = type(char.currentProfile) == 'string' and char.currentProfile or 'Default';
    if profile:find('[\\/]') or profile:find('%.%.') then return nil, 'XIUI profile name not usable.'; end
    local p, pwhy = M.loadData(('%sprofiles\\%s.lua'):format(dir, profile));
    if not p then
        return nil, ('XIUI profile %s: %s.'):format(profile, pwhy == 'missing' and 'missing' or pwhy);
    end
    local us = type(p.userSettings) == 'table' and p.userSettings or p;
    return us, ('%s (profile %s)'):format(name, profile);
end

-- ------------------------------------------------------------------ XIUI's slots

-- A table's entry by number or by its text (XIUI's files may have either).
local function slotOf(t, n)
    if type(t) ~= 'table' then return nil; end
    local v = t[n];
    if v == nil then v = t[tostring(n)]; end
    return v;
end

---The macro a slot points at, from macroDB, or nil.
function M.macroOf(us, slot, jobId)
    local db = type(us) == 'table' and us.macroDB;
    if type(db) ~= 'table' then return nil; end
    local ref = slot.macroRef;
    local function look(list)
        if type(list) ~= 'table' then return nil; end
        for _, m in pairs(list) do
            if type(m) == 'table' and m.id == ref then return m; end
        end
        return nil;
    end
    local keys = { slot.macroPaletteKey, jobId, tostring(jobId or ''), 'global', 'other' };
    if type(slot.macroPaletteKey) == 'string' then keys[#keys + 1] = tonumber(slot.macroPaletteKey:match('^(%d+)')); end
    for _, k in ipairs(keys) do
        if k ~= nil then local m = look(db[k]); if m then return m; end end
    end
    for _, list in pairs(db) do local m = look(list); if m then return m; end end
    return nil;
end

---What a slot holds ({ actionType, action, target, macroText, itemId, displayName }), or nil (empty).
---why when it can't be read.
function M.bindOf(us, slot, jobId)
    if type(slot) ~= 'table' or slot.cleared then return nil; end
    if slot.macroRef ~= nil then
        local m = M.macroOf(us, slot, jobId);
        if m then return m; end
        if slot.actionType then return slot; end   -- old files kept the macro on the slot too
        return nil, 'a macro XIUI no longer has';
    end
    if slot.actionType then return slot; end
    return nil;
end

-- ------------------------------------------------------------------ icons

---A slot's own icon in XIUI, from the first of the binds given that has one: { type = 'spell' | 'ability' |
---'item' | 'custom' | other, id, path }, or nil.
function M.iconSpec(...)
    for i = 1, select('#', ...) do
        local b = select(i, ...);
        local t = type(b) == 'table' and b.customIconType or nil;
        if t == 'spell' or t == 'ability' or t == 'item' then
            if b.customIconId ~= nil then return { type = t, id = b.customIconId }; end
        elseif t == 'custom' then
            if type(b.customIconPath) == 'string' and b.customIconPath ~= '' then return { type = t, path = b.customIconPath }; end
        elseif t ~= nil then
            return { type = tostring(t) };
        end
    end
    return nil;
end

M.xiuiAddon = function () return M.root() .. 'addons\\xiui\\'; end

---Where an icon comes from: the XIHQ icon (a path under its icons folder, or 'item:<id>') and the XIUI file to
---copy there (nil for an item's), or nil, nil, why.
function M.iconSource(spec)
    local dir = M.xiuiAddon();
    if spec.type == 'item' then
        local id = tonumber(spec.id);
        if id and id > 0 and id < 65535 then return 'item:' .. math.floor(id), nil; end
        return nil, nil, 'an odd item';
    elseif spec.type == 'spell' or spec.type == 'ability' then
        local key = tonumber(spec.id) and ('%05d'):format(tonumber(spec.id)) or tostring(spec.id);
        if not key:match('^[%w_%-]+$') then return nil, nil, 'an odd ' .. spec.type; end
        local sub = spec.type == 'spell' and 'spells' or 'abilities';
        return ('XIUI/%s/%s.png'):format(sub, key), ('%sassets\\hotbar\\%s\\%s.png'):format(dir, sub, key);
    elseif spec.type == 'custom' then
        local p = spec.path:gsub('/', '\\');
        for part in p:gmatch('[^\\]+') do
            if part == '..' or part == '.' or part:find(':') then return nil, nil, 'a picture outside XIUI'; end
        end
        if p:find('^\\') then return nil, nil, 'a picture outside XIUI'; end
        if not icons().isPicture(p) then return nil, nil, 'not a picture'; end
        local rest = p:match('^[Ss][Uu][Bb][Mm][Oo][Dd][Uu][Ll][Ee][Ss]\\[Xx][Ii][Uu][Ii]%-[Ii][Cc][Oo][Nn][Ss]\\(.+)$');
        if rest then
            return 'XIUI/xiui-icons/' .. rest:gsub('\\', '/'), dir .. 'submodules\\xiui-icons\\XIUI\\assets\\hotbar\\' .. rest;
        end
        return 'XIUI/custom/' .. p:gsub('\\', '/'), dir .. 'assets\\hotbar\\custom\\' .. p;
    end
    return nil, nil, 'a kind XIHQ has no icon for';
end

---Copies a XIUI picture into XIHQ's icons folder (never over a file there: one already brought over is used
---again). True, or why not.
M.copyIcon = function (src, rel)
    local ic = icons();
    local fs = ic.fs;
    if not fs then return 'no file access'; end
    local dest = ic.full(rel);
    if fs.kind(dest) == 'file' then return true; end
    if fs.fromAnsi then src = fs.fromAnsi(src); end
    if fs.kind(src) ~= 'file' then return 'file missing'; end
    ic.ensure(rel:match('^(.*)/[^/]+$') or '');
    if fs.copy(src, dest) then ic.tex[rel] = nil; return true; end
    return "couldn't copy";
end

-- ------------------------------------------------------------------ the game's names

---The game's spells, abilities and weapon skills by name (lower case), made once per import.
M.names = function ()
    local res = AshitaCore:GetResourceManager();
    local text = game().text;
    local out = { ma = {}, ja = {}, ws = {} };
    for id = 1, 1023 do
        local s = res:GetSpellById(id);
        local n = s and text(s.Name) or '';
        if n ~= '' and not out.ma[n:lower()] then out.ma[n:lower()] = id; end
    end
    for idx = 1, 0x600 do
        local a = res:GetAbilityById(idx);
        local n = a and text(a.Name) or '';
        if n ~= '' then
            local k = n:lower();
            if idx < 0x200 then
                if a.Type == 3 and not out.ws[k] then out.ws[k] = idx; end
            elseif not out.ja[k] then
                out.ja[k] = { id = a.Id, pet = ({ [2] = true, [6] = true, [10] = true, [18] = true })[a.Type or 0] == true };
            end
        end
    end
    return out;
end

M.itemByName = function (name)
    local ok, r = pcall(function ()
        local enc = require('lib.encoding');
        return AshitaCore:GetResourceManager():GetItemByName(enc.utf8_to_sjis(name), 0);
    end);
    return ok and r and r.Id or nil;
end

M.itemName = function (id)
    local ok, r = pcall(function () return AshitaCore:GetResourceManager():GetItemById(id); end);
    return ok and r and game().text(r.Name) or nil;
end

local function plainTarget(t)
    t = tostring(t or ''):lower():gsub('^<', ''):gsub('>$', '');
    return M.PLAIN_TARGETS[t] == true, t;
end

local VERB = { ma = '/ma', ja = '/ja', ws = '/ws', pet = '/pet', item = '/item' };

---An XIHQ slot for an XIUI one: { kind, id, name } or { kind = 'macro', text, name } (made into a macro on
---apply), or nil and why.
function M.convert(b, names)
    local kind, name = b.actionType, tostring(b.action or '');
    if kind == 'macro' then
        local text = b.macroText or b.action;
        if type(text) ~= 'string' or not text:find('%S') then return nil, 'a macro with no lines'; end
        local label = (type(b.displayName) == 'string' and b.displayName ~= '') and b.displayName or nil;
        return { kind = 'macro', text = text, name = label or (text:match('"([^"]+)"') or 'XIUI macro') };
    end
    if not VERB[kind] and kind ~= 'equip' then return nil, ('%s: not a kind XIHQ has'):format(tostring(kind)); end
    local slot;
    if kind == 'ma' then
        local id = names.ma[name:lower()];
        if id then slot = { kind = 'ma', id = id, name = name }; end
    elseif kind == 'ws' then
        local id = names.ws[name:lower()];
        if id then slot = { kind = 'ws', id = id, name = name }; end
    elseif kind == 'ja' or kind == 'pet' then
        local a = names.ja[name:lower()];
        if a then slot = { kind = (kind == 'pet' or a.pet) and 'pet' or 'ja', id = a.id, name = name }; end
    else   -- item, equip
        local id = tonumber(b.itemId) or M.itemByName(name);
        if id and id > 0 then slot = { kind = 'item', id = id, name = M.itemName(id) or name }; end
    end
    if not slot then return nil, ('%s: not found'):format(name ~= '' and name or '?'); end
    local plain, t = plainTarget(b.target);
    if not plain and kind ~= 'equip' then
        local verb = VERB[kind];
        return { kind = 'macro', name = name, text = ('%s "%s" <%s>'):format(verb, name, t) };
    end
    return slot;
end

-- ------------------------------------------------------------------ what there is to bring over

local function jobName(j) return game().JOBS[j]; end

---The palette of a job pair XIUI would show: its active one, else the first in its order, else 'Default',
---else the first by name.
local function primaryPalette(us, job, sub, names)
    if not next(names) then return nil; end
    local h = type(us.hotbar) == 'table' and us.hotbar or {};
    for _, key in ipairs({ ('%d:%d'):format(job, sub), ('%d:0'):format(job) }) do
        local active = at(h, 'activePalettePerJob', key);
        if type(active) == 'string' and names[active] then return active; end
        for _, n in ipairs(type(at(h, 'paletteOrder', key)) == 'table' and h.paletteOrder[key] or {}) do
            if names[n] then return n; end
        end
    end
    if names.Default then return 'Default'; end
    local list = {};
    for n in pairs(names) do list[#list + 1] = n; end
    table.sort(list);
    return list[1];
end

---Everything XIUI has, as XIHQ would take it: { pairs = { ['WAR_NIN'] = { job, sub, slots = { b1s1 = slot,
---... }, count } }, order = { 'WAR_NIN', ... }, skipped = { text, ... }, found = slots seen }. names: the
---game's (M.names()).
function M.read(us, names)
    local out = { pairs = {}, order = {}, skipped = {}, found = 0 };
    local function skip(text) out.skipped[#out.skipped + 1] = text; end
    -- per pair: its keys' data by bar: [job:sub] = { base = { [bar] = slots }, palettes = { [name] = { [bar] = slots } } }
    local byPair, global, pets = {}, {}, {};
    for bar = 1, M.BARS do
        local actions = at(us, 'hotbarBar' .. bar, 'slotActions');
        if type(actions) == 'table' then
            for key, slots in pairs(actions) do
                if type(slots) == 'table' then
                    key = tostring(key);
                    local job, sub, rest = key:match('^(%d+):(%d+)(.*)$');
                    job, sub = tonumber(job), tonumber(sub);
                    if key == 'global' then
                        global[bar] = slots;
                    elseif job and jobName(job) and (sub == 0 or jobName(sub)) then
                        local p = byPair[job .. ':' .. sub] or { job = job, sub = sub, base = {}, palettes = {} };
                        byPair[job .. ':' .. sub] = p;
                        local pal = rest:match('^:palette:(.+)$');
                        if pal then
                            p.palettes[pal] = p.palettes[pal] or {};
                            p.palettes[pal][bar] = slots;
                        elseif rest == '' then
                            p.base[bar] = slots;
                        end
                    elseif not job then
                        pets[key] = true;
                    end
                end
            end
        end
    end
    local function count(slots)
        local n = 0;
        for s = 1, M.SLOTS do if M.bindOf(us, slotOf(slots, s)) then n = n + 1; end end
        return n;
    end
    -- the crossbar: by pair as the bars ([job:sub].cross = { base = modes, palettes = { [name] = modes } })
    local crossGlobal;
    local cross = at(us, 'hotbarCrossbar', 'slotActions');
    if type(cross) == 'table' then
        for key, modes in pairs(cross) do
            if type(modes) == 'table' then
                key = tostring(key);
                local job, sub, rest = key:match('^(%d+):(%d+)(.*)$');
                job, sub = tonumber(job), tonumber(sub);
                if key == 'global' then
                    crossGlobal = modes;
                elseif job and jobName(job) and (sub == 0 or jobName(sub)) then
                    local p = byPair[job .. ':' .. sub] or { job = job, sub = sub, base = {}, palettes = {} };
                    byPair[job .. ':' .. sub] = p;
                    p.cross = p.cross or { palettes = {} };
                    local pal = rest:match('^:palette:(.+)$');
                    if pal then p.cross.palettes[pal] = modes; elseif rest == '' then p.cross.base = modes; end
                elseif not job then
                    local n = M.crossCount(us, modes);
                    if n > 0 then skip(('Crossbar pet palette %s (%d slots).'):format(key, n)); end
                end
            end
        end
    end
    local petList = {};
    for k in pairs(pets) do petList[#petList + 1] = k; end
    table.sort(petList);
    for _, k in ipairs(petList) do skip(('Pet palette %s.'):format(k)); end
    -- each pair: its palette (or its own slots), then global bars where it has none
    local keys = {};
    for k in pairs(byPair) do keys[#keys + 1] = k; end
    table.sort(keys, function (a, b)
        local pa, pb = byPair[a], byPair[b];
        if pa.job ~= pb.job then return pa.job < pb.job; end
        return pa.sub < pb.sub;
    end);
    if #keys == 0 and (next(global) or crossGlobal) then   -- global bars only: for the job you are now
        local ok, main, sub = pcall(function () return hotbars().jobs(); end);
        if ok and main then keys = { main .. ':' .. (sub or 0) }; byPair[keys[1]] = { job = main, sub = sub or 0, base = {}, palettes = {} }; end
    end
    for _, k in ipairs(keys) do
        local p = byPair[k];
        local pname = ('%s_%s'):format(jobName(p.job), p.sub > 0 and jobName(p.sub) or 'none');
        local label = jobName(p.job) .. '/' .. (p.sub > 0 and jobName(p.sub) or '-');
        local pal = primaryPalette(us, p.job, p.sub, p.palettes);
        local bars = pal and p.palettes[pal] or p.base;
        for other, obars in pairs(p.palettes) do
            if other ~= pal then
                local n = 0;
                for _, slots in pairs(obars) do n = n + count(slots); end
                if n > 0 then skip(('%s: palette %s (%d slots).'):format(label, other, n)); end
            end
        end
        local entry = { job = p.job, sub = p.sub, name = pname, label = label, palette = pal, slots = {}, count = 0 };
        for bar = 1, M.BARS do
            local slots = bars[bar] or global[bar];
            for s = 1, M.SLOTS do
                local b, why = M.bindOf(us, slotOf(slots, s), p.job);
                if b or why then out.found = out.found + 1; end
                local slot;
                if b then slot, why = M.convert(b, names); end
                if slot then
                    slot.icon = M.iconSpec(b, slotOf(slots, s));
                    entry.slots[('b%ds%d'):format(bar, s)] = slot;
                    entry.count = entry.count + 1;
                elseif why then
                    skip(('%s bar %d slot %d: %s.'):format(label, bar, s, why));
                end
            end
        end
        -- the crossbar: its own slots, then its palettes, as sets 1..8 (a pair without one: the global crossbar)
        local crossSets = {};
        local c = p.cross;
        if not c and p.sub > 0 and byPair[p.job .. ':0'] then c = byPair[p.job .. ':0'].cross; end   -- as XIUI: the job's
        if c and c.base and M.crossCount(us, c.base) > 0 then crossSets[#crossSets + 1] = { c.base, label }; end
        local palNames = {};
        for n in pairs(c and c.palettes or {}) do palNames[#palNames + 1] = n; end
        table.sort(palNames, function (a, b) if a == 'Default' then return b ~= 'Default'; end if b == 'Default' then return false; end return a < b; end);
        for _, n in ipairs(palNames) do
            if M.crossCount(us, c.palettes[n]) > 0 then crossSets[#crossSets + 1] = { c.palettes[n], label .. ' palette ' .. n }; end
        end
        if #crossSets == 0 and crossGlobal then crossSets[1] = { crossGlobal, label }; end
        for set, cs in ipairs(crossSets) do
            if set > M.CROSS_SETS then
                skip(('%s crossbar: %s (sets 1..%d are full).'):format(label, cs[2], M.CROSS_SETS));
            else
                for _, mode in ipairs(M.CROSS_ORDER) do
                    local slots = cs[1][mode];
                    for s8 = 1, 8 do
                        local b, why = M.bindOf(us, slotOf(slots, s8), p.job);
                        if b or why then out.found = out.found + 1; end
                        local slot;
                        if b then slot, why = M.convert(b, names); end
                        if slot then
                            slot.icon = M.iconSpec(b, slotOf(slots, s8));
                            for _, base in ipairs(M.CROSS_MODES[mode]) do
                                entry.slots[('x%ds%d'):format(set, base + s8)] = slot;
                            end
                            entry.count = entry.count + 1;
                            entry.cross = (entry.cross or 0) + 1;
                        elseif why then
                            skip(('%s crossbar set %d %s slot %d: %s.'):format(label, set, mode, s8, why));
                        end
                    end
                end
            end
        end
        if entry.count > 0 then
            out.pairs[pname] = entry;
            out.order[#out.order + 1] = pname;
        end
    end
    out.macros = M.paletteMacros(us, names, skip);
    return out;
end

---How many slots a crossbar's modes ({ [mode] = { [slot] = ... } }) have filled.
function M.crossCount(us, modes)
    local n = 0;
    for _, slots in pairs(type(modes) == 'table' and modes or {}) do
        if type(slots) == 'table' then
            for s8 = 1, 8 do if M.bindOf(us, slotOf(slots, s8)) then n = n + 1; end end
        end
    end
    return n;
end

local function byKey(a, b)
    local na, nb = tonumber(a), tonumber(b);
    if na and nb then return na < nb; end
    if na or nb then return na ~= nil; end
    return tostring(a) < tostring(b);
end

---Every macro of its own lines in XIUI's palettes (macroDB), on a bar or not: { { kind = 'macro', name, text,
---icon }, ... }, each name and lines once. skip(text): for one that can't come over.
function M.paletteMacros(us, names, skip)
    local out, seen = {}, {};
    local db = type(us) == 'table' and type(us.macroDB) == 'table' and us.macroDB or {};
    local keys = {};
    for k, list in pairs(db) do if type(list) == 'table' then keys[#keys + 1] = k; end end
    table.sort(keys, byKey);
    for _, k in ipairs(keys) do
        local list, idx = db[k], {};
        for i in pairs(list) do idx[#idx + 1] = i; end
        table.sort(idx, byKey);
        for _, i in ipairs(idx) do
            local m = list[i];
            if type(m) == 'table' and m.actionType == 'macro' then
                local slot, why = M.convert(m, names);
                if slot then
                    local key = slot.name .. '|' .. slot.text;
                    if not seen[key] then
                        seen[key] = true;
                        slot.icon = M.iconSpec(m);
                        out[#out + 1] = slot;
                    end
                elseif skip then
                    skip(('Macro %s: %s.'):format(tostring(m.displayName or m.id or '?'), why));
                end
            end
        end
    end
    return out;
end

-- ------------------------------------------------------------------ into XIHQ

local function sets(S)
    if type(rawget(S, 'hotbar_sets')) ~= 'table' then S.hotbar_sets = {}; end
    return S.hotbar_sets;
end

local function filled(t)
    if type(t) ~= 'table' then return 0; end
    local n = 0;
    for k, v in pairs(t) do
        if type(k) == 'string' and (k:match('^b%d+s%d+$') or k:match('^x%d+s%d+$')) and type(v) == 'table' then n = n + 1; end
    end
    return n;
end

---Where each pair would go: the XIHQ sets it fills ({ name, ... }: a 'job:0' pair also fills your other
---pairs for that job that XIUI has nothing of its own for) and what's there now. Returns the plan:
---{ { name, label, count, targets = { name, ... }, have = slots there now, mode = 'new' | 'merge' } ... }.
function M.plan(data, S)
    local all = type(rawget(S, 'hotbar_sets')) == 'table' and S.hotbar_sets or {};
    local out = {};
    for _, name in ipairs(data.order) do
        local e = data.pairs[name];
        local targets = { name };
        if e.sub == 0 then
            local prefix = name:gsub('_none$', '_');
            for other in pairs(all) do
                if type(other) == 'string' and other ~= name and other:sub(1, #prefix) == prefix and not data.pairs[other] then
                    targets[#targets + 1] = other;
                end
            end
            table.sort(targets, function (a, b) if a == name then return true; end if b == name then return false; end return a < b; end);
        end
        local have = 0;
        for _, t in ipairs(targets) do have = have + filled(rawget(all, t)); end
        out[#out + 1] = { name = name, label = e.label, count = e.count, targets = targets, have = have,
            mode = have > 0 and 'merge' or 'new' };
    end
    return out;
end

-- A macro for an XIUI one: the same name and lines in the XIUI folder are used again (a second import).
-- Returns its id and whether it was made now.
local function macroFor(slot, made)
    local g = game();
    local k = slot.name .. '|' .. slot.text;
    if made[k] then return made[k], false; end
    for _, m in ipairs(g.macroList()) do
        if m.folder == M.FOLDER and m.name == slot.name and m.text == slot.text then made[k] = m.id; return m.id, false; end
    end
    g.addFolder(M.FOLDER);
    local id = g.newMacro(M.FOLDER);
    local m = g.macro(id);
    m.name, m.text = slot.name, slot.text;
    made[k] = id;
    return id, true;
end

-- An imported slot's XIUI icon onto its XIHQ action or macro (a). ctx: this import's { copied, set, left }.
local function carryIcon(slot, a, res, ctx)
    local spec = slot.icon;
    if not spec then return; end
    local ic = icons();
    local function miss(why)
        local line = ('%s: icon (%s).'):format(slot.name, why);
        if not ctx.left[line] then ctx.left[line] = true; res.iconsLeft[#res.iconsLeft + 1] = line; end
    end
    if not ic.canSet(a) then
        if a.kind == 'item' and spec.type == 'item' and tonumber(spec.id) == a.id then return; end   -- its own
        return miss('items show their own');
    end
    local value, src, why = M.iconSource(spec);
    if not value then return miss(why); end
    local k = ic.key(a);
    local now = ic.path(a);
    if now == value then return; end
    if ctx.set[k] then return; end            -- the first of this import's for it stays
    if now then res.iconsKept = res.iconsKept + 1; ctx.set[k] = true; return; end   -- your own: kept
    if src then
        local ok = ctx.copied[value];
        if ok == nil then ok = M.copyIcon(src, value); ctx.copied[value] = ok; end
        if ok ~= true then return miss(ok); end
    end
    if ic.set(a, value) then res.icons = res.icons + 1; ctx.set[k] = true; end
end

local JOB_ID = {};
local function jobId(n)
    if not next(JOB_ID) then for id, j in pairs(game().JOBS) do JOB_ID[j] = id; end end
    return JOB_ID[n];
end

-- The tables a target pair's slots go to: the pair's set, or (the support job option on) the main job's and the
-- support job's, each slot to whoever owns it.
local function tablesFor(S, all, target, replace, crossToo)
    local function take(name)
        local t = rawget(all, name);
        if type(t) ~= 'table' then t = {}; all[name] = t; end
        if replace then
            for k in pairs(t) do
                if type(k) == 'string' and (k:match('^b%d+s%d+$') or (crossToo and k:match('^x%d+s%d+$'))) then t[k] = nil; end
            end
        end
        return t;
    end
    local opts = rawget(S, 'hotbar_opts');
    if type(opts) == 'table' and rawget(opts, 'split') == true then
        local mn, sn = target:match('^(%a+)_(%a+)$');
        local main, sub = jobId(mn), jobId(sn);
        local mt = take('main_' .. mn);
        local st = sub and take('sub_' .. sn) or nil;
        return function (slot)
            if st and hotbars().owner(slot, main, sub) == 'sub' then return st; end
            return mt;
        end;
    end
    local t = take(target);
    return function () return t; end;
end

---Brings the plan's pairs over (each its mode: 'new' / 'merge' fill empty slots, 'replace' empties the set
---first, 'skip'). One set for every job (per job off): the pair you are on now (else its job's) only, into
---that set. Returns { sets = n, slots = n, kept = slots left as they were, macros = made }.
function M.apply(data, plan, S)
    local res = { sets = 0, slots = 0, kept = 0, macros = 0, icons = 0, iconsKept = 0, iconsLeft = {} };
    local made = {};
    local ctx = { copied = {}, set = {}, left = {} };
    local opts = rawget(S, 'hotbar_opts');
    local perJob = not (type(opts) == 'table' and rawget(opts, 'per_job') == false);
    local oneFor;
    if not perJob then
        local ok, main, sub = pcall(function () return hotbars().jobs(); end);
        if ok and main then
            local exact = ('%s_%s'):format(jobName(main), (sub or 0) > 0 and jobName(sub) or 'none');
            oneFor = data.pairs[exact] and exact or (data.pairs[jobName(main) .. '_none'] and jobName(main) .. '_none');
        end
        oneFor = oneFor or data.order[1];
    end
    local all = perJob and sets(S) or nil;
    for _, p in ipairs(plan) do
        local e = data.pairs[p.name];
        if e and p.mode ~= 'skip' and (perJob or p.name == oneFor) then
            for _, target in ipairs(perJob and p.targets or { 'one' }) do
                local where;
                if perJob then
                    where = tablesFor(S, all, target, p.mode == 'replace', (e.cross or 0) > 0);
                else
                    if type(rawget(S, 'hotbar')) ~= 'table' then S.hotbar = {}; end
                    if p.mode == 'replace' then S.hotbar = {}; end
                    local t = S.hotbar;
                    where = function () return t; end;
                end
                local wrote = false;
                local keys = {};
                for k in pairs(e.slots) do keys[#keys + 1] = k; end
                table.sort(keys);
                for _, k in ipairs(keys) do
                    local slot = e.slots[k];
                    local t = where(slot);
                    if rawget(t, k) ~= nil then
                        res.kept = res.kept + 1;
                    else
                        if slot.kind == 'macro' then
                            local id, new = macroFor(slot, made);
                            if new then res.macros = res.macros + 1; end
                            t[k] = { kind = 'macro', id = id, name = slot.name };
                        else
                            t[k] = { kind = slot.kind, id = slot.id, name = slot.name };
                        end
                        local ok, err = pcall(carryIcon, slot, t[k], res, ctx);
                        if not ok then res.iconsLeft[#res.iconsLeft + 1] = ('%s: icon (%s).'):format(slot.name, tostring(err)); end
                        res.slots = res.slots + 1;
                        wrote = true;
                    end
                end
                if wrote then res.sets = res.sets + 1; end
            end
            -- a job met later starts from this one (XIHQ copies the job's last set to a new pair)
            if perJob and e.sub == 0 then
                if type(rawget(S, 'hotbar_last')) ~= 'table' then S.hotbar_last = {}; end
                local key = 'main_' .. jobName(e.job);
                if rawget(S.hotbar_last, key) == nil then S.hotbar_last[key] = p.name; end
            end
        end
    end
    -- XIUI's macros, on a bar or not (those placed above are used again)
    for _, slot in ipairs(data.macros or {}) do
        local id, new = macroFor(slot, made);
        if new then res.macros = res.macros + 1; end
        local ok, err = pcall(carryIcon, slot, { kind = 'macro', id = id }, res, ctx);
        if not ok then res.iconsLeft[#res.iconsLeft + 1] = ('%s: icon (%s).'):format(slot.name, tostring(err)); end
    end
    return res;
end

-- ------------------------------------------------------------------ the whole of it

---Looks: { data, plan, who } or nil, why. S: XIHQ's ui settings (the hotbars').
function M.look(S)
    local us, who = M.find();
    if not us then return nil, who; end
    local okN, names = pcall(M.names);
    if not okN then return nil, 'Game data not ready.'; end
    local ok, data = pcall(M.read, us, names);
    if not ok then return nil, 'XIUI settings for ' .. tostring(who) .. ': unreadable.'; end
    if #data.order == 0 and #(data.macros or {}) == 0 then
        return nil, 'No XIUI hotbars or macros for ' .. tostring(who) .. '.', data;
    end
    return { data = data, plan = M.plan(data, S), who = who };
end

-- ------------------------------------------------------------------ the offer and the window's state

-- asking: the window's question while it is up: { data, plan, who, offered (the first load's), result (after
-- Import: apply()'s, and skipped) }. Answered once per character (ui.xiui_import = 'done'): asked again only
-- by /xihq import xiui or the Hotbars page.
M.asking = nil;
M.looked = {};   -- [character] = true: looked at this session already
M.say = function (text) print('[XIHQ] ' .. tostring(text)); end
M.settings = function () return hotbars().S; end
M.save = function () local h = hotbars(); if h.saved then h.saved(); end end
M.showBar = function (bar)
    local ok, wm = pcall(require, 'modules.ui.wm');
    if ok and wm.defs and wm.defs['hotbar' .. bar] and not wm.isOpen('hotbar' .. bar) then wm.open('hotbar' .. bar); end
end

function M.init(say)
    if say then M.say = say; end
    M.asking, M.looked = nil, {};
end

---Each frame. active: XIHQ's windows up, logged in, no prompt ahead. The first time a character with XIUI
---hotbars is on, the import is offered.
function M.tick(active)
    if M.asking or not active then return; end
    local S = M.settings();
    if type(S) ~= 'table' or rawget(S, 'xiui_import') then return; end
    local name, id = M.character();
    if not name then return; end
    local who = name .. '_' .. tostring(id);
    if M.looked[who] then return; end
    M.looked[who] = true;
    local r = M.look(S);
    if r then r.offered = true; M.asking = r; end
end

---Opens the window (the command, the Hotbars page): false and why when there's nothing to import.
function M.open()
    local S = M.settings();
    if type(S) ~= 'table' then return false, 'Not ready.'; end
    local r, why = M.look(S);
    if not r then M.say(why); return false, why; end
    M.asking = r;
    return true;
end

---A pair's mode, stepped: new / skip, or merge / replace / skip.
function M.stepMode(p)
    local order = p.have > 0 and { 'merge', 'replace', 'skip' } or { 'new', 'skip' };
    for i, m in ipairs(order) do
        if m == p.mode then p.mode = order[i % #order + 1]; return p.mode; end
    end
    p.mode = order[1];
    return p.mode;
end

---The answer: import (true) or not now. Import keeps the window up with what was done.
function M.answer(import)
    local q = M.asking;
    local S = M.settings();
    if type(S) == 'table' then S.xiui_import = 'done'; end
    if not q or not import then M.asking = nil; M.save(); return nil; end
    local res = M.apply(q.data, q.plan, S);
    q.result = res;
    for _, line in ipairs(res.iconsLeft or {}) do q.data.skipped[#q.data.skipped + 1] = line; end
    M.save();
    -- the bars that got slots for the job you are on now: shown
    local ok, main, sub = pcall(function () return hotbars().jobs(); end);
    if ok and main then
        local here = ('%s_%s'):format(jobName(main), (sub or 0) > 0 and jobName(sub) or 'none');
        local e = q.data.pairs[here] or q.data.pairs[jobName(main) .. '_none'];
        for bar = 1, M.BARS do
            for n = 1, M.SLOTS do
                if e and e.slots[('b%ds%d'):format(bar, n)] then M.showBar(bar); break; end
            end
        end
    end
    M.say(M.summary(res));
    if #q.data.skipped > 0 then
        M.say('Not brought over:');
        for _, line in ipairs(q.data.skipped) do M.say('  ' .. line); end
    end
    return res;
end

---What an import did, in a line.
function M.summary(res)
    local out = ('XIUI hotbars: %d slot%s in %d set%s.'):format(res.slots, res.slots == 1 and '' or 's', res.sets,
        res.sets == 1 and '' or 's');
    if res.macros > 0 then out = out .. (' %d macro%s (folder %s).'):format(res.macros, res.macros == 1 and '' or 's', M.FOLDER); end
    if (res.icons or 0) > 0 then out = out .. (' %d icon%s.'):format(res.icons, res.icons == 1 and '' or 's'); end
    if res.kept > 0 then out = out .. (' %d slot%s already set: kept.'):format(res.kept, res.kept == 1 and '' or 's'); end
    if (res.iconsKept or 0) > 0 then
        out = out .. (' %d icon%s of your own kept.'):format(res.iconsKept, res.iconsKept == 1 and '' or 's');
    end
    return out;
end

function M.close() M.asking = nil; end

return M;
