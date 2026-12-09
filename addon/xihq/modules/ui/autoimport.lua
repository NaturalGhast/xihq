--[[
* XIHQ - an XIV look imported by an older importer is imported again by itself. The importer stamps what its
* output holds (xiv\import.lua: version = its FORMAT); an import with an older stamp, or none (0, every import
* before the stamps), lacks parts XIHQ now draws with (0.9.3: the gamepad art). Once in the world and no
* first-load prompt up (modules/ui/prompts), the settings' import runs (modules/ui/xivimport: hidden, in the
* background, the XIV folder from the settings or found again, all themes as ever); when it's done the look is
* loaded again in place and one line says so.
*
* If it can't (XIV not found, the importer missing or stopped), the old import stays, one line says to
* re-import, and it isn't tried again on every load: only once the stamp wanted or the importer changes
* (config\addons\xihq\xiv-autoimport-failed holds which it was).
*
* What the updater taught: the importer is started off the game's thread (xivimport.launch: lib/update's
* spawn, lib/offthread), so an antivirus scanning a new exe can't freeze the game; nothing waits on it in a
* frame (its status file is read, and a run that never starts, or goes quiet, counts as failed); it builds
* beside the import and swaps it in only when complete (the importer's swap.rs); it neither starts nor
* reloads the look in a fight or a cutscene, nor between zones; and never two at once.
--]]

local imp = require('modules.ui.xivimport');

local M = {
    -- What the import must hold: the importer's FORMAT (tools/xivimport/src/main.rs). Bump both together
    -- whenever the importer gains parts XIHQ draws with, so an older import is re-imported by itself.
    -- 1: the gamepad art (0.9.3).
    -- 2: the element icons (0.9.5).
    FORMAT = 2,
    state  = nil,   -- nil (not looked yet), 'running', 'done'
};

M.UPDATED  = 'XIV look updated.';
M.OUTDATED = 'XIV look out of date: Re-import in XIHQ Configuration.';

local S;
local say = function () end;

-- Seams (tests replace them).
M.root      = function () return AshitaCore:GetInstallPath(); end
M.imported  = function () return require('modules.ui.theme').imported == true; end
M.readStamp = function (path)
    local ok, t = pcall(dofile, path);
    return ok and type(t) == 'table' and tonumber(t.version) or 0;
end
M.size      = function (path)   -- the importer's size: a new one is tried again after a failure
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local n = f:seek('end');
    f:close();
    return n;
end
M.readFile  = function (path) return imp.readFile(path); end
M.writeFile = function (path, text)
    local f = io.open(path, 'w');
    if not f then return false; end
    f:write(text);
    f:close();
    return true;
end
M.start     = function (dir) return imp.start(dir); end
M.status    = function () return imp.status(); end
M.running   = function () return imp.running(); end
M.busy      = function () return imp.hold(); end   -- in a fight or a cutscene
M.log       = function (fmt, ...) pcall(function (...) require('lib.debug').log(fmt, ...); end, ...); end

function M.stampFile() return imp.output() .. '\\import.lua'; end
function M.failedFile() return M.root() .. 'config\\addons\\xihq\\xiv-autoimport-failed'; end

---Which try this is: the stamp wanted and the importer (by its size). A failure is kept against it.
function M.key()
    return ('%d:%s'):format(M.FORMAT, tostring(M.size(imp.program()) or 0));
end

---What to do (no side effects): 'none' (nothing imported: the welcome offers it), 'current', 'quiet' (it
---failed before for this stamp and importer), 'fail' (no importer), 'wait' (an import is running), 'run'.
---t: { imported, stamp, format, exe, key, failedKey, running }
function M.decide(t)
    if not t.imported then return 'none'; end
    if (tonumber(t.stamp) or 0) >= t.format then return 'current'; end
    if t.failedKey ~= nil and t.failedKey == t.key then return 'quiet'; end
    if not t.exe then return 'fail'; end
    if t.running then return 'wait'; end
    return 'run';
end

function M.init(settings, sayFn)
    S, say = settings, sayFn or say;
    M.state = nil;
end

function M.settingsChanged(s) S = s; end

local function fail(why)
    M.log('autoimport: the re-import failed (%s); the old import stays', tostring(why));
    M.writeFile(M.failedFile(), M.key());
    say(M.OUTDATED);
    M.state = 'done';
end

---Each frame. active: in the world with no first-load prompt up (a run, once started, is followed anyway).
function M.tick(active)
    if M.state == 'done' then return; end
    if M.state == 'running' then
        local st = M.status();
        if st.state == 'done' then
            if M.busy() then return; end   -- (the look is loaded again once out of it; said then)
            M.writeFile(M.failedFile(), '');
            say(M.UPDATED);
            M.state = 'done';
        elseif st.state == 'failed' then
            fail(st.message);
        end
        return;
    end
    if not active or M.busy() then return; end
    local key = M.key();
    local failed = M.readFile(M.failedFile());
    local d = M.decide({
        imported = M.imported(), stamp = M.readStamp(M.stampFile()), format = M.FORMAT,
        exe = M.size(imp.program()) ~= nil, key = key,
        failedKey = (failed and failed ~= '') and (failed:gsub('%s+$', '')) or nil, running = M.running(),
    });
    if d == 'wait' then return; end
    if d == 'fail' then fail('the importer is missing'); return; end
    if d ~= 'run' then M.state = 'done'; return; end
    local u = S and rawget(S, 'ui');
    local ok, err = M.start(u and rawget(u, 'xiv_dir') or '');
    if not ok then fail(err); return; end
    M.log('autoimport: the XIV look is older than this XIHQ (%d): importing again', M.FORMAT);
    M.state = 'running';
end

return M;
