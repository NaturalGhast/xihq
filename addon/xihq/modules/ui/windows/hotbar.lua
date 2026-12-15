--[[
* XIHQ - hotbars, in FFXIV's look: slots for actions and items, used by key (bar 1 on 1-0 to start) or
* click. Drag actions (from Actions), items (from Inventory) and gear sets (from the Gear Set List) onto them;
* drag one off to take it away, or onto another slot to swap. HUD Layout moves and sizes a bar; XIHQ
* Configuration's Hotbars page turns bars on and off, lays them out (12x1 .. 1x12) and says which page (have
* arrows to step through the hotbar sets). What is on them is kept per job (modules/ui/hotbars.lua).
*
* Drawn with FFXIV's own ActionBar pieces when imported (IconA_Frame: the slot, its frame, the pressed glow,
* the drop marks; IconA_Recast: the recast sweep; ActionBar: the lock), in colours of its own otherwise. A
* bar that pages has a slim chevron pair with the page between at its left; bar 1 has the lock at its right
* end: locked, nothing is dragged off or between slots, but actions and items can still be dropped on from
* their windows. The extras get the same room on both sides, so the slots are what is centred.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local dik   = require('modules.keys.dik');
local data  = require('modules.ui.hotbars');
-- pet bars (modules/ui/pethotbar.lua): hidden with no pet job; Ready charges and maneuvers; greyed with no pet
local function pets() local ok, p = pcall(require, 'modules.ui.pethotbar'); return ok and p or nil; end

local M = { S = nil, keys = nil, saved = nil, data = data, recastTotal = {} };
-- A slot and the gap between, as XIV's at 100% UI / HUD size: its default hotbar 1 (150% UI, 80% HUD, 4K)
-- is ~21% of the screen's width, ~806 px: 672 at 100%, 56 a slot, the icon ~86% of that.
local SIZE, GAP = 48, 7;
local NUM_W = 14;    -- the page column: a slim chevron pair and the page's number, left of the slots
local LOCK_W = 18;   -- bar 1's lock, right of the slots
M.SIZE, M.GAP, M.NUM_W, M.LOCK_W = SIZE, GAP, NUM_W, LOCK_W;

-- FFXIV's pieces: { interface, part list, index }
M.PIECE = {
    empty   = { 'ActionBar', 3, 5 },   -- an empty slot
    frame   = { 'ActionBar', 3, 1 },   -- the glass frame over an action
    pressed = { 'ActionBar', 3, 6 },   -- the glow when used
    drop    = { 'ActionBar', 3, 7 },   -- the dashed mark while something is dragged
    recast  = { 'ActionBar', 4 },      -- 81 frames, dark to clear, clockwise
    unlocked = { 'ActionBar', 6, 2 },
    locked  = { 'ActionBar', 6, 3 },
};
M.MP_COLOUR = { 1.0, 0.55, 0.86 };   -- an MP cost, as FFXIV prints it

function M.get(set, n)
    if not M.S then return nil; end
    return data.get(set, n);
end

function M.put(set, n, what)
    data.put(set, n, what);
end

