--[[
* XIHQ - Synthesis, as FFXIV's Crafting Log: the crafts down the left (with your skill), their recipes in
* the middle, and the chosen one on the right: what it makes, the crystal and materials with how many your
* Inventory holds, and Synthesize (once, or again and again). modules/ui/synth.lua does the asking.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local items = require('modules.ui.windows.itemtip');
local synth = require('modules.ui.synth');

local M = {};

local V = { craft = nil, search = { '' }, pick = nil, times = 1, scroll = false };
M.V = V;

local ROW = 30;

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

local function rowBack(dl, x, y, w, h, chosen, hover)
    local s = theme.s;
    if chosen then
        if not theme.piece(dl, theme.P.rowSelect, x, y, x + w, y + h) then
            dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.select), 4 * s);
        end
    elseif hover then
        if not theme.piece(dl, theme.P.rowHover, x, y, x + w, y + h) then
            dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.hover), 4 * s);
        end
    end
end

---Whether your Inventory holds all a recipe takes.
local function ready(r, have)
    if (have[r[4]] or 0) < 1 then return false; end
    for id, n in pairs(synth.needOf(r)) do if (have[id] or 0) < n then return false; end end
    return true;
end
M.ready = ready;

local function crafts(dl, x, y, w, have)
    local s = theme.s;
    local cy = W.headingAt(dl, x, y, w, 'Crafts', 'diamond');
    local list = { { nil, 'All' } };
    for c = 0, 7 do list[#list + 1] = { c, synth.CRAFTS[c] }; end
    for n, it in ipairs(list) do
        imgui.SetCursorScreenPos({ x, cy });
        local _, _, hover = W.hit('##sc' .. n, w, ROW * s);
        local chosen = V.craft == it[1];
        rowBack(dl, x, cy, w, ROW * s, chosen, hover);
        W.text(dl, x + 10 * s, cy + 6 * s, it[2], chosen and theme.C.title or theme.C.text, 14);
        if it[1] ~= nil then
            local sk = synth.skill(it[1]);
            if sk then W.textRight(dl, x + w - 8 * s, cy + 7 * s, tostring(sk), theme.C.dim, 12, 'number'); end
        end
        if imgui.IsItemClicked(0) then V.craft = it[1]; V.scroll = true; end
        cy = cy + ROW * s;
    end
    return cy;
end

local function recipes(dl, x, y, w, h, have)
    local s = theme.s;
    imgui.SetCursorScreenPos({ x, y });
    imgui.PushItemWidth(w);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.InputTextWithHint('##synsearch', 'Search recipes', V.search, 48);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    local ly = y + 36 * s;
    panel(dl, x, ly, x + w, y + h);
    local list = synth.list(V.craft, V.search[1]);
    imgui.SetCursorScreenPos({ x + 6 * s, ly + 6 * s });
    if imgui.BeginChild('##synlist', { w - 12 * s, y + h - ly - 12 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        if V.scroll then imgui.SetScrollY(0); V.scroll = false; end
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local ry0 = ry;
        local lw = w - 26 * s;
        if synth.load() == false then
            for _, line in ipairs(W.wrap('No recipes: needs the Craftzilla add-on.', lw, 14)) do
                W.text(ldl, lx + 4 * s, ry, line, theme.C.dim, 14);
                ry = ry + 21 * s;
            end
        elseif #list == 0 then
            W.text(ldl, lx + 4 * s, ry, 'Nothing matches.', theme.C.dim, 14);
            ry = ry + 24 * s;
        end
        -- only the rows in view are drawn (a craft has hundreds)
        local top = tonumber(imgui.GetScrollY()) or 0;
        local viewH = y + h - ly;
        local first = math.max(1, math.floor(top / (ROW * s)));
        local last = math.min(#list, first + math.ceil(viewH / (ROW * s)) + 2);
        if #list > 0 then ry = ry + (first - 1) * ROW * s; end
        for n = first, last do
            local e = list[n];
            imgui.SetCursorScreenPos({ lx, ry });
            local _, _, hover = W.hit('##sr' .. n, lw, ROW * s);
            local chosen = V.pick == e.r;
            rowBack(ldl, lx, ry, lw, ROW * s, chosen, hover);
            local ok = ready(e.r, have);
            W.text(ldl, lx + 8 * s, ry + 6 * s, e.name, ok and (chosen and theme.C.title or theme.C.text) or theme.C.dim, 14);
            W.textRight(ldl, lx + lw - 8 * s, ry + 7 * s, ('Lv %d'):format(e.level), theme.C.dim, 12, 'number');
            if imgui.IsItemClicked(0) then V.pick = e.r; end
            ry = ry + ROW * s;
        end
        W.reach(lx, math.max(ry, ry0 + #list * ROW * s));
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
end

local function line(dl, x, y, w, id, need, have, away)
    local s = theme.s;
    local size = 36 * s;
    imgui.SetCursorScreenPos({ x, y });
    local hover = W.slot('##sm' .. id .. '_' .. math.floor(y), size, gfx.item(id), {});
    if hover then items.tip(game.itemRes(id)); end
    local short = (have or 0) < need;
    W.text(dl, x + size + 10 * s, y + 2 * s, synth.name(id), short and theme.C.orange or theme.C.text, 15);
    local note = ('%d / %d'):format(have or 0, need);
    if short and (away or 0) > 0 then note = note .. (' (%d in other bags)'):format(away); end
    W.text(dl, x + size + 10 * s, y + 20 * s, note, short and theme.C.orange or theme.C.dim, 12, 'number');
    return y + size + 8 * s;
end

local function detail(dl, x, y, w, h, have, away)
    local s = theme.s;
    local r = V.pick;
    panel(dl, x, y, x + w, y + h);
    local px, py = x + 14 * s, y + 12 * s;
    if not r then
        W.text(dl, px, py, 'Choose a recipe.', theme.C.dim, 15);
        return;
    end
    -- what it makes
    local size = 52 * s;
    imgui.SetCursorScreenPos({ px, py });
    local hover = W.slot('##sres', size, gfx.item(r[6][1]), { count = (r[7][1] or 1) > 1 and r[7][1] or nil });
    if hover then items.tip(game.itemRes(r[6][1])); end
    W.text(dl, px + size + 12 * s, py + 2 * s, synth.name(r[6][1]), theme.C.title, 18);
    local parts = {};
    for _, c in ipairs(r[3]) do parts[#parts + 1] = ('%s %d'):format(synth.CRAFTS[c[1]] or '?', c[2]); end
    W.text(dl, px + size + 12 * s, py + 28 * s, table.concat(parts, ', '), theme.C.dim, 13);
    local my = py + size + 16 * s;
    -- the crystal and materials
    my = W.headingAt(dl, px, my, w - 28 * s, 'Crystal', 'diamond');
    my = line(dl, px, my, w, r[4], 1, have[r[4]], away[r[4]]);
    my = W.headingAt(dl, px, my + 2 * s, w - 28 * s, 'Materials', 'diamond');
    local order = {};
    for id, n in pairs(synth.needOf(r)) do order[#order + 1] = { id, n }; end
    table.sort(order, function (a, b) return synth.name(a[1]) < synth.name(b[1]); end);
    local colW = (w - 28 * s) / 2;
    for k, o in ipairs(order) do
        local cx = px + ((k - 1) % 2) * colW;
        local cyy = my + math.floor((k - 1) / 2) * (44 * s);
        line(dl, cx, cyy, colW, o[1], o[2], have[o[1]], away[o[1]]);
    end
    -- the buttons
    local by = y + h - 50 * s;
    theme.rule(dl, x + 10 * s, x + w - 10 * s, by - 8 * s);
    local busy = synth.state ~= nil or (synth.repeats or 0) > 0;
    if synth.canRepeat() then
        imgui.SetCursorScreenPos({ px, by });
        local d = W.stepper('##sntimes', ('%d time%s'):format(V.times, V.times == 1 and '' or 's'), 150 * s);
        if d ~= 0 then V.times = math.max(1, math.min(99, V.times + d * (imgui.GetIO().KeyShift and 10 or 1))); end
    else
        V.times = 1;
    end
    local bw = 150 * s;
    imgui.SetCursorScreenPos({ x + w - bw - 14 * s, by });
    if busy then
        if W.button('##snstop', synth.repeats > 0 and 'Stop after this' or 'Synthesizing...', bw, 32 * s) then synth.stop(); end
    elseif W.button('##sngo', 'Synthesize', bw, 32 * s) then
        local ok, why = synth.start(r, V.times - 1);
        if not ok then synth.result = { ok = false, text = why, at = synth.now() }; end
    end
    -- what happened
    local res = synth.result;
    local status;
    if synth.state then
        status = { ('Synthesizing%s...'):format(synth.repeats > 0 and (' (%d more after this)'):format(synth.repeats) or ''), theme.C.accent };
    elseif res then
        status = { res.text, res.ok and theme.C.accent or theme.C.orange };
    end
    if status then
        W.text(dl, px + 166 * s, by + 7 * s, status[1], status[2], 14);
    end
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local have, away = synth.counts();
    local x, y = win.x, win.y + 4 * s;
    local h = win.y + win.h - y - 4 * s;
    local cw = 190 * s;
    crafts(dl, x, y, cw, have);
    local rx = x + cw + 14 * s;
    local rw = 300 * s;
    recipes(dl, rx, y, rw, h, have);
    local dx = rx + rw + 14 * s;
    detail(dl, dx, y, x + win.w - dx, h, have, away);
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

---Opens the log at a recipe (the Inventory's "Synthesize" on a crystal, say).
function M.open(wm, r)
    if r then V.pick = r; end
    wm.open('synth');
end

M.def = { id = 'synth', title = 'Synthesis', w = 1060, h = 620, x = 0.22, y = 0.14, draw = draw };

return M;
