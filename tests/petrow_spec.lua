-- Your pet's row (windows/hud.lua 'pet'): only while a pet is out; its name, HP / MP % and TP; click: target it.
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
    'modules.ui.pethotbar', 'modules.ui.wm' };
for _, k in ipairs(names) do saved[k] = package.loaded[k]; end
local clicked = false;
local imgui = setmetatable({
    GetColorU32 = function () return 0; end,
    GetMousePos = function () return 0, 0; end,
    IsItemClicked = function (b) return b == 0 and clicked; end,
    CalcTextSize = function (t) return #tostring(t) * 7, 14; end,
}, { __index = function () return function () return false; end; end });
package.loaded['imgui'] = imgui;
package.loaded['modules.ui.gfx'] = { file = function () return nil; end, forget = function () end };
package.loaded['modules.ui.xivfont'] = setmetatable({}, { __index = function () return function () end; end });
package.loaded['modules.ui.theme'] = nil;
package.loaded['modules.ui.windows.hud'] = nil;
package.loaded['modules.ui.wm'] = { S = {} };
local pet;   -- what the pet hotbar's reader says is out
package.loaded['modules.ui.pethotbar'] = { pet = function () return pet; end };
local targeted;
AshitaCore = {
    GetMemoryManager = function ()
        return {
            GetEntity = function () return { GetHPPercent = function (_, i) return i == 9 and 64 or 0; end }; end,
            GetPlayer = function () return { GetPetMPPercent = function () return 80; end, GetPetTP = function () return 1250; end }; end,
            GetTarget = function () return { GetTargetIndex = function () return 0; end, GetIsSubTargetActive = function () return 0; end }; end,
        };
    end,
};

local ok, err = pcall(function ()
    local hud = require('modules.ui.windows.hud');
    local def;
    for _, d in ipairs(hud.defs()) do if d.id == 'pet' then def = d; end end

    test('shown only while a pet is out', function ()
        pet = nil;
        eq(hud.myPet(), nil, 'none out');
        eq(def.visible(), false, 'hidden');
        pet = { index = 9, name = '' };
        eq(def.visible(), false, 'still loading');
        pet = { index = 9, name = 'Carbuncle' };
        eq(def.visible(), true, 'Carbuncle out');
        eq(def.beside.id .. ' ' .. def.beside.side, 'party below', 'under the party list');
    end);

    test('its name, HP / MP % and TP', function ()
        pet = { index = 9, name = 'Carbuncle' };
        local p = hud.myPet();
        eq(('%s %d %d %d %d'):format(p.name, p.index, p.hpp, p.mpp, p.tp), 'Carbuncle 9 64 80 1250', 'read');
    end);

    test('drawn; a click targets it', function ()
        pet = { index = 9, name = 'Carbuncle' };
        local texts = {};
        local dl = setmetatable({ AddText = function (_, _, _, t) texts[t] = true; end },
            { __index = function () return function () end; end });
        local realHit = require('modules.ui.widgets').hit;
        require('modules.ui.widgets').hit = function (_, w, h) return 0, 0, false; end
        local realT = hud.targeting;
        hud.targeting = { set = function (i) targeted = i; end };
        clicked = true;
        local okDraw, e = pcall(def.draw, { x = 10, y = 10, w = def.w, h = def.h, s = 1, dl = dl });
        clicked = false;
        hud.targeting = realT;
        require('modules.ui.widgets').hit = realHit;
        if not okDraw then error(e, 0); end
        eq(texts['Carbuncle'] and texts['64%'] and texts['80%'] and texts['1250'] and true, true, 'name, HP %, MP %, TP');
        eq(targeted, 9, 'clicked: targeted');
    end);
end);
if not ok then results.fail[#results.fail + 1] = 'setup: ' .. tostring(err); end

for _, k in ipairs(names) do package.loaded[k] = saved[k]; end
AshitaCore = savedCore;
return results;
