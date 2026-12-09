-- Tests for XIV's controller picture on the Gamepad Buttons page (modules/ui/padpicture): which pad, what each
-- button is labelled with, the hovered row lit, labels kept apart, and nothing drawn without XIV's picture.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['imgui'] = setmetatable({}, { __index = function () return function () return 0; end; end });
local pieces, have = {}, true;
local th = { s = 1, C = { line = {}, gold = {}, title = 'title', text = 'text' } };
function th.u32() return 0; end
function th.raw(ref, i) return have and { ptr = 1 } or nil; end
function th.piece(dl, ref, x0, y0, x1, y1, col, i)
    if not have then return false; end
    pieces[#pieces + 1] = { ref[1], ref[2], i, x0, y0, x1, y1 };
    return true;
end
package.loaded['modules.ui.theme'] = th;
local texts = {};
package.loaded['modules.ui.widgets'] = {
    measure = function (t) return #t * 6, 14; end,
    text = function (dl, x, y, t, col) texts[#texts + 1] = { t, x, y, col }; end,
};

local pic = require('modules.ui.padpicture');

local own = {};
local binds = {
    SLOTS = 2,
    ACTIONS = { { id = 'confirm', label = 'Target' }, { id = 'cancel', label = 'Cancel' },
                { id = 'jump', label = 'Jump' }, { id = 'inv', label = 'Inventory' }, { id = 'next', label = 'Next target' } },
};
function binds.keyFor(id, slot)
    local k = own[id .. slot];
    if k ~= nil then return k; end
    local d = { confirm1 = 'a', cancel1 = 'b', jump1 = 'y', inv1 = 'l1+x', next1 = 'right', next2 = 'a' };
    return d[id .. slot] or '';
end

local function dl()
    local d = { lines = 0 };
    function d:AddLine() self.lines = self.lines + 1; end
    function d:AddCircleFilled() end
    return d;
end
local function fresh() pieces, texts, have, own, pic.hot = {}, {}, true, {}, nil; end

test('labels: buttons on their own, both slots, chords left out', function ()
    fresh();
    local l = pic.labels(binds, 'xbox');
    eq(l.a, 'Target / Next target', 'A: two controls');
    eq(l.b, 'Cancel', 'B');
    eq(l.x, nil, 'X only in a chord (L1+X): not on the picture');
    eq(l.right, 'Next target', 'D-pad right');
    eq(next(pic.labels(binds, 'switch')), nil, 'no Switch pad');
end);

test('short: the bracketed note left off', function ()
    eq(pic.short('HUD focus (the hand on the HUD)'), 'HUD focus', 'note gone');
    eq(pic.short('Jump'), 'Jump', 'plain');
end);

test('lit: every part of the hovered control\'s chords', function ()
    fresh();
    local lit = pic.lit(binds, 'inv');
    eq(lit.l1 and lit.x, true, 'L1 and X');
    eq(next(pic.lit(binds, nil)), nil, 'none hovered');
end);

test('spread: in order, none closer than the gap', function ()
    local l = pic.spread({ { 'a', 'A', 100 }, { 'b', 'B', 50 }, { 'c', 'C', 55 } }, 18);
    eq(l[1][1], 'b', 'top first'); eq(l[2][3], 68, 'pushed down'); eq(l[3][3], 100, 'room: kept');
end);

test('fit: cut with ... to the room', function ()
    local m = function (t) return #t; end
    eq(pic.fit('Jump', 10, m), 'Jump', 'fits');
    eq(pic.fit('Target / act on it', 10, m), 'Target...', 'cut, trailing space and / gone');
end);

test('draws the pad matching the names, glows on the hovered row, labels beside it', function ()
    fresh();
    pic.hot = 'confirm';
    local ctx = { dl = dl(), x = 0, y = 100, w = 900 };
    eq(pic.draw(ctx, binds, 'ps'), true, 'drawn');
    eq(pieces[1][1], 'ConfigPadCustomize', 'XIV\'s picture'); eq(pieces[1][2], 12, 'the PlayStation pad');
    eq(pieces[1][3], 1, 'the pad itself');
    eq(pieces[2][3], pic.GLOW, 'A lit'); eq(#pieces, 2, 'only A lit');
    eq(#texts, 4, 'A, B, Y, right labelled');
    eq(ctx.dl.lines, 4, 'a line each');
    eq(ctx.y > 100 + 220, true, 'the page goes on under it');
    fresh();
    pic.draw({ dl = dl(), x = 0, y = 0, w = 900 }, binds, 'xbox');
    eq(pieces[1][2], 13, 'the Xbox pad');
end);

test('nothing without XIV\'s picture, or for a Switch pad: the page as it was', function ()
    fresh();
    have = false;
    local ctx = { dl = dl(), x = 0, y = 100, w = 900 };
    eq(pic.draw(ctx, binds, 'xbox'), false, 'not imported');
    eq(ctx.y, 100, 'no room taken');
    have = true;
    eq(pic.draw(ctx, binds, 'switch'), false, 'switch');
    eq(#texts, 0, 'nothing drawn');
end);

test('every pad names all sixteen buttons', function ()
    for fam, p in pairs(pic.PADS) do
        local n = 0;
        for _ in pairs(p.at) do n = n + 1; end
        eq(n, 16, fam);
    end
end);

return results;
