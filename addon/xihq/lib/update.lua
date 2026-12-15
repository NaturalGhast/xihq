--[[
* XIHQ - updates from GitHub's releases of NaturalGhast/xihq.
*
* Nothing here touches the network itself, or waits, not even for Windows to start the program (lib/offthread:
* an antivirus checking it can take minutes). The importer program XIHQ ships
* (tools\xihq-xivimport.exe --update, tools/xivimport/src/update.rs) does the HTTPS, the checksum and the unzip,
* hidden, as its own process; this only starts it and looks at it (and its status file) a few times a second.
* So a slow or missing network never holds up a frame, on Windows or under Wine/Proton.
*
*   check: once a day at most, a while after load (off: updates.check). GitHub's release list; the newest
*          release above addon.version with both xihq-<ver>.zip and its .sha256 (pre-releases: updates.prerelease).
*          One chat line when one is out, and a mark in the settings.
*   install (/xihq update, the settings' button, or by itself with updates.auto): the zip downloaded, its
*          SHA-256 checked against the .sha256, unpacked to Ashita\addons\xihq-update\staging. Once the program
*          has exited, the add-on folder's files are moved into a backup and the new ones moved in (renames,
*          one frame), then /addon reload xihq. Any move that fails puts everything back.
*   rollback (/xihq update rollback): the backup swapped back in the same way. Works in safe mode too.
*
* Ashita\config\addons\xihq (settings, imports) is never touched. The update's own files live in
* Ashita\addons\xihq-update (beside the add-on, on the same drive, so the moves are renames).
--]]

