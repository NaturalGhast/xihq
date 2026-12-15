--[[
* XIHQ - HUD focus (Select in the world): the pad's hand on the HUD's own elements (the Duty Tracker, minimap,
* Treasure Pool, party list, Main Menu bar, target, hotbars...). Not the cross hotbar (nor the WXHB): its own
* triggers and buttons drive it (its slots are drawn as the hotbars' are, so they'd say where they are too). The D-pad (or the left stick) goes to the nearest
* element its way, A clicks it, X right-clicks it (its menu), as the mouse would; the hint pill and the pad's
* tooltips show as in windows. It starts on the chat (its tab shown); Select steps to the next HUD element (the
* chat, the minimap, the Duty Tracker, then the rest, top-left first; round again). B or Start leaves (Start opens
* the Main Menu).
*
* Elements say where they are as they're drawn (widgets: W.navItem), whether or not ImGui focuses their window;
* a click is answered for the element whose id and place are the focused one's (modules/pad/nav: the shim).
--]]

local M = {};

M.on = false;
M.items, M.last = {}, {};   -- this frame's elements and last frame's: { id, x, y, w, h }
M.sel = nil;                -- the focused element (its place as last drawn)
M.frameNo = 0;
M.clickNow, M.rightNow = false, false;
M.REPEAT_WAIT, M.REPEAT_EVERY = 0.40, 0.14;

