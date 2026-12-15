--[[
* XIHQ - safe mode, the load log, and changes to the game's code that don't fit this game build.
*
* Safe mode: XIHQ loads with nothing of its own running (no windows, hooks, keys, or changes to the game's
* code), only /xihq safe off. It is on when:
*   - config\addons\xihq\safe-mode exists (/xihq safe on; a player can make the file by hand too);
*   - Shift is held as XIHQ loads (this load only);
*   - the last load never settled: the game closed, froze or crashed before XIHQ had run SETTLE seconds in the
*     world. A marker (config\addons\xihq\loading.<process id>, holding the last step reached and the character)
*     is written as XIHQ loads and removed once it settles, or at unload. Found at the next load, it turns safe mode
*     on (kept for that game, as safe-mode.<process id>, until /xihq safe off or the game after it).
*     Each game (two at once: a dualbox) has its own: another game's marker is never taken for a crash while that
*     game runs; one whose game is gone is taken by the next load of the same character (or any, when either
*     character isn't known yet).
* M.mark names something risky that can come at any time (XIHQ unloading another add-on) the same way.
* Ashita older than 4.3 (ImGui before 1.92): XIHQ doesn't load at all (its fonts need 1.92's).
*
* No patches: config\addons\xihq\no-patches (/xihq patches off). XIHQ runs, but changes none of the game's code
* (the hidden game menus, the facing held while backing up, camera collision and reach, the jump's landing test
* and its emote, your name hidden over your head, the scene DLL's markers, the auction menu away from a counter).
*
* A change that doesn't find what it expects (another game build, another tool there first) writes nothing; one
* [XIHQ] line says that feature is off (M.mismatch, once per feature a load).
*
* The load log: Ashita\logs\xihq.log, each load's steps and what the patches did. Always written, kept short.
--]]

local M = {
    SETTLE   = 20,       -- seconds in the world after which a load counts as done
    LOG_MAX  = 256 * 1024,
    active   = false,    -- safe mode on for this load
    why      = nil,      -- 'file', 'shift', 'crash', 'ashita'
    last     = nil,      -- the step the unsettled load before this one got to
    patches  = true,     -- changes to the game's code allowed
    settled  = false,
    said     = {},       -- features already reported off
};

-- ---------------------------------------------------------------- seams (tests replace them)

M.root = function () return AshitaCore:GetInstallPath(); end
M.dir = function () return M.root() .. 'config\\addons\\xihq\\'; end
M.logPath = function () return M.root() .. 'logs\\xihq.log'; end
M.exists = function (path)
    local f = io.open(path, 'rb');
    if not f then return false; end
    f:close();
    return true;
end
M.read = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local t = f:read('*a');
    f:close();
    return t;
end
M.write = function (path, text, append)
    local f = io.open(path, append and 'ab' or 'wb');
    if not f then return false; end
    f:write(text);
    f:close();
    return true;
end
M.remove = function (path) os.remove(path); end
M.size = function (path)
    local f = io.open(path, 'rb');
    if not f then return 0; end
    local n = f:seek('end') or 0;
    f:close();
    return n;
end
M.rename = function (from, to) os.remove(to); os.rename(from, to); end
M.mkdir = function (dir)
    pcall(function () if not ashita.fs.exists(dir) then ashita.fs.create_dir(dir); end end);
end
M.clock = function () return os.clock(); end
-- this game's process id; whether a process id is a running process; the files in a folder; the character
M.pid = function ()
    local ffi = require('ffi');
    pcall(ffi.cdef, 'uint32_t xihq_sm_GetCurrentProcessId(void) __asm__("GetCurrentProcessId");');
    return tonumber(ffi.C.xihq_sm_GetCurrentProcessId());
end
M.alive = function (pid)
    local ffi = require('ffi');
    pcall(ffi.cdef, [[
        void* xihq_sm_OpenProcess(uint32_t access, int inherit, uint32_t pid) __asm__("OpenProcess");
        int xihq_sm_GetExitCodeProcess(void* h, uint32_t* code) __asm__("GetExitCodeProcess");
        int xihq_sm_CloseHandle(void* h) __asm__("CloseHandle");
    ]]);
    local h = ffi.C.xihq_sm_OpenProcess(0x1000, 0, pid);   -- PROCESS_QUERY_LIMITED_INFORMATION
    if h == nil then return false; end
    local code = ffi.new('uint32_t[1]');
    local ok = ffi.C.xihq_sm_GetExitCodeProcess(h, code) ~= 0;
    ffi.C.xihq_sm_CloseHandle(h);
    return ok and code[0] == 259;   -- STILL_ACTIVE
end
M.list = function (dir)
    local ok, names = pcall(ashita.fs.get_directory, dir, '.*');
    return ok and type(names) == 'table' and names or {};
end
M.charName = function ()
    local ok, n = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberName(0); end);
    return ok and type(n) == 'string' and n or '';
