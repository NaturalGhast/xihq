--[[
* XIHQ - Player Search through the game's own /sea (the live game, where XIHQ can't reach the search server:
* modules/ui/ahsearch). The /sea line goes to the game; its results menu (scresult) is never drawn: its rows are
* read from the game's search store into Social's Player Search (modules/ui/social), and the menu is closed.
* The game lists 40 at most; its "[total] more..." row narrows the search (its own conditions menu), so a
* narrower search is a new /sea (Social's Search Conditions).
*
* The game's code (FFXiMain.dll, the same on retail and XI Forever):
*   SIG.STORE  mov eax,[a]; mov cl,[esp+24]; mov word [pending],1; mov [global],eax (the search starting)
*              [match + 0x0C] -> pending (u16: 1 while the game waits for the answer)
*              [match + 0x13] -> global (-> the store)
*   The store: +0x08 u16 entries (the first the "[total]" row), +0x0C u32 the total found, +0x20 entries.
*   An entry (0x4C bytes): +0x00 kind (1: the "[total] more..." row), +0x08 name (16), +0x20 nation,
*   +0x21 race (1-8), +0x22 rank, +0x24 main job, +0x25 support job, +0x26 main level, +0x27 support level,
*   +0x2C u16 zone, +0x34 u32 flags (the search server's: social.FLAG).
]]

local M = {};

local debug = require('lib.debug');
local function log(...) if debug.on then debug.log(...); end end

M.SIG = 'A1????????8A4C242466C705????????0100A3';
M.PENDING_AT, M.GLOBAL_AT = 0x0C, 0x13;
M.COUNT, M.TOTAL, M.ENTRIES = 0x08, 0x0C, 0x20;
M.SIZE = 0x4C;
M.MAX = 200;
M.E = { kind = 0x00, name = 0x08, nation = 0x20, race = 0x21, rank = 0x22, mjob = 0x24, sjob = 0x25,
    mlvl = 0x26, slvl = 0x27, zone = 0x2C, flags = 0x34 };
M.WAIT = 10;      -- seconds: a /sea the game never answers is given up
M.QUIET = 1.5;    -- seconds: answered (no longer pending) and no results menu: read the store (nobody found)

M.mem = {
    find = function (sig) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0); end,
    r8   = function (a) return ashita.memory.read_uint8(a); end,
    r16  = function (a) return ashita.memory.read_uint16(a); end,
    r32  = function (a) return ashita.memory.read_uint32(a); end,
    str  = function (a, n) return ashita.memory.read_string(a, n); end,
};
M.now = os.clock;
M.queue = function (line) AshitaCore:GetChatManager():QueueCommand(1, line); end

---{ global, pending } (found once), or false when this client's code isn't the one known.
function M.addresses()
    if M.found ~= nil then return M.found; end
    M.found = false;
    local ok, at = pcall(M.mem.find, M.SIG);
    if not ok or not at or at == 0 then log('seagame: the game\'s search store not found'); return false; end
    local g, p = M.mem.r32(at + M.GLOBAL_AT), M.mem.r32(at + M.PENDING_AT);
    if not g or g == 0 or not p or p == 0 then return false; end
    M.found = { global = g, pending = p };
    log('seagame: search store global %08X, pending %08X', g, p);
    return M.found;
end

---Whether Player Search can go through the game's /sea on this client.
function M.ready()
    local ok, a = pcall(M.addresses);
    return ok and a ~= false and a ~= nil;
end

---Whether the game is waiting for a search's answer.
function M.pending()
    local a = M.addresses();
    return a and M.mem.r16(a.pending) == 1 or false;
end

---The game's last search results: { total, items = { { name, mjob, sjob, mlvl, slvl, zone, race, nation, rank,
---flags } } }, or nil (no store).
function M.read()
    local a = M.addresses();
    if not a then return nil; end
    local mem = M.mem;
    local store = mem.r32(a.global);
    if not store or store == 0 then return nil; end
    local n, base = mem.r16(store + M.COUNT), mem.r32(store + M.ENTRIES);
    if not base or base == 0 or n > M.MAX then return nil; end
    local out = { total = mem.r32(store + M.TOTAL) or 0, items = {} };
    local E = M.E;
    for i = 0, n - 1 do
        local e = base + i * M.SIZE;
        local name = (mem.str(e + E.name, 16) or ''):gsub('%z.*', '');
        if mem.r8(e + E.kind) ~= 1 and name:match('^%a+$') then
            out.items[#out.items + 1] = { name = name, mjob = mem.r8(e + E.mjob), sjob = mem.r8(e + E.sjob),
                mlvl = mem.r8(e + E.mlvl), slvl = mem.r8(e + E.slvl), zone = mem.r16(e + E.zone),
                race = mem.r8(e + E.race), nation = mem.r8(e + E.nation), rank = mem.r8(e + E.rank),
                flags = mem.r32(e + E.flags) };
        end
    end
    out.total = math.max(out.total, #out.items);
    return out;
end

-- The /sea under way: { at, seen (pending seen), quietAt, done }; nil for none.
M.ask = nil;
M.onDone = nil;   -- function (out, err), set by social

---A /sea the game was given (typed, a macro's or XIHQ's own): its answer is XIHQ's.
function M.expect()
    M.ask = { at = M.now() };
end

---Sends line (a /sea) to the game.
function M.send(line)
    M.expect();
    M.queue(line);
    log('seagame: %s', line);
end

local function finish(out, err)
    M.ask = nil;
    if M.onDone then M.onDone(out, err); end
end

---The game's results menu is up: its rows read (true), or false while the game still waits for them.
function M.take()
    if M.pending() then return false; end
    finish(M.read(), nil);
    return true;
end

---Every frame: a /sea not answered in M.WAIT s fails; one answered with no results menu reads as found nothing.
function M.tick(menu)
    local q = M.ask;
    if not q then return; end
    local t = M.now();
    local okP, p = pcall(M.pending);
    if okP and p then q.seen, q.quietAt = true, nil; end
    if t - q.at > M.WAIT then return finish(nil, 'no answer'); end
    if okP and not p and q.seen and menu ~= 'scresult' then
        q.quietAt = q.quietAt or t;
        if t - q.quietAt >= M.QUIET then finish(M.read(), nil); end
    end
end

return M;
