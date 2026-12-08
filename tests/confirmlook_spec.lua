-- Tests for the Yes / No box's look (modules/ui/windows/confirm), as XIV's: a charcoal panel with a soft
-- gradient, a plain X, square-ish bevelled buttons; the one the game's cursor is on lighter with a glow (no ring).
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
package.loaded['imgui'] = setmetatable({}, { __index = function () return function () end; end });
package.loaded['modules.ui.theme'] = { s = 1, C = {}, u32 = function (c, a) return { c, a }; end };
package.loaded['modules.ui.widgets'] = {
    measure = function (t) return #t * 8, 15; end,
    wrap = function (t) return { t }; end,
    text = function () end,
};
package.loaded['modules.ui.confirm'] = { YES = 1, NO = 2 };
local box = require('modules.ui.windows.confirm');

local function recorder()
    local d = { fills = {}, rects = {}, grads = 0, lines = 0 };
    d.AddRectFilled = function (_, a, b, col, r) d.fills[#d.fills + 1] = { a = a, b = b, col = col, r = r or 0 }; end
    d.AddRect = function (_, a, b, col, r) d.rects[#d.rects + 1] = { r = r or 0 }; end
    d.AddRectFilledMultiColor = function () d.grads = d.grads + 1; end
    d.AddLine = function () d.lines = d.lines + 1; end
    return d;
end

test('the panel: charcoal, a gradient, a faint edge, corners barely rounded', function ()
    local d = recorder();
    eq(box.frame(d, 0, 0, 520, 120), true, 'its own frame');
    eq(d.grads, 1, 'a soft vertical gradient');
    eq(#d.rects, 1, 'one thin edge');
    assert(d.rects[1].r <= 4, 'barely rounded: ' .. d.rects[1].r);
    local c = box.LOOK.top;
    assert(c[1] < 0.25 and c[1] == c[2] and c[2] == c[3], 'dark neutral grey');
    assert(box.LOOK.top[1] > box.LOOK.bottom[1], 'lighter at the top');
end);

test('the X: two thin lines, no box', function ()
    local d = recorder();
    box.closeLook(d, 0, 0, 24, 24, false);
    eq(d.lines, 2, 'an X'); eq(#d.fills, 0, 'no box'); eq(#d.rects, 0, 'no ring');
end);

test('the buttons: bevelled, square-ish; the cursor\'s lighter with a glow, never a ring', function ()
    local d = recorder();
    box.button(d, 0, 0, 110, 26, 'No', false, false);
    eq(#d.fills, 1, 'a plain button: its face only');
    assert(d.fills[1].r <= 3, 'square-ish: ' .. d.fills[1].r);
    eq(d.lines, 2, 'a light top edge and a dark bottom edge');
    local d2 = recorder();
    box.button(d2, 0, 0, 110, 26, 'No', true, false);
    eq(#d2.rects, 0, 'no ring');
    assert(#d2.fills > 1, 'a glow round it');
    eq(d2.fills[#d2.fills].col[1], box.LOOK.btnOn, 'a lighter face');
    eq(box.BW, 110); eq(box.BH, 26); eq(box.GAP, 20);
end);

return results;
