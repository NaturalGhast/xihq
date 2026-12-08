--[[
* XIHQ - the Delivery Box, spoken to the server directly (packets 0x04D out, 0x04B back), for XIHQ's own window
* (windows/delivery) in place of the game's (post1 / post2 ...). Opened from the Moogle's Delivery Box menu.
*
* The protocol (LandSandBoat's GP_CLI_COMMAND_PBX / GP_SERV_COMMAND_PBX_RESULT):
*   0x04D, 0x20 bytes: +4 command, +5 box (1 incoming, 2 outgoing, -1 none), +6 cell (0-7), +7 inventory slot,
*     +8 stacks (s32), +0xC..0xF zero, +0x10 a name (15 characters). Unused fields are -1.
*     Commands: 0x01 Work (the box's 8 cells), 0x02 Set (an inventory stack into an outgoing cell, to a name),
*     0x03 Send, 0x04 Cancel (un-send), 0x05 Check (how many wait), 0x06 Recv (the next waiting item into an
*     incoming cell; slot must be 1), 0x07 Confirm (clear a delivered outgoing item), 0x09 Reject (return to
*     sender), 0x0A Get (take), 0x0B Clear (throw away), 0x0C Query (a recipient's name), 0x0D open the outgoing
*     box, 0x0E open the incoming box, 0x0F close.
*   0x04B: +4 command, +5 box, +6 cell, +7 inventory slot, +8 stacks, +0xC result (1 done; 2 the first of a pair;
*     anything else an error), +0xD..0xF params (Work: +0xD how many in the box; Check: +0xE incoming / +0xF
*     outgoing waiting). The long form (0x58 bytes) adds +0x10 a state (1 set, 3 sent, 5 not sent, 7 incoming),
*     +0x14 the sender's (or recipient's) name, +0x30 the item, +0x38 how many.
* XIHQ sends one at a time and waits for its answer. While its box is open the client never sees these answers
* (they're XIHQ's; the game's own windows aren't open to want them).
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = {
    box = nil,        -- the box open: 1 incoming (Receive), 2 outgoing (Send); nil none
    want = nil,       -- the box asked for (opening)
    cells = {},       -- [0..7] = { id, count, name, stat } or nil
    loaded = false,   -- the cells read since it opened
    waiting = 0,      -- incoming items waiting past the 8 cells
    queue = {},       -- requests to send: { cmd, box, cell, slot, stacks, name, what }
    asked = nil,      -- the request sent, waiting for its answer
    recipient = nil,  -- Send: the name the server knows, checked
    note = nil,       -- { text, t, bad }
    stalled = false,  -- Recv refused: no more pulling until it opens again
};

M.INCOMING, M.OUTGOING = 1, 2;
M.CMD = { work = 0x01, set = 0x02, send = 0x03, cancel = 0x04, check = 0x05, recv = 0x06, confirm = 0x07,
    reject = 0x09, get = 0x0A, clear = 0x0B, query = 0x0C, openOut = 0x0D, openIn = 0x0E, close = 0x0F };
M.TIMEOUT = 4;
M.GIL = 0xFFFF;
M.ERRORS = {
    [0xB9] = 'Inventory is full.', [0xBA] = 'Can\'t take that.', [0xEB] = 'Not now.', [0xFB] = 'No one by that name.',
    [0xFE] = 'Their delivery box is full.', [0xFF] = 'Delivery orders are backlogged.',
};

-- Seams (tests).
M.now = function () return os.clock(); end
M.send = function (id, t, what) return pkt.send(id, t, what); end

local function log(...) if debug.on then debug.log(...); end end
local function say(text, bad) M.note = { text = text, t = M.now(), bad = bad }; end
M.say = say;

-- ---------------------------------------------------------------- requests

---The 0x04D bytes for a request.
function M.bytes(r)
    local t = pkt.new(0x4D, 0x20);
    pkt.u8(t, 4, r.cmd);
    pkt.u8(t, 5, r.box or 0xFF);
    pkt.u8(t, 6, r.cell or 0xFF);
    pkt.u8(t, 7, r.slot or 0xFF);
    pkt.u32(t, 8, r.stacks or 0xFFFFFFFF);
    local name = (r.name or ''):sub(1, 15);
    for k = 1, #name do pkt.u8(t, 0x10 + k - 1, name:byte(k)); end
    return t;
end

local function pump()
    if M.asked or #M.queue == 0 then return; end
    local r = table.remove(M.queue, 1);
    r.t = M.now();
    M.asked = r;
    if not M.send(0x4D, M.bytes(r), r.what or ('delivery %02X'):format(r.cmd)) then
        M.asked = nil;
        say('Couldn\'t reach the server.', true);
    elseif r.cmd == M.CMD.close then
        -- the server may not answer a close: nothing waits on it (an answer that comes is still kept from the
        -- client for a while)
        M.asked, M.closedAt = nil, r.t;
        pump();
    end
end

local function ask(r) M.queue[#M.queue + 1] = r; pump(); end

---Whether XIHQ has the box open (or is opening or closing it).
function M.active() return M.box ~= nil or M.want ~= nil or M.asked ~= nil or #M.queue > 0; end

---Opens a box (1 Receive, 2 Send); another one open is closed first.
function M.open(box)
    if M.box == box or M.want == box then return; end
    if M.box then M.close(); end
    M.want, M.cells, M.loaded, M.waiting, M.stalled = box, {}, false, 0, false;
    if box == M.OUTGOING then M.recipient = nil; end
    M.note = nil;
    ask({ cmd = box == M.INCOMING and M.CMD.openIn or M.CMD.openOut, what = box == M.INCOMING and 'open Receive' or 'open Send' });
end

---Closes the box open.
function M.close()
    if not M.box and not M.want then return; end
    M.queue = {};
    ask({ cmd = M.CMD.close, box = M.box, what = 'close' });
    M.box, M.want = nil, nil;
    M.cells, M.loaded = {}, false;
end

---Back to nothing at once (a zone change: the server forgets the box too).
function M.reset()
    M.box, M.want, M.asked, M.queue, M.cells, M.loaded, M.waiting = nil, nil, nil, {}, {}, false, 0;
    M.recipient, M.note, M.stalled, M.closedAt = nil, nil, false, nil;
end

local function work(box) ask({ cmd = M.CMD.work, box = box, what = 'cells' }); end
local function check() ask({ cmd = M.CMD.check, box = M.INCOMING, what = 'waiting?' }); end

---The first empty cell, or nil.
function M.emptyCell()
    for c = 0, 7 do if not M.cells[c] then return c; end end
    return nil;
end

-- Receive
function M.take(cell)   if M.box == M.INCOMING and M.cells[cell] then ask({ cmd = M.CMD.get, box = M.INCOMING, cell = cell, what = 'take' }); end end
function M.drop(cell)   if M.box == M.INCOMING and M.cells[cell] then ask({ cmd = M.CMD.clear, box = M.INCOMING, cell = cell, what = 'drop' }); end end
function M.reject(cell) if M.box == M.INCOMING and M.cells[cell] then ask({ cmd = M.CMD.reject, box = M.INCOMING, cell = cell, what = 'return' }); end end

---Whether an incoming item can go back to its sender (not from the auction house).
function M.returnable(c) return c ~= nil and c.name ~= nil and c.name ~= '' and c.name:sub(1, 2) ~= 'AH'; end

-- Send
function M.query(name)
    name = (name or ''):gsub('^%s+', ''):gsub('%s+$', '');
    if name == '' then return; end
    M.recipient = nil;
    ask({ cmd = M.CMD.query, name = name, what = 'recipient ' .. name, asking = name });
end

---Puts an inventory stack (slot, how many; slot 0 is gil) into the first empty outgoing cell. False and why when
---it can't.
function M.put(slot, n)
    if M.box ~= M.OUTGOING then return false; end
    if not M.recipient then return false, 'Enter a recipient first.'; end
    local cell = M.emptyCell();
    if not cell then return false, 'No room left.'; end
    if not n or n < 1 then return false; end
    M.cells[cell] = { pending = true };   -- taken until the server answers
    ask({ cmd = M.CMD.set, box = M.OUTGOING, cell = cell, slot = slot, stacks = n, name = M.recipient, what = 'put' });
    return true;
end

---Sends every cell put in and not sent yet.
function M.sendAll()
    if M.box ~= M.OUTGOING then return 0; end
    local n = 0;
    for c = 0, 7 do
        local x = M.cells[c];
        if x and x.id and not x.sent then
            ask({ cmd = M.CMD.send, box = M.OUTGOING, cell = c, what = 'send' });
            n = n + 1;
        end
    end
    return n;
end

function M.unsend(cell)   if M.box == M.OUTGOING and M.cells[cell] then ask({ cmd = M.CMD.cancel, box = M.OUTGOING, cell = cell, what = 'cancel' }); end end
function M.takeBack(cell) if M.box == M.OUTGOING and M.cells[cell] then ask({ cmd = M.CMD.get, box = M.OUTGOING, cell = cell, what = 'take back' }); end end
function M.clearDelivered()
    if M.box ~= M.OUTGOING then return; end
    ask({ cmd = M.CMD.confirm, what = 'clear delivered' });
end

---Pulls the next waiting incoming item into an empty cell, if any wait.
local function pull()
    if M.box ~= M.INCOMING or M.stalled or M.waiting <= 0 then return; end
    for _, r in ipairs(M.queue) do if r.cmd == M.CMD.recv then return; end end
    if M.asked and M.asked.cmd == M.CMD.recv then return; end
    local cell = M.emptyCell();
    if cell then ask({ cmd = M.CMD.recv, box = M.INCOMING, cell = cell, slot = 1, what = 'next delivery' }); end
end

-- ---------------------------------------------------------------- answers

local function r8(s, o) return s:byte(o + 1) or 0; end
local function r16(s, o) return r8(s, o) + r8(s, o + 1) * 256; end
local function r32(s, o) return r16(s, o) + r16(s, o + 2) * 65536; end

---A 0x04B read: { cmd, box, cell, slot, result, p1, p2, p3, long, stat, name, id, count }.
function M.parse(s)
    local r = { cmd = r8(s, 4), box = r8(s, 5), cell = r8(s, 6), slot = r8(s, 7), result = r8(s, 0x0C),
        p1 = r8(s, 0x0D), p2 = r8(s, 0x0E), p3 = r8(s, 0x0F) };
    if #s >= 0x3C then
        r.long = true;
        r.stat = r32(s, 0x10);
        r.name = s:sub(0x15, 0x24):gsub('%z.*$', '');
        r.id = r16(s, 0x30);
        r.count = r32(s, 0x38);
    end
    return r;
end

local function cellOf(r)
    if not r.long or r.id == 0 or (r.count or 0) == 0 then return nil; end
    return { id = r.id, count = r.count, name = r.name, stat = r.stat, sent = r.stat == 3 };
end

local function done()
    M.asked = nil;
    pump();
end

---An answer from the server.
function M.answer(r)
    local C = M.CMD;
    local a = M.asked;
    if r.result == 2 then return; end   -- the first of a pair: the second says
    local mine = a and a.cmd == r.cmd;
    local ok = r.result == 1;
    local cell = r.cell;
    if r.cmd == C.openIn or r.cmd == C.openOut then
        if ok then
            M.box = r.cmd == C.openIn and M.INCOMING or M.OUTGOING;
            M.want = nil;
            if mine then done(); end
            work(M.box);
            if M.box == M.INCOMING then check(); end
            return;
        end
        M.want = nil;
        say(M.ERRORS[r.result] or 'The delivery box won\'t open.', true);
    elseif r.cmd == C.close then
        -- nothing to do: it's closed
    elseif r.cmd == C.work then
        if cell <= 7 then M.cells[cell] = cellOf(r); end
        if cell < 7 then return; end   -- eight answers, one a cell
        M.loaded = true;
    elseif r.cmd == C.check then
        if ok then M.waiting = (r.box == M.OUTGOING) and r.p3 or r.p2; end
        if mine then done(); end
        pull();
        return;
    elseif r.cmd == C.recv then
        if ok then
            M.cells[cell] = cellOf(r);
            if mine then done(); end
            check();
            return;
        end
        M.stalled = true;
    elseif r.cmd == C.get or r.cmd == C.clear or r.cmd == C.reject then
        if ok then
            local was = M.cells[cell];
            M.cells[cell] = nil;
            if was and was.id then
                local what = ({ [C.get] = 'Taken', [C.clear] = 'Dropped', [C.reject] = 'Returned' })[r.cmd];
                say(what .. '.', false);
            end
            if mine then done(); end
            if M.box == M.INCOMING then check(); end
            return;
        end
        say(M.ERRORS[r.result] or 'That didn\'t work.', true);
    elseif r.cmd == C.query then
        if ok and a and a.asking then
            M.recipient = a.asking;
        else
            say(M.ERRORS[r.result] or 'No one by that name.', true);
        end
    elseif r.cmd == C.set then
        if ok then
            M.cells[cell] = cellOf(r) or { id = 0, count = 0 };
        else
            M.cells[cell] = nil;
            say(M.ERRORS[r.result] or 'Can\'t send that.', true);
        end
    elseif r.cmd == C.send or r.cmd == C.cancel then
        if ok then
            local c = M.cells[cell];
            if c then c.sent = r.cmd == C.send; c.stat = r.stat or c.stat; end
            if r.cmd == C.send then say('Sent.', false); end
        else
            say(M.ERRORS[r.result] or 'That didn\'t work.', true);
        end
    elseif r.cmd == C.confirm then
        if mine then done(); end
        work(M.OUTGOING);
        return;
    end
    if mine then done(); end
end

---packet_in: the server's delivery answers (kept from the client while XIHQ's box is open).
function M.packet_in(e)
    if e.id ~= 0x04B then return; end
    local closing = M.closedAt ~= nil and M.now() - M.closedAt < M.TIMEOUT;
    if not M.active() and not closing then return; end
    local ok, r = pcall(M.parse, e.data);
    if not M.active() and not (ok and r.cmd == M.CMD.close) then return; end
    e.blocked = true;
    if not ok then return; end
    log('delivery: answer %02X box %d cell %d result %02X%s', r.cmd, r.box, r.cell, r.result,
        r.long and (' item %d x%d %s'):format(r.id or 0, r.count or 0, r.name or '') or '');
    M.answer(r);
end

---Each frame: an answer that never came.
function M.tick()
    local a = M.asked;
    if a and M.now() - a.t > M.TIMEOUT then
        log('delivery: no answer to %02X', a.cmd);
        if a.cmd == M.CMD.set and a.cell then M.cells[a.cell] = nil; end
        if a.cmd == M.CMD.openIn or a.cmd == M.CMD.openOut then M.want = nil; end
        say('No answer from the server.', true);
        M.asked = nil;
        pump();
    end
end

return M;
