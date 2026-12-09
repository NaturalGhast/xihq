--[[
* XIHQ - Icon: choose a picture of your own for an action or a macro. It browses Ashita\config\addons\xihq\icons
* and its folders; a click on a picture sets it. Import image... opens the system's Open box and copies the
* files picked into the folder shown, then sets the first one. Reset icon goes back to the usual glyph.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local icons = require('modules.ui.icons');
local wm    = require('modules.ui.wm');

local M = { target = nil, rel = '', listing = nil, msg = nil, newFolder = nil };

M.dialog = function () return require('lib.opendialog'); end   -- tests put a stand-in here

---Opens the picker for an action or macro ({ kind, id, name }).
function M.pick(a)
    if not icons.canSet(a) then return false; end
    M.target = { kind = a.kind, id = a.id, name = a.name };
    -- start in the folder of the icon it has now, if any
    local cur = icons.path(M.target);
    if cur and not icons.itemOf(cur) then M.rel = cur:match('^(.*)/[^/]+$') or ''; end
    M.refresh();
    M.msg = nil;
    wm.open('iconpick');
    return true;
end

---Reads the folder shown again (and the pictures in it).
function M.refresh()
    icons.forget();
    M.listing = icons.list(M.rel);
end

local function go(rel)
    M.rel = icons.clean(rel) or '';
    M.newFolder = nil;
    M.refresh();
end

local function join(name) return (M.rel ~= '' and M.rel .. '/' or '') .. name; end

---The Open box's answer: copies the files in, sets the first one.
function M.imported(paths)
    if #paths == 0 then
        local od = M.dialog();
        if od.lastError then M.msg = { od.lastError, theme.C.bad }; od.lastError = nil; end
        return;
    end
    local done, failed = icons.import(paths, M.rel);
    M.listing = icons.list(M.rel);
    if done[1] and M.target then icons.set(M.target, done[1]); end
    if #failed > 0 then
        M.msg = { ('Not copied: %s'):format(table.concat(failed, ', ')), theme.C.bad };
    else
        M.msg = { #done == 1 and 'Imported and set.' or ('Imported %d; the first is set.'):format(#done), theme.C.dim };
    end
end

local function import()
    local od = M.dialog();
    local ok, why = od.open({ title = 'Import image', filter = icons.FILTER, multi = true }, M.imported);
    if not ok then M.msg = { why or 'The Open box could not be opened.', theme.C.bad }; end
end

-- a folder's face: a tab and a body
local function folderGlyph(dl, x0, y0, x1, y1, up)
    local s = theme.s;
    local w, h = x1 - x0, y1 - y0;
    local fx0, fy0, fx1, fy1 = x0 + w * 0.18, y0 + h * 0.30, x1 - w * 0.18, y1 - h * 0.24;
    local c = theme.u32(theme.C.gold, 0.85);
    dl:AddRectFilled({ fx0, fy0 - h * 0.07 }, { fx0 + w * 0.26, fy0 + 2 * s }, c, 2 * s);
    dl:AddRectFilled({ fx0, fy0 }, { fx1, fy1 }, c, 3 * s);
    if up then W.textCentre(dl, (x0 + x1) / 2, (fy0 + fy1) / 2 - 9 * s, '..', theme.C.title, 16, true); end
end

-- one tile: a picture (or a folder) over its name; returns hover and whether it was clicked
local function tile(id, x, y, w, h, name, faceFn, current)
    local s = theme.s;
    imgui.SetCursorScreenPos({ x, y });
    local _, _, hover = W.hit(id, w, h);
    local dl = imgui.GetWindowDrawList();
    dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(hover and { 0.42, 0.41, 0.39 } or { 0.30, 0.30, 0.29 }, 0.72), 3 * s);
    dl:AddRect({ x, y }, { x + w, y + h }, current and theme.u32(theme.C.accent) or theme.u32({ 1, 1, 1 }, hover and 0.20 or 0.07),
        3 * s, 0, (current and 2 or 1) * s);
    local isz = w - 24 * s;
    local ix, iy = x + (w - isz) / 2, y + 6 * s;
    faceFn(dl, ix, iy, ix + isz, iy + isz);
    local label = name;
    while #label > 3 and W.measure(label, 12) > w - 8 * s do label = label:sub(1, -5) .. '...'; end
    W.textCentre(dl, x + w / 2, y + h - 20 * s, label, hover and theme.C.title or theme.C.text, 12);
    return hover, imgui.IsItemClicked(0);
end

local function draw(win)
    local s = win.s;
    local x0, y0, w = win.x, win.y, win.w;
    local dl = imgui.GetWindowDrawList();
    local od = M.dialog();
    if not M.listing then M.refresh(); end
    local a = M.target;

    -- what the icon is for, and its icon now
    local isz = 44 * s;
    theme.slot(dl, x0, y0, x0 + isz, y0 + isz, nil, false);
    if a then W.actionGlyph(dl, x0, y0, x0 + isz, y0 + isz, a); end
    W.text(dl, x0 + isz + 12 * s, y0 + 2 * s, a and a.name or 'Nothing chosen', theme.C.title, 16);
    local cur = a and icons.path(a);
    local curText = cur and icons.describe(cur) or 'No icon of your own';
    if cur and not icons.texture(a) then curText = curText .. '  (missing)'; end
    W.text(dl, x0 + isz + 12 * s, y0 + 24 * s, curText, theme.C.dim, 13);

    -- the folder shown, as a path to click back along; the buttons
    local by = y0 + isz + 10 * s;
    imgui.SetCursorScreenPos({ x0, by });
    local busy = od.busy();
    if W.button('##ipimport', busy and 'Open box is up...' or 'Import image...', 170 * s, 28 * s, busy) then import(); end
    if imgui.IsItemHovered() and not W.drag then
        W.tip({ { 'Import image', theme.C.title, 13 }, { 'Copies pictures into this folder and sets the first.', theme.C.dim, 12 } });
    end
    imgui.SameLine(0, 8 * s);
    if W.button('##ipnewf', 'New folder', 120 * s, 28 * s) then M.newFolder = { buf = { '' }, focus = true }; end
    imgui.SameLine(0, 8 * s);
    if W.button('##iprefresh', 'Refresh', 100 * s, 28 * s) then M.refresh(); end
    if M.newFolder then
        local nf = M.newFolder;
        imgui.SetCursorScreenPos({ x0, by + 36 * s });
        imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
        imgui.PushItemWidth(220 * s);
        if nf.focus then imgui.SetKeyboardFocusHere(0); nf.focus = nil; end
        local enter = imgui.InputTextWithHint('##ipfname', 'Folder name', nf.buf, 48, ImGuiInputTextFlags_EnterReturnsTrue);
        imgui.PopItemWidth();
        imgui.PopStyleColor(1);
        imgui.SameLine(0, 8 * s);
        local add = W.button('##ipfok', 'Add', 80 * s, 26 * s) or enter;
        imgui.SameLine(0, 6 * s);
        if W.button('##ipfno', 'Cancel', 80 * s, 26 * s) then M.newFolder = nil; end
        if add and M.newFolder then
            local name = icons.safeName(nf.buf[1] or ''):gsub('%.', '_');
            if (nf.buf[1] or ''):match('%S') and icons.ensure(join(name)) then go(join(name)); else nf.bad = true; end
        end
        by = by + 36 * s;
    end
    local py = by + 38 * s;
    local px = x0;
    W.text(dl, px, py, 'Icons', M.rel == '' and theme.C.title or theme.C.gold, 14);
    imgui.SetCursorScreenPos({ px, py });
    W.hit('##ipcrumb0', W.measure('Icons', 14), 18 * s);
    if imgui.IsItemClicked(0) then go(''); end
    px = px + W.measure('Icons', 14);
    local sofar = '';
    for part in M.rel:gmatch('[^/]+') do
        sofar = sofar ~= '' and sofar .. '/' .. part or part;
        W.text(dl, px + 4 * s, py, '/', theme.C.dim, 14);
        px = px + 4 * s + W.measure('/', 14) + 4 * s;
        local here = sofar == M.rel;
        W.text(dl, px, py, part, here and theme.C.title or theme.C.gold, 14);
        imgui.SetCursorScreenPos({ px, py });
        W.hit('##ipcrumb' .. sofar, W.measure(part, 14), 18 * s);
        local target = sofar;
        if imgui.IsItemClicked(0) then go(target); end
        px = px + W.measure(part, 14);
    end

    -- the folders and pictures
    local footH = 44 * s;
    local gy = py + 26 * s;
    local gh = math.max(60 * s, win.h - (gy - y0) - footH);
    imgui.SetCursorScreenPos({ x0, gy });
    imgui.BeginChild('##ipgrid', { w, gh }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground);
    local ok, err = pcall(function ()
        local cx, cy = imgui.GetCursorScreenPos();
        local tw, th, gap = 92 * s, 92 * s, 8 * s;
        local per = math.max(1, math.floor((w - 14 * s + gap) / (tw + gap)));
        local k = 0;
        local function place()
            local col, row = k % per, math.floor(k / per);
            k = k + 1;
            return cx + col * (tw + gap), cy + row * (th + gap);
        end
        local L = M.listing or { dirs = {}, files = {} };
        if M.rel ~= '' then
            local x, y = place();
            local _, clicked = tile('##ipup', x, y, tw, th, 'Back', function (d, a0, b0, a1, b1) folderGlyph(d, a0, b0, a1, b1, true); end);
            if clicked then go(M.rel:match('^(.*)/[^/]+$') or ''); end
        end
        for _, d in ipairs(L.dirs) do
            local x, y = place();
            local hover, clicked = tile('##ipd' .. d, x, y, tw, th, d, folderGlyph);
            if hover and not W.drag then W.tip({ { d, theme.C.title, 13 }, { 'Click: open', theme.C.dim, 12 } }); end
            if clicked then go(join(d)); return; end
        end
        icons.budget = 8;   -- read a few new pictures a frame, not a whole folder at once
        for _, f in ipairs(L.files) do
            local rel = join(f);
            local x, y = place();
            local hover, clicked = tile('##ipf' .. rel, x, y, tw, th, f, function (d, a0, b0, a1, b1)
                theme.slot(d, a0, b0, a1, b1, nil, false);
                local t = icons.load(rel);
                if t then
                    d:AddImage(t.ptr, { a0 + 3 * s, b0 + 3 * s }, { a1 - 3 * s, b1 - 3 * s }, { 0, 0 }, { 1, 1 }, 0xFFFFFFFF);
                elseif t == false then
                    W.textCentre(d, (a0 + a1) / 2, (b0 + b1) / 2 - 8 * s, '?', theme.C.dim, 16);
                end
            end, cur == rel);
            if hover and not W.drag then
                W.tip({ { f, theme.C.title, 13 }, { icons.load(rel) == false and "Can't be read as a picture." or 'Click: set', theme.C.dim, 12 } });
            end
            if clicked and a then
                icons.set(a, rel);
                wm.close('iconpick');
            end
        end
        icons.budget = nil;
        if #L.dirs == 0 and #L.files == 0 then
            local lines = W.wrap('No pictures here. Import image... copies some in, or put PNG or JPG files in ' .. icons.full(M.rel), w - 40 * s, 13);
            for i, line in ipairs(lines) do
                W.textCentre(imgui.GetWindowDrawList(), cx + (w - 14 * s) / 2, cy + (M.rel ~= '' and th + 20 * s or 30 * s) + (i - 1) * 18 * s, line, theme.C.dim, 13);
            end
        end
        local rows = math.ceil(k / per);
        imgui.SetCursorScreenPos({ cx, cy + rows * (th + gap) });
        imgui.Dummy({ 1, 1 });
    end);
    icons.budget = nil;
    imgui.EndChild();
    if not ok then error(err, 0); end

    -- the foot: a message, Reset icon, Close
    local fy = y0 + win.h - footH + 10 * s;
    theme.rule(dl, x0, x0 + w, fy - 6 * s);
    if M.msg then W.text(dl, x0, fy + 6 * s, M.msg[1], M.msg[2], 13); end
    imgui.SetCursorScreenPos({ x0 + w - 230 * s, fy });
    if W.button('##ipreset', 'Reset icon', 120 * s, 28 * s, not cur) and a then icons.reset(a); end
    imgui.SetCursorScreenPos({ x0 + w - 100 * s, fy });
    if W.button('##ipclose', 'Close', 100 * s, 28 * s) then wm.close('iconpick'); end
end

M.def = { id = 'iconpick', title = 'Icon', w = 560, h = 520, x = 0.40, y = 0.18, resizable = true,
    minW = 460, minH = 380, draw = draw,
    subtitle = function () return M.target and M.target.name or nil; end };

return M;
