-- lib.bones: an entity's bones, kept a moment for everyone; and the click boxes they size.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function ok(v, what) if not v then error(what or 'expected true', 2); end end

local B = require('lib.bones');

-- a fake memory: entity 7's model at 0x1000, its bones (n of them) round (x, y) from height z up
local reads;
local function world(n, x, y, z, from, to)
    local u, mats = {}, {};
    u[0x1000 + 0x6B8] = 0x5000;
    u[0x5000 + 0x14] = 0x9000;
    for b = 0, n - 1 do
        local h = z - (from + (to - from) * b / (n - 1));
        mats[0x9000 + b * 0x40] = { [0] = 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, x + 0.2 * math.cos(b), h, y + 0.2 * math.sin(b), 1 };
    end
    reads = 0;
    B.sys.readable = function (a, len) return a >= 0x1000; end
    B.sys.u32 = function (a) return u[a] or 0; end
    B.sys.matrix = function (a) reads = reads + 1; return mats[a] or { [0] = 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }; end
    B.sys.entity = function (i) if i == 7 then return 0x1000, x, y, z; end return 0, 0, 0, 0; end
    B.kept = {};
end

test('bones are kept a moment, then read again; none when not round the entity', function ()
    local t = 5;
    B.sys.now = function () return t; end
    world(20, 10, 20, -5, 0, 1.7);
    ok(#B.get(7) == 20);
    local first = reads;
    B.get(7); B.get(7);
    ok(reads == first, 'kept');
    t = t + B.EVERY;
    B.get(7);
    ok(reads > first, 'read again');
    ok(B.get(8) == nil, 'no model');
    -- the bones somewhere else: not this one's
    B.sys.entity = function () return 0x1000, 200, 20, -5; end
    t = t + B.EVERY;
    ok(B.get(7) == nil, 'far bones');
end);

test("a stray bone far out past the rest is left out (a Mithra NPC's ring was 6 yalms)", function ()
    local x, y, z = 10, 20, -5;
    local list = {};
    for k = 0, 39 do list[#list + 1] = { x = x + 0.3 * math.cos(k), h = z - 1.6 * k / 39, y = y + 0.3 * math.sin(k) }; end
    list[#list + 1] = { x = x + 5.9, h = z - 0.8, y = y };     -- out to the side
    list[#list + 1] = { x = x, h = z - 7, y = y };             -- far over the head
    local kept = B.unstray(list, x, y, z);
    ok(#kept == 40, 'strays out: ' .. #kept);
    -- a Wyvern's wings, an Ifrit's arms: a body that is wide all over keeps its bones
    local wide = {};
    for k = 0, 39 do wide[#wide + 1] = { x = x + (k % 4) * 0.6, h = z - 2 * k / 39, y = y }; end
    ok(#B.unstray(wide, x, y, z) == 40, 'all kept');
end);

test('extents: top, a hovering body\'s low, reach', function ()
    world(20, 10, 20, -5, 0.8, 2.1);   -- a Wyvern: its body from 0.8 up to 2.1
    B.sys.now = function () return 50; end
    local ex = B.extents(B.get(7), 10, 20, -5);
    ok(math.abs(ex.top - 2.1) < 1e-6 and ex.low >= 0.8 and ex.low < 0.95, ('%.2f %.2f'):format(ex.top, ex.low));
    -- its root bone alone at the ground under it: still hovering
    local list = B.get(7);
    table.insert(list, 1, { x = 10, h = -5, y = 20 });
    ok(B.extents(list, 10, 20, -5).low >= 0.8, 'the root bone alone at the ground');
    ok(ex.reach > 0.15 and ex.reach <= 0.2 + 1e-6, 'reach ' .. ex.reach);
    world(20, 10, 20, -5, 0.05, 1.7);   -- standing: from the ground
    B.kept = {};
    ex = B.extents(B.get(7), 10, 20, -5);
    ok(ex.low == 0, 'on the ground');
end);

test('a click box round a hovering body, not the ground under it; a tall one its full height', function ()
    package.loaded['imgui'] = package.loaded['imgui'] or {};
    local T = require('modules.targeting.init');
    local cam = {};
    local saved = T.project;
    -- screen x = 500 + x * 600 / y, y = 300 + height * 600 / y, depth y
    T.project = function (_, x, z, y) if y <= 0.1 then return nil; end return 500 + x * 600 / y, 300 + z * 600 / y, y; end
    world(20, 0, 6, 0, 0.8, 2.1);
    B.sys.now = function () return 80; end
    local sh = T.shape(7, 0, 6, 0);
    ok(sh and sh.low > 0.6 and sh.top > 2.1, 'hovering');
    local box = T.boxes(cam, { { index = 7, x = 0, y = 6, z = 0, h = sh.top, low = sh.low, reach = sh.reach } })[1];
    -- its body: 0.7 to 2.25 up = screen 230 to 75; the ground (300) is not in it
    ok(box.b < 300 - 0.6 * 100 + 7 and box.t < 300 - 2.1 * 100, ('%.0f..%.0f'):format(box.t, box.b));
    -- no bones: from the ground, as before
    local plain = T.boxes(cam, { { index = 3, x = 0, y = 6, z = 0, h = 2.0 } })[1];
    ok(plain.b >= 300, 'from the ground');
    T.project = saved;
end);

test('a camera matrix with a NaN (or what LuaJIT turns one into) is no camera', function ()
    local T = require('modules.targeting.init');
    local m = {};
    for _, r in ipairs({ 1, 2, 3, 4 }) do for _, c in ipairs({ 1, 2, 3, 4 }) do m['_' .. r .. c] = (r == c) and 1 or 0; end end
    ok(T.sane(m), 'identity');
    m._42 = 0 / 0; ok(not T.sane(m), 'NaN');
    m._42 = true; ok(not T.sane(m), 'true');
    m._42 = nil; ok(not T.sane(m), 'nil');
end);

test("the first frame after a load: the device's matrices are read once, a cell written to nil after that breaks nothing", function ()
    package.loaded['imgui'] = package.loaded['imgui'] or {};
    local imgui = package.loaded['imgui'];
    local T = require('modules.targeting.init');
    local function ident() local m = {}; for r = 1, 4 do for c = 1, 4 do m['_' .. r .. c] = (r == c) and 1 or 0; end end return m; end
    local view, proj = ident(), ident();
    local dev = {
        GetTransform = function (_, which) return 0, (which == 'D3DTS_VIEW') and view or proj; end,
        GetViewport = function () return 0, { X = 0, Y = 0, Width = 800, Height = 600 }; end,
    };
    local savedSys, savedIO = T.camSys, imgui.GetIO;
    T.camSys = { device = function () return dev; end, ts = function (n) return n; end };
    imgui.GetIO = function () return { DisplaySize = { x = 800, y = 600 } }; end
    local cam = T.camera();
    ok(cam ~= nil, 'a camera');
    proj._22, view._22 = nil, nil;   -- the game writing them again (LuaJIT reads a NaN there as nil)
    local okP, x, y, w = pcall(T.project, cam, 0, 0, 5);
    ok(okP, tostring(x));
    ok(x == 400 and w == 1, ('%s %s %s'):format(tostring(x), tostring(y), tostring(w)));
    ok(T.camera() == nil, 'read now: no camera this frame');
    dev.GetTransform = function () return 0, nil; end
    ok(T.camera() == nil, 'none');
    T.camSys, imgui.GetIO = savedSys, savedIO;
end);

return results;
