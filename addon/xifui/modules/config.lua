--[[
* xifui - the settings window (/xifui).
--]]

local imgui    = require('imgui');
local channels = require('modules.chat.channels');

local M = { open = { false } };
local X, save, chatmod;

local TS_FORMATS = { '%H:%M', '%H:%M:%S', '%I:%M %p', '[%H:%M]', '[%H:%M:%S]' };

function M.init(xui, saveFn, chatModule)
    X, save, chatmod = xui, saveFn, chatModule;
end

function M.toggle() M.open[1] = not M.open[1]; end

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
    tip('Ashita\\chatlogs\\xifui\\<character>\\<date>.txt');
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
    tip('Your character faces where the camera looks, as in WoW and FFXIV.');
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

function M.draw(scale)
    if not M.open[1] then return; end
    local s = X.settings.chat;
    local pushed = pcall(imgui.PushFont, nil, math.floor(14 * scale + 0.5));
    imgui.SetNextWindowSize({ 420 * scale, 0 }, ImGuiCond_FirstUseEver);
    if imgui.Begin('xifui settings###xifui_config', M.open, ImGuiWindowFlags_AlwaysAutoResize) then
        if imgui.BeginTabBar('##xifui_cfgtabs') then
            if imgui.BeginTabItem('Chat') then chatTab(s); imgui.EndTabItem(); end
            if imgui.BeginTabItem('Colours') then colorsTab(s); imgui.EndTabItem(); end
            if imgui.BeginTabItem('Tabs') then tabsTab(); imgui.EndTabItem(); end
            if imgui.BeginTabItem('Camera') then cameraTab(X.settings.camera); imgui.EndTabItem(); end
            imgui.EndTabBar();
        end
    end
    imgui.End();
    if pushed then imgui.PopFont(); end
end

return M;
