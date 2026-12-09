--[[
* XIHQ - all of XIHQ's drawing hidden and back (Ctrl+Z by default, Keys & Mouse "Hide XIHQ (screenshots)";
* /xihq hide). Its windows, HUD, chat, balloons, markers and pad hints aren't drawn; the game plays on (its
* keys, the hotbar keys, the camera, targeting). Not saved: a reload shows everything.
*
* While hidden nothing invisible takes input: XIHQ's windows aren't drawn (ui.shown() is false, as in the game's
* own screenshot mode), so ImGui gives them no clicks or keys. It shows again by itself when XIHQ is needed:
*   - a key or command that opens a XIHQ window, the settings, or the chat;
*   - Esc (once the game's own pieces have had theirs);
*   - any button of the pad's that XIHQ would act on (that press only shows; sticks still move);
*   - the game asking something XIHQ's box answers (a choice, a number, a K.O.).
* For a few seconds after hiding, a line says how to get it back (the chat is hidden too).
--]]

local M = { hidden = false, at = nil, HINT = 3 };

M.clock = os.clock;
M.say = function (msg) print('[XIHQ] ' .. msg); end
M.keyName = function () return 'Ctrl+Z'; end

---Hides (true) or shows (false). Returns whether it changed.
function M.set(on, quiet)
    on = on == true;
    if on == M.hidden then return false; end
    M.hidden = on;
    M.at = on and M.clock() or nil;
    if not quiet then
        M.say(on and ('XI:HQ UI hidden (%s to show)'):format(M.keyName()) or 'XI:HQ UI shown.');
    end
    return true;
end
function M.toggle() return M.set(not M.hidden); end
---Shows it again if hidden (for anything that needs XIHQ). Returns whether it was hidden.
function M.show() return M.set(false); end

---The hint's strength now (0: not drawn): 1 for its first seconds, fading over the last.
function M.hint()
    if not M.hidden or not M.at then return 0; end
    local t = M.clock() - M.at;
    if t >= M.HINT then return 0; end
    return math.min(1, (M.HINT - t) / 0.5);
end

---Each frame: shown again when something needs XIHQ's windows. needs: the reason, or nil.
function M.tick(needs)
    if M.hidden and needs then M.set(false); return true; end
    return false;
end

---Draws the hint (top centre, the foreground: over the world, takes no input).
function M.drawHint()
    local a = M.hint();
    if a <= 0 then return; end
    local imgui = require('imgui');
    local io = imgui.GetIO();
    if not (io and io.DisplaySize and io.DisplaySize.x > 0) then return; end
    local text = ('XI:HQ UI hidden (%s to show)'):format(M.keyName());
    local w, h = imgui.CalcTextSize(text);
    if type(w) == 'table' then w, h = w.x or w[1], w.y or w[2]; end
    w, h = w or 200, h or 16;
    local x, y = (io.DisplaySize.x - w) / 2, io.DisplaySize.y * 0.12;
    local dl = imgui.GetForegroundDrawList();
    local pad = 8;
    dl:AddRectFilled({ x - pad, y - pad / 2 }, { x + w + pad, y + h + pad / 2 },
        imgui.GetColorU32({ 0, 0, 0, 0.6 * a }), 4);
    dl:AddText({ x, y }, imgui.GetColorU32({ 1, 1, 1, a }), text);
end

return M;
