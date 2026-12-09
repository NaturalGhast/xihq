--[[
* XIHQ - XI: Forever Offline's own database, for what the game can't do itself (a friend's removal: FFXI has none;
* retail does it in PlayOnline's Friend List). Only for your own world on this PC:
*   - lib/serverprofile's kind is 'loopback' (Forever's world, played on this PC; never a co-op visit, never
*     another server);
*   - the world's files are where Forever puts them, beside Ashita: server\settings\network.lua (its SQL_*
*     login, read as text, never run) and mariadb\bin\mysql.exe;
*   - the login's host is this PC (127.0.0.1 or localhost).
* Anything else: M.available() is false, and nothing is sent anywhere.
*
* A query runs mysql.exe hidden (lib/update spawn: CreateProcess on a thread of its own), its login in a file
* given to it (--defaults-extra-file, never the command line), deleted once it's done. Looked at each frame (M.tick),
* given up after M.TIMEOUT s. A SELECT (M.query) runs it under cmd.exe (/d /s /c) with its rows sent to a file
* beside the login's (tab-separated, -N -B), read and deleted once it's done.
--]]

local M = {};

M.TIMEOUT = 15;
M.jobs = {};

-- Seams (tests)
M.root = function () return AshitaCore:GetInstallPath(); end   -- ...\Ashita\
M.kind = function () return require('lib.serverprofile').server().kind; end
M.read = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local t = f:read('*a');
    f:close();
    return t;
end
M.write = function (path, text)
    local f = io.open(path, 'wb');
    if not f then return false; end
    f:write(text);
    f:close();
    return true;
end
M.delete = function (path) os.remove(path); end
M.exists = function (path)
    local f = io.open(path, 'rb');
    if not f then return false; end
    f:close();
    return true;
end
M.shell = function () return os.getenv('ComSpec') or 'C:\\Windows\\System32\\cmd.exe'; end
M.spawn = function (program, args) return require('lib.update').spawn(program, args); end
M.poll = function (h) return require('lib.update').poll(h); end
M.kill = function (h) require('lib.update').kill(h); end
M.close = function (h) require('lib.update').close(h); end
M.now = function () return os.clock(); end

---Forever's folder (the one Ashita is in), with a trailing backslash; nil when Ashita isn't in a folder of its own.
function M.home()
    local r = tostring(M.root() or ''):gsub('[\\/]+$', '');
    local up = r:match('^(.*)[\\/][^\\/]+$');
    return up and (up .. '\\') or nil;
end

---The world's database login from its settings\network.lua: { host, port, user, password, db }, or nil.
function M.login()
    local home = M.home();
    if not home then return nil; end
    local text = M.read(home .. 'server\\settings\\network.lua');
    if not text then return nil; end
    local function str(k)
        return text:match(k .. "%s*=%s*'([^'\r\n]*)'") or text:match(k .. '%s*=%s*"([^"\r\n]*)"');
    end
    local l = { host = str('SQL_HOST'), port = tonumber(text:match('SQL_PORT%s*=%s*(%d+)')),
        user = str('SQL_LOGIN'), password = str('SQL_PASSWORD'), db = str('SQL_DATABASE') };
    if not (l.host and l.port and l.user and l.password and l.db) then return nil; end
    return l;
end

function M.mysql()
    local home = M.home();
    return home and (home .. 'mariadb\\bin\\mysql.exe') or nil;
end

M.LOCAL = { ['127.0.0.1'] = true, localhost = true };

---Whether XIHQ may write to the world's database: your own world on this PC, its files where Forever keeps them.
function M.available()
    local okK, kind = pcall(M.kind);
    if not okK or kind ~= 'loopback' then return false; end
    local exe = M.mysql();
    if not exe or not M.exists(exe) then return false; end
    local l = M.login();
    return l ~= nil and M.LOCAL[l.host] == true and l.db:match('^[%w_]+$') ~= nil;
end

local function start(sql, done, rows)
    if not M.available() then return false, 'not your own world on this PC'; end
    if sql:find('"', 1, true) or sql:find('[\r\n]') or (rows and sql:find('%', 1, true)) then return false, 'bad query'; end
    local l = M.login();
    local base = M.root() .. 'config\\addons\\xihq\\foreverdb-' .. tostring(#M.jobs + 1) .. '-' .. tostring(math.floor(M.now() * 1000));
    local cnf, out = base .. '.cnf', rows and (base .. '.out') or nil;
    local body = ('[client]\nhost=%s\nport=%d\nuser=%s\npassword=%s\n'):format(l.host, l.port, l.user, l.password);
    if not M.write(cnf, body) then return false, "can't write its login file"; end
    local h, why;
    if rows then
        h, why = M.spawn(M.shell(), ('/d /s /c ""%s" "--defaults-extra-file=%s" -N -B -D %s -e "%s" > "%s""')
            :format(M.mysql(), cnf, l.db, sql, out));
    else
        h, why = M.spawn(M.mysql(), { '--defaults-extra-file=' .. cnf, '-D', l.db, '-e', sql });
    end
    if not h then M.delete(cnf); return false, why; end
    M.jobs[#M.jobs + 1] = { h = h, cnf = cnf, out = out, done = done, at = M.now() };
    return true;
end

---Runs sql (single quotes only, no double ones); done(ok) once it's done. False and why when it can't start.
function M.run(sql, done) return start(sql, done, false); end

---Runs a SELECT (as M.run; no %); done(rows): { { column text, ... } }, or nil when it failed.
function M.query(sql, done) return start(sql, done, true); end

---Tab-separated lines as rows.
function M.rows(text)
    local out = {};
    for line in tostring(text or ''):gmatch('[^\r\n]+') do
        local r = {};
        for v in (line .. '\t'):gmatch('([^\t]*)\t') do r[#r + 1] = v; end
        out[#out + 1] = r;
    end
    return out;
end

---Every frame: queries done are reported, their login files deleted.
function M.tick()
    for i = #M.jobs, 1, -1 do
        local j = M.jobs[i];
        local code = M.poll(j.h);
        local late = code == nil and M.now() - j.at > M.TIMEOUT;
        if code ~= nil or late then
            if late then pcall(M.kill, j.h); end
            pcall(M.close, j.h);
            M.delete(j.cnf);
            table.remove(M.jobs, i);
            if j.out then
                local text = code == 0 and M.read(j.out) or nil;
                M.delete(j.out);
                if j.done then pcall(j.done, text and M.rows(text) or nil); end
            elseif j.done then pcall(j.done, code == 0); end
        end
    end
end

return M;
