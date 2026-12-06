pcall(function () require("ffi").cdef("uint32_t GetTickCount(void);"); end);
--[[
* xifui - an event's choices, as FFXIV lists them: the question on top, the answers as rows. Click one (or
* use the game's own keys, Up/Down and Enter, as before).
*
* The answers are read from the game (lib/eventdata): the running event's choice opcode names the message,
* the zone's dialogue file holds its text. Answering moves the game's own cursor there with Up/Down and
* presses Enter, so the game takes the answer as its own. When the text can't be read, the game's own
* menu is all there is, as before.
--]]

local imgui     = require('imgui');
local theme     = require('modules.ui.theme');
local W         = require('modules.ui.widgets');
local gamestate = require('lib.gamestate');
local debug     = require('lib.debug');
local data      = require('lib.eventdata');
local memsafe   = require('lib.memsafe');

local M = { q = nil };

M.MENU = 'query';
local DIK_UP, DIK_DOWN, DIK_RETURN = 0xC8, 0xD0, 0x1C;
local STEP = 0.12;   -- seconds between key presses

-- Seams for tests.
local okFfi, ffi = pcall(require, 'ffi');
M.now = function ()
    local ok, t = pcall(function () return ffi.C.GetTickCount() / 1000; end);
    return ok and t or os.clock();
end
M.menu = function () return gamestate.menu(); end
M.tap = function () end   -- set by xifui: (dik) presses a key for the game
M.find = function () return data.findQuery(); end
M.context = function (entIndex)
    local ctx = { params = data.params };
    pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        ctx.player = mm:GetParty():GetMemberName(0);
        ctx.zone = mm:GetParty():GetMemberZone(0);
        if entIndex then ctx.npc = mm:GetEntity():GetName(entIndex); end
        local race = mm:GetEntity():GetRace(mm:GetParty():GetMemberTargetIndex(0));
        ctx.female = race == 2 or race == 4 or race == 6 or race == 7;
    end);
    return ctx;
end

