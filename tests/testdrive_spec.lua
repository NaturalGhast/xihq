-- Tests for the test driver: step files parsed, run in order, keys held for the game, results written.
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

_G.AshitaCore = { GetInstallPath = function () return '.\\'; end };
local ffi = require('ffi');
local steps = require('modules.testdrive.steps');
local td = require('modules.testdrive.init');

-- ---------------------------------------------------------------- parsing

test('keys by name, with modifiers', function ()
    local k = steps.keys('ctrl+1');
    eq(#k, 2, 'two keys'); eq(k[1], 0x1D, 'ctrl'); eq(k[2], 0x02, '1');
    eq(steps.keys('W')[1], 0x11, 'W');
    eq(steps.keys('space')[1], 0x39, 'space');
    eq(steps.keys('shift+tab')[2], 0x0F, 'tab');
    eq(steps.keys('numenter')[1], 0x9C, 'num enter');
    eq(steps.keys('numplus')[1], 0x4E, 'num +');
    eq(steps.keys('esc')[1], 0x01, 'esc');
    eq(steps.keys('f1')[1], 0x3B, 'f1');
    eq(steps.keys('up')[1], 0xC8, 'up');
    local none, why = steps.keys('ctrl+nope');
    eq(none, nil, 'unknown'); has(why, 'nope');
end);

test('lines become steps', function ()
    local s = steps.line('cmd !pos 0 0 0');
    eq(s.op, 'cmd'); eq(s.text, '!pos 0 0 0');
    s = steps.line('key w 2');
    eq(s.op, 'key'); eq(s.keys[1], 0x11); eq(s.hold, 2);
    s = steps.line('  gamekey enter  ');
    eq(s.op, 'gamekey'); eq(s.hold, 0.12, 'a tap');
    s = steps.line('waitchat 5 Moved to');
    eq(s.secs, 5); eq(s.text, 'Moved to');
    eq(steps.line('shot hide').hide, true);
    eq(steps.line('shot ui').ui, true);
    eq(steps.line('target Moogle').text, 'Moogle');
    eq(steps.line('# a note'), nil, 'comment');
    eq(steps.line('   '), nil, 'blank');
end);

test('bad lines say why', function ()
    local _, why = steps.line('cmd pos 0 0 0');
    has(why, 'starts with / or !');
    _, why = steps.line('wait forever'); has(why, 'wait');
    _, why = steps.line('wait 9999'); has(why, 'seconds');
    _, why = steps.line('jump around'); has(why, 'unknown step');
    _, why = steps.line('shot now'); has(why, 'hide');
end);

test('a file must name its character first', function ()
    local list, errs = steps.parse('cmd /xihq\n');
    eq(list, nil); has(errs[1], 'char');
    list, errs = steps.parse('# for Natghast\r\nchar Natghast\r\nwait 1\r\nbogus\r\n');
    eq(list, nil); has(errs[1], 'line 4');
    list = steps.parse('# for Natghast\r\nchar Natghast\r\nwait 1\r\n');
    eq(#list, 2); eq(list[1].n, 2, 'line number'); eq(list[2].src, 'wait 1', 'source without CR');
    list, errs = steps.parse('char A\nchar B\n');
    eq(list, nil); has(errs[1], 'only one char');
end);

-- ---------------------------------------------------------------- running

-- a world of stand-ins: files in a table, a clock, the commands queued, the target
local W;
local function world(files)
    W = { files = files or {}, now = 0, queued = {}, log = {}, said = {}, player = 'Natghast', logged = true,
        target = 0, entities = { Moogle = { 42, 3.5 } }, shots = {}, test = {}, saveDir = 'shots\\', busy = 0 };
    local sys = td.sys;
    sys.now = function () return W.now; end
    sys.dir = function () return 'td\\'; end
    sys.shotDir = function () return 'shots\\'; end   -- Ashita's plugin's
    sys.saveDir = function () return W.saveDir; end   -- lib/shot's ('test\\' in a test run)
    local function folder(dir) return (dir == 'shots\\' and W.shots) or (dir == 'test\\' and W.test) or nil; end
    sys.move = function (from, to)
        if W.busy > 0 then W.busy = W.busy - 1; return false; end   -- the plugin still writing it
        local a, b = folder(from:match('^.*\\')), folder(to:match('^.*\\'));
        local na, nb = from:match('[^\\]+$'), to:match('[^\\]+$');
        if not a or not a[na] or not b then return false; end
        a[na], b[nb] = nil, true;
        return true;
    end
    sys.list = function (dir, ext)
        local out = {};
        local src = folder(dir) or W.files;
        for n in pairs(src) do if n:sub(-#ext) == ext then out[#out + 1] = n:gsub('^.*\\', ''); end end
        return out;
    end
    sys.makeDir = function () end
    sys.marker = function () return 'cfg/testdrive-on'; end   -- (beside the drop folder, not in it)
    sys.remove = function (p) W.files[p] = nil; end
    sys.classic = function () return W.classic == true; end
    sys.read = function (p) return W.files[p:gsub('^td\\', '')]; end
    sys.write = function (p, t) W.files[p:gsub('^td\\', '')] = t; return true; end
    sys.append = function (p, t) local k = p:gsub('^td\\', ''); W.files[k] = (W.files[k] or '') .. t; return true; end
    sys.rename = function (a, b)
        a, b = a:gsub('^td\\', ''), b:gsub('^td\\', '');
        if not W.files[a] then return false; end
        W.files[b], W.files[a] = W.files[a], nil;
        return true;
    end
    sys.queue = function (l)
        W.queued[#W.queued + 1] = l;
        if l:find('^/screenshot') then W.shots['Natghast_shot.png'] = true; end   -- the plugin: Ashita\screenshots
        if l == '/xihq shot' then folder(W.saveDir)['Natghast_shot.png'] = true; end   -- lib/shot: its own folder
    end
    sys.loggedIn = function () return W.logged; end
    sys.player = function () return W.player; end
    sys.find = function (name)
        for n, e in pairs(W.entities) do if n:lower() == name:lower() then return e[1], e[2]; end end
    end
    sys.setTarget = function (i) W.target = i; end
    sys.target = function () return W.target; end
    sys.state = function () return 'zone 1 pos 0 0 0'; end
    sys.log = function (l) W.log[#W.log + 1] = l; end
    sys.say = function (m) W.said[#W.said + 1] = m; end
    td.on = true;
    td.reset();
end

-- frames: each advances the clock dt and gives the game a key poll (what it reads back)
local function frame(dt)
    W.now = W.now + (dt or 1 / 60);
    local p = ffi.new('uint8_t[256]');
    td.keyStateBefore(p);
    local before = {};
    for k = 0, 255 do if p[k] ~= 0 then before[k] = true; end end
    td.keyStateAfter(p);
    local after = {};
    for k = 0, 255 do if p[k] ~= 0 then after[k] = true; end end
    td.tick();
    return before, after;
end
local function frames(n, dt) for _ = 1, n do frame(dt); end end
local function result(stem) return W.files[stem .. '.result'] or ''; end

test('nothing runs while off', function ()
    world({ ['a.txt'] = 'char Natghast\ncmd /xihq\n' });
    td.on = false;
    frames(60);
    eq(#W.queued, 0, 'no command');
    eq(W.files['a.txt'] ~= nil, true, 'file left');
end);

test("chatclose: XIHQ's chat input closed, as its Esc does (a held Esc never reaches it)", function ()
    eq(steps.line('chatclose').op, 'chatclose');
    world({ ['c.txt'] = 'char Natghast\nchatclose\nchatclose\n' });
    local open = true;
    td.sys.chatClose = function () local was = open; open = false; return was; end
    frames(30);
    local r = result('c');
    has(r, "XIHQ's chat input closed"); has(r, "XIHQ's chat input wasn't open"); has(r, 'end pass');
    eq(open, false);
end);

test('/xihq debug on|off: the word says which; none turns it the other way', function ()
    local was = package.loaded['lib.debug'];
    package.loaded['lib.debug'] = nil;
    local d = require('lib.debug');
    package.loaded['lib.debug'] = was;
    eq(d.wanted('on', true), true, 'on while on: stays on');
    eq(d.wanted('ON', false), true, 'on');
    eq(d.wanted('off', true), false, 'off');
    eq(d.wanted('off', false), false, 'off while off: stays off');
    eq(d.wanted(nil, true), false, 'none: the other way');
    eq(d.wanted(nil, false), true);
    eq(d.wanted('1', false), true); eq(d.wanted('0', true), false);
    eq(d.wanted('maybe', true), nil, 'a word it does not know: usage');
end);

test('a run: commands, waits, a pass', function ()
    world({ ['a.txt'] = 'char Natghast\nid smoke\ncmd !pos 1 2 3\nwait 0.5\nlog done\nstate\n' });
    frames(5);
    eq(W.files['a.txt'], nil, 'picked up');
    eq(W.files['a.running'] ~= nil, true, 'running');
    eq(W.queued[1], '!pos 1 2 3', 'command queued');
    frames(60);
    eq(W.files['a.done'] ~= nil, true, 'done');
    local r = result('a');
    has(r, 'testdrive smoke begin a.txt, 6 steps, for Natghast');
    has(r, 'testdrive smoke #3 cmd !pos 1 2 3 -> ok: queued');
    has(r, '#4 wait 0.5 -> ok');
    has(r, '#5 log done -> ok: done');
    has(r, '#6 state -> ok: zone 1');
    has(r, 'end pass (6/6 steps');
    eq(W.log[#W.log]:find('end pass') ~= nil, true, 'in the debug log too');
    has(W.said[#W.said], 'smoke: pass');
end);

test("another character's file: left for its client (not taken, no result), the next one runs", function ()
    world({ ['b.txt'] = 'char Petpal\ncmd !additem 4096\n', ['c.txt'] = 'char Natghast\ncmd /xihq\n' });
    frames(10);
    eq(W.files['b.txt'] ~= nil, true, "Petpal's left as it was");
    eq(W.files['b.result'], nil, 'no result');
    eq(W.queued[1], '/xihq', "Natghast's ran");
    eq(#W.queued, 1);
    local n = 0;
    for _, l in ipairs(W.log) do if l:find('b.txt left for Petpal', 1, true) then n = n + 1; end end
    eq(n, 1, 'said once in the log');
    -- the other client (logged in as Petpal) takes it
    W.player = 'Petpal';
    frames(10, td.POLL);
    eq(W.queued[2], '!additem 4096', "Petpal's client runs it");
end);

test("sweep: only this client's cut-off runs; another client's stays running; logged out: once logged in", function ()
    world({ ['mine.running'] = 'char Natghast\nwait 9\n', ['theirs.running'] = 'char Petpal\nwait 9\n' });
    td.on = false;
    W.logged = false;
    td.slash({ '/xihq', 'testdrive', 'on' }, function () end);
    eq(W.files['mine.running'] ~= nil, true, 'not yet: whose is whose needs the character');
    W.logged = true;
    frames(2);
    eq(W.files['mine.done'] ~= nil, true, 'mine swept');
    eq(W.files['theirs.running'] ~= nil, true, "Petpal's still running");
    eq(W.files['theirs.result'], nil);
end);

test('not logged in: nothing sent', function ()
    world({ ['b.txt'] = 'char Natghast\ncmd /xihq\n' });
    W.logged = false;
    frames(10);
    eq(#W.queued, 0, 'no command');
    has(result('b'), 'not logged in');
end);

test('logged out mid-run (a relog): the next step waits for the login, then goes on', function ()
    world({ ['r.txt'] = 'char Natghast\ncmd /logout\nwait 1\ncmd /xihq\nstate\n' });
    frames(4);
    eq(W.queued[1], '/logout');
    W.logged = false;
    frames(120);   -- 2 s: the wait over, the command held
    eq(#W.queued, 1, 'nothing sent while logged out');
    has(result('r'), '#4 cmd /xihq: held, logged out');
    eq(W.files['r.running'] ~= nil, true, 'still running');
    W.logged = true;
    frames(10);
    eq(W.queued[2], '/xihq', 'sent once logged in again');
    has(result('r'), '#4 going on: logged in again');
    has(result('r'), 'end pass (5/5 steps');
end);

test('logged out mid-run and never back: the held step fails after HOLD', function ()
    world({ ['h.txt'] = 'char Natghast\ncmd /logout\nwait 1\ncmd /xihq\n' });
    frames(4);
    W.logged = false;
    frames(120);
    frame(td.HOLD);
    frame();
    eq(#W.queued, 1);
    has(result('h'), 'not logged in again after');
    has(result('h'), 'end fail');
end);

test("a run cut off by a reload: its result keeps the steps it ran", function ()
    world({ ['c.txt'] = 'char Natghast\nid cut\nwait 120\n' });
    frames(5);
    has(result('c'), '#2 id cut -> ok');   -- written as it went
    td.reset();
    td.on = false;
    td.slash({ '/xihq', 'testdrive', 'on' }, function () end);
    eq(W.files['c.done'] ~= nil, true, 'swept');
    has(result('c'), '#2 id cut -> ok');
    has(result('c'), 'reloaded or unloaded mid-run');
end);

test('a file with errors runs nothing', function ()
    world({ ['c.txt'] = 'char Natghast\ncmd /xihq\nfly 3\n' });
    frames(10);
    eq(#W.queued, 0, 'no command');
    local r = result('c');
    has(r, 'parse line 3: unknown step "fly"');
    has(r, 'end fail');
    eq(W.files['c.done'] ~= nil, true, 'done');
end);

test('key: held as the keyboard (before XIHQ), then let go', function ()
    world({ ['k.txt'] = 'char Natghast\nkey ctrl+1 0.5\n' });
    frames(3);   -- picked up, char, the key step begun
    local before, after = frame();
    eq(before[0x1D] and before[0x02], true, 'ctrl+1 in the key state XIHQ reads');
    eq(after[0x02], true, 'still there after');
    frames(40);   -- 0.5 s and more
    before = frame();
    eq(before[0x02], nil, 'let go');
    frames(5);
    has(result('k'), '#2 key ctrl+1 0.5 -> ok: ctrl+1 held');
    has(result('k'), 'end pass');
end);

test('gamekey: only after XIHQ', function ()
    world({ ['g.txt'] = 'char Natghast\ngamekey enter\n' });
    frames(3);
    local before, after = frame();
    eq(before[0x1C], nil, 'not in what XIHQ reads');
    eq(after[0x1C], true, 'in what the game reads');
    frames(20);
    has(result('g'), 'end pass');
end);

test('key: a game that reads no keys fails the step', function ()
    world({ ['n.txt'] = 'char Natghast\nkey w 0.1\ncmd /never\n' });
    for _ = 1, 400 do W.now = W.now + 1 / 60; td.tick(); end   -- frames with no key poll (in the background)
    local r = result('n');
    has(r, '#2 key w 0.1 -> FAIL: the game read the keys 0 times');
    eq(#W.queued, 0, 'the run stopped there');
end);

test('a key held for its time even when polls come fast', function ()
    world({ ['h.txt'] = 'char Natghast\nkey w 1\n' });
    frames(3);
    local held = 0;
    for _ = 1, 50 do local b = frame(); if b[0x11] then held = held + 1; end end   -- 0.83 s
    eq(held, 50, 'held all along');
    frames(30);
    has(result('h'), 'end pass');
end);

test('waitchat: a line that came while the command ran counts', function ()
    world({ ['w.txt'] = 'char Natghast\ncmd !pos 0 0 0\nwaitchat 3 moved to\n' });
    frames(2);   -- picked up, char
    frame();     -- cmd
    td.text_in({ message = '\30\2Moved to position.\30\1' });   -- before waitchat began
    frames(3);
    has(result('w'), '#3 waitchat 3 moved to -> ok: "Moved to position."');
end);

test('waitchat: times out', function ()
    world({ ['w.txt'] = 'char Natghast\nwaitchat 1 never\n' });
    td.text_in({ message = 'something else' });
    frames(80);
    has(result('w'), 'FAIL: no chat line with "never" in 1 s');
end);

test('target: the nearest by that name', function ()
    world({ ['t.txt'] = 'char Natghast\ntarget moogle\ntarget Nobody\n' });
    frames(10);
    eq(W.target, 42, 'targeted');
    local r = result('t');
    has(r, '#2 target moogle -> ok: index 42, 3.5 yalms');
    has(r, '#3 target Nobody -> FAIL: nobody named "Nobody"');
end);

test('shot: the new picture\'s path', function ()
    world({ ['s.txt'] = 'char Natghast\nshot hide\n' });
    W.shots['old.png'] = true;
    frames(10);
    eq(W.queued[1], '/screenshot png hide', 'the plugin\'s command');
    has(result('s'), '#2 shot hide -> ok: shots\\Natghast_shot.png');
end);

test('shot ui: XIHQ\'s own, with its windows', function ()
    world({ ['s.txt'] = 'char Natghast\nshot ui\n' });
    frames(10);
    eq(W.queued[1], '/xihq shot', 'lib/shot');
    has(result('s'), '#2 shot ui -> ok: shots\\Natghast_shot.png');
end);

test('shot in a test run: the plugin\'s picture moved to lib/shot\'s folder', function ()
    world({ ['s.txt'] = 'char Natghast\nshot hide\n' });
    W.saveDir = 'test\\';
    frames(10);
    eq(W.queued[1], '/screenshot png hide', 'the plugin\'s command');
    eq(W.shots['Natghast_shot.png'], nil, 'not left on D:');
    eq(W.test['Natghast_shot.png'], true, 'in the test folder');
    has(result('s'), '#2 shot hide -> ok: test\\Natghast_shot.png');
end);

test('shot in a test run: moved once the plugin lets go of it', function ()
    world({ ['s.txt'] = 'char Natghast\nshot\n' });
    W.saveDir, W.busy = 'test\\', 3;
    frames(20);
    eq(W.test['Natghast_shot.png'], true, 'moved');
    has(result('s'), '#2 shot -> ok: test\\Natghast_shot.png');
end);

test('shot in a test run: never let go, the step says where it is', function ()
    world({ ['s.txt'] = 'char Natghast\nshot\n' });
    W.saveDir, W.busy = 'test\\', 100000;
    frames(400);
    has(result('s'), '#2 shot -> FAIL: picture at shots\\Natghast_shot.png, not moved to test\\');
end);

test('shot ui in a test run: found in lib/shot\'s folder', function ()
    world({ ['s.txt'] = 'char Natghast\nshot ui\n' });
    W.saveDir = 'test\\';
    W.test['old.png'] = true;
    frames(10);
    eq(W.queued[1], '/xihq shot', 'lib/shot');
    has(result('s'), '#2 shot ui -> ok: test\\Natghast_shot.png');
end);

test("shot ui: XIHQ's own PNG at 4K takes a while (a .part first): waited for up to SHOT_UI_WAIT", function ()
    world({ ['s.txt'] = 'char Natghast\nshot ui\n' });
    W.saveDir = 'test\\';
    local q = td.sys.queue;
    td.sys.queue = function (l) W.queued[#W.queued + 1] = l; end   -- nothing written yet
    frames(4);
    W.test['Natghast_shot.png.part'] = true;
    frames(60, 0.33);   -- 20 s
    eq(W.files['s.done'], nil, 'still waiting at 20 s (the .part is not the picture)');
    W.test['Natghast_shot.png.part'], W.test['Natghast_shot.png'] = nil, true;
    frames(3);
    has(result('s'), '#2 shot ui -> ok');
    td.sys.queue = q;
end);

test('files run one at a time, in name order', function ()
    world({ ['2.txt'] = 'char Natghast\ncmd /two\n', ['1.txt'] = 'char Natghast\ncmd /one\nwait 0.2\n' });
    frames(5);
    eq(W.queued[1], '/one', 'first by name');
    eq(W.queued[2], nil, 'the second waits');
    frames(60);
    eq(W.queued[2], '/two', 'then the second');
end);

test('stop: keys let go, result says stopped', function ()
    world({ ['x.txt'] = 'char Natghast\nkey w 5\n' });
    frames(4);
    eq(td.stop('by hand'), true, 'stopped');
    local before = frame();
    eq(before[0x11], nil, 'W let go');
    has(result('x'), 'end stopped');
    eq(td.current(), nil, 'no run');
end);

test('slash: on sweeps runs left by an unload', function ()
    world({ ['old.running'] = 'char Natghast\n' });
    td.on = false;
    local said = {};
    td.slash({ '/xihq', 'testdrive', 'on' }, function (m) said[#said + 1] = m; end);
    eq(td.on, true, 'on');
    eq(W.files['old.done'] ~= nil, true, 'swept');
    has(result('old'), 'interrupted');
    td.slash({ '/xihq', 'testdrive', 'off' }, function (m) said[#said + 1] = m; end);
    eq(td.on, false, 'off');
end);

-- ---------------------------------------------------------------- on at every load: the marker

local function said(fn) local out = {}; fn(function (m) out[#out + 1] = m; end); return out; end

test('no marker: off at load', function ()
    world({});
    td.on = false;
    eq(td.boot(), false, 'not on');
    eq(td.on, false, 'off');
    eq(#W.log, 0, 'nothing logged');
end);

test('marker: on at load, said once; an empty folder does nothing', function ()
    world({ ['cfg/testdrive-on'] = 'x' });
    td.on = false;
    eq(td.boot(), true, 'on');
    eq(td.on, true, 'on');
    eq(#W.log, 1, 'one line');
    has(W.log[1], 'on at load (marker');
    has(W.said[1], 'Test drive on');
    eq(td.boot(), false, 'not twice');
    frames(120);
    eq(#W.queued, 0, 'nothing sent');
    eq(td.current(), nil, 'nothing running');
    eq(#W.log, 1, 'nothing more logged');
end);

test('marker: only .txt files run', function ()
    world({ ['cfg/testdrive-on'] = 'x', ['a.md'] = 'char Natghast\ncmd /md\n', ['b.txt.bak'] = 'char Natghast\ncmd /bak\n',
        ['c.tmp'] = 'char Natghast\ncmd /tmp\n' });
    td.on = false;
    td.boot();
    frames(120);
    eq(#W.queued, 0, 'nothing sent');
    eq(W.files['a.md'] ~= nil and W.files['b.txt.bak'] ~= nil and W.files['c.tmp'] ~= nil, true, 'left alone');
end);

test('slash: on keeps the marker, once and off remove it', function ()
    world({});
    td.on = false;
    has(said(function (say) td.slash({ '/xihq', 'testdrive', 'on' }, say); end)[1], 'every load');
    eq(W.files['cfg/testdrive-on'] ~= nil, true, 'marker made');
    has(said(function (say) td.slash({ '/xihq', 'testdrive' }, say); end)[1], 'on (at every load)');
    has(said(function (say) td.slash({ '/xihq', 'testdrive', 'once' }, say); end)[1], 'until unload');
    eq(W.files['cfg/testdrive-on'], nil, 'once: no marker');
    eq(td.on, true, 'on');
    td.slash({ '/xihq', 'testdrive', 'on' }, function () end);
    td.slash({ '/xihq', 'testdrive', 'off' }, function () end);
    eq(W.files['cfg/testdrive-on'], nil, 'off: marker gone');
    eq(td.on, false, 'off');
    eq(td.boot(), false, 'off at the next load');
end);

-- ---------------------------------------------------------------- classic mode (XIHQ off)

test('check classic: parsed, on or off only', function ()
    local s = steps.line('check classic off');
    eq(s.op, 'check'); eq(s.check.what, 'classic'); eq(s.check.args[1], 'off');
    local _, why = steps.line('check classic maybe');
    has(why, 'classic on|off');
end);

test('check classic off: passes with XIHQ on, says plainly when it is off', function ()
    world({ ['c.txt'] = 'char Natghast\ncheck classic off\n' });
    frames(10);
    has(result('c'), '#2 check classic off -> ok: classic is off');
    world({ ['c.txt'] = 'char Natghast\ncheck classic off\ncmd /never\n' });
    W.classic = true;
    frames(10);
    has(result('c'), '#2 check classic off -> FAIL: classic mode is on (XI:HQ off: Ctrl+Shift+X or /xihq on)');
    eq(#W.queued, 0, 'the run stopped there');
end);

test('waitfor classic off: the same words when it times out', function ()
    world({ ['w.txt'] = 'char Natghast\nwaitfor 0.5 classic off\n' });
    W.classic = true;
    frames(60);
    has(result('w'), 'FAIL: classic mode is on (XI:HQ off');
end);

test('pad steps fail at once in classic mode', function ()
    world({ ['p.txt'] = 'char Natghast\npad start\n' });
    W.classic = true;
    td.sys.pad = function () error('the pad was used'); end
    frames(5);
    has(result('p'), '#2 pad start -> FAIL: classic mode is on (XI:HQ off: Ctrl+Shift+X or /xihq on)');
end);

test('key steps still run in classic mode (Ctrl+Shift+X turns XIHQ back on)', function ()
    world({ ['k.txt'] = 'char Natghast\nkey ctrl+shift+x\n' });
    W.classic = true;
    frames(30);
    has(result('k'), 'end pass');
end);

td.on = false;
return results;
