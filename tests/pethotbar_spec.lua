-- Tests for pet bars (modules/ui/pethotbar.lua): which bars are pet bars, a layout per pet made from its
-- commands and moves, the no-pet summon list, switching on summon / release / job change, new moves filled in
-- once, Ready charges and maneuvers. The game is a stand-in.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

-- ---------------------------------------------------------------- stand-ins
_G.T = function (t) return t; end
package.loaded['common'] = true;

-- abilities: resource index 0x200 + id
local ABIL = {
    [1] = { 'Assault', 2 }, [2] = { 'Retreat', 2 }, [3] = { 'Release', 2 }, [4] = { "Avatar's Favor", 1 },
    [10] = { 'Fight', 2 }, [11] = { 'Heel', 2 }, [12] = { 'Stay', 2 }, [13] = { 'Leave', 2 }, [14] = { 'Ready', 2, 102 },
    [15] = { 'Reward', 1 }, [16] = { 'Call Beast', 1 }, [17] = { 'Charm', 1 }, [18] = { 'Bestial Loyalty', 1 },
    [20] = { 'Deploy', 2 }, [21] = { 'Retrieve', 2 }, [22] = { 'Deactivate', 2 }, [23] = { 'Repair', 1 },
    [24] = { 'Fire Maneuver', 1 }, [25] = { 'Ice Maneuver', 1 }, [26] = { 'Activate', 1 },
    [30] = { 'Call Wyvern', 1 }, [31] = { 'Spirit Link', 1 }, [32] = { 'Dismiss', 1 },
    [40] = { 'Blood Pact: Rage', 6 }, [41] = { 'Blood Pact: Ward', 9 }, [42] = { 'Astral Flow', 1 },
    [100] = { 'Punch', 6 }, [101] = { 'Fire II', 6 }, [102] = { 'Healing Ruby', 9 }, [103] = { 'Burning Strike', 6 },
    [110] = { 'Foot Kick', 10 }, [111] = { 'Whirl Claws', 10 },
};
local SPELLS = { [296] = { 'Carbuncle', 38 }, [297] = { 'Fenrir', 38 }, [298] = { 'Ifrit', 38 }, [1] = { 'Cure', 33 } };

local known, petKnown, spellsKnown = {}, {}, {};
local main, sub = 15, 0;
local petIdx, petName = 0, '';
local buffs = {};
local readyLeft = 0;
local said = {};

local player = {
    HasAbility = function (_, id) return known[id] == true; end,
    HasPetCommand = function (_, id) return petKnown[id] == true; end,
    HasSpell = function (_, id) return spellsKnown[id] == true; end,
    GetBuffs = function () return buffs; end,
};
local memory = {
    GetPlayer = function () return player; end,
    GetEntity = function ()
        return { GetPetTargetIndex = function () return petIdx; end, GetName = function (_, i) return i == petIdx and petName or 'Me'; end };
    end,
    GetParty = function () return { GetMemberTargetIndex = function () return 1; end }; end,
    GetRecast = function ()
        return { GetAbilityTimerId = function (_, s) return s == 0 and 102 or 0; end,
            GetAbilityTimer = function (_, s) return s == 0 and readyLeft * 60 or 0; end,
            GetSpellTimer = function () return 0; end };
    end,
};
_G.AshitaCore = {
    GetMemoryManager = function () return memory; end,
    GetResourceManager = function ()
        return {
            GetAbilityById = function (_, idx)
                local a = ABIL[idx - 0x200];
                if not a then return nil; end
                return { Id = idx - 0x200, Name = { a[1] }, Type = a[2], RecastTimerId = a[3] or 0 };
            end,
            GetSpellById = function (_, id)
                local s = SPELLS[id];
                return s and { Name = { s[1] }, Skill = s[2] } or nil;
            end,
            GetItemById = function (_, id)
                local names = { [0x2002] = 'Valoredge Head', [0x2022] = 'Sharpshot Frame' };
                return names[id] and { Name = { names[id] } } or nil;
            end,
        };
    end,
    GetChatManager = function () return { QueueCommand = function () end }; end,
};

