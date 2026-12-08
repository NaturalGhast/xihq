-- Tests for the choice box's names read from the game's d_msg files and the event's strings
-- (lib/eventdata.lua). Run with: .venv\Scripts\python.exe tests\run.py
local data = require('lib.eventdata');

local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = pcall(fn);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

-- d_msg files laid out as the game's: fields (numbers or strings), fixed entries or an index, XOR 0xFF.
local function u32(n) return string.char(n % 256, math.floor(n / 256) % 256, math.floor(n / 65536) % 256, math.floor(n / 16777216) % 256); end
local function entry(fields)
    local head, body = u32(#fields), {};
    local at = 4 + 8 * #fields;
    for _, f in ipairs(fields) do
        local b;
        if type(f) == 'string' then
            b = u32(1) .. string.rep('\0', 24) .. f .. '\0';
            b = b .. string.rep('\0', (4 - #b % 4) % 4);
        else
            b = u32(f);
        end
        head = head .. u32(at) .. u32(type(f) == 'string' and 0 or 1);
        body[#body + 1] = b;
        at = at + #b;
    end
    return head .. table.concat(body);
end
local function xor(s)
    return (s:gsub('.', function (c) return string.char(bit.bxor(c:byte(), 0xFF)); end));
end
local function dmsg(entries, fixed)
    local toc, blob = {}, {};
    local es = 0;
    if fixed then for _, e in ipairs(entries) do es = math.max(es, #e); end end
    local off = 0;
    for _, e in ipairs(entries) do
        if fixed then e = e .. string.rep('\0', es - #e); end
        toc[#toc + 1] = u32(off) .. u32(#e);
        blob[#blob + 1] = e;
        off = off + #e;
    end
    local index = fixed and '' or table.concat(toc);
    local rest = index .. table.concat(blob);
    local header = 'd_msg\0\0\0' .. '\1\0' .. '\1\0' .. '\3\0' .. '\0\0' .. u32(3) .. u32(0x40 + #rest) .. u32(0x40)
        .. u32(#index) .. u32(es) .. u32(#rest - #index) .. u32(#entries) .. u32(1);
    return header .. string.rep('\0', 0x40 - #header) .. xor(rest);
end

local FILES = {
    -- key items: id, a number, two blank strings, name, plural, description; not in id order
    [55695] = dmsg({
        entry({ 0, 3, '', '', 'in-text name', 'in-text names', 'English Description' }),
        entry({ 2602, 2, '', '', 'Rala eudaemon', 'Rala eudaemons', '...' }),
        entry({ 1271, 2, '', '', 'traverser stone', 'traverser stones', 'A magically imbued stone.' }),
        entry({ 1272, 2, '', '', '.', '.', '' }),
    }, true),
    -- chocobo name words, by their order
    [55474] = dmsg({ entry({ 'G' }), entry({ 'I' }), entry({ 'Q' }), entry({ 'Fat' }) }),
    -- Crystal War quests (55715 + 7) and WotG missions (+ 8): id, name, description
    [55722] = dmsg({ entry({ 0, 'Lost in Translocation', '...' }), entry({ 19, 'Light in the Darkness', '...' }),
        entry({ 36, 'Fire in the Hole', '...' }) }),
    [55723] = dmsg({ entry({ 0, 'Cavernous Maws', '...' }), entry({ 23, 'Distorter of Time', '...' }) }),
    [55724] = dmsg({ entry({ 1, 'Smokescreen I (S)', '...' }) }),
};
data.readFile = function (id) return FILES[id]; end

test('d_msg: entries by id (fixed size) and by order (an index)', function ()
    eq(data.keyItemPlural(1271), 'traverser stones', 'plural, by id');
    eq(data.keyItemPlural(2602), 'Rala eudaemons', 'another');
    eq(data.keyItemPlural(9999), nil, 'missing id');
    eq(data.chocoboWord(0), 'G', 'word 0');
    eq(data.chocoboWord(3), 'Fat', 'word 3');
    eq(data.chocoboWord(4), nil, 'past the end');
    eq(data.objectiveName(7, 19), 'Light in the Darkness', 'list 7');
    eq(data.objectiveName(8, 23), 'Distorter of Time', 'list 8');
    eq(data.objectiveName(9, 1), nil, 'a list not checked');
    eq(data.dmsgEntry(12345, 1), nil, 'no file');
end)

local function decode(raw, ctx)
    ctx = ctx or {};
    ctx.params = ctx.params or {};
    local lines = {};
    ctx.trace = function (l) lines[#lines + 1] = l; end
    local q = data.decodeQuery(raw, ctx);
    local list = data.visible(q, ctx.mask or 0);
    return q, data.unread(q, list), list, table.concat(lines, '\n');
end

test('choice: counted key items (35) from a slot, plural', function ()
    local work = { [0] = 1271, [1] = 1272 };
    local q, un, _, tr = decode('Use how many \1\5\53\130\128\128\128?\11None for now.\7\0',
        { work = function (n) return work[n]; end });
    eq(q.question, 'Use how many traverser stones?', 'question');
    eq(un, false, 'read');
    assert(tr:find('keyitems (35) slot 0 (work 0) = 1271', 1, true), tr);
    -- an unused id ("."), an empty slot: the game's menu
    q, un = decode('Use \1\5\53\130\129\128\128?\11Yes.\7\0', { work = function (n) return work[n]; end });
    eq(un, true, '"." is not a name');
    q, un = decode('Use \1\5\53\130\130\128\128?\11Yes.\7\0', { work = function (n) return work[n]; end });
    eq(un, true, 'empty slot');
end)

test('choice: objectives (01 08 81/83): a list, then a slot', function ()
    -- Ruhotz entrance as the server starts it: (0, 0, 19); options with 0 are hidden by the mask
    local raw = 'Attempt which objective?\7\11None.\7'
        .. '\1\8\131\129\135\128\130\128\128\128.\7'      -- 83 (7, slot 0)
        .. '\1\8\131\129\136\128\130\129\128\128.\7'      -- 83 (8, slot 1)
        .. '\1\8\129\129\135\128\130\130\128\128.\7\0'    -- 81 (7, slot 2)
    local p = { [0] = 0, [1] = 0, [2] = 19 };
    local q, un, list = decode(raw, { params = p, mask = 6 });
    eq(un, false, 'shown ones read');
    eq(#list, 2, 'None and one objective');
    eq(list[2][1], 'Light in the Darkness.', 'quest 19 of list 7');
    p = { [0] = 0, [1] = 23, [2] = 0 };
    q, un, list = decode(raw, { params = p, mask = 10 });
    eq(list[2][1], 'Distorter of Time.', 'mission 23 of list 8');
    -- a list not checked against the server: the game's
    q, un = decode('Go?\11\1\8\129\129\137\128\130\128\128\128.\7\0', { params = { [0] = 1 } });
    eq(un, true, 'list 9');
end)

test('choice: chocobo name words (86) and a chocobo\'s name (84) from the event\'s strings', function ()
    local work = { [0] = 3, [1] = 0, [2] = 7 };
    local q, un, list = decode('Choose a word.\11\1\5\134\130\128\128\128\7\1\5\134\130\129\128\128\7\0',
        { work = function (n) return work[n]; end });
    eq(un, false, 'read');
    eq(list[1][1], 'Fat', 'word 3');
    eq(list[2][1], 'G', 'word 0 is a word');
    q, un = decode('Choose a word.\11\1\5\134\130\130\128\128\7\0', { work = function (n) return work[n]; end });
    eq(un, true, 'past the list');

    -- 0x033: strings at 0x10, numbers at 0x50
    local function pad16(s) return s .. string.rep('\0', 16 - #s); end
    local pk = string.rep('\0', 0x10) .. pad16('GFat') .. pad16('G') .. pad16('Fat') .. pad16('')
        .. u32(5) .. string.rep('\0', 28);
    data.packet_in({ id = 0x033, data = pk });
    eq(data.eventString(0), 'GFat', 'string 0');
    eq(data.eventString(3), nil, 'empty');
    eq(data.params[0], 5, 'its numbers');
    local RETIRE = 'Retire \1\5\132\130\128\128\128?\11Yes.\7Not yet!\7\0';
    q, un = decode(RETIRE, { work = function () return 99; end });
    eq(q.question, 'Retire GFat?', 'the name, not the work');
    eq(un, false, 'read');
    -- 0x05D: numbers at 0x04, strings at 0x24
    local up = string.rep('\0', 0x24) .. pad16('IrisAudace') .. pad16('Iris') .. pad16('Audace') .. pad16('Audace');
    data.packet_in({ id = 0x05D, data = up });
    q = decode(RETIRE, {});
    eq(q.question, 'Retire IrisAudace?', 'updated');
    -- not text: nothing kept, the game's menu
    data.packet_in({ id = 0x05D, data = string.rep('\0', 0x24) .. 'Ab\1cd' .. string.rep('\0', 59) });
    q, un = decode(RETIRE, {});
    eq(un, true, 'junk is no name');
    -- a new event without strings drops them
    data.packet_in({ id = 0x033, data = pk });
    data.packet_in({ id = 0x034, data = string.rep('\0', 0x30) });
    q, un = decode(RETIRE, {});
    eq(un, true, 'dropped on 0x034');
end)

test('choice: Unity objectives (40) stay the game\'s', function ()
    local q, un = decode('Which objective would you like to undertake?\11None for now.\7\1\5\64\130\128\128\128.\7\0',
        { params = { [0] = 1 } });
    eq(un, true, 'table 40');
end)

-- The box's drawing, with ImGui, the theme and the widgets stubbed (what is drawn is recorded).
test('choice box: a see-through panel under the middle, answers indented, a band across the cursor\'s row', function ()
    local drawn = { rects = {}, edges = {}, tris = 0, texts = {}, fades = {} };
    local dl = {
        AddRectFilled = function (_, a, b) drawn.rects[#drawn.rects + 1] = { a[1], a[2], b[1], b[2] }; end,
        AddRect = function (_, a, b) drawn.edges[#drawn.edges + 1] = { a[1], a[2], b[1], b[2] }; end,
        AddTriangleFilled = function (_, a) drawn.tris = drawn.tris + 1; drawn.lastTri = a; end,
        AddRectFilledMultiColor = function (_, a, b) drawn.fades[#drawn.fades + 1] = { a[1], a[2], b[1], b[2] }; end,
    };
    local io = { DisplaySize = { x = 1920, y = 1080 } };
    local mouse = { 0, 0 };
    package.loaded['imgui'] = setmetatable({
        GetIO = function () return io; end, Begin = function () return true; end,
        GetWindowDrawList = function () return dl; end, GetMousePos = function () return mouse[1], mouse[2]; end,
    }, { __index = function () return function () end; end });
    package.loaded['modules.ui.theme'] = { s = 1, C = { hover = { 1, 1, 1, 0.07 }, accent = { 1, 0.84, 0.54, 1 } },
        u32 = function () return 0; end };
    package.loaded['modules.ui.widgets'] = {
        measure = function (t) return #t * 8, 16; end,
        wrap = function (t) return { t }; end,
        text = function (_, x, y, t, col) drawn.texts[#drawn.texts + 1] = { x = x, y = y, t = t, col = col }; end,
    };
    package.loaded['lib.gamestate'] = {};
    package.loaded['lib.debug'] = { on = false, log = function () end };
    local choice = require('modules.ui.windows.choice');
    choice.cursorShown = function () return true; end
    choice.q = { question = 'Welcome to New Gridania.', cursor = 2,
        list = { { 'Aethernet.', 0 }, { 'Set Home Point.', 1 }, { 'Cancel.', 2 } } };
    choice.draw(1);
    local b = choice.box;
    local cx, top = (b[1] + b[3]) / 2, b[2];
    assert(cx < 960 and cx > 900, 'a little left of the middle: ' .. cx);
    assert(top > 540 and top < 600, 'just under the middle: ' .. top);
    eq(drawn.edges[1] and drawn.edges[1][1], b[1], 'a thin edge round it');
    eq(drawn.texts[1].t, 'Welcome to New Gridania.', 'the question first');
    eq(drawn.texts[1].col[1], 1, 'in white');
    eq(drawn.texts[2].t, 'Aethernet.', 'then the answers');
    assert(drawn.texts[2].x - drawn.texts[1].x >= 20, 'indented under the question');
    eq(drawn.texts[2].x, drawn.texts[4].x, 'all at one indent');
    eq(drawn.tris, 0, 'no star');
    -- the band: the panel, then one solid part and one fading part, on the cursor's row
    local r = choice.rows[2];
    eq(#drawn.rects, 2, 'the panel and the band\'s solid part');
    eq(#drawn.fades, 1, 'and its fade');
    local solid, fade = drawn.rects[2], drawn.fades[1];
    assert(solid[2] >= r[2] and solid[4] <= r[4], 'across the cursor\'s row');
    assert(solid[1] < drawn.texts[3].x, 'from before its text');
    eq(fade[1], solid[3], 'fading out where the solid part ends');
    assert(fade[3] < b[3], 'inside the box');
    -- the mouse over a row: the band goes there (a click picks it)
    local r3 = choice.rows[3];
    mouse = { (r3[1] + r3[3]) / 2, (r3[2] + r3[4]) / 2 };
    drawn.rects, drawn.fades = {}, {};
    choice.draw(1);
    assert(drawn.rects[2][2] >= r3[2] and drawn.rects[2][4] <= r3[4], 'band under the mouse');
    eq(#drawn.fades, 1, 'one band only');
    -- Up pressed with the mouse still: the band follows the game's cursor (row 1) until the mouse moves
    choice.cursorKey(-1);
    drawn.rects = {};
    choice.draw(1);
    assert(drawn.rects[2][2] >= choice.rows[1][2] and drawn.rects[2][4] <= choice.rows[1][4], 'band on the keys\' row');
    mouse = { mouse[1] + 3, mouse[2] };
    drawn.rects = {};
    choice.draw(1);
    assert(drawn.rects[2][2] >= r3[2], 'the mouse moved: under it again');
    mouse = { 0, 0 };
    -- a long list stays above the talk box and on the screen
    local x, y = choice.place(1920, 1080, 400, 700, 1);
    assert(y + 700 <= 1080 - 300 and y >= 40, 'kept up: ' .. y);
    x, y = choice.place(1920, 1080, 400, 1000, 1);
    eq(y, 40, 'too tall: from the top');
    choice.q = nil;
    choice.draw(1);
    eq(choice.box, nil, 'gone with the choice');
end)

-- the game's own text of the open choice (lib/choicetext): its routine's operands, the ready byte, the buffer
test('choicetext: the game\'s text, only when ready and laid out as worked out', function ()
    local ct = require('lib.choicetext');
    local F, READY, TEXT = 0x1000, 0x5000 + 0x7F0, 0x5000;
    local mem = { [F + ct.READY] = READY, [F + ct.TEXT] = TEXT };
    local flag, buf = 1, 'Teleport where?\11Never mind.\7Port Windurst.\7\0junk';
    ct.find = function (sig) eq(sig, ct.SIG, 'its signature'); return F; end
    ct.r32 = function (a) return mem[a]; end
    ct.r8 = function (a) eq(a, READY, 'the ready byte'); return flag; end
    ct.rstr = function (a, n) eq(a, TEXT, 'the buffer'); eq(n, 0x7F0, 'its size'); return buf; end
    ct.at = nil;
    eq(ct.read(), 'Teleport where?\11Never mind.\7Port Windurst.\7', 'cut at its NUL');
    flag = 0;
    eq(ct.read(), nil, 'not ready: none');
    flag, buf = 1, 'You obtain a potion.\7\0';
    eq(ct.read(), nil, 'no question: not a choice');
    mem[F + ct.READY] = READY + 4;
    ct.at = nil;
    eq(ct.read(), nil, 'another layout: never read');
    ct.find = function () return 0; end
    ct.at = nil;
    eq(ct.read(), nil, 'not found: none');
    ct.at = nil;
end)

local function dialogFile(msgs)
    local offs, body, at = {}, {}, #msgs * 4;
    for i, m in ipairs(msgs) do offs[i] = at; body[i] = m; at = at + #m; end
    local plain = {};
    for i = 1, #msgs do plain[#plain + 1] = u32(offs[i]); end
    for i = 1, #msgs do plain[#plain + 1] = body[i]; end
    plain = table.concat(plain);
    local x = plain:gsub('.', function (c) return string.char(bit.bxor(c:byte(), 0x80)); end);
    return u32(0x10000000 + #plain) .. x;
end

test('choice: the game\'s own text wins over the work slots (home point "Teleport where?")', function ()
    local choice = require('modules.ui.windows.choice');
    local saved = { choice.find, choice.context, choice.shown, choice.zoneName, data.readFile, data.workLocal };
    local zone = '\1\5\56\130\129\128\128';   -- zone (38), slot 1
    local zone2 = '\1\5\56\130\130\128\128';  -- slot 2
    data.readFile = function () return dialogFile({ 'x\0',
        'Teleport where?\7\11Never mind.\7' .. zone .. '.\7' .. zone2 .. '.\7Next page.\127\49\0\7' }); end
    choice.find = function () return { msg = 1, cursor = 2, mask = 0xFFFFFFF8, ops = { 0x8000, 0, 0 }, ev = 1 }, 7; end
    choice.context = function () return { zone = 230, player = 'Ghast', params = {} }; end
    choice.zoneName = function (id) return ({ [240] = 'Port Windurst', [241] = 'Windurst Woods', [2] = 'Carpenters\' Landing' })[id]; end
    -- the work as seen in game: slot 1 right by chance, slot 2 not the list's
    data.workLocal = function (_, n) return ({ [38] = 240, [39] = 2 })[n]; end
    choice.shown = function ()
        return 'Teleport where?\7\11Never mind.\7Port Windurst.\7Windurst Woods.\7Next page.\127\49\0\7';
    end
    local q = choice.load();
    eq(q and #q.list, 3, 'three shown');
    eq(q.list[2][1], 'Port Windurst.', 'row 2');
    eq(q.list[3][1], 'Windurst Woods.', 'row 3: the game\'s, not the slot\'s');
    eq(q.cursor, 3, 'cursor on option 2');
    eq(q.question, 'Teleport where?', 'question');
    -- a text that isn't this message's (other options): the message's own reading
    choice.shown = function () return 'Which?\11Yes.\7No.\7\0'; end
    q = choice.load();
    eq(q and q.list[3][1], 'Carpenters\' Landing.', 'from the message when the game\'s text differs');
    -- none ready: the same
    choice.shown = function () return nil; end
    q = choice.load();
    eq(q and #q.list, 3, 'none ready: the message');
    choice.find, choice.context, choice.shown, choice.zoneName, data.readFile, data.workLocal = unpack(saved);
end)

-- an operand in the game's event variables (the chocobo word menu's mask is 0x1701)
test('event operands: the game\'s variables 0x1000, 0x1100 and 0x1700', function ()
    local F = 0x9000;
    local m = { [F + 0x18] = 0x20000, [F + 0x4C] = 0x30000, [F + 0x80] = 0x40000,
        [0x20000 + 4 * 5] = 11, [0x30000 + 4 * 2] = 22, [0x40000 + 4 * 1] = 0x7800 };
    local saved = { data.mem, data.findVars };
    data.mem = function () return { read_uint32 = function (a) return m[a] or 0; end }; end
    data.findVars = function () return F; end
    data.vars = nil;
    eq(data.work(1, 0x1005), 11, '0x1000 + 5');
    eq(data.work(1, 0x1102), 22, '0x1100 + 2');
    eq(data.work(1, 0x1701), 0x7800, '0x1700 + 1');
    eq(data.work(1, 0x1720), nil, 'past its table');
    eq(data.work(1, 0x1800), nil, 'the zone\'s: not known');
    data.findVars = function () return 0; end
    data.vars = nil;
    eq(data.work(1, 0x1701), nil, 'not found: not read');
    data.mem, data.findVars = unpack(saved);
    data.vars = nil;
end)

test('choice text: full-width signs and letters as ASCII (the fonts have none)', function ()
    eq(data.ascii('Teleport where?\239\188\136Windurst Woods\239\188\137'), 'Teleport where?(Windurst Woods)', 'parentheses');
    eq(data.ascii('\239\188\161\239\188\144\239\189\154'), 'A0z', 'letters and digits');
    eq(data.ascii('a\227\128\128b'), 'a b', 'the full-width space');
    eq(data.ascii('\239\189\159'), '\239\189\159', 'others kept');
    eq(data.ascii('a\227\131\187b'), 'a\194\183b', '"・" as "·"');
    local saved = data.toUtf8;
    data.toUtf8 = function (t) return (t:gsub('\129\105', '\239\188\136'):gsub('\129\106', '\239\188\137')); end
    local q = data.decodeQuery('Teleport where?\129\105Windurst Woods\129\106\11Nowhere.\7\0', {});
    eq(q.question, 'Teleport where?(Windurst Woods)', 'in a choice\'s question');
    data.toUtf8 = saved;
end)

return results;
