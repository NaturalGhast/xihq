--[[
* XIHQ - leaving the Mog House when the game's own Tab can't reach its door (no entity: only the game's pick and
* its Tab target it; modules/targeting M.DOOR). Tab or the D-pad landing on the door with the game's Tab missing it
* asks "Heading outside, kupo?", as the game does. Yes sends the server what the game sends
* at its own door: 0x05E with the line "zmrq" and exit 0 (out into the zone you came in from; the game's door menu
* has the other ways out). The server zones you out as it does for the door.
* Sent only in a Mog House, only after Yes, once per Yes, never while zoning. Every send is logged.
--]]

local debug = require('lib.debug');
local pkt = require('modules.ui.pkt');

local M = {
    asking = false,   -- the question is up
    sentAt = nil,     -- when the last exit went (none again until a zone change or M.AGAIN)
};

M.TITLE = 'Mog House';
M.ASK = 'Moogle: Heading outside, kupo?';   -- the game's own question (its door, right-clicked)
M.YES, M.NO = 'Yes', 'No';
M.LINE = 'zmrq';      -- the Mog House's way out (the game's, for any Mog House)
M.AGAIN = 15;         -- seconds: a second exit only after this (the first zones you out well before)

-- Seams (the game, for tests).
M.clock = function () return os.clock(); end
M.inMogHouse = function () return require('modules.targeting.init').inMogHouse(); end
M.zoning = function () return require('modules.ui.zoning').zoning(); end

---The packet, as the game makes it (seen in game 2026-12-09: 5E 0C .. .. then the line, the rest zeros): the
---line's four characters at 0x04; the way out at 0x16 / 0x17 (0, 0: out into the zone).
function M.packet()
    local t = pkt.new(0x05E, 0x18);
    for k = 1, 4 do t[4 + k] = M.LINE:byte(k); end
    return t;
end

---Asks (Tab or the D-pad landed on the Exit). False outside a Mog House.
function M.ask()
    if not M.inMogHouse() then return false; end
    M.asking = true;
    debug.log('mogexit: asking');
    return true;
end

---No, Esc, B or the X: the question goes.
function M.no()
    if not M.asking then return false; end
    M.asking = false;
    debug.log('mogexit: no');
    return true;
end

---Yes: out of the Mog House. True when the exit went.
function M.yes()
    if not M.asking then return false; end
    M.asking = false;
    local now = M.clock();
    if not M.inMogHouse() then debug.log('mogexit: yes, but not in a Mog House: nothing sent'); return false; end
    if M.zoning() then debug.log('mogexit: yes, but zoning: nothing sent'); return false; end
    if M.sentAt and now - M.sentAt < M.AGAIN then debug.log('mogexit: yes, but the exit went already: nothing sent'); return false; end
    M.sentAt = now;
    return pkt.send(0x05E, M.packet(), 'mogexit: out of the Mog House (zmrq, exit 0)');
end

-- The keyboard while asking: Enter is Yes (XIHQ's chat line doesn't open); Esc is the window's (No).
local DIK_RETURN, DIK_NUMENTER = 0x1C, 0x9C;
local enterDown = false;

---Each key poll (key_state): Enter answers Yes, and the game doesn't see it.
function M.keyState(p)
    if not M.asking then enterDown = false; return; end
    local down = p[DIK_RETURN] >= 0x80 or p[DIK_NUMENTER] >= 0x80;
    p[DIK_RETURN], p[DIK_NUMENTER] = 0, 0;
    if down and not enterDown then pcall(M.yes); end
    enterDown = down;
end

---A key event (key_data): Enter kept from the game while asking.
function M.keyData(e)
    if M.asking and (e.key == DIK_RETURN or e.key == DIK_NUMENTER) then e.blocked = true; return true; end
    return false;
end

---Back to nothing (unload, tests).
function M.reset()
    M.asking, M.sentAt = false, nil;
    enterDown = false;
end

return M;
