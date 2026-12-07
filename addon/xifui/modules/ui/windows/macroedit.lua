--[[
* xifui - a macro's editor, in a window of its own (opened from Actions & Traits > Macros): its name, its
* folder, the job it belongs to (any, or one: your support job's macros can follow your support job on the
* hotbars), its tooltip, its rules (the MP / TP it needs, a cooldown, waiting on its actions' recasts: a
* hotbar or Actions won't run it before), what it does in a skillchain (so the hotbars light it up when it
* would close one or burst one), and its commands, one a line. Changes are kept as you type; Run sends it, Delete removes it. Drag the
* macro's icon onto a hotbar.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local wm    = require('modules.ui.wm');

local M = { id = nil, name = { '' }, text = { '' }, tip = { '' }, mp = { '' }, tp = { '' }, cd = { '' } };

local function shown(v) v = tonumber(v); return (v and v > 0) and tostring(v) or ''; end
local function amount(buf) local v = tonumber(buf[1]); return (v and v > 0) and v or nil; end

local HELP = 'One command a line, sent in turn: /ma "Cure" <t>, /ja "Provoke" <t>, /p Pulling! '
    .. 'A line /wait 2 (or <wait 2> at the end of a line) holds the rest for 2 seconds.';

---Opens the editor on macro id.
function M.edit(id)
    local m = game.macro(id);
    if not m then return; end
    M.id = id;
    M.name[1], M.text[1] = m.name or '', m.text or '';
    M.tip[1] = type(rawget(m, 'tip')) == 'string' and m.tip or '';
    M.mp[1], M.tp[1], M.cd[1] = shown(rawget(m, 'mp')), shown(rawget(m, 'tp')), shown(rawget(m, 'cooldown'));
    wm.open('macroedit');
end

-- What is typed goes into the macro at once (the hotbar's tooltip follows); the file is written when a box
-- is left.
local function keep(write)
    local m = M.id and game.macro(M.id);
    if not m then return; end
    m.name, m.text = M.name[1] or '', M.text[1] or '';
    m.tip = (M.tip[1] or '') ~= '' and M.tip[1] or nil;
    m.mp, m.tp, m.cooldown = amount(M.mp), amount(M.tp), amount(M.cd);
    if write and game.saved then game.saved(); end
end

local function folderMenu(m)
    local items = {};
    for _, f in ipairs(game.macroFolders()) do
        local cur = (m.folder or game.NO_FOLDER) == f;
        items[#items + 1] = { (cur and '> ' or '') .. f, function ()
            m.folder = f ~= game.NO_FOLDER and f or nil;
            if game.saved then game.saved(); end
        end };
    end
    W.openMenu('Move to folder', items);
end

---The name shown for a macro's job ('Any job', 'NIN').
function M.jobName(m)
    local j = game.macroJob(m);
    return j and game.job(j) or 'Any job';
end

local function scMenu(m)
    local sc = require('modules.ui.skillchain');
    local function set(v) return function () m.sc = v; if game.saved then game.saved(); end end end
    local items = { { 'Off', set(nil) }, { "From its lines (its first /ws or /ma)", set('lines') } };
    for _, p in ipairs(sc.PROPS) do items[#items + 1] = { 'As a weapon skill: ' .. p, set('p:' .. p) }; end
    for i = 0, 7 do
        local e = sc.ELEMENT_NAMES[i];
        items[#items + 1] = { 'Bursts as a ' .. e .. ' spell', set('e:' .. e) };
    end
    W.openMenu('In a skillchain', items);
end

local function jobMenu(m)
    local function set(j)
        return function () m.job = j; if game.saved then game.saved(); end end
    end
    local items = { { 'Any job', set(nil) } };
    local me = game.me();
    if me and (me.job or 0) > 0 then
        items[#items + 1] = { ('Your main job (%s)'):format(game.job(me.job)), set(me.job) };
        if (me.sub or 0) > 0 then items[#items + 1] = { ('Your support job (%s)'):format(game.job(me.sub)), set(me.sub) }; end
    end
    for j, name in ipairs(game.JOBS) do
        items[#items + 1] = { (game.macroJob(m) == j and '> ' or '') .. name, set(j) };
    end
    W.openMenu('Belongs to', items);
end

local function draw(win)
    local s = win.s;
    local m = M.id and game.macro(M.id);
    if not m then
        W.empty(imgui.GetWindowDrawList(), win.x + win.w / 2, win.y + win.h * 0.4, 'This macro was deleted.');
        return;
    end
    local x0, y0, w = win.x, win.y, win.w;
    local dl = imgui.GetWindowDrawList();
    local a = { kind = 'macro', id = M.id, name = (M.name[1] ~= '' and M.name[1]) or ('Macro ' .. M.id) };

    -- the macro's icon: drag it onto a hotbar
    local isz = 48 * s;
    imgui.SetCursorScreenPos({ x0, y0 });
    local _, _, hover = W.hit('##meicon', isz, isz);
    theme.slot(dl, x0, y0, x0 + isz, y0 + isz, nil, hover);
    W.actionGlyph(dl, x0, y0, x0 + isz, y0 + isz, a);
    W.dragSource(a);
    if hover and not W.drag then W.tip({ { 'Drag onto a hotbar', theme.C.dim, 13 } }); end

    -- name and folder beside it
    local fx = x0 + isz + 12 * s;
    local fw = w - isz - 12 * s;
    W.label(dl, fx, y0 - 2 * s, 'Name', 14);
    imgui.SetCursorScreenPos({ fx, y0 + 18 * s });
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.PushItemWidth(fw * 0.46);
    imgui.InputTextWithHint('##mename', 'Macro ' .. M.id, M.name, 32);
    if imgui.IsItemEdited() then keep(false); end
    if imgui.IsItemDeactivatedAfterEdit() then keep(true); end
    imgui.PopItemWidth();
    local bx = fx + fw * 0.46 + 10 * s;
    local jx = fx + fw * 0.76 + 10 * s;
    W.label(dl, bx, y0 - 2 * s, 'Folder', 14);
    imgui.SetCursorScreenPos({ bx, y0 + 18 * s });
    if W.button('##mefolder', m.folder or game.NO_FOLDER, jx - bx - 10 * s, 26 * s) then folderMenu(m); end
    W.label(dl, jx, y0 - 2 * s, 'Job', 14);
    imgui.SetCursorScreenPos({ jx, y0 + 18 * s });
    if W.button('##mejob', M.jobName(m), fx + fw - jx, 26 * s) then jobMenu(m); end
    local jy = imgui.IsItemHovered() and not W.drag;
    if jy then
        W.tip({ { 'The job this macro belongs to', theme.C.title, 13 },
            { "Any job: it stays where you put it on your main job's hotbars. A job: with the hotbars' 'Support job actions follow the support job' on, it goes along with that job when it is your support job.", theme.C.dim, 12 } });
    end

    -- its tooltip
    local ty = y0 + isz + 12 * s;
    W.label(dl, x0, ty, 'Tooltip', 14);
    imgui.SetCursorScreenPos({ x0, ty + 18 * s });
    imgui.PushItemWidth(w);
    imgui.InputTextWithHint('##metip', 'What it does, for its tooltip', M.tip, 256);
    if imgui.IsItemEdited() then keep(false); end
    if imgui.IsItemDeactivatedAfterEdit() then keep(true); end
    imgui.PopItemWidth();

    -- its rules: a hotbar or Actions won't run it with less MP / TP, or before it is ready
    ty = ty + 54 * s;
    local function number(id, label, buf, x, bw, hint)
        W.label(dl, x, ty, label, 14);
        imgui.SetCursorScreenPos({ x, ty + 18 * s });
        imgui.PushItemWidth(bw);
        imgui.InputTextWithHint(id, hint, buf, 8, ImGuiInputTextFlags_CharsDecimal or 0);
        if imgui.IsItemEdited() then keep(false); end
        if imgui.IsItemDeactivatedAfterEdit() then keep(true); end
        imgui.PopItemWidth();
    end
    number('##memp', 'MP', M.mp, x0, 70 * s, 'none');
    number('##metp', 'TP', M.tp, x0 + 80 * s, 70 * s, 'none');
    number('##mecd', 'Cooldown (s)', M.cd, x0 + 160 * s, 96 * s, 'none');
    imgui.SetCursorScreenPos({ x0 + 270 * s, ty + 19 * s });
    local follow = rawget(m, 'follow') == true;
    local nowF = W.toggle('##mefollow', "Wait on its actions' recasts", follow);
    if nowF ~= follow then m.follow = nowF or nil; if game.saved then game.saved(); end end
    if imgui.IsItemHovered() and not W.drag then
        W.tip({ { "Wait on its actions' recasts", theme.C.title, 13 },
            { 'It is not run while a spell or ability its lines use (/ma, /ja, /pet, /ws) is still recasting, and the hotbar counts that down.', theme.C.dim, 12 } });
    end

    -- what it does in a skillchain
    ty = ty + 56 * s;
    W.text(dl, x0, ty + 5 * s, 'In a skillchain', theme.C.text, 14);
    imgui.SetCursorScreenPos({ x0 + 130 * s, ty });
    local scName = require('modules.ui.skillchain').ruleName(rawget(m, 'sc'));
    if W.button('##mesc', scName, 230 * s, 26 * s) then scMenu(m); end
    if imgui.IsItemHovered() and not W.drag then
        W.tip({ { 'In a skillchain', theme.C.title, 13 },
            { "The hotbars light this macro up when it would close your target's skillchain (and say what it makes) or burst one. From its lines: as its first weapon skill or spell.", theme.C.dim, 12 } });
    end

    -- the commands, filling the rest
    ty = ty + 38 * s;
    W.label(dl, x0, ty, 'Commands', 14);
    local footH = 40 * s;
    local help = W.wrap(HELP, w, 13);
    local helpH = #help * 17 * s + 6 * s;
    local boxY = ty + 20 * s;
    local boxH = math.max(60 * s, win.h - (boxY - y0) - helpH - footH);
    imgui.SetCursorScreenPos({ x0, boxY });
    imgui.InputTextMultiline('##metext', M.text, 4096, { w, boxH });
    if imgui.IsItemEdited() then keep(false); end
    if imgui.IsItemDeactivatedAfterEdit() then keep(true); end
    imgui.PopStyleColor(1);
    for i, line in ipairs(help) do W.text(dl, x0, boxY + boxH + 4 * s + (i - 1) * 17 * s, line, theme.C.dim, 13); end

    -- the foot: Run, Delete, Close
    local fy = y0 + win.h - footH + 8 * s;
    theme.rule(dl, x0, x0 + w, fy - 6 * s);
    imgui.SetCursorScreenPos({ x0, fy });
    if W.button('##merun', 'Run', 100 * s) then keep(true); game.runMacro(m.text); end
    imgui.SameLine(0, 8 * s);
    if W.button('##medel', 'Delete', 100 * s) then
        W.openMenu(('Delete "%s"?'):format(a.name), {
            { 'Delete it', function () game.deleteMacro(M.id); M.id = nil; wm.close('macroedit'); if game.saved then game.saved(); end end },
            { 'Keep it', function () end },
        });
    end
    imgui.SetCursorScreenPos({ x0 + w - 100 * s, fy });
    if W.button('##meclose', 'Close', 100 * s) then keep(true); wm.close('macroedit'); end
end

M.def = { id = 'macroedit', title = 'Macro', w = 520, h = 620, x = 0.56, y = 0.14, resizable = true,
    minW = 480, minH = 500, draw = draw,
    subtitle = function () local m = M.id and game.macro(M.id); return m and m.name ~= '' and m.name or nil; end };

return M;
