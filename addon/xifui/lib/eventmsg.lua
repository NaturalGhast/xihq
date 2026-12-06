--[[
* xifui - the game's event message window (TkEventMsg2).
*
* Going on: presses Enter on the window, as atom0s's stepdialog add-on does (his signatures). Works in
* game (seen in /xifui debug, 2026-12-05).
*
* Not done here: hiding its arrow. The window's +8 is the menu it opens while it waits (rem4li2), which
* has no primitive for hideparty's visibility bytes, and moving that menu's rectangles did not hide it
* either (in game, 2026-12-05); the arrow is drawn in the chat log. Moving that menu's header moved it for good (the header is kept from one line
* to the next), so M.repair puts back what that build left moved.
--]]

local debug     = require('lib.debug');
local gamestate = require('lib.gamestate');
local okFfi, ffi = pcall(require, 'ffi');
if okFfi then
    pcall(ffi.cdef, 'typedef void (__thiscall* xifui_TkEventMsg2_OnKeyDown_f)(int32_t, int16_t, int16_t);');
end

local M = { found = nil };

M.WAIT_MENU = 'rem4li2';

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

---Presses Enter on the window (the event goes on). False when it can't, so the caller taps the key.
function M.goOn()
    local obj = M.object();
    if obj == 0 or not onKeyDown then return false; end
    local ok, err = pcall(onKeyDown, obj, 5, -1);
    if not ok then debug.log('eventmsg: go-on call failed: %s', tostring(err)); end
    return ok;
end

-- The wait menu header's y values (16-bit) that the earlier build pushed down 3000 at a time.
local HDR_Y = { 0x12, 0x16 };

---Puts the wait menu's header back where the game had it (298 / 368), if an earlier build moved it.
function M.repair()
    if gamestate.menu() ~= M.WAIT_MENU then return; end
    local _, hdr = gamestate.menuObject();
    if hdr == 0 or hdr == M.repaired then return; end
    M.repaired = hdr;
    for _, off in ipairs(HDR_Y) do
        local v = ashita.memory.read_uint16(hdr + off);
        if v >= 3000 then
            ashita.memory.write_uint16(hdr + off, v % 3000);
            debug.log('eventmsg: put the wait menu back (y %d -> %d)', v, v % 3000);
        end
    end
end

return M;