-- ---------------------------------------------------------------- range
-- A spell or ability whose reach your target is beyond is tinted as one you can't use. The reach is read once
-- per action (Ashita's GetSpellRange / GetAbilityRange, through actiontip.range) and kept; the target's distance
-- and hitbox once per frame. No target, a self-only action, or a reach Ashita can't tell: no tint.

M.reachCache = {};
M.MELEE_WS = 5;   -- a weapon skill reaching less than this is melee: its reach is both bodies', not checked

---An action's reach in yalms (nil: none known, or not checked).
function M.reach(a)
    if a.kind ~= 'ma' and a.kind ~= 'ja' and a.kind ~= 'pet' and a.kind ~= 'ws' then return nil; end
    local key = a.kind .. ':' .. tostring(a.id);
    local v = M.reachCache[key];
    if v == nil then
        local tip = require('modules.ui.windows.actiontip');
        local okR, r = pcall(tip.resource, a);
        local okG, range = false, nil;
        if okR and r then okG, range = pcall(tip.range, a, r); end
        v = (okG and type(range) == 'number' and range > 0) and range or false;
        if v and a.kind == 'ws' and v < M.MELEE_WS then v = false; end
        M.reachCache[key] = v;
    end
    return v or nil;
end

---Your target's distance and hitbox now (nil: no target).
local function hitboxOf(idx) return AshitaCore:GetMemoryManager():GetEntity():GetModelHitboxSize(idx); end
function M.targetSpan()
    local idx = game.targetIndex();
    if not idx or idx == 0 then return nil; end
    local d = game.targetDistance();
    if not d then return nil; end
    local okH, hb = pcall(hitboxOf, idx);
    return d, (okH and tonumber(hb)) or 0;
end

---Whether your target is beyond an action's reach. span: { dist, hitbox } from targetSpan, or nil.
function M.outOfRange(a, dist, hitbox)
    if not dist then return false; end
    local t = a.targets or 0;
    if t ~= 0 and bit.band(t, bit.bnot(game.T_SELF)) == 0 then return false; end   -- self only
    local reach = M.reach(a);
    if not reach then return false; end
    return dist > reach + (hitbox or 0);
end

---Whether a slot takes what is dropped on it: anything but an item that can't be used or worn.
function M.accepts(d)
    if d.kind ~= 'item' or d.from then return true; end
    local r = game.itemRes(d.id);
    return game.usable(r) or game.slotFor(r) ~= nil;
end

---The set a bar shows now.
function M.shown(bar) return data.shown(bar); end

---A bar's size (unscaled), as laid out now; where its slots start (pad); the page column's width (left of
---the slots) and the lock's (right of them). The box has pad on both sides, the larger of the two, so its
---centre is the slots' centre: centred (the default places, HUD Layout's Default), the slots line up.
local boxKeys, boxes = {}, {};
local function packBox(bar)
    local b = boxes[bar];   -- (one table a bar, filled again each frame)
    if not b then b = {}; boxes[bar] = b; end
    b[1], b[2], b[3], b[4], b[5], b[6] = M.boxNow(bar);
    return b;
end
---A bar's box: width, height, pad, left, right, top (M.boxNow). Kept for the frame while XIHQ draws: each bar's
---width, height, clicks and slots asked for it, each time through its options and its pet strip.
function M.box(bar)
    if not game.memo then return M.boxNow(bar); end
    local k = boxKeys[bar];
    if not k then k = 'hotbarBox' .. tostring(bar); boxKeys[bar] = k; end
    local b = game.frameKept(k, packBox, bar);
    return b[1], b[2], b[3], b[4], b[5], b[6];
end

function M.boxNow(bar)
    local c = data.cols(bar);
    local rows = data.SLOTS / c;
    local pt = pets();
    local left = (M.S and (data.cycles(bar) or data.opt('numbers', false) or (pt and pt.isPetBar(bar)))) and NUM_W or 0;
    local right = (bar == 1) and LOCK_W or 0;
    local pad = math.max(left, right);
    -- the bar the pet buttons sit above: the shared pet commands above its slots (windows/petstrip.lua)
    local top = (pt and M.S) and require('modules.ui.windows.petstrip').height(bar, c * (SIZE + GAP) - GAP) or 0;
    return pad * 2 + c * (SIZE + GAP) - GAP, rows * (SIZE + GAP) - GAP + top, pad, left, right, top;
end

---Uses what is in a bar's slot (its key or a click): the slot of the set the bar shows.
function M.use(bar, n)
    return M.useSet(M.shown(bar), n);
end

function M.useSet(set, n)
    local slot = M.get(set, n);
    if not slot then return false; end
    local a = game.resolve(slot);
    if not a then return false; end
    M.flash = { set = set, n = n, at = os.clock() };
    return game.use(a) ~= nil;
end

function M.locked() return M.S and rawget(M.S, 'lock') == true; end

-- A slot's control id ('hb1_3') and its ImGui id ('##hb1_3'), made once; a key's short name by its number.
local CONTROL_ID, ITEM_ID, SHORT = {}, {}, {};
local function slotIds(bar, n)
    local c = CONTROL_ID[bar];
    if not c then c, ITEM_ID[bar] = {}, {}; CONTROL_ID[bar] = c; end
    local id = c[n];
    if not id then
        id = ('hb%d_%d'):format(bar, n);
        c[n], ITEM_ID[bar][n] = id, '##' .. id;
    end
    return id, ITEM_ID[bar][n];
