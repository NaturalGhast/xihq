-- Tests for the pure-Lua chat modules. Run with: .venv\Scripts\python.exe tests\run.py
local parse    = require('modules.chat.parse');
local channels = require('modules.chat.channels');
local layout   = require('modules.chat.layout');
local Store    = require('modules.chat.store');

local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = pcall(fn);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

-- ---------------------------------------------------------------- parse
test('plain ascii', function ()
    local segs, plain = parse.parse('Hello there');
    eq(#segs, 1, 'segments'); eq(plain, 'Hello there');
end);

test('colour table 1 and reset', function ()
    local segs, plain = parse.parse('\30\06Name\30\01 says hi');
    eq(#segs, 2); eq(segs[1].t, 'Name'); eq(segs[1].c1, 6); eq(segs[2].c1, nil);
    eq(plain, 'Name says hi');
end);

test('colour table 2', function ()
    local segs = parse.parse('\31\13(Bob) \30\01hi');
    eq(segs[1].c2, 13); eq(segs[1].t, '(Bob) '); eq(segs[2].t, 'hi');
end);

test('auto-translate braces and elements', function ()
    local _, plain = parse.parse('\239\39Hello!\239\40 \239\31');
    eq(plain, '{Hello!} [Fire]');
end);

test('raw auto-translate phrase', function ()
    local _, plain = parse.parse('a \253\2\2\1\5\253 b');
    eq(plain, 'a {?} b');
end);

test('control codes dropped, breaks kept, trailing break trimmed', function ()
    local _, plain = parse.parse('Line one\7Line two\127\49\n');
    eq(plain, 'Line one\nLine two');
end);

test('a timing code\'s byte is no text (7F 34 0A is not a break)', function ()
    local _, plain = parse.parse('Docking.\127\52\10 Soon\127\54\65.\127\49');
    eq(plain, 'Docking. Soon.');
end);

test('crlf is one break', function ()
    local _, plain = parse.parse('a\r\nb');
    eq(plain, 'a\nb');
end);

test('shift-jis runs go through the converter', function ()
    local seen = {};
    local conv = function (s) seen[#seen + 1] = s; return (s:gsub('\130\160', 'あ')); end
    local _, plain = parse.parse('x\130\160y', conv);
    eq(plain, 'xあy'); eq(#seen, 1);
end);

test('shift-jis trail byte that looks like a code is not a code', function ()
    -- 0x81 0x7E is a valid Shift-JIS pair; the 0x7E must not be read on its own.
    local _, plain = parse.parse('\129\126Z');
    eq(plain, '\129\126Z');
end);

test('only codes gives no segments', function ()
    local segs, plain = parse.parse('\30\06\30\01');
    eq(#segs, 0); eq(plain, '');
end);

-- ---------------------------------------------------------------- channels
test('classify modes', function ()
    local ch, me = channels.classify(9);   eq(ch, 'say'); eq(me, false);
    ch, me = channels.classify(5);         eq(ch, 'party'); eq(me, true);
    eq((channels.classify(214)), 'linkshell2');
    eq((channels.classify(12)), 'tell');
    eq((channels.classify(36)), 'battle');
    eq((channels.classify(150)), 'npc');
    eq((channels.classify(123)), 'system');
end);

test('sender patterns', function ()
    eq(channels.sender('say', 'Bob : hello'), 'Bob');
    eq(channels.sender('party', '(Alice) hi all'), 'Alice');
    eq(channels.sender('linkshell1', '<Kara> yo'), 'Kara');
    eq(channels.sender('linkshell2', '[2]<Kara> yo'), 'Kara');
    eq(channels.sender('tell', 'Zed>> psst'), 'Zed');
    eq(channels.sender('tell', '>>Zed : back'), 'Zed');
    eq(channels.sender('yell', 'Rho[Jeuno]: wts'), 'Rho');
    eq(channels.sender('battle', 'Bob hits the Bee.'), nil);
end);

test('segment colours', function ()
    local c = channels.color({ t = 'x' }, 'party');
    eq(c, channels.info.party.color);
    eq(channels.color({ t = 'x', c2 = 13 }, 'say'), channels.info.party.color);
    eq(channels.color({ t = 'x', c1 = 2 }, 'say'), channels.palette1[2]);
    eq(channels.color({ t = 'x', c1 = 250 }, 'say'), channels.info.say.color);
    local over = { say = { 1, 0, 0 } };
    eq(channels.color({ t = 'x' }, 'say', over), over.say);
end);

-- ---------------------------------------------------------------- layout
local function measure(s)
    local n = 0;
    for _ in s:gmatch('[%z\1-\127\194-\244][\128-\191]*') do n = n + 1; end
    return n;
end
local function rowText(row)
    local t = {};
    for _, r in ipairs(row) do t[#t + 1] = r.t; end
    return table.concat(t);
end

test('wraps on spaces', function ()
    local rows = layout.wrap({ { t = 'hello world foo' } }, 11, measure);
    eq(#rows, 2); eq(rowText(rows[1]), 'hello world'); eq(rowText(rows[2]), 'foo');
end);

test('drops spaces at the start of a wrapped row', function ()
    local rows = layout.wrap({ { t = 'aaaa  bbbb' } }, 5, measure);
    eq(#rows, 2); eq(rowText(rows[2]), 'bbbb');
end);

test('breaks a word wider than the row', function ()
    local rows = layout.wrap({ { t = 'abcdefghij' } }, 4, measure);
    eq(#rows, 3); eq(rowText(rows[1]), 'abcd'); eq(rowText(rows[3]), 'ij');
end);

test('line breaks force a row', function ()
    local rows = layout.wrap({ { t = 'a\nb' } }, 50, measure);
    eq(#rows, 2); eq(rowText(rows[2]), 'b');
end);

test('japanese wraps between characters', function ()
    local rows = layout.wrap({ { t = 'あいうえお' } }, 3, measure);
    eq(#rows, 2); eq(rowText(rows[1]), 'あいう');
end);

test('runs keep their source and x offsets', function ()
    local a, b = { t = 'ab ' }, { t = 'cd' };
    local rows = layout.wrap({ a, b }, 50, measure);
    eq(#rows[1], 2); eq(rows[1][1].src, a); eq(rows[1][2].src, b); eq(rows[1][2].x, 3);
end);

test('indent for wrapped rows', function ()
    local rows = layout.wrap({ { t = 'aaa bbb' } }, 5, measure, 2);
    eq(#rows, 2); eq(rows[2][1].x, 2);
end);

-- ---------------------------------------------------------------- store
local function line(mode, text)
    local segs, plain = parse.parse(text);
    return { time = 0, mode = mode, segs = segs, plain = plain };
end

test('tabs filter and count unread', function ()
    local s = Store.new(100);
    local all = s:addTab({ name = 'All', channels = channels.order });
    local party = s:addTab({ name = 'Party', channels = { 'party' } });
    s:setActive(all);
    s:add(line(9, 'Bob : hi'));
    s:add(line(13, '(Amy) hey'));
    eq(#all.view, 2); eq(#party.view, 1); eq(all.unread, 0); eq(party.unread, 1);
    eq(party.view[1].sender, 'Amy');
    s:setActive(party);
    eq(party.unread, 0);
end);

test('incoming tells flag the tab', function ()
    local s = Store.new(100);
    local a = s:addTab({ name = 'A', channels = { 'say' } });
    local t = s:addTab({ name = 'T', channels = { 'tell' } });
    s:setActive(a);
    s:add(line(4, '>>Zed : out'));
    eq(t.unreadTell, nil);
    s:add(line(12, 'Zed>> in'));
    eq(t.unreadTell, true);
end);

test('trims to the cap', function ()
    local s = Store.new(10);
    local all = s:addTab({ name = 'All', channels = { 'say' } });
    -- Trimming waits until 200 past the cap, then keeps the newest 10.
    for k = 1, 211 do s:add(line(9, 'A : ' .. k)); end
    eq(#s.lines, 10); eq(#all.view, 10); eq(s.lines[10].plain, 'A : 211');
end);

test('rebuild after filter change and snapshot', function ()
    local s = Store.new(100);
    local tab = s:addTab({ name = 'X', channels = { 'say' } });
    s:add(line(9, 'A : 1')); s:add(line(13, '(B) 2'));
    eq(#tab.view, 1);
    tab.filter.party = true; s:rebuild(tab);
    eq(#tab.view, 2);
    local snap = s:snapshot(1);
    eq(#snap, 1); eq(snap[1].plain, '(B) 2'); eq(snap[1].segs[1].t, '(B) 2');
    eq(s:tabDefs()[1].channels[2], 'party');
end);

-- ---------------------------------------------------------------- where pieces sit in the text
local clip = require('modules.chat.clip');

test('pieces and rows know where they start in the text', function ()
    local ts, body = { t = '[12:57]' }, { t = 'Of the 81 parties match' };
    local rows = layout.wrap({ ts, body }, 16, measure, 2);
    eq(rows[1].o, 0, 'first row'); eq(rows[1][1].o, 0); eq(rows[1][2].o, 7, 'the body after the time');
    -- every piece's text is where it says in the whole
    local whole = ts.t .. body.t;
    for _, row in ipairs(rows) do
        for _, p in ipairs(row) do eq(whole:sub(p.o + 1, p.o + #p.t), p.t, 'piece at ' .. p.o); end
    end
    -- a wrapped row starts after the space it dropped
    eq(whole:sub(rows[2].o + 1, rows[2].o + 1) ~= ' ', true, 'no space at a row start');
end);

test('line breaks count in the offsets', function ()
    local rows = layout.wrap({ { t = 'ab\ncd' } }, 50, measure);
    eq(rows[2].o, 3); eq(rows[2][1].o, 3); eq(rows[2][1].t, 'cd');
end);

test('a caret from a mouse x', function ()
    local rows = layout.wrap({ { t = '[1]' }, { t = 'hello world' } }, 50, measure);
    local row = rows[1];
    eq(clip.caretAt(row, -5, measure), 0, 'left of the line');
    eq(clip.caretAt(row, 0.4, measure), 0, 'first half of the first character');
    eq(clip.caretAt(row, 0.6, measure), 1, 'second half');
    eq(clip.caretAt(row, 3.2, measure), 3, 'start of the body');
    eq(clip.caretAt(row, 999, measure), 14, 'past the end');
    eq(clip.caretAt({ o = 9 }, 5, measure), 9, 'an empty row');
end);

test('a caret over Japanese text lands between characters', function ()
    local rows = layout.wrap({ { t = 'aあいb' } }, 50, measure);
    eq(clip.caretAt(rows[1], 1.6, measure), 4, 'after あ (three bytes)');
end);

test('double-click words', function ()
    local t = '[12:57]You obtain a green megalocrab shell.';
    local a, b = clip.word(t, 23);   -- in "green"
    eq(t:sub(a + 1, b), 'green');
    a, b = clip.word(t, #t - 1);     -- on the full stop
    eq(t:sub(a + 1, b), '.');
    a, b = clip.word(t, 7);          -- "You", right after the bracket
    eq(t:sub(a + 1, b), 'You');
    a, b = clip.word("it's Bob-san", 1);
    eq(("it's Bob-san"):sub(a + 1, b), "it's");
    local j = 'こんにちは world';
    a, b = clip.word(j, 3);
    eq(j:sub(a + 1, b), 'こんにちは', 'a Japanese run');
    eq(select(2, clip.word('', 0)), 0, 'nothing');
end);

local function sline(id, plain, tsLen) return { id = id, plain = plain, tsLen = tsLen or 0, time = 0 }; end

test('selection order, ranges and text across lines', function ()
    local l1, l2, l3 = sline(1, 'first line', 7), sline(2, 'second', 7), sline(3, 'third one', 7);
    local view = { l1, l2, l3 };
    -- dragged backwards: from l3 into l1
    local sel = { a = { line = l3, c = 7 + 5 }, b = { line = l1, c = 7 + 6 } };
    local first, last = clip.span(sel);
    eq(first.line, l1); eq(last.line, l3);
    local a, b = clip.lineRange(sel, l2);
    eq(a, 0); eq(b, 13, 'a middle line whole');
    eq(clip.selectionText(view, sel), 'line\nsecond\nthird');
    -- with timestamps: only lines selected from their start get one
    local opts = { timestamps = true, tsOf = function () return '[00:00] '; end };
    eq(clip.selectionText(view, sel, opts), 'line\n[00:00] second\n[00:00] third');
    -- nothing selected
    eq(clip.span({ a = { line = l1, c = 3 }, b = { line = l1, c = 3 } }), nil);
    eq(clip.selectionText(view, { a = { line = l1, c = 3 }, b = { line = l1, c = 3 } }), '');
    -- a line trimmed from the view: nothing to copy rather than the wrong text
    eq(clip.selectionText({ l2, l3 }, sel), '');
end);

test('selecting inside the timestamp copies the line from its start', function ()
    local l = sline(1, 'hello', 7);
    eq(clip.lineText(l, 2, 12), 'hello', 'the time left out');
    eq(clip.lineText(l, 2, 12, { timestamps = true, tsOf = function () return '[12:57] '; end }), '[12:57] hello');
    eq(clip.lineText(l, 3, 5), '', 'only part of the time');
    eq(clip.linesText({ l, sline(2, 'there') }), 'hello\nthere');
    -- timestamps not shown, but copied: each line gets its time
    local opts = { timestamps = true, tsOf = function () return 'T '; end };
    eq(clip.linesText({ sline(1, 'a'), sline(2, 'b') }, opts), 'T a\nT b');
end);

test('index of a line in a view by id', function ()
    local view = { sline(3, 'a'), sline(7, 'b'), sline(9, 'c') };
    eq(clip.indexOf(view, view[2]), 2); eq(clip.indexOf(view, sline(8, 'x')), nil);
end);

-- ---------------------------------------------------------------- pasting
test('fold tables cover their ranges', function ()
    eq(#clip.LATIN1, 64); eq(#clip.LATINA, 128);
end);

test('pasted text: one line, plain punctuation, no emoji or codes', function ()
    local s = clip.sanitize;
    eq(s('a\r\nb\nc\td'), 'a b c d', 'line breaks and tabs');
    eq(s('\226\128\156Hi\226\128\157 \226\128\152x\226\128\153 \226\128\148 \226\128\166'), '"Hi" \'x\' - ...', 'quotes, dash, ellipsis');
    eq(s('na\195\175ve caf\195\169 \197\146uvre \195\159'), 'naive cafe OEuvre ss', 'accents');
    eq(s('ok\240\159\152\128!'), 'ok!', 'emoji');
    eq(s('a\226\128\139b\239\187\191c'), 'abc', 'zero-width marks');
    eq(s('x\30\1y\127z\31'), 'xyz', 'the game\'s colour codes and DEL');
    eq(s('\238\128\128icon'), 'icon', 'private-use icons');
    eq(s('a\194\160b'), 'a b', 'no-break space');
    eq(s('\194\169 \226\132\162'), '(c) TM');
    eq(s('\255bad'), 'bad', 'broken utf-8');
    local _, changed = s('plain text');
    eq(changed, 0, 'plain text untouched');
end);

test('characters the game cannot send are dropped; ones it can stay', function ()
    local sjis = { ['あ'] = true, ['×'] = true };
    local function can(ch) return sjis[ch] == true; end
    eq(clip.sanitize('あ×한', can), 'あ×', 'Hangul dropped');
    eq(clip.sanitize('あ×한'), 'あ×한', 'no check: kept');
end);

-- ---------------------------------------------------------------- tab widths
test('tabs as wide as their names when they fit', function ()
    local w = layout.tabWidths({ 40, 70, 30 }, 200, 20);
    eq(w[1], 40); eq(w[2], 70); eq(w[3], 30);
end);

test('short of room, the widest tabs give way first', function ()
    local w = layout.tabWidths({ 40, 100, 30, 90 }, 200, 20);
    eq(w[1], 40, 'narrow ones kept'); eq(w[3], 30);
    eq(w[2], 65); eq(w[4], 65, 'the wide ones cut to one width');
    eq(w[1] + w[2] + w[3] + w[4], 200, 'fills the room');
    w = layout.tabWidths({ 50, 50, 50, 50, 50, 50, 50, 50 }, 100, 30);
    eq(w[1], 30, 'never below the least'); eq(w[8], 30);
    w = layout.tabWidths({ 10, 80 }, 40, 30);
    eq(w[1], 10, 'a tab already under the least stays as it is'); eq(w[2], 30);
end);

test('names cut with dots only when they do not fit', function ()
    local t, cut = layout.ellipsize('General', 7, measure);
    eq(t, 'General'); eq(cut, false);
    t, cut = layout.ellipsize('General', 6, measure);
    eq(t, 'Gen...'); eq(cut, true);
    eq((layout.ellipsize('Free Company', 8, measure)), 'Free...', 'no space before the dots');
    eq((layout.ellipsize('あいうえお', 4, measure, '…')), 'あいう…', 'whole characters, other dots');
    eq((layout.ellipsize('Party', 2, measure)), '...', 'no room at all: only dots');
end);

-- ---------------------------------------------------------------- the scrollbar
test('scrollbar thumb follows the scroll', function ()
    local top, h = layout.thumb(100, 1000, 0, 200, 10);
    eq(top, 0); eq(h, 20);
    top, h = layout.thumb(100, 1000, 900, 200, 10);
    eq(top, 180, 'at the bottom'); eq(h, 20);
    top, h = layout.thumb(100, 1000, 450, 200, 10);
    eq(top, 90, 'halfway');
    top, h = layout.thumb(100, 100000, 0, 200, 16);
    eq(h, 16, 'never shorter than the least');
    top, h = layout.thumb(100, 50, 0, 200, 10);
    eq(top, 0); eq(h, 200, 'everything fits: the whole track');
end);

test('dragging the thumb gives the scroll back', function ()
    for _, y in ipairs({ 0, 123, 450, 900 }) do
        local top = layout.thumb(100, 1000, y, 200, 10);
        eq(math.floor(layout.scrollFor(top, 100, 1000, 200, 10) + 0.5), y, 'round trip ' .. y);
    end
    eq(layout.scrollFor(-50, 100, 1000, 200, 10), 0, 'above the track');
    eq(layout.scrollFor(999, 100, 1000, 200, 10), 900, 'below it');
    eq(layout.scrollFor(10, 100, 50, 200, 10), 0, 'nothing to scroll');
end);

-- ---------------------------------------------------------------- tabs in windows of their own
test('a tab\'s own window is saved with it; lines to it are never unread', function ()
    local st = Store.new(100);
    local a = st:addTab({ name = 'A', channels = { 'say' } });
    local b = st:addTab({ name = 'B', channels = { 'say' }, win = { x = 10.4, y = '20', w = 300, h = 200 } });
    eq(a.win, nil); eq(b.win.x, 10); eq(b.win.y, 20);
    st:setActive(a);
    st:add({ channel = 'say', plain = 'hi', segs = {} });
    eq(b.unread, 0, 'in view in its window');
    local defs = st:tabDefs();
    eq(defs[1].win, nil); eq(defs[2].win.w, 300);
    eq(Store.winBox({ x = 1, y = 2, w = 0, h = 5 }), nil, 'no size: none');
    eq(Store.winBox({ x = 'a', y = 2, w = 3, h = 5 }), nil, 'not a number: none');
    eq(Store.winBox(nil), nil);
end);

test('where items may be named in a line', function ()
    local clip = require('modules.chat.clip');
    local function names(t)
        local out = {};
        for _, sp in ipairs(clip.itemSpans(t)) do out[#out + 1] = sp.name .. '@' .. sp.a .. '-' .. sp.b; end
        return table.concat(out, '|');
    end
    eq(names('{Potion} anyone?'), 'Potion@0-8', 'a link, braces and all');
    eq(names('You obtain a Potion.'), 'Potion@13-19');
    eq(names('Pal finds 3 Arrows!'), 'Arrows@12-18');
    eq(names('Pal obtains the Mythril Sword.'), 'Mythril Sword@16-29');
    eq(names('He refinds it.'), '', 'only a whole word');
    eq(names('hello there'), '');
end);

-- ---------------------------------------------------------------- "Name : " as "Name: "
test('a speaker\'s "Name : " shows as "Name: "; the rest of the line as it was', function ()
    local function tidy(ch, text)
        local segs, plain = parse.parse(text);
        local s2, p2 = channels.tidySpeaker(ch, segs, plain);
        local joined = {};
        for _, seg in ipairs(s2) do joined[#joined + 1] = seg.t; end
        eq(table.concat(joined), p2, 'segs and plain agree');
        return p2;
    end
    eq(tidy('npc', "Selele : Hmmm, that's quite a lot to cover..."), "Selele: Hmmm, that's quite a lot to cover...");
    eq(tidy('npc', 'Rainemard : Time : 12 : 00.'), 'Rainemard: Time : 12 : 00.', 'only the first, at the start');
    eq(tidy('npc', 'Home Point #1 : Welcome.'), 'Home Point #1: Welcome.', 'a name with spaces');
    eq(tidy('say', 'Pal : hi'), 'Pal: hi');
    eq(tidy('tell', '>>Pal : on my way'), '>>Pal: on my way', 'a tell sent');
    eq(tidy('tell', 'Pal>> hey'), 'Pal>> hey', 'a tell received: as it was');
    eq(tidy('party', '(Pal) a : b'), '(Pal) a : b', 'party: as it was');
    eq(tidy('linkshell1', '<Pal> a : b'), '<Pal> a : b', 'linkshell: as it was');
    eq(tidy('npc', 'You obtain a Potion.'), 'You obtain a Potion.', 'no speaker');
    eq(tidy('npc', ' : odd'), ' : odd', 'no name');
    eq(tidy('npc', 'Pal: already'), 'Pal: already', 'already right');
    -- the space in a later run of its own colour
    local segs = { { t = 'Selele' }, { t = ' : Hi' } };
    local s2, p2 = channels.tidySpeaker('npc', segs, 'Selele : Hi');
    eq(s2[1].t, 'Selele'); eq(s2[2].t, ': Hi'); eq(p2, 'Selele: Hi');
end);

test('senders read from "Name : " and "Name: " alike', function ()
    eq(channels.sender('say', 'Pal : hi'), 'Pal');
    eq(channels.sender('say', 'Pal: hi'), 'Pal');
    eq(channels.sender('tell', '>>Pal: hi'), 'Pal');
    eq(channels.sender('assist', '[NA]Pal: hi'), 'Pal');
end);

return results;
