--[[
* xifui - classic mode: all of xifui off (Ctrl+Shift+X, /xifui off), so the game looks and controls exactly as
* it does without xifui, and back on with each part as it was.
*
* Two kinds of thing go off:
*   - the parts with an 'enabled' setting (chat window, mouselook camera, key remapping, xifui's windows and
*     targeting): set off, and what each was is kept in classic_was to turn back on;
*   - what has no setting of its own and is on whenever xifui is (M.apply): Space jump (a jump in the air is
*     put down, its emote's motions given back to the game), the game's view of the mouse buttons (releases
*     xifui gives it, the activation click it keeps back), keys kept held over xifui's windows, and anything
*     waiting to be done for the game (key taps, talking or attacking a moment after a click).
* Only the on/off key itself stays xifui's (an "always" bind: modules/keys).
--]]

local M = {};

M.PARTS = { 'chat', 'camera', 'keys', 'ui' };

---Whether xifui is off (classic mode) in these settings.
function M.isOff(s) return rawget(s, 'classic') == true; end

---Turns the parts off, remembering each, or back to what each was. False when it was so already.
function M.switch(s, off)
    off = off == true;
    if off == M.isOff(s) then return false; end
    if off then
        local was = {};
        if T then was = T(was); end
        for _, k in ipairs(M.PARTS) do was[k] = s[k].enabled ~= false; s[k].enabled = false; end
        s.classic_was = was;
    else
        local was = rawget(s, 'classic_was') or {};
        for _, k in ipairs(M.PARTS) do s[k].enabled = rawget(was, k) ~= false; end
    end
    s.classic = off;
    return true;
end

---Puts classic mode into effect on what has no 'enabled' of its own. d: the modules (jump, buttons, keypass,
---keys, chat, interact, targeting); any missing is skipped.
function M.apply(s, d)
    local on = not M.isOff(s);
    if d.jump then pcall(d.jump.setOn, on); end
    if d.buttons then pcall(d.buttons.setOn, on); end
    if d.keypass then d.keypass.on = on; end
    if on then return; end
    if d.keys then pcall(d.keys.clearTaps); end
    if d.chat then pcall(d.chat.standDown); end
    if d.interact then pcall(d.interact.cancel); end
    if d.targeting then pcall(d.targeting.reset); end
end

return M;
