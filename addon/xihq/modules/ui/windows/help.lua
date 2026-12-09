--[[
* XIHQ - the Help Guide (System menu > Help Guide, /xihq guide): the player docs in a window. The pages down
* the left, or what a search found; the page on the right, its links followed in the window (or, outside
* the guide, in the browser). Back goes to where you were.
*
* A page is laid out once for its width (modules/ui/helpdoc parses it) and only what is in sight is drawn:
* one window's draw list holds at most 65,536 vertices (widgets.lua, W.shown).
*
* Pictures (modules/ui/helppics) are fetched as they come into view, a box with their caption meanwhile; one
* that can't be had stays a link. A click on one shows it larger, over the screen.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local doc   = require('modules.ui.helpdoc');
local pics  = require('modules.ui.helppics');

local M = {};

local V = { page = nil, search = { '' }, back = {}, scroll = 0, scrollTo = nil, target = nil, lay = nil, zoom = nil };
M.V = V;

local SIDE_W = 240;   -- the pages column (1080p px)
M.PIC_MAX_H = 560;    -- a picture's height on the page at most (1080p px)
local ROW = 26;
local LINK = { 0.56, 0.78, 1.00, 1 };
local CODE = { 0.98, 0.80, 0.56, 1 };
local CODE_BG = { 0, 0, 0, 0.35 };

-- ---------------------------------------------------------------- the browser

local ffi = require('ffi');
pcall(ffi.cdef, [[
    void* ShellExecuteA(void* hwnd, const char* op, const char* file, const char* params, const char* dir, int show);
]]);

---Opens a web address in the browser (under Wine, ShellExecute hands it to winebrowser: the system's own).
M.openUrl = function (url)
    if not tostring(url):match('^https?://') then return false; end
    local okL, shell = pcall(ffi.load, 'shell32');
    if not okL then return false; end
    local ok, r = pcall(shell.ShellExecuteA, nil, 'open', url, nil, nil, 1);   -- 1: SW_SHOWNORMAL
    return ok and (tonumber(ffi.cast('intptr_t', r)) or 0) > 32;
end

-- ---------------------------------------------------------------- navigation

---Opens a page (at an anchor, or a block), keeping where you were for Back.
function M.go(file, anchor, block)
    if V.page and (V.page ~= file or anchor or block) then
        V.back[#V.back + 1] = { page = V.page, scroll = V.scroll };
        if #V.back > 50 then table.remove(V.back, 1); end
    end
    V.page, V.target = file, { anchor = anchor, block = block };
    if not anchor and not block then V.scrollTo = 0; end
end

function M.goBack()
    local b = table.remove(V.back);
    if b then V.page, V.target, V.scrollTo = b.page, nil, b.scroll; end
end

---A link clicked on a page.
function M.follow(href)
    local r = doc.resolve(href, V.page);
    if r.url then return M.openUrl(r.url); end
    M.go(r.page, r.anchor);
    return true;
end

-- ---------------------------------------------------------------- layout

-- Spans flowed into lines: text ops at x0.., y.. within width. Returns the y under them.
local function flow(ops, spans, x0, width, y, size, col, bold)
    local s = theme.s;
    local lh = (size + 7) * s;
    local x, any = x0, false;
    local last = nil;
    local function newLine()
        y, x, last = y + lh, x0, nil;
    end
    for _, sp in ipairs(spans) do
        local b = bold or sp.b;
        local c = sp.href and LINK or (sp.code and CODE) or (sp.b and theme.C.title) or (sp.i and theme.C.gold) or col;
        for piece in tostring(sp[1]):gmatch('%s*%S+%s*') do
            local pw = W.measure(piece, size, b);
            if x > x0 and x + W.measure((piece:gsub('%s+$', '')), size, b) > x0 + width then
                if last then last.text = last.text:gsub('%s+$', ''); last.w = W.measure(last.text, size, last.bold); end
                newLine();
                piece = piece:gsub('^%s+', '');
                pw = W.measure(piece, size, b);
            end
            if last and last.col == c and last.href == sp.href and last.code == sp.code and last.bold == b then
                last.text = last.text .. piece;
                last.w = last.w + pw;
            else
                last = { t = 'text', x = x, y = y, w = pw, h = lh, text = piece, col = c, size = size, bold = b,
                         href = sp.href, code = sp.code };
                ops[#ops + 1] = last;
            end
            x, any = x + pw, true;
        end
    end
    return any and (y + lh) or y;
end

local function spansWidth(spans, size, bold)
    local w = 0;
    for _, sp in ipairs(spans) do w = w + W.measure(sp[1], size, bold or sp.b); end
    return w;
end

local HEAD = { { size = 22, top = 4, col = 'title' }, { size = 18, top = 16, col = 'head', rule = true },
               { size = 16, top = 12, col = 'gold' }, { size = 15, top = 10, col = 'gold' } };

---A page laid out for a width: { ops, h, blockY }.
function M.layout(page, width)
    local s = theme.s;
    local ops, blockY = {}, {};
    local y = 0;
    local prevList = false;
    for n, b in ipairs(page.blocks) do
        if prevList and b.kind ~= 'li' then y = y + 6 * s; end
        prevList = b.kind == 'li';
        blockY[n] = y;
        if b.kind == 'h' then
            local h = HEAD[math.min(b.level, 4)];
            if n > 1 then y = y + h.top * s; end
            blockY[n] = y;
            y = flow(ops, b.spans, 0, width, y, h.size, theme.C[h.col], true);
            if h.rule then
                ops[#ops + 1] = { t = 'rule', x = 0, y = y + 1 * s, w = width, h = 2 * s };
                y = y + 6 * s;
            else
                y = y + 4 * s;
            end
        elseif b.kind == 'img' and pics.get(b.src) and pics.get(b.src).st ~= 'failed' then
            local e = pics.get(b.src);
            local iw, ih = width, width * 9 / 16;   -- a screenshot's shape until the picture's own is known
            if e.w and e.h and e.w > 0 then ih = width * e.h / e.w; end
            local maxH = M.PIC_MAX_H * s;
            if ih > maxH then iw, ih = iw * maxH / ih, maxH; end
            ops[#ops + 1] = { t = 'img', x = math.floor((width - iw) / 2), y = y, w = iw, h = ih, url = b.src, alt = b.alt };
            y = y + ih + 6 * s;
        elseif b.kind == 'p' or b.kind == 'img' then
            y = flow(ops, b.spans, 0, width, y, 14, b.dim and theme.C.dim or theme.C.text) + 8 * s;
        elseif b.kind == 'li' then
            local ind = (b.depth * 20 + 20) * s;
            if b.num then
                ops[#ops + 1] = { t = 'text', x = ind - 20 * s, y = y, w = 18 * s, h = 21 * s, text = b.num .. '.',
                                  col = theme.C.gold, size = 14 };
            else
                ops[#ops + 1] = { t = 'dot', x = ind - 11 * s, y = y + 10 * s, w = 4 * s, h = 4 * s, filled = b.depth == 0 };
            end
            y = flow(ops, b.spans, ind, width - ind, y, 14, theme.C.text) + 3 * s;
        elseif b.kind == 'code' then
            local ind = (b.depth or 0) * 20 * s;
            local box = { t = 'box', x = ind, y = y, w = width - ind, h = 0, col = CODE_BG };
            ops[#ops + 1] = box;
            local cy = y + 6 * s;
            for _, l in ipairs(b.lines) do
                for _, part in ipairs(W.wrap(l, width - ind - 20 * s, 13)) do
                    ops[#ops + 1] = { t = 'text', x = ind + 10 * s, y = cy, w = W.measure(part, 13), h = 19 * s,
                                      text = part, col = CODE, size = 13 };
                    cy = cy + 19 * s;
                end
            end
            box.h = cy + 6 * s - y;
            y = cy + 14 * s;
        elseif b.kind == 'table' then
            local cols = #b.head;
            for _, r in ipairs(b.rows) do cols = math.max(cols, #r); end
            local pad = 8 * s;
            local nat, minw = {}, {};
            for c = 1, cols do
                local w = spansWidth(b.head[c] or {}, 14, true);
                for _, r in ipairs(b.rows) do w = math.max(w, spansWidth(r[c] or {}, 14)); end
                nat[c] = w + 2 * pad + 2 * s;
                minw[c] = math.min(nat[c], 110 * s);
            end
            local sumN, sumM = 0, 0;
            for c = 1, cols do sumN, sumM = sumN + nat[c], sumM + minw[c]; end
            local cw = {};
            for c = 1, cols do
                if sumN <= width then cw[c] = nat[c];
                elseif sumM < width and sumN > sumM then
                    cw[c] = minw[c] + (width - sumM) * (nat[c] - minw[c]) / (sumN - sumM);
                else cw[c] = width * nat[c] / sumN; end
            end
            if sumN < width then cw[cols] = cw[cols] + (width - sumN); end
            local function row(cellsOf, head)
                local bg = { t = 'box', x = 0, y = y, w = width, h = 0, col = head and { 1, 0.82, 0.45, 0.10 } or nil };
                if head then ops[#ops + 1] = bg; end
                local x, bottom = 0, y;
                for c = 1, cols do
                    local yy = flow(ops, cellsOf[c] or {}, x + pad, cw[c] - 2 * pad, y + 4 * s, 14,
                        head and theme.C.gold or theme.C.text, head or nil);
                    bottom = math.max(bottom, yy);
                    x = x + cw[c];
                end
                bottom = math.max(bottom, y + 21 * s) + 4 * s;
                bg.h = bottom - y;
                ops[#ops + 1] = { t = 'line', x = 0, y = bottom, w = width, h = 1 * s };
                y = bottom;
            end
            row(b.head, true);
            for _, r in ipairs(b.rows) do row(r, false); end
            y = y + 12 * s;
        elseif b.kind == 'rule' then
            ops[#ops + 1] = { t = 'rule', x = 0, y = y + 6 * s, w = width, h = 2 * s };
            y = y + 16 * s;
        end
    end
    return { ops = ops, h = y + 20 * s, blockY = blockY };
end

-- ---------------------------------------------------------------- drawing

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

local function row(dl, id, x, y, w, h, chosen)
    local s = theme.s;
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover = W.hit(id, w, h);
    if chosen then
        if not theme.piece(dl, theme.P.rowSelect, x, y, x + w, y + h) then
            dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.select), 4 * s);
        end
    elseif hover then
        if not theme.piece(dl, theme.P.rowHover, x, y, x + w, y + h) then
            dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.hover), 4 * s);
        end
    end
    return imgui.IsItemClicked(0), hover;
end

-- A scrolling area: fn(dl, x, y, w, h) draws from the top and returns the height it used.
local function scroller(id, x, y, w, h, fn)
    imgui.SetCursorScreenPos({ x, y });
    if imgui.BeginChild(id, { w, h }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local cx, cy = imgui.GetCursorScreenPos();
        local ok, used = pcall(fn, imgui.GetWindowDrawList(), cx, cy, w - 14 * theme.s, h);
        if not ok then imgui.TextColored(theme.C.bad, tostring(used)); used = 0; end
        W.reach(cx, cy + (tonumber(used) or 0));
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
end

---A page's name in the list: its title, cut short (at ': ' or ' (') when it doesn't fit in width.
function M.listName(title, width)
    return doc.short(title, function (t) return W.measure(t, 14) <= width; end);
end

local function sidebar(x, y, w, h)
    local s = theme.s;
    local pages = doc.pages();
    imgui.SetCursorScreenPos({ x, y });
    imgui.PushItemWidth(w);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.InputTextWithHint('##helpsearch', 'Search', V.search, 64);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    local top = y + 34 * s;
    local query = (V.search[1] or ''):match('^%s*(.-)%s*$');
    scroller('##helpside', x, top, w, h - (top - y), function (dl, lx, ly, lw)
        local cy = ly;
        if #query >= 2 then
            local found = doc.search(query, 100);
            cy = W.headingAt(dl, lx, cy, lw, #found == 0 and 'Nothing found' or ('Found: %d'):format(#found), 'star');
            for n, r in ipairs(found) do
                local rh = 46 * s;
                if row(dl, '##hr' .. n, lx, cy, lw, rh, false) then M.go(r.file, nil, r.block); end
                if W.shown() then
                    imgui.PushClipRect({ lx, cy }, { lx + lw - 4 * s, cy + rh }, true);
                    W.text(dl, lx + 8 * s, cy + 3 * s, r.heading and (r.title .. ' > ' .. r.heading) or r.title, theme.C.gold, 12);
                    W.text(dl, lx + 8 * s, cy + 22 * s, r.snippet, theme.C.text, 13);
                    imgui.PopClipRect();
                end
                cy = cy + rh + 2 * s;
            end
            return cy - ly;
        end
        cy = W.headingAt(dl, lx, cy, lw, 'Pages', 'diamond');
        for n, p in ipairs(pages) do
            local clicked, hover = row(dl, '##hp' .. n, lx, cy, lw, ROW * s, V.page == p.file);
            if clicked then M.go(p.file); end
            local name = M.listName(p.title, lw - 18 * s);
            if hover and name ~= p.title then W.tip({ { p.title, theme.C.text, 13 } }); end
            imgui.PushClipRect({ lx, cy }, { lx + lw - 4 * s, cy + ROW * s }, true);
            W.text(dl, lx + 10 * s, cy + 4 * s, name, V.page == p.file and theme.C.title or theme.C.text, 14);
            imgui.PopClipRect();
            cy = cy + ROW * s;
        end
        return cy - ly;
    end);
end

---A picture on the page: the picture once it's here (a click shows it larger), a box with its caption till then.
function M.drawPic(dl, op, px, py, hover)
    local s = theme.s;
    pics.want(op.url);
    local e = pics.get(op.url);
    if e and e.st == 'ready' and e.tex then
        dl:AddImage(e.tex.ptr, { px, py }, { px + op.w, py + op.h }, { 0, 0 }, { 1, 1 }, 0xFFFFFFFF);
        dl:AddRect({ px, py }, { px + op.w, py + op.h }, theme.u32({ 1, 1, 1 }, hover and 0.45 or 0.12), 0, 0, 1 * s);
        if hover then
            pcall(function () require('modules.ui.cursor').point('link'); end);
            if imgui.IsMouseClicked(0) then V.zoom = { url = op.url, alt = op.alt }; end
        end
        return;
    end
    dl:AddRectFilled({ px, py }, { px + op.w, py + op.h }, theme.u32({ 0, 0, 0 }, 0.35), 4 * s);
    dl:AddRect({ px, py }, { px + op.w, py + op.h }, theme.u32({ 1, 1, 1 }, 0.10), 4 * s, 0, 1 * s);
    local cy = py + op.h / 2 - 22 * s;
    local tw = W.measure('Loading picture...', 14);
    W.text(dl, px + (op.w - tw) / 2, cy, 'Loading picture...', theme.C.dim, 14);
    for i, part in ipairs(W.wrap(op.alt or '', op.w - 40 * s, 13)) do
        if i > 3 then break; end
        W.text(dl, px + (op.w - W.measure(part, 13)) / 2, cy + (8 + 19 * i) * s, part, theme.C.dim, 13);
    end
end

---The picture clicked, larger, over the screen: as big as fits (never past its own size); a click closes it.
function M.drawZoom()
    local z = V.zoom;
    local e = z and pics.get(z.url);
    if not e or e.st ~= 'ready' or not e.tex then V.zoom = nil; return; end
    local s = theme.s;
    local io = imgui.GetIO();
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;
    local k = math.min(sw * 0.92 / e.w, (sh * 0.92 - 40 * s) / e.h, 1);
    local w, h = e.w * k, e.h * k;
    local x, y = (sw - w) / 2, (sh - h - 30 * s) / 2;
    imgui.SetNextWindowPos({ 0, 0 }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ sw, sh }, ImGuiCond_Always);
    if imgui.SetNextWindowFocus then imgui.SetNextWindowFocus(); end
    local flags = bit.bor(ImGuiWindowFlags_NoDecoration or 0, ImGuiWindowFlags_NoBackground or 0,
        ImGuiWindowFlags_NoMove or 0, ImGuiWindowFlags_NoSavedSettings or 0, ImGuiWindowFlags_NoNav or 0);
    if imgui.Begin('###xihq_helppic', { true }, flags) then
        local dl = imgui.GetWindowDrawList();
        dl:AddRectFilled({ 0, 0 }, { sw, sh }, theme.u32({ 0, 0, 0 }, 0.78));
        dl:AddImage(e.tex.ptr, { x, y }, { x + w, y + h }, { 0, 0 }, { 1, 1 }, 0xFFFFFFFF);
        local cap = z.alt or '';
        if cap ~= '' then
            local lines = W.wrap(cap, math.max(w, 400 * s), 14);
            for i, part in ipairs(lines) do
                W.text(dl, (sw - W.measure(part, 14)) / 2, y + h + (8 + 20 * (i - 1)) * s, part, theme.C.text, 14);
            end
        end
        imgui.SetCursorScreenPos({ 0, 0 });
        imgui.InvisibleButton('##helppicclose', { sw, sh });
        if imgui.IsItemClicked(0) or imgui.IsItemClicked(1) then V.zoom = nil; end
    end
    imgui.End();
end

local function drawPage(page, x, y, w, h)
    local s = theme.s;
    local width = math.floor(w - 30 * s);
    local key = ('%s|%d|%.3f|%s|%d|%s'):format(page.file, width, s, tostring(theme.xivFonts ~= false and require('modules.ui.xivfont').ready),
        pics.version, tostring(pics.enabled()));
    if not V.lay or V.lay.key ~= key then
        V.lay = M.layout(page, width);
        V.lay.key = key;
    end
    local lay = V.lay;
    if V.target then
        local n = V.target.block or (V.target.anchor and page.anchors[V.target.anchor]);
        V.scrollTo = n and lay.blockY[n] or 0;
        V.target = nil;
    end
    imgui.SetCursorScreenPos({ x + 14 * s, y + 10 * s });
    if imgui.BeginChild('##helppage', { w - 18 * s, h - 14 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        if V.scrollTo then imgui.SetScrollY(V.scrollTo); V.scrollTo = nil; end
        local dl = imgui.GetWindowDrawList();
        local ox, oy = imgui.GetCursorScreenPos();
        local top = imgui.GetScrollY();
        V.scroll = top;
        local viewH = h - 14 * s;
        local mx, my = imgui.GetMousePos();
        local over = imgui.IsWindowHovered();
        local hoverHref, hoverOp = nil, nil;
        for _, op in ipairs(lay.ops) do
            if op.y + op.h >= top - 4 and op.y <= top + viewH + 4 then
                local px, py = ox + op.x, oy + op.y;
                if op.t == 'text' then
                    local col = op.col;
                    if op.href and over and mx >= px and mx <= px + op.w and my >= py and my <= py + op.h then
                        hoverHref, hoverOp = op.href, op;
                        col = theme.C.title;
                    end
                    if op.code then
                        dl:AddRectFilled({ px - 2 * s, py - 1 * s }, { px + op.w + 2 * s, py + op.size * s + 5 * s },
                            theme.u32(CODE_BG), 3 * s);
                    end
                    W.text(dl, px, py, op.text, col, op.size, op.bold);
                    if op.href then
                        local uy = py + op.size * s + 4 * s;
                        dl:AddLine({ px, uy }, { px + op.w, uy }, theme.u32(col, hoverOp == op and 0.9 or 0.35), 1 * s);
                    end
                elseif op.t == 'img' then
                    M.drawPic(dl, op, px, py, over and mx >= px and mx <= px + op.w and my >= py and my <= py + op.h);
                elseif op.t == 'box' then
                    if op.col then dl:AddRectFilled({ px, py }, { px + op.w, py + op.h }, theme.u32(op.col), 4 * s); end
                elseif op.t == 'rule' then
                    theme.rule(dl, px, px + op.w, py);
                elseif op.t == 'line' then
                    dl:AddLine({ px, py }, { px + op.w, py }, theme.u32({ 1, 1, 1 }, 0.10), 1 * s);
                elseif op.t == 'dot' then
                    if op.filled then
                        dl:AddCircleFilled({ px, py }, 2.5 * s, theme.u32(theme.C.gold), 8);
                    else
                        dl:AddCircle({ px, py }, 2.5 * s, theme.u32(theme.C.gold), 8, 1 * s);
                    end
                end
            end
        end
        if hoverHref then
            local r = doc.resolve(hoverHref, page.file);
            if r.url then W.tip({ { r.url, theme.C.dim, 12 } }); end
            if imgui.IsMouseClicked(0) then M.follow(hoverHref); end
        end
        imgui.SetCursorScreenPos({ ox, oy });
        imgui.Dummy({ 1, lay.h });
    end
    imgui.EndChild();
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w, h = win.x, win.y + 6 * s, win.w, win.h - 10 * s;
    local pages = doc.pages();
    if #pages == 0 then
        W.empty(dl, x + w / 2, y + h / 2 - 30 * s, "The guide's pages aren't installed.");
        imgui.SetCursorScreenPos({ x + w / 2 - 80 * s, y + h / 2 });
        if W.button('##helponline0', 'Read online', 160 * s) then M.openUrl(doc.REPO .. 'docs/README.md'); end
        return;
    end
    pics.tick();
    local known = false;
    for _, p in ipairs(pages) do if p.file == V.page then known = true; end end
    if not known then V.page, V.target, V.scrollTo, V.back = pages[1].file, nil, 0, {}; end

    local sw = SIDE_W * s;
    sidebar(x, y, sw, h);

    local px = x + sw + 14 * s;
    local pw = x + w - px;
    imgui.SetCursorScreenPos({ px, y });
    if W.button('##helpback', 'Back', 90 * s, 28 * s, #V.back == 0) then M.goBack(); end
    local page = doc.load(V.page);
    imgui.SetCursorScreenPos({ px + pw - 120 * s, y });
    if W.button('##helponline', 'Read online', 120 * s, 28 * s) then
        M.openUrl(doc.REPO .. (V.page == 'README.md' and 'README.md' or ('docs/' .. V.page)));
    end
    local top = y + 36 * s;
    panel(dl, px, top, px + pw, y + h);
    if page then drawPage(page, px, top, pw, y + h - top); end
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
    if V.zoom then M.drawZoom(); end
end

---Opens the guide (at a page, by its file name).
function M.open(wm, file)
    V.zoom = nil;
    if file then M.go(file); end
    wm.open('help');
end

M.def = { id = 'help', title = 'Help Guide', w = 1020, h = 640, minW = 700, minH = 360, x = 0.18, y = 0.10, draw = draw,
    -- Esc: the enlarged picture first, then the window
    escape = function () if V.zoom then V.zoom = nil; return true; end return false; end };

return M;
