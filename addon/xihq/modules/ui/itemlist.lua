--[[
* XIHQ - the bag windows' list view: one row an item (its icon, name, level, jobs, Rare / Ex, how many), the
* columns' headers sorting it, beside the grid. Which one a window shows: the setting bag_view ('grid' or
* 'list', HUD & Windows) for all, and a window's own button in its title bar for that window (bag_views).
* Rows act as the grid's slots: the caller handles hover, drag, right-click and double-click (and the pad's).
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');

local M = {};

M.SETTING = 'bag_view';   -- 'grid' or 'list': every bag window's
M.PER = 'bag_views';      -- { [window id] = 'grid' | 'list' }: a window's own, from its title bar
M.ROW = 32;               -- a row's height (at 100%)
M.HEAD = 24;              -- the headers' height
M.RARE, M.EX = 0x8000, 0x4000;

-- ---------------------------------------------------------------- which view

---'grid' or 'list' for a window: its own if it has one, else the setting.
function M.mode(S, id)
    if not S then return 'grid'; end
    local per = rawget(S, M.PER);
    local v = type(per) == 'table' and rawget(per, id) or nil;
    if v == 'grid' or v == 'list' then return v; end
    return rawget(S, M.SETTING) == 'list' and 'list' or 'grid';
end

---A window's own view (its title bar button).
function M.set(S, id, mode, saved)
    if not S then return; end
    local per = rawget(S, M.PER);
    if type(per) ~= 'table' then per = {}; S[M.PER] = per; end
    per[id] = mode;
    if saved then saved(); end
end

---Every window back to the setting (it was just changed).
function M.clearOwn(S)
    if S then S[M.PER] = {}; end
end

---A window def's titleButtons: one button, grid or list, flipping this window's view.
function M.titleButton(id, getS, getSaved)
    return function (cx, y, s)
        local S = getS();
        local mode = M.mode(S, id);
        local b = 22 * s;
        local x = cx - b;
        imgui.SetCursorScreenPos({ x, y });
        local _, _, hover = W.hit('##view' .. id, b, b);
        local dl = imgui.GetWindowDrawList();
        if hover then dl:AddRectFilled({ x, y }, { x + b, y + b }, theme.u32({ 1, 1, 1 }, 0.10), 4 * s); end
        local c = theme.u32(hover and theme.C.title or theme.C.text, hover and 1 or 0.8);
        local p = 5 * s;
        if mode == 'grid' then   -- shows what a click gives: lines (list)
            for k = 0, 2 do
                local ly = y + p + 1 * s + k * 5 * s;
                dl:AddRectFilled({ x + p, ly }, { x + p + 2 * s, ly + 2 * s }, c);
                dl:AddRectFilled({ x + p + 4 * s, ly }, { x + b - p, ly + 2 * s }, c);
            end
        else                     -- squares (grid)
            local q = (b - 2 * p - 2 * s) / 2;
            for r = 0, 1 do
                for k = 0, 1 do
                    local qx, qy = x + p + k * (q + 2 * s), y + p + r * (q + 2 * s);
                    dl:AddRectFilled({ qx, qy }, { qx + q, qy + q }, c, 1 * s);
                end
            end
        end
        if hover then W.tip({ { mode == 'grid' and 'List view' or 'Grid view', theme.C.title, 13 } }); end
        if imgui.IsItemClicked(0) then M.set(S, id, mode == 'grid' and 'list' or 'grid', getSaved()); end
    end
end

---The footer's Grid / List pill at x, y (a button the pad's hand reaches too): flips this window's view.
---Returns its width.
function M.footerButton(dl, id, x, y, S, saved)
    local s = theme.s;
    local mode = M.mode(S, id);
    local label = mode == 'grid' and 'List' or 'Grid';
    local w, h = W.measure(label, 13) + 30 * s, 22 * s;
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover, down = W.hit('##viewf' .. id, w, h);
    theme.pill(dl, x, y, x + w, y + h, down and 'down' or (hover and 'hover' or nil));
    local lw, lh = W.measure(label, 13);
    W.text(dl, x + (w - lw) / 2, y + (h - lh) / 2, label, hover and theme.C.title or theme.C.text, 13);
    if hover then W.tip({ { mode == 'grid' and 'List view' or 'Grid view', theme.C.title, 13 } }); end
    if imgui.IsItemClicked(0) then M.set(S, id, mode == 'grid' and 'list' or 'grid', saved); end
    return w;
end

-- ---------------------------------------------------------------- the columns

local function fit(text, size, w)
    if w <= 0 then return ''; end
    if W.measure(text, size) <= w then return text; end
    local n = #text;
    while n > 1 and W.measure(text:sub(1, n) .. '...', size) > w do n = n - 1; end
    return text:sub(1, n) .. '...';
end

---The columns for a width: { { key, label, x, w, sort = order key } }, x from the row's left. Narrow lists
---leave out Jobs, then Type, then Rare / Ex.
function M.columns(w)
    local s = theme.s;
    local cols = {};
    local right = w - 8 * s;
    local function add(key, label, cw, sort)
        right = right - cw;
        table.insert(cols, 1, { key = key, label = label, x = right, w = cw, sort = sort });
        right = right - 8 * s;
    end
    add('qty', 'QTY', 54 * s, 'count');
    if w >= 340 * s then add('tags', '', 46 * s); end
    if w >= 560 * s then add('jobs', 'JOBS', math.min(160 * s, w * 0.24)); end
    add('lv', 'LV', 44 * s, 'level');
    if w >= 430 * s then add('type', 'TYPE', 100 * s, 'type'); end
    table.insert(cols, 1, { key = 'name', label = 'ITEM', x = 40 * s, w = right - 40 * s, sort = 'name' });
    return cols;
