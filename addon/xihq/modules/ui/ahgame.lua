--[[
* XIHQ - the auction house's lists through the game's own menu, for the live game (lib/xifoworld.retail):
* XIHQ has no search server of its own there (modules/ui/ahsearch is off). The counter opens the game's
* menu as always; XIHQ keeps it open and hidden under its window, picks in it what the player picks in
* XIHQ's (a category, an item's Price history), and reads what the game fetched. Every request is the
* game's own, one per pick, as its keys make them. Nothing is sent by XIHQ for these.
*
* Away from a counter, in a zone with an auction house (the server takes it anywhere there), a pick opens the
* game's menu itself as Ashita's ahgo does (M.openHere): the counter's "open" answer handed to the game (never
* sent), and the jump ahgo patches so the menu stays open away from a counter (STAY; put back once it closes).
*
* Worked out from FFXiMain.dll (memory dump, 2026-12-09; RVAs of that dump). The facts and byte patterns
* are the ones Ashita's ahpro add-on (github.com/relliko/ahpro, from facelift) uses; each pattern found
* once in this client's dump:
*   - Menus (the entry nativehide lists): +0x0C its handler, +0x10 0 while shown (0x0E under a newer one),
*     +0x4C the cursor (from 1), +0x6E asked to close, +0x70 closed.
*   - MenuInput(menu, key) 0x1196F0: 5 Enter, 6 Esc, as the game's keys. SetCursor(menu, n) 0x11A320.
*   - The auction menus: auc1 (Bid, Sell, Sales Status), auc2 (the groups), the category menus under it
*     (M.PATH), auclist (a category's items), auc3 (an item: History, Bid, Sort), auchisto (its sales).
*     A category menu still takes Enter while its list is up: another category of it is SetCursor +
*     Enter there, a new list in the open one.
*   - The list (handler in a global, LIST_SLOT; vtable LIST_VT): +0x898 byte 0 browsing a category,
*     +0x20 how many rows, +0x38 the rows, 0x54 bytes each; a row's +0x48 points at its entry: +0 3 one /
*     4 a stack, +4 the item, +8 how many for sale one at a time, +0xC in stacks. SetIndex(handler, i, 0)
*     0x1F8690 puts the cursor on row i; the handler's own OnSelect (vtable +0x5C) acts on it as Enter.
*   - The price history (HIST_SLOT, HIST_VT): +0x58 6 singles / 7 stacks, +0x898 the item; rows as the
*     list's, each pointing at a sale: +4 price, +8 date (Unix), +0x0C seller, +0x1C buyer (16 each).
*     The game asks for it as auc3's History opens it (that closes the list).
*   - The lists' loading state (a word, STATE): 4 = loaded.
* A pattern not found, or a field that doesn't read as expected: XIHQ's window can't browse; the counter
* then opens the game's own menu (M.ready false), as before.
--]]

local bit   = require('bit');
local debug = require('lib.debug');

local okFfi, ffi = pcall(require, 'ffi');
if okFfi then
    pcall(ffi.cdef, [[
        typedef int32_t (__thiscall* xihq_ah_input_f)(uint32_t, int32_t);
        typedef void (__thiscall* xihq_ah_cursor_f)(uint32_t, int32_t);
        typedef void (__thiscall* xihq_ah_index_f)(uint32_t, int32_t, int32_t);
        typedef uint8_t (__thiscall* xihq_ah_select_f)(uint32_t, int32_t);
    ]]);
end

