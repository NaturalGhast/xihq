--[[
* xifui - chat's look, after FFXIV's chat log: a soft dark shadow behind the lines, the channel's name over
* the input line with a round chat-mode button at its left, and the tabs joined in one bar under it with
* round +, settings and hide buttons beside it.
*
* Drawn with FFXIV's own chat pieces when they have been imported from your FFXIV client (theme.lua),
* otherwise with plain shapes in the same colours. k: the size factor (1 at a 15 px text size).
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local xivfont = require('modules.ui.xivfont');

local L = { xiv = false };

-- FFXIV's ChatLog pieces: { interface, part list, index }.
L.P = {
    shadow = { 'ChatLog', 1, 13 },   -- soft black square: the log's background
    barEnd = { 'ChatLog', 1, 7 },    -- the tab bar's rounded left end (mirrored for the right)
    bar    = { 'ChatLog', 1, 8 },    -- the tab bar's middle
    pip    = { 'ChatLog', 1, 10 },   -- the small gold ring by the tab in view
    tabHi  = { 'ChatLog', 1, 11 },   -- a soft light patch: a tab under the mouse
    sep    = { 'ChatLog', 1, 15 },   -- the thin line between tabs
    bubble = { 'ChatLog', 2, 6 },    -- round buttons
    plus   = { 'ChatLog', 2, 9 },
    gear   = { 'ChatLog', 2, 1 },
    close  = { 'ChatLog', 2, 25 },
};

local function u32(c, a) return theme.u32(c, a); end

-- ---------------------------------------------------------------- text

---Text's width at a size (px: the line height in screen pixels): FFXIV's typeface when it is on and has
---every character, else the ImGui font pushed now.
-- Runs fn with the chat's ImGui font at px (L.font: set by chat; nil = ImGui's own).
local function withFont(px, fn)
    local pushed = px ~= L.fontPx and pcall(imgui.PushFont, L.font, math.floor(px + 0.5));
    local ok, a = pcall(fn);
    if pushed then imgui.PopFont(); end
    if not ok then error(a, 0); end
    return a;
end

function L.measure(t, px, face)
    if L.xiv then
        local w = xivfont.measure(t, px, face or 'body');
        if w then return w; end
    end
    return withFont(px, function () return (imgui.CalcTextSize(t)) or 0; end);
end

---Draws text with its top-left at x, y (with a shadow when asked).
function L.text(dl, x, y, t, col, px, face, shadow, alpha)
    alpha = alpha or 1;
    if L.xiv and xivfont.measure(t, px, face or 'body') then
        if shadow then
            local o = math.max(1, math.floor(px / 15 + 0.5));
            xivfont.draw(dl, x + o, y + o, t, u32({ 0, 0, 0 }, 0.85 * alpha), px, face or 'body');
        end
        if xivfont.draw(dl, x, y, t, u32(col, alpha), px, face or 'body') then return; end
    end
    withFont(px, function ()
        if shadow then dl:AddText({ x + 1, y + 1 }, u32({ 0, 0, 0 }, 0.85 * alpha), t); end
        dl:AddText({ x, y }, u32(col, alpha), t);
    end);
end

-- ---------------------------------------------------------------- pieces

---The log's background: a soft-edged dark patch, alpha 0..1.
function L.shadow(dl, x0, y0, x1, y1, k, alpha)
    if alpha <= 0.005 then return; end
    if theme.soft(dl, L.P.shadow, x0, y0, x1, y1, 0.36, 18 * k, u32({ 1, 1, 1 }, alpha)) then return; end
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, u32({ 0.02, 0.02, 0.03 }, alpha * 0.85), 10 * k);
end

---The input line's field: dark and see-through, with a faint light edge.
function L.field(dl, x0, y0, x1, y1, k, active)
    local r = (y1 - y0) / 2;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, u32({ 0.03, 0.03, 0.03 }, active and 0.72 or 0.50), r);
    dl:AddRect({ x0, y0 }, { x1, y1 }, u32(active and theme.C.gold or { 1, 1, 1 }, active and 0.55 or 0.16), r, 0,
        math.max(1, k));
end

---The tab bar: one long rounded bar.
function L.bar(dl, x0, y0, x1, y1, k)
    local h = y1 - y0;
    local cap = math.min(h, (x1 - x0) / 2);
    if theme.piece(dl, L.P.barEnd, x0, y0, x0 + cap, y1)
        and theme.piece(dl, L.P.bar, x0 + cap, y0, x1 - cap, y1)
        and theme.piece(dl, L.P.barEnd, x1 - cap, y0, x1, y1, nil, nil, true) then
        return;
    end
    dl:AddRectFilledMultiColor({ x0 + h / 2, y0 }, { x1 - h / 2, y1 }, u32({ 0.36, 0.36, 0.36 }, 0.95),
        u32({ 0.36, 0.36, 0.36 }, 0.95), u32({ 0.14, 0.14, 0.14 }, 0.95), u32({ 0.14, 0.14, 0.14 }, 0.95));
    dl:AddRectFilled({ x0, y0 }, { x0 + h, y1 }, u32({ 0.25, 0.25, 0.25 }, 0.95), h / 2);
    dl:AddRectFilled({ x1 - h, y0 }, { x1, y1 }, u32({ 0.25, 0.25, 0.25 }, 0.95), h / 2);
    dl:AddRect({ x0, y0 }, { x1, y1 }, u32({ 0, 0, 0 }, 0.6), h / 2, 0, math.max(1, k));
end

