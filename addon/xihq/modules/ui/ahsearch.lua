--[[
* XIHQ - the auction house's lists, from the search server (xi_search, port 54002), which is where the
* game's own auction house menus get them: a category's items with how many are for sale (singles and
* stacks), and an item's last sales. The game asks over its own connection; XIHQ opens one of its own,
* one request each, as the game does, and wraps them the same way (lib/xicrypt).
* Never on the live game (lib/xifoworld.retail): no connection of XIHQ's own to its search server.
*
*   0x15  a category:  0x16 the category        answers 0x95 (20 items each, the last marked 0x80 at 0x0A):
*                                               0x0E how many in all; from 0x18, 10 bytes each: item u16,
*                                               singles u32, stacks u32
*   0x05  history of singles, 0x06 of stacks:   0x12 the item, 0x15 1 for stacks
*                                               answers 0x85: 0x18 item, 0x1A how many for sale, then from
*                                               0x20 up to 10 sales of 40 bytes: price u32, date u32 (Unix),
*                                               seller (16 bytes), buyer (16)
--]]

local bit   = require('bit');
local debug = require('lib.debug');
local xc    = require('lib.xicrypt');

local M = {
    host = '127.0.0.1',
    port = 54002,
    queue = {},
    cur = nil,
    TIMEOUT = 8,
};

-- Seams for tests.
M.now = function () return os.clock(); end
M.socket = function () return require('socket'); end
M.retail = function () return require('lib.xifoworld').retail(); end
M.RETAIL = 'off on retail';

