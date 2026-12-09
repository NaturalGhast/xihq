-- Tests for the game's own mouse camera kept off while XIHQ is on (modules/camera/native): right presses kept
-- from the game in the field, and its Screen Edge Panning off while on, put back as it was.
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
local N = require('modules.camera.native');

local cfg, sets = {}, 0;
N.sys.config = function ()
    return {
        get = function (id) return cfg[id]; end,
        set = function (id, v) cfg[id] = v; sets = sets + 1; return true; end,
        setAddress = function () return 0x1234; end,
    };
end
N.sys.offThread = function () return false; end

test('a right press nothing took is kept from the game in the field', function ()
    local e = { message = 0x204 };
    eq(N.keepRight(e, true, true), true, 'kept'); eq(e.blocked, true, 'blocked');
    e = { message = 0x206 };
    eq(N.keepRight(e, true, true), true, 'a double click\'s press kept'); eq(e.blocked, true, 'blocked');
end);

test('left alone: XIHQ off, a menu or event up, other messages, already kept', function ()
    local e = { message = 0x204 };
    eq(N.keepRight(e, false, true), false, 'classic: the game\'s'); eq(e.blocked, nil, 'not blocked');
    e = { message = 0x204 };
    eq(N.keepRight(e, true, false), false, 'a game menu: its cancel'); eq(e.blocked, nil, 'not blocked');
    for _, m in ipairs({ 0x201, 0x202, 0x203, 0x205, 0x200 }) do
        e = { message = m };
        eq(N.keepRight(e, true, true), false, ('message %X'):format(m));
    end
    e = { message = 0x204, blocked = true };
    eq(N.keepRight(e, true, true), false, 'taken already');
end);

test('edge panning: off while on, remembered, put back once', function ()
    local s = { edge_pan_was = 0 };
    cfg[143], sets = 1, 0;
    eq(N.tick(s, 100), true, 'turned off'); eq(cfg[143], 0, 'off'); eq(s.edge_pan_was, 1, 'remembered');
    eq(N.tick(s, 100.5), false, 'not looked at again so soon');
    cfg[143] = 1;   -- the game put it back (another character's config)
    eq(N.tick(s, 103), true, 'off again');
    eq(N.restore(s), true, 'restored'); eq(cfg[143], 1, 'back on'); eq(s.edge_pan_was, 0, 'forgotten');
    sets = 0;
    eq(N.restore(s), false, 'nothing to put back'); eq(sets, 0, 'not set');
end);

test('edge panning: left alone when it was off', function ()
    local s = { edge_pan_was = 0 };
    cfg[143], sets = 0, 0;
    N.restore(s);
    eq(N.tick(s, 200), false, 'nothing to do'); eq(sets, 0, 'not set'); eq(s.edge_pan_was, 0, 'nothing kept');
    eq(N.restore(s), false, 'nothing to put back'); eq(cfg[143], 0, 'still off');
end);

test('edge panning: the game\'s settings out of reach', function ()
    local real = N.sys.config;
    N.sys.config = function () error('no signatures'); end
    local s = { edge_pan_was = 1 };
    N.restore(s);
    eq(s.edge_pan_was, 0, 'forgotten even so');
    eq(N.tick(s, 300), false, 'no tick');
    N.sys.config = real;
end);

-- Retail: run from Ashita's thread at unload (the game's callbacks with it), the cursor was gone after.
test("edge panning back at unload off the game's thread: made on the game's thread, with the cursor's give-back", function ()
    local realOff, realOwe = N.sys.offThread, N.sys.owe;
    local owed = {};
    N.sys.offThread = function () return true; end
    N.sys.owe = function (f, x, y, fallback) owed[#owed + 1] = { f, x, y, fallback }; end
    local ok, err = pcall(function ()
        local s = { edge_pan_was = 1 };
        cfg[143], sets = 0, 0;
        eq(N.restore(s), true);
        eq(sets, 0, 'not set from this thread');
        eq(#owed, 1, 'owed to the game\'s thread');
        eq(owed[1][1], 0x1234, 'its SetConfig'); eq(owed[1][2], 143); eq(owed[1][3], 1, 'on');
        eq(s.edge_pan_was, 0, 'forgotten');
        owed[1][4]();   -- no hook could be set: made here after all
        eq(cfg[143], 1, 'the fallback sets it');
        -- the game's SetConfig not found: set here
        local realCfg = N.sys.config;
        N.sys.config = function () local c = realCfg(); c.setAddress = function () return nil; end; return c; end
        cfg[143] = 0; s.edge_pan_was = 1;
        N.restore(s);
        eq(cfg[143], 1, 'set here'); eq(#owed, 1, 'nothing more owed');
        N.sys.config = realCfg;
    end);
    N.sys.offThread, N.sys.owe = realOff, realOwe;
    if not ok then error(err, 0); end
end);

return results;
