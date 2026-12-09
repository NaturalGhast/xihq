-- Tests for lib/shot (/xihq shot): the window's cut of the front buffer, the file's name, and a screenshot from
-- the ask to the PNG, with the system and lib/offthread's thread stood in. The grab itself (front buffer, and the
-- back buffer at BeginScene under XIris) was tried in game 2026-12-09.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

local ffi = require('ffi');
package.loaded['lib.offthread'] = nil;
package.loaded['lib.shot'] = nil;
local ot = require('lib.offthread');
local shot = require('lib.shot');

local W;
local function fresh(opts)
    opts = opts or {};
    W = { keep = {}, files = {}, calls = {}, ended = false, result = opts.result or 1, renamed = {}, deleted = {},
        disposed = 0, grabbed = nil };
    ot.sys = {
        is32 = function () return true; end,
        alloc = function (n) local b = ffi.new('uint8_t[?]', n); W.keep[#W.keep + 1] = { n = n, b = b }; return ffi.cast('void*', b); end,
        free = function () end,
        proc = function (dll, name) W.calls[#W.calls + 1] = dll .. '!' .. name; return ffi.cast('void*', 0x1000); end,
        code = function () return ffi.cast('void*', 0x2000); end,
        thread = function (_, param) W.block = ffi.cast('uint32_t*', param); return 'T'; end,
        ended = function () return W.ended; end,
        close = function () end,
    };
    shot.wanted, shot.saving = nil, {};
    shot.sys = {
        xiris = function () return opts.xiris == true; end,
        grab = function (how, job)
            W.grabbed = how;
            if opts.grabFails then return nil, opts.grabFails; end
            return ot.mem(job, 4 * 4 * 2), 4, 2;
        end,
        bitmap = function () return opts.noBitmap and nil or ffi.cast('void*', 0x5000), opts.noBitmap; end,
        dispose = function () W.disposed = W.disposed + 1; end,
        taken = function (f) return W.files[f] == true; end,
        rename = function (from, to) W.renamed[#W.renamed + 1] = from .. '>' .. to; return true; end,
        delete = function (f) W.deleted[#W.deleted + 1] = f; end,
        dir = function () return 'S\\'; end,
        mkdir = function () end,
        name = function () return 'Natghast'; end,
        stamp = function () return '2026.12.09_002934'; end,
    };
end

local function finish(r)
    W.block[12] = r;   -- the call's result
    W.ended = true;
    shot.tick();
end

test('cut: a window on the main monitor', function ()
    local x, y, w, h = shot.cut({ left = 100, top = 50, width = 1280, height = 720 }, { left = 0, top = 0 }, 1920, 1080);
    eq(x, 100); eq(y, 50); eq(w, 1280); eq(h, 720);
end);

test('cut: a window on a second monitor (its corner taken off)', function ()
    local x, y, w, h = shot.cut({ left = 2020, top = 30, width = 800, height = 600 }, { left = 1920, top = 0 }, 2560, 1440);
    eq(x, 100); eq(y, 30); eq(w, 800); eq(h, 600);
end);

test('cut: a window half off the screen keeps what is on it; one fully off has none', function ()
    local x, y, w, h = shot.cut({ left = -200, top = 900, width = 800, height = 600 }, { left = 0, top = 0 }, 1920, 1080);
    eq(x, 0); eq(y, 900); eq(w, 600); eq(h, 180);
    eq(shot.cut({ left = 3000, top = 0, width = 800, height = 600 }, { left = 0, top = 0 }, 1920, 1080), nil);
end);

test('file name: Ashita\'s naming, a number when taken', function ()
    local taken = {};
    local f = function (n) return taken[n] == true; end;
    eq(shot.fileName('S\\', 'Natghast', '2026.12.09_002934', f), 'S\\Natghast_2026.12.09_002934.png');
    taken['S\\Natghast_2026.12.09_002934.png'] = true;
    taken['S\\Natghast_2026.12.09_002934-2.png.part'] = true;
    eq(shot.fileName('S\\', 'Natghast', '2026.12.09_002934', f), 'S\\Natghast_2026.12.09_002934-3.png');
    eq(shot.fileName('S\\', '', '2026.12.09_002934', f), 'S\\xihq_2026.12.09_002934.png', 'no character');
end);

test('a shot: grabbed at the next BeginScene, saved off the game\'s thread, renamed when done', function ()
    fresh();
    local got, err;
    assert(shot.take(nil, function (f, e) got, err = f, e; end));
    eq(select(1, shot.take(nil)), false, 'one at a time');
    shot.beginScene(false);
    eq(W.grabbed, nil, 'not a back buffer scene');
    shot.beginScene(true);
    eq(W.grabbed, 'front', 'no XIris: the front buffer');
    eq(W.calls[1], 'gdiplus.dll!GdipSaveImageToFile');
    eq(W.block[1], 4, 'four arguments');
    eq(W.block[2], 0x5000, 'the bitmap');
    -- the block's pointers are cut to 32 bits here (a 64-bit process): the memory is read where it was made
    local function made(n) for _, k in ipairs(W.keep) do if k.n == n then return k.b; end end end
    local part = 'S' .. string.char(92) .. 'Natghast_2026.12.09_002934.png.part';
    local path = ffi.cast('uint16_t*', made((#part + 1) * 2));
    local s = {};
    for i = 0, 200 do if path[i] == 0 then break; end s[#s + 1] = string.char(path[i]); end
    eq(table.concat(s), 'S\\Natghast_2026.12.09_002934.png.part', 'saved under .part first (UTF-16)');
    local clsid = made(16);
    eq(clsid[0], 0x06); eq(clsid[3], 0x55); eq(clsid[15], 0x2E);
    eq(W.block[5], 0, 'no encoder parameters');
    shot.tick();
    eq(got, nil, 'still saving');
    finish(0);   -- Ok
    eq(W.renamed[1], 'S\\Natghast_2026.12.09_002934.png.part>S\\Natghast_2026.12.09_002934.png');
    eq(got, 'S\\Natghast_2026.12.09_002934.png');
    eq(W.disposed, 1, 'bitmap let go');
    eq(#shot.saving, 0);
    assert(shot.take(nil), 'another may be taken');
end);

test('under XIris: the back buffer', function ()
    fresh({ xiris = true });
    shot.take(nil);
    shot.beginScene(true);
    eq(W.grabbed, 'back');
end);

test('asked for: front or back, whatever the renderer', function ()
    fresh({ xiris = true });
    shot.take('front');
    shot.beginScene(true);
    eq(W.grabbed, 'front');
end);

test('a failed grab or save says why, and leaves no file', function ()
    fresh({ grabFails = 'GetFrontBuffer 8876086C' });
    local got, err;
    shot.take(nil, function (f, e) got, err = f, e; end);
    shot.beginScene(true);
    eq(got, nil); eq(err, 'GetFrontBuffer 8876086C');
    eq(#shot.saving, 0);
    fresh();
    shot.take(nil, function (f, e) got, err = f, e; end);
    shot.beginScene(true);
    finish(2);   -- InvalidParameter
    eq(err, 'GdipSaveImageToFile 2');
    eq(W.deleted[1], 'S\\Natghast_2026.12.09_002934.png.part', 'the part deleted');
    eq(#W.renamed, 0);
end);

test('PrintScreen: one shot a press however it is seen; Ashita\'s /screenshot just after is the same press', function ()
    fresh();
    shot.reset();
    local now = 100;
    shot.clock = function () return now; end
    eq(shot.fromKey(), false, 'no press yet');
    eq(shot.press(), true, 'the key message');
    eq(shot.press(), false, 'DirectInput\'s state, the same press');
    eq(shot.fromKey(), true, 'Ashita\'s bind now: dropped');
    now = 101.6;
    eq(shot.fromKey(), false, 'later: a /screenshot of its own');
    shot.beginScene(true);
    finish(0);
    eq(shot.press(), true, 'pressed again');
    shot.clock = os.clock;
end);

test('saved: the file\'s name only, one line each 2 s; those between said after, counted', function ()
    fresh();
    shot.reset();
    local now, said = 100, {};
    shot.clock = function () return now; end
    local was = shot.say;
    shot.say = function (m) said[#said + 1] = m; end
    shot.saved('S\\Natghast_2026.12.09_002934.png');
    eq(said[1], 'Screenshot saved: Natghast_2026.12.09_002934.png');
    now = 100.5; shot.saved('S\\a.png');
    now = 101; shot.saved('S\\b.png');
    shot.tick();
    eq(#said, 1, 'held');
    now = 102.1; shot.tick();
    eq(said[2], 'Screenshots saved: 2 more (last b.png)');
    now = 105; shot.tick();
    eq(#said, 2, 'said once');
    shot.saved('S\\c.png');
    eq(said[3], 'Screenshot saved: c.png');
    shot.say, shot.clock = was, os.clock;
end);

test('hidden a moment ago (Ctrl+Z): its "how to show" line is gone from the shot (a frame later)', function ()
    fresh();
    shot.reset();
    package.loaded['modules.ui.hideall'] = nil;
    local hide = require('modules.ui.hideall');
    hide.say = function () end
    hide.set(true);
    assert(hide.hint() > 0, 'the line is up');
    shot.take(nil);
    eq(hide.hint(), 0, 'taken down');
    shot.beginScene(true);
    eq(W.grabbed, nil, 'not the frame it was in');
    shot.beginScene(true);
    eq(W.grabbed, 'front', 'the next');
    hide.set(false, true);
    fresh();
    shot.take(nil);
    shot.beginScene(true);
    eq(W.grabbed, 'front', 'not hidden: at once');
end);

test('/xihq shot: usage for a word it doesn\'t know', function ()
    fresh();
    local said = {};
    shot.slash({ '/xihq', 'shot', 'now' }, function (m) said[#said + 1] = m; end);
    eq(said[1], 'Usage: /xihq shot');
    eq(shot.wanted, nil);
    shot.slash({ '/xihq', 'shot' }, function (m) said[#said + 1] = m; end);
    assert(shot.wanted ~= nil, 'asked');
    shot.slash({ '/xihq', 'shot' }, function (m) said[#said + 1] = m; end);
    eq(said[2], 'Screenshot: one is being taken.');
end);

-- the folder in test runs: the driver's marker plus a testdrive-shots file naming one
local CFG = 'I\\config\\addons\\xihq\\';
local function files(t)
    local reads = 0;
    return function (path) reads = reads + 1; return t[path]; end, function () return reads; end;
end

test('test folder: none without the marker (players\' saves stay in Ashita\\screenshots)', function ()
    shot.reset();
    local read = files({ [CFG .. 'testdrive-shots'] = 'J:\\shots\\game' });
    eq(shot.testDir('I\\', read, 0), nil);
end);

test('test folder: the marker and a named folder (a trailing backslash added, spaces and \\r trimmed)', function ()
    shot.reset();
    local read = files({ [CFG .. 'testdrive-on'] = '', [CFG .. 'testdrive-shots'] = '  J:\\shots\\game\r' });
    eq(shot.testDir('I\\', read, 0), 'J:\\shots\\game\\');
    shot.reset();
    read = files({ [CFG .. 'testdrive-on'] = 'XIHQ: ...', [CFG .. 'testdrive-shots'] = '/home/u/shots/' });
    eq(shot.testDir('I\\', read, 0), '/home/u/shots/', 'a slash already there kept');
end);

test('test folder: none with the marker alone, or a shots file that names nothing', function ()
    shot.reset();
    eq(shot.testDir('I\\', files({ [CFG .. 'testdrive-on'] = '' }), 0), nil);
    shot.reset();
    eq(shot.testDir('I\\', files({ [CFG .. 'testdrive-on'] = '', [CFG .. 'testdrive-shots'] = '   ' }), 0), nil);
end);

test('test folder: the answer kept for TESTDIR_KEEP seconds, then the files read again', function ()
    shot.reset();
    local t = { [CFG .. 'testdrive-on'] = '', [CFG .. 'testdrive-shots'] = 'J:\\g' };
    local read, reads = files(t);
    eq(shot.testDir('I\\', read, 10), 'J:\\g\\');
    local n = reads();
    t[CFG .. 'testdrive-on'] = nil;   -- the marker removed (/xihq testdrive off)
    eq(shot.testDir('I\\', read, 10 + shot.TESTDIR_KEEP - 0.1), 'J:\\g\\', 'kept');
    eq(reads(), n, 'not read in that time');
    eq(shot.testDir('I\\', read, 10 + shot.TESTDIR_KEEP), nil, 'read again: no marker');
    shot.reset();
end);

return results;
