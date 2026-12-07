--[[
* xifui - your fame, for the Character window's Reputation page.
*
* FFXI never sends fame to the client (no packet carries it, and Ashita's player has none), so it is asked of
* the server, over the add-on channel (packet 0x1F0, which runs a "!" line as if typed, with no echo in chat):
*   * "!xifedit state" (the XI Forever character editor's server half, open to every player on your own world)
*     answers a "xifedit:nation|..." line with San d'Oria, Bastok, Windurst and Norg: points and level each.
*   * "!getfame" (the server's own GM command) answers "Area N (NAME): points (Level: n)" for all 16 areas:
*     Jeuno, Selbina / Rabao, Abyssea's nine and Adoulin too. A character that isn't a GM gets no answer.
* While xifui waits for its answers they are kept out of the chat log; a line someone else asked for is still
* read (the character editor's window asks for the same state), just not hidden.
--]]

local pkt = require('modules.ui.pkt');

local M = {};

-- FFXI's fame levels, 1 to 9, by points (the server's xi.data.fame.rankPoints).
M.POINTS = { 0, 50, 125, 225, 325, 425, 488, 550, 613 };

M.GROUPS = { 'Nations', 'Other Towns', 'Abyssea', 'Ulbuka' };

-- Every fame area the server keeps (xi.fameArea), with the key the character editor names it by.
M.AREAS = {
    { id = 0,  group = 1, key = 'sandoria', name = "San d'Oria",        abbr = 'SD', col = { 0.86, 0.36, 0.32 } },
    { id = 1,  group = 1, key = 'bastok',   name = 'Bastok',            abbr = 'BS', col = { 0.42, 0.62, 0.95 } },
    { id = 2,  group = 1, key = 'windurst', name = 'Windurst',          abbr = 'WS', col = { 0.48, 0.82, 0.45 } },
    { id = 3,  group = 2,                   name = 'Jeuno',             abbr = 'JN', col = { 0.95, 0.80, 0.42 } },
    { id = 4,  group = 2,                   name = 'Selbina / Rabao',   abbr = 'SR', col = { 0.85, 0.72, 0.52 } },
    { id = 5,  group = 2, key = 'norg',     name = 'Norg',              abbr = 'NG', col = { 0.40, 0.78, 0.74 } },
    { id = 6,  group = 3, name = 'Konschtat',  abbr = 'KO', col = { 0.70, 0.50, 0.92 } },
    { id = 7,  group = 3, name = 'Tahrongi',   abbr = 'TA', col = { 0.70, 0.50, 0.92 } },
    { id = 8,  group = 3, name = 'La Theine',  abbr = 'LT', col = { 0.70, 0.50, 0.92 } },
    { id = 9,  group = 3, name = 'Misareaux',  abbr = 'MI', col = { 0.70, 0.50, 0.92 } },
    { id = 10, group = 3, name = 'Vunkerl',    abbr = 'VU', col = { 0.70, 0.50, 0.92 } },
    { id = 11, group = 3, name = 'Attohwa',    abbr = 'AT', col = { 0.70, 0.50, 0.92 } },
    { id = 12, group = 3, name = 'Altepa',     abbr = 'AL', col = { 0.70, 0.50, 0.92 } },
    { id = 13, group = 3, name = 'Grauberg',   abbr = 'GR', col = { 0.70, 0.50, 0.92 } },
    { id = 14, group = 3, name = 'Uleguerand', abbr = 'UL', col = { 0.70, 0.50, 0.92 } },
    { id = 15, group = 4, key = 'adoulin', name = 'Adoulin',    abbr = 'AD', col = { 0.45, 0.80, 0.92 } },
};
local BY_KEY = {};
for _, a in ipairs(M.AREAS) do if a.key then BY_KEY[a.key] = a; end end

M.WAIT = 6;          -- seconds the answers are waited for (and kept out of the chat log)
M.FALLBACK = 3;      -- no word from the character editor by then: type its question instead
M.STALE = 120;       -- the page asks again when it opens after this long

-- Seams for tests.
M.clock = os.clock;
M.type = function (cmd) AshitaCore:GetChatManager():QueueCommand(1, cmd); end

M.known = {};        -- area id -> { points, level, src = 'xifedit' | 'getfame' }
M.askedAt = nil;     -- when xifui last asked
M.answeredAt = nil;  -- when an answer last came
M.waitUntil = 0;     -- the answers are xifui's (hidden) until then
M.editorDone = true; -- the character editor's "end|state" came (or nothing is waited for)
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

---Asks the server for your fame (both ways at once). Not again within 2 seconds.
function M.ask()
    local now = M.clock();
    if M.askedAt and now - M.askedAt < 2 then return false; end
    M.askedAt, M.waitUntil, M.editorDone, M.note = now, now + M.WAIT, false, nil;
    local viaChannel = M.channel('!xifedit state');
    M.channel('!getfame');
    M.fallbackAt = viaChannel and now + M.FALLBACK or now;
    M.tick();
    return true;
end

---Asks when the page opens: the first time, and when the answer has grown old.
function M.maybeAsk()
    local now = M.clock();
    if M.waiting() then return; end
    if M.askedAt == nil or now - M.askedAt > M.STALE then M.ask(); end
end

---True while xifui waits for its answers.
function M.waiting() return M.clock() < M.waitUntil; end

---Every frame the page is drawn: a server without the add-on channel gets the question typed.
function M.tick()
    if M.fallbackAt and M.clock() >= M.fallbackAt then
        M.fallbackAt = nil;
        if not M.editorDone then
            M.waitUntil = M.clock() + M.WAIT;
            pcall(M.type, '/say !xifedit state');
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
    if kind == 'nation' then
        for key, pts, lvl in line:gmatch('(%a+)=(%d+)/(%d+)') do
            local a = BY_KEY[key];
            if a then store(a.id, pts, lvl, 'xifedit'); end
        end
    elseif kind == 'refused' and mine then
        local why = line:match('^refused|[^|]*|(.*)$');
        M.note = (why and why ~= '') and why or 'The server refused.';
    elseif kind == 'end' and line:find('^end|state') then
        if mine then M.editorDone = true; end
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
    M.editorDone, M.fallbackAt, M.note = true, nil, nil;
    lastKind = nil;
end

return M;