local M = {
    active = false,    -- the game's auction menus are open under XIHQ's window
    goal = nil,        -- { kind 'list' | 'hist', cat, id, stack, done, at, ... }
    closing = nil,     -- { t, tries }: closing them (XIHQ's window closed)
    left = false,      -- given back to the game (its own menu shown) until they close
    wait = 0,          -- no step before this (the game acts on a key in its next frames)
    found = nil,       -- the addresses, once looked for: { ... } or false
};

M.STEP = 0.2;       -- seconds after a key before the next
M.TIMEOUT = 8;      -- a pick that gets nowhere in this long fails
M.SETTLE = 40;      -- history readings before one that never reads the same twice is taken
M.ESC_TRIES = 12;
M.OPEN_WAIT = 3;    -- seconds the counter's open answer may take to become the game's menu

M.SIG = {
    INPUT  = '5155568BF157837E100E75095F5E33C05D59C2040066837E5600',
    CURSOR = '56578B7C240C8BF16685FF7F05BF01000000668B4658663BF87E028BF8668B464C663BC7744E508BCEE8',
    INDEX  = '568B742408578BF985F67C1C668B47220FBFC83BF17E066689471EEB046689771E',
    LIST_VT   = { '5333DB56538BF1E8????????33C0C706', 16 },
    LIST_SLOT = { '68CC080000E8????????83C4043BC7740E8BC8E8????????A3', 25 },
    HIST_VT   = { '566A008BF1E8????????C7869C08000000000000C706', 22 },
    HIST_SLOT = { '68A0080000E8????????83C4043BC7740E8BC8E8????????A3', 25 },
    STATE     = { '66833D????????040F95C0C3', 3 },
};
M.ENTER, M.ESC = 5, 6;
M.LOADED = 4;
M.ROW, M.ROW_AT = 0x54, 0x48;
M.HANDLER, M.SHOWN, M.CURSOR, M.CLOSING, M.CLOSED = 0x0C, 0x10, 0x4C, 0x6E, 0x70;
-- A menu's draw layer (+0x60): the game draws layers 0-8 only, so 0xFF isn't drawn (ahpro's way). The auction
-- menus and the item info beside them go on 0xFF while XIHQ has them, besides nativehide's draw hook (the item
-- info is drawn despite it, seen on 148a351; the hook may be missing, seen on retail 2026-12-09). Each gets its
-- layer back as it closes (a menu finishes closing only while drawn).
M.LAYER, M.NO_LAYER = 0x60, 0xFF;
M.covered = nil;   -- { [entry] = layer }: the auction menus and the item info put on no layer
-- ahgo's: the auction menu's distance check (a jnz at +9, made a jmp 0xEB) and the counter's open answer.
M.STAY = { 'DFE02500410000DDD8????8B46086A0150', 9 };
M.JMP = 0xEB;
M.OPEN_PACKET = { 0x4C, 0x1E, 0x00, 0x00, 0x02, 0xFF, 0x01, 0x00, 0x00, 0x00, 0x04 };   -- then zeros, 0x3C bytes
M.remote = nil;    -- { at, ptr, backup, seen }: opened by XIHQ away from a counter

-- The menus' depth (the menus above stay open under the ones they opened).
M.DEPTH = { auc1 = 0, auc2 = 1, aucweapo = 2, aucarmor = 2, aucmagic = 2, aucmater = 2, aucfood = 2, aucitem = 2,
    aucammo = 3, aucmeals = 3 };
-- What's open over them, Esc'd when it isn't where a pick goes.
M.OVER = { 'auchisto', 'auc3', 'auc4', 'aucyn', 'moneyctr', 'wepsort', 'armsort' };
-- Every auction menu (hidden under XIHQ's window).
M.NAMES = { auclist = true };
for n in pairs(M.DEPTH) do M.NAMES[n] = true; end
for _, n in ipairs(M.OVER) do M.NAMES[n] = true; end

-- Each category's way from auc1: { { menu, option }, ... } (the game's OnSelects; categories as item_basic.aH).
local SUB = {
    auc2 = { 'auc1', 1 },
    aucweapo = { 'auc2', 1 }, aucarmor = { 'auc2', 2 }, aucmagic = { 'auc2', 3 }, aucmater = { 'auc2', 6 },
    aucfood = { 'auc2', 7 }, aucitem = { 'auc2', 9 }, aucammo = { 'aucweapo', 15 }, aucmeals = { 'aucfood', 1 },
};
local LISTS = {
    auc2     = { [4] = 33, [5] = 34, [8] = 35 },
    aucweapo = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14 },
    aucammo  = { 15, 47, 48, 62 },
    aucarmor = { 16, 17, 22, 18, 19, 23, 20, 21, 26, 24, 25 },
    aucmagic = { 28, 29, 32, 31, 30, 60, 45 },
    aucmater = { 38, 39, 40, 41, 42, 43, 44, 63 },
    aucfood  = { [2] = 59, [3] = 51 },
    aucmeals = { 52, 53, 54, 55, 56, 57, 58 },
    aucitem  = { 46, 50, 36, 49, 37, 61, 64, 65 },
};
M.PATH = {};
for menu, opts in pairs(LISTS) do
    for opt, cat in pairs(opts) do
        local way, at = { { menu, opt } }, menu;
        while SUB[at] do table.insert(way, 1, SUB[at]); at = SUB[at][1]; end
        M.PATH[cat] = way;
    end
