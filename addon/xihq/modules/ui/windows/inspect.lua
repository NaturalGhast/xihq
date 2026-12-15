--[[
* XIHQ - Check: a player checked (the target menu's Check, /check, Ctrl+C), in place of the game's own check menus:
* their name and title, their jobs and levels (or that they're anonymous), their linkshell, their gear in the
* equipment menu's 4 x 4 (each piece's tooltip on hover, augments too, set against what you wear) and their bazaar
* comment. What the server sent is modules/ui/inspect's.
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local gfx     = require('modules.ui.gfx');
local W       = require('modules.ui.widgets');
local game    = require('modules.ui.game');
local items   = require('modules.ui.windows.itemtip');
local inspect = require('modules.ui.inspect');

local M = {};

-- The game's equipment menu's order: weapons; head, neck, ears; body, hands, rings; back, waist, legs, feet.
M.GRID = { { 0, 1, 2, 3 }, { 4, 9, 11, 12 }, { 5, 6, 13, 14 }, { 15, 10, 7, 8 } };
M.SLOT, M.GAP = 52, 6;
M.W, M.H = 400, 520;
M.COMMENT_LINES = 5;

-- Seams (tests).
M.titleName = function (id)
    local ok, n = pcall(function () return require('modules.ui.windows.choice').titleName(id); end);
    return ok and n or nil;
end

---The jobs line: 'WAR75/NIN37', 'WAR75', 'WAR99/NIN49 ML12' (mastered), 'Anonymous'; nil before it's known.
function M.jobsLine(c)
    if not c or not c.detailsKnown then return nil; end
    if (c.main or 0) == 0 or (c.mainLv or 0) == 0 then return 'Anonymous'; end
    local line = game.job(c.main) .. tostring(c.mainLv);
    if (c.sub or 0) ~= 0 and (c.subLv or 0) ~= 0 then line = line .. '/' .. game.job(c.sub) .. tostring(c.subLv); end
    local m = c.master;
    if m and (m.flags or 0) % 2 == 1 and (m.lv or 0) > 0 then line = line .. ' ML' .. tostring(m.lv); end
    return line;
end

---The slots, in the grid's order: { slot, label, id, extra } (id nil: empty).
function M.cells(c)
    local out = {};
    for _, row in ipairs(M.GRID) do
        for _, slot in ipairs(row) do
            local g = c and c.gear and c.gear[slot] or nil;
            out[#out + 1] = { slot = slot, label = game.SLOTS[slot].label, id = g and g.id or nil, extra = g and g.extra or nil };
        end
    end
    return out;
end

local slotIds = {};
local function slotId(slot)
    local id = slotIds[slot];
    if not id then id = '##insp' .. slot; slotIds[slot] = id; end
    return id;
end

local emptySlot;
local OPTS = { draw = nil };
local function emptyFace(dl, x0, y0, x1, y1, hov)
    require('modules.ui.windows.character').emptyGear(dl, emptySlot, x0, y0, x1, y1, hov);
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local c = inspect.cur;
    if not c then W.empty(dl, win.x + win.w / 2, win.y + win.h / 2, 'No one checked.'); return; end
    local pad = 16 * s;
    local x, y = win.x + pad, win.y + 10 * s;
    -- who: the name, the title, the jobs
    W.text(dl, x, y, c.name or '…', theme.C.title, 20, true);
    y = y + 28 * s;
    local title = c.title and M.titleName(c.title) or nil;
    if title then W.text(dl, x, y, title, theme.C.gold, 14); y = y + 21 * s; end
    local jobs = M.jobsLine(c);
    if jobs then W.text(dl, x, y, jobs, jobs == 'Anonymous' and theme.C.dim or theme.C.text, 15, 'number'); y = y + 22 * s; end
    if c.ls then
        -- their linkshell: its colour, its name
        local col = require('modules.ui.linkshell').rgb(c.ls.color);
        local r = 6 * s;
        dl:AddCircleFilled({ x + r, y + 10 * s }, r, theme.u32({ col[1], col[2], col[3] }, 1), 16);
        dl:AddCircle({ x + r, y + 10 * s }, r, theme.u32({ 1, 1, 1 }, 0.35), 16, 1 * s);
        W.text(dl, x + 2 * r + 8 * s, y, c.ls.name, theme.C.text, 14);
        y = y + 21 * s;
    end
    y = y + 6 * s;
    theme.rule(dl, win.x + 8 * s, win.x + win.w - 8 * s, y);
    y = y + 12 * s;
    -- the gear
    local size, gap = M.SLOT * s, M.GAP * s;
    local gx = win.x + (win.w - (4 * size + 3 * gap)) / 2;
    if not c.gearKnown then
        W.empty(dl, win.x + win.w / 2, y + 2 * size, '…');
    else
        for i, cell in ipairs(M.cells(c)) do
            local col, row = (i - 1) % 4, math.floor((i - 1) / 4);
            imgui.SetCursorScreenPos({ gx + col * (size + gap), y + row * (size + gap) });
            local icon = cell.id and gfx.item(cell.id) or nil;
            emptySlot = cell.slot;
            OPTS.draw = not icon and emptyFace or nil;
            local hover = W.slot(slotId(cell.slot), size, icon, OPTS);
            if hover then
                local r = cell.id and game.itemRes(cell.id) or nil;
                if r then items.tip(r, { note = cell.label, extra = cell.extra });
                else W.tip({ { cell.label, theme.C.gold, 15, true }, { cell.id and ('Item ' .. cell.id) or 'Empty', theme.C.dim, 13 } }); end
            end
        end
    end
    y = y + 4 * size + 3 * gap + 14 * s;
    -- the bazaar comment
    local text = c.comment and c.comment:gsub('^%s+', ''):gsub('%s+$', '') or '';
    if text ~= '' then
        theme.rule(dl, win.x + 8 * s, win.x + win.w - 8 * s, y);
        y = y + 8 * s;
        W.text(dl, x, y, 'Bazaar', theme.C.head, 14, true);
        y = y + 22 * s;
        local lines = W.wrap(text, win.w - 2 * pad, 14);
        for k = 1, math.min(#lines, M.COMMENT_LINES) do
            W.text(dl, x, y, lines[k], theme.C.text, 14);
            y = y + 19 * s;
        end
    end
    W.reach(win.x, win.y + win.h - 8 * s);
    imgui.Dummy({ 1, 1 });
end

M.def = { id = 'inspect', title = 'Check', w = M.W, h = M.H, x = 0.36, y = 0.18, draw = draw,
    subtitle = function () local c = inspect.cur; return c and c.name or nil; end,
    onClose = function ()
        local dbg = require('lib.debug');
        if dbg.on then dbg.log('inspect: Check window closed'); end
    end };

---The game's check came up (closed): XIHQ's window in its place.
function M.init(wm)
    inspect.onNative = function ()
        wm.open('inspect');
        local dbg = require('lib.debug');
        if dbg.on then dbg.log('inspect: Check window %s', wm.isOpen('inspect') and 'open' or 'NOT open'); end
    end
end

return M;
