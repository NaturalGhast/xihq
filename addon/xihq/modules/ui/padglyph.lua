--[[
* XIHQ - XIV's own controller pictures, when imported and the XIV look is on:
*   button badges   xiv\tex\pad\<xbox|ps>\<name>.png (tools/xivimport/src/padglyph.rs, from XIV's font icons):
*                   the face buttons, LB / RB / LT / RT, the D-pad, Start / Select and the sticks
*   slot marks      the cross hotbar's own (ActionCross part list 7): its face buttons and D-pad arrows
* A Switch pad (XIV has no set for it), the drawn look, or nothing imported: the drawn badges, as before.
*
* It draws in place of four drawers, wrapped by M.install (from theme.init) with their arguments and returns
* kept: modules/pad/overlay's face and shoulder, and windows/crossbar's mark and sideLabel (the LT / RT over the
* cross hotbar's groups). Each falls through to the drawn
* badge when there's no picture, so those files keep their own drawing and need nothing from here.
--]]

local gfx = require('modules.ui.gfx');

local M = {};

M.REF = 34;   -- a face button's height in the pictures: drawn at a badge's size, the rest in proportion
M.FAMILIES = { xbox = true, ps = true };

-- The cross hotbar's marks (ActionCross part list 7): button -> index, per family. Switch: the white letters
-- as the Switch names each place (its B south, A east, Y west, X north).
M.MARKS = {
    xbox   = { x = 16, y = 17, b = 18, a = 19 },
    ps     = { x = 8, y = 9, b = 10, a = 11 },
    switch = { y = 32, x = 33, a = 34, b = 35 },
    dir    = { left = 36, right = 37, up = 38, down = 39 },
};

local dir;     -- xiv\tex\pad\
local sizes;   -- glyphs.lua: { family = { name = { w, h, canvas w, canvas h } } }, or nil

local function theme() return require('modules.ui.theme'); end

---Loads the list of pictures (again after an import) and wraps the drawers.
function M.init(xivRoot)
    dir = xivRoot .. 'tex\\pad\\';
    local ok, t = pcall(dofile, dir .. 'glyphs.lua');
    sizes = (ok and type(t) == 'table') and t or nil;
    M.install();
end

---Whether XIV's pictures are in use: imported and the XIV look on.
local function look()
    local th = theme();
    return th.imported == true and th.look == true;
end
function M.on() return sizes ~= nil and look(); end

---A button's picture: tex, u1, v1, w, h (its pixels); nil when there's none.
function M.get(fam, name)
    if not (M.FAMILIES[fam] and M.on()) then return nil; end
    local sz = sizes[fam] and sizes[fam][name];
    if type(sz) ~= 'table' or not (sz[1] and sz[2] and sz[3] and sz[4]) then return nil; end
    local tex = gfx.file(dir .. fam .. '\\' .. name .. '.png');
    if not tex then return nil; end
    return tex, sz[1] / sz[3], sz[2] / sz[4], sz[1], sz[2];
end

---Draws a button's picture, left edge at x, centred on cy, unit: screen pixels per picture pixel. Returns its
---width (nothing drawn without dl: measuring), or nil when there's no picture.
function M.draw(dl, fam, name, x, cy, unit, alpha)
    local tex, u1, v1, w, h = M.get(fam, name);
    if not tex then return nil; end
    w, h = w * unit, h * unit;
    if dl then
        dl:AddImage(tex.ptr, { x, cy - h / 2 }, { x + w, cy + h / 2 }, { 0, 0 }, { u1, v1 },
            theme().u32({ 1, 1, 1 }, alpha or 1));
    end
    return w;
end

---overlay.face's picture: a face button r across centred at cx, cy. True when drawn.
function M.face(dl, cx, cy, r, btn, fam)
    local tex, _, _, w = M.get(fam, btn);
    if not tex then return false; end
    local unit = 2 * r / M.REF;
    return M.draw(dl, fam, btn, cx - w * unit / 2, cy, unit) ~= nil;
end

---overlay.shoulder's picture: which ('l1', or a chord 'l2+l1') h high, left edge at x (right edge when right).
---Returns its width, or nil when any part has no picture.
function M.shoulder(dl, x, cy, h, which, fam, right, alpha)
    local list = {};
    for part in tostring(which):gmatch('[^+]+') do
        if not M.get(fam, part) then return nil; end
        list[#list + 1] = part;
    end
    if #list == 0 then return nil; end
    local unit, gap = h / M.REF, h * 0.08;
    local w = -gap;
    for _, p in ipairs(list) do w = w + M.draw(nil, fam, p, 0, 0, unit) + gap; end
    if not dl then return w; end
    if right then x = x - w; end
    for _, p in ipairs(list) do x = x + M.draw(dl, fam, p, x, cy, unit, alpha) + gap; end
    return w;
end

---crossbar.mark's picture: XIV's cross hotbar mark for button, centred at cx, cy. True when drawn.
function M.mark(dl, cx, cy, button, family, s)
    if not look() then return false; end   -- (from the interface import: needs no glyphs.lua)
    local n = M.MARKS.dir[button] or (M.MARKS[family] or M.MARKS.xbox)[button];
    if not n then return false; end
    local k = 9 * s;   -- (the drawn mark's disc, 8 across from its middle)
    return theme().piece(dl, { 'ActionCross', 7, n }, cx - k, cy - k, cx + k, cy + k) == true;
end

-- a cross hotbar side's label ('L2', 'L2 > R2', 'R2 x2': xbar.SIDE_LABEL): L2 / R2 as glyphs, the rest as text
local TRIGGER = { L2 = 'l2', R2 = 'r2' };

---crossbar.sideLabel's picture: the side's name over its diamonds, centred on cx, top at y; dim when col is the
---theme's dim colour. True when drawn.
function M.sideLabel(dl, cx, y, side, col, s, fam)
    local ok, xb = pcall(require, 'modules.pad.xbar');
    local label = ok and xb.SIDE_LABEL and xb.SIDE_LABEL[side];
    if type(label) ~= 'string' then return false; end
    local W = require('modules.ui.widgets');
    local th = theme();
    local h, gap = 17 * s, 3 * s;
    local unit, cy = h / M.REF, y + 8 * s;
    local items, w = {}, -gap;
    for tok in label:gmatch('%S+') do
        local g = TRIGGER[tok];
        local gw;
        if g then
            gw = M.draw(nil, fam, g, 0, 0, unit);
            if not gw then return false; end   -- (a Switch pad, or not imported: the drawn name)
        else
            gw = W.measure(tok, 12, true);
        end
        items[#items + 1] = { g, tok, gw };
        w = w + gw + gap;
    end
    if #items == 0 then return false; end
    local alpha = (col == th.C.dim) and 0.5 or 1;
    local x = cx - w / 2;
    for _, it in ipairs(items) do
        if it[1] then M.draw(dl, fam, it[1], x, cy, unit, alpha);
        else W.text(dl, x, y, it[2], col, 12, true, true); end
        x = x + it[3] + gap;
    end
    return true;
end

---Wraps the drawers (once each; a reloaded module is wrapped again).
function M.install()
    local okO, ov = pcall(require, 'modules.pad.overlay');
    if okO and type(ov) == 'table' and not ov.__padglyph then
        local face, shoulder = ov.face, ov.shoulder;
        ov.face = function (dl, cx, cy, r, btn, fam, ...)
            local ok, done = pcall(M.face, dl, cx, cy, r, btn, fam or 'xbox');
            if ok and done then return; end
            return face(dl, cx, cy, r, btn, fam, ...);
        end
        ov.shoulder = function (dl, x, cy, h, which, fam, th, W, right, alpha)
            local ok, w = pcall(M.shoulder, dl, x, cy, h, which, fam or 'xbox', right, alpha);
            if ok and w then return w; end
            return shoulder(dl, x, cy, h, which, fam, th, W, right, alpha);
        end
        ov.__padglyph = true;
    end
    local okC, cb = pcall(require, 'modules.ui.windows.crossbar');
    if okC and type(cb) == 'table' and not cb.__padglyph then
        local mark = cb.mark;
        cb.mark = function (dl, cx, cy, button, family, s, ...)
            local ok, done = pcall(M.mark, dl, cx, cy, button, family, s);
            if ok and done then return; end
            return mark(dl, cx, cy, button, family, s, ...);
        end
        local sideLabel = cb.sideLabel;
        if sideLabel then
            cb.sideLabel = function (dl, cx, y, side, col, s, ...)
                local okF, fam = pcall(cb.family);
                local ok, done = pcall(M.sideLabel, dl, cx, y, side, col, s, okF and fam or 'xbox');
                if ok and done then return; end
                return sideLabel(dl, cx, y, side, col, s, ...);
            end
        end
        cb.__padglyph = true;
    end
end

return M;
