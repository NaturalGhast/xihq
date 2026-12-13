--[[
* XIHQ - what a right-click on something in the world does (ui.rclick_mode): 'interact' acts at once (attack,
* talk, open), 'menu' opens XIHQ's menu for it; Shift+right-click does the other (modules/ui/interact.rightMode).
* Asked once per character in a small prompt (modules/ui/windows/rclickask), through the load prompts' queue
* (modules/ui/prompts); changed in Settings, Party & Targeting. Closed without an answer (X, Esc): Interact.
--]]

local M = {};

M.TITLE = 'Right-click';
M.QUESTION = 'Right-click behavior:';
M.CHOICES = { { 'interact', 'Interact' }, { 'menu', 'Menu' } };
M.WHAT = "Interact: right-clicking something acts at once (attack, talk, open). Menu: it shows that thing's options first (Attack, Magic, Check, Trade, wiki). Shift+right-click does the other. Settings > Party & Targeting can change it.";

-- seams (set by XIHQ)
M.settings = function () return nil; end   -- the ui settings in use
M.save = function () end

M.asking = nil;   -- { } while the prompt is up

---The setting's value: 'interact' or 'menu'. u: ui settings.
function M.mode(u)
    return (type(u) == 'table' and rawget(u, 'rclick_mode') == 'menu') and 'menu' or 'interact';
end

---Each frame: asks once, when free to (prompts.ready('rclick')).
function M.tick(free)
    if M.asking or not free then return; end
    local u = M.settings();
    if type(u) ~= 'table' or rawget(u, 'rclick_asked') == true then return; end
    M.asking = {};
end

---The answer: 'interact' or 'menu' (anything else, or closed: left as it is).
function M.answer(mode)
    local u = M.settings();
    M.asking = nil;
    if type(u) ~= 'table' then return; end
    if mode == 'interact' or mode == 'menu' then u.rclick_mode = mode; end
    u.rclick_asked = true;
    pcall(M.save);
end

---Another character's settings: asked there if never answered.
function M.reset() M.asking = nil; end

return M;
