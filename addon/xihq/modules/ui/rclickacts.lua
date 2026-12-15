--[[
* XIHQ - Magic, Abilities and Items on a right-click menu (modules/ui/interact.menuFor), as the game's command
* menu has them (XIHQ never shows that menu: modules/ui/cmdmenu). Each lists what you can use on the one the
* menu is for, by its valid targets (an enemy: Dia, Provoke...; a party member: Cure, Protect...; yourself:
* what goes on you):
*
*   Magic        White Magic, Black Magic, Summoning Magic, Ninjutsu, Songs, Blue Magic, Geomancy: their spells
*   Abilities    Job Abilities, Pet Commands, Weapon Skills
*   Trust        the Trusts you can call (your own menu: they go on you)
*   Items        the usable ones in your Inventory and Temporary Items
*
* Not on NPCs (Home Points, doors, shopkeepers: M.mask).
*
* Menus drill down (widgets.openFind): a category, then its list, each with Back and a Search field. Typed in a
* category menu, the search goes through every list under it. A list (and a search's rows) has "Sort by", a
* click going to the next order (M.SORTS: Category, Level, Name, MP, Element, Job...; kept for the session),
* each row's note on the right showing it. Favorites (a row's right-click, or the pad's X: Favorite /
* Unfavorite; kept in ui.rclick_favs) come first in every list and search, starred. With one category the list
* opens at once. A pick targets that one
* and uses it ('<t>'; on yourself '<me>').
*
* Built when a menu opens (and as a search is typed), never per frame: what you know (spells, abilities, weapon
* skills: game.spells ...) is read once and kept CACHE s, and until your jobs or levels change; items are read
* when the menu opens.
--]]

local game = require('modules.ui.game');

local M = {};

M.CACHE = 10;   -- s what you know is kept for

local function mm() return AshitaCore:GetMemoryManager(); end