end
M.date = function () return os.date('%Y-%m-%d %H:%M:%S'); end
M.shiftHeld = function ()
    local ffi = require('ffi');
    pcall(ffi.cdef, 'int16_t GetAsyncKeyState(int vKey);');
    return bit.band(ffi.C.GetAsyncKeyState(0x10), 0x8000) ~= 0;
end
-- the Ashita and ImGui this is: { interface = 4.3, imgui = 19223 } (either nil when it can't be told)
M.versions = function ()
    local v = {};
    pcall(function () if type(ashita.interface_version) == 'number' then v.interface = ashita.interface_version; end end);
    pcall(function () require('imgui'); end);
    local okI, n = pcall(function () return rawget(_G, 'IMGUI_VERSION_NUM'); end);
    if okI and type(n) == 'number' then v.imgui = n; end
    return v;
end
M.say = function (msg)
    local ok, chat = pcall(require, 'chat');
    if ok and chat and chat.header then
        print(chat.header('XIHQ'):append(chat.message(msg)));
    else
        print('[XIHQ] ' .. msg);
    end
end

local myPid;
local function pid()
    if myPid == nil then local ok, p = pcall(M.pid); myPid = ok and tonumber(p) or 0; end
    return myPid;
end
local function marker(p) return M.dir() .. 'loading.' .. tostring(p or pid()); end
local function flagFile() return M.dir() .. 'safe-mode'; end                         -- /xihq safe on: every game
local function crashFlag(p) return M.dir() .. 'safe-mode.' .. tostring(p or pid()); end   -- a crash: this game
local function noPatchFile() return M.dir() .. 'no-patches'; end
M.marker, M.flagFile, M.crashFlag, M.noPatchFile = marker, flagFile, crashFlag, noPatchFile;

---The marker's text: the step, then the character when known.
local function markerText(step)
    local ok, who = pcall(M.charName);
    who = ok and type(who) == 'string' and who or '';
    return who ~= '' and (step .. '\n' .. who) or step;
end

---Other games' markers and crash flags: { pid = { marker = text|nil, flag = true|nil } } (this one's left out).
local function others()
    local out = {};
    local okL, names = pcall(M.list, M.dir());
    for _, n in ipairs(okL and names or {}) do
        local kind, p = tostring(n):match('^(%a[%a%-]*)%.(%d+)$');
        p = tonumber(p);
        if p and p ~= pid() and (kind == 'loading' or kind == 'safe-mode') then
            out[p] = out[p] or {};
            if kind == 'loading' then out[p].marker = M.read(marker(p)) or ''; else out[p].flag = true; end
        end
    end
    return out;
end

