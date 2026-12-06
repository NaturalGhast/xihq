--[[
* xifui - hotbars: rows of slots for actions and items, used by key (bar 1 on 1-0 to start) or click.
* Drag actions (from Actions) and items (from Inventory) onto them; drag one off to take it away, or onto
* another slot to swap. HUD Layout moves and sizes the bar. Recasts count down on the slot.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local dik   = require('modules.keys.dik');

local M = { S = nil, keys = nil, saved = nil };
local SLOTS = 10;
local SIZE, GAP = 46, 5;

local function key(bar, n) return ('b%ds%d'):format(bar, n); end

function M.get(bar, n)
    local t = M.S and M.S.hotbar;
    return t and t[key(bar, n)] or nil;
end

function M.put(bar, n, what)
    M.S.hotbar = M.S.hotbar or {};
    if what then
        M.S.hotbar[key(bar, n)] = { kind = what.kind, id = what.id, name = what.name, text = what.text };
    else
        M.S.hotbar[key(bar, n)] = nil;
    end
    if M.saved then M.saved(); end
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
    W.tip({ { a.name, theme.C.title, 15, true }, { 'Click: use  ·  Drag off: remove', theme.C.dim, 12 } });
end

local function drawBar(bar, win)
    local s = win.s;
    local dl = win.dl;
    local me = game.me();
    for n = 1, SLOTS do
        local x = win.x + (n - 1) * (SIZE + GAP) * s;
        imgui.SetCursorScreenPos({ x, win.y });
        local slot = M.get(bar, n);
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
            local short = (a.kind == 'ma' and me and (a.mp or 0) > me.mp) or (a.kind == 'ws' and me and me.tp < 1000);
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

---The bars as windows (HUD: always up, placed in HUD Layout).
function M.defs()
    local out = {};
    for bar = 1, 2 do
        out[#out + 1] = {
            id = 'hotbar' .. bar, hud = true, w = SLOTS * (SIZE + GAP) - GAP, h = SIZE, x = 0.5, anchorX = 0.5,
            y = bar == 1 and 0.90 or 0.84,
            label = 'Hotbar ' .. bar,
            draw = function (win) drawBar(bar, win); end,
        };
    end
    return out;
end

function M.init(settings, keys, saveFn)
    M.S, M.keys, M.saved = settings, keys, saveFn;
    M.S.hotbar = M.S.hotbar or {};
end

return M;
