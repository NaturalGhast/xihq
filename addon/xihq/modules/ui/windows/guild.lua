--[[
* XIHQ - Guild Shop: a crafting guild's merchant, instead of the game's guildsho menu. Its hours and whether it is
* open at the top. Buy: what the guild sells, its stock and price; pick one, how many, Buy, then Yes. Sell: what
* the guild buys, what you have of it and its price; pick one, how many, Sell, then Yes. modules/ui/guild.lua
* talks to the server.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local items = require('modules.ui.windows.itemtip');
local guild = require('modules.ui.guild');

local M = {};
local V = { tab = 1, pick = nil, n = 1, sell = nil, sn = 1, listed = nil };
M.V = V;

local ROW = 44;

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

local function fmt(v) return require('modules.ui.windows.currency').fmt(v); end

local names = {};
function M.name(id)
    if not names[id] then names[id] = guild.itemName(id); end
    return names[id];
end

local function news(dl, x, y)
    local s = theme.s;
    for k, n in ipairs(guild.news) do
        if k > 3 or guild.now() - n.at > 60 then break; end
        W.text(dl, x, y, n.text, n.ok and theme.C.dim or theme.C.orange, 13);
        y = y + 19 * s;
    end
end

-- a row of the list: icon, name, a line under it, and a value at the right. Returns clicked.
local function itemRow(ldl, id, lx, ry, lw, itemId, title, sub, right, chosen, dim)
    local s = theme.s;
    local size = 36 * s;
    imgui.SetCursorScreenPos({ lx, ry });
    local _, _, hover = W.hit(id, lw, (ROW - 4) * s);
    if chosen then
        ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + (ROW - 4) * s }, theme.u32(theme.C.select), 4 * s);
    elseif hover then
        ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + (ROW - 4) * s }, theme.u32(theme.C.hover), 4 * s);
    end
    theme.slot(ldl, lx + 2 * s, ry + 2 * s, lx + 2 * s + size, ry + 2 * s + size, gfx.item(itemId), false);
    W.text(ldl, lx + size + 12 * s, ry + 4 * s, title, dim and theme.C.dim or theme.C.text, 14);
    if sub then W.text(ldl, lx + size + 12 * s, ry + 22 * s, sub, theme.C.dim, 12); end
    if right then W.textRight(ldl, lx + lw - 10 * s, ry + 10 * s, right, dim and theme.C.dim or theme.C.accent, 15, 'number'); end
    if hover then items.tip(game.itemRes(itemId)); end
    return imgui.IsItemClicked(0);
end

