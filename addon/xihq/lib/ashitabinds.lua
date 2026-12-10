--[[
* XIHQ - Ashita's own key binds, as its scripts set them at load: scripts\default.txt and every script it /exec's
* (relative to Ashita's folder). Ashita's binds take a key before any add-on, so one on a key of XIHQ's means that
* key never reaches XIHQ (modules/ui/bindask asks about each). Read only: nothing here changes a script.
--]]

local dik = require('modules.keys.dik');

local M = {};

M.DEPTH = 6;   -- /exec within /exec, at most

-- Ashita's key names that aren't XIHQ's (DirectInput's names, lowercased); the rest come from modules/keys/dik.
M.ALIAS = {
    escape = 0x01, esc = 0x01, minus = 0x0C, equals = 0x0D, back = 0x0E, backspace = 0x0E, tab = 0x0F,
    lbracket = 0x1A, rbracket = 0x1B, ['return'] = 0x1C, enter = 0x1C, semicolon = 0x27, apostrophe = 0x28,
    grave = 0x29, backslash = 0x2B, comma = 0x33, period = 0x34, slash = 0x35, multiply = 0x37, space = 0x39,
    capital = 0x3A, capslock = 0x3A, numlock = 0x45, scroll = 0x46, subtract = 0x4A, add = 0x4E, decimal = 0x53,
    numpadenter = 0x9C, divide = 0xB5, home = 0xC7, up = 0xC8, prior = 0xC9, pageup = 0xC9, left = 0xCB,
    right = 0xCD, ['end'] = 0xCF, down = 0xD0, next = 0xD1, pagedown = 0xD1, insert = 0xD2, delete = 0xD3,
};
local CODES;
local function codes()
    if CODES then return CODES; end
    CODES = {};
    for k = 1, 0xFF do
        local n = dik.name(k);
        if n and not n:find('^Key 0x') then
            n = n:lower():gsub('%s+', '');
            CODES[n] = CODES[n] or k;
            local d = n:match('^num(%d)$');
            if d then CODES['numpad' .. d] = k; end
        end
    end
    for n, k in pairs(M.ALIAS) do CODES[n] = k; end
    return CODES;
end

---A bind's key as Ashita writes it ("^!I": Ctrl+Alt+I): XIHQ's key (dik, with its Shift / Ctrl / Alt bits), and
---whether Win (@) or Apps (#) is held too (XIHQ binds neither). nil for a key not known.
function M.key(token)
    if type(token) ~= 'string' or token == '' then return nil; end
    local mods, other = 0, false;
    local i = 1;
    while i < #token do
        local c = token:sub(i, i);
        if c == '^' then mods = bit.bor(mods, dik.CTRL);
        elseif c == '!' then mods = bit.bor(mods, dik.ALT);
        elseif c == '+' then mods = bit.bor(mods, dik.SHIFT);
        elseif c == '@' or c == '#' then other = true;
        else break; end
        i = i + 1;
    end
    local base = codes()[token:sub(i):lower()];
    if not base then return nil; end
    return base + mods, other;
end

---One script line: { kind = 'bind', token, key, other, up, cmd }, { kind = 'unbind', token, key, up },
---{ kind = 'unbindall' }, { kind = 'exec', file } or nil.
function M.parse(line)
    line = tostring(line or ''):gsub('^%s+', ''):gsub('%s+$', '');
    local verb, rest = line:match('^/(%S+)%s*(.*)$');
    if not verb then return nil; end
    verb = verb:lower();
    if verb == 'unbindall' then return { kind = 'unbindall' }; end
    if verb == 'exec' then
        local f = rest:match('^"(.-)"') or rest:match('^(%S+)');
        return f and { kind = 'exec', file = f } or nil;
    end
    if verb ~= 'bind' and verb ~= 'unbind' then return nil; end
    local up = false;
    -- flags (-x) and Ashita's up / down variants, before the key or right after it
    local token;
    while true do
        local t, r = rest:match('^(%S+)%s*(.*)$');
        if not t then return nil; end
        local lt = t:lower();
        if t:sub(1, 1) == '-' and #t > 1 then rest = r;
        elseif (lt == 'up' or lt == 'down') and token == nil and M.key(r:match('^(%S+)') or '') then
            up = lt == 'up'; rest = r;
        else token, rest = t, r; break; end
    end
    local lr = rest:lower();
    if lr:match('^up%s') or lr:match('^down%s') then
        up = lr:sub(1, 2) == 'up';
        rest = rest:gsub('^%S+%s*', '');
    end
    local key, other = M.key(token);
    if not key then return nil; end
    if verb == 'unbind' then return { kind = 'unbind', token = token, key = key, other = other, up = up }; end
    if rest == '' then return nil; end
    return { kind = 'bind', token = token, key = key, other = other, up = up, cmd = rest };
end

---A bind's place: its key, Win / Apps (any) and up kept apart (Win+I is not I).
function M.slot(p) return p.key .. (p.other and ':w' or '') .. (p.up and ':up' or ''); end

M.open = function (path) return io.open(path, 'r'); end   -- (a seam: tests give their own)

---The binds the scripts leave set, in order of the scripts read: { [token..up] = bind }. root: Ashita's folder.
function M.read(root, file, binds, seen, depth)
    binds, seen, depth = binds or {}, seen or {}, depth or 0;
    file = file or 'default.txt';
    if not file:find('%.[%w]+$') then file = file .. '.txt'; end
    local path = (tostring(root or ''):gsub('[\\/]+$', '')) .. '/scripts/' .. file:gsub('\\', '/');
    local id = path:lower();
    if seen[id] or depth > M.DEPTH then return binds; end
    seen[id] = true;
    local okF, f = pcall(M.open, path);
    if not okF or not f then return binds; end
    for line in f:lines() do
        local p = M.parse(line);
        if p and p.kind == 'bind' then
            p.file = file;
            binds[M.slot(p)] = p;
        elseif p and p.kind == 'unbind' then
            binds[M.slot(p)] = nil;
        elseif p and p.kind == 'unbindall' then
            for k in pairs(binds) do binds[k] = nil; end
        elseif p and p.kind == 'exec' then
            M.read(root, p.file, binds, seen, depth + 1);
        end
    end
    pcall(function () f:close(); end);
    return binds;
end

---The binds on XIHQ's keys: own = { { key, id, label } } (modules/keys bindList). A list of
---{ key, token, cmd, id, label, name } (name: the key as XIHQ names it), in key order.
function M.conflicts(binds, own)
    local byKey = {};
    for _, o in ipairs(own or {}) do if o.key and o.key ~= 0 and not byKey[o.key] then byKey[o.key] = o; end end
    local out = {};
    for _, b in pairs(binds or {}) do
        local o = not b.up and not b.other and byKey[b.key];
        if o then
            out[#out + 1] = { key = b.key, token = b.token, cmd = b.cmd, id = o.id, label = o.label,
                name = dik.name(b.key), file = b.file };
        end
    end
    table.sort(out, function (a, b) return a.key < b.key; end);
    return out;
end

return M;
