--[[
* XIHQ - its own windows, in FFXIV's look: Character, Inventory, Actions, the System menu, hotbars, your
* HP/MP/TP, your target and your party. Keys open them (C, I, P, '-'), Esc closes the one on top, and the
* game's own menus stay shut unless you ask for them (System menu, Original Main Menu).
*
* The look comes from your own FFXIV client when imported (tools\import-xiv.ps1); without it the same
* windows are drawn in FFXIV's colours.
--]]

local imgui     = require('imgui');
local theme     = require('modules.ui.theme');
local wm        = require('modules.ui.wm');
local W         = require('modules.ui.widgets');
local gamestate = require('lib.gamestate');
local debug     = require('lib.debug');
local beat      = require('lib.beat');
local talk      = require('modules.ui.windows.talk');
local minimap   = require('modules.ui.windows.minimap');
local hud       = require('modules.ui.windows.hud');
local hotbar    = require('modules.ui.windows.hotbar');

local M = { S = nil, wm = wm };

local registered = false;
local function registerAll()
    if registered then return; end
    registered = true;
    wm.register(require('modules.ui.windows.character').def);
    wm.register(require('modules.ui.windows.inventory'));
    wm.register(require('modules.ui.windows.actions'));
    wm.register(require('modules.ui.windows.macroedit').def);
    wm.register(require('modules.ui.windows.armoury').def);
    for _, d in ipairs(hud.defs()) do wm.register(d); end
    for _, d in ipairs(hotbar.defs()) do wm.register(d); end
    require('modules.ui.windows.mainmenu').register(wm);   -- the lower right: inventory grid, main menu, gil
    wm.register(minimap.def());
    wm.register(require('modules.ui.chatplace').def);   -- the chat, sized and placed in HUD Layout
    wm.register(require('modules.ui.windows.areamap').def);
    wm.register(require('modules.ui.windows.journal').def);
    wm.register(require('modules.ui.windows.currency').def);
    wm.register(require('modules.ui.windows.roe').def);
    wm.register(require('modules.ui.windows.sysconfig').def);
    wm.register(require('modules.ui.windows.system').def);
    wm.register(require('modules.ui.windows.xihqconfig').def);
    wm.register(require('modules.ui.windows.trade').def);
    wm.register(require('modules.ui.windows.synth').def);
    wm.register(require('modules.ui.windows.members').def);
    wm.register(require('modules.ui.windows.social').def);
    wm.register(require('modules.ui.windows.social').formDef);
    wm.register(require('modules.ui.windows.linkshell').def);
    wm.register(require('modules.ui.windows.bazaar').def);
    wm.register(require('modules.ui.windows.ptrade').def);
    wm.register(require('modules.ui.windows.pinvite').def);
    wm.register(require('modules.ui.windows.auction').def);
    wm.register(require('modules.ui.windows.shop').def);
    wm.register(require('modules.ui.windows.guild').def);
    wm.register(require('modules.ui.windows.gearsets').def);
    wm.register(require('modules.ui.windows.logout').def);
    wm.register(require('modules.ui.windows.confirm').def);
    wm.register(require('modules.ui.windows.ko').def);
    wm.register(require('modules.ui.windows.iconpick').def);
    wm.register(require('modules.ui.windows.moogle').def);
    wm.register(require('modules.ui.windows.mogstore').def);
    wm.register(require('modules.ui.windows.movecount').def);
    wm.register(require('modules.ui.windows.delivery').def);
    wm.register(require('modules.ui.windows.loot').def);
    wm.register(require('modules.ui.windows.gains').def);
    wm.register(require('modules.ui.windows.inspect').def);
    wm.register(require('modules.ui.windows.help').def);
    wm.register(require('modules.ui.windows.duty').def);
    wm.register(require('modules.ui.windows.widescan').def);
end

-- Trading with players, the auction house and shops are XIHQ's while its windows are on.
local function ptradeOn(settings)
    local on = settings ~= nil and settings.enabled == true;
    require('modules.ui.ptrade').enabled = on and settings.own_trade ~= false;
    -- party and alliance invites: XIHQ's Accept / Decline
    require('modules.ui.pinvite').enabled = on;
    -- the same for the auction house: an Auction Counter opens XIHQ's window
    require('modules.ui.auction').enabled = on and settings.own_auction ~= false;
    -- and NPC shops (the AFK bazaar sellers too): XIHQ's Shop window instead of the game's Buy / Sell
    require('modules.ui.shop').enabled = on and settings.own_shop ~= false;
    -- and a bazaar opened through the game's own player menu: XIHQ's Bazaar window
    require('modules.ui.bazaar').enabled = on;
    -- and guild shops: XIHQ's Guild Shop window instead of the game's guildsho
    require('modules.ui.guild').enabled = on and rawget(settings, 'own_guild') ~= false;
    -- and Wide Scan: its list in XIHQ's window, the game's scan menu kept shut
    require('modules.ui.widescan').enabled = on and rawget(settings, 'own_widescan') ~= false;
end

M.ownWindows = ptradeOn;   -- the settings changed: trade / auction / shop are XIHQ's or the game's

