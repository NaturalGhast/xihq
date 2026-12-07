-- Tests for the game's battle command menu (modules/ui/battlemenu): the game opens it as you engage; with
-- XIHQ on it is closed with an Esc, a few tries, waiting while XIHQ's own text has the keyboard. One you open
-- yourself, and everything in classic mode, is left alone. The game is a stand-in.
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
local bm = require('modules.ui.battlemenu');

-- a stand-in game: its menu, your status, the clock, Escs sent
local G;
local function reset()
    G = { now = 100, menu = '', engaged = false, on = true, front = true, busy = false, escs = 0, refuse = false,
        closes = true };
    bm.sys.now = function () return G.now; end
    bm.sys.menu = function () return G.menu; end
    bm.sys.engaged = function () return G.engaged; end
    bm.sys.on = function () return G.on; end
    bm.sys.front = function () return G.front; end
    bm.sys.busy = function () return G.busy; end
    bm.sys.esc = function ()
        if G.refuse then error('a XIHQ text box has the keyboard: no key sent', 0); end
        G.escs = G.escs + 1;
        if G.closes then G.menu = ''; end
    end
    bm.lastMenu, bm.wasEngaged, bm.engagedAt, bm.openedAt, bm.closing = '', false, nil, nil, nil;
end
local function frames(n) for _ = 1, n or 1 do bm.tick(); G.now = G.now + 0.05; end end

test('engaging: the battle menu the game opens with it is closed', function ()
    reset();
    frames(5);
    G.engaged = true; G.menu = 'playermo';   -- the same moment
    frames(1);
    eq(G.escs, 1, 'one Esc'); eq(G.menu, '', 'menu gone');
    frames(20);
    eq(G.escs, 1, 'no more');
    eq(bm.closing, nil, 'done');
end);

test('the menu a frame or two after the status (or before it): still the game\'s own', function ()
    reset();
    G.engaged = true; frames(3);
    G.menu = 'playermo'; frames(1);
    eq(G.escs, 1, 'menu after engaging');
    reset();
    G.menu = 'playermo'; frames(4);
    G.engaged = true; frames(1);
    eq(G.escs, 1, 'menu just before engaging');
end);

test('a command menu you open yourself, engaged or not, stays', function ()
    reset();
    G.menu = 'playermo'; frames(40);   -- opened, 2 s pass, then you engage from it
    G.engaged = true; frames(10);
    eq(G.escs, 0, 'opened by you, then Attack: left open');
    reset();
    G.engaged = true; frames(60);   -- engaged 3 s ago
    G.menu = 'playermo'; frames(10);
    eq(G.escs, 0, 'opened while fighting: yours');
end);

test('classic mode (XIHQ off): the game\'s menu as it is', function ()
    reset();
    G.on = false;
    G.engaged = true; G.menu = 'playermo';
    frames(20);
    eq(G.escs, 0, 'no Esc');
    eq(G.menu, 'playermo', 'still open');
end);

test('a menu that won\'t close: a few tries, then left be (no Esc storm)', function ()
    reset();
    G.closes = false;
    G.engaged = true; G.menu = 'playermo';
    frames(200);
    eq(G.escs, bm.TRIES, 'TRIES Escs, ' .. bm.RETRY .. ' s apart');
    eq(bm.closing, nil, 'given up');
end);

test('XIHQ\'s own text has the keyboard: the Esc waits (it would drop the text), then goes', function ()
    reset();
    G.refuse = true;
    G.engaged = true; G.menu = 'playermo';
    frames(40);
    eq(G.escs, 0, 'refused: none sent'); eq(G.menu, 'playermo', 'menu waits');
    G.refuse = false;
    frames(10);
    eq(G.escs, 1, 'sent once typing is done'); eq(G.menu, '', 'closed');
end);

test('not sent with the game in the background, or while the click-menu closer is at it', function ()
    reset();
    G.front = false;
    G.engaged = true; G.menu = 'playermo';
    frames(10);
    eq(G.escs, 0, 'background: no key to another window');
    G.front = true; frames(1);
    eq(G.escs, 1, 'in front again: closed');
    reset();
    G.busy = true;
    G.engaged = true; G.menu = 'playermo';
    frames(10);
    eq(G.escs, 0, 'the other closer has it');
end);

test('the menu closed by you first: no Esc after it', function ()
    reset();
    G.front = false;
    G.engaged = true; G.menu = 'playermo'; frames(2);
    G.menu = ''; G.front = true; frames(20);
    eq(G.escs, 0, 'nothing open: nothing sent');
end);

return results;
