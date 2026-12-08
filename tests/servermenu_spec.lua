-- Tests for the server's own menus (the game's "gmtell", e.g. XI Forever's Boot Camp NPC): read from the
-- game's records (lib/servermenu) and asked in XIHQ's choice box, answered with the game's keys. The game's
-- memory is a stand-in laid out as its code fills it.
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
local sm = require('lib.servermenu');

-- a stand-in memory: 32-bit words and bytes at addresses
local mem;
local CODE, IDX, RECS = 0x1000, 0x2000, 0x3000;
local function w32(a, v) for k = 0, 3 do mem[a + k] = math.floor(v / 256 ^ k) % 256; end end
local function fresh()
    mem = {};
    sm.at = nil;
    sm.find = function () return CODE; end
    sm.r32 = function (a) local v = 0; for k = 3, 0, -1 do v = v * 256 + (mem[a + k] or 0); end return v; end
    sm.rstr = function (a, n)
        local c = {};
        for k = 0, n - 1 do c[#c + 1] = string.char(mem[a + k] or 0); end
        return table.concat(c);
    end
    -- the routine's instructions: the index's, the text's and the records' addresses
    w32(CODE + sm.IDX, IDX); w32(CODE + sm.TEXT, RECS + 0x24); w32(CODE + sm.RECS, RECS);
end

-- Lays out a record the way the game's routine leaves it, from the line the server sent.
local function fill(n, line)
    w32(IDX, n);
    local rec = RECS + n * sm.SIZE;
    local text = rec + sm.TEXT_AT;
    for k = 0, sm.SIZE - sm.TEXT_AT - 1 do mem[text + k] = 0; end
    local tokens, at = {}, 0;
    local i = 1;
    while i <= #line do
        local c = line:sub(i, i);
        if c == '"' then
            local j = line:find('"', i + 1, true) or (#line + 1);
            tokens[#tokens + 1] = { at + 1, line:sub(i + 1, j - 1) };   -- its quote became a space, skipped
            i = j + 1;
        elseif c == ' ' then
            i = i + 1;
        else
            local j = line:find(' ', i, true) or (#line + 1);
            tokens[#tokens + 1] = { at, line:sub(i, j - 1) };
            i = j;
        end
        -- the text in memory: the same bytes, the cuts made NULs
        at = i - 1;
    end
    for k = 1, #line do
        local c = line:sub(k, k);
        mem[text + k - 1] = (c == '"') and 0x20 or c:byte();
    end
    for k, t in ipairs(tokens) do
        local p = text + t[1];
        for j = 1, #t[2] do mem[p + j - 1] = t[2]:byte(j); end
        mem[p + #t[2]] = 0;
        if k == 1 then w32(rec, p); else w32(rec + 4 + 4 * (k - 2), p); end
    end
    return rec;
end

test('reads the title and options the game cut from the server\'s line', function ()
    fresh();
    fill(2, '"Boot Camp (record 4:00, Lifebringer)" "Start training!" "How does it work?" "Never mind"');
    local m = sm.read();
    eq(m.title, 'Boot Camp (record 4:00, Lifebringer)', 'title');
    eq(#m.options, 3, 'three options');
    eq(m.options[1], 'Start training!'); eq(m.options[2], 'How does it work?'); eq(m.options[3], 'Never mind');
end);

test('a shorter menu after a longer one: the old options\' pointers are not read as its own', function ()
    fresh();
    local rec = fill(0, '"Old" "One" "Two" "Three" "Four"');
    fill(0, '"New title" "Yes" "No"');
    -- the routine wrote only the new tokens' pointers: the 3rd and 4th still point into the old text
    eq(sm.r32(rec + 4 + 4 * 2) ~= 0, true, '(a stale pointer is there)');
    local m = sm.read();
    eq(m.title, 'New title');
    eq(#m.options, 2, 'only Yes and No');
end);

test('a layout not as worked out (the text not 0x24 into the record): nothing read', function ()
    fresh();
    w32(CODE + sm.TEXT, RECS + 0x30);
    fill(0, '"T" "A"');
    eq(sm.read(), nil, 'not read');
    fresh();
    sm.find = function () return 0; end
    eq(sm.read(), nil, 'not found: nil');
end);

-- ---------------------------------------------------------------- the choice box

_G.ImGuiWindowFlags_NoDecoration = 0;
package.loaded['imgui'] = setmetatable({}, { __index = function () return function () end; end });
package.loaded['modules.ui.theme'] = { s = 1, C = {}, u32 = function () return 0; end };
package.loaded['modules.ui.widgets'] = {};
package.loaded['lib.gamestate'] = { menu = function () return ''; end };
package.loaded['lib.eventdata'] = {};
local choice = require('modules.ui.windows.choice');

test('a server menu goes in XIHQ\'s choice box with XIHQ on, answered with the game\'s keys', function ()
    fresh();
    fill(1, '"Boot Camp" "Start training!" "How does it work?" "Never mind"');
    local menu, on = 'gmtell', true;
    local clock, taps = 10, {};
    choice.menu = function () return menu; end
    choice.serverOn = function () return on; end
    choice.now = function () return clock; end
    choice.tap = function (k) taps[#taps + 1] = k; end
    choice.q, choice.tries, choice.leftToGame = nil, nil, nil;
    choice.tick(false);   -- no event running: still taken
    eq(choice.q ~= nil, true, 'read');
    eq(choice.q.server, true, 'a server menu');
    eq(choice.q.question, 'Boot Camp');
    eq(#choice.q.list, 3); eq(choice.q.list[3][1], 'Never mind');
    eq(choice.q.cursor, 1, 'the game\'s cursor starts on the first');
    -- Down once by the player, then "Never mind" clicked: one more Down, then Enter
    choice.cursorKey(1);
    choice.choose(3);
    for _ = 1, 5 do clock = clock + 0.2; choice.tick(false); end
    eq(table.concat(taps, ','), table.concat({ 0xD0, 0x1C }, ','), 'Down, Enter');
    -- the game closes it: gone
    menu = '';
    choice.tick(false);
    eq(choice.q, nil, 'closed');
    -- classic mode: the game's own menu
    menu, on = 'gmtell', false;
    choice.tick(false);
    eq(choice.q, nil, 'XIHQ off: not taken');
    -- not readable: left to the game (its own box shows)
    on = true;
    sm.at = false;
    for _ = 1, 30 do choice.tick(false); end
    eq(choice.leftToGame, true, 'left to the game');
    menu = ''; choice.tick(false);
    eq(choice.leftToGame, nil, 'forgotten once closed');
end);

return results;
