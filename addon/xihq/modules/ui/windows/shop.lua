--[[
* XIHQ - Shop: an NPC's shop (or an AFK bazaar seller's), instead of the game's Buy / Sell menu. Buy: the
* shop's goods; pick one, how many, Buy. Sell: your Inventory; pick one and how many, its price is asked,
* then Sell. modules/ui/shop.lua talks to the server.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local items = require('modules.ui.windows.itemtip');
local shop  = require('modules.ui.shop');

local M = {};
local V = { tab = 1, pick = nil, n = 1, sell = nil, sn = 1 };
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
    if not names[id] then names[id] = shop.itemName(id); end
    return names[id];
end

local function news(dl, x, y)
    local s = theme.s;
    for k, n in ipairs(shop.news) do
        if k > 3 or shop.now() - n.at > 60 then break; end
        W.text(dl, x, y, n.text, n.ok and theme.C.dim or theme.C.orange, 13);
        y = y + 19 * s;
    end
end

local function gil()
    local ok, g = pcall(game.gil);
    return ok and g or nil;
end

-- a row of the list: icon, name, a line under it, and a value at the right. Returns clicked, hover.
local function itemRow(ldl, id, lx, ry, lw, itemId, title, sub, right, chosen, count)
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
    if count and count > 1 then W.textRight(ldl, lx + size, ry + size - 12 * s, tostring(count), theme.C.title, 11, 'number'); end
    W.text(ldl, lx + size + 12 * s, ry + 4 * s, title, theme.C.text, 14);
    if sub then W.text(ldl, lx + size + 12 * s, ry + 22 * s, sub, theme.C.dim, 12); end
    if right then W.textRight(ldl, lx + lw - 10 * s, ry + 10 * s, right, theme.C.accent, 15, 'number'); end
    if hover then items.tip(game.itemRes(itemId)); end
    return imgui.IsItemClicked(0), hover;
end

M.CRAFTS = { [48] = 'Fishing', [49] = 'Woodworking', [50] = 'Smithing', [51] = 'Goldsmithing', [52] = 'Clothcraft',
    [53] = 'Leathercraft', [54] = 'Bonecraft', [55] = 'Alchemy', [56] = 'Cooking', [57] = 'Synergy', [58] = 'Chocobo Digging' };
M.RANKS = { [0] = 'Amateur', 'Recruit', 'Initiate', 'Novice', 'Apprentice', 'Journeyman', 'Craftsman', 'Artisan', 'Adept',
    'Veteran', 'Expert', 'Authority', 'Luminary', 'Master', 'Grandmaster', 'Legend' };

---What a guild shop item asks of you ('Smithing: Novice'), or nil.
function M.needs(it)
    local craft = M.CRAFTS[it.skill or 0];
    if not craft or (it.rank or 0) == 0 then return nil; end
    return ('%s: %s'):format(craft, M.RANKS[math.floor(it.rank / 100)] or '?');
end

local function buyTab(dl, x, y, w, h)
    local s = theme.s;
    local footer = 96 * s;
    panel(dl, x, y, x + w, y + h - footer);
    local list = shop.list();
    imgui.SetCursorScreenPos({ x + 6 * s, y + 6 * s });
    if imgui.BeginChild('##shbuy', { w - 12 * s, h - footer - 12 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 26 * s;
        for _, it in ipairs(list) do
            if itemRow(ldl, '##shi' .. it.index, lx, ry, lw, it.id, M.name(it.id), M.needs(it), fmt(it.price) .. ' gil',
                    V.pick == it.index) then
                V.pick, V.n = it.index, 1;
            end
            ry = ry + ROW * s;
        end
        if #list == 0 then W.text(ldl, lx + 4 * s, ry, shop.open and 'Waiting for the goods...' or 'The shop is closed.', theme.C.dim, 14); ry = ry + 24 * s; end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    local fy = y + h - footer + 10 * s;
    local it = V.pick and shop.items[V.pick];
    if it then
        imgui.SetCursorScreenPos({ x, fy });
        local d = W.stepper('##shn', tostring(V.n), 150 * s);
        if d ~= 0 then V.n = math.max(1, math.min(99, V.n + d * (imgui.GetIO().KeyShift and 10 or 1))); end
        W.text(dl, x + 164 * s, fy + 5 * s, ('Total %s gil'):format(fmt(V.n * it.price)), theme.C.title, 14);
        imgui.SetCursorScreenPos({ x + w - 130 * s, fy - 2 * s });
        if W.button('##shbuyb', 'Buy', 130 * s, 30 * s) then
            local ok, why = shop.buy(V.pick, V.n);
            if not ok then shop.say(why, false); end
        end
    else
        W.text(dl, x, fy + 5 * s, 'Choose something to buy.', theme.C.dim, 14);
    end
    news(dl, x, fy + 38 * s);
end

---An Inventory item picked on Sell: its price is asked (unless no shop takes it).
function M.pickSell(it)
    V.sell, V.sn = it.index, 1;
    shop.appraise(it, 1);
end

---The line by the count: its price, why it can't be sold, or that the shop is asked. Text, colour.
function M.sellLine(it)
    local why = shop.unsellable(it);
    if why then return why, 'warn'; end
    local st = shop.priceState(it.index);
    if st == 'price' then return ('Sells for %s gil'):format(fmt(shop.appraisal.price)), 'title'; end
    if st == 'no answer' then return 'The shop named no price. Pick it again.', 'warn'; end
    return 'Asking its price...', 'dim';
end

---Sell pressed: sold, or said why not.
function M.sellPicked(it)
    local why = shop.unsellable(it);
    local st = shop.priceState(it.index);
    if not why and st ~= 'price' then
        why = st == 'no answer' and 'The shop named no price. Pick it again.' or 'Wait for its price.';
    end
    if why then shop.say(why, false); return false; end
    local ok, err = shop.sell();
    if not ok then shop.say(err, false); return false; end
    V.sell = nil;
    return true;
end

---Hide what no shop takes (settings.ui.shop_hide_unsellable, remembered).
function M.hideUnsellable()
    local S = require('modules.ui.wm').S;
    return type(S) == 'table' and rawget(S, 'shop_hide_unsellable') == true;
end
function M.setHideUnsellable(on)
    local S = require('modules.ui.wm').S;
    if type(S) ~= 'table' then return; end
    S.shop_hide_unsellable = on == true;
    local wm = require('modules.ui.wm');
    if wm.saved then wm.saved(); end
end

---The Inventory items the Sell tab lists: not worn, and (with Hide unsellable) ones a shop takes.
function M.sellList()
    local worn = game.equippedSet();
    local hide = M.hideUnsellable();
    local out = {};
    for _, it in ipairs(game.bagItems(0)) do
        if not worn[it.bag * 1000 + it.index] and it.index ~= 0 and not (hide and shop.unsellable(it)) then
            out[#out + 1] = it;
        end
    end
    return out;
end

local function sellTab(dl, x, y, w, h)
    local s = theme.s;
    local footer = 96 * s;
    imgui.SetCursorScreenPos({ x, y });
    local hide = M.hideUnsellable();
    local now = W.toggle('##shhide', 'Hide unsellable', hide);
    if now ~= hide then M.setHideUnsellable(now); end
    y, h = y + 30 * s, h - 30 * s;
    panel(dl, x, y, x + w, y + h - footer);
    imgui.SetCursorScreenPos({ x + 6 * s, y + 6 * s });
    local chosen;
    if imgui.BeginChild('##shsell', { w - 12 * s, h - footer - 12 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 26 * s;
        for _, it in ipairs(M.sellList()) do
            local on = V.sell == it.index;
            if on then chosen = it; end
            if itemRow(ldl, '##shs' .. it.index, lx, ry, lw, it.id, it.name, shop.unsellable(it), nil, on, it.count) then
                M.pickSell(it);
                chosen = it;
            end
            ry = ry + ROW * s;
        end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    local fy = y + h - footer + 10 * s;
    if chosen then
        imgui.SetCursorScreenPos({ x, fy });
        local d = W.stepper('##shsn', ('%d / %d'):format(V.sn, chosen.count), 150 * s);
        if d ~= 0 then
            V.sn = math.max(1, math.min(chosen.count, V.sn + d * (imgui.GetIO().KeyShift and 10 or 1)));
            shop.appraise(chosen, V.sn);
        end
        local text, colour = M.sellLine(chosen);
        W.text(dl, x + 164 * s, fy + 5 * s, text, colour == 'title' and theme.C.title or colour == 'warn' and theme.C.orange or theme.C.dim, 14);
        imgui.SetCursorScreenPos({ x + w - 130 * s, fy - 2 * s });
        if W.button('##shsellb', 'Sell', 130 * s, 30 * s) then M.sellPicked(chosen); end
    else
        W.text(dl, x, fy + 5 * s, 'Choose something to sell.', theme.C.dim, 14);
    end
    news(dl, x, fy + 38 * s);
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    imgui.SetCursorScreenPos({ win.x, win.y + 2 * s });
    V.tab = W.tabs('##shtabs', { 'Buy', 'Sell' }, V.tab, win.w);
    local x, y = win.x, win.y + 42 * s;
    local h = win.y + win.h - y - 4 * s;
    if V.tab == 2 then sellTab(dl, x, y, win.w, h); else buyTab(dl, x, y, win.w, h); end
    local g = gil();
    if g then W.textRight(dl, x + win.w, win.y + win.h - 22 * s, ('You have %s gil'):format(fmt(g)), theme.C.dim, 13); end
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

---The shop opened (its packets came): show it, on Buy.
function M.opened(wm)
    V.tab, V.pick, V.n, V.sell = 1, nil, 1, nil;
    wm.open('shop');
end

M.def = { id = 'shop', title = 'Shop', w = 600, h = 620, x = 0.32, y = 0.14, draw = draw,
    subtitle = function () return shop.vendor; end,
    onClose = function () shop.close(); end };

return M;
