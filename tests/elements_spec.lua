-- Tests for XI's element icons (modules/ui/elements): read from the game's ROM/0/1.DAT, a dot where they can't be.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['lib.debug'] = { log = function () end };
_G.bit = _G.bit or require('bit');
package.loaded['modules.ui.theme'] = { u32 = function (c, a) return { c, a }; end };
package.loaded['modules.ui.widgets'] = { ELEMENT = { [0] = { 1, 0, 0 }, { 0, 1, 1 }, { 0, 1, 0 }, { 1, 1, 0 },
    { 1, 0, 1 }, { 0, 0, 1 }, { 1, 1, 1 }, { 0.5, 0, 0.5 } } };
local el = require('modules.ui.elements');

local function le32(v) return string.char(v % 256, math.floor(v / 256) % 256, math.floor(v / 65536) % 256, math.floor(v / 16777216) % 256); end
-- a chunk as the game's DATs have them: 4-byte name, kind + size in 16s, 8 bytes, its data (padded to 16)
local function chunk(name4, kind, data)
    local size = 16 + #data;
    size = math.ceil(size / 16) * 16;
    data = data .. string.rep('\0', size - 16 - #data);
    return name4 .. le32(kind + (size / 16) * 128) .. string.rep('\0', 8) .. data;
end
-- a DXT3 image chunk: flag A1, the 16-byte name, a bitmap header (w at +0x15, h at +0x19), 'DXT3' backwards at
-- +57, its size at +61, the blocks at +69; alpha nibbles 8 (solid in the game's art)
local function image(name, alphaByte)
    local blocks = {};
    for _ = 1, 16 do blocks[#blocks + 1] = string.rep(string.char(alphaByte), 8) .. string.rep('\1', 8); end
    local px = table.concat(blocks);
    local head = string.char(0xA1) .. ('font    ' .. name .. string.rep(' ', 8)):sub(1, 16) .. le32(40) .. le32(16) .. le32(16);
    head = head .. string.rep('\0', 57 - #head) .. ('DXT3'):reverse() .. le32(#px) .. string.rep('\0', 4);
    return chunk(name:sub(1, 4), 0x20, head .. px);
end
local DAT = chunk('menu', 0x01, string.rep('x', 40)) .. image('elfire', 0x88) .. image('eldark', 0x84)
    .. image('cursor', 0x88) .. chunk('end ', 0x00, '');

local function fake()
    el.reset();
    local made = 0;
    el.gameDir = function () return 'X:\\Game\\'; end
    el.readFile = function (p) eq(p, 'X:\\Game\\ROM\\0\\1.DAT', 'the game\'s own file'); return DAT; end
    el.texture = function (dds, size) made = made + 1; return { ptr = 100 + made, dds = dds }; end
    el.dropIn = function () return false; end   -- no drop-in pictures
    package.loaded['modules.ui.theme'].ready = nil;   -- the classic look
    return function () return made; end
end

test('ids: the game\'s 0 Fire .. 7 Dark, by id or name (Thunder, Holy too); others nil', function ()
    eq(el.id(0), 0); eq(el.id(7), 7); eq(el.id(8), nil); eq(el.id('Fire'), 0); eq(el.id('lightning'), 4);
    eq(el.id('Thunder'), 4); eq(el.id('Light'), 6); eq(el.id('Holy'), 6); eq(el.id('Dark'), 7); eq(el.id('STR'), nil);
end);

test('read from ROM/0/1.DAT: the named DXT3 images as DDS files, their alpha doubled (8 solid -> 15)', function ()
    local found = el.parse(DAT);
    eq(found[0] ~= nil, true, 'Fire'); eq(found[7] ~= nil, true, 'Dark'); eq(found[1], nil, 'no Ice here');
    local d = found[0];
    eq(d:sub(1, 4), 'DDS ', 'a DDS file'); eq(d:sub(85, 88), 'DXT3', 'DXT3');
    eq(#d, 128 + 256, 'header and the blocks');
    eq(d:byte(129), 0xFF, 'alpha 8 is solid'); eq(d:byte(137), 1, 'colours untouched');
    eq(found[7]:byte(129), 0xF8, 'alpha 4 -> 8 (low), 8 -> 15 (high)');
end);

test('draw: the game\'s icon where there is one, else a dot in the element\'s colour; read once', function ()
    local made = fake();
    local calls = {};
    local dl = {
        AddImage = function (_, ptr, p0, p1) calls[#calls + 1] = { 'image', ptr, p0[1], p1[1] }; end,
        AddCircleFilled = function (_, c, r, col) calls[#calls + 1] = { 'dot', c[1], r, col[1] }; end,
    };
    eq(el.draw(dl, 10, 20, 16, 'Fire'), true);
    eq(calls[1][1], 'image', 'Fire: the icon'); eq(calls[1][3], 10); eq(calls[1][4], 26, '16 across');
    eq(el.draw(dl, 10, 20, 16, 1), true);
    eq(calls[2][1], 'dot', 'Ice (not in the file): a dot'); eq(calls[2][2], 18, 'centred');
    eq(calls[2][4], package.loaded['modules.ui.widgets'].ELEMENT[1], 'in its colour');
    eq(el.draw(dl, 0, 0, 16, 'STR'), false, 'not an element: nothing');
    el.draw(dl, 0, 0, 16, 0); el.draw(dl, 0, 0, 16, 'Dark');
    eq(made(), 2, 'a texture each, made once');
    -- no game folder (or no file): dots, no error
    el.reset();
    el.gameDir = function () return nil; end
    calls = {};
    eq(el.draw(dl, 0, 0, 16, 'Fire'), true); eq(calls[1][1], 'dot', 'no file: a dot');
end);

test("XIV look: Eureka's art made small, the size at least the icon's, at every size; the glyphs from an older import; XI's for Light and Dark", function ()
    fake();
    local theme = package.loaded['modules.ui.theme'];
    theme.ready = true;
    eq(el.hqSize(16), 16); eq(el.hqSize(17), 18); eq(el.hqSize(21), 22); eq(el.hqSize(10), 12); eq(el.hqSize(90), 64);
    local asked = {};
    local have = { ['ElementsHQ/16/1'] = true, ['ElementsHQ/22/2'] = true, ['ElementsHQ/22/1'] = true,
        ['Icons/60653/1'] = true };   -- Eureka's: Fire (16, 22), Ice (22); a glyph: Wind
    el.xivPiece = function (_, ref, index)
        local k = ref[1] .. '/' .. ref[2] .. '/' .. index;
        asked[#asked + 1] = k; return have[k] == true;
    end
    local calls = {};
    local dl = { AddImage = function (_, ptr) calls[#calls + 1] = ptr; end, AddCircleFilled = function () calls[#calls + 1] = 'dot'; end };
    eq(el.draw(dl, 0, 0, 16, 'Fire'), true); eq(asked[1], 'ElementsHQ/16/1', "16 px: Eureka's Fire at 16"); eq(#asked, 1);
    eq(#calls, 0, 'drawn as a piece');
    asked = {};
    el.draw(dl, 0, 0, 21, 'Ice'); eq(asked[1], 'ElementsHQ/22/2', "21 px (a larger UI scale): Ice at 22"); eq(#asked, 1);
    asked = {};
    el.draw(dl, 0, 0, 14.4, 'Wind'); eq(asked[1], 'ElementsHQ/16/3', 'a tooltip line (14.4 px): Wind at 16');
    eq(asked[2], 'Icons/60653/1', "not in the import: XIV's glyph"); eq(#calls, 0);
    asked = {};
    el.draw(dl, 0, 0, 16, 'Water'); eq(asked[1], 'ElementsHQ/16/6'); eq(asked[2], 'Icons/60656/1');
    eq(calls[1], 'dot', "neither imported: XI's (a dot here, Water isn't in the fake file)");
    -- Light and Dark: XIV has neither; XI's at every size
    asked = {};
    el.draw(dl, 0, 0, 16, 'Dark'); el.draw(dl, 0, 0, 40, 'Dark'); eq(#asked, 0, 'no XIV piece asked for Dark');
    eq(type(calls[2]), 'number', "XI's Dark"); eq(type(calls[3]), 'number', "XI's Dark, large too");
    -- the classic look: XI's at every size, nothing of XIV's asked
    theme.ready = nil; asked = {};
    el.draw(dl, 0, 0, 40, 'Fire'); eq(#asked, 0, 'classic: no XIV'); eq(type(calls[4]), 'number', "XI's Fire");
    -- an error there: XI's still
    theme.ready = true;
    el.xivPiece = function () error('no theme'); end
    eq(el.draw(dl, 0, 0, 24, 'Fire'), true); eq(type(calls[5]), 'number', "an error: XI's");
    theme.ready = nil;
end);

test("drop-in pictures (icons/element/*.png): XI's redrawn in their place; Light and Dark in the XIV look", function ()
    fake();
    local theme = package.loaded['modules.ui.theme'];
    local files = { fire = { ptr = 900 }, dark = { ptr = 907 }, ['xiv-dark'] = { ptr = 977 } };
    local named = {};
    el.dropIn = function (name) named[#named + 1] = name; return files[name] or false; end
    el.xivPiece = function () return false; end   -- an import without the element art
    local calls = {};
    local dl = { AddImage = function (_, ptr) calls[#calls + 1] = ptr; end, AddCircleFilled = function () calls[#calls + 1] = 'dot'; end };
    el.draw(dl, 0, 0, 16, 'Fire'); eq(calls[1], 900, "classic: the redrawn Fire over the game's");
    el.draw(dl, 0, 0, 16, 'Ice'); eq(named[#named], 'ice', 'asked by name'); eq(calls[2], 'dot', "none: the game's (a dot here)");
    theme.ready = true;
    el.draw(dl, 0, 0, 24, 'Dark'); eq(calls[3], 977, 'XIV look: xiv-dark.png');
    el.draw(dl, 0, 0, 16, 'Dark'); eq(calls[4], 977, 'at every size');
    el.draw(dl, 0, 0, 24, 'Light'); eq(calls[5], 'dot', "no xiv-light.png: XI's (a dot here, Light isn't in the fake file)");
    el.draw(dl, 0, 0, 16, 'Fire'); eq(calls[6], 900, "no XIV piece for Fire: XI's, the redrawn one");
    theme.ready = nil;
    el.dropIn = function () error('no folder'); end
    eq(el.draw(dl, 0, 0, 16, 'Fire'), true); eq(type(calls[7]), 'number', "an error: the game's");
end);

test('drop-in copies made small: name@<step>.png at the smallest step at least the icon, else name.png', function ()
    fake();
    local files = { ['fire@16'] = { ptr = 916 }, ['fire@22'] = { ptr = 922 }, fire = { ptr = 900 }, ['xiv-dark@16'] = { ptr = 716 } };
    local named = {};
    el.dropIn = function (name) named[#named + 1] = name; return files[name] or false; end
    el.xivPiece = function () return false; end
    local calls = {};
    local dl = { AddImage = function (_, ptr) calls[#calls + 1] = ptr; end, AddCircleFilled = function () calls[#calls + 1] = 'dot'; end };
    el.draw(dl, 0, 0, 16, 'Fire'); eq(calls[1], 916, 'fire@16.png at 16 px');
    el.draw(dl, 0, 0, 14.4, 'Fire'); eq(calls[2], 916, 'and at 14.4 (a tooltip line)');
    el.draw(dl, 0, 0, 21, 'Fire'); eq(calls[3], 922, 'fire@22.png at 21 px');
    el.draw(dl, 0, 0, 30, 'Fire'); eq(named[#named], 'fire', 'no fire@32: fire.png'); eq(calls[4], 900);
    named = {};
    el.draw(dl, 0, 0, 100, 'Fire'); eq(named[1], 'fire', 'over 64 px: fire.png, no copy asked'); eq(calls[5], 900);
    package.loaded['modules.ui.theme'].ready = true;
    el.draw(dl, 0, 0, 16, 'Dark'); eq(calls[6], 716, 'xiv-dark@16.png');
    package.loaded['modules.ui.theme'].ready = nil;
end);

return results;
