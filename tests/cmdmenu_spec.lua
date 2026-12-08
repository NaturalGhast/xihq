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
    G = { now = 100, menu = '', on = true, front = true, busy = false, escs = 0, refuse = false, closes = true };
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
    cm.closing, cm.gaveUp = nil, nil;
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

test('a menu that won\'t close: a few tries, a rest, a few more (never an Esc storm)', function ()
    reset();
    G.closes = false;
    G.menu = 'playermo';
    frames(100);   -- 5 s
    eq(G.escs, cm.TRIES, 'TRIES Escs, ' .. cm.RETRY .. ' s apart');
    frames(140);   -- past AGAIN
    eq(G.escs, 2 * cm.TRIES, 'tried again after a rest');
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

test('Enter: never the game\'s command menu with XIHQ on; NPCs, doors and the game\'s other menus keep theirs', function ()
    local menu, target, kinds, acted = '', 0, { [5] = 'enemy', [7] = 'player', [9] = 'npc', [1] = 'self' }, false;
    local function act() return acted; end
    local function taken(on)
        return cm.enterTaken(act, on, function () return menu; end, function () return target; end,
            function (i) return kinds[i]; end);
    end
    eq(taken(true), true, 'nothing targeted: kept (the game would open its menu)');
    target = 9;
    eq(taken(true), false, 'an NPC or door: the game\'s (talk, open)');
    for _, t in ipairs({ 5, 7, 1 }) do
        target = t;
        eq(taken(true), true, kinds[t] .. ' (XIHQ didn\'t act, e.g. click targeting off): kept');
    end
    acted = true; target = 9;
    eq(taken(true), true, 'XIHQ acted on it: kept');
    acted = false;
    menu = 'playermo';
    eq(taken(true), true, 'on the (hidden) command menu: kept, no unseen choice');
    for _, m in ipairs({ 'comyn', 'query', 'equip', 'shop' }) do
        menu = m;
        eq(taken(true), false, m .. ' has the focus: its Enter');
    end
    menu, target = '', 0;
    eq(taken(false), false, 'classic mode: the game\'s');
    eq(cm.enterTaken(function () error('boom'); end, true, function () return ''; end, function () return 0; end,
        function () return nil; end), true, 'XIHQ\'s own Enter failing: still no game menu');
    -- a Mog House's door: the game's own target (index 0): its Enter is the door's
    local door = true;
    local function own() return door; end
    eq(cm.enterTaken(act, true, function () return ''; end, function () return 0; end,
        function () return nil; end, own), false, 'the door targeted: the game\'s Enter');
    door = false;
    eq(cm.enterTaken(act, true, function () return ''; end, function () return 0; end,
        function () return nil; end, own), true, 'no door: kept');
    eq(cm.enterTaken(act, true, function () return ''; end, function () return 0; end,
        function () return nil; end, function () error('boom'); end), true, 'its check failing: kept');
end);

return results;
