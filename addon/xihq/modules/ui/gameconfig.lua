--[[
* XIHQ - the game's own settings (what its Config menu changes), read and set through the game's own
* functions, as atom0s's config add-on does (same signatures; ids from its README).
*
* get(id) is the game's GetConfig; set(id, v) its SetConfig, which runs the setting's callbacks so the game
* acts on the change at once and keeps it with its other settings. A value is clamped to the setting's own
* range (from its entry) before it's set. Nothing here writes game memory directly.
--]]

local debug = require('lib.debug');
local ffi   = require('ffi');

pcall(ffi.cdef, [[
    typedef int32_t (__cdecl* xihq_get_config_t)(int32_t);
    typedef int32_t (__cdecl* xihq_set_config_t)(int32_t, int32_t);
    typedef int32_t (__fastcall* xihq_config_entry_t)(int32_t, int32_t, int32_t);
    typedef int32_t (__cdecl* xihq_auto_offline_t)(int32_t);
    typedef struct xihq_config_subject {
        uintptr_t vtable;
        uint32_t  key;
        int32_t   value;
        uint32_t  kind;
        char      pol[8];
        int32_t   min;
        int32_t   max;
        int32_t   def;
        uintptr_t callbacks;
        int32_t   proc;
    } xihq_config_subject;
]]);

local M = { backend = nil, tried = false, why = nil };

-- Finds the game's functions once. A test can set M.backend = { get, set, info, offline } instead.
local function load()
    if M.backend or M.tried then return M.backend; end
    M.tried = true;
    local ok, err = pcall(function ()
        local find = ashita.memory.find;
        local gp = find(0, 0, '8B0D????????85C974??8B44240450E8????????C383C8FFC3', 0, 0);
        local sp = find(0, 0, '85C974??8B4424088B5424045052E8????????C383C8FFC3', -6, 0);
        local ip = find(0, 0, '8B490485C974108B4424048D14808D04508D0481C2040033C0C20400', 0, 0);
        local op = find(0, 0, '568B74240885F674??B889888888F7EE', 0, 0);
        if not gp or gp == 0 or not sp or sp == 0 or not ip or ip == 0 then error('signatures not found'); end
        local get = ffi.cast('xihq_get_config_t', gp);
        local set = ffi.cast('xihq_set_config_t', sp);
        local info = ffi.cast('xihq_config_entry_t', ip);
        local offline = (op and op ~= 0) and ffi.cast('xihq_auto_offline_t', op) or nil;
        local this = ffi.cast('uint32_t**', gp + 2)[0][0];
        if this == 0 then error('settings object not found'); end
        M.backend = {
            get = function (id) return tonumber(get(id)); end,
            set = function (id, v) return tonumber(set(id, v)); end,
            info = function (id)
                local p = info(this, 0, id);
                if p == 0 then return nil; end
                local e = ffi.cast('xihq_config_subject*', p);
                return { min = tonumber(e.min), max = tonumber(e.max), def = tonumber(e.def), kind = tonumber(e.kind) };
            end,
            offline = offline and function (v) offline(v); end or nil,
            setAt = tonumber(sp),
        };
    end);
    if not ok then
        M.why = tostring(err);
        debug.log('gameconfig: %s', M.why);
    end
    return M.backend;
end

---Where the game's SetConfig is (__cdecl (id, value)), for a call made on the game's own thread (lib/cursorback).
function M.setAddress()
    local b = load();
    return b and b.setAt or nil;
end

---Whether the game's settings can be reached.
function M.ready() return load() ~= nil; end

local infos = {};
---A setting's range and default: { min, max, def } (nil if unknown).
function M.info(id)
    local b = load();
    if not b then return nil; end
    if infos[id] == nil then
        local ok, i = pcall(b.info, id);
        infos[id] = (ok and i) or false;
    end
    return infos[id] or nil;
end

---A setting's value (nil when it can't be read).
function M.get(id)
    local b = load();
    if not b then return nil; end
    local ok, v = pcall(b.get, id);
    return ok and v or nil;
end

local function clamp(id, v)
    local i = M.info(id);
    if not i then return v; end
    -- a max of -1 means "no max" (bit fields, colours)
    if i.max ~= -1 and i.min <= i.max then v = math.max(i.min, math.min(i.max, v)); end
    return v;
end

---Sets a setting (clamped to its range). Returns true when it holds the value afterwards.
function M.set(id, v)
    local b = load();
    if not b then return false; end
    v = math.floor(tonumber(v) or 0);
    if v > 0x7FFFFFFF then v = v - 0x100000000; end   -- colours (0x80RRGGBB) are int32 to the game
    v = clamp(id, v);
    local was = M.get(id);
    if was == v then return true; end
    local ok, err = pcall(b.set, id, v);
    if not ok then debug.log('gameconfig: set %d failed: %s', id, tostring(err)); return false; end
    -- auto-disconnect: the game's timer is set apart from the value
    if id == 65 and b.offline then pcall(b.offline, v); end
    debug.log('gameconfig: %d = %d (was %s)', id, v, tostring(was));
    return M.get(id) == v;
end

---A bit of a bit-field setting.
function M.bit(id, n)
    local v = M.get(id);
    if v == nil then return nil; end
    return bit.band(v, bit.lshift(1, n)) ~= 0;
end

function M.setBit(id, n, on)
    local v = M.get(id) or 0;
    if on then v = bit.bor(v, bit.lshift(1, n)); else v = bit.band(v, bit.bnot(bit.lshift(1, n))); end
    return M.set(id, v);
end

return M;
