-- Tests for Windows' cursor show count around XIHQ's hover cursor: the step XIHQ takes is always given back
-- (whatever another app's cursor reads as), and a cursor left hidden with nothing of XIHQ's drawn comes back.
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
package.loaded['imgui'] = setmetatable({
    GetIO = function () return { DisplaySize = { x = 1920, y = 1080 }, WantCaptureMouse = false }; end,
}, { __index = function () return function () return false; end; end });
package.loaded['modules.camera.init'] = { lookActive = function () return false; end };

local cursor = require('modules.ui.cursor');
local count, otherApp, front, now;
local function reset()
    count, otherApp, front, now = 0, false, true, 0;
    cursor.want, cursor.hid, cursor.fix, cursor.hidSince, cursor.onWindowThread = false, false, false, nil, true;
    cursor.fixedAt, cursor.seenShown, cursor.gameHides = nil, nil, false;
    cursor.sys = {
        -- GetCursorInfo: another app's cursor when the mouse is over it, else the game thread's count
        showing = function () if otherApp then return true; end return count >= 0; end,
        show = function (on) count = count + (on and 1 or -1); return count; end,
        now = function () return now; end,
        front = function () return front; end,
        busy = function () return nil; end,
    };
end

test('XIHQ\'s step is given back even while another app\'s cursor reads as shown (it was forgotten: cursor lost)', function ()
    reset();
    cursor.want = true; cursor.apply();
    eq(count, -1, 'hidden by XIHQ');
    front, otherApp = false, true;           -- Alt-Tab: the mouse over another app, its cursor showing
    cursor.release();
    eq(count, 0, 'the step given back by count');
    front, otherApp = true, false;
    eq(cursor.sys.showing(), true, 'back in the game: shown');
end);

-- A tester: after Alt-Tab, no cursor over the game until a click in it.
test("the mouse over another monitor's app while XIHQ draws its own: hidden one step only, not one per frame", function ()
    reset();
    cursor.want = true; cursor.apply();
    eq(count, -1, 'hidden by XIHQ');
    otherApp = true;                         -- GetCursorInfo reads the other app's shown cursor
    for _ = 1, 30 do cursor.apply(); end
    eq(count, -1, 'still one step');
    otherApp = false;
    count = 0;                               -- the camera's look ending shows it: hidden again, once
    cursor.apply();
    eq(count, -1, 'hidden again once');
end);

test("the window to the background: Windows' cursor shown whole at once, and the arrow over the game after", function ()
    reset();
    local interact = package.loaded['modules.ui.interact'] or { enabled = true };
    package.loaded['modules.ui.interact'] = interact;
    count = -3;                              -- XIHQ's step and leftovers
    cursor.want, cursor.hid, cursor.wasFront = true, true, true;
    front = false;
    local arrows = 0;
    cursor.sys.setArrow = function () arrows = arrows + 1; end
    cursor.frame({ enabled = true });
    eq(count, 0, 'shown at once');
    eq(cursor.want, false); eq(arrows, 0, 'no shape set from the background frame (another app under the mouse)');
    -- the mouse over the game, unfocused: its mouse messages set the arrow if it has none
    cursor.mouse();
    eq(arrows >= 1, true, 'the arrow over the unfocused game');
    -- later background frames leave the count alone (the game's own business there)
    count = -1;
    cursor.frame({ enabled = true });
    eq(count, -1, 'once, on going to the background');
    front = true;
    cursor.wasFront = nil;
end);

test('a cursor left hidden with nothing of XIHQ\'s drawn comes back after a moment', function ()
    reset();
    count = -1;                              -- a step left over from somewhere
    cursor.fixHidden();
    eq(count, -1, 'not at once (a look may be starting)');
    now = 0.2; cursor.fixHidden();
    eq(count, -1, 'not yet');
    now = 0.4; cursor.fixHidden();
    eq(count, 0, 'shown again');
end);

test('nothing is forced while the window is in the background, or while XIHQ draws its own', function ()
    reset();
    count = -1; front = false;
    for i = 1, 10 do now = i * 0.1; cursor.fixHidden(); end
    eq(count, -1, 'background: left alone');
    front = true; cursor.want = true; cursor.hid = true;
    for i = 11, 20 do now = i * 0.1; cursor.fixHidden(); end
    eq(count, -1, 'XIHQ draws its own: left hidden');
end);

test("the fix stays out of the game's own hiding: events, game menus, classic mode", function ()
    reset();
    package.loaded['modules.ui.interact'] = package.loaded['modules.ui.interact'] or { enabled = true };
    local interact = package.loaded['modules.ui.interact'];
    local was = interact.enabled;
    interact.enabled = true;
    count = -1;
    local why = 'event';
    cursor.sys.busy = function () return why; end
    for i = 1, 10 do now = i * 0.1; cursor.frame({ enabled = true }); end
    eq(count, -1, "an event: the game's hidden cursor stays hidden");
    why = 'game menu';
    for i = 11, 20 do now = i * 0.1; cursor.frame({ enabled = true }); end
    eq(count, -1, 'a game menu: left hidden');
    why = nil;
    interact.enabled = false;   -- classic mode
    for i = 21, 30 do now = i * 0.1; cursor.frame({ enabled = false }); end
    eq(count, -1, 'classic: left hidden');
    interact.enabled = was;
end);

test('the game hiding it again at once (following someone): shown once, then left hidden, no flicker', function ()
    reset();
    count = -1;
    local shows = 0;
    local show = cursor.sys.show;
    cursor.sys.show = function (on) if on then shows = shows + 1; end return show(on); end
    local shownAt;
    for i = 1, 100 do                          -- 10 s; the game hides it again 0.2 s after it is shown
        now = i * 0.1;
        if count >= 0 then
            shownAt = shownAt or now;
            if now - shownAt >= 0.2 then count, shownAt = -1, nil; end
        end
        cursor.fixHidden();
    end
    eq(shows <= 2, true, 'shown at most once or twice, not every 0.3 s (' .. shows .. ')');
    eq(cursor.gameHides, true, "left to the game");
    count = 0;                                 -- the game shows it again (following ends)
    now = 20; cursor.fixHidden();
    eq(cursor.gameHides, false, 'back to normal');
    count = -1;                                -- lost later, for good: shown again
    for i = 1, 10 do now = 30 + i * 0.1; cursor.fixHidden(); end
    eq(count, 0, 'a lost cursor still comes back');
    cursor.sys.show = show;
end);

test('a showing that never takes (the game keeps it hidden, standing or running): tried once, not every 0.3 s', function ()
    reset();
    count = -5;
    local shows = 0;
    local show = cursor.sys.show;
    cursor.sys.show = function (on) if on then shows = shows + 1; end local c = show(on); count = -5; return c; end
    for i = 1, 100 do now = i * 0.1; cursor.fixHidden(); end
    eq(cursor.gameHides, true, 'left alone');
    local tried = shows;
    for i = 101, 200 do now = i * 0.1; cursor.fixHidden(); end
    eq(shows, tried, 'no more tries');
    cursor.sys.show = show;
end);

-- A tester: "I don't seem to have a visible mouse at all." Shown with no shape (SetCursor(NULL)) is nothing on screen.
test('a cursor shown with no shape, nothing of XIHQ\'s drawn: the arrow back after a moment', function ()
    reset();
    local shape = false;
    cursor.sys.shapeless = function () return count >= 0 and not shape; end
    cursor.sys.setArrow = function () shape = true; end
    cursor.fixHidden();
    now = 0.2; cursor.fixHidden();
    eq(shape, false, 'not at once');
    now = 0.4; cursor.fixHidden();
    eq(shape, true, 'the arrow set');
    eq(count, 0, 'the count left at 0');
    -- the game blanking it again at once, every time: tried once, then left to the game (no flicker)
    reset();
    local sets = 0;
    cursor.sys.shapeless = function () return true; end
    cursor.sys.setArrow = function () sets = sets + 1; end
    for i = 1, 100 do now = i * 0.1; cursor.fixHidden(); end
    eq(sets <= 2, true, 'tried once or twice, not every 0.3 s (' .. sets .. ')');
end);

-- The pad's B hides the cursor (padHidden). Alt-Tab, back, Alt-Tab again: shown each time it goes to the background.
test("hidden by the pad's B: Windows' cursor shown each time the window goes to the background", function ()
    reset();
    package.loaded['modules.ui.interact'] = package.loaded['modules.ui.interact'] or { enabled = true };
    cursor.wasFront, cursor.padHidden = true, true;
    cursor.frame({ enabled = true });
    eq(count, -1, 'hidden by the pad');
    count = count - 2;
    for round = 1, 2 do
        front = false; cursor.frame({ enabled = true });
        eq(count, 0, 'the background, time ' .. round .. ': shown whole');
        front = true; cursor.frame({ enabled = true });
        eq(count, -1, 'back in front, still hidden by the pad');
        count = count - 2;                   -- leftovers (the game's own hiding)
    end
    cursor.padHidden, cursor.wasFront = false, nil;
end);

test('/xihq cursor: one short line', function ()
    reset();
    count = -2;
    local said = {};
    cursor.normalize(function (m) said[#said + 1] = m; end);
    eq(#said, 1, 'one line'); eq(said[1], 'Cursor reset.');
    eq(count, 0, 'count up to 0');
end);

test('/xihq unstick (restore): shown whatever the count', function ()
    reset();
    count = -3;
    cursor.restore();
    eq(count, 0, 'up to 0');
    count = 2;
    cursor.restore();
    eq(count >= 0, true, 'a shown one stays shown');
end);

return results;
