--[[
* xifui - the search server's packet wrapping (what the game's search and auction house menus speak to
* xi_search, port 54002): MD5, and Blowfish as the server does it, which differs from the textbook cipher
* in two places:
*
*   - its round function adds ((S1[b] & 1) ^ 32) and ((S3[a] & 1) ^ 32) where the textbook adds S1[b] and
*     XORs S3[a] (a..d the bytes of the half, high to low; S0[d] and S2[c] are added as usual)
*   - the key schedule reads key bytes as signed: a byte of 0x80 or more fills the word above it with ones
*
* A packet:  u16 size | 2 bytes | "IXFF" | body (from 0x08; its type at 0x0B) | MD5 of the body | 4-byte key
* Everything from 0x08 up to the key is enciphered (64-bit blocks, little-endian words), the key isn't.
* The cipher key is MD5 of a fixed 16 bytes and the request's 4-byte key (20 bytes) for a request; for the
* answers, MD5 of those 20 and the request's last 4 body bytes (24).
*
* Bytes are Lua lists of numbers 0-255, index 1 = offset 0.
--]]

local bit = require('bit');
local band, bor, bxor, lshift, rshift, tobit = bit.band, bit.bor, bit.bxor, bit.lshift, bit.rshift, bit.tobit;

local M = {};

-- ---------------------------------------------------------------- MD5 (RFC 1321)

local K, R = {}, {
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
    5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
    4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
    6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
};
for i = 0, 63 do K[i + 1] = tobit(math.floor(math.abs(math.sin(i + 1)) * 4294967296)); end

local function rol(x, n) return bor(lshift(x, n), rshift(x, 32 - n)); end

