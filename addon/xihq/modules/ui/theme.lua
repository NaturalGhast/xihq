--[[
* XIHQ - the look: FFXIV's interface pieces, when they have been imported from your own FFXIV client
* (tools\import-xiv.ps1 puts them in Ashita\config\addons\xihq\xiv), and a drawn look in the same colours
* when they haven't. XIHQ itself carries no FFXIV files.
*
* A piece is a rectangle of a texture, as FFXIV's own interface files cut them (parts.lua lists them by
* interface, part list and index). Coordinates there are for 100% size; the textures are the high
* resolution ones, twice that.
*
* Themes (themes.lua): FFXIV's Dark is in xiv\tex; its other themes' versions of the themed textures in
* xiv\tex\<theme> (themes.lua there lists them). setTheme picks one, and its colours (M.C, changed in place);
* a theme of yours can put its own pictures in front (Ashita\config\addons\xihq\themes\<name>\<piece>.png).
--]]

local imgui = require('imgui');
local gfx   = require('modules.ui.gfx');
local xivfont = require('modules.ui.xivfont');

-- imported: FFXIV's pieces are there. look: drawn with them (settings.xiv_look; off: the drawn look in
-- FFXIV's colours, even when imported). ready: both, what every piece below goes by.
local M = { ready = false, imported = false, look = true, s = 1, themeId = 'dark' };

-- FFXIV's dark theme colours.
M.C = {
    text     = { 0.93, 0.91, 0.86, 1 },
    dim      = { 0.62, 0.60, 0.56, 1 },
    title    = { 1.00, 0.97, 0.90, 1 },
    gold     = { 0.80, 0.68, 0.46, 1 },
    accent   = { 1.00, 0.84, 0.54, 1 },
    good     = { 0.55, 0.85, 0.45, 1 },
    bad      = { 0.95, 0.40, 0.35, 1 },
    bg       = { 0.11, 0.11, 0.11, 0.94 },
    bgDark   = { 0.06, 0.06, 0.06, 0.96 },
    line     = { 0.55, 0.48, 0.36, 0.85 },
    hover    = { 1.00, 1.00, 1.00, 0.07 },
    select   = { 1.00, 0.82, 0.45, 0.16 },
    hp       = { 0.47, 0.82, 0.39, 1 },
    mp       = { 0.86, 0.43, 0.66, 1 },
    tp       = { 0.36, 0.67, 0.93, 1 },
    expTrack = { 0.11, 0.19, 0.33, 0.88 },  -- the EXP bar's part still to earn: a dark, muted blue
    cast     = { 0.98, 0.75, 0.32, 1 },
    enemy    = { 0.93, 0.36, 0.32, 1 },
    npc      = { 0.55, 0.85, 0.55, 1 },
    player   = { 0.62, 0.80, 1.00, 1 },
    head     = { 0.87, 0.84, 0.77, 1 },     -- section headings
    rule     = { 0.80, 0.76, 0.68, 0.45 },  -- the thin lines under headings and the title bar
    orange   = { 1.00, 0.62, 0.20, 1 },     -- tick boxes, counters
    phys     = { 0.60, 0.80, 0.28, 1 },     -- strength, dexterity, vitality, agility
    mental   = { 0.86, 0.52, 0.76, 1 },     -- intelligence, mind, charisma
};

-- Where FFXIV keeps the pieces XIHQ draws with: { interface, part list, index }.
local P = {
    window      = { 'Inventory', 2 },          -- a window: 3x3 pieces (title bar on top)
    windowFocus = { 'Inventory', 3 },
    close       = { 'Inventory', 4, 1 },
    button      = { 'Inventory', 6, 1 },
    tab         = { 'Inventory', 1, 1 },
    tabOn       = { 'Inventory', 1, 2 },
    panel       = { 'ContextMenu', 1 },        -- tooltips and menus: 3x3
    rowHover    = { 'ContextMenu', 4, 1 },
    rowSelect   = { 'ContextMenu', 4, 2 },
    gaugeFrame  = { 'Parameter', 1, 1 },
    gaugeFill   = { 'Parameter', 1, 3 },       -- grey: tinted to the bar's colour
    gaugeTrack  = { 'Parameter', 1, 6 },
    slot        = { 'ActionBar', 3, 2 },       -- an empty action/item slot
    slotFrame   = { 'ActionBar', 3, 1 },       -- the frame laid over an icon
    dropdown    = { 'HudLayout', 9, 1 },       -- a dropdown's field (round ends kept, the middle stretched)
    dropArrow   = { 'HudLayout', 9, 2 },       -- the small arrow on it (pointing down)
    list        = { 'HudLayout', 10, 1 },      -- a dropdown's open list
    listItem    = { 'HudLayout', 7, 1 },       -- a row in it, lit
    gear        = { 'HudLayout', 13, 1 },      -- the round gear button (19: lit)
    numButton   = { 'HudLayout', 14, 1 },      -- HUD Layout's numbered buttons (2: the one chosen)
    check       = { 'ActionMenu', 19, 1 },     -- a tick box, off (20: on)
    checkOn     = { 'ActionMenu', 20, 1 },
    emptySlot   = { 'Character', 10, 22 },     -- an empty item or gear cell: sunk in, a light lip below
};
M.P = P;

-- the Dark theme's colours, kept: the other themes are made from them (themes.lua)
M.DARK = {};
for k, v in pairs(M.C) do M.DARK[k] = { v[1], v[2], v[3], v[4] }; end

local root;
local parts, sizes;
local themeTex = {};      -- imported themes: id -> { [texture] = size } (the base one: sizes itself)
local baseTheme = 'dark'; -- the theme in xiv\tex
local userDir;            -- your theme's folder of pictures (nil: none)
local userPics = {};      -- texture -> { path, canvas w, canvas h } or false
local winPal, hudPal;     -- the chosen theme's colours for windows and for the HUD

---Whether the chosen theme's textures are there (else it is drawn in its colours).
local function themeHere() return M.themeId == baseTheme or themeTex[M.themeId] ~= nil; end
local function setReady() M.ready = M.imported and M.look and themeHere(); end

