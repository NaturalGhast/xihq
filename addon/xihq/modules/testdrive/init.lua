--[[
* XIHQ - test driver (debug only: not in release zips, tools/package.*).
*
* Runs step files from Ashita\config\addons\xihq\testdrive\*.txt so a test can play in-game steps without
* anyone's mouse or keyboard: commands, keys held, waits, chat waits, targets, screenshots (modules/testdrive/
* steps for the steps). Off unless turned on: /xihq testdrive on (now and at every load: the marker file
* config\addons\xihq\testdrive-on, as lib/debug's) or once (until unload).
*
* A file <name>.txt is picked up (oldest name first), renamed <name>.running while it runs, then <name>.done,
* with <name>.result beside it: one line a step and the end ("testdrive <id> end pass|fail ..."). The same lines
* go to Ashita\logs\xihq-debug.log, whether /xihq debug is on or not.
*
* Keys: `key` puts its keys in the key state before XIHQ reads it, as the keyboard does, so XIHQ's binds, the
* camera, the jump see them; `gamekey` puts them in after, for the game only. Mouse and cursor handling (right-drag
* steering, cursor recentring, clicks on windows) are not driven: they need real input (testdrive-how-to.md).
--]]

local steps = require('modules.testdrive.steps');

local M = { on = false, POLL = 0.5, KEY_WAIT = 3, TARGET_WAIT = 2, SHOT_WAIT = 5, SHOT_UI_WAIT = 30,
    TARGET_RANGE = 50 };
-- (SHOT_UI_WAIT: lib/shot's PNG at 4K takes 15-25 s; it writes a .png.part first, not a .png till it's whole)

local function install() return AshitaCore:GetInstallPath(); end

