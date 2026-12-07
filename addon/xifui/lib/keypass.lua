--[[
* xifui - keeps held keys with the game while you click a window.
*
* Dear ImGui says it wants the keyboard (io.WantCaptureKeyboard) whenever any widget is held down, not only a
* text box. Ashita then keeps the keyboard from the game, so clicking a tab while running with W held made
* the game see W let go: the character slowed to a stop until the button came up. After every frame's
* windows are drawn, the flag is cleared again unless a text box is being typed in (WantTextInput), which
* is the only time the keyboard should leave the game.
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
    if debug.on and want ~= M.was then
        debug.log('keypass: ImGui wants the keyboard: %s (typing: %s)%s', tostring(want), tostring(typing),
            (want and not typing) and ' - given back to the game' or '');
    end
    M.was = want;
    if want and not typing then
        pcall(function () io.WantCaptureKeyboard = false; end);
    end
end

return M;
