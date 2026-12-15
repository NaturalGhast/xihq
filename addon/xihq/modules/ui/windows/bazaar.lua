--[[
* XIHQ - Bazaar. "Your bazaar": every Inventory item with its price; type prices and Save (0 or empty takes
* an item off sale), and see who looks and what sells. "Browse": the goods of the player you chose (their
* menu's "View bazaar", or the game's own player menu's Bazaar); pick one, how many, Buy, then Yes (what, how
* many, the total and your gil asked first; one purchase at a time). modules/ui/bazaar.lua talks to the server.
--]]

local imgui  = require('imgui');
local theme  = require('modules.ui.theme');
local gfx    = require('modules.ui.gfx');
local W      = require('modules.ui.widgets');
local game   = require('modules.ui.game');
local items  = require('modules.ui.windows.itemtip');
local bazaar = require('modules.ui.bazaar');

local M = {};

local V = { tab = 1, edit = {}, pick = nil, n = 1 };
M.V = V;

local ROW = 44;

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

local function fmt(v) return require('modules.ui.windows.currency').fmt(v); end

-- ---------------------------------------------------------------- asking before gil goes
-- Buy asks first (what, how many, the total); Yes buys only while that is still what's picked, at that price,
-- from that seller: anything changed meanwhile (their goods sold or repriced, another pick, count or bazaar) drops
-- the ask.

---Buy: asks first. True, or false and why.
function M.askBuy(place, n)
    local sel, g = bazaar.seller, place and bazaar.goods[place];
    if not sel then return false, 'You are not looking at a bazaar.'; end
    if not g or g.count < 1 then return false, 'Choose something to buy.'; end
    if bazaar.buying then return false, 'Wait for the last purchase.'; end
    V.ask = { seller = sel.serverId, place = place, n = n, id = g.id, price = g.price };
    return true;
end

---The purchase asked about, while it still stands (nil when none, or lapsed).
function M.askNow()
    local a, sel = V.ask, bazaar.seller;
    if not a then return nil; end
    local g = bazaar.goods[a.place];
    if not sel or sel.serverId ~= a.seller or V.pick ~= a.place or V.n ~= a.n or not g or g.id ~= a.id
            or g.price ~= a.price or g.count < a.n then
        V.ask = nil;
        return nil;
    end
    return a;
end

---Yes: buys what was asked about (only while it still stands).
function M.confirmBuy()
    local a = M.askNow();
    if not a then return false, nil; end
    V.ask = nil;
    return bazaar.buy(a.place, a.n);
end

---The price box of an item: by its slot and its item, so a price typed for one item never passes to the next
---one in that slot.
local function key(it) return it.index .. ':' .. it.id; end
M.key = key;

---Prices typed that differ from now: { [index] = price }. Boxes of items no longer in their slot are dropped.
function M.changes()
    local out, here = {}, {};
    for _, m in ipairs(bazaar.mine()) do
        local k = key(m.item);
        here[k] = true;
        local e = V.edit[k];
        if e then
            local v = tonumber(e[1]) or 0;
            if v ~= m.price then out[m.item.index] = v; end
        end
    end
    for k in pairs(V.edit) do if not here[k] then V.edit[k] = nil; end end
    return out;
end

local function news(dl, x, y, w)
    local s = theme.s;
    for _, n in ipairs(bazaar.news) do
        if bazaar.now() - n.at > 120 then break; end
        W.text(dl, x, y, n.text, n.ok and theme.C.dim or theme.C.orange, 13);
        y = y + 19 * s;
    end
    return y;
end

