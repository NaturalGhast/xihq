--[[
* XIHQ - Trade with a player, in FFXIV's manner: your offer and theirs side by side (8 places and gil each),
* your Inventory below; click an item to offer the stack, click an offered one to change how many or take it
* back. Confirm when you're happy (both must); any change undoes both confirms. When someone asks you to
* trade, this window asks you first: Accept or Decline. modules/ui/ptrade.lua talks to the server.
--]]

local imgui  = require('imgui');
local theme  = require('modules.ui.theme');
local gfx    = require('modules.ui.gfx');
local W      = require('modules.ui.widgets');
local game   = require('modules.ui.game');
local items  = require('modules.ui.windows.itemtip');
local ptrade = require('modules.ui.ptrade');

local M = {};

local V = { pick = nil, gil = { '' } };
M.V = V;

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

local function fmt(v) return require('modules.ui.windows.currency').fmt(v); end

---How many of an Inventory item are offered (in any place).
local function offered(index)
    for p = ptrade.FIRST, ptrade.LAST do local m = ptrade.mine[p]; if m and m.index == index then return p; end end
    return nil;
end
M.offered = offered;

local function places(dl, x, y, w, list, mine, okFlag, title)
    local s = theme.s;
    local cy = W.headingAt(dl, x, y, w, title, 'diamond');
    if okFlag then W.textRight(dl, x + w, y + 2 * s, 'Confirmed', theme.C.accent, 13); end
    local size, gap = 52 * s, 8 * s;
    local gx = x + (w - (4 * size + 3 * gap)) / 2;
    for p = ptrade.FIRST, ptrade.LAST do
        local col, row = (p - ptrade.FIRST) % 4, math.floor((p - ptrade.FIRST) / 4);
        imgui.SetCursorScreenPos({ gx + col * (size + gap), cy + row * (size + gap) });
        local o = list[p];
        local id = (mine and '##ptm' or '##ptt') .. p;
        if o then
            local hover, click = W.slot(id, size, gfx.item(o.id), { count = o.count, selected = mine and V.pick == p });
            if hover then items.tip(game.itemRes(o.id), { count = o.count, hint = mine and 'Click: how many, or take it back.' or nil }); end
            if click and mine then V.pick = p; end
        else
            W.slot(id, size, nil, { draw = function (d, a, b, c, e) theme.slot(d, a, b, c, e, nil, false); end });
        end
    end
    cy = cy + 2 * size + gap + 10 * s;
    local g = list[ptrade.GIL];
    W.label(dl, x + 4 * s, cy + 4 * s, 'GIL', 13);
    W.textRight(dl, x + w - 4 * s, cy + 2 * s, fmt(g and g.count or 0), g and theme.C.accent or theme.C.dim, 15, 'number');
    return cy + 26 * s;
end

local function prompt(dl, x, y, w)
    local s = theme.s;
    local who = ptrade.with and ptrade.with.name or 'Someone';
    W.text(dl, x, y, ('%s wants to trade with you.'):format(who), theme.C.title, 18);
    imgui.SetCursorScreenPos({ x, y + 44 * s });
    if W.button('##ptacc', 'Accept', 140 * s, 32 * s) then ptrade.accept(); end
    imgui.SetCursorScreenPos({ x + 150 * s, y + 44 * s });
    if W.button('##ptdec', 'Decline', 140 * s, 32 * s) then ptrade.decline(); end
end

