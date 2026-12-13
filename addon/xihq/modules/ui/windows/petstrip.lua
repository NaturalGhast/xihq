--[[
* XIHQ - the pet commands every pet of your job shares (SMN: Assault, Retreat, Release, Astral Flow...), as
* small buttons above the hotbar you choose (the first pet bar to start), part of that bar's HUD element (it
* moves and sizes with it), left, centre or right over its slots. What they hold is
* modules/ui/pethotbar.lua's (per job, set 'strip'); this draws them. Click to use, drag on and off and
* between them as hotbar slots, right-click for Use / Remove (and Edit macro: Ctrl+click too).
* No keys: set them above None on the Hotbars page to place the commands on hotbar slots by hand (nothing is
* moved for you).
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local pets  = require('modules.ui.pethotbar');

local M = {};
M.SIZE, M.GAP = 34, 5;   -- a button and the gap between (1080p, 100%)
M.UNDER = 6;             -- the gap between the buttons and the bar's slots

local function cols(slotsW) return math.max(1, math.floor((slotsW + M.GAP) / (M.SIZE + M.GAP))); end

---The height the buttons take above a bar whose slots are slotsW wide (unscaled), 0 when it has none.
function M.height(bar, slotsW)
    if not pets.hasStrip(bar) then return 0; end
    local n = pets.stripCount(W.drag ~= nil, bar);
    if n == 0 then return 0; end
    local rows = math.ceil(n / cols(slotsW));
    return rows * (M.SIZE + M.GAP) - M.GAP + M.UNDER;
end

---Draws the buttons: aligned over the slots (slotsX, slotsW: where they are, unscaled, from the bar's left).
---hotbar: windows/hotbar.lua (its face, recast sweep, lock and use).
function M.draw(bar, win, slotsX, slotsW, hotbar)
    if not pets.hasStrip(bar) then return; end
    local s, dl = win.s, win.dl;
    local dragging = W.drag ~= nil;
    local n = pets.stripCount(dragging, bar);
    if n == 0 then return; end
    local set = pets.stripSet(bar);
    local per = cols(slotsW);
    local locked = hotbar.locked();
    local align = pets.stripAlign();
    for k = 1, n do
        local col, row = (k - 1) % per, math.floor((k - 1) / per);
        local inRow = math.min(per, n - row * per);
        local rowW = inRow * (M.SIZE + M.GAP) - M.GAP;
        local left = slotsX;
        if align == 'centre' then left = slotsX + (slotsW - rowW) / 2;
        elseif align == 'right' then left = slotsX + slotsW - rowW; end
        local x = win.x + (left + col * (M.SIZE + M.GAP)) * s;
        local y = win.y + row * (M.SIZE + M.GAP) * s;
        local slot = pets.get(set, k);
        if slot or dragging then
            if hotbar.hit then hotbar.hit(bar, x, y, x + M.SIZE * s, y + M.SIZE * s); end   -- (takes clicks)
            imgui.SetCursorScreenPos({ x, y });
            local a = slot and game.resolveShown(slot);
            local hover, _, rclick, _, box = W.slot(('##petcmd%d'):format(k), M.SIZE * s, nil, {
                draw = function (d, x0, y0, x1, y1, hov) hotbar.face(d, x0, y0, x1, y1, a, nil, hov); end,
            });
            local x0, y0, x1, y1 = box[1], box[2], box[3], box[4];
            if a then
                if not locked then
                    W.dragSource({ kind = a.kind, id = a.id, name = a.name, element = a.element, from = { set, k },
                        onMiss = function () pets.put(set, k, nil); end });
                end
                local recast = game.recast(a);
                if pets.hasCharge(a) then recast = 0; end
                if pets.unusable(a) then
                    dl:AddRectFilled({ x0 + 2 * s, y0 + 2 * s }, { x1 - 2 * s, y1 - 2 * s }, theme.u32({ 0.08, 0.08, 0.08 }, 0.66), 4 * s);
                end
                local badge = pets.badge(a);
                if badge then W.textRight(dl, x1 - 3 * s, y0, badge, theme.C.title, 11, true, true); end
                if recast > 0 then hotbar.recastOver(dl, x0, y0, x1, y1, a, recast, s, 13); end
                if hover and not W.drag then
                    require('modules.ui.windows.actiontip').tip(a, hotbar.hint(a, locked));
                end
                if imgui.IsItemDeactivated() and hover and not W.drag and not W.lastDropped and not hotbar.editClick(a) then
                    game.use(a);
                end
                if rclick then
                    local items = hotbar.slotItems(a, locked, function () game.use(a); end, function () pets.put(set, k, nil); end);
                    W.openMenu(a.name, items);
                end
            end
            if dragging and not (locked and W.drag.from) then theme.piece(dl, hotbar.PIECE.drop, x0, y0, x1, y1, 0x99FFFFFF); end
            local d = W.dropTarget(box);
            if d and not (locked and d.from) then
                if d.from then
                    local other = pets.get(set, k);
                    pets.put(set, k, d);
                    if d.from[1] ~= set or d.from[2] ~= k then hotbar.put(d.from[1], d.from[2], other); end
                else
                    pets.put(set, k, d);
                end
            end
        end
    end
end

return M;
