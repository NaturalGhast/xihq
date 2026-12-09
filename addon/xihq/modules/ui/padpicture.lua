--[[
* XIHQ - XIV's own controller picture on the Gamepad Buttons page (from XIV's controller settings,
* ConfigPadCustomize, imported): the pad that matches the button names (Xbox or PlayStation), each button that
* does something on its own named beside it as XIV's settings do, the hovered row's buttons lit in XIV's glow.
* Not imported, the drawn look, or a Switch pad (XIV has none): nothing, the page as it was.
--]]

local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');

local M = {};

-- Each pad: its part list in ConfigPadCustomize ([1] the pad, [2] XIV's round glow), its size at 100%, and
-- where each button sits on it (100% pixels, measured on XIV's picture).
M.PADS = {
    xbox = { list = 13, w = 308, h = 204, at = {
        up = { 68, 74 }, down = { 68, 108 }, left = { 53, 92 }, right = { 85, 92 },
        y = { 239, 69 }, x = { 219, 88 }, b = { 258, 88 }, a = { 239, 108 },
        select = { 128, 86 }, start = { 178, 86 }, l3 = { 116, 125 }, r3 = { 190, 125 },
        l1 = { 70, 33 }, l2 = { 82, 13 }, r1 = { 230, 33 }, r2 = { 225, 13 } } },
    ps = { list = 12, w = 324, h = 220, at = {
        up = { 68, 80 }, down = { 68, 117 }, left = { 52, 100 }, right = { 83, 100 },
        y = { 255, 80 }, x = { 232, 103 }, b = { 277, 104 }, a = { 255, 126 },
        select = { 99, 68 }, start = { 223, 68 }, l3 = { 110, 148 }, r3 = { 207, 148 },
        l1 = { 68, 30 }, l2 = { 70, 15 }, r1 = { 255, 30 }, r2 = { 252, 15 } } },
};
M.GLOW = 2;
M.SCALE = 1.0;   -- the pad's size on the page (1080p pixels per picture pixel)
M.hot = nil;     -- the action whose row is under the mouse (set by the page each frame)

local function pad(fam) return M.PADS[fam]; end

---Whether XIV's picture for this pad is there.
function M.available(fam)
    local p = pad(fam);
    return p ~= nil and theme.raw({ 'ConfigPadCustomize', p.list }, 1) ~= nil;
end

---A control's name for the picture: its note in brackets left off ('HUD focus (the hand on the HUD)').
function M.short(label) return (tostring(label):gsub('%s*%b()', '')); end

---What each button does on its own (no button held first): { button = 'Jump / ...' }, from the binds.
function M.labels(binds, fam)
    local p = pad(fam);
    local out = {};
    if not p then return out; end
    for _, a in ipairs(binds.ACTIONS) do
        for slot = 1, binds.SLOTS do
            local k = binds.keyFor(a.id, slot);
            if k and k ~= '' and not k:find('+', 1, true) and p.at[k] then
                local name = M.short(a.label);
                out[k] = out[k] and (out[k] .. ' / ' .. name) or name;
            end
        end
    end
    return out;
end

---The buttons an action is on (each part of its chords): { button = true }.
function M.lit(binds, id)
    local out = {};
    if not id then return out; end
    for slot = 1, binds.SLOTS do
        local k = binds.keyFor(id, slot);
        for part in tostring(k or ''):gmatch('[^+]+') do out[part] = true; end
    end
    return out;
end

---Labels down one side, each at its button's height if it can be, none over another: { { btn, text, y } }.
function M.spread(list, gap)
    table.sort(list, function (a, b) return a[3] < b[3]; end);
    local last = -math.huge;
    for _, it in ipairs(list) do
        if it[3] < last + gap then it[3] = last + gap; end
        last = it[3];
    end
    return list;
end

---Text cut to fit maxW (measure(t): its width), "..." when cut.
function M.fit(text, maxW, measure)
    if measure(text) <= maxW then return text; end
    local t = text;
    while #t > 1 do
        t = t:sub(1, #t - 1):gsub('[%s/]+$', '');
        if measure(t .. '...') <= maxW then return t .. '...'; end
    end
    return t;
end

---Draws the pad at ctx.y, full width, labels left and right; moves ctx.y past it. False (nothing drawn) when
---there's no picture for this pad.
function M.draw(ctx, binds, fam)
    local p = pad(fam);
    if not (p and M.available(fam)) then return false; end
    local s, dl = theme.s, ctx.dl;
    local k = M.SCALE * s;
    local pw, ph = p.w * k, p.h * k;
    local px0, py0 = ctx.x + (ctx.w - pw) / 2, ctx.y + 10 * s;
    local ref = { 'ConfigPadCustomize', p.list };
    theme.piece(dl, ref, px0, py0, px0 + pw, py0 + ph, nil, 1);
    -- the hovered row's buttons, lit
    local lit = M.lit(binds, M.hot);
    for btn in pairs(lit) do
        local at = p.at[btn];
        if at then
            local r = 15 * k;
            local cx, cy = px0 + at[1] * k, py0 + at[2] * k;
            theme.piece(dl, ref, cx - r, cy - r, cx + r, cy + r, theme.u32({ 1, 1, 1 }, 0.85), M.GLOW);
        end
    end
    -- each button's own control, beside the pad, a line to the button
    local labels = M.labels(binds, fam);
    local left, right = {}, {};
    for btn, text in pairs(labels) do
        local at = p.at[btn];
        local it = { btn, text, py0 + at[2] * k };
        if at[1] < p.w / 2 then left[#left + 1] = it; else right[#right + 1] = it; end
    end
    local room = (ctx.w - pw) / 2 - 28 * s;
    local measure = function (t) return (W.measure(t, 12)); end
    local lineCol, dotCol = theme.u32(theme.C.line, 0.9), theme.u32(theme.C.gold, 0.9);
    local bottom = py0 + ph;
    for side, list in pairs({ l = left, r = right }) do
        for _, it in ipairs(M.spread(list, 18 * s)) do
            local at = p.at[it[1]];
            local bx, by = px0 + at[1] * k, py0 + at[2] * k;
            local text = M.fit(it[2], room, measure);
            local tw, th = W.measure(text, 12);
            local col = lit[it[1]] and theme.C.title or theme.C.text;
            local ex;
            if side == 'l' then
                ex = px0 - 10 * s;
                W.text(dl, ex - 6 * s - tw, it[3] - th / 2, text, col, 12);
            else
                ex = px0 + pw + 10 * s;
                W.text(dl, ex + 6 * s, it[3] - th / 2, text, col, 12);
            end
            dl:AddLine({ ex, it[3] }, { bx, by }, lineCol, 1 * s);
            dl:AddCircleFilled({ bx, by }, 2.5 * s, dotCol, 10);
            bottom = math.max(bottom, it[3] + th / 2);
        end
    end
    ctx.y = bottom + 14 * s;
    return true;
end

return M;
