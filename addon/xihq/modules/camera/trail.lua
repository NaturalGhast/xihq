--[[
* XIHQ - keeps the game's camera from easing back along its trail (camnative).
*
* The game's camera code (FFXiMain, read 2026-12-14) keeps a trail of the last places the camera stood with a clear
* line to the character: up to four, in the camera object, with their count in a byte. Each frame it casts a ray to
* the camera. Clear, it adds the camera's place to the trail. Blocked, with fewer than four on the trail, it puts the
* camera at the wall at once; with four, it switches to easing the camera back toward the trail 5% a tick instead,
* frame after frame. Those were XIHQ's "ease" and "step" pulls: the camera crept to the head in tunnels, and standing
* still, held out by XIHQ, the game pulled it in every frame and the view shook. With the count held at 0 the game
* always answers a wall the first way: in one frame, at the wall.
*
* The count's place is read from the two instructions that test it (cmp byte ptr [edi+off], 4), found by their
* bytes; both must agree, or nothing is written. Only the camera object's own byte is written, never code.
--]]

local debug = require('lib.debug');

local M = { off = nil, why = nil, searched = false };

-- cmp byte ptr [edi+off],4 ; jge +0x12 ; mov byte ptr [edi+off],0  (no trail: easing off)
local SIG_RESET = '80BF????????047D12C687????????00';
-- cmp byte ptr [edi+off],4 ; jl +0x19 ; mov dword ptr [mode],1      (a wall with a full trail: easing on)
local SIG_EASE  = '80BF????????047C19C705????????01000000';

---The count's offset in the camera object, or nil when this client's code differs.
function M.find()
    if M.searched then return M.off; end
    M.searched = true;
    local mem = ashita.memory;
    local a = mem.find('FFXiMain.dll', 0, SIG_RESET, 0, 0);
    local b = mem.find('FFXiMain.dll', 0, SIG_EASE, 0, 0);
    if not a or a == 0 or not b or b == 0 then
        M.why = 'the camera trail code not found on this client';
    else
        local offA, offA2, offB = mem.read_uint32(a + 2), mem.read_uint32(a + 11), mem.read_uint32(b + 2);
        if offA == offA2 and offA == offB and offA > 0x44 and offA < 0x400 then
            M.off = offA;
        else
            M.why = ('the camera trail code reads differently (%X %X %X)'):format(offA or 0, offA2 or 0, offB or 0);
        end
    end
    debug.log('camera trail: %s', M.off and ('count at +0x%X'):format(M.off) or M.why);
    return M.off;
end

---Empties the trail's count in the camera object at addr (each frame, before the game's camera code runs).
function M.clear(addr)
    local off = M.find();
    if not off or not addr or addr == 0 then return false; end
    local mem = ashita.memory;
    if mem.read_uint8(addr + off) ~= 0 then mem.write_uint8(addr + off, 0); end
    return true;
end

return M;
