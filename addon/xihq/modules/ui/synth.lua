--[[
* XIHQ - synthesis from a recipe, as FFXIV's Crafting Log does it: pick a recipe, and the crystal and
* materials come out of your Inventory onto the bench; Synthesize sends the game's own request (0x096).
*
* Recipes are Craftzilla's data (Ashita\addons\craftzilla\data.lua, the kit's own recipe list), read where
* it is installed; XIHQ carries no copy. Without it the log is empty and says so.
*
* The request (XiPackets 0x0096): crystal id and its Inventory index, then up to 8 materials as item ids and
* Inventory indexes, one entry per unit (4 of one stack take 4 entries), sorted by item id as the game does,
* and the game's little check number (HashNo). The server answers with the craft animation (0x030) and, after
* the client says it played (0x059), the result (0x06F). The client normally sends 0x059 itself; if it hasn't
* 25 s after the animation began, XIHQ sends it, so a synthesis is never left hanging.
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = {
    data = nil,          -- craftzilla's data: { items, recipes, crafts } or false when not found
    state = nil,         -- nil, 'sent' (asked), 'working' (the animation is on)
    at = 0,
    sawEnd = false,      -- the client sent its 0x059
    result = nil,        -- the last result: { ok, text, item, count, at }
    repeats = 0,         -- more to make after this one
    recipe = nil,        -- the recipe being made (for repeats)
};

M.CRAFTS = { [0] = 'Woodworking', 'Smithing', 'Goldsmithing', 'Clothcraft', 'Leathercraft', 'Bonecraft', 'Alchemy', 'Cooking' };
M.MAX = 8;
M.END_AFTER = 25;   -- seconds after the animation began before XIHQ sends 0x059 itself

-- Seams for tests.
M.now = function () return os.clock(); end
M.bag = function (bag) return require('modules.ui.game').bagItems(bag); end
M.myServerId = function ()
    local ok, id = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0); end);
    return ok and id or 0;
end
M.itemName = function (id)
    local game = require('modules.ui.game');
    local r = game.itemRes(id);
    if r then return game.text(r.Name); end
    local d = M.load();
    local it = d and d.items and d.items[id];
    return it and it[1] or ('Item ' .. tostring(id));
end
M.dataPath = function ()
    local ok, p = pcall(function () return AshitaCore:GetInstallPath(); end);
    if not ok or not p then return nil; end
    if not p:match('[\\/]$') then p = p .. '\\'; end
    return p .. 'addons\\craftzilla\\data.lua';
end

