--[[
* XIHQ - Records of Eminence: the objectives you have set, their progress, and the ones you've completed.
*
* The server sends them (layouts as LandSandBoat and Windower's roe add-on have them):
*   0x111  the objectives set: from 0x04, u32 each, id in bits 0-11 and progress in bits 12-31 (id 0: none).
*          The first 30 are yours; one further on (retail: at 0x100) is the limited-time challenge, not one of
*          the 30, and not cancelled.
*   0x112  the completed ones: 128 bytes of bits from 0x04 (bit n = objective part * 1024 + n), the part at 0x84.
*   0x110  your Sparks: u32 at 0x04.
* It sends 0x111 and 0x112 as you log in and 0x111 again as progress changes. The last of each is kept in the
* settings, so the window has them after a reload.
*
* Setting and cancelling an objective are what the game's menu sends: 0x10C (start, u16 id at 0x04) and 0x10D
* (cancel, u32 id at 0x04). The server answers with a new 0x111.
*
* Names, text, rewards and categories: lib/roedata (the client's files).
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = { S = nil, saved = nil };

M.MAX_SET = 30;          -- objectives set at once (the game's limit)
M.PARTS = 4;             -- 0x112 parts (1024 objectives each)

-- ---------------------------------------------------------------- saved state

local function R()
    local S = M.S;
    if not S then M.mem = M.mem or {}; return M.mem; end
    local r = rawget(S, 'roe');
    if type(r) ~= 'table' then r = {}; S.roe = r; end
    if type(rawget(r, 'done')) ~= 'table' then r.done = {}; end
    if type(rawget(r, 'track')) ~= 'table' then r.track = {}; end
    return r;
end
M.R = R;

local dirtyAt;
M.rev = 0;   -- counts changes: what's built from them (the window's lists, the Duty Tracker) is built again
local function changed()
    dirtyAt = dirtyAt or os.clock();
    M.rev = M.rev + 1;
    M.cacheSet, M.cacheDone = nil, nil;
end
M.changed = changed;

---Saves a moment after the last change (a log-in brings a burst).
function M.tick()
    if dirtyAt and os.clock() - dirtyAt > 1.5 then
        dirtyAt = nil;
        if M.saved then M.saved(); end
    end
end

local function hex(s) return (s:gsub('.', function (c) return ('%02X'):format(c:byte()); end)); end
local function unhex(h)
    return (tostring(h or ''):gsub('%x%x', function (b) return string.char(tonumber(b, 16)); end));
end

-- ---------------------------------------------------------------- packets

---packet_in: keeps what the server sends of your records.
function M.packet_in(e)
    local d = e.data;
    if not d then return; end
    local r = R();
    if e.id == 0x111 and #d >= 0x08 then
        local h = hex(d:sub(0x05));
        if r.set ~= h then r.set = h; changed(); end
        if debug.on then debug.log('roe: set %s', h); end
    elseif e.id == 0x112 and #d >= 0x85 then
        local part = d:byte(0x85);
        if part < M.PARTS then
            local h = hex(d:sub(0x05, 0x84));
            local k = tostring(part);
            if rawget(r.done, k) ~= h then r.done[k] = h; changed(); end
            if debug.on then debug.log('roe: completed part %d', part); end
        end
    elseif e.id == 0x110 and #d >= 0x08 then
        local v = pkt.r32(d, 0x04);
        if r.sparks ~= v then r.sparks = v; changed(); end
    end
end

---The objectives set, in the server's order: { { id, progress } }.
function M.set()
    if M.cacheSet then return M.cacheSet; end
    local out = {};
    local s = unhex(rawget(R(), 'set'));
    for o = 0, #s - 4, 4 do
        local v = pkt.r32(s, o);
        local id = v % 4096;
        if id ~= 0 then out[#out + 1] = { id = id, progress = math.floor(v / 4096), timed = o / 4 >= M.MAX_SET }; end
    end
    M.cacheSet = out;
    return out;
end

---How many of your 30 are set (the limited-time challenge not counted).
function M.setCount()
    local n = 0;
    for _, it in ipairs(M.set()) do if not it.timed then n = n + 1; end end
    return n;
end

---Whether the objective set is the limited-time challenge.
function M.isTimed(id)
    for _, it in ipairs(M.set()) do if it.id == id then return it.timed == true; end end
    return false;
end

---Whether the server has sent the objectives set (since this character's records were first kept).
function M.known() return rawget(R(), 'set') ~= nil; end

---An objective set: its progress, or nil when it isn't set.
function M.progress(id)
    for _, it in ipairs(M.set()) do if it.id == id then return it.progress; end end
    return nil;
end

---The completed objectives, as a set (id -> true).
function M.done()
    if M.cacheDone then return M.cacheDone; end
    local out = {};
    for part = 0, M.PARTS - 1 do
        local s = unhex(rawget(R().done, tostring(part)));
        for i = 1, #s do
            local b = s:byte(i);
            if b ~= 0 then
                for b0 = 0, 7 do
                    if bit.band(b, bit.lshift(1, b0)) ~= 0 then out[part * 1024 + (i - 1) * 8 + b0] = true; end
                end
            end
        end
    end
    M.cacheDone = out;
    return out;
end
function M.isDone(id) return M.done()[id] == true; end
function M.doneKnown() return next(R().done) ~= nil; end

---Your Sparks as the server last said (0x110), or nil.
function M.sparks() return rawget(R(), 'sparks'); end

-- ---------------------------------------------------------------- with the client's text

M.data = require('lib.roedata');

---An objective as the windows show it: { id, name, text, goal, sparks, exp, accolades, repeats, progress
---(nil: not set), done }. Unnamed ones (no file, or not in it) are "Objective <id>".
function M.info(id)
    local o = M.data.objective(id);
    local it = { id = id, name = o and o.name or ('Objective %d'):format(id), text = o and o.text or '',
                 goal = o and o.goal or 0, sparks = o and o.sparks or 0, exp = o and o.exp or 0,
                 accolades = o and o.accolades or 0, repeats = o and o.repeats or false, known = o ~= nil };
    it.progress = M.progress(id);
    it.done = M.isDone(id);
    return it;
end

---Whether an objective is open to you: nothing needed first, or that one complete (or not known yet).
function M.open(req)
    if not req then return true; end
    if not M.doneKnown() then return true; end
    return M.isDone(req);
end

---The objectives set, named, in the server's order.
function M.setList()
    local out = {};
    for _, it in ipairs(M.set()) do
        local i = M.info(it.id);
        i.timed = it.timed;
        out[#out + 1] = i;
    end
    return out;
end

---A sub-category's objectives that are open to you, named: { info }. done: complete ones too.
function M.listOf(sub, withDone)
    local out = {};
    for _, k in ipairs(sub and sub.objectives or {}) do
        if M.open(k.req) then
            local i = M.info(k.id);
            if withDone or not i.done or i.repeats or i.progress then out[#out + 1] = i; end
        end
    end
    return out;
end

---How many of a sub-category's objectives you've completed, of those listed: done, total.
function M.countOf(sub)
    local d, n = 0, 0;
    for _, k in ipairs(sub and sub.objectives or {}) do
        if M.open(k.req) then
            n = n + 1;
            if M.isDone(k.id) then d = d + 1; end
        end
    end
    return d, n;
end

-- ---------------------------------------------------------------- tracking (the Duty Tracker)

---Whether an objective set is shown in the Duty Tracker. All set ones are, until you untrack one.
function M.tracked(id) return rawget(R().track, tostring(id)) ~= false; end
function M.setTracked(id, on)
    if on == false then R().track[tostring(id)] = false; else R().track[tostring(id)] = nil; end
    changed();
end

-- ---------------------------------------------------------------- setting and cancelling

M.lastSend = -100;
M.GAP = 0.5;   -- seconds between requests (a double click sends one)

local function send(id, oid, what)
    if os.clock() - M.lastSend < M.GAP then return false; end
    if type(oid) ~= 'number' or oid < 1 or oid > 4095 then return false; end
    M.lastSend = os.clock();
    local t = pkt.new(id, 8);
    if id == 0x10C then pkt.u16(t, 4, oid); else pkt.u32(t, 4, oid); end
    return pkt.send(id, t, what);
end

---Whether you can set this objective now: not set, room left. (The server has the last word: a completed
---one that doesn't repeat, or one not open to you, it refuses.)
function M.canSet(id)
    if M.progress(id) then return false, 'Already set.'; end
    if M.setCount() >= M.MAX_SET then return false, 'No room: 30 set.'; end
    return true;
end

---Sets an objective (as the game's menu does).
function M.start(id)
    if not M.canSet(id) then return false; end
    return send(0x10C, id, 'roe start ' .. tostring(id));
end

---Cancels an objective set (as the game's menu does).
function M.cancel(id)
    if not M.progress(id) or M.isTimed(id) then return false; end
    return send(0x10D, id, 'roe cancel ' .. tostring(id));
end

return M;