---opts: { keys, targeting, save, openSettings, gameMenu }
function M.init(settings, opts)
    M.S = settings;
    theme.useLook(rawget(settings, 'xiv_look') ~= false);
    theme.init();
    require('modules.ui.themes').sync(settings, true);
    registerAll();
    hud.wm, hud.keys, hud.targeting, hud.openSettings = wm, opts.keys, opts.targeting, opts.openSettings;
    require('modules.ui.windows.sysconfig').openSettings = opts.openSettings;
    local system = require('modules.ui.windows.system');
    system.wm, system.openSettings, system.gameMenu = wm, opts.openSettings, opts.gameMenu;
    local interact = require('modules.ui.interact');
    interact.keys, interact.wm = opts.keys, wm;
    W.onWorldDrop = interact.dropped;
    hotbar.init(settings, opts.keys, opts.save);
    local game = require('modules.ui.game');
    settings.macros = settings.macros or {};
    settings.macro_folders = settings.macro_folders or {};
    game.S, game.saved = settings, opts.save;
    talk.S = settings;
    local journal = require('modules.ui.journal');
    journal.S, journal.saved = settings, opts.save;
    local currency = require('modules.ui.currency');
    currency.S, currency.saved = settings, opts.save;
    local roe = require('modules.ui.roe');
    roe.S, roe.saved = settings, opts.save;
    minimap.S, minimap.saved = settings, opts.save;
    require('modules.ui.gearsets').init(settings, opts.save);
    if opts.cameraView then minimap.cameraView = opts.cameraView; end
    -- the game's own HUD pieces go while XIHQ's own take their places (M.nativeHidden)
    talk.extraHide = M.nativeHidden;
    talk.press = function () if opts.keys then opts.keys.tap(talk.DIK_RETURN, 3); end end;
    talk.choice.tap = function (dik, polls) if opts.keys then opts.keys.tap(dik, polls or 1); end end;
    -- the server's menus (gmtell) in XIHQ's choice box while XIHQ is on
    talk.choice.serverOn = function () return M.S ~= nil and M.S.enabled == true; end
    talk.choice.toUtf8 = function (s) local ok, u = pcall(talk.toUtf8, s); return ok and u or s; end
    -- Synthesis, Party Members, Social, Bazaar, Trade
    require('modules.ui.windows.members').targeting = opts.targeting;
    local socialWin = require('modules.ui.windows.social');
    socialWin.targeting, socialWin.wm = opts.targeting, wm;
    require('modules.ui.social').open = socialWin.openAt;
    local lsWin = require('modules.ui.windows.linkshell');
    lsWin.targeting, lsWin.wm = opts.targeting, wm;
    require('modules.ui.linkshell').open = lsWin.openAt;
    local ptrade = require('modules.ui.ptrade');
    ptrade.onOpen = function () wm.open('ptrade'); end
    require('modules.ui.auction').onOpen = function () wm.open('auction'); end
    require('modules.ui.shop').onOpen = function () require('modules.ui.windows.shop').opened(wm); end
    require('modules.ui.bazaar').onAdopt = function () require('modules.ui.windows.bazaar').adopted(wm); end
    local guild = require('modules.ui.guild');
    guild.onOpen = function () require('modules.ui.windows.guild').opened(wm); end
    guild.S, guild.saved = settings, opts.save;
    require('modules.ui.windows.widescan').init(wm);
    ptrade.tell = function (text) game.say(text); end
    ptradeOn(settings);
    -- the search server: where the game's own is (settings.ah_host / ah_port when it is elsewhere)
    local ahs = require('modules.ui.ahsearch');
    ahs.host, ahs.port = rawget(settings, 'ah_host') or ahs.host, tonumber(rawget(settings, 'ah_port')) or ahs.port;
    -- the Log Out / Exit Game box: never up again on loading, only when asked
    local okW, wins = pcall(rawget, settings, 'windows');
    for _, id in ipairs({ 'logout', 'confirm', 'pinvite', 'ko', 'moogle', 'mogstore', 'delivery' }) do
        local st = okW and type(wins) == 'table' and rawget(wins, id) or nil;
        if type(st) == 'table' then st.open = false; end
    end
    require('modules.ui.windows.logout').init(wm);
    -- the game's Yes / No questions in XIHQ's box, answered with the game's own keys
    require('modules.ui.windows.confirm').init(wm);
    require('modules.ui.windows.pinvite').init(wm);
    require('modules.ui.confirm').tap = function (dik, polls) if opts.keys then opts.keys.tap(dik, polls); end end;
    -- the Mog House Moogle's menus in XIHQ's windows, answered with the game's own cursor and Enter
    require('modules.ui.windows.moogle').init(wm);
    require('modules.ui.windows.mogstore').init(wm);
    require('modules.ui.windows.movecount').init(wm);
    require('modules.ui.windows.delivery').init(wm);
    -- the treasure pool: XIHQ's window, opened by a drop (the game's own pool never shows)
    require('modules.ui.windows.loot').init(settings);
    -- items, gil and points gained: pop-ups (modules/ui/gains)
    require('modules.ui.windows.gains').init(settings);
    -- a player checked: XIHQ's Check window (the game's own check menus never show)
    require('modules.ui.windows.inspect').init(wm);
    require('modules.ui.inspect').tap = function (dik, polls) if opts.keys then opts.keys.tap(dik, polls); end end;
    require('modules.ui.moogle').tap = function (dik, polls) if opts.keys then opts.keys.tap(dik, polls); end end;
    -- K.O.: XIHQ's box in place of the game's; Return to Home Point presses Enter for the game's K.O. menu
    local ko = require('modules.ui.windows.ko');
    ko.init(wm);
    ko.tap = function (dik, polls) if opts.keys then opts.keys.tap(dik, polls); end end;
    require('modules.ui.windows.mainmenu').init(settings);   -- the first time: the Main Menu in the Menu Bar's place
    wm.init(settings, opts.save);
    -- zone changes: the UI fades out and back in; the zone's name and a spinner over the loading screen
    require('modules.ui.zoning').S = settings;
    local zonetitle = require('modules.ui.zonetitle');
    zonetitle.init();
    zonetitle.canShow = M.titleShown;
    debug.log('ui: XIV look %s', theme.imported and (theme.ready and 'imported' or 'imported, switched off (drawn colours)')
        or 'not imported (drawn colours)');
