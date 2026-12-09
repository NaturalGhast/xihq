--[[
* XIHQ - "Gamepad detected": the first pad input with no input mode chosen asks once (modules/ui/windows/padask),
* through the load prompts' guard (modules/ui/prompts: settled in the world, never at logout or a zone). Enable
* with the box ticked: Auto-detect; unticked: Gamepad. Not now (or closed): Mouse & keyboard. Until it's answered
* the HUD stays the mouse's (modules/pad/init: inUse).
--]]

local M = {};

M.TITLE = 'Gamepad detected';
M.QUESTION = 'Use gamepad mode?';
M.AUTO = 'Switch automatically between gamepad and mouse';
M.YES, M.NO = 'Enable', 'Not now';
M.LATER = 'Input mode: Settings > Controller, or /xihq pad mode.';

-- seams (set by XIHQ)
M.pad = function () return require('modules.pad.init'); end
M.say = function () end

M.asking = nil;   -- { auto = true|false } while the prompt is up

---Each frame: asks once a pad has been used with no mode chosen, when free to (prompts.ready('pad')).
function M.tick(free)
    if M.asking or not free then return; end
    local p = M.pad();
    if not p or p.on ~= true or type(p.S) ~= 'table' or p.inputMode() ~= nil then return; end
    M.asking = { auto = true };
end

---The answer: yes (Enable) with the box: Auto-detect or Gamepad; no: Mouse & keyboard, and where to change it.
function M.answer(yes)
    local a = M.asking or { auto = true };
    M.asking = nil;
    local p = M.pad();
    if not p then return; end
    if yes then p.setInputMode(a.auto and 'auto' or 'pad');
    else
        p.setInputMode('mouse');
        pcall(M.say, M.LATER);
    end
end

---Another character's settings: asked there if never answered.
function M.reset() M.asking = nil; end

return M;
