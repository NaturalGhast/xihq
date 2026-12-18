--[[
* XIHQ - K.O.: XIHQ's box in place of the game's ("dead": the time left and Back to Home Point, with its help
* line across the top). The time left to be raised, and Return to Home Point, which asks the game's own
* "Return to Home Point?" (answered in XIHQ's Yes / No box, modules/ui/confirm).
*
* Return to Home Point presses Enter for the game's K.O. menu, as the player would there (it has the one
* button); only while that menu has the game's focus. The time: the server gives an hour from the moment you
* fall; XIHQ counts it from when it saw you fall (loaded while K.O.: not known, not shown).
*
* A raise (the game's "resynus": "Allow yourself to be revived? Yes / No", its cursor on Yes when it opens):
* the box asks Accept revival? with Accept and Decline, answered with the game's keys (its cursor moved to
* the answer with Up / Down, then Enter), only while that menu has the focus. Up / Down pressed meanwhile
* move the game's cursor (two rows, round): XIHQ follows. The game's menu and its help line aren't drawn.
* A Tractor offer opens the same menu; the server's packet for it says which (0x0F9, "RES": 0x0A u16, 1 Raise,
* 2 Tractor, 0 back to the plain K.O. menu; XiPackets and the server's own source agree). The server sends it
* twice; one is noted. Who cast it isn't sent with it: while K.O., the last raise-family spell (or an item)
* someone else finished on you (the action packet, 0x028) is noted, and an offer opening within M.WITHIN
* seconds of it says who: "Petpal wishes to cast Raise III on you." Otherwise (a GM's !raise): Accept revival?
* The server may send the offer before the cast's packet: one arriving while the offer is up, unnamed, names it.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local debug = require('lib.debug');

local M = { wm = nil, enabled = false, fellAt = nil, wasDead = false };

M.MENU = 'dead';          -- the game's K.O. menu
M.RAISE = 'resynus';      -- the game's "Allow yourself to be revived?" (Yes / No)
M.YES, M.NO = 1, 2;
M.STEP = 0.12;            -- seconds between the keys of an answer
M.LIMIT = 3600;           -- seconds to be raised in, from the fall
M.STATUS_DEAD = { [2] = true, [3] = true };   -- the player's status while K.O.
local DIK_RETURN, DIK_UP, DIK_DOWN = 0x1C, 0xC8, 0xD0;

-- Seams (the game, for tests).
M.now = function () return os.time(); end
M.clock = function () return os.clock(); end
M.openNames = function () return require('modules.ui.windows.talk').openNames; end
M.open = function () local o = M.openNames(); return o ~= nil and o[M.MENU] == true; end
M.raiseOpen = function () local o = M.openNames(); return o ~= nil and o[M.RAISE] == true; end
M.focus = function () return require('lib.gamestate').menu(); end
M.status = function ()
    local mm = AshitaCore:GetMemoryManager();
    local idx = mm:GetParty():GetMemberTargetIndex(0);
    return mm:GetEntity():GetStatus(idx);
end
M.tap = function () end   -- set by XIHQ: (dik, polls) presses a key for the game

---Whether XIHQ's K.O. box is up (and the game's not drawn): XIHQ on, the game's K.O. menu open.
function M.up()
    return M.enabled == true and (M.open() or M.raiseOpen());
end

---Whether the box asks a raise now (the game's menu open, not yet answered).
function M.offered()
    return M.enabled == true and M.raiseOpen() and M.raise ~= nil and not M.raise.answered;
end

---Each frame: notes the fall, and puts the box up or away.
function M.tick()
    local okS, st = pcall(M.status);
    local dead = okS and M.STATUS_DEAD[st] == true;
    if dead and not M.wasDead then
        -- seen falling now (not on loading while K.O.: then the time isn't known)
        if M.seen then M.fellAt = M.now(); debug.log('ko: fell (status %s)', tostring(st)); end
    elseif not dead and M.wasDead then
        M.fellAt, M.cast = nil, nil;
        debug.log('ko: up again');
    end
    if okS then M.wasDead, M.seen = dead, true; end
    -- a raise offered: the game's cursor starts on Yes; gone once its menu closes (a second one asks again)
    local okR, raising = pcall(M.raiseOpen);
    raising = okR and raising == true;
    if raising and not M.raise then
        -- who offers it: the cast noted just before, if it was one of this kind
        local c = M.cast;
        local by = c and (M.now() - c.at) <= M.WITHIN and (c.kind == nil or M.kind == nil or c.kind == M.kind) and c or nil;
        M.raise, M.cast = { cursor = M.YES, by = by }, nil;
        debug.log('ko: a %s offered%s', M.kind or 'raise (kind not sent)', by and (' by ' .. by.who) or '');
    elseif not raising and M.raise then
        debug.log('ko: the raise menu closed');
        M.raise = nil;
    end
    local r = M.raise;
    if r and r.seq and #r.seq > 0 and M.clock() >= (r.nextAt or 0) then
        local ok, f = pcall(M.focus);
        if ok and f == M.RAISE then
            local k = table.remove(r.seq, 1);
            M.tap(k, 2);
            r.nextAt = M.clock() + M.STEP;
        else
            debug.log('ko: the game\'s focus is "%s", not its raise menu: answer stopped', tostring(f));
            r.seq, r.answered = nil, nil;
        end
    end
    local want = M.up();
    M.def.h = M.offered() and M.H_RAISE or M.H;   -- the window's height (wm reads def.h each frame)
    if M.wm then
        local isOpen = M.wm.isOpen('ko');
        if want and not isOpen then M.show();
        elseif not want and isOpen then M.wm.close('ko'); end
    end
end

---The time left to be raised, as m:ss (nil when not known).
function M.left()
    if not M.fellAt then return nil; end
    local s = math.max(0, M.LIMIT - (M.now() - M.fellAt));
    return ('%d:%02d'):format(math.floor(s / 60), s % 60);
end

---Return to Home Point: Enter for the game's K.O. menu, which asks "Return to Home Point?". False when that
---menu doesn't have the focus (something else would get the Enter).
function M.home()
    local ok, f = pcall(M.focus);
    if not ok or f ~= M.MENU then
        debug.log('ko: Return to Home Point: the game\'s focus is "%s", not its K.O. menu: no key sent', tostring(f));
        return false;
    end
    M.tap(DIK_RETURN, 2);
    debug.log('ko: Return to Home Point: Enter for the game\'s K.O. menu');
    return true;
end

M.KINDS = { [1] = 'raise', [2] = 'tractor' };   -- 0x0F9's type (0: the plain K.O. menu again)

-- The action packet (0x028): a spell finished (category 4, its id) or an item used (5) on you by someone else.
M.SPELLS = { [12] = 'raise', [13] = 'raise', [140] = 'raise', [494] = 'raise', [264] = 'tractor' };
M.CAT_SPELL, M.CAT_ITEM = 4, 5;
M.WITHIN = 10;   -- seconds from it to the offer
M.myId = function () return AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0); end
M.spellName = function (id) return (require('modules.ui.casting').spellInfo(id)); end
M.itemName = function (id) return (require('modules.ui.casting').itemInfo(id)); end
M.nameOf = function (sid)
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    for i = 0, 0x8FF do
        if ent:GetServerId(i) == sid then local n = ent:GetName(i); return n ~= '' and n or nil; end
    end
    return nil;
end

---A raise (or tractor) cast on you while K.O.: who and what, for the offer that follows.
local function action(e)
    if not M.wasDead then return; end
    local a = require('modules.ui.statuses').actions(e.data);
    if not a or (a.category ~= M.CAT_SPELL and a.category ~= M.CAT_ITEM) then return; end
    local kind = a.category == M.CAT_SPELL and M.SPELLS[a.param] or (a.category == M.CAT_ITEM and 'item') or nil;
    if not kind then return; end
    local me = M.myId();
    if not me or me == 0 or a.actor == me then return; end
    local onMe = false;
    for _, t in ipairs(a.targets) do if t.id == me then onMe = true; end end
    if not onMe then return; end
    local okW, who = pcall(M.nameOf, a.actor);
    local okN, what = pcall(a.category == M.CAT_SPELL and M.spellName or M.itemName, a.param);
    if not (okW and who and okN and what and what ~= '') then return; end
    local c = { who = who, what = what, use = a.category == M.CAT_ITEM, kind = kind ~= 'item' and kind or nil, at = M.now() };
    debug.log('ko: %s %s %s on you', who, c.use and 'used' or 'cast', what);
    local r = M.raise;
    if r and not r.by and not r.answered and (c.kind == nil or M.kind == nil or c.kind == M.kind) then
        r.by = c;   -- the offer came first
    else
        M.cast = c;
    end
end

---The server's raise / tractor packet: which one the menu asks.
function M.packet_in(e)
    if e.id == 0x028 and type(e.data) == 'string' then action(e); return; end
    if e.id ~= 0x0F9 or not e.data or #e.data < 0x0C then return; end
    local t = e.data:byte(0x0A + 1) + e.data:byte(0x0B + 1) * 0x100;
    local kind = M.KINDS[t];
    if kind == M.kind and M.kindType == t then return; end   -- the same one again
    M.kind, M.kindType = kind, t;
    debug.log('ko: raise / tractor packet: type %d (%s)', t, kind or 'the plain K.O. menu');
end

---What the box asks: who offers it when known; else a Tractor only when the server said so, anything else revival.
function M.ask()
    local by = M.raise and M.raise.by;
    if by then return (by.use and M.ASK_USE or M.ASK_CAST):format(by.who, by.what); end
    return M.kind == 'tractor' and M.ASK_TRACTOR or M.ASK;
end

---Answers the raise: the game's cursor to Yes or No, then Enter. False when its menu doesn't have the focus.
function M.answer(yes)
    local r = M.raise;
    if not r or r.answered then return false; end
    local ok, f = pcall(M.focus);
    if not ok or f ~= M.RAISE then
        debug.log('ko: raise: the game\'s focus is "%s", not its raise menu: no key sent', tostring(f));
        return false;
    end
    local want = yes and M.YES or M.NO;
    local seq = {};
    if r.cursor ~= want then seq[1] = want == M.NO and DIK_DOWN or DIK_UP; end
    seq[#seq + 1] = DIK_RETURN;
    r.seq, r.nextAt, r.answered, r.cursor = seq, 0, true, want;
    debug.log('ko: raise: %s (%d move%s, then Enter)', yes and 'accepted' or 'declined', #seq - 1, #seq == 2 and '' or 's');
    return true;
end

---Up or Down pressed while the game's raise menu has the focus (it moves its cursor; XIHQ follows).
function M.cursorKey(dir)
    local r = M.raise;
    if not r or r.answered then return; end
    local ok, f = pcall(M.focus);
    if not ok or f ~= M.RAISE then return; end
    r.cursor = ((r.cursor - 1 + dir) % 2) + 1;
end

-- ---------------------------------------------------------------- the box

function M.show()
    local wm = M.wm;
    if not wm then return; end
    local st = wm.state('ko');
    local io = imgui.GetIO();
    local s = theme.s or 1;
    if io and io.DisplaySize and io.DisplaySize.x > 0 then
        st.x = math.floor((io.DisplaySize.x - M.def.w * s) / 2);
        st.y = math.floor(io.DisplaySize.y * 0.16);
    end
    wm.open('ko');
end

M.TEXT = 'Wait to be raised, or return to your home point.';

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    local cx = win.x + win.w / 2;
    W.textCentre(dl, cx, win.y, 'K.O.', theme.C.text, 20);
    W.textCentre(dl, cx, win.y + 30 * s, M.TEXT, theme.C.dim, 14);
    local left = M.left();
    if left then W.textCentre(dl, cx, win.y + 52 * s, 'Time left  ' .. left, theme.C.orange, 18, 'ko_left'); end
    local bw, bh = 220 * s, 30 * s;
    local by = win.y + win.h - bh;
    if M.offered() then
        -- a raise: the question and Accept / Decline under the time, over Return to Home Point (the box is
        -- M.H_RAISE tall meanwhile)
        local aw, gap = 140 * s, 16 * s;
        local ay = by - bh - 16 * s;
        W.textCentre(dl, cx, ay - 26 * s, M.ask(), theme.C.text, 16);
        imgui.SetCursorScreenPos({ cx - aw - gap / 2, ay });
        if W.button('##ko_accept', 'Accept', aw, bh) then M.answer(true); end
        imgui.SetCursorScreenPos({ cx + gap / 2, ay });
        if W.button('##ko_decline', 'Decline', aw, bh) then M.answer(false); end
    end
    imgui.SetCursorScreenPos({ cx - bw / 2, by });
    local okF, f = pcall(M.focus);
    local home = okF and f == M.MENU;   -- with the raise asked, the game's K.O. menu hasn't the focus
    if W.button('##ko_home', 'Return to Home Point', bw, bh, not home) and home then M.home(); end
end

M.ASK, M.ASK_TRACTOR = 'Accept revival?', 'Accept Tractor?';
M.ASK_CAST, M.ASK_USE = '%s wishes to cast %s on you.', '%s wishes to use %s on you.';
M.H, M.H_RAISE = 130, 220;   -- the box's height: plain, with a raise offered

M.def = {
    id = 'ko', title = 'K.O.', gameKeys = true, w = 420, h = 130, x = 0.39, y = 0.16, resizable = false,
    chrome = {
        noTitle = true,
        title = 24,                     -- the strip it's dragged by
        inset = { 24, 18, 24, 16 },
        frame = function (dl, x0, y0, x1, y1) theme.panel(dl, x0, y0, x1, y1); return true; end,
    },
    draw = draw,
    fixed = true,   -- no X, not closed by Esc: it goes when you're raised or back home
    visible = function () return M.up(); end,
};

function M.init(wm)
    M.wm = wm;
end

return M;
