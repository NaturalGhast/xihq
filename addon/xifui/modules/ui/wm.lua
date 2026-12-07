--[[
* xifui - windows: each one is drawn with FFXIV's frame, dragged by its title bar, opened and closed with
* its key, and closed with Esc (the one on top first). Positions and which are open are saved.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');

local M = { defs = {}, list = {}, stack = {}, S = nil };

---How far the left button has dragged (Ashita may give it as two numbers or as an { x, y } table).
local function dragDelta()
    local a, b = imgui.GetMouseDragDelta(0, 1);
    if type(a) == 'table' then return tonumber(a[1] or a.x) or 0, tonumber(a[2] or a.y) or 0; end
    if type(a) == 'userdata' then return tonumber(a.x) or 0, tonumber(a.y) or 0; end
    return tonumber(a) or 0, tonumber(b) or 0;
end
M.dragDelta = dragDelta;

-- Windows being dragged by xifui this frame (each its own: one window's drawing mustn't clear another's).
local moving = {};

local TITLE = 38;   -- title bar height at 1080p
local PAD   = 14;

---def: { id, title, w, h (1080p px), x, y (0..1 of the screen, first time), draw = fn(win), resizable,
---       hud = true (no frame or title: a bar, list or gauge that stays up; not closed by Esc),
---       dock = fn(sw, sh) -> x, y, h or nil (kept against another window; dragging it moves that one: dockTo),
---       closeWith = id (closes when that window does) }
function M.register(def)
    M.defs[def.id] = def;
    M.list[#M.list + 1] = def;
end

local function state(id)
    M.S.windows = M.S.windows or {};
    local st = M.S.windows[id];
    if not st then
        local def = M.defs[id];
        st = { open = def.hud and true or false };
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

function M.open(id)
    if not M.defs[id] then return; end
    local was = state(id).open;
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
    if M.editor and M.editor.on then return M.editor.escape(); end
    if W.drag then W.drag = nil; return true; end
    if M.popupOpen then return false; end   -- ImGui closes its own menus on Esc
    for k = #M.stack, 1, -1 do
        local id = M.stack[k];
        if M.isOpen(id) and not M.defs[id].hud then
            M.close(id);
            return true;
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

local function drawFramed(def, st, sw, sh)
    local s = theme.s;
    local w, h = (st.w or def.w) * s, (st.h or def.h) * s;
    local dx0, dy0, dh = nil, nil, nil;
    if def.dock then dx0, dy0, dh = def.dock(sw, sh); end
    if dh then h = dh; end
    if dx0 then
        imgui.SetNextWindowPos({ dx0, dy0 }, ImGuiCond_Always);
    elseif st.x then
        imgui.SetNextWindowPos({ st.x, st.y }, moving[def.id] and ImGuiCond_Always or ImGuiCond_Appearing);
    else
        imgui.SetNextWindowPos({ (def.x or 0.3) * sw, (def.y or 0.2) * sh }, ImGuiCond_Appearing);
    end
    if def.resizable and dh then
        imgui.SetNextWindowSize({ w, h }, ImGuiCond_Always);
        imgui.SetNextWindowSizeConstraints({ (def.minW or def.w) * s, h }, { sw, h });
    elseif def.resizable then
        imgui.SetNextWindowSize({ w, h }, ImGuiCond_Appearing);
        imgui.SetNextWindowSizeConstraints({ (def.minW or def.w) * s, (def.minH or def.h) * s }, { sw, sh });
    else
        imgui.SetNextWindowSize({ w, h }, ImGuiCond_Always);
    end
    if M.focusNext == def.id then imgui.SetNextWindowFocus(); M.focusNext = nil; end
    moving[def.id] = nil;

    local flags = WIN_FLAGS;
    if not def.resizable then flags = bit.bor(flags, ImGuiWindowFlags_NoResize); end
    local open = { true };
    local began = imgui.Begin(def.title .. '###xifui_win_' .. def.id, open, flags);
    local okWin, errWin = pcall(function ()
    if began then
        local x, y = imgui.GetWindowPos();
        local ww, wh = imgui.GetWindowSize();
        if def.resizable then st.w, st.h = ww / s, wh / s; end
        local focused = imgui.IsWindowFocused(ImGuiFocusedFlags_RootAndChildWindows);
        if focused and M.stack[#M.stack] ~= def.id then raise(def.id); end
        local dl = imgui.GetWindowDrawList();
        theme.window(dl, x, y, x + ww, y + wh, focused);

        -- title
        local W = require('modules.ui.widgets');
        W.text(dl, x + PAD * s, y + 4 * s, def.title, theme.C.title, 20, 'title');
        theme.titleRule(dl, x + PAD * s * 0.6, x + ww - PAD * s * 0.6, y + (TITLE - 3) * s);

        -- close button
        local cs = 24 * s;
        local cx, cy = x + ww - cs - 10 * s, y + 8 * s;
        imgui.SetCursorScreenPos({ cx, cy });
        imgui.InvisibleButton('##close', { cs, cs });
        local closeHover = imgui.IsItemHovered();
        if imgui.IsItemClicked(0) then M.close(def.id); end
        theme.closeButton(dl, cx, cy, cx + cs, cy + cs, closeHover);
        -- the title bar's right: a name in gold (Character: yours)
        local sub = def.subtitle and def.subtitle();
        if sub and sub ~= '' then
            W.textRight(dl, cx - 12 * s, y + 8 * s, sub, theme.C.gold, 20, 'label');
        elseif def.titleRight then
            def.titleRight(dl, cx - 12 * s, y + 8 * s);
        end

        -- dragging by the title bar
        imgui.SetCursorScreenPos({ x, y });
        imgui.InvisibleButton('##drag', { math.max(1, ww - cs - 16 * s), TITLE * s });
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
        if not moving[def.id] and not dx0 and (st.x ~= x or st.y ~= y) then
            st.x, st.y = x, y;
            M.unsaved = true;
        end
        if M.unsaved and not imgui.IsMouseDown(0) and M.saved then M.unsaved = false; M.saved(); end

        -- the body
        imgui.SetCursorScreenPos({ x + PAD * s, y + TITLE * s });
        local bw, bh = ww - PAD * 2 * s, wh - TITLE * s - PAD * s;
        if imgui.BeginChild('##body', { bw, bh }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground) then
            local ok, err = pcall(def.draw, { x = x + PAD * s, y = y + TITLE * s, w = bw, h = bh, s = s });
            if not ok then imgui.TextColored(theme.C.bad, tostring(err)); end
        end
        imgui.EndChild();
    end
    end);
    imgui.End();
    if not okWin then error(errWin, 0); end
    if not open[1] then M.close(def.id); end
end

local HUD_FLAGS = bit.bor(WIN_FLAGS, ImGuiWindowFlags_NoResize, ImGuiWindowFlags_NoFocusOnAppearing,
    ImGuiWindowFlags_NoBringToFrontOnFocus);

-- ---------------------------------------------------------------- sizes
-- Three layers, as FFXIV's: a base step for the screen (Auto: grows with its height; or 100% for HD,
-- 150% Full HD, 200% WQHD, 300% 4K, where 150% is xifui's 1080p size), a default size for everything,
-- and each HUD element's own size (set in HUD Layout; none: the default).

M.STEPS = { 100, 150, 200, 300 };

---The base factor: the screen's (height / 1080) on Auto, else the chosen step.
function M.base(screen)
    local step = M.S and tonumber(M.S.base_step) or 0;
    if step and step > 0 then return step / 150; end
    return screen;
end

---An element's own size as stored (nil: none). Never st.size: Ashita's settings tables (T{}) have a size
---method, which st.size returns when no size is stored, and multiplying by it fails (the HUD went missing).
function M.ownSize(t)
    local v = type(t) == 'table' and rawget(t, 'size') or nil;
    return type(v) == 'number' and v or nil;
end

---A HUD element's size factor (its own, or the default size).
function M.sizeOf(id)
    local st = M.S and M.S.windows and M.S.windows[id];
    return M.ownSize(st) or (M.S and M.S.scale) or 1;
end

---A HUD element's box at a size factor: w, h in screen pixels.
function M.hudBox(def, s)
    return def.w * s, (def.height and def.height() or def.h) * s;
end

---Where a HUD element goes before it has been placed (or after Default in HUD Layout).
function M.hudHome(def, s, sw, sh)
    local w = M.hudBox(def, s);
    return math.floor((def.x or 0.5) * sw - (def.anchorX or 0) * w + 0.5), math.floor((def.y or 0.5) * sh + 0.5);
end

---A bar or list that stays up: no frame. It is moved and sized in HUD Layout (hudlayout.lua); while that is
---open the element is drawn where the layout being edited puts it, and takes no clicks.
-- What each HUD element did last frame, for /xifui hudcheck.
M.hudInfo = {};

local function drawHud(def, st, sw, sh)
    local ed = M.editor and M.editor.on and M.editor;
    local base = M.baseS;
    local place = ed and ed.draft[def.id] or st;
    local s = base * (M.ownSize(place) or (M.S.scale or 1));
    local w, h = M.hudBox(def, s);
    local x, y = place.x, place.y;
    if not x then x, y = M.hudHome(def, s, sw, sh); end
    if not ed and not st.x then st.x, st.y = x, y; end
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ w, h }, ImGuiCond_Always);
    local flags = ed and bit.bor(HUD_FLAGS, ImGuiWindowFlags_NoInputs) or HUD_FLAGS;
    local info = M.hudInfo[def.id] or {};
    info.x, info.y, info.w, info.h, info.s = x, y, w, h, s;
    local began = imgui.Begin('###xifui_hud_' .. def.id, { true }, flags);
    info.began = began;
    local saveS = theme.s;
    theme.s = s;
    local okWin, errWin = pcall(function ()
    if began then
        local dl = imgui.GetWindowDrawList();
        if not ed or not def.visible or def.visible() then
            local ok, err = pcall(def.draw, { x = x, y = y, w = w, h = h, s = s, dl = dl });
            if not ok then imgui.TextColored(theme.C.bad, tostring(err)); info.drawErr = tostring(err); end
            info.drew = ok;
        end
    end
    end);
    theme.s = saveS;
    imgui.End();
    if not okWin then error(errWin, 0); end
end

function M.draw(scale)
    M.frames = (M.frames or 0) + 1;
    local io = imgui.GetIO();
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;
    M.baseS = M.base(scale);
    theme.s = M.baseS * (M.S.scale or 1);
    local ed = M.editor and M.editor.on and M.editor;
    M.popupOpen = imgui.IsPopupOpen('', ImGuiPopupFlags_AnyPopupId + ImGuiPopupFlags_AnyPopupLevel);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, 0);
    imgui.PushStyleColor(ImGuiCol_ResizeGrip, { 0, 0, 0, 0 });
    imgui.PushStyleColor(ImGuiCol_ResizeGripHovered, { 1, 0.84, 0.54, 0.4 });
    imgui.PushStyleColor(ImGuiCol_ResizeGripActive, { 1, 0.84, 0.54, 0.7 });
    imgui.PushStyleColor(ImGuiCol_ScrollbarBg, { 0, 0, 0, 0.15 });
    imgui.PushStyleColor(ImGuiCol_ScrollbarGrab, { 0.55, 0.48, 0.36, 0.55 });
    imgui.PushStyleColor(ImGuiCol_ScrollbarGrabHovered, { 0.80, 0.68, 0.46, 0.8 });
    imgui.PushStyleColor(ImGuiCol_ScrollbarGrabActive, { 1, 0.84, 0.54, 0.9 });
    imgui.PushStyleVar(ImGuiStyleVar_ItemSpacing, { 6 * theme.s, 6 * theme.s });
    imgui.PushStyleVar(ImGuiStyleVar_ScrollbarSize, 10 * theme.s);
    local pushed = pcall(imgui.PushFont, theme.font, math.floor(15 * theme.s + 0.5));
    W.beginFrame();
    if ed then pcall(ed.drawBack, sw, sh); end
    for _, def in ipairs(M.list) do
        local st = state(def.id);
        local show;
        if ed then
            show = def.hud and ed.draft[def.id] and ed.draft[def.id].open;   -- editing: the layout's elements only
        else
            show = st.open and (not def.visible or def.visible());
        end
        if def.hud then
            M.hudInfo[def.id] = { show = show and true or false, open = st.open, editing = ed and true or false,
                screen = ('%dx%d'):format(sw, sh), base = M.baseS };
        end
        if show then
            local ok, err = pcall(def.hud and drawHud or drawFramed, def, st, sw, sh);
            if not ok and def.hud then M.hudInfo[def.id].err = tostring(err); end
            if not ok then
                M.errors = M.errors or {};
                if not M.errors[def.id] then M.errors[def.id] = true; print('[xifui] window ' .. def.id .. ': ' .. tostring(err)); end
            end
        end
    end
    if ed then
        local okE, errE = pcall(ed.drawFront, sw, sh);
        if not okE and not M.edWarned then M.edWarned = true; print('[xifui] HUD Layout: ' .. tostring(errE)); end
    end
    local okEnd, errEnd = pcall(W.endFrame);
    if not okEnd and not M.endWarned then M.endWarned = true; print('[xifui] ' .. tostring(errEnd)); end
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
