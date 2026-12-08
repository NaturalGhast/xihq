-- Rest and regen tick timers (modules/ui/ticks.lua): synced to your HP / MP / TP coming up.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %s, got %s'):format(what or '?', tostring(b), tostring(a)), 2); end
end
local function near(a, b, what, tol)
    if not a or math.abs(a - b) > (tol or 0.01) then error(('%s: expected %s, got %s'):format(what or '?', tostring(b), tostring(a)), 2); end
end

package.loaded['modules.ui.ticks'] = nil;
local T = require('modules.ui.ticks');
T.restDelay = function () return 10; end

-- A run of frames: { t, hp, mp, tp, resting, engaged, ids }; returns the timers by key at the end.
local function play(frames, at)
    T.reset();
    for _, f in ipairs(frames) do
        T.update(f[1], { hp = f[2], mp = f[3], tp = f[4], resting = f[5], engaged = f[6], ids = f[7] or {} });
    end
    local by = {};
    for _, e in ipairs(T.timers(at)) do by[e.key] = e; end
    return by;
end

test('nothing ticking: no timers', function ()
    local by = play({ { 0, 500, 100, 0 }, { 5, 500, 100, 0 } }, 6);
    eq(next(by), nil, 'none');
end);

test('resting: the first heal 20 s after sitting, then every 10 s, synced to the heal', function ()
    local by = play({ { 0, 400, 50, 0 }, { 0.1, 400, 50, 0, true } }, 5.1);
    near(by.rest.left, 15, 'first heal at 20 s');
    near(by.rest.frac, 0.25, 'a quarter of the way');
    -- the heal lands a little late: the beat follows it
    by = play({ { 0, 400, 50, 0 }, { 0.1, 400, 50, 0, true }, { 20.4, 420, 62, 0, true } }, 21.4);
    near(by.rest.left, 9, 'the next 10 s after the heal');
    near(by.rest.frac, 0.1, 'from the heal');
    -- MP coming up a frame later is the same tick
    by = play({ { 0, 400, 50, 0 }, { 0.1, 400, 50, 0, true }, { 20.4, 420, 50, 0, true }, { 20.45, 420, 62, 0, true } }, 21.4);
    near(by.rest.left, 9, 'one tick');
    -- full HP and MP: no heal to see, the beat goes on from sitting
    by = play({ { 0, 500, 100, 0 }, { 0.1, 500, 100, 0, true } }, 32);
    near(by.rest.left, 8.1, 'on the beat from sitting');
    -- standing up: gone
    by = play({ { 0, 400, 50, 0 }, { 0.1, 400, 50, 0, true }, { 3, 400, 50, 0, false } }, 4);
    eq(by.rest, nil, 'stood up');
end);

test('resting, loaded mid-rest: two heals 10 s apart find the beat', function ()
    local by = play({ { 0, 400, 50, 0, true }, { 7, 420, 62, 0, true }, { 17, 441, 75, 0, true } }, 18);
    near(by.rest.left, 9, 'the next after the second heal');
end);

test('Regen: synced to HP coming up, its period learned', function ()
    local regen = { [42] = true };
    -- the status on, no rise yet: shown, the time not known
    local by = play({ { 0, 400, 50, 0, false, false, regen } }, 1);
    eq(by.regen ~= nil and by.regen.left == nil, true, 'shown, no time yet');
    -- two rises 3.2 s apart: a beat of 3.2 s
    by = play({ { 0, 400, 50, 0, false, false, regen }, { 1, 405, 50, 0, false, false, regen },
        { 4.2, 410, 50, 0, false, false, regen } }, 5.2);
    near(by.regen.left, 2.2, 'next 3.2 s after the last', 0.02);
    eq(by.regen.sure, true, 'sure');
    -- a third on the beat keeps it
    by = play({ { 0, 400, 50, 0, false, false, regen }, { 1, 405, 50, 0, false, false, regen },
        { 4.2, 410, 50, 0, false, false, regen }, { 7.45, 415, 50, 0, false, false, regen } }, 8.0);
    eq(by.regen.left > 2.4 and by.regen.left < 2.8, true, 'the next ~3.2 s after 7.45');
    -- a Cure off the beat: ignored
    by = play({ { 0, 400, 50, 0, false, false, regen }, { 1, 405, 50, 0, false, false, regen },
        { 4.2, 410, 50, 0, false, false, regen }, { 5.6, 700, 50, 0, false, false, regen } }, 6.0);
    near(by.regen.left, 1.4, 'still on the beat', 0.02);
    -- long since a tick was seen: a guess
    by = play({ { 0, 400, 50, 0, false, false, regen }, { 1, 405, 50, 0, false, false, regen },
        { 4.2, 410, 50, 0, false, false, regen } }, 60);
    eq(by.regen.sure, false, 'not sure');
end);

