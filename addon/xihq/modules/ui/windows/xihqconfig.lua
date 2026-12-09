--[[
* XIHQ - XIHQ's own settings in FFXIV's manner (as System Configuration): pages down the left, each a
* list of rows, a label and its control. Chat, its colours and tabs, the camera, keys, hotbars, windows.
*
* Settings are Ashita T{} tables: read with rawget (a missing field would be one of T's methods).
* modules/config.lua sets M.ctx = { settings, save, chat, config } and opens this; when XIHQ's windows
* are off, config.lua's own plain window is used instead.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local dik   = require('modules.keys.dik');
local linked = require('modules.ui.linked');

local M = { ctx = nil };
local V = { page = 1, colour = nil, dirty = false };
M.V = V;

local ROW = 34;
M.TS_FORMATS = { '%H:%M', '%H:%M:%S', '%I:%M %p', '[%H:%M]', '[%H:%M:%S]' };
M.STEPS = { { 0, 'Auto (by screen height)' }, { 100, '100%' }, { 150, '150%' }, { 200, '200%' }, { 300, '300%' } };

local function get(t, k) return t and rawget(t, k); end
local function changed() V.dirty = true; end
local function saveNow() if M.ctx and M.ctx.save then M.ctx.save(); end end

-- ---------------------------------------------------------------- controls

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

---An FFXIV slider (as System Configuration's), in steps of step. Returns the value.
function M.slider(id, x, y, w, v, lo, hi, step)
    local s = theme.s;
    local dl = imgui.GetWindowDrawList();
    local h = 22 * s;
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover, down = W.hit(id, w, h);
    v = tonumber(v) or lo;
    if down then
        local mx = imgui.GetMousePos();
        if type(mx) == 'table' then mx = mx.x or mx[1]; end
        local f = math.max(0, math.min(1, ((tonumber(mx) or x) - x) / w));
        step = step or 1;
        v = lo + math.floor(f * (hi - lo) / step + 0.5) * step;
        v = math.max(lo, math.min(hi, v));
    end
    local f = (hi > lo) and math.max(0, math.min(1, (v - lo) / (hi - lo))) or 0;
    local ty = y + h / 2;
    dl:AddRectFilled({ x, ty - 3 * s }, { x + w, ty + 3 * s }, theme.u32({ 0.04, 0.04, 0.04 }, 0.95), 3 * s);
    dl:AddRectFilled({ x, ty - 3 * s }, { x + w * f, ty + 3 * s }, theme.u32(theme.C.accent, 0.85), 3 * s);
    local kx = x + w * f;
    dl:AddCircleFilled({ kx, ty }, 8 * s, theme.u32((hover or down) and { 0.95, 0.92, 0.85 } or { 0.78, 0.76, 0.72 }), 16);
    dl:AddCircle({ kx, ty }, 8 * s, theme.u32({ 0, 0, 0 }, 0.6), 16, 1 * s);
    return v, down;
end

-- A row's label (and its help, on hover over the row). Returns the row's y.
local function label(ctx, text, help, indent)
    local s = theme.s;
    local y = ctx.y;
    local lx = ctx.x + (indent and 30 or 12) * s;
    W.text(ctx.dl, lx, y + 8 * s, text, theme.C.text, 14);
    if help then
        local mx, my = imgui.GetMousePos();
        if type(mx) == 'table' then mx, my = mx.x or mx[1], mx.y or mx[2]; end
        mx, my = tonumber(mx) or -1, tonumber(my) or -1;
        if mx >= ctx.x and mx <= ctx.cx - 8 * s and my >= y and my < y + ROW * s then
            W.tip({ { text, theme.C.title, 13 }, { help, theme.C.dim, 12 } });
        end
    end
    return y;
end

local function heading(ctx, text)
    ctx.y = W.headingAt(ctx.dl, ctx.x, ctx.y + 4 * theme.s, ctx.w, text, 'diamond');
end

local function note(ctx, text, col)
    local s = theme.s;
    for _, line in ipairs(W.wrap(text, ctx.w - 24 * s, 13)) do
        W.text(ctx.dl, ctx.x + 12 * s, ctx.y + 2 * s, line, col or theme.C.dim, 13);
        ctx.y = ctx.y + 20 * s;
    end
    ctx.y = ctx.y + 6 * s;
end

---An on / off row. after: called once changed.
local function toggle(ctx, t, key, text, help, after, indent, defOn)
    local s = theme.s;
    local y = label(ctx, text, help, indent);
    local on;
    if defOn then on = get(t, key) ~= false; else on = get(t, key) == true; end
    imgui.SetCursorScreenPos({ ctx.cx, y + 5 * s });
    local now = W.toggle('##xc_' .. key .. '_' .. tostring(t), on and 'On' or 'Off', on);
    if now ~= on then
        t[key] = now;
        saveNow();
        if after then after(); end
    end
    ctx.y = y + ROW * s;
end

---A slider row. fmt: the value as shown.
local function slider(ctx, t, key, text, help, lo, hi, step, fmt, after)
    local s = theme.s;
    local y = label(ctx, text, help);
    local v = tonumber(get(t, key)) or lo;
    local nv, held = M.slider('##xc_' .. key .. '_' .. tostring(t), ctx.cx, y + 5 * s, ctx.cw - 110 * s, v, lo, hi, step);
    -- the default size, held: the HUD follows it live, this window keeps its size until let go
    if held and key == 'scale' then require('modules.ui.wm').holdSize(); end
    if nv ~= v then
        t[key] = nv;
        changed();
        if after then after(); end
    end
    W.textRight(ctx.dl, ctx.cx + ctx.cw, y + 8 * s, fmt and fmt(nv) or tostring(nv), theme.C.title, 14, 'number');
    ctx.y = y + ROW * s;
end

---A row whose control is a button showing the current choice; a click lists the others.
local function choice(ctx, id, text, help, current, options)
    local s = theme.s;
    local y = label(ctx, text, help);
    imgui.SetCursorScreenPos({ ctx.cx, y + 3 * s });
    local bw = math.min(ctx.cw, 240 * s);
    if W.button(id, current, bw, 28 * s) then
        W.openMenu(text, options);
        W.menu.x, W.menu.y = ctx.cx, y + 32 * s;
    end
    -- a dropdown's mark at the button's right
    local tx, ty = ctx.cx + bw - 18 * s, y + 3 * s + 14 * s;
    ctx.dl:AddTriangleFilled({ tx - 5 * s, ty - 3 * s }, { tx + 5 * s, ty - 3 * s }, { tx, ty + 4 * s }, theme.u32(theme.C.dim));
    ctx.y = y + ROW * s;
end

---A dropdown row (W.dropdown) with a Search field over its list, at most 10 rows tall: for long lists.
---items: { { key, label, pin, note } }; pick(key).
local function searchChoice(ctx, id, text, help, current, items, curKey, pick)
    local s = theme.s;
    local y = label(ctx, text, help);
    imgui.SetCursorScreenPos({ ctx.cx, y + 3 * s });
    W.dropdown(id, current, math.min(ctx.cw, 240 * s), items, curKey, pick, { search = true, rows = 10 });
    ctx.y = y + ROW * s;
end
M.searchChoice = searchChoice;

---A row with a button on the right (or under the label when wide).
local function action(ctx, id, text, help, button, fn)
    local s = theme.s;
    local y = label(ctx, text, help);
    imgui.SetCursorScreenPos({ ctx.cx, y + 3 * s });
    if W.button(id, button, math.min(ctx.cw, 200 * s), 28 * s) then fn(); end
    ctx.y = y + ROW * s;
end

---Movement or camera mode's row, on another server only (modules/unsupported): on shows the warning first.
local function modeRow(ctx, which, help)
    local gate = require('modules.unsupported');
    if gate.home() then return; end
    local s = theme.s;
    local y = label(ctx, gate.LABEL[which], help);
    local on = gate.allowed(which);
    imgui.SetCursorScreenPos({ ctx.cx, y + 5 * s });
    local now = W.toggle('##xc_mode_' .. which, on and 'On' or 'Off', on);
    if now ~= on then gate.set(which, now); end
    ctx.y = y + ROW * s;
end
M.modeRow = modeRow;

local function pct(v) return ('%d%%'):format(math.floor(v * 100 + 0.5)); end

-- The mouse cursor's size: 0 is Auto (with the HUD), else a percent of that (ui.cursor_size; /xihq cursor size).
M.CURSOR_SIZES = { { 0, 'Auto' }, { 125, '125%' }, { 150, '150%' }, { 200, '200%' }, { 300, '300%' } };

-- ---------------------------------------------------------------- pages

local function chatPage(ctx)
    local X = M.ctx;
    local c, chat = X.settings.chat, X.chat;
    local function relayout() if chat and chat.relayout then chat.relayout(); end end
    heading(ctx, 'Chat window');
    toggle(ctx, c, 'enabled', 'Chat window', "Off: the game's own chat log.");
    toggle(ctx, c, 'hide_native', "Hide the game's chat log");
    toggle(ctx, c, 'native_npc', "Keep NPC dialogue in the game's log too", nil, nil, true);
    toggle(ctx, c, 'use_original', 'Show lines as the game sent them',
        'Ignores changes other add-ons make to them.');
    heading(ctx, 'Text');
    toggle(ctx, c, 'timestamps', 'Timestamps', nil, relayout);
    local fmts = {};
    for _, f in ipairs(M.TS_FORMATS) do
        fmts[#fmts + 1] = { os.date(f), function () c.ts_format = f; saveNow(); relayout(); end };
    end
    choice(ctx, '##xc_tsfmt', 'Timestamp format', nil, os.date(get(c, 'ts_format') or M.TS_FORMATS[1]), fmts);
    toggle(ctx, c, 'shadow', 'Text shadow');
    -- (on unless set off)
    local xivOn = get(c, 'xiv_font') ~= false;
    do
        local s = theme.s;
        local y = label(ctx, "XIV's typeface", 'Needs the XIV look imported (Windows page).');
        imgui.SetCursorScreenPos({ ctx.cx, y + 5 * s });
        local now = W.toggle('##xc_xivfont', xivOn and 'On' or 'Off', xivOn);
        if now ~= xivOn then c.xiv_font = now; saveNow(); relayout(); end
        ctx.y = y + ROW * s;
    end
    slider(ctx, c, 'font_size', 'Text size', 'At 1080p.', 9, 32, 1, nil, relayout);
    toggle(ctx, c, 'auto_scale', 'Grow with the screen resolution', nil, relayout);
    heading(ctx, 'Background');
    slider(ctx, c, 'bg_alpha', 'Background', nil, 0, 1, 0.01, pct);
    slider(ctx, c, 'idle_alpha', 'Background when idle', nil, 0, 1, 0.01, pct);
    slider(ctx, c, 'fade_after', 'Idle after', nil, 1, 120, 1, function (v) return v .. ' s'; end);
    heading(ctx, 'Typing');
    toggle(ctx, c, 'open_space', 'Space starts typing');
    toggle(ctx, c, 'open_slash', '/ starts typing');
    toggle(ctx, c, 'open_enter', 'Enter starts typing');
    toggle(ctx, c, 'stay_open', 'Keep the input line open after sending');
    toggle(ctx, c, 'log_to_file', 'Save chat to text files', 'Ashita\\chatlogs\\xihq\\<character>\\<date>.txt');
end

local function coloursPage(ctx)
    local s, dl = theme.s, ctx.dl;
    local X = M.ctx;
    local c, chat = X.settings.chat, X.chat;
    local channels = require('modules.chat.channels');
    local cols = get(c, 'colors');
    if not cols then c.colors = T and T{} or {}; cols = c.colors; end
    heading(ctx, 'Chat colours');
    note(ctx, "Shared with the game's font colours.");
    for _, ch in ipairs(channels.order) do
        local info = channels.info[ch];
        local base = rawget(cols, ch) or info.color;
        local y = label(ctx, info.label);
        local sx = ctx.cx;
        imgui.SetCursorScreenPos({ sx, y + 5 * s });
        local _, _, hover = W.hit('##xccol' .. ch, 64 * s, 24 * s);
        dl:AddRectFilled({ sx, y + 5 * s }, { sx + 64 * s, y + 29 * s }, theme.u32({ base[1], base[2], base[3] }), 4 * s);
        dl:AddRect({ sx, y + 5 * s }, { sx + 64 * s, y + 29 * s },
            theme.u32(hover and theme.C.accent or { 1, 1, 1 }, hover and 1 or 0.25), 4 * s, 0, 1 * s);
        if imgui.IsItemClicked(0) then V.colour = (V.colour ~= ch) and ch or nil; end
        ctx.y = y + ROW * s;
        if V.colour == ch then
            local now = { base[1], base[2], base[3] };
            local cw = ctx.cw - 70 * s;
            for k, nm in ipairs({ 'R', 'G', 'B' }) do
                W.text(dl, ctx.cx - 24 * s, ctx.y + 4 * s, nm, theme.C.dim, 13);
                local v = M.slider('##xccol' .. ch .. nm, ctx.cx, ctx.y, cw, math.floor(now[k] * 255 + 0.5), 0, 255, 1);
                now[k] = v / 255;
                W.textRight(dl, ctx.cx + ctx.cw, ctx.y + 3 * s, tostring(v), theme.C.title, 13, 'number');
                ctx.y = ctx.y + 28 * s;
            end
            if math.abs(now[1] - base[1]) + math.abs(now[2] - base[2]) + math.abs(now[3] - base[3]) > 1e-6 then
                cols[ch] = { now[1], now[2], now[3] };
                changed();
                pcall(linked.chatColour, ch, cols[ch]);   -- the game's log colour is the same setting
                if chat and chat.relayout then chat.relayout(); end
            end
            ctx.y = ctx.y + 6 * s;
        end
    end
    ctx.y = ctx.y + 6 * s;
    imgui.SetCursorScreenPos({ ctx.x + 12 * s, ctx.y });
    if W.button('##xccolreset', 'Reset colours', 160 * s, 28 * s) then
        c.colors = T and T{} or {};
        saveNow();
        if chat and chat.relayout then chat.relayout(); end
        for _, ch in ipairs(channels.order) do pcall(linked.chatColour, ch, nil); end
    end
    ctx.y = ctx.y + 40 * s;
end

local function tabsPage(ctx)
    local X = M.ctx;
    heading(ctx, 'Chat tabs');
    note(ctx, 'Right-click a tab in the chat window to edit it.');
    action(ctx, '##xctabsreset', 'Tabs', nil, 'Reset to the defaults', function ()
        X.settings.chat.tabs_json = '';
        saveNow();
        if X.chat and X.chat.settingsChanged then X.chat.settingsChanged(X.settings.chat); end
    end);
end

local function cameraPage(ctx)
    local c = M.ctx.settings.camera;
    heading(ctx, 'Mouselook');
    modeRow(ctx, 'camera', "Off: the game's own camera. This server may not allow it.");
    toggle(ctx, c, 'enabled', 'Mouselook', "Off: the game's camera, turned with the arrow keys.");
    toggle(ctx, c, 'rmb', 'Hold the right button to turn the camera');
    toggle(ctx, c, 'turn_char', 'Turn the character with it', 'Your character faces where the camera looks.', nil, true);
    toggle(ctx, c, 'lmb', 'Drag with the left button to turn it', 'A click still targets.');
    toggle(ctx, c, 'lmb_free', 'Only look around (the character keeps its way)', nil, nil, true);
    toggle(ctx, c, 'ease_back', 'Ease back behind the character when you move',
        'Off: the camera stays where you left it.', nil, true);
    toggle(ctx, c, 'both_run', 'Both buttons run forward');
    toggle(ctx, c, 'wheel_zoom', 'The wheel zooms');
    toggle(ctx, c, 'collide', 'Camera collision');
    toggle(ctx, c, 'battle_keep', "Keep XIHQ's camera in battle", "Off: the game's battle camera.");
    toggle(ctx, c, 'event_keep', "Keep XIHQ's camera in NPC dialogues", "Cutscenes use the game's camera.");
    heading(ctx, 'Feel');
    slider(ctx, c, 'sensitivity', 'Sensitivity', nil, 0.02, 1.0, 0.01, function (v) return ('%.2f deg/px'):format(v); end);
    toggle(ctx, c, 'invert_x', 'Invert left / right', "Shared with the game's camera setting.",
        function () pcall(linked.invert, 'x', rawget(c, 'invert_x') == true); end);
    toggle(ctx, c, 'invert_y', 'Invert up / down', "Shared with the game's camera setting.",
        function () pcall(linked.invert, 'y', rawget(c, 'invert_y') == true); end);
    slider(ctx, c, 'pitch_min', 'Lowest angle', nil, -85, 0, 1, function (v) return v .. ' deg'; end);
    slider(ctx, c, 'pitch_max', 'Highest angle', nil, 10, 89, 1, function (v) return v .. ' deg'; end);
    slider(ctx, c, 'zoom_min', 'Closest zoom', nil, 1, 10, 0.1, function (v) return ('%.1f'):format(v); end);
    slider(ctx, c, 'zoom_max', 'Farthest zoom', nil, 10, 40, 1, function (v) return ('%.0f'):format(v); end);
    slider(ctx, c, 'height', 'Camera height', nil, -1, 1.5, 0.05, function (v) return ('%+.2f'):format(v); end);
    slider(ctx, c, 'drag_px', 'Left drag starts after', nil, 2, 30, 1, function (v) return v .. ' px'; end);
end

local function keysPage(ctx)
    local s, dl = theme.s, ctx.dl;
    local k = M.ctx.settings.keys;
    local keys = require('modules.keys.init');
    heading(ctx, 'Keys');
    modeRow(ctx, 'movement', "Off: A / D, Q / E and S are the game's. This server may not allow it.");
    toggle(ctx, k, 'enabled', 'Use these keys', "Off: the game's own keys.", keys.rebuild);
    local preset = keys.PRESETS[get(k, 'preset')] or keys.PRESETS.game;
    local opts = {};
    for _, name in ipairs(keys.PRESET_ORDER) do
        opts[#opts + 1] = { keys.PRESETS[name].label, function ()
            keys.usePreset(name);
            local gate = require('modules.unsupported');
            if name == 'wow' and not gate.allowed('movement') then gate.set('movement', true); end   -- warned
        end };
    end
    choice(ctx, '##xc_preset', 'Start from', 'Clears your changes.',
        preset.label, opts);
    slider(ctx, k, 'turn_rate', 'Turn speed', nil, 60, 360, 1, function (v) return v .. ' deg/s'; end);
    note(ctx, 'Click a key, then press the new one. Esc cancels; Backspace clears.');
    if keys.captureNote then note(ctx, keys.captureNote, theme.C.accent); end
    toggle(ctx, k, 'show_all', 'Show every control');
    local showAll = get(k, 'show_all') == true;
    for _, group in ipairs(keys.GROUPS) do
        heading(ctx, group);
        for _, a in ipairs(keys.ACTIONS) do
            if a.group == group and keys.listed(a, showAll) then
                local y = label(ctx, a.label);
                local native = a.native and a.native[1];
                local extra;
                if a.own == 'dynamic' and keys.isOwn(a) then
                    extra = a.id == 'menu' and 'opens the System menu' or 'next enemy, Shift: back';
                elseif native and keys.keyFor(a.id) ~= native then
                    extra = ('game: %s%s'):format(a.shift and 'Shift+' or '', dik.name(native));
                end
                imgui.SetCursorScreenPos({ ctx.cx, y + 3 * s });
                local held = keys.movementHeld(a.id);   -- movement mode off on this server: the game's key
                if held then extra = 'movement mode off'; end
                local text = keys.capturing == a.id and 'Press a key...' or dik.name(keys.keyFor(a.id));
                if W.button('##xckey_' .. a.id, text, 140 * s, 28 * s) and not held then keys.startCapture(a.id); end
                if extra then W.text(dl, ctx.cx + 150 * s, y + 9 * s, extra, theme.C.dim, 12); end
                ctx.y = y + ROW * s;
            end
        end
    end
end

-- An FFXIV radio button (a ring, filled when chosen) at its centre. Returns true when clicked.
local function radio(id, cx, cy, on)
    local s = theme.s;
    local dl = imgui.GetWindowDrawList();
    local r = 8 * s;
    imgui.SetCursorScreenPos({ cx - 12 * s, cy - 12 * s });
    local _, _, hover = W.hit(id, 24 * s, 24 * s);
    dl:AddCircleFilled({ cx, cy }, r, theme.u32({ 0.04, 0.04, 0.04 }, 0.9), 20);
    dl:AddCircle({ cx, cy }, r, theme.u32(hover and theme.C.accent or { 0.75, 0.73, 0.68 }, on and 0.95 or 0.6), 20, 1.2 * s);
    if on then dl:AddCircleFilled({ cx, cy }, r * 0.55, theme.u32(theme.C.orange, hover and 1 or 0.92), 20); end
    return imgui.IsItemClicked(0);
end

local function hotbarsPage(ctx)
    local X = M.ctx;
    local u = X.settings.ui;
    local hb = require('modules.ui.hotbars');
    local wm = require('modules.ui.wm');
    local s = theme.s;
    local dl = ctx.dl;
    if type(get(u, 'hotbar_opts')) ~= 'table' then u.hotbar_opts = {}; end
    local o = get(u, 'hotbar_opts');

    heading(ctx, 'Hotbars');
    note(ctx, 'Paging: arrows to flip through the hotbar sets.');
    -- the table: Show, Paging, then the layouts
    local showX = ctx.x + 130 * s;
    local pageX = showX + 62 * s;
    local petX = pageX + 70 * s;   -- Pet: the bar follows your pet (modules/ui/pethotbar.lua)
    local col0 = petX + 56 * s;
    local colW = math.min(64 * s, (ctx.x + ctx.w - col0) / #hb.LAYOUTS);
    local y = ctx.y;
    W.textCentre(dl, showX + 8 * s, y + 4 * s, 'Show', theme.C.dim, 13);
    W.textCentre(dl, pageX + 8 * s, y + 4 * s, 'Paging', theme.C.dim, 13);
    W.textCentre(dl, petX + 8 * s, y + 4 * s, 'Pet', theme.C.dim, 13);
    local pets = require('modules.ui.pethotbar');
    for k, c in ipairs(hb.LAYOUTS) do
        W.textCentre(dl, col0 + (k - 0.5) * colW, y + 4 * s, hb.layoutName(c), theme.C.dim, 13);
    end
    y = y + 26 * s;
    for bar = 1, hb.BARS do
        if bar % 2 == 0 then
            dl:AddRectFilled({ ctx.x, y }, { ctx.x + ctx.w, y + ROW * s }, theme.u32({ 1, 1, 1 }, 0.03), 3 * s);
        end
        local id = 'hotbar' .. bar;
        local on = wm.isOpen(id);
        W.text(dl, ctx.x + 12 * s, y + 8 * s, 'Hotbar ' .. bar, on and theme.C.text or theme.C.dim, 14);
        imgui.SetCursorScreenPos({ showX, y + 5 * s });
        local now = W.toggle('##xc_hbon' .. bar, '', on);
        if now ~= on then
            if now then wm.open(id); else wm.close(id); end
            saveNow();
        end
        local pet = pets.isPetBar(bar);
        imgui.SetCursorScreenPos({ petX, y + 5 * s });
        local nowPet = W.toggle('##xc_hbpet' .. bar, '', pet);
        if nowPet ~= pet then pets.setPetBar(bar, nowPet); end
        local pg = hb.cycles(bar);
        if not pet then
            imgui.SetCursorScreenPos({ pageX, y + 5 * s });
            local nowPg = W.toggle('##xc_hbpg' .. bar, '', pg);
            if nowPg ~= pg then hb.setCycles(bar, nowPg); end
        end
        if pg then
            W.text(dl, pageX + 26 * s, y + 9 * s, ('shows %d'):format(hb.shown(bar)), theme.C.dim, 12);
        end
        local cur = hb.cols(bar);
        for k, c in ipairs(hb.LAYOUTS) do
            if radio(('##xc_hbl%d_%d'):format(bar, c), col0 + (k - 0.5) * colW, y + ROW * s / 2, cur == c) and cur ~= c then
                hb.setCols(bar, c);
            end
        end
        y = y + ROW * s;
    end
    ctx.y = y + 10 * s;

    heading(ctx, 'Per job');
    toggle(ctx, o, 'per_job', 'A set for each job and support job',
        'Off: one set for every job.',
        nil, nil, true);
    if get(o, 'per_job') ~= false then
        toggle(ctx, o, 'split', 'Support job actions follow the support job',
            'Actions only your support job has stay with it.',
            function () hb.convert(get(o, 'split') == true); saveNow(); end, true);
        local now = hb.showing();
        note(ctx, now and ('Showing: ' .. now) or 'Showing: one set (no job yet).', theme.C.title);
        local others = {};
        for _, name in ipairs(hb.pairs()) do
            others[#others + 1] = { name:gsub('_none$', '/-'):gsub('_', '/'), function () hb.copyFrom(name); end };
        end
        if #others > 0 then
            choice(ctx, '##xc_hbcopy', 'Copy from', nil, 'Choose a set', others);
        end
    end
    action(ctx, '##xc_hbclear', 'Clear', nil, 'Clear these hotbars', function ()
        W.openMenu('Clear these hotbars?', { { 'Clear them', function () hb.clear(); end }, { 'Cancel', function () end } });
    end);
    action(ctx, '##xc_hbxiui', 'From XIUI', 'Your XIUI hotbars, for every job.', 'Import', function ()
        require('modules.ui.xiuiimport').open();
    end);

    heading(ctx, 'Pet bars');
    note(ctx, 'Bars marked Pet follow your pet: each pet keeps its own.');
    local petNow = pets.showing();
    note(ctx, petNow and ('Showing: ' .. petNow) or 'Showing: nothing (no pet job).', theme.C.title);
    local NOPET = { summons = 'Summon list', dim = 'Last pet, dimmed', hide = 'Hide' };
    local modes = {};
    for _, m in ipairs({ 'hide', 'summons', 'dim' }) do
        modes[#modes + 1] = { NOPET[m], function () pets.setNoPet(m); end };
    end
    choice(ctx, '##xc_petnone', 'With no pet out', nil, NOPET[pets.noPet()], modes);
    -- the buttons above: which hotbar they sit above (any, or none), and where over it. Both rows always
    -- shown, so the page doesn't move under the cursor.
    local cur = pets.stripBar();
    local bars = { { 'None', function () pets.setStripBar(0); end } };
    local function barName(b)
        return ('Hotbar %d'):format(b) .. (pets.isPetBar(b) and ' (Pet)' or '') .. (wm.isOpen('hotbar' .. b) and '' or ' (hidden)');
    end
    for b = 1, hb.BARS do bars[#bars + 1] = { barName(b), function () pets.setStripBar(b); end }; end
    choice(ctx, '##xc_petstrip', 'Pet commands above', 'Assault, Fight, Deploy...: shared by every pet. None: place them yourself.',
        cur > 0 and barName(cur) or 'None', bars);
    local ALIGN = { left = 'Left', centre = 'Centre', right = 'Right' };
    local aligns = {};
    for _, m in ipairs({ 'left', 'centre', 'right' }) do
        aligns[#aligns + 1] = { ALIGN[m], function () pets.setStripAlign(m); end };
    end
    choice(ctx, '##xc_petalign', 'Pet commands align', nil, ALIGN[pets.stripAlign()], aligns);
    -- pet moves (and SMN's summons) through a macro of yours: it gets the move's name as $1 (modules/ui/macrolang)
    local petJob = pets.petJob();
    if petJob == 'SMN' or petJob == 'BST' then
        local ml, game = require('modules.ui.macrolang'), require('modules.ui.game');
        local function macroChoice(id, text, help, what)
            local cur = ml.through(petJob, what);
            local m = cur and game.macro(cur);
            local items = { { key = 'none', label = 'None', pin = true } };
            for _, mm in ipairs(game.macroList()) do
                local okB, bad = pcall(ml.blocking, mm.text, mm.id);
                items[#items + 1] = { key = mm.id, label = mm.name, note = (okB and bad) and "won't run" or nil };
            end
            searchChoice(ctx, id, text, help, m and ((m.name ~= '' and m.name) or ('Macro ' .. cur)) or 'None', items,
                m and cur or 'none', function (k) ml.setThrough(petJob, what, k ~= 'none' and k or nil); end);
        end
        macroChoice('##xc_petmove', ('%s moves run through'):format(petJob == 'SMN' and 'Blood Pact' or 'Ready'),
            'A macro of yours, with the move as $1.', 'move');
        if petJob == 'SMN' then macroChoice('##xc_petsummon', 'Summons run through', 'A macro of yours, with the summon as $1.', 'summon'); end
    end
    if petNow then
        local from = {};
        for _, k in ipairs(pets.keys()) do
            from[#from + 1] = { pets.label(k) .. ' (' .. k:match('^(%u+):') .. ')', function () pets.copyFrom(k); end };
        end
        if #from > 1 then choice(ctx, '##xc_petcopy', 'Copy from', nil, 'Choose a pet', from); end
        action(ctx, '##xc_petreset', 'Default', nil, 'Reset this pet bar', function ()
            W.openMenu('Reset this pet bar?', { { 'Reset it', function () pets.reset(); end }, { 'Cancel', function () end } });
        end);
    end

    heading(ctx, 'Look');
    toggle(ctx, o, 'hide_empty', 'Hide empty slots', 'Shown while dragging.');
    toggle(ctx, o, 'numbers', 'Show hotbar numbers');
    toggle(ctx, o, 'skillchains', 'Light up skillchains and magic bursts', nil, nil, nil, true);
    toggle(ctx, u, 'lock', 'Lock hotbars');
end

-- What can be shown or hidden on the Windows page (the hotbars have their own page).
M.ON_SCREEN = { { 'parameters', 'HP / MP / TP' }, { 'castbar', 'Cast bar' }, { 'target', 'Target' },
    { 'targetcast', "Target's cast bar" }, { 'party', 'Party list' }, { 'menubar', 'Menu bar' }, { 'minimap', 'Minimap' } };

---Tab's two filters (what Tab and modifier+Tab go through) and the modifier.
function M.tabFilters(ctx, u)
    local keys = require('modules.keys.init');
    local targeting = require('modules.targeting.init');
    local mod = keys.tabMod();
    local modName = 'Ctrl';
    for _, m in ipairs(keys.TAB_MODS) do if m.id == mod then modName = m.label; end end
    local opts = {};
    for _, m in ipairs(keys.TAB_MODS) do
        opts[#opts + 1] = { m.label .. '+Tab', function () keys.setTabMod(m.id); end };
    end
    local tip = 'Its keys are in Keys.';
    if mod == 'shift' then tip = 'Shift+Tab is the second filter; Ctrl+Tab steps back.';
    elseif mod == 'alt' then tip = "Alt+Tab is usually Windows' own."; end
    choice(ctx, '##xc_tabmod', 'Second filter', tip,
        mod and (modName .. '+Tab') or dik.name(keys.keyFor('cycle_b')), opts);
    for _, which in ipairs({ 'a', 'b' }) do
        note(ctx, which == 'a' and 'Tab goes through:' or ((mod and modName or dik.name(keys.keyFor('cycle_b'))) ..
            (mod and '+Tab' or '') .. ' goes through:'));
        for _, kind in ipairs(targeting.KINDS) do
            toggle(ctx, u, ('tab_%s_%s'):format(which, kind), targeting.KIND_LABELS[kind], nil, nil, true,
                targeting.FILTER_DEFAULTS[which][kind]);
        end
    end
    local k = M.ctx and M.ctx.settings and M.ctx.settings.keys;
    if k then
        toggle(ctx, k, 'block_imgui_tab', "Block ImGui's window switcher (Ctrl+Tab)",
            "Off: ImGui's own Ctrl+Tab list of windows, for other add-ons. Ctrl+Tab targeting then opens it too.",
            nil, nil, true);
    end
end

local function windowsPage(ctx)
    local s = theme.s;
    local X = M.ctx;
    local u = X.settings.ui;
    local cfg = X.config;
    local function uiChanged() if cfg and cfg.uiChanged then cfg.uiChanged(); end end
    heading(ctx, "XIHQ's windows");
    toggle(ctx, u, 'enabled', "XIHQ's windows",
        "Off: the game's own menus and HUD.", uiChanged);
    toggle(ctx, u, 'esc_menu', 'Esc opens the System menu',
        'When nothing is open or targeted.');
    toggle(ctx, u, 'own_menu', "'-' opens the System menu", "Off: the game's main menu.", uiChanged);
    toggle(ctx, u, 'tab_target', 'Tab cycles targets', 'Nearest first. Shift+Tab: back.', uiChanged);
    M.tabFilters(ctx, u);
    toggle(ctx, u, 'click_target', 'Click someone to target them', nil, uiChanged);
    toggle(ctx, u, 'click_self', 'Click to target self', 'Off: the click goes to whoever is behind you. The party list and F1 still do.');
    toggle(ctx, u, 'confirm_target', 'Use Confirm keybind',
        'Confirm (Enter) interacts with your target: talk, open, examine, attack. Its key is in Keys.',
        function () u.confirm_asked = true; uiChanged(); end);
    local function ownChanged() pcall(function () require('modules.ui.init').ownWindows(u); end); end
    toggle(ctx, u, 'own_shop', "Shops in XIHQ's window", nil, ownChanged, nil, true);
    toggle(ctx, u, 'own_auction', "Auction House in XIHQ's window", nil, ownChanged, nil, true);
    toggle(ctx, u, 'own_trade', "Trading in XIHQ's window", nil, ownChanged, nil, true);
    toggle(ctx, u, 'loot_open', 'Open the Treasure Pool on a drop', 'Off: it stays folded.', nil, nil, true);
    toggle(ctx, u, 'talk', 'NPC dialogue in its own box');
    toggle(ctx, u, 'balloons', 'Speech balloons over heads',
        'NPCs, trusts and pets, outside events.', nil, nil, true);
    toggle(ctx, u, 'balloons_players', "Players' say, shout and yell in balloons", 'Yours too.', nil, true, true);
    toggle(ctx, u, 'battle_talk', 'Enemies speak in the BattleTalk window',
        'Off: in balloons.', nil, nil, true);
    toggle(ctx, u, 'talk_styles', 'Shouts and thoughts in their own styles',
        'Off: every line plain.', nil, nil, true);
    toggle(ctx, u, 'hide_in_events', 'Hide during events and cutscenes');
    heading(ctx, 'Names over heads');
    local OWN = { { 'always', 'Shown' }, { 'cutscenes', 'Hidden in cutscenes' }, { 'never', 'Hidden' } };
    local ownNow, ownOpts = OWN[1][2], {};
    for _, o in ipairs(OWN) do
        if get(u, 'own_name') == o[1] then ownNow = o[2]; end
        ownOpts[#ownOpts + 1] = { o[2], function () u.own_name = o[1]; saveNow(); end };
    end
    choice(ctx, '##xc_ownname', 'Your name', nil, ownNow, ownOpts);
    toggle(ctx, u, 'cutscene_names', "Others' names in cutscenes", 'NPCs, players and pets.', nil, nil, true);
    heading(ctx, 'Zone changes');
    toggle(ctx, u, 'zone_fade', 'Fade out while changing zones', nil, nil, nil, true);
    toggle(ctx, u, 'zone_title', 'Zone name while loading', nil, nil, nil, true);
    if get(u, 'zone_title') ~= false then
        slider(ctx, u, 'zone_title_after', 'Stays once in', nil, 0, 10, 0.5,
            function (v) return ('%.1f s'):format(v); end);
    end
    heading(ctx, 'Target markers');
    toggle(ctx, u, 'target_arrow', 'Target arrow', 'Over the target\'s head.', nil, nil, true);
    toggle(ctx, u, 'target_ring', 'Target ring', 'On the ground round the target. Shows through walls.', nil, nil, true);
    toggle(ctx, u, 'target_self_ring', 'Ring under yourself');
    slider(ctx, u, 'target_mark_size', 'Marker size', nil, 0.5, 2, 0.1,
        function (v) return ('%d%%'):format(math.floor(v * 100 + 0.5)); end);
    slider(ctx, u, 'target_mark_alpha', 'Marker opacity', nil, 0.1, 1, 0.05,
        function (v) return ('%d%%'):format(math.floor(v * 100 + 0.5)); end);
    heading(ctx, 'On screen');
    toggle(ctx, u, 'native_hud', "Show the game's own HUD",
        "Off: hidden where XIHQ has its own.");
    local wm = require('modules.ui.wm');
    for _, it in ipairs(M.ON_SCREEN) do
        local y = label(ctx, it[2]);
        local on = wm.isOpen(it[1]);
        imgui.SetCursorScreenPos({ ctx.cx, y + 5 * s });
        local now = W.toggle('##xc_show_' .. it[1], on and 'Shown' or 'Hidden', on);
        if now ~= on then
            if now then wm.open(it[1]); else wm.close(it[1]); end
            saveNow();
        end
        ctx.y = y + ROW * s;
    end
    heading(ctx, 'Status effects');
    toggle(ctx, u, 'status_mine_only', 'Target: only yours');
    toggle(ctx, u, 'party_status_mine_only', 'Party list: only yours');
    heading(ctx, 'Tick timers');
    toggle(ctx, u, 'tick_rest', 'Resting', 'A ring left of the bars.', nil, nil, true);
    toggle(ctx, u, 'tick_regen', 'Regen', 'On the HP bar.', nil, nil, true);
    toggle(ctx, u, 'tick_refresh', 'Refresh', 'On the MP bar.', nil, nil, true);
    toggle(ctx, u, 'tick_regain', 'Regain', 'On the TP bar.', nil, nil, true);
    heading(ctx, 'Party list');
    toggle(ctx, u, 'party_pet', 'Pets', "Under their owners. Yours with its ability timers.", nil, nil, true);
    toggle(ctx, u, 'party_solo_pet', 'Solo with a pet', 'Show the list when alone with your pet out.', nil, nil, true);
    local pmode, pcur, popts = get(u, 'party_names') or 'full', nil, {};
    for _, m in ipairs(require('modules.ui.windows.hud').NAME_MODES) do
        if m[1] == pmode then pcur = m[2]; end
        popts[#popts + 1] = { m[2], function () u.party_names = m[1]; saveNow(); end };
    end
    choice(ctx, '##xc_pnames', 'Names', nil, pcur or popts[1][1], popts);
    heading(ctx, 'Size');
    local cur = tonumber(get(u, 'base_step')) or 0;
    local curName = M.STEPS[1][2];
    local opts = {};
    for _, st in ipairs(M.STEPS) do
        if st[1] == cur then curName = st[2]; end
        opts[#opts + 1] = { st[2], function () u.base_step = st[1]; saveNow(); end };
    end
    choice(ctx, '##xc_base', 'Base size', 'Auto: 100% at 1080p, 200% at 4K.',
        curName, opts);
    slider(ctx, u, 'scale', 'Default size', 'For anything not sized in HUD Layout.', 0.6, 1.6, 0.05,
        function (v) return ('%d%%'):format(math.floor(v * 100 + 0.5)); end);
    local csz = tonumber(get(u, 'cursor_size')) or 0;
    local cname, copts = nil, {};
    for _, c in ipairs(M.CURSOR_SIZES) do
        if c[1] == csz then cname = c[2]; end
        copts[#copts + 1] = { c[2], function () u.cursor_size = c[1]; saveNow(); end };
    end
    choice(ctx, '##xc_cursize', 'Mouse cursor', 'Auto: sized with the HUD.',
        cname or ('%d%%'):format(csz), copts);
    toggle(ctx, u, 'game_cursor', "Game's cursor", "The game's own mouse cursor instead of XI:HQ's (for cursor mods).");
    action(ctx, '##xc_hudall', 'HUD sizes', 'Clears sizes set in HUD Layout.',
        'Apply to every HUD element', function ()
            for _, st in pairs(get(u, 'windows') or {}) do if type(st) == 'table' then st.size = nil; end end
            saveNow();
        end);
    action(ctx, '##xc_hudlayout', 'HUD Layout', nil,
        'Open HUD Layout', function () require('modules.ui.hudlayout').open(); end);
    M.lookSection(ctx, u);
end

---The FFXIV look: switching it and its typefaces, and importing them from your own FFXIV client.
function M.lookSection(ctx, u)
    local s = theme.s;
    local imp = require('modules.ui.xivimport');
    heading(ctx, 'XIV look');
    if theme.imported then
        note(ctx, 'Imported from your XIV client.', { 0.55, 0.85, 0.45 });
    else
        note(ctx, 'Not imported.', theme.C.orange);
    end
    toggle(ctx, u, 'xiv_look', "XIV's look",
        "Off: XIHQ's drawn look.",
        function () theme.useLook(get(u, 'xiv_look') ~= false); end, nil, true);
    toggle(ctx, u, 'xiv_fonts', "XIV's typefaces",
        'Off: the system font.',
        nil, nil, true);
    M.themeRows(ctx, u);
    local text, enabled, line = imp.view(theme.imported);
    local y = label(ctx, theme.imported and 'Import again' or 'Import',
        'Copies them from your own XIV install.');
    imgui.SetCursorScreenPos({ ctx.cx, y + 3 * s });
    if W.button('##xc_xivimport', text, math.min(ctx.cw, 200 * s), 28 * s) and enabled then
        imp.press(get(u, 'xiv_dir'));
    end
    ctx.y = y + ROW * s;
    y = label(ctx, 'XIV folder', "Only if the import can't find XIV.");
    V.xivDir = V.xivDir or { tostring(get(u, 'xiv_dir') or '') };
    imgui.SetCursorScreenPos({ ctx.cx, y + 4 * s });
    imgui.PushItemWidth(ctx.cw);
    if imgui.InputTextWithHint('##xc_xivdir', 'Found by itself', V.xivDir, 260) then
        u.xiv_dir = imp.cleanDir(V.xivDir[1]);
        changed();
    end
    imgui.PopItemWidth();
    ctx.y = y + ROW * s;
    if line then
        local cols = { dim = theme.C.dim, good = { 0.55, 0.85, 0.45 }, bad = theme.C.bad };
        note(ctx, line[1], cols[line[2]]);
    end
    M.myThemeRows(ctx, u);
end

---The theme picker: FFXIV's themes and yours.
function M.themeRows(ctx, u)
    local themes = require('modules.ui.themes');
    local imported = theme.importedThemes();
    local opts = {};
    for _, c in ipairs(themes.choices(u, theme.imported and imported or nil)) do
        opts[#opts + 1] = { c[2], function ()
            u.xiv_theme = c[1];
            V.themeName = nil;
            themes.sync(u);
            saveNow();
        end };
    end
    choice(ctx, '##xc_theme', 'Theme', nil, themes.label(u), opts);
    if theme.imported and theme.look and not imported[theme.themeId] then
        note(ctx, 'Not imported yet: Re-import to get it.', theme.C.orange);
    end
end

---Your themes: make one, and its name, the theme it is based on, and its colours.
function M.myThemeRows(ctx, u)
    local s, dl = theme.s, ctx.dl;
    local themes = require('modules.ui.themes');
    heading(ctx, 'Your themes');
    action(ctx, '##xc_themenew', 'New theme',
        'Starts from the chosen theme.',
        'Make one', function ()
            themes.create(u, 'My theme');
            V.themeName = nil;
            themes.sync(u);
            saveNow();
        end);
    local _, mine = themes.resolve(u);
    if not mine then
        note(ctx, 'Choose one of yours under Theme to edit it.');
        return;
    end
    local y = label(ctx, 'Name');
    if not V.themeName or V.themeFor ~= mine then V.themeName, V.themeFor = { mine.name }, mine; end
    imgui.SetCursorScreenPos({ ctx.cx, y + 4 * s });
    imgui.PushItemWidth(math.min(ctx.cw, 240 * s));
    if imgui.InputText('##xc_themename', V.themeName, 33) then
        if themes.rename(u, mine, V.themeName[1]) then themes.sync(u); changed(); end
    end
    imgui.PopItemWidth();
    ctx.y = y + ROW * s;
    local bases = {};
    for _, b in ipairs(themes.BUILTIN) do
        bases[#bases + 1] = { b.name, function () mine.base = b.id; themes.sync(u); saveNow(); end };
    end
    local base = themes.builtin(mine.base) or themes.BUILTIN[1];
    choice(ctx, '##xc_themebase', 'Based on', nil, base.name, bases);
    for _, e in ipairs(themes.EDITABLE) do
        local key = e[1];
        local cur = themes.colourOf(mine, key);
        local own = type(mine.colours) == 'table' and type(mine.colours[key]) == 'table';
        y = label(ctx, e[2]);
        local sx = ctx.cx;
        imgui.SetCursorScreenPos({ sx, y + 5 * s });
        local _, _, hover = W.hit('##xc_tc_' .. key, 64 * s, 24 * s);
        dl:AddRectFilled({ sx, y + 5 * s }, { sx + 64 * s, y + 29 * s }, theme.u32(cur), 4 * s);
        dl:AddRect({ sx, y + 5 * s }, { sx + 64 * s, y + 29 * s },
            theme.u32(hover and theme.C.accent or { 1, 1, 1 }, hover and 1 or 0.25), 4 * s, 0, 1 * s);
        if imgui.IsItemClicked(0) then V.colour = (V.colour ~= 'theme_' .. key) and ('theme_' .. key) or nil; end
        if not own then W.text(dl, sx + 74 * s, y + 9 * s, "(the theme's)", theme.C.dim, 12); end
        ctx.y = y + ROW * s;
        if V.colour == 'theme_' .. key then
            local now = { cur[1], cur[2], cur[3], cur[4] };
            local cw = ctx.cw - 70 * s;
            local chans = key == 'bg' and { 'R', 'G', 'B', 'A' } or { 'R', 'G', 'B' };
            for k, nm in ipairs(chans) do
                W.text(dl, ctx.cx - 24 * s, ctx.y + 4 * s, nm, theme.C.dim, 13);
                local v = M.slider('##xc_tc_' .. key .. nm, ctx.cx, ctx.y, cw, math.floor(now[k] * 255 + 0.5), 0, 255, 1);
                now[k] = v / 255;
                W.textRight(dl, ctx.cx + ctx.cw, ctx.y + 3 * s, tostring(v), theme.C.title, 13, 'number');
                ctx.y = ctx.y + 28 * s;
            end
            local d = 0;
            for k = 1, 4 do d = d + math.abs(now[k] - cur[k]); end
            if d > 1e-6 then
                if type(mine.colours) ~= 'table' then mine.colours = {}; end
                mine.colours[key] = now;
                themes.sync(u);
                changed();
            end
            ctx.y = ctx.y + 6 * s;
        end
    end
    action(ctx, '##xc_themereset', 'Colours', nil, 'Reset colours', function ()
        mine.colours = {};
        themes.sync(u);
        saveNow();
    end);
    action(ctx, '##xc_themedel', 'Delete', nil, 'Delete theme', function ()
        themes.remove(u, mine.name);
        V.themeName = nil;
        themes.sync(u);
        saveNow();
    end);
    note(ctx, ('Own pictures: PNGs named as in xiv\\tex, in Ashita\\config\\addons\\xihq\\themes\\%s\\. Then /addon reload xihq.'):format(mine.name));
end

M.PAGES = {
    { name = 'Chat', draw = chatPage },
    { name = 'Chat Colours', draw = coloursPage },
    { name = 'Chat Tabs', draw = tabsPage },
    { name = 'Camera', draw = cameraPage },
    { name = 'Keybind', draw = keysPage },
    { name = 'Hotbars', draw = hotbarsPage },
    { name = 'Windows', draw = windowsPage },
    { name = 'Server', draw = function (ctx)
          require('modules.ui.serverpage').draw(ctx, { heading = heading, note = note, action = action, choice = choice });
      end },
    { name = 'Updates', mark = function () return require('modules.ui.updatespage').mark(); end,
      draw = function (ctx)
          require('modules.ui.updatespage').draw(ctx, { heading = heading, note = note, toggle = toggle, action = action },
              rawget(M.ctx.settings, 'updates') or {});
      end },
};

---Opens at a page (by name), or where it was.
function M.show(wm, page)
    if page then
        for n, p in ipairs(M.PAGES) do if p.name == page then V.page = n; V.colour = nil; end end
    end
    wm.open(M.def.id);
end

-- ---------------------------------------------------------------- window

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y = win.x, win.y + 6 * s;
    local h = win.y + win.h - y - 4 * s;
    local lw = 200 * s;

    local cy = W.headingAt(dl, x, y, lw, 'xihq', 'diamond');
    for n, p in ipairs(M.PAGES) do
        imgui.SetCursorScreenPos({ x, cy });
        local _, _, hover = W.hit('##xcp' .. n, lw, 30 * s);
        local chosen = V.page == n;
        if chosen then
            if not theme.piece(dl, theme.P.rowSelect, x, cy, x + lw, cy + 30 * s) then
                dl:AddRectFilled({ x, cy }, { x + lw, cy + 30 * s }, theme.u32(theme.C.select), 4 * s);
            end
        elseif hover then
            if not theme.piece(dl, theme.P.rowHover, x, cy, x + lw, cy + 30 * s) then
                dl:AddRectFilled({ x, cy }, { x + lw, cy + 30 * s }, theme.u32(theme.C.hover), 4 * s);
            end
        end
        W.text(dl, x + 12 * s, cy + 6 * s, p.name, chosen and theme.C.title or theme.C.text, 15);
        if p.mark and p.mark() then dl:AddCircleFilled({ x + lw - 16 * s, cy + 15 * s }, 4 * s, theme.u32(theme.C.good)); end
        if imgui.IsItemClicked(0) then V.page = n; V.colour = nil; end
        cy = cy + 30 * s;
    end

    local px = x + lw + 16 * s;
    local pw = x + win.w - px;
    panel(dl, px, y, px + pw, y + h);
    imgui.SetCursorScreenPos({ px + 8 * s, y + 8 * s });
    if imgui.BeginChild('##xcpage', { pw - 16 * s, h - 16 * s }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground) then
        local cdl = imgui.GetWindowDrawList();
        local lx, ly = imgui.GetCursorScreenPos();
        local w = pw - 30 * s;
        local ctx = { dl = cdl, x = lx, y = ly, w = w, cx = lx + w * 0.52, cw = w * 0.48 - 8 * s };
        if not M.ctx or not M.ctx.settings then
            note(ctx, "XIHQ's settings aren't loaded.");
        else
            local ok, err = pcall(M.PAGES[V.page].draw, ctx);
            if not ok then W.text(cdl, lx, ctx.y, tostring(err), theme.C.bad, 13); ctx.y = ctx.y + 40 * s; end
        end
        W.reach(lx, ctx.y);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    -- sliders save once let go
    if V.dirty and not imgui.IsMouseDown(0) then V.dirty = false; saveNow(); end
end

M.def = { id = 'xihqconfig', title = 'XIHQ Configuration', w = 860, h = 640, x = 0.24, y = 0.12, draw = draw };

return M;
