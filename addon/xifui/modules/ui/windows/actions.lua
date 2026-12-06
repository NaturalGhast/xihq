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

local V = { cat = 'ja', jobFilter = 0, search = { '' }, cache = nil, at = 0, key = '',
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
    if not right then
        right = '';
        if a.kind == 'ma' then
            right = (a.mp or 0) > 0 and (a.mp .. ' MP') or '';
            if a.job then right = ('%s %d   %s'):format(game.job(a.job), a.level or 0, right); end
        elseif a.tp and a.tp > 0 then right = a.tp .. ' TP'; end
    end
    W.textRight(dl, x + w - 10 * s, y + h / 2 - 8 * s, right, theme.C.dim, 13);
    W.dragSource({ kind = a.kind, id = a.id, name = a.name, element = a.element, text = a.kind == 'cmd' and a.text or nil });
    if hover and not W.drag then actionTip(a); end
    local used = imgui.IsItemDeactivated() and hover and not W.drag and not W.lastDropped;
    if used then game.use(a); end
    return hover, used;
end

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

    -- your jobs, and the search box
    if me then
        local jobs = ('%s Lv.%d'):format(game.JOB_NAMES[me.job] or game.job(me.job), me.level);
        if me.sub > 0 then jobs = jobs .. ('  /  %s Lv.%d'):format(game.job(me.sub), me.subLevel); end
        W.text(dl, x0, y0 + 4 * s, jobs, theme.C.gold, 15, true);
    end
    imgui.SetCursorScreenPos({ x0 + win.w - 230 * s, y0 });
    imgui.PushItemWidth(224 * s);
    imgui.PushStyleColor(ImGuiCol_FrameBg, { 0.05, 0.05, 0.05, 0.85 });
    imgui.InputTextWithHint('##asearch', 'Search all actions', V.search, 48);
    imgui.PopStyleColor(1);
    imgui.PopItemWidth();
    local query = (V.search[1] or ''):lower();
    local top = y0 + 36 * s;
    theme.rule(dl, x0, x0 + win.w - 4 * s, top - 6 * s);
    local bodyH = win.h - (top - win.y);

    -- the categories
    local sideW = 170 * s;
    imgui.SetCursorScreenPos({ x0, top });
    imgui.BeginChild('##cats', { sideW, bodyH }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground);
    local ok, err = pcall(function ()
        for _, c in ipairs(cats) do
            local x, y, hover = W.hit('##cat' .. c.id, sideW - 8 * s, 32 * s);
            local d = imgui.GetWindowDrawList();
            local on = c.id == V.cat and query == '';
            if on then
                if not theme.piece(d, theme.P.rowSelect, x, y, x + sideW - 8 * s, y + 32 * s) then
                    d:AddRectFilled({ x, y }, { x + sideW - 8 * s, y + 32 * s }, theme.u32(theme.C.select), 4 * s);
                end
                d:AddRectFilled({ x, y + 4 * s }, { x + 3 * s, y + 28 * s }, theme.u32(theme.C.accent), 1);
            elseif hover then
                d:AddRectFilled({ x, y }, { x + sideW - 8 * s, y + 32 * s }, theme.u32(theme.C.hover), 4 * s);
            end
            W.text(d, x + 12 * s, y + 7 * s, c.label, on and theme.C.title or (hover and theme.C.text or theme.C.dim), 14, on);
            if c.list then W.textRight(d, x + sideW - 16 * s, y + 8 * s, tostring(#c.list), theme.C.dim, 12); end
            if imgui.IsItemClicked(0) then V.cat = c.id; V.search[1] = ''; V.jobFilter = 0; end
        end
    end);
    imgui.EndChild();
    if not ok then error(err, 0); end

    -- the actions
    imgui.SetCursorScreenPos({ x0 + sideW + 8 * s, top });
    local listW = win.w - sideW - 12 * s;
    imgui.BeginChild('##acts', { listW, bodyH }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground);
    ok, err = pcall(function ()
        local w = listW - 14 * s;
        if query ~= '' then
            local found = 0;
            for _, c in ipairs(cats) do
                if c.list then
                    local shown = false;
                    for _, a in ipairs(c.list) do
                        if a.name:lower():find(query, 1, true) then
                            if not shown then W.heading(c.label, w); shown = true; end
                            row(a, w, me);
                            found = found + 1;
                        end
                    end
                end
            end
            if found == 0 then imgui.TextColored(theme.C.dim, 'Nothing by that name.'); end
            return;
        end
        local cat;
        for _, c in ipairs(cats) do if c.id == V.cat then cat = c; end end
        cat = cat or cats[1];
        if cat.id == 'macros' then macros(w, bodyH - 8 * s); return; end
        local list = cat.list or {};
        -- magic: whose spells (main job, support job, both)
        if cat.magic and me and me.sub > 0 then
            local jobsHere = {};
            for _, a in ipairs(list) do jobsHere[a.job or 0] = true; end
            if jobsHere[me.job] and jobsHere[me.sub] then
                local labels = { 'Both', game.job(me.job), game.job(me.sub) };
                local pick = V.jobFilter == me.job and 2 or (V.jobFilter == me.sub and 3 or 1);
                pick = W.tabs('##jf', labels, pick, w);
                V.jobFilter = (pick == 2 and me.job) or (pick == 3 and me.sub) or 0;
                imgui.Dummy({ 1, 4 * s });
            end
        end
        local n = 0;
        for _, a in ipairs(list) do
            if V.jobFilter == 0 or not cat.magic or a.job == V.jobFilter then
                row(a, w, me, cat.id == 'general' and a.text or nil);
                n = n + 1;
            end
        end
        if n == 0 then imgui.TextColored(theme.C.dim, 'Nothing here for your jobs.'); end
    end);
    imgui.EndChild();
    if not ok then error(err, 0); end
end

return { id = 'actions', title = 'Actions & Traits', w = 720, h = 640, x = 0.30, y = 0.12, resizable = true,
    minW = 560, minH = 380, draw = draw };
