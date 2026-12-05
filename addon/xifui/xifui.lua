--[[
* xifui - a modern interface for XI: Forever Offline.
* Phase 1: chat. A tabbed chat window with channel filters, timestamps, history and name completion
* that takes over from the game's chat log.
*
* Load it last (after other add-ons that change or filter chat), so it shows what they leave.
--]]

addon.name    = 'xifui';
addon.author  = 'NaturalGhast';
addon.version = '0.1.0';
addon.desc    = 'A modern interface: tabbed chat with channels, history and scaling.';
addon.link    = 'https://github.com/NaturalGhast/xifui';

require('common');
local chat     = require('chat');
local settings = require('settings');
local imgui    = require('imgui');
local chatmod  = require('modules.chat.init');
local config   = require('modules.config');

local defaults = T{
    chat = T{
        enabled      = true,
        hide_native  = true,    -- take lines out of the game's log
        native_npc   = true,    -- but leave NPC dialogue there too (events wait on it)
        use_original = true,    -- show lines as the game sent them, before other add-ons edit them
        timestamps   = true,
        ts_format    = '%H:%M',
        font_file    = 'C:\\Windows\\Fonts\\segoeui.ttf',
        font_size    = 15,      -- at 1080p; grows with the screen when auto_scale is on
        auto_scale   = true,
        shadow       = true,
        bg_alpha     = 0.60,
        idle_alpha   = 0.15,
        fade_after   = 12,
        open_space   = true,
        open_slash   = true,
        open_enter   = false,
        stay_open    = false,
        log_to_file  = false,
        keep_lines   = 3000,
        channel      = 'say',
        tabs_json    = '',
        colors       = T{},
    },
};

local xui = { settings = settings.load(defaults) };

local function save() settings.save(); end

settings.register('settings', 'xifui_settings_update', function (s)
    if s ~= nil then
        xui.settings = s;
        chatmod.settingsChanged(s.chat);
        chatmod.loadFont();
    end
    settings.save();
end);

local function say(msg)
    print(chat.header(addon.name):append(chat.message(msg)));
end

local function uiScale()
    local io = imgui.GetIO();
    local h = (io and io.DisplaySize and io.DisplaySize.y) or 1080;
    if h <= 0 then h = 1080; end
    return h / 1080;
end

ashita.events.register('load', 'xifui_load', function ()
    chatmod.init(xui.settings.chat, save);
    chatmod.loadFont();
    config.init(xui, save, chatmod);
end);

ashita.events.register('unload', 'xifui_unload', function ()
    chatmod.unload();
    settings.save();
end);

ashita.events.register('text_in', 'xifui_text_in', function (e)
    chatmod.text_in(e);
end);

ashita.events.register('key', 'xifui_key', function (e) chatmod.key(e); end);
ashita.events.register('key_data', 'xifui_key_data', function (e) chatmod.key_data(e); end);
ashita.events.register('key_state', 'xifui_key_state', function (e) chatmod.key_state(e); end);

ashita.events.register('d3d_present', 'xifui_present', function ()
    local scale = uiScale();
    chatmod.draw(scale);
    config.draw(scale);
end);

local function help()
    say('/xifui - opens the settings.');
    say('/xifui chat on|off - turns the chat window on or off (off gives the game its log back).');
    say('/xifui native on|off - hides or shows the game\'s own chat log while the window is on.');
    say('/xifui menu - prints the open game menu\'s name (for troubleshooting).');
    say('/xifui debug - logs key presses to Ashita\\logs\\xifui-debug.log (for troubleshooting).');
end

ashita.events.register('command', 'xifui_command', function (e)
    local args = e.command:args();
    if #args == 0 or not args[1]:any('/xifui', '/xui') then return; end
    e.blocked = true;

    local s = xui.settings.chat;
    if #args == 1 or args[2]:any('config', 'settings') then
        config.toggle();
    elseif args[2]:any('help') then
        help();
    elseif args[2]:any('chat') and args[3] then
        s.enabled = args[3]:any('on', '1', 'true');
        save();
        say('Chat window ' .. (s.enabled and 'on.' or 'off: the game\'s chat log is back.'));
    elseif args[2]:any('native') and args[3] then
        s.hide_native = args[3]:any('off', '0', 'false');
        save();
        say('The game\'s chat log is ' .. (s.hide_native and 'hidden.' or 'shown.'));
    elseif args[2]:any('debug') then
        chatmod.debug = not chatmod.debug;
        say('Key debugging ' .. (chatmod.debug and 'on: writing Ashita\\logs\\xifui-debug.log.' or 'off.'));
        chatmod.dbg('debug on');
    elseif args[2]:any('menu') then
        say(('Open menu: "%s"'):fmt(require('lib.gamestate').menu()));
    else
        help();
    end
end);