---The thin line between two tabs.
function L.sep(dl, x, y0, y1, k)
    local w = math.max(1, 2 * k);
    if theme.piece(dl, L.P.sep, x - w / 2, y0, x + w / 2, y1) then return; end
    dl:AddLine({ x, y0 }, { x, y1 }, u32({ 0, 0, 0 }, 0.55), math.max(1, k));
    dl:AddLine({ x + 1, y0 }, { x + 1, y1 }, u32({ 1, 1, 1 }, 0.10), 1);
end

---A tab under the mouse (or pressed): a soft light patch.
function L.tabHover(dl, x0, y0, x1, y1, down)
    local col = u32({ 1, 1, 1 }, down and 0.55 or 0.35);
    if theme.piece(dl, L.P.tabHi, x0, y0, x1, y1, col) then return; end
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, u32({ 1, 1, 1 }, down and 0.12 or 0.07), (y1 - y0) / 3);
end

---The small ring by a tab: gold for the tab in view; tinted for one with new lines.
function L.pip(dl, cx, cy, r, tint)
    if not tint and theme.piece(dl, L.P.pip, cx - r * 4, cy - r * 4, cx + r * 4, cy + r * 4) then return; end
    local ring = tint or { 0.90, 0.72, 0.38 };
    dl:AddCircleFilled({ cx, cy }, r, u32(ring, 1), 16);
    dl:AddCircleFilled({ cx, cy }, r * 0.5, u32(tint and { 1, 1, 1 } or { 1, 0.97, 0.88 }, tint and 0.9 or 1), 12);
end

-- A round button's glyph, drawn when FFXIV's pieces aren't there.
local function glyph(dl, which, cx, cy, r, col)
    local t = math.max(1.5, r * 0.18);
    if which == 'plus' then
        dl:AddLine({ cx - r * 0.45, cy }, { cx + r * 0.45, cy }, col, t);
        dl:AddLine({ cx, cy - r * 0.45 }, { cx, cy + r * 0.45 }, col, t);
    elseif which == 'close' then
        dl:AddLine({ cx - r * 0.35, cy - r * 0.35 }, { cx + r * 0.35, cy + r * 0.35 }, col, t);
        dl:AddLine({ cx + r * 0.35, cy - r * 0.35 }, { cx - r * 0.35, cy + r * 0.35 }, col, t);
    elseif which == 'gear' then
        dl:AddCircle({ cx, cy }, r * 0.40, col, 8, t * 1.4);
        dl:AddCircleFilled({ cx, cy }, r * 0.14, col, 8);
    else   -- bubble
        dl:AddCircleFilled({ cx, cy - r * 0.08 }, r * 0.50, col, 16);
        dl:AddTriangleFilled({ cx - r * 0.30, cy + r * 0.20 }, { cx - r * 0.05, cy + r * 0.30 }, { cx - r * 0.45, cy + r * 0.55 }, col);
    end
end

---A round button (which: 'bubble', 'plus', 'gear', 'close'). Returns clicked, hovered, right-clicked.
function L.round(dl, id, which, x, y, size, dim)
    imgui.SetCursorScreenPos({ x, y });
    imgui.InvisibleButton(id, { size, size });
    local hover = imgui.IsItemHovered();
    local down = hover and imgui.IsMouseDown(0);
    local clicked = imgui.IsItemClicked(0);
    local right = imgui.IsItemClicked(1);
    local tint = down and 0xFFB0B0B0 or ((hover and 0xFFFFFFFF) or (dim and 0xB0D8D8D8 or 0xFFD8D8D8));
    if not theme.piece(dl, L.P[which], x, y, x + size, y + size, tint) then
        local cx, cy, r = x + size / 2, y + size / 2, size / 2;
        dl:AddCircleFilled({ cx, cy }, r, u32({ 0.16, 0.16, 0.16 }, 0.95), 24);
        dl:AddCircle({ cx, cy }, r - 0.5, u32({ 0.55, 0.55, 0.55 }, 0.8), 24, 1);
        glyph(dl, which, cx, cy, r, u32(hover and { 1, 1, 1 } or { 0.86, 0.86, 0.84 }, dim and 0.7 or 1));
    end
    return clicked, hover, right;
end

-- ---------------------------------------------------------------- menus

-- ImGui's own pop-up menus (tabs, channels, a line's sender) in FFXIV's menu colours.
local POPUP_COLS = {
    { 'ImGuiCol_PopupBg', { 0.07, 0.07, 0.07, 0.96 } },
    { 'ImGuiCol_Border', { 0.80, 0.68, 0.46, 0.55 } },
    { 'ImGuiCol_HeaderHovered', { 1.00, 0.82, 0.45, 0.18 } },
    { 'ImGuiCol_HeaderActive', { 1.00, 0.82, 0.45, 0.28 } },
    { 'ImGuiCol_FrameBg', { 0.16, 0.16, 0.16, 0.95 } },
    { 'ImGuiCol_CheckMark', { 1.00, 0.62, 0.20, 1 } },
    { 'ImGuiCol_Separator', { 0.80, 0.76, 0.68, 0.35 } },
};

---Pushes the menu colours; returns how many to pop.
function L.pushMenu()
    local n = 0;
    for _, c in ipairs(POPUP_COLS) do
        local id = _G[c[1]];
        if id then imgui.PushStyleColor(id, c[2]); n = n + 1; end
    end
    if ImGuiStyleVar_PopupRounding then imgui.PushStyleVar(ImGuiStyleVar_PopupRounding, 6); end
    return n;
end

function L.popMenu(n)
    if n > 0 then imgui.PopStyleColor(n); end
    if ImGuiStyleVar_PopupRounding then imgui.PopStyleVar(1); end
end

return L;
