-- XIHQ window preview: draws windows against stand-ins for ImGui and the game, and records every draw
-- call so preview.py can paint them into a picture (to check a look without the game). Run preview.py.
-- The pictures are for looking at only: never commit them or put them in a build.
local P = { ops = {}, textures = {}, measure = nil };

-- ---------------------------------------------------------------- stand-ins
_G.T = function (t) return t; end
string.fmt = string.format;
package.loaded['common'] = true;
setmetatable(_G, { __index = function (_, k) if type(k) == 'string' and k:match('^ImGui') then return 0; end end });
rawset(_G, 'ImGuiCond_Always', 1); rawset(_G, 'ImGuiCond_Appearing', 8);

local fontSize = { 15 };
local function rec(name, ...) P.ops[#P.ops + 1] = { name, fontSize[#fontSize], ... }; end
local drawList = setmetatable({}, { __index = function (_, name)
    return function (_, ...) rec(name, ...); end
end });

-- a rough ImGui layout: items go down a column; SameLine puts the next one to the right
local L = { x = 0, y = 0, left = 0, last = nil, same = nil, regions = {}, win = nil, itemW = { 200 } };
local function region() return L.regions[#L.regions]; end
local function item(w, h)
    local x, y = L.x, L.y;
    if L.same then x, y = L.same[1], L.same[2]; L.same = nil; end
    L.last = { x, y, x + w, y + h };
    L.x, L.y = region() and region().x or 0, y + h + 4;
    return x, y;
end
local nextPos, nextSize;
local mouse = { x = -100, y = -100 };
local imgui = setmetatable({
    GetIO = function () return { DisplaySize = { x = P.sw, y = P.sh }, WantCaptureMouse = false, WantTextInput = false }; end,
    SetNextWindowPos = function (p) nextPos = { p[1], p[2] }; end,
    SetNextWindowSize = function (p) nextSize = { p[1], p[2] }; end,
    Begin = function (name)
        local w = P.wins[name] or {};
        P.wins[name] = w;
        if nextPos then w.x, w.y = nextPos[1], nextPos[2]; end
        if nextSize then w.w, w.h = nextSize[1], nextSize[2]; end
        w.x, w.y, w.w, w.h = w.x or 100, w.y or 100, w.w or 400, w.h or 300;
        nextPos, nextSize = nil, nil;
        L.win = w;
        L.regions = { { x = w.x + 8, y = w.y + 8, w = w.w - 16, h = w.h - 16 } };
        L.x, L.y = w.x + 8, w.y + 8;
        return true;
    end,
    End = function () end,
    BeginChild = function (_, size)
        local r = region();
        local w = (size and size[1] and size[1] > 0) and size[1] or (r.x + r.w - L.x);
        local h = (size and size[2] and size[2] > 0) and size[2] or (r.y + r.h - L.y);
        local x, y = L.x, L.y;
        if L.same then x, y = L.same[1], L.same[2]; L.same = nil; end
        L.regions[#L.regions + 1] = { x = x, y = y, w = w, h = h, ox = L.x, oy = L.y, sx = x, sy = y };
        L.x, L.y = x, y;
        return true;
    end,
    EndChild = function ()
        local r = table.remove(L.regions);
        L.x, L.y = r.sx, r.sy;
        item(r.w, r.h);
    end,
    GetWindowPos = function () local r = region(); return r.x, r.y; end,
    GetWindowSize = function () local r = region(); if #L.regions == 1 then return L.win.w, L.win.h; end return r.w, r.h; end,
    GetContentRegionAvail = function () local r = region(); return r.x + r.w - L.x, r.y + r.h - L.y; end,
    GetCursorScreenPos = function () if L.same then return L.same[1], L.same[2]; end return L.x, L.y; end,
    SetCursorScreenPos = function (p) L.x, L.y = p[1], p[2]; L.same = nil; end,
    SameLine = function (off, sp)
        if L.last then L.same = { L.last[3] + (sp or 8), L.last[2] }; end
    end,
    NewLine = function () if L.same then L.same = nil; else L.y = L.y + 16; end end,
    Spacing = function () L.y = L.y + 6; end,
    Dummy = function (s) item(s[1], s[2]); end,
    InvisibleButton = function (_, s) item(s[1], s[2]); end,
    Button = function (label, s) item(s and s[1] or 80, s and s[2] or 24); end,
    PushItemWidth = function (w) table.insert(L.itemW, w); end,
    PopItemWidth = function () table.remove(L.itemW); end,
    SetNextItemWidth = function (w) L.itemW[#L.itemW + 1] = w; end,
    InputTextWithHint = function (_, hint, buf)
        local x, y = item(L.itemW[#L.itemW], 24);
        rec('AddRectFilled', { x, y }, { x + L.itemW[#L.itemW], y + 24 }, 0xE0302A26, 3);
        rec('AddText', { x + 6, y + 4 }, 0xFF808080, (buf and buf[1] ~= '' and buf[1]) or hint);
        return false;
    end,
    InputTextMultiline = function (_, buf, _, s)
        local x, y = item(s and s[1] or 200, s and s[2] or 80);
        rec('AddRectFilled', { x, y }, { x + (s and s[1] or 200), y + (s and s[2] or 80) }, 0xE0302A26, 3);
        return false;
    end,
    Text = function (t) local x, y = item(P.measure(t, fontSize[#fontSize]), 16); rec('AddText', { x, y }, 0xFFFFFFFF, t); end,
    TextColored = function (c, t) local x, y = item(P.measure(t, fontSize[#fontSize]), 16); rec('AddText', { x, y }, imgui_u32(c), t); end,
    TextWrapped = function (t) local x, y = item(P.measure(t, fontSize[#fontSize]), 16); rec('AddText', { x, y }, 0xFFFFFFFF, t); end,
    CalcTextSize = function (t) return P.measure(tostring(t), fontSize[#fontSize]), fontSize[#fontSize]; end,
    PushFont = function (_, size) fontSize[#fontSize + 1] = size or fontSize[#fontSize]; end,
    PopFont = function () if #fontSize > 1 then table.remove(fontSize); end end,
    GetColorU32 = function (c) return imgui_u32(c); end,
    GetWindowDrawList = function () return drawList; end,
    GetForegroundDrawList = function () return drawList; end,
    GetBackgroundDrawList = function () return drawList; end,
    AddFontFromFileTTF = function () return {}; end,
    GetMousePos = function () return mouse.x, mouse.y; end,
    IsItemHovered = function () local l = L.last; return l and mouse.x >= l[1] and mouse.x < l[3] and mouse.y >= l[2] and mouse.y < l[4]; end,
    IsWindowFocused = function () return true; end,
    GetMouseDragDelta = function () return 0, 0; end,
    GetScrollY = function () return 0; end,
    GetScrollMaxY = function () return 0; end,
    GetTextLineHeight = function () return fontSize[#fontSize]; end,
    GetFrameHeight = function () return fontSize[#fontSize] + 6; end,
    GetFontSize = function () return fontSize[#fontSize]; end,
}, { __index = function () return function () return false; end; end });
function _G.imgui_u32(c)
    local function b(v) return math.max(0, math.min(255, math.floor((v or 1) * 255 + 0.5))); end
    return b(c[4]) * 16777216 + b(c[3]) * 65536 + b(c[2]) * 256 + b(c[1]);
end
package.loaded['imgui'] = imgui;
P.mouse = mouse;

local resource = {
    GetItemById = function (_, id)
        local I = {
            [4112] = { Name = { 'Potion' }, Description = { 'Restores 50 HP.' }, Slots = 0, Jobs = 0, Level = 0, Targets = 0x01, Type = 7, Flags = 0x0400 },
            [16465] = { Name = { 'Bronze Knife' }, Description = { 'DMG:3 Delay:183' }, Slots = 0x03, Jobs = 0xFFFFFE, Level = 1, Targets = 0, Type = 4, Flags = 0x0800 },
            [12448] = { Name = { 'Bronze Cap' }, Description = { 'DEF:2' }, Slots = 0x10, Jobs = 0xFFFFFE, Level = 1, Targets = 0, Type = 5, Flags = 0x0800 },
        };
        return I[id];
    end,
    GetSpellById = function (_, id)
        if id == 1 then return { Name = { 'Cure' }, Description = { 'Restores HP.' }, Type = 1, LevelRequired = { [4] = 1 }, ManaCost = 8, Targets = 0x1F, Element = 6, CastTime = 8, RecastDelay = 20 }; end
        return nil;
    end,
    GetAbilityById = function (_, id)
        if id == 0x210 then return { Id = 0x10, Name = { 'Provoke' }, Description = { 'Goads an enemy.' }, Type = 1, Targets = 0x20, RecastTimerId = 5 }; end
        if id == 0x211 then return { Id = 0x11, Name = { 'Berserk' }, Description = { 'Attack up, defence down.' }, Type = 1, Targets = 0x01, RecastTimerId = 1 }; end
        if id == 1 then return { Id = 1, Name = { 'Fast Blade' }, Description = { 'Two hits.' }, Type = 3, Targets = 0x20 }; end
        return nil;
    end,
    GetStatusIconById = function () return { Description = { 'Protect' } }; end,
    GetString = function (_, t, i)
        if t == 'zones.names' then return 'Bastok Markets'; end
        local ki = { [1] = 'Zeruhn report', [8] = 'Airship pass', [44] = 'Map of the Jeuno area', [301] = 'Rabao claim slip',
            [3072] = 'kxRaptor companion', [500] = 'Dark Key' };
        if t == 'keyitems.names' then return ki[i] or ''; end
        if t == 'keyitems.descriptions' and ki[i] then return 'A report on the state of the Zeruhn Mines, to be handed to the Bastok Metalworks. It is sealed.'; end
        return '';
    end,
    GetFilePath = function () return nil; end,
};
local function zeros(t) return setmetatable(t, { __index = function () return function () return 0; end; end }); end
local party = zeros({
    GetMemberTargetIndex = function (_, k) return k == 0 and 1 or 2; end,
    GetMemberName = function (_, k) return k == 0 and 'Naturalghast' or 'Pal'; end,
    GetMemberIsActive = function (_, k) return k < 2 and 1 or 0; end,
    GetMemberHP = function () return 1180; end, GetMemberMP = function () return 30; end, GetMemberTP = function () return 1200; end,
    GetMemberHPPercent = function () return 80; end, GetMemberMPPercent = function () return 60; end,
    GetMemberMainJob = function () return 1; end, GetMemberMainJobLevel = function () return 75; end,
    GetMemberSubJob = function () return 6; end, GetMemberSubJobLevel = function () return 37; end,
    GetMemberZone = function () return 235; end, GetMemberServerId = function (_, k) return 1000 + k; end,
});
local player = zeros({
    HasKeyItem = function (_, id) return id == 1 or id == 8 or id == 44 or id == 301 or id == 3072 or id == 500; end,
    GetJobLevel = function (_, j) local l = { 75, 30, 18, 0, 37, 52, 0, 0, 0, 0, 12 }; return l[j] or 0; end,
    GetCombatSkill = function (_, id) if id == 3 then return 0x8000 + 230; end if id <= 12 or (id >= 25 and id <= 31) then return (id * 37) % 200; end return id == 34 and 88 or 0; end,
    GetCraftSkill = function (_, id) if id == 0 then return 23 * 32 + 2; end if id == 8 then return 61 * 32 + 6; end return 0; end,
    GetUnityFaction = function () return 4; end, GetUnityPoints = function () return 12500; end,
    GetUnityPersonalEvaluationPoints = function () return 340; end,
    GetRank = function () return 6; end, GetRankPoints = function () return 1840; end, GetHomepoint = function () return 235; end,
    GetTitle = function () return 0; end, GetNation = function () return 1; end,
    GetMeritPoints = function () return 3; end, GetMeritPointsMax = function () return 30; end, GetLimitPoints = function () return 4200; end,
    GetIsLimitModeEnabled = function () return true; end, GetIsLimitBreaker = function () return true; end,
    HasSpell = function (_, id) return id == 1; end,
    HasAbility = function (_, id) return id == 0x10 or id == 0x11 or id == 1; end,
    GetMainJob = function () return 1; end, GetMainJobLevel = function () return 75; end,
    GetSubJob = function () return 6; end, GetSubJobLevel = function () return 37; end,
    GetHPMax = function () return 1475; end, GetMPMax = function () return 50; end,
    GetStat = function (_, i) return 60 + i * 3; end, GetStatModifier = function (_, i) return i % 3 == 0 and 12 or 0; end,
    GetExpCurrent = function () return 13210; end, GetExpNeeded = function () return 44000; end,
    GetBuffs = function () return { [0] = 40, [1] = 255 }; end,
    GetAttack = function () return 312; end, GetDefense = function () return 290; end,
});
local inventory = {
    GetContainerCountMax = function (_, bag) return (bag == 0 or bag == 5 or bag == 8 or bag == 6) and 80 or 0; end,
    GetContainerCount = function () return 3; end,
    GetContainerItem = function (_, bag, i)
        if bag ~= 0 then return { Id = 0 }; end
        if i == 0 then return { Id = 65535, Count = 12345 }; end
        if i == 1 then return { Id = 4112, Count = 12, Flags = 0 }; end
        if i == 2 then return { Id = 16465, Count = 1, Flags = 0 }; end
        if i == 3 then return { Id = 12448, Count = 1, Flags = 0 }; end
        return { Id = 0 };
    end,
    GetEquippedItem = function (_, slot) if slot == 0 then return { Slot = 0, Index = 2 }; end if slot == 4 then return { Slot = 4, Index = 3 }; end return { Slot = slot, Index = 0 }; end,
};
local entity = zeros({
    GetName = function (_, i) return i == 5 and 'Goblin Thug' or ((i == 1 or i == 2) and 'Naturalghast' or nil); end,
    GetSpawnFlags = function (_, i) return i == 5 and 0x10 or 0x01; end,
    GetHPPercent = function () return 80; end,
    GetDistance = function () return 25; end,
    GetStatus = function () return 0; end,
    GetRace = function () return 2; end,
});
local memory = {
    GetParty = function () return party; end, GetPlayer = function () return player; end,
    GetInventory = function () return inventory; end,
    GetTarget = function () return zeros({ GetTargetIndex = function () return 5; end }); end,
    GetEntity = function () return entity; end,
    GetRecast = function () return zeros({}); end,
    GetCastBar = function () return { GetPercent = function () return 0; end }; end,
};
_G.AshitaCore = {
    GetMemoryManager = function () return memory; end,
    GetResourceManager = function () return resource; end,
    GetChatManager = function () return { QueueCommand = function () end, IsInputOpen = function () return 0; end,
        ParseAutoTranslate = function (_, t) return t; end }; end,
    GetPacketManager = function () return { AddOutgoingPacket = function () end }; end,
    GetInstallPath = function () return P.ashita; end,
};
_G.ashita = { memory = { find = function () return 0; end },
    fs = { exists = function (p) local f = io.open(p, 'rb'); if f then f:close(); return true; end return false; end } };
-- The preview never writes the game's debug log: its install path is the real Ashita, where /xihq debug's
-- marker would turn the log on (lib/debug).
package.loaded['lib.debug'] = { on = false, log = function () end, set = function () end };

-- ---------------------------------------------------------------- run
function P.setup(ashitaDir, measure)
    P.ashita, P.measure = ashitaDir, measure;
    local gfx = require('modules.ui.gfx');
    gfx.file = function (path)
        local f = io.open(path, 'rb');
        if not f then return false; end
        f:close();
        P.textures[#P.textures + 1] = path;
        local t = { ptr = #P.textures, path = path };
        gfx.files[path] = t;
        return t;
    end
    gfx.white = function (tex)
        if not tex or not tex.path then return false; end
        local key = tex.path .. '|white';
        if gfx.files[key] == nil then
            P.textures[#P.textures + 1] = key;
            gfx.files[key] = { ptr = #P.textures, path = key };
        end
        return gfx.files[key];
    end
    gfx.item = function () return false; end
    P.ui = require('modules.ui.init');
    P.S = { enabled = true, scale = 1, own_menu = true, windows = {}, hotbar = {}, xiv_fonts = true };
    local keys = require('modules.keys.init');
    keys.init({ enabled = true, preset = 'game', turn_rate = 180, binds = {} }, function () end);
    P.ui.init(P.S, { keys = keys, targeting = require('modules.targeting.init'), save = function () end,
        openSettings = function () end, gameMenu = function () end });
    -- every window starts closed; the caller opens the ones to look at
    for id in pairs(P.ui.wm.defs or {}) do pcall(P.ui.wm.close, id); end
end

-- The chat window with some lines in it (once).
function P.chat()
    if P.chatmod then return P.chatmod; end
    package.loaded['json'] = package.loaded['json'] or { encode = function () return ''; end, decode = function () return nil; end };
    ashita.fs.create_dir = ashita.fs.create_dir or function () end;
    local chat = require('modules.chat.init');
    chat.keyDown = function () return false; end
    P.chatS = P.chatS or { enabled = true, hide_native = true, native_npc = true, use_original = true, timestamps = true,
        ts_format = '%H:%M', font_file = '', font_size = 15, auto_scale = true, shadow = true, bg_alpha = 0.6,
        idle_alpha = 0.15, fade_after = 12, open_space = false, open_slash = true, open_enter = true,
        stay_open = false, log_to_file = false, keep_lines = 3000, channel = 'say', tabs_json = '', colors = {} };
    chat.init(P.chatS, function () end);
    local lines = {
        { 9, 'Pal : Anyone up for Valkurm?' }, { 13, '(Pal) heading out in 5' }, { 12, 'Zed>> got a sec?' },
        { 14, '[1]<Shellmate> grats on the Dunes run!' }, { 121, 'You obtain a Crawler Calculus.' },
        { 1, 'Naturalghast : on my way' }, { 20, 'Naturalghast hits the Goblin Thug for 34 points of damage.' },
        { 121, 'You discover a new location!' },
    };
    for _, l in ipairs(lines) do
        chat.text_in({ mode_modified = l[1], message = l[2], message_modified = l[2], blocked = false, indent = false });
    end
    P.chatmod = chat;
    return chat;
end

---Draws a frame of the windows given (ids) at a screen size; returns the draw calls.
function P.frame(ids, sw, sh, fonts)
    P.sw, P.sh = sw, sh;
    P.wins = P.wins or {};
    P.S.xiv_fonts = fonts ~= false;
    for _, id in ipairs(ids) do
        if id == 'hudlayout' then
            P.ui.draw(sh / 1080);   -- the sizes are known after a frame
            local hl = require('modules.ui.hudlayout');
            hl.open();
            hl.sel = P.select or 'parameters';
        elseif not P.ui.wm.isOpen(id) then
            P.ui.wm.open(id);
        end
    end
    local chat;
    for _, id in ipairs(ids) do if id == 'chat' then chat = P.chat(); end end
    for _ = 1, 2 do
        P.ops = {};
        if chat then chat.draw(sh / 1080); end
        P.ui.draw(sh / 1080);
    end
    return P.ops;
end

return P;