end

function M.settingsChanged(settings)
    M.S = settings;
    talk.S = settings;
    require('modules.ui.journal').S = settings;
    require('modules.ui.currency').S = settings;
    require('modules.ui.roe').S = settings;
    minimap.S = settings;
    require('modules.ui.gearsets').S = settings;
    wm.S = settings;
    hotbar.S = settings;
    hotbar.data.S = settings;
    settings.windows = settings.windows or {};
    settings.hotbar = settings.hotbar or {};
    settings.macros = settings.macros or {};
    settings.macro_folders = settings.macro_folders or {};
    require('modules.ui.game').S = settings;
    pcall(require('modules.ui.windows.macroedit').reset);   -- the macro being edited was the last character's
    require('modules.ui.zoning').S = settings;
    require('modules.ui.windows.loot').S = settings;
    require('modules.ui.gains').S = settings;
    pcall(require('modules.ui.gains').reset);
    ptradeOn(settings);
    -- the game controls XIHQ takes over with these settings (Confirm, Tab, '-': M.owns): the keys were built
    -- before them on a settings switch (a login), from the ones before
    local keys = package.loaded['modules.keys.init'];
    if keys and keys.rebuild then pcall(keys.rebuild); end
end

---Unloading: a trade going on is canceled.
function M.unload()
    pcall(require('modules.ui.windows.macroedit').flush);   -- a macro being typed: written
    pcall(require('modules.ui.cursor').unload);   -- Windows' cursor back
    pcall(require('modules.ui.ptrade').unload);
    pcall(require('modules.ui.bazaar').leave);
    pcall(function () require('modules.ui.ahgame').coverInfo(false); end);   -- the game's item info drawn again
    pcall(function () require('modules.ui.ahgame').unstay(); end);           -- the menu's distance check back
end

