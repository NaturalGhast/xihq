--[[
* XIHQ - the welcome, once per install: the first time XIHQ's windows are up, it looks for XIV on this PC
* (the importer's --detect, run hidden in the background like the import; nothing copied) and asks:
* "Import XIV look" (the settings' import, modules/ui/xivimport) or "Not now", and the theme to start with.
* Either answer is kept (a marker file, config\addons\xihq\welcome-done), so it never asks again; the
* settings keep the Import button and the theme picker. The theme is a character setting (ui.xiv_theme),
* like the rest: it is set for the character playing.
*
* Not asked when the XIV look is imported already (XIHQ has been set up). It waits its turn behind the
* other first-load prompts (modules/ui/prompts).
*
* "Import XIV look" starts the import at once and the prompt stays up with its progress (Hide: it goes on
* out of sight). It is followed each frame from here, so the look is loaded the moment it's done (out of a
* fight), and one chat line says how it went. A failure shows why, with Try again.
--]]

local imp = require('modules.ui.xivimport');

local M = {
    POLL    = 0.5,   -- seconds between reads of the detect file
    WAIT    = 20,    -- seconds the detect may take before XIV counts as not found
    state   = nil,   -- nil (not looked yet), 'detecting', 'asking', 'done'
    found   = nil,   -- XIV's game folder, when found
    asking  = nil,   -- set while the prompt is up: { found = folder or nil }
    importing = nil, -- the import chosen here: { message, frac = 0..1 or nil, failed = why or nil, hidden }
};

M.IMPORTED = 'XIV look imported.';
M.NOT_IMPORTED = 'XIV look not imported: ';
M.STARTING = 'Starting...';
M.HELD = 'Imported. It loads after the fight.';

local S, save = nil, function () end;

-- Seams (tests replace them).
M.root      = function () return AshitaCore:GetInstallPath(); end
M.exists    = function (path) return ashita.fs.exists(path); end
M.now       = function () return os.clock(); end
M.time      = function () return os.time(); end
M.launch    = function (file, params) return imp.launch(file, params); end
M.readFile  = function (path) return imp.readFile(path); end
M.writeFile = function (path, text)
    local f = io.open(path, 'w');
    if not f then return false; end
    f:write(text);
    f:close();
    return true;
end
M.imported  = function () return require('modules.ui.theme').imported == true; end
M.startImport = function (dir) return imp.press(dir); end
M.importError = function () return imp.lastError; end
M.importStatus = function () return imp.status(); end
M.held      = function () return imp.hold(); end   -- in a fight or a cutscene: the look loads after
M.say       = function (msg)
    pcall(function () print(require('chat').header('XIHQ'):append(require('chat').message(msg))); end);
end
M.log       = function (fmt, ...) pcall(function (...) require('lib.debug').log(fmt, ...); end, ...); end

function M.marker() return M.root() .. 'config\\addons\\xihq\\welcome-done'; end
function M.detectFile() return M.root() .. 'config\\addons\\xihq\\xiv-detect.txt'; end

---The detect file's text as { state = 'found' | 'missing', at = unix time, path = folder or nil }, or nil.
function M.parse(text)
    local st = imp.parse(text);
    if not st or (st.state ~= 'found' and st.state ~= 'missing') then return nil; end
    return { state = st.state, at = st.at, path = st.state == 'found' and st.message ~= '' and st.message or nil };
end

function M.init(s, saveFn)
    S, save = s, saveFn or save;
    M.state, M.found, M.asking, M.importing = nil, nil, nil, nil;
    M.startedAt, M.startedTime, M.lastPoll = nil, nil, nil;
    if M.exists(M.marker()) then M.state = 'done'; end
end

---Another character's settings (the theme is a character setting).
function M.settingsChanged(s) S = s; end

local function ask()
    M.state = 'asking';
    M.asking = { found = M.found };
end

---Whether the prompt is up: asking, or the import chosen here going (not hidden) or failed.
function M.up()
    return M.asking ~= nil or (M.importing ~= nil and not M.importing.hidden);
end

local function finish(line)
    M.importing, M.state = nil, 'done';
    if line then M.say(line); end
end

---Starts the import chosen here (again, from Try again). Shown at once: running, or why it couldn't start.
function M.beginImport()
    local u = S and rawget(S, 'ui');
    local ok = M.startImport(u and rawget(u, 'xiv_dir') or '');
    M.state = 'importing';
    if ok then
        M.importing = { message = M.STARTING };
        M.log('welcome: the XIV import started');
    else
        local why = M.importError() or 'The import could not start.';
        M.importing = { failed = why };
        M.log('welcome: the XIV import could not start: %s', tostring(why));
    end
end

-- the import chosen here, each frame (out of sight too): its progress, the look loaded when done
local function follow()
    local q = M.importing;
    if not q or q.failed then return; end
    local ok, st = pcall(M.importStatus);
    if not ok or type(st) ~= 'table' then return; end
    if st.state == 'done' then
        if M.held() then q.message, q.frac = M.HELD, 1; return; end
        M.log('welcome: the XIV import is done: %s', tostring(st.message));
        finish(M.IMPORTED);
    elseif st.state == 'failed' then
        local why = st.message ~= '' and st.message or 'The import failed.';
        M.log('welcome: the XIV import failed: %s', why);
        if q.hidden then finish(M.NOT_IMPORTED .. why); else q.failed = why; end
    else
        q.message = st.message ~= '' and st.message or M.STARTING;
        local i, n = tostring(q.message):match('(%d+) of (%d+)');
        q.frac = i and tonumber(n) > 0 and math.min(1, tonumber(i) / tonumber(n)) or q.frac;
    end
end

---The prompt closed while importing (Hide, its X, Esc): the import goes on out of sight; a failure shown: done.
function M.hide()
    local q = M.importing;
    if not q then return; end
    if q.failed then finish(nil); else q.hidden = true; end
end

---Each frame. active: XIHQ's windows are up, in game, and no prompt ahead of this one is up.
function M.tick(active)
    if M.state == 'importing' then follow(); return; end
    if M.state == 'done' or M.state == 'asking' then return; end
    if not active then return; end
    if M.state == nil then
        if M.imported() and not M.forced then   -- set up already: nothing to welcome, and never again
            M.state = 'done';
            M.writeFile(M.marker(), 'imported\n');
            return;
        end
        M.state, M.startedAt, M.startedTime = 'detecting', M.now(), M.time();
        local program = imp.program();
        local ok = M.exists(program)
            and M.launch(program, ('--status "%s" --detect'):format(M.detectFile()));
        if not ok then ask(); end   -- no importer: the theme alone
        return;
    end
    -- detecting: the importer's answer, read every POLL seconds
    local now = M.now();
    if M.lastPoll and now - M.lastPoll < M.POLL then return; end
    M.lastPoll = now;
    local st = M.parse(M.readFile(M.detectFile()));
    if st and st.at >= M.startedTime - 2 then
        M.found = st.path;
        ask();
    elseif now - M.startedAt > M.WAIT then
        ask();
    end
end

---Puts a theme on now (settings.ui.xiv_theme, this character's) and saves it.
function M.chooseTheme(id)
    local u = S and rawget(S, 'ui');
    if not u or type(id) ~= 'string' then return false; end
    u.xiv_theme = id;
    pcall(function () require('modules.ui.themes').sync(u); end);
    save();
    return true;
end

---The answer. import: run the import now (XIV was found). themeId: a theme to put on too (nil: as it is).
function M.answer(import, themeId)
    M.asking, M.state = nil, 'done';
    M.writeFile(M.marker(), (import and 'import' or 'not now') .. '\n');
    if themeId then M.chooseTheme(themeId); end
    if import then M.beginImport(); end
end

---The themes to choose from: XIHQ's built-ins ({ id, name }), in their order.
function M.themes()
    local out = {};
    for _, b in ipairs(require('modules.ui.themes').BUILTIN) do out[#out + 1] = { id = b.id, name = b.name }; end
    return out;
end

---The theme chosen now (settings.ui.xiv_theme), for the prompt to start on.
function M.currentTheme()
    local u = S and rawget(S, 'ui');
    local id = u and rawget(u, 'xiv_theme');
    return type(id) == 'string' and not id:find('^user:') and id or 'dark';
end

---/xihq welcome reset: forget the answer, so the welcome comes again (to test first load). Returns true.
function M.reset()
    os.remove(M.marker());
    M.state, M.found, M.asking, M.importing, M.forced = nil, nil, nil, nil, true;   -- asked even with the look imported
    return true;
end

return M;
