-- Tests for XIV's controller pictures (modules/ui/padglyph): the badges and the cross hotbar's marks drawn with
-- them when imported and the XIV look is on; the drawn ones otherwise (a Switch pad, nothing imported, the look
-- off, a picture missing).
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['imgui'] = setmetatable({}, { __index = function () return function () return 0; end; end });

-- the files on disk: glyphs.lua and which pictures load
local files = {};
local glyphs = { xbox = { a = { 34, 34, 64, 64 }, l1 = { 34, 29, 64, 32 }, l2 = { 35, 34, 64, 64 } },
                 ps = { a = { 34, 34, 64, 64 } } };
local realDofile = dofile;
dofile = function (path)
    if path:match('pad\\glyphs%.lua$') then
        if not glyphs then error('no file'); end
        return glyphs;
    end
    return realDofile(path);
end
package.loaded['modules.ui.gfx'] = { file = function (path) return files[path] ~= false and { ptr = path } or nil; end,
    forget = function () end };

local th = {
    imported = true, look = true, pieces = {}, C = { dim = { 0.5 }, title = { 1 } },
    u32 = function (_, a) return a or 1; end,
};
function th.piece(dl, ref, x0, y0, x1, y1) th.pieces[#th.pieces + 1] = { ref[1], ref[2], ref[3], x1 - x0 }; return true; end
package.loaded['modules.ui.theme'] = th;

-- the drawers it wraps, as stand-ins that say they were called
local drawn = {};
package.loaded['modules.pad.overlay'] = {
    face = function () drawn[#drawn + 1] = 'face'; end,
    shoulder = function (dl) drawn[#drawn + 1] = 'shoulder'; return 99; end,
};
local fam = 'xbox';
package.loaded['modules.ui.windows.crossbar'] = {
    mark = function () drawn[#drawn + 1] = 'mark'; end,
    sideLabel = function (dl, cx, y, side) drawn[#drawn + 1] = 'side ' .. side; end,
    family = function () return fam; end,
};
package.loaded['modules.pad.xbar'] = { SIDE_LABEL = { L = 'L2', R = 'R2', LR = 'L2 > R2', LL = 'L2 x2' } };
local texts = {};
package.loaded['modules.ui.widgets'] = {
    measure = function (t) return #t * 6; end,
    text = function (dl, x, y, t) texts[#texts + 1] = { t, x }; end,
};

local pg = require('modules.ui.padglyph');
local ov = package.loaded['modules.pad.overlay'];
local cb = package.loaded['modules.ui.windows.crossbar'];

local function dl()
    local d = { images = {} };
    function d:AddImage(tex, p0, p1, uv0, uv1, col) self.images[#self.images + 1] = { tex, p0, p1, uv1 }; end
    return d;
end

local function fresh()
    glyphs = { xbox = { a = { 34, 34, 64, 64 }, l1 = { 34, 29, 64, 32 }, l2 = { 35, 34, 64, 64 } },
               ps = { a = { 34, 34, 64, 64 } } };
    files, drawn, th.pieces = {}, {}, {};
    th.imported, th.look = true, true;
    fam, texts = 'xbox', {};
    pg.init('X:\\xiv\\');
end

test('a face button: XIV picture at the badge size', function ()
    fresh();
    local d = dl();
    ov.face(d, 100, 50, 17, 'a', 'xbox');
    eq(#drawn, 0, 'drawn badge not used');
    eq(#d.images, 1, 'one picture');
    eq(d.images[1][1], 'X:\\xiv\\tex\\pad\\xbox\\a.png', 'xbox A');
    eq(d.images[1][2][1], 83, 'left'); eq(d.images[1][3][1], 117, 'right (34 across)');
    eq(d.images[1][4][1], 34 / 64, 'u to the picture, not its canvas');
end);

test('PlayStation pictures for a PS pad; Switch drawn', function ()
    fresh();
    local d = dl();
    ov.face(d, 0, 0, 10, 'a', 'ps');
    eq(d.images[1][1], 'X:\\xiv\\tex\\pad\\ps\\a.png', 'ps cross');
    ov.face(d, 0, 0, 10, 'a', 'switch');
    eq(drawn[1], 'face', 'switch: drawn');
end);

test('shoulder badges and chords: width the same measured and drawn', function ()
    fresh();
    local w = ov.shoulder(nil, 0, 0, 34, 'l1', 'xbox');
    eq(w, 34, 'LB at a badge 34 high');
    local d = dl();
    eq(ov.shoulder(d, 10, 0, 34, 'l1', 'xbox'), 34, 'drawn width');
    local cw = ov.shoulder(nil, 0, 0, 34, 'l2+l1', 'xbox');
    eq(cw > 69 and cw < 72, true, 'LT + LB side by side, a gap between');
    local d2 = dl();
    ov.shoulder(d2, 200, 0, 34, 'l2+l1', 'xbox', nil, nil, true);
    eq(#d2.images, 2, 'two pictures');
    eq(math.abs(d2.images[2][3][1] - 200) < 1e-9, true, 'right edge at x');
    eq(#drawn, 0, 'no drawn badge');
end);

test('a part with no picture: the drawn badge', function ()
    fresh();
    eq(ov.shoulder(nil, 0, 0, 20, 'l2+r3', 'xbox'), 99, 'drawn');
    files['X:\\xiv\\tex\\pad\\xbox\\a.png'] = false;   -- listed, but not loading
    ov.face(dl(), 0, 0, 10, 'a', 'xbox');
    eq(drawn[#drawn], 'face', 'missing file: drawn');
end);

test('the XIV look off, or nothing imported: drawn', function ()
    fresh();
    th.look = false;
    ov.face(dl(), 0, 0, 10, 'a', 'xbox');
    eq(drawn[1], 'face', 'look off');
    th.look = true;
    glyphs = nil; pg.init('X:\\xiv\\');
    ov.face(dl(), 0, 0, 10, 'a', 'xbox');
    eq(drawn[2], 'face', 'no glyphs.lua');
    cb.mark(dl(), 0, 0, 'a', 'xbox', 1);
    eq(#th.pieces, 1, 'the cross hotbar marks come from the interface import, not glyphs.lua');
end);

test("the cross hotbar's marks: XIV's, per family and the D-pad", function ()
    fresh();
    cb.mark(dl(), 50, 50, 'a', 'xbox', 1);
    cb.mark(dl(), 50, 50, 'a', 'ps', 1);
    cb.mark(dl(), 50, 50, 'a', 'switch', 1);
    cb.mark(dl(), 50, 50, 'up', 'ps', 2);
    eq(th.pieces[1][3], 19, 'xbox A'); eq(th.pieces[2][3], 11, 'ps cross');
    eq(th.pieces[3][3], 34, 'switch: B south'); eq(th.pieces[4][3], 38, 'up');
    eq(th.pieces[1][1], 'ActionCross', 'ActionCross'); eq(th.pieces[1][2], 7, 'list 7');
    eq(th.pieces[4][4], 36, 'sized with the scale');
    th.piece = function () return false; end
    cb.mark(dl(), 0, 0, 'a', 'xbox', 1);
    eq(drawn[1], 'mark', 'not there: drawn');
end);

test('wrapped once, however often init runs', function ()
    fresh();
    local f = ov.face;
    pg.init('X:\\xiv\\');
    eq(ov.face, f, 'same wrapper');
end);

test("the cross hotbar's LT / RT over its groups: XIV's glyphs (the promo capture's text LT / RT)", function ()
    fresh();
    glyphs.xbox.r2 = { 34, 34, 64, 64 };
    local d = dl();
    cb.sideLabel(d, 100, 10, 'L', th.C.title, 1);
    eq(#drawn, 0, 'no text label');
    eq(#d.images, 1, 'one picture');
    eq(d.images[1][1], 'X:\\xiv\\tex\\pad\\xbox\\l2.png', 'LT');
    local d2 = dl();
    cb.sideLabel(d2, 100, 10, 'LR', th.C.dim, 1);
    eq(#d2.images, 2, 'LT and RT');
    eq(texts[1][1], '>', 'the > between as text');
    local d3 = dl();
    cb.sideLabel(d3, 100, 10, 'LL', th.C.title, 1);
    eq(texts[2][1], 'x2', 'a double tap: LT then x2');
end);

test('side labels: a Switch pad or no picture keeps the text', function ()
    fresh();
    fam = 'switch';
    cb.sideLabel(dl(), 0, 0, 'L', th.C.title, 1);
    eq(drawn[1], 'side L', 'switch: text');
    fam = 'xbox';
    cb.sideLabel(dl(), 0, 0, 'R', th.C.title, 1);   -- (no r2 in this glyphs.lua)
    eq(drawn[2], 'side R', 'no RT picture: text');
end);

test("crossbar draws its side names only through sideLabel (padglyph can't miss one)", function ()
    local f = assert(io.open(package.path:match('^(.-)/%?%.lua') .. '/modules/ui/windows/crossbar.lua', 'rb'));
    local src = f:read('*a'); f:close();
    local n = 0;
    for line in src:gmatch('[^\n]+') do
        if line:find('sideName%(') and line:find('textCentre') then n = n + 1; end
    end
    eq(n, 1, 'one text draw of a side name: inside sideLabel');
    eq(src:find('function M.sideLabel', 1, true) ~= nil, true, 'sideLabel there');
end);

dofile = realDofile;
return results;
