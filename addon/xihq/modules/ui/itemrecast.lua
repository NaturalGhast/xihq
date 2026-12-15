--[[
* XIHQ - the timers of gear you use (Warp Ring, Dim. rings, Capacity and Trizek rings, Reraise earrings...): its
* charges left, when it can be used again, and how long after putting it on it can be used. Read from the item's
* extra data as the game keeps it (Ashita's ffxi.itemdata reads it the same way, parse_timer_info):
*   byte 0       1 for an item with a timer
*   byte 1       charges left (the resource's MaxCharges 255: no limit)
*   bytes 2-3    flags
*   bytes 4-7    next use: a time in the game's clock, seconds since 2002-01-01 00:00 JST (Unix less 1009810800)
*   bytes 8-11   ready after being put on: the same clock (only counts while worn; off, the wait is the
*                resource's CastDelay from when it goes on)
* Read again only when the bags change (the item packets) and every so often; between, a timer is a time on
* os.clock, so drawing it costs a subtraction.
--]]

local debug = require('lib.debug');

local M = {};

M.EPOCH = 1009810800;            -- the game's clock is the Unix one less this
M.MOST = 3 * 86400;              -- longer than this is not a real wait (a time from before, read wrong)
M.EVERY = 10;                    -- seconds between reads with no packet to say the bags changed
M.AFTER = { 0.15, 1.5 };         -- reads after an item packet (the game takes it in after we see it)
M.PACKETS = { [0x00A] = true, [0x01D] = true, [0x01E] = true, [0x01F] = true, [0x020] = true, [0x050] = true,
    [0x116] = true, [0x117] = true };
M.BAGS = { 0, 8, 10, 11, 12, 13, 14, 15, 16 };   -- the bags gear is worn from

-- Seams (tests set them).
M.clock = os.clock;
M.nowSecs = function () return os.time(); end   -- Unix seconds (os.time is UTC-based on Windows and Wine)

-- ---------------------------------------------------------------- reading

local function byteAt(x, i)
    if type(x) == 'string' then return x:byte(i + 1) or 0; end
    local ok, v = pcall(function () return x[i]; end);
    return (ok and tonumber(v)) or 0;
end
local function u32(x, i)
    return byteAt(x, i) + byteAt(x, i + 1) * 0x100 + byteAt(x, i + 2) * 0x10000 + byteAt(x, i + 3) * 0x1000000;
end

---An item's timer data from its extra data (a string, or the game's byte array from 0): { charges, flags, nextUse,
---ready } (the two times on the game's clock), or nil when it has none.
function M.decode(extra)
    if not extra or byteAt(extra, 0) ~= 1 then return nil; end
    return { charges = byteAt(extra, 1), flags = byteAt(extra, 2) + byteAt(extra, 3) * 0x100,
        nextUse = u32(extra, 4), ready = u32(extra, 8) };
end

-- The game's own reckoning of how far off a time is (Ashita's ffxi.time: the game's ntGameTimeDiff), tried once.
local timelib;
local function gameDiff(t)
    if timelib == nil then
        local ok, lib = pcall(require, 'ffxi.time');
        timelib = (ok and type(lib) == 'table' and lib.game_time_diff) and lib or false;
        if not timelib then debug.log('itemrecast: no ffxi.time; timers by the PC clock'); end
    end
    if not timelib then return nil; end
    local ok, d = pcall(timelib.game_time_diff, t);
    return ok and tonumber(d) or nil;
end
M.gameDiff = gameDiff;

---Seconds until a time on the game's clock (0 once past; 0 for none or nonsense).
function M.until_(t)
    if not t or t == 0 then return 0; end
    local d = M.gameDiff(t);
    if d and d >= 0 and d <= M.MOST then return d; end
    -- (no game reckoning, or what it gave can't be a wait: the clock here)
    local left = t - (M.nowSecs() - M.EPOCH);
    if left <= 0 or left > M.MOST then return 0; end
    return left;
end

---What the timer data says now. info: M.decode's; r: the item's resource; worn: on you. Returns { charges, max
---(nil: no limit), left (seconds until it can be used: the longer of the two waits), reuse (seconds), equip
---(seconds after it's put on: counting while worn, the whole delay while not), state }: state is 'ready', 'reuse'
---(waiting to be used again), 'equip' (just put on, or not on: the wait after putting it on), or 'empty'.
function M.state(info, r, worn)
    if not info then return nil; end
    local max = r and (r.MaxCharges or 0) or 0;
    local out = { charges = info.charges, max = (max > 0 and max < 255) and max or nil };
    out.reuse = M.until_(info.nextUse);
    local delay = r and (r.CastDelay or 0) or 0;
    if worn then out.equip = M.until_(info.ready); else out.equip = delay; end
    if out.max and out.charges == 0 then
        out.state, out.left, out.reuse = 'empty', 0, 0;
        return out;
    end
    out.left = math.max(out.reuse, worn and out.equip or 0);
    if out.left > 0 then out.state = out.reuse >= out.equip and 'reuse' or 'equip';
    elseif not worn and delay > 0 then out.state = 'equip';
    else out.state = 'ready'; end
    return out;
end

-- ---------------------------------------------------------------- kept

-- [bag * 1000 + index] = { id, bag, index, worn, charges, max, state, reuseAt, equipAt, reuseTotal, equipTotal }
-- (the times on M.clock); byId[id] = { entries }.
M.kept, M.byId, M.byName = {}, {}, {};
M.readAt, M.due = nil, {};

local function game() return require('modules.ui.game'); end

---Gear with a timer that you carry: every bag you wear from, read now.
function M.read()
    local g = game();
    local okI, inv = pcall(function () return AshitaCore:GetMemoryManager():GetInventory(); end);
    local now = M.clock();
    M.readAt = now;
    if not okI or not inv then return; end
    local okW, wornSet = pcall(g.equippedSet);
    wornSet = okW and wornSet or {};
    local kept, byId, byName = {}, {}, {};
    for _, bag in ipairs(M.BAGS) do
        local okM, max = pcall(inv.GetContainerCountMax, inv, bag);
        for i = 1, (okM and max or 0) do
            local it = inv:GetContainerItem(bag, i);
            local id = it and it.Id;
            if id and id ~= 0 and id ~= 65535 then
                local r = g.itemRes(id);
                if g.charged(r) then
                    local info = M.decode(it.Extra);
                    local worn = wornSet[bag * 1000 + i] ~= nil;
                    local st = M.state(info, r, worn);
                    if st then
                        local e = { id = id, bag = bag, index = i, worn = worn, charges = st.charges, max = st.max,
                            empty = st.state == 'empty', reuseAt = now + st.reuse,
                            equipAt = worn and (now + st.equip) or nil, delay = r.CastDelay or 0,
                            reuseTotal = r.RecastDelay or 0, equipTotal = r.CastDelay or 0 };
                        kept[bag * 1000 + i] = e;
                        byId[id] = byId[id] or {};
                        table.insert(byId[id], e);
                        local name = g.itemName(id);
                        if name ~= '' then byName[name:lower()] = id; end
                    end
                end
            end
        end
    end
    M.kept, M.byId, M.byName = kept, byId, byName;
end

---Reads again when due: a packet said the bags changed, or it's been a while.
function M.fresh()
    local now = M.clock();
    local go = M.readAt == nil or now - M.readAt >= M.EVERY or now < M.readAt;
    if not go then
        for k, at in pairs(M.due) do
            if now >= at then go = true; M.due[k] = nil; end
        end
    end
    if go then
        local ok, err = pcall(M.read);
        if not ok then
            M.readAt = now;
            if not M.warned then M.warned = true; debug.log('itemrecast: %s', tostring(err)); end
        end
    end
end

---Items coming or changing (or a zone in): read again shortly.
function M.packet_in(e)
    if not e or not M.PACKETS[e.id] then return; end
    local now = M.clock();
    for k, d in ipairs(M.AFTER) do M.due[k] = now + d; end
end
---You put something on or took it off: read again shortly.
M.packet_out = function (e) if e and e.id == 0x050 then M.packet_in({ id = 0x050 }); end end

-- ---------------------------------------------------------------- now

---What a kept entry says now: { state, left, reuse, equip, charges, max, worn, total (the full wait of the
---one counting, for a sweep) }.
function M.now(e)
    if not e then return nil; end
    local t = M.clock();
    local reuse = math.max(0, e.reuseAt - t);
    local out = { charges = e.charges, max = e.max, worn = e.worn, reuse = reuse };
    if e.empty then out.state, out.left = 'empty', 0; return out; end
    out.equip = e.worn and math.max(0, (e.equipAt or 0) - t) or e.delay;
    out.left = math.max(reuse, e.worn and out.equip or 0);
    if out.left > 0 then
        if reuse >= (e.worn and out.equip or 0) then out.state, out.total = 'reuse', e.reuseTotal;
        else out.state, out.total = 'equip', e.equipTotal; end
    elseif not e.worn and e.delay > 0 then out.state = 'equip';
    else out.state = 'ready'; end
    return out;
end

---The copy of an item that matters: the one worn, else the one ready soonest (with charges).
function M.best(id)
    M.fresh();
    local list = M.byId[id];
    if not list then return nil; end
    local best, bl;
    for _, e in ipairs(list) do
        if e.worn then return e; end
        local l = e.empty and math.huge or math.max(0, e.reuseAt - M.clock());
        if not best or l < bl then best, bl = e, l; end
    end
    return best;
end

---The kept entry at a place in a bag (nil: none there, or no timer).
function M.at(bag, index)
    if not bag or not index then return nil; end
    M.fresh();
    return M.kept[bag * 1000 + index];
end

---Seconds until gear (by id) can be used: worn, the longer of its waits; not worn, its reuse only (putting it
---on starts the other). 0: ready, or not gear with a timer.
function M.left(id)
    local s = M.now(M.best(id));
    if not s then return 0; end
    if s.state == 'reuse' or (s.state == 'equip' and s.worn) then return s.left, s.total; end
    return 0;
end

---True when every copy of gear (by id) has no charges left.
function M.empty(id)
    local e = M.best(id);
    return e ~= nil and e.empty == true;
end

---Gear with a timer by its name (as /item names it): its id, or nil.
function M.idByName(name)
    if not name then return nil; end
    M.fresh();
    return M.byName[tostring(name):lower()];
end

-- ---------------------------------------------------------------- said

---Seconds as a recast: 42, 1:05, 1:02:05 (as widgets.fmtTime; here so this needs no ImGui).
local function fmt(t)
    if t >= 3600 then return ('%d:%02d:%02d'):format(math.floor(t / 3600), math.floor(t % 3600 / 60), math.floor(t % 60)); end
    if t >= 60 then return ('%d:%02d'):format(math.floor(t / 60), math.floor(t % 60)); end
    return ('%.0f'):format(math.ceil(t));
end
M.fmt = fmt;

---The words for a state: (a line, its kind: 'good' | 'wait' | 'bad').
function M.words(s)
    if not s then return nil; end
    if s.state == 'empty' then return 'No charges left', 'bad'; end
    if s.state == 'reuse' then return 'Next use ' .. fmt(s.left), 'wait'; end
    if s.state == 'equip' then
        if s.worn then return 'Equipped: ready in ' .. fmt(s.left), 'wait'; end
        return 'Ready ' .. fmt(s.equip) .. ' after equipping', 'wait';
    end
    return 'Ready', 'good';
end

---Charges as shown: 'Charges 3/10' (nil when there's no limit).
function M.chargesText(s)
    if not s or not s.max then return nil; end
    return ('Charges %d/%d'):format(s.charges or 0, s.max);
end

---A length of time as a limit is said: '20h', '15min', '1h 30min', '10s' ('' for none).
function M.span(t)
    t = math.floor((t or 0) + 0.5);
    if t <= 0 then return ''; end
    local h, m, s = math.floor(t / 3600), math.floor(t % 3600 / 60), t % 60;
    local out = {};
    if h > 0 then out[#out + 1] = h .. 'h'; end
    if m > 0 then out[#out + 1] = m .. 'min'; end
    if s > 0 and h == 0 then out[#out + 1] = s .. 's'; end
    return table.concat(out, ' ');
end

---What gear with a timer is, from its resource: 'Reuse 20h', 'Equip wait 10s' (nil for none), and its charge
---limit (nil: none).
function M.limits(r)
    if not r then return nil, nil, nil; end
    local reuse, equip = M.span(r.RecastDelay), M.span(r.CastDelay);
    local max = r.MaxCharges or 0;
    return reuse ~= '' and ('Reuse ' .. reuse) or nil, equip ~= '' and ('Equip wait ' .. equip) or nil,
        (max > 0 and max < 255) and max or nil;
end

---A short note for a list row: '12:34', 'Ready', 'No charges' (nil: nothing to say).
function M.note(id)
    local s = M.now(M.best(id));
    if not s then return nil; end
    if s.state == 'empty' then return 'No charges'; end
    if s.left > 0 then   -- ('7s', not a bare 7: the list's other notes are counts)
        local t = fmt(s.left);
        return s.left < 60 and (t .. 's') or t;
    end
    return 'Ready';
end

---Forgets what was read (tests).
function M.reset()
    M.kept, M.byId, M.byName, M.readAt, M.due, M.warned = {}, {}, {}, nil, {}, nil;
end

return M;
