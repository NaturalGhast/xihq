--[[
* XIHQ - the settings' Import from FFXIV button. It runs the importer, tools\xihq-xivimport.exe in XIHQ's
* add-on folder, hidden and in the background, so the game keeps going, and follows it by the small status
* file it writes (Ashita\config\addons\xihq\xiv-import.txt): a state, the time, and what it is doing. When
* it is done the look is loaded again (theme.init), no reload needed.
*
* The program itself finds FFXIV (or is given the FFXIV folder setting), with no PowerShell, so the button
* works under Wine or Proton too. It copies FFXIV's interface textures and typefaces from your own FFXIV
* client into Ashita\config\addons\xihq\xiv. Nothing from FFXIV is part of XIHQ.
--]]

local M = {
    STALE = 15 * 60,   -- a run that has said nothing this long has stopped (the game closed, the PC slept)
    POLL  = 0.5,       -- seconds between reads of the status file
    job   = nil,       -- the run started from here: { started = time }
    applied = nil,     -- the time of the last finished import whose look is loaded
};

local function noSlash(p) return (tostring(p or ''):gsub('[\\/]+$', '')); end

function M.root() return AshitaCore:GetInstallPath(); end
function M.program() return M.root() .. 'addons\\xihq\\tools\\xihq-xivimport.exe'; end
function M.output() return M.root() .. 'config\\addons\\xihq\\xiv'; end
function M.statusFile() return M.root() .. 'config\\addons\\xihq\\xiv-import.txt'; end

-- stand-ins for the tests
M.exists = function (path) return ashita.fs.exists(path); end
M.now    = function () return os.time(); end
M.tick   = function () return os.clock(); end
-- a finished import's look is loaded again only out of a fight or a cutscene (the reload can hitch a frame)
M.hold   = function ()
    local ok, r = pcall(function () return require('lib.update').busy(); end);
    return ok and r == true;
end
M.onDone = function ()
    require('modules.ui.theme').init();
    pcall(function () require('modules.ui.cursor').reload(); end);   -- XIV's cursors, read again
end

---Starts a program hidden, without waiting for it, nor for Windows to start it (lib/update's spawn: an
---antivirus checking it could hold the game). Returns true, or false and why.
M.launched = {};
function M.launch(file, params)
    local h, why = require('lib.update').spawn(file, params or '');
    if not h then return false, why; end
    M.launched[#M.launched + 1] = h;
    return true;
end

-- programs started here that have ended are let go; one Windows wouldn't start is kept as M.launchError
local function reap()
    if #M.launched == 0 then return; end
    local up = require('lib.update');
    for i = #M.launched, 1, -1 do
        local h = M.launched[i];
        local code = up.poll(h);
        if code ~= nil then
            if code == up.NOT_STARTED then M.launchError = "Windows wouldn't start the importer (antivirus?)."; end
            pcall(up.close, h);
            table.remove(M.launched, i);
        end
    end
end

---The status file's text as { state = 'running' | 'done' | 'failed', at = unix time, message = text }.
function M.parse(text)
    if type(text) ~= 'string' or text == '' then return nil; end
    text = text:gsub('^\239\187\191', ''):gsub('\r', '');
    local state, at, msg = text:match('^(%a+)\n(%d*)\n?(.*)$');
    if not state then return nil; end
    return { state = state, at = tonumber(at) or 0, message = (msg:gsub('%s+$', '')) };
end

M.readFile = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local t = f:read('*a');
    f:close();
    return t;
end

local last, lastAt;
local function read()
    local t = M.tick();
    if lastAt and t >= lastAt and t - lastAt < M.POLL then return last; end
    lastAt = t;
    last = M.parse(M.readFile(M.statusFile()));
    return last;
end

---A folder typed in the settings, made safe to pass on: no quotes, no trailing backslash.
function M.cleanDir(dir)
    dir = tostring(dir or ''):gsub('"', ''):gsub('^%s+', ''):gsub('%s+$', '');
    return noSlash(dir);
end

---How the import stands: { state, message } (state: 'none', 'running', 'done', 'failed'). Loads the new
---look once a run finishes (one started here, or the importer run by hand while the game is up).
function M.status()
    pcall(reap);
    local st, now = read(), M.now();
    local job = M.job;
    if job and M.launchError then return { state = 'failed', message = M.launchError }; end
    if M.applied == nil then
        -- what was there when XIHQ loaded is already loaded
        M.applied = (st and st.state == 'done') and st.at or 0;
        M.since = now;
    end
    if job and (not st or st.at < job.started - 2) then
        if now - job.started > 60 then
            return { state = 'failed', message = "The importer didn't start (it gave no sign of it)." };
        end
        return { state = 'running', message = 'Starting...' };
    end
    if not st then return { state = 'none', message = '' }; end
    if st.state == 'running' and now - st.at > M.STALE then
        return { state = 'failed', message = 'The import stopped. Try again.' };
    end
    if st.state == 'done' and st.at > M.applied and not M.hold() then
        M.applied = st.at;
        pcall(M.onDone);
    end
    if not job and st.state ~= 'running' and st.at < M.since then
        -- a run from before XIHQ loaded: nothing to say about it
        return { state = 'none', message = '' };
    end
    return st;
end

---Whether a run is going.
function M.running() return M.status().state == 'running'; end

---Starts the import. gameDir: the folder FFXIV is in (or its game folder), or '' to let the importer find it.
---Returns true, or false and why.
function M.start(gameDir)
    if M.running() then return false, 'An import is already running.'; end
    local program = M.program();
    if not M.exists(program) then return false, 'missing'; end
    local dir = M.cleanDir(gameDir);
    local params = ('--status "%s" "%s" "%s"'):format(M.statusFile(), dir ~= '' and dir or 'auto', M.output());
    M.launchError = nil;
    local ok, err = M.launch(program, params);
    if not ok then return false, err; end
    M.job, lastAt = { started = M.now() }, nil;
    return true;
end

M.MISSING = "The importer is missing: reinstall XIHQ from a release zip.";

---What the settings show: the button's text, whether it can be pressed, and a line under it
---({ text, kind }: kind 'dim', 'good' or 'bad'; nil: nothing to say).
function M.view(imported)
    if not M.exists(M.program()) then
        return imported and 'Re-import' or 'Import from XIV', false, { M.MISSING, 'bad' };
    end
    local st = M.status();
    if st.state == 'running' then
        return 'Importing...', false, { 'Importing: ' .. (st.message ~= '' and st.message or '...'), 'dim' };
    end
    local label = imported and 'Re-import' or 'Import from XIV';
    if st.state == 'failed' then return label, true, { st.message ~= '' and st.message or 'The import failed.', 'bad' }; end
    if st.state == 'done' then return label, true, { 'Imported. ' .. st.message, 'good' }; end
    if M.lastError then return label, true, { M.lastError, 'bad' }; end
    return label, true, nil;
end

---The button pressed: starts a run (an error to show goes to M.lastError).
function M.press(gameDir)
    local ok, err = M.start(gameDir);
    M.lastError = nil;
    if not ok then M.lastError = err == 'missing' and M.MISSING or ('The import could not start: ' .. tostring(err)); end
    return ok;
end

return M;
