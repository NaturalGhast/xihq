-- Run from the repository root with LuaJIT. Substitute the game interfaces
-- and run the camera module's real mouse and scene code.
package.path = 'addon/xihq/?.lua;' .. package.path
local function noop() end
for _,name in ipairs({'common','imgui','lib.gamestate','lib.facinghold','modules.camera.buttons',
    'modules.camera.push','modules.camera.trail','modules.camera.reach'}) do
    package.loaded[name] = {}
end
package.loaded['lib.debug'] = {log=noop}
package.loaded['modules.ui.cursor'] = {}
local queued = true
package.loaded['modules.camera.place'] = {set=function(pos) queued = pos end}
local camera = require('modules.camera.init')
local orbit = require('modules.camera.orbit')
local function up(fn, name, value)
    for i=1,100 do
        local key, old = debug.getupvalue(fn,i)
        if key == name then
            if value ~= nil then debug.setupvalue(fn,i,value) end
            return old
        end
        if not key then break end
    end
    error('Missing camera upvalue '..name)
end
local function close(a,b) assert(math.abs(a-b)<1e-7, tostring(a)..' vs '..tostring(b)) end
local S = {enabled=true,sensitivity=0.1,pitch_min=-60,pitch_max=75,zoom_min=1.5,zoom_max=30,collide=true}
local O,L = camera.O,camera.L
up(camera.mouseStep,'S',S)
O.yaw,O.pitch = 0,0
camera.mouseStep(10,-20,1/60)
close(math.deg(O.yaw),-1)
close(math.deg(O.pitch),-2)
S.mouse_smooth=true
camera.sys.showCursor=function() return 0 end
camera.sys.held=function() return false end
O.active=true
for _,fps in ipairs({30,60,120,144}) do
    O.yaw,O.pitch = 0,0
    camera.mouseStep(10,-20,1/fps)
    assert(math.deg(O.yaw)>-1 and O.yaw<0)
    camera.mouseStep(-10,20,1/fps)
    close(O.yaw,0)
    close(O.pitch,0)
    camera.mouseStep(15,10,1/fps)
    L.looking='lmb'
    camera.stop('l button up')
    close(math.deg(O.yaw),-1.5)
    close(math.deg(O.pitch),1)
    close(L.mouseX,0)
end

local apply = up(camera.beginScene,'apply')
local focal = {x=0,y=0,z=1.3}
local pos
local calls = 0
up(apply,'cameraAddr',function() return 1 end)
up(apply,'gameNeedsCamera',noop)
up(apply,'readView',function() return {x=2,y=0,z=1.3},focal,true end)
up(apply,'writePosition',function(_,p) pos=p end)
up(apply,'writeFocal',noop)
up(apply,'floorZ',function() return 0 end)
up(apply,'playerXY',noop)
up(apply,'placeCamera',function() calls=calls+1 return true end)
camera.sys.now=function() return 1 end
camera.lockedOn=function() return false end
O.active,O.yaw,O.pitch,O.dist = true,0,-0.5,20
apply('begin')
assert(calls==1 and not pos)
S.hold_zoom=true
O.placeRuns,O.near = 0,2
up(apply,'F').lag=0.5
for _,phase in ipairs({'begin','end','present'}) do
    apply(phase)
    assert(not queued and not O.near and calls==1)
    local _,_,distance=orbit.angles(pos,focal)
    close(distance,20)
    close(pos.z,0.3)
end
assert(camera.zoomTo(40))
close(S.selected_zoom,30)
assert(camera.zoom(1))
close(S.selected_zoom,26.4)
O.active=false
assert(camera.zoom(1))
close(S.selected_zoom,26.4*0.88)
S.wheel_zoom=true
up(camera.mouse,'canLook',function() return true end)
local wheel={message=0x20A,delta=-120}
camera.mouse(wheel)
assert(wheel.blocked)
close(S.selected_zoom,26.4*0.88*1.12)
S.collide=false
O.pitch=-0.5
apply('begin')
close(O.pitch,-0.5)
S.collide=true
camera.lockedOn=function() return true end
apply('begin')
assert(calls==2)
camera.lockedOn=function() return false end
S.hold_zoom=false
apply('begin')
assert(calls==3)
print('Camera option checks passed')
