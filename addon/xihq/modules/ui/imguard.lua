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
* The guard itself never throws: a throw from inside a Pop or End would skip ImGui's own call and leave the
* very pushes it is there to close (ImGui: "Missing PopStyleColor()"). Its own bookkeeping runs in pcall, the
* real call is made whatever happens to it, a push is kept only once ImGui took it (pcall(imgui.PushFont, ...)
* can fail), and the stack's length is its own count, never #, its entries checked before use.
*
* What it had to put right is kept in M.problems (the tests fail on any) and written to the debug log once.
--]]

local imgui = require('imgui');

local M = { stack = {}, n = 0, problems = {}, recovered = {}, seen = {}, installed = false, real = {} };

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
    text = tostring(text);
    if #M.problems < 500 then M.problems[#M.problems + 1] = text; end
    if not M.seen[text] then
        M.seen[text] = true;
        local ok, dbg = pcall(require, 'lib.debug');
        if ok and dbg and dbg.log then pcall(dbg.log, 'imgui: %s', text); end
    end
end

-- ---------------------------------------------------------------- the stack (its own count; entries checked)

---Puts the stack right if it has a gap or its count is off: what is in it, in order, its count anew. Told.
function M.mend(why)
    local keys = {};
    for k, e in pairs(M.stack) do
        if type(k) == 'number' and type(e) == 'table' then keys[#keys + 1] = k; end
    end
    table.sort(keys);
    local fresh = {};
    for i, k in ipairs(keys) do fresh[i] = M.stack[k]; end
    M.stack, M.n = fresh, #keys;
    M.gap = false;
    problem('the guard\'s own list was out of order (' .. tostring(why or 'a gap') .. '): mended');
end

-- whether the stack is as its count says (1..n all there, nothing past n)
local function whole()
    local n = M.n;
    if type(n) ~= 'number' or type(M.stack) ~= 'table' then return false; end
    for i = 1, n do if type(M.stack[i]) ~= 'table' then return false; end end
    return M.stack[n + 1] == nil;
end

local function check(why)
    if M.gap or not whole() then
        if type(M.stack) ~= 'table' then M.stack = {}; end
        M.mend(why);
    end
end

local function add(e)
    local n = M.n + 1;
    M.stack[n] = e;
    M.n = n;
end

local function removeAt(i)
    local n = M.n;
    if type(i) ~= 'number' or i < 1 or i > n then return nil; end
    local e = M.stack[i];
    for k = i, n - 1 do M.stack[k] = M.stack[k + 1]; end
    M.stack[n] = nil;
    M.n = n - 1;
    return e;
end

local function at(i)
    local e = M.stack[i];
    if type(e) ~= 'table' then M.gap = true; return nil; end
    return e;
end

local function where()
    for i = M.n, 1, -1 do
        local e = at(i);
        if e and (e.kind == 'window' or e.kind == 'child') then return tostring(e.name); end
    end
    return 'no window';
end

-- the most recent entry of a kind (its index), or nil
local function find(kind)
    for i = M.n, 1, -1 do
        local e = at(i);
        if e and e.kind == kind then return i; end
    end
    return nil;
end

-- ImGui's style colours, style vars and fonts are one stack for all windows: a window may pop one pushed
-- before it began and push another, so long as it ends with no more than it began with. Its IDs, item widths,
-- groups and what began inside it must all be closed before it ends.
local GLOBAL = { color = true, var = true, font = true };

local function count(kind)
    local n = 0;
    for i = 1, M.n do
        local e = at(i);
        if e and e.kind == kind then n = n + 1; end
    end
    return n;
end

-- ---------------------------------------------------------------- closing

local reuseBegin;

-- a window's draw list past this many vertices is told (65,536 is where its shapes smear)
M.VTX_WARN = 60000;

local function vertices(get) local dl = get(); return dl and dl._VtxCurrentIdx; end
local function checkVertices(e)
    local get = M.real.GetWindowDrawList;
    if not get then return; end
    local ok, n = pcall(vertices, get);
    if ok and type(n) == 'number' and n >= M.VTX_WARN then
        problem(('%s drew %d+ vertices (65,536 at most: then it smears); draw only what is in sight'):format(
            tostring(e.name), M.VTX_WARN));
    end
end

-- closes the entry at index i with the real call (each in pcall: a bad close never stops the rest). final: the
-- End the caller asked for (M.closedReal says it was made, so it is never made twice).
local ZERO2 = { 0, 0 };
-- Begin entries are kept for the next Begin, as push entries are (pushEntry): every window, child, group and
-- tooltip begun each frame made an entry, a counts table, a place table, a closure and a table of its arguments.
local spareBegin, nSpareBegin = {}, 0;
local function beginEntry()
    if nSpareBegin > 0 then
        local e = spareBegin[nSpareBegin];
        spareBegin[nSpareBegin] = nil;
        nSpareBegin = nSpareBegin - 1;
        return e;
    end
    return { began = true, counts = {}, origin = { 0, 0 } };
end
reuseBegin = function (e)
    if e.began and nSpareBegin < 64 then
        e.name, e.hasOrigin = nil, false;
        nSpareBegin = nSpareBegin + 1;
        spareBegin[nSpareBegin] = e;
    end
end
M.beginSpares = function () return nSpareBegin; end   -- (tests)

local function closeAt(i, final)
    local e = removeAt(i);
    if not e then return; end
    local R = M.real;
    if POP_OF[e.kind] then
        local f = R[POP_OF[e.kind]];
        if f then pcall(f); end
    else
        if e.kind == 'window' or e.kind == 'child' then
            checkVertices(e);
            if e.hasOrigin then
                pcall(R.SetCursorScreenPos, e.origin);
                pcall(R.Dummy, ZERO2);
            end
        end
        local f = R[CLOSE[e.kind]];
        if final then M.closedReal = true; end
        if f then pcall(f); end
        reuseBegin(e);
    end
end
local function closeTop() closeAt(M.n); end

-- before what begun at index i ends: closes what was left open inside it, saying so
local function unwindAbove(i, closing)
    local began = at(i);
    if not began then return; end
    for j = M.n, i + 1, -1 do
        local e = at(j);
        if e then
            local keep = GLOBAL[e.kind] and began.counts and count(e.kind) <= (began.counts[e.kind] or 0);
            if not keep then
                problem(('%s left open in %s (closed by %s)'):format(e.what or e.kind, where(), closing));
                closeAt(j);
            end
        end
    end
end

-- ---------------------------------------------------------------- the wrappers

-- the guard's own slip: told, never thrown
local function slipped(name, err)
    problem(('guard slipped in %s: %s'):format(name, tostring(err)));
    pcall(check, 'after a slip');
end

-- A push's entry: { kind, what } and nothing else, kept for reuse once popped (a few hundred pushes a frame:
-- one table each, and a closure for its pcall, were about 200 KB of garbage a frame).
local spare, nSpare = {}, 0;
local function pushEntry(kind, what)
    local e;
    if nSpare > 0 then
        e = spare[nSpare];
        spare[nSpare] = nil;
        nSpare = nSpare - 1;
    else
        e = { push = true };
    end
    e.kind, e.what = kind, what;
    return e;
