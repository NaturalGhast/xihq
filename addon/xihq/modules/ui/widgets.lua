--[[
* XIHQ - the pieces windows are made of: buttons, tabs, slots, rows, tooltips, a right-click menu and
* drag-and-drop between windows (an action or item onto a hotbar). Drawn in the FFXIV look (theme.lua).
--]]

local imgui = require('imgui');
-- ImGui's Begin/End and Push/Pop kept whole, before any window draws (modules/ui/imguard)
require('modules.ui.imguard').install();
local theme = require('modules.ui.theme');
local xivfont = require('modules.ui.xivfont');
local fallback = require('modules.ui.fontfallback');
-- The game's text as drawn: Shift-JIS left in it decoded, characters the fonts lack in plain forms
local okEnc, enc = pcall(require, 'lib.encoding');
local shown = okEnc and enc.display or function (s) return s; end

local W = {};

local function S() return theme.s; end

-- ---------------------------------------------------------------- text

-- Text's face: bold may be a face's name ('title', 'label', 'number', 'counter'); otherwise body text.
-- In FFXIV's typefaces when they are imported (xivfont.lua), else Segoe UI (bold: semibold).
local function face(bold) return type(bold) == 'string' and bold or 'body'; end
local function xiv() return theme.xivFonts ~= false and xivfont.ready; end

