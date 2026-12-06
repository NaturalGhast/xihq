--[[
* xifui - the game's event message window (TkEventMsg2) and the small menu it opens while it waits on a
* line (its "go on" arrow).
*
* Going on: presses Enter on the window, as atom0s's stepdialog add-on does (his signatures). Works in
* game (seen in /xifui debug, 2026-12-05).
*
* Hiding the arrow: the game opens a menu named rem4li2 for exactly as long as it waits on a line. Its
* place on screen is kept as rectangles in the menu's object and header (16-bit x, y, x2, y2; read from a
* dump in game). xifui moves it far below the screen while its own box has the words, and puts it back
* after. Untested: /xifui debug logs what it moves.
--]]

local debug     = require('lib.debug');
local gamestate = require('lib.gamestate');
local okFfi, ffi = pcall(require, 'ffi');
if okFfi then
    pcall(ffi.cdef, 'typedef void (__thiscall* xifui_TkEventMsg2_OnKeyDown_f)(int32_t, int16_t, int16_t);');
end

local M = { found = nil, moved = nil };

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

-- The 16-bit y values of the menu's rectangles: in its object (current place) and header (where it goes).
local OBJ_Y = { 0x3C, 0x40, 0x44, 0x48, 0x8E };
local HDR_Y = { 0x12, 0x16 };
local AWAY = 3000;   -- added to each: far below any screen

local function put(at, offs, vals)
    for i, off in ipairs(offs) do ashita.memory.write_uint16(at + off, vals[i]); end
end

local function get(at, offs)
    local out = {};
    for i, off in ipairs(offs) do out[i] = ashita.memory.read_uint16(at + off); end
    return out;
end

local function away(vals)
    local out = {};
    for i, v in ipairs(vals) do out[i] = (v + AWAY) % 0x10000; end
    return out;
end

---Moves the arrow's menu off the screen (true) or back (false). Called every frame.
function M.hide(on)
    local m = M.moved;
    local name = gamestate.menu();
    local obj, hdr = 0, 0;
    if name == M.WAIT_MENU then obj, hdr = gamestate.menuObject(); end
    if m and m.obj ~= obj then
        M.moved = nil;   -- that menu is gone (closed with its line): nothing to put back
        m = nil;
    end
    if on and obj ~= 0 and hdr ~= 0 then
        if not m then
            m = { obj = obj, hdr = hdr, objY = get(obj, OBJ_Y), hdrY = get(hdr, HDR_Y) };
            M.moved = m;
            debug.log('eventmsg: moving the arrow away (y %s / %s)', table.concat(m.objY, ','), table.concat(m.hdrY, ','));
        end
        put(obj, OBJ_Y, away(m.objY));
        put(hdr, HDR_Y, away(m.hdrY));
    elseif m and not on then
        put(m.obj, OBJ_Y, m.objY);
        put(m.hdr, HDR_Y, m.hdrY);
        M.moved = nil;
        debug.log('eventmsg: arrow put back');
    end
end

return M;
