--[[
* xifui - what stays on screen: your HP/MP/TP, your cast bar, your target and its cast bar, your party, and
* the menu bar. HUD Layout (/xifui hudlayout) moves and sizes each of them.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');

local M = { targeting = nil, wm = nil };

local function clickTarget(index)
    if index and index ~= 0 and M.targeting then M.targeting.set(index); end
end

---A right-click on someone in the HUD: their menu (interact.menu). p: their party list entry.
local function menuFor(index, p)
    local ok, err = pcall(function () require('modules.ui.interact').menu(index, p); end);
    if not ok then print('[xifui] ' .. tostring(err)); end
end

-- ---------------------------------------------------------------- your bars

-- A status's icon from the game's files: its texture, or false (tried again a few seconds later, so an icon
-- asked for before the device was ready is not lost for the session).
local statusIcons, statusTried = {}, {};
M.ICON_RETRY = 5;
local function statusIcon(id)
    local t = statusIcons[id];
    if t then return t; end
    local now = os.clock();
    if t == false and now - (statusTried[id] or 0) < M.ICON_RETRY then return false; end
    t = false;
    local ok, icon = pcall(function () return AshitaCore:GetResourceManager():GetStatusIconById(id); end);
    if ok and icon and icon.Bitmap and (icon.ImageSize or 0) > 0 then
        t = gfx.fromMemory(icon.Bitmap, icon.ImageSize, 0xFF000000, 3) or false;
    end
    statusIcons[id], statusTried[id] = t, now;
    return t;
end

---What became of a status's icon, for /xifui statuscheck: 'icon', 'no icon' (none loaded) or 'not tried'.
function M.statusIconState(id)
    local t = statusIcons[id];
    if t then return 'icon'; end
    if t == false then return 'no icon'; end
    return 'not tried';
end

local function bar(dl, x, y, w, h, label, value, frac, col, s)
    theme.gauge(dl, x, y + 18 * s, x + w, y + 18 * s + h, frac, col);
    W.text(dl, x + 2 * s, y, label, theme.C.dim, 12, true);
    W.textRight(dl, x + w - 2 * s, y - 2 * s, tostring(value), theme.C.title, 16, true);
end

local function drawParams(win)
    local s, dl = win.s, win.dl;
    local me = game.me();
    if not me then return; end
    local gap = 12 * s;
    local bw = (win.w - gap * 2) / 3;
    local h = 8 * s;
    local y = win.y + 28 * s;
    bar(dl, win.x, y, bw, h, 'HP', me.hp, me.hpp / 100, me.hpp <= 25 and theme.C.bad or theme.C.hp, s);
    bar(dl, win.x + bw + gap, y, bw, h, 'MP', me.mp, me.mpp / 100, theme.C.mp, s);
    bar(dl, win.x + (bw + gap) * 2, y, bw, h, 'TP', me.tp, math.min(me.tp, 3000) / 3000, me.tp >= 1000 and theme.C.accent or theme.C.tp, s);
    for k = 1, 2 do   -- TP thresholds
        local tx = win.x + (bw + gap) * 2 + bw * k / 3;
        dl:AddLine({ tx, y + 18 * s }, { tx, y + 18 * s + h }, theme.u32({ 0, 0, 0 }, 0.7), 1.5 * s);
    end
    -- status effects above
    local buffs = game.buffs();
    local isz = 22 * s;
    for i, id in ipairs(buffs) do
        if i > 16 then break; end
        local bx = win.x + (i - 1) * (isz + 3 * s);
        local icon = statusIcon(id);
        if icon then
            dl:AddImage(icon.ptr, { bx, win.y }, { bx + isz, win.y + isz }, { 0, 0 }, { 1, 1 }, 0xFFFFFFFF);
        else
            dl:AddRectFilled({ bx, win.y }, { bx + isz, win.y + isz }, theme.u32({ 0.2, 0.2, 0.25 }, 0.9), 3 * s);
        end
        local mx, my = imgui.GetMousePos();
        if mx >= bx and mx <= bx + isz and my >= win.y and my <= win.y + isz then
            W.tip({ { game.buffName(id), theme.C.title, 14, true } });
        end
    end
end

-- ---------------------------------------------------------------- cast bars

local casting = require('modules.ui.casting');
M.CAST_COL = { 1.00, 0.46, 0.72, 1 };          -- FFXIV's pink fill
M.CAST_NAME = { 0.98, 0.91, 0.72, 1 };
M.CAST_GOLD = { 0.96, 0.84, 0.52, 1 };
M.INTERRUPTED_COL = { 0.95, 0.32, 0.30, 1 };

local function myServerId()
    local ok, id = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0); end);
    return ok and id or nil;
end

