-- The fallback typefaces (♪ ★, Japanese) go into the font asked for, and the log says whether they took;
-- /xihq debug stays on across a load.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end
local function ok(v, what) if not v then error(what or 'expected true', 2); end end

local saved = {};
for _, k in ipairs({ 'imgui', 'lib.debug', 'lib.sysfonts', 'modules.ui.fontfallback' }) do saved[k] = package.loaded[k]; end
local savedCfg, savedCore = rawget(_G, 'ImFontConfig'), rawget(_G, 'AshitaCore');

-- ---------------------------------------------------------------- the merge
-- An atlas like ImGui 1.92's: a merge goes into cfg.DstFont, else the font added last.
local function newFont(name)
    local f = { name = name, sources = { name } };
    function f:GetDebugName() return self.name; end
    function f:IsGlyphInFont(c)
        for _, s in ipairs(self.sources) do if (s == 'seguisym.ttf' and c == 0x266A) or (s == 'YuGothR.ttc' and c == 0x30C6) then return true; end end
        return false;
    end
    return f;
end
local atlas = { fonts = {} };
function atlas:AddFontFromFileTTF(file, size, cfg)
    if cfg and cfg.MergeMode then
        local dst = cfg.DstFont or self.fonts[#self.fonts];
        dst.sources[#dst.sources + 1] = file;
        return dst;
    end
    local f = newFont(file);
    self.fonts[#self.fonts + 1] = f;
    return f;
end
_G.ImFontConfig = {};   -- its new() is set in the test: userdata, as sol's usertype is
local lines = {};
package.loaded['imgui'] = { GetIO = function () return { Fonts = atlas }; end };
package.loaded['lib.debug'] = { log = function (fmt, ...) lines[#lines + 1] = fmt:format(...); end };
package.loaded['lib.sysfonts'] = { fallbacks = function () return { 'seguisym.ttf', 'YuGothR.ttc' }; end };
package.loaded['modules.ui.fontfallback'] = nil;
local fb = require('modules.ui.fontfallback');

test('the fallbacks go into the font asked for, and the log says they took', function ()
    -- a config fontfallback can set fields on: userdata with a table behind it
    local made = {};
    _G.ImFontConfig.new = function ()
        local u = newproxy(true);
        local t = {};
        getmetatable(u).__index = t;
        getmetatable(u).__newindex = t;
        made[#made + 1] = t;
        return u;
    end;
    -- the bridge from a userdata config to the stand-in atlas
    local add = atlas.AddFontFromFileTTF;
    atlas.AddFontFromFileTTF = function (self, file, size, cfg)
        local t = cfg and getmetatable(cfg).__index;
        return add(self, file, size, t);
    end;
    local regular = atlas:AddFontFromFileTTF('segoeui.ttf', 32);
    local bold = atlas:AddFontFromFileTTF('seguisb.ttf', 32);
    eq(fb.add(regular), 2, 'both merged');
    eq(regular.sources[2], 'seguisym.ttf', 'into the regular, not the bold added last');
    eq(#bold.sources, 1, 'the bold untouched');
    ok(made[1].MergeMode == true and made[1].DstFont == regular, 'merge mode, aimed at the font');
    local last = lines[#lines];
    ok(last:find('2 fallback') and last:find('note true') and last:find('te true'), 'the log: ' .. last);
    eq(fb.add(regular), 0, 'once per font');
    atlas.AddFontFromFileTTF = add;
end);

test('theme.lua merges each font before it adds the next', function ()
    local f = io.open('addon/xihq/modules/ui/theme.lua', 'rb') or io.open('../addon/xihq/modules/ui/theme.lua', 'rb');
    ok(f, 'theme.lua');
    local src = f:read('*a'); f:close();
    local a = src:find('M.font = regular and font%(regular%)');
    local b = src:find('pcall%(fb.add, M.font%)', a);
    local c = src:find('M.fontBold = M.fontBold or', a);
    ok(a and b and c and b < c, 'regular, its fallbacks, then bold');
end);

-- ---------------------------------------------------------------- debug across a load
test('/xihq debug stays on across a load until turned off', function ()
    -- an install folder of its own in TEMP, with config\addons\xihq and logs in it
    local base = (os.getenv('TEMP') or os.getenv('TMP') or '.') .. '\\xihq_debug_spec_' .. tostring(os.time()) .. '\\';
    os.execute(('mkdir "%sconfig\\addons\\xihq" "%slogs" >nul 2>nul'):format(base, base));
    _G.AshitaCore = { GetInstallPath = function () return base; end };
    local marker = base .. 'config\\addons\\xihq\\debug-on';
    package.loaded['lib.debug'] = nil;
    local d = require('lib.debug');
    eq(d.on, false, 'off at first');
    d.log = function () end;
    d.set(true);
    local f = io.open(marker, 'r');
    ok(f, 'the marker written'); if f then f:close(); end
    package.loaded['lib.debug'] = nil;
    d = require('lib.debug');
    eq(d.on, true, 'on again at the next load');
    d.log = function () end;
    d.set(false);
    eq(io.open(marker, 'r'), nil, 'the marker gone');
    package.loaded['lib.debug'] = nil;
    eq(require('lib.debug').on, false, 'off at the load after');
    package.loaded['lib.debug'] = nil;
    d = nil;
    collectgarbage(); collectgarbage();   -- the log file the modules opened, closed
    os.remove(base .. 'logs\\xihq-debug.log');
    os.execute(('rmdir /s /q "%s" >nul 2>nul'):format(base:sub(1, -2)));   -- (no \ before the quote)
end);

for k, v in pairs(saved) do package.loaded[k] = v; end
_G.ImFontConfig, _G.AshitaCore = savedCfg, savedCore;
return results;