---Craftzilla's recipes, read once. False when they can't be found.
function M.load()
    if M.data ~= nil then return M.data; end
    local path = M.dataPath();
    local ok, d = false, nil;
    if path then ok, d = pcall(dofile, path); end
    if ok and type(d) == 'table' and type(d.recipes) == 'table' then
        M.data = d;
        debug.log('synth: %d recipes from %s', #d.recipes, path);
    else
        M.data = false;
        debug.log('synth: no recipes (%s)', tostring(d or path));
    end
    return M.data;
end

-- ---------------------------------------------------------------- recipes

---A recipe's main craft and level (the highest of its crafts).
function M.mainOf(r)
    local craft, level = 0, 0;
    for _, c in ipairs(r[3] or {}) do if c[2] > level then craft, level = c[1], c[2]; end end
    return craft, level;
end

---What a recipe takes: { [id] = count }.
function M.needOf(r)
    local need = {};
    for _, id in ipairs(r[5] or {}) do need[id] = (need[id] or 0) + 1; end
    return need;
end

local names = {};
local function nameOf(id)
    local n = names[id];
    if not n then n = M.itemName(id); names[id] = n; end
    return n;
end
M.name = nameOf;

local listed = { key = nil, list = nil };

---Recipes to list: craft (0-7, or nil for all), text in the result's name, sorted by level then name.
---The last answer is kept until the craft or the text changes.
function M.list(craft, text)
    local key = tostring(craft) .. '|' .. (text or '');
    if listed.key == key and listed.list then return listed.list; end
    listed.key, listed.list = key, M.listNow(craft, text);
    return listed.list;
end

function M.listNow(craft, text)
    local d = M.load();
    if not d then return {}; end
    local q = (text or ''):lower();
    local out = {};
    for _, r in ipairs(d.recipes) do
        local c, lv = M.mainOf(r);
        if craft == nil or c == craft then
            local name = nameOf(r[6][1]);
            if q == '' or name:lower():find(q, 1, true) then
                out[#out + 1] = { r = r, name = name, craft = c, level = lv };
            end
        end
    end
    table.sort(out, function (a, b)
        if a.level ~= b.level then return a.level < b.level; end
        return a.name < b.name;
    end);
    return out;
end

---Your craft skill (0-7 as Craftzilla numbers them), or nil when it can't be read.
function M.skill(craft)
    local ok, v = pcall(function ()
        local s = AshitaCore:GetMemoryManager():GetPlayer():GetCraftSkill(craft + 1);   -- 0 is fishing
        return s:GetSkill();
    end);
    return ok and v or nil;
end

-- ---------------------------------------------------------------- the bench

---How many of each item your Inventory holds, and elsewhere (other bags): have[id], away[id].
function M.counts()
    local have, away = {}, {};
    for _, it in ipairs(M.bag(0)) do   -- (not what is locked: in the bazaar, or a trade)
        if (it.flags or 0) == 0 then have[it.id] = (have[it.id] or 0) + it.count; end
    end
    for _, b in ipairs({ 5, 6, 7 }) do   -- Mog Satchel, Sack, Case
        for _, it in ipairs(M.bag(b)) do away[it.id] = (away[it.id] or 0) + it.count; end
    end
    return have, away;
end

---The bench for a recipe from your Inventory: { crystal = { id, index }, items = { { id, index }, ... } },
---or nil and what is short ({ [id] = missing }).
function M.bench(r)
    local inv = M.bag(0);
    local left = {};   -- inventory index -> count still free
    for _, it in ipairs(inv) do left[it.index] = (it.flags or 0) == 0 and it.count or 0; end   -- locked (bazaar): not used
    local function take(id)
        for _, it in ipairs(inv) do
            if it.id == id and (left[it.index] or 0) > 0 then
                left[it.index] = left[it.index] - 1;
                return it.index;
            end
        end
        return nil;
    end
    local short = {};
    local crystal = take(r[4]);
    if not crystal then short[r[4]] = 1; end
    local items = {};
    for _, id in ipairs(r[5]) do
        local idx = take(id);
        if idx then items[#items + 1] = { id = id, index = idx }; else short[id] = (short[id] or 0) + 1; end
    end
    if next(short) then return nil, short; end
    return { crystal = { id = r[4], index = crystal }, items = items };
end

---The game's check number over a request (XiPackets 0x0096).
function M.hash(crystal, items)
    local c = crystal;
    if c >= 6506 and c <= 6513 then c = c - 2410; elseif c >= 4238 and c <= 4245 then c = c - 142; end
    local first = items[1] and items[1].id or 0;
    return ((c + 3) * (first + 7) * (#items + 5)) % 0x7F;
end

---The request for a bench, as bytes. Nil and why when it can't be made.
function M.packet(b)
    if not b or not b.crystal then return nil, 'No crystal on the bench.'; end
    if #b.items == 0 then return nil, 'No materials on the bench.'; end
    if #b.items > M.MAX then return nil, 'Too many materials.'; end
    local items = {};
    for k, it in ipairs(b.items) do items[k] = it; end
    table.sort(items, function (x, y)
        if x.id ~= y.id then return x.id < y.id; end
        return x.index < y.index;
    end);
    local t = pkt.new(0x096, 0x24);
    pkt.u8(t, 0x04, M.hash(b.crystal.id, items));
    pkt.u16(t, 0x06, b.crystal.id);
    pkt.u8(t, 0x08, b.crystal.index);
    pkt.u8(t, 0x09, #items);
    for k, it in ipairs(items) do
        pkt.u16(t, 0x0A + (k - 1) * 2, it.id);
        pkt.u8(t, 0x1A + (k - 1), it.index);
    end
    return t;
end

M.retail = function () return require('lib.xifoworld').retail(); end

M.RETAIL_GAP = 17;   -- the live game: seconds from one start to the next at least (Windower's Craft: 17 minimum)

---Whether repeats are paced to RETAIL_GAP: on the live game, and when unsure.
function M.paced()
    local ok, r = pcall(M.retail);
    return not ok or r ~= false;
end

---Whether a run is on: one on the bench, or more of the batch to come.
function M.running()
    return M.state ~= nil or (M.repeats or 0) > 0 or M.nextAt ~= nil;
end

---Makes a recipe (and repeats more after it). True, or false and why. A new batch waits for the last to end;
---going on is the batch's own next one (M.tick).
function M.start(r, repeats, goingOn)
    if M.state or (not goingOn and M.running()) then return false, 'A synthesis is under way.'; end
    local b, short = M.bench(r);
    if not b then
        local parts = {};
        for id, n in pairs(short) do parts[#parts + 1] = ('%d %s'):format(n, M.itemName(id)); end
        table.sort(parts);
        return false, 'Not in your Inventory: ' .. table.concat(parts, ', ') .. '.';
    end
    local t, why = M.packet(b);
    if not t then return false, why; end
    if not pkt.send(0x096, t, ('synthesis of %s'):format(M.itemName(r[6][1]))) then return false, 'The request could not be sent.'; end
    M.state, M.at, M.sawEnd, M.recipe, M.startedAt = 'sent', M.now(), false, r, M.now();
    M.repeats = math.max(0, repeats or 0);
    return true;
end

---Stops repeating (the one on the bench still finishes).
function M.stop() M.repeats, M.nextAt = 0, nil; end

-- ---------------------------------------------------------------- answers

M.RESULTS = {
    [0x00] = 'Synthesis succeeded.', [0x0C] = 'Synthesis succeeded.',
    [0x01] = 'Synthesis failed: the crystal was lost.',
    [0x02] = 'Synthesis interrupted: the crystal and materials were lost.',
    [0x0E] = 'Synthesis interrupted.',
    [0x03] = 'That cannot be synthesized.',
    [0x04] = 'Synthesis canceled.',
    [0x06] = 'That synthesis is beyond your skill.',
    [0x07] = 'You cannot hold more than one of that item.',
    [0x0D] = 'You must wait a moment before synthesizing again.',
};

function M.packet_in(e)
    local id = e.id;
    if id ~= 0x030 and id ~= 0x06F then return; end
    local s = e.data or '';
    if id == 0x030 then
        if M.state == 'sent' and pkt.r32(s, 0x04) == M.myServerId() then
            M.state, M.at = 'working', M.now();
            debug.log('synth: the animation began');
        end
        return;
    end
    -- 0x06F: the result
    local code = pkt.r8(s, 0x04);
    local item, count = pkt.r16(s, 0x08), pkt.r8(s, 0x06);
    local ok = code == 0x00 or code == 0x0C;
    local text = M.RESULTS[code] or ('Synthesis failed (%02X).'):format(code);
    if ok and item ~= 0 then
        local hq = M.recipe and M.recipe[6][1] ~= item;
        text = ('%s %s%s.'):format(hq and 'High quality!' or 'You made', M.itemName(item), count > 1 and (' x' .. count) or '');
    end
    M.result = { ok = ok, code = code, text = text, item = item, count = count, at = M.now() };
    debug.log('synth: result %02X: %s', code, text);
    M.state = nil;
    -- stop repeating on anything but a plain success or failure
    if not (ok or code == 0x01) then M.repeats = 0; end
    if M.repeats > 0 then
        M.nextAt = M.now() + 3;
        if M.paced() then M.nextAt = math.max(M.nextAt, (M.startedAt or 0) + M.RETAIL_GAP); end
    end
end

function M.packet_out(e)
    if e.id == 0x059 and M.state then
        M.sawEnd = true;
        debug.log('synth: the game sent 0x059 itself');
    end
end

---Every frame: a missing 0x059 sent, a stalled request let go, the next repeat begun.
function M.tick()
    local t = M.now();
    if M.state == 'working' and not M.sawEnd and t - M.at > M.END_AFTER then
        local p = pkt.new(0x059, 0x10);
        pkt.send(0x059, p, 'synthesis end (the game had not sent it)');
        M.sawEnd = true;
    elseif M.state == 'sent' and t - M.at > 10 then
        M.state = nil;
        M.result = { ok = false, text = 'The server did not start the synthesis.', at = t };
        M.repeats = 0;
    end
    if not M.state and M.nextAt and t >= M.nextAt then
        M.nextAt = nil;
        if M.repeats > 0 and M.recipe then
            local left = M.repeats - 1;
            local ok, why = M.start(M.recipe, left, true);
            if not ok then M.repeats = 0; M.result = { ok = false, text = 'Stopped: ' .. why, at = t }; end
        end
    end
end

return M;