---Loads what has been imported (again after an import: the old textures are let go).
function M.init()
    root = AshitaCore:GetInstallPath() .. 'config\\addons\\xihq\\xiv\\';
    if gfx.forget then gfx.forget(root); end
    local okP, p = pcall(dofile, root .. 'parts.lua');
    local okT, t = pcall(dofile, root .. 'textures.lua');
    if okP and type(p) == 'table' and okT and type(t) == 'table' then
        parts, sizes = p.addons, t;
        M.imported = true;
    else
        parts, sizes, M.imported = nil, nil, false;
    end
    -- the themes imported (an import from before themes: only the one in tex, Dark)
    themeTex, baseTheme, userPics = {}, 'dark', {};
    local okH, th = pcall(dofile, root .. 'themes.lua');
    if M.imported and okH and type(th) == 'table' then
        baseTheme = th.base or 'dark';
        for _, e in ipairs(th.list or {}) do
            if type(e) == 'table' and e.id and e.id ~= baseTheme then themeTex[e.id] = e.tex or {}; end
        end
    end
    if gfx.forget then gfx.forget(AshitaCore:GetInstallPath() .. 'config\\addons\\xihq\\themes\\'); end
    setReady();
    local function font(file)
        if not ashita.fs.exists(file) then return nil; end
        return require('modules.ui.fonts').add(file, 32);   -- removed at unload
    end
    xivfont.init(root);
    pcall(function () require('modules.ui.padglyph').init(root); end);   -- XIV's controller badges
    -- Segoe UI, or under Wine/Proton the Linux system's own sans (lib/sysfonts.lua).
    if not M.font then
        local regular, bold = require('lib.sysfonts').find(ashita.fs.exists);
        -- each font's fallbacks (♪ ★ and such, Japanese) merged before the next font is added: a merge with
        -- no target goes into the font added last
        local fb = require('modules.ui.fontfallback');
        M.font = regular and font(regular) or nil;
        pcall(fb.add, M.font);
        M.fontBold = M.fontBold or (bold and bold ~= regular and font(bold)) or M.font;
        pcall(fb.add, M.fontBold);
        pcall(fb.load);   -- the fallbacks as fonts of their own, for text in runs (Ashita can't merge them)
    end
end

---FFXIV's look on or off (settings.xiv_look). Takes effect at once: every piece goes by M.ready.
function M.useLook(on)
    M.look = on ~= false;
    setReady();
end

---The themes whose textures are imported: { [id] = true }.
function M.importedThemes()
    local out = {};
    if M.imported then
        out[baseTheme] = true;
        for id in pairs(themeTex) do out[id] = true; end
    end
    return out;
end

local function setColours(pal)
    if not pal then return; end
    for k, v in pairs(pal) do
        local c = M.C[k];
        if c then c[1], c[2], c[3], c[4] = v[1], v[2], v[3], v[4]; else M.C[k] = { v[1], v[2], v[3], v[4] }; end
    end
end

---Picks the theme (themes.lua's sync calls this): a built-in's id for the textures, your theme's name for its
---own pictures (nil: none), and the colours for windows and for the HUD. Takes effect at once.
function M.setTheme(id, user, win, hud)
    M.themeId = id or 'dark';
    local dir = user and (AshitaCore:GetInstallPath() .. 'config\\addons\\xihq\\themes\\' .. user .. '\\') or nil;
    if dir ~= userDir then userDir, userPics = dir, {}; end
    winPal, hudPal = win, hud;
    setColours(win);
    setReady();
end

---Windows in the theme's colours, or (on) the HUD's: drawn over the world, its text stays readable on any theme.
function M.forHud(on)
    setColours(on and hudPal or winPal);
end

-- A PNG's size, from its header.
local function pngSize(path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local h = f:read(24);
    f:close();
    if not h or #h < 24 or h:sub(2, 4) ~= 'PNG' then return nil; end
    local function be(i) return ((h:byte(i) * 256 + h:byte(i + 1)) * 256 + h:byte(i + 2)) * 256 + h:byte(i + 3); end
    return be(17), be(21);
end
M.pngSize = pngSize;

-- Your theme's picture for a texture: { path, w, h } or false.
local function userPic(name)
    if not userDir then return false; end
    local u = userPics[name];
    if u ~= nil then return u; end
    local path = userDir .. name .. '.png';
    local w, h = pngSize(path);
    u = (w and h and w > 0 and h > 0) and { path, w, h } or false;
    userPics[name] = u;
    return u;
end

-- (ImGui reads the colour as it's asked: one table serves every call; colours are asked thousands of times a frame)
local RGBA, WHITE = { 0, 0, 0, 1 }, { 1, 1, 1, 1 };

-- Colours packed in Lua (M.luaU32, /xihq debug colours): each was a call into ImGui through Ashita's bindings,
-- hundreds a frame. ImGui's GetColorU32 of an RGBA multiplies its alpha by the style alpha, so XIHQ keeps that
-- itself: the frame's (M.frame) and what XIHQ pushes (M.pushAlpha / M.popAlpha: the cross hotbar's transparency,
-- the gains pop-ups, the menu-gap hint). Anything else in charge of GetColorU32 (the zone fade, modules/ui/fade;
-- tests' stand-ins) is asked as before.
M.luaU32 = false;
local IMGUI_U32 = imgui.GetColorU32;
local alphaBase, alphaNow, alphas = 1, 1, {};
local floor = math.floor;
local function byte(v)
    if v ~= v or v <= 0 then return 0; end   -- (NaN, below: 0)
    if v >= 1 then return 255; end
    return floor(v * 255 + 0.5);
end
---Packed as ImGui's ColorConvertFloat4ToU32 does (0xAABBGGRR, each saturated, times 255, rounded).
function M.pack(r, g, b, a)
    return byte(a) * 16777216 + byte(b) * 65536 + byte(g) * 256 + byte(r);
end
---Starts a frame: the style alpha ImGui has (1 unless something else changed it), what XIHQ pushed let go.
function M.frame()
    local ok, st = pcall(imgui.GetStyle);
    local a = ok and type(st) ~= 'boolean' and st and tonumber(st.Alpha) or 1;
    alphaBase, alphaNow = a, a;
    for i = #alphas, 1, -1 do alphas[i] = nil; end
end
---ImGui's style alpha set to a (as PushStyleVar(Alpha) does: set, not multiplied) until M.popAlpha.
function M.pushAlpha(a)
    imgui.PushStyleVar(ImGuiStyleVar_Alpha, a);
    alphas[#alphas + 1] = alphaNow;
    alphaNow = a;
end
function M.popAlpha()
    imgui.PopStyleVar(1);
    local n = #alphas;
    if n > 0 then alphaNow = alphas[n]; alphas[n] = nil; else alphaNow = alphaBase; end
end
---The style alpha XIHQ knows of now.
function M.alpha() return alphaNow; end

function M.u32(c, a)
    if M.luaU32 and imgui.GetColorU32 == IMGUI_U32 then
        return M.pack(c[1], c[2], c[3], (a or 1) * (c[4] or 1) * alphaNow);
    end
    RGBA[1], RGBA[2], RGBA[3], RGBA[4] = c[1], c[2], c[3], (a or 1) * (c[4] or 1);
    return imgui.GetColorU32(RGBA);
end

---White, as an image's tint: through ImGui, so a faded part (style Alpha, the cross hotbar's transparency) fades
---its pictures too.
function M.white()
    if M.luaU32 and imgui.GetColorU32 == IMGUI_U32 then return M.pack(1, 1, 1, alphaNow); end
    local ok, c = pcall(imgui.GetColorU32, WHITE);
    return ok and c or 0xFFFFFFFF;
end

---Runs fn with a font at a size (in 1080p pixels; grows with the screen).
function M.withFont(size, bold, fn)
    local f = bold and M.fontBold or M.font;
    local pushed = pcall(imgui.PushFont, f, math.floor(size * M.s + 0.5));
    local ok, err = pcall(fn);
    if pushed then imgui.PopFont(); end
    if not ok then error(err, 0); end
end

-- ---------------------------------------------------------------- pieces

local where = {};   -- texture name -> where its picture is (see piece)
local function piece(ref, index)
    if not M.ready then return nil; end
    local a = parts[ref[1]];
    if not a then return nil; end
    local list = a.parts[ref[2]];
    local p = list and list[index or ref[3] or 1];
    if not p then return nil; end
    local name = a.assets[p[1]];
    local size = name and sizes[name];
    if not size then return nil; end
    -- the texture: yours, the chosen theme's, else the one in tex (its untouched textures are the same in all).
    -- Worked out once per texture while the theme, your pictures and the imports stay (pieces are asked for
    -- hundreds of times a frame).
    local w = where[name];
    if not (w and w.theme == M.themeId and w.users == userPics and w.themes == themeTex and w.root == root) then
        local path = root .. 'tex\\' .. name .. '.png';
        local pw, ph = size[3], size[4];
        local mine = userPic(name);
        local themed = themeTex[M.themeId];
        if mine then
            path, pw, ph = mine[1], mine[2], mine[3];
        elseif themed and themed[name] then
            path, pw, ph = root .. 'tex\\' .. M.themeId .. '\\' .. name .. '.png', themed[name][3], themed[name][4];
        end
        w = { theme = M.themeId, users = userPics, themes = themeTex, root = root, path = path, pw = pw, ph = ph };
        where[name] = w;
    end
    local path, pw, ph = w.path, w.pw, w.ph;
    local tex = gfx.file(path);
    if not tex then return nil; end
    -- part coordinates are at 100%; the texture is the high-resolution one (twice that)
    return tex, p[2] * 2 / pw, p[3] * 2 / ph, (p[2] + p[4]) * 2 / pw, (p[3] + p[5]) * 2 / ph, p[4], p[5], name;
end

---A piece as it is in its texture: tex, u0, v0, u1, v1, w, h (at 100%), texture name; nil when not there.
M.raw = piece;

---A piece's size at 100% (nil when not imported).
function M.size(ref, index)
    local _, _, _, _, _, w, h = piece(ref, index);
    return w, h;
end

---Draws a piece stretched over a box. Returns false when the piece isn't there (draw something else).
---flip: mirrored left to right (a right end made from a left one); 'v': upside down.
-- Points handed to ImGui's image calls, kept (ImGui copies them): a slot draws several pieces a frame.
local IA, IB, IUA, IUB = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 };
local QA, QB, QC, QD = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 };
local QUA, QUB, QUC, QUD = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 };
-- (Ashita's draw list makes a function each time a method is looked up on it: AddImage is looked up once a
-- list, not once a picture. A window hands the same list to all it draws.)
local imDl, imAdd;
local function image(dl, ptr, x0, y0, x1, y1, u0, v0, u1, v1, col)
    IA[1], IA[2], IB[1], IB[2] = x0, y0, x1, y1;
    IUA[1], IUA[2], IUB[1], IUB[2] = u0, v0, u1, v1;
    if dl ~= imDl then imDl, imAdd = dl, dl.AddImage; end
    imAdd(dl, ptr, IA, IB, IUA, IUB, col);
end

function M.piece(dl, ref, x0, y0, x1, y1, col, index, flip)
    local tex, u0, v0, u1, v1 = piece(ref, index);
    if not tex then return false; end
    if flip == 'v' then v0, v1 = v1, v0; elseif flip then u0, u1 = u1, u0; end
    image(dl, tex.ptr, x0, y0, x1, y1, u0, v0, u1, v1, col or M.white());
    return true;
end

-- (nineOf: one span cut to the clip's, the texture's with it; nil when nothing of it is left)
local function cut(lo, hi, tlo, thi, clo, chi)
    local nlo, nhi = math.max(lo, clo), math.min(hi, chi);
    if nhi <= nlo or hi <= lo then return nil; end
    local f = (thi - tlo) / (hi - lo);
    return nlo, nhi, tlo + (nlo - lo) * f, tlo + (nhi - lo) * f;
end
local NX, NY, NU, NV = { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 };

---Draws one piece as nine: its corners kept at size (e: left, top, right, bottom in its 100% pixels, at
---s), its edges and middle stretched over the box. clip: { x0, y0, x1, y1 } draws only what falls in it.
function M.nineOf(dl, ref, index, x0, y0, x1, y1, e, s, col, clip)
    local tex, u0, v0, u1, v1, pw, ph = piece(ref, index);
    if not tex then return false; end
    local du, dv = (u1 - u0) / pw, (v1 - v0) / ph;
    local xs, ys, us, vs = NX, NY, NU, NV;
    xs[1], xs[2], xs[3], xs[4] = x0, x0 + e[1] * s, x1 - e[3] * s, x1;
    ys[1], ys[2], ys[3], ys[4] = y0, y0 + e[2] * s, y1 - e[4] * s, y1;
    us[1], us[2], us[3], us[4] = u0, u0 + e[1] * du, u1 - e[3] * du, u1;
    vs[1], vs[2], vs[3], vs[4] = v0, v0 + e[2] * dv, v1 - e[4] * dv, v1;
    col = col or M.white();
    for r = 1, 3 do
        for c = 1, 3 do
            local a0, b0, a1, b1 = xs[c], ys[r], xs[c + 1], ys[r + 1];
            local p0, q0, p1, q1 = us[c], vs[r], us[c + 1], vs[r + 1];
            if clip then   -- cut to the clip box, the texture with it
                local na0, na1, np0, np1 = cut(a0, a1, p0, p1, clip[1], clip[3]);
                local nb0, nb1, nq0, nq1 = cut(b0, b1, q0, q1, clip[2], clip[4]);
                if na0 and nb0 then image(dl, tex.ptr, na0, nb0, na1, nb1, np0, nq0, np1, nq1, col); end
            elseif a1 > a0 and b1 > b0 then
                image(dl, tex.ptr, a0, b0, a1, b1, p0, q0, p1, q1, col);
            end
        end
    end
    return true;
end

---Draws a piece turned: its point (ox, oy), in the piece's own 100% pixels, lands on (ax, ay); k screen
---pixels a piece pixel; angle in radians (clockwise on screen). False when the piece isn't there.
function M.pieceAt(dl, ref, index, ax, ay, ox, oy, k, angle, col)
    local tex, u0, v0, u1, v1, w, h = piece(ref, index);
    if not tex then return false; end
    local c, s = math.cos(angle or 0), math.sin(angle or 0);
    local function at(p, px, py)
        local dx, dy = (px - ox) * k, (py - oy) * k;
        p[1], p[2] = ax + dx * c - dy * s, ay + dx * s + dy * c;
        return p;
    end
    QUA[1], QUA[2], QUB[1], QUB[2], QUC[1], QUC[2], QUD[1], QUD[2] = u0, v0, u1, v0, u1, v1, u0, v1;
    dl:AddImageQuad(tex.ptr, at(QA, 0, 0), at(QB, w, 0), at(QC, w, h), at(QD, 0, h), QUA, QUB, QUC, QUD,
        col or M.white());
    return true;
end

---Draws one piece as a 3x3 frame of itself: the outer edge (a fraction of the piece, 0..0.5) keeps its
---size, e px on screen, and the middle stretches (a soft shadow made bigger keeps its soft edge).
---fromRow: 2 leaves the top row out (a frame drawn again over what's inside it, its header kept).
local SX, SY, SU, SV = { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 };
function M.soft(dl, ref, x0, y0, x1, y1, edge, e, col, fromRow)
    local tex, u0, v0, u1, v1 = piece(ref);
    if not tex then return false; end
    e = math.min(e, (x1 - x0) / 2, (y1 - y0) / 2);
    local du, dv = (u1 - u0) * edge, (v1 - v0) * edge;
    local xs, us, ys, vs = SX, SU, SY, SV;
    xs[1], xs[2], xs[3], xs[4] = x0, x0 + e, x1 - e, x1;
    us[1], us[2], us[3], us[4] = u0, u0 + du, u1 - du, u1;
    ys[1], ys[2], ys[3], ys[4] = y0, y0 + e, y1 - e, y1;
    vs[1], vs[2], vs[3], vs[4] = v0, v0 + dv, v1 - dv, v1;
    col = col or M.white();
    for r = fromRow or 1, 3 do
        for c = 1, 3 do
            if xs[c + 1] > xs[c] and ys[r + 1] > ys[r] then
                image(dl, tex.ptr, xs[c], ys[r], xs[c + 1], ys[r + 1], us[c], vs[r], us[c + 1], vs[r + 1], col);
            end
        end
    end
    return true;
end

---Draws a piece in three: its ends keep their shape and the middle stretches (buttons, gauges).
function M.hpiece(dl, ref, x0, y0, x1, y1, col, index)
    local tex, u0, v0, u1, v1, w, h = piece(ref, index);
    if not tex then return false; end
    local cap = math.min(h / 2, w / 3);                        -- the rounded end, at 100%
    local capPx = cap * (y1 - y0) / h;
    if capPx * 2 > x1 - x0 then capPx = (x1 - x0) / 2; end
    local du = (u1 - u0) * cap / w;
    col = col or M.white();
    image(dl, tex.ptr, x0, y0, x0 + capPx, y1, u0, v0, u0 + du, v1, col);
    image(dl, tex.ptr, x0 + capPx, y0, x1 - capPx, y1, u0 + du, v0, u1 - du, v1, col);
    image(dl, tex.ptr, x1 - capPx, y0, x1, y1, u1 - du, v0, u1, v1, col);
    return true;
end

---Draws a piece repeated over a box at its own size times s, across (rx) and/or down (ry); the last tile
---in a row or column is cut short. Pieces FFXIV repeats (a window's grain, its edges) blur into blotches
---when stretched instead.
local TA, TB, TUA, TUB = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 };   -- (a tile's corners: read when the call is made)
local tiledWith;
function M.tiled(dl, ref, x0, y0, x1, y1, s, rx, ry, col, index)
    local tex, u0, v0, u1, v1, w, h = piece(ref, index);
    if not tex then return false; end
    return tiledWith(dl, tex, u0, v0, u1, v1, w, h, x0, y0, x1, y1, s, rx, ry, col);
end
---(M.tiled with the piece already looked up)
M.TILES_FROM = 8;   -- tiles in a box from which the piece is drawn from its texture made repeated (gfx.tiled)
M.bakeTiles = true;
tiledWith = function (dl, tex, u0, v0, u1, v1, w, h, x0, y0, x1, y1, s, rx, ry, col)
    col = col or M.white();
    local tw = rx and math.max(4, w * s) or (x1 - x0);
    local th = ry and math.max(4, h * s) or (y1 - y0);
    if not (x1 - x0 > 0.01 and y1 - y0 > 0.01) then return true; end   -- nothing to cover (or not a number)
    -- many tiles: the piece made repeated once (gfx.tiled), its tile that many pieces big; the same pixels
    if M.bakeTiles and tex.path and w * s >= 4 and h * s >= 4
            and (x1 - x0) / tw * ((y1 - y0) / th) >= M.TILES_FROM then
        local big, nx, ny = gfx.tiled(tex, u0, v0, u1, v1, rx, ry);
        if big then
            tex, u0, v0, u1, v1 = big, 0, 0, 1, 1;
            if rx then tw = tw * nx; end
            if ry then th = th * ny; end
        end
    end
    -- a box too big for tiles: none (the loops below could go on for ever)
    if not ((x1 - x0) / tw * ((y1 - y0) / th) <= 16384) then return false; end
    local addImage, ptr = dl.AddImage, tex.ptr;   -- (looked up once: Ashita's draw list makes a function each time)
    TUA[1], TUA[2] = u0, v0;
    local y = y0;
    while y < y1 - 0.01 do
        local yb = math.min(y + th, y1);
        local vb = v0 + (v1 - v0) * (yb - y) / th;
        local x = x0;
        while x < x1 - 0.01 do
            local xb = math.min(x + tw, x1);
            local ub = u0 + (u1 - u0) * (xb - x) / tw;
            TA[1], TA[2], TB[1], TB[2], TUB[1], TUB[2] = x, y, xb, yb, ub, vb;
            addImage(dl, ptr, TA, TB, TUA, TUB, col);
            x = xb;
        end
        y = yb;
    end
    return true;
end

---Which ways a piece repeats, by its texture's name: FFXIV's _H pieces repeat across, _V down, _HV both.
local acrossOf, downOf = {}, {};   -- texture name -> repeats across / down (worked out once a name)
local function repeatsOf(name)
    local a = acrossOf[name];
    if a == nil then
        local hv = name:match('_(H?V?)$') or '';
        a = hv:find('H') ~= nil;
        acrossOf[name], downOf[name] = a, hv:find('V') ~= nil;
    end
    return a, downOf[name];
end
local function repeats(ref, index)
    local _, _, _, _, _, _, _, name = piece(ref, index);
    if not name then return false, false; end
    return repeatsOf(name);
end
M.repeats = repeats;

local NX, NY, NA, NB, NUA, NUB = { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 };
---Draws a 3x3 frame (corners keep their size; edges and middle repeat or stretch). s: the size factor.
function M.nine(dl, ref, x0, y0, x1, y1, s, col)
    if not M.ready then return false; end
    local list = parts[ref[1]] and parts[ref[1]].parts[ref[2]];
    if not list or #list < 9 then return false; end
    local lw, rw = list[1][4] * s, list[3][4] * s;
    local th, bh = list[1][5] * s, list[7][5] * s;
    local k = math.min(1, (x1 - x0) / (lw + rw), (y1 - y0) / (th + bh));
    lw, rw, th, bh = lw * k, rw * k, th * k, bh * k;
    local xs, ys = NX, NY;   -- (filled before any piece is drawn; nothing below calls nine again)
    xs[1], xs[2], xs[3], xs[4] = x0, x0 + lw, x1 - rw, x1;
    ys[1], ys[2], ys[3], ys[4] = y0, y0 + th, y1 - bh, y1;
    col = col or M.white();
    -- each piece looked up once (it says which ways it repeats too), the draw list's AddImage once
    local addImage;
    for row = 0, 2 do
        for c = 0, 2 do
            local i = row * 3 + c + 1;
            local tex, u0, v0, u1, v1, w, h, name = piece(ref, i);
            if not tex then return false; end
            local rx, ry = repeatsOf(name);
            rx, ry = rx and c == 1, ry and row == 1;
            if rx or ry then
                tiledWith(dl, tex, u0, v0, u1, v1, w, h, xs[c + 1], ys[row + 1], xs[c + 2], ys[row + 2], s, rx, ry, col);
            else
                addImage = addImage or dl.AddImage;
                NA[1], NA[2], NB[1], NB[2] = xs[c + 1], ys[row + 1], xs[c + 2], ys[row + 2];
                NUA[1], NUA[2], NUB[1], NUB[2] = u0, v0, u1, v1;
                addImage(dl, tex.ptr, NA, NB, NUA, NUB, col);
            end
        end
    end
    return true;
end

-- ---------------------------------------------------------------- shaped fills
-- A fill under or inside a rounded frame must keep the frame's shape: a square corner pokes out past the
-- curve. ImGui rounds only one-colour rects, so a gradient or a part-full fill is the rounded rect itself,
-- drawn again under clip rects (whole pixel rows, as the scissor cuts), never a square rect.

local function mix(a, b, t)
    return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t,
        (a[4] or 1) + ((b[4] or 1) - (a[4] or 1)) * t };
end

---Fills a rounded rect (corner radius r) in col. o (optional):
---  top: the colour at y0, fading to col at o.till (default y1); below: the colour under till (default col);
---  cut: { x0, y0, x1, y1 }, only the part inside it is filled, the shape kept along the rest (a part-full
---  gauge, a band across the top).
-- (no closure or tables of its own a call: gauges, bars and panels fill many a frame. ImGui reads the
-- points as each call is made, so the same few tables serve every call.)
local RF_A, RF_B, RF_C, RF_D = { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 };
local RF_MIX = { 0, 0, 0, 1 };
local NO_OPTS = {};
local rfDl, rfX0, rfY0, rfX1, rfY1, rfR, rfCx0, rfCy0, rfCx1, rfCy1;
local function band(a, b, c)   -- the shape between rows a and b, in colour c
    a, b = math.max(a, rfCy0), math.min(b, rfCy1);
    if b <= a or (c[4] or 1) <= 0 then return; end
    RF_A[1], RF_A[2], RF_B[1], RF_B[2] = rfCx0, a, rfCx1, b;
    rfDl:PushClipRect(RF_A, RF_B, true);
    RF_C[1], RF_C[2], RF_D[1], RF_D[2] = rfX0, rfY0, rfX1, rfY1;
    rfDl:AddRectFilled(RF_C, RF_D, M.u32(c), rfR);
    rfDl:PopClipRect();
end
function M.roundFill(dl, x0, y0, x1, y1, r, col, o)
    if x1 <= x0 or y1 <= y0 then return; end
    o = o or NO_OPTS;
    r = math.max(0, math.min(r or 0, (x1 - x0) / 2, (y1 - y0) / 2));
    local cut = o.cut;
    local cx0, cy0, cx1, cy1 = x0, y0, x1, y1;
    if cut then cx0, cy0, cx1, cy1 = math.max(cut[1], x0), math.max(cut[2], y0), math.min(cut[3], x1), math.min(cut[4], y1); end
    if cx1 <= cx0 or cy1 <= cy0 then return; end
    rfDl, rfX0, rfY0, rfX1, rfY1, rfR, rfCx0, rfCy0, rfCx1, rfCy1 = dl, x0, y0, x1, y1, r, cx0, cy0, cx1, cy1;
    if not o.top and not o.below then
        if cx0 == x0 and cy0 == y0 and cx1 == x1 and cy1 == y1 then
            RF_C[1], RF_C[2], RF_D[1], RF_D[2] = x0, y0, x1, y1;
            dl:AddRectFilled(RF_C, RF_D, M.u32(col), r);
        else
            band(y0, y1, col);
        end
        rfDl = nil;
        return;
    end
    local till = math.max(y0, math.min(o.till or y1, y1));
    if o.top and till > y0 then
        -- the gradient as rows: about one a screen pixel at 100%, whole pixels, at most 24
        local n = math.max(1, math.min(24, math.ceil((till - y0) / math.max(1, M.s))));
        local prev = y0;
        local top = o.top;
        for i = 1, n do
            local b = (i == n) and till or math.floor(y0 + (till - y0) * i / n + 0.5);
            if b > prev then
                local t = (((prev + b) / 2) - y0) / (till - y0);
                local ta = top[4] or 1;
                RF_MIX[1], RF_MIX[2], RF_MIX[3] = top[1] + (col[1] - top[1]) * t, top[2] + (col[2] - top[2]) * t,
                    top[3] + (col[3] - top[3]) * t;
                RF_MIX[4] = ta + ((col[4] or 1) - ta) * t;
                band(prev, b, RF_MIX);
                prev = b;
            end
        end
    end
    if till < y1 then band(till, y1, o.below or col); end
    rfDl = nil;
end

---Fills a capsule (ends round: the radius half its height) from its left end to fx, in col; top: lighter
---along its top, fading to col at the middle. Both ends keep the capsule's curve, wherever fx falls.
function M.capsuleFill(dl, x0, y0, x1, y1, fx, col, top)
    fx = math.min(fx, x1);
    if fx <= x0 then return; end
    local h = y1 - y0;
    M.roundFill(dl, x0, y0, x1, y1, h / 2, col, { top = top, till = top and (y0 + h / 2) or nil, cut = { x0, y0, fx, y1 } });
end

---Fills a rounded rect with a gradient across it, left at x0 to right at toX (default x1), up to fx (default
---x1; the cut is straight, inside the shape). Its straight middle is a gradient rect; its rounded ends, r
---wide, are the rounded rect cut to them, in the colour there. A part-full bar shaded across its fill only:
---fx and toX both where the fill ends.
function M.hGradientFill(dl, x0, y0, x1, y1, r, left, right, fx, toX)
    fx = math.min(fx or x1, x1);
    if fx <= x0 or y1 <= y0 then return; end
    r = math.max(0, math.min(r or 0, (x1 - x0) / 2, (y1 - y0) / 2));
    local span = math.max(1e-6, (toX or x1) - x0);
    local function at(x) return mix(left, right, math.max(0, math.min(1, (x - x0) / span))); end
    if r > 0 then M.roundFill(dl, x0, y0, x1, y1, r, at(x0 + r / 2), { cut = { x0, y0, math.min(fx, x0 + r), y1 } }); end
    local m0, m1 = x0 + r, math.min(fx, x1 - r);
    if m1 > m0 then
        local a, b = M.u32(at(m0)), M.u32(at(m1));
        dl:AddRectFilledMultiColor({ m0, y0 }, { m1, y1 }, a, b, b, a);
    end
    if r > 0 and fx > x1 - r then M.roundFill(dl, x0, y0, x1, y1, r, at(x1 - r / 2), { cut = { x1 - r, y0, fx, y1 } }); end
end

-- XIV's gauge pieces (Parameter's track and fill) are drawn over the whole track box but show only their
-- middle: the fill's picture starts 6 of its 20 pixels in from each side (measured from its alpha), and the
-- gold frame's opening sits just outside that.
M.GAUGE_INNER = 0.3;

---Where a gauge's fill goes in its track x0..x1 by y0..y1: imported, XIV's fill area (GAUGE_INNER of the
---height in from each side); drawn, inset px in (default 1 at 100%). Returns x0, y0, x1, y1.
function M.gaugeInner(x0, y0, x1, y1, inset)
    local i = (M.raw(P.gaugeFill) and (y1 - y0) * M.GAUGE_INNER) or ((inset or 1) * M.s);
    return x0 + i, y0 + i, x1 - i, y1 - i;
end

---A gauge's fill, frac 0..1 of the track x0..x1 by y0..y1, in col: a capsule in gaugeInner, cut at frac, so
---both its ends follow the frame's curve (lit: lighter along its top). o.piece: XIV's own fill piece instead,
---tinted, when imported (as the windows' gauges draw). Returns 'piece', 'capsule' or 'none'.
function M.gaugeFill(dl, x0, y0, x1, y1, frac, col, lit, o)
    frac = math.max(0, math.min(1, frac or 0));
    if frac <= 0 then return 'none'; end
    local h = y1 - y0;
    if o and o.piece and M.hpiece(dl, P.gaugeFill, x0, y0, math.max(x0 + (x1 - x0) * frac, x0 + h), y1, M.u32(col)) then
        return 'piece';
    end
    local ix0, iy0, ix1, iy1 = M.gaugeInner(x0, y0, x1, y1, o and o.inset);
    M.capsuleFill(dl, ix0, iy0, ix1, iy1, ix0 + (ix1 - ix0) * frac, col, lit);
    return 'capsule';
end

---A square picture (an icon) cut round to a circle at cx, cy, radius r; inset: the fraction of the picture
---cut away on each side first (its own square frame or bevel, so no square edge shows inside the circle).
---False when the draw list can't round pictures (the caller draws something else).
function M.roundIcon(dl, tex, u0, v0, u1, v1, cx, cy, r, inset, col)
    local iu, iv = (u1 - u0) * (inset or 0), (v1 - v0) * (inset or 0);
    return (pcall(dl.AddImageRounded, dl, tex.ptr or tex, { cx - r, cy - r }, { cx + r, cy + r },
        { u0 + iu, v0 + iv }, { u1 - iu, v1 - iv }, col or M.white(), r));
end

-- ---------------------------------------------------------------- elements

---A window's background and frame.
function M.window(dl, x0, y0, x1, y1, focused)
    local s = M.s;
    if M.nine(dl, focused and P.windowFocus or P.window, x0, y0, x1, y1, s) then return; end
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, M.u32(M.C.bg), 8 * s);
    -- the title's glow, fading down, in the window's rounded shape (inset 2 px: its radius 6)
    M.roundFill(dl, x0 + 2 * s, y0 + 2 * s, x1 - 2 * s, y1 - 2 * s, 6 * s, { 0.30, 0.28, 0.25, 0 },
        { top = { 0.30, 0.28, 0.25, 0.55 }, till = y0 + 34 * s, cut = { x0, y0, x1, y0 + 34 * s } });
    dl:AddRect({ x0, y0 }, { x1, y1 }, M.u32(focused and M.C.gold or M.C.line, focused and 1 or 0.7), 8 * s, 0, 1.5 * s);
end

---A tooltip / menu panel.
function M.panel(dl, x0, y0, x1, y1)
    if M.nine(dl, P.panel, x0, y0, x1, y1, M.s) then return; end
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, M.u32(M.C.bgDark), 6 * M.s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, M.u32(M.C.line), 6 * M.s, 0, 1 * M.s);
end

---A button's face. state: nil, 'hover' or 'down'.
function M.button(dl, x0, y0, x1, y1, state)
    local col = state == 'down' and 0xFFB0B0B0 or (state == 'hover' and 0xFFFFFFFF or 0xFFD8D8D8);
    if not M.hpiece(dl, P.button, x0, y0, x1, y1, col) then
        local c = state and { 0.32, 0.30, 0.27 } or { 0.22, 0.21, 0.20 };
        dl:AddRectFilled({ x0, y0 }, { x1, y1 }, M.u32(c, 0.95), (y1 - y0) / 2);
        dl:AddRect({ x0, y0 }, { x1, y1 }, M.u32(M.C.line), (y1 - y0) / 2, 0, 1 * M.s);
    end
    if state == 'hover' then dl:AddRectFilled({ x0, y0 }, { x1, y1 }, M.u32({ 1, 1, 1 }, 0.05), (y1 - y0) / 2); end
end

-- A tab's shape (FFXIV's): a point on the left, the right edge slanting under the next tab's point.
function M.tabShape(x0, y0, x1, y1)
    local h = y1 - y0;
    return h * 0.32, h * 0.42, (y0 + y1) / 2;   -- the point's depth, the slant, the middle
