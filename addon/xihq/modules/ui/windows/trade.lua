--[[
* XIHQ - Trade: items and gil to the NPC you have targeted, in FFXIV's manner. Your offer on the left
* (8 places and gil, as the game allows), your Inventory on the right: click an item to offer it, click an
* offered one to take it back. The amount of a stack is set under the offer.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local gfx   = require('modules.ui.gfx');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local items = require('modules.ui.windows.itemtip');
local trade = require('modules.ui.trade');

local M = {};

local V = { pick = nil, gil = { '' }, msg = nil, msgAt = 0, npc = nil };
M.V = V;

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

local function say(text) V.msg, V.msgAt = text, os.clock(); end

---Opens the window, with an item offered already (from the Inventory's menu).
function M.open(wm, it)
    trade.clear();
    V.pick, V.gil[1], V.msg = nil, '', nil;
    if it then trade.add(it); V.pick = 1; end
    wm.open('trade');
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    trade.refresh();
    -- the NPC: the one targeted now, else the one before
    local npc = trade.target();
    if npc then V.npc = npc.index; elseif V.npc then npc = game.entity(V.npc); if npc and (npc.isPC or npc.isMob) then npc = nil; end end

    local x, y = win.x, win.y + 4 * s;
    -- who to
    if npc then
        W.label(dl, x, y + 2 * s, 'TRADE WITH', 12);
        W.text(dl, x + W.measure('TRADE WITH', 12, 'label') + 10 * s, y - 1 * s, npc.name, theme.C.title, 18);
        local far = npc.dist > 6;
        W.textRight(dl, x + win.w, y + 2 * s, ('%.1f yalms%s'):format(npc.dist, far and ' - move closer' or ''),
            far and theme.C.orange or theme.C.dim, 13);
    else
        W.text(dl, x, y, 'Target the NPC you want to trade with.', theme.C.dim, 15);
    end
    y = y + 34 * s;

    local lw = 300 * s;
    local footer = 44 * s;
    local h = win.y + win.h - footer - y;

    -- your offer
    panel(dl, x, y, x + lw, y + h);
    local cy = W.headingAt(dl, x + 10 * s, y + 10 * s, lw - 20 * s, 'Your offer', 'diamond');
    local size, gap = 56 * s, 10 * s;
    local gx = x + (lw - (4 * size + 3 * gap)) / 2;
    for n = 1, trade.MAX do
        local col, rowN = (n - 1) % 4, math.floor((n - 1) / 4);
        imgui.SetCursorScreenPos({ gx + col * (size + gap), cy + rowN * (size + gap) });
        local o = trade.offer[n];
        if o then
            local hover, click = W.slot('##to' .. n, size, gfx.item(o.id), { count = o.count, selected = V.pick == n });
            if hover then items.tip(o.res, { count = o.count, hint = 'Click: choose. Right-click: take back.' }); end
            if click then V.pick = n; end
            if imgui.IsItemClicked(1) then trade.remove(n); V.pick = nil; end
        else
            W.slot('##te' .. n, size, nil, { draw = function (d, a, b, c, e) theme.slot(d, a, b, c, e, nil, false); end });
        end
    end
    cy = cy + 2 * size + gap + 14 * s;

    -- the chosen stack's amount
    local o = V.pick and trade.offer[V.pick];
    if o then
        W.text(dl, x + 14 * s, cy + 4 * s, o.name, theme.C.text, 14);
        cy = cy + 26 * s;
        if o.max > 1 then
            imgui.SetCursorScreenPos({ x + 14 * s, cy });
            local d = W.stepper('##tq', ('%d / %d'):format(o.count, o.max), lw - 28 * s);
            if d ~= 0 then o.count = math.max(1, math.min(o.max, o.count + d * (imgui.GetIO().KeyShift and 10 or 1))); end
            cy = cy + 34 * s;
        end
    else
        V.pick = nil;
    end

    -- gil
    local gy = y + h - 44 * s;
    theme.rule(dl, x + 10 * s, x + lw - 10 * s, gy - 6 * s);
    W.label(dl, x + 14 * s, gy + 8 * s, 'GIL', 14);
    imgui.SetCursorScreenPos({ x + 60 * s, gy + 2 * s });
    imgui.PushItemWidth(lw - 74 * s);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.InputTextWithHint('##tgil', ('up to %d'):format(game.gil()), V.gil, 12, ImGuiInputTextFlags_CharsDecimal or 0);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    trade.gil = math.max(0, math.min(tonumber(V.gil[1]) or 0, game.gil()));

    -- your inventory
    local ix = x + lw + 16 * s;
    local iw = x + win.w - ix;
    panel(dl, ix, y, ix + iw, y + h);
    W.headingAt(dl, ix + 10 * s, y + 10 * s, iw - 20 * s, 'Inventory', 'diamond');
    imgui.SetCursorScreenPos({ ix + 10 * s, y + 46 * s });
    if imgui.BeginChild('##tinv', { iw - 20 * s, h - 56 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local worn = game.equippedSet();
        local isz, igap = 44 * s, 6 * s;
        local per = math.max(1, math.floor((iw - 34 * s + igap) / (isz + igap)));
        local n = 0;
        for _, it in ipairs(game.bagItems(0)) do
            if not worn[it.bag * 1000 + it.index] and (it.flags or 0) == 0 then
                if n % per ~= 0 then imgui.SameLine(0, igap); end
                n = n + 1;
                local offered = trade.has(it.index);
                local hover, click = W.slot('##ti' .. it.index, isz, gfx.item(it.id), { count = it.count, dim = offered });
                if hover then items.tip(it.res, { count = it.count, hint = offered and 'In the trade.' or 'Click: offer it.' }); end
                if click and not offered then
                    if trade.add(it) then V.pick = #trade.offer; else say('The trade is full.'); end
                end
            end
        end
        if n == 0 then imgui.TextColored(theme.C.dim, 'Nothing in your Inventory to trade.'); end
    end
    imgui.EndChild();

    -- buttons
    local by = win.y + win.h - footer + 8 * s;
    theme.rule(dl, x, x + win.w, by - 6 * s);
    if V.msg and os.clock() - V.msgAt < 4 then W.text(dl, x, by + 6 * s, V.msg, theme.C.orange, 14); end
    local bw = 120 * s;
    imgui.SetCursorScreenPos({ x + win.w - 2 * bw - 10 * s, by });
    if W.button('##tclear', 'Clear', bw, 30 * s) then trade.clear(); V.gil[1], V.pick = '', nil; end
    imgui.SetCursorScreenPos({ x + win.w - bw, by });
    if W.button('##tsend', 'Trade', bw, 30 * s) then
        local ok, why = trade.send(npc);
        -- sent: the NPC answers (takes it or gives it back), so the window's done; not sent: say why
        if ok then V.gil[1], V.pick, V.msg = '', nil, nil; require('modules.ui.wm').close('trade'); else say(why); end
    end
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

M.def = { id = 'trade', title = 'Trade', w = 760, h = 520, x = 0.28, y = 0.18, draw = draw };

return M;
