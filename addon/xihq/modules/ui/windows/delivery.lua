--[[
* XIHQ - the Delivery Box, opened from the Moogle's Delivery Box menu: its eight cells on the left, your
* Inventory on the right.
*   Receive: pick a cell; Take, Drop or Return it to its sender.
*   Send: the recipient's name (checked with the server), then double-click (or right-click) items in your
*   Inventory to put them in, gil too; Send sends what's in. A cell not sent yet can be taken back; one sent can
*   be canceled until it's received.
* It talks to the server itself (modules/ui/delivery).
--]]

local imgui    = require('imgui');
local theme    = require('modules.ui.theme');
local gfx      = require('modules.ui.gfx');
local W        = require('modules.ui.widgets');
local game     = require('modules.ui.game');
local items    = require('modules.ui.windows.itemtip');
local moogle   = require('modules.ui.moogle');
local delivery = require('modules.ui.delivery');

local M = { wm = nil };
local V = { pick = nil, armed = nil, name = { '' }, gil = { '' } };
M.V = V;
M.NOTE_FOR, M.ARM_FOR = 6, 3;

local quiet = false;

function M.show()
    V.pick, V.armed = nil, nil;
    if M.wm and not M.wm.isOpen('delivery') then M.wm.open('delivery'); end
end

function M.hide()
    if not M.wm then return; end
    quiet = true;
    pcall(M.wm.close, 'delivery');
    quiet = false;
end

local function fmt(n) return (tostring(n or 0):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '')); end

local function cellName(c)
    if not c or not c.id or c.id == 0 then return nil; end
    if c.id == delivery.GIL then return fmt(c.count) .. ' gil'; end
    local r = game.itemRes(c.id);
    return r and game.text(r.Name) or ('Item ' .. c.id);
end

---A button that asks once more before it acts (Drop, Return). True when confirmed.
local function armedButton(id, label, w, off)
    local armed = V.armed and V.armed.id == id and moogle.now() - V.armed.t < M.ARM_FOR;
    if W.button('##' .. id, armed and (label .. '?') or label, w, nil, off) then
        if armed then V.armed = nil; return true; end
        V.armed = { id = id, t = moogle.now() };
    end
    return false;
end

-- the eight cells, two rows of four. Returns the bottom.
local function cells(dl, x, y, w)
    local s = theme.s;
    local size, gap = 56 * s, 10 * s;
    local left = x + (w - 4 * size - 3 * gap) / 2;
    for c = 0, 7 do
        local cx, cy = left + (c % 4) * (size + gap), y + math.floor(c / 4) * (size + gap + 14 * s);
        imgui.SetCursorScreenPos({ cx, cy });
        local it = delivery.cells[c];
        local has = it and it.id and it.id ~= 0;
        local hover = W.slot('##dc' .. c, size, has and gfx.item(it.id) or nil, {
            count = has and it.id ~= delivery.GIL and it.count or nil, selected = V.pick == c,
            draw = not has and function (d, a, b, c2, e, hov) theme.emptySlot(d, a, b, c2, e, hov); end or nil });
        if imgui.IsItemClicked(0) then V.pick = has and c or nil; V.armed = nil; end
        if has and hover then
            items.tip(game.itemRes(it.id), { count = it.count,
                note = it.name ~= '' and ((delivery.box == delivery.INCOMING and 'From ' or 'To ') .. it.name) or nil });
        end
        if has and delivery.box == delivery.OUTGOING then
            W.textCentre(dl, cx + size / 2, cy + size + 1 * s, it.sent and 'Sent' or 'Not sent',
                it.sent and theme.C.good or theme.C.dim, 11);
        end
    end
    return y + 2 * (size + gap + 14 * s);
end