end

---A tab's face. FFXIV's: the chosen one dark with a gold mark at its point; the rest lighter.
function M.tab(dl, x0, y0, x1, y1, on, hover)
    local s = M.s;
    local pt, sl, ym = M.tabShape(x0, y0, x1, y1);
    local fill = on and M.u32({ 0.06, 0.06, 0.06 }, 0.94) or M.u32(hover and { 0.36, 0.35, 0.34 } or { 0.27, 0.27, 0.26 }, 0.90);
    dl:AddQuadFilled({ x0 + pt, y0 }, { x1, y0 }, { x1 - sl, y1 }, { x0 + pt, y1 }, fill);
    dl:AddTriangleFilled({ x0, ym }, { x0 + pt, y0 }, { x0 + pt, y1 }, fill);
    if not on then
        -- a light top edge, darker underneath, as a raised strip
        dl:AddLine({ x0 + pt, y0 + 0.5 }, { x1, y0 + 0.5 }, M.u32({ 1, 1, 1 }, 0.16), 1);
        dl:AddLine({ x0 + pt, y1 - 0.5 }, { x1 - sl, y1 - 0.5 }, M.u32({ 0, 0, 0 }, 0.45), 1);
        -- a small grey diamond by the point
        local cx, r = x0 + pt + 2 * s, 3 * s;
        dl:AddQuadFilled({ cx - r, ym }, { cx, ym - r }, { cx + r, ym }, { cx, ym + r }, M.u32({ 0.62, 0.62, 0.60 }, 0.75));
    else
        dl:AddLine({ x0 + pt, y0 + 0.5 }, { x1, y0 + 0.5 }, M.u32({ 1, 1, 1 }, 0.08), 1);
        -- the gold mark along the point's lower edge
        local h = y1 - y0;
        dl:AddLine({ x0 + pt * 0.30, ym + h * 0.10 }, { x0 + pt * 1.05, ym + h * 0.40 }, M.u32({ 1.00, 0.80, 0.25 }, 0.95), 3 * s);
        dl:AddLine({ x0 + pt * 0.30, ym + h * 0.10 }, { x0 + pt * 1.05, ym + h * 0.40 }, M.u32({ 1.00, 0.95, 0.60 }, 0.9), 1 * s);
    end