-- A cast that just landed: full for a moment (then nothing, while the game's own bar may linger).
local function landed(actor)
    local d = casting.done[actor];
    if not d then return nil; end
    local frac, left = casting.landing(d);
    if frac then return { name = d.cast.name, frac = frac, left = left, cast = d.cast, done = true }; end
    if casting.clock() - d.at < casting.LINGER then return false; end
    return nil;
end

---Your cast now: { name, frac, left, cast } (cast: casting's entry, with what it is), or nil. It stays up
---until the spell lands (or is interrupted), on its own clock, even if the game's own bar stalls or goes.
function M.myCast()
    local okP, frac = pcall(game.castProgress);
    if not okP then frac = nil; end
    local me = myServerId();
    local c = casting.of(me);
    if c and c.interrupted then
        return { name = c.name, frac = c.stopped or 0, left = 0, cast = c, interrupted = true };
    end
    if c then
        -- the game's own bar always outlasts the cast (it runs a third longer): gone before the spell
        -- lands, the cast was cut short (moving, say), whatever the server says or does not (spells: the
        -- bar is known to run long for them)
        if frac then c.sawGame, c.goneAt = c.kind == 'ma', nil;
        elseif c.sawGame then
            c.goneAt = c.goneAt or casting.clock();
            if casting.clock() - c.goneAt > casting.GONE then
                casting.interrupt(me);
                return { name = c.name, frac = c.stopped or 0, left = 0, cast = c, interrupted = true };
            end
        end
        local left, shown = casting.remaining(c, frac, true);
        if frac or casting.clock() - c.start < (c.est or 0) + casting.GRACE then
            return { name = c.name, frac = shown, left = left, cast = c };
        end
        return nil;
    end
    local l = landed(me);
    if l ~= nil then return l or nil; end
    if not frac then return nil; end
    return { name = 'Casting', frac = frac, left = nil };
end

---Your target's cast now: as myCast, or nil.
function M.targetCast()
    local e = game.entity(game.targetIndex());
    if not e then return nil; end
    local c = casting.of(e.serverId);
    if not c then
        local l = landed(e.serverId);
        return l or nil;
    end
    if c.interrupted then return { name = c.name, frac = c.stopped or 0, left = 0, cast = c, interrupted = true }; end
    -- your own cast (you targeted yourself): the same clock as your cast bar
    local left, shown = casting.remaining(c, nil, e.serverId == myServerId());
    return { name = c.name, frac = shown, left = left, cast = c };
end

-- The icon a hotbar would show for it: an item's picture, or the action's glyph.
local function castIcon(dl, x0, y0, x1, y1, c)
    local icon = c and c.kind == 'item' and gfx.item(c.id) or nil;
    theme.slot(dl, x0, y0, x1, y1, icon, false);
    if c and not icon then
        local ok, a = pcall(game.resolve, { kind = c.kind == 'mob' and 'ws' or c.kind, id = c.id, name = c.name });
        W.actionGlyph(dl, x0, y0, x1, y1, ok and a or { kind = c.kind, name = c.name, element = c.element });
    end
end

-- The bar, the name above it, CASTING (yours; INTERRUPTED either) under it at the left, the countdown at the right.
local function castBar(dl, x, y, w, k, s, big)
    local nameSize, numSize = big and 17 or 14, big and 26 or 19;
    W.text(dl, x + 2 * s, y, k.name or '', k.interrupted and theme.C.dim or M.CAST_NAME, nameSize, true);
    local gy = y + (nameSize + 6) * s;
    local gh = (big and 12 or 9) * s;
    theme.gauge(dl, x, gy, x + w, gy + gh, k.frac or 0, k.interrupted and M.INTERRUPTED_COL or M.CAST_COL);
    local ly = gy + gh + 3 * s;
    if big or k.interrupted then
        W.text(dl, x + 2 * s, ly + 2 * s, k.interrupted and 'INTERRUPTED' or 'CASTING',
            k.interrupted and M.INTERRUPTED_COL or M.CAST_GOLD, big and 17 or 13, 'label');
    end
    if k.left then
        W.textRight(dl, x + w, ly - 1 * s, casting.fmt(k.left), M.CAST_GOLD, numSize, 'number');
    end
end

local function drawMyCast(win)
    local k = M.myCast();
    if not k then return; end
    local s, dl = win.s, win.dl;
    local size = 50 * s;
    castIcon(dl, win.x, win.y + 6 * s, win.x + size, win.y + 4 * s + size, k.cast);
    castBar(dl, win.x + size + 10 * s, win.y, win.w - size - 10 * s, k, s, true);
end

-- ---------------------------------------------------------------- status effects

local statuses = require('modules.ui.statuses');
M.STATUS_TIME = { 0.95, 0.95, 0.90, 1 };

---A setting of xifui's (settings.ui), true or not.
local function setting(key)
    local S = require('modules.ui.wm').S;
    return type(S) == 'table' and rawget(S, key) == true;
end
M.setting = setting;

---A row of status icons, the time left under each (FFXIV's "28s"); a tip with its name. Returns how many fit.
function M.drawStatuses(dl, x, y, maxW, list, size, s)
    local isz, gap = size * s, 3 * s;
    local n = 0;
    local mx, my = imgui.GetMousePos();
    for i, st in ipairs(list) do
        local bx = x + (i - 1) * (isz + gap);
        if bx + isz > x + maxW + 0.5 then break; end
        local icon = statusIcon(st.id);
        if icon then
            dl:AddRectFilled({ bx, y }, { bx + isz, y + isz }, theme.u32({ 0, 0, 0 }, 0.35), 3 * s);
            dl:AddImage(icon.ptr, { bx, y }, { bx + isz, y + isz }, { 0, 0 }, { 1, 1 }, 0xFFFFFFFF);
        else
            -- no picture for it: a tile with its name's first letters, so it still shows
            dl:AddRectFilled({ bx, y }, { bx + isz, y + isz }, theme.u32({ 0.2, 0.2, 0.25 }, 0.9), 3 * s);
            dl:AddRect({ bx, y }, { bx + isz, y + isz }, theme.u32(theme.C.line), 3 * s, 0, 1 * s);
            local name = game.buffName(st.id) or '';
            W.textCentre(dl, bx + isz / 2, y + isz * 0.22, name ~= '' and name:sub(1, 2) or tostring(st.id), theme.C.title, 11, true);
        end
        local t = statuses.fmt(st.left);
        if t ~= '' then W.textCentre(dl, bx + isz / 2, y + isz, t, M.STATUS_TIME, size >= 22 and 12 or 11, true); end
        if mx >= bx and mx <= bx + isz and my >= y and my <= y + isz then
            local lines = { { game.buffName(st.id), theme.C.title, 14, true } };
            if st.mine then lines[#lines + 1] = { 'Yours', theme.C.dim, 12 }; end
            W.tip(lines);
        end
        n = n + 1;
    end
    return n;
end

-- ---------------------------------------------------------------- target

M.ENEMY_BAR = { 0.93, 0.36, 0.40, 1 };
M.FRIEND_BAR = { 0.64, 0.87, 0.98, 1 };
M.CAST_FRAME = { 0.95, 0.60, 0.18, 1 };        -- FFXIV's orange rim
M.CAST_FILL = { 1.00, 0.93, 0.78, 1 };

local function nameColour(e)
    if e.isMob then
        if e.claim ~= 0 then
            for _, p in ipairs(game.party()) do if p.serverId == e.claim then return { 1.00, 0.62, 0.58, 1 }; end end
            return { 0.85, 0.45, 0.85, 1 };      -- someone else's
        end
        return { 0.98, 0.88, 0.55, 1 };          -- not claimed
    end
    if e.isPC then return { 1, 1, 1, 1 }; end
    return theme.C.npc;
end

local function mix(a, b, t) return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, 1 }; end

-- Text with a dark rim all round, as FFXIV draws names over the world.
local function outlined(dl, x, y, text, col, size, bold)
    local o = math.max(1, math.floor(1.2 * theme.s + 0.5));
    local rim = { 0, 0, 0, 0.8 };
    W.text(dl, x - o, y, text, rim, size, bold, false);
    W.text(dl, x + o, y, text, rim, size, bold, false);
    W.text(dl, x, y - o, text, rim, size, bold, false);
    W.text(dl, x, y + o, text, rim, size, bold, false);
    W.text(dl, x, y, text, col, size, bold, false);
end

---FFXIV's long thin bar: a dark track, a bright fill (lighter along its top) and a fine dark rim.
function M.thinBar(dl, x0, y0, x1, y1, frac, col, s)
    frac = math.max(0, math.min(1, frac or 0));
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0.04, 0.04, 0.05 }, 0.82), 2 * s);
    if frac > 0 then
        local fx = x0 + (x1 - x0) * frac;
        local top = theme.u32(mix(col, { 1, 1, 1, 1 }, 0.35));
        local base = theme.u32(col);
        local mid = y0 + (y1 - y0) * 0.45;
        dl:AddRectFilledMultiColor({ x0 + 1 * s, y0 + 1 * s }, { fx - 1 * s, mid }, top, top, base, base);
        dl:AddRectFilled({ x0 + 1 * s, mid }, { fx - 1 * s, y1 - 1 * s }, base);
    end
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.85), 2 * s, 0, 1 * s);
end

