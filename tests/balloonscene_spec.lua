-- modules/ui/balloonscene: speech balloons hidden by the game's depth (lib/scene's occlusion), with fakes.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function ok(v, what) if not v then error(what or 'expected true', 2); end end
local function eq(a, b, what) if a ~= b then error(('%s: expected %s, got %s'):format(what or 'value', tostring(b), tostring(a)), 2); end end

local B = require('modules.ui.balloonscene');
local S;
local function fake(usable)
    S = { OCC_MAX = 64, given = nil, seen = {} };
    function S.usable() return usable; end
    function S.occlude(list) S.given = list; return true; end
    function S.occSeen(k) return S.seen[k]; end
    B.sys.scene = function () return S; end
    B.sys.actor = function (i) return 0x9000 + i; end
    -- the camera 10 south of the speaker, level, looking north (its right: +x)
    B.sys.camera = function ()
        return { view = { _11 = 1, _21 = 0, _31 = 0, _12 = 0, _22 = 1, _32 = 0, _13 = 0, _23 = 0, _33 = 1,
            _41 = 0, _42 = 2, _43 = 10 } };
    end
end

test('each balloon: five points round its anchor over the head, pulled toward the camera, on its model', function ()
    fake(true);
    B.want({ index = 7 }, 0, 0, 0, 2);
    B.want({ index = 8 }, 5, 0, 0, 1.2);
    ok(B.flush(), 'handed over');
    eq(#S.given, 10);
    local p = S.given[1];
    eq(p.key, 7); eq(p.actor, 0x9007);
    ok(p.ax == 0 and p.ay == 0 and p.az == 0, 'round its feet (x, height, north)');
    ok(math.abs(p.oy - (-2.25 - 0.0)) < 0.35, 'over the head: ' .. p.oy);
    ok(p.oz < 0, 'pulled toward the camera (south): ' .. p.oz);
    local q, r = S.given[2], S.given[3];
    ok(q.ox > 0.2 and r.ox < -0.2, 'spread across');
    ok(S.given[4].oy < p.oy, 'one higher (negative up)');
    eq(S.given[6].key, 8);
    B.flush();
    eq(#S.given, 0, 'wanted again each frame');
end);

test("given where the balloon is (balloon.anchorAt): its points round that", function ()
    fake(true);
    B.want({ index = 7 }, 0, 0, 0, 2, 0.5, -3.1, 0.2);
    B.flush();
    local p = S.given[1];
    ok(math.abs(p.ox - 0.5) < 0.05 and math.abs(p.oy + 3.1) < 0.05, ('round it: %.2f %.2f'):format(p.ox, p.oy));
    ok(p.oz < 0.2, 'pulled toward the camera');
end);

test('scene drawing not usable: nothing handed over, not known', function ()
    fake(false);
    B.want({ index = 7 }, 0, 0, 0, 2);
    eq(B.flush(), false);
    eq(S.given, nil);
    eq(B.hidden({ index = 7 }), nil);
end);

test('hidden: most of its points hidden; seen: enough of them; nil: no fresh reading', function ()
    fake(true);
    S.seen[7], S.seen[8], S.seen[9] = 0.2, 0.6, nil;
    eq(B.hidden({ index = 7 }), true);
    eq(B.hidden({ index = 8 }), false);
    eq(B.hidden({ index = 9 }), nil);
    eq(B.hidden({}), nil);
end);

test('no more than the DLL takes', function ()
    fake(true);
    for i = 1, 20 do B.want({ index = i }, 0, 0, 0, 2); end
    B.flush();
    eq(#S.given, 60, '12 balloons of 5');
end);

-- the balloon module's one place that decides: the depth first, when it has just said; else the mesh
test("balloon.walled: the depth's answer when there is one; the mesh's when not", function ()
    -- (ImGui isn't here: any call does nothing)
    package.loaded['imgui'] = package.loaded['imgui'] or setmetatable({}, { __index = function () return function () return 0; end; end });
    local okB, Bal = pcall(require, 'modules.ui.balloon');
    ok(okB, 'balloon loads: ' .. tostring(Bal));
    local real = package.loaded['modules.ui.balloonscene'];
    local answer;
    package.loaded['modules.ui.balloonscene'] = { hidden = function () return answer; end, want = function () end, flush = function () end };
    local meshAsked = 0;
    package.loaded['lib.ximesh'] = { current = function () meshAsked = meshAsked + 1; return nil; end };
    answer = true;
    eq(Bal.walled({ index = 5 }), true, 'hidden by the depth');
    answer = false;
    eq(Bal.walled({ index = 5 }), false, 'seen by the depth');
    eq(meshAsked, 0, 'the mesh not asked');
    answer = nil;
    eq(Bal.walled({ index = 5 }), false, 'not known: the mesh (none here: false)');
    eq(meshAsked, 1, 'the mesh asked');
    package.loaded['modules.ui.balloonscene'] = real;
    package.loaded['lib.ximesh'] = nil;
end);

return results;
