--[[
* XIHQ - symbols the main typeface lacks (♪ ★ ♂ ◆ ① and such in the game's text): the fallback typefaces
* (lib/sysfonts: Segoe UI Symbol and a Japanese one, or the Linux system's) merged into an ImGui font, so ImGui
* draws them instead of its "?" box.
*
* A merge needs an ImFontConfig, and Ashita's Lua can't make one (its ImGui types have no constructors). The
* font's own first source is one: ImGui copies the config it is given as the call begins, so that source is
* set to merge into the font for the call and put back right after. (The copy brings the source's data and
* loader pointers along; ImGui sets both anew for the file it reads.)
--]]

local imgui = require('imgui');
local debug = require('lib.debug');

local M = { done = {} };

-- The ways Ashita's Lua might build an ImFontConfig, if a later Ashita gives it one.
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

---A font's first source (an ImFontConfig), or nil.
local function firstSource(font)
    local okS, list = pcall(function () return font.Sources; end);
    if not okS or list == nil then return nil; end
    for _, i in ipairs({ 1, 0 }) do
        local ok, src = pcall(function () return list[i]; end);
        if ok and src ~= nil and type(src) ~= 'table' and type(src) ~= 'number' then return src; end
    end
    return nil;
end
M.firstSource = firstSource;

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

---Adds file to font through cfg set to merge into it; a borrowed cfg (keep) gets its own values back after.
local function mergeOne(atlas, font, file, cfg, keep)
    local was;
    if keep then
        local ok, m, d, n = pcall(function () return cfg.MergeMode, cfg.DstFont, cfg.FontNo; end);
        if not ok then return false, 'its source can\'t be read: ' .. tostring(m); end
        was = { m, d, n };
    end
    local ok, err = pcall(function ()
        cfg.MergeMode = true;
        cfg.DstFont = font;
        cfg.FontNo = 0;   -- the first typeface in a .ttc
        return atlas:AddFontFromFileTTF(file, 32, cfg);
    end);
    if keep then
        local okR, errR = pcall(function () cfg.MergeMode, cfg.DstFont, cfg.FontNo = was[1], was[2], was[3]; end);
        if not okR then debug.log('fonts: the borrowed source not put back: %s', tostring(errR)); end
    end
    return ok, err;
end

---Merges the fallbacks into font (once per font). Returns how many were merged.
---@param font userdata An ImFont from AddFontFromFileTTF.
---@param files string[]? the fallback files (lib/sysfonts.fallbacks by default)
function M.add(font, files)
    if font == nil or M.done[font] then return 0; end
    M.done[font] = true;
    local okIO, io = pcall(imgui.GetIO);
    local atlas = okIO and io and io.Fonts;
    if not atlas then debug.log('fonts: no font atlas; nothing merged'); return 0; end
    files = files or require('lib.sysfonts').fallbacks();
    debug.log('fonts: merging %d fallback(s) [%s] into %s', #files, table.concat(files, '; '), describe(font));
    local n = 0;
    for _, file in ipairs(files) do
        local cfg, keep = newConfig(), false;
        if not cfg then cfg, keep = firstSource(font), true; end
        if not cfg then
            debug.log('fonts: no ImFontConfig to merge with (none made, the font has no source); %s left out', file);
        else
            local ok, err = mergeOne(atlas, font, file, cfg, keep);
            if ok then n = n + 1; else debug.log('fonts: %s not merged: %s', file, tostring(err)); end
        end
    end
    debug.log('fonts: %d fallback typeface(s) merged; now %s', n, describe(font));
    return n;
end

return M;
