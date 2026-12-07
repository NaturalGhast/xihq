--[[
* xifui - the zone's name as you arrive, as FFXIV shows it: large and centred over the scene, the region in
* smaller type above ("Ronfaure" over "West Ronfaure"), thin rules that fade at their ends, a soft glow.
* It rises and fades in, holds a few seconds (settings.ui.zone_title_secs), then fades away.
*
* The type is FFXIV's Jupiter when imported (modules/ui/xivfont, its 'label' face); without it a serif the
* system has (Georgia; DejaVu, Liberation or Noto Serif under Wine), or xifui's own typeface.
* Going into a Mog House shows a smaller "Mog House" instead, as FFXIV names a place within a zone.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local xivfont = require('modules.ui.xivfont');
local zoning  = require('modules.ui.zoning');
local regions = require('lib.regions');

local M = { now = nil };   -- now: the title on screen { zone, region, name, place, start }

M.DELAY, M.IN, M.OUT = 0.25, 0.7, 1.1;   -- seconds: before it shows, rising in, fading out
M.HOLD = 4;                               -- seconds it stays (zone_title_secs)
M.TOP = 0.24;                             -- its top, as a share of the screen's height

M.TEXT  = { 1.00, 0.98, 0.93 };
M.GLOW  = { 0.02, 0.04, 0.09 };
M.RULE  = { 0.88, 0.80, 0.60 };

M.clock = function () return os.clock(); end

---A zone's name (nil when not known).
M.zoneName = function (id)
    local ok, n = pcall(function () return AshitaCore:GetResourceManager():GetString('zones.names', id); end);
    if ok and type(n) == 'string' and n ~= '' then return n; end
    return nil;
end

-- ---------------------------------------------------------------- what to show

---The lines for an arrival: { region, name } (region nil when the zone is in none, or is named the same).
function M.lines(arrival)
    if arrival.place then return { name = arrival.place, small = true }; end
    local name = M.zoneName(arrival.zone);
    if not name then return nil; end
    local region = regions.name(arrival.zone);
    if region and region:lower() == name:lower() then region = nil; end
    return { region = region, name = name };
end

local function setting(key, def)
    local v = zoning.S and rawget(zoning.S, key);
    if v == nil then return def; end
    return v;
end

function M.on() return setting('zone_title', true) ~= false; end
function M.hold()
    local v = tonumber(setting('zone_title_secs', M.HOLD)) or M.HOLD;
    return math.max(1, math.min(15, v));
end

---Shows the title for a zone now (/xifui zonetitle show), as if just arrived.
function M.show(zone, mog)
    zoning.title = { zone = zone, place = mog and 'Mog House' or nil };
end

local function ease(k) k = math.max(0, math.min(1, k)); return 1 - (1 - k) ^ 3; end

---Where the title is in its life at time t: alpha (0-1) and how far below its place (px at 1080p), or nil
---when it is over.
function M.phase(e, hold)
    hold = hold or M.HOLD;
    if e < M.DELAY then return 0, 18; end
    e = e - M.DELAY;
    if e < M.IN then local k = ease(e / M.IN); return k, (1 - k) * 18; end
    e = e - M.IN;
    if e < hold then return 1, 0; end
    e = e - hold;
    if e < M.OUT then local k = e / M.OUT; return 1 - k * k, -6 * k; end
    return nil;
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

---Text's width and height at px, and how to draw it: FFXIV's Jupiter, or an ImGui font.
local function measure(text, px)
    if theme.xivFonts ~= false then
        local w, h = xivfont.measure(text, px, 'label');
        if w then return w, h, 'xiv'; end
    end
    local f = serifFont() or theme.font;
    local pushed = pcall(imgui.PushFont, f, math.floor(px + 0.5));
    local w, h = imgui.CalcTextSize(text);
    if type(w) == 'table' then w, h = w.x or w[1], w.y or w[2]; end
    if pushed then imgui.PopFont(); end
    return tonumber(w) or (#text * px * 0.5), tonumber(h) or px, f;
end

-- one copy of the text
local function put(dl, x, y, text, px, how, col)
    if how == 'xiv' then
        if xivfont.draw(dl, x, y, text, col, px, 'label') then return; end
        how = serifFont() or theme.font;
    end
    local pushed = pcall(imgui.PushFont, how, math.floor(px + 0.5));
    dl:AddText({ x, y }, col, text);
    if pushed then imgui.PopFont(); end
end

local RING = { { 1, 0 }, { 0.7, 0.7 }, { 0, 1 }, { -0.7, 0.7 }, { -1, 0 }, { -0.7, -0.7 }, { 0, -1 }, { 0.7, -0.7 } };

---Text with its soft glow, centred on cx.
local function glowText(dl, cx, y, text, px, a, s)
    local w, _, how = measure(text, px);
    local x = math.floor(cx - w / 2 + 0.5);
    for _, r in ipairs({ { 4.5, 0.07 }, { 2.5, 0.12 } }) do
        local col = theme.u32(M.GLOW, r[2] * a);
        for _, d in ipairs(RING) do put(dl, x + d[1] * r[1] * s, y + d[2] * r[1] * s, text, px, how, col); end
    end
    put(dl, x, y + 1.5 * s, text, px, how, theme.u32(M.GLOW, 0.55 * a));
    put(dl, x, y, text, px, how, theme.u32(M.TEXT, a));
    return w;
end

---A thin rule from x0 to x1 that fades at the far end (toward: 'left' or 'right').
local function rule(dl, x0, x1, y, a, s, fadeTo)
    local solid, clear = theme.u32(M.RULE, 0.85 * a), theme.u32(M.RULE, 0);
    local h = math.max(1, math.floor(1.2 * s + 0.5));
    local l, r = math.min(x0, x1), math.max(x0, x1);
    local cl, cr = solid, solid;
    if fadeTo == 'left' then cl = clear; else cr = clear; end
    dl:AddRectFilledMultiColor({ l, y }, { r, y + h }, cl, cr, cr, cl);
end

local function diamond(dl, x, y, r, a)
    dl:AddQuadFilled({ x, y - r }, { x + r, y }, { x, y + r }, { x - r, y }, theme.u32(M.RULE, 0.95 * a));
end

---Draws the title (lines from M.lines) at strength a, dy px below its place.
function M.drawLines(dl, L, sw, sh, s, a, dy)
    local cx = sw / 2;
    local y = math.floor(sh * M.TOP + dy * s);
    local namePx = (L.small and 40 or 66) * s;
    local regionPx = 26 * s;
    if L.region then
        local rw = glowText(dl, cx, y, L.region, regionPx, a, s);
        local mid = y + regionPx * 0.55;
        local gap, len = 14 * s, math.max(90 * s, rw * 0.9);
        rule(dl, cx - rw / 2 - gap, cx - rw / 2 - gap - len, mid, a, s, 'left');
        rule(dl, cx + rw / 2 + gap, cx + rw / 2 + gap + len, mid, a, s, 'right');
        diamond(dl, cx - rw / 2 - gap + 2 * s, mid + 0.5 * s, 3 * s, a);
        diamond(dl, cx + rw / 2 + gap - 2 * s, mid + 0.5 * s, 3 * s, a);
        y = y + regionPx * 1.25;
    end
    local nw = glowText(dl, cx, y, L.name, namePx, a, s);
    local under = y + namePx * 1.12;
    local half = math.max(nw * 0.62, 120 * s);
    rule(dl, cx, cx - half, under, a, s, 'left');
    rule(dl, cx, cx + half, under, a, s, 'right');
    diamond(dl, cx, under + 0.5 * s, 3.5 * s, a);
end

---Whether a title may be up now (the windows would be: logged in, the interface shown, no event).
M.canShow = function () return true; end

---Each frame: takes a new arrival, and draws the title while it lasts.
function M.draw(scale)
    if zoning.title then
        M.now = zoning.title;
        zoning.title = nil;
        M.now.lines = M.lines(M.now);
        M.now.start = nil;
        if not M.now.lines then M.now = nil; end
    end
    local T = M.now;
    if not T then return; end
    if not M.on() or zoning.zoning() then M.now = nil; return; end
    if not M.canShow() then return; end
    local t = M.clock();
    T.start = T.start or t;
    local a, dy = M.phase(t - T.start, M.hold());
    if not a then M.now = nil; return; end
    if a <= 0.01 then return; end
    local io = imgui.GetIO();
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;
    local s = (tonumber(theme.s) or scale or 1);
    M.drawLines(imgui.GetForegroundDrawList(), T.lines, sw, sh, s, a, dy);
end

return M;
