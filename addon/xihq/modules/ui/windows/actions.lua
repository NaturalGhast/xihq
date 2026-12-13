--[[
* XIHQ - Actions & Traits: categories down the side, each with its lists under it (Magic by skill, Weapon
* Skills by weapon, Job Abilities and Pet Commands by job; Traits, Mounts, General, your Macros: see
* modules/ui/actcats), the actions on the right. Magic can be shown for your main job, your support job, or
* both. A search box looks through everything. Show inactive (under the categories) adds the lists that
* aren't for your jobs or weapon now, and what you can't use yet, greyed.
*
* Click one to use it on your target (or yourself, when it can only be used on you); drag one onto a
* hotbar; right-click for its icon (your own picture: modules/ui/icons). Macros are written here: a name
* and lines of commands, with /wait between them.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local actcats = require('modules.ui.actcats');
local icons = require('modules.ui.icons');

local V = { cat = 'ja', jobFilter = 0, mode = 'grid', search = { '' }, cache = nil, at = 0, key = '',
    folderEdit = nil, lastFolder = nil, closed = {} };

local function saved() if game.saved then game.saved(); end end

---Show inactive: lists not for your jobs or weapon now, and what you can't use yet (off by default).
local function showInactive() return game.S ~= nil and rawget(game.S, 'actions_inactive') == true; end
V.showInactive = showInactive;

local fmtTime = W.fmtTime;

-- What you know: read from the game (each a sweep of up to 1,024 spells or abilities).
local READ = {
    function () return game.spells(); end, function () return game.abilities(); end,
    function () return game.weaponSkills(); end, function () return actcats.mounts(); end,
};
local PARTS = { 'spells', 'abilities', 'ws', 'mounts' };
V.REFRESH = 5;   -- seconds between looks for something newly learned (a spell, a weapon in hand, a mount)
V.clock = os.clock;

local function sameList(a, b)
    if type(a) ~= 'table' or type(b) ~= 'table' or #a ~= #b then return false; end
    for i = 1, #a do
        local x, y = a[i], b[i];
        if x.id ~= y.id or x.kind ~= y.kind or x.name ~= y.name then return false; end
    end
    return true;
end
local function sameKnown(a, b)
    if not (a and b) then return false; end
    for i = 1, #PARTS do if not sameList(a[PARTS[i]], b[PARTS[i]]) then return false; end end
    return true;
end

-- What you know and the categories for it: made at once when your jobs or levels change or Show inactive is
-- switched. Every V.REFRESH seconds what you know is read again, a part a frame (spells, abilities, weapon
-- skills, mounts), and the categories made again only if it changed: reading it all and making them in one
-- frame, every 5 seconds, was a frame of 20 ms on retail.
local function known()
    local me = game.me();
    local inactive = showInactive();
    local key = (me and ('%d/%d/%d/%d'):format(me.job, me.level, me.sub, me.subLevel) or '') .. (inactive and '+' or '');
    local now = V.clock();
    if not V.cache or key ~= V.key then
        local K = {};
        for i = 1, #PARTS do K[PARTS[i]] = READ[i](); end
        V.cache, V.have, V.next = actcats.tree(K, me, inactive), K, nil;
        V.key, V.at = key, now;
        return V.cache, me;
    end
    if not V.next and (now - V.at > V.REFRESH or now < V.at) then V.next = { K = {}, part = 1 }; end
    local nx = V.next;
    if nx then
        local i = nx.part;
        nx.K[PARTS[i]] = READ[i]();
        nx.part = i + 1;
        if nx.part > #PARTS then
            if not sameKnown(V.have, nx.K) then
                V.cache, V.have = actcats.tree(nx.K, me, inactive), nx.K;
            end
            V.next, V.at = nil, now;
        end
    end
    return V.cache, me;
end
V.known = known;   -- (tests)

-- ---------------------------------------------------------------- an action's menu

local iconpick = require('modules.ui.windows.iconpick');

---What can be done with an action now (inactive ones and traits can't be used).
local function canUse(a) return not a.inactive and a.kind ~= 'trait'; end

---Right-click on an action: use it; its icon.
local function actionMenu(a)
    local items = {};
    if canUse(a) then items[#items + 1] = { 'Use', function () game.use(a); end }; end
    if a.kind ~= 'trait' and icons.canSet(a) then
        items[#items + 1] = { 'Set icon...', function () iconpick.pick(a); end };
        if icons.path(a) then items[#items + 1] = { 'Reset icon', function () icons.reset(a); end }; end
    end
    if a.kind ~= 'trait' then
        items[#items + 1] = { 'Set to cross hotbar...', function ()
            require('modules.ui.windows.crossbar').placeMenu({ kind = a.kind, id = a.id, name = a.name, element = a.element,
                text = a.kind == 'cmd' and a.text or nil });
        end };
    end
    if a.kind ~= 'cmd' and a.name then items[#items + 1] = require('lib.wiki').menuItem(a.name, 'action'); end
    if #items > 0 then W.openMenu(a.name, items); end
end
V.actionMenu = actionMenu;

-- ---------------------------------------------------------------- an action's row

local actiontip = require('modules.ui.windows.actiontip');
local function actionTip(a)
    if a.kind == 'trait' then actiontip.tip(a, 'Trait  ·  Right-click: wiki'); return; end
    actiontip.tip(a, a.inactive and 'Not usable now  ·  Drag: onto a hotbar' or 'Click: use  ·  Drag: onto a hotbar  ·  Right-click: more');
end

-- what follows an action's row or tile: dragging it, its tooltip, a click (use) and a right-click (menu)
local function placeable(a)
    return { kind = a.kind, id = a.id, name = a.name, element = a.element, text = a.kind == 'cmd' and a.text or nil };
end
local function after(a, hover)
    if a.kind ~= 'trait' then W.dragSource(placeable(a)); end
    -- the pad: A uses it, X puts it on the cross hotbar, Y its menu (the mouse: right-click)
    if canUse(a) then W.padOffer(0, 'Use'); end
    if a.kind ~= 'trait' then W.padOffer(1, 'Set to Hotbar'); end
    W.padOffer(2, 'More');
    if hover and not W.drag then
        actionTip(a);
        if W.padClicked(1) and a.kind ~= 'trait' then
            require('modules.ui.windows.crossbar').placeMenu(placeable(a), true);
        elseif imgui.IsMouseClicked(1) or W.padClicked(1) or W.padClicked(2) then
            actionMenu(a);
        end
    end
    local used = imgui.IsItemDeactivated() and hover and not W.drag and not W.lastDropped and canUse(a);
    if used then game.use(a); end
    return used;
end

local facts;
-- A category picked with the pad: the first action (or macro) it shows takes the pad (V.padInto); B there goes back.
local function padInto(id)
    if not V.padInto then return; end
    V.padInto = nil;
    local nav = package.loaded['modules.pad.nav'];
    if nav and nav.here then nav.focusTo = id; end
end

-- (every action shown, every frame: its id and facts kept for it, the places for ImGui in shared tables)
local idOf = setmetatable({}, { __mode = 'k' });
local function actionId(a)
    local id = idOf[a];
    if not id or id.kind ~= a.kind or id.id ~= a.id then
        id = { kind = a.kind, id = a.id, s = '##a' .. tostring(a.kind) .. tostring(a.id) };
        idOf[a] = id;
    end
    return id.s;
end
local factsOf = setmetatable({}, { __mode = 'k' });
local function factsKept(a, me)
    local job = me and me.job or 0;
    local f = factsOf[a];
    if not f or f.job ~= job or f.level ~= a.level or f.mp ~= a.mp or f.tp ~= a.tp or f.kind ~= a.kind then
        f = { job = job, level = a.level, mp = a.mp, tp = a.tp, kind = a.kind, text = facts(a, me) };
        factsOf[a] = f;
    end
    return f.text;
end
local A, B = { 0, 0 }, { 0, 0 };
local BLACK, TILE, TILE_HOVER, WHITE = { 0, 0, 0 }, { 0.30, 0.30, 0.29 }, { 0.42, 0.41, 0.39 }, { 1, 1, 1 };
local function box(dl, x0, y0, x1, y1, col, r)
    A[1], A[2], B[1], B[2] = x0, y0, x1, y1;
    dl:AddRectFilled(A, B, col, r);
end

local function row(a, w, me, right)
    local s = theme.s;
    local h = 40 * s;
    local aid = actionId(a);
    padInto(aid);
    local x, y, hover = W.hit(aid, w, h);
    if not W.shown() then return hover, after(a, hover); end
    local dl = imgui.GetWindowDrawList();
    if hover and not theme.piece(dl, theme.P.rowHover, x, y, x + w, y + h) then
        box(dl, x, y, x + w, y + h, theme.u32(theme.C.select), 4 * s);
    end
    local isz = h - 6 * s;
    theme.slot(dl, x + 3 * s, y + 3 * s, x + 3 * s + isz, y + 3 * s + isz, nil, false);
    W.actionGlyph(dl, x + 3 * s, y + 3 * s, x + 3 * s + isz, y + 3 * s + isz, a);
    local recast = canUse(a) and game.recast(a) or 0;
    local short = not canUse(a) or (a.kind == 'ma' and me and (a.mp or 0) > me.mp) or (a.kind == 'ws' and me and me.tp < 1000);
    if not canUse(a) then
        box(dl, x + 3 * s, y + 3 * s, x + 3 * s + isz, y + 3 * s + isz, theme.u32(BLACK, 0.5), 5 * s);
    end
    if recast > 0 then
        box(dl, x + 3 * s, y + 3 * s, x + 3 * s + isz, y + 3 * s + isz, theme.u32(BLACK, 0.6), 5 * s);
        W.textCentre(dl, x + 3 * s + isz / 2, y + h / 2 - 8 * s, fmtTime(recast), theme.C.title, 13, true);
    end
    W.text(dl, x + isz + 14 * s, y + h / 2 - 9 * s, a.name, short and theme.C.dim or (hover and theme.C.title or theme.C.text), 15);
    if not right then right = factsKept(a, me); end
    W.textRight(dl, x + w - 10 * s, y + h / 2 - 8 * s, right or '', theme.C.dim, 13);
    return hover, after(a, hover);
end

---What an action costs or needs, in a few words (the second line of a tile, the right of a row).
function facts(a, me)
    if a.kind == 'ma' then
        local t = (a.level and a.level > 0) and ('Lv. %d'):format(a.level) or '';
        if a.job and me and a.job ~= me.job then t = game.job(a.job) .. ' ' .. t; end
        if a.mp and a.mp > 0 then t = t .. '   ' .. a.mp .. ' MP'; end
        return t;
    elseif a.kind == 'ws' then
        return '1000 TP';
    elseif a.kind == 'cmd' then
        return a.text or '';
    elseif a.kind == 'trait' then
        return 'Trait';
    end
    if a.tp and a.tp > 0 then return a.tp .. ' TP'; end
    if a.mp and a.mp > 0 then return a.mp .. ' MP'; end
    return a.kind == 'pet' and 'Pet command' or 'Job ability';
end

---An action as a tile (FFXIV's grid): its picture, its name, and what it needs under the name.
local function tile(a, w, me)
    local s = theme.s;
    local h = 52 * s;
    local aid = actionId(a);
    padInto(aid);
    local x, y, hover = W.hit(aid, w, h);
    if not W.shown() then return hover, after(a, hover); end
    local dl = imgui.GetWindowDrawList();
    box(dl, x, y, x + w, y + h, theme.u32(hover and TILE_HOVER or TILE, 0.72), 3 * s);
    A[1], A[2], B[1], B[2] = x, y, x + w, y + h;
    dl:AddRect(A, B, theme.u32(WHITE, hover and 0.20 or 0.07), 3 * s, 0, 1 * s);
    local isz = h - 10 * s;
    local ix, iy = x + 5 * s, y + 5 * s;
    theme.slot(dl, ix, iy, ix + isz, iy + isz, nil, false);
    W.actionGlyph(dl, ix, iy, ix + isz, iy + isz, a);
    local recast = canUse(a) and game.recast(a) or 0;
    local short = not canUse(a) or (a.kind == 'ma' and me and (a.mp or 0) > me.mp) or (a.kind == 'ws' and me and me.tp < 1000);
    if not canUse(a) then box(dl, ix, iy, ix + isz, iy + isz, theme.u32(BLACK, 0.5), 5 * s); end
    if recast > 0 then
        box(dl, ix, iy, ix + isz, iy + isz, theme.u32(BLACK, 0.6), 5 * s);
        W.textCentre(dl, ix + isz / 2, iy + isz / 2 - 8 * s, fmtTime(recast), theme.C.title, 13, 'number');
    end
    local tx = ix + isz + 10 * s;
    W.text(dl, tx, y + 7 * s, a.name, short and theme.C.dim or (hover and theme.C.title or theme.C.text), 15);
    W.text(dl, tx, y + 27 * s, factsKept(a, me), theme.C.dim, 13);
    return hover, after(a, hover);
end

---Lays out actions as tiles, three to a row, or as rows (V.mode).
local function lay(list, w, me, rightOf)
    local s = theme.s;
    if V.mode == 'list' then
        for _, a in ipairs(list) do row(a, w, me, rightOf and rightOf(a) or nil); end
        return;
    end
    local gap = 8 * s;
    local per = w >= 520 * s and 3 or 2;
    local tw = (w - gap * (per - 1)) / per;
    for i, a in ipairs(list) do
        if (i - 1) % per ~= 0 then imgui.SameLine(0, gap); end
        tile(a, tw, me);
        if i % per == 0 or i == #list then A[1], A[2] = 1, 2 * s; imgui.Dummy(A); end
    end
end

-- One line about each category, under its header (as FFXIV's); lists under one go by its id.
local ABOUT = {
    magic = 'Spells for your jobs, by magic skill.',
    ja = 'Your jobs\' abilities.',
    pet = 'Commands for your pet.',
    ws = 'Weapon skills for the weapon in your hand.',
    traits = 'What your jobs do on their own.',
    mounts = 'Mounts you can call.',
    general = 'Things anyone can do: rest, check, assist, follow and more.',
    macros = 'Your own lists of commands, sent in turn.',
};

local function about(cat)
    if cat.active == false then return 'Not for your jobs or weapon now: drag onto a hotbar for later.'; end
    return ABOUT[cat.id] or ABOUT[cat.parent or ''] or '';
end

-- ---------------------------------------------------------------- macros

local macroedit = require('modules.ui.windows.macroedit');

local function newMacro(folder)
    local id = game.newMacro(folder);
    saved();
    macroedit.edit(id);
end

-- A folder's name being typed: V.folderEdit = { old = name or nil (a new folder), buf = { text } }.
local function folderInput(w)
    local s = theme.s;
    local fe = V.folderEdit;
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.PushItemWidth(math.max(120 * s, w - 200 * s));
    if fe.focus then imgui.SetKeyboardFocusHere(0); fe.focus = nil; end
    local enter = imgui.InputTextWithHint('##mfolder', 'Folder name', fe.buf, 32, ImGuiInputTextFlags_EnterReturnsTrue);
    imgui.PopItemWidth();
    imgui.PopStyleColor(1);
    imgui.SameLine(0, 8 * s);
    local ok = W.button('##mfok', fe.old and 'Rename' or 'Add', 90 * s, 26 * s) or enter;
    imgui.SameLine(0, 6 * s);
    if W.button('##mfno', 'Cancel', 90 * s, 26 * s) then V.folderEdit = nil; return; end
    if ok then
        local done;
        if fe.old then done = game.renameFolder(fe.old, fe.buf[1]); else done = game.addFolder(fe.buf[1]); end
        if done then V.folderEdit = nil; saved(); else fe.bad = true; end
    end
    if fe.bad then imgui.TextColored(theme.C.bad, 'That name is empty or already a folder.'); end
end

local function folderMenu(f, first, last)
    local items = { { 'New macro here', function () newMacro(f); end } };
    if f ~= game.NO_FOLDER then
        items[#items + 1] = { 'Rename', function () V.folderEdit = { old = f, buf = { f }, focus = true }; end };
        if not first then items[#items + 1] = { 'Move up', function () game.moveFolder(f, -1); saved(); end }; end
        if not last then items[#items + 1] = { 'Move down', function () game.moveFolder(f, 1); saved(); end }; end
        items[#items + 1] = { 'Delete folder (its macros go to ' .. game.NO_FOLDER .. ')', function () game.deleteFolder(f); saved(); end };
    end
    W.openMenu(f, items);
end

local function macroMenu(m)
    local moves = {};
    for _, f in ipairs(game.macroFolders()) do
        if f ~= m.folder then
            moves[#moves + 1] = { 'Move to ' .. f, function ()
                local mm = game.macro(m.id);
                if mm then mm.folder = f ~= game.NO_FOLDER and f or nil; saved(); end
            end };
        end
    end
    local a = { kind = 'macro', id = m.id, name = m.name };
    local items = {
        { 'Edit', function () macroedit.edit(m.id); end },
        { 'Run', function () game.runMacroId(m.id); end },
        { 'Set icon...', function () iconpick.pick(a); end },
        { 'Set to cross hotbar...', function () require('modules.ui.windows.crossbar').placeMenu(a); end },
    };
    if icons.path(a) then items[#items + 1] = { 'Reset icon', function () icons.reset(a); end }; end
    for _, it in ipairs(moves) do items[#items + 1] = it; end
    items[#items + 1] = { 'Delete', function ()
        W.openMenu(('Delete "%s"?'):format(m.name), {
            { 'Delete it', function () game.deleteMacro(m.id); saved(); end },
            { 'Keep it', function () end },
        });
    end };
    W.openMenu(m.name, items);
end

-- One macro: its icon, name and first command. Click: edit; drag: onto a hotbar (or another folder).
local function macroTile(m, x, y, w, h)
    local s = theme.s;
    local dl = imgui.GetWindowDrawList();
    imgui.SetCursorScreenPos({ x, y });
    padInto('##mc' .. m.id);
    local _, _, hover = W.hit('##mc' .. m.id, w, h);
    local a = { kind = 'macro', id = m.id, name = m.name };
    W.dragSource(a);
    dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(hover and { 0.42, 0.41, 0.39 } or { 0.30, 0.30, 0.29 }, 0.72), 3 * s);
    dl:AddRect({ x, y }, { x + w, y + h }, theme.u32({ 1, 1, 1 }, hover and 0.20 or 0.07), 3 * s, 0, 1 * s);
    local isz = h - 10 * s;
    theme.slot(dl, x + 5 * s, y + 5 * s, x + 5 * s + isz, y + 5 * s + isz, nil, false);
    W.actionGlyph(dl, x + 5 * s, y + 5 * s, x + 5 * s + isz, y + 5 * s + isz, a);
    local tx = x + isz + 14 * s;
    W.text(dl, tx, y + 6 * s, m.name, hover and theme.C.title or theme.C.text, 15);
    if m.job then W.textRight(dl, x + w - 8 * s, y + 7 * s, game.job(m.job), theme.C.accent, 12, true); end
    local first = m.text:match('^%s*([^\r\n]+)') or '(no commands yet)';
    local room = x + w - 8 * s - tx;
    while #first > 3 and W.measure(first, 13) > room do first = first:sub(1, -5) .. '...'; end
    W.text(dl, tx, y + 27 * s, first, theme.C.dim, 13);
    if hover and not W.drag then
        require('modules.ui.windows.actiontip').tip(game.resolve({ kind = 'macro', id = m.id, name = m.name }),
            'Click: edit  ·  Drag: onto a hotbar or a folder  ·  Right-click: more');
        if W.padClicked(1) then require('modules.ui.windows.crossbar').placeMenu(a, true);
        elseif imgui.IsMouseClicked(1) or W.padClicked(2) then macroMenu(m); end
    end
    W.padOffer(0, 'Edit'); W.padOffer(1, 'Set to Hotbar'); W.padOffer(2, 'More');
    if imgui.IsItemDeactivated() and hover and not W.drag and not W.lastDropped then macroedit.edit(m.id); end
end

local function macros(w, h)
    local s = theme.s;
    local x0, y0 = imgui.GetCursorScreenPos();
    -- the buttons: a new macro, a new folder
    if W.button('##mnew', '+  New macro', 140 * s, 28 * s) then newMacro(V.lastFolder or game.NO_FOLDER); end
    imgui.SameLine(0, 8 * s);
    if W.button('##mnewf', '+  New folder', 140 * s, 28 * s) then V.folderEdit = { buf = { '' }, focus = true }; end
    if V.folderEdit then folderInput(w); end
    local _, ly = imgui.GetCursorScreenPos();
    ly = ly + 4 * s;
    imgui.SetCursorScreenPos({ x0, ly });
    imgui.BeginChild('##mpage', { w, math.max(60 * s, h - (ly - y0)) }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground);
    local ok, err = pcall(function ()
        local list = game.macroList();
        local folders = game.macroFolders();
        local by = {};
        for _, m in ipairs(list) do by[m.folder] = by[m.folder] or {}; table.insert(by[m.folder], m); end
        local cx, cy = imgui.GetCursorScreenPos();
        local rw = w - 14 * s;
        local cols = rw >= 520 * s and 2 or 1;
        local gap = 8 * s;
        local tw = (rw - gap * (cols - 1)) / cols;
        local th = 50 * s;
        local ldl = imgui.GetWindowDrawList();
        for fi, f in ipairs(folders) do
            local items = by[f] or {};
            if fi > 1 then cy = cy + 10 * s; end
            -- the folder's heading: right-click for more; drop a macro on it to move it here
            imgui.SetCursorScreenPos({ cx, cy });
            local _, _, hover = W.hit('##mf' .. fi, rw, 26 * s);
            if hover then ldl:AddRectFilled({ cx, cy }, { cx + rw, cy + 26 * s }, theme.u32({ 1, 1, 1 }, 0.05), 3 * s); end
            if hover and (imgui.IsMouseClicked(1) or W.padClicked(1)) then folderMenu(f, fi <= 2, fi == #folders); end
            local d = W.dropTarget({ cx, cy, cx + rw, cy + 26 * s });
            if d and d.kind == 'macro' then
                local mm = game.macro(d.id);
                if mm then mm.folder = f ~= game.NO_FOLDER and f or nil; saved(); end
            end
            W.textRight(ldl, cx + rw, cy + 2 * s, tostring(#items), theme.C.dim, 13, 'number');
            cy = W.headingAt(ldl, cx, cy, rw, f);
            if #items == 0 then
                W.text(ldl, cx + 8 * s, cy, f == game.NO_FOLDER and #list == 0
                    and 'No macros yet: + New macro makes one.' or 'Empty: drag a macro onto this heading, or right-click it.',
                    theme.C.dim, 13);
                cy = cy + 22 * s;
            end
            for i, m in ipairs(items) do
                local col = (i - 1) % cols;
                if i > 1 and col == 0 then cy = cy + th + gap; end
                macroTile(m, cx + col * (tw + gap), cy, tw, th);
                if i == #items then cy = cy + th + gap; end
            end
        end
        imgui.SetCursorScreenPos({ cx, cy });
        imgui.Dummy({ 1, 1 });
    end);
    imgui.EndChild();
    if not ok then error(err, 0); end
end

-- ---------------------------------------------------------------- the window

-- One category (or a list under one) down the side; returns nothing. depth 1: a list under a category.
local function sideRow(c, rw, depth, query)
    local s = theme.s;
    local rh = (depth == 0 and 30 or 25) * s;
    local x, y, hover = W.hit('##cat' .. c.id, rw, rh);
    local d = imgui.GetWindowDrawList();
    local on = c.id == V.cat and query == '';
    if on then
        d:AddRectFilledMultiColor({ x, y }, { x + rw, y + rh }, theme.u32({ 0.62, 0.45, 0.22 }, 0.75),
            theme.u32({ 0.62, 0.45, 0.22 }, 0), theme.u32({ 0.62, 0.45, 0.22 }, 0), theme.u32({ 0.62, 0.45, 0.22 }, 0.75));
    elseif hover then
        d:AddRectFilledMultiColor({ x, y }, { x + rw, y + rh }, theme.u32({ 1, 1, 1 }, 0.10),
            theme.u32({ 1, 1, 1 }, 0), theme.u32({ 1, 1, 1 }, 0), theme.u32({ 1, 1, 1 }, 0.10));
    end
    local dimmed = c.active == false;
    if depth == 0 then
        local col = dimmed and { 0.55, 0.50, 0.42, 0.8 } or (on and { 1.00, 0.93, 0.78, 1 } or theme.C.gold);
        W.label(d, x + 8 * s, y + 4 * s, c.label, 18, col);
        if c.kids then
            -- open or closed: a small caret at the right
            local cx, cy, k = x + rw - 14 * s, y + rh / 2, 4 * s;
            local cc = theme.u32(hover and theme.C.title or theme.C.dim);
            if V.closed[c.id] then
                d:AddTriangleFilled({ cx - k * 0.6, cy - k }, { cx - k * 0.6, cy + k }, { cx + k * 0.8, cy }, cc);
            else
                d:AddTriangleFilled({ cx - k, cy - k * 0.6 }, { cx + k, cy - k * 0.6 }, { cx, cy + k * 0.8 }, cc);
            end
        end
    else
        local col = dimmed and theme.C.dim or ((on or hover) and theme.C.title or theme.C.text);
        W.text(d, x + 24 * s, y + 4 * s, c.label, col, 14);
    end
    W.padOffer(0, c.kids and (V.closed[c.id] and 'Expand' or 'Collapse') or 'Open');
    local nav = package.loaded['modules.pad.nav'];
    if imgui.IsItemClicked(0) then
        -- a list: the pad goes into it; a category with lists under it stays on its row
        if not c.kids and nav and nav.here and nav.clickNow then V.padInto = true; end
        V.pick(c);
    end
end

---A category picked (a click, or A with the pad). One with lists under it opens or closes them and is shown
---whole: when it closes on one of its lists, that list's row is gone, so the category takes the highlight.
function V.pick(c)
    if c.kids then
        if V.closed[c.id] then V.closed[c.id] = nil; else V.closed[c.id] = true; end
    end
    V.cat = c.id;
    V.search[1] = '';
    V.jobFilter = 0;
end

-- Lays out a list (spells of a magic skill, ...), with only main or support job spells when picked.
local function filtered(list, magic)
    if V.jobFilter == 0 or not magic then return list; end
    local out = {};
    for _, a in ipairs(list) do
        if a.job == V.jobFilter or (a.jobs and a.jobs[V.jobFilter]) then out[#out + 1] = a; end
    end
    return out;
end

local function draw(win)
    local s = win.s;
    local tree, me = known();
    V.tree = tree;   -- (L1 / R1: step)
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = imgui.GetCursorScreenPos();
    local query = (V.search[1] or ''):lower();
    local footH = 40 * s;
    local bodyH = win.h - footH;

    -- the categories, in gold small capitals, with their lists under them; Show inactive below
    local sideW = 190 * s;
    local optH = 34 * s;
    imgui.SetCursorScreenPos({ x0, y0 });
    imgui.BeginChild('##cats', { sideW, bodyH - optH }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground);
    local ok, err = pcall(function ()
        local rw = sideW - 12 * s;
        for _, c in ipairs(tree) do
            sideRow(c, rw, 0, query);
            if c.kids and not V.closed[c.id] then
                for _, k in ipairs(c.kids) do sideRow(k, rw, 1, query); end
            end
        end
    end);
    imgui.EndChild();
    if not ok then error(err, 0); end
    imgui.SetCursorScreenPos({ x0 + 6 * s, y0 + bodyH - optH + 6 * s });
    local inactive = showInactive();
    local nowI = W.toggle('##actinactive', 'Show inactive', inactive);
    if imgui.IsItemHovered() and not W.drag then
        W.tip({ { 'Show inactive', theme.C.title, 13 }, { 'Adds what your jobs and weapon can\'t use now, greyed.', theme.C.dim, 12 } });
    end
    if nowI ~= inactive and game.S then
        game.S.actions_inactive = nowI or nil;
        saved();
        V.cache = nil;
    end
    dl:AddLine({ x0 + sideW, y0 }, { x0 + sideW, y0 + bodyH }, theme.u32(theme.C.rule, 0.8), 1 * s);

    -- the header bar: the category's name, and the search box
    local cx = x0 + sideW + 10 * s;
    local cw = win.w - sideW - 14 * s;
    local cat = actcats.find(tree, V.cat);
    if not cat then
        -- gone (Show inactive switched off, a job changed): its category, else the first
        local parentId = tostring(V.cat):match('^([^:]+):');
        cat = (parentId and actcats.find(tree, parentId)) or tree[1];
        V.cat = cat.id;
    end
    local hh = 38 * s;
    dl:AddRectFilledMultiColor({ cx, y0 }, { cx + cw, y0 + hh }, theme.u32({ 0.20, 0.20, 0.20 }, 0.95),
        theme.u32({ 0.20, 0.20, 0.20 }, 0.95), theme.u32({ 0.12, 0.12, 0.12 }, 0.95), theme.u32({ 0.12, 0.12, 0.12 }, 0.95));
    dl:AddLine({ cx, y0 + hh }, { cx + cw, y0 + hh }, theme.u32({ 0, 0, 0 }, 0.6), 1 * s);
    local hx = cx + 12 * s;
    local badges = query == '' and W.padBadges();   -- (gamepad mode: LB / RB step the categories, either side)
    local live = badges and imgui.IsWindowFocused(ImGuiFocusedFlags_RootAndChildWindows);
    if badges then hx = hx + W.padBadge(dl, hx, y0 + hh / 2, 'l1', live) + 8 * s; end
    W.label(dl, hx, y0 + 8 * s, query ~= '' and 'Search' or cat.label, 20, theme.C.title);
    if badges then W.padBadge(dl, hx + W.measure(cat.label, 20, 'label') + 8 * s, y0 + hh / 2, 'r1', live); end
    local sw = math.min(220 * s, cw * 0.4);
    imgui.SetCursorScreenPos({ cx + cw - sw - 8 * s, y0 + (hh - 24 * s) / 2 });
    imgui.PushItemWidth(sw);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.InputTextWithHint('##asearch', 'Search all actions', V.search, 48);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    query = (V.search[1] or ''):lower();

    -- the actions
    W.text(dl, cx + 12 * s, y0 + hh + 8 * s, query ~= '' and 'Everything by that name.' or about(cat), theme.C.text, 14);
    local top = y0 + hh + 36 * s;
    imgui.SetCursorScreenPos({ cx, top });
    local listH = bodyH - (top - y0);
    imgui.BeginChild('##acts', { cw, listH }, ImGuiChildFlags_NavFlattened, ImGuiWindowFlags_NoBackground);
    ok, err = pcall(function ()
        local w = cw - 14 * s;
        if query ~= '' then
            local found = 0;
            for _, c in ipairs(tree) do
                for _, l in ipairs(actcats.lists(c)) do
                    if l.list then
                        local hits = {};
                        for _, a in ipairs(l.list) do
                            if a.name:lower():find(query, 1, true) then hits[#hits + 1] = a; end
                        end
                        if #hits > 0 then
                            W.heading(c.kids and (c.label .. '  ·  ' .. l.label) or l.label, w);
                            lay(hits, w, me);
                            found = found + #hits;
                        end
                    end
                end
            end
            if found == 0 then
                local bx, by = imgui.GetCursorScreenPos();
                W.empty(imgui.GetWindowDrawList(), bx + w / 2, by + 60 * s, 'Nothing by that name.');
            end
            return;
        end
        if cat.id == 'macros' then macros(w, listH - 8 * s); return; end
        local lists = actcats.lists(cat);
        -- magic: whose spells (main job, support job, both)
        if cat.magic and me and me.sub > 0 then
            local jobsHere = {};
            for _, l in ipairs(lists) do
                for _, a in ipairs(l.list or {}) do if not a.inactive then jobsHere[a.job or 0] = true; end end
            end
            if jobsHere[me.job] and jobsHere[me.sub] then
                local labels = { 'Both', game.job(me.job), game.job(me.sub) };
                local pick = V.jobFilter == me.job and 2 or (V.jobFilter == me.sub and 3 or 1);
                pick = W.segmented('##jf', labels, pick, math.min(w, 300 * s));
                V.jobFilter = (pick == 2 and me.job) or (pick == 3 and me.sub) or 0;
            end
        end
        local total = 0;
        for _, l in ipairs(lists) do
            local shown = filtered(l.list or {}, cat.magic);
            if #shown > 0 then
                if #lists > 1 or cat.kids then W.heading(l.label, w); end
                lay(shown, w, me);
                total = total + #shown;
            end
        end
        if total == 0 then
            local bx, by = imgui.GetCursorScreenPos();
            W.empty(imgui.GetWindowDrawList(), bx + w / 2, by + 60 * s, 'Nothing here for your jobs.');
        end
    end);
    imgui.EndChild();
    if not ok then error(err, 0); end

    -- the footer: a hint, and the display mode (tiles or rows)
    local fy = y0 + bodyH;
    theme.rule(dl, x0, x0 + win.w - 4 * s, fy + 2 * s);
    local r = 9 * s;
    dl:AddCircleFilled({ x0 + 8 * s + r, fy + 20 * s }, r, theme.u32({ 0.25, 0.25, 0.25 }, 0.95), 16);
    W.textCentre(dl, x0 + 8 * s + r, fy + 12 * s, '?', theme.C.dim, 14);
    local bw = 120 * s;
    -- the hint, as much of it as fits before DISPLAY MODE
    local hx = x0 + 16 * s + r * 2;
    local room = (x0 + win.w - bw - 18 * s) - W.measure('DISPLAY MODE', 15, 'number') - 16 * s - hx;
    local hints = V.cat == 'macros'
        and { 'Click: edit   ·   Drag: onto a hotbar or folder   ·   Right-click: more',
            'Click: edit   ·   Drag: onto a hotbar', 'Click: edit' }
        or { 'Click: use   ·   Drag: onto a hotbar   ·   Right-click: more',
            'Click: use   ·   Drag: onto a hotbar', 'Click: use' };
    for _, hint in ipairs(hints) do
        if W.measure(hint, 14) <= room then W.text(dl, hx, fy + 11 * s, hint, theme.C.dim, 14); break; end
    end
    imgui.SetCursorScreenPos({ x0 + win.w - bw - 8 * s, fy + 8 * s });
    local pick = W.segmented('##mode', { 'Tiles', 'List' }, V.mode == 'list' and 2 or 1, bw);
    V.mode = pick == 2 and 'list' or 'grid';
    W.textRight(dl, x0 + win.w - bw - 18 * s, fy + 11 * s, 'DISPLAY MODE', theme.C.orange, 15, 'number');
    -- the last widget left the cursor set below itself (W.reach): end on an item where the body starts, or
    -- ImGui stops ("SetCursorPos() to extend window/parent boundaries")
    imgui.SetCursorScreenPos({ x0, y0 });
    imgui.Dummy({ 0, 0 });
end

local function levelRight(dl, xr, y)
    local me = game.me();
    if not me then return; end
    local s = theme.s;
    local job = (game.JOB_NAMES[me.job] or game.job(me.job));
    local x = xr;
    if me.sub > 0 then
        local sub = ('/ %s %d'):format(game.job(me.sub), me.subLevel);
        W.textRight(dl, x, y + 6 * s, sub, theme.C.dim, 14, 'number');
        x = x - W.measure(sub, 14, 'number') - 12 * s;
    end
    W.textRight(dl, x, y, job, theme.C.gold, 20, 'label');
    x = x - W.measure(job, 20, 'label') - 10 * s;
    W.textRight(dl, x, y + 6 * s, 'LEVEL ' .. me.level, theme.C.title, 14, 'number');
end

---L1 / R1 with the pad (dir -1 / 1): the category before / after (a list under one: from its category), wrapping.
local function step(dir)
    local tree = V.tree;
    if type(tree) ~= 'table' or #tree == 0 then return false; end
    local id = tostring(V.cat or '');
    local top = id:match('^([^:]+):') or id;
    local at = 1;
    for n, c in ipairs(tree) do if tostring(c.id) == top then at = n; end end
    at = (at - 1 + (dir < 0 and -1 or 1)) % #tree + 1;
    local c = tree[at];
    V.cat, V.search[1], V.jobFilter = c.id, '', 0;
    if c.kids then V.closed[c.id] = nil; end
    return true;
end

---B with the pad in the list (an action or macro): back to the categories, not closed.
local function padBack()
    local nav = package.loaded['modules.pad.nav'];
    local f = nav and nav.focusRect;
    if not (f and (f.frame == nav.frameNo or f.frame == nav.frameNo - 1)) then return false; end   -- (drawn last frame)
    local id = tostring(f.id or '');
    if id:sub(1, 3) ~= '##a' and id:sub(1, 4) ~= '##mc' then return false; end
    nav.focusTo = '##cat' .. tostring(V.cat);
    return true;
end

return { id = 'actions', title = 'Actions & Traits', w = 860, h = 640, x = 0.30, y = 0.12, resizable = true,
    minW = 620, minH = 400, draw = draw, titleRight = levelRight, view = V, padBack = padBack, step = step };
