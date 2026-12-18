--[[
* XIHQ - carries settings over from the add-on's old name. Before 0.9.0, XIHQ was called xifui: its
* settings lived in Ashita\config\addons\xifui (each character's settings, the imported XIV look in xiv\,
* your themes in themes\) and its command was /xifui.
*
* M.copyFolder: on load, before the settings are read, if the old folder is there and the new one isn't,
* the old one is copied (never moved: it stays as it was) into Ashita\config\addons\xihq. The copy goes to
* a folder beside it first and takes the new name only once every file is in, so a copy cut short is done
* again next time rather than taken for the settings.
* M.renameKeys: two names inside the settings followed the add-on's: the on/off key's control id
* (keys.binds) and the XIHQ Configuration window's id (ui.windows, ui.hud_layouts).
* Pure Lua with Ashita's file calls passed in, so tests can run it, and it works under Wine.
--]]

local M = {};

M.OLD = 'xifui';
M.NEW = 'xihq';

local function join(a, b)
    if a:sub(-1) == '\\' or a:sub(-1) == '/' then return a .. b; end
    return a .. '\\' .. b;
end

local function copyFile(from, to)
    local i = io.open(from, 'rb');
    if not i then return false; end
    local data = i:read('*a');
    i:close();
    local o = io.open(to, 'wb');
    if not o then return false; end
    local ok = o:write(data) ~= nil;
    o:close();
    return ok;
end

---Copies the folder from into to, every file and folder in it. Returns the files copied, or nil and why.
---@param fs table { exists, is_dir, list (names in a folder), mkdir, copy (optional) }
local function copyTree(fs, from, to, count)
    if not fs.mkdir(to) and not fs.exists(to) then return nil, 'could not make ' .. to; end
    local names = fs.list(from);
    if not names then return nil, 'could not read ' .. from; end
    for _, name in ipairs(names) do
        local src, dst = join(from, name), join(to, name);
        if fs.is_dir(src) then
            local n, err = copyTree(fs, src, dst, 0);
            if not n then return nil, err; end
            count = count + n;
        else
            -- a listing may give a name inside a folder (sub\file): make its folder first
            local dir = dst:match('^(.*)[\\/][^\\/]+$');
            if dir and not fs.exists(dir) then fs.mkdir(dir); end
            if not (fs.copy or copyFile)(src, dst) then return nil, 'could not copy ' .. src; end
            count = count + 1;
        end
    end
    return count;
end

---A folder's names (files and folders) through kernel32's FindFirstFileA, which Wine has too: Ashita's
---get_directory lists files only.
local function listFolder(path)
    local ffi = require('ffi');
    pcall(ffi.cdef, [[
        typedef struct { uint32_t lo; uint32_t hi; } xihq_filetime;
        typedef struct {
            uint32_t attrs; xihq_filetime created, accessed, written;
            uint32_t sizeHigh, sizeLow, reserved0, reserved1;
            char name[260]; char altName[14];
        } xihq_find_data;
        void* __stdcall xihq_rn_FindFirstFileA(const char* pattern, xihq_find_data* data) __asm__("FindFirstFileA");
        int __stdcall xihq_rn_FindNextFileA(void* find, xihq_find_data* data) __asm__("FindNextFileA");
        int FindClose(void* find);
    ]]);
    local k32 = ffi.C;
    local data = ffi.new('xihq_find_data');
    local h = k32.xihq_rn_FindFirstFileA(join(path, '*'), data);
    if h == nil or ffi.cast('intptr_t', h) == -1 then return nil; end
    local out = {};
    repeat
        local name = ffi.string(data.name);
        if name ~= '.' and name ~= '..' then out[#out + 1] = name; end
    until k32.xihq_rn_FindNextFileA(h, data) == 0;
    k32.FindClose(h);
    return out;
end

---Ashita's file calls (ashita.fs), as copyFolder wants them.
function M.ashitaFs()
    local f = ashita.fs;
    return {
        exists = f.exists,
        is_dir = function (p) return listFolder(p) ~= nil; end,   -- a file has no listing
        list = listFolder,
        mkdir = f.create_directory,
        rename = f.rename,
        remove = f.remove,
    };
end

---Copies config\addons\xifui to config\addons\xihq when only the old one is there.
---Returns 'copied', n (files) | 'none' (nothing to do) | 'failed', why.
---@param base string Ashita's config\addons\ folder
---@param fs table? as M.ashitaFs gives (tests pass their own)
function M.copyFolder(base, fs)
    fs = fs or M.ashitaFs();
    local old, new = join(base, M.OLD), join(base, M.NEW);
    if fs.exists(new) or not fs.exists(old) or not fs.is_dir(old) then return 'none'; end
    local tmp = new .. '.copying';
    local n, err = copyTree(fs, old, tmp, 0);
    if not n then return 'failed', err; end
    if not fs.rename(tmp, new) then return 'failed', 'could not rename ' .. tmp .. ' to ' .. new; end
    return 'copied', n;
end

---Where ImGui last had the chat window under its old id (Ashita\config\imgui.ini, [Window][###xifui_chat]),
---when it has nothing yet for the new one: { x, y, w, h }, or nil.
function M.chatBox(ini)
    if type(ini) ~= 'string' then return nil; end
    local function section(id)
        local s = ini:find('[Window][###' .. id .. ']', 1, true);
        if not s then return nil; end
        local body = ini:sub(s):match('^[^\n]*\n(.-)\n%s*%[') or ini:sub(s):match('^[^\n]*\n(.*)$') or '';
        return body;
    end
    if section(M.NEW .. '_chat') then return nil; end
    local body = section(M.OLD .. '_chat');
    if not body then return nil; end
    local x, y = body:match('Pos=(%-?%d+),(%-?%d+)');
    local w, h = body:match('Size=(%d+),(%d+)');
    if not (x and y and w and h) then return nil; end
    return { x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h) };
end

---Moves t[old] to t[new] when only the old one is set. True when it moved.
local function move(t, old, new)
    if type(t) ~= 'table' then return false; end
    local v = rawget(t, old);
    if v == nil then return false; end
    if rawget(t, new) == nil then rawset(t, new, v); end
    rawset(t, old, nil);
    return true;
end

---The on/off key's control id and the Configuration window's id under their old names, in one
---character's settings. True when anything changed (so the settings want saving).
function M.renameKeys(s)
    if type(s) ~= 'table' then return false; end
    local changed = false;
    local keys = rawget(s, 'keys');
    if type(keys) == 'table' then
        changed = move(rawget(keys, 'binds'), M.OLD .. '_toggle', M.NEW .. '_toggle') or changed;
    end
    local ui = rawget(s, 'ui');
    if type(ui) == 'table' then
        changed = move(rawget(ui, 'windows'), M.OLD .. 'config', M.NEW .. 'config') or changed;
        local layouts = rawget(ui, 'hud_layouts');
        if type(layouts) == 'table' then
            for _, l in pairs(layouts) do changed = move(l, M.OLD .. 'config', M.NEW .. 'config') or changed; end
        end
    end
    return changed;
end

return M;
