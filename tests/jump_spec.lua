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
    eq(#code < 0x100, true, 'fits before the trigger');
    eq(code:byte(labels.pass + 1), 0x31, 'pass: xor eax, eax');
    eq(code:byte(labels.ill + 1), 0x81, 'ill: cmp');
    eq(code:byte(labels.ss + 1), 0x83, 'ss: cmp');
    -- the je to ILL sits right after the first compare
    local d = code:byte(0x11 + 1); eq(0x12 + d, labels.ill, 'je ill');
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
