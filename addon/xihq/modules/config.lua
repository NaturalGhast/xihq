--[[
* XIHQ - its settings (/xihq): XIHQ Configuration, an FFXIV-style window (modules/ui/windows/xihqconfig),
* or, while XIHQ's windows are off, the plain ImGui window here.
--]]

local imgui    = require('imgui');
local channels = require('modules.chat.channels');
local keys     = require('modules.keys.init');
local dik      = require('modules.keys.dik');

local M = { open = { false } };
local X, save, chatmod;

local TS_FORMATS = { '%H:%M', '%H:%M:%S', '%I:%M %p', '[%H:%M]', '[%H:%M:%S]' };

function M.init(xui, saveFn, chatModule)
    X, save, chatmod = xui, saveFn, chatModule;
    require('modules.ui.windows.xihqconfig').ctx = { settings = X.settings, save = save, chat = chatmod, config = M };
    -- the chat window's gear opens these settings at its page
    if chatmod then chatmod.openSettings = function () M.show('Chat'); end end
end

---Whether XIHQ's own windows are on (then its settings are one of them).
local function framed()
    local ui = M.ui;
    return ui ~= nil and ui.S ~= nil and ui.S.enabled == true;
end

---Opens the settings (at a page: 'Chat', 'Keybind', ...).
function M.show(page)
    if framed() then
        require('modules.ui.windows.xihqconfig').show(M.ui.wm, page);
        return;
    end
    M.open[1] = true;
    M.pick = page;
end

function M.toggle()
    if framed() then
        if M.ui.wm.isOpen('xihqconfig') then M.ui.wm.close('xihqconfig'); else M.show(); end
        return;
    end
    M.open[1] = not M.open[1];
end

local function check(label, key, s, after)
    local v = { s[key] == true };
    if imgui.Checkbox(label, v) then
        s[key] = v[1];
        save();
        if after then after(); end
    end
end

local function sliderF(label, key, s, lo, hi, fmt, after)
    local v = { s[key] };
    if imgui.SliderFloat(label, v, lo, hi, fmt or '%.2f') then
        s[key] = v[1];
        if after then after(); end
    end
    if imgui.IsItemDeactivatedAfterEdit() then save(); end
end

local function sliderI(label, key, s, lo, hi, after)
    local v = { s[key] };
    if imgui.SliderInt(label, v, lo, hi) then
        s[key] = v[1];
        if after then after(); end
    end
    if imgui.IsItemDeactivatedAfterEdit() then save(); end
end

local function tip(text)
    if imgui.IsItemHovered() then imgui.SetTooltip(text); end
end

local function chatTab(s)
    check('Chat window', 'enabled', s);
    tip('Off gives the game its own chat log back.');
    check('Hide the game\'s chat log', 'hide_native', s);
    tip('Lines go to this window only. Off: they show in both.');
    imgui.Indent();
    check('Keep NPC dialogue in the game\'s log too', 'native_npc', s);
    tip('Events and cutscenes show their dialogue in the game\'s log; keep this on unless you never want it there.');
    imgui.Unindent();
    check('Show lines as the game sent them', 'use_original', s);
    tip('Ignores changes other add-ons make to chat lines (such as their own timestamps).');

    imgui.Separator();
    check('Timestamps', 'timestamps', s, chatmod.relayout);
    imgui.SameLine();
    imgui.SetNextItemWidth(140);
    if imgui.BeginCombo('##tsfmt', os.date(s.ts_format)) then
        for _, f in ipairs(TS_FORMATS) do
            if imgui.Selectable(os.date(f), f == s.ts_format) then
                s.ts_format = f;
                save();
                chatmod.relayout();
            end
        end
        imgui.EndCombo();
    end
    check('Text shadow', 'shadow', s);
    local xiv = { s.xiv_font ~= false };
    if imgui.Checkbox('XIV\'s typeface', xiv) then
        s.xiv_font = xiv[1];
        save();
        chatmod.relayout();
    end
    tip('Lines in XIV\'s chat face when its fonts are imported (tools\\import-xiv.ps1); off: the font below.');

    imgui.Separator();
    sliderI('Text size', 'font_size', s, 9, 32, chatmod.relayout);
    check('Grow with the screen resolution', 'auto_scale', s, chatmod.relayout);
    tip('Text size is for a 1080p screen and scales with yours (a 4K screen doubles it).');
    sliderF('Background', 'bg_alpha', s, 0, 1);
    sliderF('Background when idle', 'idle_alpha', s, 0, 1);
    sliderI('Fade after (seconds)', 'fade_after', s, 1, 120);

    imgui.Separator();
    imgui.TextDisabled('Start typing with');
    check('Space', 'open_space', s); imgui.SameLine();
    check('/', 'open_slash', s); imgui.SameLine();
    check('Enter', 'open_enter', s);
    tip('Enter also confirms in game menus; it only opens chat when no menu is open.');
    check('Keep the input line open after sending', 'stay_open', s);
    check('Save chat to text files', 'log_to_file', s);
    tip('Ashita\\chatlogs\\xihq\\<character>\\<date>.txt');