test('gear and food: shown while equal rises come on the beat', function ()
    local by = play({ { 0, 400, 50, 0 }, { 1, 401, 51, 0 }, { 4, 402, 52, 0 }, { 7, 403, 53, 0 } }, 7.5);
    eq(by.regen ~= nil and by.refresh ~= nil, true, 'Regen and Refresh seen');
    near(by.regen.left, 2.5, 'on the beat');
    eq(by.regen.label .. '|' .. by.refresh.label, 'Regen|Refresh', 'labels');
    -- HP full: no more rises, gone after a couple of beats
    by = play({ { 0, 400, 50, 0 }, { 1, 401, 51, 0 }, { 4, 402, 52, 0 }, { 7, 403, 53, 0 } }, 15);
    eq(by.regen, nil, 'no longer seen');
    -- two Cures 3 s apart, different amounts: not Regen
    by = play({ { 0, 400, 50, 0 }, { 1, 500, 50, 0 }, { 4, 620, 50, 0 } }, 4.5);
    eq(by.regen, nil, 'Cures are not Regen');
end);

test('Regain: TP from hits while engaged is not a tick; with the status, it is', function ()
    local by = play({ { 0, 400, 50, 0, false, true }, { 1, 400, 50, 60, false, true }, { 4, 400, 50, 120, false, true },
        { 7, 400, 50, 180, false, true } }, 7.5);
    eq(by.regain, nil, 'hits');
    local regain = { [170] = true };
    by = play({ { 0, 400, 50, 0, false, false, regain }, { 1, 400, 50, 30, false, false, regain },
        { 4, 400, 50, 60, false, false, regain } }, 5);
    near(by.regain.left, 2, 'on the beat');
end);

-- Frames every 1/20 s; true ticks every `period` from `first`, each seen `late` seconds after (a varying
-- delay); HP and MP up on each. Calls look(t, timers by key) each frame.
-- mpAfter: MP comes that much after HP on each tick (its own packet).
local function simulate(period, first, until_, look, lates, mpAfter)
    T.reset();
    local ids = { [42] = true, [43] = true };
    local hp, mp, k, seed = 300, 20, 0, 7;
    local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648; end
    local nextSeen = first + (lates and lates(0) or 0.05 + 0.45 * rnd());
    local mpDue;
    for i = 0, math.floor(until_ * 20) do
        local t = i / 20;
        if t >= nextSeen then
            hp, k = hp + 5, k + 1;
            if mpAfter then mpDue = t + mpAfter; else mp = mp + 2; end
            nextSeen = first + k * period + (lates and lates(k) or 0.05 + 0.45 * rnd());
        end
        if mpDue and t >= mpDue then mp, mpDue = mp + 2, nil; end
        T.update(t, { hp = hp, mp = mp, tp = 0, ids = ids });
        local by = {};
        for _, e in ipairs(T.timers(t)) do by[e.key] = e; end
        look(t, by);
    end
end