-- The game's own HUD pieces (its menu names), each with the XIHQ window that takes its place (by): not drawn
-- while that one is up. Those without one go whenever XIHQ is on, as XIHQ does their job another way.
M.NATIVE_HUD = {
    { by = 'minimap', names = minimap.COMPASS },                      -- the compass
    { names = { partywin = true } },                                  -- the party list (XIHQ's hidden too, or alone)
    { by = 'buffs',   names = { buff = true } },                      -- your status icons
    -- the target window; and gaugewin, the box over the command menu while you fight (its 128x44 layout sits
    -- there, it opens on engaging and closes on disengaging): your enemy's name and HP, which XIHQ's bar shows
    { by = 'target',  names = { targetwi = true, gaugewin = true } },
    { by = 'castbar', names = { casttime = true } },                  -- the cast bar
    -- the macro palettes (compact and full, both sets) Ctrl / Alt bring up: XIHQ's hotbars take their place
    -- (the macros themselves still go on Ctrl / Alt + a number, as the game has them)
    { names = { mcr1pall = true, mcr2pall = true, mcr1long = true, mcr2long = true } },
    -- the connection icon at the top right: only drawn when the game hears nothing from the server, which runs
    -- on this PC; if it stops the game says so in its own box (not hidden) and puts you back at the title
    { names = { netstat = true } },
    -- the description strip under the game's own item lists: XIHQ shows the item's tooltip instead (M.itemInfo);
    -- in events (a casket's "Obtain this item?") only while XIHQ asks the event's choices (nativeHidden), the
    -- item's tooltip by XIHQ's choice box
    { names = { iteminfo = true }, events = false },
};
-- The top bar: the title of the game menu in use (titlewin) and the help line explaining its choices (helpwind).
-- Only drawn while one of the game's own menus has the focus (one you opened: its main menu through the System
-- menu, an NPC's trade); with only XIHQ's windows up there's nothing of the game's for them to explain.
M.MENU_HELP = { titlewin = true, helpwind = true };

---The game's HUD pieces not to draw now ({ name = true }, nil for none). None while XIHQ is off (classic mode)
---or with "Show the game's own HUD" on (native_hud). In events (cutscenes too) they stay hidden while XIHQ's
---windows step aside.
---focus: the game's menu with the focus (gamestate.menu() when not given).
function M.nativeHidden(focus)
    local S = M.S;
    if not S or not S.enabled then return nil; end
    -- the game's Yes / No box, while XIHQ's asks the same (modules/ui/confirm)
    local asking = require('modules.ui.confirm').shown() and { comyn = true } or nil;
    -- the game's line /befriend opens for its request: XIHQ's box asks Send / Cancel (modules/ui/friends)
    local okBf, bf = pcall(function () return require('modules.ui.friends').asking ~= nil; end);
    -- the game's command menu (and its battle form), and a list opened from it: never drawn while XIHQ is on
    -- (modules/ui/cmdmenu)
    local base = require('modules.ui.cmdmenu').hidden(focus);
    if asking then base.comyn = true; end
    if okBf and bf then base[require('modules.ui.friends').LINE] = true; end
    -- the server's menu: XIHQ's choice box asks it (the game's shows only when XIHQ couldn't read it)
    if not talk.choice.leftToGame then base[talk.choice.SERVER] = true; end
    -- the game's K.O. menu (and its help line, as the focus): XIHQ's box takes its place
    local ko = require('modules.ui.windows.ko');
    if ko.up() then base.dead = true; base[ko.RAISE] = true; end   -- and its raise menu (resynus)
    -- the game's treasure pool and its Lot / Pass box: XIHQ's Treasure Pool takes their place (modules/ui/loot)
    for n in pairs(require('modules.ui.loot').NATIVE) do base[n] = true; end
    -- the game's check (a player's gear and comment): XIHQ's Check takes its place (modules/ui/inspect)
    local okIn, insp = pcall(function () return require('modules.ui.inspect').hidden(); end);
    if okIn and insp then for n in pairs(insp) do base[n] = true; end end
    -- the game's search and blacklist menus: XIHQ's Social takes their place (modules/ui/social)
    local soc = require('modules.ui.social');   -- (the live game: some stay the game's own, soc.leftToGame)
    for n in pairs(soc.NATIVE) do if not soc.leftToGame(n) then base[n] = true; end end
    -- the game's linkshell menus: XIHQ's Linkshells takes their place (modules/ui/linkshell)
    local lsm = require('modules.ui.linkshell');
    for n in pairs(lsm.NATIVE) do if not lsm.leftToGame(n) then base[n] = true; end end
    -- the game's number box (a Treasure Casket's lock): XIHQ's box asks it (modules/ui/numbox)
    if require('modules.ui.numbox').shown() then base[require('lib.numentry').MENU] = true; end
    -- the Mog House Moogle's menus: XIHQ's window shows them (modules/ui/moogle)
    local okMg, mog = pcall(function () return require('modules.ui.moogle').hidden(); end);
    if okMg and mog then for n in pairs(mog) do base[n] = true; end end
    -- the live game's auction menu: under XIHQ's Auction House, which browses through it (modules/ui/ahgame)
    local okAg, ahg = pcall(function () return require('modules.ui.ahgame').hidden(); end);
    if okAg and ahg then for n in pairs(ahg) do base[n] = true; end end
    if rawget(S, 'native_hud') == true then return base; end
    local event = gamestate.event();
    local hide = base;
    for _, h in ipairs(M.NATIVE_HUD) do
        if (not h.by or wm.isOpen(h.by)) and not (event and h.events == false) then
            for n in pairs(h.names) do hide[n] = true; end
        end
    end
    -- the game's item info in an event: hidden only while XIHQ asks its choices (talk on, none left to the game)
    -- and its box shows that item itself (choice.coversInfo: an item picked or listed). Any other is drawn: an
    -- item the event builds (an augmented Ambuscade cape's new stats), which XIHQ can't show from the item's id.
    local xihqTalks = event and talk.enabled() and not talk.choice.leftToGame;
    if xihqTalks then
        local okC, covers = pcall(talk.choice.coversInfo);
        if okC and covers then hide.iteminfo = true; end
    end
    -- the top bar: with no game menu of its own up (the chat line and command menu don't count), or with one
    -- XIHQ keeps from being drawn (a macro palette while Ctrl / Alt is held, an event's choice XIHQ asks, the
    -- event's wait box while XIHQ has its words)
    focus = focus or gamestate.menu();
    local asked = (focus == talk.choice.MENU and talk.choice.q ~= nil and not talk.choice.leftToGame)
        or (xihqTalks and talk.EVENT_BOXES[focus] == true);
    if gamestate.noMenu(focus) or hide[focus] or asked then
        for n in pairs(M.MENU_HELP) do hide[n] = true; end
    end
    return hide;
end

---The item a game menu's cursor is on while its item info would show (that one is hidden), as XIV shows it:
---the item's tooltip by the mouse. Only with the game's item info open (its own item lists: the main menu's
---Items and Equipment, an NPC's trade), and not over a XIHQ window with a tooltip of its own (that one wins).
---Never with no game menu in front (an item info left open behind) or the game's window in the background.
M.gameInFront = function () return require('modules.ui.cursor').sys.front(); end
function M.itemInfo()
    if gamestate.event() then return nil; end   -- an event's item: by XIHQ's choice box (choice.picked)
    if gamestate.noMenu() then return nil; end
    -- the live game's auction menu under XIHQ's Auction House: its list's item info stays hidden, the window has
    -- tooltips of its own (else the hidden list's item would follow the mouse)
    local okAg, ahBrowsing = pcall(function () return require('modules.ui.ahgame').browsing(); end);
    if okAg and ahBrowsing then return nil; end
    local okF, front = pcall(M.gameInFront);
    if okF and front == false then return nil; end
    local hidden = M.nativeHidden();
    if not hidden or not hidden.iteminfo then return nil; end
    local open = talk.openNames;
    if not open or not open.iteminfo then return nil; end
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    local id = inv and inv:GetSelectedItemId() or 0;
    local game = require('modules.ui.game');
    local r = game.itemRes(id);
    if not r then return nil; end
    require('modules.ui.windows.itemtip').tip(r);
    return id;
end

---True when XIHQ takes a game control over (keys.ownActive).
function M.owns(id)
    if not M.S or not M.S.enabled then return false; end
    if id == 'menu' then return M.S.own_menu ~= false; end
    if id == 'cycle' then return rawget(M.S, 'game_target') ~= true; end   -- "Use the game's targeting": Tab is the game's
    if id == 'confirm' then return rawget(M.S, 'confirm_target') == true; end   -- "Use Confirm keybind"
    return false;
end

---An own key was pressed.
function M.onAction(id, shift, targeting)
    if not M.S or not M.S.enabled then return; end
    if id == 'win_character' then wm.toggle('character');
    elseif id == 'win_inventory' then wm.toggle('inventory');
    elseif id == 'win_actions' then wm.toggle('actions');
    elseif id == 'win_armoury' then if wm.isOpen('armoury') then wm.close('armoury'); else require('modules.ui.windows.armoury').show(); end
    elseif id == 'win_map' then wm.toggle('areamap');
    elseif id == 'win_journal' then wm.toggle('journal');
    elseif id == 'win_synth' then wm.toggle('synth');
    elseif id == 'win_currency' then wm.toggle('currency');
    elseif id == 'win_roe' then wm.toggle('roe');
    elseif id == 'win_social' then wm.toggle('social');
    elseif id == 'win_linkshell' then wm.toggle('linkshell');
    elseif id == 'win_gearsets' then require('modules.ui.windows.gearsets').toggle();
    elseif id == 'win_trade' then if wm.isOpen('trade') then wm.close('trade'); else require('modules.ui.windows.trade').open(wm); end
    elseif id == 'menu' then wm.toggle('system');
    elseif id == 'input_mode' then require('modules.pad.wire').flipMode();
    elseif id == 'cycle' then if rawget(M.S, 'game_target') ~= true then targeting.cycle(shift and -1 or 1, 'a', 'tab'); end
    elseif id == 'cycle_back' then if rawget(M.S, 'game_target') ~= true then targeting.cycle(-1, 'a', 'tab'); end
    elseif id == 'cycle_b' then if rawget(M.S, 'game_target') ~= true then targeting.cycle(shift and -1 or 1, 'b', 'tab'); end
    elseif id == 'cycle_b_back' then if rawget(M.S, 'game_target') ~= true then targeting.cycle(-1, 'b', 'tab'); end
    elseif id == 'confirm' then require('modules.ui.interact').confirm();
    elseif id:match('^target_p%d$') then M.targetMember(tonumber(id:sub(-1)), targeting);
    else
        local bar, n = id:match('^hb(%d+)_(%d+)$');
        if bar then hotbar.use(tonumber(bar), tonumber(n));
        elseif id == 'hb_next' then hotbar.data.stepAll(1);
        elseif id == 'hb_prev' then hotbar.data.stepAll(-1); end
    end
end

---F1-F6: targets the n-th in the party list (1: you), when they are in this zone.
function M.targetMember(n, targeting)
    local p = require('modules.ui.game').party()[n];
    if p and p.here and p.index ~= 0 and targeting then targeting.set(p.index); return true; end
    return false;
end

---Esc: closes XIHQ's top window or menu. True when it did (the game doesn't get this Esc).
function M.escape()
    if not M.S or not M.S.enabled then return false; end
    return wm.escape();
end

---HUD Layout: opens the editor, or with n uses saved layout n. Returns a line to say.
function M.hudLayout(n)
    local hl = require('modules.ui.hudlayout');
    if n then
        if hl.use(n) then return 'HUD layout ' .. n .. '.'; end
        return 'No HUD layout ' .. n .. ' saved.';
    end
    hl.open();
    return nil;
end

---Esc, decided once a press. The game's own pieces come first: with any of them open (gamePiece: what
---gamestate.openPiece says, a menu, its chat line or an event) the game gets Esc and closes it. Then XIHQ's
---window on top; then, with nothing targeted (targeted: Esc would untarget, the game's), the System menu.
---Returns true when XIHQ took this Esc, and why.
---Not the System menu within M.ESC_QUIET seconds of a game piece closing (an NPC's last line, a choice, a menu):
---a second Esc meant for what just closed (the debug log has them 0.9 to 1.1 s after) goes to the game.
M.ESC_QUIET = 1.5;
M.clock = os.clock;
M.pieceAt = nil;   -- when a game piece (gamestate.openPiece, or the keys left to the game) was last seen open
---Each key poll: whether a game piece is open now.
function M.notePiece(open)
    if open then M.pieceAt = M.clock(); end
end
function M.escPress(gamePiece, targeted)
    -- the Moogle's bag window: closed first, back to its Storage list (the game's, open under it)
    local okMg, mog = pcall(function () return require('modules.ui.moogle').escape(); end);
    if okMg and mog then return true, 'closed the Moogle\'s bag window'; end
    -- the game's Layout / Gardening picker (no menu up): its Esc leaves it
    local okPk, pick = pcall(function () return require('modules.ui.moogle').escToGame(); end);
    if okPk and pick then return false, 'to the game: its Layout / Gardening picker'; end
    -- the live game's auction menu under XIHQ's Auction House: Esc is XIHQ's (its window closes, and the menu with it)
    local okAg, ahEsc = pcall(M.ahEscape, gamePiece);
    if okAg and ahEsc then return true, ahEsc; end
    if gamePiece then M.notePiece(true); return false, 'to the game: ' .. gamePiece .. ' is open'; end
    -- hidden (modules/ui/hideall): Esc shows everything again, rather than closing a window nobody sees
    if require('modules.ui.hideall').show() then return true, 'showed XIHQ (it was hidden)'; end
    -- the Hotbar Palette (a pad's Set to Hotbar): left, rather than closing a window it stepped aside from
    local cb = package.loaded['modules.ui.windows.crossbar'];
    if cb and cb.endAssign and cb.endAssign('Esc') then return true, 'left the Hotbar Palette'; end
    if M.escape() then return true, 'closed a XIHQ window'; end
    if M.pieceAt and M.clock() - M.pieceAt < M.ESC_QUIET then
        M.pieceAt = nil;   -- one Esc kept quiet, not every press (back from alt-tab, 3 more were lost)
        return false, 'to the game: a game piece just closed (no System menu)';
    end
    if not targeted and M.escMenu() then
        wm.open('system');
        return true, 'opened the System menu';
    end
    return false, 'to the game';
end

---Esc on the game's auction menu while XIHQ's Auction House browses through it (modules/ui/ahgame): XIHQ's
---window on top closes (the Auction House closes the game's menu); with none, the game's menu closes. Returns
---what was done, or nil when the Esc isn't this one.
function M.ahEscape(gamePiece)
    local ahg = require('modules.ui.ahgame');
    if not ahg.browsing() then return nil; end
    local name = type(gamePiece) == 'string' and gamePiece:match('^menu "(.-)"$');
    if not name or not (ahg.NAMES[name] or name == 'iteminfo') then return nil; end
    if M.escape() then return 'closed a XIHQ window (the auction menu under it)'; end
    ahg.close();
    return 'closed the auction menu under XIHQ';
end

---Whether Esc with nothing to close or untarget opens the System menu.
function M.escMenu()
    return M.S ~= nil and M.S.enabled and M.S.esc_menu ~= false and M.shown();
end

-- Events on things in the field you open where you stand (a monster's Treasure Casket, a chest, a coffer): no
-- cutscene, often with monsters about, so XIHQ's windows stay up (its boxes ask their lock and items).
M.FIELD_OBJECTS = { ['Treasure Casket'] = true, ['Treasure Chest'] = true, ['Treasure Coffer'] = true };
M.eventActor = function () return require('lib.eventdata').actor; end
M.entityName = function (idx)
    return AshitaCore:GetMemoryManager():GetEntity():GetName(idx);
end
---True while the event running is one of those.
function M.fieldEvent()
    local okA, idx = pcall(M.eventActor);
    if not okA or type(idx) ~= 'number' or idx == 0 then return false; end
    local okN, name = pcall(M.entityName, idx);
    return okN and M.FIELD_OBJECTS[name] == true;
end

---Whether XIHQ's windows are drawn now.
function M.shown()
    if not M.S or not M.S.enabled then return false; end
    if not gamestate.inWorld() then return false; end
    if gamestate.interfaceHidden() then return false; end
    if require('modules.ui.hideall').hidden then return false; end   -- hidden for a screenshot (Ctrl+Z)
    if M.S.hide_in_events ~= false and gamestate.event() and not M.fieldEvent() then return false; end
    -- faded out for a zone change, or out of a game session (logged out, the connection lost)
    if require('modules.ui.zoning').hidden() then return false; end
    return true;
end

---Whether the loading screen's title and spinner are drawn now: XIHQ on, not in screenshot mode, and once
---in the zone, no event running (the windows' own rule, without the fade or a character in the world).
function M.titleShown()
    if not M.S or not M.S.enabled then return false; end
    if gamestate.interfaceHidden() then return false; end
    if require('modules.ui.hideall').hidden then return false; end
    if require('lib.session').atTitle() then return false; end   -- logged out: the title screen is the game's
    if not require('modules.ui.zoning').zoning() and M.S.hide_in_events ~= false and gamestate.event() then
        return false;
    end
    return true;
end

-- The game hides the Windows cursor during an NPC's event (a shop opened by talking to its keeper, say).
-- With a XIHQ window open, XIHQ draws the cursor itself then (ImGui's), as the choice box does; not
-- while a button is held (mouselook hides it on purpose).
M.drawsCursor = false;
local okFfi, ffi = pcall(require, 'ffi');
pcall(function () ffi.cdef('short GetAsyncKeyState(int vKey);'); end);
M.buttonHeld = function ()
    local ok, held = pcall(function ()
        return bit.band(ffi.C.GetAsyncKeyState(1), 0x8000) ~= 0 or bit.band(ffi.C.GetAsyncKeyState(2), 0x8000) ~= 0;
    end);
    return ok and held;
end
function M.windowCursor()
    local io = imgui.GetIO();
    if not io then return; end
    local choice = talk.choice;
    if choice and choice.drawsCursor then return; end   -- the choice box has it
    -- not in the background: ImGui draws nothing there, and its cursor took Windows' shape away (none showed)
    local okF, front = pcall(function () return require('modules.ui.cursor').sys.front(); end);
    -- not while XIHQ draws its own arrow: Windows' is hidden then by XIHQ, not the game; taking it for the game's
    -- hiding, ImGui's cursor came and XIHQ's gave way to it, every other frame (a flashing cursor, 2026-12-08)
    local okD, drawing = pcall(function () return require('modules.ui.cursor').drawing(); end);
    -- nor with XIHQ's own cursor (the default): it draws one over its windows where the game hid Windows' (cursor.lua).
    -- ImGui's turned on there made XIHQ's give way to it, so XIHQ's never came back while Windows' stayed hidden (on
    -- loading XIHQ, the game's cursor had no shape): ImGui's arrow, dropped and drawn again with each click, until a
    -- click showed Windows' (a tester, 2026-12-09)
    local okO, own = pcall(function () return require('modules.ui.cursor').own(M.S); end);
    local want = M.shown() and wm.anyOpen() and not M.buttonHeld() and not (choice and choice.cursorShown())
        and not (okF and front == false) and not (okD and drawing == true) and not (okO and own == true);
    want = want and true or false;
    if want == M.drawsCursor then return; end
    M.drawsCursor = want;
    io.MouseDrawCursor = want;
    debug.log('ui: %s', want and 'the game hid the mouse over a XIHQ window: XIHQ draws it' or 'mouse back to Windows');
end

---A trade going on, or someone asking you: its window is up, whatever closed it (closing it cancels: windows/ptrade).
function M.keepTrade()
    local st = require('modules.ui.ptrade').state;
    if (st == 'open' or st == 'asked') and not wm.isOpen('ptrade') then wm.open('ptrade'); return true; end
    return false;
end

local drawFrame;
---Each frame: XIHQ's windows. The party, alliance and statuses read once for it (game.beginFrame).
function M.draw(scale)
    local game = require('modules.ui.game');
    game.beginFrame();
    pcall(theme.frame);   -- (the style alpha this frame begins with: colours packed in Lua, theme.luaU32)
    local ok, err = pcall(drawFrame, scale);
    game.endFrame();
    if not ok then error(err, 0); end
end

drawFrame = function (scale)
    pcall(require('modules.ui.game').tick);   -- macros' waiting lines, shown or not
    -- a macro being typed: written once the typing pauses, at once as a zone change starts
    pcall(function ()
        require('modules.ui.windows.macroedit').tick(require('modules.ui.zoning').zoning());
    end);
    pcall(require('modules.ui.journal').tick);  -- saves the quest logs a zone-in brought
    pcall(require('modules.ui.currency').tick); -- saves the currencies the server sent
    pcall(require('modules.ui.roe').tick);      -- saves the Records of Eminence the server sent
    pcall(require('modules.ui.interact').tick); -- talking / attacking a moment after targeting
    pcall(require('modules.ui.synth').tick);    -- repeats, and the end of a synthesis the server forgot
    pcall(require('modules.ui.ahsearch').tick); -- the auction house's lists from the search server
    local okAg, errAg = pcall(require('modules.ui.ahgame').tick);   -- or through the game's menu (the live game)
    if not okAg and not M.ahgameWarned then M.ahgameWarned = true; debug.log('ahgame: %s', tostring(errAg)); end
    pcall(require('modules.ui.bazaar').tick);   -- someone's bazaar: they left, or you walked away
    pcall(require('modules.ui.shop').tick);     -- a sale the shop never took
    pcall(require('modules.ui.guild').tick);    -- a guild's answer that never came
    pcall(require('modules.ui.widescan').tick); -- a scan with no answer; the game's scan menu kept shut
    pcall(require('modules.ui.gains').tick);    -- bag changes settled into pop-ups; old ones gone
    if M.S and M.S.enabled then pcall(M.keepTrade); end
    -- logging out: XIHQ's box while its windows are on (not in classic mode); the count, or its end
    local logout = require('modules.ui.logout');
    logout.enabled = M.S ~= nil and M.S.enabled == true;
    pcall(logout.tick);
    -- the game's Yes / No questions: XIHQ's box while its windows are drawn
    local confirm = require('modules.ui.confirm');
    confirm.enabled = M.S ~= nil and M.S.enabled == true and M.shown();
    pcall(confirm.tick);
    -- K.O.: XIHQ's box while its windows are drawn
    local ko = require('modules.ui.windows.ko');
    ko.enabled = M.S ~= nil and M.S.enabled == true and M.shown();
    pcall(ko.tick);
    -- the Mog House Moogle's menus: XIHQ's window while its windows are drawn
    local moogle = require('modules.ui.moogle');
    moogle.enabled = M.S ~= nil and M.S.enabled == true and M.shown();
    local okMg, errMg = pcall(moogle.tick);
    if not okMg and not M.moogleWarned then M.moogleWarned = true; debug.log('moogle: %s', tostring(errMg)); end
    -- auto-stack: part stacks merged by the server's own sort, when nothing else is going on (modules/ui/itemsort)
    if M.S and M.S.enabled then
        local okAs, errAs = pcall(require('modules.ui.itemsort').tick, M.S);
        if not okAs and not M.stackWarned then M.stackWarned = true; debug.log('itemsort: %s', tostring(errAs)); end
    end
    -- Stack: split stacks being merged, one request at a time (modules/ui/stacker); runs with the window shut too
    local stacker = package.loaded['modules.ui.stacker'];
    if stacker and stacker.job then
        local okSk, errSk = pcall(stacker.tick);
        if not okSk then
            pcall(stacker.stop, 'Stopped.');
            if not M.stackerWarned then M.stackerWarned = true; debug.log('stacker: %s', tostring(errSk)); end
        end
    end
    -- NPC dialogue: up during events, when the other windows are not
    local okT, errT = pcall(talk.tick);
    if not okT and not M.tickWarned then M.tickWarned = true; print('[XIHQ] talk: ' .. tostring(errT)); end
    -- an event's number (a Treasure Casket's combination): XIHQ's box in place of the game's, while XIHQ is on
    local nb = require('modules.ui.numbox');
    local okNb, errNb = pcall(nb.tick, M.S ~= nil and M.S.enabled == true and gamestate.loggedIn());
    if not okNb and not M.numWarned then M.numWarned = true; debug.log('numbox: %s', tostring(errNb)); end
    -- hidden for a screenshot (modules/ui/hideall): the ticks above and the cursor's below run; nothing is drawn
    -- (a capture of a game menu XIHQ doesn't cover: none of XIHQ in the picture, modules/ui/menugap)
    local capturing = require('modules.ui.menugap').capturingNow();
    if M.S and M.S.enabled and gamestate.loggedIn() and not require('modules.ui.hideall').hidden and not capturing then
        theme.s = wm.base(scale) * (M.S.scale or 1);
        theme.xivFonts = M.S.xiv_fonts ~= false;
        theme.useLook(rawget(M.S, 'xiv_look') ~= false);
        require('modules.ui.themes').sync(M.S);   -- the chosen theme (only redone when it changed)
        -- the target's arrow and ring (under the balloons and windows)
        local marks = require('modules.ui.targetmark');
        marks.S = M.S;
        beat.mark('windows: target markers');
        local okM, errM = pcall(marks.draw);
        beat.mark('windows: talk and balloons');
        if not okM and not M.markWarned then M.markWarned = true; debug.log('target markers: %s', tostring(errM)); end
        local ok, err = pcall(talk.draw, scale);
        if ok then ok, err = pcall(talk.choice.draw, scale); end
        if ok then ok, err = pcall(nb.draw); end
        if not ok and not M.talkWarned then M.talkWarned = true; print('[XIHQ] talk: ' .. tostring(err)); end
        -- a Home Point's "Teleport where?": the map on the Home Point the choice is on
        local okH, errH = pcall(require('modules.ui.hpmap').draw);
        if not okH and not M.hpWarned then M.hpWarned = true; debug.log('home point map: %s', tostring(errH)); end
    end
    pcall(M.windowCursor);
    pcall(require('modules.ui.cursor').frame, M.S);   -- over the world: what a right-click there would do
    -- the loading screen: the zone's name and a spinner
    local okZ, errZ = pcall(require('modules.ui.zonetitle').draw);
    if not okZ and not M.titleWarned then M.titleWarned = true; debug.log('zone title: %s', tostring(errZ)); end
    if not M.shown() then
        W.menu, W.drag, W.drop = nil, nil, nil;
        return;
    end
    if capturing then return; end   -- (the windows kept open, only not drawn for the capture's frames)
    -- the item a game menu is on, in place of its item info (drawn with the windows; theirs come after and win)
    local okI, errI = pcall(M.itemInfo);
    if not okI and not M.itemWarned then M.itemWarned = true; debug.log('item info: %s', tostring(errI)); end
    require('modules.ui.fade').run(require('modules.ui.zoning').strength(), wm.draw, scale);
end

return M;
