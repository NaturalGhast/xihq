-- Treasure Caskets and the game's number box, from the server's own scripts (scripts/globals/caskets.lua)
-- and the zones' own data (Valkurm Dunes: its event 1002 and its dialogue file):
--   - the lock's hints, as the server words them, never rule out the right combination (lib/caskethints);
--   - the game's number box is read and answered as its own Enter does (lib/numentry);
--   - the casket's choices ("Which item will you obtain?", "(n chances remaining.)") are XIHQ's to show
--     (lib/eventdata: the item's article, the numbers' slots);
--   - XIHQ's box (modules/ui/numbox) gives what is typed or clicked.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['lib.debug'] = { on = false, log = function () end };
package.loaded['lib.caskethints'] = nil;
local hints = require('lib.caskethints');

-- The zone's own lines (Valkurm Dunes' dialogue file, PLAYER_OBTAINS_TEMP_ITEM 8101 + offset), filled in as
-- the game fills them: \n n is the server's number n, \12 n [a/b] picks by number n.
local LINES = {
    [7]  = "You have a hunch that the lock's combination is \12\1[greater/less] than \10\0.",
    [11] = 'You have a hunch that the second digit is \12\0[even/odd].',
    [12] = 'You have a hunch that the first digit is \12\0[even/odd].',
    [13] = 'You have a hunch that the combination is greater than \10\0 and less than \10\1.',
    [16] = 'You have a hunch that one of the two digits is \10\0.',
    [17] = 'You have a hunch that the second digit is \10\0, \10\1, or \10\2.',
    [18] = 'You have a hunch that the first digit is \10\0, \10\1, or \10\2.',
};
local function say(offset, a, b, c)
    local p = { [0] = a, b, c };
    local t = LINES[offset];
    t = t:gsub('\12(.)%[([^/]*)/([^%]]*)%]', function (n, x, y) return p[n:byte()] == 0 and x or y; end);
    t = t:gsub('\10(.)', function (n) return tostring(p[n:byte()]); end);
    return '\30\1' .. t .. '\127\49';   -- the log's own codes around it
end

