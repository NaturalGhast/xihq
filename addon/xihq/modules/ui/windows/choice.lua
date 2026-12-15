pcall(function () require("ffi").cdef("uint32_t GetTickCount(void);"); end);
--[[
* XIHQ - an event's choices, as FFXIV lists them: the question on top, the answers as rows. Click one (or
* use the game's own keys, Up/Down and Enter, as before).
*
* The answers are read from the game: the text it wrote for its own menu, names filled in (lib/choicetext),
* else the running event's choice opcode names the message and the zone's dialogue file holds its text
* (lib/eventdata). Answering moves the game's own cursor there with Up/Down and presses Enter, so the game
* takes the answer as its own. When the text can't be read, the game's own menu is all there is, as before.
*
* The server's own menus (the game's "gmtell": a title and options, as XI Forever's custom menus send them) go
* in the same box, read from the game (lib/servermenu), answered the same way, with XIHQ on, in an event or not.
--]]

local imgui     = require('imgui');
local theme     = require('modules.ui.theme');
local W         = require('modules.ui.widgets');
local gamestate = require('lib.gamestate');
local debug     = require('lib.debug');
local data      = require('lib.eventdata');

local M = { q = nil };

M.MENU = 'query';
M.SERVER = 'gmtell';   -- the server's menu
M.serverOn = function () return false; end   -- set by XIHQ: true while XIHQ is on (its box takes server menus)
M.findServer = function () return require('lib.servermenu').read(); end
M.toUtf8 = function (s) return s; end         -- set by XIHQ: the game's text as UTF-8
local DIK_UP, DIK_DOWN, DIK_RETURN, DIK_ESC = 0xC8, 0xD0, 0x1C, 0x01;
local STEP = 0.12;   -- seconds between key presses, paced by frames (until XIHQ has seen a key read: M.keyPoll)
-- Paced by the game's own key reads instead: each press held for its HOLD reads, then let go for GAP reads (the
-- game sees each one go down and up), and at least MIN_STEP seconds apart. Retail, a home point: 22 moves at STEP
-- took 2.8 s, each menu step a lag. 0.05 s: about the game's own pace when it repeats a held arrow (seven rows or
-- more in under 0.42 s), so its menu sees nothing faster than it makes itself.
M.GAP, M.MIN_STEP = 1, 0.05;
-- How many of the game's key reads each press lasts: Enter only one, or the game's next line (which can
-- come within two frames) takes it too and is skipped.
local HOLD = { [DIK_UP] = 2, [DIK_DOWN] = 2, [DIK_RETURN] = 1, [DIK_ESC] = 1 };

-- Seams for tests.
local okFfi, ffi = pcall(require, 'ffi');
M.now = function ()
    local ok, t = pcall(function () return ffi.C.GetTickCount() / 1000; end);
    return ok and t or os.clock();
end
M.menu = function () return gamestate.menu(); end
M.tap = function () end   -- set by XIHQ: (dik, polls) presses a key for the game
M.find = function () return data.findQuery(); end
M.shown = function () return require('lib.choicetext').read(); end   -- the game's own text of the open choice
M.zoneName = function (id)
    if not id or id <= 0 then return nil; end   -- zone 0 is Ashita's "unknown", never a destination
    local n = AshitaCore:GetResourceManager():GetString('zones.names', id);
    return (n and n ~= '') and n or nil;
end
-- Names for a choice's named things (lib/eventdata M.NAMED), from Ashita's resources; nil when not found
-- (then the game shows its own menu). An item's form: 'name' (as the item list has it), 'singular' (its
-- log name, the "a" left out) or 'plural'.
local function text(t)
    if type(t) == 'string' then return t; end
    for _, k in ipairs({ 1, 2, 0 }) do
        local ok, v = pcall(function () return t[k]; end);
        if ok and type(v) == 'string' and v ~= '' then return v; end
    end
    return nil;
end
M.itemName = function (id, form)
    local r = AshitaCore:GetResourceManager():GetItemById(id);
    if not r then return nil; end
    local field = ({ singular = 'LogNameSingular', plural = 'LogNamePlural' })[form] or 'Name';
    return text(r[field]) or text(r.Name);
end
-- An item's tooltip by the mouse, drawn at once (the item windows' own: modules/ui/windows/itemtip).
M.itemTip = function (id) return require('modules.ui.windows.itemtip').hover(id); end
M.itemPin = function (id, x, y, left) return require('modules.ui.windows.itemtip').pin(id, x, y, left); end
-- The game's item info open (an event shows the item it asks about, as a casket's "Obtain this item?").
M.infoOpen = function () local o = require('modules.ui.windows.talk').openNames; return o ~= nil and o.iteminfo == true; end
M.PICK_KEEP = 20;   -- seconds an answer's item waits for the question about it

