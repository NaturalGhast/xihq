--[[
* XIHQ - the one-time question about Tab's filters (modules/ui/windows/tabask): what Tab and the second filter's
* key (Ctrl+Tab; the pad's D-pad and LB + D-pad) go through, and whether an empty filter uses everything. Shown
* with what's set now; OK keeps what's ticked, Settings... keeps it and opens Party & Targeting. Closed (X, Esc,
* B): left as it was. Asked once per character (settings ui.tab_asked), so once after updating too, through
* the load prompts' guard and queue (modules/ui/prompts).
--]]

local kinds = require('modules.targeting.kinds');

local M = {};

M.TITLE = 'Tab targeting';
M.FALLBACK = 'Nothing in filter: use everything';
M.OK, M.SETTINGS = 'OK', 'Settings...';
-- The kinds in the order shown (two columns).
M.ORDER = { 'mob', 'npc', 'player', 'party', 'pet', 'object' };
M.LABELS = { mob = 'Monsters', npc = 'NPCs', player = 'Players', party = 'Party', pet = 'Pets', object = 'Objects' };

-- seams (set by XIHQ)
M.settings = function () return nil; end        -- the ui settings (per character)
M.save = function () end
M.openSettings = function () end                -- Party & Targeting
M.keyNames = function () return 'Tab', 'Ctrl+Tab'; end   -- Tab's and the second filter's keys, as shown now

M.asking = nil;   -- { a = { [kind] = bool }, b = {...}, fallback = bool } while up: the choices, not saved yet

local function filterOf(u, which)
    local def = kinds.DEFAULTS[which];
    local f = {};
    for _, k in ipairs(kinds.KINDS) do
        local v = rawget(u, ('tab_%s_%s'):format(which, k));
        if v == nil then v = def[k]; end
        f[k] = v == true;
    end
    return f;
end

---Each frame: asks once, when free to (prompts.ready('tab')), with what's set now.
function M.tick(free)
    if M.asking or not free then return; end
    local u = M.settings();
    if type(u) ~= 'table' or rawget(u, 'tab_asked') == true then return; end
    M.asking = { a = filterOf(u, 'a'), b = filterOf(u, 'b'), fallback = rawget(u, 'tab_fallback') ~= false };
end

---OK (or Settings..., settings true): the choices saved, never asked again on this character.
function M.answer(settings)
    local a = M.asking;
    local u = M.settings();
    M.asking = nil;
    if type(u) ~= 'table' then return; end
    if a then
        for _, which in ipairs({ 'a', 'b' }) do
            for _, k in ipairs(kinds.KINDS) do u[('tab_%s_%s'):format(which, k)] = a[which][k] == true; end
        end
        u.tab_fallback = a.fallback ~= false;
    end
    u.tab_asked = true;
    pcall(M.save);
    if settings then pcall(M.openSettings); end
end

---Closed without OK (X, Esc, B): left as it was; not asked again.
function M.leave()
    local u = M.settings();
    M.asking = nil;
    if type(u) ~= 'table' then return; end
    u.tab_asked = true;
    pcall(M.save);
end

---Another character's settings: asked there if never answered.
function M.reset() M.asking = nil; end

return M;
