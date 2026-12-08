--[[
* XIHQ - your fame, for the Character window's Reputation page.
*
* FFXI never sends fame to the client (no packet carries it, and Ashita's player has none), so it is asked of
* the server, over the add-on channel (packet 0x1F0, which runs a "!" line as if typed, with no echo in chat):
*   * "!xifedit query fame" (the XI Forever character editor's server half, open to every player on your own
*     world) answers "xifedit:fame|<area>=<points>/<level>,..." for every area the world's era has.
*     An older editor answers that query with nothing, so then "!xifedit state" is asked: its "nation|" line
*     has San d'Oria, Bastok, Windurst and Norg.
*   * "!getfame" (the server's own GM command) answers "Area N (NAME): points (Level: n)" for all 16 areas.
*     A character that isn't a GM gets no answer.
* While XIHQ waits for its answers they are kept out of the chat log; a line someone else asked for is still
* read (the character editor's window asks for the same state), just not hidden.
--]]

local pkt = require('modules.ui.pkt');

local M = {};

-- FFXI's fame levels, 1 to 9, by points (the server's xi.data.fame.rankPoints).
M.POINTS = { 0, 50, 125, 225, 325, 425, 488, 550, 613 };

M.GROUPS = { 'Nations', 'Other Towns', 'Abyssea', 'Ulbuka' };

-- Every fame area the server keeps (xi.fameArea), with the key the character editor names it by.
M.AREAS = {
    { id = 0,  group = 1, key = 'sandoria', name = "San d'Oria" },
    { id = 1,  group = 1, key = 'bastok',   name = 'Bastok' },
    { id = 2,  group = 1, key = 'windurst', name = 'Windurst' },
    { id = 3,  group = 2,                   name = 'Jeuno' },
    { id = 4,  group = 2,                   name = 'Selbina / Rabao' },
    { id = 5,  group = 2, key = 'norg',     name = 'Norg' },
    { id = 6,  group = 3, name = 'Konschtat' },
    { id = 7,  group = 3, name = 'Tahrongi' },
    { id = 8,  group = 3, name = 'La Theine' },
    { id = 9,  group = 3, name = 'Misareaux' },
    { id = 10, group = 3, name = 'Vunkerl' },
    { id = 11, group = 3, name = 'Attohwa' },
    { id = 12, group = 3, name = 'Altepa' },
    { id = 13, group = 3, name = 'Grauberg' },
    { id = 14, group = 3, name = 'Uleguerand' },
    { id = 15, group = 4, key = 'adoulin', name = 'Adoulin' } };
local BY_KEY = {};
for _, a in ipairs(M.AREAS) do if a.key then BY_KEY[a.key] = a; end end

M.WAIT = 6;          -- seconds the answers are waited for (and kept out of the chat log)
M.FALLBACK = 3;      -- no word from the character editor by then: type the question instead
M.STALE = 120;       -- the page asks again when it opens after this long

-- Seams for tests.
M.clock = os.clock;
-- XI Forever's character editor answers here (lib/serverprofile): elsewhere nothing is asked, typed or sent.
M.available = function () return require('lib.serverprofile').feature('xifedit'); end
M.UNAVAILABLE = 'Not on this server.';
M.type = function (cmd) AshitaCore:GetChatManager():QueueCommand(1, cmd); end

M.known = {};        -- area id -> { points, level, src = 'xifedit' | 'getfame' }
M.askedAt = nil;     -- when XIHQ last asked
M.answeredAt = nil;  -- when an answer last came
M.waitUntil = 0;     -- the answers are XIHQ's (hidden) until then
M.editorDone = true; -- the character editor has answered (or nothing is waited for)
M.editorHeard = false; -- a line from the character editor since asking
M.gotFame = false;   -- its "fame|" answer since asking
M.typed = false;     -- the add-on channel failed or went unanswered: questions are typed
M.fallbackAt = nil;
M.note = nil;        -- the server's refusal, said on the page

---A level and how far toward the next: level, fraction (0..1), points the next level needs (nil at 9).
function M.progress(points, level)
    points = tonumber(points) or 0;
    if not level then
        level = 1;
        for i, p in ipairs(M.POINTS) do if points >= p then level = i; end end
    end
    level = math.max(1, math.min(9, level));
    if level >= 9 then return 9, 1, nil; end
    local lo, hi = M.POINTS[level], M.POINTS[level + 1];
    return level, math.max(0, math.min(1, (points - lo) / (hi - lo))), hi;
end

---An area's fame as known: { points, level, src } or nil.
function M.get(id) return M.known[id]; end

---True when nothing at all is known yet.
function M.empty() return next(M.known) == nil; end

---The add-on channel: [id][size][sync 2][version 1][reserved 3][text NUL], padded to 4 bytes.
function M.channel(text)
    text = tostring(text or ''):gsub('%c', ' ');
    local size = math.ceil((8 + #text + 1) / 4) * 4;
    local t = pkt.new(0x1F0, size);
    pkt.u8(t, 4, 1);
    for i = 1, #text do t[8 + i] = text:byte(i); end
    return pkt.send(0x1F0, t, text);
end

-- A question for the character editor: over the add-on channel, or typed when that went unanswered.
local function askEditor(what)
    M.waitUntil = M.clock() + M.WAIT;
    if M.typed or not M.channel('!xifedit ' .. what) then
        M.typed = true;
        pcall(M.type, '/say !xifedit ' .. what);
    end
end

---Asks the server for your fame (both ways at once). Not again within 2 seconds.
function M.ask()
    local now = M.clock();
    if M.askedAt and now - M.askedAt < 2 then return false; end
    local okA, here = pcall(M.available);
    if okA and here == false then M.askedAt, M.note = now, M.UNAVAILABLE; return false; end
    M.askedAt, M.editorDone, M.editorHeard, M.gotFame, M.note = now, false, false, false, nil;
    askEditor('query fame');
    if not M.typed then M.channel('!getfame'); end
    M.fallbackAt = now + M.FALLBACK;
    return true;
end

---Asks when the page opens: the first time, and when the answer has grown old.
function M.maybeAsk()
    local now = M.clock();
    if M.waiting() then return; end
    if M.askedAt == nil or now - M.askedAt > M.STALE then M.ask(); end
end

---True while XIHQ waits for its answers.
function M.waiting() return M.clock() < M.waitUntil; end

---Every frame the page is drawn: a server without the add-on channel gets the question typed.
function M.tick()
    if M.fallbackAt and M.clock() >= M.fallbackAt then
        M.fallbackAt = nil;
        if not M.editorHeard and not M.typed then
            M.typed = true;
            askEditor('query fame');
        end
    end
end

---What the page says about where the numbers stand.
function M.status()
    if M.note then return M.note, 'bad'; end
    if M.waiting() and M.empty() then return 'Asking the server...', 'dim'; end
    if M.empty() then
        if M.askedAt then return 'The server did not answer.', 'bad'; end
        return 'Not asked yet.', 'dim';
    end
    return nil;
end

local function store(id, points, level, src)
    M.known[id] = { points = tonumber(points) or 0, level = tonumber(level), src = src };
    M.answeredAt = M.clock();
end

local lastKind;   -- the kind of the character editor's last line, for its "more|" lines

local function editorLine(line, mine)
    local kind = line:match('^(%a+)|') or line;
    if kind == 'more' then kind = lastKind; else lastKind = kind; end
    if mine then M.editorHeard = true; end
    if kind == 'fame' then
        for id, pts, lvl in line:gmatch('(%d+)=(%d+)/(%d+)') do store(tonumber(id), pts, lvl, 'xifedit'); end
        if mine then M.gotFame = true; end
    elseif kind == 'nation' then
        for key, pts, lvl in line:gmatch('(%a+)=(%d+)/(%d+)') do
            local a = BY_KEY[key];
            if a then store(a.id, pts, lvl, 'xifedit'); end
        end
    elseif kind == 'refused' and mine then
        local why = line:match('^refused|[^|]*|(.*)$');
        M.note = (why and why ~= '') and why or 'The server refused.';
    elseif kind == 'end' and mine then
        if line:find('^end|query') and not M.gotFame and not M.editorDone then
            askEditor('state');      -- an editor from before "query fame": its state has four areas
        else
            M.editorDone = true;
        end
    end
end

---text_in, before the chat log takes the line: reads (and while asked, hides) the answers.
function M.text_in(e)
    if e.blocked then return; end
    local raw = e.message_modified or e.message or '';
    local text = raw:gsub('%c', '');
    local mine = M.waiting();

    local at = text:find('xifedit:', 1, true);
    if at then
        editorLine(text:sub(at + 8), mine);
        if mine then e.blocked = true; end
        return;
    end
    local id, _, pts, lvl = text:match('Area (%d+) %(([%w_]+)%): (%d+) %(Level: (%d+)%)');
    if id then
        store(tonumber(id), pts, lvl, 'getfame');
        if mine then e.blocked = true; end
        return;
    end
    if mine and (text:find('Fame Report for player:', 1, true) or text:find('!xifedit', 1, true)
        or text:find('!getfame', 1, true) or text:find('A command error occurred', 1, true)) then
        e.blocked = true;
    end
end

---Forgets everything (tests; a new character).
function M.reset()
    M.known, M.askedAt, M.answeredAt, M.waitUntil = {}, nil, nil, 0;
    M.editorDone, M.editorHeard, M.gotFame, M.typed, M.fallbackAt, M.note = true, false, false, false, nil, nil;
    lastKind = nil;
end

return M;