-- (text is measured and drawn thousands of times a frame: no tables or functions made each time; ImGui reads
-- a point as it's given)
local BLACK, AT = { 0, 0, 0 }, { 0, 0 };
local pDl, pX, pY, pSh, pC, pShadow;
local function eachPiece(t, dx)   -- symbols and Japanese the font lacks: in the fallbacks
    if pShadow then AT[1], AT[2] = pX + dx + 1, pY + 1; pDl:AddText(AT, pSh, t); end
    AT[1], AT[2] = pX + dx, pY;
    pDl:AddText(AT, pC, t);
end
local function eachText(text) fallback.each(text, eachPiece); end
local function measurePlain(text)
    local _, h = imgui.CalcTextSize(text);
    return fallback.width(text), h;
end
-- the font at a size (theme.withFont's, without a function made for it): whether it was pushed
local function pushFont(size, bold)
    local f = bold and theme.fontBold or theme.font;
    return pcall(imgui.PushFont, f, math.floor(size * theme.s + 0.5));
end

---Text size at a font size (1080p px).
function W.measure(text, size, bold)
    text = shown(text);
    if xiv() then
        local w, h = xivfont.measure(text, (size or 15) * S(), face(bold));
        if w then return w, h; end
    end
    local pushed = pushFont(size or 15, bold);
    local ok, w, h = pcall(measurePlain, text);
    if pushed then imgui.PopFont(); end
    if not ok then error(w, 0); end
    return w or 0, h or 0;
end

---Draws text at a point.
function W.text(dl, x, y, text, col, size, bold, shadow)
    text = shown(text);
    if xiv() then
        local px, f = (size or 15) * S(), face(bold);
        if xivfont.measure(text, px, f) then
            local c = col or theme.C.text;
            if shadow ~= false then
                local o = math.max(1, math.floor(S() + 0.5));
                -- (drawn once with its shadow when it can be: the same picture, half the draws)
                if xivfont.drawShadowed(dl, x, y, text, theme.u32(c), px, f, o, 0.75 / (c[4] or 1)) then return; end
                xivfont.draw(dl, x + o, y + o, text, theme.u32(BLACK, 0.75), px, f);
            end
            xivfont.draw(dl, x, y, text, theme.u32(c), px, f);
            return;
        end
    end
    local pushed = pushFont(size or 15, bold);
    pDl, pX, pY, pSh, pC, pShadow = dl, x, y, theme.u32(BLACK, 0.75), theme.u32(col or theme.C.text), shadow ~= false;
    local ok, err = pcall(eachText, text);
    pDl = nil;
    if pushed then imgui.PopFont(); end
    if not ok then error(err, 0); end
end

---Draws text so its right edge is at x; its width.
function W.textRight(dl, x, y, text, col, size, bold, shadow)
    local w = W.measure(text, size, bold);
    W.text(dl, x - w, y, text, col, size, bold, shadow);
    return w;
end

function W.textCentre(dl, cx, y, text, col, size, bold, shadow)
    local w = W.measure(text, size, bold);
    W.text(dl, cx - w / 2, y, text, col, size, bold, shadow);
end

---Splits text into lines no wider than width.
function W.wrap(text, width, size)
    local lines = {};
    for para in (tostring(text) .. '\n'):gmatch('(.-)\n') do
        local line = '';
        for word in para:gmatch('%S+') do
            local try = line == '' and word or (line .. ' ' .. word);
            if line ~= '' and W.measure(try, size) > width then
                lines[#lines + 1] = line;
                line = word;
            else
                line = try;
            end
        end
        lines[#lines + 1] = line;
    end
    return lines;
end

---Seconds as a recast: 42, 1:05, 1:02:05.
function W.fmtTime(t)
    if t >= 3600 then return ('%d:%02d:%02d'):format(math.floor(t / 3600), math.floor(t % 3600 / 60), math.floor(t % 60)); end
    if t >= 60 then return ('%d:%02d'):format(math.floor(t / 60), math.floor(t % 60)); end
    return ('%.0f'):format(math.ceil(t));
end

-- ---------------------------------------------------------------- controls

---Whether the last item is under the mouse, or (a gamepad in the windows, modules/pad/nav) the pad's nav is on it:
---only while the pad is the input in use. (ImGui's focus stays on what the mouse last clicked: a hotbar slot clicked
---after the pad had been in a window counted as hovered for good, its tooltip never going.)
function W.over()
    if imgui.IsItemHovered() then return true; end
    local nav = package.loaded['modules.pad.nav'];
    if not (nav and nav.here == true) then return false; end
    if nav.padActive and nav.padActive() ~= true then return false; end
    if nav.onHud and nav.onHud() then return false; end   -- a HUD element: only the mouse's (the pad's nav never goes there)
    return imgui.IsItemFocused() == true;
end

---A slider's value moved by the pad: while the pad's nav is on the last item, D-pad (or stick) left / right step
---it (held: again and again, then faster) instead of moving to the item beside it. Returns the value.
function W.nudge(v, lo, hi, step)
    local nav = package.loaded['modules.pad.nav'];
    if not (nav and nav.here) or imgui.IsItemFocused() ~= true then return v; end
    nav.holdLR = true;
    local d = nav.nudge or 0;
    if d == 0 then return v; end
    step = step or 1;
    local n = nav.nudgeFast and math.max(1, math.floor((hi - lo) / step / 40)) or 1;
    local nv = math.max(lo, math.min(hi, (tonumber(v) or lo) + d * n * step));
    nv = lo + math.floor((nv - lo) / step + 0.5) * step;
    return math.max(lo, math.min(hi, nv));
end

---A choice's left / right with the pad on it (the last item): options { { label, fn } }, current its label. Steps
---to the one before or after (no wrap) and calls it. True when it did.
function W.nudgeChoice(options, current)
    local nav = package.loaded['modules.pad.nav'];
    if not (nav and nav.here) or imgui.IsItemFocused() ~= true or type(options) ~= 'table' then return false; end
    nav.holdLR = true;
    local d = nav.nudge or 0;
    if d == 0 or nav.nudgeFast then return false; end
    local at;
    for i, o in ipairs(options) do if o[1] == current then at = i; end end
    local to = options[(at or 0) + d];
    if not at or not to or type(to[2]) ~= 'function' then return false; end
    to[2]();
    return true;
end

---Whether the pad pressed the last item this frame (modules/pad/nav, in the windows): btn 0 confirm (a click),
---1 X (a right-click), 2 Y (a double-click: use, equip).
function W.padClicked(btn)
    local nav = package.loaded['modules.pad.nav'];
    if not (nav and nav.here) then return false; end
    local now = (btn == 1 and nav.rightNow) or (btn == 2 and nav.yNow) or (btn == 0 and nav.clickNow);
    local focused = imgui.IsItemFocused() == true or (nav.isCur and nav.isCur()) == true;
    if focused and nav.offer then nav.offer(btn); end
    return now == true and focused;
end

---What a face button does on the focused element, for the pad's hint pill (modules/pad/overlay): btn 0 (A),
---1 (X) or 2 (Y), after the item. 'Equip', 'Set to Hotbar'.
function W.padOffer(btn, label)
    local nav = package.loaded['modules.pad.nav'];
    if not (nav and nav.here and nav.offer) then return; end
    local ok, focused = pcall(imgui.IsItemFocused);
    if ok and focused == true then nav.offer(btn, label); end
end

---After a button (id, its box): for the pad (modules/pad/nav), in the window with the focus. Says where it is (the
---D-pad's moves), takes the pad when a move goes to it, and when the pad was just sent to its window (or menu) and
---nothing there has it yet, the first one takes it.
function W.navItem(id, x, y, w, h)
    local hf = package.loaded['modules.pad.hudfocus'];
    if hf and hf.on then
        hf.item(id, x, y, w, h);
        W.lastNav = { id = id, x = x, y = y };   -- (the click shim's: the item just drawn)
    end
    local nav = package.loaded['modules.pad.nav'];
    if not (nav and nav.here) then return; end
    if not imgui.IsWindowFocused(ImGuiFocusedFlags_RootAndChildWindows) then return; end
    if W.focusFirst then W.focusFirst = nil; nav.focusTo = id; end   -- (W.focusFirst: the next item drawn takes the pad)
    nav.lastItem = { id = id, x = x, y = y };
    local focused = imgui.IsItemFocused() == true;
    if focused then nav.wantInit = false; end
    if nav.focusTo ~= nil and nav.focusTo == id then
        -- the pad's place now (modules/pad/nav: M.cur), whether ImGui's focus lands this frame or not
        nav.focusTo, nav.wantInit = nil, false;
        nav.cur, nav.curPending, nav.curAt = id, nav.RETRY or 10, nav.frameNo;
        pcall(imgui.SetKeyboardFocusHere, -1);
        if not W.shown() then pcall(imgui.SetScrollHereY, 0.5); end   -- (out of sight in a list: scrolled to it)
    elseif nav.cur == id and not focused and (nav.curPending or 0) > 0 then
        -- ImGui's focus missed it (another child window, A still held): asked again, a few frames at most
        nav.curPending = nav.curPending - 1;
        local dbg = package.loaded['lib.debug'];
        if dbg and dbg.on and nav.curPending == (nav.RETRY or 10) - 1 then dbg.log('pad: focus missed %s: again', id); end
        pcall(imgui.SetKeyboardFocusHere, -1);
    elseif nav.wantInit and not focused and nav.initAt ~= nav.frameNo then
        nav.initAt = nav.frameNo;
        pcall(imgui.SetKeyboardFocusHere, -1);
    end
    if nav.item then nav.item(id, x, y, w, h, focused, W.navScope); end
end
W.navInit = function () end;   -- (older callers)

local function xy(a, b)
    if type(a) == 'table' then return a.x or a[1], a.y or a[2]; end
    return a, b;
end

---W.navItem for the button just drawn by hand (imgui.InvisibleButton), its box read back.
function W.navLast(id)
    local nav = package.loaded['modules.pad.nav'];
    local hf = package.loaded['modules.pad.hudfocus'];
    if not (nav and nav.here) and not (hf and hf.on) then return; end
    local ok, x0, y0, x1, y1 = pcall(function ()
        local a, b = xy(imgui.GetItemRectMin());
        local c, d = xy(imgui.GetItemRectMax());
        return a, b, c, d;
    end);
    if ok and tonumber(x0) and tonumber(x1) then W.navItem(id, x0, y0, x1 - x0, y1 - y0); end
end

local HIT_SIZE = { 1, 1 };   -- (ImGui reads it as the button is made: one table for every widget's hit box)
local function hit(id, w, h)
    local x, y = imgui.GetCursorScreenPos();
    HIT_SIZE[1], HIT_SIZE[2] = math.max(1, w), math.max(1, h);
    imgui.InvisibleButton(id, HIT_SIZE);
    W.navItem(id, x, y, w, h);
    return x, y, W.over(), imgui.IsItemActive();
end
W.hit = hit;

---Whether the last item is in sight (inside its window's clip rect). A long list draws only what is: one
---window's draw list holds at most 65,536 vertices (16-bit indices, and the game's renderer has no vertex
---offset), and past that its shapes join the wrong points: smeared slices of text and pictures.
function W.shown()
    local ok, vis = pcall(imgui.IsItemVisible);
    return not ok or vis ~= false;
end

---A button with a label. Returns true when clicked. off: greyed, and takes no clicks.
function W.button(id, label, w, h, off)
    local s = S();
    h = h or 28 * s;
    local x, y, hover, down = hit(id, w, h);
    if off then hover, down = false, false; end
    local dl = imgui.GetWindowDrawList();
    theme.button(dl, x, y, x + w, y + h, down and 'down' or (hover and 'hover' or nil));
    if off then dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32({ 0, 0, 0 }, 0.45), h / 2); end
    local tw, th = W.measure(label, 14);
    W.text(dl, x + (w - tw) / 2, y + (h - th) / 2, label, off and theme.C.dim or (hover and theme.C.title or theme.C.text), 14);
    return not off and imgui.IsItemClicked(0);
end

---A round gear button, size across (settings for what it sits beside). Returns true when clicked.
function W.gear(id, size)
    local x, y, hover = hit(id, size, size);
    theme.gearButton(imgui.GetWindowDrawList(), x, y, x + size, y + size, hover);
    return imgui.IsItemClicked(0);
end

---A tab bar drawn in the window with the focus, while the pad is in the windows (modules/pad/nav): L1 / R1 step
---it (wrapping). Returns the tab now and whether L1 / R1 step this one (its LB / RB badges lit). The first tab
---bar drawn in the window a frame is the one stepped.
function W.padTabs(n, current)
    local nav = package.loaded['modules.pad.nav'];
    if not (nav and nav.here) then return current, false; end
    if not imgui.IsWindowFocused(ImGuiFocusedFlags_RootAndChildWindows) then return current, false; end
    if nav.tabsAt == nav.frameNo then return current, false; end
    nav.tabsAt = nav.frameNo;
    if (nav.tabStep or 0) ~= 0 and n > 1 then
        current = ((current or 1) - 1 + nav.tabStep) % n + 1;
        nav.tabStep = 0;
    end
    return current, true;
end

---A second tab row (under a tab: Inventory's bags, the Journal's Current / Complete) in the window with the focus:
---L2 or R2 held + L1 / R1 step it (wrapping). As W.padTabs: the tab now, and whether this row is stepped.
function W.padSubTabs(n, current)
    local nav = package.loaded['modules.pad.nav'];
    if not (nav and nav.here) then return current, false; end
    if not imgui.IsWindowFocused(ImGuiFocusedFlags_RootAndChildWindows) then return current, false; end
    if nav.subAt == nav.frameNo then return current, false; end
    nav.subAt = nav.frameNo;
    if (nav.subStep or 0) ~= 0 and n > 1 then
        current = ((current or 1) - 1 + nav.subStep) % n + 1;
        nav.subStep = 0;
    end
    return current, true;
end

---Whether tab rows show LB / RB at their ends: gamepad mode.
function W.padBadges()
    local p = package.loaded['modules.pad.init'];
    if not (p and type(p.inUse) == 'function') then return false; end
    local ok, on = pcall(p.inUse);
    return ok and on == true;
end

---LB or RB (which: 'l1' / 'r1', or a chord: 'l2+l1') as the pad names it, left edge at x, centred on cy; dim where the shoulders don't
---step that row (live false). Returns its width; draws nothing given no draw list (measuring).
function W.padBadge(dl, x, cy, which, live)
    local ok, ov = pcall(require, 'modules.pad.overlay');
    if not ok then return 0; end
    local okF, fam = pcall(ov.family);
    local okW, w = pcall(ov.shoulder, dl, x, cy, 20 * S(), which, okF and fam or 'xbox', theme, W, false, live ~= false and 1 or 0.45);
    return okW and w or 0;
end

local function ends(sub) if sub then return 'l2+l1', 'l2+r1'; end return 'l1', 'r1'; end

---The room LB / RB take at a tab row's ends (a badge and a gap; sub: a second row's LT+LB / LT+RB); 0 outside
---gamepad mode.
function W.badgeRoom(sub)
    if not W.padBadges() then return 0; end
    local l, r = ends(sub);
    return math.max(W.padBadge(nil, 0, 0, l), W.padBadge(nil, 0, 0, r)) + 6 * S();
end

---LB at x0, RB ending at x1, centred on cy (a tab row's ends; live: the shoulders step it; sub: a second row's).
function W.tabEnds(dl, x0, x1, cy, live, sub)
    local l, r = ends(sub);
    W.padBadge(dl, x0, cy, l, live);
    W.padBadge(dl, x1 - W.padBadge(nil, 0, 0, r), cy, r, live);
end

---The pad's shoulder button ('l1' / 'r1') as a small key cap at x, y (h high), named as the pad names it (LB / RB,
---L1 / R1). Returns its width; draws nothing given no draw list (measuring).
function W.padHint(dl, x, y, h, which)
    local s = S();
    local fam;
    local okP, pad = pcall(require, 'modules.pad.init');
    if okP and pad.family then local ok, f = pcall(pad.family); if ok then fam = f; end end
    local okB, binds = pcall(require, 'modules.pad.binds');
    local name = okB and binds.label(which, fam) or which:upper();
    local tw, th = W.measure(name, 12);
    local w = tw + 12 * s;
    if dl then
        local ch = math.min(h, 20 * s);
        local cy = y + (h - ch) / 2;
        dl:AddRectFilled({ x, cy }, { x + w, cy + ch }, theme.u32(theme.C.bgDark, 1), ch / 2);
        dl:AddRect({ x, cy }, { x + w, cy + ch }, theme.u32(theme.C.line, 1), ch / 2);
        W.text(dl, x + (w - tw) / 2, cy + (ch - th) / 2, name, theme.C.title, 12);
    end
    return w;
end

---A row of FFXIV tabs across a width; returns the chosen index. labels: strings. They share the width
---evenly when they fit, else each is as wide as its name, wrapping to another row. dots: [i] = true, a glowing
---dot on that tab (something waits there).
function W.tabs(id, labels, current, width, dots)
    local s = S();
    local h = 30 * s;
    local gap = 2 * s;
    local dl = imgui.GetWindowDrawList();
    local bx = imgui.GetCursorScreenPos();
    if type(bx) == 'table' then bx = bx.x or bx[1]; end
    local by = select(2, imgui.GetCursorScreenPos());
    if type(by) ~= 'number' then local p = imgui.GetCursorScreenPos(); by = type(p) == 'table' and (p.y or p[2]) or 0; end
    local live;
    current, live = W.padTabs(#labels, current);   -- L1 / R1 with the pad
    local room = W.badgeRoom();   -- (gamepad mode: LB / RB at the row's ends)
    local full = width;
    width = width - 2 * room;
    local _, sl = theme.tabShape(0, 0, 0, h);
    local need, widths = 0, {};
    for i, label in ipairs(labels) do
        widths[i] = math.max(90 * s, W.measure(label, 14) + 44 * s);
        need = need + widths[i] + (i > 1 and gap or 0);
    end
    local even = need <= width and #labels > 1;
    local used = 0;
    for i, label in ipairs(labels) do
        local on = i == current;
        local tw = even and (width - gap * (#labels - 1)) / #labels or widths[i];
        local row = i == 1;
        if i > 1 then
            if used + gap + tw <= width + 1 then imgui.SameLine(0, gap); used = used + gap; else used = 0; row = true; end
        end
        if row and room > 0 then   -- (a row's start: past LB)
            local cx, cy = imgui.GetCursorScreenPos();
            if type(cx) == 'table' then cy = cx.y or cx[2]; end
            imgui.SetCursorScreenPos({ bx + room, cy });
        end
        used = used + tw;
        local x, y, hover = hit(id .. i, tw, h);
        theme.tab(dl, x, y, x + tw, y + h, on, hover);
        local pt = theme.tabShape(x, y, x + tw, y + h);
        local lw, lh = W.measure(label, 14);
        W.text(dl, x + pt + (tw - pt - sl - lw) / 2, y + (h - lh) / 2, label,
            on and theme.C.title or (hover and theme.C.title or theme.C.text), 14);
        if dots and dots[i] then W.glowDot(dl, x + pt + (tw - pt - sl - lw) / 2 - 10 * s, y + h / 2, 3.5 * s); end
        if imgui.IsItemClicked(0) then current = i; end
    end
    if room > 0 then W.tabEnds(dl, bx, bx + full, by + h / 2, live); end
    return current;
end

---Moves the cursor to (x, y) below a widget drawn by hand. A zero-size item there first, then the cursor put
---back on it: newer ImGui stops with an error when a window or child ends with the cursor moved past its last
---item, and this keeps the layout exactly as a bare SetCursorScreenPos would. Not enough on its own at the
---very end of a window: ImGui rounds the item's bottom down, so a y with a fraction (a scale like 1.33) is
---still past it. modules/ui/imguard ends every window and child on an item at its top-left for that.
function W.reach(x, y)
    imgui.SetCursorScreenPos({ x, y });
    imgui.Dummy({ 0, 0 });
    imgui.SetCursorScreenPos({ x, y });
end

---Joined buttons, one of which is chosen (ringed in gold); returns the chosen index. sub: a second tab row (the
---pad's L2 / R2 + L1 / R1 step it; LT+LB / LT+RB at its ends in gamepad mode).
function W.segmented(id, labels, current, width, sub)
    local s = S();
    local h = 26 * s;
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = imgui.GetCursorScreenPos();
    local rx0 = x0;
    local n = #labels;
    if sub then
        local live;
        current, live = W.padSubTabs(n, current);
        local room = W.badgeRoom(true);
        if room > 0 then
            W.tabEnds(dl, x0, x0 + width, y0 + h / 2, live, true);
            x0, width = x0 + room, width - 2 * room;
        end
    end
    local sw = width / n;
    dl:AddRectFilled({ x0, y0 }, { x0 + width, y0 + h }, theme.u32({ 0.05, 0.05, 0.05 }, 0.85), h / 2);
    dl:AddRect({ x0, y0 }, { x0 + width, y0 + h }, theme.u32({ 1, 1, 1 }, 0.14), h / 2, 0, 1 * s);
    for i, label in ipairs(labels) do
        local bx = x0 + (i - 1) * sw;
        imgui.SetCursorScreenPos({ bx, y0 });
        local _, _, hover = hit(id .. i, sw, h);
        local on = i == current;
        if on then
            dl:AddRectFilled({ bx + 2 * s, y0 + 2 * s }, { bx + sw - 2 * s, y0 + h - 2 * s }, theme.u32({ 0.30, 0.28, 0.24 }, 0.95), h / 2);
            dl:AddRect({ bx + 1 * s, y0 + 1 * s }, { bx + sw - 1 * s, y0 + h - 1 * s }, theme.u32(theme.C.accent, 0.95), h / 2, 0, 1.5 * s);
        elseif hover then
            dl:AddRectFilled({ bx + 2 * s, y0 + 2 * s }, { bx + sw - 2 * s, y0 + h - 2 * s }, theme.u32({ 1, 1, 1 }, 0.07), h / 2);
        end
        if i > 1 and not on and i - 1 ~= current then
            dl:AddLine({ bx, y0 + 6 * s }, { bx, y0 + h - 6 * s }, theme.u32({ 1, 1, 1 }, 0.15), 1);
        end
        local lw, lh = W.measure(label, 13);
        W.text(dl, bx + (sw - lw) / 2, y0 + (h - lh) / 2, label, on and theme.C.title or theme.C.dim, 13);
        if imgui.IsItemClicked(0) then current = i; end
    end
    W.reach(rx0, y0 + h + 4 * s);
    return current;
end

---A value with - and + either side (FFXIV's stepper); returns -1, 0 or 1 for the button clicked.
function W.stepper(id, text, width)
    local s = S();
    local h = 26 * s;
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = imgui.GetCursorScreenPos();
    local out = 0;
    for k, dir in ipairs({ -1, 1 }) do
        local bx = dir < 0 and x0 or x0 + width - h;
        imgui.SetCursorScreenPos({ bx, y0 });
        local _, _, hover, down = hit(id .. k, h, h);
        local cx, cy = bx + h / 2, y0 + h / 2;
        dl:AddCircleFilled({ cx, cy }, h / 2, theme.u32(hover and { 0.36, 0.34, 0.30 } or { 0.20, 0.20, 0.20 }, 0.95), 20);
        dl:AddCircle({ cx, cy }, h / 2, theme.u32({ 1, 1, 1 }, hover and 0.35 or 0.15), 20, 1 * s);
        local c = theme.u32(down and theme.C.accent or theme.C.title);
        dl:AddLine({ cx - h * 0.22, cy }, { cx + h * 0.22, cy }, c, 2 * s);
        if dir > 0 then dl:AddLine({ cx, cy - h * 0.22 }, { cx, cy + h * 0.22 }, c, 2 * s); end
        if imgui.IsItemClicked(0) then out = dir; end
    end
    local mx0, mx1 = x0 + h + 4 * s, x0 + width - h - 4 * s;
    dl:AddRectFilled({ mx0, y0 }, { mx1, y0 + h }, theme.u32({ 0.04, 0.04, 0.04 }, 0.9), 3 * s);
    local tw, th = W.measure(text, 14, 'number');
    W.text(dl, (mx0 + mx1) / 2 - tw / 2, y0 + (h - th) / 2, text, theme.C.title, 14, 'number');
    W.reach(x0, y0 + h + 4 * s);
    return out;
end

---A tick box's face at a point, b across (FFXIV's: filled orange with a tick when on).
function W.tick(dl, bx, by, b, on, hover)
    local s = S();
    if on then
        dl:AddRectFilled({ bx, by }, { bx + b, by + b }, theme.u32(theme.C.orange, hover and 1 or 0.92), 2 * s);
        local c = theme.u32({ 0.15, 0.08, 0.02 }, 1);
        dl:AddLine({ bx + b * 0.22, by + b * 0.52 }, { bx + b * 0.42, by + b * 0.72 }, c, 2.2 * s);
        dl:AddLine({ bx + b * 0.42, by + b * 0.72 }, { bx + b * 0.80, by + b * 0.28 }, c, 2.2 * s);
    else
        dl:AddRectFilled({ bx, by }, { bx + b, by + b }, theme.u32({ 0.04, 0.04, 0.04 }, 0.9), 2 * s);
    end
    dl:AddRect({ bx, by }, { bx + b, by + b }, theme.u32(hover and theme.C.accent or { 0.75, 0.73, 0.68 }, on and 0.9 or 0.6), 2 * s, 0, 1 * s);
end

---A tick box with a label (FFXIV's: filled orange with a tick when on); returns the new value.
function W.toggle(id, label, on)
    local s = S();
    local lw, lh = W.measure(label, 13);
    local h = 24 * s;
    local x, y, hover = hit(id, 24 * s + lw, h);
    local dl = imgui.GetWindowDrawList();
    local b = 16 * s;
    W.tick(dl, x + 1 * s, y + (h - b) / 2, b, on, hover);
    W.text(dl, x + 24 * s, y + (h - lh) / 2, label, hover and theme.C.title or theme.C.text, 13);
    if imgui.IsItemClicked(0) then return not on; end
    return on;
end

---The small "E" FFXI puts on gear you're wearing, in a slot's corner.
function W.equippedMark(dl, x0, y0)
    local s = S();
    local r = 8 * s;
    local cx, cy = x0 + r + 2 * s, y0 + r + 2 * s;
    dl:AddCircleFilled({ cx, cy }, r, theme.u32({ 0.12, 0.10, 0.06 }, 0.95), 16);
    dl:AddCircle({ cx, cy }, r, theme.u32(theme.C.accent), 16, 1.5 * s);
    W.textCentre(dl, cx, cy - 7 * s, 'E', theme.C.accent, 11, true);
end

---A square slot. Returns hovered, left-clicked, right-clicked, double-clicked, and its box (one table for every
---slot: use it before drawing the next, don't keep it).
local DIM_BLACK = { 0, 0, 0 };
local SLOT_BOX, SLOT_A, SLOT_B = { 0, 0, 0, 0 }, { 0, 0 }, { 0, 0 };
local NO_SLOT_OPTS = {};
function W.slot(id, size, icon, opts)
    opts = opts or NO_SLOT_OPTS;
    local x, y, hover = hit(id, size, size);
    local dl = opts.dl or imgui.GetWindowDrawList();   -- (opts.dl: the window's, the caller's already)
    if opts.draw then
        opts.draw(dl, x, y, x + size, y + size, hover);
    else
        theme.slot(dl, x, y, x + size, y + size, icon, hover);
    end
    if opts.count and opts.count > 1 then
        W.textRight(dl, x + size - 3 * S(), y + size - 16 * S(), tostring(opts.count), theme.C.title, 13, 'number');
    end
    SLOT_A[1], SLOT_A[2], SLOT_B[1], SLOT_B[2] = x, y, x + size, y + size;
    if opts.dim then dl:AddRectFilled(SLOT_A, SLOT_B, theme.u32(DIM_BLACK, 0.55), 5 * S()); end
    if opts.worn then W.equippedMark(dl, x, y); end
    if opts.selected then dl:AddRect(SLOT_A, SLOT_B, theme.u32(theme.C.accent), 5 * S(), 0, 2.5 * S()); end
    SLOT_BOX[1], SLOT_BOX[2], SLOT_BOX[3], SLOT_BOX[4] = x, y, x + size, y + size;
    if not hover then return false, false, false, W.padClicked(2), SLOT_BOX; end   -- (not under the mouse: no click on it)
    return hover, imgui.IsItemClicked(0), imgui.IsItemClicked(1), imgui.IsMouseDoubleClicked(0) or W.padClicked(2),
        SLOT_BOX;
end

-- Small gold marks drawn before a heading (FFXIV puts a little picture there).
W.MARKS = {
    diamond = function (dl, x, y, r, c)
        dl:AddQuadFilled({ x, y - r }, { x + r, y }, { x, y + r }, { x - r, y }, c);
    end,
    sword = function (dl, x, y, r, c)
        -- a blade from the lower left to the upper right, a crossguard, a grip
        local w = r * 0.22;
        dl:AddQuadFilled({ x - r * 0.35 - w, y + r * 0.35 - w }, { x + r * 0.9, y - r * 0.9 },
            { x - r * 0.35 + w, y + r * 0.35 + w }, { x - r * 0.25, y + r * 0.25 }, c);
        dl:AddLine({ x - r * 0.75, y + r * 0.05 }, { x - r * 0.05, y + r * 0.75 }, c, r * 0.3);
        dl:AddLine({ x - r * 0.45, y + r * 0.45 }, { x - r * 0.9, y + r * 0.9 }, c, r * 0.3);
    end,
    shield = function (dl, x, y, r, c)
        dl:AddQuadFilled({ x - r * 0.8, y - r * 0.8 }, { x + r * 0.8, y - r * 0.8 }, { x + r * 0.7, y + r * 0.1 }, { x - r * 0.7, y + r * 0.1 }, c);
        dl:AddTriangleFilled({ x - r * 0.7, y + r * 0.1 }, { x + r * 0.7, y + r * 0.1 }, { x, y + r }, c);
    end,
    star = function (dl, x, y, r, c)
        for k = 0, 3 do
            local a = k * math.pi / 4;
            local dx, dy = math.cos(a) * r, math.sin(a) * r;
            dl:AddLine({ x - dx, y - dy }, { x + dx, y + dy }, c, (k % 2 == 0) and r * 0.4 or r * 0.25);
        end
    end,
    orb = function (dl, x, y, r, c)
        dl:AddCircleFilled({ x, y }, r * 0.8, c, 16);
        dl:AddCircleFilled({ x - r * 0.25, y - r * 0.25 }, r * 0.3, theme.u32({ 1, 1, 0.9 }, 0.6), 12);
    end,
    figure = function (dl, x, y, r, c)
        dl:AddCircleFilled({ x, y - r * 0.55 }, r * 0.38, c, 12);
        dl:AddQuadFilled({ x - r * 0.6, y + r }, { x - r * 0.45, y - r * 0.05 }, { x + r * 0.45, y - r * 0.05 }, { x + r * 0.6, y + r }, c);
    end,
};

---A heading drawn at a point, with a light rule under it across w; returns where the next line goes.
---mark: a W.MARKS name (default: diamond; false for none).
function W.headingAt(dl, x, y, w, text, mark)
    local s = S();
    local tx = x;
    if mark ~= false then
        local m = W.MARKS[mark or 'diamond'] or W.MARKS.diamond;
        m(dl, x + 7 * s, y + 10 * s, 6 * s, theme.u32(theme.C.gold, 0.95));
        tx = x + 18 * s;
    end
    W.text(dl, tx, y, text, theme.C.head, 15);
    theme.rule(dl, x, x + w, y + 22 * s);
    return y + 28 * s;
end

---A heading as an item in the layout.
function W.heading(text, width, mark)
    local s = S();
    local x, y = hit('##h_' .. text, width, 28 * s);
    W.headingAt(imgui.GetWindowDrawList(), x, y, width, text, mark);
end

---A form label: gold small capitals (FFXIV's serif face).
function W.label(dl, x, y, text, size, col)
    W.text(dl, x, y, text, col or theme.C.gold, size or 13, 'label');
end

---A count in FFXIV's outlined orange digits, its right edge at x (0/100).
function W.counter(dl, x, y, text, size)
    W.textRight(dl, x, y, text, theme.C.orange, size or 15, 'counter');
end

---A centred grey sentence for an empty list.
function W.empty(dl, cx, cy, text)
    local w, h = W.measure(text, 15);
    W.text(dl, cx - w / 2, cy - h / 2, text, theme.C.dim, 15);
end

-- ---------------------------------------------------------------- an action's picture

-- FFXI's elements: fire, ice, wind, earth, lightning, water, light, dark.
W.ELEMENT = {
    [0] = { 0.95, 0.38, 0.25 }, { 0.45, 0.78, 0.98 }, { 0.45, 0.88, 0.50 }, { 0.82, 0.66, 0.35 },
    { 0.78, 0.50, 0.98 }, { 0.30, 0.55, 0.98 }, { 0.98, 0.95, 0.75 }, { 0.55, 0.35, 0.70 },
};
local KIND = { ja = { 0.92, 0.72, 0.35 }, ws = { 0.95, 0.50, 0.30 }, pet = { 0.60, 0.85, 0.60 }, cmd = { 0.70, 0.70, 0.75 }, macro = { 0.55, 0.75, 0.95 } };

local okIcons, icons = nil, nil;
local GA, GB, GUV0, GUV1 = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 1, 1 };   -- (points handed to ImGui, kept: it copies them)
local GREY = { 0.7, 0.7, 0.7 };
local DARK = setmetatable({}, { __mode = 'k' });   -- a glyph's colour -> its disc's dark copy
local INITIALS, nInitials = {}, 0;                 -- an action's name -> the two letters on its glyph
local function initials(name)
    local init = INITIALS[name];
    if init then return init; end
    init = name:gsub('[^%w%s]', ''):gsub('(%w)%w*%s*', '%1'):sub(1, 2);
    if #init < 2 then init = name:sub(1, 2); end
    if nInitials >= 1024 then INITIALS, nInitials = {}, 0; end
    INITIALS[name], nInitials = init, nInitials + 1;
    return init;
end
W.glyphInitials = initials;

-- The draw list's methods for a glyph, looked up once a list (a bar draws all its slots on one), not each glyph:
-- Ashita's draw list makes a function each time a method is looked up on it.
local glyphDl, glyphFill, glyphRing;
local function glyphMethods(dl)
    if dl ~= glyphDl then glyphDl, glyphFill, glyphRing = dl, dl.AddCircleFilled, dl.AddCircle; end
    return glyphFill, glyphRing;
end

---Draws an action as a glyph: a disc in its element's colour (or its kind's) with its initials; or, when the
---player set a picture of their own on it (modules/ui/icons), that picture.
function W.actionGlyph(dl, x0, y0, x1, y1, a)
    local s = S();
    if okIcons == nil then okIcons, icons = pcall(require, 'modules.ui.icons'); end
    local own = okIcons and a and icons.texture(a);
    if own then
        local k = (x1 - x0) * 0.04;
        GA[1], GA[2], GB[1], GB[2] = x0 + k, y0 + k, x1 - k, y1 - k;
        dl:AddImage(own.ptr, GA, GB, GUV0, GUV1, theme.white());
        return;
    end
    local c = (a.kind == 'ma' and W.ELEMENT[a.element or -1]) or KIND[a.kind] or GREY;
    local dark = DARK[c];
    if not dark then dark = { c[1] * 0.35, c[2] * 0.35, c[3] * 0.35 }; DARK[c] = dark; end
    local cx, cy, r = (x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) * 0.40;
    local fill, ring = glyphMethods(dl);
    GA[1], GA[2] = cx, cy;
    fill(dl, GA, r, theme.u32(dark, 0.95), 24);
    GB[1], GB[2] = cx, cy - r * 0.15;
    fill(dl, GB, r * 0.82, theme.u32(c, 0.55), 24);
    ring(dl, GA, r, theme.u32(c, 0.95), 24, 1.5 * s);
    local name = a.name or '?';
    local init = initials(name);
    local size = math.max(10, (x1 - x0) * 0.42 / s);
    W.textCentre(dl, cx, cy - size * s * 0.62, init, theme.C.title, size, true);
end

-- ---------------------------------------------------------------- tooltip

W.tipLines = nil;
W.tipOpts = nil;

---Shows a tooltip by the cursor this frame. lines: { { text, col, size, bold }, ... } (a string is a line), and
---laid-out rows ({ rich = kind, ... }, W.TIP_ROWS). opts: { width = its least width (1080p px), foot = a line
---under the panel ({ { text, col }, ... }) }. Only this frame's is drawn (one set while the windows weren't drawn,
---the UI hidden or an event on, is dropped), and none while the mouse isn't free (W.tipBlocked).
function W.tip(lines, opts)
    W.tipLines, W.tipOpts, W.tipFrame = lines, opts, W.frameCount();
end

---ImGui's frame (nil when it can't be read).
function W.frameCount()
    local ok, f = pcall(imgui.GetFrameCount);
    return ok and tonumber(f) or nil;
end

---Why no tooltip is drawn now (nil: one may be): the mouse turning the camera (its cursor hidden), the game not
---the window in front.
W.tipBlocked = function ()
    local cam = package.loaded['modules.camera.init'];
    if cam and cam.lookActive then
        local ok, on = pcall(cam.lookActive);
        if ok and on then return 'looking'; end
    end
    local cur = package.loaded['modules.ui.cursor'];
    if cur and cur.sys and cur.sys.front then
        local ok, front = pcall(cur.sys.front);
        if ok and front == false then return 'not in front'; end
    end
    return nil;
end

-- Laid-out tooltip rows: each measures itself ({ w, h } at the scale) and draws into the width it is given.
local R = {};
W.TIP_ROWS = R;

-- { rich = 'tags', text }: UNIQUE  UNTRADABLE, small capitals over the name
R.tags = {
    size = function (r) local w, h = W.measure(r[1], 12, true); return w, h; end,
    draw = function (dl, r, x, y, w) W.textCentre(dl, x + w / 2, y, r[1], theme.C.title, 12, true); end,
};
-- { rich = 'head', icon = texture | false, glyph = an action, name, col, sub, right }: the icon, the name, and
-- a line under it (what it is) with more at its right (a range, a count)
local function headSizes(r)
    local s = S();
    local icon = 40 * s;
    local nw, nh = W.measure(r.name or '', 17);
    local sw, sh = W.measure(r.sub or ' ', 13);
    local rw = r.right and W.measure(r.right, 13) or 0;
    return icon, nw, nh, sw, sh, rw;
end
R.head = {
    size = function (r)
        local s = S();
        local icon, nw, nh, sw, sh, rw = headSizes(r);
        return icon + 10 * s + math.max(nw, sw + (rw > 0 and rw + 24 * s or 0)), math.max(icon, nh + sh + 2 * s);
    end,
    draw = function (dl, r, x, y, w)
        local s = S();
        local icon, _, nh = headSizes(r);
        if r.glyph then W.actionGlyph(dl, x, y, x + icon, y + icon, r.glyph);
        else theme.slot(dl, x, y, x + icon, y + icon, r.icon or nil, false); end
        local tx = x + icon + 10 * s;
        local sub = r.sub and r.sub ~= '';
        local ny = sub and y + 1 * s or y + (icon - nh) / 2;
        W.text(dl, tx, ny, r.name or '', r.col or theme.C.title, 17);
        if sub then W.text(dl, tx, ny + nh + 2 * s, r.sub, theme.C.text, 13); end
        if r.right then W.textRight(dl, x + w, ny + nh + 2 * s, r.right, theme.C.text, 13); end
    end,
};
-- { rich = 'pair', l, r, lcol, rcol }: a line with text at both ends
R.pair = {
    size = function (r)
        local lw, lh = W.measure(r[1] or ' ', 13);
        local rw = r[2] and W.measure(r[2], 13) or 0;
        return lw + rw + 24 * S(), lh;
    end,
    draw = function (dl, r, x, y, w)
        W.text(dl, x, y, r[1] or '', r.lcol or theme.C.text, 13);
        if r[2] then W.textRight(dl, x + w, y, r[2], r.rcol or theme.C.text, 13); end
    end,
};
-- { rich = 'stats', { label, value, diff, diffCol }, ... }: the main numbers, big, each over a thin bar
local function statW(c)
    local lw = W.measure(c[1] or '', 13);
    local vw = W.measure(c[2] or '', 24);
    local dw = c[3] and W.measure(c[3], 17) or 0;
    return math.max(lw, vw + dw) + 18 * S();
end
R.stats = {
    size = function (r)
        local w = 0;
        for _, c in ipairs(r) do w = math.max(w, statW(c)); end
        local _, lh = W.measure('A', 13);
        local _, vh = W.measure('0', 24);
        return w * #r, lh + vh + 8 * S();
    end,
    draw = function (dl, r, x, y, w)
        local s = S();
        local n = math.max(1, #r);
        local cw = w / n;
        local _, lh = W.measure('A', 13);
        local _, vh = W.measure('0', 24);
        for i, c in ipairs(r) do
            local x0, x1 = x + (i - 1) * cw, x + i * cw - 6 * s;
            W.textRight(dl, x1, y, c[1] or '', theme.C.gold, 13);
            local dw = c[3] and W.measure(c[3], 17) or 0;
            local vy = y + lh;
            W.textRight(dl, x1 - dw, vy, c[2] or '', theme.C.title, 24);
            if c[3] then W.text(dl, x1 - dw, vy + 6 * s, c[3], c[4] or theme.C.text, 17); end
            -- the bar: a dark track with a light edge, as XIV draws it under each number
            local by = vy + vh + 2 * s;
            dl:AddRectFilledMultiColor({ x0, by }, { x1, by + 4 * s }, theme.u32({ 0.32, 0.31, 0.29 }, 0.9),
                theme.u32({ 0.32, 0.31, 0.29 }, 0.9), theme.u32({ 0.10, 0.10, 0.10 }, 0.9), theme.u32({ 0.10, 0.10, 0.10 }, 0.9));
            dl:AddLine({ x0, by }, { x1, by }, theme.u32({ 1, 1, 1 }, 0.25), 1);
            -- c.fill (0-1): how far a recast has come, the bar filled that far
            local f = tonumber(c.fill);
            if f and f > 0 then
                f = math.min(1, f);
                dl:AddRectFilled({ x0, by }, { x0 + (x1 - x0) * f, by + 4 * s }, theme.u32(c.fillCol or theme.C.tp, 0.95));
            end
        end
    end,
};
-- { rich = 'rule' }: a thin line between sections
R.rule = {
    size = function () return 0, 7 * S(); end,
    draw = function (dl, _, x, y, w) theme.rule(dl, x, x + w, y + 3 * S()); end,
};
-- { rich = 'section', text }: a section's name, dim, over a thin line
R.section = {
    size = function (r) local w, h = W.measure(r[1], 13); return w, h + 5 * S(); end,
    draw = function (dl, r, x, y, w)
        local _, h = W.measure(r[1], 13);
        W.text(dl, x, y, r[1], theme.C.dim, 13);
        theme.rule(dl, x, x + w, y + h + 2 * S());
    end,
};
-- { rich = 'cols', { text, col [, element = id, word = name] }, ... }: short items two to a line (bonuses); an
-- element's ("Fire+20": element 0, word 'Fire', text '+20') drawn as the game's icon and its text
local function colsLines(r) return math.ceil(#r / 2); end
local function iconW(c, h) return c.element and (h + 2 * S()) or 0; end
R.cols = {
    size = function (r)
        local w, h = 0, 0;
        for _, c in ipairs(r) do
            local cw, ch = W.measure(c[1], 14);
            w, h = math.max(w, cw + iconW(c, ch)), math.max(h, ch);
        end
        return (w + 12 * S()) * math.min(2, #r) + 8 * S(), (h + 2 * S()) * colsLines(r);
    end,
    draw = function (dl, r, x, y, w)
        local _, h = W.measure('A', 14);
        local s = S();
        for i, c in ipairs(r) do
            local row, col = math.floor((i - 1) / 2), (i - 1) % 2;
            local cx, cy = x + 8 * s + col * (w / 2), y + row * (h + 2 * s);
            if c.element and require('modules.ui.elements').draw(dl, cx, cy + h * 0.05, h * 0.9, c.element) then
                cx = cx + iconW(c, h);
            end
            W.text(dl, cx, cy, c[1], c[2] or theme.C.text, 14);
        end
    end,
};
-- { rich = 'kv', key, value, vcol }: a named fact (Acquired, Affinity)
-- { rich = 'kv', key, value, vcol, spans = { { text, col }, ... } }: a named fact (Acquired, Affinity); spans,
-- when given, are the value in colours
local function spansW(spans, size)
    local w, h = 0, 0;
    for _, sp in ipairs(spans) do
        local sw, sh = W.measure(sp[1], size);
        w, h = w + sw, math.max(h, sh);
    end
    return w, h;
end
local function drawSpans(dl, spans, x, y, size)
    for _, sp in ipairs(spans) do
        W.text(dl, x, y, sp[1], sp[2] or theme.C.text, size);
        x = x + W.measure(sp[1], size);
    end
end
R.kv = {
    size = function (r)
        local vw, vh;
        if r.spans then vw, vh = spansW(r.spans, 14); else vw, vh = W.measure(r[2] or '', 14); end
        return 96 * S() + vw, vh;
    end,
    draw = function (dl, r, x, y)
        W.text(dl, x, y, r[1] or '', theme.C.gold, 14);
        if r.spans then drawSpans(dl, r.spans, x + 96 * S(), y, 14);
        else W.text(dl, x + 96 * S(), y, r[2] or '', r.vcol or theme.C.text, 14); end
    end,
};

-- { rich = 'spans', { text, col }, ..., size }: a paragraph in colours (modules/ui/tiptext), wrapped to the
-- tooltip's width: each line a 'spanline' row
R.spanline = {
    size = function (r)
        local w, h = spansW(r, r.size or 14);
        if h == 0 then local _; _, h = W.measure('A', r.size or 14); end
        return w, h;
    end,
    draw = function (dl, r, x, y) drawSpans(dl, r, x, y, r.size or 14); end,
};

---Spans wrapped to width: a list of lines, each { { text, col }, ..., size }.
function W.wrapSpans(spans, width, size)
    size = size or 14;
    local lines, line, lw = {}, { size = size }, 0;
    local function put(text, col)
        local last = line[#line];
        if last and last[2] == col then last[1] = last[1] .. text; else line[#line + 1] = { text, col }; end
    end
    for _, sp in ipairs(spans) do
        for piece in tostring(sp[1]):gmatch('%s*%S+%s*') do
            local pw = W.measure(piece, size);
            if lw > 0 and lw + W.measure((piece:gsub('%s+$', '')), size) > width then
                -- a new line: the last piece's trailing space goes, this one's leading space too
                local last = line[#line];
                if last then last[1] = last[1]:gsub('%s+$', ''); end
                lines[#lines + 1] = line;
                line, lw = { size = size }, 0;
                piece = piece:gsub('^%s+', '');
                pw = W.measure(piece, size);
            end
            put(piece, sp[2]);
            lw = lw + pw;
        end
    end
    if #line > 0 then lines[#lines + 1] = line; end
    return lines;
end

---A tooltip's words as plain lines (for tests and the debug log): each laid-out row as one line.
function W.tipText(lines)
    local out = {};
    for _, l in ipairs(lines or {}) do
        if type(l) == 'string' then out[#out + 1] = l;
        elseif l.rich == 'head' then
            out[#out + 1] = table.concat({ l.name or '', l.sub or '', l.right or '' }, '  ');
        elseif l.rich == 'kv' and l.spans then
            local t = {};
            for _, sp in ipairs(l.spans) do t[#t + 1] = sp[1]; end
            out[#out + 1] = (l[1] or '') .. '  ' .. table.concat(t);
        elseif l.rich == 'pair' or l.rich == 'kv' then
            out[#out + 1] = (l[1] or '') .. '  ' .. (l[2] or '');
        elseif l.rich == 'spans' then
            local t = {};
            for _, sp in ipairs(l) do t[#t + 1] = sp[1]; end
            out[#out + 1] = table.concat(t);
        elseif l.rich == 'stats' then
            local cols = {};
            for _, c in ipairs(l) do cols[#cols + 1] = (c[1] or '') .. ' ' .. (c[2] or '') .. (c[3] or ''); end
            out[#out + 1] = table.concat(cols, '  ');
        elseif l.rich == 'cols' then
            local cols = {};
            for _, c in ipairs(l) do cols[#cols + 1] = (c.word or '') .. c[1]; end
            out[#out + 1] = table.concat(cols, '  ');
        elseif l.rich == 'rule' then out[#out + 1] = '---';
        else out[#out + 1] = tostring(l[1] or ''); end
    end
    return table.concat(out, '\n');
end

---A tooltip's rows laid out (for drawing and tests): { rows, w, h } at the current scale.
function W.tipLayout(lines, opts)
    opts = opts or {};
    local s = S();
    local minW = (opts.width or 0) * s;
    local maxW = math.max(320 * s, minW);
    local rows = {};
    for _, l in ipairs(lines) do
        if type(l) == 'string' then l = { l }; end
        if l.rich == 'spans' then
            for _, line in ipairs(W.wrapSpans(l, maxW, l.size)) do rows[#rows + 1] = { rich = R.spanline, row = line }; end
        elseif l.rich and R[l.rich] then
            rows[#rows + 1] = { rich = R[l.rich], row = l };
        else
            local size = l[3] or 14;
            if l.wrap then
                for _, w in ipairs(W.wrap(l[1], maxW, size)) do rows[#rows + 1] = { w, l[2], size, l[4] }; end
            else
                rows[#rows + 1] = { l[1], l[2], size, l[4] };
            end
        end
    end
    local w, h = minW, 0;
    for _, r in ipairs(rows) do
        local rw, rh;
        if r.rich then
            rw, rh = r.rich.size(r.row);
        else
            rw, rh = W.measure(r[1] == '' and ' ' or r[1], r[3], r[4]);
            if r[1] == '' then rh = rh * 0.5; end
        end
        r.h = rh;
        w, h = math.max(w, rw), h + rh + 2 * s;
    end
    return rows, w, h;
end

W.PAD_TIP_DELAY = 0.3;   -- seconds the pad stays on an element before its tooltip shows
local padTip = { id = nil, at = 0 };
---Where a tooltip goes while the pad is the input in use: beside the window the focus is in (the side with room),
---level with the focused element, never over the window. nil: not the pad's (the mouse's place); false: not yet.
function W.padTipAt(tw, th, sw, sh)
    local nav = package.loaded['modules.pad.nav'];
    local hf = package.loaded['modules.pad.hudfocus'];
    local f = hf and hf.rect and hf.rect();   -- HUD focus: beside the element
    if not f then
        if not (nav and nav.padActive and nav.padActive()) then return nil; end
        f = nav.focusRect;
        if not (f and f.frame == nav.frameNo) then return nil; end
    end
    local now = os.clock();
    if padTip.id ~= f.id then padTip.id, padTip.at = f.id, now; end
    if now - padTip.at < W.PAD_TIP_DELAY then return false; end
    local wm = package.loaded['modules.ui.wm'];
    local wins = (not (hf and hf.on)) and nav.windows and nav.windows() or {};
    local r = wm and wm.framedAt and wm.framedAt[wins[#wins] or ''];
    local s = S();
    local x0, x1 = r and r[1] or f.x, r and r[3] or (f.x + f.w);
    local x;
    if x1 + 10 * s + tw <= sw then x = x1 + 10 * s;
    elseif x0 - 10 * s - tw >= 0 then x = x0 - 10 * s - tw;
    elseif sw - x1 >= x0 then x = sw - tw; else x = 0; end
    local y = math.max(0, math.min(f.y, sh - th));
    return { x, y };
end

function W.drawTip()
    local lines, opts, at = W.tipLines, W.tipOpts or {}, W.tipFrame;
    W.tipLines, W.tipOpts, W.tipFrame = nil, nil, nil;
    if not lines then return; end
    local now = W.frameCount();
    if at and now and at ~= now then return; end   -- set in a frame that never drew it
    if W.tipBlocked() then return; end
    -- the last one drawn (the test driver's `check tip`): when, and its first line
    local first = lines[1];
    if type(first) == 'table' then first = first[1] or first.name or first.text; end
    W.lastTip = { at = os.clock(), text = tostring(first or '') };
    local s = S();
    local rows, w, h = W.tipLayout(lines, opts);
    local pad = 12 * s;
    local footH = 0;
    if opts.foot then local _, fh = W.measure('A', 13); footH = fh + 4 * s; end
    local io = imgui.GetIO();
    local mx, my = imgui.GetMousePos();
    local x, y = mx + 18 * s, my + 18 * s;
    if opts.at then mx, x, y = opts.at[3] or opts.at[1], opts.at[1], opts.at[2]; end   -- pinned: { x, y, left of }
    if not opts.at then
        local okD, dock = pcall(W.padTipAt, w + pad * 2, h + pad * 2 + footH, io.DisplaySize.x, io.DisplaySize.y);
        if okD and dock == false then return; end   -- (the pad's focus moving: none yet)
        if okD and dock then mx, x, y = dock[1], dock[1], dock[2]; end
    end
    if x + w + pad * 2 > io.DisplaySize.x then x = mx - w - pad * 2 - 8 * s; end
    if y + h + pad * 2 + footH > io.DisplaySize.y then y = io.DisplaySize.y - h - pad * 2 - footH; end
    x, y = math.max(0, x), math.max(0, y);
    local dl = imgui.GetForegroundDrawList();
    theme.panel(dl, x, y, x + w + pad * 2, y + h + pad * 2);
    local cy = y + pad;
    for _, r in ipairs(rows) do
        if r.rich then
            r.rich.draw(dl, r.row, x + pad, cy, w);
        else
            W.text(dl, x + pad, cy, r[1], r[2] or theme.C.text, r[3], r[4]);
        end
        cy = cy + r.h + 2 * s;
    end
    if opts.foot then
        local fw = 0;
        for _, f in ipairs(opts.foot) do fw = fw + W.measure(f[1], 13); end
        local fx, fy = x + pad + (w - fw) / 2, y + h + pad * 2 + 2 * s;
        for _, f in ipairs(opts.foot) do
            W.text(dl, fx, fy, f[1], f[2] or theme.C.text, 13);
            fx = fx + W.measure(f[1], 13);
        end
    end
end

-- ---------------------------------------------------------------- right-click menu

W.menu = nil;   -- { x, y, title, items = { { label, fn, disabled, dot = fn } } }

W.DOT_COL = { 0.36, 0.92, 0.46 };   -- the "waiting for you" dot: glowing green
W.clock = function () return os.clock(); end

---A small glowing green dot (something waits: the Unsupported Menu Reporter's): a soft halo that breathes, a
---solid core, a bright centre. r: the core's radius.
function W.glowDot(dl, cx, cy, r)
    local t = W.clock();
    local p = 0.5 + 0.5 * math.sin(t * 3.2);   -- (about two seconds a breath)
    local c = W.DOT_COL;
    dl:AddCircleFilled({ cx, cy }, r * (2.1 + 0.5 * p), theme.u32(c, 0.10 + 0.08 * p), 24);
    dl:AddCircleFilled({ cx, cy }, r * (1.5 + 0.25 * p), theme.u32(c, 0.22 + 0.10 * p), 24);
    dl:AddCircleFilled({ cx, cy }, r, theme.u32(c, 1), 20);
    dl:AddCircleFilled({ cx - r * 0.25, cy - r * 0.25 }, r * 0.45, theme.u32({ 0.86, 1, 0.88 }, 0.9), 12);
    return true;
end

---Whether a menu item's dot shows (its dot function says so).
function W.dotOn(it)
    if type(it) ~= 'table' or type(it.dot) ~= 'function' then return false; end
    local ok, v = pcall(it.dot);
    return ok and v == true;
end

---A menu's first row that can be picked (greyed ones skipped), as its id: where the pad lands in it.
function W.menuFirst(items)
    for i, it in ipairs(items or {}) do if not it[3] then return '##mi' .. i; end end
    return '##mi1';
end

---Opens a menu at the cursor (opened by the pad: by the item its nav is on).
function W.openMenu(title, items)
    local mx, my = imgui.GetMousePos();
    -- opened by the pad (its A, X or Y this frame): by the item its nav is on, the mouse may be anywhere; a mouse
    -- click opens it at the mouse even while the pad is in the windows
    local nav = package.loaded['modules.pad.nav'];
    local byPad = nav and nav.here and (nav.clickNow or nav.rightNow or nav.yNow) and true or false;
    if byPad then
        local ok, x1, y1 = pcall(function ()
            local a, b = imgui.GetItemRectMax();
            if type(a) == 'table' then return a.x or a[1], a.y or a[2]; end
            return a, b;
        end);
        if ok and tonumber(x1) and tonumber(y1) then mx, my = x1, y1; end
    end
    W.menu = { x = mx, y = my, title = title, items = items, fresh = true };
    if byPad then
        nav.focusTo, nav.wantInit = W.menuFirst(items), false;   -- its first row that can be picked takes the pad
    elseif nav and nav.here then
        -- the mouse's: the pad lets go (no hand, no lit row) till it's pressed with the menu up (W.drawMenu)
        W.menu.mouse, W.menu.padAt = true, nav.padAt;
        nav.cur, nav.focusTo, nav.wantInit, nav.focusRect = nil, nil, nil, nil;
    end
end

function W.closeMenu() W.menu = nil; end

-- the menu whose row was just picked (W.drawMenu), for a row that opens another in its place (W.openSub)
W.menuWas = nil;

---Opens a menu in place of the one whose row was just picked (a list under a category): where that one was.
---By the pad: its first row past Back takes it.
function W.openSub(title, items)
    local was = W.menuWas;
    W.openMenu(title, items);
    local m = W.menu;
    if not m then return; end
    if was then
        local at = was.drawnAt;
        m.x, m.y = at and at[1] or was.x, at and at[2] or was.y;
        m.bottom = was.bottom;
    end
    local nav = package.loaded['modules.pad.nav'];
    if nav and nav.focusTo and items[1] and items[1].back then
        for i = 2, #items do
            local it = items[i];
            if not (it[3] or it.tool) then nav.focusTo = '##mi' .. i; break; end
        end
    end
end

---A menu with a Search field over its rows: build(q) gives the rows for what's typed (q lower case, '' for
---none), called when the text changes (or W.menu.dirty), never every frame. Opened by the mouse, the field
---takes the keyboard (Esc closes the menu, Enter picks the first row); by the pad, the rows keep it.
function W.openFind(title, build, find)
    find = find or { '' };
    local q = (find[1] or ''):lower();
    W.openSub(title, build(q));
    local m = W.menu;
    if not m then return; end
    m.build, m.find, m.builtFor = build, find, q;
    local nav = package.loaded['modules.pad.nav'];
    m.focusFind = not (nav and nav.here and nav.focusTo);
end

---Opens a menu again (Back to it, or after a sort), where it was, scrolled as it was; a Search menu's rows
---built again, with what was typed.
function W.reopen(m)
    if not m then return; end
    if m.build then W.openFind(m.title, m.build, m.find); else W.openSub(m.title, m.items); end
    if W.menu then
        W.menu.top, W.menu.titleCol, W.menu.hover = m.top, m.titleCol, m.hover;
    end
end

W.MENU_ROWS = 12;   -- a menu's rows at most; the rest scroll (wheel, pad)

---The points of a five-pointed star at cx, cy (outer radius r), point up: { { x, y } x10 }, outer and inner.
function W.starPoints(cx, cy, r)
    local pts = {};
    for k = 0, 9 do
        local a = -math.pi / 2 + k * math.pi / 5;
        local rr = (k % 2 == 0) and r or r * 0.45;
        pts[#pts + 1] = { cx + math.cos(a) * rr, cy + math.sin(a) * rr };
    end
    return pts;
end

---A filled star (a favorite's mark), drawn from triangles (no glyph needed in the font).
function W.star(dl, cx, cy, r, col)
    local p = W.starPoints(cx, cy, r);
    for k = 1, 10 do
        dl:AddTriangleFilled({ cx, cy }, p[k], p[k % 10 + 1], col);
    end
end

---The first row of a menu shown (m.top) kept so that row i (the pad's) has the rows either side in view (the
---D-pad reaches only rows drawn). n rows, rows shown.
function W.menuTop(top, i, n, rows)
    top = math.max(0, math.min(top or 0, n - rows));
    if i then
        if i - 1 < top + 1 then top = math.max(0, i - 2); end
        if i + 1 > top + rows then top = math.min(n - rows, i + 1 - rows); end
    end
    return math.max(0, top);
end

---A menu row's action, as a click on it gives it (left: it[2]; right: it.alt, a row's own menu).
local function runRow(m, it, right)
    W.menu, W.menuWas = nil, m;
    local ok, err = pcall(right and it.alt or it[2]);
    if not ok then print('[XIHQ] ' .. tostring(err)); end
end

---A press on one of the open menu's rows (drawn last frame: m.hits) is the menu's own: its row acts here and
---the press and its release are kept from everything after (the camera, XIHQ's click targeting, the game's
---button count). Given on to the game, the menu's Attack was also a click on nothing there (in game: the game's
---command menu followed it, taken for one a click on nothing opened). True when it took the press.
local function menuPress(e)
    local m, msg = W.menu, e.message;
    if not (m and m.hits) or (msg ~= 0x201 and msg ~= 0x203 and msg ~= 0x204) then return false; end
    local x, y = tonumber(e.x), tonumber(e.y);
    if not x then return false; end
    for _, h in ipairs(m.hits) do
        if x >= h[1] and x < h[3] and y >= h[2] and y < h[4] then
            local it = m.items[h[5]];
            if not it then return false; end
            local dbg = package.loaded['lib.debug'];
            if type(dbg) == 'table' and dbg.on then
                dbg.log('menu: press on "%s" (%s): the menu\'s, kept from the game', tostring(it[1]),
                    msg == 0x204 and 'right' or 'left');
            end
            if msg == 0x204 then
                if it.alt then runRow(m, it, true); end
            elseif not it[3] then
                runRow(m, it, false);
            end
            W.swallowUp = msg == 0x204 and 0x205 or 0x202;
            e.blocked = true;
            return true;
        end
    end
    return false;
end

---The window's mouse messages (before the camera and the game see them): a press on an open menu's row is the
---menu's (menuPress); a press outside every window closes an open menu, and that click is kept from the game.
---(With mouselook on, a click on the world comes back from the camera as an instant press and release, which
---ImGui never sees as a click; so it's done here, not only in drawMenu.)
function W.worldMouse(e, overWindow)
    local msg = e.message;
    if W.swallowUp and (msg == 0x202 or msg == 0x205) and msg == W.swallowUp then
        W.swallowUp = nil;
        e.blocked = true;
        return;
    end
    if menuPress(e) then return; end
    if not (W.menu or W.drop) or overWindow then return; end
    if msg == 0x201 or msg == 0x204 then   -- WM_LBUTTONDOWN, WM_RBUTTONDOWN
        W.menu, W.drop = nil, nil;
        W.swallowUp = msg + 1;
        e.blocked = true;
    end
end

function W.drawMenu()
    local m = W.menu;
    if not m then return; end
    local s = S();
    local rowH, pad = 28 * s, 8 * s;
    -- a Search menu: its rows built again only when what's typed changes (or a sort: dirty)
    if m.build then
        local q = (m.find[1] or ''):lower();
        if q ~= m.builtFor or m.dirty then
            local ok, items = pcall(m.build, q);
            if ok and type(items) == 'table' then m.items = items; end
            if q ~= m.builtFor then m.top = 0; end
            m.builtFor, m.dirty, m.w = q, nil, nil;
        end
    end
    -- its width: measured once (a long list's names aren't measured every frame), again for a search's rows
    -- (never narrower while open)
    if m.w == nil or m.wScale ~= s then
        local w = (m.build and 220 or 160) * s;
        for _, it in ipairs(m.items) do
            local extra = (it.dot and 58 or 40) * s;
            if it.more then extra = extra + 16 * s; end
            if it.note then extra = extra + W.measure(it.note, 12) + 16 * s; end
            w = math.max(w, W.measure(it[1], 14) + extra);
        end
        if m.title then w = math.max(w, W.measure(m.title, 13, true) + 30 * s); end
        -- the bar over the rows: Back on the left, a tool (Sort by) on the right
        local pw = 0;
        for _, it in ipairs(m.items) do
            if it.back then pw = pw + W.measure('<  ' .. it[1], 13) + 30 * s;
            elseif it.tool then pw = pw + W.measure(it[1], 12) + 34 * s; end
        end
        w = math.max(w, pw + 12 * s);
        if m.wScale == s then w = math.max(w, m.wMin or 0); end
        m.w, m.wMin, m.wScale = w, w, s;
    end
    -- Back and tools (Sort by) are pinned in a bar over the rows, not among them (they don't scroll); the rows
    -- keep their ids by their place in m.items ('##mi' .. i). Split again only when the rows change.
    if m.split ~= m.items then
        local list, pins, pos = {}, {}, {};
        for i, it in ipairs(m.items) do
            if it.back or it.tool then pins[#pins + 1] = i; else list[#list + 1] = i; pos[i] = #list; end
        end
        m.split, m.list, m.pins, m.pos = m.items, list, pins, pos;
    end
    local list, pins = m.list, m.pins;
    local n = #list;
    local rows = math.min(n, W.MENU_ROWS);
    -- a Search menu keeps its height while typed in (rows only ever added), and room for "No match."
    if m.build then m.maxRows = math.max(m.maxRows or 1, rows); end
    local shownRows = m.build and m.maxRows or rows;
    local bar = n > rows and 10 * s or 0;   -- the scrollbar's room on the right
    local w = m.w + bar;
    local titleH = m.title and 26 * s or 0;
    local findH = m.build and 32 * s or 0;
    local pinH = #pins > 0 and 28 * s or 0;
    local h = pad * 2 + titleH + findH + pinH + rowH * shownRows;
    local io = imgui.GetIO();
    local x, y = math.min(m.x, io.DisplaySize.x - w - 4), math.min(m.y, io.DisplaySize.y - h - 4);
    if m.bottom then y = math.max(4, m.bottom - h); end   -- opened above something (the Main Menu's lists)
    m.drawnAt = { x, y, w, h };
    local hits = {};   -- this frame's rows on the screen: { x0, y0, x1, y1, item } (W.worldMouse's menuPress)
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ w, h }, ImGuiCond_Always);
    imgui.SetNextWindowFocus();
    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoScrollbar,
        ImGuiWindowFlags_NoScrollWithMouse, ImGuiWindowFlags_NoResize, ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);
    -- opened by the mouse with the pad in the windows: the mouse's (its rows aren't the pad's, lit by the mouse
    -- alone) till the pad is pressed, then its first row takes the pad
    local nav = package.loaded['modules.pad.nav'];
    if m.mouse and (not (nav and nav.here) or nav.padAt ~= m.padAt) then
        m.mouse = nil;
        if nav and nav.here then nav.focusTo = W.menuFirst(m.items); end
    end
    -- more rows than shown: the pad's row (or the one it is sent to) kept in view with the rows either side
    if n > rows then
        local padRow;
        if nav and nav.here and not m.mouse then
            padRow = tonumber(tostring(nav.focusTo or ''):match('^##mi(%d+)$'))
                or tonumber(tostring(nav.cur or ''):match('^##mi(%d+)$'));
            padRow = padRow and m.pos[padRow];   -- (its place among the rows; a pinned one: none)
        end
        if padRow ~= m.padRow then m.top = W.menuTop(m.top, padRow, n, rows); m.padRow = padRow;
        else m.top = W.menuTop(m.top, nil, n, rows); end
    else
        m.top = 0;
    end
    if imgui.Begin('###xihq_menu', { true }, flags) then
        local dl = imgui.GetWindowDrawList();
        theme.panel(dl, x, y, x + w, y + h);
        local cy = y + pad;
        if m.title then
            W.text(dl, x + 14 * s, cy + 2 * s, m.title, m.titleCol or theme.C.gold, 13, true);
            theme.rule(dl, x + 10 * s, x + w - 10 * s, cy + titleH - 6 * s);
            cy = cy + titleH;
        end
        local enter = false;
        if m.build then
            -- the Search field: typing filters the rows; Enter picks the first; Esc (the field takes it) closes
            imgui.SetCursorScreenPos({ x + 10 * s, cy + 2 * s });
            imgui.PushItemWidth(w - 20 * s);
            if m.focusFind then imgui.SetKeyboardFocusHere(0); m.focusFind = nil; end
            local okF, entered = pcall(imgui.InputTextWithHint, '##mfind', 'Search', m.find, 64,
                ImGuiInputTextFlags_EnterReturnsTrue);
            imgui.PopItemWidth();
            W.navItem('##mfind', x + 10 * s, cy + 2 * s, w - 20 * s, findH - 6 * s);
            enter = okF and entered == true;
            local okA, active = pcall(imgui.IsItemActive);
            local okK, esc = pcall(imgui.IsKeyPressed, ImGuiKey_Escape, false);
            if okA and active and okK and esc then W.menu = nil; end
            cy = cy + findH;
        end
        if #pins > 0 then
            -- the bar: '<  Back' on the left in gold, a tool (Sort by) on the right in a small box; a rule under
            local lx, rx = x + 8 * s, x + w - 8 * s;
            for _, i in ipairs(pins) do
                local it = m.items[i];
                local label = it.back and ('<  ' .. it[1]) or it[1];
                local size = it.back and 13 or 12;
                local bw = W.measure(label, size) + (it.back and 16 or 20) * s;
                local bx = it.back and lx or (rx - bw);
                if it.back then lx = lx + bw + 6 * s; else rx = rx - bw - 6 * s; end
                imgui.SetCursorScreenPos({ bx, cy + 2 * s });
                imgui.InvisibleButton('##mi' .. i, { bw, pinH - 6 * s });
                hits[#hits + 1] = { bx, cy + 2 * s, bx + bw, cy + pinH - 4 * s, i };
                local hover;
                if m.mouse then hover = nav.mouseOver() and not it[3];
                else W.navItem('##mi' .. i, bx, cy + 2 * s, bw, pinH - 6 * s); hover = W.over() and not it[3]; end
                if hover then pcall(function () require('modules.ui.cursor').point('link'); end); end
                if it.tool then
                    dl:AddRectFilled({ bx, cy + 3 * s }, { bx + bw, cy + pinH - 5 * s },
                        theme.u32(hover and theme.C.select or { 0, 0, 0 }, hover and 1 or 0.35), 4 * s);
                elseif hover then
                    dl:AddRectFilled({ bx, cy + 3 * s }, { bx + bw, cy + pinH - 5 * s }, theme.u32(theme.C.select), 4 * s);
                end
                local _, th = W.measure(label, size);
                W.text(dl, bx + (it.back and 8 or 10) * s, cy + (pinH - th) / 2 - 1 * s, label,
                    hover and theme.C.title or theme.C.gold, size);
                if imgui.IsItemClicked(0) and not it[3] then runRow(m, it, false); end
            end
            theme.rule(dl, x + 10 * s, x + w - 10 * s, cy + pinH - 2 * s);
            cy = cy + pinH;
        end
        if m.build and n == 0 then W.text(dl, x + 18 * s, cy + 5 * s, 'No match.', theme.C.dim, 14); end
        if enter and W.menu == m then   -- Enter in the field: the first row that isn't Back or a tool (Sort)
            for _, it in ipairs(m.items) do
                if not (it.back or it.tool or it[3]) then
                    W.menu, W.menuWas = nil, m;
                    local ok, err = pcall(it[2]);
                    if not ok then print('[XIHQ] ' .. tostring(err)); end
                    break;
                end
            end
        end
        if bar > 0 then
            -- the wheel scrolls it (3 rows a notch); a thin rail with a thumb shows where
            if imgui.IsWindowHovered() then
                local wheel = io and io.MouseWheel or 0;
                if wheel ~= 0 then m.top = W.menuTop(m.top - (wheel > 0 and 3 or -3), nil, n, rows); end
            end
            local rx, ry0, ry1 = x + w - bar / 2 - 4 * s, cy, cy + rowH * rows;
            local th = math.max(18 * s, (ry1 - ry0) * rows / n);
            local ty = ry0 + (m.top / math.max(1, n - rows)) * (ry1 - ry0 - th);
            dl:AddRectFilled({ rx - 1.5 * s, ry0 }, { rx + 1.5 * s, ry1 }, theme.u32({ 0, 0, 0 }, 0.45), 1.5 * s);
            dl:AddRectFilled({ rx - 2.5 * s, ty }, { rx + 2.5 * s, ty + th }, theme.u32(theme.C.gold), 2.5 * s);
        end
        local rw = w - bar;   -- the rows' width
        for p = m.top + 1, m.top + rows do
            local i = list[p];
            local it = m.items[i];
            imgui.SetCursorScreenPos({ x + 4 * s, cy });
            imgui.InvisibleButton('##mi' .. i, { rw - 8 * s, rowH });
            hits[#hits + 1] = { x + 4 * s, cy, x + rw - 4 * s, cy + rowH, i };
            local hover;
            if m.mouse then
                hover = nav.mouseOver() and not it[3];
            else
                W.navItem('##mi' .. i, x + 4 * s, cy, rw - 8 * s, rowH);
                hover = W.over() and not it[3];
            end
            if hover and m.hover then pcall(m.hover, i); end   -- (the Main Menu's lists: the pointing hand)
            if it.tip and (imgui.IsItemHovered() or (not m.mouse and W.over())) then   -- a row's why (greyed or not)
                W.tip({ { it.tip, theme.C.text, 14 } });
            end
            if hover and not m.hover then   -- XIV's pointing hand over a row
                pcall(function () require('modules.ui.cursor').point('link'); end);
            end
            if hover and not theme.piece(dl, theme.P.rowHover, x + 4 * s, cy, x + rw - 4 * s, cy + rowH) then
                dl:AddRectFilled({ x + 4 * s, cy }, { x + rw - 4 * s, cy + rowH }, theme.u32(theme.C.select), 4 * s);
            end
            W.text(dl, x + 18 * s, cy + 5 * s, it[1], it[3] and theme.C.dim or (hover and theme.C.title or theme.C.text), 14);
            if it.fav then W.star(dl, x + 10 * s, cy + rowH / 2, 5 * s, theme.u32(theme.C.gold)); end   -- a favorite
            if it.alt then W.padOffer(1, it.fav and 'Unfavorite' or 'Favorite'); end   -- (the pad's X: its right-click)
            if W.dotOn(it) then W.glowDot(dl, x + 18 * s + W.measure(it[1], 14) + 11 * s, cy + rowH / 2, 3.5 * s); end
            -- on the right: '>' (a row that opens another menu), else its note (a spell's MP, an item's count)
            if it.more then
                W.textRight(dl, x + rw - 14 * s, cy + 5 * s, '>', hover and theme.C.title or theme.C.dim, 14);
            elseif it.note then
                W.textRight(dl, x + rw - 14 * s, cy + 7 * s, it.note, theme.C.dim, 12);
            end
            -- (the mouse's presses on a row are taken before ImGui sees them: W.worldMouse; these are the pad's,
            -- through the nav's click shim)
            if imgui.IsItemClicked(0) and not it[3] then
                runRow(m, it, false);
            elseif it.alt and imgui.IsItemClicked(1) then   -- a row's own right-click menu (a favorite's)
                runRow(m, it, true);
            end
            cy = cy + rowH;
        end
        -- a click anywhere else closes it (not a menu a row just opened: the row pressed is the active item, so
        -- the window reads as not hovered this frame)
        if W.menu == m and not m.fresh and (imgui.IsMouseClicked(0) or imgui.IsMouseClicked(1)) and not imgui.IsWindowHovered() then
            W.menu = nil;
        end
        m.fresh = false;
        m.hits = hits;
    end
    imgui.End();
end

-- ---------------------------------------------------------------- dropdown (FFXIV's)

W.drop = nil;   -- the list open under a dropdown: { id, x, y, w, items, current, pick, fresh, drawn, top }

---A dropdown, width across: a field showing text; a click opens the list of items under it, over everything.
---items: { { key = , label = , dim = true (greyed, still picked), note = 'on the right' } }, and headings
---{ head = 'Group' } that aren't picked. current: the key chosen. pick(key) is called when one is chosen.
---Returns true while its list is open. opts: { search = true (a Search field over the list: typing filters it,
---anywhere in a name; Up / Down and Enter pick; items with pin = true always shown), rows = N (at most N rows
---tall, the wheel scrolls the rest) }.
function W.dropdown(id, text, width, items, current, pick, opts)
    local s = S();
    local h = 26 * s;
    local x, y, hover = hit(id, width, h);
    local d = W.drop;
    local open = d ~= nil and d.id == id;
    if imgui.IsItemClicked(0) then
        if open then
            W.drop, open = nil, false;
        else
            d = { id = id, fresh = true };
            if opts and opts.search then d.search, d.find, d.focus = true, { '' }, true; end
            if opts and opts.rows then d.rows = opts.rows; end
            W.drop, open = d, true;
            local nav = package.loaded['modules.pad.nav'];
            if nav and nav.here and nav.clickNow then nav.wantInit = true; end   -- opened by the pad: its list takes it
        end
    end
    if open then   -- kept up to date each frame (the field may move with its window)
        d.x, d.y, d.w, d.fh = x, y, width, h;
        d.items, d.current, d.pick, d.drawn = items, current, pick, true;
    end
    local dl = imgui.GetWindowDrawList();
    local tx = theme.dropdown(dl, x, y, x + width, y + h, hover or open, open);
    local _, th = W.measure(text, 14);
    W.text(dl, tx, y + (h - th) / 2, text, (hover or open) and theme.C.title or theme.C.text, 14);
    W.reach(x, y + h + 4 * s);
    return open;
end

---Column headers over a list (the Auction House's look): names in small capitals, a click on a sortable one
---sorts by it (pick(key); again: the other way), an arrow by the one in use (down: Z-A, high first).
---cols: { { key, label, x0, x1, right = true (label at the right), sort = false (not sortable) } }.
function W.sortHeaders(dl, y, cols, current, down, pick)
    local s = S();
    for _, c in ipairs(cols) do
        local key, label, x0, x1 = c.key, c.label, c.x0, c.x1;
        local hover = false;
        if c.sort ~= false then
            imgui.SetCursorScreenPos({ x0, y - 2 * s });
            local _x, _y;
            _x, _y, hover = hit('##' .. (c.id or ('col' .. key)), math.max(1, x1 - x0), 18 * s);
            if imgui.IsItemClicked(0) and pick then pick(key); end
        end
        local on = c.sort ~= false and current == key;
        local col = (hover or on) and theme.C.title or theme.C.head;
        local tw = W.measure(label, 12, true);
        local tx = c.right and (x1 - 8 * s - tw) or (x0 + 6 * s);
        W.text(dl, tx, y, label, col, 12, true);
        if on then
            local ax = c.right and (tx - 8 * s) or (tx + tw + 8 * s);
            local ay, r = y + 7 * s, 4 * s;
            local c32 = theme.u32(theme.C.accent);
            if down then dl:AddTriangleFilled({ ax - r, ay - r * 0.6 }, { ax + r, ay - r * 0.6 }, { ax, ay + r * 0.8 }, c32);
            else dl:AddTriangleFilled({ ax - r, ay + r * 0.6 }, { ax, ay - r * 0.8 }, { ax + r, ay + r * 0.6 }, c32); end
        end
    end
end

function W.closeDrop() W.drop = nil; end

---The open dropdown's list (end of the frame, over everything): below its field, or above when there's no
---room; the wheel scrolls it when the screen can't hold it all. A click on a row picks it, anywhere else closes.
function W.drawDrop()
    local d = W.drop;
    if not d then return; end
    if not d.drawn then W.drop = nil; return; end   -- its field wasn't drawn: its window closed
    d.drawn = false;
    local s = S();
    local rowH, headH, pad = 26 * s, 24 * s, 6 * s;
    local function rh(it) return it.head and headH or rowH; end
    -- a Search field: the rows whose name has what's typed (pinned ones always); headings only unfiltered
    local findH = d.search and 32 * s or 0;
    local items = d.items or {};
    -- what's typed (up to a NUL: a text box's buffer may come back padded), trimmed
    local q = d.search and tostring(d.find[1] or ''):gsub('%z.*$', ''):gsub('^%s+', ''):gsub('%s+$', ''):lower() or '';
    if d.search and d.loggedQ ~= q then
        d.loggedQ = q;
        local okD, dbg = pcall(require, 'lib.debug');
        if okD and dbg and dbg.on then
            dbg.log('dropdown %s: %d items, search "%s" (%d bytes typed)', tostring(d.id), #items, q, #tostring(d.find[1] or ''));
        end
    end
    if q ~= '' then
        items = {};
        for _, it in ipairs(d.items) do
            if not it.head and (it.pin or tostring(it.label or ''):lower():find(q, 1, true)) then items[#items + 1] = it; end
        end
    end
    -- the row Up / Down / Enter work on (d.sel, an index into items): the first match once something's typed
    if d.search then
        if d.lastQ ~= q then
            d.lastQ, d.sel = q, nil;
            for i, it in ipairs(items) do
                if not it.head and ((q ~= '' and not it.pin) or (q == '' and it.key == d.current)) then d.sel = i; break; end
            end
            if q ~= '' then d.top = 0; end
        end
    end
    local full = pad * 2 + findH;
    for _, it in ipairs(items) do full = full + rh(it); end
    local io = imgui.GetIO();
    local sh = io and io.DisplaySize and io.DisplaySize.y or 1080;
    local sw = io and io.DisplaySize and io.DisplaySize.x or 1920;
    local cap = d.rows and (pad * 2 + findH + d.rows * rowH) or full;   -- d.rows: at most that many rows tall, scrolled
    local below, above = sh - (d.y + d.fh + 2 * s) - 4 * s, d.y - 2 * s - 4 * s;
    local h, y;
    if math.min(full, cap) <= below or below >= above then
        h = math.min(full, cap, below);
        y = d.y + d.fh + 2 * s;
    else
        h = math.min(full, cap, above);
        y = d.y - 2 * s - h;
    end
    local w = math.min(d.w, sw - 8 * s);
    local x = math.max(4 * s, math.min(d.x, sw - w - 4 * s));   -- kept on the screen
    local bar = full > h and 10 * s or 0;                        -- the scrollbar's room on the right
    d.drawnAt = { x, y, w, h };
    -- scrolled: the chosen one in view when it opens; the wheel moves it
    local maxTop = math.max(0, full - h);
    if d.top == nil then
        d.top = 0;
        local at = pad + findH;
        for _, it in ipairs(items) do
            if not it.head and it.key == d.current then d.top = math.max(0, math.min(maxTop, at - h / 2)); end
            at = at + rh(it);
        end
    end
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ w, h }, ImGuiCond_Always);
    imgui.SetNextWindowFocus();
    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoBackground, ImGuiWindowFlags_NoScrollbar,
        ImGuiWindowFlags_NoScrollWithMouse, ImGuiWindowFlags_NoResize, ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings);
    if imgui.Begin('###xihq_dropdown', { true }, flags) then
        local dl = imgui.GetWindowDrawList();
        theme.list(dl, x, y, x + w, y + h);
        if maxTop > 0 and imgui.IsWindowHovered() then
            local wheel = io and io.MouseWheel or 0;
            if wheel ~= 0 then d.top = math.max(0, math.min(maxTop, d.top - wheel * rowH * 2)); end
        end
        -- the Search field, at the top (takes the keyboard when the list opens)
        local picked;
        if d.search then
            imgui.SetCursorScreenPos({ x + 8 * s, y + pad + 2 * s });
            imgui.PushItemWidth(w - 16 * s);
            if d.focus then imgui.SetKeyboardFocusHere(0); d.focus = nil; end
            local flags = bit.bor(ImGuiInputTextFlags_EnterReturnsTrue, ImGuiInputTextFlags_CallbackHistory);
            local okF, entered = pcall(imgui.InputTextWithHint, '##ddfind', 'Search', d.find, 64, flags, function (data)
                if data.EventFlag == ImGuiInputTextFlags_CallbackHistory then
                    d.move = data.EventKey == ImGuiKey_UpArrow and -1 or 1;
                end
                return 0;
            end);
            imgui.PopItemWidth();
            -- Up / Down: the next pickable row, kept in view
            if d.move then
                local i = d.sel or 0;
                repeat i = i + d.move; until i < 1 or i > #items or not items[i].head;
                if i >= 1 and i <= #items then d.sel = i; end
                d.move = nil;
                local at = pad + findH;
                for j = 1, (d.sel or 1) - 1 do at = at + rh(items[j]); end
                local vis = h - pad * 2 - findH;
                if at - pad - findH < d.top then d.top = at - pad - findH;
                elseif at + rowH - pad - findH > d.top + vis then d.top = at + rowH - pad - findH - vis; end
            end
            if okF and entered and d.sel and items[d.sel] then picked = items[d.sel]; end
            -- Esc: the text box takes it (XIHQ's own Esc never sees it), so it closes the list here
            local okK, esc = pcall(imgui.IsKeyPressed, ImGuiKey_Escape, false);
            if okK and esc then d.escaped = true; end
        end
        -- the scrollbar: a thumb on a thin rail, dragged or clicked to
        if bar > 0 then
            local rx, ry0, ry1 = x + w - bar - 2 * s, y + pad + findH, y + h - pad;
            local th = math.max(18 * s, (ry1 - ry0) * (h - findH) / math.max(1, full - findH));
            imgui.SetCursorScreenPos({ rx, ry0 });
            imgui.InvisibleButton('##ddbar', { bar, math.max(1, ry1 - ry0) });
            if imgui.IsItemActive() then
                local _, my = imgui.GetMousePos();
                d.top = (my - ry0 - th / 2) / math.max(1, ry1 - ry0 - th) * maxTop;
            end
            d.top = math.max(0, math.min(maxTop, d.top or 0));
            local ty = ry0 + (d.top / maxTop) * (ry1 - ry0 - th);
            local mid = rx + bar / 2;
            dl:AddRectFilled({ mid - 1.5 * s, ry0 }, { mid + 1.5 * s, ry1 }, theme.u32({ 0, 0, 0 }, 0.45), 1.5 * s);
            dl:AddRectFilled({ mid - 2.5 * s, ty }, { mid + 2.5 * s, ty + th },
                theme.u32((imgui.IsItemHovered() or imgui.IsItemActive()) and theme.C.accent or theme.C.gold), 2.5 * s);
        end
        d.top = math.max(0, math.min(maxTop, d.top or 0));
        -- rows clipped inside the frame's padding, so nothing shows past its rounded corners
        local clipY0, clipY1 = y + pad + findH, y + h - pad;
        imgui.PushClipRect({ x, clipY0 }, { x + w, clipY1 }, true);
        local cy = y + pad + findH - d.top;
        if d.search and #items == 0 then W.text(dl, x + 22 * s, cy + 5 * s, 'No match.', theme.C.dim, 14); end
        for i, it in ipairs(items) do
            local ih = rh(it);
            if cy + ih > clipY0 and cy < clipY1 then
                local rx1 = x + w - 4 * s - bar;
                if it.head then
                    W.text(dl, x + 12 * s, cy + 4 * s, it.head, theme.C.gold, 13, 'label');
                    theme.rule(dl, x + 10 * s, rx1 - 6 * s, cy + ih - 3 * s);
                else
                    imgui.SetCursorScreenPos({ x + 4 * s, math.max(cy, clipY0) });
                    local vis = math.min(cy + ih, clipY1) - math.max(cy, clipY0);
                    imgui.InvisibleButton('##dd' .. i, { rx1 - x - 4 * s, math.max(1, vis) });
                    W.navItem('##dd' .. i, x + 4 * s, math.max(cy, clipY0), rx1 - x - 4 * s, math.max(1, vis));
                    local hover = W.over() or (d.search and d.sel == i);
                    local on = it.key == d.current;
                    if on or hover then theme.listRow(dl, x + 4 * s, cy, rx1, cy + ih, on); end
                    W.text(dl, x + 22 * s, cy + 5 * s, it.label, it.dim and theme.C.dim or ((on or hover) and theme.C.title or theme.C.text), 14);
                    if it.note then W.textRight(dl, rx1 - 10 * s, cy + 6 * s, it.note, theme.C.dim, 12); end
                    if imgui.IsItemClicked(0) then picked = it; end
                end
            end
            cy = cy + ih;
        end
        imgui.PopClipRect();
        if d.escaped then
            W.drop, picked = nil, nil;
        elseif picked then
            W.drop = nil;
            if d.pick then
                local ok, err = pcall(d.pick, picked.key);
                if not ok then print('[XIHQ] ' .. tostring(err)); end
            end
        elseif not d.fresh and (imgui.IsMouseClicked(0) or imgui.IsMouseClicked(1)) and not imgui.IsWindowHovered() then
            W.drop = nil;   -- a click anywhere else (its own field toggles it there)
        end
        d.fresh = false;
    end
    imgui.End();
end

-- ---------------------------------------------------------------- drag and drop

W.drag = nil;       -- what is being dragged: { kind, id, name, ... , from = { bar, slot } }
W.dropped = nil;    -- what was let go of this frame (a slot under the cursor takes it)

---Call after drawing something that can be dragged (an item just drawn): starts a drag of `what`.
function W.dragSource(what)
    if W.drag == nil and imgui.IsItemActive() and imgui.IsMouseDragging(0, 6 * S()) then
        W.drag = what;
    end
end

---True when the dragged thing was let go over this box this frame; returns it.
function W.dropTarget(box)
    local d = W.dropped;
    if not d then return nil; end
    local mx, my = imgui.GetMousePos();
    if mx >= box[1] and mx <= box[3] and my >= box[2] and my <= box[4] then
        W.dropped = nil;
        d.taken = true;
        return d;
    end
    return nil;
end

---Start of a frame: a drag whose button is up is dropped now.
function W.beginFrame()
    -- the system's Open box, if one is up (Import image...): its answer, once it closes
    local od = package.loaded['lib.opendialog'];
    if type(od) == 'table' and od.job then pcall(od.poll); end
    if W.lastDropped and not W.lastDropped.taken and W.lastDropped.onMiss then
        pcall(W.lastDropped.onMiss);
    elseif W.lastDropped and not W.lastDropped.taken and W.onWorldDrop then
        -- let go over no window: over the world (an item on an NPC trades it)
        local io = imgui.GetIO();
        if io and io.WantCaptureMouse ~= true then
            local mx, my = imgui.GetMousePos();
            pcall(W.onWorldDrop, W.lastDropped, mx, my);
        end
    end
    W.lastDropped = nil;
    W.dropped = nil;
    if W.drag and not imgui.IsMouseDown(0) then
        W.dropped, W.drag = W.drag, nil;
        W.lastDropped = W.dropped;
    end
end

---End of a frame: the dragged thing follows the cursor.
function W.endFrame()
    W.drawDrop();
    W.drawMenu();
    local d = W.drag;
    if d then
        local s = S();
        local mx, my = imgui.GetMousePos();
        local x, y = mx - 20 * s, my - 20 * s;
        local dl = imgui.GetForegroundDrawList();
        if d.icon then
            theme.slot(dl, x, y, x + 40 * s, y + 40 * s, d.icon, false);
        elseif d.iconJob then   -- a gear set shown by its job
            require('modules.ui.windows.hud').jobIcon(dl, x, y, 40 * s, d.iconJob, s);
        else
            W.actionGlyph(dl, x, y, x + 40 * s, y + 40 * s, d);
        end
    end
    W.drawTip();
end

return W;
