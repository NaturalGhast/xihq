-- Tests for auto-translate phrases (modules/chat/autotrans.lua). Run with: .venv\Scripts\python.exe tests\run.py
local at = require('modules.chat.autotrans');

local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = pcall(fn);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

-- A file laid out as the game's: a category block, its phrases, and a Japanese block after.
local function u32(n) return string.char(n % 256, math.floor(n / 256) % 256, math.floor(n / 65536) % 256, 0); end
local function pad(s, n) return s .. string.rep('\0', n - #s); end
local function block(b1, b2, g, name, phrases)
    local body = {};
    for i, p in ipairs(phrases) do
        body[#body + 1] = string.char(b1, b2, g, i, #p + 1) .. p .. '\0';
    end
    body = table.concat(body);
    return string.char(b1, b2, g, 0) .. pad('\129\121' .. name .. '\129\122', 32) .. pad(name, 32)
        .. u32(#phrases) .. u32(#body) .. body;
end
local FILE = block(2, 2, 1, 'Greetings', { 'Nice to meet you.', 'Hello!', 'Good night!' })
    .. block(2, 2, 0x10, 'Jobs', { 'Warrior', 'White Mage', 'Black Mage', 'Red Mage' })
    .. block(2, 2, 0x1B, 'Spells', { 'Cure', 'Cure II', 'Fire' })
    .. block(4, 1, 1, '\130\160', { '\130\160' });
local db = at.parse(FILE);

local function texts(list)
    local out = {};
    for _, e in ipairs(list) do out[#out + 1] = e.text; end
    return table.concat(out, '|');
end

test('reads the categories and phrases, not the Japanese ones', function ()
    eq(#db.cats, 3); eq(db.cats[1].name, 'Greetings'); eq(db.cats[3].name, 'Spells');
    eq(#db.list, 10);
    local e = db.byText['nice to meet you.'];
    eq(e.text, 'Nice to meet you.'); eq(e.code, '\253\2\2\1\1\253', 'code');
    eq(db.byText['red mage'].code, '\253\2\2\16\4\253');
    eq(db.byText['cure ii'].cat.name, 'Spells');
end);

test('a cut-off file stops cleanly', function ()
    local cut = at.parse(FILE:sub(1, 120));
    eq(#cut.list, 0);
    eq(#at.parse(nil).list, 0);
end);

test('matches: starting with it, then a word starting with it, shorter first', function ()
    eq(texts(at.find(db, 'cu')), 'Cure|Cure II');
    eq(texts(at.find(db, 'mage')), 'Red Mage|White Mage|Black Mage', 'words inside');
    eq(texts(at.find(db, 'MAGE')), 'Red Mage|White Mage|Black Mage', 'any case');
    eq(texts(at.find(db, 'ag')), '', 'two letters inside a word: nothing');
    eq(texts(at.find(db, 'age')), 'Red Mage|White Mage|Black Mage', 'three: inside words too');
    eq(#at.find(db, 'c', nil, 1), 1, 'at most max');
    eq(texts(at.find(db, '')), '', 'nothing typed, no category: none');
    eq(texts(at.find(db, '', db.cats[1])), 'Nice to meet you.|Hello!|Good night!', 'a whole category');
    eq(texts(at.find(db, 'g', db.cats[1])), 'Good night!', 'within a category');
end);

test('what is looked up at the cursor', function ()
    local from, q, mode = at.query('hi {nice to', 11);
    eq(from, 4); eq(q, 'nice to'); eq(mode, 'brace');
    from, q = at.query('hi {nice to', 6);
    eq(from, 4); eq(q, 'ni', 'only up to the cursor');
    eq(at.query('{Hello!} there', 14), nil, 'a closed phrase is done');
    eq(at.query('hello there', 11), nil, 'no brace, no word asked');
    from, q, mode = at.query('hello the', 9, true);
    eq(from, 7); eq(q, 'the'); eq(mode, 'word');
    eq(at.query('hello ', 6, true), nil, 'after a space: no word');
end);

test('putting a phrase in', function ()
    local e = db.byText['hello!'];
    local t, c = at.insert('/p {hel', 4, 7, e);
    eq(t, '/p {Hello!} '); eq(c, #t);
    t, c = at.insert('{hel there', 1, 4, e);
    eq(t, '{Hello!} there', 'a space already after'); eq(c, 9);
    t, c = at.insert('hi wa', 4, 5, db.byText['warrior']);
    eq(t, 'hi {Warrior} '); eq(c, #t);
    t = at.insert('{he} x', 1, 3, e);
    eq(t, '{Hello!} x', 'the old phrase up to its } goes');
end);

test('sent as the game\'s codes', function ()
    local up = function (s) return (s:gsub('a', 'A')); end   -- stands in for UTF-8 -> Shift-JIS
    local s, n = at.toGame('/p {Hello!} a {Red Mage}', db, up);
    eq(s, '/p \253\2\2\1\2\253 A \253\2\2\16\4\253'); eq(n, 2);
    s, n = at.toGame('/p {hello!}', db, up);
    eq(s, '/p \253\2\2\1\2\253', 'any case'); eq(n, 1);
    s, n = at.toGame('/p {not one} a', db, up);
    eq(s, '/p {not one} A', 'braces that are no phrase stay'); eq(n, 0);
    s = at.toGame('/p a', nil, up);
    eq(s, '/p A', 'no phrases loaded');
    local picked = { ['Hello!'] = { code = 'X' } };
    eq((at.toGame('{Hello!}', db, up, picked)), 'X', 'the one picked wins');
end);

test('names from the game\'s other tables come from the game', function ()
    local file = block(2, 2, 0x1B, 'Spells', { '@C2B', '@C13', '@C99' });
    local names = { ['\253\2\2\27\1\253'] = 'Blizzard', ['\253\2\2\27\2\253'] = 'Cure ' };
    local d = at.parse(file, nil, nil, function (code) return names[code] or code; end);
    eq(texts(d.list), 'Blizzard|Cure', 'one the game can\'t name is left out');
    eq(d.byText['cure'].code, '\253\2\2\27\2\253');
    eq(#at.parse(file).list, 0, 'none without the game');
end);

test('the cleaned text is looked up too', function ()
    local d = at.parse(block(2, 2, 1, 'Odd', { 'Caf\233' }), function (s) return (s:gsub('\233', '\195\169')); end,
        function (s) return (s:gsub('\195\169', 'e')); end);
    eq(d.list[1].text, 'Caf\195\169', 'to UTF-8');
    eq(d.byText['cafe'].text, 'Caf\195\169', 'as the line has it');
end);

return results;
