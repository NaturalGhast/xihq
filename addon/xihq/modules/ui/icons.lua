--[[
* XIHQ - your own icons for actions and macros. Pictures go in Ashita\config\addons\xihq\icons (folders inside
* it for sorting); any spell, ability, weapon skill, general action or macro can show one instead of its glyph.
*
* Kept by the file's path under that folder ('Magic/cure.png'), or 'item:<id>' for an item's own picture from
* the game: a macro's in its own .icon, the rest in S.action_icons['ma:1'] (kind:id). A file that's gone or
* isn't a picture just draws the glyph again.
* PNG, JPG and BMP (Direct3D's loader reads them), drawn at 128 x 128 at most.
--]]

local gfx  = require('modules.ui.gfx');
local game = require('modules.ui.game');

local M = { tex = {}, budget = nil, DIM = 128, MAX_BYTES = 8 * 1024 * 1024 };

M.EXT = { png = true, jpg = true, jpeg = true, bmp = true };
M.FILTER = { { 'Pictures (PNG, JPG, BMP)', '*.png;*.jpg;*.jpeg;*.bmp' }, { 'All files', '*.*' } };

-- the files, through Windows' wide calls (tests put stand-ins here)
local okW, wfs = pcall(require, 'lib.wfs');
M.fs = okW and wfs or nil;

---Ashita's folder (ends in a separator), as UTF-8.
M.installPath = function ()
    local p = AshitaCore:GetInstallPath() or '';
    if M.fs and M.fs.fromAnsi then p = M.fs.fromAnsi(p); end
    return p;
end

---The icons folder: Ashita\config\addons\xihq\icons\ .
function M.root()
    local p = M.installPath();
    if p ~= '' and not p:find('[\\/]$') then p = p .. '\\'; end
    return p .. 'config\\addons\\xihq\\icons\\';
end

---A path under the icons folder made tidy: '/' between names, none at either end. nil when it would leave
---the folder ('..', a drive).
function M.clean(rel)
    if type(rel) ~= 'string' then return nil; end
    rel = rel:gsub('\\', '/'):gsub('/+', '/'):gsub('^/', ''):gsub('/$', '');
    for part in rel:gmatch('[^/]+') do
        if part == '..' or part == '.' or part:find(':') then return nil; end
    end
    return rel;
end

---The full path of a file or folder under the icons folder.
function M.full(rel)
    rel = M.clean(rel) or '';
    return M.root() .. (rel:gsub('/', '\\'));
end

---The item id of an icon kept as a game item's picture ('item:4096'), or nil.
function M.itemOf(rel)
    local id = type(rel) == 'string' and rel:match('^item:(%d+)$');
    return id and tonumber(id) or nil;
end

---An icon as words: its path, or 'Item: <name>'.
function M.describe(rel)
    local id = M.itemOf(rel);
    if not id then return rel; end
    local ok, name = pcall(function () return game.text(AshitaCore:GetResourceManager():GetItemById(id).Name); end);
    return 'Item: ' .. ((ok and name and name ~= '') and name or tostring(id));
end

function M.isPicture(name)
    local ext = tostring(name):match('%.([%w]+)$');
    return ext ~= nil and M.EXT[ext:lower()] == true;
end

-- ---------------------------------------------------------------- which icon an action has

---The settings key of an action ('ma:1', 'macro:3'), or nil for what can't have one (items have their own).
function M.key(a)
    if type(a) ~= 'table' or not a.kind or a.id == nil or a.kind == 'item' then return nil; end
    return tostring(a.kind) .. ':' .. tostring(a.id);
end

function M.canSet(a) return M.key(a) ~= nil; end

local function S() return game.S; end

---The icon set on an action: its path under the icons folder, or nil.
function M.path(a)
    local k = M.key(a);
    if not k then return nil; end
    local p;
    if a.kind == 'macro' then
        local m = game.macro(a.id);
        p = type(m) == 'table' and rawget(m, 'icon') or nil;
    elseif a.kind == 'gs' then   -- a gear set: kept with the set (modules/ui/gearsets)
        local gs = require('modules.ui.gearsets');
        local ok, set = pcall(gs.get, tonumber(a.id));
        p = ok and set and (set.icon or ''):match('^pic:(.+)$') or nil;
    else
        local t = S() and rawget(S(), 'action_icons');
        p = type(t) == 'table' and rawget(t, k) or nil;
    end
    return (type(p) == 'string' and p ~= '') and p or nil;
end

---Sets an action's icon (rel: under the icons folder, or 'item:<id>'), or takes it off (rel nil). True when done.
function M.set(a, rel)
    local k = M.key(a);
    if not k or not S() then return false; end
    if rel ~= nil and not M.itemOf(rel) then
        rel = M.clean(rel);
        if not rel or rel == '' then return false; end
    end
    if a.kind == 'macro' then
        local m = game.macro(a.id);
        if type(m) ~= 'table' then return false; end
        m.icon = rel;
    elseif a.kind == 'gs' then
        local gs = require('modules.ui.gearsets');
        local set = gs.get(tonumber(a.id));
        if not set then return false; end
        if rel == nil and not (set.icon or ''):match('^pic:') then return true; end   -- its other choice kept
        return gs.setIcon(set.n, rel and (M.itemOf(rel) and rel or ('pic:' .. rel)) or nil);
    else
        local t = rawget(S(), 'action_icons');
        if type(t) ~= 'table' then t = {}; S().action_icons = t; end
        t[k] = rel;
    end
    if game.saved then game.saved(); end
    return true;
end

function M.reset(a) return M.set(a, nil); end

-- ---------------------------------------------------------------- pictures

---A picture under the icons folder as a texture; false when it's missing or not a picture (tried once, until
---M.forget). With M.budget set, only that many new files are read (the rest wait: nil).
function M.load(rel)
    local t = M.tex[rel];
    if t ~= nil then return t; end
    if M.budget then
        if M.budget <= 0 then return nil; end
        M.budget = M.budget - 1;
    end
    t = false;
    local data = M.fs and M.fs.read(M.full(rel), M.MAX_BYTES);
    if data and #data > 0 then
        t = gfx.fromMemory(data, #data, 0, gfx.FILTER_SMOOTH, M.DIM) or false;
    end
    M.tex[rel] = t;
    return t;
end

---The texture to draw for an action instead of its glyph, or nil (none set, or its file is gone).
function M.texture(a)
    local rel = M.path(a);
    if not rel then return nil; end
    local item = M.itemOf(rel);
    if item then return gfx.item(item) or nil; end
    return M.load(rel) or nil;
end

---Lets go of the pictures read, so files added, changed or removed are read again. The last ones are kept a
---while longer: a draw list made this frame may still use them.
function M.forget()
    local old = {};
    for _, t in pairs(M.tex) do if t then old[#old + 1] = t; end end
    gfx.retire(old);   -- (each forget adds to what is held: two in a row no longer free the first's)
    M.tex = {};
end

-- ---------------------------------------------------------------- the folder

---Makes the icons folder (and rel under it) if missing.
function M.ensure(rel)
    if not M.fs then return false; end
    return M.fs.mkdir(M.full(rel or ''));
end

---What is in a folder under the icons folder: { dirs = { name }, files = { name } } (pictures only), sorted.
function M.list(rel)
    local out = { dirs = {}, files = {} };
    if not M.fs then return out; end
    M.ensure('');
    local got = M.fs.list(M.full(rel or ''));
    if not got then return out; end
    for _, d in ipairs(got.dirs or {}) do out.dirs[#out.dirs + 1] = d; end
    for _, f in ipairs(got.files or {}) do if M.isPicture(f) then out.files[#out.files + 1] = f; end end
    local function byName(a, b) return a:lower() < b:lower(); end
    table.sort(out.dirs, byName);
    table.sort(out.files, byName);
    return out;
end

---A name for a file copied in, kept to what every file system takes.
function M.safeName(name)
    name = tostring(name or ''):gsub('[<>:"/\\|%?%*%c]', '_'):gsub('^%s+', ''):gsub('[%s%.]+$', '');
    if name == '' then name = 'icon'; end
    return name;
end

---Copies picture files (full paths) into a folder under the icons folder. Returns the paths they have there
---(under the icons folder) and the names of those that couldn't be copied. A name already there gets ' (2)'.
function M.import(paths, rel)
    rel = M.clean(rel or '') or '';
    local done, failed = {}, {};
    if not M.fs then return done, paths; end
    M.ensure(rel);
    for _, src in ipairs(paths or {}) do
        local base = tostring(src):match('([^\\/]+)$') or tostring(src);
        if not M.isPicture(base) then
            failed[#failed + 1] = base;
        else
            local stem, ext = M.safeName(base):match('^(.-)(%.[^%.]+)$');
            stem = (stem and stem ~= '') and stem or 'icon';
            local name, n = stem .. ext, 1;
            while M.fs.kind(M.full((rel ~= '' and rel .. '/' or '') .. name)) ~= nil do
                n = n + 1;
                name = ('%s (%d)%s'):format(stem, n, ext);
            end
            local dest = (rel ~= '' and rel .. '/' or '') .. name;
            if M.fs.copy(src, M.full(dest)) then
                done[#done + 1] = dest;
                M.tex[dest] = nil;
            else
                failed[#failed + 1] = base;
            end
        end
    end
    return done, failed;
end

return M;
