--[[
* XIHQ - who speaks in a style of their own: the gods, avatars and primals ('ethereal': FFXIV's rough-edged
* box), voices heard but not seen ('voice': its dark pill, as its telepathy) and constructs and automatons
* ('mechanical': its navy box, as its machines speak). Chosen by who speaks, in this order (M.of):
*   1. the speaker as XIHQ finds it: a player never; your own pet by your job (a puppetmaster's
*      automaton: mechanical; a summoner's avatar: ethereal);
*   2. the name: M.NAMES (by hand, each a name on the server's NPC or monster lists), then
*      lib/speakernames.lua (made by tools/gen_speakers.py from the server's data: each monster's family,
*      and the NPCs drawn as those monsters), then M.PATTERNS;
*   3. none: the line's own rules (modules/ui/balloon.lua: shout, thought, say) choose.
* Beastmen and other monsters keep the enemy box; narration (no speaker) its dark one.
--]]

local M = {};

M.SMN, M.PUP = 15, 18;   -- job ids

local okGen, gen = pcall(require, 'lib.speakernames');
M.GEN = okGen and type(gen) == 'table' and gen or {};

-- By hand, lower case; ahead of the generated list (Alexander: an avatar to the server, an automaton in lore).
M.NAMES = {
    -- the goddess, the twilight god, the Zilart's guardian, the wyrms, avatars the server lists elsewhere
    ['altana'] = 'ethereal', ['promathia'] = 'ethereal', ["selh'teus"] = 'ethereal', ['selhteus'] = 'ethereal',
    ['bahamut'] = 'ethereal', ['shinryu'] = 'ethereal', ['kirin'] = 'ethereal', ['phoenix'] = 'ethereal',
    ['atomos'] = 'ethereal', ['diabolos'] = 'ethereal', ['odin'] = 'ethereal', ['siren'] = 'ethereal',
    ['foreboding presence'] = 'voice', ['???'] = 'voice',
    -- automatons
    ['alexander'] = 'mechanical', ['ovjang'] = 'mechanical', ['mnejing'] = 'mechanical',
    ['automaton'] = 'mechanical',
};

-- Text found in a name (plain): any "Voice" ("Mysterious Voice") is heard, not seen.
M.PATTERNS = {
    { 'voice', 'voice' },
};

function M.norm(name)
    if type(name) ~= 'string' then return ''; end
    return (name:lower():gsub('^%s+', ''):gsub('%s+$', ''));
end

---The style a speaker speaks in, or nil (the line's own rules then).
---info: { name, kind ('player', 'pet', 'npc', 'mob', 'trust'), mine (your own pet), job (your main job) }.
function M.of(info)
    if type(info) ~= 'table' or info.kind == 'player' then return nil; end
    if info.kind == 'pet' and info.mine then
        if info.job == M.PUP then return 'mechanical'; end
        if info.job == M.SMN then return 'ethereal'; end
    end
    local n = M.norm(info.name);
    if n == '' then return nil; end
    local st = M.NAMES[n] or M.GEN[n];
    if st then return st; end
    for _, p in ipairs(M.PATTERNS) do
        if n:find(p[1], 1, true) then return p[2]; end
    end
    return nil;
end

return M;
