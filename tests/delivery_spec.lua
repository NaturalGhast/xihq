-- Tests for XIHQ's Delivery Box (modules/ui/delivery): the 0x04D requests it makes, one at a time, and what the
-- server's 0x04B answers do to its cells. The server is a stand-in.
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
local d = require('modules.ui.delivery');

local G;
local function reset()
    G = { now = 5, sent = {} };
    d.now = function () return G.now; end
    d.send = function (id, t) G.sent[#G.sent + 1] = t; return true; end
    d.reset();
end
local function last() return G.sent[#G.sent]; end
local function cmdOf(t) return t[5]; end

-- an answer as the server sends it: short (0x14) or long (0x58) with an item
local function answer(cmd, box, cell, result, o)
    o = o or {};
    local n = o.id and 0x58 or 0x14;
    local b = {};
    for k = 1, n do b[k] = 0; end
    b[1] = 0x4B; b[2] = (n / 4) * 2;
    b[5], b[6], b[7], b[8] = cmd, box, cell or 0xFF, 0xFF;
    b[13], b[14], b[15], b[16] = result, o.p1 or 0xFF, o.p2 or 0xFF, o.p3 or 0xFF;
    if o.id then
        b[17] = o.stat or 7;
        local name = o.name or '';
        for k = 1, #name do b[0x15 + k - 1] = name:byte(k); end
        b[0x31], b[0x32] = o.id % 256, math.floor(o.id / 256);
        b[0x39], b[0x3A] = o.count % 256, math.floor(o.count / 256);
    end
    local c = {};
    for k = 1, n do c[k] = string.char(b[k]); end
    local e = { id = 0x04B, data = table.concat(c) };
    d.packet_in(e);
    return e;
end

test('the request: 0x20 bytes, unused fields -1, the name at +0x10', function ()
    reset();
    local t = d.bytes({ cmd = 0x02, box = 2, cell = 3, slot = 7, stacks = 12, name = 'Pal' });
    eq(#t, 0x20, 'size'); eq(t[1], 0x4D, 'id'); eq(t[2], 0x10, 'size byte');
    eq(t[5], 2, 'cmd'); eq(t[6], 2, 'box'); eq(t[7], 3, 'cell'); eq(t[8], 7, 'slot'); eq(t[9], 12, 'stacks');
    eq(t[13], 0, 'result 0'); eq(string.char(t[17], t[18], t[19]), 'Pal', 'name');
    local u = d.bytes({ cmd = 0x0E });
    eq(u[6], 0xFF, 'box -1'); eq(u[7], 0xFF, 'cell -1'); eq(u[8], 0xFF, 'slot -1'); eq(u[12], 0xFF, 'stacks -1');
end);

test('Receive: open, the eight cells, how many wait, the next one pulled into an empty cell', function ()
    reset();
    d.open(1);
    eq(#G.sent, 1, 'one at a time'); eq(cmdOf(last()), 0x0E, 'open incoming');
    answer(0x0E, 1, nil, 1);
    eq(d.box, 1, 'open'); eq(cmdOf(last()), 0x01, 'cells asked'); eq(#G.sent, 2, 'Check waits its turn');
    answer(0x01, 1, 0, 1, { id = 4096, count = 1, name = 'Forever', stat = 7 });
    for c = 1, 7 do answer(0x01, 1, c, 1); end
    eq(d.cells[0].id, 4096, 'cell 0'); eq(d.cells[0].name, 'Forever', 'sender'); eq(d.cells[1], nil, 'cell 1 empty');
    eq(cmdOf(last()), 0x05, 'then Check');
    answer(0x05, 1, nil, 2);
    answer(0x05, 1, nil, 1, { p2 = 2 });
    eq(d.waiting, 2, 'two wait');
    local r = last();
    eq(cmdOf(r), 0x06, 'Recv'); eq(r[7], 1, 'into cell 1'); eq(r[8], 1, 'slot 1');
    answer(0x06, 1, 1, 2);
    answer(0x06, 1, 1, 1, { id = 17, count = 99, name = 'Pal' });
    eq(d.cells[1].count, 99, 'pulled');
    eq(cmdOf(last()), 0x05, 'Check again');
end);

test('the answers are kept from the client only while XIHQ\'s box is open', function ()
    reset();
    local e = answer(0x05, 1, nil, 1, { p2 = 1 });
    eq(e.blocked, nil, 'the game\'s');
    d.open(1);
    e = answer(0x0E, 1, nil, 1);
    eq(e.blocked, true, 'XIHQ\'s');
end);

test('Take, Drop and Return clear the cell; an error is said', function ()
    reset();
    d.open(1); answer(0x0E, 1, nil, 1);
    answer(0x01, 1, 0, 1, { id = 4096, count = 1, name = 'Forever' });
    answer(0x01, 1, 1, 1, { id = 17, count = 3, name = 'AH Seller' });
    for c = 2, 7 do answer(0x01, 1, c, 1); end
    answer(0x05, 1, nil, 1, { p2 = 0 });
    d.take(0);
    eq(cmdOf(last()), 0x0A, 'Get'); eq(last()[7], 0, 'cell 0');
    answer(0x0A, 1, 0, 1, { id = 4096, count = 1 });
    eq(d.cells[0], nil, 'taken');
    answer(0x05, 1, nil, 1, { p2 = 0 });
    eq(d.returnable(d.cells[1]), false, 'not to the auction house');
    d.take(1);
    answer(0x0A, 1, 1, 0xB9, { id = 17, count = 3 });
    eq(d.cells[1].id, 17, 'still there'); eq(d.note.text, 'Inventory is full.', 'said');
end);

test('Send: the recipient checked first; items put in, then sent', function ()
    reset();
    d.open(2);
    eq(cmdOf(last()), 0x0D, 'open outgoing');
    answer(0x0D, 2, nil, 1);
    for c = 0, 7 do answer(0x01, 2, c, 1); end
    local ok, why = d.put(5, 1);
    eq(ok, false, 'no recipient'); eq(why, 'Enter a recipient first.', 'why');
    d.query(' Pal ');
    eq(cmdOf(last()), 0x0C, 'Query'); eq(string.char(last()[17], last()[18], last()[19]), 'Pal', 'trimmed');
    answer(0x0C, 0xFF, nil, 2);
    answer(0x0C, 0xFF, nil, 1, { p1 = 1 });
    eq(d.recipient, 'Pal', 'checked');
    eq(d.put(5, 12), true, 'put');
    local r = last();
    eq(cmdOf(r), 0x02, 'Set'); eq(r[7], 0, 'cell 0'); eq(r[8], 5, 'inventory slot'); eq(r[9], 12, 'how many');
    answer(0x02, 2, 0, 1, { id = 17, count = 12, name = 'Pal', stat = 1 });
    eq(d.cells[0].id, 17, 'in'); eq(d.cells[0].sent, false, 'not sent');
    eq(d.sendAll(), 1, 'one to send');
    eq(cmdOf(last()), 0x03, 'Send');
    answer(0x03, 2, 0, 2, { id = 17, count = 12, stat = 3 });
    answer(0x03, 2, 0, 1, { id = 17, count = 12, stat = 3 });
    eq(d.cells[0].sent, true, 'sent');
    -- a name the server doesn't know
    d.query('Nobody');
    answer(0x0C, 0xFF, nil, 0xFB);
    eq(d.recipient, nil, 'not checked'); eq(d.note.text, 'No one by that name.', 'said');
end);

test('a refused Set frees its cell; no answer at all is said and the next request goes', function ()
    reset();
    d.open(2); answer(0x0D, 2, nil, 1);
    for c = 0, 7 do answer(0x01, 2, c, 1); end
    d.query('Pal'); answer(0x0C, 0xFF, nil, 1);
    d.put(3, 1);
    answer(0x02, 2, 0, 0xEB);
    eq(d.cells[0], nil, 'freed');
    d.put(3, 1);
    d.put(4, 1);
    eq(#G.sent, 5, 'the second waits');   -- open, Work, Query, Set, Set
    G.now = G.now + 10;
    d.tick();
    eq(d.note.text, 'No answer from the server.', 'said'); eq(d.cells[0], nil, 'freed');
    eq(cmdOf(last()), 0x02, 'the next one sent');
end);

test('closing: one close request; another box asked for closes the first', function ()
    reset();
    d.open(1); answer(0x0E, 1, nil, 1);
    for c = 0, 7 do answer(0x01, 1, c, 1); end
    answer(0x05, 1, nil, 1, { p2 = 0 });
    d.open(2);
    eq(cmdOf(G.sent[#G.sent - 1]), 0x0F, 'close sent first');
    eq(cmdOf(last()), 0x0D, 'then open outgoing, no wait for the close');
end);

test('a close waits for no answer; a late one is still kept from the client', function ()
    reset();
    d.open(1); answer(0x0E, 1, nil, 1);
    for c = 0, 7 do answer(0x01, 1, c, 1); end
    answer(0x05, 1, nil, 1, { p2 = 0 });
    d.close();
    eq(cmdOf(last()), 0x0F, 'close sent');
    eq(d.active(), false, 'nothing waits');
    G.now = G.now + 10;
    d.tick();
    eq(d.note, nil, 'no "no answer"');
    reset();
    d.open(1); answer(0x0E, 1, nil, 1);
    for c = 0, 7 do answer(0x01, 1, c, 1); end
    answer(0x05, 1, nil, 1, { p2 = 0 });
    d.close();
    eq(answer(0x0F, 1, nil, 1).blocked, true, 'late close answer kept');
    eq(answer(0x05, 1, nil, 1, { p2 = 1 }).blocked, nil, 'anything else is the game\'s');
end);

return results;
