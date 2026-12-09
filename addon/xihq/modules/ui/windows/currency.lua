--[[
* XIHQ - Currency, in FFXIV's manner: categories down the left, each currency with its amount on the right.
*
* The amounts are the server's (modules/ui/currency.lua asks for them when the window opens, and on Refresh).
* Until the first answer comes the window says so; afterwards the last answer shows at once.
--]]

local imgui    = require('imgui');
local theme    = require('modules.ui.theme');
local W        = require('modules.ui.widgets');
local currency = require('modules.ui.currency');

local M = {};

local V = { group = 1, empty = false, search = { '' }, lastDraw = -100 };
M.V = V;

local ROW = 28;

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

---1234567 -> "1,234,567".
function M.fmt(v)
    if v == nil then return '-'; end
    local neg = v < 0;
    local t = tostring(math.abs(v)):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '');
    return (neg and '-' or '') .. t;
end

local function ago(t)
    if not t then return nil; end
    local d = os.time() - t;
    if d < 60 then return 'just now'; end
    if d < 3600 then return ('%d min ago'):format(math.floor(d / 60)); end
    if d < 86400 then return ('%d h ago'):format(math.floor(d / 3600)); end
    return ('%d days ago'):format(math.floor(d / 86400));
end

-- The rows a group shows now (search and "show empty" applied). Searching looks in every group.
local function rows(groups)
    local q = (V.search[1] or ''):lower();
    local out = {};
    local from = q ~= '' and groups or { groups[V.group] };
    for _, g in ipairs(from) do
        for _, it in ipairs(g.list) do
            local keep = (q == '' or it.name:lower():find(q, 1, true)) and (V.empty or q ~= '' or (it.value or 0) ~= 0);
            if keep then out[#out + 1] = it; end
        end
    end
    return out;
end
M.rows = rows;

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    -- opened (or not drawn for a while): ask the server again
    if os.clock() - V.lastDraw > 1 then currency.ask(); end
    V.lastDraw = os.clock();

    local groups = currency.groups();
    local known = currency.when(0x113) ~= nil or currency.when(0x118) ~= nil;
    local x, y = win.x, win.y + 6 * s;
    local footer = 30 * s;
    local h = win.y + win.h - footer - y;

    -- the categories
    local lw = 220 * s;
    imgui.SetCursorScreenPos({ x, y });
    imgui.PushItemWidth(lw);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.InputTextWithHint('##cursearch', 'Search currencies', V.search, 48);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    local cy = W.headingAt(dl, x, y + 36 * s, lw, 'Categories', 'diamond');
    local searching = (V.search[1] or '') ~= '';
    for n, g in ipairs(groups) do
        local held = 0;
        for _, it in ipairs(g.list) do if (it.value or 0) ~= 0 then held = held + 1; end end
        imgui.SetCursorScreenPos({ x, cy });
        local _, _, hover = W.hit('##curg' .. n, lw, ROW * s);
        local chosen = V.group == n and not searching;
        if chosen then
            if not theme.piece(dl, theme.P.rowSelect, x, cy, x + lw, cy + ROW * s) then
                dl:AddRectFilled({ x, cy }, { x + lw, cy + ROW * s }, theme.u32(theme.C.select), 4 * s);
            end
        elseif hover then
            if not theme.piece(dl, theme.P.rowHover, x, cy, x + lw, cy + ROW * s) then
                dl:AddRectFilled({ x, cy }, { x + lw, cy + ROW * s }, theme.u32(theme.C.hover), 4 * s);
            end
        end
        W.text(dl, x + 10 * s, cy + 5 * s, g.name, chosen and theme.C.title or theme.C.text, 14);
        if known and held > 0 then W.textRight(dl, x + lw - 8 * s, cy + 6 * s, tostring(held), theme.C.dim, 12, 'number'); end
        if imgui.IsItemClicked(0) then V.group = n; V.search[1] = ''; end
        cy = cy + ROW * s;
    end
    imgui.SetCursorScreenPos({ x, cy + 10 * s });
    V.empty = W.toggle('##curempty', 'Show empty', V.empty);

    -- the list
    local px = x + lw + 16 * s;
    local pw = x + win.w - px;
    panel(dl, px, y, px + pw, y + h);
    local list = rows(groups);
    imgui.SetCursorScreenPos({ px + 8 * s, y + 8 * s });
    if imgui.BeginChild('##curlist', { pw - 16 * s, h - 16 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ly = imgui.GetCursorScreenPos();
        local lww = pw - 28 * s;
        local ry = W.headingAt(ldl, lx, ly, lww, searching and 'Search' or groups[V.group].name, 'star');
        if not known then
            for _, line in ipairs(W.wrap('Asking the server... If nothing comes, press Refresh.', lww - 12 * s, 14)) do
                W.text(ldl, lx + 6 * s, ry, line, theme.C.dim, 14);
                ry = ry + 21 * s;
            end
        elseif #list == 0 then
            W.text(ldl, lx + 6 * s, ry, searching and 'Nothing matches.' or 'None of these yet.', theme.C.dim, 14);
            ry = ry + 24 * s;
        end
        if known then
            for n, it in ipairs(list) do
                if n % 2 == 0 then
                    ldl:AddRectFilled({ lx, ry }, { lx + lww, ry + ROW * s }, theme.u32({ 1, 1, 1 }, 0.03), 3 * s);
                end
                local zero = (it.value or 0) == 0;
                W.text(ldl, lx + 10 * s, ry + 5 * s, it.name, zero and theme.C.dim or theme.C.text, 14);
                W.textRight(ldl, lx + lww - 10 * s, ry + 5 * s, M.fmt(it.value), zero and theme.C.dim or theme.C.accent, 15, 'number');
                ry = ry + ROW * s;
            end
        end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();

    -- footer: when the amounts came, and Refresh
    local fy = win.y + win.h - footer + 6 * s;
    theme.rule(dl, x, x + win.w, fy - 4 * s);
    local when = ago(currency.when(0x113));
    W.text(dl, x, fy + 2 * s, when and ('From the server ' .. when) or 'Not received yet', theme.C.dim, 13);
    local bw = 96 * s;
    imgui.SetCursorScreenPos({ x + win.w - bw, fy - 2 * s });
    if W.button('##curref', 'Refresh', bw, 24 * s) then currency.lastAsk = -100; currency.ask(); end
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

M.def = { id = 'currency', title = 'Currency', w = 720, h = 560, x = 0.30, y = 0.16, draw = draw };

return M;
