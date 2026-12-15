--[[
* XIHQ - a player checked (the target menu's Check, /check, Ctrl+C on a player): what the server sends for the game's
* own check menus, for XIHQ's Check window (windows/inspect): their name and title, their jobs and levels (none
* when /anon), the gear in each of their 16 slots (augments too) and their bazaar comment.
*
* The packets, as the client reads them (atom0s's XiPackets, GP_SERV_EQUIP_INSPECT / GP_SERV_INSPECT_MESSAGE; the
* retail layout, which LandSandBoat's server keeps), read only for what they are, nothing guessed:
*   0x0C9 in, check data: +0x04 the player's id (u32), +0x08 their index (u16), +0x0A the kind:
*     1 (their details): +0x0E their linkshell's item (u16: shell, sack or pearl; 0 none), +0x10 its name (16
*       bytes, 6 bits a letter as linkshell.decodeName reads), +0x20 its colour (u16: red, green, blue, 4 bits each
*       from the low end), +0x22 / +0x23 main / support job, +0x24 / +0x25 their levels, +0x26 / +0x27 / +0x28
*       master job, level, flags (bit 0: mastered). All 0 when /anon. (Windower's fields.lua has the jobs at
*       +0x12 and the shell at +0x14: not what the client reads; XI Forever's server sent SMN 75 / WHM 37 as
*       "0F 03 4B 25" at +0x22, 2026-12-14.)
*     3 (their gear): +0x0B how many, then that many of 0x1C bytes from +0x0C: the item (u16), the slot (0-15),
*       one byte, the item's extra data (24 bytes: augments). Sent in parts (8 pieces a packet).
*   0x0CA in, their bazaar comment: +0x04 the text (123 bytes, spaces after it; a vertical tab or a zero may end
*     it), +0x7F flags (bit 0: bazaar open), +0x80 their name (16), +0x90 their title (u32).
* Each check's raw fields go to xihq-debug.log even with /xihq debug off (one line a packet), so a check on any
* server shows what it sent.
* The packets come together as the game opens its menus for them (inspect, with its comment box): one check is
* whatever arrives within M.FRESH seconds of the last, for one player.
*
* The game's own menus: with XIHQ on they're never drawn (modules/ui nativeHidden) and closed with an Esc the game
* reads (put in its key state, as XIHQ answers the Moogle's menus; the window in front or not): XIHQ's Check window
* opens in their place.
* One that won't close is left to the game, drawn, until it does. Classic mode leaves them be.
--]]

local debug = require('lib.debug');
local pkt   = require('modules.ui.pkt');

local M = {
    cur = nil,   -- { id, index, name, title, main, sub, mainLv, subLv, master = { job, lv, flags },
                 --   ls = { item, name, color } (nil: none), gear = { [slot 0-15] = { id, extra } }, gearKnown,
                 --   comment, bazaar, at }
};

M.FRESH = 2;          -- seconds: packets this close together are one check
M.SLOTS = 16;
M.ITEM_AT, M.ITEM_SIZE = 0x0C, 0x1C;

-- Seams (tests).
M.now = function () return os.clock(); end
M.entityName = function (index)
    local e = AshitaCore:GetMemoryManager():GetEntity();
    local n = e and e:GetName(index) or nil;
    return type(n) == 'string' and n ~= '' and n or nil;
end
M.toUtf8 = function (s)
    local ok, enc = pcall(require, 'lib.encoding');
    if not ok then return s; end
    local okU, u = pcall(enc.sjis_to_utf8, s);
    return okU and u or s;
end
M.focus = function () return require('lib.gamestate').menu(); end   -- the game's menu with the focus
M.onCheck = nil;   -- fn(rec): a check's data came

local function log(...) if debug.on then debug.log(...); end end

-- ---------------------------------------------------------------- reading the packets

---0x0C9's fields (nil when too short to be one).
function M.parseCheck(s)
    if type(s) ~= 'string' or #s < 0x0C then return nil; end
    local c = { id = pkt.r32(s, 0x04), index = pkt.r16(s, 0x08), kind = pkt.r8(s, 0x0A) };
    if c.kind == 1 then
        if #s < 0x26 then return nil; end
        c.main, c.sub = pkt.r8(s, 0x22), pkt.r8(s, 0x23);
        c.mainLv, c.subLv = pkt.r8(s, 0x24), pkt.r8(s, 0x25);
        if #s >= 0x29 then c.master = { job = pkt.r8(s, 0x26), lv = pkt.r8(s, 0x27), flags = pkt.r8(s, 0x28) }; end
        local item = pkt.r16(s, 0x0E);
        if item ~= 0 and item ~= 0xFFFF then
            local okN, name = pcall(function () return require('modules.ui.linkshell').decodeName(s, 0x10, 16); end);
            name = okN and name or '';
            if name ~= '' then c.ls = { item = item, name = name, color = pkt.r16(s, 0x20) }; end
        end
    elseif c.kind == 3 then
        local n = pkt.r8(s, 0x0B);
        c.gear = {};
        for k = 0, n - 1 do
            local o = M.ITEM_AT + k * M.ITEM_SIZE;
            if o + M.ITEM_SIZE > #s then break; end
            local id, slot = pkt.r16(s, o), pkt.r8(s, o + 2);
            if id ~= 0 and id ~= 0xFFFF and slot < M.SLOTS then
                c.gear[slot] = { id = id, extra = s:sub(o + 5, o + 4 + 24) };
            end
        end
    end
    return c;
end

---0x0CA's fields (nil when too short to be one).
function M.parseComment(s)
    if type(s) ~= 'string' or #s < 0x92 then return nil; end
    local text = s:sub(0x05, 0x04 + 123);
    text = text:gsub('[%z\11].*$', ''):gsub(' +$', '');
    local title = #s >= 0x94 and pkt.r32(s, 0x90) or pkt.r16(s, 0x90);
    return { text = text, name = pkt.str(s, 0x80, 16), title = title, bazaar = pkt.r8(s, 0x7F) % 2 == 1 };
end

-- ---------------------------------------------------------------- one check

---The check these packets belong to: the one going on (same player, within M.FRESH), or a new one.
local function record(id, name)
    local now = M.now();
    local c = M.cur;
    local same = c and now - c.at <= M.FRESH
        and not (id and c.id and c.id ~= id)
        and not (name and c.name and c.name ~= name);
    if not same then
        c = { gear = {}, at = now };
        M.cur = c;
    end
    c.at = now;
    return c;
end

local function told(c) if M.onCheck then pcall(M.onCheck, c); end end

---A check's 0x0C9.
function M.check(p)
    if not p or (p.kind ~= 1 and p.kind ~= 3) then return; end
    local c = record(p.id ~= 0 and p.id or nil, nil);
    c.id, c.index = p.id, p.index;
    if not c.name and p.index and p.index ~= 0 then
        local ok, n = pcall(M.entityName, p.index);
        if ok and n then c.name = n; end
    end
    if p.kind == 1 then
        c.main, c.sub, c.mainLv, c.subLv = p.main, p.sub, p.mainLv, p.subLv;
        c.master, c.ls = p.master, p.ls;
        c.detailsKnown = true;
    else
        -- (the server sends the gear in parts, 8 pieces a packet: each one adds to the check's)
        for slot, g in pairs(p.gear) do c.gear[slot] = g; end
        c.gearKnown = true;
    end
    log('inspect: %s (%d): %s', tostring(c.name), p.id or 0,
        p.kind == 1 and ('jobs %d/%d lv %d/%d'):format(p.main, p.sub, p.mainLv, p.subLv) or ('%d gear'):format(M.count(p.gear)));
    told(c);
end

---A check's 0x0CA.
function M.comment(p)
    if not p then return; end
    local name = p.name ~= '' and p.name or nil;
    local c = record(nil, name);
    c.name = name or c.name;
    c.title = p.title ~= 0 and p.title or nil;
    c.bazaar = p.bazaar;
    local okU, text = pcall(M.toUtf8, p.text);
    c.comment = okU and text or p.text;
    log('inspect: %s: title %d, comment %d bytes', tostring(c.name), p.title or 0, #(p.text or ''));
    told(c);
end

function M.count(gear)
    local n = 0;
    for _ in pairs(gear or {}) do n = n + 1; end
    return n;
end

---The raw fields of a check's details or comment, for the log (nil: not one of those).
function M.rawLine(id, s)
    if type(s) ~= 'string' then return nil; end
    local function hex(a, b) return pkt.hex({ s:byte(a + 1, math.min(#s, b + 1)) }); end
    if id == 0x0C9 and #s >= 0x0C and pkt.r8(s, 0x0A) == 1 then
        return ('inspect raw 0x0C9/1 (%d bytes): ls item %d, name %s, colour %04X; jobs %d/%d lv %d/%d; master %d lv %d flags %d; 0x0B-0x2B: %s')
            :format(#s, pkt.r16(s, 0x0E), hex(0x10, 0x1F), pkt.r16(s, 0x20), pkt.r8(s, 0x22), pkt.r8(s, 0x23),
                pkt.r8(s, 0x24), pkt.r8(s, 0x25), pkt.r8(s, 0x26), pkt.r8(s, 0x27), pkt.r8(s, 0x28), hex(0x0B, 0x2B));
    elseif id == 0x0CA and #s >= 0x92 then
        return ('inspect raw 0x0CA (%d bytes): flags %02X, title %s, 0x78-0x97: %s'):format(#s, pkt.r8(s, 0x7F),
            #s >= 0x94 and pkt.r32(s, 0x90) or pkt.r16(s, 0x90), hex(0x78, 0x97));
    end
    return nil;
end
M.logRaw = function (line) debug.always('%s', line); end   -- (seam: tests)

function M.packet_in(e)
    if e.id == 0x0C9 or e.id == 0x0CA then
        local ok, line = pcall(M.rawLine, e.id, e.data);
        if ok and line then pcall(M.logRaw, line); end
    end
    if e.id == 0x0C9 then M.check(M.parseCheck(e.data));
    elseif e.id == 0x0CA then M.comment(M.parseComment(e.data)); end
end

-- ---------------------------------------------------------------- the game's own check menus

M.MENU = 'inspect';
M.NATIVE = { inspect = true, comment = true };   -- (comment, a name other menus may have: only around a check)
M.NEAR = 1;             -- seconds after the check's menu was last seen that its comment box stays hidden
M.RETRY, M.TRIES = 0.3, 6;
M.sys = nil;            -- cmdmenu.sys when nil: on, menu, front, busy, esc
M.closing, M.leftToGame, M.seenAt = nil, false, nil;
M.onNative = nil;       -- fn(): the game's check came up (XIHQ's opens instead)
M.tap = nil;            -- fn(dik, polls): a key put in the game's key state (set by XIHQ)
M.DIK_ESC = 0x01;

---The game's menus not to draw now (nil: none): its check's, unless one wouldn't close.
local ONLY = { inspect = true };
function M.hidden()
    if M.leftToGame then return nil; end
    local okF, f = pcall(M.focus);
    if okF and f == M.MENU then M.seenAt = M.now(); end
    if M.seenAt and M.now() - M.seenAt <= M.NEAR then return M.NATIVE; end
    return ONLY;
end

function M.closeNative()
    local s = M.sys or require('modules.ui.cmdmenu').sys;
    local now = M.now();
    local okM, m = pcall(s.menu);
    m = okM and m or '';
    if m == M.MENU then M.seenAt = now; end
    if not s.on() or m ~= M.MENU then
        if M.leftToGame then log('inspect: the game\'s check closed'); end
        M.closing, M.leftToGame = nil, false;
        return;
    end
    if M.leftToGame then return; end
    if not M.closing then
        M.closing = { t = now - M.RETRY - 1, tries = 0 };
        log('inspect: the game\'s check (%s) opened: closing it', m);
        if M.onNative then pcall(M.onNative); end
    end
    local c = M.closing;
    if c.tries >= M.TRIES then
        log('inspect: the game\'s check would not close: left to the game');
        M.closing, M.leftToGame = nil, true;
    elseif now - c.t >= M.RETRY then
        local front, busy = M.tap ~= nil or s.front(), s.busy();
        if front and not busy then
            c.t = now;
            -- in the game's own key state (as XIHQ answers the Moogle's and Yes / No boxes): the game reads it with
            -- its window in front or not; else a key press, as the treasure pool's is closed
            local ok;
            if M.tap then ok = pcall(M.tap, M.DIK_ESC, 2); else ok = pcall(s.esc); end
            if ok then c.tries = c.tries + 1; end
        elseif not c.said then
            c.said = true;   -- (an Esc only goes to the game's window when it is in front)
            log('inspect: Esc waits: %s', not front and 'the game is not in front' or 'something else is closing a menu');
        end
    end
end

function M.tick() M.closeNative(); end

return M;
