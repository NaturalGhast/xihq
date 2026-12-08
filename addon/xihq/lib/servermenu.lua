--[[
* XIHQ - the server's own menus (the game's "gmtell" box: a title and up to 8 options, as XI Forever's custom
* menus send them, e.g. an NPC's "Boot Camp" choice), read from the game so XIHQ's choice box can show them.
*
* Worked out from FFXiMain.dll's code (memory dump, 2026-12-07):
*   - The routine at SIG below fills one of the game's records (0x140 bytes each; the one in use is a global
*     index) from a line of text, and opens "gmtell" with it. The text is copied to record +0x24 and cut into
*     tokens: a token in "quotes" runs to its closing quote, others to the next space; each token's end
*     becomes a NUL and its opening quote a space, which is skipped.
*   - Record +0x00 points at the first token, the title; +0x04 + 4n at option n (n < 8, the first empty token
*     ends them), each also given to the menu (its title and options calls).
*   - The routine's own instructions hold the index's address (+0x09), the text's (+0x1B) and the records'
*     (+0x2B): they are read from there, never guessed.
--]]

local M = {};

M.SIG = '558B6C2408565789??????????E8????????8D74AD00C1E6068D86????????66C786????????302A508986';
M.IDX, M.TEXT, M.RECS = 0x09, 0x1B, 0x2B;
M.SIZE, M.TEXT_AT, M.MAX = 0x140, 0x24, 8;

-- Seams (tests): the game's memory.
M.find = function (sig) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0); end
M.r32 = function (a) return ashita.memory.read_uint32(a); end
M.rstr = function (a, n) return ashita.memory.read_string(a, n); end

M.at = nil;   -- { idx, recs } once found; false when not

local function setup()
    if M.at ~= nil then return M.at; end
    M.at = false;
    local ok, f = pcall(M.find, M.SIG);
    if not ok or not f or f == 0 then return false; end
    local idx, text, recs = M.r32(f + M.IDX), M.r32(f + M.TEXT), M.r32(f + M.RECS);
    if text - recs ~= M.TEXT_AT then return false; end   -- not the layout worked out above
    M.at = { idx = idx, recs = recs };
    return M.at;
end

---The server menu last filled: { title, options = { text, ... } }, or nil.
function M.read()
    local at = setup();
    if not at then return nil; end
    local n = M.r32(at.idx);
    if not n or n > 255 then return nil; end
    local rec = at.recs + n * M.SIZE;
    local lo, hi = rec + M.TEXT_AT, rec + M.SIZE;
    local function str(p)
        if not p or p < lo or p >= hi then return nil; end
        return (M.rstr(p, hi - p) or ''):gsub('%z.*$', '');
    end
    local tp = M.r32(rec);
    local title = str(tp);
    if not title then return nil; end
    local options, last = {}, tp + #title;   -- last: where the token before ends (its NUL)
    for k = 0, M.MAX - 1 do
        local p = M.r32(rec + 4 + 4 * k);
        -- the next token starts just after the one before (its NUL, the spaces between, its quote): a pointer
        -- anywhere else is left from an earlier menu
        if not p or p <= last or p > last + 8 then break; end
        local s = str(p);
        if not s or s == '' then break; end
        options[#options + 1] = s;
        last = p + #s;
    end
    return { title = title, options = options };
end

return M;
