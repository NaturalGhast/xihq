-- A slot's tooltip never stuck on screen (a beta report: a hotbar macro's card that wouldn't go). It is drawn only
-- in the frame it was asked for, never while the mouse turns the camera or the game isn't in front, and a slot
-- ImGui's focus stayed on from a mouse click isn't "hovered" because the pad had been in a window.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

_G.T = function (t) return t; end
package.loaded['common'] = true;
local savedMeta = getmetatable(_G);
setmetatable(_G, { __index = function (_, k) if type(k) == 'string' and k:match('^ImGui') then return 1; end end });

-- ImGui: what these tests look at; the rest does nothing
local st = { frame = 1, hovered = false, focused = false, panels = 0 };
local dl = setmetatable({}, { __index = function () return function () end; end });
local imgui0 = package.loaded['imgui'];
local imgui = setmetatable({
    GetFrameCount = function () return st.frame; end,
    IsItemHovered = function () return st.hovered; end,
    IsItemFocused = function () return st.focused; end,
    GetIO = function () return { DisplaySize = { x = 1920, y = 1080 }, KeyCtrl = false, ConfigFlags = 0 }; end,
    GetMousePos = function () return 100, 100; end,
    GetForegroundDrawList = function () return dl; end,
    CalcTextSize = function (t) return #tostring(t) * 7, 14; end,
}, { __index = function () return function () return nil; end; end });
package.loaded['imgui'] = imgui;
for _, m in ipairs({ 'modules.ui.widgets', 'modules.pad.nav', 'modules.camera.init', 'modules.ui.cursor' }) do
    package.loaded[m] = nil;
