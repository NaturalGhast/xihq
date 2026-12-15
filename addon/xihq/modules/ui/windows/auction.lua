--[[
* XIHQ - the Auction House, in the manner of FFXIV's Market Board:
*
*   Browse      the categories as the game groups them; a category's items with how many are for sale
*               (one at a time, and stacks); the chosen item's last sales; bid on one or a stack. Filters
*               (modules/ui/ahfilter): level range, job, race, for sale only, sort; search over all browsed
*               categories (only those already loaded: asking the server for all ~60 at once is too much)
*   Sell        your Inventory; the chosen item's last sales; a price, then List (asks the fee, then lists)
*   Your sales  your 7 sale slots; take one back
*
* The lists come from the search server (modules/ui/ahsearch.lua), the rest from the map server
* (modules/ui/auction.lua). The server answers only in a town with an auction house.
* On the live game (auction.route 'game') the lists come through the game's own menu, hidden under this
* window (modules/ui/ahgame): one request per pick, as its keys make them; nothing asked again by itself.
* An item's prices need its category (the game's way to them): the Sell tab has them for items browsed.
--]]

local imgui    = require('imgui');
local theme    = require('modules.ui.theme');
local gfx      = require('modules.ui.gfx');
local W        = require('modules.ui.widgets');
local game     = require('modules.ui.game');
local items    = require('modules.ui.windows.itemtip');
local auction  = require('modules.ui.auction');
local ahsearch = require('modules.ui.ahsearch');
local ahfilter = require('modules.ui.ahfilter');
local ahgame   = require('modules.ui.ahgame');

local M = {};

-- The game's categories (item_basic.aH), grouped as its menus group them.
M.GROUPS = {
    { 'Weapons', { { 1, 'Hand-to-Hand' }, { 2, 'Daggers' }, { 3, 'Swords' }, { 4, 'Great Swords' }, { 5, 'Axes' },
        { 6, 'Great Axes' }, { 7, 'Scythes' }, { 8, 'Polearms' }, { 9, 'Katana' }, { 10, 'Great Katana' }, { 11, 'Clubs' },
        { 12, 'Staves' }, { 13, 'Ranged' }, { 14, 'Instruments' }, { 15, 'Ammunition' }, { 47, 'Fishing Gear' },
        { 48, 'Pet Items' }, { 62, 'Grips' } } },
    { 'Armor', { { 16, 'Shields' }, { 17, 'Head' }, { 18, 'Body' }, { 19, 'Hands' }, { 20, 'Legs' }, { 21, 'Feet' },
        { 22, 'Neck' }, { 23, 'Waist' }, { 24, 'Earrings' }, { 25, 'Rings' }, { 26, 'Back' } } },
    { 'Scrolls', { { 28, 'White Magic' }, { 29, 'Black Magic' }, { 30, 'Summoning' }, { 31, 'Ninjutsu' },
        { 32, 'Songs' }, { 60, 'Dice' }, { 45, 'Geomancy' } } },
    { 'Medicines', { { 33, 'Medicines' } } },
    { 'Furnishings', { { 34, 'Furnishings' } } },
    { 'Crystals', { { 35, 'Crystals' } } },
    { 'Materials', { { 38, 'Smithing' }, { 39, 'Goldsmithing' }, { 40, 'Clothcraft' }, { 41, 'Leathercraft' },
        { 42, 'Bonecraft' }, { 43, 'Woodworking' }, { 44, 'Alchemy' }, { 63, 'Alchemy 2' } } },
    { 'Food', { { 51, 'Fish' }, { 52, 'Meat & Eggs' }, { 53, 'Seafood' }, { 54, 'Vegetables' }, { 55, 'Soups' },
        { 56, 'Breads & Rice' }, { 57, 'Sweets' }, { 58, 'Drinks' }, { 59, 'Ingredients' } } },
    { 'Others', { { 36, 'Cards' }, { 37, 'Cursed Items' }, { 49, 'Ninja Tools' }, { 50, 'Beast-made' },
        { 61, 'Automaton' }, { 46, 'Misc.' }, { 64, 'Misc. 2' }, { 65, 'Misc. 3' } } },
};

local V = {
    tab = 1, open = { [1] = true }, cat = nil, search = { '' }, lvMin = { '' }, lvMax = { '' }, lvSet = false,
    pick = nil, pickCat = nil, stack = false, bid = { '' },
    sell = nil, sellStack = false, price = { '' },
};
M.V = V;

