--[[
* XIHQ - the welcome prompt (modules/ui/welcome), once per install: XIV's look to import (when XIV was found
* on this PC) and the theme to start with, each a swatch in its colours; a click puts it on at once.
* "Import XIV look" or "Not now" (or "Done" when XIV wasn't found). Closed by its X or Esc: as "Not now".
* After "Import XIV look" it shows the import's progress (Hide: it goes on out of sight), or why it failed
* (Try again, Close).
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local welcome = require('modules.ui.welcome');
local prompts = require('modules.ui.prompts');

local M = { wm = nil };
local shownFor = nil;   -- the question the window was opened for

M.TITLE = 'Welcome';
M.IMPORT, M.NOT_NOW, M.DONE = 'Import XIV look', 'Not now', 'Done';
M.FOUND = 'XIV found:';
M.ASK = "Import its look? It's copied from your own install.";
M.MISSING = "XIV wasn't found. You can import its look later: Settings, Windows.";
M.IMPORTING, M.FAILED = "Importing XIV's look", "The import didn't finish:";
M.HIDE, M.RETRY, M.CLOSE = 'Hide', 'Try again', 'Close';

-- the import chosen here: its progress, or why it failed
local function drawImport(win, q)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 14 * s, win.y + 8 * s, win.w - 28 * s;
    local y0 = y;
    local function para(text, col, size)
        for _, line in ipairs(W.wrap(text, w, size)) do
            W.text(dl, x, y, line, col, size);
            y = y + (size + 5) * s;
        end
    end
    if q.failed then
        para(M.FAILED, theme.C.text, 14);
        para(q.failed, theme.C.bad or theme.C.orange, 13);
    else
        para(M.IMPORTING, theme.C.text, 14);
        para(q.message or '', theme.C.dim, 13);
        y = y + 4 * s;
        dl:AddRectFilled({ x, y }, { x + w, y + 6 * s }, theme.u32({ 1, 1, 1 }, 0.12), 3 * s);
        local f = q.frac or (0.5 + 0.5 * math.sin(os.clock() * 3)) * 0.15;   -- unknown yet: a faint pulse
        dl:AddRectFilled({ x, y }, { x + w * math.max(0.02, f), y + 6 * s }, theme.u32(theme.C.accent), 3 * s);
        y = y + 6 * s;
    end
    y = y + 14 * s;
    local bw = 120 * s;
    local close = false;
    if q.failed then
        imgui.SetCursorScreenPos({ x + w - bw * 2 - 10 * s, y });
        if W.button('##welcome_retry', M.RETRY, bw) then welcome.beginImport(); end
        imgui.SetCursorScreenPos({ x + w - bw, y });
        close = W.button('##welcome_close', M.CLOSE, bw);
    else
        imgui.SetCursorScreenPos({ x + w - bw, y });
        close = W.button('##welcome_hide', M.HIDE, bw);
    end
    y = y + 28 * s;
    M.def.h = math.floor((y - y0) / s + 8 + 62 + 0.5);
    if close then
        shownFor = nil;
        welcome.hide();
        if M.wm then M.wm.close('welcome'); end
    end
end

local COLS = 4;

-- A theme's swatch: its window colour, a rule in its line colour, "Aa" in its text and accent colours.
local function swatch(dl, b, x0, y0, x1, y1, chosen, hover, s)
    local win = require('modules.ui.themes').palettes(theme.DARK, b, nil);
    local bg, line, text, accent = win.bg or { 0.1, 0.1, 0.1, 1 }, win.line or { 0.5, 0.5, 0.5, 1 },
        win.text or { 1, 1, 1, 1 }, win.accent or { 1, 0.8, 0.4, 1 };
    local r = 4 * s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ bg[1], bg[2], bg[3] }, math.max(0.9, bg[4] or 1)), r);
    dl:AddLine({ x0 + 6 * s, y0 + 9 * s }, { x1 - 6 * s, y0 + 9 * s }, theme.u32(line), 1 * s);
    W.text(dl, x0 + 7 * s, y0 + 13 * s, 'Aa', text, 15, true);
    dl:AddRectFilled({ x1 - 22 * s, y0 + 17 * s }, { x1 - 7 * s, y0 + 25 * s }, theme.u32(accent), 2 * s);
    local edge = chosen and theme.u32(theme.C.accent) or theme.u32({ 1, 1, 1 }, hover and 0.45 or 0.15);
    dl:AddRect({ x0, y0 }, { x1, y1 }, edge, r, 0, (chosen and 2 or 1) * s);
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 14 * s, win.y + 8 * s, win.w - 28 * s;
    local y0 = y;
    if welcome.importing and not welcome.asking then return drawImport(win, welcome.importing); end
    local q = welcome.asking or {};
    local function para(text, col, size)
        for _, line in ipairs(W.wrap(text, w, size)) do
            W.text(dl, x, y, line, col, size);
            y = y + (size + 5) * s;
        end
    end
    if q.found then
        para(M.FOUND, theme.C.text, 14);
        para(q.found, theme.C.dim, 13);
        y = y + 4 * s;
        para(M.ASK, theme.C.text, 14);
    else
        para(M.MISSING, theme.C.text, 14);
    end
    local list = welcome.themes();
    if #list > 1 then   -- one theme: nothing to choose
        y = y + 8 * s;
        W.text(dl, x, y, 'Theme', theme.C.head, 14, true);
        y = y + 22 * s;
        local cur = welcome.currentTheme();
        local gap = 8 * s;
        local sw = (w - gap * (COLS - 1)) / COLS;
        local sh = 30 * s;
        local themes = require('modules.ui.themes');
        for i, t in ipairs(list) do
            local c, r = (i - 1) % COLS, math.floor((i - 1) / COLS);
            local sx, sy = x + c * (sw + gap), y + r * (sh + 24 * s);
            imgui.SetCursorScreenPos({ sx, sy });
            imgui.InvisibleButton('##welcome_theme_' .. t.id, { sw, sh });
            W.navLast('##welcome_theme_' .. t.id);
            local hover = imgui.IsItemHovered();
            if imgui.IsItemClicked(0) then welcome.chooseTheme(t.id); cur = t.id; end
            swatch(dl, themes.builtin(t.id), sx, sy, sx + sw, sy + sh, cur == t.id, hover, s);
            W.text(dl, sx, sy + sh + 3 * s, t.name, cur == t.id and theme.C.title or theme.C.dim, 12);
        end
        y = y + math.ceil(#list / COLS) * (sh + 24 * s);
    end
    y = y + 8 * s;
    local import, later = false, false;
    if q.found then
        local bw = (w - 10 * s) / 2;
        imgui.SetCursorScreenPos({ x, y });
        import = W.button('##welcome_import', M.IMPORT, bw);
        imgui.SetCursorScreenPos({ x + bw + 10 * s, y });
        later = W.button('##welcome_later', M.NOT_NOW, bw);
    else
        imgui.SetCursorScreenPos({ x + w - 120 * s, y });
        later = W.button('##welcome_done', M.DONE, 120 * s);
    end
    y = y + 28 * s;
    M.def.h = math.floor((y - y0) / s + 8 + 62 + 0.5);   -- fits what it shows (the frame's title bar and edges)
    if import or later then
        shownFor = nil;
        welcome.answer(import);
        if M.wm and not welcome.up() then M.wm.close('welcome'); end   -- (importing: its progress, here)
    end
end

M.def = {
    id = 'welcome', title = M.TITLE, w = 460, h = 300, x = 0.36, y = 0.22, resizable = false, draw = draw,
    visible = function () return prompts.mayShow('welcome'); end,
};

---Each frame: opened when the welcome asks, closed when it doesn't. Closed by the player (X, Esc): "Not now".
function M.sync()
    local wm = M.wm;
    if not wm or not wm.defs.welcome then return; end
    -- not settled in the world (logging out, a zone, the game closing): hidden, its question kept (modules/ui/prompts)
    if require('modules.ui.prompts').hold(wm, 'welcome') then shownFor = nil; return; end
    local asking = welcome.up() and (welcome.asking or welcome.importing) or nil;
    if asking and asking ~= shownFor then
        shownFor = asking;
        wm.open('welcome');
    elseif asking and not wm.isOpen('welcome') then
        shownFor = nil;
        if welcome.asking then welcome.answer(false); else welcome.hide(); end   -- (importing: goes on unseen)
    elseif not asking then
        shownFor = nil;
        if wm.isOpen('welcome') then wm.close('welcome'); end
    end
end

---Registered with the window manager once (after the UI's own windows).
function M.register(wm)
    M.wm = wm;
    if not wm.defs.welcome then wm.register(M.def); end
    if wm.S then wm.state('welcome').open = false; end   -- never open from last time by itself
end

return M;
