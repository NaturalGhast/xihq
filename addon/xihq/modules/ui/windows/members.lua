--[[
* XIHQ - Party Members, as FFXIV's: everyone in your party with job, level, HP and MP and where they are;
* right-click one for their menu (tell, trade, promote, kick...). Below: invite someone by name, leave or
* disband the party; an invite waiting for you, with Accept and Decline. The Trusts page lists the trusts you
* know; click one to call it.
--]]

local imgui    = require('imgui');
local theme    = require('modules.ui.theme');
local W        = require('modules.ui.widgets');
local game     = require('modules.ui.game');

local M = { targeting = nil };

local V = { tab = 1, invite = { '' }, search = { '' } };
M.V = V;

local ROW = 54;
M.TRUST_TYPE = 8;   -- the resource's magic type of trusts

local function interact() return require('modules.ui.interact'); end

local function panel(dl, x0, y0, x1, y1)
    local s = theme.s;
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, theme.u32({ 0, 0, 0 }, 0.30), 5 * s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, theme.u32({ 1, 1, 1 }, 0.10), 5 * s, 0, 1 * s);
end

-- Seams for tests.
M.zoneName = function (id)
    local ok, n = pcall(function () return AshitaCore:GetResourceManager():GetString('zones.names', id); end);
    return ok and n or '';
end
M.trustSpells = function ()
    local out = {};
    local ok = pcall(function ()
        local p = AshitaCore:GetMemoryManager():GetPlayer();
        local r = AshitaCore:GetResourceManager();
        for id = 896, 1023 do
            if p:HasSpell(id) then
                local sp = r:GetSpellById(id);
                if sp and (sp.Type or 0) == M.TRUST_TYPE then
                    local n = game.text(sp.Name);
                    if n ~= '' then out[#out + 1] = { id = id, name = n }; end
                end
            end
        end
    end);
    table.sort(out, function (a, b) return a.name < b.name; end);
    return out;
end

---Invites by name (/pcmd add). False when the name is empty.
function M.invite(name)
    name = (name or ''):gsub('^%s+', ''):gsub('%s+$', '');
    if name == '' then return false; end
    game.run('/pcmd add ' .. game.q(name));
    return true;
end

---Calls a trust (/ma "Name" <me>).
function M.callTrust(t) game.run(('/ma %s <me>'):format(game.q(t.name))); end

local function members(dl, x, y, w, h)
    local s = theme.s;
    local list = game.party();
    local leader = interact().leaderId();
    local cur = game.targetIndex();
    imgui.SetCursorScreenPos({ x, y });
    if imgui.BeginChild('##pmlist', { w, h }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local lw = w - 14 * s;
        for n, p in ipairs(list) do
            imgui.SetCursorScreenPos({ lx, ry });
            local _, _, hover = W.hit('##pm' .. n, lw, (ROW - 4) * s);
            if p.index ~= 0 and p.index == cur then
                if not theme.piece(ldl, theme.P.rowSelect, lx, ry, lx + lw, ry + (ROW - 4) * s) then
                    ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + (ROW - 4) * s }, theme.u32(theme.C.select), 4 * s);
                end
            elseif hover then
                ldl:AddRectFilled({ lx, ry }, { lx + lw, ry + (ROW - 4) * s }, theme.u32(theme.C.hover), 4 * s);
            end
            local a = p.here and 1 or 0.5;
            -- job badge
            local bx = lx + 8 * s;
            ldl:AddRectFilled({ bx, ry + 8 * s }, { bx + 40 * s, ry + 28 * s }, theme.u32({ 0.15, 0.14, 0.12 }, 0.9 * a), 4 * s);
            W.textCentre(ldl, bx + 20 * s, ry + 9 * s, game.job(p.job), theme.C.gold, 13, true);
            W.textCentre(ldl, bx + 20 * s, ry + 30 * s, ('Lv%d'):format(p.level), theme.C.dim, 11, 'number');
            -- name, leader mark
            local nx = bx + 52 * s;
            local leads = leader ~= 0 and p.serverId == leader;
            if leads then
                local cx, cy = nx + 6 * s, ry + 15 * s;
                ldl:AddQuadFilled({ cx, cy - 6 * s }, { cx + 6 * s, cy }, { cx, cy + 6 * s }, { cx - 6 * s, cy }, theme.u32(theme.C.gold));
                nx = nx + 16 * s;
            end
            W.text(ldl, nx, ry + 6 * s, p.name, { theme.C.text[1], theme.C.text[2], theme.C.text[3], a }, 16, true);
            if p.slot == 0 then W.text(ldl, nx + W.measure(p.name, 16, true) + 8 * s, ry + 9 * s, '(you)', theme.C.dim, 12); end
            -- where
            local where = p.here and '' or M.zoneName(p.zone or 0);
            if where ~= '' then W.textRight(ldl, lx + lw - 10 * s, ry + 8 * s, where, theme.C.dim, 12); end
            -- HP / MP
            local gx = bx + 52 * s;
            local gw = lw - (gx - lx) - 14 * s;
            local half = (gw - 10 * s) * 0.6;
            theme.gauge(ldl, gx, ry + 30 * s, gx + half, ry + 37 * s, p.hpp / 100, p.hpp <= 25 and theme.C.bad or theme.C.hp);
            theme.gauge(ldl, gx + half + 10 * s, ry + 30 * s, gx + gw, ry + 37 * s, p.mpp / 100, theme.C.mp);
            W.text(ldl, gx, ry + 38 * s, ('HP %d'):format(p.hp), theme.C.dim, 11, 'number');
            W.text(ldl, gx + half + 10 * s, ry + 38 * s, ('MP %d'):format(p.mp), theme.C.dim, 11, 'number');
            if imgui.IsItemClicked(0) and p.index ~= 0 and M.targeting then M.targeting.set(p.index); end
            if imgui.IsItemClicked(1) then interact().menu(p.index, p); end
            ry = ry + ROW * s;
        end
        if #list <= 1 and not require('modules.ui.pinvite').pending then
            W.text(ldl, lx + 8 * s, ry + 4 * s, 'You are not in a party. Invite someone below, or call a trust.', theme.C.dim, 14);
            ry = ry + 26 * s;
        end
        W.reach(lx, ry);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
    return #list;
