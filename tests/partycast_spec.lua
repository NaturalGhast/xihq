-- Party members' casts in the party list (windows/hud.lua): what each casts, over a thin gauge on the right of
-- the name's line; Interrupted; yours as your cast bar shows it.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %s, got %s'):format(what or '?', tostring(b), tostring(a)), 2); end
end

local saved, savedCore = {}, rawget(_G, 'AshitaCore');
local names = { 'imgui', 'modules.ui.gfx', 'modules.ui.xivfont', 'modules.ui.theme', 'modules.ui.windows.hud',
    'modules.ui.wm', 'modules.ui.game', 'modules.ui.casting' };
for _, k in ipairs(names) do saved[k] = package.loaded[k]; end
package.loaded['imgui'] = setmetatable({
    GetColorU32 = function () return 0; end,
    GetMousePos = function () return 0, 0; end,
    CalcTextSize = function (t) return #tostring(t) * 7, 14; end,
}, { __index = function () return function () return false; end; end });
package.loaded['modules.ui.gfx'] = { file = function () return nil; end, forget = function () end };
package.loaded['modules.ui.xivfont'] = setmetatable({}, { __index = function () return function () end; end });
for _, k in ipairs({ 'modules.ui.theme', 'modules.ui.windows.hud', 'modules.ui.game', 'modules.ui.casting' }) do
    package.loaded[k] = nil;
end
local S = {};
package.loaded['modules.ui.wm'] = { S = S };
local members = 4;
local function member(k, i)
    if k == 'GetMemberIsActive' then return i < members and 1 or 0; end
    if k == 'GetMemberName' then return i < members and ({ [0] = 'Natghast', 'Pal', 'Tarutaru', 'Ayame' })[i] or ''; end
    if k == 'GetMemberTargetIndex' then return i < members and (i + 1) or 0; end
    if k == 'GetMemberServerId' then return i < members and (1000 + i) or 0; end
    if k == 'GetMemberHPPercent' or k == 'GetMemberMPPercent' then return 100; end
    return 0;
end
AshitaCore = {
    GetMemoryManager = function ()
        return {
            GetEntity = function ()
                return setmetatable({ GetHPPercent = function () return 100; end, GetName = function () return 'Natghast'; end },
                    { __index = function () return function () return 0; end; end });
            end,
            GetPlayer = function () return setmetatable({}, { __index = function () return function () return 0; end; end }); end,
            GetParty = function ()
                return setmetatable({}, { __index = function (_, k) return function (_, i) return member(k, i); end; end });
            end,
            GetTarget = function () return { GetTargetIndex = function () return 0; end, GetIsSubTargetActive = function () return 0; end }; end,
            GetRecast = function ()
                return setmetatable({}, { __index = function () return function () return 0; end; end });
            end,
        };
    end,
    GetResourceManager = function ()
        return setmetatable({}, { __index = function () return function () return nil; end; end });
    end,
};

local ok, err = pcall(function ()
    local hud = require('modules.ui.windows.hud');
    local casting = require('modules.ui.casting');
    local game = require('modules.ui.game');
    local def;
    for _, d in ipairs(hud.defs()) do if d.id == 'party' then def = d; end end
    local now = 100;
    local realClock, realProgress = casting.clock, game.castProgress;
    casting.clock = function () return now; end
    game.castProgress = function () return nil; end

    test("a member's cast: its name and how far; interrupted; landed; none", function ()
        casting.casts, casting.done = {}, {};
        eq(hud.memberCast({ slot = 1, serverId = 1001 }), nil, 'not casting');
        eq(hud.memberCast({ slot = 1, serverId = 0 }), nil, 'no server id');
        casting.casts[1001] = { kind = 'ma', id = 1, name = 'Cure', total = 2, start = 99 };
        local k = hud.memberCast({ slot = 1, serverId = 1001 });
        eq(k.name, 'Cure', 'its name');
        eq(k.frac > 0 and k.frac < 1, true, 'part way');
        casting.casts[1002] = { kind = 'ma', id = 147, name = 'Thundaga III', total = 7, start = 97, interrupted = 99.5, stopped = 0.4 };
        k = hud.memberCast({ slot = 2, serverId = 1002 });
        eq(k.interrupted and k.frac, 0.4, 'interrupted: stopped where it was');
        eq(hud.memberCast({ slot = 0, serverId = 1000 }), nil, 'yours: your cast bar (none)');
        casting.casts = {};
    end);

    test('drawn on the name line: the cast, or Interrupted', function ()
        casting.casts, casting.done = {}, {};
        casting.casts[1001] = { kind = 'ma', id = 1, name = 'Cure', total = 2, start = 99 };
        casting.casts[1002] = { kind = 'ma', id = 147, name = 'Thundaga III', total = 7, start = 97, interrupted = 99.5, stopped = 0.4 };
        local texts = {};
        local dl = setmetatable({ AddText = function (_, _, _, t) texts[t] = true; end },
            { __index = function () return function () end; end });
        local W = require('modules.ui.widgets');
        local realHit = W.hit;
        W.hit = function () return 0, 0, false; end
        local okDraw, e = pcall(def.draw, { x = 10, y = 10, w = def.w, h = hud.partyHeight(), s = 1, dl = dl });
        W.hit = realHit;
        if not okDraw then error(e, 0); end
        eq(texts['Cure'], true, "Pal's Cure");
        eq(texts['Interrupted'], true, "Tarutaru's, cut short");
        eq(texts['Pal'] and texts['Ayame'] and true, true, 'the names still');
        casting.casts = {};
    end);

    casting.clock, game.castProgress = realClock, realProgress;
end);
if not ok then results.fail[#results.fail + 1] = 'setup: ' .. tostring(err); end

for _, k in ipairs(names) do package.loaded[k] = saved[k]; end
AshitaCore = savedCore;
return results;
