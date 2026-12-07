--[[
* XIHQ - the mouse cursor over the world shows what a right-click there would do (interact.hoverKind): a
* speech bubble over someone to talk to, a hand over a door, ???, chest or crystal, a sword over an enemy, a
* pick, axe or sickle over a gathering point. Anywhere else the cursor is Windows' (the game's) as always.
*
* While one shows, Windows' cursor is hidden (one ShowCursor step, given back the same way, as the camera's
* look does) and XIHQ draws its own: FFXIV's when the import has them (xiv\cursor\cursors.lua), else drawn.
* Never while a look turns the camera (it hides the cursor itself), over a XIHQ window, in an event or a game
* menu, with a button held, or with XIHQ off (classic mode). Settings: ui.hover_cursor = false turns it off.
*
* Windows' show count is the game thread's, but whether the cursor shows (GetCursorInfo) is whoever's window
* has it: from another app it read as shown, XIHQ forgot its step without giving it back, and back in the game
* the cursor was gone (a log, 2026-12-07). So XIHQ's step is always given back by count, never on that reading,
* nothing is hidden while the window is in the background, and a cursor hidden with nothing of XIHQ's drawn or
* turning the camera is shown again (M.fixHidden; /xihq unstick: M.restore).
--]]

local imgui = require('imgui');
local ffi   = require('ffi');
local bit   = require('bit');
local debug = require('lib.debug');

local M = { kind = nil, idx = nil, hid = false };

pcall(ffi.cdef, [[
typedef struct { long x; long y; } xihq_cur_pt;
typedef struct { uint32_t cbSize; uint32_t flags; void* hCursor; xihq_cur_pt pt; } xihq_cur_info;
int xihq_cur_GetCursorInfo(xihq_cur_info* info) __asm__("GetCursorInfo");
int xihq_cur_ShowCursor(int show) __asm__("ShowCursor");
uint32_t xihq_cur_GetCurrentThreadId(void) __asm__("GetCurrentThreadId");
uint32_t xihq_cur_GetWindowThreadProcessId(void* hwnd, uint32_t* pid) __asm__("GetWindowThreadProcessId");
void* xihq_cur_GetForegroundWindow(void) __asm__("GetForegroundWindow");
uint32_t xihq_cur_GetCurrentProcessId(void) __asm__("GetCurrentProcessId");
int xihq_cur_ClipCursor(void* rect) __asm__("ClipCursor");
typedef struct { long l; long t; long r; long b; } xihq_cur_rect;
int xihq_cur_GetClipCursor(xihq_cur_rect* r) __asm__("GetClipCursor");
void* xihq_cur_SetCursor(void* cursor) __asm__("SetCursor");
void* xihq_cur_LoadCursorA(void* instance, uintptr_t name) __asm__("LoadCursorA");
]]);

local function interact() return require('modules.ui.interact'); end
local function targeting() return require('modules.targeting.init'); end

-- In a table tests replace.
M.sys = {
    -- True while Windows shows the cursor.
    showing = function ()
        local ci = ffi.new('xihq_cur_info'); ci.cbSize = ffi.sizeof('xihq_cur_info');
        if ffi.C.xihq_cur_GetCursorInfo(ci) == 0 then return true; end
        return bit.band(ci.flags, 1) ~= 0;
    end,
    -- ShowCursor: returns the new show count.
    show = function (on) return ffi.C.xihq_cur_ShowCursor(on and 1 or 0); end,
    -- True while the window in front is the game's (its process).
    front = function ()
        local fg = ffi.C.xihq_cur_GetForegroundWindow();
        if fg == nil then return false; end
        local pid = ffi.new('uint32_t[1]');
        ffi.C.xihq_cur_GetWindowThreadProcessId(fg, pid);
        return pid[0] == ffi.C.xihq_cur_GetCurrentProcessId();
    end,
    now = os.clock,
    -- Why the cursor is left alone now (nil: it may change).
    busy = function ()
        local gs = require('lib.gamestate');
        if not gs.loggedIn() then return 'not in the world'; end
        if gs.event() then return 'event'; end
        local menu = gs.menu();
        if not gs.noMenu(menu) or menu == 'playermo' then return 'game menu'; end   -- (its command menu counts)
        local okC, cam = pcall(require, 'modules.camera.init');
        if okC and ((cam.lookActive and cam.lookActive()) or (cam.L and cam.L.looking)) then return 'looking'; end
        if require('modules.ui.init').buttonHeld() then return 'button held'; end
        return nil;
    end,
    -- True when this thread is the game window's: ShowCursor's count is the calling thread's, so it's only
    -- called where the window's messages are handled (else from M.mouse, on that thread).
    windowThread = function ()
        local hwnd = ffi.cast('void*', AshitaCore:GetProperties():GetFinalFantasyHwnd());
        return ffi.C.xihq_cur_GetCurrentThreadId() == ffi.C.xihq_cur_GetWindowThreadProcessId(hwnd, nil);
    end,
    -- The import's cursors file (nil: none).
    cursorsFile = function ()
        return AshitaCore:GetInstallPath() .. 'config\\addons\\xihq\\xiv\\cursor\\cursors.lua';
    end,
};

