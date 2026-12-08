--[[
* XIHQ - Is this game playing on an XI: Forever Offline world? Asked before anything that writes the
* character's position (the jump, /xihq jumptest), which the game then reports to the server: on any
* other server (the live game, another private server) that is a position no one can reach without help.
*
* Yes when the game was started (xiloader's --server on the game's own command line) for:
*   - this PC (127.x.x.x, localhost, ::1): the player's own world, hosting co-op or not (the host's own
*     game keeps 127.0.0.1; only the world's zone address changes);
*   - the address of a co-op visit the XI: Forever Offline launcher set up: it writes the player's boot
*     file again as Ashita\config\boot\xiforever-coop.ini, with --server the host's address.
* No otherwise, also when there is no --server at all (the live game starts through PlayOnline).
*
* Only the --server word of the command line is read; the rest (the login) is never kept.
--]]

local ffi = require('ffi');

pcall(ffi.cdef, [[
const wchar_t* GetCommandLineW(void);
int WideCharToMultiByte(uint32_t CodePage, uint32_t dwFlags, const wchar_t* lpWideCharStr, int cchWideChar, char* lpMultiByteStr, int cbMultiByte, const char* lpDefaultChar, int* lpUsedDefaultChar);
]]);

local M = {};

M.COOP_BOOT = 'config\\boot\\xiforever-coop.ini';

---The game's own command line (seam for tests).
M.commandLine = function ()
    local w = ffi.C.GetCommandLineW();
    local n = ffi.C.WideCharToMultiByte(65001, 0, w, -1, nil, 0, nil, nil);
    if n <= 0 then return nil; end
    local buf = ffi.new('char[?]', n);
    ffi.C.WideCharToMultiByte(65001, 0, w, -1, buf, n, nil, nil);
    return ffi.string(buf);
end

---A file's text, nil when it can't be read (seam for tests).
M.readFile = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local text = f:read('*a');
    f:close();
    return text;
end

M.installPath = function () return AshitaCore:GetInstallPath(); end

---The --server address in a command line (--server x, --server=x, --server "x"), nil when none.
function M.serverIn(text)
    if type(text) ~= 'string' then return nil; end
    local host = text:match('%-%-server[=%s]+"([^"]+)"') or text:match('%-%-server[=%s]+([^%s"]+)');
    return host and host:lower() or nil;
end

function M.isLoopback(host)
    if type(host) ~= 'string' then return false; end
    host = host:lower():gsub('^%[', ''):gsub('%]$', '');
    if host == 'localhost' or host == '::1' then return true; end
    local a, b, c, d = host:match('^(%d+)%.(%d+)%.(%d+)%.(%d+)$');
    return a == '127' and tonumber(b) <= 255 and tonumber(c) <= 255 and tonumber(d) <= 255;
end

---The host address of the launcher's co-op visit boot file (its command line's --server), nil when none.
function M.coopHost()
    local ok, text = pcall(function () return M.readFile(M.installPath() .. M.COOP_BOOT); end);
    if not ok or type(text) ~= 'string' then return nil; end
    local line = text:match('\n%s*command%s*=%s*([^\r\n]*)') or text:match('^%s*command%s*=%s*([^\r\n]*)');
    return M.serverIn(line);
end

local cached;   -- { ok, why }: the command line doesn't change while the game runs
local ident;    -- { host, kind }

---The server the game was started for: { host (nil: no --server), kind = 'none' | 'loopback' (this PC) |
---'coop' (the launcher's co-op visit) | 'remote' (any other) }. Worked out once a load (lib/serverprofile).
function M.identity()
    if ident then return ident; end
    local okLine, line = pcall(M.commandLine);
    local host = okLine and M.serverIn(line) or nil;
    local kind;
    if not host then
        kind = 'none';
    elseif M.isLoopback(host) then
        kind = 'loopback';
    else
        local coop = M.coopHost();
        kind = (coop and coop == host) and 'coop' or 'remote';
    end
    ident = { host = host, kind = kind };
    return ident;
end

---true and where, or false and why not. Worked out once a load.
function M.check()
    if cached then return cached[1], cached[2]; end
    local kind = M.identity().kind;
    local ok, why;
    if kind == 'none' then
        ok, why = false, 'the game was not started with a --server address (the live game starts without one), ' ..
            'so this is not an XI: Forever Offline world';
    elseif kind == 'loopback' then
        ok, why = true, 'your own world on this PC';
    elseif kind == 'coop' then
        ok, why = true, 'a co-op visit set up by the XI: Forever Offline launcher';
    else
        ok, why = false, 'this game plays on another server, not your own XI: Forever Offline world or a co-op ' ..
            'visit set up by its launcher';
    end
    cached = { ok, why };
    return ok, why;
end

---Forgets the answer (tests; a reload of the add-on starts fresh anyway).
function M.reset() cached, ident = nil, nil; end

return M;
