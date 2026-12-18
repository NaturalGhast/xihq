--[[
* XIHQ - every setting in XIHQ Configuration, as data. The window (modules/ui/windows/xihqconfig) draws its
* category list, its pages, search and "Reset this page" from this; nothing here draws.
*
* To add a setting, add one entry to M.ENTRIES (in the order it's shown on its page):
*
*   { page = 'chat.text', group = 'Text', kind = 'toggle', key = 'chat.shadow', label = 'Text shadow',
*     tip = 'Shown on hover.', default = true, cmd = '/xihq ...' },
*
*   page     a page id from M.PAGES (add a page there: id 'category.page', a name; a category from M.CATEGORIES)
*   group    the small heading it sits under (a new heading where the group changes)
*   key      where it's saved: 'table.field' in XIHQ's settings ('ui.hotbar_opts.per_job' for deeper ones).
*            Saved names never change: players' settings carry over. at = function (env) return tbl end
*            instead of the table path, for a table kept elsewhere (key is still the entry's id then).
*   kind     toggle   on / off. default true: on unless saved off; default false: off unless saved on
*            slider   min, max, step, fmt = function (v) return text end
*            choice   options = { { value, 'Label' }, ... } or function (env) returning that
*            action   button = 'Button text', run = function (env) end
*            custom   draw = function (ctx, rows, env) end, or draw = 'name' (xihqconfig's own CUSTOM[name]);
*                     label and search = 'words' so search finds it; reset = function (env) end for its part
*                     of "Reset this page"
*            note     text = '...' (or a function (env))
*   default  its value when nothing is saved (and what "Reset this page" puts back). Match xihq.lua's defaults.
*   depends  'table.field' of a toggle it needs ('!table.field': needs it off), or function (env) -> bool.
*            Shown indented and greyed while that's off.
*   after    function (env) run once it changes (relayout, rebuild...).
*   show     function (env) -> bool: drawn only when true.
*   get, set function (env) / (env, v): for values not kept in a settings table (a window open, a file).
*   reset    false: left alone by "Reset this page".
*   cmd      the /xihq command that changes it too (the docs and search list it).
*
* env (given to every function): { S = XIHQ's settings, save = fn, chat = the chat module, config = modules/config }.
* Text: terse. Say what it does, not how XIV does it.
--]]

local M = {};

-- The left-hand list. A category with no pages that have entries isn't shown.
M.CATEGORIES = {
    { id = 'general',    name = 'General' },
    { id = 'hud',        name = 'HUD & Windows' },
    { id = 'hotbars',    name = 'Hotbars' },
    { id = 'input',      name = 'Keys & Mouse' },
    { id = 'controller', name = 'Controller' },
    { id = 'chat',       name = 'Chat' },
    { id = 'party',      name = 'Party & Targeting' },
    { id = 'quests',     name = 'Quests & Duty Tracker' },
    { id = 'help',       name = 'Wiki & Help' },
    { id = 'updates',    name = 'Updates' },
    { id = 'advanced',   name = 'Advanced' },
};

-- Pages, in order within their category. old: the names they had before 0.9.3 (openSettings('Keybind')).
M.PAGES = {
    { id = 'general.xihq',    cat = 'general',  name = 'XIHQ', old = { 'Windows' } },
    { id = 'general.server',  cat = 'general',  name = 'Server', old = { 'Server' } },
    { id = 'general.addons',  cat = 'general',  name = 'Add-ons' },
    { id = 'hud.size',        cat = 'hud',      name = 'Size' },
    { id = 'hud.look',        cat = 'hud',      name = 'XIV Look' },
    { id = 'hud.screen',      cat = 'hud',      name = 'On Screen' },
    { id = 'hud.bags',        cat = 'hud',      name = 'Bags' },
    { id = 'hud.shops',       cat = 'hud',      name = 'Shops & Trade' },
    { id = 'hud.zone',        cat = 'hud',      name = 'Zone Changes' },
    { id = 'hud.gains',       cat = 'hud',      name = 'Gains' },
    { id = 'hotbars.bars',    cat = 'hotbars',  name = 'Hotbars', old = { 'Hotbars' } },
    { id = 'hotbars.job',     cat = 'hotbars',  name = 'Per Job' },
    { id = 'hotbars.pet',     cat = 'hotbars',  name = 'Pet Bars' },
    { id = 'input.keys',      cat = 'input',    name = 'Keybinds', old = { 'Keybind' } },
    { id = 'input.mouse',     cat = 'input',    name = 'Mouse & Cursor' },
    { id = 'input.camera',    cat = 'input',    name = 'Camera', old = { 'Camera' } },
    { id = 'input.feel',      cat = 'input',    name = 'Camera Feel' },
    { id = 'controller.main', cat = 'controller', name = 'Controller', old = { 'Controller' } },
    { id = 'input.pad',       cat = 'controller', name = 'Gamepad Buttons' },
    { id = 'chat.window',     cat = 'chat',     name = 'Chat Window', old = { 'Chat' } },
    { id = 'chat.text',       cat = 'chat',     name = 'Text' },
    { id = 'chat.colours',    cat = 'chat',     name = 'Colours', old = { 'Chat Colours' } },
    { id = 'chat.tabs',       cat = 'chat',     name = 'Tabs', old = { 'Chat Tabs' } },
    { id = 'chat.npc',        cat = 'chat',     name = 'NPC Dialogue' },
    { id = 'party.target',    cat = 'party',    name = 'Targeting' },
    { id = 'party.list',      cat = 'party',    name = 'Party List' },
    { id = 'party.names',     cat = 'party',    name = 'Names' },
    { id = 'quests.duty',     cat = 'quests',   name = 'Duty Tracker' },
    { id = 'help.wiki',       cat = 'help',     name = 'Wiki', old = { 'Wiki' } },
    { id = 'help.guide',      cat = 'help',     name = 'XIHQ Help Guide' },
    { id = 'updates.main',    cat = 'updates',  name = 'Updates', old = { 'Updates' },
      mark = function () local ok, m = pcall(function () return require('modules.ui.updatespage').mark(); end); return ok and m; end },
    { id = 'advanced.main',   cat = 'advanced', name = 'Advanced' },
};

-- ---------------------------------------------------------------- helpers for the entries

local function pct(v) return ('%d%%'):format(math.floor(v * 100 + 0.5)); end
local function deg(v) return v .. ' deg'; end
local function secs(v) return v .. ' s'; end
local function relayout(env) if env.chat and env.chat.relayout then env.chat.relayout(); end end
local function uiChanged(env) if env.config and env.config.uiChanged then env.config.uiChanged(); end end
local function ownWindows(env)
    pcall(function () require('modules.ui.init').ownWindows(env.S.ui); end);
end
local function wm() return require('modules.ui.wm'); end

M.TS_FORMATS = { '%H:%M', '%H:%M:%S', '%I:%M %p', '[%H:%M]', '[%H:%M:%S]' };
-- XIHQ's base size: 0 grows with the screen; else a percent of 1080p's (ui.base_step).
M.STEPS = { { 0, 'Auto (by screen height)' }, { 100, '100%' }, { 150, '150%' }, { 200, '200%' }, { 300, '300%' } };
-- The mouse cursor's size: 0 is Auto (with the HUD), else a percent of that (ui.cursor_size; /xihq cursor size).
M.CURSOR_SIZES = { { 0, 'Auto' }, { 125, '125%' }, { 150, '150%' }, { 200, '200%' }, { 300, '300%' } };
-- HUD parts shown or hidden on the On Screen page (wm windows; the hotbars there too, as M.HOTBARS). The chat is
-- its own setting (chat.enabled), shown there as well. Rows of these on their own pages are the same setting.
M.ON_SCREEN = { { 'parameters', 'HP / MP / TP' }, { 'castbar', 'Cast bar' }, { 'target', 'Target' },
    { 'targetcast', "Target's cast bar" }, { 'buffs', 'Buffs' }, { 'debuffs', 'Debuffs' }, { 'party', 'Party list' },
    { 'exp', 'EXP bar' }, { 'duty', 'Duty Tracker' }, { 'loot', 'Treasure Pool' }, { 'gains', 'Gains' }, { 'minimap', 'Minimap' },
    { 'menuicons', 'Main menu' }, { 'invgrid', 'Inventory grid' }, { 'gil', 'Gil' }, { 'menubar', 'Menu bar' } };
M.HOTBARS = 10;

-- ---------------------------------------------------------------- the settings

local E = {};
M.ENTRIES = E;
local function add(e) E[#E + 1] = e; return e; end

-- General ------------------------------------------------------------------------------------------------

add{ page = 'general.xihq', group = 'XIHQ', kind = 'toggle', key = 'ui.enabled', label = "XIHQ's windows",
     tip = "Off: the game's own menus and HUD.", default = true, after = uiChanged, cmd = '/xihq ui on|off' };
add{ page = 'general.xihq', group = 'XIHQ', kind = 'note', text = 'All of XIHQ off: Ctrl+Shift+X or /xihq off.' };
add{ page = 'general.xihq', group = 'Menus', kind = 'toggle', key = 'ui.esc_menu', label = 'Esc opens the System menu',
     tip = 'When nothing is open or targeted.', default = true };
add{ page = 'general.xihq', group = 'Menus', kind = 'toggle', key = 'ui.own_menu', label = "'-' opens the System menu",
     tip = "Off: the game's main menu.", default = true, after = uiChanged };
add{ page = 'general.xihq', group = 'Menus', kind = 'toggle', key = 'ui.menu_report', label = 'Help find unsupported menus',
     tip = 'Offers a prefilled GitHub issue when a game menu XIHQ lacks opens. You press Submit.', default = false,
     cmd = '/xihq report' };
add{ page = 'general.xihq', group = 'Menus', kind = 'action', label = 'Unsupported Menu Reporter', button = 'Open...',
     search = 'unsupported uncovered menu report github issue',
     show = function () return require('modules.ui.menugap').waiting(); end,
     run = function () require('modules.ui.menugap').openReporter(); end };

add{ page = 'general.server', kind = 'custom', label = 'Server rules', search = 'server profile rules learned forget',
     draw = function (ctx, rows) require('modules.ui.serverpage').draw(ctx, rows); end, reset = false,
     cmd = '/xihq server' };

add{ page = 'general.addons', group = 'Add-ons that clash with XIHQ', kind = 'toggle', key = 'others.ask',
     label = 'Ask when XIHQ loads beside them', tip = 'XIUI, Minimap and others.', default = true,
     cmd = '/xihq others ask on|off' };
add{ page = 'general.addons', group = 'Add-ons that clash with XIHQ', kind = 'toggle', key = 'others.always',
     label = 'Turn them off without asking', default = false, cmd = '/xihq others always on|off' };

-- HUD & Windows --------------------------------------------------------------------------------------------

add{ page = 'hud.size', group = 'Size', kind = 'choice', key = 'ui.base_step', label = 'Base size',
     tip = 'Auto: 100% at 1080p, 200% at 4K.', default = 0, options = M.STEPS };
add{ page = 'hud.size', group = 'Size', kind = 'slider', key = 'ui.scale', label = 'Default size',
     tip = 'For anything not sized in HUD Layout.', default = 1.0, min = 0.6, max = 1.6, step = 0.05, fmt = pct,
     held = function () wm().holdSize(); end };
add{ page = 'hud.size', group = 'HUD Layout', kind = 'action', label = 'HUD sizes', tip = 'Clears sizes set in HUD Layout.',
     button = 'Apply to every HUD element', run = function (env)
         for _, st in pairs(rawget(env.S.ui, 'windows') or {}) do if type(st) == 'table' then st.size = nil; end end
         env.save();
     end };
add{ page = 'hud.size', group = 'HUD Layout', kind = 'action', label = 'HUD Layout', button = 'Open HUD Layout',
     run = function () require('modules.ui.hudlayout').open(); end, cmd = '/xihq hudlayout' };

add{ page = 'hud.look', group = 'XIV look', kind = 'custom', draw = 'lookStatus', label = 'XIV look imported', search = 'imported' };
add{ page = 'hud.look', group = 'XIV look', kind = 'toggle', key = 'ui.xiv_look', label = "XIV's look",
     tip = "Off: XIHQ's drawn look.", default = true,
     after = function (env) require('modules.ui.theme').useLook(rawget(env.S.ui, 'xiv_look') ~= false); end };
add{ page = 'hud.look', group = 'XIV look', kind = 'toggle', key = 'ui.xiv_fonts', label = "XIV's typefaces",
     tip = 'Off: the system font.', default = true };
add{ page = 'hud.look', group = 'XIV look', kind = 'custom', draw = 'themePicker', label = 'Theme',
     search = 'theme colours dark light classic clear blue', reset = function (env)
         env.S.ui.xiv_theme = 'dark';
         pcall(function () require('modules.ui.themes').sync(env.S.ui); end);
     end };
add{ page = 'hud.look', group = 'XIV look', kind = 'custom', draw = 'xivImport', label = 'Import',
     search = 'import XIV folder client install', reset = false };
add{ page = 'hud.look', group = 'Your themes', kind = 'custom', draw = 'myThemes', label = 'Your themes',
     search = 'new theme colours based on name delete', reset = false };

add{ page = 'hud.screen', group = 'HUD', kind = 'toggle', key = 'ui.native_hud', label = "Show the game's own HUD",
     tip = 'Off: hidden where XIHQ has its own.', default = false };
add{ page = 'hud.screen', group = 'HUD', kind = 'toggle', key = 'ui.hide_in_events', label = 'Hide during events and cutscenes',
     default = true };
add{ page = 'hud.screen', group = 'Maps', kind = 'choice', key = 'ui.map_quality', label = 'Map quality', default = 'medium',
     tip = 'Higher: sharper maps, more of the game\'s memory. Made smaller when the game is short of it.',
     options = { { 'low', 'Low' }, { 'medium', 'Medium' }, { 'high', 'High' } },
     after = function () require('lib.maps').remake(); end, cmd = '/xihq map quality low|medium|high' };
-- A HUD element shown or hidden: key show.<window id>, on the On Screen page unless given another (fields).
local function shown(id, label, fields)
    local e = { page = 'hud.screen', group = 'Shown', kind = 'toggle', key = 'show.' .. id, label = label,
        states = { 'Shown', 'Hidden' }, reset = false, cmd = '/xihq win ' .. id, search = 'show hide ' .. label:lower(),
        get = function () return wm().isOpen(id); end,
        set = function (env, v) if v then wm().open(id); else wm().close(id); end env.save(); end };
    for k, v in pairs(fields or {}) do e[k] = v; end
    return add(e);
end
-- Another row for a setting (its key: of), on another page: the same value, so the two stay in step.
local function mirror(of, e)
    e.kind, e.reset = e.kind or 'toggle', false;
    e.get = function (env) return M.value(M.entry(of), env); end;
    e.set = function (env, v) M.set(M.entry(of), env, v); end;
    return add(e);
end
for _, it in ipairs(M.ON_SCREEN) do
    shown(it[1], it[2], it[1] == 'duty' and { search = 'show hide duty tracker, duty list' } or nil);   -- (its old name)
end
mirror('chat.enabled', { page = 'hud.screen', group = 'Shown', key = 'show.chat', label = 'Chat', states = { 'Shown', 'Hidden' },
    tip = "Hidden: the game's own chat log.", search = 'show hide chat window log', cmd = '/xihq chat on|off' });
for bar = 1, M.HOTBARS do shown('hotbar' .. bar, 'Hotbar ' .. bar, { group = 'Hotbars' }); end
add{ page = 'hud.screen', group = 'Tick timers', kind = 'toggle', key = 'ui.tick_rest', label = 'Resting',
     tip = 'A ring left of the bars.', default = true };
add{ page = 'hud.screen', group = 'Tick timers', kind = 'toggle', key = 'ui.tick_regen', label = 'Regen',
     tip = 'On the HP bar.', default = true };
add{ page = 'hud.screen', group = 'Tick timers', kind = 'toggle', key = 'ui.tick_refresh', label = 'Refresh',
     tip = 'On the MP bar.', default = true };
add{ page = 'hud.screen', group = 'Tick timers', kind = 'toggle', key = 'ui.tick_regain', label = 'Regain',
     tip = 'On the TP bar.', default = true };

add{ page = 'hud.bags', group = 'Bag windows', kind = 'choice', key = 'ui.bag_view', label = 'Items shown as',
     tip = "Each window's title bar button changes its own.", default = 'grid',
     options = { { 'grid', 'Grid' }, { 'list', 'List' } },
     after = function (env) require('modules.ui.itemlist').clearOwn(env.S.ui); end };
add{ page = 'hud.bags', group = 'Bag windows', kind = 'toggle', key = 'ui.hide_equipped', label = 'Hide equipped',
     default = false };
add{ page = 'hud.bags', group = 'Stacks', kind = 'toggle', key = 'ui.auto_stack', label = 'Auto-stack',
     tip = 'Merges part stacks when nothing else is going on.', default = false,
     after = function (env) if rawget(env.S.ui, 'auto_stack') == true then require('modules.ui.itemsort').refused = {}; end end };

add{ page = 'hud.shops', group = "XIHQ's windows", kind = 'toggle', key = 'ui.own_shop', label = "Shops in XIHQ's window",
     default = true, after = ownWindows };
add{ page = 'hud.shops', group = "XIHQ's windows", kind = 'toggle', key = 'ui.own_guild', label = "Guild shops in XIHQ's window",
     default = true, after = ownWindows };
add{ page = 'hud.shops', group = "XIHQ's windows", kind = 'toggle', key = 'ui.own_widescan', label = "Wide Scan in XIHQ's window",
     default = true, after = ownWindows };
add{ page = 'hud.shops', group = "XIHQ's windows", kind = 'toggle', key = 'ui.own_auction',
     label = "Auction House in XIHQ's window", default = true, after = ownWindows };
add{ page = 'hud.shops', group = "XIHQ's windows", kind = 'toggle', key = 'ui.own_trade', label = "Trading in XIHQ's window",
     default = true, after = ownWindows };
mirror('show.loot', { page = 'hud.shops', group = 'Treasure Pool', key = 'loot.shown', label = 'Treasure Pool',
    states = { 'Shown', 'Hidden' }, search = 'show hide treasure pool loot', cmd = '/xihq win loot' });
add{ page = 'hud.shops', group = 'Treasure Pool', kind = 'toggle', key = 'ui.loot_open', label = 'Open the Treasure Pool on a drop',
     tip = 'Off: it stays folded.', default = true };

add{ page = 'hud.zone', group = 'Zone changes', kind = 'toggle', key = 'ui.zone_fade', label = 'Fade out while changing zones',
     default = true, cmd = '/xihq zone fade on|off' };
add{ page = 'hud.zone', group = 'Zone changes', kind = 'toggle', key = 'ui.zone_title', label = 'Zone name while loading',
     default = true, cmd = '/xihq zone title on|off' };
add{ page = 'hud.zone', group = 'Zone changes', kind = 'slider', key = 'ui.zone_title_after', label = 'Stays once in',
     default = 1, min = 0, max = 10, step = 0.5, fmt = function (v) return ('%.1f s'):format(v); end,
     depends = 'ui.zone_title', cmd = '/xihq zone title <seconds>' };

mirror('show.gains', { page = 'hud.gains', group = 'Pop-ups', key = 'gains.shown', label = 'Gains on screen',
    states = { 'Shown', 'Hidden' }, search = 'show hide gains pop ups drops obtained exp', cmd = '/xihq gains on|off' });
add{ page = 'hud.gains', group = 'Pop-ups', kind = 'toggle', key = 'ui.gains_items', label = 'Items', default = true };
add{ page = 'hud.gains', group = 'Pop-ups', kind = 'toggle', key = 'ui.gains_gil', label = 'Gil', default = true };
add{ page = 'hud.gains', group = 'Pop-ups', kind = 'toggle', key = 'ui.gains_exp', label = 'EXP, limit and capacity points',
     tip = 'And levels.', default = true };
add{ page = 'hud.gains', group = 'Pop-ups', kind = 'toggle', key = 'ui.gains_merits', label = 'Merit and job points',
     default = true };
add{ page = 'hud.gains', group = 'Pop-ups', kind = 'slider', key = 'ui.gains_for', label = 'Stays for',
     default = 4, min = 1, max = 15, step = 0.5, fmt = function (v) return ('%.1f s'):format(v); end,
     cmd = '/xihq gains <seconds>' };
add{ page = 'hud.gains', group = 'Pop-ups', kind = 'action', label = 'Try it', button = 'Show',
     run = function () require('modules.ui.gains').test(); end, cmd = '/xihq gains test' };

-- Hotbars --------------------------------------------------------------------------------------------------

add{ page = 'hotbars.bars', group = 'Hotbars', kind = 'custom', draw = 'hotbarTable', label = 'Hotbars shown, paging, pet, layout',
     search = 'show paging pet layout columns rows', reset = false };
add{ page = 'hotbars.bars', group = 'Look', kind = 'toggle', key = 'ui.hotbar_opts.hide_empty', label = 'Hide empty slots',
     tip = 'Shown while dragging.', default = false };
add{ page = 'hotbars.bars', group = 'Look', kind = 'toggle', key = 'ui.hotbar_opts.numbers', label = 'Show hotbar numbers',
     default = false };
add{ page = 'hotbars.bars', group = 'Look', kind = 'toggle', key = 'ui.hotbar_opts.skillchains',
     label = 'Light up skillchains and magic bursts', default = true };
add{ page = 'hotbars.bars', group = 'Look', kind = 'toggle', key = 'ui.lock', label = 'Lock hotbars', default = false };
add{ page = 'hotbars.bars', group = 'Import', kind = 'action', label = 'From XIUI', tip = 'Your XIUI hotbars, for every job.',
     button = 'Import', run = function () require('modules.ui.xiuiimport').open(); end, cmd = '/xihq import xiui' };

add{ page = 'hotbars.job', group = 'Per job', kind = 'toggle', key = 'ui.hotbar_opts.per_job',
     label = 'A set for each job and support job', tip = 'Off: one set for every job.', default = true };
add{ page = 'hotbars.job', group = 'Per job', kind = 'toggle', key = 'ui.hotbar_opts.split',
     label = 'Support job actions follow the support job', tip = 'Actions only your support job has stay with it.',
     default = false, depends = 'ui.hotbar_opts.per_job',
     after = function (env)
         require('modules.ui.hotbars').convert(rawget(env.S.ui.hotbar_opts, 'split') == true);
         env.save();
     end, reset = false };
add{ page = 'hotbars.job', group = 'Per job', kind = 'custom', draw = 'hotbarSets', label = 'Copy from another set',
     search = 'copy set job showing', depends = 'ui.hotbar_opts.per_job', reset = false };
add{ page = 'hotbars.job', group = 'Clear', kind = 'action', label = 'Clear', button = 'Clear these hotbars',
     run = function ()
         require('modules.ui.widgets').openMenu('Clear these hotbars?',
             { { 'Clear them', function () require('modules.ui.hotbars').clear(); end }, { 'Cancel', function () end } });
     end };

add{ page = 'hotbars.pet', group = 'Pet bars', kind = 'custom', draw = 'petBars', label = 'Pet bars',
     search = 'pet summon blood pact ready commands align macro copy', reset = false };

-- Keys & Mouse ---------------------------------------------------------------------------------------------

add{ page = 'input.keys', group = 'Keys', kind = 'custom', draw = 'modeMovement', label = 'Movement mode',
     search = 'movement mode server', reset = false, show = function () return not require('modules.unsupported').home(); end,
     cmd = '/xihq controls movement on|off' };
add{ page = 'input.keys', group = 'Keys', kind = 'toggle', key = 'keys.enabled', label = 'Use these keys',
     tip = "Off: the game's own keys.", default = true, after = function () require('modules.keys.init').rebuild(); end };
add{ page = 'input.keys', group = 'Keys', kind = 'custom', draw = 'keyPreset', label = 'Start from',
     search = 'preset wow game strafe turn', cmd = '/xihq keys wow|game',
     reset = function () require('modules.keys.init').usePreset('game'); end };
add{ page = 'input.keys', group = 'Keys', kind = 'slider', key = 'keys.turn_rate', label = 'Turn speed',
     default = 180, min = 60, max = 360, step = 1, fmt = function (v) return v .. ' deg/s'; end };
add{ page = 'input.keys', group = 'Keys', kind = 'toggle', key = 'jump.enabled', label = 'Space jumps',
     tip = 'Off: Space opens the chat line.', default = true, cmd = '/xihq jump on|off',
     after = function (env)
         env.S.chat.open_space = rawget(env.S.jump, 'enabled') == false;
         pcall(function () require('modules.jump.init').configure(env.S.jump); end);
         require('modules.keys.init').rebuild();
     end };
add{ page = 'input.keys', group = 'Keys', kind = 'toggle', key = 'jump.emote_anim', label = 'Jump with the /jump emote',
     tip = 'Standing only.', default = true, cmd = '/xihq jump emote on|off',
     after = function (env)
         env.S.jump.emote_set = true;
         pcall(function () require('modules.jump.init').configure(env.S.jump); end);
     end };
add{ page = 'input.keys', group = 'Keys', kind = 'toggle', key = 'keys.show_all', label = 'Show every control', default = false };
add{ page = 'input.keys', kind = 'custom', draw = 'keyList', label = 'Keybinds', search = 'key bind rebind controls',
     reset = false };

add{ page = 'input.mouse', group = 'Clicks', kind = 'toggle', key = 'ui.click_target', label = 'Click someone to target them',
     default = true, after = uiChanged };
add{ page = 'input.mouse', group = 'Clicks', kind = 'toggle', key = 'ui.hover_cursor', label = 'Hover cursors',
     tip = 'Talk, interact and attack cursors over NPCs and enemies.', default = true, depends = 'ui.click_target',
     cmd = '/xihq cursor hover on|off' };
add{ page = 'input.mouse', group = 'Clicks', kind = 'toggle', key = 'ui.click_self', label = 'Click to target self',
     tip = 'Off: the click goes to whoever is behind you. The party list and F1 still do.', default = false,
     cmd = '/xihq target self on|off' };
add{ page = 'input.mouse', group = 'Clicks', kind = 'toggle', key = 'ui.rclick_self', label = 'Right-click self for your menu',
     tip = 'Magic, Abilities, Trust, Items on you. Left clicks still go to whoever is behind you.', default = false };
add{ page = 'input.mouse', group = 'Cursor', kind = 'choice', key = 'ui.cursor_size', label = 'Mouse cursor',
     tip = 'Auto: sized with the HUD.', default = 0, options = M.CURSOR_SIZES, cmd = '/xihq cursor size <n|auto>',
     fmt = function (v) return ('%d%%'):format(tonumber(v) or 0); end };
add{ page = 'input.mouse', group = 'Cursor', kind = 'toggle', key = 'ui.game_cursor', label = "Game's cursor",
     tip = "The game's own mouse cursor instead of XI:HQ's (for cursor mods).", default = false };

add{ page = 'input.camera', group = 'Mouselook', kind = 'custom', draw = 'modeCamera', label = 'Camera mode',
     search = 'camera mode server', reset = false, show = function () return not require('modules.unsupported').home(); end,
     cmd = '/xihq controls camera on|off' };
add{ page = 'input.camera', group = 'Mouselook', kind = 'toggle', key = 'camera.enabled', label = 'Mouselook',
     tip = "Off: the game's camera, turned with the arrow keys.", default = true, cmd = '/xihq camera on|off' };
add{ page = 'input.camera', group = 'Mouselook', kind = 'toggle', key = 'camera.rmb', label = 'Hold the right button to turn the camera',
     default = true };
add{ page = 'input.camera', group = 'Mouselook', kind = 'toggle', key = 'camera.turn_char', label = 'Turn the character with it',
     tip = 'Your character faces where the camera looks.', default = true, depends = 'camera.rmb' };
add{ page = 'input.camera', group = 'Mouselook', kind = 'toggle', key = 'camera.lmb', label = 'Drag with the left button to turn it',
     tip = 'A click still targets.', default = true };
add{ page = 'input.camera', group = 'Mouselook', kind = 'toggle', key = 'camera.lmb_free',
     label = 'Only look around (the character keeps its way)', default = true, depends = 'camera.lmb' };
add{ page = 'input.camera', group = 'Mouselook', kind = 'toggle', key = 'camera.ease_back',
     label = 'Ease back behind the character when you move', tip = 'Off: the camera stays where you left it.',
     default = true, depends = 'camera.lmb' };
add{ page = 'input.camera', group = 'Mouselook', kind = 'slider', key = 'camera.drag_px', label = 'Left drag starts after',
     default = 6, min = 2, max = 30, step = 1, fmt = function (v) return v .. ' px'; end, depends = 'camera.lmb' };
add{ page = 'input.camera', group = 'Mouselook', kind = 'toggle', key = 'camera.both_run', label = 'Both buttons run forward',
     default = true };
add{ page = 'input.camera', group = 'Mouselook', kind = 'toggle', key = 'camera.wheel_zoom', label = 'The wheel zooms', default = true };
add{ page = 'input.camera', group = 'The game', kind = 'toggle', key = 'camera.collide', label = 'Camera collision', default = true };
add{ page = 'input.camera', group = 'The game', kind = 'toggle', key = 'camera.battle_keep', label = "Keep XIHQ's camera in battle",
     tip = "Off: the game's battle camera.", default = true };
add{ page = 'input.camera', group = 'The game', kind = 'toggle', key = 'camera.event_keep',
     label = "Keep XIHQ's camera in NPC dialogues", tip = "Cutscenes use the game's camera.", default = true };

add{ page = 'input.feel', group = 'Turning', kind = 'slider', key = 'camera.sensitivity', label = 'Sensitivity',
     default = 0.10, min = 0.02, max = 1.0, step = 0.01, fmt = function (v) return ('%.2f deg/px'):format(v); end };
add{ page = 'input.feel', group = 'Turning', kind = 'toggle', key = 'camera.invert_x', label = 'Invert left / right',
     tip = "Shared with the game's camera setting.", default = false,
     after = function (env) pcall(require('modules.ui.linked').invert, 'x', rawget(env.S.camera, 'invert_x') == true); end };
add{ page = 'input.feel', group = 'Turning', kind = 'toggle', key = 'camera.invert_y', label = 'Invert up / down',
     tip = "Shared with the game's camera setting.", default = false,
     after = function (env) pcall(require('modules.ui.linked').invert, 'y', rawget(env.S.camera, 'invert_y') == true); end };
add{ page = 'input.feel', group = 'Angles and zoom', kind = 'slider', key = 'camera.pitch_min', label = 'Lowest angle',
     default = -60, min = -85, max = 0, step = 1, fmt = deg };
add{ page = 'input.feel', group = 'Angles and zoom', kind = 'slider', key = 'camera.pitch_max', label = 'Highest angle',
     default = 75, min = 10, max = 89, step = 1, fmt = deg };
add{ page = 'input.feel', group = 'Angles and zoom', kind = 'slider', key = 'camera.zoom_min', label = 'Closest zoom',
     default = 1.5, min = 1, max = 10, step = 0.1, fmt = function (v) return ('%.1f'):format(v); end };
add{ page = 'input.feel', group = 'Angles and zoom', kind = 'slider', key = 'camera.zoom_max', label = 'Farthest zoom',
     default = 30, min = 10, max = 40, step = 1, fmt = function (v) return ('%.0f'):format(v); end };
add{ page = 'input.feel', group = 'Angles and zoom', kind = 'slider', key = 'camera.height', label = 'Camera height',
     default = 0, min = -1, max = 1.5, step = 0.05, fmt = function (v) return ('%+.2f'):format(v); end,
     cmd = '/xihq camfeel height <y>' };

-- Controller ----------------------------------------------------------------------------------------------

-- Keybinds > Gamepad: the pad's controls on two buttons each (modules/ui/padpage.drawButtons)
add{ page = 'input.pad', kind = 'custom', label = 'Gamepad', reset = false,
     search = 'gamepad controller pad buttons bind rebind xbox playstation',
     show = function () return (pcall(require, 'modules.ui.padpage')); end,
     draw = function (ctx, rows, env)
         local S = rawget(env.S, 'pad');
         if type(S) ~= 'table' then S = {}; env.S.pad = S; end
         require('modules.ui.padpage').drawButtons(ctx, rows, S);
     end };

-- (modules/ui/padpage draws it: the pad's settings, settings.pad)
add{ page = 'controller.main', kind = 'custom', label = 'Controller', reset = false,
     search = 'controller gamepad pad cross hotbar buttons xbox playstation switch',
     show = function () return (pcall(require, 'modules.ui.padpage')); end,
     draw = function (ctx, rows, env)
         local S = rawget(env.S, 'pad');
         if type(S) ~= 'table' then S = {}; env.S.pad = S; end
         require('modules.ui.padpage').draw(ctx, rows, S);
     end };

-- Chat ------------------------------------------------------------------------------------------------------

add{ page = 'chat.window', group = 'Chat window', kind = 'toggle', key = 'chat.enabled', label = 'Chat window',
     tip = "Off: the game's own chat log.", default = true, cmd = '/xihq chat on|off' };
add{ page = 'chat.window', group = 'Chat window', kind = 'toggle', key = 'chat.hide_native', label = "Hide the game's chat log",
     default = true, cmd = '/xihq native on|off' };
add{ page = 'chat.window', group = 'Chat window', kind = 'toggle', key = 'chat.native_npc',
     label = "Keep NPC dialogue in the game's log too", default = true, depends = 'chat.hide_native' };
add{ page = 'chat.window', group = 'Chat window', kind = 'toggle', key = 'chat.use_original', label = 'Show lines as the game sent them',
     tip = 'Ignores changes other add-ons make to them.', default = true };
local function chatBoxReset(env) if env.chat and env.chat.resetBox then env.chat.resetBox(); end end
add{ page = 'chat.window', group = 'Chat window', kind = 'action', label = 'Size and place', button = 'Default',
     search = 'size place position reset big small', reset = chatBoxReset, run = chatBoxReset };
add{ page = 'chat.window', group = 'Typing', kind = 'toggle', key = 'chat.open_space', label = 'Space starts typing',
     tip = 'Off: Space jumps.', default = false };
add{ page = 'chat.window', group = 'Typing', kind = 'toggle', key = 'chat.open_slash', label = '/ starts typing', default = true };
add{ page = 'chat.window', group = 'Typing', kind = 'toggle', key = 'chat.open_enter', label = 'Enter starts typing', default = true };
add{ page = 'chat.window', group = 'Typing', kind = 'toggle', key = 'chat.stay_open', label = 'Keep the input line open after sending',
     default = false };
add{ page = 'chat.window', group = 'Log', kind = 'toggle', key = 'chat.log_to_file', label = 'Save chat to text files',
     tip = 'Ashita\\chatlogs\\xihq\\<character>\\<date>.txt', default = false };

add{ page = 'chat.text', group = 'Text', kind = 'toggle', key = 'chat.timestamps', label = 'Timestamps', default = true,
     after = relayout };
add{ page = 'chat.text', group = 'Text', kind = 'choice', key = 'chat.ts_format', label = 'Timestamp format', default = '%H:%M',
     depends = 'chat.timestamps', after = relayout, options = function ()
         local o = {};
         for _, f in ipairs(M.TS_FORMATS) do o[#o + 1] = { f, os.date(f) }; end
         return o;
     end };
add{ page = 'chat.text', group = 'Text', kind = 'toggle', key = 'chat.shadow', label = 'Text shadow', default = true,
     cmd = '/xihq chat shadow glyph|band|none' };
add{ page = 'chat.text', group = 'Text', kind = 'choice', key = 'chat.shadow_style', label = 'Shadow style', default = 'glyph',
     depends = 'chat.shadow', cmd = '/xihq chat shadow glyph|band|none',
     options = { { 'glyph', 'Under each letter' }, { 'band', 'A soft bar behind each line' } } };
add{ page = 'chat.text', group = 'Text', kind = 'toggle', key = 'chat.xiv_font', label = "XIV's typeface",
     tip = 'Needs the XIV look imported (HUD & Windows > XIV Look).', default = true, after = relayout };
add{ page = 'chat.text', group = 'Text', kind = 'slider', key = 'chat.font_size', label = 'Text size', tip = 'At 1080p.',
     default = 15, min = 9, max = 32, step = 1, after = relayout };
add{ page = 'chat.text', group = 'Text', kind = 'toggle', key = 'chat.auto_scale', label = 'Grow with the screen resolution',
     default = true, after = relayout };
add{ page = 'chat.text', group = 'Background', kind = 'slider', key = 'chat.bg_alpha', label = 'Background',
     default = 0.60, min = 0, max = 1, step = 0.01, fmt = pct };
add{ page = 'chat.text', group = 'Background', kind = 'slider', key = 'chat.idle_alpha', label = 'Background when idle',
     default = 0.15, min = 0, max = 1, step = 0.01, fmt = pct };
add{ page = 'chat.text', group = 'Background', kind = 'slider', key = 'chat.fade_after', label = 'Idle after',
     default = 12, min = 1, max = 120, step = 1, fmt = secs };

add{ page = 'chat.colours', kind = 'custom', draw = 'chatColours', label = 'Chat colours', search = 'colour color channel say shout tell party linkshell',
     reset = function (env)
         local channels = require('modules.chat.channels');
         env.S.chat.colors = T and T{} or {};
         relayout(env);
         for _, ch in ipairs(channels.order) do pcall(require('modules.ui.linked').chatColour, ch, nil); end
     end };

add{ page = 'chat.tabs', kind = 'note', text = 'Right-click a tab in the chat window to edit it.' };
local function tabsReset(env)
    env.S.chat.tabs_json = '';
    if env.chat and env.chat.settingsChanged then env.chat.settingsChanged(env.S.chat); end
end
add{ page = 'chat.tabs', kind = 'action', label = 'Tabs', button = 'Reset to the defaults', reset = tabsReset,
     run = function (env) tabsReset(env); env.save(); end };

add{ page = 'chat.npc', group = 'NPC dialogue', kind = 'toggle', key = 'ui.talk', label = 'NPC dialogue in its own box', default = true };
add{ page = 'chat.npc', group = 'NPC dialogue', kind = 'toggle', key = 'ui.talk_styles', label = 'Shouts and thoughts in their own styles',
     tip = 'Off: every line plain.', default = true };
add{ page = 'chat.npc', group = 'Balloons', kind = 'toggle', key = 'ui.balloons', label = 'Speech balloons over heads',
     tip = 'NPCs, trusts and pets, outside events.', default = true };
add{ page = 'chat.npc', group = 'Balloons', kind = 'toggle', key = 'ui.balloons_players', label = "Players' say, shout and yell in balloons",
     tip = 'Yours too.', default = true, depends = 'ui.balloons' };
add{ page = 'chat.npc', group = 'Balloons', kind = 'toggle', key = 'ui.battle_talk', label = 'Enemies speak in the BattleTalk window',
     tip = 'Off: in balloons.', default = true };

-- Party & Targeting ----------------------------------------------------------------------------------------

add{ page = 'party.target', group = 'Targeting', kind = 'toggle', key = 'ui.game_target', label = "Use the game's targeting",
     tip = "Tab and the D-pad's left / right: the game's own. Clicks stay XIHQ's.", default = false, after = uiChanged,
     cmd = '/xihq target game on|off' };
add{ page = 'party.target', group = 'Targeting', kind = 'toggle', key = 'ui.tab_self', label = 'Tab starts on yourself',
     tip = 'With nothing targeted. Off: the nearest. Then Tab goes right on screen, Shift+Tab left.', default = false,
     depends = '!ui.game_target', cmd = '/xihq target tabself on|off' };
add{ page = 'party.target', group = 'Targeting', kind = 'toggle', key = 'ui.pad_self', label = 'D-pad starts on yourself',
     tip = "With nothing targeted. Off: the nearest. Then left / right go that way on screen.", default = false,
     depends = '!ui.game_target', cmd = '/xihq target padself on|off' };
local function keysMod() return require('modules.keys.init'); end
add{ page = 'party.target', group = 'Targeting', kind = 'choice', key = 'keys.tab_mod', label = "Second filter's key",
     tip = 'Tab with it goes through the second filter. Its keys are in Keys.', default = 'ctrl', depends = '!ui.game_target',
     options = { { 'ctrl', 'Ctrl+Tab' }, { 'shift', 'Shift+Tab' }, { 'alt', 'Alt+Tab' } },
     get = function () return keysMod().tabMod() or 'ctrl'; end,
     set = function (_, v) keysMod().setTabMod(v); end };
add{ page = 'party.target', group = 'Targeting', kind = 'note',
     show = function () local m = keysMod().tabMod(); return m == 'shift' or m == 'alt'; end,
     text = function ()
         if keysMod().tabMod() == 'shift' then return 'Shift+Tab is the second filter; Ctrl+Tab steps back.'; end
         return "Alt+Tab is usually Windows' own.";
     end };
add{ page = 'party.target', group = 'Targeting', kind = 'toggle', key = 'ui.confirm_target', label = 'Use Confirm keybind',
     tip = 'Confirm (Enter) interacts with your target: talk, open, examine, attack. Its key is in Keys.',
     default = false, after = function (env) env.S.ui.confirm_asked = true; uiChanged(env); end };
add{ page = 'party.target', group = 'Targeting', kind = 'choice', key = 'ui.rclick_mode', label = 'Right-click behavior',
     tip = 'What right-clicking something in the world does. Interact: acts at once (attacks an enemy, talks to an NPC, opens a door). Menu: shows its options first (Attack, Check, Talk, Trade, wiki). Shift+right-click: the other.', default = 'interact',
     options = { { 'interact', 'Interact' }, { 'menu', 'Menu' } },
     after = function (env) env.S.ui.rclick_asked = true; end };
add{ page = 'party.target', group = 'Targeting', kind = 'toggle', key = 'ui.status_mine_only', label = "Only your status effects on the target",
     default = false };
-- Tab's two filters (modules/targeting KINDS): ui.tab_a_<kind> for Tab, ui.tab_b_<kind> for the second
do
    local tg = require('modules.targeting.kinds');
    for _, which in ipairs({ 'a', 'b' }) do
        for _, kind in ipairs(tg.KINDS) do
            add{ page = 'party.target', group = which == 'a' and 'Tab goes through' or 'Second filter goes through',
                 kind = 'toggle', key = ('ui.tab_%s_%s'):format(which, kind), label = tg.LABELS[kind],
                 default = tg.DEFAULTS[which][kind], depends = '!ui.game_target' };
        end
    end
end
add{ page = 'party.target', group = 'Tab goes through', kind = 'toggle', key = 'ui.tab_fallback',
     label = 'Nothing in filter: use everything', tip = "Tab goes through the second filter's; Ctrl+Tab through Tab's.",
     default = true, depends = '!ui.game_target' };
add{ page = 'party.target', group = 'Target markers', kind = 'toggle', key = 'ui.target_arrow', label = 'Target arrow',
     tip = "Over the target's head.", default = true, cmd = '/xihq targetmark arrow on|off' };
add{ page = 'party.target', group = 'Target markers', kind = 'toggle', key = 'ui.target_ring', label = 'Target ring',
     tip = 'On the ground round the target.', default = true, cmd = '/xihq targetmark ring on|off' };
add{ page = 'party.target', group = 'Target markers', kind = 'toggle', key = 'ui.target_self_ring', label = 'Ring under yourself',
     default = false, cmd = '/xihq targetmark self on|off' };
add{ page = 'party.target', group = 'Target markers', kind = 'slider', key = 'ui.target_mark_size', label = 'Marker size',
     default = 1.0, min = 0.5, max = 2, step = 0.1, fmt = pct, cmd = '/xihq targetmark size 0.5-2' };
add{ page = 'party.target', group = 'Target markers', kind = 'slider', key = 'ui.target_mark_alpha', label = 'Marker opacity',
     default = 0.9, min = 0.1, max = 1, step = 0.05, fmt = pct, cmd = '/xihq targetmark opacity 0.1-1' };
add{ page = 'party.target', group = 'Target markers', kind = 'choice', key = 'ui.target_draw', label = 'Markers drawn',
     tip = 'In the scene: walls hide them. Over the screen: always on top.', default = 'auto',
     options = { { 'auto', 'Auto' }, { 'scene', 'In the scene' }, { 'overlay', 'Over the screen' } },
     cmd = '/xihq targetmark draw auto|scene|overlay' };

mirror('show.party', { page = 'party.list', group = 'Party list', key = 'party.shown', label = 'Party list',
    states = { 'Shown', 'Hidden' }, search = 'show hide party list', cmd = '/xihq win party' });
add{ page = 'party.list', group = 'Party list', kind = 'toggle', key = 'ui.party_pet', label = 'Pets',
     tip = 'Under their owners. Yours with its ability timers.', default = true };
add{ page = 'party.list', group = 'Party list', kind = 'toggle', key = 'ui.party_solo_pet', label = 'Solo with a pet',
     tip = 'Show the list when alone with your pet out.', default = true };
add{ page = 'party.list', group = 'Party list', kind = 'choice', key = 'ui.party_names', label = 'Names', default = 'full',
     options = function () return require('modules.ui.windows.hud').NAME_MODES; end };
add{ page = 'party.list', group = 'Party list', kind = 'toggle', key = 'ui.party_status_mine_only', label = 'Only your status effects',
     default = false };

add{ page = 'party.names', group = 'Names over heads', kind = 'choice', key = 'ui.own_name', label = 'Your name', default = 'always',
     options = { { 'always', 'Shown' }, { 'cutscenes', 'Hidden in cutscenes' }, { 'never', 'Hidden' } } };
add{ page = 'party.names', group = 'Names over heads', kind = 'toggle', key = 'ui.cutscene_names', label = "Others' names in cutscenes",
     tip = 'NPCs, players and pets.', default = true };

-- Quests & Duty Tracker ---------------------------------------------------------------------------------------

mirror('show.duty', { page = 'quests.duty', group = 'Duty Tracker', key = 'duty.shown', label = 'Duty Tracker',
    states = { 'Shown', 'Hidden' }, search = 'show hide duty tracker, duty list', cmd = '/xihq win duty' });
add{ page = 'quests.duty', group = 'Duty Tracker', kind = 'slider', key = 'duty.quests', label = 'Quests in the Duty Tracker',
     default = 5, min = 0, max = 5, step = 1, at = function () return require('modules.ui.journal').duty(); end };
add{ page = 'quests.duty', group = 'Duty Tracker', kind = 'slider', key = 'duty.roe', label = 'Records of Eminence in the Duty Tracker',
     tip = 'Objectives set; untrack one in its window.', default = 3, min = 0, max = 5, step = 1,
     at = function () return require('modules.ui.journal').duty(); end };
add{ page = 'quests.duty', group = 'Duty Tracker', kind = 'toggle', key = 'duty.details', label = 'Duty Tracker details',
     tip = 'Off: names only.', default = true, at = function () return require('modules.ui.journal').duty(); end };
add{ page = 'quests.duty', group = 'Duty Tracker', kind = 'toggle', key = 'duty.hide_finished',
     label = 'Hide finished storylines', tip = 'Off: every one begun.', default = true,
     at = function () return require('modules.ui.journal').duty(); end };

-- Wiki & Help -----------------------------------------------------------------------------------------------

add{ page = 'help.wiki', kind = 'custom', label = 'Wiki', search = 'wiki site custom address',
     reset = false, show = function () return (pcall(require, 'modules.ui.wikipage')); end,
     draw = function (ctx, rows, env)
         local s = rawget(env.S, 'wiki');
         if type(s) ~= 'table' then return; end
         require('modules.ui.wikipage').draw(ctx, rows, s);
     end, cmd = '/xihq wiki' };
add{ page = 'help.guide', group = 'XIHQ Help Guide', kind = 'action', label = 'How everything works', button = 'Open the XIHQ Help Guide',
     run = function () require('modules.ui.windows.help').open(wm()); end, cmd = '/xihq guide' };
add{ page = 'help.guide', group = 'XIHQ Help Guide', kind = 'toggle', key = 'ui.help_pictures', label = 'Pictures in the XIHQ Help Guide',
     tip = 'Downloaded as you scroll to them. Off: links only.', default = true,
     after = function () require('modules.ui.helppics').reset(); end, cmd = '/xihq guide pictures on|off' };
add{ page = 'help.guide', group = 'XIHQ Help Guide', kind = 'action', label = 'Welcome', tip = 'The first load\'s welcome again.',
     button = 'Show it again', run = function () require('modules.ui.welcome').reset(); end, cmd = '/xihq welcome reset' };

-- Updates ---------------------------------------------------------------------------------------------------

add{ page = 'updates.main', group = 'Updates', kind = 'custom', label = 'Installed version',
     search = 'version update installed out', reset = false,
     draw = function (ctx, rows) require('modules.ui.updatespage').status(ctx, rows); end };
add{ page = 'updates.main', group = 'Updates', kind = 'toggle', key = 'updates.check', label = 'Check for updates daily',
     tip = 'Asks GitHub once a day. Nothing else goes online.', default = true, cmd = '/xihq update daily on|off' };
add{ page = 'updates.main', group = 'Updates', kind = 'toggle', key = 'updates.prerelease', label = 'Include betas',
     default = true, cmd = '/xihq update beta on|off' };
add{ page = 'updates.main', group = 'Updates', kind = 'toggle', key = 'updates.auto', label = 'Install updates automatically',
     tip = 'Not in a fight or a cutscene. XIHQ reloads.', default = false, cmd = '/xihq update auto on|off' };
add{ page = 'updates.main', group = 'Updates', kind = 'custom', label = 'Check now, install, roll back',
     search = 'check now install roll back rollback', reset = false, cmd = '/xihq update [check | rollback]',
     draw = function (ctx, rows) require('modules.ui.updatespage').buttons(ctx, rows); end };

-- Advanced --------------------------------------------------------------------------------------------------

local patchesNext;   -- set here this load: from the next load
add{ page = 'advanced.main', group = 'Advanced', kind = 'toggle', key = 'patches', label = "Changes to the game's code",
     tip = 'From the next load.', reset = false, cmd = '/xihq patches on|off',
     get = function ()
         if patchesNext ~= nil then return patchesNext; end
         local ok, sm = pcall(require, 'lib.safemode');
         return ok and sm.patches == true;
     end,
     set = function (_, v) patchesNext = v; require('lib.safemode').setPatches(v); end };
add{ page = 'advanced.main', group = 'Advanced', kind = 'toggle', key = 'keys.block_imgui_tab',
     label = "Block ImGui's window switcher (Ctrl+Tab)",
     tip = "Off: ImGui's own Ctrl+Tab list of windows, for other add-ons. Ctrl+Tab targeting then opens it too.",
     default = true };
add{ page = 'advanced.main', group = 'Advanced', kind = 'toggle', key = 'debug', label = 'Debug log',
     tip = 'Ashita\\logs\\xihq-debug.log', reset = false, cmd = '/xihq debug',
     get = function () return require('lib.debug').on == true; end,
     set = function (_, v) require('lib.debug').set(v); end };

-- ---------------------------------------------------------------- lookups

---A page by id, or nil.
function M.page(id)
    for _, p in ipairs(M.PAGES) do if p.id == id then return p; end end
    return nil;
end

---A category by id, or nil.
function M.category(id)
    for _, c in ipairs(M.CATEGORIES) do if c.id == id then return c; end end
    return nil;
end

---The entries on a page, in order.
function M.on(pageId)
    local out = {};
    for _, e in ipairs(M.ENTRIES) do if e.page == pageId then out[#out + 1] = e; end end
    return out;
end

---An entry by its key, or nil.
function M.entry(key)
    for _, e in ipairs(M.ENTRIES) do if e.key == key then return e; end end
    return nil;
end

---The pages that have entries (drawn as their show allows), in order; and the categories that have any.
function M.visible(env)
    local pages, cats, has = {}, {}, {};
    for _, p in ipairs(M.PAGES) do
        for _, e in ipairs(M.ENTRIES) do
            if e.page == p.id then
                local ok, shown = true, true;
                if e.show then ok, shown = pcall(e.show, env); end
                if ok and shown then pages[#pages + 1] = p; has[p.cat] = true; break; end
            end
        end
    end
    for _, c in ipairs(M.CATEGORIES) do if has[c.id] then cats[#cats + 1] = c; end end
    return pages, cats;
end

---A page id for a name: its id, its name, 'Category/Page', or a name it had before (any case).
function M.find(name)
    if type(name) ~= 'string' then return nil; end
    local n = name:lower();
    for _, p in ipairs(M.PAGES) do
        local cat = M.category(p.cat);
        if p.id == n or p.name:lower() == n or (cat and (cat.name .. '/' .. p.name):lower() == n) then return p.id; end
    end
    for _, p in ipairs(M.PAGES) do
        for _, o in ipairs(p.old or {}) do if o:lower() == n then return p.id; end end
    end
    for _, c in ipairs(M.CATEGORIES) do
        if c.name:lower() == n or c.id == n then
            for _, p in ipairs(M.PAGES) do if p.cat == c.id then return p.id; end end
        end
    end
    return nil;
end

-- ---------------------------------------------------------------- values

---The table an entry's key lives in (made when a deeper one is missing), and the field; nil when its top
---table isn't there.
function M.slot(e, env)
    if not e.key then return nil; end
    if e.at then
        local ok, t = pcall(e.at, env);
        if not ok or type(t) ~= 'table' then return nil; end
        return t, e.key:match('([^%.]+)$');
    end
    local parts = {};
    for p in e.key:gmatch('[^%.]+') do parts[#parts + 1] = p; end
    if #parts < 2 then return nil; end
    local t = env.S and rawget(env.S, parts[1]);
    if type(t) ~= 'table' then return nil; end
    for i = 2, #parts - 1 do
        local nt = rawget(t, parts[i]);
        if type(nt) ~= 'table' then nt = {}; t[parts[i]] = nt; end
        t = nt;
    end
    return t, parts[#parts];
end

---An entry's value now (as its default reads, where nothing is saved).
function M.value(e, env)
    if e.get then
        local ok, v = pcall(e.get, env);
        if ok then return v; end
        return nil;
    end
    local t, f = M.slot(e, env);
    local v = t and rawget(t, f);
    if e.kind == 'toggle' then
        if e.default == true then return v ~= false; end
        return v == true;
    elseif e.kind == 'slider' then
        return tonumber(v) or e.default or e.min;
    end
    if v == nil then return e.default; end
    return v;
end

---Sets an entry's value (and runs its after). Doesn't save.
function M.set(e, env, v)
    if e.set then
        e.set(env, v);
    else
        local t, f = M.slot(e, env);
        if not t then return false; end
        t[f] = v;
    end
    if e.after then pcall(e.after, env); end
    return true;
end

---Whether what an entry depends on is on (true when it depends on nothing).
function M.enabled(e, env)
    local d = e.depends;
    if d == nil then return true; end
    if type(d) == 'function' then
        local ok, on = pcall(d, env);
        return not ok or on ~= false;
    end
    local neg = d:sub(1, 1) == '!';
    local key = neg and d:sub(2) or d;
    local dep = M.entry(key);
    local on;
    if dep then on = M.value(dep, env) == true;
    else
        local t, f = M.slot({ key = key }, env);
        on = t ~= nil and rawget(t, f) == true;
    end
    if neg then return not on; end
    return on;
end

---Puts a page back to its defaults. Returns how many entries it reset.
function M.reset(pageId, env)
    local n = 0;
    for _, e in ipairs(M.on(pageId)) do
        if e.reset ~= false then
            if type(e.reset) == 'function' then
                if pcall(e.reset, env) then n = n + 1; end
            elseif e.default ~= nil and (e.kind == 'toggle' or e.kind == 'slider' or e.kind == 'choice' or e.kind == 'text') then
                if M.value(e, env) ~= e.default then
                    M.set(e, env, e.default);
                end
                n = n + 1;
            end
        end
    end
    return n;
end

-- ---------------------------------------------------------------- search

local function plain(s)
    return (tostring(s or ''):gsub('%z.*$', '')):lower();
end
M.plain = plain;

---Entries whose label, tooltip, heading, page, command or search words hold text (any case). Notes aren't
---listed. Returns { entry, ... } in page order.
function M.search(text, env)
    local q = plain(text):gsub('^%s+', ''):gsub('%s+$', '');
    if q == '' then return {}; end
    local pages = M.visible(env);
    local out = {};
    for _, p in ipairs(pages) do
        local cat = M.category(p.cat);
        for _, e in ipairs(M.on(p.id)) do
            if e.kind ~= 'note' then
                local ok, shown = true, true;
                if e.show then ok, shown = pcall(e.show, env); end
                if ok and shown then
                    local hay = table.concat({ e.label or '', type(e.tip) == 'string' and e.tip or '', e.group or '', p.name,
                        cat and cat.name or '', e.cmd or '', e.search or '' }, '\n'):lower();
                    if hay:find(q, 1, true) then out[#out + 1] = e; end
                end
            end
        end
    end
    return out;
end

return M;
