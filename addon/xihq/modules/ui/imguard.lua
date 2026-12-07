--[[
* XIHQ - keeps ImGui's stacks whole. XIHQ's windows draw inside pcall, so an error halfway through one could
* leave a style colour pushed, a child begun or a popup open; ImGui then stops on its own checks. This wraps
* imgui's Begin/End and Push/Pop calls (in XIHQ's own Lua state only) and keeps a stack of what is open:
*
* - an End or Pop closes whatever was left open after its Begin first, as ImGui wants (and says so in the log);
* - an End or Pop with nothing to close is skipped (ImGui would stop on it);
* - a window or child always ends with an item at its top-left: newer ImGui stops when one ends with the
*   cursor moved past its content by SetCursorScreenPos and no item after (W.reach, a layout ending on a set
*   cursor, a fraction of a pixel). A zero-size item where the content starts grows nothing.
* - M.frameEnd() closes anything still open when the frame is done.
* - a window or child that drew near 65,536 vertices is told: its draw list has 16-bit indices and the game's
*   renderer no vertex offset, so past that its shapes join the wrong points (smeared text and pictures).
*
* What it had to put right is kept in M.problems (the tests fail on any) and written to the debug log once.
--]]

local imgui = require('imgui');

local M = { stack = {}, problems = {}, recovered = {}, seen = {}, installed = false, real = {} };

-- push / pop pairs: the kind each one keeps on the stack
local PUSH = { PushStyleColor = 'color', PushStyleVar = 'var', PushID = 'id', PushItemWidth = 'width', PushFont = 'font',
    PushClipRect = 'clip', PushTextWrapPos = 'wrap', PushTabStop = 'tabstop', PushButtonRepeat = 'repeat',
    PushAllowKeyboardFocus = 'focus' };
local POP = { PopStyleColor = 'color', PopStyleVar = 'var', PopID = 'id', PopItemWidth = 'width', PopFont = 'font',
    PopClipRect = 'clip', PopTextWrapPos = 'wrap', PopTabStop = 'tabstop', PopButtonRepeat = 'repeat',
    PopAllowKeyboardFocus = 'focus' };
-- begun always (the End is due whatever Begin returned)
local ALWAYS = { Begin = 'window', BeginChild = 'child', BeginGroup = 'group', BeginDisabled = 'disabled' };
-- begun only when Begin returned true
local WHEN = { BeginPopup = 'popup', BeginPopupModal = 'popup', BeginPopupContextItem = 'popup',
    BeginPopupContextWindow = 'popup', BeginPopupContextVoid = 'popup', BeginCombo = 'combo', BeginMenu = 'menu',
    BeginMenuBar = 'menubar', BeginMainMenuBar = 'mainmenubar', BeginTable = 'table', BeginTabBar = 'tabbar',
    BeginTabItem = 'tabitem', BeginListBox = 'listbox', BeginDragDropSource = 'dragsource',
    BeginDragDropTarget = 'dragtarget', BeginTooltip = 'tooltip', TreeNode = 'tree', TreeNodeEx = 'tree' };
local CLOSE = { window = 'End', child = 'EndChild', group = 'EndGroup', disabled = 'EndDisabled', popup = 'EndPopup',
    combo = 'EndCombo', menu = 'EndMenu', menubar = 'EndMenuBar', mainmenubar = 'EndMainMenuBar', table = 'EndTable',
    tabbar = 'EndTabBar', tabitem = 'EndTabItem', listbox = 'EndListBox', dragsource = 'EndDragDropSource',
    dragtarget = 'EndDragDropTarget', tooltip = 'EndTooltip', tree = 'TreePop' };
local POP_OF = {};
for name, kind in pairs(POP) do POP_OF[kind] = name; end
local END = {};
for kind, name in pairs(CLOSE) do END[name] = kind; end

local function problem(text)
    if #M.problems < 500 then M.problems[#M.problems + 1] = text; end
    if not M.seen[text] then
        M.seen[text] = true;
        local ok, dbg = pcall(require, 'lib.debug');
        if ok and dbg and dbg.log then pcall(dbg.log, 'imgui: %s', text); end
    end
end

local function where()
    for i = #M.stack, 1, -1 do
        local e = M.stack[i];
        if e.kind == 'window' or e.kind == 'child' then return tostring(e.name); end
    end
    return 'no window';
end

-- the most recent entry of a kind (its index), or nil
local function find(kind)
    for i = #M.stack, 1, -1 do if M.stack[i].kind == kind then return i; end end
    return nil;
end

-- ImGui's style colours, style vars and fonts are one stack for all windows: a window may pop one pushed
-- before it began and push another, so long as it ends with no more than it began with. Its IDs, item widths,
-- groups and what began inside it must all be closed before it ends.
local GLOBAL = { color = true, var = true, font = true };

local function count(kind, upto)
    local n = 0;
    for i = 1, upto or #M.stack do if M.stack[i].kind == kind then n = n + 1; end end
    return n;
end

-- a window's draw list past this many vertices is told (65,536 is where its shapes smear)
M.VTX_WARN = 60000;

local function checkVertices(e)
    local get = M.real.GetWindowDrawList;
    if not get then return; end
    local ok, n = pcall(function () local dl = get(); return dl and dl._VtxCurrentIdx; end);
    if ok and type(n) == 'number' and n >= M.VTX_WARN then
        problem(('%s drew %d+ vertices (65,536 at most: then it smears); draw only what is in sight'):format(
            tostring(e.name), M.VTX_WARN));
    end
end

