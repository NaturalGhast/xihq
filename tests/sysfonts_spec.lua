-- The text typeface without FFXIV's: Segoe UI on Windows, the Linux system's own under Wine or Proton.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['lib.sysfonts'] = nil;
local sysfonts = require('lib.sysfonts');

-- A file system with just these files (Windows paths compare without case, as Wine does).
local function fs(files)
    local set = {};
    for _, f in ipairs(files) do set[f:lower()] = true; end
    return function (p) return set[p:lower()] == true; end;
end
local function env(t) return function (k) return t[k]; end; end

test('Windows: Segoe UI and its semibold', function ()
    local r, b, name = sysfonts.find(fs({ 'C:\\Windows\\Fonts\\segoeui.ttf', 'C:\\Windows\\Fonts\\seguisb.ttf' }),
        env({ WINDIR = 'C:\\Windows' }));
    eq(r, 'C:\\Windows\\Fonts\\segoeui.ttf', 'regular');
    eq(b, 'C:\\Windows\\Fonts\\seguisb.ttf', 'bold');
    eq(name, 'Segoe UI', 'family');
end);

test('Windows elsewhere: WINDIR is followed', function ()
    local r = sysfonts.find(fs({ 'D:\\WINNT\\Fonts\\segoeui.ttf' }), env({ WINDIR = 'D:\\WINNT' }));
    eq(r, 'D:\\WINNT\\Fonts\\segoeui.ttf');
end);

test('no WINDIR: C:\\Windows', function ()
    eq(sysfonts.fontsDir(env({})), 'C:\\Windows\\Fonts\\');
    eq(sysfonts.fontsDir(env({ WINDIR = 'C:\\windows\\' })), 'C:\\windows\\Fonts\\');
end);

test('Ubuntu under Wine: Noto Sans from Z:', function ()
    local r, b, name = sysfonts.find(fs({
        'Z:\\usr\\share\\fonts\\truetype\\noto\\NotoSans-Regular.ttf',
        'Z:\\usr\\share\\fonts\\truetype\\noto\\NotoSans-Bold.ttf',
        'Z:\\usr\\share\\fonts\\truetype\\dejavu\\DejaVuSans.ttf',
    }), env({ WINDIR = 'C:\\windows' }));
    eq(r, 'Z:\\usr\\share\\fonts\\truetype\\noto\\NotoSans-Regular.ttf', 'regular');
    eq(b, 'Z:\\usr\\share\\fonts\\truetype\\noto\\NotoSans-Bold.ttf', 'bold (no semibold there)');
    eq(name, 'Noto Sans');
end);

test('Arch / Steam Deck: DejaVu in TTF', function ()
    local r, b = sysfonts.find(fs({ 'Z:\\usr\\share\\fonts\\TTF\\DejaVuSans.ttf', 'Z:\\usr\\share\\fonts\\TTF\\DejaVuSans-Bold.ttf' }),
        env({ WINDIR = 'C:\\windows' }));
    eq(r, 'Z:\\usr\\share\\fonts\\TTF\\DejaVuSans.ttf');
    eq(b, 'Z:\\usr\\share\\fonts\\TTF\\DejaVuSans-Bold.ttf');
end);

test('Steam runtime container: the host fonts at /run/host', function ()
    local r = sysfonts.find(fs({ 'Z:\\run\\host\\usr\\share\\fonts\\truetype\\dejavu\\DejaVuSans.ttf' }), env({}));
    eq(r, 'Z:\\run\\host\\usr\\share\\fonts\\truetype\\dejavu\\DejaVuSans.ttf');
end);

test('Proton prefix only: its Arial', function ()
    local r, b, name = sysfonts.find(fs({ 'C:\\windows\\Fonts\\arial.ttf', 'C:\\windows\\Fonts\\arialbd.ttf' }),
        env({ WINDIR = 'C:\\windows' }));
    eq(r, 'C:\\windows\\Fonts\\arial.ttf');
    eq(b, 'C:\\windows\\Fonts\\arialbd.ttf');
    eq(name, 'Arial');
end);

test('a regular with no bold: the regular twice', function ()
    local r, b = sysfonts.find(fs({ 'Z:\\usr\\share\\wine\\fonts\\tahoma.ttf' }), env({}));
    eq(r, 'Z:\\usr\\share\\wine\\fonts\\tahoma.ttf');
    eq(b, r);
end);

test('nothing at all: nil, and a failing exists is no error', function ()
    eq(sysfonts.find(fs({}), env({})), nil);
    eq(sysfonts.find(function () error('no such drive'); end, env({})), nil);
    eq(sysfonts.find(nil, env({})), nil, 'no ashita, no stand-in');
end);

test('fallbacks for symbols: Segoe UI Symbol and a Japanese face on Windows, the Linux system\'s under Wine', function ()
    local f = sysfonts.fallbacks(fs({ 'C:\\Windows\\Fonts\\seguisym.ttf', 'C:\\Windows\\Fonts\\msgothic.ttc',
        'C:\\Windows\\Fonts\\YuGothR.ttc' }), env({}));
    eq(#f, 2, 'two');
    eq(f[1], 'C:\\Windows\\Fonts\\seguisym.ttf', 'symbols');
    eq(f[2], 'C:\\Windows\\Fonts\\YuGothR.ttc', 'Yu Gothic before MS Gothic');
    f = sysfonts.fallbacks(fs({ 'Z:\\usr\\share\\fonts\\TTF\\DejaVuSans.ttf',
        'Z:\\usr\\share\\fonts\\opentype\\noto-cjk\\NotoSansCJK-Regular.ttc' }), env({}));
    eq(f[1], 'Z:\\usr\\share\\fonts\\TTF\\DejaVuSans.ttf', 'Linux symbols');
    eq(f[2], 'Z:\\usr\\share\\fonts\\opentype\\noto-cjk\\NotoSansCJK-Regular.ttc', 'Linux Japanese');
    eq(#sysfonts.fallbacks(fs({}), env({})), 0, 'none');
    eq(#sysfonts.fallbacks(function () error('no drive'); end, env({})), 0, 'a failing exists');
end);

return results;
