--[[
* xifui - Actions & Traits, as in FFXIV: categories down the side (job abilities, pet commands, weapon
* skills, each kind of magic, general actions, your macros), the actions on the right. Magic can be shown
* for your main job, your support job, or both. A search box looks through everything.
*
* Click one to use it on your target (or yourself, when it can only be used on you); drag one onto a
* hotbar. Macros are written here: a name and lines of commands, with /wait between them.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');

local V = { cat = 'ja', jobFilter = 0, mode = 'grid', search = { '' }, cache = nil, at = 0, key = '',
    macro = nil, mName = { '' }, mText = { '' } };

local fmtTime = W.fmtTime;

-- What you know, read again when your jobs or levels change (or every few seconds).
local function known()
    local me = game.me();
    local key = me and ('%d/%d/%d/%d'):format(me.job, me.level, me.sub, me.subLevel) or '';
    local now = os.clock();
    if not V.cache or key ~= V.key or now - V.at > 5 then
        local ab = game.abilities();
        local ja, pet = {}, {};
        for _, a in ipairs(ab) do if a.kind == 'pet' then pet[#pet + 1] = a; else ja[#ja + 1] = a; end end
        local magic = {};
        for _, sp in ipairs(game.spells()) do
            magic[sp.type] = magic[sp.type] or {};
            table.insert(magic[sp.type], sp);
        end
        V.cache = { ja = ja, pet = pet, ws = game.weaponSkills(), magic = magic };
        V.key, V.at = key, now;
    end
    return V.cache, me;
end

---The categories down the side: { id, label, list }.
local function categories(K)
    local out = {};
    out[#out + 1] = { id = 'ja', label = 'Job Abilities', list = K.ja };
    if #K.pet > 0 then out[#out + 1] = { id = 'pet', label = 'Pet Commands', list = K.pet }; end
    out[#out + 1] = { id = 'ws', label = 'Weapon Skills', list = K.ws };
    for t = 1, 7 do
        if K.magic[t] then out[#out + 1] = { id = 'ma' .. t, label = game.SPELL_TYPES[t], list = K.magic[t], magic = true }; end
    end
    out[#out + 1] = { id = 'general', label = 'General', list = game.GENERAL };
    out[#out + 1] = { id = 'macros', label = 'Macros' };
    return out;
end

-- ---------------------------------------------------------------- an action's row

local function actionTip(a)
    local lines = { { a.name, theme.C.title, 16, true } };
    local facts = {};
    if a.kind == 'ma' then
        facts[#facts + 1] = game.SPELL_TYPES[a.type] or 'Magic';
        if a.job then facts[#facts + 1] = ('%s Lv.%d'):format(game.job(a.job), a.level or 0); end
        if a.mp and a.mp > 0 then facts[#facts + 1] = a.mp .. ' MP'; end
        if a.cast and a.cast > 0 then facts[#facts + 1] = ('Cast %.1fs'):format(a.cast); end
        if a.recastDelay and a.recastDelay > 0 then facts[#facts + 1] = ('Recast %ss'):format(fmtTime(a.recastDelay)); end
    elseif a.kind == 'ws' then
        facts[#facts + 1] = 'Weapon skill  ·  1000 TP';
    elseif a.kind == 'cmd' then
        facts[#facts + 1] = a.text;
    elseif a.kind == 'macro' then
        facts[#facts + 1] = 'Macro';
    else
        facts[#facts + 1] = a.kind == 'pet' and 'Pet command' or 'Job ability';
        if a.tp and a.tp > 0 then facts[#facts + 1] = a.tp .. ' TP'; end
        if a.mp and a.mp > 0 then facts[#facts + 1] = a.mp .. ' MP'; end
    end
    lines[#lines + 1] = { table.concat(facts, '  ·  '), theme.C.gold, 13 };
    if a.desc and a.desc ~= '' then
        lines[#lines + 1] = '';
        lines[#lines + 1] = { a.desc, theme.C.text, 14, wrap = true };
    end
    lines[#lines + 1] = '';
    lines[#lines + 1] = { 'Click: use  ·  Drag: onto a hotbar', theme.C.dim, 12 };
    W.tip(lines);
end

local facts;
local function row(a, w, me, right)
    local s = theme.s;
    local h = 40 * s;
    local x, y, hover = W.hit('##a' .. a.kind .. tostring(a.id), w, h);
    local dl = imgui.GetWindowDrawList();
    if hover and not theme.piece(dl, theme.P.rowHover, x, y, x + w, y + h) then
        dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(theme.C.select), 4 * s);
    end
    local isz = h - 6 * s;
    theme.slot(dl, x + 3 * s, y + 3 * s, x + 3 * s + isz, y + 3 * s + isz, nil, false);
    W.actionGlyph(dl, x + 3 * s, y + 3 * s, x + 3 * s + isz, y + 3 * s + isz, a);
    local recast = game.recast(a);
    local short = (a.kind == 'ma' and me and (a.mp or 0) > me.mp) or (a.kind == 'ws' and me and me.tp < 1000);
    if recast > 0 then
        dl:AddRectFilled({ x + 3 * s, y + 3 * s }, { x + 3 * s + isz, y + 3 * s + isz }, theme.u32({ 0, 0, 0 }, 0.6), 5 * s);
        W.textCentre(dl, x + 3 * s + isz / 2, y + h / 2 - 8 * s, fmtTime(recast), theme.C.title, 13, true);
    end
    W.text(dl, x + isz + 14 * s, y + h / 2 - 9 * s, a.name, short and theme.C.dim or (hover and theme.C.title or theme.C.text), 15);
    if not right then right = facts(a, me); end
    W.textRight(dl, x + w - 10 * s, y + h / 2 - 8 * s, right or '', theme.C.dim, 13);
    W.dragSource({ kind = a.kind, id = a.id, name = a.name, element = a.element, text = a.kind == 'cmd' and a.text or nil });
    if hover and not W.drag then actionTip(a); end
    local used = imgui.IsItemDeactivated() and hover and not W.drag and not W.lastDropped;
    if used then game.use(a); end
    return hover, used;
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
    end
    if a.tp and a.tp > 0 then return a.tp .. ' TP'; end
    if a.mp and a.mp > 0 then return a.mp .. ' MP'; end
    return a.kind == 'pet' and 'Pet command' or 'Job ability';
end

---An action as a tile (FFXIV's grid): its picture, its name, and what it needs under the name.
local function tile(a, w, me)
    local s = theme.s;
    local h = 52 * s;
    local x, y, hover = W.hit('##a' .. a.kind .. tostring(a.id), w, h);
    local dl = imgui.GetWindowDrawList();
    dl:AddRectFilled({ x, y }, { x + w, y + h }, theme.u32(hover and { 0.42, 0.41, 0.39 } or { 0.30, 0.30, 0.29 }, 0.72), 3 * s);
    dl:AddRect({ x, y }, { x + w, y + h }, theme.u32({ 1, 1, 1 }, hover and 0.20 or 0.07), 3 * s, 0, 1 * s);
    local isz = h - 10 * s;
    local ix, iy = x + 5 * s, y + 5 * s;
    theme.slot(dl, ix, iy, ix + isz, iy + isz, nil, false);
    W.actionGlyph(dl, ix, iy, ix + isz, iy + isz, a);
    local recast = game.recast(a);
    local short = (a.kind == 'ma' and me and (a.mp or 0) > me.mp) or (a.kind == 'ws' and me and me.tp < 1000);
    if recast > 0 then
        dl:AddRectFilled({ ix, iy }, { ix + isz, iy + isz }, theme.u32({ 0, 0, 0 }, 0.6), 5 * s);
        W.textCentre(dl, ix + isz / 2, iy + isz / 2 - 8 * s, fmtTime(recast), theme.C.title, 13, 'number');
    end
    local tx = ix + isz + 10 * s;
    W.text(dl, tx, y + 7 * s, a.name, short and theme.C.dim or (hover and theme.C.title or theme.C.text), 15);
    W.text(dl, tx, y + 27 * s, facts(a, me), theme.C.dim, 13);
    W.dragSource({ kind = a.kind, id = a.id, name = a.name, element = a.element, text = a.kind == 'cmd' and a.text or nil });
    if hover and not W.drag then actionTip(a); end
    local used = imgui.IsItemDeactivated() and hover and not W.drag and not W.lastDropped;
    if used then game.use(a); end
    return hover, used;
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
        if i % per == 0 or i == #list then imgui.Dummy({ 1, 2 * s }); end
    end
end

-- One line about each category, under its header (as FFXIV's).
local ABOUT = {
    ja = 'Your jobs\' abilities. Click one to use it, or drag it onto a hotbar.',
    pet = 'Commands for your pet.',
    ws = 'Weapon skills for the weapon in your hand. Each needs 1000 TP.',
    general = 'Things anyone can do: rest, check, assist, follow and more.',
    macros = 'Your own lists of commands, sent in turn.',
};

-- ---------------------------------------------------------------- macros

local function openMacro(n)
    V.macro = n;
    local m = game.macro(n) or { name = '', text = '' };
    V.mName[1], V.mText[1] = m.name or '', m.text or '';
end

local function saveMacro()
    if not V.macro then return; end
    local name, text = V.mName[1] or '', V.mText[1] or '';
    if name == '' and text == '' then game.setMacro(V.macro, nil); else game.setMacro(V.macro, { name = name, text = text }); end
    if game.saved then game.saved(); end
end

local function macros(w, h)
    local s = theme.s;
    local listW = math.min(220 * s, w * 0.42);
    -- the list of macros
    imgui.BeginChild('##mlist', { listW, h }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground);
    local ok, err = pcall(function ()
        for n = 1, game.MACRO_SLOTS do
            local m = game.macro(n);
            local a = { kind = 'macro', id = n, name = (m and m.name ~= '' and m.name) or (m and ('Macro ' .. n)) or ('(empty ' .. n .. ')') };
            local x, y, hover = W.hit('##mc' .. n, listW - 12 * s, 32 * s);
            local dl = imgui.GetWindowDrawList();
            if V.macro == n then
                dl:AddRectFilled({ x, y }, { x + listW - 12 * s, y + 32 * s }, theme.u32(theme.C.select), 4 * s);
            elseif hover then
                dl:AddRectFilled({ x, y }, { x + listW - 12 * s, y + 32 * s }, theme.u32(theme.C.hover), 4 * s);
            end
            if m then W.actionGlyph(dl, x + 2 * s, y + 2 * s, x + 30 * s, y + 30 * s, a); end
            W.text(dl, x + 36 * s, y + 7 * s, a.name, m and (hover and theme.C.title or theme.C.text) or theme.C.dim, 14);
            if m then W.dragSource(a); end
            if imgui.IsItemDeactivated() and hover and not W.drag and not W.lastDropped then openMacro(n); end
        end
    end);
    imgui.EndChild();
    if not ok then error(err, 0); end

    -- the one open
    imgui.SameLine(0, 10 * s);
    imgui.BeginChild('##medit', { w - listW - 10 * s, h }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground);
    ok, err = pcall(function ()
        local ew = w - listW - 24 * s;
        if not V.macro then
            imgui.TextColored(theme.C.dim, 'Pick a macro to write or change it.');
            imgui.Spacing();
            imgui.TextWrapped('A macro is a list of commands, one a line, sent in turn: /ma "Cure" <t>, /ja "Provoke" <t>, /p Pulling!  Put /wait 2 on a line of its own (or <wait 2> at the end of a line) to hold the rest for 2 seconds. Drag a macro onto a hotbar to use it.');
            return;
        end
        W.heading('Macro ' .. V.macro, ew);
        imgui.PushItemWidth(ew);
        imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
        imgui.InputTextWithHint('##mname', 'Name', V.mName, 32);
        if imgui.IsItemDeactivatedAfterEdit() then saveMacro(); end
        imgui.InputTextMultiline('##mtext', V.mText, 2048, { ew, math.max(120 * s, h - 150 * s) });
        if imgui.IsItemDeactivatedAfterEdit() then saveMacro(); end
        imgui.PopStyleColor(1);
        imgui.PopItemWidth();
        imgui.Dummy({ 1, 4 * s });
        if W.button('##mrun', 'Run', 90 * s) then saveMacro(); game.runMacro(V.mText[1]); end
        imgui.SameLine(0, 8 * s);
        if W.button('##msave', 'Save', 90 * s) then saveMacro(); end
        imgui.SameLine(0, 8 * s);
        if W.button('##mdel', 'Clear', 90 * s) then V.mName[1], V.mText[1] = '', ''; saveMacro(); end
    end);
    imgui.EndChild();
    if not ok then error(err, 0); end
end

-- ---------------------------------------------------------------- the window

local function draw(win)
    local s = win.s;
    local K, me = known();
    local cats = categories(K);
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = imgui.GetCursorScreenPos();
    local query = (V.search[1] or ''):lower();
    local footH = 40 * s;
    local bodyH = win.h - footH;

    -- the categories, in gold small capitals
    local sideW = 190 * s;
    imgui.SetCursorScreenPos({ x0, y0 });
    imgui.BeginChild('##cats', { sideW, bodyH }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground);
    local ok, err = pcall(function ()
        for _, c in ipairs(cats) do
            local rw, rh = sideW - 12 * s, 30 * s;
            local x, y, hover = W.hit('##cat' .. c.id, rw, rh);
            local d = imgui.GetWindowDrawList();
            local on = c.id == V.cat and query == '';
            local empty = c.list and #c.list == 0;
            if on then
                d:AddRectFilledMultiColor({ x, y }, { x + rw, y + rh }, theme.u32({ 0.62, 0.45, 0.22 }, 0.75),
                    theme.u32({ 0.62, 0.45, 0.22 }, 0), theme.u32({ 0.62, 0.45, 0.22 }, 0), theme.u32({ 0.62, 0.45, 0.22 }, 0.75));
            elseif hover then
                d:AddRectFilledMultiColor({ x, y }, { x + rw, y + rh }, theme.u32({ 1, 1, 1 }, 0.10),
                    theme.u32({ 1, 1, 1 }, 0), theme.u32({ 1, 1, 1 }, 0), theme.u32({ 1, 1, 1 }, 0.10));
            end
            local col = empty and { 0.55, 0.50, 0.42, 0.8 } or (on and { 1.00, 0.93, 0.78, 1 } or theme.C.gold);
            W.label(d, x + 8 * s, y + 4 * s, c.label, 18, col);
            if imgui.IsItemClicked(0) then V.cat = c.id; V.search[1] = ''; V.jobFilter = 0; end
        end
    end);
    imgui.EndChild();
    if not ok then error(err, 0); end
    dl:AddLine({ x0 + sideW, y0 }, { x0 + sideW, y0 + bodyH }, theme.u32(theme.C.rule, 0.8), 1 * s);

    -- the header bar: the category's name, and the search box
    local cx = x0 + sideW + 10 * s;
    local cw = win.w - sideW - 14 * s;
    local cat;
    for _, c in ipairs(cats) do if c.id == V.cat then cat = c; end end
    cat = cat or cats[1];
    local hh = 38 * s;
    dl:AddRectFilledMultiColor({ cx, y0 }, { cx + cw, y0 + hh }, theme.u32({ 0.20, 0.20, 0.20 }, 0.95),
        theme.u32({ 0.20, 0.20, 0.20 }, 0.95), theme.u32({ 0.12, 0.12, 0.12 }, 0.95), theme.u32({ 0.12, 0.12, 0.12 }, 0.95));
    dl:AddLine({ cx, y0 + hh }, { cx + cw, y0 + hh }, theme.u32({ 0, 0, 0 }, 0.6), 1 * s);
    W.label(dl, cx + 12 * s, y0 + 8 * s, query ~= '' and 'Search' or cat.label, 20, theme.C.title);
    local sw = math.min(220 * s, cw * 0.4);
    imgui.SetCursorScreenPos({ cx + cw - sw - 8 * s, y0 + (hh - 24 * s) / 2 });
    imgui.PushItemWidth(sw);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.InputTextWithHint('##asearch', 'Search all actions', V.search, 48);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    query = (V.search[1] or ''):lower();

    -- the actions
    local about = query ~= '' and 'Everything you know by that name.' or (ABOUT[cat.id] or (cat.magic and 'Spells you know for your jobs.' or ''));
    W.text(dl, cx + 12 * s, y0 + hh + 8 * s, about, theme.C.text, 14);
    local top = y0 + hh + 36 * s;
    imgui.SetCursorScreenPos({ cx, top });
    local listH = bodyH - (top - y0);
    imgui.BeginChild('##acts', { cw, listH }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground);
    ok, err = pcall(function ()
        local w = cw - 14 * s;
        if query ~= '' then
            local found = 0;
            for _, c in ipairs(cats) do
                if c.list then
                    local hits = {};
                    for _, a in ipairs(c.list) do
                        if a.name:lower():find(query, 1, true) then hits[#hits + 1] = a; end
                    end
                    if #hits > 0 then
                        W.heading(c.label, w);
                        lay(hits, w, me);
                        found = found + #hits;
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
        local list = cat.list or {};
        -- magic: whose spells (main job, support job, both)
        if cat.magic and me and me.sub > 0 then
            local jobsHere = {};
            for _, a in ipairs(list) do jobsHere[a.job or 0] = true; end
            if jobsHere[me.job] and jobsHere[me.sub] then
                local labels = { 'Both', game.job(me.job), game.job(me.sub) };
                local pick = V.jobFilter == me.job and 2 or (V.jobFilter == me.sub and 3 or 1);
                pick = W.segmented('##jf', labels, pick, math.min(w, 300 * s));
                V.jobFilter = (pick == 2 and me.job) or (pick == 3 and me.sub) or 0;
            end
        end
        local shown = {};
        for _, a in ipairs(list) do
            if V.jobFilter == 0 or not cat.magic or a.job == V.jobFilter then shown[#shown + 1] = a; end
        end
        lay(shown, w, me, cat.id == 'general' and function (a) return a.text; end or nil);
        if #shown == 0 then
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
    for _, hint in ipairs({ 'Click: use   ·   Drag: onto a hotbar   ·   Hover: what it does',
        'Click: use   ·   Drag: onto a hotbar', 'Click: use' }) do
        if W.measure(hint, 14) <= room then W.text(dl, hx, fy + 11 * s, hint, theme.C.dim, 14); break; end
    end
    imgui.SetCursorScreenPos({ x0 + win.w - bw - 8 * s, fy + 8 * s });
    local pick = W.segmented('##mode', { 'Tiles', 'List' }, V.mode == 'list' and 2 or 1, bw);
    V.mode = pick == 2 and 'list' or 'grid';
    W.textRight(dl, x0 + win.w - bw - 18 * s, fy + 11 * s, 'DISPLAY MODE', theme.C.orange, 15, 'number');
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

return { id = 'actions', title = 'Actions & Traits', w = 860, h = 640, x = 0.30, y = 0.12, resizable = true,
    minW = 620, minH = 400, draw = draw, titleRight = levelRight };
