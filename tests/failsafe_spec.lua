-- lib/failsafe: a frame that crashes (an access violation Ashita catches around the event) turns off the part it was
-- in, or all of XIHQ with the game's UI back. A crash is played by a coroutine left suspended inside a pcall: the
-- chain stays as an access violation leaves it.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %s, got %s'):format(what or '?', tostring(b), tostring(a)), 2); end
end

local F = require('lib.failsafe');
local env = { pcall = pcall };
F.install(env);
local P = env.pcall;

local clock = 0;
F.now = function () return clock; end
local tripped, partOff;
local function fresh()
    F.clear();
    clock, tripped, partOff = 0, nil, nil;
    F.onTrip = function (why) tripped = why; end
    F.onPartOff = function (where, why) partOff = where; end
    F.markOf = function () return 'present: windows'; end
end

-- A frame whose part crashes: parts run as P(outer) > P(part), part dies there.
local function crashIn(outer, part)
    local co = coroutine.create(function ()
        P(function () P(part); end);
    end);
    coroutine.resume(co);
    return co;
end
local function dies() coroutine.yield(); end

test('install: pcall goes through the tracker, results and errors as before', function ()
    fresh();
    eq(env.pcall, F.pcall);
    local ok, a, b = P(function (x, y) return x + y, 'two'; end, 2, 3);
    eq(ok, true); eq(a, 5); eq(b, 'two');
    local okE, err = P(function () error('boom', 0); end);
    eq(okE, false); eq(err, 'boom');
    eq(#F.chain(), 0, 'nothing left after calls that return');
end);

test('a frame that finishes: nothing turned off', function ()
    fresh();
    eq(F.open(), nil); P(function () end); F.close();
    eq(F.open(), nil); F.close();
    eq(F.check(), nil);
    eq(tripped, nil); eq(partOff, nil);
end);

test('a crash in a part: that part off from the next frame, the rest runs', function ()
    fresh();
    local ran = 0;
    local function part() ran = ran + 1; dies(); end
    F.open();
    crashIn(nil, part);
    eq(#F.chain(), 2, 'the chain the crash left');
    local r = F.open();   -- the next frame
    eq(r, 'part');
    eq(partOff ~= nil and partOff:match(':%d+$') ~= nil and not partOff:match(':0$'), true, 'logged with its file and line: ' .. tostring(partOff));
    eq(tripped, nil, 'XIHQ goes on');
    local ok, why = P(part);
    eq(ok, false); eq(why, 'turned off after a crash');
    eq(ran, 1, 'never called again');
    eq(P(function () return 'other'; end), true, 'other parts still run');
    F.close();
end);

test('a closure made anew each frame: off by where it is', function ()
    fresh();
    local function frame()
        return function () dies(); end   -- the same place, a new function each time
    end
    F.open();
    crashIn(nil, frame());
    eq(F.open(), 'part');
    local ok = P(frame());
    eq(ok, false, 'the next frame\'s closure is off too');
    F.close();
end);

test('a crash in a core part (the windows), outside any part, or too many: all of XIHQ off', function ()
    fresh();
    local function core() dies(); end
    F.markCore(core);
    F.open();
    crashIn(nil, core);
    eq(F.open(), 'tripped');
    eq(tripped ~= nil and tripped:match('present: windows') ~= nil, true, 'the log names the frame\'s last mark');
    eq(F.open(), 'tripped', 'stays off'); eq(F.check(), 'tripped');

    fresh();
    F.open();          -- crashed in XIHQ's own frame code: no part to name
    eq(F.open(), 'tripped');

    fresh();
    local parts = {};   -- distinct places, one crash a frame
    for i = 1, F.MAX_OFF + 1 do parts[i] = load(('return function () coroutine.yield(); end -- %d'):format(i), 'p' .. i)(); end
    for i = 1, F.MAX_OFF do
        F.open();
        crashIn(nil, parts[i]);
        eq(F.open(), 'part', 'part ' .. i);
        F.close();
    end
    F.open();
    crashIn(nil, parts[F.MAX_OFF + 1]);
    eq(F.open(), 'tripped', 'one too many');
end);

test('Ashita no longer calling the frame: the next scene finds it after STALL', function ()
    fresh();
    F.open();
    crashIn(nil, function () dies(); end);
    clock = F.STALL - 0.5;
    eq(F.check(), nil, 'not yet');
    clock = F.STALL + 0.5;
    eq(F.check(), 'part');
    eq(F.check(), nil, 'once');
end);

test('nothing of the game\'s hidden until XIHQ has drawn GOOD frames; a failed draw shows it all again', function ()
    fresh();
    eq(F.drawing(), true, 'ungated (tests of other parts)');
    F.gate = true;
    eq(F.drawing(), false, 'not before XIHQ draws');
    for _ = 1, F.GOOD - 1 do F.open(); F.close(true); end
    eq(F.drawing(), false, 'not yet');
    F.open(); F.close(true);
    eq(F.drawing(), true, 'after GOOD frames');
    F.open(); F.close(false);
    eq(F.drawing(), false, 'a frame whose windows failed');
    for _ = 1, F.GOOD do F.open(); F.close(true); end
    eq(F.drawing(), true);
    F.open();
    crashIn(nil, function () dies(); end);
    F.open();
    eq(F.drawing(), false, 'after a crash');
    F.close(true);
end);

test('nativehide: asks for nothing of the game\'s (no hook even) while XIHQ isn\'t drawing', function ()
    fresh();
    local hide = require('lib.nativehide');
    local saved = { hide.drawing, hide.find, hide.ready, hide.draw };
    local looked = 0;
    hide.find = function () looked = looked + 1; return 0; end
    hide.ready, hide.draw = nil, nil;
    hide.drawing = function () return false; end
    hide.hide({ 0x1234 });
    hide.arrow(true);
    hide.compass(true);
    eq(looked, 0, 'nothing looked for or hooked');
    -- hooked, and then XIHQ stops drawing: lift empties the list and the count
    local ffi = require('ffi');
    local list, alive = ffi.new('uint32_t[?]', hide.slots), ffi.new('int32_t[1]');
    list[0], alive[0] = 0x1234, hide.ALIVE;
    hide.draw = { list = list, alive = alive };
    hide.lift();
    eq(list[0], 0, 'list empty'); eq(alive[0], 0, 'count 0: the stub skips nothing');
    hide.beat();
    eq(alive[0], 0, 'not kept up while XIHQ isn\'t drawing');
    hide.drawing = function () return true; end
    hide.beat();
    eq(alive[0], hide.ALIVE, 'kept up while it is');
    hide.drawing, hide.find, hide.ready, hide.draw = unpack(saved);
end);

F.clear();
F.onTrip, F.onPartOff = function () end, function () end;
return results;
