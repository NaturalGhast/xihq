--[[
* XIHQ - symbols the main typeface lacks (♪ ★ ♂ ◆ ① and such in the game's text): the fallback typefaces
* (lib/sysfonts: Segoe UI Symbol and a Japanese one, or the Linux system's) merged into an ImGui font, so ImGui
* draws them instead of its "?" box.
*
* A merge needs an ImFontConfig, and Ashita's Lua can't make one (its ImGui types have no constructors). The
* font's own first source is one: ImGui copies the config it is given as the call begins, so that source can
* be set to merge into the font for the call and put back after. The call adds a source to the atlas's list,
* which may move the list in memory: the source is read again to be put back, never through the old pointer
* (writing there, 23950c9, crashed the Addons plugin). Still on trial: only with the marker file
* config\addons\xihq\font-merge-test there. Without it, fonts without the fallbacks draw boxes for them.
--]]

local imgui = require('imgui');
local debug = require('lib.debug');

local M = { done = {} };

---Borrowing a font's source to merge with: only with the trial marker there (see above).
function M.borrowOn()
    if M.borrow ~= nil then return M.borrow; end
    local ok, path = pcall(function () return AshitaCore:GetInstallPath() .. 'config\\addons\\xihq\\font-merge-test'; end);
    local f = ok and io.open(path, 'r');
    if f then f:close(); end
    M.borrow = f and true or false;
    return M.borrow;
end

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

---Adds file to font through cfg set to merge into it. A borrowed cfg (keep: the font's own first source) gets
---its own values back after, written to the source as read again (the call may have moved it), never to cfg.
local function mergeOne(atlas, font, file, cfg, keep)
    local was;
    if keep then
        local ok, m, d, n = pcall(function () return cfg.MergeMode, cfg.DstFont, cfg.FontNo; end);
        if not ok then return false, 'its source can\'t be read: ' .. tostring(m); end
        was = { m, d, n };
    end
    if keep then debug.log('fonts: %s: borrowing the source (merge %s, font no %s)', file, tostring(was[1]), tostring(was[3])); end
    local ok, err = pcall(function ()
        cfg.MergeMode = true;
        cfg.DstFont = font;
        cfg.FontNo = 0;   -- the first typeface in a .ttc
        return atlas:AddFontFromFileTTF(file, 32, cfg);
    end);
    cfg = nil;   -- maybe moved: not to be touched again
    if keep then
        debug.log('fonts: %s: added (%s); putting the source back', file, tostring(ok));
        local now = firstSource(font);
        local okR, errR = pcall(function () now.MergeMode, now.DstFont, now.FontNo = was[1], was[2], was[3]; end);
        debug.log('fonts: %s: source put back: %s', file, okR and 'yes' or tostring(errR));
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
        if not cfg and M.borrowOn() then cfg, keep = firstSource(font), true; end
        if not cfg then
            debug.log('fonts: no ImFontConfig to merge with (%s); %s left out',
                M.borrowOn() and 'the font has no source' or 'none made; borrowing is on trial', file);
        else
            local ok, err = mergeOne(atlas, font, file, cfg, keep);
            if ok then n = n + 1; else debug.log('fonts: %s not merged: %s', file, tostring(err)); end
        end
    end
    debug.log('fonts: %d fallback typeface(s) merged; now %s', n, describe(font));
    return n;
end

return M;
