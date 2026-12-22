--[[
* XIHQ - a modern interface for XI: Forever Offline.
* Phase 1: chat. A tabbed chat window with channel filters, timestamps, history and name completion
* that takes over from the game's chat log.
*
* Load it last (after other add-ons that change or filter chat), so it shows what they leave.
--]]

addon.name    = 'xihq';
addon.author  = 'NaturalGhast';
addon.version = '0.9.5.9';
addon.desc    = 'A XIV-style interface for XI: windows, hotbars, mouselook, chat and a HUD you lay out.';
addon.link    = 'https://github.com/NaturalGhast/xihq';

require('common');
-- Safe mode (lib/safemode): /xihq safe on, Shift held as it loads, or a last load that never finished (the game
-- froze or crashed). Nothing else of XIHQ is loaded then; so too on an Ashita before 4.3.
local safemode = require('lib.safemode');
if safemode.start().active then
    safemode.inert();
    return;
end
local chat     = require('chat');
local settings = require('settings');
local imgui    = require('imgui');
local chatmod  = require('modules.chat.init');
local camera   = require('modules.camera.init');
local lock     = require('modules.camera.lock');
local keys     = require('modules.keys.init');
local ui       = require('modules.ui.init');
local targeting = require('modules.targeting.init');
local ffi      = require('ffi');
local gamestate = require('lib.gamestate');
local config   = require('modules.config');
local debug    = require('lib.debug');
local beat     = require('lib.beat');   -- /xihq debug beat: each part's name as it starts, for a hang
-- a part that crashes the game's frame (an address this game build or setup doesn't have): that part off, or all of
-- XIHQ with the game's own UI back (lib/failsafe). Every event but unload and command steps aside once it has, and
-- once the unload has begun (failsafe.stop): Ashita unloads on its own thread while the game's goes on drawing, and a
-- frame after it hid the cursor the unload had given back (XI Forever and retail, 2026-12-11).
local failsafe = require('lib.failsafe');
failsafe.install();
failsafe.gate = true;   -- nothing of the game's hidden until XIHQ draws its own
failsafe.markOf = function () return beat.frameMark; end
-- Lua's memory (lib/memwatch): a part that grows it a lot in one call is logged; near the end of it, XIHQ stops
-- rather than LuaJIT running out halfway through a frame (that takes the game's Present down with it)
local memwatch = require('lib.memwatch');
memwatch.sys.log = function (fmt, ...) require('lib.safemode').log(fmt, ...); end
failsafe.mem = memwatch;
-- /xihq perf: each part's milliseconds a frame (lib/perf), timed in failsafe's pcall while it runs
local perf = require('lib.perf');
perf.where = failsafe.where;
perf.sys.log = function (line) require('lib.debug').always('%s', line); end
failsafe.perf = perf;
-- the game's address space budgeted (lib/memwatch M.room): no big loads between zones
memwatch.sys.zoning = function ()
    local z = package.loaded['modules.ui.zoning'];
    return z ~= nil and z.zoning() == true;
end
memwatch.sys.say = function (text)
    print(require('chat').header('XIHQ'):append(require('chat').message(text)));
end
do
    local reg = ashita.events.register;
    ashita.events.register = function (ev, name, fn) return reg(ev, name, failsafe.guard(ev, fn)); end
end
local jumpprobe = require('modules.jump.probe');
local jump     = require('modules.jump.init');
local gate     = require('modules.unsupported');
local hideall  = require('modules.ui.hideall');   -- Ctrl+Z: all of XIHQ hidden for a screenshot

local defaults = T{
    classic      = false,   -- all of XIHQ off (Ctrl+Shift+X, /xihq off): the game's own UI, camera, keys, chat
    classic_was  = T{},     -- what was on before, to turn back on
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
        shadow_style = 'glyph', -- 'glyph': under each letter; 'band': one soft bar behind each line (cheaper)
        bg_alpha     = 0.60,
        idle_alpha   = 0.15,
        fade_after   = 12,
        open_space   = false,   -- Space jumps
        open_slash   = true,
        open_enter   = true,    -- (with a target, Enter is the game's: talk, act)
        jump_moved   = false,   -- set once Space has gone to Jump and chat to Enter (older settings move over once)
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
        block_game   = true,    -- (no longer read: the game's drag-to-spin is always off with XIHQ on, camera/native)
        edge_pan_was = 0,       -- 1: the game's Screen Edge Panning was on; XIHQ keeps it off while on (camera/native)
        pitch_min    = -60,     -- lowest camera angle (degrees below level)
        pitch_max    = 75,
        wheel_zoom   = true,    -- the mouse wheel zooms the camera in and out
        collide      = true,    -- keep the game's camera collision, and the camera above the ground
        pivot        = 'game',  -- the camera orbits the game's own look-at ('game') or the character ('char')
        pivot_set    = false,   -- pivot was chosen (/xihq camfeel pivot): an old default 'char' is not
        give         = true,    -- the camera falls back a little with a run, and eases at starts and stops
        event_keep   = true,    -- keep XIHQ's camera in plain NPC dialogues (cutscenes stay the game's)
        battle_keep  = true,    -- keep XIHQ's camera while the game locks on (engaged); off: the game's battle camera
        steer        = 'autorun', -- right-button runs: with auto-run straight where it looks, or 'keys' (the game's)
        smooth       = 0.1,     -- seconds the point the camera orbits takes to follow the character's surges (0: pinned)
        height       = 0,       -- yalms the point the camera orbits is raised (or lowered, -1 to 1.5)
        zoom_min     = 1.5,
        zoom_max     = 30,
        version      = 1,       -- settings layout (camera.init brings older ones up to date)
    },
    jump = T{   -- (the jump's height, timing and landing are designer-tuned in modules/jump, not settings)
        enabled      = true,    -- Space jumps (off: no jump, and Space opens the chat line)
        emote_anim   = true,    -- jumps play the game's /jump emote too (standing only; its hop held in place)
        emote_set    = false,   -- emote_anim was chosen (/xihq jump emote on|off): an old default off is not
    },
    keys = T{
        enabled      = true,
        preset       = 'game',  -- 'game' (the game's own keys) or 'wow' (A/D turn, Q/E strafe)
        turn_rate    = 180,     -- degrees a second for Turn left / Turn right
        binds        = T{},     -- keys you changed: control id -> DirectInput key (0: none)
        show_all     = false,   -- the list of keys shows both Move and Turn pairs (not only the layout's)
        block_imgui_tab = true, -- Ctrl+Tab kept from ImGui's own window switcher (off: it opens with Ctrl+Tab targeting)
    },
    ui = T{
        enabled        = true,  -- XIHQ's own windows (Character, Inventory, Actions, hotbars, ...)
        scale          = 1.0,
        own_menu       = true,  -- '-' opens the System menu instead of the game's main menu
        base_step      = 0,     -- 0: grows with the screen; 100/150/200/300: as XIV's UI scale (100% = 1080p)
        hud_layout     = 1,     -- the HUD layout in use (1-4)
        hud_layouts    = T{},   -- saved HUD layouts: [n] = { [element] = { x, y, size, open } }
        map_quality    = 'medium', -- zone maps' size (lib/maps M.QUALITY): low, medium, high
        tab_target     = true,  -- (before 0.9.5.4: off was the game's Tab; now game_target: targeting.migrate)
        game_target    = false, -- the game's own targeting on Tab and the D-pad's left / right
        tab_self       = false, -- Tab with nothing targeted starts on yourself (else the nearest)
        pad_self       = false, -- the D-pad's left / right the same
        -- Tab's filters (modules/targeting KINDS): a for Tab (monsters), b for Tab with the modifier (everything)
        tab_a_mob = true,  tab_a_npc = false, tab_a_object = false, tab_a_player = false, tab_a_party = false, tab_a_pet = false,
        tab_b_mob = true,  tab_b_npc = true,  tab_b_object = true,  tab_b_player = true,  tab_b_party = true,  tab_b_pet = true,
        tab_fallback   = true,  -- nothing in a filter's range: the other filter's list (modules/targeting cycleList)
        tab_asked      = false, -- the "Tab targeting" question was answered (modules/ui/tabask): once a character
        confirm_target = false, -- "Use Confirm keybind": Confirm (Enter) interacts with the target (modules/ui/interact)
        confirm_asked  = false, -- the first load's question about it was answered (modules/ui/confirmask)
        confirm_migrated = false, -- a Confirm key picked before 0.9.3 turned it on, once (confirmask.migrate)
        menu_report    = false, -- uncovered game menus offered as GitHub issues (modules/ui/menugap)
        menu_report_asked = false, -- the first load's question about it was answered
        menu_offered   = T{},   -- menus offered for a report: [name] = true (each offered once)
        click_target   = true,  -- a click on someone targets them at once
        click_self     = false, -- a click in the world can land on your own character (else on who's behind you)
        rclick_self    = false, -- a right-click on yourself opens your menu (left clicks as click_self says)
        rclick_favs    = T{},   -- right-click Magic / Abilities / Items favorites: [kind_id] = true (first, starred)
        rclick_mode    = 'interact', -- a right-click on something: 'interact' (acts) or 'menu' (XIHQ's menu); Shift: the other
        rclick_asked   = false, -- the first load's question about it was answered (modules/ui/rclickask): once a character
        ashita_binds   = T{},   -- Ashita binds on XIHQ's keys answered (modules/ui/bindask): [key|bind] = 'always' | 'keep'
        hide_in_events = true,
        own_name       = 'always',  -- your name over your head: 'always', 'cutscenes' (hidden in them) or 'never'
        cutscene_names = true,  -- NPCs', players' and pets' names over their heads in cutscenes (false: hidden)
        native_hud     = false, -- the game's own HUD pieces drawn too (off: hidden where XIHQ's own take their place)
        zone_fade      = true,  -- the UI (not the chat) fades out as you leave a zone, back once you're in the next
        zone_title     = true,  -- the zone's name (and its region) and a spinner over the loading screen
        zone_title_after = 1,   -- seconds the name stays once you're in
        gains_items    = true,  -- pop-ups for items obtained (modules/ui/gains)
        gains_gil      = true,  -- ... gil
        gains_exp      = true,  -- ... EXP, limit and capacity points, levels
        gains_merits   = true,  -- ... merit and job points
        gains_for      = 4,     -- seconds each stays
        esc_menu       = true,  -- Esc with nothing open or targeted opens the System menu
        help_pictures  = true,  -- the Help Guide's pictures, downloaded as they come into view (off: links)
        hide_equipped  = false, -- the inventory leaves out what you're wearing
        bag_view       = 'grid', -- the bag windows: 'grid' or 'list' (a window's own: bag_views)
        auto_stack     = false, -- part stacks merged when nothing else is going on (modules/ui/itemsort)
        ah_filter      = T{},   -- the Auction House's Browse filters (modules/ui/ahfilter)
        talk           = true,  -- NPC dialogue in an FFXIV-style box instead of the game's log
        xiv_fonts      = true,  -- text in FFXIV's typefaces, when imported from your FFXIV client
        xiv_look       = true,  -- windows in FFXIV's own textures, when imported (off: drawn in its colours)
        xiv_dir        = '',    -- FFXIV's game folder for the import ('': found by itself)
        xiv_theme      = 'dark', -- the theme: dark, light, classic, clearblue, ... or 'user:<name>' (one of xiv_themes)
        xiv_themes     = T{},   -- your themes: { name, base, colours = { accent, bg, text, hp, mp, tp } }
        lock           = false, -- hotbar slots can't be dragged off
        windows        = T{},   -- which are open and where
        hotbar         = T{},   -- what is on the hotbars
        macros         = T{},   -- your macros: m1, m2, ... = { name, text, folder }
        macro_folders  = T{},   -- your macro folders, in order (General, always first, is not listed)
        target_arrow   = true,  -- an arrow over the target's head
        target_ring    = true,  -- a ring on the ground round the target
        target_self_ring = false, -- a ring under yourself too
        target_mark_size = 1.0, -- the markers' size (0.5-2)
        target_mark_alpha = 0.9, -- their opacity (0.1-1)
    },
    -- other add-ons that clash with XIHQ (XIUI, Minimap, ...; modules/others)
    others = T{
        ask    = true,    -- asked about when XIHQ loads beside them
        always = false,   -- turned off whenever XIHQ loads, without asking
    },
    -- movement and camera modes on another server than XI: Forever Offline's (modules/unsupported)
    unsupported = T{
        asked    = false,   -- the prompt was answered
        movement = false,   -- turned on there, warned
        camera   = false,
    },
    pad = T{   -- a gamepad (modules/pad): controller mode, its buttons, the cross hotbar
        enabled    = true,    -- controller mode starts once a pad's button is pressed (off: the pad is the game's)
        binds      = T{},     -- controls you moved: id -> button ('l1+x'; '' for none)
        -- invert_x / invert_y: the right stick's left / right, up / down turned over for the camera; on unless
        -- set false (no default here, so a choice made stays)
    },
    -- updates from GitHub's releases (lib/update)
    updates = T{
        check      = true,    -- once a day, a while after load
        auto       = false,   -- installed by itself
        prerelease = true,    -- betas count (on while XIHQ is in beta)
    },
    -- /wiki (lib/wiki): which wiki the browser opens
    wiki = T{
        site       = 'auto',      -- auto (the server's: lib/wiki), classic, bg, ffxiclopedia, horizon or custom
        custom_url = '',          -- a page's address, {title} where the title goes
        custom_api = '',          -- its api.php (empty: the browser only)
    },
};

-- Before 0.9.0 XIHQ was xifui: its settings folder is copied over (never moved) before they're read.
local rename = require('lib.rename');
local renamed, renamedWhat = 'none', nil;
do
    local ok, r, what = pcall(rename.copyFolder, AshitaCore:GetInstallPath() .. 'config\\addons\\');
    if ok then renamed, renamedWhat = r, what; else renamed, renamedWhat = 'failed', r; end
end

local xui = { settings = settings.load(defaults) };
pcall(rename.renameKeys, xui.settings);
pcall(require('modules.ui.confirmask').migrate, xui.settings);   -- (saved with the rest at load)
pcall(require('modules.targeting.init').migrate, xui.settings);   -- Tab cycles targets off: the game's targeting

-- (the file as Ashita's settings library writes it, without its ~13 MB of strings a save: lib/settingsave;
-- Ashita's own save if that can't)
local function save()
    local okS, done = pcall(require('lib.settingsave').save, settings, 'settings', addon and addon.name);
    if not (okS and done) then settings.save(); end
end
require('lib.maps').qualityOf = function () return xui.settings.ui.map_quality; end
local classicNotice;   -- says so when XIHQ comes up off (classic mode); set below, after say

settings.register('settings', 'xihq_settings_update', function (s)
    if s ~= nil then
        pcall(rename.renameKeys, s);   -- names inside the settings from before 0.9.0 (lib/rename)
        pcall(require('modules.ui.confirmask').migrate, s);   -- a Confirm key picked before 0.9.3: on
        pcall(require('modules.targeting.init').migrate, s);  -- Tab cycles targets off: the game's targeting
        xui.settings = s;
        pcall(gate.settingsChanged, s);   -- (its modes: before the camera and keys take theirs)
        chatmod.settingsChanged(s.chat);
        camera.settingsChanged(s.camera);
        keys.settingsChanged(s.keys);
        ui.settingsChanged(s.ui);
        targeting.enabled = s.ui.enabled and s.ui.click_target;
        pcall(function () require('modules.ui.interact').enabled = targeting.enabled; end);
        pcall(jump.configure, s.jump);   -- (the character's /jump emote choice)
        chatmod.loadFont();
        xui.applyClassic();
        classicNotice();   -- another character's settings: off there too, say so
        pcall(require('modules.others').settingsChanged, s);
        pcall(require('modules.ui.welcome').settingsChanged, s);
        pcall(require('modules.ui.autoimport').settingsChanged, s);
        pcall(require('modules.pad.wire').settingsChanged, s);
        pcall(require('modules.ui.confirmask').reset);
        pcall(require('modules.ui.tabask').reset);
        pcall(require('modules.ui.rclickask').reset);
        pcall(require('modules.ui.bindask').reset);
        pcall(require('modules.ui.menugap').reset);
        pcall(require('modules.ui.prompts').reset);   -- (the defaults at logout too) settled again before any asks
    end
    save();
end);

local function say(msg)
    print(chat.header('XIHQ'):append(chat.message(msg)));
end

-- the test driver (modules/testdrive): debug only, left out of release zips, so it may not be here
local okTd, testdrive = pcall(require, 'modules.testdrive.init');
if not okTd then testdrive = nil; else
    testdrive.sys.say = say;
    testdrive.sys.classic = function () return rawget(xui.settings, 'classic') == true; end
    pcall(testdrive.boot);   -- on at load: its marker
end

-- Classic mode is kept per character across reloads, so XIHQ can load switched off with nothing of its own
-- on screen. Said once for each character's settings it comes up off in.
local noticed;
classicNotice = function ()
    if rawget(xui.settings, 'classic') ~= true or noticed == xui.settings then return; end
    noticed = xui.settings;
    local ok, key = pcall(function () return require('modules.keys.dik').name(keys.keyFor('xihq_toggle')); end);
    say('XIHQ is off (classic mode), so the game\'s own UI is showing. /xihq on'
        .. ((ok and key and key ~= '') and (' or ' .. key) or '') .. ' turns it on.');
end

-- ---------------------------------------------------------------- all of XIHQ off (classic UI) and on

local classic = require('modules.classic');

---Classic mode on what has no 'enabled' of its own: Space jump, the game's view of the mouse buttons, keys
---kept over windows, what waited to be done for the game (modules/classic).
function xui.applyClassic()
    classic.apply(xui.settings, {
        jump = jump, buttons = require('modules.camera.buttons'), keypass = require('lib.keypass'),
        keys = keys, chat = chatmod, interact = require('modules.ui.interact'), targeting = targeting,
    });
end

---Puts each part's settings into effect (after its 'enabled' changed).
local function applyParts()
    local s = xui.settings;   -- (the chat window reads its 'enabled' as it goes)
    debug.log('classic: camera');
    camera.settingsChanged(s.camera);
    debug.log('classic: keys');
    keys.rebuild();
    targeting.enabled = s.ui.enabled and s.ui.click_target;
    pcall(function () require('modules.ui.interact').enabled = targeting.enabled; end);
    debug.log('classic: windows');
    pcall(ui.ownWindows, s.ui);
    debug.log('classic: jump, buttons, keys held, chat');
    xui.applyClassic();
end

---All of XIHQ off (true: the game's own menus, controls, camera and chat log, as without XIHQ: Space,
---Tab, the mouse buttons and the keys are the game's) or back on (each part as it was). Kept across
---reloads. The on/off key stays XIHQ's.
function xui.setClassic(on)
    if not classic.switch(xui.settings, on) then return; end
    debug.log('classic: XIHQ %s', on and 'off' or 'on');
    hideall.set(false, true);   -- (hidden for a screenshot: not after XIHQ's off and on)
    lock.reset();
    applyParts();
    if on then pcall(require('modules.camera.native').restore, xui.settings.camera); end   -- the game's edge panning as it was
    debug.log('classic: other add-ons');
    pcall(require('modules.others').classic, on);   -- the prompt about other UI add-ons goes; what XIHQ turned off stays off
    debug.log('classic: saving');
    save();
    local key = require('modules.keys.dik').name(keys.keyFor('xihq_toggle'));
    say(on and ('XIHQ off. ' .. key .. ' brings it back.') or 'XIHQ on.');
    debug.log('classic: done');
end

local function uiScale()
    local io = imgui.GetIO();
    local h = (io and io.DisplaySize and io.DisplaySize.y) or 1080;
    if h <= 0 then h = 1080; end
    return h / 1080;
end

ashita.events.register('load', 'xihq_load', function ()
    safemode.step('load');
    if not safemode.patches then say('No patches: XIHQ changes none of the game\'s code. /xihq patches on'); end
    if renamed == 'copied' then
        say('xifui is now XIHQ. Your settings came with it.');
    elseif renamed == 'failed' then
        say('xifui is now XIHQ, but your settings could not be copied: ' .. tostring(renamedWhat));
    end
    -- the chat window's place and size, which ImGui keeps (imgui.ini) under the window's old id
    pcall(function ()
        local f = io.open(AshitaCore:GetInstallPath() .. 'config\\imgui.ini', 'rb');
        if not f then return; end
        local ini = f:read('*a');
        f:close();
        chatmod.placeAt(rename.chatBox(ini));
    end);
    -- Jump came: Space jumps, chat opens on Enter (once; the settings window can change it back after).
    if not xui.settings.chat.jump_moved then
        xui.settings.chat.open_space, xui.settings.chat.open_enter, xui.settings.chat.jump_moved = false, true, true;
        save();
    end
    safemode.step('chat');
    chatmod.init(xui.settings.chat, save);
    chatmod.loadFont();
    -- the game's log is drawn at all only while XIHQ's chat isn't taking its place
    require('modules.ui.windows.talk').chatHidesLog = function ()
        local c = xui.settings.chat;
        return c.enabled ~= false and c.hide_native ~= false;
    end
    -- Movement and camera modes: on another server off until turned on, warned (modules/unsupported)
    safemode.step('camera and keys');
    gate.init(xui.settings, save, say);
    camera.allowed = function () return gate.allowed('camera'); end
    keys.movementOk = function () return gate.allowed('movement'); end
    gate.onChange = function ()
        camera.settingsChanged(xui.settings.camera);
        keys.rebuild();
        if not camera.on() then lock.reset(); end
    end
    if camera.init(xui.settings.camera) then save(); end
    -- the game's own key assignment (its Keyboard settings, your character's): its controls', menu's and log's keys
    keys.gameKeys = require('modules.keys.gamekeys').load;
    keys.gameMenu = function () return gamestate.menu(); end
    -- the game's Full keyboard: its Keyboard Size setting (66: 0 Full, 1 and 2 Compact), read as it is now
    keys.fullKeyboard = function ()
        return gamestate.loggedIn() and require('modules.ui.gameconfig').get(66) == 0;
    end
    keys.chatOn = function () return xui.settings.chat.enabled == true; end
    keys.init(xui.settings.keys, save);
    -- Keyboard turning goes through the camera; the right button makes Turn strafe instead. With mouselook
    -- off there is no camera to turn, so Turn runs sideways the game's way.
    camera.turnInput = function ()
        return keys.turnAxis * math.rad(xui.settings.keys.turn_rate or 180);
    end
    camera.runSteerRate = function () return math.rad(xui.settings.keys.turn_rate or 180); end   -- A / D in auto-run
    keys.steering = function () return camera.steering() or not camera.on(); end
    keys.lockedOn = function () return (lock.locked()); end   -- locked on (both flags), Turn strafes round the target
    keys.physical = require('lib.keypass').physical;   -- an own key held counts once (keys.fireOwn)
    -- XIHQ's lock (Lock on / off, /xihq camfeel lock): kept on through a change of target with the game's own key
    lock.sys.press = function () keys.tap(0x23, 3); end
    lock.sys.busy = function () return keys.bypass(); end
    lock.sys.say = say;
    lock.sys.on = function () return xui.settings.ui.enabled == true; end
    lock.sys.disengage = function () AshitaCore:GetChatManager():QueueCommand(1, '/attackoff'); end
    lock.allowed = function () return camera.on(); end   -- camera mode (modules/unsupported) and mouselook
    camera.strafing = function () return keys.strafing == true; end
    -- the game's camera keys as its own key settings have them (what both your keys for a camera control press)
    camera.cameraKeys = function ()
        local b = keys.byId;
        return { up = b.cam_up.native, down = b.cam_down.native, left = b.cam_left.native, right = b.cam_right.native };
    end
    -- Game menus and events read the same keys (A/D move a menu's cursor): leave the keyboard to them. So does
    -- the game's own chat line: typed into, a key mustn't open XIHQ's windows, use a hotbar or jump.
    local lastWhy;
    keys.bypass = function ()
        local why = gamestate.keysTaken(nil, chatmod.gameInputOpen());
        if debug.on and why ~= lastWhy then debug.log('keys: %s', why and ('left to the game: ' .. why) or 'remapped again'); end
        lastWhy = why;
        return why ~= nil;
    end
    -- the game's Ctrl/Alt menu shortcuts (Items, Equipment ...): kept from it while XIHQ's windows are on
    keys.windowsOn = function ()
        return xui.settings.ui.enabled == true and rawget(xui.settings, 'classic') ~= true;
    end
    -- (no jump where it's unsupported, the live game for one: Space is then chat's)
    keys.jumpOn = function () return rawget(xui.settings.jump, 'enabled') ~= false and require('lib.xifoworld').check() and true or false; end
    chatmod.spaceFree = function () return not keys.jumpOn(); end
    keys.typing = function ()
        return gamestate.TYPING[gamestate.menu()] == true or chatmod.gameInputOpen() == true;
    end
    config.init(xui, save, chatmod);

    -- XIHQ's windows, its targeting, and the game controls they take over ('-' and Tab).
    safemode.step('windows');
    local u = xui.settings.ui;
    ui.init(u, {
        keys = keys, targeting = targeting, save = save, openSettings = config.show,
        cameraView = camera.viewAngle,
        -- the game's own main menu: its key, held for the game for a moment
        gameMenu = function () keys.tap(0x0C, 4); debug.log('ui: the game\'s main menu asked for'); end,
    });
    keys.ownActive = ui.owns;
    hideall.say = say;
    hideall.keyName = function () return require('modules.keys.dik').name(keys.keyFor('ui_hide')); end
    require('lib.shot').say = say;
    keys.onAction = function (id, shift)
        if id == 'xihq_toggle' then xui.setClassic(rawget(xui.settings, 'classic') ~= true); return; end
        if id == 'screenshot' then require('lib.shot').press(); return; end   -- (PrintScreen; classic mode too)
        if rawget(xui.settings, 'classic') == true then return; end   -- off: only the on/off key is XIHQ's
        -- Chat (Say, Party ...; the game's Ctrl/Alt chat shortcuts): XIHQ's chat input on the channel, the game's
        -- line never shown
        local ca = keys.byId[id];
        if ca and ca.chat then chatmod.openChannel(ca.chat); return; end
        if id == 'ui_hide' then hideall.toggle(); return; end
        -- hidden: a key that opens a XIHQ window shows everything again first
        if hideall.hidden and (id:find('^win_') or id == 'menu' or id == 'input_mode') then hideall.show(); end
        if id == 'jump' then
            local ok, why = jump.press();
            if not ok then debug.log('jump: not now (%s)', tostring(why)); end
            return;
        end
        if id == 'check' then AshitaCore:GetChatManager():QueueCommand(1, '/check <t>'); return; end
        if id == 'heal' then AshitaCore:GetChatManager():QueueCommand(1, '/heal'); return; end   -- again: stand
        if id == 'autorun' then
            -- from standing XIHQ starts it (the game's toggle takes only while moving); otherwise the game's toggle
            local ok, how = pcall(camera.autoRunKey);
            if not ok or how == 'game' then keys.tap(keys.byId.autorun.native[1], 3); end
            return;
        end
        if id == 'lock' then
            -- camera mode off: the game's own lock-on
            if camera.on() then lock.set(); else keys.tap(0x23, 3); end
            return;
        end
        ui.onAction(id, shift, targeting);
    end;
    jump.busy = keys.bypass;
    camera.bodyLift = jump.sink;   -- the camera follows the body while a jump holds the emote's hop in place
    jumpprobe.say = function (m) say('Jump test: ' .. m); end
    jump.say = say;
    -- The emote is on by default now; a saved off from before is the old default unless it was chosen.
    if rawget(xui.settings.jump, 'emote_set') ~= true and rawget(xui.settings.jump, 'emote_anim') == false then
        xui.settings.jump.emote_anim = true;
        save();
    end
    for _, k in ipairs({ 'height', 'rise', 'land', 'lead' }) do rawset(xui.settings.jump, k, nil); end   -- fixed now
    jump.configure(xui.settings.jump);
    -- With something targeted, Enter is the game's (talk to it, act on it); otherwise it opens chat.
    -- Enter opens chat even with a target (XIHQ on: Enter never acts on it); classic, the game's on a target.
    -- With "Use Confirm keybind" on and Confirm on Enter, a target's Enter is Confirm's (modules/ui/interact).
    chatmod.enterForGame = function ()
        if xui.settings.ui.enabled ~= true then return targeting.current() ~= 0; end
        local tgt = targeting.current() ~= 0 or targeting.gameTargetOwn();
        return tgt and require('modules.ui.confirmask').onEnter(xui.settings.ui, keys.keyFor('confirm'));
    end
    -- a text box of XIHQ's has Enter (a search, a name): the Enter that closes it doesn't open chat
    chatmod.enterBusy = function ()
        local io = imgui.GetIO(); return io ~= nil and io.WantTextInput == true;
    end
    -- Keys sent to the game as real presses (SendInput: the Esc that closes its command menu after a click on
    -- nothing, or its chat line) would reach XIHQ's own text boxes too: never while one has the keyboard.
    local btn = require('modules.camera.buttons');
    btn.sys.keyTap = chatmod.guardTap(btn.sys.keyTap);
    do   -- an Esc of XIHQ's, sent: the game's when it comes back through XIHQ's keys (escPressed)
        local tap = btn.sys.keyTap;
        btn.sys.keyTap = function (dik)
            local r = tap(dik);
            if dik == 0x01 then btn.sentEsc(); end
            return r;
        end
    end
    -- the game's chat line is closed with an Esc it reads as a key press
    chatmod.closeGameLine = function () btn.sys.keyTap(0x01); end
    chatmod.front = function () return btn.front ~= false; end   -- (that Esc goes to the window in front)
    -- the game's command menu, opened anyway (as you engage, a click the game took): closed the same way, and
    -- never drawn (modules/ui/cmdmenu)
    local cmdmenu = require('modules.ui.cmdmenu');
    cmdmenu.sys.on = function () return xui.settings.ui.enabled == true; end
    cmdmenu.sys.front = function () return btn.front ~= false; end
    cmdmenu.sys.busy = function () return btn.closing ~= nil; end
    cmdmenu.sys.esc = function () btn.sys.keyTap(0x01); end
    targeting.enabled = u.enabled and u.click_target;
    targeting.selfClick = function () return rawget(xui.settings.ui, 'click_self') == true; end
    targeting.filter = function (which) return targeting.filterFrom(xui.settings.ui, which); end
    targeting.fallback = function () return rawget(xui.settings.ui, 'tab_fallback') ~= false; end
    targeting.selfFirst = function (from)
        return rawget(xui.settings.ui, from == 'pad' and 'pad_self' or 'tab_self') == true;
    end
    camera.onClick = targeting.onClick;
    -- no command menu for it; but a game menu up that's drawn (one XIHQ left to the game) gets the click
    camera.keepClick = function ()
        if targeting.clickedNobody ~= true then return false; end
        local focus = gamestate.menu();
        if gamestate.noMenu(focus) then return true; end
        local okH, hidden = pcall(ui.nativeHidden, focus);
        if okH and hidden and hidden[focus] then return true; end   -- one XIHQ shows in its own box
        local choice = require('modules.ui.windows.talk').choice;
        return focus == choice.MENU and choice.q ~= nil and not choice.leftToGame;
    end
    -- right-click someone: talk, attack, or a menu; Enter on an enemy attacks (modules/ui/interact)
    local interact = require('modules.ui.interact');
    camera.onRightClick = interact.onRightClick;
    interact.mode = function () return require('modules.ui.rclickask').mode(xui.settings.ui); end   -- Interact / Menu
    interact.rightSelf = function () return rawget(xui.settings.ui, 'rclick_self') == true; end   -- right-click self
    -- Enter: with XIHQ on never the target's (talk, attack, a door, the command menu): chat's, or a menu's
    keys.enterTarget = function ()
        return cmdmenu.enterTaken(xui.settings.ui.enabled == true, gamestate.menu, gamestate.event);
    end
    interact.enabled = u.enabled and u.click_target;
    config.ui = ui;
    config.uiChanged = function ()
        local u = xui.settings.ui;   -- (the settings in use now: another character's after a switch)
        targeting.enabled = u.enabled and u.click_target;
        interact.enabled = targeting.enabled;
        pcall(ui.ownWindows, u);   -- XIHQ's windows on / off: shops, the auction house and trades follow
        keys.rebuild();
    end;
    -- a gamepad: controller mode once one is used (modules/pad)
    local okPad, errPad = pcall(require('modules.pad.wire').init, { xui = xui, keys = keys, ui = ui, targeting = targeting,
        lock = lock, jump = jump, camera = camera, save = save, say = say });
    if not okPad then debug.log('pad: %s', tostring(errPad)); end
    safemode.step('classic mode and other add-ons');
    keys.rebuild();
    xui.applyClassic();   -- kept across reloads: off stays off
    classicNotice();
    -- other add-ons that draw what XIHQ draws (XIUI, Minimap, ...): asked about (modules/others)
    require('modules.others').init(xui.settings, save, say);
    require('modules.ui.windows.others').register(require('modules.ui.wm'));
    require('modules.ui.windows.unsupported').register(require('modules.ui.wm'));
    -- the first load: XIV looked for, its import and a theme offered (modules/ui/welcome)
    require('modules.ui.welcome').init(xui.settings, save);
    require('modules.ui.windows.welcome').register(require('modules.ui.wm'));
    -- an XIV look from an older importer: imported again by itself (modules/ui/autoimport)
    pcall(require('modules.ui.autoimport').init, xui.settings, say);
    -- "Use Confirm keybind": asked once (modules/ui/confirmask)
    local confirmask = require('modules.ui.confirmask');
    confirmask.settings = function () return xui.settings.ui; end
    confirmask.save = save;
    confirmask.rebuild = function () keys.rebuild(); end
    keys.bound = confirmask.bound;   -- Confirm put on a key in Keybinds: it acts on your target
    confirmask.keyName = function () return require('modules.keys.dik').name(keys.keyFor('confirm')); end
    require('modules.ui.windows.confirmask').register(require('modules.ui.wm'));
    -- game menus XIHQ doesn't cover yet: a hint, and (asked once) a report the player opens on GitHub
    local menugap = require('modules.ui.menugap');
    menugap.settings = function () return xui.settings.ui; end
    menugap.save = save;
    menugap.say = say;
    menugap.active = function ()
        if rawget(xui.settings, 'classic') == true or xui.settings.ui.enabled ~= true then return false; end
        if not gamestate.loggedIn() then return false; end
        local z = package.loaded['modules.ui.zoning'];
        return not (z and z.betweenZones and z.betweenZones());
    end
    menugap.padKey = function ()   -- the pad's "To the open windows" (it opens the report): nil off controller mode
        local pad = package.loaded['modules.pad.init'];
        if not (pad and pad.active and pad.active()) then return nil; end
        local binds, ov = require('modules.pad.binds'), require('modules.pad.overlay');
        return binds.label(binds.chord(binds.keyFor('windows', 1)) or '', ov.family());
    end
    require('modules.ui.windows.menugapask').register(require('modules.ui.wm'));
    require('modules.ui.windows.menureport').register(require('modules.ui.wm'));
    require('modules.ui.windows.menuqueue').register(require('modules.ui.wm'));   -- the Unsupported Menu Reporter (System menu)
    -- "Tab targeting": Tab's filters, asked once a character (modules/ui/tabask)
    local tabask = require('modules.ui.tabask');
    tabask.settings = function () return xui.settings.ui; end
    tabask.save = save;
    tabask.openSettings = function () config.show('party.target'); end
    tabask.keyNames = function ()
        local okP, pad = pcall(require, 'modules.pad.init');
        if okP and pad.inputMode and pad.inputMode() == 'pad' then
            local binds = require('modules.pad.binds');
            local fam = require('modules.pad.overlay').family();
            local function two(prev, nxt)
                local p, n = binds.label(binds.keyFor(prev), fam), binds.label(binds.keyFor(nxt), fam);
                if p == '' then return n; end
                if n == '' then return p; end
                return p .. ' / ' .. n;
            end
            return two('prev', 'next'), two('prev_b', 'next_b');
        end
        local dik = require('modules.keys.dik');
        return dik.name(keys.keyFor('cycle')), dik.name(keys.keyFor('cycle_b'));
    end
    require('modules.ui.windows.tabask').register(require('modules.ui.wm'));
    -- "Right-click": Interact or Menu, asked once a character (modules/ui/rclickask)
    local rclickask = require('modules.ui.rclickask');
    rclickask.settings = function () return xui.settings.ui; end
    rclickask.save = save;
    local rclickacts = require('modules.ui.rclickacts');   -- right-click Magic / Abilities / Items: favorites
    rclickacts.settings = function () return xui.settings.ui; end
    rclickacts.save = save;
    require('modules.ui.windows.rclickask').register(require('modules.ui.wm'));
    -- Ashita binds on XIHQ's keys: asked about at load (modules/ui/bindask)
    local bindask = require('modules.ui.bindask');
    bindask.settings = function () return xui.settings.ui; end
    bindask.save = save;
    bindask.own = function () return keys.bindList(); end
    bindask.windowsOn = function ()
        return xui.settings.ui.enabled == true and rawget(xui.settings, 'classic') ~= true;
    end
    bindask.chat = say;
    require('modules.ui.windows.bindask').register(require('modules.ui.wm'));
    -- a Mog House's door for Tab and the pad (no entity): the game's Tab targets it
    targeting.gameTab = function () keys.tap(0x0F, 4); end   -- the game's Tab, for a Mog House's door
    -- XIUI's hotbars, offered once per character that has them (modules/ui/xiuiimport)
    require('modules.ui.xiuiimport').init(say);
    require('modules.ui.windows.xiuiimport').register(require('modules.ui.wm'));
    pcall(require('lib.update').init, xui.settings.updates, addon.version, say, save);
    pcall(require('lib.wiki').init, xui.settings.wiki, say, nil, save);
    safemode.step('loaded');
end);

local unloaded = false;
local function unloadAll()
    if unloaded then return; end
    unloaded = true;
    failsafe.stop();   -- no frame, mouse or key of XIHQ's runs from here (see failsafe.guard)
    pcall(perf.stop);  -- (the garbage collector back on)
    pcall(safemode.log, 'unload: start');
    -- on the game's drawing thread (a crash in XIHQ's frame) code patches are put back; on Ashita's unload thread,
    -- while the game draws, they are only switched off and left for the next load (lib/drawthread, review H1)
    local full = require('lib.drawthread').here();
    -- the game's own menus, chat log, arrow and compass first: nothing below can leave them hidden
    pcall(require('modules.ui.windows.talk').unload);
    pcall(function () require('lib.nativehide').restore(full); end);
    -- shapes drawn in the game's scene (lib/scene): its hook calls nothing from here on
    if package.loaded['lib.scene'] then pcall(package.loaded['lib.scene'].stop); end
    pcall(keys.imguiBack);   -- ImGui's keyboard never left off
    targeting.doorTab = nil;
    -- the load's prompts never show while going (their windows closed, the questions not answered)
    pcall(require('modules.ui.prompts').unload, require('modules.ui.wm'));
    pcall(safemode.unload);
    pcall(require('lib.update').unload);
    pcall(function () require('lib.serverprofile').save(); end);   -- what was learned on this server
    pcall(require('modules.others').unload);   -- an unload still waiting runs; what XIHQ turned off stays off
    pcall(chatmod.unload);
    pcall(camera.unload, full);
    pcall(jumpprobe.unload);
    pcall(jump.unload);
    pcall(require('modules.ui.windows.talk').unload);
    pcall(require('modules.pad.wire').unload);
    pcall(require('modules.camera.native').restore, xui.settings.camera);   -- the game's edge panning as it was
    pcall(require('modules.names').restore);   -- names over heads as the game has them
    pcall(ui.unload);   -- a trade going on is canceled
    pcall(save);
    pcall(safemode.log, 'unload: done');
end
ashita.events.register('unload', 'xihq_unload', unloadAll);

failsafe.onTrip = function (why)
    safemode.log("crash: %s; all of XIHQ off this load, the game's own UI back", why);
    pcall(unloadAll);
    say("XI:HQ stopped after a crash; the game's own UI is back. /addon reload xihq to try again.");
end
failsafe.onPartOff = function (where, why)
    safemode.log('crash: %s; that part is off this load', why);
    say(('A part of XI:HQ crashed (%s): off until the next load.'):format(where));
end
failsafe.markCore(ui.draw);        -- the windows and HUD
failsafe.markCore(chatmod.draw);   -- the chat

local talk = require('modules.ui.windows.talk');
ashita.events.register('text_in', 'xihq_text_in', function (e)
    -- the server's answers to Reputation's fame question: read, and kept out of the chat log while asked
    local okF, errF = pcall(require('modules.ui.fame').text_in, e);
    if not okF then debug.log('fame: %s', tostring(errF)); end
    local hidden = e.blocked;   -- hidden by another add-on (XIHQ's chat then hides the game's log itself)
    pcall(require('lib.caskethints').line, e.message);   -- a Treasure Casket's hints, for XIHQ's number box
    if testdrive then pcall(testdrive.text_in, e); end   -- a test drive's waitchat
    chatmod.text_in(e);
    local ok, err = pcall(talk.text_in, e, hidden);   -- NPC dialogue during events: to the talk box; balloons
    if not ok then debug.log('talk: %s', tostring(err)); end
end);

ashita.events.register('key', 'xihq_key', function (e)
    beat.mark('key');
    if bit.band(e.lparam or 0, 0x80000000) == 0 then pcall(function () require('modules.pad.nav').touched(); end); end
    if keys.pickWindowKey(e) then return; end   -- a key being picked in the settings: nobody's but the picker's
    -- Alt alone let go: kept from the window (Windows' menu mode would take the mouse cursor)
    if keys.altUp(e, (imgui.GetIO() or {}).WantTextInput == true) then e.blocked = true; return; end
    local lp = e.lparam or 0;
    local scan = bit.band(bit.rshift(lp, 16), 0xFF) + (bit.band(lp, 0x01000000) ~= 0 and 0x80 or 0);
    -- the Screenshot control's key (PrintScreen): Windows may send it as a key message alone (no press in the
    -- game's DirectInput state); XIHQ's either way, and kept from Ashita (whose boot script binds it to
    -- /screenshot hide)
    local sk = keys.keyFor('screenshot');
    if scan ~= 0 and sk == scan and not chatmod.busy() and not keys.typing() then   -- (typing: a letter put on it is typed)
        e.blocked = true;
        pcall(require('lib.shot').press);   -- (once a press, however many ways it's seen)
        return;
    end
    if (scan == 0x1C or scan == 0x9C) and not (imgui.GetIO() or {}).WantTextInput
        and talk.enterKey('vk', bit.band(lp, 0x80000000) == 0) then
        e.blocked = true;   -- Enter while the talk box writes its page out: the box's
        return;
    end
    chatmod.key(e);
    if not e.blocked and not (imgui.GetIO() or {}).WantTextInput then keys.windowKey(e); end
    -- Ctrl+Tab: XIHQ's (Tab filters), never ImGui's window switcher
    if keys.keepTabFromImGui(scan, bit.band(lp, 0x80000000) == 0) then e.blocked = true; end
    keys.altSaw(e);
end);
-- Esc: the game's own open pieces first (its menus, its chat line, confirm boxes, events), then XIHQ's window
-- on top, then (nothing targeted) XIHQ's System menu; anything else (untargeting) is the game's
-- (ui.escPress). Locked on, the game won't untarget: the lock goes first, then an Esc of XIHQ's untargets
-- (lock.escape). Decided once per press, by whichever of the two key events sees it first.
local DIK_ESC = 0x01;
local escFor;      -- nil (up), 'xihq' or 'game'
local function escPressed()
    if escFor == nil then
        local okO, own = pcall(require('modules.camera.buttons').takeOwnEsc);
        if okO and own then
            escFor = 'game';
            debug.log("Esc: XIHQ's own (closing a game menu): to the game");
            return false;
        end
        local okP, piece = pcall(gamestate.openPiece, nil, chatmod.gameInputOpen());
        if not okP then piece = 'something (' .. tostring(piece) .. ')'; end
        if not piece and keys.bypass() then piece = 'something with the keyboard'; end
        local mine, why = ui.escPress(piece, targeting.current() ~= 0 or targeting.gameTargetOwn());   -- (a Mog House's door too)
        if not mine and why == 'to the game' then
            local okL, took = pcall(lock.escape);
            if okL and took then mine, why = true, 'XIHQ: disengage, the lock, then the target (lock.escape)'; end
        end
        escFor = mine and 'xihq' or 'game';
        debug.log('Esc: %s', why);
    end
    return escFor == 'xihq';
end
-- the lock let go after an Esc (lock.escape): an Esc for the game, to untarget
lock.sys.untarget = function () escFor = 'game'; keys.tap(DIK_ESC, 3); end

local function typingInWindow()
    local io = imgui.GetIO();
    return io ~= nil and io.WantTextInput == true;
end

local function keyData(e)
    if keys.pickKeyData(e) then return; end   -- a key being picked in the settings (and its release)
    if (e.key == 0x1C or e.key == 0x9C) and not typingInWindow() and talk.enterKey('dik', e.down) then
        e.blocked = true; return;   -- Enter while the talk box writes its page out: the box's
    end
    chatmod.key_data(e);
    if e.blocked then return; end
    if typingInWindow() then e.blocked = true; return; end
    -- the Moogle's Storage list: its Enter (and the arrows, under XIHQ's bag window) kept from the game
    local okMg, keptMg = pcall(require('modules.ui.moogle').keyData, e);
    if okMg and keptMg then return; end
    -- the live game's auction menu under XIHQ's Auction House: its keys kept from it
    local okAg, keptAg = pcall(require('modules.ui.ahgame').keyData, e);
    if okAg and keptAg then return; end
    -- the Journal in front: its arrows move through its lists
    local okJn, keptJn = pcall(require('modules.ui.windows.journal').keyData, e);
    if okJn and keptJn then return; end
    if e.key == DIK_ESC then
        if e.down then
            if escPressed() then e.blocked = true; end
        elseif escFor == 'xihq' then
            e.blocked = true;
        end
        return;
    end
    keys.key_data(e);
    if keys.keepTabFromImGui(e.key, e.down) then e.blocked = true; end   -- Ctrl+Tab: never ImGui's window switcher
end
ashita.events.register('key_data', 'xihq_key_data', function (e)
    beat.mark('key_data');
    local ok, err = pcall(keyData, e);
    pcall(require('modules.camera.buttons').keyData, e);   -- keys the game saw: each gets its release (Alt-Tab)
    if not ok then error(err, 0); end
end);
ashita.events.register('key_state', 'xihq_key_state', function (e)
    beat.mark('key_state');
    if testdrive and e.data_raw then pcall(testdrive.keyStateBefore, ffi.cast('uint8_t*', e.data_raw)); end   -- as the keyboard
    if e.data_raw then pcall(require('modules.pad.init').keyState, ffi.cast('uint8_t*', e.data_raw)); end   -- a pad in a game menu
    pcall(require('lib.keypass').key_state, e);   -- keys held before a window was clicked stay held
    keys.pickState(e);   -- a key being picked in the settings: the game and XIHQ see no key (keys.key_state knows)
    chatmod.key_state(e);
    if e.data_raw and typingInWindow() then
        local p = ffi.cast('uint8_t*', e.data_raw);
        for k = 0, 255 do p[k] = 0; end   -- typing in a window's text box: the character stays put
    end
    beat.mark('key_state: keys and camera');
    pcall(talk.choice.keyPoll, talk.choice.now());   -- an answer's next key, put in by keys.key_state just below
    keys.key_state(e);
    beat.mark('key_state: rest');
    if e.data_raw and not typingInWindow() then   -- the Moogle's Storage list: Enter opens XIHQ's bag window
        pcall(require('modules.ui.moogle').keyState, ffi.cast('uint8_t*', e.data_raw));
        pcall(require('modules.ui.ahgame').keyState, ffi.cast('uint8_t*', e.data_raw));
        pcall(require('modules.ui.windows.journal').keyState, ffi.cast('uint8_t*', e.data_raw));
    end
    if e.data_raw then
        local p = ffi.cast('uint8_t*', e.data_raw);
        if not typingInWindow() and talk.enterState(p[0x1C] >= 0x80 or p[0x9C] >= 0x80) then p[0x1C], p[0x9C] = 0, 0; end
        local enter = p[0x1C] >= 0x80 or p[0x9C] >= 0x80;
        if enter and not xui.enterDown then talk.enterPressed(); end
        xui.enterDown = enter;
        -- the game's choice: its cursor keys, for XIHQ's list to follow
        local up, down = p[0xC8] >= 0x80, p[0xD0] >= 0x80;
        pcall(talk.choice.arrows, up, down, talk.choice.now());   -- (XIHQ's own taps too: a choice answered ignores them)
        if up and not xui.upDown then pcall(require('modules.ui.windows.ko').cursorKey, -1); end
        if down and not xui.downDown then pcall(require('modules.ui.windows.ko').cursorKey, 1); end
        xui.upDown, xui.downDown = up, down;
    end
    if e.data_raw then
        local p = ffi.cast('uint8_t*', e.data_raw);
        -- a game piece open now: an Esc just after it closes doesn't open the System menu (ui.ESC_QUIET)
        local okP, piece = pcall(gamestate.openPiece, nil, chatmod.gameInputOpen());
        pcall(ui.notePiece, (okP and piece ~= nil) or keys.bypass());
        if p[DIK_ESC] >= 0x80 then
            if escPressed() then p[DIK_ESC] = 0; end
        else
            escFor = nil;
        end
    end
    camera.key_state(e);
    if not typingInWindow() then pcall(keys.toFull, e); end   -- the game's Full keyboard: its own keys, last
    pcall(require('modules.camera.buttons').keyState, e);   -- what the game reads held (/xihq inputstate)
    if testdrive and e.data_raw then pcall(testdrive.keyStateAfter, ffi.cast('uint8_t*', e.data_raw)); end   -- the game's only
end);

-- The game's view of the buttons: every press it sees gets its release (modules/camera/buttons).
local buttons = require('modules.camera.buttons');
keys.mouseReady = function ()
    return buttons.sys.front() and not typingInWindow() and not chatmod.busy();
end;
keys.mouseHeld = buttons.sys.held;
buttons.sys.holdClick = function () return talk.inEvent(); end   -- a click in an event: its Enter
buttons.sys.post = function (msg, x, y)   -- a press carries its button held (MK_LBUTTON / MK_RBUTTON), as Windows'
    targeting.post(msg, (msg == 0x201 and 1) or (msg == 0x204 and 2) or 0, x, y);
end

local LEFT_MSG = { [0x201] = true, [0x202] = true, [0x203] = true };
local function mouse(e)
    if keys.mouse(e) then return; end
    pcall(require('modules.ui.wm').probeMouse, e);   -- /xihq debug: a press on a window's X
    pcall(require('modules.ui.cursor').mouse);   -- the hover cursor's ShowCursor, on the window's thread
    if rawget(xui.settings, 'classic') == true then return; end   -- XIHQ off: the mouse is the game's
    -- a click XIHQ gave the game itself (a right-click on a door: the game picks it) goes straight there
    local okPass, pass = pcall(targeting.passing, e);
    if okPass and pass then return; end
    -- the click that brings the window back to the front is the window's, not the game's
    local okAct, act = pcall(buttons.activation, e);
    if okAct and act then return; end
    pcall(talk.choice.mouse, e);
    if e.blocked then return; end
    pcall(talk.mouse, e);
    if e.blocked then return; end
    local io = imgui.GetIO();
    local overWindow = io ~= nil and io.WantCaptureMouse == true;
    pcall(require('modules.ui.widgets').worldMouse, e, overWindow);   -- a click off an open menu closes it
    if e.blocked then return; end
    -- A left click only targets (acting is the right-click's). The camera holds back single presses; a double
    -- click's second (the game may take it as confirm on its target) is kept here.
    local cam = xui.settings.camera;
    if camera.on() then
        local free = not overWindow and gamestate.loggedIn() and not keys.bypass() and not gamestate.event()
            and gamestate.noMenu();
        local okD, dbl = pcall(targeting.doubleClick, e, free);
        if okD and dbl then return; end
    end
    camera.mouse(e);
    if e.blocked then return; end
    -- (Ashita gives ImGui windows their clicks before the game; blocking here would take them from ImGui too.)
    -- Mouselook off: XIHQ's click targeting works on its own.
    if not camera.on() then
        local free = not overWindow and gamestate.loggedIn() and not keys.bypass();
        targeting.mouse(e, free);
    elseif not cam.lmb and LEFT_MSG[e.message] then
        -- mouselook on without left-drag: the camera leaves left clicks be, so XIHQ's targeting takes them
        local free = not overWindow and gamestate.loggedIn() and not keys.bypass() and not gamestate.event()
            and gamestate.noMenu();
        targeting.mouse(e, free);
    end
end
-- The click that brought the window back, still held (a drag): handed through the chain above as a press
buttons.handOn = function (x, y, b)
    local e = { message = b == 'r' and 0x204 or 0x201, x = x, y = y, blocked = false };
    mouse(e);
    if e.blocked then pcall(buttons.seen, e); end
    return e.blocked == true;
end
-- The game's own drag-to-spin camera never starts while XIHQ is on: a right press nothing of XIHQ's took is kept
-- from the game in the field (modules/camera/native). Not over XIHQ's windows: blocked, ImGui wouldn't get it
-- either (their right-click menus).
local nativeCam = require('modules.camera.native');
local function keepRight(e)
    if rawget(xui.settings, 'classic') == true or not nativeCam.rightPress(e.message) then return; end
    local io = imgui.GetIO();
    if io ~= nil and io.WantCaptureMouse == true then return; end
    local field = gamestate.loggedIn() and not gamestate.event() and gamestate.noMenu();
    nativeCam.keepRight(e, true, field);
end
-- Another add-on's window XIHQ's ImGui can't see (XIris's panel, lib/overlays) with the mouse: its clicks are its own,
-- never blocked or acted on here (GitHub #8).
local overlays = require('lib.overlays');
ashita.events.register('mouse', 'xihq_mouse', function (e)
    beat.mark('mouse', e.message);
    pcall(function () require('modules.pad.nav').mouseSeen(e.message, e.x, e.y); end);   -- the pad's hints go
    local okO, other = pcall(overlays.takes, e.message);
    local ok, err = true, nil;
    if okO and other == true then
        pcall(require('modules.ui.cursor').mouse);   -- (the cursor's ShowCursor still, on the window's thread)
    else
        ok, err = pcall(mouse, e);
        pcall(keepRight, e);
    end
    pcall(buttons.seen, e);   -- what reached the game
    if not ok then error(err, 0); end
end);
-- A gamepad's right stick turns the game's camera: it gives the camera back to the game (camera.padStick).
-- The pad as a whole (modules/pad): controller mode reads it, and takes the buttons it uses from the game.
local pad = require('modules.pad.init');
ashita.events.register('xinput_state', 'xihq_xinput_state', function (e)
    local ok, err = true, nil;
    if not pad.vcursor.on then ok, err = pcall(camera.xinput_state, e); end   -- (the pad's cursor has the stick)
    local okP, errP = pcall(pad.xinput_state, e);
    if not okP and not xui.padWarned then xui.padWarned = true; debug.log('pad: %s', tostring(errP)); end
    if not ok then error(err, 0); end
end);
ashita.events.register('dinput_button', 'xihq_dinput_button', function (e)
    local ok, err = true, nil;
    if not pad.vcursor.on then ok, err = pcall(camera.dinput_button, e); end
    local okP, take = pcall(pad.dinput_button, e);
    if okP and take then e.blocked = true; end
    if not ok then error(err, 0); end
end);
ashita.events.register('dinput_state', 'xihq_dinput_state', function (e)
    pcall(pad.dinput_state, e);
end);
ashita.events.register('packet_in', 'xihq_packet_in', function (e)
    beat.mark('packet_in', e.id);
    camera.packet_in(e);
    pcall(require('lib.eventdata').packet_in, e);
    pcall(talk.packet_in, e);   -- NPC words sent with no speaker shown: over that NPC
    pcall(require('modules.ui.journal').packet_in, e);   -- quest and mission logs
    pcall(require('modules.ui.currency').packet_in, e);  -- currencies the server sent
    pcall(require('modules.ui.roe').packet_in, e);       -- Records of Eminence: objectives set, completed
    pcall(require('modules.ui.net').packet_in, e);       -- Synthesis, bazaars, trading with players
    pcall(jumpprobe.packet_in, e);
    pcall(require('modules.ui.windows.ko').packet_in, e);   -- a raise or a tractor offered
    pcall(require('modules.ui.pethotbar').packet_in, e);   -- PUP: the automaton's head and frame
end);

ashita.events.register('d3d_beginscene', 'xihq_beginscene', function (backBuffer)
    if perf.on then pcall(perf.overdue); end   -- /xihq perf past its end with no frame to end it: ended here
    if failsafe.check() == 'tripped' then return; end
    pcall(require('lib.shot').beginScene, backBuffer);   -- /xihq shot: the frame last shown, before this one
    beat.mark('begin: camera');
    camera.beginScene(backBuffer);
    beat.mark('begin: jump');
    local okJump, errJump = pcall(jump.frame);
    if not okJump then debug.log('jump: %s', tostring(errJump)); end
    pcall(jumpprobe.event, 'begin');
    beat.mark('begin: done');
end);
ashita.events.register('d3d_endscene', 'xihq_endscene', function (backBuffer)
    beat.mark('end: camera');
    camera.endScene(backBuffer);
    pcall(jumpprobe.event, 'end');
    beat.mark('end: done');
end);
ashita.events.register('packet_out', 'xihq_packet_out', function (e)
    pcall(jumpprobe.packet_out, e);
    pcall(require('modules.ui.balloon').packet_out, e);   -- who you talk to: the speaker of words that name nobody
    pcall(require('modules.ui.net').packet_out, e);
end);

---XIHQ on with its windows (they can ask something).
local function xihqWindows()
    return rawget(xui.settings, 'classic') ~= true and xui.settings.ui.enabled ~= false;
end
-- The load's prompts (modules/ui/prompts) ask and show only once settled: in the world with a character's
-- settings, XIHQ's windows on, not between zones, not logging out (XIHQ's box or the game's countdown).
require('modules.ui.prompts').free = function ()
    if not (xihqWindows() and gamestate.loggedIn() and gamestate.playerName() ~= '') then return false; end
    if require('modules.ui.zoning').zoning() then return false; end
    local okL, lo = pcall(require, 'modules.ui.logout');
    return not (okL and lo.phase ~= nil);
end

-- XIHQ's frame. Run whole inside one pcall (below): a Lua error in it outside the parts' own pcalls, LuaJIT's
-- "not enough memory" above all, was raised past every pcall to Ashita, which called it an Unknown Exception
-- (E24C4A04: LuaJIT's code, + 4 for out of memory) with ImGui's frame half drawn, and Ashita's Present then
-- crashed on it and every add-on unloaded (a report, 2026-12-11: right-clicks changing jobs, in a hotbar's menu).
-- (An access violation still goes past it: LuaJIT never catches those; lib/failsafe deals with them.)
local function present()
    local okChat, drew = true, false;   -- XIHQ's chat and windows drew this frame (lib/failsafe)
    beat.tick();
    pcall(keys.imguiTick);   -- ImGui's keyboard back after a Ctrl+Tab kept from its window switcher
    beat.mark('present');
    pcall(safemode.frame, gamestate.loggedIn());   -- the load settles after a while in the world
    pcall(function () require('lib.serverprofile').tick(); end);   -- saves what's learned now and then
    -- ImGui's Begin/End and Push/Pop kept whole across XIHQ's drawing (modules/ui/imguard)
    local guard = require('modules.ui.imguard');
    guard.install();
    guard.frameStart();
    local scale = uiScale();
    beat.mark('present: camera');
    do   -- (its error kept to it: the rest of the frame still runs, the game's own UI lifted at its end)
        local okC, errC = pcall(camera.update);
        if not okC and not xui.cameraWarned then xui.cameraWarned = true; debug.log('camera: %s', tostring(errC)); end
    end
    if not buttons.front then keys.clearMousePresses(); end
    beat.mark('present: lock');
    if rawget(xui.settings, 'classic') ~= true and gamestate.loggedIn() and camera.on() then
        local okL, errL = pcall(lock.frame);
        if not okL then debug.log('lock: %s', tostring(errL)); end
    elseif lock.on then
        lock.reset();   -- mouselook off (or XIHQ): H is the game's own lock-on
    end
    beat.mark('present: game menus');
    pcall(jumpprobe.event, 'present');
    do   -- the game's own chat line, opened anyway: XIHQ's takes its place
        local okT, errT = pcall(chatmod.takeGameLine);
        if not okT and errT ~= xui.takeLineErr then xui.takeLineErr = errT; debug.log("chat: taking the game's line: %s", tostring(errT)); end
    end
    pcall(require('modules.ui.cmdmenu').tick);   -- the game's command menu, opened anyway: closed
    do   -- a gamepad (modules/pad): before the windows are drawn, so they get its moves this frame
        local okP, errP = pcall(require('modules.pad.init').tick);
        if not okP and not xui.padTickWarned then xui.padTickWarned = true; debug.log('pad: %s', tostring(errP)); end
    end
    do   -- names over heads: yours, and everyone's in cutscenes (classic mode: the game's)
        local names = require('modules.names');
        names.S = xui.settings.ui;
        names.on = function () return rawget(xui.settings, 'classic') ~= true and gamestate.loggedIn(); end
        names.cutscene = camera.cutscene;
        local okN, errN = pcall(names.tick);
        if not okN and not xui.namesWarned then xui.namesWarned = true; debug.log('names: %s', tostring(errN)); end
    end
    pcall(require('modules.ui.loot').tick);      -- the treasure pool read from the client; the game's own kept shut
    pcall(require('modules.ui.windows.loot').tick);
    pcall(require('modules.ui.inspect').tick);   -- a player checked: the game's own check menus kept shut
    pcall(require('modules.ui.social').tick);    -- the game's own search and blacklist menus kept shut
    pcall(require('modules.ui.linkshell').tick); -- the game's own linkshell menus kept shut
    -- a zone change: the windows and settings fade out and back (modules/ui/zoning); the chat stays
    local zoning, fade = require('modules.ui.zoning'), require('modules.ui.fade');
    pcall(zoning.tick);
    local strength = zoning.strength();
    -- the game asking something itself (a choice XIHQ couldn't read, its Yes / No): the chat, which sits where
    -- the game draws it, steps aside unless it's being typed in
    beat.mark('present: chat');
    -- hidden (Ctrl+Z, modules/ui/hideall): shown again when the chat opens, the settings, or a question of XIHQ's
    pcall(function ()
        local nb, ko = package.loaded['modules.ui.numbox'], package.loaded['modules.ui.windows.ko'];
        hideall.tick((chatmod.busy() and 'the chat') or ((config.open or {})[1] == true and 'the settings')
            or ((talk.choice.q ~= nil and not talk.choice.leftToGame) and 'a choice')
            or ((nb and nb.q ~= nil) and 'a number') or ((ko and ko.up()) and 'K.O.') or nil);
    end);
    if hideall.hidden then
        pcall(hideall.drawHint);   -- how to get it back, for a few seconds
    elseif not talk.gameAsking or chatmod.busy() then
        okChat = pcall(chatmod.draw, scale);
    end
    beat.mark('present: windows');
    pcall(function () require('modules.ui.cursor').deferDraw = true; end);   -- XIHQ's cursor: drawn last, below
    local okUi, errUi = pcall(ui.draw, scale);
    drew = okUi and okChat;
    local capturing = require('modules.ui.menugap').capturingNow();   -- an unsupported menu's capture: no XIHQ in it
    if not hideall.hidden and not capturing then pcall(require('modules.pad.wire').drawHint); end   -- the pad's corner hint (LB + R3: its cursor)
    pcall(require('modules.ui.menugap').drawToast);   -- a game menu XIHQ doesn't cover yet
    beat.mark('present: fade and the rest');
    if not okUi and not xui.uiWarned then xui.uiWarned = true; say('Windows: ' .. tostring(errUi)); end
    if not hideall.hidden and not capturing then fade.run(strength, config.draw, scale); end
    -- a click on a window mustn't take held keys (W) from the game: only typing does
    pcall(require('lib.keypass').afterDraw);
    -- other add-ons that clash: a look every few seconds, and the prompt about them
    pcall(require('modules.others').tick);
    pcall(require('modules.ui.windows.others').sync);
    -- another server: the first time, the prompt about movement and camera modes (modules/unsupported)
    local prompts = require('modules.ui.prompts');   -- (the load's prompts one at a time: clash, controls, welcome)
    pcall(prompts.tick);   -- settled in the world (none asks or shows before)
    pcall(gate.tick, prompts.ready('unsupported'));
    pcall(require('modules.ui.windows.unsupported').sync);
    -- the first load: XIV's look to import and a theme (modules/ui/welcome), after those
    pcall(require('modules.ui.welcome').tick, prompts.ready('welcome'));
    pcall(require('modules.ui.windows.welcome').sync);
    -- an older XIV look imported again, settled in the world with no prompt up
    pcall(require('modules.ui.autoimport').tick, prompts.settled == true and prompts.current() == nil);
    pcall(require('modules.ui.bindask').tick, prompts.ready('binds'));   -- Ashita binds on XIHQ's keys, at load
    pcall(require('modules.ui.windows.bindask').sync);
    pcall(require('modules.ui.confirmask').tick, prompts.ready('confirm'));
    pcall(require('modules.ui.windows.confirmask').sync);
    pcall(require('modules.ui.xiuiimport').tick, prompts.ready('xiui'));
    pcall(require('modules.ui.windows.xiuiimport').sync);
    pcall(require('modules.pad.padask').tick, prompts.ready('pad'));   -- "Gamepad detected", once
    pcall(require('modules.ui.windows.padask').sync);
    pcall(require('modules.ui.tabask').tick, prompts.ready('tab'));   -- "Tab targeting", once a character
    pcall(require('modules.ui.windows.tabask').sync);
    pcall(require('modules.ui.rclickask').tick, prompts.ready('rclick'));   -- "Right-click", once a character
    pcall(require('modules.ui.windows.rclickask').sync);
    pcall(require('modules.ui.menugap').askTick, prompts.ready('menugap'));   -- uncovered-menu reports, asked once
    pcall(require('modules.ui.windows.menugapask').sync);
    pcall(require('modules.ui.menugap').tick);   -- a game menu XIHQ doesn't cover: the hint (and a report)
    pcall(require('modules.ui.windows.menureport').sync);
    pcall(require('modules.ui.windows.menuqueue').sync);
    pcall(targeting.tickDoor);   -- a Mog House's door: the game's Tab until it has it
    pcall(require('lib.update').tick);   -- the update check and install, run by a program of its own
    pcall(require('lib.wiki').tick);     -- a wiki page check running
    pcall(require('lib.offthread').tick);   -- browser links opened on a thread of their own: their answers
    pcall(require('lib.shot').tick);        -- /xihq shot: a PNG saved
    -- the game's Screen Edge Panning kept off while XIHQ is on (modules/camera/native)
    if rawget(xui.settings, 'classic') ~= true and gamestate.loggedIn() then
        local okE, turned = pcall(require('modules.camera.native').tick, xui.settings.camera);
        if okE and turned then save(); end
    end
    if testdrive then
        local okT, errT = pcall(testdrive.tick);
        if not okT then debug.log('testdrive: %s', tostring(errT)); end
    end
    pcall(require('modules.ui.cursor').drawLast);   -- XIHQ's cursor, over everything drawn above
    guard.frameEnd();
    beat.mark('present: done');
    failsafe.close(drew);
    -- the game's own hidden only while XIHQ draws its own (the menu stub's count kept up, or all shown)
    local nh = package.loaded['lib.nativehide'];
    if nh then
        if failsafe.drawing() then pcall(nh.beat); else pcall(nh.lift); end
    end
end
failsafe.markCore(present);   -- (a crash in it with no part to name: all of XIHQ off, the game's UI back)

-- The frame's error (above): ImGui's stacks closed as a frame's end does, the frame counted as not drawn, the
-- error logged once; out of memory, as lib/memwatch decides (a collection; again soon after: XIHQ stops).
local presentErr;
local function presentFailed(err)
    pcall(function () require('modules.ui.imguard').frameEnd(); end);
    pcall(failsafe.close, false);
    -- the game's arrow, compass and choice sounds back: they have no count running out by themselves, and the
    -- frame's end that lifts them never ran (review M2)
    local nh = package.loaded['lib.nativehide'];
    if nh then pcall(nh.lift); end
    local text = tostring(err);
    if text ~= presentErr then presentErr = text; pcall(safemode.log, 'frame: %s', text); end
    local okM, full = pcall(memwatch.failed, text);
    if okM and full == 'full' then failsafe.trip('Lua out of memory: ' .. text); end
end

local drawthread = require('lib.drawthread');
ashita.events.register('d3d_present', 'xihq_present', function ()
    drawthread.mark();   -- the thread the game draws on (code patches are only rewritten there)
    if perf.on then perf.frameStart(); end
    do   -- the scene DLL's depth target let go while the device is lost, so the game can reset it (review H5)
        local sc = package.loaded['lib.scene'];
        if sc then pcall(sc.devcheck); end
    end
    if failsafe.open() == 'tripped' then return; end
    do   -- Lua's memory nearly gone even after a full collection: XIHQ stops before LuaJIT runs out mid-frame
        local okM, full = pcall(memwatch.frame);
        if okM and full == 'full' then
            failsafe.trip(('Lua memory past %d MB'):format(memwatch.HARD / 1024));
            return;
        end
    end
    pcall(overlays.poll);   -- XIris's panel: asked to say when it has the mouse
    pcall(targeting.frameBegin);   -- (the camera read once this frame)
    pcall(gamestate.frameBegin);   -- (in the world and logged in: read once this frame)
    local ok, err = pcall(present);
    pcall(gamestate.frameEnd);
    pcall(targeting.frameEnd);
    if not ok then presentFailed(err); end
    if perf.on then perf.frameEnd(); end   -- (not tracked: it isn't a part)
end);

local function help()
    say('/xihq - settings.');
    say('/xihq guide [pictures on|off] - the XIHQ Help Guide: how everything works.');
    say('/xihq off|on|toggle - all of XIHQ off or on (Ctrl+Shift+X).');
    say('/xihq chat on|off - the chat window.');
    say('/xihq chat shadow glyph|band|none - the chat text\'s shadow.');
    say('/xihq native on|off - the game\'s own chat log.');
    say('/xihq others [ask on|off | always on|off] - add-ons that clash with XIHQ.');
    say('/xihq menu - the open game menu\'s name.');
    say('/xihq report - report a game menu XIHQ doesn\'t cover yet.');
    say('/xihq camera on|off - mouselook.');
    say('/xihq keys wow|game - A/D turn and Q/E strafe, or the game\'s keys.');
    say('/xihq controls [movement|camera on|off] - those modes on another server.');
    say('/xihq server [reset | auto | list | <profile>] - this server\'s rules and what XIHQ learned.');
    say('/xihq ui on|off - XIHQ\'s windows and HUD.');
    say('/xihq hide [on|off] - hide all of XIHQ for a screenshot (Ctrl+Z).');
    say('/xihq hudlayout [1-4] - move and size the HUD, or switch layout.');
    say('/xihq hudcheck - why a HUD element is missing.');
    say('/xihq zone [fade on|off] [title on|off|show|seconds] - zone change fade and title.');
    say('/xihq gains [on|off|test|seconds] - pop-ups for items, gil and points gained.');
    say('/xihq guild [buy|sell <n> <item>|yes|no] - the guild shop that is open: buy or sell, asked first.');
    say('/xihq map quality [low|medium|high] - how sharp zone maps are.');
    say('/xihq stop - stop the macros running.');
    say('/xihq targetmark [on|off | arrow|ring|self on|off | size 0.5-2 | opacity 0.1-1 | probe] - target arrow and ring.');
    say('/xihq statuscheck - why a status effect is missing.');
    say('/xihq win character|inventory|actions|system|party|target|parameters|hotbar1|hotbar2|menubar - show or hide one.');
    say('/xihq shot - a screenshot with XIHQ\'s windows, to Ashita\\screenshots.');
    say('/xihq debug - log to Ashita\\logs\\xihq-debug.log.');
    say('/xihq perf [seconds|stop] - what XIHQ costs a frame, in milliseconds.');
    say('/xihq safe on|off - XIHQ doesn\'t run from the next load (or hold Shift as it loads).');
    say('/xihq patches on|off - changes to the game\'s code (from the next load).');
    say('/xihq update [check | rollback | auto on|off | daily on|off | beta on|off] - install the newest release.');
    say('/wiki [words] - its wiki page, in your browser. /xihq wiki [site <name>] - which wiki.');
    say('/xihq export actions - every action, to config\\addons\\xihq\\actions.json.');
    say('/xihq import xiui - bring over the hotbars from XIUI.');
    say('/xihq talkprompt 31|32|33|37|34 - test the NPC line wait code.');
    say('/xihq inputstate - what the game thinks is held.');
    say('/xihq unstick - get the game out of a stuck mouse button (its arrow cursor).');
    say('/xihq target self on|off - whether a click in the world can target your own character.');
    say('/xihq cursor - bring a lost mouse cursor back.');
    say('/xihq cursor size <n|auto> - hover cursors at n% of the arrow, or Auto (the arrow\'s size).');
    say('/xihq camtrace [seconds] - log the camera every frame.');
    say('/xihq camzoom <yalms> - set the camera zoom (for tests).');
    say('/xihq camturn <degrees> [seconds] [up degrees] - swing the camera view, + right, + up (for tests).');
    say('/xihq camreach <yalms> - write the camera limit patch under XIHQ (for tests: it is put back).');
    say('/xihq camnative [on|off] - walls: the game\'s own camera collision (on, the default) or XIHQ\'s older one (off).');
    say('/xihq camgame [on|off] - walls: the camera goes through the game\'s own wall test, and what it answers is drawn (on by default).');
    say('/xihq pad [on|off] - controller mode.');
    say('/xihq camfeel [pivot game|char] [give on|off] [steer autorun|keys] [smooth s] [height y] [lock on|off] - camera follow, steering and the lock-on.');
    say('/xihq jump [on|off] [emote on|off] - whether Space jumps, and with the /jump emote.');
    say('/xihq jumptest [tune ...|find|lift y|hold y s|drop|goto x y h|watch s|ground|bones|hop [off|live]|liftwatch s|motion|players|motionfind|flatten|unflatten|stop] - jump research (debug log).');
end

ashita.events.register('command', 'xihq_command', function (e)
    if failsafe.tripped then
        if tostring(e.command or ''):lower():match('^/xihq') then
            e.blocked = true;
            say('XI:HQ is off after a crash this load. /addon reload xihq to try again.');
        end
        return;
    end
    -- gear sets: /equipset N and /lockstyleset N (typed or a macro's) for a set changed in XIHQ's Gear Sets
    if xui.settings.ui.enabled then
        local ok, took = pcall(function () return require('modules.ui.gearsets').command(e.command); end);
        if ok and took then e.blocked = true; return; end
    end
    -- /sea, /search, /blacklist, /seacom, /friendlist: XIHQ's Social instead of the game's menus (modules/ui/social)
    do
        local ok, took = pcall(function () return require('modules.ui.social').command(e.command); end);
        if ok and took then e.blocked = true; return; end
    end
    -- /lsmes, /makelinkpearl, /breaklinkpearl, /sack, ...: XIHQ's Linkshells instead (modules/ui/linkshell)
    do
        local ok, took = pcall(function () return require('modules.ui.linkshell').command(e.command); end);
        if ok and took then e.blocked = true; return; end
    end
    local args = e.command:args();
    -- Ashita's /screenshot from the same PrintScreen press XIHQ took (the kit binds it): XIHQ's shot only
    if #args > 0 and args[1]:lower() == '/screenshot' and require('lib.shot').fromKey() then
        e.blocked = true;
        debug.log('shot: Ashita\'s %s dropped (XIHQ took this PrintScreen)', e.command);
        return;
    end
    -- /wiki <words>: an FFXI wiki's page, in the browser (lib/wiki)
    if #args > 0 and args[1]:lower() == '/wiki' then
        e.blocked = true;
        local ok, err = pcall(require('lib.wiki').slash, e.command:match('^%S+%s*(.-)%s*$'));
        if not ok then say('Wiki: ' .. tostring(err)); end
        return;
    end
    -- /xifui: the name before 0.9.0, kept through the beta for habits and macros
    if #args == 0 or not args[1]:any('/xihq', '/xifui', '/xui') then return; end
    e.blocked = true;

    local s = xui.settings.chat;
    if #args == 1 or args[2]:any('config', 'settings') then
        hideall.show();
        config.toggle();
    elseif args[2]:any('help') then
        help();
    elseif args[2]:any('guide') and args[3] and args[3]:any('pictures') then
        -- /xihq guide pictures [on|off]: the Help Guide's pictures, downloaded, or links only
        local u, v = xui.settings.ui, args[4] and args[4]:lower();
        if v == 'on' or v == 'off' then
            u.help_pictures = v == 'on';
            save();
            require('modules.ui.helppics').reset();
        elseif v then say('Use /xihq guide pictures on|off.'); return; end
        say(u.help_pictures ~= false and 'XIHQ Help Guide pictures: on.' or 'XIHQ Help Guide pictures: off (links only).');
    elseif args[2]:any('guide') then
        hideall.show();
        require('modules.ui.windows.help').open(ui.wm);
    elseif args[2]:any('hide') then
        -- /xihq hide [on|off]: all of XIHQ hidden for a screenshot, or back (Ctrl+Z)
        local v = args[3] and args[3]:lower();
        if v and v ~= 'on' and v ~= 'off' then say('Usage: /xihq hide [on|off]'); return; end
        if rawget(xui.settings, 'classic') == true then say('XIHQ is off (classic mode).'); return; end
        if v == nil then hideall.toggle(); elseif not hideall.set(v == 'on') then
            say(hideall.hidden and 'XI:HQ UI already hidden.' or 'XI:HQ UI already shown.');
        end
    elseif #args == 2 and args[2]:any('off', 'classic') then
        xui.setClassic(true);
    elseif #args == 2 and args[2]:any('on') then
        xui.setClassic(false);
        pcall(require('modules.ui.zoning').comeBack);   -- and anything faded out, back
    elseif #args == 2 and args[2]:any('toggle') then
        xui.setClassic(rawget(xui.settings, 'classic') ~= true);
    elseif #args == 2 and args[2]:any('stop') then
        local n = require('modules.ui.macrolang').stopAll();
        say(n > 0 and ('Stopped %d macro%s.'):format(n, n == 1 and '' or 's') or 'No macros running.');
    elseif args[2]:any('chat') and args[3] and args[3]:any('shadow') then
        -- /xihq chat shadow [glyph|band|none]: the chat text's shadow (no word: says which)
        local v = (args[4] or ''):lower();
        if v == 'glyph' or v == 'band' then s.shadow, s.shadow_style = true, v;
        elseif v == 'none' or v == 'off' then s.shadow = false;
        elseif v ~= '' then say('Usage: /xihq chat shadow glyph|band|none'); return; end
        if v ~= '' then save(); end
        say('Chat shadow: ' .. (not s.shadow and 'none' or (s.shadow_style == 'band' and 'band' or 'glyph')) .. '.');
    elseif args[2]:any('chat') and args[3] then
        s.enabled = args[3]:any('on', '1', 'true');
        save();
        say('Chat window ' .. (s.enabled and 'on.' or 'off.'));
    elseif args[2]:any('native') and args[3] then
        s.hide_native = args[3]:any('off', '0', 'false');
        save();
        say('The game\'s chat log is ' .. (s.hide_native and 'hidden.' or 'shown.'));
    elseif args[2]:any('safe') then
        local v = (args[3] or ''):lower();
        if v ~= 'on' and v ~= 'off' then say('Usage: /xihq safe on|off'); return; end
        safemode.setSafe(v == 'on');
        say(v == 'on' and 'Safe mode on from the next load: XIHQ won\'t run. /xihq safe off to undo.' or 'Safe mode off.');
    elseif args[2]:any('patches') then
        local v = (args[3] or ''):lower();
        if v ~= 'on' and v ~= 'off' then
            say('Patches ' .. (safemode.patches and 'on' or 'off') .. '. Usage: /xihq patches on|off');
            return;
        end
        safemode.setPatches(v == 'on');
        say('Patches ' .. v .. ' from the next load. /addon reload xihq');
    elseif args[2]:any('report', 'menugap') then
        require('modules.ui.menugap').command(args);
    elseif args[2]:any('shot', 'screenshot') then
        require('lib.shot').slash(args, say);
    elseif args[2]:any('update') then
        require('lib.update').slash(args);
    elseif args[2]:any('wiki') then
        require('lib.wiki').command(args);
    elseif args[2]:any('debug') and args[3] and args[3]:any('bake') then
        -- /xihq debug bake [on|off]: XIV text drawn once with its shadow (modules/ui/xivfont), to compare
        local xf = require('modules.ui.xivfont');
        if args[4] then xf.bake = args[4]:any('on', '1', 'true'); end
        if not xf.bake then xf.dropPages(); end
        say(('XIV text drawn once with its shadow: %s (%d page%s, %.0f MB).'):format(xf.bake and 'on' or 'off',
            #xf.pages, #xf.pages == 1 and '' or 's', xf.heldKb() / 1024));
    elseif args[2]:any('debug') and args[3] and args[3]:any('glyphs') then
        -- /xihq debug glyphs [small|full]: XIV text's glyph sheets in 2 bytes a pixel or 4 (modules/ui/xivfont), to compare
        local xf, g = require('modules.ui.xivfont'), require('modules.ui.gfx');
        if args[4] then xf.setSheetFormat(args[4]:any('small', 'on', 'a8l8') and g.A8L8 or nil); end
        local kb, n = xf.sheetsKb();
        say(('Glyph sheets: %s (%d loaded, %.1f MB).'):format(xf.sheetFormat and 'small (2 bytes a pixel)' or 'full (4 bytes a pixel)',
            n, kb / 1024));
    elseif args[2]:any('debug') and args[3] and args[3]:any('colours', 'colors') then
        -- /xihq debug colours [lua|imgui]: colours packed in Lua, not asked of ImGui each time (modules/ui/theme
        -- M.luaU32), to compare
        local th = require('modules.ui.theme');
        if args[4] then th.luaU32 = args[4]:any('lua', 'on', '1', 'true'); end
        say(('Colours packed: %s.'):format(th.luaU32 and 'in Lua' or 'by ImGui'));
    elseif args[2]:any('debug') and args[3] and args[3]:any('tiles') then
        -- /xihq debug tiles [on|off]: windows' repeating pieces drawn from a texture of them made repeated
        -- (modules/ui/gfx M.tiled), to compare
        local th = require('modules.ui.theme');
        if args[4] then th.bakeTiles = args[4]:any('on', '1', 'true'); end
        say(('Repeating pieces drawn from one made texture: %s (%d made).'):format(th.bakeTiles and 'on' or 'off',
            require('modules.ui.gfx').tilesMade));
    elseif args[2]:any('debug') and args[3] and args[3]:any('beat') then
        local on = beat.set(not (args[4] and args[4]:any('off')));
        say(on and 'Heartbeat on: writing Ashita\\logs\\xihq-beat.log every frame. /xihq debug beat off to stop.'
            or 'Heartbeat off.');
    elseif args[2]:any('debug') then
        -- /xihq debug [on|off]: no word turns it the other way
        local want = debug.wanted(args[3], debug.on);
        if want == nil then say('Usage: /xihq debug [on|off]'); return; end
        local was = debug.on;
        debug.set(want);
        say('Debugging ' .. (debug.on and 'on' or 'off') .. (was == debug.on and ' (already)' or '')
            .. (debug.on and ': writing Ashita\\logs\\xihq-debug.log. /xihq debug off to stop.' or '.'));
        debug.log('debug on');
        if debug.on then camera.debugStarted(); end
    elseif args[2]:any('others', 'addons') then
        require('modules.others').slash(args);
    elseif args[2]:any('camera') and args[3] then
        xui.settings.camera.enabled = args[3]:any('on', '1', 'true');
        camera.settingsChanged(xui.settings.camera);
        save();
        say('Mouselook ' .. (xui.settings.camera.enabled and 'on.' or 'off.'));
        if xui.settings.camera.enabled and not gate.allowed('camera') then
            gate.slash({ 'xihq', 'controls', 'camera', 'on' }, xihqWindows());
        end
    elseif args[2]:any('keys') and args[3] and args[3]:any('wow', 'game') then
        keys.usePreset(args[3]:lower());
        say('Keys: ' .. keys.PRESETS[args[3]:lower()].label .. '.');
        if args[3]:lower() == 'wow' and not gate.allowed('movement') then
            gate.slash({ 'xihq', 'controls', 'movement', 'on' }, xihqWindows());
        end
    elseif args[2]:any('bind') then
        -- /xihq bind <control> <key|none|default> [2]: a control's key without the Keybinds page (the key as its
        -- DIK code, 0x43 = F9; Ctrl/Shift/Alt added as on the page)
        local a, v = args[3] and keys.byId[args[3]], (args[4] or ''):lower();
        local k = (v == 'none') and 0 or tonumber(v);
        if not a or (v ~= 'default' and not k) then
            say('Usage: /xihq bind <control> <key code|none|default> [2]'); return;
        end
        local slot = tonumber(args[5]);
        if slot ~= nil and slot ~= 1 and slot ~= 2 then say('Usage: /xihq bind <control> <key code|none|default> [2]'); return; end
        keys.captureNote = nil;
        if v == 'default' then keys.unbind(a.id, slot); else keys.assign(a.id, k, slot or 1); end
        if keys.captureNote == 'Not a key: kept as it was.' then say(('%s: not a key code.'):format(args[4])); return; end
        local dik = require('modules.keys.dik');
        say(('%s: %s, Secondary %s.'):format(a.label, dik.name(keys.keyFor(a.id)), dik.name(keys.keyFor(a.id, 2))));
    elseif args[2]:any('server') then
        require('lib.serverprofile').slash(args, say);
    elseif args[2]:any('controls') then
        gate.slash(args, xihqWindows());
    elseif args[2]:any('import') and args[3] and args[3]:any('xiui') then
        -- /xihq import xiui: XIUI's hotbars brought over (modules/ui/xiuiimport)
        require('modules.ui.xiuiimport').open();
    elseif args[2]:any('tabask') then
        -- /xihq tabask reset: the "Tab targeting" question again on this character (modules/ui/tabask)
        if args[3] and args[3]:any('reset') then
            xui.settings.ui.tab_asked = false;
            require('modules.ui.tabask').reset();
            save();
            say('Tab targeting asks again in a moment.');
        else
            say('Usage: /xihq tabask reset');
        end
    elseif args[2]:any('welcome') then
        -- /xihq welcome reset: the first load's welcome again (it was answered)
        if args[3] and args[3]:any('reset') then
            require('modules.ui.welcome').reset();
            say('The welcome comes again in a moment.');
        else
            say('Usage: /xihq welcome reset');
        end
    elseif args[2]:any('target') and args[3] and args[3]:any('info') then
        -- /xihq target info [index]: how far your target is, how far above or below, and what Tab's level check
        -- makes of it (modules/targeting reachable)
        local okH, here = pcall(function ()
            local idx = targeting.current();
            if idx == 0 then return 'none'; end
            local cam = targeting.camera();
            local ent = AshitaCore:GetMemoryManager():GetEntity();
            local sx, sy = targeting.project(cam, ent:GetLocalPositionX(idx), ent:GetLocalPositionZ(idx) - 2, ent:GetLocalPositionY(idx));
            return ('%.0f,%.0f'):format(sx or -1, sy or -1);
        end);
        debug.log('target: info: the game: %s; XIHQ projects 2 up from the target at %s', tostring(select(2, pcall(targeting.gameOwnText))),
            okH and tostring(here) or '?');
        local i = targeting.levelInfo(tonumber(args[4] or ''));
        if not i then
            local okO, own = pcall(targeting.gameOwnText);
            say('Target info: no entity targeted. The game: ' .. (okO and tostring(own) or '?'));
            debug.log('target: info: none; the game: %s', okO and tostring(own) or '?');
            return;
        end
        local seen = ({ clear = 'in sight', blocked = 'behind a wall or floor', door = 'behind a closed door',
            unknown = 'sight unknown' })[i.sight]
            or 'sight unknown';
        local msg = ('Target %d %s: %.1f yalms away, %.1f %s (you %.1f, it %.1f). Band allows %.1f; %s: %s.'):format(
            i.index, tostring(i.name or '?'), i.dist, math.abs(i.dz), i.dz > 0 and 'below' or 'above', i.myZ, i.z,
            i.allowed, seen, (i.reachable and i.sight ~= 'blocked') and 'Tab can pick it' or 'Tab skips it');
        say(msg);
        debug.log('target: info: %s', msg);
    elseif args[2]:any('target') and args[3] and args[3]:any('game', 'tabself', 'padself') then
        -- /xihq target game on|off: the game's own targeting on Tab and the D-pad's left / right
        -- /xihq target tabself|padself on|off: Tab / the D-pad with nothing targeted starts on yourself
        local u = xui.settings.ui;
        local key = ({ game = 'game_target', tabself = 'tab_self', padself = 'pad_self' })[args[3]:lower()];
        if args[4] then
            u[key] = args[4]:any('on', '1', 'true');
            if key == 'game_target' then keys.rebuild(); end   -- (Tab: the game's or XIHQ's)
            save();
        end
        say(targeting.describe(u));
    elseif args[2]:any('target') and args[3] and args[3]:any('self') then
        -- /xihq target self on|off: whether a click in the world can target your own character
        local u = xui.settings.ui;
        if args[4] then u.click_self = args[4]:any('on', '1', 'true'); save(); end
        say('Click to target self: ' .. (rawget(u, 'click_self') == true and 'on' or 'off') ..
            " (the party list, F1 and <me> always do).");
    elseif args[2]:any('ui') and args[3] then
        xui.settings.ui.enabled = args[3]:any('on', '1', 'true');
        if xui.settings.ui.enabled then pcall(require('modules.ui.zoning').comeBack); end   -- faded out: back now
        targeting.enabled = xui.settings.ui.enabled and xui.settings.ui.click_target;
        pcall(ui.ownWindows, xui.settings.ui);   -- shops, the auction house and trades follow
        keys.rebuild();
        save();
        say('XIHQ windows ' .. (xui.settings.ui.enabled and 'on.' or 'off.'));
    elseif args[2]:any('hudlayout', 'hud') then
        local n = tonumber(args[3] or '');
        if args[3] and not (n and n >= 1 and n <= 4) then say('Usage: /xihq hudlayout [1-4]'); return; end
        local msg = ui.hudLayout(n);
        if msg then say(msg); end
    elseif args[2]:any('hudcheck') then
        -- what each HUD element did last frame: whether it was to be shown, where, and whether it drew
        local wm = ui.wm;
        say(('HUD check: XIHQ windows shown %s, frames drawn %d.'):format(tostring(ui.shown()), wm.frames or 0));
        for _, def in ipairs(wm.list) do
            if def.hud then
                local i = wm.hudInfo[def.id];
                if not i then
                    say(def.id .. ': not reached this session');
                else
                    say(('%s: show=%s open=%s editing=%s screen=%s base=%s at %s,%s size %sx%s s=%s began=%s drew=%s%s%s'):format(
                        def.id, tostring(i.show), tostring(i.open), tostring(i.editing), tostring(i.screen), tostring(i.base),
                        tostring(i.x), tostring(i.y), tostring(i.w), tostring(i.h), tostring(i.s), tostring(i.began),
                        tostring(i.drew), i.err and (' ERROR ' .. i.err) or '', i.drawErr and (' DRAW ERROR ' .. i.drawErr) or ''));
                end
            end
        end
    elseif args[2]:any('guild') then
        local rest = {};
        for k = 3, #args do rest[#rest + 1] = args[k]; end
        say(require('modules.ui.guild').command(rest));
    elseif args[2]:any('gains', 'gain') then
        local u = xui.settings.ui;
        local v = (args[3] or ''):lower();
        local wm = require('modules.ui.wm');
        if v == 'on' then wm.open('gains'); save();
        elseif v == 'off' then wm.close('gains'); save();
        elseif v == 'test' then require('modules.ui.gains').test(); return;
        elseif tonumber(v) and tonumber(v) >= 1 and tonumber(v) <= 15 then u.gains_for = tonumber(v); save();
        elseif v ~= '' then say('Usage: /xihq gains [on|off|test|1-15 seconds]'); return;
        end
        say(('Gains: %s, %s s.'):format(wm.isOpen('gains') and 'on' or 'off', tostring(tonumber(rawget(u, 'gains_for')) or 4)));
    elseif args[2]:any('zone') then
        local u = xui.settings.ui;
        local what, v = (args[3] or ''):lower(), (args[4] or ''):lower();
        if what == 'fade' and (v == 'on' or v == 'off') then u.zone_fade = (v == 'on'); save();
        elseif what == 'title' and (v == 'on' or v == 'off') then u.zone_title = (v == 'on'); save();
        elseif what == 'title' and tonumber(v) and tonumber(v) >= 0 and tonumber(v) <= 10 then
            u.zone_title_after = tonumber(v); save();
        elseif what == 'title' and v == 'show' then
            local zoning = require('modules.ui.zoning');
            local zone = zoning.zone;
            if zone == nil then
                local okZ, z = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end);
                zone = okZ and z or nil;
            end
            if zone then require('modules.ui.zonetitle').show(zone, zoning.mog); else say('Not in a zone yet.'); end
            return;
        elseif what ~= '' then
            say('Usage: /xihq zone [fade on|off] [title on|off|show|0-10 seconds]');
            return;
        end
        say(('Zone changes: fade %s, title %s (%s s after).'):format(rawget(u, 'zone_fade') == false and 'off' or 'on',
            rawget(u, 'zone_title') == false and 'off' or 'on', tostring(tonumber(rawget(u, 'zone_title_after')) or 1)));
    elseif args[2]:any('targetmark', 'targetmarks', 'marker', 'markers') then
        local line, changed = require('modules.ui.targetmark').command(xui.settings.ui, args[3], args[4]);
        if changed then save(); end
        say(line);
    elseif args[2]:any('entities') then
        -- /xihq entities [yalms]: every entity slot near you, to the log (and how many here)
        local lines = targeting.dump(args[3]);
        local dbg = require('lib.debug');
        local was = dbg.on;
        dbg.on = true;   -- written whether /xihq debug is on or not
        for _, l in ipairs(lines) do dbg.log('entities: %s', l); end
        dbg.on = was;
        say(('%d entities within %s yalms: written to the debug log.'):format(#lines, args[3] or '15'));
    elseif args[2]:any('statuscheck') then
        local dbg = require('lib.debug');
        local was = dbg.on;
        dbg.on = true;   -- written whether /xihq debug is on or not
        local ids = {};
        for i = 3, #args do ids[#ids + 1] = tonumber(args[i]); end   -- /xihq statuscheck 249 43: what the game has for them
        for _, line in ipairs(require('modules.ui.statuses').check(ids)) do say(line); dbg.log('statuscheck: %s', line); end
        dbg.on = was;
    elseif args[2]:any('win', 'window') and args[3] then
        local id = args[3]:lower();
        if ui.wm.defs[id] then ui.wm.toggle(id); else say('No window "' .. id .. '".'); end
    elseif args[2]:any('pad', 'controller') then
        local p = require('modules.pad.init');
        local S = rawget(xui.settings, 'pad');
        if args[3] and args[3]:any('mode') then   -- /xihq pad mode mouse|gamepad
            local v = ({ mouse = 'mouse', keyboard = 'mouse', gamepad = 'pad', pad = 'pad', controller = 'pad' })[(args[4] or ''):lower()];
            if v then p.setInputMode(v); elseif args[4] then say('Use /xihq pad mode mouse|gamepad.'); return; end
            local cur = p.inputMode();
            say((cur == 'pad' and 'Gamepad mode' or cur == 'mouse' and 'Mouse mode' or 'Mouse mode (not chosen)') .. '.');
            return;
        end
        -- /xihq pad on|off: Gamepad mode (the cross hotbar) or Mouse mode, as the Settings switch
        if args[3] and args[3]:any('on', 'off') and type(S) == 'table' then
            p.setEnabled(args[3]:any('on'));
            save();
        end
        say(p.describe());
    elseif args[2]:any('cursor') and args[3] and args[3]:any('size') then
        -- /xihq cursor size [n|auto]: XIHQ's cursors at n% of their HUD size, or Auto (with the HUD)
        local u, cur = xui.settings.ui, require('modules.ui.cursor');
        local v = args[4] and args[4]:lower();
        if v == 'auto' then u.cursor_size = 0; save();
        elseif v and tonumber(v) and tonumber(v) >= 25 and tonumber(v) <= 500 then u.cursor_size = math.floor(tonumber(v)); save();
        elseif v then say('Use /xihq cursor size <25-500|auto>.'); return; end
        for _, line in ipairs(cur.describe(u)) do say(line); end
    elseif args[2]:any('cursor') and args[3] and args[3]:any('hover') then
        -- /xihq cursor hover [on|off]: XIHQ's hover cursors (talk, interact, attack...) on or off
        local u, cur = xui.settings.ui, require('modules.ui.cursor');
        local changed, usage = cur.hoverSetting(u, args[4]);
        if changed == nil then say(usage); return; end
        if changed then save(); end
        for _, line in ipairs(cur.describe(u)) do say(line); end
    elseif args[2]:any('cursor') then
        require('modules.ui.cursor').normalize(say);
    elseif args[2]:any('map', 'maps') then
        local line, changed = require('lib.maps').command(xui.settings.ui, args[3], args[4]);
        if changed then save(); end
        say(line);
    elseif args[2]:any('mem') then
        for _, line in ipairs(memwatch.report()) do say(line); end
    elseif args[2]:any('perf') then
        -- /xihq perf [seconds|stop]: each part's milliseconds a frame (lib/perf)
        perf.sys.say = say;
        if args[3] and args[3]:any('stop') then
            if not perf.stop() then say('XI:HQ perf: not running.'); end
        else
            local word3 = args[3] and args[3]:lower();
            local secs, why = perf.start(tonumber(args[3]) or nil,
                (word3 == 'lines' or (args[4] and args[4]:lower() == 'lines')) and 'lines' or nil);
            if secs then say(('XI:HQ perf: timing %d seconds%s...'):format(secs, why and (' (' .. why .. ')') or ''));
            elseif why == perf.LINES_OFF_WHY then say(why);
            else say('XI:HQ perf: ' .. tostring(why) .. ' (/xihq perf stop).'); end
        end
    elseif args[2]:any('unstick') then
        local wait = require('modules.camera.buttons').unstick();
        say(wait == 'the target' and 'Mouse buttons released. The rest follows once nothing is targeted (Esc).'
            or wait == 'the event' and 'Mouse buttons released. The rest follows once the event ends.'
            or 'Mouse buttons released.');
    elseif args[2]:any('inputstate') then
        if not debug.on then debug.on = true; say('Debugging on: writing Ashita\\logs\\xihq-debug.log.'); end
        require('modules.camera.buttons').report(say);
    elseif args[2]:any('camtrace') then
        if not debug.on then debug.on = true; say('Debugging on: writing Ashita\\logs\\xihq-debug.log.'); end
        camera.startTrace(tonumber(args[3] or '') or 5);
        say('Logging the camera every frame for ' .. (tonumber(args[3] or '') or 5) .. ' seconds.');
    elseif args[2]:any('camreach') then
        say(require('modules.camera.reach').poke(args[3]) and 'Camera limit poked.' or 'Camera limit: not poked.');
    elseif args[2]:any('camturn') then
        say(camera.turnTo(args[3], args[4], args[5]) and 'Camera turning.' or 'Camera turn: not started.');
    elseif args[2]:any('camzoom') then
        say(camera.zoomTo(args[3]) and ('Camera zoom: %.1f.'):format(camera.O.dist) or 'Camera zoom: not set.');
    elseif args[2]:any('camgame') then
        local v = (args[3] or ''):lower();
        if v == 'on' or v == 'off' then camera.setCamgame(v == 'on'); end
        say('Camera through the game\'s wall test: ' .. (camera.camgame and 'on' or 'off') .. '.');
    elseif args[2]:any('camnative') then
        local v = (args[3] or ''):lower();
        if v == 'on' then camera.native = true; elseif v == 'off' then camera.native = false; end
        camera.O.near, camera.O.pullView, camera.O.wallAt = nil, nil, nil;
        say('Game camera collision: ' .. (camera.native and 'on' or 'off') .. '.');
    elseif args[2]:any('camfeel') then
        local c = xui.settings.camera;
        local what, v = (args[3] or ''):lower(), (args[4] or ''):lower();
        if what == 'pivot' and (v == 'char' or v == 'game') then c.pivot, c.pivot_set = v, true;
        elseif what == 'give' and (v == 'on' or v == 'off') then c.give = (v == 'on');
        elseif what == 'steer' and (v == 'autorun' or v == 'keys') then c.steer = v;
        elseif what == 'smooth' and tonumber(v) and tonumber(v) >= 0 and tonumber(v) <= 0.5 then c.smooth = tonumber(v);
        elseif what == 'height' and tonumber(v) and tonumber(v) >= camera.HEIGHT_MIN and tonumber(v) <= camera.HEIGHT_MAX then
            c.height = tonumber(v);
        elseif what == 'back' and (v == 'hook' or v == 'game' or v == 'autorun') then
            camera.backMode = v;   -- a probe switch (not saved, not in the usage)
            say('Backing up: ' .. v .. '.');
            return;
        elseif what == 'lock' and (v == 'on' or v == 'off') then
            if not camera.on() then say("Mouselook is off; H is the game's own lock-on."); return; end
            lock.set(v == 'on');   -- not a setting: the lock now (also the Lock on / off key)
            return;
        elseif what ~= '' then
            say('Usage: /xihq camfeel [pivot game|char] [give on|off] [steer autorun|keys] [smooth 0-0.5] [height -1-1.5] [lock on|off]');
            return;
        end
        if what ~= '' then save(); end
        say(('Camera feel: pivot %s, give %s, steer %s, smooth %.2f s, height %+.2f, lock %s.'):format(rawget(c, 'pivot') or 'game',
            rawget(c, 'give') == false and 'off' or 'on', rawget(c, 'steer') or 'autorun',
            tonumber(rawget(c, 'smooth')) or 0.1, tonumber(rawget(c, 'height')) or 0, lock.on and 'on' or 'off'));
    elseif args[2]:any('facetest') then
        if not debug.on then debug.on = true; say('Debugging on: writing Ashita\\logs\\xihq-debug.log.'); end
        say(camera.faceTest());
    elseif args[2]:any('jump') then
        local j = xui.settings.jump;
        local what, v = (args[3] or ''):lower(), (args[4] or ''):lower();
        if what == 'emote' and v:any('on', 'off') then
            j.emote_anim, j.emote_set = v == 'on', true;
            jump.configure(j);
            save();
        elseif what:any('on', 'off') then   -- (the same as the 'Space jumps' setting)
            j.enabled, xui.settings.chat.open_space = what == 'on', what == 'off';
            jump.configure(j);
            keys.rebuild();
            save();
            say(what == 'on' and 'Space jumps.' or 'Space opens the chat line.');
            return;
        elseif what ~= '' then
            say('Usage: /xihq jump [on|off] [emote on|off]');
            return;
        end
        say(rawget(j, 'emote_anim') == true and 'Jump: with the /jump emote.' or 'Jump: without the emote.');
    elseif args[2]:any('jumptest') and args[3] and args[3]:any('tune') then
        if not debug.on then debug.on = true; say('Debugging on: writing Ashita\\logs\\xihq-debug.log.'); end
        say('Jump test: ' .. jump.tune(args[4], args[5] and args[5]:lower()));
    elseif args[2]:any('jumptest') then
        if not debug.on then debug.on = true; say('Debugging on: writing Ashita\\logs\\xihq-debug.log.'); end
        local _, msg = pcall(jumpprobe.command, args);
        say('Jump test: ' .. tostring(msg));
    elseif args[2]:any('ahroute') then
        local A = require('modules.ui.auction');
        if args[3] then A.forceGame = args[3]:lower() == 'game'; end
        say(('Auction House lists: %s.'):format(A.route() == 'game' and "through the game's menu" or "XI:HQ's own"));
    elseif args[2]:any('dumpgame') then
        local ok, path, size, base = pcall(require('lib.dump').run);
        if ok and path then
            say(('Wrote %s (%.1f MB, from %08X).'):format(path, size / 1048576, base));
        else
            say('Dump failed: ' .. tostring(ok and size or path));
        end
    elseif args[2]:any('talkprompt') then
        local talk = require('modules.ui.windows.talk');
        local code = (args[3] or ''):upper():gsub('^7F', '');
        if talk.PROMPTS[code] then
            talk.prompt = code;
            say('Lines the game waits on now reach it as 7F ' .. code .. (code == '31' and ' (its own).' or ' (a test).'));
        else
            say('Now 7F ' .. talk.prompt .. '. Try: /xihq talkprompt 31|32|33|37|34');
        end
    elseif args[2]:any('export') and args[3] and args[3]:any('actions') then
        local ok, path, n = pcall(require('modules.ui.actexport').write);
        if ok and path then
            say(('Wrote %s (%d actions).'):format(path, n));
        else
            say('Export failed: ' .. tostring(ok and n or path));
        end
    elseif args[2]:any('testdrive') then
        -- /xihq testdrive on|once|off|stop|status|steps: step files run in game (debug builds only)
        if testdrive then testdrive.slash(args, say); else say('No test driver in this build.'); end
    elseif args[2]:any('menu') then
        say(('Open menu: "%s"'):fmt(require('lib.gamestate').menu()));
    else
        help();
    end
end);
