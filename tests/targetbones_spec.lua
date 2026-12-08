-- Target markers, research: a model's bones, read where the game keeps them ([model+0x6B8] -> +0x14 -> matrices).
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function ok(v, what) if not v then error(what or 'expected true', 2); end end

package.loaded['lib.debug'] = { log = function () end };
local B = require('modules.ui.targetbones');
local realMatrix = B.sys.matrix;

-- a fake memory: model 0x1000, instance 0x5000, matrices at 0x9000; n bones up a 1.8 tall body, then junk
local function memory(n, readableTo)
    local u, mats = {}, {};
    u[0x1000 + 0x6B8] = 0x5000;
    u[0x5000 + 0x14] = 0x9000;
    for b = 0, n - 1 do
        local m = { [0] = 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 10 + 0.1 * b, -5 - 1.8 * b / (n - 1), 20, 1 };
        mats[0x9000 + b * 0x40] = m;
    end
    mats[0x9000 + n * 0x40] = { [0] = 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7 };
    B.sys.readable = function (a, len) return a >= 0x1000 and a + len <= (readableTo or 0x100000); end
    B.sys.u32 = function (a) return u[a] or 0; end
    B.sys.matrix = function (a) return mats[a] or { [0] = 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }; end
end

test('the bones are read up to the first block that is not a matrix', function ()
    memory(20);
    local bones = B.read(0x1000);
    ok(bones and #bones == 20, tostring(bones and #bones));
    ok(math.abs(bones[20].h - -6.8) < 1e-6 and math.abs(bones[1].x - 10) < 1e-6);
    local line = B.report(0x1000, { x = 10, y = 20, z = -5 }, 'Test');
    ok(line:find('Test stands at 10.00 %-5.00 20.00%. Box: .*Bones: 20, x 10.00..11.90, height %-6.80..%-5.00, y 20.00..20.00'), line);
end);

test('never more than MAX bones', function ()
    memory(400);
    ok(#B.read(0x1000) == B.MAX);
end);

test('memory that cannot be read ends the bones there', function ()
    memory(20, 0x9000 + 5 * 0x40);
    ok(#B.read(0x1000) == 5);
end);

test('no model, no skeleton, no bones: said', function ()
    memory(20);
    ok(B.report(0, { x = 0, y = 0, z = 0 }, 'A'):find('no model'));
    B.sys.u32 = function () return 0; end
    ok(B.report(0x1000, { x = 0, y = 0, z = 0 }, 'B'):find('no skeleton'));
end);

test('a matrix: 0 0 0 1 down the last column, rows of a sane size', function ()
    ok(B.isMatrix({ [0] = 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 3, 4, 5, 1 }));
    ok(not B.isMatrix({ [0] = 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 3, 4, 5, 0 }));
    ok(not B.isMatrix({ [0] = 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 3, 4, 5, 1 }));
    ok(not B.isMatrix({ [0] = 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 1e30, 4, 5, 1 }));
end);

test('NaN and infinity in memory are read as big numbers, never as other Lua values', function ()
    local ffi = require('ffi');
    local bits = { 0xFFFFFFFF, 0x7FC00000, 0xFF800000, 0x7F800000, 0xFFFE0001, 0x3F800000, 0, 0 };
    local buf = ffi.new('uint32_t[?]', 16);
    for i = 0, 15 do buf[i] = bits[i % #bits + 1]; end
    local m;
    for _ = 1, 300 do m = realMatrix(tonumber(ffi.cast('uintptr_t', buf))); end   -- (often enough to be compiled)
    for i = 0, 15 do ok(type(m[i]) == 'number', ('m[%d] is %s'):format(i, tostring(m[i]))); end
    ok(m[0] == 1e30 and m[5] == 1, tostring(m[0]) .. ' ' .. tostring(m[5]));
    ok(not B.isMatrix(m));
end);

test('the box: 8 corners at model+0x918', function ()
    memory(20);
    local corners = {};
    for i = 0, 7 do
        local up = i >= 4 and 1.9 or 0;
        corners[#corners + 1] = { 10 + (i % 2) * 0.5, -5 - up, 20 + (math.floor(i / 2) % 2) * 0.3, 1 };
    end
    local m1, m2 = {}, {};
    for i = 0, 3 do for k = 1, 4 do m1[i * 4 + k - 1] = corners[i + 1][k]; m2[i * 4 + k - 1] = corners[i + 5][k]; end end
    local mats = B.sys.matrix;
    B.sys.matrix = function (a)
        if a == 0x1000 + 0x918 then return m1; elseif a == 0x1000 + 0x958 then return m2; end
        return mats(a);
    end
    local box = B.box(0x1000);
    ok(box and #box == 8 and box[8].h == -6.9, tostring(box and box[8].h));
    local line = B.report(0x1000, { x = 10, y = 20, z = -5 }, 'Box');
    ok(line:find('Box: x 10.00..10.50, height %-6.90..%-5.00, y 20.00..20.30%.'), line);
end);

return results;
