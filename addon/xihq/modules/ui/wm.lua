--[[
* XIHQ - windows: each one is drawn with FFXIV's frame, dragged by its title bar, opened and closed with
* its key, and closed with Esc (the one on top first). Positions and which are open are saved.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local debug = require('lib.debug');
local guard = require('modules.ui.imguard');

local M = { defs = {}, list = {}, stack = {}, S = nil };

---How far the left button has dragged (Ashita may give it as two numbers or as an { x, y } table).
local function dragDelta()
    local a, b = imgui.GetMouseDragDelta(0, 1);
    if type(a) == 'table' then return tonumber(a[1] or a.x) or 0, tonumber(a[2] or a.y) or 0; end
    if type(a) == 'userdata' then return tonumber(a.x) or 0, tonumber(a.y) or 0; end
    return tonumber(a) or 0, tonumber(b) or 0;
end
M.dragDelta = dragDelta;

-- Windows being dragged by XIHQ this frame (each its own: one window's drawing mustn't clear another's).
local moving = {};

local TITLE = 38;   -- title bar height at 1080p
local PAD   = 14;

---def: { id, title, w, h (1080p px), x, y (0..1 of the screen, first time), draw = fn(win),
---       resizable (every framed window is, by its corner, unless false; never smaller than w, h or minW, minH),
---       titleText = fn() -> the title shown (title stays its name), titleButtons = fn(right, y, s) (buttons in
---       the title bar, left of the close button; titleReserve: their width at 1080p, kept from dragging),
---       hud = true (no frame or title: a bar, list or gauge that stays up; not closed by Esc),
---       dock = fn(sw, sh) -> x, y, h or nil (kept against another window; dragging it moves that one: dockTo),
---       closeWith = id (closes when that window does),
---       canOpen = fn() -> true, or false and why (not opened, by anything; the why in chat),
---       escape = fn() -> true when it took an Esc (a HUD element that folds: after the framed windows),
---       imguiId = fn() -> its ImGui name (a HUD element that comes above the others: a new name makes a new
---       window, which ImGui puts on top), raise = true (a HUD element a click brings to the front),
---       below = { id, gap } (its home: under that element, right edges lined up), or a list of them: under the
---       first one showing (the last when none is) }
function M.register(def)
    M.defs[def.id] = def;
    M.list[#M.list + 1] = def;
end

local function state(id)
    M.S.windows = M.S.windows or {};
    local st = M.S.windows[id];
    if not st then
        local def = M.defs[id];
        st = { open = (def.hud and not def.startClosed) and true or false };
        M.S.windows[id] = st;
    end
    return st;
end

M.state = state;

function M.isOpen(id) return M.defs[id] ~= nil and state(id).open == true; end

local function raise(id)
    for k = #M.stack, 1, -1 do if M.stack[k] == id then table.remove(M.stack, k); end end
    M.stack[#M.stack + 1] = id;
end

M.say = function (msg) local chat = require('chat'); print(chat.header('XIHQ'):append(chat.message(msg))); end

---Whether a window may open now (its def's canOpen: true, or false and why). Not: the why in chat.
function M.mayOpen(id)
    local def = M.defs[id];
    if not def or not def.canOpen then return true; end
    local ok, yes, why = pcall(def.canOpen);
    if not ok or yes then return true; end
    return false, why;
end

function M.open(id)
    if not M.defs[id] then return; end
    local was = state(id).open;
    if not was then
        local may, why = M.mayOpen(id);
        if not may then if why then pcall(M.say, why); end return; end
    end
    local cx = M.closedByX;
    if debug.on and cx and cx.id == id and not was and (M.frames or 0) - cx.at <= 2 then
        local okT, tb = pcall(function () return _G.debug.traceback('', 2); end);   -- (debug here is lib.debug)
        debug.log('close X: %s opened again %d frame(s) after its X, by:%s', id, (M.frames or 0) - cx.at,
            okT and tb and (tb:gsub('\n', '\n    ')) or ' (no traceback)');
    end
    state(id).open = true;
    if not was and M.defs[id].onOpen then pcall(M.defs[id].onOpen); end
    raise(id);
    M.focusNext = id;
    if M.saved then M.saved(); end
end

function M.close(id)
    if not M.defs[id] then return; end
    local was = state(id).open;
    state(id).open = false;
    if was and M.defs[id].onClose then pcall(M.defs[id].onClose); end
    for k = #M.stack, 1, -1 do if M.stack[k] == id then table.remove(M.stack, k); end end
    for _, def in ipairs(M.list) do
        if def.closeWith == id and state(def.id).open then
            state(def.id).open = false;
            for k = #M.stack, 1, -1 do if M.stack[k] == def.id then table.remove(M.stack, k); end end
        end
    end
    if M.saved then M.saved(); end
end

function M.toggle(id)
    if M.isOpen(id) then M.close(id); else M.open(id); end
end

---Esc: closes the window on top (not bars). True if it closed one.
function M.escape()
    if W.menu then W.closeMenu(); return true; end
    if W.drop then W.closeDrop(); return true; end
    if M.editor and M.editor.on then return M.editor.escape(); end
    if W.drag then W.drag = nil; return true; end
    if M.popupOpen then return false; end   -- ImGui closes its own menus on Esc
    -- an overlay a window put over the screen (the Help Guide's enlarged picture) closes before any window
    for _, def in ipairs(M.list) do
        if not def.hud and def.escape and M.isOpen(def.id) then
            local ok, took = pcall(def.escape);
            if ok and took then return true; end
        end
    end
    for k = #M.stack, 1, -1 do
        local id = M.stack[k];
        if M.isOpen(id) and not M.defs[id].hud and not M.defs[id].fixed then
            M.close(id);
            return true;
        end
    end
    for _, def in ipairs(M.list) do
        if def.hud and def.escape and M.isOpen(def.id) and (not def.visible or def.visible()) then
            local ok, took = pcall(def.escape);
            if ok and took then return true; end
        end
    end
    return false;
end

---True while any framed window is open.
function M.anyOpen()
    for _, def in ipairs(M.list) do if not def.hud and M.isOpen(def.id) then return true; end end
    return false;
end

-- ---------------------------------------------------------------- drawing

local WIN_FLAGS = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoScrollbar,
    ImGuiWindowFlags_NoScrollWithMouse, ImGuiWindowFlags_NoCollapse, ImGuiWindowFlags_NoSavedSettings);

local FRAMED_FLAGS = bit.bor(WIN_FLAGS, ImGuiWindowFlags_NoResize);
---Whether a framed window can be resized by its corner.
function M.resizable(def) return not def.hud and def.resizable ~= false; end

-- FFXIV's resize corner: the map's rounded gold wedge, sat on the frame's bottom-right corner. Always
-- shown; brighter while the mouse is on it or it is being dragged.
M.GRIP = { 'AreaMap', 6 };
M.GRIP_PART = 6;
M.GRIP_SIZE = 30;   -- the piece's box at 1080p (the wedge fills about its lower right 16/28)
M.GRIP_PAD = { 6, 6.5 };   -- of 28: the piece's clear margin right of and below the solid wedge
M.GRIP_HIT = 24;    -- at 1080p: the square, from the frame's corner, that grabs it
-- where XIV's window frame (Inventory's WindowA pieces) has its outer bottom-right corner, inside the
-- window's box (the rest is its drop shadow), at 1080p: right, bottom
M.FRAME_EDGE = { normal = { 5.5, 13.5 }, focused = { 2, 10 } };
M.sizing = nil;   -- { id, ox, oy }: the window whose corner is being dragged, and the grab's offset

---The resize corner at a window's bottom right: drawn, and dragged to size the window (st.w, st.h at
---1080p, within limits: minW, minH, maxW, maxH in screen px). The window is held still meanwhile.
local function drawGrip(def, st, x, y, ww, wh, s, limits, focused, edge)
    local e = edge or (theme.ready and M.FRAME_EDGE[focused and 'focused' or 'normal']) or { 0, 0 };
    local cx, cy = x + ww - e[1] * s, y + wh - e[2] * s;   -- the frame's outer corner
    local hit = M.GRIP_HIT * s;
    local mx, my = imgui.GetMousePos();
    local on = mx >= cx - hit and mx <= cx and my >= cy - hit and my <= cy;
    if on and not M.sizing and imgui.IsMouseClicked(0)
            and imgui.IsWindowHovered(ImGuiHoveredFlags_ChildWindows) then
        M.sizing = { id = def.id, ox = x + ww - mx, oy = y + wh - my };
    end
    local z = M.sizing;
    if z and z.id == def.id then
        if imgui.IsMouseDown(0) then
            local nw = math.max(limits.minW, math.min(limits.maxW, mx + z.ox - x));
            local nh = math.max(limits.minH, math.min(limits.maxH, my + z.oy - y));
            st.w, st.h = nw / s, nh / s;
        else
            M.sizing = nil;
            if M.saved then M.saved(); end
        end
    end
    local lit = on or (M.sizing ~= nil and M.sizing.id == def.id);
    local dl = imgui.GetWindowDrawList();
    local g = M.GRIP_SIZE * s;
    -- the box runs past the corner by its clear margin (clipped at the window's box)
    local x1, y1 = cx + g * M.GRIP_PAD[1] / 28, cy + g * M.GRIP_PAD[2] / 28;
    dl:PushClipRect({ x1 - g, y1 - g }, { x + ww, y + wh }, false);
    local drawn = theme.piece(dl, M.GRIP, x1 - g, y1 - g, x1, y1,
        theme.u32(lit and { 1, 1, 1 } or { 0.85, 0.85, 0.85 }, 1), M.GRIP_PART);
    dl:PopClipRect();
    if not drawn then
        local col = theme.u32(lit and theme.C.accent or theme.C.dim, lit and 1 or 0.8);
        local i0 = 3 * s;
        for i = 1, 3 do
            local d = (hit - i0) * i / 3;
            dl:AddLine({ cx - i0 - d, cy - i0 }, { cx - i0, cy - i0 - d }, col, 1.5 * s);
        end
    end
end
M.drawGrip = drawGrip;

local GRIP_COLS = { ImGuiCol_ResizeGrip, ImGuiCol_ResizeGripHovered, ImGuiCol_ResizeGripActive };

M.MARGIN = 8;   -- screen px kept clear around a window that fills the screen

---The most a window may take of the screen.
function M.fit(sw, sh) return sw - 2 * M.MARGIN, sh - 2 * M.MARGIN; end

---Where a window goes the first time: its def's place, or centred when it takes most of the screen.
function M.place(def, w, h, sw, sh)
    local px, py = (def.x or 0.3) * sw, (def.y or 0.2) * sh;
    if w > sw * 0.6 then px = (sw - w) / 2; end
    if h > sh * 0.75 then py = (sh - h) / 2; end
    return px, py;
end

---A window's place moved just enough to be all on the screen.
function M.keepOn(px, py, w, h, sw, sh)
    local m = M.MARGIN;
    px = math.max(m, math.min(px, sw - w - m));
    py = math.max(m, math.min(py, sh - h - m));
    return px, py;
end

-- ---------------------------------------------------------------- /xihq debug: the close button
-- Each window's X as drawn ({ x0, y0, x1, y1, frame }), the last close by an X ({ id, at }), and the last
-- Windows left press on an X (from xihq.lua's mouse handler), so the log says whether a click on the X
-- reached Windows, reached ImGui, was taken by something over it, closed the window, or was undone.
M.xAt = {};
M.closedByX = nil;
M.xPress = nil;

local function inRect(r, mx, my) return mx >= r[1] and mx < r[3] and my >= r[2] and my < r[4]; end

---What else is under a point: other open windows, HUD elements, a menu or a dropdown.
function M.under(mx, my, self)
    local out = {};
    local f = M.frames or 0;
    for id, r in pairs(M.framedAt) do
        if id ~= self and r[5] >= f - 1 and state(id).open and inRect(r, mx, my) then
            local at = 0;
            for k, sid in ipairs(M.stack) do if sid == id then at = k; end end
            out[#out + 1] = ('%s (stack %d)'):format(id, at);
        end
    end
    for id, h in pairs(M.hudInfo) do
        if h.show and h.x and h.w and inRect({ h.x, h.y, h.x + h.w, h.y + h.h }, mx, my) then out[#out + 1] = 'hud ' .. id; end
    end
    if W.menu then out[#out + 1] = 'a menu'; end
    if W.drop then out[#out + 1] = 'a dropdown'; end
    return #out > 0 and table.concat(out, ', ') or 'nothing';
end

---Called on a window's X each frame while debugging: a left click on it is logged with what took it.
function M.probeClose(def, cx, cy, cs, hovered, clicked)
    local r = { cx, cy, cx + cs, cy + cs, M.frames or 0 };
    M.xAt[def.id] = r;
    if clicked then M.closedByX = { id = def.id, at = M.frames or 0 }; end
    if not (imgui.IsMouseClicked(0) or clicked) then return; end
    local mx, my = imgui.GetMousePos();
    if not mx then return; end
    if not clicked and not inRect(r, mx, my) then return; end
    local H = function (name) return _G[name] or 0; end
    local winHov = imgui.IsWindowHovered(bit.bor(H('ImGuiHoveredFlags_RootAndChildWindows'),
        H('ImGuiHoveredFlags_AllowWhenBlockedByActiveItem')));
    local anyHov = imgui.IsWindowHovered(H('ImGuiHoveredFlags_AnyWindow'));
    local io = imgui.GetIO();
    local press = M.xPress;
    local pressed = press and ('Windows press at %d,%d %d frame(s) ago'):format(press.x, press.y, (M.frames or 0) - press.at)
        or 'no Windows press seen on it';
    debug.log('close X: %s click at %d,%d, X at %d,%d-%d,%d: X hovered %s, clicked %s; %s hovered %s, any window %s, '
        .. 'item active %s, ImGui wants mouse %s, popup %s, focused %s; %s; also under it: %s; close %s',
        def.id, mx, my, cx, cy, cx + cs, cy + cs, tostring(hovered), tostring(clicked), def.id, tostring(winHov),
        tostring(anyHov), tostring(imgui.IsAnyItemActive()), tostring(io and io.WantCaptureMouse),
        tostring(M.popupOpen), tostring(M.stack[#M.stack] == def.id), pressed, M.under(mx, my, def.id),
        clicked and ('ran: open now ' .. tostring(state(def.id).open)) or 'did not run');
end

-- Per framed window, while debugging: whether ImGui had it hovered last frame and whether its Begin drew.
M.hovWin = {};

---The open framed windows as ImGui last drew them: id [x0,y0-x1,y1] hovered/began, and each X.
function M.windowsSummary()
    local out = {};
    local f = M.frames or 0;
    for id, r in pairs(M.framedAt) do
        if state(id).open then
            local h = M.hovWin[id] or {};
            local x = M.xAt[id];
            out[#out + 1] = ('%s [%d,%d-%d,%d]%s hovered %s began %s%s'):format(id, r[1], r[2], r[3], r[4],
                r[5] >= f - 1 and '' or (' (drawn %d frames ago)'):format(f - r[5]), tostring(h.hov), tostring(h.began),
                x and (' X [%d,%d-%d,%d]'):format(x[1], x[2], x[3], x[4]) or '');
        end
    end
    for id, st in pairs(M.S and M.S.windows or {}) do
        local def = M.defs[id];
        if def and not def.hud and st.open and not M.framedAt[id] then out[#out + 1] = id .. ' open but never drawn'; end
    end
    return #out > 0 and table.concat(out, '; ') or 'no framed window open';
end

---The HUD elements drawn last frame whose box holds x, y (their windows take a click there), for /xihq debug.
function M.hudAt(x, y)
    local out = {};
    for id, i in pairs(M.hudInfo) do
        if i.show and i.x and i.w and x >= i.x and x < i.x + i.w and y >= i.y and y < i.y + i.h then
            out[#out + 1] = ('%s [%d,%d-%d,%d]%s'):format(id, i.x, i.y, i.x + i.w, i.y + i.h,
                i.passes and ' (lets it through)' or '');
        end
    end
    table.sort(out);
    return #out > 0 and table.concat(out, ', ') or 'none';
end

---ImGui's side of a left click, once a frame while debugging: where ImGui has the mouse and what it hovers.
local function probeClick()
    if not imgui.IsMouseClicked(0) then return; end
    local io = imgui.GetIO();
    local mx, my = imgui.GetMousePos();
    local anyHov = imgui.IsWindowHovered(_G.ImGuiHoveredFlags_AnyWindow or 0);
    debug.log('click: ImGui has it at %s,%s (screen %sx%s), wants mouse %s, a window hovered %s, under it: %s; windows: %s',
        tostring(mx and math.floor(mx)), tostring(my and math.floor(my)),
        tostring(io and io.DisplaySize and io.DisplaySize.x), tostring(io and io.DisplaySize and io.DisplaySize.y),
        tostring(io and io.WantCaptureMouse), tostring(anyHov), mx and M.under(mx, my, nil) or '?', M.windowsSummary());
end

---xihq.lua's mouse handler, while debugging: every Windows left press (ImGui gets it first), with where
---ImGui has the mouse and the open windows' rects, so a click no window takes shows why.
function M.probeMouse(e)
    if not debug.on or not e or e.message ~= 0x201 then return; end
    local x, y = tonumber(e.x), tonumber(e.y);
    if not x then return; end
    for id, r in pairs(M.xAt) do
        if r[5] >= (M.frames or 0) - 1 and state(id).open and inRect(r, x, y) then
            M.xPress = { x = x, y = y, at = M.frames or 0 };
            debug.log('close X: Windows left press at %d,%d on %s\'s X (blocked already %s)', x, y, id, tostring(e.blocked));
        end
    end
    local io = imgui.GetIO();
    local mx, my = imgui.GetMousePos();
    debug.log('click: Windows left press at %d,%d (blocked already %s); ImGui mouse %s,%s, wants mouse %s; windows: %s; '
        .. 'HUD there: %s',
        x, y, tostring(e.blocked), tostring(mx and math.floor(mx)), tostring(my and math.floor(my)),
        tostring(io and io.WantCaptureMouse), M.windowsSummary(), M.hudAt(x, y));
end

---Once a frame while debugging: whether a window closed by its X is still closed the next frame.
local function checkClosed()
    local c = M.closedByX;
    if not c then return; end
    local after = (M.frames or 0) - c.at;
    if after == 1 or after == 2 then
        local st = state(c.id);
        debug.log('close X: %s %d frame(s) after its X: %s', c.id, after, st.open and 'OPEN again' or 'closed');
    elseif after > 2 then
        M.closedByX = nil;
    end
end

-- (each framed window, each frame: its tables kept for it, the places handed to ImGui in shared ones, which ImGui
-- reads as each call is made)
local framedOf = setmetatable({}, { __mode = 'k' });
local function framedFor(def)
    local f = framedOf[def];
    if not f then
        f = { limits = {}, open = { true }, body = { win = {} } };
        framedOf[def] = f;
    end
    return f;
end
local P1, P2 = { 0, 0 }, { 0, 0 };
local CLEAR = { 0, 0, 0, 0 };
local DEFAULT_INSET;

-- what is drawn inside a framed window once begun: its frame, title, close button, body and corner
local function framedInside(def, st, s, dx0, dh, sizing, resizable, limits)
    local x, y = imgui.GetWindowPos();
    local ww, wh = imgui.GetWindowSize();
    local at = M.framedAt[def.id];
    if not at then at = {}; M.framedAt[def.id] = at; end
    at[1], at[2], at[3], at[4], at[5] = x, y, x + ww, y + wh, M.frames or 0;
    local focused = imgui.IsWindowFocused(ImGuiFocusedFlags_RootAndChildWindows);
    if focused and M.stack[#M.stack] ~= def.id then raise(def.id); end
    local dl = imgui.GetWindowDrawList();
    -- a window of its own look (def.chrome: the map's): its frame, title strip, body and corner
    local ch = def.chrome;
    local own = ch and ch.frame and ch.frame(dl, x, y, x + ww, y + wh, focused, s);
    if not own then theme.window(dl, x, y, x + ww, y + wh, focused); end
    local titleH = own and ch.title or TITLE;
    local W = require('modules.ui.widgets');
    if not own or not ch.noTitle then
        local title = def.title;
        if def.titleText then
            local okT, t = pcall(def.titleText);
            if okT and t and t ~= '' then title = t; end
        end
        W.text(dl, x + PAD * s, y + 4 * s, title, theme.C.title, 20, 'title');
        theme.titleRule(dl, x + PAD * s * 0.6, x + ww - PAD * s * 0.6, y + (TITLE - 3) * s);
    end

    -- close button (none on a box that goes by itself: def.fixed)
    local cs = 24 * s;
    local cx, cy = x + ww - cs - 10 * s, y + 8 * s;
    if own and ch.close then cx, cy = x + ww - cs - ch.close[1] * s, y + ch.close[2] * s; end
    if not def.fixed then
        P1[1], P1[2] = cx, cy;
        imgui.SetCursorScreenPos(P1);
        P2[1], P2[2] = cs, cs;
        imgui.InvisibleButton('##close', P2);
        local ca = M.closeAt[def.id];   -- (the pad's B badge: modules/pad/overlay)
        if not ca then ca = {}; M.closeAt[def.id] = ca; end
        ca[1], ca[2], ca[3] = cx, cy, cs;
        local closeHover = imgui.IsItemHovered();
        local closeClick = imgui.IsItemClicked(0);
        if closeClick then M.close(def.id); end
        if debug.on then M.probeClose(def, cx, cy, cs, closeHover, closeClick); end
        if own and ch.closeLook then ch.closeLook(dl, cx, cy, cx + cs, cy + cs, closeHover);
        else theme.closeButton(dl, cx, cy, cx + cs, cy + cs, closeHover); end
    end
    -- the title bar's right: a name in gold (Character: yours)
    local sub = def.subtitle and def.subtitle();
    if sub and sub ~= '' then
        W.textRight(dl, cx - 12 * s, y + 8 * s, sub, theme.C.gold, 20, 'label');
    elseif def.titleRight then
        def.titleRight(dl, cx - 12 * s, y + 8 * s);
    end

    -- buttons of the window's own in the title bar (left of the close button)
    local reserve = 0;
    if def.titleButtons then
        local okB, errB = pcall(def.titleButtons, cx - 10 * s, y + 5 * s, s);
        if not okB then debug.log('wm: %s title buttons: %s', def.id, tostring(errB)); end
        reserve = (def.titleReserve or 0) * s;
    end

    -- buttons of its own at the title bar's left (def.chrome.left: returns their width)
    local lead = 0;
    if own and ch.left then
        local okL, wL = pcall(ch.left, x, y, s);
        if okL then lead = tonumber(wL) or 0; else debug.log('wm: %s left buttons: %s', def.id, tostring(wL)); end
    end

    -- dragging by the title bar
    P1[1], P1[2] = x + lead, y;
    imgui.SetCursorScreenPos(P1);
    P2[1], P2[2] = math.max(1, ww - lead - cs - 16 * s - reserve), titleH * s;
    imgui.InvisibleButton('##drag', P2);
    if imgui.IsItemActive() and imgui.IsMouseDragging(0, 1) then
        local dx, dy = dragDelta();
        imgui.ResetMouseDragDelta(0);
        local to = dx0 and def.dockTo and M.defs[def.dockTo] and state(def.dockTo) or nil;
        if to and to.x then
            to.x, to.y = to.x + dx, to.y + dy;   -- docked: move the window it is docked to
            moving[def.dockTo] = true;
            M.unsaved = true;
        elseif not dx0 then
            st.x, st.y = x + dx, y + dy;
            moving[def.id] = true;
        end
    elseif imgui.IsItemDeactivated() and M.saved then
        M.saved();
    end
    -- moved another way (ImGui drags a window by any empty spot): keep where it is now, saved on release
    if not moving[def.id] and not sizing and not dx0 and (st.x ~= x or st.y ~= y) then
        st.x, st.y = x, y;
        M.unsaved = true;
    end
    if M.unsaved and not imgui.IsMouseDown(0) and M.saved then M.unsaved = false; M.saved(); end

    -- the body
    DEFAULT_INSET = DEFAULT_INSET or { PAD, TITLE, PAD, PAD };
    local ins = own and ch.inset or DEFAULT_INSET;
    local bx, by = x + ins[1] * s, y + ins[2] * s;
    local bw, bh = ww - (ins[1] + ins[3]) * s, wh - (ins[2] + ins[4]) * s;
    P1[1], P1[2] = bx, by;
    imgui.SetCursorScreenPos(P1);
    P2[1], P2[2] = bw, bh;
    if imgui.BeginChild('##body', P2, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        -- (the same table for this window each frame, its places set anew)
        local body = framedFor(def).body;
        body.x, body.y, body.w, body.h, body.s, body.own = bx, by, bw, bh, s, own;
        local bw2 = body.win;
        bw2.x, bw2.y, bw2.w, bw2.h = x, y, ww, wh;
        local ok, err = guard.pcall(def.draw, body);
        if not ok then imgui.TextColored(theme.C.bad, tostring(err)); end
    end
    imgui.EndChild();
    if own and ch.after then
        local okA, errA = pcall(ch.after, dl, x, y, ww, wh, s);
        if not okA then debug.log('wm: %s after: %s', def.id, tostring(errA)); end
    end
    if resizable and not dh then drawGrip(def, st, x, y, ww, wh, s, limits, focused, own and ch.edge or nil); end
end

local function drawFramed(def, st, sw, sh)
    local s = theme.s;
    local resizable = M.resizable(def);
    local w, h = (st.w or def.w) * s, (st.h or def.h) * s;
    local dx0, dy0, dh = nil, nil, nil;
    if def.dock then dx0, dy0, dh = def.dock(sw, sh); end
    if dh then h = dh; end
    local sizing = M.sizing and M.sizing.id == def.id;
    -- never bigger than the screen, never smaller than its own smallest, and kept on the screen
    local fitW, fitH = M.fit(sw, sh);
    local minW = math.min((def.minW or def.w) * s, fitW);
    local minH = math.min((def.minH or def.h) * s, fitH);
    w = math.max(resizable and minW or 0, math.min(w, fitW));
    if not dh then h = math.max(resizable and minH or 0, math.min(h, fitH)); end
    if dx0 then
        P1[1], P1[2] = dx0, dy0;
        imgui.SetNextWindowPos(P1, ImGuiCond_Always);
    else
        local px, py, first = st.x, st.y, st.x == nil;
        if first then px, py = M.place(def, w, h, sw, sh); end
        -- kept on the screen when first placed, while dragged by its title, and once the mouse is let go
        -- (not while ImGui moves it by an empty spot: that fought it)
        local cx, cy = px, py;
        if first or moving[def.id] or not imgui.IsMouseDown(0) then cx, cy = M.keepOn(px, py, w, h, sw, sh); end
        if cx ~= px or cy ~= py or first then st.x, st.y = cx, cy; moving[def.id] = true; end
        if sizing then moving[def.id] = true; end   -- held still while its corner is dragged
        P1[1], P1[2] = st.x, st.y;
        imgui.SetNextWindowPos(P1, moving[def.id] and ImGuiCond_Always or ImGuiCond_Appearing);
    end
    -- the corner can't be dragged past the screen's right or bottom edge
    local maxW, maxH = fitW, fitH;
    if not dx0 and st.x then
        maxW = math.max(minW, math.min(fitW, sw - M.MARGIN - st.x));
        maxH = math.max(minH, math.min(fitH, sh - M.MARGIN - st.y));
    end
    -- XIHQ sizes windows itself (by XIV's corner, drawGrip): ImGui's own resizing is off
    P1[1], P1[2] = w, h;
    imgui.SetNextWindowSize(P1, ImGuiCond_Always);
    if M.focusNext == def.id then imgui.SetNextWindowFocus(); M.focusNext = nil; end
    moving[def.id] = nil;
    local fr = framedFor(def);
    local limits = fr.limits;
    limits.minW, limits.minH, limits.maxW, limits.maxH = minW, minH, maxW, maxH;

    local flags = FRAMED_FLAGS;
    local open = fr.open;
    open[1] = true;
    -- ImGui's own corner grip unseen: XIHQ draws XIV's
    for i = 1, #GRIP_COLS do imgui.PushStyleColor(GRIP_COLS[i], CLEAR); end
    if fr.title ~= def.title then fr.title, fr.name = def.title, def.title .. '###xihq_win_' .. def.id; end
    local began = imgui.Begin(fr.name, open, flags);
    imgui.PopStyleColor(#GRIP_COLS);
    if debug.on then
        M.hovWin[def.id] = { began = began and true or false, hov = imgui.IsWindowHovered(bit.bor(
            _G.ImGuiHoveredFlags_RootAndChildWindows or 0, _G.ImGuiHoveredFlags_AllowWhenBlockedByActiveItem or 0)) };
    end
    local okWin, errWin = true, nil;
    if began then okWin, errWin = pcall(framedInside, def, st, s, dx0, dh, sizing, resizable, limits); end
    imgui.End();
    if not okWin then error(errWin, 0); end
    if not open[1] then M.close(def.id); end
end

local HUD_FLAGS = bit.bor(WIN_FLAGS, ImGuiWindowFlags_NoResize, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_NoBringToFrontOnFocus);

-- ---------------------------------------------------------------- sizes
-- Three layers, as FFXIV's: a base step for the screen (Auto: grows with its height, 100% at 1080p; or a
-- step, read as XIV's UI scale: 100% is XIHQ's 1080p size, 200% twice that), a default size for everything,
-- and each HUD element's own size (set in HUD Layout; none: the default).

M.STEPS = { 100, 150, 200, 300 };

---The base factor: the screen's (height / 1080) on Auto, else the chosen step.
function M.base(screen)
    local step = M.S and tonumber(M.S.base_step) or 0;
    if step and step > 0 then return step / 100; end
    return screen;
end

---An element's own size as stored (nil: none). Never st.size: Ashita's settings tables (T{}) have a size
---method, which st.size returns when no size is stored, and multiplying by it fails (the HUD went missing).
function M.ownSize(t)
    local v = type(t) == 'table' and rawget(t, 'size') or nil;
    return type(v) == 'number' and v or nil;
end

---The chat window's size factor (modules/chat asks; it draws its own window): the base size, or with the
---base size on Auto the screen when the chat grows with it (auto ~= false) and 1 when not, times its own size
---from HUD Layout or the default size.
function M.chatSize(scale, auto)
    local step = M.S and tonumber(M.S.base_step) or 0;
    local base = (step and step > 0) and M.base(scale) or (auto ~= false and (scale or 1) or 1);
    return base * M.sizeOf('chat');
end

---A HUD element's size factor (its own, or the default size).
function M.sizeOf(id)
    local st = M.S and M.S.windows and M.S.windows[id];
    return M.ownSize(st) or (M.S and M.S.scale) or 1;
end

---A HUD element's box at a size factor: w, h in screen pixels.
function M.hudBox(def, s)
    return (def.width and def.width() or def.w) * s, (def.height and def.height() or def.h) * s;
end

-- ---------------------------------------------------------------- default places
-- An element not placed (never moved, or put back with Default in HUD Layout) has no x, y stored: it is drawn
-- at its home, worked out each frame from the screen and its size, so it fits any screen and size. A home is
-- a point on the screen (def.x, def.y, shares of it) and which part of the element sits on it, by the same
-- thirds as reanchor: in the left third its left edge, the right third its right edge, the middle its centre
-- (anchorX / anchorY say otherwise). Elements of a stack (def.stack: the EXP bar, HP / MP / TP, the hotbars,
-- the cast bar) are centred across and piled up from the bottom edge in order, the shown ones first, so
-- nothing overlaps at any size and a hotbar shown later takes its place in the pile.
--
-- The pile's gaps are XIV's default layout's (measured at 4K, UI 150%, HUD 80%: 1.2, so a share f of the
-- screen is f * 1800 px at 1080p and 100%): the EXP bar's bottom 2.5% up, HP / MP / TP 0.6% over it, the
-- first hotbar 4.1% over that, 3.5% between hotbars. They grow with the base and default sizes.

M.HOME_MARGIN, M.STACK_GAP = 45, 6;   -- at 1080p and 100%: the pile's gap to the bottom; others' gap
M.PILE_GAP = { parameters = 11, firstBar = 74, bar = 63 };

local function isBar(d) return d.id:match('^hotbar%d+$') ~= nil; end

---The gap under d in the pile, d over prev (1080p px at 100%).
local function pileGap(d, prev)
    if d.id == 'parameters' then return M.PILE_GAP.parameters; end
    if isBar(d) then return isBar(prev) and M.PILE_GAP.bar or M.PILE_GAP.firstBar; end
    return M.STACK_GAP + (d.stackGap or 0);
end

---Which part of a box sits on a point that is a share f of the screen: 0 (left / top edge), 0.5, 1.
function M.thirdAnchor(f)
    if f < 1 / 3 then return 0; end
    if f > 2 / 3 then return 1; end
    return 0.5;
end

-- A stack's members in pile order, sorted once a frame for each stack (every member asks, each frame: a list,
-- two closures and a sort each time was most of the HUD's garbage).
local piles, pilePlace = {}, nil;
local function pileShown(d) local p = pilePlace(d.id); return not p or p.open ~= false; end
local function pileOrder(a, b)
    local sa, sb = pileShown(a), pileShown(b);
    if sa ~= sb then return sa; end
    return (a.stackOrder or 0) < (b.stackOrder or 0);
end
local function pileOf(stack, placeOf)
    local c = piles[stack];
    if c and M.inDraw and c.frame == M.frames and c.place == placeOf and c.n == #M.list then return c.members; end
    c = c or { members = {} };
    local members = c.members;
    for i = #members, 1, -1 do members[i] = nil; end
    for _, d in ipairs(M.list) do
        if d.stack == stack then members[#members + 1] = d; end
    end
    pilePlace = placeOf;
    table.sort(members, pileOrder);
    pilePlace = nil;
    c.frame, c.place, c.n = M.frames, placeOf, #M.list;
    piles[stack] = c;
    return members;
end

local function stackHome(def, s, sw, sh, placeOf)
    local base = M.baseS or 1;
    local members = pileOf(def.stack, placeOf);
    local k = base * (M.S and M.S.scale or 1);   -- the gaps' factor
    local y = sh - M.HOME_MARGIN * k;
    for i, d in ipairs(members) do
        local ds = s;
        if d ~= def then ds = base * (M.ownSize(placeOf(d.id)) or (M.S and M.S.scale) or 1); end
        local w, h = M.hudBox(d, ds);
        if i > 1 then y = y - pileGap(d, members[i - 1]) * k; end
        y = y - h;
        if d == def then
            return math.floor((def.x or 0.5) * sw - (def.anchorX or 0.5) * w + 0.5), math.floor(y + 0.5);
        end
    end
end

-- def.inPlaceOf = { id, align = 'centre' | 'left' | 'right', above }: where that element is (placed or at its
-- home): centred on it with the bottoms level (the cross hotbar in hotbar 1's place, the two shown by input), or
-- above it by `above` (unscaled), at its left or right end; or at(ox, oy, ow, oh, w, h, its scale) says where.
local function inPlaceHome(def, s, sw, sh, placeOf)
    local o = M.defs[def.inPlaceOf.id];
    if not o then return nil; end
    local p = placeOf(o.id);
    local os_ = (M.baseS or 1) * (M.ownSize(p) or (M.S and M.S.scale) or 1);
    local ox, oy;
    if p and p.x then ox, oy = p.x, p.y; else ox, oy = M.hudHome(o, os_, sw, sh, placeOf); end
    local ow, oh = M.hudBox(o, os_);
    local w, h = M.hudBox(def, s);
    local how = def.inPlaceOf;
    if how.at then   -- its own place by that element's top-left, size and scale (the WXHB beyond the bar's ends)
        local x, y = how.at(ox, oy, ow, oh, w, h, os_);
        return math.floor(x + 0.5), math.floor(y + 0.5);
    end
    if how.above then
        local x = (how.align == 'right') and (ox + ow - w) or ox;
        return math.floor(x + 0.5), math.floor(oy - h - how.above * s + 0.5);
    end
    return math.floor(ox + (ow - w) / 2 + 0.5), math.floor(oy + oh - h + 0.5);
end

-- def.beside = { id, gap }: at the left of that element, wherever it is (placed or at its home), tops level.
local function besideHome(def, s, sw, sh, placeOf)
    local other;
    for _, d in ipairs(M.list) do if d.id == def.beside.id then other = d; break; end end
    if not other then return nil; end
    local p = placeOf(other.id);
    local os_ = (M.baseS or 1) * (M.ownSize(p) or (M.S and M.S.scale) or 1);
    local ox, oy;
    if p and p.x then ox, oy = p.x, p.y; else ox, oy = M.hudHome(other, os_, sw, sh, placeOf); end
    local w = M.hudBox(def, s);
    return math.floor(ox - (def.beside.gap or 0) * s - w + 0.5), math.floor(oy + 0.5);
end

-- Under another element (def.below): right edges lined up, gap (1080p px) between. A list: the first one
-- showing (open, and visible when it can hide itself); the last when none is.
local function belowHome(def, s, sw, sh, placeOf)
    local list = def.below.id and { def.below } or def.below;
    local b, other, p;
    for i, it in ipairs(list) do
        local o = M.defs[it.id];
        if o then
            b, other, p = it, o, placeOf(it.id);
            if (not p or p.open ~= false) and (not o.visible or o.visible()) then break; end
        end
    end
    if not other then return nil; end
    local os_ = (M.baseS or 1) * (M.ownSize(p) or (M.S and M.S.scale) or 1);
    local ox, oy;
    if p and p.x then ox, oy = p.x, p.y; else ox, oy = M.hudHome(other, os_, sw, sh, placeOf); end
    local ow, oh = M.hudBox(other, os_);
    local w = M.hudBox(def, s);
    return math.floor(ox + ow - w + 0.5), math.floor(oy + oh + (b.gap or 0) * s + 0.5);
end

---Where a HUD element goes when it isn't placed: x, y (its top-left). s: its size factor; placeOf(id): where
---the elements are kept (the windows' states, or the layout HUD Layout is editing), for a stack's sizes.
function M.hudHome(def, s, sw, sh, placeOf)
    local w, h = M.hudBox(def, s);
    local x, y;
    if def.inPlaceOf then x, y = inPlaceHome(def, s, sw, sh, placeOf or state); end
    if not x and def.beside then x, y = besideHome(def, s, sw, sh, placeOf or state); end
    if not x and def.below then x, y = belowHome(def, s, sw, sh, placeOf or state); end
    if not x and def.stack then x, y = stackHome(def, s, sw, sh, placeOf or state); end
    if not x then
        local fx, fy = def.x or 0.5, def.y or 0.5;
        local ax, ay = def.anchorX or M.thirdAnchor(fx), def.anchorY or M.thirdAnchor(fy);
        x, y = math.floor(fx * sw - ax * w + 0.5), math.floor(fy * sh - ay * h + 0.5);
    end
    -- kept on the screen (a pile taller than it: the last ones at the top)
    return math.max(0, math.min(x, math.floor(sw - w))), math.max(0, math.min(y, math.floor(sh - h)));
end

---A bar or list that stays up: no frame. It is moved and sized in HUD Layout (hudlayout.lua); while that is
---open the element is drawn where the layout being edited puts it, and takes no clicks.
-- What each HUD element did last frame, for /xihq hudcheck.
M.hudInfo = {};

-- Where each framed window was drawn ({ x0, y0, x1, y1, frame }). Windows are meant to sit over the HUD, but
-- ImGui keeps a HUD element made after a window was last focused above it (they never come to the front), so
-- one over a window's corner took the clicks meant for its close button.
M.framedAt = {};
M.closeAt = {};   -- id: { x, y, size } of its close button as drawn

---True when the mouse is on a framed window open now (as drawn last frame): the HUD takes no clicks there.
function M.overFramed()
    if M.overAt == M.frames then return M.over; end
    M.overAt, M.over = M.frames, false;
    local mx, my = imgui.GetMousePos();
    if not mx then return false; end
    for id, r in pairs(M.framedAt) do
        if r[5] >= (M.frames or 0) - 1 and state(id).open and mx >= r[1] and mx < r[3] and my >= r[2] and my < r[4] then
            M.over = true;
            break;
        end
    end
    return M.over;
end

-- What drawHud hands ImGui and an element's draw, kept (each made anew a frame, for each element, before).
local HUD_POS, HUD_SIZE, HUD_OPEN = { 0, 0 }, { 0, 0 }, { true };
local hudNames, boxes = {}, setmetatable({}, { __mode = 'k' });
local function hudName(id)
    local n = hudNames[id];
    if not n then n = '###xihq_hud_' .. tostring(id); hudNames[id] = n; end
    return n;
end
---The box handed to def.draw: one table per element, filled in each frame.
local function boxFor(def, x, y, w, h, s, dl)
    local r = boxes[def];
    if not r then r = {}; boxes[def] = r; end
    r.x, r.y, r.w, r.h, r.s, r.dl = x, y, w, h, s, dl;
    return r;
end
local function hudInside(began, ed, def, info, x, y, w, h, s)
    if began then
        local dl = imgui.GetWindowDrawList();
        if not ed or not def.visible or def.visible() then
            M.drawingHud, M.drawingHudId = true, def.id;   -- (the pad's HUD focus takes its elements: modules/pad/hudfocus)
            local ok, err = guard.pcall(def.draw, boxFor(def, x, y, w, h, s, dl));
            M.drawingHud, M.drawingHudId = false, nil;
            if not ok then imgui.TextColored(theme.C.bad, tostring(err)); info.drawErr = tostring(err); end
            info.drew = ok;
        end
    end
end

local function drawHud(def, st, sw, sh)
    local ed = M.editor and M.editor.on and M.editor;
    local base = M.baseS;
    local place = ed and ed.draft[def.id] or st;
    -- def.follows: always at its home by another element (inPlaceOf), at that one's size; a place stored for it
    -- (another client's, a bigger screen's) is never used
    local sizeOf = place;
    if def.follows then sizeOf = ed and ed.draft[def.inPlaceOf.id] or state(def.inPlaceOf.id); end
    local s = base * (M.ownSize(sizeOf) or (M.S.scale or 1));
    local w, h = M.hudBox(def, s);
    local x, y = place.x, place.y;
    if def.follows then x, y = nil, nil; end
    if not x then   -- not placed: at its home, which follows the screen and sizes (nothing stored)
        x, y = M.hudHome(def, s, sw, sh, ed and function (id) return ed.draft[id]; end or state);
    elseif not ed and M.sizeHeld() then   -- a size being dragged: where it will settle, nothing stored yet
        x, y = M.liveXY(def, st, sw, sh);
    end
    -- drawn on the screen whatever was stored (another client's, a smaller screen before reanchor had a size
    -- to go from); the place itself is left as it is
    x = math.max(0, math.min(x, math.floor(sw - w)));
    y = math.max(0, math.min(y, math.floor(sh - h)));
    HUD_POS[1], HUD_POS[2], HUD_SIZE[1], HUD_SIZE[2] = x, y, w, h;
    imgui.SetNextWindowPos(HUD_POS, ImGuiCond_Always);
    imgui.SetNextWindowSize(HUD_SIZE, ImGuiCond_Always);
    local info = M.hudInfo[def.id] or {};
    local flags = ed and bit.bor(HUD_FLAGS, ImGuiWindowFlags_NoInputs) or HUD_FLAGS;
    if def.raise and not ed then flags = bit.band(flags, bit.bnot(ImGuiWindowFlags_NoBringToFrontOnFocus)); end
    if not ed and M.overFramed() then flags = bit.bor(flags, ImGuiWindowFlags_NoInputs); end   -- the window's click
    -- over a part of it that draws nothing (a hotbar's hidden empty slots): the click is the game's
    local okP, passes = true, false;
    if not ed and def.passes then okP, passes = pcall(def.passes); end
    if okP and passes then flags = bit.bor(flags, ImGuiWindowFlags_NoInputs); end
    info.passes = okP and passes or nil;
    info.x, info.y, info.w, info.h, info.s = x, y, w, h, s;
    HUD_OPEN[1] = true;
    local began = imgui.Begin(hudName(def.imguiId and def.imguiId() or def.id), HUD_OPEN, flags);
    info.began = began;
    local saveS = theme.s;
    theme.s = s;
    local okWin, errWin = pcall(hudInside, began, ed, def, info, x, y, w, h, s);
    theme.s = saveS;
    imgui.End();
    if not okWin then error(errWin, 0); end
end

-- ---------------------------------------------------------------- keeping places when sizes change
-- A window's place is its top-left corner in screen pixels. When the base size, the default size or the
-- screen changes, each window keeps where it is anchored, as FFXIV's: in the left third of the screen its
-- left edge stays, in the right third its right edge, in the middle its centre (the same up and down), so
-- a centred hotbar stays centred at 150% or 300%.

---One axis: the new top-left for a box w0 long at p0 on a screen n0 long, now w1 long on a screen n1.
function M.anchorAxis(p0, w0, n0, w1, n1)
    local c = p0 + w0 / 2;
    if c < n0 / 3 then return p0; end   -- left / top: its edge stays
    if c > n0 * 2 / 3 then return n1 - (n0 - (p0 + w0)) - w1; end   -- right / bottom: its gap to the edge stays
    return c * n1 / n0 - w1 / 2;   -- middle: its centre, at the same share of the screen
end

local function num(t, k) local v = t and rawget(t, k); return type(v) == 'number' and v or nil; end

---Where a placed window goes, kept by its anchor, from what it was placed at (b0, s0 on a w0 x h0 screen)
---to base and scale on sw x sh. nil when it isn't placed.
local function anchored(def, st, b0, s0, w0, h0, base, scale, sw, sh)
    local x, y = num(st, 'x'), num(st, 'y');
    if not (x and y) or def.dock or def.follows then return nil; end
    local bw0, bh0, bw1, bh1;
    if def.hud then
        local own = M.ownSize(st);
        bw0, bh0 = M.hudBox(def, b0 * (own or s0));
        bw1, bh1 = M.hudBox(def, base * (own or scale));
    else
        local ww, wh = num(st, 'w') or def.w or 0, num(st, 'h') or def.h or 0;
        bw0, bh0, bw1, bh1 = ww * b0 * s0, wh * b0 * s0, ww * base * scale, wh * base * scale;
    end
    local nx = M.anchorAxis(x, bw0, w0, bw1, sw);
    local ny = M.anchorAxis(y, bh0, h0, bh1, sh);
    -- kept on the screen
    nx = math.max(0, math.min(nx, sw - bw1));
    ny = math.max(0, math.min(ny, sh - bh1));
    return math.floor(nx + 0.5), math.floor(ny + 0.5);
end

---Moves every placed window for a change of base size, default size or screen (from what they were
---placed at, kept in the settings). Nothing while HUD Layout is open, or while a size is being dragged.
function M.reanchor(sw, sh)
    local S = M.S;
    local base, scale = M.baseS, num(S, 'scale') or 1;
    local b0, s0, w0, h0 = num(S, 'placed_base'), num(S, 'placed_scale'), num(S, 'placed_sw'), num(S, 'placed_sh');
    if b0 == base and s0 == scale and w0 == sw and h0 == sh then return false; end
    S.placed_base, S.placed_scale, S.placed_sw, S.placed_sh = base, scale, sw, sh;
    if not (b0 and s0 and w0 and h0) or w0 <= 0 or h0 <= 0 then return false; end
    for _, def in ipairs(M.list) do
        local st = S.windows and S.windows[def.id];
        local nx, ny = anchored(def, st, b0, s0, w0, h0, base, scale, sw, sh);
        if nx then
            st.x, st.y = nx, ny;
            if not def.hud then moving[def.id] = true; end   -- ImGui is told the new place
        end
    end
    if M.saved then pcall(M.saved); end
    return true;
end

-- ---------------------------------------------------------------- a size being dragged
-- A size slider calls holdSize every frame it is held. Meanwhile the HUD follows the size live, each element
-- drawn where reanchor will put it (from where it was placed, so nothing builds up or jumps), with nothing
-- stored; and framed windows keep the size they had, so the settings window and its slider don't move under
-- the mouse (that fought the drag: everything shimmered). Let go, reanchor runs once.

function M.holdSize() M.heldAt = M.frames or 0; end

---Whether a size is being dragged (held this frame or the last).
function M.sizeHeld() return M.heldAt ~= nil and M.heldAt >= (M.frames or 0) - 1; end

---A placed element's place for the size being dragged (its stored place when there's nothing to go by).
function M.liveXY(def, st, sw, sh)
    local S = M.S;
    local b0, s0, w0, h0 = num(S, 'placed_base'), num(S, 'placed_scale'), num(S, 'placed_sw'), num(S, 'placed_sh');
    local nx, ny;
    if b0 and s0 and w0 and h0 and w0 > 0 and h0 > 0 then
        nx, ny = anchored(def, st, b0, s0, w0, h0, M.baseS, num(S, 'scale') or 1, sw, sh);
    end
    if nx then return nx, ny; end
    return st.x, st.y;
end

-- (ImGui reads these when called: kept, not made each frame)
local ZERO2, SPACING = { 0, 0 }, { 0, 0 };
local STYLE = { grip = { 0, 0, 0, 0 }, gripHovered = { 1, 0.84, 0.54, 0.4 }, gripActive = { 1, 0.84, 0.54, 0.7 },
    scrollBg = { 0, 0, 0, 0.15 }, scrollGrab = { 0.55, 0.48, 0.36, 0.55 }, scrollHovered = { 0.80, 0.68, 0.46, 0.8 },
    scrollActive = { 1, 0.84, 0.54, 0.9 } };
local screenText = { w = nil, h = nil, text = nil };

function M.draw(scale)
    M.frames = (M.frames or 0) + 1;
    if debug.on then pcall(checkClosed); pcall(probeClick); end
    local io = imgui.GetIO();
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;
    M.baseS = M.base(scale);
    -- a size being dragged: windows stay at the size they had (the HUD follows it live; drawHud)
    local held = M.sizeHeld();
    if not held or not M.steadyS then M.steadyS = M.baseS * (M.S.scale or 1); end
    theme.s = held and M.steadyS or M.baseS * (M.S.scale or 1);
    local ed = M.editor and M.editor.on and M.editor;
    if not ed and not held and sw > 0 and sh > 0 then pcall(M.reanchor, sw, sh); end
    M.popupOpen = imgui.IsPopupOpen('', ImGuiPopupFlags_AnyPopupId + ImGuiPopupFlags_AnyPopupLevel);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, ZERO2);
    imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, 0);
    imgui.PushStyleColor(ImGuiCol_ResizeGrip, STYLE.grip);
    imgui.PushStyleColor(ImGuiCol_ResizeGripHovered, STYLE.gripHovered);
    imgui.PushStyleColor(ImGuiCol_ResizeGripActive, STYLE.gripActive);
    imgui.PushStyleColor(ImGuiCol_ScrollbarBg, STYLE.scrollBg);
    imgui.PushStyleColor(ImGuiCol_ScrollbarGrab, STYLE.scrollGrab);
    imgui.PushStyleColor(ImGuiCol_ScrollbarGrabHovered, STYLE.scrollHovered);
    imgui.PushStyleColor(ImGuiCol_ScrollbarGrabActive, STYLE.scrollActive);
    SPACING[1], SPACING[2] = 6 * theme.s, 6 * theme.s;
    imgui.PushStyleVar(ImGuiStyleVar_ItemSpacing, SPACING);
    imgui.PushStyleVar(ImGuiStyleVar_ScrollbarSize, 10 * theme.s);
    local pushed = pcall(imgui.PushFont, theme.font, math.floor(15 * theme.s + 0.5));
    W.beginFrame();
    if ed then pcall(ed.drawBack, sw, sh); end
    if screenText.w ~= sw or screenText.h ~= sh then
        screenText.w, screenText.h, screenText.text = sw, sh, ('%dx%d'):format(sw, sh);
    end
    M.inDraw = true;   -- (a stack's pile order kept for the frame: stackHome)
    for _, def in ipairs(M.list) do
      if not def.external then   -- the chat draws itself (chatplace.lua)
        local st = state(def.id);
        local show;
        if ed then
            show = def.hud and ed.draft[def.id] and ed.draft[def.id].open;   -- editing: the layout's elements only
        else
            show = st.open and (not def.visible or def.visible());
            -- a moment the HUD needs the screen (the pad's Hotbar Palette): framed windows not drawn, kept open
            if show and not def.hud and M.framedHidden then
                local okF, hide = pcall(M.framedHidden);
                if okF and hide then show = false; end
            end
        end
        if def.hud then
            -- (one table each, kept: what drawHud adds is cleared each frame, as a new table had it)
            local info = M.hudInfo[def.id] or {};
            for k in pairs(info) do info[k] = nil; end
            info.show, info.open, info.editing = show and true or false, st.open, ed and true or false;
            info.screen, info.base = screenText.text, M.baseS;
            M.hudInfo[def.id] = info;
        end
        if show then
            theme.forHud(def.hud);   -- the HUD keeps readable text on any theme
            local ok, err = pcall(def.hud and drawHud or drawFramed, def, st, sw, sh);
            theme.forHud(false);
            if not ok and def.hud then M.hudInfo[def.id].err = tostring(err); end
            if not ok then
                M.errors = M.errors or {};
                if not M.errors[def.id] then M.errors[def.id] = true; print('[XIHQ] window ' .. def.id .. ': ' .. tostring(err)); end
            end
        end
      end
    end
    M.inDraw = false;
    if ed then
        local okE, errE = pcall(ed.drawFront, sw, sh);
        if not okE and not M.edWarned then M.edWarned = true; print('[XIHQ] HUD Layout: ' .. tostring(errE)); end
    end
    local okEnd, errEnd = pcall(W.endFrame);
    if not okEnd and not M.endWarned then M.endWarned = true; print('[XIHQ] ' .. tostring(errEnd)); end
    if pushed then imgui.PopFont(); end
    imgui.PopStyleColor(7);
    imgui.PopStyleVar(4);
end

function M.init(settings, saveFn)
    M.S, M.saved = settings, saveFn;
    M.S.windows = M.S.windows or {};
    for _, def in ipairs(M.list) do
        if state(def.id).open and not def.hud then M.stack[#M.stack + 1] = def.id; end
    end
end

return M;
