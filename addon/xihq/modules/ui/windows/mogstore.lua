--[[
* XIHQ - a bag opened from the Moogle's Storage list (Mog Safe, Satchel, a Wardrobe ...), in place of the game's
* item windows: the bag on the left, your Inventory on the right. Double-click an item (or right-click it) to
* move the stack across. The moves are the game's own item-move packets (modules/ui/moogle).
--]]

local imgui  = require('imgui');
local theme  = require('modules.ui.theme');
local gfx    = require('modules.ui.gfx');
local W      = require('modules.ui.widgets');
local game   = require('modules.ui.game');
local items  = require('modules.ui.windows.itemtip');
local moogle = require('modules.ui.moogle');

local M = { wm = nil };
M.INV = 0;
M.NOTE_FOR = 6;   -- seconds a note stays

local quiet = false;

function M.show()
    if M.wm and not M.wm.isOpen('mogstore') then M.wm.open('mogstore'); end
end

function M.hide()
    if not M.wm then return; end
    quiet = true;
    pcall(M.wm.close, 'mogstore');
    quiet = false;
end

local function say(text, bad) moogle.note = { text = text, t = moogle.now(), bad = bad }; end

---Moves a stack from one side to the other; refuses (with a note) what can't go.
function M.move(it, to, worn)
    if moogle.lookOnly then say('Look only here.', true); return; end
    if worn then say('Take it off first.', true); return; end
    if it.flags and it.flags ~= 0 then say('That item can\'t be moved now.', true); return; end
    local n, max = game.bagSize(to);
    if max == 0 then return; end
    if n >= max then say(game.bagName(to) .. ' is full.', true); return; end
    if moogle.move(it, to) then say(('%s%s'):format(it.name, (it.count or 1) > 1 and (' x' .. it.count) or ''), false); end
end

-- one side: a heading with its count, then the grid. Returns nothing.
local function side(dl, id, x, y, w, h, bag, to, worn)
    local s = theme.s;
    local n, max = game.bagSize(bag);
    local name = bag == M.INV and 'Inventory' or game.bagName(bag);
    W.text(dl, x + 2 * s, y, name, theme.C.title, 15);
    W.counter(dl, x + w - 4 * s, y - 2 * s, ('%d/%d'):format(n, max), 15);
    local gy = y + 26 * s;
    local list = game.bagItems(bag);
    imgui.SetCursorScreenPos({ x, gy });
    imgui.BeginChild('##ms' .. id, { w, h - 26 * s }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground);
    local ok, err = pcall(function ()
        local size, gap = 40 * s, 5 * s;
        local pitch = size + gap;
        local per = math.max(1, math.floor((w - 12 * s + gap) / pitch));
        local cx, cy = imgui.GetCursorScreenPos();
        local slots = math.max(#list, max);
        if slots == 0 then W.empty(dl, x + w / 2, gy + h * 0.3, 'Empty.'); return; end
        for i = 1, slots do
            local r, c = math.floor((i - 1) / per), (i - 1) % per;
            imgui.SetCursorScreenPos({ cx + c * pitch, cy + r * pitch });
            local it = list[i];
            if it then
                local wslot = worn and worn[it.bag * 1000 + it.index];
                local hover, _, rclick, dbl = W.slot('##' .. id .. it.index, size, gfx.item(it.id),
                    { count = it.count, worn = wslot ~= nil, dim = wslot ~= nil });
                if hover then
                    items.tip(it.res, { count = it.count, bag = it.bag, index = it.index, worn = wslot ~= nil,
                        hint = not moogle.lookOnly and (bag == M.INV and 'Double-click: store' or 'Double-click: retrieve') or nil });
                end
                if dbl then M.move(it, to, wslot); end
                if rclick and not moogle.lookOnly then
                    W.openMenu(it.name, { { bag == M.INV and 'Store' or 'Retrieve', function () M.move(it, to, wslot); end } });
                end
            elseif i <= max then
                W.slot('##' .. id .. 'e' .. i, size, nil, { draw = function (d, a, b, c2, e, hov) theme.emptySlot(d, a, b, c2, e, hov); end });
            end
        end
        imgui.SetCursorScreenPos({ cx, cy + math.ceil(slots / per) * pitch });
        imgui.Dummy({ 1, 1 });
    end);
    imgui.EndChild();
    if not ok then error(err, 0); end
end

local function draw(win)
    local bag = moogle.bag;
    if not bag then return; end
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local foot = 30 * s;
    local gap = 18 * s;
    local half = (win.w - gap) / 2;
    local h = win.h - foot;
    local worn = game.equippedSet();
    side(dl, 'b', win.x, win.y, half, h, bag, M.INV, nil);
    side(dl, 'i', win.x + half + gap, win.y, half, h, M.INV, bag, worn);
    dl:AddLine({ win.x + half + gap / 2, win.y }, { win.x + half + gap / 2, win.y + h }, theme.u32(theme.C.rule), 1 * s);
    local fy = win.y + win.h - foot + 6 * s;
    theme.rule(dl, win.x, win.x + win.w, fy - 4 * s);
    local note = moogle.note;
    if note and moogle.now() - note.t < M.NOTE_FOR then
        W.text(dl, win.x + 2 * s, fy + 2 * s, note.text, note.bad and theme.C.orange or theme.C.dim, 13);
    elseif moogle.lookOnly then
        W.text(dl, win.x + 2 * s, fy + 2 * s, 'Look only.', theme.C.dim, 13);
    end
end

M.def = {
    id = 'mogstore', title = 'Storage', w = 760, h = 520, x = 0.40, y = 0.20, resizable = true, minW = 560, minH = 360,
    titleText = function () return moogle.bag and game.bagName(moogle.bag) or 'Storage'; end,
    draw = draw,
    visible = function () return moogle.bag ~= nil and moogle.at ~= nil; end,
    -- the X: back to the Storage list
    onClose = function () if not quiet then moogle.closeBag(); end end,
};

function M.init(wm)
    M.wm = wm;
    moogle.onBag, moogle.onBagClose = M.show, M.hide;
end

return M;
