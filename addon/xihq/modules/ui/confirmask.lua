--[[
* XIHQ - "Use Confirm keybind" (ui.confirm_target, off by default): Confirm (Enter unless rebound in the keys)
* interacts with the target as the game's Enter does: talks to an NPC, opens a door, examines a ???, attacks an
* enemy (modules/ui/interact.confirm). Asked once, on the first load that has it (an update or a new install),
* in a small prompt (modules/ui/windows/confirmask); the answer is kept per character and can be changed in
* the settings (Party & Targeting).
*
* Enter stays the chat's while the chat line is open, and with nothing targeted it opens chat as before.
--]]

local M = {};

M.TITLE = 'Confirm Key';
M.YES, M.NO = 'Yes', 'No';
M.WHAT = 'Talk, open, examine, attack. Settings > Party & Targeting can change it.';

local ENTER = { [0x1C] = true, [0x9C] = true };   -- Enter, the number pad's Enter (DirectInput)

-- seams (set by XIHQ)
M.settings = function () return nil; end   -- the ui settings in use
M.save = function () end
M.rebuild = function () end                -- the keys' binds again (Confirm becomes XIHQ's or the game's)
M.keyName = function () return 'Enter'; end

M.asking = nil;   -- { } while the prompt is up
M.SETTLE = 3;     -- seconds free (in the world, a character's settings) before it asks: never at logout or a zone
M.now = function () return os.clock(); end
M.freeSince = nil;
M.off = false;    -- unloading: never asks again

---The question, with the Confirm key's name.
function M.question()
    local ok, n = pcall(M.keyName);
    return ('Use %s to interact with your target?'):format((ok and n and n ~= '') and n or 'Enter');
end

---Whether an Enter with a target is Confirm's (not chat's): the setting on and Confirm on Enter. u: ui settings;
---key: the key Confirm is on (keys.keyFor).
function M.onEnter(u, key)
    return type(u) == 'table' and rawget(u, 'confirm_target') == true and ENTER[tonumber(key) or 0] == true;
end

---Each frame: asks once, when free to (in the world with a character's settings, not zoning, XIHQ's windows on,
---no prompt before it up) and has been for M.SETTLE seconds. No longer free (logging out, a zone, the settings
---switched): an unanswered prompt goes away, to be asked another time.
function M.tick(free)
    if M.off or not free then
        if M.asking then M.asking = nil; end
        M.freeSince = nil;
        return;
    end
    if M.asking then return; end
    local u = M.settings();
    if type(u) ~= 'table' or rawget(u, 'confirm_asked') == true then M.freeSince = nil; return; end
    local t = M.now();
    if M.freeSince == nil then M.freeSince = t; return; end
    if t - M.freeSince < M.SETTLE then return; end
    M.asking = {};
end

---The answer (yes: on). Closed without one (X, Esc): no.
function M.answer(yes)
    local u = M.settings();
    M.asking = nil;
    if type(u) ~= 'table' then return; end
    u.confirm_target = yes == true;
    u.confirm_asked = true;
    pcall(M.rebuild);
    pcall(M.save);
end

---Another character's settings: asked again there if never answered (once settled).
function M.reset() M.asking, M.freeSince = nil, nil; end

---Unloading: the prompt goes and never comes back this run.
function M.unload() M.asking, M.freeSince, M.off = nil, nil, true; end

return M;
