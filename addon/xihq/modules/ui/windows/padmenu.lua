--[[
* XIHQ - the Main Menu a gamepad's Start opens (controller mode, modules/pad): every window of XIHQ's, and the System
* menu's lines, in one list the D-pad goes down. Confirm opens one (the pad goes to it); cancel or Start closes it.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');

local M = { wm = nil };

M.ROW = 30;   -- 1080p

---What it lists: { label, act } or { label } for a heading. act returns true to keep the menu open.
function M.items()
    local wm = M.wm or require('modules.ui.wm');
    local function win(id, how)
        return function ()
            if how then how(); else wm.open(id); end
            pcall(function () require('modules.pad.nav').go(id); end);
        end;
    end
    local list = {
        { 'Character', win('character') },
        { 'Inventory', win('inventory') },
        { 'Armoury Chest', win('armoury', function () require('modules.ui.windows.armoury').show(); end) },
        { 'Actions', win('actions') },
        { 'Gear Sets', win('gearsets', function () require('modules.ui.windows.gearsets').toggle(); end) },
        { 'Journal', win('journal') },
        { 'Map', win('areamap') },
        { 'Party', win('members') },
        { 'Currency', win('currency') },
        { 'Synthesis', win('synth') },
    };
    -- then the System menu's own lines (XIHQ Configuration ... Exit Game)
    local okS, system = pcall(require, 'modules.ui.windows.system');
    if okS and system.items then
        for _, it in ipairs(system.items()) do list[#list + 1] = it; end
    end
    table.insert(list, math.min(12, #list + 1), { 'Controller', function ()
        require('modules.ui.windows.xihqconfig').show(wm, 'Controller');
        pcall(function () require('modules.pad.nav').go('xihqconfig'); end);
    end });
    return list;
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local x, y, w = win.x + 6 * s, win.y + 4 * s, win.w - 12 * s;
    for i, it in ipairs(M.items()) do
        imgui.SetCursorScreenPos({ x, y });
        local _, _, hover = W.hit('##padm' .. i, w, M.ROW * s);
        hover = hover or imgui.IsItemFocused();
        if hover and not theme.piece(dl, theme.P.rowHover, x, y, x + w, y + M.ROW * s) then
            dl:AddRectFilled({ x, y }, { x + w, y + M.ROW * s }, theme.u32(theme.C.select), 4 * s);
        end
        W.text(dl, x + 14 * s, y + 5 * s, it[1], hover and theme.C.title or theme.C.text, 16);
        if i == 11 then theme.rule(dl, x + 8 * s, x + w - 8 * s, y + 1 * s); end   -- the System menu's lines below
        if imgui.IsItemClicked(0) and it[2] then
            -- (closed first: what it opens comes on top and takes the pad)
            M.wm.close('padmenu');
            local ok, err = pcall(it[2]);
            if not ok then print('[XIHQ] ' .. tostring(err)); end
        end
        y = y + M.ROW * s;
    end
end

M.def = { id = 'padmenu', title = 'Main Menu', w = 300, h = 19 * 30 + 66, x = 0.30, y = 0.20, resizable = false, draw = draw };

function M.register(wm)
    M.wm = wm;
    if not wm.defs.padmenu then wm.register(M.def); end
end

return M;
