--[[
* XIHQ - the Auction House's Browse filters, apart from drawing them (modules/ui/windows/auction.lua draws):
*
*   level range     min and max (0: no bound), on the item's Level
*   job             gear your job can wear (job 0: your main job), or one picked
*   race            gear your race can wear
*   for sale only   singles or stacks listed
*   order           by a column: name, level, single, stack; desc flips it
*   all_cats        the search runs over every category already loaded, not only the one picked
*
* Level, job and race only judge gear (an item with equipment slots); the rest always passes them.
* From the item's resource (GetItemById): Level, ItemLevel, Jobs (bit n: job n), Races (bit n: race n,
* 1 Hume male .. 8 Galka; 0x1FE all), Slots.
*
* Kept in settings.ui.ah_filter. That is a T{} (Ashita's sugar table), whose metatable has min, max, sort,
* all and more as methods, so the keys here are named apart from those and only rawget looks for them.
--]]

local bit = require('bit');

local M = {};

M.DEFAULTS = { lv_min = 0, lv_max = 0, job_on = false, job_pick = 0, race_on = false, for_sale = false,
    order = 'name', desc = false, all_cats = false };
-- The columns to sort by, and which way a first click on each sorts: names A-Z, levels low first, most for sale first.
M.ORDERS = { name = false, level = false, single = true, stack = true };
M.MAX_LEVEL = 99;
M.ALL_RACES = 0x1FE;

-- The categories holding gear (item_basic.aH): weapons, armour, ammunition, fishing gear, grips.
M.GEAR_CATS = { [47] = true, [62] = true };
for c = 1, 26 do M.GEAR_CATS[c] = true; end

---Whether a category holds gear (its level and job filters apply).
function M.gearCat(cat) return M.GEAR_CATS[cat] == true; end

---The filters kept in settings (S: settings.ui), made and filled out with the defaults as needed.
function M.state(S)
    if not S then return nil; end
    local f = rawget(S, 'ah_filter');
    if type(f) ~= 'table' then f = {}; S.ah_filter = f; end
    for k, v in pairs(M.DEFAULTS) do
        local have = rawget(f, k);
        if type(have) ~= type(v) then rawset(f, k, v); end
    end
    if M.ORDERS[rawget(f, 'order')] == nil then rawset(f, 'order', 'name'); end
    return f;
end

---Back to the defaults.
function M.reset(f)
    for k, v in pairs(M.DEFAULTS) do rawset(f, k, v); end
end

---A column header clicked: that column, or the other way when it already is.
function M.setOrder(f, key)
    if M.ORDERS[key] == nil then return; end
    if rawget(f, 'order') == key then rawset(f, 'desc', not rawget(f, 'desc'));
    else rawset(f, 'order', key); rawset(f, 'desc', M.ORDERS[key]); end
end

---Whether every filter is at its default.
function M.isDefault(f)
    for k, v in pairs(M.DEFAULTS) do if rawget(f, k) ~= v then return false; end end
    return true;
end

---A level typed in a box: 1-99, or 0 for none.
function M.parseLevel(text)
    local n = tonumber(text);
    if not n or n < 1 then return 0; end
    return math.min(M.MAX_LEVEL, math.floor(n));
end

---Gear: an item that goes in an equipment slot.
function M.isGear(r)
    return r ~= nil and (r.Slots or 0) ~= 0;
end

---Whether a job (1-22) can wear it: Jobs 0 (none named) or unknown job passes.
function M.jobOk(mask, job)
    mask = mask or 0;
    if mask == 0 or not job or job < 1 then return true; end
    return bit.band(mask, bit.lshift(1, job)) ~= 0;
end

---Whether a race (1-8, as the entity's race) can wear it: Races 0 or all, or unknown race, passes.
function M.raceOk(mask, race)
    mask = mask or 0;
    if mask == 0 or bit.band(mask, M.ALL_RACES) == M.ALL_RACES or not race or race < 1 then return true; end
    return bit.band(mask, bit.lshift(1, race)) ~= 0;
end

---Whether a level is within min and max (0: no bound).
function M.levelOk(lv, min, max)
    lv = lv or 0;
    if (min or 0) > 0 and lv < min then return false; end
    if (max or 0) > 0 and lv > max then return false; end
    return true;
end

---Whether the level, job or race filters are in use.
function M.gearActive(f)
    return (f.lv_min or 0) > 0 or (f.lv_max or 0) > 0 or f.job_on == true or f.race_on == true;
end

---The job the job filter means (0: not known).
function M.jobOf(f, me)
    if f.job_pick and f.job_pick > 0 then return f.job_pick; end
    return me and me.job or 0;
end

---Whether an item's resource passes the level, job and race filters. me = { job, race }.
function M.passGear(f, r, me)
    if not M.isGear(r) then return true; end
    if not M.levelOk(r.Level, f.lv_min, f.lv_max) then return false; end
    if f.job_on and not M.jobOk(r.Jobs, M.jobOf(f, me)) then return false; end
    if f.race_on and not M.raceOk(r.Races, me and me.race) then return false; end
    return true;
end

local function byName(a, b)
    if a.name ~= b.name then return a.name < b.name; end
    return a.id < b.id;
end

-- each column's value; a tie goes by name (A-Z) whichever way the column runs
local KEY = {
    level = function (r) return r.level * 1000 + r.ilevel; end,
    single = function (r) return r.single; end,
    stack = function (r) return r.stacks and r.stack or -1; end,   -- not sold in stacks: after none for sale
};

---Sorts rows ({ id, name, level, ilevel, single, stack, stacks }) by a column of M.ORDERS (name when
---unknown), desc the other way.
function M.sort(rows, order, desc)
    local key = KEY[order];
    local cmp;
    if not key then
        cmp = desc and function (a, b) return byName(b, a); end or byName;
    else
        cmp = function (a, b)
            local x, y = key(a), key(b);
            if x ~= y then if desc then return x > y; end return x < y; end
            return byName(a, b);
        end;
    end
    table.sort(rows, cmp);
    return rows;
end

---The rows to show. o: sources = { { cat, items = { { id, single, stack, stacks } } } }, query (lower case
---or ''), f (the filters), me = { job, race }, res(id) the item's resource, name(id) its name.
---Returns { id, cat, name, level, ilevel, single, stack, stacks, gear }, sorted; an item once.
function M.rows(o)
    local f, q = o.f or M.DEFAULTS, o.query or '';
    local out, seen = {}, {};
    for _, src in ipairs(o.sources or {}) do
        for _, it in ipairs(src.items or {}) do
            if not seen[it.id] and (not f.for_sale or it.single + it.stack > 0) then
                local n = o.name(it.id);
                if q == '' or n:lower():find(q, 1, true) then
                    local r = o.res and o.res(it.id);
                    if M.passGear(f, r, o.me) then
                        seen[it.id] = true;
                        local gear = M.isGear(r);
                        out[#out + 1] = { id = it.id, cat = src.cat, name = n, single = it.single, stack = it.stack,
                            stacks = it.stacks ~= false, gear = gear,
                            level = gear and (r.Level or 0) or 0, ilevel = gear and (r.ItemLevel or 0) or 0 };
                    end
                end
            end
        end
    end
    return M.sort(out, f.order, f.desc);
end

---You, for the filters: { job (main job), race } (0 each when it can't be read).
function M.me()
    local out = { job = 0, race = 0 };
    pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        out.job = mm:GetPlayer():GetMainJob() or 0;
        local idx = mm:GetParty():GetMemberTargetIndex(0) or 0;
        if idx > 0 then out.race = mm:GetEntity():GetRace(idx) or 0; end
    end);
    return out;
end

return M;
