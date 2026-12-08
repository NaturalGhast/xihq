-- Pets under their owners in the party list (windows/hud.lua): the list shows alone with your pet; its name,
-- HP / MP % and TP; its abilities' timers (Blood Pacts, Ready); party members' pets with only their HP; click:
-- target it; turned off by settings.ui.party_pet. Alone with your pet out the list shows unless
-- settings.ui.party_solo_pet is off.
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
local timerReads = 0;
package.loaded['modules.ui.pethotbar'] = {
    pet = function () return pet; end, petJob = function () return job; end,
    abilities = function () return { byName = byName }; end, readyCharges = function () return ready; end,
    READY_CHARGE = 30,
};
local timers = { [173] = 42, [174] = 0, [102] = 75 };   -- seconds left by recast id
local members = 1;                                       -- how many in your party (you: slot 0, index 1)
local petOf = {};                                        -- a member's entity index -> their pet's
local petName = { [9] = 'Carbuncle' };
-- an entity's state by index (unset: there, drawn, alive, at the origin)
local gone, flags, hpOf, statusOf, posX, sidOf = {}, {}, {}, {}, {}, {};
local function member(k, i)
    if k == 'GetMemberIsActive' then return i < members and 1 or 0; end
    if k == 'GetMemberName' then return i < members and ('Member' .. i) or ''; end
    if k == 'GetMemberTargetIndex' then return i < members and (i + 1) or 0; end
    return 0;
