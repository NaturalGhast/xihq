--[[
* xifui - the main menu ('-'): every xifui window, the on-screen pieces you can show or hide, and the
* game's own main menu for what xifui doesn't have yet (shops, synthesis, the Mog House, ...).
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local dik   = require('modules.keys.dik');

local M = { wm = nil, hud = nil, keys = nil, gameMenu = nil };

local SHOW = {
    { id = 'parameters', label = 'HP / MP / TP' }, { id = 'target', label = 'Target' }, { id = 'party', label = 'Party list' },
    { id = 'menubar', label = 'Menu bar' },
    { id = 'minimap', label = 'Minimap' },
};

local function row(id, label, keyText, glyph, w, on)
    local s = theme.s;
    local h = 36 * s;
    local x, y, hover = W.hit('##mm' .. id, w, h);
    local dl = imgui.GetWindowDrawList();
    if hover and not theme.piece(dl, theme.P.rowHover, x, y, x + w, y + h) then
        dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.select), 4 * s);
    end
    if glyph then glyph(dl, x + 20 * s, y + h / 2, 14 * s, theme.u32(hover and theme.C.accent or theme.C.text), s); end
    if on ~= nil then
        W.tick(dl, x + 12 * s, y + h / 2 - 8 * s, 16 * s, on, hover);
    end
    W.text(dl, x + 44 * s, y + h / 2 - 9 * s, label, hover and theme.C.title or theme.C.text, 15);
    if keyText and keyText ~= '' then W.textRight(dl, x + w - 10 * s, y + h / 2 - 8 * s, keyText, theme.C.dim, 13); end
    return imgui.IsItemClicked(0);
end

local function keyName(id)
    local k = M.keys and M.keys.keyFor(id) or 0;
    return (k and k ~= 0) and dik.name(k) or '';
end

local function draw(win)
    local s = win.s;
    local w = win.w - 6 * s;
    for _, b in ipairs(M.hud.MENU) do
        if b.id ~= 'menu' then
            if row(b.id, b.label, b.key and keyName(b.key) or '', M.hud.GLYPH[b.id], w) then
                b.act();
                if b.id ~= 'settings' then M.wm.close('mainmenu'); end
            end
        end
    end
    imgui.Dummy({ 1, 6 * s });
    W.heading('On screen', w);
    if row('hudlayout', 'HUD Layout', '', M.hud.GLYPH.settings, w) then
        M.wm.close('mainmenu');
        require('modules.ui.hudlayout').open();
    end
    for _, it in ipairs(SHOW) do
        if row(it.id, it.label, nil, nil, w, M.wm.isOpen(it.id)) then M.wm.toggle(it.id); end
    end
    -- the hotbars: which are on, and their layouts, in xifui Configuration
    local on = 0;
    for bar = 1, require('modules.ui.hotbars').BARS do if M.wm.isOpen('hotbar' .. bar) then on = on + 1; end end
    if row('hotbars', 'Hotbars...', ('%d on'):format(on), nil, w) then
        M.wm.close('mainmenu');
        require('modules.ui.windows.xifuiconfig').show(M.wm, 'Hotbars');
    end
    imgui.Dummy({ 1, 6 * s });
    W.heading('The game', w);
    if row('native', "The game's main menu", '', M.hud.GLYPH.menu, w) then
        M.wm.close('mainmenu');
        if M.gameMenu then M.gameMenu(); end
    end
    -- the game's own /logout and /shutdown: each counts down, and moving cancels it
    local function confirm(title, what, cmd)
        W.openMenu(title, {
            { what, function () M.wm.close('mainmenu'); require('modules.ui.game').run(cmd); end },
            { 'Cancel', function () end },
        });
    end
    if row('logout', 'Log out', '', nil, w) then confirm('Log out?', 'Log out', '/logout'); end
    if row('shutdown', 'Exit game', '', nil, w) then confirm('Exit the game?', 'Exit game', '/shutdown'); end
    imgui.Dummy({ 1, 4 * s });
    local hx, hy = imgui.GetCursorScreenPos();
    W.text(imgui.GetWindowDrawList(), hx + 4 * s, hy, 'HUD Layout moves and sizes what is on screen.', theme.C.dim, 13);
    imgui.Dummy({ 1, 18 * s });
end

M.def = { id = 'mainmenu', title = 'Main Menu', w = 330, h = 860, x = 0.70, y = 0.22, draw = draw };

return M;
