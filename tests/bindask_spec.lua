-- Tests for Ashita binds on XIHQ's keys (lib/ashitabinds, modules/ui/bindask): scripts\default.txt and the
-- scripts it /exec's read, modifiers, the conflicts with XIHQ's keymap, and the answers kept.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

local binds = require('lib.ashitabinds');
local ask = require('modules.ui.bindask');
local dik = require('modules.keys.dik');
local I, K, F1 = 0x17, 0x25, 0x3B;

-- fixture scripts, by path under a made-up Ashita folder (Windows' backslashes in the root, as Ashita gives it)
local FILES = {};
binds.open = function (path)
    local text = FILES[path:lower()];
    if not text then return nil; end
    local lines = {};
    for l in (text .. '\n'):gmatch('(.-)\r?\n') do lines[#lines + 1] = l; end
    return { lines = function () local i = 0; return function () i = i + 1; return lines[i]; end; end, close = function () end };
end
local ROOT = 'C:\\Ashita\\';
local function file(name, text) FILES[('C:\\Ashita/scripts/' .. name):lower()] = text; end

local OWN = {
    { key = dik.SHIFT + I, id = 'win_inventory', label = 'Inventory' },
    { key = I, id = 'win_inventory', label = 'Inventory' },
    { key = dik.CTRL + K, id = 'win_journal', label = 'Journal' },
    { key = 0x39, id = 'jump', label = 'Jump' },
};

test('lines: /bind with modifiers, up / down, /unbind, /exec', function ()
    local p = binds.parse('/bind I /xiui satchel');
    eq(p.kind, 'bind'); eq(p.key, I); eq(p.cmd, '/xiui satchel'); eq(p.token, 'I');
    eq(binds.parse('/bind ^!I /echo x').key, dik.CTRL + dik.ALT + I, '^! Ctrl+Alt');
    eq(binds.parse('/bind +k /echo x').key, dik.SHIFT + K, '+ Shift');
    local w = binds.parse('/bind @F1 /echo x'); eq(w.key, F1); eq(w.other, true, '@ Win: not one of XIHQ\'s');
    eq(binds.parse('/bind #F1 /echo x').other, true, '# Apps');
    eq(binds.parse('/bind up I /echo x').up, true, 'up before the key');
    eq(binds.parse('/bind I up /echo x').up, true, 'up after the key');
    eq(binds.parse('/bind I down /echo x').up, false, 'down');
    eq(binds.parse('/BIND numpad7 /echo x').key, 0x47, 'numpad names, any case');
    eq(binds.parse('/bind escape /echo x').key, 0x01);
    eq(binds.parse('/unbind ^I').key, dik.CTRL + I);
    eq(binds.parse('/exec keys').file, 'keys');
    eq(binds.parse('/exec "my keys.txt"').file, 'my keys.txt');
    eq(binds.parse('/bind I'), nil, 'no command');
    eq(binds.parse('/bind NOSUCHKEY /echo x'), nil, 'unknown key');
    eq(binds.parse('# a comment'), nil);
end);

test('the user\'s default.txt, an /exec\'d script, unbinds: the conflicts with XIHQ\'s keymap', function ()
    FILES = {};
    file('default.txt', table.concat({
        '/wait 3',
        '/bind I /xiui satchel',                  -- (G:\\Ashita\\scripts\\default.txt:78, retail)
        '/bind ^K /echo journal?',
        '/bind ^!X /echo none of XIHQ\'s',
        '/bind @I /echo Win+I',
        '/bind up SPACE /echo released',
        '/bind F1 /echo gone',
        '/unbind F1',
        '/exec keys',
        '/exec missing',                          -- (not there: skipped)
    }, '\r\n'));
    file('keys.txt', '/bind +i /echo shift i\n/exec default\n');   -- (a loop back: read once)
    local list = binds.conflicts(binds.read(ROOT), OWN);
    eq(#list, 3, 'I, Shift+I, Ctrl+K');
    eq(list[1].name, 'I'); eq(list[1].cmd, '/xiui satchel'); eq(list[1].label, 'Inventory'); eq(list[1].file, 'default.txt');
    eq(list[2].name, 'Shift+I'); eq(list[2].file, 'keys.txt', 'from the /exec\'d script');
    eq(list[3].name, 'Ctrl+K'); eq(list[3].id, 'win_journal');
    eq(#binds.conflicts(binds.read('C:\\Nowhere'), OWN), 0, 'no scripts: nothing');
    FILES = {};
    file('default.txt', '/bind ^!X /echo x\n/bind F1 /echo y');
    eq(#binds.conflicts(binds.read(ROOT), OWN), 0, 'no conflict');
end);

local u, saves, cmds, chats;
local function reset(windows)
    u, saves, cmds, chats = {}, 0, {}, {};
    ask.reset();
    ask.settings = function () return u; end
    ask.save = function () saves = saves + 1; end
    ask.root = function () return ROOT; end
    ask.own = function () return OWN; end
    ask.command = function (c) cmds[#cmds + 1] = c; end
    ask.chat = function (t) chats[#chats + 1] = t; end
    ask.windowsOn = function () return windows ~= false; end
    FILES = {};
    file('default.txt', '/bind I /xiui satchel\n/bind ^K /echo j\n');
end

test('asked one at a time: Unbind (this session), Always unbind (each load, silently), Keep (never again)', function ()
    reset();
    ask.tick(false);
    eq(ask.asking, nil, 'not before its turn');
    ask.tick(true);
    eq(ask.text(ask.asking), 'Ashita binds I to /xiui satchel, so Inventory won\'t open with I.');
    ask.answer('unbind');
    eq(cmds[1], '/unbind I'); eq(saves, 0, 'this session only');
    ask.tick(true);
    eq(ask.asking.name, 'Ctrl+K', 'the next');
    ask.answer('always');
    eq(cmds[2], '/unbind ^K'); eq(u.ashita_binds['Ctrl+K|/echo j'], 'always'); eq(saves, 1);
    -- the next load: Ctrl+K unbound without asking; I asked again; Keep
    ask.reset(); cmds = {};
    ask.tick(true);
    eq(cmds[1], '/unbind ^K', 'always: unbound at load');
    eq(ask.asking.name, 'I');
    ask.answer('keep');
    eq(u.ashita_binds['I|/xiui satchel'], 'keep');
    ask.reset(); cmds = {};
    ask.tick(true);
    eq(ask.asking, nil, 'kept: not asked again'); eq(#cmds, 1, 'only the always one');
    -- the bind changed: asked again
    FILES = {}; file('default.txt', '/bind I /xiui inventory\n');
    ask.reset(); ask.tick(true);
    eq(ask.asking and ask.asking.cmd, '/xiui inventory', 'another bind on I: asked');
    ask.leave();
    eq(ask.asking, nil, 'closed: dropped till next load'); eq(u.ashita_binds['I|/xiui inventory'], nil);
end);

test('XIHQ\'s windows off: one chat line each instead; never edits a script', function ()
    reset(false);
    ask.tick(true);
    eq(ask.asking, nil, 'no window');
    eq(#chats, 2);
    eq(chats[1], 'Ashita binds I to /xiui satchel, so Inventory won\'t open with I. Remove it from scripts\\default.txt or type /unbind I.');
    eq(#cmds, 0, 'nothing unbound by itself');
    local prompts = require('modules.ui.prompts');
    eq(prompts.ORDER[2], 'binds', 'asked right after clashing add-ons');
    eq(prompts.WINDOWS[2], 'bindask');
end);

return results;
