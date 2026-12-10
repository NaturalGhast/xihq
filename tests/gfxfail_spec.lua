-- modules/ui/gfx: the first picture that can't be made in a load is logged with why (once).
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what) if a ~= b then error(('%s: expected %s, got %s'):format(what or 'value', tostring(b), tostring(a)), 2); end end
local function ok(v, what) if not v then error(what or 'expected true', 2); end end

local function fresh(d3d8)
    local saved, savedG = package.loaded['d3d8'], package.loaded['modules.ui.gfx'];
    package.loaded['d3d8'], package.loaded['modules.ui.gfx'] = d3d8, nil;
    local G = require('modules.ui.gfx');
    package.loaded['d3d8'], package.loaded['modules.ui.gfx'] = saved, savedG;
    local logs = {};
    G.sys.log = function (fmt, ...) logs[#logs + 1] = fmt:format(...); end
    return G, logs;
end

test("Ashita gives no Direct3D device: no picture, said once", function ()
    local G, logs = fresh({ get_device = function () return nil; end });
    G.sys.device = function () return nil; end
    eq(G.fromMemory('png', 3), nil);
    eq(G.fromMemory('png', 3), nil);
    eq(#logs, 1, 'once');
    ok(logs[1]:find('no Direct3D device from Ashita', 1, true) and logs[1]:find('item icons and the cursor', 1, true), logs[1]);
end);

test('nothing to make (no bytes): not a failure', function ()
    local G, logs = fresh({ get_device = function () return nil; end });
    eq(G.fromMemory(nil, 0), nil);
    eq(#logs, 0);
end);

return results;
