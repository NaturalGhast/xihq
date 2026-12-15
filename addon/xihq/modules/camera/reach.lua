--[[
* XIHQ - lets the game's camera sit as far out as XIHQ's zoom.
*
* The game eases its camera in, a little every frame, whenever it is farther from the character than the
* game's own farthest zoom (6 yalms). With mouselook zoomed out past that, the camera was pulled in each
* frame, which looked like a wall: it stepped in, eased back out, and stepped in again. This re-points
* every read of that 6.0 in the camera code at a float of XIHQ's own, set just past XIHQ's farthest zoom.
*
* Sites from XICamera (Hokuten85, BSD licence), whose rules are kept: all the readers change together or
* none do; a site is patched only while it holds what was found; one that another tool already points
* somewhere is left alone (and counts as done if its value already reaches far enough); on unload a site
* is put back only while it still holds XIHQ's slot. The slot is never freed, in case another tool saved it.
* XICamera's licence: THIRD-PARTY-NOTICES.md.
--]]

local debug = require('lib.debug');
local safemode = require('lib.safemode');

local M = { sites = {}, slot = nil, installed = false, value = nil, why = nil };

local STOCK = 6.0;
local SITES = {
    { name = 'orbit A',       sig = 'D905????????D8F1D84C2410D95C2410DDD88B16',     off = 0x02, head = 0x05D9 },
    { name = 'orbit B',       sig = 'D905????????D8F1D84C2410D95C2410DDD88B06',     off = 0x02, head = 0x05D9 },
    { name = 'zoom C',        sig = '743CE8????????D95C2410E8????????D80D????????', off = 0x12, head = 0x0DD8 },
    { name = 'zoom D',        sig = '7440E8????????D95C2410E8????????D80D????????', off = 0x12, head = 0x0DD8 },
    { name = 'zoom E',        sig = '7E3FE8????????D95C2410E8????????D80D????????', off = 0x12, head = 0x0DD8 },
    { name = 'zoom F',        sig = '7D54E8????????D95C2410E8????????D80D????????', off = 0x12, head = 0x0DD8 },
    { name = 'eye follow G',  sig = 'EB24D9442410D81D????????',                     off = 0x08, head = 0x1DD8 },
    { name = 'eye follow H',  sig = 'D9442410D825????????51D80D',                   off = 0x06, head = 0x25D8 },
};

---@param far number the farthest the camera should be able to sit
function M.install(far)
    local mem = ashita.memory;
    if M.installed then M.set(far); return true; end
    if not safemode.patchesAllowed() then M.why = 'patches off'; return false; end
    local found, why = {}, nil;
    for _, spec in ipairs(SITES) do
        local match = mem.find('FFXiMain.dll', 0, spec.sig, 0, 0);
        if not match or match == 0 then why = spec.name .. ': not found on this client'; break; end
        local at = match + spec.off;
        if mem.read_uint16(at - 2) ~= spec.head then why = spec.name .. ': another tool replaced the instruction'; break; end
        local orig = mem.read_uint32(at);
        local site = { name = spec.name, at = at, orig = orig };
        if M.slot and orig == M.slot then
            site.state = 'patched';
        else
            local v = orig >= 0x10000 and mem.read_float(orig) or nil;
            if v and math.abs(v - STOCK) < 1e-4 then
                site.state = 'stock';
            elseif v and v >= far then
                site.state = ('another tool, %.1f'):format(v);   -- already far enough: leave it
            else
                why = ('%s: another tool holds it at %s'):format(spec.name, v and ('%.1f'):format(v) or '?');
                break;
            end
        end
        found[#found + 1] = site;
    end
    if why then
        M.why = why;
        debug.log('camera reach: left alone (%s); the game will pull the camera in past its own farthest zoom', why);
        safemode.mismatch('Camera zoom past 6 yalms', why);
        return false;
    end
    if not M.slot then
        M.slot = mem.alloc(4);
        if not M.slot or M.slot == 0 then M.slot = nil; M.why = 'no memory'; return false; end
    end
    M.value = far;
    mem.write_float(M.slot, far);
    for _, site in ipairs(found) do
        if site.state == 'stock' and mem.read_uint32(site.at) == site.orig then
            mem.write_uint32(site.at, M.slot);
            site.state = mem.read_uint32(site.at) == M.slot and 'patched' or 'the write did not take';
        end
        debug.log('camera reach: %s at 0x%X: %s', site.name, site.at, site.state);
        safemode.patched(('camera reach: %s: %s'):format(site.name, site.state));
    end
    M.sites, M.installed, M.why = found, true, nil;
    return true;
end

---Moves the limit when the farthest zoom setting changes.
function M.set(far)
    if M.slot and M.installed and far ~= M.value then
        M.value = far;
        ashita.memory.write_float(M.slot, far);
    end
end

---Puts the patch back as it should be if something changed it under XIHQ: the limit (a server logout and relogin
---left the game easing the camera in to the head, ~2.4% of the distance a frame, until XIHQ was reloaded;
---a limit read as 0 does exactly that) or a reader no longer at the slot while it holds the stock address.
---Returns what it mended (for the log), nil when all was as it should be.
function M.check()
    if not M.installed or not M.slot then return nil; end
    local mem = ashita.memory;
    local fixed;
    local v = mem.read_float(M.slot);
    if not v or v ~= v or math.abs(v - (M.value or 0)) > 1e-3 then
        mem.write_float(M.slot, M.value);
        fixed = ('the limit read %s, not %.1f'):format(v and ('%.2f'):format(v) or '?', M.value or 0);
    end
    for _, site in ipairs(M.sites) do
        if site.state == 'patched' then
            local now = mem.read_uint32(site.at);
            if now ~= M.slot and now == site.orig then
                mem.write_uint32(site.at, M.slot);
                fixed = (fixed and (fixed .. '; ') or '') .. site.name .. ' was stock again';
            end
        end
    end
    if fixed then debug.log('camera reach: %s: mended', fixed); end
    return fixed;
end

---/xihq camreach (tests): the limit written under XIHQ, as the relogin left it; check() should mend it.
function M.poke(v)
    if not M.installed or not M.slot or not tonumber(v) then return false; end
    ashita.memory.write_float(M.slot, tonumber(v));
    return true;
end

function M.status()
    if not M.installed then return { 'camera reach: not installed' .. (M.why and (' (' .. M.why .. ')') or '') }; end
    local out = {};
    for _, site in ipairs(M.sites) do
        out[#out + 1] = ('camera reach %s at 0x%X: %s (limit %.1f)'):format(site.name, site.at, site.state, M.value or 0);
    end
    return out;
end

---Puts the sites back. offThread (an unload on Ashita's thread, while the game draws): the code is left pointing at
---XIHQ's slot and the slot set to the game's own 6.0 instead (one aligned write; operands rewritten there could be
---run half-written, review H1). The next load reads that slot as stock and takes the sites over.
function M.remove(offThread)
    if not M.installed then return; end
    if offThread and M.slot then
        ashita.memory.write_float(M.slot, STOCK);
        M.value = nil;
        M.sites, M.installed = {}, false;
        return;
    end
    for _, site in ipairs(M.sites) do
        if site.state == 'patched' and ashita.memory.read_uint32(site.at) == M.slot then
            ashita.memory.write_uint32(site.at, site.orig);
        end
    end
    M.sites, M.installed = {}, false;
end

return M;