test('regen: late, uneven rises never run the sweep on into the next beat', function ()
    for _, period in ipairs({ 3.0, 3.2, 3.4 }) do
        local last, back, jumps = nil, 0, 0;
        simulate(period, 1.0, 60, function (t, by)
            local e = by.refresh;
            if t > 12 and e and e.frac then
                if last and e.frac < last - 0.02 then
                    -- the sweep starts over only when a tick lands
                    if not (e.pulse and e.pulse < 0.06) then back = back + 1; end
                    if last < 0.8 then jumps = jumps + 1; end   -- a rise earlier than usual cuts it a little short
                end
                last = e.frac;
            end
        end);
        eq(back, 0, ('period %.1f: no restart without a tick'):format(period));
        eq(jumps, 0, ('period %.1f: nearly full when each tick lands (%d not)'):format(period, jumps));
    end
end);

-- How long each sweep sat full before its tick landed, from frame to frame, after the first few ticks.
local function holds(period, mpAfter, key)
    local out, since, wasFull = {}, nil, false;
    simulate(period, 1.0, 90, function (t, by)
        local e = by[key];
        if t <= 15 or not e or not e.frac then return; end
        local full = e.frac >= 0.999;
        if full and not wasFull then since = t; end
        if not full and wasFull and e.pulse and e.pulse < 0.01 then out[#out + 1] = t - 0.05 - since; end
        if not full and not wasFull and e.pulse and e.pulse < 0.01 then out[#out + 1] = 0; end
        wasFull = full;
    end, nil, mpAfter);
    table.sort(out);
    return out[math.floor((#out + 1) / 2)] or 99, out[#out] or 99, #out;
end

test('regen: the sweep ends when the number usually changes, not before', function ()
    for _, period in ipairs({ 3.0, 3.2 }) do
        local med, worst, n = holds(period, nil, 'refresh');
        eq(n >= 20, true, 'ticks seen');
        eq(med <= 0.05, true, ('period %.1f: median time full %.2f s'):format(period, med));
        eq(worst <= 0.5, true, ('period %.1f: longest %.2f s'):format(period, worst));
    end
    -- MP in its own packet, 0.3 s after HP: MP's sweep aimed at MP's own change
    local med = holds(3.2, 0.3, 'refresh');
    eq(med <= 0.05, true, ('MP after HP: median time full %.2f s'):format(med));
    med = holds(3.2, 0.3, 'regen');
    eq(med <= 0.05, true, ('HP: median time full %.2f s'):format(med));
end);

test('regen: the period fitted from uneven rises', function ()
    for _, period in ipairs({ 3.0, 3.2, 3.6 }) do
        simulate(period, 1.0, 45, function () end);
        near(T.regen.period, period, ('period %.1f'):format(period), 0.06);
    end
end);

test('regen: due and held full, then a guess once a beat goes by unseen', function ()
    local regen = { [42] = true };
    local f = { { 0, 400, 50, 0, false, false, regen } };
    local hp = 400;
    for i = 0, 4 do hp = hp + 5; f[#f + 1] = { 1 + i * 3.2 + 0.1, hp, 50, 0, false, false, regen }; end   -- last at 13.9
    local by = play(f, 17.4);   -- the next due ~17.0: no rise yet
    eq(by.regen.frac == 1 and by.regen.due == true and by.regen.left == 0, true, 'held full while due');
    by = play(f, 18.5);
    eq(by.regen.due, nil, 'given up after a second');
    eq(by.regen.sure, false, 'a guess now');
    eq(by.regen.frac < 0.5, true, 'on toward the next beat');
end);

test('resting: the heal due holds the ring full until it lands', function ()
    local by = play({ { 0, 400, 50, 0 }, { 0.1, 400, 50, 0, true } }, 20.6);
    eq(by.rest.frac == 1 and by.rest.due == true, true, 'due at 20 s');
    by = play({ { 0, 400, 50, 0 }, { 0.1, 400, 50, 0, true }, { 20.9, 420, 62, 0, true } }, 21.0);
    eq(by.rest.frac < 0.05, true, 'starts over when it lands');
    -- a late heal doesn't push the beat later; an earlier one pulls it in
    by = play({ { 0, 400, 50, 0 }, { 0.1, 400, 50, 0, true }, { 20.3, 420, 62, 0, true }, { 30.8, 441, 75, 0, true } }, 31);
    near(T.rest.at, 30.3, 'kept at the earliest');
end);

test('a raise is not a tick', function ()
    local by = play({ { 0, 0, 0, 0 }, { 1, 120, 0, 0 }, { 4, 240, 0, 0 } }, 5);
    eq(by.regen, nil, 'HP from 0');
end);

test('rest and regen together: each on its own beat', function ()
    local regen = { [42] = true };
    local f = { { 0, 300, 50, 0, false, false, regen }, { 0.5, 300, 50, 0, true, false, regen } };
    local hp = 300;
    for t = 1.0, 19.0, 3 do hp = hp + 5; f[#f + 1] = { t, hp, 50, 0, true, false, regen }; end   -- regen 1, 4 ... 19
    hp = hp + 30; f[#f + 1] = { 20.6, hp, 62, 0, true, false, regen };                            -- the first heal
    local by = play(f, 21);
    near(by.rest.left, 9.6, 'rest synced to its heal');
    near(by.regen.left, 1, 'regen still on its beat');
end);

test('a tick lands: its pulse; a new beat from TP only off the field', function ()
    local regen = { [42] = true };
    local f = { { 0, 400, 50, 0, false, false, regen }, { 1, 405, 50, 0, false, false, regen }, { 4, 410, 50, 0, false, false, regen } };
    local by = play(f, 4.25);
    near(by.regen.pulse, 0.25, 'just ticked');
    -- Meditate while engaged: TP on the beat is a tick, but TP off it (a hit) starts nothing
    local med = { [801] = true };
    by = play({ { 0, 400, 50, 0, false, true, med }, { 1, 400, 50, 60, false, true, med }, { 4, 400, 50, 120, false, true, med } }, 5);
    eq(by.regain ~= nil and by.regain.left == nil, true, 'Meditate shown, no beat from hits');
    by = play({ { 0, 400, 50, 0, false, true, med }, { 1, 405, 50, 0, false, true, med }, { 4, 410, 50, 0, false, true, med },
        { 7, 415, 50, 200, false, true, med } }, 7.2);
    near(by.regain.pulse, 0.2, 'TP on the beat while engaged: a tick');
    -- Paeon and Ballad count as Regen and Refresh
    by = play({ { 0, 400, 50, 0, false, false, { [195] = true, [196] = true } } }, 1);
    eq(by.regen ~= nil and by.refresh ~= nil, true, 'songs');
end);

test('the bars, the rest ring and their toggles', function ()
    local saved = {};
    local names = { 'imgui', 'modules.ui.gfx', 'modules.ui.xivfont', 'modules.ui.theme', 'modules.ui.windows.hud', 'modules.ui.wm' };
    for _, k in ipairs(names) do saved[k] = package.loaded[k]; end
    package.loaded['imgui'] = setmetatable({ GetColorU32 = function (c) return 0; end },
        { __index = function () return function () return false; end; end });
    package.loaded['modules.ui.gfx'] = { file = function () return nil; end, forget = function () end };
    package.loaded['modules.ui.xivfont'] = setmetatable({}, { __index = function () return function () end; end });
    package.loaded['modules.ui.theme'] = nil;
    package.loaded['modules.ui.windows.hud'] = nil;
    local S = {};
    package.loaded['modules.ui.wm'] = { S = S };
    local realPoll = T.poll;
    local ok, err = pcall(function ()
    local hud = require('modules.ui.windows.hud');
    eq(hud.tickText(2.3) .. '|' .. hud.tickText(0.2) .. '|' .. hud.tickText(9.98) .. '|' .. hud.tickText(nil), '3|1|10|', 'seconds');
    local lines, circles = {}, 0;
    local dl = setmetatable({
        AddLine = function (_, a, b) lines[#lines + 1] = { a, b }; end,
        AddCircle = function () circles = circles + 1; end,
    }, { __index = function () return function () end; end });
    hud.tickRing(dl, 100, 50, 12, 0.25, { 1, 1, 1, 1 }, true, 1);
    eq(circles, 1, 'the ring');
    for _, l in ipairs(lines) do
        for _, p in ipairs(l) do near(math.sqrt((p[1] - 100) ^ 2 + (p[2] - 50) ^ 2), 12, 'on the ring', 1e-6); end
    end
    near(lines[1][1][1], 100, 'from the top'); near(lines[1][1][2], 38, 'from the top');
    near(lines[#lines][2][1], 112, 'a quarter round: at the right'); near(lines[#lines][2][2], 50, 'at the right');
    lines = {};
    hud.tickRing(dl, 100, 50, 12, 0, { 1, 1, 1, 1 }, true, 1);
    eq(#lines, 0, 'empty');

    -- a bar's sweep: over the frame, from the left, frac of the way; the numbers under it left clear
    local rects, outlines = {}, {};
    dl = setmetatable({
        AddRectFilled = function (_, a, b) rects[#rects + 1] = { a[1], a[2], b[1], b[2] }; end,
        AddRect = function (_, a, b) outlines[#outlines + 1] = { a[1], a[2], b[1], b[2] }; end,
    }, { __index = function () return function () end; end });
    local x0, x1, y, h = 100, 277, 50, 9;
    hud.barTick(dl, x0, x1, y, h, { left = 2, frac = 0.25, sure = true }, { 0.5, 0.8, 0.4, 1 }, 1);
    eq(#rects, 2, 'a track and its fill');
    local fill = rects[2];
    near(fill[1], x0, 'from the left'); near(fill[3], x0 + (x1 - x0) * 0.25, 'a quarter of the way');
    eq(fill[4] <= y - h * 0.25 and fill[2] >= y - h * 0.25 - 4, true, 'just over the frame');
    eq(#outlines, 0, 'no glow between ticks');
    rects, outlines = {}, {};
    hud.barTick(dl, x0, x1, y, h, { left = 2.9, frac = 0.03, sure = true, pulse = 0.1 }, { 0.5, 0.8, 0.4, 1 }, 1);
    eq(#outlines, 1, 'a glow just after a tick');
    eq(outlines[1][4] <= y + h + h * 0.25 + 3, true, 'round the bar, not over the numbers');
    rects, outlines = {}, {};
    hud.barTick(dl, x0, x1, y, h, { label = 'Regen' }, { 0.5, 0.8, 0.4, 1 }, 1);
    eq(#rects + #outlines, 0, 'no beat known: nothing');

    -- toggles: on unless turned off; the rest ring only while resting
    T.poll = function () return { { key = 'rest', left = 5, frac = 0.5 }, { key = 'regen', stat = 'hp', left = 1, frac = 0.6 },
        { key = 'refresh', stat = 'mp', left = 1, frac = 0.6 } }; end
    local function keys() local o = {}; for _, t in ipairs(hud.tickTimers()) do o[#o + 1] = t.key; end return table.concat(o, ','); end
    eq(keys(), 'rest,regen,refresh', 'all on');
    S.tick_regen, S.tick_rest = false, false;
    eq(keys(), 'refresh', 'Regen and Rest off');
    eq(hud.restTimer(), nil, 'no rest ring');
    S.tick_rest = nil;
    eq(hud.restTimer() ~= nil, true, 'rest ring back');
    local restDef;
    for _, d in ipairs(hud.defs()) do if d.id == 'ticks' then restDef = d; end end
    eq(restDef.visible(), true, 'its element shows while resting');
    T.poll = function () return { { key = 'regen', stat = 'hp', left = 1, frac = 0.6 } }; end
    eq(restDef.visible(), false, 'not resting: hidden');
    end);
    T.poll = realPoll;
    for _, k in ipairs(names) do package.loaded[k] = saved[k]; end
    if not ok then error(err, 0); end
end);

return results;
