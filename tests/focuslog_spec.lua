-- Tests for the focus lines of the debug log: with debug on, the window going to the background or coming back
-- says where the cursor was, what was held, the last mouse message and the other program.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end
local function has(s, part, what)
    if not tostring(s):find(part, 1, true) then error(('%s: %q not in %q'):format(what or 'text', part, tostring(s)), 2); end
end

local logged = {};
local dbg = { on = true, log = function (fmt, ...) logged[#logged + 1] = select('#', ...) > 0 and fmt:format(...) or fmt; end };
package.loaded['lib.debug'] = dbg;
package.loaded['modules.camera.buttons'] = nil;
package.loaded['modules.camera.focuslog'] = nil;
local F = require('modules.camera.focuslog');
local B = require('modules.camera.buttons');

local GAME, OTHER = 0x1000, 0x2000;
local clock, fg, held, cx, cy, under, exeCalls;
local function reset()
    logged = {};
    clock, fg, held, cx, cy, under, exeCalls = 10, GAME, {}, 500, 400, GAME, 0;
    F.last, F.other, F.otherHwnd = nil, nil, nil;
    F.sys.now = function () return clock; end;
    F.sys.fg = function () return fg; end;
    F.sys.exe = function (h) exeCalls = exeCalls + 1; return h == OTHER and 'Discord.exe' or ('w%X.exe'):format(h); end;
    F.sys.cursor = function () return cx, cy; end;
    F.sys.under = function () return under; end;
    F.sys.game = function () return GAME; end;
    F.sys.held = function (vk) return held[vk] == true; end;
    B.down, B.eaten, B.front, B.keys, B.owed, B.on = {}, {}, true, {}, {}, true;
    B.known, B.passUp, B.actL = {}, {}, nil;
    B.click, B.closing, B.lastMenu = nil, nil, '';
    B.sys.front = function () return fg == GAME; end;
    B.sys.held = function (vk) return held[vk] == true; end;
    B.sys.post = function () end;
    B.sys.keyHeld = function () return false; end;
    B.sys.menu = function () return ''; end;
    B.sys.target = function () return 0; end;
    B.sys.now = function () return clock; end;
end

local function line(part)
    for _, l in ipairs(logged) do if l:find(part, 1, true) then return l; end end
    return nil;
end

test('going to the background names the program in front and the cursor', function ()
    reset();
    under = OTHER; fg = OTHER;
    B.frame();
    local l = line('window in the background');
    has(l, 'to Discord.exe', 'the program');
    has(l, 'cursor 500,400 elsewhere', 'the cursor');
    has(l, 'nothing held', 'held');
    has(l, 'no mouse message yet', 'mouse');
end);

test('a window back with no click: hovered, what was held, the last message and where from', function ()
    reset();
    fg = OTHER; B.frame();
    clock = 12;
    B.activation({ message = 0x200, x = 10, y = 10 });   -- the cursor comes back over the window: in front again
    fg = GAME;
    clock = 12.004;
    B.activation({ message = 0x200, x = 12, y = 10 });
    local l = line('window in front');
    has(l, 'over the game', 'the cursor');
    has(l, 'last mouse message move 0 ms before', 'mouse');
    has(l, 'from Discord.exe', 'the program');
end);

test('a release that lands on the window shows as the last message, with the button let go', function ()
    reset();
    fg = OTHER; B.frame();
    held[0x12] = true;
    clock = 20;
    B.activation({ message = 0x205, x = 10, y = 10 });
    fg = GAME;
    clock = 20.003;
    B.frame();
    local l = line('window in front');
    has(l, 'last mouse message R up 3 ms before', 'mouse');
    has(l, 'held Alt', 'held');
end);

test('the program in front is read again only when the front window changes', function ()
    reset();
    fg = OTHER; B.frame();
    local n = exeCalls;
    B.frame(); B.frame();
    eq(exeCalls, n, 'same window: not read again');
    fg = 0x3000; B.frame();
    eq(exeCalls, n + 1, 'another window: read');
    fg = GAME; B.frame();
    has(line('window in front'), 'from w3000.exe', 'the last one in front');
end);

test('debug off: nothing read, the line as before', function ()
    reset();
    dbg.on = false;
    fg = OTHER; B.frame();
    B.activation({ message = 0x200, x = 1, y = 1 });
    fg = GAME; B.frame();
    dbg.on = true;
    eq(exeCalls, 0, 'no program read');
    eq(F.last, nil, 'no message kept');
    eq(line('window in front'), 'buttons: window in front', 'the line');
end);

test('a failing read leaves the rest of the line', function ()
    reset();
    F.sys.cursor = function () error('no cursor'); end;
    F.sys.exe = function () error('no access'); end;
    fg = OTHER; B.frame();
    local l = line('window in the background');
    has(l, 'nothing held', 'held');
    has(l, 'to ?', 'the program');
end);

package.loaded['modules.camera.buttons'] = nil;
package.loaded['lib.debug'] = nil;
return results;
