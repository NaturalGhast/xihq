--[[
* XIHQ - chat's look, after FFXIV's chat log: a soft dark shadow behind the lines, the channel's name over
* the input line with a round chat-mode button at its left, and the tabs joined in one bar under it with
* round +, settings and hide buttons beside it. A thin lit scrollbar runs down the log's left edge, and a
* striped arrow in its upper-right corner resizes it.
*
* Drawn with FFXIV's own chat pieces when they have been imported from your FFXIV client (theme.lua),
* otherwise with plain shapes in the same colours. k: the size factor (1 at a 15 px text size).
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local xivfont = require('modules.ui.xivfont');
local fallback = require('modules.ui.fontfallback');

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
    grow   = { 'ChatLog', 1, 5 },    -- the striped corner arrow (resize), grey
    growHi = { 'ChatLog', 1, 4 },    -- the same, lit gold under the mouse
    sbLit  = { 'ChatLogPanel', 1, 1 },   -- the scrollbar's lit thumb
    sbBar  = { 'ChatLogPanel', 1, 2 },   -- its thin track
};

local function u32(c, a) return theme.u32(c, a); end

-- A text colour packed once a frame (L.frame), not for each run: the log's runs share a few colours, and each
-- packing is a call into ImGui (its style alpha the same all through the chat's frame). Full strength only.
local packed = {};
local function textU32(c, a)
    if a ~= 1 then return u32(c, a); end
    local v = packed[c];
    if not v then v = u32(c, 1); packed[c] = v; end
    return v;
end
---The chat's frame begins: colours packed again (a theme changed, a colour picked).
function L.frame()
    for c in pairs(packed) do packed[c] = nil; end
end
L.textU32 = textU32;

-- ---------------------------------------------------------------- text

---Text's width at a size (px: the line height in screen pixels): FFXIV's typeface when it is on and has
---every character, else the ImGui font pushed now.
-- Runs fn with the chat's ImGui font at px (L.font: set by chat; nil = ImGui's own).
local function withFont(px, fn, ...)
    local pushed = px ~= L.fontPx and pcall(imgui.PushFont, L.font, math.floor(px + 0.5));
    local ok, a = pcall(fn, ...);
    if pushed then imgui.PopFont(); end
    if not ok then error(a, 0); end
    return a;
end

local function fallbackWidth(t) return fallback.width(t) or 0; end

function L.measure(t, px, face)
    if L.xiv then
        local w = xivfont.measure(t, px, face or 'body');
        if w then return w; end
    end
    return withFont(px, fallbackWidth, t);   -- (its runs in the fallbacks)
end

-- (the log draws every line on screen each frame: no tables or functions made for each run of text)
local BLACK = { 0, 0, 0 };
local WHITE3 = { 1, 1, 1 };
local SB_EDGE, SB_LIT_EDGE = { 0, 4, 0, 4 }, { 0, 8, 0, 8 };
local RA, RB = { 0, 0 }, { 0, 0 };   -- (points handed to ImGui, kept: it copies them)
local ROUND_BG, ROUND_EDGE, ROUND_GLYPH = { 0.16, 0.16, 0.16 }, { 0.55, 0.55, 0.55 }, { 0.86, 0.86, 0.84 };
local GROW_C = { 0.78, 0.80, 0.82 };
local BAR_HI, BAR_LO, BAR_CAP = { 0.36, 0.36, 0.36 }, { 0.14, 0.14, 0.14 }, { 0.25, 0.25, 0.25 };
local SB_TRACK, SB_THUMB = { 0.70, 0.70, 0.70 }, { 1.00, 0.97, 0.90 };
local SHADE, FIELD_BG, FIELD_EDGE = { 0.02, 0.02, 0.03 }, { 0.03, 0.03, 0.03 }, { 0.78, 0.78, 0.76 };
local PIP_RING, PIP_IN = { 0.90, 0.72, 0.38 }, { 1, 0.97, 0.88 };
local function pts(x0, y0, x1, y1)
    RA[1], RA[2], RB[1], RB[2] = x0, y0, x1, y1;
    return RA;
end
local SHADOW_KEY = {};   -- (packed's key for the text shadow, black at 0.85)
local function shadowU32()
    local v = packed[SHADOW_KEY];
    if not v then v = u32(BLACK, 0.85); packed[SHADOW_KEY] = v; end
    return v;
end
local AT = { 0, 0 };
local pDl, pX, pY, pSh, pC, pShadow;
local function eachPiece(piece, dx)   -- symbols and Japanese the font lacks: in the fallbacks
    if pShadow then AT[1], AT[2] = pX + dx + 1, pY + 1; pDl:AddText(AT, pSh, piece); end
    AT[1], AT[2] = pX + dx, pY;
    pDl:AddText(AT, pC, piece);
end
local function plainText(t) fallback.each(t, eachPiece); end

---Draws text with its top-left at x, y (with a shadow when asked).
function L.text(dl, x, y, t, col, px, face, shadow, alpha)
    alpha = alpha or 1;
    if L.xiv and xivfont.measure(t, px, face or 'body') then
        if shadow then
            local o = math.max(1, math.floor(px / 15 + 0.5));
            -- (drawn once with its shadow when it can be: the same picture, half the draws)
            if type(col) == 'table' and xivfont.drawShadowed(dl, x, y, t, textU32(col, alpha), px, face or 'body', o,
                    0.85 / (col[4] or 1)) then
                return;
            end
            xivfont.draw(dl, x + o, y + o, t, alpha == 1 and shadowU32() or u32(BLACK, 0.85 * alpha), px, face or 'body');
        end
        if xivfont.draw(dl, x, y, t, textU32(col, alpha), px, face or 'body') then return; end
    end
    local pushed = px ~= L.fontPx and pcall(imgui.PushFont, L.font, math.floor(px + 0.5));
    pDl, pX, pY, pC, pShadow = dl, x, y, textU32(col, alpha), shadow;
    pSh = shadow and (alpha == 1 and shadowU32() or u32(BLACK, 0.85 * alpha)) or 0;
    local ok, err = pcall(plainText, t);
    pDl = nil;
    if pushed then imgui.PopFont(); end
    if not ok then error(err, 0); end
end

---The band shadow (chat.shadow_style 'band'): one soft dark bar behind a row of text, x0..x1 its text.
L.BAND_ALPHA = 0.45;
local BAND, BA, BB = { 0, 0, 0 }, { 0, 0 }, { 0, 0 };
function L.band(dl, x0, y0, x1, y1, lh, alpha)
    if x1 <= x0 then return; end
    local pad = math.floor(lh * 0.25 + 0.5);
    BA[1], BA[2], BB[1], BB[2] = x0 - pad, y0 + 1, x1 + pad, y1 - 1;
    dl:AddRectFilled(BA, BB, u32(BAND, L.BAND_ALPHA * (alpha or 1)), (y1 - y0) * 0.5);
end

-- ---------------------------------------------------------------- pieces

---The log's background: a soft-edged dark patch, alpha 0..1.
function L.shadow(dl, x0, y0, x1, y1, k, alpha)
    if alpha <= 0.005 then return; end
    if theme.soft(dl, L.P.shadow, x0, y0, x1, y1, 0.36, 18 * k, u32(WHITE3, alpha)) then return; end
    dl:AddRectFilled(pts(x0, y0, x1, y1), RB, u32(SHADE, alpha * 0.85), 10 * k);
end

---The input line's field: dark and see-through, with a faint light edge and slightly rounded corners.
function L.field(dl, x0, y0, x1, y1, k, active)
    local r = math.min((y1 - y0) / 2, 3 * k);
    dl:AddRectFilled(pts(x0, y0, x1, y1), RB, u32(FIELD_BG, active and 0.72 or 0.55), r);
    dl:AddRect(RA, RB, u32(FIELD_EDGE, active and 0.45 or 0.32), r, 0, 1);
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
    local hi, lo = u32(BAR_HI, 0.95), u32(BAR_LO, 0.95);
    dl:AddRectFilledMultiColor(pts(x0 + h / 2, y0, x1 - h / 2, y1), RB, hi, hi, lo, lo);
    dl:AddRectFilled(pts(x0, y0, x0 + h, y1), RB, u32(BAR_CAP, 0.95), h / 2);
    dl:AddRectFilled(pts(x1 - h, y0, x1, y1), RB, u32(BAR_CAP, 0.95), h / 2);
    dl:AddRect(pts(x0, y0, x1, y1), RB, u32(BLACK, 0.6), h / 2, 0, math.max(1, k));
end

---The thin line between two tabs.
function L.sep(dl, x, y0, y1, k)
    local w = math.max(1, 2 * k);
    if theme.piece(dl, L.P.sep, x - w / 2, y0, x + w / 2, y1) then return; end
    dl:AddLine(pts(x, y0, x, y1), RB, u32(BLACK, 0.55), math.max(1, k));
    dl:AddLine(pts(x + 1, y0, x + 1, y1), RB, u32(WHITE3, 0.10), 1);
end

---A tab under the mouse (or pressed): a soft light patch.
function L.tabHover(dl, x0, y0, x1, y1, down)
    local col = u32(WHITE3, down and 0.55 or 0.35);
    if theme.piece(dl, L.P.tabHi, x0, y0, x1, y1, col) then return; end
    dl:AddRectFilled(pts(x0, y0, x1, y1), RB, u32(WHITE3, down and 0.12 or 0.07), (y1 - y0) / 3);
end

---The log's tabs lit: a tab let go here goes back in them.
function L.dropHot(dl, x0, y0, x1, y1, k)
    local r = (y1 - y0) / 2;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, u32(theme.C.gold, 0.16), r);
    dl:AddRect({ x0, y0 }, { x1, y1 }, u32(theme.C.gold, 0.90), r, 0, math.max(1.5, 2 * k));
end

---A tab being dragged (or where it would land): a see-through tab.
function L.ghost(dl, x0, y0, x1, y1, k)
    local r = (y1 - y0) / 3;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, u32({ 0.22, 0.22, 0.22 }, 0.72), r);
    dl:AddRect({ x0, y0 }, { x1, y1 }, u32(theme.C.gold, 0.65), r, 0, math.max(1, k));
