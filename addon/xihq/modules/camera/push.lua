--[[
* XIHQ - lets the game's camera collision act in full.
*
* The game keeps its camera out of walls with a "proximity push" that moves the camera only an eighth of
* the way out each frame. XIHQ sets the camera every frame, so only that eighth ever showed and the camera
* went through buildings. This re-points the two sideways push factors (0.125) at a 1.0 of XIHQ's own, so
* the game pushes the camera fully out in one frame. The upward push is left alone: XIHQ keeps the camera
* above the ground itself.
*
* Found and documented by XICamera (Hokuten85, BSD licence), whose rules are kept: a site is patched only
* while it holds what was found, left alone if another tool owns it (or already made it 1.0), and put back
* on unload only while it still holds XIHQ's slot. The slot is never freed, in case another tool saved it.
* XICamera's licence: THIRD-PARTY-NOTICES.md.
--]]

local debug = require('lib.debug');
local safemode = require('lib.safemode');

local M = { sites = {}, slot = nil, installed = false };

local SIG = '8D54242C8D44242CD8C9525550';
local SITES = {
    { name = 'push x', off = 0x0F },
    { name = 'push z', off = 0x1F },
};
local HEAD = 0x0DD8;   -- 'D8 0D' (fmul dword ptr [address]) read as a little-endian u16

function M.install()
    if M.installed then return true; end
    if not safemode.patchesAllowed() then return false; end
    local mem = ashita.memory;
    local match = mem.find('FFXiMain.dll', 0, SIG, 0, 0);
    if not match or match == 0 then
        debug.log('collision: push code not found on this client');
        safemode.mismatch('Camera collision', 'this game build differs');
        return false;
    end
    if not M.slot then
        M.slot = mem.alloc(4);
        if not M.slot or M.slot == 0 then M.slot = nil; debug.log('collision: no memory for the push factor'); return false; end
        mem.write_float(M.slot, 1.0);
    end
    M.sites = {};
    for _, spec in ipairs(SITES) do
        local at = match + spec.off;
        local site = { name = spec.name, at = at };
        if mem.read_uint16(at - 2) ~= HEAD then
            site.state = 'not the expected instruction (another tool?)';
            safemode.mismatch('Camera collision', 'this game build differs, or another tool changed it');
        else
            local orig = mem.read_uint32(at);
            site.orig = orig;
            if orig == M.slot then
                site.state = 'patched';
            elseif math.abs(mem.read_float(orig) - 1.0) < 1e-6 then
                site.state = 'already 1.0 (another tool)';
            else
                mem.write_uint32(at, M.slot);
                site.state = mem.read_uint32(at) == M.slot and 'patched' or 'the write did not take';
            end
        end
        debug.log('collision: %s at 0x%X: %s', site.name, at, site.state);
        safemode.patched(('collision: %s: %s'):format(site.name, site.state));
        M.sites[#M.sites + 1] = site;
    end
    M.installed = true;
    return true;
end

---Puts the factor (1.0) and the readers back if something changed them under XIHQ (see reach.check).
---Returns what it mended, nil when all was as it should be.
function M.check()
    if not M.installed or not M.slot then return nil; end
    local mem = ashita.memory;
    local fixed;
    local v = mem.read_float(M.slot);
    if not v or math.abs(v - 1.0) > 1e-6 then
        mem.write_float(M.slot, 1.0);
        fixed = ('the factor read %s'):format(v and ('%.3f'):format(v) or '?');
    end
    for _, site in ipairs(M.sites) do
        if site.state == 'patched' and site.orig and mem.read_uint32(site.at) == site.orig then
            mem.write_uint32(site.at, M.slot);
            fixed = (fixed and (fixed .. '; ') or '') .. site.name .. ' was stock again';
        end
    end
    if fixed then debug.log('collision: %s: mended', fixed); end
    return fixed;
end

---For /xihq debug: what the patch did.
function M.status()
    if not M.installed then return { 'collision push: not installed' }; end
    local out = {};
    for _, site in ipairs(M.sites) do
        out[#out + 1] = ('collision push %s at 0x%X: %s (now 0x%X, factor %.3f)'):format(site.name, site.at, site.state,
            ashita.memory.read_uint32(site.at), ashita.memory.read_float(ashita.memory.read_uint32(site.at)));
    end
    return out;
end

---Puts the sites back. offThread (an unload on Ashita's thread, while the game draws): the code is left pointing at
---XIHQ's slot and the slot set to the game's own factor instead (one aligned write, never seen half done; an
---instruction's operand rewritten there could be, review H1). The next load finds it as the game's and takes it.
function M.remove(offThread)
    if not M.installed then return; end
    for _, site in ipairs(M.sites) do
        if site.state == 'patched' and ashita.memory.read_uint32(site.at) == M.slot then
            if offThread then
                if site.orig ~= M.slot then ashita.memory.write_float(M.slot, ashita.memory.read_float(site.orig)); end
            else
                ashita.memory.write_uint32(site.at, site.orig);
            end
        end
    end
    M.sites, M.installed = {}, false;
end

return M;
