--[[
* XIHQ - zlib inflate (RFC 1950 / 1951) in plain LuaJIT, for files Ashita gives no decompressor for (the
* server's zone meshes, lib/ximesh.lua). Written from the DEFLATE specification: stored, fixed and dynamic
* Huffman blocks, decoded a code length at a time (canonical codes: counts per length, symbols in order).
*
* M.zlib(data, step) -> buffer (uint8_t[]), length. data: the compressed bytes as a string. step: called
* every M.STEP bytes written (a coroutine's yield, to spread the work over frames); may be nil.
* Errors (bad data) are raised with error().
--]]

local ffi = require('ffi');
local bit = require('bit');
local band, bor, lshift, rshift = bit.band, bit.bor, bit.lshift, bit.rshift;

local M = { STEP = 65536 };

local LBASE = { [0] = 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115,
    131, 163, 195, 227, 258 };
local LEXT  = { [0] = 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 };
local DBASE = { [0] = 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537,
    2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 };
local DEXT  = { [0] = 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12,
    13, 13 };
local ORDER = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 };

---A Huffman table from code lengths (lengths[0..n-1]): counts of codes per length, symbols by code.
local function huffman(lengths, n)
    local count, offs, symbol = {}, {}, {};
    for len = 0, 15 do count[len] = 0; end
    for s = 0, n - 1 do count[lengths[s]] = count[lengths[s]] + 1; end
    offs[1] = 0;
    for len = 1, 14 do offs[len + 1] = offs[len] + count[len]; end
    for s = 0, n - 1 do
        local len = lengths[s];
        if len ~= 0 then symbol[offs[len]] = s; offs[len] = offs[len] + 1; end
    end
    return { count = count, symbol = symbol };
end

function M.zlib(data, step)
    local inLen = #data;
    local src = ffi.cast('const uint8_t*', data);
    local pos = 0;           -- next input byte
    local bitbuf, bitcnt = 0, 0;

    local cap = math.max(65536, inLen * 4);
    local out = ffi.new('uint8_t[?]', cap);
    local n = 0;             -- bytes written
    local nextStep = M.STEP;

    local function need(more)
        if n + more <= cap then return; end
        local ncap = cap;
        while n + more > ncap do ncap = ncap * 2; end
        local nb = ffi.new('uint8_t[?]', ncap);
        ffi.copy(nb, out, n);
        out, cap = nb, ncap;
    end

    local function bits(k)
        while bitcnt < k do
            if pos >= inLen then error('inflate: out of input'); end
            bitbuf = bor(bitbuf, lshift(src[pos], bitcnt));
            pos = pos + 1;
            bitcnt = bitcnt + 8;
        end
        local v = band(bitbuf, lshift(1, k) - 1);
        bitbuf = rshift(bitbuf, k);
        bitcnt = bitcnt - k;
        return v;
    end

    local function decode(h)
        local code, first, index = 0, 0, 0;
        local count, symbol = h.count, h.symbol;
        for len = 1, 15 do
            code = bor(code, bits(1));
            local c = count[len];
            if code - c < first then return symbol[index + (code - first)]; end
            index = index + c;
            first = lshift(first + c, 1);
            code = lshift(code, 1);
        end
        error('inflate: bad code');
    end

    local function codes(lit, dist)
        while true do
            local sym = decode(lit);
            if sym < 256 then
                need(1);
                out[n] = sym;
                n = n + 1;
            elseif sym == 256 then
                return;
            else
                sym = sym - 257;
                if sym >= 29 then error('inflate: bad length'); end
                local len = LBASE[sym] + bits(LEXT[sym]);
                local ds = decode(dist);
                if ds >= 30 then error('inflate: bad distance'); end
                local d = DBASE[ds] + bits(DEXT[ds]);
                if d > n then error('inflate: distance too far'); end
                need(len);
                for _ = 1, len do   -- may overlap what it writes: byte by byte
                    out[n] = out[n - d];
                    n = n + 1;
                end
            end
            if step and n >= nextStep then nextStep = n + M.STEP; step(); end
        end
    end

    local fixedLit, fixedDist;
    local function fixed()
        if not fixedLit then
            local l = {};
            for s = 0, 143 do l[s] = 8; end
            for s = 144, 255 do l[s] = 9; end
            for s = 256, 279 do l[s] = 7; end
            for s = 280, 287 do l[s] = 8; end
            fixedLit = huffman(l, 288);
            local d = {};
            for s = 0, 29 do d[s] = 5; end
            fixedDist = huffman(d, 30);
        end
        codes(fixedLit, fixedDist);
    end

    local function dynamic()
        local nlen, ndist, ncode = bits(5) + 257, bits(5) + 1, bits(4) + 4;
        if nlen > 286 or ndist > 30 then error('inflate: bad counts'); end
        local lengths = {};
        for i = 0, 18 do lengths[i] = 0; end
        for i = 1, ncode do lengths[ORDER[i]] = bits(3); end
        local lencode = huffman(lengths, 19);
        local all, i = {}, 0;
        while i < nlen + ndist do
            local sym = decode(lencode);
            if sym < 16 then
                all[i] = sym; i = i + 1;
            else
                local len, rep = 0, 0;
                if sym == 16 then
                    if i == 0 then error('inflate: repeat with no length'); end
                    len, rep = all[i - 1], 3 + bits(2);
                elseif sym == 17 then
                    rep = 3 + bits(3);
                else
                    rep = 11 + bits(7);
                end
                if i + rep > nlen + ndist then error('inflate: too many lengths'); end
                for _ = 1, rep do all[i] = len; i = i + 1; end
            end
        end
        local lit, dist = {}, {};
        for s = 0, nlen - 1 do lit[s] = all[s]; end
        for s = 0, ndist - 1 do dist[s] = all[nlen + s]; end
        codes(huffman(lit, nlen), huffman(dist, ndist));
    end

    local function stored()
        bitbuf, bitcnt = 0, 0;   -- to the byte
        if pos + 4 > inLen then error('inflate: out of input'); end
        local len = src[pos] + src[pos + 1] * 256;
        pos = pos + 4;           -- LEN and NLEN
        if pos + len > inLen then error('inflate: out of input'); end
        need(len);
        ffi.copy(out + n, src + pos, len);
        n, pos = n + len, pos + len;
        if step and n >= nextStep then nextStep = n + M.STEP; step(); end
    end

    -- the zlib header: deflate, a window, no preset dictionary
    if inLen < 2 or band(src[0], 0x0F) ~= 8 or (src[0] * 256 + src[1]) % 31 ~= 0 or band(src[1], 0x20) ~= 0 then
        error('inflate: not zlib data');
    end
    pos = 2;
    repeat
        local last = bits(1);
        local kind = bits(2);
        if kind == 0 then stored();
        elseif kind == 1 then fixed();
        elseif kind == 2 then dynamic();
        else error('inflate: bad block type'); end
    until last == 1
    return out, n;
end

return M;
