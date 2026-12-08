--[[
* XIHQ - party and alliance invites: XIHQ asks you (Accept / Decline) instead of a line in the log you answer
* with /join. Layouts are atom0s's XiPackets:
*
*   0x0DC (from the server)  someone invites you: their server id (0x04), index (0x08), kind (0x0B: 0 a party,
*                            5 an alliance), name (0x0C, 16 bytes)
*   0x074 (to)               your answer (what /join and /decline send): 1 at 0x04 joins, 0 declines
*   0x00A (from)             a zone-in: an invite doesn't outlive it
*
* The game still sees 0x0DC (its line in the log, and what its /join answers). It has no window for it.
* Answered any way (XIHQ's buttons, /join or /decline typed), zoned, or a new invite: the old one is gone.
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = {
    enabled = true,
    pending = nil,   -- { name, serverId, index, alliance, at }
};

M.ALLIANCE = 5;

-- Seams for tests; set by ui.
M.now = function () return os.clock(); end
M.run = function (cmd) require('modules.ui.game').run(cmd); end
M.onOpen = function () end     -- an invite came: XIHQ's prompt
M.onClose = function () end    -- it's gone

---What the invite says.
function M.text(p)
    p = p or M.pending;
    if not p then return ''; end
    if p.alliance then return ('%s invites your party to join an alliance.'):format(p.name); end
    return ('%s invites you to join a party.'):format(p.name);
end

local function gone(why)
    if not M.pending then return; end
    debug.log('invite: from %s gone (%s)', M.pending.name, why);
    M.pending = nil;
    pcall(M.onClose);
end
M.gone = gone;

function M.accept()
    if not M.pending then return false; end
    local p = M.pending;
    gone('accepted');
    M.run('/join');
    debug.log('invite: joined %s', p.name);
    return true;
end

function M.decline()
    if not M.pending then return false; end
    gone('declined');
    M.run('/decline');
    return true;
end

function M.packet_in(e)
    if e.id == 0x00A then gone('zoned'); return; end
    if e.id ~= 0x0DC then return; end
    local s = e.data or '';
    local kind = pkt.r8(s, 0x0B);
    local name = pkt.str(s, 0x0C, 16);
    if name == '' then name = 'Someone'; end
    M.pending = { name = name, serverId = pkt.r32(s, 0x04), index = pkt.r16(s, 0x08), alliance = kind == M.ALLIANCE,
        at = M.now() };
    debug.log('invite: %s (kind %d)', M.text(), kind);
    if M.enabled then pcall(M.onOpen); end
end

---Seen going out: an answer to the invite, however made (/join, /decline typed, or XIHQ's).
function M.packet_out(e)
    if e.id ~= 0x074 or not M.pending then return; end
    gone(pkt.r8(e.data or '', 0x04) == 1 and 'joined' or 'declined');
end

return M;
