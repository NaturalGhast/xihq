-- Tests for the game's command menu with XIHQ on (modules/ui/cmdmenu): whatever opens it (a click the game
-- took, engaging, an Enter) it is never drawn and is closed with an Esc, a few tries, waiting while XIHQ's own
-- text has the keyboard; an Enter that would open it is kept from the game. Classic mode leaves it all to the
-- game. The game is a stand-in.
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
local cm = require('modules.ui.cmdmenu');

-- a stand-in game: its focused menu, the clock, Escs sent
local G;
local function reset()
    G = { now = 100, menu = '', on = true, front = true, busy = false, escs = 0, refuse = false, closes = true, engaged = false };
    cm.sys.engaged = function () return G.engaged; end
    cm.sys.now = function () return G.now; end
    cm.sys.menu = function () return G.menu; end
    cm.sys.on = function () return G.on; end
    cm.sys.front = function () return G.front; end
    cm.sys.busy = function () return G.busy; end
    cm.sys.esc = function ()
        if G.refuse then error('a XIHQ text box has the keyboard: no key sent', 0); end
        G.escs = G.escs + 1;
        if G.closes then G.menu = ''; end
    end
    cm.closing, cm.leftBe = nil, nil;
end
local function frames(n) for _ = 1, n or 1 do cm.tick(); G.now = G.now + 0.05; end end

test('the command menu, however it opened (click on nothing, engaging, an Enter): closed at once', function ()
    reset();
    frames(5);
    G.menu = 'playermo';
    frames(1);
    eq(G.escs, 1, 'one Esc, the first frame'); eq(G.menu, '', 'menu gone');
    frames(20);
    eq(G.escs, 1, 'no more');
    -- open again later (the next engage): closed again
    G.menu = 'playermo'; frames(1);
    eq(G.escs, 2, 'every time');
end);

test('other game menus are not touched', function ()
    reset();
    for _, m in ipairs({ 'inline', 'comyn', 'equip', 'magic', 'query', 'shop' }) do
        G.menu = m; frames(10);
    end
    eq(G.escs, 0, 'no Esc');
end);

test('classic mode (XIHQ off): the game\'s menu as it is', function ()
    reset();
    G.on = false;
    G.menu = 'playermo';
    frames(20);
    eq(G.escs, 0, 'no Esc'); eq(G.menu, 'playermo', 'still open');
end);

-- In game: /attack on a hare out of sight, far off: the command menu came up in its fight form, the server never
-- took the attack up (not engaged), and Esc wouldn't close it (three Escs every 10 s; the player's Escs went to it).
test("a menu that won't close (an attack asked for, not taken up): a few tries, then left be for Esc to disengage", function ()
    reset();
    G.closes = false;
    G.menu = 'playermo';
    frames(100);   -- 5 s
    eq(G.escs, cm.TRIES, 'TRIES Escs, ' .. cm.RETRY .. ' s apart');
    eq(cm.battle(), true, 'its fight form: Esc disengages');
    frames(600);   -- 30 s
    eq(G.escs, cm.TRIES, 'no more: no Esc every 10 s');
    G.menu = ''; frames(1);   -- /attackoff closed it
    eq(cm.battle(), false); eq(cm.leftBe, nil, 'nothing left');
    G.closes = true;
    G.menu = 'playermo'; frames(1);
    eq(G.escs, cm.TRIES + 1, 'the next one closed as before');
end);

test('XIHQ\'s own text has the keyboard: the Esc waits (it would drop the text), then goes', function ()
    reset();
    G.refuse = true;
    G.menu = 'playermo';
    frames(40);
    eq(G.escs, 0, 'refused: none sent'); eq(G.menu, 'playermo', 'menu waits (not drawn)');
    G.refuse = false;
    frames(10);
    eq(G.escs, 1, 'sent once typing is done'); eq(G.menu, '', 'closed');
end);

test('not sent with the game in the background, or while the click-menu closer is at it', function ()
    reset();
    G.front = false;
    G.menu = 'playermo';
    frames(10);
    eq(G.escs, 0, 'background: no key to another window');
    G.front = true; frames(1);
    eq(G.escs, 1, 'in front again: closed');
    reset();
    G.busy = true;
    G.menu = 'playermo';
    frames(10);
    eq(G.escs, 0, 'the other closer has it');
end);

test('the menu closed by something else first: no Esc after it', function ()
    reset();
    G.front = false;
    G.menu = 'playermo'; frames(2);
    G.menu = ''; G.front = true; frames(20);
    eq(G.escs, 0, 'nothing open: nothing sent');
end);

test('Enter: with XIHQ on never the target\'s (talk, attack, a door, the command menu); a game menu\'s, an event\'s', function ()
    local menu, event = '', false;
    local function taken(on)
        return cm.enterTaken(on, function () return menu; end, function () return event; end);
    end
    eq(taken(true), true, 'no menu: kept (chat, or nothing), whatever is targeted');
    menu = 'playermo';
    eq(taken(true), true, 'on the (hidden) command menu: kept, no unseen choice');
    for _, m in ipairs({ 'comyn', 'query', 'equip', 'shop', 'inline' }) do
        menu = m;
        eq(taken(true), false, m .. ' has the focus: its Enter');
    end
    menu, event = '', true;
    eq(taken(true), false, 'an event: its Enter');
    event = false;
    eq(taken(false), false, 'classic mode: the game\'s');
    eq(cm.enterTaken(true, function () error('boom'); end, function () error('boom'); end), true,
        'its checks failing: kept');
end);

-- In game: engaged, the command menu (Switch Target ... Disengage) stays up all the fight and Esc doesn't close it:
-- three Escs every 10 s, and the player's own Escs went to it.
test('while you fight the command menu is left be: no Esc, and none after the fight', function ()
    reset();
    G.closes = false;
    G.engaged = true;
    G.menu = 'playermo';
    frames(400);
    eq(G.escs, 0, 'no Esc all the fight');
    eq(cm.battle(), true, 'its fight form');
    G.engaged = false; G.menu = '';          -- disengaged: the game closes it
    frames(5);
    eq(cm.closing, nil, 'nothing left to close');
    G.closes = true;
    G.menu = 'playermo'; frames(1);          -- opened afterwards (a click): closed as before
    eq(G.escs, 1, 'closed as before');
end);

test("Esc while you fight: the command menu is not a menu for it to go to", function ()
    _G.ashita = _G.ashita or { memory = { find = function () return 0; end } };
    local gs = require('lib.gamestate');
    local was = gs.engaged;
    gs.engaged = function () return true; end
    eq(gs.openPiece('playermo', false), nil, 'fighting: nothing open');
    gs.engaged = function () return false; end
    cm.leftBe = 'stuck';
    eq(gs.openPiece('playermo', false), nil, 'an attack hanging (the menu left be): nothing open');
    cm.leftBe = nil;
    gs.engaged = function () return true; end
    eq(gs.openPiece('playermo', true), 'its chat line', 'its chat line still first');
    eq(gs.openPiece('comyn', false), 'menu "comyn"', 'another menu still first');
    gs.engaged = function () return false; end
    eq(gs.openPiece('playermo', false), 'menu "playermo"', 'not fighting: the command menu first');
    gs.engaged = was;
end);

return results;
