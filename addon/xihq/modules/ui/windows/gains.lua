--[[
* XIHQ - gains on the screen: a short row for each item, gil or points you get (modules/ui/gains), the newest at
* the bottom, sliding in and fading out after a few seconds. A HUD element (moved and sized in HUD Layout); it
* never takes a click.
*
* Drawn every frame only while a row is up. Each row's words are made when it changes, the points handed to the
* draw list are kept tables: nothing is made per frame.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local gains = require('modules.ui.gains');

local M = {};

M.W, M.ROW, M.GAP, M.ICON = 300, 32, 4, 26;
M.SLIDE = 28;          -- px (at 1080) a row comes in from
M.SPEED = 14;          -- how fast rows close up when one goes (per second)
M.COIN = { 'Icons', 65002 };

-- each kind's mark colour
M.COLOUR = { exp = { 0.55, 0.78, 1.00 }, lp = { 0.86, 0.58, 1.00 }, cp = { 1.00, 0.62, 0.20 },
    merit = { 1.00, 0.84, 0.54 }, jp = { 1.00, 0.84, 0.54 }, level = { 1.00, 0.84, 0.54 },
    gil = { 0.95, 0.80, 0.40 }, item = { 0.80, 0.68, 0.46 } };

function M.height() return gains.MAX * (M.ROW + M.GAP) - M.GAP; end

-- (kept: ImGui reads a point as it's given)
local A, B, C, D = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 };
local BG, SLOT_BG, COIN_EDGE, BLACK = { 0.04, 0.04, 0.04 }, { 0.10, 0.10, 0.10 }, { 0.55, 0.40, 0.15 }, { 0, 0, 0 };
local function pt(p, x, y) p[1], p[2] = x, y; return p; end

-- what HUD Layout shows (made once)
local samples;
local function sampleRows()
    if samples then return samples; end
    samples = {
        { kind = 'item', id = 4112, amount = 3 },
        { kind = 'gil', amount = 1250 },
        { kind = 'exp', amount = 312, chain = 3 },
    };
    for _, e in ipairs(samples) do pcall(gains.words, e); end
    return samples;
end

local function mark(dl, e, x, y, sz, s)
    local cx, cy = x + sz / 2, y + sz / 2;
    if e.kind == 'item' then
        local icon = gfx.item(e.id);
        if icon then
            dl:AddImage(icon.ptr, pt(A, x, y), pt(B, x + sz, y + sz), pt(C, 0, 0), pt(D, 1, 1), theme.white());
        else
            dl:AddRectFilled(pt(A, x, y), pt(B, x + sz, y + sz), theme.u32(SLOT_BG, 0.9), 4 * s);
        end
        dl:AddRect(pt(A, x, y), pt(B, x + sz, y + sz), theme.u32(theme.C.line, 0.8), 4 * s, 0, 1 * s);
        return;
    end
    if e.kind == 'gil' then
        if theme.piece(dl, M.COIN, x, y, x + sz, y + sz, theme.white(), 1) then return; end
        dl:AddCircleFilled(pt(A, cx, cy), sz * 0.42, theme.u32(M.COLOUR.gil), 24);
        dl:AddCircle(pt(A, cx, cy), sz * 0.30, theme.u32(COIN_EDGE, 0.8), 24, math.max(1, s));
        return;
    end
    -- points: a diamond in the kind's colour
    local r = sz * 0.34;
    local col = M.COLOUR[e.kind] or theme.C.accent;
    dl:AddQuadFilled(pt(A, cx, cy - r), pt(B, cx + r, cy), pt(C, cx, cy + r), pt(D, cx - r, cy), theme.u32(col));
    dl:AddQuad(pt(A, cx, cy - r), pt(B, cx + r, cy), pt(C, cx, cy + r), pt(D, cx - r, cy),
        theme.u32(BLACK, 0.6), math.max(1, s));
end

---One row, its top-left at x, y, w wide, at strength a.
function M.row(dl, e, x, y, w, s, a)
    local h = M.ROW * s;
    local pushed = a < 1 and pcall(theme.pushAlpha, a);   -- (theme: its colours packed at this strength too)
    -- a dark band, fading out to the right, a thin mark of the kind's colour at its left
    local solid, clear = theme.u32(BG, 0.78), theme.u32(BG, 0);
    dl:AddRectFilledMultiColor(pt(A, x, y), pt(B, x + w, y + h), solid, clear, clear, solid);
    dl:AddRectFilled(pt(A, x, y + 2 * s), pt(B, x + 3 * s, y + h - 2 * s), theme.u32(M.COLOUR[e.kind] or theme.C.gold));
    local sz = M.ICON * s;
    mark(dl, e, x + 10 * s, y + (h - sz) / 2, sz, s);
    local tx = x + 10 * s + sz + 9 * s;
    local col = e.kind == 'level' and theme.C.accent or theme.C.title;
    W.text(dl, tx, y + (h - 17 * s) / 2, e.text or '', col, 15);
    if e.sub then
        if e.tws ~= s or e.twt ~= e.text then e.tws, e.twt, e.tw = s, e.text, W.measure(e.text or '', 15); end
        W.text(dl, tx + e.tw + 8 * s, y + (h - 15 * s) / 2 + 1 * s, e.sub, theme.C.dim, 13);
    end
    if pushed then theme.popAlpha(); end
end

local lastT;
local function draw(win)
    local s, dl = win.s, win.dl or imgui.GetWindowDrawList();
    local step = (M.ROW + M.GAP) * s;
    local bottom = win.y + win.h;
    local ed = require('modules.ui.wm').editor;
    if ed and ed.on then
        local rows = sampleRows();
        for i, e in ipairs(rows) do M.row(dl, e, win.x, bottom - (#rows - i + 1) * step + M.GAP * s, win.w, s, 1); end
        return;
    end
    local now = gains.now();
    local dt = lastT and math.max(0, math.min(0.1, now - lastT)) or 0;
    lastT = now;
    local life = gains.life();
    local list = gains.list;
    local n = #list;
    local closeUp = math.min(1, dt * M.SPEED);
    for i = 1, n do
        local e = list[i];
        local want = n - i;   -- rows from the bottom
        if not e.pos or e.pos < want then e.pos = want; end   -- (pushed up at once; closes up smoothly)
        if e.pos > want then e.pos = math.max(want, e.pos - (e.pos - want) * closeUp - dt * 0.5); end
        local a, k = gains.phase(e, now, life);
        if a > 0.01 then
            local y = bottom - (e.pos + 1) * step + M.GAP * s;
            M.row(dl, e, win.x - k * M.SLIDE * s, y, win.w, s, a);
        end
    end
end

M.def = {
    id = 'gains', label = 'Gains', hud = true, w = M.W, h = M.height(),
    -- right of the middle, under the screen's centre
    x = 0.62, anchorX = 0, y = 0.72, anchorY = 1,
    height = M.height,
    draw = draw,
    visible = function ()
        if #gains.list > 0 then return true; end
        local ed = require('modules.ui.wm').editor;
        return ed ~= nil and ed.on == true;   -- (HUD Layout: a few rows to place it by)
    end,
    passes = function () return true; end,   -- never takes a click: the game's under it
};

---settings: XIHQ's ui settings.
function M.init(settings) gains.S = settings; end

return M;