-- Seams (tests).
M.sys = {
    now = os.clock,
    -- your jobs and levels: what you know changes with them
    jobs = function ()
        local p = mm():GetPlayer();
        return ('%d/%d/%d/%d'):format(p:GetMainJob() or 0, p:GetMainJobLevel() or 0, p:GetSubJob() or 0,
            p:GetSubJobLevel() or 0);
    end,
    spells = function () return game.spells(); end,
    abilities = function () return game.abilities(); end,
    ws = function () return game.weaponSkills(); end,
    -- the Trusts you can call (spells of type 8: game.spells leaves them out)
    trusts = function ()
        local p, rm = mm():GetPlayer(), AshitaCore:GetResourceManager();
        local out = {};
        for id = 1, 0x400 do
            if p:HasSpell(id) then
                local s = rm:GetSpellById(id);
                local name = s and s.Type == 8 and game.text(s.Name) or '';
                if name ~= '' then
                    out[#out + 1] = { kind = 'ma', id = id, name = name, type = 8, targets = s.Targets or game.T_SELF,
                        mp = s.ManaCost or 0 };
                end
            end
        end
        return out;
    end,
    -- the usable items in the Inventory (0) and Temporary Items (3): { id, name, count, targets }, a stack each
    items = function ()
        local out = {};
        for _, bag in ipairs({ 0, 3 }) do
            for _, it in ipairs(game.bagItems(bag)) do
                local r = it.res;
                if r and (r.Slots or 0) == 0 and game.usable(r) and (it.flags or 0) == 0 then
                    out[#out + 1] = { id = it.id, name = it.name, count = it.count or 1, targets = r.Targets or 0 };
                end
            end
        end
        -- gear with charges you wear (Warp Ring...): used with /item while worn
        pcall(function ()
            for slot = 0, 15 do
                local e = game.equipped(slot);
                if e and game.charged(e.res) then
                    out[#out + 1] = { id = e.id, name = e.name, count = 1, targets = e.res.Targets or 0, timer = true };
                end
            end
        end);
        return out;
    end,
};

-- ---------------------------------------------------------------- favorites

-- seams (set by XIHQ): the ui settings in use (favorites in rclick_favs: [kind_id] = true), and saving them
M.settings = function () return nil; end
M.save = function () end

---The key a spell, ability or item is kept by among favorites ('ma_144', 'item_4112').
function M.favKey(a) return tostring(a.kind) .. '_' .. tostring(a.id or a.name); end

local function favs()
    local u = M.settings();
    local f = type(u) == 'table' and rawget(u, 'rclick_favs');
    return type(f) == 'table' and f or nil;
end

---Whether a is a favorite (first in its lists, starred).
function M.isFav(a)
    local f = favs();
    return f ~= nil and f[M.favKey(a)] == true;
end

---Makes a a favorite (on) or not, and saves.
function M.setFav(a, on)
    local u = M.settings();
    if type(u) ~= 'table' then return; end
    local f = rawget(u, 'rclick_favs');
    if type(f) ~= 'table' then f = {}; u.rclick_favs = f; end
    f[M.favKey(a)] = on and true or nil;
    pcall(M.save);
end

-- ---------------------------------------------------------------- what you know (cached)

local known = nil;   -- { at, jobs, spells, abilities, ws }

---What you can use now: { spells, abilities, ws }, read at most once per CACHE s (again when your jobs change).
---nil when the game can't say (no player).
function M.known()
    local s = M.sys;
    local okJ, jobs = pcall(s.jobs);
    if not okJ or type(jobs) ~= 'string' then return nil; end
    local now = s.now();
    if known and known.jobs == jobs and now - known.at < M.CACHE and now >= known.at then return known; end
    local okS, sp = pcall(s.spells);
    local okA, ab = pcall(s.abilities);
    local okW, ws = pcall(s.ws);
    local okT, tr = pcall(s.trusts);
    known = { at = now, jobs = jobs, spells = okS and sp or {}, abilities = okA and ab or {}, ws = okW and ws or {},
        trusts = okT and type(tr) == 'table' and tr or {} };
    return known;
end

---Read again next time (tests; /xihq reload).
function M.forget() known = nil; end

-- ---------------------------------------------------------------- whom for

---The valid-target bits that fit someone of kind ('self', 'player', 'trust', 'pet', 'enemy', 'npc'). party:
---'party' (in your party), 'ally' (in your alliance) or nil, for a player.
function M.mask(kind, party)
    if kind == 'self' then return game.T_SELF; end
    if kind == 'enemy' then return game.T_ENEMY; end
    -- NPCs: none. The NPC target bit is for NPCs who fight beside you (kind 'allied': interact.alliedNpc), but
    -- it put spells on Home Points, doors and shopkeepers.
    if kind == 'npc' then return 0; end
    if kind == 'allied' then return game.T_NPC; end
    if kind == 'trust' or kind == 'pet' then return bit.bor(game.T_PARTY, game.T_ALLY); end
    if kind == 'player' then
        if party == 'party' then return bit.bor(game.T_PLAYER, game.T_PARTY, game.T_ALLY); end
        if party == 'ally' then return bit.bor(game.T_PLAYER, game.T_ALLY); end
        return game.T_PLAYER;
    end
    return 0;
end

local function fits(targets, mask) return bit.band(tonumber(targets) or 0, mask) ~= 0; end

local function byName(a, b) return a.name < b.name; end

-- the order the game's Magic lists its kinds in (spell types)
M.MAGIC = { 1, 2, 3, 4, 5, 6, 7 };

---Magic for mask: { { label, list } } by spell type, only kinds with something in them.
function M.magic(mask, K)
    K = K or M.known();
    if not K then return {}; end
    local by = {};
    for _, sp in ipairs(K.spells) do
        if fits(sp.targets, mask) then
            local t = sp.type or 0;
            by[t] = by[t] or {};
            table.insert(by[t], sp);
        end
    end
    local out = {};
    for _, t in ipairs(M.MAGIC) do
        if by[t] then
            -- (game.spells: by level, then name)
            out[#out + 1] = { label = game.SPELL_TYPES[t], list = by[t] };
        end
    end
    return out;
end

---Abilities for mask: Job Abilities, Pet Commands, Weapon Skills (those with something in them).
function M.abilities(mask, K)
    K = K or M.known();
    if not K then return {}; end
    local ja, pet, ws = {}, {}, {};
    for _, a in ipairs(K.abilities) do
        if fits(a.targets, mask) then table.insert(a.kind == 'pet' and pet or ja, a); end
    end
    for _, a in ipairs(K.ws) do
        if fits(a.targets, mask) then ws[#ws + 1] = a; end
    end
    local out = {};
    for _, g in ipairs({ { 'Job Abilities', ja }, { 'Pet Commands', pet }, { 'Weapon Skills', ws } }) do
        if #g[2] > 0 then
            table.sort(g[2], byName);
            out[#out + 1] = { label = g[1], list = g[2] };
        end
    end
    return out;
end

---Trusts for mask (they're called on you: your own menu), by name.
function M.trusts(mask, K)
    K = K or M.known();
    if not K then return {}; end
    local out = {};
    for _, t in ipairs(K.trusts or {}) do if fits(t.targets, mask) then out[#out + 1] = t; end end
    table.sort(out, byName);
    return out;
end

---Items for mask: one entry per item (its stacks counted together), by name.
function M.items(mask)
    local ok, all = pcall(M.sys.items);
    if not ok or type(all) ~= 'table' then return {}; end
    local out, at = {}, {};
    for _, it in ipairs(all) do
        if fits(it.targets, mask) then
            local e = at[it.id];
            if e then
                e.count = e.count + (it.count or 1);
            else
                e = { kind = 'item', id = it.id, name = it.name, count = it.count or 1, targets = it.targets,
                    timer = it.timer };
                at[it.id] = e;
                out[#out + 1] = e;
            end
        end
    end
    table.sort(out, byName);
    return out;
end

-- ---------------------------------------------------------------- the commands and the rows

local VERB = { ma = '/ma', ja = '/ja', ws = '/ws', pet = '/pet', item = '/item' };

---The command that uses a on the one the menu is for: '<me>' on yourself, else '<t>' (targeted first).
function M.command(a, kind)
    local verb = VERB[a.kind];
    if not verb or not a.name or a.name == '' then return nil; end
    return ('%s %s %s'):format(verb, game.q(a.name), kind == 'self' and '<me>' or '<t>');
end

---A row's right-hand note: a spell's MP, an ability's TP, an item's count.
function M.note(a)
    if a.kind == 'item' and a.timer then   -- worn gear with a timer: when it can be used
        local ok, n = pcall(function () return require('modules.ui.itemrecast').note(a.id); end);
        return ok and n or nil;
    end
    if a.kind == 'item' then return (a.count or 1) > 1 and ('x' .. a.count) or nil; end
    if (a.mp or 0) > 0 then return a.mp .. ' MP'; end
    if (a.tp or 0) > 0 then return a.tp .. ' TP'; end
    return nil;
end

-- ---------------------------------------------------------------- sorting

-- The orders a list can be sorted in, by what it lists (the first: to start), and their names.
M.SORTS = {
    magic = { 'category', 'level', 'name', 'mp', 'element', 'job' },
    abilities = { 'category', 'name', 'cost', 'element' },
    items = { 'name', 'count' },
    trust = { 'name' },
};
M.SORT_NAMES = { category = 'Category', level = 'Level', name = 'Name', mp = 'MP', element = 'Element', job = 'Job',
    cost = 'Cost', count = 'Count' };
M.sortBy = {};   -- [family] = the order picked (this session)

---The order a family's lists are in now.
function M.sortOf(family)
    local s = M.sortBy[family];
    for _, k in ipairs(M.SORTS[family] or {}) do if k == s then return s; end end
    return (M.SORTS[family] or { 'name' })[1];
end

---The next order for a family (Sort by: a click), round to the first.
function M.nextSort(family)
    local list, cur = M.SORTS[family] or { 'name' }, M.sortOf(family);
    for i, k in ipairs(list) do
        if k == cur then M.sortBy[family] = list[i % #list + 1]; return M.sortBy[family]; end
    end
    M.sortBy[family] = list[1];
    return list[1];
end

local function element(a)
    local e = tonumber(a.element);
    return (e and e >= 0 and e <= 7) and e or 99;   -- (15: none, last)
end

---An element's name ('' none).
function M.elementName(a)
    local e = element(a);
    return e < 99 and (game.ELEMENTS[e + 1] or '') or '';
end

---The list sorted by key (M.SORT_NAMES), a new table, favorites first (fav: [entry] = true). cat: [entry] =
---{ label, n } (its category, in order).
function M.sorted(list, key, cat, fav)
    local out = {};
    for i, a in ipairs(list) do out[i] = a; end
    local function c(a) return cat and cat[a] and cat[a].n or 0; end
    local function cost(a) return (a.tp or 0) * 1000 + (a.mp or 0); end
    local less = {
        category = function (a, b)
            if c(a) ~= c(b) then return c(a) < c(b); end
            if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0); end
            return a.name < b.name;
        end,
        level = function (a, b)
            if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0); end
            return a.name < b.name;
        end,
        mp = function (a, b)
            if (a.mp or 0) ~= (b.mp or 0) then return (a.mp or 0) < (b.mp or 0); end
            return a.name < b.name;
        end,
        element = function (a, b)
            if element(a) ~= element(b) then return element(a) < element(b); end
            return a.name < b.name;
        end,
        job = function (a, b)
            if (a.job or 99) ~= (b.job or 99) then return (a.job or 99) < (b.job or 99); end
            if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0); end
            return a.name < b.name;
        end,
        cost = function (a, b)
            if cost(a) ~= cost(b) then return cost(a) < cost(b); end
            return a.name < b.name;
        end,
        count = function (a, b)
            if (a.count or 1) ~= (b.count or 1) then return (a.count or 1) > (b.count or 1); end
            return a.name < b.name;
        end,
    };
    local by = less[key] or byName;
    if fav then
        table.sort(out, function (a, b)
            if (fav[a] or false) ~= (fav[b] or false) then return fav[a] == true; end
            return by(a, b);
        end);
    else
        table.sort(out, by);
    end
    return out;
end

---A row's note for the order it's sorted in: what it's sorted by (its category across lists: mixed).
function M.noteFor(a, key, mixed, cat)
    if key == 'category' and mixed and cat and cat[a] then return cat[a].label; end
    if key == 'level' and (a.level or 0) > 0 then return 'Lv ' .. a.level; end
    if key == 'element' then local n = M.elementName(a); if n ~= '' then return n; end return nil; end
    if key == 'job' and a.job then local j = game.job(a.job); if j ~= '' then return j; end end
    return M.note(a);
end

-- ---------------------------------------------------------------- the menus

---Whether a name has what's typed in it (q lower case; '' everything).
function M.matches(name, q)
    return q == '' or tostring(name or ''):lower():find(q, 1, true) ~= nil;
end

---The Magic, Abilities and Items rows for a menu (those with something in them): { label, fn, more = true }.
---kind, party: whom for (M.mask). use(cmd): runs a command on them (interact: targets them first).
function M.rows(kind, party, use)
    local W = require('modules.ui.widgets');
    local mask = M.mask(kind, party);
    if mask == 0 then return {}; end
    local K = M.known();
    local function pick(a)
        return function ()
            local cmd = M.command(a, kind);
            if cmd then use(cmd); end
        end;
    end
    -- Sort by: the next order, the menu built again where it is (what's typed kept)
    local function sortRow(family)
        return { 'Sort by: ' .. M.SORT_NAMES[M.sortOf(family)], function ()
            M.nextSort(family);
            W.reopen(W.menuWas);
        end, tool = true };
    end
    -- a row's right-click (the pad's X): Favorite / Unfavorite, then the list again (favorites first)
    local function favMenu(a, on)
        return function ()
            local list = W.menuWas;
            local back = function () W.reopen(list); end
            W.openSub(a.name, { { 'Back', back, back = true },
                { on and 'Unfavorite' or 'Favorite', function () M.setFav(a, not on); back(); end } });
        end;
    end
    -- the rows for entries matching q, sorted (favorites first), after Back and Sort by
    local function entryRows(family, entries, q, back, cat, mixed)
        local key = M.sortOf(family);
        local items = {};
        if back then items[1] = { 'Back', back, back = true }; end
        local hits, fav = {}, {};
        for _, a in ipairs(entries) do
            if M.matches(a.name, q) then
                hits[#hits + 1] = a;
                if M.isFav(a) then fav[a] = true; end
            end
        end
        if #hits > 0 and #(M.SORTS[family] or {}) > 1 then items[#items + 1] = sortRow(family); end
        for _, a in ipairs(M.sorted(hits, key, cat, fav)) do
            items[#items + 1] = { a.name, pick(a), note = M.noteFor(a, key, mixed, cat), fav = fav[a],
                alt = favMenu(a, fav[a] == true) };
        end
        return items;
    end
    -- top: the menu it came from, reopened by Back (W.menuWas: the one whose row was picked)
    local function category(family, label, groups, top)
        local cat, all = {}, {};
        for n, g in ipairs(groups) do
            for _, a in ipairs(g.list) do cat[a] = { label = g.label, n = n }; all[#all + 1] = a; end
        end
        local function open()
            if #groups == 1 then
                local g = groups[1];
                W.openFind(g.label, function (q) return entryRows(family, g.list, q, top, cat, false); end);
                return;
            end
            W.openFind(label, function (q)
                -- typed in: the matches in every list under it, with their category
                if q ~= '' then return entryRows(family, all, q, top, cat, true); end
                local items = {};
                if top then items[1] = { 'Back', top, back = true }; end
                for _, g in ipairs(groups) do
                    items[#items + 1] = { g.label, function ()
                        local back = function () open(); end
                        W.openFind(g.label, function (q2) return entryRows(family, g.list, q2, back, cat, false); end);
                    end, more = true };
                end
                return items;
            end);
        end
        return open;
    end
    local out = {};
    local function add(family, label, groups)
        if #groups == 0 then return; end
        out[#out + 1] = { label, function ()
            local was = W.menuWas;   -- the menu this row is on, for Back
            local top = was and function () W.reopen(was); end or nil;
            category(family, label, groups, top)();
        end, more = true };
    end
    add('magic', 'Magic', M.magic(mask, K));
    add('abilities', 'Abilities', M.abilities(mask, K));
    local trusts = M.trusts(mask, K);   -- (the game's command menu: Magic, Abilities, Trust, Items)
    if #trusts > 0 then add('trust', 'Trust', { { label = 'Trust', list = trusts } }); end
    local items = M.items(mask);
    if #items > 0 then add('items', 'Items', { { label = 'Items', list = items } }); end
    return out;
end

return M;
