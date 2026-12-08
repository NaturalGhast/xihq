-- Your pet under you in the party list (windows/hud.lua): the list shows alone with a pet; its name, HP / MP %
-- and TP; its abilities' timers (Blood Pacts, Ready); click: target it; turned off by settings.ui.party_pet.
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
    'modules.ui.pethotbar', 'modules.ui.wm', 'modules.ui.game' };
for _, k in ipairs(names) do saved[k] = package.loaded[k]; end
local clicked = false;
package.loaded['imgui'] = setmetatable({
    GetColorU32 = function () return 0; end,
    GetMousePos = function () return 0, 0; end,
    IsItemClicked = function (b) return b == 0 and clicked; end,
    CalcTextSize = function (t) return #tostring(t) * 7, 14; end,
}, { __index = function () return function () return false; end; end });
package.loaded['modules.ui.gfx'] = { file = function () return nil; end, forget = function () end };
package.loaded['modules.ui.xivfont'] = setmetatable({}, { __index = function () return function () end; end });
package.loaded['modules.ui.theme'] = nil;
package.loaded['modules.ui.windows.hud'] = nil;
package.loaded['modules.ui.game'] = nil;
local S = {};
package.loaded['modules.ui.wm'] = { S = S };
local pet, job = nil, 'SMN';
local byName = {
    ['Blood Pact: Rage'] = { id = 1, timer = 173 }, ['Blood Pact: Ward'] = { id = 2, timer = 174 },
    ['Ready'] = { id = 3, timer = 102 },
};
local ready = 1;
package.loaded['modules.ui.pethotbar'] = {
    pet = function () return pet; end, petJob = function () return job; end,
    abilities = function () return { byName = byName }; end, readyCharges = function () return ready; end,
    READY_CHARGE = 30,
};
local timers = { [173] = 42, [174] = 0, [102] = 75 };   -- seconds left by recast id
local function member(k, i)
    if k == 'GetMemberIsActive' then return i == 0 and 1 or 0; end
    if k == 'GetMemberName' then return i == 0 and 'Natghast' or ''; end
    if k == 'GetMemberTargetIndex' then return i == 0 and 1 or 0; end
    return 0;
end
AshitaCore = {
    GetMemoryManager = function ()
        return {
            GetEntity = function ()
                return setmetatable({ GetHPPercent = function (_, i) return i == 9 and 64 or 100; end,
                    GetName = function (_, i) return i == 9 and 'Carbuncle' or 'Natghast'; end },
                    { __index = function () return function () return 0; end; end });
            end,
            GetPlayer = function ()
                return setmetatable({ GetPetMPPercent = function () return 80; end, GetPetTP = function () return 1250; end },
                    { __index = function () return function () return 0; end; end });
            end,
            GetParty = function ()
                return setmetatable({}, { __index = function (_, k) return function (_, i) return member(k, i); end; end });
            end,
            GetTarget = function () return { GetTargetIndex = function () return 0; end, GetIsSubTargetActive = function () return 0; end }; end,
            GetRecast = function ()
                local ids = { 173, 174, 102 };
                return { GetAbilityTimerId = function (_, slot) return ids[slot + 1] or 0; end,
                    GetAbilityTimer = function (_, slot) return (timers[ids[slot + 1] or 0] or 0) * 60; end,
                    GetSpellTimer = function () return 0; end };
            end,
        };
    end,
    GetResourceManager = function ()
        return setmetatable({}, { __index = function () return function () return nil; end; end });
    end,
};

local ok, err = pcall(function ()
    local hud = require('modules.ui.windows.hud');
    local def;
    for _, d in ipairs(hud.defs()) do if d.id == 'party' then def = d; end end

    test('alone: the list shows with a pet out, not without', function ()
        pet = nil;
        eq(def.visible(), false, 'alone, no pet');
        eq(hud.partyHeight(), hud.PARTY_ROW, 'one row');
        pet = { index = 9, name = '' };
        eq(def.visible(), false, 'still loading');
        pet = { index = 9, name = 'Carbuncle' };
        eq(def.visible(), true, 'alone with Carbuncle');
        eq(hud.partyHeight(), hud.PARTY_ROW + hud.PET_SUB, 'you, then it');
        S.party_pet = false;
        eq(def.visible(), false, 'turned off');
        eq(hud.partyHeight(), hud.PARTY_ROW, 'no pet row');
        S.party_pet = nil;
        eq(hud.partyHeight({ {} }, {}), hud.PARTY_ROW, 'a list given: as given');
    end);

    test('its name, HP / MP % and TP', function ()
        pet = { index = 9, name = 'Carbuncle' };
        local p = hud.myPet();
        eq(('%s %d %d %d %d'):format(p.name, p.index, p.hpp, p.mpp, p.tp), 'Carbuncle 9 64 80 1250', 'read');
    end);

    test("timers: the Blood Pacts recasting, BST's Ready and its charges; none ready", function ()
        job = 'SMN';
        local t = hud.petTimers();
        eq(#t, 1, 'Ward ready: only Rage');
        eq(t[1].label .. ' ' .. hud.petTime(t[1].left), 'Rage 42s', 'Rage');
        timers[174] = 65;
        t = hud.petTimers();
        eq(#t == 2 and hud.petTime(t[2].left), '1:05', 'Ward 1:05');
        job = 'BST';
        t = hud.petTimers();
        eq(('%s %d %s'):format(t[1].label, t[1].count, hud.petTime(t[1].left)), 'Ready 1 15s', 'the next charge');
        job = 'WAR';
        eq(#hud.petTimers(), 0, 'no pet job');
        job, timers[174] = 'SMN', 0;
    end);

    test('drawn under you; a click targets it', function ()
        pet = { index = 9, name = 'Carbuncle' };
        local texts = {};
        local dl = setmetatable({ AddText = function (_, _, _, t) texts[t] = true; end },
            { __index = function () return function () end; end });
        local W = require('modules.ui.widgets');
        local realHit = W.hit;
        W.hit = function () return 0, 0, false; end
        local realT = hud.targeting;
        local targeted = {};
        hud.targeting = { set = function (i) targeted[i] = true; end };
        clicked = true;
        local okDraw, e = pcall(def.draw, { x = 10, y = 10, w = def.w, h = hud.partyHeight(), s = 1, dl = dl });
        clicked = false;
        hud.targeting, W.hit = realT, realHit;
        if not okDraw then error(e, 0); end
        eq(texts['Carbuncle'] and texts['64%'] and texts['80%'] and texts['TP 1250'] and true, true, 'name, HP %, MP %, TP');
        eq(texts['Rage'] and texts['42s'] and true, true, 'the Rage timer');
        eq(targeted[9], true, 'clicked: targeted');
    end);
end);
if not ok then results.fail[#results.fail + 1] = 'setup: ' .. tostring(err); end

for _, k in ipairs(names) do package.loaded[k] = saved[k]; end
AshitaCore = savedCore;
return results;
