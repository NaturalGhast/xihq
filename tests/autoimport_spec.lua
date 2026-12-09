-- Tests for the re-import by itself (modules/ui/autoimport): an XIV look from an older importer (its stamp
-- older, or none) imported again once in the world; current or not imported left alone; a failure said once
-- and not tried again until the stamp or the importer changes.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

local imp = require('modules.ui.xivimport');
imp.root = function () return 'X:\\'; end
local ai = require('modules.ui.autoimport');

local files, said, started, status, stamp, imported, exeSize, running, busy;
local function fresh()
    files, said, started = {}, {}, {};
    status, stamp, imported, exeSize, running, busy = { state = 'running' }, 0, true, 1000, false, false;
    ai.root = function () return 'X:\\'; end
    ai.imported = function () return imported; end
    ai.readStamp = function () return stamp; end
    ai.size = function () return exeSize; end
    ai.readFile = function (p) return files[p]; end
    ai.writeFile = function (p, t) files[p] = t; return true; end
    ai.start = function (dir) started[#started + 1] = dir; return true; end
    ai.status = function () return status; end
    ai.running = function () return running; end
    ai.busy = function () return busy; end
    ai.log = function () end
    ai.init({ ui = { xiv_dir = 'C:\\XIV' } }, function (m) said[#said + 1] = m; end);
end

test('decide: older, equal, missing stamp, not imported', function ()
    local base = { imported = true, format = 1, exe = true, key = '1:9' };
    local function d(over)
        local t = {};
        for k, v in pairs(base) do t[k] = v; end
        for k, v in pairs(over) do t[k] = v; end
        return ai.decide(t);
    end
    eq(d({ stamp = 0 }), 'run', 'no stamp (an import before stamps): run');
    eq(d({ stamp = 1 }), 'current', 'equal');
    eq(d({ stamp = 2 }), 'current', 'newer');
    eq(d({ imported = false, stamp = 0 }), 'none', 'not imported: the welcome offers it');
    eq(d({ stamp = 0, failedKey = '1:9' }), 'quiet', 'failed before, same stamp and importer');
    eq(d({ stamp = 0, failedKey = '0:9' }), 'run', 'failed for an older stamp: tried again');
    eq(d({ stamp = 0, failedKey = '1:8' }), 'run', 'a new importer: tried again');
    eq(d({ stamp = 0, exe = false }), 'fail', 'no importer');
    eq(d({ stamp = 0, running = true }), 'wait', 'an import already running');
end);

test('an older import: run from the saved folder once settled, then the look updated and said', function ()
    fresh();
    ai.tick(false);
    eq(#started, 0, 'not before settled with no prompt up');
    ai.tick(true);
    eq(started[1], 'C:\\XIV', 'the XIV folder from the settings');
    eq(ai.state, 'running', 'running');
    ai.tick(true);
    eq(#said, 0, 'nothing said while it runs');
    status = { state = 'done', message = '' };
    ai.tick(false);   -- (followed even with a prompt up)
    eq(said[1], ai.UPDATED, 'one line');
    eq(ai.state, 'done', 'done');
    ai.tick(true);
    eq(#started, 1, 'once');
    eq(#said, 1, 'said once');
end);

test('current or not imported: nothing', function ()
    fresh();
    stamp = ai.FORMAT;   -- (current: what XIHQ wants now)
    ai.tick(true);
    eq(#started, 0, 'current'); eq(ai.state, 'done', 'looked once');
    fresh();
    imported = false;
    ai.tick(true);
    eq(#started, 0, 'not imported'); eq(#said, 0, 'nothing said');
end);

test('a failure: said once, the old import kept, not tried again until the stamp or importer changes', function ()
    fresh();
    ai.tick(true);
    status = { state = 'failed', message = "XIV wasn't found." };
    ai.tick(true);
    eq(said[1], ai.OUTDATED, 'said');
    eq(files[ai.failedFile()], ai.key(), 'kept which try failed');
    -- the next load: same stamp wanted, same importer
    ai.init({ ui = {} }, function (m) said[#said + 1] = m; end);
    ai.tick(true);
    eq(#started, 1, 'not tried again'); eq(#said, 1, 'not said again');
    -- a new importer (another size): tried again
    exeSize = 2000;
    ai.init({ ui = {} }, function (m) said[#said + 1] = m; end);
    ai.tick(true);
    eq(#started, 2, 'tried with the new importer');
    eq(started[2], '', 'no folder saved: the importer finds XIV');
end);

test('no importer, or it will not start: said once', function ()
    fresh();
    exeSize = nil;
    ai.tick(true);
    eq(#started, 0, 'nothing started'); eq(said[1], ai.OUTDATED, 'said');
    fresh();
    ai.start = function () return false, 'antivirus'; end
    ai.tick(true);
    eq(said[1], ai.OUTDATED, 'a start refused: said'); eq(ai.state, 'done', 'done');
end);

test('waits for an import already running', function ()
    fresh();
    running = true;
    ai.tick(true);
    eq(#started, 0, 'waits'); eq(ai.state, nil, 'looks again');
    running = false;
    ai.tick(true);
    eq(#started, 1, 'then runs');
end);

test('a fight or a cutscene: not started in one; the look loaded and said only once out of it', function ()
    fresh();
    busy = true;
    ai.tick(true);
    eq(#started, 0, 'not started while busy');
    busy = false;
    ai.tick(true);
    eq(#started, 1, 'started once free');
    status = { state = 'done', message = '' };
    busy = true;
    ai.tick(true);
    eq(#said, 0, 'held in the fight'); eq(ai.state, 'running', 'still followed');
    busy = false;
    ai.tick(true);
    eq(said[1], ai.UPDATED, 'said once out of it');
end);

-- Through the settings' import itself (modules/ui/xivimport), its launcher and status file stood in for.
local function realImport()
    fresh();
    local T, tk, launches, applied = 1000, 0, 0, 0;
    local st = { text = nil, held = false };
    imp.job, imp.applied, imp.since, imp.launchError, imp.lastError, imp.launched = nil, nil, nil, nil, nil, {};
    imp.exists = function () return true; end
    imp.now = function () return T; end
    imp.tick = function () tk = tk + 1; return tk; end
    imp.readFile = function () return st.text; end
    imp.launch = function () launches = launches + 1; return true; end
    imp.onDone = function () applied = applied + 1; end
    imp.hold = function () return st.held; end
    ai.start = function (d) return imp.start(d); end
    ai.status = function () return imp.status(); end
    ai.running = function () return imp.running(); end
    ai.busy = function () return imp.hold(); end
    return st, function (dt) T = T + (dt or 0); return T; end, function () return launches, applied; end;
end

test('never two at once: a Re-import pressed while the automatic one runs is refused', function ()
    local _, clock, counts = realImport();
    ai.tick(true);
    eq(ai.state, 'running', 'the automatic run');
    eq(imp.press(''), false, 'the button refused');
    eq(tostring(imp.lastError):find('already running', 1, true) ~= nil, true, 'says why');
    clock(5);
    eq((counts()), 1, 'one importer started');
end);

test("a run that never starts: given up after the timeout, one line, the old look kept", function ()
    local _, clock, counts = realImport();
    ai.tick(true);
    clock(30); ai.tick(true);
    eq(#said, 0, 'still waiting at 30 s (a first run may be scanned by an antivirus)');
    clock(31); ai.tick(true);
    eq(said[1], ai.OUTDATED, 'given up: said');
    clock(60); ai.tick(true); ai.tick(true);
    eq(#said, 1, 'once');
    local _, applied = counts();
    eq(applied, 0, 'the old look kept');
end);

test('the look is loaded again only after a finished import, and not in a fight', function ()
    local st, clock, counts = realImport();
    ai.tick(true);
    st.text = 'failed\n' .. clock(3) .. "\nXIV wasn't found.";
    ai.tick(true);
    eq(said[1], ai.OUTDATED, 'failed: said');
    local _, applied = counts();
    eq(applied, 0, 'a failed run: nothing loaded');
    st, clock, counts = realImport();
    ai.tick(true);
    st.text, st.held = 'done\n' .. clock(3) .. '\nok', true;
    ai.tick(true); ai.tick(true);
    _, applied = counts();
    eq(applied, 0, 'done in a fight: held'); eq(#said, 0, 'nothing said yet');
    st.held = false;
    ai.tick(true);
    _, applied = counts();
    eq(applied, 1, 'loaded once out of it'); eq(said[1], ai.UPDATED, 'then said');
end);

test("started off the game's thread: only through xivimport's launcher (lib/update's spawn, lib/offthread)", function ()
    local dir = package.path:match('^(.-)/addon/xihq/%?%.lua');
    local function src(p)
        local f = assert(io.open(dir .. '/addon/xihq/' .. p, 'rb'));
        local t = f:read('*a'); f:close(); return t;
    end
    local a, x, u = src('modules/ui/autoimport.lua'), src('modules/ui/xivimport.lua'), src('lib/update.lua');
    for _, bad in ipairs({ 'io.popen', 'os.execute', 'spawn(', '.launch(', 'CreateProcess' }) do
        eq(a:find(bad, 1, true), nil, 'autoimport starts nothing itself: ' .. bad);
    end
    eq(x:find("require('lib.update').spawn(file", 1, true) ~= nil, true, "xivimport's launch is lib/update's spawn");
    eq(u:match('M%.spawn = function.-\nend'):find("require('lib.offthread')", 1, true) ~= nil, true, 'spawn is off-thread');
end);

test("the stamp XIHQ wants is the importer's FORMAT", function ()
    local dir = package.path:match('^(.-)/addon/xihq/%?%.lua');
    local f = assert(io.open(dir .. '/tools/xivimport/src/main.rs', 'rb'));
    local src = f:read('*a'); f:close();
    eq(tonumber(src:match('pub const FORMAT: u32 = (%d+);')), ai.FORMAT, 'main.rs FORMAT = autoimport.FORMAT');
end);

return results;
