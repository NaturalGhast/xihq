--[[
* XIHQ - a heartbeat for finding a hang (/xihq debug beat on): every frame, each part of XIHQ writes its name to
* Ashita\logs\xihq-beat.log as it starts, flushed at once. If the game stops, the file's last line is the part
* that never came back; "present: done" last means XIHQ's Lua had returned and the game itself was spinning.
* Off by default and not kept across a reload: it writes a few lines every frame. The file starts over at 8 MB.
--]]

local M = { on = false, frame = 0, MAX = 8 * 1024 * 1024 };
local file, size = nil, 0;

local function open(mode)
    local ok, path = pcall(function () return AshitaCore:GetInstallPath() .. 'logs\\xihq-beat.log'; end);
    file = ok and io.open(path, mode) or nil;
    size = 0;
end

---On or off. On starts the file over.
function M.set(on)
    if file then pcall(function () file:close(); end); file = nil; end
    M.on = on and true or false;
    if M.on then
        open('w');
        if not file then M.on = false; return false; end
        file:write(('---- %s\n'):format(os.date('%Y-%m-%d %H:%M:%S')));
        file:flush();
    end
    return M.on;
end

---A new frame (d3d_present's start).
function M.tick()
    if not M.on then return; end
    M.frame = M.frame + 1;
end

---The part of XIHQ starting now (and what it's working on, optional).
function M.mark(what, detail)
    -- the frame's last part, kept even when off (lib/failsafe names it after a crash)
    local p = what:sub(1, 7);
    if p == 'present' or p == 'windows' then M.frameMark = what; end
    if not M.on or not file then return; end
    local line = detail and ('%d %.3f %s %s\n'):format(M.frame, os.clock(), what, tostring(detail))
        or ('%d %.3f %s\n'):format(M.frame, os.clock(), what);
    file:write(line);
    file:flush();
    size = size + #line;
    if size > M.MAX then
        file:close();
        open('w');
        if not file then M.on = false; end
    end
end

return M;
