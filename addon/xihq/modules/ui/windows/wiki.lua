--[[
* XIHQ - the Wiki window (/wiki): a search box, and the page lib/wiki fetched, as text: headings, paragraphs,
* lists and table rows. The wiki's own links open here; Open in browser opens the same page in the system's.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local wiki  = require('lib.wiki');

local M = {};
local V = { query = { '' }, layout = nil, shown = nil };
M.V = V;

local LINK = { 0.55, 0.78, 1.0, 1 };

local function mouse()
    local mx, my = imgui.GetMousePos();
    if type(mx) == 'table' then mx, my = mx.x or mx[1], mx.y or mx[2]; end
    return tonumber(mx) or -1, tonumber(my) or -1;
end

-- ---------------------------------------------------------------- layout (kept until the page or width changes)

---Lays words out in lines. pieces: { text, col, link, size, face } words (a space after each unless glue).
local function flow(lines, pieces, x0, width, lineH)
    local s = theme.s;
    local line = { pieces = {}, h = lineH };
    local x = x0;
    for _, p in ipairs(pieces) do
        local w = W.measure(p.text, p.size, p.face);
        local sp = W.measure(' ', p.size, p.face);
        if x > x0 and x + w > x0 + width then
            lines[#lines + 1] = line;
            line, x = { pieces = {}, h = lineH }, x0;
        end
        line.pieces[#line.pieces + 1] = { x = x, w = w, text = p.text, col = p.col, link = p.link, size = p.size, face = p.face };
        x = x + w + (p.glue and 0 or sp);
        if x > x0 + width + 40 * s and #line.pieces == 1 then   -- one word wider than the page: on a line of its own
            lines[#lines + 1] = line;
            line, x = { pieces = {}, h = lineH }, x0;
        end
    end
    if #line.pieces > 0 then lines[#lines + 1] = line; end
end

---Spans as words: { text, col, link, size, face }.
local function words(spans, col, size, face, out)
    out = out or {};
    for _, sp in ipairs(spans) do
        local c = sp.link and LINK or col;
        local text = sp.text;
        local first = true;
        for lead, word in text:gmatch('(%s*)(%S+)') do
            -- a word glued to the previous span (no space between): "Bastok's", "(Club)"
            if first and lead == '' and #out > 0 and not (out[#out].endSpace) then out[#out].glue = true; end
            out[#out + 1] = { text = word, col = c, link = sp.link, size = size, face = face };
            first = false;
        end
        if #out > 0 then out[#out].endSpace = text:match('%s$') ~= nil; end
    end
    return out;
end

local function layout(blocks, width)
    local s = theme.s;
    local lines = {};
    local function gapLine(h) lines[#lines + 1] = { pieces = {}, h = h }; end
    for _, b in ipairs(blocks) do
        if b.kind == 'h' then
            local size = (b.level or 3) <= 2 and 18 or 16;
            gapLine(10 * s);
            flow(lines, words(b.spans, theme.C.title, size, 'title'), 0, width, (size + 8) * s);
            gapLine(2 * s);
        elseif b.kind == 'li' then
            local indent = 16 * s * math.min(b.depth or 1, 4);
            local ps = words(b.spans, theme.C.text, 14);
            table.insert(ps, 1, { text = '·', col = theme.C.dim, size = 14 });
            flow(lines, ps, indent, width - indent, 20 * s);
        elseif b.kind == 'row' then
            local ps = {};
            local two = #b.cells == 2;
            for n, c in ipairs(b.cells) do
                if n > 1 then ps[#ps + 1] = { text = two and '' or '|', col = theme.C.dim, size = 14 }; end
                local col = (c.th or (two and n == 1)) and theme.C.title or theme.C.text;
                words(c.spans, col, 14, nil, ps);
            end
            -- the empty separator of a two-cell row is only a wider gap
            for _, p in ipairs(ps) do if p.text == '' then p.text = ' '; end end
            flow(lines, ps, 0, width, 20 * s);
            gapLine(3 * s);
        else
            flow(lines, words(b.spans, theme.C.text, 14, b.bold and 'title' or nil), 0, width, 20 * s);
            gapLine(6 * s);
        end
    end
    local y = 0;
    for _, l in ipairs(lines) do l.y = y; y = y + l.h; end
    return lines, y;
end

-- ---------------------------------------------------------------- the window

local function bar(dl, x, y, w)
    local s = theme.s;
    local site = wiki.site();
    imgui.SetCursorScreenPos({ x, y });
    if W.button('##wkback', '<', 34 * s, 30 * s, #wiki.history == 0) then wiki.back(); end
    local bw = 110 * s;
    local fw = w - 34 * s - 8 * s - (bw + 8 * s) * 2;
    imgui.SetCursorScreenPos({ x + 42 * s, y + 2 * s });
    imgui.PushItemWidth(fw);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    local entered = imgui.InputTextWithHint('##wkq', 'Search ' .. site.name, V.query, 128, ImGuiInputTextFlags_EnterReturnsTrue or 0);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    imgui.SetCursorScreenPos({ x + 42 * s + fw + 8 * s, y });
    local q = tostring(V.query[1] or ''):gsub('^%s+', ''):gsub('%s+$', '');
    if (W.button('##wkgo', 'Search', bw, 30 * s, q == '') or entered) and q ~= '' then wiki.search(q, true); end
    imgui.SetCursorScreenPos({ x + w - bw, y });
    if W.button('##wkweb', 'Open in browser', bw, 30 * s) then wiki.toBrowser(wiki.currentUrl()); end
    return y + 40 * s;
end

local function body(x, y, w, h)
    local s = theme.s;
    local v = wiki.view;
    imgui.SetCursorScreenPos({ x, y });
    if not imgui.BeginChild('##wkbody', { w, h }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground) then
        imgui.EndChild();
        return;
    end
    local dl = imgui.GetWindowDrawList();
    local lx, ly = imgui.GetCursorScreenPos();
    local cw = w - 22 * s;
    if v ~= V.shown then V.shown, V.layout = v, nil; imgui.SetScrollY(0); end
    local mx, my = mouse();
    local hovered = imgui.IsWindowHovered();
    local bottom = ly;
    if not v then
        W.text(dl, lx, ly, 'Type something to look up, or /wiki <words>.', theme.C.dim, 14);
        bottom = ly + 24 * s;
    elseif v.kind == 'loading' then
        W.text(dl, lx, ly, 'Loading...', theme.C.dim, 14);
        bottom = ly + 24 * s;
    elseif v.kind == 'error' then
        for _, l in ipairs(W.wrap(v.text or 'Something went wrong.', cw, 14)) do
            W.text(dl, lx, bottom, l, theme.C.bad, 14);
            bottom = bottom + 20 * s;
        end
    elseif v.kind == 'none' then
        W.text(dl, lx, ly, ('Nothing found for "%s".'):format(v.terms or ''), theme.C.dim, 14);
        bottom = ly + 24 * s;
    elseif v.kind == 'results' then
        bottom = W.headingAt(dl, lx, ly, cw, ('Results for "%s"'):format(v.terms or ''), 'diamond');
        for n, t in ipairs(v.titles) do
            imgui.SetCursorScreenPos({ lx, bottom });
            local _, _, hover = W.hit('##wkr' .. n, cw, 26 * s);
            if hover then dl:AddRectFilled({ lx, bottom }, { lx + cw, bottom + 26 * s }, theme.u32(theme.C.hover), 4 * s); end
            W.text(dl, lx + 8 * s, bottom + 4 * s, t, LINK, 14);
            if imgui.IsItemClicked(0) then wiki.open(t, v.site); end
            bottom = bottom + 26 * s;
        end
    elseif v.kind == 'page' then
        bottom = W.headingAt(dl, lx, ly, cw, v.title or '', 'diamond');
        if v.note then
            W.text(dl, lx, bottom, v.note, theme.C.dim, 13);
            bottom = bottom + 22 * s;
        end
        local top = bottom;
        if not V.layout or math.abs(V.layout.width - cw) > 1 then
            local lines, total = layout(v.blocks, cw);
            V.layout = { width = cw, lines = lines, total = total };
        end
        -- only the lines in view are drawn
        local _, wy = imgui.GetWindowPos();
        if type(wy) ~= 'number' then local p = imgui.GetWindowPos(); wy = p.y or p[2]; end
        local viewTop, viewBot = (tonumber(wy) or ly) - 40 * s, (tonumber(wy) or ly) + h + 40 * s;
        for _, l in ipairs(V.layout.lines) do
            local ry = top + l.y;
            if ry + l.h >= viewTop and ry <= viewBot then
                for _, p in ipairs(l.pieces) do
                    local px = lx + p.x;
                    local over = p.link and hovered and mx >= px and mx <= px + p.w and my >= ry and my < ry + l.h;
                    W.text(dl, px, ry + 2 * s, p.text, over and theme.C.title or p.col, p.size, p.face);
                    if over then
                        dl:AddLine({ px, ry + l.h - 2 * s }, { px + p.w, ry + l.h - 2 * s }, theme.u32(LINK), 1);
                        if imgui.IsMouseClicked(0) then wiki.open(p.link, v.site); end
                    end
                end
            end
        end
        bottom = top + V.layout.total;
    end
    W.reach(lx, bottom + 8 * s);
    imgui.Dummy({ 1, 1 });
    imgui.EndChild();
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y = win.x, win.y + 6 * s;
    local by = bar(dl, x, y, win.w);
    local h = win.y + win.h - by - 4 * s;
    dl:AddRectFilled({ x, by }, { x + win.w, by + h }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    body(x + 10 * s, by + 8 * s, win.w - 20 * s, h - 16 * s);
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

M.def = { id = 'wiki', title = 'Wiki', w = 700, h = 760, x = 0.30, y = 0.10, minW = 460, minH = 300, draw = draw,
    titleText = function () return ((wiki.view and wiki.view.site) or wiki.site()).name; end };

---Opens the window (registered the first time).
function M.show()
    local wm = require('modules.ui.wm');
    if not wm.defs[M.def.id] then wm.register(M.def); end
    wm.open(M.def.id);
end

return M;