---The Sell tab's rows: what the guild buys; one it lists only to those who have it (hidden) only then. What you
---have comes first.
function M.sellRows()
    local out = {};
    for _, it in ipairs(guild.list('sell')) do
        local have = guild.have(it.id);
        if have > 0 or not it.hidden then out[#out + 1] = { it = it, have = have }; end
    end
    table.sort(out, function (a, b)
        if (a.have > 0) ~= (b.have > 0) then return a.have > 0; end
        return a.it.order < b.it.order;
    end);
    return out;
end

-- the footer: a question (Yes / No), or the count, the total and the button
local function footer(dl, x, fy, w, kind, id, n, max, why, unit)
    local s = theme.s;
    local a = guild.ask;
    if a and a.kind == kind then
        W.text(dl, x, fy + 5 * s, guild.askText(a), theme.C.orange, 14);
        local hw = 62 * s;
        imgui.SetCursorScreenPos({ x + w - 2 * hw - 6 * s, fy - 2 * s });
        if W.button('##gy' .. kind, 'Yes', hw, 30 * s) then
            local ok, err = guild.confirm();
            if not ok then guild.say(err, false); end
        end
        imgui.SetCursorScreenPos({ x + w - hw, fy - 2 * s });
        if W.button('##gn' .. kind, 'No', hw, 30 * s) then guild.cancel(); end
        return n;
    end
    if not id then
        W.text(dl, x, fy + 5 * s, kind == 'buy' and 'Choose something to buy.' or 'Choose something to sell.', theme.C.dim, 14);
        return n;
    end
    local busy = guild.pending ~= nil;
    imgui.SetCursorScreenPos({ x, fy });
    local d = W.stepper('##gn' .. kind .. 'n', kind == 'sell' and ('%d / %d'):format(n, math.max(max, 1)) or tostring(n), 150 * s);
    if d ~= 0 then n = n + d * (imgui.GetIO().KeyShift and 10 or 1); end
    n = math.max(1, math.min(math.max(max, 1), n));
    if max > 0 then
        W.text(dl, x + 164 * s, fy + 5 * s, ('Total %s gil'):format(fmt(n * (unit or 0))), theme.C.title, 14);
    else
        W.text(dl, x + 164 * s, fy + 5 * s, why or '', theme.C.orange, 14);
    end
    imgui.SetCursorScreenPos({ x + w - 130 * s, fy - 2 * s });
    local label = busy and '...' or (kind == 'buy' and 'Buy' or 'Sell');
    if W.button('##gb' .. kind, label, 130 * s, 30 * s, busy or max <= 0 or guild.status ~= 'open') then
        local ok, err;
        if kind == 'buy' then ok, err = guild.askBuy(id, n); else ok, err = guild.askSell(id, n); end
        if not ok then guild.say(err, false); end
    end
    return n;
end

local function buyTab(dl, x, y, w, h)
    local s = theme.s;
    local foot = 96 * s;
    panel(dl, x, y, x + w, y + h - foot);
    local list = guild.list('buy');
    imgui.SetCursorScreenPos({ x + 6 * s, y + 6 * s });
    if imgui.BeginChild('##gbuy', { w - 12 * s, h - foot - 12 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 26 * s;
        for _, it in ipairs(list) do
            local out = (it.stock or 0) <= 0;
            local sub = out and 'Out of stock' or ('Stock %d'):format(it.stock);
            if itemRow(ldl, '##gbi' .. it.id, lx, ry, lw, it.id, M.name(it.id), sub, fmt(it.price) .. ' gil',
                    V.pick == it.id, out) then
                if V.pick ~= it.id then guild.cancel(); end
                V.pick, V.n = it.id, 1;
            end
            ry = ry + ROW * s;
        end
        if #list == 0 then
            local t = guild.status ~= 'open' and guild.statusLine()
                or (guild.buys.done and 'The guild has nothing for sale.' or 'Waiting for the goods...');
            W.text(ldl, lx + 4 * s, ry, t, theme.C.dim, 14);
            ry = ry + 24 * s;
        end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    local fy = y + h - foot + 10 * s;
    local it = V.pick and guild.buys.items[V.pick];
    local max, why = 0, nil;
    if it then max, why = guild.buyMax(it.id); end
    V.n = footer(dl, x, fy, w, 'buy', it and it.id, V.n, max, why, it and it.price);
    news(dl, x, fy + 38 * s);
end

local function sellTab(dl, x, y, w, h)
    local s = theme.s;
    local foot = 96 * s;
    if V.listed ~= guild.vendor and guild.status == 'open' then V.listed = guild.vendor; guild.askList('sell'); end
    panel(dl, x, y, x + w, y + h - foot);
    local rows = M.sellRows();
    imgui.SetCursorScreenPos({ x + 6 * s, y + 6 * s });
    if imgui.BeginChild('##gsell', { w - 12 * s, h - foot - 12 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 26 * s;
        for _, r in ipairs(rows) do
            local it = r.it;
            local full = (it.stock or 0) >= (it.max or 0);
            local sub = ('You have %d.  Guild %d / %d%s'):format(r.have, it.stock or 0, it.max or 0, full and ' (full)' or '');
            if itemRow(ldl, '##gsi' .. it.id, lx, ry, lw, it.id, M.name(it.id), sub, fmt(it.price) .. ' gil',
                    V.sell == it.id, r.have == 0 or full) then
                if V.sell ~= it.id then guild.cancel(); end
                V.sell, V.sn = it.id, 1;
            end
            ry = ry + ROW * s;
        end
        if #rows == 0 then
            local t = guild.status ~= 'open' and guild.statusLine()
                or (guild.sells.done and 'The guild buys nothing now.' or 'Asking what the guild buys...');
            W.text(ldl, lx + 4 * s, ry, t, theme.C.dim, 14);
            ry = ry + 24 * s;
        end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    local fy = y + h - foot + 10 * s;
    local it = V.sell and guild.sells.items[V.sell];
    local max, why = 0, nil;
    if it then max, why = guild.sellMax(it.id); end
    V.sn = footer(dl, x, fy, w, 'sell', it and it.id, V.sn, max, why, it and it.price);
    news(dl, x, fy + 38 * s);
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local open = guild.status == 'open';
    W.text(dl, win.x, win.y + 2 * s, guild.statusLine(), open and theme.C.good or theme.C.orange, 14);
    imgui.SetCursorScreenPos({ win.x, win.y + 26 * s });
    local tab = W.tabs('##gtabs', { 'Buy', 'Sell' }, V.tab, win.w);
    if tab ~= V.tab then V.tab = tab; guild.cancel(); end
    local x, y = win.x, win.y + 66 * s;
    local h = win.y + win.h - y - 4 * s;
    if V.tab == 2 then sellTab(dl, x, y, win.w, h); else buyTab(dl, x, y, win.w, h); end
    local okG, g = pcall(game.gil);
    if okG and g then W.textRight(dl, x + win.w, win.y + win.h - 22 * s, ('You have %s gil'):format(fmt(g)), theme.C.dim, 13); end
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

---The guild opened (its 0x086 came): show it, on Buy.
function M.opened(wm)
    V.tab, V.pick, V.n, V.sell, V.sn, V.listed = 1, nil, 1, nil, 1, nil;
    wm.open('guild');
end

M.def = { id = 'guild', title = 'Guild Shop', w = 600, h = 640, x = 0.32, y = 0.14, draw = draw,
    subtitle = function () return guild.vendor; end,
    onClose = function () guild.close(); end };

return M;