M.SKIP = { '^crossbar' };   -- HUD windows (their ids' patterns) left out
M.drawing = nil;            -- a HUD element drawing itself, outside the window manager (the chat): its id meanwhile
M.ORDER = { 'chat', 'minimap', 'duty' };   -- Select's steps first (the rest after, top-left first)

---Whether a HUD window (its id) is left out.
function M.skipped(id)
    if type(id) ~= 'string' then return false; end
    for _, p in ipairs(M.SKIP) do if id:match(p) then return true; end end
    return false;
end

M.sys = {
    now = function () return os.clock(); end,
    hud = function ()
        if M.drawing ~= nil then return not M.skipped(M.drawing); end
        local wm = package.loaded['modules.ui.wm'];
        return wm ~= nil and wm.drawingHud == true and not M.skipped(wm.drawingHudId);
    end,
};

local function xy(a, b)
    if type(a) == 'table' then return a.x or a[1], a.y or a[2]; end
    return a, b;
end

---The ImGui item just drawn (by hand, an InvisibleButton) a stop, while it's on: its box read back; A / X then
---click it as the mouse would (the click shim answers for it). first: its element starts on it.
function M.stop(id, first)
    if not M.on or not M.sys.hud() then return; end
    local okI, imgui = pcall(require, 'imgui');
    if not okI then return; end
    local ok, a, b = pcall(imgui.GetItemRectMin);
    local ok2, c, d = pcall(imgui.GetItemRectMax);
    if not (ok and ok2) then return; end
    a, b = xy(a, b); c, d = xy(c, d);
    if not (tonumber(a) and tonumber(b) and tonumber(c) and tonumber(d)) then return; end
    M.item(id, a, b, c - a, d - b, first);
    local W = package.loaded['modules.ui.widgets'];
    if W then W.lastNav = { id = id, x = a, y = b }; end
end

---Whether this frame's A is HUD focus's (a click it answered, not the mouse's).
function M.clicking() return M.on and M.clickNow == true; end

local heldDir;

---On / off (v nil: the other). Returns whether it's on.
function M.toggle(v)
    if v == nil then v = not M.on; end
    M.on = v == true;
    M.items, M.last, M.sel, heldDir = {}, {}, nil, nil;
    M.clickNow, M.rightNow = false, false;
    return M.on;
end

---Off, if it was on (true then): B's chain (modules/pad/wire cancel).
function M.off()
    if not M.on then return false; end
    M.toggle(false);
    return true;
end

---The HUD element drawing now (its window's id), or nil.
local function drawingNow()
    if M.drawing ~= nil then return M.drawing; end
    local wm = package.loaded['modules.ui.wm'];
    return wm and wm.drawingHudId or nil;
end

---An element drawn (W.navItem): kept while on, if it's the HUD's. first: the one its element starts on (the
---chat's tab shown).
function M.item(id, x, y, w, h, first)
    if not M.on or not M.sys.hud() then return; end
    if not (tonumber(x) and tonumber(y) and tonumber(w) and tonumber(h)) or w < 2 or h < 2 then return; end
    M.items[#M.items + 1] = { id = id, x = x, y = y, w = w, h = h, group = drawingNow() or '?', first = first == true };
end

---The HUD elements among items, in Select's order: M.ORDER's, then the rest by their top-left element.
function M.groups(items)
    local at = {};
    for _, it in ipairs(items) do
        local g = at[it.group];
        if not g then g = { id = it.group, y = it.y, x = it.x }; at[it.group] = g; end
        if it.y < g.y or (it.y == g.y and it.x < g.x) then g.y, g.x = it.y, it.x; end
    end
    local out, rest = {}, {};
    for _, id in ipairs(M.ORDER) do if at[id] then out[#out + 1] = id; at[id] = nil; end end
    for _, g in pairs(at) do rest[#rest + 1] = g; end
    table.sort(rest, function (a, b) if a.y ~= b.y then return a.y < b.y; end return a.x < b.x; end);
    for _, g in ipairs(rest) do out[#out + 1] = g.id; end
    return out;
end

---Where a HUD element starts: its first (marked), else its top-left one.
function M.startOf(items, group)
    local best;
    for _, it in ipairs(items) do
        if it.group == group then
            if it.first then return it; end
            if not best or (it.y + it.x) < (best.y + best.x) then best = it; end
        end
    end
    return best;
end

local function centre(it) return it.x + it.w / 2, it.y + it.h / 2; end

---The focused element drawn now: the one with its id nearest where it was.
local function find(items, sel)
    if not sel then return nil; end
    local sx, sy = centre(sel);
    local best, bd;
    for _, it in ipairs(items) do
        if it.id == sel.id then
            local cx, cy = centre(it);
            local d = math.abs(cx - sx) + math.abs(cy - sy);
            if not bd or d < bd then best, bd = it, d; end
        end
    end
    return best;
end

---Whether the ImGui item just drawn is the focused one (its id and its box): the click shim's test.
function M.isFocused(id, x, y)
    local s = M.sel;
    if not (M.on and s) then return false; end
    if id ~= nil and id ~= s.id then return false; end
    return math.abs((x or s.x) - s.x) < 2 and math.abs((y or s.y) - s.y) < 2;
end

---The focused element's box (for the hand, the pill and tooltips), or nil.
function M.rect()
    if not (M.on and M.sel and M.sel.seen == M.frameNo) then return nil; end
    return M.sel;
end

local DIRS = { 'up', 'down', 'left', 'right' };   -- (in this order: two held, the first; pairs() order varies by run)

---Every frame it's on (the pad's tick, in the world): b, ax the pad's state; pressed this frame. Returns what
---leaves it: 'select' / 'b' / 'start', or nil.
function M.frame(b, ax, pressed)
    -- last frame's elements: where they are now, the focused one found again
    M.last, M.items = M.items, {};
    M.frameNo = M.frameNo + 1;
    local cur = find(M.last, M.sel);
    if not cur and #M.last > 0 then
        -- the first (or the focused one gone): the first HUD element's start (the chat's tab shown)
        local gs = M.groups(M.last);
        cur = gs[1] and M.startOf(M.last, gs[1]);
    end
    if pressed.select and cur then
        -- Select: the next HUD element's start (round again after the last)
        local gs = M.groups(M.last);
        local at = 0;
        for i, g in ipairs(gs) do if g == cur.group then at = i; end end
        local g = gs[at % #gs + 1];
        cur = (g and M.startOf(M.last, g)) or cur;
        pressed.select = nil;
    end
    if cur then M.sel = { id = cur.id, x = cur.x, y = cur.y, w = cur.w, h = cur.h, seen = M.frameNo, group = cur.group }; end
    M.clickNow, M.rightNow = pressed.a == true, pressed.x == true;
    if pressed.select then M.toggle(false); return 'select'; end   -- (nothing on the HUD to step to)
    if pressed.b then
        -- an ImGui popup open (the chat's channel list, a tab's menu): B closes it, the hand stays where it was
        local nav = package.loaded['modules.pad.nav'];
        if nav and nav.closeTopPopup and nav.closeTopPopup() then return nil; end
        M.toggle(false);
        return 'b';
    end
    if pressed.start then M.toggle(false); return 'start'; end
    -- a direction (held: again after a wait)
    local dir;
    for _, n in ipairs(DIRS) do if b[n] then dir = n; break; end end   -- (the D-pad: the left stick still walks)
    local now = M.sys.now();
    if not dir then heldDir = nil; return nil; end
    if heldDir and heldDir.dir == dir and now < heldDir.nextAt then return nil; end
    heldDir = { dir = dir, nextAt = now + ((heldDir and heldDir.dir == dir) and M.REPEAT_EVERY or M.REPEAT_WAIT) };
    if not cur then return nil; end
    local to = require('modules.pad.nav').nearest(M.last, cur, dir);
    if to then M.sel = { id = to.id, x = to.x, y = to.y, w = to.w, h = to.h, seen = M.frameNo }; end
    return nil;
end

return M;