end

local function colorsTab(s)
    for _, ch in ipairs(channels.order) do
        local base = s.colors[ch] or channels.info[ch].color;
        local c = { base[1], base[2], base[3] };
        if imgui.ColorEdit3(channels.info[ch].label, c, ImGuiColorEditFlags_NoInputs) then
            s.colors[ch] = { c[1], c[2], c[3] };
            chatmod.relayout();
        end
        if imgui.IsItemDeactivatedAfterEdit() then save(); end
    end
    if imgui.Button('Reset colours') then
        s.colors = T{};
        save();
        chatmod.relayout();
    end
end

local function tabsTab()
    imgui.TextWrapped('Right-click a tab in the chat window to rename it, pick its channels or move it. The + adds one.');
    if imgui.Button('Reset tabs to the defaults') then
        X.settings.chat.tabs_json = '';
        save();
        chatmod.settingsChanged(X.settings.chat);
    end
end

local function cameraTab(c)
    check('Mouselook', 'enabled', c);
    tip('Off gives the game its own mouse camera back.');
    check('Hold the right button to turn the camera', 'rmb', c);
    imgui.Indent();
    check('Turn the character with it', 'turn_char', c);
    tip('Your character faces where the camera looks, as in WoW and XIV.');
    imgui.Unindent();
    check('Drag with the left button to turn it', 'lmb', c);
    tip('A plain left click still targets; it only turns the camera once the mouse moves.');
    imgui.Indent();
    check('Only look around (the character keeps its way)', 'lmb_free', c);
    tip('You keep running the way you were while you look around (auto-run carries you meanwhile).');
    check('Ease back behind the character when you move', 'ease_back', c);
    tip('Let go while running, or start running after looking around: the camera comes back behind you. Off: it stays, and you run where it looks.');
    imgui.Unindent();
    check('Both buttons run forward', 'both_run', c);
    check('The wheel zooms', 'wheel_zoom', c);
    check('Camera collision', 'collide', c);
    tip('The camera comes in front of walls and stays above the ground, as the game\'s own camera does.');
    check('Keep the right button from the game', 'block_game', c);
    tip('Stops the game\'s own drag-to-spin camera from fighting mouselook.');
    check('Keep xihq\'s camera in battle', 'battle_keep', c);
    tip('Off: the game\'s lock-on camera takes over while engaged.');
    check('Keep xihq\'s camera in NPC dialogues', 'event_keep', c);
    tip('Cutscenes still use the game\'s camera; afterwards the view eases back to where it was.');

    imgui.Separator();
    sliderF('Sensitivity', 'sensitivity', c, 0.02, 1.0, '%.2f deg/px');
    check('Invert left/right', 'invert_x', c); imgui.SameLine();
    check('Invert up/down', 'invert_y', c);
    sliderI('Lowest angle', 'pitch_min', c, -85, 0);
    sliderI('Highest angle', 'pitch_max', c, 10, 89);
    sliderF('Closest zoom', 'zoom_min', c, 1, 10, '%.1f');
    sliderF('Farthest zoom', 'zoom_max', c, 10, 40, '%.0f');
    sliderI('Left drag starts after (px)', 'drag_px', c, 2, 30);
end

