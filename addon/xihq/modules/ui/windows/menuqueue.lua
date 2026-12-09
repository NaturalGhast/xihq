--[[
* XIHQ - the Unsupported Menu Reporter: the game menus XIHQ doesn't support yet that the player hasn't reported or skipped, kept
* per character (modules/ui/menugap). Each row: a thumbnail (its screenshot, while the file's there), the menu,
* the zone and when; Report (the Report Menu for it), Skip, Delete (the entry and XIHQ's capture). From the System
* menu; /xihq report with more than one. Every button takes the pad (modules/pad/nav).
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local gap     = require('modules.ui.menugap');

local M = { wm = nil };

M.THUMB_W, M.THUMB_H, M.ROW = 128, 72, 84;   -- at 1080p
M.ROWS_SHOWN = 5;                            -- rows before it scrolls

-- Thumbnails by file: { tex } or { missing = true }; at most one read a frame (a 4K PNG takes a moment).
local thumbs, readThisFrame = {}, false;

-- Seams (tests).
M.loadTexture = function (file)
    local f = io.open(file, 'rb');
    if not f then return nil; end
    local data = f:read('*a');
    f:close();
    local gfx = require('modules.ui.gfx');
    return gfx.fromMemory(data, #data, 0, gfx.FILTER_SMOOTH, 256, 144);
end

local function thumb(file)
    if not file then return nil; end
    local t = thumbs[file];
    if t then return t.tex; end
    if readThisFrame then return nil; end
    readThisFrame = true;
    if not gap.exists(file) then thumbs[file] = { missing = true }; return nil; end
    local ok, tex = pcall(M.loadTexture, file);
    thumbs[file] = { tex = ok and tex or nil, missing = not (ok and tex) };
    return thumbs[file].tex;
end

---Lets go of the thumbnails (the window shut).
local function forget()
    local gone = {};
    for _, t in pairs(thumbs) do if t.tex then gone[#gone + 1] = t.tex; end end
    if #gone > 0 then pcall(function () require('modules.ui.gfx').retire(gone); end); end
    thumbs = {};
end

local function when(at)
    if not at then return ''; end
    return os.date('%Y-%m-%d %H:%M', at);
end

local fresh = {};   -- records new when this opening showed them: their row's dot (until it's shut)

local function draw(win)
    readThisFrame = false;
    gap.load();
    for _, r in ipairs(gap.pending) do if not r.seen then fresh[r] = true; end end
    gap.markSeen(gap.pending);   -- shown: seen (the System dot goes)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 14 * s, win.y + 8 * s, win.w - 28 * s;
    local list = gap.pending;
    W.text(dl, x, y, #list == 0 and 'Nothing to review.' or
        ('%d to review. Report opens GitHub in your browser; you press Submit.'):format(#list), theme.C.dim, 13);
    y = y + 24 * s;
    local rows = math.min(#list, M.ROWS_SHOWN);
    local lh = rows * M.ROW * s + (rows > 0 and 4 * s or 0);   -- none: no list (the window shrinks to its line)
    local act;   -- { what, rec }: after the list is drawn
    if #list > 0 then
        imgui.SetCursorScreenPos({ x, y });
        if imgui.BeginChild('##menuqueue_list', { w, lh }, ImGuiChildFlags_NavFlattened or 0,
                bit.bor(ImGuiWindowFlags_NoBackground or 0,
                    #list > M.ROWS_SHOWN and 0 or (ImGuiWindowFlags_NoScrollbar or 0))) then   -- a scrollbar only past 5
            local ldl = imgui.GetWindowDrawList();
            local lx, ly = imgui.GetCursorScreenPos();
            local lw = w - 14 * s;
            local bw, bh = 84 * s, 26 * s;
            for i, rec in ipairs(list) do
                local ry = ly + (i - 1) * M.ROW * s;
                if i % 2 == 0 then
                    ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + M.ROW * s }, theme.u32({ 1, 1, 1 }, 0.03), 4 * s);
                end
                -- the thumbnail, or "No screenshot"
                local tx, ty, tw, th = lx + 6 * s, ry + (M.ROW - M.THUMB_H) / 2 * s, M.THUMB_W * s, M.THUMB_H * s;
                ldl:AddRectFilled({ tx, ty }, { tx + tw, ty + th }, theme.u32({ 0, 0, 0 }, 0.5), 3 * s);
                local tex = thumb(rec.shot);
                if tex then
                    ldl:AddImage(tex.ptr, { tx, ty }, { tx + tw, ty + th }, { 0, 0 }, { 1, 1 }, theme.white());
                else
                    local t = rec.shot and thumbs[rec.shot];
                    local why = (not rec.shot or (t and t.missing)) and 'No screenshot' or '...';
                    W.textCentre(ldl, tx + tw / 2, ty + th / 2 - 8 * s, why, theme.C.dim, 12);
                end
                -- the menu, the zone, when
                local cx = tx + tw + 12 * s;
                W.text(ldl, cx, ry + 10 * s, rec.menu, theme.C.title, 16);
                if fresh[rec] then W.glowDot(ldl, cx + W.measure(rec.menu, 16) + 10 * s, ry + 19 * s, 3.5 * s); end
                local zone = rec.zoneName ~= '' and ('%s (%d)'):format(rec.zoneName, rec.zone) or ('Zone %d'):format(rec.zone);
                W.text(ldl, cx, ry + 34 * s, zone, theme.C.text, 13);
                W.text(ldl, cx, ry + 54 * s, when(rec.at), theme.C.dim, 12);
                -- Report, Skip, Delete
                local by = ry + (M.ROW * s - bh) / 2;
                local bx = lx + lw - 3 * bw - 2 * 8 * s - 6 * s;
                imgui.SetCursorScreenPos({ bx, by });
                if W.button('##mq_report' .. i, 'Report', bw, bh) then act = { 'report', rec }; end
                imgui.SetCursorScreenPos({ bx + bw + 8 * s, by });
                if W.button('##mq_skip' .. i, 'Skip', bw, bh) then act = { 'skip', rec }; end
                imgui.SetCursorScreenPos({ bx + 2 * (bw + 8 * s), by });
                if W.button('##mq_delete' .. i, 'Delete', bw, bh) then act = { 'delete', rec }; end
            end
            W.reach(lx, ly + #list * M.ROW * s);
            imgui.Dummy({ 1, 1 });
        end
        imgui.EndChild();
    end
    y = y + lh + (rows > 0 and 8 or 0) * s;
    M.def.h = math.floor((y - win.y) / s + 8 + 54 + 0.5);
    if act then
        if act[1] == 'report' then gap.open(act[2]);
        elseif act[1] == 'skip' then gap.dismiss(act[2]);
        else gap.delete(act[2]); end
    end
end

M.def = {
    id = 'menuqueue', title = 'Unsupported Menu Reporter', w = 640, h = 200, x = 0.32, y = 0.22, resizable = false, draw = draw,
    visible = function () return not gap.hiding(); end,
};

local wasOpen = false;

---Each frame: /xihq report with more than one waiting opens it (the pad to it); its thumbnails let go once shut.
function M.sync()
    local wm = M.wm;
    if not wm or not wm.defs.menuqueue then return; end
    if gap.listWanted then
        gap.listWanted = false;
        wm.open('menuqueue');
        pcall(function () require('modules.pad.nav').go('menuqueue'); end);
    end
    local open = wm.isOpen('menuqueue');
    if wasOpen and not open then forget(); fresh = {}; end
    wasOpen = open;
end

function M.register(wm)
    M.wm = wm;
    if not wm.defs.menuqueue then wm.register(M.def); end
    if wm.S then wm.state('menuqueue').open = false; end
end

return M;