end
local function reuse(e)
    if type(e) == 'table' and e.push and nSpare < 256 then
        nSpare = nSpare + 1;
        spare[nSpare] = e;
    end
end
M.spares = function () return nSpare; end   -- (tests)

local function keepPush(name, kind)
    if M.gap or not whole() then check('before ' .. name); end
    add(pushEntry(kind, name));
end

local function wrapPush(name, kind)
    imgui[name] = function (...)
        local r1, r2 = M.real[name](...);   -- ImGui's error (a bad argument) is the caller's: nothing kept then
        local ok, err = pcall(keepPush, name, kind);
        if not ok then slipped(name, err); end
        return r1, r2;
    end
end

-- how a Pop goes: 'skip' (nothing pushed), 'some' (fewer than asked: pop those), 'all'
local function popPlan(name, kind, n)
    if M.gap or not whole() then check('before ' .. name); end
    local want = 1;
    if (kind == 'color' or kind == 'var') and type(n) == 'number' then want = n; end
    local done = 0;
    for _ = 1, want do
        local i = find(kind);
        if not i then break; end
        reuse(removeAt(i));
        done = done + 1;
    end
    if done < want then
        problem(('%s(%d) with %d pushed, in %s'):format(name, want, done, where()));
        if done == 0 then return 'skip'; end
        if kind == 'color' or kind == 'var' then return 'some', done; end
    end
    return 'all';
