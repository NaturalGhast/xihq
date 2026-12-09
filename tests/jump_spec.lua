-- Tests for the jump research probe (/xihq jumptest): finding where the height is kept, lift and hold
-- against stand-ins for game memory, and the watch handler's layout.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end
local function near(a, b, what)
    if math.abs(a - b) > 1e-4 then error(('%s: expected %.4f, got %.4f'):format(what or 'value', b, a), 2); end
end

local logged = {};
package.loaded['lib.debug'] = { on = true, log = function (fmt, ...) logged[#logged + 1] = fmt:format(...); end };
local P = require('modules.jump.probe');

-- The world: the player's own, on this PC, unless a test says otherwise.
local W = require('lib.xifoworld');
local OWN_LINE = 'pol.exe --server 127.0.0.1 --user someone --pass secret';
local worldLine, coopBoot = OWN_LINE, nil;
W.commandLine = function () return worldLine; end
W.installPath = function () return [[X:\Ashita\]]; end
W.readFile = function (path) return path == [[X:\Ashita\config\boot\xiforever-coop.ini]] and coopBoot or nil; end
W.reset();
local function inWorld(line, boot) worldLine, coopBoot = line, boot; W.reset(); end

-- Game memory: an entity at 0x1000 (x, height, y at +4) and a model at 0x8000 with copies at +0x34 and
-- +0xA74, a lone height-like value at +0x200 (not between x and y), and a yaw near the height at +0x48.
local mem = {};
local X, H, Y = 31.25, -3.5, -78.5;
local function place(base, off) mem[base + off] = X; mem[base + off + 4] = H; mem[base + off + 8] = Y; end
local entPos = { x = X, h = H, y = Y };
local actor = 0x8000;
local function reset()
    mem = {};
    entPos = { x = X, h = H, y = Y };
    place(0x1000, 0x04); place(actor, 0x34); place(actor, 0xA74);
    mem[actor + 0x200] = H; mem[actor + 0x48] = H;
end
local clock = 0;
P.readFloat = function (a) return mem[a] or 0; end
P.writeFloat = function (a, v) mem[a] = v; end
P.now = function () return clock; end
P.playerIndex = function () return 5; end
P.rawEntity = function () return 0x1000; end
P.entity = function () return {
    GetLocalPositionX = function () return entPos.x; end,
    GetLocalPositionY = function () return entPos.y; end,
    GetLocalPositionZ = function () return entPos.h; end,
    SetLocalPositionZ = function (_, _, v) entPos.h = v; end,
    GetActorPointer = function () return actor; end,
}; end

test('finds the height only between x and y', function ()
    reset();
    local r = P.locate();
    eq(r.entity, 0x1000, 'entity'); eq(r.entityOff, 0x08, 'entity height');
    eq(#r.actorOffs, 2, 'model copies');
    eq(r.actorOffs[1], 0x38, 'first'); eq(r.actorOffs[2], 0xA78, 'second');
end);

test('lift writes every copy once, up being smaller', function ()
    reset(); clock = 0;
    P.start('lift', 2, 3);
    near(entPos.h, H - 2, 'entity');
    near(mem[0x1008], H - 2, 'raw'); near(mem[actor + 0x38], H - 2, 'model'); near(mem[actor + 0xA78], H - 2, 'model 2');
    eq(mem[actor + 0x200], H, 'lone value left alone'); eq(mem[actor + 0x48], H, 'yaw left alone');
    -- the game puts it back; lift does not write again, it only logs
    entPos.h = H;
    P.event('begin');
    eq(entPos.h, H, 'not rewritten');
    clock = 4; P.event('begin');
    P.drop();
end);

test('hold writes again each frame until the time is up', function ()
    reset(); clock = 0;
    P.start('hold', 1.5, 10);
    entPos.h = H;               -- the game snaps it back
    P.event('begin');
    near(entPos.h, H - 1.5, 'held');
    clock = 11; P.event('begin');
    entPos.h = H; P.event('begin');
    eq(entPos.h, H, 'released');
end);

test('drop puts the old height back', function ()
    reset(); clock = 0;
    P.start('hold', 1, 10);
    eq(P.drop(), 'put back');
    near(entPos.h, H, 'entity'); near(mem[actor + 0x38], H, 'model');
end);

test('a zone change stops a test', function ()
    reset(); clock = 0;
    P.start('hold', 1, 10);
    actor = 0x9000;
    P.event('begin');
    actor = 0x8000;
    entPos.h = H; P.event('begin');
    eq(entPos.h, H, 'stopped');
    P.drop();
end);

test('watch handler jumps resolve inside the code', function ()
    local code, labels = P.handlerCode(0x10000000);
    eq(#code <= P.layout.HELPER, true, 'fits before the helper');
    eq(code:byte(labels.pass + 1), 0x31, 'pass: xor eax, eax');
    eq(code:byte(labels.ours + 1), 0x56, 'ours: push esi');
    eq(code:byte(labels.done + 1), 0xC7, 'done: clear Dr6');
    -- the jne to OURS sits right after the armed test
    local d = code:byte(labels.armedTest + 2); eq(labels.armedTest + 2 + d, labels.ours, 'jne ours');
end);

test('watch helper and block layout', function ()
    local h = P.helperCode();
    eq(h:byte(1), 0x56, 'push esi'); eq(h:sub(-3), '\194\4\0', 'ret 4');
    local L = P.layout;
    eq(L.RINGAT + L.RING * L.ENTRY <= L.PARAMS, true, 'ring before params');
    eq(L.PARAMS + 0x1C <= L.CONTEXT, true, 'params before context');
    eq(L.CONTEXT + 0x2CC <= L.BLOCK, true, 'context inside the block');
end);

test("jumptest ground refuses without the game's walking test", function ()
    local mb = P.moduleBase;
    P.moduleBase = function () return 0; end
    eq(P.command({ '/xihq', 'jumptest', 'ground' }), 'no FFXiMain', 'no module');
    P.moduleBase = mb;
    eq(#P.WALK.sig % 2, 0, 'whole bytes');
end);

test('jumptest bones: only readable places, and one run at a time', function ()
    eq(P.readable(0, 4), false, 'null page');
    eq(P.readable(0x8000, 4), false, 'low page');
    eq(P.readable(0x7FFF0000, 4), false, 'top of the 2 GB');
    reset(); clock = 200;
    local said, sent = {}, {};
    local say, gc = P.say, P.gameCommand;
    P.say = function (m) said[#said + 1] = m; end
    P.gameCommand = function (c) sent[#sent + 1] = c; end
    eq(P.command({ '/xihq', 'jumptest', 'bones' }):find('stand still') ~= nil, true, 'asked');
    eq(P.command({ '/xihq', 'jumptest', 'bones' }), 'already watching', 'once');
    P.event('begin');                                  -- starts: plays the emote
    eq(sent[1], '/jump motion', 'emote played');
    clock = 201; P.event('begin');                     -- still watching
    eq(#said, 0, 'not reported yet');
    clock = 200 + P.BONES_TIME + 0.1; P.event('begin');
    eq(said[1] and said[1]:find('candidates') ~= nil, true, 'reported: ' .. tostring(said[1]));
    eq(P.command({ '/xihq', 'jumptest', 'bones' }):find('stand still') ~= nil, true, 'free for another run');
    P.event('begin'); clock = 203 + P.BONES_TIME; P.event('begin');
    P.say, P.gameCommand = say, gc;
end);

test('jumptest hop live: the emote, its live lift taken off the position each frame, height back at the end', function ()
    reset(); clock = 300;
    local said, sent = {}, {};
    local say, gc = P.say, P.gameCommand;
    P.say = function (m) said[#said + 1] = m; end
    P.gameCommand = function (c) sent[#sent + 1] = c; end
    eq(P.command({ '/xihq', 'jumptest', 'hop', '123' }):find('must be') ~= nil, true, 'only the four found');
    mem[actor + 0x7F0] = -0.91;
    eq(P.command({ '/xihq', 'jumptest', 'hop', 'live' }):find('model%+0x7F0') ~= nil, true, 'asked');
    P.event('begin');
    eq(sent[1], '/jump motion', 'emote played');
    mem[actor + 0x7F0] = -0.91 - 1.6;               -- the body 1.6 up, by the animation
    clock = 300.4; P.event('begin');
    near(entPos.h, H + 1.6, 'position 1.6 down: the body stays where it was');
    near(mem[actor + 0x38], H + 1.6, 'model copy too');
    mem[actor + 0x7F0] = -0.91;
    clock = 300 + P.HOP_TIME + 0.1; P.event('begin');
    near(entPos.h, H, 'height put back');
    eq(said[#said], 'hop: done, height put back', 'said');
    P.say, P.gameCommand = say, gc;
end);

test('jumptest hop: plays back the recorded lift from the frame the animation first moves', function ()
    reset(); clock = 400;
    local said, sent = {}, {};
    local say, gc = P.say, P.gameCommand;
    P.say = function (m) said[#said + 1] = m; end
    P.gameCommand = function (c) sent[#sent + 1] = c; end
    eq(P.command({ '/xihq', 'jumptest', 'hop', 'zz' }):find('takes off, live') ~= nil, true, 'unknown word refused');
    mem[actor + 0x7F0] = -0.91;
    eq(P.command({ '/xihq', 'jumptest', 'hop' }):find('recorded lift') ~= nil, true, 'asked');
    P.event('begin');
    eq(sent[1], '/jump motion', 'emote played');
    clock = 400.05; P.event('begin');
    near(entPos.h, H, 'nothing written before the animation moves');
    mem[actor + 0x7F0] = -0.91 - 0.05;               -- the animation starts
    clock = 400.10; P.event('begin');
    near(entPos.h, H - P.hopLift(P.HOP_LEAD), 'onset frame: the curve from its start, LEAD ahead');
    mem[actor + 0x7F0] = -0.91 + 5;                   -- whatever the live value does now, the curve rules
    clock = 400.10 + 0.364 - P.HOP_LEAD; P.event('begin');
    near(entPos.h, H + 1.571, 'the top of the hop: 1.571 down');
    near(mem[actor + 0x38], H + 1.571, 'model copy too');
    clock = 400.10 + 1.0; P.event('begin');
    near(entPos.h, H, 'after the curve: back on the floor');
    clock = 400 + P.HOP_TIME + 0.1; P.event('begin');
    eq(said[#said], 'hop: done, height put back', 'said');
    near(P.hopLift(0.3085), (-1.502 + -1.535) / 2, 'between two points: interpolated');
    eq(P.hopLift(-0.1), 0, 'before: none'); eq(P.hopLift(2), 0, 'after: none');
    P.say, P.gameCommand = say, gc;
end);

test('jumptest motion: one run at a time, and a model it cannot read is said, not read', function ()
    reset(); clock = 500;
    local said, sent = {}, {};
    local say, gc = P.say, P.gameCommand;
    P.say = function (m) said[#said + 1] = m; end
    P.gameCommand = function (c) sent[#sent + 1] = c; end
    eq(P.command({ '/xihq', 'jumptest', 'motion' }):find('stand still') ~= nil, true, 'asked');
    eq(P.command({ '/xihq', 'jumptest', 'motion' }), 'already running', 'one at a time');
    P.event('begin');
    eq(said[1], 'motion: the model is not readable', 'the stand-in model is not real memory');
    eq(#sent, 0, 'no emote without a look first');
    eq(P.command({ '/xihq', 'jumptest', 'motion' }):find('stand still') ~= nil, true, 'free again');
    P.event('begin');
    P.say, P.gameCommand = say, gc;
end);

test('jumptest players: a model it cannot read is said, not read', function ()
    reset(); clock = 510;
    local said, sent = {}, {};
    local say, gc = P.say, P.gameCommand;
    P.say = function (m) said[#said + 1] = m; end
    P.gameCommand = function (c) sent[#sent + 1] = c; end
    eq(P.command({ '/xihq', 'jumptest', 'players' }):find('stand still') ~= nil, true, 'asked');
    eq(P.command({ '/xihq', 'jumptest', 'players' }), 'already running', 'one at a time');
    P.event('begin');
    eq(said[1], 'players: the model is not readable', 'said');
    eq(#sent, 0, 'no emote');
    P.say, P.gameCommand = say, gc;
end);

test('jumptest flatten: clamps the hips lift in a jmp0 motion where it goes up, and unflatten puts it back', function ()
    local ffi = require('ffi');
    local said = {};
    local say = P.say;
    P.say = function (m) said[#said + 1] = m; end
    local amax = P.ADDR_MAX;
    P.ADDR_MAX = 2 ^ 47;   -- the test runs 64-bit
    local buf = ffi.new('uint8_t[512]');
    local a = tonumber(ffi.cast('uintptr_t', buf)); a = a + (16 - a % 16) % 16;
    local function u32(at, v) ffi.cast('uint32_t*', at)[0] = v; end
    local function f32(at, v) ffi.cast('float*', at)[0] = v; end
    local function g32(at) return tonumber(ffi.cast('float*', at)[0]); end
    local size = 224;
    u32(a, 0x30706D6A); u32(a + 4, 0x2B + (size / 16) * 0x80); u32(a + 8, 0); u32(a + 12, 0);
    u32(a + 0x10, 0x100 + 2 * 0x10000);           -- version, 2 bones
    u32(a + 0x14, 4);                             -- 4 frames (5 values), speed below
    f32(a + 0x16, 0.5);
    local base = a + 0x1A;
    u32(base, 0);                                 -- bone 0: constants only
    u32(base + 84, 2);                            -- bone 2, height track at float 42
    u32(base + 84 + 40, 42);
    local track = { 0.427, -0.5, -1.3, -0.2, 0.42 };
    for k, v in ipairs(track) do f32(base + (42 + k - 1) * 4, v); end
    eq(P.motionFind(a, a + size, true):find('flattening') ~= nil, true, 'asked');
    P.event('begin');
    eq(said[#said], 'flatten: 1 of 1 jump motions changed (see the log)', 'said');
    local want = { 0.427, 0, 0, 0, 0.42 };
    for k, v in ipairs(want) do near(g32(base + (42 + k - 1) * 4), v, 'frame ' .. k); end
    eq(P.flattenChunk(a, size), 'already done', 'once only');
    eq(P.unflatten(), 1, 'put back');
    for k, v in ipairs(track) do near(g32(base + (42 + k - 1) * 4), v, 'back ' .. k); end
    -- a chunk without a lift, or with a broken header, is left alone
    eq(P.flattenChunk(a, 64), 'bones past the end', 'too small');
    f32(base + 43 * 4, 0.1); f32(base + 44 * 4, 0.2); f32(base + 45 * 4, 0.1);
    eq(P.flattenChunk(a, size), 'no lift in it', 'no lift');
    u32(a + 0x10, 0x200 + 2 * 0x10000);
    eq(P.flattenChunk(a, size), 'header', 'other version');
    P.ADDR_MAX = amax;
    P.say = say;
end);

test('watch never follows a copy from the stack', function ()
    eq(P.onStack(0x00D6DE6C, 0x00D6DE00), true, 'just above esp: a local');
    eq(P.onStack(0x00D5F000, 0x00D6DE00), true, 'just below esp: where the exception handling writes');
    eq(P.onStack(0x4084D5E8, 0x00D6DE00), false, 'the model');
end);

test('goto moves every x, height, y copy and nothing else', function ()
    reset();
    entPos.setX = nil;
    local e = P.entity;
    P.entity = function ()
        local t = e();
        t.SetLocalPositionX = function (_, _, v) entPos.x = v; end;
        t.SetLocalPositionY = function (_, _, v) entPos.y = v; end;
        return t;
    end;
    P.zone = function () return 234; end;
    local msg = P.command({ '/xihq', 'jumptest', 'goto', '14.5', '-65.9', '-2.6' });
    eq(msg:find('moved') ~= nil, true, 'answer');
    near(entPos.x, 14.5, 'x'); near(entPos.y, -65.9, 'y'); near(entPos.h, -2.6, 'h');
    for _, base in ipairs({ 0x1004, actor + 0x34, actor + 0xA74 }) do
        near(mem[base], 14.5, 'copy x'); near(mem[base + 4], -2.6, 'copy h'); near(mem[base + 8], -65.9, 'copy y');
    end
    eq(mem[actor + 0x200], H, 'lone value left alone'); eq(mem[actor + 0x48], H, 'yaw left alone');
    eq(P.command({ '/xihq', 'jumptest', 'goto', '1' }):find('Usage') ~= nil, true, 'needs all three');
    P.entity = e;
end);

-- ---------------------------------------------------------------- the jump
local J = require('modules.jump.init');
J.now = function () return clock; end
-- a zone-in seen, not a Mog House, standing in the zone (the Mog House tests change it)
local zoneState = { zone = 234, mog = false, inZoning = false };
J.zoning = function () return { zone = zoneState.zone, mog = zoneState.mog, zoning = function () return zoneState.inZoning; end }; end
J.EMOTE = false;   -- the plain arc in these tests; the emote has its own
local groundAt = nil;   -- the map's ground (nil: no map), as a function of x
J.ground = function (x) return groundAt and groundAt(x) or nil; end

test('the arc goes up HEIGHT and back down in 2 * RISE', function ()
    near(J.arc(0), 0, 'start'); near(J.arc(J.RISE), J.HEIGHT, 'top'); near(J.arc(2 * J.RISE), 0, 'end');
    eq(J.arc(J.RISE * 0.5) > 0 and J.arc(J.RISE * 0.5) < J.HEIGHT, true, 'rising');
    near(J.arc(J.RISE * 0.5), J.arc(J.RISE * 1.5), 'symmetric');
end);

test('a jump rises, comes back to where it started, and lets go', function ()
    reset(); clock = 10;
    eq(J.press(), true, 'jumped');
    eq(J.press(), false, 'not again in the air');
    clock = 10 + J.RISE; J.frame();
    near(entPos.h, H - J.HEIGHT, 'top (up is smaller)');
    near(mem[actor + 0x38], H - J.HEIGHT, 'model copy'); near(mem[actor + 0xA78], H - J.HEIGHT, 'model copy 2');
    eq(mem[actor + 0x48], H, 'yaw left alone');
    clock = 10 + 2 * J.RISE + 0.01; J.frame();
    near(entPos.h, H, 'back down'); eq(J.jumping(), false, 'landed');
end);

test('the game pulling the height down mid-jump (moving) is written over', function ()
    reset(); clock = 20;
    J.press();
    clock = 20.05; J.frame();
    entPos.h = H;                  -- running: the game puts it back on the ground
    clock = 20.1; J.frame();
    eq(J.jumping(), true, 'still jumping'); near(entPos.h, H - J.arc(0.1), 'back on the arc');
end);

test('the game pushing the height up (a floor above the arc) lands the jump there', function ()
    reset(); clock = 50;
    J.press();
    clock = 50 + J.RISE * 1.8; J.frame();          -- coming down
    local box = entPos.h - 0.4;                   -- the game finds a box top above
    entPos.h = box;
    clock = clock + 0.01; J.frame();
    eq(J.jumping(), false, 'landed'); near(entPos.h, box, 'on the box');
end);

test('a push up on the way up (rising ground, a step) is ridden: the jump goes on from there', function ()
    reset(); clock = 52;
    J.press();
    entPos.h = H - 0.2;                           -- before the first frame the game stepped it up
    clock = 52.01; J.frame();
    eq(J.jumping(), true, 'still jumping');
    near(entPos.h, H - 0.2 - J.arc(0.01), 'the arc from the step');
    clock = 52 + J.RISE; J.frame();
    near(entPos.h, H - 0.2 - J.HEIGHT, 'top above the step');
    clock = 52 + 2 * J.RISE + 0.01; J.frame();
    eq(J.jumping(), false, 'landed'); near(entPos.h, H - 0.2, 'on the step');
end);

test('a push up bigger than RIDE on the way up is a landing', function ()
    reset(); clock = 54;
    J.press();
    clock = 54.1; J.frame();
    entPos.h = entPos.h - J.RIDE - 0.1;           -- more than RIDE above the arc
    clock = 54.12; J.frame();
    eq(J.jumping(), false, 'landed');
end);

test("the map's ground off by a constant (above the real ground) doesn't end the jump", function ()
    reset(); clock = 56;
    groundAt = function () return H - 0.6; end     -- the map 0.6 above where the character stands
    J.press();
    clock = 56.02; J.frame();
    eq(J.jumping(), true, 'not ended at once');
    clock = 56 + J.RISE; J.frame();
    near(entPos.h, H - J.HEIGHT, 'full height');
    clock = 56 + 2 * J.RISE + 0.01; J.frame();
    eq(J.jumping(), false, 'landed'); near(entPos.h, H, 'where it began');
    groundAt = nil;
end);

-- The game's fall test, stood in for: a floor at floorAt(x) (up is smaller); a fall from fh to th meets it
-- if it lies between them.
local function gameFloor(floorAt)
    J.landTest = function (fx, fh, fy, tx, th, ty)
        local f = floorAt(tx);
        if f == nil then return nil; end
        if f >= math.min(fh, th) - 1e-6 and f <= math.max(fh, th) + 1e-6 then return f; end
        return nil;
    end
end
local function noGameFloor() J.landTest = function () return false; end end
noGameFloor();

test("with the game's fall test, a jump lands on the floor it finds (a rock top above the start)", function ()
    reset(); clock = 90;
    gameFloor(function (x) return x > X + 1 and H - 0.8 or H; end);   -- a rock 0.8 high ahead
    J.press();
    clock = 90 + J.RISE; J.frame();            -- the top, 1.5 up
    entPos.x = X + 2;                          -- over the rock
    clock = 90 + J.RISE * 1.6; J.frame();
    eq(J.jumping(), true, 'still above it');
    clock = 90 + J.RISE * 1.9; J.frame();      -- the arc has gone through the rock top
    eq(J.jumping(), false, 'landed'); near(entPos.h, H - 0.8, 'on the rock top, not in it');
    noGameFloor();
end);

test("with the game's fall test, a jump off a ledge goes on down to the floor below", function ()
    reset(); clock = 100;
    gameFloor(function (x) return x > X + 1 and H + 3 or H; end);     -- 3 yalms lower past the edge
    J.press();
    entPos.x = X + 2;
    clock = 100 + 2 * J.RISE + 0.01; J.frame();
    eq(J.jumping(), true, 'past the start height, still falling');
    local t = 100 + 2 * J.RISE;
    for _ = 1, 100 do
        t = t + 0.02; clock = t; J.frame();
        if not J.jumping() then break; end
    end
    eq(J.jumping(), false, 'landed'); near(entPos.h, H + 3, 'on the lower floor');
    noGameFloor();
end);

test("with the game's fall test and no floor at all, the jump lets go FALL_MAX below the start", function ()
    reset(); clock = 110;
    gameFloor(function (x) if x > X + 1 then return nil; end return H; end);   -- nothing past the edge
    J.press();
    entPos.x = X + 2;
    local t = 110;
    for _ = 1, 400 do
        t = t + 0.02; clock = t; J.frame();
        if not J.jumping() then break; end
    end
    eq(J.jumping(), false, 'let go');
    eq(entPos.h > H + J.FALL_MAX - 1, true, "about FALL_MAX down: " .. entPos.h .. " " .. tostring(logged[#logged]));
    noGameFloor();
end);

test("standing still with the game's fall test, a jump comes back down onto the same floor", function ()
    reset(); clock = 120;
    gameFloor(function () return H; end);
    J.press();
    clock = 120 + J.RISE; J.frame();
    clock = 120 + 2 * J.RISE + 0.005; J.frame();
    eq(J.jumping(), false, 'landed'); near(entPos.h, H, 'where it began');
    noGameFloor();
end);

test('the /jump emote is on by default', function ()
    local mine = package.loaded['modules.jump.init'];
    package.loaded['modules.jump.init'] = nil;
    local ok, fresh = pcall(require, 'modules.jump.init');
    package.loaded['modules.jump.init'] = mine;
    P.unsafe = J.unsafe;   -- (the fresh copy set its own)
    eq(ok, true, 'loads');
    eq(fresh.EMOTE, true, 'on');
end);

test('the /jump emote, when on, plays with the same arc; lead holds it back', function ()
    local sent = {};
    local cmd = J.command;
    J.command = function (c) sent[#sent + 1] = c; end
    J.configure({ emote_anim = true }); J.tune('reset');
    reset(); clock = 130;
    J.press();
    eq(sent[1], '/jump motion', 'emote asked for');
    clock = 130 + J.RISE; J.frame();
    near(entPos.h, H - J.HEIGHT, 'top at HEIGHT, as without it');
    clock = 130 + 2 * J.RISE + 0.01; J.frame();
    eq(J.jumping(), false, 'landed');
    -- running
    reset(); clock = 132;
    entPos.x = X + 0.3;
    J.press();
    eq(#sent, 2, 'emote while running too');
    clock = 132 + 2 * J.RISE + 0.01; J.frame();
    -- lead: the arc starts later
    J.tune('lead', '0.2');
    reset(); clock = 134;
    J.press();
    clock = 134.1; J.frame();
    near(entPos.h, H, 'still on the ground during the wind-up');
    clock = 134.2 + J.RISE; J.frame();
    near(entPos.h, H - J.HEIGHT, 'top RISE after the wind-up');
    clock = 134.2 + 2 * J.RISE + 0.01; J.frame();
    J.tune('reset'); J.configure({ emote_anim = false });
    reset(); clock = 137;
    J.press();
    eq(#sent, 3, 'no emote when off');
    clock = 137 + 2 * J.RISE + 0.01; J.frame();
    J.command = cmd;
end);

-- the probe's flatten, stood in for: calls counted
local flatCalls, unflatCalls = 0, 0;
local zoneNow, flatN, flatOk = 100, 0, false;
local realFlatten = { P.flattenStart, P.flattening, P.unflatten, P.zone, P.flatCount, P.flatIntact, P.readU32 };
local nameAt = 0x206C6469;   -- 'idl '
P.flattenStart = function () flatCalls = flatCalls + 1; return true; end
P.flattening = function () return false; end
P.unflatten = function () unflatCalls = unflatCalls + 1; return 3; end
P.zone = function () return zoneNow; end
P.flatCount = function () return flatN; end
P.flatIntact = function () return flatOk; end
P.readU32 = function (a) return a == actor + 0x7D8 and nameAt or 0; end

test('the emote turned on takes the lift out of the jump motions; turned off puts them back', function ()
    flatCalls, unflatCalls = 0, 0;
    J.configure({ emote_anim = true });
    eq(flatCalls, 1, 'flattened');
    J.configure({ emote_anim = true });
    eq(flatCalls, 1, 'not again for the same setting');
    J.configure({ emote_anim = false });
    eq(unflatCalls, 1, 'put back');
    clock = 600; J.frame();
    eq(flatCalls, 1, 'off: never flattened');
end);

test('a zone change, or a changed motion gone, flattens again; checked once a second', function ()
    flatCalls = 0; zoneNow = 100; flatN, flatOk = 2, true;
    clock = 610;
    J.configure({ emote_anim = true });
    eq(flatCalls, 1, 'on');
    clock = 612; J.frame();
    eq(flatCalls, 1, 'same zone, still flat');
    zoneNow = 101;
    clock = 612.5; J.frame();
    eq(flatCalls, 1, 'not checked within a second');
    clock = 613.1; J.frame();
    eq(flatCalls, 2, 'new zone');
    flatOk = false;
    clock = 614.2; J.frame();
    eq(flatCalls, 3, 'a changed motion gone');
    flatN = 0;
    clock = 615.3; J.frame();
    eq(flatCalls, 3, 'none changed (none found): wait for a zone or a lift');
    J.configure({ emote_anim = false });
end);

test('a jump whose emote still lifts the body flattens again; the motion played is logged', function ()
    local cmd = J.command;
    J.command = function () end
    flatCalls = 0; zoneNow = 100; flatN, flatOk = 1, true;
    reset(); clock = 620;
    J.configure({ emote_anim = true });
    eq(flatCalls, 1, 'on');
    mem[actor + 0x7F0] = -0.91;
    nameAt = 0x206C6469;
    J.press();
    nameAt = 0x20706D6A;                      -- 'jmp '
    clock = 620.1; J.frame();
    local seen = false;
    for _, l in ipairs(logged) do if l:find("motion 'jmp '") then seen = true; end end
    eq(seen, true, 'the motion change logged');
    eq(flatCalls, 1, 'no lift yet');
    mem[actor + 0x7F0] = -0.91 - 1.2;         -- the body 1.2 up: still lifted
    clock = 620.2; J.frame();
    eq(flatCalls, 2, 'flattened again');
    mem[actor + 0x7F0] = -0.91 - 1.3;
    clock = 620.25; J.frame();
    eq(flatCalls, 2, 'once a jump');
    clock = 620 + 2 * J.RISE + 0.01; J.frame();
    eq(J.jumping(), false, 'landed as usual');
    nameAt = 0x206C6469;
    J.configure({ emote_anim = false });
    J.command = cmd;
end);

test('a jump ended in the air by a push from the game is settled onto the floor below', function ()
    reset(); clock = 140;
    gameFloor(function () return H; end);
    J.press();
    clock = 140 + J.RISE * 0.5; J.frame();      -- going up
    clock = 140 + J.RISE * 1.3; J.frame();      -- coming down, about a yalm up
    entPos.h = entPos.h - 0.3;                  -- the game pushes it up, in the air
    clock = clock + 0.01; J.frame();
    eq(J.jumping(), false, 'ended');
    near(entPos.h, H, "settled on the floor, not left floating");
    noGameFloor();
end);

test("saved settings never change the jump's shape; jumptest tune does, until reset", function ()
    local s = setmetatable({ height = 2, rise = 0.4, land = 'game', lead = 0.5 },
        { __index = function () return function () end; end });
    J.configure(s);
    eq(J.HEIGHT, 1.5, 'height'); eq(J.RISE, 0.35, 'rise'); eq(J.LAND, 'arc', 'land'); eq(J.LEAD, 0, 'lead');
    J.tune('height', '2'); J.tune('time', '0.4'); J.tune('land', 'game'); J.tune('lead', '0.5');
    eq(J.HEIGHT, 2, 'tuned height'); eq(J.RISE, 0.4, 'tuned rise'); eq(J.LAND, 'game', 'tuned land'); eq(J.LEAD, 0.5);
    J.tune('land', 'sideways'); J.tune('height', '99');
    eq(J.LAND, 'game', 'bad land kept'); eq(J.HEIGHT, 2, 'out of range kept');
    eq(J.tune():find('tuned until a reload') ~= nil, true, 'says it is tuned');
    J.tune('reset');
    eq(J.HEIGHT, 1.5); eq(J.RISE, 0.35); eq(J.LAND, 'arc'); eq(J.LEAD, 0);
    eq(J.tune():find('as designed') ~= nil, true, 'says it is as designed');
end);

test("land 'game': moving at the top lets go there; standing still comes down the arc", function ()
    J.tune('land', 'game');
    reset(); clock = 30;
    J.press();
    clock = 30.34; J.frame();                -- nearly at the top
    local top = entPos.h;
    near(top, H - J.arc(0.34), 'rising');
    entPos.x = X + 0.5;                      -- running
    clock = 30.36; J.frame();
    eq(J.jumping(), false, 'let go at the top');
    near(entPos.h, top, 'left where it was, for the game to drop');
    -- standing still: the arc all the way
    reset(); clock = 40;
    J.press();
    clock = 40 + 0.36; J.frame();
    eq(J.jumping(), true, 'still in the air');
    clock = 40 + 0.71; J.frame();
    near(entPos.h, H, 'down'); eq(J.jumping(), false, 'landed');
    J.tune('reset');
end);

test('ground rising above the arc ends the jump on it', function ()
    reset(); clock = 60;
    groundAt = function (x) return x > X + 1 and H - 1.2 or H; end   -- a 1.2-yalm rise ahead
    J.press();
    clock = 60.2; J.frame();
    entPos.x = X + 2;                         -- ran onto the rise
    clock = 60 + J.RISE * 1.7; J.frame();     -- coming down: the arc is below the rise by now
    eq(J.jumping(), false, 'landed'); near(entPos.h, H - 1.2, 'on the rise, not inside it');
    groundAt = nil;
end);

test("ground ahead higher than the arc has reached (a ledge) doesn't put the character up on it", function ()
    reset(); clock = 62;
    groundAt = function (x) return x > X + 1 and H - 1.4 or H; end   -- a 1.4-yalm ledge just ahead
    J.press();
    clock = 62.03; J.frame();                 -- only a little way up
    entPos.x = X + 1.5;                       -- pressed into the ledge
    clock = 62.06; J.frame();
    eq(J.jumping(), true, 'still jumping'); near(entPos.h, H - J.arc(0.06), 'on the arc, not on the ledge');
    clock = 62 + 2 * J.RISE + 0.01; J.frame();
    eq(J.jumping(), false, 'landed'); near(entPos.h, H, 'back where it began');
    groundAt = nil;
end);

test("a jump begun off the map's ground (a box, or the map is off there) doesn't use it", function ()
    reset(); clock = 64;
    groundAt = function (x) return x > X + 1 and H + 0.2 or H + 1; end   -- 1 yalm under the start, rising 0.8 ahead
    J.press();
    clock = 64.2; J.frame();
    entPos.x = X + 2;
    clock = 64 + J.RISE * 1.7; J.frame();
    eq(J.jumping(), true, 'not landed on the map rise');
    groundAt = nil;
    clock = 64 + 2 * J.RISE + 0.01; J.frame();
end);

test('never below the start: lower map ground (maybe under a rock) is left to the game', function ()
    reset(); clock = 70;
    groundAt = function (x) return x > X + 1 and H + 4 or H; end    -- the map's ground 4 yalms lower ahead
    J.press();
    entPos.x = X + 2;
    clock = 70 + 2 * J.RISE + 0.01; J.frame();
    eq(J.jumping(), false, 'landed'); near(entPos.h, H, 'at the start height');
    groundAt = nil;
end);

test('on a rock (the map ground under it) the arc ends where it began', function ()
    reset(); clock = 80;
    groundAt = function () return H + 2; end    -- the map's ground is 2 yalms under the box top
    J.press();
    clock = 80 + 2 * J.RISE + 0.01; J.frame();
    eq(J.jumping(), false, 'landed'); near(entPos.h, H, 'back on the box, not through it');
    groundAt = nil;
end);

test('moving, copies a tick behind are written too', function ()
    reset();
    mem[actor + 0x5C4], mem[actor + 0x5C8], mem[actor + 0x5CC] = X - 0.3, H + 0.05, Y + 0.2;   -- lagging
    mem[actor + 0x9C8], mem[actor + 0x9CC], mem[actor + 0x9D0] = X + 40, H, Y;                -- someone else's
    local r = P.locate();
    local has = {};
    for _, o in ipairs(r.actorOffs) do has[o] = true; end
    eq(has[0x5C8], true, 'lagging copy'); eq(has[0x9CC], nil, 'far one left alone');
    eq(has[0x038] and has[0xA78], true, 'exact ones');
end);

test('navfloor reads a navmesh and finds the ground', function ()
    local N = require('lib.navfloor');
    -- one tile, one triangle: (0,2,0) (10,2,0) (0,2,-10) in Detour axes = game height -2 over x 0..10, y 0..10
    local function i32(v) return string.char(bit.band(v, 255), bit.band(bit.rshift(v, 8), 255), bit.band(bit.rshift(v, 16), 255), bit.band(bit.rshift(v, 24), 255)); end
    local f = require('ffi');
    local function f32(v) local b = f.new('float[1]', v); return f.string(b, 4); end
    local function u16(v) return string.char(bit.band(v, 255), bit.rshift(v, 8)); end
    local hdr = i32(0) .. i32(7) .. i32(0) .. i32(0) .. i32(0) .. i32(0) .. i32(1) .. i32(3) .. string.rep('\0', 100 - 32);
    local verts = f32(0) .. f32(2) .. f32(0) .. f32(10) .. f32(2) .. f32(0) .. f32(0) .. f32(2) .. f32(-10);
    local poly = i32(0) .. u16(0) .. u16(1) .. u16(2) .. string.rep('\0', 6) .. string.rep('\0', 12) .. u16(0) .. string.char(3, 0);
    local tile = hdr .. verts .. poly;
    local data = 'TESM' .. i32(1) .. i32(1) .. string.rep('\0', 28) .. i32(1) .. i32(#tile) .. tile;
    local mesh = assert(N.parse(data));
    eq(mesh.tris, 1, 'one triangle');
    near(N.ground(mesh, 2, 2, -2, 1), -2, 'ground under');
    eq(N.ground(mesh, 20, 2, -2, 1), nil, 'none outside');
    eq(N.ground(mesh, 2, 2, 5, 1), nil, 'too far above the feet: a roof');
    eq(N.fileNames(230, "Southern San d'Oria")[1], 'Southern_San_dOria.nav', 'name');
    eq(N.parse('nope'), nil, 'not a navmesh');
end);

test('the world check: own PC and launcher co-op visits yes, anything else no', function ()
    eq(W.serverIn('x --server 10.0.0.5 --user a'), '10.0.0.5', 'spaced');
    eq(W.serverIn('x --server=Host.Example --user a'), 'host.example', 'with = (case ignored)');
    eq(W.serverIn('x --server "100.64.1.2" --user a'), '100.64.1.2', 'quoted');
    eq(W.serverIn('pol.exe'), nil, 'none');
    eq(W.isLoopback('127.0.0.1'), true, '127'); eq(W.isLoopback('LOCALHOST'), true, 'localhost');
    eq(W.isLoopback('[::1]'), true, '::1'); eq(W.isLoopback('128.0.0.1'), false, 'not 127');
    local boot = '[ashita.boot]\r\nfile = .\\bootloader\\xiloader.exe\r\ncommand = --server 100.64.1.2 --user g --pass p\r\n';
    inWorld(OWN_LINE);
    eq(W.check(), true, 'own world');
    inWorld('pol.exe --server 100.64.1.2 --user g --pass p', boot);
    eq(W.check(), true, 'a co-op visit the launcher set up');
    inWorld('pol.exe --server 100.64.1.2 --user g --pass p', nil);
    eq(W.check(), false, 'another server, no co-op visit');
    inWorld('pol.exe --server play.horizonxi.com --user g --pass p', boot);
    eq(W.check(), false, 'another server than the visit');
    inWorld('pol.exe', boot);
    local ok, why = W.check();
    eq(ok, false, 'no --server: the live game'); eq(why:find('--server', 1, true) ~= nil, true, 'says why');
    inWorld(OWN_LINE);
end);

test('off an XI: Forever Offline world: no jump (said once), no flatten, no jumptest writes', function ()
    local said, sent = {}, {};
    local cmd = J.command;
    J.say = function (m) said[#said + 1] = m; end
    J.command = function (c) sent[#sent + 1] = c; end
    inWorld('pol.exe');
    reset(); clock = 700;
    local ok, why = J.press();
    eq(ok, false, 'no jump'); eq(why, 'not an XI: Forever Offline world', 'why');
    eq(J.jumping(), false, 'not in the air');
    eq(J.press(), false, 'still no jump');
    eq(#said, 1, 'said once'); eq(said[1]:find('Jump disabled. Unsupported on this server.', 1, true) ~= nil, true, 'what was said');
    flatCalls = 0;
    J.configure({ emote_anim = true });
    eq(flatCalls, 0, 'no flatten'); eq(#sent, 0, 'no emote');
    clock = 705; J.frame();
    eq(flatCalls, 0, 'nor later');
    eq(P.command({ '/xihq', 'jumptest', 'lift', '1', '1' }):find('not here', 1, true) ~= nil, true, 'lift refused');
    near(entPos.h, H, 'height untouched');
    eq(P.command({ '/xihq', 'jumptest', 'flatten' }):find('not here', 1, true) ~= nil, true, 'flatten refused');
    eq(P.command({ '/xihq', 'jumptest', 'unflatten' }):find('put back', 1, true) ~= nil, true, 'putting back still works');
    inWorld(OWN_LINE);
    J.configure({ emote_anim = false });
    J.unload();
    J.say, J.command = function () end, cmd;
end);

test('XIHQ off: a jump in the air is put down, Space does nothing, the jump motions go back; on again flattens them', function ()
    local cmd, land = J.command, J.landTest;
    J.command = function () end
    gameFloor(function () return H; end);            -- the floor at the start's height
    flatCalls, unflatCalls = 0, 0; zoneNow = 100; flatN, flatOk = 1, true;
    reset(); clock = 800;
    J.configure({ emote_anim = true });
    eq(flatCalls, 1, 'flattened (emote on)');
    eq(J.press(), true, 'jumped');
    clock = 800 + J.RISE * 0.5; J.frame();
    eq(entPos.h < H - 0.5, true, 'in the air (up is smaller)');
    J.setOn(false);
    eq(J.jumping(), false, 'not jumping'); near(entPos.h, H, 'put down on the floor');
    eq(unflatCalls, 1, 'the jump motions put back');
    local ok, why = J.press();
    eq(ok, false, 'Space does nothing'); eq(why, 'XIHQ off', 'why');
    entPos.h = H - 0.3;                              -- the game moves the character about: left alone
    clock = 805; J.frame();
    near(entPos.h, H - 0.3, 'nothing written');
    eq(flatCalls, 1, 'not flattened while off');
    J.configure({ emote_anim = false }); J.configure({ emote_anim = true });
    eq(flatCalls, 1, 'the emote turned on while off: still not flattened');
    J.setOn(true);
    eq(flatCalls, 2, 'on again: flattened again');
    reset();
    eq(J.press(), true, 'jumps again');
    clock = 805 + 2 * J.RISE + 0.01; J.frame();
    J.configure({ emote_anim = false });
    J.command, J.landTest = cmd, land;
end);

test('XIHQ off with no fall test to ask: a jump in the air goes back to the height it jumped from', function ()
    noGameFloor();
    reset(); clock = 900;
    J.press();
    clock = 900 + J.RISE; J.frame();
    J.setOn(false);
    near(entPos.h, H, 'back where it began');
    J.setOn(true);
    eq(J.jumping(), false, 'not jumping');
end);

test('no jump in a Mog House, and the fall test is never called there', function ()
    reset(); clock = 50;
    local asked = 0;
    local was = J.landTest;
    J.landTest = function () asked = asked + 1; return nil; end
    zoneState.mog = true;
    local ok, why = J.press();
    eq(ok, false, 'no jump'); eq(why, 'in a Mog House', 'why'); eq(asked, 0, 'fall test not asked');
    eq(J.jumping(), false, 'not jumping');
    -- the probe refuses too, whoever asks
    local fn, pwhy = P.fallTest();
    eq(fn, nil, 'probe fall test refused'); eq(pwhy, 'in a Mog House', 'probe why');
    eq(P.walkTest(), nil, 'probe walk test refused');
    zoneState.mog = false;
    J.landTest = was;
end);

test('no jump between zones; a jump under way ends as the zone goes', function ()
    reset(); clock = 60;
    zoneState.inZoning = true;
    eq(J.press(), false, 'no jump while zoning');
    zoneState.inZoning = false;
    eq(J.press(), true, 'jumps in the zone');
    zoneState.inZoning = true;
    local h = entPos.h;
    clock = 60 + J.RISE; J.frame();
    eq(J.jumping(), false, 'ended'); near(entPos.h, h, 'nothing written');
    zoneState.inZoning = false;
end);

test('loaded in a Mog House (no zone-in seen): one that looks like it stops the jump', function ()
    reset(); clock = 70;
    zoneState.zone = nil;
    local was = J.mogLike;
    J.mogLike = function () return true; end
    local ok, why = J.press();
    eq(ok, false, 'no jump'); eq(why:find('Mog House') ~= nil, true, 'why');
    J.mogLike = function () error('no entity'); end
    eq(J.press(), false, 'unknown: no jump');
    J.mogLike = function () return false; end
    eq(J.press(), true, 'a town: jumps');
    clock = 70 + 3 * J.RISE; J.frame(); J.frame();
    J.mogLike = was;
    zoneState.zone = 234;
end);

test('mogLike: a Moogle near and hardly anyone else', function ()
    local names = { [5] = 'Me', [10] = 'Moogle' };
    local pos = { [5] = { 0, 0 }, [10] = { 3, 2 } };
    local was = P.entity;
    P.entity = function () return {
        GetRenderFlags0 = function (_, i) return names[i] and 0x200 or 0; end,
        GetName = function (_, i) return names[i]; end,
        GetLocalPositionX = function (_, i) return (pos[i] or { 0, 0 })[1]; end,
        GetLocalPositionY = function (_, i) return (pos[i] or { 0, 0 })[2]; end,
    }; end
    eq(J.mogLike(), true, 'the room');
    for i = 20, 30 do names[i] = 'Guard ' .. i; pos[i] = { i, 0 }; end
    eq(J.mogLike(), false, 'a town with a Moogle');
    P.entity = was;
end);

test('first jumps after a load: none until it has settled, nor while nobody is loaded about', function ()
    reset(); clock = 80;
    local wasZ = J.zoning;
    local z = { zone = 234, mog = false, zoning = function () return false; end, arrivedAt = 79.5,
        clock = function () return clock; end };
    J.zoning = function () return z; end
    local ok, why = J.press();
    eq(ok, false, 'just arrived: no jump'); eq(why, 'just arrived');
    clock = 79.5 + J.SETTLE_AFTER + 0.1;
    eq(J.press(), true, 'settled: jumps');
    clock = clock + 3 * J.RISE; J.frame(); J.frame();
    -- XIHQ loaded mid-session (no zone-in): nobody about yet is not known, so no jump
    z.zone, z.arrivedAt = nil, nil;
    local wasM = J.mogLike;
    J.mogLike = function () return nil; end
    ok, why = J.press();
    eq(ok, false, 'nobody about yet'); eq(why:find('not known') ~= nil, true, why);
    clock = clock + J.UNKNOWN_FOR - 1;
    eq(J.press(), false, 'still not known');
    clock = clock + 1.5;
    eq(J.press(), true, 'nobody about for long enough (an empty field): jumps');
    clock = clock + 3 * J.RISE; J.frame(); J.frame();
    J.mogLike = function () return false; end   -- (someone about: the wait starts again next time)
    eq(J.press(), true); clock = clock + 3 * J.RISE; J.frame(); J.frame();
    J.mogLike = function () return nil; end
    eq(J.press(), false, 'nobody about again: a new wait');
    -- a zone with no Mog House: no look round needed
    z.hasMogHouse = function () return false; end
    z.currentZone = function () return 128; end
    eq(J.press(), true, 'no Mog House in this zone: jumps');
    clock = clock + 3 * J.RISE; J.frame(); J.frame();
    J.mogLike, J.zoning = wasM, wasZ;
end);

test('mogLike: nobody loaded about yet is not known', function ()
    local was = P.entity;
    P.entity = function () return {
        GetRenderFlags0 = function (_, i) return i == 5 and 0x200 or 0; end,
        GetName = function (_, i) return i == 5 and 'Me' or ''; end,
        GetLocalPositionX = function () return 0; end, GetLocalPositionY = function () return 0; end,
    }; end
    eq(J.mogLike(), nil, 'only you');
    P.entity = was;
end);

test('no jump while busy', function ()
    reset();
    J.busy = function () return true; end
    eq(J.press(), false, 'busy');
    J.busy = function () return false; end
end);

P.flattenStart, P.flattening, P.unflatten, P.zone, P.flatCount, P.flatIntact, P.readU32 = (table.unpack or unpack)(realFlatten, 1, 7);

test('commands answer', function ()
    reset();
    eq(type(P.command({ '/xihq', 'jumptest' })), 'string', 'find');
    eq(P.command({ '/xihq', 'jumptest', 'drop' }), 'nothing to put back', 'drop');
    eq(P.command({ '/xihq', 'jumptest', 'what' }):find('Usage') ~= nil, true, 'usage');
end);

return results;