-- ---------------------------------------------------------------- asking before gil goes
-- A bid or a listing is asked first (what, how many, how much; a listing's fee) and sent on Yes only. The ask
-- lapses when anything in it changes meanwhile: the item, Single/Stack, the amount. Single/Stack clears the
-- amount typed, so a stack's price is never bid on (or listed for) one, nor one's for a stack.

local function amount(text) return math.floor(tonumber(text) or 0); end

---Single or Stack to bid on: a change clears the bid typed, and any ask.
function M.setStack(v)
    v = v == true;
    if v ~= V.stack then V.stack, V.bid[1], V.bidAsk = v, '', nil; end
end

---Bid (or Enter in the box): asks first. True, or false and why.
function M.askBid(id, stack, text)
    local price = amount(text);
    if not id then return false, 'Choose an item.'; end
    if price < 1 then return false, 'Type your bid.'; end
    V.bidAsk = { id = id, stack = stack == true, price = price };
    return true;
end

---The bid asked about, while it is still what is on screen (nil when none, or lapsed).
function M.bidAskNow(id, stack, text)
    local a = V.bidAsk;
    if a and (a.id ~= id or a.stack ~= (stack == true) or a.price ~= amount(text)) then V.bidAsk, a = nil, nil; end
    return a;
end

---Yes: the bid asked about is sent (only while it still stands).
function M.confirmBid(id, stack, text)
    local a = M.bidAskNow(id, stack, text);
    if not a then return false, nil; end
    V.bidAsk = nil;
    return auction.bid(a.id, a.price, a.stack);
end

---Single or Stack to sell: a change clears the price typed, its fee and any ask.
function M.setSellStack(v)
    v = v == true;
    if v ~= V.sellStack then
        V.sellStack, V.price[1], V.listAsk, V.listAfterFee = v, '', nil, nil;
        auction.fee = nil;
    end
end

---The listing asked about, while the fee answered is for just what is on screen (it: the item there now).
function M.listAskNow(it)
    local a, f = V.listAsk, auction.fee;
    if not a then return nil; end
    if not (it and f and f.fee and a.index == it.index and a.id == it.id and f.index == it.index and f.id == it.id
            and a.stack == V.sellStack and f.stack == V.sellStack and a.price == amount(V.price[1]) and f.price == a.price) then
        V.listAsk = nil;
        return nil;
    end
    return a;
end

---Yes: lists what was asked about (only while it still stands).
function M.confirmList(it)
    local a = M.listAskNow(it);
    if not a then return false, nil; end
    V.listAsk = nil;
    return auction.list();
end

-- what the search server said: lists[cat] = { items, total, done, at, err }; hist[id .. s] = { sales, stock, ... }
M.lists, M.hist = {}, {};

local ROW = 30;

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end
local function fmt(v) return require('modules.ui.windows.currency').fmt(v); end
local function rowBack(dl, x, y, w, h, chosen, hover)
    if chosen then dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.select), 4 * theme.s);
    elseif hover then dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.hover), 4 * theme.s); end
end

local names = {};
function M.name(id)
    if not names[id] then names[id] = auction.itemName(id); end
    return names[id];
end

local function viaGame() return auction.route() == 'game'; end

local GAME_ERR = {
    counter = 'Talk to an Auction Counter to browse.',
    zone = 'No Auction House in this zone.',
    closed = 'The auction menu closed. Talk to the counter again.',
    ['no answer'] = 'No answer.',
    ['not listed'] = 'Not listed here.',
    browse = 'Browse its category for its prices.',
    error = 'Couldn\'t read the game\'s auction menu.',
};
---What a list's or history's error says.
function M.errText(err)
    if viaGame() then return GAME_ERR[err] or ('No answer (' .. tostring(err) .. ').'); end
    return 'The search server did not answer (' .. tostring(err) .. ').';
end

---A browsed item's category (the live game's way to its prices), or nil.
function M.catOf(id)
    for cat, l in pairs(M.lists) do
        for _, it in ipairs(l.items or {}) do if it.id == id then return cat; end end
    end
    return nil;
end

---The live game: a category through the game's menu, once per pick (force: picked again).
local function gameCategory(cat, force)
    local l = M.lists[cat];
    if l and not force and (l.pending or l.at) then return; end
    M.lists[cat] = { pending = true, items = l and l.items or {}, total = l and l.total or 0 };
    ahgame.ask('list', cat, function (r, err)
        if err == 'canceled' then M.lists[cat] = l; return; end
        local items = r and r.items or (l and l.items) or {};
        if r and #(r.items or {}) > 0 then err = nil; end   -- (its rows came: no error)
        M.lists[cat] = { items = items, total = r and r.total or (l and l.total) or 0, at = auction.now(), err = err };
    end);
end

---Asks the search server for a category (again after a minute).
function M.loadCategory(cat, force)
    if viaGame() then return gameCategory(cat, force); end
    local l = M.lists[cat];
    if l and not force and (l.pending or (l.at and auction.now() - l.at < 60)) then return; end
    M.lists[cat] = { pending = true, items = l and l.items or {} };
    ahsearch.ask('list', cat, function (r, err)
        M.lists[cat] = { items = r and r.items or {}, total = r and r.total or 0, at = auction.now(), err = err };
    end);
end

---The live game: an item's sales through the game's menu (its category's list, the item, History), once.
local function gameHistory(key, id, stack, force, cat)
    local h = M.hist[key];
    if h and not force then return h; end
    cat = cat or M.catOf(id);
    if not cat then return { sales = {}, err = 'browse' }; end
    M.hist[key] = { pending = true, sales = h and h.sales or {} };
    ahgame.ask('history', { cat = cat, id = id, stack = stack, onList = function (l)
        M.lists[cat] = { items = l.items, total = l.total, at = auction.now() };
    end }, function (r, err)
        if err == 'canceled' then M.hist[key] = h; return; end
        M.hist[key] = { sales = r and r.sales or (h and h.sales) or {}, stock = r and r.stock or 0, at = auction.now(), err = err };
    end);
    return M.hist[key];
end

---Drops an item's failed histories (the live game: picking it again asks again).
function M.retry(id)
    for _, k in ipairs({ id .. 's', id .. '1' }) do
        if M.hist[k] and M.hist[k].err then M.hist[k] = nil; end
    end
end

---Asks for an item's sales (singles or stacks). cat: its category (the live game's way to them).
function M.loadHistory(id, stack, force, cat)
    local key = id .. (stack and 's' or '1');
    if viaGame() then return gameHistory(key, id, stack, force, cat); end
    local h = M.hist[key];
    if h and not force and (h.pending or (h.at and auction.now() - h.at < 30)) then return h; end
    M.hist[key] = { pending = true, sales = h and h.sales or {} };
    ahsearch.ask('history', { id = id, stack = stack }, function (r, err)
        M.hist[key] = { sales = r and r.sales or {}, stock = r and r.stock or 0, at = auction.now(), err = err };
    end);
    return M.hist[key];