end

-- Seams (tests): the game's memory and code.
M.now = function () return os.clock(); end
M.find = function (sig) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0); end
M.patchesAllowed = function () return require('lib.safemode').patchesAllowed(); end
M.mem = {
    r8  = function (a) return ashita.memory.read_uint8(a); end,
    r16 = function (a) return ashita.memory.read_uint16(a); end,
    r32 = function (a) return ashita.memory.read_uint32(a); end,
    str = function (a, n) return ashita.memory.read_string(a, n); end,
    w8  = function (a, v) ashita.memory.write_uint8(a, v); end,
};
M.menus = function () return require('lib.nativehide').menus(); end   -- { { entry, name } }, bottom first
M.inject = function (bytes) AshitaCore:GetPacketManager():AddIncomingPacket(0x4C, bytes); end   -- to the game only
M.mayOpen = function () return require('modules.ui.auction').here(); end   -- a zone with an auction house
M.inClient = function (a)   -- an address in the game's own code
    local base = ashita.memory.get_base('FFXiMain.dll') or 0;
    local size = ashita.memory.get_size('FFXiMain.dll') or 0;
    return base ~= 0 and a >= base and a < base + size;
end
M.call = {
    input  = function (f, menu, key) return ffi.cast('xihq_ah_input_f', f)(menu, key); end,
    cursor = function (f, menu, n) ffi.cast('xihq_ah_cursor_f', f)(menu, n); end,
    index  = function (f, h, i) ffi.cast('xihq_ah_index_f', f)(h, i, 0); end,
    select = function (f, h, i) return ffi.cast('xihq_ah_select_f', f)(h, i); end,
};

local function log(...) if debug.on then debug.log(...); end end

-- ---------------------------------------------------------------- the game's code

---The addresses (found once): { input, cursor, index, listVt, listSlot, histVt, histSlot, state }, or false.
function M.addresses()
    if M.found ~= nil then return M.found; end
    M.found = false;
    if not okFfi then debug.log('ahgame: no ffi'); return false; end
    local out = {};
    for key, s in pairs(M.SIG) do
        local pat, off = s, nil;
        if type(s) == 'table' then pat, off = s[1], s[2]; end
        local ok, at = pcall(M.find, pat);
        if not ok or not at or at == 0 then debug.log('ahgame: %s not found', key); return false; end
        if off then at = M.mem.r32(at + off); if not at or at == 0 then return false; end end
        out[key] = at;
    end
    M.found = out;
    return out;
end

---Whether XIHQ can browse through the game's menu on this client.
function M.ready()
    local ok, a = pcall(M.addresses);
    return ok and a ~= false and a ~= nil;
end

-- ---------------------------------------------------------------- reading

---The auction menus open (not closing): name -> menu.
function M.open()
    local r8 = M.mem.r8;
    local out = {};
    local ok, list = pcall(M.menus);
    for _, m in ipairs(ok and list or {}) do
        if M.NAMES[m.name] then
            if r8(m.entry + M.CLOSING) == 0 and r8(m.entry + M.CLOSED) == 0 then out[m.name] = m.entry; end
        end
    end
    return out;
end

local function shown(menu) return M.mem.r32(menu + M.SHOWN) == 0; end
local function cursor(menu) return M.mem.r16(menu + M.CURSOR); end
local function busy(a) return M.mem.r16(a.STATE) ~= M.LOADED; end

---A list's handler (from its global) if it is the menu's and of the class expected; nil otherwise.
local function handler(a, slot, vt, menu)
    local r32 = M.mem.r32;
    local h = r32(slot);
    if not h or h == 0 or r32(h) ~= vt or r32(h + 0x08) ~= menu then return nil; end
    return h;
end

local function rows(h)
    local r32 = M.mem.r32;
    local n = M.mem.r16(h + 0x20);
    if n >= 0x8000 then n = 0; end
    return n, r32(h + 0x38);
end

