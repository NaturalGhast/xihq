--[[
* XIHQ - what stays on screen: your HP/MP/TP, your EXP, your buffs and debuffs, your cast bar, your target
* and its cast bar, your party, and the menu bar. HUD Layout (/xihq hudlayout) moves and sizes each of them.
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
    if not ok then print('[XIHQ] ' .. tostring(err)); end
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

---What became of a status's icon, for /xihq statuscheck: 'icon', 'no icon' (none loaded) or 'not tried'.
function M.statusIconState(id)
    local t = statusIcons[id];
    if t then return 'icon'; end
    if t == false then return 'no icon'; end
    return 'not tried';
end

M.PARAM_GAP = 14;       -- between the bars
M.PARAM_TAG = 19;       -- the strip over the bars (the tick sweeps and glows)
M.PARAM_BAR = 9;        -- a bar's height
M.PARAM_NUM = 24;       -- the numbers' size
M.PARAM_LABEL = 14;
M.PARAM_TAG_COL = { 1.00, 0.62, 0.20, 1 };

M.SJ_RESTRICTION = 157;   -- the status that turns your support job off

-- Your support job as last seen working, by main job: { sub, level }. Under SJ Restriction the game can say
-- you have none (job 0, level 0); this tells which it was.
local lastSub = {};
function M.forgetSub() lastSub = {}; end

---Your support job, for the EXP line: { job = 'WHM', level = 37 (0: not known), dim }, or nil with none.
---Shown by the job alone (its level can read 0); dimmed while it's restricted: SJ Restriction on you, or no
---level. Under SJ Restriction with the job read as none: the one last seen on this main job, its level then
---(else from jobLevel(id), the job's own level, as far as half your main's). buffs: your status ids
---(game.buffs()).
function M.subJob(me, buffs, jobLevel)
    if not me then return nil; end
    local restricted = false;
    for _, id in ipairs(buffs or {}) do if id == M.SJ_RESTRICTION then restricted = true; end end
    local sub, level = me.sub or 0, me.subLevel or 0;
    local main = me.job or 0;
    if sub ~= 0 and level > 0 and not restricted then
        lastSub[main] = { sub = sub, level = level };
    elseif sub == 0 and restricted and lastSub[main] then
        sub, level = lastSub[main].sub, lastSub[main].level;
    end
    if sub == 0 then return nil; end
    local j = game.job(sub);
    if j == '' then return nil; end
    if level <= 0 and lastSub[main] and lastSub[main].sub == sub then level = lastSub[main].level; end
    if level <= 0 and jobLevel then
        local ok, own = pcall(jobLevel, sub);
        own = ok and tonumber(own) or 0;
        if own > 0 then level = math.min(own, math.max(1, math.floor((me.level or 0) / 2))); end
    end
    return { job = j, level = level, dim = restricted or (me.subLevel or 0) <= 0 };
end

---Where the three bars go in a window w across (at 1080p): { x0, x1 } each, HP, MP, TP.
function M.paramSlots(x, w, s)
    local gap = M.PARAM_GAP * s;
    local bw = (w - gap * 2) / 3;
    local out = {};
    for i = 0, 2 do out[#out + 1] = { x + (bw + gap) * i, x + (bw + gap) * i + bw }; end
    return out;
end

M.PARAM_RIM = { 0.80, 0.62, 0.36, 1 };   -- the frame drawn when no pieces are imported

-- A bar's gauge: the imported track and gold frame (else drawn), with a bright fill, lighter along its top.
local function paramGauge(dl, x0, y0, x1, y1, frac, col, s)
    local P, h = theme.P, y1 - y0;
    frac = math.max(0, math.min(1, frac or 0));
    local framed = theme.hpiece(dl, P.gaugeTrack, x0, y0, x1, y1);
    if not framed then dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0.05, 0.05, 0.05 }, 0.9), h / 2); end
    if frac > 0 then
        local lit = { col[1] + (1 - col[1]) * 0.4, col[2] + (1 - col[2]) * 0.4, col[3] + (1 - col[3]) * 0.4, 1 };
        theme.gaugeFill(dl, x0, y0, x1, y1, frac, col, lit);   -- a capsule inside the frame's opening, cut at frac
    end
    if framed then
        theme.hpiece(dl, P.gaugeFrame, x0 - h * 0.15, y0 - h * 0.25, x1 + h * 0.15, y1 + h * 0.25);
    else
        dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32(M.PARAM_RIM), h / 2, 0, 1.2 * s);
    end
end
M.paramGauge = paramGauge;

