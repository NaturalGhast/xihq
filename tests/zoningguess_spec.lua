-- Knowing you're in a Mog House after XIHQ loads mid-session, with no zone-in seen (modules/ui/zoning guess).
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
