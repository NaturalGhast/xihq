--[[
* XIHQ - windows of other add-ons that XIHQ's ImGui can't see: their clicks left to them.
*
* XIris (a d3d8.dll renderer) draws its settings panel itself from 1.0.9, in its own ImGui at its Present, above
* Ashita's. io.WantCaptureMouse never says the mouse is over it, so XIHQ took its clicks as the world's (the camera
* holds a left press back, a click on nobody is kept from the game, a right press is kept from the game in the
* field): the panel got none (GitHub #8). Its mouse is read from the game's messages after Ashita's mouse event
* (1.0.10 on: a filter on the game's PeekMessageA; 1.0.9: a subclass of the game's window).
*
* XIris tells whether its panel has the mouse the way its own Windower add-on asks it to: the command
* "panel mouse-file" (its export xi12_look_command), and then a file it keeps, "1" while its ImGui wants the mouse
* and "0" when not. A press made while it says "1" is left alone, its release with it, and the wheel; the panel then
* reads its buttons itself (GetAsyncKeyState), whatever else had them. Every XIris with a panel of its own has the
* command (1.0.9 on). The file: look-command-<pid>.txt.mouse, beside d3d8.dll up to 1.0.14, in
* <d3d8.dll's folder>\xiris\commands\ from 1.0.15 (named in the process's XIRIS_DIR and XIRIS_GAME): each place is
* looked at until one has it. XIris up to 1.0.8 has no panel of its own (it answers the command 0): its panel is an
* Ashita ImGui window, whose clicks XIHQ leaves alone already (io.WantCaptureMouse).
*
* An XIris with a panel that never makes the file: the player is told once to update it.
*
* Nothing is written to the game's memory; with no XIris (no d3d8.dll export) none of it runs.
--]]

local ffi = require('ffi');

local M = {
    kept = {},          -- button ('l', 'r', 'm') -> true: its press was another add-on's, so is its release
    found = nil,        -- XIris's export found (the call), or nil
    paths = nil,        -- the places its mouse file may be
    path = nil,         -- the place it was seen (only that one read from then on)
    taken = false,      -- the file's last word: true while the panel has the mouse
    readAt = -1e9,      -- when the file was last read
    seenAt = -1e9,      -- when the file was last there
    sentAt = -1e9,      -- when "panel mouse-file" was last sent
    lookedAt = -1e9,    -- when XIris was last looked for
    sends = 0,          -- sent with no file seen since
    noPanel = false,    -- XIris answered 0: no panel of its own (up to 1.0.8)
    told = false,       -- the player told to update XIris
};

