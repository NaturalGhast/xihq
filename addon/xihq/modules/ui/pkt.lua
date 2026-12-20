--[[
* XIHQ - packets made and read for the windows that talk to the server themselves (Synthesis, Bazaar,
* player Trade). Layouts are atom0s's XiPackets. A packet to send is a list of bytes, header included:
* byte 0 the id's low byte, byte 1 its 9th bit and the size in 4-byte units (shifted up one).
--]]

local debug = require('lib.debug');

local M = {};

-- written to xihq-debug.log with /xihq debug off too (a player's log has it); never an error of its own
local function always(...) pcall(debug.always, ...); end
M.logged = {};   -- the lines written so (for tests)
local function note(fmt, ...)
    M.logged[#M.logged + 1] = fmt:format(...);
    if #M.logged > 50 then table.remove(M.logged, 1); end
    always(fmt, ...);
end

---A zeroed packet of size bytes (a multiple of 4), its header filled in.
function M.new(id, size)
    local t = {};
    for i = 1, size do t[i] = 0; end
    t[1] = id % 256;
    t[2] = bit.bor(math.floor(id / 256) % 2, bit.lshift(math.floor(size / 4), 1));
    return t;
end

function M.u8(t, o, v) t[o + 1] = math.floor(v or 0) % 256; end
function M.u16(t, o, v) v = math.floor(v or 0) % 65536; M.u8(t, o, v); M.u8(t, o + 1, math.floor(v / 256)); end
function M.u32(t, o, v) v = math.floor(v or 0) % 4294967296; M.u16(t, o, v % 65536); M.u16(t, o + 2, math.floor(v / 65536)); end

function M.hex(t)
    local parts = {};
    for k = 1, #t do parts[k] = ('%02X'):format(t[k]); end
    return table.concat(parts, ' ');
end

-- Seam for tests: what goes out (id, bytes). The game's packet manager otherwise.
M.out = nil;
M.now = function () return os.clock(); end

---Why a packet to send is malformed (nil when it's sound): its header must name its id and its size, the size a
---multiple of 4, every byte one byte. The server drops a packet whose header and length disagree.
function M.check(id, t)
    if type(id) ~= 'number' or id < 0 or id > 0x1FF then return 'no packet id'; end
    if type(t) ~= 'table' or #t < 4 then return 'shorter than its header'; end
    if #t % 4 ~= 0 then return ('%d bytes: not a multiple of 4'):format(#t); end
    for k = 1, #t do
        local b = t[k];
        if type(b) ~= 'number' or b ~= math.floor(b) or b < 0 or b > 255 then
            return ('byte %d is %s'):format(k - 1, tostring(b));
        end
    end
    if t[1] ~= id % 256 or bit.band(t[2], 1) ~= math.floor(id / 256) % 2 then
        return ('its header names %03X'):format(t[1] + bit.band(t[2], 1) * 256);
    end
    if bit.rshift(t[2], 1) * 4 ~= #t then
        return ('its header says %d bytes, it has %d'):format(bit.rshift(t[2], 1) * 4, #t);
    end
    return nil;
end

-- What the server answers each request XIHQ sends with: one of these packets within ANSWER_SECS, read from the
-- windows' own packet_in. A request it never answers is written to xihq-debug.log (debug on or not): the server
-- dropped it without a word, as it did the player trade's items in place 0 (gil's place; items go in 1-8).
-- false: nothing to wait on (why given). An id sent that isn't here is logged too (tests/packets_spec).
M.ANSWER_SECS = 4;
M.ANSWERS = {
    [0x01A] = false,                           -- an action (talk): an event, or nothing at all
    [0x028] = { 0x01F, 0x020, 0x01E },         -- drop: the slot's item update
    [0x029] = { 0x01F, 0x020, 0x01E },         -- move between bags: the slots' updates
    [0x032] = { 0x021, 0x022, 0x009, 0x029 },  -- trade ask: their answer, or a message (too far, busy)
    [0x033] = { 0x022, 0x023, 0x025 },         -- trade OK / cancel
    [0x034] = { 0x025, 0x023 },                -- trade offer: the server echoes our own place (0x025)
    [0x036] = { 0x032, 0x034, 0x036, 0x02A, 0x009, 0x01F, 0x020 },   -- NPC trade: an event or a line
    [0x03A] = { 0x01F, 0x020, 0x01D },         -- sort: the bag again
    [0x03C] = false, [0x03D] = false,          -- blacklist: its list / an edit (no answer of its own known)
    [0x041] = { 0x0D3 },                       -- lot: the pool's lot
    [0x042] = { 0x0D3 },                       -- pass
    [0x04D] = { 0x04B },                       -- Delivery Box
    [0x04E] = { 0x04C },                       -- Auction House
    [0x050] = { 0x050 },                       -- equip
    [0x051] = { 0x050, 0x116, 0x117 },         -- equip a set: each slot's equip
    [0x053] = false,                           -- lockstyle: the look changes, no answer of its own known
    [0x059] = false,                           -- synthesis end (sent when the game had not)
    [0x083] = { 0x03F, 0x009, 0x01F, 0x020 },  -- shop buy: the bought count, or a message
    [0x084] = { 0x03D },                       -- what an item sells for
    [0x085] = { 0x009, 0x01F, 0x020 },         -- shop sell: "sold", the slot's update
    [0x096] = { 0x030, 0x06F, 0x009 },         -- synthesis: its animation and result, or a message
    [0x0AA] = { 0x082 }, [0x0AC] = { 0x084 },  -- guild buy / sell
    [0x0AB] = { 0x083 }, [0x0AD] = { 0x085 },  -- guild lists
    [0x0DC] = false,                           -- a status flag (anon, invite...): the char update only
    [0x0E0] = false,                           -- your search comment: no answer of its own known
    [0x0E8] = false,                           -- stop healing: the status changes, nothing else
    [0x0F4] = { 0x0F4, 0x0F6 },                -- Wide Scan: its list
    [0x0F5] = { 0x0F5, 0x0F6 },                -- track
    [0x0F6] = false,                           -- stop tracking
    [0x104] = false,                           -- leave a bazaar
    [0x105] = { 0x105, 0x009, 0x106 },         -- view a bazaar: its goods
    [0x106] = { 0x106 },                       -- buy from a bazaar
    [0x109] = false, [0x10A] = false, [0x10B] = false,   -- your own bazaar's prices: no answer known
    [0x10C] = { 0x111, 0x112 },                -- Records of Eminence: start
    [0x10D] = { 0x111, 0x112 },                -- cancel
    [0x10F] = { 0x113 }, [0x115] = { 0x118 },  -- currencies
    [0x1F0] = false,                           -- the add-on channel (XI Forever's xifedit): its own reply
};

M.pending = {};   -- requests still waiting on their answer: { id, at, what, answers }
M.unanswered = {};   -- the last few that never had one (for /xihq debug and tests)

local function expire(now)
    local keep = {};
    for _, r in ipairs(M.pending) do
        if now - r.at > M.ANSWER_SECS then
            note('pkt: %03X %s: no answer from the server in %d s (it may not take this layout or rule)',
                r.id, r.what or '', M.ANSWER_SECS);
            M.unanswered[#M.unanswered + 1] = r;
            if #M.unanswered > 20 then table.remove(M.unanswered, 1); end
        else
            keep[#keep + 1] = r;
        end
    end
    M.pending = keep;
end

---Sends a packet to the server (as if the game had). True when queued. A malformed one is never sent.
function M.send(id, t, what)
    local bad = M.check(id, t);
    if bad then
        note('pkt: %s %s NOT SENT: %s', type(id) == 'number' and ('%03X'):format(id) or '?', what or '', bad);
        return false;
    end
    local ok;
    if M.out then
        ok = M.out(id, t) ~= false;
    else
        local okP, pm = pcall(function () return AshitaCore:GetPacketManager(); end);
        ok = okP and pm ~= nil and pcall(pm.AddOutgoingPacket, pm, id, t);
    end
    debug.log('pkt: %03X %s%s: %s', id, what or '', ok and '' or ' FAILED', M.hex(t));
    local answers = M.ANSWERS[id];
    if answers == nil then
        note('pkt: %03X %s: no answer known for this request (modules/ui/pkt ANSWERS)', id, what or '');
    elseif ok and answers then
        local now = M.now();
        expire(now);
        M.pending[#M.pending + 1] = { id = id, at = now, what = what, answers = answers };
    end
    return ok;
end

---packet_in: a request's answer came; and requests past their time are logged.
function M.packet_in(e)
    local now = M.now();
    if #M.pending == 0 then return; end
    for k, r in ipairs(M.pending) do
        for _, a in ipairs(r.answers) do
            if a == e.id then table.remove(M.pending, k); expire(now); return; end
        end
    end
    expire(now);
end

---packet_out: with /xihq debug on, the game's own requests of the kinds XIHQ sends are logged as they go, so a
---player's log holds the client's own layout to set beside XIHQ's (retail's, where XI Forever can't show it).
function M.packet_out(e)
    if not debug.on or e.injected or M.ANSWERS[e.id] == nil then return; end
    local d, parts = e.data or '', {};
    for k = 1, math.min(#d, 0x40) do parts[k] = ('%02X'):format(d:byte(k)); end
    debug.log('pkt: the game sent %03X: %s', e.id, table.concat(parts, ' '));
end

-- Reading a packet the server sent (e.data, a string; offsets from 0).
function M.r8(s, o) return s:byte(o + 1) or 0; end
function M.r16(s, o) return M.r8(s, o) + M.r8(s, o + 1) * 256; end
function M.r32(s, o) return M.r16(s, o) + M.r16(s, o + 2) * 65536; end
function M.s8(s, o) local v = M.r8(s, o); return v >= 128 and v - 256 or v; end
function M.str(s, o, n) return (s:sub(o + 1, o + n):gsub('%z.*$', '')); end

---A test helper: bytes (a list) as the string a packet arrives as.
function M.bytes(t)
    local c = {};
    for k = 1, #t do c[k] = string.char(t[k] % 256); end
    return table.concat(c);
end

return M;
