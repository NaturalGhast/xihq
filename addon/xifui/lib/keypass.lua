--[[
* xifui - keeps held keys with the game while you click a window.
*
* Holding a mouse button on a window (a tab, a button, a title bar) made the game see held keys let go: the
* character, running with W held, slowed to a stop until the button came up. Two things do it:
*
* 1. Dear ImGui says it wants the keyboard (io.WantCaptureKeyboard) whenever any widget is held, not only a
*    text box. ImGui works the flag out afresh at the start of every frame, so after every frame's windows
*    are drawn xifui asks for "not wanted" next frame with ImGui's own override,
*    SetNextFrameWantCaptureKeyboard, unless a text box is being typed in (WantTextInput).
* 2. Even so, the key state reaches xifui with the held keys cleared while a widget is held. So: keys held
*    before the click, and still held on the keyboard (GetAsyncKeyState), are put back in the key state the
*    game reads, for as long as a widget is held. Never while a text box is being typed in.
--]]

local imgui = require('imgui');
local debug = require('lib.debug');
local ffi   = require('ffi');

pcall(ffi.cdef, [[
    short __stdcall GetAsyncKeyState(int vKey);
    unsigned int __stdcall MapVirtualKeyA(unsigned int uCode, unsigned int uMapType);
]]);

local M = { on = true, was = nil, held = {}, restoring = nil };

---Call after all windows are drawn this frame.
function M.afterDraw()
    if not M.on then return; end
    local io = imgui.GetIO();
    if io == nil then return; end
    local want = io.WantCaptureKeyboard == true;
    local typing = io.WantTextInput == true;
    if not typing then
        local ok, err = pcall(imgui.SetNextFrameWantCaptureKeyboard, false);
        if not ok and not M.warned then
            M.warned = true;
            debug.log('keypass: SetNextFrameWantCaptureKeyboard failed: %s', tostring(err));
        end
    end
    if debug.on and want ~= M.was then
        debug.log('keypass: ImGui wants the keyboard: %s (typing: %s)', tostring(want), tostring(typing));
    end
    M.was = want;
end

-- DirectInput key -> virtual key (extended keys are 0x80 and up: scan code 0xE0xx).
local vkOf = {};
local function vk(k)
    local v = vkOf[k];
    if v == nil then
        local scan = k >= 0x80 and (0xE000 + k - 0x80) or k;
        local ok, r = pcall(function () return ffi.C.MapVirtualKeyA(scan, 3); end);   -- MAPVK_VSC_TO_VK_EX
        v = (ok and tonumber(r)) or 0;
        vkOf[k] = v;
    end
    return v;
end

---Whether a key is down on the keyboard right now (nil: can't tell).
function M.physical(k)
    local v = vk(k);
    if v == 0 then return nil; end
    local ok, r = pcall(function () return ffi.C.GetAsyncKeyState(v); end);
    if not ok then return nil; end
    return bit.band(tonumber(r), 0x8000) ~= 0;
end

---Whether a window widget is being held (not a text box being typed in).
function M.widgetHeld()
    local io = imgui.GetIO();
    if io == nil or io.WantTextInput == true then return false; end
    local ok, active = pcall(imgui.IsAnyItemActive);
    if ok and active then return true; end
    if io.WantCaptureMouse == true then
        for b = 0, 2 do
            local ok2, down = pcall(imgui.IsMouseDown, b);
            if ok2 and down then return true; end
        end
    end
    return false;
end

---key_state, before xifui remaps keys: puts back the keys held before a window was clicked.
function M.key_state(e)
    if not M.on or not e.data_raw then return; end
    local p = ffi.cast('uint8_t*', e.data_raw);
    if not M.widgetHeld() then
        -- remember what's held, and the game has it as it is
        local held = {};
        for k = 1, 255 do if p[k] >= 0x80 then held[k] = true; end end
        M.held = held;
        if M.restoring then
            M.restoring = nil;
            if debug.on then debug.log('keypass: window let go'); end
        end
        return;
    end
    local back;
    for k in pairs(M.held) do
        if p[k] < 0x80 then
            if M.physical(k) then
                p[k] = 0x80;
                back = (back and back .. ',' or '') .. ('0x%02X'):format(k);
            else
                M.held[k] = nil;   -- let go during the click
            end
        end
    end
    if debug.on and back ~= M.restoring then
        debug.log('keypass: window held, keys kept for the game [%s]', back or '');
    end
    M.restoring = back or '';
end

return M;
