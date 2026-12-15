--[[
* XIHQ - the settings file written as Ashita's settings library writes it (libs/settings.lua: the same file,
* byte for byte), without its cost. Ashita's builds the file by appending each line to a growing string, again
* at every level: for a 130 KB settings file (macros, hotbar sets, the journal) that made about 13 MB of
* strings at every save, each time a window closed or moved. In the game's 32-bit memory, short already with
* HD packs, that spike was enough to have pictures refused. Here each line is made once and the file joined at
* the end: 0.8 MB made for that file.
*
* M.save(lib, alias): writes lib.cache[alias].settings to lib.settings_path() .. alias .. '.lua'. False (nothing
* written) when that isn't there; an error in the table (a value of a kind Ashita can't save) is raised, as
* Ashita's raises it. xihq.lua falls back to Ashita's own save on either.
--]]

local M = {};

local fmt, tostring, type, pairs = string.format, tostring, type, pairs;
local SNUM = { [tostring(1 / 0)] = '1/0', [tostring(-1 / 0)] = '-1/0', [tostring(0 / 0)] = '0/0' };

local function num(v) return SNUM[tostring(v)] or fmt('%.17g', v); end
local function str(v) return (fmt('%q', v):gsub('\010', 'n'):gsub('\026', '\\026')); end

local function key(k)
    local t = type(k);
    if t == 'boolean' then return tostring(k); end
    if t == 'number' then return num(k); end
    if t == 'string' then return str(k); end
    error('Invalid key type being serialized.');
end

-- (in Ashita's order: a table's path, then its own tables' paths; each value's line where Ashita puts it)
local function walk(s, p, parents, body, name)
    for k, v in pairs(s) do
        if type(v) == 'table' then
            local parent = p .. '[' .. key(k) .. ']';
            parents[#parents + 1] = parent;
            walk(v, parent, parents, body, name);
        else
            local tk = type(k);
            if tk == 'boolean' or tk == 'number' or tk == 'string' then
                local at = p .. '[' .. key(k) .. ']';
                local tv = type(v);
                local val;
                if tv == 'boolean' then val = tostring(v);
                elseif tv == 'number' then val = num(v);
                elseif tv == 'string' then val = str(v);
                else
                    error(fmt('[%s] Unsupported settings type detected while parsing settings file: %s -- %s', name, at, tv));
                end
                body[#body + 1] = at .. ' = ' .. val .. ';\n';
            end
        end
    end
end

---The file's text for a settings table (name: the add-on's, for the error Ashita raises).
function M.text(settings, name)
    local parents, body = {}, {};
    walk(settings, 'settings', parents, body, name or 'xihq');
    for i = 1, #parents do parents[i] = parents[i] .. ' = T{ };\n'; end
    return "require('common');\n\nlocal settings = T{ };\n" .. table.concat(parents) .. table.concat(body)
        .. '\nreturn settings;\n';
end

M.sys = {
    mkdir = function (path) ashita.fs.create_dir(path); end,
    open = io.open,
};

---Writes alias's settings file as Ashita's library would (see the top). True when written.
function M.save(lib, alias, name)
    alias = alias or 'settings';
    local c = lib and lib.cache and lib.cache[alias];
    if not c or type(c.settings) ~= 'table' or type(lib.settings_path) ~= 'function' then return false; end
    local dir = lib.settings_path();
    local text = M.text(c.settings, name);
    M.sys.mkdir(dir);
    local f = M.sys.open(('%s\\%s.lua'):format(dir, alias), 'w+');
    if not f then return false; end
    f:write(text);
    f:close();
    return true;
end

return M;