---MD5 of bytes[from .. from + n - 1] (offsets from 0). Returns 16 bytes.
function M.md5(bytes, from, n)
    from, n = from or 0, n or (#bytes - (from or 0));
    local msg = {};
    for i = 1, n do msg[i] = bytes[from + i] or 0; end
    local bits = n * 8;
    msg[#msg + 1] = 0x80;
    while #msg % 64 ~= 56 do msg[#msg + 1] = 0; end
    for i = 0, 7 do msg[#msg + 1] = math.floor(bits / 2 ^ (8 * i)) % 256; end
    local a0, b0, c0, d0 = tobit(0x67452301), tobit(0xEFCDAB89), tobit(0x98BADCFE), tobit(0x10325476);
    local X = {};
    for chunk = 0, #msg / 64 - 1 do
        local o = chunk * 64;
        for j = 0, 15 do
            local p = o + j * 4;
            X[j] = bor(msg[p + 1], lshift(msg[p + 2], 8), lshift(msg[p + 3], 16), lshift(msg[p + 4], 24));
        end
        local A, B, C, D = a0, b0, c0, d0;
        for i = 0, 63 do
            local F, g;
            if i < 16 then F, g = bor(band(B, C), band(bit.bnot(B), D)), i;
            elseif i < 32 then F, g = bor(band(D, B), band(bit.bnot(D), C)), (5 * i + 1) % 16;
            elseif i < 48 then F, g = bxor(B, C, D), (3 * i + 5) % 16;
            else F, g = bxor(C, bor(B, bit.bnot(D))), (7 * i) % 16; end
            F = tobit(F + A + K[i + 1] + X[g]);
            A, D, C = D, C, B;
            B = tobit(B + rol(F, R[i + 1]));
        end
        a0, b0, c0, d0 = tobit(a0 + A), tobit(b0 + B), tobit(c0 + C), tobit(d0 + D);
    end
    local out = {};
    for _, v in ipairs({ a0, b0, c0, d0 }) do
        for i = 0, 3 do out[#out + 1] = band(rshift(v, 8 * i), 0xFF); end
    end
    return out;
end

---Hex of bytes (for logs and tests).
function M.hex(bytes, from, n)
    local t = {};
    from = from or 0;
    for i = from + 1, from + (n or (#bytes - from)) do t[#t + 1] = ('%02x'):format(bytes[i] or 0); end
    return table.concat(t);
end

-- ---------------------------------------------------------------- Blowfish, the server's way

local INIT;
local function init() if not INIT then INIT = require('lib.xiblowfish_init'); end return INIT; end

local function F(x, S)
    local a, b, c, d = rshift(x, 24), band(rshift(x, 8), 0xFF), band(rshift(x, 16), 0xFF), band(x, 0xFF);
    return tobit(bxor(band(S[256 + b], 1), 32) + bxor(band(S[768 + a], 1), 32) + S[512 + c] + S[d]);
end

local function encipher(l, r, P, S)
    for i = 0, 15 do
        l = bxor(l, P[i]);
        r = bxor(F(l, S), r);
        l, r = r, l;
    end
    l, r = r, l;
    return bxor(l, P[17]), bxor(r, P[16]);
end

local function decipher(l, r, P, S)
    for i = 17, 2, -1 do
        l = bxor(l, P[i]);
        r = bxor(F(l, S), r);
        l, r = r, l;
    end
    l, r = r, l;
    return bxor(l, P[0]), bxor(r, P[1]);
end

---A cipher from key bytes (a list). Returns { P, S }.
function M.cipher(key)
    local base = init();
    local P, S = {}, {};
    for i = 0, 17 do P[i] = tobit(base[i + 1]); end
    for i = 0, 1023 do S[i] = tobit(base[19 + i]); end
    local j = 1;
    for i = 0, 17 do
        local data = 0;
        for _ = 1, 4 do
            local k = key[j];
            if k >= 0x80 then k = bor(k, tobit(0xFFFFFF00)); end   -- signed, as the server reads it
            data = bor(lshift(data, 8), k);
            j = j + 1;
            if j > #key then j = 1; end
        end
        P[i] = bxor(P[i], data);
    end
    local l, r = 0, 0;
    for i = 0, 17, 2 do
        l, r = encipher(l, r, P, S);
        P[i], P[i + 1] = l, r;
    end
    for i = 0, 1023, 2 do
        l, r = encipher(l, r, P, S);
        S[i], S[i + 1] = l, r;
    end
    return { P = P, S = S };
end

local function word(b, o) return bor(b[o + 1], lshift(b[o + 2], 8), lshift(b[o + 3], 16), lshift(b[o + 4], 24)); end
local function put(b, o, v) for i = 0, 3 do b[o + i + 1] = band(rshift(v, 8 * i), 0xFF); end end

---Enciphers (or deciphers) a packet in place: words from 0x08, as many whole blocks as fit before the key.
local function blocks(b, len, c, fn)
    local n = math.floor((len - 12) / 4);
    n = n - n % 2;
    for i = 0, n - 1, 2 do
        local o = 8 + i * 4;
        local l, r = fn(word(b, o), word(b, o + 4), c.P, c.S);
        put(b, o, l); put(b, o + 4, r);
    end
end

function M.encipher(b, len, c) blocks(b, len, c, encipher); end
function M.decipher(b, len, c) blocks(b, len, c, decipher); end

-- ---------------------------------------------------------------- search packets

M.KEY = { 0x30, 0x73, 0x3D, 0x6D, 0x3C, 0x31, 0x49, 0x5A, 0x32, 0x7A, 0x42, 0x43, 0x63, 0x38, 0x7B, 0x7E };

---Wraps a request body (bytes for offsets 0x00 .. end of body, at least 0x18) for the search server.
---key4: 4 bytes. Returns the bytes to send, and the cipher key for the answers.
function M.request(body, key4)
    local b = {};
    for i = 1, #body do b[i] = body[i]; end
    local bodyEnd = #b;
    local len = bodyEnd + 0x14;
    b[1], b[2] = len % 256, math.floor(len / 256);
    b[5], b[6], b[7], b[8] = 0x49, 0x58, 0x46, 0x46;   -- "IXFF"
    local hash = M.md5(b, 8, bodyEnd - 8);
    for i = 1, 16 do b[bodyEnd + i] = hash[i]; end
    for i = 1, 4 do b[bodyEnd + 16 + i] = key4[i]; end
    local key = {};
    for i = 1, 16 do key[i] = M.KEY[i]; end
    for i = 1, 4 do key[16 + i] = key4[i]; end
    M.encipher(b, len, M.cipher(M.md5(key, 0, 20)));
    -- the answers: those 20 and the body's last 4 bytes
    for i = 1, 4 do key[20 + i] = body[bodyEnd - 4 + i]; end
    return b, M.md5(key, 0, 24);
end

---Wraps an answer as the server does (for tests): plain bytes (size and body), the answer key, the request's
---4-byte key. Returns the bytes as sent.
function M.wrapAnswer(plain, cipherKey, key4)
    local len = #plain;
    local b = {};
    for i = 1, len do b[i] = plain[i]; end
    b[1], b[2] = len % 256, math.floor(len / 256);
    b[5], b[6], b[7], b[8] = 0x49, 0x58, 0x46, 0x46;
    local hash = M.md5(b, 8, len - 0x1C);
    for i = 1, 16 do b[len - 0x14 + i] = hash[i]; end
    M.encipher(b, len, M.cipher(cipherKey));
    for i = 1, 4 do b[len - 4 + i] = key4[i]; end
    return b;
end

---Opens an answer (bytes, its length from its first word). Returns the plain bytes and whether its MD5 holds.
function M.answer(b, cipherKey, c)
    local len = b[1] + b[2] * 256;
    local out = {};
    for i = 1, len do out[i] = b[i] or 0; end
    M.decipher(out, len, c or M.cipher(cipherKey));
    local hash = M.md5(out, 8, len - 0x1C);
    local ok = true;
    for i = 1, 16 do if out[len - 0x14 + i] ~= hash[i] then ok = false; end end
    return out, ok;
end

return M;
