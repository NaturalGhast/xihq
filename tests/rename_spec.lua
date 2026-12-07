-- XIHQ was xifui before 0.9.0: the old settings folder is copied (never moved), and names inside the
-- settings that followed the add-on's are carried over (lib/rename).
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['lib.rename'] = nil;
local rename = require('lib.rename');

-- A file system in memory: dirs[path] = true, files[path] = bytes. Paths as Windows writes them.
local function memfs(files, dirs)
    local F = { files = files or {}, dirs = dirs or {}, renames = 0 };
    F.exists = function (p) return F.files[p] ~= nil or F.dirs[p] == true; end
    F.is_dir = function (p) return F.dirs[p] == true; end
    F.mkdir = function (p) F.dirs[p] = true; return true; end
    F.list = function (p)
        if not F.dirs[p] then return nil; end
        local out, seen = {}, {};
        local pre = p .. '\\';
        local function add(path)
            if path:sub(1, #pre) == pre then
                local name = path:sub(#pre + 1):match('^[^\\]+');
                if name and not seen[name] then seen[name] = true; out[#out + 1] = name; end
            end
        end
        for k in pairs(F.files) do add(k); end
        for k in pairs(F.dirs) do add(k); end
        table.sort(out);
        return out;
    end
    F.copy = function (a, b) if F.files[a] == nil then return false; end F.files[b] = F.files[a]; return true; end
    F.rename = function (a, b)
        F.renames = F.renames + 1;
        local moved = {};
        for k, v in pairs(F.files) do if k == a or k:sub(1, #a + 1) == a .. '\\' then moved[b .. k:sub(#a + 1)] = v; F.files[k] = nil; end end
        for k, v in pairs(moved) do F.files[k] = v; end
        local md = {};
        for k in pairs(F.dirs) do if k == a or k:sub(1, #a + 1) == a .. '\\' then md[#md + 1] = k; end end
        for _, k in ipairs(md) do F.dirs[k] = nil; F.dirs[b .. k:sub(#a + 1)] = true; end
        return true;
    end
    return F;
end

local BASE = 'C:\\Ashita\\config\\addons\\';
local OLD, NEW = BASE .. 'xifui', BASE .. 'xihq';

local function oldInstall()
    return memfs({
        [OLD .. '\\defaults\\settings.lua'] = 'defaults',
        [OLD .. '\\Soren_1\\settings.lua'] = 'soren',
        [OLD .. '\\xiv\\fonts.lua'] = 'fonts',
        [OLD .. '\\xiv\\tex\\a.png'] = 'png',
        [OLD .. '\\themes\\mine\\frame.png'] = 'theme',
    }, {
        [OLD] = true, [OLD .. '\\defaults'] = true, [OLD .. '\\Soren_1'] = true, [OLD .. '\\xiv'] = true,
        [OLD .. '\\xiv\\tex'] = true, [OLD .. '\\themes'] = true, [OLD .. '\\themes\\mine'] = true,
        [OLD .. '\\empty'] = true,
    });
end

test('the old folder is copied whole to the new name, and left as it was', function ()
    local F = oldInstall();
    local r, n = rename.copyFolder(BASE, F);
    eq(r, 'copied', 'result');
    eq(n, 5, 'files');
    eq(F.files[NEW .. '\\Soren_1\\settings.lua'], 'soren', 'character settings');
    eq(F.files[NEW .. '\\defaults\\settings.lua'], 'defaults', 'defaults');
    eq(F.files[NEW .. '\\xiv\\tex\\a.png'], 'png', 'imported XIV look');
    eq(F.files[NEW .. '\\themes\\mine\\frame.png'], 'theme', 'your themes');
    eq(F.dirs[NEW .. '\\empty'], true, 'an empty folder too');
    eq(F.files[OLD .. '\\Soren_1\\settings.lua'], 'soren', 'old kept');
    eq(F.files[OLD .. '\\xiv\\tex\\a.png'], 'png', 'old look kept');
    eq(F.exists(NEW .. '.copying'), false, 'no half copy left');
end);

test('once the new folder is there nothing is copied again', function ()
    local F = oldInstall();
    rename.copyFolder(BASE, F);
    F.files[NEW .. '\\Soren_1\\settings.lua'] = 'changed since';
    eq(rename.copyFolder(BASE, F), 'none', 'second load');
    eq(F.files[NEW .. '\\Soren_1\\settings.lua'], 'changed since', 'newer settings kept');
end);

test('no old folder: nothing to do', function ()
    local F = memfs({}, {});
    eq(rename.copyFolder(BASE, F), 'none');
    eq(F.exists(NEW), false, 'nothing made');
end);

test('a copy cut short takes no new name, and is done again next time', function ()
    local F = oldInstall();
    local copy = F.copy;
    F.copy = function (a, b) if a:find('a.png', 1, true) then return false; end return copy(a, b); end
    local r, why = rename.copyFolder(BASE, F);
    eq(r, 'failed', 'result');
    eq(tostring(why):find('a.png', 1, true) ~= nil, true, 'says which file');
    eq(F.exists(NEW), false, 'settings not taken from a half copy');
    eq(F.files[OLD .. '\\Soren_1\\settings.lua'], 'soren', 'old untouched');
    F.copy = copy;
    eq(rename.copyFolder(BASE, F), 'copied', 'next load');
    eq(F.files[NEW .. '\\xiv\\tex\\a.png'], 'png', 'all there now');
end);

test('the on/off key and the Configuration window keep what they had', function ()
    local s = { keys = { binds = { xifui_toggle = 45 } },
        ui = { windows = { xifuiconfig = { x = 10, y = 20 }, character = { x = 1 } },
               hud_layouts = { { xifuiconfig = { x = 3 } } } } };
    eq(rename.renameKeys(s), true, 'changed');
    eq(s.keys.binds.xihq_toggle, 45, 'bind');
    eq(s.keys.binds.xifui_toggle, nil, 'old bind gone');
    eq(s.ui.windows.xihqconfig.x, 10, 'window place');
    eq(s.ui.windows.xifuiconfig, nil, 'old window gone');
    eq(s.ui.windows.character.x, 1, 'others untouched');
    eq(s.ui.hud_layouts[1].xihqconfig.x, 3, 'layout');
    eq(rename.renameKeys(s), false, 'twice: nothing more');
end);

test('a new name already set wins over the old one', function ()
    local s = { keys = { binds = { xifui_toggle = 45, xihq_toggle = 46 } } };
    rename.renameKeys(s);
    eq(s.keys.binds.xihq_toggle, 46);
    eq(s.keys.binds.xifui_toggle, nil);
end);

test('settings without those parts are fine', function ()
    eq(rename.renameKeys({}), false);
    eq(rename.renameKeys(nil), false);
    eq(rename.renameKeys({ keys = {}, ui = {} }), false);
end);

test("the chat window's place under its old ImGui id", function ()
    local ini = '[Window][Debug##Default]\nPos=60,60\nSize=400,400\nCollapsed=0\n\n'
        .. '[Window][###xifui_chat]\nPos=44,1598\nSize=901,500\nCollapsed=0\n\n'
        .. '[Window][###xifui_config]\nPos=852,310\nSize=889,2154\nCollapsed=0\n';
    local b = rename.chatBox(ini);
    eq(b and b.x, 44, 'x'); eq(b.y, 1598, 'y'); eq(b.w, 901, 'w'); eq(b.h, 500, 'h');
    eq(rename.chatBox(ini .. '\n[Window][###xihq_chat]\nPos=1,2\nSize=3,4\n'), nil, 'ImGui has the new one');
    eq(rename.chatBox('[Window][Debug##Default]\nPos=60,60\n'), nil, 'never had one');
    eq(rename.chatBox(nil), nil, 'no file');
    local last = rename.chatBox('[Window][###xifui_chat]\r\nPos=-5,7\r\nSize=300,200\r\nCollapsed=0\r\n');
    eq(last and last.x, -5, 'last section, CRLF');
end);

return results;