end

---The headers at x, y across w, as the Auction House's (widgets' sortHeaders): a sortable one clicked calls
---pick(order key) (again: turned round), an arrow by the one in use. Returns the y under them.
function M.header(dl, x, y, w, order, desc, pick)
    local s = theme.s;
    local h = M.HEAD * s;
    local cols = {};
    for _, c in ipairs(M.columns(w)) do
        if c.label ~= '' then
            local right = c.key ~= 'name' and c.key ~= 'type' and c.key ~= 'jobs';
            local x0 = c.key == 'name' and x + c.x - 6 * s or x + c.x;
            cols[#cols + 1] = { key = c.sort or c.key, id = 'lh' .. c.key, label = c.label, x0 = x0,
                x1 = x + c.x + c.w + (right and 8 * s or 0), right = right, sort = c.sort ~= nil };
        end
    end
    W.sortHeaders(dl, y + 5 * s, cols, order, require('modules.ui.itemsort').down(order, desc), pick);
    theme.rule(dl, x, x + w, y + h - 1 * s);
    return y + h;
end

---What a column shows for an item: text and colour.
function M.cell(key, it)
    local r = it.res or {};
    local gear = (tonumber(r.Slots) or 0) ~= 0;
    if key == 'type' then
        local ok, kind = pcall(function () return require('modules.ui.windows.itemtip').category(it.res); end);
        return ok and kind or '', theme.C.dim;
    elseif key == 'lv' then
        if not gear then return ''; end
        local il = tonumber(r.ItemLevel) or 0;
        if il > 0 then return 'i' .. il, theme.C.gold; end
        local lv = tonumber(r.Level) or 0;
        return lv > 0 and tostring(lv) or '', theme.C.text;
    elseif key == 'jobs' then
        if not gear then return ''; end
        local ok, jobs = pcall(function () return require('modules.ui.windows.itemtip').jobList(r.Jobs); end);
        return ok and jobs or '', theme.C.dim;
    elseif key == 'tags' then
        local f = tonumber(r.Flags) or 0;
        local t = {};
        if bit.band(f, M.RARE) ~= 0 then t[#t + 1] = 'Rare'; end
        if bit.band(f, M.EX) ~= 0 then t[#t + 1] = 'Ex'; end
        return table.concat(t, ' '), theme.C.orange;
    elseif key == 'qty' then
        local max = tonumber(r.StackSize) or 1;
        if max > 1 then return ('%d/%d'):format(it.count or 1, max), theme.C.text; end
        if (it.count or 1) > 1 then return tostring(it.count), theme.C.text; end   -- a stack the item data says can't be
        return '', theme.C.text;
    end
    return it.name or '', theme.C.text;
end

-- ---------------------------------------------------------------- rows

---One item's row at the cursor, w across: as W.slot returns (hover, click, right-click, double-click or the
---pad's Y, its box). opts: { worn = true, dim = true, selected = true, odd = true }.
function M.row(id, w, it, opts)
    opts = opts or {};
    local s = theme.s;
    local h = M.ROW * s;
    local x, y, hover = W.hit(id, w, h);
    local dl = imgui.GetWindowDrawList();
    if opts.odd then dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32({ 1, 1, 1 }, 0.025)); end
    if hover or opts.selected then theme.listRow(dl, x, y, x + w, y + h, opts.selected); end
    local isz = h - 6 * s;
    theme.slot(dl, x + 4 * s, y + 3 * s, x + 4 * s + isz, y + 3 * s + isz, gfx.item(it.id), false);
    if opts.worn then W.equippedMark(dl, x + 4 * s, y + 3 * s); end
    for _, c in ipairs(M.columns(w)) do
        local text, col = M.cell(c.key, it);
        if text ~= '' then
            text = fit(text, 14, c.w);
            local tw, th = W.measure(text, 14);
            local left = c.key == 'name' or c.key == 'type' or c.key == 'jobs';
            local tx = left and x + c.x or x + c.x + c.w - tw;
            if opts.dim then col = theme.C.dim; end
            W.text(dl, tx, y + (h - th) / 2, text, (c.key == 'name' and hover) and theme.C.title or col, 14);
        end
    end
    if opts.dim then dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32({ 0, 0, 0 }, 0.35)); end
    imgui.SetCursorScreenPos({ x, y });   -- the row's button stays the last item for the caller
    return hover, imgui.IsItemClicked(0), imgui.IsItemClicked(1), (hover and imgui.IsMouseDoubleClicked(0)) or W.padClicked(2),
        { x, y, x + w, y + h };
end

---Rows for every item at the cursor, w across, only those in sight drawn: each(it, hover, click, rclick, dbl, box)
---right after its row (its button the last item). idOf(it): the row's id.
function M.rows(list, w, idOf, optsOf, each)
    local s = theme.s;
    local h = M.ROW * s;
    local x0, y0 = imgui.GetCursorScreenPos();
    if type(x0) == 'table' then x0, y0 = x0.x or x0[1], x0.y or x0[2]; end
    for i, it in ipairs(list) do
        local ry = y0 + (i - 1) * h;
        imgui.SetCursorScreenPos({ x0, ry });
        imgui.Dummy({ w, h });
        if W.shown() then
            imgui.SetCursorScreenPos({ x0, ry });
            local o = optsOf and optsOf(it) or {};
            o.odd = i % 2 == 0;
            local hover, click, rclick, dbl, box = M.row(idOf(it), w, it, o);
            each(it, hover, click, rclick, dbl, box);
        end
    end
    imgui.SetCursorScreenPos({ x0, y0 + #list * h });
    imgui.Dummy({ 1, 1 });
end

return M;