---This load's last unsettled load: its marker's step (this game's own, or a gone game's of this character), or nil.
local function lastUnsettled()
    local okM, own = pcall(M.read, marker());
    if okM and own then pcall(M.remove, marker()); return own; end
    local okC, me = pcall(M.charName);
    me = okC and type(me) == 'string' and me or '';
    local gone = {};
    for p, o in pairs(others()) do
        local okA, alive = pcall(M.alive, p);
        if not (okA and alive) then
            gone[p] = o;
            if o.flag then pcall(M.remove, crashFlag(p)); end   -- a gone game's safe mode went with it
        end
    end
    for p, o in pairs(gone) do
        local who = o.marker and (o.marker:match('\n(.*)$') or '');
        if who and (who == '' or me == '' or who == me) then
            pcall(M.remove, marker(p));
            return o.marker;
        end
    end
    -- (a marker of an earlier XIHQ, one for every game: gone, as it can't be told whose it was)
    if M.exists(M.dir() .. 'loading') then pcall(M.remove, M.dir() .. 'loading'); end
    return nil;
end

-- ---------------------------------------------------------------- the load log

local logStarted = false;

---A line in Ashita\logs\xihq.log.
function M.log(fmt, ...)
    local ok, line = pcall(string.format, fmt, ...);
    if not ok then line = tostring(fmt); end
    pcall(function ()
        local path = M.logPath();
        if not logStarted then
            logStarted = true;
            if M.size(path) > M.LOG_MAX then M.rename(path, path:gsub('%.log$', '.old.log')); end
            M.write(path, ('---- %s\n'):format(M.date()), true);
        end
        M.write(path, ('%8.2f %s\n'):format(M.clock(), line), true);
    end);
end

-- ---------------------------------------------------------------- Ashita's version

M.MIN_INTERFACE, M.MIN_IMGUI = 4.3, 19200;

---Why this Ashita can't run XIHQ (nil: it can, or it can't be told).
function M.ashitaTooOld(v)
    v = v or {};
    if type(v.imgui) == 'number' and v.imgui < M.MIN_IMGUI then return 'ImGui ' .. v.imgui; end
    if type(v.imgui) ~= 'number' and type(v.interface) == 'number' and v.interface < M.MIN_INTERFACE - 1e-6 then
        return 'Ashita ' .. v.interface;
    end
    return nil;
end

-- ---------------------------------------------------------------- the load

---First thing as XIHQ loads: whether to run at all. Returns M (active: safe mode on for this load, why).
function M.start()
    M.active, M.why, M.last, M.settled, M.said = false, nil, nil, false, {};
    M.mkdir(M.dir());
    local okV, v = pcall(M.versions);
    local old = M.ashitaTooOld(okV and v or nil);
    M.log('load: XIHQ %s, Ashita %s, ImGui %s', tostring(addon and addon.version),
        tostring(okV and v.interface), tostring(okV and v.imgui));
    if old then
        M.active, M.why = true, 'ashita';
        M.log('load: not run (%s; needs Ashita 4.3+)', old);
        M.old = old;
        return M;
    end
    local okM, was = pcall(lastUnsettled);
    if okM and was then
        M.last = (was:gsub('\n.*$', ''):gsub('[\r\n]+$', ''));
        if M.last == '' then M.last = 'start'; end
        M.active, M.why = true, 'crash';
        pcall(M.write, crashFlag(), 'XIHQ: safe mode for this game. Type /xihq safe off to load normally.\n');
        M.log('load: the last load never settled (it got to: %s); safe mode on', M.last);
    elseif M.exists(flagFile()) or M.exists(crashFlag()) then
        M.active, M.why = true, 'file';
    else
        local okS, held = pcall(M.shiftHeld);
        if okS and held then M.active, M.why = true, 'shift'; end
    end
    M.patches = not M.exists(noPatchFile());
    if M.active then
        M.log('load: safe mode (%s): nothing of XIHQ runs', M.why);
        return M;
    end
    if not M.patches then M.log('load: no patches (/xihq patches off)'); end
    M.step('start');
    return M;
end

---The step a load is on (kept in the marker until the load settles).
function M.step(name)
    if M.active or M.settled then return; end
    M.lastStep = name;
    M.log('load: %s', name);
    pcall(M.write, marker(), markerText(name));
end

local firstFrame, inWorldAt;

---Each frame. inWorld: a character in the world. Settles the load after SETTLE seconds in the world.
function M.frame(inWorld)
    if M.active or M.settled then return; end
    if not firstFrame then firstFrame = true; M.step('first frame'); end
    if not inWorld then return; end
    local now = M.clock();
    if not inWorldAt then inWorldAt = now; M.step('in the world'); return; end
    if now - inWorldAt >= M.SETTLE then
        M.settled = true;
        if not M.marked then pcall(M.remove, marker()); end
        M.log('load: settled');
    end
