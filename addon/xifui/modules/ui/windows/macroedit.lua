--[[
* xifui - a macro's editor, in a window of its own (opened from Actions & Traits > Macros): its name, its
* folder, and its commands, one a line. Changes are kept as you type; Run sends it, Delete removes it. Drag the
* macro's icon onto a hotbar.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local wm    = require('modules.ui.wm');

local M = { id = nil, name = { '' }, text = { '' } };

local HELP = 'One command a line, sent in turn: /ma "Cure" <t>, /ja "Provoke" <t>, /p Pulling! '
    .. 'A line /wait 2 (or <wait 2> at the end of a line) holds the rest for 2 seconds.';

---Opens the editor on macro id.
function M.edit(id)
    local m = game.macro(id);
    if not m then return; end
    M.id = id;
    M.name[1], M.text[1] = m.name or '', m.text or '';
    wm.open('macroedit');
end

-- What is typed goes into the macro at once (the hotbar's tooltip follows); the file is written when a box
-- is left.
local function keep(write)
    local m = M.id and game.macro(M.id);
    if not m then return; end
    m.name, m.text = M.name[1] or '', M.text[1] or '';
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
    imgui.PushItemWidth(fw * 0.58);
    imgui.InputTextWithHint('##mename', 'Macro ' .. M.id, M.name, 32);
    if imgui.IsItemEdited() then keep(false); end
    if imgui.IsItemDeactivatedAfterEdit() then keep(true); end
    imgui.PopItemWidth();
    local bx = fx + fw * 0.58 + 10 * s;
    W.label(dl, bx, y0 - 2 * s, 'Folder', 14);
    imgui.SetCursorScreenPos({ bx, y0 + 18 * s });
    if W.button('##mefolder', m.folder or game.NO_FOLDER, fw - (bx - fx), 26 * s) then folderMenu(m); end

    -- the commands, filling the rest
    local ty = y0 + isz + 14 * s;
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

M.def = { id = 'macroedit', title = 'Macro', w = 500, h = 460, x = 0.56, y = 0.18, resizable = true,
    minW = 380, minH = 340, draw = draw,
    subtitle = function () local m = M.id and game.macro(M.id); return m and m.name ~= '' and m.name or nil; end };

return M;
