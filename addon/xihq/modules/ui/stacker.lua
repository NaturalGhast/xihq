--[[
* XIHQ - split stacks: one stackable item in two or more part stacks, in one bag or across the bags that can be
* reached now, and merging them to free slots (the Inventory window's Stack button and an item's "Stack" row).
*
* Found: part stacks (not full, not locked by a bazaar or a trade, not worn) of an item that stacks, in the bags the
* server sorts now (modules/ui/itemsort.canSort: Inventory, Satchel, Sack, Case, Wardrobes anywhere; the Mog Safe,
* Safe 2, Storage and Locker in the Mog House or while a moogle has the bag open). Temporary never.
*
* Merged with the game's own requests only, as Windower's Itemizer does it:
*   - into one bag, its home: each part stack elsewhere moved there whole (0x029 to a free slot: modules/ui/bagmove),
*     where a move can go (the Wardrobes take gear only);
*   - then the home bag's sort (0x03A: modules/ui/itemsort), which merges its part stacks; a bag the rest stay in
*     is sorted too when two or more are there.
* Nothing leaves the Inventory: its part stacks are merged there, and what's elsewhere comes to it. The home is the
* bag whose plan frees the most slots (then the Inventory, then the one with the most of it, then the game's order).
*
* One request at a time: each waits for the bags to show it (the game's inventory updates) before the next, and
* for bagmove.GAP / itemsort.COOLDOWN since the last; no answer in WAIT seconds stops it. Paused in an event or a
* trade, shop, synthesis, bazaar, auction or Delivery Box window; stopped out of the world or zoning. Nothing is
* ever dropped or sold, and only stacks are touched.
--]]

local M = {};

M.WAIT = 5.0;      -- seconds the bags have to show a request before it counts as refused
M.HOLD = 30.0;     -- seconds a pause may last before the job stops
M.FRESH = 0.5;     -- seconds find() keeps what it found
M.PAUSE_WINDOWS = { 'trade', 'ptrade', 'shop', 'guild', 'synth', 'bazaar', 'auction', 'delivery' };
M.ORDER = { 0, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16, 1, 9, 2, 4 };   -- the game's own bag order
M.WARDROBE = { [8] = true, [10] = true, [11] = true, [12] = true, [13] = true, [14] = true, [15] = true, [16] = true };

-- Seams (tests set these).
M.now = function () return os.clock(); end
M.items_of = function (bag) return require('modules.ui.game').bagItems(bag); end
M.bagSize = function (bag) return require('modules.ui.game').bagSize(bag); end
M.bagName = function (bag) return require('modules.ui.game').bagName(bag); end
M.worn = function () return require('modules.ui.game').equippedSet() or {}; end
M.canSort = function (bag) return require('modules.ui.itemsort').canSort(bag); end
M.sortWait = function () return require('modules.ui.itemsort').wait(); end
M.sort = function (bag) return require('modules.ui.itemsort').sort(bag); end
M.move = function (it, to) return require('modules.ui.bagmove').move(it, to); end
M.moveWait = function ()
    local mv = require('modules.ui.bagmove');
    return math.max(0, mv.GAP - (mv.now() - mv.last));
end
M.inWorld = function () return require('modules.ui.game').me() ~= nil; end
M.zoning = function () return require('modules.ui.itemsort').zoning(); end
M.trading = function () return require('modules.ui.itemsort').trading(); end
M.event = function ()
    local ok, r = pcall(function () return require('lib.gamestate').event(); end);
    return ok and r == true;
end
M.windowOpen = function (id) return require('modules.ui.itemsort').windowOpen(id); end

local RANK = {};
for i, b in ipairs(M.ORDER) do RANK[b] = i; end

local function maxOf(it)
    return it.res and tonumber(it.res.StackSize) or 1;
end

-- A part stack that may be merged: it stacks, isn't full, isn't locked or worn.
local function part(it, worn)
    local max = maxOf(it);
    return max > 1 and (it.count or 1) < max and (it.flags or 0) == 0 and not worn[(it.bag or 0) * 1000 + (it.index or 0)];
end

-- Whether a part stack may be moved into bag `to` (not counting how full it is). Never out of the Inventory: the
-- player didn't pick where it would go.
local function goesTo(it, to)
    if it.bag == to then return true; end
    if it.bag == 0 then return false; end
    if M.WARDROBE[to] and (not it.res or (it.res.Slots or 0) == 0) then return false; end
    return true;
end

-- Slots n stacks of total count c take, max a stack.
local function slotsFor(c, max) return math.ceil(c / max); end

---For one item's part stacks (parts: in the bags reachable now), the plan with home bag `home`: what moves there,
---and the slots it frees. free: bag -> free slots.
local function planFor(parts, home, free)
    local max = maxOf(parts[1]);
    local byBag, moves = {}, {};
    local homeN, homeC = 0, 0;
    for _, it in ipairs(parts) do
        if it.bag == home then
            homeN, homeC = homeN + 1, homeC + it.count;
        elseif goesTo(it, home) then
            moves[#moves + 1] = it;
            homeC = homeC + it.count;
        else
            local b = byBag[it.bag] or { n = 0, c = 0 };
            b.n, b.c = b.n + 1, b.c + it.count;
            byBag[it.bag] = b;
        end
    end
    -- a move needs a free slot there; the home's own part stacks merged first make one
    if #moves > 0 and (free[home] or 0) < 1 and homeN < 2 then
        for _, it in ipairs(moves) do
            local b = byBag[it.bag] or { n = 0, c = 0 };
            b.n, b.c = b.n + 1, b.c + it.count;
            byBag[it.bag] = b;
            homeC = homeC - it.count;
        end
        moves = {};
    end
    local after = (homeN + #moves) >= 2 and slotsFor(homeC, max) or (homeN + #moves);
    for _, b in pairs(byBag) do after = after + (b.n >= 2 and slotsFor(b.c, max) or b.n); end
    return #parts - after, moves, homeN, homeC;
end

---The split stacks now: { { id, name, max, parts = { items }, total, freed, home, bags = { bag, ... } } } (most
---freed first, then by name), and the slots merging them all frees.
function M.scan()
    local worn = M.worn();
    local byId, free, order = {}, {}, {};
    for _, bag in ipairs(M.ORDER) do
        local n, max = M.bagSize(bag);
        if (max or 0) > 0 and M.canSort(bag) then
            free[bag] = max - n;
            for _, it in ipairs(M.items_of(bag)) do
                if part(it, worn) then
                    local g = byId[it.id];
                    if not g then g = { id = it.id, name = it.name, max = maxOf(it), parts = {} }; byId[it.id] = g; order[#order + 1] = g; end
                    g.parts[#g.parts + 1] = it;
                end
            end
        end
    end
    local out, total = {}, 0;
    for _, g in ipairs(order) do
        if #g.parts >= 2 then
            local best, bestKey;
            local seen = {};
            for _, it in ipairs(g.parts) do
                if not seen[it.bag] then
                    seen[it.bag] = true;
                    local freed, _, homeN, homeC = planFor(g.parts, it.bag, free);
                    local key = { freed, it.bag == 0 and 1 or 0, homeN, homeC, -(RANK[it.bag] or 99) };
                    local better = not bestKey;
                    if bestKey then
                        for i = 1, 5 do
                            if key[i] ~= bestKey[i] then better = key[i] > bestKey[i]; break; end
                        end
                    end
                    if better then best, bestKey = it.bag, key; end
                end
            end
            if bestKey[1] >= 1 then
                g.home, g.freed = best, bestKey[1];
                g.total, g.bags = 0, {};
                local bs = {};
                for _, it in ipairs(g.parts) do
                    g.total = g.total + it.count;
                    if not bs[it.bag] then bs[it.bag] = true; g.bags[#g.bags + 1] = it.bag; end
                end
                out[#out + 1] = g;
                total = total + g.freed;
            end
        end
    end
    table.sort(out, function (a, b)
        if a.freed ~= b.freed then return a.freed > b.freed; end
        if (a.name or '') ~= (b.name or '') then return (a.name or '') < (b.name or ''); end
        return a.id < b.id;
    end);
    return out, total;
end

M.cache = nil;   -- { at, list, total, by = { [id] = group }, slot = { ['bag:index'] = group } }

---What scan() found, kept FRESH seconds (the bags are read once, not every frame).
function M.find()
    local t = M.now();
    local c = M.cache;
    if c and t - c.at < M.FRESH then return c.list, c.total, c; end
    local list, total = M.scan();
    c = { at = t, list = list, total = total, by = {}, slot = {} };
    for _, g in ipairs(list) do
        c.by[g.id] = g;
        for _, it in ipairs(g.parts) do c.slot[it.bag .. ':' .. it.index] = g; end
    end
    M.cache = c;
    return list, total, c;
end

---The split stack an item in a bag belongs to (nil: none).
function M.groupOf(it)
    if not it then return nil; end
    local _, _, c = M.find();
    return c.slot[(it.bag or 0) .. ':' .. (it.index or 0)];
end

-- ---------------------------------------------------------------- the job: one request at a time

M.job = nil;   -- { ids = { id, ... }, i, home, pending = { kind, bag, id, sig, at, from }, freedAt, done, note, ... }
M.note = nil;  -- the last job's end: { text, t, bad }

---Why the job waits now (nil: it may go), and whether it has to stop.
function M.hold()
    if not M.inWorld() then return 'Not in the world.', true; end
    if M.zoning() then return 'Zoning.', true; end
    if M.trading() then return 'trading'; end
    if M.event() then return 'an event'; end
    for _, id in ipairs(M.PAUSE_WINDOWS) do
        if M.windowOpen(id) then return id; end
    end
    return nil;
end

-- One item's part stacks in a bag now: the list, and a key naming them ('slotxcount,...').
local function partsIn(bag, id)
    local worn = M.worn();
    local list, t = {}, {};
    for _, it in ipairs(M.items_of(bag)) do
        if it.id == id and part(it, worn) then list[#list + 1] = it; t[#t + 1] = it.index .. 'x' .. it.count; end
    end
    table.sort(t);
    return list, table.concat(t, ',');
end

local function finish(text, bad)
    local job = M.job;
    M.job, M.cache = nil, nil;
    M.note = { text = text, t = M.now(), bad = bad == true };
    if job and job.onDone then pcall(job.onDone, M.note); end
end

---Starts merging the split stacks of ids (all found now when nil). True when started; else false and why.
function M.start(ids)
    if M.job then return false, 'Already stacking.'; end
    local why, stop = M.hold();
    if why and stop then return false, why; end
    if why then return false, 'Not now: ' .. why .. '.'; end
    M.cache = nil;
    local list, total, c = M.find();
    local todo, freed = {}, 0;
    if ids then
        for _, id in ipairs(ids) do
            local g = c.by[id];
            if g then todo[#todo + 1] = id; freed = freed + g.freed; end
        end
    else
        for _, g in ipairs(list) do todo[#todo + 1] = g.id; end
        freed = total;
    end
    if #todo == 0 then return false, 'Nothing to stack.'; end
    local mine = {};
    for _, id in ipairs(todo) do mine[id] = true; end
    local all, these = M.slotsUsed(mine);
    M.job = { ids = todo, mine = mine, all = ids == nil, i = 1, expect = freed, before = all, beforeMine = these,
        steps = 0, started = M.now(), skip = {} };
    M.note = nil;
    return true;
end

function M.stop(why)
    if M.job then finish(why or 'Stopped.', false); end
end

function M.busy() return M.job ~= nil; end

---Progress for the footer: items done, items in all.
function M.progress()
    local job = M.job;
    if not job then return nil; end
    return math.min(job.i, #job.ids), #job.ids;
end

---Slots in use in every bag, and those holding the items in mine ({ [id] = true }): counted from the items the
---bags show (the bags' own counts can trail them).
function M.slotsUsed(mine)
    local n, m = 0, 0;
    for _, bag in ipairs(M.ORDER) do
        local _, max = M.bagSize(bag);
        if (max or 0) > 0 then
            for _, it in ipairs(M.items_of(bag)) do
                n = n + 1;
                if mine and mine[it.id] then m = m + 1; end
            end
        end
    end
    return n, m;
end

-- The next request for the current item, or nil when it's done: { kind = 'move', it, to } or { kind = 'sort', bag }.
local function nextStep(job, id)
    if not job.home then
        M.cache = nil;
        local _, _, c = M.find();
        local g = c.by[id];
        if not g then return nil; end
        job.home = g.home;
    end
    local home = job.home;
    if not M.canSort(home) then return nil; end
    local inHome = partsIn(home, id);
    local n, max = M.bagSize(home);
    -- the part stacks elsewhere that can go home
    local others = {};
    for _, bag in ipairs(M.ORDER) do
        if bag ~= home then
            local nb, mb = M.bagSize(bag);
            if (mb or 0) > 0 and (nb or 0) > 0 and M.canSort(bag) then
                for _, it in ipairs((partsIn(bag, id))) do
                    if goesTo(it, home) and not job.skip[it.bag .. ':' .. it.index] then others[#others + 1] = it; end
                end
            end
        end
    end
    if #others > 0 and (max - n) >= 1 then return { kind = 'move', it = others[1], to = home }; end
    if #inHome >= 2 and not job.skip['sort:' .. home] then return { kind = 'sort', bag = home }; end
    -- (no room there and nothing there to merge first: what's elsewhere is merged where it is)
    -- what stays elsewhere (it can't go home): merged in its own bag
    for _, bag in ipairs(M.ORDER) do
        if bag ~= home and not job.skip['sort:' .. bag] then
            local _, mb = M.bagSize(bag);
            if (mb or 0) > 0 and M.canSort(bag) and #(partsIn(bag, id)) >= 2 then return { kind = 'sort', bag = bag }; end
        end
    end
    return nil;
end

local function nextItem(job)
    job.i, job.home, job.steps = job.i + 1, nil, 0;
    job.skip = {};
    M.cache = nil;
end

---Each frame: sends the next request once the last has shown in the bags.
function M.tick()
    local job = M.job;
    if not job then return; end
    local t = M.now();
    local why, stop = M.hold();
    if stop then finish('Stopped: ' .. why:gsub('%.$', ''):lower() .. '.', true); return; end
    if why then
        job.heldSince = job.heldSince or t;
        job.held = why;
        if t - job.heldSince > M.HOLD then finish('Stopped: ' .. why .. '.', true); end
        return;
    end
    job.heldSince, job.held = nil, nil;
    -- the last request: shown in the bags yet?
    local p = job.pending;
    if p then
        local shown;
        if p.kind == 'move' then
            local still = false;
            for _, it in ipairs(M.items_of(p.from.bag)) do
                if it.index == p.from.index and it.id == p.from.id and it.count == p.from.count then still = true; end
            end
            shown = not still;
        else
            local _, sig = partsIn(p.bag, p.id);
            shown = sig ~= p.sig;
        end
        if not shown then
            if t - p.at < M.WAIT then return; end
            if p.kind == 'move' then
                finish('No answer from the server.', true);
                return;
            end
            job.skip['sort:' .. p.bag] = true;   -- the server left them as they were
        end
        job.pending = nil;
        M.cache = nil;
    end
    while job.i <= #job.ids do
        local id = job.ids[job.i];
        local step = job.steps < 64 and nextStep(job, id) or nil;
        if not step then
            nextItem(job);
        else
            if step.kind == 'move' then
                if M.moveWait() > 0 or M.sortWait() > 0 then return; end   -- (a move right after a sort: the gap too)
                local it = step.it;
                local ok, err = M.move(it, step.to);
                if ok then
                    job.steps = job.steps + 1;
                    job.pending = { kind = 'move', from = { bag = it.bag, index = it.index, id = it.id, count = it.count }, at = t };
                    return;
                end
                if err == 'Wait a moment.' then return; end
                job.skip[it.bag .. ':' .. it.index] = true;   -- refused here: left where it is
            else
                if M.sortWait() > 0 or M.moveWait() > 0 then return; end
                local _, sig = partsIn(step.bag, id);
                local ok, err = M.sort(step.bag);
                if ok then
                    job.steps = job.steps + 1;
                    job.pending = { kind = 'sort', bag = step.bag, id = id, sig = sig, at = t };
                    return;
                end
                if err == 'Wait a moment.' then return; end
                job.skip['sort:' .. step.bag] = true;
            end
        end
    end
    local all, these = M.slotsUsed(job.mine);
    local freed = math.max(0, job.before - all);
    local own = math.max(0, job.beforeMine - these);
    if job.all then own = freed; end
    local more = math.max(0, freed - own);   -- (Stack on one item: its bag's sort merges the bag's other stacks too)
    local function slots(n) return ('%d slot%s'):format(n, n == 1 and '' or 's'); end
    if own > 0 and more > 0 then finish(('Stacked: %s freed, %s more by the bag\'s sort.'):format(slots(own), more));
    elseif own > 0 then finish('Stacked: ' .. slots(own) .. ' freed.');
    elseif more > 0 then finish(('Stacked: %s freed by the bag\'s sort.'):format(slots(more)));
    else finish('Nothing freed.', true); end
end

function M.reset()
    M.job, M.note, M.cache = nil, nil, nil;
end

return M;
