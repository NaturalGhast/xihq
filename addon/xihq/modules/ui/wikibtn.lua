--[[
* XIHQ - the wiki button (a small "W"): looks a name up on the wiki through lib/wiki (lookup: that page, the
* wiki's redirects followed, else a search; slash where there's no lookup yet). In its window or the
* browser, as set. No helper: no button.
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

---The button, its top-left at x, y (screen px), b its side. Nothing when there's no helper. Returns clicked.
function M.draw(dl, id, x, y, b, name, kind)
    if not M.helper() then return false; end
    local s = theme.s;
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover = W.hit(id, b, b);
    dl:AddRect({ x, y }, { x + b, y + b }, theme.u32(hover and theme.C.accent or theme.C.dim, hover and 1 or 0.7),
        3 * s, 0, 1 * s);
    W.textCentre(dl, x + b / 2, y + 2 * s, 'W', hover and theme.C.accent or theme.C.text, 12, 'label');
    if hover then W.tip({ 'Wiki' }); end
    if imgui.IsItemClicked(0) then M.open(name, kind); return true; end
    return false;
end

return M;