end

-- the Browse filters (modules/ui/ahfilter), kept in settings.ui.ah_filter (here when there are no settings)
M.loose = {};
function M.filters() return ahfilter.state(require('modules.ui.wm').S or M.loose); end
local function saveFilters()
    local wm = require('modules.ui.wm');
    if wm.saved then wm.saved(); end
end

local resOf = {};
local function res(id)
    if resOf[id] == nil then resOf[id] = game.itemRes(id) or false; end
    return resOf[id] or nil;
end
M.me = ahfilter.me;   -- seam for tests

---Whether the search runs over every loaded category.
local function searchingAll(f)
    return f.all_cats and (V.search[1] or '') ~= '';
end

---How many categories are loaded.
function M.loaded()
    local n = 0;
    for _, l in pairs(M.lists) do if l.items and #l.items > 0 then n = n + 1; end end
    return n;
end

---The items to show: the category's (or, searching all, every loaded category's), filtered and sorted.
function M.rows(cat)
    local f = M.filters();
    local sources = {};
    if searchingAll(f) then
        for _, grp in ipairs(M.GROUPS) do
            for _, c in ipairs(grp[2]) do
                local l = M.lists[c[1]];
                if l then sources[#sources + 1] = { cat = c[1], items = l.items }; end
            end
        end
    elseif cat and M.lists[cat] then
        sources[1] = { cat = cat, items = M.lists[cat].items };
    end
    return ahfilter.rows({ sources = sources, query = (V.search[1] or ''):lower(), f = f, me = M.me(), res = res, name = M.name });
end

local function stackSize(id)
    local r = game.itemRes(id);
    return r and (r.StackSize or 1) or 1;
end

-- ---------------------------------------------------------------- pieces

---An item's last sales, newest first, in a box.
local function sales(dl, x, y, w, h, id, stack, cat)
    local s = theme.s;
    local hs = M.loadHistory(id, stack, false, cat);
    W.label(dl, x, y, stack and 'LAST SALES (STACKS)' or 'LAST SALES', 12);
    y = y + 20 * s;
    panel(dl, x, y, x + w, y + h - 20 * s);
    local cy = y + 8 * s;
    if hs.err then
        for _, line in ipairs(W.wrap(M.errText(hs.err), w - 20 * s, 13)) do
            W.text(dl, x + 10 * s, cy, line, theme.C.orange, 13); cy = cy + 19 * s;
        end
        return;
    end
    if hs.pending and #hs.sales == 0 then W.text(dl, x + 10 * s, cy, 'Asking...', theme.C.dim, 13); return; end
    if #hs.sales == 0 then W.text(dl, x + 10 * s, cy, 'No sales yet.', theme.C.dim, 13); return; end
    -- one layout for every row: the date in a column after the widest price, the names after it, or
    -- under each row when any would not fit beside it
    local left, right, gap = x + 10 * s, x + w - 10 * s, 14 * s;
    local rows, pw, ww = {}, 100 * s, 0;
    for k = #hs.sales, 1, -1 do
        local sale = hs.sales[k];
        local r = { price = fmt(sale.price) .. ' gil', date = os.date('%Y-%m-%d', sale.date),
            who = ('%s > %s'):format(sale.seller, sale.buyer) };
        pw = math.max(pw, W.measure(r.price, 14, 'number'));
        ww = math.max(ww, W.measure(r.who, 12));
        rows[#rows + 1] = r;
    end
    local dw = W.measure('0000-00-00', 12, 'number');
    local dx = math.min(left + pw + gap, right - dw);
    local under = dx + dw + gap + ww > right;
    for _, r in ipairs(rows) do
        if cy > y + h - (under and 58 or 40) * s then break; end
        W.text(dl, left, cy, r.price, theme.C.accent, 14, 'number');
        W.text(dl, dx, cy + 1 * s, r.date, theme.C.dim, 12, 'number');
        if under then
            cy = cy + 18 * s;
            W.text(dl, left + 12 * s, cy, M.clip(r.who, right - left - 12 * s, 12), theme.C.dim, 12);
            cy = cy + 23 * s;
        else
            W.textRight(dl, right, cy + 1 * s, r.who, theme.C.dim, 12);
            cy = cy + 21 * s;
        end
    end
end

---Text cut to a width, with '...' when cut.
function M.clip(text, width, size)
    if W.measure(text, size) <= width then return text; end
    local n = #text;
    while n > 0 and W.measure(text:sub(1, n) .. '...', size) > width do n = n - 1; end
    return text:sub(1, n) .. '...';
end

---Lines of text wrapped to a width (all on one line when no width). Returns y under them.
local function lines(dl, x, y, text, col, size, width)
    local s = theme.s;
    for _, line in ipairs(width and W.wrap(text, width, size) or { text }) do
        W.text(dl, x, y, line, col, size);
        y = y + (size + 5) * s;
    end
    return y;
end

---The last answers (and a warning when none came), wrapped to width when given.
local function news(dl, x, y, width)
    for k, n in ipairs(auction.news) do
        if k > 2 or auction.now() - n.at > 20 then break; end
        y = lines(dl, x, y, n.text, n.ok and theme.C.dim or theme.C.orange, 13, width);
    end
    if auction.unanswered() then
        lines(dl, x, y, 'No answer: the auction house answers only in a town that has one.', theme.C.orange, 13, width);
    end
end

-- ---------------------------------------------------------------- Browse

local function categories(dl, x, y, w, h)
    local s = theme.s;
    panel(dl, x, y, x + w, y + h);
    imgui.SetCursorScreenPos({ x + 6 * s, y + 6 * s });
    if imgui.BeginChild('##ahcats', { w - 12 * s, h - 12 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 26 * s;
        for g, grp in ipairs(M.GROUPS) do
            local single = #grp[2] == 1;
            imgui.SetCursorScreenPos({ lx, ry });
            local _, _, hover = W.hit('##ahg' .. g, lw, 26 * s);
            local chosen = single and V.cat == grp[2][1][1];
            rowBack(ldl, lx, ry, lw, 26 * s, chosen, hover);
            W.text(ldl, lx + 8 * s, ry + 4 * s, (single and '' or (V.open[g] and '- ' or '+ ')) .. grp[1], chosen and theme.C.title or theme.C.text, 15);
            if imgui.IsItemClicked(0) then
                if single then V.cat, V.pick, V.pickCat = grp[2][1][1], nil, nil; M.loadCategory(V.cat, viaGame()); else V.open[g] = not V.open[g]; end
            end
            ry = ry + 28 * s;
            if V.open[g] and not single then
                for _, c in ipairs(grp[2]) do
                    imgui.SetCursorScreenPos({ lx, ry });
                    local _, _, hv = W.hit('##ahc' .. c[1], lw, 24 * s);
                    rowBack(ldl, lx, ry, lw, 24 * s, V.cat == c[1], hv);
                    W.text(ldl, lx + 26 * s, ry + 4 * s, c[2], V.cat == c[1] and theme.C.title or theme.C.dim, 14);
                    if imgui.IsItemClicked(0) then V.cat, V.pick, V.pickCat = c[1], nil, nil; M.loadCategory(V.cat, viaGame()); end
                    ry = ry + 25 * s;
                end
            end
        end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
end

---A small box for a level (1-99, empty: none); returns the level when it changed.
local function levelBox(id, buf, x, y, w)
    imgui.SetCursorScreenPos({ x, y });
    imgui.PushItemWidth(w);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    local before = buf[1];
    imgui.InputTextWithHint(id, '-', buf, 3, ImGuiInputTextFlags_CharsDecimal or 0);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    if buf[1] ~= before then return ahfilter.parseLevel(buf[1]); end
    return nil;
end

---The search and filters over the item list. Returns the y under them, and whether gear filters show.
local function filterBar(dl, x, y, w)
    local s = theme.s;
    local f = M.filters();
    local me = M.me();
    local changed = false;
    if not V.lvSet then   -- the boxes from settings, once
        V.lvSet = true;
        V.lvMin[1] = f.lv_min > 0 and tostring(f.lv_min) or '';
        V.lvMax[1] = f.lv_max > 0 and tostring(f.lv_max) or '';
    end
    -- search, and over every loaded category or this one
    local allW = 24 * s + W.measure('All browsed', 13);
    imgui.SetCursorScreenPos({ x, y });
    imgui.PushItemWidth(w - allW - 10 * s);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.InputTextWithHint('##ahsearch', f.all_cats and ('Search %d browsed'):format(M.loaded()) or 'Search this category', V.search, 48);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    imgui.SetCursorScreenPos({ x + w - allW, y + 1 * s });
    local all = W.toggle('##ahall', 'All browsed', f.all_cats);
    if all ~= f.all_cats then f.all_cats, changed = all, true; end
    -- for sale only, reset (the list sorts by its column headers)
    local ry = y + 32 * s;
    imgui.SetCursorScreenPos({ x, ry + 1 * s });
    local stocked = W.toggle('##ahstocked', 'For sale only', f.for_sale);
    if stocked ~= f.for_sale then f.for_sale, changed = stocked, true; end
    local resetW = 56 * s;
    imgui.SetCursorScreenPos({ x + w - resetW, ry });
    local clean = ahfilter.isDefault(f) and (V.search[1] or '') == '';
    if W.button('##ahreset', 'Reset', resetW, 26 * s, clean) then
        ahfilter.reset(f);
        V.search[1], V.lvMin[1], V.lvMax[1] = '', '', '';
        changed = true;
    end
    ry = ry + 32 * s;
    -- gear: level range, race, job
    local gear = ahfilter.gearCat(V.cat) or f.all_cats;
    if gear then
        W.label(dl, x + 2 * s, ry + 6 * s, 'LV', 12);
        local bw = 40 * s;
        local v = levelBox('##ahlvmin', V.lvMin, x + 26 * s, ry, bw);
        if v then f.lv_min, changed = v, true; end
        W.text(dl, x + 26 * s + bw + 5 * s, ry + 4 * s, '-', theme.C.dim, 14);
        v = levelBox('##ahlvmax', V.lvMax, x + 26 * s + bw + 16 * s, ry, bw);
        if v then f.lv_max, changed = v, true; end
        local raceW = 24 * s + W.measure('My race', 13);
        imgui.SetCursorScreenPos({ x + w - raceW, ry + 1 * s });
        local race = W.toggle('##ahrace', 'My race', f.race_on);
        if race ~= f.race_on then f.race_on, changed = race, true; end
        ry = ry + 32 * s;
        imgui.SetCursorScreenPos({ x, ry + 1 * s });
        local jobOn = W.toggle('##ahjob', 'Job', f.job_on);
        if jobOn ~= f.job_on then f.job_on, changed = jobOn, true; end
        local mine = game.job(me.job);
        local jobs = { { key = 0, label = 'My job', note = mine ~= '' and mine or nil } };
        for j = 1, #game.JOBS do jobs[#jobs + 1] = { key = j, label = game.JOB_NAMES[j], note = game.JOBS[j] }; end
        local text = f.job_pick > 0 and (game.JOB_NAMES[f.job_pick] or '?') or ('My job' .. (mine ~= '' and (' (' .. mine .. ')') or ''));
        local jx = x + 24 * s + W.measure('Job', 13) + 12 * s;
        imgui.SetCursorScreenPos({ jx, ry });
        W.dropdown('##ahjobpick', text, math.min(180 * s, x + w - jx), jobs, f.job_pick,
            function (k) f.job_pick, f.job_on = k, true; saveFilters(); end);
        ry = ry + 32 * s;
    end
    if changed then saveFilters(); end
    return ry, gear;
end

---The columns' names over the list: the item, its level (gear), how many sold one at a time, and in stacks.
---A click sorts by that column, again the other way; an arrow marks the one in use.
local function headers(dl, x, y, w, gear, f)
    local s = theme.s;
    local cols = {
        { key = 'name', id = 'ahcolname', label = 'ITEM', x0 = x + 8 * s, x1 = x + w - (gear and 180 or 140) * s },
        { key = 'single', id = 'ahcolsingle', label = 'SINGLE', x0 = x + w - 140 * s, x1 = x + w - 82 * s, right = true },
        { key = 'stack', id = 'ahcolstack', label = 'STACK', x0 = x + w - 82 * s, x1 = x + w - 20 * s, right = true },
    };
    if gear then table.insert(cols, 2, { key = 'level', id = 'ahcollevel', label = 'LV', x0 = x + w - 180 * s, x1 = x + w - 140 * s, right = true }); end
    W.sortHeaders(dl, y, cols, f.order, f.desc, function (key) ahfilter.setOrder(f, key); saveFilters(); end);
end

local function itemList(dl, x, y, w, h)
    local s = theme.s;
    local hy, gear = filterBar(dl, x, y, w);
    -- the columns' names, over the list: the item, its level (gear), how many sold one at a time, and in stacks
    hy = hy + 4 * s;
    local f = M.filters();
    headers(dl, x, hy, w, gear, f);
    local ly = hy + 20 * s;
    panel(dl, x, ly, x + w, y + h);
    local all = searchingAll(f);
    local l = V.cat and M.lists[V.cat];
    local list = (V.cat or all) and M.rows(V.cat) or {};
    imgui.SetCursorScreenPos({ x + 6 * s, ly + 6 * s });
    if imgui.BeginChild('##ahitems', { w - 12 * s, y + h - ly - 12 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local ry0 = ry;
        local lw = w - 26 * s;
        local msg;
        if all then
            if #list == 0 then msg = 'No matches.'; end
        elseif not V.cat then msg = 'Choose a category.';
        elseif l and l.err and #list == 0 then msg = M.errText(l.err);   -- (rows in: no error over them)
        elseif l and l.pending and #list == 0 then msg = 'Asking...';
        elseif #list == 0 then msg = (l and #(l.items or {}) > 0) and 'No matches.' or 'Nothing here.'; end
        if msg then
            for _, line in ipairs(W.wrap(msg, lw, 14)) do W.text(ldl, lx + 4 * s, ry, line, theme.C.dim, 14); ry = ry + 21 * s; end
        end
        -- only the rows in view
        local top = tonumber(imgui.GetScrollY()) or 0;
        local first = math.max(1, math.floor(top / (ROW * s)));
        local last = math.min(#list, first + math.ceil(h / (ROW * s)) + 2);
        if #list > 0 then ry = ry0 + (first - 1) * ROW * s; end
        for n = first, last do
            local e = list[n];
            imgui.SetCursorScreenPos({ lx, ry });
            local _, _, hover = W.hit('##ahi' .. n, lw, ROW * s);
            rowBack(ldl, lx, ry, lw, ROW * s, V.pick == e.id, hover);
            local any = e.single + e.stack > 0;
            W.text(ldl, lx + 8 * s, ry + 6 * s, M.clip(e.name, lw - (gear and 150 or 100) * s, 14),
                any and (V.pick == e.id and theme.C.title or theme.C.text) or theme.C.dim, 14);
            if gear and e.gear then
                W.textRight(ldl, lx + lw - 128 * s, ry + 7 * s, e.level > 0 and tostring(e.level) or '-', theme.C.dim, 13, 'number');
            end
            W.textRight(ldl, lx + lw - 70 * s, ry + 7 * s, e.single > 0 and tostring(e.single) or '-', e.single > 0 and theme.C.accent or theme.C.dim, 13, 'number');
            if e.stacks then   -- items that don't stack: nothing under Stack
                W.textRight(ldl, lx + lw - 8 * s, ry + 7 * s, e.stack > 0 and tostring(e.stack) or '-', e.stack > 0 and theme.C.accent or theme.C.dim, 13, 'number');
            end
            if hover then items.tip(game.itemRes(e.id)); end
            if imgui.IsItemClicked(0) then
                V.pick, V.pickCat, V.bid[1], V.bidAsk = e.id, e.cat, '', nil;
                V.stack = e.single == 0 and e.stack > 0;
                if viaGame() then M.retry(e.id); end
            end
            ry = ry + ROW * s;
        end
        W.reach(lx, math.max(ry, ry0 + #list * ROW * s));
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
end

local function bidPane(dl, x, y, w, h)
    local s = theme.s;
    local id = V.pick;
    if not id then W.text(dl, x, y + 10 * s, 'Choose an item.', theme.C.dim, 14); return; end
    local size = 44 * s;
    theme.slot(dl, x, y, x + size, y + size, gfx.item(id), false);
    W.text(dl, x + size + 12 * s, y + 2 * s, M.name(id), theme.C.title, 17);
    local row;
    for _, it in ipairs((M.lists[V.pickCat or V.cat] or {}).items or {}) do if it.id == id then row = it; end end
    local st = stackSize(id);
    local stacks = st > 1 and not (row and row.stacks == false);
    local forSale = '';
    if row then
        forSale = stacks and ('For sale: %d single, %d stacks of %d'):format(row.single, row.stack, st)
            or ('For sale: %d'):format(row.single);
    end
    W.text(dl, x + size + 12 * s, y + 24 * s, forSale, theme.C.dim, 13);
    local cy = y + size + 12 * s;
    if stacks then
        imgui.SetCursorScreenPos({ x, cy });
        M.setStack(W.segmented('##ahbuystack', { 'Single', 'Stack of ' .. st }, V.stack and 2 or 1, 220 * s) == 2);
        cy = cy + 34 * s;
    else
        M.setStack(false);
    end
    local footer = (w < 420 * s and 124 or 104) * s;   -- narrow: the note takes two lines
    sales(dl, x, cy, w, y + h - footer - cy, id, V.stack, V.pickCat or V.cat);
    -- bid
    local by = y + h - footer + 12 * s;
    W.label(dl, x, by + 5 * s, 'YOUR BID', 12);
    -- the gil box and the button share what's left when the pane is narrow
    local bidW = math.min(130 * s, w * 0.28);
    local inW = math.max(60 * s, math.min(140 * s, w - 80 * s - bidW - 12 * s));
    imgui.SetCursorScreenPos({ x + 80 * s, by });
    imgui.PushItemWidth(inW);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    local entered = imgui.InputTextWithHint('##ahbid', 'gil', V.bid, 12,
        bit.bor(ImGuiInputTextFlags_CharsDecimal or 0, ImGuiInputTextFlags_EnterReturnsTrue or 0));
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    imgui.SetCursorScreenPos({ x + w - bidW, by - 2 * s });
    local busy = auction.bidBusy();   -- one bid at a time: locked till its answer
    local ask = not busy and M.bidAskNow(id, V.stack, V.bid[1]);
    if ask then   -- asked: Yes sends it, No drops it (Enter never sends)
        local hw = (bidW - 4 * s) / 2;
        if W.button('##ahbidyes', 'Yes', hw, 30 * s) then
            local ok, why = M.confirmBid(id, V.stack, V.bid[1]);
            if not ok and why then auction.say(why, false); end
        end
        imgui.SetCursorScreenPos({ x + w - hw, by - 2 * s });
        if W.button('##ahbidno', 'No', hw, 30 * s) then V.bidAsk = nil; end
    elseif W.button('##ahbidgo', busy and 'Bidding...' or 'Bid', bidW, 30 * s, busy) or (entered and not busy) then
        local ok, why = M.askBid(id, V.stack, V.bid[1]);
        if not ok and why then auction.say(why, false); end
    end
    local held = busy and auction.bidHeld() or 0;   -- the server holds a bid's gil till it decides
    local ny;
    if ask then
        ny = lines(dl, x, by + 36 * s, ('Bid %s gil on %s? You have %s gil.'):format(fmt(ask.price),
            ask.stack and ('a stack of %d'):format(st) or 'one', fmt(game.gil())), theme.C.orange, 12, w);
    else
        ny = lines(dl, x, by + 36 * s, held > 0
            and ('You have %s gil (%s held for the bid).'):format(fmt(game.gil()), fmt(held))
            or ('You have %s gil.'):format(fmt(game.gil())), theme.C.dim, 12, w);
    end
    -- this item's bid results, newest on top (older below, dimmer)
    local ry = ny + 4 * s;
    for k, r in ipairs(auction.bidsFor(id, V.stack, 3)) do
        local c = r.ok and theme.C.dim or theme.C.orange;
        if k > 1 then c = theme.C.dim; end
        ry = lines(dl, x, ry, r.text, c, 13, w);
    end
end

local function browse(dl, x, y, w, h)
    local s = theme.s;
    local cw = 200 * s;
    categories(dl, x, y, cw, h);
    local lx = x + cw + 12 * s;
    local lw = 330 * s;
    itemList(dl, lx, y, lw, h);
    local dx = lx + lw + 14 * s;
    bidPane(dl, dx, y, x + w - dx, h);
end

-- ---------------------------------------------------------------- Sell

local function sell(dl, x, y, w, h)
    local s = theme.s;
    local lw = 330 * s;
    panel(dl, x, y, x + lw, y + h);
    local worn = game.equippedSet();
    local bag = game.bagItems(0);
    imgui.SetCursorScreenPos({ x + 6 * s, y + 6 * s });
    if imgui.BeginChild('##ahbag', { lw - 12 * s, h - 12 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local rw = lw - 26 * s;
        for _, it in ipairs(bag) do
            if not worn[it.bag * 1000 + it.index] and (it.flags or 0) == 0 then
                imgui.SetCursorScreenPos({ lx, ry });
                local _, _, hover = W.hit('##ahb' .. it.index, rw, 36 * s);
                local chosen = V.sell and V.sell.index == it.index;
                rowBack(ldl, lx, ry, rw, 36 * s, chosen, hover);
                theme.slot(ldl, lx + 2 * s, ry + 2 * s, lx + 34 * s, ry + 34 * s, gfx.item(it.id), false);
                W.text(ldl, lx + 42 * s, ry + 9 * s, it.name, chosen and theme.C.title or theme.C.text, 14);
                if it.count > 1 then W.textRight(ldl, lx + rw - 8 * s, ry + 10 * s, 'x' .. it.count, theme.C.dim, 13, 'number'); end
                if hover then items.tip(it.res, { count = it.count }); end
                if imgui.IsItemClicked(0) then
                    V.sell, V.price[1], auction.fee = { id = it.id, index = it.index }, '', nil;
                    V.sellStack, V.listAsk, V.listAfterFee = false, nil, nil;
                end
                ry = ry + 38 * s;
            end
        end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    -- the chosen one
    local dx = x + lw + 14 * s;
    local dw = x + w - dx;
    local it;
    if V.sell then for _, b in ipairs(bag) do if b.index == V.sell.index and b.id == V.sell.id then it = b; end end end
    if not it then
        V.sell = nil;
        for _, line in ipairs(W.wrap('Choose something from your Inventory to put up for auction.', dw, 14)) do
            W.text(dl, dx, y + 10 * s, line, theme.C.dim, 14); y = y + 21 * s;
        end
        news(dl, dx, y + 20 * s);
        return;
    end
    local size = 44 * s;
    theme.slot(dl, dx, y, dx + size, y + size, gfx.item(it.id), false);
    W.text(dl, dx + size + 12 * s, y + 2 * s, it.name, theme.C.title, 17);
    local st = stackSize(it.id);
    local cy = y + size + 12 * s;
    if st > 1 then
        imgui.SetCursorScreenPos({ dx, cy });
        local full = it.count >= st;
        local v = W.segmented('##ahsellstack', { 'Single', 'Stack of ' .. st }, V.sellStack and 2 or 1, 220 * s) == 2;
        if v and not full then v = false; auction.say(('Only a full stack (%d) sells as a stack.'):format(st), false); end
        M.setSellStack(v);
        cy = cy + 34 * s;
    else
        M.setSellStack(false);
    end
    local footer = 120 * s;
    sales(dl, dx, cy, dw, y + h - footer - cy, it.id, V.sellStack);
    local by = y + h - footer + 12 * s;
    W.label(dl, dx, by + 5 * s, 'PRICE', 12);
    imgui.SetCursorScreenPos({ dx + 60 * s, by });
    imgui.PushItemWidth(140 * s);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    local before = V.price[1];
    imgui.InputTextWithHint('##ahprice', 'gil', V.price, 12, ImGuiInputTextFlags_CharsDecimal or 0);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    if V.price[1] ~= before then auction.fee = nil; end
    local f = auction.fee;
    local ready = f and f.fee and f.index == it.index and f.id == it.id and f.stack == V.sellStack and f.price == amount(V.price[1]);
    if ready then
        W.text(dl, dx + 210 * s, by + 4 * s, ('Fee: %s gil'):format(fmt(f.fee)), theme.C.dim, 13);
    end
    -- List: the server wants the fee asked first, so a List before its answer asks it; the answer (for this
    -- item, price and kind) then asks: list it, for that fee? Yes lists.
    local want = V.listAfterFee;
    if want then
        if not f or want.index ~= it.index or want.stack ~= V.sellStack or want.price ~= amount(V.price[1])
                or auction.now() - want.at > 8 then
            V.listAfterFee = nil;   -- refused, changed meanwhile, or no answer
        elseif ready then
            V.listAfterFee = nil;
            V.listAsk = { index = it.index, id = it.id, stack = V.sellStack, price = want.price };
        end
    end
    local ask = M.listAskNow(it);
    imgui.SetCursorScreenPos({ dx + dw - 180 * s, by - 2 * s });
    if ask then   -- asked, with the fee: Yes lists it, No drops it
        if W.button('##ahlistyes', 'Yes', 88 * s, 30 * s) then
            local ok, why = M.confirmList(it);
            if not ok and why then auction.say(why, false); end
        end
        imgui.SetCursorScreenPos({ dx + dw - 88 * s, by - 2 * s });
        if W.button('##ahlistno', 'No', 88 * s, 30 * s) then V.listAsk = nil; end
        W.text(dl, dx, by + 38 * s, ('List %s at %s gil? Fee %s gil.'):format(V.sellStack and ('a stack of %d'):format(st) or 'one',
            fmt(ask.price), fmt(f.fee)), theme.C.orange, 12);
    elseif W.button('##ahlist', V.listAfterFee and 'Listing...' or 'List', 180 * s, 30 * s) and not V.listAfterFee then
        if ready then
            V.listAsk = { index = it.index, id = it.id, stack = V.sellStack, price = f.price };
        else
            local price = amount(V.price[1]);
            local ok, why = auction.askFee(it, price, V.sellStack);
            if ok then
                V.listAfterFee = { index = it.index, stack = V.sellStack, price = price, at = auction.now() };
            else
                auction.say(why, false);
            end
        end
    end
    if not ask then
        W.text(dl, dx, by + 38 * s, ('Sale slots in use: %d / %d'):format(#auction.salesList(), auction.SLOTS), theme.C.dim, 12);
    end
    news(dl, dx, by + 60 * s);
end

-- ---------------------------------------------------------------- Your sales

local function yours(dl, x, y, w, h)
    local s = theme.s;
    local list = auction.salesList();
    local cy = y + 4 * s;
    W.text(dl, x, cy, ('%d of %d sale slots in use.'):format(#list, auction.SLOTS),
        theme.C.dim, 13);
    imgui.SetCursorScreenPos({ x + w - 120 * s, cy - 4 * s });
    if W.button('##ahrefresh', 'Refresh', 120 * s, 28 * s) then
        local ok, why = auction.refresh();
        if not ok then auction.say(why or 'The auction house answers again in a few seconds.', false); end
    end
    cy = cy + 34 * s;
    panel(dl, x, cy, x + w, cy + 7 * 52 * s + 12 * s);
    cy = cy + 6 * s;
    for k = 0, auction.SLOTS - 1 do
        local v = auction.sales[k];
        local ry = cy + k * 52 * s;
        if v then
            theme.slot(dl, x + 10 * s, ry + 4 * s, x + 54 * s, ry + 48 * s, gfx.item(v.id), false);
            W.text(dl, x + 64 * s, ry + 6 * s, M.name(v.id) .. (v.stack and ('  (stack of %d)'):format(stackSize(v.id)) or ''), theme.C.text, 15);
            W.text(dl, x + 64 * s, ry + 27 * s, fmt(v.price) .. ' gil', theme.C.accent, 13, 'number');
            imgui.SetCursorScreenPos({ x + w - 130 * s, ry + 10 * s });
            if W.button('##ahtake' .. k, 'Take back', 120 * s, 30 * s) then auction.take(k); end
        else
            W.text(dl, x + 64 * s, ry + 16 * s, ('Slot %d: empty'):format(k + 1), theme.C.dim, 13);
        end
    end
    news(dl, x, cy + 7 * 52 * s + 16 * s);
end

-- ----------------------------------------------------------------

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    if not auction.here() then require('modules.ui.wm').close('auction'); return; end   -- left the zone
    if not V.asked then V.asked = true; auction.refresh(); end   -- your sales, once per opening
    imgui.SetCursorScreenPos({ win.x, win.y + 2 * s });
    local was = V.tab;
    local giveW = ahgame.browsing() and 130 * s or 0;   -- the live game: its own menu, on a click
    V.tab = W.tabs('##ahtabs', { 'Browse', 'Sell', 'Your sales' }, V.tab, win.w - giveW);
    if giveW > 0 then
        imgui.SetCursorScreenPos({ win.x + win.w - giveW + 10 * s, win.y + 4 * s });
        if W.button('##ahgive', 'Game\'s menu', giveW - 10 * s, 28 * s) then
            ahgame.letGo();
            require('modules.ui.wm').close('auction');
        end
    end
    if V.tab ~= was and V.tab ~= 1 then auction.refresh(); end
    local x, y = win.x, win.y + 42 * s;
    local h = win.y + win.h - y - 4 * s;
    if V.tab == 2 then sell(dl, x, y, win.w, h);
    elseif V.tab == 3 then yours(dl, x, y, win.w, h);
    else browse(dl, x, y, win.w, h); end
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

M.def = { id = 'auction', title = 'Auction House', w = 1120, h = 660, x = 0.20, y = 0.12, minW = 860, minH = 480, draw = draw,
    -- (your sales asked once per opening: reset as it opens; the close button is clicked before the body draws)
    onOpen = function () V.asked = false; end,
    onClose = function () ahsearch.clear(); pcall(ahgame.close); end,
    canOpen = function ()   -- only in a zone with an auction house (every server); items unreadable: the game's menu
        local here, why = auction.here();
        if not here then return false, why; end
        if not auction.itemsReadable() then
            local ok = ahgame.openGame();
            return false, (not ok) and auction.NO_ITEMS or nil;
        end
        return true;
    end,
    visible = function () return auction.available(); end };   -- (a client XIHQ can't read: the game's own menu)

---A menu entry for it: whether it is greyed, and why (its tooltip).
function M.off()
    local ok, why = auction.here();
    if not ok then return true, why; end
    if not auction.itemsReadable() then return false, auction.GAME_TIP; end   -- the game's own menu (ahgame.openGame)
    if not auction.available() then return true, nil; end
    return false, nil;
end

return M;