end

---A bag tab (Inventory's): slim, pointed at both ends, no border; the chosen one lit, with a gold mark at its
---left point, the rest dark with a small diamond there. Returns where its label may start and end.
function M.bagTab(dl, x0, y0, x1, y1, on, hover)
    local s, h = M.s, y1 - y0;
    local tint = on and 0xFFFFFFFF or (hover and 0xFFF0F0F0 or 0xFFB8B8B8);
    -- the art (88 x 26 at 100%): its pointed ends kept, 16 px each, at the tab's height; the middle stretched
    local k = h / 26;
    if M.nineOf(dl, P.tab, on and 2 or 1, x0, y0, x1, y1, { 16, 0, 16, 0 }, k, tint) then
        return x0 + 13 * k, x1 - 10 * k;
    end
    local c, ym = h * 0.36, (y0 + y1) / 2;
    -- two halves: lighter above the middle, darker under it
    local up = on and { 0.40, 0.39, 0.37 } or (hover and { 0.27, 0.265, 0.26 } or { 0.20, 0.20, 0.195 });
    local dn = on and { 0.27, 0.265, 0.25 } or (hover and { 0.21, 0.205, 0.20 } or { 0.15, 0.15, 0.145 });
    dl:AddQuadFilled({ x0, ym }, { x0 + c, y0 }, { x1 - c, y0 }, { x1, ym }, M.u32(up, 0.95));
    dl:AddQuadFilled({ x0, ym }, { x1, ym }, { x1 - c, y1 }, { x0 + c, y1 }, M.u32(dn, 0.95));
    dl:AddLine({ x0 + c, y0 + 0.5 * s }, { x1 - c, y0 + 0.5 * s }, M.u32({ 1, 1, 1 }, on and 0.22 or 0.09), 1 * s);
    if on then
        -- the gold stroke along the point's lower edge
        local ax, ay, bx, by = x0 + c * 0.45, ym + h * 0.06, x0 + c * 1.25, y1 - h * 0.14;
        dl:AddLine({ ax, ay }, { bx, by }, M.u32({ 1.00, 0.72, 0.18 }, 0.95), 3 * s);
        dl:AddLine({ ax, ay }, { bx, by }, M.u32({ 1.00, 0.95, 0.62 }, 0.9), 1 * s);
    else
        local cx, r = x0 + c + 3 * s, 2.5 * s;
        dl:AddQuadFilled({ cx - r, ym }, { cx, ym - r }, { cx + r, ym }, { cx, ym + r }, M.u32({ 0.62, 0.62, 0.60 }, hover and 0.9 or 0.6));
    end
    return x0 + c + 8 * s, x1 - c;
end

---A tick box's face, x0..x1 by y0..y1: dark when off, orange when on.
function M.check(dl, x0, y0, x1, y1, on, hover)
    if M.piece(dl, on and P.checkOn or P.check, x0, y0, x1, y1, hover and 0xFFFFFFFF or 0xFFE0E0E0) then return; end
    local s, b = M.s, x1 - x0;
    local r = 3 * s;
    if on then
        M.roundFill(dl, x0, y0, x1, y1, r, { 0.90, 0.50, 0.12, 0.95 }, { top = { 1.00, 0.74, 0.30, 0.95 } });
        local c = M.u32({ 0.18, 0.09, 0.02 }, 1);
        dl:AddLine({ x0 + b * 0.22, y0 + b * 0.52 }, { x0 + b * 0.42, y0 + b * 0.72 }, c, 2 * s);
        dl:AddLine({ x0 + b * 0.42, y0 + b * 0.72 }, { x0 + b * 0.80, y0 + b * 0.28 }, c, 2 * s);
    else
        dl:AddRectFilled({ x0, y0 }, { x1, y1 }, M.u32({ 0.05, 0.05, 0.05 }, 0.92), r);
        dl:AddLine({ x0 + r, y1 - 0.5 * s }, { x1 - r, y1 - 0.5 * s }, M.u32({ 1, 1, 1 }, 0.12), 1 * s);
    end
    if hover then dl:AddRect({ x0, y0 }, { x1, y1 }, M.u32(M.C.accent, 0.7), r, 0, 1 * s); end
end

---A slim pill button's face (state: nil, 'hover' or 'down'): imported, the window button; drawn, a dark
---capsule lighter along its top, no heavy border.
function M.pill(dl, x0, y0, x1, y1, state)
    local col = state == 'down' and 0xFFB0B0B0 or (state == 'hover' and 0xFFFFFFFF or 0xFFD0D0D0);
    if M.hpiece(dl, P.button, x0, y0, x1, y1, col) then return; end
    local h = y1 - y0;
    local base = state == 'down' and { 0.13, 0.13, 0.125 } or (state == 'hover' and { 0.22, 0.215, 0.21 } or { 0.15, 0.15, 0.145 });
    local top = state == 'hover' and { 0.36, 0.35, 0.33 } or { 0.27, 0.265, 0.255 };
    M.roundFill(dl, x0, y0, x1, y1, h / 2, { base[1], base[2], base[3], 0.95 },
        { top = { top[1], top[2], top[3], 0.95 }, till = (y0 + y1) / 2 });
    dl:AddRect({ x0, y0 }, { x1, y1 }, M.u32({ 1, 1, 1 }, state == 'hover' and 0.22 or 0.10), h / 2, 0, 1 * M.s);
end

---A gauge (HP, MP, TP, cast): frac 0..1, in the colour given.
function M.gauge(dl, x0, y0, x1, y1, frac, col)
    frac = math.max(0, math.min(1, frac or 0));
    local h = y1 - y0;
    col = col or M.C.hp;
    if M.hpiece(dl, P.gaugeTrack, x0, y0, x1, y1) then
        M.gaugeFill(dl, x0, y0, x1, y1, frac, col, nil, { piece = true });
        M.hpiece(dl, P.gaugeFrame, x0 - h * 0.15, y0 - h * 0.25, x1 + h * 0.15, y1 + h * 0.25);
        return;
    end
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, M.u32({ 0.05, 0.05, 0.05 }, 0.9), h / 2);
    -- the capsule cut at frac: a fill narrower than the bar is high keeps the bar's curve at its left end
    M.capsuleFill(dl, x0, y0, x1, y1, x0 + (x1 - x0) * frac, col);
    dl:AddRect({ x0, y0 }, { x1, y1 }, M.u32(M.C.line), h / 2, 0, 1 * M.s);
