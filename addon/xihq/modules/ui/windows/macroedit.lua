--[[
* XIHQ - a macro's editor, in a window of its own (opened from Actions & Traits > Macros): its name, its
* folder, the job it belongs to (any, or one: your support job's macros can follow your support job on the
* hotbars), its tooltip, its rules (the MP / TP it needs, a cooldown, waiting on its actions' recasts: a
* hotbar or Actions won't run it before), what it does in a skillchain (so the hotbars light it up when it
* would close one or burst one), and its commands, one a line (XIHQ's own lines: modules/ui/macrolang; ? lists
* them, the problems show under the box by line, Preview what a press would send now). Changes save by
* themselves as you type (keep, below; the foot says Saved); Run sends it, Delete removes it. Drag the
* macro's icon onto a hotbar; click it to choose a picture of your own (modules/ui/windows/iconpick).
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local wm    = require('modules.ui.wm');

local M = { id = nil, name = { '' }, text = { '' }, tip = { '' }, mp = { '' }, tp = { '' }, cd = { '' }, rg = { '' }, preview = false };

local function shown(v) v = tonumber(v); return (v and v > 0) and tostring(v) or ''; end
local function amount(buf) local v = tonumber(buf[1]); return (v and v > 0) and v or nil; end

local HELP = 'One command a line. /wait 2 pauses for 2 seconds. Hover ? for the rest.';

-- The cheat sheet (the ? by Commands).
M.CHEAT = {
    { 'Macro lines', 'title' },
    { '/wait 2  ·  <wait 2> at a line\'s end' },
    { '/call Pact <bp.rage.1>   run another macro ($1, $2... in it)' },
    { '/slot 3 5  ·  /slot pet 4   press a hotbar slot' },
    { '/if pet=Ifrit and mp>=100 ... /elif ... /else ... /end' },
    { '/first <ready.3> | <ready.1> | Sic   the first that is ready' },
    { '/gear "BP Delay"  ·  /gear before   a gear set' },
    { '/stop   end here' },
    { 'Conditions', 'title' },
    { 'pet  pet=Ifrit,Ramuh  head=  frame=  job=SMN  sub=WHM  level>=75' },
    { 'buff=Astral Flow  mp mpp tp hp hpp pethpp pettp distance >= < = ...' },
    { 'ready=Apogee  charges>=2  maneuvers>=3  maneuvers.Fire<1' },
    { 'target=enemy|player|npc|pet|me|none  skillchain  skillchain=Fusion' },
    { 'burst=Fire  day=Firesday  weather=Fire  $1 is physical|magical|ward|heal|astral' },
    { 'not ...  ... and ...  ... or ...' },
    { 'Placeholders', 'title' },
    { '<bp.rage.N> <bp.ward.N> <bp.rage.last> <bp.astral> <ready.N> <pet>' },
    { '<spirit.day> <spirit.weather>  $1..$9 $*' },
    { '{Carbuncle: Poison Nails | Ifrit: Punch | *: Assault}  (empty: line skipped)' },
    { 'Tooltip', 'title' },
    { '[red]words[/]  [#ff8800]words[/]  [fire]words[/]  [br] new line' },
};

-- Problems with the text, kept until it changes: { text, list }.
local checked = { text = nil, list = {} };
local function problems(text)
    if checked.text ~= text or checked.id ~= M.id then
        local ok, list = pcall(require('modules.ui.macrolang').check, text, M.id);
        checked = { text = text, id = M.id, list = ok and list or {} };
    end
    return checked.list;
end

-- A rename done (the name box left): the other macros' /call lines follow it.
M.nameWas = nil;
local function renamed()
    local now = M.name[1] or '';
    if M.id and M.nameWas and now ~= M.nameWas then
        local n = game.renameMacroCalls(M.nameWas, now, M.id);
        if n > 0 then game.say(('%d %s now call %s.'):format(n, n == 1 and 'line' or 'lines', now)); end
    end
    M.nameWas = now;
end
M.renamed = renamed;

-- A problem's line clicked: the box takes the keyboard (M.focus) and its cursor goes to the line's start
-- (M.gotoPos, a byte offset, set by the box's callback the next frames it runs).
function M.lineStart(text, n)
    local pos = 0;
    for _ = 2, n do
        local e = text:find(string.char(10), pos + 1, true);
        if not e then break; end
        pos = e;
    end
    return pos;
end
function M.goLine(n)
    M.gotoPos, M.gotoFrames, M.focus, M.gotoWait = M.lineStart(M.text[1] or '', n), 2, true, 0;
end
function M.textCallback(data)
    if M.gotoPos then
        local pos = M.gotoPos;
        pcall(function () data.CursorPos = pos; data.SelectionStart = pos; data.SelectionEnd = pos; end);
        M.gotoFrames = (M.gotoFrames or 1) - 1;
        if M.gotoFrames <= 0 then M.gotoPos = nil; end
    end
    return 0;
end

---Opens the editor on macro id.
function M.edit(id)
    local m = game.macro(id);
    if not m then return; end
    if M.id ~= id then renamed(); M.flush(); end
    M.id = id;
    M.name[1], M.text[1] = m.name or '', m.text or '';
    M.nameWas = M.name[1];
    M.tip[1] = type(rawget(m, 'tip')) == 'string' and m.tip or '';
    M.mp[1], M.tp[1], M.cd[1] = shown(rawget(m, 'mp')), shown(rawget(m, 'tp')), shown(rawget(m, 'cooldown'));
    M.rg[1] = shown(rawget(m, 'range'));
    wm.open('macroedit');
end

-- Saving: what is typed goes into the macro at once (the hotbar's tooltip follows), and the file is written by
-- itself: SAVE_AFTER seconds after the typing stops (SAVE_MAX at most while it goes on), and at once when a box
-- is left, the window closes, another macro is opened, a zone change starts, a character switch or an unload.
-- There is no Save step; the foot says Saved (or Saving...). M.dirty: when the first unwritten change came;
-- M.lastEdit: the last one.
M.SAVE_AFTER, M.SAVE_MAX = 1, 5;
M.clock = os.clock;
M.dirty, M.lastEdit = nil, nil;

local function write()
    M.dirty, M.lastEdit = nil, nil;
    if game.saved then game.saved(); end
end

---Writes what is still unwritten now (closing, switching, zoning, unloading).
function M.flush() if M.dirty then write(); end end

---Each frame: writes once the typing has paused, or at once while zoning.
function M.tick(zoningNow)
    if not M.dirty then return; end
    local t = M.clock();
    if zoningNow or t - (M.lastEdit or t) >= M.SAVE_AFTER or t - M.dirty >= M.SAVE_MAX then write(); end
end

---A box's text: up to its first NUL (Ashita can give a buffer back at its full size, NUL-padded).
function M.boxText(s)
    if type(s) ~= 'string' then return ''; end
    return (s:match('^[^%z]*'));
end

local function sig(m)
    return table.concat({ tostring(m.name), tostring(m.text), tostring(m.tip), tostring(m.mp), tostring(m.tp),
        tostring(m.cooldown), tostring(m.range) }, '\1');
end

-- The boxes into the macro. now: written at once; else, if anything changed, written once the typing pauses
-- (a frame that says edited but changed nothing leaves nothing to write).
local function keep(now)
    local m = M.id and game.macro(M.id);
    if not m then return; end
    local was = sig(m);
    m.name, m.text = M.boxText(M.name[1]), M.boxText(M.text[1]);
    local tip = M.boxText(M.tip[1]);
    m.tip = tip ~= '' and tip or nil;
    m.mp, m.tp, m.cooldown, m.range = amount(M.mp), amount(M.tp), amount(M.cd), amount(M.rg);
    if now then write(); return; end
    if sig(m) == was then return; end
    local t = M.clock();
    M.dirty, M.lastEdit = M.dirty or t, t;
end

---Another character's settings came (a login or logout): what was typed was written with the last
---character's, and the editor closes, so its boxes never go into this character's macro of the same number.
function M.reset()
    M.flush();
    M.id, M.nameWas, M.preview, M.gotoPos, M.focus = nil, nil, false, nil, nil;
    for _, b in ipairs({ M.name, M.text, M.tip, M.mp, M.tp, M.cd, M.rg }) do b[1] = ''; end
    M.dirty, M.lastEdit = nil, nil;
    if wm.isOpen('macroedit') then wm.close('macroedit'); end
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

    -- the macro's icon: click for your own picture (the icon picker), drag it onto a hotbar
    local isz = 48 * s;
    imgui.SetCursorScreenPos({ x0, y0 });
    local _, _, hover = W.hit('##meicon', isz, isz);
    theme.slot(dl, x0, y0, x0 + isz, y0 + isz, nil, hover);
    W.actionGlyph(dl, x0, y0, x0 + isz, y0 + isz, a);
    W.dragSource(a);
    local icons = require('modules.ui.icons');
    if hover and not W.drag then
        W.tip({ { 'Click: choose an icon  ·  Drag: onto a hotbar', theme.C.dim, 13 } });
        if imgui.IsMouseClicked(1) and icons.path(a) then
            W.openMenu(a.name, { { 'Set icon...', function () require('modules.ui.windows.iconpick').pick(a); end },
                { 'Reset icon', function () icons.reset(a); end } });
        end
    end
    if imgui.IsItemDeactivated() and hover and not W.drag and not W.lastDropped then
        require('modules.ui.windows.iconpick').pick(a);
    end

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
    if not imgui.IsItemActive() and M.nameWas ~= M.name[1] then renamed(); end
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
        W.tip({ { 'The job this macro belongs to', theme.C.title, 13 } });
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
    number('##merange', 'Range', M.rg, x0 + 266 * s, 70 * s, 'any');
    imgui.SetCursorScreenPos({ x0 + 346 * s, ty + 19 * s });
    local follow = rawget(m, 'follow') == true;
    local nowF = W.toggle('##mefollow', "Wait on its actions' recasts", follow);
    if nowF ~= follow then m.follow = nowF or nil; if game.saved then game.saved(); end end

    -- what it does in a skillchain
    ty = ty + 56 * s;
    W.text(dl, x0, ty + 5 * s, 'In a skillchain', theme.C.text, 14);
    imgui.SetCursorScreenPos({ x0 + 130 * s, ty });
    local scName = require('modules.ui.skillchain').ruleName(rawget(m, 'sc'));
    if W.button('##mesc', scName, 230 * s, 26 * s) then scMenu(m); end
    if imgui.IsItemHovered() and not W.drag then
        W.tip({ { 'In a skillchain', theme.C.title, 13 },
            { 'Lights it up on the hotbars for skillchains and bursts.', theme.C.dim, 12 } });
    end

    -- the commands, filling the rest
    ty = ty + 38 * s;
    W.label(dl, x0, ty, 'Commands', 14);
    -- ? : the cheat sheet
    local qx = x0 + W.measure('Commands', 14) + 10 * s;
    imgui.SetCursorScreenPos({ qx, ty - 2 * s });
    W.button('##mehelp', '?', 22 * s, 20 * s);
    if imgui.IsItemHovered() and not W.drag then
        local lines = {};
        for _, c in ipairs(M.CHEAT) do
            lines[#lines + 1] = c[2] == 'title' and { c[1], theme.C.title, 13 } or { c[1], theme.C.text, 12 };
        end
        W.tip(lines);
    end
    local footH = 40 * s;
    local help = W.wrap(HELP, w, 13);
    local helpH = #help * 17 * s + 6 * s;
    -- below the box: its problems, by line; or (Preview) what a press would send now
    local rowH = 17 * s;
    local list = problems(M.text[1] or '');
    local rows = {};
    if M.preview then
        local ml = require('modules.ui.macrolang');
        local okP, p = pcall(ml.preview, M.text[1] or '', a.name, M.id);
        rows[#rows + 1] = { 'Preview: what a press sends now (nothing is sent)', theme.C.title };
        if okP and p then
            for _, r in ipairs(p.rows) do
                rows[#rows + 1] = { ('%5.1f  %s%s'):format(r.t, r.cmd, r.note and ('   (' .. r.note .. ')') or ''), theme.C.text };
            end
            if #p.rows == 0 and not p.why then rows[#rows + 1] = { 'Nothing.', theme.C.dim }; end
            if p.why then rows[#rows + 1] = { 'Stops: ' .. p.why, theme.C.bad }; end
        else
            rows[#rows + 1] = { tostring(p), theme.C.bad };
        end
    else
        for _, e in ipairs(list) do
            if not e.warn then rows[#rows + 1] = { "Won't run until the red lines are fixed.", theme.C.bad }; break; end
        end
        for _, e in ipairs(list) do
            rows[#rows + 1] = { ('Line %d: %s'):format(e.n, e.msg), e.warn and theme.C.orange or theme.C.bad, n = e.n };
        end
    end
    local shownRows = math.min(#rows, 9);
    local listH = shownRows > 0 and (shownRows * rowH + 6 * s) or 0;
    local boxY = ty + 20 * s;
    local boxH = math.max(60 * s, win.h - (boxY - y0) - helpH - listH - footH);
    imgui.SetCursorScreenPos({ x0, boxY });
    if M.focus then imgui.SetKeyboardFocusHere(0); M.focus = nil; end
    -- Plain, as the Name box: with a callback, Ashita's binding doesn't give the typing back to M.text (the lines
    -- were never kept, and the box said edited every frame). The callback only for the frames a problem's line
    -- is gone to (the cursor put there), with the text kept as it was.
    if M.gotoPos then
        local before = M.text[1];
        if not pcall(imgui.InputTextMultiline, '##metext', M.text, 4096, { w, boxH }, ImGuiInputTextFlags_CallbackAlways, M.textCallback) then
            imgui.InputTextMultiline('##metext', M.text, 4096, { w, boxH });
        end
        M.text[1] = before;
        -- (the box never took the keyboard, so its callback never ran: given up, the box plain again)
        M.gotoWait = (M.gotoWait or 0) + 1;
        if M.gotoWait > 8 then M.gotoPos = nil; end
    else
        imgui.InputTextMultiline('##metext', M.text, 4096, { w, boxH });
        M.text[1] = M.boxText(M.text[1]);
    end
    if imgui.IsItemEdited() or M.text[1] ~= (m.text or '') then keep(false); end
    if imgui.IsItemDeactivatedAfterEdit() then keep(true); end
    imgui.PopStyleColor(1);
    local ly = boxY + boxH + 4 * s;
    for i = 1, shownRows do
        local r = rows[i];
        local text = (i == shownRows and #rows > shownRows) and ('... and %d more'):format(#rows - shownRows + 1) or r[1];
        W.text(dl, x0, ly + (i - 1) * rowH, text, r[2], 13);
        -- a problem: a click goes to its line
        if r.n and not (i == shownRows and #rows > shownRows) then
            imgui.SetCursorScreenPos({ x0, ly + (i - 1) * rowH });
            imgui.InvisibleButton('##meprob' .. i, { w, rowH });
            W.navLast('##meprob' .. i);
            if imgui.IsItemHovered() then pcall(imgui.SetMouseCursor, ImGuiMouseCursor_Hand); end
            if imgui.IsItemClicked(0) then M.goLine(r.n); end
        end
    end
    for i, line in ipairs(help) do W.text(dl, x0, ly + listH + (i - 1) * 17 * s, line, theme.C.dim, 13); end

    -- the foot: Run, Delete, Close
    local fy = y0 + win.h - footH + 8 * s;
    theme.rule(dl, x0, x0 + w, fy - 6 * s);
    imgui.SetCursorScreenPos({ x0, fy });
    if W.button('##merun', 'Run', 100 * s) then keep(true); game.runMacroId(M.id); end
    imgui.SameLine(0, 8 * s);
    if W.button('##meprev', M.preview and 'Problems' or 'Preview', 100 * s) then M.preview = not M.preview; end
    if imgui.IsItemHovered() and not W.drag then
        W.tip({ { M.preview and 'Show its problems' or 'What a press sends now', theme.C.dim, 13 } });
    end
    imgui.SameLine(0, 8 * s);
    if W.button('##medel', 'Delete', 100 * s) then
        W.openMenu(('Delete "%s"?'):format(a.name), {
            { 'Delete it', function () game.deleteMacro(M.id); M.id = nil; wm.close('macroedit'); if game.saved then game.saved(); end end },
            { 'Keep it', function () end },
        });
    end
    -- saved by itself: a quiet word beside Close (nothing to press)
    local note = M.dirty and 'Saving' or 'Saved';
    local nw = W.measure(note, 13);
    local nx, ny = x0 + w - 110 * s - nw, fy + 5 * s;
    W.text(dl, nx, ny, note, theme.C.dim, 13);
    local mx, my = imgui.GetMousePos();
    if not W.drag and type(mx) == 'number' and mx >= nx and mx <= nx + nw and my >= ny and my <= ny + 17 * s then
        W.tip({ { 'Changes save by themselves as you type.', theme.C.dim, 13 } });
    end
    imgui.SetCursorScreenPos({ x0 + w - 100 * s, fy });
    if W.button('##meclose', 'Close', 100 * s) then keep(true); wm.close('macroedit'); end
end

M.def = { id = 'macroedit', title = 'Macro', w = 520, h = 620, x = 0.56, y = 0.14, resizable = true,
    minW = 480, minH = 500, draw = draw, onClose = function () M.flush(); end,
    subtitle = function () local m = M.id and game.macro(M.id); return m and m.name ~= '' and m.name or nil; end };

return M;
