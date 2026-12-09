-- Tests for what typed text sends.
local compose = require('modules.chat.compose');

local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = pcall(fn);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

test('plain text goes to the channel', function ()
    local st = { channel = 'party' };
    eq(compose.compose('  hi all ', st), '/party hi all');
    st.channel = 'linkshell2';
    eq(compose.compose('yo', st), '/linkshell2 yo');
end);

test('empty sends nothing', function ()
    eq(compose.compose('   ', { channel = 'say' }), nil);
end);

test('channel switch without text', function ()
    local st = { channel = 'say' };
    eq(compose.compose('/p', st), nil); eq(st.channel, 'party');
    eq(compose.compose('/L2', st), nil); eq(st.channel, 'linkshell2');
end);

test('one-off message keeps the channel', function ()
    local st = { channel = 'say' };
    eq(compose.compose('/p on my way', st), '/party on my way'); eq(st.channel, 'say');
end);

test('tells', function ()
    local st = { channel = 'say' };
    local cmd, err = compose.compose('hello', { channel = 'tell' });
    eq(cmd, nil); eq(err ~= nil, true);
    eq(compose.compose('/t Bob', st), nil); eq(st.channel, 'tell'); eq(st.target, 'Bob');
    eq(compose.compose('sup', st), '/tell Bob sup');
    eq(compose.compose('/tell Amy hey there', st), '/tell Amy hey there'); eq(st.target, 'Bob');
end);

test('reply', function ()
    local st = { channel = 'say' };
    local cmd, err = compose.compose('/r hi', st);
    eq(cmd, nil); eq(err ~= nil, true);
    st.lastTell = 'Zed';
    eq(compose.compose('/r hi', st), '/tell Zed hi');
    eq(compose.compose('/r', st), nil); eq(st.channel, 'tell'); eq(st.target, 'Zed');
end);

test('linkshells: /l1 /linkshell1 go to Linkshell 1, /l2 /linkshell2 to 2, as /l and /linkshell', function ()
    for _, c in ipairs({ { '/l', 'linkshell1', '/linkshell' }, { '/linkshell', 'linkshell1', '/linkshell' },
            { '/l1', 'linkshell1', '/linkshell' }, { '/Linkshell1', 'linkshell1', '/linkshell' },
            { '/l2', 'linkshell2', '/linkshell2' }, { '/linkshell2', 'linkshell2', '/linkshell2' } }) do
        local st = { channel = 'say' };
        eq(compose.compose(c[1] .. ' hi', st), c[3] .. ' hi'); eq(st.channel, 'say');
        eq(compose.compose(c[1], st), nil); eq(st.channel, c[2]);
        eq(compose.compose('hi', st), c[3] .. ' hi');
    end
end);

test('other commands pass through', function ()
    eq(compose.compose('/ma "Cure" <me>', { channel = 'party' }), '/ma "Cure" <me>');
end);

test('name completion', function ()
    local m = compose.complete('/t ka', { 'Kara', 'Bob', 'Kai', 'Kara' });
    eq(#m, 2); eq(m[1], '/t Kara'); eq(m[2], '/t Kai');
    eq(#compose.complete('hi ', { 'Kara' }), 0);
end);

return results;
