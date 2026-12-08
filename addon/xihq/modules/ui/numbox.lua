--[[
* XIHQ - the box an event asks a number in (the game's "passinpu", lib/numentry), in XIHQ's look: a field to
* type it, Enter or OK to give it. The game's own box is not drawn meanwhile, and gets the answer as if
* typed there.
*
* A Treasure Casket's lock (two digits, 10 to 99) gets more: the chances left, every combination as a
* button (green: still possible; red: ruled out by the hints, still clickable), the hints so far beside them
* (lib/caskethints), and Give Up.
*
* The asker leaving the world (a casket despawning), or gone already when the box opens, gives the box nothing,
* as Give Up does: the game's box and XIHQ's close, and the casket's hints go.
* (nothing given: the server spends no chance on it).
--]]

local imgui   = require('imgui');
local theme   = require('modules.ui.theme');
local W       = require('modules.ui.widgets');
local debug   = require('lib.debug');
local ne      = require('lib.numentry');
local hints   = require('lib.caskethints');

local M = { q = nil };

-- Seams (tests, and set by XIHQ).
M.state = function () return ne.state(); end
M.answer = function (text) return ne.answer(text); end
M.asker = function () return ne.asker(); end
M.entityName = function (i) return ne.entityName(i); end
M.zone = function ()
    local ok, z = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end);
    return ok and z or 0;
end
M.params = function () return require('lib.eventdata').params or {}; end
M.now = os.clock;
-- An entity in the world: its server id, or nil when its index holds nothing in the world (despawned).
M.presence = function (idx)
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    if ent:GetRawEntity(idx) == nil or (tonumber(ent:GetRenderFlags0(idx)) or 0) == 0 then return nil; end
    return tonumber(ent:GetServerId(idx)) or 0;
end
M.startedBy = function (idx) return require('lib.eventdata').startedBy(idx); end   -- the event's NPC, as started
M.GONE_WAIT = 0.5;   -- seconds an NPC must stay gone (not a frame's flicker)
-- Where an entity stands, to the yalm (a casket never moves; a new one in its index stands elsewhere).
M.at = function (idx)
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    return ('%d,%d'):format(math.floor(ent:GetLocalPositionX(idx) + 0.5), math.floor(ent:GetLocalPositionY(idx) + 0.5));
end
local function spot(idx)
    local ok, at = pcall(M.at, idx);
    return ok and at or nil;
end
-- The hints' casket: the one targeted when a hint comes in.
hints.where = function ()
    local mm = AshitaCore:GetMemoryManager();
    local idx = mm:GetTarget():GetTargetIndex(0);
    if not idx or idx == 0 then return M.zone(), nil, nil; end
    return M.zone(), idx, mm:GetEntity():GetName(idx), spot(idx);
end

---Whether XIHQ's box is up (the game's is then not drawn).
function M.shown() return M.q ~= nil; end

