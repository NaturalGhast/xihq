--[[
* XIHQ - game menus XIHQ doesn't cover yet: found as they open, a hint for the player, and (opted in) a report
* for the author, made by the player on GitHub.
*
* Covered: the menus XIHQ blocks at their source (the main menu's key, the shops it replaces), replaces with a
* window of its own (event boxes, Yes / No, the K.O. menu, the treasure pool, the Mog House's menus) or keeps
* hidden for a HUD piece of its own (M.covered). Any other menu with the focus for M.SETTLE seconds, while
* XIHQ's windows are on, is a gap. Menus reached from the game's own main menu are the player's choice (its
* key with "'-' opens the System menu" off, or System > Original Main Menu): none of them is a gap until the
* focus is back in the world (for more than the frame the game has none, backing out of one: M.FREE_FOR).
*
* A gap menu is never hidden: XIHQ has no window for it, and hiding it would leave its keys live with nothing
* on the screen. (Every menu XIHQ hides as a backstop is a covered one.)
*
* The game's own map (M.MAPS: /map, a macro, its main-menu entry) and what opens from it are the player's choice
* too, as the main menu's: XIHQ's map is a window of its own (its key, M), and the game's has what XIHQ's hasn't
* (its markers, its list of home points, survival guides and waypoints). Neither is a gap until back in the world.
*
* The hint: "Not in XI:HQ yet. Ctrl+Shift+X for the game's menus." for a few seconds, once a menu a session.
*
* The report (General > "Help find unsupported menus", asked once): off, nothing is recorded or offered. On, a
* gap not offered before is captured (a screenshot with the menu up, XIHQ's chat and the hint left out of it)
* and offered: Report on the hint, /xihq report, or General > Unsupported Menu Reporter. The report window shows
* what would be sent (the menu, the zone, XIHQ's version, the server profile, the last key or button and its
* bind; nothing else: no character, no chat, no paths) beside the picture. Report puts the picture on the
* clipboard (lib/clip) and opens GitHub's new-issue page for it in the browser, filled in; the player pastes the
* picture and presses Submit. XIHQ sends nothing itself: no token, no upload. Each menu is offered once
* (ui.menu_offered, kept). The records not yet reported or skipped are kept too (ui.menu_queue, per character),
* each with its screenshot's path: the Unsupported Menu Reporter (System menu) works through them.
--]]

local M = {
    seen = {},       -- menus hinted this session
    pending = {},    -- records to report or skip, oldest first (kept: ui.menu_queue, per character)
    loaded = false,  -- the kept ones read in (the character's settings)
    listWanted = false,   -- /xihq report with more than one: the list window
    test = {},       -- /xihq menugap test <menu>: counted as a gap (this session)
    toast = nil,     -- { text, at, rec }
    shooting = nil,  -- { rec, frames, asked, at }: a capture under way
    retakeAt = nil,  -- a Retake's capture, at this time
    asking = nil,    -- the opt-in question up
    report = nil,    -- the record the report window shows
};

M.SETTLE = 0.3;      -- seconds a menu has the focus before it counts
M.TOAST_FOR = 6;     -- seconds the hint shows
M.HIDE_FRAMES = 2;   -- frames drawn without XIHQ's chat and hint before a capture
M.SHOT_GIVE_UP = 3;  -- seconds a capture may take
M.RETAKE_DELAY = 3;  -- seconds before a Retake's capture (time to open the menu again, or not)
M.RECENT = 6;        -- recent screenshots offered in its place
M.SHOT_NAME = 'xihq-menu';   -- the capture's file name, before its time stamp (not the character's)

M.HINT = "Not in XI:HQ yet. Ctrl+Shift+X for the game's menus.";
M.COPIED = 'Screenshot copied — Ctrl+V in the issue to attach.';
M.PASTE_LINE = '(Paste screenshot here: Ctrl+V)';   -- the issue's text, where the picture goes (GitHub takes no image by URL)
M.REPORT_SHOT = 'Opens a GitHub issue. Your screenshot is copied: press Ctrl+V in the issue to attach it.';
M.REPORT_PLAIN = 'Opens a GitHub issue in your browser. You press Submit.';
M.SHOW_FILE_TIP = 'Or drag this file into the issue.';
M.TITLE = 'Unsupported Menu Reporter';
M.QUESTION = "Help find menus XI:HQ doesn't cover yet?";
M.WHAT = 'Offers a prefilled GitHub issue when one opens. You press Submit. General can change it.';
M.URL = 'https://github.com/NaturalGhast/xihq/issues/new';

-- Always covered (menu names as the game has them).
M.STATIC = {
    [''] = true, inline = true, chatctrl = true, playermo = true,   -- the world, the chat line, the command menu
    menuwind = true, logwindo = true,                               -- kept from their keys (modules/keys)
    query = true, rem4li2 = true, rem4line = true, comyn = true, gmtell = true, mapframe = true,   -- events
    passinpu = true,                                                -- a casket's lock (modules/ui/numbox)
    dead = true, resynus = true,                                    -- K.O. (windows/ko)
    loot = true, lootope = true,                                    -- the treasure pool (modules/ui/loot)
    inspect = true,                                                 -- a player checked (windows/inspect)
    iteminfo = true, netstat = true, buff = true, partywin = true, targetwi = true, gaugewin = true,
    casttime = true, titlewin = true, helpwind = true,              -- HUD pieces (ui.NATIVE_HUD, MENU_HELP)
    mcr1pall = true, mcr2pall = true, mcr1long = true, mcr2long = true,   -- macro palettes (the hotbars)
    compass = true, compassd = true, compassf = true,               -- the compass (windows/minimap)
};

-- Seams (set by XIHQ; the tests replace them).
M.now = function () return os.clock(); end
M.menu = function () return require('lib.gamestate').menu(); end
M.active = function () return false; end   -- XIHQ on with its windows, in the world, not between zones
M.settings = function () return nil; end   -- the ui settings
M.save = function () end
M.zone = function () return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end
M.zoneName = function (id) return AshitaCore:GetResourceManager():GetString('zones.names', id) or ''; end
M.version = function () return addon and addon.version or '?'; end
M.profile = function () local p = require('lib.serverprofile').active(); return p and (p.label or p.id) or '?'; end
M.input = function () return require('lib.lastinput').text(); end
M.take = function (how, done, name) return require('lib.shot').take(how, done, name); end
M.copy = function (file) return require('lib.clip').copyPng(file); end
M.wine = function () return require('lib.clip').wine(); end
M.shell = function (file, params, done) return require('lib.offthread').shell(file, params, 1, done); end
M.shotDir = function ()   -- lib/shot's folder (a test run's override included)
    local ok, d = pcall(function () return require('lib.shot').sys.dir(); end);
    return ok and type(d) == 'string' and d or (AshitaCore:GetInstallPath() .. 'screenshots\\');
end
M.listDir = function (dir)
    local ok, names = pcall(ashita.fs.get_directory, dir, '.*');
    return ok and type(names) == 'table' and names or {};
end
M.say = function (msg) print('[XIHQ] ' .. msg); end
M.log = function (fmt, ...) require('lib.debug').log(fmt, ...); end
M.time = function () return os.time(); end
M.exists = function (f) local h = io.open(f, 'rb'); if h then h:close(); return true; end return false; end
M.remove = function (f) return os.remove(f); end

-- ---------------------------------------------------------------- covered

---Menu names the modules loaded have (a module's list grows: it's read where it's kept). Each module's lists
---are read on their own: one that can't be read (not loaded right) never takes the others' with it.
local function fromModules(set)
    local L = setmetatable({}, { __index = function (_, k)
        local m = package.loaded[k];
        return type(m) == 'table' and m or nil;   -- (a module that failed to load leaves a marker, not a table)
    end });
    local function addAll(t) if type(t) == 'table' then for k in pairs(t) do set[k] = true; end end end
    local function add(n) if type(n) == 'string' then set[n] = true; end end
    local gs = L['lib.gamestate'];
    if gs then addAll(gs.FREE_MENUS); addAll(gs.PALETTES); addAll(gs.TYPING); end
    local talk = L['modules.ui.windows.talk'];
    if talk then addAll(talk.EVENT_BOXES); addAll(talk.ASKING); add(talk.MAP); end
    local ui = L['modules.ui.init'];
    if ui then
        addAll(ui.MENU_HELP);
        for _, h in ipairs(type(ui.NATIVE_HUD) == 'table' and ui.NATIVE_HUD or {}) do addAll(h.names); end
    end
    local loot = L['modules.ui.loot'];
    if loot then addAll(loot.NATIVE); end
    local moogle = L['modules.ui.moogle'];
    if moogle then addAll(moogle.MENUS); end
    local ne = L['lib.numentry'];
    if ne then add(ne.MENU); end
    local ko = L['modules.ui.windows.ko'];
    if ko then add(ko.MENU); add(ko.RAISE); end
    local ch = L['modules.ui.windows.choice'];
    if ch then add(ch.MENU); add(ch.SERVER); end
    local cf = L['modules.ui.confirm'];
    if cf then add(cf.MENU); end
    local cm = L['modules.ui.cmdmenu'];
    if cm then addAll(cm.LISTS); end   -- the command menu's lists (Magic's): hidden and closed with it
    local keys = L['modules.keys.init'];
    if keys then addAll(keys.BACKSTOP); end
    local social = L['modules.ui.social'];
    if social then addAll(social.NATIVE); end
    local lsm = L['modules.ui.linkshell'];
    if lsm then addAll(lsm.NATIVE); end
    local ahg = L['modules.ui.ahgame'];
    if ahg and ahg.active then addAll(ahg.NAMES); end   -- (the live game: XIHQ's window, or the player's choice)
    local shop = L['modules.ui.shop'];
    if shop and shop.enabled == false then addAll(shop.NATIVE); end   -- (XIHQ's Shop off: the game's, chosen)
    if shop then addAll(shop.held); end   -- (XIHQ's Shop on: the game's, up anyway, hidden and shut: modules/ui/shop)
    local bz = L['modules.ui.bazaar'];
    if bz then addAll(bz.held); end   -- (a bazaar the game asked for: XIHQ's window; the game's list hidden and shut)
    local guild = L['modules.ui.guild'];
    if guild and guild.enabled == false then addAll(guild.NATIVE); end   -- (XIHQ's Guild Shop off: the game's, chosen)
    local ws = L['modules.ui.widescan'];
    if ws and ws.enabled == false then addAll(ws.NATIVE); end   -- (XIHQ's Wide Scan off: the game's, from its map)
    if ws then addAll(ws.held); end   -- (XIHQ's on: the game's, up anyway, hidden and shut: modules/ui/widescan)
end

---Every menu name XIHQ covers now (STATIC and the loaded modules' lists): for tests/menus_spec.
function M.coveredSet()
    local set = {};
    for k in pairs(M.STATIC) do set[k] = true; end
    pcall(fromModules, set);
    return set;
end

---Whether XIHQ covers the game menu name.
function M.covered(name)
    if M.test[name] then return false; end
    if M.STATIC[name] then return true; end
    local set = {};
    pcall(fromModules, set);
    return set[name] == true;
end

-- ---------------------------------------------------------------- the record

---What a report says: the menu, the zone, XIHQ's version, the server profile, the last input. Nothing else.
function M.record(name)
    local function get(f, ...) local ok, v = pcall(f, ...); return ok and v or nil; end
    local zone = tonumber(get(M.zone)) or 0;
    return {
        menu = name, zone = zone, zoneName = get(M.zoneName, zone) or '', version = tostring(get(M.version) or '?'),
        profile = tostring(get(M.profile) or '?'), input = tostring(get(M.input) or 'none'), include = true,
        at = tonumber(get(M.time)),
    };
end

function M.issueTitle(rec) return 'Unsupported menu: ' .. rec.menu; end

---The issue's text (shown before it's opened).
function M.body(rec)
    local lines = {
        'Menu: ' .. rec.menu,
        ('Zone: %d%s'):format(rec.zone, rec.zoneName ~= '' and (' (' .. rec.zoneName .. ')') or ''),
        'XI:HQ: ' .. rec.version,
        'Server profile: ' .. rec.profile,
        'Last input: ' .. rec.input,
    };
    if M.hasShot(rec) then lines[#lines + 1] = ''; lines[#lines + 1] = M.PASTE_LINE; end
    return table.concat(lines, '\n');
end

---Percent-encodes a URL parameter (everything but A-Z a-z 0-9 - . _ ~).
function M.enc(v)
    return (tostring(v):gsub('[^%w%-%._~]', function (c) return ('%%%02X'):format(c:byte()); end));
end

---GitHub's new-issue page, filled in.
function M.issueUrl(rec)
    return ('%s?title=%s&body=%s'):format(M.URL, M.enc(M.issueTitle(rec)), M.enc(M.body(rec)));
end

-- ---------------------------------------------------------------- settings

local function prefs()
    local u = M.settings();
    if type(u) ~= 'table' then return nil; end
    return u;
end

---Whether reports are on.
function M.reporting()
    local u = prefs();
    return u ~= nil and rawget(u, 'menu_report') == true;
end

local function offered(name)
    local u = prefs();
    local t = u and rawget(u, 'menu_offered');
    return type(t) == 'table' and rawget(t, name) == true;
end

-- ---------------------------------------------------------------- the queue, kept per character

M.FIELDS = { 'menu', 'zone', 'zoneName', 'version', 'profile', 'input', 'shot', 'at', 'seen' };

---Writes the records not yet reported or skipped to the character's settings (ui.menu_queue).
function M.persist()
    local u = prefs();
    if not u then return; end
    local out = {};
    for _, rec in ipairs(M.pending) do
        local e = {};
        for _, f in ipairs(M.FIELDS) do e[f] = rec[f]; end
        out[#out + 1] = e;
    end
    u.menu_queue = out;
    pcall(M.save);
end

---Reads the kept records in, once the character's settings are there (this session's after them).
function M.load()
    if M.loaded then return; end
    local u = prefs();
    if not u then return; end
    M.loaded = true;
    local t = rawget(u, 'menu_queue');
    if type(t) ~= 'table' then return; end
    local list = {};
    for i = 1, #t do
        local e = rawget(t, i);
        if type(e) == 'table' and type(rawget(e, 'menu')) == 'string' then
            local rec = { include = true };
            for _, f in ipairs(M.FIELDS) do rec[f] = rawget(e, f); end
            rec.zone, rec.at, rec.seen = tonumber(rec.zone) or 0, tonumber(rec.at), rec.seen == true;
            rec.zoneName, rec.version = tostring(rec.zoneName or ''), tostring(rec.version or '?');
            rec.profile, rec.input = tostring(rec.profile or '?'), tostring(rec.input or 'none');
            if type(rec.shot) ~= 'string' or rec.shot == '' then rec.shot = nil; end
            list[#list + 1] = rec;
        end
    end
    for _, r in ipairs(M.pending) do list[#list + 1] = r; end
    M.pending = list;
end

---Whether a record has a screenshot to show and paste (its file still there).
function M.hasShot(rec)
    return rec.include ~= false and rec.shot ~= nil and M.exists(rec.shot) == true;
end

---Records waiting (the list window's; the System menu button's badge).
function M.unreviewed() M.load(); return #M.pending; end

---Whether any new one waits, not yet seen in the Reporter (the glowing dot: on the System button, beside the
---Reporter's entry). Seen ones stay listed until reported, skipped or deleted.
function M.waiting()
    local ok = pcall(M.load);
    if not ok then return false; end
    for _, r in ipairs(M.pending) do if not r.seen then return true; end end
    return false;
end

---Marks records seen (the Reporter showed them; a report opened for one), kept. Returns how many were new.
function M.markSeen(list)
    local n = 0;
    for _, r in ipairs(list or M.pending) do
        if not r.seen then r.seen = true; n = n + 1; end
    end
    if n > 0 then M.persist(); end
    return n;
end

---/xihq report, the settings' button: one waiting, its report; more, the Reporter's list.
function M.openReporter()
    M.load();
    if #M.pending > 1 then M.listWanted = true; return 'list'; end
    if M.open() then return 'report'; end
    M.say('No unsupported menus to report.');
    return nil;
end

local function markOffered(name)
    local u = prefs();
    if not u then return; end
    local t = rawget(u, 'menu_offered');
    if type(t) ~= 'table' then u.menu_offered = {}; t = u.menu_offered; end
    t[name] = true;
    pcall(M.save);
end

-- ---------------------------------------------------------------- watching

M.cur, M.curAt, M.fired, M.chosen = nil, 0, false, false;
-- The game's map (the client's menu names): the player's choice, however it was opened, and what opens from it.
-- (mapframe, drawn with it, is covered: events show it beside a choice, windows/talk's MAP.)
M.MAPS = { map0 = true, mapv2 = true, mapv3 = true };

-- The focus back in the world (or its chat line): a chosen chain ends.
M.FREE = { [''] = true, inline = true, playermo = true, chatctrl = true };
M.CHOSEN_FOR = 3;   -- seconds: a game menu the player chose (choose) opens within this
-- seconds the focus stays in the world before a chosen chain ends: backing out of a menu (Esc), the game has no
-- menu with the focus for a frame before the one under it has it again (retail, 2026-12-13: configwi '' socialme)
M.FREE_FOR = 0.15;

---The game's own menu is about to open by the player's choice (a setting has XIHQ's window off: the auction
---counter, a shop, a trade): it and what opens from it aren't gaps.
function M.choose()
    if M.cur and not M.FREE[M.cur] then M.chosen = true; end
    M.chosenAt = M.now();   -- (also when an NPC's words close into the world before its menu opens)
end

---A gap: the hint, and (reports on, not offered before) a record captured and offered.
function M.gap(name)
    if M.seen[name] then return; end
    M.seen[name] = true;
    local rec = M.record(name);
    pcall(M.log, 'menugap: "%s" not covered (zone %d, last input %s)', name, rec.zone, rec.input);
    local offer = M.reporting() and not offered(name);
    if offer then
        markOffered(name);
        M.pending[#M.pending + 1] = rec;
        M.persist();
        M.capture(rec);
    end
    M.toast = { text = M.HINT, at = M.now(), rec = offer and rec or nil, pulse = true, menu = name };
end

---Each frame (after the windows are drawn).
function M.tick()
    local now = M.now();
    if not M.loaded then M.load(); end
    M.shotTick(now);
    local okA, on = pcall(M.active);
    if not (okA and on == true) then M.cur, M.fired, M.chosen = nil, false, false; return; end
    local okM, m = pcall(M.menu);
    if not okM or type(m) ~= 'string' then return; end
    if m ~= M.cur and M.MAPS[m] then M.chosenAt = now; end   -- (the game's map: chosen, as below)
    if m ~= M.cur then
        M.cur, M.curAt, M.fired = m, now, false;
        -- the game's main menu, or a game menu the player chose (choose): what's opened from it is the player's
        -- choice, until the focus is back in the world (and stays there: M.FREE_FOR)
        if M.FREE[m] then M.freeAt = now;
        elseif m == 'menuwind' or (M.chosenAt and now - M.chosenAt <= M.CHOSEN_FOR) then
            M.chosen, M.chosenAt = true, nil;   -- (taken: the chain lasts until the world)
        end
    end
    if M.chosen and M.FREE[m] and now - M.curAt >= M.FREE_FOR then M.chosen = false; end
    if M.fired or M.chosen or now - M.curAt < M.SETTLE then return; end
    M.fired = true;
    if not M.covered(m) then M.gap(m); end
end

-- ---------------------------------------------------------------- the screenshot

---True while a capture leaves XIHQ's chat, the hint and the report window out of the frame (or a Retake waits).
function M.hiding() return M.shooting ~= nil or M.retakeAt ~= nil; end

---Whether the screen is being captured: none of XIHQ is drawn (windows, settings, HUD, markers), so the picture
---is the game's menu, not a XIHQ window over it.
function M.capturing() return M.shooting ~= nil; end

---Whether a capture hides XIHQ this frame (for modules/ui/init and xihq.lua).
function M.capturingNow()
    local g = package.loaded['modules.ui.menugap'];
    return g ~= nil and g.capturing ~= nil and g.capturing() == true;
end

---Captures the screen for rec (after M.HIDE_FRAMES frames without XIHQ's chat and hint).
M.noShots = false;   -- /xihq menugap shots off: no captures this session (a full disk, a test)

function M.capture(rec)
    if M.noShots then rec.shotErr = 'screenshots off'; return; end
    M.shooting = { rec = rec, frames = M.HIDE_FRAMES, at = M.now() };
end

---Each frame: a Retake's time come; a capture's frames gone by: the screenshot asked for.
function M.shotTick(now)
    if M.retakeAt and now >= M.retakeAt then
        M.retakeAt = nil;
        if M.report then M.capture(M.report); end
    end
    local s = M.shooting;
    if not s then return; end
    if now - s.at > M.SHOT_GIVE_UP then M.shooting = nil; s.rec.shotErr = 'timed out'; return; end
    if s.asked then return; end
    s.frames = s.frames - 1;   -- (this frame drawn without them too: taken from it)
    if s.frames > 0 then return; end
    s.asked = true;
    local ok, started = pcall(M.take, nil, function (file, err)
        if M.shooting == s then M.shooting = nil; end
        if file then s.rec.shot, s.rec.shotErr, s.rec.include = file, nil, true; else s.rec.shotErr = err; end
        s.rec.version_shot = (s.rec.version_shot or 0) + 1;   -- (the window reloads its picture)
        if file then M.persist(); end
    end, M.SHOT_NAME);
    if not ok or not started then M.shooting = nil; s.rec.shotErr = 'busy'; end
end

---Retake: the report window steps aside, and after M.RETAKE_DELAY seconds the screen is captured again.
function M.retake()
    if not M.report then return; end
    M.retakeAt = M.now() + M.RETAKE_DELAY;
    pcall(M.log, 'menugap: retake in %d s', M.RETAKE_DELAY);
end

---Seconds left before a Retake's capture (nil: none waiting).
function M.retakeIn()
    if not M.retakeAt then return nil; end
    return math.max(0, M.retakeAt - M.now());
end

---The newest screenshots in Ashita\screenshots (file names, newest first; at most n).
function M.recent(n)
    local out = {};
    for _, f in pairs(M.listDir(M.shotDir())) do
        if type(f) == 'string' and f:lower():sub(-4) == '.png' then
            local stamp = f:match('(%d%d%d%d%.%d%d%.%d%d_%d%d%d%d%d%d)');
            if stamp then out[#out + 1] = { file = f, stamp = stamp .. (f:match('%-(%d+)%.png$') or '') }; end
        end
    end
    table.sort(out, function (a, b) return a.stamp > b.stamp; end);
    local names = {};
    for i = 1, math.min(n or M.RECENT, #out) do names[i] = out[i].file; end
    return names;
end

---A screenshot's time from its name ("..._2026.12.09_091551.png": 09:15:51).
function M.stampOf(name)
    local h, m, sec = name:match('_(%d%d)(%d%d)(%d%d)[%-%d]*%.png$');
    return h and ('%s:%s:%s'):format(h, m, sec) or name;
end

---Picks a screenshot from Ashita\screenshots for the report (its file name).
function M.pick(rec, name)
    rec.shot, rec.shotErr, rec.include = M.shotDir() .. name, nil, true;
    M.persist();
    rec.version_shot = (rec.version_shot or 0) + 1;
    pcall(M.log, 'menugap: picked %s', name);
end

---The folder with the file selected (Windows' Explorer); under Wine the folder, opened by the desktop's own.
function M.showFile(file)
    if not file then return false; end
    local dir = file:match('^(.*[\\/])') or M.shotDir();
    pcall(M.log, 'menugap: show file %s', file:match('[^\\/]+$') or file);
    if M.wine() then
        return M.shell('winebrowser.exe', '"' .. dir .. '"', function (ok)
            if not ok then M.shell(dir, nil, nil); end
        end);
    end
    return M.shell('explorer.exe', '/select,"' .. file .. '"', nil);
end

-- ---------------------------------------------------------------- reporting

---Opens the report window for rec (the oldest one waiting when not given). False when nothing waits.
function M.open(rec)
    rec = rec or M.pending[1];
    if not rec then return false; end
    M.report = rec;
    if M.toast and M.toast.rec then M.toast = nil; end   -- (its Report: this)
    M.markSeen({ rec });
    return true;
end

function M.close() M.report = nil; M.retakeAt = nil; end

local function drop(rec)
    for i, r in ipairs(M.pending) do if r == rec then table.remove(M.pending, i); break; end end
    M.persist();
end

---Delete: the record gone, and its capture with it (XIHQ's own xihq-menu file; a picked screenshot is kept).
function M.delete(rec)
    if not rec then return; end
    local f = rec.shot;
    drop(rec);
    if M.report == rec then M.close(); end
    local base = f and f:match('[^\\/]+$') or '';
    if base:sub(1, #M.SHOT_NAME + 1) == M.SHOT_NAME .. '_' then pcall(M.remove, f); end
    pcall(M.log, 'menugap: "%s" deleted', rec.menu);
end

---Report: the screenshot onto the clipboard, then GitHub's page, filled in, in the browser. The player submits.
function M.send(rec)
    rec = rec or M.report;
    if not rec then return false; end
    local note;
    if M.hasShot(rec) then
        local ok, why = M.copy(rec.shot);
        if ok then note = M.COPIED;
        else
            note = ("Couldn't copy the screenshot (%s). Drag it in: %s"):format(tostring(why or '?'),
                rec.shot:match('[^\\/]+$') or rec.shot);
            pcall(M.log, 'menugap: copy failed: %s', tostring(why));
        end
    end
    local url = M.issueUrl(rec);
    pcall(M.log, 'menugap: report "%s" (screenshot %s): opening the issue page', rec.menu,
        M.hasShot(rec) and (note == M.COPIED and 'copied' or 'not copied') or 'none');
    local okS = M.shell(url, nil, function (ok)
        if not ok then M.say("Couldn't open the browser."); end
    end);
    if not okS then M.say("Couldn't open the browser."); end
    if note then M.toast = { text = note, at = M.now() }; end
    rec.reported = true;
    drop(rec);
    if M.report == rec then M.close(); end
    return true;
end

---Not reported: dropped from the list (it was offered: not offered again).
function M.dismiss(rec)
    rec = rec or M.report;
    if rec then drop(rec); pcall(M.log, 'menugap: "%s" skipped', rec.menu); end
    M.close();
end

-- ---------------------------------------------------------------- the opt-in question

---Each frame: asked once, when free to (modules/ui/prompts 'menugap').
function M.askTick(free)
    if M.asking or not free then return; end
    local u = prefs();
    if not u or rawget(u, 'menu_report_asked') == true then return; end
    M.asking = {};
end

---The answer (yes: reports on). Closed without one: no.
function M.answer(yes)
    local u = prefs();
    M.asking = nil;
    if not u then return; end
    u.menu_report = yes == true;
    u.menu_report_asked = true;
    pcall(M.save);
end

-- ---------------------------------------------------------------- the hint

---Where the hint sits: its middle at this fraction of the screen's height (centre, just above the middle: where
---XIV's centre-screen notices sit), kept below the target bar (HINT_TOP) and above the chat (HINT_BOTTOM).
M.HINT_Y, M.HINT_TOP, M.HINT_BOTTOM = 0.42, 0.16, 0.68;
M.LINGER = 8;   -- seconds the hint stays once its menu is shut (a hover holds it)

---The hint's opacity now, or nil once it's gone. An uncovered menu's hint stays while that menu (or one opened
---from it) has the focus, then M.LINGER seconds; the pointer on it holds it. Other notes (screenshot copied, a
---Retake's count): M.TOAST_FOR seconds. Fades in (0.25 s) and out (0.5 s).
function M.toastAlpha(t, now)
    local fadeIn = math.min(1, (now - t.at) / 0.25);
    if not t.menu then
        local age = now - t.at;
        if age > M.TOAST_FOR then return nil; end
        return math.max(0.01, math.min(fadeIn, (M.TOAST_FOR - age) / 0.5));
    end
    if t.hover then t.heldAt = now; end
    if (M.cur ~= nil and not M.FREE[M.cur]) or t.hover then return math.max(0.01, fadeIn); end
    -- since the focus was back in the world, or the pointer left it (the later)
    local left = now - math.max(M.freeAt or t.at, t.heldAt or t.at);
    if left > M.LINGER then return nil; end
    return math.max(0.01, math.min(fadeIn, (M.LINGER - left) / 0.5));
end
M.PULSE_FOR = 1.6;   -- seconds: its frame glows twice as it first shows (an uncovered menu's hint only)

---Draws the hint: an XI:HQ panel, centre-top under the target bar (fades in; an uncovered menu's glows twice), with
---an icon, the text and Report. Never takes the focus.
local function drawToast()
    local t = M.toast;
    local wait = M.retakeIn();
    if wait and not M.shooting then t = { text = ('Capturing in %d...'):format(math.ceil(wait)), at = M.now() }; end
    if not t or M.shooting then return; end
    local age = M.now() - t.at;
    local a = M.toastAlpha(t, M.now());
    if not a then if M.toast == t then M.toast = nil; end return; end
    local imgui = require('imgui');
    local theme, W = require('modules.ui.theme'), require('modules.ui.widgets');
    local io = imgui.GetIO();
    local ds = io and io.DisplaySize;   -- (an ImVec2: .x, .y)
    local dw, dh = ds and tonumber(ds.x), ds and tonumber(ds.y);
    if not dw or dw <= 0 then return; end
    local s = theme.s or 1;
    local label;
    if t.rec and not t.rec.reported then
        local key = M.padKey and M.padKey();   -- (controller mode: the button that opens it)
        label = key and key ~= '' and ('Report (' .. key .. ')') or 'Report';
    end
    local pad, icon, gap = 16 * s, 24 * s, 12 * s;
    local tw, th = W.measure(t.text, 16);
    local bw, bh = label and (W.measure(label, 14) + 32 * s) or 0, 30 * s;
    local cs = t.menu and 18 * s or 0;   -- the close cross (the uncovered menu's hint)
    local w = pad + icon + gap + tw + (label and (gap * 1.5 + bw) or 0) + (cs > 0 and (gap + cs) or 0) + pad;
    local h = math.max(icon, th, label and bh or 0) + pad * 1.25;
    local y0 = dh * M.HINT_Y - h / 2;
    y0 = math.max(dh * M.HINT_TOP, math.min(y0, dh * M.HINT_BOTTOM - h));
    local x0 = math.floor(dw / 2 - w / 2);
    y0 = math.floor(y0);
    imgui.SetNextWindowPos({ x0, y0 }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ w, h }, ImGuiCond_Always);
    local flags = bit.bor(ImGuiWindowFlags_NoDecoration or 0, ImGuiWindowFlags_NoSavedSettings or 0,
        ImGuiWindowFlags_NoFocusOnAppearing or 0, ImGuiWindowFlags_NoNav or 0, ImGuiWindowFlags_NoMove or 0,
        ImGuiWindowFlags_NoBackground or 0, ImGuiWindowFlags_NoScrollbar or 0);
    theme.pushAlpha(a);   -- (theme: its colours packed at this strength too)
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 });
    local ok, err = pcall(function ()
        if imgui.Begin('###xihq_menugap_hint', { true }, flags) then
            local dl = imgui.GetWindowDrawList();
            theme.panel(dl, x0, y0, x0 + w, y0 + h);
            if t.pulse and age < M.PULSE_FOR then   -- the attention cue: its frame glows, twice
                local g = 0.5 - 0.5 * math.cos(age / (M.PULSE_FOR / 2) * 2 * math.pi);
                dl:AddRect({ x0 - 1 * s, y0 - 1 * s }, { x0 + w + 1 * s, y0 + h + 1 * s },
                    theme.u32(theme.C.accent, 0.9 * g), 7 * s, 0, 2.5 * s);
            end
            -- the icon: a gold "!" in a ring
            local cx, cy, r = x0 + pad + icon / 2, y0 + h / 2, icon / 2;
            dl:AddCircleFilled({ cx, cy }, r, theme.u32({ 0.12, 0.10, 0.06 }, 0.95), 24);
            dl:AddCircle({ cx, cy }, r, theme.u32(theme.C.accent), 24, 1.5 * s);
            local _, eh = W.measure('!', 16, true);
            W.textCentre(dl, cx, cy - eh / 2, '!', theme.C.accent, 16, true);
            W.text(dl, x0 + pad + icon + gap, y0 + (h - th) / 2, t.text, theme.C.text, 16);
            local right = x0 + w - pad;
            if cs > 0 then   -- the cross: the hint gone (the report, if offered, still waits: /xihq report)
                local cx, cy = right - cs, y0 + (h - cs) / 2;
                imgui.SetCursorScreenPos({ cx, cy });
                imgui.InvisibleButton('##xihq_menugap_close', { cs, cs });
                local over = imgui.IsItemHovered();
                theme.closeButton(dl, cx, cy, cx + cs, cy + cs, over);
                if imgui.IsItemClicked(0) then M.toast = nil; end
                right = cx - gap;
            end
            if label then
                imgui.SetCursorScreenPos({ right - bw, y0 + (h - bh) / 2 });
                if W.button('##xihq_menugap_report', label, bw, bh) then M.toast = nil; M.open(t.rec); end
            end
            t.hover = imgui.IsWindowHovered();   -- (the pointer on it holds it)
        end
        imgui.End();
    end);
    imgui.PopStyleVar(1);
    theme.popAlpha();
    if not ok then error(err, 0); end
end

---The pad's "To the open windows" while the hint offers Report: the report window (true), else nil.
function M.padReport()
    local t = M.toast;
    if not (t and t.rec and not t.rec.reported) or not M.toastAlpha(t, M.now()) then return nil; end
    M.toast = nil;
    return M.open(t.rec);
end

function M.drawToast()
    local ok, err = pcall(drawToast);
    if not ok and err ~= M.toastErr then M.toastErr = err; pcall(M.log, 'menugap: the hint: %s', tostring(err)); end
end

-- ---------------------------------------------------------------- /xihq menugap, /xihq report

function M.command(args)
    local sub = (args[3] or ''):lower();
    if args[2]:lower() == 'report' then
        M.openReporter();
        return;
    end
    if sub == 'shots' and (args[4] == 'on' or args[4] == 'off') then   -- captures this session
        M.noShots = args[4] == 'off';
        M.say(M.noShots and (M.TITLE .. ': no screenshots this session.') or (M.TITLE .. ': screenshots on.'));
        return;
    end
    if sub == 'url' then   -- the oldest report's issue page, to the debug log (nothing opened)
        local rec = M.report or M.pending[1];
        if not rec then M.say('No unsupported menus to report.'); return; end
        pcall(M.log, 'menugap: issue page for "%s": %s', rec.menu, M.issueUrl(rec));
        M.say('Issue page written to the debug log.');
        return;
    end
    if sub == 'test' and args[4] then
        M.test[args[4]] = true;
        M.seen[args[4]] = nil;
        local u = prefs();   -- offered again (a test)
        local t = u and rawget(u, 'menu_offered');
        if type(t) == 'table' and rawget(t, args[4]) then t[args[4]] = nil; pcall(M.save); end
        M.say(('Menu "%s" counted as unsupported this session.'):format(args[4]));
        return;
    end
    M.say(('%s: hint on; reports %s; %d to report.'):format(M.TITLE, M.reporting() and 'on' or 'off', #M.pending));
end

---Another character's settings: asked there if never answered; the session's lists kept.
function M.reset()
    M.asking, M.report, M.retakeAt, M.toast = nil, nil, nil, nil;
    M.pending, M.loaded, M.listWanted = {}, false, false;   -- (another character: its own, read in)
end

return M;
