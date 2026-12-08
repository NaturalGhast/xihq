--[[
* XIHQ - the typefaces XIHQ adds to ImGui, let go of when XIHQ unloads.
*
* ImGui's font atlas is Ashita's, shared by every add-on, and outlives XIHQ: a font added and never removed
* stays, file and all, for the rest of the game. XIHQ's (Segoe UI, its bold, the chat's, the zone title's,
* each with the symbol and Japanese fallbacks merged in: some 40 MB) were added again at every load, so each
* reload kept another copy until the 32-bit game ran out of room and no texture could be made. Each font
* added here is removed at unload; the fallbacks merged into one go with it.
--]]

local imgui = require('imgui');
local debug = require('lib.debug');

local M = { added = {} };

M.atlas = function ()
    local ok, io = pcall(imgui.GetIO);
    return ok and io and io.Fonts or nil;
end

---Adds a typeface file at a size; kept to be removed at unload. Returns the font, or nil.
function M.add(file, size)
    local ok, f = pcall(imgui.AddFontFromFileTTF, file, size);
    if not (ok and f) then return nil; end
    M.added[#M.added + 1] = f;
    return f;
end

---Removes one font added here (a font let go of while XIHQ runs, the chat's when another is chosen).
function M.remove(font)
    for i = #M.added, 1, -1 do
        if M.added[i] == font then
            table.remove(M.added, i);
            local atlas = M.atlas();
            return atlas ~= nil and pcall(function () atlas:RemoveFont(font); end);
        end
    end
    return false;
end

---Removes every font added here (at unload). Returns how many went.
function M.release()
    local atlas = M.atlas();
    local n = 0;
    if atlas then
        for i = #M.added, 1, -1 do
            local ok = pcall(function () atlas:RemoveFont(M.added[i]); end);
            if ok then n = n + 1; end
        end
    end
    debug.log('fonts: %d of %d removed at unload', n, #M.added);
    M.added = {};
    return n;
end

pcall(function () ashita.events.register('unload', 'xihq_fonts_unload', function () M.release(); end); end);

return M;