-- closes the entry at index i with the real call
local function closeAt(i)
    local e = table.remove(M.stack, i);
    if not e then return; end
    local R = M.real;
    if POP_OF[e.kind] then
        local f = R[POP_OF[e.kind]];
        if f then pcall(f); end
    else
        if e.kind == 'window' or e.kind == 'child' then checkVertices(e); end
        if (e.kind == 'window' or e.kind == 'child') and e.origin then
            pcall(R.SetCursorScreenPos, e.origin);
            pcall(R.Dummy, { 0, 0 });
        end
        local f = R[CLOSE[e.kind]];
        if f then pcall(f); end
    end
end
local function closeTop() closeAt(#M.stack); end

-- before what begun at index i ends: closes what was left open inside it, saying so
local function unwindAbove(i, closing)
    local began = M.stack[i];
    for j = #M.stack, i + 1, -1 do
        local e = M.stack[j];
        local keep = GLOBAL[e.kind] and began.counts and count(e.kind) <= (began.counts[e.kind] or 0);
        if not keep then
            problem(('%s left open in %s (closed by %s)'):format(e.what or e.kind, where(), closing));
            closeAt(j);
        end
    end
end

local function wrapPush(name, kind)
    imgui[name] = function (...)
        M.stack[#M.stack + 1] = { kind = kind, what = name };
        return M.real[name](...);
    end
end

local function wrapPop(name, kind)
    imgui[name] = function (n, ...)
        local real = M.real[name];
        local count = 1;
        if (kind == 'color' or kind == 'var') and type(n) == 'number' then count = n; end
        local done = 0;
        for _ = 1, count do
            local i = find(kind);
            if not i then break; end
            table.remove(M.stack, i);
            done = done + 1;
        end
        if done < count then
            problem(('%s(%d) with %d pushed, in %s'):format(name, count, done, where()));
            if done == 0 then return; end
            if kind == 'color' or kind == 'var' then return real(done); end
        end
        return real(n, ...);
    end
end

-- mode: 'always' (the End is due whatever Begin returned), 'when' (only when it returned true), 'unless'
-- (unless it returned false: BeginTooltip, which older ImGui returns nothing from)
local function wrapBegin(name, kind, mode)
    imgui[name] = function (...)
        local r1, r2, r3 = M.real[name](...);
        if mode == 'always' or (mode == 'when' and r1) or (mode == 'unless' and r1 ~= false) then
            local e = { kind = kind, what = name, name = (select(1, ...)),
                counts = { color = count('color'), var = count('var'), font = count('font') } };
            if kind == 'window' or kind == 'child' then
                local okP, x, y = pcall(M.real.GetCursorScreenPos);
                if okP then
                    if type(x) == 'table' then x, y = x.x or x[1], x.y or x[2]; end
                    if type(x) == 'number' and type(y) == 'number' then e.origin = { x, y }; end
                end
            end
            M.stack[#M.stack + 1] = e;
        end
        return r1, r2, r3;
    end
end

local function wrapEnd(name, kind)
    imgui[name] = function ()
        local i = find(kind);
        if not i then
            problem(('%s with nothing begun, in %s'):format(name, where()));
            return;
        end
        unwindAbove(i, name);
        closeAt(find(kind));
    end
end

---Wraps imgui's calls (once). Safe to call again.
function M.install()
    if M.installed or rawget(imgui, '__xihq_guard') then M.installed = true; return; end
    local ok = pcall(function ()
        for _, name in ipairs({ 'SetCursorScreenPos', 'Dummy', 'GetCursorScreenPos', 'GetWindowDrawList' }) do M.real[name] = imgui[name]; end
        local all = {};
        for name in pairs(PUSH) do all[name] = true; end
        for name in pairs(POP) do all[name] = true; end
        for name in pairs(ALWAYS) do all[name] = true; end
        for name in pairs(WHEN) do all[name] = true; end
        for name in pairs(END) do all[name] = true; end
        for name in pairs(all) do M.real[name] = imgui[name]; end
        for name, kind in pairs(PUSH) do if type(M.real[name]) == 'function' then wrapPush(name, kind); end end
        for name, kind in pairs(POP) do if type(M.real[name]) == 'function' then wrapPop(name, kind); end end
        for name, kind in pairs(ALWAYS) do if type(M.real[name]) == 'function' then wrapBegin(name, kind, 'always'); end end
        for name, kind in pairs(WHEN) do
            if type(M.real[name]) == 'function' then wrapBegin(name, kind, name == 'BeginTooltip' and 'unless' or 'when'); end
        end
        for name, kind in pairs(END) do if type(M.real[name]) == 'function' then wrapEnd(name, kind); end end
        rawset(imgui, '__xihq_guard', true);
    end);
    M.installed = ok;
end

---How deep the stack is now (a mark to unwind to).
function M.mark() return #M.stack; end

---Closes what was opened since a mark. after: an error skipped its End or Pop (kept in M.recovered, not a
---problem of the code's: the error is shown for itself).
function M.restore(mark, why, afterError)
    while #M.stack > (mark or 0) do
        local top = M.stack[#M.stack];
        local text = ('%s left open in %s%s'):format(top.what or top.kind, where(), why and (' (' .. why .. ')') or '');
        if afterError then
            if #M.recovered < 500 then M.recovered[#M.recovered + 1] = text; end
        else
            problem(text);
        end
        closeTop();
    end
end

---The start of a frame: nothing should be open.
function M.frameStart() if #M.stack > 0 then M.restore(0, 'from the last frame'); end end

---The end of a frame: closes anything still open.
function M.frameEnd() if #M.stack > 0 then M.restore(0, 'at the end of the frame'); end end

---Runs fn(...) in pcall; on an error, closes what it left open. Returns pcall's results.
function M.pcall(fn, ...)
    local mark = #M.stack;
    local res = { pcall(fn, ...) };
    if not res[1] then M.restore(mark, 'after an error', true); end
    return unpack(res, 1, table.maxn(res));
end

return M;
