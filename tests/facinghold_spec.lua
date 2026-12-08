-- Tests for lib/facinghold: the call it puts over the game's three "locked on?" checks, the stub's bytes, the actor
-- it names, and the code put back.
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

-- Memory: address -> byte. The game's code at three places, the stub where alloc puts it, an actor and its vtable.
local mem, freed;
local SITE = { 0x10000, 0x20000, 0x30000 };
local STUB = 0x900000;
local ACTOR, VTABLE, FREE_FN = 0x500000, 0x510000, 0x520000;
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
local function le(v) return string.char(v % 256, math.floor(v / 256) % 256, math.floor(v / 65536) % 256, math.floor(v / 16777216) % 256); end

local function fresh()
    mem, freed = {}, {};
    for i, s in ipairs(hold.SITES) do put(SITE[i] + s.at, s.orig); end
    put(ACTOR, le(VTABLE));
    put(VTABLE + 0x330, le(FREE_FN));
    put(FREE_FN, hold.FREE_FN);
    hold.find = function (sig)
        for i, s in ipairs(hold.SITES) do if s.sig == sig then return SITE[i]; end end
        return 0;
    end
    hold.alloc = function () return STUB; end
    hold.free = function (p) freed[#freed + 1] = p; end
    hold.addr = function (p) return p; end
    hold.read = get;
    hold.read32 = u32;
    hold.writeCode = function (at, s) put(at, s); return true; end
    hold.setActor = function (base, v) put(base + 4, le(v)); end
    hold.hook, hold.actor, hold.ready, hold.badActor = nil, nil, nil, nil;
end

test('the signatures: each reaches past its site, which calls the vtable check named', function ()
    eq(#hold.SITES, 3);
    for _, s in ipairs(hold.SITES) do
        eq(#s.sig, 2 * (s.at + 10 + 4), s.name .. ': the sig reaches past the site');
        eq(s.sig:sub(2 * s.at + 1, 2 * s.at + 20), ('?'):rep(20), s.name .. ': the site left out');
        eq(#s.orig, 10);
        local fn = s.orig:sub(7, 8);
        eq(fn == '\x40\x03' and 1 or 0, s.answer, s.name .. ': +0x340 answers 1, +0x330 answers 0');
    end
end);

test('nothing hooked until it is wanted; held: each check calls its stub, which answers for the actor named', function ()
    fresh();
    eq(hold.set(nil), false, 'letting go of nothing');
    eq(hold.hook, nil, 'not hooked');
    eq(hold.set(ACTOR), true, 'held');
    eq(get(STUB, 4), 'XIFF');
    eq(u32(STUB + 4), ACTOR, 'the actor named');
    for i, s in ipairs(hold.SITES) do
        local at = SITE[i] + s.at;
        eq(mem[at], 0xE8, s.name .. ': a call');
        local to = at + 5 + s32(at + 1);
        eq(to, STUB + 8 + (i - 1) * hold.CODE, s.name .. ': to its part of the stub');
        eq(get(at + 5, 5), '\x90\x90\x90\x90\x90', s.name .. ': the rest nops');
        eq(get(to, 10), s.orig, s.name .. ': the game check first');
        eq(get(to + 10, 2), '\x3B\x35', s.name .. ': cmp esi, [actor]');
        eq(u32(to + 12), STUB + 4);
        eq(get(to + 16, 2), '\x75\x02', 'jne past');
        eq(get(to + 18, 2), s.answer == 1 and '\xB0\x01' or '\x30\xC0', s.name .. ': the answer locked on gives');
        eq(mem[to + 20], 0xC3, 'ret');
    end
    hold.set(nil);
    eq(u32(STUB + 4), 0, 'let go: no actor named');
    eq(mem[SITE[2] + hold.SITES[2].at], 0xE8, 'still hooked (the name does it)');
end);

test('a pointer that is no actor is never named', function ()
    fresh();
    put(0x600000, le(0x610000)); put(0x610330, le(0x620000)); put(0x620000, '\x8A\x81\xFB\x00\x00\x00\xC3');
    eq(hold.set(0x600000), false);
    eq(hold.hook, nil, 'not even hooked');
    eq(hold.set(ACTOR), true, 'an actor is');
    eq(hold.set(0x600000), false, 'and the other let go of');
    eq(u32(STUB + 4), 0);
end);

test('put back on unload, the stub freed', function ()
    fresh();
    hold.set(ACTOR);
    hold.restore();
    for i, s in ipairs(hold.SITES) do eq(get(SITE[i] + s.at, 10), s.orig, s.name .. ' as it was'); end
    eq(freed[1], STUB);
    eq(hold.hook, nil);
end);

test('a site not as expected: nothing changed, never held', function ()
    fresh();
    put(SITE[3] + hold.SITES[3].at, ('\xCC'):rep(10));
    eq(hold.set(ACTOR), false);
    eq(get(SITE[1] + hold.SITES[1].at, 10), hold.SITES[1].orig, 'the others left alone');
    eq(hold.set(ACTOR), false, 'and not tried again');
end);

test('left hooked by an earlier load: hooked again over it', function ()
    fresh();
    hold.set(ACTOR);
    local old = STUB;
    hold.hook, hold.actor, hold.ready = nil, nil, nil;      -- (unloaded without putting it back)
    STUB = 0xA00000;
    eq(hold.set(ACTOR), true, 'held');
    for i, s in ipairs(hold.SITES) do
        local at = SITE[i] + s.at;
        eq(at + 5 + s32(at + 1), STUB + 8 + (i - 1) * hold.CODE, s.name .. ': calls the new stub');
    end
    hold.restore();
    eq(get(SITE[1] + hold.SITES[1].at, 10), hold.SITES[1].orig);
    STUB = old;
end);

return results;
