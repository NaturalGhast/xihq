--[[
* xifui - the interface themes: FFXIV's own (Dark, Light, Classic FF and the Clear ones) and yours.
*
* Each built-in theme is FFXIV's textures for it, when imported (the importer brings every theme the client
* has, theme.lua draws with the chosen one's), and a set of colours: the drawn look's (when not imported, or
* FFXIV's look off) and the text's in windows. HUD elements drawn over the world (bars, party list, target)
* keep the Dark theme's text colours so they stay readable on any theme.
*
* Your themes (settings.ui.xiv_themes) are one of those with colours of your own: accent, window background,
* text and the bars. And, if you like, pictures of your own for pieces: PNGs in
* Ashita\config\addons\xifui\themes\<name>\, each named as the imported piece it replaces (xiv\tex\<name>.png).
--]]

local M = {};

-- The built-in themes, in FFXIV's order. pal: its colours, over the Dark theme's (theme.C).
M.BUILTIN = {
    { id = 'dark', name = 'Dark', pal = {} },
    { id = 'light', name = 'Light', pal = {
        bg = { 0.87, 0.82, 0.73, 0.96 }, bgDark = { 0.80, 0.75, 0.66, 0.97 },
        text = { 0.16, 0.12, 0.08, 1 }, dim = { 0.40, 0.34, 0.27, 1 }, title = { 0.10, 0.07, 0.04, 1 },
        head = { 0.22, 0.17, 0.12, 1 }, gold = { 0.55, 0.40, 0.20, 1 }, accent = { 0.70, 0.45, 0.10, 1 },
        line = { 0.50, 0.40, 0.28, 0.85 }, rule = { 0.35, 0.28, 0.20, 0.45 }, hover = { 0, 0, 0, 0.07 },
        select = { 0.75, 0.50, 0.15, 0.20 }, good = { 0.20, 0.55, 0.15, 1 }, bad = { 0.75, 0.20, 0.15, 1 },
        orange = { 0.85, 0.45, 0.05, 1 },
    } },
    { id = 'classic', name = 'Classic FF', pal = {
        bg = { 0.08, 0.10, 0.42, 0.95 }, bgDark = { 0.04, 0.05, 0.25, 0.97 },
        text = { 1, 1, 1, 1 }, dim = { 0.75, 0.78, 0.90, 1 }, title = { 1, 1, 1, 1 }, head = { 0.90, 0.92, 1, 1 },
        gold = { 0.85, 0.87, 0.95, 1 }, accent = { 1, 1, 0.75, 1 }, line = { 0.85, 0.88, 1, 0.95 },
        rule = { 0.85, 0.88, 1, 0.5 }, hover = { 1, 1, 1, 0.10 }, select = { 0.55, 0.65, 1, 0.25 },
    } },
    { id = 'clearblue', name = 'Clear Blue', pal = {
        bg = { 0.08, 0.12, 0.25, 0.80 }, bgDark = { 0.04, 0.07, 0.16, 0.88 }, line = { 0.45, 0.60, 0.85, 0.8 },
        gold = { 0.62, 0.75, 0.95, 1 }, accent = { 0.70, 0.85, 1, 1 }, rule = { 0.70, 0.80, 0.95, 0.45 },
        select = { 0.45, 0.65, 1, 0.2 }, dim = { 0.65, 0.70, 0.80, 1 },
    } },
    { id = 'clearwhite', name = 'Clear White', pal = {
        bg = { 0.82, 0.83, 0.86, 0.82 }, bgDark = { 0.72, 0.73, 0.77, 0.90 },
        text = { 0.10, 0.11, 0.13, 1 }, dim = { 0.32, 0.34, 0.38, 1 }, title = { 0.05, 0.05, 0.07, 1 },
        head = { 0.15, 0.16, 0.18, 1 }, gold = { 0.35, 0.38, 0.45, 1 }, accent = { 0.20, 0.40, 0.75, 1 },
        line = { 0.45, 0.47, 0.52, 0.85 }, rule = { 0.25, 0.27, 0.30, 0.45 }, hover = { 0, 0, 0, 0.07 },
        select = { 0.20, 0.40, 0.75, 0.18 }, good = { 0.15, 0.50, 0.15, 1 }, bad = { 0.70, 0.15, 0.12, 1 },
        orange = { 0.80, 0.40, 0.05, 1 },
    } },
    { id = 'cleargreen', name = 'Clear Green', pal = {
        bg = { 0.07, 0.18, 0.07, 0.80 }, bgDark = { 0.04, 0.11, 0.04, 0.88 }, line = { 0.40, 0.70, 0.35, 0.8 },
        gold = { 0.62, 0.85, 0.50, 1 }, accent = { 0.80, 1, 0.60, 1 }, rule = { 0.65, 0.85, 0.55, 0.45 },
        select = { 0.50, 0.90, 0.40, 0.2 }, dim = { 0.65, 0.75, 0.62, 1 },
    } },
    { id = 'clearblack', name = 'Clear Black', pal = {
        bg = { 0.10, 0.11, 0.13, 0.80 }, bgDark = { 0.05, 0.06, 0.07, 0.88 }, line = { 0.45, 0.47, 0.52, 0.8 },
        gold = { 0.75, 0.77, 0.82, 1 }, accent = { 0.95, 0.95, 1, 1 }, rule = { 0.75, 0.77, 0.82, 0.45 },
        select = { 1, 1, 1, 0.15 },
    } },
    { id = 'clearpink', name = 'Clear Pink', pal = {
        bg = { 0.32, 0.10, 0.24, 0.80 }, bgDark = { 0.20, 0.06, 0.15, 0.88 }, line = { 0.90, 0.50, 0.75, 0.8 },
        gold = { 1, 0.70, 0.88, 1 }, accent = { 1, 0.80, 0.92, 1 }, rule = { 0.95, 0.70, 0.85, 0.45 },
        select = { 1, 0.55, 0.85, 0.22 }, dim = { 0.80, 0.66, 0.75, 1 },
    } },
};

-- What your themes can change, in the order the settings show them. hud: the HUD takes it too.
M.EDITABLE = {
    { 'accent', 'Accent', hud = true },
    { 'bg', 'Window background' },
    { 'text', 'Text', hud = true },
    { 'hp', 'HP bar', hud = true },
    { 'mp', 'MP bar', hud = true },
    { 'tp', 'TP bar', hud = true },
};

local function copy(c) return { c[1], c[2], c[3], c[4] or 1 }; end

function M.builtin(id)
    for _, b in ipairs(M.BUILTIN) do if b.id == id then return b; end end
    return nil;
end

---A theme name made safe as a folder name: letters, digits, spaces, - and _; at most 32.
function M.cleanName(n)
    n = tostring(n or ''):gsub('[^%w %-_]', ''):gsub('^%s+', ''):gsub('%s+$', '');
    return n:sub(1, 32);
end

---Your themes: settings.ui.xiv_themes, a list of { name, base, colours = { key = { r, g, b, a } } }.
function M.list(S)
    local l = S and rawget(S, 'xiv_themes');
    return type(l) == 'table' and l or {};
end

function M.user(S, name)
    for _, t in ipairs(M.list(S)) do if type(t) == 'table' and t.name == name then return t; end end
    return nil;
end

---The chosen theme (settings.ui.xiv_theme: a built-in's id, or 'user:<name>'): its built-in and yours.
function M.resolve(S)
    local id = tostring(S and rawget(S, 'xiv_theme') or 'dark');
    local name = id:match('^user:(.+)$');
    local mine = name and M.user(S, name);
    local base = M.builtin(mine and mine.base or id) or M.BUILTIN[1];
    return base, mine;
end

---The colours for windows and for the HUD: dark's, then the built-in's, then yours.
function M.palettes(dark, base, mine)
    local win, hud = {}, {};
    for k, v in pairs(dark) do win[k], hud[k] = copy(v), copy(v); end
    for k, v in pairs(base.pal or {}) do win[k] = copy(v); end
    local cols = mine and type(mine.colours) == 'table' and mine.colours or {};
    for _, e in ipairs(M.EDITABLE) do
        local c = cols[e[1]];
        if type(c) == 'table' and tonumber(c[1]) then
            win[e[1]] = copy(c);
            if e.hud then hud[e[1]] = copy(c); end
        end
    end
    return win, hud;
end

---The key that says when the theme must be applied again (the choice, or your theme's colours changed).
local function keyOf(S, base, mine)
    local parts = { tostring(S and rawget(S, 'xiv_theme')), base.id };
    if mine then
        parts[#parts + 1] = mine.name;
        for _, e in ipairs(M.EDITABLE) do
            local c = type(mine.colours) == 'table' and mine.colours[e[1]];
            if type(c) == 'table' then parts[#parts + 1] = ('%.3f,%.3f,%.3f,%.3f'):format(c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 1); end
        end
    end
    return table.concat(parts, '|');
end

---Applies the chosen theme to theme.lua when it changed (cheap to call every frame).
function M.sync(S, force)
    local theme = require('modules.ui.theme');
    local base, mine = M.resolve(S);
    local key = keyOf(S, base, mine);
    if key == M.applied and not force then return; end
    M.applied = key;
    local win, hud = M.palettes(theme.DARK, base, mine);
    theme.setTheme(base.id, mine and mine.name or nil, win, hud);
end

---The picker's choices: { id, label } for each built-in and each of yours. imported: the ids whose textures
---are imported (others draw in their colours).
function M.choices(S, imported)
    local out = {};
    for _, b in ipairs(M.BUILTIN) do
        local tag = (imported and not imported[b.id]) and ' (colours only)' or '';
        out[#out + 1] = { b.id, b.name .. tag };
    end
    for _, t in ipairs(M.list(S)) do
        if type(t) == 'table' and t.name then out[#out + 1] = { 'user:' .. t.name, t.name .. ' (yours)' }; end
    end
    return out;
end

---The chosen theme's name, as the picker shows it.
function M.label(S)
    local base, mine = M.resolve(S);
    if mine then return mine.name .. ' (yours)'; end
    return base.name;
end

---A new theme of yours, based on the chosen one (with its colours, if it is yours), chosen. Returns it.
function M.create(S, name)
    local base, mine = M.resolve(S);
    local list = rawget(S, 'xiv_themes');
    if type(list) ~= 'table' then list = {}; S.xiv_themes = list; end
    name = M.cleanName(name);
    if name == '' then name = 'My theme'; end
    local n, try = 1, name;
    while M.user(S, try) do n = n + 1; try = ('%s %d'):format(name, n); end
    local cols = {};
    if mine and type(mine.colours) == 'table' then for k, v in pairs(mine.colours) do cols[k] = copy(v); end end
    local t = { name = try, base = base.id, colours = cols };
    list[#list + 1] = t;
    S.xiv_theme = 'user:' .. try;
    return t;
end

---Removes one of your themes (the chosen one goes back to its built-in).
function M.remove(S, name)
    local list = M.list(S);
    for i = #list, 1, -1 do
        if type(list[i]) == 'table' and list[i].name == name then
            if rawget(S, 'xiv_theme') == 'user:' .. name then S.xiv_theme = list[i].base or 'dark'; end
            table.remove(list, i);
        end
    end
end

---Renames one of yours (the choice follows). Returns the name it got, or nil when taken or empty.
function M.rename(S, t, name)
    name = M.cleanName(name);
    if name == '' or name == t.name then return nil; end
    if M.user(S, name) then return nil; end
    if rawget(S, 'xiv_theme') == 'user:' .. t.name then S.xiv_theme = 'user:' .. name; end
    t.name = name;
    return name;
end

---Your theme's colour for a key: its own, else what its built-in gives.
function M.colourOf(t, key)
    local c = type(t.colours) == 'table' and t.colours[key];
    if type(c) == 'table' then return copy(c); end
    local theme = require('modules.ui.theme');
    local b = M.builtin(t.base) or M.BUILTIN[1];
    return copy((b.pal or {})[key] or theme.DARK[key] or { 1, 1, 1, 1 });
end

return M;
