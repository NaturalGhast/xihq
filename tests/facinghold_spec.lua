-- Tests for lib/facinghold: the call it puts over the game's two "camera-lock key held?" checks, the stub's bytes,
-- its flag, and the code put back.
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
package.loaded['lib.facinghold'] = nil;
local hold = require('lib.facinghold');

-- Memory: address -> byte. The game's code at two places, the stub where alloc puts it.
local mem, freed;
local SITE = { 0x10000, 0x20000 };
local STUB = 0x900000;
local function put(at, s) for i = 1, #s do mem[at + i - 1] = s:byte(i); end end
local function get(at, n)
    local t = {};
    for i = 1, n do
        local b = mem[at + i - 1];
        if not b then error(('unmapped %08X'):format(at + i - 1)); end
        t[i] = string.char(b);
    end
    return table.concat(t);
end
local function u32(at) local s = get(at, 4); local a, b, c, d = s:byte(1, 4); return a + b * 256 + c * 65536 + d * 16777216; end
local function s32(at) local v = u32(at); return v >= 0x80000000 and v - 0x100000000 or v; end

local function fresh()
    mem, freed = {}, {};
    for i, s in ipairs(hold.SITES) do put(SITE[i] + hold.AT, s.orig); end
    hold.find = function (sig)
        for i, s in ipairs(hold.SITES) do if s.sig == sig then return SITE[i]; end end
        return 0;
    end
    hold.alloc = function () return STUB; end
    hold.free = function (p) freed[#freed + 1] = p; end
    hold.addr = function (p) return p; end
    hold.read = get;
    hold.writeCode = function (at, s) put(at, s); return true; end
    hold.setFlag = function (base, v) mem[base + 4] = v; end
    hold.hook, hold.on, hold.ready = nil, nil, nil;
end

test('the two signatures differ only in which register carries the vtable', function ()
    eq(#hold.SITES, 2);
    for _, s in ipairs(hold.SITES) do
        eq(#s.sig, 2 * (hold.AT + 10 + 4), s.name .. ': the sig reaches past the site');
        eq(#s.orig, 10);
        eq(s.orig:sub(5, 10), (s.orig:byte(6) == 0x92 and '\xFF\x92' or '\xFF\x90') .. '\x40\x03\x00\x00', 'call [reg+0x340]');
    end
end);

test('nothing hooked until it is wanted; held: both checks call the stub, which ors in the flag', function ()
    fresh();
    eq(hold.set(false), false, 'letting go of nothing');
    eq(hold.hook, nil, 'not hooked');
    eq(get(SITE[1] + hold.AT, 10), hold.SITES[1].orig);
    eq(hold.set(true), true, 'held');
    eq(get(STUB, 4), 'XIFF');
    eq(mem[STUB + 4], 1, 'the flag set');
    for i, s in ipairs(hold.SITES) do
        local at = SITE[i] + hold.AT;
        eq(mem[at], 0xE8, s.name .. ': a call');
        local to = at + 5 + s32(at + 1);
        eq(to, STUB + 8 + (i - 1) * 17, s.name .. ': to its part of the stub');
        eq(get(at + 5, 5), '\x90\x90\x90\x90\x90', s.name .. ': the rest nops');
        eq(get(to, 10), s.orig, s.name .. ': the game check first');
        eq(get(to + 10, 2), '\x0A\x05', s.name .. ': or al, [flag]');
        eq(u32(to + 12), STUB + 4);
        eq(mem[to + 16], 0xC3, 'ret');
    end
    hold.set(false);
    eq(mem[STUB + 4], 0, 'let go: the flag cleared');
    eq(mem[SITE[2] + hold.AT], 0xE8, 'still hooked (the flag does it)');
end);

test('put back on unload, the stub freed', function ()
    fresh();
    hold.set(true);
    hold.restore();
    for i, s in ipairs(hold.SITES) do eq(get(SITE[i] + hold.AT, 10), s.orig, s.name .. ' as it was'); end
    eq(freed[1], STUB);
    eq(hold.hook, nil);
end);

test('a site not as expected: nothing changed, never held', function ()
    fresh();
    put(SITE[2] + hold.AT, '\xCC\xCC\xCC\xCC\xCC\xCC\xCC\xCC\xCC\xCC');
    eq(hold.set(true), false);
    eq(get(SITE[1] + hold.AT, 10), hold.SITES[1].orig, 'the other one left alone');
    eq(hold.set(true), false, 'and not tried again');
end);

test('left hooked by an earlier load: hooked again over it', function ()
    fresh();
    hold.set(true);
    local old = STUB;
    hold.hook, hold.on, hold.ready = nil, nil, nil;        -- (unloaded without putting it back)
    STUB = 0xA00000;
    eq(hold.set(true), true, 'held');
    for i = 1, 2 do
        local at = SITE[i] + hold.AT;
        eq(at + 5 + s32(at + 1), STUB + 8 + (i - 1) * 17, 'calls the new stub');
    end
    hold.restore();
    eq(get(SITE[1] + hold.AT, 10), hold.SITES[1].orig);
    STUB = old;
end);

return results;
