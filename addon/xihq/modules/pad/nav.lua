--[[
* XIHQ - a gamepad in XIHQ's windows (controller mode's "windows", modules/pad): ImGui's own gamepad navigation.
*
*   D-pad / left stick   from button to button (ImGui's nav, fed the pad: io:AddKeyEvent); on a slider, left /
*                        right move it (W.nudge)
*   confirm              presses the one you're on (a click there)
*   X                    its right-click (a slot's menu, an item's)
*   Y                    its double-click (use, equip)
*   cancel               closes the menu up, else the window on top (Esc)
*   L1 / R1              the window before / after (of those open); in the settings, the page before / after
*   Start                the Main Menu, open or shut
*   Select               back to the field (the windows stay open)
*
* XIHQ's buttons are ImGui items (InvisibleButton) that act on a mouse click (imgui.IsItemClicked), so while the pad
* is here IsItemClicked also answers for the item ImGui's nav is on as the pad presses it (M.shim). ImGui's gamepad
* nav is on only while the pad is here: other add-ons' windows and the mouse are as before.
--]]

local imgui = require('imgui');
local debug = require('lib.debug');

local M = { here = false };

M.sys = {
    wm = function () return require('modules.ui.wm'); end,
    W = function () return require('modules.ui.widgets'); end,
    io = function () return imgui.GetIO(); end,
    now = os.clock,
    act = function () end,   -- (id) a pad control (modules/pad/wire): 'menu'
    -- L1 / R1 in a window with pages of its own: its page before / after (true when it took them)
    pages = function (id, dir)
        if id ~= 'xihqconfig' then return false; end
        local ok, cfg = pcall(require, 'modules.ui.windows.xihqconfig');
        if not ok or type(cfg.step) ~= 'function' then return false; end
        return (pcall(cfg.step, dir));
    end,
};