end

---The tab in view: a little lighter than the others.
function L.tabActive(dl, x0, y0, x1, y1)
    if theme.piece(dl, L.P.tabHi, x0, y0, x1, y1, u32(WHITE3, 0.16)) then return; end
    dl:AddRectFilled(pts(x0, y0, x1, y1), RB, u32(WHITE3, 0.04), (y1 - y0) / 3);
end

---The small ring by a tab: gold for the tab in view; tinted for one with new lines.
function L.pip(dl, cx, cy, r, tint)
    if not tint and theme.piece(dl, L.P.pip, cx - r * 4, cy - r * 4, cx + r * 4, cy + r * 4) then return; end
    local ring = tint or PIP_RING;
    RA[1], RA[2] = cx, cy;
    dl:AddCircleFilled(RA, r, u32(ring, 1), 16);
    dl:AddCircleFilled(RA, r * 0.5, u32(tint and WHITE3 or PIP_IN, tint and 0.9 or 1), 12);
end

---The log's scrollbar, FFXIV's thin line at its left edge: a faint track and a lit thumb where you are.
---cx: the line's centre; y0, y1: the track; top, th: the thumb (from y0); state: nil, 'hover' or 'drag'.
function L.scrollbar(dl, cx, y0, y1, top, th, k, state, alpha)
    alpha = alpha or 1;
    local w = 12 * k;                     -- the pieces' width (their line is a few pixels in the middle)
    local x0 = cx - w / 2;
    local lit = state and 1 or 0.85;
    if theme.nineOf(dl, L.P.sbBar, nil, x0, y0, x0 + w, y1, SB_EDGE, k, u32(WHITE3, 0.9 * alpha)) then
        theme.nineOf(dl, L.P.sbLit, nil, x0, y0 + top - 4 * k, x0 + w, y0 + top + th + 4 * k, SB_LIT_EDGE, k,
            u32(WHITE3, lit * alpha));
        return;
    end
    local tw = math.max(1, 1.5 * k);
    dl:AddRectFilled(pts(cx - tw / 2, y0, cx + tw / 2, y1), RB, u32(SB_TRACK, 0.30 * alpha));
    local g = 2.5 * k;   -- the thumb's glow
    dl:AddRectFilled(pts(cx - tw - g, y0 + top - g, cx + tw + g, y0 + top + th + g), RB,
        u32(theme.C.accent, (state and 0.45 or 0.28) * alpha), tw + g);
    dl:AddRectFilled(pts(cx - tw, y0 + top, cx + tw, y0 + top + th), RB, u32(SB_THUMB, lit * alpha), tw);
