--[[
* xifui - Actions: what your jobs can do, in three tabs (abilities, weapon skills, magic). Click one to use
* it on your target (or yourself, when it can only be used on you); drag one onto a hotbar.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');

local V = { tab = 1, cache = nil, at = 0, key = '' };
local TABS = { 'Abilities', 'Weapon Skills', 'Magic' };

-- The lists change with your jobs and levels: read them again when those change, or every few seconds.
local function lists()
    local me = game.me();
    local key = me and ('%d/%d/%d/%d'):format(me.job, me.level, me.sub, me.subLevel) or '';
    local now = os.clock();
    if not V.cache or key ~= V.key or now - V.at > 5 then
        V.cache = { game.abilities(), game.weaponSkills(), game.spells() };
        V.key, V.at = key, now;
    end
    return V.cache;
end

local fmtTime = W.fmtTime;

local function actionTip(a)
    local lines = { { a.name, theme.C.title, 16, true } };
    local facts = {};
    if a.kind == 'ma' then
        facts[#facts + 1] = game.SPELL_TYPES[a.type] or 'Magic';
        if a.mp and a.mp > 0 then facts[#facts + 1] = a.mp .. ' MP'; end
        if a.cast and a.cast > 0 then facts[#facts + 1] = ('Cast %.1fs'):format(a.cast); end
        if a.recastDelay and a.recastDelay > 0 then facts[#facts + 1] = ('Recast %ss'):format(fmtTime(a.recastDelay)); end
    elseif a.kind == 'ws' then
        facts[#facts + 1] = 'Weapon skill  ·  1000 TP';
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

local function row(a, w, me)
    local s = theme.s;
    local h = 40 * s;
    local x, y, hover, down = W.hit('##a' .. a.kind .. a.id, w, h);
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
    local right = '';
    if a.kind == 'ma' then right = (a.mp or 0) > 0 and (a.mp .. ' MP') or '';
    elseif a.tp and a.tp > 0 then right = a.tp .. ' TP'; end
    if a.level and a.level > 0 then right = ('Lv.%d   %s'):format(a.level, right); end
    W.textRight(dl, x + w - 10 * s, y + h / 2 - 8 * s, right, theme.C.dim, 13);
    W.dragSource({ kind = a.kind, id = a.id, name = a.name, element = a.element });
    if hover and not W.drag then actionTip(a); end
    if imgui.IsItemDeactivated() and hover and not W.drag and not W.lastDropped then
        game.use(a);
    end
end

local function draw(win)
    local s = win.s;
    local L = lists();
    local labels = {};
    for i, t in ipairs(TABS) do labels[i] = ('%s (%d)'):format(t, #L[i]); end
    V.tab = W.tabs('##acts', labels, V.tab, win.w - 4 * s);
    imgui.Dummy({ 1, 6 * s });
    local _, gy = imgui.GetCursorScreenPos();
    imgui.BeginChild('##list', { win.w, win.h - (gy - win.y) }, ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground);
    local okList, errList = pcall(function ()
    local me = game.me();
    local list = L[V.tab];
    local w = win.w - 14 * s;
    if #list == 0 then
        imgui.TextColored(theme.C.dim, V.tab == 3 and 'No spells for your jobs.' or 'Nothing here for your jobs.');
    end
    local lastType;
    for _, a in ipairs(list) do
        local group = a.kind == 'ma' and game.SPELL_TYPES[a.type] or (a.kind == 'pet' and 'Pet Commands' or nil);
        if group and group ~= lastType then
            if lastType then imgui.Dummy({ 1, 4 * s }); end
            W.heading(group, w);
            lastType = group;
        end
        row(a, w, me);
    end
    end);
    imgui.EndChild();
    if not okList then error(errList, 0); end
end

return { id = 'actions', title = 'Actions & Traits', w = 460, h = 600, x = 0.36, y = 0.14, resizable = true,
    minW = 340, minH = 300, draw = draw };
