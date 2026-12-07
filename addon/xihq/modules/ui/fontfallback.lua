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

---Merges the fallbacks into font (once per font). Returns how many were merged.
---@param font userdata An ImFont from AddFontFromFileTTF.
---@param files string[]? the fallback files (lib/sysfonts.fallbacks by default)
function M.add(font, files)
    if font == nil or M.failed or M.done[font] then return 0; end
    M.done[font] = true;
    local okIO, io = pcall(imgui.GetIO);
    local atlas = okIO and io and io.Fonts;
    if not atlas then return 0; end
    files = files or require('lib.sysfonts').fallbacks();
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
    debug.log('fonts: %d fallback typeface(s) merged', n);
    return n;
end

return M;