---An answer's item (M.picked): noted when the game opens its item info for it (it may close again before the
---question about it is up); a question naming no items of its own, asked within M.PICK_KEEP of the answer
---with the item info seen, is about that item (its tooltip pinned by the box until it's answered or closes).
function M.notePick(t)
    local p = M.picked;
    if not p then return; end
    if t - p.at > M.PICK_KEEP then M.picked = nil; return; end
    if not p.info then
        local ok, info = pcall(M.infoOpen);
        if ok and info then p.info = true; debug.log('choice: the game\'s item info for item %d', p.id); end
    end
end

---True while XIHQ's box shows the item the game's item info would (ui.nativeHidden hides that one only then):
---an answer's item picked (M.picked, within M.PICK_KEEP), its tooltip pinned (q.pin), or a question listing
---items of its own (their tooltips by the mouse). Any other item info in an event is the game's to show: an
---item the event builds, as an augmented Ambuscade cape's new stats, which XIHQ can't draw from the item's id.
function M.coversInfo(t)
    local p = M.picked;
    if p and (t or M.now()) - p.at <= M.PICK_KEEP then return true; end
    local q = M.q;
    if not q then return false; end
    if q.pin then return true; end
    for _, it in ipairs(q.list or {}) do if it[3] then return true; end end
    return false;
end

function M.pinFor(q)
    local p = M.picked;
    if not q or not p or not p.info then return; end
    for _, it in ipairs(q.list) do if it[3] then return; end end   -- items of its own: their tooltips
    q.pin = p.id;
    debug.log('choice: item %d pinned by the box', p.id);
end
-- An option's item, from the game's own text of it. The game fills a choice's item names in from values of its
-- own, not always the event's work that XIHQ reads: a conquest guard's items (Windurst Waters, 2026-12-14:
-- "Freesword's bow." while work slots 0-3 held 1, 2, 0 and 7FFFE3FF; Chocobo Bedding, Simple Bed, Oak Bed in
-- XIHQ's tooltips). The ids were only in the game's text buffers.
-- An item's names (its list name, log name, plural log name), by id; nil when there is none.
M.ITEM_MAX = 0xFFFF;
M.itemNames = function (id)
    local r = AshitaCore:GetResourceManager():GetItemById(id);
    if not r then return nil; end
    return r.Name[1], r.LogNameSingular[1], r.LogNamePlural[1];
end
M.nameIndex = nil;   -- lower-case name -> item id (false: more than one item has it); built once, when first needed
function M.buildNameIndex()
    local idx, t0 = {}, os.clock();
    local ok, err = pcall(function ()
        for id = 1, M.ITEM_MAX do
            local a, b, c = M.itemNames(id);
            for _, n in ipairs({ a or '', b or '', c or '' }) do
                if type(n) == 'string' and n ~= '' and n ~= '.' then
                    local k = n:lower();
                    local had = idx[k];
                    if had == nil then idx[k] = id; elseif had ~= id then idx[k] = false; end
                end
            end
        end
    end);
    if not ok then debug.log('choice: item names not read: %s', tostring(err)); end
    M.nameIndex = idx;
    debug.log('choice: item names indexed in %.3f s', os.clock() - t0);
    return idx;
end

---The item an option's text names: all of it ("Freesword's bow.", "a pair of Dream boots"), else the longest
---item name in it from a word's start to a word's end ("Return ring...2500 pts."). Nil when none, or when more
---than one item has that name.
function M.itemByName(option)
    local s = (option or ''):lower():gsub('^%s+', ''):gsub('[%s%.!%?]+$', '');
    if s == '' then return nil; end
    local idx = M.nameIndex or M.buildNameIndex();
    if idx[s] ~= nil then return idx[s] or nil; end
    for _, art in ipairs({ 'a pair of ', 'a suit of ', 'an ', 'a ', 'the ' }) do
        if s:sub(1, #art) == art and idx[s:sub(#art + 1)] ~= nil then return idx[s:sub(#art + 1)] or nil; end
    end
    local best, bestLen = nil, 0;
    local n = #s;
    for i = 1, n do
        if i == 1 or s:sub(i - 1, i - 1) == ' ' then
            for j = n, i, -1 do
                if j - i + 1 <= bestLen then break; end
                local nx = s:sub(j + 1, j + 1);
                if (nx == '' or nx:find('[%s%.,!%?%(%):]')) and idx[s:sub(i, j)] ~= nil then
                    best, bestLen = idx[s:sub(i, j)], j - i + 1;
                    break;
                end
            end
        end
    end
    return best or nil;
end

---Whether an option's text names item id (any of its names in it).
function M.namesItem(option, id)
    local ok, a, b, c = pcall(M.itemNames, id);
    if not ok then return false; end
    local s = (option or ''):lower();
    for _, n in ipairs({ a or '', b or '', c or '' }) do
        if type(n) == 'string' and n ~= '' and n ~= '.' and s:find(n:lower(), 1, true) then return true; end
    end
    return false;
end

---Each option's item, for the game's own text of the options (options) and the message read for them (text: its
---items and which options name one): the message's item when the game's text names it, else the item the game's
---text names; none when it can't be told (never another item's tooltip).
function M.itemsFromText(options, text)
    local out = {};
    for k, opt in ipairs(options) do
        local id = text.items and text.items[k];
        if id or (text.named and text.named[k]) then
            if not (id and M.namesItem(opt, id)) then
                local okB, byName = pcall(M.itemByName, opt);
                if debug.on then
                    debug.log('choice: option %d "%s": item %s from the game\'s text (the message read %s)', k, opt,
                        tostring(okB and byName or nil), tostring(id));
                end
                id = okB and byName or nil;
            end
            out[k] = id;
        end
    end
    return out;
end

---An item's article kind (0 a, 1 an, 2 a pair of, 3 a suit of: lib/eventdata M.ARTICLES), or nil.
M.itemArticle = function (id)
    local r = AshitaCore:GetResourceManager():GetItemById(id);
    return r and tonumber(r.Article) or nil;
end
local function str(tbls, id)
    for _, t in ipairs(tbls) do
        local ok, v = pcall(function () return AshitaCore:GetResourceManager():GetString(t, id); end);
        if ok and type(v) == 'string' and v ~= '' then return v; end
    end
    return nil;
end
M.keyItemName = function (id) return str({ 'keyitems.names' }, id); end
M.titleName = function (id) return str({ 'titles.names', 'titles' }, id); end
M.context = function (entIndex)
    local ctx = { params = data.params };
    pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        ctx.player = mm:GetParty():GetMemberName(0);
        ctx.zone = mm:GetParty():GetMemberZone(0);
        if entIndex then ctx.npc = mm:GetEntity():GetName(entIndex); end
        local race = mm:GetEntity():GetRace(mm:GetParty():GetMemberTargetIndex(0));
        ctx.female = race == 2 or race == 4 or race == 6 or race == 7;
    end);
    return ctx;
end

---Reads the open choice. Returns it, or nil (and why) when it can't.
function M.load()
    local q, entIndex = M.find();
    if not q then return nil, 'no event on a choice'; end
    if not q.msg then return nil, ('message operand %04X not readable'):format(q.ops[1]); end
    local ctx = M.context(entIndex);
    ctx.work = function (n) return data.workLocal(q.ev, n); end
    ctx.zoneName, ctx.itemName, ctx.keyItemName, ctx.titleName = M.zoneName, M.itemName, M.keyItemName, M.titleName;
    ctx.itemArticle = M.itemArticle;
    if debug.on then ctx.trace = function (line) debug.log('choice:   %s', line); end end
    if debug.on and q.ev then
        -- both copies of the event's work (the running one is read), and the operands as written
        local e0, e1 = data.ext(q.ev, 0), data.ext(q.ev, 1);
        debug.log('choice: ops %04X %04X %04X, work blocks %08X / %08X', q.ops[1], q.ops[2], q.ops[3], e0, e1);
        for which = 0, (e0 ~= e1 and e1 ~= 0) and 1 or 0 do
            local slots = {};
            for n = 0, 79 do
                local v = data.workLocal(q.ev, n, which);
                if v and v ~= 0 then slots[#slots + 1] = ('%d=%d'):format(n, v); end
            end
            debug.log('choice: work[%d] %s', which, table.concat(slots, ' '));
        end
        local p = {};
        for n = 0, 7 do p[#p + 1] = tostring(data.params[n]); end
        local es = {};
        for n = 0, 3 do es[#es + 1] = tostring(data.strings[n]); end
        debug.log('choice: event strings %s', table.concat(es, ' | '));
        debug.log('choice: params %s; ExtData at +%X / +%X, counter %d', table.concat(p, ' '), data.EXT0, data.EXT1,
            data.mem().read_uint32(q.ev + 0x264));
        -- the engine's own fields past its request stack (+0x224..+0x267), and the code before the choice:
        -- where a message's numbers start (a home point's list reads them from slot 37 on, not 0)
        local mem = data.mem();
        local f = {};
        for o = 0x224, 0x267 do f[#f + 1] = ('%02X'):format(mem.read_uint8(q.ev + o)); end
        debug.log('choice: engine +224: %s', table.concat(f, ' '));
        local code, exec = mem.read_uint32(q.ev + 0x20), mem.read_uint16(q.ev + 0x256);
        if code ~= 0 then
            for from = math.max(0, exec - 96), exec, 32 do
                local c = {};
                for at = from, math.min(exec + 8, from + 31) do
                    c[#c + 1] = (at == exec and '[%02X]' or '%02X'):format(mem.read_uint8(code + at));
                end
                debug.log('choice: code %04X: %s', from, table.concat(c, ' '));
            end
        end
        if data.updated then
            local u = {};
            for n = 0, 7 do u[#u + 1] = ('%08X'):format(data.updated[n] or 0); end
            debug.log('choice: last event update %s', table.concat(u, ' '));
        end
    end
    local raw = ctx.zone and data.message(ctx.zone, q.msg);
    if not raw then return nil, ('message %d of zone %s not read'):format(q.msg, tostring(ctx.zone)); end
    local text = data.decodeBest(raw, ctx);
    -- the game's own text, names and numbers in, when it is this message's (as many options)
    local okS, shown = pcall(M.shown);
    if okS and shown then
        local st = data.decodeQuery(shown, { player = ctx.player, npc = ctx.npc, female = ctx.female });
        if #st.options == #text.options then
            st.items = M.itemsFromText(st.options, text);   -- the same options: their items, as the game names them
            text = st;
            debug.log("choice: the game's own text");
        else
            debug.log("choice: the game's text has %d options, message %d has %d: read from the message",
                #st.options, q.msg, #text.options);
        end
    end
    local list = data.visible(text, q.mask);
    if #list == 0 then return nil, ('message %d has no options'):format(q.msg); end
    if data.unread(text, list) then
        return nil, ('message %d names what XIHQ cannot read: the game\'s menu'):format(q.msg), true;
    end
    local cur = 1;
    for pos, it in ipairs(list) do if it[2] == q.cursor then cur = pos; end end
    debug.log('choice: message %d (cursor %d, mask %X): "%s" -> %d options', q.msg, q.cursor, q.mask,
        text.question:sub(1, 60), #list);
    for pos, it in ipairs(list) do debug.log('  %d: %s', pos, it[1]); end
    local okP, sid = pcall(M.presence, entIndex);
    return { question = text.question, list = list, cursor = cur, npc = ctx.npc, npcAt = entIndex,
        sid = okP and sid or nil };   -- sid nil: not in the world to begin with (nothing to watch)
end

-- An entity in the world: its server id, or nil when its index holds nothing in the world (despawned).
M.presence = function (idx)
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    if ent:GetRawEntity(idx) == nil or (tonumber(ent:GetRenderFlags0(idx)) or 0) == 0 then return nil; end
    return tonumber(ent:GetServerId(idx)) or 0;
end
M.GONE_WAIT = 0.5;   -- seconds an NPC must stay gone (not a frame's flicker)
M.GIVE_BACK = 2;     -- seconds after the Esc: the game's choice still up (no cancel): XIHQ's box back

---The event's NPC gone from the world (a casket despawned, its index another's): the game's choice cancelled
---as its Esc does, XIHQ's box closed (a casket's hints forgotten). A choice Esc doesn't close comes back.
function M.watch(q, t)
    if q.chosen or not q.sid then return; end
    if q.gone then
        if t - q.gone >= M.GIVE_BACK then
            q.gone, q.sid = nil, nil;
            debug.log('choice: still up after Esc: shown again');
        end
        return;
    end
    local okP, sid = pcall(M.presence, q.npcAt);
    if okP and sid == q.sid then q.goneAt = nil; return; end
    q.goneAt = q.goneAt or t;
    if t - q.goneAt < M.GONE_WAIT then return; end
    q.gone = t;
    M.seq, M.nextAt = { DIK_ESC }, 0;
    if q.npc == 'Treasure Casket' then pcall(function () require('lib.caskethints').forget(); end); end
    debug.log('choice: %s (%s) left the world: Esc', tostring(q.npc), tostring(q.npcAt));
end

---Reads the server's open menu (gmtell). Returns it, or nil and why.
function M.loadServer()
    local m = M.findServer();
    if not m then return nil, 'server menu not read'; end
    if #m.options == 0 then return nil, 'server menu has no options'; end
    local list = {};
    for k, o in ipairs(m.options) do list[k] = { M.toUtf8(o), k - 1 }; end
    debug.log('choice: server menu "%s" -> %d options', m.title:sub(1, 60), #list);
    return { question = M.toUtf8(m.title), list = list, cursor = 1, server = true };
end

---Each frame: reads a choice the game opens, drops it when the game closes it, and plays the keys of
---an answer one at a time.
---/xihq debug, once a load: which of Ashita's name tables answer, so a choice's titles, items and key
---items (lib/eventdata M.NAMED) can be checked without opening the menus that have them. Ids: titles 1-3,
---key items 3170 (deed voucher) and 275 (star seeker), items 4112 (potion) and 1454 (ranperre goldpiece).
function M.selfCheck()
    local function q(f) local ok, v = pcall(f); return ok and tostring(v) or ('error: ' .. tostring(v)); end
    local rm = function () return AshitaCore:GetResourceManager(); end
    debug.log('choice: names check (choice box reads titles, items and key items)');
    for _, t in ipairs({ 'titles.names', 'titles' }) do
        local got = {};
        for id = 1, 3 do got[#got + 1] = ('%d=%s'):format(id, q(function () return rm():GetString(t, id); end)); end
        debug.log('choice:   %s: %s', t, table.concat(got, ', '));
    end
    debug.log('choice:   titleName(1) = %s', q(function () return M.titleName(1); end));
    for _, id in ipairs({ 3170, 275 }) do
        debug.log('choice:   keyitems.names %d = %s', id, q(function () return M.keyItemName(id); end));
    end
    -- the game's own name files: traverser stones, words 3 and 830 (V, Firecracker), quest 19 and mission 23
    debug.log('choice:   key item 1271 plural = %s; words 3, 830 = %s, %s; objectives 7/19, 8/23 = %s, %s',
        q(function () return data.keyItemPlural(1271); end), q(function () return data.chocoboWord(3); end),
        q(function () return data.chocoboWord(830); end), q(function () return data.objectiveName(7, 19); end),
        q(function () return data.objectiveName(8, 23); end));
    for _, id in ipairs({ 4112, 1454 }) do
        debug.log('choice:   item %d: name %s, singular %s, plural %s', id, q(function () return M.itemName(id, 'name'); end),
            q(function () return M.itemName(id, 'singular'); end), q(function () return M.itemName(id, 'plural'); end));
    end
end

function M.tick(on)
    if debug.on and not M.checked then
        M.checked = true;
        pcall(M.selfCheck);
    end
    local t = M.now();
    local menu = M.menu();
    local server = menu == M.SERVER and M.serverOn();
    local open = (on and menu == M.MENU) or server;
    if open and M.q and (M.q.server == true) ~= server then open = false; end   -- the other kind: start again
    M.notePick(t);
    if not open then
        if M.q and M.q.pin then M.picked = nil; end   -- the question about it gone: the item forgotten
        if M.q or M.tries then debug.log('choice: closed'); end
        M.q, M.tries, M.seq, M.box, M.rows, M.leftToGame = nil, nil, nil, nil, nil, nil;
        return;
    end
    -- the game fills its choice in over a frame or two: try for half a second
    if not M.q and (M.tries or 0) < 30 then
        M.tries = (M.tries or 0) + 1;
        local ok, q, why, final = pcall(server and M.loadServer or M.load);
        if ok and q then
            M.q = q;
            M.pinFor(q);
        elseif M.tries == 30 or (ok and final) then
            M.leftToGame, M.tries = true, 30;   -- the game shows its own menu (no more tries)
            debug.log('choice: left to the game (%s)', ok and tostring(why) or tostring(q));
            if debug.on then
                local okD, lines = pcall(data.dumpEngines, 8);
                if okD then for _, l in ipairs(lines) do debug.log('  %s', l); end
                else debug.log('  engines: %s', tostring(lines)); end
            end
        end
    end
    if M.q then M.watch(M.q, t); end
    if not M.polled and M.seq and #M.seq > 0 and t >= (M.nextAt or 0) then
        local k = table.remove(M.seq, 1);
        M.tap(k, HOLD[k] or 1);
        M.nextAt = t + STEP;
    end
end

---Each read of the key state by the game, before XIHQ's presses are put in it: the next key of an answer, once
---the last one has been held its reads and let go GAP more (and MIN_STEP seconds have gone).
function M.keyPoll(t)
    M.polled = true;
    if (M.pollWait or 0) > 0 then M.pollWait = M.pollWait - 1; return; end
    if not (M.seq and #M.seq > 0) or (t or 0) < (M.nextAt or 0) then return; end
    local k = table.remove(M.seq, 1);
    local hold = HOLD[k] or 1;
    M.tap(k, hold);
    M.pollWait = hold + M.GAP - 1;   -- (this read is the press's first)
    M.nextAt = (t or 0) + M.MIN_STEP;
    if #M.seq == 0 and M.answerAt then
        debug.log('choice: the answer\'s keys sent in %.2f s', (t or 0) - M.answerAt);
    end
end

---Answers with the option at pos (1-based in the list): the game's cursor goes there, then Enter.
function M.choose(pos)
    local q = M.q;
    if not q or q.chosen or not q.list[pos] then return; end
    local seq = {};
    local d = pos - q.cursor;
    for _ = 1, math.abs(d) do seq[#seq + 1] = d > 0 and DIK_DOWN or DIK_UP; end
    seq[#seq + 1] = DIK_RETURN;
    M.seq, M.nextAt, M.pollWait, M.answerAt = seq, 0, 0, M.now();
    q.cursor, q.chosen = pos, true;
    -- an answer naming an item: the item a following question asks about ("Obtain this item?")
    if q.list[pos][3] then M.picked = { id = q.list[pos][3], at = M.now() };
    elseif q.pin then M.picked = nil; end
    debug.log('choice: answering %d (%s): %d moves, then Enter', pos, q.list[pos][1], math.abs(d));
end

---Up or Down pressed while the choice is open (the game moves its cursor; XIHQ follows). The game's cursor
---stops at the ends of the list, it doesn't wrap (retail, a home point's menus, 2026-12-12: Up on the first
---row left the game on it while XIHQ's band went to the last; "No" was highlighted and "Yes" sent).
function M.cursorKey(dir)
    local q = M.q;
    if not q or q.chosen then return; end
    local n = #q.list;
    q.cursor = math.max(1, math.min(n, q.cursor + dir));
    q.keyed = true;   -- the band follows the keys until the mouse moves
end

-- An arrow held this long: the game repeats it at its own pace (a 0.7 s hold moved its cursor seven rows or more,
-- a 0.28 s one didn't repeat), which XIHQ can't count. The choice goes to the game's own menu, its cursor shown.
M.REPEAT_AFTER = 0.25;
local arrowAt = {};   -- dir -> when the arrow went down (nil: up)

---Each key-state poll: whether Up and Down read held, and the time. Moves XIHQ's cursor on each press; an arrow
---held long enough for the game to repeat it leaves the choice to the game.
function M.arrows(up, down, t)
    for dir, held in pairs({ [-1] = up, [1] = down }) do
        if not held then
            arrowAt[dir] = nil;
        elseif not arrowAt[dir] then
            arrowAt[dir] = t;
            M.cursorKey(dir);
        elseif t - arrowAt[dir] >= M.REPEAT_AFTER then
            local q = M.q;
            if q and not q.chosen and not (M.seq and #M.seq > 0) then
                M.q, M.box, M.rows, M.leftToGame, M.tries = nil, nil, nil, true, 30;
                debug.log('choice: an arrow key held, the game repeats it: left to the game (its own cursor)');
            end
        end
    end
end

-- ---------------------------------------------------------------- drawing

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration or 0, ImGuiWindowFlags_NoBackground or 0,
    ImGuiWindowFlags_NoSavedSettings or 0, ImGuiWindowFlags_NoMove or 0, ImGuiWindowFlags_NoFocusOnAppearing or 0);

---Whether Windows is showing the mouse cursor now (the game hides it once its menu cursor moves by key,
---which an answer's Up/Down taps do).
M.rawCursorShown = function ()
    local ok, shown = pcall(function ()
        local ci = ffi.new('XIHQ_CURSORINFO');
        ci.cbSize = ffi.sizeof(ci);
        if ffi.C.GetCursorInfo(ci) == 0 then return true; end
        return bit.band(ci.flags, 1) ~= 0 and ci.hCursor ~= nil;
    end);
    return not ok or shown;
end

-- Steadily: a change is taken at once, unless the last one was under CALM seconds ago; then only once it has held
-- STEADY seconds. Read shown and hidden in turns (the game setting its cursor's shape, ImGui's taking it away
-- while it draws its own), ImGui's cursor came and went with it: two cursors taking turns (the live game).
M.SHOWN_CALM, M.SHOWN_STEADY = 1.0, 0.3;
M.now = function () return os.clock(); end
local shown = { v = nil, at = nil, want = nil, since = nil };
M.cursorShown = function ()
    local v, now = M.rawCursorShown() and true or false, M.now();
    if shown.v == nil or v == shown.v then shown.v, shown.want = v, nil; return v; end
    if shown.at and now - shown.at < M.SHOWN_CALM then
        if shown.want ~= v then shown.want, shown.since = v, now; return shown.v; end
        if now - shown.since < M.SHOWN_STEADY then return shown.v; end
    end
    shown.v, shown.at, shown.want = v, now, nil;
    return v;
end
pcall(function ()
    ffi.cdef([[
        typedef struct { uint32_t cbSize; uint32_t flags; void* hCursor; int32_t x; int32_t y; } XIHQ_CURSORINFO;
        int GetCursorInfo(XIHQ_CURSORINFO* pci);
    ]]);
end);

-- Whether XIHQ draws the mouse (ImGui's own) because the game hid it.
M.drawsCursor = false;
local function ownCursor(io, on)
    if on == M.drawsCursor then return; end
    M.drawsCursor = on;
    io.MouseDrawCursor = on;
    debug.log('choice: %s', on and 'the game hid the mouse: XIHQ draws it' or 'mouse back to Windows');
end

-- The box's look (FFXIV's submenu): a dark see-through panel, a thin light edge, the question on top in
-- white, the answers indented under it, a light band across the one you're on (fading out to the right).
M.LOOK = {
    fill = { 0.09, 0.09, 0.10 }, fillA = 0.78, edge = { 1, 1, 1 }, edgeA = 0.32,
    question = { 1, 1, 1, 1 }, answer = { 0.86, 0.86, 0.84, 1 }, chosen = { 1, 1, 1, 1 },
    band = { 1, 1, 1 }, bandA = 0.13, bandFade = 0.30,   -- the band; the part of it that fades out
};

---The band across the row you're on: from the question's edge, solid, then fading out to the right.
local function band(dl, x0, y0, x1, y1, L)
    local solid, clear = theme.u32(L.band, L.bandA), theme.u32(L.band, 0);
    local xf = x1 - (x1 - x0) * L.bandFade;
    dl:AddRectFilled({ x0, y0 }, { xf, y1 }, solid);
    dl:AddRectFilledMultiColor({ xf, y0 }, { x1, y1 }, solid, clear, clear, solid);
end

---Where the box goes (screen size, its size, scale): just under the screen's middle and a little left of
---it, by the NPC; kept above the talk box and on the screen.
function M.place(sw, sh, bw, bh, s)
    local bx = sw * 0.5 - bw / 2 - sw * 0.02;
    local by = sh * 0.5 + 12 * s;
    by = math.min(by, sh - 300 * s - bh);
    by = math.max(by, 40 * s);
    bx = math.max(20 * s, math.min(bx, sw - bw - 20 * s));
    return bx, by;
end

function M.draw(scale)
    local q = M.q;
    local io = imgui.GetIO();
    if q and q.gone then q = nil; end   -- its NPC left: the box goes
    if not q then
        M.box, M.rows = nil, nil;
        if M.drawsCursor then ownCursor(io, false); end
        return;
    end
    ownCursor(io, not M.cursorShown());
    local s = theme.s;
    local L = M.LOOK;
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;

    local QS, AS = 16, 15;                    -- text sizes: question, answers
    local pad, indent = 16 * s, 40 * s;       -- the edge; where answers start
    local qh, rh = 23 * s, 24 * s;            -- a question line, an answer row
    local widest = 0;
    for _, it in ipairs(q.list) do widest = math.max(widest, (W.measure(it[1], AS)) or 0); end
    local qw = q.question ~= '' and (W.measure(q.question, QS) or 0) or 0;
    local maxW = math.min(640 * s, sw - 40 * s);
    local bw = math.max(260 * s, math.min(maxW, math.max(qw + pad * 2, widest + indent + pad + 8 * s)));
    local qlines = q.question ~= '' and W.wrap(q.question, bw - pad * 2, QS) or {};
    local head = #qlines > 0 and (#qlines * qh + 6 * s) or 0;
    local bh = pad * 0.8 + head + #q.list * rh + pad * 0.8;
    local bx, by = M.place(sw, sh, bw, bh, s);

    imgui.SetNextWindowPos({ bx, by }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ bw, bh }, ImGuiCond_Always);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, 0);
    local began = imgui.Begin('###xihq_choice', { true }, FLAGS);
    local ok, err = pcall(function ()
        if not began then return; end
        local dl = imgui.GetWindowDrawList();
        dl:AddRectFilled({ bx, by }, { bx + bw, by + bh }, theme.u32(L.fill, L.fillA), 6 * s);
        dl:AddRect({ bx, by }, { bx + bw, by + bh }, theme.u32(L.edge, L.edgeA), 6 * s, 0, 1 * s);
        local y = by + pad * 0.8;
        for i, line in ipairs(qlines) do
            W.text(dl, bx + pad, y + (i - 1) * qh, line, L.question, QS, false, true);
        end
        y = y + head;
        local mx, my = imgui.GetMousePos();
        M.rows = {};
        -- the row you're on: the one under the mouse (a click picks it), else the game's cursor
        local over;
        for pos = 1, #q.list do
            local r = { bx + 6 * s, y + (pos - 1) * rh, bx + bw - 6 * s, y + pos * rh };
            M.rows[pos] = r;
            if mx >= r[1] and mx <= r[3] and my >= r[2] and my <= r[4] then over = pos; end
        end
        if over and not q.chosen and over ~= q.hover then q.hover = over; end
        if over and not q.chosen then   -- XIV's pointing hand over an answer
            pcall(function () require('modules.ui.cursor').point('link'); end);
        end
        -- an answer naming an item (a casket's "a potion.", a reward): its tooltip, as XIHQ's windows show it
        local hoverItem = over and q.list[over] and q.list[over][3];
        if hoverItem then pcall(M.itemTip, hoverItem); end
        -- a question about the item picked before (M.pinFor): its tooltip beside the box, in the place of the
        -- game's item info (not drawn), until it's answered
        if q.pin and not q.chosen then pcall(M.itemPin, q.pin, bx + bw + 12 * s, by, bx - 12 * s); end
        if q.mouse and (q.mouse[1] ~= mx or q.mouse[2] ~= my) then q.keyed = nil; end
        q.mouse = { mx, my };
        local at = (not q.chosen and not q.keyed and over) or q.cursor;
        for pos, it in ipairs(q.list) do
            local r = M.rows[pos];
            local on = pos == at;
            if on then band(dl, bx + pad * 0.6, r[2] + 1 * s, bx + bw - pad * 1.5, r[4] - 1 * s, L); end
            W.text(dl, bx + indent, r[2] + 3 * s, it[1], on and L.chosen or L.answer, AS, false, true);
        end
        y = y + #q.list * rh;
        M.box = { bx, by, bx + bw, by + bh };
        imgui.SetCursorScreenPos({ bx, by });
        imgui.InvisibleButton('##choice', { math.max(1, bw), math.max(1, bh) });
    end);
    imgui.End();
    imgui.PopStyleVar(2);
    if not ok then error(err, 0); end
end

---mouse: a click on an answer picks it; any click on the box is kept from the game (a click is its
---Enter, which would answer with its own cursor).
function M.mouse(e)
    local b = M.box;
    if not b or not M.q then return; end
    local msg = e.message;
    if msg ~= 0x201 and msg ~= 0x202 and msg ~= 0x203 then return; end
    if e.x < b[1] or e.x > b[3] or e.y < b[2] or e.y > b[4] then return; end
    if msg == 0x201 then
        local hit;
        for pos, r in ipairs(M.rows or {}) do
            if e.x >= r[1] and e.x <= r[3] and e.y >= r[2] and e.y <= r[4] then hit = pos; end
        end
        if debug.on then   -- (retail: "I picked Eastern Adoulin", the log said row 2, Western: where the rows were)
            local ys = {};
            for pos, r in ipairs(M.rows or {}) do ys[pos] = ('%d-%d'):format(r[2], r[4]); end
            debug.log('choice: click at %d,%d: row %s (rows y %s; the band on %s)', e.x, e.y, tostring(hit),
                table.concat(ys, ' '), tostring(M.q.hover));
        end
        if hit then M.choose(hit); end
    end
    e.blocked = true;
end

return M;