-- One bar: thin and framed, its name small under its left end and the value large beside the name.
-- ticks: marks across it (TP's 1000 and 2000).
local function paramBar(dl, x0, x1, y, label, value, frac, col, s, ticks)
    local h = M.PARAM_BAR * s;
    paramGauge(dl, x0, y, x1, y + h, frac, col, s);
    for k = 1, (ticks or 1) - 1 do
        local tx = x0 + (x1 - x0) * k / ticks;
        dl:AddLine({ tx, y + 1 * s }, { tx, y + h - 1 * s }, theme.u32({ 0, 0, 0 }, 0.75), 1.5 * s);
    end
    local ny = y + h + 2 * s;
    W.text(dl, x0 + 4 * s, ny + (M.PARAM_NUM - M.PARAM_LABEL) * 0.62 * s, label, theme.C.text, M.PARAM_LABEL, 'number');
    W.text(dl, x0 + 34 * s, ny, tostring(value), theme.C.title, M.PARAM_NUM, 'number');
end

local function drawParams(win)
    local s, dl = win.s, win.dl;
    local me = game.me();
    if not me then return; end
    local y = win.y + M.PARAM_TAG * s;
    local at = M.paramSlots(win.x, win.w, s);
    paramBar(dl, at[1][1], at[1][2], y, 'HP', me.hp, me.hpp / 100, me.hpp <= 25 and theme.C.bad or theme.C.hp, s);
    paramBar(dl, at[2][1], at[2][2], y, 'MP', me.mp, me.mpp / 100, theme.C.mp, s);
    paramBar(dl, at[3][1], at[3][2], y, 'TP', me.tp, math.min(me.tp, 3000) / 3000,
        me.tp >= M.TP_READY and M.TP_READY_COL or M.TP_COL, s, 3);
    -- Regen / Refresh / Regain: each on its own bar
    local bars = { hp = at[1], mp = at[2], tp = at[3] };
    for _, t in ipairs(M.tickTimers()) do
        local b = bars[t.stat];
        if b then M.barTick(dl, b[1], b[2], y, M.PARAM_BAR * s, t, M.tickCol(t.key), s); end
    end
end

-- ---------------------------------------------------------------- tick timers
-- When the next ticks land (ticks.lua). Regen, Refresh and Regain on their bars: a thin line over the bar
-- sweeping toward the next tick, a short glow round the bar when it lands (every source on a bar shares the
-- server's one beat). Resting: a ring left of the bars (its own HUD element). Each can be turned off
-- (settings.ui.tick_rest / tick_regen / tick_refresh / tick_regain).

local ticks = require('modules.ui.ticks');
M.TICK_ITEM, M.TICK_R = 46, 13;     -- the rest ring's box width; its radius (1080p px)
M.TICK_REST_COL = { 1.00, 0.88, 0.55, 1 };
M.TICK_LINE = 2;                    -- the sweep's thickness
M.TICK_PULSE = 0.6;                 -- how long a tick's glow lasts (s)

---Each kind's colour: rest gold, the rest their bar's (HP, MP, TP).
function M.tickCol(key)
    if key == 'regen' then return theme.C.hp; end
    if key == 'refresh' then return theme.C.mp; end
    if key == 'regain' then return M.TP_COL; end
    return M.TICK_REST_COL;
end

---Whether a kind's indicator is on (settings.ui.tick_<key>; on unless turned off).
function M.tickOn(key)
    local S = require('modules.ui.wm').S;
    return not (type(S) == 'table' and rawget(S, 'tick_' .. key) == false);
end

---What's ticking, those turned off left out.
function M.tickTimers()
    local out = {};
    for _, t in ipairs(ticks.poll()) do if M.tickOn(t.key) then out[#out + 1] = t; end end
    return out;
end

---The rest timer, when resting and it's on.
function M.restTimer()
    for _, t in ipairs(M.tickTimers()) do if t.key == 'rest' then return t; end end
    return nil;
end

---The seconds left as shown in the ring: "7", "1" (up), "" when not known.
function M.tickText(left)
    if not left then return ''; end
    return tostring(math.max(1, math.ceil(left - 0.05)));
end

---A bar's tick: a thin line just over its frame, from its left toward the next tick (frac of its width), and
---for a moment after a tick a glow round the bar. The numbers under the bar are left clear.
function M.barTick(dl, x0, x1, y, h, t, col, s)
    local frame = h * 0.25;                       -- the imported frame stands this far above the bar
    local ly1 = y - frame - 1 * s;
    local ly0 = ly1 - M.TICK_LINE * s;
    if t.left and t.frac then
        local a = t.sure and 0.8 or 0.35;
        local lit = { col[1] + (1 - col[1]) * 0.35, col[2] + (1 - col[2]) * 0.35, col[3] + (1 - col[3]) * 0.35 };
        dl:AddRectFilled({ x0, ly0 }, { x1, ly1 }, theme.u32({ 0, 0, 0 }, 0.35), M.TICK_LINE * s);
        local fx = x0 + (x1 - x0) * math.max(0, math.min(1, t.frac));
        if fx > x0 + 0.5 then dl:AddRectFilled({ x0, ly0 }, { fx, ly1 }, theme.u32(lit, a), M.TICK_LINE * s); end
    end
    if t.pulse and t.pulse >= 0 and t.pulse < M.TICK_PULSE then
        local k = 1 - t.pulse / M.TICK_PULSE;
        local g = 2 * s * (1 + (1 - k));
        dl:AddRect({ x0 - g, y - frame - g * 0.5 }, { x1 + g, y + h + frame + g * 0.5 }, theme.u32(col, 0.55 * k),
            (h + 2 * frame) / 2 + g, 0, 2 * s);
    end
end

---A ring at cx, cy filled frac of the way round from the top, clockwise.
function M.tickRing(dl, cx, cy, r, frac, col, sure, s)
    local n = 32;
    dl:AddCircleFilled({ cx, cy }, r, theme.u32({ 0.03, 0.03, 0.03 }, 0.72), n);
    dl:AddCircle({ cx, cy }, r, theme.u32({ 0.35, 0.30, 0.22 }, 0.9), n, 1.6 * s);
    frac = math.max(0, math.min(1, frac or 0));
    if frac <= 0 then return; end
    local c = theme.u32(col, sure and 1 or 0.45);
    local segs = math.max(1, math.ceil(n * frac));
    local px, py;
    for i = 0, segs do
        local a = -math.pi / 2 + 2 * math.pi * frac * (i / segs);
        local x, y = cx + math.cos(a) * r, cy + math.sin(a) * r;
        if px then dl:AddLine({ px, py }, { x, y }, c, 2.6 * s); end
        px, py = x, y;
    end
end

-- Resting: "Rest" over a ring filling toward the next heal, the seconds left in it.
local function drawRest(win)
    local s, dl = win.s, win.dl;
    local t = M.restTimer();
    if not t then return; end
    local cx = win.x + win.w / 2;
    local col = M.tickCol('rest');
    W.textCentre(dl, cx, win.y + 2 * s, t.label, col, 12, 'label');
    local cy = win.y + (M.PARAM_TAG + 17) * s;
    M.tickRing(dl, cx, cy, M.TICK_R * s, t.frac, col, t.sure, s);
    if t.pulse and t.pulse < M.TICK_PULSE then
        dl:AddCircle({ cx, cy }, (M.TICK_R + 2 + 3 * t.pulse / M.TICK_PULSE) * s,
            theme.u32(col, 0.6 * (1 - t.pulse / M.TICK_PULSE)), 32, 2 * s);
    end
    local txt = M.tickText(t.left);
    if txt ~= '' then
        local tw, th = W.measure(txt, 14, 'number');
        W.text(dl, cx - tw / 2, cy - th / 2, txt, { 1, 1, 1, 1 }, 14, 'number');
    end
end

-- ---------------------------------------------------------------- experience

M.EXP_LO, M.EXP_HI = { 0.98, 0.42, 0.05, 1 }, { 1.00, 0.76, 0.28, 1 };
M.LIMIT_LO, M.LIMIT_HI = { 0.10, 0.55, 0.95, 1 }, { 0.40, 0.90, 1.00, 1 };
M.CAP_LO, M.CAP_HI = { 0.13, 0.62, 0.62, 1 }, { 0.30, 0.85, 0.80, 1 };   -- at the level cap: full, teal
M.LIMIT_MAX = 10000;    -- limit points to a merit point
M.CAP_DEFAULT = 99;

-- The top level: 99, or what the server's profile sets where XIHQ can't read the server's files
-- (lib/serverprofile: an era server's 75). XI: Forever Offline's own MAX_LEVEL is not it: that only shuts the
-- limit break quests, and a character whose limit is higher still levels past it (the game sends the EXP to
-- the next level, as the Character window shows).
function M.levelCap()
    local ok, files, cap = pcall(function ()
        local sp = require('lib.serverprofile');
        return sp.active().serverFiles, sp.rule('level_cap', M.CAP_DEFAULT);
    end);
    if ok and not files and tonumber(cap) then return tonumber(cap); end
    return M.CAP_DEFAULT;
end

---A number with thousands marked: 111404 -> "111,404".
function M.commas(n)
    local t = tostring(math.floor(tonumber(n) or 0));
    local neg = t:sub(1, 1) == '-';
    if neg then t = t:sub(2); end
    local out = t:reverse():gsub('(%d%d%d)', '%1,'):reverse();
    if out:sub(1, 1) == ',' then out = out:sub(2); end
    return (neg and '-' or '') .. out;
end

---What the EXP bar shows: { job, level, sub, label ('EXP' or 'LP'), cur, need, frac, extra, capped } or nil
---(sub: M.subJob's).
---With limit points on (the game's Limit Mode): limit points to the next merit point, and your merits.
---At the level cap with them off: capped (a full bar, "EXP -/-").
function M.expInfo()
    local me = game.me();
    if not me then return nil; end
    local p = AshitaCore:GetMemoryManager():GetPlayer();
    local function num(fn)
        local ok, v = pcall(function () return p[fn](p); end);
        return (ok and type(v) == 'number') and v or 0;
    end
    local okM, mode = pcall(function () return p:GetIsLimitModeEnabled(); end);
    local out = { job = game.job(me.job), level = me.level };
    pcall(function () out.sub = M.subJob(me, game.buffs(), function (j) return p:GetJobLevel(j); end); end);
    if okM and (mode == true or mode == 1) then
        out.label, out.cur, out.need = 'LP', num('GetLimitPoints'), M.LIMIT_MAX;
        local merits, most = num('GetMeritPoints'), num('GetMeritPointsMax');
        out.extra = most > 0 and ('Merits %d/%d'):format(merits, most) or ('Merits %d'):format(merits);
    else
        -- the game's own numbers (the Character window's); capped when it sends no EXP to a next level, or at
        -- the top level
        out.label, out.cur, out.need = 'EXP', num('GetExpCurrent'), num('GetExpNeeded');
        if out.need <= 0 or me.level >= M.levelCap() then
            out.cur, out.need, out.capped, out.frac = 0, 0, true, 1;
            return out;
        end
    end
    out.frac = out.need > 0 and math.max(0, math.min(1, out.cur / out.need)) or 0;
    return out;
end

---The EXP bar's empty track (the part still to earn): the theme's dark, muted blue.
function M.expTrack()
    return theme.C.expTrack or { 0.11, 0.19, 0.33, 0.88 };
end

---The EXP bar's fill, frac of x0..x1, shaded lo to hi across it; its ends round inside the bar's rim.
function M.expFill(dl, x0, y0, x1, y1, frac, lo, hi, s)
    local fx = x0 + (x1 - x0) * math.max(0, math.min(1, frac or 0));
    theme.hGradientFill(dl, x0, y0, x1, y1, 2 * s, lo, hi, fx, fx);
end

local function drawExp(win)
    local s, dl = win.s, win.dl;
    local k = M.expInfo();
    if not k then return; end
    local x0, x1 = win.x, win.x + win.w;
    local y0, y1 = win.y + 2 * s, win.y + 6 * s;
    -- the part still to earn: the theme's muted blue track (theme.C.expTrack)
    dl:AddRectFilled({ x0, y0 - 1 * s }, { x1, y1 + 1 * s }, theme.u32(M.expTrack()), 2 * s);
    if k.frac > 0 then
        local lo, hi = M.EXP_LO, M.EXP_HI;
        if k.capped then lo, hi = M.CAP_LO, M.CAP_HI; elseif k.label == 'LP' then lo, hi = M.LIMIT_LO, M.LIMIT_HI; end
        M.expFill(dl, x0, y0, x1, y1, k.frac, lo, hi, s);
    end
    dl:AddRect({ x0, y0 - 1 * s }, { x1, y1 + 1 * s }, theme.u32({ 0, 0, 0 }, 0.8), 2 * s, 0, 1 * s);
    local ty, x = y1 + 4 * s, x0 + 2 * s;
    local parts = M.expParts(k, x1 - x0 - 4 * s, s);
    for _, p in ipairs(parts) do
        x = x + (p.gap or 0) * s;
        W.text(dl, x, ty + (p.dy or 0) * s, p.text, p.col, p.size, p.face);
        x = x + W.measure(p.text, p.size, p.face) + (p.tight and 1 or 4) * s;
    end
end

-- How dim a restricted support job is drawn.
M.SUB_DIM = 0.4;

---The EXP line's pieces, left to right, fitting in w (screen px at size s): { text, col, size, face, dy, gap,
---tight }. "SMN Lv 75 /WHM37  EXP 36,799/44,000  Merits 3/30"; the support job after the main (dimmed while
---restricted). Too narrow: the merits go first, then the "Lv" and "EXP" / "LP" labels.
function M.expParts(k, w, s)
    s = s or 1;
    local sub = k.sub;
    local subCol = M.PARAM_TAG_COL;
    if sub and sub.dim then subCol = { subCol[1], subCol[2], subCol[3], M.SUB_DIM }; end
    local function build(lv, label, extra)
        local out = {};
        local function add(p) out[#out + 1] = p; end
        add({ text = k.job, col = theme.C.title, size = 14, face = true });
        if lv then add({ text = 'Lv', col = theme.C.dim, size = 11, face = 'label', dy = 2 }); end
        add({ text = tostring(k.level), col = theme.C.title, size = 14, face = true });
        if sub then
            local known = (sub.level or 0) > 0;
            add({ text = '/' .. sub.job, col = subCol, size = 13, face = true, dy = 1, gap = 2, tight = known });
            if known then add({ text = tostring(sub.level), col = subCol, size = 13, face = true, dy = 1 }); end
        end
        local nums = k.capped and '-/-' or ('%s/%s'):format(M.commas(k.cur), M.commas(k.need));
        if label then
            add({ text = k.label, col = theme.C.dim, size = 11, face = 'label', dy = 2, gap = 10 });
            add({ text = nums, col = theme.C.title, size = 14, face = true });
        else
            add({ text = nums, col = theme.C.title, size = 14, face = true, gap = 10 });
        end
        if extra and k.extra then add({ text = k.extra, col = theme.C.dim, size = 13, gap = 10 }); end
        return out;
    end
    local function width(parts)
        local total = 0;
        for _, p in ipairs(parts) do
            total = total + (p.gap or 0) * s + W.measure(p.text, p.size, p.face) + (p.tight and 1 or 4) * s;
        end
        return total;
    end
    local tries = { { true, true, true }, { true, true, false }, { false, true, false }, { false, false, false } };
    local parts;
    for _, t in ipairs(tries) do
        parts = build(t[1], t[2], t[3]);
        if not w or width(parts) <= w then return parts, width(parts); end
    end
    return parts, width(parts);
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
local bareSince;   -- when the game's bar came up with no cast the server started

function M.myCast()
    local okP, frac = pcall(game.castProgress);
    if not okP then frac = nil; end
    local me = myServerId();
    local c = casting.of(me);
    if c or not frac then bareSince = nil; end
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
        if c.kind == 'ra' and not c.est and not frac then return nil; end   -- a ranged attack: while the game shows one
        if frac or casting.clock() - c.start < (c.est or 0) + casting.GRACE then
            return { name = c.name, frac = shown, left = left, cast = c };
        end
        return nil;
    end
    local l = landed(me);
    if l ~= nil then return l or nil; end
    if casting.wasRefused(frac) or not frac then return nil; end   -- refused: no bar
    -- the game shows its bar as you ask, before the server starts the cast or refuses it: wait for its word
    bareSince = bareSince or casting.clock();
    if casting.clock() - bareSince < casting.HOLD then return nil; end
    -- the game's bar is up and no packet said what for: what you just asked for (an item, say)
    local ask = casting.recentAsk();
    if ask then return { name = ask.name, frac = frac, left = nil, cast = ask }; end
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

---A party member's cast now (as myCast: yours is your cast bar's), or nil.
function M.memberCast(p)
    if p.slot == 0 then return M.myCast(); end
    local id = p.serverId;
    if not id or id == 0 then return nil; end
    local c = casting.of(id);
    if not c then return landed(id) or nil; end
    if c.interrupted then return { name = c.name, frac = c.stopped or 0, left = 0, cast = c, interrupted = true }; end
    local left, shown = casting.remaining(c, nil, false);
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

---A setting of XIHQ's (settings.ui), true or not.
local function setting(key)
    local S = require('modules.ui.wm').S;
    return type(S) == 'table' and rawget(S, key) == true;
end
M.setting = setting;

---A status's tooltip: its name, then what it does (and "Yours" on someone else's that you put there).
function M.statusTip(st)
    local name, desc = game.buffName(st.id), game.buffDesc(st.id);
    local lines = {};
    if name ~= '' then lines[#lines + 1] = { name, theme.C.title, 15, true }; end
    if desc ~= '' and desc ~= name then lines[#lines + 1] = { desc, theme.C.text, 13, wrap = true }; end
    if #lines == 0 then lines[1] = { ('Status %d'):format(st.id), theme.C.title, 15, true }; end
    if st.mine and not st.self then lines[#lines + 1] = { 'Yours', theme.C.dim, 12 }; end
    if st.noEnd then lines[#lines + 1] = { 'No end', theme.C.dim, 12 }; end   -- the server holds it with no end
    return lines;
end

-- ---------------------------------------------------------------- your buffs and debuffs

M.STATUS_SIZE, M.STATUS_PER_ROW = 24, 10;
M.STATUS_ROW = M.STATUS_SIZE + 14;    -- an icon and its time under it
M.STATUS_ROW_GAP = 2;

---Your buffs or your debuffs ('buffs' / 'debuffs'), in the game's order with their time left.
function M.myStatuses(which)
    local good, bad = statuses.split();
    return which == 'debuffs' and bad or good;
end

---How tall the Buffs or Debuffs window is with n statuses (at 1080p): a row for each ten, at least one.
function M.statusWinHeight(n)
    local rows = math.max(1, math.ceil((n or 0) / M.STATUS_PER_ROW));
    return rows * M.STATUS_ROW + (rows - 1) * M.STATUS_ROW_GAP;
end

function M.statusWinWidth() return M.STATUS_PER_ROW * (M.STATUS_SIZE + 3) - 3; end

local function drawStatusWin(win, which)
    local list = M.myStatuses(which);
    local per = M.STATUS_PER_ROW;
    for r = 0, math.ceil(#list / per) - 1 do
        local row = {};
        for i = r * per + 1, math.min(#list, r * per + per) do row[#row + 1] = list[i]; end
        M.drawStatuses(win.dl, win.x, win.y + r * (M.STATUS_ROW + M.STATUS_ROW_GAP) * win.s, win.w, row, M.STATUS_SIZE, win.s);
    end
end

---A row of status icons, the time left under each (FFXIV's "28s"); a tip with its name. Returns how many fit.
---inside: the time over the icon's foot instead (the party list's, with its TP gauge under the icons).
function M.drawStatuses(dl, x, y, maxW, list, size, s, inside)
    local isz, gap = size * s, (inside and 2 or 3) * s;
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
            local name = game.buffName(st.id);
            if name == '' then name = game.buffDesc(st.id); end
            W.textCentre(dl, bx + isz / 2, y + isz * 0.22, name ~= '' and name:sub(1, 2) or tostring(st.id), theme.C.title, 11, true);
        end
        local t = statuses.fmt(st.left);
        if t ~= '' and inside then
            local ty, o = y + isz - 11 * s, math.max(1, math.floor(s + 0.5));
            for _, d in ipairs({ { -o, 0 }, { o, 0 }, { 0, -o }, { 0, o } }) do
                W.textCentre(dl, bx + isz / 2 + d[1], ty + d[2], t, { 0, 0, 0, 0.85 }, 11, true, false);
            end
            W.textCentre(dl, bx + isz / 2, ty, t, M.STATUS_TIME, 11, true, false);
        elseif t ~= '' then
            W.textCentre(dl, bx + isz / 2, y + isz, t, M.STATUS_TIME, size >= 22 and 12 or 11, true);
        end
        if mx >= bx and mx <= bx + isz and my >= y and my <= y + isz then
            W.tip(M.statusTip(st));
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
            theme.roundFill(dl, x0, y0, x1, y1, 2 * s, M.INTERRUPTED_COL, { cut = { x0, y0, fx, y1 } });
        else
            theme.hGradientFill(dl, x0, y0, x1, y1, 2 * s, { 0.98, 0.70, 0.36, 1 }, M.CAST_FILL, fx, fx);
        end
    end
    dl:AddRect({ x0 - 1 * s, y0 - 1 * s }, { x1 + 1 * s, y1 + 1 * s }, theme.u32(frame), 2.5 * s, 0, 1.6 * s);
end
M.targetGauge = targetGauge;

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
-- A Mog House's door, the game's own target (no entity): its name ("Door: Back to Town") as a target's.
local function ownName()
    local okT, t = pcall(require, 'modules.targeting.init');
    if not okT then return nil; end
    local ok, n = pcall(t.gameOwnName);
    return ok and n or nil;
end
M.ownName = ownName;

local function drawTarget(win)
    local s, dl = win.s, win.dl;
    local e = game.entity(game.targetIndex());
    if not e then
        local own = ownName();
        if own then outlined(dl, win.x + 2 * s, win.y + 6 * s, own, theme.C.title, 18, true); end
        return;
    end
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

-- FFXIV's party list: a header (FULL PARTY), then a row each: the job's icon in a frame of its role's colour,
-- the party slot's number, Lv and the name; under the name a thin HP bar with the HP under its right end and
-- a shorter MP bar with the MP; to the right the statuses, and under them a thin TP gauge (as FFXIV's own
-- list carried TP, in its Heavensward days). The other parties of an alliance follow, smaller.
M.PARTY_HEAD = 22;      -- the header's strip
M.PARTY_ROW = 54;
M.PARTY_LEAD = 12;      -- room at the left for the targeted member's arrow
M.PARTY_MAIN = 274;     -- the arrow, icon, name, HP / MP and TP under them; the statuses to the right
M.ALLY_HEAD, M.ALLY_ROW = 20, 24;
M.PARTY_CAST_AT = 0.45;  -- a member's cast: from this far along HP-to-MP, on the name's line
local ROW = M.PARTY_ROW;

---A party member's statuses as the party list shows them (only yours, if so set). Your own row: your list,
---whatever your server id reads as (it can be 0 alone).
function M.memberStatuses(p)
    if p.slot == 0 then return statuses.mine(); end   -- everything on you is yours to see
    return statuses.of(p.serverId, { mine = setting('party_status_mine_only') });
end

-- TP: 0 to 3000; at 1000 a weapon skill is ready (each 1000 more is a stronger one).
M.TP_MAX, M.TP_READY = 3000, 1000;
M.TP_READY_COL = { 1.00, 0.80, 0.36, 1 };
M.TP_COL = { 0.55, 0.78, 1.00, 1 };
M.PARTY_HP = { 0.80, 0.93, 0.98, 1 };       -- FFXIV's pale bars
M.PARTY_HP_LOW = { 1.00, 0.52, 0.40, 1 };
M.PARTY_MP = { 0.97, 0.68, 0.86, 1 };

---How a TP gauge shows tp: { frac, ready, col, numCol }.
function M.tpLook(tp)
    tp = math.max(0, tonumber(tp) or 0);
    local ready = tp >= M.TP_READY;
    return {
        frac = math.min(tp, M.TP_MAX) / M.TP_MAX, ready = ready,
        col = ready and M.TP_READY_COL or M.TP_COL,
        numCol = ready and M.TP_READY_COL or theme.C.dim,
    };
end

-- ---------------------------------------------------------------- roles and job icons

-- The frame round a job's icon, by its role in FFXI's parties: tanks blue, healers green (the jobs that keep
-- a party standing with cures and refresh), everyone else red, as FFXIV's tank / healer / DPS.
M.ROLES = {
    PLD = 'tank', RUN = 'tank', NIN = 'tank',
    WHM = 'healer', SCH = 'healer', RDM = 'healer', GEO = 'healer',
};
M.ROLE_COL = {
    tank   = { 0.36, 0.58, 0.98, 1 },
    healer = { 0.40, 0.78, 0.40, 1 },
    dps    = { 0.86, 0.32, 0.30, 1 },
    none   = { 0.55, 0.55, 0.55, 1 },
};

---A job's role: 'tank', 'healer', 'dps', or 'none' (no job known).
function M.role(job)
    local tag = game.job(job);
    if tag == '' then return 'none'; end
    return M.ROLES[tag] or 'dps';
end

-- Each job's glyph on FFXIV's job icon sheet (PVPClassJobIcon: 5 across, 112 high-resolution pixels each), by
-- look: { row, column } from 0. RUN takes the gunblade's, GEO the astrolabe's (a luopan), BST the axes,
-- PUP the fist.
M.JOB_GLYPH = {
    WAR = { 1, 4 }, MNK = { 1, 3 }, WHM = { 2, 2 }, BLM = { 2, 3 }, RDM = { 4, 3 }, THF = { 3, 2 },
    PLD = { 1, 2 }, DRK = { 4, 0 }, BST = { 0, 2 }, BRD = { 2, 1 }, RNG = { 0, 4 }, SAM = { 4, 2 },
    NIN = { 3, 3 }, DRG = { 2, 0 }, SMN = { 3, 0 }, BLU = { 4, 4 }, COR = { 3, 4 }, PUP = { 0, 1 },
    DNC = { 5, 1 }, SCH = { 3, 1 }, GEO = { 2, 4 }, RUN = { 5, 0 },
};
M.GLYPH_SHEET, M.GLYPH_CELL = 1024, 112;

---Where a job's glyph is on the sheet: u0, v0, u1, v1 (nil for no job).
function M.jobGlyphUV(job)
    local g = M.JOB_GLYPH[game.job(job)];
    if not g then return nil; end
    local c, n = M.GLYPH_CELL / M.GLYPH_SHEET, M.GLYPH_SHEET;
    local pad = 4 / n;
    return g[2] * c + pad, g[1] * c + pad, (g[2] + 1) * c - pad, (g[1] + 1) * c - pad;
end

-- FFXIV's job glyphs, when its look is imported (false when not).
local function glyphSheet()
    if not theme.ready then return false; end
    local ok, t = pcall(function ()
        return gfx.file(AshitaCore:GetInstallPath() .. 'config\\addons\\xihq\\xiv\\tex\\PVPClassJobIcon.png');
    end);
    return ok and t or false;
end

---A job's icon: a dark tile framed in its role's colour, FFXIV's glyph for it in gold (its tag when FFXIV's
---look isn't imported). a: how opaque (members elsewhere are faded).
function M.jobIcon(dl, x0, y0, size, job, s, a)
    a = a or 1;
    local x1, y1 = x0 + size, y0 + size;
    local col = M.ROLE_COL[M.role(job)];
    local r = 5 * s;
    dl:AddRect({ x0 - 1.5 * s, y0 - 1.5 * s }, { x1 + 1.5 * s, y1 + 1.5 * s }, theme.u32(col, 0.30 * a), r + 1.5 * s, 0, 2 * s);
    local top = mix({ 0.20, 0.19, 0.18, 1 }, col, 0.22);
    local bot = mix({ 0.05, 0.05, 0.05, 1 }, col, 0.12);
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32(bot, 0.95 * a), r);
    dl:AddRectFilledMultiColor({ x0 + 2 * s, y0 + 2 * s }, { x1 - 2 * s, y0 + size * 0.55 },
        theme.u32(top, 0.9 * a), theme.u32(top, 0.9 * a), theme.u32(bot, 0), theme.u32(bot, 0));
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32(col, a), r, 0, 1.6 * s);
    local sheet = glyphSheet();
    local u0, v0, u1, v1 = M.jobGlyphUV(job);
    if sheet and u0 then
        local inset = size * 0.12;
        dl:AddImage(sheet.ptr, { x0 + inset, y0 + inset }, { x1 - inset, y1 - inset }, { u0, v0 }, { u1, v1 },
            theme.u32({ 1, 1, 1 }, a));
    else
        local tag = game.job(job);
        W.textCentre(dl, (x0 + x1) / 2, y0 + size / 2 - 7 * s, tag ~= '' and tag or '?', { theme.C.gold[1], theme.C.gold[2], theme.C.gold[3], a },
            11, true);
    end
end

-- ---------------------------------------------------------------- the pieces of a row

-- A thin party bar: FFXIV's framed gauge when imported, drawn in its colours otherwise.
local BAR_FRAME = { 'PartyList', 1, 1 };
local function partyBar(dl, x0, y0, x1, y1, frac, col, s, a)
    a = a or 1;
    frac = math.max(0, math.min(1, frac or 0));
    local h = y1 - y0;
    -- the frame's inner bar is 7.5 of its 16 pixels high, from 4.5 down, and 4 in from each end
    local H = h * 16 / 7.5;
    local fy0 = y0 - H * 4.5 / 16;
    local inset = H * 4 / 16;
    if theme.piece(dl, BAR_FRAME, x0 - inset, fy0, x1 + inset, fy0 + H, theme.u32({ 1, 1, 1 }, a)) == false then
        dl:AddRectFilled({ x0 - 1 * s, y0 - 1 * s }, { x1 + 1 * s, y1 + 1 * s }, theme.u32({ 0.02, 0.08, 0.16 }, 0.85 * a), 2 * s);
        dl:AddRect({ x0 - 1.5 * s, y0 - 1.5 * s }, { x1 + 1.5 * s, y1 + 1.5 * s }, theme.u32({ 0.40, 0.72, 0.95 }, 0.75 * a), 2 * s, 0, 1 * s);
    end
    if frac > 0 then
        local fx = x0 + (x1 - x0) * frac;
        dl:AddRectFilled({ x0, y0 }, { fx, y1 }, theme.u32(col, a));
        dl:AddRectFilled({ x0, y0 }, { fx, y0 + h * 0.4 }, theme.u32({ 1, 1, 1 }, 0.35 * a));
    end
end
M.partyBar = partyBar;

-- Text with a dark rim, right-aligned at x (FFXIV's numbers under its bars).
local function rimRight(dl, x, y, text, col, size, bold)
    local w = W.measure(text, size, bold);
    outlined(dl, x - w, y, text, col, size, bold);
end

---text, cut with "..." to fit w at a size (FFXIV's long names).
function M.fit(text, w, size, bold)
    text = text or '';
    if W.measure(text, size, bold) <= w then return text; end
    local n = #text;
    while n > 1 and W.measure(text:sub(1, n) .. '...', size, bold) > w do n = n - 1; end
    return text:sub(1, n) .. '...';
end

-- The party slot's number: a small gold square, the digit on it. Yours: dark, in an orange frame (FFXIV's).
local function slotBadge(dl, x0, y0, n, s, a, own)
    local sz = 14 * s;
    if own then
        dl:AddRectFilled({ x0, y0 }, { x0 + sz, y0 + sz }, theme.u32({ 0.16, 0.10, 0.05 }, 0.9 * a), 2.5 * s);
        dl:AddRect({ x0 - 0.5 * s, y0 - 0.5 * s }, { x0 + sz + 0.5 * s, y0 + sz + 0.5 * s }, theme.u32({ 1.00, 0.60, 0.15 }, a), 3 * s, 0, 1.8 * s);
    else
        dl:AddRectFilled({ x0, y0 }, { x0 + sz, y0 + sz }, theme.u32({ 0.86, 0.56, 0.16 }, a), 2.5 * s);
        dl:AddRectFilledMultiColor({ x0 + 1 * s, y0 + 1 * s }, { x0 + sz - 1 * s, y0 + sz * 0.5 },
            theme.u32({ 1, 0.86, 0.50 }, 0.8 * a), theme.u32({ 1, 0.86, 0.50 }, 0.8 * a), theme.u32({ 1, 0.8, 0.4 }, 0), theme.u32({ 1, 0.8, 0.4 }, 0));
        dl:AddRect({ x0, y0 }, { x0 + sz, y0 + sz }, theme.u32({ 0.45, 0.25, 0.05 }, a), 2.5 * s, 0, 1 * s);
    end
    W.textCentre(dl, x0 + sz / 2, y0 - 1 * s, tostring(n), { 1, 1, 1, a }, 13, true);
end

-- The targeted member's mark at the row's left edge: FFXIV's blue arrow.
local function targetArrow(dl, x, cy, s)
    local h, w = 9 * s, 10 * s;
    dl:AddTriangleFilled({ x, cy }, { x + w, cy - h }, { x + w, cy + h }, theme.u32({ 0.30, 0.62, 1.00 }, 0.35));
    dl:AddTriangleFilled({ x + 2 * s, cy }, { x + w, cy - h + 3 * s }, { x + w, cy + h - 3 * s }, theme.u32({ 0.55, 0.82, 1.00 }));
    dl:AddTriangle({ x + 2 * s, cy }, { x + w, cy - h + 3 * s }, { x + w, cy + h - 3 * s }, theme.u32({ 0.05, 0.20, 0.45 }), 1 * s);
end

-- FFXIV's name display, for the party list (settings.ui.party_names): Full Name, Surname Abbreviated,
-- Forename Abbreviated, Initials.
M.NAME_MODES = {
    { 'full', 'Full Name' }, { 'surname', 'Surname Abbreviated' }, { 'forename', 'Forename Abbreviated' }, { 'initials', 'Initials' },
};

---A name as the party list shows it in a mode ('full' and nil: as it is). FFXI's names are one word: they
---stay whole but for Initials ("N."); Trusts' names are always whole ("Shantotto II" is not a forename and
---a surname).
function M.displayName(name, mode, trust)
    name = name or '';
    if trust or not mode or mode == 'full' then return name; end
    local first, rest = name:match('^(%S+)%s+(.+)$');
    if not first then
        if mode == 'initials' and name ~= '' then return name:sub(1, 1) .. '.'; end
        return name;
    end
    local last = rest:match('(%S+)$');
    if mode == 'surname' then return first .. ' ' .. last:sub(1, 1) .. '.'; end
    if mode == 'forename' then return first:sub(1, 1) .. '. ' .. rest; end
    if mode == 'initials' then return first:sub(1, 1) .. '. ' .. last:sub(1, 1) .. '.'; end
    return name;
end

local function nameMode()
    local S = require('modules.ui.wm').S;
    local v = type(S) == 'table' and rawget(S, 'party_names') or nil;
    return type(v) == 'string' and v or 'full';
end

-- The party leader's mark: FFXIV's blue L, drawn when it isn't imported.
local LEADER = { 'PartyList', 4, 3 };
local function leaderMark(dl, x, y, s)
    local sz = 14 * s;
    if theme.piece(dl, LEADER, x, y, x + sz, y + sz) then return; end
    dl:AddRectFilled({ x, y }, { x + sz, y + sz }, theme.u32({ 0.05, 0.25, 0.45 }, 0.9), 2 * s);
    local c = theme.u32({ 0.85, 0.95, 1 });
    dl:AddLine({ x + 4 * s, y + 3 * s }, { x + 4 * s, y + sz - 3.5 * s }, c, 2 * s);
    dl:AddLine({ x + 3.2 * s, y + sz - 3.5 * s }, { x + sz - 3 * s, y + sz - 3.5 * s }, c, 2 * s);
end

-- The glow round the targeted member's icon: FFXIV's, or drawn.
local TARGET_GLOW = { 'PartyList', 7, 3 };
local function targetGlow(dl, x0, y0, x1, y1, s)
    local g = (x1 - x0) * 0.55;   -- the rim sits a little out from the middle of its glow
    if theme.piece(dl, TARGET_GLOW, x0 - g, y0 - g, x1 + g, y1 + g) then return; end
    dl:AddRect({ x0 - 2 * s, y0 - 2 * s }, { x1 + 2 * s, y1 + 2 * s }, theme.u32({ 1, 0.95, 0.75 }, 0.95), 6 * s, 0, 2 * s);
    dl:AddRect({ x0 - 4 * s, y0 - 4 * s }, { x1 + 4 * s, y1 + 4 * s }, theme.u32({ 1, 0.92, 0.60 }, 0.35), 8 * s, 0, 2 * s);
end

---The header over the list, by how many are in it: '' alone, PARTY, FULL PARTY (six).
function M.partyTitle(n)
    if n >= 6 then return 'FULL PARTY'; end
    if n >= 2 then return 'PARTY'; end
    return '';
end

---Where a row's pieces go, from its top-left (x, y) at size s, in a box w wide: { arrow = x, icon = { x0, y0,
---x1, y1 }, badge = { x, y }, name = x, hp = { x0, x1 }, mp, bars = { y0, y1 }, nums = y, tp = { x0, x1 },
---tpBar = { y0, y1 }, tpNum = { x, y }, statuses = { x, y, w } }. HP and MP under the name, their numbers
---under their right ends; the thin TP gauge under those, its number at its right; the statuses to the right
---(their times under them).
function M.partyLayout(x, y, w, s)
    local main = math.min(w, M.PARTY_MAIN * s);
    local lx = x + M.PARTY_LEAD * s;
    local tx = lx + 38 * s;
    local mpW, gap = 56 * s, 5 * s;
    local right = x + main - 4 * s;
    local sx = x + main + 8 * s;
    local sw = math.max(0, x + w - sx - 2 * s);
    return {
        main = main,
        arrow = x,
        icon = { lx + 2 * s, y + 6 * s, lx + 34 * s, y + 38 * s },
        badge = { tx, y + 4 * s },
        name = tx + 17 * s,
        hp = { tx, right - mpW - gap },
        mp = { right - mpW, right },
        bars = { y + 24 * s, y + 29 * s },
        nums = y + 29 * s,
        tp = { tx, right - 40 * s },
        tpBar = { y + 47 * s, y + 50 * s },
        tpNum = { right, y + 42 * s },
        statuses = { sx, y + 0 * s, sw },
    };
end

-- the size of the party list's status icons
M.PARTY_ICON = 19;

local function drawRow(dl, win, p, i, y, cur, leader, aggro, s)
    local L = M.partyLayout(win.x, y, win.w, s);
    imgui.SetCursorScreenPos({ win.x, y });
    local x, _, hover = W.hit('##pm' .. i, L.main, (ROW - 2) * s);
    local targeted = p.index == cur and cur ~= 0;
    if targeted then
        if not theme.piece(dl, theme.P.rowSelect, x, y, x + L.main, y + (ROW - 2) * s) then
            dl:AddRectFilled({ x, y }, { x + L.main, y + (ROW - 2) * s }, theme.u32(theme.C.select), 4 * s);
        end
    elseif hover then
        dl:AddRectFilled({ x, y }, { x + L.main, y + (ROW - 2) * s }, theme.u32(theme.C.hover), 4 * s);
    end
    local clickedL, clickedR = imgui.IsItemClicked(0), imgui.IsItemClicked(1);
    local a = p.here and 1 or 0.45;
    local ic = L.icon;
    if targeted then
        targetGlow(dl, ic[1], ic[2], ic[3], ic[4], s);
        targetArrow(dl, L.arrow, (ic[2] + ic[4]) / 2, s);
    end
    M.jobIcon(dl, ic[1], ic[2], ic[3] - ic[1], p.job, s, a);
    if leader then leaderMark(dl, ic[1] - 6 * s, ic[2] - 6 * s, s); end
    -- the enemy you have targeted is after them: FFXIV's A (who has its attention) under the icon
    if aggro then
        outlined(dl, ic[1] - 3 * s, ic[4] - 9 * s, 'A', { 1.00, 0.55, 0.35, 1 }, 14, true);
        dl:AddRectFilled({ ic[1] + 9 * s, ic[4] + 1 * s }, { ic[3] - 2 * s, ic[4] + 4 * s }, theme.u32({ 1.00, 0.45, 0.30 }, 0.95), 1 * s);
    end
    -- the slot's number, Lv and the name
    slotBadge(dl, L.badge[1], L.badge[2], i, s, a, p.slot == 0);
    local nx = L.name;
    if (p.level or 0) > 0 then
        outlined(dl, nx, y + 6 * s, 'Lv', { 1, 1, 1, a }, 11, true);
        nx = nx + W.measure('Lv', 11, true) + 1 * s;
        local lv = tostring(p.level);
        outlined(dl, nx, y + 2 * s, lv, { 1, 1, 1, a }, 15, true);
        nx = nx + W.measure(lv, 15, true) + 5 * s;
    end
    local nameCol = p.trust and { 0.80, 0.92, 0.80, a } or { 1, 1, 1, a };
    -- casting: what, over a thin gauge, on the right of the name's line (the name keeps the left)
    local k = p.here and M.memberCast(p) or nil;
    local castL = k and L.hp[1] + (L.mp[2] - L.hp[1]) * M.PARTY_CAST_AT or nil;
    outlined(dl, nx, y + 1 * s, M.fit(M.displayName(p.name, nameMode(), p.trust), (castL and castL - 6 * s or L.mp[2]) - nx, 16, true), nameCol, 16, true);
    if k then
        local label = k.interrupted and 'Interrupted' or (k.name or '');
        rimRight(dl, L.mp[2], y + 1 * s, M.fit(label, L.mp[2] - castL, 13, true),
            k.interrupted and M.INTERRUPTED_COL or M.CAST_NAME, 13, true);
        partyBar(dl, castL, y + 17 * s, L.mp[2], y + 19.5 * s, k.frac or 0,
            k.interrupted and M.INTERRUPTED_COL or M.CAST_COL, s, a);
    end
    -- HP and MP, their numbers under their right ends
    local b0, b1 = L.bars[1], L.bars[2];
    partyBar(dl, L.hp[1], b0, L.hp[2], b1, p.hpp / 100, p.hpp <= 25 and M.PARTY_HP_LOW or M.PARTY_HP, s, a);
    partyBar(dl, L.mp[1], b0, L.mp[2], b1, p.mpp / 100, M.PARTY_MP, s, a);
    rimRight(dl, L.hp[2], L.nums, tostring(p.hp), { 1, 1, 1, a }, 15, true);
    rimRight(dl, L.mp[2], L.nums, tostring(p.mp), { 1, 1, 1, a }, 15, true);
    -- the statuses to the right (their times under them)
    if p.here and L.statuses[3] >= M.PARTY_ICON * s then
        M.drawStatuses(dl, L.statuses[1], L.statuses[2], L.statuses[3], M.memberStatuses(p), M.PARTY_ICON, s);
    end
    -- the thin TP gauge under HP and MP (ready: gold, glowing), its number at its right
    do
        local k = M.tpLook(p.tp);
        local t0, t1 = L.tpBar[1], L.tpBar[2];
        if k.ready then
            local pa = 0.5 + 0.5 * M.pulse();
            dl:AddRect({ L.tp[1] - 3 * s, t0 - 3 * s }, { L.tp[2] + 3 * s, t1 + 3 * s }, theme.u32(M.TP_READY_COL, 0.45 * pa * a), 3 * s, 0, 2 * s);
        end
        partyBar(dl, L.tp[1], t0, L.tp[2], t1, k.frac, k.col, s, a);
        for t = 1, 2 do   -- 1000 and 2000
            local tx = L.tp[1] + (L.tp[2] - L.tp[1]) * t / 3;
            dl:AddLine({ tx, t0 }, { tx, t1 }, theme.u32({ 0, 0, 0 }, 0.6 * a), 1.2 * s);
        end
        rimRight(dl, L.tpNum[1], L.tpNum[2], tostring(p.tp), { k.numCol[1], k.numCol[2], k.numCol[3], a }, k.ready and 14 or 12, k.ready);
        local mx, my = imgui.GetMousePos();
        if mx >= L.tp[1] and mx <= L.tpNum[1] and my >= t0 - 6 * s and my <= y + (ROW - 2) * s then
            W.tip({ { ('TP %d / %d'):format(p.tp, M.TP_MAX), theme.C.title, 14, true },
                { k.ready and 'A weapon skill is ready.' or ('%d more for a weapon skill.'):format(M.TP_READY - p.tp),
                  k.ready and M.TP_READY_COL or theme.C.dim, 12 } });
        end
    end
    if clickedL then clickTarget(p.index); end
    if clickedR then menuFor(p.index, p); end
end

-- An alliance party's member: a small icon, the name and a thin HP bar under it.
local function drawAllyRow(dl, win, p, id, y, cur, s)
    local rowH = M.ALLY_ROW * s;
    local w = math.min(win.w, 200 * s);
    imgui.SetCursorScreenPos({ win.x, y });
    local x, _, hover = W.hit(id, w, rowH - 2 * s);
    if p.index == cur and cur ~= 0 then
        dl:AddRectFilled({ x, y }, { x + w, y + rowH - 2 * s }, theme.u32(theme.C.select), 4 * s);
    elseif hover then
        dl:AddRectFilled({ x, y }, { x + w, y + rowH - 2 * s }, theme.u32(theme.C.hover), 4 * s);
    end
    local clickedL, clickedR = imgui.IsItemClicked(0), imgui.IsItemClicked(1);
    local a = p.here and 1 or 0.45;
    local isz = 18 * s;
    M.jobIcon(dl, x + 3 * s, y + 2 * s, isz, p.job, s, a);
    local tx = x + 3 * s + isz + 6 * s;
    outlined(dl, tx, y, M.fit(p.name, x + w - tx - 4 * s, 13, true), { 1, 1, 1, a }, 13, true);
    partyBar(dl, tx, y + 17 * s, x + w - 6 * s, y + 20 * s, p.hpp / 100, p.hpp <= 25 and M.PARTY_HP_LOW or M.PARTY_HP, s, a);
    if clickedL then clickTarget(p.index); end
    if clickedR then menuFor(p.index, p); end
end

---How tall the party list is now (at 100%): its header, its rows and the alliance's lists.
function M.partyHeight(list, ally, pets)
    if pets == nil and list == nil then
        list = game.party();
        pets = 0;
        for _ in pairs(M.partyPets(list)) do pets = pets + 1; end
    end
    list = list or game.party();
    ally = ally or game.alliance();
    local h = (M.partyTitle(#list) ~= '' and M.PARTY_HEAD or 0) + ROW * math.max(1, #list);
    h = h + M.PET_SUB * (tonumber(pets) or 0);
    for _, g in ipairs(ally) do h = h + 6 + M.ALLY_HEAD + M.ALLY_ROW * #g.members; end
    return h;
end

---Whether the party list shows: not while you're alone (no one else in your party, no Trusts, no alliance).
function M.partyShown(list, ally)
    list = list or game.party();
    ally = ally or game.alliance();
    return #list >= 2 or #ally > 0;
end

-- ---------------------------------------------------------------- pets
-- Each party member's pet (avatar, wyvern, automaton, jug pet or charmed mob) as a smaller row tucked under its
-- owner's: its initial, name and HP with its percentage. Yours also has MP and TP, and to its right, while they
-- recast, your pet abilities' timers (SMN Blood Pacts, BST Ready, DRG Spirit Link, PUP Repair and Deploy): the
-- game sends no one else's. With your pet out, the list shows even when you're alone. Click: target it. No
-- statuses: the server sends none for pets. The alliance's smaller lists show no pets.

M.PET_SUB = 36;   -- its row's height (1080p px)

M.PET_RANGE = 50;   -- yalms: a member's pet farther than this from them is not theirs (a stale index)

---Whether the pet entity at idx is still in the world: there, drawn (render flag 0x200), alive (HP above 0, not
---dead: status 2 / 3), and, given its owner's index (owner), within PET_RANGE of them. An owner's pet index
---can outlive the pet: another player's isn't cleared when it's dismissed.
function M.petLive(ent, idx, owner)
    if (idx or 0) == 0 then return false; end
    if ent.GetRawEntity and ent:GetRawEntity(idx) == nil then return false; end
    if bit.band(tonumber(ent:GetRenderFlags0(idx)) or 0, 0x200) == 0 then return false; end
    if (tonumber(ent:GetHPPercent(idx)) or 0) <= 0 then return false; end
    local st = tonumber(ent:GetStatus(idx)) or 0;
    if st == 2 or st == 3 then return false; end
    if owner and owner ~= 0 and bit.band(tonumber(ent:GetRenderFlags0(owner)) or 0, 0x200) ~= 0 then
        local dx = (tonumber(ent:GetLocalPositionX(idx)) or 0) - (tonumber(ent:GetLocalPositionX(owner)) or 0);
        local dy = (tonumber(ent:GetLocalPositionY(idx)) or 0) - (tonumber(ent:GetLocalPositionY(owner)) or 0);
        if dx * dx + dy * dy > M.PET_RANGE * M.PET_RANGE then return false; end
    end
    return true;
end

---Your pet: { index, name, hpp, mpp, tp }, or nil. Which entity it is: the pet hotbar's reader (pethotbar.pet);
---only while that entity is still in the world (M.petLive).
function M.myPet()
    local ok, pet = pcall(function () return require('modules.ui.pethotbar').pet(); end);
    if not ok or not pet or (pet.name or '') == '' then return nil; end
    local live, isLive = pcall(function () return M.petLive(AshitaCore:GetMemoryManager():GetEntity(), pet.index); end);
    if live and not isLive then return nil; end
    local out = { index = pet.index, name = pet.name, hpp = 0, mpp = 0, tp = 0 };
    pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        out.hpp = tonumber(mm:GetEntity():GetHPPercent(pet.index)) or 0;
        local pl = mm:GetPlayer();
        out.mpp = tonumber(pl:GetPetMPPercent()) or 0;
        out.tp = tonumber(pl:GetPetTP()) or 0;
    end);
    return out;
end

---Whether the party list shows pets (settings.ui.party_pet, on unless turned off).
function M.petsOn()
    local S = require('modules.ui.wm').S;
    return not (type(S) == 'table' and rawget(S, 'party_pet') == false);
end

---Whether the party list shows when you're alone with a pet out (settings.ui.party_solo_pet, on unless turned
---off): you, and your pet under you if pets show.
function M.soloPetShown()
    local S = require('modules.ui.wm').S;
    if type(S) == 'table' and rawget(S, 'party_solo_pet') == false then return false; end
    return M.myPet() ~= nil or M.petsOn() and M.noPetRow() ~= nil;
end

---Your pet when the party list shows pets, else nil.
function M.petSub()
    if not M.petsOn() then return nil; end
    return M.myPet();
end

-- Each member's pet as first seen at its index: { idx, sid }, by the member's server id. Another entity given
-- that index later (a new server id while their pet index stays the same) is not their pet.
local petSeen = {};

---A party member's pet: { index, name, hpp } (yours: M.myPet, with mpp and tp), or nil. Found from their
---entity (its pet's index); only while they're in your zone and the pet is still in the world (M.petLive: their
---pet index isn't cleared when it's dismissed), and while that index holds the entity first seen there. MP and
---TP are left out: the game sends them for your own pet only.
function M.memberPet(p)
    if p.slot == 0 then return M.myPet(); end
    if not p.here or (p.index or 0) == 0 then return nil; end
    local key = p.serverId ~= 0 and p.serverId or p.name;
    local ok, r = pcall(function ()
        local ent = AshitaCore:GetMemoryManager():GetEntity();
        local idx = tonumber(ent:GetPetTargetIndex(p.index)) or 0;
        if idx == 0 then petSeen[key] = nil; return nil; end
        local name = ent:GetName(idx) or '';
        if name == '' or not M.petLive(ent, idx, p.index) then return nil; end
        local sid = tonumber(ent:GetServerId(idx)) or 0;
        local seen = petSeen[key];
        if seen and seen.idx == idx and seen.sid ~= sid then return nil; end   -- the index given to another
        if not seen or seen.idx ~= idx then petSeen[key] = { idx = idx, sid = sid }; end
        return { index = idx, name = name, hpp = tonumber(ent:GetHPPercent(idx)) or 0 };
    end);
    return ok and r or nil;
end

---The pets under their owners in the party list: { [slot] = pet }. Empty when turned off.
function M.partyPets(list)
    local out = {};
    if not M.petsOn() then return out; end
    for _, p in ipairs(list or game.party()) do out[p.slot] = M.memberPet(p); end
    if out[0] == nil then out[0] = M.noPetRow(); end
    return out;
end

---With no pet out while your pet abilities recast (Call Wyvern, Call Beast, Activate, Apogee...): a stand-in
---row under you for their timers, { none = true, name = 'No pet', index = 0 }; else nil.
function M.noPetRow()
    if M.myPet() ~= nil or #M.petTimers() == 0 then return nil; end
    return { none = true, name = 'No pet', index = 0, hpp = 0 };
end

-- The abilities timed on your pet's row, by pet job, in this order: { { names }, label, charges }. Names that
-- share one recast (Call Beast and Bestial Loyalty) go together; a recast already shown is not shown again.
-- charges: BST's Ready, by its charges.
M.PET_TIMERS = {
    SMN = { { { 'Blood Pact: Rage' }, 'Rage' }, { { 'Blood Pact: Ward' }, 'Ward' }, { { 'Apogee' }, 'Apogee' },
        { { 'Mana Cede' }, 'Cede' } },
    BST = { { { 'Ready', 'Sic' }, 'Ready', true }, { { 'Reward' }, 'Reward' },
        { { 'Call Beast', 'Bestial Loyalty' }, 'Call' } },
    PUP = { { { 'Repair' }, 'Repair' }, { { 'Deploy' }, 'Deploy' }, { { 'Activate', 'Deus Ex Automata' }, 'Activate' },
        { { 'Deactivate' }, 'Deactivate' }, { { 'Retrieve' }, 'Retrieve' } },
    DRG = { { { 'Spirit Link' }, 'Link' }, { { 'Call Wyvern' }, 'Call' }, { { 'Deep Breathing' }, 'Breath' },
        { { 'Steady Wing' }, 'Wing' } },
};

-- The recast timers running now: { [timer id] = true }, from the game's ability recast slots.
local function runningTimers()
    local on = {};
    pcall(function ()
        local r = AshitaCore:GetMemoryManager():GetRecast();
        for slot = 0, 31 do
            local id = r:GetAbilityTimerId(slot);
            if id and (r:GetAbilityTimer(slot) or 0) > 0 then on[id] = true; end
        end
    end);
    return on;
end

---Your pet abilities recasting now: { { label, left, count } } (count: BST's Ready charges). Read as the pet
---hotbar reads them (pethotbar.abilities, game.recast). Ready ones left out.
function M.petTimers()
    local out = {};
    pcall(function ()
        local ph = require('modules.ui.pethotbar');
        local by = ph.abilities().byName;
        local on, shown = runningTimers(), {};
        for _, t in ipairs(M.PET_TIMERS[ph.petJob() or ''] or {}) do
            local left = 0;
            for _, name in ipairs(t[1]) do
                local e = by[name];
                if e and e.timer and on[e.timer] and not shown[e.timer] then
                    shown[e.timer] = true;
                    left = math.max(left, game.recast({ kind = 'pet', id = e.id, timer = e.timer }) or 0);
                end
            end
            if left > 0 and t[3] then
                local charge = ph.READY_CHARGE or 30;
                local next = left - math.floor((left - 0.001) / charge) * charge;
                out[#out + 1] = { label = t[2], left = next, count = ph.readyCharges() };
            elseif left > 0 then
                out[#out + 1] = { label = t[2], left = left };
            end
        end
    end);
    return out;
end

---The time on a pet timer: "42s", "1:05".
function M.petTime(left)
    local n, unit = M.petTimeParts(left);
    return n .. unit;
end

---The time on a pet timer in its parts: the number ("42", "1:05") and its unit ("s", or '' with minutes).
function M.petTimeParts(left)
    left = math.ceil(left or 0);
    if left >= 60 then return ('%d:%02d'):format(math.floor(left / 60), left % 60), ''; end
    return tostring(left), 's';
end

M.PET_CHIP_H = 15;   -- a timer chip's height: two rows of them fit beside a pet's row

---Where your pet's timer chips go, from x0 (y: the pet row's top) to xMax: { { x0, y0, x1, y1, t, label,
---num, unit } }, left to right, then a second row under; what doesn't fit is left out.
function M.petChips(timers, x0, y, xMax, s)
    local out = {};
    local h, gap = M.PET_CHIP_H * s, 4 * s;
    local rowY = { y + 1 * s, y + 1 * s + h + 2 * s };
    local row, cx = 1, x0;
    for _, t in ipairs(timers) do
        local label = t.count and ('%s %d'):format(t.label, t.count) or t.label;
        local num, unit = M.petTimeParts(t.left);
        local cw = W.measure(label, 10, 'label') + W.measure(num, 12, 'number')
            + (unit ~= '' and W.measure(unit, 11, true) or 0) + 13 * s;
        if cx + cw > xMax and cx > x0 then row, cx = row + 1, x0; end
        if row > 2 or cx + cw > xMax then break; end
        out[#out + 1] = { cx, rowY[row], cx + cw, rowY[row] + h, t, label, num, unit };
        cx = cx + cw + gap;
    end
    return out;
end

-- A pet's row, under its owner's (L: the owner's row's layout; slot: the owner's): tucked in under the owner's
-- icon, joined to it by a line. MP, TP and the ability timers only where known (your own pet).
local function drawPetSub(dl, win, p, y, cur, L, s, slot)
    local h = (M.PET_SUB - 2) * s;
    local icx = (L.icon[1] + L.icon[3]) / 2;
    local x0 = icx - 6 * s;                       -- the row starts under the owner's icon
    local w = L.main - (x0 - win.x);
    imgui.SetCursorScreenPos({ x0, y });
    local x, _, hover = W.hit('##xihq_petsub' .. (slot or 0), w, h);
    local targeted = p.index == cur and cur ~= 0;
    if targeted then
        if not theme.piece(dl, theme.P.rowSelect, x, y, x + w, y + h) then
            dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.select), 4 * s);
        end
    elseif hover then
        dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.hover), 4 * s);
    end
    local clicked = imgui.IsItemClicked(0) and not p.none;
    -- joined to your icon: down from it, then across to the pet's
    local tz = 22 * s;
    local tx0, ty0 = icx + 8 * s, y + 3 * s;
    local line = theme.u32(M.PARAM_RIM, 0.6);
    dl:AddLine({ icx, L.icon[4] + 2 * s }, { icx, ty0 + tz / 2 }, line, 1.5 * s);
    dl:AddLine({ icx, ty0 + tz / 2 }, { tx0, ty0 + tz / 2 }, line, 1.5 * s);
    if targeted then targetArrow(dl, x0 - 10 * s, ty0 + tz / 2, s); end
    -- its initial on a small tile
    dl:AddRectFilled({ tx0, ty0 }, { tx0 + tz, ty0 + tz }, theme.u32({ 0.10, 0.09, 0.07 }, 0.85), 5 * s);
    dl:AddRect({ tx0, ty0 }, { tx0 + tz, ty0 + tz }, theme.u32(M.PARAM_RIM, 0.9), 5 * s, 0, 1.2 * s);
    local first = p.none and '-' or p.name:sub(1, 1);
    local fw, fh = W.measure(first, 14, true);
    outlined(dl, tx0 + tz / 2 - fw / 2, ty0 + tz / 2 - fh / 2, first, { 1.00, 0.95, 0.80, p.none and 0.5 or 1 }, 14, true);
    -- the name and TP on a line; HP and MP under, their percentages under their right ends (no TP or MP
    -- where the game sends none: the HP bar takes the width)
    local nx, right = tx0 + tz + 6 * s, L.mp[2];
    local tpW = 0;
    if p.tp then
        local k = M.tpLook(p.tp);
        local tpText = 'TP ' .. p.tp;
        tpW = W.measure(tpText, 11, k.ready) + 6 * s;
        rimRight(dl, right, y + 2 * s, tpText, k.numCol, 11, k.ready);
    end
    outlined(dl, nx, y + (p.none and 6 or 0) * s, M.fit(p.name, right - tpW - nx, 13, true), { 1, 1, 1, p.none and 0.5 or 1 }, 13, true);
    local mpW, gap = p.mpp and 44 * s or 0, p.mpp and 5 * s or 0;
    local b0, b1 = y + 17 * s, y + 21 * s;
    if not p.none then
        partyBar(dl, nx, b0, right - mpW - gap, b1, p.hpp / 100, p.hpp <= 25 and M.PARTY_HP_LOW or M.PARTY_HP, s, 1);
        rimRight(dl, right - mpW - gap, b1 + 1 * s, p.hpp .. '%', { 1, 1, 1, 1 }, 11, true);
    end
    if p.mpp then
        partyBar(dl, right - mpW, b0, right, b1, p.mpp / 100, M.PARTY_MP, s, 1);
        rimRight(dl, right, b1 + 1 * s, p.mpp .. '%', { 1, 1, 1, 1 }, 11, true);
    end
    -- your abilities' timers, to the right (where a member's statuses go), two rows of them at most; the
    -- digits in the number face, the unit ("s") beside them in the text face (the number face has no small s)
    for _, c in ipairs(slot == 0 and M.petChips(M.petTimers(), L.statuses[1], y, win.x + win.w - 2 * s, s) or {}) do
        local cx, cy0, cx1, cy1, label, num, unit = c[1], c[2], c[3], c[4], c[6], c[7], c[8];
        dl:AddRectFilled({ cx, cy0 }, { cx1, cy1 }, theme.u32({ 0.04, 0.04, 0.05 }, 0.75), 7 * s);
        dl:AddRect({ cx, cy0 }, { cx1, cy1 }, theme.u32(M.PARAM_RIM, 0.55), 7 * s, 0, 1 * s);
        W.text(dl, cx + 5 * s, cy0 + 2.5 * s, label, M.PARAM_TAG_COL, 10, 'label');
        local nx2 = cx + 8 * s + W.measure(label, 10, 'label');
        W.text(dl, nx2, cy0 + 1 * s, num, { 1, 1, 1, 1 }, 12, 'number');
        if unit ~= '' then W.text(dl, nx2 + W.measure(num, 12, 'number') + 0.5 * s, cy0 + 1.5 * s, unit, { 1, 1, 1, 1 }, 11, true); end
    end
    if clicked then clickTarget(p.index); end
end

local function drawParty(win)
    local s, dl = win.s, win.dl;
    local list = game.party();
    local cur = game.targetIndex();
    local y = win.y;
    local title = M.partyTitle(#list);
    if title ~= '' then
        outlined(dl, win.x + 2 * s, y + 2 * s, title, { 1.00, 0.95, 0.80, 1 }, 14, true);
        y = y + M.PARTY_HEAD * s;
    end
    local leader = #list >= 2 and game.partyLeader() or 0;
    -- whom the enemy you have targeted is after (FFXIV's A; FFXI tells no more of its enmity)
    local foe = game.entity(cur);
    local after = foe and foe.isMob and foe.targets or 0;
    local pets = M.partyPets(list);
    for i, p in ipairs(list) do
        drawRow(dl, win, p, i, y, cur, leader ~= 0 and p.serverId == leader, after ~= 0 and p.index == after, s);
        local L = M.partyLayout(win.x, y, win.w, s);
        y = y + ROW * s;
        local pet = pets[p.slot];
        if pet then   -- their pet, under them
            drawPetSub(dl, win, pet, y, cur, L, s, p.slot);
            y = y + M.PET_SUB * s;
        end
    end
    for _, g in ipairs(game.alliance()) do
        y = y + 6 * s;
        outlined(dl, win.x + 2 * s, y + 1 * s, 'ALLIANCE ' .. g.letter, { 1.00, 0.95, 0.80, 1 }, 12, true);
        y = y + M.ALLY_HEAD * s;
        for j, p in ipairs(g.members) do
            drawAllyRow(dl, win, p, '##al' .. g.letter .. j, y, cur, s);
            y = y + M.ALLY_ROW * s;
        end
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
GLYPH.social = GLYPH.search;
GLYPH.linkshell = GLYPH.search;
GLYPH.roe = GLYPH.journal;
GLYPH.widescan = GLYPH.map;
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
    { id = 'widescan',  label = 'Wide Scan', act = function () M.wm.toggle('widescan'); end, bar = false },
    { id = 'synth',     label = 'Synthesis', act = function () M.wm.toggle('synth'); end, key = 'win_synth', bar = false },
    { id = 'roe',       label = 'Records of Eminence', act = function () M.wm.toggle('roe'); end, key = 'win_roe', bar = false },
    { id = 'social',    label = 'Social', act = function () M.wm.toggle('social'); end, bar = false },
    { id = 'linkshell', label = 'Linkshells', act = function () M.wm.toggle('linkshell'); end, bar = false, key = 'win_linkshell' },
    { id = 'bazaar',    label = 'Bazaar', act = function () M.wm.toggle('bazaar'); end, bar = false },
    { id = 'auction',   label = 'Auction House', act = function () M.wm.toggle('auction'); end, bar = false,
        off = function () return require('modules.ui.windows.auction').off(); end },
    { id = 'gearsets',  label = 'Gear Set', act = function () require('modules.ui.windows.gearsets').toggle(); end, bar = false, key = 'win_gearsets' },
    { id = 'menu',      label = 'More windows', act = function () M.moreWindows(); end },
    { id = 'sysconfig', label = 'Native XI Configuration', act = function () M.wm.toggle('sysconfig'); end },
    { id = 'settings',  label = 'XIHQ Settings', act = function () if M.openSettings then M.openSettings(); end end },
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
            local f = M.keys and (M.keys.keyShown or M.keys.keyFor);
            local k = b.key and f and f(b.key) or 0;
            W.tip({ { b.label, theme.C.title, 14, true }, k ~= 0 and { 'Key: ' .. require('modules.keys.dik').name(k), theme.C.dim, 12 } or '' });
        end
        if imgui.IsItemClicked(0) then b.act(); end
    end end
end

---The menu bar's More windows: a list of the windows that have no button on it.
function M.moreWindows()
    local items = {};
    for _, b in ipairs(M.MENU) do
        if b.bar == false then
            local off, tip = false, nil;
            if b.off then local ok, v, why = pcall(b.off); off = ok and v == true; tip = ok and why or nil; end
            items[#items + 1] = { b.label, b.act, off or nil, tip = tip };
        end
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
        -- the bottom of the screen, centred: the EXP bar, HP / MP / TP over it, then the hotbars (hotbar.lua)
        { id = 'exp', label = 'EXP Bar', hud = true, w = 600, h = 26, x = 0.5, anchorX = 0.5, y = 0.95, draw = drawExp,
          stack = 'bottom', stackOrder = -2,
          visible = function () return game.me() ~= nil; end },
        { id = 'parameters', label = 'HP / MP / TP', hud = true, w = 560, h = 56, x = 0.5, anchorX = 0.5, y = 0.92, draw = drawParams,
          stack = 'bottom', stackOrder = -1 },
        -- left of HP: the next resting tick (Regen / Refresh / Regain are on the bars)
        { id = 'ticks', label = 'Rest Tick', hud = true, w = M.TICK_ITEM, h = 56,
          x = 0.5, anchorX = 1, y = 0.92, beside = { id = 'parameters', gap = 8 }, draw = drawRest,
          visible = function () return M.restTimer() ~= nil; end },
        -- top centre, over the target bar: buffs left of the middle, debuffs right of it; more rows go up
        { id = 'buffs', label = 'Buffs', hud = true, w = M.statusWinWidth(), h = M.STATUS_ROW,
          x = 0.495, anchorX = 1, y = 0.072, anchorY = 1,
          draw = function (win) drawStatusWin(win, 'buffs'); end,
          height = function () return M.statusWinHeight(#M.myStatuses('buffs')); end,
          visible = function () return #M.myStatuses('buffs') > 0; end },
        { id = 'debuffs', label = 'Debuffs', hud = true, w = M.statusWinWidth(), h = M.STATUS_ROW,
          x = 0.505, anchorX = 0, y = 0.072, anchorY = 1,
          draw = function (win) drawStatusWin(win, 'debuffs'); end,
          height = function () return M.statusWinHeight(#M.myStatuses('debuffs')); end,
          visible = function () return #M.myStatuses('debuffs') > 0; end },
        { id = 'target', label = 'Target', hud = true, w = 560, h = 78, x = 0.5, anchorX = 0.5, y = 0.074, draw = drawTarget,
          visible = function () return game.entity(game.targetIndex()) ~= nil or ownName() ~= nil; end },
        { id = 'party', label = 'Party List', hud = true, w = 500, h = ROW, x = 0.022, y = 0.096, draw = drawParty,
          height = function () return M.partyHeight(); end,
          visible = function () return M.partyShown() or M.soloPetShown(); end },   -- alone with a pet: you and it
        { id = 'castbar', label = 'Cast Bar', hud = true, w = 380, h = 64, x = 0.5, anchorX = 0.5, y = 0.66,
          stack = 'bottom', stackOrder = 101, stackGap = 10,   -- above the hotbars shown
          draw = drawMyCast, visible = function () return M.myCast() ~= nil; end },
        -- drawn on the target bar (above its right end, as FFXIV's); shown or hidden on its own
        { id = 'targetcast', label = 'Target Cast Bar', hud = true, docked = 'target', w = 1, h = 1, x = 0.5, y = 0.05,
          draw = function () end, visible = function () return false; end },
        { id = 'menubar', label = 'Menu Bar', hud = true, w = M.barCount() * 46 - 6, h = 40, x = 0.985, anchorX = 1, y = 0.975, draw = drawMenuBar },
    };
end

return M;