end
local okW, W = pcall(require, 'modules.ui.widgets');
if not okW then
    results.fail[#results.fail + 1] = 'widgets load: ' .. tostring(W);
    package.loaded['imgui'] = imgui0;
    setmetatable(_G, savedMeta);
    return results;
end
local theme = require('modules.ui.theme');
local realPanel = theme.panel;
theme.panel = function () st.panels = st.panels + 1; end
-- (laying a tooltip out needs fonts: a fixed size here)
local realLayout = W.tipLayout;
W.tipLayout = function () return {}, 100, 40; end

local function drawn()   -- whether this frame's end drew a tooltip
    local before = st.panels;
    W.drawTip();
    return st.panels > before;
end

test('a tooltip asked for this frame is drawn; one from a frame that never drew it is dropped', function ()
    W.tipBlocked = function () return nil; end
    st.frame = 10;
    W.tip({ 'Macro' });
    eq(drawn(), true, 'this frame');
    eq(W.lastTip and W.lastTip.text, 'Macro', 'the last drawn, for the test driver');
    eq(drawn(), false, 'once');
    W.tip({ 'Macro' });   -- asked for while the windows weren't drawn (UI hidden, an event): never drawn then
    st.frame = 11;
    eq(drawn(), false, 'a later frame: dropped');
end);

test('no tooltip while the mouse turns the camera or the game is not in front', function ()
    package.loaded['modules.camera.init'] = { lookActive = function () return st.looking == true; end };
    package.loaded['modules.ui.cursor'] = { sys = { front = function () return st.front ~= false; end } };
    package.loaded['modules.ui.widgets'] = nil;
    local W2 = require('modules.ui.widgets');
    W2.tipLayout = function () return {}, 100, 40; end
    st.frame = 20;
    st.looking = true;
    W2.tip({ 'Macro' });
    local before = st.panels; W2.drawTip();
    eq(st.panels, before, 'mouselook: none');
    st.looking, st.front = false, false;
    W2.tip({ 'Macro' });
    before = st.panels; W2.drawTip();
    eq(st.panels, before, 'another window in front: none');
    st.front = nil;
    W2.tip({ 'Macro' });
    before = st.panels; W2.drawTip();
    eq(st.panels, before + 1, 'the mouse free: drawn');
    package.loaded['modules.camera.init'], package.loaded['modules.ui.cursor'] = nil, nil;
    package.loaded['modules.ui.widgets'] = W;
end);

test('a slot ImGui keeps focused from a mouse click is not hovered unless the pad is the input in use', function ()
    local nav = { here = true, active = false };
    nav.padActive = function () return nav.active; end
    package.loaded['modules.pad.nav'] = nav;
    st.hovered, st.focused = false, true;   -- the macro's slot was clicked; the mouse has gone elsewhere
    eq(W.over(), false, 'the pad was in a window, the mouse is in use: not hovered (the stuck tooltip)');
    nav.active = true;
    eq(W.over(), true, 'the pad in use: its focused slot is');
    nav.here, nav.active = false, false;
    eq(W.over(), false, 'the pad not in the windows');
    st.hovered = true;
    eq(W.over(), true, 'the mouse over it');
    -- the real pad nav: left "here" by a window the pad went to, then the mouse used
    package.loaded['modules.pad.nav'] = nil;
    local real = require('modules.pad.nav');
    real.here = true;
    real.padAt = -1;   -- (the pad last used before the mouse, whatever the clock reads)
    real.touched();
    st.hovered, st.focused = false, true;
    eq(W.over(), false, 'the mouse used since: the clicked slot is not hovered');
    real.here = false;
    package.loaded['modules.pad.nav'] = nil;
    st.hovered, st.focused = false, false;
end);

test("the pad the input in use (Gamepad): a hotbar slot clicked with the mouse isn't hovered by the pad's focus", function ()
    package.loaded['modules.pad.nav'] = nil;
    local nav = require('modules.pad.nav');
    local pad0, wm0 = package.loaded['modules.pad.init'], package.loaded['modules.ui.wm'];
    package.loaded['modules.pad.init'] = { inputMode = function () return 'pad'; end };   -- the mouse never switches it
    local wm = { drawingHud = true };
    package.loaded['modules.ui.wm'] = wm;
    nav.here = true;
    nav.shim();
    st.hovered, st.focused = false, true;   -- the slot ImGui's focus stayed on from the click
    eq(imgui.IsItemHovered(), false, 'a HUD slot: the mouse only');
    eq(W.over(), false, 'nor by the pad');
    st.hovered = true;
    eq(imgui.IsItemHovered(), true, 'the mouse over it: hovered');
    st.hovered = false;
    wm.drawingHud = false;
    eq(imgui.IsItemHovered(), true, "a window's element: the pad's focus is its hover");
    eq(W.over(), true);
    nav.unshim();
    nav.here = false;
    package.loaded['modules.pad.init'], package.loaded['modules.ui.wm'] = pad0, wm0;
    package.loaded['modules.pad.nav'] = nil;
    st.hovered, st.focused = false, false;
end);

test('GitHub #5: a spell clicked on the hotbar, the mouse moved off: its tooltip goes (it followed the cursor)', function ()
    -- 0.9.3.2: a pad seen and a window opened (the pad's nav sent there), closed with the mouse: nav "here" stayed.
    -- The click focused the slot, and W.over took that focus as hover every frame, the card drawn at the mouse.
    package.loaded['modules.pad.nav'] = nil;
    local nav = require('modules.pad.nav');
    local pad0, wm0 = package.loaded['modules.pad.init'], package.loaded['modules.ui.wm'];
    local mode = nil;   -- Input: unset (Auto), a pad plugged in
    package.loaded['modules.pad.init'] = { inputMode = function () return mode; end };
    local wm = { drawingHud = true };   -- the hotbar draws as a HUD element
    package.loaded['modules.ui.wm'] = wm;
    W.tipBlocked = function () return nil; end
    nav.here, nav.padAt = true, -1;   -- left there by a window the pad went to (the pad used before the mouse)
    nav.touched();                   -- the mouse used since
    nav.shim();
    local function frame(hovered, focused)
        st.frame = st.frame + 1;
        st.hovered, st.focused = hovered, focused;
        if W.over() then W.tip({ 'Enblizzard' }); end
        return drawn();
    end
    eq(frame(true, false), true, 'hovered: its card');
    eq(frame(true, true), true, 'clicked (ImGui focuses it): its card');
    eq(frame(false, true), false, 'the mouse moved off, the cast over: none');
    eq(frame(false, true), false, 'and still none');
    mode = 'pad';   -- Gamepad mode: the mouse never switches the input, a HUD slot still only the mouse's
    eq(frame(false, true), false, 'Gamepad mode: none');
    nav.unshim();
    nav.here = false;
    package.loaded['modules.pad.init'], package.loaded['modules.ui.wm'] = pad0, wm0;
    package.loaded['modules.pad.nav'] = nil;
    st.hovered, st.focused = false, false;
end);

test("the test driver's `check tip`: none, any, or its first line's text", function ()
    local steps = require('modules.testdrive.steps');
    local c = steps.check('tip none');
    eq(c and c.what, 'tip', 'a check kind');
    local td = require('modules.testdrive.init');
    W.lastTip = nil;
    eq(select(1, td.checkNow(steps.check('tip none'))), true, 'none drawn');
    W.lastTip = { at = os.clock(), text = 'Macro' };
    eq(select(1, td.checkNow(steps.check('tip none'))), false, 'one drawn now');
    eq(select(1, td.checkNow(steps.check('tip macro'))), true, 'its text');
    eq(select(1, td.checkNow(steps.check('tip any'))), true, 'any');
    W.lastTip = { at = os.clock() - 1, text = 'Macro' };
    eq(select(1, td.checkNow(steps.check('tip none'))), true, 'a second ago: gone');
    W.lastTip = nil;
end);

test('the pad leaving the windows with none open: it is no longer there', function ()
    local src = io.open('addon/xihq/modules/pad/init.lua', 'rb');
    if not src then return; end   -- (run from elsewhere)
    local text = src:read('*a'); src:close();
    eq(text:find("if M.nav.away and not M.nav.wants() then M.nav.away(); end", 1, true) ~= nil, true,
        'pad/init: away when windows -> elsewhere with nothing open');
end);

theme.panel = realPanel;
W.tipLayout = realLayout;
package.loaded['imgui'] = imgui0;
package.loaded['modules.ui.widgets'] = nil;
setmetatable(_G, savedMeta);
return results;
