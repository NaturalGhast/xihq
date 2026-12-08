--[[
* XIHQ - the text of the event choice the game has open, as the game itself wrote it: its names and numbers
* already filled in, so the choice box shows exactly what the game's menu would.
*
* Worked out from FFXiMain.dll's code (memory dump, 2026-12-07):
*   - The event engine's choice opcode (0x24) asks the game's text system for its message, formatted, and waits.
*   - The answer comes back through the routine at SIG below: it sets a "ready" byte to 1 and copies the text
*     to a buffer (0x7F0 bytes, just before the byte). The opcode then cuts that text into the question (ended
*     by 0B) and the options (ended by 07), handling only 00, 07, 0B and 7F codes: every name and number is in
*     already.
*   - The byte is set back to 0 when the choice closes and when the next one starts, so a 1 means the buffer
*     holds the choice open now.
*   - The routine's own instructions hold the byte's address (+0x06) and the buffer's (+0x0D): they are read
*     from there, never guessed.
--]]

local M = {};

M.SIG = '8B442404C605????????015068????????E8????????83C408C3';
M.READY, M.TEXT = 0x06, 0x0D;
M.SIZE = 0x7F0;

-- Seams (tests): the game's memory.
M.find = function (sig) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0); end
M.r8 = function (a) return ashita.memory.read_uint8(a); end
M.r32 = function (a) return ashita.memory.read_uint32(a); end
M.rstr = function (a, n) return ashita.memory.read_string(a, n); end

M.at = nil;   -- { ready, text } once found; false when not

local function setup()
    if M.at ~= nil then return M.at; end
    M.at = false;
    local ok, f = pcall(M.find, M.SIG);
    if not ok or not f or f == 0 then return false; end
    local ready, text = M.r32(f + M.READY), M.r32(f + M.TEXT);
    if not ready or not text or ready - text ~= M.SIZE then return false; end   -- not the layout above
    M.at = { ready = ready, text = text };
    return M.at;
end

---The open choice's text (Shift-JIS, its 0B / 07 / 7F codes kept), or nil when the game has none ready.
function M.read()
    local at = setup();
    if not at then return nil; end
    if M.r8(at.ready) ~= 1 then return nil; end
    local s = M.rstr(at.text, M.SIZE);
    if type(s) ~= 'string' then return nil; end
    s = s:gsub('%z.*$', '');
    if not s:find('\11', 1, true) then return nil; end   -- a choice has its question's 0B
    return s;
end

return M;
