--[[
* XIHQ - Records of Eminence: the game's categories down the left (your objectives set first), a category's
* objectives in the middle, the one picked on the right with its text, rewards and Set / Cancel.
*
* What you've set, your progress and what you've completed are the server's (modules/ui/roe.lua); names, text,
* goals, rewards and categories are the client's own files (lib/roedata). Set and Cancel send what the game's
* menu sends. An objective set shows in the Duty Tracker unless you untrack it here.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local roe   = require('modules.ui.roe');

local M = {};

local V = { cat = 'set', open = {}, pick = nil, done = true, search = { '' } };
M.V = V;

local CAT_W, DETAIL_W, ROW = 250, 330, 26;
M.TRACK_LABEL = 'Display in Duty Tracker';   -- (an objective set: whether the Duty Tracker shows it)

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

local function fmt(v) return require('modules.ui.windows.currency').fmt(v); end

-- A row: hover and chosen marks, the text from x + indent, something at its right. Returns clicked.
local function row(dl, id, x, y, w, text, chosen, col, right, rightCol, indent)
    local s = theme.s;
    local h = ROW * s;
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
    local rw = right and (W.measure(right, 12) + 14 * s) or 4 * s;
    imgui.PushClipRect({ x, y }, { x + w - rw, y + h }, true);
    W.text(dl, x + (10 + (indent or 0)) * s, y + 4 * s, text, col or (chosen and theme.C.title or theme.C.text), 14);
    imgui.PopClipRect();
    if right then W.textRight(dl, x + w - 8 * s, y + 5 * s, right, rightCol or theme.C.dim, 12, 'number'); end
    return imgui.IsItemClicked(0);
end

local function scroller(id, x, y, w, h, fn)
    imgui.SetCursorScreenPos({ x, y });
    if imgui.BeginChild(id, { w, h }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local cx, cy = imgui.GetCursorScreenPos();
        local ok, used = pcall(fn, imgui.GetWindowDrawList(), cx, cy, w - 12 * theme.s);
        if not ok then imgui.TextColored(theme.C.bad, tostring(used)); used = 0; end
        W.reach(cx, cy + (tonumber(used) or 0));
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
end

local function para(dl, x, y, w, text, col, size)
    local s = theme.s;
    for _, line in ipairs(W.wrap(text, w, size or 14)) do
        W.text(dl, x, y, line, col or theme.C.text, size or 14);
        y = y + ((size or 14) + 7) * s;
    end
    return y;
end

-- ---------------------------------------------------------------- what's listed

---The sub-category picked (nil: your objectives set, or a search).
local function chosenSub()
    if V.cat == 'set' then return nil; end
    for _, c in ipairs(roe.data.categories() or {}) do
        for _, sub in ipairs(c.subs) do if sub.id == V.cat then return sub, c; end end
    end
    return nil;
end

---"12 / 200", "Complete", or nil.
function M.status(it)
    if it.progress then
        if it.goal and it.goal > 1 then return ('%s / %s'):format(fmt(math.min(it.progress, it.goal)), fmt(it.goal)); end
        return 'Set';
    end
    if it.done then return it.repeats and 'Done' or 'Complete'; end
    return nil;
end

---The objectives listed now: the search's (every category), the set ones, or a sub-category's.
function M.listed()
    local q = (V.search[1] or ''):lower();
    if q ~= '' then
        -- found once per query and change (the first reads every objective's name: not every frame)
        local c0 = M.found;
        if c0 and c0.q == q and c0.rev == roe.rev then return c0.list, 'Search'; end
        local ids, seen = {}, {};
        if c0 and c0.q == q then ids = c0.ids;
        else
            for _, c in ipairs(roe.data.categories() or {}) do
                for _, sub in ipairs(c.subs) do
                    for _, k in ipairs(sub.objectives) do
                        if not seen[k.id] then
                            seen[k.id] = true;
                            local n = roe.data.name(k.id);
                            if n and n:lower():find(q, 1, true) then ids[#ids + 1] = k; end
                        end
                    end
                end
            end
        end
        local out = {};
        for _, k in ipairs(ids) do if roe.open(k.req) then out[#out + 1] = roe.info(k.id); end end
        M.found = { q = q, rev = roe.rev, ids = ids, list = out };
        return out, 'Search';
    end
    local sub = chosenSub();
    if not sub then return roe.setList(), ('Objectives Set  %d / %d'):format(roe.setCount(), roe.MAX_SET); end
    return roe.listOf(sub, V.done), sub.name;
end

-- ---------------------------------------------------------------- columns

local function categories(dl, x, y, w, h)
    local s = theme.s;
    imgui.SetCursorScreenPos({ x, y });
    imgui.PushItemWidth(w);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.InputTextWithHint('##roesearch', 'Search objectives', V.search, 64);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    local top = y + 36 * s;
    scroller('##roecats', x, top, w, h - 36 * s - 30 * s, function (ldl, lx, ly, lww)
        local cy = ly;
        if row(ldl, '##roeset', lx, cy, lww, 'Objectives Set', V.cat == 'set', nil,
               ('%d / %d'):format(roe.setCount(), roe.MAX_SET), theme.C.orange) then
            V.cat, V.pick, V.search[1] = 'set', nil, '';
        end
        cy = cy + ROW * s + 6 * s;
        local cats = roe.data.categories();
        if not cats then
            return para(ldl, lx + 6 * s, cy, lww - 12 * s, "The game's Records of Eminence files can't be read.", theme.C.dim, 13) - ly;
        end
        for _, c in ipairs(cats) do
            local opened = V.open[c.id] == true;
            if row(ldl, '##roec' .. c.id, lx, cy, lww, (opened and '- ' or '+ ') .. c.name, false, theme.C.head) then
                V.open[c.id] = not opened;
            end
            cy = cy + ROW * s;
            if opened then
                for _, sub in ipairs(c.subs) do
                    local d, n = roe.countOf(sub);
                    if n > 0 then
                        local right = roe.doneKnown() and ('%d / %d'):format(d, n) or tostring(n);
                        if row(ldl, '##roes' .. sub.id, lx, cy, lww, sub.name, V.cat == sub.id, nil, right,
                               d == n and theme.C.good or nil, 12) then
                            V.cat, V.pick, V.search[1] = sub.id, nil, '';
                        end
                        cy = cy + ROW * s;
                    end
                end
            end
        end
        return cy - ly;
    end);
    imgui.SetCursorScreenPos({ x, y + h - 26 * s });
    V.done = W.toggle('##roedone', 'Show completed', V.done);
end

local function objectives(dl, x, y, w, h)
    local s = theme.s;
    local list, title = M.listed();
    local at;
    for n, it in ipairs(list) do if it.id == V.pick then at = n; end end
    if not at and list[1] then at = 1; V.pick = list[1].id; end
    panel(dl, x, y, x + w, y + h);
    scroller('##roelist', x + 6 * s, y + 8 * s, w - 10 * s, h - 16 * s, function (ldl, lx, ly, lww)
        local cy = W.headingAt(ldl, lx, ly, lww, title, 'star');
        if V.cat == 'set' and not roe.known() and (V.search[1] or '') == '' then
            return para(ldl, lx + 6 * s, cy, lww - 12 * s, 'Not received yet: it comes as you log in or zone.', theme.C.dim, 14) - ly;
        end
        if #list == 0 then
            W.text(ldl, lx + 6 * s, cy, V.cat == 'set' and 'No objectives set.' or 'Nothing here.', theme.C.dim, 14);
            return cy + 24 * s - ly;
        end
        for n, it in ipairs(list) do
            local st = M.status(it);
            local col = (it.done and not it.progress and not it.repeats) and theme.C.dim or nil;
            local rc = it.progress and theme.C.orange or (it.done and theme.C.good or nil);
            if row(ldl, '##roeo' .. it.id, lx, cy, lww, it.name, n == at, col, st, rc, 8) then V.pick = it.id; end
            if it.progress then
                (W.MARKS.diamond)(ldl, lx + 8 * s, cy + 13 * s, 4 * s, theme.u32(theme.C.accent, 0.95));
            end
            cy = cy + ROW * s;
        end
        return cy - ly;
    end);
    return list[at];
end

local function detail(dl, x, y, w, h, it)
    local s = theme.s;
    panel(dl, x, y, x + w, y + h);
    if not it then return; end
    local px, pw = x + 14 * s, w - 28 * s;
    local by = y + h - 40 * s;   -- the buttons' row
    scroller('##roedetail', px, y + 12 * s, pw, by - y - 20 * s, function (ldl, lx, ly, lww)
        local cy = para(ldl, lx, ly, lww, it.name, theme.C.title, 20);
        local st = M.status(it);
        if st then
            W.text(ldl, lx, cy, st, it.progress and theme.C.orange or theme.C.good, 14);
            cy = cy + 22 * s;
        end
        if it.progress and it.goal and it.goal > 1 then   -- a progress bar
            local f = math.min(1, it.progress / it.goal);
            ldl:AddRectFilled({ lx, cy }, { lx + lww, cy + 6 * s }, theme.u32({ 1, 1, 1 }, 0.10), 3 * s);
            ldl:AddRectFilled({ lx, cy }, { lx + lww * f, cy + 6 * s }, theme.u32(theme.C.accent, 0.9), 3 * s);
            cy = cy + 16 * s;
        end
        cy = cy + 6 * s;
        if it.text ~= '' then cy = para(ldl, lx, cy, lww, it.text, theme.C.text, 14) + 8 * s; end
        cy = W.headingAt(ldl, lx, cy, lww, 'Rewards', 'diamond');
        local any = false;
        local function reward(label, v)
            if v and v > 0 then
                W.text(ldl, lx + 6 * s, cy, label, theme.C.text, 14);
                W.textRight(ldl, lx + lww - 6 * s, cy, fmt(v), theme.C.accent, 14, 'number');
                cy = cy + 22 * s;
                any = true;
            end
        end
        reward('Sparks of Eminence', it.sparks);
        reward('EXP', it.exp);
        reward('Unity Accolades', it.accolades);
        if not any then W.text(ldl, lx + 6 * s, cy, 'None listed.', theme.C.dim, 13); cy = cy + 22 * s; end
        if it.repeats then W.text(ldl, lx + 6 * s, cy, 'Repeatable.', theme.C.dim, 13); cy = cy + 22 * s; end
        return cy - ly;
    end);
    -- Set / Cancel, and (set) whether the Duty Tracker shows it
    local bw = 110 * s;
    imgui.SetCursorScreenPos({ px, by });
    if it.progress then
        local timed = roe.isTimed(it.id);   -- (the limited-time challenge: the game has no Cancel for it)
        if timed then W.text(dl, px, by + 6 * s, 'Limited time', theme.C.dim, 13);
        elseif W.button('##roecancel', 'Cancel', bw, 28 * s) then M.askCancel(it); end
        imgui.SetCursorScreenPos({ px + bw + 14 * s, by + 2 * s });
        local on = roe.tracked(it.id);
        local now = W.toggle('##roetrack', M.TRACK_LABEL, on);
        if now ~= on then roe.setTracked(it.id, now); end
    else
        local ok, why = roe.canSet(it.id);
        if it.done and not it.repeats then ok, why = false, 'Complete.'; end
        if W.button('##roeset1', 'Set', bw, 28 * s, not ok) then roe.start(it.id); end
        if not ok and why then W.text(dl, px + bw + 14 * s, by + 6 * s, why, theme.C.dim, 13); end
    end
end

---Cancel, asked first (progress is lost): XIHQ's Yes / No box.
function M.askCancel(it)
    local id = it.id;
    local ok, cf = pcall(require, 'modules.ui.confirm');
    if not ok or not cf.ask then roe.cancel(id); return; end
    cf.ask(('Cancel "%s"? Its progress is lost.'):format(it.name), 'Cancel It', 'Keep',
        function (yes) if yes then roe.cancel(id); end end);
end

-- ---------------------------------------------------------------- the window

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y = win.x, win.y + 6 * s;
    local footer = 30 * s;
    local h = win.y + win.h - footer - y;
    local cw = CAT_W * s;
    categories(dl, x, y, cw, h);
    local ox = x + cw + 14 * s;
    local dw = math.min(DETAIL_W * s, (x + win.w - ox) * 0.5);
    local ow = x + win.w - ox - dw - 12 * s;
    local it = objectives(dl, ox, y, ow, h);
    detail(dl, ox + ow + 12 * s, y, dw, h, it);

    -- footer: Sparks and accolades (the server's), how many set
    local fy = win.y + win.h - footer + 6 * s;
    theme.rule(dl, x, x + win.w, fy - 4 * s);
    local cur = require('modules.ui.currency');
    local p = cur.packet(0x113);
    local sparks = roe.sparks() or cur.read(p, 0x74, 4);
    local acc = cur.read(p, 0xE4, 4);
    W.text(dl, x, fy + 2 * s, ('Sparks  %s     Unity Accolades  %s'):format(fmt(sparks), fmt(acc)), theme.C.dim, 13);
    W.counter(dl, x + win.w, fy, ('%d / %d set'):format(roe.setCount(), roe.MAX_SET), 15);
    if not p then pcall(cur.ask); end   -- (once in 5 s at most: currency.ask)
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

M.def = { id = 'roe', title = 'Records of Eminence', w = 1020, h = 600, x = 0.20, y = 0.12, draw = draw };

---Opens on an objective (its id), picked: the Duty Tracker's clicks. In your objectives set when it is set.
function M.show(id)
    if id then
        V.search[1] = '';
        if roe.progress(id) then V.cat = 'set'; end
        V.pick = id;
    end
    require('modules.ui.wm').open('roe');
end

return M;