---Whether a cast pulses: a monster's spell, which Silence, Stun or a hit can stop.
function M.interruptible(k, e)
    return k ~= nil and not k.interrupted and k.cast ~= nil and k.cast.kind == 'ma' and e ~= nil and e.isMob == true;
end

M.pulse = function () return 0.5 + 0.5 * math.sin(os.clock() * math.pi * 2.5); end

-- The target's cast: a framed gauge (its rim glowing in and out when it can be interrupted).
local function targetGauge(dl, x0, y0, x1, y1, k, pulse, s)
    local frame = M.CAST_FRAME;
    if pulse then
        local a = M.pulse();
        frame = mix(M.CAST_FRAME, { 1, 0.95, 0.75, 1 }, a * 0.6);
        for i = 3, 1, -1 do
            local d = i * 1.6 * s;
            dl:AddRect({ x0 - d, y0 - d }, { x1 + d, y1 + d }, theme.u32(M.CAST_FRAME, a * 0.22 * (4 - i)), 3 * s, 0, 1.6 * s);
        end
    end
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0.06, 0.05, 0.04 }, 0.88), 2 * s);
    local frac = math.max(0, math.min(1, k.frac or 0));
    if frac > 0 then
        local fx = x0 + (x1 - x0) * frac;
        if k.interrupted then
            dl:AddRectFilled({ x0, y0 }, { fx, y1 }, theme.u32(M.INTERRUPTED_COL), 2 * s);
        else
            local lo, hi = theme.u32({ 0.98, 0.70, 0.36 }, 1), theme.u32(M.CAST_FILL);
            dl:AddRectFilledMultiColor({ x0, y0 }, { fx, y1 }, lo, hi, hi, lo);
        end
    end
    dl:AddRect({ x0 - 1 * s, y0 - 1 * s }, { x1 + 1 * s, y1 + 1 * s }, theme.u32(frame), 2.5 * s, 0, 1.6 * s);
