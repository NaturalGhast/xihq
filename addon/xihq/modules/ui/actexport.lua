--[[
* XIHQ - /xihq export actions: every spell, job ability, pet command, weapon skill, trait, general action and
* mount the client lists, with the key its icon is kept by (modules/ui/icons: 'ma:1'), written to
* Ashita\config\addons\xihq\actions.json for the default-icon tools (tools/icongen). Nothing is sent anywhere.
--]]

local game    = require('modules.ui.game');
local actcats = require('modules.ui.actcats');

local M = {};

local function res() return AshitaCore:GetResourceManager(); end

---The game's text as UTF-8 (tests put a stand-in here).
M.utf8 = function (s)
    if type(s) ~= 'string' or not s:find('[\128-\255]') then return s; end
    local ok, enc = pcall(require, 'lib.encoding');
    if not ok then return s; end
    local ok2, out = pcall(enc.display, s);
    return (ok2 and type(out) == 'string') and out or s;
end

local function text(t) return M.utf8(game.text(t)) or ''; end

local KIND_ORDER = { ma = 1, ja = 2, pet = 3, ws = 4, cmd = 5, trait = 6 };

-- ---------------------------------------------------------------- the list

local function jobLevels(lv)
    local out = {};
    if not lv then return out; end
    for j = 1, #game.JOBS do
        local need = lv[j + 1];
        if need and need > 0 and need < 255 then out[game.JOBS[j]] = need; end
    end
    return out;
end

local function spells(out)
    local rm = res();
    for id = 1, 0x400 do
        local ok, s = pcall(rm.GetSpellById, rm, id);
        local name = ok and s and text(s.Name) or '';
        if ok and s and name ~= '' and (game.SPELL_TYPES[s.Type or 0] or s.Type == 8) then
            local jobs = jobLevels(s.LevelRequired);
            local low;
            for _, l in pairs(jobs) do if not low or l < low then low = l; end end
            if low or s.Type == 8 then
                local g = actcats.magicGroup(s.Skill, s.Type);
                out[#out + 1] = { kind = 'ma', id = id, name = name, desc = text(s.Description),
                    element = s.Element, type = s.Type, typeName = s.Type == 8 and 'Trust' or game.SPELL_TYPES[s.Type],
                    skill = s.Skill, group = tostring(g), jobs = jobs, level = low or 0, mp = s.ManaCost or 0,
                    targets = s.Targets or 0 };
            end
        end
    end
end