-- the world, through Ashita (tests put stand-ins in)
M.sys = {
    now = function () return os.clock(); end,
    dir = function () return install() .. 'config\\addons\\xihq\\testdrive\\'; end,
    shotDir = function () return install() .. 'screenshots\\'; end,   -- where Ashita's plugin writes
    ---where shots end up: lib/shot's folder (in test runs the one config\addons\xihq\testdrive-shots names)
    saveDir = function ()
        local ok, d = pcall(function () return require('lib.shot').sys.dir(); end);
        return (ok and type(d) == 'string' and d ~= '') and d or M.sys.shotDir();
    end,
    ---a file to another folder, another drive too (MoveFileExA, MOVEFILE_COPY_ALLOWED); false while it can't
    move = function (from, to)
        local ffi = require('ffi');
        pcall(ffi.cdef, 'int xihq_td_MoveFileExA(const char* from, const char* to, uint32_t flags) __asm__("MoveFileExA");');
        local ok, r = pcall(function () return ffi.C.xihq_td_MoveFileExA(from, to, 2); end);
        return ok and r ~= 0;
    end,
    ---file names in a folder ending in ext (no path)
    list = function (dir, ext)
        local ok, names = pcall(ashita.fs.get_directory, dir, '.*');
        local out = {};
        if ok and type(names) == 'table' then
            for _, n in pairs(names) do
                if n:sub(-#ext):lower() == ext then out[#out + 1] = n; end
            end
        end
        return out;
    end,
    makeDir = function (dir) pcall(function () if not ashita.fs.exists(dir) then ashita.fs.create_dir(dir); end end); end,
    ---the Journal window's choices (its page, current or complete)
    journal = function () return require('modules.ui.windows.journal').V; end,
    ---the file whose being there turns the driver on at every load (/xihq testdrive on makes it, off removes it)
    marker = function () return install() .. 'config\\addons\\xihq\\testdrive-on'; end,
    remove = function (path) os.remove(path); end,
    read = function (path)
        local f = io.open(path, 'rb');
        if not f then return nil; end
        local s = f:read('*a');
        f:close();
        return s;
    end,
    write = function (path, text)
        local f = io.open(path, 'wb');
        if not f then return false; end
        f:write(text);
        f:close();
        return true;
    end,
    append = function (path, text)
        local f = io.open(path, 'ab');
        if not f then return false; end
        f:write(text);
        f:close();
        return true;
    end,
    rename = function (a, b) os.remove(b); return os.rename(a, b); end,
    queue = function (line) AshitaCore:GetChatManager():QueueCommand(1, line); end,
    loggedIn = function () return require('lib.gamestate').loggedIn(); end,
    player = function () return require('lib.gamestate').playerName(); end,
    ---the nearest entity by that name (case ignored): index, distance; nil when none within range
    find = function (name, range)
        local mm = AshitaCore:GetMemoryManager();
        local ent, party = mm:GetEntity(), mm:GetParty();
        local me = party:GetMemberTargetIndex(0) or 0;
        if me == 0 then return nil; end
        local mx, my = ent:GetLocalPositionX(me), ent:GetLocalPositionY(me);
        local want = name:lower();
        local best, bestD;
        for i = 0, 0x8FF do
            local flags = ent:GetRenderFlags0(i);
            if flags and flags ~= 0 and bit.band(flags, 0x200) ~= 0 and bit.band(flags, 0x4000) == 0 then
                local n = ent:GetName(i);
                if n and n:lower() == want then
                    local d = math.sqrt((ent:GetLocalPositionX(i) - mx) ^ 2 + (ent:GetLocalPositionY(i) - my) ^ 2);
                    if d <= range and (not bestD or d < bestD) then best, bestD = i, d; end
                end
            end
        end
        return best, bestD;
    end,
    setTarget = function (index) require('modules.targeting.init').set(index); end,
    target = function () return require('modules.targeting.init').current(); end,
    chatClose = function () return require('modules.chat.init').closeInput(); end,
    state = function ()
        local mm = AshitaCore:GetMemoryManager();
        local party, ent = mm:GetParty(), mm:GetEntity();
        local me = party:GetMemberTargetIndex(0) or 0;
        local t = require('modules.targeting.init').current();
        local menu = require('lib.gamestate').menu();
        local ev = require('lib.gamestate').event();
        local okS, shown = pcall(function () return require('modules.ui.init').shown(); end);
        return ('zone %d pos %.2f %.2f %.2f target %d%s menu "%s" event %s windows %s'):format(party:GetMemberZone(0) or 0,
            ent:GetLocalPositionX(me) or 0, ent:GetLocalPositionY(me) or 0, ent:GetLocalPositionZ(me) or 0, t,
            t ~= 0 and (' (' .. tostring(ent:GetName(t)) .. ')') or '', menu or '', ev and 'yes' or 'no',
            okS and (shown and 'shown' or 'hidden') or '?');
    end,
    log = function (line)
        local dbg = require('lib.debug');
        local was = dbg.on;
        dbg.on = true;   -- written whether /xihq debug is on or not
        dbg.log('%s', line);
        dbg.on = was;
    end,
    say = function () end,   -- set by XIHQ: a line in the chat
    classic = function () return false; end,   -- set by XIHQ: whether XIHQ is off (classic mode, settings.classic)
    pad = function () return require('modules.pad.init'); end,
    -- the Moogle's menu (modules/ui/moogle): its cursor put on a row; the row it's on (nil: no menu up)
    moogRow = function (row)
        local mg = require('modules.ui.moogle');
        local v = mg.at;
        if not v or not v.entry then return false, "the Moogle's menu isn't up"; end
        if row > #(v.rows or {}) then return false, ('%s has %d rows'):format(tostring(v.name), #(v.rows or {})); end
        local ok, there = pcall(mg.point, v.entry, row);
        if not ok or not there then return false, ("couldn't put the cursor on row %d"):format(row); end
        return true;
    end,
    moogCursor = function ()
        local v = require('modules.ui.moogle').at;
        return v and tonumber(v.cursor) or nil;
    end,
    ---what a check looks at now (a string to compare, case ignored), for steps.check's kinds
    look = function (what, arg)
        local pad = require('modules.pad.init');
        if what == 'context' then return pad.context; end
        if what == 'padon' then return pad.on and 'yes' or 'no'; end
        if what == 'cursor' then return (pad.vcursor and pad.vcursor.on) and 'on' or 'off'; end
        if what == 'window' then return require('modules.ui.wm').isOpen(arg) and 'open' or 'closed'; end
        if what == 'xbside' then return require('modules.pad.xbar').side or 'none'; end
        if what == 'xbset' then return tostring(require('modules.pad.xbar').set()); end
        if what == 'xbused' then
            local p = require('modules.pad.xbar').pressed;
            if not p or require('modules.pad.xbar').sys.now() - p.at > 10 then return 'none'; end
            return tostring(p.n);
        end
        if what == 'classic' then return M.sys.classic() and 'on' or 'off'; end
        if what == 'engaged' then return require('lib.gamestate').engaged() and 'yes' or 'no'; end
        if what == 'menu' then local m = require('lib.gamestate').menu(); return m ~= '' and m or 'none'; end
        if what == 'targetidx' then return require('modules.targeting.init').current(); end
        if what == 'tip' then
            local t = require('modules.ui.widgets').lastTip;
            if not t or os.clock() - t.at > 0.3 then return 'none'; end
            return t.text ~= '' and t.text or '?';
        end
        if what == 'popup' then
            local m = require('modules.ui.widgets').menu;
            return m and ('open: ' .. tostring(m.title or '')) or 'closed';
        end
        if what == 'page' then
            local wm = require('modules.ui.wm');
            if not wm.isOpen('xihqconfig') then return 'none'; end
            local p = require('modules.ui.windows.xihqconfig').current();
            return p and tostring(p.id) or 'none';
        end
        if what == 'target' then
            local t = require('modules.targeting.init').current();
            if t == 0 then return 'none'; end
            return AshitaCore:GetMemoryManager():GetEntity():GetName(t) or '?';
        end
        return '?';
    end,
};

local run;            -- the run going on: { id, stem, steps, i, lines, t0, fails, cur = { step, ... } }
local nextLook = 0;   -- when the folder is looked at next
local sweep;          -- (below)

local function line(text)
    local id = run and run.id or '-';
    local l = ('testdrive %s %s'):format(id, text);
    if run then
        run.lines[#run.lines + 1] = l;
        -- as it goes, so a run cut off (XIHQ reloaded) still shows how far it got
        if run.stem then pcall(M.sys.append, M.sys.dir() .. run.stem .. '.result', l .. '\n'); end
    end
    pcall(M.sys.log, l);
end

-- ---------------------------------------------------------------- keys

---key_state, before XIHQ reads the keys: a `key` step's keys are down, as the keyboard's.
function M.keyStateBefore(p)
    local c = run and run.cur;
    if not c or c.step.op ~= 'key' then return; end
    c.polls = c.polls + 1;
    if c.releasing then return; end
    for _, k in ipairs(c.step.keys) do p[k] = 0x80; end
end

---key_state, after XIHQ: a `gamekey` step's keys are down for the game.
function M.keyStateAfter(p)
    local c = run and run.cur;
    if not c or c.step.op ~= 'gamekey' then return; end
    c.polls = c.polls + 1;
    if c.releasing then return; end
    for _, k in ipairs(c.step.keys) do p[k] = 0x80; end
end

-- ---------------------------------------------------------------- chat

local function plain(s)
    s = s:gsub('[\30\31].', ''):gsub('\127.', ''):gsub('[%z\1-\31]', '');
    return s;
end

---text_in: chat lines during a run, for waitchat.
function M.text_in(e)
    if not run then return; end
    local chat = run.chat;
    chat[#chat + 1] = plain(tostring(e.message_modified or e.message or ''));
    if #chat > 500 then table.remove(chat, 1); run.chatBase = run.chatBase + 1; end
end

-- ---------------------------------------------------------------- steps

local function sameChar()
    if not M.sys.loggedIn() then return false, 'not logged in'; end
    local who = M.sys.player() or '';
    if who:lower() ~= run.char:lower() then
        return false, ('logged in as "%s", the file is for "%s"'):format(who, run.char);
    end
    return true;
end

-- each op: start(c) and poll(c) -> nil (going on), or true/false and what happened
local OPS = {};

OPS.char = {
    start = function (c) return sameChar(); end,
};
OPS.id = { start = function (c) return true, 'run id ' .. run.id; end };
OPS.log = { start = function (c) return true, c.step.text; end };
OPS.state = { start = function (c) return true, M.sys.state(); end };

-- The Moogle's menu up: its cursor put on a row (modules/ui/moogle point, as a click on the row does; no Enter),
-- so a drive starts from a known row (the game keeps the last one). Done once the menu reads it there.
OPS.moogrow = {
    start = function (c)
        local ok, why = M.sys.moogRow(c.step.row);
        if not ok then return false, why; end
    end,
    poll = function (c)
        local at = M.sys.moogCursor();
        if at == c.step.row then return true, ('cursor on row %d'):format(at); end
        if c.age >= 2 then return false, ('the cursor is on row %s'):format(tostring(at)); end
    end,
};
OPS.journal = {
    start = function (c)
        if M.sys.look('window', 'journal') ~= 'open' then return false, 'the Journal is closed'; end
        local V = M.sys.journal();
        V.page, V.done = c.step.page, c.step.done or V.done;
        return true;
    end,
};
---Inventory (bag 0): the first item by that name (case ignored) and how many of it there are in all.
local function invFind(name)
    local want, first, total = name:lower(), nil, 0;
    for _, it in ipairs(require('modules.ui.game').bagItems(0)) do
        if (it.name or ''):lower() == want then first = first or it; total = total + (it.count or 1); end
    end
    return first, total;
end
OPS.dropitem = {
    start = function (c)
        local ok, why = sameChar();
        if not ok then return false, why; end
        local it, total = invFind(c.step.text);
        if not it then return false, ('no "%s" in the Inventory'):format(c.step.text); end
        local dropper = require('modules.ui.dropitem');
        dropper.reset();
        local sent, w = dropper.start(it, c.step.count);
        if not sent then return false, w; end
        c.before = total;
    end,
    poll = function (c)
        local dropper = require('modules.ui.dropitem');
        if dropper.pending then   -- a part of a stack: split off first
            local done, why = dropper.poll();
            if done == false then return false, why; end
            if done == nil then return nil; end
            c.dropped = true;
        end
        local _, total = invFind(c.step.text);
        if total ~= c.before then
            return true, ('%s: %d before, %d after (asked for %d)'):format(c.step.text, c.before, total, c.step.count);
        end
        if c.age >= 6 then return false, ('%s: still %d after 6 s'):format(c.step.text, total); end
    end,
};
-- ---------------------------------------------------------------- stacks (modules/ui/stacker)

local STACK_BAGS = { 0, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16, 1, 9, 2, 4 };
---An item's stacks in every bag: 'bag:slot xcount ...' (case ignored), and a key that changes when they do.
local function stacksOf(name)
    local want, out = name:lower(), {};
    local game = require('modules.ui.game');
    for _, bag in ipairs(STACK_BAGS) do
        local _, max = game.bagSize(bag);
        if (max or 0) > 0 then
            for _, it in ipairs(game.bagItems(bag)) do
                if (it.name or ''):lower() == want then out[#out + 1] = ('%d:%d x%d'):format(bag, it.index, it.count or 1); end
            end
        end
    end
    local text = #out == 0 and 'none' or table.concat(out, ' ');
    return text;
end
local function findIn(bag, name)
    local want = name:lower();
    for _, it in ipairs(require('modules.ui.game').bagItems(bag)) do
        if (it.name or ''):lower() == want then return it; end
    end
end
local function waitChange(c)
    local now = stacksOf(c.step.text);
    if now ~= c.before then return true, ('%s: %s -> %s'):format(c.step.text, c.before, now); end
    if c.age >= 6 then return false, ('%s: still %s after 6 s'):format(c.step.text, now); end
end
OPS.split = {
    start = function (c)
        local ok, why = sameChar();
        if not ok then return false, why; end
        local it = findIn(c.step.bag, c.step.text);
        if not it then return false, ('no "%s" in bag %d'):format(c.step.text, c.step.bag); end
        c.before = stacksOf(c.step.text);
        local sent, w = require('modules.ui.bagmove').split(it, c.step.count);
        if not sent then return false, w; end
    end,
    poll = waitChange,
};
OPS.moveitem = {
    start = function (c)
        local ok, why = sameChar();
        if not ok then return false, why; end
        local it = findIn(c.step.from, c.step.text);
        if not it then return false, ('no "%s" in bag %d'):format(c.step.text, c.step.from); end
        c.before = stacksOf(c.step.text);
        local sent, w = require('modules.ui.bagmove').move(it, c.step.to, math.min(c.step.count, it.count or 1));
        if not sent then return false, w; end
    end,
    poll = waitChange,
};
OPS.stacks = { start = function (c) return true, c.step.text .. ': ' .. stacksOf(c.step.text); end };
OPS.stack = {
    start = function (c)
        local ok, why = sameChar();
        if not ok then return false, why; end
        local st = require('modules.ui.stacker');
        st.cache = nil;
        local list, total = st.find();
        local ids, plan = nil, {};
        for _, g in ipairs(list) do plan[#plan + 1] = ('%s +%d home %d'):format(g.name, g.freed, g.home); end
        c.plan = ('plan [%s] +%d'):format(table.concat(plan, '; '), total);
        if c.step.text:lower() ~= 'all' then
            local it = findIn(0, c.step.text);
            local g = it and st.groupOf(it);
            if not g then return false, ('"%s" in the Inventory is in no split stack (%s)'):format(c.step.text, c.plan); end
            ids = { g.id };
        end
        local sent, w = st.start(ids);
        if not sent then return false, ('%s (%s)'):format(w, c.plan); end
    end,
    poll = function (c)
        local st = require('modules.ui.stacker');
        if st.job then
            if c.age >= 60 then st.stop(); return false, 'still stacking after 60 s: stopped'; end
            return nil;
        end
        local note = st.note or { text = '?' };
        return not note.bad, ('%s; "%s"'):format(c.plan, note.text);
    end,
};

OPS.chatclose = {
    start = function (c)
        local ok, was = pcall(M.sys.chatClose);
        if not ok then return false, tostring(was); end
        return true, was and "XIHQ's chat input closed" or "XIHQ's chat input wasn't open";
    end,
};

OPS.cmd = {
    start = function (c)
        local ok, why = sameChar();
        if not ok then return false, why; end
        M.sys.queue(c.step.text);
        return true, 'queued';
    end,
};

OPS.wait = { poll = function (c) if c.age >= c.step.secs then return true, ''; end end };

-- (lines since the step before began: a command's answer may come before its waitchat starts)
OPS.waitchat = {
    poll = function (c)
        local want = c.step.text:lower();
        local chat = run.chat;
        for i = math.max(1, run.prevMark - run.chatBase + 1), #chat do
            if chat[i]:lower():find(want, 1, true) then return true, ('"%s"'):format(chat[i]); end
        end
        if c.age >= c.step.secs then return false, ('no chat line with "%s" in %g s'):format(c.step.text, c.step.secs); end
    end,
};

local function holdPoll(c)
    if not c.releasing then
        if c.age >= c.step.hold and c.polls >= 2 then
            c.releasing, c.heldPolls, c.polls, c.releasedAt = true, c.polls, 0, c.age;
        elseif c.age >= c.step.hold + M.KEY_WAIT then
            return false, ('the game read the keys %d times in %.1f s (it may not read them while in the background)')
                :format(c.polls, c.age);
        end
        return nil;
    end
    if c.polls >= 1 then   -- the game has seen them let go
        return true, ('%s held %.2f s over %d polls'):format(c.step.names, c.releasedAt, c.heldPolls);
    end
    if c.age >= c.releasedAt + M.KEY_WAIT then return false, 'the game read no keys after letting go'; end
end
OPS.key = { start = function (c) c.polls = 0; end, poll = holdPoll };
OPS.gamekey = OPS.key;

OPS.target = {
    start = function (c)
        local i, d = M.sys.find(c.step.text, M.TARGET_RANGE);
        if not i then return false, ('nobody named "%s" within %d yalms'):format(c.step.text, M.TARGET_RANGE); end
        c.index, c.dist = i, d;
        M.sys.setTarget(i);
    end,
    poll = function (c)
        if M.sys.target() == c.index then return true, ('index %d, %.1f yalms'):format(c.index, c.dist); end
        if c.age >= M.TARGET_WAIT then return false, ('index %d set, but the target is %d'):format(c.index, M.sys.target()); end
    end,
};

-- ui: XIHQ's own (lib/shot), with its windows, written straight to its folder (in test runs the one
-- testdrive-shots names). Otherwise Ashita's plugin (it draws before ImGui does), which always writes to
-- Ashita\screenshots: its picture is moved to lib/shot's folder when that's another, retried while the plugin
-- still has it open. The step's line says where the picture ended up.
OPS.shot = {
    start = function (c)
        c.from = c.step.ui and M.sys.saveDir() or M.sys.shotDir();
        c.to = M.sys.saveDir();
        c.before = {};
        for _, n in ipairs(M.sys.list(c.from, '.png')) do c.before[n] = true; end
        M.sys.queue(c.step.ui and '/xihq shot' or ('/screenshot png' .. (c.step.hide and ' hide' or '')));
    end,
    poll = function (c)
        local wait = c.step.ui and M.SHOT_UI_WAIT or M.SHOT_WAIT;
        if not c.found then
            for _, n in ipairs(M.sys.list(c.from, '.png')) do
                if not c.before[n] then c.found = n; break; end
            end
        end
        if c.found then
            if c.from:lower() == c.to:lower() then return true, c.from .. c.found; end
            M.sys.makeDir(c.to);
            if M.sys.move(c.from .. c.found, c.to .. c.found) then return true, c.to .. c.found; end
            if c.age >= wait then
                return false, ('picture at %s, not moved to %s'):format(c.from .. c.found, c.to);
            end
            return nil;
        end
        if c.age >= wait then
            return false, c.step.ui and ('no new picture in ' .. c.from)
                or ('no new picture in ' .. c.from .. ' (the plugin loaded? /load screenshot)');
        end
    end,
};

-- ---------------------------------------------------------------- the pad

---Whether a check passes now, and what was seen.
function M.checkNow(c)
    local arg = c.args[1];
    local want = (c.what == 'window') and c.args[2] or arg;
    local okL, seen = pcall(M.sys.look, c.what, arg);
    if not okL then return false, tostring(seen); end
    seen = tostring(seen);
    local w = tostring(want):lower();
    local ok;
    if w == 'any' and c.what ~= 'window' then ok = seen ~= 'none' and seen ~= '?';
    elseif c.what == 'target' and w == 'changed' then
        -- another one than at the last target check passed (by index: two may share a name)
        local okI, idx = pcall(M.sys.look, 'targetidx');
        ok = okI and idx ~= 0 and idx ~= M.lastTarget;
    elseif c.what == 'page' and w == 'changed' then
        ok = seen ~= 'none' and seen ~= M.lastPage;
    elseif c.what == 'popup' and w == 'open' then
        ok = seen ~= 'closed';
    elseif c.what == 'popup' and w ~= 'closed' then
        ok = seen:lower():find(w, 1, true) ~= nil;   -- its title has the text
    elseif c.what == 'tip' and w ~= 'none' then
        ok = seen ~= 'none' and seen:lower():find(w, 1, true) ~= nil;   -- its first line has the text
    else ok = seen:lower() == w; end
    if ok and c.what == 'target' then
        local okI, idx = pcall(M.sys.look, 'targetidx');
        if okI then M.lastTarget = idx; end
    end
    if ok and c.what == 'page' then M.lastPage = seen; end
    return ok, seen;
end

-- XIHQ off: its pad, windows and binds don't run, so a step that needs them would fail for another reason
M.CLASSIC = 'classic mode is on (XI:HQ off: Ctrl+Shift+X or /xihq on)';
local function classicOn() local ok, on = pcall(M.sys.classic); return ok and on == true; end

OPS.check = {
    start = function (c)
        local ok, seen = M.checkNow(c.step.check);
        if not ok and c.step.check.what == 'classic' and seen == 'on' then return false, M.CLASSIC; end
        return ok, ('%s is %s'):format(c.step.check.what, seen);
    end,
};

OPS.waitfor = {
    poll = function (c)
        local ok, seen = M.checkNow(c.step.check);
        if ok then return true, ('%s is %s'):format(c.step.check.what, seen); end
        if c.age >= c.step.secs then
            if c.step.check.what == 'classic' and seen == 'on' then return false, M.CLASSIC; end
            return false, ('%s still %s after %g s'):format(c.step.check.what, seen, c.step.secs);
        end
    end,
};

-- pad / stick: held through the pad's own input (modules/pad: as a pad the game reads would be), then let go; done
-- once the pad has read them let go. Says how often the game itself read an XInput pad meanwhile.
local function padStart(c)
    if classicOn() then return false, M.CLASSIC; end   -- (the pad is the game's own then)
    local pad = M.sys.pad();
    c.ticks0, c.polls0 = pad.ticks or 0, pad.xiPolls or 0;
end
local function padPoll(c)
    local pad = M.sys.pad();
    local hold = c.step.hold;
    if not c.released then
        if c.age < hold then
            for _, n in ipairs(c.step.buttons or {}) do pad.fake(n, 1, 0.25); end
            if c.step.axis then pad.fake(c.step.axis, c.step.value, 0.25); end
            return nil;
        end
        pad.unfake();
        c.released, c.ticksHeld = true, (pad.ticks or 0) - c.ticks0;
        c.ticks1 = pad.ticks or 0;
        return nil;
    end
    if (pad.ticks or 0) > c.ticks1 then
        if c.ticksHeld < 2 then return false, ('the pad was read %d times while held'):format(c.ticksHeld); end
        return true, ('%s held %.2f s over %d frames, the game polled XInput %d times'):format(c.step.names or c.step.axis,
            hold, c.ticksHeld, (pad.xiPolls or 0) - c.polls0);
    end
    if c.age >= hold + M.KEY_WAIT then return false, 'the pad was not read after letting go'; end
end
OPS.pad = { start = padStart, poll = padPoll };
OPS.stick = OPS.pad;

-- ---------------------------------------------------------------- runs

local function finish(result, why)
    local r = run;
    r.cur = nil;
    local done = 0;
    for _ in pairs(r.okSteps) do done = done + 1; end
    line(('end %s (%d/%d steps, %.1f s)%s'):format(result, done, #r.steps, M.sys.now() - r.t0, why and (': ' .. why) or ''));
    local dir = M.sys.dir();
    M.sys.write(dir .. r.stem .. '.result', table.concat(r.lines, '\n') .. '\n');
    M.sys.rename(dir .. r.stem .. '.running', dir .. r.stem .. '.done');
    pcall(M.sys.say, ('Test drive %s: %s.'):format(r.id, result));
    run = nil;
end

local function beginStep()
    local step = run.steps[run.i];
    local c = { step = step, t0 = M.sys.now(), age = 0 };
    run.cur = c;
    run.prevMark, run.mark = run.mark, run.chatBase + #run.chat;   -- chat lines seen before this step and the one before
    local op = OPS[step.op];
    if op.start then
        local ok, why = op.start(c);
        if ok ~= nil then return ok, why; end
    end
    if not op.poll then return true, ''; end
    return nil;
end

local function stepDone(ok, why)
    local c = run.cur;
    line(('#%d %s -> %s%s (%.2f s)'):format(run.i, c.step.src, ok and 'ok' or 'FAIL', (why and why ~= '') and (': ' .. why) or '',
        M.sys.now() - c.t0));
    if not ok then
        finish('fail', ('step %d'):format(run.i));
        return;
    end
    run.okSteps[run.i] = true;
    run.i = run.i + 1;
    run.cur = nil;
    if run.i > #run.steps then finish('pass'); end
end

-- Two clients (two characters) can watch one drop folder: a file is taken only by the client logged in as the
-- character its first line names; the other leaves it be (said once in the log).
local leftFor = {};
local function others(text)
    local list = text and steps.parse(text);
    local first = list and list[1];
    if not first or first.op ~= 'char' or not M.sys.loggedIn() then return false; end
    local who = M.sys.player() or '';
    return who ~= '' and who:lower() ~= first.text:lower(), first.text, who;
end

---Starts a step file (its name in the drop folder, ending .txt). False: not taken (gone, or another client's).
function M.start(name)
    local dir = M.sys.dir();
    local stem = name:gsub('%.txt$', '');
    local text = M.sys.read(dir .. name);
    local theirs, char, who = others(text);
    if theirs then
        if not leftFor[name] then
            leftFor[name] = true;
            pcall(M.sys.log, ('testdrive - %s left for %s (logged in as %s)'):format(name, char, who));
        end
        return false;
    end
    if not text or not M.sys.rename(dir .. name, dir .. stem .. '.running') then return false; end
    run = { stem = stem, lines = {}, i = 1, okSteps = {}, t0 = M.sys.now(), steps = {}, chat = {}, chatBase = 0, mark = 0,
        prevMark = 0,
        id = ('%s-%s'):format(stem, os.date('%H%M%S')) };
    local list, errs = steps.parse(text);
    if not list then
        for _, e in ipairs(errs) do line('parse ' .. e); end
        finish('fail', 'the file has errors, nothing run');
        return true;
    end
    run.steps = list;
    run.char = list[1].text;
    for _, s in ipairs(list) do if s.op == 'id' then run.id = s.text:gsub('%s+', '_'); end end
    line(('begin %s, %d steps, for %s'):format(name, #list, run.char));
    return true;
end

-- Logged out mid-run (a /logout, a relog): the next step waits for the login, up to HOLD seconds (a wait step
-- goes on counting: it is how a file waits for one). Not at the start: a file begun logged out fails at once.
M.HOLD = 300;
local FREE = { wait = true, log = true, id = true };
local function held(now)
    local step = run.steps[run.i];
    if not run.wasIn or FREE[step.op] then return false; end
    if M.sys.loggedIn() then
        if run.heldAt then line(('#%d going on: logged in again after %.0f s'):format(run.i, now - run.heldAt)); end
        run.heldAt = nil;
        return false;
    end
    if not run.heldAt then
        run.heldAt = now;
        line(('#%d %s: held, logged out (waits for the login, %d s at most)'):format(run.i, step.src, M.HOLD));
    end
    if now - run.heldAt >= M.HOLD then
        run.cur = { step = step, t0 = run.heldAt, age = 0 };
        run.heldAt = nil;
        stepDone(false, ('not logged in again after %d s'):format(M.HOLD));
        return true;
    end
    return true;
end

---Every frame (d3d_present): the step going on, or the next file.
function M.tick()
    if not M.on then return; end
    local now = M.sys.now();
    if not run then
        if now < nextLook then return; end
        nextLook = now + M.POLL;
        if M.needSweep and M.sys.loggedIn() then M.needSweep = false; sweep(); end
        local names = M.sys.list(M.sys.dir(), '.txt');
        table.sort(names);
        for _, n in ipairs(names) do if M.start(n) then break; end end
        return;
    end
    -- one step's change a frame at most, so keys and commands have a frame to land
    if not run.cur then
        if held(now) then return; end
        if M.sys.loggedIn() then run.wasIn = true; end
        local ok, why = beginStep();
        if ok ~= nil then stepDone(ok, why); end
        return;
    end
    local c = run.cur;
    c.age = now - c.t0;
    local ok, why = OPS[c.step.op].poll(c);
    if ok ~= nil then stepDone(ok, why); end
end

---Stops the run going on (its keys let go).
function M.stop(why)
    if not run then return false; end
    pcall(function () M.sys.pad().unfake(); end);
    if run.cur then line(('#%d %s -> stopped'):format(run.i, run.cur.step.src)); end
    finish('stopped', why);
    return true;
end

---Files left .running by a run of this client's that never ended (XIHQ reloaded): done, with a result saying so.
---Another client's (its char another character) is left running.
function sweep()
    local dir = M.sys.dir();
    for _, n in ipairs(M.sys.list(dir, '.running')) do
        local stem = n:gsub('%.running$', '');
        if others(M.sys.read(dir .. n)) then goto next; end
        local old = M.sys.read(dir .. stem .. '.result') or '';
        M.sys.write(dir .. stem .. '.result', old .. ('testdrive - end interrupted: XIHQ was reloaded or unloaded mid-run '
            .. '(its steps up to then are above)\n'));
        M.sys.rename(dir .. n, dir .. stem .. '.done');
        ::next::
    end
end

local function turnOn()
    M.on = true;
    M.sys.makeDir(M.sys.dir());
    -- logged in: now; else at the first look once logged in (whose runs are whose needs the character)
    M.needSweep = true;
    if M.sys.loggedIn() then M.needSweep = false; sweep(); end
    nextLook = 0;
end

local function setMarker(keep)
    local path = M.sys.marker();
    if keep then
        M.sys.write(path, 'XIHQ: the test driver comes on at every load. /xihq testdrive off, or delete this file.\n');
    else
        M.sys.remove(path);
    end
end

---At XIHQ's load: on when the marker is there (config\addons\xihq\testdrive-on), said in the log and the chat.
function M.boot()
    if M.on or not M.sys.read(M.sys.marker()) then return false; end
    turnOn();
    line('on at load (marker config\\addons\\xihq\\testdrive-on): step files in ' .. M.sys.dir());
    pcall(M.sys.say, 'Test drive on (testdrive-on marker).');
    return true;
end

---/xihq testdrive on|once|off|stop|status|steps
function M.slash(args, say)
    local what = (args[3] or 'status'):lower();
    if what == 'on' or what == 'once' then
        turnOn();
        setMarker(what == 'on');
        say(what == 'on' and ('Test drive on, now and at every load: step files in ' .. M.sys.dir())
            or ('Test drive on until unload: step files in ' .. M.sys.dir()));
    elseif what == 'off' then
        M.stop('turned off');
        M.on = false;
        setMarker(false);
        say('Test drive off, also at the next load.');
    elseif what == 'stop' then
        say(M.stop('stopped by hand') and 'Test drive: run stopped.' or 'Test drive: nothing running.');
    elseif what == 'steps' then
        for _, u in ipairs(steps.USAGE) do say(u); end
    else
        say(('Test drive %s%s%s.'):format(M.on and 'on' or 'off', M.sys.read(M.sys.marker()) and ' (at every load)' or '',
            run and (', running %s step %d/%d'):format(run.id, run.i, #run.steps) or ''));
    end
end

---The run going on (tests).
function M.current() return run; end

---Forgets the run going on and looks at the folder at once (tests).
function M.reset() run, nextLook = nil, 0; end

return M;
