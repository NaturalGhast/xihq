--[[
* XIHQ - the loading screen: the zone's name, large and centred over it from the moment the new zone is
* known (through a zone line, as the screen goes black), the region above in small spaced capitals over a
* thin gold rule ("RONFAURE" over "West Ronfaure"), in bevelled gold with a soft warm glow. The name fades
* as the zone appears (settings.ui.zone_title_after seconds after you're in).
*
* The type is FFXIV's Jupiter when imported (modules/ui/xivfont, its 'label' face: its lower case is small
* capitals). Without it Cinzel Decorative for the name and Cinzel for the region when they're installed
* (free fonts, not part of XIHQ): swashed capitals, the lower case as smaller capitals. Else a serif the
* system has (Georgia; DejaVu, Liberation or Noto Serif under Wine), or XIHQ's own typeface.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local xivfont = require('modules.ui.xivfont');
local zoning  = require('modules.ui.zoning');
local regions = require('lib.regions');
local sysfonts = require('lib.sysfonts');

local M = { now = nil };   -- now: the title on screen { zone, place, at, arrived, lines }

M.DELAY, M.IN, M.OUT = 0.4, 0.9, 0.9;    -- seconds: before it shows (the screen going black), in, out
M.MIN   = 1.2;                            -- seconds it's fully up at least (a quick load)
M.AFTER = 1;                              -- seconds it stays once you're in (zone_title_after)
M.RISE  = 8;                              -- px (at 1080) it rises as it comes in
M.SHOW  = 3;                              -- seconds /xihq zone title show keeps it up

-- Where and how large, as shares of the screen's height.
M.NAME_CAP   = 0.062;   -- the zone name's capitals
M.REGION_CAP = 0.024;   -- the region's
M.REGION_BASE = 0.226;  -- the region's baseline
M.NAME_BASE  = 0.350;   -- the name's, with no region above
M.EDGE_W, M.EDGE_A = 0.010, 0.40; -- the dark outline: its width (of the capitals' height), strength
M.SHADOW     = 0.026;   -- the bevel's shadow below, of the capitals' height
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
M.LIGHT   = { 1.00, 0.97, 0.86 };   -- the bevel's lit edge (top left)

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

-- The display faces, by line, first found wins.
M.DISPLAY = {
    name   = { 'CinzelDecorative-Bold.otf', 'CinzelDecorative-Bold.ttf', 'CinzelDecorative-Regular.otf',
               'CinzelDecorative-Regular.ttf', 'Cinzel-Bold.otf', 'Cinzel-Bold.ttf', 'Cinzel-Regular.otf',
               'Cinzel-Regular.ttf' },
    region = { 'Cinzel-Bold.otf', 'Cinzel-Bold.ttf', 'Cinzel-Regular.otf', 'Cinzel-Regular.ttf',
               'CinzelDecorative-Bold.otf', 'CinzelDecorative-Bold.ttf' },
};
M.DISPLAY_SMALL = 0.80;   -- a display face's lower case (plain capitals), of its capitals
M.FIT = 0.86;             -- the widest a line may be, of the screen's width

---Where the display faces may be: Windows' Fonts folders (the system's, your own), Linux's under Wine.
M.displayDirs = function ()
    local dirs = { sysfonts.fontsDir() };
    local la = os.getenv('LOCALAPPDATA');
    if la and la ~= '' then
        if not la:match('[\\/]$') then la = la .. '\\'; end
        dirs[#dirs + 1] = la .. 'Microsoft\\Windows\\Fonts\\';
    end
    for _, r in ipairs({ 'Z:\\usr\\share\\fonts\\', 'Z:\\usr\\local\\share\\fonts\\' }) do
        for _, sub in ipairs({ 'opentype\\cinzel\\', 'truetype\\cinzel\\', 'cinzel\\', 'OTF\\', 'TTF\\', '' }) do
            dirs[#dirs + 1] = r .. sub;
        end
    end
    return dirs;
end

local function u16be(s, i) local a, b = s:byte(i + 1, i + 2); if not b then return nil; end return a * 256 + b; end
local function s16be(s, i) local v = u16be(s, i); if v and v >= 32768 then v = v - 65536; end return v; end
local function u32be(s, i)
    local a, b, c, d = s:byte(i + 1, i + 4);
    if not d then return nil; end
    return ((a * 256 + b) * 256 + c) * 256 + d;
end

---A font file's (its bytes) capital height and baseline as shares of the line ImGui sizes it to (ascent
---to descent): { cap, base }, or nil.
function M.fontMetrics(s)
    if type(s) ~= 'string' or #s < 12 then return nil; end
    local at = 0;
    if s:sub(1, 4) == 'ttcf' then at = u32be(s, 12) or 0; end
    local n = u16be(s, at + 4);
    if not n then return nil; end
    local T = {};
    for i = 0, n - 1 do
        local r = at + 12 + i * 16;
        T[s:sub(r + 1, r + 4)] = u32be(s, r + 8);
    end
    if not (T.head and T.hhea) then return nil; end
    local upem = u16be(s, T.head + 18);
    local asc, desc = s16be(s, T.hhea + 4), s16be(s, T.hhea + 6);
    if not (upem and asc and desc) or asc - desc <= 0 then return nil; end
    local cap;
    local os2 = T['OS/2'];
    if os2 and (u16be(s, os2) or 0) >= 2 then cap = s16be(s, os2 + 88); end
    if not cap or cap <= 0 then cap = 0.7 * upem; end
    return { cap = cap / (asc - desc), base = asc / (asc - desc) };
end

local loaded = {};    -- path -> the ImGui font (false: none)
local metrics = {};   -- ImGui font -> { cap, base, display, file }
local display = {};   -- line ('name', 'region') -> its display face (false: none)
local serif;          -- the system's serif (false: none)

local function loadFile(path, isDisplay)
    if loaded[path] ~= nil then return loaded[path]; end
    loaded[path] = false;
    local okE, there = pcall(ashita.fs.exists, path);
    if not (okE and there) then return false; end
    local m;
    pcall(function ()
        local f = io.open(path, 'rb');
        if f then m = M.fontMetrics(f:read('*a')); f:close(); end
    end);
    local font = require('modules.ui.fonts').add(path, 48);   -- removed at unload
    if not font then return false; end
    metrics[font] = { cap = m and m.cap or 0.61, base = m and m.base or 0.81, display = isDisplay,
        file = path:match('[^\\/]+$') };
    loaded[path] = font;
    return font;
end

local function displayFont(line)
    if display[line] ~= nil then return display[line]; end
    display[line] = false;
    local dirs = M.displayDirs();
    for _, file in ipairs(M.DISPLAY[line] or {}) do
        for _, dir in ipairs(dirs) do
            local f = loadFile(dir .. file, true);
            if f then display[line] = f; return f; end
        end
    end
    return false;
end

---Looks for the faces again (tests; a font installed since).
function M.resetFonts() loaded, display, serif = {}, {}, nil; end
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
        local f = loadFile(path, false);
        if f then serif = f; break; end
    end
    return serif;
end

---Loads the faces when the add-on loads (fonts are best added outside a frame).
function M.init()
    pcall(displayFont, 'name');
    pcall(displayFont, 'region');
    pcall(serifFont);
end

---How text is drawn: 'xiv' (Jupiter) when imported and it has every character; else the line's display
---face; else an ImGui font.
local function typeFor(text, line)
    if theme.xivFonts ~= false and xivfont.familyOf(text, 40, 'label') == 'Jupiter' then return 'xiv'; end
    local d = line and displayFont(line);
    if d then return d; end
    return serifFont() or theme.font;
end

---The face's name (for the log).
function M.faceName(how)
    if how == 'xiv' then return 'Jupiter'; end
    local m = metrics[how];
    return m and m.file or 'XIHQ\'s typeface';
end

-- a line's height at px, as xivfont and ImGui size them. Jupiter's capitals are 0.78 of its em (0.75 of
-- the line), its baseline at 0.81 of the line; an ImGui font's from its file (about 0.61 and 0.81).
local function fm(how) return metrics[how] or { cap = 0.61, base = 0.81 }; end
local function lineH(px, how) return how == 'xiv' and px * xivfont.FACES.label.scale or px; end
local function baseOf(px, how) if how == 'xiv' then return lineH(px, how) * 0.81; end return px * fm(how).base; end
local function capOf(px, how) if how == 'xiv' then return lineH(px, how) * 0.75 * 0.78; end return px * fm(how).cap; end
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
---letters (px); smallcaps: lower case as small capitals (Jupiter has them; a display face's lower case is
---capitals, drawn smaller; other fonts get them drawn); line: 'name' or 'region' (its display face).
function M.layout(text, cap, track, smallcaps, line)
    local how = typeFor(text, line);
    local px = pxFor(cap, how);
    local disp = how ~= 'xiv' and metrics[how] and metrics[how].display;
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
        if smallcaps and how ~= 'xiv' and ch:match('^%l$') then
            if disp then p = px * M.DISPLAY_SMALL; else t, p = ch:upper(), px * M.SMALL; end
        end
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
    local edge = math.max(1, cap * M.EDGE_W);
    local ec = theme.u32(M.EDGE, M.EDGE_A * a);
    for _, d in ipairs(RING8) do once(dl, L, x + d[1] * edge, base + d[2] * edge, ec); end
    -- the bevel: dark below and right, lit above and left, the gold over both
    local sh = math.max(1.5, cap * M.SHADOW);
    once(dl, L, x + sh * 0.5, base + sh, theme.u32(M.EDGE, 0.8 * a));
    local lit = math.max(1, cap * 0.012);
    once(dl, L, x - lit, base - lit, theme.u32(M.LIGHT, 0.85 * a));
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

---A line laid out (M.layout), made smaller to fit the screen's width sw when it's wider.
function M.fitted(text, cap, track, smallcaps, line, sw)
    local L = M.layout(text, cap, track, smallcaps, line);
    if sw and L.w > sw * M.FIT and L.w > 0 then
        local k = sw * M.FIT / L.w;
        L = M.layout(text, cap * k, track and track * k, smallcaps, line);
    end
    return L;
end

---Draws the title's lines (from M.lines) at strength a, dy px (at 1080) below its place.
function M.drawLines(dl, lines, sw, sh, a, dy)
    local k = sh / 1080;
    local cx = sw / 2;
    local off = dy * k;
    local N = M.fitted(lines.name, M.NAME_CAP * sh, nil, true, 'name', sw);
    local nameBase = M.NAME_BASE * sh + off;
    if lines.region then
        local rcap = M.REGION_CAP * sh;
        local R = M.fitted(lines.region, rcap, rcap * M.TRACK, false, 'region', sw);
        local rbase = M.REGION_BASE * sh + off;
        local x0, x1 = M.goldLine(dl, R, cx, rbase, a, k, sw);
        local ry = math.floor(rbase + R.cap * 0.30 + 0.5);
        M.rule(dl, x0 - R.cap * 0.15, x1 + R.cap * 0.15, ry, a, k);
        nameBase = ry + R.cap * 0.50 + N.cap;
    end
    M.goldLine(dl, N, cx, nameBase, a, k, sw);
end

---Whether the title may be up now (XIHQ on, not in screenshot mode; once in, no event running).
M.canShow = function () return true; end

---Each frame: takes the zone being loaded, and draws the title while it lasts.
function M.draw()
    if zoning.title ~= nil then
        M.now = zoning.title or nil;   -- false: leaving with the new zone not known yet
        zoning.title = nil;
        if M.now then
            M.now.lines = M.lines(M.now);
            if not M.now.lines then M.now = nil; end
        end
        if M.now then
            local L = M.now.lines;
            pcall(function ()
                local how = typeFor(L.name, 'name');
                local face = M.faceName(how);
                if how == 'xiv' then   -- which size of it (Jupiter_184: the large one the import makes)
                    local sh = imgui.GetIO().DisplaySize.y;
                    local _, font = xivfont.familyOf(L.name, pxFor(M.NAME_CAP * sh, how), 'label');
                    if font then face = face .. ' (' .. font .. ')'; end
                end
                require('lib.debug').log('zone title: %s / %s, in %s', tostring(L.region), L.name, face);
            end);
        end
    end
    if not M.on() then M.now = nil; return; end
    local T = M.now;
    if not T then return; end
    local io = imgui.GetIO();
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;
    local t = M.clock();
    if not T.arrived and not zoning.zoning() then
        T.arrived = (zoning.arrivedAt and zoning.arrivedAt >= T.at) and zoning.arrivedAt or t;
    end
    local a, dy = M.phase(T, t, M.after());
    if not a then M.now = nil; return; end
    if a <= 0.01 or not M.canShow() then return; end
    M.drawLines(imgui.GetForegroundDrawList(), T.lines, sw, sh, a, dy);
end

return M;
