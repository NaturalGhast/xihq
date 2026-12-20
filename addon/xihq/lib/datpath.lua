--[[
* XIHQ - where a game file is, for every reader of the game's own files: an overlay's copy when XIPivot has one,
* as the game itself reads it, else the game's own.
*
* XIPivot hands its overlay files to the game's own reads only. A file XIHQ opened by the path the game's tables
* give (GetFilePath) or by its ROM folder was the game's original, while the game showed the overlay's: the maps
* showed the old maps under Remapster (a player's report, ca8cbef). The overlay folders are lib/maps' (pivot.ini
* as XIPivot reads it, then the kit's remapster folder). Every reader of a game file asks here
* (tests/datpath_spec keeps it so): dialogue, Records of Eminence, Wide Scan's names, auto-translate, the icons.
--]]

local M = {};

local function maps() return require('lib.maps'); end

-- Seams (tests).
M.filePath = function (id) return AshitaCore:GetResourceManager():GetFilePath(id); end
M.overlayDirs = function () return maps().overlayDirs(); end
M.exists = function (path)
    local f = io.open(path, 'rb');
    if f then f:close(); return true; end
    return false;
end

---The overlay's copy of a file at rel (ROM-relative: ROM\76\23.DAT, ROM3\12\5.DAT), or nil.
function M.overlay(rel)
    if type(rel) ~= 'string' then return nil; end
    rel = rel:gsub('/', '\\');
    if not rel:match('^ROM%d*\\') then return nil; end
    local ok, dirs = pcall(M.overlayDirs);
    if not ok or type(dirs) ~= 'table' then return nil; end
    for _, dir in ipairs(dirs) do
        local q = dir .. rel;
        if M.exists(q) then return q; end
    end
    return nil;
end

---A file's path by its file id (the game's own tables): the overlay's copy first. Nil when the game has none.
function M.path(id)
    local ok, p = pcall(M.filePath, id);
    if not ok or type(p) ~= 'string' or p == '' then return nil; end
    local rel = p:match('[\\/](ROM%d*[\\/].+)$');
    return (rel and M.overlay(rel)) or p;
end

---A file named by its place under the game folder (dir: the folder, rel: ROM\0\1.DAT): the overlay's first.
function M.at(dir, rel)
    return M.overlay(rel) or ((dir or '') .. rel);
end

return M;