end

---The striped arrow in the log's upper-right corner (drag it to resize): grey, gold under the mouse.
function L.grow(dl, x0, y0, x1, y1, hover, alpha)
    alpha = alpha or 1;
    local s = x1 - x0;
    -- XIV's piece has its stripes against its top edge and 6 of its 28 px clear on the right: drawn that much
    -- further right, they meet the corner (the clear part falls outside, clipped)
    local dx = s * 6 / 28;
    if theme.piece(dl, hover and L.P.growHi or L.P.grow, x0 + dx, y0, x1 + dx, y1, u32(WHITE3, alpha)) then return; end
    -- else three stripes across the corner, the shortest in it
    local col = u32(hover and theme.C.accent or GROW_C, (hover and 1 or 0.85) * alpha);
    local t = math.max(1.5, s * 0.07);
    local m = math.max(1, s * 0.08);
    for n = 0, 2 do
        local d = s * (0.30 + n * 0.22);
        dl:AddLine(pts(x1 - m - d, y0 + m, x1 - m, y0 + m + d), RB, col, t);
    end
end

---The highlight behind selected text.
function L.selection(dl, x0, y0, x1, y1)
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, u32({ 1.00, 0.82, 0.45 }, 0.32));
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

---A round button (which: 'bubble', 'plus', 'gear', 'close'). dim: drawn fainter; 'off': greyed out (it can't
---be used now: no lighting under the mouse). Returns clicked, hovered, right-clicked.
function L.round(dl, id, which, x, y, size, dim)
    RA[1], RA[2], RB[1], RB[2] = x, y, math.max(1, size), math.max(1, size);   -- ImGui stops on a zero size
    imgui.SetCursorScreenPos(RA);
    imgui.InvisibleButton(id, RB);
    local hf = package.loaded['modules.pad.hudfocus'];
    if hf and hf.stop then hf.stop(id); end   -- (a stop for the pad's Select)
    local hover = imgui.IsItemHovered();
    local off = dim == 'off';
    local down = hover and imgui.IsMouseDown(0) and not off;
    local clicked = imgui.IsItemClicked(0);
    local right = imgui.IsItemClicked(1);
    local tint = off and 0x90707070 or (down and 0xFFB0B0B0 or ((hover and 0xFFFFFFFF) or (dim and 0xB0D8D8D8 or 0xFFD8D8D8)));
    if not theme.piece(dl, L.P[which], x, y, x + size, y + size, tint) then
        local cx, cy, r = x + size / 2, y + size / 2, size / 2;
        RA[1], RA[2] = cx, cy;
        dl:AddCircleFilled(RA, r, u32(ROUND_BG, off and 0.6 or 0.95), 24);
        dl:AddCircle(RA, r - 0.5, u32(ROUND_EDGE, off and 0.4 or 0.8), 24, 1);
        local gc = (hover and not off) and WHITE3 or ROUND_GLYPH;
        glyph(dl, which, cx, cy, r, u32(gc, off and 0.35 or (dim and 0.7 or 1)));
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
---The menus' look pushed; id: the popup's, when only it is drawn (nothing pushed while it is shut: each frame).
function L.pushMenu(id)
    if id and imgui.IsPopupOpen and imgui.IsPopupOpen(id) == false then return -1; end
    local n = 0;
    for _, c in ipairs(POPUP_COLS) do
        local id = _G[c[1]];
        if id then imgui.PushStyleColor(id, c[2]); n = n + 1; end
    end
    if ImGuiStyleVar_PopupRounding then imgui.PushStyleVar(ImGuiStyleVar_PopupRounding, 6); end
    return n;
end

function L.popMenu(n)
    if n < 0 then return; end
    if n > 0 then imgui.PopStyleColor(n); end
    if ImGuiStyleVar_PopupRounding then imgui.PopStyleVar(1); end
end

return L;
