--[[
* XIHQ - Shift-JIS (the game's text) <-> UTF-8 (ImGui's text), through Windows (and lib/xichars for the
* game's own codes Windows doesn't know).
--]]

local ffi = require('ffi');

pcall(ffi.cdef, [[
int MultiByteToWideChar(uint32_t CodePage, uint32_t dwFlags, const char* lpMultiByteStr, int cbMultiByte, wchar_t* lpWideCharStr, int cchWideChar);
int WideCharToMultiByte(uint32_t CodePage, uint32_t dwFlags, const wchar_t* lpWideCharStr, int cchWideChar, char* lpMultiByteStr, int cbMultiByte, const char* lpDefaultChar, int* lpUsedDefaultChar);
]]);

local CP_SJIS, CP_UTF8 = 932, 65001;
local M = {};

local function convert(s, from, to)
    if s == nil or s == '' or not s:find('[\128-\255]') then return s or ''; end
    local wlen = ffi.C.MultiByteToWideChar(from, 0, s, #s, nil, 0);
    if wlen <= 0 then return s; end
    local wbuf = ffi.new('wchar_t[?]', wlen);
    ffi.C.MultiByteToWideChar(from, 0, s, #s, wbuf, wlen);
    local len = ffi.C.WideCharToMultiByte(to, 0, wbuf, wlen, nil, 0, nil, nil);
    if len <= 0 then return s; end
    local buf = ffi.new('char[?]', len);
    ffi.C.WideCharToMultiByte(to, 0, wbuf, wlen, buf, len, nil, nil);
    return ffi.string(buf, len);
end

local xichars = require('lib.xichars');
local function fromSjis(s) return convert(s, CP_SJIS, CP_UTF8); end

---The game's text to UTF-8: CP932, and the game's own codes past it (lib/xichars: curly quotes and such).
function M.sjis_to_utf8(s)
    if s == nil or s == '' then return s or ''; end
    return xichars.decode(s, fromSjis);
end
function M.utf8_to_sjis(s) return convert(s, CP_UTF8, CP_SJIS); end

local shown, nShown = {}, 0;

---Any text as XIHQ draws it: the game's Shift-JIS left in it decoded (Ashita gives item and key item names
---and descriptions so) and the characters the fonts lack in plain forms (lib/xichars mend, fold). Text that
---is ASCII, or UTF-8 with nothing to fold, comes back as it is.
function M.display(s)
    if type(s) ~= 'string' or not s:find('[\128-\255]') then return s; end
    local hit = shown[s];
    if hit then return hit; end
    local ok, out = pcall(function () return xichars.fold(xichars.mend(s, M.sjis_to_utf8)); end);
    if not ok or type(out) ~= 'string' then out = s; end
    if nShown >= 4000 then shown, nShown = {}, 0; end
    shown[s], nShown = out, nShown + 1;
    return out;
end

return M;