end

---Someone's level as the target bar shows it ("12", "10-12", "??"), or nil.
function M.level(e)
    local ok, lv = pcall(function () return require('modules.ui.levels').of(e); end);
    return ok and lv or nil;
end

---The target's statuses as the target bar shows them (only yours, if so set).
function M.targetStatuses(e)
    return statuses.of(e.serverId, { mine = setting('status_mine_only') });
end

-- FFXIV's target bar: the name, a long thin HP bar, the cast above its right end (the spell's name under the
-- gauge), the statuses under the name with their time left, and the HP %, distance and whom it is after.
local function drawTarget(win)
    local s, dl = win.s, win.dl;
    local e = game.entity(game.targetIndex());
    if not e then return; end
    local enemy = e.isMob == true;
    local by, bh = win.y + 29 * s, 8 * s;
    imgui.SetCursorScreenPos({ win.x, win.y });
    W.hit('##tgt', win.w, by + bh - win.y + 2 * s);
    if imgui.IsItemClicked(1) then menuFor(e.index, require('modules.ui.interact').member(e.index)); end
    -- "Lv 12" (as /check, widescan or the server's spawn data has it; ?? for a notorious monster), then the name
    local nx = win.x + 2 * s;
    local lv = M.level(e);
    if lv then
        outlined(dl, nx, win.y + 10 * s, 'Lv', { 1, 1, 1, 1 }, 13, true);
        nx = nx + W.measure('Lv', 13, true) + 2 * s;
        outlined(dl, nx, win.y + 6 * s, lv, { 1, 1, 1, 1 }, 18, true);
        nx = nx + W.measure(lv, 18, true) + 7 * s;
    end
    outlined(dl, nx, win.y + 6 * s, e.name, nameColour(e), 18, true);
    M.thinBar(dl, win.x, by, win.x + win.w, by + bh, e.hpp / 100, enemy and M.ENEMY_BAR or M.FRIEND_BAR, s);
    -- the cast
    local k = require('modules.ui.wm').isOpen('targetcast') and M.targetCast() or nil;
    if k then
        local cw = math.floor(win.w * 0.34);
        local gx0, gy0 = win.x + win.w - cw, win.y + 5 * s;
        targetGauge(dl, gx0, gy0, win.x + win.w, gy0 + 9 * s, k, M.interruptible(k, e), s);
        local label = k.interrupted and 'Interrupted' or (k.name or '');
        local tw = W.measure(label, 15, true);
        outlined(dl, win.x + win.w - tw - 3 * s, gy0 + 7 * s, label, k.interrupted and M.INTERRUPTED_COL or { 1, 1, 1, 1 }, 15, true);
    end
    -- under the bar: statuses at the left; HP %, distance and whom it is after at the right
    local uy = by + bh + 5 * s;
    local info = ('%d%%   %.1fy'):format(e.hpp, e.dist or 0);
    W.textRight(dl, win.x + win.w, uy, info, theme.C.title, 14, true);
    M.drawStatuses(dl, win.x, uy, win.w - 140 * s, M.targetStatuses(e), 22, s);
    local tot = e.targets ~= 0 and game.entity(e.targets);
    if tot and tot.index ~= e.index then
        local label = '> ' .. tot.name;
        local tw = W.measure(label, 14);
        imgui.SetCursorScreenPos({ win.x + win.w - tw, uy + 19 * s });
        local x, y, hover = W.hit('##tot', tw, 18 * s);
        W.text(dl, x, y, label, hover and theme.C.title or nameColour(tot), 14);
        if imgui.IsItemClicked(0) then clickTarget(tot.index); end
        if imgui.IsItemClicked(1) then menuFor(tot.index, require('modules.ui.interact').member(tot.index)); end
    end
end

-- ---------------------------------------------------------------- party

local ROW = 50;
M.PARTY_MAIN = 260;     -- the row's name and gauges; its statuses to the right of them

---A party member's statuses as the party list shows them (only yours, if so set). Your own row: your list,
---whatever your server id reads as (it can be 0 alone).
function M.memberStatuses(p)
    if p.slot == 0 then return statuses.mine(); end   -- everything on you is yours to see
    return statuses.of(p.serverId, { mine = setting('party_status_mine_only') });
end

-- TP: 0 to 3000; at 1000 a weapon skill is ready (each 1000 more is a stronger one).
M.TP_MAX, M.TP_READY = 3000, 1000;
M.TP_READY_COL = { 1.00, 0.80, 0.36, 1 };

---How a TP gauge shows tp: { frac, ready, col, numCol }.
function M.tpLook(tp)
    tp = math.max(0, tonumber(tp) or 0);
    local ready = tp >= M.TP_READY;
    return {
        frac = math.min(tp, M.TP_MAX) / M.TP_MAX, ready = ready,
        col = ready and M.TP_READY_COL or theme.C.tp,
        numCol = ready and M.TP_READY_COL or theme.C.dim,
    };
end

---A party row's three gauges in a strip x..x+w: HP the widest, then MP and TP. { hp = { x0, x1 }, mp, tp }.
function M.partyGauges(x, w, s)
    local gap = 6 * s;
    local hw = (w - gap * 2) * 0.44;
    local sw = (w - gap * 2 - hw) / 2;
    return {
        hp = { x, x + hw },
        mp = { x + hw + gap, x + hw + gap + sw },
        tp = { x + hw + gap * 2 + sw, x + w },
    };
end

-- The TP gauge: thirds marked (1000, 2000); ready, it turns gold and its rim glows.
local function tpGauge(dl, x0, y0, x1, y1, tp, s)
    local k = M.tpLook(tp);
    if k.ready then
        local a = 0.55 + 0.45 * M.pulse();
        for i = 2, 1, -1 do
            local d = i * 1.5 * s;
            dl:AddRect({ x0 - d, y0 - d }, { x1 + d, y1 + d }, theme.u32(M.TP_READY_COL, a * 0.25 * (3 - i)), 4 * s, 0, 1.5 * s);
        end
    end
    theme.gauge(dl, x0, y0, x1, y1, k.frac, k.col);
    for t = 1, 2 do
        local tx = x0 + (x1 - x0) * t / 3;
        dl:AddLine({ tx, y0 }, { tx, y1 }, theme.u32({ 0, 0, 0 }, 0.7), 1.5 * s);
    end
    return k;
end

local function drawParty(win)
    local s, dl = win.s, win.dl;
    local list = game.party();
    local cur = game.targetIndex();
    local mainW = math.min(win.w, M.PARTY_MAIN * s);
    for i, p in ipairs(list) do
        local y = win.y + (i - 1) * ROW * s;
        imgui.SetCursorScreenPos({ win.x, y });
        local x, _, hover = W.hit('##pm' .. i, mainW, (ROW - 4) * s);
        if p.index == cur and cur ~= 0 then
            if not theme.piece(dl, theme.P.rowSelect, x, y, x + mainW, y + (ROW - 4) * s) then
                dl:AddRectFilled({ x, y }, { x + mainW, y + (ROW - 4) * s }, theme.u32(theme.C.select), 4 * s);
            end
        elseif hover then
            dl:AddRectFilled({ x, y }, { x + mainW, y + (ROW - 4) * s }, theme.u32(theme.C.hover), 4 * s);
        end
        local clickedL, clickedR = imgui.IsItemClicked(0), imgui.IsItemClicked(1);
        local a = p.here and 1 or 0.45;
        -- job badge
        local bx = x + 4 * s;
        dl:AddRectFilled({ bx, y + 4 * s }, { bx + 34 * s, y + 22 * s }, theme.u32({ 0.15, 0.14, 0.12 }, 0.9 * a), 4 * s);
        W.textCentre(dl, bx + 17 * s, y + 5 * s, game.job(p.job), theme.C.gold, 12, true);
        W.text(dl, bx + 42 * s, y + 3 * s, p.name, { theme.C.text[1], theme.C.text[2], theme.C.text[3], a }, 15, true);
        -- HP, MP and TP side by side, each number under its gauge (FFXIV's party list, with a third gauge)
        local g = M.partyGauges(bx + 42 * s, mainW - 52 * s, s);
        local gy0, gy1 = y + 26 * s, y + 33 * s;
        theme.gauge(dl, g.hp[1], gy0, g.hp[2], gy1, p.hpp / 100, p.hpp <= 25 and theme.C.bad or theme.C.hp);
        theme.gauge(dl, g.mp[1], gy0, g.mp[2], gy1, p.mpp / 100, theme.C.mp);
        local tk = tpGauge(dl, g.tp[1], gy0, g.tp[2], gy1, p.tp, s);
        W.text(dl, g.hp[1], y + 34 * s, tostring(p.hp), theme.C.dim, 11);
        W.text(dl, g.mp[1], y + 34 * s, tostring(p.mp), theme.C.dim, 11);
        W.text(dl, g.tp[1], y + 34 * s, tostring(p.tp), tk.numCol, 11, tk.ready);
        -- hovering the TP gauge: what it means
        local mx, my = imgui.GetMousePos();
        if mx >= g.tp[1] and mx <= g.tp[2] and my >= gy0 - 2 * s and my <= y + 46 * s then
            W.tip({ { ('TP %d / %d'):format(p.tp, M.TP_MAX), theme.C.title, 14, true },
                { tk.ready and 'A weapon skill is ready.' or ('%d more for a weapon skill.'):format(M.TP_READY - p.tp),
                  tk.ready and M.TP_READY_COL or theme.C.dim, 12 } });
        end
        -- statuses
        if win.w - mainW > 24 * s and p.here then
            M.drawStatuses(dl, x + mainW + 6 * s, y + 4 * s, win.w - mainW - 6 * s, M.memberStatuses(p), 20, s);
        end
        if clickedL then clickTarget(p.index); end
        if clickedR then menuFor(p.index, p); end
    end
end

-- ---------------------------------------------------------------- menu bar

-- Glyphs drawn with lines (no game art needed).
local GLYPH = {
    character = function (dl, cx, cy, r, c, s)
        dl:AddCircle({ cx, cy - r * 0.35 }, r * 0.32, c, 16, 2 * s);
        dl:AddBezierCubic({ cx - r * 0.65, cy + r * 0.7 }, { cx - r * 0.6, cy - 0.05 * r }, { cx + r * 0.6, cy - 0.05 * r },
            { cx + r * 0.65, cy + r * 0.7 }, c, 2 * s, 16);
    end,
    inventory = function (dl, cx, cy, r, c, s)
        dl:AddRect({ cx - r * 0.6, cy - r * 0.3 }, { cx + r * 0.6, cy + r * 0.7 }, c, 4 * s, 0, 2 * s);
        dl:AddBezierCubic({ cx - r * 0.3, cy - r * 0.3 }, { cx - r * 0.3, cy - r * 0.8 }, { cx + r * 0.3, cy - r * 0.8 },
            { cx + r * 0.3, cy - r * 0.3 }, c, 2 * s, 12);
    end,
    actions = function (dl, cx, cy, r, c, s)
        dl:AddLine({ cx - r * 0.6, cy + r * 0.6 }, { cx + r * 0.6, cy - r * 0.6 }, c, 2.5 * s);
        dl:AddLine({ cx + r * 0.15, cy - r * 0.6 }, { cx + r * 0.6, cy - r * 0.6 }, c, 2.5 * s);
        dl:AddLine({ cx + r * 0.6, cy - r * 0.6 }, { cx + r * 0.6, cy - r * 0.15 }, c, 2.5 * s);
        dl:AddLine({ cx - r * 0.55, cy + r * 0.2 }, { cx - r * 0.2, cy + r * 0.55 }, c, 2.5 * s);
    end,
    armoury = function (dl, cx, cy, r, c, s)   -- a shield
        dl:AddBezierCubic({ cx - r * 0.55, cy - r * 0.55 }, { cx - r * 0.55, cy + r * 0.2 }, { cx - r * 0.3, cy + r * 0.55 },
            { cx, cy + r * 0.75 }, c, 2 * s, 14);
        dl:AddBezierCubic({ cx + r * 0.55, cy - r * 0.55 }, { cx + r * 0.55, cy + r * 0.2 }, { cx + r * 0.3, cy + r * 0.55 },
            { cx, cy + r * 0.75 }, c, 2 * s, 14);
        dl:AddLine({ cx - r * 0.55, cy - r * 0.55 }, { cx + r * 0.55, cy - r * 0.55 }, c, 2 * s);
        dl:AddLine({ cx, cy - r * 0.55 }, { cx, cy + r * 0.6 }, c, 1.5 * s);
    end,
    map = function (dl, cx, cy, r, c, s)   -- a folded map
        local xs = { cx - r * 0.7, cx - r * 0.23, cx + r * 0.23, cx + r * 0.7 };
        local up, dn = { -0.55, -0.7, -0.55, -0.7 }, { 0.7, 0.55, 0.7, 0.55 };
        for i = 1, 3 do
            dl:AddLine({ xs[i], cy + up[i] * r }, { xs[i + 1], cy + up[i + 1] * r }, c, 2 * s);
            dl:AddLine({ xs[i], cy + dn[i] * r }, { xs[i + 1], cy + dn[i + 1] * r }, c, 2 * s);
        end
        for i = 1, 4 do dl:AddLine({ xs[i], cy + up[i] * r }, { xs[i], cy + dn[i] * r }, c, 2 * s); end
    end,
    journal = function (dl, cx, cy, r, c, s)   -- an open book
        dl:AddQuadFilled({ cx - r * 0.75, cy - r * 0.45 }, { cx - r * 0.05, cy - r * 0.30 }, { cx - r * 0.05, cy + r * 0.60 }, { cx - r * 0.75, cy + r * 0.45 }, c);
        dl:AddQuadFilled({ cx + r * 0.05, cy - r * 0.30 }, { cx + r * 0.75, cy - r * 0.45 }, { cx + r * 0.75, cy + r * 0.45 }, { cx + r * 0.05, cy + r * 0.60 }, c);
    end,
    currency = function (dl, cx, cy, r, c, s)   -- two coins
        dl:AddCircle({ cx - r * 0.18, cy + r * 0.12 }, r * 0.45, c, 20, 2 * s);
        dl:AddCircle({ cx + r * 0.22, cy - r * 0.18 }, r * 0.45, c, 20, 2 * s);
        dl:AddLine({ cx + r * 0.22, cy - r * 0.38 }, { cx + r * 0.22, cy + r * 0.02 }, c, 2 * s);
    end,
    sysconfig = function (dl, cx, cy, r, c, s)   -- three sliders
        for k, f in ipairs({ -0.3, 0.35, -0.05 }) do
            local y = cy + (k - 2) * r * 0.45;
            dl:AddLine({ cx - r * 0.6, y }, { cx + r * 0.6, y }, c, 2 * s);
            dl:AddCircleFilled({ cx + f * r, y }, r * 0.16, c, 10);
        end
    end,
    menu = function (dl, cx, cy, r, c, s)
        for k = -1, 1 do dl:AddLine({ cx - r * 0.55, cy + k * r * 0.4 }, { cx + r * 0.55, cy + k * r * 0.4 }, c, 2.5 * s); end
    end,
    synth = function (dl, cx, cy, r, c, s)   -- a hammer
        dl:AddLine({ cx - r * 0.55, cy + r * 0.65 }, { cx + r * 0.2, cy - r * 0.1 }, c, 2.5 * s);
        dl:AddQuadFilled({ cx - r * 0.05, cy - r * 0.45 }, { cx + r * 0.3, cy - r * 0.8 }, { cx + r * 0.75, cy - r * 0.35 }, { cx + r * 0.4, cy }, c);
    end,
    members = function (dl, cx, cy, r, c, s)   -- two people
        dl:AddCircle({ cx - r * 0.3, cy - r * 0.3 }, r * 0.22, c, 12, 2 * s);
        dl:AddCircle({ cx + r * 0.35, cy - r * 0.2 }, r * 0.2, c, 12, 2 * s);
        dl:AddBezierCubic({ cx - r * 0.75, cy + r * 0.6 }, { cx - r * 0.7, cy }, { cx + r * 0.1, cy }, { cx + r * 0.15, cy + r * 0.6 }, c, 2 * s, 12);
        dl:AddBezierCubic({ cx + r * 0.3, cy + r * 0.15 }, { cx + r * 0.55, cy + r * 0.05 }, { cx + r * 0.75, cy + r * 0.3 }, { cx + r * 0.78, cy + r * 0.6 }, c, 2 * s, 12);
    end,
    search = function (dl, cx, cy, r, c, s)   -- a magnifier
        dl:AddCircle({ cx - r * 0.15, cy - r * 0.15 }, r * 0.42, c, 18, 2 * s);
        dl:AddLine({ cx + r * 0.15, cy + r * 0.15 }, { cx + r * 0.65, cy + r * 0.65 }, c, 3 * s);
    end,
    bazaar = function (dl, cx, cy, r, c, s)   -- a stall
        dl:AddTriangleFilled({ cx - r * 0.75, cy - r * 0.2 }, { cx, cy - r * 0.75 }, { cx + r * 0.75, cy - r * 0.2 }, c);
        dl:AddRect({ cx - r * 0.55, cy - r * 0.2 }, { cx + r * 0.55, cy + r * 0.65 }, c, 0, 0, 2 * s);
        dl:AddLine({ cx - r * 0.55, cy + r * 0.2 }, { cx + r * 0.55, cy + r * 0.2 }, c, 2 * s);
    end,
    ptrade = function (dl, cx, cy, r, c, s)   -- two arrows, crossing
        dl:AddLine({ cx - r * 0.65, cy - r * 0.3 }, { cx + r * 0.65, cy - r * 0.3 }, c, 2 * s);
        dl:AddLine({ cx + r * 0.35, cy - r * 0.55 }, { cx + r * 0.65, cy - r * 0.3 }, c, 2 * s);
        dl:AddLine({ cx + r * 0.65, cy + r * 0.3 }, { cx - r * 0.65, cy + r * 0.3 }, c, 2 * s);
        dl:AddLine({ cx - r * 0.35, cy + r * 0.55 }, { cx - r * 0.65, cy + r * 0.3 }, c, 2 * s);
    end,
    auction = function (dl, cx, cy, r, c, s)   -- a gavel over a block
        dl:AddLine({ cx - r * 0.5, cy + r * 0.25 }, { cx + r * 0.1, cy - r * 0.35 }, c, 2.5 * s);
        dl:AddQuadFilled({ cx - r * 0.05, cy - r * 0.75 }, { cx + r * 0.25, cy - r * 0.45 }, { cx + r * 0.0, cy - r * 0.2 }, { cx - r * 0.3, cy - r * 0.5 }, c);
        dl:AddRectFilled({ cx - r * 0.1, cy + r * 0.45 }, { cx + r * 0.7, cy + r * 0.65 }, c);
    end,
    gearsets = function (dl, cx, cy, r, c, s)   -- a sword over a shield
        dl:AddRect({ cx - r * 0.55, cy - r * 0.45 }, { cx + r * 0.25, cy + r * 0.65 }, c, 4 * s, 0, 2 * s);
        dl:AddLine({ cx - r * 0.2, cy + r * 0.1 }, { cx + r * 0.7, cy - r * 0.75 }, c, 2.5 * s);
        dl:AddLine({ cx + r * 0.1, cy - r * 0.25 }, { cx + r * 0.35, cy }, c, 2 * s);
    end,
    settings = function (dl, cx, cy, r, c, s)
        dl:AddCircle({ cx, cy }, r * 0.3, c, 16, 2 * s);
        for k = 0, 7 do
            local an = k * math.pi / 4;
            dl:AddLine({ cx + math.cos(an) * r * 0.45, cy + math.sin(an) * r * 0.45 },
                { cx + math.cos(an) * r * 0.7, cy + math.sin(an) * r * 0.7 }, c, 3 * s);
        end
    end,
};
M.GLYPH = GLYPH;

M.MENU = {
    { id = 'character', label = 'Character', act = function () M.wm.toggle('character'); end, key = 'win_character' },
    { id = 'inventory', label = 'Inventory', act = function () M.wm.toggle('inventory'); end, key = 'win_inventory' },
    { id = 'armoury',   label = 'Armoury Chest', act = function ()
        if M.wm.isOpen('armoury') then M.wm.close('armoury'); else require('modules.ui.windows.armoury').show(); end
    end, key = 'win_armoury' },
    { id = 'actions',   label = 'Actions & Traits', act = function () M.wm.toggle('actions'); end, key = 'win_actions' },
    { id = 'journal',   label = 'Journal', act = function () M.wm.toggle('journal'); end, key = 'win_journal' },
    { id = 'currency',  label = 'Currency', act = function () M.wm.toggle('currency'); end, key = 'win_currency' },
    { id = 'map',       label = 'Map', act = function () M.wm.toggle('areamap'); end, key = 'win_map' },
    -- off the bar (bar = false), in its More windows list: the menu bar keeps its size
    { id = 'members',   label = 'Party Members', act = function () M.wm.toggle('members'); end, bar = false },
    { id = 'synth',     label = 'Synthesis', act = function () M.wm.toggle('synth'); end, bar = false },
    { id = 'search',    label = 'Search', act = function () M.wm.toggle('search'); end, bar = false },
    { id = 'bazaar',    label = 'Bazaar', act = function () M.wm.toggle('bazaar'); end, bar = false },
    { id = 'ptrade',    label = 'Trade', act = function () M.wm.toggle('ptrade'); end, bar = false },
    { id = 'auction',   label = 'Auction House', act = function () M.wm.toggle('auction'); end, bar = false },
    { id = 'gearsets',  label = 'Gear Set', act = function () M.wm.toggle('gearsets'); end, bar = false, key = 'win_gearsets' },
    { id = 'menu',      label = 'More windows', act = function () M.moreWindows(); end },
    { id = 'sysconfig', label = 'System Configuration', act = function () M.wm.toggle('sysconfig'); end },
    { id = 'settings',  label = 'xifui Settings', act = function () if M.openSettings then M.openSettings(); end end },
};

local function drawMenuBar(win)
    local s, dl = win.s, win.dl;
    local size, gap = 40 * s, 6 * s;
    local i = 0;
    for _, b in ipairs(M.MENU) do if b.bar ~= false then
        i = i + 1;
        local x = win.x + (i - 1) * (size + gap);
        imgui.SetCursorScreenPos({ x, win.y });
        local _, y, hover = W.hit('##mb' .. b.id, size, size);
        local open = b.id ~= 'menu' and M.wm.isOpen(b.id);
        theme.slot(dl, x, y, x + size, y + size, nil, hover);
        if open then dl:AddRect({ x, y }, { x + size, y + size }, theme.u32(theme.C.accent, 0.8), 5 * s, 0, 1.5 * s); end
        GLYPH[b.id](dl, x + size / 2, y + size / 2, size / 2, theme.u32((hover or open) and theme.C.accent or theme.C.text), s);
        if hover then
            local k = b.key and M.keys and M.keys.keyFor(b.key) or 0;
            W.tip({ { b.label, theme.C.title, 14, true }, k ~= 0 and { 'Key: ' .. require('modules.keys.dik').name(k), theme.C.dim, 12 } or '' });
        end
        if imgui.IsItemClicked(0) then b.act(); end
    end end
end

---The menu bar's More windows: a list of the windows that have no button on it.
function M.moreWindows()
    local items = {};
    for _, b in ipairs(M.MENU) do
        if b.bar == false then items[#items + 1] = { b.label, b.act }; end
    end
    require('modules.ui.widgets').openMenu('More windows', items);
    return items;
end

---How many buttons the menu bar has.
function M.barCount()
    local n = 0;
    for _, b in ipairs(M.MENU) do if b.bar ~= false then n = n + 1; end end
    return n;
end

function M.defs()
    return {
        { id = 'parameters', label = 'HP / MP / TP', hud = true, w = 420, h = 90, x = 0.5, anchorX = 0.5, y = 0.74, draw = drawParams },
        { id = 'target', label = 'Target', hud = true, w = 560, h = 78, x = 0.5, anchorX = 0.5, y = 0.05, draw = drawTarget,
          visible = function () return game.entity(game.targetIndex()) ~= nil; end },
        { id = 'party', label = 'Party List', hud = true, w = 440, h = ROW, x = 0.015, y = 0.30, draw = drawParty,
          height = function () return ROW * math.max(1, #game.party()); end },
        { id = 'castbar', label = 'Cast Bar', hud = true, w = 380, h = 64, x = 0.5, anchorX = 0.5, y = 0.66,
          draw = drawMyCast, visible = function () return M.myCast() ~= nil; end },
        -- drawn on the target bar (above its right end, as FFXIV's); shown or hidden on its own
        { id = 'targetcast', label = 'Target Cast Bar', hud = true, docked = 'target', w = 1, h = 1, x = 0.5, y = 0.05,
          draw = function () end, visible = function () return false; end },
        { id = 'menubar', label = 'Menu Bar', hud = true, w = M.barCount() * 46 - 6, h = 40, x = 0.985, anchorX = 1, y = 0.94, draw = drawMenuBar },
    };
end

return M;
