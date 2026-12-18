--[[
* XIHQ - test driver: a step file read into steps (modules/testdrive). Debug only: not in release zips.
*
* One step a line; '#' starts a comment line. The first step must be `char <name>`: the run stops unless that
* character is the one logged in. See docs in the shared notes (testdrive-how-to.md) and M.USAGE.
--]]

local dik = require('modules.keys.dik');
local padin = require('modules.pad.input');

local M = {};

M.USAGE = {
    'char <name>                  required first: the run stops unless this character is logged in',
    'id <text>                    the run id (default: file name and time)',
    'cmd <line>                   a command, as typed: /xihq ..., !pos ..., /ma "Cure" <me>',
    'key <keys> [seconds]         keys held, as the keyboard: XIHQ\'s binds see them (W, ctrl+1, shift+tab)',
    'gamekey <keys> [seconds]     keys held for the game only, past XIHQ\'s binds',
    'wait <seconds>               ',
    'waitchat <seconds> <text>    until a chat line has text (plain, case ignored) or fail after seconds',
    'target <name>                the nearest one by that name (case ignored)',
    'shot [hide|ui]               a screenshot, path logged (Ashita\'s plugin; ui: /xihq shot, with XIHQ)',
    'journal <page> [list]        the Journal turned to keyitems, quests or missions; quests: current or complete',
    'dropitem <n> <name>          drops n of the Inventory item by that name (the right-click Drop); waits for the bag to change',
    'split <n> <name> [bag]       splits n off the first part stack by that name in a bag (0: Inventory); waits for it',
    'moveitem <n> <name> <from> <to>  moves n of the first stack by that name from one bag to another; waits for it',
    'stacks <name>                logs that item\'s stacks in every bag (bag:slot xcount)',
    'stack all|<name>             Stack all (or one item\'s Stack) from the Inventory; waits for it to end, logs the note',
    'state                        logs zone, position, target, open game menu',
    'moogrow <n>                  the Moogle\'s menu up: its cursor on row n (as a click on it does, no Enter)',
    'log <text>                   a line in the log',
    'pad <buttons> [seconds]      pad buttons held, as a pad: a, b, x, y, up..right, l1 r1 l2 r2 l3 r3, start, select (l2+a)',
    'stick <axis> <-1..1> [secs]  a stick or trigger held: lx ly rx ry lt rt',
    'check <what> <value>         fails unless: context field|windows|game|off, window <id> open|closed,',
    '                             target <name>|none|changed (not the last target checked), menu <name>|none, xbside L|R|LR|RL|LL|RR|none, xbset <n>,',
    '                             engaged yes|no, padon yes|no, cursor on|off, xbused <slot 1..48>|none (last 10 s);',
    '                             popup open|closed|<title text> (a right-click menu), page <id>|changed|none',
    '                             (in XIHQ Configuration); any: not none; classic on|off (XIHQ off: classic mode);',
    '                             tip none|any|<text> (a tooltip drawn in the last 0.3 s: its first line has the text)',
    'waitfor <seconds> <check>    until the check passes, or fail after seconds',
};

M.CHECKS = { context = true, window = true, target = true, menu = true, xbside = true, xbset = true, engaged = true,
    padon = true, cursor = true, xbused = true, popup = true, page = true, classic = true, tip = true };