end

---Something risky about to run at any time (another add-on's unload): the marker names it until M.clear, so a
---game that hangs there starts the next load in safe mode, saying so.
function M.mark(what)
    if M.active then return; end
    M.log('risky: %s', what);
    pcall(M.write, marker(), markerText(what));
    M.marked = true;
end

---The risky part is over: the marker goes again once the load has settled (before that, it keeps the step).
function M.clear()
    if not M.marked then return; end
    M.marked = nil;
    if M.settled then pcall(M.remove, marker()); else pcall(M.write, marker(), markerText(M.lastStep or 'start')); end
end

---At unload: the marker goes (a load that ends on purpose did no harm).
function M.unload()
    if M.active then return; end
    if not M.settled or M.marked then pcall(M.remove, marker()); end
    M.marked = nil;
    M.log('unload');
end

---Back to the start (tests).
function M.reset() firstFrame, inWorldAt, logStarted, myPid = nil, nil, false, nil; end

-- ---------------------------------------------------------------- the switches

---/xihq safe on|off.
function M.setSafe(on)
    if on then
        M.write(flagFile(), 'XIHQ: safe mode. Delete this file, or type /xihq safe off, to load normally.\n');
    else
        M.remove(flagFile());
        M.remove(crashFlag());
        M.remove(marker());
    end
    M.log('safe mode %s (by command)', on and 'on' or 'off');
end

---/xihq patches on|off (from the next load).
function M.setPatches(on)
    if on then
        M.remove(noPatchFile());
    else
        M.write(noPatchFile(), 'XIHQ: no changes to the game\'s code. Delete this file, or type /xihq patches on.\n');
    end
    M.log('patches %s (by command, from the next load)', on and 'on' or 'off');
end

---Whether XIHQ may change the game's code this load.
function M.patchesAllowed() return M.patches == true and not M.active; end

---A change to the game's code that didn't find what it expected: that feature is off. One line a feature a load.
function M.mismatch(feature, why)
    M.log('patch: %s off: %s', feature, tostring(why));
    if M.said[feature] then return; end
    M.said[feature] = true;
    pcall(M.say, ('%s off: %s.'):format(feature, tostring(why)));
end

---What a change to the game's code did, for the load log.
function M.patched(what) M.log('patch: %s', what); end

---The line safe mode says as XIHQ loads.
function M.notice()
    if M.why == 'ashita' then
        return ('XIHQ needs Ashita 4.3 or later (this is %s). Not loaded.'):format(M.old or 'older');
    end
    local why = ({
        file  = 'safe mode is on',
        shift = 'Shift held',
        crash = 'the game stopped last time, at: ' .. tostring(M.last),
    })[M.why] or tostring(M.why);
    return ('Safe mode (%s): XIHQ is not running. /xihq safe off, then /addon reload xihq.'):format(why);
end

---Safe mode's only parts: the notice as it loads, and /xihq safe.
function M.inert()
    ashita.events.register('load', 'xihq_safe_load', function () pcall(M.say, M.notice()); end);
    ashita.events.register('command', 'xihq_safe_command', function (e)
        local args = e.command:args();
        if #args == 0 or not args[1]:any('/xihq', '/xifui', '/xui') then return; end
        e.blocked = true;
        if M.why ~= 'ashita' and args[2] and args[2]:any('safe') and args[3] and args[3]:any('off') then
            M.setSafe(false);
            M.say('Safe mode off. /addon reload xihq to load XIHQ.');
            return;
        end
        if args[2] and args[2]:any('update') and args[3] and args[3]:any('rollback') then
            local up = require('lib.update');
            up.say = M.say;
            local ok, err = pcall(up.rollback, true);
            if not ok then M.say('Rollback failed: ' .. tostring(err)); end
            return;
        end
        M.say(M.notice());
    end);
end

return M;
