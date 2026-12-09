-- Tests for leaving the Mog House without the mouse (modules/ui/mogexit) and for knowing you're in one after XIHQ
-- loads mid-session (modules/ui/zoning guess).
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
package.loaded['modules.ui.mogexit'] = nil;
local ex = require('modules.ui.mogexit');
local pkt = require('modules.ui.pkt');

local sent = {};
local inMog, zoningNow, now = true, false, 100;
local function reset()
    sent = {};
    inMog, zoningNow, now = true, false, 100;
    ex.reset();
    ex.clock = function () return now; end
    ex.inMogHouse = function () return inMog; end
    ex.zoning = function () return zoningNow; end
    ex.me = function () return 1.5, -2, 3, 0x123; end
    pkt.out = function (id, t) sent[#sent + 1] = { id = id, t = t }; return true; end
end

test('the packet: 0x05E, 24 bytes, "zmrq", your index, the way out 0 / 0', function ()
    reset();
    local t = ex.packet();
    eq(#t, 0x18, 'size');
    eq(t[1], 0x5E, 'id'); eq(t[2], (0x18 / 4) * 2, 'size in the header');
    eq(string.char(t[5], t[6], t[7], t[8]), 'zmrq', 'the line');
    eq(t[0x14 + 1] + t[0x15 + 1] * 256, 0x123, 'your index');
    eq(t[0x16 + 1], 0, 'town'); eq(t[0x17 + 1], 0, 'exit 0: out into the zone');
end);

test('Yes sends the exit once; No and Esc send nothing', function ()
    reset();
    eq(ex.yes(), false, 'nothing asked: nothing sent'); eq(#sent, 0);
    eq(ex.ask(), true); eq(ex.asking, true);
    eq(ex.no(), true); eq(ex.asking, false); eq(#sent, 0, 'No: nothing');
    ex.ask();
    eq(ex.yes(), true); eq(#sent, 1, 'Yes: sent'); eq(sent[1].id, 0x05E); eq(ex.asking, false);
    eq(ex.yes(), false, 'a second Yes with nothing asked'); eq(#sent, 1);
    ex.ask(); now = now + 3;
    eq(ex.yes(), false, 'asked again at once: the first one is going'); eq(#sent, 1);
    ex.ask(); now = now + ex.AGAIN;
    eq(ex.yes(), true, 'later (that one never took): again'); eq(#sent, 2);
end);

test('only in a Mog House and never while zoning', function ()
    reset();
    inMog = false;
    eq(ex.ask(), false, 'not in a Mog House: no question'); eq(ex.asking, false);
    inMog = true; ex.ask(); inMog = false;
    eq(ex.yes(), false, 'left the Mog House before Yes: nothing'); eq(#sent, 0);
    inMog = true; ex.ask(); zoningNow = true;
    eq(ex.yes(), false, 'zoning: nothing'); eq(#sent, 0);
end);

test('Enter is Yes while asking (once per press), and kept from the game', function ()
    reset();
    local p = setmetatable({}, { __index = function () return 0; end });
    p[0x1C] = 0x80;
    ex.keyState(p);
    eq(#sent, 0, 'not asking: Enter is left alone'); eq(p[0x1C], 0x80);
    ex.ask();
    ex.keyState(p);
    eq(#sent, 1, 'Enter: Yes'); eq(p[0x1C], 0, 'the game never sees it');
    local e = { key = 0x1C, blocked = false };
    eq(ex.keyData(e), false, 'answered: key events go on');
    ex.ask(); now = now + ex.AGAIN;
    p[0x1C] = 0x80; ex.keyState(p);
    eq(#sent, 1, 'still held from before: not a new press');
    p[0x1C] = 0; ex.keyState(p); p[0x1C] = 0x80; ex.keyState(p);
    eq(#sent, 2, 'pressed again: Yes');
    ex.ask();
    e = { key = 0x1C, blocked = false };
    eq(ex.keyData(e), true); eq(e.blocked, true, "asking: Enter's key event kept from the game");
end);

-- ---------------------------------------------------------------- loaded in a Mog House

local zoning = require('modules.ui.zoning');
local function guessReset(named, moogle, zone)
    zoning.reset();
    zoning.sessionOn = function () return true; end
    zoning.playerShown = function () return true; end
    zoning.currentZone = function () return zone; end
    zoning.around = function () return named, moogle; end
end

test('loaded with no zone-in: a Mog House from what is around (Port Jeuno, as seen: 4 named, the Moogle)', function ()
    guessReset(4, true, 246);
    zoning.tick(10);
    eq(zoning.mog, true, 'a Mog House'); eq(zoning.zone, 246);
    guessReset(180, false, 246);
    zoning.tick(10);
    eq(zoning.mog, false, 'the city'); eq(zoning.zone, 246);
    guessReset(180, true, 246);
    zoning.tick(10);
    eq(zoning.mog, false, "the city, by a Moogle: too many around");
    guessReset(4, true, 128);
    eq(zoning.hasMogHouse(128), false);
    zoning.tick(10);
    eq(zoning.mog, false, 'a zone with no Mog House');
end);

test('the guess waits for the list and a session, tries again, and a zone-in decides over it', function ()
    guessReset(nil, nil, 246);
    zoning.tick(10);
    eq(zoning.zone, nil, 'the list still empty: not yet');
    zoning.around = function () return 3, true; end
    zoning.tick(10.5);
    eq(zoning.zone, nil, 'not again within a second');
    zoning.tick(11.1);
    eq(zoning.mog, true, 'then decided');
    guessReset(3, true, 246);
    zoning.sessionOn = function () return false; end
    zoning.tick(10);
    eq(zoning.zone, nil, 'at the title: no guess');
    -- a zone-in seen since loading: no guess, the packet's word
    guessReset(3, true, 246);
    zoning.zoneIn(246, false, 1);
    zoning.tick(2);
    zoning.arrive(5);
    eq(zoning.mog, false, "the zone-in's word"); eq(zoning.zone, 246);
    zoning.around = function () error('never asked'); end
    zoning.tick(20);
    eq(zoning.mog, false);
    zoning.reset();
end);

return results;
