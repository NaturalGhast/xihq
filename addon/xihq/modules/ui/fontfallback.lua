--[[
* XIHQ - symbols the main typeface lacks (♪ ★ ♂ ◆ ① and such in the game's text): the fallback typefaces
* (lib/sysfonts: Segoe UI Symbol and a Japanese one, or the Linux system's) merged into an ImGui font, so ImGui
* draws them instead of its "?" box.
--]]

local imgui = require('imgui');
local debug = require('lib.debug');

local M = { done = {}, failed = false };

-- The ways Ashita's Lua may build an ImFontConfig (a sol usertype).
local function newConfig()
    local makers = {
        function () return ImFontConfig.new(); end,
        function () return ImFontConfig(); end,
        function () return imgui.ImFontConfig.new(); end,
        function () return imgui.ImFontConfig(); end,
    };
    for _, mk in ipairs(makers) do
        local ok, cfg = pcall(mk);
        if ok and cfg ~= nil and type(cfg) ~= 'table' then return cfg; end
    end
    return nil;
end
M.newConfig = newConfig;

-- What the log says of a font: its name, and whether it has ♪ (a symbol) and テ (Japanese).
local PROBES = { { 0x266A, 'note' }, { 0x30C6, 'te' } };
local function describe(font)
    local okN, name = pcall(function () return font:GetDebugName(); end);
    local has = {};
    for _, p in ipairs(PROBES) do
        local okG, yes = pcall(function () return font:IsGlyphInFont(p[1]); end);
        has[#has + 1] = ('%s %s'):format(p[2], okG and tostring(yes) or '?');
    end
    return ('%s (%s)'):format(okN and tostring(name) or '?', table.concat(has, ', '));
end
M.describe = describe;

---Merges the fallbacks into font (once per font). Returns how many were merged.
---@param font userdata An ImFont from AddFontFromFileTTF.
---@param files string[]? the fallback files (lib/sysfonts.fallbacks by default)
function M.add(font, files)
    if font == nil or M.failed or M.done[font] then return 0; end
    M.done[font] = true;
    local okIO, io = pcall(imgui.GetIO);
    local atlas = okIO and io and io.Fonts;
    if not atlas then debug.log('fonts: no font atlas; nothing merged'); return 0; end
    files = files or require('lib.sysfonts').fallbacks();
    debug.log('fonts: merging %d fallback(s) [%s] into %s', #files, table.concat(files, '; '), describe(font));
    local n = 0;
    for _, file in ipairs(files) do
        local cfg = newConfig();
        if not cfg then
            M.failed = true;
            debug.log('fonts: no ImFontConfig here; symbols the font lacks stay boxes');
            break;
        end
        local ok, err = pcall(function ()
            cfg.MergeMode = true;
            cfg.DstFont = font;
            return atlas:AddFontFromFileTTF(file, 32, cfg);
        end);
        if ok then n = n + 1; else debug.log('fonts: %s not merged: %s', file, tostring(err)); end
    end
    debug.log('fonts: %d fallback typeface(s) merged; now %s', n, describe(font));
    return n;
end

return M;
