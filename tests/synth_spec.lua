-- Synthesis (modules/ui/synth): a batch runs as asked, and no second batch starts while one is on.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %s, got %s'):format(what or '?', tostring(b), tostring(a)), 2); end
end

local pkt = require('modules.ui.pkt');
local Y = require('modules.ui.synth');

-- A bench that is always ready, a clock of our own, and the requests counted.
local function rig(live)
    local st = { clock = 0, sent = 0 };
    local save = { Y.bench, Y.packet, Y.retail, Y.itemName, Y.now };
    Y.bench = function () return {}; end
    Y.packet = function () return pkt.new(0x096, 0x24); end
    Y.itemName = function () return 'x'; end
    Y.now = function () return st.clock; end
    Y.retail = function () return live; end
    pkt.out = function (id) if id == 0x096 then st.sent = st.sent + 1; end end
    Y.state, Y.repeats, Y.nextAt, Y.startedAt, Y.result = nil, 0, nil, nil, nil;
    st.done = function ()   -- the server's result: made it
        Y.packet_in({ id = 0x06F, data = string.rep(string.char(0), 0x40) });
    end
    st.run = function (to) while st.clock < to do st.clock = st.clock + 0.25; Y.tick(); end end
    st.back = function ()
        Y.bench, Y.packet, Y.retail, Y.itemName, Y.now = unpack(save);
        Y.state, Y.repeats, Y.nextAt, Y.startedAt, Y.result = nil, 0, nil, nil, nil;
        pkt.out = nil;
    end
    return st;
end

local r = { [6] = { 1 } };

test('a batch of 2: exactly 2, however often Synthesize is pressed during it', function ()
    local st = rig(false);
    eq(Y.start(r, 1), true); eq(st.sent, 1, 'the first');
    eq(Y.running(), true);
    eq(Y.start(r, 1), false, 'pressed while one is on the bench');
    st.clock = 5; st.done();
    eq(Y.state, nil); eq(Y.running(), true, 'between the two');
    eq(Y.start(r, 1), false, 'pressed between the two');
    eq(st.sent, 1);
    st.run(10);
    eq(st.sent, 2, 'the second, by itself');
    eq(Y.start(r, 1), false, 'pressed during the last');
    st.clock = 15; st.done();
    st.run(30);
    eq(st.sent, 2, 'exactly 2');
    eq(Y.running(), false, 'over');
    eq(Y.start(r, 0), true, 'then a new one may start');
    eq(st.sent, 3);
    st.back();
end);

test('the live game: the same, with its pace', function ()
    local st = rig(true);
    eq(Y.start(r, 1), true);
    st.clock = 5; st.done();
    eq(Y.start(r, 1), false, 'pressed while waiting out RETAIL_GAP');
    st.run(Y.RETAIL_GAP - 0.5);
    eq(st.sent, 1, 'not before RETAIL_GAP');
    st.run(Y.RETAIL_GAP + 1);
    eq(st.sent, 2);
    st.back();
end);

test('Stop: the one on the bench finishes, none after, and a new batch may start', function ()
    local st = rig(false);
    eq(Y.start(r, 5), true);
    st.clock = 5; st.done();
    Y.stop();
    eq(Y.running(), false, 'stopped between two');
    st.run(20);
    eq(st.sent, 1, 'none after the stop');
    eq(Y.start(r, 0), true);
    st.back();
end);

return results;
