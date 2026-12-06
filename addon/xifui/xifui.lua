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
local camera   = require('modules.camera.init');
local keys     = require('modules.keys.init');
local gamestate = require('lib.gamestate');
local config   = require('modules.config');
local debug    = require('lib.debug');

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
    camera = T{
        enabled      = true,
        sensitivity  = 0.10,    -- degrees the camera turns per pixel of mouse movement
        invert_x     = false,
        invert_y     = false,
        rmb          = true,    -- hold the right button to turn the camera
        turn_char    = true,    -- the right button turns the character with the camera
        lmb          = true,    -- drag with the left button to turn it (a plain click still targets)
        lmb_free     = true,    -- the left button only looks around: the character keeps its way
        ease_back    = true,    -- letting go of the left button eases the view back behind the character
        drag_px      = 6,       -- how far a left press moves before it becomes a drag
        both_run     = true,    -- both buttons run forward
        block_game   = true,    -- keep the right button from the game's own drag-to-spin camera
        pitch_min    = -60,     -- lowest camera angle (degrees below level)
        pitch_max    = 75,
        wheel_zoom   = true,    -- the mouse wheel zooms the camera in and out
        collide      = true,    -- keep the game's camera collision, and the camera above the ground
        zoom_min     = 1.5,
        zoom_max     = 30,
        version      = 1,       -- settings layout (camera.init brings older ones up to date)
    },
    keys = T{
        enabled      = true,
        preset       = 'game',  -- 'game' (the game's own keys) or 'wow' (A/D turn, Q/E strafe)
        turn_rate    = 180,     -- degrees a second for Turn left / Turn right
        binds        = T{},     -- keys you changed: control id -> DirectInput key (0: none)
    },
};

local xui = { settings = settings.load(defaults) };

local function save() settings.save(); end

settings.register('settings', 'xifui_settings_update', function (s)
    if s ~= nil then
        xui.settings = s;
        chatmod.settingsChanged(s.chat);
        camera.settingsChanged(s.camera);
        keys.settingsChanged(s.keys);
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
    if camera.init(xui.settings.camera) then save(); end
    keys.init(xui.settings.keys, save);
    -- Keyboard turning goes through the camera; the right button makes Turn strafe instead. With mouselook
    -- off there is no camera to turn, so Turn runs sideways the game's way.
    camera.turnInput = function ()
        return keys.turnAxis * math.rad(xui.settings.keys.turn_rate or 180);
    end
    keys.steering = function () return camera.steering() or not xui.settings.camera.enabled; end
    -- Game menus and events read the same keys (A/D move a menu's cursor): leave the keyboard to them.
    local lastWhy;
    keys.bypass = function ()
        local m = gamestate.menu();
        local why = gamestate.event() and 'an event' or ((m ~= '' and m ~= 'playermo') and ('menu "' .. m .. '"') or nil);
        if debug.on and why ~= lastWhy then debug.log('keys: %s', why and ('left to the game: ' .. why) or 'remapped again'); end
        lastWhy = why;
        return why ~= nil;
    end
    config.init(xui, save, chatmod);
end);

ashita.events.register('unload', 'xifui_unload', function ()
    chatmod.unload();
    camera.unload();
    settings.save();
end);

ashita.events.register('text_in', 'xifui_text_in', function (e)
    chatmod.text_in(e);
end);

ashita.events.register('key', 'xifui_key', function (e) chatmod.key(e); end);
ashita.events.register('key_data', 'xifui_key_data', function (e)
    chatmod.key_data(e);
    if not e.blocked then keys.key_data(e); end
end);
ashita.events.register('key_state', 'xifui_key_state', function (e)
    chatmod.key_state(e);
    keys.key_state(e);
    camera.key_state(e);
end);
ashita.events.register('mouse', 'xifui_mouse', function (e) camera.mouse(e); end);
ashita.events.register('packet_in', 'xifui_packet_in', function (e) camera.packet_in(e); end);

ashita.events.register('d3d_beginscene', 'xifui_beginscene', function (backBuffer) camera.beginScene(backBuffer); end);
ashita.events.register('d3d_endscene', 'xifui_endscene', function (backBuffer) camera.endScene(backBuffer); end);

ashita.events.register('d3d_present', 'xifui_present', function ()
    local scale = uiScale();
    camera.update();
    chatmod.draw(scale);
    config.draw(scale);
end);

local function help()
    say('/xifui - opens the settings.');
    say('/xifui chat on|off - turns the chat window on or off (off gives the game its log back).');
    say('/xifui native on|off - hides or shows the game\'s own chat log while the window is on.');
    say('/xifui menu - prints the open game menu\'s name (for troubleshooting).');
    say('/xifui camera on|off - mouselook: hold the right button (or drag the left) to turn the camera.');
    say('/xifui keys wow|game - movement keys: WoW style (A/D turn, Q/E strafe) or the game\'s own.');
    say('/xifui debug - logs keys and camera to Ashita\\logs\\xifui-debug.log (for troubleshooting).');
    say('/xifui camtrace [seconds] - logs what the game does to the camera every frame (for troubleshooting).');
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
        debug.on = not debug.on;
        say('Debugging ' .. (debug.on and 'on: writing Ashita\\logs\\xifui-debug.log.' or 'off.'));
        debug.log('debug on');
        if debug.on then camera.debugStarted(); end
    elseif args[2]:any('camera') and args[3] then
        xui.settings.camera.enabled = args[3]:any('on', '1', 'true');
        camera.settingsChanged(xui.settings.camera);
        save();
        say('Mouselook ' .. (xui.settings.camera.enabled and 'on.' or 'off: the game\'s own mouse camera is back.'));
    elseif args[2]:any('keys') and args[3] and args[3]:any('wow', 'game') then
        keys.usePreset(args[3]:lower());
        say('Keys: ' .. keys.PRESETS[args[3]:lower()].label .. '. Change any of them in /xifui, Keys.');
    elseif args[2]:any('camtrace') then
        if not debug.on then debug.on = true; say('Debugging on: writing Ashita\\logs\\xifui-debug.log.'); end
        camera.startTrace(tonumber(args[3] or '') or 5);
        say('Logging the camera every frame for ' .. (tonumber(args[3] or '') or 5) .. ' seconds.');
    elseif args[2]:any('facetest') then
        if not debug.on then debug.on = true; say('Debugging on: writing Ashita\\logs\\xifui-debug.log.'); end
        say(camera.faceTest());
    elseif args[2]:any('menu') then
        say(('Open menu: "%s"'):fmt(require('lib.gamestate').menu()));
    else
        help();
    end
end);