-- Every hint the server's caskets.lua can give for combination c (its formulas; r: its random 1 to 9).
local function serverHints(c)
    local d = { math.floor(c / 10), c % 10 };
    local out = {};
    out[#out + 1] = say(12, d[1] % 2);
    out[#out + 1] = say(11, d[2] % 2);
    for i = 1, 2 do
        local v = d[i];
        local off = i == 1 and 18 or 17;
        if v <= 6 then out[#out + 1] = say(off, v, v + 1, v + 2);
        elseif v == 9 then out[#out + 1] = say(off, v - 2, v - 1, v);
        else out[#out + 1] = say(off, v - 1, v, v + 1); end
        out[#out + 1] = say(16, v);
    end
    for r = 1, 9 do
        for r2 = 1, 9 do
            local lo, hi;
            if d[1] == 1 then lo, hi = 10, 20 + r;
            elseif d[1] == 9 then lo, hi = 80 + r, 99;
            else lo, hi = d[1] * 10 - 10 + r, d[1] * 10 + 10 + r2; end
            out[#out + 1] = say(13, lo, hi);
        end
    end
    for g = 10, 99 do
        if g ~= c then out[#out + 1] = say(7, g, g > c and 1 or 0); end
    end
    return out;
end

test('the lock\'s hints, as the server words them, never rule out the right combination', function ()
    local kinds = {};
    for c = 10, 99 do
        for _, line in ipairs(serverHints(c)) do
            local h = hints.parse(line);
            if not h then error('not read: ' .. line); end
            kinds[h.kind] = true;
            if not hints.fits(c, h) then error(('%d ruled out by "%s"'):format(c, line)); end
        end
    end
    for _, k in ipairs({ 'parity', 'digits', 'either', 'range', 'guess' }) do eq(kinds[k], true, k .. ' read'); end
end);

test('the hints narrow it down: a wrong guess, a range, a digit', function ()
    hints.hints, hints.key = {}, nil;
    hints.where = function () return 103, 412, 'Treasure Casket'; end
    hints.line(say(7, 50, 1));        -- guessed 50: less
    local left, n = hints.left(hints.hints);
    eq(n, 40, 'below 50');
    eq(left[50], nil, '50 out');
    hints.line(say(13, 31, 58));
    hints.line(say(12, 1));           -- the first digit is odd
    left, n = hints.left(hints.hints);
    eq(n, 9, '31 to 49, first digit odd: 31-39');
    eq(left[39] and left[31] and not left[30] and not left[41], true, '31..39');
    hints.line(say(16, 7));           -- one of the digits is 7
    left, n = hints.left(hints.hints);
    eq(n, 1, 'only 37');
    eq(left[37], true, '37');
    hints.line('You were unable to glean anything from your examination of the lock.');
    eq(#hints.hints, 4, 'nothing learned: no hint');
    hints.line('It appears that the correct combination was 37.');
    eq(#hints.hints, 0, 'the lock done with: hints gone');
    eq(hints.parse('You obtain a potion.'), nil, 'other lines');
end);

test('the hints are kept for the casket targeted; another casket starts afresh', function ()
    hints.hints, hints.key = {}, nil;
    local target = { 103, 412, 'Treasure Casket' };
    hints.where = function () return target[1], target[2], target[3]; end
    hints.line(say(12, 0));
    eq(#hints.hints, 1, 'first');
    hints.track(103, 412);
    eq(#hints.hints, 1, 'the same casket opens the box: kept');
    target = { 103, 413, 'Treasure Casket' };
    hints.line(say(11, 1));
    eq(#hints.hints, 1, 'another casket: its own hints only');
    eq(hints.hints[1].first, false, 'the second digit\'s');
    hints.track(104, 413);
    eq(#hints.hints, 0, 'another zone: none');
end);

test('a new casket in a despawned one\'s index starts afresh (test drive, check 17: index 569)', function ()
    hints.hints, hints.key, hints.at, hints.chances = {}, nil, nil, nil;
    local target = { 103, 569, 'Treasure Casket', '10,20' };
    hints.where = function () return target[1], target[2], target[3], target[4]; end
    hints.line(say(12, 0));                      -- Examine: "the first digit is even"
    hints.track(103, 569, 4, '10,20');           -- its box: 4 chances left
    hints.line('You have a hunch that the lock\'s combination is less than 31.');   -- 31 guessed: 3 left
    eq(#hints.hints, 2, 'the first casket\'s two');
    eq(hints.chances, 3, 'the guess spent one');
    -- it despawns; a new casket takes index 569 somewhere else
    hints.track(103, 569, 5, '14,26');
    eq(#hints.hints, 0, 'elsewhere: none of the old hints');
    -- the same spot, but more chances than the old one had left
    target[4] = '14,26';
    hints.line(say(12, 0));
    hints.track(103, 569, 4, '14,26');
    hints.line('You have a hunch that the lock\'s combination is less than 31.');
    eq(#hints.hints, 2, 'its own two');
    hints.track(103, 569, 4, '14,26');
    eq(#hints.hints, 0, '4 chances where 3 were left: a new casket');
    -- the same casket keeps them: a Thief's Tools' range spends nothing
    hints.track(103, 569, 4, '14,26');
    hints.line('You have a hunch that the combination is greater than 31 and less than 58.');
    hints.track(103, 569, 4, '14,26');
    eq(#hints.hints, 1, 'the same casket: kept');
    hints.line('You have a hunch that the lock\'s combination is greater than 45.');
    hints.track(103, 569, 3, '14,26');
    eq(#hints.hints, 2, 'a guess, a chance less: kept');
end);

test('the grid: possible combinations in the theme\'s good colour, ruled out in its bad', function ()
    local saved = {};
    for _, k in ipairs({ 'imgui', 'modules.ui.theme', 'modules.ui.widgets', 'modules.ui.numbox' }) do saved[k] = package.loaded[k]; end
    package.loaded['imgui'] = setmetatable({}, { __index = function () return function () end; end });
    local good, bad = { 0.2, 0.55, 0.15, 1 }, { 0.75, 0.2, 0.15, 1 };
    package.loaded['modules.ui.theme'] = { s = 1, u32 = function () return 0; end, C = { good = good, bad = bad } };
    package.loaded['modules.ui.widgets'] = { measure = function () return 10, 10; end, text = function () end };
    package.loaded['modules.ui.numbox'] = nil;
    local ok, err = pcall(function ()
        local nb = require('modules.ui.numbox');
        local c, a = nb.cellColour(true, false);
        eq(a, 1, 'solid');
        eq(c[4], 1, 'solid colour');
        eq(c[2] > c[1] and c[2] > c[3], true, 'possible: the theme\'s green');
        local c2, a2 = nb.cellColour(false, false);
        eq(a2, 1, 'solid too');
        eq(c2[1] > c2[2] and c2[1] > c2[3], true, 'ruled out: the theme\'s red');
        local ch = nb.cellColour(false, true);
        eq(ch[1] > c2[1], true, 'hovered: brighter');
        package.loaded['modules.ui.theme'].C = { good = { 0.55, 0.85, 0.45, 1 }, bad = { 0.95, 0.40, 0.35, 1 } };
        local c3 = nb.cellColour(true, false);
        eq(c3[2] > c[2], true, 'follows the theme');
    end);
    for k, v in pairs(saved) do package.loaded[k] = v; end
    if not ok then error(err, 0); end
end);

-- ------------------------------------------------------------ the game's number box

-- FFXiMain's routines, as found (memory dump 2026-12-08), at made-up addresses.
local function fakeGame()
    local mem, calls = {}, {};
    local G = { mem = mem, calls = calls, CB = 0x1000, OPEN = 0x2000, DONE = 0x3000, PASS = 0x500, FLAG = 0x600,
        OBJP = 0x700, OBJ = 0x9000, MGR = 0x800 };
    local function put32(a, v) for k = 0, 3 do mem[a + k] = bit.band(bit.rshift(v, 8 * k), 0xFF); end end
    put32(G.CB + 0x0E, G.PASS); put32(G.CB + 0x2E, G.FLAG);
    put32(G.OPEN + 2, G.OBJP);
    put32(G.DONE + 5, 0x100 - (G.DONE + 9) + 0x10000);        -- CLOSE_EDIT at 0x10100
    put32(G.DONE + 32, 0x200 - (G.DONE + 36) + 0x10000);      -- RESET at 0x10200
    put32(G.DONE + 43, G.MGR);
    put32(G.DONE + 48, 0x300 - (G.DONE + 52) + 0x10000);      -- CLOSE at 0x10300
    G.put32 = put32;
    package.loaded['lib.numentry'] = nil;
    local ne = require('lib.numentry');
    ne.find = function (sig)
        if sig == ne.SIG_CB then return G.CB; end
        if sig:sub(1, #ne.SIG_OPEN) == ne.SIG_OPEN then
            eq(sig:sub(#ne.SIG_OPEN + 1), '00100000', 'the opening found by the answer routine\'s address');
            return G.OPEN;
        end
        if sig == ne.SIG_DONE then return G.DONE; end
        return 0;
    end
    ne.r8 = function (a) return mem[a] or 0; end
    ne.r16 = function (a) return (mem[a] or 0) + 256 * (mem[a + 1] or 0); end
    ne.r32 = function (a)
        local v = 0;
        for k = 3, 0, -1 do v = v * 256 + (mem[a + k] or 0); end
        return v;
    end
    ne.w8 = function (a, v) mem[a] = v; end
    ne.call = {
        closeEdit = function (f, obj, copy) calls[#calls + 1] = ('closeEdit %X %X %d'):format(f, obj, copy); end,
        answer = function (f, arg, text)
            local s = {};
            for k = 0, 15 do local c = mem[text + k]; if not c or c == 0 then break; end s[#s + 1] = string.char(c); end
            calls[#calls + 1] = ('answer %X %X "%s"'):format(f, arg, table.concat(s));
            mem[G.FLAG] = 0;   -- as the game's does
            put32(G.OBJ + 0x1C, G.CB);
        end,
        reset = function (f, obj) calls[#calls + 1] = ('reset %X %X'):format(f, obj); put32(obj + 0x1C, 0); end,
        closeMenu = function (f, mgr, menu, how) calls[#calls + 1] = ('closeMenu %X %X %X %d'):format(f, mgr, menu, how); end,
    };
    -- an open box: Valkurm Dunes' event 1002, its "71 12 03 80 04 80": kind ref 3 + 1, most characters ref 4
    function G.open(kind, max)
        put32(G.OBJP, G.OBJ);
        put32(G.OBJ + 0x08, 0xABC);
        put32(G.OBJ + 0x14, kind); put32(G.OBJ + 0x18, max);
        put32(G.OBJ + 0x1C, G.CB); put32(G.OBJ + 0x20, 0);
        mem[G.FLAG] = 1;
    end
    return G, ne;
end

-- Valkurm Dunes' Treasure Casket, locked (event 1002): its byte code and its references (the zone's event file)
local EV1002 = {
    0x03,0x09,0x00,0x02,0x80,0x03,0x0A,0x00,0x02,0x80,0x03,0x0B,0x00,0x02,0x80,0x03,0x0D,0x00,0x02,0x10,0x20,0x01,0x1C,0x00,0x80,0x48,0x13,0x80,0x23,0x24,0x14,0x80,
    0x02,0x80,0x02,0x80,0x25,0x02,0x00,0x10,0x02,0x80,0x00,0x47,0x04,0x03,0x0A,0x00,0x02,0x80,0x01,0xCA,0x04,0x02,0x00,0x10,0x03,0x80,0x00,0xCA,0x04,0x03,0x0A,0x00,
    0x03,0x80,0x03,0x02,0x10,0x0D,0x00,0x24,0x15,0x80,0x02,0x80,0x02,0x80,0x25,0x02,0x00,0x10,0x02,0x80,0x00,0x71,0x04,0x03,0x09,0x00,0x02,0x80,0x01,0xAC,0x04,0x02,
    0x00,0x10,0x03,0x80,0x00,0x9C,0x04,0x03,0x09,0x00,0x03,0x80,0x48,0x16,0x80,0x23,0x71,0x12,0x03,0x80,0x04,0x80,0x71,0x13,0x0B,0x00,0x02,0x0B,0x00,0x17,0x80,0x03,
};
local EV1002_AT = 0x0412;   -- where it starts in the actor's code
local REFS = { [0] = 0x3C, 0xFFFFFFFF, 0, 1, 2, 3, 4, 5, 6, 7, 8, 0x1F9F, 0x1FB9, 0x1FA1, 0xF, 0x10, 0x1F, 0x1FA0, 0x1FA2,
    0x1FA7, 0x1FA8, 0x1FA9, 0x1FAA, 0xA, 0x270F };

test('a Treasure Casket\'s lock asks two digits of the game\'s number box (its event 1002)', function ()
    local at;
    for i = 1, #EV1002 - 5 do
        if EV1002[i] == 0x71 and EV1002[i + 1] == 0x12 then at = i; break; end
    end
    eq(at ~= nil, true, '71 12 in the event');
    local function ref(lo, hi) local v = lo + 256 * hi; eq(v >= 0x8000, true, 'a reference'); return REFS[v - 0x8000]; end
    eq(ref(EV1002[at + 2], EV1002[at + 3]) + 1, 2, 'kind 2: a number');
    eq(ref(EV1002[at + 4], EV1002[at + 5]), 2, 'two characters');
    eq(EV1002[at + 6], 0x71, 'then its wait');
    eq(EV1002[at + 7], 0x13, '... 71 13');
    -- the menus before it are the zone's messages 8104 and 8105
    eq(REFS[0x14], 0x1FA8, '"What will you do?"');
    eq(REFS[0x15], 0x1FA9, '"(n chances remaining.)"');
end);

test('the server reads the event\'s answers as the casket\'s choices (caskets.lua onEventFinish)', function ()
    -- the event sends w9 | w10 << 8 | w11 << 16: enter (1, 1, n), examine (2, 1, 0), give up (0, 0 or 1, ...)
    local function server(option)
        return bit.lshift(1, option - 1), bit.rshift(option, 16);
    end
    local choice, n = server(bit.bor(1, 0x100, bit.lshift(45, 16)));
    eq(choice, 1, 'entered: input'); eq(n, 45, 'the number');
    choice = server(2 + 0x100);
    eq(choice, 2, 'examine (258)');
    choice, n = server(bit.bor(1, 0x100, bit.lshift(0, 16)));
    eq(choice == 1 and not (n > 9 and n < 100), true, 'nothing typed: no chance spent');
end);

test('the game\'s number box: read while open, answered as its own Enter does', function ()
    local G, ne = fakeGame();
    eq(ne.state(), nil, 'none open');
    G.open(2, 2);
    local st = ne.state();
    eq(st and st.numeric, true, 'open: a number');
    eq(st.max, 2, 'two digits');
    eq(st.obj, G.OBJ, 'the box');
    eq(ne.answer('4567'), true, 'answered');
    eq(table.concat(G.calls, ' | '),
        'closeEdit 10100 9000 0 | answer 1000 0 "45" | reset 10200 9000 | closeMenu 10300 800 ABC 1',
        'its field closed (not copied), the event given "45", the box cleared and closed');
    eq(G.mem[G.FLAG], 0, 'the event goes on');
    eq(ne.state(), nil, 'closed');
    eq(ne.answer('12'), false, 'nothing to answer');
    -- another routine waiting on the box (a text box of another kind): not the event's
    G.open(2, 2);
    G.put32(G.OBJ + 0x1C, 0x4444);
    eq(ne.state(), nil, 'not the event\'s');
    G.open(5, 16);
    eq(ne.state().numeric, false, 'kind 5: text, not a number');
end);

test('the entity waiting on the box: its engine on 71 11 / 71 13', function ()
    local G, ne = fakeGame();
    local engines = { [7] = 0x50000, [412] = 0x60000 };
    ne.ENTITIES = 500;
    ne.engine = function (i) return engines[i] or 0; end
    local function engine(ev, code, exec, b1, b2)
        G.put32(ev + 0x20, code);
        G.mem[ev + 0x256], G.mem[ev + 0x257] = exec % 256, math.floor(exec / 256);
        G.mem[code + exec], G.mem[code + exec + 1] = b1, b2;
    end
    engine(0x50000, 0x70000, 0x10, 0x24, 0x15);   -- another on a choice
    engine(0x60000, 0x80000, EV1002_AT + 0x7E, 0x71, 0x13);
    eq(ne.asker(), 412, 'the casket');
end);

-- ------------------------------------------------------------ the casket's choices in XIHQ's box

local ITEM = '\127\128\1\1\1\1 \1\5$\130\128\128\128.';   -- the zone's "<article> <item n>." for slot 0
local function slot(n) return ITEM:gsub('\130\128\128\128', '\130' .. string.char(0x80 + n) .. '\128\128'); end
local PICK = 'Which item will you obtain?\7\11None of them.' .. (function ()
    local t = {};
    for n = 0, 7 do t[#t + 1] = '\7' .. slot(n); end
    return table.concat(t);
end)() .. '\1271\0\7';
local CHANCES = 'What will you do? (\10\0 chances remaining.)\7\11Give up.\7Enter a combination.\7Examine the lock.\1271\0\7';

test('a casket\'s items and chances: read from the event\'s slots, each item with its article', function ()
    package.loaded['lib.eventdata'] = nil;
    local data = require('lib.eventdata');
    local items = { [4112] = { 'potion', 0 }, [12816] = { 'scale cuisses', 2 }, [4099] = { 'earth crystal', 1 },
        [507] = { 'Goblin mail', 3 } };
    local work = { [0] = 4112, 12816, 4099, 507, 0, 0, 0, 0 };
    local ctx = {
        params = {}, work = function (n) return work[n] or 0; end,
        itemName = function (id) return items[id] and items[id][1]; end,
        itemArticle = function (id) return items[id] and items[id][2]; end,
    };
    local q = data.decodeBest(PICK, ctx);
    -- the event's mask (its slot 8): the empty slots' options left out
    local list = data.visible(q, 0x1E0);
    eq(data.unread(q, list), false, 'XIHQ shows it');
    eq(#list, 5, 'none of them, and four items');
    eq(list[2][1], 'a potion.', 'a');
    eq(list[3][1], 'a pair of scale cuisses.', 'a pair of');
    eq(list[4][1], 'an earth crystal.', 'an');
    eq(list[5][1], 'a suit of Goblin mail.', 'a suit of');
    eq(list[5][2], 4, 'answered as option 4');
    -- "(n chances remaining.)": the number in slot 0 (as the event's parameter 0), none from slot 37 on
    work = { [0] = 3 };
    q = data.decodeBest(CHANCES, ctx);
    eq(q.question, 'What will you do? (3 chances remaining.)', 'the chances');
    eq(#q.options, 3, 'give up, enter, examine');
    -- a home point's list keeps its slot 37 on (its zone names)
    eq(data.article(nil, 'apple'), 'an', 'no article given: by the name');
end);

test('a casket\'s item rows carry their items, for their tooltips; other rows none', function ()
    package.loaded['lib.eventdata'] = nil;
    local data = require('lib.eventdata');
    local names = { [4112] = 'potion', [12816] = 'scale cuisses' };
    local work = { [0] = 4112, 12816, 0, 0, 0, 0, 0, 0 };
    local ctx = { params = {}, work = function (n) return work[n] or 0; end,
        itemName = function (id) return names[id]; end, itemArticle = function () return 0; end };
    local q = data.decodeBest(PICK, ctx);
    local list = data.visible(q, 0x1F8);
    eq(#list, 3, 'none of them, two items');
    eq(list[1][3], nil, '"None of them.": no item');
    eq(list[2][3], 4112, 'a potion: 4112');
    eq(list[3][3], 12816, 'scale cuisses: 12816');
    q = data.decodeQuery(CHANCES, ctx);
    eq(next(q.items), nil, 'no items in "Give up / Enter / Examine"');
end);

-- Kazham, Ronta-Onta, event 273 (Trial by Fire's reward): message 10528, its items in work slots 5, 6, 1, 2
local DESIRE = 'What do you desire?\7\11' .. slot(5) .. '\7' .. slot(6) .. '\7' .. slot(1) .. '\7' .. slot(2)
    .. '\7Gil.\7Nothing (a pact with the avatar).\1271\0\7';

test('an Avatar quest\'s reward choice: each item row carries its item, Gil and the pact none', function ()
    package.loaded['lib.eventdata'] = nil;
    local data = require('lib.eventdata');
    local names = { [17665] = 'Ifrit\'s blade', [13241] = 'fire belt', [13560] = 'fire ring', [1203] = 'Egil\'s torch' };
    local work = { [5] = 17665, [6] = 13241, [1] = 13560, [2] = 1203 };
    local ctx = { params = { [0] = 0, 1, 0, 0, 0 }, work = function (n) return work[n] or 0; end,
        itemName = function (id) return names[id]; end, itemArticle = function () return 0; end };
    local q = data.decodeBest(DESIRE, ctx);
    local list = data.visible(q, 0);
    eq(#list, 6, 'four items, Gil, the pact');
    eq(list[1][3], 17665, "Ifrit's Blade");
    eq(list[2][3], 13241, 'Fire Belt');
    eq(list[3][3], 13560, 'Fire Ring');
    eq(list[4][3], 1203, "Egil's Torch");
    eq(list[5][3], nil, 'Gil: none');
    eq(list[6][3], nil, 'the pact: none');
    list = data.visible(q, 0x4);   -- the Fire Ring already owned: hidden
    eq(list[3][3], 1203, 'rows after a hidden one keep their own items');
end);

test('the choice box: an item row hovered shows that item\'s tooltip', function ()
    local saved = {};
    for _, k in ipairs({ 'imgui', 'modules.ui.theme', 'modules.ui.widgets', 'modules.ui.windows.choice', 'lib.gamestate', 'lib.debug' }) do
        saved[k] = package.loaded[k];
    end
    local mouse = { -1, -1 };
    local dl = setmetatable({}, { __index = function () return function () end; end });
    package.loaded['imgui'] = setmetatable({
        GetIO = function () return { DisplaySize = { x = 1920, y = 1080 } }; end,
        GetMousePos = function () return mouse[1], mouse[2]; end,
        Begin = function () return true; end,
        GetWindowDrawList = function () return dl; end,
    }, { __index = function () return function () end; end });
    package.loaded['modules.ui.theme'] = { s = 1, u32 = function () return 0; end };
    package.loaded['modules.ui.widgets'] = { measure = function () return 100, 14; end,
        wrap = function (t) return { t }; end, text = function () end };
    package.loaded['lib.gamestate'] = {};
    package.loaded['lib.debug'] = { on = false, log = function () end };
    package.loaded['modules.ui.windows.choice'] = nil;
    local ok, err = pcall(function ()
        local choice = require('modules.ui.windows.choice');
        choice.cursorShown = function () return true; end
        local tipped = {};
        choice.itemTip = function (id) tipped[#tipped + 1] = id; return true; end
        choice.q = { question = 'Which item will you obtain?', cursor = 1,
            list = { { 'None of them.', 0 }, { 'a potion.', 1, 4112 }, { 'a pair of scale cuisses.', 2, 12816 } } };
        choice.draw(1);
        eq(#tipped, 0, 'not hovered: no tooltip');
        local function over(pos)
            local r = choice.rows[pos];
            mouse = { (r[1] + r[3]) / 2, (r[2] + r[4]) / 2 };
            choice.draw(1);
        end
        over(3);
        eq(tipped[1], 12816, 'the scale cuisses\' tooltip');
        over(1);
        eq(#tipped, 1, '"None of them.": none');
        over(2);
        eq(tipped[2], 4112, 'the potion\'s');
    end);
    for k, v in pairs(saved) do package.loaded[k] = v; end
    if not ok then error(err, 0); end
end);

-- ------------------------------------------------------------ XIHQ's box

test('XIHQ\'s number box: a casket\'s, with its chances; gives what is typed or clicked', function ()
    local saved = {};
    for _, k in ipairs({ 'imgui', 'modules.ui.theme', 'modules.ui.widgets', 'modules.ui.numbox' }) do saved[k] = package.loaded[k]; end
    package.loaded['imgui'] = setmetatable({}, { __index = function () return function () end; end });
    package.loaded['modules.ui.theme'] = { s = 1, u32 = function () return 0; end };
    package.loaded['modules.ui.widgets'] = { measure = function () return 10, 10; end, text = function () end };
    package.loaded['modules.ui.numbox'] = nil;
    local ok, err = pcall(function ()
        local nb = require('modules.ui.numbox');
        local open, given = true, {};
        nb.state = function () return open and { obj = 1, kind = 2, max = 2, numeric = true } or nil; end
        nb.answer = function (t) given[#given + 1] = t; open = false; return true; end
        nb.asker = function () return 412; end
        nb.entityName = function () return 'Treasure Casket'; end
        nb.zone = function () return 103; end
        nb.params = function () return { [0] = 4 }; end
        nb.tick(true);
        eq(nb.shown(), true, 'up');
        eq(nb.q.casket, true, 'a casket');
        eq(nb.q.chances, 4, 'its chances (the event\'s parameter 0)');
        eq(nb.give('4x5'), true, 'given');
        eq(given[1], '45', 'digits only');
        eq(nb.give('45'), false, 'once');
        nb.tick(true);
        eq(nb.shown(), false, 'the game\'s box closed: XIHQ\'s too');
        open = true;
        nb.tick(false);
        eq(nb.shown(), false, 'XIHQ off: the game\'s box');
        nb.tick(true);
        nb.give('');
        eq(given[2], '', 'Give Up: nothing (no chance spent)');
        nb.tick(true);
        open = true;
        nb.entityName = function () return 'Magian Moogle'; end
        nb.tick(true); nb.tick(true);
        eq(nb.q.casket, nil, 'another\'s number: the plain box');
        eq(nb.label({ kind = 'range', lo = 31, hi = 58 }), '31 to 58', 'a range');
        eq(nb.label({ kind = 'guess', guess = 50, more = false }), 'Below 50', 'a guess');
    end);
    for k, v in pairs(saved) do package.loaded[k] = v; end
    if not ok then error(err, 0); end
end);

test('the asker leaving the world: the number box gives nothing (Give Up) and the hints go', function ()
    local saved = {};
    for _, k in ipairs({ 'imgui', 'modules.ui.theme', 'modules.ui.widgets', 'modules.ui.numbox' }) do saved[k] = package.loaded[k]; end
    package.loaded['imgui'] = setmetatable({}, { __index = function () return function () end; end });
    package.loaded['modules.ui.theme'] = { s = 1, u32 = function () return 0; end };
    package.loaded['modules.ui.widgets'] = { measure = function () return 10, 10; end, text = function () end };
    package.loaded['modules.ui.numbox'] = nil;
    local ok, err = pcall(function ()
        local nb = require('modules.ui.numbox');
        local open, given, now, sid = true, {}, 0, 17199673;
        nb.state = function () return open and { obj = 1, kind = 2, max = 2, numeric = true } or nil; end
        nb.answer = function (t) given[#given + 1] = t; open = false; return true; end
        nb.asker = function () return 569; end
        nb.entityName = function () return 'Treasure Casket'; end
        nb.zone = function () return 103; end
        nb.params = function () return { [0] = 4 }; end
        nb.at = function () return '10,20'; end
        nb.now = function () return now; end
        nb.presence = function () return sid; end
        hints.forget();
        hints.where = function () return 103, 569, 'Treasure Casket', '10,20'; end
        nb.tick(true);
        hints.line(say(12, 0));
        eq(#hints.hints, 1, 'a hint');
        nb.tick(true);
        eq(#given, 0, 'there: nothing given');
        sid = nil; now = 0.1;
        nb.tick(true);
        eq(#given, 0, 'a moment gone: waits');
        sid = 17199673; now = 0.2;
        nb.tick(true);
        sid = nil; now = 0.3;
        nb.tick(true);
        now = 0.9;
        nb.tick(true);
        eq(given[1], '', 'gone half a second: nothing given (no chance spent)');
        eq(#hints.hints, 0, 'its hints gone');
        nb.tick(true);
        eq(nb.shown(), false, 'the box closed');
        -- another casket in the index (a new server id)
        open, sid, now = true, 17199673, 1;
        nb.tick(true);
        sid = 17199674; now = 2;
        nb.tick(true); now = 3; nb.tick(true);
        eq(given[2], '', 'its index another\'s: closed too');
        -- not in the world when asked (an event's own entity): never closed for it
        open, sid, now = true, nil, 4;
        nb.tick(true); now = 9; nb.tick(true);
        eq(#given, 2, 'nothing to watch');
    end);
    for k, v in pairs(saved) do package.loaded[k] = v; end
    if not ok then error(err, 0); end
end);

test('the event\'s NPC leaving the world: its choice cancelled with Esc, XIHQ\'s box gone', function ()
    local saved = {};
    for _, k in ipairs({ 'imgui', 'modules.ui.theme', 'modules.ui.widgets', 'modules.ui.windows.choice', 'lib.gamestate', 'lib.debug' }) do
        saved[k] = package.loaded[k];
    end
    package.loaded['imgui'] = setmetatable({}, { __index = function () return function () end; end });
    package.loaded['modules.ui.theme'] = { s = 1, u32 = function () return 0; end };
    package.loaded['modules.ui.widgets'] = { measure = function () return 100, 14; end };
    package.loaded['lib.gamestate'] = {};
    package.loaded['lib.debug'] = { on = false, log = function () end };
    package.loaded['modules.ui.windows.choice'] = nil;
    local ok, err = pcall(function ()
        local choice = require('modules.ui.windows.choice');
        local now, sid, taps, menu = 0, 17199673, {}, nil;
        choice.now = function () return now; end
        choice.presence = function () return sid; end
        choice.menu = function () return menu; end
        choice.serverOn = function () return false; end
        choice.tap = function (k) taps[#taps + 1] = k; end
        menu = choice.MENU;
        local function ask()
            choice.q = { question = 'Give up / Enter / Examine', cursor = 1, npc = 'Treasure Casket', npcAt = 569,
                sid = 17199673, list = { { 'Give up.', 0 }, { 'Enter a combination.', 1 } } };
        end
        ask();
        hints.forget();
        hints.where = function () return 103, 569, 'Treasure Casket', '10,20'; end
        hints.line(say(12, 0));
        choice.tick(true);
        eq(#taps, 0, 'there: nothing');
        sid = nil; now = 0.6;
        choice.tick(true);
        now = 1.2;
        choice.tick(true);
        now = 1.4;
        choice.tick(true);
        eq(taps[1], 0x01, 'gone: Esc, the game\'s own cancel');
        eq(#hints.hints, 0, 'the casket\'s hints gone');
        eq(choice.q.gone ~= nil, true, 'XIHQ\'s box gone');
        menu = nil;
        choice.tick(true);
        eq(choice.q, nil, 'the game\'s choice closed: done');
        -- a choice Esc doesn't close: XIHQ's box back, not watched again
        menu = choice.MENU; ask(); taps = {};
        sid = 5; now = 10; choice.tick(true); now = 11; choice.tick(true);
        eq(taps[1], 0x01, 'its NPC replaced: Esc');
        now = 14; choice.tick(true);
        eq(choice.q.gone, nil, 'still up after Esc: shown again');
        now = 20; choice.tick(true);
        eq(#taps, 1, 'once');
        -- an answer on its way: left alone
        ask(); choice.q.chosen = true; taps = {}; choice.seq = nil;
        sid = nil; now = 30; choice.tick(true); now = 31; choice.tick(true);
        eq(#taps, 0, 'answered: no Esc');
    end);
    for k, v in pairs(saved) do package.loaded[k] = v; end
    if not ok then error(err, 0); end
end);

-- An event's start packet as the server sends it: UniqueNo at 0x04, ActIndex at 0x08 (0x032, 0x033) or at
-- 0x28 after the eight numbers (0x034).
local function u32(n) return string.char(n % 256, math.floor(n / 256) % 256, math.floor(n / 65536) % 256, math.floor(n / 16777216) % 256); end
local function u16(n) return string.char(n % 256, math.floor(n / 256) % 256); end
local function startPacket(id, sid, idx)
    if id == 0x034 then
        return '\52\26\0\0' .. u32(sid) .. u32(4) .. string.rep('\0', 28) .. u16(idx) .. string.rep('\0', 10);
    end
    return string.char(id) .. '\0\0\0' .. u32(sid) .. u16(idx) .. string.rep('\0', 10);
end

test('the event\'s NPC is kept from its start packet, when it stood in the world then', function ()
    package.loaded['lib.eventdata'] = nil;
    local data = require('lib.eventdata');
    local world = { [651] = 17199755 };
    data.inWorld = function (idx, id) return world[idx] == id; end
    data.entityName = function (idx) return idx == 651 and 'Treasure Casket' or 'Natghast'; end
    data.packet_in({ id = 0x034, data = startPacket(0x034, 17199755, 651) });
    local id, name = data.startedBy(651);
    eq(id, 17199755, '0x034: its id'); eq(name, 'Treasure Casket', 'its name');
    eq(data.params[0], 4, 'the numbers still read');
    eq(data.startedBy(652), nil, 'another index: none');
    data.packet_in({ id = 0x032, data = startPacket(0x032, 17199756, 652) });
    eq(data.startedBy(652), nil, 'not in the world when it started (an event\'s own entity): none');
    world[653] = 17199757;
    data.packet_in({ id = 0x032, data = startPacket(0x032, 17199757, 653) });
    eq(data.startedBy(653), 17199757, '0x032');
end);

test('a choice back after its NPC left (a casket despawned under the game\'s chat line): Esc at once', function ()
    local saved = {};
    for _, k in ipairs({ 'imgui', 'modules.ui.theme', 'modules.ui.widgets', 'modules.ui.windows.choice', 'lib.gamestate', 'lib.debug' }) do
        saved[k] = package.loaded[k];
    end
    package.loaded['imgui'] = setmetatable({}, { __index = function () return function () end; end });
    package.loaded['modules.ui.theme'] = { s = 1, u32 = function () return 0; end };
    package.loaded['modules.ui.widgets'] = { measure = function () return 100, 14; end };
    package.loaded['lib.gamestate'] = {};
    package.loaded['lib.debug'] = { on = false, log = function () end };
    package.loaded['modules.ui.windows.choice'] = nil;
    local ok, err = pcall(function ()
        local choice = require('modules.ui.windows.choice');
        local now, sid, was, taps = 0, nil, 17199755, {};
        choice.now = function () return now; end
        choice.presence = function () return sid; end
        choice.startedBy = function (idx) if idx == 651 and was then return was, 'Treasure Casket'; end end
        choice.menu = function () return choice.MENU; end
        choice.serverOn = function () return false; end
        choice.tap = function (k) taps[#taps + 1] = k; end
        -- what load finds for the NPC
        local id, goneAt, name = choice.asker(651);
        eq(id, 17199755, 'watched by the id it started with'); eq(goneAt, -math.huge, 'gone already');
        eq(name, 'Treasure Casket', 'its name (the casket\'s hints go)');
        sid = 17199999;
        id, goneAt = choice.asker(651);
        eq(id, 17199755, 'its index another\'s: the event\'s NPC'); eq(goneAt, -math.huge, 'gone already');
        sid = 17199755;
        id, goneAt = choice.asker(651);
        eq(id, 17199755, 'there'); eq(goneAt, nil, 'not gone');
        was, sid = nil, nil;
        id = choice.asker(651);
        eq(id, nil, 'never in the world: nothing to watch');
        -- the box loaded with its NPC gone: Esc the same frame, never drawn
        was, sid = 17199755, nil;
        hints.forget();
        hints.where = function () return 103, 651, 'Treasure Casket', '10,20'; end
        hints.line(say(12, 0));
        local s2, g2, n2 = choice.asker(651);
        choice.q = { question = 'Which item will you obtain?', cursor = 1, npc = n2, npcAt = 651, sid = s2, goneAt = g2,
            list = { { 'A potion.', 0 } } };
        now = 4893;
        choice.tick(true);
        eq(taps[1], 0x01, 'Esc at once');
        eq(choice.q.gone ~= nil, true, 'XIHQ\'s box gone');
        eq(#hints.hints, 0, 'the casket\'s hints gone');
    end);
    for k, v in pairs(saved) do package.loaded[k] = v; end
    if not ok then error(err, 0); end
end);

test('a number box opened with its asker gone already: nothing given at once', function ()
    local saved = {};
    for _, k in ipairs({ 'imgui', 'modules.ui.theme', 'modules.ui.widgets', 'modules.ui.numbox' }) do saved[k] = package.loaded[k]; end
    package.loaded['imgui'] = setmetatable({}, { __index = function () return function () end; end });
    package.loaded['modules.ui.theme'] = { s = 1, u32 = function () return 0; end };
    package.loaded['modules.ui.widgets'] = { measure = function () return 10, 10; end, text = function () end };
    package.loaded['modules.ui.numbox'] = nil;
    local ok, err = pcall(function ()
        local nb = require('modules.ui.numbox');
        local open, given = true, {};
        nb.state = function () return open and { obj = 1, kind = 2, max = 2, numeric = true } or nil; end
        nb.answer = function (t) given[#given + 1] = t; open = false; return true; end
        nb.asker = function () return 651; end
        nb.entityName = function () return ''; end   -- gone: no name left
        nb.zone = function () return 103; end
        nb.params = function () return { [0] = 4 }; end
        nb.at = function () return '10,20'; end
        nb.now = function () return 5; end
        nb.presence = function () return nil; end
        nb.startedBy = function () return 17199755, 'Treasure Casket'; end
        hints.forget();
        hints.where = function () return 103, 651, 'Treasure Casket', '10,20'; end
        hints.line(say(12, 0));
        nb.tick(true);
        eq(given[1], '', 'nothing given, the frame it opens');
        eq(#hints.hints, 0, 'the casket\'s hints gone');
        nb.tick(true);
        eq(nb.shown(), false, 'the box closed');
    end);
    for k, v in pairs(saved) do package.loaded[k] = v; end
    if not ok then error(err, 0); end
end);

return results;
