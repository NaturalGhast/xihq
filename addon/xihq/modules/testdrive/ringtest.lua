--[[
* XIHQ - /xihq ringtest: a throwaway test, debug only (modules/testdrive: never in a release). One flat ring round
* the target drawn by ringtest.dll (tools/ringtest) inside the game's own scene draw, with its depth buffer, to see
* whether walls and terrain hide it. What the DLL finds goes to Ashita\logs\xihq.log.
* (The approach follows TargetRing's, Broguypal, BSD 3-Clause: see tools/ringtest/ringtest.cpp.)
--]]

local ffi = require('ffi');

local M = { lib = nil, on = false, depth = true, every = 5, last = 0, radius = 1.0 };

local okDef = pcall(ffi.cdef, [[
    int rt_start(void* device);
    void rt_stop(void);
    void rt_set(int have, float x, float y, float z, float r);
    void rt_depth(int on);
    int rt_status(char* buf, int len);
]]);

local function log(fmt, ...)
    local line = fmt:format(...);
    pcall(function () require('lib.safemode').log('ringtest: %s', line); end);
    return line;
end

local function here()
    local src = debug.getinfo(1, 'S').source or '';
    return (src:gsub('^@', ''):gsub('[^\\/]+$', ''));
end

function M.status()
    if not M.lib then return 'not loaded'; end
    local buf = ffi.new('char[1024]');
    local ok = pcall(M.lib.rt_status, buf, 1024);
    return ok and ffi.string(buf) or 'no status';
end

function M.start()
    if M.on then return 'already on: ' .. M.status(); end
    if not okDef then return log('ffi definitions failed'); end
    if not M.lib then
        local path = here() .. 'ringtest.dll';
        local ok, lib = pcall(ffi.load, path);
        if not ok then return log('ringtest.dll not loaded (%s): %s', path, tostring(lib)); end
        M.lib = lib;   -- kept: LuaJIT frees the DLL only with the Lua state (its DllMain then unhooks)
    end
    local dev;
    local okD, d3d8 = pcall(require, 'd3d8');
    if okD and d3d8 and type(d3d8.get_device) == 'function' then
        local okG, got = pcall(d3d8.get_device);
        if okG then dev = got; end
    end
    if dev == nil then return log('no Direct3D device'); end
    local ok, r = pcall(M.lib.rt_start, ffi.cast('void*', dev));
    if not ok then return log('start failed: %s', tostring(r)); end
    M.lib.rt_depth(M.depth and 1 or 0);
    M.on = r == 1;
    M.last = os.clock();
    return log('start %s: %s', tostring(r), M.status());
end

function M.stop()
    if not M.lib then return 'off'; end
    pcall(M.lib.rt_stop);
    M.on = false;
    return log('stop: %s', M.status());
end

function M.setDepth(on)
    M.depth = on;
    if M.lib then pcall(M.lib.rt_depth, on and 1 or 0); end
    return log('depth test %s', on and 'on' or 'off');
end

---Each frame: the target's place (its model's own, +0x34) to the DLL; the status to the log now and then.
function M.frame()
    if not M.on or not M.lib then return; end
    local have, x, y, z = 0, 0, 0, 0;
    pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        local t = mm:GetTarget();
        local idx = 0;
        if (tonumber(t:GetIsSubTargetActive()) or 0) ~= 0 then idx = t:GetTargetIndex(1) or 0;
        else idx = t:GetTargetIndex(0) or 0; end
        if idx == 0 then return; end
        local actor = mm:GetEntity():GetActorPointer(idx) or 0;
        if actor == 0 then return; end
        local rf = ashita.memory.read_float;
        local a, b, c = rf(actor + 0x34), rf(actor + 0x38), rf(actor + 0x3C);
        if a == a and b == b and c == c and math.abs(a) < 10000 and math.abs(b) < 10000 and math.abs(c) < 10000 then
            have, x, y, z = 1, a, b, c;
        end
    end);
    pcall(M.lib.rt_set, have, x, y, z, M.radius);
    local now = os.clock();
    if now - M.last >= M.every then
        M.last = now;
        log('%s', M.status());
    end
end

---/xihq ringtest on|off|depth on|off|status
function M.command(a, b)
    a = (a or ''):lower();
    if a == 'on' then return M.start();
    elseif a == 'off' then return M.stop();
    elseif a == 'depth' then return M.setDepth((b or ''):lower() ~= 'off');
    elseif a == 'status' then return log('%s', M.status()); end
    return 'Usage: /xihq ringtest on|off|depth on|off|status';
end

return M;