local function trading(dl, win)
    local s = win.s;
    local x, y = win.x, win.y + 4 * s;
    local who = ptrade.with and ptrade.with.name or '?';
    W.label(dl, x, y + 4 * s, 'TRADING WITH', 12);
    W.text(dl, x + W.measure('TRADING WITH', 12, 'label') + 10 * s, y, who, theme.C.title, 18);
    y = y + 34 * s;
    local half = (win.w - 16 * s) / 2;
    local top = 210 * s;
    panel(dl, x, y, x + half, y + top);
    panel(dl, x + half + 16 * s, y, x + win.w, y + top);
    places(dl, x + 10 * s, y + 8 * s, half - 20 * s, ptrade.mine, true, ptrade.meOk, 'Your offer');
    places(dl, x + half + 26 * s, y + 8 * s, half - 20 * s, ptrade.theirs, false, ptrade.themOk, 'Their offer');
    y = y + top + 10 * s;

    -- the chosen place: how many, or out; and gil
    local p = V.pick;
    local o = p and ptrade.mine[p];
    if o then
        local it;
        for _, b in ipairs(game.bagItems(0)) do if b.index == o.index then it = b; end end
        local max = it and it.count or o.count;
        imgui.SetCursorScreenPos({ x, y });
        local d = W.stepper('##ptn', ('%d / %d'):format(o.count, max), 170 * s);
        if d ~= 0 and it then
            local n = math.max(1, math.min(max, o.count + d * (imgui.GetIO().KeyShift and 10 or 1)));
            if n ~= o.count then ptrade.put(p, it, n); end
        end
        imgui.SetCursorScreenPos({ x + 180 * s, y });
        if W.button('##ptout', 'Take back', 110 * s, 26 * s) and it then ptrade.put(p, it, 0); V.pick = nil; end
    else
        V.pick = nil;
    end
    W.label(dl, x + half - 230 * s, y + 5 * s, 'GIL', 13);
    imgui.SetCursorScreenPos({ x + half - 190 * s, y });
    imgui.PushItemWidth(120 * s);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    local entered = imgui.InputTextWithHint('##ptgil', ('up to %s'):format(fmt(game.gil())), V.gil, 12,
        bit.bor(ImGuiInputTextFlags_CharsDecimal or 0, ImGuiInputTextFlags_EnterReturnsTrue or 0));
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    imgui.SetCursorScreenPos({ x + half - 64 * s, y });
    if W.button('##ptgilset', 'Set', 64 * s, 26 * s) or entered then
        ptrade.gil(math.min(tonumber(V.gil[1]) or 0, game.gil()));
    end
    y = y + 36 * s;

    -- your inventory
    local footer = 46 * s;
    local ih = win.y + win.h - footer - y;
    panel(dl, x, y, x + win.w, y + ih);
    imgui.SetCursorScreenPos({ x + 8 * s, y + 8 * s });
    if imgui.BeginChild('##ptinv', { win.w - 16 * s, ih - 16 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local worn = game.equippedSet();
        local isz, igap = 42 * s, 6 * s;
        local per = math.max(1, math.floor((win.w - 40 * s + igap) / (isz + igap)));
        local n = 0;
        for _, it in ipairs(game.bagItems(0)) do
            if not worn[it.bag * 1000 + it.index] and (it.flags or 0) == 0 then
                if n % per ~= 0 then imgui.SameLine(0, igap); end
                n = n + 1;
                local at = offered(it.index);
                local hover, click = W.slot('##pti' .. it.index, isz, gfx.item(it.id), { count = it.count, dim = at ~= nil });
                if hover then items.tip(it.res, { count = it.count, hint = at and 'In the trade.' or 'Click: offer it.' }); end
                if click and not at then
                    local free = ptrade.freePlace();
                    if free then ptrade.put(free, it, it.count); V.pick = free; else ptrade.say('The trade is full.', false); end
                end
            end
        end
        if n == 0 then imgui.TextColored(theme.C.dim, 'Nothing in your Inventory to trade.'); end
    end
    imgui.EndChild();

    -- confirm / cancel
    local by = win.y + win.h - footer + 8 * s;
    theme.rule(dl, x, x + win.w, by - 6 * s);
    local news = ptrade.news;
    if news and ptrade.now() - news.at < 6 then W.text(dl, x, by + 6 * s, news.text, news.ok and theme.C.dim or theme.C.orange, 14); end
    local bw = 140 * s;
    imgui.SetCursorScreenPos({ x + win.w - 2 * bw - 10 * s, by });
    if W.button('##ptcancel', 'Cancel trade', bw, 30 * s) then ptrade.cancel(); end
    imgui.SetCursorScreenPos({ x + win.w - bw, by });
    if W.button('##ptok', ptrade.meOk and 'Undo confirm' or 'Confirm', bw, 30 * s) then ptrade.confirm(); end
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local st = ptrade.state;
    if st == 'open' then
        trading(dl, win);
    elseif st == 'asked' then
        prompt(dl, win.x, win.y + 10 * s, win.w);
    else
        local text = st == 'asking' and ('Waiting for %s to accept...'):format(ptrade.with and ptrade.with.name or 'them')
            or (ptrade.news and ptrade.news.text) or 'Right-click a player and choose Trade.';
        W.text(dl, win.x, win.y + 10 * s, text, theme.C.text, 16);
        if st == 'asking' then
            imgui.SetCursorScreenPos({ win.x, win.y + 50 * s });
            if W.button('##ptstop', 'Cancel', 140 * s, 30 * s) then ptrade.cancel(); end
        end
    end
    W.reach(win.x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

M.def = { id = 'ptrade', title = 'Trade', w = 760, h = 620, x = 0.30, y = 0.14, draw = draw,
    onClose = function ()   -- closing it mid-trade cancels, as the game's does
        if ptrade.state == 'open' or ptrade.state == 'asking' then ptrade.cancel(); end
        if ptrade.state == 'asked' then ptrade.decline(); end
    end };

return M;
