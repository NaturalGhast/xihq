--[[
* XIHQ - the game's own gamepad option (padmode000), read only: without it the game reads no pad, nor does XIHQ.
* Ashita's boot config ([ffxi.registry] padmode000) wins when it's set; -1 there leaves the game's registry value,
* written by FINAL FANTASY XI Config. Its fields: gamepad, force feedback, sliders, hat switches, in background,
* XInput (1 on, 0 off). Works under Wine (its registry).
--]]

local M = {};

M.OFF = "The game's gamepad option is off, so it reads no pad. Turn on Enable Gamepad in FINAL FANTASY XI Config, "
    .. "or set padmode000 in Ashita's boot config, then restart the game.";
M.NO_XINPUT = "The game's XInput option is off: Xbox-style pads won't work. Turn it on in FINAL FANTASY XI Config, "
    .. "or set padmode000's last value to 1 in Ashita's boot config, then restart the game.";

-- The PlayOnline key by Ashita's language setting (ashita.language playonline): 1 JP, 2 US, 3 EU.
M.KEYS = { [1] = 'PlayOnline', [2] = 'PlayOnlineUS', [3] = 'PlayOnlineEU' };

M.sys = {
    -- [ffxi.registry] padmode000 of the boot config the game started with; nil when unreadable
    boot = function ()
        local cm = AshitaCore:GetConfigurationManager();
        return cm:GetString('boot', 'ffxi.registry', 'padmode000');
    end,
    lang = function ()
        return AshitaCore:GetConfigurationManager():GetInt32('boot', 'ashita.language', 'playonline', 2);
    end,
    registry = function (keyName) return M.regString(keyName, 'padmode000'); end,
};

---"1,1,0,0,1,1" -> { gamepad = true, xinput = true }; nil when it isn't a padmode000.
function M.parse(v)
    if type(v) ~= 'string' then return nil; end
    local f = {};
    for n in v:gmatch('%-?%d+') do f[#f + 1] = tonumber(n); end
    if #f < 6 then return nil; end
    return { gamepad = f[1] == 1, xinput = f[6] == 1 };
end

local ffiReady;
---A REG_SZ under HKLM\SOFTWARE\<keyName>\SquareEnix\FinalFantasyXI (the game's 32-bit view); nil when missing.
function M.regString(keyName, value)
    local ffi = require('ffi');
    if ffiReady == nil then
        ffiReady = pcall(ffi.cdef, [[
            int32_t RegGetValueA(void *hkey, const char *lpSubKey, const char *lpValue, uint32_t dwFlags,
                uint32_t *pdwType, void *pvData, uint32_t *pcbData);
        ]]) or true;
    end
    local ok, adv = pcall(ffi.load, 'advapi32');
    if not ok then return nil; end
    local HKLM = ffi.cast('void*', ffi.cast('intptr_t', 0x80000002));
    local buf, size = ffi.new('char[256]'), ffi.new('uint32_t[1]', 256);
    local okC, r = pcall(adv.RegGetValueA, HKLM, 'SOFTWARE\\' .. keyName .. '\\SquareEnix\\FinalFantasyXI', value,
        0x00000002, nil, buf, size);   -- RRF_RT_REG_SZ
    if not okC or tonumber(r) ~= 0 then return nil; end
    return ffi.string(buf);
end

---The game's option as it starts: { gamepad, xinput, from = 'boot config' | 'registry' }; nil when unknown.
function M.read()
    local okB, b = pcall(M.sys.boot);
    local mode = okB and M.parse(b) or nil;
    if mode then mode.from = 'boot config'; return mode; end
    local okL, lang = pcall(M.sys.lang);
    local first = okL and M.KEYS[tonumber(lang) or 2] or 'PlayOnlineUS';
    local order = { first };
    for _, k in ipairs({ 'PlayOnlineUS', 'PlayOnline', 'PlayOnlineEU' }) do if k ~= first then order[#order + 1] = k; end end
    for _, k in ipairs(order) do
        local okR, v = pcall(M.sys.registry, k);
        mode = okR and M.parse(v) or nil;
        if mode then mode.from = 'registry'; return mode; end
    end
    return nil;
end

local cached, done;
---What's wrong with the game's option for a pad (M.OFF or M.NO_XINPUT), nil when it's fine or unknown. Read once.
function M.problem()
    if not done then done, cached = true, M.read(); end
    if not cached then return nil; end
    if not cached.gamepad then return M.OFF; end
    if not cached.xinput then return M.NO_XINPUT; end
    return nil;
end

function M.reset() done, cached = nil, nil; end

return M;
