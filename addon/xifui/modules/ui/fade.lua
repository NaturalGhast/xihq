--[[
* xifui - draws something at part strength (the UI fading out and in around a zone change).
*
* xifui draws almost everything itself on ImGui's draw lists, with colours made up front (theme.u32) or
* written out (0xFFFFFFFF for a picture). ImGui's own style alpha reaches only what goes through its
* colour table, so while fn runs at part strength:
*   - the draw lists handed out (window, foreground, background) are stand-ins that scale each colour's alpha;
*   - imgui.GetColorU32 of an RGBA colour packs it without the style alpha (the stand-in scales it, once);
*   - the style alpha is pushed too, for ImGui's own widgets (the settings window's checkboxes, text).
* Everything is put back afterwards, an error in fn included.
--]]

local imgui = require('imgui');

local M = { a = 1 };

-- The argument that is a colour, in each draw-list call (1 = the first after self). A table: several.
M.COLOR_ARG = {
    AddLine = 3, AddRect = 3, AddRectFilled = 3, AddRectFilledMultiColor = { 3, 4, 5, 6 },
    AddQuad = 5, AddQuadFilled = 5, AddTriangle = 4, AddTriangleFilled = 4,
    AddCircle = 3, AddCircleFilled = 3, AddNgon = 3, AddNgonFilled = 3,
    AddPolyline = 2, AddConvexPolyFilled = 2, AddBezierCubic = 5, AddBezierQuadratic = 4, AddBezierCurve = 5,
    AddImage = 6, AddImageRounded = 6, AddImageQuad = 10,
    PathStroke = 1, PathFillConvex = 1,
};
-- Pictures whose colour may be left out (white).
local OPTIONAL_WHITE = { AddImage = true, AddImageRounded = true, AddImageQuad = true };

local TWO24 = 16777216;

---A packed colour (ImGui's 0xAABBGGRR) with its alpha times a.
function M.scale(col, a)
    if type(col) == 'table' then
        return { col[1], col[2], col[3], (col[4] or 1) * a };
    end
    if type(col) ~= 'number' then return col; end
    if col < 0 then col = col + 4294967296; end   -- (made with bit ops: signed)
    local alpha = math.floor(col / TWO24) % 256;
    return math.floor(alpha * a + 0.5) * TWO24 + col % TWO24;
end

---An RGBA colour (0-1 each) packed as ImGui does, without the style alpha.
function M.pack(c)
    local function b(v) v = tonumber(v) or 0; if v < 0 then v = 0; elseif v > 1 then v = 1; end return math.floor(v * 255 + 0.5); end
    return b(c[4] == nil and 1 or c[4]) * TWO24 + b(c[3]) * 65536 + b(c[2]) * 256 + b(c[1]);
end

-- ---------------------------------------------------------------- the stand-in draw list

local wrappers = {};
local function wrapper(name)
    local w = wrappers[name];
    if w then return w; end
    local at = M.COLOR_ARG[name];
    if name == 'AddText' then
        -- AddText(pos, col, text) or AddText(font, size, pos, col, text)
        w = function (self, ...)
            local args = { ... };
            local n = select('#', ...);
            local i = type(args[1]) == 'table' and 2 or 4;
            if M.a < 1 then args[i] = M.scale(args[i], M.a); end
            return self.__real[name](self.__real, unpack(args, 1, n));
        end
    elseif at then
        local list = type(at) == 'table' and at or { at };
        w = function (self, ...)
            local real = self.__real;
            if M.a >= 1 then return real[name](real, ...); end
            local args = { ... };
            local n = select('#', ...);
            for _, i in ipairs(list) do
                if args[i] == nil and OPTIONAL_WHITE[name] then args[i] = 0xFFFFFFFF; end
                args[i] = M.scale(args[i], M.a);
                if i > n then n = i; end
            end
            return real[name](real, unpack(args, 1, n));
        end
    else
        w = function (self, ...) local real = self.__real; return real[name](real, ...); end
    end
    wrappers[name] = w;
    return w;
end

local proxyMeta = { __index = function (_, k) return wrapper(k); end };

---A stand-in for a draw list that fades what is drawn on it.
function M.proxy(real)
    if real == nil then return nil; end
    return setmetatable({ __real = real }, proxyMeta);
end

-- ---------------------------------------------------------------- running at part strength

local GETTERS = { 'GetWindowDrawList', 'GetForegroundDrawList', 'GetBackgroundDrawList' };

---Runs fn(...) with what it draws at strength a (0-1). At full strength it just runs; at none it doesn't.
function M.run(a, fn, ...)
    a = tonumber(a) or 1;
    if a >= 0.999 then return fn(...); end
    if a <= 0.01 then return; end
    local saved = {};
    local ok = pcall(function ()
        for _, g in ipairs(GETTERS) do
            local real = imgui[g];
            if real then
                saved[g] = real;
                imgui[g] = function (...) return M.proxy(real(...)); end
            end
        end
        local realU32 = imgui.GetColorU32;
        saved.GetColorU32 = realU32;
        imgui.GetColorU32 = function (c, ...)
            if type(c) == 'table' then return M.pack(c); end
            return realU32(c, ...);
        end
    end);
    if not ok then for k, f in pairs(saved) do imgui[k] = f; end saved = {}; end   -- then ImGui's own alpha only
    local pushed = pcall(imgui.PushStyleVar, ImGuiStyleVar_Alpha, a);
    local before = M.a;
    M.a = before * a;
    local res = { pcall(fn, ...) };
    M.a = before;
    if pushed then pcall(imgui.PopStyleVar, 1); end
    for k, f in pairs(saved) do imgui[k] = f; end
    if not res[1] then error(res[2], 0); end
    return unpack(res, 2, table.maxn(res));
end

return M;