end

---A square slot (actions, items, gear), with an icon texture in it if given.
function M.slot(dl, x0, y0, x1, y1, icon, hover)
    if not M.piece(dl, P.slot, x0, y0, x1, y1) then
        dl:AddRectFilled({ x0, y0 }, { x1, y1 }, M.u32({ 0.08, 0.08, 0.08 }, 0.9), 5 * M.s);
    end
    if icon then
        local inset = (x1 - x0) * 0.08;
        image(dl, icon.ptr, x0 + inset, y0 + inset, x1 - inset, y1 - inset, 0, 0, 1, 1, 0xFFFFFFFF);
        if not M.piece(dl, P.slotFrame, x0, y0, x1, y1, 0x66FFFFFF) then
            dl:AddRect({ x0, y0 }, { x1, y1 }, M.u32(M.C.line), 5 * M.s, 0, 1 * M.s);
        end
    else
        dl:AddRect({ x0, y0 }, { x1, y1 }, M.u32(M.C.line, 0.5), 5 * M.s, 0, 1 * M.s);
    end
    if hover then dl:AddRect({ x0, y0 }, { x1, y1 }, M.u32(M.C.accent), 5 * M.s, 0, 2 * M.s); end
end

---An empty slot: a rounded square sunk into the panel (darker, a faint shadow along its top and left), no
---border. Gear, inventory and Armoury cells share it. hover: a faint light over it.
function M.emptySlot(dl, x0, y0, x1, y1, hover)
    local s = M.s;
    local r = math.max(3 * s, (x1 - x0) * 0.09);
    if M.piece(dl, P.emptySlot, x0, y0, x1, y1, 0xD8FFFFFF) then
        if hover then dl:AddRectFilled({ x0, y0 }, { x1, y1 }, M.u32({ 1, 1, 1 }, 0.06), r); end
        return;
    end
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, M.u32({ 0.045, 0.043, 0.040 }, 0.88), r);
    -- the inner shadow: dark strips fading inward from the top and left edges
    local sh = math.max(2, (x1 - x0) * 0.09);
    local dark, clear = M.u32({ 0, 0, 0 }, 0.55), M.u32({ 0, 0, 0 }, 0);
    dl:AddRectFilledMultiColor({ x0 + r * 0.6, y0 }, { x1 - r * 0.6, y0 + sh }, dark, dark, clear, clear);
    dl:AddRectFilledMultiColor({ x0, y0 + r * 0.6 }, { x0 + sh, y1 - r * 0.6 }, dark, clear, clear, dark);
    -- a hair of light along the bottom: the panel's lip
    dl:AddLine({ x0 + r, y1 - 0.5 * s }, { x1 - r, y1 - 0.5 * s }, M.u32({ 1, 1, 1 }, 0.06), 1 * s);
    if hover then dl:AddRectFilled({ x0, y0 }, { x1, y1 }, M.u32({ 1, 1, 1 }, 0.06), r); end