---Each frame: follows the game's box (on: XIHQ is on).
function M.tick(on)
    local st = on and M.state() or nil;
    if not st or not st.numeric then
        if M.q then debug.log('numbox: closed'); end
        M.q = nil;
        return;
    end
    if M.q then
        M.watch(M.q);
        return;
    end
    local q = { max = st.max, text = { '' }, focus = true };
    local okA, idx = pcall(M.asker);
    if okA and idx then
        q.asker = idx;
        local okP, sid = pcall(M.presence, idx);
        q.sid = okP and sid or nil;   -- nil: not in the world to begin with (nothing to watch)
    end
    local name = okA and idx and select(2, pcall(M.entityName, idx)) or nil;
    -- the NPC that started the event gone already (or its index another's): closed at once
    local okW, was, wasName = pcall(M.startedBy, idx);
    if okA and idx and okW and was and q.sid ~= was then
        q.sid, q.goneAt, name = was, -math.huge, wasName or name;
    end
    if st.max == 2 and type(name) == 'string' and name == ne.CASKET then
        q.casket = true;
        local p = M.params()[0];
        q.chances = (type(p) == 'number' and p > 0 and p < 100) and p or nil;
        hints.track(M.zone(), idx, q.chances, spot(idx));
    end
    M.q = q;
    debug.log('numbox: open (%d digits%s)', st.max, q.casket and ', a Treasure Casket' or '');
    if q.goneAt then M.watch(q); end
end

---The asker gone from the world (or its index another's): nothing given, the casket's hints forgotten.
function M.watch(q)
    if q.given or not q.sid then return; end
    local okP, sid = pcall(M.presence, q.asker);
    if okP and sid == q.sid then q.goneAt = nil; return; end
    local t = M.now();
    q.goneAt = q.goneAt or t;
    if t - q.goneAt < M.GONE_WAIT then return; end
    debug.log('numbox: the asker (%d) left the world: closed, nothing given', q.asker);
    if q.casket then hints.forget(); end
    M.give('');
end

---Gives n (text or number) as the answer.
function M.give(n)
    local q = M.q;
    if not q or q.given then return false; end
    local text = tostring(n or ''):gsub('%D', ''):sub(1, q.max);
    if M.answer(text) then
        q.given = true;
        return true;
    end
    return false;
end

---A hint as a short label.
function M.label(h)
    local k = h.kind;
    if k == 'range' then return ('%d to %d'):format(h.lo, h.hi); end
    if k == 'guess' then return ('%s %d'):format(h.more and 'Above' or 'Below', h.guess); end
    if k == 'bound' then return ('%s %d'):format(h.more and 'Above' or 'Below', h.n); end
    if k == 'parity' then return ('%s digit %s'):format(h.first and '1st' or '2nd', h.odd and 'odd' or 'even'); end
    if k == 'digits' then
        return ('%s digit %s'):format(h.first and '1st' or '2nd', table.concat(h.set, '/'));
    end
    if k == 'either' then return ('Has a %d'):format(h.d); end
    return h.text or '?';
end

-- ---------------------------------------------------------------- drawing

local FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration or 0, ImGuiWindowFlags_NoBackground or 0,
    ImGuiWindowFlags_NoSavedSettings or 0, ImGuiWindowFlags_NoMove or 0);

M.LOOK = {
    fill = { 0.09, 0.09, 0.10 }, fillA = 0.86, edge = { 1, 1, 1 }, edgeA = 0.32,
    title = { 1, 1, 1, 1 }, text = { 0.86, 0.86, 0.84, 1 }, dim = { 0.55, 0.55, 0.55, 1 },
    liveA = 0.50, outA = 0.38, hoverA = 0.75,   -- a combination's fill: the theme's good (possible) or bad colour
    cellBase = { 0.07, 0.07, 0.08 },             -- ... mixed into this, solid (busy scenes don't show through)
};

---A combination's fill: the theme's good when still possible, bad when ruled out; solid. Colour, alpha.
function M.cellColour(live, hover)
    local L = M.LOOK;
    local C = theme.C or {};
    local c = (live and C.good or C.bad) or (live and { 0.55, 0.85, 0.45, 1 } or { 0.95, 0.40, 0.35, 1 });
    local a = hover and L.hoverA or (live and L.liveA or L.outA);
    local b = L.cellBase;
    return { b[1] + (c[1] - b[1]) * a, b[2] + (c[2] - b[2]) * a, b[3] + (c[3] - b[3]) * a, 1 }, 1;
end

local function cell(dl, id, x, y, w, h, label, live)
    local L = M.LOOK;
    local s = theme.s;
    imgui.SetCursorScreenPos({ x, y });
    imgui.InvisibleButton(id, { w, h });
    local hover = imgui.IsItemHovered();
    local col = theme.u32(M.cellColour(live, hover));
    dl:AddRectFilled({ x, y }, { x + w, y + h }, col, 3 * s);
    local tw, th = W.measure(label, 13);
    W.text(dl, x + (w - (tw or 0)) / 2, y + (h - (th or 13)) / 2, label, live and L.title or L.dim, 13, false, false);
    if hover then pcall(function () require('modules.ui.cursor').point('link'); end); end
    return imgui.IsItemClicked(0);
end

function M.draw()
    local q = M.q;
    if not q or q.given then return; end
    local s = theme.s;
    local L = M.LOOK;
    local io = imgui.GetIO();
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;
    local pad = 14 * s;
    local cw, ch, gap = 34 * s, 22 * s, 3 * s;      -- a combination's button
    local gridW = q.casket and (10 * cw + 9 * gap) or 0;
    local sideW = q.casket and 150 * s or 0;
    local bw = q.casket and (pad * 2 + gridW + pad + sideW) or 300 * s;
    local bh = q.casket and (pad * 2 + 30 * s + 9 * ch + 8 * gap + 40 * s) or (pad * 2 + 74 * s);
    local bx = math.max(20 * s, sw * 0.5 - bw / 2);
    local by = math.max(40 * s, math.min(sh * 0.5 - bh / 2, sh - bh - 40 * s));

    imgui.SetNextWindowPos({ bx, by }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ bw, bh }, ImGuiCond_Always);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowBorderSize, 0);
    local began = imgui.Begin('###xihq_numbox', { true }, FLAGS);
    local ok, err = pcall(function ()
        if not began then return; end
        local dl = imgui.GetWindowDrawList();
        dl:AddRectFilled({ bx, by }, { bx + bw, by + bh }, theme.u32(L.fill, L.fillA), 6 * s);
        dl:AddRect({ bx, by }, { bx + bw, by + bh }, theme.u32(L.edge, L.edgeA), 6 * s, 0, 1 * s);
        local x, y = bx + pad, by + pad;
        W.text(dl, x, y, q.casket and 'Combination (10-99)' or 'Enter a number', L.title, 16, false, true);
        if q.chances then
            W.textRight(dl, bx + bw - pad, y, ('Chances: %d'):format(q.chances), L.text, 14, false, true);
        end
        y = y + 30 * s;
        local left, nLeft;
        if q.casket then
            left, nLeft = hints.left(hints.hints);
            for row = 0, 8 do
                for col = 0, 9 do
                    local c = (row + 1) * 10 + col;
                    local cx, cy = x + col * (cw + gap), y + row * (ch + gap);
                    if cell(dl, '##nb' .. c, cx, cy, cw, ch, tostring(c), left[c] == true) then M.give(c); end
                end
            end
            -- the hints beside the numbers
            local hx, hy = x + gridW + pad, y;
            W.text(dl, hx, hy, ('%d left'):format(nLeft), L.title, 14, false, true);
            hy = hy + 22 * s;
            if #hints.hints == 0 then
                W.text(dl, hx, hy, 'No hints yet', L.dim, 13, false, true);
            end
            for _, h in ipairs(hints.hints) do
                if hy > y + 9 * ch then break; end
                W.text(dl, hx, hy, M.label(h), L.text, 13, false, true);
                hy = hy + 19 * s;
            end
            y = y + 9 * ch + 8 * gap + 10 * s;
        end
        -- the field: Enter or OK gives it
        imgui.SetCursorScreenPos({ x, y });
        imgui.PushItemWidth(80 * s);
        if q.focus then imgui.SetKeyboardFocusHere(0); q.focus = false; end
        local flags = bit.bor(ImGuiInputTextFlags_CharsDecimal or 0, ImGuiInputTextFlags_EnterReturnsTrue or 0);
        local entered = imgui.InputText('##xihq_numbox_in', q.text, q.max + 1, flags);
        imgui.PopItemWidth();
        imgui.SetCursorScreenPos({ x + 90 * s, y - 2 * s });
        local okClick = W.button('##nb_ok', 'OK', 70 * s, 26 * s, (q.text[1] or '') == '');
        if (entered or okClick) and (q.text[1] or '') ~= '' then M.give(q.text[1]); end
        if q.casket then
            imgui.SetCursorScreenPos({ x + 170 * s, y - 2 * s });
            if W.button('##nb_giveup', 'Give Up', 90 * s, 26 * s) then M.give(''); end
        end
    end);
    imgui.End();
    imgui.PopStyleVar(2);
    if not ok then error(err, 0); end
end

return M;
