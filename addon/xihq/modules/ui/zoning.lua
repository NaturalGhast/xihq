--[[
* XIHQ - zone changes, from the server's packets: the UI fades out as you leave, stays away through the
* load, and fades back in once you're standing in the new zone. The chat stays. The zone's name shows over
* the loading screen from the moment the new zone is known (modules/ui/zonetitle).
*
*   0x05E out   walking into a zone line: its four-character id at 0x04 (lib/zonelines: where it leads);
*               "zm.." a Mog House door, "zmrq" its way out (0x17: 0 out into its own zone)
*   0x00B in    leaving the zone (the server's answer to a zone line, a warp, a logout)
*   0x00A in    the new zone: its id at 0x30 (u16), 1 at 0x80 in a Mog House
*
* Through a zone line the new zone is known at the zone-out, so its name comes in with the black screen;
* after a warp or a teleport, at the zone-in.
*
* In the new zone means the client draws you again (your entity's render flag 0x200, as XIUI reads it),
* having seen it gone first or after SETTLE seconds. It never stays hidden: a zone-out with no zone-in
* after OUT_TIMEOUT, or a zone-in that doesn't finish within LOAD_TIMEOUT, brings the UI back.
--]]

local M = {
    S        = nil,      -- ui settings: zone_fade, zone_title, zone_title_after
    state    = 'idle',   -- 'idle', 'out' (leaving), 'loading' (the new zone loading), 'in' (fading back in)
    alpha    = 1,        -- how much of the UI shows (0-1), with zone_fade on
    zone     = nil,      -- the zone we're in (nil: not known yet)
    mog      = false,    -- in a Mog House
    title    = nil,      -- the zone being loaded, to show: { zone, mog, place, at } (zonetitle takes it);
                         -- false: the one on screen goes
    heading  = nil,      -- the zone line just walked into: { zone (where it leads), mog, from, at }
    shown    = nil,      -- the name that went up at the zone-out: { zone, mog } (the zone-in keeps it)
    arrivedAt = nil,     -- when the last load ended (the title fades from then)
    away     = 0,        -- out of a game session (lib/session): 0 in one, 1 out, fading between
};

M.FADE_OUT     = 0.35;   -- seconds
M.FADE_IN      = 0.60;
M.SETTLE       = 3.0;    -- after a zone-in, a player still drawn counts as in after this long
M.MIN_LOAD     = 0.5;    -- and never sooner than this
M.OUT_TIMEOUT  = 30;     -- a zone-out with no zone-in: the UI comes back
M.STAY         = 8;      -- a zone-out with you drawn all along and no zone-in: not leaving after all
M.LOAD_TIMEOUT = 25;     -- a zone-in that never finishes: the UI comes back
M.HEADING_FOR  = 5;      -- a zone line walked into counts for the zone-out this long after

M.clock = function () return os.clock(); end

local session = require('lib.session');
local zonelines = require('lib.zonelines');

local function dlog(fmt, ...)
    local args = { ... };
    pcall(function () require('lib.debug').log(fmt, unpack(args)); end);
end
---Whether a game session is on (and why not): logged in, the server talking.
M.sessionOn = function () return session.active(); end

---Whether the player is drawn (true / false), or nil when it can't be told.
M.playerShown = function ()
    local ok, shown = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        local idx = mm:GetParty():GetMemberTargetIndex(0);
        if idx == nil or idx == 0 then return false; end
        local flags = mm:GetEntity():GetRenderFlags0(idx);
        return bit.band(flags or 0, 0x200) == 0x200;
    end);
    if not ok then return nil; end
    return shown;
end

local function setting(key, def)
    local v = M.S and rawget(M.S, key);
    if v == nil then return def; end
    return v;
end

---The zone the player is in now (nil when it can't be told).
M.currentZone = function ()
    local ok, z = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end);
    if ok and type(z) == 'number' and z > 0 then return z; end
    return M.zone;
end

-- Loaded in the middle of a session (a reload, an update, XIHQ first loaded in a Mog House): no zone-in has
-- been seen, so whether this is a Mog House is guessed once from what's around. A Mog House holds a Moogle a few
-- yalms off and only a handful of entities; a city, dozens or hundreds. The next zone-in replaces the guess.
M.GUESS_EVERY = 1;     -- seconds between tries while it can't tell yet
M.MOG_MOOGLE = 15;     -- yalms: the Moogle this near
M.MOG_SLOTS = 12;      -- named entities (you aside): a Mog House has no more than this

---What's around: how many named entities there are (you aside) and whether a Moogle is drawn near you;
---nil while the list is empty (still loading). A seam for tests.
M.around = function ()
    local mm = AshitaCore:GetMemoryManager();
    local ent = mm:GetEntity();
    local me = mm:GetParty():GetMemberTargetIndex(0);
    if not ent or not me or me == 0 then return nil; end
    local mx, my = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
    local named, moogle = 0, false;
    for i = 0, 0x8FF do
        if i ~= me then
            local n = ent:GetName(i);
            if n and n ~= '' then
                named = named + 1;
                if n == 'Moogle' and bit.band(ent:GetRenderFlags0(i) or 0, 0x200) ~= 0 then
                    local d = math.sqrt((ent:GetLocalPositionX(i) - mx) ^ 2 + (ent:GetLocalPositionY(i) - my) ^ 2);
                    if d <= M.MOG_MOOGLE then moogle = true; end
                end
            end
        end
    end
    if named == 0 then return nil; end
    return named, moogle;
end

---Whether the zone has a Mog House (a "zm.." line: lib/zonelines).
function M.hasMogHouse(zone)
    local t = zonelines.TO[tonumber(zone) or -1];
    if not t then return false; end
    for line in pairs(t) do if line:match('^zm') then return true; end end
    return false;
end

---The guess, once a session is on and you're drawn with no zone-in seen since loading.
function M.guess(t)
    t = t or M.clock();
    if M.zone ~= nil or M.state ~= 'idle' then return; end
    if M.guessAt and t - M.guessAt < M.GUESS_EVERY then return; end
    M.guessAt = t;
    local okS, on = pcall(M.sessionOn);
    if not okS or not on or M.playerShown() ~= true then return; end
    local zone = M.currentZone();
    if not zone then return; end
    local okA, named, moogle = pcall(M.around);
    if not okA or named == nil then return; end
    local mog = moogle == true and named <= M.MOG_SLOTS and M.hasMogHouse(zone);
    M.zone, M.mog = zone, mog;
    dlog('zone: loaded in zone %d with no zone-in: %s (%d named around, %s)', zone, mog and 'a Mog House' or 'not a Mog House',
        named, moogle and 'a Moogle near' or 'no Moogle near');
end

---Fading on (settings.ui.zone_fade).
function M.fadeOn() return setting('zone_fade', true) ~= false; end

local function u16(s, at)
    local a, b = s:byte(at + 1, at + 2);
    if not a or not b then return nil; end
    return a + b * 256;
end

-- ---------------------------------------------------------------- what happens

---Walked into a zone line (line: its four-character id; exit: byte 0x17, the way out of a Mog House):
---where it leads, for the zone-out.
function M.heads(line, t, exit)
    t = t or M.clock();
    local from = M.currentZone();
    local to = zonelines.to(from, line) or zonelines.to(from, line:reverse());
    local mog = false;
    if line == 'zmrq' or line == 'qrmz' then
        -- out of the Mog House: 0 is out into its own zone; another area isn't known until the zone-in
        if exit == 0 then to = from; end
    elseif to ~= nil and to == from and (line:match('^zm') or line:match('mz$')) then
        mog = true;   -- a Mog House door
    end
    if to then M.heading = { zone = to, mog = mog, from = from, at = t };
    else M.heading = nil; end
    dlog('zone line "%s" (exit %s) in %s: %s', line, tostring(exit), tostring(from),
        to and (tostring(to) .. (mog and ', Mog House' or '')) or 'not known');
end

---Leaving the zone: the UI fades out. Through a zone line, the new zone's name goes up now.
function M.zoneOut(t)
    t = t or M.clock();
    if M.state == 'out' or M.state == 'loading' then return; end
    M.state, M.outAt, M.from, M.outGone = 'out', t, M.alpha, false;
    local h = M.heading;
    M.heading = nil;
    if h and t - h.at >= 0 and t - h.at <= M.HEADING_FOR then
        M.title = { zone = h.zone, mog = h.mog, place = h.mog and 'Mog House' or nil, at = t };
        M.shown = { zone = h.zone, mog = h.mog };
        dlog('zone out: the name up (%d%s)', h.zone, h.mog and ', Mog House' or '');
    else
        M.title, M.shown = false, nil;
        dlog('zone out: the new zone not known yet');
    end
end

---The new zone came (zone: its id; mog: in a Mog House). The UI stays away until the player is in it; the
---zone's name shows now, over the loading screen.
function M.zoneIn(zone, mog, t)
    t = t or M.clock();
    mog = mog == true;
    M.state, M.inAt, M.sawGone = 'loading', t, false;
    M.pending = { zone = zone, mog = mog };
    -- the name already up since the zone-out: it stays
    local kept = M.shown ~= nil and M.shown.zone == zone and M.shown.mog == mog;
    M.shown = nil;
    dlog('zone in: %s%s%s', tostring(zone), mog and ', Mog House' or '', kept and ' (its name already up)' or '');
    if zone ~= nil and not kept then
        M.title = { zone = zone, mog = mog, place = mog and 'Mog House' or nil, at = t };
    end
end

---In the new zone: the UI fades back in (and the title fades out, zonetitle).
function M.arrive(t, why)
    t = t or M.clock();
    local p = M.pending or {};
    M.pending = nil;
    M.state, M.fadeAt, M.why, M.arrivedAt = 'in', t, why, t;
    if p.zone ~= nil then M.zone, M.mog = p.zone, p.mog; end
end

-- Out of a game session the UI fades out as for a zone change (at once with zone_fade off), and back
-- once in one again.
local function tickAway(t)
    local on, why = M.sessionOn();
    if not on and why ~= M.wasWhy then
        M.wasWhy = why;
        if M.wasOn == false then dlog('session: off (%s)', tostring(why)); end
    end
    -- a logout's 0x00B: at the title nothing is loading (the session rule keeps the UI away)
    if M.state == 'out' and session.atTitle() then
        M.state, M.alpha, M.pending, M.why = 'idle', 1, nil, 'logged out';
    end
    if on ~= M.wasOn then
        M.wasOn = on;
        if on then M.wasWhy = nil; end
        pcall(function ()
            require('lib.debug').log('session: %s', on and 'on' or ('off (' .. tostring(why) .. ')'));
        end);
    end
    -- debugging: the game's menu with the focus as it changes (its error and logout dialogs among them)
    pcall(function ()
        local debug = require('lib.debug');
        if not debug.on then return; end
        local m = require('lib.gamestate').menu();
        if m ~= M.lastMenu then M.lastMenu = m; debug.log('session: game menu "%s"', m); end
    end);
    local dt = math.max(0, math.min(0.25, t - (M.awayT or t)));
    M.awayT = t;
    if not M.fadeOn() then M.away = on and 0 or 1; return; end
    if on then M.away = math.max(0, M.away - dt / M.FADE_IN);
    else M.away = math.min(1, M.away + dt / M.FADE_OUT); end
end

---Each frame: moves the fade along. Returns the UI's strength now (0-1).
function M.tick(t)
    t = t or M.clock();
    tickAway(t);
    if M.zone == nil and M.state == 'idle' then pcall(M.guess, t); end
    if M.state == 'out' then
        local k = M.FADE_OUT > 0 and (t - M.outAt) / M.FADE_OUT + 1e-9 or 1;
        M.alpha = k >= 1 and 0 or math.max(0, (M.from or 1) * (1 - k));
        -- a real zone change takes you off the screen; drawn the whole time, you never left
        local shown = M.playerShown();
        if shown == false then M.outGone = true; end
        if t - M.outAt >= M.OUT_TIMEOUT then
            M.pending, M.title, M.shown = nil, false, nil;
            M.state, M.fadeAt, M.why, M.arrivedAt = 'in', t, 'no zone-in came', t;
        elseif not M.outGone and shown == true and t - M.outAt >= M.STAY then
            M.pending, M.title, M.shown = nil, false, nil;
            M.state, M.fadeAt, M.why, M.arrivedAt = 'in', t, 'still in the world', t;
        end
    elseif M.state == 'loading' then
        M.alpha = 0;
        local since = t - M.inAt;
        local shown = M.playerShown();
        if shown == false then M.sawGone = true; end
        if since >= M.LOAD_TIMEOUT then
            M.arrive(t, 'timed out');
        elseif since >= M.MIN_LOAD and ((shown == true and (M.sawGone or since >= M.SETTLE))
                or (shown == nil and since >= M.SETTLE)) then
            M.arrive(t, 'in');
        end
    end
    if M.state == 'in' then
        local k = M.FADE_IN > 0 and (t - M.fadeAt) / M.FADE_IN + 1e-9 or 1;
        M.alpha = math.min(1, k);
        if k >= 1 then M.state, M.alpha = 'idle', 1; end
    end
    return M.strength();
end

---How much of the UI shows now (with zone_fade off: 1, or 0 out of a session).
function M.strength()
    local a = M.fadeOn() and M.alpha or 1;
    return a * (1 - (M.away or 0));
end

---How far into a load the screen is (0-1, whatever zone_fade says).
function M.loading()
    if M.state == 'idle' then return 0; end
    return 1 - (M.alpha or 1);
end

---True while the UI is all the way out (nothing of it to draw).
function M.hidden()
    return M.strength() <= 0.01;
end

---True from leaving a zone until standing in the next.
function M.zoning()
    return M.state == 'out' or M.state == 'loading';
end

---True while between zones, not at the title screen (a logout's 0x00B isn't a zone change).
function M.betweenZones()
    return M.zoning() and not session.atTitle();
end

function M.packet_out(e)
    if e.id == 0x05E then
        local s = e.data;
        if type(s) == 'string' and #s >= 8 then
            local hex = {};
            for k = 1, math.min(#s, 0x20) do hex[k] = ('%02X'):format(s:byte(k)); end
            dlog('zone line: 0x05E out (%d bytes): %s', #s, table.concat(hex, ' '));
            M.heads(s:sub(5, 8), nil, s:byte(0x17 + 1));
        end
    end
end

function M.packet_in(e)
    if e.id == 0x00B then
        M.zoneOut();
    elseif e.id == 0x00A then
        local s = e.data;
        local zone = type(s) == 'string' and u16(s, 0x30) or nil;
        local mog = type(s) == 'string' and #s > 0x80 and s:byte(0x80 + 1) == 1;
        M.zoneIn(zone, mog);
    end
end

---Everything back now (/xihq ui on): a fade left waiting for a zone-in that never came, or a session
---counted lost. Out of a session for real (the title screen), it goes again by itself.
function M.comeBack(t)
    t = t or M.clock();
    session.reset();
    M.pending = nil;
    if M.state ~= 'idle' then M.state, M.fadeAt, M.why, M.arrivedAt = 'in', t, 'asked back', t; end
    M.away = 0;
end

---Back to the start (tests, unload).
function M.reset()
    M.state, M.alpha, M.zone, M.mog, M.title, M.pending, M.arrivedAt = 'idle', 1, nil, false, nil, nil, nil;
    M.guessAt = nil;
    M.heading, M.shown = nil, nil;
    M.away, M.awayT, M.wasOn, M.wasWhy = 0, nil, nil, nil;
end

return M;