local function yours(dl, x, y, w, h)
    local s = theme.s;
    local footer = 120 * s;
    panel(dl, x, y, x + w, y + h - footer);
    local worn = game.equippedSet();
    imgui.SetCursorScreenPos({ x + 6 * s, y + 6 * s });
    if imgui.BeginChild('##bzmine', { w - 12 * s, h - footer - 12 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 26 * s;
        local selling = 0;
        for _, m in ipairs(bazaar.mine()) do
            local it = m.item;
            if not worn[it.bag * 1000 + it.index] then
                if m.price > 0 then selling = selling + 1; end
                local size = 36 * s;
                imgui.SetCursorScreenPos({ lx, ry });
                local hover = W.slot('##bzi' .. it.index, size, gfx.item(it.id), { count = it.count });
                if hover then items.tip(it.res, { count = it.count }); end
                W.text(ldl, lx + size + 10 * s, ry + 2 * s, it.name, m.price > 0 and theme.C.accent or theme.C.text, 14);
                W.text(ldl, lx + size + 10 * s, ry + 20 * s, m.price > 0 and ('For sale at %s gil each'):format(fmt(m.price)) or 'Not for sale',
                    theme.C.dim, 12);
                local e = V.edit[key(it)];
                if not e then e = { m.price > 0 and tostring(m.price) or '' }; V.edit[key(it)] = e; end
                imgui.SetCursorScreenPos({ lx + lw - 150 * s, ry + 4 * s });
                imgui.PushItemWidth(150 * s);
                imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
                imgui.InputTextWithHint('##bzp' .. it.index, 'price', e, 10, ImGuiInputTextFlags_CharsDecimal or 0);
                imgui.PopStyleColor(1);
                imgui.PopItemWidth();
                ry = ry + ROW * s;
            end
        end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    -- footer: save, take all off sale, and what happened
    local fy = y + h - footer + 10 * s;
    local changed = 0;
    for _ in pairs(M.changes()) do changed = changed + 1; end
    imgui.SetCursorScreenPos({ x + w - 150 * s, fy });
    if W.button('##bzsave', changed > 0 and ('Save %d price%s'):format(changed, changed == 1 and '' or 's') or 'Save prices', 150 * s, 30 * s) then
        if changed > 0 then bazaar.setPrices(M.changes()); end
    end
    imgui.SetCursorScreenPos({ x + w - 310 * s, fy });
    if W.button('##bzoff', 'Take all off sale', 150 * s, 30 * s) then
        local all = {};
        for _, m in ipairs(bazaar.mine()) do if m.price > 0 then all[m.item.index] = 0; V.edit[key(m.item)] = { '' }; end end
        if next(all) then bazaar.setPrices(all); end
    end
    local who = {};
    for n in pairs(bazaar.shoppers) do who[#who + 1] = n; end
    W.text(dl, x, fy + 6 * s, #who > 0 and ('Looking now: ' .. table.concat(who, ', ')) or 'Type a price, then Save.', theme.C.dim, 13);
    news(dl, x, fy + 40 * s, w);
end

local function browse(dl, x, y, w, h)
    local s = theme.s;
    local sel = bazaar.seller;
    if not sel then
        local cy = y + 10 * s;
        for _, l in ipairs(W.wrap('Right-click a player and choose "View bazaar" to see their goods here.', w, 15)) do
            W.text(dl, x, cy, l, theme.C.dim, 15);
            cy = cy + 22 * s;
        end
        news(dl, x, cy + 10 * s, w);
        return;
    end
    W.label(dl, x, y + 4 * s, 'BAZAAR OF', 12);
    W.text(dl, x + W.measure('BAZAAR OF', 12, 'label') + 10 * s, y, sel.name, theme.C.title, 18);
    local footer = 90 * s;
    local ly = y + 34 * s;
    panel(dl, x, ly, x + w, y + h - footer);
    local list = bazaar.goodsList();
    imgui.SetCursorScreenPos({ x + 6 * s, ly + 6 * s });
    if imgui.BeginChild('##bzgoods', { w - 12 * s, y + h - footer - ly - 12 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 26 * s;
        for _, g in ipairs(list) do
            local size = 36 * s;
            imgui.SetCursorScreenPos({ lx, ry });
            local _, _, hover = W.hit('##bzg' .. g.place, lw, (ROW - 4) * s);
            if V.pick == g.place then
                ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + (ROW - 4) * s }, theme.u32(theme.C.select), 4 * s);
            elseif hover then
                ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + (ROW - 4) * s }, theme.u32(theme.C.hover), 4 * s);
            end
            local icon = gfx.item(g.id);
            theme.slot(ldl, lx + 2 * s, ry + 2 * s, lx + 2 * s + size, ry + 2 * s + size, icon, false);
            W.text(ldl, lx + size + 12 * s, ry + 4 * s, M.name(g.id), theme.C.text, 14);
            W.text(ldl, lx + size + 12 * s, ry + 22 * s, ('%d for sale'):format(g.count), theme.C.dim, 12);
            W.textRight(ldl, lx + lw - 10 * s, ry + 6 * s, fmt(g.price) .. ' gil', theme.C.accent, 15, 'number');
            if g.tax > 0 then W.textRight(ldl, lx + lw - 10 * s, ry + 24 * s, ('%g%% tax'):format(g.tax), theme.C.dim, 11); end
            if hover then items.tip(game.itemRes(g.id)); end
            if imgui.IsItemClicked(0) then V.pick, V.n = g.place, 1; end
            ry = ry + ROW * s;
        end
        if #list == 0 then W.text(ldl, lx + 4 * s, ry, 'Waiting for their goods...', theme.C.dim, 14); ry = ry + 24 * s; end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    -- buy
    local fy = y + h - footer + 10 * s;
    local g = V.pick and bazaar.goods[V.pick];
    if g and g.count > 0 then
        imgui.SetCursorScreenPos({ x, fy });
        local d = W.stepper('##bzn', ('%d / %d'):format(V.n, g.count), 170 * s);
        if d ~= 0 then V.n = math.max(1, math.min(g.count, V.n + d * (imgui.GetIO().KeyShift and 10 or 1))); end
        W.text(dl, x + 184 * s, fy + 5 * s, ('Total %s gil'):format(fmt(V.n * g.price)), theme.C.title, 14);
        imgui.SetCursorScreenPos({ x + w - 130 * s, fy - 2 * s });
        local ask = M.askNow();
        if ask then   -- asked: Yes buys, No drops it
            local hw = 63 * s;
            imgui.SetCursorScreenPos({ x + w - 130 * s, fy - 2 * s });
            if W.button('##bzyes', 'Yes', hw, 30 * s) then
                local ok, why = M.confirmBuy();
                if not ok and why then bazaar.say(why, false); end
            end
            imgui.SetCursorScreenPos({ x + w - hw, fy - 2 * s });
            if W.button('##bzno', 'No', hw, 30 * s) then V.ask = nil; end
            W.text(dl, x, fy + 30 * s, ('Buy %d %s for %s gil? You have %s gil.'):format(ask.n, M.name(ask.id),
                fmt(ask.n * ask.price), fmt(game.gil())), theme.C.orange, 13);
        else
            local busy = bazaar.buying ~= nil;
            if W.button('##bzbuy', busy and 'Buying...' or 'Buy', 130 * s, 30 * s, busy) then
                local ok, why = M.askBuy(V.pick, V.n);
                if not ok and why then bazaar.say(why, false); end
            end
        end
    else
        W.text(dl, x, fy + 5 * s, 'Choose something to buy.', theme.C.dim, 14);
    end
    imgui.SetCursorScreenPos({ x + w - 130 * s, fy + 38 * s });
    if W.button('##bzleave', 'Leave', 130 * s, 30 * s) then   -- leave their bazaar: the window goes too
        bazaar.leave();
    end
    news(dl, x, fy + 44 * s, w - 150 * s);
end

local names = {};
function M.name(id)
    if not names[id] then names[id] = bazaar.itemName(id); end
    return names[id];
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    imgui.SetCursorScreenPos({ win.x, win.y + 2 * s });
    V.tab = W.tabs('##bztabs', { 'Your bazaar', 'Browse' }, V.tab, win.w);
    local x, y = win.x, win.y + 42 * s;
    local h = win.y + win.h - y - 4 * s;
    if V.tab == 2 then browse(dl, x, y, win.w, h); else yours(dl, x, y, win.w, h); end
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

---The game's own player menu asked for someone's goods (modules/ui/bazaar.adopt): shown here.
function M.adopted(wm)
    V.tab, V.pick, V.ask = 2, nil, nil;
    if not wm.isOpen('bazaar') then wm.open('bazaar'); end
end

---Looks at someone's bazaar (from their menu).
function M.view(wm, idx)
    local e = game.entity(idx);
    local ok, why = bazaar.view(e);
    if not ok then bazaar.say(why, false); end
    V.tab, V.pick = 2, nil;
    wm.open('bazaar');
end

---Browsing ended, whatever ended it (Leave, the game, the seller, distance, a zone change): the window
---closes if it shows their goods, and opens on Your bazaar next time.
function M.ended()
    local wm = require('modules.ui.wm');
    local browsing = V.tab == 2;
    V.pick, V.n, V.tab, V.ask = nil, 1, 1, nil;
    if browsing and wm.isOpen('bazaar') then wm.close('bazaar'); end
end
bazaar.onEnd = M.ended;

M.def = { id = 'bazaar', title = 'Bazaar', w = 680, h = 620, x = 0.30, y = 0.14, draw = draw,
    onClose = function () bazaar.leave(); end };   -- closing the window while looking: leave their bazaar

return M;
