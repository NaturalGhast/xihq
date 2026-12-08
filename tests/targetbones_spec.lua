-- Target markers, research: the search for a model's bones (runs of points round the feet at a steady stride).
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function ok(v, what) if not v then error(what or 'expected true', 2); end end

package.loaded['lib.debug'] = { log = function () end };
local B = require('modules.ui.targetbones');
local realFloats = B.sys.floats;

-- a place of 4x4 matrices (stride 0x40), the bone's place at +0x30, round feet at (10, height -5, 20)
local function skeleton(n, tall)
    local f, size = {}, 0x40 * (n + 2);
    for i = 0, size / 4 - 1 do f[i] = 0.5; end   -- filler: rotations and such
    for b = 0, n - 1 do
        local base = (0x40 + b * 0x40) / 4;
        f[base + 12], f[base + 13], f[base + 14] = 10 + 0.1 * (b % 3), -5 - tall * b / (n - 1), 20 - 0.05 * b;
    end
    return f, size;
end

local said;
B.sys.say = function (m) said = m; end
local clock = 0;
B.sys.now = function () clock = clock + 0.001; return clock; end   -- each look at the clock: a little time goes by

---Start a search and step it till it is done (as frames would). Returns the line said at the end and the frames taken.
local function run(e, label)
    said = nil; clock = 0;
    local first = B.start(0x1000, e, label);
    ok(first:find('searching'), first);
    local frames = 0;
    while B.busy() do
        B.step(); frames = frames + 1;
        ok(frames < 10000, 'never ends');
    end
    return said or '', frames;
end

test('a skeleton in the world is found, with its height and width, over several frames', function ()
    local f, size = skeleton(20, 1.8);
    B.sys.places = function (_, tick) for _ = 1, 20 do tick(); end return { { addr = 0x1000, size = size, name = '[model+674]' } }; end
    B.sys.floats = function () return f; end
    local line, frames = run({ x = 10, y = 20, z = -5 }, 'Test');
    ok(line:find('in the world %[model%+674%]%+70 stride 40, 20 points'), line);   -- (the first bone's place)
    ok(line:find('up 0.00..1.80'), line);
    ok(frames > 1, 'all in one frame');
end);

test('nothing round the feet: no world run', function ()
    local f, size = skeleton(20, 1.8);
    B.sys.places = function () return { { addr = 0x1000, size = size, name = 'x' } }; end
    B.sys.floats = function () return f; end
    local line = run({ x = 500, y = 500, z = 0 }, 'Far');
    ok(line:find('in the world none') or line:find('no runs'), line);
end);

test('an unreadable model says so', function ()
    B.sys.places = function () return {}; end
    ok(run({ x = 0, y = 0, z = 0 }, 'None'):find('not readable'), said);
end);

test('one search at a time; a long one gives up', function ()
    B.sys.places = function (_, tick) while true do tick(); end end;
    said = nil; clock = 0;
    B.start(0x1000, { x = 0, y = 0, z = 0 }, 'Slow');
    ok(B.start(0x1000, { x = 0, y = 0, z = 0 }, 'Again'):find('already'), 'second search started');
    local frames = 0;
    while B.busy() do B.step(); frames = frames + 1; ok(frames < 100000, 'never gives up'); end
    ok(said and said:find('gave up'), tostring(said));
end);

test('an error in the search is said, and ends it', function ()
    B.sys.places = function () error('boom'); end
    ok(run({ x = 0, y = 0, z = 0 }, 'Bad'):find('failed'), said);
    ok(not B.busy());
end);

test('NaN and infinity in memory are read as big numbers, never as other Lua values', function ()
    local ffi = require('ffi');
    local bits = { 0xFFFFFFFF, 0x7FC00000, 0xFF800000, 0x7F800000, 0xFFFE0001, 0x3F800000 };
    local buf = ffi.new('uint32_t[?]', 600);
    for i = 0, 599 do buf[i] = bits[i % #bits + 1]; end
    local f;
    for _ = 1, 200 do f = realFloats(tonumber(ffi.cast('uintptr_t', buf)), 600); end   -- (often enough to be compiled)
    for i = 0, 599 do ok(type(f[i]) == 'number', ('f[%d] is %s'):format(i, tostring(f[i]))); end
    ok(f[5] == 1 and f[0] == 1e30, tostring(f[0]) .. ' ' .. tostring(f[5]));
    B.runs(f, 600, function () return true; end, function () return 0; end);   -- no error
end);

return results;
