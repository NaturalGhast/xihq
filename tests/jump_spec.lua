-- Tests for the jump research probe (/xifui jumptest): finding where the height is kept, lift and hold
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
    eq(P.command({ '/xifui', 'jumptest', 'ground' }), 'no FFXiMain', 'no module');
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
    eq(P.command({ '/xifui', 'jumptest', 'bones' }):find('stand still') ~= nil, true, 'asked');
    eq(P.command({ '/xifui', 'jumptest', 'bones' }), 'already watching', 'once');
    P.event('begin');                                  -- starts: plays the emote
    eq(sent[1], '/jump motion', 'emote played');
    clock = 201; P.event('begin');                     -- still watching
    eq(#said, 0, 'not reported yet');
    clock = 200 + P.BONES_TIME + 0.1; P.event('begin');
    eq(said[1] and said[1]:find('candidates') ~= nil, true, 'reported: ' .. tostring(said[1]));
    eq(P.command({ '/xifui', 'jumptest', 'bones' }):find('stand still') ~= nil, true, 'free for another run');
    P.event('begin'); clock = 203 + P.BONES_TIME; P.event('begin');
    P.say, P.gameCommand = say, gc;
end);

test('jumptest hop live: the emote, its live lift taken off the position each frame, height back at the end', function ()
    reset(); clock = 300;
    local said, sent = {}, {};
    local say, gc = P.say, P.gameCommand;
    P.say = function (m) said[#said + 1] = m; end
    P.gameCommand = function (c) sent[#sent + 1] = c; end
    eq(P.command({ '/xifui', 'jumptest', 'hop', '123' }):find('must be') ~= nil, true, 'only the four found');
    mem[actor + 0x7F0] = -0.91;
    eq(P.command({ '/xifui', 'jumptest', 'hop', 'live' }):find('model%+0x7F0') ~= nil, true, 'asked');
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
    eq(P.command({ '/xifui', 'jumptest', 'hop', 'zz' }):find('takes off, live') ~= nil, true, 'unknown word refused');
    mem[actor + 0x7F0] = -0.91;
    eq(P.command({ '/xifui', 'jumptest', 'hop' }):find('recorded lift') ~= nil, true, 'asked');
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
    eq(P.command({ '/xifui', 'jumptest', 'motion' }):find('stand still') ~= nil, true, 'asked');
    eq(P.command({ '/xifui', 'jumptest', 'motion' }), 'already running', 'one at a time');
    P.event('begin');
    eq(said[1], 'motion: the model is not readable', 'the stand-in model is not real memory');
    eq(#sent, 0, 'no emote without a look first');
    eq(P.command({ '/xifui', 'jumptest', 'motion' }):find('stand still') ~= nil, true, 'free again');
    P.event('begin');
    P.say, P.gameCommand = say, gc;
end);

test('jumptest players: a model it cannot read is said, not read', function ()
    reset(); clock = 510;
    local said, sent = {}, {};
    local say, gc = P.say, P.gameCommand;
    P.say = function (m) said[#said + 1] = m; end
    P.gameCommand = function (c) sent[#sent + 1] = c; end
    eq(P.command({ '/xifui', 'jumptest', 'players' }):find('stand still') ~= nil, true, 'asked');
    eq(P.command({ '/xifui', 'jumptest', 'players' }), 'already running', 'one at a time');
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
    local msg = P.command({ '/xifui', 'jumptest', 'goto', '14.5', '-65.9', '-2.6' });
    eq(msg:find('moved') ~= nil, true, 'answer');
    near(entPos.x, 14.5, 'x'); near(entPos.y, -65.9, 'y'); near(entPos.h, -2.6, 'h');
    for _, base in ipairs({ 0x1004, actor + 0x34, actor + 0xA74 }) do
        near(mem[base], 14.5, 'copy x'); near(mem[base + 4], -2.6, 'copy h'); near(mem[base + 8], -65.9, 'copy y');
    end
    eq(mem[actor + 0x200], H, 'lone value left alone'); eq(mem[actor + 0x48], H, 'yaw left alone');
    eq(P.command({ '/xifui', 'jumptest', 'goto', '1' }):find('Usage') ~= nil, true, 'needs all three');
    P.entity = e;
end);

-- ---------------------------------------------------------------- the jump
local J = require('modules.jump.init');
J.now = function () return clock; end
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

test('the /jump emote, when on, plays with the same arc; lead holds it back; off by default', function ()
    local sent = {};
    local cmd = J.command;
    J.command = function (c) sent[#sent + 1] = c; end
    J.configure({ emote_anim = true, lead = 0 });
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
    J.configure({ lead = 0.2 });
    reset(); clock = 134;
    J.press();
    clock = 134.1; J.frame();
    near(entPos.h, H, 'still on the ground during the wind-up');
    clock = 134.2 + J.RISE; J.frame();
    near(entPos.h, H - J.HEIGHT, 'top RISE after the wind-up');
    clock = 134.2 + 2 * J.RISE + 0.01; J.frame();
    J.configure({ lead = 0, emote_anim = false });
    reset(); clock = 137;
    J.press();
    eq(#sent, 3, 'no emote when off');
    clock = 137 + 2 * J.RISE + 0.01; J.frame();
    J.command = cmd;
end);

local hop = require('modules.jump.hop');

test("the emote's hop is held in place: the arc less the recorded lift, on to its end after landing", function ()
    local sent = {};
    local cmd = J.command;
    J.command = function (c) sent[#sent + 1] = c; end
    J.configure({ emote_anim = true, lead = 0 });
    reset(); clock = 150;
    gameFloor(function () return H; end);
    mem[actor + hop.OFF] = -0.91;
    J.press();
    eq(sent[1], '/jump motion', 'emote asked for');
    clock = 150.03; J.frame();
    near(entPos.h, H - J.arc(0.03), 'before the animation moves: the arc alone');
    eq(J.sink(), 0, 'nothing for the camera');
    mem[actor + hop.OFF] = -0.91 - 0.05;               -- the animation starts
    clock = 150.06; J.frame();
    local s = -hop.lift(hop.LEAD);
    near(entPos.h, H - J.arc(0.06) + s, 'onset: the arc, sunk by the curve LEAD ahead');
    near(J.sink(), s, 'the camera told');
    mem[actor + hop.OFF] = -0.91 - 1.5;
    clock = 150.06 + 0.364 - hop.LEAD; J.frame();
    near(entPos.h, H - J.arc(clock - 150) + 1.571, 'the hop at its top: 1.571 below the arc');
    eq(J.jumping(), true, 'the sink is no landing');
    mem[actor + hop.OFF] = -0.91 - 0.1;
    clock = 150 + 2 * J.RISE + 0.005; J.frame();
    eq(J.jumping(), false, 'landed');
    near(entPos.h, H - hop.lift(clock - 150.06 + hop.LEAD), 'on the floor, the rest of the hop still held');
    mem[actor + hop.OFF] = -0.91;
    clock = 150.06 + hop.END; J.frame();
    near(entPos.h, H, 'the hop over: on the floor'); eq(J.sink(), 0, 'camera back');
    J.configure({ emote_anim = false });
    J.command = cmd;
    noGameFloor();
end);

test("the emote's hold lets go when the animation stops or the character moves", function ()
    local cmd = J.command;
    J.command = function () end
    J.configure({ emote_anim = true, lead = 0 });
    -- the animation stops mid-hop
    reset(); clock = 160;
    gameFloor(function () return H; end);
    mem[actor + hop.OFF] = -0.91;
    J.press();
    mem[actor + hop.OFF] = -0.91 - 0.05;
    clock = 160.05; J.frame();
    mem[actor + hop.OFF] = -0.91 - 1.5;
    clock = 160.30; J.frame();
    eq(J.sink() > 0.8, true, 'held');
    mem[actor + hop.OFF] = -0.91;                       -- stopped: the body back down
    clock = 160.32; J.frame();
    near(entPos.h, H - J.arc(0.32), 'the arc alone'); eq(J.sink(), 0, 'let go');
    clock = 160 + 2 * J.RISE + 0.01; J.frame();
    eq(J.jumping(), false, 'landed as usual'); near(entPos.h, H, 'on the floor');
    -- set off running mid-hop: the game's height that frame came from the sunk spot, not a landing
    reset(); clock = 170;
    mem[actor + hop.OFF] = -0.91;
    J.press();
    mem[actor + hop.OFF] = -0.91 - 0.05;
    clock = 170.05; J.frame();
    mem[actor + hop.OFF] = -0.91 - 1.5;
    clock = 170.30; J.frame();
    entPos.x = X + 0.2; entPos.h = H;                   -- moving, and the game put it back on the ground
    clock = 170.32; J.frame();
    eq(J.jumping(), true, 'the jump goes on');
    near(entPos.h, H - J.arc(0.32), 'along the arc, no sink'); eq(J.sink(), 0, 'let go');
    clock = 170 + 2 * J.RISE + 0.01; J.frame();
    eq(J.jumping(), false, 'landed');
    -- the emote never starts (as when running): nothing held
    reset(); clock = 180;
    mem[actor + hop.OFF] = -0.91;
    J.press();
    clock = 180 + J.HOLD_WAIT + 0.01; J.frame();
    eq(J.sink(), 0, 'given up');
    clock = 180 + 2 * J.RISE + 0.01; J.frame();
    near(entPos.h, H, 'down as usual');
    J.configure({ emote_anim = false });
    J.command = cmd;
    noGameFloor();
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

test('settings change the jump; T-style tables read raw', function ()
    local s = setmetatable({ height = 2, rise = 0.4, land = 'game' }, { __index = function () return function () end; end });
    J.configure(s);
    eq(J.HEIGHT, 2, 'height'); eq(J.RISE, 0.4, 'rise'); eq(J.LAND, 'game', 'land');
    J.configure({ land = 'sideways' });
    eq(J.LAND, 'game', 'bad land kept');
end);

test("land 'game': moving at the top lets go there; standing still comes down the arc", function ()
    J.configure({ height = 1.5, rise = 0.35, land = 'game' });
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
    J.configure({ height = 1.5, rise = 0.35, land = 'arc' });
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

test('no jump while busy', function ()
    reset();
    J.busy = function () return true; end
    eq(J.press(), false, 'busy');
    J.busy = function () return false; end
end);

test('commands answer', function ()
    reset();
    eq(type(P.command({ '/xifui', 'jumptest' })), 'string', 'find');
    eq(P.command({ '/xifui', 'jumptest', 'drop' }), 'nothing to put back', 'drop');
    eq(P.command({ '/xifui', 'jumptest', 'what' }):find('Usage') ~= nil, true, 'usage');
end);

return results;