-- ---------------------------------------------------------------- Windows' cursor

M.want = false;           -- XIHQ wants Windows' cursor hidden (its own drawn)
M.onWindowThread = nil;   -- frames run on the window's thread (nil: not known yet)
M.fix = false;            -- Windows' cursor to be shown again (count up to 0) at the next apply
M.HIDDEN_FIX = 0.3;       -- seconds hidden with nothing of XIHQ's drawn before it is shown again

local function inFront()
    if not M.sys.front then return true; end
    local ok, f = pcall(M.sys.front);
    return not ok or f ~= false;
end

---Windows' cursor shown: its count brought up to 0 (as the camera's look leaves it).
local function countToZero()
    local n, count = 0, M.sys.show(true);
    while count < 0 and n < 20 do count = M.sys.show(true); n = n + 1; end
    if count > 0 then M.sys.show(false); end
end

local function sameThread()
    if M.onWindowThread == nil then
        local ok, same = pcall(M.sys.windowThread);
        M.onWindowThread = not ok or same == true;
        debug.log("cursor: frames are %s the window's thread%s", M.onWindowThread and 'on' or 'NOT on',
            M.onWindowThread and '' or ": Windows' cursor shown and hidden from the mouse event");
    end
    return M.onWindowThread;
end

---Does what M.want says, on the window's thread: hides Windows' cursor while it shows (one step; already
---hidden by the game or the camera, it's left so), or gives back XIHQ's step (the count capped at 0, as the
---camera leaves it).
function M.apply()
    if M.fix then
        M.fix = false;
        if not M.want then M.hid = false; countToZero(); return; end
    end
    if M.want then
        if M.hid and not M.sys.showing() then return; end   -- still hidden by XIHQ
        M.hid = false;                                      -- (shown again by someone: the camera's look ending)
        if not M.sys.showing() then return; end
        M.sys.show(false);
        M.hid = true;
        return;
    end
    if not M.hid then return; end
    M.hid = false;
    -- XIHQ's step back, by count (capped at 0): not on GetCursorInfo, which reads another app's cursor when the
    -- mouse is over it
    local count = M.sys.show(true);
    if count > 0 then M.sys.show(false); end
end

local function want(on)
    M.want = on;
    if sameThread() then M.apply(); end
end

---Hides Windows' cursor; true when XIHQ draws its own (it hid it).
local function hideOs()
    want(true);
    return M.hid and not M.sys.showing();
end

---Gives Windows' cursor back, if XIHQ hid it.
function M.release() want(false); end

---Windows' cursor shown now, whatever hid it (/xihq unstick; unload). Also at the next mouse message, which
---is on the window's thread whatever thread this runs on.
function M.restore()
    M.want, M.fix, M.fixNext = false, true, true;
    M.hidSince = nil;
    if sameThread() then M.apply(); end
end

---What Windows' cursor is now, in a line: shown or hidden, its handle, the show count on this thread, whether it
---is kept in a rectangle, and the thread (the window's or not).
function M.state()
    local ci = ffi.new('xihq_cur_info'); ci.cbSize = ffi.sizeof('xihq_cur_info');
    local okI = ffi.C.xihq_cur_GetCursorInfo(ci) ~= 0;
    local count = M.sys.show(true); M.sys.show(false); count = count - 1;   -- reads the count, leaves it
    local r = ffi.new('xihq_cur_rect');
    local clip = ffi.C.xihq_cur_GetClipCursor(r) ~= 0 and ('%d,%d-%d,%d'):format(r.l, r.t, r.r, r.b) or '?';
    local okT, same = pcall(M.sys.windowThread);
    return ('%s, handle %s, count %d on this thread (%s), kept in %s'):format(
        okI and (bit.band(ci.flags, 1) ~= 0 and 'shown' or 'hidden') or '?',
        okI and (ci.hCursor == nil and 'none' or ('0x%X'):format(tonumber(ffi.cast('uintptr_t', ci.hCursor)))) or '?',
        count, okT and (same and "the window's" or "NOT the window's") or '?', clip);
end

---Windows' cursor made whole: the show count up to 0 (here, and on the window's thread at its next mouse message),
---no rectangle keeping it in, and the arrow if it has no shape. /xihq cursor; load and unload.
function M.normalize(say)
    say = say or function () end;
    local okB, before = pcall(M.state);
    debug.log('cursor: before %s', tostring(before)); say('Cursor before: ' .. tostring(before));
    M.want, M.hid, M.fixNext, M.hidSince = false, false, true, nil;
    pcall(countToZero);
    pcall(ffi.C.xihq_cur_ClipCursor, nil);
    pcall(function ()
        local ci = ffi.new('xihq_cur_info'); ci.cbSize = ffi.sizeof('xihq_cur_info');
        if ffi.C.xihq_cur_GetCursorInfo(ci) ~= 0 and ci.hCursor == nil then
            ffi.C.xihq_cur_SetCursor(ffi.C.xihq_cur_LoadCursorA(nil, 32512));   -- IDC_ARROW
        end
    end);
    local okA, after = pcall(M.state);
    debug.log('cursor: after %s', tostring(after)); say('Cursor after: ' .. tostring(after));
end

---Nothing of XIHQ's drawn and no look: Windows' cursor hidden over the game window in front for HIDDEN_FIX
---seconds is shown again (a step left over from somewhere).
function M.fixHidden()
    local okC, cam = pcall(require, 'modules.camera.init');
    local looking = okC and ((cam.lookActive and cam.lookActive()) or (cam.L and cam.L.looking));
    local io = imgui.GetIO();
    if M.want or looking or not inFront() or (io and io.MouseDrawCursor) or M.sys.showing() then
        M.hidSince = nil;
        return;
    end
    local now = M.sys.now();
    M.hidSince = M.hidSince or now;
    if now - M.hidSince < M.HIDDEN_FIX then return; end
    M.hidSince = nil;
    debug.log("cursor: Windows' hidden with nothing of XIHQ's drawn: shown again");
    M.fix = true;
    if sameThread() then M.apply(); end
end

---The window's mouse messages (on its thread): where the cursor is shown and hidden when frames run on another.
function M.mouse()
    if M.fixNext then
        M.fixNext = false;
        if not M.want then
            pcall(countToZero);
            pcall(ffi.C.xihq_cur_ClipCursor, nil);
        end
    end
    if M.onWindowThread == false then M.apply(); end
end

-- ---------------------------------------------------------------- who is under it

M.PEOPLE_EVERY, M.PICK_EVERY = 0.3, 0.12;   -- seconds: who is around, re-read; the pick, redone if still
local people, peopleAt = nil, -1;
local last = { x = nil, y = nil, at = -1 };

---What a right-click at x, y would do (interact.hoverKind) and on whom.
function M.under(x, y)
    local now = M.sys.now();
    if not people or now - peopleAt >= M.PEOPLE_EVERY then
        people, peopleAt = targeting().people(50, false, true), now;
    end
    local idx = targeting().at(x, y, people, true);
    return interact().hoverKind(idx), idx;
end

-- ---------------------------------------------------------------- FFXIV's cursors, if imported

local imported, triedAt = nil, -100;   -- { [kind] = { tex, w, h, hx, hy } }

local function loadImported()
    local now = M.sys.now();
    if imported ~= nil or now - triedAt < 5 then return imported or nil; end
    triedAt = now;
    local okF, file = pcall(M.sys.cursorsFile);
    if not okF then return nil; end
    local ok, list = pcall(dofile, file);
    if not ok or type(list) ~= 'table' then return nil; end
    local dir = file:match('^(.*\\)') or '';
    local gfx = require('modules.ui.gfx');
    local out = {};
    for kind, e in pairs(list) do
        if type(e) == 'table' and type(e.file) == 'string' then
            local tex = gfx.file(dir .. e.file);
            if tex then
                local hot = type(e.hot) == 'table' and e.hot or {};
                local sc = math.max(tonumber(e.scale) or 1, 0.01);   -- 2: the PNG is twice XIV's size
                out[kind] = { tex = tex, w = (tonumber(e.w) or 32) / sc, h = (tonumber(e.h) or 32) / sc,
                    hx = (tonumber(hot[1] or hot.x) or 0) / sc, hy = (tonumber(hot[2] or hot.y) or 0) / sc };
            end
        end
    end
    imported = out;
    debug.log('cursor: FFXIV cursors imported: %d', (function () local n = 0; for _ in pairs(out) do n = n + 1; end return n; end)());
    return imported;
end

---Forgets the imported cursors (after an import), so they're read again.
function M.reload() imported, triedAt = nil, -100; end

-- ---------------------------------------------------------------- drawn cursors

local function col(c, a)
    local theme = require('modules.ui.theme');
    return theme.u32(c, a);
end

-- The arrow: its tip at the point.
local function arrow(dl, x, y, s)
    local C = require('modules.ui.theme').C;
    local p = function (ax, ay) return { x + ax * s, y + ay * s }; end
    local dark, fill = col({ 0.05, 0.04, 0.03, 1 }), col(C.accent);
    dl:AddTriangleFilled(p(-1, -2), p(-1, 20), p(15, 15), dark);
    dl:AddQuadFilled(p(4, 13), p(8, 12), p(12, 21), p(8, 23), dark);
    dl:AddTriangleFilled(p(0, 0), p(0, 17), p(12, 13), fill);
    dl:AddQuadFilled(p(4.6, 13.4), p(7.4, 12.6), p(10.6, 20), p(8.4, 21), fill);
    dl:AddLine(p(0.8, 1.5), p(0.8, 15), col(C.title, 0.9), 1 * s);
end

-- The badge beside the arrow: a dark disc with the kind's mark.
local MARKS = {};
function MARKS.talk(dl, cx, cy, s, fg, dark)
    dl:AddRectFilled({ cx - 6.5 * s, cy - 5 * s }, { cx + 6.5 * s, cy + 3.5 * s }, fg, 3.5 * s);
    dl:AddTriangleFilled({ cx - 3.5 * s, cy + 3 * s }, { cx + 0.5 * s, cy + 3 * s }, { cx - 4.5 * s, cy + 7 * s }, fg);
    for k = -1, 1 do dl:AddCircleFilled({ cx + k * 3.2 * s, cy - 0.8 * s }, 1.1 * s, dark, 8); end
end
function MARKS.interact(dl, cx, cy, s, fg)
    -- a hand, fingers up
    dl:AddRectFilled({ cx - 4 * s, cy - 0.5 * s }, { cx + 4.5 * s, cy + 6.5 * s }, fg, 2 * s);
    local tops = { -4.5, -6.5, -6, -4 };
    for k = 0, 3 do
        local fx = cx - 4 * s + k * 2.2 * s;
        dl:AddRectFilled({ fx, cy + tops[k + 1] * s }, { fx + 1.8 * s, cy + 1 * s }, fg, 0.9 * s);
    end
    dl:AddQuadFilled({ cx - 4 * s, cy + 1 * s }, { cx - 7.5 * s, cy - 1.5 * s }, { cx - 8 * s, cy + 0.2 * s },
        { cx - 4 * s, cy + 4 * s }, fg);
end
function MARKS.attack(dl, cx, cy, s, fg, dark, accent)
    -- a sword, point up and right
    dl:AddLine({ cx - 3 * s, cy + 3 * s }, { cx + 6.5 * s, cy - 6.5 * s }, fg, 2.6 * s);
    dl:AddTriangleFilled({ cx + 5.2 * s, cy - 7.4 * s }, { cx + 7.6 * s, cy - 7.6 * s }, { cx + 7.4 * s, cy - 5.2 * s }, fg);
    dl:AddLine({ cx - 6 * s, cy }, { cx, cy + 6 * s }, accent, 2.2 * s);
    dl:AddLine({ cx - 3 * s, cy + 3 * s }, { cx - 6.5 * s, cy + 6.5 * s }, accent, 2.2 * s);
end
function MARKS.mining(dl, cx, cy, s, fg, dark, accent)
    dl:AddBezierCubic({ cx - 7 * s, cy - 1 * s }, { cx - 3 * s, cy - 7 * s }, { cx + 3 * s, cy - 7 * s },
        { cx + 7 * s, cy - 1 * s }, fg, 2.4 * s);
    dl:AddLine({ cx, cy - 5.5 * s }, { cx, cy + 7 * s }, accent, 2.2 * s);
end
function MARKS.logging(dl, cx, cy, s, fg, dark, accent)
    dl:AddLine({ cx - 4 * s, cy + 7 * s }, { cx + 2 * s, cy - 6 * s }, accent, 2.2 * s);
    dl:AddQuadFilled({ cx + 0.5 * s, cy - 6.5 * s }, { cx + 7 * s, cy - 6 * s }, { cx + 6 * s, cy + 0.5 * s },
        { cx - 0.8 * s, cy - 2 * s }, fg);
end
function MARKS.harvesting(dl, cx, cy, s, fg, dark, accent)
    dl:AddBezierCubic({ cx - 2 * s, cy + 1 * s }, { cx - 6 * s, cy - 7 * s }, { cx + 6 * s, cy - 9 * s },
        { cx + 6 * s, cy - 1 * s }, fg, 2.2 * s);
    dl:AddLine({ cx - 2 * s, cy + 1 * s }, { cx - 6 * s, cy + 7 * s }, accent, 2.4 * s);
end
M.MARKS = MARKS;

---Draws a cursor of a kind with its point at x, y.
-- XIV has no gathering cursors: it shows its interact one there.
M.IMPORTED_AS = { mining = 'interact', logging = 'interact', harvesting = 'interact' };

function M.drawCursor(dl, kind, x, y, s)
    local list = loadImported() or {};
    local tex = list[kind] or list[M.IMPORTED_AS[kind] or ''];
    if tex then
        local k = s;
        local x0, y0 = x - tex.hx * k, y - tex.hy * k;
        dl:AddImage(tex.tex.ptr, { x0, y0 }, { x0 + tex.w * k, y0 + tex.h * k }, { 0, 0 }, { 1, 1 }, 0xFFFFFFFF);
        return 'imported';
    end
    local C = require('modules.ui.theme').C;
    arrow(dl, x, y, s);
    local mark = MARKS[kind];
    if mark then
        local cx, cy = x + 20 * s, y + 21 * s;
        dl:AddCircleFilled({ cx, cy }, 10.5 * s, col({ 0.05, 0.04, 0.03, 0.92 }), 24);
        dl:AddCircle({ cx, cy }, 10.5 * s, col(C.gold, 0.9), 24, 1.2 * s);
        local fg = kind == 'attack' and col({ 0.92, 0.92, 0.95, 1 }) or col(C.title);
        mark(dl, cx, cy, s, fg, col({ 0.05, 0.04, 0.03, 1 }), col(C.gold));
    end
    return 'drawn';
end

-- ---------------------------------------------------------------- each frame

---Whether the hover cursor is on (XIHQ on with click targeting, and ui.hover_cursor not false).
function M.on(S)
    if not interact().enabled then return false; end
    if type(S) == 'table' and (S.enabled == false or rawget(S, 'hover_cursor') == false) then return false; end
    return true;
end

local function setKind(kind, idx, why)
    if kind == M.kind and idx == M.idx then return; end
    M.kind, M.idx = kind, idx;
    if not debug.on then return; end
    if kind then
        local ent = AshitaCore:GetMemoryManager():GetEntity();
        debug.log('cursor: %s over %d %s (render %08X, spawn %X)', kind, idx or 0, tostring(ent:GetName(idx or 0)),
            ent:GetRenderFlags0(idx or 0) or 0, ent:GetSpawnFlags(idx or 0) or 0);
    else
        debug.log('cursor: Windows\' (%s)', why or 'nothing there');
    end
end

-- A XIHQ control under the mouse asks for a cursor each frame it is hovered (the Main Menu's buttons and their
-- lists: the pointing hand, 'link'). Only XIV's imported one: drawn ones are for the world. Asked while the
-- windows draw, after this frame's M.frame, so the next frame shows it.
M.frames, M.asked = 0, nil;

function M.point(kind) M.asked = { kind = kind or 'link', at = M.frames }; end

---The cursor a control asked for, drawn: true when it was (Windows' hidden meanwhile).
local function asked(S)
    local a = M.asked;
    if not a or a.at < M.frames - 1 then M.asked = nil; return false; end
    if not inFront() then return false; end
    if type(S) ~= 'table' or S.enabled == false or rawget(S, 'hover_cursor') == false then return false; end
    local list = loadImported();
    if not (list and list[a.kind]) then return false; end
    local io = imgui.GetIO();
    if not io or io.MouseDrawCursor then return false; end   -- XIHQ draws ImGui's cursor (an event)
    local okC, cam = pcall(require, 'modules.camera.init');
    if okC and ((cam.lookActive and cam.lookActive()) or (cam.L and cam.L.looking)) then return false; end
    if require('modules.ui.init').buttonHeld() then return false; end
    local x, y = imgui.GetMousePos();
    if type(x) == 'table' then x, y = x.x or x[1], x.y or x[2]; end
    if not x or not y then return false; end
    if not hideOs() then return true; end   -- the game hid it itself: hidden it stays
    M.drawCursor(imgui.GetForegroundDrawList(), a.kind, x, y, require('modules.ui.theme').s or 1);
    return true;
end

---Each frame (from the UI's draw). S: the ui settings.
local frame;
function M.frame(S)
    frame(S);
    -- the lost-cursor fix only where XIHQ hides it: XIHQ on, in the world, no event, game menu, look or held
    -- button (the game hides it on purpose in cutscenes and key-driven menus; classic mode leaves it alone)
    if M.want or not M.on(S) then M.hidSince = nil; return; end
    local okB, busy = pcall(M.sys.busy);
    if okB and busy then M.hidSince = nil; return; end
    pcall(M.fixHidden);
end

frame = function (S)
    M.frames = M.frames + 1;
    if asked(S) then setKind(nil, nil, 'a XIHQ control'); return; end
    if not inFront() then setKind(nil, nil, 'window in the background'); M.release(); return; end
    if not M.on(S) then setKind(nil, nil, 'off'); M.release(); return; end
    local io = imgui.GetIO();
    if not io or io.WantCaptureMouse or io.MouseDrawCursor then setKind(nil, nil, 'a window'); M.release(); return; end
    local busy = M.sys.busy();
    if busy then setKind(nil, nil, busy); M.release(); return; end
    local x, y = imgui.GetMousePos();
    if type(x) == 'table' then x, y = x.x or x[1], x.y or x[2]; end
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;
    if not x or not y or x < 0 or y < 0 or x >= sw or y >= sh then setKind(nil, nil, 'off the window'); M.release(); return; end
    local now = M.sys.now();
    if x ~= last.x or y ~= last.y or now - last.at >= M.PICK_EVERY then
        last.x, last.y, last.at = x, y, now;
        local ok, kind, idx = pcall(M.under, x, y);
        if not ok then debug.log('cursor: %s', tostring(kind)); kind, idx = nil, nil; end
        setKind(kind, idx);
    end
    if not M.kind then M.release(); return; end
    if not hideOs() then return; end   -- the game hid it itself: hidden it stays
    local s = require('modules.ui.theme').s or 1;
    M.drawCursor(imgui.GetForegroundDrawList(), M.kind, x, y, s);
end

---XIHQ going (unload) or off: Windows' cursor back.
function M.unload()
    setKind(nil, nil, 'unload');
    M.release();
    M.apply();   -- now, whatever the thread: no mouse message comes after
    pcall(M.normalize);   -- and whole, whatever left it hidden
end

-- Loaded (XIHQ loading): Windows' cursor made whole, a count an earlier load or anything else left below 0 included.
pcall(M.normalize);

return M;
