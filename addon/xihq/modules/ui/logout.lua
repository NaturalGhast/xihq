--[[
* XIHQ - logging out and leaving the game, as FFXIV asks it: a box asks first (Log Out, Exit Game from the
* System menu), then shows the game's own 30 seconds running down, N/30, until you're gone. Cancel (or the
* box's X, or Esc) stops it; the game stopping it another way (you moved, got hit) closes the box.
*
* The game's own logout, followed, not timed by XIHQ:
*   /logout, /shutdown        the client asks the server (0x0E7); the server sits you down to heal and starts
*                             its timer (LandSandBoat's LEAVEGAME status, a tick each 5 seconds, 30 in all)
*   0x053 in (system message) message 7 (logout) or 35 (shutdown) at 0x0C (u16), the seconds left at 0x04
*                             (u32): 30 on starting, then 25, 20, 15, 10, 5 on each tick
*   0x00B in                  the logout itself (the zone-out the server sends as you go)
*   cancelled                 the timer goes with healing: anything that stands you up (moving, a hit, /heal)
*                             ends it, with no message. Cancel asks the server to stop healing (0x0E8, mode 2:
*                             "/heal off"), which is how the game itself stops it.
* So the box starts at the server's message (typed /logout and macros too: no second question, the player
* already chose) and goes when you stand up, or when the server stops ticking.
*   No countdown at all       a GM, or anyone in a Mog House, is logged out at once (the server's leavegame
*                             script): no message, only the zone-out. Until the server's first word the box
*                             says "Logging out..." rather than a count that wouldn't move.
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = {
    enabled  = false,   -- XIHQ's windows on (not classic mode): ui sets it each frame
    phase    = nil,     -- nil, 'confirm' (asking), 'waiting' (OK sent, the server not answered yet), 'counting'
    kind     = 'logout',   -- or 'shutdown'
    deadline = nil,     -- when the server's timer runs out (M.clock)
    heard    = nil,     -- the server's last word (its message, or when OK was pressed)
    sat      = false,   -- seen healing (sat down) since the count began
    stood    = nil,     -- when the player was first seen not healing again (M.clock)
};

M.TOTAL  = 30;    -- the game's timer, in seconds
M.WAIT   = 4;     -- OK with no answer from the server in this long: it refused (its own line says why)
M.QUIET  = 9;     -- counting, but no tick for this long (they come each 5 s): it ended
M.STAND  = 1.5;   -- standing (not healing) this long after sitting: the game cancelled it (a blink isn't)
M.HEALING = 33;   -- the player's status while healing (resting)

M.MSG = { [7] = 'logout', [35] = 'shutdown' };
M.CMD = { logout = '/logout', shutdown = '/shutdown' };
M.ASK = {
    logout   = 'Log out and return to the character select screen?',
    shutdown = 'Log out and exit the game?',
};

M.clock = function () return os.clock(); end

-- Seams (the game, a window): what the box shows and how it goes, set by the window (windows/logout).
M.show = nil;      -- fn(): the box up
M.hide = nil;      -- fn(): the box down (not a cancel)
M.run = function (cmd) require('modules.ui.game').run(cmd); end

---The player's status (33: healing), or nil when it can't be read.
M.status = function ()
    local ok, st = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        local idx = mm:GetParty():GetMemberTargetIndex(0);
        if idx == nil or idx == 0 then return nil; end
        return mm:GetEntity():GetStatus(idx);
    end);
    if ok then return st; end
    return nil;
end

local function up() if M.show then pcall(M.show); end end
local function down() if M.hide then pcall(M.hide); end end

---Back to nothing, the box down.
function M.reset()
    local was = M.phase;
    M.phase, M.deadline, M.heard, M.sat, M.stood = nil, nil, nil, false, nil;
    if was then down(); end
end

---Log Out / Exit Game chosen: the box asks first. kind: 'logout' or 'shutdown'.
function M.ask(kind)
    if not M.enabled then return false; end
    if M.phase == 'counting' or M.phase == 'waiting' then
        up();   -- already going: the same box, still counting
        return true;
    end
    M.kind = M.CMD[kind] and kind or 'logout';
    M.phase = 'confirm';
    up();
    return true;
end

---OK: the game's own /logout or /shutdown, the count shown from now (until the server says how long).
function M.ok()
    if M.phase ~= 'confirm' then return false; end
    M.phase, M.heard, M.sat, M.deadline, M.stood = 'waiting', M.clock(), false, nil, nil;
    debug.log('logout: %s', M.CMD[M.kind]);
    M.run(M.CMD[M.kind]);
    return true;
end

---The 0x0E8 request that stops healing (mode 2: off, as "/heal off").
function M.healOffBytes()
    local t = pkt.new(0x0E8, 8);
    pkt.u32(t, 4, 2);
    return t;
end

---Cancel (the button, the X, Esc): asking, the box just goes; counting, the game is told to stop healing,
---which ends its timer.
function M.cancel()
    local was = M.phase;
    if not was then return false; end
    if was == 'waiting' or was == 'counting' then
        pkt.send(0x0E8, M.healOffBytes(), 'logout: cancel (stop healing)');
    end
    M.reset();
    return true;
end

---The server said how long is left (its message 7 or 35).
function M.started(kind, secs)
    if not M.enabled then return; end
    local now = M.clock();
    if M.phase ~= 'counting' then M.sat, M.stood = false, nil; end
    debug.log('logout: the server: %s in %s s', kind or M.kind, tostring(secs));
    M.kind = kind or M.kind;
    M.phase = 'counting';
    M.deadline = now + math.max(0, math.min(tonumber(secs) or M.TOTAL, M.TOTAL));
    M.heard = now;
    up();
end

---Seconds left on the count (whole, as shown).
function M.left()
    if M.phase ~= 'counting' or not M.deadline then return M.TOTAL; end
    return math.max(0, math.min(M.TOTAL, math.ceil(M.deadline - M.clock() - 1e-6)));
end

---What the box's counter says: "17/30" (nil until the server has started the count).
function M.counter()
    if M.phase ~= 'counting' then return nil; end
    return ('%d/%d'):format(M.left(), M.TOTAL);
end

---What the box says while OK'd and the server hasn't answered yet.
function M.waitingText() return M.kind == 'shutdown' and 'Exiting...' or 'Logging out...'; end

---Each frame: the game stopped it (stood up, or no tick for a while), or the server never started it.
function M.tick()
    if not M.phase then return; end
    if not M.enabled then
        -- XIHQ off (classic mode): the box goes; a logout going on stays the game's
        M.reset();
        return;
    end
    local now = M.clock();
    if M.phase == 'waiting' then
        if now - (M.heard or now) > M.WAIT then
            debug.log('logout: no answer from the server: not started');
            M.reset();
        end
    elseif M.phase == 'counting' then
        local st = M.status();
        if st == M.HEALING then
            M.sat, M.stood = true, nil;
        elseif M.sat and st ~= nil then
            M.stood = M.stood or now;
            if now - M.stood >= M.STAND then
                debug.log('logout: stood up (status %s): the game cancelled it', tostring(st));
                M.reset();
                return;
            end
        end
        if now - (M.heard or now) > M.QUIET then
            debug.log('logout: no tick from the server for %ds: ended', M.QUIET);
            M.reset();
        end
    end
end

-- Reading a packet (offsets from 0).
local function u16(s, o) local a, b = s:byte(o + 1, o + 2); return (a or 0) + (b or 0) * 256; end
local function u32(s, o) return u16(s, o) + u16(s, o + 2) * 65536; end

function M.packet_in(e)
    if not M.enabled then return; end
    local s = e.data;
    if type(s) ~= 'string' then return; end
    if e.id == 0x053 and #s >= 0x0E then
        local kind = M.MSG[u16(s, 0x0C)];
        if kind then M.started(kind, u32(s, 0x04)); end
    elseif e.id == 0x00B and (M.phase == 'counting' or M.phase == 'waiting') then
        debug.log('logout: gone (zone-out)%s', M.phase == 'waiting' and ', at once: no countdown (a GM, or in a Mog House)' or '');
        M.reset();
    end
end

return M;
