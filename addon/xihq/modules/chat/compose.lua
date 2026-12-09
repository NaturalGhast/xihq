--[[
* XIHQ - turns what you typed into the command to send, and keeps the channel you're on.
* Pure Lua, so tests can load it.
*
*   hello          -> said on the current channel (/party hello, /tell Bob hello, ...)
*   /p             -> switches the channel to Party, sends nothing
*   /p hello       -> sent to Party once, the channel stays
*   /t Bob         -> switches to tells to Bob
*   /r hi          -> tells hi to whoever last sent you a tell; /r alone switches to them
*   /anything else -> sent as typed
--]]

local M = {};

local aliases = {
    ['/s'] = 'say', ['/say'] = 'say',
    ['/p'] = 'party', ['/party'] = 'party',
    ['/l'] = 'linkshell1', ['/linkshell'] = 'linkshell1', ['/l1'] = 'linkshell1', ['/linkshell1'] = 'linkshell1',
    ['/l2'] = 'linkshell2', ['/linkshell2'] = 'linkshell2',
    ['/t'] = 'tell', ['/tell'] = 'tell',
    ['/sh'] = 'shout', ['/shout'] = 'shout',
    ['/y'] = 'yell', ['/yell'] = 'yell',
    ['/u'] = 'unity', ['/unity'] = 'unity',
    ['/em'] = 'emote', ['/emote'] = 'emote',
};
M.aliases = aliases;

local speak = {
    say = '/say', party = '/party', linkshell1 = '/linkshell', linkshell2 = '/linkshell2', tell = '/tell',
    shout = '/shout', yell = '/yell', unity = '/unity', emote = '/emote',
};
M.speak = speak;

---@param text string What was typed.
---@param state table { channel = 'say', target = 'Bob' | nil, lastTell = 'Zed' | nil } (changed in place on a switch)
---@return string|nil command What to send (nil = nothing).
---@return string|nil err Why nothing was sent, if that's a problem.
function M.compose(text, state)
    text = (text or ''):gsub('^%s+', ''):gsub('%s+$', '');
    if text == '' then return nil; end

    if text:sub(1, 1) ~= '/' then
        local cmd = speak[state.channel] or '/say';
        if state.channel == 'tell' then
            if not state.target or state.target == '' then
                return nil, 'Pick who to tell first: /t Name';
            end
            return ('%s %s %s'):format(cmd, state.target, text);
        end
        return ('%s %s'):format(cmd, text);
    end

    local head, rest = text:match('^(%S+)%s*(.*)$');
    local lower = head:lower();

    if lower == '/r' or lower == '/reply' then
        if not state.lastTell then return nil, 'Nobody has sent you a tell yet.'; end
        if rest == '' then
            state.channel, state.target = 'tell', state.lastTell;
            return nil;
        end
        return ('/tell %s %s'):format(state.lastTell, rest);
    end

    local ch = aliases[lower];
    if ch == 'tell' then
        local name, msg = rest:match('^(%S+)%s*(.*)$');
        if not name then return nil, 'Usage: /t Name [message]'; end
        if msg == '' then
            state.channel, state.target = 'tell', name;
            return nil;
        end
        return ('/tell %s %s'):format(name, msg);
    elseif ch then
        if rest == '' then
            state.channel = ch;
            return nil;
        end
        return ('%s %s'):format(speak[ch], rest);
    end

    return text;
end

---Finds names that complete the last word of text.
---@param text string
---@param names table A list of names to choose from (most recent first).
---@return table matches The full texts that would result, in order.
function M.complete(text, names)
    local prefix, word = text:match('^(.-)(%S*)$');
    if word == '' then return {}; end
    local out, seen, lw = {}, {}, word:lower();
    for _, n in ipairs(names) do
        if n:lower():sub(1, #lw) == lw and not seen[n] then
            seen[n] = true;
            out[#out + 1] = prefix .. n;
        end
    end
    return out;
end

return M;
