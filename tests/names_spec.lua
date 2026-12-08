-- Tests for names over heads (modules/names): yours hidden always, in cutscenes or never; others' in cutscenes;
-- the player update's byte changed only while yours is hidden; everything as the game had it after.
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
local N = require('modules.names');

-- a stand-in game: the update's code, the entities' render flags (0 and 2)
local code, f0, f2, on, cut, S;
local AT = 0x5000;
local function fresh()
    code = { [AT + N.AT] = N.WAS };
    f0, f2 = { [10] = 0x200, [20] = 0x200, [30] = 0x200 }, { [10] = 0x01, [20] = 0, [30] = N.HIDE };
    on, cut = true, false;
    S = {};
    N.S = S;
    N.at, N.patched, N.ownSet, N.set = nil, false, nil, {};
    N.find = function () return AT; end
    N.read8 = function (a) return code[a]; end
    N.write8 = function (a, v) code[a] = v; end
    N.me = function () return 10; end
    N.on = function () return on; end
    N.cutscene = function () return cut; end
    N.COUNT = 40;
    N.ent = function ()
        return {
            GetRenderFlags0 = function (_, i) return f0[i] or 0; end,
            GetRenderFlags2 = function (_, i) return f2[i] or 0; end,
            SetRenderFlags2 = function (_, i, v) f2[i] = v; end,
        };
    end
end
local function hidden(i) return bit.band(f2[i] or 0, N.HIDE) ~= 0; end

test('your name: shown by default; hidden always; the update keeps the bit only while it is', function ()
    fresh();
    N.tick();
    eq(hidden(10), false, 'shown');
    eq(code[AT + N.AT], N.WAS, 'the game\'s byte');
    S.own_name = 'never';
    N.tick();
    eq(hidden(10), true, 'hidden');
    eq(f2[10], 0x01 + N.HIDE, 'its other bits kept');
    eq(code[AT + N.AT], N.KEEP, 'the update keeps it');
    S.own_name = 'always';
    N.tick();
    eq(f2[10], 0x01, 'shown again, as it was');
    eq(code[AT + N.AT], N.WAS, 'the byte back');
end);

test('your name hidden in cutscenes only', function ()
    fresh();
    S.own_name = 'cutscenes';
    N.tick();
    eq(hidden(10), false, 'out of cutscenes: shown');
    cut = true; N.tick();
    eq(hidden(10), true, 'in one: hidden');
    cut = false; N.tick();
    eq(hidden(10), false, 'after: shown');
    eq(code[AT + N.AT], N.WAS);
end);

test('others\' names in cutscenes: hidden when set so; only the bits XIHQ set are cleared after', function ()
    fresh();
    cut = true;
    N.tick();
    eq(hidden(20), false, 'shown by default');
    S.cutscene_names = false;
    N.tick();
    eq(hidden(20), true, 'an NPC hidden');
    eq(hidden(10), false, 'not yours (its own setting)');
    eq(hidden(5), false, 'not an empty slot');
    cut = false; N.tick();
    eq(hidden(20), false, 'after the cutscene: shown');
    eq(hidden(30), true, 'one the game hid stays hidden');
end);

test('classic mode and unload: all as the game had it; a byte not as worked out: left alone', function ()
    fresh();
    S.own_name, S.cutscene_names, cut = 'never', false, true;
    N.tick();
    eq(hidden(10) and hidden(20), true);
    on = false;
    N.tick();
    eq(hidden(10) or hidden(20), false, 'classic: shown');
    eq(code[AT + N.AT], N.WAS, 'byte back');
    on = true; N.tick();
    N.restore();
    eq(hidden(10) or hidden(20), false, 'unload: shown');
    eq(code[AT + N.AT], N.WAS);
    fresh();
    code[AT + N.AT] = 0x90;
    S.own_name = 'never';
    N.tick();
    eq(code[AT + N.AT], 0x90, 'not written');
    eq(hidden(10), false, 'your name stays the game\'s');
end);

return results;
