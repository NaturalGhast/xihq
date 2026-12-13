--[[
* XIHQ - troubleshooting log (/xihq debug): Ashita\logs\xihq-debug.log
*
* /xihq debug stays on across a reload until turned off (a marker file, config\addons\xihq\debug-on), so what
* happens while XIHQ loads (fonts, imports) is in the log too.
--]]

local M = { on = false };
local file;

local function marker()
    local ok, path = pcall(function () return AshitaCore:GetInstallPath() .. 'config\\addons\\xihq\\debug-on'; end);
    return ok and path or nil;
end

function M.log(fmt, ...)
    if not M.on then return; end
    M.always(fmt, ...);
end

---A line to the log even with /xihq debug off (a report asked for: /xihq perf).
function M.always(fmt, ...)
    if not file then
        file = io.open(AshitaCore:GetInstallPath() .. 'logs\\xihq-debug.log', 'a');
        if not file then return; end
        file:write(('---- %s\n'):format(os.date('%Y-%m-%d %H:%M:%S')));
    end
    file:write(('%.3f '):format(os.clock()) .. fmt:format(...) .. '\n');
    file:flush();
end

---/xihq debug [on|off]: what it asks for (no word: the other of now), or nil for a word it doesn't know.
function M.wanted(word, now)
    if word == nil or word == '' then return not now; end
    word = tostring(word):lower();
    if word == 'on' or word == '1' or word == 'true' then return true; end
    if word == 'off' or word == '0' or word == 'false' then return false; end
    return nil;
end

---/xihq debug: on or off, kept for the next load.
function M.set(on)
    M.on = on and true or false;
    local path = marker();
    if not path then return; end
    if M.on then
        local f = io.open(path, 'w');
        if f then f:write('XIHQ: /xihq debug is on. Delete this file, or type /xihq debug, to turn it off.\n'); f:close(); end
    else
        os.remove(path);
    end
end

-- on from the start when it was on at the last unload
do
    local path = marker();
    local f = path and io.open(path, 'r');
    if f then f:close(); M.on = true; M.log('debug on (kept from before this load)'); end
end

return M;
