--[[
* xifui - keeps held keys with the game while you click a window.
*
* Dear ImGui says it wants the keyboard (io.WantCaptureKeyboard) whenever any widget is held down, not only a
* text box. Ashita then keeps the keyboard from the game, so clicking a tab while running with W held made
* the game see W let go: the character slowed to a stop until the button came up.
*
* ImGui works the flag out afresh at the start of every frame, so clearing it after drawing came too late
* (the game had read its keys by then). ImGui's own override, SetNextFrameWantCaptureKeyboard, is applied
* where the flag is worked out: after every frame's windows are drawn xifui asks for "not wanted" next frame
* unless a text box is being typed in (WantTextInput), the only time the keyboard should leave the game.
--]]

local imgui = require('imgui');
local debug = require('lib.debug');

local M = { on = true, was = nil };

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

return M;
