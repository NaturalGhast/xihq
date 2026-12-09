--[[
* XIHQ - Linkshells, as FFXIV's: a tab for each slot (Linkshell 1, Linkshell 2) and Your Shells. The data and
* the packets: modules/ui/linkshell.
*
*   Linkshell 1 / 2  the shell's name and colour, your rank; Make Linkpearl (a sack or the shell), Unequip.
*                    The message: read; posted (Linkshell 1's, as your rank allows); who may post (the shell).
*                    The members online: rank, name, job, area; each column sorts, filters on top (a part of
*                    the name, job, area). Click: target (when near). Right-click: tell, invite, ... and, as
*                    your rank allows, sack / pearl and kick (asked first).
*                    Nothing worn there: your shells to equip in that slot.
*   Your Shells      every linkshell, pearlsack and linkpearl you carry: equip in 1 or 2, unequip; a New
*                    Linkshell: Create (a name and a colour).
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local ls    = require('modules.ui.linkshell');

local M = { targeting = nil, wm = nil };

local V = {
    tab = 1,
    f = { [1] = {}, [2] = {} },   -- per slot: text, job, zone, order, desc
    edit = nil,                   -- { slot, buf }: the message being written
    ask = nil,                    -- { kind = 'kick' | 'rank' | 'pearl' | 'unequip', slot, name, rank, toSack }
    create = nil,                 -- { e, name = { '' }, r, g, b }
    refreshed = {},               -- [lsid] = when last asked by the window
};
M.V = V;

local ROW = 28;
M.REFRESH = 30;   -- seconds between member lists while the window is open

for s = 1, 2 do V.f[s] = { text = { '' }, job = 0, zone = 0, order = 'rank', desc = false }; end

local function text(buf) return (tostring(buf[1] or ''):gsub('%z.*$', '')); end

local function input(id, hint, buf, size, width, flags)
    imgui.PushItemWidth(width);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    local entered = imgui.InputTextWithHint(id, hint, buf, size, flags or ImGuiInputTextFlags_EnterReturnsTrue or 0);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    return entered;
end

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

---A shell's colour as a round swatch at (cx, cy).
local function swatch(dl, cx, cy, r, color)
    local c = ls.rgb(color);
    dl:AddCircleFilled({ cx, cy }, r, theme.u32({ c[1], c[2], c[3] }, 1), 16);
    dl:AddCircle({ cx, cy }, r, theme.u32({ 1, 1, 1 }, 0.35), 16, 1 * theme.s);
end

local RANK_COL = { [1] = theme.C.gold, [2] = theme.C.accent, [3] = theme.C.dim };
local RANK_LONG = { [1] = 'Linkshell holder', [2] = 'Pearlsack', [3] = 'Linkpearl' };

-- Seams for tests.
M.now = function () return os.clock(); end

---Someone's index in the world around you (0: not here).
M.indexOf = function (name)
    name = tostring(name or ''):lower();
    if name == '' then return 0; end
    for idx = 0x400, 0x8FF do
        local ok, e = pcall(game.entity, idx);
        if ok and e and e.isPC and e.name:lower() == name then return idx; end
    end
    return 0;
end

-- ---------------------------------------------------------------- opening

---The tab's labels: each slot's shell by name.
function M.labels()
    local eq = ls.equipped();
    local out = {};
    for s = 1, 2 do
        local e = eq[s];
        out[s] = e and e.name ~= '' and ('%d  %s'):format(s, e.name) or ('Linkshell %d'):format(s);
    end
    out[3] = 'Your Shells';
    return out;
end

---Asks for what a slot shows: its members (now and then) and its message (once).
function M.refresh(slot, force)
    local e = ls.equipped()[slot];
    if not e then return; end
    if ls.membersOff() then   -- the live game: the message only (the game's own menu lists the members)
        local m = ls.msgs[slot];
        if force or not m or (not m.got and not m.busy) then ls.askMsg(slot, force); end
        return;
    end
    local t = M.now();
    local last = V.refreshed[e.lsid];
    if force or not last or t - last >= M.REFRESH or t < last then
        V.refreshed[e.lsid] = t;
        ls.ask(e.lsid, force);
    end
    local m = ls.msgs[slot];
    if force or not m or (not m.got and not m.busy) then ls.askMsg(slot, force); end
end

---Opens the window at a slot (1, 2) or 'shells', with an ask from a command (modules/ui/linkshell.command).
function M.openAt(what, ask)
    if what == 1 or what == 2 then V.tab = what; elseif what == 'shells' then V.tab = 3; end
    if ask then
        local slot = (what == 1 or what == 2) and what or 1;
        if ask.kind == 'message' then
            -- the editor: Linkshell 1's, when your rank may post (the server takes no other)
            if slot == 1 and ls.canPost(1) then
                V.edit = { slot = 1, buf = { ls.cleanMsg(ask.text or '') } };
                if ask.text == nil or ask.text == '' then
                    local m = ls.msgs[1];
                    V.edit.buf[1] = m and m.text or '';
                end
            end
        elseif ask.kind == 'create' then
            for _, e in ipairs(ls.shells()) do
                if e.id == ls.ITEM.new and e.bag == 0 then M.startCreate(e); break; end
            end
        elseif ask.kind == 'pearl' then
            V.ask = { kind = 'pearl', slot = slot };
        elseif ask.kind == 'kick' or ask.kind == 'rank' then
            local rank = M.rankOf(slot, ask.name);
            V.ask = { kind = ask.kind, slot = slot, name = ask.name, rank = rank, toSack = rank ~= 2 };
        end
    end
    if M.wm then M.wm.open('linkshell'); end
end

---Someone's rank in a slot's shell, from its member list (nil: not listed).
function M.rankOf(slot, name)
    local e = ls.equipped()[slot];
    local l = e and ls.lists[e.lsid];
    name = tostring(name or ''):lower();
    for _, m in ipairs(l and l.items or {}) do if m.name:lower() == name then return m.rank; end end
    return nil;
end

function M.startCreate(e)
    V.create = { e = e, name = { '' }, r = 15, g = 15, b = 15 };
end

-- ---------------------------------------------------------------- asks (a line above the list)

local ASK_TEXT = {
    kick = function (a) return ('Kick %s? Their pearl breaks.'):format(a.name), 'Kick'; end,
    rank = function (a)
        return a.toSack and ('Give %s a pearlsack?'):format(a.name) or ('Make %s\'s pearlsack a linkpearl?'):format(a.name),
            a.toSack and 'Make Sack' or 'Make Pearl';
    end,
    pearl = function () return 'Make a linkpearl? It goes to your inventory.', 'Make'; end,
    unequip = function (a) return ('Unequip Linkshell %d?'):format(a.slot), 'Unequip'; end,
};

local function doAsk(a)
    local ok, why;
    if a.kind == 'kick' then ok, why = ls.kick(a.slot, a.name, a.rank);
    elseif a.kind == 'rank' then ok, why = ls.setRank(a.slot, a.name, a.toSack);
    elseif a.kind == 'pearl' then ok, why = ls.makePearl(a.slot);
    elseif a.kind == 'unequip' then ok, why = ls.unequip(a.slot); end
    if not ok and why then ls.setNote(why, true); end
    if ok and (a.kind == 'kick' or a.kind == 'rank') then
        local e = ls.equipped()[a.slot];
        if e then V.refreshed[e.lsid] = M.now() - M.REFRESH + 2; end   -- the list again in a moment
    end
end

---The ask's line, when it is for this slot. Its height.
local function askLine(dl, x, y, w, slot)
    local a = V.ask;
    if not a or a.slot ~= slot or not ASK_TEXT[a.kind] then return 0; end
    local s = theme.s;
    local h = 40 * s;
    panel(dl, x, y, x + w, y + h);
    local q, verb = ASK_TEXT[a.kind](a);
    W.text(dl, x + 12 * s, y + 11 * s, q, theme.C.title, 14);
    local bw = 110 * s;
    imgui.SetCursorScreenPos({ x + w - 2 * bw - 14 * s, y + 6 * s });
    if W.button('##lsaskyes', verb, bw, 28 * s) then V.ask = nil; doAsk(a); end
    imgui.SetCursorScreenPos({ x + w - bw - 8 * s, y + 6 * s });
    if W.button('##lsaskno', 'Cancel', bw, 28 * s) then V.ask = nil; end
    return h + 8 * s;
end

-- ---------------------------------------------------------------- a slot: the header

local function header(dl, x, y, w, slot, e)
    local s = theme.s;
    local h = 52 * s;
    panel(dl, x, y, x + w, y + h);
    swatch(dl, x + 24 * s, y + h / 2, 11 * s, e.color);
    W.text(dl, x + 44 * s, y + 7 * s, e.name ~= '' and e.name or 'Linkshell', theme.C.title, 17, true);
    local rank = (RANK_LONG[e.kind] or '') .. (e.guess and '  (slot not confirmed yet)' or '');
    W.text(dl, x + 44 * s, y + 29 * s, rank, RANK_COL[e.kind] or theme.C.dim, 13);
    local bw = 140 * s;
    local bx = x + w - bw - 10 * s;
    imgui.SetCursorScreenPos({ bx, y + 12 * s });
    if W.button('##lsunequip' .. slot, 'Unequip', bw, 28 * s) then V.ask = { kind = 'unequip', slot = slot }; end
    if ls.canMakePearl(slot) then
        imgui.SetCursorScreenPos({ bx - bw - 8 * s, y + 12 * s });
        if W.button('##lsmake' .. slot, 'Make Linkpearl', bw, 28 * s) then V.ask = { kind = 'pearl', slot = slot }; end
    end
    return h + 8 * s;
end

-- ---------------------------------------------------------------- a slot: the message

local RIGHT_ITEMS = { { key = 0, label = ls.RIGHTS[0] }, { key = 1, label = ls.RIGHTS[1] }, { key = 2, label = ls.RIGHTS[2] } };

local function messageBox(dl, x, y, w, slot)
    local s = theme.s;
    local m = ls.msgs[slot] or {};
    local editing = V.edit and V.edit.slot == slot;
    local lines = {};
    if not editing then
        local body = m.text and m.text ~= '' and m.text or nil;
        if body then lines = W.wrap(body, w - 24 * s, 14);
        else lines = { (m.busy or not m.got) and '...' or 'No message.' }; end
    end
    local h = editing and 84 * s or math.max(68 * s, (38 + 18 * #lines) * s + (m.poster and m.poster ~= '' and 18 * s or 0));
    panel(dl, x, y, x + w, y + h);
    W.label(dl, x + 12 * s, y + 9 * s, 'MESSAGE', 13);
    local bw = 90 * s;
    if editing then
        imgui.SetCursorScreenPos({ x + 12 * s, y + 42 * s });
        local entered = input('##lsmsgedit', 'The linkshell message', V.edit.buf, ls.MSG_MAX + 1, w - 24 * s - 2 * (bw + 6 * s));
        imgui.SetCursorScreenPos({ x + w - 2 * (bw + 6 * s) - 4 * s, y + 40 * s });
        if W.button('##lsmsgpost', 'Post', bw, 28 * s) or entered then
            local ok, why = ls.post(text(V.edit.buf));
            if ok then V.edit = nil; elseif why then ls.setNote(why, true); end
        end
        imgui.SetCursorScreenPos({ x + w - bw - 10 * s, y + 40 * s });
        if W.button('##lsmsgcancel', 'Cancel', bw, 28 * s) then V.edit = nil; end
        return h + 8 * s;
    end
    local ty = y + 32 * s;
    for _, l in ipairs(lines) do
        W.text(dl, x + 12 * s, ty, l, (m.text and m.text ~= '') and theme.C.text or theme.C.dim, 14);
        ty = ty + 18 * s;
    end
    if m.poster and m.poster ~= '' then
        local when = (m.time or 0) > 1000000000 and ('  ' .. os.date('%Y-%m-%d %H:%M', m.time)) or '';
        W.text(dl, x + 12 * s, ty + 2 * s, m.poster .. when, theme.C.dim, 12);
    end
    -- the top right: who may post (the shell), Edit
    local rx = x + w - 10 * s;
    if slot == 1 and ls.canPost(1) then
        imgui.SetCursorScreenPos({ rx - bw, y + 6 * s });
        if W.button('##lsmsgedit1', 'Edit', bw, 26 * s) then V.edit = { slot = 1, buf = { m.text or '' } }; end
        rx = rx - bw - 8 * s;
    end
    if slot == 1 and ls.rank(1) == 1 then
        local cur = m.rights or 1;
        local dw = 150 * s;
        imgui.SetCursorScreenPos({ rx - dw, y + 6 * s });
        W.dropdown('##lsrights', ls.RIGHTS[cur] or '?', dw, RIGHT_ITEMS, cur, function (k)
            if k ~= cur then
                local ok, why = ls.setRights(k);
                if not ok and why then ls.setNote(why, true); end
            end
        end);
        W.textRight(dl, rx - dw - 8 * s, y + 10 * s, 'Who may post', theme.C.dim, 12);
    end
    return h + 8 * s;
end

-- ---------------------------------------------------------------- a slot: the members

local function cols(x, w)
    local c = {
        { key = 'rank', label = 'RANK', w = 0.13 }, { key = 'name', label = 'NAME', w = 0.32 },
        { key = 'job', label = 'JOB', w = 0.20 }, { key = 'area', label = 'LOCATION', w = 0.35 },
    };
    local cx = x;
    for _, col in ipairs(c) do col.x0 = cx; cx = cx + w * col.w; col.x1 = cx; end
    c[#c].x1 = x + w - 4 * theme.s;
    return c;
end

local function jobText(e)
    if e.anon then return 'Anon.'; end
    if not e.mjob or e.mjob == 0 then return ''; end
    local t = ('%s%d'):format(game.job(e.mjob), e.mlvl or 0);
    if e.sjob and e.sjob > 0 then t = t .. ('/%s%d'):format(game.job(e.sjob), e.slvl or 0); end
    return t;
end
M.jobText = jobText;

local function memberTip(e)
    local lines = { { e.name, theme.C.title, 15, true } };
    lines[#lines + 1] = { e.away and 'Away' or 'Online', e.away and theme.C.gold or theme.C.good, 13 };
    if e.rank and RANK_LONG[e.rank] then lines[#lines + 1] = { RANK_LONG[e.rank], RANK_COL[e.rank], 13 }; end
    local j = jobText(e);
    if j ~= '' then lines[#lines + 1] = { j, theme.C.text, 13 }; end
    local where = ls.zoneOf(e.zone);
    if where ~= '' then lines[#lines + 1] = { where, theme.C.dim, 13 }; end
    if not e.me then lines[#lines + 1] = { 'Right-click: menu', theme.C.dim, 12 }; end
    return lines;
end

---Someone's menu: the usual (tell, invite, ...) and the linkshell's, as your rank allows.
function M.memberMenu(slot, e)
    local idx = M.indexOf(e.name);
    local list = {};
    local okI, interact = pcall(require, 'modules.ui.interact');
    if okI and interact.menuFor then
        local okL, l = pcall(interact.menuFor, idx, 'player', e.name);
        if okL and type(l) == 'table' then list = l; end
    end
    if ls.canRank(slot) and (e.rank == 2 or e.rank == 3) then
        local toSack = e.rank == 3;
        list[#list + 1] = { toSack and 'Give a pearlsack' or 'Make a linkpearl', function ()
            V.ask = { kind = 'rank', slot = slot, name = e.name, rank = e.rank, toSack = toSack };
        end };
    end
    if ls.canKick(slot, e.rank) then
        list[#list + 1] = { 'Kick from linkshell', function ()
            V.ask = { kind = 'kick', slot = slot, name = e.name, rank = e.rank };
        end };
    end
    if #list > 0 then W.openMenu(e.name, list); end
end

local function memberRows(ldl, lx, ry, lw, list, c, slot)
    local s = theme.s;
    local cur = game.targetIndex();
    local okT, te = pcall(game.entity, cur);
    local targetName = okT and te and te.name or nil;
    for n, e in ipairs(list) do
        imgui.SetCursorScreenPos({ lx, ry });
        local _, _, hover = W.hit('##lsm' .. n, lw, ROW * s);
        if W.shown() then
            if targetName == e.name then ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + ROW * s }, theme.u32(theme.C.select), 4 * s);
            elseif hover then ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + ROW * s }, theme.u32(theme.C.hover), 4 * s); end
            local ty = ry + 6 * s;
            W.text(ldl, c[1].x0 + 6 * s, ty, ls.RANK[e.rank or 0] or '', RANK_COL[e.rank or 0] or theme.C.dim, 13);
            ldl:AddCircleFilled({ c[2].x0 + 9 * s, ry + ROW * s / 2 }, 4 * s, theme.u32(e.away and theme.C.gold or theme.C.good), 10);
            W.text(ldl, c[2].x0 + 20 * s, ty, e.name, e.me and theme.C.title or theme.C.player, 14);
            W.text(ldl, c[3].x0 + 6 * s, ty, jobText(e), theme.C.text, 13, 'number');
            W.text(ldl, c[4].x0 + 6 * s, ty, ls.zoneOf(e.zone), theme.C.text, 13);
            if hover then W.tip(memberTip(e)); end
        end
        if imgui.IsItemClicked(0) and M.targeting then
            local idx = M.indexOf(e.name);
            if idx ~= 0 then M.targeting.set(idx); end
        end
        if imgui.IsItemClicked(1) and not e.me then M.memberMenu(slot, e); end
        ry = ry + ROW * s;
    end
    return ry;
end

---The jobs and zones in a list, for its filters: { { key, label } } each, 'Any' first.
local function choices(items)
    local jobs, zones, seenJ, seenZ = { { key = 0, label = 'Any job' } }, { { key = 0, label = 'Any area' } }, {}, {};
    for _, e in ipairs(items or {}) do
        if e.mjob and e.mjob > 0 and not seenJ[e.mjob] then seenJ[e.mjob] = true; jobs[#jobs + 1] = { key = e.mjob, label = game.job(e.mjob) }; end
        if e.zone and e.zone > 0 and not seenZ[e.zone] then
            seenZ[e.zone] = true;
            local n = ls.zoneOf(e.zone);
            zones[#zones + 1] = { key = e.zone, label = n ~= '' and n or ('Zone ' .. e.zone) };
        end
    end
    table.sort(jobs, function (a, b) return a.key < b.key; end);
    table.sort(zones, function (a, b) if a.key == 0 or b.key == 0 then return a.key == 0 and b.key ~= 0; end return a.label < b.label; end);
    return jobs, zones;
end

local function labelOf(items, key, dflt)
    for _, it in ipairs(items) do if it.key == key then return it.label; end end
    return dflt;
end

local function noteLine(dl, x, y)
    local n = ls.note;
    if n and n.at and ls.now() - n.at < 6 and ls.now() >= n.at then
        W.text(dl, x, y, n.text, n.bad and theme.C.bad or theme.C.text, 13);
    end
end

-- ---------------------------------------------------------------- a slot with nothing worn

local function equipList(dl, x, y, w, h, slot)
    local s = theme.s;
    W.text(dl, x + 4 * s, y + 4 * s, ('Nothing in Linkshell %d.'):format(slot), theme.C.dim, 15);
    local ry = y + 36 * s;
    local any = false;
    for n, e in ipairs(ls.shells()) do
        if e.bag == 0 and e.kind >= 1 and e.kind <= 3 and not e.equipped then
            any = true;
            imgui.SetCursorScreenPos({ x, ry });
            W.hit('##lsel' .. n, w - 130 * s, ROW * s);
            swatch(dl, x + 14 * s, ry + ROW * s / 2, 8 * s, e.color);
            W.text(dl, x + 30 * s, ry + 6 * s, e.name, theme.C.title, 14);
            W.text(dl, x + 30 * s + W.measure(e.name, 14) + 10 * s, ry + 7 * s, ls.KIND[e.kind] or '', RANK_COL[e.kind] or theme.C.dim, 13);
            imgui.SetCursorScreenPos({ x + w - 120 * s, ry });
            if W.button('##lseq' .. n, 'Equip', 120 * s, (ROW - 2) * s) then
                local ok, why = ls.equip(e, slot);
                if not ok and why then ls.setNote(why, true); end
            end
            ry = ry + ROW * s + 2 * s;
        end
    end
    if not any then W.text(dl, x + 4 * s, ry, 'No linkshell or pearl in your inventory.', theme.C.dim, 13); ry = ry + 24 * s; end
    noteLine(dl, x + 4 * s, ry + 8 * s);
    return ry;
end

-- ---------------------------------------------------------------- a slot's page

local function slotPage(dl, x, y, w, h, slot)
    local s = theme.s;
    local e = ls.equipped()[slot];
    if not e then
        if V.ask and V.ask.slot == slot and V.ask.kind ~= 'kick' then V.ask = nil; end
        equipList(dl, x, y, w, h, slot);
        return;
    end
    M.refresh(slot);
    local top = y + header(dl, x, y, w, slot, e);
    top = top + messageBox(dl, x, top, w, slot);
    top = top + askLine(dl, x, top, w, slot);
    if ls.membersOff() then   -- the live game: no member list (the game's own menu has it)
        noteLine(dl, x, top + 4 * s);
        return;
    end
    local l = ls.lists[e.lsid] or { items = {}, total = 0 };
    local f = V.f[slot];
    -- the filters
    local jobs, zones = choices(l.items);
    imgui.SetCursorScreenPos({ x, top });
    input('##lsfind' .. slot, 'Filter names', f.text, 16, 170 * s, 0);
    imgui.SetCursorScreenPos({ x + 178 * s, top });
    W.dropdown('##lsjob' .. slot, labelOf(jobs, f.job, 'Any job'), 110 * s, jobs, f.job, function (k) f.job = k; end);
    imgui.SetCursorScreenPos({ x + 294 * s, top });
    W.dropdown('##lszone' .. slot, labelOf(zones, f.zone, 'Any area'), 190 * s, zones, f.zone, function (k) f.zone = k; end);
    imgui.SetCursorScreenPos({ x + w - 100 * s, top - 1 * s });
    if W.button('##lsrefresh' .. slot, 'Refresh', 100 * s, 28 * s, l.busy) then M.refresh(slot, true); end
    -- the headers
    local hy = top + 36 * s;
    local c = cols(x + 6 * s, w - 12 * s);
    W.sortHeaders(dl, hy, c, f.order, f.desc, function (key)
        if f.order == key then f.desc = not f.desc; else f.order, f.desc = key, false; end
    end);
    local ly = hy + 20 * s;
    dl:AddLine({ x, ly - 2 * s }, { x + w, ly - 2 * s }, theme.u32(theme.C.rule), 1 * s);
    local footer = 34 * s;
    local list = ls.view(l.items, { text = text(f.text), job = f.job, zone = f.zone, order = f.order, desc = f.desc });
    imgui.SetCursorScreenPos({ x, ly });
    if imgui.BeginChild('##lslist' .. slot, { w, math.max(40 * s, y + h - footer - ly) }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 14 * s;
        ry = memberRows(ldl, lx, ry, lw, list, cols(lx, lw), slot);
        local msg;
        if l.busy and #l.items == 0 then msg = 'Asking the server...';
        elseif l.err then msg = 'The search server did not answer (' .. tostring(l.err) .. ').';
        elseif #l.items == 0 then msg = 'Nobody online.';
        elseif #list == 0 then msg = 'Nothing matches the filters.'; end
        if msg then W.textCentre(ldl, lx + lw / 2, ry + 30 * s, msg, theme.C.dim, 14); ry = ry + 60 * s; end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    -- the footer
    local by = y + h - footer + 8 * s;
    dl:AddLine({ x, by - 6 * s }, { x + w, by - 6 * s }, theme.u32(theme.C.rule), 1 * s);
    noteLine(dl, x, by + 4 * s);
    local counter = tostring(#l.items);
    W.counter(dl, x + w - 10 * s, by + 2 * s, counter, 16);
    W.textRight(dl, x + w - 10 * s - W.measure(counter, 16, 'counter') - 10 * s, by + 5 * s,
        (l.total or 0) > #l.items and ('Online (up to %d shown)'):format(ls.SHOWN) or 'Online', theme.C.dim, 12);
end

-- ---------------------------------------------------------------- Your Shells

local function createBox(dl, x, y, w)
    local s = theme.s;
    local c = V.create;
    local h = 124 * s;
    panel(dl, x, y, x + w, y + h);
    W.label(dl, x + 12 * s, y + 10 * s, 'NEW LINKSHELL', 13);
    imgui.SetCursorScreenPos({ x + 12 * s, y + 34 * s });
    local entered = input('##lsnewname', 'Name (3-20 letters)', c.name, ls.NAME_MAX + 1, 260 * s);
    local cx = x + 290 * s;
    for k, which in ipairs({ { 'r', 'Red' }, { 'g', 'Green' }, { 'b', 'Blue' } }) do
        local bx = cx + (k - 1) * 120 * s;
        W.text(dl, bx, y + 12 * s, which[2], theme.C.dim, 12);
        imgui.SetCursorScreenPos({ bx, y + 32 * s });
        local d = W.stepper('##lsnew' .. which[1], tostring(c[which[1]]), 110 * s);
        if d ~= 0 then c[which[1]] = math.max(0, math.min(15, c[which[1]] + d)); end
    end
    swatch(dl, cx + 3 * 120 * s + 14 * s, y + 45 * s, 12 * s, ls.colorWord(c.r, c.g, c.b));
    local bw = 110 * s;
    imgui.SetCursorScreenPos({ x + w - 2 * bw - 16 * s, y + h - 38 * s });
    if W.button('##lsnewgo', 'Create', bw, 28 * s) or entered then
        local ok, why = ls.create(c.e, text(c.name), c.r, c.g, c.b);
        if ok then V.create = nil; ls.setNote('Creating ' .. ls.cleanName(text(c.name)) .. '...');
        elseif why then ls.setNote(why, true); end
    end
    imgui.SetCursorScreenPos({ x + w - bw - 10 * s, y + h - 38 * s });
    if W.button('##lsnewno', 'Cancel', bw, 28 * s) then V.create = nil; end
    return h + 8 * s;
end

local function shellsPage(dl, x, y, w, h)
    local s = theme.s;
    local top = y;
    if V.create then top = top + createBox(dl, x, top, w); end
    local hc = { { key = 'name', label = 'NAME', x0 = x + 6 * s, x1 = x + w * 0.40, sort = false },
        { key = 'kind', label = 'KIND', x0 = x + w * 0.40, x1 = x + w * 0.56, sort = false },
        { key = 'where', label = 'WHERE', x0 = x + w * 0.56, x1 = x + w - 6 * s, sort = false } };
    W.sortHeaders(dl, top + 2 * s, hc, nil, false, function () end);
    local ly = top + 22 * s;
    dl:AddLine({ x, ly - 2 * s }, { x + w, ly - 2 * s }, theme.u32(theme.C.rule), 1 * s);
    local footer = 34 * s;
    local list = ls.shells();
    local eq = ls.equipped();
    imgui.SetCursorScreenPos({ x, ly });
    if imgui.BeginChild('##lsshells', { w, math.max(40 * s, y + h - footer - ly) }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 14 * s;
        for n, e in ipairs(list) do
            local function worn(k) return eq[k] and eq[k].bag == e.bag and eq[k].index == e.index; end
            local slot = (worn(1) and 1) or (worn(2) and 2) or nil;
            imgui.SetCursorScreenPos({ lx, ry });
            local _, _, hover = W.hit('##lss' .. n, lw * 0.56, ROW * s);
            if hover then ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + ROW * s }, theme.u32(theme.C.hover), 4 * s); end
            local ty = ry + 6 * s;
            if e.id ~= ls.ITEM.new then swatch(ldl, lx + 14 * s, ry + ROW * s / 2, 8 * s, e.color); end
            W.text(ldl, lx + 30 * s, ty, e.id == ls.ITEM.new and 'New Linkshell' or e.name, e.kind == 4 and theme.C.dim or theme.C.title, 14);
            W.text(ldl, lx + lw * 0.40, ty, ls.KIND[e.kind] or '', RANK_COL[e.kind] or theme.C.dim, 13);
            W.text(ldl, lx + lw * 0.56, ty, slot and ('Linkshell %d'):format(slot) or game.bagName(e.bag),
                slot and theme.C.good or theme.C.dim, 13);
            -- its buttons, from the right
            local bw = 96 * s;
            local bx = lx + lw - bw;
            local function btn(id, label, fn, off)
                imgui.SetCursorScreenPos({ bx, ry + 1 * s });
                if W.button(id .. n, label, bw, (ROW - 2) * s, off) then
                    local ok, why = fn();
                    if ok == false and why then ls.setNote(why, true); end
                end
                bx = bx - bw - 6 * s;
            end
            if e.id == ls.ITEM.new then
                btn('##lscr', 'Create', function () M.startCreate(e); return true; end, e.bag ~= 0);
            elseif slot then
                btn('##lsun', 'Unequip', function () return ls.unequip(slot); end);
            elseif e.kind >= 1 and e.kind <= 3 then
                btn('##lse2', 'Equip 2', function () return ls.equip(e, 2); end, e.bag ~= 0);
                btn('##lse1', 'Equip 1', function () return ls.equip(e, 1); end, e.bag ~= 0);
            end
            if hover and e.bag ~= 0 and e.kind ~= 4 then W.tip({ { 'Move it to your inventory to use it.', theme.C.dim, 12 } }); end
            ry = ry + ROW * s;
        end
        if #list == 0 then
            W.textCentre(ldl, lx + lw / 2, ry + 30 * s, 'No linkshell, pearlsack or linkpearl.', theme.C.dim, 14);
            ry = ry + 60 * s;
        end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    local by = y + h - footer + 8 * s;
    dl:AddLine({ x, by - 6 * s }, { x + w, by - 6 * s }, theme.u32(theme.C.rule), 1 * s);
    noteLine(dl, x, by + 4 * s);
end

-- ---------------------------------------------------------------- the window

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    imgui.SetCursorScreenPos({ win.x, win.y + 2 * s });
    V.tab = W.tabs('##lstabs', M.labels(), V.tab, win.w);
    local x, y = win.x, win.y + 42 * s;
    local h = win.y + win.h - y - 4 * s;
    if V.tab == 3 then shellsPage(dl, x, y, win.w, h); else slotPage(dl, x, y, win.w, h, V.tab); end
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

M.def = { id = 'linkshell', title = 'Linkshells', w = 780, h = 620, x = 0.30, y = 0.14, draw = draw,
    onOpen = function ()
        ls.forget();
        for slot = 1, 2 do M.refresh(slot, true); end
    end };

---Rows for a linkshell item's menu in the Inventory: equip in 1 or 2, unequip, create.
function M.itemRows(it, list)
    if not it or not it.id or it.id < ls.ITEM.new or it.id > ls.ITEM.pearl then return; end
    local e;
    for _, x in ipairs(ls.shells()) do if x.bag == it.bag and x.index == it.index then e = x; break; end end
    if not e then return; end
    local function act(fn) return function () local ok, why = fn(); if not ok and why then ls.setNote(why, true); end end; end
    if e.id == ls.ITEM.new then
        list[#list + 1] = { 'Create linkshell...', function () M.startCreate(e); M.openAt('shells'); end, e.bag ~= 0 };
        return;
    end
    local slot = ls.slotFor(e);
    if slot then
        list[#list + 1] = { ('Unequip (Linkshell %d)'):format(slot), act(function () return ls.unequip(slot); end) };
    elseif e.kind >= 1 and e.kind <= 3 then
        list[#list + 1] = { 'Equip as Linkshell 1', act(function () return ls.equip(e, 1); end), e.bag ~= 0 };
        list[#list + 1] = { 'Equip as Linkshell 2', act(function () return ls.equip(e, 2); end), e.bag ~= 0 };
    end
    list[#list + 1] = { 'Linkshells', function () M.openAt(slot or 'shells'); end };
end

return M;