---A category's items as the game's list has them: { items = { { id, single, stack, stacks, row1, rowS } }, total,
---done }, or nil when the list isn't one of a category.
function M.readList(a, menu)
    local r32, r16 = M.mem.r32, M.mem.r16;
    local h = handler(a, a.LIST_SLOT, a.LIST_VT, menu);
    if not h or M.mem.r8(h + 0x898) ~= 0 then return nil; end
    local n, base = rows(h);
    if n > 4000 or (n > 0 and (not base or base == 0)) then return nil; end
    local out, byId = { items = {}, done = true }, {};
    for i = 0, n - 1 do
        local e = r32(base + i * M.ROW + M.ROW_AT);
        local kind = e ~= 0 and r32(e) or 0;
        if kind == 3 or kind == 4 then
            local id = r16(e + 4);
            local it = byId[id];
            if not it then
                it = { id = id, single = 0, stack = 0, stacks = false };
                byId[id] = it;
                out.items[#out.items + 1] = it;
            end
            if kind == 3 then it.single, it.row1 = r32(e + 8), i;
            else it.stack, it.stacks, it.rowS = r32(e + 0x0C), true, i; end
        end
    end
    for _, it in ipairs(out.items) do
        if it.single >= 0x80000000 then it.single = 0; end
        if it.stack >= 0x80000000 then it.stack = 0; end
    end
    out.total = #out.items;
    return out;
end

local function name16(at)
    local s = M.mem.str(at, 16) or '';
    return (s:gsub('%z.*', ''));
end

---The price history the game has: { id, stack, sales = { { price, date, seller, buyer } } (oldest first) }, or nil.
function M.readHistory(a, menu)
    local r32 = M.mem.r32;
    local h = handler(a, a.HIST_SLOT, a.HIST_VT, menu);
    if not h then return nil; end
    local kind = r32(h + 0x58);
    local out = { id = M.mem.r16(h + 0x898), stack = kind == 7, sales = {} };
    local n, base = rows(h);
    if n > 100 or (n > 0 and (not base or base == 0)) then return nil; end
    for i = 0, n - 1 do
        local e = r32(base + i * M.ROW + M.ROW_AT);
        if e ~= 0 then
            out.sales[#out.sales + 1] = { price = r32(e + 4), date = r32(e + 8), seller = name16(e + 0x0C), buyer = name16(e + 0x1C), row = i };
        end
    end
    table.sort(out.sales, function (x, y) if x.date ~= y.date then return x.date < y.date; end return x.row < y.row; end);
    return out;
end

---Whether a history reads as sales: prices, dates from 2001 to tomorrow, names of letters (or none).
function M.sane(hs, now)
    local tomorrow = (now or os.time()) + 86400;
    for _, s in ipairs(hs.sales) do
        if s.price <= 0 or s.price > 999999999 or s.date < 1000000000 or s.date > tomorrow
            or not s.seller:match('^%a*$') or not s.buyer:match('^%a*$') then return false; end
    end
    return true;
end

local function key(hs)
    local t = {};
    for k, s in ipairs(hs.sales) do t[k] = ('%d|%d|%s|%s'):format(s.price, s.date, s.seller, s.buyer); end
    return table.concat(t, ';');
end

-- ---------------------------------------------------------------- picking

local function press(a, menu, k)
    M.wait = M.now() + M.STEP;
    M.call.input(a.INPUT, menu, k);
end

---Points the menu's cursor at option n and presses Enter. False when the cursor didn't get there.
local function enter(a, menu, n)
    if cursor(menu) ~= n then M.call.cursor(a.CURSOR, menu, n); end
    if cursor(menu) ~= n then return false; end
    press(a, menu, M.ENTER);
    return true;
end

local function finish(g, out, err)
    if M.goal == g then M.goal = nil; end
    if err then debug.log('ahgame: %s: %s', g.what, err); else log('ahgame: %s: done', g.what); end
    local ok, e = pcall(g.done, out, err);
    if not ok then debug.log('ahgame: %s', tostring(e)); end
end

---The deepest category menu open: name, menu.
local function deepest(open)
    local best, bd, bm = nil, -1, nil;
    for name, d in pairs(M.DEPTH) do
        if open[name] and d > bd then best, bd, bm = name, d, open[name]; end
    end
    return best, bm;
end

---One step toward category cat's list. Returns the list (read) once it is up and loaded, else nil.
local function toList(a, open, cat)
    local way = M.PATH[cat];
    local last = way[#way];
    for _, n in ipairs(M.OVER) do
        if open[n] then if shown(open[n]) then press(a, open[n], M.ESC); end return nil; end
    end
    local dname, d = deepest(open);
    if not dname then return nil, 'closed'; end
    local list = open.auclist;
    if list then
        if busy(a) then return nil; end
        if dname == last[1] and cursor(d) == last[2] and M.listed == cat then
            return M.readList(a, list);
        end
        if dname == last[1] then enter(a, d, last[2]); M.listed = cat; return nil; end   -- (the menu under it)
        if shown(list) then press(a, list, M.ESC); end
        return nil;
    end
    local at;
    for k, s in ipairs(way) do if s[1] == dname then at = k; end end
    if not shown(d) then return nil; end
    if not at then press(a, d, M.ESC); return nil; end   -- a menu off the way: back out of it
    if enter(a, d, way[at][2]) and at == #way then M.listed = cat; end
    return nil;
end

local function step(a, open, g)
    if g.kind == 'list' then
        local l, err = toList(a, open, g.cat);
        if err then return finish(g, nil, err); end
        if l then return finish(g, l, nil); end
        return;
    end
    -- an item's history: its list, the item's row (auc3), auc3's History, then the sales once read the same twice
    local hm = open.auchisto;
    if hm then
        if busy(a) then return; end
        local hs = M.readHistory(a, hm);
        if hs and hs.id == g.id and hs.stack == g.stack then
            g.tries = (g.tries or 0) + 1;
            local sane = M.sane(hs);
            local k = key(hs);
            if (sane and k == g.last) or g.tries >= M.SETTLE then
                hs.stock = g.stock or 0;
                hs.done = true;
                return finish(g, hs, nil);
            end
            if sane then g.last = k; end
            return;
        end
        if shown(hm) then press(a, hm, M.ESC); end
        return;
    end
    if open.auc3 then
        if g.chosen then
            g.chosen = nil;
            if not enter(a, open.auc3, 1) then press(a, open.auc3, M.ESC); end   -- History
        elseif shown(open.auc3) then
            press(a, open.auc3, M.ESC);
        end
        return;
    end
    local l, err = toList(a, open, g.cat);
    if err then return finish(g, nil, err); end
    if not l then return; end
    local row, it;
    for _, x in ipairs(l.items) do
        if x.id == g.id then
            it = x;
            if g.stack then row = x.rowS; else row = x.row1; end
        end
    end
    if g.onList then pcall(g.onList, l); end
    if not row then return finish(g, nil, 'not listed'); end
    g.stock = g.stack and it.stack or it.single;
    local h = handler(a, a.LIST_SLOT, a.LIST_VT, open.auclist);
    if not h then return; end
    M.wait = M.now() + M.STEP;
    M.call.index(a.INDEX, h, row);
    local sel = M.mem.r32(M.mem.r32(h) + 0x5C);
    if not M.inClient(sel) then return finish(g, nil, 'error'); end
    M.call.select(sel, h, row);
    g.chosen = true;
end

-- ---------------------------------------------------------------- asking

---Asks: kind 'list' (arg: category) or 'history' (arg: { cat, id, stack }). done(result or nil, err), once.
---A new ask takes the place of one not answered yet (that one's done gets 'canceled').
function M.ask(kind, arg, done)
    local g;
    if kind == 'list' then
        g = { kind = 'list', cat = arg, what = 'category ' .. tostring(arg) };
    else
        g = { kind = 'hist', cat = arg.cat, id = arg.id, stack = arg.stack == true, onList = arg.onList,
            what = ('history %s%s'):format(tostring(arg.id), arg.stack and ' (stacks)' or '') };
    end
    g.done, g.at = done, M.now();
    if not M.PATH[g.cat] then return finish(g, nil, 'no such category'); end
    if M.left then return finish(g, nil, 'counter'); end
    if not M.active and not M.remote then
        local ok, why = M.openHere();
        if not ok then return finish(g, nil, why); end
    end
    local old = M.goal;
    M.goal = g;
    if old then finish(old, nil, 'canceled'); end
end

---The counter opened the game's menu: XIHQ's window takes it.
function M.opened()
    M.active, M.left, M.closing, M.listed = true, false, nil, nil;
    M.opening = M.now();   -- (the answer is seen before the game makes its menu: not closed till it has)
    if M.remote then M.remote.seen = true; end
    log('ahgame: the game\'s auction menu is XIHQ\'s');
end

---Opens the game's menu away from a counter (ahgo's way), in a zone with an auction house. Returns true, or
---false and why: 'zone' (none here), 'counter' (this client can't).
function M.openHere()
    if M.active or M.remote then return true; end
    local okZ, here = pcall(M.mayOpen);
    if not (okZ and here) then return false, 'zone'; end
    local okA, a = pcall(M.addresses);
    if not okA or not a then return false, 'counter'; end
    return M.stayOpen(false);
end

---ahgo's way: the menu's distance check made a jmp (M.STAY), then the counter's open answer handed to the game.
---plain: the game's own menu, shown as it is (not XIHQ's: XIHQ's item data unreadable). True, or false, 'counter'.
function M.stayOpen(plain)
    -- safe mode (/xihq patches off): the game's code left as it is, so only at a counter (review M5)
    local okP, allowed = pcall(M.patchesAllowed);
    if not okP or allowed ~= true then debug.log('ahgame: patches off: not away from a counter'); return false, 'counter'; end
    local okF, at = pcall(M.find, M.STAY[1]);
    if not okF or not at or at == 0 then debug.log('ahgame: STAY not found'); return false, 'counter'; end
    local ptr = at + M.STAY[2];
    local r = { at = M.now(), ptr = ptr, backup = M.mem.r8(ptr), plain = plain or nil };
    local jcc = r.backup and r.backup >= 0x70 and r.backup <= 0x7F;   -- a short jcc (or ahgo's jmp already)
    if r.backup ~= M.JMP and not jcc then debug.log('ahgame: STAY reads %s', tostring(r.backup)); return false, 'counter'; end
    M.mem.w8(ptr, M.JMP);
    M.remote = r;
    local bytes = {};
    for i = 1, 0x3C do bytes[i] = M.OPEN_PACKET[i] or 0; end
    local ok, err = pcall(M.inject, bytes);
    if not ok then M.unstay(); debug.log('ahgame: open: %s', tostring(err)); return false, 'counter'; end
    log('ahgame: the game\'s auction menu opened here (away from a counter)%s', plain and ', shown as it is' or '');
    return true;
end

---The game's own auction menu, shown as it is, from anywhere in a zone with an auction house (as ahgo's /ah).
---Returns true, or false and why: 'zone', 'counter'.
function M.openGame()
    if M.active or M.remote or next(M.open()) ~= nil then return true; end   -- (up, or opening)
    local okZ, here = pcall(M.mayOpen);
    if not (okZ and here) then return false, 'zone'; end
    return M.stayOpen(true);
end

---The distance check back as it was (the menu opened by M.openHere has closed, or XIHQ unloads).
function M.unstay()
    local r = M.remote;
    M.remote = nil;
    if r and r.backup ~= M.JMP then pcall(M.mem.w8, r.ptr, r.backup); end
end

---XIHQ's window closed: the game's menus close too (an Esc at a time).
function M.close()
    if M.goal then finish(M.goal, nil, 'canceled'); end
    if M.active and not M.left then M.closing = { t = -1, tries = 0 }; end
end

---The game's own menu shown instead (the window's button): XIHQ lets go until it closes.
function M.letGo()
    if M.goal then finish(M.goal, nil, 'canceled'); end
    M.left = true;
    log('ahgame: the game\'s auction menu given back');
end

---Whether XIHQ is browsing through the game's menu now.
function M.browsing() return M.active and not M.left and not M.closing; end

---Whether a game menu (by name) is one XIHQ holds hidden now: its own, not a game menu for the cursor and the
---chat line's keys (lib/gamestate.menu). Closing ones too, till they're gone.
function M.holds(name) return M.active and not M.left and (M.NAMES[name] == true or name == 'iteminfo'); end

---The game's menus to keep from being drawn: { name = true }, or nil.
function M.hidden()
    if not M.active or M.left then return nil; end
    local out = {};
    for n in pairs(M.NAMES) do out[n] = true; end
    return out;
end

-- The keys the game's hidden menus would take: kept from them while XIHQ has them (Esc is XIHQ's: it
-- closes the window, and the window the menus).
local KEEP = { [0x1C] = true, [0x9C] = true, [0xC8] = true, [0xD0] = true, [0xCB] = true, [0xCD] = true, [0x01] = true };
M.KEEP = KEEP;

---The game's key state (DirectInput): those keys cleared while XIHQ has the menus. Esc is left to XIHQ's Esc
---(ui.escPress), which decides once per press and keeps it from the game for the whole hold: cleared here, an
---Esc still held as the window closes would be decided again, for the game.
function M.keyState(p)
    if not M.browsing() then return; end
    for k in pairs(KEEP) do if k ~= 0x01 then p[k] = 0; end end
end

---A key event (key_data): Enter and the arrows blocked while XIHQ has the menus (Esc goes on to XIHQ).
function M.keyData(e)
    if not M.browsing() or e.key == 0x01 then return false; end
    if KEEP[e.key] then e.blocked = true; return true; end
    return false;
end

---The auction menus and the item info: not drawn while want (XIHQ has them), their own layers back otherwise or as
---each closes.
function M.coverInfo(want)
    local r8 = M.mem.r8;
    local up = {};   -- entry -> closing
    local ok, list = pcall(M.menus);
    for _, m in ipairs(ok and list or {}) do
        if m.name == 'iteminfo' or M.NAMES[m.name] then
            up[m.entry] = r8(m.entry + M.CLOSING) ~= 0 or r8(m.entry + M.CLOSED) ~= 0;
        end
    end
    local cov = M.covered or {};
    for entry, layer in pairs(cov) do
        local closing = up[entry];
        if closing == nil or closing or not want then
            if closing ~= nil then M.mem.w8(entry + M.LAYER, layer); end   -- (gone: an opening sets it anew)
            cov[entry] = nil;
        end
    end
    if want then
        for entry, closing in pairs(up) do
            local now = r8(entry + M.LAYER);
            if not closing and now ~= M.NO_LAYER then   -- (set again by the game: kept anew)
                cov[entry] = now;
                M.mem.w8(entry + M.LAYER, M.NO_LAYER);
            end
        end
    end
    M.covered = next(cov) ~= nil and cov or nil;
end

---Every frame.
function M.tick()
    if not M.active then
        if M.covered then pcall(M.coverInfo, false); end
        local r = M.remote;
        if r and r.plain then   -- the game's own menu: its check back once the menu has come and gone
            local up = next(M.open()) ~= nil;
            if up then r.shown = true; end
            if (r.shown and not up) or (not r.shown and (M.now() - r.at > M.TIMEOUT or M.now() < r.at)) then M.unstay(); end
            return;
        end
        if r and (r.seen or M.now() - r.at > M.TIMEOUT or M.now() < r.at) then
            if M.goal then finish(M.goal, nil, r.seen and 'closed' or 'no answer'); end
            M.unstay();
        end
        return;
    end
    local okA, a = pcall(M.addresses);
    if not okA or not a then M.active = false; pcall(M.coverInfo, false); return; end
    local open = M.open();
    local any = next(open) ~= nil and (deepest(open) ~= nil or open.auclist);
    pcall(M.coverInfo, any and not M.left);   -- (closing too: each gets its layer back as it closes)
    if any then M.opening = nil; end
    if not any and M.opening and not M.closing and M.now() - M.opening < M.OPEN_WAIT and M.now() >= M.opening then
        return;   -- not up yet
    end
    if not any then   -- closed (by the game, the player, or XIHQ)
        M.opening = nil;
        if M.goal then finish(M.goal, nil, 'closed'); end
        M.active, M.left, M.closing, M.listed = false, false, nil, nil;
        log('ahgame: the game\'s auction menu closed');
        return;
    end
    if M.left then return; end
    local now = M.now();
    local c = M.closing;
    if c then
        if c.tries >= M.ESC_TRIES then M.active, M.closing = false, nil; return; end
        if now - c.t < M.STEP then return; end
        local top, menu = nil, nil;
        for _, n in ipairs(M.OVER) do if open[n] then top, menu = n, open[n]; end end
        if not top and open.auclist then menu = open.auclist; end
        if not menu then _, menu = deepest(open); end
        c.t, c.tries = now, c.tries + 1;
        M.call.input(a.INPUT, menu, M.ESC);
        return;
    end
    local g = M.goal;
    if not g or now < M.wait then return; end
    if now - g.at > M.TIMEOUT then return finish(g, nil, 'no answer'); end
    local ok, err = pcall(step, a, open, g);
    if not ok then finish(g, nil, 'error'); debug.log('ahgame: %s', tostring(err)); end
end

return M;
