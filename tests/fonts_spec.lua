-- XIHQ's fonts are removed from Ashita's shared ImGui atlas at unload (each reload kept a copy before).
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

local saved = {};
for _, k in ipairs({ 'imgui', 'lib.debug', 'modules.ui.fonts' }) do saved[k] = package.loaded[k]; end
local savedAshita = rawget(_G, 'ashita');
local handlers = {};
_G.ashita = { events = { register = function (ev, name, fn) handlers[ev .. '/' .. name] = fn; end } };
local atlas = { removed = {} };
function atlas:RemoveFont(f) self.removed[#self.removed + 1] = f; end
local made = 0;
package.loaded['imgui'] = {
    GetIO = function () return { Fonts = atlas }; end,
    AddFontFromFileTTF = function (file, size) if file == 'missing' then error('no file'); end made = made + 1; return { n = made }; end,
};
package.loaded['lib.debug'] = { log = function () end };
package.loaded['modules.ui.fonts'] = nil;
local fonts = require('modules.ui.fonts');

test('fonts: each one added is removed at unload, and only those', function ()
    local a = fonts.add('segoeui.ttf', 32);
    local b = fonts.add('segoeuib.ttf', 32);
    eq(fonts.add('missing', 32), nil, 'a file that would not load');
    local c = fonts.add('chat.ttf', 32);
    eq(#fonts.added, 3, 'three kept');
    eq(fonts.remove(c), true, 'the chat\'s, when another is chosen');
    eq(atlas.removed[1], c, 'gone from the atlas');
    eq(fonts.remove(c), false, 'not twice');
    eq(type(handlers['unload/xihq_fonts_unload']), 'function', 'on unload');
    handlers['unload/xihq_fonts_unload']();
    eq(#atlas.removed, 3, 'the other two at unload');
    eq((atlas.removed[2] == b or atlas.removed[2] == a) and (atlas.removed[3] == a or atlas.removed[3] == b), true, 'both');
    eq(#fonts.added, 0, 'none left');
    eq(fonts.release(), 0, 'nothing more');
end);

for k, v in pairs(saved) do package.loaded[k] = v; end
_G.ashita = savedAshita;
return results;
