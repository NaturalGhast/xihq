-- Fills under rounded frames keep the frame's shape (theme's shaped fills): no square corner past a curve.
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

-- ---------------------------------------------------------------- stand-ins
local saved = {};
for _, k in ipairs({ 'imgui', 'modules.ui.gfx', 'modules.ui.xivfont', 'modules.ui.theme' }) do saved[k] = package.loaded[k]; end
package.loaded['imgui'] = {
    -- colours stay readable: the table itself (rgba)
    GetColorU32 = function (c) return { c[1], c[2], c[3], c[4] }; end,
};
package.loaded['modules.ui.gfx'] = { file = function () return nil; end, forget = function () end };
package.loaded['modules.ui.xivfont'] = setmetatable({}, { __index = function () return function () end; end });
package.loaded['modules.ui.theme'] = nil;
local theme = require('modules.ui.theme');
theme.ready, theme.s = false, 1;

-- A draw list that keeps what is filled: each fill with the clip rect in force.
local function recorder()
    local dl = { fills = {}, clips = {}, ops = {}, images = {} };
    local function clip() return dl.clips[#dl.clips]; end
    function dl:PushClipRect(a, b, intersect)
        local c = { a[1], a[2], b[1], b[2] };
        local p = clip();
        if intersect and p then c = { math.max(c[1], p[1]), math.max(c[2], p[2]), math.min(c[3], p[3]), math.min(c[4], p[4]) }; end
        self.clips[#self.clips + 1] = c;
    end
    function dl:PopClipRect() table.remove(self.clips); end
    function dl:AddRectFilled(a, b, col, r)
        self.ops[#self.ops + 1] = 'AddRectFilled';
        self.fills[#self.fills + 1] = { a[1], a[2], b[1], b[2], r or 0, clip(), col };
    end
    function dl:AddRectFilledMultiColor(a, b, c1, c2, c3, c4)
        self.ops[#self.ops + 1] = 'AddRectFilledMultiColor';
        self.fills[#self.fills + 1] = { a[1], a[2], b[1], b[2], 0, clip(), c1, multi = { c1, c2, c3, c4 } };
    end
    function dl:AddImageRounded(tex, a, b, uv0, uv1, col, r)
        self.images[#self.images + 1] = { a = a, b = b, uv0 = uv0, uv1 = uv1, r = r };
    end
    setmetatable(dl, { __index = function () return function () end; end });
    return dl;
end

-- Inside a rounded rect (ImGui clamps the radius to half the smaller side).
local function inRound(px, py, x0, y0, x1, y1, r)
    if px < x0 or px > x1 or py < y0 or py > y1 then return false; end
    r = math.max(0, math.min(r, (x1 - x0) / 2, (y1 - y0) / 2));
    local cx = math.max(x0 + r, math.min(px, x1 - r));
    local cy = math.max(y0 + r, math.min(py, y1 - r));
    return (px - cx) ^ 2 + (py - cy) ^ 2 <= r * r + 1e-9;
end
local function filledAt(dl, px, py)
    for _, f in ipairs(dl.fills) do
        local c = f[6];
        local inClip = not c or (px >= c[1] and px <= c[3] and py >= c[2] and py <= c[4]);
        if inClip and inRound(px, py, f[1], f[2], f[3], f[4], f[5]) then return true; end
    end
    return false;
end
-- Every filled point (on a fine grid over the box) lies in the shape; returns how many were filled.
local function allInside(dl, box, shape, what)
    local n = 0;
    for py = box[2] + 0.05, box[4], 0.25 do
        for px = box[1] + 0.05, box[3], 0.25 do
            if filledAt(dl, px, py) then
                n = n + 1;
                if not shape(px, py) then error(('%s: filled at %.2f, %.2f, outside the frame'):format(what, px, py), 2); end
            end
        end
    end
    return n;
end

-- ---------------------------------------------------------------- capsules
local X0, Y0, X1, Y1 = 100, 50, 300, 62;   -- a 200 x 12 track: its ends round, radius 6
local function inTrack(px, py) return inRound(px, py, X0, Y0, X1, Y1, 6); end

test('a part-full capsule keeps the round left end', function ()
    for _, frac in ipairs({ 0.01, 0.03, 0.2, 0.5 }) do
        local dl = recorder();
        theme.capsuleFill(dl, X0, Y0, X1, Y1, X0 + (X1 - X0) * frac, { 1, 0, 0, 1 });
        ok(allInside(dl, { X0 - 2, Y0 - 2, X1 + 2, Y1 + 2 }, inTrack, 'frac ' .. frac) > 0, 'something filled');
        ok(not filledAt(dl, X0 + (X1 - X0) * frac + 0.5, (Y0 + Y1) / 2), 'nothing past the cut');
    end
end);

test('a full capsule keeps the round right end too', function ()
    local dl = recorder();
    theme.capsuleFill(dl, X0, Y0, X1, Y1, X1, { 1, 0, 1, 1 }, { 1, 0.6, 1, 1 });
    allInside(dl, { X0 - 2, Y0 - 2, X1 + 2, Y1 + 2 }, inTrack, 'full, lit');
    ok(filledAt(dl, X1 - 1, (Y0 + Y1) / 2), 'filled to the right end');
    ok(not filledAt(dl, X1 - 0.6, Y0 + 0.6), 'the top-right corner is left out');
end);

test('the drawn gauge fill sits inside the track, at every scale', function ()
    for _, s in ipairs({ 1, 1.33, 2 }) do
        theme.s = s;
        local h = 7 * s;
        local x0, y0, x1, y1 = 10, 10, 10 + 180 * s, 10 + h;
        for _, frac in ipairs({ 0.02, 0.6, 1 }) do
            local dl = recorder();
            eq(theme.gaugeFill(dl, x0, y0, x1, y1, frac, { 0.4, 0.9, 0.4, 1 }, { 0.7, 1, 0.7, 1 }), 'capsule', 'drawn');
            allInside(dl, { x0 - 2, y0 - 2, x1 + 2, y1 + 2 }, function (px, py) return inRound(px, py, x0, y0, x1, y1, h / 2); end,
                ('scale %s frac %s'):format(s, frac));
            for _, op in ipairs(dl.ops) do eq(op, 'AddRectFilled', 'only rounded rects'); end
        end
    end
    theme.s = 1;
end);

test('theme.gauge drawn: its fill is cut from the capsule, never a narrow rounded rect', function ()
    local dl = recorder();
    theme.gauge(dl, X0, Y0, X1, Y1, 0.02, { 1, 0.5, 0, 1 });
    -- the track and the fill; the fill is under a clip
    local fill = dl.fills[2];
    ok(fill and fill[6] ~= nil, 'the fill is clipped');
    eq(fill[3] - fill[1], X1 - X0, 'the whole capsule, cut');
    allInside(dl, { X0 - 2, Y0 - 2, X1 + 2, Y1 + 2 }, inTrack, 'gauge 2%');
end);

test('nothing filled for an empty gauge', function ()
    local dl = recorder();
    eq(theme.gaugeFill(dl, X0, Y0, X1, Y1, 0, { 1, 1, 1, 1 }), 'none');
    eq(#dl.fills, 0);
end);

test('the imported fill area is XIV\'s: 0.3 of the height in from each side', function ()
    eq(theme.GAUGE_INNER, 0.3);
    -- not imported: 1 px in at 100%
    local a, b, c, d = theme.gaugeInner(0, 0, 100, 10);
    eq(a, 1); eq(b, 1); eq(c, 99); eq(d, 9);
end);

test('imported: the fill is a capsule in XIV\'s fill area, 0.3 of the height in, at 4% and full', function ()
    local raw = theme.raw;
    theme.raw = function (ref) if ref == theme.P.gaugeFill then return { ptr = 1 }; end return raw(ref); end;
    local okRun, err = pcall(function ()
        for _, s in ipairs({ 1, 1.33, 2 }) do
            theme.s = s;
            local h = 20 * s;   -- the parameter bars: 160 x 20 at 100%
            local x0, y0, x1, y1 = 10, 10, 10 + 160 * s, 10 + h;
            local a, b, c, d = theme.gaugeInner(x0, y0, x1, y1);
            ok(math.abs(a - (x0 + 0.3 * h)) < 1e-9 and math.abs(d - (y1 - 0.3 * h)) < 1e-9, 'scale ' .. s .. ': 0.3 h in');
            for _, frac in ipairs({ 0.04, 1 }) do
                local dl = recorder();
                eq(theme.gaugeFill(dl, x0, y0, x1, y1, frac, { 0.4, 0.9, 0.4, 1 }, { 0.7, 1, 0.7, 1 }), 'capsule', 'no o.piece');
                local n = allInside(dl, { x0 - 2, y0 - 2, x1 + 2, y1 + 2 },
                    function (px, py) return inRound(px, py, a, b, c, d, (d - b) / 2); end, ('scale %s frac %s'):format(s, frac));
                ok(n > 0, 'something filled');
            end
        end
    end);
    theme.raw, theme.s = raw, 1;
    if not okRun then error(err, 0); end
end);

-- ---------------------------------------------------------------- gradients
test('a gradient is drawn in whole pixel rows that meet, from top to col', function ()
    local dl = recorder();
    theme.roundFill(dl, 0, 10, 100, 40, 6, { 0, 0, 0, 1 }, { top = { 1, 1, 1, 1 }, till = 30, below = { 0.2, 0.2, 0.2, 1 } });
    local prev = 10;
    for i, f in ipairs(dl.fills) do
        local c = f[6];
        eq(c[2], prev, 'row ' .. i .. ' starts where the last ended');
        eq(c[2] % 1, 0, 'whole pixels');
        eq(f[5], 6, 'the shape\'s own radius');
        prev = c[4];
    end
    eq(prev, 40, 'down to the bottom');
    ok(dl.fills[1][7][1] > 0.9, 'light at the top');
    ok(dl.fills[#dl.fills - 1][7][1] < 0.1, 'col at till');
    eq(dl.fills[#dl.fills][7][1], 0.2, 'below till');
    allInside(dl, { -2, 8, 102, 42 }, function (px, py) return inRound(px, py, 0, 10, 100, 40, 6); end, 'gradient');
end);

test('a gradient across: its square middle stays clear of the round ends', function ()
    local dl = recorder();
    theme.hGradientFill(dl, 0, 0, 200, 4, 2, { 1, 0, 0, 1 }, { 0, 0, 1, 1 });
    local multi = 0;
    for _, f in ipairs(dl.fills) do
        if f.multi then
            multi = multi + 1;
            ok(f[1] >= 2 and f[3] <= 198, 'the middle starts after the round end');
        end
    end
    eq(multi, 1, 'one gradient rect');
    allInside(dl, { -1, -1, 201, 5 }, function (px, py) return inRound(px, py, 0, 0, 200, 4, 2); end, 'across');
    -- shaded across the fill only: the colour at the cut is the right one
    dl = recorder();
    theme.hGradientFill(dl, 0, 0, 200, 4, 2, { 1, 0, 0, 1 }, { 0, 0, 1, 1 }, 50, 50);
    for _, f in ipairs(dl.fills) do
        if f.multi then ok(math.abs(f.multi[2][3] - 1) < 0.05, 'blue at the fill\'s end'); end
    end
end);

-- ---------------------------------------------------------------- the drawn look's elements
local function noSquareFills(fn, x0, y0, x1, y1, r, what)
    local dl = recorder();
    fn(dl);
    for _, op in ipairs(dl.ops) do ok(op ~= 'AddRectFilledMultiColor', what .. ': no square gradient'); end
    allInside(dl, { x0 - 2, y0 - 2, x1 + 2, y1 + 2 }, function (px, py) return inRound(px, py, x0, y0, x1, y1, r); end, what);
end

test('drawn dropdown, lit number button and window: fills in their rounded shapes', function ()
    noSquareFills(function (dl) theme.dropdown(dl, 0, 0, 200, 24, false, false); end, 0, 0, 200, 24, 6, 'dropdown');
    noSquareFills(function (dl) theme.numButton(dl, 0, 0, 60, 24, true, false); end, 0, 0, 60, 24, 4, 'number button');
    noSquareFills(function (dl) theme.window(dl, 0, 0, 400, 300, true); end, 0, 0, 400, 300, 8, 'window');
end);

-- ---------------------------------------------------------------- round icons
test('a square icon is cut round, its own edge left out', function ()
    local dl = recorder();
    ok(theme.roundIcon(dl, { ptr = 1 }, 0, 0, 1, 1, 50, 50, 20, 0.1), 'drawn');
    local im = dl.images[1];
    eq(im.r, 20, 'rounded to a circle');
    eq(im.a[1], 30); eq(im.b[2], 70);
    ok(math.abs(im.uv0[1] - 0.1) < 1e-9 and math.abs(im.uv1[2] - 0.9) < 1e-9, 'the outer tenth left out');
end);

for k, v in pairs(saved) do package.loaded[k] = v; end
return results;
