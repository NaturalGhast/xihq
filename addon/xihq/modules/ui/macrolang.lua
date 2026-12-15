--[[
* XIHQ - what a macro's lines mean, and running them (docs/hotbars.md#macros).
*
*   lines        any line is sent as typed ('!squad attack', a server's command, too), except XIHQ's own: /wait, /call, /slot, /if /elif /else /end,
*                /first, /gear, /stop. A line may end with <wait N>.
*   placeholders $1..$9 and $* (a /call's arguments), {Pet: a | Other: b | *: c} (a choice by pet),
*                <bp.rage.N> <bp.ward.N> <bp.rage.last> <bp.ward.last> <bp.astral> <ready.N> <ready.last>
*                <pet> <spirit.day> <spirit.weather>; any other <...> (<t>, <me>, <stnpc>) goes to the game.
*                Expanded as the line runs: one that can't be stops the run. An empty choice skips its line.
*   a run        one press: lines in order, one command a frame, conditions read when reached. Calls nest 4
*                deep, never into a macro already running in this run; at most 30 commands and 60 seconds; at
*                most 4 runs at once, one of each macro. Zoning, KO and /xihq stop end them.
*
* The game is read through M.world (tests put their own); M.defaultWorld() reads it.
--]]

local M = {};

M.MAX_DEPTH = 4;      -- calls deep
M.MAX_SENT = 30;      -- commands a run sends
M.MAX_TIME = 60;      -- seconds from the press to its last line
M.MAX_RUNS = 4;       -- runs at once
M.MAX_NEST = 8;       -- /if blocks inside each other
M.MAX_LINE = 255;     -- characters a command line may have (the chat box's own limit)

-- The game's text commands, and Ashita's (any other /command: an add-on's, or a typo; the editor warns).
M.GAME_COMMANDS = {};
for c in ([[say s shout sh yell yl tell t reply r party p linkshell l linkshell2 l2 unity u emote em echo
    ja jobability ma magic ws weaponskill pet ra range shoot throw item song ninjutsu monsterskill ms trigger
    equip equipset lockstyle lockstyleset target ta targetnpc targetbnpc targetpc assist as attack a attackoff
    follow check c checkparam lockon heal sit sitchair kneel invite pcmd leave kick breakup decline join acceptraise
    trade map wide logout shutdown camp search sea bazaar mount dismount recast clock playtime random dice hide blockaid anon away
    macro returntrust refa retr lastsynth dig fish chatmode mutebgm localsettings displayhead ignore blacklist blist
    amazed angry blush bow cheer clap comfort cry dance dance1 dance2 dance3 dance4 disgusted doubt doze farewell
    fume goodbye grin hurray huh joy jump laugh muted no nod panic point poke praise psych salute shocked sigh slap
    smile stagger stare sulk surprised think thank toss upset wave welcome yes bell
    addon load unload reload ashita fps exec bind unbind alias xihq]]):gmatch('%S+') do M.GAME_COMMANDS[c] = true; end
M.now = function () return os.clock(); end

M.runs = {};

local function trim(s) return (tostring(s or ''):gsub('^%s+', ''):gsub('%s+$', '')); end
local function unquote(s) s = trim(s); return (s:match('^"(.*)"$') or s); end
local function lower(s) return tostring(s or ''):lower(); end

-- ------------------------------------------------------------------ the server's pet moves

local moves;
local function petmoves()
    if moves == nil then
        local ok, t = pcall(require, 'lib.petmoves');
        moves = ok and type(t) == 'table' and t or {};
    end
    return moves;
end

---A move by id: { id, name, avatar, class ('rage'|'ward'|'ready'), level, astral, kind, charges } or nil.
function M.move(id)
    local e = petmoves()[tonumber(id) or -1];
    if not e then return nil; end
    return { id = tonumber(id), name = e[1], avatar = e[2], class = e[3], level = e[4], astral = e[5], kind = e[6],
        charges = e[7] };
end

local byMoveName;
---A move by its name (any case), or nil.
function M.moveByName(name)
    if not byMoveName then
        byMoveName = {};
        for id in pairs(petmoves()) do
            local m = M.move(id);
            byMoveName[lower(m.name)] = m;
        end
    end
    return byMoveName[lower(unquote(name))];
end

---An avatar's pacts of a class ('rage' / 'ward'), not its Astral Flow one, in the order they are learned.
function M.pacts(avatar, class)
    local out = {};
    for id in pairs(petmoves()) do
        local m = M.move(id);
        if m.avatar and lower(m.avatar) == lower(avatar) and m.class == class and not m.astral then out[#out + 1] = m; end
    end
    table.sort(out, function (a, b) if a.level ~= b.level then return a.level < b.level; end return a.id < b.id; end);
    return out;
end

---Whether any avatar is called this.
function M.isAvatar(name)
    for id in pairs(petmoves()) do
        local m = M.move(id);
        if m.avatar and lower(m.avatar) == lower(name) then return true; end
    end
    return false;
end

-- ------------------------------------------------------------------ reading a macro

M.KEYS = {
    pet = 'name', head = 'name', frame = 'name', job = 'name', sub = 'name', buff = 'name', ready = 'name',
    target = 'name', skillchain = 'name', burst = 'name', day = 'name', weather = 'name',
    level = 'number', mp = 'number', mpp = 'number', tp = 'number', hp = 'number', hpp = 'number',
    pethpp = 'number', pettp = 'number', charges = 'number', maneuvers = 'number', distance = 'number',
};
M.BARE = { pet = true, skillchain = true };   -- keys that may stand alone
M.KINDS = { physical = true, magical = true, ward = true, heal = true, astral = true, rage = true, ready = true };
M.TARGETS = { enemy = true, player = true, npc = true, pet = true, me = true, none = true };
local OPS = { ['='] = true, ['=='] = true, ['!='] = true, ['<'] = true, ['<='] = true, ['>'] = true, ['>='] = true };

-- Splits s on a separator word (' and ' / ' or '), any case.
local function splitWord(s, word)
    local out, rest = {}, s;
    while true do
        local a, b = lower(rest):find('%s+' .. word .. '%s+');
        if not a then out[#out + 1] = rest; break; end
        out[#out + 1] = rest:sub(1, a - 1);
        rest = rest:sub(b + 1);
    end
    return out;
end

---A condition: { { term, ... } (and), ... } (or), or nil and why. A term: { neg, key, op, value } or
---{ neg, is = subject, kind }.
function M.parseCond(s)
    s = trim(s);
    if s == '' then return nil, 'a condition is missing'; end
    local any = {};
    for _, part in ipairs(splitWord(s, 'or')) do
        local all = {};
        for _, t in ipairs(splitWord(part, 'and')) do
            t = trim(t);
            local neg = false;
            local rest = lower(t):match('^not%s+') and t:gsub('^%a+%s+', '', 1) or nil;
            if rest then neg, t = true, trim(rest); end
            local subj, kind = t:match('^(.-)%s+[iI][sS]%s+(%a+)$');
            if subj and subj ~= '' then
                if not M.KINDS[lower(kind)] then return nil, ('"%s" is not a kind of move'):format(kind); end
                all[#all + 1] = { neg = neg, is = unquote(subj), kind = lower(kind) };
            else
                local key, op, value = t:match('^([%a][%w%.]*)%s*([<>!=]=?=?)%s*(.-)$');
                if not key then key = t:match('^([%a][%w%.]*)$'); end
                if not key then return nil, ('"%s" is not a condition'):format(t); end
                local base = lower(key):match('^(%a+)');
                local el = lower(key):match('^maneuvers%.(%a+)$');
                if not M.KEYS[base] or (lower(key):find('%.') and not el) then return nil, ('"%s" is not a condition'):format(key); end
                if not op then
                    if not M.BARE[base] then return nil, ('"%s" needs a value'):format(key); end
                    all[#all + 1] = { neg = neg, key = base };
                else
                    if not OPS[op] then return nil, ('"%s" is not a comparison'):format(op); end
                    if op == '==' then op = '='; end
                    value = trim(value);
                    if value == '' then return nil, ('"%s" needs a value'):format(key); end
                    if M.KEYS[base] == 'number' and not value:find('%$') and not tonumber(value) then
                        return nil, ('"%s" needs a number'):format(key);
                    end
                    if M.KEYS[base] == 'name' and op ~= '=' and op ~= '!=' then
                        return nil, ('"%s" takes = or !='):format(key);
                    end
                    if base == 'target' and not value:find('%$') then
                        for v in value:gmatch('[^,]+') do
                            if not M.TARGETS[lower(trim(v))] then return nil, ('target is enemy, player, npc, pet, me or none'); end
                        end
                    end
                    all[#all + 1] = { neg = neg, key = base, el = el, op = op, value = value };
                end
            end
        end
        any[#any + 1] = all;
    end
    return any;
end

-- Splits on '|' outside braces.
local function splitBar(s)
    local out, depth, cur = {}, 0, {};
    for i = 1, #s do
        local c = s:sub(i, i);
        if c == '{' then depth = depth + 1; elseif c == '}' then depth = math.max(0, depth - 1); end
        if c == '|' and depth == 0 then out[#out + 1] = trim(table.concat(cur)); cur = {};
        else cur[#cur + 1] = c; end
    end
    out[#out + 1] = trim(table.concat(cur));
    return out;
end

---Words, with "quoted words" kept together (quotes taken off).
function M.words(s)
    local out = {};
    s = trim(s);
    while s ~= '' do
        local w, rest = s:match('^"([^"]*)"%s*(.*)$');
        if not w then w, rest = s:match('^(%S+)%s*(.*)$'); end
        out[#out + 1] = w;
        s = rest or '';
    end
    return out;
end

-- A macro's text read, afresh (M.parse keeps them).
local function parseText(text)
    local prog = { lines = {}, errors = {} };
    local function err(n, msg) prog.errors[#prog.errors + 1] = { n = n, msg = msg }; end
    local stack = {};
    local n = 0;
    for raw in (tostring(text or '') .. '\n'):gmatch('(.-)\r?\n') do
        n = n + 1;
        local line = trim(raw);
        if line ~= '' then
            local after = line:match('<wait%s+([%d%.]+)>%s*$');
            if after then line = trim(line:gsub('%s*<wait%s+[%d%.]+>%s*$', '')); after = tonumber(after); end
            local verb, rest = line:match('^/(%a+)%s*(.*)$');
            verb = lower(verb);
            local L = { n = n, after = after };
            if verb == 'wait' then
                L.op, L.secs = 'wait', tonumber(rest);
                if not L.secs then err(n, '/wait needs seconds'); end
            elseif verb == 'call' then
                local w = M.words(rest);
                if #w == 0 then err(n, '/call needs a macro'); end
                L.op, L.name, L.args = 'call', w[1], { select(2, unpack(w)) };
            elseif verb == 'slot' then
                local bar, sn = rest:match('^(%S+)%s+(%d+)$');
                bar = lower(bar);
                local b = tonumber(bar) or (bar == 'pet' and 'pet1') or (bar and bar:match('^pet%d$') and bar);
                sn = tonumber(sn);
                if not b or not sn or sn < 1 or sn > 12 or (tonumber(b) and (b < 1 or b > 10)) then
                    err(n, '/slot needs a hotbar (1-10, pet, pet2) and a slot (1-12)');
                end
                L.op, L.bar, L.slot = 'slot', b, sn;
            elseif verb == 'if' or verb == 'elif' then
                local c, why = M.parseCond(rest);   -- (arguments are read when it runs)
                if not c then err(n, why); end
                L.op, L.cond = verb, rest;
            elseif verb == 'else' or verb == 'end' or verb == 'stop' then
                L.op = verb;
            elseif verb == 'first' then
                L.op, L.alts = 'first', splitBar(rest);
                if rest == '' then err(n, '/first needs choices'); end
            elseif verb == 'gear' then
                L.op, L.what = 'gear', unquote(rest);
                if rest == '' then err(n, '/gear needs a gear set'); end
            else
                L.op, L.text = 'send', line;
            end
            local i = #prog.lines + 1;
            prog.lines[i] = L;
            -- the blocks: each /if, /elif, /else knows where the next branch is, and every one where its /end is
            if L.op == 'if' then
                if #stack >= M.MAX_NEST then err(n, 'more than 8 /if blocks inside each other'); end
                stack[#stack + 1] = { i, last = i, branches = { i } };
            elseif L.op == 'elif' or L.op == 'else' then
                local b = stack[#stack];
                if not b then err(n, '/' .. L.op .. ' without /if');
                elseif b.hasElse then err(n, '/' .. L.op .. ' after /else');
                else
                    prog.lines[b.last].next = i;
                    b.last = i;
                    b.branches[#b.branches + 1] = i;
                    if L.op == 'else' then b.hasElse = true; end
                end
            elseif L.op == 'end' then
                local b = table.remove(stack);
                if not b then err(n, '/end without /if');
                else
                    prog.lines[b.last].next = i;
                    for _, j in ipairs(b.branches) do prog.lines[j].endAt = i; end
                end
            end
        end
    end
    for _, b in ipairs(stack) do err(prog.lines[b[1]].n, '/if without /end'); end
    table.sort(prog.errors, function (a, b) return a.n < b.n; end);
    return prog;
end

-- Texts read, kept by text (a hotbar's macros are read a few times a second for what they'd do): parse is
-- the text's alone, and what it gives is only read. Started again past M.PARSED_MAX texts.
M.PARSED_MAX = 256;
local parsed, parsedN = {}, 0;

---A macro's text read: { lines = { { op, n, ... } }, errors = { { n, msg } } }. The same table for the same
---text: read it, never change it.
function M.parse(text)
    text = tostring(text or '');
    local prog = parsed[text];
    if prog then return prog; end
    prog = parseText(text);
    if parsedN >= M.PARSED_MAX then parsed, parsedN = {}, 0; end
    parsed[text], parsedN = prog, parsedN + 1;
    return prog;
end

---Texts kept read (for the specs).
function M.parsedCount() return parsedN; end

-- ------------------------------------------------------------------ placeholders

M.SPIRITS = { Fire = 'Fire Spirit', Ice = 'Ice Spirit', Wind = 'Air Spirit', Earth = 'Earth Spirit',
    Lightning = 'Thunder Spirit', Water = 'Water Spirit', Light = 'Light Spirit', Dark = 'Dark Spirit' };
M.DAYS = { [0] = 'Firesday', 'Earthsday', 'Watersday', 'Windsday', 'Iceday', 'Lightningday', 'Lightsday', 'Darksday' };
M.DAY_ELEMENT = { [0] = 'Fire', 'Earth', 'Water', 'Wind', 'Ice', 'Lightning', 'Light', 'Dark' };

-- The keys a {choice} is matched against: the pet's name; an automaton's head and head/frame.
local function choiceKeys(w)
    local keys = {};
    local p = w.pet();
    if p and p.name ~= '' then keys[lower(p.name)] = true; end
    local h, f = w.head(), w.frame();
    if h then keys[lower(h)] = true; if f then keys[lower(h .. '/' .. f)] = true; end end
    return keys;
end

-- One {a: x | b: y | *: z}: the value chosen (nil and why: none), and whether it was empty.
local function choose(body, w)
    local keys = choiceKeys(w);
    local fallback;
    for _, alt in ipairs(splitBar(body)) do
        local k, v = alt:match('^([^:]+):%s*(.-)$');
        if k then
            for name in k:gmatch('[^,]+') do
                name = trim(name);
                if name == '*' then fallback = v;
                elseif keys[lower(name)] then return v; end
            end
        end
    end
    if fallback then return fallback; end
    local p = w.pet();
    return nil, p and ('No choice for %s.'):format(p.name) or 'No pet.';
end

-- A pet move's name (the game's, else the server's).
local function moveName(w, m) return (w.moveName and w.moveName(m)) or m.name; end

local function placeholder(tag, w)
    local t = lower(tag);
    local cls, which = t:match('^bp%.(%a+)%.(%w+)$');
    if t == 'bp.astral' or cls then
        local p = w.pet();
        if not p or p.name == '' then return nil, 'No pet.'; end
        if not M.isAvatar(p.name) then return nil, ('%s has no Blood Pacts.'):format(p.name); end
        if t == 'bp.astral' then
            for id in pairs(petmoves()) do
                local m = M.move(id);
                if m.astral and m.avatar and lower(m.avatar) == lower(p.name) then return moveName(w, m); end
            end
            return nil, ('%s has no Astral Flow pact.'):format(p.name);
        end
        if cls ~= 'rage' and cls ~= 'ward' then return nil; end
        local list = M.pacts(p.name, cls);
        local label = cls == 'rage' and 'Rage' or 'Ward';
        if which == 'last' then
            for i = #list, 1, -1 do if w.hasMove(list[i]) then return moveName(w, list[i]); end end
            return nil, ('%s: no %s learned yet.'):format(p.name, label);
        end
        local n = tonumber(which);
        if not n then return nil; end
        local m = list[n];
        if not m then return nil, ('%s has no %s %d.'):format(p.name, label, n); end
        if not w.hasMove(m) then return nil, ('%s: %s %d not learned yet.'):format(p.name, label, n); end
        return moveName(w, m);
    end
    local r = t:match('^ready%.(%w+)$');
    if r then
        local p = w.pet();
        if not p or p.name == '' then return nil, 'No pet.'; end
        local list = {};
        for id in pairs(petmoves()) do
            local m = M.move(id);
            if m.class == 'ready' and w.hasMove(m) then list[#list + 1] = m; end
        end
        table.sort(list, function (a, b) return a.id < b.id; end);
        local m = (r == 'last') and list[#list] or list[tonumber(r) or 0];
        if not m then return nil, ('%s has no Ready %s.'):format(p.name, r); end
        return moveName(w, m);
    end
    if t == 'pet' then
        local p = w.pet();
        if not p or p.name == '' then return nil, 'No pet.'; end
        return p.name;
    end
    if t == 'spirit.day' then return M.SPIRITS[M.DAY_ELEMENT[w.day() or 0]]; end
    if t == 'spirit.weather' then
        local e = w.weather();
        if not e then return nil, 'No weather element now.'; end
        return M.SPIRITS[e];
    end
    return nil;   -- not ours: left for the game
end

---A line with its placeholders filled in: text, or nil and why. skip: an empty choice (the line isn't sent).
function M.expand(s, args, w)
    args = args or {};
    local why;
    s = tostring(s or ''):gsub('%$%$', '\1');
    s = s:gsub('%$([%d%*])', function (k)
        if k == '*' then return table.concat(args, ' '); end
        local v = args[tonumber(k)];
        if v == nil or v == '' then why = why or ('$%s is missing.'):format(k); return ''; end
        return v;
    end);
    if why then return nil, why; end
    s = s:gsub('{{', '\2');
    local skip = false;
    s = s:gsub('(%b{})', function (b)
        local v, e = choose(b:sub(2, -2), w);
        if not v then why = why or e; return ''; end
        if trim(v) == '' then skip = true; end
        return v;
    end);
    if why then return nil, why; end
    s = s:gsub('<([%a][%w%._]*)>', function (tag)
        local v, e = placeholder(tag, w);
        if v then return v; end
        if e then why = why or e; end
        return nil;
    end);
    if why then return nil, why; end
    s = s:gsub('\1', '$'):gsub('\2', '{');
    return s, nil, skip;
end

-- ------------------------------------------------------------------ conditions

local function cmp(a, op, b)
    if op == '=' then return a == b; elseif op == '!=' then return a ~= b;
    elseif op == '<' then return a < b; elseif op == '<=' then return a <= b;
    elseif op == '>' then return a > b; elseif op == '>=' then return a >= b; end
    return false;
end

-- Whether any of a comma list matches (=) / none does (!=).
local function names(value, have, op)
    local hit = false;
    for v in value:gmatch('[^,]+') do
        if have(lower(unquote(v))) then hit = true; break; end
    end
    if op == '!=' then return not hit; end
    return hit;
end

local function term(T, w, args)
    if T.is then
        local subj = M.expand(T.is, args, w);
        local m = subj and M.moveByName(subj);
        if not m then return false; end
        local k = T.kind;
        if k == 'rage' or k == 'ward' or k == 'ready' then return m.class == k; end
        if k == 'astral' then return m.astral == true; end
        return m.kind == k;
    end
    local key, op = T.key, T.op;
    local value = T.value and M.expand(T.value, args, w) or nil;
    if T.value and not value then return false; end
    if key == 'pet' then
        local p = w.pet();
        if not op then return p ~= nil; end
        return names(value, function (v) return p ~= nil and lower(p.name) == v; end, op);
    elseif key == 'head' or key == 'frame' then
        local h = key == 'head' and w.head() or w.frame();
        return names(value, function (v) return h ~= nil and lower(h) == v; end, op);
    elseif key == 'job' or key == 'sub' then
        local j = key == 'job' and w.job() or w.sub();
        return names(value, function (v) return j ~= nil and lower(j) == v; end, op);
    elseif key == 'buff' then
        return names(value, function (v) return w.buff(v); end, op);
    elseif key == 'ready' then
        return names(value, function (v) return w.ready(v); end, op);
    elseif key == 'target' then
        local k = w.target();
        return names(value, function (v) return k == v; end, op);
    elseif key == 'skillchain' then
        if not op then return w.skillchain() ~= nil; end
        return names(value, function (v) return w.skillchain(v) ~= nil; end, op);
    elseif key == 'burst' then
        return names(value, function (v) return w.burst(v); end, op);
    elseif key == 'day' then
        local d = M.DAYS[w.day() or -1];
        return names(value, function (v) return d ~= nil and lower(d) == v; end, op);
    elseif key == 'weather' then
        local e = w.weather();
        return names(value, function (v) return e ~= nil and lower(e) == v; end, op);
    end
    local n = tonumber(value);
    local have;
    if key == 'maneuvers' then have = w.maneuvers(T.el); else have = w.stat(key); end
    if have == nil or n == nil then return false; end
    return cmp(have, op, n);
end

---Whether a condition holds now.
function M.cond(text, w, args)
    local c = M.parseCond(text);   -- (its values are expanded as each term is checked)
    if not c then return false; end
    for _, all in ipairs(c) do
        local ok = true;
        for _, T in ipairs(all) do
            local v = term(T, w, args);
            if T.neg then v = not v; end
            if not v then ok = false; break; end
        end
        if ok then return true; end
    end
    return false;
end

-- ------------------------------------------------------------------ commands

M.ACTION_VERBS = { pet = true, ja = true, ma = true, ws = true, magic = true, jobability = true, weaponskill = true,
    song = true, ninjutsu = true, item = true };

---An action command with a name of more than one word quoted, as the game needs it
---(/pet Healing Ruby <me> -> /pet "Healing Ruby" <me>).
function M.quoteName(line)
    local verb, rest = line:match('^/(%a+)%s+(.+)$');
    if not verb or not M.ACTION_VERBS[lower(verb)] or rest:find('"', 1, true) then return line; end
    local name, tgt = rest:match('^(.-)%s+(<[^>]*>)%s*$');
    if not name then name = rest; end
    name = trim(name);
    if not name:find('%s') then return line; end
    return ('/%s "%s"%s'):format(verb, name, tgt and (' ' .. tgt) or '');
end

---A command with its target filled in when it names none (/pet "Punch" -> /pet "Punch" <t>); a name of more than
---one word quoted.
function M.withTarget(line, w)
    line = M.quoteName(line);
    local verb, rest = line:match('^/(%a+)%s+(.+)$');
    if not verb or not M.ACTION_VERBS[lower(verb)] or rest:find('<') then return line; end
    local name = unquote(rest);
    local tgt = w.targetFor and w.targetFor(lower(verb), name);
    if not tgt then return line; end
    return ('/%s "%s" %s'):format(verb, name, tgt);
end

-- An action command's verb and name (/ja "Apogee" <me> -> 'ja', 'Apogee').
local function verbName(line)
    local verb, rest = line:match('^/(%a+)%s+(.+)$');
    if not verb then return nil; end
    local name = rest:match('^"([^"]+)"') or rest:match('^(.-)%s+<') or rest;
    return lower(verb), trim(name);
end

-- ------------------------------------------------------------------ a run

-- /xihq debug: a line for each command a run sends, each /if branch and /first pick, and how it ended
-- (xihq-debug.log). M.log is a seam for the tests.
M.log = function (line)
    local okD, d = pcall(require, 'lib.debug');
    if okD and d and d.on then d.log('%s', line); end
end
local function dlog(run, fmt, ...)
    if run.quiet then return; end
    local okF, line = pcall(string.format, fmt, ...);
    if okF then M.log(('macro: %s d%d %s +%.2f'):format(run.name, math.max(0, #run.frames - 1), line,
        (run.t or run.started) - run.started)); end
end
local function ended(run, how)
    if run.quiet or run.logged then return; end
    run.logged = true;
    M.log(('macro: %s %s (%d sent, %.2f s)'):format(run.name, how, run.sent, (run.t or run.started) - run.started));
end

-- What a run says waits a frame, so it comes after the commands it sent before (those wait their turn in the
-- game's command queue): { { w, text } }, said by M.tick (M.flushSaid).
M.said = {};
local function sayLater(run, text)
    if run.quiet or not text then return; end
    M.said[#M.said + 1] = { run.w, text };
end

---Says what runs had to say (the frame after).
function M.flushSaid()
    local list = M.said;
    M.said = {};
    for _, x in ipairs(list) do pcall(x[1].say, x[2]); end
end

local function stop(run, why)
    run.done = true;
    run.why = why;
    ended(run, 'stopped: ' .. tostring(why));
    sayLater(run, why);
end

local function frame(prog, args, id, name)
    return { prog = prog, pc = 1, args = args or {}, id = id, name = name };
end

local function onStack(run, id)
    for _, f in ipairs(run.frames) do if id and f.id == id then return true; end end
    return false;
end

-- Calls macro id (name for what is said) with args: pushed, or the run stopped and why.
local function call(run, id, name, args, after)
    local w = run.w;
    if #run.frames > M.MAX_DEPTH then stop(run, ('Too many nested calls (%s).'):format(name)); return; end
    if onStack(run, id) then
        -- straight back into itself, or round through others (A -> B -> A)
        local via, seen = {}, false;
        for _, f in ipairs(run.frames) do
            if f.id == id then seen = true; elseif seen then via[#via + 1] = f.name; end
        end
        if #via == 0 then stop(run, ('%s calls itself.'):format(name));
        else stop(run, ('%s calls back into itself (via %s).'):format(name, table.concat(via, ', '))); end
        return;
    end
    local text = w.macroText(id);
    if not text then stop(run, ('No macro %s.'):format(name)); return; end
    local why = w.blocked(id);
    if why then stop(run, why); return; end
    local prog = M.parse(text);
    if #prog.errors > 0 then stop(run, ('%s: line %d: %s.'):format(name, prog.errors[1].n, prog.errors[1].msg)); return; end
    w.ran(id);
    dlog(run, 'call %s%s', name, #args > 0 and (' ' .. table.concat(args, ' | ')) or '');
    local f = frame(prog, args, id, name);
    f.after = after;
    run.frames[#run.frames + 1] = f;
end

-- Sends a command (counted); false when the run is at its limit.
local function send(run, cmd, note)
    if #cmd > M.MAX_LINE then stop(run, ('%s: a line is longer than %d characters.'):format(run.name, M.MAX_LINE)); return false; end
    if run.sent >= M.MAX_SENT then stop(run, ('%s: stopped at %d commands.'):format(run.name, M.MAX_SENT)); return false; end
    run.sent = run.sent + 1;
    dlog(run, 'sent "%s"%s', cmd, note and (' (' .. note .. ')') or '');
    run.w.send(cmd, note, run);
    return true;
end

-- The first ready choice of a /first line: what to do ('send', cmd) / ('call', id, name, args), or nil.
local function firstReady(run, alts, args)
    local w = run.w;
    for _, alt in ipairs(alts) do
        local s = M.expand(alt, args, w);
        if s and trim(s) ~= '' then
            s = trim(s);
            if lower(s):match('^/call%s') then
                local words = M.words(s:gsub('^/%a+%s+', ''));
                local id = w.findMacro(words[1]);
                if id and not w.blocked(id) then return 'call', id, words[1], { select(2, unpack(words)) }; end
            elseif s:sub(1, 1) == '/' then
                local verb, name = verbName(s);
                if verb and w.readyCmd(verb, name) then return 'send', M.withTarget(s, w); end
            else
                local cmd = w.commandFor(unquote(s));
                if cmd and w.ready(unquote(s)) then return 'send', cmd; end
            end
        end
    end
    return nil;
end

---Runs a run's lines due now: until it sends a command, waits, or ends.
function M.step(run, now)
    if run.done then return; end
    if now < (run.wakeAt or 0) then return; end
    run.t = now;
    if now - run.started > M.MAX_TIME then stop(run, ('%s: stopped at %d seconds.'):format(run.name, M.MAX_TIME)); return; end
    local w = run.w;
    local sentNow = false;   -- one command a frame: the next waits for the next frame
    for _ = 1, 500 do
        local f = run.frames[#run.frames];
        if not f then run.done = true; ended(run, 'done'); return; end
        local L = f.prog.lines[f.pc];
        if not L then
            table.remove(run.frames);
            if f.after and f.after > 0 then run.wakeAt = now + f.after; return; end
        else
            local op = L.op;
            local function wait(secs)
                if secs and secs > 0 then
                    run.wakeAt = now + secs;
                    if run.wakeAt - run.started > M.MAX_TIME then
                        stop(run, ('%s: stopped, a wait would pass %d seconds.'):format(run.name, M.MAX_TIME));
                    end
                    return true;
                end
                return false;
            end
            if op == 'wait' then
                f.pc = f.pc + 1;
                if wait(L.secs) then return; end
            elseif op == 'if' then
                -- the first branch whose condition holds (an /elif or /else reached from above ends its block)
                local j = f.pc;
                while true do
                    local B = f.prog.lines[j];
                    if B.op == 'else' then dlog(run, 'line %d /if: took /else (line %d)', L.n, B.n); f.pc = j + 1; break; end
                    if B.op == 'end' then dlog(run, 'line %d /if: no branch', L.n); f.pc = j + 1; break; end
                    if M.cond(B.cond, w, f.args) then
                        dlog(run, 'line %d /if: took line %d (%s)', L.n, B.n, tostring(B.cond));
                        w.branch(L.n, B.n, f, run); f.pc = j + 1; break;
                    end
                    j = B.next;
                end
            elseif op == 'elif' or op == 'else' then
                f.pc = L.endAt + 1;   -- the branch above was taken and is done
            elseif op == 'end' then
                f.pc = f.pc + 1;
            elseif op == 'stop' then
                run.done = true;
                ended(run, ('done at /stop (line %d)'):format(L.n));
                return;
            elseif (op == 'send' or op == 'gear' or op == 'slot' or op == 'first') and sentNow then
                return;
            elseif op == 'send' or op == 'gear' then
                local text, why, skip = M.expand(op == 'gear' and L.what or L.text, f.args, w);
                if not text then stop(run, why); return; end
                f.pc = f.pc + 1;
                if not skip then
                    local cmd, note = text, nil;
                    if op == 'gear' then
                        local n, gwhy = w.gearSet(unquote(text), run);
                        if not n then stop(run, gwhy); return; end
                        cmd, note = '/equipset ' .. n, unquote(text);
                    else
                        cmd = M.withTarget(trim(text), w);
                    end
                    if not send(run, cmd, note) then return; end
                    sentNow = true;
                    if wait(L.after) then return; end
                end
            elseif op == 'call' then
                local name, why = M.expand(L.name, f.args, w);
                if not name then stop(run, why); return; end
                local args = {};
                for i, a in ipairs(L.args) do
                    local v, e = M.expand(a, f.args, w);
                    if not v then stop(run, e); return; end
                    args[i] = v;
                end
                local id, ferr = w.findMacro(name);
                if not id then stop(run, ferr); return; end
                f.pc = f.pc + 1;
                call(run, id, name, args, L.after);
                if run.done then return; end
            elseif op == 'slot' then
                f.pc = f.pc + 1;
                local a, why = w.slot(L.bar, L.slot);
                if not a then stop(run, why); return; end
                if a.kind == 'macro' then
                    call(run, a.id, a.name or 'macro', {}, L.after);
                    if run.done then return; end
                else
                    if run.sent >= M.MAX_SENT then stop(run, ('%s: stopped at %d commands.'):format(run.name, M.MAX_SENT)); return; end
                    run.sent = run.sent + 1;
                    dlog(run, 'sent "(press) %s" (/slot %s %d)', tostring(a.name or a.kind), tostring(L.bar), L.slot);
                    w.use(a, run);
                    sentNow = true;
                    if wait(L.after) then return; end
                end
            elseif op == 'first' then
                f.pc = f.pc + 1;
                local what, x, name, args = firstReady(run, L.alts, f.args);
                dlog(run, 'line %d /first: %s', L.n, what == 'send' and ('picked "' .. x .. '"')
                    or what == 'call' and ('picked /call ' .. tostring(name)) or 'nothing ready');
                if what == 'send' then
                    if not send(run, x) then return; end
                    sentNow = true;
                    if wait(L.after) then return; end
                elseif what == 'call' then
                    call(run, x, name, args, L.after);
                    if run.done then return; end
                else
                    sayLater(run, 'Nothing ready.');
                end
            else
                f.pc = f.pc + 1;
            end
        end
        if run.done then return; end
    end
    stop(run, ('%s: too many lines.'):format(run.name));
end

-- Marks that an /if branch was taken (Preview lists them).
local function noop() end

---A new run of a macro's text: { name, frames, sent, started, wakeAt, w }.
function M.newRun(text, name, id, args, w, now)
    w = w or M.world();
    local run = { name = name or 'Macro', id = id, sent = 0, started = now or M.now(), wakeAt = 0, w = w, frames = {} };
    run.gearBefore = w.gearNow and w.gearNow() or nil;
    run.frames[1] = frame(M.parse(text), args, id, run.name);
    return run;
end

local function running(id)
    for _, r in ipairs(M.runs) do if not r.done and id and r.id == id then return true; end end
    return false;
end

---Starts a macro (its id; text and name for one with no id). False and why when it can't.
function M.start(id, args, text, name)
    local w = M.world();
    if id then
        text, name = w.macroText(id), name or w.macroName(id);
        if not text then return false; end
    end
    name = name or 'Macro';
    -- its own red problems first (a cycle is named from here: Run in LoopB's editor says LoopB's line)
    local okB, e = pcall(M.blocking, text, id, w);
    if okB and e then
        local why = ('%s: line %d: %s.'):format(name, e.n, e.msg);
        M.log(('macro: %s refused: %s'):format(name, why));
        w.say(why);
        return false, why;
    end
    if id and running(id) then w.say(('%s is running.'):format(name)); return false; end
    local live = 0;
    for _, r in ipairs(M.runs) do if not r.done then live = live + 1; end end
    if live >= M.MAX_RUNS then w.say('Too many macros running.'); return false; end
    local run = M.newRun(text, name, id, args, w);
    M.log(('macro: %s start%s'):format(name, (args and #args > 0) and (' ' .. table.concat(args, ' | ')) or ''));
    M.runs[#M.runs + 1] = run;
    M.step(run, M.now());   -- its first lines now, as a native macro's
    return true;
end

---Ends every run (why: for the debug log); how many were running.
function M.stopAll(why)
    local n = 0;
    local t = M.now();
    for _, r in ipairs(M.runs) do
        if not r.done then n = n + 1; r.done = true; r.t = t; ended(r, 'stopped: ' .. (why or '/xihq stop')); end
    end
    M.runs = {};
    return n;
end

---Every frame: runs' lines that are due; runs end on zoning or a KO.
function M.tick()
    if #M.said > 0 then M.flushSaid(); end
    if #M.runs == 0 then return; end
    local w = M.world();
    if w.cancelNow and w.cancelNow() then M.stopAll('zoning or KO'); return; end
    local now, keep = M.now(), {};
    for _, r in ipairs(M.runs) do
        M.step(r, now);
        if not r.done then keep[#keep + 1] = r; end
    end
    M.runs = keep;
end

-- ------------------------------------------------------------------ Preview and checks

---What a press would send now, sending nothing: { rows = { { t, cmd, note } }, why (where it stops) }.
function M.preview(text, name, id, args)
    local real = M.world();
    local rows = {};
    local t = 0;
    local w = setmetatable({
        send = function (cmd, note) rows[#rows + 1] = { t = t, cmd = cmd, note = note }; end,
        use = function (a) rows[#rows + 1] = { t = t, cmd = '(press) ' .. tostring(a.name or a.kind), action = a }; end,
        say = noop,
        ran = noop,
        branch = function (ifn, n) rows[#rows + 1] = { t = t, branch = n }; end,
        blocked = function (cid) if cid == id then return nil; end return real.blocked(cid); end,
    }, { __index = real });
    local run = M.newRun(text, name, id, args, w, 0);
    run.quiet = true;
    local prog = run.frames[1].prog;
    if #prog.errors > 0 then
        return { rows = {}, why = ('Line %d: %s.'):format(prog.errors[1].n, prog.errors[1].msg), errors = prog.errors };
    end
    for _ = 1, 200 do
        if run.done then break; end
        if (run.wakeAt or 0) > t then t = run.wakeAt; end
        M.step(run, t);
    end
    local out = {};
    for _, r in ipairs(rows) do if not r.branch then out[#out + 1] = r; end end
    return { rows = out, why = run.why, branches = rows };
end

-- Each /call's name in a text.
local function calls(text)
    local out = {};
    for _, L in ipairs(M.parse(text).lines) do
        if L.op == 'call' and not L.name:find('[%$<{]') then out[#out + 1] = { n = L.n, name = L.name }; end
        if L.op == 'first' then
            for _, alt in ipairs(L.alts) do
                local nm = alt:match('^/[cC][aA][lL][lL]%s+(.+)$');
                if nm then nm = M.words(nm)[1]; if nm and not nm:find('[%$<{]') then out[#out + 1] = { n = L.n, name = nm }; end end
            end
        end
    end
    return out;
end

---Problems with a macro's text: { { n, msg, warn } }, by line. id: the macro's own (for its calls).
function M.check(text, id, w)
    w = w or M.world();
    local prog = M.parse(text);
    local out = {};
    for _, e in ipairs(prog.errors) do out[#out + 1] = { n = e.n, msg = e.msg }; end
    -- calls: to one macro, never back to itself
    local function cycle(start, seen, depth)
        if depth > M.MAX_DEPTH + 1 then return false; end
        local t = w.macroText(start);
        for _, c in ipairs(calls(t or '')) do
            local cid = w.findMacro(c.name);
            if cid == id then return true; end
            if cid and not seen[cid] then
                seen[cid] = true;
                if cycle(cid, seen, depth + 1) then return true; end
            end
        end
        return false;
    end
    -- how deep calls go from a macro (cycles aside): depth, the names on the way
    local function deepest(start, path)
        local best, via = 0, {};
        if #path > M.MAX_DEPTH + 1 then return 0, {}; end
        for _, c in ipairs(calls(w.macroText(start) or '')) do
            local cid = w.findMacro(c.name);
            local seen = cid == id;
            for _, p0 in ipairs(path) do if p0 == cid then seen = true; end end
            if cid and not seen then
                path[#path + 1] = cid;
                local d, v = deepest(cid, path);
                path[#path] = nil;
                if d + 1 > best then best, via = d + 1, { c.name }; for _, x in ipairs(v) do via[#via + 1] = x; end end
            end
        end
        return best, via;
    end
    for _, c in ipairs(calls(text)) do
        local cid, why = w.findMacro(c.name);
        if not cid then out[#out + 1] = { n = c.n, msg = (why or ''):gsub('%.$', '') };
        elseif cid == id or (id and cycle(cid, { [cid] = true }, 1)) then
            out[#out + 1] = { n = c.n, msg = ('%s calls back into this one (it would never end)'):format(c.name) };
        else
            local d, via = deepest(cid, { cid });
            if d + 1 > M.MAX_DEPTH then
                out[#out + 1] = { n = c.n, msg = ('calls go more than %d deep (%s > %s)'):format(M.MAX_DEPTH, c.name,
                    table.concat(via, ' > ')) };
            end
        end
    end
    local total, sends = 0, 0;
    local overTime, overSent = false, false;
    for _, L in ipairs(prog.lines) do
        for _, secs in ipairs({ L.op == 'wait' and L.secs or false, L.after or false }) do
            if secs and secs > M.MAX_TIME then
                out[#out + 1] = { n = L.n, msg = ('a wait over %d seconds (a run stops at %d)'):format(M.MAX_TIME, M.MAX_TIME) };
            elseif secs then
                total = total + secs;
                if total > M.MAX_TIME and not overTime then
                    overTime = true;
                    out[#out + 1] = { n = L.n, msg = ('waits pass %d seconds by here (a run stops at %d)'):format(M.MAX_TIME, M.MAX_TIME), warn = true };
                end
            end
        end
        if L.op == 'send' or L.op == 'gear' or L.op == 'slot' or L.op == 'first' then
            sends = sends + 1;
            if sends > M.MAX_SENT and not overSent then
                overSent = true;
                out[#out + 1] = { n = L.n, msg = ('more than %d commands (a run stops at %d)'):format(M.MAX_SENT, M.MAX_SENT), warn = true };
            end
        end
        if L.op == 'send' then
            if #L.text > M.MAX_LINE then
                out[#out + 1] = { n = L.n, msg = ('longer than %d characters'):format(M.MAX_LINE) };
            end
            local verb = L.text:match('^/(%S+)');
            if not L.text:find('^/') then
                -- ('!' starts a server's command: sent as chat, which is how the server reads it)
                if not L.text:find('^[%$<{!]') then out[#out + 1] = { n = L.n, msg = 'no /: it goes out as chat', warn = true }; end
            elseif verb and not verb:find('[%$<{]') and not M.GAME_COMMANDS[lower(verb)] then
                out[#out + 1] = { n = L.n, msg = ("/%s is not a game command (an add-on's?)"):format(verb), warn = true };
            end
        end
    end
    for _, L in ipairs(prog.lines) do
        if L.op == 'gear' and not L.what:find('[%$<{]') and L.what:lower() ~= 'before' and not w.gearSet(L.what, nil, true) then
            out[#out + 1] = { n = L.n, msg = ('no gear set "%s"'):format(L.what), warn = true };
        end
        local s = L.text or L.what or L.cond or '';
        local n = s:match('<bp%.%a+%.(%d+)>');
        if n and tonumber(n) > 8 then out[#out + 1] = { n = L.n, msg = 'no avatar has that many pacts', warn = true }; end
    end
    table.sort(out, function (a, b) return a.n < b.n; end);
    return out;
end

-- One /call piece ("/call Name args", leading spaces kept) with old renamed new: piece, 1 / piece, 0.
local function renameCall(seg, old, new)
    local pre, rest = seg:match('^(%s*/[cC][aA][lL][lL]%s+)(.*)$');
    if not pre then return seg, 0; end
    local name, tail;
    if rest:sub(1, 1) == '"' then name, tail = rest:match('^"([^"]*)"(.*)$');
    else name, tail = rest:match('^(%S+)(.*)$'); end
    if not name or lower(name) ~= lower(old) then return seg, 0; end
    return pre .. (new:find('%s') and ('"' .. new .. '"') or new) .. tail, 1;
end

---A macro's text with its calls to old calling new (/call lines and /first choices): text, how many.
function M.renameCalls(text, old, new)
    local out, n, pos = {}, 0, 1;
    text = tostring(text or '');
    while true do
        local e = text:find('\n', pos, true);
        local line = text:sub(pos, e and e - 1 or #text);
        local pre, rest = line:match('^(%s*/[fF][iI][rR][sS][tT]%s+)(.*)$');
        if pre then
            rest = rest:gsub('[^|]+', function (seg) local v, k = renameCall(seg, old, new); n = n + k; return v; end);
            line = pre .. rest;
        else
            local k;
            line, k = renameCall(line, old, new);
            n = n + k;
        end
        out[#out + 1] = line;
        if not e then break; end
        pos = e + 1;
    end
    return table.concat(out, '\n'), n;
end

---The first problem that keeps a macro from running (not a warning): { n, msg }, or nil.
function M.blocking(text, id, w)
    for _, e in ipairs(M.check(text, id, w)) do if not e.warn then return e; end end
    return nil;
end

---The actions a macro would use now (its resolved lines): { { verb, name } } (for recasts and skillchains).
function M.actions(text, name, id)
    local ok, p = pcall(M.preview, text, name, id);
    local out = {};
    if not ok or not p then return out; end
    for _, r in ipairs(p.rows) do
        if r.action then out[#out + 1] = { action = r.action };
        else
            local verb, nm = verbName(r.cmd or '');
            if verb and M.ACTION_VERBS[verb] then out[#out + 1] = { verb = verb, name = nm }; end
        end
    end
    return out, p.why;
end

-- ------------------------------------------------------------------ the game

local function game() return require('modules.ui.game'); end
local function pets() return require('modules.ui.pethotbar'); end
local function ok(f, ...) local s, v = pcall(f, ...); if s then return v; end return nil; end

-- Status names, read once: [lower name] = { ids }.
local buffIds;
local function buffsNamed(name)
    if not buffIds then
        buffIds = {};
        for id = 0, 1023 do
            local n = ok(game().buffName, id);
            if type(n) == 'string' and n ~= '' then
                local k = lower(n);
                buffIds[k] = buffIds[k] or {};
                table.insert(buffIds[k], id);
            end
        end
    end
    return buffIds[lower(name)];
end

-- An action you have, by name: spells, abilities, weapon skills, pet moves.
local function actionNamed(name)
    local g = game();
    local a = g.actionByName('ma', name) or g.actionByName('ab', name);
    if a then return a; end
    local e = ok(function () return pets().abilities().byName[name]; end);
    if not e then
        for n, v in pairs(ok(function () return pets().abilities().byName; end) or {}) do
            if lower(n) == lower(name) then e = v; break; end
        end
    end
    if e then return { kind = 'pet', id = e.id, name = e.name, timer = e.timer, type = e.type }; end
    return nil;
end

local function readyAction(a)
    if not a then return false; end
    local g = game();
    if a.kind == 'pet' then
        local m = M.moveByName(a.name or '');
        if m and not pets().petHas(a.id) then return false; end
        if m and m.class == 'ready' and (ok(pets().readyCharges) or 0) < math.max(1, m.charges or 1) then return false; end
        if not m and not pets().knows(a.id) and not (pets().PET_VERBS[a.name or '']) then return false; end
    end
    local left = ok(g.recast, a) or 0;
    if left > 0 then return false; end
    local me = g.me();
    if me then
        local full = ok(g.resolve, { kind = a.kind, id = a.id, name = a.name }) or {};
        if (full.mp or 0) > 0 and me.mp < full.mp then return false; end
        if a.kind == 'ws' and me.tp < 1000 then return false; end
        if (full.tp or 0) > 0 and me.tp < full.tp then return false; end
    end
    return true;
end

---The world as the game has it.
function M.defaultWorld()
    local W = {};
    W.say = function (s) game().say(s); end
    W.send = function (cmd) game().run(cmd); end
    W.use = function (a) game().use(a); end
    W.ran = function (id) game().macroRan[id] = game().now(); end
    W.branch = noop;
    W.macroText = function (id) local m = game().macro(id); return m and (m.text or '') or nil; end
    W.macroName = function (id)
        local m = game().macro(id);
        return m and ((m.name and m.name ~= '') and m.name or ('Macro ' .. id)) or nil;
    end
    W.findMacro = function (name)
        local found;
        for _, m in ipairs(game().macroList()) do
            if lower(m.name) == lower(name) then
                if found then return nil, ('Two macros are named %s.'):format(name); end
                found = m.id;
            end
        end
        if not found then return nil, ('No macro named %s.'):format(name); end
        return found;
    end
    W.blocked = function (id) return game().macroBlocked(id); end
    W.pet = function () return ok(pets().pet); end
    -- A move of lib/petmoves as the client has it: its entry in the pet bars' list of abilities (by name), whose
    -- id is the one the server's pet command list (HasPetCommand) is read by. lib/petmoves keeps the server's
    -- abilityId, which is 0x200 below it.
    local function clientMove(m)
        local list = ok(function () return pets().abilities(); end);
        if not list then return nil; end
        local e = list.byName[m.name];
        if e then return e; end
        for n, v in pairs(list.byName) do if lower(n) == lower(m.name) then return v; end end
        return nil;
    end
    W.clientMove = clientMove;
    ---Whether your pet has a move now (the server's list for the pet out).
    W.hasMove = function (m)
        local e = clientMove(m);
        local has;
        if e then has = ok(pets().petHas, e.id) == true;
        else has = ok(pets().petHas, m.id + 0x200) == true or ok(pets().petHas, m.id) == true; end
        if not has then
            M.log(('macro: %s not in the pet list (id %s)'):format(m.name, e and tostring(e.id) or (m.id + 0x200 .. '/' .. m.id)));
        end
        return has;
    end
    W.petHas = function (id) return ok(pets().petHas, id) == true; end
    W.moveName = function (m)
        local e = clientMove(m);
        return e and e.name or nil;
    end
    W.head = function ()
        local p = ok(function () return rawget(rawget(pets().S and pets().S() or {}, 'pet_pup') or {}, 'head'); end);
        return p and ok(pets().partName, p, 'Head') or nil;
    end
    W.frame = function ()
        local p = ok(function () return rawget(rawget(pets().S and pets().S() or {}, 'pet_pup') or {}, 'frame'); end);
        return p and ok(pets().partName, p, 'Frame') or nil;
    end
    W.job = function () local me = game().me(); return me and game().job(me.job) or nil; end
    W.sub = function () local me = game().me(); return me and game().job(me.sub) or nil; end
    W.buff = function (name)
        local ids = buffsNamed(name);
        if not ids then return false; end
        for _, b in ipairs(game().buffs()) do
            for _, id in ipairs(ids) do if b == id then return true; end end
        end
        return false;
    end
    W.stat = function (k)
        if k == 'distance' then return ok(game().targetDistance); end   -- your target's, in yalms
        local me = game().me();
        if not me then return nil; end
        if k == 'level' then return me.level; elseif k == 'hp' then return me.hp; elseif k == 'hpp' then return me.hpp;
        elseif k == 'mp' then return me.mp; elseif k == 'mpp' then return me.mpp; elseif k == 'tp' then return me.tp;
        elseif k == 'charges' then return ok(pets().readyCharges) or 0;
        elseif k == 'pethpp' or k == 'pettp' then
            local p = ok(pets().pet);
            if not p then return nil; end
            return ok(function ()
                local mm = AshitaCore:GetMemoryManager();
                if k == 'pethpp' then return mm:GetEntity():GetHPPercent(p.index); end
                local pl = mm:GetPlayer();
                return pl.GetPetTP and pl:GetPetTP() or nil;
            end);
        end
        return nil;
    end
    W.maneuvers = function (el)
        if el then return ok(pets().maneuvers, el:sub(1, 1):upper() .. el:sub(2) .. ' Maneuver') or 0; end
        local n = 0;
        for _, e in ipairs(pets().ELEMENTS) do n = n + (ok(pets().maneuvers, e .. ' Maneuver') or 0); end
        return n;
    end
    W.ready = function (name) return readyAction(actionNamed(unquote(name))); end
    W.readyCmd = function (verb, name)
        if not M.ACTION_VERBS[verb] then return true; end
        if verb == 'item' then return true; end
        return readyAction(actionNamed(name));
    end
    W.commandFor = function (name)
        local a = actionNamed(name);
        if not a then return nil; end
        local full = ok(game().resolve, { kind = a.kind, id = a.id, name = a.name }) or a;
        full.kind, full.name = full.kind or a.kind, full.name or a.name;
        return game().command(full, ok(game().targetIndex) or 0);
    end
    W.targetFor = function (verb, name)
        local a = actionNamed(name);
        if not a then return nil; end
        local full = ok(game().resolve, { kind = a.kind, id = a.id, name = a.name }) or {};
        if a.kind == 'ws' or verb == 'ws' or verb == 'weaponskill' then return '<t>'; end
        return game().targetFor(full.targets, ok(game().targetIndex) or 0);
    end
    W.target = function ()
        local g = game();
        local idx = ok(g.targetIndex) or 0;
        if idx == 0 then return 'none'; end
        local me = g.me();
        if me and me.index == idx then return 'me'; end
        local p = ok(pets().pet);
        if p and p.index == idx then return 'pet'; end
        if idx >= 0x700 then return 'pet'; end
        if g.isPlayerIndex(idx) then return 'player'; end
        local e = ok(g.entity, idx);
        if e and e.isMob then return 'enemy'; end
        return 'npc';
    end
    W.skillchain = function (prop)
        local sc = require('modules.ui.skillchain');
        local c = ok(sc.on, ok(sc.target));
        if not c or not prop then return c; end
        if c.name and lower(c.name) == lower(prop) then return c; end
        for _, p in ipairs(c.props or {}) do if lower(p) == lower(prop) then return c; end end
        return nil;
    end
    W.burst = function (el)
        local sc = require('modules.ui.skillchain');
        local c = ok(sc.on, ok(sc.target));
        local e = sc.ELEMENT_OF[el:sub(1, 1):upper() .. el:sub(2)];
        if not c or not e then return false; end
        return ok(sc.withElement, c, e) ~= nil;
    end
    W.day = function ()
        local base = 1009810800;
        local vmin = (os.time() - base) / 60 * 25;
        return math.floor(vmin / 1440) % 8;
    end
    W.weather = function ()
        local cur = ok(function () return require('modules.ui.weather').current(); end);
        return cur and cur.element or nil;
    end
    W.gearNow = function () return require('modules.ui.gearsets').last; end
    W.gearSet = function (what, run, quiet)
        local gs = require('modules.ui.gearsets');
        if lower(what) == 'before' then
            local n = run and run.gearBefore;
            if n then return n; end
            return nil, 'No gear set before this macro.';
        end
        local n = tonumber(what);
        if n then return n; end
        for _, s in ipairs(ok(gs.list) or {}) do
            local nm = type(s) == 'table' and (s.name or (s.set and s.set.name));
            local num = type(s) == 'table' and (s.n or s.id or s.index);
            if nm and lower(nm) == lower(what) and num then return num; end
        end
        return nil, ('No gear set "%s".'):format(what);
    end
    W.slot = function (bar, n)
        local hb = require('modules.ui.hotbars');
        local set = bar;
        if tonumber(bar) then set = hb.shown and hb.shown(bar) or bar; end
        local slot = hb.get(set, n);
        if not slot then return nil, ('Hotbar %s, slot %d is empty.'):format(tostring(bar), n); end
        local a = game().resolve(slot);
        if not a then return nil, ('Hotbar %s, slot %d is empty.'):format(tostring(bar), n); end
        return a;
    end
    W.cancelNow = function ()
        local z = ok(function () return require('modules.ui.zoning').zoning(); end);
        if z then return true; end
        local me = game().me();
        return me ~= nil and me.hpMax > 0 and me.hp == 0;
    end
    return W;
end

-- ------------------------------------------------------------------ pet moves through a macro

-- S.pet_opts.through[job] = { move = macro id, summon = macro id }: a pet move (a Blood Pact, a Ready move)
-- or a summon pressed anywhere runs that macro with its name as $1, instead of being sent as it is.
M.S = function () return require('modules.ui.hotbars').S; end
M.petJob = function () local ok2, j = pcall(function () return pets().petJob(); end); return ok2 and j or nil; end
M.isSummon = function (id)
    local s = ok(function () return AshitaCore:GetResourceManager():GetSpellById(id); end);
    return s ~= nil and s.Skill == 38;
end

---The macro (id) a job's pet moves ('move') or summons ('summon') run through, or nil.
function M.through(job, what)
    local o = M.S() and rawget(M.S(), 'pet_opts');
    local t = type(o) == 'table' and rawget(o, 'through');
    local j = type(t) == 'table' and rawget(t, job);
    return type(j) == 'table' and tonumber(rawget(j, what)) or nil;
end

function M.setThrough(job, what, id)
    local S = M.S();
    if not S or not job then return; end
    S.pet_opts = type(rawget(S, 'pet_opts')) == 'table' and S.pet_opts or {};
    S.pet_opts.through = type(rawget(S.pet_opts, 'through')) == 'table' and S.pet_opts.through or {};
    local j = type(rawget(S.pet_opts.through, job)) == 'table' and S.pet_opts.through[job] or {};
    j[what] = id;
    S.pet_opts.through[job] = j;
    local hb = require('modules.ui.hotbars');
    if hb.saved then hb.saved(); end
end

---The macro an action pressed runs through, or nil: a Blood Pact or Ready move, a summon (SMN).
function M.throughFor(a)
    if not a then return nil; end
    local job = M.petJob();
    if not job then return nil; end
    if a.kind == 'pet' and M.moveByName(a.name or '') then return M.through(job, 'move'); end
    if a.kind == 'ma' and job == 'SMN' and M.isSummon(a.id) then return M.through(job, 'summon'); end
    return nil;
end

local live;
---The world runs read (tests set M.world to their own).
function M.world()
    if not live then live = M.defaultWorld(); end
    return live;
end

return M;
