-- Tests for lib/safemode: safe mode (its file, Shift, a load that never settled, an old Ashita), the marker a load
-- keeps until it settles, the no-patches switch, the one line a change that doesn't fit says; and nativehide's and
-- the jump's use of them.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['lib.debug'] = { on = false, log = function () end };
package.loaded['lib.safemode'] = nil;
local sm = require('lib.safemode');

local files, said, clock, shift, versions, me, alive, who;
local DIR = 'C:\\A\\config\\addons\\xihq\\';
local function fresh()
    files, said, clock, shift = {}, {}, 0, false;
    me, alive, who = 7, { [7] = true }, '';
    sm.pid = function () return me; end
    sm.alive = function (p) return alive[p] == true; end
    sm.charName = function () return who; end
    sm.list = function (dir)
        local out = {};
        for p in pairs(files) do
            if p:sub(1, #dir) == dir and not p:sub(#dir + 1):find('\\', 1, true) then out[#out + 1] = p:sub(#dir + 1); end
        end
        return out;
    end
    versions = { interface = 4.3, imgui = 19223 };
    sm.root = function () return 'C:\\A\\'; end
    sm.exists = function (p) return files[p] ~= nil; end
    sm.read = function (p) return files[p]; end
    sm.write = function (p, t, append) files[p] = (append and files[p] or '') .. t; return true; end
    sm.remove = function (p) files[p] = nil; end
    sm.size = function (p) return files[p] and #files[p] or 0; end
    sm.rename = function (a, b) files[b], files[a] = files[a], nil; end
    sm.mkdir = function () end
    sm.clock = function () return clock; end
    sm.shiftHeld = function () return shift; end
    sm.versions = function () return versions; end
    sm.say = function (m) said[#said + 1] = m; end
    sm.reset();
end

test('a plain load: runs, and keeps a marker with its step until it has settled in the world', function ()
    fresh();
    eq(sm.start().active, false);
    eq(files[DIR .. 'loading.7'], 'start');
    sm.step('windows');
    eq(files[DIR .. 'loading.7'], 'windows');
    sm.frame(false);
    eq(files[DIR .. 'loading.7'], 'first frame');
    for _ = 1, 100 do clock = clock + 1; sm.frame(false); end
    eq(files[DIR .. 'loading.7'], 'first frame', 'the title screen does not settle it');
    sm.frame(true);
    eq(files[DIR .. 'loading.7'], 'in the world');
    clock = clock + sm.SETTLE - 1; sm.frame(true);
    eq(files[DIR .. 'loading.7'] ~= nil, true, 'not yet');
    clock = clock + 1; sm.frame(true);
    eq(files[DIR .. 'loading.7'], nil, 'settled');
    eq(sm.settled, true);
    sm.step('later');
    eq(files[DIR .. 'loading.7'], nil, 'no marker after it settled');
    eq(#said, 0, 'nothing said');
    eq((files['C:\\A\\logs\\xihq.log'] or ''):find('load: settled', 1, true) ~= nil, true, 'in the load log');
end);

test('unloaded before it settled: the marker goes', function ()
    fresh();
    sm.start();
    sm.unload();
    eq(files[DIR .. 'loading.7'], nil);
    eq(sm.start().active, false, 'the next load runs');
end);

test('a load that never settled (froze, crashed): the next is in safe mode, and stays so', function ()
    fresh();
    sm.start();
    sm.step('camera and keys');
    -- (the game is gone: no unload)
    sm.reset();
    local s = sm.start();
    eq(s.active, true);
    eq(s.why, 'crash');
    eq(s.last, 'camera and keys');
    eq(files[DIR .. 'loading.7'], nil, 'the marker is gone');
    eq(files[DIR .. 'safe-mode.7'] ~= nil, true, "kept as this game's safe-mode file");
    eq(files[DIR .. 'safe-mode'], nil, "not every game's");
    eq(sm.notice():find('camera and keys', 1, true) ~= nil, true, 'the notice names where it stopped');
    eq(sm.patchesAllowed(), false);
    sm.reset();
    eq(sm.start().why, 'file', 'still safe at the load after');
    sm.setSafe(false);
    eq(files[DIR .. 'safe-mode.7'], nil);
    sm.reset();
    eq(sm.start().active, false, '/xihq safe off: runs again');
end);

test("a dualbox: one game's load is never the other's crash; a game that is gone is", function ()
    fresh();
    alive[8] = true;
    who = 'Natghast';
    sm.start(); sm.step('windows');                 -- game 7 loading, not settled yet
    me = 8; who = 'Petpal'; sm.reset();
    local s = sm.start();                            -- game 8 loads meanwhile (or reloads)
    eq(s.active, false, 'game 7 running: its marker is not a crash of game 8');
    eq(files[DIR .. 'loading.7'], 'windows\nNatghast', "game 7's marker left as it is");
    eq(files[DIR .. 'loading.8'] ~= nil, true, 'game 8 has its own');
    sm.unload();
    eq(files[DIR .. 'loading.7'] ~= nil, true, "game 8's unload leaves game 7's");
    -- game 7 crashes (gone); game 8 (Petpal) reloads: not its crash
    alive[7] = nil; sm.reset();
    eq(sm.start().active, false, "another character's crash");
    eq(files[DIR .. 'loading.7'] ~= nil, true, 'kept for that character');
    sm.unload();
    -- game 7 started again (now 9) with Natghast: its crash
    me, who = 9, 'Natghast'; alive[9] = true; sm.reset();
    s = sm.start();
    eq(s.why, 'crash'); eq(s.last, 'windows');
    eq(files[DIR .. 'loading.7'], nil, 'taken');
    eq(files[DIR .. 'safe-mode.9'] ~= nil, true, 'safe for that game only');
    me, who = 8, 'Petpal'; sm.reset();
    eq(sm.start().active, false, 'game 8 still runs normally');
    sm.unload();
    -- game 9 gone too: its safe mode goes with it; at the title (no character yet) a gone game's marker is taken
    alive[9] = nil; files[DIR .. 'loading.5'] = 'chat\nNatghast';
    me, who = 10, ''; alive[10] = true; sm.reset();
    s = sm.start();
    eq(files[DIR .. 'safe-mode.9'], nil, "a gone game's safe mode removed");
    eq(s.why, 'crash', 'character not known yet: taken'); eq(s.last, 'chat');
end);

test("an earlier XIHQ's marker (one for every game): removed, not taken for a crash", function ()
    fresh();
    files[DIR .. 'loading'] = 'in the world';
    eq(sm.start().active, false);
    eq(files[DIR .. 'loading'], nil);
end);

test('Shift held: safe for this load only', function ()
    fresh();
    shift = true;
    eq(sm.start().why, 'shift');
    eq(files[DIR .. 'safe-mode'], nil);
    eq(files[DIR .. 'safe-mode.7'], nil);
    eq(files[DIR .. 'loading.7'], nil, 'no marker');
    shift = false;
    sm.reset();
    eq(sm.start().active, false);
end);

test('/xihq safe on: the next load is safe', function ()
    fresh();
    sm.start();
    sm.setSafe(true);
    sm.unload();
    sm.reset();
    eq(sm.start().why, 'file');
end);

test('an Ashita before 4.3 (ImGui before 1.92): not run', function ()
    fresh();
    versions = { interface = 4.15, imgui = 18900 };
    eq(sm.start().why, 'ashita');
    eq(sm.notice():find('4.3', 1, true) ~= nil, true);
    versions = { interface = 4.1 };
    eq(sm.start().why, 'ashita', 'no ImGui number: the interface version decides');
    versions = { interface = 4.3 };
    eq(sm.start().active, false);
    sm.unload();
    versions = {};
    eq(sm.start().active, false, "can't be told: runs");
    sm.unload();
    versions = { interface = 4.2, imgui = 19223 };
    eq(sm.start().active, false, 'ImGui 1.92 is what counts');
end);

test('/xihq patches off: no changes to the game\'s code from the next load', function ()
    fresh();
    sm.start();
    eq(sm.patchesAllowed(), true);
    sm.setPatches(false);
    eq(sm.patchesAllowed(), true, 'this load unchanged');
    sm.unload();
    sm.reset();
    sm.start();
    eq(sm.patchesAllowed(), false);
    eq(sm.active, false, 'XIHQ itself runs');
    sm.setPatches(true);
    sm.unload();
    sm.reset();
    sm.start();
    eq(sm.patchesAllowed(), true);
end);

test('a change that does not fit: one line a feature', function ()
    fresh();
    sm.start();
    sm.mismatch('Camera collision', 'this game build differs');
    sm.mismatch('Camera collision', 'this game build differs');
    sm.mismatch('Hiding the game\'s menus', 'this game build differs (arrow)');
    eq(#said, 2);
    eq(said[1], 'Camera collision off: this game build differs.');
end);

test('the load log is kept short', function ()
    fresh();
    files['C:\\A\\logs\\xihq.log'] = ('x'):rep(sm.LOG_MAX + 1);
    sm.start();
    eq(#files['C:\\A\\logs\\xihq.old.log'], sm.LOG_MAX + 1, 'the old one moved aside');
    eq(#files['C:\\A\\logs\\xihq.log'] < 1000, true);
end);

test('something risky after the load settled (an add-on unloaded): a hang there makes the next load safe', function ()
    fresh();
    sm.start();
    sm.frame(true); clock = clock + sm.SETTLE; sm.frame(true);
    eq(files[DIR .. 'loading.7'], nil, 'settled');
    sm.mark('/addon unload tparty');
    eq(files[DIR .. 'loading.7'], '/addon unload tparty');
    sm.clear();
    eq(files[DIR .. 'loading.7'], nil, 'came through: gone');
    sm.mark('/addon unload distance');
    -- (the game hangs: no clear, no unload)
    sm.reset();
    local s = sm.start();
    eq(s.why, 'crash');
    eq(sm.notice():find('/addon unload distance', 1, true) ~= nil, true, sm.notice());
end);

test('risky before the load settled: the step comes back after it', function ()
    fresh();
    sm.start();
    sm.step('windows');
    sm.mark('/addon unload xiui');
    sm.clear();
    eq(files[DIR .. 'loading.7'], 'windows');
    sm.mark('/addon unload xiui');
    sm.unload();
    eq(files[DIR .. 'loading.7'], nil, 'unloaded on purpose: gone');
end);

-- ---------------------------------------------------------------- nativehide

package.loaded['lib.nativehide'] = nil;
local hide = require('lib.nativehide');

test('nativehide: patches off, nothing looked for or changed', function ()
    fresh();
    local looked = 0;
    hide.find = function () looked = looked + 1; return 0; end
    hide.patchesAllowed = function () return false; end
    hide.ready = nil;
    eq(hide.setup(), false);
    eq(looked, 0);
end);

test('nativehide: another game build, one line for all its parts, nothing written', function ()
    fresh();
    local lines = {};
    hide.find = function () return 0; end
    hide.patchesAllowed = function () return true; end
    hide.mismatch = function (f, why) lines[#lines + 1] = f .. ': ' .. why; end
    hide.ready = nil;
    eq(hide.setup(), false);
    eq(#lines, 1);
    eq(lines[1]:find('menus, arrow, compass, choice sounds', 1, true) ~= nil, true, lines[1]);
    eq(hide.draw, nil);
end);

test('nativehide: a menu draw left hooked by an earlier load is looked for too (its call where the mov was)', function ()
    fresh();
    local asked = {};
    hide.find = function (sig) asked[#asked + 1] = sig; return 0; end
    hide.patchesAllowed = function () return true; end
    hide.mismatch = function () end
    hide.ready = nil;
    hide.setup();
    local h, d = hide.SIG_DRAW_HOOKED, hide.SIG_DRAW;
    eq(#h, #d);
    eq(h:sub(2 * hide.DRAW_HOOK + 1, 2 * hide.DRAW_HOOK + 2), 'E8', 'a call at +0x1E');
    eq(d:sub(2 * hide.DRAW_HOOK + 1, 2 * hide.DRAW_HOOK + 2), 'A1', 'the mov it replaced');
    eq(h:sub(1, 2 * hide.DRAW_HOOK) .. h:sub(2 * hide.DRAW_HOOK + 3), d:sub(1, 2 * hide.DRAW_HOOK) .. d:sub(2 * hide.DRAW_HOOK + 3), 'the rest the same');
    local both = false;
    for k = 1, #asked - 1 do if asked[k] == d and asked[k + 1] == h then both = true; end end
    eq(both, true, 'not found as it was: looked for as left hooked');
end);

test('nativehide: one part not found (the compass) names only it; the menus not found name it all', function ()
    local f, why = hide.missLine({ 'compass' });
    eq(f, "Hiding the game's compass"); eq(why, 'this game build differs');
    f, why = hide.missLine({ 'menus', 'compass' });
    eq(f, "Hiding the game's menus"); eq(why, 'this game build differs (menus, compass)');
end);

-- ---------------------------------------------------------------- the jump's landing test

test('jump: patches off, the landing test is not asked; an unreadable FFXiMain is not read', function ()
    fresh();
    package.loaded['modules.jump.probe'] = nil;
    local okP, probe = pcall(require, 'modules.jump.probe');
    if not okP then error('probe: ' .. tostring(probe)); end
    probe.patchesAllowed = function () return false; end
    local fn, why = probe.fallTest();
    eq(fn, nil);
    eq(why, 'patches off');
    probe.patchesAllowed = function () return true; end
    local lines = {};
    probe.mismatch = function (f) lines[#lines + 1] = f; end
    probe.moduleBase = function () return 0x10000000; end
    probe.readable = function () return false; end
    fn, why = probe.fallTest();
    eq(fn, nil);
    eq(why:find('not readable', 1, true) ~= nil, true, why);
    eq(#lines, 1, 'said');
end);

return results;