end

local function wrapPop(name, kind)
    imgui[name] = function (n, ...)
        local ok, how, some = pcall(popPlan, name, kind, n);
        if not ok then slipped(name, how); return M.real[name](n, ...); end
        if how == 'skip' then return; end
        if how == 'some' then return M.real[name](some); end
        return M.real[name](n, ...);
    end
end

-- mode: 'always' (the End is due whatever Begin returned), 'when' (only when it returned true), 'unless'
-- (unless it returned false: BeginTooltip, which older ImGui returns nothing from)
local function keepBegin(name, kind, label)
    if M.gap or not whole() then check('before ' .. name); end
    local e = beginEntry();
    e.kind, e.what, e.name = kind, name, label;
    local c = e.counts;
    c.color, c.var, c.font = count('color'), count('var'), count('font');
    e.hasOrigin = false;
    if kind == 'window' or kind == 'child' then
        local okP, x, y = pcall(M.real.GetCursorScreenPos);
        if okP then
            if type(x) == 'table' then x, y = x.x or x[1], x.y or x[2]; end
            if type(x) == 'number' and type(y) == 'number' then e.origin[1], e.origin[2], e.hasOrigin = x, y, true; end
        end
    end
    add(e);
end

local function wrapBegin(name, kind, mode)
    imgui[name] = function (...)
        local r1, r2, r3 = M.real[name](...);
        if mode == 'always' or (mode == 'when' and r1) or (mode == 'unless' and r1 ~= false) then
            local ok, err = pcall(keepBegin, name, kind, (...));
            if not ok then slipped(name, err); end
        end
        return r1, r2, r3;
    end
end

local function endWith(name, kind)
    if M.gap or not whole() then check('before ' .. name); end
    local i = find(kind);
    if not i then
        problem(('%s with nothing begun, in %s'):format(name, where()));
        return;
    end
    unwindAbove(i, name);
    closeAt(find(kind), true);
end

local function wrapEnd(name, kind)
    imgui[name] = function ()
        M.closedReal = false;
        local ok, err = pcall(endWith, name, kind);
        if not ok then
            slipped(name, err);
            if not M.closedReal then pcall(M.real[name]); end
        end
        M.closedReal = false;
    end
end

---Wraps imgui's calls (once). Safe to call again.
function M.install()
    if M.installed or rawget(imgui, '__xihq_guard') then M.installed = true; return; end
    local ok = pcall(function ()
        for _, name in ipairs({ 'SetCursorScreenPos', 'Dummy', 'GetCursorScreenPos', 'GetWindowDrawList' }) do
            M.real[name] = imgui[name];
        end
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
function M.mark() return M.n; end

---Closes what was opened since a mark. after: an error skipped its End or Pop (kept in M.recovered, not a
---problem of the code's: the error is shown for itself).
function M.restore(mark, why, afterError)
    pcall(check, 'before a restore');
    mark = tonumber(mark) or 0;
    local guardN = M.n + 1;   -- each turn closes one: never more turns than there are entries
    while M.n > mark and guardN > 0 do
        guardN = guardN - 1;
        local top = at(M.n);
        if top then
            local text = ('%s left open in %s%s'):format(top.what or top.kind, where(), why and (' (' .. why .. ')') or '');
            if afterError then
                if #M.recovered < 500 then M.recovered[#M.recovered + 1] = text; end
            else
                problem(text);
            end
            pcall(closeTop);
        else
            removeAt(M.n);
        end
    end
end

---The start of a frame: nothing should be open.
function M.frameStart()
    pcall(check, 'at the start of the frame');
    if M.n > 0 then M.restore(0, 'from the last frame'); end
end

---The end of a frame: closes anything still open.
function M.frameEnd()
    pcall(check, 'at the end of the frame');
    if M.n > 0 then M.restore(0, 'at the end of the frame'); end
end

---Runs fn(...) in pcall; on an error, closes what it left open. Returns pcall's results.
local function afterCall(mark, ok, ...)
    if not ok then M.restore(mark, 'after an error', true); end
    return ok, ...;
end
function M.pcall(fn, ...)
    return afterCall(M.n, pcall(fn, ...));   -- (no table for the results: it ran for every HUD element a frame)
end

return M;
