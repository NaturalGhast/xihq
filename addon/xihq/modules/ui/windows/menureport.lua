--[[
* XIHQ - an uncovered menu's report, before it's opened on GitHub (modules/ui/menugap): what the issue will
* say, the screenshot beside it ("Include screenshot"), Retake, a recent screenshot instead, Show file, and
* Report / Later / Skip. Every button takes the pad (modules/pad/nav). Closed by its X or Esc: Later.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local gap     = require('modules.ui.menugap');

local M = { wm = nil };
local shownFor = nil;
local pic = { rec = nil, n = nil, file = nil, tex = nil };   -- the preview's texture, for the shot shown

M.PREVIEW_W, M.PREVIEW_H = 384, 216;   -- at 1080p (the picture scaled to 16:9)

---What Report does, under the buttons and as its tooltip: the paste step only when a screenshot goes with it.
function M.footer(rec)
    return (rec and gap.hasShot(rec)) and gap.REPORT_SHOT or gap.REPORT_PLAIN;
end

-- Seams (tests).
M.loadTexture = function (file)
    local f = io.open(file, 'rb');
    if not f then return nil; end
    local data = f:read('*a');
    f:close();
    local gfx = require('modules.ui.gfx');
    return gfx.fromMemory(data, #data, 0, gfx.FILTER_SMOOTH, 1024, 576);
end

local function texture(rec)
    if not rec.shot then return nil; end
    if pic.rec ~= rec or pic.n ~= rec.version_shot or pic.file ~= rec.shot then
        if pic.tex then pcall(function () require('modules.ui.gfx').retire({ pic.tex }); end); end
        local ok, t = pcall(M.loadTexture, rec.shot);
        pic = { rec = rec, n = rec.version_shot, file = rec.shot, tex = ok and t or nil };
    end
    return pic.tex;
end

local stampOf = gap.stampOf;

local function draw(win)
    local rec = gap.report;
    if not rec then return; end
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 14 * s, win.y + 8 * s, win.w - 28 * s;
    local y0 = y;
    local pw, ph = M.PREVIEW_W * s, M.PREVIEW_H * s;
    local tw = w - pw - 14 * s;
    -- the issue as it will be opened
    W.text(dl, x, y, gap.issueTitle(rec), theme.C.title, 15, true);
    local ty = y + 24 * s;
    for line in (gap.body(rec) .. '\n'):gmatch('([^\n]*)\n') do
        for _, l in ipairs(W.wrap(line, tw, 13)) do
            W.text(dl, x, ty, l, theme.C.text, 13);
            ty = ty + 18 * s;
        end
    end
    -- the picture
    local px, py = x + tw + 14 * s, y;
    local tex = rec.include and texture(rec) or nil;
    dl:AddRectFilled({ px, py }, { px + pw, py + ph }, theme.u32({ 0, 0, 0 }, 0.5), 4 * s);
    if tex then
        dl:AddImage(tex.ptr, { px, py }, { px + pw, py + ph }, { 0, 0 }, { 1, 1 }, 0xFFFFFFFF);
    else
        local gone = rec.shot and pic.file == rec.shot and not pic.tex;   -- (its file deleted, or never saved)
        local why = not rec.include and 'Not included' or (rec.shotErr and ('No screenshot: ' .. rec.shotErr))
            or ((rec.shot and not gone) and 'Loading...' or 'No screenshot');
        W.textCentre(dl, px + pw / 2, py + ph / 2 - 8 * s, why, theme.C.dim, 13);
    end
    y = math.max(ty, py + ph) + 8 * s;
    -- picture controls (one nav level: the pad's left / right stay on a row)
    local scope = W.navScope;
    W.navScope = 'menureport';
    imgui.SetCursorScreenPos({ x, y });
    rec.include = W.toggle('##menureport_include', 'Include screenshot', rec.include ~= false);
    local bw, bx = 110 * s, x + 190 * s;   -- beside the toggle: the pad's Right goes from it to Retake
    imgui.SetCursorScreenPos({ bx, y });
    if W.button('##menureport_retake', 'Retake', bw, 24 * s) then gap.retake(); end
    imgui.SetCursorScreenPos({ bx + bw + 8 * s, y });
    if W.button('##menureport_show', 'Show file', bw, 24 * s, rec.shot == nil) then gap.showFile(rec.shot); end
    if rec.shot and imgui.IsItemHovered() then W.tip({ { gap.SHOW_FILE_TIP, theme.C.text, 13 } }); end
    y = y + 32 * s;
    -- a recent screenshot instead
    local recent = gap.recent();
    if #recent > 0 then
        W.text(dl, x, y + 4 * s, 'Or a recent one:', theme.C.dim, 13);
        local rx, rw = x + 120 * s, 76 * s;
        for i, name in ipairs(recent) do
            local cx = rx + (i - 1) * (rw + 6 * s);
            if cx + rw > x + w then break; end
            imgui.SetCursorScreenPos({ cx, y });
            local cur = rec.shot and rec.shot:match('[^\\/]+$') == name;
            if W.button('##menureport_recent' .. i, stampOf(name), rw, 24 * s, cur) then gap.pick(rec, name); end
        end
        y = y + 32 * s;
    end
    -- the answer
    y = y + 6 * s;
    local ab = (w - 20 * s) / 3;
    imgui.SetCursorScreenPos({ x, y });
    local send = W.button('##menureport_send', 'Report', ab);
    if imgui.IsItemHovered() then W.tip({ { M.footer(rec), theme.C.text, 13 } }); end
    imgui.SetCursorScreenPos({ x + ab + 10 * s, y });
    local later = W.button('##menureport_later', 'Later', ab);
    imgui.SetCursorScreenPos({ x + 2 * (ab + 10 * s), y });
    local skip = W.button('##menureport_skip', 'Skip', ab);
    W.navScope = scope;
    y = y + 28 * s;
    W.text(dl, x, y + 6 * s, M.footer(rec), theme.C.dim, 12);
    y = y + 22 * s;
    M.def.h = math.floor((y - y0) / s + 8 + 62 + 0.5);
    if send then shownFor = nil; gap.send(rec);
    elseif later then shownFor = nil; gap.close();
    elseif skip then shownFor = nil; gap.dismiss(rec); end
    if (send or later or skip) and M.wm and M.wm.isOpen('menureport') then M.wm.close('menureport'); end
end

M.def = {
    id = 'menureport', title = 'Report Menu', w = 720, h = 360, x = 0.3, y = 0.25, resizable = false, draw = draw,
    visible = function () return gap.report ~= nil and not gap.hiding(); end,
};

---Each frame: opened while a report is shown (stepping aside for a capture), closed when not. Closed by the
---player (X, Esc): Later.
function M.sync()
    local wm = M.wm;
    if not wm or not wm.defs.menureport then return; end
    local rec = gap.report;
    if rec and gap.hiding() then
        if wm.isOpen('menureport') then wm.close('menureport'); end
        shownFor = rec;   -- (back once the capture's done)
        M.away = true;
        return;
    end
    if rec and (rec ~= shownFor or M.away) then
        shownFor, M.away = rec, false;
        wm.open('menureport');
        pcall(function () require('modules.pad.nav').go('menureport'); end);   -- the pad goes to it
    elseif rec and not wm.isOpen('menureport') then
        shownFor = nil;
        gap.close();
    elseif not rec then
        shownFor = nil;
        if wm.isOpen('menureport') then wm.close('menureport'); end
    end
end

function M.register(wm)
    M.wm = wm;
    if not wm.defs.menureport then wm.register(M.def); end
    if wm.S then wm.state('menureport').open = false; end
end

return M;