local function u16(b, o) return (b[o + 1] or 0) + (b[o + 2] or 0) * 256; end
local function u32(b, o) return u16(b, o) + u16(b, o + 2) * 65536; end
local function str(b, o, n)
    local t = {};
    for i = 1, n do
        local c = b[o + i] or 0;
        if c == 0 then break; end
        t[#t + 1] = string.char(c);
    end
    return table.concat(t);
end
M.u16, M.u32 = u16, u32;

local function body(kind)
    local b = {};
    for i = 1, 0x18 do b[i] = 0; end
    b[0x0B + 1] = kind;
    return b;
end

---The bytes of a category request.
function M.listRequest(category)
    local b = body(0x15);
    b[0x16 + 1] = category % 256;
    return b;
end

---The bytes of a history request.
function M.historyRequest(id, stack)
    local b = body(stack and 0x06 or 0x05);
    b[0x12 + 1], b[0x13 + 1] = id % 256, math.floor(id / 256) % 256;
    b[0x15 + 1] = stack and 1 or 0;
    return b;
end

---A count from a category answer: the server sends -1 (0xFFFFFFFF) for "not sold that way" (an item that
---doesn't stack has no stack count). Returns the count (0 then) and whether it is sold that way.
local function count(v)
    if v >= 0x80000000 then return 0, false; end
    return v, true;
end

---Reads a category answer into into = { total, items = { { id, single, stack, stacks } }, done }.
---stacks: false when the item isn't sold in stacks at all.
function M.readList(p, into)
    into.items = into.items or {};
    into.total = u16(p, 0x0E);
    local n = math.floor((u16(p, 0x08) - 0x18) / 10);
    for k = 0, n - 1 do
        local o = 0x18 + k * 10;
        local id = u16(p, o);
        if id ~= 0 then
            local single = count(u32(p, o + 2));
            local stack, stacks = count(u32(p, o + 6));
            into.items[#into.items + 1] = { id = id, single = single, stack = stack, stacks = stacks };
        end
    end
    if bit.band(p[0x0A + 1] or 0, 0x80) ~= 0 or #into.items >= into.total then into.done = true; end
    return into;
end

---Reads a history answer: { id, stock, sales = { { price, date, seller, buyer } }, done }.
function M.readHistory(p, into)
    into.id, into.stock, into.sales = u16(p, 0x18), u32(p, 0x1A), {};
    local n = math.floor((u16(p, 0x08) - 0x20) / 40);
    for k = 0, math.min(n, 10) - 1 do
        local o = 0x20 + k * 40;
        into.sales[#into.sales + 1] = { price = u32(p, o), date = u32(p, o + 4), seller = str(p, o + 8, 16), buyer = str(p, o + 0x18, 16) };
    end
    into.done = true;
    return into;
end

-- ---------------------------------------------------------------- asking

local function finish(r, err)
    M.cur = nil;
    if r.c then pcall(function () r.c:close(); end); end
    if err then debug.log('ahsearch: %s: %s', r.what, tostring(err)); end
    local ok, e = pcall(r.done, err == nil and r.out or nil, err);
    if not ok then debug.log('ahsearch: %s', tostring(e)); end
end

---Asks: kind 'list' (arg: category) or 'history' (arg: { id, stack }). done(result or nil, err).
function M.ask(kind, arg, done)
    local b = kind == 'list' and M.listRequest(arg) or M.historyRequest(arg.id, arg.stack);
    local key4 = {};
    for i = 1, 4 do key4[i] = math.random(0, 255); end
    local bytes, akey = xc.request(b, key4);
    local chars = {};
    for i = 1, #bytes do chars[i] = string.char(bytes[i]); end
    M.queue[#M.queue + 1] = { kind = kind, what = kind == 'list' and ('category ' .. arg) or ('history ' .. arg.id),
        data = table.concat(chars), cipher = xc.cipher(akey), done = done, out = {} };
end

---Asks something else of the search server (modules/ui/social: player search, search comments): body is the
---request's bytes from 0x00 (lib/xicrypt wraps them); read(p, out) takes each answer, done(out or nil, err) once
---out.done or the server closes. timeout: seconds (M.TIMEOUT when nil).
function M.raw(body, read, done, what, timeout)
    local key4 = {};
    for i = 1, 4 do key4[i] = math.random(0, 255); end
    local bytes, akey = xc.request(body, key4);
    local chars = {};
    for i = 1, #bytes do chars[i] = string.char(bytes[i]); end
    M.queue[#M.queue + 1] = { kind = 'raw', read = read, what = what or 'request', timeout = timeout,
        data = table.concat(chars), cipher = xc.cipher(akey), done = done, out = {} };
end

---Drops the Auction House's requests that wait (closing its window); others' (M.raw) go on.
function M.clear()
    local keep = {};
    for _, r in ipairs(M.queue) do if r.kind == 'raw' then keep[#keep + 1] = r; end end
    M.queue = keep;
    if M.cur and M.cur.kind ~= 'raw' then finish(M.cur, 'canceled'); end
end

---Every frame: one request at a time, without waiting on the network.
function M.tick()
    local r = M.cur;
    if not r then
        r = table.remove(M.queue, 1);
        if not r then return; end
        local okR, live = pcall(M.retail);
        if not okR or live ~= false then return finish(r, M.RETAIL); end
        local ok, sock = pcall(M.socket);
        if not ok or not sock then return finish(r, 'no sockets'); end
        local c = sock.tcp();
        c:settimeout(0);
        local okC, err = c:connect(M.host, M.port);
        r.c, r.t, r.sock, r.buf, r.state = c, M.now(), sock, '', 'connect';
        M.cur = r;
        if not okC and err ~= 'timeout' and err ~= 'Operation already in progress' then return finish(r, err); end
        return;
    end
    if M.now() - r.t > (r.timeout or M.TIMEOUT) then return finish(r, 'no answer'); end
    if r.state == 'connect' then
        local _, w = r.sock.select(nil, { r.c }, 0);
        if w == nil or #w == 0 then return; end
        r.sent, r.state = 0, 'send';
    end
    if r.state == 'send' then
        local last, err, part = r.c:send(r.data, r.sent + 1);
        r.sent = last or part or r.sent;
        if err and err ~= 'timeout' then return finish(r, err); end
        if r.sent < #r.data then return; end
        r.state = 'recv';
    end
    for _ = 1, 32 do
        local data, err, part = r.c:receive(8192);
        local chunk = data or part;
        if chunk and #chunk > 0 then r.buf = r.buf .. chunk; end
        -- whole packets: their first word is their size
        while #r.buf >= 2 do
            local len = r.buf:byte(1) + r.buf:byte(2) * 256;
            if len < 0x1C then return finish(r, 'a bad answer'); end
            if #r.buf < len then break; end
            local b = { r.buf:byte(1, len) };
            r.buf = r.buf:sub(len + 1);
            local p, okH = xc.answer(b, nil, r.cipher);
            if not okH then debug.log('ahsearch: %s: the answer\'s check failed', r.what); end
            if r.read then r.read(p, r.out);
            elseif r.kind == 'list' then M.readList(p, r.out); else M.readHistory(p, r.out); end
            if r.out.done then return finish(r, nil); end
        end
        if err == 'closed' then return finish(r, #(r.out.items or {}) == 0 and 'closed' or nil); end
        if err == 'timeout' or not chunk or #chunk == 0 then return; end
        if err then return finish(r, err); end
    end
end

return M;
