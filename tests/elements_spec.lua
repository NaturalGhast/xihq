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

test("XIV look: Eureka's art at 20 px and over, XIV's glyphs under it; XI's for Light and Dark and what's missing", function ()
    fake();
    local theme = package.loaded['modules.ui.theme'];
    theme.ready = true;
    local asked = {};
    local have = { ['Icons/60651'] = true, ['Icons/60653'] = true,                 -- glyphs: Fire, Wind
        ['EurekaElementalEdit/2'] = true, ['EurekaElementalEdit/4'] = true };     -- Eureka: Fire, Ice
    el.xivPiece = function (_, ref, index, x, y, size)
        local k = ref[1] .. '/' .. (ref[1] == 'Icons' and ref[2] or index);
        asked[#asked + 1] = k; return have[k] == true;
    end
    local calls = {};
    local dl = { AddImage = function (_, ptr) calls[#calls + 1] = ptr; end, AddCircleFilled = function () calls[#calls + 1] = 'dot'; end };
    -- 16 px (tooltips, the Character window at 100%): the glyphs
    eq(el.draw(dl, 0, 0, 16, 'Fire'), true); eq(asked[1], 'Icons/60651', "16 px: XIV's glyph"); eq(#asked, 1, 'no Eureka art');
    eq(#calls, 0, 'drawn as a piece');
    -- 20 px and over (a larger UI scale): Eureka's art, part list 3 (Fire 2, Ice 4)
    asked = {};
    el.draw(dl, 0, 0, 20, 'Fire'); eq(asked[1], 'EurekaElementalEdit/2', "20 px: Eureka's Fire"); eq(#asked, 1);
    asked = {};
    el.draw(dl, 0, 0, 32, 'Ice'); eq(asked[1], 'EurekaElementalEdit/4', "Eureka's Ice");
    asked = {};
    el.draw(dl, 0, 0, 24, 'Wind'); eq(asked[1], 'EurekaElementalEdit/6', 'asked for Wind (part 6)');
    eq(asked[2], 'Icons/60653', "not in the import: the glyph"); eq(#calls, 0);
    asked = {};
    el.draw(dl, 0, 0, 24, 'Water'); eq(asked[1], 'EurekaElementalEdit/5'); eq(asked[2], 'Icons/60656');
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

test("drop-in pictures (icons/element/*.png): XI's redrawn in their place; Light and Dark large in the XIV look", function ()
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
    el.draw(dl, 0, 0, 24, 'Dark'); eq(calls[3], 977, 'XIV look, 20 px and over: xiv-dark.png');
    el.draw(dl, 0, 0, 16, 'Dark'); eq(calls[4], 907, "under 20 px: XI's (the redrawn one)");
    el.draw(dl, 0, 0, 24, 'Light'); eq(calls[5], 'dot', "no xiv-light.png: XI's (a dot here, Light isn't in the fake file)");
    theme.ready = nil;
    el.dropIn = function () error('no folder'); end
    eq(el.draw(dl, 0, 0, 16, 'Fire'), true); eq(type(calls[6]), 'number', "an error: the game's");
end);

return results;
