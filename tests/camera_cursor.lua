-- Run with LuaJIT from the repository root. Exercise only the cursor code,
-- with a virtual monitor, clock and queued warp. No game or Windows calls.
local f = assert(io.open('addon/xihq/modules/camera/init.lua', 'r'))
local src = f:read('*a')
f:close()
local function section(first, after)
    local i = assert(src:find(first, 1, true))
    return src:sub(i, assert(src:find(after, i, true)) - 1)
end
local make = assert(loadstring([[
local t, x, y = 0, 0, 0
local debug = { log = function() end }
local M = { sys = { now = function() return t end } }
local W = { proven = true, fails = 0, method = 1 }
local L = { centre = {0,0}, last = {0,0}, reach = 360 }
local LOST = 3
local function tryAgain() end
local function cursorPos() return x, y end
local immediate = ...
local function warp()
    if immediate then x, y = 0, 0 end
    return 'sent'
end
]] .. section('local function dist2(', '\n--') ..
section('local SNAP_NEAR', '-- ---------------------------------------------------------------- look on / off') .. [[
return function(a,b)
    t, x, y = t + 1/60, a, b
    local dx, dy = motion()
    return dx, dy, L.absolute, L.warpFrom
end
]]))

for _,sign in ipairs({1,-1}) do
    local sample = make()
    local bad, latched = 0, false
    for i=1,10 do
        -- Accelerating swipe, relative to the centre. Warp at 366 and 467.
        for _,v in ipairs({{110,110},{231,121},{366,135},{230,230},{467,237}}) do
            local dx, _, absolute = sample(sign*v[1],0)
            if dx ~= sign*v[2] then bad = bad+1 end
            latched = latched or not not absolute
        end
    end
    assert(not latched and bad==0, ('absolute=%s, wrong deltas=%d'):format(tostring(latched),bad))
end

local sample = make()
sample(200,0)
sample(420,0)
assert(sample(-110,0)==-110) -- actual reversal
sample(-380,0)
assert(sample(-395,0)==-15) -- warp did not land
sample = make(true)
sample(190,0)
sample(380,0)
assert(sample(240,0)==240) -- queued move already landed
sample = make(true)
sample(400,0)
sample(0,0)
assert(sample(405,0)==5)
sample(0,0)
local dx, _, paused = sample(410,0)
assert(dx==5 and paused)
for i=1,15 do
    _, _, paused = sample(410,0)
    if not paused then break end
end
assert(not paused) -- retry even if the button stays held
print('Camera cursor replay passed')