local M = {
    REPO     = 'NaturalGhast/xihq',
    DAY      = 24 * 60 * 60,
    DELAY    = 20,      -- seconds after load before the daily check
    POLL     = 0.25,    -- seconds between looks at a running program
    LIMIT    = { check = 60, fetch = 300, start = 30 },   -- seconds a run (or Windows starting it) may take
    REQUIRED = { 'xihq.lua', 'tools/xihq-xivimport.exe' },
    job      = nil,     -- the program running: { kind, proc, started, manual, rel, install }
    ready    = nil,     -- an update unpacked and checked, waiting to go in (auto: until you're not busy)
    available = nil,    -- the newest release found: { version, tag, zip, sha, prerelease, name }
    lastError = nil,
    current  = '0.0.0',
};

-- ---------------------------------------------------------------- versions

---'v0.9.1-beta.2' -> { 0, 9, 1, pre = { 'beta', 2 } } (nil: not a version).
function M.parseVersion(v)
    if type(v) ~= 'string' then return nil; end
    v = v:gsub('^%s+', ''):gsub('%s+$', ''):gsub('^[vV]', '');
    local core, pre = v:match('^([%d%.]+)%-?([%w%.%-]*)');
    if not core or core == '' or core:find('%.%.') or core:find('^%.') or core:find('%.$') then return nil; end
    local out = {};
    for n in core:gmatch('%d+') do out[#out + 1] = tonumber(n); end
    if pre and pre ~= '' then
        out.pre = {};
        for id in pre:gsub('%+.*$', ''):gmatch('[^%.]+') do out.pre[#out.pre + 1] = tonumber(id) or id; end
        if #out.pre == 0 then out.pre = nil; end
    end
    return out;
end

----1, 0 or 1: a below, equal to or above b (semantic versioning; a pre-release is below its release).
---Something that isn't a version is below everything.
function M.compare(a, b)
    local x, y = M.parseVersion(a), M.parseVersion(b);
    if not x or not y then
        if x then return 1; elseif y then return -1; end
        return 0;
    end
    for i = 1, math.max(#x, #y) do
        local p, q = x[i] or 0, y[i] or 0;
        if p ~= q then return p < q and -1 or 1; end
    end
    if not x.pre and not y.pre then return 0; end
    if not x.pre then return 1; end
    if not y.pre then return -1; end
    for i = 1, math.max(#x.pre, #y.pre) do
        local p, q = x.pre[i], y.pre[i];
        if p == nil then return -1; end
        if q == nil then return 1; end
        if p ~= q then
            local pn, qn = type(p) == 'number', type(q) == 'number';
            if pn and qn then return p < q and -1 or 1; end
            if pn ~= qn then return pn and -1 or 1; end   -- numbers sort before words
            return tostring(p) < tostring(q) and -1 or 1;
        end
    end
    return 0;
end

-- ---------------------------------------------------------------- picking a release

local DOWNLOAD = 'https://github.com/%s/releases/download/';

local function assetUrl(rel, name, repo)
    for _, a in ipairs(type(rel.assets) == 'table' and rel.assets or {}) do
        if type(a) == 'table' and a.name == name and type(a.browser_download_url) == 'string' then
            local u = a.browser_download_url;
            -- only this repository's release files, and nothing that could break out of the program's arguments
            if u:sub(1, #DOWNLOAD:format(repo)) == DOWNLOAD:format(repo) and not u:find('[%s"]') then return u; end
        end
    end
    return nil;
end

---The newest release above current in GitHub's release list (decoded JSON), or nil.
---Drafts never; pre-releases only with includePre; it must have xihq-<ver>.zip and xihq-<ver>.zip.sha256.
function M.pick(releases, current, includePre, repo)
    repo = repo or M.REPO;
    local best;
    if type(releases) ~= 'table' then return nil; end
    for _, r in ipairs(releases) do
        if type(r) == 'table' and r.draft ~= true and (includePre or r.prerelease ~= true)
            and type(r.tag_name) == 'string' then
            local ver = r.tag_name:gsub('^[vV]', '');
            if M.parseVersion(ver) and M.compare(ver, current) > 0 and (not best or M.compare(ver, best.version) > 0) then
                local zip = assetUrl(r, ('xihq-%s.zip'):format(ver), repo);
                local sha = assetUrl(r, ('xihq-%s.zip.sha256'):format(ver), repo);
                if zip and sha then
                    best = { version = ver, tag = r.tag_name, zip = zip, sha = sha, prerelease = r.prerelease == true,
                        name = type(r.name) == 'string' and r.name or r.tag_name };
                end
            end
        end
    end
    return best;
end

-- ---------------------------------------------------------------- checks on what was downloaded

---The hash in a .sha256 file ('<64 hex>  <name>'), lower case, or nil.
function M.parseSha(text)
    if type(text) ~= 'string' then return nil; end
    local h = text:gsub('^\239\187\191', ''):match('^%s*(%x+)');
    if not h or #h ~= 64 then return nil; end
    return h:lower();
end

---Whether the program's hash of the zip (got) is the one its .sha256 file gives.
function M.hashOk(shaText, got)
    local want = M.parseSha(shaText);
    return want ~= nil and type(got) == 'string' and want == got:lower():match('^%s*(%x+)');
end

---A list file (one relative path a line, forward slashes) as a table, or nil.
function M.parseList(text)
    if type(text) ~= 'string' then return nil; end
    local out = {};
    for line in text:gmatch('[^\r\n]+') do
        line = line:gsub('\\', '/');
        if line ~= '' and not line:find('%.%.') and not line:find('^/') and not line:find(':') then out[#out + 1] = line; end
    end
    return out;
end

---Whether the unpacked files are a whole XIHQ of the expected version. Returns true, or false and why.
function M.checkStaged(files, versionText, want)
    if type(files) ~= 'table' or #files == 0 then return false, 'the zip is empty'; end
    local have = {};
    for _, f in ipairs(files) do have[f:lower()] = true; end
    for _, need in ipairs(M.REQUIRED) do
        if not have[need:lower()] then return false, 'the zip has no ' .. need; end
    end
    local v = type(versionText) == 'string' and versionText:match("addon%.version%s*=%s*['\"]([^'\"]+)['\"]");
    if not v then return false, "the zip's xihq.lua has no version"; end
    if M.compare(v, want) ~= 0 then return false, ('the zip holds %s, not %s'):format(v, want); end
    return true;
end

-- ---------------------------------------------------------------- the swap (stand-ins: M.fs)

local function win(rel) return (rel:gsub('/', '\\')); end
local function dirOf(p) return p:match('^(.*)\\[^\\]*$'); end

---A DLL of the add-on's own (bin\*.dll, e.g. bin\xihq_scene.dll): loaded into the game until it closes. Windows
---lets a loaded DLL be moved (it goes into the backup like any file) but not deleted or written over; one that
---still won't move is left where it is, its new one in staging, and the update goes on (M.swap's skipped).
function M.isDll(rel) return rel:lower():gsub('\\', '/'):match('^bin/[^/]+%.dll$') ~= nil; end

---Moves the add-on's files (current, relative) into out, then incoming's from src into the add-on folder.
---A file already where an incoming one goes is moved into out too. Any move that fails undoes every move made,
---except a DLL's (M.isDll): that one is left as it is. Returns true, the files now in out and the DLLs left
---(their new ones not put in; .missing[rel]: gone from staging), or false and the file that wouldn't move.
function M.swap(addonDir, current, src, incoming, out)
    local fs, moved, outList, inOut, skipped, skip = M.fs, {}, {}, {}, {}, {};
    local function mv(a, b)
        local d = dirOf(b);
        if d then fs.mkdirs(d); end
        if fs.rename(a, b) then moved[#moved + 1] = { a, b }; return true; end
        return false;
    end
    local function undo()
        for i = #moved, 1, -1 do fs.rename(moved[i][2], moved[i][1]); end
    end
    local function toOut(rel)
        if inOut[rel:lower()] then return true; end
        if not mv(addonDir .. win(rel), out .. win(rel)) then return false; end
        inOut[rel:lower()] = true;
        outList[#outList + 1] = rel;
        return true;
    end
    local function stuck(rel, missing)
        if not M.isDll(rel) then return false; end
        if not skip[rel:lower()] then skip[rel:lower()] = true; skipped[#skipped + 1] = rel; end
        if missing then skipped.missing = skipped.missing or {}; skipped.missing[rel] = true; end
        return true;
    end
    for _, rel in ipairs(current or {}) do
        if fs.exists(addonDir .. win(rel)) and not toOut(rel) and not stuck(rel) then undo(); return false, rel; end
    end
    for _, rel in ipairs(incoming or {}) do
        if not skip[rel:lower()] then
            if fs.exists(addonDir .. win(rel)) and not toOut(rel) and not stuck(rel) then undo(); return false, rel; end
            -- a DLL gone from staging (an antivirus took it): left out, said after the reload, the rest goes in
            if not skip[rel:lower()] and not mv(src .. win(rel), addonDir .. win(rel))
                and not stuck(rel, not fs.exists(src .. win(rel))) then
                undo(); return false, rel;
            end
        end
    end
    return true, outList, skipped;
end

-- ---------------------------------------------------------------- stand-ins (replaced by the tests)

local function mkdirs(path)
    if ashita.fs.exists(path) then return; end
    local parent = dirOf(path);
    if parent and parent ~= path and not parent:find(':$') then mkdirs(parent); end
    pcall(ashita.fs.create_dir, path);
end

M.fs = {
    exists = function (p) return ashita.fs.exists(p); end,
    read = function (p)
        local f = io.open(p, 'rb');
        if not f then return nil; end
        local t = f:read('*a');
        f:close();
        return t;
    end,
    write = function (p, t)
        local d = dirOf(p);
        if d then mkdirs(d); end
        local f = io.open(p, 'wb');
        if not f then return false; end
        f:write(t);
        f:close();
        return true;
    end,
    remove = function (p) return os.remove(p) ~= nil; end,
    rename = function (a, b) return os.rename(a, b) ~= nil; end,
    mkdirs = function (p) pcall(mkdirs, p); end,
};
M.root  = function () return AshitaCore:GetInstallPath(); end
M.now   = function () return os.time(); end
M.clock = function () return os.clock(); end
M.say   = function (m) local chat = require('chat'); print(chat.header('XIHQ'):append(chat.message(m))); end
M.decode = function (text) return require('json').decode(text); end
M.reload = function () AshitaCore:GetChatManager():QueueCommand(1, '/addon reload xihq'); end
---Whether the DLL at path is loaded into the game (Windows keeps the path it was loaded from, moved or not).
M.dllLoaded = function (path)
    local ffi = require('ffi');
    pcall(ffi.cdef, 'void* xihq_up_GetModuleHandleA(const char* name) __asm__("GetModuleHandleA");');
    local ok, h = pcall(function () return ffi.C.xihq_up_GetModuleHandleA(path); end);
    return ok and h ~= nil;
end
---The game's process: a restart still due is kept for it (state.restart).
M.pid = function ()
    local ffi = require('ffi');
    pcall(ffi.cdef, 'uint32_t xihq_up_GetCurrentProcessId(void) __asm__("GetCurrentProcessId");');
    local ok, id = pcall(function () return ffi.C.xihq_up_GetCurrentProcessId(); end);
    return ok and tostring(id) or '';
end
M.importing = function ()
    local ok, r = pcall(function () return require('modules.ui.xivimport').running(); end);
    return ok and r == true;
end
---In a fight or a cutscene: an automatic install waits.
M.busy = function ()
    local ok, r = pcall(function ()
        local p = GetPlayerEntity();
        if p and p.Status == 1 then return true; end
        return require('lib.gamestate').event() == true;
    end);
    return ok and r == true;
end

-- the program, started hidden; looked at without waiting. CreateProcessA itself runs on a thread of its own
-- (lib/offthread): an antivirus checking a program it hasn't seen holds that call, seconds or minutes, and on
-- the game's thread that was a frozen game.
M.NOT_STARTED = -2;   -- M.poll's answer when Windows wouldn't start the program
local ffi;
local function cdefs()
    if ffi then return ffi; end
    ffi = require('ffi');
    for _, d in ipairs({
        [[typedef struct { uint32_t cb; char* r1; char* desktop; char* title; uint32_t x, y, w, h, cx, cy, fill, flags;
            uint16_t show, r2; void* r3; void* hin; void* hout; void* herr; } xihq_up_SI;]],
        'typedef struct { void* process; void* thread; uint32_t pid; uint32_t tid; } xihq_up_PI;',
        'uint32_t xihq_up_WaitForSingleObject(void* h, uint32_t ms) __asm__("WaitForSingleObject");',
        'int xihq_up_GetExitCodeProcess(void* h, uint32_t* code) __asm__("GetExitCodeProcess");',
        'int xihq_up_TerminateProcess(void* h, uint32_t code) __asm__("TerminateProcess");',
        'int xihq_up_CloseHandle(void* h) __asm__("CloseHandle");',
    }) do pcall(ffi.cdef, d); end
    return ffi;
end

---Starts program with the arguments (each quoted; a string: the rest of the command line as it is), hidden,
---without waiting for Windows to start it. Returns a handle for M.poll, or nil and why.
M.spawn = function (program, args)
    local f, ot = cdefs(), require('lib.offthread');
    local parts = { '"' .. program .. '"' };
    if type(args) == 'string' then parts[2] = args; else
        for _, a in ipairs(args) do parts[#parts + 1] = '"' .. tostring(a) .. '"'; end
    end
    local job = ot.new();
    local app, line = ot.str(job, program), ot.str(job, table.concat(parts, ' '));
    local si, pi = ot.mem(job, f.sizeof('xihq_up_SI')), ot.mem(job, f.sizeof('xihq_up_PI'));
    if not app or not line or not si or not pi then ot.free(job); return nil, 'out of memory'; end
    si, pi = f.cast('xihq_up_SI*', si), f.cast('xihq_up_PI*', pi);
    si.cb, si.flags, si.show = f.sizeof('xihq_up_SI'), 1, 0;   -- STARTF_USESHOWWINDOW, SW_HIDE
    local ok, why = ot.go(job, 'kernel32.dll', 'CreateProcessA',
        { app, line, 0, 0, 0, 0x08000000, 0, 0, si, pi });   -- CREATE_NO_WINDOW
    if not ok then ot.free(job); return nil, why; end
    return { job = job, pi = pi };
end
---True while Windows is still starting it.
M.starting = function (h) return type(h) == 'table' and h.job ~= nil; end
---nil while it starts or runs, else its exit code (M.NOT_STARTED: it never started; h.err: Windows' error).
M.poll = function (h)
    local f, ot = cdefs(), require('lib.offthread');
    if h.job then
        local r, err = ot.result(h.job);
        if r == nil then return nil; end
        if r ~= 0 then
            h.proc = h.pi.process;
            f.C.xihq_up_CloseHandle(h.pi.thread);
            if h.killed then f.C.xihq_up_TerminateProcess(h.proc, 1); end
        else
            h.err = err;
        end
        ot.free(h.job);
        h.job, h.pi = nil, nil;
    end
    if not h.proc then return M.NOT_STARTED; end
    if f.C.xihq_up_WaitForSingleObject(h.proc, 0) ~= 0 then return nil; end
    local code = f.new('uint32_t[1]');
    f.C.xihq_up_GetExitCodeProcess(h.proc, code);
    return tonumber(code[0]);
end
---Stops it (still starting: once it has started).
M.kill = function (h)
    if h.job then h.killed = true; return; end
    if h.proc then local f = cdefs(); f.C.xihq_up_TerminateProcess(h.proc, 1); end
end
---Lets go of it (still starting: left to finish by itself).
M.close = function (h)
    if h.job then require('lib.offthread').free(h.job); h.job, h.pi = nil, nil; return; end
    if h.proc then local f = cdefs(); f.C.xihq_up_CloseHandle(h.proc); h.proc = nil; end
end

-- ---------------------------------------------------------------- places

local function noSlash(p) return (p:gsub('\\+$', '')); end
function M.addonDir() return M.root() .. 'addons\\xihq\\'; end
function M.work() return M.root() .. 'addons\\xihq-update\\'; end
function M.program() return M.addonDir() .. 'tools\\xihq-xivimport.exe'; end
local function wf(name) return M.work() .. name; end
function M.apiUrl() return ('https://api.github.com/repos/%s/releases?per_page=10'):format(M.REPO); end

-- ---------------------------------------------------------------- state (Ashita\addons\xihq-update\state.txt)

M.state = {};
function M.loadState()
    M.state = {};
    for k, v in (M.fs.read(wf('state.txt')) or ''):gmatch('([%w_]+)=([^\r\n]*)') do M.state[k] = v; end
    return M.state;
end
function M.saveState()
    local keys, lines = {}, {};
    for k in pairs(M.state) do keys[#keys + 1] = k; end
    table.sort(keys);
    for _, k in ipairs(keys) do lines[#lines + 1] = k .. '=' .. tostring(M.state[k]); end
    M.fs.write(wf('state.txt'), table.concat(lines, '\n') .. '\n');
end
local function num(k) return tonumber(M.state[k]) or 0; end

-- the status file the program writes: state, time, message
function M.parseStatus(text)
    if type(text) ~= 'string' or text == '' then return nil; end
    local state, at, msg = text:gsub('\r', ''):match('^(%a+)\n(%d*)\n?(.*)$');
    if not state then return nil; end
    return { state = state, at = tonumber(at) or 0, message = (msg:gsub('%s+$', '')) };
end

---A failure in words. st: the status (or nil); code: the program's exit code.
function M.why(st, code)
    local msg = st and st.message or '';
    local kind, rest = msg:match('^(%a+)%s*(.*)$');
    if kind == 'net' then return 'no connection to GitHub.'; end
    if kind == 'http' then return 'GitHub answered ' .. rest .. '.'; end
    if kind == 'rate' then
        local t = tonumber(rest);
        return 'GitHub\'s limit reached' .. (t and t > 0 and (', try after ' .. os.date('%H:%M', t)) or '') .. '.';
    end
    if kind == 'hash' then return 'the download is damaged (checksum differs). Nothing changed.'; end
    if kind == 'zip' then return 'the zip could not be read.'; end
    if kind == 'disk' then return 'could not write ' .. rest; end
    if st and st.state == 'failed' and msg ~= '' then return msg; end
    if code == M.NOT_STARTED then return "the updater didn't start (antivirus?)."; end
    return ('the updater stopped (%s).'):format(code and ('exit ' .. tostring(code)) or 'no status');
end

-- ---------------------------------------------------------------- running the program

---hard: the update can't go on (says to get the zip instead).
local function fail(manual, msg, hard)
    M.lastError = msg;
    if not manual then return; end
    M.say(hard and ('Update failed: %s Download the zip from GitHub instead.'):format(msg) or ('Update: ' .. msg));
end

local function start(kind, args, extra)
    if not M.fs.exists(M.program()) then return false, 'the updater is missing. Reinstall from the release zip.'; end
    M.fs.remove(wf('status.txt'));
    local all = { '--status', wf('status.txt'), '--update', kind };
    for _, a in ipairs(args) do all[#all + 1] = a; end
    local h, err = M.spawn(M.program(), all);
    if not h then return false, 'could not start the updater: ' .. tostring(err); end
    M.job = { kind = kind, proc = h, started = M.clock(), lastPoll = -1 };
    for k, v in pairs(extra or {}) do M.job[k] = v; end
    M.lastError = nil;
    return true;
end

---Checks GitHub now. manual: says what it found. install: installs what it finds.
function M.check(manual, install)
    if M.job then if manual then M.say('Update: already ' .. M.doing() .. '.'); end return false; end
    M.checkedThisLoad = true;
    local ok, err = start('check', { M.apiUrl(), wf('releases.json') }, { manual = manual, install = install });
    if not ok then
        M.state.next = M.now() + M.DAY;
        pcall(M.saveState);
        fail(manual, err, true);
    end
    return ok;
end

---Downloads and unpacks rel (from M.pick).
function M.fetch(rel, manual)
    if M.job then if manual then M.say('Update: already ' .. M.doing() .. '.'); end return false; end
    if M.importing() then fail(manual, 'an import is running. Try after it.'); return false; end
    local ok, err = start('fetch', { rel.zip, rel.sha, noSlash(M.work()), noSlash(M.addonDir()) },
        { manual = manual, rel = rel });
    if not ok then fail(manual, err, true); return false; end
    if manual then M.say(('Downloading %s...'):format(rel.version)); end
    return true;
end

local function checked(job, st, code)
    local now = M.now();
    if not st or st.state ~= 'done' then
        local why = M.why(st, code);
        local reset = st and tonumber((st.message or ''):match('^rate%s+(%d+)'));
        M.state.next = now + ((reset and reset > now) and (reset - now + 60) or 60 * 60);
        pcall(M.saveState);
        return fail(job.manual, why, true);
    end
    local okD, list = pcall(M.decode, M.fs.read(wf('releases.json')) or '');
    if not okD or type(list) ~= 'table' then
        M.state.next = now + 60 * 60;
        pcall(M.saveState);
        return fail(job.manual, "GitHub's answer could not be read.", true);
    end
    local rel = M.pick(list, M.current, M.settings.prerelease ~= false);
    M.available = rel;
    M.state.checked, M.state.next, M.state.latest = now, now + M.DAY, rel and rel.version or M.current;
    pcall(M.saveState);
    if not rel then
        if job.manual then M.say(('Up to date (%s).'):format(M.current)); end
        return;
    end
    if job.install or (M.settings.auto == true and M.state.skip ~= rel.version) then
        M.fetch(rel, job.manual);
    elseif job.manual or M.state.told ~= rel.version then
        M.say(('%s is out. /xihq update to install.'):format(rel.version));
        M.state.told = rel.version;
        pcall(M.saveState);
    end
end

local function fetched(job, st, code)
    if not st or st.state ~= 'done' then return fail(true, M.why(st, code), true); end
    local rel = job.rel;
    if not M.hashOk(M.fs.read(wf('download\\update.zip.sha256')), st.message) then
        return fail(true, M.why({ state = 'failed', message = 'hash' }), true);
    end
    local staged = M.parseList(M.fs.read(wf('staging.txt')));
    local ok, why = M.checkStaged(staged, M.fs.read(wf('staging\\xihq.lua')), rel.version);
    if not ok then return fail(true, why .. '. Nothing changed.', true); end
    M.ready = { rel = rel, staged = staged, current = M.parseList(M.fs.read(wf('current.txt'))) or {}, manual = job.manual };
    if job.manual then M.apply(); end
end

-- ---------------------------------------------------------------- putting it in

local function stamp() return tostring(M.now()) .. '-' .. tostring(math.floor((M.clock() % 1) * 1000)); end

---Moves the files in, sets the backup aside, reloads. Returns true or false.
local function install(srcDir, incoming, current, fromVer, toVer, verb, noReload)
    local tag = stamp();
    local n = 0;
    while M.fs.exists(wf('backup-' .. tag)) or M.fs.exists(wf('trash-' .. tag)) do n = n + 1; tag = stamp() .. '-' .. n; end
    local outName = 'backup-' .. tag;
    -- a DLL the game has loaded keeps running until it closes: changed, or already due this run, a restart
    local restart = M.state.restart ~= nil and M.state.restart ~= '' and M.state.restart == M.pid();
    for _, rel in ipairs(incoming) do
        local here = M.addonDir() .. win(rel);
        if M.isDll(rel) and M.fs.exists(here) and M.dllLoaded(here)
            and M.fs.read(here) ~= M.fs.read(srcDir .. win(rel)) then restart = true; end
    end
    local ok, res, stuckDlls = M.swap(M.addonDir(), current, srcDir, incoming, wf(outName .. '\\'));
    if not ok then
        M.say(("Update: couldn't move %s (in use?). Nothing changed."):format(tostring(res)));
        return false;
    end
    local old = M.state.backup_dir;
    if old and old ~= '' and old ~= outName then M.fs.rename(wf(old), wf('trash-' .. tag)); end
    M.state.backup_dir, M.state.backup, M.state.installed = outName, fromVer, toVer;
    -- rolled back: that version isn't put back in by itself (only by /xihq update)
    M.state.skip = verb == 'rollback' and fromVer or nil;
    M.fs.write(wf('backup.txt'), table.concat(res, '\n') .. '\n');
    -- what was put in: a DLL left in place (in use) or missing from staging wasn't, so a rollback never moves it
    -- out with nothing to put back (it lost the scene DLL: review M9)
    local putIn, left = {}, {};
    for _, rel in ipairs(stuckDlls or {}) do left[rel:lower()] = true; end
    for _, rel in ipairs(incoming) do if not left[rel:lower()] then putIn[#putIn + 1] = rel; end end
    M.fs.write(wf('installed.txt'), table.concat(putIn, '\n') .. '\n');
    M.state.restart = restart and M.pid() or nil;
    local first = stuckDlls and stuckDlls[1];
    local after = first and ((stuckDlls.missing and stuckDlls.missing[first] and 'missing ' or 'stuck ') .. first)
        or (restart and 'restart' or '');
    M.fs.write(wf('updated.txt'), ('%s\n%s\n%s\n%s\n'):format(verb, fromVer, toVer, after));
    pcall(M.saveState);
    M.ready, M.available = nil, nil;
    if noReload then
        M.say(('%s %s. /addon reload xihq'):format(verb == 'rollback' and 'Rolled back to' or 'Updated to', toVer));
    else
        M.say(('%s %s. Reloading.'):format(verb == 'rollback' and 'Rolling back to' or 'Updating to', toVer));
        M.reload();
    end
    return true;
end

---Puts the update that is ready in. Returns true or false.
function M.apply()
    local r = M.ready;
    if not r then return false; end
    if M.importing() then
        if r.manual then M.ready = nil; fail(true, 'an import is running. Try after it.'); end
        return false;
    end
    M.ready = nil;
    return install(wf('staging\\'), r.staged, r.current, M.current, r.rel.version, 'update');
end

---The version kept from before, or nil.
function M.backupVersion()
    local d = M.state.backup_dir;
    if not d or d == '' or not M.state.backup or not M.fs.exists(wf(d .. '\\xihq.lua')) then return nil; end
    return M.state.backup;
end

---Swaps the version kept from before back in. noReload: in safe mode (says to reload instead).
function M.rollback(noReload)
    if not next(M.state) then pcall(M.loadState); end
    local ver = M.backupVersion();
    local list = M.parseList(M.fs.read(wf('backup.txt')));
    if not ver or not list or #list == 0 then M.say('Update: no earlier version kept.'); return false; end
    if M.job then M.say('Update: wait, ' .. M.doing() .. '.'); return false; end
    if M.importing() then M.say('Update: an import is running. Try after it.'); return false; end
    local installed = M.parseList(M.fs.read(wf('installed.txt'))) or {};
    local dir = M.state.backup_dir;
    local from = M.state.installed or M.current;
    return install(wf(dir .. '\\'), list, installed, from, ver, 'rollback', noReload);
end

-- ---------------------------------------------------------------- each frame

---What is going on, in a few words.
function M.doing()
    if not M.job then return M.ready and 'ready to install' or 'idle'; end
    return M.job.kind == 'check' and 'checking' or ('downloading ' .. (M.job.rel and M.job.rel.version or ''));
end

function M.tick()
    if not M.settings then return; end
    local job, t = M.job, M.clock();
    if job then
        if t - job.lastPoll < M.POLL then return; end
        job.lastPoll = t;
        local code = M.poll(job.proc);
        local late;
        if code == nil then
            -- Windows still starting it this long (an antivirus holding it) counts the same as a run too long
            local starting = M.starting(job.proc);
            if t - job.started <= (starting and M.LIMIT.start or M.LIMIT[job.kind] or 120) then return; end
            late = starting and "the updater didn't start in time (antivirus?)." or 'net timed out';
            pcall(M.kill, job.proc);
            code = -1;
        end
        pcall(M.close, job.proc);
        M.job = nil;
        local st = code ~= -1 and M.parseStatus(M.fs.read(wf('status.txt'))) or { state = 'failed', message = late };
        if job.kind == 'check' then checked(job, st, code) else fetched(job, st, code); end
        return;
    end
    if M.ready then
        if not M.busy() then M.apply(); end
        return;
    end
    if M.settings.check ~= false and not M.checkedThisLoad and t - M.loaded >= M.DELAY and M.now() >= num('next') then
        M.check(false);
    end
end

-- ---------------------------------------------------------------- load, unload, the command

---s: the updates settings ({ check, auto, prerelease }); version: addon.version; say, save: XIHQ's.
function M.init(s, version, say, save)
    M.settings, M.current, M.loaded = s, version or '0.0.0', M.clock();
    if say then M.say = say; end
    if save then M.save = save; end
    M.job, M.ready, M.checkedThisLoad = nil, nil, false;
    pcall(M.loadState);
    -- a restart due from another run of the game: done
    if M.state.restart and M.state.restart ~= M.pid() then M.state.restart = nil; pcall(M.saveState); end
    -- what the last check found, still newer than this
    if M.state.latest and M.compare(M.state.latest, M.current) > 0 then M.available = { version = M.state.latest }; end
    -- just updated or rolled back: one line
    local note = M.fs.read(wf('updated.txt'));
    if note then
        M.fs.remove(wf('updated.txt'));
        local verb, from, to, after = note:match('^(%a+)\n([^\n]*)\n([^\n]*)\n?([^\n]*)');
        if verb == 'update' then
            M.say(('Updated %s -> %s. /xihq update rollback to undo.'):format(from, to));
        elseif verb == 'rollback' then
            M.say(('Back on %s.'):format(to));
        end
        local dll = (after or ''):match('^stuck (.+)$');
        local gone = (after or ''):match('^missing (.+)$');
        if dll then
            M.say(("Couldn't replace %s (in use). Install the zip by hand to finish."):format(dll));
        elseif gone then
            M.say(('%s was missing from the download (antivirus?). Install the zip by hand to finish.'):format(gone));
        elseif after == 'restart' and verb then
            M.say(('Restart the game to finish the %s.'):format(verb));
        end
    end
end

function M.unload()
    -- a run going on finishes by itself (it only writes in xihq-update); its handle is let go
    if M.job then pcall(M.close, M.job.proc); M.job = nil; end
end

---/xihq update [check | rollback | auto on|off | daily on|off | beta on|off]
function M.slash(args)
    local a, b = (args[3] or ''):lower(), (args[4] or ''):lower();
    local s = M.settings;
    if a == '' or a == 'install' then
        if M.ready then M.ready.manual = true; M.apply(); return; end
        if M.available and M.available.zip then M.fetch(M.available, true); return; end
        M.check(true, true);
        if M.job then M.say('Checking for updates...'); end
    elseif a == 'check' then
        if M.check(true, false) then M.say('Checking for updates...'); end
    elseif a == 'rollback' then
        M.rollback();
    elseif (a == 'auto' or a == 'daily' or a == 'beta') and (b == 'on' or b == 'off') then
        local key = ({ auto = 'auto', daily = 'check', beta = 'prerelease' })[a];
        s[key] = b == 'on';
        if M.save then M.save(); end
        M.say(({ auto = 'Install updates by itself: ', daily = 'Daily update check: ', beta = 'Betas: ' })[a] .. b .. '.');
    else
        M.say(('XIHQ %s. %s'):format(M.current, M.available and (M.available.version .. ' is out. ') or ''));
        M.say('Usage: /xihq update [check | rollback | auto on|off | daily on|off | beta on|off]');
    end
end

return M;