end
M.slotIds = slotIds;

local function keyLabel(bar, n)
    if not M.keys then return ''; end
    local k = (M.keys.keyShown or M.keys.keyFor)((slotIds(bar, n)));
    if not k then return dik.short(k); end
    local t = SHORT[k];
    if not t then t = dik.short(k); SHORT[k] = t; end   -- FFXIV's: '1', 'c1' (Ctrl), 'a1' (Alt), 's1' (Shift)
    return t;
end

-- A macro's slot: Ctrl+click opens it in the editor (windows/macroedit), as does Edit macro on its menu.

---What a slot's tooltip says to do with it.
function M.hint(a, locked)
    local edit = (a and a.kind == 'macro') and '  ·  Ctrl+click: edit' or '';
    return (locked and 'Click: use' .. edit .. '  ·  Hotbars locked') or ('Click: use' .. edit .. '  ·  Drag off: remove');
end

---A click on a macro's slot with Ctrl held: its editor opens (or comes to the front). True when it did.
function M.editClick(a, ctrl)
    if not a or a.kind ~= 'macro' or not game.macro(a.id) then return false; end
    if ctrl == nil then
        local ok, io = pcall(imgui.GetIO);
        ctrl = ok and io and io.KeyCtrl == true;
    end
    if not ctrl then return false; end
    require('modules.ui.windows.macroedit').edit(a.id);
    return true;
end

