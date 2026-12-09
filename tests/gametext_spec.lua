-- The game's text as XIHQ draws it (lib/encoding.display, lib/xichars mend and fold): Ashita gives item and
-- key item names and descriptions in Shift-JIS, which drew as "?" in the Journal's key items and in item
-- tooltips. The symbols here are the ones the game's own key item and item files use.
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

local FFFD, DOT = '\239\191\189', '\227\131\187';
local function drawable(s, what)
    eq(xichars.isUtf8(s), true, (what or s) .. ': UTF-8');
    eq(s:find(FFFD, 1, true), nil, (what or s) .. ': no U+FFFD');
    eq(s:find(DOT, 1, true), nil, (what or s) .. ': no "・"');
    eq(s:find('?', 1, true), nil, (what or s) .. ': no "?"');
end

test('key item names: the symbols the game\'s key item file has', function ()
    local cases = {
        { '\x81\xF4Chocobo companion', '\226\153\170Chocobo companion', 'a mount (80 of them)' },
        { 'Fighting Stance \x83\xBF', 'Fighting Stance \206\177', 'Greek letters' },
        { 'custom armor (\x81\x89) claim slip', 'custom armor (\226\153\130) claim slip', 'male' },
        { 'custom armor (\x81\x8A) claim slip', 'custom armor (\226\153\128) claim slip', 'female' },
        { 'Fu\x85\x52s bead', 'Fu\226\128\153s bead', 'the game\'s apostrophe' },
        { 'Bronze Ribbon of Service \x87\x93', 'Bronze Ribbon of Service ', 'a campaign medal\'s mark: none' },
    };
    for _, c in ipairs(cases) do
        local out = enc.display(c[1]);
        eq(out, c[2], c[3]);
        drawable(out, c[3]);
    end
end);

test('key item descriptions: ※ ★ ⇒ ～ ・ and the full-width space', function ()
    eq(enc.display('\x81\xA6Match level restrictions may\n\x81\x40prevent the exchange'),
        '\226\128\187Match level restrictions may\n prevent the exchange', '※ and the space');
    eq(enc.display(' \x81\x9ARepublican Legion'), ' \226\152\133Republican Legion', '★');
    eq(enc.display('Pioneers\' Coalition \x81\xCB Couriers\''), 'Pioneers\' Coalition \226\135\146 Couriers\'', '⇒');
    eq(enc.display('Jeuno \x81\xCC Kazham'), 'Jeuno \226\135\148 Kazham', '⇔');
    eq(enc.display('00:00\x81\x6007:59  San d\'Oria'), '00:00~07:59  San d\'Oria', '～ as ~');
    eq(enc.display('Tenshodo:\n \x81\x45 Yatniel'), 'Tenshodo:\n \194\183 Yatniel', '・ as ·');
    drawable(enc.display('\x81\xA6\x81\x9A\x81\xCB\x81\xCC\x81\x60\x81\x45\x81\x40\x85\x45'), 'all of them');
end);

test('item descriptions: the element icons as words', function ()
    eq(enc.display('HP+30 VIT+2 \xEF\x1F+20\nDEF+20%'), 'HP+30 VIT+2 Fire+20\nDEF+20%', 'fire');
    eq(enc.display('DMG:32 Delay:276 \xEF\x20-10 \xEF\x21+10 \xEF\x22+10'),
        'DMG:32 Delay:276 Ice-10 Wind+10 Earth+10', 'ice wind earth');
    eq(enc.display('\xEF\x23+10 \xEF\x24+8 \xEF\x25-11 \xEF\x26+11'), 'Lightning+10 Water+8 Light-11 Dark+11',
        'lightning water light dark');
    eq(enc.display('\xEF\x27Hello\xEF\x28'), '{Hello}', 'the auto-translate braces');
    eq(enc.display('si\x81\x60mply divi\x81\x60ne! \x81\x99'), 'si~mply divi~ne! \226\152\134', '～ and ☆');
end);

test('text that is already UTF-8 is kept; Shift-JIS put in it is mended', function ()
    eq(enc.display('Potion'), 'Potion', 'ASCII');
    eq(enc.display('\227\131\134\227\130\185\227\131\136'), '\227\131\134\227\130\185\227\131\136', 'テスト');
    eq(enc.display('\226\153\170 \226\128\148 caf\195\169'), '\226\153\170 \226\128\148 caf\195\169', '♪ — café');
    eq(enc.display('Got \226\128\156' .. '\x81\xF4Raptor companion' .. '\226\128\157!'),
        'Got \226\128\156\226\153\170Raptor companion\226\128\157!', 'a Shift-JIS name in XIHQ\'s own UTF-8 text');
    eq(enc.display('\x81\x5B'), enc.sjis_to_utf8('\x81\x5B'), 'a pair whose second byte is ASCII ("ー")');
    eq(enc.display(42), 42, 'not text: as it is');
    eq(enc.display(nil), nil, 'nil');
end);