end

---The close button's face.
function M.closeButton(dl, x0, y0, x1, y1, hover)
    if not M.piece(dl, P.close, x0, y0, x1, y1, hover and 0xFFFFFFFF or 0xFFCCCCCC) then
        local c = M.u32(hover and M.C.accent or M.C.dim);
        local p = (x1 - x0) * 0.3;
        dl:AddLine({ x0 + p, y0 + p }, { x1 - p, y1 - p }, c, 2 * M.s);
        dl:AddLine({ x1 - p, y0 + p }, { x0 + p, y1 - p }, c, 2 * M.s);
    end
end

---A round gear button's face (settings for what it sits beside).
function M.gearButton(dl, x0, y0, x1, y1, hover)
    if M.piece(dl, P.gear, x0, y0, x1, y1, hover and 0xFFFFFFFF or 0xFFD0D0D0, hover and 19 or nil) then return; end
    local s = M.s;
    local cx, cy, r = (x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) / 2;
    dl:AddCircleFilled({ cx, cy }, r, M.u32(hover and { 0.36, 0.34, 0.30 } or { 0.22, 0.21, 0.20 }, 0.95), 24);
    dl:AddCircle({ cx, cy }, r, M.u32({ 1, 1, 1 }, hover and 0.35 or 0.15), 24, 1 * s);
    local c = M.u32(hover and M.C.accent or M.C.text);
    for k = 0, 7 do   -- eight teeth round a ring
        local a = k * math.pi / 4;
        dl:AddLine({ cx + math.cos(a) * r * 0.30, cy + math.sin(a) * r * 0.30 },
            { cx + math.cos(a) * r * 0.62, cy + math.sin(a) * r * 0.62 }, c, r * 0.26);
    end
    dl:AddCircleFilled({ cx, cy }, r * 0.42, c, 16);
    dl:AddCircleFilled({ cx, cy }, r * 0.18, M.u32(hover and { 0.36, 0.34, 0.30 } or { 0.22, 0.21, 0.20 }), 12);
