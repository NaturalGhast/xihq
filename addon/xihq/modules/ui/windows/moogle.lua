--[[
* XIHQ - the Mog House Moogle's menu: its rows as a list (the one the game's cursor is on lit), what the Moogle
* says over them, the row's help under them. Click a row, or use the game's own keys as before; Esc backs out
* a level (the game's menus do), the X closes them all. In the game's Layout / Gardening picker (no menu up)
* it's just a title and a line; Esc there is the game's. What it shows and how it answers: modules/ui/moogle.
--]]

local imgui  = require('imgui');
local theme  = require('modules.ui.theme');
local W      = require('modules.ui.widgets');
local moogle = require('modules.ui.moogle');

local M = { wm = nil };

M.W, M.W2, M.ROW, M.LINE, M.HELP, M.SPLIT = 340, 540, 26, 30, 42, 15;   -- at 1080p; SPLIT: more rows: two columns
M.OFF = { 0.48, 0.48, 0.48, 0.55 };   -- a greyed row (the game's own greyed rows: it buzzes on them)
M.REFUSED_FOR = 3;   -- seconds the why stays in the help line
local TITLE, PAD = 38, 14;   -- wm's frame

local quiet = false;   -- closing it ourselves (the game's menu went): not the X

local function columns(v) return (#v.rows > M.SPLIT) and 2 or 1; end

---The window's size (1080p) for a menu.
function M.size(v)
    local cols = columns(v);
    local rows = math.ceil(#v.rows / cols);
    local h = TITLE + PAD + (v.line and M.LINE or 0) + rows * M.ROW + 8 + M.HELP + PAD;
    return cols == 2 and M.W2 or M.W, h;
end

function M.show()
    local wm, v = M.wm, moogle.at;
    if not wm or not v then return; end
    local st = wm.state('moogle');
    st.w, st.h = M.size(v);
    if not wm.isOpen('moogle') then wm.open('moogle'); end
end

function M.hide()
    if not M.wm then return; end
    quiet = true;
    pcall(M.wm.close, 'moogle');
    quiet = false;
end

local function draw(win)
    local v = moogle.at;
    if not v then return; end
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local st = M.wm.state('moogle');
    local w, h = M.size(v);
    if st.w ~= w or st.h ~= h then st.w, st.h = w, h; end   -- another menu of the Moogle's: resized to it
    local x0, y = win.x, win.y;
    if v.line then
        W.text(dl, x0 + 2 * s, y + 3 * s, v.line, theme.C.title, 15);
        y = y + M.LINE * s;
        theme.rule(dl, x0, x0 + win.w, y - 6 * s);
    end
    local cols = columns(v);
    local per = math.ceil(#v.rows / cols);
    local gap = 10 * s;
    local cw = (win.w - (cols - 1) * gap) / cols;
    local rh = M.ROW * s;
    local helpOf;
    local busy = moogle.pending ~= nil or moogle.closing ~= nil;
    for i, r in ipairs(v.rows) do
        local c = math.floor((i - 1) / per);
        local rx, ry = x0 + c * (cw + gap), y + ((i - 1) % per) * rh;
        imgui.SetCursorScreenPos({ rx, ry });
        local _, _, hover = W.hit('##mg' .. r.id, cw, rh - 2 * s);
        local on = r.id == v.cursor or (v.kind == 'storage' and moogle.bag ~= nil and r.bag == moogle.bag);
        if on or (hover and not r.off) then theme.listRow(dl, rx, ry, rx + cw, ry + rh - 2 * s, on); end
        local col = r.off and M.OFF or ((on or hover) and theme.C.title or theme.C.text);
        local _, th = W.measure(r.label, 14);
        local ty = ry + (rh - 2 * s - th) / 2;
        W.text(dl, rx + 10 * s, ty, r.label, col, 14);
        local ex = rx + cw - 8 * s;
        if r.right then
            W.textRight(dl, ex, ty, r.right, r.off and M.OFF or theme.C.dim, 13, 'number');
            ex = ex - W.measure(r.right, 13, 'number') - 10 * s;
        end
        if r.now then W.textRight(dl, ex, ty, r.now, theme.C.accent, 13); end
        if hover then helpOf = r; end
        if hover and not busy and imgui.IsItemClicked(0) then moogle.choose(r.id); end
    end
    -- the help line: the row under the mouse, else the one the cursor is on
    if not helpOf then for _, r in ipairs(v.rows) do if r.id == v.cursor then helpOf = r; end end end
    local hy = y + per * rh + 8 * s;
    theme.rule(dl, x0, x0 + win.w, hy - 4 * s);
    local help = helpOf and (helpOf.help or (helpOf.right and (helpOf.label .. '  ' .. helpOf.right))) or v.help;
    local refused = moogle.refused;
    local said = refused and moogle.now() - refused.t < M.REFUSED_FOR;
    if said then help = refused.text; end
    if help then
        for k, l in ipairs(W.wrap(help, win.w - 4 * s, 13)) do
            if k > 2 then break; end
            W.text(dl, x0 + 2 * s, hy + 2 * s + (k - 1) * 18 * s, l, said and theme.C.orange or theme.C.dim, 13);
        end
    end
end

M.def = {
    id = 'moogle', title = 'Moogle', gameKeys = true, w = M.W, h = 300, x = 0.30, y = 0.26, resizable = false,
    titleText = function () return moogle.at and moogle.at.title or 'Moogle'; end,
    draw = draw,
    visible = function () return moogle.at ~= nil; end,
    -- the X: closes all the Moogle's menus (Esc goes to the game's, a level at a time)
    onClose = function () if not quiet then moogle.closeAll(); end end,
};

function M.init(wm)
    M.wm = wm;
    moogle.onShow, moogle.onHide = M.show, M.hide;
end

return M;