local function receive(dl, x, y, w)
    local s = theme.s;
    y = cells(dl, x, y, w) + 4 * s;
    local c = V.pick and delivery.cells[V.pick];
    if c and not c.id then c = nil; end
    W.label(dl, x, y, 'SENDER', 13);
    W.text(dl, x + 80 * s, y - 1 * s, c and (c.name ~= '' and c.name or '—') or '', theme.C.text, 14);
    y = y + 28 * s;
    if c then W.text(dl, x, y, cellName(c), theme.C.title, 14); end
    y = y + 26 * s;
    local bw, gap = (w - 2 * 8 * s) / 3, 8 * s;
    local busy = delivery.asked ~= nil;
    imgui.SetCursorScreenPos({ x, y });
    if W.button('##dtake', 'Take', bw, nil, not c or busy) then delivery.take(V.pick); end
    imgui.SetCursorScreenPos({ x + bw + gap, y });
    if armedButton('ddrop', 'Drop', bw, not c or busy) then delivery.drop(V.pick); end
    imgui.SetCursorScreenPos({ x + 2 * (bw + gap), y });
    if armedButton('dreturn', 'Return', bw, not c or busy or not delivery.returnable(c)) then delivery.reject(V.pick); end
    y = y + 40 * s;
    if delivery.waiting > 0 then W.text(dl, x, y, ('%d more waiting'):format(delivery.waiting), theme.C.dim, 13); end
end

local function send(dl, x, y, w)
    local s = theme.s;
    local fh = 26 * s;
    W.label(dl, x, y + 4 * s, 'RECIPIENT', 13);
    local lx = x + 96 * s;
    imgui.SetCursorScreenPos({ lx, y });
    imgui.PushItemWidth(w - 96 * s - 78 * s);
    local enter = imgui.InputText('##drcpt', V.name, 16, ImGuiInputTextFlags_EnterReturnsTrue or 0);
    imgui.PopItemWidth();
    imgui.SetCursorScreenPos({ x + w - 70 * s, y });
    if W.button('##dcheck', 'OK', 70 * s, fh, delivery.asked ~= nil) or enter then delivery.query(V.name[1]); end
    y = y + fh + 6 * s;
    if delivery.recipient then
        W.text(dl, lx, y, 'To ' .. delivery.recipient, theme.C.accent, 13);
    end
    y = y + 22 * s;
    y = cells(dl, x, y, w) + 6 * s;
    local c = V.pick and delivery.cells[V.pick];
    if c and not c.id then c = nil; end
    local bw = (w - 8 * s) / 2;
    imgui.SetCursorScreenPos({ x, y });
    if c and c.sent then
        if W.button('##dcancel', 'Cancel', bw, nil, delivery.asked ~= nil) then delivery.unsend(V.pick); end
    else
        if W.button('##dback', 'Take back', bw, nil, not c or delivery.asked ~= nil) then delivery.takeBack(V.pick); V.pick = nil; end
    end
    local unsent = 0;
    for k = 0, 7 do local x2 = delivery.cells[k]; if x2 and x2.id and x2.id ~= 0 and not x2.sent then unsent = unsent + 1; end end
    imgui.SetCursorScreenPos({ x + bw + 8 * s, y });
    if W.button('##dsend', 'Send', bw, nil, unsent == 0 or delivery.asked ~= nil) then delivery.sendAll(); end
    y = y + 40 * s;
    -- gil
    W.label(dl, x, y + 4 * s, 'GIL', 13);
    imgui.SetCursorScreenPos({ lx, y });
    imgui.PushItemWidth(w - 96 * s - 78 * s);
    imgui.InputText('##dgil', V.gil, 12, ImGuiInputTextFlags_CharsDecimal or 0);
    imgui.PopItemWidth();
    local amount = tonumber(V.gil[1] or '') or 0;
    imgui.SetCursorScreenPos({ x + w - 70 * s, y });
    if W.button('##dgiladd', 'Put in', 70 * s, fh, amount <= 0 or not delivery.recipient or delivery.asked ~= nil) then
        if amount > game.gil() then
            delivery.say('Not enough gil.', true);
        else
            local ok, why = delivery.put(0, amount);
            if ok then V.gil[1] = ''; elseif why then delivery.say(why, true); end
        end
    end
end