local function keysTab(k)
    check('Use these keys', 'enabled', k, keys.rebuild);
    tip('Off: the game gets the keyboard as it is.');
    local preset = keys.PRESETS[k.preset] or keys.PRESETS.game;
    imgui.SetNextItemWidth(220);
    if imgui.BeginCombo('Start from', preset.label) then
        for _, name in ipairs(keys.PRESET_ORDER) do
            if imgui.Selectable(keys.PRESETS[name].label, name == k.preset) then keys.usePreset(name); end
        end
        imgui.EndCombo();
    end
    tip('Puts every control back on that layout\'s keys (your changes are cleared).');
    sliderI('Turn speed (degrees a second)', 'turn_rate', k, 60, 360);

    imgui.Separator();
    imgui.TextWrapped('Click a key, then press the one you want. Esc keeps it; Backspace or Delete clears it. Menus, events, and anything with Ctrl or Alt held keep the game\'s own keys.');
    if keys.captureNote then imgui.TextColored({ 1, 0.85, 0.4, 1 }, keys.captureNote); end
    check('Show every control', 'show_all', k);
    tip('Move left / right and Turn left / right are two ways to use the same keys: the list shows the pair your layout uses.');
    local showAll = rawget(k, 'show_all') == true;
    for _, group in ipairs(keys.GROUPS) do
        imgui.Spacing();
        imgui.TextDisabled(group);
        for _, a in ipairs(keys.ACTIONS) do
            if a.group == group and keys.listed(a, showAll) then
                local label = keys.capturing == a.id and 'Press a key...' or dik.name(keys.keyFor(a.id));
                if imgui.Button(label .. '##key_' .. a.id, { 130, 0 }) then keys.startCapture(a.id); end
                imgui.SameLine();
                imgui.Text(a.label);
                local native = a.native and a.native[1];
                if a.own == 'dynamic' and keys.isOwn(a) then
                    imgui.SameLine();
                    imgui.TextDisabled(a.id == 'menu' and '(opens the System menu)' or '(XIHQ: next enemy, Shift: back)');
                elseif native and keys.keyFor(a.id) ~= native then
                    imgui.SameLine();
                    imgui.TextDisabled(('(game: %s%s)'):format(a.shift and 'Shift+' or '', dik.name(native)));
                end
            end
        end
    end
end

---The theme picker, and your themes: make one, its name, the theme it is based on, its colours.
function M.themeSection(u)
    local theme = require('modules.ui.theme');
    local themes = require('modules.ui.themes');
    local imported = theme.importedThemes();
    if imgui.BeginCombo('Theme##xihq_theme', themes.label(u)) then
        for _, c in ipairs(themes.choices(u, theme.imported and imported or nil)) do
            if imgui.Selectable(c[2], rawget(u, 'xiv_theme') == c[1]) then
                u.xiv_theme = c[1];
                M.themeName = nil;
                themes.sync(u);
                save();
            end
        end
        imgui.EndCombo();
    end
    tip("XIV's interface themes, in their textures when imported (and XIV's look on), else in their colours; and yours.");
    if theme.imported and theme.look and not imported[theme.themeId] then
        imgui.TextColored({ 1, 0.85, 0.4, 1 }, "This theme's textures aren't imported yet: Re-import brings them.");
    end
    if imgui.Button('New theme##xihq_themenew') then
        themes.create(u, 'My theme');
        M.themeName = nil;
        themes.sync(u);
        save();
    end
    tip('A theme of your own, made from the one chosen: its colours, and if you like pictures of your own.');
    local _, mine = themes.resolve(u);
    if not mine then return; end
    if not M.themeName or M.themeFor ~= mine then M.themeName, M.themeFor = { mine.name }, mine; end
    imgui.PushItemWidth(200);
    if imgui.InputText('Name##xihq_themename', M.themeName, 33) then
        if themes.rename(u, mine, M.themeName[1]) then themes.sync(u); save(); end
    end
    local base = themes.builtin(mine.base) or themes.BUILTIN[1];
    if imgui.BeginCombo('Based on##xihq_themebase', base.name) then
        for _, b in ipairs(themes.BUILTIN) do
            if imgui.Selectable(b.name, b.id == base.id) then mine.base = b.id; themes.sync(u); save(); end
        end
        imgui.EndCombo();
    end
    imgui.PopItemWidth();
    for _, e in ipairs(themes.EDITABLE) do
        local c = themes.colourOf(mine, e[1]);
        local edit = e[1] == 'bg' and imgui.ColorEdit4 or imgui.ColorEdit3;
        if edit(e[2] .. '##xihq_tc_' .. e[1], c, ImGuiColorEditFlags_NoInputs) then
            if type(mine.colours) ~= 'table' then mine.colours = {}; end
            mine.colours[e[1]] = { c[1], c[2], c[3], c[4] or 1 };
            themes.sync(u);
            save();
        end
    end
    if imgui.Button('Reset colours##xihq_themereset') then mine.colours = {}; themes.sync(u); save(); end
    imgui.SameLine();
    if imgui.Button('Delete theme##xihq_themedel') then
        themes.remove(u, mine.name);
        M.themeName = nil;
        themes.sync(u);
        save();
    end
    imgui.TextWrapped(('Pictures of your own: PNGs in Ashita\\config\\addons\\xihq\\themes\\%s\\, each named as the imported piece it replaces (from xiv\\tex). Then /addon reload xihq.'):format(mine.name));
