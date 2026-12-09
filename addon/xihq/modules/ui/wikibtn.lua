--[[
* XIHQ - the wiki button (a small globe): looks a name up on the wiki through lib/wiki (lookup: that page in
* the browser, else a search; slash where there's no lookup). No helper: no button.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');

local M = {};

M.SIZE = 18;   -- 1080p px

---The helper (a seam for the tests): lib/wiki when it has lookup or slash, else nil.
M.helper = function ()
    local ok, w = pcall(require, 'lib.wiki');
    if ok and type(w) == 'table' and (type(w.lookup) == 'function' or type(w.slash) == 'function') then return w; end
    return nil;
end

---Look name up (kind: 'quest', 'mission', 'keyitem', ...). True when something was asked for.
function M.open(name, kind)
    local w = M.helper();
    if not w or not name then return false; end
    if w.lookup then
        local ok, r = pcall(w.lookup, name, kind);
        return ok and r ~= false;
    end
    return (pcall(w.slash, name));
end

---Whether there's a button to draw.
function M.available() return M.helper() ~= nil; end

---A globe ("the web") centred on cx, cy, radius r: its rim, the equator and a meridian (an ellipse half its
---width). Kept that plain so it reads at 18 px; primitives only, so it scales and takes any colour.
function M.globe(dl, cx, cy, r, col, t)
    dl:AddCircle({ cx, cy }, r, col, 20, t);
    dl:AddLine({ cx - r, cy }, { cx + r, cy }, col, t);
    for _, k in ipairs({ -1, 1 }) do
        dl:AddBezierQuadratic({ cx, cy - r }, { cx + k * r, cy }, { cx, cy + r }, col, t, 12);
    end
end

---The button, its top-left at x, y (screen px), b its side: a globe, brighter when hovered. Nothing when
---there's no helper. Returns clicked.
function M.draw(dl, id, x, y, b, name, kind)
    if not M.helper() then return false; end
    local s = theme.s;
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover = W.hit(id, b, b);
    local col = theme.u32(hover and theme.C.accent or theme.C.text, hover and 1 or 0.7);
    M.globe(dl, x + b / 2, y + b / 2, b * 0.4, col, math.max(1, 1.3 * s));
    if hover then W.tip({ name and ('Wiki: ' .. name) or 'Wiki' }); end
    if imgui.IsItemClicked(0) then M.open(name, kind); return true; end
    return false;
end

return M;
