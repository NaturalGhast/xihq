-- The HUD's bar fills stay inside their rounded frames (HP / MP / TP, the EXP bar, the target's cast gauge),
-- drawn and with XIV's pieces imported, at 4% and full.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function ok(v, what) if not v then error(what or 'expected true', 2); end end

-- ---------------------------------------------------------------- stand-ins
local saved = {};
local names = { 'imgui', 'modules.ui.gfx', 'modules.ui.xivfont', 'modules.ui.theme', 'modules.ui.windows.hud' };
for _, k in ipairs(names) do saved[k] = package.loaded[k]; end
package.loaded['imgui'] = setmetatable({ GetColorU32 = function (c) return { c[1], c[2], c[3], c[4] }; end },
    { __index = function () return function () return false; end; end });
package.loaded['modules.ui.gfx'] = { file = function () return nil; end, forget = function () end };
package.loaded['modules.ui.xivfont'] = setmetatable({}, { __index = function () return function () end; end });
package.loaded['modules.ui.theme'] = nil;
package.loaded['modules.ui.windows.hud'] = nil;
local theme = require('modules.ui.theme');
theme.ready, theme.s = false, 1;
local hud = require('modules.ui.windows.hud');

-- A draw list that keeps each fill with the clip rect in force (pictures: their box).
local function recorder()
    local dl = { fills = {}, clips = {} };
    local function clip() return dl.clips[#dl.clips]; end
    function dl:PushClipRect(a, b, intersect)
        local c = { a[1], a[2], b[1], b[2] };
        local p = clip();
        if intersect and p then c = { math.max(c[1], p[1]), math.max(c[2], p[2]), math.min(c[3], p[3]), math.min(c[4], p[4]) }; end
        self.clips[#self.clips + 1] = c;
    end
    function dl:PopClipRect() table.remove(self.clips); end
    function dl:AddRectFilled(a, b, _, r) self.fills[#self.fills + 1] = { a[1], a[2], b[1], b[2], r or 0, clip() }; end
    function dl:AddRectFilledMultiColor(a, b) self.fills[#self.fills + 1] = { a[1], a[2], b[1], b[2], 0, clip() }; end
    setmetatable(dl, { __index = function () return function () end; end });
    return dl;
end
local function inRound(px, py, x0, y0, x1, y1, r)
    if px < x0 or px > x1 or py < y0 or py > y1 then return false; end
    r = math.max(0, math.min(r, (x1 - x0) / 2, (y1 - y0) / 2));
    local cx = math.max(x0 + r, math.min(px, x1 - r));
    local cy = math.max(y0 + r, math.min(py, y1 - r));
    return (px - cx) ^ 2 + (py - cy) ^ 2 <= r * r + 1e-9;
end
local function filledAt(fills, px, py)
    for _, f in ipairs(fills) do
        local c = f[6];
        if (not c or (px >= c[1] and px <= c[3] and py >= c[2] and py <= c[4])) and inRound(px, py, f[1], f[2], f[3], f[4], f[5]) then
            return true;
        end
    end
    return false;
end
-- Every filled point of `fills` (a fine grid over box) lies in the shape; how many were filled.
local function allInside(fills, box, shape, what)
    local n = 0;
    for py = box[2] + 0.05, box[4], 0.25 do
        for px = box[1] + 0.05, box[3], 0.25 do
            if filledAt(fills, px, py) then
                n = n + 1;
                if not shape(px, py) then error(('%s: filled at %.2f, %.2f, outside the frame'):format(what, px, py), 2); end
            end
        end
    end
    return n;
end
-- The fills drawn after the first `from` (the track under them left out).
local function after(dl, from) local out = {}; for i = from + 1, #dl.fills do out[#out + 1] = dl.fills[i]; end return out; end

-- ---------------------------------------------------------------- the bars

test('HP / MP / TP: the fill inside the capsule frame, at 4% and full, drawn and imported', function ()
    for _, look in ipairs({ 'drawn', 'imported' }) do
        local realHpiece = theme.hpiece;
        if look == 'imported' then theme.hpiece = function () return true; end end   -- XIV's track and frame pieces
        for _, sc in ipairs({ 1, 1.33, 2 }) do
            theme.s = sc;
            for _, frac in ipairs({ 0.04, 1 }) do
                local x0, y0, x1, y1 = 100, 50, 100 + 177 * sc, 50 + 9 * sc;
                local dl = recorder();
                hud.paramGauge(dl, x0, y0, x1, y1, frac, { 0.3, 0.8, 0.3, 1 }, sc);
                local fills = look == 'drawn' and after(dl, 1) or dl.fills;   -- drawn: the dark track first
                local what = ('%s %.0f%% at %s'):format(look, frac * 100, sc);
                local n = allInside(fills, { x0 - 2, y0 - 2, x1 + 2, y1 + 2 },
                    function (px, py) return inRound(px, py, x0, y0, x1, y1, (y1 - y0) / 2); end, what);
                ok(n > 0, what .. ': something filled');
            end
        end
        theme.hpiece, theme.s = realHpiece, 1;
    end
end);

test('EXP bar: the fill inside its rounded rim, part full and full', function ()
    for _, frac in ipairs({ 0.04, 0.5, 1 }) do
        local x0, y0, x1, y1, s = 10, 20, 610, 24, 1;
        local dl = recorder();
        hud.expFill(dl, x0, y0, x1, y1, frac, hud.EXP_LO, hud.EXP_HI, s);
        local n = allInside(dl.fills, { x0 - 2, y0 - 2, x1 + 2, y1 + 2 },
            function (px, py) return inRound(px, py, x0, y0, x1, y1, 2 * s) and px <= x0 + (x1 - x0) * frac + 0.01; end,
            ('EXP %.0f%%'):format(frac * 100));
        ok(n > 0, 'something filled');
    end
end);

test("the target's cast gauge: casting and interrupted, inside its rounded rect", function ()
    for _, k in ipairs({ { frac = 0.04 }, { frac = 1 }, { frac = 0.04, interrupted = true }, { frac = 1, interrupted = true } }) do
        local x0, y0, x1, y1, s = 300, 40, 520, 48, 1;
        local dl = recorder();
        hud.targetGauge(dl, x0, y0, x1, y1, k, false, s);
        local what = ('cast %.0f%%%s'):format(k.frac * 100, k.interrupted and ' interrupted' or '');
        local n = allInside(after(dl, 1), { x0 - 2, y0 - 2, x1 + 2, y1 + 2 },
            function (px, py) return inRound(px, py, x0, y0, x1, y1, 2 * s); end, what);
        ok(n > 0, what .. ': something filled');
    end
end);

for _, k in ipairs(names) do package.loaded[k] = saved[k]; end
return results;