---'window inventory open' -> { what = 'window', args = { 'inventory', 'open' } }; nil and why.
function M.check(text)
    local what, rest = (text or ''):match('^(%S+)%s*(.*)$');
    if not what then return nil, 'check: what and a value'; end
    what = what:lower();
    if not M.CHECKS[what] then return nil, ('check: unknown "%s"'):format(what); end
    local args = {};
    for a in rest:gmatch('%S+') do args[#args + 1] = a; end
    if what == 'window' then
        if #args ~= 2 or (args[2] ~= 'open' and args[2] ~= 'closed') then return nil, 'check: window <id> open|closed'; end
    elseif what == 'target' or what == 'menu' or what == 'popup' then
        if rest == '' then return nil, ('check: %s <name>|none'):format(what); end
        args = { rest };
    elseif #args ~= 1 then
        return nil, ('check: %s <value>'):format(what);
    elseif what == 'classic' and args[1]:lower() ~= 'on' and args[1]:lower() ~= 'off' then
        return nil, 'check: classic on|off';
    end
    return { what = what, args = args };
end

-- key names: XIHQ's own (dik.name), lower case without spaces, and a few more
local KEY = {};
for k = 1, 255 do
    local n = dik.name(k);
    if not n:find('^Key 0x') then KEY[n:lower():gsub('%s+', '')] = k; end
end
for alias, name in pairs({ ctrl = 'leftctrl', shift = 'leftshift', alt = 'leftalt', escape = 'esc', ['return'] = 'enter',
    space = 'space', spacebar = 'space', bksp = 'backspace', del = 'delete', ins = 'insert', pgup = 'pageup',
    pgdn = 'pagedown', lctrl = 'leftctrl', rctrl = 'rightctrl', lshift = 'leftshift', rshift = 'rightshift',
    lalt = 'leftalt', ralt = 'rightalt', plus = '=', minus = '-', numplus = 'num+' }) do
    KEY[alias] = KEY[name];
end
M.KEY = KEY;

---'ctrl+1' -> { 0x1D, 0x02 }; nil and why when a name isn't known.
function M.keys(text)
    local list = {};
    if not text or text == '' then return nil, 'no key'; end
    -- (keys with a '+' in their name: numplus; '=' for the key with plus on it)
    for part in text:gmatch('[^+]+') do
        local k = KEY[part:lower()];
        if not k then return nil, ('unknown key "%s"'):format(part); end
        list[#list + 1] = k;
    end
    if #list == 0 then return nil, 'no key'; end
    return list;
end

local DEFAULT_HOLD = 0.12;   -- a tap, long enough for a poll or two at any frame rate
local MAX_WAIT = 600;

local function seconds(s, what)
    local n = tonumber(s);
    if not n or n < 0 or n > MAX_WAIT then return nil, ('%s: %s is not 0-%d seconds'):format(what, tostring(s), MAX_WAIT); end
    return n;
end

---One line: a step, or nil (blank or comment), or nil and an error.
function M.line(text)
    text = text:gsub('\r', ''):match('^%s*(.-)%s*$');
    if text == '' or text:sub(1, 1) == '#' then return nil; end
    local word, rest = text:match('^(%S+)%s*(.*)$');
    word = word:lower();
    if word == 'char' or word == 'id' or word == 'log' then
        if rest == '' then return nil, word .. ': nothing after it'; end
        return { op = word, text = rest };
    elseif word == 'cmd' then
        if not rest:match('^[/!]') then return nil, 'cmd: a command starts with / or !'; end
        return { op = 'cmd', text = rest };
    elseif word == 'key' or word == 'gamekey' then
        local names, secs = rest:match('^(%S+)%s*(%S*)$');
        if not names then return nil, word .. ': key [seconds]'; end
        local list, err = M.keys(names);
        if not list then return nil, word .. ': ' .. err; end
        local hold = DEFAULT_HOLD;
        if secs ~= '' then
            hold, err = seconds(secs, word);
            if not hold then return nil, err; end
        end
        return { op = word, keys = list, names = names, hold = hold };
    elseif word == 'wait' then
        local s, err = seconds(rest, 'wait');
        if not s then return nil, err; end
        return { op = 'wait', secs = s };
    elseif word == 'waitchat' then
        local secs, pat = rest:match('^(%S+)%s+(.+)$');
        if not secs then return nil, 'waitchat: seconds text'; end
        local s, err = seconds(secs, 'waitchat');
        if not s then return nil, err; end
        return { op = 'waitchat', secs = s, text = pat };
    elseif word == 'target' then
        if rest == '' then return nil, 'target: a name'; end
        return { op = 'target', text = rest };
    elseif word == 'shot' then
        local r = rest:lower();
        if r ~= '' and r ~= 'hide' and r ~= 'ui' then return nil, 'shot: nothing, "hide" or "ui"'; end
        return { op = 'shot', hide = r == 'hide', ui = r == 'ui' };
    elseif word == 'journal' then
        local page, list = rest:lower():match('^(%S+)%s*(.-)$');
        local p = ({ keyitems = 1, quests = 2, missions = 3 })[page or ''];
        local done = ({ current = 1, complete = 2 })[list or ''];
        if not p or (list ~= '' and (p ~= 2 or not done)) then
            return nil, 'journal: keyitems, missions, or quests [current|complete]';
        end
        return { op = 'journal', page = p, done = done };
    elseif word == 'dropitem' then   -- the Inventory's "Drop..." as a step: n of an item, by its name
        local n, name = rest:match('^(%d+)%s+(.+)$');
        if not n or tonumber(n) < 1 then return nil, 'dropitem: count name'; end
        return { op = 'dropitem', count = tonumber(n), text = name };
    elseif word == 'split' then   -- the Inventory's Split..., Move to... and Stack as steps (modules/ui/stacker)
        local n, name, bag = rest:match('^(%d+)%s+(.-)%s+(%d+)$');
        if not n then n, name = rest:match('^(%d+)%s+(.+)$'); end
        if not n or tonumber(n) < 1 then return nil, 'split: count name [bag]'; end
        return { op = 'split', count = tonumber(n), text = name, bag = tonumber(bag) or 0 };
    elseif word == 'moveitem' then
        local n, name, from, to = rest:match('^(%d+)%s+(.-)%s+(%d+)%s+(%d+)$');
        if not n or tonumber(n) < 1 then return nil, 'moveitem: count name from to'; end
        return { op = 'moveitem', count = tonumber(n), text = name, from = tonumber(from), to = tonumber(to) };
    elseif word == 'stacks' then
        if rest == '' then return nil, 'stacks: name'; end
        return { op = 'stacks', text = rest };
    elseif word == 'stack' then
        if rest == '' then return nil, 'stack: all or a name'; end
        return { op = 'stack', text = rest };
    elseif word == 'state' then
        return { op = 'state' };
    elseif word == 'moogrow' then   -- the Moogle's menu: its cursor on a row first (the game keeps the last one)
        local n = tonumber(rest);
        if not n or n < 1 or n ~= math.floor(n) then return nil, 'moogrow: a row number (1: the first)'; end
        return { op = 'moogrow', row = n };
    elseif word == 'chatclose' then   -- XIHQ's chat input closed, as its Esc does (a held Esc never reaches it)
        return { op = 'chatclose' };
    elseif word == 'pad' then
        local names, secs = rest:match('^(%S+)%s*(%S*)$');
        if not names then return nil, 'pad: buttons [seconds]'; end
        local list = {};
        for part in names:gmatch('[^+]+') do
            local n = padin.name(part);
            if not n or not padin.IS_BUTTON[n] then return nil, ('pad: unknown button "%s"'):format(part); end
            list[#list + 1] = n;
        end
        local hold = DEFAULT_HOLD;
        if secs ~= '' then
            local err;
            hold, err = seconds(secs, 'pad');
            if not hold then return nil, err; end
        end
        return { op = 'pad', buttons = list, names = names, hold = hold };
    elseif word == 'stick' then
        local axis, v, secs = rest:match('^(%S+)%s+(%S+)%s*(%S*)$');
        local n = axis and padin.name(axis);
        if not n or not padin.IS_AXIS[n] then return nil, 'stick: lx|ly|rx|ry|lt|rt value [seconds]'; end
        local value = tonumber(v);
        if not value or value < -1 or value > 1 then return nil, 'stick: a value from -1 to 1'; end
        local hold = 0.5;
        if secs ~= '' then
            local err;
            hold, err = seconds(secs, 'stick');
            if not hold then return nil, err; end
        end
        return { op = 'stick', axis = n, value = value, hold = hold };
    elseif word == 'check' then
        local c, err = M.check(rest);
        if not c then return nil, err; end
        return { op = 'check', check = c };
    elseif word == 'waitfor' then
        local secs, crest = rest:match('^(%S+)%s+(.+)$');
        if not secs then return nil, 'waitfor: seconds check'; end
        local sv, err = seconds(secs, 'waitfor');
        if not sv then return nil, err; end
        local c, cerr = M.check(crest);
        if not c then return nil, 'waitfor: ' .. cerr; end
        return { op = 'waitfor', secs = sv, check = c };
    end
    return nil, ('unknown step "%s"'):format(word);
end

---A whole file: steps (each with .n, its line number), or nil and every error ("line 3: ...").
function M.parse(text)
    local steps, errs = {}, {};
    local n = 0;
    for raw in (text .. '\n'):gmatch('([^\n]*)\n') do
        n = n + 1;
        local step, err = M.line(raw);
        if step then
            step.n = n;
            step.src = raw:gsub('\r', ''):match('^%s*(.-)%s*$');
            steps[#steps + 1] = step;
        elseif err then
            errs[#errs + 1] = ('line %d: %s'):format(n, err);
        end
    end
    local first = steps[1];
    if #errs == 0 and (not first or first.op ~= 'char') then
        errs[#errs + 1] = 'the first step must be "char <name>"';
    end
    for i = 2, #steps do
        if steps[i].op == 'char' then errs[#errs + 1] = ('line %d: only one char'):format(steps[i].n); end
    end
    if #errs > 0 then return nil, errs; end
    return steps;
end

return M;