end

---The FFXIV look: switching it and its typefaces, and importing them from your own FFXIV client.
function M.lookSection(u)
    local theme = require('modules.ui.theme');
    local imp = require('modules.ui.xivimport');
    if theme.imported then
        imgui.TextColored({ 0.55, 0.85, 0.45, 1 }, 'XIV look: imported from your XIV client.');
    else
        imgui.TextColored({ 1, 0.85, 0.4, 1 }, 'XIV look: not imported (windows are drawn in its colours).');
    end
    local look = { rawget(u, 'xiv_look') ~= false };
    if imgui.Checkbox("XIV's look", look) then
        u.xiv_look = look[1];
        theme.useLook(look[1]);
        save();
    end
    tip("Windows, bars and buttons in XIV's own textures, imported from your XIV client. Off (or not imported): drawn by XIHQ in XIV's colours.");
    local fonts = { rawget(u, 'xiv_fonts') ~= false };
    if imgui.Checkbox("XIV's typefaces", fonts) then u.xiv_fonts = fonts[1]; save(); end
    tip("Titles, labels, text and numbers in XIV's own typefaces, imported with the look. Apart from the look: either can be on alone. Off (or not imported): Segoe UI.");
    M.themeSection(u);
    local text, enabled, line = imp.view(theme.imported);
    if imgui.Button(text .. '##xihq_xivimport') and enabled then imp.press(rawget(u, 'xiv_dir')); end
    tip("Copies the interface textures and typefaces from your own XIV client into Ashita\\config\\addons\\xihq\\xiv, in the background; the look changes when it is done. Nothing from XIV is part of XIHQ.");
    M.xivDir = M.xivDir or { tostring(rawget(u, 'xiv_dir') or '') };
    imgui.PushItemWidth(260);
    if imgui.InputTextWithHint('XIV folder##xihq_xivdir', 'Found by itself', M.xivDir, 260) then
        u.xiv_dir = imp.cleanDir(M.xivDir[1]);
        save();
    end
    imgui.PopItemWidth();
    tip("XIV's game folder (the one with sqpack in it), if the import can't find it by itself. Empty: found by itself.");
    if line then
        local cols = { dim = { 0.7, 0.7, 0.7, 1 }, good = { 0.55, 0.85, 0.45, 1 }, bad = { 0.95, 0.45, 0.40, 1 } };
        imgui.PushStyleColor(ImGuiCol_Text, cols[line[2]] or cols.dim);
        imgui.TextWrapped(line[1]);
        imgui.PopStyleColor();
    end
end

