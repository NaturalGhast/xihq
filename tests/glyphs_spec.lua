-- The game's text as UTF-8: Shift-JIS (CP932) plus the game's own codes past it (lib/xichars), and the
-- fallback typefaces merged into XIHQ's font for the symbols it lacks (modules/ui/fontfallback).
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['lib.debug'] = { on = false, log = function () end };
package.loaded['lib.xichars'] = nil;
package.loaded['lib.encoding'] = nil;
local xichars = require('lib.xichars');
local enc = require('lib.encoding');
local parse = require('modules.chat.parse');

local FFFD, DOT = '\239\191\189', '\227\131\187';   -- U+FFFD, U+30FB (what Windows gives for codes it lacks)
local function clean(s, what)
    eq(s:find(FFFD, 1, true), nil, (what or s) .. ': no U+FFFD');
    eq(s:find(DOT, 1, true), nil, (what or s) .. ': no "・" in place of a character');
end

test('the line that showed boxes: "Food" in the game\'s curly quotes', function ()
    local raw = 'Selele : a status icon designated as \x87\xB2Food\x87\xB3 will appear';
    local out = enc.sjis_to_utf8(raw);
    eq(out, 'Selele : a status icon designated as \226\128\156Food\226\128\157 will appear');
    clean(out);
    local _, plain = parse.parse(raw, enc.sjis_to_utf8);
    eq(plain, out, 'the chat log, talk box, balloons and choice box (all through parse) the same');
end);

test('every one of the game\'s own codes decodes to its character', function ()
    local n = 0;
    for code, cp in pairs(xichars.MAP) do
        local raw = string.char(math.floor(code / 256), code % 256);
        local out = enc.sjis_to_utf8('a' .. raw .. 'b');
        eq(out, 'a' .. xichars.utf8(cp) .. 'b', ('%04X'):format(code));
        clean(out, ('%04X'):format(code));
        n = n + 1;
    end
    eq(n >= 200, true, 'the whole table (' .. n .. ')');
    eq(xichars.MAP[0x87B0], 0x2018, '‘'); eq(xichars.MAP[0x87B1], 0x2019, '’');
    eq(xichars.MAP[0x87B5], 0x2013, '–'); eq(xichars.MAP[0x87B6], 0x2014, '—');
    eq(xichars.MAP[0x8545], 0x2026, '…'); eq(xichars.MAP[0x854B], 0x2039, '‹');
    eq(xichars.MAP[0x8849], 0x00C9, 'É'); eq(xichars.MAP[0x8869], 0x00E9, 'é');
end);

test('Shift-JIS\'s own symbols still come through Windows (♪ ★ ♂ ♀ ○ ● → … ～ ・ 「」 full-width)', function ()
    local want = {
        { '\x81\xF4', '♪' }, { '\x81\x9A', '★' }, { '\x81\x99', '☆' }, { '\x81\x89', '♂' }, { '\x81\x8A', '♀' },
        { '\x81\x9B', '○' }, { '\x81\x9C', '●' }, { '\x81\xA8', '→' }, { '\x81\x63', '…' }, { '\x81\x60', '～' },
        { '\x81\x45', '・' }, { '\x81\x75', '「' }, { '\x81\x76', '」' }, { '\x82\x50', '１' }, { '\x82\x60', 'Ａ' },
        { '\x81\x67', '“' }, { '\x81\x68', '”' }, { '\x81\x9F', '◆' }, { '\x81\x9E', '◇' }, { '\x87\x40', '①' },
    };
    for _, w in ipairs(want) do
        local out = enc.sjis_to_utf8('x' .. w[1] .. 'y');
        eq(out, 'x' .. w[2] .. 'y', w[2]);
        eq(out:find(FFFD, 1, true), nil, w[2] .. ': no U+FFFD');
    end
    -- mixed with the game's own codes in one line, and plain text left alone
    eq(enc.sjis_to_utf8('\x81\xF4 \x87\xB2Hi\x87\xB3 \x81\x9A'), '♪ “Hi” ★', 'mixed');
    eq(enc.sjis_to_utf8('plain'), 'plain');
    eq(enc.sjis_to_utf8(''), '');
end);

test('the game\'s icon codes: elements and auto-translate braces as text, never a box', function ()
    local raw = 'Weak to \xEF\x1F and \xEF\x26. \xEF\x27Hello!\xEF\x28 \xFD\x02\x02\x01\x00\xFD';
    local _, plain = parse.parse(raw, enc.sjis_to_utf8);
    eq(plain, 'Weak to [Fire] and [Dark]. {Hello!} {?}');
    clean(plain);
end);

test('a lead byte at the very end (a cut line) does not break the line', function ()
    local out = xichars.decode('abc\x87', function (s) return s; end);
    eq(out, 'abc\x87', 'passed on as it is');
end);

-- ---------------------------------------------------------------- fallback typefaces

test('fallback typefaces merged into a font, each with MergeMode and that font as its target', function ()
    local added = {};
    local atlas = { AddFontFromFileTTF = function (self, file, size, cfg) added[#added + 1] = { file = file, cfg = cfg }; return {}; end };
    package.loaded['imgui'] = { GetIO = function () return { Fonts = atlas }; end };
    package.loaded['modules.ui.fontfallback'] = nil;
    local realCfg = rawget(_G, 'ImFontConfig');
    local function ud() local u = newproxy(true); local f = {}; local mt = getmetatable(u); mt.__index = f; mt.__newindex = f; return u; end
    rawset(_G, 'ImFontConfig', { new = ud });
    local fb = require('modules.ui.fontfallback');
    local font = {};
    eq(fb.add(font, { 'C:\\Windows\\Fonts\\seguisym.ttf', 'C:\\Windows\\Fonts\\YuGothR.ttc' }), 2, 'both merged');
    eq(added[1].file, 'C:\\Windows\\Fonts\\seguisym.ttf');
    eq(added[1].cfg.MergeMode, true, 'merged, not a font of its own');
    eq(added[1].cfg.DstFont, font, 'into that font');
    eq(fb.add(font, { 'x.ttf' }), 0, 'once a font');
    rawset(_G, 'ImFontConfig', realCfg);
end);

test('no ImFontConfig to make and no source to borrow: nothing merged, no error', function ()
    package.loaded['imgui'] = { GetIO = function () return { Fonts = { AddFontFromFileTTF = function () error('no'); end } }; end };
    package.loaded['modules.ui.fontfallback'] = nil;
    local realCfg = rawget(_G, 'ImFontConfig');
    rawset(_G, 'ImFontConfig', nil);
    local fb = require('modules.ui.fontfallback');
    eq(fb.add({}, { 'a.ttf' }), 0);
    eq(fb.add({ Sources = {} }, { 'a.ttf' }), 0, 'a font with no sources');
    rawset(_G, 'ImFontConfig', realCfg);
    package.loaded['imgui'] = nil;
    package.loaded['modules.ui.fontfallback'] = nil;
end);

return results;
