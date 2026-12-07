--[[
* xifui - hotbars: slots for actions and items, used by key (bar 1 on 1-0 to start) or click. Drag actions
* (from Actions) and items (from Inventory) onto them; drag one off to take it away, or onto another slot to
* swap. HUD Layout moves and sizes a bar; xifui Configuration's Hotbars page turns bars on and off and lays
* them out (12x1 .. 1x12). What is on them is kept per job (modules/ui/hotbars.lua). Recasts count down on
* the slot.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local dik   = require('modules.keys.dik');
local data  = require('modules.ui.hotbars');

local M = { S = nil, keys = nil, saved = nil, data = data };
local SIZE, GAP = 46, 5;
local NUM_W = 18;   -- the bar's number, left of it (when shown)
M.SIZE, M.GAP, M.NUM_W = SIZE, GAP, NUM_W;

function M.get(bar, n)
    if not M.S then return nil; end
    return data.get(bar, n);
end

function M.put(bar, n, what)
    data.put(bar, n, what);
end

---A bar's size (unscaled), as laid out now.
function M.box(bar)
    local c = data.cols(bar);
    local rows = data.SLOTS / c;
    local left = (M.S and data.opt('numbers', false)) and NUM_W or 0;
    return left + c * (SIZE + GAP) - GAP, rows * (SIZE + GAP) - GAP, left;
end

---Uses what is in a slot (from its key or a click).
function M.use(bar, n)
    local slot = M.get(bar, n);
    if not slot then return false; end
    local a = game.resolve(slot);
    if not a then return false; end
    M.flash = { bar = bar, n = n, at = os.clock() };
    return game.use(a) ~= nil;
end

local function keyLabel(bar, n)
    if not M.keys then return ''; end
    local k = M.keys.keyFor(('hb%d_%d'):format(bar, n));
    if not k or k == 0 then return ''; end
    local name = dik.name(k);
    return #name > 3 and name:sub(1, 3) or name;
end

local function slotTip(a)
    if a.kind == 'item' then
        local r = game.itemRes(a.id);
        require('modules.ui.windows.itemtip').tip(r, { count = game.itemCount(a.id), hint = 'Click: use  ·  Right-click: remove' });
        return;
    end
    require('modules.ui.windows.actiontip').tip(a, 'Click: use  ·  Drag off: remove');
end

local function drawBar(bar, win)
    local s = win.s;
    local dl = win.dl;
    local me = game.me();
    local _, _, left = M.box(bar);
    if left > 0 then
        W.textCentre(dl, win.x + left / 2 * s - 2 * s, win.y + 2 * s, tostring(bar), theme.C.title, 13, true);
    end
    local hideEmpty = data.opt('hide_empty', false) and not W.drag;
    local sc = data.opt('skillchains', true) and require('modules.ui.skillchain') or nil;
    local tgt = sc and sc.target();
    local chainOn = sc and tgt and sc.on(tgt);
    for n = 1, data.SLOTS do
        local col, row = data.place(bar, n);
        local x = win.x + (left + col * (SIZE + GAP)) * s;
        local y = win.y + row * (SIZE + GAP) * s;
        local slot = M.get(bar, n);
        if not (hideEmpty and not slot) then
            imgui.SetCursorScreenPos({ x, y });
            local a = slot and game.resolve(slot);
            local icon = a and a.kind == 'item' and gfx.item(a.id) or nil;
            local hover, _, rclick, _, box = W.slot(('##hb%d_%d'):format(bar, n), SIZE * s, icon, {
                draw = function (d, x0, y0, x1, y1, hov)
                    theme.slot(d, x0, y0, x1, y1, icon, hov);
                    if a and not icon then W.actionGlyph(d, x0, y0, x1, y1, a); end
                end,
            });
            if a then
                if not M.S.lock then
                    W.dragSource({ kind = a.kind, id = a.id, name = a.name, element = a.element, icon = icon, from = { bar, n },
                        onMiss = function () M.put(bar, n, nil); end });
                end
                local recast = game.recast(a);
                local x0, y0, x1, y1 = box[1], box[2], box[3], box[4];
                local short = ((a.kind == 'ma' or a.kind == 'macro') and me and (a.mp or 0) > me.mp)
                    or (a.kind == 'ws' and me and me.tp < 1000) or (a.kind == 'macro' and me and (a.tp or 0) > me.tp);
                if a.kind == 'item' then
                    local c = game.itemCount(a.id);
                    if c == 0 then short = true; end
                    W.textRight(dl, x1 - 3 * s, y1 - 17 * s, tostring(c), theme.C.title, 12, true);
                end
                if short then dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0.1, 0, 0 }, 0.55), 5 * s); end
                if recast > 0 then
                    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.6), 5 * s);
                    W.textCentre(dl, (x0 + x1) / 2, (y0 + y1) / 2 - 9 * s, W.fmtTime(recast), theme.C.title, 15, true);
                end
                local hl = chainOn and sc.forAction(a, tgt);
                if hl then M.highlight(dl, x0, y0, x1, y1, hl, s); end
                if M.flash and M.flash.bar == bar and M.flash.n == n then
                    local t = os.clock() - M.flash.at;
                    if t < 0.25 then dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32(theme.C.accent, 0.4 * (1 - t / 0.25)), 5 * s);
                    else M.flash = nil; end
                end
                if hover and not W.drag then slotTip(a); end
                if imgui.IsItemDeactivated() and hover and not W.drag and not W.lastDropped then M.use(bar, n); end
                if rclick then
                    W.openMenu(a.name, { { 'Use', function () M.use(bar, n); end }, { 'Remove', function () M.put(bar, n, nil); end } });
                end
            end
            local label = keyLabel(bar, n);
            if label ~= '' then W.text(dl, box[1] + 4 * s, box[2] + 2 * s, label, theme.C.title, 12, true); end
            -- something dropped here
            local d = W.dropTarget(box);
            if d then
                if d.from then
                    local other = M.get(bar, n);
                    M.put(bar, n, d);
                    if d.from[1] ~= bar or d.from[2] ~= n then M.put(d.from[1], d.from[2], other); end
                else
                    M.put(bar, n, d);
                end
            end
        end
    end
