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

test('a skeleton in the world is found, with its height and width', function ()
    local f, size = skeleton(20, 1.8);
    B.sys.places = function () return { { addr = 0x1000, size = size, name = '[model+674]' } }; end
    B.sys.floats = function () return f; end
    local line = B.scan(0x1000, { x = 10, y = 20, z = -5 }, 'Test');
    ok(line:find('in the world %[model%+674%]%+70 stride 40, 20 points'), line);   -- (the first bone's place)
    ok(line:find('up 0.00..1.80'), line);
end);

test('nothing round the feet: no world run', function ()
    local f, size = skeleton(20, 1.8);
    B.sys.places = function () return { { addr = 0x1000, size = size, name = 'x' } }; end
    B.sys.floats = function () return f; end
    local line = B.scan(0x1000, { x = 500, y = 500, z = 0 }, 'Far');
    ok(line:find('in the world none'), line);
end);

test('an unreadable model says so', function ()
    B.sys.places = function () return {}; end
    ok(B.scan(0x1000, { x = 0, y = 0, z = 0 }):find('not readable'));
end);

return results;
