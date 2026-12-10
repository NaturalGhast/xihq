-- Tests for lib/update: version order, picking a release from GitHub's list, the checksum and zip checks, the swap
-- and its undo, rollback, and the check -> download -> install flow with the program and the files stood in for
-- (no network, no processes).
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

package.loaded['lib.update'] = nil;
local up = require('lib.update');
local realSpawn, realPoll, realKill, realClose = up.spawn, up.poll, up.kill, up.close;

-- ---------------------------------------------------------------- versions

test('versions: numbers compare as numbers, a v is ignored, missing parts are 0', function ()
    eq(up.compare('0.9.1', '0.9.0'), 1);
    eq(up.compare('0.9.0', '0.9.1'), -1);
    eq(up.compare('0.10.0', '0.9.9'), 1, '10 > 9');
    eq(up.compare('v1.0.0', '1.0.0'), 0);
    eq(up.compare('1.0', '1.0.0'), 0);
    eq(up.compare('1.0.0.1', '1.0.0'), 1);
end);

test('versions: a pre-release is below its release; pre-release parts in order', function ()
    eq(up.compare('0.9.1-beta', '0.9.1'), -1);
    eq(up.compare('0.9.1', '0.9.1-beta'), 1);
    eq(up.compare('0.9.1-beta', '0.9.0'), 1);
    eq(up.compare('0.9.1-beta.2', '0.9.1-beta.10'), -1, 'numbers as numbers');
    eq(up.compare('0.9.1-alpha', '0.9.1-beta'), -1);
    eq(up.compare('0.9.1-beta', '0.9.1-beta.1'), -1, 'fewer parts first');
    eq(up.compare('0.9.1-1', '0.9.1-beta'), -1, 'numbers before words');
end);

test('versions: junk is below anything real', function ()
    eq(up.parseVersion('banana'), nil);
    eq(up.parseVersion('1..2'), nil);
    eq(up.compare('banana', '0.0.1'), -1);
    eq(up.compare('0.0.1', ''), 1);
end);

-- ---------------------------------------------------------------- picking