---A slot's right-click menu: Use, Edit macro (a macro), Remove (unlocked). use / remove: what they do.
function M.slotItems(a, locked, use, remove)
    local items = { { 'Use', use } };
    if a.kind == 'macro' and game.macro(a.id) then
        items[#items + 1] = { 'Edit macro', function () require('modules.ui.windows.macroedit').edit(a.id); end };
    end
    if not locked then items[#items + 1] = { 'Remove', remove }; end
    return items;
end

local function slotTip(a)
    local hint = M.hint(a, M.locked());
    if a.kind == 'item' then
        local r = game.itemRes(a.id);
        require('modules.ui.windows.itemtip').tip(r, { count = game.itemCount(a.id), hint = hint });
        return;
    end
    if a.kind == 'gs' then
        local lines = { { a.gone and ('Gear Set %s'):format(tostring(a.id)) or a.name, theme.C.title, 15 } };
        if a.gone then
            lines[#lines + 1] = { 'Empty set', theme.C.bad, 13 };
        else
            lines[#lines + 1] = { ('Gear Set %s'):format(tostring(a.id)), theme.C.dim, 13 };
            local miss = require('modules.ui.windows.gearsets').missing(tonumber(a.id));
            if #miss > 0 then lines[#lines + 1] = { 'Missing: ' .. table.concat(miss, ', '), theme.C.bad, 13 }; end
        end
        lines[#lines + 1] = { (hint:gsub('use', 'equip', 1)), theme.C.dim, 12 };
        W.tip(lines);
        return;
    end
    require('modules.ui.windows.actiontip').tip(a, hint);
end

---How far through its recast an action is (0 just used .. 1 ready), from the longest wait seen for it.
function M.recastDone(a, left)
    local key = tostring(a.kind) .. ':' .. tostring(a.id);
    if left <= 0 then M.recastTotal[key] = nil; return 1; end
    local own = (a.kind == 'ma' and a.recastDelay) or 0;
    if a.kind == 'item' then   -- gear with a timer: the whole wait of the one counting (its reuse, or after putting it on)
        local ok, _, t = pcall(function () return require('modules.ui.itemrecast').left(a.id); end);
        own = (ok and t) or 0;
    end
    local total = math.max(M.recastTotal[key] or 0, left, own);
    M.recastTotal[key] = total;
    return 1 - left / total;
end

---A gear set's picture (resolved): a picture of your own, else its item's icon; nil for its job / a glyph.
function M.gsIcon(a)
    if a.pic then
        local t = require('modules.ui.icons').load(a.pic);
        if t then return t; end
    end
    return a.icon and gfx.item(a.icon) or nil;
end

---A gear set's number in a slot's lower right, on a dark tab so it reads over any icon.
function M.gsNumber(dl, x1, y1, n, s)
    local txt = tostring(n);
    local tw = W.measure(txt, 13, true);
    local r, b = x1 - 4 * s, y1 - 4 * s;
    dl:AddRectFilled({ r - tw - 6 * s, b - 16 * s }, { r, b }, theme.u32({ 0, 0, 0 }, 0.72), 3 * s);
    W.textRight(dl, r - 3 * s, b - 16 * s, txt, theme.C.title, 13, true, false);
end

-- A slot's boxes, kept (ImGui copies the points), and its colours, made once.
local RA, RB = { 0, 0 }, { 0, 0 };
local CTX = {};   -- M.slotFrame's
---Notes a box that takes clicks in a bar's hits (its tables kept from frame to frame).
local function addHit(t, x0, y0, x1, y1)
    local n = (t.n or #t) + 1;
    t.n = n;
    local r = t[n];
    if not r then r = {}; t[n] = r; end
    r[1], r[2], r[3], r[4] = x0, y0, x1, y1;
end
local function slotRect(x0, y0, x1, y1)
    RA[1], RA[2], RB[1], RB[2] = x0, y0, x1, y1;
    return RA, RB;
end
local UV0, UV1 = { 0, 0 }, { 1, 1 };
local SLOT_BG, WHITE3, FRAME_C = { 0.05, 0.06, 0.08 }, { 1, 1, 1 }, { 0.85, 0.85, 0.9 };
local BLACK3, NONE_C, SHORT_C = { 0, 0, 0 }, { 0.08, 0.08, 0.08 }, { 0.12, 0, 0 };
M.slotRect = slotRect;

-- An empty slot, or the face of an action (its icon or glyph, FFXIV's frame over it).
local function face(d, x0, y0, x1, y1, a, icon, hover)
    local s = theme.s;
    local inset = (x1 - x0) * 0.085;
    if not theme.piece(d, M.PIECE.empty, x0, y0, x1, y1) then
        local p, q = slotRect(x0, y0, x1, y1);
        d:AddRectFilled(p, q, theme.u32(SLOT_BG, 0.55), 6 * s);
        d:AddRect(p, q, theme.u32(WHITE3, 0.12), 6 * s, 0, 1 * s);
    end
    if not a then
        if hover then local p, q = slotRect(x0, y0, x1, y1); d:AddRectFilled(p, q, theme.u32(WHITE3, 0.06), 6 * s); end
        return;
    end
    if icon then
        local p, q = slotRect(x0 + inset, y0 + inset, x1 - inset, y1 - inset);
        d:AddImage(icon.ptr, p, q, UV0, UV1, theme.white());
    elseif a.kind == 'gs' and a.iconJob then   -- a gear set shown by its job
        require('modules.ui.windows.hud').jobIcon(d, x0 + inset, y0 + inset, (x1 - x0) - 2 * inset, a.iconJob, s);
    else
        W.actionGlyph(d, x0 + inset * 0.6, y0 + inset * 0.6, x1 - inset * 0.6, y1 - inset * 0.6, a);
    end
    if not theme.piece(d, M.PIECE.frame, x0, y0, x1, y1) then
        local p, q = slotRect(x0 + 1 * s, y0 + 1 * s, x1 - 1 * s, y1 - 1 * s);
        d:AddRect(p, q, theme.u32(FRAME_C, 0.55), 6 * s, 0, 1.5 * s);
    end
    if hover then
        local p, q = slotRect(x0 + inset, y0 + inset, x1 - inset, y1 - inset);
        d:AddRectFilled(p, q, theme.u32(WHITE3, 0.12), 4 * s);
    end
end

-- The recast: FFXIV's sweep (dark, clearing clockwise) and the seconds left.
local function recastOver(dl, x0, y0, x1, y1, a, left, s, size)
    local done = M.recastDone(a, left);
    local k = math.max(1, math.min(81, 1 + math.floor(done * 80)));
    if not theme.piece(dl, M.PIECE.recast, x0, y0, x1, y1, nil, k) then
        local p, q = slotRect(x0, y0, x1, y1);
        dl:AddRectFilled(p, q, theme.u32(BLACK3, 0.6), 6 * s);
    end
    size = size or 17;
    W.textCentre(dl, (x0 + x1) / 2, (y0 + y1) / 2 - size * 0.6 * s, W.fmtTime(left), theme.C.title, size, true, true);
end
M.face, M.recastOver = face, recastOver;   -- the pet buttons' (windows/petstrip.lua)

-- The extras: (paging) a slim chevron pair with the page shown between, or (numbers) the page alone, just
-- left of the slots; bar 1's lock just right of them, centred on the bar's height.
local ARROW_IDS = {};
local LA, LB, LC = { 0, 0 }, { 0, 0 }, { 0, 0 };
local function arrow(bar, dl, s, cx, left, id, y, up, dir)
    local aw, ah = 9 * s, 4 * s;
    imgui.SetCursorScreenPos((slotRect(cx - left / 2 * s, y - 4 * s, 0, 0)));
    local _, _, hover = W.hit(id, left * s, ah + 8 * s);
    local c = hover and 0xFFFFFFFF or 0x9CFFFFFF;
    local tip, base = up and y or y + ah, up and y + ah or y;
    local th = (hover and 1.6 or 1.2) * s;
    LA[1], LA[2], LB[1], LB[2], LC[1], LC[2] = cx - aw / 2, base, cx, tip, cx + aw / 2, base;
    dl:AddLine(LA, LB, c, th);
    dl:AddLine(LB, LC, c, th);
    if hover and not W.drag then W.tip({ { up and 'Next hotbar page' or 'Previous hotbar page', theme.C.title, 13 } }); end
    if imgui.IsItemClicked(0) then data.step(bar, dir); end
end
local function side(bar, win, h)
    local s, dl = win.s, win.dl;
    local w, _, pad, left, right = M.box(bar);
    if right > 0 then
        local lw, lh = 12 * s, 15 * s;
        local lx = win.x + (w - pad + 3) * s;
        local ly = win.y + h / 2 - lh / 2;
        imgui.SetCursorScreenPos((slotRect(lx - 2 * s, ly - 3 * s, 0, 0)));
        M.hit(bar, lx - 2 * s, ly - 3 * s, lx + lw + 2 * s, ly + lh + 3 * s);
        local _, _, hover = W.hit('##hblock', lw + 4 * s, lh + 6 * s);
        local on = M.locked();
        local col = hover and 0xFFFFFFFF or 0xB4FFFFFF;
        if not theme.piece(dl, on and M.PIECE.locked or M.PIECE.unlocked, lx, ly, lx + lw, ly + lh, col) then
            local c = theme.u32(hover and theme.C.title or theme.C.dim);
            local p, q = slotRect(lx, ly + 6 * s, lx + lw, ly + lh);
            dl:AddRectFilled(p, q, c, 2 * s);
            dl:AddCircle((slotRect(lx + lw / 2, ly + 5 * s, 0, 0)), 3.5 * s, c, 12, 1.5 * s);
        end
        if hover and not W.drag then
            W.tip({ { on and 'Hotbars locked' or 'Hotbars unlocked', theme.C.title, 14 },
                { on and 'Locked. Click to unlock.'
                    or 'Click to lock.', theme.C.dim, 12 } });
        end
        if imgui.IsItemClicked(0) then
            M.S.lock = not on;
            if M.saved then M.saved(); end
        end
    end
    if left == 0 then return; end
    M.hit(bar, win.x + (pad - left) * s, win.y, win.x + pad * s, win.y + h);   -- the page and its arrows
    local pages = data.cycles(bar);
    local cx = win.x + (pad - left / 2 - 1) * s;
    local cy = win.y + h / 2;
    local shown = M.shown(bar);
    W.textCentre(dl, cx, cy - 7 * s, type(shown) == 'string' and 'P' or tostring(shown), theme.C.title, 12, true, true);
    if not pages then return; end
    -- thin chevrons, as FFXIV's: an open caret above the number and one below
    local ah = 4 * s;
    local ids = ARROW_IDS[bar];
    if not ids then ids = { '##hbup' .. bar, '##hbdn' .. bar }; ARROW_IDS[bar] = ids; end
    arrow(bar, dl, s, cx, left, ids[1], cy - 14 * s - ah, true, 1);
    arrow(bar, dl, s, cx, left, ids[2], cy + 10 * s, false, -1);
end

local function drawBar(bar, win)
    local hits = M.hits[bar];
    if not hits then hits = {}; M.hits[bar] = hits; end
    hits.s, hits.n = win.s, 0;
    local pt = pets();
    if pt and pt.hidden(bar) then return; end
    local s = win.s;
    local dl = win.dl;
    local w, h, left, _, _, top = M.box(bar);   -- left: where the slots start (the pad); top: the pet buttons
    if top > 0 then
        require('modules.ui.windows.petstrip').draw(bar, win, left, w - left * 2, M);
        win = { x = win.x, y = win.y + top * s, w = win.w, h = win.h, s = s, dl = dl };
    end
    side(bar, win, (h - top) * s);
    local set = M.shown(bar);
    local ctx = M.slotFrame(s, dl);
    ctx.hideEmpty = data.hideEmpty(W.drag, W.dropped);
    ctx.hits = M.hits[bar];
    ctx.windowDl = true;   -- (win.dl is the bar window's own: W.slot needn't ask ImGui for it again, each slot)
    for n = 1, data.SLOTS do
        local col, row = data.place(bar, n);
        local x = win.x + (left + col * (SIZE + GAP)) * s;
        local y = win.y + row * (SIZE + GAP) * s;
        ctx.label = keyLabel(bar, n);
        local _, itemId = slotIds(bar, n);
        M.drawSlot(set, n, x, y, ctx, itemId);
    end
end

---What every slot drawn this frame shares: { s, dl, me, tDist, tHitbox, locked, sc, tgt, chainOn, pt }.
function M.slotFrame(s, dl)
    local tDist, tHitbox = M.targetSpan();   -- for the out-of-range tint
    local sc = data.opt('skillchains', true) and require('modules.ui.skillchain') or nil;
    local tgt = sc and sc.target();
    local c = CTX;   -- (one table, every field set again: each bar's and the cross hotbar's, drawn one after another)
    c.s, c.dl, c.me, c.tDist, c.tHitbox, c.locked, c.sc = s, dl, game.me(), tDist, tHitbox, M.locked(), sc;
    c.tgt, c.chainOn, c.pt, c.size = tgt, sc and tgt and sc.on(tgt), pets(), SIZE;
    c.hideEmpty, c.hits, c.label, c.windowDl = nil, nil, nil, nil;
    return c;
end

---One slot of a set (a bar's, or the cross hotbar's 'x1'..'x8') at x, y: its face, recast, costs, tooltip, use by a
---click, its menu, dragging off and dropping on. ctx: M.slotFrame's, with label (the key or button, top left),
---size (unscaled) and hideEmpty. id: its ImGui id.
-- (each slot drawn, each frame: one function and one table for W.slot's face, not one of each a slot)
local AT = { 0, 0 };
local faceA, faceIcon;
local function slotFace(d, x0, y0, x1, y1, hov) face(d, x0, y0, x1, y1, faceA, faceIcon, hov); end
local SLOT_OPTS = { draw = slotFace };

function M.drawSlot(set, n, x, y, ctx, id)
    local s, dl, me, locked, pt, sc, tgt, chainOn = ctx.s, ctx.dl, ctx.me, ctx.locked, ctx.pt, ctx.sc, ctx.tgt, ctx.chainOn;
    local tDist, tHitbox = ctx.tDist, ctx.tHitbox;
    local SIZE = ctx.size or SIZE;
    local hideEmpty = ctx.hideEmpty;
    local slot = M.get(set, n);
    if not (hideEmpty and not slot) then
        if ctx.hits then addHit(ctx.hits, x, y, x + SIZE * s, y + SIZE * s); end
        AT[1], AT[2] = x, y;
        imgui.SetCursorScreenPos(AT);
        local a = slot and game.resolveShown(slot);
        local icon = a and ((a.kind == 'item' and gfx.item(a.id)) or (a.kind == 'gs' and M.gsIcon(a))) or nil;
        faceA, faceIcon, SLOT_OPTS.dl = a, icon, ctx.windowDl and dl or nil;
        local hover, _, rclick, _, box = W.slot(id, SIZE * s, icon, SLOT_OPTS);
        faceA, faceIcon, SLOT_OPTS.dl = nil, nil, nil;
        local x0, y0, x1, y1 = box[1], box[2], box[3], box[4];
        if a then
            if not locked and not W.drag and imgui.IsItemActive() then   -- (its table made only once pressed)
                W.dragSource({ kind = a.kind, id = a.id, name = a.name, element = a.element, icon = icon, iconJob = a.iconJob,
                    from = { set, n },
                    onMiss = function () M.put(set, n, nil); end });
            end
            local recast = game.recast(a);
            if pt and pt.hasCharge(a) then recast = 0; end   -- Ready: a charge left, the recast is the next one
            if recast == 0 and a.kind == 'macro' then recast = game.macroItemWait(a.id); end   -- its Warp Ring's
            local short = ((a.kind == 'ma' or a.kind == 'macro') and me and (a.mp or 0) > me.mp)
                or (a.kind == 'ws' and me and me.tp < 1000) or (a.kind == 'macro' and me and (a.tp or 0) > me.tp)
                or (a.kind == 'macro' and (a.range or 0) > 0 and game.macroOutOfRange(a.id) ~= nil)
                or M.outOfRange(a, tDist, tHitbox);
            local none = false;   -- an item you have none of (gear: not in your bags): greyed out
            if a.kind == 'item' then
                none = game.itemBlocked(a.id) ~= nil;
                if not a.gear then
                    W.textRight(dl, x1 - 3 * s, y1 - 16 * s, 'x ' .. tostring(game.itemCount(a.id)), theme.C.title, 12, true, true);
                elseif a.charged then   -- gear with charges: how many are left
                    local e = game.itemTimers().best(a.id);
                    if e and e.max then
                        W.textRight(dl, x1 - 3 * s, y1 - 16 * s, tostring(e.charges or 0), theme.C.title, 12, true, true);
                    end
                end
            elseif a.kind == 'gs' then   -- a gear set: its number on a dark tab; greyed once emptied
                none = a.gone == true;
                M.gsNumber(dl, x1, y1, a.id, s);
            elseif (a.mp or 0) > 0 then
                W.text(dl, x0 + 3 * s, y1 - 16 * s, tostring(a.mp), M.MP_COLOUR, 12, true, true);
            end
            if pt then
                -- a pet action with no pet out, a move this pet lacks, no Ready charge: greyed
                if pt.unusable(a) then none = true; end
                local badge = pt.badge(a);   -- Ready charges, maneuvers up
                if badge then W.textRight(dl, x1 - 4 * s, y0 + 1 * s, badge, theme.C.title, 12, true, true); end
            end
            -- a macro that would stop now (no pet, a pact not learned yet...): greyed
            if a.kind == 'macro' and game.macroNow(a.id).why then none = true; end
            if none or short then
                local p, q = slotRect(x0 + 3 * s, y0 + 3 * s, x1 - 3 * s, y1 - 3 * s);
                if none then dl:AddRectFilled(p, q, theme.u32(NONE_C, 0.66), 4 * s);
                else dl:AddRectFilled(p, q, theme.u32(SHORT_C, 0.55), 4 * s); end
            end
            if recast > 0 then recastOver(dl, x0, y0, x1, y1, a, recast, s); else M.recastDone(a, 0); end
            local hl = chainOn and sc.forAction(a, tgt);
            if hl then M.highlight(dl, x0, y0, x1, y1, hl, s); end
            if M.flash and M.flash.set == set and M.flash.n == n then
                local t = os.clock() - M.flash.at;
                if t < 0.3 then
                    local alpha = math.floor(255 * (1 - t / 0.3));
                    if not theme.piece(dl, M.PIECE.pressed, x0, y0, x1, y1, alpha * 0x1000000 + 0xFFFFFF) then
                        dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32(theme.C.accent, 0.4 * (1 - t / 0.3)), 5 * s);
                    end
                else M.flash = nil; end
            end
            if hover and not W.drag then slotTip(a); end
            if hover and not W.drag and imgui.IsItemDeactivated() and not W.lastDropped and not M.editClick(a) then
                M.useSet(set, n);
            end
            if rclick then
                local items = M.slotItems(a, locked, function () M.useSet(set, n); end, function () M.put(set, n, nil); end);
                -- your own icon for it (not items: they have theirs)
                local icons = require('modules.ui.icons');
                if icons.canSet(a) then
                    local own = { kind = a.kind, id = a.id, name = a.name };
                    items[#items + 1] = { 'Set icon...', function () require('modules.ui.windows.iconpick').pick(own); end };
                    if icons.path(own) then items[#items + 1] = { 'Reset icon', function () icons.reset(own); end }; end
                end
                W.openMenu(a.name, items);
            end
        end
        -- while something is dragged: FFXIV's dashed mark where it can go
        if W.drag and not (locked and W.drag.from) then theme.piece(dl, M.PIECE.drop, x0, y0, x1, y1, 0x99FFFFFF); end
        local label = ctx.label or '';
        if label ~= '' then W.text(dl, x0 + 4 * s, y0 + 1 * s, label, theme.C.title, 12, true, true); end
        -- something dropped here (from a window; from another slot only while unlocked)
        local d = W.dropTarget(box);
        if d and not M.accepts(d) then
            game.say("That can't be used or worn.");
            d = nil;
        end
        if d and not (locked and d.from) then
            if d.from then
                local other = M.get(set, n);
                M.put(set, n, d);
                if d.from[1] ~= set or d.from[2] ~= n then M.put(d.from[1], d.from[2], other); end
            else
                M.put(set, n, d);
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

-- Where each bar drew something that takes clicks last frame (its slots, the pet buttons, the page and its arrows,
-- the lock): { x0, y0, x1, y1 } in screen pixels. The rest of its box is the game's (M.passes).
M.hits, M.passed = {}, {};   -- hits[bar]: { s, n, [1..n] = { x0, y0, x1, y1 } } (its boxes kept: past n, last frame's)

---Notes a part of a bar that takes clicks (windows/petstrip.lua: the pet buttons).
function M.hit(bar, x0, y0, x1, y1)
    local t = M.hits[bar];
    if t then addHit(t, x0, y0, x1, y1); end
end

---True when the mouse is over none of what the bar drew (half a gap around each): its window lets the click through
---(wm: NoInputs), so the camera and targeting get it. Empty slots hidden, a bar showing nothing: no dead area over
---the world (a pet bar with no pet took every click between the bars on retail, 2026-12-09). Kept while a button is
---held, as it was at the press: a drag that began on a slot stays the bar's; one that began off it, the game's.
function M.passes(bar)
    if W.drag then return false; end
    local t = M.hits[bar];
    if not t then return false; end   -- (not drawn yet)
    local held = false;
    for b = 0, 2 do
        local ok, d = pcall(imgui.IsMouseDown, b);
        if ok and d then held = true; break; end
    end
    if held and M.passed[bar] ~= nil then return M.passed[bar]; end
    local x, y = imgui.GetMousePos();
    if type(x) == 'table' then x, y = x.x or x[1], x.y or x[2]; end
    local pass = true;
    if x and y then
        local m = GAP / 2 * (t.s or 1);
        for i = 1, t.n or #t do
            local r = t[i];
            if x >= r[1] - m and x < r[3] + m and y >= r[2] - m and y < r[4] + m then pass = false; break; end
        end
    end
    M.passed[bar] = pass;
    return pass;
end

---The bars as windows (HUD: always up, placed in HUD Layout).
function M.defs()
    local out = {};
    for bar = 1, data.BARS do
        out[#out + 1] = {
            id = 'hotbar' .. bar, hud = true, w = data.SLOTS * (SIZE + GAP) - GAP, h = SIZE, x = 0.5, anchorX = 0.5,
            stack = 'bottom', stackOrder = bar,   -- centred, piled up from the bottom (wm.hudHome)
            startClosed = not data.DEFAULT_ON[bar],
            label = 'Hotbar ' .. bar,
            width = function () return (M.box(bar)); end,
            height = function () local _, h = M.box(bar); return h; end,
            draw = function (win) drawBar(bar, win); end,
            passes = function () return M.passes(bar); end,
            -- the pad in use: the cross hotbar in their place (modules/ui/windows/crossbar; the Controller page).
            -- A pet bar with no pet out (Hide): not up at all. Drawn empty, its window took the clicks over its
            -- whole box: no camera or targeting there (retail SMN, 2026-12-09). Its place in the pile stays.
            visible = function ()
                local ok, xb = pcall(require, 'modules.ui.windows.crossbar');
                if ok and xb.hidesHotbars() then return false; end
                local pt = pets();
                return not (pt and pt.hidden(bar));
            end,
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