-- your Inventory: on Send, double-click (or right-click) to put an item in
local function inventory(dl, x, y, w, h)
    local s = theme.s;
    local n, max = game.bagSize(0);
    W.text(dl, x + 2 * s, y, 'Inventory', theme.C.title, 15);
    W.counter(dl, x + w - 4 * s, y - 2 * s, ('%d/%d'):format(n, max), 15);
    local gy = y + 26 * s;
    local list = game.bagItems(0);
    local worn = game.equippedSet();
    local sending = delivery.box == delivery.OUTGOING;
    imgui.SetCursorScreenPos({ x, gy });
    imgui.BeginChild('##dinv', { w, h - 26 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground);
    local ok, err = pcall(function ()
        local size, gap = 40 * s, 5 * s;
        local pitch = size + gap;
        local per = math.max(1, math.floor((w - 12 * s + gap) / pitch));
        local cx, cy = imgui.GetCursorScreenPos();
        for i, it in ipairs(list) do
            local r, c = math.floor((i - 1) / per), (i - 1) % per;
            imgui.SetCursorScreenPos({ cx + c * pitch, cy + r * pitch });
            local wslot = worn[it.bag * 1000 + it.index];
            local stuck = wslot ~= nil or (it.flags or 0) ~= 0;
            local hover, _, rclick, dbl = W.slot('##di' .. it.index, size, gfx.item(it.id),
                { count = it.count, worn = wslot ~= nil, dim = stuck });
            if hover then
                items.tip(it.res, { count = it.count, bag = it.bag, index = it.index, worn = wslot ~= nil,
                    hint = (sending and not stuck) and 'Double-click: put in' or nil });
            end
            local function put(k)
                local done, why = delivery.put(it.index, k);
                if not done and why then delivery.say(why, true); end
            end
            if sending and not stuck then
                if dbl then put(it.count); end
                if rclick then
                    local menu = { { 'Put in', function () put(it.count); end } };
                    if (it.count or 1) > 1 then menu[#menu + 1] = { 'Put in one', function () put(1); end }; end
                    W.openMenu(it.name, menu);
                end
            end
        end
        imgui.SetCursorScreenPos({ cx, cy + math.ceil(#list / per) * pitch });
        imgui.Dummy({ 1, 1 });
    end);
    imgui.EndChild();
    if not ok then error(err, 0); end
end

local function draw(win)
    if not moogle.post then return; end
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local foot = 30 * s;
    local gap = 18 * s;
    local lw = 330 * s;
    local h = win.h - foot;
    if delivery.box == nil then
        W.text(dl, win.x + 4 * s, win.y + 4 * s, delivery.want and 'Opening…' or '', theme.C.dim, 14);
    elseif delivery.box == delivery.INCOMING then
        receive(dl, win.x, win.y, lw);
    else
        send(dl, win.x, win.y, lw);
    end
    local rx = win.x + lw + gap;
    dl:AddLine({ rx - gap / 2, win.y }, { rx - gap / 2, win.y + h }, theme.u32(theme.C.rule), 1 * s);
    inventory(dl, rx, win.y, win.w - lw - gap, h);
    -- the footer: gil on the left, what just happened on the right
    local fy = win.y + win.h - foot + 6 * s;
    theme.rule(dl, win.x, win.x + win.w, fy - 4 * s);
    W.label(dl, win.x + 4 * s, fy + 3 * s, 'GIL', 14);
    W.text(dl, win.x + 4 * s + W.measure('GIL', 14, 'label') + 8 * s, fy + 2 * s, fmt(game.gil()), theme.C.accent, 15, 'number');
    local note = delivery.note;
    if note and moogle.now() - note.t < M.NOTE_FOR then
        W.textRight(dl, win.x + win.w - 4 * s, fy + 3 * s, note.text, note.bad and theme.C.orange or theme.C.dim, 13);
    end
end

M.def = {
    id = 'delivery', title = 'Delivery Box', w = 760, h = 470, x = 0.40, y = 0.20, resizable = true, minW = 640, minH = 420,
    titleText = function () return moogle.post == 2 and 'Delivery Box: Send' or 'Delivery Box'; end,
    draw = draw,
    visible = function () return moogle.post ~= nil and moogle.at ~= nil; end,
    -- the X: back to the Delivery Box menu (the box is closed)
    onClose = function () if not quiet then moogle.closePost(); end end,
};

function M.init(wm)
    M.wm = wm;
    moogle.onPost, moogle.onPostClose = M.show, M.hide;
end

return M;
