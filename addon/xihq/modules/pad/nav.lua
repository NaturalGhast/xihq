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
    -- L1 / R1 in a window with pages of its own (the settings' pages, the Actions' categories): its page before /
    -- after (true when it took them)
    pages = function (id, dir)
        if id ~= 'xihqconfig' and id ~= 'actions' then return false; end
        local ok, w = pcall(require, 'modules.ui.windows.' .. id);
        if not ok or type(w) ~= 'table' or type(w.step) ~= 'function' then return false; end
        local okS, took = pcall(w.step, dir);
        return okS and took ~= false;
    end,
};

-- ImGui's keyboard nav, fed the pad: its gamepad nav needs the backend to see a pad of its own (HasGamepad, set
-- each frame from XInput), which a DirectInput pad or the test driver's never is. Space activates.
local KEY = {
    a = 'ImGuiKey_Space', up = 'ImGuiKey_UpArrow', down = 'ImGuiKey_DownArrow',
    left = 'ImGuiKey_LeftArrow', right = 'ImGuiKey_RightArrow',
};
-- (the left stick is never the windows': it walks, as XIV's, with a window open; the D-pad moves the hand)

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

-- The window that took the pad from a game menu (modules/pad/wire takesPad, with the game holding the keys: the
-- Moogle's Mog Safe, its Delivery Box): closed with that menu still up, the pad is the game's keys again, not
-- another window's left open (Wide Scan, the map).
M.fromGame = nil;

---With a game menu holding the keys (by) and the window that took the pad from it closed: the pad out of the
---windows (true). The menu gone: forgotten.
function M.gameReturn(by)
    local id = M.fromGame;
    if not id then return false; end
    if not by then M.fromGame = nil; return false; end
    local ok, open = pcall(function () return M.sys.wm().isOpen(id); end);
    if ok and open then return false; end
    M.fromGame = nil;
    if not M.here then return false; end
    M.here = false;
    if debug.on then debug.log('pad: %s closed, its game menu up: back to the game', id); end
    return true;
end

---Whether every window open follows the game's own cursor (def.gameKeys: the Moogle's menu, Yes / No, K.O.), and
---at least one is: with the game holding the keys, the pad is its keys there, not the windows' (modules/pad/init).
function M.onlyGameKeys()
    local wm = M.sys.wm();
    local wins = M.windows();
    if #wins == 0 or M.sys.W().menu then return false; end
    for _, id in ipairs(wins) do
        if not (wm.defs[id] and wm.defs[id].gameKeys) then return false; end
    end
    return true;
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
    M.cur, M.curPending, M.lastItem = nil, 0, nil;
    M.tabStep, M.tabsAt, M.subStep, M.subAt = 0, nil, 0, nil;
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
    local dir = b.right and 1 or (b.left and -1 or 0);   -- (the D-pad's: never the left stick)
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
local DIR_ORDER = { 'up', 'down', 'left', 'right' };   -- (two held: the first; pairs() order varies by run)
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
        -- its level only; and left / right in a level only along its row (an open category's pages, indented under
        -- it, are up / down's: not right's)
        local side = dir == 'left' or dir == 'right';
        local mine = {};
        for _, it in ipairs(items) do
            if it.scope == from.scope and (not side or (it.y < from.y + from.h and it.y + it.h > from.y)) then
                mine[#mine + 1] = it;
            end
        end
        items = mine;
    end
    return M.nearest(items, from, dir);
end

-- A direction pressed (or held: again after a wait): the button that way is to take the focus.
local function moving(held, now)
    local dir;
    for _, n in ipairs(DIR_ORDER) do if held[n] then dir = n; break; end end
    if not dir then heldDir = nil; return; end
    if heldDir and heldDir.dir == dir and now < heldDir.nextAt then return; end
    heldDir = { dir = dir, nextAt = now + ((heldDir and heldDir.dir == dir) and M.REPEAT_EVERY or M.REPEAT_WAIT) };
    M.dirNow = dir;   -- (a window that moves its own way reads it: the pad's Main Menu)
    local items = M.last;
    if #items == 0 then return; end
    local from;
    for _, it in ipairs(items) do if it.focused then from = it; break; end end
    if not from and M.cur then   -- ImGui's focus not (yet) there: the element the pad was sent to
        for _, it in ipairs(items) do if it.id == M.cur then from = it; break; end end
    end
    -- nothing that way in its level (down from a page's last setting): it stays (not to the window's first
    -- element, its top: that was "and / or" falling through on nil); nowhere yet: the first
    local to;
    if from then to = M.target(items, from, dir); else to = items[1]; end
    if to then
        M.focusTo = to.id;
        if debug.on then debug.log('pad: %s to %s', dir, tostring(to.id)); end
    end
end

---The mouse or the keyboard was used (xihq: its mouse and key events): the pad's hints go until the pad is again.
function M.touched()
    M.otherAt = M.sys.now();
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

-- The element the pad is on, by its id: the one it was sent to (focusTo, drawn) or ImGui's focus on one. ImGui's
-- focus can miss a frame or more (SetKeyboardFocusHere into another child window as A is still held: a settings
-- page from its list), and the pad's place is this, not "nothing focused" (that sent the D-pad to the window's
-- first element, its top). curPending: frames left to ask ImGui again.
M.cur, M.curPending = nil, 0;
M.RETRY = 10;

---Whether the ImGui item just drawn is M.cur (its id and its box: W.navItem's last), for the click shim.
function M.isCur(id)
    local l = M.lastItem;
    if not (M.cur and l and l.id == M.cur) then return false; end
    if id ~= nil and id ~= M.cur then return false; end
    if (M.curAt or -1) >= (M.frameNo or 0) then return false; end   -- (sent there this frame: the A that sent it isn't its)
    local ok, a, b = pcall(imgui.GetItemRectMin);
    if ok and type(a) == 'table' then a, b = a.x or a[1], a.y or a[2]; end
    if ok and tonumber(a) and tonumber(b) and (math.abs(a - l.x) > 2 or math.abs(b - l.y) > 2) then return false; end
    return true;
end

---Called by each XIHQ button as it's drawn (widgets: W.navItem).
function M.item(id, x, y, w, h, focused, scope)
    M.items[#M.items + 1] = { id = id, x = x, y = y, w = w, h = h, focused = focused, scope = scope };
    if focused and M.cur ~= id then M.cur, M.curPending = id, 0; elseif focused then M.curPending = 0; end
    if focused or id == M.cur then   -- (the hand: drawn this frame, by the windows' draw count, or it's gone)
        local wm = package.loaded['modules.ui.wm'];
        M.focusRect = { id = id, x = x, y = y, w = w, h = h, frame = M.frameNo, drawn = wm and wm.frames };
    end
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
    if lr then held.left, held.right = nil, nil; end
    -- (held keeps it in use only while it is: a button held on, or stuck, doesn't take it back from the mouse)
    if next(pressed) or (next(held) and (M.padAt or 0) >= (M.otherAt or -1)) then M.padAt = M.sys.now(); end
    local tabsShown = M.tabsAt ~= nil and M.tabsAt == M.frameNo;   -- the window with the focus drew tabs last frame
    local subShown = M.subAt ~= nil and M.subAt == M.frameNo;     -- and a second row (W.padSubTabs)
    M.tabStep, M.subStep = 0, 0;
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
    if pressed.b and M.closeTopPopup() then
        pressed.b = nil;   -- (an ImGui popup open: B closes it first)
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
        local closed;
        if not took then closed = wm.escape(); end
        if debug.on then
            local f = M.focusRect;
            debug.log('pad: B in %s (hand %s, frame %s of %s): %s', tostring(wins[#wins]), tostring(f and f.id),
                tostring(f and f.frame), tostring(M.frameNo), took and 'its own back' or (closed and 'closed' or 'nothing closed'));
        end
        if not M.wants() then M.away(); end
    end
    -- L1 / R1 let go with nothing else pressed meanwhile (LB + R3 is the pad's cursor): the window's tabs
    -- (W.padTabs), else its pages (the settings), else the next window; with L2 or R2 held its second row
    -- (W.padSubTabs), else the next window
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
                if b.l2 or b.r2 then
                    if subShown then M.subStep = dir; else M.cycle(dir); end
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

local realClicked, realHovered, realTooltip;
local realPopup = {};   -- ImGui's popup begins (name -> function), wrapped: B closes the top one

-- ImGui popups drawn open (the chat's channel list, a tab's menu...): those of the last frame drawn, in the order
-- begun (the last the top one).
local popFrame, popList = -1, {};
local function frameCount()
    local ok, f = pcall(imgui.GetFrameCount);
    return ok and tonumber(f) or 0;
end
local function notePopup(key)
    local f = frameCount();
    if f ~= popFrame then popFrame, popList = f, {}; end
    popList[#popList + 1] = key;
end

---The top ImGui popup open (its key), or nil.
function M.popupTop()
    if popFrame >= frameCount() - 1 and #popList > 0 then return popList[#popList]; end
    return nil;
end

M.closeKey = nil;   -- the popup B closes (next time it's begun)

---B with an ImGui popup open: it's closed (the focus stays on what opened it). True when there was one.
function M.closeTopPopup()
    local top = M.popupTop();
    if not top then return false; end
    M.closeKey = top;
    popList[#popList] = nil;
    return true;
end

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
        focused = (ok and focused == true) or M.isCur();
        if focused then M.offer(btn); end   -- (the hint pill: what A / X do here)
        return focused and ((btn == 0 and M.clickNow) or (btn == 1 and M.rightNow)) == true;
    end
    -- ImGui's popups: each one drawn open is noted (B closes the top one: closed when it's begun next)
    for _, name in ipairs({ 'BeginPopup', 'BeginPopupContextItem', 'BeginPopupContextWindow' }) do
        local real = imgui[name];
        if type(real) == 'function' then
            realPopup[name] = real;
            imgui[name] = function (id, ...)
                local open = real(id, ...);
                if open then
                    local key = name .. ':' .. tostring(id);
                    if M.closeKey == key then
                        M.closeKey = nil;
                        pcall(imgui.CloseCurrentPopup);
                    else
                        notePopup(key);
                    end
                end
                return open;
            end
        end
    end
    -- ImGui's own tooltips (SetTooltip) while the pad is the input in use: beside the focused element, as XIHQ's
    -- (widgets.padTipAt), never at the mouse
    realTooltip = imgui.SetTooltip;
    if type(realTooltip) == 'function' then
        imgui.SetTooltip = function (text, ...)
            local W = M.sys.W();
            if W and W.padTipAt then
                local ok, place = pcall(function ()
                    local a, b = imgui.CalcTextSize(tostring(text));
                    if type(a) == 'table' then a, b = a.x or a[1], a.y or a[2]; end
                    local io = imgui.GetIO();
                    return W.padTipAt((tonumber(a) or 100) + 16, (tonumber(b) or 16) + 12, io.DisplaySize.x, io.DisplaySize.y);
                end);
                if ok and place == false then return; end   -- (the pad's focus just moved: none yet)
                if ok and place then pcall(imgui.SetNextWindowPos, { place[1], place[2] }); end
            end
            return realTooltip(text, ...);
        end
    else
        realTooltip = nil;
    end
    -- the focused element counts as hovered while the pad is the input in use: its tooltip and lit look
    realHovered = imgui.IsItemHovered;
    if type(realHovered) == 'function' then
        imgui.IsItemHovered = function (...)
            -- the pad in use: only its focused element is hovered (the mouse left where it was shows nothing:
            -- no tooltip at the mouse); the mouse moved or clicked: its own again
            local hf = package.loaded['modules.pad.hudfocus'];
            if hf and hf.on then return M.hudHere(); end
            -- (a hotbar slot clicked with the mouse kept ImGui's focus: with the pad "in use" it counted as
            -- hovered for good, its tooltip never going)
            if not M.padActive() or M.onHud() then
                local cur = package.loaded['modules.ui.cursor'];
                if cur and cur.padHidden then return false; end   -- (the mouse hidden by the pad: nothing under it)
                return realHovered(...);
            end
            local ok, focused = pcall(imgui.IsItemFocused);
            return (ok and focused == true) or M.isCur();
        end
    else
        realHovered = nil;
    end
end

---Whether a HUD element is being drawn (the hotbars, the party list...): the pad's nav never goes there (its HUD
---focus does, modules/pad/hudfocus), so ImGui's focus on one is only where the mouse last clicked.
function M.onHud()
    local wm = package.loaded['modules.ui.wm'];
    return wm ~= nil and wm.drawingHud == true;
end

---Whether the mouse itself is over the ImGui item just drawn (not the pad's focus standing in for it).
function M.mouseOver()
    local f = realHovered or imgui.IsItemHovered;
    local ok, v = pcall(f);
    return ok and v == true;
end

---The shim taken out (unload).
function M.unshim()
    if realClicked then imgui.IsItemClicked = realClicked; realClicked = nil; end
    if realHovered then imgui.IsItemHovered = realHovered; realHovered = nil; end
    if realTooltip then imgui.SetTooltip = realTooltip; realTooltip = nil; end
    for name, real in pairs(realPopup) do imgui[name] = real; end
    realPopup = {};
end

return M;