test('isUtf8: well-formed only', function ()
    eq(xichars.isUtf8('abc'), true, 'ASCII');
    eq(xichars.isUtf8('\226\153\170'), true, '♪');
    eq(xichars.isUtf8('\x81\xF4'), false, 'Shift-JIS ♪');
    eq(xichars.isUtf8('\xEF\x1F'), false, 'an element icon');
    eq(xichars.isUtf8('\226\153'), false, 'cut short');
    eq(xichars.isUtf8('\192\128'), false, 'overlong');
end);

test('widgets draw and measure the game\'s text decoded', function ()
    local saved = {};
    for _, k in ipairs({ 'imgui', 'modules.ui.imguard', 'modules.ui.theme', 'modules.ui.xivfont',
        'modules.ui.fontfallback', 'modules.ui.widgets' }) do saved[k] = package.loaded[k]; end
    local measured = {};
    package.loaded['imgui'] = setmetatable({ CalcTextSize = function (t) return #t * 7, 16; end },
        { __index = function () return function () end; end });
    package.loaded['modules.ui.imguard'] = { install = function () end };
    package.loaded['modules.ui.theme'] = { s = 1, xivFonts = false, C = { text = { 1, 1, 1 } },
        u32 = function () return 0; end, withFont = function (_, _, fn) fn(); end };
    package.loaded['modules.ui.xivfont'] = { ready = false };
    package.loaded['modules.ui.fontfallback'] = {
        each = function (t, fn) fn(t, 0); return #t; end,
        width = function (t) measured[#measured + 1] = t; return #t; end,
    };
    package.loaded['modules.ui.widgets'] = nil;
    local ok, err = pcall(function ()
        local W = require('modules.ui.widgets');
        local drawn = {};
        local dl = { AddText = function (_, _, _, t) drawn[#drawn + 1] = t; end };
        W.text(dl, 0, 0, 'Resist \xEF\x1F+20 \x81\x9A', nil, 13, false, false);
        eq(drawn[1], 'Resist Fire+20 \226\152\133', 'drawn decoded');
        W.measure('\x81\xF4Chocobo companion', 13);
        eq(measured[1], '\226\153\170Chocobo companion', 'measured decoded');
    end);
    for k, v in pairs(saved) do package.loaded[k] = v; end
    if not ok then error(err, 0); end
end);

test("item descriptions: the game's wrapped lines joined, each line's first letter a capital (real strings)", function ()
    local u = xichars.unwrap;
    local function j(t) return table.concat(u(t), ' | '); end
    -- Evoker's Doublet: "avatar's element +20" was a line of its own, in lower case
    eq(j('DEF:35 MP+15 MND+3 \nResistance to current\navatar\'s element +20 \nAvatar: Enmity-2'),
        "DEF:35 MP+15 MND+3 | Resistance to current avatar's element +20 | Avatar: Enmity-2", "Evoker's Doublet");
    -- a line ending on "of" goes on, even where the next starts with a capital
    eq(j('Initiate and below: Likelihood of\nsynthesis material loss -1%\nDispense: Crystals'),
        'Initiate and below: Likelihood of synthesis material loss -1% | Dispense: Crystals', 'Chocobo Shirt');
    eq(j('A San d\'Orian bed fashioned of\nwhite oak.'), "A San d'Orian bed fashioned of white oak.", 'furniture');
    eq(j('A festive tree decorated in the\nSan d\'Orian fashion.'), "A festive tree decorated in the San d'Orian fashion.");
    eq(j('Zanshin: Chance to occasionally\nattack twice +7%'), 'Zanshin: Chance to occasionally attack twice +7%');
    -- a stat line under another stays its own line
    eq(j('Dagger skill +242\nParrying skill +242\r\n"Phantom Roll" effect: Damage\ntaken -2%'),
        'Dagger skill +242 | Parrying skill +242 | "Phantom Roll" effect: Damage taken -2%', 'Comm. Knife');
    eq(j('\n  \nHP+5\n\n'), 'HP+5', 'blank lines go'); eq(#u(nil), 0, 'nothing');
    -- the same capital as the Journal's key items (journal.kiName)
    eq(xichars.capFirst('job gesture: summoner'), 'Job gesture: summoner');
    eq(xichars.capFirst('Holla gate crystal'), 'Holla gate crystal', 'proper nouns already are');
    eq(xichars.capFirst("avatar's element"), "Avatar's element", "only the first letter");
end);

return results;
