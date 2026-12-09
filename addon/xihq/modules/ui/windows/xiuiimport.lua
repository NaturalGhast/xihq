--[[
* XIHQ - the XIUI hotbar import (modules/ui/xiuiimport): the job pairs found, each new or (XIHQ has bars for it
* already) Merge, Replace or Skip at a click; what can't come over; "Import" or "Not now". After Import: what
* was brought over and "Done". Closed by its X or Esc: as "Not now" (before), "Done" (after).
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local xi      = require('modules.ui.xiuiimport');
local prompts = require('modules.ui.prompts');

local M = { wm = nil };
local shownFor = nil;

M.TITLE = 'Import XIUI Hotbars';
M.IMPORT, M.NOT_NOW, M.DONE = 'Import', 'Not now', 'Done';
M.MODES = { new = 'New', merge = 'Merge', replace = 'Replace', skip = 'Skip' };
M.HELP = 'Merge fills empty slots. Replace clears the set first.';
M.MAX_LINES = 10;   -- skipped lines shown (all go to the chat)

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 14 * s, win.y + 8 * s, win.w - 28 * s;
    local y0 = y;
    local q = xi.asking;
    if not q then return; end
    local function para(text, col, size)
        for _, line in ipairs(W.wrap(text, w, size)) do
            W.text(dl, x, y, line, col, size);
            y = y + (size + 5) * s;
        end
    end
    local function list(lines)
        for i, line in ipairs(lines) do
            if i > M.MAX_LINES then
                para(('and %d more (in the chat).'):format(#lines - M.MAX_LINES), theme.C.dim, 12);
                break;
            end
            para(line, theme.C.dim, 12);
        end
    end
    local done = false;
    if not q.result then
        para('From ' .. tostring(q.who) .. ':', theme.C.text, 14);
        y = y + 2 * s;
        local any = false;
        for i, p in ipairs(q.plan) do
            if p.have > 0 then any = true; end
            W.text(dl, x + 6 * s, y + 4 * s, p.label, theme.C.accent, 14, true);
            W.text(dl, x + 90 * s, y + 5 * s, ('%d slot%s'):format(p.count, p.count == 1 and '' or 's'), theme.C.dim, 13);
            if p.have > 0 then
                W.text(dl, x + 160 * s, y + 5 * s, ('%d in XIHQ'):format(p.have), theme.C.dim, 13);
            end
            imgui.SetCursorScreenPos({ x + w - 100 * s, y });
            if W.button('##xiui_mode' .. i, M.MODES[p.mode] or p.mode, 100 * s, 24 * s) then xi.stepMode(p); end
            y = y + 28 * s;
        end
        if any then para(M.HELP, theme.C.dim, 12); end
        local nm = #(q.data.macros or {});
        if nm > 0 then
            para(('Macros: %d (folder %s).'):format(nm, xi.FOLDER), theme.C.text, 13);
        end
        if #q.data.skipped > 0 then
            y = y + 4 * s;
            para("Can't come over:", theme.C.text, 13);
            list(q.data.skipped);
        end
        y = y + 8 * s;
        local bw = (w - 10 * s) / 2;
        imgui.SetCursorScreenPos({ x, y });
        local import = W.button('##xiui_import', M.IMPORT, bw);
        imgui.SetCursorScreenPos({ x + bw + 10 * s, y });
        local later = W.button('##xiui_later', M.NOT_NOW, bw);
        y = y + 28 * s;
        if import then xi.answer(true); end
        if later then xi.answer(false); done = true; end
    else
        para(xi.summary(q.result), theme.C.text, 14);
        if #q.data.skipped > 0 then
            y = y + 4 * s;
            para('Not brought over:', theme.C.text, 13);
            list(q.data.skipped);
        end
        y = y + 8 * s;
        imgui.SetCursorScreenPos({ x + w - 120 * s, y });
        done = W.button('##xiui_done', M.DONE, 120 * s);
        y = y + 28 * s;
        if done then xi.close(); end
    end
    M.def.h = math.floor((y - y0) / s + 8 + 62 + 0.5);   -- fits what it shows (the frame's title bar and edges)
    if done then
        shownFor = nil;
        if M.wm then M.wm.close('xiuiimport'); end
    end
end

M.def = {
    id = 'xiuiimport', title = M.TITLE, w = 440, h = 300, x = 0.36, y = 0.22, resizable = false, draw = draw,
    visible = function () return xi.asking ~= nil and prompts.mayShow('xiui'); end,
};

---Each frame: opened when the import asks, closed when it doesn't. Closed by the player (X, Esc): "Not now"
---(or, after Import, "Done").
function M.sync()
    local wm = M.wm;
    if not wm or not wm.defs.xiuiimport then return; end
    -- not settled in the world (logging out, a zone, the game closing): hidden, its question kept (modules/ui/prompts)
    if require('modules.ui.prompts').hold(wm, 'xiuiimport') then shownFor = nil; return; end
    local asking = xi.asking;
    if asking and asking ~= shownFor then
        shownFor = asking;
        wm.open('xiuiimport');
    elseif asking and not wm.isOpen('xiuiimport') then
        shownFor = nil;
        if asking.result then xi.close(); else xi.answer(false); end
    elseif not asking then
        shownFor = nil;
        if wm.isOpen('xiuiimport') then wm.close('xiuiimport'); end
    end
end

---Registered with the window manager once (after the UI's own windows).
function M.register(wm)
    M.wm = wm;
    if not wm.defs.xiuiimport then wm.register(M.def); end
    if wm.S then wm.state('xiuiimport').open = false; end   -- never open from last time by itself
end

return M;
