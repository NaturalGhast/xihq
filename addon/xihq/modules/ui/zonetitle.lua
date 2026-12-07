--[[
* XIHQ - the loading screen: the zone's name, large and centred over it from the moment the new zone is
* known, the region above in small spaced capitals over a thin gold rule ("RONFAURE" over "West Ronfaure"),
* gold with a soft warm glow; a small spinner in the lower right. The name fades as the zone appears
* (settings.ui.zone_title_after seconds after you're in).
*
* The type is FFXIV's Jupiter when imported (modules/ui/xivfont, its 'label' face: its lower case is small
* capitals); without it a serif the system has (Georgia; DejaVu, Liberation or Noto Serif under Wine), or
* XIHQ's own typeface, in capitals and small capitals drawn the same way.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local xivfont = require('modules.ui.xivfont');
local zoning  = require('modules.ui.zoning');
local regions = require('lib.regions');

local M = { now = nil };   -- now: the title on screen { zone, place, at, arrived, lines }

M.DELAY, M.IN, M.OUT = 0.1, 0.6, 0.9;    -- seconds: before it shows, fading in, fading out
M.MIN   = 1.2;                            -- seconds it's fully up at least (a quick load)
M.AFTER = 1;                              -- seconds it stays once you're in (zone_title_after)
M.RISE  = 8;                              -- px (at 1080) it rises as it comes in
M.SHOW  = 3;                              -- seconds /xihq zone title show keeps it up

-- Where and how large, as shares of the screen's height.
M.NAME_CAP   = 0.100;   -- the zone name's capitals
M.REGION_CAP = 0.031;   -- the region's
M.REGION_BASE = 0.208;  -- the region's baseline
M.NAME_BASE  = 0.369;   -- the name's, with no region above
M.TRACK      = 0.80;    -- the region's letter spacing, in its capital height
M.SMALL      = 0.83;    -- small capitals, of a capital (as Jupiter's; drawn ones without it)

-- the gold, top of the capitals to the bottom
M.GOLD = {
    { 0.00, { 1.00, 0.96, 0.80 } },
    { 0.35, { 0.96, 0.84, 0.55 } },
    { 0.65, { 0.84, 0.65, 0.33 } },
    { 1.00, { 0.62, 0.44, 0.19 } },
};
M.GLOW    = { 0.50, 0.36, 0.13 };   -- warm, around the letters
M.EDGE    = { 0.10, 0.06, 0.01 };   -- their dark edge and shadow
M.SPINNER = { 0.92, 0.92, 0.92 };

M.clock = function () return zoning.clock(); end

---A zone's name (nil when not known).
M.zoneName = function (id)
    local ok, n = pcall(function () return AshitaCore:GetResourceManager():GetString('zones.names', id); end);
    if ok and type(n) == 'string' and n ~= '' then return n; end
    return nil;
end

-- ---------------------------------------------------------------- what to show

---The lines for a zone: { region, name } (region in capitals; nil when the zone is in none, or is named the
---same). In a Mog House: the zone over "Mog House".
function M.lines(T)
    local name = M.zoneName(T.zone);
    if T.place then
        return { region = name and name:upper() or nil, name = T.place };
    end
    if not name then return nil; end
    local region = regions.name(T.zone);
    if region and region:lower() == name:lower() then region = nil; end
    return { region = region and region:upper() or nil, name = name };
end

local function setting(key, def)
    local v = zoning.S and rawget(zoning.S, key);
    if v == nil then return def; end
    return v;
end

function M.on() return setting('zone_title', true) ~= false; end
function M.after()
    local v = tonumber(setting('zone_title_after', M.AFTER)) or M.AFTER;
    return math.max(0, math.min(10, v));
end

---Shows the title for a zone now (/xihq zone title show), for a few seconds.
function M.show(zone, mog)
    local t = M.clock();
    zoning.title = { zone = zone, mog = mog, place = mog and 'Mog House' or nil, at = t, arrived = t,
        after = M.SHOW };
end

local function ease(k) k = math.max(0, math.min(1, k)); return 1 - (1 - k) ^ 3; end

---Where a title is at time t: alpha (0-1) and how far below its place (px at 1080), or nil when it's over.
---It comes in at T.at, stays while loading (T.arrived nil), and fades `after` seconds once you're in.
function M.phase(T, t, after)
    local e = t - T.at;
    if e < M.DELAY then return 0, M.RISE; end
    local k = ease((e - M.DELAY) / M.IN);
    local a, dy = k, (1 - k) * M.RISE;
    if T.arrived then
        local outAt = math.max(T.arrived + (T.after or after or M.AFTER), T.at + M.DELAY + M.IN + M.MIN);
        if t >= outAt then
            local q = (t - outAt) / M.OUT;
            if q >= 1 then return nil; end
            a = a * (0.5 + 0.5 * math.cos(q * math.pi));
        end
    end
    return a, dy;
end

---The gold at v (0 top of the capitals, 1 their foot).
function M.gold(v)
    v = math.max(0, math.min(1, v));
    for i = 2, #M.GOLD do
        local s0, s1 = M.GOLD[i - 1], M.GOLD[i];
        if v <= s1[1] then
            local k = (v - s0[1]) / (s1[1] - s0[1]);
            local a, b = s0[2], s1[2];
            return { a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k, a[3] + (b[3] - a[3]) * k };
        end
    end
    return M.GOLD[#M.GOLD][2];
end

-- ---------------------------------------------------------------- the type

local serif;   -- the system's serif (false: none)
M.SERIFS = {
    '{fonts}georgia.ttf', '{fonts}cambria.ttc', '{fonts}times.ttf',
    'Z:\\usr\\share\\fonts\\truetype\\dejavu\\DejaVuSerif.ttf', 'Z:\\usr\\share\\fonts\\TTF\\DejaVuSerif.ttf',
    'Z:\\usr\\share\\fonts\\dejavu-serif-fonts\\DejaVuSerif.ttf',
    'Z:\\usr\\share\\fonts\\truetype\\liberation2\\LiberationSerif-Regular.ttf',
    'Z:\\usr\\share\\fonts\\truetype\\liberation\\LiberationSerif-Regular.ttf',
    'Z:\\usr\\share\\fonts\\liberation-serif-fonts\\LiberationSerif-Regular.ttf',
    'Z:\\usr\\share\\fonts\\TTF\\LiberationSerif-Regular.ttf',
    'Z:\\usr\\share\\fonts\\truetype\\noto\\NotoSerif-Regular.ttf', 'Z:\\usr\\share\\fonts\\noto\\NotoSerif-Regular.ttf',
};

local function serifFont()
    if serif ~= nil then return serif; end
    serif = false;
    local win = os.getenv('WINDIR') or os.getenv('SystemRoot') or 'C:\\Windows';
    if not win:match('[\\/]$') then win = win .. '\\'; end
    for _, p in ipairs(M.SERIFS) do
        local path = p:gsub('{fonts}', function () return win .. 'Fonts\\'; end);
        local okE, there = pcall(ashita.fs.exists, path);
        if okE and there then
            local ok, f = pcall(imgui.AddFontFromFileTTF, path, 48);
            if ok and f then serif = f; break; end
        end
    end
    return serif;
end

---Loads the serif when the add-on loads (fonts are best added outside a frame).
function M.init() pcall(serifFont); end

---How text is drawn: 'xiv' (Jupiter) when it has every character, else an ImGui font.
local function typeFor(text)
    if theme.xivFonts ~= false and xivfont.measure(text, 40, 'label') then return 'xiv'; end
    return serifFont() or theme.font;
end

-- a line's height at px, as xivfont and ImGui size them; the baseline sits at 0.81 of it. Jupiter's
-- capitals are 0.78 of its em (0.75 of the line); a serif's about 0.61 of its size.
local function lineH(px, how) return how == 'xiv' and px * xivfont.FACES.label.scale or px; end
local function baseOf(px, how) return lineH(px, how) * 0.81; end
local function capOf(px, how) return how == 'xiv' and lineH(px, how) * 0.75 * 0.78 or px * 0.61; end
local function pxFor(cap, how) return cap / (capOf(1, how)); end

local function width(text, px, how)
    if how == 'xiv' then
        local w = xivfont.measure(text, px, 'label');
        if w then return w; end
        how = serifFont() or theme.font;
    end
    local pushed = pcall(imgui.PushFont, how, math.floor(px + 0.5));
    local w = imgui.CalcTextSize(text);
    if type(w) == 'table' then w = w.x or w[1]; end
    if pushed then imgui.PopFont(); end
    return tonumber(w) or (#text * px * 0.5);
end

local function put(dl, x, y, text, px, how, col)
    if how == 'xiv' then
        if xivfont.draw(dl, x, y, text, col, px, 'label') then return; end
        how = serifFont() or theme.font;
    end
    local pushed = pcall(imgui.PushFont, how, math.floor(px + 0.5));
    dl:AddText({ x, y }, col, text);
    if pushed then imgui.PopFont(); end
end

---Lays out a line at capital height cap: { how, w, cap, runs = { { t, px, x } } }. track: spacing between
---letters (px); smallcaps: lower case as small capitals (Jupiter has them; other fonts get them drawn).
function M.layout(text, cap, track, smallcaps)
    local how = typeFor(text);
    local px = pxFor(cap, how);
    local L = { how = how, cap = cap, runs = {} };
    if how == 'xiv' and not track then
        L.runs[1] = { t = text, px = px, x = 0 };
        L.w = width(text, px, how);
        return L;
    end
    local x = 0;
    track = track or 0;
    for ch in text:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
        local t, p = ch, px;
        if smallcaps and how ~= 'xiv' and ch:match('^%l$') then t, p = ch:upper(), px * M.SMALL; end
        L.runs[#L.runs + 1] = { t = t, px = p, x = x };
        x = x + width(t, p, how) + track;
    end
    L.w = math.max(0, x - track);
    return L;
end

-- the line drawn once, its left at x and baseline at base
local function once(dl, L, x, base, col)
    for _, r in ipairs(L.runs) do put(dl, x + r.x, base - baseOf(r.px, L.how), r.t, r.px, L.how, col); end
end

local RING8 = { { 1, 0 }, { 0.71, 0.71 }, { 0, 1 }, { -0.71, 0.71 }, { -1, 0 }, { -0.71, -0.71 }, { 0, -1 }, { 0.71, -0.71 } };
local RING12 = {};
for i = 0, 11 do RING12[#RING12 + 1] = { math.cos(i * math.pi / 6), math.sin(i * math.pi / 6) }; end

---A line in gold, glowing, centred on cx with its baseline at base. k: screen height / 1080.
function M.goldLine(dl, L, cx, base, a, k, sw)
    local x = math.floor(cx - L.w / 2 + 0.5);
    local cap = L.cap;
    local glowR = math.max(2, cap * 0.13);
    for _, r in ipairs({ { 1.00, 0.05 }, { 0.62, 0.08 }, { 0.32, 0.11 } }) do
        local col = theme.u32(M.GLOW, r[2] * a);
        local ring = r[1] > 0.5 and RING12 or RING8;
        for _, d in ipairs(ring) do once(dl, L, x + d[1] * glowR * r[1], base + d[2] * glowR * r[1], col); end
    end
    local edge = math.max(1, cap * 0.018);
    local ec = theme.u32(M.EDGE, 0.55 * a);
    for _, d in ipairs(RING8) do once(dl, L, x + d[1] * edge, base + d[2] * edge, ec); end
    once(dl, L, x, base + math.max(1.5, cap * 0.035), theme.u32(M.EDGE, 0.8 * a));
    -- the gold: bands from the top of the capitals to their foot
    local top, bands = base - cap, 12;
    local bh = cap / bands;
    for i = 0, bands - 1 do
        local y0 = (i == 0) and (top - cap) or (top + i * bh);
        local y1 = (i == bands - 1) and (base + cap) or (top + (i + 1) * bh);
        dl:PushClipRect({ 0, math.floor(y0) }, { sw, math.floor(y1) }, true);
        once(dl, L, x, base, theme.u32(M.gold((i + 0.5) / bands), a));
        dl:PopClipRect();
    end
    return x, x + L.w;
end

---The thin gold rule under the region, from x0 to x1 at y, its ends fading.
function M.rule(dl, x0, x1, y, a, k)
    local h = math.max(1, math.floor(2.2 * k + 0.5));
    local fadeW = math.max(4, (x1 - x0) * 0.08);
    local solid, clear = theme.u32(M.gold(0.25), 0.95 * a), theme.u32(M.gold(0.25), 0);
    local dark, darkClear = theme.u32(M.EDGE, 0.7 * a), theme.u32(M.EDGE, 0);
    for _, band in ipairs({ { y + h, math.max(1, math.floor(1.2 * k + 0.5)), dark, darkClear },
                            { y, h, solid, clear } }) do
        local by, bh, c, cc = band[1], band[2], band[3], band[4];
        dl:AddRectFilledMultiColor({ x0, by }, { x0 + fadeW, by + bh }, cc, c, c, cc);
        dl:AddRectFilled({ x0 + fadeW, by }, { x1 - fadeW, by + bh }, c);
        dl:AddRectFilledMultiColor({ x1 - fadeW, by }, { x1, by + bh }, c, cc, cc, c);
    end
end

---Draws the title's lines (from M.lines) at strength a, dy px (at 1080) below its place.
function M.drawLines(dl, lines, sw, sh, a, dy)
    local k = sh / 1080;
    local cx = sw / 2;
    local off = dy * k;
    local nameCap = M.NAME_CAP * sh;
    local nameBase = M.NAME_BASE * sh + off;
    if lines.region then
        local rcap = M.REGION_CAP * sh;
        local R = M.layout(lines.region, rcap, rcap * M.TRACK, false);
        local rbase = M.REGION_BASE * sh + off;
        local x0, x1 = M.goldLine(dl, R, cx, rbase, a, k, sw);
        local ry = math.floor(rbase + rcap * 0.30 + 0.5);
        M.rule(dl, x0 - rcap * 0.15, x1 + rcap * 0.15, ry, a, k);
        nameBase = ry + rcap * 0.50 + nameCap;
    end
    local N = M.layout(lines.name, nameCap, nil, true);
    M.goldLine(dl, N, cx, nameBase, a, k, sw);
end

---The spinner in the lower right at strength a (t: seconds, for its turn).
function M.drawSpinner(dl, sw, sh, a, t)
    local k = sh / 1080;
    local r = 17 * k;
    local cx, cy = sw - 0.04 * sh - r, sh - 0.042 * sh - r;
    local n = 12;
    local head = math.floor((t or 0) * n) % n;   -- a step a twelfth of a turn, a turn a second
    for i = 0, n - 1 do
        local ang = (i / n) * 2 * math.pi - math.pi / 2;
        local behind = (head - i) % n;
        local lit = 0.22 + 0.78 * (1 - behind / n) ^ 2;
        local c, s = math.cos(ang), math.sin(ang);
        dl:AddLine({ cx + c * r * 0.52, cy + s * r * 0.52 }, { cx + c * r, cy + s * r },
            theme.u32(M.SPINNER, lit * a), math.max(1.5, 2.6 * k));
    end
end

---Whether the title may be up now (XIHQ on, not in screenshot mode; once in, no event running).
M.canShow = function () return true; end

---Each frame: takes the zone being loaded, and draws the title and spinner while they last.
function M.draw()
    if zoning.title then
        M.now = zoning.title;
        zoning.title = nil;
        M.now.lines = M.lines(M.now);
        if not M.now.lines then M.now = nil; end
    end
    if not M.on() then M.now = nil; return; end
    local io = imgui.GetIO();
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;
    local t = M.clock();
    local dl;
    local spin = zoning.loading();
    if spin > 0.01 and M.canShow() then
        dl = imgui.GetForegroundDrawList();
        M.drawSpinner(dl, sw, sh, spin, t);
    end
    local T = M.now;
    if not T then return; end
    if zoning.state == 'out' then M.now = nil; return; end   -- leaving again: this one's gone
    if not T.arrived and not zoning.zoning() then
        T.arrived = (zoning.arrivedAt and zoning.arrivedAt >= T.at) and zoning.arrivedAt or t;
    end
    local a, dy = M.phase(T, t, M.after());
    if not a then M.now = nil; return; end
    if a <= 0.01 or not M.canShow() then return; end
    M.drawLines(dl or imgui.GetForegroundDrawList(), T.lines, sw, sh, a, dy);
end

return M;