end

---An invite waiting for you (modules/ui/pinvite): what it says, Accept and Decline. Its height (0: none).
local function invited(dl, x, y, w)
    local pinvite = require('modules.ui.pinvite');
    if not pinvite.pending then return 0; end
    local s = theme.s;
    local h = 44 * s;
    panel(dl, x, y, x + w, y + h);
    local bw = 96 * s;
    W.text(dl, x + 12 * s, y + 12 * s, pinvite.text(), theme.C.title, 15);
    imgui.SetCursorScreenPos({ x + w - 2 * bw - 18 * s, y + 8 * s });
    if W.button('##pminvacc', 'Accept', bw, 28 * s) then pinvite.accept(); end
    imgui.SetCursorScreenPos({ x + w - bw - 8 * s, y + 8 * s });
    if W.button('##pminvdec', 'Decline', bw, 28 * s) then pinvite.decline(); end
    return h + 8 * s;
end
M.invited = invited;

local function partyPage(dl, x, y, w, h)
    local s = theme.s;
    local footer = 84 * s;
    local top = invited(dl, x, y, w);
    y, h = y + top, h - top;
    panel(dl, x, y, x + w, y + h - footer);
    local count = members(dl, x + 6 * s, y + 6 * s, w - 12 * s, h - footer - 12 * s);
    -- invite
    local fy = y + h - footer + 12 * s;
    W.label(dl, x, fy + 5 * s, 'INVITE', 13);
    imgui.SetCursorScreenPos({ x + 64 * s, fy });
    imgui.PushItemWidth(w - 64 * s - 130 * s);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    local entered = imgui.InputTextWithHint('##pminv', 'A name', V.invite, 32, ImGuiInputTextFlags_EnterReturnsTrue or 0);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    imgui.SetCursorScreenPos({ x + w - 120 * s, fy - 2 * s });
    if W.button('##pminvb', 'Invite', 120 * s, 28 * s) or entered then
        if M.invite(V.invite[1]) then V.invite[1] = ''; end
    end
    -- leave / disband / trusts
    local by = fy + 38 * s;
    local bw = (w - 20 * s) / 3;
    local lead = interact().isLeader();
    local people, trusts = 0, 0;
    for _, p in ipairs(game.party()) do
        if p.slot ~= 0 then
            if p.index ~= 0 and interact().kind(p.index) == 'trust' then trusts = trusts + 1; else people = people + 1; end
        end
    end
    -- each greyed out, with why, when it can't be done
    local alone = count <= 1;
    local why = {
        leave = alone and 'You are not in a party.' or nil,
        disband = alone and 'You are not in a party.' or (not lead and 'Only the leader can disband.' or nil),
        trusts = trusts == 0 and 'No trusts called.' or nil,
    };
    M.why = why;
    local function button(id, label, bx, off, cmd)
        imgui.SetCursorScreenPos({ bx, by });
        if W.button(id, label, bw, 28 * s, off ~= nil) then game.run(cmd); end
        if off and imgui.IsItemHovered() then W.tip({ { off, theme.C.dim, 12 } }); end
    end
    button('##pmleave', 'Leave party', x, why.leave, '/pcmd leave');
    button('##pmbreak', 'Disband', x + bw + 10 * s, why.disband, '/pcmd breakup');
    button('##pmtrusts', 'Dismiss trusts', x + 2 * (bw + 10 * s), why.trusts, '/refa all');