end

---A dropdown's field: FFXIV's dark bar, with its small arrow pointing right (down while the list is open).
---Returns where the text starts.
function M.dropdown(dl, x0, y0, x1, y1, hover, open)
    local s, h = M.s, y1 - y0;
    if not M.hpiece(dl, P.dropdown, x0, y0, x1, y1, hover and 0xFFFFFFFF or 0xFFE2E2E2) then
        local r = math.min(6 * s, h / 2);
        -- lighter above the middle, fading down; darker under it; all in the border's rounded shape
        M.roundFill(dl, x0, y0, x1, y1, r, { 0.30, 0.29, 0.28, 0.95 },
            { top = { 0.40, 0.39, 0.38, 0.95 }, till = (y0 + y1) / 2, below = { 0.21, 0.20, 0.20, 0.95 } });
        dl:AddRect({ x0, y0 }, { x1, y1 }, M.u32(hover and M.C.accent or { 1, 1, 1 }, hover and 0.55 or 0.18), r, 0, 1 * s);
    end
    local ax, ay, k = x0 + h * 0.55, (y0 + y1) / 2, h / 23 * 0.85;
    local c = M.u32(hover and M.C.title or M.C.text);
    if not M.pieceAt(dl, P.dropArrow, nil, ax, ay, 6, 6, k, open and 0 or -math.pi / 2, c) then
        local r = 4 * s;
        if open then
            dl:AddTriangleFilled({ ax - r, ay - r * 0.6 }, { ax + r, ay - r * 0.6 }, { ax, ay + r * 0.8 }, c);
        else
            dl:AddTriangleFilled({ ax - r * 0.6, ay - r }, { ax + r * 0.8, ay }, { ax - r * 0.6, ay + r }, c);
        end
    end
    return x0 + h * 0.55 + 9 * s;
