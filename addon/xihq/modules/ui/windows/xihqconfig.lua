--[[
* XIHQ - XIHQ Configuration: categories down the left (the chosen one open to its pages), a search over every
* setting, and the page: rows under small headings, a label and its control, "Reset this page" at its top.
*
* What is on each page is data: modules/ui/settingsreg.lua (add a setting there, not here). Here: the row
* helpers, the window, and the parts too particular for a plain row (M.CUSTOM: keybinds, hotbars, themes...).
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
local reg   = require('modules.ui.settingsreg');

local M = { ctx = nil, reg = reg };
local V = { page = 1, colour = nil, dirty = false, find = { '' }, cat = nil };
M.V = V;

local ROW = 34;
M.TS_FORMATS = reg.TS_FORMATS;
M.STEPS = reg.STEPS;
M.CURSOR_SIZES = reg.CURSOR_SIZES;
M.ON_SCREEN = reg.ON_SCREEN;
M.PAGES = reg.PAGES;

local function get(t, k) return t and rawget(t, k); end
local function changed() V.dirty = true; end
local function saveNow() if M.ctx and M.ctx.save then M.ctx.save(); end end

---What the registry's functions are given.
local function env()
    local X = M.ctx or {};
    return { S = X.settings, save = saveNow, chat = X.chat, config = X.config };
end
M.env = env;

-- ---------------------------------------------------------------- controls

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

---An FFXIV slider (as Native XI Configuration's), in steps of step. Returns the value.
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
    v = W.nudge(v, lo, hi, step);   -- a pad's left / right
    local f = (hi > lo) and math.max(0, math.min(1, (v - lo) / (hi - lo))) or 0;
    local ty = y + h / 2;
    dl:AddRectFilled({ x, ty - 3 * s }, { x + w, ty + 3 * s }, theme.u32({ 0.04, 0.04, 0.04 }, 0.95), 3 * s);
    dl:AddRectFilled({ x, ty - 3 * s }, { x + w * f, ty + 3 * s }, theme.u32(theme.C.accent, 0.85), 3 * s);
    local kx = x + w * f;
    dl:AddCircleFilled({ kx, ty }, 8 * s, theme.u32((hover or down) and { 0.95, 0.92, 0.85 } or { 0.78, 0.76, 0.72 }), 16);
    dl:AddCircle({ kx, ty }, 8 * s, theme.u32({ 0, 0, 0 }, 0.6), 16, 1 * s);
    return v, down;
end

-- A row's label (and its help, on hover over the row). Returns the row's y. ctx.off: greyed (what it needs is off).
local function label(ctx, text, help, indent)
    local s = theme.s;
    local y = ctx.y;
    local lx = ctx.x + ((indent or ctx.indent) and 30 or 12) * s;
    W.text(ctx.dl, lx, y + 8 * s, text, ctx.off and theme.C.dim or theme.C.text, 14);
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

---An on / off row. after: called once changed. (For parts drawn by hand; the registry's rows use M.row.)
local function toggle(ctx, t, key, text, help, after, indent, defOn)
    local s = theme.s;
    local y = label(ctx, text, help, indent);
    local on;
    if defOn then on = get(t, key) ~= false; else on = get(t, key) == true; end
    imgui.SetCursorScreenPos({ ctx.cx, y + 5 * s });
    local now = W.toggle('##xc_' .. key .. '_' .. tostring(t), on and 'On' or 'Off', on);
    if now ~= on and not ctx.off then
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
    local nv = M.slider('##xc_' .. key .. '_' .. tostring(t), ctx.cx, y + 5 * s, ctx.cw - 110 * s, v, lo, hi, step);
    if nv ~= v and not ctx.off then
        t[key] = nv;
        changed();
        if after then after(); end
    end
    W.textRight(ctx.dl, ctx.cx + ctx.cw, y + 8 * s, fmt and fmt(nv) or tostring(nv), ctx.off and theme.C.dim or theme.C.title, 14, 'number');
    ctx.y = y + ROW * s;
end

---A row whose control is a button showing the current choice; a click lists the others.
local function choice(ctx, id, text, help, current, options)
    local s = theme.s;
    local y = label(ctx, text, help);
    imgui.SetCursorScreenPos({ ctx.cx, y + 3 * s });
    local bw = math.min(ctx.cw, 240 * s);
    if W.button(id, current, bw, 28 * s, ctx.off) then
        W.openMenu(text, options);
        W.menu.x, W.menu.y = ctx.cx, y + 32 * s;
    elseif not ctx.off then
        W.nudgeChoice(options, current);   -- (the pad's left / right: the one before or after)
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

---A row with a button on the right.
local function action(ctx, id, text, help, button, fn)
    local s = theme.s;
    local y = label(ctx, text, help);
    imgui.SetCursorScreenPos({ ctx.cx, y + 3 * s });
    if W.button(id, button, math.min(ctx.cw, 200 * s), 28 * s, ctx.off) then fn(); end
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

-- The helpers a custom part (or another module's page) draws with.
local ROWS = { heading = heading, note = note, toggle = toggle, slider = slider, action = action, choice = choice,
    searchChoice = searchChoice, label = label, save = saveNow, changed = changed, modeRow = modeRow };
M.ROWS = ROWS;

-- ---------------------------------------------------------------- a registry entry's row

local function idOf(e) return '##xc_' .. (e.key or e.label or '?'):gsub('[^%w_]', '_'); end

local function optionsOf(e, ev)
    local o = e.options;
    if type(o) == 'function' then
        local ok, list = pcall(o, ev);
        o = ok and list or {};
    end
    return o or {};
end

---Draws one entry of the registry.
function M.row(ctx, e, ev)
    local s = theme.s;
    ev = ev or env();
    if e.show then
        local ok, shown = pcall(e.show, ev);
        if ok and not shown then return; end
    end
    local wasOff, wasIndent = ctx.off, ctx.indent;
    if e.depends ~= nil then
        ctx.indent = true;
        ctx.off = wasOff or not reg.enabled(e, ev);
    end
    local kind = e.kind;
    if kind == 'toggle' then
        local y = label(ctx, e.label, e.tip);
        local on = reg.value(e, ev) == true;
        local st = e.states or { 'On', 'Off' };
        imgui.SetCursorScreenPos({ ctx.cx, y + 5 * s });
        local now = W.toggle(idOf(e), on and st[1] or st[2], on);
        if now ~= on and not ctx.off then
            if reg.set(e, ev, now) then saveNow(); end
        end
        ctx.y = y + ROW * s;
    elseif kind == 'slider' then
        local y = label(ctx, e.label, e.tip);
        local v = reg.value(e, ev);
        local nv, held = M.slider(idOf(e), ctx.cx, y + 5 * s, ctx.cw - 110 * s, v, e.min, e.max, e.step);
        -- the default size, held: the HUD follows it live, this window keeps its size until let go
        if held and e.held and not ctx.off then pcall(e.held, ev); end
        if nv ~= v and not ctx.off then
            if reg.set(e, ev, nv) then changed(); end
        end
        W.textRight(ctx.dl, ctx.cx + ctx.cw, y + 8 * s, e.fmt and e.fmt(nv) or tostring(nv),
            ctx.off and theme.C.dim or theme.C.title, 14, 'number');
        ctx.y = y + ROW * s;
    elseif kind == 'choice' then
        local cur = reg.value(e, ev);
        local name;
        local opts = {};
        for _, o in ipairs(optionsOf(e, ev)) do
            if o[1] == cur then name = o[2]; end
            opts[#opts + 1] = { o[2], function () if reg.set(e, ev, o[1]) then saveNow(); end end };
        end
        if not name then name = e.fmt and e.fmt(cur) or tostring(cur); end
        choice(ctx, idOf(e), e.label, e.tip, name, opts);
    elseif kind == 'action' then
        action(ctx, idOf(e), e.label, e.tip, e.button or e.label, function () pcall(e.run, ev); end);
    elseif kind == 'note' then
        local text = e.text;
        if type(text) == 'function' then local ok, t = pcall(text, ev); text = ok and t or nil; end
        if text then note(ctx, text); end
    elseif kind == 'custom' then
        local fn = e.draw;
        if type(fn) == 'string' then fn = M.CUSTOM[fn]; end
        if fn then fn(ctx, ROWS, ev); end
    end
    ctx.off, ctx.indent = wasOff, wasIndent;
end

---Draws a page: its entries under their headings.
function M.drawPage(ctx, pageId, ev)
    ev = ev or env();
    local group;
    for _, e in ipairs(reg.on(pageId)) do
        local shown = true;
        if e.show then local ok, sh = pcall(e.show, ev); shown = not ok or sh; end
        if shown then
            if e.group and e.group ~= group then heading(ctx, e.group); end
            group = e.group or group;
            local ok, err = pcall(M.row, ctx, e, ev);
            if not ok then
                M.rowError = (e.key or e.label or '?') .. ': ' .. tostring(err);   -- (the tests read it)
                W.text(ctx.dl, ctx.x + 12 * theme.s, ctx.y, tostring(err), theme.C.bad, 13);
                ctx.y = ctx.y + 24 * theme.s;
                ctx.off, ctx.indent = nil, nil;
            end
        end
    end
end

-- ---------------------------------------------------------------- the particular parts (M.CUSTOM)

local C = {};
M.CUSTOM = C;

function C.modeMovement(ctx) modeRow(ctx, 'movement', "Off: A / D, Q / E and S are the game's. This server may not allow it."); end
function C.modeCamera(ctx) modeRow(ctx, 'camera', "Off: the game's own camera. This server may not allow it."); end

function C.chatColours(ctx)
    local s, dl = theme.s, ctx.dl;
    local X = M.ctx;
    local c, chat = X.settings.chat, X.chat;
    local channels = require('modules.chat.channels');
    local cols = get(c, 'colors');
    if not cols then c.colors = T and T{} or {}; cols = c.colors; end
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
end

function C.keyPreset(ctx)
    local keys = require('modules.keys.init');
    local k = M.ctx.settings.keys;
    local preset = keys.PRESETS[get(k, 'preset')] or keys.PRESETS.game;
    local opts = {};
    for _, name in ipairs(keys.PRESET_ORDER) do
        opts[#opts + 1] = { keys.PRESETS[name].label, function ()
            keys.usePreset(name);
            local gate = require('modules.unsupported');
            if name == 'wow' and not gate.allowed('movement') then gate.set('movement', true); end   -- warned
        end };
    end
    choice(ctx, '##xc_preset', 'Start from', 'Clears your changes.', preset.label, opts);
end

function C.keyList(ctx)
    local s, dl = theme.s, ctx.dl;
    local k = M.ctx.settings.keys;
    local keys = require('modules.keys.init');
    note(ctx, 'Click a key, then press a key or Mouse4 / Mouse5. Esc cancels; Backspace or right-click clears.');
    if keys.captureNote then note(ctx, keys.captureNote, theme.C.accent); end
    local showAll = get(k, 'show_all') == true;
    local gap = 8 * s;
    local bw = math.floor(math.min(140 * s, (ctx.cw - gap) / 2));
    local slots = keys.SLOTS or 1;
    for _, group in ipairs(keys.GROUPS) do
        heading(ctx, group);
        W.textCentre(dl, ctx.cx + bw / 2, ctx.y, 'Primary', theme.C.dim, 12);
        if slots > 1 then W.textCentre(dl, ctx.cx + bw + gap + bw / 2, ctx.y, 'Secondary', theme.C.dim, 12); end
        ctx.y = ctx.y + 18 * s;
        for _, a in ipairs(keys.ACTIONS) do
            if a.group == group and keys.listed(a, showAll) then
                local native = a.native and a.native[1];
                local extra;
                if a.id == 'confirm' then
                    local okN, n = pcall(require('modules.ui.confirmask').note);
                    extra = okN and n or nil;
                elseif a.chat then
                    if not keys.isOwn(a) then extra = 'with XIHQ' .. "'" .. 's chat on'; end
                elseif a.own == 'dynamic' and keys.isOwn(a) then
                    extra = a.id == 'menu' and 'opens the System menu' or 'next enemy, Shift: back';
                elseif native and keys.keyFor(a.id) ~= native and keys.keyFor(a.id, 2) ~= native then
                    extra = ('game: %s%s'):format(a.shift and 'Shift+' or '', dik.name(native));
                end
                local held = keys.movementHeld(a.id);   -- movement mode off on this server: the game's key
                if held then extra = 'movement mode off'; end
                -- the note beside the label when it fits; else in the label's tooltip
                local fits = extra and ctx.x + 28 * s + W.measure(a.label, 14) + W.measure(extra, 12) <= ctx.cx - 10 * s;
                local y = label(ctx, a.label, (extra and not fits) and extra or nil);
                if fits then W.textRight(dl, ctx.cx - 10 * s, y + 9 * s, extra, theme.C.dim, 12); end
                for slot = 1, slots do
                    imgui.SetCursorScreenPos({ ctx.cx + (slot - 1) * (bw + gap), y + 3 * s });
                    local busy = keys.capturing == a.id and (keys.captureSlot or 1) == slot;
                    if busy then keys.captureShown(); end   -- (a pick not drawn is dropped: keys.captureStale)
                    local key = keys.keyFor(a.id, slot);
                    local text = busy and 'Press a key...' or (key ~= 0 and dik.name(key) or '-');
                    if W.button(('##xckey_%s%s'):format(a.id, slot == 1 and '' or '_2'), text, bw, 28 * s, held) then
                        keys.startCapture(a.id, slot);
                    end
                    if not held then
                        W.padOffer(0, 'Change');
                        if key ~= 0 and not busy then
                            W.padOffer(1, 'Clear');
                            if imgui.IsItemClicked(1) then keys.assign(a.id, 0, slot); end
                        end
                    end
                end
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

---The hotbars' table: Show, Paging, Pet, then the layouts.
function C.hotbarTable(ctx)
    local hb = require('modules.ui.hotbars');
    local wm = require('modules.ui.wm');
    local pets = require('modules.ui.pethotbar');
    local s = theme.s;
    local dl = ctx.dl;
    note(ctx, 'Paging: arrows to flip through the hotbar sets.');
    local showX = ctx.x + 130 * s;
    local pageX = showX + 62 * s;
    local petX = pageX + 70 * s;   -- Pet: the bar follows your pet (modules/ui/pethotbar.lua)
    local col0 = petX + 56 * s;
    local colW = math.min(64 * s, (ctx.x + ctx.w - col0) / #hb.LAYOUTS);
    local y = ctx.y;
    W.textCentre(dl, showX + 8 * s, y + 4 * s, 'Show', theme.C.dim, 13);
    W.textCentre(dl, pageX + 8 * s, y + 4 * s, 'Paging', theme.C.dim, 13);
    W.textCentre(dl, petX + 8 * s, y + 4 * s, 'Pet', theme.C.dim, 13);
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
end

---The set showing now, and another's to copy (per job).
function C.hotbarSets(ctx)
    local hb = require('modules.ui.hotbars');
    if ctx.off then return; end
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

function C.petBars(ctx)
    local hb = require('modules.ui.hotbars');
    local wm = require('modules.ui.wm');
    local pets = require('modules.ui.pethotbar');
    note(ctx, 'Bars marked Pet (Hotbars page) follow your pet: each pet keeps its own.');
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
            local cur2 = ml.through(petJob, what);
            local m = cur2 and game.macro(cur2);
            local items = { { key = 'none', label = 'None', pin = true } };
            for _, mm in ipairs(game.macroList()) do
                local okB, bad = pcall(ml.blocking, mm.text, mm.id);
                items[#items + 1] = { key = mm.id, label = mm.name, note = (okB and bad) and "won't run" or nil };
            end
            searchChoice(ctx, id, text, help, m and ((m.name ~= '' and m.name) or ('Macro ' .. cur2)) or 'None', items,
                m and cur2 or 'none', function (k) ml.setThrough(petJob, what, k ~= 'none' and k or nil); end);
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
end

function C.lookStatus(ctx)
    if theme.imported then
        note(ctx, 'Imported from your XIV client.', { 0.55, 0.85, 0.45 });
    else
        note(ctx, 'Not imported.', theme.C.orange);
    end
end

function C.themePicker(ctx) M.themeRows(ctx, M.ctx.settings.ui); end
function C.myThemes(ctx) M.myThemeRows(ctx, M.ctx.settings.ui); end

---Importing XIV's look from your own XIV client, and where it is.
function C.xivImport(ctx)
    local s = theme.s;
    local u = M.ctx.settings.ui;
    local imp = require('modules.ui.xivimport');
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

-- ---------------------------------------------------------------- choosing a page

local function pageIndex(id)
    for n, p in ipairs(M.PAGES) do if p.id == id then return n; end end
    return nil;
end

---Goes to a page by id (from search, or the list).
function M.go(id)
    local n = pageIndex(id);
    if n then V.page, V.colour, V.cat = n, nil, M.PAGES[n].cat; end
end

---Opens at a page (its id, its name, 'Category/Page', or an old name such as 'Keybind'), or where it was.
function M.show(wm, page)
    if page then
        local id = reg.find(page);
        if id then M.go(id); V.find[1] = ''; end
    end
    wm.open(M.def.id);
end

---The next or previous page (dir 1 or -1) of those shown, across categories (a pad's shoulder buttons).
function M.step(dir)
    local pages = reg.visible(env());
    if #pages == 0 then return; end
    local cur, at = M.current(), 1;
    for n, p in ipairs(pages) do if p.id == cur.id then at = n; end end
    at = (at - 1 + (dir < 0 and -1 or 1)) % #pages + 1;
    V.find[1] = '';
    M.go(pages[at].id);
end

---The page shown now (its registry entry).
function M.current() return M.PAGES[V.page] or M.PAGES[1]; end

---Whether a page has anything "Reset this page" would put back.
local function resettable(pageId)
    for _, e in ipairs(reg.on(pageId)) do
        if e.reset ~= false and (type(e.reset) == 'function'
            or (e.default ~= nil and (e.kind == 'toggle' or e.kind == 'slider' or e.kind == 'choice'))) then
            return true;
        end
    end
    return false;
end
M.resettable = resettable;

-- ---------------------------------------------------------------- the window

local NAV_ROW = 28;

-- The list on the left: each category; the chosen one's pages under it.
local function drawNav(x, y, w, h, pages, cats, searching)
    local s = theme.s;
    imgui.SetCursorScreenPos({ x, y });
    if imgui.BeginChild('##xcnav', { w, h }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local dl = imgui.GetWindowDrawList();
        local lx, cy = imgui.GetCursorScreenPos();
        local cur = M.current();
        local open = V.cat or cur.cat;
        local function row(id, text, x0, chosen, bold, mark)
            imgui.SetCursorScreenPos({ x0, cy });
            local rw = lx + w - x0 - 8 * s;
            if V.padInto == id then   -- (the pad went in: this row takes it)
                V.padInto = nil;
                local nav = package.loaded['modules.pad.nav'];
                if nav and nav.here then nav.focusTo = id; end
            end
            local _, _, hover = W.hit(id, rw, NAV_ROW * s);
            local viaPad = W.padClicked(0);
            local okF, focused = pcall(imgui.IsItemFocused);   -- a pad has no hover: its focus shows the same
            hover = hover or (okF and focused == true);
            if chosen then
                if not theme.piece(dl, theme.P.rowSelect, x0, cy, x0 + rw, cy + NAV_ROW * s) then
                    dl:AddRectFilled({ x0, cy }, { x0 + rw, cy + NAV_ROW * s }, theme.u32(theme.C.select), 4 * s);
                end
            elseif hover then
                if not theme.piece(dl, theme.P.rowHover, x0, cy, x0 + rw, cy + NAV_ROW * s) then
                    dl:AddRectFilled({ x0, cy }, { x0 + rw, cy + NAV_ROW * s }, theme.u32(theme.C.hover), 4 * s);
                end
            end
            W.text(dl, x0 + 10 * s, cy + 5 * s, text, chosen and theme.C.title or (bold and theme.C.head or theme.C.text), 15);
            if mark then dl:AddCircleFilled({ x0 + rw - 12 * s, cy + NAV_ROW * s / 2 }, 4 * s, theme.u32(theme.C.good)); end
            local clicked = imgui.IsItemClicked(0);
            cy = cy + NAV_ROW * s;
            return clicked, viaPad and clicked;
        end
        for _, c in ipairs(cats) do
            local mine = {};
            for _, p in ipairs(pages) do if p.cat == c.id then mine[#mine + 1] = p; end end
            local single = #mine == 1;
            local marked = false;
            for _, p in ipairs(mine) do if p.mark and p.mark() then marked = true; end end
            W.navScope = 'xc_cat';   -- (levels: the list, the page; the D-pad stays in one; B leaves it)
            local hit, byPad = row('##xcc_' .. c.id, c.name, lx, not searching and single and cur.id == mine[1].id, not single, marked);
            if hit then
                V.find[1] = '';
                if byPad then   -- the pad goes in: to its first page, or (one page) that page's first setting
                    M.go(mine[1].id);
                    if single then V.padIntoPage = true; else V.padInto = '##xcp_' .. mine[1].id; end
                elseif not single and open == c.id and cur.cat == c.id then V.cat = '';   -- folded
                else M.go(mine[1].id); end
            end
            if not single and open == c.id then
                for _, p in ipairs(mine) do
                    W.navScope = 'xc_cat';   -- (one list with its category: up / down walk through them in order)
                    local hitP, byPadP = row('##xcp_' .. p.id, p.name, lx + 14 * s, not searching and cur.id == p.id, false, p.mark and p.mark());
                    if hitP then
                        V.find[1] = '';
                        M.go(p.id);
                        if byPadP then V.padIntoPage = true; end
                    end
                end
            end
        end
        W.navScope = nil;
        W.reach(lx, cy);
        imgui.Dummy({ 1, 1 });
    end
    W.navScope = nil;
    imgui.EndChild();
end

-- The search's results: each match drawn as its row, under its page's name; a part too big to show, a Go button.
local function drawFound(ctx, ev)
    local s = theme.s;
    local found = reg.search(V.find[1], ev);
    if #found == 0 then
        note(ctx, 'Nothing found.');
        return;
    end
    local pageNow;
    for _, e in ipairs(found) do
        local p = reg.page(e.page);
        if e.page ~= pageNow then
            pageNow = e.page;
            local c = reg.category(p.cat);
            heading(ctx, (c and c.name ~= p.name) and (c.name .. ' > ' .. p.name) or p.name);
        end
        if e.kind == 'custom' then
            action(ctx, '##xcgo_' .. (e.label or e.page):gsub('[^%w]', '_'), e.label or p.name, nil, 'Go to page',
                function () V.find[1] = ''; M.go(e.page); end);
        else
            local ok, err = pcall(M.row, ctx, e, ev);
            if not ok then
                M.rowError = (e.key or e.label or '?') .. ': ' .. tostring(err);
                W.text(ctx.dl, ctx.x, ctx.y, tostring(err), theme.C.bad, 13);
                ctx.y = ctx.y + 24 * s;
            end
        end
    end
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y = win.x, win.y + 6 * s;
    local h = win.y + win.h - y - 4 * s;
    local lw = 210 * s;
    local ev = env();
    local pages, cats = reg.visible(ev);
    -- the page shown must be one that's there
    local cur = M.current();
    local here = false;
    for _, p in ipairs(pages) do if p.id == cur.id then here = true; end end
    if not here and pages[1] then M.go(pages[1].id); cur = M.current(); end

    -- the input mode's switch (as XIV's, atop the list: a level of the categories'), then search
    W.navScope = 'xc_cat';
    local mh = require('modules.ui.modeswitch').draw(x, y, lw - 8 * s);
    W.navScope = nil;
    local fy = y + mh + 8 * s;
    imgui.SetCursorScreenPos({ x, fy });
    imgui.PushItemWidth(lw - 8 * s);
    imgui.InputTextWithHint('##xc_find', 'Search settings', V.find, 48);
    imgui.PopItemWidth();
    local searching = (reg.plain(V.find[1]):gsub('%s', '')) ~= '';
    local navY = fy + 34 * s;
    drawNav(x, navY, lw, y + h - navY, pages, cats, searching);
    -- the page picked in the list this frame (A or a click) is the one drawn now: its first setting takes the pad
    -- (the page before, drawn, gave the pad an element gone next frame: the D-pad then went to the window's top)
    cur = M.current();

    local px = x + lw + 12 * s;
    local pw = x + win.w - px;
    panel(dl, px, y, px + pw, y + h);
    -- the page's name, and Reset this page
    local titleH = 38 * s;
    local title = 'Search';
    if not searching then
        local cat = reg.category(cur.cat);
        title = (cat and cat.name ~= cur.name) and (cat.name .. ' > ' .. cur.name) or cur.name;
    end
    local tx = px + 14 * s;
    local badges = not searching and W.padBadges();   -- (gamepad mode: LB / RB step the pages, either side of the name)
    local live = badges and imgui.IsWindowFocused(ImGuiFocusedFlags_RootAndChildWindows);
    if badges then tx = tx + W.padBadge(dl, tx, y + 19 * s, 'l1', live) + 8 * s; end
    W.text(dl, tx, y + 9 * s, title, theme.C.title, 17);
    if badges then W.padBadge(dl, tx + W.measure(title, 17) + 8 * s, y + 19 * s, 'r1', live); end
    if not searching and resettable(cur.id) then
        local bw = 150 * s;
        imgui.SetCursorScreenPos({ px + pw - bw - 10 * s, y + 6 * s });
        W.navScope = 'xc_head';   -- (a level of its own: the page's D-pad never goes up to it)
        local reset = W.button('##xc_resetpage', 'Reset this page', bw, 26 * s);
        W.navScope = nil;
        if reset then
            local id, name = cur.id, cur.name;
            W.openMenu('Reset ' .. name .. ' to its defaults?', {
                { 'Reset', function () reg.reset(id, env()); V.xivDir, V.themeName = nil, nil; saveNow(); end },
                { 'Cancel', function () end } });
        end
    end
    imgui.SetCursorScreenPos({ px + 8 * s, y + titleH });
    if V.padIntoPage then V.padIntoPage = nil; W.focusFirst = true; end   -- (the page's first setting takes the pad)
    W.navScope = 'xc_page';
    if imgui.BeginChild('##xcpage', { pw - 16 * s, h - titleH - 8 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local cdl = imgui.GetWindowDrawList();
        local lx, ly = imgui.GetCursorScreenPos();
        local w = pw - 30 * s;
        local ctx = { dl = cdl, x = lx, y = ly, w = w, cx = lx + w * 0.52, cw = w * 0.48 - 8 * s };
        if not M.ctx or not M.ctx.settings then
            note(ctx, "XIHQ's settings aren't loaded.");
        elseif searching then
            drawFound(ctx, ev);
        else
            M.drawPage(ctx, cur.id, ev);
        end
        W.reach(lx, ctx.y);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    W.navScope = nil;
    W.focusFirst = nil;   -- (a page with nothing for the pad: the window's top never takes it next frame)
    -- sliders save once let go
    if V.dirty and not imgui.IsMouseDown(0) then V.dirty = false; saveNow(); end
end

---B with the pad: from a setting to its page in the list, from a page to its category; from there the window
---closes (false: B's own). focused: the pad's element's id.
function M.padBack(focused)
    if not focused then
        local nav = package.loaded['modules.pad.nav'];
        local f = nav and nav.focusRect;
        -- (only the hand drawn last frame: one left from before, this window not drawn with the pad, isn't B's)
        if not (f and (f.frame == nav.frameNo or f.frame == (nav.frameNo or 0) - 1)) then return false; end
        focused = f.id;
    end
    if type(focused) ~= 'string' then return false; end
    local cur = M.current();
    if focused:match('^##xcc_') then return false; end
    local nav = package.loaded['modules.pad.nav'];
    local to;
    if focused:match('^##xcp_') then to = '##xcc_' .. tostring(cur.cat);
    else
        local n = 0;
        for _, p in ipairs(M.PAGES) do if p.cat == cur.cat then n = n + 1; end end
        to = n > 1 and ('##xcp_' .. cur.id) or ('##xcc_' .. tostring(cur.cat));
    end
    if nav then nav.focusTo = to; end
    return true;
end

M.def = { id = 'xihqconfig', title = 'XIHQ Configuration', w = 900, h = 660, x = 0.24, y = 0.12, draw = draw,
          padBack = function () return M.padBack(); end };

return M;