M.LOOK_EVERY = 5;      -- seconds between looks for XIris (it may load after XIHQ)
M.RESEND = 2;          -- seconds with no file before the command goes again (XIris drops it with its device)
M.TRIES = 5;           -- sends with no file before slowing down (and telling the player)
M.SLOW = 60;           -- seconds between sends after that
M.NO_PANEL = 30;       -- seconds between asks of an XIris that said it has no panel (or wasn't ready)
M.READ_EVERY = 0.1;    -- seconds a read is good for, where a fresh one isn't asked for (the cursor, each frame)
M.TELL = "XIris's panel may not take clicks while XIHQ runs: update XIris.";

local PRESS = { [0x201] = 'l', [0x203] = 'l', [0x204] = 'r', [0x206] = 'r', [0x207] = 'm', [0x209] = 'm' };
local RELEASE = { [0x202] = 'l', [0x205] = 'r', [0x208] = 'm' };
local WHEEL = { [0x20A] = true, [0x20E] = true };
local MOVE = 0x200;

pcall(ffi.cdef, [[
void* xihq_ov_GetModuleHandleA(const char* name) __asm__("GetModuleHandleA");
void* xihq_ov_GetProcAddress(void* module, const char* name) __asm__("GetProcAddress");
uint32_t xihq_ov_GetModuleFileNameA(void* module, char* out, uint32_t size) __asm__("GetModuleFileNameA");
uint32_t xihq_ov_GetEnvironmentVariableA(const char* name, char* out, uint32_t size) __asm__("GetEnvironmentVariableA");
uint32_t xihq_ov_GetCurrentProcessId(void) __asm__("GetCurrentProcessId");
]]);

local function env(name)
    local buf = ffi.new('char[?]', 1024);
    local n = ffi.C.xihq_ov_GetEnvironmentVariableA(name, buf, 1024);
    if n == 0 or n >= 1024 then return nil; end
    return ffi.string(buf, n);
end

local function slash(dir) return dir:find('[\\/]$') and dir or (dir .. '\\'); end

---The places XIris's mouse file may be, for its folder (d3d8.dll's, nil: unknown), XIRIS_DIR (nil: not set) and
---the game's id: XIRIS_DIR's first, then beside d3d8.dll (up to 1.0.14), then xiris\commands\ (1.0.15 on).
function M.places(folder, dir, game)
    local name = 'look-command-' .. game .. '.txt.mouse';
    local list, seen = {}, {};
    local function add(d)
        if not d then return; end
        local p = slash(d) .. name;
        if not seen[p:lower()] then seen[p:lower()] = true; list[#list + 1] = p; end
    end
    add(dir);
    add(folder);
    if folder then add(slash(folder) .. 'xiris\\commands'); end
    return list;
end

-- In a table tests replace.
M.sys = {
    now = os.clock,
    ---XIris's command export (a function of one string, returning a number), or nil.
    find = function ()
        local mod = ffi.C.xihq_ov_GetModuleHandleA('d3d8.dll');
        if mod == nil then return nil; end
        local p = ffi.C.xihq_ov_GetProcAddress(mod, 'xi12_look_command');
        if p == nil then p = ffi.C.xihq_ov_GetProcAddress(mod, '_xi12_look_command'); end
        if p == nil then return nil; end
        local f = ffi.cast('int (__cdecl *)(const char*)', p);
        return function (s) return tonumber(f(s)); end;
    end,
    ---The places its mouse file may be (M.places).
    paths = function ()
        local folder;
        local mod = ffi.C.xihq_ov_GetModuleHandleA('d3d8.dll');
        if mod ~= nil then
            local buf = ffi.new('char[?]', 1024);
            local n = ffi.C.xihq_ov_GetModuleFileNameA(mod, buf, 1024);
            if n > 0 and n < 1024 then folder = ffi.string(buf, n):match('^(.*)[\\/][^\\/]*$'); end
        end
        local game = env('XIRIS_GAME') or tostring(ffi.C.xihq_ov_GetCurrentProcessId());
        return M.places(folder, env('XIRIS_DIR'), game);
    end,
    ---The file's first byte; nil when it can't be read (not there, or being written).
    read = function (path)
        local f = io.open(path, 'rb');
        if not f then return nil; end
        local c = f:read(1);
        f:close();
        return c or '';
    end,
    log = function (fmt, ...) pcall(function (...) require('lib.debug').log(fmt, ...); end, ...); end,
    say = function (text) print(require('chat').header('XIHQ'):append(require('chat').message(text))); end,
};

local function read(now)
    M.readAt = now;
    local list = M.path and { M.path } or M.paths or {};
    for _, p in ipairs(list) do
        local ok, c = pcall(M.sys.read, p);
        if ok and c ~= nil then
            if M.path ~= p then M.path = p; M.sys.log('overlays: XIris says when its panel has the mouse (%s)', p); end
            M.seenAt, M.sends = now, 0;
            M.taken = c == '1';
            return M.taken;
        end
    end
    return M.taken;
end

---Each frame: XIris looked for, asked for its mouse file (again, once its device dropped it).
function M.poll()
    local now = M.sys.now();
    if not M.found then
        if now - M.lookedAt < M.LOOK_EVERY then return; end
        M.lookedAt = now;
        local ok, f = pcall(M.sys.find);
        if not ok or not f then return; end
        local okP, list = pcall(M.sys.paths);
        if not okP or type(list) ~= 'table' or #list == 0 then return; end
        M.found, M.paths = f, list;
        M.sys.log('overlays: XIris found');
    end
    if now - M.seenAt < M.RESEND then return; end
    -- read where a file can be: its place once seen, or just after an ask (never while it says it has no panel)
    if not M.noPanel and now - M.readAt >= M.READ_EVERY and (M.path or now - M.sentAt < M.RESEND) then read(now); end
    if now - M.seenAt < M.RESEND then return; end
    M.taken = false;   -- no file: nothing said
    local wait = M.noPanel and M.NO_PANEL or (M.sends >= M.TRIES and M.SLOW or M.RESEND);
    if now - M.sentAt < wait then return; end
    if M.sends >= M.TRIES and not M.noPanel and not M.told then
        M.told = true;
        M.sys.log('overlays: XIris has a panel but never said when it has the mouse (%d asks)', M.sends);
        pcall(M.sys.say, M.TELL);
    end
    M.sentAt = now;
    local ok, r = pcall(M.found, 'panel mouse-file');
    if ok and r == 0 then
        -- no panel of its own (XIris up to 1.0.8: its panel is Ashita's ImGui), or not ready yet: asked seldom
        if not M.noPanel then M.sys.log('overlays: this XIris has no panel of its own'); end
        M.noPanel = true;
        return;
    end
    M.noPanel = false;
    M.sends = M.sends + 1;
end

---Whether another add-on's window has the mouse now. fresh: read now (a press), else a read M.READ_EVERY old does.
---No file read where none can be: no XIris, no panel of its own, or (the cursor's ask) no file seen yet.
function M.hasMouse(fresh)
    if not M.found or M.noPanel then return false; end
    if not fresh and not M.path then return false; end
    local now = M.sys.now();
    if fresh or now - M.readAt >= M.READ_EVERY then return read(now); end
    return M.taken;
end

---A window mouse message: true when it is another add-on's (XIHQ leaves it be: not blocked, not acted on). A press
---made while that add-on has the mouse, the release of such a press, the wheel over it, and moves while such a press
---is held.
function M.takes(msg)
    local b = PRESS[msg];
    if b then
        local t = M.hasMouse(true) == true;
        M.kept[b] = t or nil;
        return t;
    end
    b = RELEASE[msg];
    if b then
        if M.kept[b] then M.kept[b] = nil; return true; end
        return false;
    end
    if WHEEL[msg] then return M.hasMouse(true) == true; end
    if msg == MOVE then return next(M.kept) ~= nil; end
    return false;
end

return M;