end

---A dropdown's open list: its background, x0..x1 by y0..y1.
function M.list(dl, x0, y0, x1, y1)
    if M.nineOf(dl, P.list, nil, x0, y0, x1, y1, { 8, 8, 8, 8 }, M.s) then return; end
    dl:AddRectFilled({ x0, y0 }, { x1, y1 }, M.u32({ 0.20, 0.20, 0.19 }, 0.98), 6 * M.s);
    dl:AddRect({ x0, y0 }, { x1, y1 }, M.u32(M.C.line, 0.8), 6 * M.s, 0, 1 * M.s);
end

---A row of a list lit: the one chosen (on) or under the mouse.
function M.listRow(dl, x0, y0, x1, y1, on)
    if M.piece(dl, P.listItem, x0, y0, x1, y1, on and 0xFFFFFFFF or 0x8CFFFFFF) then return; end
    local c = M.C.select;
    dl:AddRectFilledMultiColor({ x0, y0 }, { x1, y1 }, M.u32(c, on and 2.4 or 1.2), M.u32(c, 0.2), M.u32(c, 0.2), M.u32(c, on and 2.4 or 1.2));
end

---One of HUD Layout's numbered buttons (FFXIV's: grey, the chosen one gold).
function M.numButton(dl, x0, y0, x1, y1, on, hover)
    local col = (hover and not on) and 0xFFFFFFFF or (on and 0xFFFFFFFF or 0xFFD8D8D8);
    if M.nineOf(dl, P.numButton, on and 2 or 1, x0, y0, x1, y1, { 7, 7, 7, 7 }, M.s, col) then return; end
    local r = 4 * M.s;
    if on then
        M.roundFill(dl, x0, y0, x1, y1, r, { 0.78, 0.55, 0.15 }, { top = { 0.98, 0.78, 0.30 } });
    else
        dl:AddRectFilled({ x0, y0 }, { x1, y1 }, M.u32(hover and { 0.36, 0.35, 0.34 } or { 0.27, 0.27, 0.26 }, 0.95), r);
    end
    dl:AddRect({ x0, y0 }, { x1, y1 }, M.u32({ 0, 0, 0 }, 0.6), r, 0, 1 * M.s);
end

---The thin line under a heading (FFXIV's: light, fading out to the right).
function M.rule(dl, x0, x1, y)
    local c = M.C.rule;
    dl:AddRectFilledMultiColor({ x0, y }, { x1, y + math.max(1, math.floor(M.s + 0.5)) },
        M.u32(c), M.u32(c, 0.25), M.u32(c, 0.25), M.u32(c));
end

---The line across a window under its title bar.
function M.titleRule(dl, x0, x1, y)
    local c, t = M.C.rule, math.max(1, math.floor(M.s + 0.5));
    dl:AddRectFilled({ x0, y }, { x1, y + t }, M.u32(c, 0.9));
    dl:AddRectFilled({ x0, y + t }, { x1, y + t * 2 }, M.u32({ 0, 0, 0 }, 0.35));
end

return M;
