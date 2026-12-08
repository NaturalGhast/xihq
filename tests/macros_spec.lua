-- Tests for macros (modules/ui/macrolang.lua): reading a macro's lines, /call, /if, placeholders, /first,
-- /gear, /slot, the limits, Preview and the checks. The game is a stand-in world.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end
local function truthy(v, what) if not v then error((what or 'value') .. ': expected true', 2); end end

_G.T = function (t) return t; end
package.loaded['common'] = true;

local ml = require('modules.ui.macrolang');

-- ---------------------------------------------------------------- the stand-in world
local macros, sent, said, state;
local function world()
    local w = {};
    w.say = function (s) said[#said + 1] = s; end
    w.send = function (cmd) sent[#sent + 1] = cmd; end
    w.use = function (a) sent[#sent + 1] = '(use) ' .. a.name; end
    w.ran = function () end
    w.branch = function () end
    w.macroText = function (id) return macros[id] and macros[id].text or nil; end
    w.macroName = function (id) return macros[id] and macros[id].name or nil; end
    w.findMacro = function (name)
        local found;
        for id, m in pairs(macros) do
            if m.name:lower() == name:lower() then
                if found then return nil, ('Two macros are named %s.'):format(name); end
                found = id;
            end
        end
        if not found then return nil, ('No macro named %s.'):format(name); end
        return found;
    end
    w.blocked = function (id) return macros[id] and macros[id].blocked or nil; end
    w.pet = function () return state.pet and { name = state.pet, index = 1800 } or nil; end
    w.petHas = function (id) return state.knows[id] == true; end
    w.hasMove = function (m) return state.knows[m.id] == true; end
    w.moveName = function () return nil; end
    w.head = function () return state.head; end
    w.frame = function () return state.frame; end
    w.job = function () return state.job; end
    w.sub = function () return state.sub; end
    w.buff = function (n) return state.buffs[n:lower()] == true; end
    w.stat = function (k) return state.stats[k]; end
    w.maneuvers = function (el) return el and (state.man[el:lower()] or 0) or state.manAll or 0; end
    w.ready = function (n) return state.ready[n:lower()] == true; end
    w.readyCmd = function (_, n) return state.ready[n:lower()] == true; end
    w.commandFor = function (n) return ('/ja "%s" <me>'):format(n); end
    w.targetFor = function (verb, name)
        local m = ml.moveByName(name);
        if m then return m.class == 'ward' and '<me>' or '<t>'; end
        if verb == 'ma' then return '<me>'; end
        return nil;
    end
    w.target = function () return state.target or 'none'; end
    w.skillchain = function (p) if not state.sc then return nil; end if not p or p:lower() == state.sc:lower() then return {}; end return nil; end
    w.burst = function (e) return state.burst ~= nil and e:lower() == state.burst:lower(); end
    w.day = function () return state.day or 0; end
    w.weather = function () return state.weather; end
    w.gearNow = function () return state.gearNow; end
    w.gearSet = function (what, run)
        if what:lower() == 'before' then if run and run.gearBefore then return run.gearBefore; end return nil, 'No gear set before this macro.'; end
        if tonumber(what) then return tonumber(what); end
        local n = state.sets[what:lower()];
        if n then return n; end
        return nil, ('No gear set "%s".'):format(what);
    end
    w.slot = function (bar, n)
        local a = state.slots[tostring(bar) .. ':' .. n];
        if not a then return nil, 'empty'; end
        return a;
    end
    w.cancelNow = function () return state.cancel == true; end
    return w;
end

local W;
local clock = 0;
ml.now = function () return clock; end
local function reset()
    macros, sent, said = {}, {}, {};
    ml.said = {};
    state = { knows = {}, buffs = {}, stats = { mp = 500, tp = 0, hpp = 100, mpp = 100, level = 75 }, ready = {}, man = {},
        sets = { ['bp delay'] = 41, ['bp physical'] = 42, ['bp magical'] = 43, ['bp ward'] = 44, idle = 40 }, slots = {} };
    clock = 0;
    W = world();
    ml.world = function () return W; end
    ml.stopAll();
end
local function know(...) for _, id in ipairs({ ... }) do state.knows[id] = true; end end

-- runs a text to its end (or t seconds): the commands sent, in order, each with the time it went out
local function runText(text, args, upto)
    local run = ml.newRun(text, 'Test', nil, args, W, 0);
    local out = {};
    local before = #sent;
    for t = 0, (upto or 70) * 10 do
        clock = t / 10;
        ml.step(run, clock);
        while #sent > before do before = before + 1; out[#out + 1] = { t = clock, cmd = sent[before] }; end
        if run.done then break; end
    end
    ml.flushSaid();   -- what it said: the frame after
    return out, run;
end
local function cmds(out) local t = {}; for _, r in ipairs(out) do t[#t + 1] = r.cmd; end return table.concat(t, ' ; '); end

-- ---------------------------------------------------------------- reading
test('a server\'s commands (!squad attack) and lines with no / go out as typed', function ()
    reset();
    local out = runText('!squad attack\n!squad stop <wait 1>\ncamp setup');
    eq(cmds(out), '!squad attack ; !squad stop ; camp setup', 'each line as it is');
    local list = ml.check('!squad attack\n!squad stop\ncamp setup', nil, W);
    eq(#list, 1, 'only the chat line is flagged');
    eq(list[1].n .. ' ' .. tostring(list[1].warn), '3 true', 'camp setup: a warning, not an error');
    eq(ml.blocking('!squad attack\n!squad stop\ncamp setup', nil, W), nil, 'nothing red: it runs');
end);

test('plain lines parse as sends and waits', function ()
    local p = ml.parse('/ma "Cure" <t>\n/wait 2\n/ja Provoke <t> <wait 1>\n');
    eq(#p.errors, 0, 'errors');
    eq(p.lines[1].op, 'send'); eq(p.lines[2].op, 'wait'); eq(p.lines[2].secs, 2);
    eq(p.lines[3].after, 1, 'inline wait'); eq(p.lines[3].text, '/ja Provoke <t>');
end);

test('block errors by line', function ()
    local p = ml.parse('/if pet\n/pet Punch');
    eq(p.errors[1].n, 1); truthy(p.errors[1].msg:find('without /end'));
    p = ml.parse('/else');
    truthy(p.errors[1].msg:find('without /if'));
    p = ml.parse('/if pet\n/else\n/elif pet\n/end');
    eq(p.errors[1].n, 3); truthy(p.errors[1].msg:find('after /else'));
    p = ml.parse('/end');
    truthy(p.errors[1].msg:find('/end without /if'));
end);

test('bad lines are errors', function ()
    eq(#ml.parse('/slot 11 1').errors, 1, 'bar 11');
    eq(#ml.parse('/slot 3 13').errors, 1, 'slot 13');
    eq(#ml.parse('/slot pet 4').errors, 0, 'pet bar');
    eq(#ml.parse('/if mp>=lots\n/end').errors, 1, 'a number');
    eq(#ml.parse('/if flavour=good\n/end').errors, 1, 'no such condition');
    eq(#ml.parse('/if $1 is tasty\n/end').errors, 1, 'no such kind');
    eq(#ml.parse('/if mp>=$2\n/end').errors, 0, 'an argument');
    eq(#ml.parse('/wait\n').errors, 1, '/wait with no seconds');
end);

-- ---------------------------------------------------------------- running
test('lines go out one a frame, waits hold the rest', function ()
    reset();
    local out = runText('/echo a\n/echo b\n/wait 2\n/echo c <wait 1>\n/echo d');
    eq(cmds(out), '/echo a ; /echo b ; /echo c ; /echo d');
    eq(out[1].t, 0); eq(out[2].t, 0.1, 'next frame'); eq(out[3].t, 2.1); eq(out[4].t, 3.1);
end);

test('/if takes the first branch that holds, checked when reached', function ()
    reset();
    state.pet = 'Ifrit';
    local text = '/if pet=Carbuncle\n/echo c\n/elif pet=Ifrit,Ramuh\n/echo i\n/else\n/echo x\n/end\n/echo after';
    eq(cmds(runText(text)), '/echo i ; /echo after');
    state.pet = 'Titan';
    eq(cmds(runText(text)), '/echo x ; /echo after');
    state.pet = nil;
    eq(cmds(runText('/if not pet\n/echo none\n/end')), '/echo none');
end);

test('a condition after a wait reads the game then', function ()
    reset();
    local run = ml.newRun('/ja "Astral Flow" <me> <wait 1>\n/if buff=Astral Flow\n/echo up\n/else\n/echo down\n/end', 'T', nil, nil, W, 0);
    ml.step(run, 0);
    state.buffs['astral flow'] = true;   -- it went up meanwhile
    for t = 1, 20 do ml.step(run, t / 10); end
    eq(sent[2], '/echo up');
end);

test('and, or, not, numbers, lists', function ()
    reset();
    state.job, state.sub = 'SMN', 'WHM';
    state.stats.mp, state.stats.tp = 120, 1500;
    truthy(ml.cond('job=SMN and sub=WHM', W), 'and');
    truthy(not ml.cond('job=BST and mp>100', W), 'and false');
    truthy(ml.cond('job=BST or mp>100', W), 'or');
    truthy(ml.cond('not job=BST', W), 'not');
    truthy(ml.cond('tp>=1000 and mp<200', W), 'numbers');
    truthy(ml.cond('job!=WAR,MNK', W), '!= list');
    state.target = 'enemy';
    truthy(ml.cond('target=enemy,npc', W), 'target');
    state.sc = 'Fusion';
    truthy(ml.cond('skillchain', W)); truthy(ml.cond('skillchain=Fusion', W)); truthy(not ml.cond('skillchain=Gravitation', W));
    state.burst = 'Fire';
    truthy(ml.cond('burst=Fire', W));
    state.day = 3;
    truthy(ml.cond('day=Windsday', W));
    state.man.fire = 2;
    truthy(ml.cond('maneuvers.Fire>=2', W)); truthy(not ml.cond('maneuvers.Fire>=3', W));
    state.ready.apogee = true;
    truthy(ml.cond('ready=Apogee', W));
    state.head, state.frame = 'Valoredge', 'Sharpshot';
    truthy(ml.cond('head=Valoredge and frame=Sharpshot', W));
end);

-- ---------------------------------------------------------------- placeholders
test('<bp.rage.1> follows the avatar out', function ()
    reset();
    know(513, 544, 624);
    state.pet = 'Carbuncle'; eq(ml.expand('/pet "<bp.rage.1>" <t>', {}, W), '/pet "Poison Nails" <t>');
    state.pet = 'Ifrit'; eq(ml.expand('<bp.rage.1>', {}, W), 'Punch');
    state.pet = 'Ramuh'; eq(ml.expand('<bp.rage.1>', {}, W), 'Shock Strike');
end);

test('positions are fixed by learn level, learned or not', function ()
    reset();
    state.pet = 'Ifrit';
    know(544, 545);
    local v, why = ml.expand('<bp.rage.3>', {}, W);
    eq(v, nil); eq(why, 'Ifrit: Rage 3 not learned yet.');
    know(546);
    eq(ml.expand('<bp.rage.3>', {}, W), 'Burning Strike');
    eq(ml.expand('<bp.rage.last>', {}, W), 'Burning Strike');
    eq(select(2, ml.expand('<bp.rage.9>', {}, W)), 'Ifrit has no Rage 9.');
    eq(ml.expand('<bp.astral>', {}, W), 'Inferno');
    know(548);
    eq(ml.expand('<bp.ward.1>', {}, W), 'Crimson Howl');
    eq(#ml.pacts('Ifrit', 'rage'), 8, "Ifrit's Rage (not Inferno)");
    eq(ml.pacts('Carbuncle', 'ward')[6].name, 'Pacifying Ruby');
end);

test('no pet, a spirit: the run stops', function ()
    reset();
    eq(select(2, ml.expand('<bp.rage.1>', {}, W)), 'No pet.');
    state.pet = 'Fire Spirit';
    eq(select(2, ml.expand('<bp.rage.1>', {}, W)), 'Fire Spirit has no Blood Pacts.');
    local out, run = runText('/gear "BP Delay"\n/pet <bp.rage.1>\n/gear Idle');
    eq(cmds(out), '/equipset 41', 'stopped at the pact');
    eq(run.why, 'Fire Spirit has no Blood Pacts.');
end);

test('Ready moves by position, of the pet out', function ()
    reset();
    state.pet = 'CourierCarrie';
    know(693, 695, 694);
    eq(ml.expand('<ready.1>', {}, W), 'Bubble Shower');
    eq(ml.expand('<ready.3>', {}, W), 'Big Scissors');
    eq(ml.expand('<ready.last>', {}, W), 'Big Scissors');
end);

test('{choice} by pet, *, empty skips, none stops', function ()
    reset();
    state.pet = 'Ifrit';
    eq(ml.expand('/pet {Carbuncle: Poison Nails | Ifrit, Ramuh: Punch | *: Assault} <t>', {}, W), '/pet Punch <t>');
    state.pet = 'Titan';
    eq(ml.expand('{Carbuncle: a | *: b}', {}, W), 'b');
    eq(select(2, ml.expand('{Carbuncle: a}', {}, W)), 'No choice for Titan.');
    local _, _, skip = ml.expand('/equip ammo {Ifrit: "Epitaph" | *: }', {}, W);
    truthy(skip, 'an empty choice');
    eq(cmds(runText('/equip ammo {Ifrit: "Epitaph" | *: }\n/echo on')), '/echo on');
    state.pet, state.head, state.frame = 'Automaton', 'Valoredge', 'Sharpshot';
    eq(ml.expand('{Valoredge/Sharpshot: Fire Maneuver | *: Light Maneuver}', {}, W), 'Fire Maneuver');
    eq(ml.expand('{{literal} $$5', {}, W), '{literal} $5');
end);

test('<spirit.day> and <spirit.weather>', function ()
    reset();
    state.day = 3;
    eq(ml.expand('<spirit.day>', {}, W), 'Air Spirit');
    state.weather = 'Lightning';
    eq(ml.expand('<spirit.weather>', {}, W), 'Thunder Spirit');
end);

test('other <...> go to the game untouched', function ()
    reset();
    eq(ml.expand('/ma "Cure" <stnpc>', {}, W), '/ma "Cure" <stnpc>');
end);

-- ---------------------------------------------------------------- /call
local PACT = table.concat({
    '/gear "BP Delay"', '/pet $1 <wait 1>', '/if $1 is physical', '/gear "BP Physical" <wait 4>',
    '/elif $1 is magical', '/gear "BP Magical" <wait 6>', '/else', '/gear "BP Ward" <wait 2>', '/end', '/gear Idle' }, '\n');

test('one Pact macro for every avatar', function ()
    reset();
    macros[1] = { name = 'Pact', text = PACT };
    know(513, 516, 514, 544);
    state.pet = 'Carbuncle';
    local out = runText('/call Pact <bp.rage.1>');
    eq(cmds(out), '/equipset 41 ; /pet "Poison Nails" <t> ; /equipset 42 ; /equipset 40');
    eq(out[3].t, out[2].t + 1, 'damage set after the pact');
    eq(out[4].t, out[3].t + 4, 'idle after the physical wait');
    eq(cmds(runText('/call Pact "Shining Ruby"')), '/equipset 41 ; /pet "Shining Ruby" <me> ; /equipset 44 ; /equipset 40');
    eq(cmds(runText('/call Pact Meteorite')), '/equipset 41 ; /pet "Meteorite" <t> ; /equipset 43 ; /equipset 40');
    state.pet = 'Ifrit';
    eq(cmds(runText('/call Pact <bp.rage.1>')), '/equipset 41 ; /pet "Punch" <t> ; /equipset 42 ; /equipset 40');
end);

test('a called macro without its argument stops', function ()
    reset();
    macros[1] = { name = 'Pact', text = PACT };
    local out, run = runText('/call Pact');
    eq(cmds(out), '/equipset 41');
    eq(run.why, '$1 is missing.');
end);

test('calls nest 4 deep, never back into themselves', function ()
    reset();
    for i = 1, 6 do macros[i] = { name = 'M' .. i, text = '/echo ' .. i .. '\n/call M' .. (i + 1) }; end
    local _, run = runText('/call M1');
    eq(#sent, 4, 'four levels ran');
    eq(run.why, 'Too many nested calls (M5).');
    reset();
    macros[1] = { name = 'A', text = '/echo a\n/call B' };
    macros[2] = { name = 'B', text = '/echo b\n/call A' };
    local r = ml.newRun('/call A', 'Top', nil, nil, W, 0);
    for t = 0, 10 do ml.step(r, t / 10); end
    eq(r.why, 'A calls back into itself (via B).');
    reset();
    macros[1] = { name = 'Self', text = '/echo s\n/call Self' };
    local r2 = ml.newRun('/call Self', 'Top', nil, nil, W, 0);
    for t = 0, 10 do ml.step(r2, t / 10); end
    eq(r2.why, 'Self calls itself.');
end);

test('a missing or doubled macro, a blocked one', function ()
    reset();
    local _, run = runText('/call Nope');
    eq(run.why, 'No macro named Nope.');
    macros[1] = { name = 'Twin', text = '' }; macros[2] = { name = 'twin', text = '' };
    _, run = runText('/call Twin');
    eq(run.why, 'Two macros are named Twin.');
    reset();
    macros[1] = { name = 'Cd', text = '/echo x', blocked = 'Cd is not ready (5s).' };
    _, run = runText('/call Cd\n/echo after');
    eq(run.why, 'Cd is not ready (5s).');
    eq(#sent, 0);
end);

test('a call waits out before the line after it', function ()
    reset();
    macros[1] = { name = 'Two', text = '/echo a\n/wait 3\n/echo b' };
    local out = runText('/call Two\n/echo c');
    eq(cmds(out), '/echo a ; /echo b ; /echo c');
    truthy(out[3].t >= 3, 'after the call');
end);

-- ---------------------------------------------------------------- /first, /gear, /slot, /stop
test('/first sends the first that is ready', function ()
    reset();
    state.ready['mana cede'] = true;
    eq(cmds(runText('/first /ja "Apogee" <me> | /ja "Mana Cede" <me>')), '/ja "Mana Cede" <me>');
    state.ready.apogee = true;
    eq(cmds(runText('/first Apogee | Mana Cede')), '/ja "Apogee" <me>');
    reset();
    local out = runText('/first Apogee | Mana Cede\n/echo on');
    eq(cmds(out), '/echo on'); eq(said[1], 'Nothing ready.');
    reset();
    macros[1] = { name = 'Fallback', text = '/echo fb' };
    eq(cmds(runText('/first Apogee | /call Fallback')), '/echo fb');
end);

test('/gear by name, number and before', function ()
    reset();
    state.gearNow = 12;
    eq(cmds(runText('/gear "BP Delay"\n/gear 7\n/gear before')), '/equipset 41 ; /equipset 7 ; /equipset 12');
    local _, run = runText('/gear Nope');
    eq(run.why, 'No gear set "Nope".');
    eq(cmds(runText('/gear {Ifrit: "BP Magical" | *: "BP Physical"}')), '/equipset 42');
end);

test('/slot presses what the slot shows; a macro there is a call', function ()
    reset();
    state.slots['3:5'] = { kind = 'ja', name = 'Provoke' };
    eq(cmds(runText('/slot 3 5')), '(use) Provoke');
    macros[9] = { name = 'Inner', text = '/echo inner' };
    state.slots['pet1:2'] = { kind = 'macro', id = 9, name = 'Inner' };
    eq(cmds(runText('/slot pet 2')), '/echo inner');
    local _, run = runText('/slot 1 1');
    eq(run.why, 'empty');
end);

test('/stop ends the run', function ()
    reset();
    eq(cmds(runText('/echo a\n/if not pet\n/stop\n/end\n/echo b')), '/echo a');
end);

-- ---------------------------------------------------------------- limits
test('at most 30 commands a run', function ()
    reset();
    local t = {};
    for i = 1, 40 do t[#t + 1] = '/echo ' .. i; end
    local out, run = runText(table.concat(t, '\n'));
    eq(#out, 30); truthy(run.why:find('30 commands'));
end);

test('at most 60 seconds a run', function ()
    reset();
    local out, run = runText('/echo a\n/wait 70\n/echo b', nil, 80);
    eq(cmds(out), '/echo a'); eq(run.why, 'Test: stopped, a wait would pass 60 seconds.');
end);

test('a macro still running is not started again; 4 at once', function ()
    reset();
    for i = 1, 6 do macros[i] = { name = 'R' .. i, text = '/echo ' .. i .. '\n/wait 5\n/echo done' }; end
    truthy(ml.start(1));
    eq(select(1, ml.start(1)), false); eq(said[#said], 'R1 is running.');
    truthy(ml.start(2)); truthy(ml.start(3)); truthy(ml.start(4));
    eq(select(1, ml.start(5)), false); eq(said[#said], 'Too many macros running.');
    eq(ml.stopAll(), 4);
    truthy(ml.start(5), 'room again');
end);

test('a name of more than one word goes quoted', function ()
    eq(ml.quoteName('/pet Healing Ruby <me>'), '/pet "Healing Ruby" <me>');
    eq(ml.quoteName('/ma Cure II'), '/ma "Cure II"');
    eq(ml.quoteName('/pet "Healing Ruby" <me>'), '/pet "Healing Ruby" <me>');
    eq(ml.quoteName('/ja Provoke <t>'), '/ja Provoke <t>');
    eq(ml.quoteName('/echo two words'), '/echo two words');
    reset();
    macros[1] = { name = 'Pact', text = '/pet $1 <me>' };
    eq(cmds(runText('/call Pact "Healing Ruby"')), '/pet "Healing Ruby" <me>');
end);

test('what a run says comes the frame after what it sent', function ()
    reset();
    macros[1] = { name = 'Say', text = '/echo first\n/pet <bp.rage.1>' };
    ml.start(1);
    local n = #said;
    clock = 0.1; ml.tick();
    eq(sent[#sent], '/echo first'); eq(#said, n, 'not yet');
    clock = 0.2; ml.tick();
    eq(said[#said], 'No pet.', 'said a frame later');
end);

test('zoning or a KO ends the runs', function ()
    reset();
    macros[1] = { name = 'Long', text = '/echo a\n/wait 5\n/echo b' };
    ml.start(1);
    state.cancel = true;
    clock = 6; ml.tick();
    eq(#ml.runs, 0); eq(cmds({ { cmd = sent[1] } }), '/echo a'); eq(#sent, 1);
end);

test('a macro with errors is not started', function ()
    reset();
    macros[1] = { name = 'Bad', text = '/if pet\n/echo x' };
    eq(select(1, ml.start(1)), false);
    eq(said[1], 'Bad: line 1: /if without /end.');
end);

-- ---------------------------------------------------------------- Preview and the checks
test('Preview lists what a press sends now, sending nothing', function ()
    reset();
    macros[1] = { name = 'Pact', text = PACT };
    know(544);
    state.pet = 'Ifrit';
    local p = ml.preview('/call Pact <bp.rage.1>', 'Rage 1', 2);
    eq(#sent, 0, 'nothing sent');
    eq(#p.rows, 4);
    eq(p.rows[2].cmd, '/pet "Punch" <t>'); eq(p.rows[3].note, 'BP Physical');
    eq(p.rows[4].t - p.rows[3].t, 4, 'the wait');
    state.pet = nil;
    p = ml.preview('/call Pact <bp.rage.1>', 'Rage 1', 2);
    eq(p.why, 'No pet.');
end);

test('checks: calls, cycles, gear names', function ()
    reset();
    macros[1] = { name = 'A', text = '/call B' };
    macros[2] = { name = 'B', text = '/call A' };
    local list = ml.check('/call B', 1, W);
    eq(#list, 1); truthy(list[1].msg:find('calls back'));
    list = ml.check('/echo x\n/call Nope\n/gear Nope', 3, W);
    eq(list[1].n, 2); truthy(list[1].msg:find('No macro named Nope'));
    eq(list[2].n, 3); truthy(list[2].warn, 'a gear name is a warning');
    eq(#ml.check('/if pet\n/end\n/call A', 5, W), 0, 'fine');
end);

test('checks: what would never end, or the game would refuse, keeps a macro from running', function ()
    reset();
    macros[1] = { name = 'Loop', text = '/echo l\n/call Loop' };
    local e = ml.blocking(macros[1].text, 1, W);
    eq(e.n, 2); truthy(e.msg:find('calls back into this one'));
    for i = 1, 6 do macros[10 + i] = { name = 'D' .. i, text = '/call D' .. (i + 1) }; end
    e = ml.blocking('/call D1', 20, W);
    truthy(e and e.msg:find('more than 4 deep (D1 > D2 > D3 > D4', 1, true), 'too deep: ' .. tostring(e and e.msg));
    eq(ml.blocking('/call D4', 20, W), nil, 'D4 > D5 > D6: 3 deep, fine');
    macros[2] = { name = 'LoopA', text = '/call LoopB' };
    macros[3] = { name = 'LoopB', text = '/call LoopA' };
    local okS, why = ml.start(3);
    eq(okS, false); eq(why, 'LoopB: line 1: LoopA calls back into this one (it would never end).', 'named from the one run');
    eq(said[#said], why);
    e = ml.blocking('/echo a\n/wait 61', nil, W);
    eq(e.n, 2); truthy(e.msg:find('wait over 60'));
    eq(ml.blocking('/echo a <wait 70>', nil, W).n, 1, 'a <wait N> too');
    eq(ml.blocking('/echo ' .. ('x'):rep(300), nil, W).msg, 'longer than 255 characters');
    eq(ml.blocking('/if pet\n/echo a', nil, W).msg, '/if without /end');
    -- warnings: it runs
    local list = ml.check('/jaa "Apogee" <me>\nhello\n/wait 40\n/wait 30', nil, W);
    eq(#list, 3); truthy(list[1].warn and list[1].msg:find('not a game command'));
    truthy(list[2].warn and list[2].msg:find('as chat')); truthy(list[3].warn and list[3].n == 4);
    eq(ml.blocking('/jaa x\nhello', nil, W), nil);
    eq(#ml.check('/ja "Apogee" <me>\n/pet $1 <t>\n/xihq stop\n/equip head {Carbuncle: "Glyphic Horn +1" | *: }', nil, W), 0);
end);

test('distance: your target, in yalms; no target never holds', function ()
    reset();
    state.stats.distance = 15;
    truthy(ml.cond('distance<=20', W)); eq(ml.cond('distance>20', W), false);
    state.stats.distance = nil;
    eq(ml.cond('distance<=20', W), false, 'no target');
    eq(ml.parseCond('distance<=far'), nil, 'a number');
end);

test('a rename: calls to the old name call the new one', function ()
    local NL = string.char(10);
    local text = '/echo Pact' .. NL .. '/call Pact <bp.rage.1>' .. NL .. '/CALL pact x <wait 2>' .. NL
        .. '/first /ja "Apogee" <me> | /call Pact y' .. NL .. '/call Pacts' .. NL .. '/call "Pact" z';
    local out, n = ml.renameCalls(text, 'Pact', 'Pact2');
    eq(n, 4);
    eq(out, '/echo Pact' .. NL .. '/call Pact2 <bp.rage.1>' .. NL .. '/CALL Pact2 x <wait 2>' .. NL
        .. '/first /ja "Apogee" <me> | /call Pact2 y' .. NL .. '/call Pacts' .. NL .. '/call Pact2 z');
    eq(ml.renameCalls('/call Pact', 'Pact', 'Blood Pact'), '/call "Blood Pact"', 'quoted when it has a space');
    eq(ml.renameCalls('/call "Blood Pact" a', 'Blood Pact', 'BP'), '/call BP a');
end);

test("the game's pet moves are read by the pet bars' ids (the client's: the server's + 0x200)", function ()
    local saved = package.loaded['modules.ui.pethotbar'];
    local has = { [1024] = true, [1025] = true };   -- Healing Ruby, Poison Nails as the client has them
    package.loaded['modules.ui.pethotbar'] = {
        abilities = function () return { byName = { ['Healing Ruby'] = { id = 1024, name = 'Healing Ruby' } }, list = {} }; end,
        petHas = function (id) return has[id] == true; end,
    };
    local w = ml.defaultWorld();
    truthy(w.hasMove(ml.moveByName('Healing Ruby')), 'by its name in the pet bar list');
    truthy(w.hasMove(ml.moveByName('Poison Nails')), 'not in the list: the server id + 0x200');
    truthy(not w.hasMove(ml.moveByName('Meteorite')), 'not learned');
    eq(w.moveName(ml.moveByName('Healing Ruby')), 'Healing Ruby');
    package.loaded['modules.ui.pethotbar'] = saved;
end);

-- ---------------------------------------------------------------- the debug log
test('/xihq debug: each command sent, with its depth and time; branches, picks, the end', function ()
    reset();
    local NL = string.char(10);
    local log = {};
    local realLog = ml.log;
    ml.log = function (line) log[#log + 1] = line; end
    macros[1] = { name = 'Pact', text = PACT };
    know(544);
    state.pet = 'Ifrit';
    runText('/call Pact <bp.rage.1>');
    local all = table.concat(log, NL);
    truthy(all:find('macro: Test d0 call Pact Punch +0.00', 1, true), 'the call: ' .. all);
    truthy(all:find('macro: Test d1 sent "/pet "Punch" <t>" +0.10', 1, true), 'a send, a frame later: ' .. all);
    truthy(all:find('macro: Test d1 line 3 /if: took line 3 ($1 is physical) +1.10', 1, true), 'the branch: ' .. all);
    truthy(all:find('macro: Test d1 sent "/equipset 42" (BP Physical) +1.10', 1, true), 'after the wait: ' .. all);
    truthy(all:find('macro: Test done (4 sent, 5.10 s)', 1, true), 'the end: ' .. all);
    log = {};
    runText('/first Apogee | Mana Cede');
    truthy(table.concat(log, NL):find('/first: nothing ready', 1, true), 'a /first');
    log = {};
    state.pet = nil;
    runText('/pet <bp.rage.1>');
    truthy(table.concat(log, NL):find('macro: Test stopped: No pet. (0 sent', 1, true), 'a stop');
    log = {};
    macros[2] = { name = 'Long', text = '/echo a' .. NL .. '/wait 5' .. NL .. '/echo b' };
    ml.start(2);
    ml.stopAll();
    local s2 = table.concat(log, NL);
    truthy(s2:find('macro: Long start', 1, true) and s2:find('macro: Long stopped: /xihq stop (1 sent', 1, true), s2);
    log = {};
    ml.preview('/echo quiet', 'P');
    eq(#log, 0, 'Preview logs nothing');
    ml.log = realLog;
end);

-- ---------------------------------------------------------------- pet moves through a macro
test('pet moves and summons run through the macros named for the job', function ()
    reset();
    local S = { pet_opts = {} };
    ml.S = function () return S; end
    package.loaded['modules.ui.hotbars'] = { S = S };
    ml.petJob = function () return 'SMN'; end
    ml.isSummon = function (id) return id == 298; end
    eq(ml.throughFor({ kind = 'pet', id = 544, name = 'Punch' }), nil, 'none set');
    ml.setThrough('SMN', 'move', 7);
    ml.setThrough('SMN', 'summon', 8);
    eq(ml.throughFor({ kind = 'pet', id = 544, name = 'Punch' }), 7);
    eq(ml.throughFor({ kind = 'pet', id = 3, name = 'Release' }), nil, 'a command is not a move');
    eq(ml.throughFor({ kind = 'ma', id = 298, name = 'Ifrit' }), 8);
    eq(ml.throughFor({ kind = 'ma', id = 1, name = 'Cure' }), nil, 'not a summon');
    ml.petJob = function () return nil; end
    eq(ml.throughFor({ kind = 'pet', id = 544 }), nil, 'no pet job');
end);

test('the pet move table: kinds and astral pacts', function ()
    eq(ml.moveByName('Poison Nails').kind, 'physical');
    eq(ml.moveByName('meteorite').kind, 'magical');
    eq(ml.moveByName('Healing Ruby').kind, 'heal');
    eq(ml.moveByName('Shining Ruby').class, 'ward');
    truthy(ml.moveByName('Searing Light').astral);
    eq(ml.moveByName('Bubble Curtain').charges, 3);
end);

return results;
