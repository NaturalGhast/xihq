--[[
* xifui - the lift of the game's /jump emote (motion only), so a jump can hold it in place.
*
* Found with /xifui jumptest bones and hop (2026-12-06): during /jump motion the model float at +0x7F0
* (the body's centre, about -0.91: 0.91 above the feet; up is smaller) rises 1.57 at about 0.36 s and is
* back by about 0.8 s. The character's position doesn't move: it is the animation's lift.
*
* The live value can't be used to hold the body down: once the position moves, it moves with it a few
* frames late, and the hop rang on (+-0.2 to 0.4) long after the animation ended (in game). So CURVE is
* the lift recorded standing still, watched only, from the first frame the value moved past ONSET; played
* back from that frame (nothing is written until then, so that frame is the animation's own), LEAD
* seconds ahead, since the value read is a frame behind what is drawn (in game, held by the curve, the
* body stayed in place).
--]]

local M = {};

M.OFF = 0x7F0       -- the model float that rises with the hop
M.ONSET = -0.02     -- that far up from where it was: the animation has started
M.LEAD = 0.02       -- seconds the curve is played ahead

M.CURVE = {
    { 0.000, -0.042 }, { 0.037, -0.103 }, { 0.059, -0.259 }, { 0.096, -0.359 }, { 0.119, -0.471 },
    { 0.142, -0.598 }, { 0.164, -0.743 }, { 0.185, -0.901 }, { 0.210, -1.076 }, { 0.231, -1.274 },
    { 0.252, -1.400 }, { 0.273, -1.450 }, { 0.297, -1.502 }, { 0.320, -1.535 }, { 0.343, -1.567 },
    { 0.364, -1.571 }, { 0.402, -1.561 }, { 0.423, -1.553 }, { 0.445, -1.525 }, { 0.466, -1.462 },
    { 0.487, -1.340 }, { 0.532, -1.189 }, { 0.557, -1.039 }, { 0.578, -0.886 }, { 0.601, -0.629 },
    { 0.624, -0.218 }, { 0.647, -0.059 }, { 0.685,  0.041 }, { 0.706,  0.015 }, { 0.750, -0.011 },
    { 0.794,  0.000 },
};
M.END = M.CURVE[#M.CURVE][1];

---The recorded lift (up is smaller) s seconds after the onset frame: 0 before it and after the end.
function M.lift(s)
    local c = M.CURVE;
    if s < 0 or s >= M.END then return 0; end
    for i = 2, #c do
        if s < c[i][1] then
            local a, b = c[i - 1], c[i];
            return a[2] + (b[2] - a[2]) * (s - a[1]) / (b[1] - a[1]);
        end
    end
    return 0;
end

return M;
