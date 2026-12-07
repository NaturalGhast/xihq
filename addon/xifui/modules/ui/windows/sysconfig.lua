--[[
* xifui - System Configuration, in FFXIV's manner: the game's own settings (its Config menu's) on pages
* down the left, each with its control on the right. Changes go through the game's own setter
* (modules/ui/gameconfig.lua), so the game acts on them at once and keeps them as if set in its menu.
*
* Only settings whose meaning is known are here. Key assignment is xifui's (Keys in xifui's settings), and
* the log window settings don't matter while xifui's chat replaces the game's.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local gc    = require('modules.ui.gameconfig');

local M = { openSettings = nil };

local V = { page = 1, colour = nil };
M.V = V;

local ROW = 34;

-- the game's setting, and xifui's own that is the same one (chat colours, camera inversion: modules/ui/linked)
local linked = require('modules.ui.linked');
local function setGame(id, v)
    gc.set(id, v);
    pcall(linked.fromGameSetting, id, v);
end

-- ---------------------------------------------------------------- controls

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

---An FFXIV slider: a dark track, filled to the value, a knob. Returns the value (changed while dragged).
function M.slider(id, x, y, w, v, lo, hi)
    local s = theme.s;
    local dl = imgui.GetWindowDrawList();
    local h = 22 * s;
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover, down = W.hit(id, w, h);
    if down then
        local mx = imgui.GetMousePos();
        if type(mx) == 'table' then mx = mx.x or mx[1]; end
        local f = math.max(0, math.min(1, ((tonumber(mx) or x) - x) / w));
        v = math.floor(lo + f * (hi - lo) + 0.5);
    end
    local f = (hi > lo) and (v - lo) / (hi - lo) or 0;
    local ty = y + h / 2;
    dl:AddRectFilled({ x, ty - 3 * s }, { x + w, ty + 3 * s }, theme.u32({ 0.04, 0.04, 0.04 }, 0.95), 3 * s);
    dl:AddRectFilled({ x, ty - 3 * s }, { x + w * f, ty + 3 * s }, theme.u32(theme.C.accent, 0.85), 3 * s);
    local kx = x + w * f;
    dl:AddCircleFilled({ kx, ty }, 8 * s, theme.u32((hover or down) and { 0.95, 0.92, 0.85 } or { 0.78, 0.76, 0.72 }), 16);
    dl:AddCircle({ kx, ty }, 8 * s, theme.u32({ 0, 0, 0 }, 0.6), 16, 1 * s);
    return v;
end

local function label(dl, x, y, text, col)
    W.text(dl, x, y + 8 * theme.s, text, col or theme.C.text, 14);
end

-- A row: a label, then a control at cx. kind: 'slider' { lo, hi, fmt }, 'toggle' { on = value meaning on },
-- 'choice' { values, names }.
local function row(ctx, it)
    local s, dl = theme.s, ctx.dl;
    local y = ctx.y;
    local v = gc.get(it.id);
    label(dl, ctx.x + 12 * s, y, it.label, v == nil and theme.C.dim or nil);
    if v == nil then
        W.text(dl, ctx.cx, y + 8 * s, '-', theme.C.dim, 14);
        ctx.y = y + ROW * s;
        return;
    end
    local cx, cw = ctx.cx, ctx.cw;
    if it.kind == 'slider' then
        local lo, hi = it.lo, it.hi;
        local nv = M.slider('##sc' .. it.id, cx, y + 5 * s, cw - 70 * s, v, lo, hi);
        if nv ~= v then setGame(it.id, nv); v = nv; end
        W.textRight(dl, cx + cw, y + 8 * s, it.fmt and it.fmt(v) or tostring(v), theme.C.title, 14, 'number');
    elseif it.kind == 'toggle' then
        imgui.SetCursorScreenPos({ cx, y + 5 * s });
        local on = v == (it.on or 1);
        local now = W.toggle('##sc' .. it.id, on and 'On' or 'Off', on);
        if now ~= on then setGame(it.id, now and (it.on or 1) or (it.off or 0)); end
    elseif it.kind == 'choice' then
        imgui.SetCursorScreenPos({ cx, y + 3 * s });
        local cur = 1;
        for n, val in ipairs(it.values) do if val == v then cur = n; end end
        local pick = W.segmented('##sc' .. it.id, it.names, cur, cw);
        if pick ~= cur then setGame(it.id, it.values[pick]); end
    end
    ctx.y = y + ROW * s;
end

local function heading(ctx, text)
    ctx.y = W.headingAt(ctx.dl, ctx.x, ctx.y + 4 * theme.s, ctx.w, text, 'diamond');
end

local function note(ctx, text)
    local s = theme.s;
    for _, line in ipairs(W.wrap(text, ctx.w - 24 * s, 13)) do
        W.text(ctx.dl, ctx.x + 12 * s, ctx.y + 2 * s, line, theme.C.dim, 13);
        ctx.y = ctx.y + 20 * s;
    end
    ctx.y = ctx.y + 6 * s;
end

-- ---------------------------------------------------------------- pages

local function pct(v) return v .. '%'; end

local function soundPage(ctx)
    heading(ctx, 'Volume');
    row(ctx, { id = 9,  label = 'Sound effects', kind = 'slider', lo = 0, hi = 100, fmt = pct });
    row(ctx, { id = 10, label = 'Music', kind = 'slider', lo = 0, hi = 100, fmt = pct });
    heading(ctx, 'Notifications');
    row(ctx, { id = 72, label = 'Sound for friend list messages', kind = 'toggle', on = 1, off = 0 });
end

local function displayPage(ctx)
    heading(ctx, 'Gamma');
    row(ctx, { id = 55, label = 'Red', kind = 'slider', lo = 0, hi = 100 });
    row(ctx, { id = 56, label = 'Green', kind = 'slider', lo = 0, hi = 100 });
    row(ctx, { id = 57, label = 'Blue', kind = 'slider', lo = 0, hi = 100 });
    heading(ctx, 'World');
    row(ctx, { id = 60, label = 'Characters shown', kind = 'slider', lo = 25, hi = 51,
        fmt = function (v) return v >= 51 and 'All' or tostring(v); end });
    row(ctx, { id = 62, label = 'Draw distance (clipping plane)', kind = 'slider', lo = 0, hi = 25 });
    row(ctx, { id = 59, label = 'Weather effects', kind = 'toggle', on = 1, off = 0 });
    row(ctx, { id = 200, label = 'Blur effect', kind = 'toggle', on = 1, off = 0 });
end

local function cameraPage(ctx)
    heading(ctx, 'Third-person camera');
    row(ctx, { id = 139, label = 'Left / right', kind = 'choice', values = { 0, 1 }, names = { 'Normal', 'Reversed' } });
    row(ctx, { id = 140, label = 'Up / down', kind = 'choice', values = { 0, 1 }, names = { 'Normal', 'Reversed' } });
    heading(ctx, 'First-person camera');
    row(ctx, { id = 141, label = 'Left / right', kind = 'choice', values = { 0, 1 }, names = { 'Normal', 'Reversed' } });
    row(ctx, { id = 142, label = 'Up / down', kind = 'choice', values = { 0, 1 }, names = { 'Normal', 'Reversed' } });
    note(ctx, 'Third-person Left / right and Up / down are xifui\'s mouselook inversion too (one setting). The rest of mouselook: Camera in xifui Configuration.');
end

-- Effects: one bit each (id 146). Who does it, to whom.
M.WHO = { 'You', 'Monsters', 'Party', 'Other players' };
function M.effectBit(from, to) return 1 + (from - 1) * 4 + (to - 1); end

local function effectsPage(ctx)
    local s, dl = theme.s, ctx.dl;
    heading(ctx, 'Hide spell and ability effects');
    note(ctx, 'Ticked: the game leaves those effects out. Rows: who uses it; columns: on whom.');
    if gc.get(146) == nil then label(dl, ctx.x + 12 * s, ctx.y, '-', theme.C.dim); ctx.y = ctx.y + ROW * s; return; end
    local colW = (ctx.w - 170 * s) / 4;
    local gx = ctx.x + 160 * s;
    for c, name in ipairs(M.WHO) do
        W.textCentre(dl, gx + (c - 0.5) * colW, ctx.y, name, theme.C.dim, 12);
    end
    ctx.y = ctx.y + 22 * s;
    for r, who in ipairs(M.WHO) do
        if r % 2 == 0 then dl:AddRectFilled({ ctx.x, ctx.y }, { ctx.x + ctx.w, ctx.y + ROW * s }, theme.u32({ 1, 1, 1 }, 0.03), 3 * s); end
        label(dl, ctx.x + 12 * s, ctx.y, who);
        for c = 1, 4 do
            local b = M.effectBit(r, c);
            local on = gc.bit(146, b) == true;
            local bx = gx + (c - 0.5) * colW - 8 * s;
            imgui.SetCursorScreenPos({ bx - 4 * s, ctx.y + 5 * s });
            local _, _, hover = W.hit('##fx' .. b, 24 * s, 24 * s);
            W.tick(dl, bx, ctx.y + 9 * s, 16 * s, on, hover);
            if imgui.IsItemClicked(0) then gc.setBit(146, b, not on); end
        end
        ctx.y = ctx.y + ROW * s;
    end
    ctx.y = ctx.y + 8 * s;
    for _, it in ipairs({ { 0, 'All effects during battle' }, { 17, 'Screen shaking' } }) do
        label(dl, ctx.x + 12 * s, ctx.y, it[2]);
        local on = gc.bit(146, it[1]) == true;
        imgui.SetCursorScreenPos({ ctx.cx, ctx.y + 5 * s });
        if W.toggle('##fxb' .. it[1], on and 'Hidden' or 'Shown', on) ~= on then gc.setBit(146, it[1], not on); end
        ctx.y = ctx.y + ROW * s;
    end
end

-- Font colours: 0x80RRGGBB, where 0x80 in a channel is full (the game's PS2-style scale; up to 0xFF is brighter).
M.COLOURS = {
    { 'Chat', { { 27, 'Say' }, { 28, 'Shout' }, { 155, 'Yell' }, { 29, 'Tell' }, { 30, 'Party' }, { 31, 'Linkshell' },
        { 179, 'Linkshell 2' }, { 176, 'Unity' }, { 32, 'Emotes' }, { 33, 'Messages' }, { 34, 'NPC conversations' },
        { 203, 'Assist (J)' }, { 204, 'Assist (E)' } } },
    { 'For self', { { 35, 'HP/MP you recover' }, { 36, 'HP/MP you lose' }, { 37, 'Beneficial effects you receive' },
        { 38, 'Detrimental effects you receive' }, { 39, 'Effects you resist' }, { 40, 'Effects you evade' } } },
    { 'For others', { { 41, 'HP/MP others recover' }, { 42, 'HP/MP others lose' }, { 43, 'Beneficial effects others are granted' },
        { 44, 'Detrimental effects others receive' }, { 45, 'Effects others resist' }, { 46, 'Effects others evade' } } },
    { 'System', { { 47, 'Standard battle messages' }, { 48, 'Calls for help' }, { 49, 'Basic system messages' } } },
};

---0x80RRGGBB (int32 too) -> r, g, b (0..255).
function M.rgb(v)
    v = v % 0x100000000;
    return math.floor(v / 0x10000) % 256, math.floor(v / 0x100) % 256, v % 256;
end
function M.pack(r, g, b)
    return 0x80000000 + r * 0x10000 + g * 0x100 + b;
end

local function coloursPage(ctx)
    local s, dl = theme.s, ctx.dl;
    note(ctx, 'The game\'s log colours. The Chat ones, Standard battle messages and Basic system messages are xifui\'s chat colours too (one setting each).');
    for _, g in ipairs(M.COLOURS) do
        heading(ctx, g[1]);
        for _, it in ipairs(g[2]) do
            local id = it[1];
            local v = gc.get(id);
            label(dl, ctx.x + 12 * s, ctx.y, it[2], v == nil and theme.C.dim or nil);
            if v ~= nil then
                local r, gg, b = M.rgb(v);
                local sx = ctx.cx;
                imgui.SetCursorScreenPos({ sx, ctx.y + 5 * s });
                local _, _, hover = W.hit('##col' .. id, 64 * s, 24 * s);
                local function ch(c) return math.min(1, c / 128); end
                dl:AddRectFilled({ sx, ctx.y + 5 * s }, { sx + 64 * s, ctx.y + 29 * s }, theme.u32({ ch(r), ch(gg), ch(b) }), 4 * s);
                dl:AddRect({ sx, ctx.y + 5 * s }, { sx + 64 * s, ctx.y + 29 * s },
                    theme.u32(hover and theme.C.accent or { 1, 1, 1 }, hover and 1 or 0.25), 4 * s, 0, 1 * s);
                W.text(dl, sx + 76 * s, ctx.y + 9 * s, ('%02X %02X %02X'):format(r, gg, b), theme.C.dim, 12, 'number');
                if imgui.IsItemClicked(0) then V.colour = (V.colour ~= id) and id or nil; end
                ctx.y = ctx.y + ROW * s;
                if V.colour == id then
                    -- the open one: a slider a channel, and the game's default
                    local cw = ctx.cw - 70 * s;
                    local chans = { r, gg, b };
                    for k, nm in ipairs({ 'R', 'G', 'B' }) do
                        W.text(dl, ctx.cx - 24 * s, ctx.y + 4 * s, nm, theme.C.dim, 13);
                        chans[k] = M.slider('##col' .. id .. nm, ctx.cx, ctx.y, cw, chans[k], 0, 255);
                        W.textRight(dl, ctx.cx + ctx.cw, ctx.y + 3 * s, tostring(chans[k]), theme.C.title, 13, 'number');
                        ctx.y = ctx.y + 28 * s;
                    end
                    local nv = M.pack(chans[1], chans[2], chans[3]);
                    if nv % 0x100000000 ~= v % 0x100000000 then setGame(id, nv); end
                    local info = gc.info(id);
                    if info then
                        imgui.SetCursorScreenPos({ ctx.cx, ctx.y });
                        if W.button('##cold' .. id, 'Default', 96 * s, 24 * s) then setGame(id, info.def % 0x100000000); end
                        ctx.y = ctx.y + 32 * s;
                    end
                end
            else
                ctx.y = ctx.y + ROW * s;
            end
        end
    end
end

local function otherPage(ctx)
    local s, dl = theme.s, ctx.dl;
    heading(ctx, 'Auto-disconnect');
    local v = gc.get(65);
    label(dl, ctx.x + 12 * s, ctx.y, 'When idle for', v == nil and theme.C.dim or nil);
    if v ~= nil then
        imgui.SetCursorScreenPos({ ctx.cx, ctx.y + 4 * s });
        local d = W.stepper('##sc65', v < 0 and 'Never' or (v .. ' min'), 200 * s);
        if d ~= 0 then
            local nv = v < 0 and (d > 0 and 1 or -1) or v + d;
            if nv < 1 then nv = -1; end
            setGame(65, math.min(60, nv));
        end
    end
    ctx.y = ctx.y + ROW * s + 4 * s;
    heading(ctx, 'Commands');
    row(ctx, { id = 151, label = 'Ignore other players\' pets (/ignorepet)', kind = 'toggle', on = 1, off = 0 });
    row(ctx, { id = 170, label = 'Ignore other players\' trusts (/ignorefaith)', kind = 'toggle', on = 1, off = 0 });
    heading(ctx, 'xifui');
    imgui.SetCursorScreenPos({ ctx.x + 12 * s, ctx.y + 4 * s });
    if W.button('##scxifui', 'Open xifui\'s settings', 200 * s, 28 * s) and M.openSettings then M.openSettings(); end
    ctx.y = ctx.y + 40 * s;
end

M.PAGES = {
    { name = 'Sound', draw = soundPage },
    { name = 'Display', draw = displayPage },
    { name = 'Camera', draw = cameraPage },
    { name = 'Effects', draw = effectsPage },
    { name = 'Font Colours', draw = coloursPage },
    { name = 'Other', draw = otherPage },
};

-- ---------------------------------------------------------------- window

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y = win.x, win.y + 6 * s;
    local h = win.y + win.h - y - 4 * s;
    local lw = 200 * s;

    -- the pages
    local cy = W.headingAt(dl, x, y, lw, 'Game', 'diamond');
    for n, p in ipairs(M.PAGES) do
        imgui.SetCursorScreenPos({ x, cy });
        local _, _, hover = W.hit('##scp' .. n, lw, 30 * s);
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
        if imgui.IsItemClicked(0) then V.page = n; V.colour = nil; end
        cy = cy + 30 * s;
    end

    -- the page
    local px = x + lw + 16 * s;
    local pw = x + win.w - px;
    panel(dl, px, y, px + pw, y + h);
    imgui.SetCursorScreenPos({ px + 8 * s, y + 8 * s });
    if imgui.BeginChild('##scpage', { pw - 16 * s, h - 16 * s }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground) then
        local cdl = imgui.GetWindowDrawList();
        local lx, ly = imgui.GetCursorScreenPos();
        local w = pw - 30 * s;
        local ctx = { dl = cdl, x = lx, y = ly, w = w, cx = lx + w * 0.52, cw = w * 0.48 - 8 * s };
        if not gc.ready() then
            note(ctx, 'The game\'s settings couldn\'t be found (' .. tostring(gc.why) .. '). Its own Config menu still works.');
        else
            local ok, err = pcall(M.PAGES[V.page].draw, ctx);
            if not ok then W.text(cdl, lx, ctx.y, tostring(err), theme.C.bad, 13); ctx.y = ctx.y + 40 * s; end
        end
        W.reach(lx, ctx.y);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    linked.flush(imgui.IsMouseDown(0));
end

M.def = { id = 'sysconfig', title = 'System Configuration', w = 820, h = 600, x = 0.26, y = 0.14, draw = draw };

return M;
