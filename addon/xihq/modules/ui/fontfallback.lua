--[[
* XIHQ - symbols and Japanese the main typeface lacks (♪ ★ ※ ① テスト and such in the game's text).
*
* The fallback typefaces (lib/sysfonts: Segoe UI Symbol and a Japanese one, or the Linux system's) are loaded
* as fonts of their own, and text is drawn in runs: each run in the font that has its characters (M.each,
* M.width; widgets.lua's and the chat's text go through them). A text box takes one font: M.pick gives the one
* for what it holds.
*
* Merging them into the main font would be simpler, but a merge needs an ImFontConfig and Ashita's Lua can't
* make one (its ImGui types have no constructors). Borrowing a font's own source config instead crashed the
* Addons plugin inside AddFontFromFileTTF (23950c9, faefeb6): ImGui's sources are not touched.
--]]

local imgui = require('imgui');
local debug = require('lib.debug');

local M = { done = {}, extra = nil, names = {} };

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

local function fontName(font)
    local ok, name = pcall(function () return font:GetDebugName(); end);
    return ok and name and tostring(name) or tostring(font);
end

-- What the log says of a font: its name, and whether it has ♪ (a symbol) and テ (Japanese).
local PROBES = { { 0x266A, 'note' }, { 0x30C6, 'te' } };
local function describe(font)
    local has = {};
    for _, p in ipairs(PROBES) do
        local okG, yes = pcall(function () return font:IsGlyphInFont(p[1]); end);
        has[#has + 1] = ('%s %s'):format(p[2], okG and tostring(yes) or '?');
    end
    return ('%s (%s)'):format(fontName(font), table.concat(has, ', '));
end
M.describe = describe;

---Merges the fallbacks into font, where an ImFontConfig can be made (not in Ashita today: the runs do the job
---there). Once per font. Returns how many were merged.
---@param font userdata An ImFont from AddFontFromFileTTF.
---@param files string[]? the fallback files (lib/sysfonts.fallbacks by default)
function M.add(font, files)
    if font == nil or M.done[font] then return 0; end
    M.done[font] = true;
    local okIO, io = pcall(imgui.GetIO);
    local atlas = okIO and io and io.Fonts;
    if not atlas then return 0; end
    files = files or require('lib.sysfonts').fallbacks();
    local n = 0;
    for _, file in ipairs(files) do
        local cfg = newConfig();
        if cfg == nil then return n; end   -- Ashita: none (the runs do the job)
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

-- ---------------------------------------------------------------- fonts of their own, and runs

---Loads the fallback typefaces as fonts of their own (once; removed at unload with XIHQ's others).
function M.load(files)
    if M.extra then return M.extra; end
    M.extra = {};
    files = files or require('lib.sysfonts').fallbacks();
    for _, file in ipairs(files) do
        local f = require('modules.ui.fonts').add(file, 32);
        if f then M.extra[#M.extra + 1] = f; M.names[#M.extra] = fontName(f); end
        debug.log('fonts: %s on its own: %s', file, f and describe(f) or 'not loaded');
    end
    return M.extra;
end

-- [font name][code point] = has it. Fonts are known by name: the same file has the same characters.
local glyphs = {};
local function has(font, name, cp)
    local t = glyphs[name];
    if not t then t = {}; glyphs[name] = t; end
    local v = t[cp];
    if v == nil then
        local ok, yes = pcall(function () return font:IsGlyphInFont(cp); end);
        v = ok and yes == true;
        t[cp] = v;
    end
    return v;
end

-- The next character of UTF-8 text at i: its code point and length (a stray byte: itself, 1).
local function decode(s, i)
    local b = s:byte(i);
    local function c(k) return (s:byte(i + k) or 0x80) % 64; end
    if b >= 0xF0 and b < 0xF8 then return (b % 8) * 262144 + c(1) * 4096 + c(2) * 64 + c(3), 4; end
    if b >= 0xE0 then return (b % 16) * 4096 + c(1) * 64 + c(2), 3; end
    if b >= 0xC0 then return (b % 32) * 64 + c(1), 2; end
    return b, 1;
end

local cache, cached = {}, 0;
local CACHE_MAX = 4000;

---text split where the font changes: { { piece, font or nil (main) }, ... }; nil when main draws all of it.
---@param text string UTF-8
---@param main userdata the font the text is drawn in (imgui.GetFont())
function M.runs(text, main)
    if type(text) ~= 'string' or not text:find('[\128-\255]') then return nil; end
    local extra = M.extra;
    if not extra or #extra == 0 or main == nil then return nil; end
    local mainName = fontName(main);
    local key = mainName .. '\0' .. text;
    local hit = cache[key];
    if hit ~= nil then return hit or nil; end
    local out, cur, start, i, n = {}, nil, 1, 1, #text;
    while i <= n do
        local cp, len = decode(text, i);
        local f = nil;
        if cp >= 0x80 and not has(main, mainName, cp) then
            for k, e in ipairs(extra) do
                if has(e, M.names[k], cp) then f = e; break; end
            end
        end
        if f ~= cur then
            if i > start then out[#out + 1] = { text:sub(start, i - 1), cur }; end
            start, cur = i, f;
        end
        i = i + len;
    end
    if n >= start then out[#out + 1] = { text:sub(start, n), cur }; end
    if #out <= 1 and (out[1] == nil or out[1][2] == nil) then out = false; end
    if cached >= CACHE_MAX then cache, cached = {}, 0; end
    cache[key], cached = out, cached + 1;
    return out or nil;
end

-- Nothing to split: no character past ASCII, or no fallback loaded (ImGui not asked anything).
local function plain(text)
    return type(text) ~= 'string' or not M.extra or #M.extra == 0 or not text:find('[\128-\255]');
end

-- (CalcTextSize gives w, h or a vector, by binding)
local function widthOf(t)
    local w = imgui.CalcTextSize(t);
    if type(w) == 'number' then return w; end
    return (w and (w.x or w[1])) or 0;
end

---Draws text run by run in the font pushed now and the fallbacks: fn(piece, dx) with the piece's font pushed,
---dx its offset from the start. Returns the width.
function M.each(text, fn)
    if plain(text) then fn(text, 0); return widthOf(text); end
    local runs = M.runs(text, imgui.GetFont());
    if not runs then fn(text, 0); return widthOf(text); end
    local px = imgui.GetFontSize();
    local x = 0;
    for _, r in ipairs(runs) do
        local pushed = r[2] ~= nil and pcall(imgui.PushFont, r[2], px);
        fn(r[1], x);
        x = x + widthOf(r[1]);
        if pushed then imgui.PopFont(); end
    end
    return x;
end

---text's width in the font pushed now, its runs in the fallbacks.
function M.width(text)
    if plain(text) then return widthOf(text); end
    local runs = M.runs(text, imgui.GetFont());
    if not runs then return widthOf(text); end
    return M.each(text, function () end);
end

---The one font for a text box holding text: the fallback that has the most of what the font pushed now lacks
---(all of it, when one does: Yu Gothic has ♪ ★ ※ ① and kana alike), else nil.
function M.pick(text)
    if plain(text) then return nil; end
    local main = imgui.GetFont();
    local runs = M.runs(text, main);
    if not runs then return nil; end
    local mainName = fontName(main);
    local best, bestN = nil, -1;
    for k, e in ipairs(M.extra) do
        local n = 0;
        for _, r in ipairs(runs) do
            if r[2] ~= nil then
                local i = 1;
                while i <= #r[1] do
                    local cp, len = decode(r[1], i);
                    if cp >= 0x80 and not has(main, mainName, cp) and has(e, M.names[k], cp) then n = n + 1; end
                    i = i + len;
                end
            end
        end
        if n > bestN then best, bestN = e, n; end
    end
    return bestN > 0 and best or nil;
end

function M.forget() cache, cached, glyphs = {}, 0, {}; end

return M;
