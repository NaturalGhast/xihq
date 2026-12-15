--[[
* XIHQ - speech as FFXIV shows it: balloons over the heads of whoever speaks nearby, the BattleTalk window
* for what enemies (and allies, while you fight) say, and the style of each line's box. The NPC dialogue
* window of an event (windows/talk.lua) takes its box and style from here too.
*
* FFXIV's own pieces (imported from your FFXIV client, theme.lua) are its MiniTalk balloons (round, and
* the cloud-edged one for thoughts, with the tail that points at the speaker), its Talk window boxes
* (plain, soft-edged, dark for narration, and the spiked one for shouting) and its BattleTalk boxes.
* Without the import the same shapes are drawn in the same colours.
*
* Which style a line gets (M.style), in this order:
*   1. no speaker (narration, the game telling you something)      -> narration (dark box, no balloon)
*   1b. who speaks (lib/speakers.lua):
*       a god, an avatar, a primal, Promathia's servants             -> ethereal (FFXIV's rough-edged box)
*       a voice heard, not seen ("Mysterious Voice", "???")         -> voice (FFXIV's dark pill: telepathy)
*       a construct or an automaton (Alexander, cardians, golems...) -> mechanical (FFXIV's navy box, as its
*       machines speak)
*   2. a shout or yell (the channel)                                -> shout
*   3. the whole line in ( ) - someone thinking                     -> thought
*   4. "!!", or a "!" with its letters mostly capitals (4 or more)  -> shout
*   5. a line that starts with "..." and has no ! or ?              -> thought
*   6. anything else                                                -> say (the plain round balloon)
* Where it shows (M.route), outside events (in an event the talk window has NPC lines):
*   emotes: nowhere (the log has them, as in FFXIV);
*   an enemy speaking: the BattleTalk window;
*   an NPC, trust or pet speaking while you fight (engaged): the BattleTalk window;
*   anyone else (NPCs, trusts, pets, players' say / shout / yell): a balloon over their head, while they
*   are on screen within M.RANGE yalms. Not found nearby: only the log has it.
*   A balloon whose speaker is behind a wall (the zone's collision mesh, lib/ximesh.lua) fades out until
*   they can be seen again.
* A line stays M.duration(text) seconds (longer lines longer), fading in and out. Lines that come together
* (within M.TOGETHER seconds: the server sends a speech as several lines at once) are shown in turn, each for
* its own time; a line that comes later replaces what was said.
* Only what the game shows as spoken makes a balloon: a line another add-on hid from the log makes none, nor
* does the game's own copy of a command you sent ("!" server commands, "/" commands; M.command).
*
* Settings (settings.ui, all on unless set false): balloons (over heads), balloons_players (players' say,
* shout and yell too), battle_talk (the BattleTalk window; off: those are balloons), talk_styles (shout and
* thought styles; off: every line plain).
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local speakers = require('lib.speakers');

local M = { list = {}, battle = nil, S = nil, RANGE = 35, MAX = 8 };

-- ---------------------------------------------------------------- choosing

local THOUGHT_DOTS = { '^%.%.%.', '^\226\128\166' };   -- "..." and the one-character ellipsis

---The style of a line: 'say', 'shout', 'thought' or 'narration'. info: { name, text, channel }.
---True for an otherworldly speaker (a god, an avatar, a voice: lib/speakers.lua), by name alone.
function M.otherworldly(name)
    local st = speakers.of({ name = name });
    return st == 'ethereal' or st == 'voice';
end

---info: { name, text, channel, kind, mine, job } (kind, mine, job: who speaks, lib/speakers.lua).
function M.style(info)
    local text = tostring(info.text or ''):gsub('^%s+', ''):gsub('%s+$', '');
    if not info.name or info.name == '' then return 'narration'; end
    if not (M.S and rawget(M.S, 'talk_styles') == false) then
        local own = speakers.of(info);
        if own then return own; end
    end
    if info.channel == 'shout' or info.channel == 'yell' then return 'shout'; end
    if M.S and rawget(M.S, 'talk_styles') == false then return 'say'; end
    if text:match('^%(.*%)$') then return 'thought'; end
    if text:find('!!', 1, true) then return 'shout'; end
    if text:find('!', 1, true) then
        local _, caps = text:gsub('%u', '');
        local _, lows = text:gsub('%l', '');
        if caps >= 4 and caps >= (caps + lows) * 0.7 then return 'shout'; end
    end
    if not text:find('[!?]') then
        for _, p in ipairs(THOUGHT_DOTS) do
            if text:match(p) then return 'thought'; end
        end
    end
    return 'say';
end

---What someone is, from the game's entity list: 'player', 'trust', 'pet', 'mob' or 'npc'.
---i: entity index; spawn: its spawn flags; party: { [index] = true } of the party; pet: your pet's index.
function M.kind(i, spawn, party, me, pet)
    spawn = spawn or 0;
    local mob = bit.band(spawn, 0x10) ~= 0;
    if i == me then return 'player'; end
    if i ~= 0 and i == pet then return 'pet'; end
    if party and party[i] then return (i >= 0x400 and i < 0x700) and 'player' or 'trust'; end
    if mob then return 'mob'; end
    if i >= 0x400 and i < 0x700 then return 'player'; end
    if i >= 0x700 then return 'pet'; end
    return 'npc';
end

---Where a line shows: 'balloon', 'battle' or nil (only in the log). info: { channel, kind, engaged }.
function M.route(info)
    local S = M.S;
    local function on(k) return S == nil or rawget(S, k) ~= false; end
    if info.channel == 'emote' then return nil; end
    local fromPlayer = info.channel == 'say' or info.channel == 'shout' or info.channel == 'yell';
    if fromPlayer and not on('balloons_players') then return nil; end
    local battle = on('battle_talk') and not fromPlayer
        and (info.kind == 'mob' or (info.engaged and (info.kind == 'npc' or info.kind == 'trust' or info.kind == 'pet')));
    if battle then return 'battle'; end
    if not on('balloons') then return nil; end
    return 'balloon';
end

---Seconds a line stays: 3, and a little more for each letter, at most 10.
function M.duration(text)
    return math.max(3, math.min(10, 2.5 + #tostring(text or '') * 0.055));
end

-- ---------------------------------------------------------------- the game

local function mm() return AshitaCore:GetMemoryManager(); end

---Finds who is speaking, by name: { index, kind } of the nearest one so named (nil: nobody near).
function M.find(name)
    local ok, r = pcall(function ()
        local ent, party = mm():GetEntity(), mm():GetParty();
        local me = party and party:GetMemberTargetIndex(0) or 0;
        if not ent or me == 0 then return nil; end
        local members = {};
        for k = 0, 5 do
            local idx = party:GetMemberTargetIndex(k) or 0;
            if idx ~= 0 then members[idx] = true; end
        end
        local pet = ent.GetPetTargetIndex and ent:GetPetTargetIndex(me) or 0;
        local mx, my = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
        -- the one you just talked to, when so named (two Moogles side by side: the one you spoke to)
        local lt = M.lastTalk;
        if lt and M.now() - lt.t < M.TALK_WINDOW and ent:GetName(lt.index) == name
            and (ent:GetRenderFlags0(lt.index) or 0) ~= 0 then
            local d = math.sqrt((ent:GetLocalPositionX(lt.index) - mx) ^ 2 + (ent:GetLocalPositionY(lt.index) - my) ^ 2);
            if d <= M.RANGE then
                return { index = lt.index, kind = M.kind(lt.index, ent:GetSpawnFlags(lt.index), members, me, pet), dist = d,
                    mine = pet ~= 0 and lt.index == pet };
            end
        end
        local best, bestD;
        for i = 0, 0x8FF do
            if ent:GetName(i) == name and (ent:GetRenderFlags0(i) or 0) ~= 0 then
                local d = math.sqrt((ent:GetLocalPositionX(i) - mx) ^ 2 + (ent:GetLocalPositionY(i) - my) ^ 2);
                if not bestD or d < bestD then best, bestD = i, d; end
            end
        end
        if not best or bestD > M.RANGE then return nil; end
        return { index = best, kind = M.kind(best, ent:GetSpawnFlags(best), members, me, pet), dist = bestD,
            mine = pet ~= 0 and best == pet };
    end);
    return ok and r or nil;
end
---Your main job (0: not known).
M.job = function ()
    local ok, j = pcall(function () return mm():GetPlayer():GetMainJob(); end);
    return ok and tonumber(j) or 0;
end

---The style of a line from someone, found by name nearby (M.find): who it is counts (lib/speakers.lua).
function M.styleFor(name, text, channel, who)
    return M.style({ name = name, text = text, channel = channel, kind = who and who.kind, mine = who and who.mine,
        job = who and who.mine and M.job() or nil });
end
M.engaged = function ()
    local ok, r = pcall(function ()
        local idx = mm():GetParty():GetMemberTargetIndex(0);
        return idx ~= 0 and mm():GetEntity():GetStatus(idx) == 1;
    end);
    return ok and r == true;
end
M.now = function () return os.clock(); end

-- ---------------------------------------------------------------- the NPC you talk to
-- The server can send an NPC's words as "say, speaker not shown" (chat packet 0x017, type 13): the log prints
-- them with no "Name : " in front, but the packet carries the name. Those are read from the packet
-- (windows/talk.lua) and said over that NPC; one that names nobody, over the NPC you just talked to.
M.NS_SAY = 13;
M.TALK_WINDOW = 10;   -- seconds a talk (packet 0x01A) counts as "the NPC you're talking to"
M.lastTalk = nil;     -- { index, t }

---packet_out: a talk to an NPC (0x01A, category 0) is remembered.
function M.packet_out(e)
    if e.id ~= 0x1A then return; end
    local d = e.data;
    if type(d) ~= 'string' or #d < 0x0C then return; end
    if d:byte(0x0B) + d:byte(0x0C) * 256 ~= 0 then return; end   -- an action other than talking
    M.lastTalk = { index = d:byte(0x09) + d:byte(0x0A) * 256, t = M.now() };
end

M.NAME_MAX = 15;   -- the bytes a chat packet has for a name: longer names come cut ("Whispering Tort")

---The whole name of one whose name a packet cut short (raw: the packet's bytes; name: them as text): the NPC
---you just talked to, else the nearest one whose name starts so. Shorter names are whole as they are.
function M.fullName(raw, name)
    if type(name) ~= 'string' or name == '' or #tostring(raw or name) < M.NAME_MAX then return name; end
    local t = M.talkedTo();
    if t and #t > #name and t:sub(1, #name) == name then return t; end
    local ok, r = pcall(function ()
        local ent, party = mm():GetEntity(), mm():GetParty();
        local me = party and party:GetMemberTargetIndex(0) or 0;
        if not ent or me == 0 then return nil; end
        local mx, my = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
        local best, bestD;
        for i = 0, 0x8FF do
            local n = ent:GetName(i);
            if type(n) == 'string' and #n > #name and n:sub(1, #name) == name and (ent:GetRenderFlags0(i) or 0) ~= 0 then
                local d = (ent:GetLocalPositionX(i) - mx) ^ 2 + (ent:GetLocalPositionY(i) - my) ^ 2;
                if not bestD or d < bestD then best, bestD = n, d; end
            end
        end
        return best;
    end);
    return ok and r or name;
end

---The name of the NPC you just talked to, or nil.
function M.talkedTo()
    local lt = M.lastTalk;
    if not lt or M.now() - lt.t >= M.TALK_WINDOW then return nil; end
    local ok, n = pcall(function () return mm():GetEntity():GetName(lt.index); end);
    return ok and type(n) == 'string' and n ~= '' and n or nil;
end

---A chat packet (0x017) as the server sent it: its type, the sender's name and the words (raw bytes).
---(The words start at 0x18; the chatfix add-on moves them to 0x17 in what the game gets: either is read.)
function M.chatPacket(d)
    if type(d) ~= 'string' or #d < 0x18 then return nil; end
    local name = d:sub(0x09, 0x17):match('^[^%z]*');
    local words = d:sub(0x18):gsub('^%z+', ''):match('^[^%z]*');
    return d:byte(0x05), name, words;
end

-- A player's yell: "Name[Zone]: words"; say and shout: "Name : words".
local function speakerOf(plain)
    local n, w = plain:match('^([%a]+)%[[^%]]*%]%s*:%s*(.*)$');
    if n then return n, w; end
    n, w = plain:match('^([^:\n]-)%s+:%s+(.*)$');
    if n and #n > 0 and #n <= 40 then return n, w; end
    return nil, plain;
end
M.speakerOf = speakerOf;

---True for words of your own that are a command, not speech: the game prints its own copy of what you
---send ("Name : !hcicons"), but "!" lines go to the server's commands and nobody hears them.
function M.command(text)
    return tostring(text or ''):match('^%s*[!/]') ~= nil;
end

---A line heard outside an event: name, its words, and its channel ('npc', 'say', 'shout', 'yell', 'emote').
---Shows it where M.route says. Returns the entry made (or nil).
function M.heard(name, text, channel)
    if not name or text == nil or text == '' then return nil; end
    if M.S and (M.S.enabled == false) then return nil; end
    local t = M.now();
    -- the game sends some lines twice (copies in other modes): once is enough
    local function said(b)
        if b.name ~= name then return false; end
        if b.text == text and t - b.born < 1.5 then return true; end
        for _, q in ipairs(b.queue or {}) do
            if q.text == text then return true; end
        end
        return false;
    end
    for _, b in ipairs(M.list) do
        if said(b) then return nil; end
    end
    if M.battle and said(M.battle) then return nil; end
    local who = M.find(name);
    local where = M.route({ channel = channel, kind = who and who.kind, engaged = M.engaged() });
    if where == nil then return nil; end
    if where == 'balloon' and not who then return nil; end   -- nobody near to say it over
    local b = { name = name, text = text, style = M.styleFor(name, text, channel, who),
        born = t, life = M.duration(text), index = who and who.index, kind = who and who.kind, came = t };
    -- lines that come together: after the one up now, in turn
    local function together(o)
        if not o or o.name ~= name or t - (o.came or o.born) >= M.TOGETHER then return nil; end
        o.queue = o.queue or {};
        o.queue[#o.queue + 1] = { text = text, style = b.style };
        o.came = t;
        return o.queue[#o.queue];
    end
    if where == 'battle' then
        local q = together(M.battle);
        if q then return q; end
        M.battle = b;
    else
        for _, o in ipairs(M.list) do
            local q = together(o);
            if q then return q; end
        end
        for i = #M.list, 1, -1 do   -- one balloon each: what they say now replaces what they said
            if M.list[i].name == name then table.remove(M.list, i); end
        end
        M.list[#M.list + 1] = b;
        while #M.list > M.MAX do table.remove(M.list, 1); end
    end
    return b;
end

---How visible an entry is now (0..1): fading in for 0.2 s, out over its last 0.4 s; nil when it's over.
M.TOGETHER = 1.0;   -- seconds: lines this close are one speech, shown in turn

---An entry whose line is over goes on to the next that came with it: true when it did.
function M.next(b, t)
    if not b.queue or #b.queue == 0 or t - b.born < b.life then return false; end
    local q = table.remove(b.queue, 1);
    b.text, b.style, b.born, b.life, b.layout = q.text, q.style, t, M.duration(q.text), nil;
    return true;
end

function M.alpha(b, t)
    local age = t - b.born;
    if age >= b.life then return nil; end
    return math.max(0, math.min(1, age / 0.2, (b.life - age) / 0.4));
end

-- ---------------------------------------------------------------- the boxes

-- FFXIV's pieces: { interface, part list, index }; e: the edges (100% pixels) kept when stretched; m: the
-- piece's own shadow and rim around its body (left, top, right, bottom, 100% pixels). Boxes are placed by
-- their body: the piece is drawn that much larger, so the words sit where FFXIV's do.
M.P = {
    balloon   = { 'MiniTalk', 1, 1, e = { 20, 14, 20, 14 }, m = { 4, 2, 5, 8 } },
    thought   = { 'MiniTalk', 1, 3, e = { 22, 15, 22, 15 }, m = { 4, 3, 4, 7 } },
    tail      = { 'MiniTalk', 1, 2 },
    talk      = {
        say       = { 'Talk', 2, 1, e = { 60, 40, 60, 40 }, m = { 14, 16, 14, 26 } },
        thought   = { 'Talk', 2, 2, e = { 70, 40, 70, 40 }, m = { 12, 17, 12, 27 } },
        narration = { 'Talk', 2, 3, e = { 40, 40, 40, 40 }, m = { 0, 22, 0, 27 } },
        shout     = { 'Talk', 3, 2, e = { 80, 45, 80, 45 }, m = { 21, 20, 14, 20 } },
        ethereal  = { 'Talk', 3, 4, e = { 60, 40, 60, 40 }, m = { 30, 15, 31, 26 } },
        voice     = { 'Talk', 3, 6, e = { 60, 40, 60, 40 }, m = { 12, 20, 13, 26 } },
        mechanical = { 'Talk', 3, 1, e = { 40, 30, 40, 30 }, m = { 21, 14, 21, 20 } },
    },
    battle    = {
        say       = { 'BattleTalk', 1, 1, e = { 24, 18, 24, 18 }, m = { 5, 3, 4, 10 } },
        mob       = { 'BattleTalk', 1, 2, e = { 24, 18, 24, 18 }, m = { 3, 1, 3, 6 } },
        narration = { 'BattleTalk', 1, 3, e = { 24, 18, 24, 18 }, m = { 3, 1, 3, 8 } },
        shout     = { 'Talk', 3, 2, e = { 80, 45, 80, 45 }, m = { 21, 20, 14, 20 } },
        ethereal  = { 'Talk', 3, 4, e = { 60, 40, 60, 40 }, m = { 30, 15, 31, 26 } },
        voice     = { 'BattleTalk', 1, 3, e = { 24, 18, 24, 18 }, m = { 3, 1, 3, 8 } },
        mechanical = { 'BattleTalk', 1, 4, e = { 16, 14, 16, 16 }, m = { 4, 2, 4, 8 } },
    },
    namePlate = { 'Talk', 1, 1 },
    battleName = { 'BattleTalk', 3, 1 },
    arrow     = { 'Talk', 1, 2 },
};

-- FFXIV's balloon colours (the same in each of its themes).
M.PAPER  = { 0.91, 0.87, 0.79, 0.97 };
M.INK    = { 0.12, 0.10, 0.08, 1 };
M.EDGE   = { 0.17, 0.15, 0.13, 1 };
M.DARK   = { 0.07, 0.07, 0.07, 0.93 };
M.ICE    = { 0.76, 0.80, 0.88, 0.97 };   -- an enemy's BattleTalk box
M.NAVY   = { 0.01, 0.07, 0.19, 0.92 };   -- the otherworldly box (FFXIV's navy), its top lighter (NAVY_TOP)
M.NAVY_TOP = { 0.04, 0.17, 0.40, 0.92 };
M.RIM    = { 0.80, 0.85, 0.93, 1 };
M.STAR   = { 0.93, 0.95, 1.00, 1 };      -- words on navy

local function col(c, a) return theme.u32(c, a); end
local function white(a) return bit.bor(bit.lshift(math.floor(255 * a + 0.5), 24), 0xFFFFFF); end

---True for the style in FFXIV's navy box: constructs and automatons (mechanical).
function M.navy(style)
    return style == 'mechanical';
end

---True for the styles on a dark box (light words): narration, and voices heard, not seen.
function M.dark(style)
    return style == 'narration' or style == 'voice';
end

---The text colour on a style's box (dark boxes: light; navy: pale; the rest: dark on paper).
function M.ink(style)
    if M.navy(style) then return M.STAR; end
    return M.dark(style) and theme.C.title or M.INK;
end

---A run's own colour (item names and such) made readable on paper.
function M.runInk(c, style)
    if not c or M.dark(style) or M.navy(style) then return c; end
    return { c[1] * 0.55, c[2] * 0.55, c[3] * 0.55, c[4] or 1 };
end

---The speaker's name on its plate, in the style's light.
function M.nameInk(style)
    if style == 'ethereal' then return { 1.00, 0.90, 0.66, 1 }; end
    if style == 'voice' then return { 0.84, 0.80, 1.00, 1 }; end
    if style == 'mechanical' then return { 0.62, 0.93, 0.98, 1 }; end
    return { 1, 0.98, 0.94, 1 };
end

-- A drawn rounded box with an outline and a soft shadow.
local function paper(dl, x0, y0, x1, y1, r, fill, a, s)
    dl:AddRectFilled({ x0 + 2 * s, y0 + 3 * s }, { x1 + 2 * s, y1 + 3 * s }, col({ 0, 0, 0 }, 0.35 * a), r);
    dl:AddRectFilled({ x0 - 1.5 * s, y0 - 1.5 * s }, { x1 + 1.5 * s, y1 + 1.5 * s }, col(M.EDGE, a), r + 1.5 * s);
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, col(fill, a), r);
end

-- The spikes of a shout: triangles out of the box's edges (drawn dark and larger first, then in paper).
local function spikes(x0, y0, x1, y1, s)
    local w, h = x1 - x0, y1 - y0;
    local L = math.max(10 * s, math.min(22 * s, h * 0.25));
    local out = {};
    local function add(bx, by, dx, dy, len, half)
        -- base centre (bx, by) on the edge, pointing (dx, dy); half: half the base's width along the edge
        local px, py = -dy, dx;
        out[#out + 1] = { { bx + px * half - dx * 4 * s, by + py * half - dy * 4 * s },
            { bx + dx * len, by + dy * len }, { bx - px * half - dx * 4 * s, by - py * half - dy * 4 * s } };
    end
    for _, f in ipairs({ 0.18, 0.5, 0.8 }) do add(x0 + w * f, y0, 0.2, -1, L, 5 * s); end
    for _, f in ipairs({ 0.3, 0.66 }) do add(x0 + w * f, y1, -0.2, 1, L * 0.8, 5 * s); end
    add(x0, y0 + h * 0.45, -1, -0.15, L * 1.1, 5 * s);
    add(x1, y0 + h * 0.55, 1, 0.15, L * 1.1, 5 * s);
    return out;
end

M.BALLOON_H = 30;   -- a one-line balloon's height (100%): taller ones keep its ends, as a rounded box

local function pieceOf(where, style, mob)
    if where == 'balloon' then
        if M.navy(style) then return nil; end   -- FFXIV has no navy balloon: drawn in its colours
        if style == 'ethereal' or style == 'voice' then return M.P.talk[style]; end   -- its Talk box, small
        return style == 'thought' and M.P.thought or (style == 'shout' and M.P.talk.shout or M.P.balloon);
    end
    if where == 'battle' then
        return (mob and style == 'say') and M.P.battle.mob or M.P.battle[style] or M.P.battle.say;
    end
    return M.P.talk[style] or M.P.talk.say;
end

---How much a box's piece is scaled for a body h tall: its edges grow with the box, but a balloon's no
---bigger than a one-line balloon's (four lines in a pill: ends so round they cut the words).
local function pieceScale(where, ref, h, s)
    local _, ph = theme.size(ref, ref[3]);
    local m = ref.m;
    if not ph or ph <= m[2] + m[4] then return nil; end
    local k = h / (ph - m[2] - m[4]);
    if where == 'balloon' then k = math.min(k, M.BALLOON_H * s / (ph - m[2] - m[4])); end
    return k;
end

---How far a box's rounded ends reach in from its body's sides (px): the words start no nearer.
function M.corner(where, style, h, s)
    local ref = pieceOf(where, style);
    local k = ref and pieceScale(where, ref, h, s);
    if k then return math.max(0, (ref.e[1] - ref.m[1]) * k); end
    if where == 'balloon' then return math.min(h / 2, 18 * s); end   -- drawn: its rounding
    return math.min(h / 2, 16 * s);
end

---Draws a style's box whose body (the paper the words are on) is x0..y1. where: 'talk', 'battle' or
---'balloon'; a: opacity; s: scale; mob: an enemy's BattleTalk box. Returns true when drawn with FFXIV's piece.
function M.box(dl, where, style, x0, y0, x1, y1, a, s, mob)
    local h = y1 - y0;
    local ref = pieceOf(where, style, mob);
    local m = ref and ref.m;
    local k = ref and pieceScale(where, ref, h, s);
    if k then
        k = math.min(k, (x1 - x0 + (m[1] + m[3]) * k) / (ref.e[1] + ref.e[3]));   -- a narrow box: smaller ends
        if theme.nineOf(dl, ref, ref[3], x0 - m[1] * k, y0 - m[2] * k, x1 + m[3] * k, y1 + m[4] * k, ref.e, k, white(a)) then
            return true;
        end
    end
    -- drawn in the same shapes and colours
    if M.navy(style) then
        local r = math.min(h / 2, (where == 'balloon' and 12 or 8) * s);
        dl:AddRectFilled({ x0 + 2 * s, y0 + 3 * s }, { x1 + 2 * s, y1 + 3 * s }, col({ 0, 0, 0 }, 0.35 * a), r);
        dl:AddRectFilled({ x0 - 1.5 * s, y0 - 1.5 * s }, { x1 + 1.5 * s, y1 + 1.5 * s }, col(M.RIM, 0.9 * a), r + 1.5 * s);
        dl:AddRectFilled({ x0, y0 }, { x1, y1 }, col(M.NAVY, a), r);
        local top = M.NAVY_TOP;
        dl:AddRectFilledMultiColor({ x0 + r * 0.3, y0 + 1 * s }, { x1 - r * 0.3, y0 + h * 0.55 },
            col(top, a), col(top, a), col(top, 0), col(top, 0));
        return false;
    end
    if style == 'voice' then   -- a dark pill
        local r = math.min(h / 2, 22 * s);
        dl:AddRectFilled({ x0 - 6 * s, y0 - 2 * s }, { x1 + 6 * s, y1 + 3 * s }, col({ 0, 0, 0 }, 0.25 * a), r + 4 * s);
        dl:AddRectFilled({ x0 - 3 * s, y0 }, { x1 + 3 * s, y1 }, col(M.DARK, 0.9 * a), r);
        return false;
    end
    if style == 'narration' then
        dl:AddRectFilled({ x0, y0 }, { x1, y1 }, col(M.DARK, a), 6 * s);
        dl:AddRectFilledMultiColor({ x0, y0 + 2 * s }, { x1, y0 + 3 * s }, col({ 1, 1, 1 }, 0), col({ 1, 1, 1 }, 0.5 * a),
            col({ 1, 1, 1 }, 0.5 * a), col({ 1, 1, 1 }, 0));
        dl:AddRectFilledMultiColor({ x0, y1 - 3 * s }, { x1, y1 - 2 * s }, col({ 1, 1, 1 }, 0.5 * a), col({ 1, 1, 1 }, 0),
            col({ 1, 1, 1 }, 0), col({ 1, 1, 1 }, 0.5 * a));
        return false;
    end
    local fill = (where == 'battle' and mob) and M.ICE or M.PAPER;
    local r = where == 'balloon' and math.min(h / 2, 18 * s) or math.min(h / 2, 16 * s);
    if style == 'ethereal' then   -- rough edged: paper, flecks of it out past the edges
        fill = M.PAPER;
        paper(dl, x0, y0, x1, y1, r * 0.4, fill, a, s);
        local function fleck(i, x, y, dx, dy)
            local k = (i * 37 + 11) % 7;   -- the same flecks every frame, unevenly
            if k == 0 or k == 3 then return; end
            local rr = (1.3 + k * 0.45) * s;
            dl:AddCircleFilled({ x + dx * (k % 3) * s, y + dy * (k % 3) * s }, rr, col(fill, a));
        end
        local n = math.max(4, math.floor((x1 - x0) / (9 * s)));
        for i = 0, n do
            local fx = x0 + (x1 - x0) * (i + ((i * 13) % 5) * 0.12) / (n + 0.5);
            fleck(i, fx, y0, 0, -1);
            fleck(i + 5, fx, y1, 0, 1);
        end
        local m = math.max(2, math.floor((y1 - y0) / (9 * s)));
        for i = 0, m do
            local fy = y0 + (y1 - y0) * i / m;
            fleck(i + 2, x0, fy, -1, 0);
            fleck(i + 9, x1, fy, 1, 0);
        end
        return false;
    end
    if style == 'shout' then
        local sp = spikes(x0, y0, x1, y1, s);
        for _, t in ipairs(sp) do
            dl:AddTriangleFilled({ t[1][1], t[1][2] }, { t[2][1], t[2][2] }, { t[3][1], t[3][2] }, col(M.EDGE, a));
        end
        paper(dl, x0, y0, x1, y1, r * 0.5, fill, a, s);
        for _, t in ipairs(sp) do   -- the paper inside each spike, a little smaller
            local cx, cy = (t[1][1] + t[3][1]) / 2, (t[1][2] + t[3][2]) / 2;
            local function inw(p, k) return { cx + (p[1] - cx) * k, cy + (p[2] - cy) * k }; end
            dl:AddTriangleFilled(inw(t[1], 0.7), inw(t[2], 0.78), inw(t[3], 0.7), col(fill, a));
        end
    elseif style == 'thought' then
        -- cloud edged: bumps along the top and bottom
        paper(dl, x0, y0, x1, y1, r, fill, a, s);
        local n = math.max(2, math.floor((x1 - x0) / (26 * s)));
        for i = 1, n - 1 do
            local bx = x0 + (x1 - x0) * i / n;
            dl:AddCircleFilled({ bx, y0 + 1 * s }, 7 * s, col(M.EDGE, a));
            dl:AddCircleFilled({ bx, y1 - 1 * s }, 7 * s, col(M.EDGE, a));
        end
        for i = 1, n - 1 do
            local bx = x0 + (x1 - x0) * i / n;
            dl:AddCircleFilled({ bx, y0 + 1 * s }, 5.5 * s, col(fill, a));
            dl:AddCircleFilled({ bx, y1 - 1 * s }, 5.5 * s, col(fill, a));
        end
        dl:AddRectFilled({ x0 + r * 0.5, y0 + 2 * s }, { x1 - r * 0.5, y1 - 2 * s }, col(fill, a), r * 0.5);
    else
        paper(dl, x0, y0, x1, y1, r, fill, a, s);
    end
    return false;
end

---The balloon's tail at (x, y), its point at the bottom (the speaker). A thought's tail is two small rounds.
function M.tail(dl, style, x, y, a, s)
    if style == 'thought' then
        for _, c in ipairs({ { 0, 2, 5 }, { 5, 12, 3.2 } }) do
            dl:AddCircleFilled({ x + c[1] * s, y + c[2] * s }, (c[3] + 1.5) * s, col(M.EDGE, a));
            dl:AddCircleFilled({ x + c[1] * s, y + c[2] * s }, c[3] * s, col(M.PAPER, a));
        end
        return;
    end
    local navy = M.navy(style);
    if style == 'voice' then
        dl:AddTriangleFilled({ x - 7 * s, y - 2 * s }, { x + 7 * s, y - 2 * s }, { x, y + 10 * s }, col(M.DARK, 0.9 * a));
        return;
    end
    local w, h = theme.size(M.P.tail, 2);
    if not navy and w and theme.piece(dl, M.P.tail, x - w * 0.6 * s, y - 5 * s, x + w * 0.6 * s, y - 5 * s + h * 1.2 * s, white(a), 2) then return; end
    local hw, th = 7 * s, 11 * s;
    dl:AddTriangleFilled({ x - hw - 2 * s, y - 3 * s }, { x + hw + 2 * s, y - 3 * s }, { x, y + th + 2 * s },
        col(navy and M.RIM or M.EDGE, navy and 0.9 * a or a));
    dl:AddTriangleFilled({ x - hw, y - 4 * s }, { x + hw, y - 4 * s }, { x, y + th },
        col(navy and M.NAVY or M.PAPER, a));
end

-- ---------------------------------------------------------------- drawing

local SIZE, BSIZE = 16, 17;   -- text sizes (1080p px): balloons, the BattleTalk window

---The words of an entry wrapped to width: { { t, x }, ... } per line (the talk window's own layout).
local function lines(b, width, size)
    return require('modules.ui.windows.talk').layout(b, width, size);
end

---clip: { x0, y0, x1, y1 }, the box's body: nothing drawn past it, whatever the measuring missed.
local function words(dl, ls, x, y, lh, c, a, size, clip)
    local ink = { c[1], c[2], c[3], (c[4] or 1) * a };
    local clipped = clip and pcall(dl.PushClipRect, dl, { clip[1], clip[2] }, { clip[3], clip[4] }, true);
    for i, line in ipairs(ls) do
        for _, piece in ipairs(line) do
            W.text(dl, x + piece.x, y + (i - 1) * lh, piece.t, ink, size, nil, false);
        end
    end
    if clipped then pcall(dl.PopClipRect, dl); end
end

M.HEAD_GAP = 0.25;   -- yalms between the top of a head and its balloon's tail

---The top of someone's head (yalms from the feet): from their bones, else their race or size, as their target
---arrow has it (modules/ui/targetmark); else a guess by kind.
local function headTop(ent, b)
    local ok, h = pcall(function ()
        local tm = require('modules.ui.targetmark');
        local e = tm.sys.entity(b.index);
        return e and tm.height(e);
    end);
    if ok and type(h) == 'number' and h > 0.3 and h < 12 then return h; end
    if b.kind ~= 'mob' then return 1.9; end
    local size = tonumber(ent:GetModelSize(b.index)) or 0;
    return (size > 0 and math.max(1.6, math.min(8, size * 2.3)) or 2.6) - M.HEAD_GAP;
end

---How high the balloon's tail points (yalms from the feet): just over the head.
local function height(ent, b)
    return headTop(ent, b) + M.HEAD_GAP;
end

---Where someone's head is on the screen: x, y (nil when off screen or behind the camera). A seam for tests.
M.where = function (b)
    local targeting = require('modules.targeting.init');
    local cam = targeting.camera();
    if not cam or not b.index then return nil; end
    local ent = mm():GetEntity();
    if not ent or (ent:GetRenderFlags0(b.index) or 0) == 0 then return nil; end
    local h = height(ent, b);
    local x, y = targeting.project(cam, ent:GetLocalPositionX(b.index), ent:GetLocalPositionZ(b.index) - h, ent:GetLocalPositionY(b.index));
    return x, y;
end

---The camera's place in the world (x, height, y, as targeting.project takes them), from its view matrix.
function M.eye(v)
    local tx, ty, tz = v._41, v._42, v._43;
    return -(tx * v._11 + ty * v._12 + tz * v._13), -(tx * v._21 + ty * v._22 + tz * v._23),
        -(tx * v._31 + ty * v._32 + tz * v._33);
end

M.WALLS_EVERY = 0.25;   -- seconds between looks for a wall
M.WALLS_FADE = 0.2;     -- seconds a balloon takes to go or come back

M.HEAD_IN = 0.1;   -- yalms under the top of the head: the point looked at (in the head, not its crown's edge)
M.ANCHOR_PX = 31;  -- pixels (100%) up the screen from the tail's tip to a one-line bubble's middle (16 + M.BALLOON_H / 2)
-- A hit on the way to the balloon this near the speaker is their own awning, counter or roof edge: within M.OWN_R
-- yalms of them, no higher than M.OWN_UP over their head. Past it (a walkway's floor at its rim) it hides them.
M.OWN_R = 2.0;
M.OWN_UP = 1.5;

---Where the balloon is in the world: the point at the speaker's depth that the middle of their bubble covers on
---the screen (feet at x, y, z, the top of the head h up; heights negative up). x, y, z, or nil when it can't tell.
function M.anchorAt(cam, project, x, y, z, h)
    local tx, ty, tz = x, y - h - M.HEAD_GAP, z;   -- the tail's tip
    local v = cam.view;
    local ux, uy, uz = v._12, v._22, v._32;        -- the screen's up, in the world
    local n = math.sqrt(ux * ux + uy * uy + uz * uz);
    if not (n > 1e-6) then return nil; end
    ux, uy, uz = ux / n, uy / n, uz / n;
    local _, py = project(cam, tx, ty, tz);
    local _, qy = project(cam, tx + ux, ty + uy, tz + uz);
    if not py or not qy then return nil; end
    local ppy = py - qy;   -- pixels up the screen for a yalm along it
    if ppy < 0 then ux, uy, uz, ppy = -ux, -uy, -uz, -ppy; end
    if ppy < 1e-3 then return nil; end
    local l = math.min(20, M.ANCHOR_PX * (theme.s or 1) / ppy);
    return tx + ux * l, ty + uy * l, tz + uz * l;
end

---Whether the mesh stands between the eye (ex, ey, ez) and someone whose feet are at (x, y, z), the top of their
---head h yalms up (heights negative up, as the game's). Their head must be seen: a hit by it counts when it is
---over the point looked at (a walkway's slab just over them), not when it is at their face or under (their counter,
---their chair). Then their balloon, where it is drawn (ax, ay, az: M.anchorAt; nil, not looked at): seen past a
---walkway's rim, it would land on the walkway's floor.
function M.walledAt(mesh, ex, ey, ez, x, y, z, h, ax, ay, az)
    local hy = y - (h - M.HEAD_IN);
    if mesh:blocked(ex, ey, ez, x, hy, z, hy - 0.01) == true then return true; end
    if ax == nil then return false; end
    local r2, top = M.OWN_R * M.OWN_R, y - h - M.OWN_UP;
    local function own(px, py, pz) return (px - x) ^ 2 + (pz - z) ^ 2 <= r2 and py >= top; end
    return mesh:blocked(ex, ey, ez, ax, ay, az, nil, own) == true;
end

---Whether a wall stands between the camera and the speaker: the game's own depth, when it has just said
---(modules/ui/balloonscene); else the zone's collision mesh: their head can't be seen, or their balloon would land
---on something nearer. False when it can't tell. The one place that decides. A seam for tests.
M.walled = function (b)
    if not b.index then return false; end
    local okD, deep = pcall(function () return require('modules.ui.balloonscene').hidden(b); end);
    if okD and deep ~= nil then return deep; end
    local mesh = require('lib.ximesh').current();
    if not mesh then return false; end
    local targeting = require('modules.targeting.init');
    local cam = targeting.camera();
    local ent = mm():GetEntity();
    if not cam or not ent then return false; end
    local ex, ey, ez = M.eye(cam.view);
    local x, y, z = ent:GetLocalPositionX(b.index), ent:GetLocalPositionZ(b.index), ent:GetLocalPositionY(b.index);
    local h = headTop(ent, b);
    local ok, ax, ay, az = pcall(M.anchorAt, cam, targeting.project, x, y, z, h);
    if not ok then ax, ay, az = nil, nil, nil; end
    return M.walledAt(mesh, ex, ey, ez, x, y, z, h, ax, ay, az);
end

---This frame's balloon handed to the game's depth (modules/ui/balloonscene): its speaker's feet and where it is.
M.wantDepth = function (b)
    local targeting = require('modules.targeting.init');
    local cam = targeting.camera();
    local ent = mm():GetEntity();
    if not cam or not ent then return; end
    local x, y, z = ent:GetLocalPositionX(b.index), ent:GetLocalPositionZ(b.index), ent:GetLocalPositionY(b.index);
    local h = headTop(ent, b);
    local ok, ax, ay, az = pcall(M.anchorAt, cam, targeting.project, x, y, z, h);
    if not ok then ax, ay, az = nil, nil, nil; end
    require('modules.ui.balloonscene').want(b, x, y, z, h + M.HEAD_GAP, ax, ay, az);
end

---How much of a balloon shows for walls (0 hidden, 1 not), looking again every M.WALLS_EVERY seconds.
function M.seen(b, t)
    if not b.wallAt or t - b.wallAt >= M.WALLS_EVERY then
        local first = b.wallAt == nil;
        b.wallAt = t;
        local ok, w = pcall(M.walled, b);
        w = ok and w == true;
        if first then
            -- the first look: as it is, no fade (one behind a wall doesn't flash up and out)
            b.walled, b.wallSince = w, t - M.WALLS_FADE;
        elseif w ~= (b.walled or false) then
            -- fading the other way part way: start from where it is
            local k = b.wallSince and math.min(1, (t - b.wallSince) / M.WALLS_FADE) or 1;
            b.walled, b.wallSince = w, t - (1 - k) * M.WALLS_FADE;
        end
    end
    local k = b.wallSince and math.min(1, (t - b.wallSince) / M.WALLS_FADE) or 1;
    return b.walled and 1 - k or k;
end

---One balloon, its tail's point at (hx, hy).
function M.drawBalloon(dl, b, hx, hy, a)
    local s = theme.s;
    local ls = lines(b, 250 * s, SIZE);
    local widest = 0;
    for _, line in ipairs(ls) do
        local last = line[#line];
        if last then widest = math.max(widest, last.x + W.measure(last.t, SIZE)); end
    end
    local lh = 20 * s;
    local padX, padY = 14 * s, 7 * s;
    if b.style == 'shout' then padX, padY = 22 * s, 9 * s; elseif b.style == 'thought' then padX, padY = 18 * s, 8 * s; end
    local bh = math.max(M.BALLOON_H * s, #ls * lh + padY * 2);
    padX = math.max(padX, M.corner('balloon', b.style, bh, s));   -- the words clear the rounded ends
    local bw = math.max(60 * s, widest + padX * 2);
    local x0, y1 = hx - bw / 2, hy - 16 * s;
    local y0 = y1 - bh;
    M.box(dl, 'balloon', b.style, x0, y0, x0 + bw, y1, a, s);
    M.tail(dl, b.style, hx, y1, a, s);
    words(dl, ls, x0 + padX, y0 + (bh - #ls * lh) / 2 - 1 * s, lh, M.ink(b.style), a, SIZE, { x0, y0, x0 + bw, y1 });
end

---The BattleTalk window: the speaker's name on its plate, the words in a box, near the top of the screen.
function M.drawBattle(dl, b, a, sw, sh)
    local s = theme.s;
    local w = 520 * s;
    local ls = lines(b, w - 56 * s, BSIZE);
    local lh = 23 * s;
    local h = math.max(64 * s, #ls * lh + 30 * s);
    local x0, y0 = (sw - w) / 2, sh * 0.2;
    local mob = b.kind == 'mob';
    M.box(dl, 'battle', b.style, x0, y0, x0 + w, y0 + h, a, s, mob);
    -- the name, on its plate over the box's top left
    local nw = W.measure(b.name, 16, 'title') + 40 * s;
    local px, py = x0 + 22 * s, y0 - 20 * s;
    if not theme.piece(dl, M.P.battleName, px, py, px + nw, py + 24 * s, white(a)) then
        dl:AddRectFilledMultiColor({ px, py }, { px + nw, py + 24 * s }, col({ 0, 0, 0 }, 0.85 * a), col({ 0, 0, 0 }, 0),
            col({ 0, 0, 0 }, 0), col({ 0, 0, 0 }, 0.85 * a));
    end
    local ni = M.nameInk(b.style);
    W.text(dl, px + 12 * s, py + 2 * s, b.name, { ni[1], ni[2], ni[3], a }, 16, 'title');
    words(dl, ls, x0 + 28 * s, y0 + (h - #ls * lh) / 2 + 2 * s, lh, M.ink(b.style), a, BSIZE);
end

local function flushScene() require('modules.ui.balloonscene').flush(); end

---Each frame: draws the balloons and the BattleTalk window (under XIHQ's windows) and drops those over.
function M.draw()
    local t = M.now();
    local io = imgui.GetIO();
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;
    local dl = (imgui.GetBackgroundDrawList and imgui.GetBackgroundDrawList()) or imgui.GetForegroundDrawList();
    if not dl then return; end
    for i = #M.list, 1, -1 do
        local b = M.list[i];
        M.next(b, t);
        local a = M.alpha(b, t);
        if not a then
            table.remove(M.list, i);
        else
            local okW, hx, hy = pcall(M.where, b);
            if okW and hx and hx > -100 and hx < sw + 100 and hy > 0 and hy < sh + 50 then
                pcall(M.wantDepth, b);   -- (asked of the game's depth, hidden or not)
                a = a * M.seen(b, t);   -- behind a wall: none
                if a > 0.01 then M.drawBalloon(dl, b, hx, hy, a); end
            end
        end
    end
    pcall(flushScene);
    local bt = M.battle;
    if bt then
        M.next(bt, t);
        local a = M.alpha(bt, t);
        if not a then M.battle = nil; else M.drawBattle(dl, bt, a, sw, sh); end
    end
end

---Drops everything shown (a zone change, XIHQ turned off).
function M.clear()
    M.list, M.battle = {}, nil;
end

return M;