---Reads the open choice. Returns it, or nil (and why) when it can't.
function M.load()
    local q, entIndex = M.find();
    if not q then return nil, 'no event on a choice'; end
    if not q.msg then return nil, ('message operand %04X not readable'):format(q.ops[1]); end
    local ctx = M.context(entIndex);
    local raw = ctx.zone and data.message(ctx.zone, q.msg);
    if not raw then return nil, ('message %d of zone %s not read'):format(q.msg, tostring(ctx.zone)); end
    local text = data.decodeQuery(raw, ctx);
    local list = data.visible(text, q.mask);
    if #list == 0 then return nil, ('message %d has no options'):format(q.msg); end
    local cur = 1;
    for pos, it in ipairs(list) do if it[2] == q.cursor then cur = pos; end end
    debug.log('choice: message %d (cursor %d, mask %X): "%s" -> %d options', q.msg, q.cursor, q.mask,
        text.question:sub(1, 60), #list);
    for pos, it in ipairs(list) do debug.log('  %d: %s', pos, it[1]); end
    return { question = text.question, list = list, cursor = cur, npc = ctx.npc };
end

---Each frame: reads a choice the game opens, drops it when the game closes it, and plays the keys of
---an answer one at a time.
function M.tick(on)
    local t = M.now();
    local open = on and M.menu() == M.MENU;
    if not open then
        if M.q or M.tries then debug.log('choice: closed'); end
        M.q, M.tries, M.seq, M.box, M.rows = nil, nil, nil, nil, nil;
        M.hideQuery(false);
        return;
    end
    -- the game fills its choice in over a frame or two: try for half a second
    if not M.q and (M.tries or 0) < 30 then
        M.tries = (M.tries or 0) + 1;
        local ok, q, why = pcall(M.load);
        if ok and q then
            M.q = q;
        elseif M.tries == 30 then
            debug.log('choice: left to the game (%s)', ok and tostring(why) or tostring(q));
        end
    end
    if M.seq and #M.seq > 0 and t >= (M.nextAt or 0) then
        local k = table.remove(M.seq, 1);
        M.tap(k);
        M.nextAt = t + STEP;
    end
    M.hideQuery(M.hideTest == true);
end

---Answers with the option at pos (1-based in the list): the game's cursor goes there, then Enter.
function M.choose(pos)
    local q = M.q;
    if not q or q.chosen or not q.list[pos] then return; end
    local seq = {};
    local d = pos - q.cursor;
    for _ = 1, math.abs(d) do seq[#seq + 1] = d > 0 and DIK_DOWN or DIK_UP; end
    seq[#seq + 1] = DIK_RETURN;
    M.seq, M.nextAt = seq, 0;
    q.cursor, q.chosen = pos, true;
    debug.log('choice: answering %d (%s): %d moves, then Enter', pos, q.list[pos][1], math.abs(d));
end

---Up or Down pressed while the choice is open (the game moves its cursor; xifui follows).
function M.cursorKey(dir)
    local q = M.q;
    if not q or q.chosen then return; end
    local n = #q.list;
    q.cursor = ((q.cursor - 1 + dir) % n) + 1;
    M.logCursor();
end

-- ---------------------------------------------------------------- looking into the game's menu (debug)

---With /xifui debug: what changed in the choice menu's object since the last key, to find its cursor.
function M.logCursor()
    if not debug.on then return; end
    local obj, hdr = gamestate.menuObject();
    local function snap(at, n)
        if at == 0 or not memsafe.readable(at, n) then return nil; end
        return ashita.memory.read_string(at, n);
    end
    for _, it in ipairs({ { 'obj', obj }, { 'hdr', hdr } }) do
        local now = snap(it[2], 0x100);
        local before = M.snaps and M.snaps[it[1]];
        if now and before then
            local diffs = {};
            for i = 1, #now do
                if now:byte(i) ~= before:byte(i) then
                    diffs[#diffs + 1] = ('+%02X %d->%d'):format(i - 1, before:byte(i), now:byte(i));
                end
            end
            debug.log('choice: cursor %d; %s changed: %s', M.q and M.q.cursor or -1, it[1], table.concat(diffs, ', '));
        end
        M.snaps = M.snaps or {};
        M.snaps[it[1]] = now;
    end
end

---/xifui hidetest: hides the game's choice menu through its primitive's visibility bytes (as hideparty
---does), to see in game whether that works. Only bytes that read 1 are touched, and put back while the
---menu is still open.
function M.hideQuery(on)
    local h = M.hidden;
    if on then
        local obj = gamestate.menuObject();
        local prim = obj ~= 0 and memsafe.u32(obj + 0x08) or 0;
        if prim == 0 then return; end
        if not h or h.prim ~= prim then
            local a, b = memsafe.visBytes(prim);
            debug.log('choice: menu primitive %08X, bytes %s %s', prim, tostring(a), tostring(b));
            if a ~= 1 and b ~= 1 then M.hidden = { prim = prim, skip = true }; return; end
            M.hidden = { prim = prim, a = a, b = b };
            h = M.hidden;
        end
        if h.skip then return; end
        ashita.memory.write_uint8(prim + 0x69, 0);
        ashita.memory.write_uint8(prim + 0x6A, 0);
    elseif h then
        if not h.skip and M.menu() == M.MENU then
            ashita.memory.write_uint8(h.prim + 0x69, h.a);
            ashita.memory.write_uint8(h.prim + 0x6A, h.b);
        end
        M.hidden = nil;
    end
end

-- ---------------------------------------------------------------- drawing

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration or 0, ImGuiWindowFlags_NoBackground or 0,
    ImGuiWindowFlags_NoSavedSettings or 0, ImGuiWindowFlags_NoMove or 0, ImGuiWindowFlags_NoFocusOnAppearing or 0);

function M.draw(scale)
    local q = M.q;
    if not q then M.box, M.rows = nil, nil; return; end
    local s = theme.s;
    local io = imgui.GetIO();
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;

    local bw = math.min(560 * s, sw - 40 * s);
    local pad = 18 * s;
    local qlines = q.question ~= '' and W.wrap(q.question, bw - pad * 2, 17) or {};
    local rh = 36 * s;
    local head = #qlines > 0 and (#qlines * 24 * s + 14 * s) or 0;
    local bh = pad * 2 + head + #q.list * rh;
    local bx = (sw - bw) / 2;
    local by = sh - 150 * s - 140 * s - bh - 30 * s;   -- above where the talk box sits

    imgui.SetNextWindowPos({ bx, by }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ bw, bh }, ImGuiCond_Always);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, 0);
    local began = imgui.Begin('###xifui_choice', { true }, FLAGS);
    local ok, err = pcall(function ()
        if not began then return; end
        local dl = imgui.GetWindowDrawList();
        theme.panel(dl, bx, by, bx + bw, by + bh);
        dl:AddRect({ bx, by }, { bx + bw, by + bh }, theme.u32(theme.C.line, 0.9), 8 * s, 0, 1.5 * s);
        local y = by + pad;
        for i, line in ipairs(qlines) do
            W.text(dl, bx + pad, y + (i - 1) * 24 * s, line, theme.C.title, 17, false, true);
        end
        if #qlines > 0 then
            y = y + #qlines * 24 * s + 4 * s;
            theme.rule(dl, bx + pad, bx + bw - pad, y);
            y = y + 10 * s;
        end
        local mx, my = imgui.GetMousePos();
        M.rows = {};
        for pos, it in ipairs(q.list) do
            local r = { bx + 8 * s, y, bx + bw - 8 * s, y + rh - 2 * s };
            M.rows[pos] = r;
            local hover = mx >= r[1] and mx <= r[3] and my >= r[2] and my <= r[4];
            if hover and not q.chosen and pos ~= q.hover then q.hover = pos; end
            local on = pos == q.cursor;
            if on then dl:AddRectFilled({ r[1], r[2] }, { r[3], r[4] }, theme.u32(theme.C.select), 5 * s); end
            if hover then dl:AddRectFilled({ r[1], r[2] }, { r[3], r[4] }, theme.u32(theme.C.hover), 5 * s); end
            if on then
                local ax, ay = r[1] + 14 * s, (r[2] + r[4]) / 2;
                dl:AddTriangleFilled({ ax - 5 * s, ay - 7 * s }, { ax - 5 * s, ay + 7 * s }, { ax + 6 * s, ay },
                    theme.u32(theme.C.accent));
            end
            W.text(dl, r[1] + 30 * s, r[2] + 8 * s, it[1], on and theme.C.title or theme.C.text, 16, false, true);
            y = y + rh;
        end
        M.box = { bx, by, bx + bw, by + bh };
        imgui.SetCursorScreenPos({ bx, by });
        imgui.InvisibleButton('##choice', { math.max(1, bw), math.max(1, bh) });
    end);
    imgui.End();
    imgui.PopStyleVar(2);
    if not ok then error(err, 0); end
end

---mouse: a click on an answer picks it; any click on the box is kept from the game (a click is its
---Enter, which would answer with its own cursor).
function M.mouse(e)
    local b = M.box;
    if not b or not M.q then return; end
    local msg = e.message;
    if msg ~= 0x201 and msg ~= 0x202 and msg ~= 0x203 then return; end
    if e.x < b[1] or e.x > b[3] or e.y < b[2] or e.y > b[4] then return; end
    if msg == 0x201 then
        for pos, r in ipairs(M.rows or {}) do
            if e.x >= r[1] and e.x <= r[3] and e.y >= r[2] and e.y <= r[4] then M.choose(pos); end
        end
    end
    e.blocked = true;
end

return M;