local BASE = 'https://github.com/NaturalGhast/xihq/releases/download/';
local function rel(tag, opts)
    opts = opts or {};
    local ver = tag:gsub('^v', '');
    local assets = {};
    if not opts.nozip then assets[#assets + 1] = { name = 'xihq-' .. ver .. '.zip', browser_download_url = (opts.base or BASE) .. tag .. '/xihq-' .. ver .. '.zip' }; end
    if not opts.nosha then assets[#assets + 1] = { name = 'xihq-' .. ver .. '.zip.sha256', browser_download_url = BASE .. tag .. '/xihq-' .. ver .. '.zip.sha256' }; end
    return { tag_name = tag, name = 'XI:HQ ' .. ver, prerelease = opts.pre == true, draft = opts.draft == true, assets = assets };
end

test('pick: the newest above the current one', function ()
    local r = up.pick({ rel('v0.9.0', { pre = true }), rel('v0.9.2'), rel('v0.9.1') }, '0.9.0', true);
    eq(r.version, '0.9.2');
    eq(r.zip, BASE .. 'v0.9.2/xihq-0.9.2.zip');
    eq(r.sha, BASE .. 'v0.9.2/xihq-0.9.2.zip.sha256');
end);

test('pick: nothing newer -> nil; the same version is not an update', function ()
    eq(up.pick({ rel('v0.9.0', { pre = true }) }, '0.9.0', true), nil);
    eq(up.pick({}, '0.9.0', true), nil);
    eq(up.pick(nil, '0.9.0', true), nil);
    eq(up.pick({ message = 'Not Found' }, '0.9.0', true), nil, 'an error object');
end);

test('pick: pre-releases only when asked; drafts never', function ()
    local list = { rel('v0.9.2', { pre = true }), rel('v0.9.1'), rel('v0.9.3', { draft = true }) };
    eq(up.pick(list, '0.9.0', true).version, '0.9.2');
    eq(up.pick(list, '0.9.0', false).version, '0.9.1');
    eq(up.pick({ rel('v0.9.2', { pre = true }) }, '0.9.0', false), nil);
end);

test('pick: a release without both files, or with files elsewhere, is passed over', function ()
    eq(up.pick({ rel('v0.9.2', { nosha = true }), rel('v0.9.1') }, '0.9.0', true).version, '0.9.1');
    eq(up.pick({ rel('v0.9.2', { nozip = true }) }, '0.9.0', true), nil);
    eq(up.pick({ rel('v0.9.2', { base = 'https://evil.example/' }) }, '0.9.0', true), nil);
    eq(up.pick({ rel('v0.9.2', { base = BASE .. '" --x ' }) }, '0.9.0', true), nil, 'no quotes or spaces');
end);

-- ---------------------------------------------------------------- checks

local H = ('ab'):rep(32);
test('hash: the .sha256 file against what the program measured', function ()
    eq(up.hashOk(H .. '  xihq-0.9.1.zip\r\n', H), true);
    eq(up.hashOk(H:upper() .. '  xihq-0.9.1.zip', H), true, 'case');
    eq(up.hashOk('\239\187\191' .. H, H), true, 'a BOM');
    eq(up.hashOk(H, ('cd'):rep(32)), false, 'differs');
    eq(up.hashOk('', H), false);
    eq(up.hashOk(nil, H), false);
    eq(up.hashOk(H:sub(1, 60), H:sub(1, 60)), false, 'too short');
end);

test('staged: needs xihq.lua, the program, and the version asked for', function ()
    local files = { 'lib/a.lua', 'tools/xihq-xivimport.exe', 'xihq.lua' };
    eq(up.checkStaged(files, "addon.version = '0.9.1';", '0.9.1'), true);
    local ok, why = up.checkStaged({ 'xihq.lua' }, "addon.version = '0.9.1';", '0.9.1');
    eq(ok, false); eq(why, 'the zip has no tools/xihq-xivimport.exe');
    ok, why = up.checkStaged(files, "addon.version = '0.9.0';", '0.9.1');
    eq(ok, false); eq(why, 'the zip holds 0.9.0, not 0.9.1');
    eq(up.checkStaged(files, 'nothing', '0.9.1'), false);
    eq(up.checkStaged({}, '', '0.9.1'), false);
end);

test('lists: lines, back to forward slashes; nothing that climbs out', function ()
    local l = up.parseList('xihq.lua\r\nlib\\a.lua\n\n../evil.lua\nC:/x.lua\n/abs.lua\n');
    eq(#l, 2); eq(l[1], 'xihq.lua'); eq(l[2], 'lib/a.lua');
end);

test('status and failures in words', function ()
    local st = up.parseStatus('failed\n123\nrate 0\n');
    eq(st.state, 'failed'); eq(st.message, 'rate 0');
    eq(up.why({ message = 'net dns error' }), 'no connection to GitHub.');
    eq(up.why({ message = 'http 404' }), 'GitHub answered 404.');
    eq(up.why({ message = 'rate 0' }), "GitHub's limit reached.");
    eq(up.why({ message = 'hash x y' }):find('checksum') ~= nil, true);
    eq(up.why(nil, 3), 'the updater stopped (exit 3).');
end);

-- ---------------------------------------------------------------- files stood in for

local files, said, reloads, spawned, procs, clock, now, busy, importing, failRename;
local loadedDll, pid = nil, '100';   -- the DLL the game has loaded (its path), the game's process
local ROOT = 'C:\\A\\';
local ADDON, WORK = ROOT .. 'addons\\xihq\\', ROOT .. 'addons\\xihq-update\\';
local function fresh()
    files, said, reloads, spawned, procs, clock, now, busy, importing, failRename = {}, {}, 0, {}, {}, 0, 1000000, false, false, nil;
    loadedDll, pid = nil, '100';
    up.root = function () return ROOT; end
    up.fs = {
        exists = function (p)
            if files[p] then return true; end
            local pre = p .. '\\';
            for k in pairs(files) do if k:sub(1, #pre) == pre then return true; end end
            return false;
        end,
        read = function (p) return files[p]; end,
        write = function (p, t) files[p] = t; return true; end,
        remove = function (p) local had = files[p] ~= nil; files[p] = nil; return had; end,
        rename = function (a, b)
            if failRename and a:find(failRename, 1, true) then return false; end
            if files[b] then return false; end
            if files[a] then files[b], files[a] = files[a], nil; return true; end
            -- a folder: everything under it
            local pre, moved = a .. '\\', false;
            for k in pairs(files) do
                if k:sub(1, #pre) == pre then files[b .. '\\' .. k:sub(#pre + 1)], files[k] = files[k], nil; moved = true; end
            end
            return moved;
        end,
        mkdirs = function () end,
    };
    up.clock = function () return clock; end
    up.now = function () return now; end
    up.say = function (m) said[#said + 1] = m; end
    up.reload = function () reloads = reloads + 1; end
    up.busy = function () return busy; end
    up.importing = function () return importing; end
    up.dllLoaded = function (p) return loadedDll ~= nil and p == loadedDll; end
    up.pid = function () return pid; end
    up.spawn = function (program, args)
        spawned[#spawned + 1] = { program = program, args = args };
        local h = { n = #spawned };
        procs[h] = 'running';
        return h;
    end
    up.poll = function (h) local c = procs[h]; if c == 'running' then return nil; end return c; end
    up.kill = function (h) procs[h] = 1; end
    up.close = function () end
    up.decode = function (t) return load('return ' .. t)(); end   -- the "JSON" here is a Lua table
    files[ADDON .. 'tools\\xihq-xivimport.exe'] = 'exe-0.9.0';
    files[ADDON .. 'xihq.lua'] = "addon.version = '0.9.0';";
    files[ADDON .. 'lib\\a.lua'] = 'a-0.9.0';
    files[ADDON .. 'lib\\old.lua'] = 'old-0.9.0';
    files[ROOT .. 'config\\addons\\xihq\\settings.lua'] = 'mine';
end
local function said_has(s)
    for _, m in ipairs(said) do if m:find(s, 1, true) then return true; end end
    return false;
end
-- the program finishing: its status file, and anything else it wrote
local function finish(code, state, msg, extra)
    local h; for k, v in pairs(procs) do if v == 'running' then h = k; end end
    files[WORK .. 'status.txt'] = ('%s\n%d\n%s'):format(state, now, msg);
    for k, v in pairs(extra or {}) do files[k] = v; end
    procs[h] = code;
    clock = clock + 1;
    up.tick();
end
local RELEASES = ([[{ { tag_name = 'v0.9.1', prerelease = true, assets = {
    { name = 'xihq-0.9.1.zip', browser_download_url = '%sv0.9.1/xihq-0.9.1.zip' },
    { name = 'xihq-0.9.1.zip.sha256', browser_download_url = '%sv0.9.1/xihq-0.9.1.zip.sha256' } } },
  { tag_name = 'v0.9.0', prerelease = true, assets = {} } }]]):format(BASE, BASE);
local function staged091()
    return {
        [WORK .. 'download\\update.zip.sha256'] = H .. '  xihq-0.9.1.zip\n',
        [WORK .. 'staging.txt'] = 'lib/a.lua\nlib/new.lua\ntools/xihq-xivimport.exe\nxihq.lua\n',
        [WORK .. 'current.txt'] = 'lib/a.lua\nlib/old.lua\ntools/xihq-xivimport.exe\nxihq.lua\n',
        [WORK .. 'staging\\xihq.lua'] = "addon.version = '0.9.1';",
        [WORK .. 'staging\\lib\\a.lua'] = 'a-0.9.1',
        [WORK .. 'staging\\lib\\new.lua'] = 'new-0.9.1',
        [WORK .. 'staging\\tools\\xihq-xivimport.exe'] = 'exe-0.9.1',
    };
end

-- ---------------------------------------------------------------- the swap

test('swap: old files out, new ones in; a file in the way goes out too', function ()
    fresh();
    files[WORK .. 'st\\xihq.lua'], files[WORK .. 'st\\lib\\new.lua'] = 'x-new', 'n-new';
    local ok, out = up.swap(ADDON, { 'xihq.lua' }, WORK .. 'st\\', { 'xihq.lua', 'lib/new.lua' }, WORK .. 'bk\\');
    eq(ok, true);
    eq(files[ADDON .. 'xihq.lua'], 'x-new');
    eq(files[ADDON .. 'lib\\new.lua'], 'n-new');
    eq(files[WORK .. 'bk\\xihq.lua'], "addon.version = '0.9.0';");
    eq(#out, 1);
end);

test('swap: a file that will not move puts everything back', function ()
    fresh();
    files[WORK .. 'st\\xihq.lua'], files[WORK .. 'st\\tools\\xihq-xivimport.exe'] = 'x-new', 'exe-new';
    failRename = 'st\\tools';
    local ok, bad = up.swap(ADDON, { 'lib/a.lua', 'lib/old.lua', 'tools/xihq-xivimport.exe', 'xihq.lua' },
        WORK .. 'st\\', { 'xihq.lua', 'tools/xihq-xivimport.exe' }, WORK .. 'bk\\');
    eq(ok, false); eq(bad, 'tools/xihq-xivimport.exe');
    eq(files[ADDON .. 'xihq.lua'], "addon.version = '0.9.0';", 'old one back');
    eq(files[ADDON .. 'tools\\xihq-xivimport.exe'], 'exe-0.9.0');
    eq(files[ADDON .. 'lib\\old.lua'], 'old-0.9.0');
    eq(files[WORK .. 'st\\xihq.lua'], 'x-new', 'new one back in staging');
    eq(files[WORK .. 'bk\\xihq.lua'], nil);
end);

test('swap: the program in use (old one would not move): nothing changes', function ()
    fresh();
    files[WORK .. 'st\\xihq.lua'] = 'x-new';
    failRename = ADDON .. 'tools';
    local ok = up.swap(ADDON, { 'xihq.lua', 'tools/xihq-xivimport.exe' }, WORK .. 'st\\', { 'xihq.lua' }, WORK .. 'bk\\');
    eq(ok, false);
    eq(files[ADDON .. 'xihq.lua'], "addon.version = '0.9.0';");
end);

-- ---------------------------------------------------------------- the whole flow

test('load: checks once, a while after load, then not again that day', function ()
    fresh();
    up.init({ check = true, prerelease = true }, '0.9.0');
    up.tick();
    eq(#spawned, 0, 'not straight away');
    clock = up.DELAY; up.tick();
    eq(#spawned, 1);
    local a = spawned[1].args;
    eq(spawned[1].program, ADDON .. 'tools\\xihq-xivimport.exe');
    eq(a[3], '--update'); eq(a[4], 'check');
    eq(a[5], 'https://api.github.com/repos/NaturalGhast/xihq/releases?per_page=10', 'all releases, not latest');
    clock = clock + 1; up.tick();
    finish(0, 'done', '200', { [WORK .. 'releases.json'] = RELEASES });
    eq(up.available.version, '0.9.1');
    eq(said[1], '0.9.1 is out. /xihq update to install.');
    eq(#said, 1);
    -- reload the same day: no check, no line, the mark kept
    up.init({ check = true, prerelease = true }, '0.9.0');
    clock = clock + 100; up.tick();
    eq(#spawned, 1, 'not the same day');
    eq(up.available.version, '0.9.1');
    now = now + up.DAY; up.tick();
    eq(#spawned, 2, 'next day');
    finish(0, 'done', '200', { [WORK .. 'releases.json'] = RELEASES });
    eq(#said, 1, 'told once per version');
end);

test('load: checking off: never runs', function ()
    fresh();
    up.init({ check = false }, '0.9.0');
    clock = 1000; up.tick();
    eq(#spawned, 0);
end);

test('check: no network, rate limit, a broken answer, a hang: said only when asked, retried later', function ()
    fresh();
    up.init({ check = true, prerelease = true }, '0.9.0');
    clock = up.DELAY; up.tick();
    finish(1, 'failed', 'net dns error');
    eq(#said, 0, 'quiet when automatic');
    eq(up.state.next, now + 3600, 'an hour later');
    up.check(true);
    finish(1, 'failed', 'rate ' .. (now + 600));
    eq(said_has("GitHub's limit reached"), true);
    eq(up.state.next, now + 660);
    up.check(true);
    finish(0, 'done', '200', { [WORK .. 'releases.json'] = 'not json(' });
    eq(said_has("answer could not be read"), true);
    up.check(true);
    clock = clock + up.LIMIT.check + 1; up.tick();
    eq(up.job, nil, 'stopped');
    eq(said_has('no connection'), true);
    up.check(true);
    finish(0, 'done', '200', { [WORK .. 'releases.json'] = '{}' });
    eq(said_has('Up to date (0.9.0).'), true);
end);

test('install: downloads, checks, swaps, keeps a backup, reloads; settings untouched', function ()
    fresh();
    up.init({ check = true, prerelease = true }, '0.9.0');
    up.slash({ '/xihq', 'update' });
    eq(spawned[1].args[4], 'check');
    finish(0, 'done', '200', { [WORK .. 'releases.json'] = RELEASES });
    eq(spawned[2].args[4], 'fetch');
    eq(spawned[2].args[5], BASE .. 'v0.9.1/xihq-0.9.1.zip');
    eq(spawned[2].args[7], 'C:\\A\\addons\\xihq-update', 'no trailing backslash (it would escape the quote)');
    eq(spawned[2].args[8], 'C:\\A\\addons\\xihq');
    finish(0, 'done', H, staged091());
    eq(reloads, 1);
    eq(files[ADDON .. 'xihq.lua'], "addon.version = '0.9.1';");
    eq(files[ADDON .. 'lib\\a.lua'], 'a-0.9.1');
    eq(files[ADDON .. 'lib\\new.lua'], 'new-0.9.1');
    eq(files[ADDON .. 'tools\\xihq-xivimport.exe'], 'exe-0.9.1');
    eq(files[ADDON .. 'lib\\old.lua'], nil, 'gone from the add-on');
    local bk = WORK .. up.state.backup_dir .. '\\';
    eq(files[bk .. 'lib\\old.lua'], 'old-0.9.0', 'kept in the backup');
    eq(files[bk .. 'xihq.lua'], "addon.version = '0.9.0';");
    eq(files[ROOT .. 'config\\addons\\xihq\\settings.lua'], 'mine');
    eq(up.state.backup, '0.9.0'); eq(up.state.installed, '0.9.1');
    eq(said_has('Updating to 0.9.1. Reloading.'), true);
    -- the reload: one line
    said = {};
    up.init({ check = true }, '0.9.1');
    eq(said[1], 'Updated 0.9.0 -> 0.9.1. /xihq update rollback to undo.');
    eq(files[WORK .. 'updated.txt'], nil);
end);

test('install: a checksum that differs, or a zip without its files: nothing changes', function ()
    fresh();
    up.init({ check = true, prerelease = true }, '0.9.0');
    up.slash({ '/xihq', 'update' });
    finish(0, 'done', '200', { [WORK .. 'releases.json'] = RELEASES });
    finish(0, 'done', ('cd'):rep(32), staged091());
    eq(reloads, 0);
    eq(said_has('checksum differs'), true);
    eq(files[ADDON .. 'xihq.lua'], "addon.version = '0.9.0';");
    -- the program's own hash check failing
    up.slash({ '/xihq', 'update' });
    finish(1, 'failed', 'hash ' .. ('cd'):rep(32) .. ' ' .. H);
    eq(reloads, 0);
    -- a zip missing the program
    up.slash({ '/xihq', 'update' });
    local s = staged091();
    s[WORK .. 'staging.txt'] = 'lib/a.lua\nxihq.lua\n';
    finish(0, 'done', H, s);
    eq(said_has('the zip has no tools/xihq-xivimport.exe. Nothing changed.'), true);
    eq(files[ADDON .. 'xihq.lua'], "addon.version = '0.9.0';");
    eq(reloads, 0);
end);

test('install: not while an import runs; the updater missing says so', function ()
    fresh();
    up.init({ check = true, prerelease = true }, '0.9.0');
    up.available = up.pick(up.decode(RELEASES), '0.9.0', true);
    importing = true;
    up.slash({ '/xihq', 'update' });
    eq(#spawned, 0);
    eq(said_has('an import is running'), true);
    importing = false;
    files[ADDON .. 'tools\\xihq-xivimport.exe'] = nil;
    up.slash({ '/xihq', 'update' });
    eq(#spawned, 0);
    eq(said_has('the updater is missing'), true);
end);

test('auto: installs by itself, but not in a fight', function ()
    fresh();
    up.init({ check = true, prerelease = true, auto = true }, '0.9.0');
    clock = up.DELAY; up.tick();
    finish(0, 'done', '200', { [WORK .. 'releases.json'] = RELEASES });
    eq(spawned[2].args[4], 'fetch');
    busy = true;
    finish(0, 'done', H, staged091());
    clock = clock + 5; up.tick();
    eq(reloads, 0, 'waits');
    busy = false; up.tick();
    eq(reloads, 1);
    eq(files[ADDON .. 'xihq.lua'], "addon.version = '0.9.1';");
end);

test('auto: pre-releases off: a beta is not offered', function ()
    fresh();
    up.init({ check = true, prerelease = false, auto = true }, '0.9.0');
    clock = up.DELAY; up.tick();
    finish(0, 'done', '200', { [WORK .. 'releases.json'] = RELEASES });
    eq(#spawned, 1);
    eq(up.available, nil);
end);

test('rollback: the backup back in, the newer one kept, and not put back by itself', function ()
    fresh();
    up.init({ check = true, prerelease = true, auto = true }, '0.9.0');
    up.slash({ '/xihq', 'update' });
    finish(0, 'done', '200', { [WORK .. 'releases.json'] = RELEASES });
    finish(0, 'done', H, staged091());
    eq(files[ADDON .. 'xihq.lua'], "addon.version = '0.9.1';");
    up.init({ check = true, prerelease = true, auto = true }, '0.9.1');
    said = {};
    up.slash({ '/xihq', 'update', 'rollback' });
    eq(reloads, 2);
    eq(files[ADDON .. 'xihq.lua'], "addon.version = '0.9.0';");
    eq(files[ADDON .. 'lib\\old.lua'], 'old-0.9.0');
    eq(files[ADDON .. 'lib\\new.lua'], nil);
    eq(files[ADDON .. 'tools\\xihq-xivimport.exe'], 'exe-0.9.0');
    eq(up.state.backup, '0.9.1');
    eq(files[WORK .. up.state.backup_dir .. '\\lib\\new.lua'], 'new-0.9.1');
    eq(said_has('Rolling back to 0.9.0'), true);
    -- next day, auto on: 0.9.1 is offered, not installed
    up.init({ check = true, prerelease = true, auto = true }, '0.9.0');
    eq(said_has('Back on 0.9.0.'), true);
    now = now + up.DAY; clock = clock + up.DELAY; up.tick();
    local n = #spawned;
    finish(0, 'done', '200', { [WORK .. 'releases.json'] = RELEASES });
    eq(#spawned, n, 'no download');
    eq(up.available.version, '0.9.1');
    -- and rolling back again swaps forward
    up.slash({ '/xihq', 'update', 'rollback' });
    eq(files[ADDON .. 'xihq.lua'], "addon.version = '0.9.1';");
end);

test('rollback: nothing kept says so; in safe mode it asks for a reload instead', function ()
    fresh();
    up.init({ check = true }, '0.9.0');
    eq(up.rollback(), false);
    eq(said_has('no earlier version kept'), true);
    up.slash({ '/xihq', 'update' });
    finish(0, 'done', '200', { [WORK .. 'releases.json'] = RELEASES });
    finish(0, 'done', H, staged091());
    -- safe mode: XIHQ didn't load, so nothing is in memory but the files
    up.state, up.settings, up.current = {}, nil, '0.0.0';
    said = {};
    eq(up.rollback(true), true, 'state read from the file');
    eq(files[ADDON .. 'xihq.lua'], "addon.version = '0.9.0';");
    eq(reloads, 1, 'no reload in safe mode');
    eq(said[#said], 'Rolled back to 0.9.0. /addon reload xihq');
end);

test('slash: switches and the usage line', function ()
    fresh();
    local s, saved = { check = true }, 0;
    up.init(s, '0.9.0', nil, function () saved = saved + 1; end);
    up.say = function (m) said[#said + 1] = m; end
    up.slash({ '/xihq', 'update', 'auto', 'on' });
    eq(s.auto, true); eq(saved, 1);
    up.slash({ '/xihq', 'update', 'beta', 'off' });
    eq(s.prerelease, false);
    up.slash({ '/xihq', 'update', 'daily', 'off' });
    eq(s.check, false);
    up.slash({ '/xihq', 'update', 'what' });
    eq(said_has('Usage: /xihq update'), true);
end);

-- ---------------------------------------------------------------- the program started off the game's thread

-- lib/offthread stood in: memory is Lua's, the call never runs by itself
local function fakeOt()
    local ffi = require('ffi');
    local ot = { keep = {}, calls = {}, freed = 0 };
    function ot.new() return { mem = {} }; end
    function ot.mem(job, n) local b = ffi.new('uint8_t[?]', n); ot.keep[#ot.keep + 1] = b; return ffi.cast('void*', b); end
    function ot.str(job, s) local b = ffi.new('char[?]', #s + 1, s); ot.keep[#ot.keep + 1] = b; return ffi.cast('void*', b); end
    function ot.go(job, dll, name, args)
        ot.calls[#ot.calls + 1] = { dll = dll, name = name, args = args };
        job.running = true;
        return true;
    end
    function ot.result(job) if job.running then return nil; end return job.r, job.err; end
    function ot.free() ot.freed = ot.freed + 1; end
    return ot;
end
local function withOt(fn)
    local was = package.loaded['lib.offthread'];
    local ot = fakeOt();
    package.loaded['lib.offthread'] = ot;
    local ok, err = pcall(fn, ot);
    package.loaded['lib.offthread'] = was;
    if not ok then error(err, 0); end
end

test('spawn: CreateProcessA goes to a thread of its own; while Windows starts it, nothing waits', function ()
    withOt(function (ot)
        local ffi = require('ffi');
        local h = realSpawn('C:/p.exe', { '--update', 'a b' });
        eq(#ot.calls, 1);
        local c = ot.calls[1];
        eq(c.dll, 'kernel32.dll'); eq(c.name, 'CreateProcessA'); eq(#c.args, 10);
        eq(ffi.string(c.args[1]), 'C:/p.exe');
        eq(ffi.string(c.args[2]), '"C:/p.exe" "--update" "a b"');
        eq(c.args[6], 0x08000000, 'CREATE_NO_WINDOW');
        local si = ffi.cast('xihq_up_SI*', c.args[9]);
        eq(si.cb, ffi.sizeof('xihq_up_SI')); eq(si.flags, 1); eq(si.show, 0, 'SW_HIDE');
        eq(up.starting(h), true);
        eq(realPoll(h), nil, 'still starting');
        realKill(h);
        eq(h.killed, true, 'stopped once it has started');
        realClose(h);
        eq(ot.freed, 1);
        eq(up.starting(h), false);
    end);
end);

test('spawn: a string is the rest of the command line as it is', function ()
    withOt(function (ot)
        local ffi = require('ffi');
        realSpawn('C:/p.exe', '--status "C:/s.txt" --detect');
        eq(ffi.string(ot.calls[1].args[2]), '"C:/p.exe" --status "C:/s.txt" --detect');
    end);
end);

test('poll: a program Windows would not start answers NOT_STARTED, with its error', function ()
    withOt(function (ot)
        local h = realSpawn('C:/p.exe', {});
        h.job.running, h.job.r, h.job.err = false, 0, 2;
        eq(realPoll(h), up.NOT_STARTED);
        eq(h.err, 2);
        eq(ot.freed, 1);
        eq(realPoll(h), up.NOT_STARTED, 'and stays so');
        realClose(h);
    end);
end);

test('install: Windows holding the updater (an antivirus) times out with a way out, not a frozen game', function ()
    fresh();
    up.spawn = function (program, args)
        spawned[#spawned + 1] = { program = program, args = args };
        local h = { n = #spawned, job = {} };   -- still being started
        procs[h] = 'running';
        return h;
    end
    up.init({ check = true, prerelease = true }, '0.9.0');
    up.slash({ '/xihq', 'update' });
    eq(said[#said], 'Checking for updates...', 'said straight away');
    clock = clock + up.LIMIT.start - 1; up.tick();
    eq(up.job ~= nil, true, 'still waiting');
    clock = clock + 2; up.tick();
    eq(up.job, nil);
    eq(said[#said], "Update failed: the updater didn't start in time (antivirus?). Download the zip from GitHub instead.");
end);

test('install: an updater Windows would not start is said, with a way out', function ()
    fresh();
    up.init({ check = true, prerelease = true }, '0.9.0');
    up.slash({ '/xihq', 'update' });
    local h; for k in pairs(procs) do h = k; end
    procs[h] = up.NOT_STARTED;
    clock = clock + 1; up.tick();
    eq(said[#said], "Update failed: the updater didn't start (antivirus?). Download the zip from GitHub instead.");
end);

test('install: a failed download says to get the zip', function ()
    fresh();
    up.init({ check = true, prerelease = true }, '0.9.0');
    up.slash({ '/xihq', 'update' });
    finish(0, 'done', '200', { [WORK .. 'releases.json'] = RELEASES });
    finish(1, 'failed', 'net timed out');
    eq(said[#said], 'Update failed: no connection to GitHub. Download the zip from GitHub instead.');
    eq(reloads, 0);
end);

test('XIV import: started off the game thread; one Windows will not start is a failure', function ()
    package.loaded['modules.ui.xivimport'] = nil;
    local imp = require('modules.ui.xivimport');
    fresh();
    local t = 100;
    imp.root = function () return ROOT; end
    imp.now = function () return t; end
    imp.tick = function () return t; end
    imp.readFile = function () return nil; end
    imp.exists = function () return true; end
    imp.program = function () return 'C:/x/imp.exe'; end
    eq(imp.start(''), true);
    eq(spawned[1].program, 'C:/x/imp.exe');
    eq(spawned[1].args:find('--status', 1, true) ~= nil, true);
    eq(imp.status().state, 'running');
    local h; for k in pairs(procs) do h = k; end
    procs[h] = up.NOT_STARTED;
    local st = imp.status();
    eq(st.state, 'failed');
    eq(st.message:find('antivirus', 1, true) ~= nil, true);
    eq(#imp.launched, 0, 'let go');
    package.loaded['modules.ui.xivimport'] = nil;
end);

-- ---------------------------------------------------------------- bin\*.dll (loaded into the game until it closes)

local DLL = ADDON .. 'bin\\xihq_scene.dll';
-- 0.9.0 -> 0.9.1 with the scene DLL: in the zip (new), and maybe in the add-on already (old)
local function withDll(old, new)
    local st = staged091();
    st[WORK .. 'staging.txt'] = 'bin/xihq_scene.dll\nlib/a.lua\nlib/new.lua\ntools/xihq-xivimport.exe\nxihq.lua\n';
    st[WORK .. 'staging\\bin\\xihq_scene.dll'] = new;
    if old then
        files[DLL] = old;
        st[WORK .. 'current.txt'] = 'bin/xihq_scene.dll\nlib/a.lua\nlib/old.lua\ntools/xihq-xivimport.exe\nxihq.lua\n';
    end
    return st;
end
local function updateWith(st)
    up.available, up.ready = nil, nil;   -- nothing found by an earlier test
    up.init({ check = true, prerelease = true }, '0.9.0');
    up.slash({ '/xihq', 'update' });
    finish(0, 'done', '200', { [WORK .. 'releases.json'] = RELEASES });
    finish(0, 'done', H, st);
end
-- the new version's load after the reload: its lines
local function reloaded()
    said = {};
    up.init({ check = true, prerelease = true }, '0.9.1');
    return said;
end

test('dll: only the add-on\'s own bin\\*.dll counts', function ()
    eq(up.isDll('bin/xihq_scene.dll'), true);
    eq(up.isDll('BIN/Xihq_Scene.DLL'), true);
    eq(up.isDll('bin/sub/x.dll'), false);
    eq(up.isDll('tools/x.dll'), false);
    eq(up.isDll('bin/x.lua'), false);
end);

test('dll: 0.9.2.x -> 0.9.3, none there yet: a plain new file, no restart', function ()
    fresh();
    loadedDll = DLL;
    updateWith(withDll(nil, 'dll-new'));
    eq(reloads, 1);
    eq(files[DLL], 'dll-new');
    local lines = reloaded();
    eq(lines[1], 'Updated 0.9.0 -> 0.9.1. /xihq update rollback to undo.');
    eq(#lines, 1, 'no restart line: ' .. table.concat(lines, ' | '));
end);

test('dll: loaded and changed: moved into the backup like any file; restart to finish', function ()
    fresh();
    loadedDll = DLL;
    updateWith(withDll('dll-old', 'dll-new'));
    eq(files[DLL], 'dll-new');
    eq(files[WORK .. up.state.backup_dir .. '\\bin\\xihq_scene.dll'], 'dll-old', 'kept for a rollback');
    local lines = reloaded();
    eq(lines[2], 'Restart the game to finish the update.');
    eq(up.state.restart, '100', 'still due in this run');
end);

test('dll: changed but never loaded, or loaded and the same: no restart', function ()
    fresh();
    updateWith(withDll('dll-old', 'dll-new'));
    eq(#reloaded(), 1);
    fresh();
    loadedDll = DLL;
    updateWith(withDll('dll-same', 'dll-same'));
    eq(#reloaded(), 1);
end);

test('dll: a restart still due carries to the next update in the same run, not to the next run', function ()
    fresh();
    up.state = {};
    files[WORK .. 'state.txt'] = 'restart=100\n';
    loadedDll = DLL;
    updateWith(withDll('dll-new', 'dll-new'));   -- the file is new, the one running is still the old one
    local lines = reloaded();
    eq(lines[#lines], 'Restart the game to finish the update.');
    fresh();
    files[WORK .. 'state.txt'] = 'restart=99\n';   -- the game was restarted since
    pid = '100';
    up.init({ check = true }, '0.9.1');
    eq(up.state.restart, nil);
end);

test('dll: one that won\'t move is left (the update goes on) and the player is told', function ()
    fresh();
    loadedDll = DLL;
    failRename = ADDON .. 'bin';
    updateWith(withDll('dll-old', 'dll-new'));
    eq(reloads, 1, 'the update went in');
    eq(files[ADDON .. 'xihq.lua'], "addon.version = '0.9.1';");
    eq(files[DLL], 'dll-old', 'left where it was');
    local lines = reloaded();
    eq(lines[2], "Couldn't replace bin/xihq_scene.dll (in use). Install the zip by hand to finish.");
end);

test('dll: any other file that won\'t move still stops the update, nothing changed', function ()
    fresh();
    failRename = ADDON .. 'lib';
    updateWith(withDll('dll-old', 'dll-new'));
    eq(reloads, 0);
    eq(files[DLL], 'dll-old');
    eq(files[ADDON .. 'xihq.lua'], "addon.version = '0.9.0';");
end);

test('dll: the zip\'s DLL gone from staging (an antivirus took it): the rest goes in, the player is told', function ()
    fresh();
    local st = withDll(nil, 'dll-new');
    st[WORK .. 'staging\\bin\\xihq_scene.dll'] = nil;
    updateWith(st);
    eq(reloads, 1, 'the update went in');
    eq(files[ADDON .. 'xihq.lua'], "addon.version = '0.9.1';");
    eq(files[DLL], nil);
    local lines = reloaded();
    eq(lines[2], 'bin/xihq_scene.dll was missing from the download (antivirus?). Install the zip by hand to finish.');
end);

test('dll: rollback after an update with a changed DLL puts the old one back', function ()
    fresh();
    loadedDll = DLL;
    updateWith(withDll('dll-old', 'dll-new'));
    reloaded();
    up.rollback();
    eq(files[DLL], 'dll-old');
end);

return results;