-- ImGui's keyboard nav, fed the pad: its gamepad nav needs the backend to see a pad of its own (HasGamepad, set
-- each frame from XInput), which a DirectInput pad or the test driver's never is. Space activates.
local KEY = {
    a = 'ImGuiKey_Space', up = 'ImGuiKey_UpArrow', down = 'ImGuiKey_DownArrow',
    left = 'ImGuiKey_LeftArrow', right = 'ImGuiKey_RightArrow',
};
-- the left stick as the D-pad: { axis, sign, the D-pad's button }
local STICK = { { 'lx', -1, 'left' }, { 'lx', 1, 'right' }, { 'ly', 1, 'up' }, { 'ly', -1, 'down' } };
M.STICK_DEAD = 0.5;

local fed = {};        -- ImGui key name -> down / value fed last
local saved;           -- io's flags before
M.clickNow = false;    -- confirm pressed this frame (IsItemClicked(0) answers for the nav's item)
M.rightNow = false;    -- X pressed this frame (IsItemClicked(1))

local function key(name) return rawget(_G, name); end

local function feed(name, down, value)
    local k = key(name);
    if not k then return; end
    local io = M.sys.io();
    if not io then return; end
    if value ~= nil then
        local v = down and value or 0;
        if fed[name] == v then return; end
        fed[name] = v;
        pcall(function () io:AddKeyAnalogEvent(k, down, v); end);
    else
        down = down and true or false;
        if fed[name] == down then return; end
        fed[name] = down;
        pcall(function () io:AddKeyEvent(k, down); end);
    end
end

---The framed windows open, in the order they sit (the top one last).
function M.windows()
    local wm = M.sys.wm();
    local out = {};
    for _, id in ipairs(wm.stack or {}) do
        local d = wm.defs[id];
        if d and not d.hud and wm.isOpen(id) then out[#out + 1] = id; end
    end
    return out;
end

---Whether the pad is to be in XIHQ's windows now.
function M.wants()
    if not M.here then return false; end
    local W = M.sys.W();
    if W.menu then return true; end
    return #M.windows() > 0;
end

---The pad goes to the windows (true when there's one open to go to).
function M.go(id)
    local wins = M.windows();
    id = id or wins[#wins];
    if not id then return false; end
    local wm = M.sys.wm();
    if M.here and wm.focusNext == id then return true; end   -- (sent there already this frame: opening it did)
    M.here = true;
    M.wantInit = true;   -- the window's first button takes the pad (W.navInit)
    wm.focusNext = id;
    if debug.on then debug.log('pad: to the window %s', id); end
    return true;
end

---Back to the field (the windows stay open).
function M.away()
    M.here = false;
end

---The context changed to windows: ImGui's gamepad nav on.
function M.enter()
    local io = M.sys.io();
    if not io then return; end
    pcall(function ()
        saved = saved or { cfg = io.ConfigFlags, back = io.BackendFlags };
        io.ConfigFlags = bit.bor(io.ConfigFlags, ImGuiConfigFlags_NavEnableKeyboard);
    end);
    pcall(function () imgui.SetNavCursorVisible(true); end);
end

---The context left windows: every key let go, ImGui's flags as they were.
function M.leave()
    for name, v in pairs(fed) do
        if v == true or (type(v) == 'number' and v ~= 0) then feed(name, false, type(v) == 'number' and 0 or nil); end
    end
    fed = {};
    M.clickNow, M.rightNow, M.yNow = false, false, false;
    M.holdLR, M.nudge, M.nudgeFast, nudgeAt = false, 0, false, nil;
    M.items, M.last, M.focusTo, heldDir = {}, {}, nil, nil;
    M.tabStep, M.tabsAt = 0, nil;
    local io = M.sys.io();
    if io and saved then
        pcall(function ()
            io.ConfigFlags = bit.band(io.ConfigFlags, bit.bnot(ImGuiConfigFlags_NavEnableKeyboard))
                + bit.band(saved.cfg, ImGuiConfigFlags_NavEnableKeyboard);
        end);
    end
    saved = nil;
end

---The next window open (dir 1) or the one before (-1).
function M.cycle(dir)
    local wins = M.windows();
    if #wins < 2 then return; end
    -- the top one is last; the next is the bottom one (it comes to the top), the one before the one under it
    local id = dir > 0 and wins[1] or wins[#wins - 1];
    M.sys.wm().focusNext = id;   -- (wm raises it as it takes the focus)
end

---Every frame the pad is in the windows: b, ax its state, pressed / released this frame.
M.NUDGE_WAIT, M.NUDGE_EVERY, M.NUDGE_FAST = 0.35, 0.06, 1.2;   -- seconds: a held left / right on a slider
local nudgeAt;   -- { dir, t0, nextAt } while left / right is held on a slider

-- On a slider (W.nudge marked it last frame) left / right step its value: M.nudge -1 / 0 / 1 this frame.
local function nudging(lr, b, ax)
    M.nudge, M.nudgeFast = 0, false;
    local lx = ax.lx or 0;
    local dir = (b.right or lx > 0.5) and 1 or ((b.left or lx < -0.5) and -1 or 0);
    if not lr or dir == 0 then nudgeAt = nil; return; end
    local now = M.sys.now();
    if not nudgeAt or nudgeAt.dir ~= dir then
        nudgeAt = { dir = dir, t0 = now, nextAt = now + M.NUDGE_WAIT };
        M.nudge = dir;
    elseif now >= nudgeAt.nextAt then
        nudgeAt.nextAt = now + M.NUDGE_EVERY;
        M.nudge, M.nudgeFast = dir, now - nudgeAt.t0 > M.NUDGE_FAST;
    end
end

-- ---------------------------------------------------------------- moving the pad's place
-- XIHQ's buttons (W.navItem) say where they are each frame in the window that has the focus; the D-pad goes to
-- the nearest one its way, which takes the focus as it's drawn (SetKeyboardFocusHere). ImGui's own nav moves
-- aren't used: its key events never moved it in the game (the focus itself, and IsItemFocused, do work).

M.items, M.last = {}, {};          -- this frame's buttons, and last frame's: { id, x, y, w, h, focused }
M.REPEAT_WAIT, M.REPEAT_EVERY = 0.40, 0.12;   -- seconds: a direction held
local DIRS = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } };
local heldDir;   -- { dir, nextAt }

---The button nearest from 'from' going dir (up / down / left / right), of items; nil when none that way.
function M.nearest(items, from, dir)
    local d = DIRS[dir];
    if not d then return nil; end
    local fx, fy = from.x + from.w / 2, from.y + from.h / 2;
    if d[2] ~= 0 then
        -- up / down: the next row first (of those above or below it, side by side with it if any are), then the
        -- nearest across: a narrow tick box between two wide buttons isn't stepped over
        local list = {};
        for _, it in ipairs(items) do
            if it ~= from and it.id ~= from.id then
                local cy = it.y + it.h / 2;
                if (cy - fy) * d[2] > math.min((from.h + it.h) / 4, 4) then list[#list + 1] = it; end
            end
        end
        local beside = {};
        for _, it in ipairs(list) do
            if it.x < from.x + from.w and it.x + it.w > from.x then beside[#beside + 1] = it; end
        end
        if #beside > 0 then list = beside; end
        local best, bestA, bestX;
        for _, it in ipairs(list) do
            local along = math.abs(it.y + it.h / 2 - fy);
            local across = math.abs(it.x + it.w / 2 - fx);
            if not bestA or along < bestA - 4 or (math.abs(along - bestA) <= 4 and across < bestX) then
                best, bestA, bestX = it, along, across;
            end
        end
        return best;
    end
    local best, bestS;
    for _, it in ipairs(items) do
        if it ~= from and it.id ~= from.id then
            local cx, cy = it.x + it.w / 2, it.y + it.h / 2;
            local along = (cx - fx) * d[1] + (cy - fy) * d[2];        -- how far its way
            local across = math.abs((cx - fx) * d[2]) + math.abs((cy - fy) * d[1]);   -- how far off the line
            -- (its way: past the edge facing it, not just its centre)
            local edge = d[1] ~= 0 and (from.w + it.w) / 4 or (from.h + it.h) / 4;
            if along > math.min(edge, 4) then
                local score = along + across * 2;
                if not bestS or score < bestS then best, bestS = it, score; end
            end
        end
    end
    return best;
end

---Where dir goes from 'from': the nearest that way on its own level (an item drawn with a scope, W.navScope: the
---settings' categories, their pages, a page's settings). The D-pad stays in a level; only B leaves it.
function M.target(items, from, dir)
    if from.scope then
        local mine = {};
        for _, it in ipairs(items) do if it.scope == from.scope then mine[#mine + 1] = it; end end
        items = mine;
    end
    return M.nearest(items, from, dir);
end

-- A direction pressed (or held: again after a wait): the button that way is to take the focus.
local function moving(held, now)
    local dir;
    for n in pairs(DIRS) do if held[n] then dir = n; break; end end
    if not dir then heldDir = nil; return; end
    if heldDir and heldDir.dir == dir and now < heldDir.nextAt then return; end
    heldDir = { dir = dir, nextAt = now + ((heldDir and heldDir.dir == dir) and M.REPEAT_EVERY or M.REPEAT_WAIT) };
    M.dirNow = dir;   -- (a window that moves its own way reads it: the pad's Main Menu)
    local items = M.last;
    if #items == 0 then return; end
    local from;
    for _, it in ipairs(items) do if it.focused then from = it; break; end end
    local to = from and M.target(items, from, dir) or items[1];
    if to then
        M.focusTo = to.id;
        if debug.on then debug.log('pad: %s to %s', dir, tostring(to.id)); end
    end
end

---The mouse or the keyboard was used (xihq: its mouse and key events): the pad's hints go until the pad is again.
function M.touched()
    M.otherAt = M.sys.now();
end

---The mouse or keyboard used on purpose (a click on XIHQ, a hotbar key): Auto-detect's switch to the mouse's HUD
---(modules/pad/init inUse). A move, a drag, a click in the world (the camera), typing or walking isn't.
M.kbmAt = -1;
function M.chose()
    local t = M.sys.now();
    M.kbmAt, M.otherAt = t, t;
end

local CLICKS = { [0x201] = true, [0x204] = true, [0x207] = true };   -- (a button down: left, right, middle)
---Whether the mouse is over XIHQ (a window or a HUD element: ImGui has it).
function M.overXihq()
    local ok, want = pcall(function () return require('imgui').GetIO().WantCaptureMouse; end);
    return ok and want == true;
end

local MOUSE_BUTTONS = { [0x201] = true, [0x204] = true, [0x207] = true, [0x20A] = true, [0x20B] = true };
local lastXY;
---A mouse event (message, x, y): a button, the wheel or a real move (not XIHQ's own small ones) is the mouse in use.
function M.mouseSeen(msg, x, y)
    local okP, pad = pcall(require, 'modules.pad.init');
    if okP and pad.vcursor and pad.vcursor.on then return; end   -- the pad's own cursor: still the pad
    msg = tonumber(msg);
    local cur = package.loaded['modules.ui.cursor'];   -- (hidden by B: back at a click or a real move)
    local hf = package.loaded['modules.pad.hudfocus'];   -- (HUD focus: the mouse takes over)
    if MOUSE_BUTTONS[msg] then
        M.touched();
        if CLICKS[msg] and M.overXihq() then M.chose(); end
        if cur then cur.padHidden = false; end
        if hf then hf.off(); end
        return;
    end
    if msg ~= 0x200 or not tonumber(x) or not tonumber(y) then return; end
    if lastXY and (math.abs(x - lastXY[1]) + math.abs(y - lastXY[2])) > 6 then
        M.touched();
        if cur then cur.padHidden = false; end
        if hf then hf.off(); end
    end
    lastXY = { x, y };
end

---The pad is what's in use in the windows: it's here, and pressed since the mouse or keyboard last were.
function M.padActive()
    if not M.here then return false; end
    local pad = package.loaded['modules.pad.init'];
    if pad and pad.inputMode and pad.inputMode() == 'pad' then return true; end   -- Gamepad: the mouse doesn't switch it
    return (M.padAt or 0) >= (M.otherAt or -1);
end

---Called by each XIHQ button as it's drawn (widgets: W.navItem).
function M.item(id, x, y, w, h, focused, scope)
    M.items[#M.items + 1] = { id = id, x = x, y = y, w = w, h = h, focused = focused, scope = scope };
    if focused then M.focusRect = { id = id, x = x, y = y, w = w, h = h, frame = M.frameNo }; end   -- (the hand)
end

---The focused element takes btn (0 A, 1 X, 2 Y) this frame, named label for the hint pill (modules/pad/overlay).
local BTN = { [0] = 'a', [1] = 'x', [2] = 'y' };
---The frame offers are kept by: the windows' (frameNo), or HUD focus's while it's on.
function M.offerFrame()
    local hf = package.loaded['modules.pad.hudfocus'];
    if hf and hf.on then return 'h' .. tostring(hf.frameNo); end
    return M.frameNo;
end

function M.offer(btn, label)
    local b = BTN[btn or 0];
    if not b then return; end
    M.offers = M.offers or {};
    local f = M.offerFrame();
    local was = M.offers[b];
    if was and was.frame == f and was.label and not label then return; end   -- a named offer stands
    M.offers[b] = { frame = f, label = label };
end

function M.frame(b, ax, pressed, released)
    local lr = M.holdLR;   -- the pad was on a slider last frame: left / right are its
    M.holdLR = false;
    nudging(lr, b, ax);
    local held = {};
    for n in pairs(KEY) do held[n] = b[n]; end
    for _, s in ipairs(STICK) do if (ax[s[1]] or 0) * s[2] > M.STICK_DEAD then held[s[3]] = true; end end
    if lr then held.left, held.right = nil, nil; end
    if next(pressed) or next(held) then M.padAt = M.sys.now(); end
    local tabsShown = M.tabsAt ~= nil and M.tabsAt == M.frameNo;   -- the window with the focus drew tabs last frame
    M.tabStep = 0;
    held.a = nil;
    M.last, M.items = M.items, {};
    M.dirNow = nil;
    moving(held, M.sys.now());
    M.frameNo = (M.frameNo or 0) + 1;
    M.clickNow = pressed.a == true;
    M.rightNow = pressed.x == true;
    M.yNow = pressed.y == true;
    if pressed.x then   -- X again on the target's menu (opened by X in the world): closed
        local W = M.sys.W();
        if W.menu and W.menu.world then
            W.menu, M.rightNow = nil, false;
            if not M.wants() then M.away(); end
        end
    end
    if pressed.b then
        local wm = M.sys.wm();
        -- a window may take B first (Actions: from its list back to its categories), unless a menu is up
        local wins = M.windows();
        local d = wm.defs and wm.defs[wins[#wins] or ''];
        local W = M.sys.W();
        local took = false;
        if d and d.padBack and not W.menu then
            local ok, r = pcall(d.padBack);
            took = ok and r == true;
        end
        if not took then wm.escape(); end
        if not M.wants() then M.away(); end
    end
    -- L1 / R1 let go with nothing else pressed meanwhile (LB + R3 is the pad's cursor): the window's tabs
    -- (W.padTabs), else its pages (the settings), else the next window; with L2 held always the next window
    M.shoulder = M.shoulder or {};
    for n in pairs({ l1 = true, r1 = true }) do if pressed[n] then M.shoulder[n] = true; end end
    for k in pairs(pressed) do
        for _, sh in ipairs({ 'l1', 'r1' }) do
            if k ~= sh and b[sh] then
                M.shoulder[sh] = false;
                if k == 'l1' or k == 'r1' then M.shoulder[k] = false; end
            end
        end
    end
    for n, dir in pairs({ l1 = -1, r1 = 1 }) do
        if released[n] then
            if M.shoulder[n] then
                local wins = M.windows();
                if b.l2 then M.cycle(dir);
                elseif tabsShown then M.tabStep = dir;
                elseif not M.sys.pages(wins[#wins], dir) then M.cycle(dir); end
            end
            M.shoulder[n] = nil;
        end
    end
    if pressed.start then M.sys.act('menu'); end
    if pressed.select then M.away(); end
end

-- ---------------------------------------------------------------- the click shim

local realClicked, realHovered;

---HUD focus: whether the ImGui item just drawn is its focused element (the last one reported, and its own box
---where that one's is: an item drawn without a report isn't taken for the one before it).
function M.hudHere()
    local hf = package.loaded['modules.pad.hudfocus'];
    local W = M.sys.W();
    local l = W and W.lastNav;
    if not (hf and l) then return false; end
    local x, y = l.x, l.y;
    local ok, a, b = pcall(imgui.GetItemRectMin);
    if ok and type(a) == 'table' then a, b = a.x or a[1], a.y or a[2]; end
    if ok and tonumber(a) and tonumber(b) then
        if math.abs(a - x) > 2 or math.abs(b - y) > 2 then return false; end
    end
    return hf.isFocused(l.id, x, y);
end

---imgui.IsItemClicked answers for the item the pad's nav is on, as the pad presses it.
function M.shim()
    if realClicked then return; end
    realClicked = imgui.IsItemClicked;
    if type(realClicked) ~= 'function' then realClicked = nil; return; end
    imgui.IsItemClicked = function (btn, ...)
        if realClicked(btn, ...) then return true; end
        local hf = package.loaded['modules.pad.hudfocus'];
        if hf and hf.on then   -- HUD focus: the element just drawn, if it's the focused one
            btn = btn or 0;
            if btn ~= 0 and btn ~= 1 then return false; end
            if not M.hudHere() then return false; end
            M.offer(btn);
            return ((btn == 0 and hf.clickNow) or (btn == 1 and hf.rightNow)) == true;
        end
        if not M.here then return false; end
        btn = btn or 0;
        if btn ~= 0 and btn ~= 1 then return false; end
        local ok, focused = pcall(imgui.IsItemFocused);
        focused = ok and focused == true;
        if focused then M.offer(btn); end   -- (the hint pill: what A / X do here)
        return focused and ((btn == 0 and M.clickNow) or (btn == 1 and M.rightNow)) == true;
    end
    -- the focused element counts as hovered while the pad is the input in use: its tooltip and lit look
    realHovered = imgui.IsItemHovered;
    if type(realHovered) == 'function' then
        imgui.IsItemHovered = function (...)
            if realHovered(...) then return true; end
            local hf = package.loaded['modules.pad.hudfocus'];
            if hf and hf.on then return M.hudHere(); end
            if not M.padActive() then return false; end
            local ok, focused = pcall(imgui.IsItemFocused);
            return ok and focused == true;
        end
    else
        realHovered = nil;
    end
end

---The shim taken out (unload).
function M.unshim()
    if realClicked then imgui.IsItemClicked = realClicked; realClicked = nil; end
    if realHovered then imgui.IsItemHovered = realHovered; realHovered = nil; end
end

return M;