end

M.SC_COLOUR = { 1.0, 0.78, 0.30 };   -- no element known: gold

---A highlight's colour now: its element's (W.ELEMENT), fading from one to the next when it has two.
function M.highlightColour(hl, t)
    local els = require('modules.ui.skillchain').elements(hl);
    if #els == 0 then return M.SC_COLOUR; end
    if #els == 1 then return W.ELEMENT[els[1]] or M.SC_COLOUR; end
    local period = 0.9;
    local k = math.floor(t / period);
    local f = (t / period) - k;
    f = f * f * (3 - 2 * f);
    local a = W.ELEMENT[els[k % #els + 1]] or M.SC_COLOUR;
    local b = W.ELEMENT[els[(k + 1) % #els + 1]] or M.SC_COLOUR;
    return { a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f, a[3] + (b[3] - a[3]) * f };
end

M.BLOOM = 0.45;   -- seconds the glow blooms for, as the window opens

---How a highlight glows now: { glow (0..1, its reach and brightness), frame (0..1), frac (the window left,
---0..1) }. Before the window opens: a faint frame only. As it opens: a bloom, then the glow recedes with the
---time left, and a soft pulse rides on it.
function M.glowOf(hl, now)
    if not hl.open then return { glow = 0, frame = 0.35, frac = 1 }; end
    local frac = (hl.window and hl.window > 0) and math.max(0, math.min(1, hl.left / hl.window)) or 0;
    local since = hl.since or M.BLOOM;
    local bloom = since < M.BLOOM and (1 - since / M.BLOOM) or 0;
    local pulse = 0.85 + 0.15 * math.sin(now * 7);
    return { glow = math.min(1, (0.25 + 0.75 * frac) * pulse + bloom), frame = 0.55 + 0.45 * frac, frac = frac, bloom = bloom };
end

---A slot that would make a skillchain or a magic burst now: a glow in its element's colour that blooms as
---the window opens and recedes as it runs out, what it makes at its foot, and a line for the time left.
function M.highlight(dl, x0, y0, x1, y1, hl, s)
    local now = os.clock();
    local col = M.highlightColour(hl, now);
    local g = M.glowOf(hl, now);
    if g.glow > 0 then
        -- behind every window (so it can spread past the bar), soft rings outward
        local bg = (imgui.GetBackgroundDrawList and imgui.GetBackgroundDrawList()) or dl;
        local reach = (3 + 11 * g.glow + 6 * (g.bloom or 0)) * s;
        local rings = 6;
        for i = rings, 1, -1 do
            local d = reach * i / rings;
            bg:AddRect({ x0 - d, y0 - d }, { x1 + d, y1 + d }, theme.u32(col, 0.55 * g.glow * (1 - (i - 1) / rings) ^ 1.6),
                (6 + d / s) * s, 0, reach / rings + 1 * s);
        end
    end
    dl:AddRect({ x0 - 1 * s, y0 - 1 * s }, { x1 + 1 * s, y1 + 1 * s }, theme.u32(col, g.frame), 6 * s, 0, 2 * s);
    local label = hl.kind == 'mb' and 'Burst' or (require('modules.ui.skillchain').SHORT[hl.name] or hl.name);
    dl:AddRectFilled({ x0 + 1 * s, y1 - 15 * s }, { x1 - 1 * s, y1 - 1 * s }, theme.u32({ 0, 0, 0 }, 0.72), 4 * s);
    W.textCentre(dl, (x0 + x1) / 2, y1 - 15 * s, label, col, 11, true);
    -- the time left: a line under the label that shortens to nothing
    if hl.open and g.frac > 0 then
        dl:AddRectFilled({ x0 + 3 * s, y1 - 3 * s }, { x0 + 3 * s + (x1 - x0 - 6 * s) * g.frac, y1 - 1.5 * s },
            theme.u32(col, 0.95));
    end
end

---The bars as windows (HUD: always up, placed in HUD Layout).
function M.defs()
    local out = {};
    for bar = 1, data.BARS do
        out[#out + 1] = {
            id = 'hotbar' .. bar, hud = true, w = data.SLOTS * (SIZE + GAP) - GAP, h = SIZE, x = 0.5, anchorX = 0.5,
            y = 0.96 - 0.06 * bar,
            startClosed = not data.DEFAULT_ON[bar],
            label = 'Hotbar ' .. bar,
            width = function () return (M.box(bar)); end,
            height = function () local _, h = M.box(bar); return h; end,
            draw = function (win) drawBar(bar, win); end,
        };
    end
    return out;
end

function M.init(settings, keys, saveFn)
    M.S, M.keys, M.saved = settings, keys, saveFn;
    M.S.hotbar = M.S.hotbar or {};
    data.init(settings, saveFn);
end

return M;