local function abilities(out)
    local rm = res();
    local seen, wsSeen, trSeen = {}, {}, {};
    for idx = 0x200, 0x6FF do   -- job abilities and pet commands from 0x200, traits from 0x600
        local ok, a = pcall(rm.GetAbilityById, rm, idx);
        local name = ok and a and text(a.Name) or '';
        if ok and a and name ~= '' and a.Type == 4 then
            if not trSeen[name] then
                trSeen[name] = true;
                out[#out + 1] = { kind = 'trait', id = a.Id, res = idx, name = name, desc = text(a.Description) };
            end
        elseif ok and a and name ~= '' and a.Type ~= 3 and not seen[name] then
            seen[name] = true;
            local job = actcats.jobOf(name, a.Type, a.Id);
            out[#out + 1] = { kind = actcats.PET_TYPES[a.Type or 0] and 'pet' or 'ja', id = a.Id, name = name,
                desc = text(a.Description), element = a.Element, type = a.Type, job = job and game.JOBS[job] or nil,
                mp = a.ManaCost or 0, tp = a.TPCost or 0, targets = a.Targets or 0 };
        end
    end
    local okP, props = pcall(require, 'lib.wsprops');
    for id = 1, 0x1FF do
        local ok, a = pcall(rm.GetAbilityById, rm, id);
        local name = ok and a and text(a.Name) or '';
        if ok and a and a.Type == 3 and name ~= '' and not wsSeen[name] then
            wsSeen[name] = true;
            local w = actcats.weaponOf(id, name);
            out[#out + 1] = { kind = 'ws', id = id, name = name, desc = text(a.Description), element = a.Element,
                weapon = w and actcats.WEAPONS[w] or nil, skillchain = okP and props[id] or nil,
                targets = a.Targets or 0x20 };
        end
    end
end

local function commands(out)
    for _, g in ipairs(game.GENERAL) do
        out[#out + 1] = { kind = 'cmd', id = g.id, name = g.name, desc = g.desc, text = g.text, group = 'General' };
    end
    local ok, mounts = pcall(actcats.mounts);
    for _, m in ipairs(ok and mounts or {}) do
        out[#out + 1] = { kind = 'cmd', id = m.id, name = m.name, desc = m.desc, text = m.text, group = 'Mount' };
    end
end

---Everything, each with its icon key, sorted by kind then id.
function M.collect()
    local out = {};
    spells(out);
    abilities(out);
    commands(out);
    local okI, icons = pcall(require, 'modules.ui.icons');
    for _, a in ipairs(out) do
        a.key = okI and icons.key(a) or (a.kind .. ':' .. tostring(a.id));
    end
    table.sort(out, function (a, b)
        local ka, kb = KIND_ORDER[a.kind] or 9, KIND_ORDER[b.kind] or 9;
        if ka ~= kb then return ka < kb; end
        return (a.id or 0) < (b.id or 0);
    end);
    return out;
end

-- ---------------------------------------------------------------- JSON

local ESC = { ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' };

local function str(s)
    return '"' .. s:gsub('[%c"\\]', function (c) return ESC[c] or ('\\u%04x'):format(c:byte()); end) .. '"';
end

local function isList(t)
    local n = 0;
    for _ in pairs(t) do n = n + 1; end
    for i = 1, n do if t[i] == nil then return false; end end
    return true;
end

---A value as JSON: keys sorted, so the same list always writes the same file.
function M.json(v, indent)
    indent = indent or '';
    local kind = type(v);
    if kind == 'nil' then return 'null'; end
    if kind == 'boolean' then return tostring(v); end
    if kind == 'number' then
        if v ~= v or v == math.huge or v == -math.huge then return 'null'; end
        if v == math.floor(v) then return ('%d'):format(v); end
        return ('%.6g'):format(v);
    end
    if kind == 'string' then return str(v); end
    if kind ~= 'table' then return 'null'; end
    local inner = indent .. '  ';
    if next(v) == nil then return isList(v) and '[]' or '{}'; end
    if isList(v) then
        local parts = {};
        for i = 1, #v do parts[i] = inner .. M.json(v[i], inner); end
        return '[\n' .. table.concat(parts, ',\n') .. '\n' .. indent .. ']';
    end
    local keys = {};
    for k in pairs(v) do keys[#keys + 1] = tostring(k); end
    table.sort(keys);
    local parts = {};
    for _, k in ipairs(keys) do
        local val = v[k];
        if val == nil then val = v[tonumber(k)]; end
        parts[#parts + 1] = inner .. str(k) .. ': ' .. M.json(val, inner);
    end
    return '{\n' .. table.concat(parts, ',\n') .. '\n' .. indent .. '}';
end

-- ---------------------------------------------------------------- the file

---Where the file goes (Ashita's own path, as the C runtime takes it).
function M.path()
    local p = AshitaCore:GetInstallPath() or '';
    if p ~= '' and not p:find('[\\/]$') then p = p .. '\\'; end
    return p .. 'config\\addons\\xihq\\actions.json';
end

---Writes actions.json. Returns its path and how many actions, or nil and why.
function M.write(path)
    path = path or M.path();
    local ok, list = pcall(M.collect);
    if not ok then return nil, tostring(list); end
    local counts = {};
    for _, a in ipairs(list) do counts[a.kind] = (counts[a.kind] or 0) + 1; end
    local doc = { format = 1, written = os.date('!%Y-%m-%dT%H:%M:%SZ'), counts = counts, actions = list };
    local f, err = io.open(path, 'wb');
    if not f then return nil, tostring(err); end
    f:write(M.json(doc), '\n');
    f:close();
    return path, #list;
end

return M;
