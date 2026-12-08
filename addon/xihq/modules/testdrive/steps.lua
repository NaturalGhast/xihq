--[[
* XIHQ - test driver: a step file read into steps (modules/testdrive). Debug only: not in release zips.
*
* One step a line; '#' starts a comment line. The first step must be `char <name>`: the run stops unless that
* character is the one logged in. See docs in the shared notes (testdrive-how-to.md) and M.USAGE.
--]]

local dik = require('modules.keys.dik');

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
    'shot [hide]                  a screenshot (Ashita\'s screenshot plugin), path logged',
    'state                        logs zone, position, target, open game menu',
    'log <text>                   a line in the log',
};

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
        if rest ~= '' and rest:lower() ~= 'hide' then return nil, 'shot: nothing or "hide"'; end
        return { op = 'shot', hide = rest:lower() == 'hide' };
    elseif word == 'state' then
        return { op = 'state' };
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