end

M.partyPage = partyPage;   -- (windows/social's Party Members tab)

local function trustPage(dl, x, y, w, h)
    local s = theme.s;
    imgui.SetCursorScreenPos({ x, y });
    imgui.PushItemWidth(w);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.InputTextWithHint('##pmtsearch', 'Search trusts', V.search, 32);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    local ly = y + 36 * s;
    panel(dl, x, ly, x + w, y + h);
    local q = (V.search[1] or ''):lower();
    local list = {};
    for _, t in ipairs(M.trustSpells()) do
        if q == '' or t.name:lower():find(q, 1, true) then list[#list + 1] = t; end
    end
    imgui.SetCursorScreenPos({ x + 6 * s, ly + 6 * s });
    if imgui.BeginChild('##pmtlist', { w - 12 * s, y + h - ly - 12 * s }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground) then
        local ldl = imgui.GetWindowDrawList();
        local lx, ry = imgui.GetCursorScreenPos();
        local cols = 2;
        local cw = (w - 30 * s) / cols;
        local rh = 30 * s;
        for n, t in ipairs(list) do
            local cx = lx + ((n - 1) % cols) * cw;
            local cy = ry + math.floor((n - 1) / cols) * rh;
            imgui.SetCursorScreenPos({ cx, cy });
            local _, _, hover = W.hit('##pmt' .. n, cw - 6 * s, rh - 2 * s);
            if hover then ldl:AddRectFilled({ cx, cy }, { cx + cw - 6 * s, cy + rh - 2 * s }, theme.u32(theme.C.hover), 4 * s); end
            W.text(ldl, cx + 10 * s, cy + 6 * s, t.name, hover and theme.C.title or theme.C.text, 14);
            if hover then W.tip({ { t.name, theme.C.title, 14, true }, { 'Click: call this trust.', theme.C.dim, 12 } }); end
            if imgui.IsItemClicked(0) then M.callTrust(t); end
        end
        local endY = ry + math.ceil(#list / cols) * rh;
        if #list == 0 then
            W.text(ldl, lx + 4 * s, ry, q ~= '' and 'Nothing matches.' or 'You know no trusts yet.', theme.C.dim, 14);
            endY = ry + 24 * s;
        end
        W.reach(lx, endY);
        imgui.Dummy({ 1, 1 });
    end
    imgui.EndChild();
end

local function draw(win)
    local s = win.s;
    local dl = imgui.GetWindowDrawList();
    imgui.SetCursorScreenPos({ win.x, win.y + 2 * s });
    V.tab = W.tabs('##pmtabs', { 'Party', 'Trusts' }, V.tab, win.w);
    local x, y = win.x, win.y + 42 * s;
    local h = win.y + win.h - y - 4 * s;
    if V.tab == 2 then trustPage(dl, x, y, win.w, h); else partyPage(dl, x, y, win.w, h); end
    W.reach(x, win.y + win.h - 4 * s);
    imgui.Dummy({ 1, 1 });
end

M.def = { id = 'members', title = 'Party Members', w = 560, h = 560, x = 0.30, y = 0.18, draw = draw };

return M;