local open = {};
package.loaded['modules.ui.wm'] = {
    isOpen = function (id) return open[id] == true; end,
    open = function (id) open[id] = true; end,
};

local hb = require('modules.ui.hotbars');
local game = require('modules.ui.game');
game.say = function (m) said[#said + 1] = m; end;
local S = { hotbar = {} };
hb.init(S, function () end);
hb.jobs = function () return main, sub; end;
local pets = require('modules.ui.pethotbar');
local clock = 100;
pets.now = function () return clock; end;

-- the next read of the pet is now (no throttle), and the next look for new moves too
local function tick(secs)
    clock = clock + (secs or 2);
    pets.state.at = -1;
end

local function reset()
    for k in pairs(S) do S[k] = nil; end
    S.hotbar = {};
    known, petKnown, spellsKnown, buffs, open, said = {}, {}, {}, {}, {}, {};
    main, sub, petIdx, petName, readyLeft = 15, 0, 0, '', 0;
    pets.state = { at = -1, nextFill = 0 };
    pets.res, pets.summonList = nil, nil;
    open.hotbar1, open.hotbar2 = true, true;
end

local function names(set)
    local out = {};
    for n = 1, 12 do local s = hb.get(set, n); out[n] = s and s.name or '-'; end
    return table.concat(out, ',');
end

-- ---------------------------------------------------------------- tests

test('first pet job: the first bar that is off becomes the pet bar and is turned on, once', function ()
    reset();
    tick();
    pets.update();
    eq(pets.hidden(3), true, 'no pet out: hidden (the default)');
    petIdx, petName = 0x700, 'Carbuncle';
    tick();
    eq(pets.hidden(3), false, 'a pet out: shown');
    petIdx, petName = 0, '';
    eq(pets.isPetBar(3), true, 'bar 3 is the pet bar');
    eq(open.hotbar3, true, 'turned on');
    eq(said[1], 'Hotbar 3 is your pet bar.');
    pets.setPetBar(3, false);
    tick();
    pets.hidden(3);
    eq(pets.isPetBar(3), false, 'not marked again once you choose');
end);

test('first pet job, as drawn: bar 1 asked if hidden marks the pet bar (no pet bar yet)', function ()
    reset();
    tick();
    eq(pets.hidden(1), false, 'bar 1 shown');
    eq(pets.isPetBar(3), true, 'bar 3 marked from the draw of bar 1');
    eq(open.hotbar3, true, 'and turned on');
    main = 1;
    reset(); main = 1;
    tick();
    eq(pets.hidden(1), false);
    eq(pets.isPetBar(3), false, 'not on a job with no pet');
end);

test('a bar the user already shows is never taken', function ()
    reset();
    open.hotbar3 = true;
    tick();
    pets.update();
    eq(pets.isPetBar(3), false);
    eq(pets.isPetBar(4), true);
end);

test('pet bars are rows in bar order; their set ids', function ()
    reset();
    S.pet_opts = { setup = true };
    pets.setPetBar(5, true);
    pets.setPetBar(2, true);
    eq(pets.row(2), 1); eq(pets.row(5), 2); eq(pets.row(3), nil);
    eq(hb.shown(2), 'pet1', 'shown'); eq(hb.shown(5), 'pet2'); eq(hb.shown(3), 3);
    eq(hb.cycles(2), false, 'a pet bar does not page');
end);

test('no pet out: hidden by default; Summon list and dim show it', function ()
    reset();
    tick();
    eq(pets.noPet(), 'hide');
    eq(pets.hidden(1), false, 'an ordinary bar');
    eq(pets.hidden(3), true, 'the pet bar');
    eq(hb.get('pet1', 1), nil, 'and its slots are empty: its keys do nothing');
    pets.setNoPet('summons'); tick();
    eq(pets.hidden(3), false);
    spellsKnown[296] = true;
    tick();
    eq(hb.get('pet1', 1).name, 'Carbuncle', 'summon list filled');
    pets.setNoPet('dim'); tick();
    eq(pets.hidden(3), false);
    pets.setNoPet('hide'); tick();
    eq(hb.get('pet1', 1), nil, 'hidden again: a filled summon list is not pressed by its keys');
end);

test('no pet job: pet bars hide; ordinary bars are untouched', function ()
    reset();
    main = 1;
    S.pet_opts = { setup = true }; S.pet_bars = { b3 = true };
    tick();
    eq(pets.hidden(3), true);
    eq(pets.hidden(1), false);
    eq(hb.get('pet1', 1), nil);
end);

test('SMN with no avatar: the summons you know (Summon list)', function ()
    reset();
    pets.setNoPet('summons');
    spellsKnown[296], spellsKnown[298] = true, true;
    tick();
    eq(names('pet1'), 'Carbuncle,Ifrit,-,-,-,-,-,-,-,-,-,-');
end);

local function strip()
    local out = {};
    for n = 1, 10 do local v = hb.get('strip', n); out[n] = v and v.name or '-'; end
    return table.concat(out, ',');
end

test('SMN: the pacts on the pet bar (Rage, then Ward), after the server lists them; the menus never', function ()
    reset();
    for _, id in ipairs({ 1, 2, 3, 42 }) do known[id] = true; end
    tick();
    petIdx, petName = 0x700, 'Ifrit';
    for _, id in ipairs({ 40, 41, 100, 101, 102 }) do petKnown[id] = true; end
    tick(0.3);
    hb.get('pet1', 1);
    eq(pets.state.key, 'SMN:Ifrit');
    eq(names('pet1'), '-,-,-,-,-,-,-,-,-,-,-,-', 'nothing yet: the moves follow the pet');
    tick(2);
    eq(names('pet1'), 'Punch,Fire II,Healing Ruby,-,-,-,-,-,-,-,-,-', 'no Blood Pact: Rage / Ward, no commands');
    eq(hb.get('pet1', 1).kind, 'pet', 'a pact is sent with /pet');
end);

test('the buttons above the pet bar: what every pet of the job shares, once each', function ()
    reset();
    for _, id in ipairs({ 1, 2, 3, 42 }) do known[id] = true; end
    petIdx, petName = 0x700, 'Ifrit';
    tick(); pets.update(); tick(); pets.update();
    eq(strip(), 'Assault,Retreat,Release,Astral Flow,-,-,-,-,-,-');
    eq(pets.hasStrip(3), true, 'over the first pet bar');
    eq(pets.stripCount(false), 4); eq(pets.stripCount(true), 5, 'one more while dragging');
    eq(hb.get('strip', 1).kind, 'pet', 'Assault: /pet'); eq(hb.get('strip', 4).kind, 'ja', 'Astral Flow: /ja');
    hb.put('strip', 2, nil);
    tick(); pets.update();
    eq(strip(), 'Assault,-,Release,Astral Flow,-,-,-,-,-,-', 'one taken off stays off');
    petIdx, petName = 0x701, 'Garuda';
    tick(); pets.update(); tick(); pets.update();
    eq(strip(), 'Assault,-,Release,Astral Flow,-,-,-,-,-,-', 'the same for every avatar');
    hb.put(1, 1, hb.get('strip', 1)); hb.put('strip', 1, nil);
    eq(hb.get(1, 1).name, 'Assault', 'dragged to a job bar');
end);

test('buttons off: none, and the commands are not put on the pet bar (you place them)', function ()
    reset();
    for _, id in ipairs({ 1, 2, 3 }) do known[id] = true; end
    pets.setStrip(false);
    petIdx, petName = 0x700, 'Ifrit';
    petKnown[100] = true;
    tick(); pets.update(); tick(); pets.update();
    eq(pets.hasStrip(3), false);
    eq(names('pet1'), 'Punch,-,-,-,-,-,-,-,-,-,-,-');
    pets.setStrip(true);
    tick(); pets.update();
    eq(pets.hasStrip(3), true);
    pets.setStrip(false);
    tick(); pets.update();
    eq(names('pet1'), 'Punch,-,-,-,-,-,-,-,-,-,-,-', 'nothing moved back');
end);

test('the buttons above a hotbar of your choice: the first pet bar to start, any bar, or none; left to start', function ()
    reset();
    for _, id in ipairs({ 1, 2, 3 }) do known[id] = true; end
    pets.setPetBar(3, true); pets.setPetBar(4, true);
    petIdx, petName = 0x700, 'Ifrit';
    tick(); pets.update(); tick(); pets.update();
    eq(pets.stripBar(), 3, 'the first pet bar');
    eq(pets.hasStrip(3), true); eq(pets.hasStrip(4), false);
    pets.setStripBar(4);
    eq(pets.hasStrip(3), false); eq(pets.hasStrip(4), true, 'the second pet bar');
    eq(strip(), 'Assault,Retreat,Release,-,-,-,-,-,-,-', 'the same buttons, over another bar');
    pets.setStripBar(1);
    eq(pets.hasStrip(1), true, 'a bar that is not a pet bar');
    eq(pets.stripSet(1), 'strip'); eq(pets.stripSet(3), nil);
    petIdx, petName = 0, '';
    tick(); pets.update();
    eq(pets.hasStrip(1), false, 'no pet out: hidden, as the pet bars');
    pets.setNoPet('summons');
    eq(pets.hasStrip(1), true, 'pet bars kept up: so are they');
    pets.setStripBar(0);
    eq(pets.stripOn(), false); eq(pets.hasStrip(1), false); eq(pets.hasStrip(3), false);
    eq(pets.stripAlign(), 'left');
    pets.setStripAlign('right'); eq(pets.stripAlign(), 'right');
    pets.setStripAlign('centre'); eq(pets.stripAlign(), 'centre');
    S.pet_opts = { setup = true, strip = false };   -- the one switch from before: off
    eq(pets.stripBar(), 0);
    S.pet_opts = { setup = true, strip_bars = { b4 = true } };   -- a switch on each pet bar: the first on
    eq(pets.stripBar(), 4);
    S.pet_opts = { setup = true, strip_bars = { b3 = false } };
    eq(pets.stripBar(), 0);
end);

test('a layout from before the buttons: its shared commands and the menus taken off, once', function ()
    reset();
    S.pet_opts = { setup = true }; S.pet_bars = { b3 = true };
    S.pet_layouts = { ['SMN:Carbuncle'] = {
        r1s1 = { kind = 'pet', id = 1, name = 'Assault' }, r1s2 = { kind = 'pet', id = 40, name = 'Blood Pact: Rage' },
        r1s3 = { kind = 'pet', id = 100, name = 'Punch' } } };
    petIdx, petName = 0x700, 'Carbuncle';
    tick(); pets.update(); tick(); pets.update();
    eq(names('pet1'), '-,-,Punch,-,-,-,-,-,-,-,-,-');
    hb.put('pet1', 1, { kind = 'pet', id = 1, name = 'Assault' });
    tick(); pets.update();
    eq(hb.get('pet1', 1).name, 'Assault', 'put back by you: kept');
end);

test('a new pact later goes in the first empty slot, once; one you take off stays off', function ()
    reset();
    petIdx, petName = 0x700, 'Ifrit';
    petKnown[100], petKnown[101] = true, true;
    tick(); hb.get('pet1', 1); tick();
    eq(names('pet1'), 'Punch,Fire II,-,-,-,-,-,-,-,-,-,-');
    hb.put('pet1', 1, nil);   -- Punch off
    petKnown[103] = true;     -- Burning Strike, a level later
    tick();
    eq(names('pet1'), 'Burning Strike,Fire II,-,-,-,-,-,-,-,-,-,-');
    tick();
    eq(names('pet1'), 'Burning Strike,Fire II,-,-,-,-,-,-,-,-,-,-', 'Punch not put back');
end);

test('each avatar keeps its own layout; release shows the summons again (Summon list)', function ()
    reset();
    pets.setNoPet('summons');
    known[1] = true;
    spellsKnown[298] = true;
    petIdx, petName = 0x700, 'Ifrit';
    tick(); hb.get('pet1', 1); tick();
    hb.put('pet1', 12, { kind = 'ma', id = 1, name = 'Cure' });
    petIdx, petName = 0, '';
    tick();
    eq(hb.get('pet1', 1).name, 'Ifrit', 'no pet: summons');
    petIdx, petName = 0x701, 'Garuda';
    tick(); hb.get('pet1', 1); tick();
    eq(hb.get('pet1', 12), nil, 'Garuda has its own');
    petIdx, petName = 0x700, 'Ifrit';
    tick();
    eq(hb.get('pet1', 12).name, 'Cure', 'Ifrit remembered');
end);

test('a pet whose name is still loading keeps the bar as it was', function ()
    reset();
    petIdx, petName = 0x700, 'Ifrit';
    tick(); pets.update();
    petName = '';
    tick(); pets.update();
    eq(pets.state.key, 'SMN:Ifrit');
end);

test('no pet: dim shows the last pet greyed, hide hides', function ()
    reset();
    petIdx, petName = 0x700, 'Ifrit';
    petKnown[100] = true;
    tick(); hb.get('pet1', 1); tick(); pets.update();
    petIdx, petName = 0, '';
    pets.setNoPet('dim');
    tick();
    eq(hb.get('pet1', 1).name, 'Punch', 'the last pet');
    eq(pets.dimmed(), true);
    eq(pets.unusable(game.resolve(hb.get('pet1', 1))), true, 'no pet: greyed');
    pets.setNoPet('hide');
    tick();
    eq(pets.hidden(3), true);
end);

test('BST: the jug pet\'s Ready moves on the bar, its commands on the buttons; Ready charges', function ()
    reset();
    main = 9;
    pets.setNoPet('summons');
    for _, id in ipairs({ 10, 11, 12, 13, 14, 15, 16, 17 }) do known[id] = true; end
    tick();
    eq(names('pet1'), 'Call Beast,Charm,-,-,-,-,-,-,-,-,-,-', 'no pet');
    petIdx, petName = 0x700, 'CourierCarrie';
    petKnown[14], petKnown[110], petKnown[111] = true, true, true;
    tick(); hb.get('pet1', 1); tick();
    eq(names('pet1'), 'Foot Kick,Whirl Claws,-,-,-,-,-,-,-,-,-,-', 'no Ready (a menu)');
    eq(strip(), 'Fight,Heel,Stay,Leave,Reward,-,-,-,-,-');
    eq(pets.state.key, 'BST:CourierCarrie');
    readyLeft = 40;   -- 3 charges of 30 s: 40 s to full is one left
    local kick = game.resolve(hb.get('pet1', 1));
    eq(pets.badge(kick), '1', 'charges');
    eq(pets.badge(game.resolve(hb.get('strip', 1))), nil, 'Fight uses none');
    eq(pets.hasCharge(kick), true, 'a charge left: no recast sweep');
    readyLeft = 75;
    eq(pets.unusable(kick), true, 'no charge');
    eq(pets.hasCharge(kick), false, 'no charge: the sweep shows the next one');
    readyLeft = 0;
    eq(pets.badge(kick), '3');
    eq(pets.unusable(kick), false);
    petKnown[111] = nil;
    eq(pets.unusable(game.resolve(hb.get('pet1', 2))), true, 'a move this pet lacks');
end);

test('a support job pet: WAR/BST charms into the BST layouts', function ()
    reset();
    main, sub = 1, 9;
    known[17] = true;
    tick(); pets.update();
    eq(pets.state.job, 'BST');
    petIdx, petName = 0x700, 'Forest Hare';
    tick(); pets.update();
    eq(pets.state.key, 'BST:Forest Hare');
end);

test('PUP: head and frame from 0x044 pick the layout; a new frame starts from that head\'s last', function ()
    reset();
    main = 18;
    pets.setNoPet('summons');
    for _, id in ipairs({ 20, 21, 22, 23, 24, 25, 26 }) do known[id] = true; end
    local function pkt(head, frame)
        local b = { 0x44, 0, 0, 0, 18, 0, 0, 0, head, frame, 0, 0 };
        local s = {};
        for i, v in ipairs(b) do s[i] = string.char(v); end
        pets.packet_in({ id = 0x044, data = table.concat(s) });
    end
    tick();
    eq(names('pet1'), 'Activate,-,-,-,-,-,-,-,-,-,-,-', 'no automaton');
    pkt(2, 0x22);
    petIdx, petName = 0x700, 'Bobby';
    tick(); hb.get('pet1', 1); tick();
    eq(pets.state.key, 'PUP:Valoredge/Sharpshot');
    eq(pets.label(pets.state.key), 'Valoredge / Sharpshot');
    eq(names('pet1'), 'Fire Maneuver,Ice Maneuver,-,-,-,-,-,-,-,-,-,-');
    eq(strip(), 'Deploy,Retrieve,Deactivate,Repair,-,-,-,-,-,-');
    hb.put('pet1', 12, { kind = 'ma', id = 1, name = 'Cure' });
    pkt(2, 0x20);
    tick(); hb.get('pet1', 1);
    eq(pets.state.key, 'PUP:Valoredge/Frame 32');
    eq(hb.get('pet1', 12).name, 'Cure', 'from the last Valoredge layout');
    buffs = { 300, 300, 301 };
    eq(pets.badge(game.resolve(hb.get('pet1', 1))), '2', 'two Fire Maneuvers up');
    eq(pets.badge(game.resolve(hb.get('pet1', 2))), '1');
end);

test('DRG: one wyvern layout; no wyvern: Call Wyvern', function ()
    reset();
    main = 14;
    pets.setNoPet('summons');
    for _, id in ipairs({ 30, 31, 32 }) do known[id] = true; end
    tick();
    eq(names('pet1'), 'Call Wyvern,-,-,-,-,-,-,-,-,-,-,-');
    petIdx, petName = 0x700, 'Puff';
    tick(); hb.get('pet1', 1); tick();
    eq(pets.state.key, 'DRG:wyvern');
    eq(names('pet1'), '-,-,-,-,-,-,-,-,-,-,-,-');
    eq(strip(), 'Spirit Link,Dismiss,-,-,-,-,-,-,-,-');
end);

test('a second pet bar shows row 2: what did not fit in row 1', function ()
    reset();
    S.pet_opts = { setup = true };
    pets.setPetBar(3, true); pets.setPetBar(4, true);
    petIdx, petName = 0x700, 'Ifrit';
    tick(); hb.get('pet1', 1); tick();
    for n = 1, 12 do hb.put('pet1', n, { kind = 'ma', id = 1, name = 'Cure' }); end
    petKnown[100] = true;
    tick();
    eq(hb.get('pet2', 1).name, 'Punch', 'row 1 full: row 2');
end);

test('reset builds the defaults again; copy from puts another pet\'s layout on', function ()
    reset();
    petKnown[100] = true;
    petIdx, petName = 0x700, 'Ifrit';
    tick(); hb.get('pet1', 1); tick();
    hb.put('pet1', 1, nil);
    pets.reset();
    eq(hb.get('pet1', 1).name, 'Punch');
    petIdx, petName = 0x701, 'Garuda';
    tick(); hb.get('pet1', 1); tick();
    hb.put('pet1', 5, { kind = 'ma', id = 1, name = 'Cure' });
    petIdx, petName = 0x700, 'Ifrit';
    tick();
    eq(pets.copyFrom('SMN:Garuda'), true);
    eq(hb.get('pet1', 5).name, 'Cure');
    eq(pets.label('SMN:none'), 'No pet (SMN)');
end);

test('a pet slot dragged onto a job bar and back: the two sets swap', function ()
    reset();
    petKnown[100] = true;
    petIdx, petName = 0x700, 'Ifrit';
    tick(); hb.get('pet1', 1); tick();
    local a = hb.get('pet1', 1);
    local other = hb.get(1, 1);
    hb.put(1, 1, a); hb.put('pet1', 1, other);
    eq(hb.get(1, 1).name, 'Punch', 'on the job bar');
    eq(hb.get('pet1', 1), nil, 'gone from the pet bar');
end);

test('the job sets never hold pet slots, and Clear leaves the pet layouts', function ()
    reset();
    petKnown[100] = true;
    petIdx, petName = 0x700, 'Ifrit';
    tick(); hb.get('pet1', 1); tick();
    hb.clear();
    eq(hb.get('pet1', 1).name, 'Punch');
end);

return results;
