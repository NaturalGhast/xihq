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

---Each frame: asks once, when free to: prompts.ready('confirm') (settled in the world with a character's settings,
---no prompt before it up; never at logout, a zone or an unload: modules/ui/prompts).
function M.tick(free)
    if M.asking or not free then return; end
    local u = M.settings();
    if type(u) ~= 'table' or rawget(u, 'confirm_asked') == true then return; end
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

---Confirm put on a key in Keybinds (not cleared): that is the choice, so it acts on the target from now on (as a
---Yes). True when that turned it on.
function M.bound(id, key)
    if id ~= 'confirm' or (tonumber(key) or 0) == 0 then return false; end
    local u = M.settings();
    if type(u) ~= 'table' or rawget(u, 'confirm_target') == true then return false; end
    M.answer(true);
    return true;
end

---Settings from before picking Confirm's key turned it on: a Confirm key set by you (keys.binds.confirm, which
---only picking it in Keybinds writes) with "Use Confirm keybind" off is taken as that choice. Once per settings
---(ui.confirm_migrated). s: all the settings. True when it turned it on (save them).
function M.migrate(s)
    if type(s) ~= 'table' then return false; end
    local u, k = rawget(s, 'ui'), rawget(s, 'keys');
    if type(u) ~= 'table' or type(k) ~= 'table' or rawget(u, 'confirm_migrated') == true then return false; end
    u.confirm_migrated = true;
    local b = rawget(k, 'binds');
    local key = type(b) == 'table' and tonumber(rawget(b, 'confirm')) or 0;
    if key == 0 or rawget(u, 'confirm_target') == true then return false; end
    u.confirm_target, u.confirm_asked = true, true;
    return true;
end

---What Keybinds says beside Confirm: whether it acts on your target.
function M.note()
    local u = M.settings();
    if type(u) == 'table' and rawget(u, 'confirm_target') == true then return 'acts on your target'; end
    return 'menus only (Party & Targeting)';
end

---Another character's settings: asked again there if never answered (once settled).
function M.reset() M.asking = nil; end

return M;