local function windowsTab(u)
    local ui = M.ui;
    local function changed() if M.uiChanged then M.uiChanged(); end end
    check("XIHQ's windows", 'enabled', u, changed);
    tip("Character, Inventory, Actions, the main menu, hotbars, HP/MP/TP, target and party. Off: the game's own menus.");
    -- sizes, as FFXIV's: a base step for the screen, a default size, and each HUD element's own (HUD Layout)
    local STEP_NAMES = { [0] = 'Auto (by screen height)', [100] = '100% (HD)', [150] = '150% (Full HD)', [200] = '200% (WQHD)', [300] = '300% (4K)' };
    local cur = tonumber(u.base_step) or 0;
    if imgui.BeginCombo('Base size', STEP_NAMES[cur] or STEP_NAMES[0]) then
        for _, v in ipairs({ 0, 100, 150, 200, 300 }) do
            if imgui.Selectable(STEP_NAMES[v], v == cur) then u.base_step = v; save(); end
        end
        imgui.EndCombo();
    end
    tip('Sharpest at the step for your screen: 150% is a 1080p screen, 300% a 4K one. Auto follows the screen\'s height.');
    sliderF('Default size', 'scale', u, 0.6, 1.6, '%.2f');
    tip('Every window, and every HUD element without a size of its own.');
    if imgui.Button('Apply to every HUD element') then
        for _, st in pairs(u.windows or {}) do st.size = nil; end
        save();
    end
    tip("Clears the sizes given in HUD Layout, so all of it is the default size.");
    if imgui.Button('HUD Layout...') then require('modules.ui.hudlayout').open(); end
    tip('Move and size the bars, party list, hotbars, menu bar and minimap; four layouts to switch between.');
    check("'-' opens the System menu", 'own_menu', u, changed);
    tip("Off: '-' is the game's own main menu again. It is always in the System menu too: Original Main Menu.");
    check('Tab cycles enemies (Shift+Tab: back)', 'tab_target', u, changed);
    tip('Nearest first, only those on screen and in reach. Off: Tab is the game\'s own.');
    check('Click someone to target them', 'click_target', u, changed);
    tip('At once, without waiting on the game. A click on a player or NPC you have targeted acts on them (as the game does).');
    check('NPC dialogue in its own box', 'talk', u);
    tip("During events, what NPCs say shows in a box at the bottom, as in XIV, instead of the game's log. Click it (or press Enter) to go on.");
    check('Hide during events and cutscenes', 'hide_in_events', u);
    check("Show the game's own HUD", 'native_hud', u);
    tip("The game's own HUD too: its party list, status icons, target window, cast bar and compass under XIHQ's, its macro palette, item info, top bar and connection icon. Off: each is hidden while XIHQ does its job.");
    check('Fade out while changing zones', 'zone_fade', u);
    tip('The windows, HUD, hotbars and chat fade out as you leave a zone and back in once you are in the next (chat lines that come meanwhile are kept).');
    check('Zone name as you arrive', 'zone_title', u);
    tip('The zone and its region as a large title over the scene, as XIV shows them.');
    if u.zone_title ~= false then
        sliderF('Seconds it stays', 'zone_title_secs', u, 1, 15, '%.1f s');
    end
    check('Lock hotbars (no dragging off)', 'lock', u);
    imgui.Separator();
    M.lookSection(u);
    imgui.TextWrapped('HUD Layout (/xihq hudlayout) moves and sizes the bars, target and party list. If XIUI is loaded too, turn off its party list, target bar and hotbars (or /addon unload xiui).');
end

function M.draw(scale)
    if not M.open[1] then return; end
    local s = X.settings.chat;
    local pushed = pcall(imgui.PushFont, nil, math.floor(14 * scale + 0.5));
    imgui.SetNextWindowSize({ 420 * scale, 0 }, ImGuiCond_FirstUseEver);
    if imgui.Begin('XIHQ settings###xihq_config', M.open, ImGuiWindowFlags_AlwaysAutoResize) then
        if imgui.BeginTabBar('##xihq_cfgtabs') then
            local function sel(name) return M.pick == name and ImGuiTabItemFlags_SetSelected or 0; end
            local chatSel, keysSel = sel('Chat'), sel('Keybind');
            M.pick = nil;
            if imgui.BeginTabItem('Chat', nil, chatSel) then chatTab(s); imgui.EndTabItem(); end
            if imgui.BeginTabItem('Colours') then colorsTab(s); imgui.EndTabItem(); end
            if imgui.BeginTabItem('Tabs') then tabsTab(); imgui.EndTabItem(); end
            if imgui.BeginTabItem('Camera') then cameraTab(X.settings.camera); imgui.EndTabItem(); end
            if imgui.BeginTabItem('Keys', nil, keysSel) then keysTab(X.settings.keys); imgui.EndTabItem(); end
            if imgui.BeginTabItem('Windows') then windowsTab(X.settings.ui); imgui.EndTabItem(); end
            imgui.EndTabBar();
        end
    end
    imgui.End();
    if pushed then imgui.PopFont(); end
end

return M;
