-- Tests for lib/offthread: the block the thread's code reads, the call's memory, and its answer, with the
-- system stood in (no threads here: the tests aren't a 32-bit process). The x86 itself was run for real in a
-- 32-bit process (CreateProcessA, ShellExecuteA, MulDiv, a call with no arguments).
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

local ffi = require('ffi');
package.loaded['lib.offthread'] = nil;
local ot = require('lib.offthread');

local keep, freed, closed, threads, ended;
local function fresh(is32)
    keep, freed, closed, threads, ended = {}, {}, 0, {}, false;
    ot.sys = {
        is32 = function () return is32 ~= false; end,
        alloc = function (n)
            local b = ffi.new('uint8_t[?]', n);
            keep[#keep + 1] = b;
            return ffi.cast('void*', b);
        end,
        free = function (p) freed[#freed + 1] = p; end,
        proc = function (dll, name)
            if name == 'Missing' then return nil; end
            return ffi.cast('void*', name == 'GetLastError' and 0x3000 or 0x1000);
        end,
        code = function () return ffi.cast('void*', 0x2000); end,
        thread = function (start, param) threads[#threads + 1] = { start = start, param = param }; return 'T'; end,
        ended = function () return ended; end,
        close = function () closed = closed + 1; end,
    };
end

test('the code is the x86 that was run in a 32-bit process', function ()
    local hex = ot.CODE:gsub('.', function (c) return ('%02X'):format(c:byte()); end);
    eq(hex, '568B742408' .. '8B463C85C074066A066A00FFD0' .. '8B4E04E307FF748E044975F9FF16894630'
        .. 'FF5634894638' .. '837E40007403FF5640' .. '8B46305EC20400');
end);

test('go: COM only when asked (the shell wants it)', function ()
    fresh();
    ot.go(ot.new(), 'k', 'F', {});
    local w = ffi.cast('uint32_t*', threads[1].param);
    eq(w[15], 0); eq(w[16], 0);
    ot.go(ot.new(), 'k', 'F', {}, true);
    w = ffi.cast('uint32_t*', threads[2].param);
    eq(w[15], 0x1000, 'CoInitializeEx'); eq(w[16], 0x1000, 'CoUninitialize');
end);

test('shell: ShellExecuteExA with COM, the answer on the game\'s thread later; none while it runs', function ()
    fresh();
    ot.pending = {};
    local got;
    eq(ot.shell('https://x.test/a', nil, 1, function (ok, err) got = { ok, err }; end), true);
    local w = ffi.cast('uint32_t*', threads[1].param);
    eq(w[1], 1, 'one argument: the struct');
    eq(w[15] ~= 0, true, 'COM');
    local s = ffi.cast('xihq_ot_SEI*', keep[1]);   -- the first memory the call asked for
    eq(s.cbSize, ffi.sizeof('xihq_ot_SEI')); eq(s.cbSize, ffi.abi('32bit') and 60 or 112, "SHELLEXECUTEINFOA's size");
    eq(s.fMask, 0x500, 'NOASYNC, no error boxes');
    eq(s.nShow, 1);
    eq(ffi.string(s.lpVerb), 'open'); eq(ffi.string(s.lpFile), 'https://x.test/a');
    eq(s.lpParameters == nil, true);
    ot.tick();
    eq(got, nil, 'still opening');
    w[12], w[14] = 0, 1155;
    ended = true;
    ot.tick();
    eq(got[1], false); eq(got[2], 1155);
    eq(#ot.pending, 0);
    ended = false;
    ot.shell('https://x.test/b', nil, 1, function (ok) got = ok; end);
    w = ffi.cast('uint32_t*', threads[2].param);
    w[12] = 1; ended = true;
    ot.tick();
    eq(got, true);
end);

test('shell: not a 32-bit process: false, nothing pending', function ()
    fresh(false);
    ot.pending = {};
    eq(ot.shell('https://x.test/', nil, 1), false);
    eq(#ot.pending, 0);
end);

test('go: the block holds the function, the count, the arguments in order, and GetLastError', function ()
    fresh();
    local job = ot.new();
    eq(ot.go(job, 'kernel32.dll', 'MulDiv', { 6, 7, 2 }), true);
    eq(#threads, 1);
    local w = ffi.cast('uint32_t*', threads[1].param);
    eq(w[0], 0x1000); eq(w[1], 3);
    eq(w[2], 6); eq(w[3], 7); eq(w[4], 2);
    eq(w[13], 0x3000);
    eq(tonumber(ffi.cast('uintptr_t', threads[1].start)), 0x2000);
end);

test('go: false is 0, a negative number its 32 bits; nothing started for what it can\'t do', function ()
    fresh();
    local job = ot.new();
    eq(ot.go(job, 'k', 'F', { false, -1 }), true);
    local w = ffi.cast('uint32_t*', threads[1].param);
    eq(w[2], 0); eq(w[3], 0xFFFFFFFF);
    local ok, why = ot.go(ot.new(), 'k', 'F', { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 });
    eq(ok, false); eq(why, 'too many arguments');
    ok, why = ot.go(ot.new(), 'k', 'F', { 'text' });
    eq(ok, false); eq(why:find('string', 1, true) ~= nil, true, 'strings go through M.str');
    ok, why = ot.go(ot.new(), 'k', 'Missing', {});
    eq(ok, false); eq(why, 'Missing not found');
    eq(#threads, 1, 'only the first started');
end);

test('go: not a 32-bit process: nothing is started', function ()
    fresh(false);
    local ok, why = ot.go(ot.new(), 'k', 'F', {});
    eq(ok, false); eq(why, 'not a 32-bit process');
    eq(#threads, 0);
end);

test('str and mem: heap memory, kept with the call', function ()
    fresh();
    local job = ot.new();
    local s = ot.str(job, 'abc');
    eq(ffi.string(s), 'abc');
    local m = ffi.cast('uint8_t*', ot.mem(job, 8));
    eq(m[0], 0);
    eq(#job.mem, 2);
end);

test('result: nil while it runs; then its result and last error, once', function ()
    fresh();
    local job = ot.new();
    ot.go(job, 'k', 'F', {});
    eq(ot.result(job), nil);
    local w = ffi.cast('uint32_t*', threads[1].param);
    w[12], w[14] = 1, 0;
    ended = true;
    local r, e = ot.result(job);
    eq(r, 1); eq(e, 0);
    eq(closed, 1, 'the thread let go');
    r = ot.result(job);
    eq(r, 1, 'kept');
    eq(closed, 1);
end);

test('free: done, the memory goes back; still running, it stays (the thread may still use it)', function ()
    fresh();
    local job = ot.new();
    ot.str(job, 'x');
    ot.go(job, 'k', 'F', {});
    eq(ot.free(job), false, 'still running');
    eq(#freed, 0);
    eq(closed, 1);
    local done = ot.new();
    ot.str(done, 'y');
    ot.go(done, 'k', 'F', {});
    ended = true;
    eq(ot.free(done), true);
    eq(#freed, 2, 'the string and the block');
end);

return results;
