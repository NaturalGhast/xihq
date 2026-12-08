-- XIV's imported typefaces: text whose glyph sheet didn't load (out of video memory) is measured the ImGui way
-- too, as it is drawn; measured in XIV's metrics and drawn in Segoe UI, a chat line's pieces parted.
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
for _, k in ipairs({ 'modules.ui.gfx', 'lib.debug', 'modules.ui.xivfont' }) do saved[k] = package.loaded[k]; end
local sheetOk = true;
local asked = 0;
package.loaded['modules.ui.gfx'] = { file = function () asked = asked + 1; return sheetOk and { ptr = 1 } or false; end };
local lines = {};
package.loaded['lib.debug'] = { log = function (fmt, ...) lines[#lines + 1] = fmt:format(...); end };
package.loaded['modules.ui.xivfont'] = nil;
local xf = require('modules.ui.xivfont');

-- an AXIS face with 100 glyphs (space .. 131), each 6 px wide at size 12, on sheet 0
local function face()
    local g = {};
    for cp = 32, 131 do g[cp] = { 0, 0, 0, 5, 9, 6, 0 }; end
    return { AXIS_12 = { size = 12, ascent = 10, tw = 256, th = 256, g = g } };
end
local function dl()
    local d = { images = 0 };
    function d:AddImage() self.images = self.images + 1; end
    return d;
end

test('a loaded glyph sheet: measured and drawn in XIV\'s typeface', function ()
    xf.use(face());
    sheetOk = true;
    local w = xf.measure('AB', 16, 'body');
    ok(w and w > 0, 'measured');
    local d = dl();
    eq(xf.draw(d, 0, 0, 'AB', 0, 16, 'body'), true, 'drawn');
    eq(d.images, 2);
end);

test('a glyph sheet that didn\'t load: neither measured nor drawn here (both go the ImGui way), logged once', function ()
    xf.use(face());
    sheetOk = false;
    lines = {};
    eq(xf.measure('AB', 16, 'body'), nil, 'not measured in XIV\'s metrics');
    eq(xf.draw(dl(), 0, 0, 'AB', 0, 16, 'body'), false, 'not drawn');
    eq(xf.measure('CD', 16, 'body'), nil, 'other text on that sheet: the same');
    local n = 0;
    for _, l in ipairs(lines) do if l:find('failed to load') then n = n + 1; end end
    eq(n, 1, 'logged once');
    sheetOk = true;
end);

test('the typeface a face draws in: Jupiter where it has the text, AXIS where it falls back', function ()
    sheetOk = true;
    xf.use(face());
    eq(xf.familyOf('Ab', 16, 'label'), 'AXIS', 'no Jupiter: AXIS');
    local t = face();
    local g = {};
    for cp = 32, 140 do g[cp] = { 0, 0, 0, 5, 9, 6, 0 }; end
    g[66] = nil;   -- no "B"
    t.Jupiter_20 = { size = 20, ascent = 16, tw = 256, th = 256, g = g };
    xf.use(t);
    eq(xf.familyOf('Ab', 16, 'label'), 'Jupiter', 'Jupiter');
    eq(xf.familyOf('AB', 16, 'label'), 'AXIS', 'a letter it lacks: AXIS');
    eq(xf.familyOf('\1', 16, 'label'), nil, 'in neither');
    -- a large one (as the import makes from Jupiter_46): drawn from at a large size, not the small one blown up
    t.Jupiter_80 = { size = 80, ascent = 64, tw = 256, th = 256, g = g };
    xf.use(t);
    eq(select(2, xf.familyOf('Ab', 100, 'label')), 'Jupiter_80', 'large: the large one');
    eq(select(2, xf.familyOf('Ab', 16, 'label')), 'Jupiter_20', 'small: the small one');
end);

for k, v in pairs(saved) do package.loaded[k] = v; end
return results;
