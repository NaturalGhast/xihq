--[[
* xifui - packets made and read for the windows that talk to the server themselves (Synthesis, Bazaar,
* player Trade). Layouts are atom0s's XiPackets. A packet to send is a list of bytes, header included:
* byte 0 the id's low byte, byte 1 its 9th bit and the size in 4-byte units (shifted up one).
--]]

local debug = require('lib.debug');

local M = {};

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

---Sends a packet to the server (as if the game had). True when queued.
function M.send(id, t, what)
    local ok;
    if M.out then
        ok = M.out(id, t) ~= false;
    else
        local okP, pm = pcall(function () return AshitaCore:GetPacketManager(); end);
        ok = okP and pm ~= nil and pcall(pm.AddOutgoingPacket, pm, id, t);
    end
    debug.log('pkt: %03X %s%s: %s', id, what or '', ok and '' or ' FAILED', M.hex(t));
    return ok;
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
