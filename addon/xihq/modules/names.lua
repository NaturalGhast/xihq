--[[
* XIHQ - names over heads: yours hidden always, in cutscenes, or never; everyone else's (NPCs, players,
* pets) hidden in cutscenes.
*
* The game's own mechanism, as Ashita's noname add-on uses it: an entity's render flags 2, bit 0x08, keeps
* its name from being drawn. Your own character's update clears that bit each time ("and ecx, 0xFFFFFFF7;
* mov [eax+0x128], ecx", found by its signature); while your name is hidden that one byte is 0xFF instead
* (the and keeps every bit), checked to be 0xF7 before it's changed. Others' bits are set each frame of a
* cutscene; only the bits XIHQ set are cleared after, and the byte goes back to 0xF7 when your name shows,
* in classic mode and on unload.
*
* A cutscene: an event with the interface hidden or the game's camera well away from you (modules/camera).
--]]

local debug = require('lib.debug');

local M = {
    S = nil,             -- the settings (ui): own_name ('always' | 'cutscenes' | 'never'), cutscene_names (false: hidden)
    patched = false,     -- the update's byte is 0xFF
    ownSet = nil,        -- your index while XIHQ holds your bit
    set = {},            -- [index] = true: others whose bit XIHQ set
};

-- and ecx,-9; mov [eax+0x128],ecx; xor eax,eax; mov ax,[esi+8]. The and's byte (+2) is left out: an earlier load
-- that never unloaded leaves it 0xFF, and it is found and put back all the same (review M4).
M.SIG = '83E1??89882801000033C0668B4608';
M.AT, M.WAS, M.KEEP = 0x02, 0xF7, 0xFF;     -- the and's byte: as the game has it, and keeping every bit
M.HIDE = 0x08;                               -- render flags 2: no name
M.COUNT = 0x900;                             -- entity slots
M.OWN = { always = true, cutscenes = true, never = true };

-- Seams (the game, for tests).
M.find = function () return ashita.memory.find(0, 0, M.SIG, 0, 0); end
M.read8 = function (a) return ashita.memory.read_uint8(a); end
M.write8 = function (a, v) ashita.memory.write_uint8(a, v); end
M.ent = function () return AshitaCore:GetMemoryManager():GetEntity(); end
M.me = function () return AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0); end
M.on = function () return false; end          -- set by XIHQ: XIHQ on (not classic mode), in the world
M.patchesAllowed = function () return require('lib.safemode').patchesAllowed(); end   -- /xihq patches off: none
M.cutscene = function () return false; end    -- set by XIHQ: a cutscene runs (modules/camera)

local function own()
    local v = M.S and rawget(M.S, 'own_name');
    return M.OWN[v] and v or 'always';
end

---The update's byte: 0xFF (keep the bit) or back to 0xF7. False when the code isn't as worked out.
function M.patch(on)
    if M.at == nil then M.locate(); end
    if on == M.patched then return true; end
    if on then   -- safe mode (/xihq patches off): the game's code left as it is (review M5)
        local okA, allowed = pcall(M.patchesAllowed);
        if not okA or allowed ~= true then return false; end
    end
    if not M.at then return false; end
    local want, from = on and M.KEEP or M.WAS, on and M.WAS or M.KEEP;
    local ok, b = pcall(M.read8, M.at + M.AT);
    if not ok or b ~= from then
        debug.log('names: the player update\'s byte is %s, not %02X: left alone', tostring(b), from);
        M.at = false;
        return false;
    end
    M.write8(M.at + M.AT, want);
    M.patched = on;
    return true;
end

---Finds the update's byte, once. Left 0xFF by an earlier load: taken as patched, so it is put back when your name
---shows.
function M.locate()
    if M.at ~= nil then return M.at; end
    local ok, p = pcall(M.find);
    M.at = (ok and p and p ~= 0) and p or false;
    if not M.at then debug.log('names: the player update not found: your name stays the game\'s'); return false; end
    local okB, b = pcall(M.read8, M.at + M.AT);
    if okB and b == M.KEEP then
        M.patched = true;
        debug.log('names: the player update left changed by an earlier load: taken over');
    end
    return M.at;
end

local function setBit(e, i, on)
    local f = e:GetRenderFlags2(i) or 0;
    local has = bit.band(f, M.HIDE) ~= 0;
    if on and not has then e:SetRenderFlags2(i, bit.bor(f, M.HIDE)); return true; end
    if not on and has then e:SetRenderFlags2(i, bit.band(f, bit.bnot(M.HIDE))); end
    return false;
end

---Everything as the game has it: your bit, others' bits XIHQ set, the update's byte.
function M.restore()
    local okE, e = pcall(M.ent);
    if okE and e then
        if M.ownSet then pcall(setBit, e, M.ownSet, false); end
        for i in pairs(M.set) do pcall(setBit, e, i, false); end
    end
    M.ownSet, M.set = nil, {};
    pcall(M.patch, false);
end

---Each frame.
function M.tick()
    local okOn, on = pcall(M.on);
    if not (okOn and on) then
        if M.ownSet or next(M.set) or M.patched then M.restore(); end
        return;
    end
    if M.at == nil then M.locate(); end
    local e = M.ent();
    local me = M.me();
    local okC, cut = pcall(M.cutscene);
    cut = okC and cut == true;
    -- yours
    local o = own();
    local hideOwn = me and me ~= 0 and (o == 'never' or (o == 'cutscenes' and cut));
    if hideOwn and M.patch(true) then
        if M.ownSet and M.ownSet ~= me then setBit(e, M.ownSet, false); end
        setBit(e, me, true);
        M.ownSet = me;
    elseif M.ownSet or M.patched then
        if M.ownSet then setBit(e, M.ownSet, false); end
        M.ownSet = nil;
        M.patch(false);
    end
    -- everyone else's, in cutscenes
    local hideOthers = cut and M.S ~= nil and rawget(M.S, 'cutscene_names') == false;
    if hideOthers then
        for i = 0, M.COUNT - 1 do
            if i ~= me and (e:GetRenderFlags0(i) or 0) ~= 0 then
                if setBit(e, i, true) then M.set[i] = true; end
            end
        end
    elseif next(M.set) then
        for i in pairs(M.set) do pcall(setBit, e, i, false); end
        M.set = {};
    end
end

return M;