end
AshitaCore = {
    GetMemoryManager = function ()
        return {
            GetEntity = function ()
                return setmetatable({ GetHPPercent = function (_, i) return hpOf[i] or (i == 9 and 64 or (i >= 20 and 30 + i or 100)); end,
                    GetName = function (_, i) return petName[i] or 'Natghast'; end,
                    GetPetTargetIndex = function (_, i) return petOf[i] or 0; end,
                    GetRawEntity = function (_, i) if gone[i] then return nil; end return {}; end,
                    GetRenderFlags0 = function (_, i) return flags[i] or 0x200; end,
                    GetStatus = function (_, i) return statusOf[i] or 0; end,
                    GetLocalPositionX = function (_, i) return posX[i] or 0; end,
                    GetServerId = function (_, i) return sidOf[i] or (0x1000000 + i); end },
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
        pet, job = nil, 'WAR';   -- no pet abilities recasting
        eq(def.visible(), false, 'alone, no pet');
        eq(hud.partyHeight(), hud.PARTY_ROW, 'one row');
        pet = { index = 9, name = '' };
        eq(def.visible(), false, 'still loading');
        pet = { index = 9, name = 'Carbuncle' };
        eq(def.visible(), true, 'alone with Carbuncle');
        eq(hud.partyHeight(), hud.PARTY_ROW + hud.PET_SUB, 'you, then it');
        S.party_pet = false;
        eq(def.visible(), true, 'pets off: still shown alone with one (you only)');
        eq(hud.partyHeight(), hud.PARTY_ROW, 'no pet row');
        S.party_solo_pet = false;
        eq(def.visible(), false, 'both off: hidden');
        S.party_pet = nil;
        eq(def.visible(), false, 'solo with a pet off: hidden, pets or not');
        S.party_solo_pet = nil;
        eq(def.visible(), true, 'both on');
        eq(hud.partyHeight({ {} }, {}), hud.PARTY_ROW, 'a list given: as given');
        job = 'SMN';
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
        eq(texts['Rage'] and texts['42'] and texts['s'] and texts['42s'] == nil and true, true, 'the Rage timer: 42, then a small s');
        eq(targeted[9], true, 'clicked: targeted');
    end);

    test("party members' pets: under them, HP only, no timers; the height with six and six", function ()
        pet = { index = 9, name = 'Carbuncle' };
        members = 6;
        for i = 1, 5 do petOf[i + 1] = 20 + i; petName[20 + i] = 'Pet' .. i; end
        petOf[3] = nil;                                    -- the third member has none
        local list = require('modules.ui.game').party();
        local pets = hud.partyPets(list);
        eq(pets[0] and pets[0].name, 'Carbuncle', 'yours');
        eq(pets[1] and ('%s %d %d %s %s'):format(pets[1].name, pets[1].index, pets[1].hpp, tostring(pets[1].mpp), tostring(pets[1].tp)),
            'Pet1 21 51 nil nil', "a member's: its HP, no MP or TP");
        eq(pets[2], nil, 'none out');
        local n = 0;
        for _ in pairs(pets) do n = n + 1; end
        eq(n, 5, 'five pets');
        eq(hud.partyHeight(), hud.PARTY_HEAD + 6 * hud.PARTY_ROW + 5 * hud.PET_SUB, 'six rows, five pets');
        petOf[3] = 22;
        eq(hud.partyHeight(), hud.PARTY_HEAD + 6 * (hud.PARTY_ROW + hud.PET_SUB), 'six and six');
        S.party_pet = false;
        eq(next(hud.partyPets(list)), nil, 'turned off: none');
        eq(hud.partyHeight(), hud.PARTY_HEAD + 6 * hud.PARTY_ROW, 'turned off: no pet rows');
        S.party_pet = nil;
        -- drawn: every pet's row, the members' without MP or TP; only yours with the timers; a click targets it
        local texts, nText = {}, {};
        local dl = setmetatable({ AddText = function (_, _, _, t) texts[t] = true; nText[t] = (nText[t] or 0) + 1; end },
            { __index = function () return function () end; end });
        local W = require('modules.ui.widgets');
        local realHit = W.hit;
        local hits = {};
        W.hit = function (id) hits[#hits + 1] = id; return 0, 0, false; end
        local realT, realTimers = hud.targeting, hud.petTimers;
        local targeted = {};
        hud.targeting = { set = function (i) targeted[i] = true; end };
        timerReads = 0;
        hud.petTimers = function () timerReads = timerReads + 1; return realTimers(); end
        clicked = true;
        local okDraw, e = pcall(def.draw, { x = 10, y = 10, w = def.w, h = hud.partyHeight(), s = 1, dl = dl });
        clicked = false;
        hud.targeting, W.hit, hud.petTimers = realT, realHit, realTimers;
        if not okDraw then error(e, 0); end
        for i = 1, 5 do eq(texts['Pet' .. i], true, 'Pet' .. i .. ' drawn'); end
        eq(texts['51%'] and texts['55%'] and true, true, "members' pets' HP");
        local once = nText['Carbuncle'];   -- one name, as many draws as its outline takes
        eq(nText['TP 1250'], once, 'TP: yours only');
        eq(nText['80%'], once, 'MP: yours only');
        eq(timerReads, 1, 'the timers: yours only');
        local subs = {};
        for _, id in ipairs(hits) do if id:find('^##xihq_petsub') then subs[id] = true; end end
        local nSub = 0;
        for _ in pairs(subs) do nSub = nSub + 1; end
        eq(nSub, 6, 'six pet rows, each its own');
        eq(targeted[9] and targeted[21] and targeted[25] and true, true, 'clicked: each targeted');
        members, petOf = 1, {};
    end);

    test('a pet gone from the world: no row, though its index stays (dismissed, dead, far, reused)', function ()
        members = 2;
        petOf[2], petName[21] = 21, 'Wyvern';
        local function theirs()
            local list = require('modules.ui.game').party();
            local p = hud.memberPet(list[2]);
            return p and p.name or 'none';
        end
        eq(theirs(), 'Wyvern', 'called');
        flags[21] = 0;
        eq(theirs(), 'none', 'dismissed: its index kept, the entity no longer drawn');
        flags[21] = nil;
        gone[21] = true;
        eq(theirs(), 'none', 'no entity there');
        gone[21] = nil;
        hpOf[21] = 0;
        eq(theirs(), 'none', 'HP 0');
        hpOf[21] = nil;
        statusOf[21] = 2;
        eq(theirs(), 'none', 'dead');
        statusOf[21] = nil;
        posX[21] = 80;
        eq(theirs(), 'none', '80 yalms from its owner: not theirs');
        posX[21] = 30;
        eq(theirs(), 'Wyvern', '30 yalms: theirs');
        posX[21] = nil;
        eq(theirs(), 'Wyvern', 'called again');
        sidOf[21] = 0x1000999;
        eq(theirs(), 'none', 'the index given to another entity');
        sidOf[21] = nil;
        petOf[2] = nil;
        eq(theirs(), 'none', 'released');
        petOf[2] = 21;
        eq(theirs(), 'Wyvern', 'called again after release');
        -- the drawn list: the row goes, and the height with it (you without a pet, nothing recasting)
        pet, job = nil, 'WAR';
        flags[21] = 0;
        eq(hud.partyHeight(), hud.PARTY_ROW * 2 + (hud.partyTitle(2) ~= '' and hud.PARTY_HEAD or 0), 'no pet rows: dismissed');
        flags[21] = nil;
        -- yours too
        pet = { index = 9, name = 'Carbuncle' };
        eq(hud.myPet() ~= nil, true, 'yours: out');
        flags[9] = 0;
        eq(hud.myPet(), nil, 'yours: no longer drawn');
        flags[9] = nil;
        hpOf[9] = 0;
        eq(hud.myPet(), nil, 'yours: HP 0');
        hpOf[9] = nil;
        members, petOf, petName[21], job = 1, {}, nil, 'SMN';
    end);

    test("every pet job's timers; shared recasts once; no pet out: a stand-in row for them; two rows of chips", function ()
        local more = {
            ['Apogee'] = { id = 10, timer = 108 }, ['Mana Cede'] = { id = 11, timer = 71 },
            ['Reward'] = { id = 12, timer = 103 }, ['Call Beast'] = { id = 13, timer = 104 },
            ['Bestial Loyalty'] = { id = 14, timer = 104 },
            ['Call Wyvern'] = { id = 15, timer = 163 }, ['Deep Breathing'] = { id = 16, timer = 164 },
            ['Steady Wing'] = { id = 17, timer = 70 }, ['Spirit Link'] = { id = 18, timer = 162 },
            ['Activate'] = { id = 19, timer = 205 }, ['Deus Ex Automata'] = { id = 20, timer = 205 },
            ['Deactivate'] = { id = 21, timer = 208 }, ['Retrieve'] = { id = 22, timer = 209 },
            ['Repair'] = { id = 23, timer = 206 }, ['Deploy'] = { id = 24, timer = 207 },
        };
        for k, v in pairs(more) do byName[k] = v; end
        local realRecast = AshitaCore.GetMemoryManager;
        local running = {};
        local ids = {};
        local function set(t) running, ids = t, {}; for id in pairs(t) do ids[#ids + 1] = id; end end
        AshitaCore.GetMemoryManager = function (self)
            local m = realRecast(self);
            m.GetRecast = function ()
                return { GetAbilityTimerId = function (_, slot) return ids[slot + 1] or 0; end,
                    GetAbilityTimer = function (_, slot) return (running[ids[slot + 1] or 0] or 0) * 60; end,
                    GetSpellTimer = function () return 0; end };
            end
            return m;
        end
        local function labels()
            local out = {};
            for _, t in ipairs(hud.petTimers()) do out[#out + 1] = t.label .. ' ' .. hud.petTime(t.left); end
            return table.concat(out, ', ');
        end
        job = 'SMN';
        set({ [173] = 42, [174] = 65, [108] = 30, [71] = 300 });
        eq(labels(), 'Rage 42s, Ward 1:05, Apogee 30s, Cede 5:00', 'SMN');
        job = 'BST';
        set({ [102] = 75, [103] = 50, [104] = 200 });
        eq(labels(), 'Ready 15s, Reward 50s, Call 3:20', 'BST: Call Beast and Bestial Loyalty share a recast: once');
        job = 'DRG';
        set({ [162] = 10, [163] = 1100, [164] = 20, [70] = 9 });
        eq(labels(), 'Link 10s, Call 18:20, Breath 20s, Wing 9s', 'DRG');
        job = 'PUP';
        set({ [205] = 900, [206] = 40, [208] = 60, [209] = 5 });
        eq(labels(), 'Repair 40s, Activate 15:00, Deactivate 1:00, Retrieve 5s', 'PUP: Activate and Deus Ex Automata once');
        set({});
        eq(labels(), '', 'nothing recasting');
        -- the wyvern gone, Call Wyvern recasting: a stand-in row under you, its timer on it; alone: the list shows
        job, pet = 'DRG', nil;
        set({ [163] = 1100 });
        local stand = hud.noPetRow();
        eq(stand and stand.none and stand.name, 'No pet', 'a stand-in row');
        eq(def.visible(), true, 'alone, Call Wyvern recasting: shown');
        eq(hud.partyHeight(), hud.PARTY_ROW + hud.PET_SUB, 'you and the stand-in');
        S.party_pet = false;
        eq(def.visible(), false, 'pets off: not shown alone');
        S.party_pet = nil;
        set({});
        eq(hud.noPetRow(), nil, 'nothing recasting: none');
        eq(def.visible(), false, 'nothing recasting: hidden alone');
        pet = { index = 9, name = 'Carbuncle' };
        set({ [163] = 1100 });
        eq(hud.noPetRow(), nil, 'a pet out: its own row, not a stand-in');
        -- drawn: no bars, no click target; the timer with a small s
        pet = nil;
        set({ [163] = 1100, [164] = 20 });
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
        eq(texts['No pet'] and texts['Call'] and texts['18:20'] and texts['Breath'] and texts['20'] and texts['s'] and true, true, 'drawn');
        eq(texts['0%'], nil, 'no HP bar');
        eq(targeted[0], nil, 'the stand-in: nothing to target');
        -- chips: left to right, then a second row; what doesn't fit left out
        local many = {};
        for i = 1, 12 do many[i] = { label = 'Deactivate', left = 3599 }; end
        local chips = hud.petChips(many, 300, 0, 510, 1);
        local rows, perRow = {}, {};
        for _, c in ipairs(chips) do
            rows[c[2]] = true;
            perRow[c[2]] = (perRow[c[2]] or 0) + 1;
            eq(c[3] <= 510, true, 'inside the list');
        end
        local nRows = 0;
        for _ in pairs(rows) do nRows = nRows + 1; end
        eq(nRows, 2, 'two rows');
        eq(#chips < 12 and #chips >= 2, true, 'the rest left out');
        eq(chips[1][4] <= chips[#chips][2] or chips[1][2] == chips[#chips][2], true, 'the second under the first');
        eq(chips[#chips][4] <= hud.PET_SUB, true, 'within the pet row');
        AshitaCore.GetMemoryManager = realRecast;
        for k in pairs(more) do byName[k] = nil; end
        job, pet = 'SMN', nil;
    end);
end);
if not ok then results.fail[#results.fail + 1] = 'setup: ' .. tostring(err); end

for _, k in ipairs(names) do package.loaded[k] = saved[k]; end
AshitaCore = savedCore;
return results;
