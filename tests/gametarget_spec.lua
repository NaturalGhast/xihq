-- lib/gametarget targets(): your target and sub-target from the game's two target slots and its sub-target flag.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what) if a ~= b then error(('%s: expected %s, got %s'):format(what or 'value', tostring(b), tostring(a)), 2); end end

local G = require('lib.gametarget');

local function target(slot0, slot1, sub)
    return {
        GetTargetIndex = function (_, i) return i == 0 and slot0 or slot1; end,
        GetIsSubTargetActive = function () return sub; end,
    };
end

test('no sub-target: the first slot is your target', function ()
    local m, s = G.targets(target(121, 0, 0));
    eq(m, 121); eq(s, 0);
    eq(G.target(target(121, 0, 0)), 121);
end);

test('choosing a sub-target: your target in the second slot, the sub-target in the first', function ()
    local m, s = G.targets(target(37, 121, 1));
    eq(m, 121); eq(s, 37);
    eq(G.target(target(37, 121, 1)), 121);
end);

test('retail: the sub-target flag left set with nothing in the second slot: the first slot is your target', function ()
    local m, s = G.targets(target(121, 0, 1));
    eq(m, 121, 'target'); eq(s, 0, 'no sub-target');
    eq(G.target(target(121, 0, 1)), 121);
end);

test('nothing targeted; no target object', function ()
    local m, s = G.targets(target(0, 0, 1));
    eq(m, 0); eq(s, 0);
    eq(G.target(target(0, 0, 0)), 0);
end);

test("data no client gives (Ashita's offsets out of date): nothing targeted, said once a load", function ()
    local said = {};
    G.sys.say = function (m) said[#said + 1] = m; end
    G.warned = false;
    local m, s = G.targets(target(121, 0, 232));
    eq(m, 0); eq(s, 0);
    eq(G.target(target(3887118678, 0, 0)), 0, 'an index past 2303');
    eq(G.target(target(5, 99999, 1)), 0, 'its second slot past 2303');
    eq(#said, 1, 'said once');
    eq(said[1], "Ashita's game data looks out of date: update Ashita.");
    eq(G.target(target(121, 0, 0)), 121, 'good data again: read');
    eq(G.target(target(2303, 0, 0)), 2303, 'the highest index');
end);

return results;
