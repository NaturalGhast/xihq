--[[
* xifui - the game's own event message window (TkEventMsg2): where an event's words and its "go on"
* arrow are drawn. xifui hides it while its talk box shows the line, and goes on through it.
*
* Finding it: the signatures are atom0s's (his stepdialog add-on presses Enter on the window the same
* way). Hiding it: the visibility bytes of a window's primitive, as atom0s's hideparty sets them for the
* party list. Both are untested on this window: /xifui debug logs what they find.
--]]

local debug = require('lib.debug');
local okFfi, ffi = pcall(require, 'ffi');
if okFfi then
    pcall(ffi.cdef, 'typedef void (__thiscall* xifui_TkEventMsg2_OnKeyDown_f)(int32_t, int16_t, int16_t);');
end

local M = { found = nil, hidden = false };

local SIG_FUNC = '538B5C240856578B7C24148BF15753E8????????8B0D????????3BF174';
local SIG_THIS = '8B0D????????85C90F??????????8B410885C00F';

local pFunc, pThis, onKeyDown;

local function find()
    if M.found ~= nil then return M.found; end
    local okF, f = pcall(ashita.memory.find, 'FFXiMain.dll', 0, SIG_FUNC, 0, 0);
    local okT, t = pcall(ashita.memory.find, 'FFXiMain.dll', 0, SIG_THIS, 2, 0);
    pFunc = okF and f or 0;
    pThis = okT and t or 0;
    if okFfi and pFunc ~= 0 then
        local ok, fn = pcall(ffi.cast, 'xifui_TkEventMsg2_OnKeyDown_f', pFunc);
        if ok then onKeyDown = fn; end
    end
    M.found = pThis ~= 0;
    debug.log('eventmsg: window %s, go-on call %s', pThis ~= 0 and 'found' or 'NOT found',
        onKeyDown and 'found' or 'NOT found');
    return M.found;
end

---The window object (0 while the game has none).
function M.object()
    if not find() then return 0; end
    local p = ashita.memory.read_uint32(pThis);
    if p == 0 then return 0; end
    return ashita.memory.read_uint32(p);
end

---Its primitive (what is drawn), 0 when none.
local function primitive()
    local obj = M.object();
    if obj == 0 then return 0; end
    return ashita.memory.read_uint32(obj + 0x08);
end

local function setVisible(v)
    local prim = primitive();
    if prim == 0 then return false; end
    ashita.memory.write_uint8(prim + 0x69, v);
    ashita.memory.write_uint8(prim + 0x6A, v);
    return true;
end

---Hides (true) or shows (false) the window. Called every frame: the game may show it again itself.
function M.hide(on)
    if on then
        local prim = primitive();
        if prim == 0 then return; end
        if not M.hidden and debug.on then
            debug.log('eventmsg: hiding (bytes were %d %d)', ashita.memory.read_uint8(prim + 0x69),
                ashita.memory.read_uint8(prim + 0x6A));
        end
        setVisible(0);
        M.hidden = true;
    elseif M.hidden then
        -- only ever puts back what xifui took away
        setVisible(1);
        M.hidden = false;
        debug.log('eventmsg: shown again');
    end
end

---Presses Enter on the window (the event goes on). False when it can't, so the caller taps the key.
function M.goOn()
    local obj = M.object();
    if obj == 0 or not onKeyDown then return false; end
    local ok, err = pcall(onKeyDown, obj, 5, -1);
    if not ok then debug.log('eventmsg: go-on call failed: %s', tostring(err)); end
    return ok;
end

return M;
