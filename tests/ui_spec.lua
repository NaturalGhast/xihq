-- Tests for XIHQ's own windows, targeting and the keys that open them. ImGui and the game are stand-ins:
-- every window is drawn for a few frames to catch runtime errors (nil calls, wrong fields) before the game.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

-- ---------------------------------------------------------------- stand-ins
_G.T = function (t) return t; end
string.fmt = string.format;
package.loaded['common'] = true;
-- ImGui's constants are globals in Ashita.
setmetatable(_G, { __index = function (_, k) if type(k) == 'string' and k:match('^ImGui') then return 1; end end });

local sent, targeted = {}, {};
packets = {};
local errorsShown = {};
local any = setmetatable({}, { __index = function () return function () end; end });

local mouse = { x = 0, y = 0, down = false };
-- Windows remember where they are; SetNextWindowPos applies on Always, or the first time.
rawset(_G, 'ImGuiCond_Always', 1); rawset(_G, 'ImGuiCond_Appearing', 8);
local wins, nextPos, curWin = {}, nil, nil;
local drag = { on = false, dx = 0, dy = 0 };
local imgui = setmetatable({
    GetIO = function () return { DisplaySize = { x = 1920, y = 1080 }, WantCaptureMouse = false, WantTextInput = false }; end,
    Begin = function (name)
        curWin = name;
        if nextPos and (nextPos.cond == 1 or wins[name] == nil) then wins[name] = { nextPos.x, nextPos.y }; end
        wins[name] = wins[name] or { 100, 100 };
        nextPos = nil;
        return true;
    end,
    SetNextWindowPos = function (p, cond) nextPos = { x = p[1], y = p[2], cond = cond }; end,
    IsItemActive = function () return drag.on and _G.lastButton == '##drag'; end,
    IsMouseDragging = function () return drag.on; end,
    BeginChild = function () return true; end,
    GetWindowPos = function () local p = wins[curWin] or { 100, 100 }; return p[1], p[2]; end,
    GetWindowSize = function () return 500, 500; end,
    GetCursorScreenPos = function () return 110, 140; end,
    GetMousePos = function () return mouse.x, mouse.y; end,
    GetMouseDragDelta = function () return drag.dx, drag.dy; end,
    CalcTextSize = function (t) return #tostring(t) * 7, 16; end,
    GetColorU32 = function () return 0; end,
    GetWindowDrawList = function () return any; end,
    IsItemVisible = function () return true; end,
    GetForegroundDrawList = function () return any; end,
    AddFontFromFileTTF = function () return {}; end,
    IsMouseDown = function () return mouse.down; end,
    TextColored = function (_, text) errorsShown[#errorsShown + 1] = tostring(text); end,
    InvisibleButton = function (id) _G.lastButton = id; _G.buttons = (_G.buttons or 0) + 1; _G.lastIds = _G.lastIds or {}; _G.lastIds[id] = true; end,
}, { __index = function () return function () return false; end; end });
package.loaded['imgui'] = imgui;

-- ImGui's own checks, as the stand-in can make them (newer ImGui stops on each): every Begin / BeginChild
-- ended, every Push popped, within the frame; no window or child ended right after SetCursorScreenPos with no
-- item after it; no two items with one ID in a window; no button of zero size. What breaks one is kept in
-- imguiBad (the last test lists them all) and noErrors() fails on any new one.
local imguiBad, imguiBadAt = {}, 0;
local chk = { stack = {}, pushes = {}, ids = {} };
local function bad(text) imguiBad[#imguiBad + 1] = text; end
local function top() return chk.stack[#chk.stack]; end
local function path()
    local t = {};
    for _, e in ipairs(chk.stack) do t[#t + 1] = tostring(e.name); end
    return table.concat(t, '/');
end
local function idOf(label)
    label = tostring(label);
    local k = label:find('###', 1, true);
    if k then return label:sub(k); end
    return label;
end
local function item(label)
    local w = top();
    if not w then return; end   -- (a test drawing a piece on its own)
    w.setpos = false;
    if label then
        local key = table.concat(chk.ids[w] or {}, '/') .. '|' .. idOf(label);
        w.seen = w.seen or {};
        if w.seen[key] then bad(('two items with the ID %q in %s'):format(idOf(label), path())); end
        w.seen[key] = true;
    end
end
local function begin(kind, name)
    local parent = top();
    if kind == 'child' and parent then
        local key = idOf(name);
        parent.seen = parent.seen or {};
        if parent.seen['child|' .. key] then bad(('two children with the ID %q in %s'):format(key, path())); end
        parent.seen['child|' .. key] = true;
    end
    chk.stack[#chk.stack + 1] = { kind = kind, name = idOf(name) };
end
local function finish(kind, fname)
    local w = top();
    if not w then bad(fname .. ' with nothing begun'); return; end
    if w.kind ~= kind then bad(('%s while a %s (%s) is open'):format(fname, w.kind, path())); end
    if w.setpos then bad(('%s right after SetCursorScreenPos with no item after it, in %s'):format(fname, path())); end
    table.remove(chk.stack);
    if kind == 'child' then item(); end   -- the child is an item of its parent
end
local function frameCheck()
    for i = #chk.stack, 1, -1 do bad(('%s %s never ended'):format(chk.stack[i].kind, chk.stack[i].name)); end
    for k, n in pairs(chk.pushes) do if n ~= 0 then bad(('Push%s / Pop%s: %d left pushed'):format(k, k, n)); end end
    chk.stack, chk.pushes = {}, {};
end
do
    local realBegin, realButton = imgui.Begin, imgui.InvisibleButton;
    imgui.Begin = function (name, ...) begin('window', name); return realBegin(name, ...); end
    imgui.End = function () finish('window', 'End'); end
    imgui.BeginChild = function (name) begin('child', name); return true; end
    imgui.EndChild = function () finish('child', 'EndChild'); end
    imgui.InvisibleButton = function (id, size, ...)
        if type(size) == 'table' and ((size[1] or 0) <= 0 or (size[2] or 0) <= 0) then
            bad(('InvisibleButton %q of size %sx%s'):format(tostring(id), tostring(size[1]), tostring(size[2])));
        end
        item(id);
        return realButton(id, size, ...);
    end
    local function cursor() local w = top(); if w then w.setpos = true; end end
    imgui.SetCursorScreenPos = cursor;
    imgui.SetCursorPos = cursor;
    local realTextColored = imgui.TextColored;
    imgui.TextColored = function (...) item(); return realTextColored(...); end
    for _, name in ipairs({ 'Dummy', 'Text', 'TextDisabled', 'TextWrapped', 'Separator', 'Spacing', 'NewLine', 'Image',
        'ProgressBar', 'BulletText', 'LabelText' }) do
        imgui[name] = function () item(); return false; end
    end
    for _, name in ipairs({ 'Button', 'SmallButton', 'InputText', 'InputTextWithHint', 'InputTextMultiline', 'Selectable',
        'Checkbox', 'SliderFloat', 'SliderInt', 'DragFloat', 'DragInt', 'RadioButton', 'ColorEdit3', 'ColorEdit4', 'ImageButton',
        'Combo', 'InputInt', 'InputFloat', 'ArrowButton', 'CollapsingHeader' }) do
        imgui[name] = function (label) item(label); return false; end
    end
    imgui.BeginCombo = function (label) item(label); return false; end
    for _, kind in ipairs({ 'StyleColor', 'StyleVar', 'ID', 'ItemWidth', 'Font', 'ClipRect', 'TextWrapPos' }) do
        imgui['Push' .. kind] = function (...)
            chk.pushes[kind] = (chk.pushes[kind] or 0) + 1;
            if kind == 'ID' then local w = top(); if w then chk.ids[w] = chk.ids[w] or {}; table.insert(chk.ids[w], tostring((...))); end end
        end
        imgui['Pop' .. kind] = function (n)
            n = (kind == 'StyleColor' or kind == 'StyleVar') and (tonumber(n) or 1) or 1;
            chk.pushes[kind] = (chk.pushes[kind] or 0) - n;
            if chk.pushes[kind] < 0 then bad(('Pop%s(%d) with less pushed, in %s'):format(kind, n, path())); chk.pushes[kind] = 0; end
            if kind == 'ID' then local w = top(); if w and chk.ids[w] then table.remove(chk.ids[w]); end end
        end
    end
end

local RES = {
    items = {
        [4112] = { Name = { 'Potion' }, Description = { 'Restores 50 HP.' }, Slots = 0, Jobs = 0, Level = 0, Targets = 0x01, Type = 7, Flags = 0x0400 },
        [16465] = { Name = { 'Bronze Knife' }, Description = { 'DMG:3 Delay:183' }, Slots = 0x03, Jobs = 0xFFFFFE, Level = 1, Targets = 0, Type = 4, Flags = 0x0800 },
    },
};
local resource = {
    GetItemById = function (_, id) return RES.items[id]; end,
    GetSpellById = function (_, id)
        if id == 1 then return { Name = { 'Cure' }, Description = { 'Restores HP.' }, Type = 1, LevelRequired = { [4] = 1 }, ManaCost = 8, Targets = 0x1F, Element = 6, CastTime = 8, RecastDelay = 20 }; end
        return nil;
    end,
    GetAbilityById = function (_, id)
        if id == 0x210 then return { Id = 0x10, Name = { 'Provoke' }, Description = { 'Goads an enemy.' }, Type = 1, Targets = 0x20, RecastTimerId = 5 }; end
        if id == 1 then return { Id = 1, Name = { 'Fast Blade' }, Description = { 'Two hits.' }, Type = 3, Targets = 0x20 }; end
        return nil;
    end,
    GetStatusIconById = function () return { Description = { 'Protect' } }; end,
};
local party = setmetatable({
    GetMemberTargetIndex = function (_, k) return k == 0 and 1 or 2; end,
    GetMemberName = function (_, k) return k == 0 and 'Tester' or 'Pal'; end,
    GetMemberIsActive = function (_, k) return k < 2 and 1 or 0; end,
    GetMemberHP = function () return 80; end, GetMemberMP = function () return 30; end, GetMemberTP = function () return 1200; end,
    GetMemberHPPercent = function () return 80; end, GetMemberMPPercent = function () return 60; end,
    GetMemberMainJob = function () return 3; end, GetMemberMainJobLevel = function () return 10; end,
    GetMemberSubJob = function () return 0; end, GetMemberSubJobLevel = function () return 0; end,
    GetMemberZone = function () return 230; end, GetMemberServerId = function (_, k) return 1000 + k; end,
}, { __index = function () return function () return 0; end; end });
local player = setmetatable({
    HasSpell = function (_, id) return id == 1; end,
    HasAbility = function (_, id) return id == 0x10 or id == 1; end,
    GetMainJob = function () return 3; end, GetMainJobLevel = function () return 10; end,
    GetHPMax = function () return 100; end, GetMPMax = function () return 50; end,
    GetStat = function () return 10; end, GetStatModifier = function () return 2; end,
    GetExpCurrent = function () return 100; end, GetExpNeeded = function () return 1000; end,
    GetBuffs = function () return { [0] = 40, [1] = 255 }; end,
    GetLoginStatus = function () return 2; end,   -- in the world (lib/session)
}, { __index = function () return function () return 0; end; end });
local inventory = {
    GetContainerCountMax = function (_, bag) return bag == 0 and 30 or 0; end,
    GetContainerCount = function () return 2; end,
    GetContainerItem = function (_, bag, i)
        if bag ~= 0 then return { Id = 0 }; end
        if i == 0 then return { Id = 65535, Count = 12345 }; end
        if i == 1 then return { Id = 4112, Count = 3, Flags = 0 }; end
        if i == 2 then return { Id = 16465, Count = 1, Flags = 0 }; end
        return { Id = 0 };
    end,
    GetEquippedItem = function (_, slot) if slot == 0 then return { Slot = 0, Index = 2 }; end return { Slot = slot, Index = 0 }; end,
};
local target = {
    GetTargetIndex = function () return 5; end,
    GetIsSubTargetActive = function () return 0; end,
    SetTarget = function (_, idx) targeted[#targeted + 1] = idx; end,
};
local entity = setmetatable({
    GetName = function (_, i) return i == 5 and 'Goblin' or ((i == 1 or i == 2) and 'Someone' or nil); end,
    GetSpawnFlags = function (_, i) return i == 5 and 0x10 or 0x01; end,
    GetHPPercent = function () return 80; end,
    GetDistance = function () return 25; end,
    GetStatus = function () return 1; end,
}, { __index = function () return function () return 0; end; end });
local memory = {
    GetParty = function () return party; end, GetPlayer = function () return player; end,
    GetInventory = function () return inventory; end, GetTarget = function () return target; end,
    GetEntity = function () return entity; end,
    GetRecast = function () return setmetatable({}, { __index = function () return function () return 0; end; end }); end,
    GetCastBar = function () return { GetPercent = function () return 0; end }; end,
};
_G.AshitaCore = {
    GetMemoryManager = function () return memory; end,
    GetResourceManager = function () return resource; end,
    GetChatManager = function () return { QueueCommand = function (_, _, cmd) sent[#sent + 1] = cmd; end }; end,
    GetPacketManager = function ()
        return { AddOutgoingPacket = function (_, id, data) packets[#packets + 1] = { id = id, data = data }; end };
    end,
    GetInstallPath = function () return 'C:\\fake\\'; end,
};
_G.ashita = { memory = { find = function () return 0; end }, fs = { exists = function () return false; end } };

-- ---------------------------------------------------------------- the pieces
local ui        = require('modules.ui.init');
local game      = require('modules.ui.game');
local targeting = require('modules.targeting.init');
local keys      = require('modules.keys.init');
local W         = require('modules.ui.widgets');
local hotbar    = require('modules.ui.windows.hotbar');
-- your own icons: no real files touched (their folder would be under the fake install path)
require('modules.ui.icons').fs = { list = function () return { dirs = {}, files = {} }; end, read = function () return nil; end,
    mkdir = function () return true; end, kind = function () return nil; end, copy = function () return false; end };

local keySettings = { enabled = true, preset = 'game', turn_rate = 180, binds = {} };
keys.init(keySettings, function () end);
local S = { enabled = true, scale = 1, own_menu = true, tab_target = true, click_target = true, windows = {}, hotbar = {} };
local gameMenuAsked = 0;
ui.init(S, { keys = keys, targeting = targeting, save = function () end, openSettings = function () end,
    gameMenu = function () gameMenuAsked = gameMenuAsked + 1; end });

local function frames(n)
    for _ = 1, n or 3 do ui.draw(1); frameCheck(); end
end
local function noErrors()
    if #imguiBad > imguiBadAt then
        local first = imguiBad[imguiBadAt + 1];
        imguiBadAt = #imguiBad;
        error('ImGui would stop: ' .. first, 2);
    end
    local guarded = require('modules.ui.imguard').problems;
    if #guarded > 0 then error('ImGui stack put right by the guard: ' .. guarded[1], 2); end
    for _, t in ipairs(errorsShown) do
        if t:find('%.lua') then error('a window failed: ' .. t, 2); end
    end
    if ui.wm.errors then
        for id in pairs(ui.wm.errors) do error('window ' .. id .. ' failed (see the print above)', 2); end
    end
end

test('every window draws without errors', function ()
    for _, id in ipairs({ 'character', 'inventory', 'actions', 'system', 'xihqconfig', 'areamap', 'journal', 'currency', 'menubar' }) do ui.wm.open(id); end
    _G.buttons, _G.lastIds = 0, {};
    frames(3);
    noErrors();
    for _, id in ipairs({ '##eq0', '##it0_1', '##hb1_1', '##pm1', '##mbcharacter', '##sys1', '##aja16', '##close', '##xihq_minimap', '##xihq_areamap', '##am_region' }) do
        eq(_G.lastIds[id], true, 'drawn: ' .. id);
    end
    for _, t in ipairs(errorsShown) do eq(t:find('world') == nil, true, 'window says: ' .. t); end
    -- the inventory's search, and every tab of the actions window
    local inv = require('modules.ui.windows.inventory');
    eq(type(inv.draw), 'function', 'inventory window');
    frames(1);
    noErrors();
end);

test('every Character page draws without errors', function ()
    local ch = require('modules.ui.windows.character');
    ui.wm.open('character');
    for n = 1, #ch.PAGES do
        ch.page = n;
        frames(2);
        noErrors();
    end
    ch.page = 1;
end);

test('status: job tables read by job id, or from 0 when the main job says so', function ()
    local status = require('modules.ui.status');
    local p = AshitaCore:GetMemoryManager():GetPlayer();
    local saved = rawget(p, 'GetJobLevel');
    -- by job id: WHM (3) is level 10
    status.jobBase = nil;
    rawset(p, 'GetJobLevel', function (_, j) return j == 3 and 10 or 0; end);
    local jobs = status.jobs();
    eq(status.jobBase, 0, 'by id');
    eq(jobs[3].level, 10, 'WHM level'); eq(jobs[3].main, true, 'WHM is main');
    -- from 0: WHM's level sits at 2
    status.jobBase = nil;
    rawset(p, 'GetJobLevel', function (_, j) return j == 2 and 10 or (j == 0 and 5 or 0); end);
    jobs = status.jobs();
    eq(status.jobBase, -1, 'from 0');
    eq(jobs[1].level, 5, 'WAR read from 0');
    rawset(p, 'GetJobLevel', saved);
    status.jobBase = nil;
    -- a skill word: level in the low bits, capped in the top one; crafts: rank and level packed
    local lvl, capped = status.skillOf(0x8000 + 230);
    eq(lvl, 230); eq(capped, true);
    local cl, _, rank = status.skillOf(61 * 32 + 6, true);
    eq(cl, 61); eq(rank, 6);
end);

test('journal: quest and mission logs from 0x056, key items, every page draws', function ()
    local journal = require('modules.ui.journal');
    local function pkt(kind, bytes)
        local body = {};
        for i = 1, 32 do body[i] = string.char(bytes[i] or 0); end
        local d = string.char(0x56, 0x14, 0, 0) .. table.concat(body) .. string.char(kind % 256, math.floor(kind / 256), 0, 0);
        journal.packet_in({ id = 0x056, data = d });
    end
    -- San d'Oria: quest 0 and 10 under way (byte 1 bit 0, byte 2 bit 2), quest 1 done
    pkt(0x0050, { [1] = 0x01, [2] = 0x04 });
    pkt(0x0090, { [1] = 0x02 });
    local q = journal.quests(journal.AREAS[1]);
    eq(q.known, true, 'known');
    eq(#q.current, 2, 'two current'); eq(#q.done, 1, 'one done');
    local names = {};
    for _, it in ipairs(q.current) do names[it.name] = true; end
    eq(names["A Sentry's Peril"], true, 'quest 0 named');
    eq(journal.quests(journal.AREAS[2]).known, false, 'Bastok not sent');
    -- current missions: Bastok (1), its mission 3, Zilart 4
    pkt(0xFFFF, { [1] = 1, [5] = 3, [9] = 4 });
    local m = journal.missions();
    eq(m.known, true, 'missions known');
    eq(m.list[1].story, 'Bastok Missions');
    eq(m.list[2].story, 'Rise of the Zilart'); eq(m.list[2].name, 'Welcome Tnorg');
    -- kept in the settings for after a reload
    eq(type(rawget(journal.J().logs, '0050')), 'string', 'log saved');
    eq(journal.group('Map of the Jeuno Area'), 'Maps');
    eq(journal.group('Airship pass'), 'Passes and Permits');
    local jw = require('modules.ui.windows.journal');
    ui.wm.open('journal');
    for n = 1, #jw.PAGES do jw.V.page = n; frames(2); noErrors(); end
    jw.V.page = 1;
end);

test('journal: quests and missions picked for the game\'s own log text, by mouse or arrow keys', function ()
    local journal = require('modules.ui.journal');
    local jw = require('modules.ui.windows.journal');
    local W = require('modules.ui.widgets');
    -- the game's text, cut as its log writes it
    local b = journal.blocks("Client: Glenne (Pikeman's Way,\n Southern San d'Oria)\nSummary:\n Take ointment to the\n sentry. Yoran-\n Oran waits.");
    eq(#b, 3, 'three blocks');
    eq(b[1].text, "Client: Glenne (Pikeman's Way, Southern San d'Oria)", 'a line joined to the one before');
    eq(b[2].label, 'Summary', 'a label');
    eq(b[3].text, 'Take ointment to the sentry. Yoran-Oran waits.', 'its text, a hyphen joined without a space');
    eq(#journal.blocks('Area: Leujaoam Sanctum\nObjective: Remove all threats'), 2, 'lines of their own stay so');
    eq(#journal.blocks(''), 0, 'no text: no blocks');

    -- the client's tables (d_msg entries: id, name, text), in file order
    local files = {
        [55706] = { { 0, "A Sentry's Peril", "Client: Glenne\nSummary:\n Take ointment to Aaveleon." },
                    { 1, 'Waters of the Cheval', '' } },
        [55719] = { { 101, 'Ancient Flames Beckon', '\n' },
                    { 110, '__The Rites of Life', 'Mission Orders:\n Visit the clinic.' },
                    { 137, 'The Isle of Forgotten Saints', 'A chapter.' },
                    { 325, '__The Road Forks', 'Mission Orders:\n Choose a path.' },
                    { 330, '____Emerald Waters', '' },
                    { 331, '______Vicissitudes', 'Mission Orders:\n Find Louverance.' } },
        [55738] = { { 110, 'The Sacred City of Adoulin', '' },
                    { 110, '__Rumors from the West', 'Mission Orders:\n Head west.' },
                    { 112, '__The Geomagnetron', 'Mission Orders:\n Take it.' } },
        [55741] = { { 0, "Rhapsodies of Vana'diel", ' Even the slightest ripple...' },
                    { 110, 'Chapter One: Creation and Rebirth', '' },
                    { 110, '__Resonance', 'Mission Orders:\n Follow the vision.' } },
        [55721] = { { 0, 'Land of Sacred Serpents', 'Mission Orders:\n Go east.' } },
    };
    local realEntry = journal.entry;
    journal.entry = function (fid, k) return files[fid] and files[fid][k + 1]; end
    journal.forget();
    local t = journal.questText(0, 0);
    eq(t.name, "A Sentry's Peril", 'quest name');
    eq(t.blocks[2].label, 'Summary'); eq(t.blocks[3].text, 'Take ointment to Aaveleon.');
    eq(journal.questText(1, 0), nil, 'Bastok\'s file not read: no text');
    -- missions: by id, and by progress (the entry at or before it, with its chapter and steps)
    local cop = journal.missionAt(6, 331);
    eq(cop.chapter, 'The Isle of Forgotten Saints', 'chapter');
    eq(cop.name, 'The Road Forks', 'the mission');
    eq(table.concat(cop.steps, ' / '), 'Emerald Waters / Vicissitudes', 'its steps');
    eq(cop.blocks[2].text, 'Find Louverance.', 'the step\'s own orders');
    local fw = journal.missionAt(6, 101);
    eq(fw.name, 'Ancient Flames Beckon'); eq(#fw.blocks, 0, 'no text');
    eq(journal.missionAt(6, 120).name, 'The Rites of Life', 'between two: the one before');
    eq(journal.missionAt(12, 110).name, 'Rumors from the West', 'the mission, not its chapter\'s heading');
    eq(journal.missionAt(12, 110).chapter, 'The Sacred City of Adoulin');
    eq(journal.missionAt(13, 108).name, "Rhapsodies of Vana'diel", 'RoV not begun: its opening');
    eq(journal.missionAt(4, 0).name, 'Land of Sacred Serpents', 'ToAU by id');
    eq(journal.missionAt(4, 0xFFFF), nil, 'none');

    -- what the server sends: 0xFFFF (Bastok 3, Zilart none, CoP 331, SoA 112, RoV 110), 0xFFFE (ToAU 0)
    local function pkt(kind, bytes)
        local body = {};
        for i = 1, 32 do body[i] = string.char(bytes[i] or 0); end
        journal.packet_in({ id = 0x056, data = string.char(0x56, 0x14, 0, 0) .. table.concat(body) .. string.char(kind % 256, math.floor(kind / 256), 0, 0) });
    end
    pkt(0xFFFF, { [1] = 1, [5] = 3, [9] = 0xFF, [10] = 0xFF, [13] = 331 % 256, [14] = 1, [25] = 112, [29] = 110 });
    pkt(0xFFFE, {});
    local m = journal.missions();
    local by = {};
    for _, it in ipairs(m.list) do by[it.story] = it; end
    eq(by['Bastok Missions'].current, true);
    eq(by['Rise of the Zilart'].name, 'None'); eq(by['Rise of the Zilart'].current, false, 'Zilart not begun');
    eq(by['Chains of Promathia'].name, 'The Road Forks', 'CoP from 0x10');
    eq(by['Seekers of Adoulin'].name, 'The Geomagnetron', 'SoA from 0x1C');
    eq(by["Rhapsodies of Vana'diel"].name, 'Resonance', 'RoV from 0x20');
    eq(by['Treasures of Aht Urhgan'].name, 'Land of Sacred Serpents', 'ToAU from 0xFFFE');
    -- quests: names from the game's file
    pkt(0x0050, { [1] = 0x03 });   -- San d'Oria 0 and 1 under way
    local q = journal.quests(journal.AREAS[1]);
    eq(q.current[1].name, "A Sentry's Peril");

    -- the window: what's picked shows on the right; a click picks; the arrows move, kept from the game
    local drawn = {};
    local realText, realClicked, realFocused = W.text, imgui.IsItemClicked, imgui.IsWindowFocused;
    W.text = function (dl, x, y, text, ...) drawn[#drawn + 1] = tostring(text); return realText(dl, x, y, text, ...); end
    local function shown(s) return table.concat(drawn, ' '):find(s, 1, true) ~= nil; end   -- (wrapped lines too)
    local clickId;
    imgui.IsItemClicked = function (b) return b == 0 and clickId ~= nil and _G.lastButton == clickId; end
    imgui.IsWindowFocused = function () return true; end
    ui.wm.open('journal');
    jw.V.page, jw.V.area, jw.V.done, jw.V.quest = 2, 1, 1, nil;
    frames(2); noErrors();
    eq(jw.V.quest, '0:0:c', 'the first picked');
    eq(shown('Take ointment to Aaveleon.'), true, 'its summary shown');
    eq(shown('Current'), true, 'its status');
    clickId = '##q0:1:c'; drawn = {};
    frames(1); clickId = nil; frames(1); noErrors();
    eq(jw.V.quest, '0:1:c', 'clicked: picked');
    eq(shown('No description.'), true, 'no text: said so');
    eq(jw.active(), true, 'the Journal in front takes the arrows');
    local e = { key = 0xC8, down = true };
    eq(jw.keyData(e), true, 'Up kept'); eq(e.blocked, true, 'from the game');
    frames(1);
    eq(jw.V.quest, '0:0:c', 'Up: the row above');
    jw.keyData({ key = 0xC8, down = true }); frames(1);
    eq(jw.V.quest, '0:0:c', 'stops at the top');
    jw.keyData({ key = 0xCD, down = true }); frames(1);
    eq(jw.V.done, 2, 'Right: Complete');
    jw.keyData({ key = 0xCB, down = true }); frames(1);
    eq(jw.V.done, 1, 'Left: Current');
    eq(jw.keyData({ key = 0x11, down = true }), false, 'other keys left alone');
    local st = {}; for k = 0, 255 do st[k] = 0x80; end
    jw.keyState(st);
    eq(st[0xC8] + st[0xD0] + st[0xCB] + st[0xCD], 0, 'arrows cleared from the key state'); eq(st[0x11], 0x80);
    -- missions
    jw.V.page, jw.V.mission = 3, nil; drawn = {};
    frames(2); noErrors();
    eq(jw.V.mission, 'Bastok Missions', 'the first storyline');
    jw.keyData({ key = 0xD0, down = true }); jw.keyData({ key = 0xD0, down = true }); drawn = {};
    frames(2); noErrors();
    eq(jw.V.mission, 'Chains of Promathia', 'Down twice');
    eq(shown('The Isle of Forgotten Saints'), true, 'its chapter');
    eq(shown('Vicissitudes'), true, 'its step');
    eq(shown('Find Louverance.'), true, 'its orders');
    -- the window not in front: the arrows are the game's
    imgui.IsWindowFocused = function () return false; end
    local now = jw.clock;
    jw.clock = function () return now() + 1; end
    eq(jw.active(), false, 'not in front');
    eq(jw.keyData({ key = 0xD0, down = true }), false, 'Down: the game\'s');
    jw.clock = now;
    W.text, imgui.IsItemClicked, imgui.IsWindowFocused = realText, realClicked, realFocused;
    journal.entry = realEntry;
    journal.forget();
    jw.V.page = 1;
end);

test('Duty List: the current mission and an area\'s quests on the HUD, switched, opened, sized by a setting', function ()
    local journal = require('modules.ui.journal');
    local duty = require('modules.ui.windows.duty');
    local jw = require('modules.ui.windows.journal');
    local hl = require('modules.ui.hudlayout');
    local files = {
        [55706] = { { 0, "A Sentry's Peril", "Client: Glenne\nSummary:\n Take ointment to Aaveleon." },
                    { 1, 'Waters of the Cheval', 'Client: Miageau\nSummary:\n Bring water from the river.' },
                    { 2, 'Rosel the Armorer', '' } },
        [55716] = { { 3, 'The Crystal Line', 'Mission Orders:\n Take the crystal to Cid.' } },
        [55719] = { { 101, 'Ancient Flames Beckon', '\n' },
                    { 325, '__The Road Forks', 'Mission Orders:\n Choose a path.' },
                    { 330, '____Emerald Waters', '' },
                    { 331, '______Vicissitudes', 'Mission Orders:\n Find Louverance.' } },
    };
    local realEntry = journal.entry;
    journal.entry = function (fid, k) return files[fid] and files[fid][k + 1]; end
    journal.forget();
    local saved = rawget(S, 'duty'); S.duty = nil;
    local function pkt(kind, bytes)
        local body = {};
        for i = 1, 32 do body[i] = string.char(bytes[i] or 0); end
        journal.packet_in({ id = 0x056, data = string.char(0x56, 0x14, 0, 0) .. table.concat(body) .. string.char(kind % 256, math.floor(kind / 256), 0, 0) });
    end
    for _, a in ipairs(journal.AREAS) do pkt(a.cur, {}); end
    -- Bastok mission 3, Zilart none, CoP 331; quests 0-2 under way in San d'Oria, 0 in Jeuno
    pkt(0xFFFF, { [1] = 1, [5] = 3, [9] = 0xFF, [10] = 0xFF, [13] = 331 % 256, [14] = 1, [25] = 110, [29] = 108 });
    pkt(0x0050, { [1] = 0x07 });
    pkt(0x0068, { [1] = 0x01 });
    duty.cache = nil;

    -- storylines: the ones begun (Zilart isn't), the first shown, the arrows wrap round and are kept
    local st, at = duty.stories();
    for _, it in ipairs(st) do eq(it.story ~= 'Rise of the Zilart', true, 'Zilart not begun: left out'); end
    eq(st[at].story, 'Bastok Missions', 'the first');
    duty.step('story', 1);
    eq(rawget(S.duty, 'story'), st[2].story, 'Next: kept in the settings');
    eq(select(2, duty.stories()), 2);
    duty.step('story', -1); duty.step('story', -1);
    eq(rawget(S.duty, 'story'), st[#st].story, 'Previous from the first: the last');
    S.duty.story = 'Chains of Promathia'; duty.cache = nil;
    local l = duty.layout();
    eq(l.mission.entry.title, 'The Road Forks', 'the mission');
    eq(l.mission.entry.step, 'Vicissitudes', 'its step');
    eq(l.mission.entry.lines[1], 'Find Louverance.', 'its orders');
    -- areas: those with quests under way
    local ar = duty.areas();
    eq(#ar, 2, "San d'Oria and Jeuno");
    eq(l.area.name, "San d'Oria"); eq(#l.area.entries, 3, 'three quests');
    eq(l.area.entries[1].lines[1], 'Take ointment to Aaveleon.', 'the summary, not the client');
    local function byTitle(t) for _, e in ipairs(duty.layout().area.entries) do if e.title == t then return e; end end end
    eq(l.area.entries[2].title, 'Rosel the Armorer', 'by name');
    eq(#byTitle('Rosel the Armorer').lines, 0, 'no text: the title alone');
    duty.step('area', 1); duty.cache = nil;
    eq(rawget(S.duty, 'area'), 3, 'Jeuno kept (its log)');
    eq(duty.layout().area.name, 'Jeuno');
    duty.step('area', 1); duty.cache = nil;
    eq(duty.layout().area.name, "San d'Oria", 'round again');
    -- how many: the setting, 0 to 5
    S.duty.quests = 2; duty.cache = nil;
    eq(#duty.layout().area.entries, 2, 'two shown');
    S.duty.quests = 0; duty.cache = nil;
    eq(duty.layout().area, nil, 'none: no quest heading');
    S.duty.quests = 9; eq(duty.count(), 5, 'at most five');
    S.duty.quests = 5; duty.cache = nil;
    -- a long objective: cut to its lines with "..."
    local long = journal.objective(journal.blocks('Summary:\n ' .. string.rep('word ', 200)));
    local cut = W.wrap(long, 100, 13);
    eq(#cut > 3, true, 'long enough to cut');
    files[55706][2][3] = 'Summary:\n ' .. string.rep('word ', 200);
    journal.forget(); duty.cache = nil;
    local e2 = byTitle('Waters of the Cheval');
    eq(#e2.lines, duty.QUEST_LINES, 'two lines at most');
    eq(e2.lines[#e2.lines]:sub(-3), '...', 'cut');
    eq(duty.height() > duty.HEAD, true, 'its height from what it holds');
    -- details off: names only, the panel shorter
    local full = duty.height();
    S.duty.details = false;
    local l = duty.layout();
    eq(l.mission.entry.step, nil, 'no step'); eq(#l.mission.entry.lines, 0, 'no mission text');
    for _, q in ipairs(l.area.entries) do eq(#q.lines, 0, 'no quest text'); end
    eq(duty.height() < full, true, 'shrinks to fit');
    S.duty.details = nil;
    eq(#duty.layout().mission.entry.lines > 0, true, 'on by default');

    -- a HUD element of the Duty kind; its home under the minimap (clear of its lines), right edges lined up,
    -- following it at any size and wherever it's moved
    local wm = require('modules.ui.wm');
    eq(hl.kind(wm.defs.duty), 'duty');
    local mst = wm.state('minimap');
    local mx, my = rawget(mst, 'x'), rawget(mst, 'y');
    for _, place in ipairs({ false, true }) do
        if place then mst.x, mst.y = 700, 60; else mst.x, mst.y = nil, nil; end
        for _, sz in ipairs({ 1, 1.5 }) do
            local was = S.scale;
            S.scale = sz;   -- the HUD's size: both grow
            local s1 = wm.baseS * sz;
            local okH, dx, dy = pcall(wm.hudHome, wm.defs.duty, s1, 1920, 1080, function (id) return id == 'minimap' and mst or {}; end);
            local nx, ny = mst.x, mst.y;
            if not place then nx, ny = wm.hudHome(wm.defs.minimap, s1, 1920, 1080); end
            local nw, nh = wm.hudBox(wm.defs.minimap, s1);
            local w = wm.hudBox(wm.defs.duty, s1);
            S.scale = was;
            eq(okH, true, 'its home');
            local at = (place and 'moved' or 'home') .. ' at ' .. sz;
            eq(math.abs(dx + w - (nx + nw)) <= 1, true, 'right edges lined up: ' .. at);
            eq(dy >= ny + nh + 18 * s1, true, 'below the minimap and its lines: ' .. at);
            eq(math.abs((dx + w / 2) - (nx + nw / 2)) <= 1, true, 'centred under the compass: ' .. at);
        end
    end
    mst.x, mst.y = mx, my;
    -- the Treasure Pool's home: under the Duty List (its live height), or the minimap when that isn't showing
    local function under(id, s1)
        local lx, ly = wm.hudHome(wm.defs.loot, s1, 1920, 1080, wm.state);
        local lw = wm.hudBox(wm.defs.loot, s1);
        local ox, oy = wm.hudHome(wm.defs[id], s1, 1920, 1080, wm.state);
        local ow, oh = wm.hudBox(wm.defs[id], s1);
        return math.abs(ly - (oy + oh + 12 * s1)) <= 1 and math.abs(lx + lw - (ox + ow)) <= 1, ly;
    end
    for _, sz in ipairs({ 1, 1.5 }) do
        local was = S.scale;
        S.scale = sz;
        local s1 = wm.baseS * sz;
        duty.cache = nil;
        local okFull, yFull = under('duty', s1);
        S.duty.details = false; duty.cache = nil;
        local okShort, yShort = under('duty', s1);
        S.duty.details = nil; duty.cache = nil;
        local dst = wm.state('duty');
        dst.open = false;
        local okClosed = under('minimap', s1);
        dst.open = true;
        local realVis = wm.defs.duty.visible;
        wm.defs.duty.visible = function () return false; end
        local okEmpty = under('minimap', s1);
        wm.defs.duty.visible = realVis;
        S.scale = was;
        local at = ' at ' .. sz;
        eq(okFull, true, 'the pool under the Duty List' .. at);
        eq(okShort and yShort < yFull, true, 'details off: the pool comes up with it' .. at);
        eq(okClosed, true, 'Duty List hidden: the pool under the minimap' .. at);
        eq(okEmpty, true, 'Duty List with nothing to show: under the minimap' .. at);
    end
    local kinds = {};
    for _, k in ipairs(hl.KINDS) do kinds[#kinds + 1] = k[2]; end
    eq(table.concat(kinds, ','), 'System,Hotbars,Duty');

    -- drawn; a click opens the entry in the Journal; the wiki button, when there's a helper
    local wikibtn = require('modules.ui.wikibtn');
    local realClicked, realWiki = imgui.IsItemClicked, wikibtn.helper;
    local clickId;
    imgui.IsItemClicked = function (b) return b == 0 and clickId ~= nil and _G.lastButton == clickId; end
    wikibtn.helper = function () return nil; end
    _G.lastIds = {};
    ui.wm.close('journal');
    frames(2); noErrors();
    eq(_G.lastIds['##dutym'], true, 'the mission drawn');
    eq(_G.lastIds['##dutyq1wiki'], nil, 'no wiki helper: no button');
    clickId = '##dutyq2';
    frames(1); clickId = nil; noErrors();
    eq(ui.wm.isOpen('journal'), true, 'the Journal opened');
    eq(jw.V.page, 2); eq(jw.V.quest, '0:2:c', 'on that quest (the second by name)');
    clickId = '##dutym';
    frames(1); clickId = nil;
    eq(jw.V.page, 3); eq(jw.V.mission, 'Chains of Promathia', 'on that storyline');
    eq(_G.lastIds['##jwiki'], nil, 'no wiki helper: none in the Journal either');
    local asked, kind;
    wikibtn.helper = function () return { lookup = function (title, k) asked, kind = title, k; return true; end }; end
    frames(1);
    clickId = '##dutyq1wiki';
    frames(1); clickId = nil; noErrors();
    eq(asked, "A Sentry's Peril", 'its wiki page asked for by name'); eq(kind, 'quest');
    -- a globe, not a letter: its rim, the equator, a meridian
    local rec = { circles = {}, lines = 0, curves = 0 };
    local gdl = { AddCircle = function (_, c, r) rec.circles[#rec.circles + 1] = r; end,
                  AddLine = function () rec.lines = rec.lines + 1; end,
                  AddBezierQuadratic = function () rec.curves = rec.curves + 1; end };
    wikibtn.globe(gdl, 10, 10, 8, 0xFFFFFFFF, 1);
    eq(rec.circles[1], 8); eq(rec.lines, 1, 'the equator'); eq(rec.curves, 2, 'the meridian');
    clickId = '##dutymwiki';
    frames(1); clickId = nil;
    eq(kind, 'mission', "the mission's");
    -- the Journal's: on the picked mission and quest
    asked, kind = nil, nil;
    clickId = '##jwiki';
    frames(1); clickId = nil; noErrors();
    eq(kind, 'mission', "the Journal's mission"); eq(asked ~= nil, true);
    jw.V.page = 2; frames(1);
    clickId = '##jwiki';
    frames(1); clickId = nil; noErrors();
    eq(kind, 'quest', "the Journal's quest"); eq(asked, 'Rosel the Armorer', 'the picked quest (0:2)');
    -- the button just after the name (XIV's header buttons), not off at the panel's edge: a longer name moves it
    -- by the difference in width; a name too long for the line keeps it at the edge. The pad's nav stops on it
    -- (a W.hit item) and its press opens the page
    local W = require('modules.ui.widgets');
    local th = require('modules.ui.theme');
    local bShort = jw.titleButton(100, 600, 'Rosel the Armorer');
    local bLong = jw.titleButton(100, 600, 'Waters of the Cheval');
    eq(math.abs(bShort - (100 + W.measure('Rosel the Armorer', 20) + 8 * th.s)) < 0.5, true, 'just after the name');
    eq(math.abs((bLong - bShort) - (W.measure('Waters of the Cheval', 20) - W.measure('Rosel the Armorer', 20))) < 0.5,
        true, 'a longer name: further along');
    eq(bShort + 18 * th.s < 100 + 600 - 50, true, 'not at the edge');
    local narrow = jw.titleButton(100, 60, 'Waters of the Cheval');
    eq(narrow <= 100 + 60 - 18 * th.s + 0.5, true, 'too long for the line: inside it, at the edge');
    local navs = {};
    local realNav = W.navItem;
    W.navItem = function (id, ...) navs[id] = true; return realNav(id, ...); end
    frames(1);
    W.navItem = realNav;
    eq(navs['##jwiki'], true, "a stop for the pad's nav");
    jw.V.quest = '0:2:c'; frames(1);
    -- no lookup yet: slash
    wikibtn.helper = function () return { slash = function (title) asked, kind = title, 'slash'; end }; end
    clickId = '##jwiki';
    frames(1); clickId = nil; noErrors();
    eq(kind, 'slash', 'slash when there is no lookup');
    jw.V.page = 3; frames(1);
    -- the arrows together at the left of the heading, at fixed places whatever the label
    local realPos, realBtn, at, pos = imgui.SetCursorScreenPos, imgui.InvisibleButton, nil, {};
    imgui.SetCursorScreenPos = function (p, ...) at = p; return realPos(p, ...); end
    imgui.InvisibleButton = function (id, ...) pos[id] = at; return realBtn(id, ...); end
    local function arrowsAt()
        pos = {}; frames(1);
        return pos['##dutypstory'], pos['##dutynstory'], pos['##dutyparea'], pos['##dutynarea'];
    end
    local p1, n1, pa1, na1 = arrowsAt();
    local s1 = require('modules.ui.theme').s;
    for _, pair in ipairs({ { p1, n1, 'story' }, { pa1, na1, 'area' } }) do
        local p, n = pair[1], pair[2];
        eq(p ~= nil and n ~= nil, true, 'both arrows: ' .. pair[3]);
        eq(math.abs(n[1] - (p[1] + (duty.ARROW + 2) * s1)) < 0.5, true, 'side by side: ' .. pair[3]);
        eq(duty.labelX(p[1], s1) >= n[1] + duty.ARROW * s1, true, 'the label after them: ' .. pair[3]);
    end
    duty.step('story', 1); duty.step('area', 1); duty.cache = nil;
    local p2, n2, pa2, na2 = arrowsAt();
    duty.step('story', -1); duty.step('area', -1); duty.cache = nil;
    eq(p2[1] == p1[1] and n2[1] == n1[1] and pa2[1] == pa1[1] and na2[1] == na1[1], true, 'the same places for another label');
    imgui.SetCursorScreenPos, imgui.InvisibleButton = realPos, realBtn;
    clickId = '##dutynstory';
    frames(1); clickId = nil;
    eq(rawget(S.duty, 'story') ~= 'Chains of Promathia', true, 'the arrow switched the storyline');
    -- nothing to show: hidden
    journal.forget();
    for _, a in ipairs(journal.AREAS) do pkt(a.cur, {}); end
    S.journal.logs.FFFF = nil; S.journal.logs.FFFE = nil;
    duty.cache = nil;
    eq(duty.visible(), false, 'nothing under way: hidden');
    frames(1); noErrors();

    imgui.IsItemClicked = realClicked;
    wikibtn.helper = realWiki;
    journal.entry = realEntry; journal.forget();
    S.duty = saved; ui.wm.close('journal'); jw.V.page = 1;
end);

test('Journal key items: names as a list shows them (first letter a capital), no wiki button', function ()
    local journal = require('modules.ui.journal');
    local jw = require('modules.ui.windows.journal');
    local wikibtn = require('modules.ui.wikibtn');
    -- the client's files hold only the in-sentence form; proper nouns are already capitals
    eq(journal.kiName('job gesture: summoner'), 'Job gesture: summoner');
    eq(journal.kiName('map of the Windurst area'), 'Map of the Windurst area');
    eq(journal.kiName('Holla gate crystal'), 'Holla gate crystal');
    eq(journal.kiName('\226\153\170Fenrir whistle'), 'Fenrir whistle', "the mounts' note left off");
    local NAMES = { [1752] = 'job gesture: summoner', [387] = 'map of the Windurst area', [3081] = '\226\153\170Fenrir whistle' };
    local realHas, realStr = player.HasKeyItem, resource.GetString;
    player.HasKeyItem = function (_, id) return NAMES[id] ~= nil; end
    resource.GetString = function (self, t, id)
        if t == 'keyitems.names' then return NAMES[id]; end
        if realStr then return realStr(self, t, id); end
    end
    journal.forgetKeyItems();
    local got = {};
    for _, k in ipairs(journal.keyItems()) do got[k.id] = k; end
    eq(got[1752].name, 'Job gesture: summoner'); eq(got[387].name, 'Map of the Windurst area');
    eq(got[3081].name, 'Fenrir whistle'); eq(got[3081].group, 'Mounts'); eq(got[387].group, 'Maps');
    -- the Key Items page: no wiki button, even with a wiki helper
    local realWiki = wikibtn.helper;
    wikibtn.helper = function () return { lookup = function () return true; end }; end
    ui.wm.open('journal'); jw.V.page = 1; jw.V.ki = 1752;
    _G.lastIds = {};
    frames(2); noErrors();
    eq(_G.lastIds['##jwiki'], nil, 'no wiki button on a key item');
    -- looking at a new one marks it seen but moves nothing: Recently Obtained keeps it until the Journal closes
    local j = rawget(journal.S, 'journal');
    j.ki_new['387'], j.ki_new['1752'] = os.time(), os.time();
    journal.forgetKeyItems();
    local realPos, realBtn, realClicked, realClock = imgui.SetCursorScreenPos, imgui.InvisibleButton, imgui.IsItemClicked, jw.clock;
    local t = 100;
    jw.clock = function () return t; end
    local at, rows, clickId = nil, {}, nil;
    imgui.SetCursorScreenPos = function (p, ...) at = p; return realPos(p, ...); end
    imgui.InvisibleButton = function (id, ...) if tostring(id):find('^##ki') then rows[id] = at and at[2]; end return realBtn(id, ...); end
    imgui.IsItemClicked = function (b) return b == 0 and clickId ~= nil and _G.lastButton == clickId; end
    jw.V.ki = 3081;   -- an old one picked: the new ones not looked at yet
    frames(1); t = t + 0.02;
    local before = {};
    for id, y in pairs(rows) do before[id] = y; end
    eq(before['##kiRecently Obtained387'] ~= nil and before['##kiRecently Obtained1752'] ~= nil, true, 'both new ones at the top');
    clickId = '##kiRecently Obtained387';
    frames(1); clickId = nil; t = t + 0.02;
    eq(jw.V.ki, 387, 'picked');
    eq(rawget(j.ki_new, '387'), nil, 'seen');
    rows = {}; frames(2); t = t + 0.04;
    local same = true;
    for id, y in pairs(before) do if rows[id] ~= y then same = false; end end
    for id in pairs(rows) do if before[id] == nil then same = false; end end
    eq(same, true, 'no row moved');
    -- closed and opened again: the one looked at has left Recently Obtained
    ui.wm.close('journal'); t = t + 5; ui.wm.open('journal');
    rows = {}; frames(1);
    eq(rows['##kiRecently Obtained387'], nil, 'gone from Recently Obtained once reopened');
    eq(rows['##kiRecently Obtained1752'] ~= nil, true, 'the one not looked at stays');
    imgui.SetCursorScreenPos, imgui.InvisibleButton, imgui.IsItemClicked, jw.clock = realPos, realBtn, realClicked, realClock;
    j.ki_new['1752'] = nil;
    wikibtn.helper = realWiki;
    player.HasKeyItem, resource.GetString = realHas, realStr;
    journal.forgetKeyItems(); journal.keyItems();
    ui.wm.close('journal');
end);

test('Duty List and Journal: first look is your nation (storyline, quest area), a saved choice wins', function ()
    local journal = require('modules.ui.journal');
    local duty = require('modules.ui.windows.duty');
    local jw = require('modules.ui.windows.journal');
    local function pkt(kind, bytes)
        local body = {};
        for i = 1, 32 do body[i] = string.char(bytes[i] or 0); end
        journal.packet_in({ id = 0x056, data = string.char(0x56, 0x14, 0, 0) .. table.concat(body) .. string.char(kind % 256, math.floor(kind / 256), 0, 0) });
    end
    local function quests(logs)   -- area log -> has a quest under way
        for _, a in ipairs(journal.AREAS) do pkt(a.cur, logs[a.log] and { 1 } or {}); end
    end
    local savedDuty, realNation, realHas = rawget(S, 'duty'), journal.nation, player.GetNation;
    S.duty = nil;

    -- the nation: the game's own player data, else the current missions' packet
    player.GetNation = function () return 2; end
    eq(journal.nation(), 2, "the game's");
    player.GetNation = function () return 9; end
    pkt(0xFFFF, { 1 });
    eq(journal.nation(), 1, "not known in memory: the missions' packet");

    -- the storyline: your nation's, else the earliest (the list's first)
    local list = { { story = "San d'Oria Missions", log = 0 }, { story = 'Rise of the Zilart', log = 3 },
                   { story = 'Chains of Promathia', log = 6 } };
    for nation, want in pairs({ [0] = 1, [1] = 1, [2] = 1 }) do
        journal.nation = function () return nation; end
        local l = { { story = ({ [0] = "San d'Oria", 'Bastok', 'Windurst' })[nation] .. ' Missions', log = nation },
                    list[2], list[3] };
        eq(journal.homeStory(l), want, 'nation ' .. nation .. ': its missions');
    end
    journal.nation = function () return 1; end
    eq(journal.homeStory({ list[2], list[3] }), 1, 'no nation line: the earliest');
    journal.nation = function () return nil; end
    eq(journal.homeStory(list), 1, 'nation unknown: the first');

    -- the quest area: your nation's when it has quests under way, else the first that has, in release order
    quests({ [0] = true, [1] = true, [2] = true, [3] = true });
    for nation = 0, 2 do
        journal.nation = function () return nation; end
        eq(journal.AREAS[journal.homeArea()].log, nation, 'nation ' .. nation .. ': its quests');
        duty.cache = nil;
        local all, at = duty.areas();
        eq(all[at].area.log, nation, 'the Duty List: nation ' .. nation);
    end
    journal.nation = function () return 0; end
    quests({ [2] = true, [3] = true });
    eq(journal.AREAS[journal.homeArea()].log, 2, "none at home: the next with quests (Windurst before Jeuno)");
    local all, at = duty.areas();
    eq(all[at].area.log, 2);
    S.duty.area = 3;   -- a choice made with the arrows wins
    all, at = duty.areas();
    eq(all[at].area.log, 3, 'a saved choice wins');
    eq(rawget(S.duty, 'story'), nil, 'the default is not saved');

    -- the Journal's Quests page, first look: the same
    journal.nation = function () return 1; end
    quests({ [1] = true, [3] = true });
    jw.V.area = nil; jw.V.page = 2;
    ui.wm.open('journal'); frames(1); noErrors();
    eq(jw.V.area, 2, "the Journal: Bastok's quests");
    ui.wm.close('journal'); jw.V.page = 1;

    quests({});
    rawget(S, 'journal').logs.FFFF = nil;
    journal.nation, player.GetNation = realNation, realHas;
    S.duty = savedDuty; duty.cache = nil;
end);

test('Duty List: finished storylines leave it (by the game log), the next shows; a setting brings them back', function ()
    local journal = require('modules.ui.journal');
    local duty = require('modules.ui.windows.duty');
    local function pkt(kind, bytes)
        local body = {};
        for i = 1, 32 do body[i] = string.char(bytes[i] or 0); end
        journal.packet_in({ id = 0x056, data = string.char(0x56, 0x14, 0, 0) .. table.concat(body) .. string.char(kind % 256, math.floor(kind / 256), 0, 0) });
    end
    local savedDuty, realMissions, realNation = rawget(S, 'duty'), journal.missions, journal.nation;
    S.duty = nil;
    local logs = rawget(S, 'journal').logs;
    local savedD0 = logs['00D0'];

    -- the end of a line: its own last entry (value lines), or its last mission complete (the others)
    eq(journal.finished({ log = 6, value = 850 }), true, 'Promathia: The Last Verse');
    eq(journal.finished({ log = 6, value = 840 }), false, 'Promathia: Dawn');
    eq(journal.finished({ log = 12, value = 999 }), true, 'Adoulin: fin');
    eq(journal.finished({ log = 13, value = 334 }), false, 'Rhapsodies never ends');
    pkt(0x00D0, { [8 + 3] = 0x80 });   -- Bastok's 23 (9-2) complete
    eq(journal.finished({ log = 1, value = 0xFFFF }), true, "Bastok's 9-2 complete");
    eq(journal.finished({ log = 0, value = 0xFFFF }), false, "San d'Oria's not");

    local function line(story, log, value) return { story = story, log = log, value = value, name = story .. ' now', current = true }; end
    local list = { line('Bastok Missions', 1, 0xFFFF), line('Rise of the Zilart', 3, 31),
                   line('Chains of Promathia', 6, 840), line("Rhapsodies of Vana'diel", 13, 334) };
    journal.missions = function () return { known = true, list = list }; end
    journal.nation = function () return 1; end
    local function shown()
        local all, at = duty.stories();
        local names = {};
        for _, it in ipairs(all) do names[#names + 1] = it.story; end
        return table.concat(names, ','), at and all[at].story;
    end
    local names, at = shown();
    eq(names, "Chains of Promathia,Rhapsodies of Vana'diel", 'the finished ones left out');
    eq(at, 'Chains of Promathia', 'the next in release order in their place');
    S.duty.story = 'Rise of the Zilart';   -- saved, now finished
    names, at = shown();
    eq(at, 'Chains of Promathia', 'a saved finished one falls to the next');
    S.duty.hide_finished = false;
    names, at = shown();
    eq(names, "Bastok Missions,Rise of the Zilart,Chains of Promathia,Rhapsodies of Vana'diel", 'the setting off: every one begun');
    eq(at, 'Rise of the Zilart', 'and the saved one is back');
    S.duty.hide_finished = nil; S.duty.story = nil;
    -- every one finished: no mission part at all
    list = { line('Bastok Missions', 1, 0xFFFF), line('Rise of the Zilart', 3, 31) };
    duty.cache = nil;
    local l = duty.layout();
    eq(l == nil or l.mission == nil, true, 'no storyline heading');

    logs['00D0'] = savedD0;
    journal.missions, journal.nation = realMissions, realNation;
    S.duty = savedDuty; duty.cache = nil;
end);

test('currency: the server\'s 0x113/0x118 read and kept, the window draws', function ()
    local currency = require('modules.ui.currency');
    local cw = require('modules.ui.windows.currency');
    local function le(v, n) local t = {}; for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(t); end
    local function put(buf, off, v, n) return buf:sub(1, off) .. le(v, n) .. buf:sub(off + n + 1); end
    ui.wm.open('currency');
    frames(2); noErrors();                       -- nothing from the server yet
    local d = string.rep('\0', 0x104);
    d = put(d, 0x04, 12345, 4);                  -- conquest points (San d'Oria)
    d = put(d, 0x10, 77, 2);                     -- beastmen's seals
    d = put(d, 0x98, 1500000, 4);                -- zeni
    currency.packet_in({ id = 0x113, data = d });
    local e = string.rep('\0', 0x20);
    currency.packet_in({ id = 0x118, data = put(e, 0x04, 4200, 4) });   -- bayld
    local got = {};
    for _, g in ipairs(currency.groups()) do for _, it in ipairs(g.list) do got[it.name] = it.value; end end
    eq(got["Conquest Points (San d'Oria)"], 12345, 'conquest');
    eq(got["Beastmen's Seals"], 77, 'seals');
    eq(got['Zeni'], 1500000, 'zeni');
    eq(got['Bayld'], 4200, 'bayld');
    eq(got['Mweya Plasm Corpuscles'], 0, 'in the packet, none');
    eq(cw.fmt(1500000), '1,500,000');
    eq(type(rawget(currency.C(), 'p113')), 'string', 'kept in the settings');
    currency.packet_in({ id = 0x113, data = d });
    eq(currency.packet(0x113), d, 'the same bytes back');
    -- the list leaves out empty ones unless asked; searching looks everywhere
    cw.V.group = 1;
    eq(#cw.rows(currency.groups()), 1, 'only the conquest points held');
    cw.V.search[1] = 'zeni';
    eq(#cw.rows(currency.groups()), 1, 'search finds zeni');
    cw.V.search[1] = '';
    for n = 1, #currency.GROUPS do cw.V.group = n; frames(1); noErrors(); end
    cw.V.empty = true; frames(1); noErrors();
    cw.V.group, cw.V.empty = 1, false;
    ui.wm.close('currency');
end);

test('system configuration: the game\'s settings through its own get/set, every page draws', function ()
    local gc = require('modules.ui.gameconfig');
    local sc = require('modules.ui.windows.sysconfig');
    local vals = { [9] = 100, [10] = 40, [65] = -1, [146] = 0, [27] = -2139062144 }   -- 27 = 0x80808080 as int32
    local ranges = { [9] = { 0, 100, 100 }, [10] = { 0, 100, 100 }, [65] = { -1, 60, -1 }, [146] = { 0, -1, 0 },
        [27] = { 0, -1, -2139062144 } };
    local sets = {};
    local saved = gc.backend;
    gc.backend = {
        get = function (id) return vals[id] or 0; end,
        set = function (id, v) vals[id] = v; sets[#sets + 1] = id; return 0; end,
        info = function (id) local r = ranges[id] or { 0, 1, 0 }; return { min = r[1], max = r[2], def = r[3] }; end,
    };
    eq(gc.ready(), true, 'ready');
    eq(gc.set(9, 150), true, 'clamped set'); eq(vals[9], 100, 'clamped to 100');
    gc.set(10, 55); eq(vals[10], 55, 'music');
    eq(gc.set(10, 55), true, 'same value'); eq(#sets, 1, 'not set again');
    -- effects bits: party -> monsters hidden
    local b = sc.effectBit(3, 2);
    eq(b, 10, 'party -> monster is bit 10 (0x400)');
    gc.setBit(146, b, true); eq(vals[146], 0x400, 'bit set');
    eq(gc.bit(146, b), true); gc.setBit(146, b, false); eq(vals[146], 0, 'bit cleared');
    -- colours round trip through int32
    local r, g, bb = sc.rgb(vals[27]);
    eq(r, 0x80); eq(g, 0x80); eq(bb, 0x80);
    gc.set(27, sc.pack(0xA0, 0x50, 0x40)); eq(vals[27], 0x80A05040 - 0x100000000, 'stored as int32');
    r, g, bb = sc.rgb(vals[27]); eq(r, 0xA0); eq(g, 0x50); eq(bb, 0x40);
    ui.wm.open('sysconfig');
    for n = 1, #sc.PAGES do sc.V.page = n; frames(2); noErrors(); end
    sc.V.page, sc.V.colour = 5, 27; frames(1); noErrors();
    sc.V.page, sc.V.colour = 1, nil;
    ui.wm.close('sysconfig');
    gc.backend = saved;
end);

test('trade: an offer of items and gil goes to the targeted NPC as 0x036', function ()
    local trade = require('modules.ui.trade');
    local tw = require('modules.ui.windows.trade');
    local realT, realN, realF, realS = target.GetTargetIndex, entity.GetName, entity.GetSpawnFlags, rawget(entity, 'GetServerId');
    -- target a monster: no one to trade with
    eq(trade.target(), nil, 'a monster is not an NPC to trade with');
    target.GetTargetIndex = function () return 7; end
    entity.GetName = function (_, i) return i == 7 and 'Telepoint' or realN(_, i); end
    entity.GetSpawnFlags = function (_, i) return i == 7 and 0x02 or realF(_, i); end
    rawset(entity, 'GetServerId', function (_, i) return i == 7 and 0x01011234 or 0; end);
    local npc = trade.target();
    eq(npc and npc.name, 'Telepoint', 'the NPC');
    trade.clear();
    local inv = require('modules.ui.game').bagItems(0);
    eq(trade.add(inv[1], 2), true, 'two of the stack');
    eq(trade.add(inv[1], 9), true, 'same item again');
    eq(#trade.offer, 1, 'one entry'); eq(trade.offer[1].count, 3, 'clamped to what you have');
    trade.offer[1].count = 2;
    trade.gil = 500;
    local p = trade.packet(npc);
    eq(#p, 0x40, '0x40 bytes'); eq(p[1], 0x36); eq(p[2], 0x20, '16 units');
    eq(p[5] + p[6] * 256 + p[7] * 65536 + p[8] * 16777216, 0x01011234, 'server id');
    eq(p[9] + p[10] * 256, 500, 'gil first'); eq(p[0x30 + 1], 0, 'gil = index 0');
    eq(p[13], 2, 'item count'); eq(p[0x31 + 1], 1, 'item index');
    eq(p[0x3A + 1], 7, 'target index'); eq(p[0x3C + 1], 2, 'two entries');
    local before = #packets;
    eq(trade.send(npc), true, 'sent');
    eq(#packets, before + 1); eq(packets[#packets].id, 0x36);
    eq(#trade.offer, 0, 'cleared after'); eq(trade.gil, 0);
    local ok, why = trade.send(npc);
    eq(ok, false); eq(why, 'Put something in the trade.');
    -- the window, with an item offered from the Inventory
    tw.open(ui.wm, inv[1]);
    eq(#trade.offer, 1, 'offered from the inventory');
    frames(2); noErrors();
    for n = 1, 9 do trade.add({ bag = 0, index = n + 10, id = 4112, count = 1, name = 'x' }); end
    eq(#trade.offer, 8, 'eight at most');
    trade.clear(); ui.wm.close('trade');
    target.GetTargetIndex, entity.GetName, entity.GetSpawnFlags = realT, realN, realF;
    rawset(entity, 'GetServerId', realS);
end);

test('inventory: Trade shows only with an NPC or another player targeted, names them; a player is asked, the item goes in', function ()
    local trade = require('modules.ui.trade');
    local ptrade = require('modules.ui.ptrade');
    local realT, realN, realF, realS = target.GetTargetIndex, entity.GetName, entity.GetSpawnFlags, rawget(entity, 'GetServerId');
    local realKind, realClicked, realOn = trade.kindOf, imgui.IsItemClicked, ptrade.enabled;
    local current, kinds, rclickId = 0, { [7] = 'npc', [8] = 'player', [9] = 'self', [5] = 'enemy', [10] = 'npc' }, nil;
    local names = { [7] = 'Telepoint', [8] = 'Petpal', [9] = 'Natghast', [10] = '_6t2' };
    local ok, err = pcall(function ()
        target.GetTargetIndex = function () return current; end
        entity.GetName = function (_, i) return names[i] or realN(_, i); end
        entity.GetSpawnFlags = function (_, i) return (i == 8 or i == 9) and 0x01 or ((i == 7 or i == 10) and 0x02 or realF(_, i)); end
        rawset(entity, 'GetServerId', function (_, i) return i == 8 and 0x01022222 or (i == 7 and 0x01011234 or 0); end);
        trade.kindOf = function (i) return kinds[i]; end
        imgui.IsItemClicked = function (b) return b == 1 and rclickId ~= nil and _G.lastButton == rclickId; end
        ptrade.enabled = true;
        ui.wm.open('inventory');
        local function menuRows()
            W.menu = nil;
            rclickId = '##it0_1'; frames(1); rclickId = nil;
            local labels = {};
            for _, r in ipairs(W.menu and W.menu.items or {}) do labels[#labels + 1] = r[1]; end
            return table.concat(labels, '|'), W.menu;
        end
        local function has(rows, text) return rows:find(text, 1, true) ~= nil; end
        current = 0;
        eq(has(menuRows(), 'Trade'), false, 'nothing targeted: no Trade');
        current = 5;
        eq(has(menuRows(), 'Trade'), false, 'a monster: no Trade');
        current = 9;
        eq(has(menuRows(), 'Trade'), false, 'yourself: no Trade');
        current = 10;
        eq(has(menuRows(), 'Trade'), false, 'a door: no Trade');
        current = 7;
        local rows, menu = menuRows();
        eq(has(rows, 'Trade with Telepoint'), true, 'an NPC: Trade with it');
        current = 8;
        rows, menu = menuRows();
        eq(has(rows, 'Trade with Petpal'), true, 'a player: Trade with them');
        -- Trade with Petpal: the game's trade request (0x032), then the Potion goes in once they accept
        local row;
        for _, r in ipairs(menu.items) do if r[1] == 'Trade with Petpal' then row = r; end end
        local before = #packets;
        row[2]();
        eq(#packets, before + 1, 'one request'); eq(packets[#packets].id, 0x32, 'a trade request');
        eq(ptrade.state, 'asking');
        local function u32(v) return string.char(v % 256, math.floor(v / 256) % 256, math.floor(v / 65536) % 256, math.floor(v / 16777216) % 256); end
        ptrade.packet_in({ id = 0x022, data = u32(0) .. u32(0x01022222) .. u32(0) .. string.char(8, 0, 0, 0) });
        eq(ptrade.state, 'open', 'they accepted');
        eq(#packets, before + 2, 'the item put in'); eq(packets[#packets].id, 0x34, 'into the trade');
        ptrade.cancel();
        -- Ex: no Trade to a player; an NPC still takes it
        eq(trade.toPlayer({ res = { Flags = 0x4000 } }), false, 'Ex: not to a player');
        eq(trade.toPlayer({ res = { Flags = 0x8000 } }), true, 'Rare: a player may');
        local okEx, whyEx = trade.tradeTo(ui.wm, { bag = 0, index = 1, id = 4112, count = 1, res = { Flags = 0x4000 } },
            { kind = 'player', e = { name = 'Petpal', serverId = 0x01022222, index = 8 } });
        eq(okEx, false, 'refused'); eq(whyEx, "Can't be traded to a player.");
        noErrors();
    end);
    target.GetTargetIndex, entity.GetName, entity.GetSpawnFlags = realT, realN, realF;
    rawset(entity, 'GetServerId', realS);
    trade.kindOf, imgui.IsItemClicked, ptrade.enabled = realKind, realClicked, realOn;
    pcall(ptrade.cancel);
    ptrade.state, ptrade.with, ptrade.pending = nil, nil, nil;
    W.menu = nil;
    pcall(ui.wm.close, 'ptrade'); pcall(ui.wm.close, 'trade');
    ui.wm.close('inventory');
    if not ok then error(err, 0); end
end);

test('inventory: an item goes on a hotbar by dragging; in gamepad mode its menu has Set to cross hotbar (the palette)', function ()
    local savedPad, realClicked = package.loaded['modules.pad.init'], imgui.IsItemClicked;
    local mode, rclickId = 'mouse', nil;
    local ok, err = pcall(function ()
        local real = require('modules.pad.init');
        package.loaded['modules.pad.init'] = setmetatable({ inputMode = function () return mode; end }, { __index = real });
        imgui.IsItemClicked = function (b) return b == 1 and rclickId ~= nil and _G.lastButton == rclickId; end
        ui.wm.open('inventory');
        local function rows()
            W.menu = nil;
            rclickId = '##it0_1'; frames(1); rclickId = nil;
            local labels = {};
            for _, r in ipairs(W.menu and W.menu.items or {}) do labels[#labels + 1] = r[1]; end
            return table.concat(labels, '|');
        end
        local r = rows();
        eq(r:find('hotbar', 1, true), nil, 'mouse mode: no hotbar row (dragged instead)');
        mode = 'pad';
        r = rows();
        eq(r:find('Set to cross hotbar...', 1, true) ~= nil, true, 'gamepad mode: Set to cross hotbar');
        eq(r:find('drag it', 1, true), nil, 'no greyed drag row');
        noErrors();
    end);
    package.loaded['modules.pad.init'], imgui.IsItemClicked = savedPad, realClicked;
    W.menu = nil;
    ui.wm.close('inventory');
    if not ok then error(err, 0); end
end);

test('interact: right-click talks to NPCs, attacks enemies, opens menus for players; items dropped on NPCs trade', function ()
    local interact = require('modules.ui.interact');
    interact.shiftHeld = function () return false; end   -- (the real one reads the keyboard)
    local targeting = require('modules.targeting.init');
    local realAt, realN, realF, realS, realT = targeting.at, entity.GetName, entity.GetSpawnFlags, rawget(entity, 'GetServerId'), target.GetTargetIndex;
    local current = 5;
    target.GetTargetIndex = function () return current; end
    local realSet = targeting.set;
    targeting.set = function (i) current = i; end
    entity.GetName = function (_, i) return i == 7 and 'Telepoint' or realN(_, i); end
    entity.GetSpawnFlags = function (_, i) return i == 7 and 0x02 or realF(_, i); end
    rawset(entity, 'GetServerId', function (_, i) return i == 7 and 0x0101 or 0; end);
    eq(interact.kind(5), 'enemy'); eq(interact.kind(7), 'npc'); eq(interact.kind(2), 'player'); eq(interact.kind(1), 'self');
    -- an NPC: targeted, then the game's talk action (packet 0x01A), no key
    local taps = {};
    interact.keys = { tap = function (k, n) taps[#taps + 1] = k; end };
    local pkt = require('modules.ui.pkt');
    local out = {};
    pkt.out = function (id, t) out[#out + 1] = { id = id, t = t }; end
    targeting.at = function () return 7; end
    eq(interact.onRightClick(10, 10), true, 'taken');
    eq(current, 7, 'NPC targeted');
    local t0 = os.clock(); while os.clock() - t0 < 0.1 do end
    interact.tick();
    pkt.out = nil;
    eq(out[1] and out[1].id, 0x1A, 'the talk action'); eq(out[1].t[9], 7, 'on it');
    eq(#taps, 0, 'no Enter');
    -- an enemy: attack
    local n0 = #sent;
    targeting.at = function () return 5; end
    interact.onRightClick(10, 10);
    t0 = os.clock(); while os.clock() - t0 < 0.1 do end
    interact.tick();
    eq(sent[#sent], '/attack <t>', 'attacks'); eq(#sent, n0 + 1);
    local function labelsOf()
        local l = {};
        for _, it in ipairs(W.menu.items) do l[it[1]] = it; end
        return l;
    end
    -- a party member (index 2), you not leading: tell, trade; no invite, no kick
    targeting.at = function () return 2; end
    W.menu = nil;
    interact.onRightClick(10, 10);
    eq(W.menu ~= nil, true, 'menu open');
    local labels = labelsOf();
    eq(labels['Send tell'] ~= nil and labels['Trade'] ~= nil, true, 'player items');
    eq(labels['Invite to party'], nil, 'already in the party');
    eq(labels['Kick from party'], nil, 'not the leader');
    -- leading: promote and kick
    rawset(party, 'GetAlliancePartyLeaderServerId1', function () return 1000; end);
    W.menu = nil;
    interact.onRightClick(10, 10);
    labels = labelsOf();
    labels['Kick from party'][2]();
    eq(sent[#sent], '/pcmd kick "Someone"', 'kick by name');
    labels['Promote to leader'][2]();
    eq(sent[#sent], '/pcmd leader "Someone"', 'promote by name');
    frames(1); noErrors();
    -- someone not in the party: invite
    local realN2, realF2 = entity.GetName, entity.GetSpawnFlags;
    entity.GetName = function (_, i) return i == 3 and 'Stranger' or realN2(_, i); end
    entity.GetSpawnFlags = function (_, i) return i == 3 and 0x01 or realF2(_, i); end
    targeting.at = function () return 3; end
    W.menu = nil;
    interact.onRightClick(10, 10);
    labels = labelsOf();
    eq(labels['Kick from party'], nil, 'not a member');
    labels['Invite to party'][2]();
    eq(sent[#sent], '/pcmd add "Stranger"', 'invite by name');
    entity.GetName, entity.GetSpawnFlags = realN2, realF2;
    W.menu = nil;
    -- yourself in the world (with click-to-target-self on): your own menu
    targeting.at = function () return 1; end
    eq(interact.onRightClick(10, 10), true, 'yourself: your menu');
    eq(W.menu ~= nil, true, 'your menu');
    W.menu = nil;
    -- yourself on the party list: Leave party
    eq(interact.menu(1, game.party()[1]), true, 'party list: your menu');
    labels = labelsOf();
    labels['Leave party'][2]();
    eq(sent[#sent], '/pcmd leave', 'leave');
    eq(labels['Disband'] ~= nil, true, 'the leader may disband it');
    -- a member in another zone (no index): tell, kick, no trade
    W.menu = nil;
    eq(interact.menu(0, { slot = 1, name = 'Faraway', index = 0 }), true, 'far member');
    labels = labelsOf();
    eq(labels['Send tell'] ~= nil and labels['Trade'] == nil, true, 'tell, no trade');
    -- the target bar on an enemy: Attack / Check
    W.menu = nil;
    eq(interact.menu(5), true, 'enemy menu');
    labels = labelsOf();
    eq(labels['Check'] ~= nil and (labels['Attack'] ~= nil or labels['Stop attacking'] ~= nil), true, 'enemy items');
    rawset(party, 'GetAlliancePartyLeaderServerId1', nil);
    W.menu = nil;
    -- an item dropped on the NPC: Trade with it
    targeting.at = function () return 7; end
    interact.wm = ui.wm;
    local trade = require('modules.ui.trade');
    trade.clear();
    eq(interact.dropped({ kind = 'item', gear = { bag = 0, index = 1 } }, 5, 5), true, 'dropped on the NPC');
    eq(ui.wm.isOpen('trade'), true, 'trade open'); eq(#trade.offer, 1, 'offered');
    targeting.at = function () return 5; end
    eq(interact.dropped({ kind = 'item', gear = { bag = 0, index = 1 } }, 5, 5), false, 'not on an enemy');
    trade.clear(); ui.wm.close('trade');
    targeting.at, targeting.set, target.GetTargetIndex = realAt, realSet, realT;
    entity.GetName, entity.GetSpawnFlags = realN, realF;
    rawset(entity, 'GetServerId', realS);
end);

test("a left click on your target is only kept (no menu, no confirm)", function ()
    local interact = require('modules.ui.interact');
    interact.shiftHeld = function () return false; end   -- (the real one reads the keyboard)
    local targeting = require('modules.targeting.init');
    local realT, realSet, realMenu, realAt = target.GetTargetIndex, targeting.set, interact.gameMenu, targeting.at;
    local current = 2;
    target.GetTargetIndex = function () return current; end
    targeting.set = function (i) current = i; end
    interact.gameMenu = function () return ''; end
    -- a left click on the player you have: kept from the game, and nothing more (acting is a right-click)
    current = 2; W.menu = nil;
    targeting.at = function () return 2; end
    eq(targeting.onClick(30, 40), true, 'a click on your player target: kept');
    eq(W.menu, nil, 'no menu from a left click');
    -- on yourself
    current = 1; W.menu = nil;
    targeting.at = function () return 1; end
    eq(targeting.onClick(30, 40), true, 'a click on yourself, targeted: kept');
    eq(W.menu, nil, 'no menu from a left click on yourself');
    -- interacting off (click targeting off): the game's
    W.menu = nil; interact.enabled = false;
    current = 2;
    eq(interact.clickTarget(2, 30, 40), false, 'off: the click is the game\'s');
    interact.enabled = true;
    W.menu = nil;
    target.GetTargetIndex, targeting.set, interact.gameMenu, targeting.at = realT, realSet, realMenu, realAt;
end);

test('folder modules are required by their init (Ashita\'s search path has no ?/init.lua)', function ()
    local folders = {};
    for _, f in ipairs({ 'targeting', 'chat', 'keys', 'camera', 'jump' }) do folders[f] = true; end
    local bad = {};
    local ADDON_DIR = package.path:match('^(.-)/%?%.lua'):gsub('/', '\\');
    local p = io.popen('dir /s /b "' .. ADDON_DIR .. '\\*.lua" 2>nul');
    for path in p:lines() do
        local fh = io.open(path, 'r');
        if fh then
            local src = fh:read('*a'); fh:close();
            local file = path:match('[^\\/]+$');
            for name in src:gmatch("require%s*%(?%s*'modules%.([%w_]+)'") do
                if folders[name] then bad[#bad + 1] = file .. ': modules.' .. name; end
            end
            for name in src:gmatch("pcall%(require,%s*'modules%.([%w_]+)'") do
                if folders[name] then bad[#bad + 1] = file .. ': modules.' .. name; end
            end
        end
    end
    p:close();
    eq(table.concat(bad, ', '), '', 'bare folder requires');
end);

test('Esc closes the window on top first, then the next; bars stay', function ()
    ui.wm.open('character');
    ui.wm.open('inventory');
    eq(ui.escape(), true, 'first Esc');
    eq(ui.wm.isOpen('inventory'), false, 'inventory closed first');
    eq(ui.wm.isOpen('character'), true, 'character still open');
    while ui.escape() do end
    eq(ui.wm.isOpen('character'), false, 'character closed');
    eq(ui.wm.isOpen('hotbar1'), true, 'the hotbar stays');
    eq(ui.escape(), false, 'nothing left: Esc goes to the game');
end);

test('Esc closes a right-click menu before any window', function ()
    ui.wm.open('inventory');
    W.openMenu('Potion', { { 'Use', function () end } });
    eq(ui.escape(), true);
    eq(W.menu, nil, 'menu closed');
    eq(ui.wm.isOpen('inventory'), true, 'window still open');
    ui.wm.close('inventory');
end);

test("names come from Ashita's userdata (indexed from 1), not only Lua tables", function ()
    local ud = newproxy(true);
    getmetatable(ud).__index = function (_, k) return ({ [1] = 'Bronze Knife', [2] = 'jp' })[k]; end;
    eq(game.text(ud), 'Bronze Knife', 'userdata');
    eq(game.text({ 'Potion' }), 'Potion', 'table');
    eq(game.text(nil), '', 'nothing');
    local empty = newproxy(true);
    getmetatable(empty).__index = function () error('no such index'); end;
    eq(game.text(empty), '', 'a userdata that errors');
end);

test('commands: spells on your target, self-only on you, weapon skills on the enemy', function ()
    eq(game.command({ kind = 'ma', name = 'Cure', targets = 0x1F }, 5), '/ma "Cure" <t>');
    eq(game.command({ kind = 'ma', name = 'Cure', targets = 0x1F }, 0), '/ma "Cure" <me>');
    eq(game.command({ kind = 'ja', name = 'Berserk', targets = 0x01 }, 5), '/ja "Berserk" <me>');
    eq(game.command({ kind = 'ja', name = 'Provoke', targets = 0x20 }, 0), '/ja "Provoke" <t>');
    eq(game.command({ kind = 'ws', name = 'Fast Blade', targets = 0x20 }, 0), '/ws "Fast Blade" <t>');
    eq(game.command({ kind = 'item', name = 'Potion', targets = 0x01 }, 5), '/item "Potion" <me>');
    eq(game.equipCommand(0, 'Bronze Knife'), '/equip main "Bronze Knife"');
    eq(game.equipCommand(13, 'Bronze Ring'), '/equip ring1 "Bronze Ring"');
    eq(game.equipCommand(2, 'Shortbow'), '/equip range "Shortbow"');
end);

test('what you know: spells, abilities and weapon skills come from the game', function ()
    local sp = game.spells();
    eq(#sp, 1, 'spells');
    eq(sp[1].name, 'Cure');
    eq(#game.abilities(), 1, 'abilities');
    eq(game.abilities()[1].name, 'Provoke');
    eq(#game.weaponSkills(), 1, 'weapon skills');
    eq(game.equipped(0).name, 'Bronze Knife', 'the equipped weapon');
    eq(#game.candidates(0), 1, 'gear that fits the main hand');
    eq(game.gil(), 12345, 'gil');
end);

test('hotbar: a dropped action lands in the slot, its key uses it, dragging off removes it', function ()
    hotbar.put(1, 1, { kind = 'ma', id = 1, name = 'Cure' });
    sent = {};
    eq(hotbar.use(1, 1), true);
    eq(sent[1], '/ma "Cure" <t>');
    -- the key: bar 1 slot 1 is on 1 (0x02)
    sent = {};
    local fired = {};
    keys.onAction = function (id, shift) fired[#fired + 1] = id; ui.onAction(id, shift, targeting); end;
    local ffi = require('ffi');
    local buf = ffi.new('uint8_t[256]');
    buf[0x02] = 0x80;
    keys.key_state({ data_raw = buf });
    eq(buf[0x02], 0, 'the game does not see 1');
    eq(fired[1], 'hb1_1');
    eq(sent[1], '/ma "Cure" <t>');
    -- held: no repeat
    buf[0x02] = 0x80;
    keys.key_state({ data_raw = buf });
    eq(#fired, 1, 'one press, one use');
    buf[0x02] = 0;
    keys.key_state({ data_raw = buf });
    -- dragging it off onto nothing takes it away
    W.lastDropped = { kind = 'ma', id = 1, name = 'Cure', from = { 1, 1 }, onMiss = function () hotbar.put(1, 1, nil); end };
    W.beginFrame();
    eq(hotbar.get(1, 1), nil, 'removed');
    frames(2);
    noErrors();
end);

test('keys: F1 targets you, F2-F6 the party in its order; Shift+Tab cycles back', function ()
    local ffi = require('ffi');
    local function press(...)
        local buf = ffi.new('uint8_t[256]');
        for _, k in ipairs({ ... }) do buf[k] = 0x80; end
        keys.key_state({ data_raw = buf });
        local seen = buf[select(select('#', ...), ...)];
        keys.key_state({ data_raw = ffi.new('uint8_t[256]') });
        return seen;
    end
    local set, cycled = {}, {};
    local realSet, realCycle = targeting.set, targeting.cycle;
    targeting.set = function (i) set[#set + 1] = i; end
    targeting.cycle = function (d) cycled[#cycled + 1] = d; end
    keys.onAction = function (id, shift) ui.onAction(id, shift, targeting); end;
    keys.ownActive = ui.owns;
    keys.rebuild();
    eq(press(0x3B), 0, 'F1 is not the game\'s');
    eq(set[1], 1, 'F1: you');
    press(0x3C);
    eq(set[2], 2, 'F2: the second in the party');
    press(0x3D);
    eq(#set, 2, 'F3: nobody there');
    press(0x0F);
    press(0x2A, 0x0F);
    eq(table.concat(cycled, ' '), '1 -1', 'Tab forward, Shift+Tab back');
    targeting.set, targeting.cycle = realSet, realCycle;
end);

test("keys: C/B/P open windows; '-' opens XIHQ's menu while it is on, the game's when off", function ()
    local ffi = require('ffi');
    local function press(k)
        local buf = ffi.new('uint8_t[256]');
        buf[k] = 0x80;
        keys.key_state({ data_raw = buf });
        local seen = buf[k];
        buf[k] = 0;
        keys.key_state({ data_raw = buf });
        return seen;
    end
    keys.onAction = function (id, shift) ui.onAction(id, shift, targeting); end;
    keys.ownActive = ui.owns;
    keys.rebuild();
    eq(press(0x2E), 0, 'C is not the game\'s');
    eq(ui.wm.isOpen('character'), true, 'C opens Character');
    press(0x2E);
    eq(ui.wm.isOpen('character'), false, 'C again closes it');
    eq(press(0x0C), 0, "'-' does not reach the game");
    eq(ui.wm.isOpen('system'), true, "'-' opens the System menu");
    ui.wm.close('system');
    S.own_menu = false;
    keys.rebuild();
    eq(press(0x0C), 0x80, "'-' is the game's again");
    S.own_menu = true;
    keys.rebuild();
    -- the game's menu on request: '-' held for it for a few polls
    keys.tap(0x0C, 2);
    local buf = ffi.new('uint8_t[256]');
    keys.key_state({ data_raw = buf });
    eq(buf[0x0C], 0x80, 'tapped for the game');
end);

test('Armoury Chest: a panel beside Character with the gear for the slot clicked there', function ()
    local armoury = require('modules.ui.windows.armoury');
    ui.wm.close('character');
    armoury.show(0);
    eq(ui.wm.isOpen('armoury'), true, 'opened');
    eq(ui.wm.isOpen('character'), true, 'Character opens with it');
    _G.lastIds = {};
    frames(2);
    noErrors();
    eq(_G.lastIds['##as0'], nil, 'no slot grid of its own');
    eq(_G.lastIds['##worn'], nil, 'nor a slot for what you wear (Character lights it)');
    eq(_G.lastIds['##eq0'], true, 'the slots are in Character');
    eq(_G.lastIds['##row0_2'], true, 'the knife, from the inventory');
    local gear = game.gearFor(0);
    eq(#gear, 1, 'one thing for the main hand');
    eq(gear[1].worn, 0, 'and it is worn there');
    -- docked: on Character's right, as tall as it
    local ch = wins['Character###xihq_win_character'];
    local ar = wins['Armoury Chest###xihq_win_armoury'];
    eq(ar[2], ch[2], 'level with Character');
    eq(ar[1] > ch[1], true, 'to its right');
    -- split by bag, in the game's order, what you wear in the slot first in its bag
    local groups = armoury.byBag({
        { bag = 10, name = 'C' }, { bag = 0, name = 'A' }, { bag = 8, name = 'B' }, { bag = 0, name = 'D', worn = 0 },
    }, 0);
    eq(#groups, 3, 'three bags');
    eq(groups[1].name, 'Inventory'); eq(groups[2].name, 'Wardrobe'); eq(groups[3].name, 'Wardrobe 2');
    eq(groups[1].items[1].name, 'D', 'the worn piece first');
    eq(groups[1].items[2].name, 'A');
    -- closing Character closes it too
    ui.wm.close('character');
    eq(ui.wm.isOpen('armoury'), false, 'closed with Character');
end);

test('Character: the centrepiece draws; double-click takes a piece off; dropped gear is worn', function ()
    packets = {};
    ui.wm.close('armoury');
    ui.wm.open('character');
    frames(2);
    noErrors();
    eq(game.profile().nation, "San d'Oria", 'nation read');

    -- double-click on the worn knife: off, by the game's equip request with no item
    game.unequip(0);
    eq(#packets, 1, 'one request');
    eq(table.concat(packets[1].data, ','), '80,4,0,0,0,0,0,0', 'main hand, nothing');

    -- the knife dropped on the main-hand slot (first slot drawn under the cursor): worn, by bag and index
    packets = {};
    mouse.x, mouse.y, mouse.down = 120, 150, false;
    W.drag = { kind = 'item', id = 16465, name = 'Bronze Knife', gear = { bag = 0, index = 2 } };
    frames(1);
    eq(#packets, 1, 'equip request sent');
    eq(table.concat(packets[1].data, ','), '80,4,0,0,2,0,0,0', 'the knife, main hand, inventory');

    -- a worn piece dragged from Character onto the Inventory: taken off
    ui.wm.close('character');
    ui.wm.open('inventory');
    frames(1);
    local ip = wins['Inventory###xihq_win_inventory'];
    mouse.x, mouse.y = ip[1] + 60, ip[2] + 80;
    packets = {};
    W.drag = { kind = 'item', id = 16465, name = 'Bronze Knife', gear = { bag = 0, index = 2, worn = 0, fromSlot = true } };
    frames(1);
    eq(#packets, 1, 'unequip request sent');
    eq(packets[1].data[6], 0, 'main hand');
    eq(packets[1].data[5], 0, 'no item');
    ui.wm.close('inventory');
    mouse.x, mouse.y = 0, 0;
end);

test("inventory: worn gear can be hidden; hints say what a double-click does, or why not", function ()
    ui.wm.open('inventory');
    S.hide_equipped = false;
    _G.lastIds = {};
    frames(1);
    eq(_G.lastIds['##it0_2'], true, 'the worn knife shows');
    S.hide_equipped = true;
    _G.lastIds = {};
    frames(1);
    eq(_G.lastIds['##it0_2'], nil, 'hidden');
    eq(_G.lastIds['##it0_1'], true, 'the potion still shows');
    S.hide_equipped = false;
    ui.wm.close('inventory');
    noErrors();
    local potion = { bag = 0, index = 1, res = RES.items[4112] };
    eq(game.action(potion), 'use');
    eq(game.action({ bag = 5, index = 1, res = RES.items[4112] }), nil, 'not from the satchel');
    local knife = { bag = 0, index = 2, res = RES.items[16465] };
    eq(game.action(knife, nil), 'equip');
    local act, why = game.action(knife, 0);
    eq(act, 'unequip', 'worn gear: double-click takes it off');
    local staff = { bag = 0, index = 3, res = { Slots = 0x01, Jobs = bit.lshift(1, 4), Level = 1 } };   -- BLM only
    act, why = game.action(staff, nil);
    eq(why, "Your job can't wear this.");
    local big = { bag = 0, index = 4, res = { Slots = 0x01, Jobs = 0, Level = 50 } };
    act, why = game.action(big, nil);
    eq(why, 'Needs level 50.');
end);

test('inventory: the Wardrobes and the Mog House bags sit behind one tab each; only rows in sight are drawn', function ()
    local V = require('modules.ui.windows.inventory').view;
    local realMax, realVis = inventory.GetContainerCountMax, imgui.IsItemVisible;
    local ok, err = pcall(function ()
        inventory.GetContainerCountMax = function (_, bag)
            return (bag == 0 or bag == 8 or bag == 10 or bag == 1 or bag == 2) and 30 or 0;
        end
        ui.wm.open('inventory');
        V.tab, V.sub = 1, {};
        _G.lastIds = {};
        frames(1);
        eq(_G.lastIds['##bagtab3'], true, 'Inventory, Wardrobe, Mog House');
        eq(_G.lastIds['##bagtab4'], nil, 'no more tabs');
        eq(_G.lastIds['##bagsub8'], nil, 'a single bag: no buttons');
        V.tab = 2;
        _G.lastIds = {};
        frames(1);
        eq(_G.lastIds['##bagsub8'], true, 'Wardrobe');
        eq(_G.lastIds['##bagsub10'], true, 'Wardrobe 2');
        eq(_G.lastIds['##bagsub11'], nil, 'no Wardrobe 3');
        V.tab = 1;
        imgui.IsItemVisible = function () return false; end
        _G.lastIds = {};
        frames(1);
        eq(_G.lastIds['##it0_1'], nil, 'out of sight: not drawn');
        eq(_G.lastIds['##hideeq'], true, 'the header still is');
        imgui.IsItemVisible = realVis;
        _G.lastIds = {};
        frames(1);
        eq(_G.lastIds['##it0_1'], true, 'in sight: drawn');
        noErrors();
    end);
    inventory.GetContainerCountMax, imgui.IsItemVisible = realMax, realVis;
    V.tab, V.sub = 1, {};
    ui.wm.close('inventory');
    if not ok then error(err, 0); end
end);

test('bag lists: QTY shows a stack even when the item data says it does not stack', function ()
    local itemlist = require('modules.ui.itemlist');
    eq((itemlist.cell('qty', { count = 4, res = { StackSize = 1 } })), '4', 'four');
    eq((itemlist.cell('qty', { count = 5, res = { StackSize = 12 } })), '5/12', 'a stack of twelve');
    eq((itemlist.cell('qty', { count = 1, res = { StackSize = 1 } })), '', 'one, not a stack');
end);

test('a right-click menu opens at the mouse, even with the pad in the windows; one the pad opens, by its item', function ()
    local savedNav, realRect = package.loaded['modules.pad.nav'], imgui.GetItemRectMax;
    local ok, err = pcall(function ()
        local nav = { here = true };
        package.loaded['modules.pad.nav'] = nav;
        imgui.GetItemRectMax = function () return 500, 400; end
        mouse.x, mouse.y = 120, 90;
        W.openMenu('Potion', { { 'Use', function () end } });
        eq(W.menu.x == 120 and W.menu.y == 90, true, 'a mouse right-click: at the mouse');
        eq(nav.wantInit, nil, 'the pad left where it is');
        nav.rightNow = true;
        W.openMenu('Potion', { { 'Use', function () end } });
        eq(W.menu.x == 500 and W.menu.y == 400, true, 'the pad X: by its item');
        eq(nav.focusTo, '##mi1', 'its first row takes the pad');
        -- greyed rows skipped: the first that can be picked
        W.openMenu('Beastcoin', { { 'Trade (target an NPC)', function () end, true }, { 'Move to...', function () end } });
        eq(nav.focusTo, '##mi2', 'not the greyed Trade: Move to');
        eq(W.menuFirst({ { 'A', nil, true } }), '##mi1', 'all greyed: the first');
    end);
    package.loaded['modules.pad.nav'], imgui.GetItemRectMax = savedNav, realRect;
    W.menu = nil;
    mouse.x, mouse.y = 0, 0;
    if not ok then error(err, 0); end
end);

test("a menu the mouse opens (one from another menu's row too) doesn't take the pad: no hand, no lit row, till the pad is pressed", function ()
    local savedNav, savedItem, savedOver, savedClicked = package.loaded['modules.pad.nav'], W.navItem, W.over, imgui.IsItemClicked;
    local ok, err = pcall(function ()
        local mouseOn;
        local nav = { here = true, padAt = 5, cur = '##it0_3', focusRect = { id = '##it0_3' },
            mouseOver = function () return _G.lastButton == mouseOn; end };
        package.loaded['modules.pad.nav'] = nav;
        local navItems, overs = {}, 0;
        W.navItem = function (id) navItems[#navItems + 1] = id; end
        W.over = function () overs = overs + 1; return false; end
        W.openMenu('Move Potion', { { 'Satchel', function () end }, { 'Sack', function () end }, { 'Case', function () end } });
        eq(W.menu.mouse, true, "the mouse's");
        eq(nav.cur, nil, 'the pad let go of its place'); eq(nav.focusRect, nil, 'no hand'); eq(nav.wantInit, nil);
        mouseOn = '##mi3';
        W.drawMenu();
        eq(#navItems, 0, "its rows aren't the pad's"); eq(overs, 0, 'lit by the mouse alone');
        W.drawMenu();
        eq(W.menu.mouse, true, 'still, the pad untouched');
        nav.padAt = 6;   -- the pad pressed
        W.drawMenu();
        eq(W.menu.mouse, nil); eq(nav.focusTo, '##mi1', 'its first row takes the pad');
        eq(#navItems, 3, "the rows the pad's now");
        W.openMenu('Beastcoin', { { 'Trade', function () end, true }, { 'Move to...', function () end } });
        nav.padAt = 7; W.drawMenu();
        eq(nav.focusTo, '##mi2', 'greyed rows skipped there too');
        -- the pad's own X: its menu takes it at once
        nav.rightNow = true;
        W.openMenu('Potion', { { 'Use', function () end } });
        eq(W.menu.mouse, nil); eq(nav.focusTo, '##mi1');
        nav.rightNow, nav.wantInit = nil, nil;
        -- a dropdown's list: the pad's only when the pad opened it
        imgui.IsItemClicked = function (b) return b == 0; end
        W.drop = nil;
        W.dropdown('##dd', 'Sort', 120, { { key = 'a', label = 'A' } }, 'a', function () end);
        eq(nav.wantInit, nil, "a mouse click: the list is the mouse's");
        W.drop = nil; nav.clickNow = true;
        W.dropdown('##dd', 'Sort', 120, { { key = 'a', label = 'A' } }, 'a', function () end);
        eq(nav.wantInit, true, 'the pad A: its list takes the pad');
    end);
    package.loaded['modules.pad.nav'], W.navItem, W.over, imgui.IsItemClicked = savedNav, savedItem, savedOver, savedClicked;
    W.menu, W.drop = nil, nil;
    if not ok then error(err, 0); end
end);

test('inventory: an item dragged onto a bag\'s tab moves there; Move to asks how many of a stack', function ()
    local mover = require('modules.ui.bagmove');
    local pkt = require('modules.ui.pkt');
    local mc = require('modules.ui.windows.movecount');
    local realMax, realPos, realBtn, realClicked = inventory.GetContainerCountMax, imgui.SetCursorScreenPos,
        imgui.InvisibleButton, imgui.IsItemClicked;
    local out, at, pos, clickId, rclickId = {}, nil, {}, nil, nil;
    local ok, err = pcall(function ()
        inventory.GetContainerCountMax = function (_, bag) return (bag == 0 or bag == 5) and 80 or 0; end
        imgui.SetCursorScreenPos = function (p, ...) at = p; return realPos(p, ...); end
        imgui.InvisibleButton = function (id, ...) pos[id] = at; return realBtn(id, ...); end
        imgui.IsItemClicked = function (b)
            return (b == 0 and clickId ~= nil and _G.lastButton == clickId) or (b == 1 and rclickId ~= nil and _G.lastButton == rclickId);
        end
        pkt.out = function (id, t) out[#out + 1] = { id = id, t = t }; end
        mover.reset();
        ui.wm.open('inventory');
        frames(1);
        local tab = pos['##bagtab2'];
        eq(tab ~= nil, true, 'the Satchel tab');
        -- the potions dragged onto it and let go: all three go
        mouse.x, mouse.y = tab[1] + 10, tab[2] + 6;
        W.drag = { kind = 'item', id = 4112, name = 'Potion', gear = { bag = 0, index = 1 } };
        frames(1);
        eq(#out, 1, 'one move');
        eq(table.concat(out[1].t, ','), '41,6,0,0,3,0,0,0,0,5,1,82', 'three, Inventory slot 1 to the Satchel');
        mouse.x, mouse.y = 0, 0;
        -- the worn knife: refused, nothing sent
        mover.reset();
        mouse.x, mouse.y = tab[1] + 10, tab[2] + 6;
        W.drag = { kind = 'item', id = 16465, name = 'Bronze Knife', gear = { bag = 0, index = 2, worn = 0 } };
        frames(1);
        eq(#out, 1, 'worn: not moved');
        mouse.x, mouse.y = 0, 0;
        -- right-click, Move to..., the Satchel: how many; Move sends that many
        mover.reset();
        W.menu = nil;
        rclickId = '##it0_1';
        frames(1);
        rclickId = nil;
        local function row(prefix)
            for _, it in ipairs(W.menu and W.menu.items or {}) do if it[1]:find(prefix, 1, true) then return it; end end
        end
        eq(row('Move to') ~= nil, true, 'Move to on the menu');
        row('Move to')[2]();
        local sat = row('Satchel');
        eq(sat ~= nil and not sat[3], true, 'the Satchel, open');
        W.menu = nil;
        sat[2]();
        eq(mc.it ~= nil and mc.to == 5, true, 'asks how many');
        frames(1);
        clickId = '##mvq1';   -- 1
        frames(1);
        clickId = '##mvgo';
        frames(1);
        clickId = nil;
        frames(1);
        eq(#out, 2, 'moved');
        eq(out[2].t[5], 1, 'one of three');
        eq(mc.it, nil, 'closed');
        -- Split...: how many into a new stack in the same bag (up to one fewer); Split sends that, to its own bag
        mover.reset();
        W.menu = nil;
        rclickId = '##it0_1';
        frames(1);
        rclickId = nil;
        local split = row('Split');
        eq(split ~= nil and not split[3], true, 'Split on the menu');
        W.menu = nil;
        split[2]();
        eq(mc.it ~= nil and mc.split == true and mc.to == 0, true, 'asks how many');
        clickId = '##mvq3';   -- the most: two of three
        frames(1);
        eq(mc.n, 2, 'one fewer than the stack');
        clickId = '##mvgo';
        frames(1);
        clickId = nil;
        frames(1);
        eq(#out, 3, 'split');
        eq(table.concat(out[3].t, ','), '41,6,0,0,2,0,0,0,0,0,1,82', 'two, Inventory slot 1 to the Inventory');
        eq(mc.it, nil, 'closed');
        noErrors();
    end);
    inventory.GetContainerCountMax, imgui.SetCursorScreenPos, imgui.InvisibleButton, imgui.IsItemClicked =
        realMax, realPos, realBtn, realClicked;
    pkt.out, W.drag, W.menu, mc.it = nil, nil, nil, nil;
    mouse.x, mouse.y = 0, 0;
    pcall(ui.wm.close, 'movecount');
    ui.wm.close('inventory');
    if not ok then error(err, 0); end
end);

test('bag windows: a list view, chosen for all in the settings or for one by its title bar button; headers sort it', function ()
    local itemlist = require('modules.ui.itemlist');
    local sorter = require('modules.ui.itemsort');
    local realClicked, realBtn = imgui.IsItemClicked, imgui.InvisibleButton;
    local clickId, rclickId, seen = nil, nil, {};
    local ok, err = pcall(function ()
        imgui.IsItemClicked = function (b)
            return (b == 0 and clickId ~= nil and _G.lastButton == clickId) or (b == 1 and rclickId ~= nil and _G.lastButton == rclickId);
        end
        imgui.InvisibleButton = function (id, ...)
            if id:find('^##it0_') then seen[#seen + 1] = id; end
            return realBtn(id, ...);
        end
        S.bag_view, S.bag_views, S.item_sort, S.item_sort_desc = 'list', nil, nil, nil;
        eq(itemlist.mode(S, 'inventory'), 'list', 'the setting');
        ui.wm.open('inventory');
        _G.lastIds = {};
        frames(1);
        eq(_G.lastIds['##lhname'], true, 'the Name header');
        eq(_G.lastIds['##it0_1'], true, 'a row for the potion');
        eq(_G.lastIds['##empty1'], nil, 'no empty slots in a list');
        eq(_G.lastIds['##viewinventory'], true, 'the title bar button');
        -- Name: by name; again: turned round
        clickId = '##lhname'; frames(1); clickId = nil;
        eq(sorter.order(S, 'inventory'), 'name', 'by name');
        eq(sorter.order(S, 'mogstore'), 'type', 'kept for this window only');
        seen = {}; frames(1);
        eq(table.concat(seen, ' '), '##it0_2 ##it0_1', 'Bronze Knife, then Potion');
        clickId = '##lhname'; frames(1); clickId = nil;
        eq(sorter.desc(S, 'inventory'), true, 'turned round');
        seen = {}; frames(1);
        eq(table.concat(seen, ' '), '##it0_1 ##it0_2', 'Potion first');
        -- the Auction House's filters: weapons only, then a level range the knife is out of; Reset
        local bagfilter = require('modules.ui.bagfilter');
        local f = bagfilter.state(S, 'inventory');
        eq(_G.lastIds['##bfkindinventory'], true, 'the kind filter');
        eq(_G.lastIds['##bfresetinventory'], true, 'Reset');
        f.kind = 'weapons';
        seen = {}; frames(1);
        eq(table.concat(seen, ' '), '##it0_2', 'the knife only');
        f.lv_min = 50;
        seen = {}; frames(1);
        eq(#seen, 0, 'no weapon of 50 or more');
        bagfilter.reset(f);
        seen = {}; frames(1);
        eq(#seen, 2, 'both again');
        -- a row's right-click: the item's menu
        W.menu = nil;
        rclickId = '##it0_1'; frames(1); rclickId = nil;
        eq(W.menu ~= nil and W.menu.title == 'Potion', true, 'the menu');
        W.menu = nil;
        -- the title bar button: this window back to the grid; the setting changed later puts it back
        clickId = '##viewinventory'; frames(1); clickId = nil;
        eq(itemlist.mode(S, 'inventory'), 'grid', 'its own');
        eq(itemlist.mode(S, 'mogstore'), 'list', 'others keep the setting');
        _G.lastIds = {}; frames(1);
        eq(_G.lastIds['##lhname'], nil, 'the grid again: no headers');
        eq(_G.lastIds['##it0_1'], true, 'its slot');
        -- the footer's pill does the same (the pad's hand reaches it)
        eq(_G.lastIds['##viewfinventory'], true, 'the footer pill');
        clickId = '##viewfinventory'; frames(1); clickId = nil;
        eq(itemlist.mode(S, 'inventory'), 'list', 'from the footer');
        itemlist.clearOwn(S);
        eq(itemlist.mode(S, 'inventory'), 'list', 'the setting again');
        noErrors();
    end);
    imgui.IsItemClicked, imgui.InvisibleButton = realClicked, realBtn;
    S.bag_view, S.bag_views, S.item_sort, S.item_sort_desc, S.bag_sorts, S.bag_filters = nil, nil, nil, nil, nil, nil;
    require('modules.ui.bagfilter').forget();
    W.menu = nil;
    ui.wm.close('inventory');
    if not ok then error(err, 0); end
end);

test('inventory: items show in the order picked; Sort sends one 0x03A for the bag, then waits', function ()
    local sorter = require('modules.ui.itemsort');
    local pkt = require('modules.ui.pkt');
    local realButton, realClicked = imgui.InvisibleButton, imgui.IsItemClicked;
    local seen, clickId, out = {}, nil, {};
    local ok, err = pcall(function ()
        imgui.InvisibleButton = function (id, ...)
            if id:find('^##it0_') then seen[#seen + 1] = id; end
            return realButton(id, ...);
        end
        imgui.IsItemClicked = function (b) return b == 0 and clickId ~= nil and _G.lastButton == clickId; end
        pkt.out = function (id, t) out[#out + 1] = { id = id, t = t }; end
        sorter.reset();
        ui.wm.open('inventory');
        S.item_sort = nil;
        _G.lastIds = {};
        frames(1);
        eq(_G.lastIds['##orderinv'], true, 'the order dropdown');
        eq(_G.lastIds['##sortinv'], true, 'the Sort button');
        eq(table.concat(seen, ' '), '##it0_1 ##it0_2', 'type: by id');
        S.item_sort = 'name';
        seen = {};
        frames(1);
        eq(table.concat(seen, ' '), '##it0_2 ##it0_1', 'name: Bronze Knife first');
        S.item_sort = 'count';
        seen = {};
        frames(1);
        eq(table.concat(seen, ' '), '##it0_1 ##it0_2', 'stack: the 3 potions first');
        -- one click, one packet; a second straight after is held back
        clickId = '##sortinv';
        frames(1);
        frames(1);
        clickId = nil;
        eq(#out, 1, 'one sort');
        eq(out[1].id, 0x3A, 'item stack');
        eq(table.concat(out[1].t, ','), '58,4,0,0,0,0,0,0', 'the Inventory');
        noErrors();
    end);
    imgui.InvisibleButton, imgui.IsItemClicked, pkt.out = realButton, realClicked, nil;
    S.item_sort = nil;
    sorter.reset();
    ui.wm.close('inventory');
    if not ok then error(err, 0); end
end);

test('a window dragged by its title bar moves and stays, with the bars drawn after it', function ()
    ui.wm.open('character');
    frames(2);
    local st = S.windows.character;
    local x0, y0 = st.x, st.y;
    drag.on, drag.dx, drag.dy = true, 30, 20;
    frames(1);
    drag.on, drag.dx, drag.dy = false, 0, 0;
    frames(2);
    eq(st.x, x0 + 30, 'x after the drag');
    eq(st.y, y0 + 20, 'y after the drag');
    local p = wins['Character###xihq_win_character'];
    eq(p[1], x0 + 30, 'the window is there');
    ui.wm.close('character');
end);

test('window dragging reads the drag as two numbers or as a table', function ()
    local real = imgui.GetMouseDragDelta;
    imgui.GetMouseDragDelta = function () return { 12, -5 }; end
    local x, y = ui.wm.dragDelta();
    eq(x, 12); eq(y, -5);
    imgui.GetMouseDragDelta = function () return { x = 3, y = 4 }; end
    x, y = ui.wm.dragDelta();
    eq(x, 3); eq(y, 4);
    imgui.GetMouseDragDelta = function () return 7, 8; end
    x, y = ui.wm.dragDelta();
    eq(x, 7); eq(y, 8);
    imgui.GetMouseDragDelta = real;
end);

test("'-' is XIHQ's outside the game's menus (keys' own view), and its window message is kept too", function ()
    local gamestate = require('lib.gamestate');
    eq(gamestate.noMenu('inline'), true);
    eq(gamestate.noMenu('chatctrl'), true);
    eq(gamestate.noMenu('equip'), false);
    keys.ownActive = ui.owns;
    keys.rebuild();
    local e = { lparam = bit.lshift(0x0C, 16), blocked = false };
    keys.windowKey(e);
    eq(e.blocked, true, "'-' WM_KEYDOWN kept from the game");
    e = { lparam = bit.lshift(0x11, 16), blocked = false };
    keys.windowKey(e);
    eq(e.blocked, false, 'W passes');
    eq(ui.escMenu(), true, 'Esc may open the menu');
end);

test("Esc: the game's own pieces first (its menus, the command menu, its chat line), then XIHQ's windows, then the System menu", function ()
    local gamestate = require('lib.gamestate');
    local wasEngaged = gamestate.engaged;
    gamestate.engaged = function () return false; end   -- (fighting, the command menu is no piece: cmdmenu_spec)
    eq(gamestate.menuOpen('playermo'), true, 'command menu');
    eq(gamestate.menuOpen('inline'), true, 'its chat line');
    eq(gamestate.menuOpen('chatctrl'), true, 'the chat line\'s mode picker');
    eq(gamestate.menuOpen('comyn'), true, 'a confirm box');
    eq(gamestate.menuOpen(''), false, 'nothing');
    eq(gamestate.openPiece('inline'), 'its chat line');
    eq(gamestate.openPiece('', true), 'its chat line', 'Ashita says the line is open');
    eq(gamestate.openPiece('', false), nil, 'nothing open');
    eq(gamestate.noMenu('playermo'), true, 'but you can still move with it up');
    -- a XIHQ window open under the game's chat line: the line goes first, the window stays
    while ui.escape() do end
    ui.wm.open('character');
    eq(ui.escPress(gamestate.openPiece('inline'), false), false, 'the game\'s chat line first');
    eq(ui.wm.isOpen('character'), true, 'the window stays');
    eq(ui.escPress(gamestate.openPiece('playermo'), false), false, 'the command menu first');
    eq(ui.escPress(gamestate.openPiece('comyn'), false), false, 'a confirm box first');
    eq(ui.escPress(nil, false), true, 'then the window');
    eq(ui.wm.isOpen('character'), false, 'closed');
    -- nothing of XIHQ's: targeted, the game untargets; not, the System menu
    eq(ui.escPress(nil, true), false, 'targeted: the game\'s (untarget)');
    eq(ui.wm.isOpen('system'), false);
    eq(ui.escPress(gamestate.openPiece('menuwind'), false), false, 'the game\'s main menu');
    eq(ui.wm.isOpen('system'), false, 'no System menu over a game menu');
    -- an Esc just after a game piece closed (an NPC's last line, a choice, a menu): no System menu
    local realClock, t = ui.clock, 100;
    ui.clock = function () return t; end
    ui.notePiece(true);   -- the poll that still saw it open
    ui.notePiece(false);  -- closed by that Esc
    t = 100.9;
    eq(ui.escPress(nil, false), false, "a second Esc 0.9 s after: the game's");
    eq(ui.wm.isOpen('system'), false, 'no System menu');
    ui.wm.open('character');
    eq(ui.escPress(nil, false), true, "XIHQ's windows still close");
    eq(ui.wm.isOpen('character'), false, 'closed');
    t = 100 + ui.ESC_QUIET + 0.05;
    eq(ui.escPress(nil, false), true, 'nothing at all: the System menu');
    eq(ui.wm.isOpen('system'), true);
    eq(ui.escPress(nil, false), true, 'and Esc closes it again');
    eq(ui.wm.isOpen('system'), false);
    -- the press that closes the game piece notes it itself (escPress with it open)
    eq(ui.escPress(gamestate.openPiece('comyn'), false), false, 'a confirm box: the game\'s');
    t = t + 0.5;
    eq(ui.escPress(nil, false), false, 'then 0.5 s on: still no System menu');
    eq(ui.wm.isOpen('system'), false);
    t = t + 0.3;
    eq(ui.escPress(nil, false), true, 'the next: only one Esc is kept quiet');
    eq(ui.wm.isOpen('system'), true, 'the System menu');
    ui.wm.close('system');
    ui.clock = realClock;
    gamestate.engaged = wasEngaged;
end);

test("with the game's own chat line open, XIHQ's keys don't act on what's typed (jump, windows, movement)", function ()
    local gamestate = require('lib.gamestate');
    local realE = gamestate.event;
    gamestate.event = function () return false; end
    eq(gamestate.keysTaken('inline', false), 'its chat line', 'the line');
    eq(gamestate.keysTaken('chatctrl', false), 'its chat line', 'its mode picker');
    eq(gamestate.keysTaken('', true), 'its chat line', 'Ashita says it is open');
    eq(gamestate.keysTaken('equip', false), 'menu "equip"', 'a menu');
    eq(gamestate.keysTaken('', false), nil, 'nothing: XIHQ\'s keys');
    eq(gamestate.keysTaken('playermo', false), nil, 'the command menu: you can still move');
    local ffi = require('ffi');
    local fired = {};
    local realBypass, realAction, realOwn = keys.bypass, keys.onAction, keys.ownActive;
    keys.onAction = function (id) fired[#fired + 1] = id; end
    local lineOpen = true;
    keys.bypass = function () return gamestate.keysTaken('', lineOpen) ~= nil; end
    keys.usePreset('wow');
    local function poll(list)
        local buf = ffi.new('uint8_t[256]');
        for _, k in ipairs(list) do buf[k] = 0x80; end
        keys.key_state({ data_raw = buf });
        return buf;
    end
    local SPACE, I, A, W = 0x39, 0x17, 0x1E, 0x11;
    poll({});
    local p = poll({ SPACE }); poll({});
    p = poll({ I }); poll({});
    p = poll({ A, W });
    eq(#fired, 0, 'no jump, no Inventory');
    eq(p[A], 0x80, 'A typed as itself (not a turn)'); eq(p[W], 0x80, 'W as itself');
    eq(keys.turnAxis, 0, 'no turning');
    local e = { key = A, down = true, blocked = false };
    keys.key_data(e);
    eq(e.blocked, false, 'its press reaches the line');
    poll({});
    -- the line closed: XIHQ's keys again
    lineOpen = false;
    poll({ SPACE }); poll({});
    eq(fired[1], 'jump', 'Space jumps again');
    keys.bypass, keys.onAction, keys.ownActive = realBypass, realAction, realOwn;
    keys.usePreset('game');
    gamestate.event = realE;
end);

test('Actions: every category draws, magic says whose it is, search finds across them', function ()
    ui.wm.open('actions');
    local actions = require('modules.ui.windows.actions');
    for _, cat in ipairs({ 'ja', 'ws', 'magic', 'ma:t1', 'general', 'macros' }) do
        _G.lastIds = {};
        frames(1);
        noErrors();
        eq(_G.lastIds['##cat' .. cat], true, 'category listed: ' .. cat);
    end
    eq(game.spells()[1].job, 3, 'Cure comes from WHM');
    eq(game.GENERAL[1].text, '/attack <t>');
    ui.wm.close('actions');
end);

test('macros: lines run in turn; /wait and <wait n> hold the rest', function ()
    local steps = game.macroSteps('/ma "Cure" <me>\r\n/wait 2\n/p Done <wait 1>\n\n/ja "Provoke" <t>');
    eq(#steps, 3);
    eq(steps[1].cmd, '/ma "Cure" <me>'); eq(steps[1].delay, 0);
    eq(steps[2].cmd, '/p Done'); eq(steps[2].delay, 2);
    eq(steps[3].cmd, '/ja "Provoke" <t>'); eq(steps[3].delay, 3);
    sent = {};
    game.setMacro(1, { name = 'Pull', text = '/ja "Provoke" <t>\n/wait 0.01\n/p Pulling!' });
    hotbar.put(2, 1, { kind = 'macro', id = 1, name = 'Pull' });
    eq(hotbar.use(2, 1), true);
    eq(sent[1], '/ja "Provoke" <t>', 'first line now');
    eq(#sent, 1, 'the rest waits');
    local t0 = os.clock(); while os.clock() - t0 < 0.03 do end
    game.tick();
    eq(sent[2], '/p Pulling!', 'then the rest');
    eq(game.resolve({ kind = 'macro', id = 1 }).name, 'Pull');
    eq(game.resolve({ kind = 'macro', id = 9 }), nil, 'an empty macro');
end);

test('targeting: the box under the cursor nearest the camera wins', function ()
    local boxes = {
        { index = 10, l = 0, r = 100, t = 0, b = 100, depth = 20 },
        { index = 11, l = 50, r = 150, t = 0, b = 100, depth = 8 },
    };
    eq(targeting.choose(boxes, 75, 50), 11, 'overlap: nearer one');
    eq(targeting.choose(boxes, 25, 50), 10, 'only the far one');
    eq(targeting.choose(boxes, 300, 50), nil, 'nobody');
    -- an NPC the game doesn't draw (an Auction Counter) is clickable, but anyone drawn there wins
    local unseen = { { index = 12, l = 0, r = 100, t = 0, b = 100, depth = 2, unseen = true } };
    eq(targeting.choose(unseen, 50, 50), 12, 'an undrawn NPC alone');
    unseen[2] = boxes[1];
    eq(targeting.choose(unseen, 50, 50), 10, 'a drawn one before it, though farther');
end);

test('targeting: Tab goes to the next nearest and wraps; Shift+Tab goes back', function ()
    local list = { { index = 3 }, { index = 7 }, { index = 9 } };
    eq(targeting.nextIn(list, 0, 1), 3, 'no target: the nearest');
    eq(targeting.nextIn(list, 3, 1), 7);
    eq(targeting.nextIn(list, 9, 1), 3, 'wraps');
    eq(targeting.nextIn(list, 3, -1), 9, 'back wraps');
    eq(targeting.nextIn({}, 3, 1), nil, 'none around');
end);

test('targeting: a point straight ahead projects to the middle of the screen', function ()
    local I = { _11 = 1, _12 = 0, _13 = 0, _14 = 0, _21 = 0, _22 = 1, _23 = 0, _24 = 0, _31 = 0, _32 = 0, _33 = 1, _34 = 1,
        _41 = 0, _42 = 0, _43 = 0, _44 = 0 };
    local cam = { view = { _11 = 1, _12 = 0, _13 = 0, _21 = 0, _22 = 1, _23 = 0, _31 = 0, _32 = 0, _33 = 1, _41 = 0, _42 = 0, _43 = 0 },
        proj = I, vx = 0, vy = 0, vw = 1920, vh = 1080, kx = 1, ky = 1 };
    local x, y, depth = targeting.project(cam, 0, 0, 10);
    eq(x, 960, 'x'); eq(y, 540, 'y'); eq(depth, 10, 'depth');
    eq(targeting.project(cam, 0, 0, -5), nil, 'behind the camera');
end);

test('targeting: a click on someone else targets them; on your target it is only kept (enemy or player)', function ()
    targeted = {};
    local at = targeting.at;
    targeting.at = function () return 7; end
    eq(targeting.onClick(10, 10), true, 'someone else');
    eq(targeted[1], 7);
    targeting.at = function () return 5; end    -- 5 is the current target, an enemy
    eq(targeting.onClick(10, 10), true, 'the enemy you have: kept from the game (no command menu)');
    eq(#targeted, 1, 'and not targeted again');
    local real = target.GetTargetIndex;
    target.GetTargetIndex = function () return 2; end   -- a player
    targeting.at = function () return 2; end
    W.menu = nil;
    eq(targeting.onClick(10, 10), true, 'a player you have: kept from the game (no confirm)');
    eq(W.menu, nil, 'and no menu: acting is a right-click');
    W.menu = nil;
    target.GetTargetIndex = real;
    targeting.at = function () return nil; end
    eq(targeting.onClick(10, 10), false, 'nobody');
    eq(targeting.clickedNobody, true, 'said so: the camera keeps that click from the game (its command menu)');
    targeting.at = function () return 7; end
    targeting.onClick(10, 10);
    eq(targeting.clickedNobody, false, 'a click on someone: not nobody');
    targeting.at = at;
end);

test('talk: NPC lines in an event go to the box; the game still waits, with no words in its log', function ()
    local talk = require('modules.ui.windows.talk');
    local clock, presses, inEvent = 50, 0, true;
    local now, ev, press, toU = talk.now, talk.inEvent, talk.press, talk.toUtf8;
    talk.now = function () return clock; end
    talk.inEvent = function () return inEvent; end
    talk.press = function () presses = presses + 1; end
    talk.toUtf8 = function (x) return x; end
    talk.page = nil;
    local P = string.char(0x7F, 0x31);

    -- a line the game waits on
    local e = { mode_modified = 150, message_modified = 'Halver : Welcome to the castle.' .. P, blocked = true };
    talk.text_in(e);
    eq(e.message_modified, P, 'the game gets the wait, not the words');
    eq(e.blocked, false, 'and the line still reaches it');
    eq(talk.page.name, 'Halver', 'speaker');
    eq(talk.page.text, 'Welcome to the castle.', 'words');
    eq(talk.page.waits, true, 'waits');

    -- drawn (with the windows hidden for the event)
    ui.wm.open('character');
    frames(1);
    noErrors();
    eq(_G.lastIds['##talk'], true, 'the box is up');

    -- a click while it is written out shows it whole; the next presses Enter
    talk.page.full = false;
    talk.advance();
    eq(presses, 0, 'first click: shown whole');
    talk.advance();
    talk.tick();
    eq(presses, 1, 'second click: Enter (on the next frame)');
    talk.advance();
    talk.tick();
    eq(presses, 1, 'once');

    -- the next line starts a new page; one the game doesn't wait on stays out of its log
    local e2 = { mode_modified = 151, message_modified = 'Halver : Off you go.', blocked = false };
    talk.text_in(e2);
    eq(e2.blocked, false, 'not waited on: still the game\'s (its event goes on only once the line is written)');
    eq(e2.message_modified, 'Halver : Off you go.', 'as it was');
    eq(talk.page.text, 'Off you go.', 'a new page');
    eq(talk.page.waits, false);
    -- the game's copies of it (mode 190, at once): not shown again, still the game's
    local copy = { mode_modified = 190, message_modified = 'Halver : Off you go.', blocked = true };
    talk.text_in(copy);
    eq(talk.page.text, 'Off you go.', 'once in the box');
    eq(copy.blocked, false, 'the copy reaches the game too');
    -- the same speaker's next line, which waits, joins it
    local e3 = { mode_modified = 150, message_modified = 'Halver : Farewell.' .. P };
    talk.text_in(e3);
    eq(talk.page.text, 'Off you go.\nFarewell.', 'joined');
    eq(talk.page.waits, true);
    -- Enter pressed in the game: done, and the box goes a moment later
    talk.enterPressed();
    eq(talk.page.sent, true, 'done');
    clock = clock + 1;
    eq(talk.visible(), false, 'gone when nothing new comes');

    -- a choice ends the page: the event's next words start a new one
    local realQ = talk.choice.q;
    talk.page = nil;
    talk.text_in({ mode_modified = 151, message_modified = 'A home point can be set.' });
    talk.choice.q = { question = 'What will you do?', list = { { 'Travel', 0 } }, cursor = 1 };
    talk.tick();
    -- the game hid the mouse (its menu cursor moved by key): XIHQ draws one while the choice is up
    local realShown = talk.choice.cursorShown;
    talk.choice.cursorShown = function () return false; end
    talk.choice.q = { question = 'What will you do?', list = { { 'Travel', 0 } }, cursor = 1 };
    talk.choice.draw(1);
    eq(talk.choice.drawsCursor, true, 'XIHQ draws the mouse');
    talk.choice.cursorShown = realShown;
    talk.choice.q = nil;
    talk.choice.draw(1);
    eq(talk.choice.drawsCursor, false, 'back to Windows when the choice goes');
    -- a casket: the item picked; the next question ("Obtain this item?") with the game's item info: its tooltip
    -- pinned by the box (the game's not drawn); the event over: forgotten
    local C = talk.choice;
    local realPin, realInfo, pinned = C.itemPin, C.infoOpen, nil;
    C.itemPin = function (id) pinned = id; return true; end
    C.infoOpen = function () return true; end
    local realNow = C.now;
    local tNow = 100;
    C.now = function () return tNow; end
    C.q = { question = 'Which item will you obtain?', list = { { 'None of them.', 0 }, { 'A beehive chip.', 1, 912 } }, cursor = 1 };
    C.choose(2);
    eq(C.picked and C.picked.id, 912, 'the item picked');
    C.notePick(tNow);             -- the game opens its item info for it...
    C.infoOpen = function () return false; end
    C.notePick(tNow + 0.5);       -- ...and closes it again (before or just after the question is up)
    local yes = { question = 'Obtain this item?', list = { { 'Yes.', 0 }, { 'No.', 1 } }, cursor = 1 };
    C.pinFor(yes);
    C.q = yes;
    C.draw(1);
    eq(pinned, 912, 'its tooltip by the box, the game\'s item info closed or not');
    yes.chosen = true;
    pinned = nil;
    C.draw(1);
    eq(pinned, nil, 'answered: gone');
    -- an item the game showed no info for, or one too long ago: no tooltip
    C.picked = { id = 913, at = tNow };
    local q2 = { question = 'Anything else?', list = { { 'Yes.', 0 } }, cursor = 1 };
    C.pinFor(q2);
    eq(q2.pin, nil, 'no item info seen: none');
    C.infoOpen = function () return true; end
    C.notePick(tNow + C.PICK_KEEP + 1);
    eq(C.picked, nil, 'too long ago: forgotten');
    C.now = realNow;
    C.seq, C.q = nil, nil;
    C.itemPin, C.infoOpen = realPin, realInfo;
    talk.choice.q = realQ;
    clock = clock + 1;
    talk.text_in({ mode_modified = 151, message_modified = 'You may change the method.' });
    eq(talk.page.text, 'You may change the method.', 'a new page after the choice');
    talk.page = nil;

    -- a line with a code XIHQ doesn't know: in the box all the same; the game gets it as it came
    local odd = 'Halver : Choose.' .. string.char(0x7F, 0x92) .. P;
    local e4 = { mode_modified = 150, message_modified = odd, blocked = false };
    talk.text_in(e4);
    eq(e4.message_modified, odd, 'untouched for the game');
    eq(talk.page and talk.page.text, 'Choose.', 'in the box');
    talk.page = nil;

    -- outside events: chat as before
    inEvent = false;
    local e5 = { mode_modified = 150, message_modified = 'Guard : Halt.' .. P };
    talk.text_in(e5);
    eq(e5.message_modified, 'Guard : Halt.' .. P, 'untouched outside events');

    -- off: untouched
    inEvent = true;
    S.talk = false;
    local e6 = { mode_modified = 150, message_modified = 'Guard : Halt.' .. P };
    talk.text_in(e6);
    eq(e6.message_modified, 'Guard : Halt.' .. P, 'untouched when off');
    S.talk = nil;

    ui.wm.close('character');
    talk.now, talk.inEvent, talk.press, talk.toUtf8 = now, ev, press, toU;
    talk.page = nil;
end);

test('talk: a cutscene with timed lines stays in the box; the game\'s window never shows half blank', function ()
    -- Kaede (Port Bastok, "Ayame and Kaede"): a beta tester saw the box close and the game's log open with
    -- blank lines. Any line with a timing code (7F 34 / 35 / 36) was left to the game's window mid-event:
    -- that window showed the lines before it, whose words the box had, and the box went.
    local talk = require('modules.ui.windows.talk');
    local clock = 70;
    local now, ev, toU, hide, chatHides = talk.now, talk.inEvent, talk.toUtf8, talk.hideNative, talk.chatHidesLog;
    local shown = {};
    talk.now = function () return clock; end
    talk.inEvent = function () return true; end
    talk.toUtf8 = function (x) return x; end
    talk.chatHidesLog = function () return true; end
    talk.hideNative = function (on, log) shown[#shown + 1] = { on = on, log = log }; end
    talk.page = nil;
    local P = string.char(0x7F, 0x31);
    local function say(line)
        local e = { mode_modified = 150, message = line, message_modified = line, blocked = true };
        talk.text_in(e);
        talk.tick();
        return e;
    end
    local function allHidden(what)
        for i, s in ipairs(shown) do
            eq(s.on, true, what .. ': the game\'s event window not drawn (frame ' .. i .. ')');
            eq(s.log, true, what .. ': the game\'s log not drawn (frame ' .. i .. ')');
        end
        shown = {};
    end

    local e1 = say('Kaede : Hey. Have you heard of my sister Ayame?' .. P);
    eq(e1.message_modified, P, 'a plain line: the wait alone');
    eq(talk.page.text, 'Hey. Have you heard of my sister Ayame?');
    allHidden('a plain line');
    talk.enterPressed();
    clock = clock + 0.2;

    -- a pause mid-line, then the wait: the game keeps both, in order; the box has the words
    local e2 = say('Ensetsu : Is it true?' .. string.char(0x7F, 0x36, 0x01) .. '\nYou really defeated a prime avatar!?' .. P);
    eq(e2.message_modified, string.char(0x7F, 0x36, 0x01) .. P, 'the pause and the wait, no words');
    eq(talk.page.name, 'Ensetsu', 'in the box');
    eq(talk.page.text, 'Is it true? You really defeated a prime avatar!?', 'the pause\'s byte is no text');
    eq(talk.page.waits, true);
    allHidden('a paused line');
    talk.enterPressed();
    clock = clock + 0.2;

    -- a line held a time before Enter (a home point's), its byte a line break's: no break in the words
    local e3 = say('Kaede : Docking.' .. string.char(0x7F, 0x34, 0x0A) .. P);
    eq(e3.message_modified, string.char(0x7F, 0x34, 0x0A) .. P, 'the time and the wait');
    eq(talk.page.text, 'Docking.', 'words only');
    allHidden('a timed line');
    talk.enterPressed();
    clock = clock + 0.2;

    -- a line that closes by itself: goes to the game as it came (it goes on once written), the box shows it
    local timed = 'Kaede : I hate you!' .. string.char(0x7F, 0x34, 0x02);
    local e4 = say(timed);
    eq(e4.message_modified, timed, 'as it came');
    eq(e4.blocked, false, 'the game has it');
    eq(talk.page.text, 'I hate you!', 'in the box');
    eq(talk.page.waits, false, 'not waited on');
    eq(talk.visible(), true, 'up');
    allHidden('a line that closes itself');

    -- a code XIHQ doesn't know, waited on: as it came to the game, the words in the box, nothing of the game's shown
    clock = clock + 5;
    local odd = 'Ensetsu : Mom!' .. string.char(0x7F, 0x92) .. P;
    local e5 = say(odd);
    eq(e5.message_modified, odd, 'as it came');
    eq(talk.page.text, 'Mom!', 'in the box');
    eq(talk.visible(), true, 'up while it waits');
    allHidden('an unknown code');

    talk.now, talk.inEvent, talk.toUtf8, talk.hideNative, talk.chatHidesLog = now, ev, toU, hide, chatHides;
    talk.page = nil;
end);

test('talk: a click on the box goes on once, and the game never gets it', function ()
    local talk = require('modules.ui.windows.talk');
    local presses = 0;
    local ev, press, toU = talk.inEvent, talk.press, talk.toUtf8;
    talk.inEvent = function () return true; end
    talk.press = function () presses = presses + 1; end
    talk.toUtf8 = function (x) return x; end
    talk.page = nil;
    talk.text_in({ mode_modified = 150, message_modified = 'Halver : Hello.' .. string.char(0x7F, 0x31) });
    talk.page.full = true;
    frames(1);
    local b = talk.box;
    eq(type(b), 'table', 'the box is known');
    local mx, my = (b[1] + b[3]) / 2, (b[2] + b[4]) / 2;
    local down = { message = 0x201, x = mx, y = my };
    talk.mouse(down);
    talk.tick();
    eq(down.blocked, true, 'press kept from the game');
    eq(presses, 1, 'Enter once');
    local up = { message = 0x202, x = mx, y = my };
    talk.mouse(up);
    eq(up.blocked, true, 'release kept from the game');
    eq(presses, 1, 'still once');
    local away = { message = 0x201, x = b[1] - 50, y = my };
    talk.mouse(away);
    eq(away.blocked, true, 'a click elsewhere in the event: kept from the game too (it would go on)');
    talk.mouse({ message = 0x202, x = b[1] - 50, y = my });
    eq(presses, 1, 'and it sends nothing on');
    talk.inEvent, talk.press, talk.toUtf8 = ev, press, toU;
    talk.page, talk.box = nil, nil;
end);

test('talk: goes on through the event window; the waiting code can be switched for a test', function ()
    local talk = require('modules.ui.windows.talk');
    local went, presses, repaired = 0, 0, 0;
    local ev, press, toU, msg = talk.inEvent, talk.press, talk.toUtf8, talk.msg;
    talk.inEvent = function () return true; end
    talk.press = function () presses = presses + 1; end
    talk.toUtf8 = function (x) return x; end
    talk.msg = { repair = function () repaired = repaired + 1; end, goOn = function () went = went + 1; return true; end };
    talk.page, talk.native = nil, false;
    local e = { mode_modified = 150, message_modified = 'Halver : Hello.' .. string.char(0x7F, 0x31) };
    talk.text_in(e);
    eq(e.message_modified, string.char(0x7F, 0x31), 'the game own prompt by default');
    talk.tick();
    eq(repaired > 0, true, 'the wait menu is checked');
    talk.page.full = true;
    talk.advance();
    talk.tick();
    eq(went, 1, 'went on through the window');
    eq(presses, 0, 'no key tap needed');
    -- with the window not found: a key tap
    talk.msg.goOn = function () return false; end
    talk.text_in({ mode_modified = 150, message_modified = 'Halver : Again.' .. string.char(0x7F, 0x31) });
    talk.page.full = true;
    talk.advance();
    talk.tick();
    eq(presses, 1, 'Enter tapped instead');
    -- another waiting code, for a test in game
    talk.prompt = '34';
    local e2 = { mode_modified = 150, message_modified = 'Halver : Bye.' .. string.char(0x7F, 0x31) };
    talk.text_in(e2);
    eq(e2.message_modified, string.char(0x7F, 0x34, 0xFF), 'timed close instead');
    talk.prompt = '31';
    talk.inEvent, talk.press, talk.toUtf8, talk.msg = ev, press, toU, msg;
    talk.page, talk.native = nil, false;
end);

test('talk: the box gets the game line (no timestamps), the name only on its plate, colours kept', function ()
    local talk = require('modules.ui.windows.talk');
    local ev, toU = talk.inEvent, talk.toUtf8;
    talk.inEvent = function () return true; end
    talk.toUtf8 = function (x) return x; end
    talk.page = nil;
    local P = string.char(0x7F, 0x31);
    local game = "Mariadok : Your fate rides on the changing winds of Vana'diel.\7   I can give you insight on "
        .. '\30\2Rolanberry\30\1 trees.' .. P;
    -- as a timestamp add-on leaves it
    local stamped = '\30Q[21:47:01]\30\1 ' .. game:gsub('\7', '\n\30Q[21:47:01]\30\1 ');
    local e = { mode = 151, mode_modified = 151, message = game, message_modified = stamped };
    talk.text_in(e);
    eq(talk.page.name, 'Mariadok', 'speaker on the plate');
    eq(talk.page.text, "Your fate rides on the changing winds of Vana'diel. I can give you insight on Rolanberry trees.",
        'no name, no time, one paragraph');
    local item;
    for _, r in ipairs(talk.page.runs) do if r.t == 'Rolanberry' then item = r; end end
    eq(item ~= nil and item.c ~= nil, true, 'the item keeps its colour');
    -- a stamped line with no original still loses its time
    local name, _, text = talk.clean(stamped);
    eq(name, 'Mariadok', 'name from a stamped line');
    eq(text:sub(1, 15), 'Your fate rides', 'time gone');
    -- laid out: words in order, the item a piece of its own, spaces kept between runs
    local lines = talk.layout(talk.page, 100000, 19);
    eq(#lines, 1, 'one line when wide');
    local words = {};
    for _, pc in ipairs(lines[1]) do words[#words + 1] = pc.t; end
    eq(table.concat(words, ' '), talk.page.text, 'every word');
    local narrow = talk.layout({ runs = talk.page.runs }, 120, 19);
    eq(#narrow > 1, true, 'wraps when narrow');
    -- narration: no plate
    local n2 = talk.clean('The door is locked.' .. P);
    eq(n2, nil, 'no speaker');
    talk.inEvent, talk.toUtf8 = ev, toU;
    talk.page = nil;
end);

-- a fake dialogue file: messages in the game's layout (first dword in the clear, the rest XOR 0x80)
local function dialogFile(msgs)
    local count = #msgs;
    local offs, body = {}, {};
    local at = count * 4;
    for i, m in ipairs(msgs) do offs[i] = at; body[i] = m; at = at + #m; end
    local function le(v) return string.char(v % 256, math.floor(v / 256) % 256, math.floor(v / 65536) % 256, math.floor(v / 16777216) % 256); end
    local data = {};
    for i = 1, count do data[#data + 1] = le(offs[i]); end
    for i = 1, count do data[#data + 1] = body[i]; end
    local plain = table.concat(data);
    local x = {};
    for i = 1, #plain do x[i] = string.char(bit.bxor(plain:byte(i), 0x80)); end
    return le(0x10000000 + #plain) .. table.concat(x);
end

test('choice: the question and answers come from the zone dialogue file', function ()
    local data = require('lib.eventdata');
    local q = data.decodeQuery('Which forecast, \8?\11Today.\7Tomorrow in \10\1 \127\146\1[day/days].\7Never mind.\7\0',
        { player = 'Ghast', params = { [1] = 3 } });
    eq(q.question, 'Which forecast, Ghast?', 'question');
    eq(#q.options, 3, 'three answers');
    eq(q.options[2], 'Tomorrow in 3 days.', 'number and plural');
    local v = data.visible(q, 2);
    eq(#v, 2, 'the mask hides one');
    eq(v[2][1], 'Never mind.', 'the rest in order');
    eq(v[2][2], 2, 'with its index');

    -- a home point's favourites (Port Windurst message 11102): zone names and numbers from the event
    -- engine's slots, past the 8 parameters
    local fav = 'Teleport where?\7\11None of these.\7\1\5\56\130\129\128\128 #\10\17.\7\1\5\56\130\130\128\128 #\10\18.\7'
        .. '\12\33[Add to favorites/Remove from favorites].\127\49\0\7';
    local work = { [1] = 230, [2] = 240, [17] = 1, [18] = 3, [33] = 0 };
    local fq = data.decodeQuery(fav, { params = {}, work = function (n) return work[n]; end,
        zoneName = function (z) return ({ [230] = 'Southern San d\'Oria', [240] = 'Port Windurst' })[z]; end });
    eq(fq.question, 'Teleport where?', 'favourites: question');
    eq(fq.options[2], 'Southern San d\'Oria #1.', 'zone name and number');
    eq(fq.options[3], 'Port Windurst #3.', 'the second');
    eq(fq.options[4], 'Add to favorites.', 'selector from a slot');
    -- slots below 8 come from the event's work too (it changes them), the parameters only when it has none
    local GO = 'Go?\11To \1\5\56\130\129\128\128.\7\0';
    local names = { [230] = 'Southern San d\'Oria', [240] = 'Port Windurst' };
    local pq = data.decodeQuery(GO, { params = { [1] = 230 },
        work = function (n) return n == 1 and 240 or nil; end, zoneName = function (z) return names[z]; end });
    eq(pq.options[1], 'To Port Windurst.', 'work before parameters');
    pq = data.decodeQuery(GO, { params = { [1] = 230 },
        work = function () return nil; end, zoneName = function (z) return names[z]; end });
    eq(pq.options[1], 'To Southern San d\'Oria.', 'parameters without work');
    -- a home point's "Current region" list, as logged in game: names and numbers from work slot 37 on
    local REGION = 'Teleport where?\7\11Never mind.\7\1\5\56\130\129\128\128.\7\1\5\56\130\130\128\128.\7\0';
    local logged = { [0] = 75497472, [4] = 26, [9] = 0xFFFFFFFC, [18] = 10, [20] = 4095, [37] = 1, [38] = 240,
        [39] = 2, [40] = 9, [41] = 68, [42] = 240 };
    local zctx = { params = {}, work = function (n) return logged[n]; end,
        zoneName = function (z) return ({ [240] = 'Port Windurst', [26] = 'Tavnazian Safehold' })[z]; end };
    local rq, b = data.decodeBest(REGION, zctx);
    eq(b, 37, 'from slot 37');
    eq(rq.options[2], 'Port Windurst.', 'the zone, not a blank');
    -- where slot 0 on names more zones (no names past 37), it is used
    local low = { [1] = 230, [2] = 240 };
    local lctx = { params = {}, work = function (n) return low[n]; end,
        zoneName = function (z) return ({ [230] = 'Southern San d\'Oria', [240] = 'Port Windurst' })[z]; end };
    rq, b = data.decodeBest(REGION, lctx);
    eq(b, 0, 'from slot 0 when that names the zones');
    eq(rq.options[3], 'Port Windurst.', 'second');
    -- what XIHQ can't fill goes to the game's menu, but only when it is on a line that is shown
    rq = data.decodeBest(REGION, zctx);
    eq(data.unread(rq, data.visible(rq, 0xFFFFFFFC)), false, 'the blank zones are on hidden lines');
    eq(rq.options[3], '.', 'marks taken out');
    rq = data.decodeBest(REGION, zctx);
    eq(data.unread(rq, data.visible(rq, 0)), true, 'a shown line with a zone not found: the game menu');
    local TITLES = 'Which title do you return to?\7\11None.\7\1\5\18\130\129\128\128.\7\0';
    rq = data.decodeBest(TITLES, zctx);
    eq(data.unread(rq, data.visible(rq, 0)), true, 'titles: not read, the game menu');
    -- titles, items and key items (eventdata M.NAMED), by id or from the event's work, as the dialogue files have them
    local items = { [4112] = { name = 'Potion', singular = 'potion', plural = 'potions' },
        [1454] = { name = 'Ranperre Goldpiece', singular = 'ranperre goldpiece' },
        [10193] = { name = "Cipher: Monberaux" }, [8711] = { name = 'Copper A.M.A.N. Voucher' } };
    local kis = { [3170] = 'deed voucher', [275] = 'star seeker', [1234] = 'synergy crucible' };
    local traced = {};
    local function nctx(slots)
        return { params = {}, work = function (n) return slots[n]; end,
            zoneName = function (z) return ({ [100] = 'West Ronfaure' })[z]; end,
            itemName = function (id, form) local r = items[id]; return r and r[form]; end,
            keyItemName = function (id) return kis[id]; end,
            titleName = function (id) return ({ [6] = 'Mercenary Rank' })[id]; end,
            trace = function (l) traced[#traced + 1] = l; end };
    end
    local function one(text, slots, mask)
        local q = data.decodeQuery(text, nctx(slots or {}));
        local unread = data.unread(q, data.visible(q, mask or 0));
        return q, unread;
    end
    -- 12: a title from a slot (a bard's "Which title do you return to?")
    local tq, tu = one('Which title?\7\11None.\7\1\5\18\130\129\128\128.\7\0', { [1] = 6 });
    eq(tq.options[2], 'Mercenary Rank.', 'title from its slot');
    eq(tu, false, 'title: read, XIHQ shows it');
    -- 23: crafting's "Confirm: <item>" from slot 8 (7F 80 01 before it draws nothing)
    tq, tu = one('Confirm: \127\128\1\1\5\35\130\136\128\128\7\11Yes.\7Redo.\127\49\0\7', { [8] = 4112 });
    eq(tq.question, 'Confirm: Potion', 'item name from a slot');
    eq(tu, false, 'item: read');
    -- 20 and 30 hold the id itself: a Deeds of Heroism reward, A.M.A.N. vouchers (key items 3170 on)
    tq = one('What would you like to do?\7\11Use an A.M.A.N. voucher.\7Receive a \1\5\32\130\209\207\128.\7'
        .. '\127\128\1\1\5\32\130\135\196\128 x7: 10.\7\0');
    eq(tq.options[2], 'Receive a Cipher: Monberaux.', 'item by id (10193)');
    eq(tq.options[3], 'Copper A.M.A.N. Voucher x7: 10.', 'item by id (8711)');
    tq, tu = one('Do you want to use an A.M.A.N. voucher?\7\11\127\128\1\1\5\48\130\226\152\128.\7\1\5\48\130\147\130\128.\7\0');
    eq(tq.options[1], 'deed voucher.', 'key item by id (3170)');
    eq(tq.options[2], 'star seeker.', 'key item by id (275)');
    eq(tu, false, 'key items by id: read');
    -- 24 ("a <item>", here by id: past the work's slots), 25 (plural), 29 (a count's slot, then the item's)
    tq = one('Hm?\7\11\1\5\36\130\174\139\128!?\7Purchase \1\5\37\130\128\128\128.\7Deliver \10\1 \1\9\41\130\129\128\128\130\128\128\128.\7'
        .. 'Just \1\9\41\130\130\128\128\130\128\128\128.\7\0', { [0] = 4112, [1] = 3, [2] = 1 });
    eq(tq.options[1], 'ranperre goldpiece!?', 'a <item>: its log name, by id 1454');
    eq(tq.options[2], 'Purchase potions.', 'items: plural');
    eq(tq.options[3], 'Deliver 3 potions.', 'n items: plural past one');
    eq(tq.options[4], 'Just potion.', 'n items: one');
    -- 33 and 36: key items from a slot (Abyssea's "Discard which one?"); 37: a zone by id
    tq, tu = one('Discard which one?\7\11None for now.\7\127\128\1\1\5\54\130\128\128\128.\7\1\5\51\130\129\128\128.\7'
        .. 'In \1\5\55\130\228\128\128.\7\0', { [0] = 1234, [1] = 275 });
    eq(tq.options[2], 'synergy crucible.', 'a <key item> from a slot');
    eq(tq.options[3], 'star seeker.', 'key item from a slot');
    eq(tq.options[4], 'In West Ronfaure.', 'zone by id (100)');
    eq(tu, false, 'all read');
    -- from slot 37 on, as a home point's lists (decodeBest)
    local bctx = nctx({ [37 + 8] = 4112 });
    local bq, bb = data.decodeBest('Confirm: \1\5\35\130\136\128\128\7\11Yes.\7\0', bctx);
    eq(bb, 37, 'slot 37 on');
    eq(bq.question, 'Confirm: Potion', 'item from work slot 45');
    -- never a wrong name: not found, an empty slot, a table not known, a shape not known -> the game's menu
    local _, u1 = one('Buy?\7\11\1\5\35\130\128\128\128.\7\0', { [0] = 9999 });
    eq(u1, true, 'an item not found: the game');
    local _, u2 = one('Buy?\7\11\1\5\35\130\128\128\128.\7\0', { [0] = 0 });
    eq(u2, true, 'an empty slot (0): the game');
    local _, u3 = one('Use how many \1\5\53\130\128\128\128?\7\11None.\7\0', { [0] = 275 });
    eq(u3, true, 'key items counted (35, no plural to be had): the game');
    local _, u4 = one('Which objective?\7\11None.\7\1\5\64\130\128\128\128.\7\0', { [0] = 1 });
    eq(u4, true, 'objectives (40): the game');
    local _, u5 = one('Attempt which objective?\7\11None.\7\1\8\131\129\135\128\130\128\128\128.\7\0', { [0] = 1 });
    eq(u5, true, 'objectives (01 08 83): the game');
    local _, u6 = one('Hm?\7\11\1\5\35\140\128\128\128.\7\0', { [0] = 4112 });
    eq(u6, true, 'a value of a shape not known: the game');
    local _, u7 = one('Which title?\7\11\1\5\18\130\129\128\128.\7\0', { [1] = 7 });
    eq(u7, true, 'a title not found: the game');
    items[5] = { name = '.' };
    local _, u8 = one('Buy?\7\11\1\5\35\130\128\128\128.\7\0', { [0] = 5 });
    eq(u8, true, 'an unused id (named "."): the game');
    -- /xihq debug follows each one
    local found = false;
    for _, l in ipairs(traced) do
        if l:find('item (23) slot 8 (work 8) = 4112', 1, true) and l:find('-> Potion', 1, true) then found = true; end
    end
    eq(found, true, 'the trace says what a named thing resolved to');
    local GARDEN = 'Visit whose Mog Garden?\7\11No one.\7\25\1 garden.\7\0';
    rq = data.decodeBest(GARDEN, zctx);
    eq(data.unread(rq, data.visible(rq, 0)), true, 'players names from a list: the game menu');
    local ICONS = 'Confirm?\7\11Yes \239\31.\7No.\127\49\0\7';
    rq = data.decodeBest(ICONS, zctx);
    eq(data.unread(rq, data.visible(rq, 0)), false, 'icons and the prompt: nothing to fill');

    local read = data.readFile;
    data.readFile = function (id) return id == 6420 + 230 and dialogFile({ 'Hello.\0', 'Pick?\11Yes.\7No.\7\0' }) or nil; end
    eq(data.message(230, 1), 'Pick?\11Yes.\7No.\7\0', 'message 1');
    eq(data.message(230, 0), 'Hello.\0', 'message 0');
    eq(data.message(230, 2), nil, 'no such message');
    data.readFile = read;
end);

test('choice: the event engine on a choice gives its message, cursor and mask', function ()
    local data = require('lib.eventdata');
    local bytes = {};
    local function w8(a, v) bytes[a] = v; end
    local function w16(a, v) w8(a, v % 256); w8(a + 1, math.floor(v / 256)); end
    local function w32(a, v) w16(a, v % 65536); w16(a + 2, math.floor(v / 65536)); end
    local fake = {
        read_uint8 = function (a) return bytes[a] or 0; end,
        read_uint16 = function (a) return (bytes[a] or 0) + (bytes[a + 1] or 0) * 256; end,
        read_uint32 = function (a) return (bytes[a] or 0) + (bytes[a + 1] or 0) * 256 + (bytes[a + 2] or 0) * 65536 + (bytes[a + 3] or 0) * 16777216; end,
    };
    local ev, code, refs, ext = 0x1000, 0x2000, 0x3000, 0x4000;
    w32(ev + 0x1C, refs); w32(ev + 0x20, code); w32(ev + 0x25C, ext);   -- ExtData[0] only, for now
    -- 24 [ref 2] [local 5] [ref 0], then 25 (waiting)
    w8(code + 10, 0x24); w16(code + 11, 0x8002); w16(code + 13, 5); w16(code + 15, 0x8000); w8(code + 17, 0x25);
    w32(refs + 8, 7321); w32(refs, 0); w32(ext + 20, 1);
    w16(ev + 0x256, 17);
    local mem = data.mem;
    data.mem = function () return fake; end
    local q = data.queryAt(ev);
    eq(q and q.msg, 7321, 'message from the references');
    eq(q and q.cursor, 1, 'cursor from local work');
    eq(q and q.mask, 0, 'mask');
    w16(ev + 0x256, 12);
    eq(data.queryAt(ev), nil, 'not on a choice');
    -- D4 00 (the map and a choice: a home point's favourites), as seen in game:
    -- D4 00 21 80 0D 00 0C 00 [25]
    for a = 0, 40 do bytes[code + a] = nil; end
    local seq = { 0xD4, 0x00, 0x21, 0x80, 0x0D, 0x00, 0x0C, 0x00, 0x25 };
    for i, b in ipairs(seq) do w8(code + 19 + i, b); end
    w32(refs + 4 * 0x21, 11105); w32(ext + 4 * 0x0D, 2); w32(ext + 4 * 0x0C, 0xFFFFFFF0);
    w16(ev + 0x256, 28);   -- on the 25
    q = data.queryAt(ev);
    eq(q and q.msg, 11105, 'D4 00: message');
    eq(q and q.cursor, 2, 'D4 00: cursor');
    eq(q and q.mask, 0xFFFFFFF0, 'D4 00: mask');
    w16(ev + 0x256, 20);   -- on the D4 itself
    eq(data.queryAt(ev) and data.queryAt(ev).msg, 11105, 'on the D4');
    -- the running copy of the work (ExtData[1], +0x260) is read when set; the first copy above is the fallback.
    -- +0x264 is a change counter, never read as a pointer.
    local ext1 = 0x5000;
    w32(ev + 0x264, 3);
    eq(data.workLocal(ev, 0x0D), 2, 'a change counter is not the work');
    w32(ev + 0x260, ext1); w32(ext1 + 4 * 0x0D, 4); w32(ext1 + 4 * 0x0C, 0xFFFFFF0F);
    q = data.queryAt(ev);
    eq(q and q.cursor, 4, 'running work: cursor');
    eq(q and q.mask, 0xFFFFFF0F, 'running work: mask');
    eq(data.workLocal(ev, 0x0D), 4, 'workLocal reads the running copy');
    eq(data.workLocal(ev, 0x0D, 0), 2, 'and the first copy on request');
    w32(ev + 0x260, 0); w32(ev + 0x264, 0);
    bytes[code + 21] = 0x01;   -- D4 01: something else
    eq(data.queryAt(ev), nil, 'other D4 subs: not a choice');
    data.mem = mem;
end);

test('choice: shown as a list; a click answers through the game cursor and Enter', function ()
    local choice = require('modules.ui.windows.choice');
    local data = require('lib.eventdata');
    local taps, clock = {}, 100;
    local saved = { choice.find, choice.context, choice.menu, choice.tap, choice.now, data.readFile };
    local talk = require('modules.ui.windows.talk');
    local ev = talk.inEvent;
    talk.inEvent = function () return true; end
    choice.find = function () return { msg = 1, cursor = 0, mask = 0, ops = { 0x8000, 0, 0 } }, 7; end
    choice.context = function () return { zone = 231, player = 'Ghast', params = {} }; end
    choice.menu = function () return 'query'; end
    choice.tap = function (k) taps[#taps + 1] = k; end
    choice.now = function () return clock; end
    data.readFile = function () return dialogFile({ 'x\0', 'Where to?\11North.\7South.\7West.\7\0' }); end
    choice.tick(true);
    eq(choice.q and #choice.q.list, 3, 'three answers');
    eq(choice.q.question, 'Where to?', 'question');
    eq(choice.q.cursor, 1, 'the game cursor starts on the first');
    choice.cursorKey(1);
    eq(choice.q.cursor, 2, 'follows Down');
    frames(1);
    noErrors();
    eq(_G.lastIds['##choice'], true, 'the list is up');
    local r = choice.rows[3];
    local down = { message = 0x201, x = (r[1] + r[3]) / 2, y = (r[2] + r[4]) / 2 };
    choice.mouse(down);
    eq(down.blocked, true, 'the click is kept from the game');
    for _ = 1, 4 do clock = clock + 0.2; choice.tick(true); end
    eq(table.concat(taps, ','), '208,28', 'one Down, then Enter');
    choice.menu = function () return ''; end
    choice.tick(true);
    eq(choice.q, nil, 'gone when the game closes it');
    choice.find, choice.context, choice.menu, choice.tap, choice.now, data.readFile = unpack(saved);
    talk.inEvent = ev;
end);

test('nativehide: the stub skips the listed menus and runs the replaced bytes for the rest', function ()
    local hide = require('lib.nativehide');
    local orig = string.char(0xA1, 0x84, 0x93, 0x12, 0x05);
    local base, skipTo = 0x10000000, 0x20000000;
    local bytes, code = hide.stub(base, orig, skipTo);
    eq(bytes:sub(1, 4), 'XIFH', 'marked');
    eq(bytes:sub(5, 9), orig, 'keeps the original bytes');
    local list = base + 12;
    eq(code, list + 4 * hide.slots, 'code after the list');
    local c = bytes:sub(code - base + 1);
    local function u32(s, i) return s:byte(i) + s:byte(i + 1) * 256 + s:byte(i + 2) * 65536 + s:byte(i + 3) * 16777216; end
    -- first the count XIHQ keeps up: at 0 nothing is skipped (a XIHQ that stopped gives the menus back)
    local alive = base + hide.ALIVE_AT;
    eq(c:sub(1, 2), string.char(0x83, 0x3D), 'cmp dword [alive], 0');
    eq(u32(c, 3), alive, 'the count');
    eq(c:byte(7), 0, '0');
    eq(c:sub(8, 9), string.char(0x0F, 0x8E), 'jle');
    local P = 19;
    eq(c:sub(14, 15), string.char(0xFF, 0x0D), 'dec dword [alive]');
    eq(u32(c, 16), alive, 'the count');
    eq(14 + bit.tobit(u32(c, 10)), P + hide.slots * 8 + 1, 'jle: to the original instruction');
    eq(#bytes <= hide.ALIVE_AT, true, 'the count after the stub');
    local hideAt;
    for i = 0, hide.slots - 1 do
        local at = P + i * 8 + 1;
        eq(c:sub(at, at + 1), string.char(0x3B, 0x2D), 'cmp ebp, [slot]');
        eq(u32(c, at + 2), list + 4 * i, 'slot address');
        eq(c:byte(at + 6), 0x74, 'je');
        local target = (at + 8) + c:byte(at + 7);   -- 1-based index of the byte after the je, plus its jump
        hideAt = hideAt or target;
        eq(target, hideAt, 'all go to the same place');
    end
    local after = P + hide.slots * 8 + 1;
    eq(c:sub(after, after + 4), orig, 'then the original instruction');
    eq(c:byte(after + 5), 0xC3, 'and ret');
    eq(hideAt, after + 6, 'skipped ones go past the ret');
    eq(c:sub(hideAt, hideAt + 2), string.char(0x83, 0xC4, 0x04), 'drop the return address');
    eq(c:byte(hideAt + 3), 0xE9, 'jmp');
    local rel = bit.tobit(u32(c, hideAt + 4));
    eq(code + (hideAt - 1) + 8 + rel, skipTo, 'to the end of the menu draw');
end);

test('nativehide: every slot\'s short jump reaches, and the stub fits its 256 bytes', function ()
    local hide = require('lib.nativehide');
    local orig = string.char(0xA1, 0x84, 0x93, 0x12, 0x05);
    local base = 0x10000000;
    local bytes, code = hide.stub(base, orig, 0x20000000);
    eq(#bytes <= 256, true, 'fits the memory set aside');
    local c = bytes:sub(code - base + 1);
    for i = 0, hide.slots - 1 do
        eq(c:byte(19 + i * 8 + 8) <= 127, true, 'slot ' .. i .. ': je forward within a short jump');
    end
    eq(hide.slots >= 12, true, 'room for the event boxes, the log and the HUD pieces at once');
end);

test("the game's own HUD pieces are hidden while XIHQ's own take their places; all back when off", function ()
    local gamestate = require('lib.gamestate');
    local S, wm = ui.S, ui.wm;
    local was = {};
    for _, id in ipairs({ 'minimap', 'party', 'target', 'castbar', 'buffs' }) do was[id] = wm.isOpen(id); wm.open(id); end
    local realE, realM = gamestate.event, gamestate.menu;
    gamestate.event = function () return false; end
    gamestate.menu = function () return ''; end
    local h = ui.nativeHidden();
    for _, n in ipairs({ 'partywin', 'buff', 'targetwi', 'casttime', 'compass' }) do
        eq(h and h[n], true, n .. ' hidden');
    end
    for _, n in ipairs({ 'logwindo', 'inline', 'menuwind', 'comyn' }) do
        eq(h[n], nil, n .. ' stays the game\'s');
    end
    eq(h.playermo, true, 'the command menu: never drawn with XIHQ on (modules/ui/cmdmenu)');
    eq(h.msgline, nil, "the game's line: its own");
    local fr = require('modules.ui.friends');
    fr.asking = { name = 'Petpal', at = 0 };
    eq(ui.nativeHidden().msgline, true, "/befriend's line: hidden while XIHQ's box asks Send / Cancel");
    fr.asking = nil;
    wm.close('party');
    h = ui.nativeHidden();
    eq(h.partywin, true, 'XIHQ\'s party list hidden: the game\'s still hidden (XIHQ is the UI)');
    eq(h.buff, true, 'its status icons still hidden');
    wm.open('party');
    local hudW = require('modules.ui.windows.hud');
    local realShown = hudW.partyShown;
    hudW.partyShown = function () return false; end   -- alone: XIHQ's list not drawn
    eq(ui.nativeHidden().partywin, true, 'alone: the game\'s hidden too');
    hudW.partyShown = realShown;
    S.enabled = false;
    eq(ui.nativeHidden(), nil, 'classic mode: the game\'s party list back');
    S.enabled = true;
    wm.close('party');
    eq(h.targetwi, true, 'the others still hidden');
    wm.close('buffs');
    eq(ui.nativeHidden().buff, nil, "XIHQ's Buffs hidden: the game's status icons show");
    wm.open('buffs');
    wm.open('party');
    -- (no HUD pieces: the command menu, never drawn while XIHQ is on (modules/ui/cmdmenu), the server's
    -- menu, asked in XIHQ's choice box, the treasure pool's two, XIHQ's Treasure Pool in their place, and the
    -- search and blacklist menus, XIHQ's Social in their place)
    local socialMenus = {};   -- (and Linkshells')
    for k in pairs(require('modules.ui.social').NATIVE) do socialMenus[k] = true; end
    for k in pairs(require('modules.ui.linkshell').NATIVE) do socialMenus[k] = true; end
    local function onlyCommandMenu(t)
        local n = 0;
        for k in pairs(t or {}) do if socialMenus[k] then n = n - 1; end n = n + 1; end
        for k in pairs(socialMenus) do if not (t or {})[k] then return false; end end
        return n == 4 and t.playermo == true and t.gmtell == true and t.loot == true and t.lootope == true;
    end
    S.native_hud = true;
    local hn = ui.nativeHidden();
    S.native_hud = false;
    eq(onlyCommandMenu(hn), true, "Show the game's own HUD: none hidden");
    S.enabled = false;
    hn = ui.nativeHidden();
    S.enabled = true;
    eq(hn, nil, 'XIHQ off (classic mode): none hidden, the command menu included');
    gamestate.event = function () return true; end
    hn = ui.nativeHidden();
    gamestate.event = function () return false; end
    eq(hn.partywin and hn.buff and hn.targetwi and hn.casttime and hn.compass, true,
        'an event (a cutscene too): XIHQ\'s windows step aside, the game\'s stay hidden');
    -- through talk.hideNative: those menus go to the hider, with the event boxes and the log, all at once
    local talk = require('modules.ui.windows.talk');
    local saved, got = talk.hider, {};
    local names = { 'helpwind', 'titlewin', 'partywin', 'netstat', 'logwindo', 'buff', 'targetwi', 'casttime', 'compass',
        'rem4li2', 'query', 'inline' };
    local open = {};
    for i, n in ipairs(names) do open[i] = { entry = 0x1000 + i, name = n }; end
    talk.hider = { slots = require('lib.nativehide').slots, menus = function () return open; end,
        hide = function (m) got.menus = m; end, arrow = function () end, mute = function () end,
        compass = function (off) got.compass = off; end };
    talk.choice.leftToGame = nil;
    talk.keptHidden = {};
    talk.hideNative(true, true, ui.nativeHidden());
    local hidden = {};
    for _, e in ipairs(got.menus) do hidden[e] = true; end
    local want = { partywin = true, logwindo = true, buff = true, targetwi = true, casttime = true, compass = true,
        rem4li2 = true, query = true, helpwind = true, titlewin = true, netstat = true };
    for i, n in ipairs(names) do
        eq(hidden[0x1000 + i] == true, want[n] == true, n .. (want[n] and ' hidden' or ' drawn'));
    end
    eq(got.compass, true, 'the compass, its clock and grid line (no menu: its own switch)');
    -- XIHQ off: nothing of the HUD hidden any more
    S.enabled = false;
    talk.keptHidden = {};
    talk.hideNative(false, false, ui.nativeHidden());
    eq(#got.menus, 0, 'all back');
    eq(got.compass, false, 'the compass back');
    S.enabled = true;
    talk.hider, talk.keptHidden = saved, {};
    gamestate.event, gamestate.menu = realE, realM;
    for id, on in pairs(was) do if on then wm.open(id); else wm.close(id); end end
end);

test("the game's pieces XIHQ has no window for: macro palettes, item info, connection icon, gaugewin, the top bar", function ()
    local gamestate = require('lib.gamestate');
    local S, wm = ui.S, ui.wm;
    local was = {};
    for _, id in ipairs({ 'minimap', 'party', 'target', 'castbar' }) do was[id] = wm.isOpen(id); wm.open(id); end
    local realE, realM = gamestate.event, gamestate.menu;
    gamestate.event = function () return false; end
    gamestate.menu = function () return ''; end
    local h = ui.nativeHidden();
    for _, n in ipairs({ 'mcr1pall', 'mcr2pall', 'mcr1long', 'mcr2long' }) do
        eq(h[n], true, n .. ': the macro palette goes, the hotbars take its place');
    end
    eq(h.iteminfo, true, 'item info: XIHQ\'s item tooltip instead');
    eq(h.netstat, true, 'the connection icon');
    eq(h.gaugewin, true, 'gaugewin (your enemy while you fight) goes with the target window');
    eq(h.helpwind, true, 'the help line: no game menu up');
    eq(h.titlewin, true, 'the title: no game menu up');
    for _, n in ipairs({ 'inventor', 'equip', 'menuwind', 'prty1', 'comyn', 'mapframe', 'shopmain' }) do
        eq(h[n], nil, n .. ': the game\'s own menus are drawn when opened');
    end
    -- the top bar is the game's while one of its own menus has the focus, as it explains that menu
    for _, f in ipairs({ 'menuwind', 'inventor', 'equip', 'comyn' }) do
        h = ui.nativeHidden(f);
        eq(h.helpwind, nil, f .. ' up: its help line shows'); eq(h.titlewin, nil, f .. ' up: its title shows');
        eq(h.mcr2long, true, f .. ' up: the macro palette still hidden');
    end
    for _, f in ipairs({ '', 'playermo', 'inline', 'chatctrl', 'mcr2long', 'mcr1pall' }) do
        h = ui.nativeHidden(f);
        eq(h.helpwind, true, (f == '' and 'nothing' or f) .. ' up: no help line');
        eq(h.titlewin, true, (f == '' and 'nothing' or f) .. ' up: no title');
    end
    gamestate.menu = function () return 'menuwind'; end
    eq(ui.nativeHidden().helpwind, nil, 'the focus is read from the game when not given');
    gamestate.menu = function () return ''; end
    -- gaugewin follows XIHQ's target bar; the rest have no window to wait on
    wm.close('target');
    h = ui.nativeHidden();
    eq(h.gaugewin, nil, 'target bar hidden: gaugewin back'); eq(h.targetwi, nil, 'with the target window');
    eq(h.mcr2long, true, 'the macro palette still hidden'); eq(h.netstat, true, 'the connection icon too');
    for _, id in ipairs({ 'minimap', 'party', 'castbar' }) do wm.close(id); end
    h = ui.nativeHidden();
    eq(h.iteminfo, true, 'with no XIHQ HUD at all, item info still goes');
    eq(h.helpwind, true, 'and the top bar');
    -- the switch, classic mode and events give them all back
    S.native_hud = true;
    h = ui.nativeHidden();
    local n = 0;
    for k in pairs(h) do if not require('modules.ui.social').NATIVE[k] and not require('modules.ui.linkshell').NATIVE[k] then n = n + 1; end end
    S.native_hud = false;
    eq(n == 4 and h.playermo and h.gmtell and h.loot and h.lootope, true,
        "Show the game's own HUD: all drawn (not the command or server menu, nor the treasure pool)");
    S.enabled = false;
    h = ui.nativeHidden();
    S.enabled = true;
    eq(h, nil, 'classic mode: all drawn');
    gamestate.event = function () return true; end
    h = ui.nativeHidden();
    local talkM = require('modules.ui.windows.talk');
    talkM.choice.leftToGame = true;
    local hLeft = ui.nativeHidden();
    talkM.choice.leftToGame = nil;
    local hBox = ui.nativeHidden('rem4li2');
    gamestate.event = function () return false; end
    eq(h.netstat and h.mcr2long, true, 'an event: still hidden');
    eq(h.iteminfo, true, 'item info too, while XIHQ asks the event (its item by XIHQ\'s choice box)');
    eq(hLeft.iteminfo, nil, 'but with a choice left to the game: the game\'s item info');
    eq(hBox.helpwind and hBox.titlewin, true, 'the event\'s wait box focused: no top bar');
    -- the most the hider may be asked for at once (everything XIHQ hides open together) fits its slots
    for _, id in ipairs({ 'minimap', 'party', 'target', 'castbar' }) do wm.open(id); end
    local talk = require('modules.ui.windows.talk');
    local names = { 'helpwind', 'titlewin', 'partywin', 'netstat', 'buff', 'logwindo', 'gaugewin', 'targetwi',
        'casttime', 'compass', 'compassd', 'compassf', 'mcr1pall', 'mcr2long', 'iteminfo', 'inventor', 'menuwind',
        'playermo' };
    local open = {};
    for i, n in ipairs(names) do open[i] = { entry = 0x2000 + i, name = n }; end
    local saved, got = talk.hider, {};
    talk.hider = { slots = require('lib.nativehide').slots, menus = function () return open; end,
        hide = function (m) got.menus = m; end, arrow = function () end, mute = function () end,
        compass = function (off) got.compass = off; end };
    talk.keptHidden = {};
    talk.hideNative(false, true, ui.nativeHidden());
    local hidden = {};
    for _, e in ipairs(got.menus) do hidden[e] = true; end
    local drawn = { inventor = true, menuwind = true };   -- (the command menu: never drawn, modules/ui/cmdmenu)
    for i, n in ipairs(names) do
        eq(hidden[0x2000 + i] == true, not drawn[n], n .. (drawn[n] and ' drawn' or ' hidden'));
    end
    eq(talk.openNames and talk.openNames.iteminfo, true, 'the open menus are kept for the item tooltip');
    eq(talk.openNames.mcr2long, true, 'by name');
    talk.hider, talk.keptHidden = saved, {};
    gamestate.event, gamestate.menu = realE, realM;
    for id, on in pairs(was) do if on then wm.open(id); else wm.close(id); end end
end);

test("item tooltips: an element's bonus (the game's icon in XI's text, read as Fire+20) drawn with XI's own icon", function ()
    local it = require('modules.ui.windows.itemtip');
    local c = it.bonusCol('Fire+20');
    eq(c[1], '+20', 'the number'); eq(c.element, 0, 'Fire'); eq(c.word, 'Fire');
    eq(it.bonusCol('Lightning-10%').element, 4, 'Lightning, a minus per cent');
    eq(it.bonusCol('STR+5').element, nil, 'not an element'); eq(it.bonusCol('STR+5')[1], 'STR+5');
    RES.items[12501] = { Id = 12501, Name = { 'Test Ring' }, Description = { 'Fire+20 Dark+5 HP+3' }, Type = 5,
        Slots = 0x6000, Jobs = 0x7FFFFE, Level = 1, Races = 0x1FE, StackSize = 1, Flags = 0, ItemLevel = 0 };
    local lines = it.lines(RES.items[12501], {});
    local t = W.tipText(lines);
    eq(t:find('Fire+20  Dark+5  HP+3', 1, true) ~= nil, true, 'as text, the words kept: ' .. t);
    local cols;
    for _, l in ipairs(lines) do if l.rich == 'cols' then cols = l; end end
    eq(cols[1].element, 0); eq(cols[2].element, 7); eq(cols[3].element, nil);
    -- drawn: the two icons (a dot each here: no game file in the tests), ImGui's checks held
    local el = require('modules.ui.elements');
    local drawnEl = {};
    local realDraw = el.draw;
    el.draw = function (dl, x, y, size, e, a) drawnEl[#drawnEl + 1] = e; return realDraw(dl, x, y, size, e, a); end
    local texts = {};
    local dl = { AddImage = function () end, AddCircleFilled = function () end,
        AddText = function (_, _, _, _, t) texts[#texts + 1] = t; end };
    local realText = W.text;
    W.text = function (_, _, _, t) texts[#texts + 1] = t; end
    local cw = W.TIP_ROWS.cols.size(cols);
    W.TIP_ROWS.cols.draw(dl, cols, 0, 0, cw);
    W.text, el.draw = realText, realDraw;
    eq(table.concat(texts, ','), '+20,+5,HP+3', 'the numbers beside the icons');
    eq(#drawnEl >= 2, true, 'two icons drawn'); eq(drawnEl[1], 0); eq(drawnEl[2], 7);
    noErrors();
    RES.items[12501] = nil;
end);

test("item tooltips laid out as XIV's: tags, head, numbers against what you wear, jobs, bonuses, selling", function ()
    local it = require('modules.ui.windows.itemtip');
    local theme = require('modules.ui.theme');
    -- XI's description read: the main numbers, "Name+N" bonuses, and the lines that are something else
    local d = it.parse('DEF:22 HP+12 VIT+3\n"Store TP"+3 Haste+3%\nLatent effect: Attack+10');
    eq(d.def, 22, 'DEF'); eq(#d.bonus, 4, 'four bonuses');
    eq(d.bonus[3], '"Store TP"+3', 'a quoted bonus'); eq(d.bonus[4], 'Haste+3%', 'a per cent');
    eq(d.text[1], 'Latent effect: Attack+10', 'a latent effect stays a line');
    d = it.parse('DMG:28 Delay:240\nAccuracy-5');
    eq(d.dmg, 28, 'DMG'); eq(d.delay, 240, 'Delay'); eq(d.bonus[1], 'Accuracy-5', 'a minus');
    eq(it.statPairs('Enhances "Dual Wield" effect'), nil, 'words are not bonuses');
    -- the game's wrapped lines joined first: a bonus cut in two is one bonus, with its capital
    d = it.parse('DEF:35 MP+15 MND+3 \nResistance to current\navatar\'s element +20 \nAvatar: Enmity-2');
    eq(d.def, 35); eq(d.bonus[3], "Resistance to current avatar's element+20", "Evoker's Doublet");
    eq(d.text[1], 'Avatar: Enmity-2', 'a pet line stays a line');
    d = it.parse('HP+30 Attack+6\nCitizens of Bastok: MP recovered\nwhile healing +7');
    eq(#d.bonus, 2, 'no "while healing+7" bonus'); eq(d.text[1], 'Citizens of Bastok: MP recovered while healing +7');
    -- a head piece, Rare and Ex, that can't be sold or put up
    RES.items[12500] = { Id = 12500, Name = { 'Test Cap' }, Description = { 'DEF:6 HP+5\nVIT+1' }, Type = 5,
        Slots = 0x10, Jobs = bit.bor(bit.lshift(1, 3), bit.lshift(1, 5)), Level = 7, Races = 0x1FE, StackSize = 1,
        Flags = bit.bor(0x8000, 0x4000, 0x1000, 0x0040), ItemLevel = 0 };
    local worn = { name = 'Old Cap', res = { Description = { 'DEF:4' } } };
    local lines, opts = it.lines(RES.items[12500], { compare = worn });
    local t = W.tipText(lines);
    eq(lines[1].rich, 'tags', 'tags first'); eq(lines[1][1], 'UNIQUE   UNTRADABLE', 'Rare and Ex');
    eq(lines[2].rich, 'head', 'then the icon and name'); eq(lines[2].name, 'Test Cap', 'its name');
    eq(t:find('Head  (Total: 0)', 1, true) ~= nil, true, 'what it is and how many: ' .. t);
    eq(t:find('Defense 6(+2)', 1, true) ~= nil, true, 'Defense, better than what you wear');
    local jobs, lv, stats;
    for _, l in ipairs(lines) do
        if l[1] == 'WHM RDM' then jobs = l; end
        if l[1] == 'Lv. 7' then lv = l; end
        if l.rich == 'stats' then stats = l; end
    end
    eq(stats[1][4], theme.C.good, 'the difference in green');
    eq(jobs and jobs[2], theme.C.good, 'your job (WHM) can use it: green');
    eq(lv and lv[2], theme.C.good, 'your level is enough: green');
    eq(t:find('Bonuses', 1, true) ~= nil and t:find('HP+5  VIT+1', 1, true) ~= nil, true, 'its bonuses');
    eq(t:find('Unsellable  Market Prohibited', 1, true) ~= nil, true, 'not for sale anywhere');
    eq(opts.width, it.WIDTH, 'XIV\'s width'); eq(opts.foot[1][1], 'Alt Key', 'the Alt hint under it');
    -- worse than what you wear: red; worn itself, or nothing to compare: no difference
    lines = it.lines(RES.items[12500], { compare = { name = 'Better Cap', res = { Description = { 'DEF:9' } } } });
    eq(W.tipText(lines):find('Defense 6(-3)', 1, true) ~= nil, true, 'worse: minus');
    lines = it.lines(RES.items[12500], { compare = worn, worn = true });
    eq(W.tipText(lines):find('Defense 6\n', 1, true) ~= nil or W.tipText(lines):find('Defense 6$') ~= nil
        or W.tipText(lines):find('(+', 1, true) == nil, true, 'worn: no difference');
    -- a job that can't use it: the job list white
    RES.items[12500].Jobs = bit.lshift(1, 1);
    for _, l in ipairs((it.lines(RES.items[12500], { compare = false }))) do
        if l[1] == 'WAR' then eq(l[2], theme.C.text, 'not your job: white'); end
        if l[1] == 'Lv. 7' then eq(l[2], theme.C.text, 'not usable: the level white too'); end
    end
    -- a weapon: Damage and Delay, lower delay better
    local knifeSkill = RES.items[16465].Skill;
    RES.items[16465].Skill = 2;
    lines = it.lines(RES.items[16465], { compare = { name = 'Slow Knife', res = { Description = { 'DMG:2 Delay:200' } } } });
    t = W.tipText(lines);
    eq(t:find('Damage 3(+1)', 1, true) ~= nil and t:find('Delay 183(-17)', 1, true) ~= nil, true, 'weapon numbers: ' .. t);
    for _, l in ipairs(lines) do if l.rich == 'stats' then eq(l[2][4], theme.C.good, 'quicker: green'); end end
    eq(t:find('Dagger', 1, true) ~= nil, true, 'a weapon is its skill');
    eq(t:find('All Jobs', 1, true) ~= nil, true, 'every job');
    RES.items[16465].Skill = knifeSkill;
    -- not gear: its description under a rule; a stack's count; a known sell price
    it.sellPrice[4112] = 12;
    RES.items[4112].Id = 4112;
    lines = it.lines(RES.items[4112], { count = 3 });
    t = W.tipText(lines);
    eq(t:find('Usable Item', 1, true) ~= nil, true, 'what it is: ' .. t);
    eq(t:find('---\nRestores 50 HP.', 1, true) ~= nil, true, 'the description under a rule');
    eq(t:find('Sells for 12 gil', 1, true) ~= nil, true, 'the price a shop said');
    it.sellPrice[4112] = nil;
    RES.items[4112].Id = nil;
    -- laid out at least XIV's width, every row with a size
    local rows, w = W.tipLayout(lines, opts);
    eq(w >= it.WIDTH * require('modules.ui.theme').s, true, 'at least its width');
    for _, r in ipairs(rows) do eq(r.h ~= nil, true, 'each row measured'); end
    -- drawn with every kind of row (stand-in ImGui): no errors
    W.tip(it.lines(RES.items[12500], { compare = worn }));
    W.drawTip();
    eq(W.tipLines, nil, 'drawn and cleared');
    -- Alt held: hidden
    local imgui = require('imgui');
    local realIO = imgui.GetIO;
    imgui.GetIO = function () local io = realIO(); io.KeyAlt = true; return io; end
    it.tip(RES.items[4112]);
    eq(W.tipLines, nil, 'Alt: no item details');
    eq(it.hover(4112), false, 'Alt: none in chat either');
    imgui.GetIO = realIO;
    -- the chat log's hook: an item id, drawn at once
    eq(it.hover(4112), true, 'an item hovered in chat');
    eq(W.tipLines, nil, 'drawn there and then');
    eq(it.hover(0), false, 'no item');
    eq(it.hover(99999), false, 'an unknown item');
    RES.items[12500] = nil;
end);

test("action tooltips laid out as XIV's: kind, range, cast / recast / cost, description, acquired, affinity", function ()
    local tip = require('modules.ui.windows.actiontip');
    local theme = require('modules.ui.theme');
    local rm = AshitaCore:GetResourceManager();
    rm.GetSpellRange = function () return 20.4; end
    local realSpell = rm.GetSpellById;
    rm.GetSpellById = function (self, id)
        local sp = realSpell(self, id);
        if sp then sp.AreaRange = id == 1 and 10 or 0; sp.LevelRequired = { [4] = 1, [6] = 3 }; end
        return sp;
    end
    local cure = game.resolve({ kind = 'ma', id = 1, name = 'Cure' });
    local lines, opts = tip.lines(cure, 'Click: use');
    local t = W.tipText(lines);
    eq(lines[1].rich, 'head', 'the icon, name and kind first');
    eq(lines[1].sub, 'White Magic', 'its kind'); eq(lines[1].glyph, cure, 'the action\'s own icon');
    eq(lines[1].right, 'Range 20.4y   Radius 10y', 'range and radius');
    eq(t:find('Cast 2.00s  Recast 5.00s  MP Cost 8', 1, true) ~= nil, true, 'the numbers: ' .. t);
    eq(t:find('Restores HP.', 1, true) ~= nil, true, 'the description');
    local acq;
    for _, l in ipairs(lines) do if l.rich == 'kv' and l[1] == 'Acquired' then acq = l; end end
    eq(acq and acq.spans and (acq.spans[1][1] .. acq.spans[2][1]), 'WHM  Lv. 1', 'the job and level it comes at');
    eq(acq.spans[2][2], theme.C.good, 'your main job, at its level: green');
    eq(t:find('Affinity  WHM RDM', 1, true) ~= nil, true, 'the jobs that learn it');
    eq(opts.width, tip.WIDTH, 'XIV\'s width');
    -- no range from Ashita: none shown
    rm.GetSpellRange = nil;
    eq(tip.lines(cure)[1].right, 'Radius 10y', 'only what is known');
    -- a weapon skill: its TP cost
    t = W.tipText((tip.lines({ kind = 'ws', id = 1, name = 'Fast Blade', desc = 'Two hits.' })));
    eq(t:find('Weapon Skill', 1, true) ~= nil and t:find('TP Cost 1000', 1, true) ~= nil, true, 'a weapon skill: ' .. t);
    -- drawn (stand-in ImGui): no errors
    W.tip(tip.lines(cure, 'Click: use'));
    W.drawTip();
    eq(W.tipLines, nil, 'drawn');
    rm.GetSpellById = realSpell;
end);

test("action tooltips: skillchain properties in their elements' colours, green labels, actions orange, statuses yellow, a recast's bar filling", function ()
    local tip = require('modules.ui.windows.actiontip');
    local tt = require('modules.ui.tiptext');
    local sc = require('modules.ui.skillchain');
    local theme = require('modules.ui.theme');
    local realLoad, realWs, realRecast, realInfo = tt.load, sc.ws, game.recast, tip.info;
    local ok, err = pcall(function ()
        tt.forget();
        tt.load = function ()
            return { names = { poison = 'status', ['attack boost'] = 'status', ['fire ii'] = 'action', trueflight = 'action' }, most = 2 };
        end
        local function colourOf(row, text)
            for _, sp in ipairs(row) do if sp[1]:find(text, 1, true) then return sp[2]; end end
        end
        local function rowWith(lines, text)
            for _, l in ipairs(lines) do
                if l.rich == 'spans' then
                    local t = {};
                    for _, sp in ipairs(l) do t[#t + 1] = sp[1]; end
                    if table.concat(t):find(text, 1, true) then return l; end
                end
            end
        end
        -- a weapon skill: the description's own "Skillchain attributes" clause out, the data's properties in a row
        sc.ws = { [217] = { 'Fragmentation', 'Scission' } };
        local desc = 'Deals light elemental damage. Damage varies with TP. Gastraphetes: Aftermath effect varies with TP. Skillchain attributes: Fragmentation, Scission';
        local lines = tip.lines({ kind = 'ws', id = 217, name = 'Trueflight', desc = desc }, 'Drag: onto a hotbar');
        local text = W.tipText(lines);
        eq(text:find('Skillchain attributes', 1, true), nil, 'the clause is out of the description: ' .. text);
        local para = rowWith(lines, 'Deals light elemental damage. Damage varies with TP.');
        eq(para ~= nil, true, 'the paragraph: ' .. text);
        eq(colourOf(para, 'light'), W.ELEMENT[6], 'an element word in its colour');
        local label = rowWith(lines, 'Gastraphetes: ');
        eq(label[1][1], 'Gastraphetes: ', 'a labelled line'); eq(label[1][2], tt.LABEL, 'its label green');
        local chain = rowWith(lines, 'Skillchain: ');
        eq(chain ~= nil, true, 'the skillchain row: ' .. text);
        local t = {};
        for _, sp in ipairs(chain) do t[#t + 1] = sp[1]; end
        eq(table.concat(t), 'Skillchain: Fragmentation (Wind, Lightning)  Scission', 'each property, a level 2 one with its elements');
        eq(chain[1][2], tt.LABEL, '"Skillchain" green');
        eq(colourOf(chain, 'Wind'), W.ELEMENT[2]); eq(colourOf(chain, 'Lightning'), W.ELEMENT[4]);
        eq(colourOf(chain, 'Scission'), W.ELEMENT[3], 'a level 1 one in its element');
        -- every property: its elements as XI has them
        local all = tt.scRow({ 'Liquefaction', 'Impaction', 'Detonation', 'Reverberation', 'Induration', 'Compression',
            'Transfixion', 'Light', 'Darkness', 'Fusion', 'Gravitation', 'Distortion' });
        eq(colourOf(all, 'Liquefaction'), W.ELEMENT[0]); eq(colourOf(all, 'Impaction'), W.ELEMENT[4]);
        eq(colourOf(all, 'Detonation'), W.ELEMENT[2]); eq(colourOf(all, 'Reverberation'), W.ELEMENT[5]);
        eq(colourOf(all, 'Induration'), W.ELEMENT[1]); eq(colourOf(all, 'Compression'), W.ELEMENT[7]);
        eq(colourOf(all, 'Transfixion'), W.ELEMENT[6]); eq(colourOf(all, 'Light'), W.ELEMENT[6]);
        eq(colourOf(all, 'Darkness'), W.ELEMENT[7]);
        t = {};
        for _, sp in ipairs(all) do t[#t + 1] = sp[1]; end
        t = table.concat(t);
        eq(t:find('Fusion (Fire, Light)', 1, true) ~= nil and t:find('Gravitation (Earth, Dark)', 1, true) ~= nil
            and t:find('Distortion (Water, Ice)', 1, true) ~= nil, true, t);
        -- not from data: as the description names them
        sc.ws = {};
        lines = tip.lines({ kind = 'ws', id = 999, name = 'X', desc = 'Two hits. Skillchain attributes: Light and Fusion.' });
        eq(rowWith(lines, 'Skillchain: Light  Fusion (Fire, Light)') ~= nil, true, W.tipText(lines));
        -- actions orange, statuses yellow, labels green, the action's own name plain
        local row = tt.line('Additional effect: Poison and Attack Boost. Casts Fire II. Trueflight.');
        eq(row[1][1], 'Additional effect: '); eq(row[1][2], tt.LABEL);
        eq(colourOf(row, 'Poison'), tt.STATUS); eq(colourOf(row, 'Attack Boost'), tt.STATUS, 'a name of two words');
        eq(colourOf(row, 'Fire II'), tt.ACTION);
        local rows = tt.rows('Uses Trueflight.', 'Trueflight');
        eq(colourOf(rows[1], 'Trueflight'), theme.C.text, 'its own name not coloured');
        -- an item's description lines: the same
        local it = require('modules.ui.windows.itemtip');
        eq(it.textRow('Additional effect: Poison')[1][2], tt.LABEL, 'an item\'s label green');
        -- a job ability: Cast, its recast from the data (its bar filling while it runs), the job and level it comes at
        tip.info = { [0x200 + 35] = { 15, 300 } };
        game.recast = function () return 75; end
        lines = tip.lines({ kind = 'ja', id = 35, name = 'Berserk', job = 1, desc = 'Enhances attack but impairs defense.' });
        text = W.tipText(lines);
        eq(text:find('Cast Instant  Recast 5:00', 1, true) ~= nil, true, 'cast and recast: ' .. text);
        local stats;
        for _, l in ipairs(lines) do if l.rich == 'stats' then stats = l; end end
        eq(stats[2].fill, 0.75, 'a quarter left: the bar three quarters full');
        eq(text:find('Acquired  WAR  Lv. 15', 1, true) ~= nil, true, 'job and level: ' .. text);
        eq(text:find('Affinity  WAR', 1, true) ~= nil, true);
        -- wrapped to the width; drawn with nothing left open
        local long = tt.line(('Additional effect: Poison. '):rep(12));
        local wrapped = W.wrapSpans(long, 200, 14);
        eq(#wrapped > 1, true, 'wrapped: ' .. #wrapped);
        eq(wrapped[1][1][1], 'Additional effect: ', 'the label stays at the start');
        W.tip(lines);
        W.drawTip();
        W.tip({ long });
        W.drawTip();
        noErrors();
    end);
    tt.load, sc.ws, game.recast, tip.info = realLoad, realWs, realRecast, realInfo;
    tt.forget();
    if not ok then error(err, 0); end
end);

test("item info: XIV's tooltip for the item a game menu is on, only while its item info would show", function ()
    local gamestate = require('lib.gamestate');
    local talk = require('modules.ui.windows.talk');
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    local S = ui.S;
    local realE, realM, realSel, realOpen = gamestate.event, gamestate.menu, inv.GetSelectedItemId, talk.openNames;
    gamestate.event = function () return false; end
    gamestate.menu = function () return 'inventor'; end
    local realFront = ui.gameInFront;
    ui.gameInFront = function () return true; end
    local sel = 16465;
    inv.GetSelectedItemId = function () return sel; end
    W.tipLines = nil;
    talk.openNames = { inventor = true, iteminfo = true };
    eq(ui.itemInfo(), 16465, 'shown for the item the game\'s cursor is on');
    local text = W.tipText(W.tipLines);
    eq(text:find('Bronze Knife', 1, true) ~= nil, true, 'its name: ' .. text);
    eq(text:find('Damage 3', 1, true) ~= nil and text:find('Delay 183', 1, true) ~= nil, true, 'its numbers: ' .. text);
    eq(text:find('Lv. 1', 1, true) ~= nil, true, 'its level');
    W.tipLines = nil;
    sel = 0;
    eq(ui.itemInfo(), nil, 'no item under the game\'s cursor: nothing');
    sel = 4112;
    talk.openNames = { inventor = true };
    eq(ui.itemInfo(), nil, 'the game\'s item info not open: nothing');
    talk.openNames = nil;
    eq(ui.itemInfo(), nil, 'the menus not looked at: nothing');
    talk.openNames = { inventor = true, iteminfo = true };
    S.native_hud = true;
    eq(ui.itemInfo(), nil, "Show the game's own HUD: the game's item info is drawn, no tooltip");
    S.native_hud = false;
    S.enabled = false;
    eq(ui.itemInfo(), nil, 'classic mode: the game\'s');
    S.enabled = true;
    eq(ui.itemInfo(), 4112, 'back on: the tooltip');
    eq(W.tipLines ~= nil, true, 'set for this frame');
    W.tipLines = nil;
    -- an item info left open with no game menu in front, or the game in the background: nothing by the mouse
    gamestate.menu = function () return ''; end
    eq(ui.itemInfo(), nil, 'no game menu in front: nothing');
    gamestate.menu = function () return 'inventor'; end
    ui.gameInFront = function () return false; end
    eq(ui.itemInfo(), nil, 'the game in the background: nothing');
    ui.gameInFront = function () return true; end
    eq(ui.itemInfo(), 4112, 'in front again: the tooltip');
    W.tipLines = nil;
    -- the live game's auction menu under XIHQ's Auction House (modules/ui/ahgame): its list's item stays off the mouse
    local ahg = require('modules.ui.ahgame');
    gamestate.menu = function () return 'auclist'; end
    ahg.active, ahg.left, ahg.closing = true, false, nil;
    eq(ui.itemInfo(), nil, "the auction menu under XIHQ's window: nothing by the mouse");
    eq(W.tipLines, nil, 'no tooltip asked for');
    ahg.left = true;
    eq(ui.itemInfo(), 4112, 'given back to the game: the tooltip, as for its other menus');
    ahg.active, ahg.left = false, false;
    W.tipLines = nil;
    -- Esc on the hidden auction menu: XIHQ's (its window on top closes, else the game's menu), never the game's
    local realEscape, realClose = ui.escape, ahg.close;
    local closed = 0;
    ahg.close = function () closed = closed + 1; end
    ahg.active, ahg.left, ahg.closing = true, false, nil;
    ui.escape = function () return false; end
    eq(ui.ahEscape('menu "auchisto"'), 'closed the auction menu under XIHQ'); eq(closed, 1);
    local mine, why = ui.escPress('menu "auclist"', false);
    eq(mine, true, "escPress: XIHQ's: " .. tostring(why)); eq(closed, 2);
    ui.escape = function () return true; end
    eq(ui.ahEscape('menu "iteminfo"'), 'closed a XIHQ window (the auction menu under it)'); eq(closed, 2);
    eq(ui.ahEscape('menu "inventor"'), nil, "another game menu: the game's");
    eq(ui.ahEscape('its chat line'), nil);
    ahg.left = true;
    eq(ui.ahEscape('menu "auchisto"'), nil, "given back to the game: its Esc");
    ahg.active, ahg.left = false, false;
    ui.escape, ahg.close = realEscape, realClose;
    ui.gameInFront = realFront;
    gamestate.event, gamestate.menu, inv.GetSelectedItemId, talk.openNames = realE, realM, realSel, realOpen;
end);

test('nativehide: hooks the menu draw and the arrow on a copy of their code, and puts them back', function ()
    local ffi = require('ffi');
    local hide = require('lib.nativehide');
    local function bytesOf(sig)
        return (sig:gsub('%?%?', '00'):gsub('%x%x', function (h) return string.char(tonumber(h, 16)); end));
    end
    local draw = bytesOf(hide.SIG_DRAW);
    draw = draw:sub(1, hide.DRAW_HOOK + 1) .. string.char(0x84, 0x93, 0x12, 0x05) .. draw:sub(hide.DRAW_HOOK + 6);
    draw = draw .. string.char(0xCE, 0x06, 0, 0) .. string.rep('\144', 32);
    local arrow = bytesOf(hide.SIG_ARROW);
    local compass = bytesOf(hide.SIG_COMPASS);
    -- the game is 32-bit and XIHQ keeps addresses in 32 bits; the tests may run 64-bit, so the fake code
    -- and stub go below 4 GB
    local function low(a) return ffi.C.VirtualAlloc(ffi.cast('void*', a), 4096, 0x3000, 0x40); end
    local code, stubMem = low(0x2F000000), low(0x2F010000);
    if code == nil or stubMem == nil then print('  (skipped: no memory below 4 GB)'); return; end
    code = ffi.cast('uint8_t*', code);
    ffi.copy(code, draw);
    ffi.copy(code + 128, arrow);
    ffi.copy(code + 256, compass);
    local at = tonumber(ffi.cast('uint32_t', code));
    local stubs = {};
    local saved = { hide.find, hide.alloc, hide.free };
    hide.find = function (sig)
        return sig == hide.SIG_DRAW and at or sig == hide.SIG_COMPASS and at + 256 or at + 128;
    end
    hide.alloc = function () stubs[#stubs + 1] = stubMem; return stubMem; end
    hide.free = function () stubs.freed = true; end
    hide.restore();   -- forget earlier tests' lookups (they found nothing)
    hide.hide({});
    eq(hide.ready, nil, 'nothing to hide: not hooked');
    hide.hide({ 0x1234 });
    eq(code[hide.DRAW_HOOK], 0xE8, 'the menu draw calls the stub');
    local stub = tonumber(ffi.cast('uint32_t', stubs[1]));
    local rel = bit.tobit(code[hide.DRAW_HOOK + 1] + code[hide.DRAW_HOOK + 2] * 256 +
        code[hide.DRAW_HOOK + 3] * 65536 + code[hide.DRAW_HOOK + 4] * 16777216);
    eq(at + hide.DRAW_HOOK + 5 + rel, stub + 12 + 4 * hide.slots, 'at its code');
    eq(hide.draw.list[0], 0x1234, 'listed');
    hide.arrow(true);
    eq(code[128 + hide.ARROW_JE], 0xEB, 'no arrow');
    eq(code[256 + hide.COMPASS_JE], 0x74, 'the compass\'s je: the one before its draw');
    eq(code[256 + hide.COMPASS_JE + 1], 0x0B, '(to its ret)');
    hide.compass(true);
    eq(code[256 + hide.COMPASS_JE], 0xEB, 'no compass');
    hide.compass(false);
    eq(code[256 + hide.COMPASS_JE], 0x74, 'compass back');
    hide.compass(true);
    hide.restore();
    eq(code[128 + hide.ARROW_JE], 0x74, 'arrow back');
    eq(code[256 + hide.COMPASS_JE], 0x74, 'compass back on unload');
    eq(ffi.string(code, #draw), draw, 'menu draw back as it was');
    eq(stubs.freed, true, 'stub freed');
    hide.find, hide.alloc, hide.free = unpack(saved);
    ffi.C.VirtualFree(code, 0, 0x8000);
    ffi.C.VirtualFree(stubMem, 0, 0x8000);
end);

test('talk: the game draws no arrow, text box or choice menu while XIHQ shows them', function ()
    local talk = require('modules.ui.windows.talk');
    local saved = talk.hider;
    local ev0 = talk.inEvent;
    local got = {};
    local open = {};
    talk.hider = { slots = 4, menus = function () return open; end,
        hide = function (m) got.menus = m; end, arrow = function (off) got.arrow = off; end,
        mute = function (q, listed) got.quiet, got.listed = q, listed; end,
        compass = function (off) got.compass = off; end };
    open = { { entry = 0x100, name = 'inline' }, { entry = 0xABC, name = 'query' }, { entry = 0xDEF, name = 'rem4li2' },
        { entry = 0x200, name = 'logwindo' } };
    talk.choice.leftToGame = nil;
    local hidesLog = talk.chatHidesLog;
    talk.chatHidesLog = function () return false; end
    talk.hideNative(true);
    eq(table.concat(got.menus, ','), tostring(0xABC) .. ',' .. tostring(0xDEF), 'choice and wait box hidden, chat line not');
    eq(got.listed[0x200], true, 'the log listed');
    talk.hideNative(true, true);
    eq(got.menus[3], 0x200, 'the game log hidden too while XIHQ chat has its place');
    talk.hideNative(false, true);
    eq(table.concat(got.menus, ','), tostring(0xABC) .. ',' .. tostring(0xDEF) .. ',' .. tostring(0x200),
        'after the event: still hidden while they close (no closing animation in the corner)');
    local all = open;
    open = { { entry = 0x100, name = 'inline' }, { entry = 0x200, name = 'logwindo' } };
    talk.hideNative(false, true);
    eq(table.concat(got.menus, ','), tostring(0x200), 'and once closed, only the log');
    open = all;
    eq(got.arrow, false, 'arrow back after the event');
    talk.chatHidesLog = function () return true; end
    talk.inEvent = function () return false; end
    local en = talk.enabled;
    talk.enabled = function () return true; end
    talk.tick();
    eq(table.concat(got.menus, ','), tostring(0x200), 'tick: log hidden outside events');
    talk.inEvent = function () return true; end
    talk.tick();
    eq((','.. table.concat(got.menus, ',') .. ','):find(',' .. 0x200 .. ',') ~= nil, true, 'tick: the log hidden in events too (no line is left to the game log)');
    -- XIHQ turned off (classic mode) mid-menu: the game's choice and text box show again at once
    talk.chatHidesLog = function () return false; end
    talk.tick();
    eq(table.concat(got.menus, ','), tostring(0xABC) .. ',' .. tostring(0xDEF), '(XIHQ on: hidden)');
    talk.enabled = function () return false; end
    talk.tick();
    eq(#got.menus, 0, 'XIHQ off mid-event: the game\'s menus drawn again');
    eq(got.arrow, false, 'and its arrow');
    talk.enabled = function () return true; end
    talk.tick();
    eq(#got.menus, 2, 'back on: hidden again');
    talk.keptHidden = {};
    talk.inEvent, talk.enabled = ev0, en;
    talk.chatHidesLog = hidesLog;
    talk.hideNative(true);
    eq(got.quiet[1], 0xABC, 'the choice is kept quiet');
    eq(got.listed[0x100], true, 'every open menu listed');
    eq(got.arrow, true, 'arrow hidden');
    eq(talk.gameAsking, false, 'XIHQ asks the choice: the game asks nothing (the chat stays)');
    talk.choice.leftToGame = true;
    talk.hideNative(true);
    eq(#got.menus, 1, 'a choice XIHQ could not read is the game\'s');
    eq(talk.gameAsking, true, 'the game asks it itself: the chat steps aside');
    eq(#got.quiet, 0, 'with its sounds');
    talk.choice.leftToGame = nil;
    open = { { entry = 0x100, name = 'inline' }, { entry = 0x200, name = 'logwindo' } };
    talk.hideNative(false);
    eq(#got.menus, 0, 'out of the event and closed: all back');
    eq(talk.gameAsking, false, 'closed: the chat back');
    eq(got.arrow, false, 'arrow back');
    -- a home point's "Teleport where?" for a zone: the game opens its map beside the choice
    open = { { entry = 0x300, name = 'query' }, { entry = 0x301, name = 'mapframe' } };
    talk.keptHidden = {};
    talk.hideNative(true);
    eq(table.concat(got.menus, ','), tostring(0x300) .. ',' .. tostring(0x301), 'XIHQ asks: the game\'s map not drawn');
    talk.choice.leftToGame = true;
    talk.hideNative(true);
    eq(#got.menus, 0, 'the choice left to the game: its map shows with it');
    talk.choice.leftToGame = nil;
    talk.keptHidden = {};
    open = { { entry = 0x301, name = 'mapframe' } };
    talk.hideNative(false);
    eq(#got.menus, 0, 'out of events: the map you open is the game\'s');
    -- the top bar (title, help line) of the choice XIHQ asks: not drawn
    local gq = talk.choice.q;
    talk.choice.q = { question = 'Teleport where?', list = { { 'Nowhere.', 0 } }, cursor = 1 };
    local h = ui.nativeHidden('query');
    eq(h.helpwind and h.titlewin, true, 'XIHQ asks the choice: no game top bar');
    talk.choice.leftToGame = true;
    h = ui.nativeHidden('query');
    eq(h.helpwind, nil, 'left to the game: its top bar shows');
    talk.choice.leftToGame, talk.choice.q = nil, gq;
    talk.hider = saved;
end);

test('nativehide: reads the open menus from the game list', function ()
    local hide = require('lib.nativehide');
    local mem = {};
    local strings = {};
    local saved = { hide.find, hide.read32, hide.read8, hide.readString, hide.mgr };
    hide.mgr = nil;
    hide.find = function (sig) return sig == hide.SIG_MENUS and 0x500 or 0; end
    hide.read32 = function (a) return mem[a] or 0; end
    hide.read8 = function (a) return mem[a] or 0; end
    hide.readString = function (a) return strings[a] or ''; end
    mem[0x503] = 0x9000;                                  -- the manager
    mem[0x9000] = 0x1000;                                 -- first node
    mem[0x1000], mem[0x1010] = 0x1100, 0x2000;            -- -> next, menu
    mem[0x1100], mem[0x1110], mem[0x1114] = 0x1200, 0x2100, 1;   -- dropped
    mem[0x1200], mem[0x1210] = 0, 0x2200;
    mem[0x2004], mem[0x2204] = 0x3000, 0x3200;
    strings[0x3046] = 'menu    query   ';
    strings[0x3246] = 'menu    rem4li2 \0\0';
    local m = hide.menus();
    eq(#m, 2, 'the dropped one left out');
    eq(m[1].name, 'query', 'name');
    eq(m[1].entry, 0x2000, 'entry');
    eq(m[2].name, 'rem4li2', 'second name');
    hide.find, hide.read32, hide.read8, hide.readString, hide.mgr = unpack(saved);
end);

test('nativehide: the choice menu is quiet while hidden, and its sounds come back', function ()
    local ffi = require('ffi');
    local hide = require('lib.nativehide');
    local function bytesOf(sig)
        return (sig:gsub('%?%?', '00'):gsub('%x%x', function (h) return string.char(tonumber(h, 16)); end));
    end
    local code = ffi.C.VirtualAlloc(ffi.cast('void*', 0x2F020000), 4096, 0x3000, 0x40);
    if code == nil then print('  (skipped: no memory below 4 GB)'); return; end
    code = ffi.cast('uint8_t*', code);
    ffi.copy(code, bytesOf(hide.SIG_KEYS));
    for _, off in ipairs(hide.KEY_SOUNDS) do code[off] = 0xE8; end
    local at = tonumber(ffi.cast('uint32_t', code));
    local flags = {};
    local saved = { hide.find, hide.read8, hide.write8 };
    hide.restore();
    hide.find = function (sig) return sig == hide.SIG_KEYS and at or 0; end
    hide.read8 = function (a) return flags[a] or 1; end
    hide.write8 = function (a, v) flags[a] = v; end
    hide.mute({ 0x4000 }, { [0x4000] = true });
    for _, off in ipairs(hide.KEY_SOUNDS) do eq(code[off], 0x3D, 'sound call off'); end
    eq(flags[0x4085], 0, 'the menu\'s own cursor sound off');
    hide.mute({}, { [0x4000] = true });
    for _, off in ipairs(hide.KEY_SOUNDS) do eq(code[off], 0xE8, 'sound call back'); end
    eq(flags[0x4085], 1, 'switch back while the menu is open');
    hide.mute({ 0x4000 }, { [0x4000] = true });
    hide.mute({}, {});
    eq(flags[0x4085], 0, 'a menu gone is not written to');
    hide.restore();
    hide.find, hide.read8, hide.write8 = unpack(saved);
    ffi.C.VirtualFree(code, 0, 0x8000);
end);

test('maps: reads the game table, places points and names grid squares as the game does', function ()
    local maps = require('lib.maps');
    local saved = { maps.find, maps.read8, maps.read16, maps.read32, maps.rowsRead };
    local mem = {};
    local function put(at, bytes) for i, b in ipairs(bytes) do mem[at + i - 1] = b; end end
    -- West Ronfaure's row as it is in the game, then Rolanberry's second map, then the end
    put(0x1000, { 0x64, 0x00, 0x00, 0x01, 0x00, 0x01, 0x01, 0x00, 0x01, 0x00, 0xC8, 0xFE, 0x08, 0xFF });
    put(0x100E, { 0x6E, 0x00, 0x01, 0x01, 0x01, 0xFE, 0x01, 0x00, 0x05, 0x00, 0x00, 0xFF, 0x00, 0xFF });
    put(0x101C, { 0, 0, 0, 0, 0, 0 });
    maps.rowsRead = nil;
    maps.find = function (sig) return sig == maps.SIG_TABLE and 0x500 or 0; end
    maps.read8 = function (a) return mem[a] or 0; end
    maps.read16 = function (a) return (mem[a] or 0) + (mem[a + 1] or 0) * 256; end
    maps.read32 = function (a) if a == 0x500 + maps.TABLE_AT then return 0x1000; end return 0; end
    eq(#maps.rows(), 2, 'two rows, ended by scale 0');
    local r = maps.row(100, 0);
    eq(r.offX, -312, 'offset x');
    eq(r.offY, -248, 'offset y');
    eq(maps.fileId(r), 5313, 'its picture: 5312 + 1');
    local r2 = maps.row(110, 1);
    eq(r2.scale, -2, 'scale is signed');
    eq(maps.fileId(r2), 0xD02F + 5, 'kind 1 pictures');
    eq(maps.fileId({ kind = 3, image = 1 }), 5522, 'no map');
    eq(r.group, 1, 'the Map menu group');
    local x, y = maps.toMap(r, 0, 0);
    eq(x, 312, 'x');
    eq(y, 248, 'y');
    x, y = maps.toMap(r, 100, 100);   -- 100 yalms east and north: 20 pixels right and up
    eq(x, 332, 'east is right');
    eq(y, 228, 'north is up');
    x, y = maps.toWorld(r, 332, 228);
    eq(x .. ',' .. y, '100,100', 'and back');
    -- Fort Ghelsba (scale 2, offsets -240, -256): the ravine south of the camp, from the server's navmesh
    -- (floor at x -15, y 55), is drawn between walls at 234 and 236 on row 234 of the picture
    local gh = { scale = 2, offX = -240, offY = -256 };
    x, y = maps.toMap(gh, -15, 55);
    eq(x .. ',' .. y, '234,234', 'Fort Ghelsba: the ravine');
    x, y = maps.toMap(gh, -172.091, 16.925);   -- the zone line to Ghelsba Outpost (server zone data)
    eq(('%.2f,%.2f'):format(x, y), '171.16,249.23', 'Fort Ghelsba: the way out west');
    eq(maps.grid(312.5, 247.5), 'J-8', 'grid square');
    eq(maps.grid(16, 16), 'A-1', 'first square');
    maps.find, maps.read8, maps.read16, maps.read32, maps.rowsRead = unpack(saved);
end);

test('maps: turns the game picture files into textures (colours, rows, DXT)', function ()
    local ffi = require('ffi');
    local maps = require('lib.maps');
    local function le(v, n)
        local t = {};
        for i = 1, n do t[i] = string.char(v % 256); v = math.floor(v / 256); end
        return table.concat(t);
    end
    local function dat(flag, w, h, body)
        local img = string.char(flag) .. ('menumap m_test00'):sub(1, 16) .. le(40, 4) .. le(w, 4) .. le(h, 4) ..
            le(1, 2) .. le(8, 2) .. string.rep('\0', 24) .. body;
        local size = 16 + #img;
        size = math.ceil(size / 16) * 16;
        img = img .. string.rep('\0', size - 16 - #img);
        local v = 0x20 + (size / 16) * 128;
        return 'm_10' .. le(v, 4) .. string.rep('\0', 8) .. img;
    end
    -- 4x2, as the game's 256-colour pictures are: a u32 (10) after the bitmap header, then the palette
    -- (B, G, R, A): 1 = red-ish (B 0x10, G 0x20, R 0xF0, A 0x80), 2 = blue; then the pixels, bottom row first
    local pal = string.rep('\0', 4) .. string.char(0x10, 0x20, 0xF0, 0x80, 0xF0, 0x20, 0x10, 0x80) .. string.rep('\0', 1012);
    local pixels = string.char(2, 2, 2, 2) .. string.char(1, 1, 1, 1);   -- bottom: blue, top: red
    local d = dat(0xB1, 4, 2, le(10, 4) .. pal .. pixels);
    local out, size, w = maps.toDds(d);
    eq(w, 4, 'width');
    eq(size, 128 + 4 * 2 * 4, 'header and 32-bit pixels');
    local p = ffi.cast('const uint8_t*', out);
    eq(ffi.string(p, 4), 'DDS ', 'a DDS file');
    eq(p[128] .. ',' .. p[129] .. ',' .. p[130] .. ',' .. p[131], '16,32,240,255', 'top row first, as B G R A');
    eq(p[128 + 16 + 2], 16, 'bottom row last (blue has R 0x10)');
    -- halved when too big
    local max = maps.MAX_TEXTURE;
    maps.MAX_TEXTURE = 2;
    local _, size2, w2 = maps.toDds(d);
    eq(w2, 2, 'halved');
    eq(size2, 128 + 2 * 1 * 4, 'a quarter of the pixels');
    maps.MAX_TEXTURE = max;
    -- DXT3: blocks as they are
    local blocks = string.rep('\170', 16);
    local dx = dat(0xA1, 4, 4, '3TXD' .. le(16, 4) .. le(0, 4) .. blocks);
    local dds, n = maps.toDds(dx);
    eq(n, 128 + 16, 'header and blocks');
    eq(dds:sub(85, 88), 'DXT3', 'fourcc');
    eq(dds:sub(129), blocks, 'blocks');
end);

test('maps: a real map file from the game decodes (when the game is here)', function ()
    local maps = require('lib.maps');
    local path = 'D:/XIForeverOffline/Game/SquareEnix/FINAL FANTASY XI/ROM/17/24.DAT';
    local d = maps.readFile(path);
    if not d then print('  (skipped: no game files)'); return; end
    local ffi = require('ffi');
    local out, size, w = maps.toDds(d);
    eq(w, 512, 'West Ronfaure is 512 wide');
    eq(size, 128 + 512 * 512 * 4, 'all of it');
    local p = ffi.cast('const uint8_t*', out);
    -- the middle is parchment: more red than blue
    local at = 128 + (256 * 512 + 256) * 4;
    eq(p[at + 2] > p[at], true, 'parchment colours');
end);

test('maps: a 256-colour map from the game sits where the game puts points (when the game is here)', function ()
    local maps = require('lib.maps');
    local d = maps.readFile('D:/XIForeverOffline/Game/SquareEnix/FINAL FANTASY XI/ROM/17/53.DAT');   -- Fort Ghelsba
    if not d then print('  (skipped: no game files)'); return; end
    eq(maps.imageChunk(d).flag, 0xB1, '256 colours');
    local ffi = require('ffi');
    local out = maps.toDds(d);
    local p = ffi.cast('const uint8_t*', out);
    local function light(x, y)
        local at = 128 + (y * 512 + x) * 4;
        return (p[at] + p[at + 1] + p[at + 2]) / 3;
    end
    eq(p[128 + 3], 255, 'solid');
    -- row 233: the ravine (234 .. 236 on the map, see above) has its walls drawn at 234-235 and 240, floor
    -- at 233 and 236-239; read 3 bytes late, all of it sat 3 pixels west
    eq(light(233, 233) - light(234, 233) > 30, true, 'the ravine\'s west wall');
    eq(light(237, 233) - light(240, 233) > 15, true, 'its east wall');
end);

test('maps: Remapster\'s pictures keep their colours (no grain) (when the kit has them)', function ()
    local maps = require('lib.maps');
    local d = maps.readFile('D:/XIForeverOffline/Ashita/polplugins/DATs/remapster/ROM/18/71.DAT');   -- Port Windurst
    if not d then print('  (skipped: no Remapster)'); return; end
    eq(maps.imageChunk(d).w, 2048, 'Remapster\'s size');
    local ffi = require('ffi');
    local max = maps.MAX_TEXTURE;
    maps.MAX_TEXTURE = 2048;   -- as it is, not halved
    local out = maps.toDds(d);
    maps.MAX_TEXTURE = max;
    local p = ffi.cast('const uint8_t*', out);
    -- a courtyard pixel, palette entry 241: grey-olive. Each colour read from the next entry (the old
    -- misread) turned it near white, and the stippled pictures into blue and red speckle.
    local at = 128 + (1120 * 2048 + 1540) * 4;
    eq(p[at] .. ',' .. p[at + 1] .. ',' .. p[at + 2] .. ',' .. p[at + 3], '140,183,192,255', 'B G R A');
end);

test('minimap: without XIV\'s pieces, you are a solid gold arrowhead with XIV\'s soft camera cone', function ()
    local mini = require('modules.ui.windows.minimap');
    local theme = require('modules.ui.theme');
    local savedPiece, savedU32 = theme.pieceAt, theme.u32;
    theme.pieceAt = function () return false; end
    theme.u32 = function (c, a) return { c[1], c[2], c[3], a or c[4] or 1 }; end
    local calls = {};
    local dl = setmetatable({}, { __index = function (_, name)
        return function (_, ...) calls[#calls + 1] = { name, ... }; end
    end });
    local function named(n)
        local out = {};
        for _, c in ipairs(calls) do if c[1] == n then out[#out + 1] = c; end end
        return out;
    end
    -- the arrow: facing east from 100, 100
    mini.meMark(dl, 100, 100, 0, 10, 1);
    local tris, lines = named('AddTriangleFilled'), named('AddLine');
    eq(#tris, 4, 'a shadow and two lit halves');
    eq(tris[1][5][4] < 0.5 and tris[1][5][1] == 0, true, 'a soft dark shadow first');
    eq(tris[4][5][1] .. ',' .. tris[4][5][2] .. ',' .. tris[4][5][4], mini.ME[1] .. ',' .. mini.ME[2] .. ',1', 'solid gold');
    eq(tris[3][5][3] > tris[4][5][3], true, 'one half lit');
    eq(#lines, 4, 'a dark edge all round');
    eq(lines[1][4][1] < 0.3 and lines[1][4][4] > 0.9, true, 'dark and solid');
    eq(('%.1f,%.1f'):format(tris[3][2][1], tris[3][2][2]), '111.0,100.0', 'the tip ahead');
    eq(tris[3][4][1] < 100, true, 'notched at the back');
    -- the cone: looking south (screen down) from 0, 0, 100 long
    calls = {};
    mini.cone(dl, 0, 0, math.pi / 2, 100, 1);
    local near, far, side, mid, widest, reach = 0, 1, 1, 0, 0, 0;
    for _, c in ipairs(calls) do
        local a = c[#c][4];
        for k = 2, #c - 1 do
            local x, y = c[k][1], c[k][2];
            local d = math.sqrt(x * x + y * y);
            reach = math.max(reach, d);
            if d > 1 then widest = math.max(widest, math.abs(math.atan2(x, y))); end
        end
        if c[1] == 'AddTriangleFilled' then near = math.max(near, a); end
    end
    for _, c in ipairs(named('AddQuadFilled')) do
        local a = c[6][4];
        local x, y = (c[3][1] + c[4][1]) / 2, (c[3][2] + c[4][2]) / 2;
        if y > 90 then far = math.min(far, a); end
        local off = math.abs(math.atan2(x, y));
        if off > 0.7 and y < 60 and y > 40 then side = math.min(side, a); end
        if off < 0.1 and y < 60 and y > 40 then mid = math.max(mid, a); end
    end
    eq(math.abs(reach - 100) < 1e-6, true, 'as long as asked');
    eq(math.abs(widest - math.pi / 4) < 1e-6, true, 'a quarter circle, either side of the way you look');
    eq(near > 0.4 and near < 0.7, true, 'see-through by you');
    eq(far < 0.1, true, 'fading out at its end');
    eq(side < mid * 0.8, true, 'softer at its sides');
    eq(mini.coneAlpha(1, 1), 0, 'gone at its end');
    theme.pieceAt, theme.u32 = savedPiece, savedU32;
end);

test('minimap: Vana\'diel time, turning with the camera, and drawn with its dots', function ()
    local mini = require('modules.ui.windows.minimap');
    local h, m, wd = mini.vana(1009810800);
    eq(h .. ':' .. m .. ' ' .. wd, '0:0 0', 'day 0 starts on Firesday at midnight');
    h, m, wd = mini.vana(1009810800 + 3456 + 144);   -- 3600 s later: 25 hours on
    eq(h .. ':' .. m .. ' ' .. wd, '1:0 1', 'a day and an hour on');
    eq(mini.rotation(math.pi / 2, false), 0, 'looking north: no turn');
    eq(mini.rotation(0, true), 0, 'locked: north up');
    local x, y = mini.turn(1, 0, mini.rotation(0, false));   -- looking east: east goes up the screen
    eq(math.floor(x * 1000 + 0.5) / 1000 .. ',' .. math.floor(y * 1000 + 0.5) / 1000, '0,-1', 'east is up');
    -- drawn against stand-ins: a map row, a picture, and some dots
    local maps = require('lib.maps');
    local saved = { mini.here, mini.scan, mini.cameraView, maps.row, maps.current, maps.picture };
    local quads, dots = 0, 0;
    mini.here = function () return { x = 0, y = 0, z = 0, heading = 0, zone = 100, target = 9 }; end
    mini.scan = function ()
        return { { x = 10, y = 10, kind = 'party', index = 3 }, { x = 5000, y = 0, kind = 'party', index = 4 },
                 { x = 5000, y = 0, kind = 'npcs', index = 5 }, { x = -10, y = 5, kind = 'enemies', index = 9 } };
    end
    mini.cameraView = function () return 0.3; end
    maps.row = function () return { zone = 100, map = 0, kind = 0, scale = 1, group = 1, image = 1, offX = -312, offY = -248 }; end
    maps.current = function () return 0; end
    maps.picture = function () return { ptr = 1 }; end
    local dl = setmetatable({
        AddImageQuad = function () quads = quads + 1; end,
        AddCircleFilled = function () dots = dots + 1; end,
    }, { __index = function () return function () end; end });
    mini.L.scanAt, mini.L.mapAt = -1, -1;
    mini.S = { };
    mini.draw({ x = 0, y = 0, w = 236, h = 286, s = 1, dl = dl });
    eq(quads, 64, 'the map in a ring of triangles');
    -- ring back, the drawn sun, the drawn cog (3), the weather's socket, and dots: party in reach, enemy (2 circles
    -- each); the far party member is a chevron at the edge, the far NPC not drawn
    eq(dots, 1 + 5 + 2 * 2, 'dots (far party member a chevron at the edge, far NPC left out)');
    mini.S.minimap.show.party = false;
    dots = 0;
    mini.draw({ x = 0, y = 0, w = 236, h = 286, s = 1, dl = dl });
    eq(dots, 1 + 5 + 1 * 2, 'party turned off');
    local items = mini.menuItems();
    eq(items[1][1], '[  ] Party', 'the menu shows it off');
    items[1][2]();
    eq(mini.S.minimap.show.party, true, 'a click turns it back on');
    mini.here, mini.scan, mini.cameraView, maps.row, maps.current, maps.picture = unpack(saved);
end);

test('minimap: XIV\'s layout: the sun behind the ring, four letters one height, N red, + and - by E, the cog under, at any size', function ()
    local mini = require('modules.ui.windows.minimap');
    local maps = require('lib.maps');
    local theme = require('modules.ui.theme');
    local weather = require('modules.ui.weather');
    local saved = { mini.here, mini.scan, mini.cameraView, mini.now, maps.row, maps.current, maps.picture, mini.S,
        theme.ready, theme.size, theme.piece, theme.pieceAt, weather.current };
    mini.here = function () return { x = 0, y = 0, z = 0, heading = 0, zone = 100, target = 0 }; end
    mini.scan = function () return {}; end
    mini.cameraView = function () return math.pi / 2; end   -- looking north: no turn
    mini.now = function () return 1009810800 + 864; end      -- 6:00: the sun at the left
    maps.row = function () return { zone = 100, map = 0, kind = 0, scale = 1, group = 1, image = 1, offX = -312, offY = -248 }; end
    maps.current = function () return 0; end
    maps.picture = function () return { ptr = 1 }; end
    weather.current = function () return nil; end
    -- FFXIV's pieces, as imported: each drawn one kept in order
    local drawn;
    theme.ready = true;
    theme.size = function (ref, i)
        if ref[1] ~= 'NaviMap' then return nil; end
        if i == 1 then return 176, 176; end
        local p = mini.PIECE[i];
        if p then return p.w, p.h; end
        return 32, 32;
    end
    theme.piece = function (dl, ref, x0, y0, x1, y1, col, i)
        if ref[1] == 'NaviMap' then drawn[#drawn + 1] = { i = i, x0 = x0, y0 = y0, x1 = x1, y1 = y1, col = col }; end
        return ref[1] == 'NaviMap';
    end
    theme.pieceAt = function () return false; end
    local dl = setmetatable({}, { __index = function () return function () end; end });
    local function run(s, x, y)
        drawn = {};
        mini.L.scanAt, mini.L.mapAt, mini.L.zone = -1, -1, nil;
        mini.S = {};
        mini.draw({ x = x, y = y, w = mini.W * s, h = mini.H * s, s = s, dl = dl });
        local by = {};
        for n, d in ipairs(drawn) do d.n = n; by[d.i] = d; end
        return by;
    end
    local function mid(d, part)   -- where a piece's visible middle landed, and its visible height
        local p = mini.PIECE[part];
        local k = (d.x1 - d.x0) / p.w;
        return d.x0 + p.x * k, d.y0 + p.y * k, p.vh * k;
    end
    local P = mini.PART;
    local by = run(1, 0, 0);
    local ring = by[P.ring];
    local H = (ring.x1 - ring.x0) / 2;
    local cx, cy = ring.x0 + mini.RING_MID[1] * H / 88, ring.y0 + mini.RING_MID[2] * H / 88;
    eq(math.abs(cx - mini.W / 2) < 1e-6, true, 'the ring\'s hole centred across');
    eq(math.abs(H - mini.RADIUS / mini.RING_HOLE) < 1e-6, true, 'the ring round the map');
    eq(by[P.sun].n < ring.n, true, 'the sun drawn before the ring: behind it');
    local sx, sy, sh = mid(by[P.sun], P.sun);
    eq(sx < cx - 0.95 * H and math.abs(sy - cy) < 1, true, '6:00: the sun at the left, outside the ring');
    eq(sx - sh / 2 >= 0, true, 'and inside the box');
    -- the letters: one height, N red, the others in their own gold
    local hN = select(3, mid(by[P.N], P.N));
    for _, l in ipairs({ 'W', 'E', 'S' }) do
        eq(math.abs(select(3, mid(by[P[l]], P[l])) - hN) < 1e-6, true, l .. ': as tall as N');
        eq(by[P[l]].col, 0xFFFFFFFF, l .. ': untinted gold');
    end
    eq(by[P.N].col, theme.u32(mini.N_TINT), 'N in red');
    eq(math.abs(hN / (2 * 0.91 * H) - 0.11) < 0.02, true, 'letters about a tenth of the ring across');
    local nx, ny = mid(by[P.N], P.N);
    local ex, ey = mid(by[P.E], P.E);
    eq(math.abs(nx - cx) < 1e-6 and ny < cy - 0.9 * H, true, 'N at the top');
    -- + and - stacked at the right edge by E, the cog under them, the globe upper right
    local px, py = mid(by[P.plus], P.plus);
    local mx, my = mid(by[P.minus], P.minus);
    local gx, gy = mid(by[P.cog], P.cog);
    local wx, wy = mid(by[P.socket], P.socket);
    eq(math.abs(px - mx) < 1e-6 and math.abs(px - ex) < 0.1 * H, true, '+ and - one above the other, in line with E');
    eq(py < ey and ey < my, true, '+ above E, - below it');
    eq(math.abs((ey - py) - (my - ey)) < 1e-6, true, 'E halfway between');
    eq(gy > my and gx > cx + 0.8 * H, true, 'the cog under -, on the right');
    eq(wx > cx + 0.6 * H and wy < cy - 0.6 * H, true, 'the globe upper right');
    eq(ring.n < by[P.plus].n and ring.n < by[P.socket].n, true, 'buttons and globe over the ring');
    -- every size: the same picture, scaled
    for _, s in ipairs({ 0.75, 1.5, 2, 3 }) do
        local b2 = run(s, 100, 50);
        local ok = true;
        for i, d in pairs(by) do
            local e = b2[i];
            if not e or math.abs((e.x0 - 100) - d.x0 * s) > 1e-6 or math.abs((e.y1 - 50) - d.y1 * s) > 1e-6 then ok = false; end
        end
        eq(ok, true, 'size ' .. s .. ': every piece where it is at 1, scaled');
    end
    -- the X / Y line: the decimals apart, to be drawn smaller
    local t = {};
    for _, p in ipairs(mini.coordParts(11.34, 11.9)) do t[#t + 1] = p[1] .. (p[2] and '_' or ''); end
    eq(table.concat(t, '|'), 'X: |11|.3_| Y: |11|.9_', 'X: 11.3 Y: 11.9, the decimals small');
    eq(mini.COORD_SIZE > mini.DECIMAL_SIZE, true, 'smaller decimals');
    eq(mini.layout(cx, cy, H).coordsY > cy + 0.95 * H, true, 'X / Y under the ring');
    -- its home: top right
    local def = mini.def();
    eq(def.x .. ' ' .. def.anchorX .. ' ' .. def.y, '0.995 1 0.04', 'top right');
    mini.here, mini.scan, mini.cameraView, mini.now, maps.row, maps.current, maps.picture, mini.S,
        theme.ready, theme.size, theme.piece, theme.pieceAt, weather.current = unpack(saved);
end);

test('area map: regions, a zone\'s maps, you and your party on it, and markers', function ()
    local area = require('modules.ui.windows.areamap');
    local mini = require('modules.ui.windows.minimap');
    local maps = require('lib.maps');
    local saved = { maps.rowsRead, mini.zoneName, mini.here, mini.party, mini.cameraView, maps.current, maps.picture, mini.S };
    maps.rowsRead = {
        { zone = 100, map = 0, kind = 0, scale = 1, group = 1, image = 1, offX = -312, offY = -248 },
        { zone = 230, map = 0, kind = 0, scale = 4, group = 1, image = 164, offX = -256, offY = -256 },
        { zone = 143, map = 2, kind = 0, scale = 2, group = 22, image = 33, offX = -256, offY = -256 },
        { zone = 143, map = 1, kind = 0, scale = 2, group = 22, image = 32, offX = -256, offY = -256 },
        { zone = 220, map = 0, kind = 0, scale = 2, group = 0, image = 50, offX = -256, offY = -256 },
        { zone = 65535, map = 0, kind = 0, scale = 2, group = 0, image = 173, offX = -256, offY = -256 },
    };
    local NAMES = { [100] = 'West Ronfaure', [230] = "Southern San d'Oria", [143] = 'Palborough Mines', [220] = 'Ship bound for Selbina' };
    mini.zoneName = function (id) return NAMES[id] or ''; end
    area.list = nil;
    local g = area.regions();
    local names = {};
    for _, r in ipairs(g) do names[#names + 1] = r.name .. ':' .. #r.zones; end
    eq(table.concat(names, ' '), "San d'Oria:1 Ronfaure:1 Gustaberg:1 " .. area.ELSEWHERE .. ':1',
        'regions by continent, north to south; areas in none last');
    eq(g[1].cont .. ' ' .. tostring(g[4].cont), 'middle nil', 'their continents');
    -- the region and area lists under the breadcrumb: a few rows tall, scrolled, kept on the screen
    local ri = area.regionItems();
    eq(#ri .. ' ' .. ri[1].head .. ' ' .. ri[2].label .. ' ' .. ri[5].head, "6 The Middle Lands San d'Oria " .. area.OTHER_HEAD,
        'the regions under their continents');
    local ai = area.areaItems(g[2], { zone = 100 }, true);
    eq(ai[1].head .. '|' .. ai[2].label .. '|' .. tostring(ai[2].note), 'Ronfaure|West Ronfaure|(you)',
        'a region\'s areas under its name, yours marked');
    local many = {};
    for i = 1, 60 do many[i] = { key = i, label = 'Area ' .. i }; end
    local sw = imgui.GetIO().DisplaySize.x;
    area.openList('##am_region', { x = sw - 40, y = 100, w = 80, h = 30 }, many, 30, function () end);
    W.drawDrop();
    local at = W.drop and W.drop.drawnAt;
    local ts = require('modules.ui.theme').s or 1;
    eq(at ~= nil and math.abs(at[4] - (12 + area.LIST_ROWS * 26) * ts) < 1e-6, true, 'as tall as its rows, no taller');
    eq(at[1] + at[3] <= sw and at[1] >= 0, true, 'kept on the screen');
    eq(at[2] >= 130, true, 'under its line');
    W.closeDrop();
    local f = area.floors(143);
    eq(#f .. ' ' .. f[1].map .. ' ' .. f[2].map, '2 1 2', 'maps in order');
    -- you, in West Ronfaure, on its map
    mini.here = function () return { x = 0, y = 0, z = 0, heading = 0, zone = 100, target = 7 }; end
    mini.party = function () return { { x = 10, y = 10, kind = 'party', index = 3, name = 'Friend' },
        { x = 3000, y = 0, kind = 'alliance', index = 9, name = 'Far' }, { x = -20, y = 5, kind = 'alliance', index = 8, name = 'Ally' } }; end
    mini.cameraView = function () return 1; end
    maps.current = function () return 0; end
    maps.picture = function () return { ptr = 1 }; end
    mini.L.zone, mini.L.mapAt, mini.L.scanAt = nil, -1, -1;
    mini.S = {};
    area.home();
    local images, dots = 0, 0;
    local real = imgui.GetWindowDrawList;
    imgui.GetWindowDrawList = function ()
        return setmetatable({
            AddImage = function () images = images + 1; end,
            AddCircleFilled = function () dots = dots + 1; end,
        }, { __index = function () return function () end; end });
    end
    area.draw({ x = 0, y = 0, w = 700, h = 700, s = 1 });
    eq(area.V.zone .. '/' .. area.V.map, '100/0', 'your own map');
    eq(images, 1, 'the map drawn');
    -- (5 more: the zoom rail's +, - and knob, drawn without FFXIV's pieces, and the region / area lines' play marks)
    eq(dots, 4 + 5, 'party and alliance in the window (each with its shadow); one far off the map is not drawn');
    area.V.partyAt = nil;
    mini.settings().show.alliance = false;
    dots = 0;
    area.draw({ x = 0, y = 0, w = 700, h = 700, s = 1 });
    eq(dots, 2 + 5, 'alliance turned off');
    mini.settings().show.alliance = true;
    -- markers from the right-click menu, at map point (312, 248): the world's 0, 0
    local row = maps.row(100, 0);
    local items = area.menuItems(row, { 312, 248 });
    eq(items[1][1], 'Place a marker here', 'first item');
    items[1][2]();
    area.menuItems(row, { 332, 248 })[1][2]();
    local ms = mini.settings().markers;
    eq(#ms, 2, 'two markers');
    eq(ms[1].zone .. '/' .. ms[1].map, '100/0', 'on this map');
    eq(math.abs(ms[1].x) < 1e-9 and math.abs(ms[1].y) < 1e-9, true, 'where clicked');
    eq(math.floor(ms[2].x + 0.5), 100, 'the second 100 yalms east');
    eq(#mini.markersOn(row), 2, 'both on this map');
    local labels = {};
    for _, it in ipairs(area.menuItems(row, { 0, 0 }, ms[1])) do labels[#labels + 1] = it[1]; end
    eq(table.concat(labels, '|'), 'Place a marker here|Remove this marker|Remove all markers on this map|[x] Party|[x] Alliance',
        'menu: markers, then only party and alliance');
    area.menuItems(row, { 0, 0 }, ms[1])[2][2]();
    eq(#mini.settings().markers, 1, 'one removed');
    area.menuItems(row, nil, nil)[1][2]();
    eq(#mini.settings().markers, 0, 'all removed');
    -- an old single flag becomes a marker
    mini.S.minimap.flag = { zone = 100, map = 0, x = 1, y = 2 };
    eq(#mini.settings().markers, 1, 'the old flag kept as a marker');
    -- another area: no dots there, and you're not followed
    area.show(143);
    eq(area.V.zone .. '/' .. area.V.map .. ' ' .. tostring(area.V.follow), '143/1 false', 'first map of another area');
    images, dots = 0, 0;
    area.draw({ x = 0, y = 0, w = 700, h = 700, s = 1 });
    eq(images .. ' ' .. dots, '1 5', 'its map, nobody on it (the 5: the zoom rail, the play marks)');
    -- zoom out: the area's region (its areas), then its continent (the game's picture, its regions as dots), the top
    area.home();
    area.draw({ x = 0, y = 0, w = 700, h = 700, s = 1 });   -- back on your map
    eq(area.canZoomOut(), true, 'an area: a level above');
    area.zoomOut();
    eq(area.V.level .. ' ' .. area.V.region, 'region 0', 'Ronfaure, your region');
    eq(area.def.titleText(), 'Ronfaure', 'titled with the region');
    local pics = {};
    maps.picture = function (id) pics[#pics + 1] = id; return { ptr = 1 }; end
    area.draw({ x = 0, y = 0, w = 700, h = 700, s = 1 });
    eq(table.concat(pics, ' '), '5312', 'the continent behind the region, from the game');
    area.zoomOut();
    eq(area.V.level .. ' ' .. area.V.cont .. ' ' .. tostring(area.canZoomOut()), 'continent middle false', 'the top');
    eq(area.def.titleText(), 'The Middle Lands', 'titled with the continent');
    area.zoomOut();
    eq(area.V.level, 'continent', 'nothing above the top');
    images, dots = 0, 0;
    area.draw({ x = 0, y = 0, w = 700, h = 700, s = 1 });
    local wmap = require('lib.worldmap');
    local nDots = 0;
    for _ in pairs(wmap.continent('middle').dots) do nDots = nDots + 1; end
    -- each dot drawn with its edge; the top-right list: a dot per continent; your pin's head and eye; the play mark
    eq(images .. ' ' .. dots, '1 ' .. (nDots * 2 + #wmap.CONTINENTS + 3 + 1), 'the picture, the regions, the list, you');
    local hot = area.dotsOn(wmap.continent('middle'), 0, 0, 1, 1);
    eq(#hot, nDots, 'a hotspot each');
    -- Ulbuka: no dots; Lumoria and the like: listed
    eq(wmap.continentOf(44).key .. ' ' .. wmap.continentOf(26).key .. ' ' .. tostring(wmap.continentOf(23)), 'ulbuka middle nil',
        'continents of regions; Dynamis on none');
    -- a region on no continent: the top there
    area.openRegion(area.OTHER);
    eq(area.canZoomOut(), false, 'Elsewhere: nothing above');
    area.show(100);
    eq(tostring(area.V.level), 'nil', 'an area again');
    imgui.GetWindowDrawList = real;
    maps.rowsRead, mini.zoneName, mini.here, mini.party, mini.cameraView, maps.current, maps.picture, mini.S = unpack(saved);
    area.list = nil;
end);

test('Home Point map: the zone\'s map beside "Teleport where?", on the Home Point of the row you\'re on', function ()
    local hpmap = require('modules.ui.hpmap');
    local choice = require('modules.ui.windows.choice');
    local maps = require('lib.maps');
    local hps = require('lib.homepoints');
    local saved = { hpmap.zoneName, maps.rowsRead, maps.picture, choice.q, choice.box, choice.rows };
    hpmap.zoneName = function (id) return ({ [241] = 'Windurst Woods', [230] = "Southern San d'Oria" })[id]; end
    eq(hpmap.zoneOf('Teleport where?(Windurst Woods)'), 241, 'the zone in the brackets');
    eq(hpmap.zoneOf('Teleport where?'), nil, 'no zone named');
    eq(hpmap.number('Home Point #2') .. ' ' .. tostring(hpmap.number('Nowhere')), '2 nil', 'a row\'s number');
    eq(hps.find(241, 2).x .. ',' .. hps.find(241, 2).y, '107,-56', 'the server\'s Windurst Woods #2 (x, z)');
    local q = { question = 'Teleport where?(Windurst Woods)', cursor = 2, keyed = true,
        list = { { 'Nowhere', 0 }, { 'Home Point #2', 1 }, { 'Home Point #4', 3 } } };
    local tg = hpmap.target(q, 2);
    eq(tg.zone .. ' ' .. tg.n .. ' ' .. #tg.others, '241 2 1', 'Home Point #2, #4 the other');
    eq(hpmap.target(q, 1), nil, 'Nowhere: no map');
    eq(hpmap.target({ question = 'Which one?', list = q.list }, 2), nil, 'not a Home Point question');
    -- drawn beside the box, on the map with the Home Point
    maps.rowsRead = { { zone = 241, map = 0, kind = 0, scale = 4, group = 3, image = 177, offX = -256, offY = -288 } };
    maps.picture = function () return { ptr = 1 }; end
    choice.q, choice.box, choice.rows = q, { 100, 100, 400, 300 }, { { 106, 140, 394, 164 }, { 106, 164, 394, 188 }, { 106, 188, 394, 212 } };
    hpmap.draw();
    eq(hpmap.shown and (hpmap.shown.zone .. ' ' .. hpmap.shown.n .. ' ' .. hpmap.shown.map), '241 2 0', 'the map of #2');
    eq(hpmap.shown.at[1] > 400, true, 'right of the box');
    q.cursor = 3;
    hpmap.draw();
    eq(hpmap.shown.n, 4, 'moved down to #4: on it');
    q.cursor = 1;
    hpmap.draw();
    eq(hpmap.shown, nil, 'on Nowhere: none');
    local x = hpmap.place({ 1500, 100, 1900, 300 }, 1920, 1080, 440, 1);
    eq(x < 1500, true, 'no room on the right: on the left');
    hpmap.zoneName, maps.rowsRead, maps.picture, choice.q, choice.box, choice.rows = unpack(saved);
end);

test('windows: Character closes by its X (Gear Set List docked) and /xihq debug logs the click', function ()
    local wm = ui.wm;
    local dbg = require('lib.debug');
    local lines = {};
    local realOn, realLog = dbg.on, dbg.log;
    local realBegin, realClicked, realHov = imgui.Begin, imgui.IsItemClicked, imgui.IsItemHovered;
    local realMouseClicked = imgui.IsMouseClicked;
    local drawing, clickIn = nil, nil;
    imgui.Begin = function (name, ...) drawing = tostring(name); return realBegin(name, ...); end
    imgui.IsMouseClicked = function (b) return b == 0 and clickIn ~= nil; end
    imgui.IsItemClicked = function (b)
        return b == 0 and clickIn ~= nil and drawing:find(clickIn, 1, true) ~= nil and _G.lastButton == '##close';
    end
    imgui.IsItemHovered = function () return clickIn ~= nil and _G.lastButton == '##close'; end
    local ok, err = pcall(function ()
        dbg.on = true;
        dbg.log = function (fmt, ...) lines[#lines + 1] = fmt:format(...); end
        require('modules.ui.windows.gearsets').show();
        frames(2);
        eq(wm.isOpen('character') and wm.isOpen('gearsets'), true, 'both open');
        local x = wm.xAt.character;
        eq(x ~= nil, true, 'its X kept while debugging');
        wm.probeMouse({ message = 0x201, x = x[1] + 2, y = x[2] + 2 });
        mouse.x, mouse.y = x[1] + 2, x[2] + 2;
        clickIn = '###xihq_win_character';
        frames(1);
        clickIn = nil;
        frames(3);
        eq(wm.isOpen('character'), false, 'closed by its X');
        eq(wm.isOpen('gearsets'), false, 'the Gear Set List with it');
        local all = table.concat(lines, '\n');
        eq(all:find('Windows left press at %d+,%d+ on character\'s X') ~= nil, true, 'the press logged');
        eq(all:find('close X: character click at .- clicked true.-close ran: open now false') ~= nil, true, all);
        eq(all:find('character 1 frame%(s%) after its X: closed') ~= nil, true, 'still closed next frame');
        eq(all:find('OPEN again') == nil, true, 'not reopened');
        eq(all:find('click: Windows left press at %d+,%d+ %(blocked already %a+%); ImGui mouse %d+,%d+, wants mouse .-'
            .. 'character %[%d+,%d+%-%d+,%d+%] hovered .- began true X %[') ~= nil, true, 'every press: both sides and the rects\n' .. all);
        eq(all:find('click: ImGui has it at %d+,%d+') ~= nil, true, 'ImGui\'s side of the click');
    end);
    imgui.Begin, imgui.IsItemClicked, imgui.IsItemHovered = realBegin, realClicked, realHov;
    imgui.IsMouseClicked = realMouseClicked;
    dbg.on, dbg.log = realOn, realLog;
    mouse.x, mouse.y = 0, 0;
    wm.close('character');
    if not ok then error(err, 0); end
    noErrors();
end);

test('windows: the HUD takes no clicks over an open window, so its close button is never covered', function ()
    local wm = ui.wm;
    local wasFlag = rawget(_G, 'ImGuiWindowFlags_NoInputs');
    rawset(_G, 'ImGuiWindowFlags_NoInputs', 0x200);
    local realBegin = imgui.Begin;
    local hud = {};
    imgui.Begin = function (name, ...)
        if tostring(name):find('^###xihq_hud_') then hud[name] = select(2, ...); end
        return realBegin(name, ...);
    end
    local ok, err = pcall(function ()
        wm.open('character');
        frames(1);
        local r = wm.framedAt.character;
        eq(r ~= nil, true, 'where it was drawn kept');
        local function blocked()
            hud = {};
            frames(1);
            local n, b = 0, 0;
            for name, f in pairs(hud) do   -- (a hotbar's part that draws nothing lets clicks through: not counted)
                local i = wm.hudInfo[(name:gsub('^###xihq_hud_', ''))];
                if not (i and i.passes) then n = n + 1; if bit.band(f or 0, 0x200) ~= 0 then b = b + 1; end end
            end
            return n, b;
        end
        mouse.x, mouse.y = r[3] - 20, r[2] + 15;   -- on its close button
        local n, b = blocked();
        eq(n > 0, true, 'HUD drawn'); eq(b, n, 'none of it takes the click');
        mouse.x, mouse.y = r[1] - 50, r[2] - 50;   -- off the window
        n, b = blocked();
        eq(b, 0, 'off the window: the HUD takes clicks');
        wm.close('character');
        mouse.x, mouse.y = r[3] - 20, r[2] + 15;
        frames(1);
        n, b = blocked();
        eq(b, 0, 'window closed: the HUD takes clicks there again');
    end);
    imgui.Begin = realBegin;
    rawset(_G, 'ImGuiWindowFlags_NoInputs', wasFlag);
    mouse.x, mouse.y = 0, 0;
    wm.close('character');
    if not ok then error(err, 0); end
    noErrors();
end);

test('windows: every framed one resizes by its corner, HUD pieces do not; the map is titled with its area', function ()
    local wm = ui.wm;
    local framed = 0;
    for _, def in ipairs(wm.list) do
        if def.hud then
            eq(wm.resizable(def), false, def.id .. ': a HUD piece');
        elseif def.resizable ~= false then
            framed = framed + 1;
            eq(wm.resizable(def), true, def.id .. ': resizable');
        end
    end
    eq(framed > 15, true, 'the framed windows');
    eq(wm.resizable({ id = 'x', resizable = false }), false, 'a window may say no');
    -- kept on the screen: moved in just enough, never bigger than it; big windows start centred
    local fw, fh = wm.fit(1920, 1080);
    eq(fw .. 'x' .. fh, (1920 - 2 * wm.MARGIN) .. 'x' .. (1080 - 2 * wm.MARGIN), 'the most a window takes');
    local x, y = wm.keepOn(1800, -40, 400, 300, 1920, 1080);
    eq(x .. ',' .. y, (1920 - 400 - wm.MARGIN) .. ',' .. wm.MARGIN, 'pulled back on');
    x, y = wm.keepOn(300, 200, 400, 300, 1920, 1080);
    eq(x .. ',' .. y, '300,200', 'left alone when on');
    x, y = wm.place({ x = 0.2, y = 0.12 }, 1700, 1000, 1920, 1080);
    eq(x .. ',' .. y, '110,40', 'a big one centred');
    x, y = wm.place({ x = 0.2, y = 0.12 }, 600, 400, 1920, 1080);
    eq(x .. ',' .. math.floor(y + 0.5), '384,130', 'a small one where its def says');
    eq(wm.defs.auction.minW < wm.defs.auction.w and wm.defs.auction.minH < wm.defs.auction.h, true, 'the auction house can shrink');
    -- dragging the corner sizes the window (XIHQ's own: ImGui's resizing is off), within its limits
    local saved = { imgui.GetMousePos, imgui.IsMouseClicked, imgui.IsMouseDown, imgui.IsWindowHovered, wm.saved };
    local mouse, down = { 990, 690 }, true;
    imgui.GetMousePos = function () return mouse[1], mouse[2]; end
    imgui.IsMouseClicked = function () return down; end
    imgui.IsMouseDown = function () return down; end
    imgui.IsWindowHovered = function () return true; end
    local savedCount = 0;
    wm.saved = function () savedCount = savedCount + 1; end
    local st = {};
    local lim = { minW = 400, minH = 300, maxW = 1200, maxH = 800 };
    wm.sizing = nil;
    wm.drawGrip({ id = 'g' }, st, 0, 0, 1000, 700, 1, lim);   -- pressed on the corner (10 px in)
    eq(wm.sizing and wm.sizing.id, 'g', 'grabbed');
    imgui.IsMouseClicked = function () return false; end
    mouse = { 790, 590 };
    wm.drawGrip({ id = 'g' }, st, 0, 0, 1000, 700, 1, lim);
    eq(st.w .. 'x' .. st.h, '800x600', 'follows the mouse, the grab kept');
    mouse = { 100, 100 };
    wm.drawGrip({ id = 'g' }, st, 0, 0, 800, 600, 1, lim);
    eq(st.w .. 'x' .. st.h, '400x300', 'never under its smallest');
    mouse = { 5000, 5000 };
    wm.drawGrip({ id = 'g' }, st, 0, 0, 400, 300, 1, lim);
    eq(st.w .. 'x' .. st.h, '1200x800', 'never past the screen');
    down = false;
    wm.drawGrip({ id = 'g' }, st, 0, 0, 1200, 800, 1, lim);
    eq(wm.sizing, nil, 'let go');
    eq(savedCount, 1, 'saved once let go');
    imgui.GetMousePos, imgui.IsMouseClicked, imgui.IsMouseDown, imgui.IsWindowHovered, wm.saved = unpack(saved);
    local area = require('modules.ui.windows.areamap');
    local mini = require('modules.ui.windows.minimap');
    local real = mini.zoneName;
    mini.zoneName = function () return 'Windurst Woods'; end
    area.V.zone = 241;
    eq(area.def.titleText(), 'Windurst Woods', 'the map: its area as the title');
    mini.zoneName = real;
end);

test('area map: opened again it is back on you; X / Y numbers; the minimap ring buttons', function ()
    local area = require('modules.ui.windows.areamap');
    local wm = ui.wm;
    wm.open('areamap');
    area.V.follow, area.V.cx, area.V.cy, area.V.zoom = false, 40, 50, 6;   -- dragged away and zoomed in
    wm.close('areamap');
    wm.open('areamap');
    eq(tostring(area.V.follow) .. ' ' .. tostring(area.V.cx) .. ' ' .. area.V.zoom, 'true nil 1.6', 'reopened: on you');
    area.V.follow = false;
    wm.open('areamap');   -- already open: left as it is
    eq(area.V.follow, false, 'open while open changes nothing');
    wm.close('areamap');
    -- XIV-style numbers: a grid square each, 1.0 at the first square's corner
    local maps = require('lib.maps');
    local x, y = maps.coords(16 + 32 * 5 + 16, 16 + 32 * 6);
    eq(x .. ' ' .. y, '6.5 7', 'the middle of column F, the top of row 7');
    eq(maps.grid(16 + 32 * 5 + 16, 16 + 32 * 6), 'F-7', 'the same square');
    -- the zoom rail: places 0..1 and back
    eq(math.floor(area.zoomOf(area.zoomAt(2.5)) * 1000 + 0.5) / 1000, 2.5, 'rail round trip');
    eq(area.zoomOf(-1), area.ZOOM_MIN, 'rail bottom');
    -- the minimap's ring buttons
    local mini = require('modules.ui.windows.minimap');
    local saved = mini.S;
    mini.S = {};
    local m = mini.settings();
    local z = m.zoom;
    mini.press('plus');
    eq(m.zoom < z, true, 'plus: closer');
    mini.press('minus');
    eq(math.floor(m.zoom + 0.5), math.floor(z + 0.5), 'minus: back');
    mini.press('lock');
    eq(m.lock, true, 'north kept up');
    mini.S = saved;
end);

test('minimap: the cog locks the compass, the sun goes round with the time, the weather from its packets', function ()
    local mini = require('modules.ui.windows.minimap');
    local lockB;
    for _, b in ipairs(mini.BUTTONS) do if b.key == 'lock' then lockB = b; end end
    eq(lockB.part, mini.PART.cog, 'the cog is the compass lock');
    for _, b in ipairs(mini.BUTTONS) do eq(b.part ~= mini.PART.sun, true, 'the sun is not a button'); end
    local function deg(h, mi) local a, day = mini.sunAt(h, mi); return math.floor(math.deg(a) % 360 + 0.5), day; end
    eq(deg(0, 0), 90, 'midnight: the bottom');
    eq(deg(6, 0), 180, '6:00: the left');
    local noon, day = deg(12, 0);
    eq(noon, 270, 'noon: the top');
    eq(day, true, 'noon is day');
    eq(select(2, deg(20, 0)), false, '20:00 is night');
    -- the weather
    local wx = require('modules.ui.weather');
    local function pkt(id, at, v)
        local t = {};
        for i = 1, 0x70 do t[i] = '\0'; end
        t[at + 1], t[at + 2] = string.char(v % 256), string.char(math.floor(v / 256));
        return { id = id, data = table.concat(t) };
    end
    wx.packet_in(pkt(0x00A, 0x68, 6));
    eq(wx.current().name, 'Rain', 'zone-in: rain');
    eq(wx.current().icon, 60207);
    wx.packet_in(pkt(0x057, 0x08, 14));
    eq(wx.current().name, 'Thunder', 'it changed');
    eq(wx.current().element, 'Lightning');
    wx.packet_in(pkt(0x057, 0x08, 99));
    eq(wx.current().name, 'Thunder', 'not a weather: kept');
    wx.packet_in(pkt(0x00A, 0x68, 99));
    eq(wx.current(), nil, 'a new zone without a weather: not known');
    -- one click off an open menu closes it, and the game doesn't get that click
    W.openMenu('Minimap', { { 'A', function () end } });
    local e = { message = 0x201 };
    W.worldMouse(e, true);
    eq(W.menu ~= nil, true, 'a click on a window: not this');
    W.worldMouse(e, false);
    eq(W.menu, nil, 'closed by one click');
    eq(e.blocked, true, 'kept from the game');
    local up = { message = 0x202 };
    W.worldMouse(up, false);
    eq(up.blocked, true, 'and its release');
    local next = { message = 0x201 };
    W.worldMouse(next, false);
    eq(next.blocked, nil, 'with no menu, clicks go on');
end);

test('minimap: the weather as a symbol: XI\'s element, two for a double weather, drawn ones for the rest', function ()
    local mini = require('modules.ui.windows.minimap');
    local wxm = require('modules.ui.weather');
    local elements = require('modules.ui.elements');
    local savedDraw = elements.draw;
    local drawn;
    elements.draw = function (_, x, y, size, e) drawn[#drawn + 1] = { x, y, size, e }; return true; end
    local calls;
    local dl = setmetatable({}, { __index = function (_, name)
        return function () calls[name] = (calls[name] or 0) + 1; end
    end });
    local function glyph(id)
        drawn, calls = {}, {};
        local w = wxm.LIST[id];
        mini.weatherGlyph(dl, 100, 100, 40, { id = id, name = w[1], element = w[2], icon = w[3] }, 1);
    end
    glyph(6);
    eq(#drawn .. ' ' .. drawn[1][4], '1 Water', 'Rain: one Water icon');
    eq(drawn[1][1] + drawn[1][3] / 2, 100, 'in the middle');
    for _, id in ipairs({ 5, 7, 9, 11, 13, 15, 17, 19 }) do
        glyph(id);
        eq(#drawn, 2, wxm.LIST[id][1] .. ': two');
        eq(drawn[1][4] == drawn[2][4] and drawn[1][4] == wxm.LIST[id][2], true, wxm.LIST[id][1] .. ': its element twice');
    end
    for _, id in ipairs({ 4, 6, 8, 10, 12, 14, 16, 18 }) do
        glyph(id);
        eq(#drawn, 1, wxm.LIST[id][1] .. ': one');
    end
    local seen = {};
    for id = 0, 3 do
        glyph(id);
        eq(#drawn, 0, wxm.LIST[id][1] .. ': no element');
        local k = {};
        for n, c in pairs(calls) do k[#k + 1] = n .. c; end
        table.sort(k);
        k = table.concat(k, ' ');
        eq(#k > 0 and not seen[k], true, wxm.LIST[id][1] .. ': drawn, and unlike the others');
        seen[k] = true;
    end
    -- every weather has its own XIV icon; Sunshine is XIV's full sun
    local icons = {};
    for id = 0, 19 do
        eq(icons[wxm.LIST[id][3]], nil, wxm.LIST[id][1] .. ': an icon of its own');
        icons[wxm.LIST[id][3]] = true;
    end
    eq(wxm.LIST[1][3], 60201, 'Sunshine: Clear Skies');
    -- the classic socket: the weather in it; nothing known, an empty socket
    drawn, calls = {}, {};
    mini.weatherSocket(dl, 100, 100, 40, { id = 13, name = 'Blizzards', element = 'Ice' }, 1);
    eq(#drawn, 2, 'Blizzards in the socket');
    drawn, calls = {}, {};
    mini.weatherSocket(dl, 100, 100, 40, nil, 1);
    eq(#drawn .. ' ' .. (calls.AddCircleFilled or 0), '0 1', 'not known yet: the socket alone');
    elements.draw = savedDraw;
end);

test('minimap: party and alliance from the party list, wherever they are in the zone', function ()
    local mini = require('modules.ui.windows.minimap');
    local members = {
        [0] = { zone = 100, idx = 1, name = 'Me' }, { zone = 100, idx = 2, name = 'Near' }, { zone = 100, idx = 3, name = 'Far' },
        { zone = 101, idx = 4, name = 'Elsewhere' }, [6] = { zone = 100, idx = 5, name = 'Ally' }, [7] = { zone = 100, idx = 6, name = 'Gone' },
    };
    local pos = { [2] = { 5, 5 }, [3] = { 900, -400 }, [4] = { 1, 1 }, [5] = { -3, 2 } };   -- 6: no entity
    local mm = {
        GetParty = function () return {
            GetMemberIsActive = function (_, i) return members[i] and 1 or 0; end,
            GetMemberZone = function (_, i) return members[i] and members[i].zone or 0; end,
            GetMemberTargetIndex = function (_, i) return members[i] and members[i].idx or 0; end,
            GetMemberName = function (_, i) return members[i] and members[i].name or ''; end,
        }; end,
        GetEntity = function () return {
            GetRawEntity = function (_, i) return pos[i] and {} or nil; end,
            GetLocalPositionX = function (_, i) return pos[i][1]; end,
            GetLocalPositionY = function (_, i) return pos[i][2]; end,
        }; end,
    };
    local list = mini.party(mm);
    local got = {};
    for _, d in ipairs(list) do got[#got + 1] = d.name .. ':' .. d.kind; end
    eq(table.concat(got, ' '), 'Near:party Far:party Ally:alliance', 'in this zone, far ones too, not you');
end);

test('maps: pictures in use are kept, and dropped ones are held a while before release', function ()
    local maps = require('lib.maps');
    local saved = { maps.path, maps.readFile, maps.toDds, maps.texture, maps.clock, maps.cache, maps.order, maps.retired };
    local now, made = 0, 0;
    maps.cache, maps.order, maps.retired = {}, {}, {};
    maps.clock = function () return now; end
    maps.path = function (id) return 'f' .. id; end
    maps.readFile = function () return 'x'; end
    maps.toDds = function () return 'dds', 3; end
    maps.texture = function () made = made + 1; return { ptr = made }; end
    local mine = maps.picture(1);
    for id = 2, 6 do maps.picture(id); maps.picture(1); end   -- the minimap's keeps being used
    eq(maps.picture(1), mine, 'the one drawn every frame is never dropped');
    eq(made, 6, 'each made once');
    eq(#maps.retired, 2, 'two dropped, still held');
    now = 5;
    maps.picture(7);
    eq(#maps.retired, 1, 'released after a while (only the one just dropped is held)');
    maps.path, maps.readFile, maps.toDds, maps.texture, maps.clock, maps.cache, maps.order, maps.retired = unpack(saved);
end);

test('maps: a texture that could not be made is tried again a while later; a missing file is not', function ()
    local maps = require('lib.maps');
    local saved = { maps.path, maps.readFile, maps.toDds, maps.texture, maps.clock, maps.cache, maps.order, maps.retired, maps.failed };
    local now, calls, works = 0, 0, false;
    maps.cache, maps.order, maps.retired, maps.failed = {}, {}, {}, {};
    maps.clock = function () return now; end
    maps.path = function (id) return id ~= 9 and ('f' .. id) or nil; end
    maps.readFile = function () return 'x'; end
    maps.toDds = function () return 'dds', 3; end
    maps.texture = function () calls = calls + 1; if works then return { ptr = 5 }; end return nil, 'D3DX 8007000e'; end
    eq(maps.picture(1), false, 'failed');
    eq(calls, 2, 'tried again at once, after a collect');
    maps.picture(1);
    eq(calls, 2, 'not every frame');
    now = maps.RETRY_AFTER;
    works = true;
    eq(maps.picture(1).ptr, 5, 'made a while later');
    eq(maps.failed[1], nil, 'its failures forgotten');
    works, now = false, 0;
    maps.cache, maps.failed = {}, {};
    for i = 1, maps.TRIES + 2 do maps.picture(2); now = now + maps.RETRY_AFTER; end
    eq(calls, 3 + 2 * maps.TRIES, 'tried no more than its tries');
    eq(maps.picture(9), false, 'no file');
    eq(maps.failed[9], nil, 'a missing file is not tried again');
    maps.path, maps.readFile, maps.toDds, maps.texture, maps.clock, maps.cache, maps.order, maps.retired, maps.failed = unpack(saved);
end);

test("FFXIV typefaces: sizes picked, kerning, falling back by face and to Segoe", function ()
    local xf = require('modules.ui.xivfont');
    local gfx = require('modules.ui.gfx');
    local theme = require('modules.ui.theme');
    local savedFile = gfx.file;
    local loaded = {};
    gfx.file = function (p) loaded[#loaded + 1] = p; return { ptr = 7 }; end
    -- glyphs: { sheet, x, y, w, h, advance, y offset }
    local function face(size, n, extra)
        local g = { [32] = { 0, 0, 0, 4, size, 4, 0 }, [65] = { 9, 10, 0, 10, size, 10, 0 }, [66] = { 9, 20, 0, 8, size, 9, 0 } };
        for i = 1, n do g[1000 + i] = { 0, 0, 0, 1, 1, 1, 0 }; end
        for cp, v in pairs(extra or {}) do g[cp] = v; end
        return { size = size, line = size, ascent = size, tw = 1024, th = 1024, g = g, k = { [65 * 65536 + 66] = -2 } };
    end
    xf.use({
        AXIS_12 = face(12, 100), AXIS_24 = face(24, 100),
        MiedingerMid_12 = face(12, 100, { [49] = { 1, 0, 0, 6, 12, 6, 0 } }),
        Meidinger_12 = face(12, 2),   -- digits only: '1' missing, so counters fall back to MiedingerMid
    });
    eq(xf.ready, true, 'ready');
    -- an ImGui size of 16 px = an em of 12: AXIS_12 at its own size; 'AB' kerned 2 closer
    local w, h = xf.measure('AB', 16, 'body');
    eq(w, 17, 'AB width with kerning');
    eq(h, 16, 'line height as asked');
    -- 20 px = em 15: drawn from AXIS_24 scaled down (sharper than AXIS_12 scaled up)
    w = xf.measure('A', 20, 'body');
    eq(w, 10 * 15 / 24, 'scaled from the bigger size');
    eq(xf.measure('A\xE4\xB8\x80', 16, 'body'), nil, 'a character not in the typeface: nil (Segoe draws it)');
    eq(xf.measure('1', 16, 'counter'), 6 * (16 * 0.75 * 1.0) / 12, 'counter face falls back to the number face');
    eq(xf.measure('A', 16, 'nosuch'), 10, 'an unknown face is body text');
    -- drawing: one image per visible glyph (spaces skipped), from fonts\font3_1.png (sheet 9)
    local images = {};
    local dl = { AddImage = function (_, tex, p0, p1, uv0, uv1) images[#images + 1] = { p0[1], p1[1], uv0[1] }; end };
    eq(xf.draw(dl, 100, 50, 'A B', 0xFFFFFFFF, 16, 'body'), true, 'drawn');
    eq(#images, 2, 'two glyphs, the space skipped');
    eq(images[1][1], 100, 'first glyph at x');
    eq(images[2][1], 114, 'after A (10) and a space (4)');
    eq(images[1][3], 10 / 1024, 'its place on the sheet');
    eq(loaded[1]:match('font3_1%.png$') ~= nil, true, 'sheet 9 is font3, plane 1');
    -- widgets use it when imported and switched on, and Segoe when not
    local W = require('modules.ui.widgets');
    local saveS = theme.s;
    theme.s, theme.xivFonts = 1, true;
    eq(W.measure('AB', 16), 17, 'widgets measure in the FFXIV typeface');
    theme.xivFonts = false;
    eq(W.measure('AB', 16), 14, 'switched off: Segoe (the stand-in measures 7 a character)');
    theme.xivFonts, theme.s = nil, saveS;
    xf.use({});
    eq(xf.ready, false, 'nothing imported');
    gfx.file = savedFile;
end);

test('a hotbar slot shows the same tooltip as Actions & Traits', function ()
    local tip = require('modules.ui.windows.actiontip');
    local function text(a, hint)
        return W.tipText((tip.lines(a, hint)));
    end
    local cure = game.resolve({ kind = 'ma', id = 1, name = 'Cure' });
    local t = text(cure, 'Click: use  ·  Drag off: remove');
    eq(t:find('Restores HP.', 1, true) ~= nil, true, 'the spell\'s description');
    eq(t:find('MP Cost 8', 1, true) ~= nil, true, 'its cost: ' .. t);
    eq(t:find('Cast 2.00s', 1, true) ~= nil, true, 'its cast time');
    eq(t:find('Drag off: remove', 1, true) ~= nil, true, 'the hotbar\'s hint');
    local provoke = game.resolve({ kind = 'ja', id = 0x210, name = 'Provoke' });
    eq(text(provoke):find('Goads an enemy.', 1, true) ~= nil, true, 'the ability\'s description');
    local attack = game.resolve({ kind = 'cmd', id = 1, name = 'Attack', text = '/attack <t>' });
    eq(text(attack):find('Draw your weapon', 1, true) ~= nil, true, 'a General action\'s description');
    local saved = S.macros;
    S.macros = { m3 = { name = 'Pull', text = '/ja "Provoke" <t>\n/wait 1\n/p Pulling <t>' } };
    local mac = game.resolve({ kind = 'macro', id = 3, name = 'Pull' });
    local mt = text(mac);
    eq(mt:find('/wait 1', 1, true) ~= nil and mt:find('/p Pulling', 1, true) ~= nil, true, 'a macro\'s lines');
    S.macros = saved;
    -- and the hotbar draws it on hover without error
    frames(1);
    noErrors();
end);

test('macros: as many as you make, in folders you name', function ()
    local savedM, savedF, savedN = S.macros, S.macro_folders, S.macro_next;
    S.macros, S.macro_folders, S.macro_next = { m2 = { name = 'Old', text = '/p hi' } }, {}, nil;
    local a = game.newMacro(game.NO_FOLDER);
    local b = game.newMacro(game.NO_FOLDER);
    eq(a, 3, 'a new macro gets the next id');
    eq(b, 4, 'and the next');
    game.deleteMacro(b);
    eq(game.newMacro(game.NO_FOLDER), 5, 'a deleted id is never handed out again (a hotbar may point at it)');
    eq(game.addFolder('Pulls'), true, 'a folder');
    eq(game.addFolder('  pulls '), false, 'not the same name twice');
    eq(game.addFolder(''), false, 'not an empty name');
    eq(game.addFolder('Heals'), true);
    local c = game.newMacro('Heals');
    game.macro(c).name = 'Big heal';
    game.macro(a).name = 'Zed';
    game.macro(2).folder = 'Pulls';
    local list = game.macroList();
    local order = {};
    for _, m in ipairs(list) do order[#order + 1] = m.folder .. ':' .. m.name; end
    eq(table.concat(order, ','), 'General:Macro 5,General:Zed,Pulls:Old,Heals:Big heal', 'by folder, then name');
    eq(game.renameFolder('Pulls', 'Heals'), false, 'not onto another folder');
    eq(game.renameFolder('Pulls', 'Openers'), true, 'renamed');
    eq(game.macro(2).folder, 'Openers', 'its macro went with it');
    game.moveFolder('Heals', -1);
    eq(table.concat(game.macroFolders(), ','), 'General,Heals,Openers', 'moved up');
    game.deleteFolder('Openers');
    eq(game.macro(2) ~= nil and game.macro(2).folder, nil, 'a deleted folder\'s macro is kept, in General');
    eq(table.concat(game.macroFolders(), ','), 'General,Heals');
    -- a macro whose folder vanished from the list is shown in General
    game.macro(c).folder = 'Gone';
    local found;
    for _, m in ipairs(game.macroList()) do if m.id == c then found = m.folder; end end
    eq(found, 'General', 'a lost folder\'s macro shows in General');

    -- the page draws its folders and tiles, the editor its own window
    local actions = require('modules.ui.windows.actions');
    ui.wm.open('actions');
    actions.view.cat = 'macros';
    _G.lastIds = {};
    frames(2);
    noErrors();
    eq(_G.lastIds['##mnew'], true, 'the New macro button');
    eq(_G.lastIds['##mnewf'], true, 'the New folder button');
    eq(_G.lastIds['##mc2'], true, 'a macro\'s tile');
    eq(_G.lastIds['##mf2'], true, 'a folder\'s heading');
    actions.view.folderEdit = { buf = { 'Buffs' } };
    frames(1);
    noErrors();
    eq(_G.lastIds['##mfok'], true, 'the folder name box');
    actions.view.folderEdit = nil;
    local editor = require('modules.ui.windows.macroedit');
    editor.edit(2);
    eq(ui.wm.isOpen('macroedit'), true, 'the editor opens in its own window');
    _G.lastIds = {};
    frames(2);
    noErrors();
    eq(_G.lastIds['##metext'] or _G.lastIds['##mename'] or _G.lastIds['##merun'], true, 'the editor draws');
    game.deleteMacro(2);
    frames(1);
    noErrors();
    ui.wm.close('macroedit');
    ui.wm.close('actions');
    actions.view.cat = 'ja';
    S.macros, S.macro_folders, S.macro_next = savedM, savedF, savedN;
end);

test('HUD elements draw from Ashita\'s settings tables, whose size is a method', function ()
    local wm = ui.wm;
    local hl = require('modules.ui.hudlayout');
    -- Ashita's settings come back as T{} tables: st.size is T's size method when none is stored
    local Tmt = { __index = { size = function (t) return 0; end, count = function () return 0; end } };
    local function T(t) return setmetatable(t, Tmt); end
    local saved = S.windows;
    S.windows = T({ parameters = T({ open = true, x = 100, y = 200 }), hotbar1 = T({ open = true, x = 300, y = 900 }) });
    S.hud_layouts = T({ [1] = T({ parameters = T({ x = 120, y = 220, open = true }) }) });
    S.scale, S.base_step = 1, 0;
    wm.errors = nil;
    frames(1);
    noErrors();
    eq(wm.hudInfo.parameters.began ~= nil, true, 'the bar was placed');
    eq(wm.hudInfo.parameters.err, nil, 'no error');
    eq(wm.hudInfo.hotbar1.s, 1, 'the default size');
    eq(wm.sizeOf('parameters'), 1, 'no size stored: the default');
    eq(hl.use(1), true, 'a saved layout from the file');
    eq(rawget(S.windows.parameters, 'size'), nil, 'no method copied in as a size');
    hl.open(); frames(1); noErrors();
    eq(hl.draft.parameters.size, nil, 'the draft has no size either');
    hl.close();
    S.windows, S.hud_layouts = saved, nil;
end);

test('HUD Layout: drag with the grid, sizes, four layouts, nothing changes until Save', function ()
    local wm = ui.wm;
    local hl = require('modules.ui.hudlayout');
    S.windows.parameters = { open = true, x = 100, y = 200 };
    S.hud_layouts, S.hud_layout, S.scale, S.base_step = nil, nil, 1, 0;
    frames(1);
    eq(wm.baseS, 1, 'auto: the screen\'s height / 1080');
    hl.open();
    eq(hl.on, true, 'open');
    frames(1);
    noErrors();
    -- moving snaps to the 8 px grid and keeps on the screen
    hl.move('parameters', 203, 405, 1920, 1080);
    eq(hl.draft.parameters.x, 200, 'snapped x');
    eq(hl.draft.parameters.y, 408, 'snapped y');
    eq(S.windows.parameters.x, 100, 'not saved: the bar stays where it was');
    hl.move('parameters', 5000, -50, 1920, 1080);
    eq(hl.draft.parameters.x, 1920 - wm.defs.parameters.w, 'kept on the screen (right)');
    eq(hl.draft.parameters.y, 0, 'kept on the screen (top)');
    -- sizes step through FFXIV-like steps, keeping the middle
    eq(hl.step(1.0, 1), 1.1, 'one up');
    eq(hl.step(1.0, -1), 0.9, 'one down');
    eq(hl.step(1.05, -1), 1.0, 'between: down to the next');
    eq(hl.step(2.0, 1), 2.0, 'the biggest stays');
    hl.move('parameters', 400, 400, 1920, 1080);
    hl.resize('parameters', 2.0, 1920, 1080);
    eq(hl.draft.parameters.size, 2.0, 'sized');
    eq(hl.draft.parameters.x, math.floor((400 - wm.defs.parameters.w / 2) / 8 + 0.5) * 8, 'the middle stays put (x), on the grid');
    -- the element is drawn at its own size
    local seen;
    local def = wm.defs.parameters;
    local draw = def.draw;
    def.draw = function (win) seen = { win.s, require('modules.ui.theme').s }; end
    frames(1);
    def.draw = draw;
    eq(seen and seen[1], 2, 'drawn at 200%');
    eq(seen and seen[2], 2, 'widgets draw at its size too');
    -- hiding, Default, Save
    hl.draft.target.open = false;
    hl.save();
    eq(S.windows.parameters.size, 2.0, 'saved: size');
    eq(S.windows.parameters.x, math.floor((400 - wm.defs.parameters.w / 2) / 8 + 0.5) * 8, 'saved: place');
    eq(S.windows.target.open, false, 'saved: hidden');
    eq(S.hud_layout, 1, 'layout 1 in use');
    eq(S.hud_layouts[1].parameters.x, S.windows.parameters.x, 'layout 1 kept');
    -- layout 2: starts as the one shown; saved apart from 1
    hl.pick(2);
    hl.default('parameters');
    eq(hl.draft.parameters.x, nil, 'default: back to where it starts');
    hl.save();
    eq(S.hud_layout, 2, 'layout 2 in use');
    eq(S.hud_layouts[1].parameters.size, 2.0, 'layout 1 untouched');
    eq(S.windows.parameters.size, nil, 'layout 2: default size');
    -- closing with changes asks first; Esc closes the editor, not the bars
    hl.move('parameters', 600, 600, 1920, 1080);
    eq(ui.escape(), true, 'Esc taken');
    eq(hl.on, true, 'unsaved: still open, asking');
    eq(W.menu ~= nil, true, 'the question');
    W.closeMenu();
    hl.close();
    eq(hl.on, false, 'closed');
    eq(S.windows.parameters.x, nil, 'the unsaved move is gone');
    -- outside the editor: /xihq hudlayout 1
    eq(hl.use(1), true, 'layout 1 used');
    eq(S.windows.parameters.size, 2.0, 'its sizes back');
    eq(hl.use(3), false, 'never saved');
    eq(ui.hudLayout(3):find('No HUD layout 3') ~= nil, true, 'says so');
    -- the base step
    S.base_step = 200;
    eq(wm.base(1), 2, "200% = twice 1080p, as XIV's UI scale");
    S.base_step = 0;
    S.windows.target.open = true;
    S.windows.parameters.size = nil;
end);

test('XIHQ Configuration: the run-through pickers list every macro, search them, None pinned; Esc closes', function ()
    local xc = require('modules.ui.windows.xihqconfig');
    local pets = require('modules.ui.pethotbar');
    local realCtx, realJob = xc.ctx, pets.petJob;
    local realClicked = imgui.IsItemClicked;
    local savedM, savedN = S.macros, S.macro_next;
    -- SMN is faked below: with the pet setup marked done, pethotbar.update (when its throttle lets it run)
    -- doesn't make bar 3 your pet bar and open it, which later tests would see
    local u = require('modules.ui.hotbars').S;
    local wasPet = { bars = u.pet_bars, opts = u.pet_opts };
    u.pet_opts = { setup = true };
    S.macros, S.macro_next = {}, nil;
    local names = { 'AF', 'Broken', 'Long', 'Loop', 'LoopA', 'LoopB', 'Many', 'Nest9', 'Pact', 'PR', 'PW', 'Summon', 'T1' };
    local ids = {};
    for _, n in ipairs(names) do
        local id = game.newMacro(game.NO_FOLDER);
        game.macro(id).name, game.macro(id).text = n, '/echo ' .. n;
        ids[n] = id;
    end
    local clickId;
    imgui.IsItemClicked = function (b) return b == 0 and clickId ~= nil and _G.lastButton == clickId; end
    local function click(id) clickId = id; frames(1); clickId = nil; end
    local ok, err = pcall(function ()
        pets.petJob = function () return 'SMN'; end
        xc.ctx = { settings = { ui = S, chat = {}, camera = {} }, save = function () end };
        xc.show(ui.wm, 'Pet Bars');
        frames(2);
        _G.lastIds = {};
        click('##xc_petmove');
        eq(W.drop ~= nil and W.drop.id, '##xc_petmove', 'the list is open');
        eq(#W.drop.items, 1 + #names, 'None and every macro');
        eq(W.drop.items[1].label, 'None', 'None first');
        _G.lastIds = {};
        frames(1);
        local shown = 0;
        for i = 1, 20 do if _G.lastIds['##dd' .. i] then shown = shown + 1; end end
        eq(shown >= 10, true, 'ten rows drawn: ' .. shown);
        -- typing: None and the matches
        W.drop.find[1] = 'oop';
        _G.lastIds = {};
        frames(1);
        eq(_G.lastIds['##dd4'] ~= nil and _G.lastIds['##dd5'] == nil, true, 'None, Loop, LoopA, LoopB');
        -- a row picks it
        click('##dd3');
        eq(require('modules.ui.macrolang').through('SMN', 'move'), ids.LoopA, 'LoopA picked');
        eq(W.drop, nil, 'closed');
        -- Esc closes an open list: XIHQ's Esc, or Esc in its Search field
        click('##xc_petmove');
        eq(W.drop ~= nil, true, 'open again');
        eq(ui.escape(), true, 'Esc taken');
        eq(W.drop, nil, 'Esc closed it');
        click('##xc_petmove');
        local realKey = imgui.IsKeyPressed;
        imgui.IsKeyPressed = function (k) return k == ImGuiKey_Escape; end
        frames(1);
        imgui.IsKeyPressed = realKey;
        eq(W.drop, nil, 'Esc in the Search field closed it');
        -- a padded buffer (NULs after the text) still filters
        click('##xc_petmove');
        W.drop.find[1] = 'oop' .. string.rep(string.char(0), 61);
        _G.lastIds = {};
        frames(1);
        eq(_G.lastIds['##dd4'] ~= nil and _G.lastIds['##dd5'] == nil, true, 'padded: None, Loop, LoopA, LoopB');
        W.drop.find[1] = string.rep(string.char(0), 64);
        _G.lastIds = {};
        frames(1);
        eq(_G.lastIds['##dd10'] ~= nil, true, 'padded empty: all');
        ui.escape();
        require('modules.ui.macrolang').setThrough('SMN', 'move', nil);
    end);
    imgui.IsItemClicked = realClicked;
    pets.petJob = realJob;
    u.pet_bars, u.pet_opts = wasPet.bars, wasPet.opts;
    pets.state.at = -1;
    ui.wm.close('xihqconfig');
    xc.ctx = realCtx;
    S.macros, S.macro_next = savedM, savedN;
    W.drop = nil;
    if not ok then error(err, 0); end
end);

test('HUD Layout: the element is picked from a dropdown, in step with the screen', function ()
    local wm = ui.wm;
    local hl = require('modules.ui.hudlayout');
    local realClicked, realBack = imgui.IsItemClicked, imgui.GetBackgroundDrawList;
    local clickId;
    imgui.IsItemClicked = function (b) return b == 0 and clickId ~= nil and _G.lastButton == clickId; end
    imgui.GetBackgroundDrawList = function () return any; end   -- the grid behind, and the canvas over it
    local function click(id) clickId = id; frames(1); clickId = nil; end
    S.hud_layouts, S.hud_layout = nil, nil;
    local ok, err = pcall(function ()
    hl.open();
    _G.lastIds = {};
    frames(1);
    noErrors();
    eq(_G.lastIds['##hlelem'], true, 'the dropdown is drawn');
    eq(_G.lastIds['##hlgear'] and _G.lastIds['##hlelemgear'], true, 'a gear by the layouts and one by the element');
    eq(_G.lastIds['##lay4'] and _G.lastIds['##hlksystem'] and _G.lastIds['##hlkhotbars'], true, 'layouts 1-4 and the filters');
    eq(_G.lastIds['##hdefall'] and _G.lastIds['##hdef'] and _G.lastIds['##hsave'], true, 'Default All, Default, Save');
    eq(hl.fieldText(), 'Pick an element', 'nothing picked yet');
    click('##hsave');
    eq(S.hud_layouts, nil, 'Save is greyed while nothing has changed');

    -- the list: every element by its name, under its kind; the target's cast bar (drawn on the target bar) left out
    local list, at, heads = hl.choices(), {}, {};
    for i, it in ipairs(list) do if it.head then heads[#heads + 1] = it.head; else at[it.key] = i; end end
    eq(table.concat(heads, ','), 'System,Hotbars,Duty', 'grouped by kind');
    for _, def in ipairs(hl.elements()) do eq(at[def.id] ~= nil, true, 'listed: ' .. def.id); end
    eq(at.targetcast, nil, 'not the cast bar docked on the target');
    eq(at.invgrid, nil, 'not the inventory grid: it goes with the Main Menu');
    eq(at.exp < at.parameters and at.debuffs < at.party and at.minimap < at.menuicons and at.menuicons < at.gil, true,
        'by place: the bottom centre, the top, the corners');
    eq(at.parameters < at.target and at.target < at.party, true, 'the bars first');
    eq(at.party < at.hotbar1 and at.hotbar1 < at.hotbar2, true, 'the hotbars after, by number');
    eq(list[at.hotbar1].label, 'Hotbar 1', 'by display name');

    -- the field opens the list; a row picks the element, as clicking it on the screen does
    click('##hlelem');
    eq(W.drop ~= nil and W.drop.id, '##hlelem', 'the list is open');
    eq(_G.lastIds['##dd' .. at.party], true, 'its rows drawn');
    click('##dd' .. at.party);
    eq(hl.sel, 'party', 'picked from the list');
    eq(W.drop, nil, 'the list closes');
    eq(hl.fieldText(), 'Party List', 'the field says so');
    frames(1);
    noErrors();

    -- clicking an element on the screen puts it in the field
    local x0, y0, x1, y1 = hl.box(wm.defs.hotbar2, 1920, 1080);
    mouse.x, mouse.y = math.floor((x0 + x1) / 2), math.floor((y0 + y1) / 2);
    click('##hudcanvas');
    eq(hl.sel, 'hotbar2', 'picked on the screen');
    eq(hl.fieldText(), 'Hotbar 2', 'the field follows');
    click('##hlelem');
    eq(W.drop and W.drop.current, 'hotbar2', 'and the list marks it');
    eq(ui.escape(), true, 'Esc taken');
    eq(W.drop, nil, 'Esc closes the list first');
    eq(hl.on, true, 'the editor stays');

    -- its controls work on it: size, shown, the gear
    click('##hsize2');
    eq(hl.draft.hotbar2.size, 1.1, 'one size up');
    click('##hshow');
    eq(hl.draft.hotbar2.open, false, 'hidden');
    local hid = hl.choices()[at.hotbar2];
    eq(hid.key == 'hotbar2' and hid.dim and hid.note, 'hidden', 'greyed in the list, still there');
    click('##hlelemgear');
    eq(W.menu and W.menu.title, 'Hotbar 2', "the gear: the element's own menu");
    W.closeMenu();
    eq(hl.dirty, true, 'changed');

    -- the filters: hotbars unticked leave the list and the screen, and the one picked goes
    click('##hlkhotbars');
    eq(hl.filter.hotbars, false, 'hotbars filtered out');
    eq(hl.sel, nil, 'the hotbar is no longer picked');
    for _, it in ipairs(hl.choices()) do eq(it.head ~= 'Hotbars' and it.key ~= 'hotbar1', true, 'no hotbars listed'); end
    click('##hudcanvas');
    eq(hl.sel ~= 'hotbar2', true, 'nor picked on the screen');
    hl.setFilter('hotbars', true);

    -- closing the editor closes an open list
    click('##hlelem');
    eq(W.drop ~= nil, true, 'open again');
    hl.close();
    frames(1);
    eq(W.drop, nil, 'gone with the editor');
    noErrors();
    end);
    imgui.IsItemClicked, imgui.GetBackgroundDrawList = realClicked, realBack;
    mouse.x, mouse.y = 0, 0;
    hl.close(); W.closeDrop(); W.closeMenu();
    hl.filter.hotbars = true;
    S.hud_layouts, S.hud_layout = nil, nil;
    if not ok then error(err, 0); end
end);

test('HUD Layout: Default puts an element home; homes fit any screen and size; Default All asks', function ()
    local wm = ui.wm;
    local hl = require('modules.ui.hudlayout');
    local realIO, realClicked = imgui.GetIO, imgui.IsItemClicked;
    local io = { DisplaySize = { x = 1920, y = 1080 }, WantCaptureMouse = false, WantTextInput = false };
    local keep = {};
    for _, id in ipairs({ 'parameters', 'party', 'menubar', 'hotbar1', 'hotbar2', 'hotbar3', 'hotbar4' }) do
        local st = wm.state(id);
        keep[id] = { rawget(st, 'x'), rawget(st, 'y'), rawget(st, 'size'), rawget(st, 'open') };
        st.x, st.y, st.size = nil, nil, nil;
    end
    local keepScale = S.scale;
    local clickId;
    local ok, err = pcall(function ()
    rawset(imgui, 'GetIO', function () return io; end);
    imgui.IsItemClicked = function (b) return b == 0 and clickId ~= nil and _G.lastButton == clickId; end
    S.windows.hotbar1.open, S.windows.hotbar2.open, S.windows.hotbar3.open, S.windows.hotbar4.open = true, true, false, true;
    S.hud_layouts, S.hud_layout, S.scale, S.base_step = nil, nil, 1, 0;

    -- the homes at 1080p, by each element's place on the screen; the hotbars centred and piled from the bottom
    local function home(id, sw, sh)
        local s = wm.baseS * (wm.ownSize(S.windows[id]) or S.scale);
        local x, y = wm.hudHome(wm.defs[id], s, sw, sh);
        local w, h = wm.hudBox(wm.defs[id], s);
        return x, y, w, h;
    end
    local function check(sw, sh, what)
        frames(1);
        noErrors();
        local k, G = wm.baseS * S.scale, wm.PILE_GAP;   -- the pile's gaps grow with the base and default sizes
        local m, g = wm.HOME_MARGIN * k, wm.STACK_GAP * k;
        -- from the bottom, centred: the EXP bar, HP / MP / TP, then the hotbars shown
        local ex, ey, ew, eh = home('exp', sw, sh);
        eq(math.abs(ex + ew / 2 - sw / 2) <= 1, true, what .. ': the EXP bar centred');
        eq(math.abs(ey + eh - (sh - m)) <= 1, true, what .. ': the EXP bar at the bottom');
        local px, py, pw, ph = home('parameters', sw, sh);
        eq(math.abs(px + pw / 2 - sw / 2) <= 1, true, what .. ': HP/MP/TP centred');
        eq(math.abs(py + ph - (ey - G.parameters * k)) <= 1, true, what .. ': HP/MP/TP just above the EXP bar');
        local tx, ty0, tw = home('ticks', sw, sh);
        eq(math.abs(tx + tw - (px - 8 * k)) <= 1 and math.abs(ty0 - py) <= 1, true, what .. ': tick timers left of HP, level with it');
        local x1, y1, w1, h1 = home('hotbar1', sw, sh);
        local x2, y2, w2, h2 = home('hotbar2', sw, sh);
        local _, y4, _, h4 = home('hotbar4', sw, sh);
        local _, y3, _, h3 = home('hotbar3', sw, sh);
        eq(math.abs(x1 + w1 / 2 - sw / 2) <= 1 and math.abs(x2 + w2 / 2 - sw / 2) <= 1, true, what .. ': hotbars centred');
        eq(math.abs(y1 + h1 - (py - G.firstBar * k)) <= 1, true, what .. ': hotbar 1 above HP/MP/TP');
        eq(math.abs(y2 + h2 - (y1 - G.bar * k)) <= 1, true, what .. ': hotbar 2 above it');
        eq(math.abs(y4 + h4 - (y2 - G.bar * k)) <= 1, true, what .. ': then hotbar 4 (3 is hidden)');
        local _, cy, _, ch = home('castbar', sw, sh);
        eq(math.abs(cy + ch - (y4 - g - 10 * k)) <= 1, true, what .. ': the cast bar above the hotbars shown');
        eq(y3 + h3 <= cy - G.firstBar * k + 1, true, what .. ': the hidden hotbar above them all');
        eq(y3 >= 0, true, what .. ': still on the screen');
        local mx, my, mw, mh = home('menubar', sw, sh);
        eq(math.abs(mx + mw - 0.985 * sw) <= 1 and math.abs(my + mh - 0.975 * sh) <= 1, true, what .. ': menu bar by its bottom right');
        eq(my + mh <= sh, true, what .. ': on the screen');
        local qx, qy = home('party', sw, sh);
        eq(math.abs(qx - 0.022 * sw) <= 1 and math.abs(qy - 0.096 * sh) <= 1, true, what .. ': party list by its top left');
        -- top centre: buffs and debuffs side by side over the target bar
        local bx, by, bw, bh = home('buffs', sw, sh);
        local dx, dy, dw, dh = home('debuffs', sw, sh);
        local _, ty = home('target', sw, sh);
        eq(math.abs(bx + bw - 0.495 * sw) <= 1 and math.abs(dx - 0.505 * sw) <= 1, true, what .. ': buffs left of the middle, debuffs right of it');
        eq(bx + bw < dx, true, what .. ': side by side');
        eq(by + bh <= ty and dy + dh <= ty, true, what .. ': over the target bar');
        -- drawn there, and nothing stored: the home follows the screen
        eq(wm.hudInfo.hotbar1.x == x1 and wm.hudInfo.hotbar1.y == y1, true, what .. ': drawn at its home');
        eq(rawget(S.windows.hotbar1, 'x'), nil, what .. ': its place not stored');
    end
    check(1920, 1080, '1080p');
    io.DisplaySize, S.base_step = { x = 3840, y = 2160 }, 200;
    check(3840, 2160, '4K');
    eq(wm.baseS, 2, '4K: twice the base size');
    S.scale = 1.4;
    check(3840, 2160, '4K at 140%');
    io.DisplaySize, S.base_step = { x = 2560, y = 1080 }, 0;
    S.scale = 0.8;
    check(2560, 1080, 'ultrawide at 80%');
    -- XIV's default layout at the sizes it was measured at: 4K, UI 150%, HUD 80%
    io.DisplaySize, S.base_step, S.scale = { x = 3840, y = 2160 }, 150, 0.8;
    frames(1);
    do
        local _, ey, _, eh = home('exp', 3840, 2160);
        local _, py, _, ph = home('parameters', 3840, 2160);
        local _, y1, w1, h1 = home('hotbar1', 3840, 2160);
        local _, y2, _, h2 = home('hotbar2', 3840, 2160);
        eq(math.abs(ey + eh - 0.975 * 2160) <= 2, true, 'XIV: the EXP bar 2.5% up');
        eq(math.abs(py + ph - (ey - 0.006 * 2160)) <= 2, true, 'XIV: HP / MP / TP 0.6% over it');
        eq(math.abs(y1 + h1 - (py - 0.041 * 2160)) <= 2, true, 'XIV: hotbar 1 4.1% over that');
        eq(math.abs(y2 + h2 - (y1 - 0.035 * 2160)) <= 2, true, 'XIV: 3.5% between hotbars');
        eq(math.abs(w1 / 3840 - 0.21) < 0.015, true, 'XIV: hotbar 1 about 21% of the screen across');
    end
    io.DisplaySize, S.scale, S.base_step = { x = 1920, y = 1080 }, 1, 0;
    frames(1);

    -- in HUD Layout: moved, then Default puts it home (centred on the stack), in the draft only
    hl.open();
    hl.resize('hotbar1', 1.4, 1920, 1080);
    hl.move('hotbar1', 40, 200, 1920, 1080);
    hl.move('party', 904, 504, 1920, 1080);   -- on the grid
    hl.save();
    eq(S.hud_layouts[1].hotbar1.x, 40, 'layout 1 saved with the hotbar moved');
    eq(S.windows.hotbar1.x, 40, 'and in use');
    hl.choose('hotbar1');
    clickId = '##hdef'; frames(1); clickId = nil;
    eq(hl.draft.hotbar1.x == nil and hl.draft.hotbar1.size == nil, true, 'Default: no place, no size of its own');
    local x0, y0, x1, y1 = hl.box(wm.defs.hotbar1, 1920, 1080);
    local _, py0 = hl.box(wm.defs.parameters, 1920, 1080);
    eq(math.abs((x0 + x1) / 2 - 960) <= 1 and math.abs(y1 - (py0 - wm.PILE_GAP.firstBar)) <= 1, true, 'back centred, over HP / MP / TP');
    eq(S.hud_layouts[1].hotbar1.x, 40, 'the saved layout untouched');
    eq(S.windows.hotbar1.x, 40, 'the screen untouched until Save');

    -- Default All asks first
    clickId = '##hdefall'; frames(1); clickId = nil;
    eq(W.menu ~= nil and W.menu.title:find('default') ~= nil, true, 'Default All asks');
    eq(hl.draft.party.x, 904, 'nothing yet');
    W.menu.items[2][2]();   -- Cancel
    W.closeMenu();
    eq(hl.draft.party.x, 904, 'cancelled: still there');
    hl.askDefaultAll();
    W.menu.items[1][2]();   -- Default All
    W.closeMenu();
    for _, def in ipairs(hl.elements()) do
        if not def.external then eq(hl.draft[def.id].x, nil, 'home: ' .. def.id); end   -- (the chat: given its home)
    end
    eq(S.hud_layouts[1].party.x, 904, 'the saved layout untouched');
    eq(S.windows.party.x, 904, 'the screen too');
    -- Save: in use and in the layout, homes that follow the screen
    hl.save();
    hl.close();
    eq(S.windows.hotbar1.x == nil and S.windows.party.x == nil, true, 'saved: no places stored');
    eq(S.hud_layouts[1].hotbar1.x, nil, 'layout 1 saved at its homes');
    io.DisplaySize, S.base_step = { x = 3840, y = 2160 }, 200;
    frames(1);
    local hx, hy = home('hotbar1', 3840, 2160);
    eq(wm.hudInfo.hotbar1.x == hx and wm.hudInfo.hotbar1.y == hy, true, 'at 4K: at its 4K home');
    end);
    rawset(imgui, 'GetIO', realIO);
    imgui.IsItemClicked = realClicked;
    W.closeMenu();
    hl.close();
    for id, v in pairs(keep) do
        local st = wm.state(id);
        st.x, st.y, st.size, st.open = v[1], v[2], v[3], v[4];
    end
    S.scale, S.hud_layouts, S.hud_layout, S.base_step = keepScale, nil, nil, 0;
    S.placed_base, S.placed_scale, S.placed_sw, S.placed_sh = nil, nil, nil, nil;
    frames(1);
    if not ok then error(err, 0); end
end);

test('sizes: a size dragged moves the HUD live and settles once; the chat is sized and placed with the HUD', function ()
    local wm = ui.wm;
    local hl = require('modules.ui.hudlayout');
    local theme = require('modules.ui.theme');
    local party, chatSt = wm.state('party'), wm.state('chat');
    local keep = { rawget(party, 'x'), rawget(party, 'y'), rawget(party, 'size'), rawget(chatSt, 'size'), S.scale };
    local realChat = package.loaded['modules.chat.init'];
    local ok, err = pcall(function ()
    S.scale, S.base_step, S.hud_layouts, S.hud_layout = 1, 0, nil, nil;
    party.x, party.y, party.size = 900, 500, nil;   -- placed in the middle third
    S.placed_base, S.placed_scale, S.placed_sw, S.placed_sh = nil, nil, nil, nil;
    frames(2);
    eq(S.placed_scale, 1, 'noted at 100%');

    -- the default size dragged: each tick the HUD follows, nothing stored, windows keep their size
    for _, v in ipairs({ 1.1, 1.25, 1.4, 1.3, 1.5 }) do
        S.scale = v;
        wm.holdSize();   -- the slider, held
        frames(1);
        noErrors();
        eq(rawget(party, 'x'), 900, v .. ': its place not stored while dragged');
        local w = wm.hudBox(wm.defs.party, v);
        eq(math.abs(wm.hudInfo.party.x - (1150 - w / 2)) <= 1, true, v .. ': drawn live, its centre kept');
        eq(theme.s, 1, v .. ': windows (the slider among them) keep their size');
        eq(S.placed_scale, 1, v .. ': not settled yet');
    end
    -- let go: settles once, from where it was placed (no steps built up)
    frames(2);
    local w = wm.hudBox(wm.defs.party, 1.5);
    eq(math.abs(party.x - (1150 - w / 2)) <= 1, true, 'settled where it was drawn');
    eq(S.placed_scale, 1.5, 'settled at 150%');
    eq(theme.s, 1.5, 'windows at the new size');

    -- the chat: a HUD element of its own, drawn by the chat itself
    eq(wm.defs.chat ~= nil and wm.defs.chat.hud, true, 'the chat is a HUD element');
    eq(wm.hudInfo.chat, nil, 'wm never draws it');
    local listed;
    for _, it in ipairs(hl.choices()) do if it.key == 'chat' then listed = it.label; end end
    eq(listed, 'Chat', 'in HUD Layout\'s list');
    eq(wm.chatSize(1, true), 1.5, 'the default size');
    S.base_step = 200;
    eq(wm.chatSize(1, true), 3, 'times the base size');
    S.base_step = 0;
    eq(wm.chatSize(2, true), 3, 'or the screen, on Auto');
    eq(wm.chatSize(2, false), 1.5, 'not when it doesn\'t grow with the screen');

    -- sized and moved in HUD Layout (a stand-in for the chat's window)
    local moved;
    package.loaded['modules.chat.init'] = {
        box = function () return { x = 20, y = 600, w = 600, h = 300 }; end,
        placeAt = function (b) moved = b; end,
    };
    hl.open();
    hl.choose('chat');
    _G.lastIds = {};
    frames(1);
    noErrors();
    eq(_G.lastIds['##hshow'], nil, 'no Shown: the chat\'s own settings turn it off');
    local x0, y0, x1, y1 = hl.box(wm.defs.chat, 1920, 1080);
    eq(x0 == 20 and y1 == 900 and x1 - x0 == 600, true, 'its own box');
    hl.resize('chat', 1.6, 1920, 1080);
    x0, y0, x1, y1 = hl.box(wm.defs.chat, 1920, 1080);
    eq(math.abs((x1 - x0) - 640) <= 1, true, 'the box grows with its size');
    hl.move('chat', 400, 400, 1920, 1080);
    hl.save();
    eq(rawget(chatSt, 'size'), 1.6, 'its size saved');
    eq(rawget(chatSt, 'x'), nil, 'its place is the chat\'s own');
    eq(moved and moved.x == 400 and moved.y == 400, true, 'moved there');
    eq(wm.chatSize(1, true), 1.6, 'the chat is told its size');
    -- Default: the default size, at its home (bottom left, as XIV's)
    hl.default('chat');
    local p = hl.draft.chat;
    eq(p.size, nil, 'default size');
    eq(p.x, 19, '1% in from the left edge');
    x0, y0, x1, y1 = hl.box(wm.defs.chat, 1920, 1080);
    eq(math.abs(y1 - 0.99 * 1080) <= 1, true, 'its bottom 1% up');
    local s1 = wm.baseS * (S.scale or 1);
    eq(math.abs((x1 - x0) - 480 * s1) <= 1 and math.abs((y1 - y0) - 240 * s1) <= 1, true,
        'the default window size, not the one it was: ' .. (x1 - x0) .. 'x' .. (y1 - y0));
    moved = nil;
    hl.save();
    eq(moved and moved.w == math.floor(480 * s1 + 0.5) and moved.h == math.floor(240 * s1 + 0.5), true,
        'Save puts the window back at the default size');
    eq(hl.draft.chat.boxDefault, nil, 'once');
    eq(S.hud_layouts[hl.layout].chat.boxDefault, nil, 'not kept in the layout');
    moved = nil;
    hl.apply(S.hud_layouts[hl.layout]);
    eq(moved and moved.w, nil, 'the layout used again: its place, the size left as it is');
    hl.close();
    end);
    package.loaded['modules.chat.init'] = realChat;
    hl.close();
    party.x, party.y, party.size, chatSt.size, S.scale = keep[1], keep[2], keep[3], keep[4], keep[5];
    S.base_step, S.hud_layouts, S.hud_layout = 0, nil, nil;
    S.placed_base, S.placed_scale, S.placed_sw, S.placed_sh = nil, nil, nil, nil;
    frames(1);
    if not ok then error(err, 0); end
end);

test('the FFXIV pieces: tabs, joined buttons, tick boxes, headings, labels, counters, empty text', function ()
    local W = require('modules.ui.widgets');
    local dl = imgui.GetWindowDrawList();
    _G.lastIds = {};
    eq(W.tabs('##t', { 'Attributes', 'Profile', 'Classes/Jobs' }, 2, 600), 2, 'tabs keep the chosen one');
    eq(_G.lastIds['##t3'], true, 'each tab is a button');
    eq(W.segmented('##sg', { 'Tiles', 'List' }, 1, 120), 1, 'joined buttons keep the chosen one');
    eq(W.toggle('##tk', 'Hide equipped', true), true, 'tick box keeps its value');
    eq(W.headingAt(dl, 0, 100, 300, 'Attributes', 'figure'), 128, 'heading: the next line under its rule');
    eq(W.headingAt(dl, 0, 100, 300, 'Plain', false), 128, 'heading without a mark');
    for name, mark in pairs(W.MARKS) do mark(dl, 10, 10, 6, 0); end
    W.label(dl, 0, 0, 'NAME');
    W.counter(dl, 100, 0, '3/80');
    W.empty(dl, 50, 50, 'You have no gear sets saved.');
    -- the Actions window's display modes both draw
    ui.wm.open('actions');
    frames(1);
    noErrors();
    ui.wm.close('actions');
end);


-- ---------------------------------------------------------------- Synthesis, Party, Search, Bazaar, Trade

local function sentPackets(fn)
    local pkt = require('modules.ui.pkt');
    local out = {};
    pkt.out = function (id, t) out[#out + 1] = { id = id, t = t }; end
    local ok, err = pcall(fn, out);
    pkt.out = nil;
    if not ok then error(err, 2); end
    return out;
end
local function le(t, o, n)
    local v = 0;
    for k = n - 1, 0, -1 do v = v * 256 + (t[o + k + 1] or 0); end
    return v;
end
-- a packet the server sends: id, size, { [offset] = { value, bytes } }
local function inbound(id, size, fields)
    local t = {};
    for i = 1, size do t[i] = 0; end
    t[1] = id % 256;
    for o, f in pairs(fields) do
        local v = f[1];
        if type(v) == 'string' then
            for k = 1, #v do t[o + k] = v:byte(k); end
        else
            for k = 0, f[2] - 1 do t[o + k + 1] = math.floor(v / 256 ^ k) % 256; end
        end
    end
    return { id = id, data = require('modules.ui.pkt').bytes(t), blocked = false };
end

test('pkt: headers carry the id and the size in 4-byte units', function ()
    local pkt = require('modules.ui.pkt');
    local t = pkt.new(0x096, 0x24);
    eq(#t, 0x24); eq(t[1], 0x96); eq(t[2], 0x12, '9 units shifted up one');
    t = pkt.new(0x10A, 0x0C);
    eq(t[1], 0x0A); eq(t[2], 0x07, 'the 9th bit and 3 units');
    pkt.u32(t, 4, 0x12345678);
    eq(t[5], 0x78); eq(t[8], 0x12);
    local s = pkt.bytes(t);
    eq(pkt.r32(s, 4), 0x12345678); eq(pkt.r16(s, 4), 0x5678);
    eq(pkt.str('\0\0Abc\0zz', 2, 6), 'Abc', 'a name stops at its zero');
end);

test('synthesis: the bench from the Inventory, the request (0x096), results and repeats', function ()
    local synth = require('modules.ui.synth');
    local realBag, realNow, realId, realData = synth.bag, synth.now, synth.myServerId, synth.data;
    local clock = 100;
    synth.now = function () return clock; end
    synth.myServerId = function () return 1000; end
    synth.state, synth.repeats, synth.nextAt, synth.result = nil, 0, nil, nil;
    -- a fire crystal (4096), 2 of item 640 in two stacks, 1 of 1000
    synth.bag = function (b)
        if b ~= 0 then return {}; end
        return { { id = 4096, index = 3, count = 5 }, { id = 640, index = 7, count = 1 }, { id = 640, index = 9, count = 4 },
            { id = 1000, index = 4, count = 1 } };
    end
    -- craftzilla's rows: { id, keyitem, crafts, crystal, ingredients, results, counts }
    local r = { 1, 0, { { 1, 10 } }, 4096, { 1000, 640, 640 }, { 650, 651, 652, 653 }, { 1, 1, 1, 1 } };
    synth.data = { recipes = { r, { 2, 0, { { 7, 5 } }, 4096, { 999 }, { 4500, 0, 0, 0 }, { 1 } } } };
    local b, short = synth.bench(r);
    eq(short, nil, 'all there');
    eq(b.crystal.index, 3); eq(#b.items, 3);
    local t = synth.packet(b);
    eq(#t, 0x24); eq(t[1], 0x96);
    eq(le(t, 0x06, 2), 4096, 'crystal'); eq(t[0x08 + 1], 3, 'crystal index'); eq(t[0x09 + 1], 3, 'three units');
    eq(le(t, 0x0A, 2), 640, 'sorted by id'); eq(le(t, 0x0C, 2), 640); eq(le(t, 0x0E, 2), 1000);
    eq(t[0x1A + 1], 7, 'first stack first'); eq(t[0x1B + 1], 9, 'then the next stack'); eq(t[0x1C + 1], 4);
    eq(t[0x04 + 1], ((4096 + 3) * (640 + 7) * (3 + 5)) % 0x7F, 'the check number');
    eq(synth.hash(6506, { { id = 1 } }), ((6506 - 2410 + 3) * 8 * 6) % 0x7F, 'HQ crystals count as their plain ones');
    -- short of something: nothing sent, and what is missing said
    local _, miss = synth.bench(synth.data.recipes[2]);
    eq(miss[999], 1, 'missing 999');
    local out = sentPackets(function () eq(synth.start(synth.data.recipes[2]), false, 'not started'); end);
    eq(#out, 0, 'nothing sent');
    -- made twice: the animation, the result, three seconds, again
    out = sentPackets(function ()
        eq(synth.start(r, 1), true, 'started');
        eq(synth.start(r), false, 'one at a time');
        synth.packet_in(inbound(0x030, 0x20, { [4] = { 1000, 4 } }));
        eq(synth.state, 'working', 'the animation');
        synth.packet_out({ id = 0x059 });
        synth.packet_in(inbound(0x06F, 0x38, { [4] = { 0, 1 }, [6] = { 1, 1 }, [8] = { 651, 2 } }));
        eq(synth.state, nil, 'done');
        eq(synth.result.ok, true); eq(synth.result.text:find('High quality') ~= nil, true, 'an HQ result says so');
        synth.tick(); eq(#synth.result.text > 0, true);
        clock = clock + 3.5; synth.tick();
        eq(synth.state, 'sent', 'the repeat went');
        eq(synth.repeats, 0, 'none left after it');
    end);
    eq(#out, 2, 'two requests'); eq(out[2].id, 0x096);
    -- the game never sent 0x059: XIHQ does, 25 s after the animation began
    out = sentPackets(function ()
        synth.packet_in(inbound(0x030, 0x20, { [4] = { 1000, 4 } }));
        clock = clock + 10; synth.tick();
        clock = clock + 20; synth.tick();
        synth.tick();
    end);
    eq(#out, 1, 'one 0x059'); eq(out[1].id, 0x059); eq(#out[1].t, 0x10);
    -- a failure that isn't plain stops repeats
    synth.repeats = 4;
    synth.packet_in(inbound(0x06F, 0x38, { [4] = { 6, 1 } }));
    eq(synth.repeats, 0, 'beyond skill: stop'); eq(synth.result.ok, false);
    -- a request the server never answered is let go
    out = sentPackets(function () synth.start(r); end);
    clock = clock + 11; synth.tick();
    eq(synth.state, nil, 'let go');
    -- recipes listed by craft and searched
    eq(#synth.listNow(nil, ''), 2, 'all'); eq(#synth.listNow(1, ''), 1, 'smithing');
    eq(synth.mainOf(r), 1);
    -- the window draws, a recipe chosen or not, and without recipes
    local sw = require('modules.ui.windows.synth');
    ui.wm.open('synth'); frames(2); noErrors();
    sw.V.pick = r; frames(2); noErrors();
    sw.V.craft = 1; frames(1); noErrors();
    synth.data = false; frames(1); noErrors();
    sw.V.pick, sw.V.craft = nil, nil;
    ui.wm.close('synth');
    synth.bag, synth.now, synth.myServerId, synth.data = realBag, realNow, realId, realData;
    synth.state, synth.repeats, synth.nextAt = nil, 0, nil;
end);

test('Party Members: invite by name, trusts called, both pages draw; in the main menu, not the bar', function ()
    local mw = require('modules.ui.windows.members');
    eq(mw.invite('  '), false, 'no name');
    eq(mw.invite(' Pal '), true); eq(sent[#sent], '/pcmd add "Pal"', 'invite');
    mw.callTrust({ name = 'Shantotto' }); eq(sent[#sent], '/ma "Shantotto" <me>', 'trust');
    local realT = mw.trustSpells;
    mw.trustSpells = function () return { { id = 896, name = 'Shantotto' } }; end
    ui.wm.open('members');
    for n = 1, 2 do mw.V.tab = n; frames(2); noErrors(); end
    mw.V.tab = 1;
    frames(1);
    -- what can't be done is greyed out, with why
    eq(mw.why ~= nil, true, 'the party page drew');
    local alone = #require('modules.ui.game').party() <= 1;
    eq(mw.why.leave, alone and 'You are not in a party.' or nil, 'Leave party');
    if alone then eq(mw.why.disband, 'You are not in a party.', 'Disband'); end
    ui.wm.close('members');
    mw.trustSpells = realT;
    local hud = require('modules.ui.windows.hud');
    local onBar, inMenu = 0, {};
    for _, b in ipairs(hud.MENU) do
        inMenu[b.id] = true;
        if b.bar ~= false then onBar = onBar + 1; end
        eq(type(hud.GLYPH[b.id]), 'function', 'a glyph for ' .. b.id);
    end
    for _, id in ipairs({ 'members', 'synth', 'social', 'bazaar' }) do
        eq(inMenu[id], true, id .. ' in the menu'); eq(ui.wm.defs[id] ~= nil, true, id .. ' registered');
    end
    eq(inMenu.ptrade, nil, 'no Trade: a trade shows its window by itself');
    eq(hud.barCount(), onBar, 'the bar counts its own');
    eq(hud.barCount() < #hud.MENU, true, 'the new ones stay off the bar');
end);

test('Social: every tab and the Search window drawn; search results, the blacklist, the comment box', function ()
    local social = require('modules.ui.social');
    local sw = require('modules.ui.windows.social');
    eq(ui.wm.defs.social ~= nil and ui.wm.defs.searchcond ~= nil, true, 'registered');
    local realSend = social.send;
    social.send = function () end;
    social.res = { busy = false, total = 120, items = {
        { name = 'Pal', zone = 230, mjob = 3, mlvl = 30, sjob = 4, slvl = 15, race = 6, nation = 2, rank = 4, lang = 2,
          flags = 0x8000 + 0x0010, id = 7, comment = 0x11 },
        { name = 'Ayame', flags = 0x4000, anon = true, zone = 231, lang = 1 } } };
    social.black.list, social.black.got = { { id = 1, name = 'Bob' } }, true;
    for tab = 1, 4 do sw.V.tab = tab; ui.wm.open('social'); frames(2); noErrors(); end
    sw.V.view = 2; frames(2); noErrors(); sw.V.view = 1;
    sw.V.comment.open = true; frames(2); noErrors(); sw.V.comment.open = false;
    sw.V.f.text[1] = 'zzz'; frames(1); noErrors(); sw.V.f.text[1] = '';
    ui.wm.close('social');
    for _, where in ipairs({ 'world', 'here', 'region' }) do
        social.cond.where = where;
        ui.wm.open('searchcond'); frames(2); noErrors(); ui.wm.close('searchcond');
    end
    social.cond = social.defaults();
    sw.V.tab = 4; ui.wm.open('social');
    social.res = { busy = true, items = {}, total = 0 }; frames(1); noErrors();
    social.res = { busy = false, err = 'no answer', items = {}, total = 0 }; frames(1); noErrors();
    social.res = nil; frames(1); noErrors();
    ui.wm.close('social');
    -- opened at a tab (the main menu's entries, /blacklist, the game's own menus closed)
    local opened = sentPackets(function () sw.openAt('black'); end);
    eq(sw.V.tab, 3, 'the Blacklist tab'); eq(ui.wm.isOpen('social'), true, 'open');
    eq(#opened <= 1, true, 'at most one ask for the list');
    sw.openAt('comment'); eq(sw.V.tab, 4, 'comment: Player Search'); eq(sw.V.comment.open, true, 'the comment box');
    sw.V.comment.open = false;
    ui.wm.close('social');
    social.send = realSend;
    social.res = nil;
    social.black.list, social.black.got = {}, false;
end);

test('Social: the Friend List tab draws the list from memory (status, job, area), filters, empty cases', function ()
    local sw = require('modules.ui.windows.social');
    local friends = require('modules.ui.friends');
    local W = require('modules.ui.widgets');
    local realList, realText, realCentre = friends.list, W.text, W.textCentre;
    local drawn = {};
    W.text = function (dl, x, y, t, ...) drawn[#drawn + 1] = tostring(t); return realText(dl, x, y, t, ...); end
    W.textCentre = function (dl, x, y, t, ...) drawn[#drawn + 1] = tostring(t); return realCentre(dl, x, y, t, ...); end
    local function has(t) for _, d in ipairs(drawn) do if d == t then return true; end end return false; end
    local list = {
        { name = 'Petpal', online = false },
        { name = 'Nyanell', online = true, mjob = 6, mlvl = 30, sjob = 13, slvl = 15, zone = 246, race = 7 },
    };
    friends.list = function () return list; end
    sw.V.tab = 2; ui.wm.open('social'); frames(2); noErrors();
    eq(has('Petpal') and has('Nyanell'), true, 'both names');
    eq(has('Online') and has('Offline'), true, 'their status');
    eq(has('THF30/NIN15'), true, 'the online one\'s jobs');
    sw.V.friends.online = true; drawn = {}; frames(1); noErrors();
    eq(has('Petpal'), false, 'online only: Petpal hidden');
    sw.V.friends.online = false;
    list = {}; drawn = {}; frames(1); noErrors();
    eq(has('Nobody on your friend list.'), true, 'none');
    list = nil; drawn = {}; frames(1); noErrors();
    eq(has("XI:HQ can't read the friend list."), true, 'not found');
    ui.wm.close('social');
    friends.list, W.text, W.textCentre = realList, realText, realCentre;
    sw.V.tab = 4;
end);

test('Friends: Add to / Remove from Friend List on a player menu; Remove only where XIHQ can (XI Forever)', function ()
    local interact = require('modules.ui.interact');
    local friends = require('modules.ui.friends');
    local W = require('modules.ui.widgets');
    local real = { friend = friends.friend, can = friends.canRemove, add = friends.add, remove = friends.remove };
    local isFriend, can, did = nil, false, {};
    friends.friend = function (n) return isFriend and { name = n, account = 1002 } or nil; end
    friends.canRemove = function () return can; end
    friends.add = function (n) did[#did + 1] = 'add ' .. n; end
    friends.remove = function (e) did[#did + 1] = 'remove ' .. e.name; end
    local function labels()
        W.menu = nil;
        eq(interact.menu(0, { slot = 1, name = 'Faraway', index = 0 }), true, 'a menu');
        local l = {};
        for _, it in ipairs(W.menu.items) do l[it[1]] = it; end
        return l;
    end
    local l = labels();
    eq(l['Remove from Friend List'], nil, 'not a friend: no Remove');
    l['Add to Friend List'][2](); eq(did[1], 'add Faraway', 'Add');
    isFriend = true; l = labels();
    eq(l['Add to Friend List'] == nil and l['Remove from Friend List'] == nil, true, 'a friend, retail or unsure: neither');
    can = true; l = labels();
    l['Remove from Friend List'][2](); eq(did[2], 'remove Faraway', 'XI Forever: Remove');
    W.menu = nil;
    friends.friend, friends.canRemove, friends.add, friends.remove = real.friend, real.can, real.add, real.remove;
end);

test("Social: the Friend List's note where XIHQ can't remove a friend, none where it can; clear of the count", function ()
    local sw = require('modules.ui.windows.social');
    local friends = require('modules.ui.friends');
    local W = require('modules.ui.widgets');
    local realList, realCan, realText, realRight = friends.list, friends.canRemove, W.text, W.textRight;
    local note, online;
    W.text = function (dl, x, y, t, c, size, ...)
        if t == friends.NOTE then note = { x, x + W.measure(t, size or 14) }; end
        return realText(dl, x, y, t, c, size, ...);
    end
    W.textRight = function (dl, x, y, t, c, size, ...)
        if t == 'Online' then online = x - W.measure(t, size or 14); end
        return realRight(dl, x, y, t, c, size, ...);
    end
    friends.list = function () return { { name = 'Nyanell', online = true } }; end
    friends.canRemove = function () return false; end
    sw.V.tab = 2; ui.wm.open('social'); frames(2); noErrors();
    eq(note ~= nil, true, 'the note');
    eq(note[2] <= online, true, ('note ends %.1f, "Online" starts %.1f'):format(note[2], online));
    friends.canRemove = function () return true; end
    note = nil; frames(1); noErrors();
    eq(note, nil, 'XI Forever: no note');
    ui.wm.close('social');
    friends.list, friends.canRemove, W.text, W.textRight = realList, realCan, realText, realRight;
    sw.V.tab = 4;
end);

test('Social: the footer counts stay clear of their notes (Player Search "Up to 40 shown.", Friend List "Online")', function ()
    local social = require('modules.ui.social');
    local sw = require('modules.ui.windows.social');
    local W = require('modules.ui.widgets');
    local realCounter, realRight, realAuto = W.counter, W.textRight, social.autoSearch;
    local box = {};
    W.counter = function (dl, x, y, t, size, ...)
        box.count = { x - W.measure(t, size or 15, 'counter'), x };
        return realCounter(dl, x, y, t, size, ...);
    end
    W.textRight = function (dl, x, y, t, ...)
        if t == 'Up to 40 shown.' or t == 'Online' then box.note = { x - W.measure(t, select(2, ...), select(3, ...)), x }; end
        return realRight(dl, x, y, t, ...);
    end
    social.autoSearch = function () end;
    local items = {};
    for k = 1, 40 do items[k] = { name = 'P' .. k, zone = 230, flags = 0 }; end
    social.res = { busy = false, total = 105, items = items, at = 0, cond = social.cond };
    sw.V.tab, sw.V.view = 4, 1;
    ui.wm.open('social'); frames(2); noErrors();
    eq(box.count ~= nil and box.note ~= nil, true, 'both drawn');
    eq(box.note[2] <= box.count[1], true, ('note ends %.1f, count starts %.1f'):format(box.note[2], box.count[1]));
    local friends = require('modules.ui.friends');
    local realList = friends.list;
    friends.list = function () return { { name = 'Nyanell', online = true } }; end
    box = {}; sw.V.tab = 2; frames(2); noErrors();
    eq(box.note[2] <= box.count[1], true, 'Friend List: "Online" clear of the count');
    ui.wm.close('social');
    friends.list, W.counter, W.textRight, social.autoSearch = realList, realCounter, realRight, realAuto;
    social.res = nil; sw.V.tab = 4;
end);

test('Social: your status on Player Search: the toggles show what the server said, drawn known or not', function ()
    local social = require('modules.ui.social');
    local sw = require('modules.ui.windows.social');
    local W = require('modules.ui.widgets');
    local realToggle, realAuto = W.toggle, social.autoSearch;
    local shown = {};
    W.toggle = function (id, label, on) shown[id] = on; return realToggle(id, label, on); end
    social.autoSearch = function () end;
    sw.V.tab, sw.V.view = 4, 1;
    social.me = nil;
    ui.wm.open('social'); frames(2); noErrors();
    eq(shown['##scmeseeking'], false, 'not known: off');
    social.me = { seeking = true, anon = false, away = false };
    frames(1); noErrors();
    eq(shown['##scmeseeking'], true, 'seeking, as the server said'); eq(shown['##scmeanon'], false, 'not anonymous');
    eq(shown['##scmeaway'], false, 'not away');
    social.me.away = true; frames(1); eq(shown['##scmeaway'], true, 'away');
    ui.wm.close('social');
    W.toggle, social.autoSearch = realToggle, realAuto;
    social.me = nil;
end);

test('Social: every dropdown names its items (job list: Any and the 22 jobs by name, no "nil")', function ()
    local social = require('modules.ui.social');
    local sw = require('modules.ui.windows.social');
    local W = require('modules.ui.widgets');
    local real = W.dropdown;
    local seen = {};
    W.dropdown = function (id, text, width, items, ...)
        seen[id] = items;
        return real(id, text, width, items, ...);
    end
    local realSend, realAuto = social.send, social.autoSearch;
    social.send = function () end;
    social.autoSearch = function () end;
    social.res = { busy = false, total = 2, items = {
        { name = 'Pal', zone = 230, mjob = 3, mlvl = 30, race = 6, nation = 2, id = 7 },
        { name = 'Bo', zone = 231, mjob = 1, mlvl = 75, race = 1, nation = 0, id = 8 } } };
    sw.V.tab, sw.V.view = 4, 1;
    sw.V.comment.open = true;
    ui.wm.open('social'); frames(2); noErrors(); ui.wm.close('social');
    sw.V.comment.open = false;
    social.cond.where = 'region';
    ui.wm.open('searchcond'); frames(2); noErrors(); ui.wm.close('searchcond');
    W.dropdown = real;
    social.send, social.autoSearch = realSend, realAuto;
    social.res = nil;
    social.cond = social.defaults();
    for _, id in ipairs({ '##sfjob', '##sfregion', '##sfrace', '##sfnation', '##scjob', '##sczone', '##sccomkind' }) do
        eq(seen[id] ~= nil, true, id .. ' drawn');
        for i, it in ipairs(seen[id] or {}) do
            eq(type(it.label) == 'string' and it.label ~= '' and not it.label:find('nil', 1, true), true,
                ('%s item %d label %s'):format(id, i, tostring(it.label)));
            eq(it.key ~= nil, true, ('%s item %d key'):format(id, i));
        end
    end
    local jobs = seen['##sfjob'];
    eq(#jobs, 23, 'Any and 22 jobs');
    eq(jobs[1].label .. '/' .. jobs[1].key, 'Any/0', 'Any first');
    eq(jobs[2].label .. '/' .. jobs[2].note, 'Warrior/WAR', 'Warrior');
    eq(jobs[23].label .. '/' .. jobs[23].key, 'Rune Fencer/22', 'Rune Fencer last');
    -- the results filter: Any job, then the jobs found (sorted by id)
    local rj = seen['##scjob'];
    eq(rj[1].label, 'Any job', 'results: any');
    eq(rj[2].key .. rj[3].key, '13', 'results: WAR then WHM');
end);

test('Bazaar: prices set in the game\'s three steps; browsing, buying, leaving; news from the server', function ()
    local bazaar = require('modules.ui.bazaar');
    local realBag = bazaar.bag;
    bazaar.bag = function () return { { id = 4112, index = 1, count = 3, price = 0, bag = 0, name = 'Potion' },
        { id = 16465, index = 2, count = 1, price = 500, bag = 0, name = 'Bronze Knife' } }; end
    bazaar.pending = {};
    local out = sentPackets(function () eq(bazaar.setPrices({ [1] = 120, [2] = 0 }), true); end);
    eq(#out, 4, 'close, two prices, open');
    eq(out[1].id, 0x10B); eq(#out[1].t, 8);
    eq(out[2].id, 0x10A); eq(out[2].t[5], 1, 'index 1'); eq(le(out[2].t, 8, 4), 120, 'its price');
    eq(out[3].t[5], 2); eq(le(out[3].t, 8, 4), 0, 'off sale');
    eq(out[4].id, 0x109, 'open again: something is for sale');
    eq(bazaar.priceOf({ id = 4112, index = 1, price = 0 }), 120, 'the new price counts before the game agrees');
    eq(bazaar.priceOf({ id = 4112, index = 1, price = 120 }), 120);
    eq(bazaar.pending[1], nil, 'agreed: forgotten');
    out = sentPackets(function () bazaar.setPrices({ [1] = 0 }); end);
    eq(out[#out].id, 0x10A, 'nothing for sale: not opened again');
    -- someone else's
    out = sentPackets(function ()
        eq(bazaar.view({ name = 'Pal', index = 2, serverId = 1001 }), true);
        bazaar.packet_in(inbound(0x105, 0x14, { [4] = { 300, 4 }, [8] = { 5, 4 }, [0x0C] = { 100, 2 }, [0x0E] = { 4112, 2 }, [0x10] = { 3, 1 } }));
        eq(#bazaar.goodsList(), 1); eq(bazaar.goods[3].price, 300); eq(bazaar.goods[3].tax, 1);
        eq(bazaar.buy(3, 9), true);
        bazaar.packet_in(inbound(0x106, 0x08, { [4] = { 0, 4 } }));
        eq(bazaar.goods[3].count, 0, 'all five bought');
        bazaar.leave();
    end);
    eq(out[1].id, 0x105); eq(le(out[1].t, 4, 4), 1001); eq(le(out[1].t, 8, 2), 2);
    eq(out[2].id, 0x106); eq(out[2].t[5], 3); eq(le(out[2].t, 8, 4), 5, 'no more than they have');
    eq(out[3].id, 0x104, 'left'); eq(bazaar.seller, nil);
    bazaar.packet_in(inbound(0x108, 0x20, { [4] = { 1001, 4 }, [8] = { 0, 4 }, [0x10] = { 'Pal' } }));
    eq(bazaar.shoppers['Pal'], true, 'Pal looks');
    bazaar.packet_in(inbound(0x10A, 0x1C, { [4] = { 2, 4 }, [8] = { 4112, 2 }, [0x0A] = { 'Pal' } }));
    eq(bazaar.news[1].text:find('Pal bought 2') ~= nil, true, 'a sale: ' .. bazaar.news[1].text);
    -- the window: both tabs, and someone's goods
    local bw = require('modules.ui.windows.bazaar');
    ui.wm.open('bazaar');
    bw.V.tab = 1; frames(2); noErrors();
    bw.V.edit[1] = { '250' };
    eq(bw.changes()[1], 250, 'a typed price is a change');
    bw.V.tab = 2; frames(1); noErrors();
    sentPackets(function ()
        bazaar.view({ name = 'Pal', index = 2, serverId = 1001 });
        bazaar.packet_in(inbound(0x105, 0x14, { [4] = { 300, 4 }, [8] = { 5, 4 }, [0x0E] = { 4112, 2 }, [0x10] = { 0, 1 } }));
        bw.V.pick = 0; frames(2); noErrors();
        out = {};
        ui.wm.close('bazaar');
    end);
    eq(bazaar.seller, nil, 'closing the window leaves their bazaar');
    bw.V.tab, bw.V.pick, bw.V.edit = 1, nil, {};
    bazaar.bag, bazaar.news, bazaar.shoppers = realBag, {}, {};
end);

test('Bazaar: every way browsing ends closes the window, and the server hears 0x104 unless the game sent it', function ()
    local bazaar = require('modules.ui.bazaar');
    local bw = require('modules.ui.windows.bazaar');
    local realWhere = bazaar.where;
    local pal = { serverId = 1001, dist = 4, shown = true };
    bazaar.where = function (sel) return pal and { serverId = pal.serverId, dist = pal.dist, shown = pal.shown } or nil; end
    -- browse Pal's bazaar through the window (as their menu's "View bazaar" does), with goods showing
    local function browse()
        pal = { serverId = 1001, dist = 4, shown = true };
        bw.V.tab, bw.V.pick = 2, 0;
        sentPackets(function ()
            eq(bazaar.view({ name = 'Pal', index = 2, serverId = 1001, dist = 4 }), true);
            ui.wm.open('bazaar');
            bazaar.packet_in(inbound(0x105, 0x14, { [4] = { 300, 4 }, [8] = { 5, 4 }, [0x0E] = { 4112, 2 }, [0x10] = { 0, 1 } }));
        end);
        eq(ui.wm.isOpen('bazaar'), true); eq(bazaar.seller ~= nil, true);
    end
    local function closed(how, out, sends)
        eq(bazaar.seller, nil, how .. ': no longer browsing');
        eq(ui.wm.isOpen('bazaar'), false, how .. ': the window closed');
        eq(bw.V.tab, 1, how .. ': opens on Your bazaar next time');
        eq(bw.V.pick, nil, how .. ': nothing picked');
        local n = 0;
        for _, p in ipairs(out) do if p.id == 0x104 then n = n + 1; end end
        eq(n, sends and 1 or 0, how .. (sends and ': the server is told once' or ': the game already told the server'));
    end
    -- XIHQ's Leave (the button calls bazaar.leave) and the window's own close
    browse(); closed('Leave', sentPackets(function () bazaar.leave(); end), true);
    browse(); closed('closing the window', sentPackets(function () ui.wm.close('bazaar'); end), true);
    -- the game's own leave, and the game looking at someone else's
    browse(); closed("the game's 0x104", sentPackets(function () bazaar.packet_out({ id = 0x104, data = string.rep('\0', 4) }); end), false);
    browse();
    sentPackets(function ()
        bazaar.packet_out({ id = 0x104, data = string.rep('\0', 4), injected = true });
        bazaar.packet_out({ id = 0x105, data = require('modules.ui.pkt').bytes({ 5, 0, 0, 0, 0xE9, 0x03, 0, 0, 2, 0, 0, 0 }), injected = false });
    end);
    eq(bazaar.seller ~= nil, true, "XIHQ's own packets coming back, or the game asking for the same seller, change nothing");
    closed("the game's 0x105 for someone else", sentPackets(function ()
        bazaar.packet_out({ id = 0x105, data = require('modules.ui.pkt').bytes({ 5, 0, 0, 0, 0xEA, 0x03, 0, 0, 3, 0, 0, 0 }) });
    end), false);
    -- the seller closes (or reprices)
    browse();
    closed('the seller closed', sentPackets(function () bazaar.packet_in(inbound(0x107, 0x14, { [4] = { 'Pal' } })); end), true);
    eq(bazaar.news[1].text, 'Pal closed their bazaar.');
    -- you walk away: a step past the range does it, standing near doesn't
    browse();
    local out = sentPackets(function ()
        pal.dist = bazaar.RANGE - 1; frames(3);
        eq(bazaar.seller ~= nil, true, 'still near');
        pal.dist = bazaar.RANGE + 1; bazaar.tick();
    end);
    closed('walking away', out, true);
    -- started farther than the range: only moving farther still ends it
    pal = { serverId = 1001, dist = 14, shown = true };
    bw.V.tab = 2;
    sentPackets(function () bazaar.view({ name = 'Pal', index = 2, serverId = 1001, dist = 14 }); ui.wm.open('bazaar'); end);
    out = sentPackets(function ()
        bazaar.tick(); eq(bazaar.seller ~= nil, true, 'where you started counts as near');
        pal.dist = 14 + bazaar.SLACK + 1; bazaar.tick();
    end);
    closed('walking away from afar', out, true);
    -- the seller logs out or zones: gone from the entity list, or someone else in their place, or not drawn
    for _, gone in ipairs({ 'nil', 'other', 'hidden' }) do
        browse();
        out = sentPackets(function ()
            if gone == 'nil' then pal = nil;
            elseif gone == 'other' then pal.serverId = 2002;
            else pal.shown = false; end
            bazaar.tick();
            eq(bazaar.seller ~= nil, true, gone .. ': one frame is not enough');
            for _ = 1, bazaar.LOST_FRAMES do bazaar.tick(); end
        end);
        closed('the seller left (' .. gone .. ')', out, true);
    end
    -- a blink: seen again before LOST_FRAMES
    browse();
    sentPackets(function ()
        pal.shown = false; for _ = 1, bazaar.LOST_FRAMES - 1 do bazaar.tick(); end
        pal.shown = true; bazaar.tick();
        pal.shown = false; for _ = 1, bazaar.LOST_FRAMES - 1 do bazaar.tick(); end
    end);
    eq(bazaar.seller ~= nil, true, 'a seller unseen for a moment is still there');
    -- you zone
    closed('zoning', sentPackets(function () bazaar.packet_in(inbound(0x00B, 0x30, {})); end), true);
    -- looking at another seller keeps the window, after telling the server you left the first
    browse();
    out = sentPackets(function () bazaar.view({ name = 'Bo', index = 3, serverId = 1002, dist = 3 }); end);
    eq(out[1].id, 0x104); eq(out[2].id, 0x105); eq(ui.wm.isOpen('bazaar'), true, 'still open for the next seller');
    eq(bazaar.seller.name, 'Bo');
    sentPackets(function () bazaar.leave(); end);
    -- on Your bazaar while browsing ends: the window stays (you may be typing prices)
    browse();
    bw.V.tab = 1;
    sentPackets(function () bazaar.packet_in(inbound(0x107, 0x14, { [4] = { 'Pal' } })); end);
    eq(bazaar.seller, nil); eq(ui.wm.isOpen('bazaar'), true, 'Your bazaar stays open');
    ui.wm.close('bazaar');
    -- nothing browsed: none of it sends anything
    out = sentPackets(function ()
        bazaar.packet_in(inbound(0x107, 0x14, { [4] = { 'Pal' } }));
        bazaar.packet_in(inbound(0x00B, 0x30, {}));
        bazaar.packet_out({ id = 0x104, data = string.rep('\0', 4) });
        bazaar.tick(); bazaar.leave();
    end);
    eq(#out, 0, 'not browsing: nothing sent');
    frames(1); noErrors();
    bazaar.where, bazaar.news, bw.V.tab, bw.V.pick = realWhere, {}, 1, nil;
end);

test('player trade: asked, accepted, items and gil offered, confirmed, done; the game never sees it', function ()
    local ptrade = require('modules.ui.ptrade');
    local realE, realId = ptrade.entityByServer, ptrade.myServerId;
    ptrade.entityByServer = function (sid, idx) return { name = 'Pal', index = idx, serverId = sid }; end
    ptrade.myServerId = function () return 1000; end
    eq(ptrade.enabled, true, 'on with the windows');
    ptrade.state, ptrade.with = nil, nil;
    -- they ask: blocked from the game; XIHQ asks you
    local ask = inbound(0x021, 0x10, { [4] = { 1001, 4 }, [8] = { 2, 2 } });
    ptrade.packet_in(ask);
    eq(ask.blocked, true, 'the game does not see it');
    eq(ptrade.state, 'asked'); eq(ui.wm.isOpen('ptrade'), true, 'the window asks');
    frames(1); noErrors();
    local out = sentPackets(function ()
        ptrade.accept();
        ptrade.packet_in(inbound(0x022, 0x10, { [4] = { 1001, 4 }, [8] = { 0, 4 }, [0x0C] = { 2, 2 } }));
        eq(ptrade.state, 'open', 'trading');
        frames(2); noErrors();
        -- gone some other way than its close button (which cancels): back by itself
        ui.wm.state('ptrade').open = false;
        frames(1);
        eq(ui.wm.isOpen('ptrade'), true, 'a trade going on: its window back by itself');
        -- their potion arrives; yours goes in; gil too
        ptrade.packet_in(inbound(0x023, 0x14, { [4] = { 2, 4 }, [8] = { 7, 2 }, [0x0A] = { 4112, 2 }, [0x0D] = { 0, 1 } }));
        eq(ptrade.theirs[0].count, 2); eq(ptrade.counter, 7, 'the trade counter');
        eq(ptrade.freePlace(), 0);
        ptrade.put(0, { id = 16465, index = 2 }, 1);
        ptrade.gil(500);
        ptrade.packet_in(inbound(0x025, 0x10, { [4] = { 1, 4 }, [8] = { 16465, 2 }, [0x0A] = { 0, 1 }, [0x0B] = { 2, 1 } }));
        eq(ptrade.mine[0].index, 2, 'yours, as the server has it');
        eq(ptrade.freePlace(), 1);
        frames(2); noErrors();
        ptrade.confirm();
        ptrade.packet_in(inbound(0x022, 0x10, { [4] = { 1000, 4 }, [8] = { 2, 4 } }));
        eq(ptrade.meOk, true, 'you confirmed');
        ptrade.confirm();   -- again: take it back
        ptrade.packet_in(inbound(0x022, 0x10, { [4] = { 1000, 4 }, [8] = { 3, 4 } }));
        eq(ptrade.meOk, false);
        ptrade.packet_in(inbound(0x022, 0x10, { [4] = { 1001, 4 }, [8] = { 2, 4 } }));
        eq(ptrade.themOk, true, 'they confirmed');
        ptrade.packet_in(inbound(0x023, 0x14, { [4] = { 1, 4 }, [8] = { 8, 2 }, [0x0A] = { 4112, 2 }, [0x0D] = { 0, 1 } }));
        eq(ptrade.themOk, false, 'a change undoes it');
        ptrade.packet_in(inbound(0x022, 0x10, { [4] = { 1001, 4 }, [8] = { 9, 4 } }));
        eq(ptrade.state, nil, 'done'); eq(ptrade.news.text, 'Trade complete.');
    end);
    eq(out[1].id, 0x033); eq(le(out[1].t, 4, 4), 0, 'accept');
    eq(out[2].id, 0x034); eq(le(out[2].t, 4, 4), 1); eq(le(out[2].t, 8, 2), 16465); eq(out[2].t[0x0A + 1], 2); eq(out[2].t[0x0B + 1], 0);
    eq(le(out[3].t, 4, 4), 500, 'gil'); eq(out[3].t[0x0B + 1], 8, 'gil is place 8');
    eq(out[4].id, 0x033); eq(le(out[4].t, 4, 4), 2, 'confirm'); eq(le(out[4].t, 8, 2), 7, 'with the counter');
    eq(le(out[5].t, 4, 4), 3, 'unconfirm');
    -- you ask from the player menu; closing the window cancels
    out = sentPackets(function ()
        eq(ptrade.request({ name = 'Pal', index = 2, serverId = 1001 }), true);
        eq(ptrade.state, 'asking');
        ui.wm.open('ptrade'); frames(1); noErrors();
        ui.wm.close('ptrade');
    end);
    eq(out[1].id, 0x032); eq(le(out[1].t, 4, 4), 1001); eq(le(out[1].t, 8, 2), 2);
    eq(out[2].id, 0x033); eq(le(out[2].t, 4, 4), 1, 'canceled');
    eq(ptrade.state, nil);
    frames(1);
    eq(ui.wm.isOpen('ptrade'), false, 'canceled: it stays closed');
    -- someone asking you: the window up, whatever closed it
    ptrade.state = 'asked';
    ui.wm.state('ptrade').open = false;
    eq(ui.keepTrade(), true, 'asked: opened');
    eq(ui.wm.isOpen('ptrade'), true);
    ptrade.state = nil;
    ui.wm.state('ptrade').open = false;
    eq(ui.keepTrade(), false, 'no trade: left closed');
    -- off: the game's own trade
    ptrade.enabled = false;
    local e2 = inbound(0x021, 0x10, { [4] = { 1001, 4 } });
    ptrade.packet_in(e2);
    eq(e2.blocked, false, 'the game has it'); eq(ptrade.state, nil);
    ptrade.enabled = true;
    ptrade.entityByServer, ptrade.myServerId = realE, realId;
end);


-- ---------------------------------------------------------------- the Auction House

local function unhex(h) local t = {}; for i = 1, #h, 2 do t[#t + 1] = tonumber(h:sub(i, i + 1), 16); end return t; end

test("search server wrapping: MD5, and the server's own Blowfish (checked against its code)", function ()
    local xc = require('lib.xicrypt');
    eq(xc.hex(xc.md5({})), 'd41d8cd98f00b204e9800998ecf8427e', 'md5 of nothing');
    eq(xc.hex(xc.md5({ 97, 98, 99 })), '900150983cd24fb0d6963f7d28e17f72', 'md5 of abc');
    -- a history request with key bytes of 0x80 and more (the signed-key quirk): these bytes were accepted by
    -- the server's own decrypt and check (LandSandBoat's search_handler, built and run on them)
    local body = {};
    for i = 1, 0x18 do body[i] = 0; end
    body[0x0B + 1], body[0x12 + 1], body[0x13 + 1], body[0x14 + 1], body[0x17 + 1] = 0x05, 0x10, 0x10, 0xAB, 0xCD;
    local req, akey = xc.request(body, { 0xF1, 0x82, 0x93, 0xA4 });
    eq(xc.hex(req), '2c00000049584646bff8cf52c2d14bb96003a58004601d4575fc962a2faf733db5fecb3920078868f18293a4', 'the request');
    -- and its answer, as the server's encrypt made it: one sale of 1500 gil
    local ans = unhex('6400000049584646c46df245bc39315d7142a24de89bac887da4d9b0439729d90da89ffee228f678b30adac0fc5034547142a24de89bac88a6f29a7d76195f317142a24de89bac887142a24de89bac88dca9f02140fc24d1a12ba4a7d5aa418df18293a4');
    local plain, ok = xc.answer(ans, akey);
    eq(ok, true, 'its check holds');
    local ahs = require('modules.ui.ahsearch');
    local h = ahs.readHistory(plain, {});
    eq(h.id, 4112); eq(h.stock, 7); eq(#h.sales, 1);
    eq(h.sales[1].price, 1500); eq(h.sales[1].seller, 'Seller'); eq(h.sales[1].buyer, 'Buyer'); eq(h.sales[1].date, 1765000000);
    eq(xc.hex(xc.wrapAnswer(plain, akey, { 0xF1, 0x82, 0x93, 0xA4 })), xc.hex(ans), 'wrapped as the server wraps');
end);

test('search server: a stack count of -1 means the item is not sold in stacks', function ()
    local ahs = require('modules.ui.ahsearch');
    local p = {};
    for i = 1, 0x18 + 20 do p[i] = 0; end
    local function put(o, v, n) for i = 0, n - 1 do p[o + i + 1] = math.floor(v / 256 ^ i) % 256; end end
    put(0x08, 0x18 + 20, 2); put(0x0E, 2, 2); p[0x0A + 1] = 0x80;
    put(0x18, 16465, 2); put(0x1A, 2, 4); put(0x1E, 0xFFFFFFFF, 4);   -- Bronze Knife: 2 single, never stacks
    put(0x22, 4112, 2); put(0x24, 0, 4); put(0x28, 3, 4);              -- Potion: 3 stacks
    local r = ahs.readList(p, {});
    eq(#r.items, 2, 'two items');
    eq(r.items[1].single .. ' ' .. r.items[1].stack .. ' ' .. tostring(r.items[1].stacks), '2 0 false', '-1: no stacks');
    eq(r.items[2].single .. ' ' .. r.items[2].stack .. ' ' .. tostring(r.items[2].stacks), '0 3 true', 'a real count');
    eq(r.done, true, 'the last page');
end);

test('search server: a category asked over a socket, answered in pages of 20; history too', function ()
    local xc = require('lib.xicrypt');
    local ahs = require('modules.ui.ahsearch');
    local realSock, realNow = ahs.socket, ahs.now;
    local clock = 0;
    ahs.now = function () return clock; end
    local sentData, chunks, closed = {}, {}, 0;
    local conn = {
        settimeout = function () end,
        connect = function () return 1; end,
        send = function (_, d, i) sentData[#sentData + 1] = d:sub(i or 1); return #d; end,
        receive = function () local c = table.remove(chunks, 1); if c then return nil, 'timeout', c; end return nil, 'timeout', ''; end,
        close = function () closed = closed + 1; end,
    };
    ahs.socket = function () return { tcp = function () return conn; end, select = function () return nil, { conn }; end }; end
    -- answers: 25 items in category 22, in two pages, as the server makes them
    local function answerFor(req, pageItems, offset, total, last)
        local key4 = { req:byte(#req - 3, #req) };
        local key = {};
        for i = 1, 16 do key[i] = xc.KEY[i]; end
        for i = 1, 4 do key[16 + i] = key4[i]; end
        local b = ahs.listRequest(22);
        for i = 1, 4 do key[20 + i] = b[0x14 + i]; end
        local akey = xc.md5(key, 0, 24);
        local n = #pageItems;
        local p = {};
        for i = 1, 0x18 + 10 * n + 28 do p[i] = 0; end
        local inner = 0x18 + 10 * n;
        p[0x08 + 1], p[0x09 + 1] = inner % 256, math.floor(inner / 256);
        p[0x0A + 1] = last and 0x80 or 0;
        p[0x0B + 1] = 0x95;
        p[0x0E + 1] = total;
        for k, it in ipairs(pageItems) do
            local o = 0x18 + (k - 1) * 10;
            p[o + 1], p[o + 2] = it[1] % 256, math.floor(it[1] / 256);
            p[o + 3] = it[2]; p[o + 7] = it[3];
        end
        local w = xc.wrapAnswer(p, akey, key4);
        local c = {};
        for i = 1, #w do c[i] = string.char(w[i]); end
        return table.concat(c);
    end
    local got;
    ahs.ask('list', 22, function (r, err) got = { r = r, err = err }; end);
    ahs.tick();   -- connect
    ahs.tick();   -- send
    eq(#sentData, 1, 'the request went'); eq(#sentData[1], 0x2C, '0x2C bytes');
    local page1, page2 = {}, {};
    for k = 1, 20 do page1[k] = { 13000 + k, k % 3, 0 }; end
    for k = 1, 5 do page2[k] = { 13100 + k, 0, 2 }; end
    local a1, a2 = answerFor(sentData[1], page1, 0, 25, false), answerFor(sentData[1], page2, 20, 25, true);
    -- they arrive split across reads, the second glued to the first's tail
    chunks = { a1:sub(1, 50), a1:sub(51) .. a2:sub(1, 10), a2:sub(11) };
    for _ = 1, 4 do ahs.tick(); end
    eq(got ~= nil, true, 'answered'); eq(got.err, nil, 'no error');
    eq(#got.r.items, 25, 'all 25'); eq(got.r.items[21].id, 13101); eq(got.r.items[21].stack, 2); eq(got.r.items[2].single, 2);
    eq(closed, 1, 'closed after the last page');
    -- nobody listening: an error, and the next one goes on
    conn.connect = function () return nil, 'connection refused'; end
    ahs.ask('history', { id = 4112, stack = true }, function (r, err) got = { r = r, err = err }; end);
    ahs.tick();
    eq(got.err, 'connection refused');
    local hb = ahs.historyRequest(4112, true);
    eq(hb[0x0B + 1], 0x06, 'stack history'); eq(hb[0x12 + 1] + hb[0x13 + 1] * 256, 4112); eq(hb[0x15 + 1], 1);
    -- no answer in time
    conn.connect = function () return 1; end
    ahs.ask('list', 1, function (r, err) got = { r = r, err = err }; end);
    ahs.tick(); ahs.tick();
    clock = clock + 9; ahs.tick();
    eq(got.err, 'no answer');
    ahs.socket, ahs.now = realSock, realNow;
end);

test('auction: fee, listing, bids, your sales and taking back, as 0x04E; answers kept from the game', function ()
    require('modules.ui.auction').itemRes, require('modules.ui.auction').readable = function () return { Name = { 'Bronze Axe' } }; end, nil   -- item data readable
    local auction = require('modules.ui.auction');
    local clock = 10;
    local realNow = auction.now;
    auction.now = function () return clock; end
    auction.sales, auction.waiting, auction.news, auction.salesAt, auction.fee = {}, {}, {}, nil, nil;
    local function answer(what, slot, result, fields)
        fields = fields or {};
        fields[4], fields[5], fields[6] = { what, 1 }, { slot or 0xFF, 1 }, { result, 1 };
        return inbound(0x04C, 0x3C, fields);
    end
    -- talking to an Auction Counter: the server's "open the menu" opens XIHQ's window instead
    local opened = 0;
    auction.enabled, auction.onOpen = true, function () opened = opened + 1; end
    local o = answer(0x02, 0xFF, 1);
    auction.packet_in(o);
    eq(o.blocked, true, 'open: kept from the game');
    eq(opened, 1, 'open: XIHQ opens its window');
    auction.enabled = false;
    o = answer(0x02, 0xFF, 1);
    auction.packet_in(o);
    eq(o.blocked ~= true, true, 'off: the game menu');
    eq(opened, 1, 'off: no window');
    auction.onOpen = nil;
    local out = sentPackets(function ()
        eq(auction.askFee({ id = 4112, index = 1 }, 0), false, 'no price');
        eq(auction.askFee({ id = 4112, index = 1 }, 900, false), true);
        local a = answer(0x04, 0xFF, 1, { [8] = { 54, 4 }, [0x0C] = { 1, 2 }, [0x0E] = { 4112, 2 } });
        auction.packet_in(a);
        eq(a.blocked, true, 'the game does not see it');
        eq(auction.fee.fee, 54, 'the fee');
        eq(auction.list(), true);
        auction.packet_in(answer(0x0B, 0xFF, 1));
        local slot = answer(0x0C, 0, 1, { [0x14] = { 3, 1 }, [0x28] = { 4112, 2 }, [0x2A] = { 1, 1 }, [0x2C] = { 900, 4 } });
        auction.packet_in(slot);
        eq(slot.blocked, true); eq(auction.sales[0].id, 4112); eq(auction.sales[0].stack, false); eq(auction.sales[0].price, 900);
        eq(auction.bid(16465, 1200, false), true);
        auction.packet_in(answer(0x0E, 0, 1, { [8] = { 1200, 4 }, [0x0C] = { 16465, 2 } }));
        eq(auction.news[1].text, 'Bought ' .. auction.itemName(16465) .. ' for 1,200 gil.', auction.news[1].text);
        eq(auction.bid(16465, 5, true), true);
        auction.packet_in(answer(0x0E, 0, 0xC5));
        clock = clock + auction.BID_SETTLE;   -- (a no waits a moment for a late "bought")
        auction.bidTick();
        eq(auction.news[1].ok, false, 'a bid too low');
        clock = clock + 6;
        eq(auction.refresh(), true);
        eq(auction.refresh(), false, 'not again within 5 seconds');
        auction.packet_in(answer(0x05, 0xFF, 1));
        auction.packet_in(answer(0x0C, 2, 1, { [0x14] = { 3, 1 }, [0x28] = { 4112, 2 }, [0x2A] = { 0, 1 }, [0x2C] = { 9000, 4 } }));
        eq(auction.sales[2].stack, true, 'a stack in slot 2');
        eq(#auction.salesList(), 1, 'asked again: the list as the server has it');
        eq(auction.take(5), false, 'nothing there');
        eq(auction.take(2), true);
        auction.packet_in(answer(0x0C, 2, 0));
        eq(auction.sales[2], nil, 'taken back');
    end);
    local ids = {};
    for k, o in ipairs(out) do ids[k] = o.id; eq(#o.t, 0x3C, '0x3C bytes'); end
    eq(#out, 6, 'fee, list, two bids, sales, take');
    local fee = out[1].t;
    eq(fee[5], 0x04); eq(le(fee, 8, 4), 900, 'the price'); eq(le(fee, 0x0C, 2), 1, 'index'); eq(le(fee, 0x0E, 2), 4112); eq(le(fee, 0x10, 4), 1, 'one');
    eq(out[2].t[5], 0x0B); eq(out[2].t[6], 0, 'slot 0'); eq(le(out[2].t, 8, 4), 900);
    eq(out[3].t[5], 0x0E); eq(le(out[3].t, 8, 4), 1200); eq(le(out[3].t, 0x0C, 2), 16465); eq(le(out[3].t, 0x10, 4), 1, 'one');
    eq(le(out[4].t, 0x10, 4), 0, 'a stack');
    eq(out[5].t[5], 0x05); eq(out[5].t[6], 0xFF, 'no slot');
    eq(out[6].t[5], 0x0C); eq(out[6].t[6], 2, 'slot 2');
    -- an answer nobody here asked for (the game's own menu) is left to the game
    local other = answer(0x0E, 0, 1);
    clock = clock + 60;
    auction.packet_in(other);
    eq(other.blocked, false, 'the game\'s own');
    auction.now = realNow;
end);

test('Auction House window: every tab draws; categories, items, history; an auction counter opens it', function ()
    require('modules.ui.auction').itemRes, require('modules.ui.auction').readable = function () return { Name = { 'Bronze Axe' } }; end, nil   -- item data readable
    local aw = require('modules.ui.windows.auction');
    local ahs = require('modules.ui.ahsearch');
    local auction = require('modules.ui.auction');
    local realAsk = ahs.ask;
    local asked = {};
    ahs.ask = function (kind, arg, done)
        asked[#asked + 1] = kind;
        if kind == 'list' then done({ items = { { id = 4112, single = 3, stack = 1 }, { id = 16465, single = 0, stack = 0 } }, total = 2 });
        else done({ id = arg.id, stock = 3, sales = { { price = 120, date = 1765000000, seller = 'A', buyer = 'B' } } }); end
    end
    aw.lists, aw.hist = {}, {};
    ui.wm.open('auction');
    for t = 1, 3 do aw.V.tab = t; frames(2); noErrors(); end
    aw.V.tab = 1;
    aw.V.cat = 33; aw.loadCategory(33);
    eq(#aw.rows(33), 2, 'both');
    local af = aw.filters();
    af.for_sale = true; eq(#aw.rows(33), 1, 'only those for sale'); af.for_sale = false;
    -- a gear category draws its filters; searching all browsed finds items from both
    aw.V.cat = 3; aw.loadCategory(3); af.job_on, af.lv_min, af.order, af.desc = true, 10, 'level', true; frames(2); noErrors();
    af.all_cats = true; aw.V.search[1] = 'pot'; eq(#aw.rows(3), 1, 'all browsed, once'); frames(2); noErrors();
    require('modules.ui.ahfilter').reset(af); aw.V.search[1] = ''; aw.V.cat = 33;
    aw.V.search[1] = 'pot'; eq(#aw.rows(33), 1, 'searched'); aw.V.search[1] = '';
    aw.V.pick = 4112; frames(2); noErrors();
    eq(aw.hist['41121'] ~= nil, true, 'its history asked');
    aw.V.tab = 2; aw.V.sell = { id = 4112, index = 1 }; aw.V.price[1] = '500'; frames(2); noErrors();
    auction.sales = { [0] = { id = 4112, stack = false, price = 500 } };
    aw.V.tab = 3; frames(2); noErrors();
    ui.wm.close('auction');
    aw.V.tab, aw.V.cat, aw.V.pick, aw.V.sell = 1, nil, nil, nil;
    auction.sales = {};
    ahs.ask = realAsk;
    -- the main menu lists it; an auction counter opens it
    local hud = require('modules.ui.windows.hud');
    local found = false;
    for _, b in ipairs(hud.MENU) do if b.id == 'auction' then found = true; end end
    eq(found, true, 'in the main menu');
    local interact = require('modules.ui.interact');
    interact.shiftHeld = function () return false; end   -- (the real one reads the keyboard)
    local targeting = require('modules.targeting.init');
    local realN, realF, realSet = entity.GetName, entity.GetSpawnFlags, targeting.set;
    entity.GetName = function (_, i) return i == 9 and 'Auction Counter' or realN(_, i); end
    entity.GetSpawnFlags = function (_, i) return i == 9 and 0x02 or realF(_, i); end
    targeting.set = function () end
    interact.wm = ui.wm;
    require('modules.ui.auction').enabled = true;   -- XIHQ's auction house is on (settings.own_auction)
    eq(interact.act(9), true);
    eq(ui.wm.isOpen('auction'), true, 'opened by the counter');
    ui.wm.close('auction');
    entity.GetName, entity.GetSpawnFlags, targeting.set = realN, realF, realSet;
end);

test('System menu (Esc): the settings, keys, HUD Layout, menus, log out; XIHQ Configuration by page', function ()
    local system = require('modules.ui.windows.system');
    local labels = {};
    for _, it in ipairs(system.items()) do labels[#labels + 1] = it[1]; end
    eq(table.concat(labels, ', '), "XIHQ Configuration, Native XI Configuration, HUD Layout, Keybinds, XIHQ Help Guide, Unsupported Menu Reporter, Original Main Menu, Log Out, Exit Game", 'as FFXIV\'s, for XIHQ');
    eq(ui.wm.defs.mainmenu, nil, "XIHQ's old Main Menu is gone");
    -- what it had: the windows off the menu bar in its More windows list, the HUD's parts in XIHQ Configuration
    local hud = require('modules.ui.windows.hud');
    local more = {};
    for _, it in ipairs(hud.moreWindows()) do more[#more + 1] = it[1]; end
    eq(table.concat(more, ', '), 'Party Members, Synthesis, Social, Linkshells, Bazaar, Auction House, Gear Set', 'More windows');
    eq(W.menu and W.menu.title, 'More windows', 'listed');
    W.menu = nil;
    local shown = {};
    for _, it in ipairs(require('modules.ui.windows.xihqconfig').ON_SCREEN) do
        shown[#shown + 1] = it[1];
        eq(ui.wm.defs[it[1]] ~= nil and ui.wm.defs[it[1]].hud, true, it[1] .. ' is a HUD part');
    end
    eq(table.concat(shown, ' '), 'parameters castbar target targetcast buffs debuffs party exp duty loot minimap menuicons invgrid gil menubar', 'shown / hidden in XIHQ Configuration');
    local asked;
    local realOpen = system.openSettings;
    system.openSettings = function (page) asked = page or 'first'; end
    system.items()[4][2]();
    eq(asked, 'Keybind', 'Keybind opens the settings at their keys');
    system.openSettings = realOpen;
    system.items()[2][2]();
    eq(ui.wm.isOpen('sysconfig'), true, "the game's settings");
    ui.wm.close('sysconfig');
    -- Log Out asks first, in FFXIV's box (the logout test has the rest)
    W.menu = nil;
    system.items()[8][2]();
    eq(require('modules.ui.logout').phase, 'confirm', 'asked');
    eq(ui.wm.isOpen('logout'), true, 'in its box');
    ui.wm.close('logout');
    local xc = require('modules.ui.windows.xihqconfig');
    xc.show(ui.wm, 'Keybind');
    eq(xc.PAGES[xc.V.page].name, 'Keybinds', 'opened at a page (by its old name)');
    eq(ui.wm.isOpen('xihqconfig'), true, 'XIHQ Configuration open');
    ui.wm.close('xihqconfig');
    -- a slider in steps
    eq(xc.slider('##t', 0, 0, 100, 0.5, 0, 1, 0.05), 0.5, 'not dragged: as it was');
end);

test('shop: the game shop packets open XIHQ Shop (its Buy / Sell menu kept shut); buy, appraise, sell', function ()
    local shop = require('modules.ui.shop');
    local pkt = require('modules.ui.pkt');
    local function le(v, n) local o = {}; for i = 1, n do o[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(o); end
    local opened = 0;
    local realOpen, realVendor, realEnabled = shop.onOpen, shop.vendorName, shop.enabled;
    shop.onOpen = function () opened = opened + 1; end
    shop.vendorName = function () return 'Perley'; end
    -- off: the game keeps its own
    shop.enabled = false;
    local e = { id = 0x03E, data = le(0, 4) .. le(2, 2) .. le(0, 2) };
    shop.packet_in(e);
    eq(tostring(e.blocked) .. ' ' .. opened, 'nil 0', 'off: the game menu');
    shop.enabled = true;
    e = { id = 0x03E, data = le(0, 4) .. le(2, 2) .. le(0, 2) };
    shop.packet_in(e);
    eq(tostring(e.blocked) .. ' ' .. opened .. ' ' .. shop.count .. ' ' .. shop.vendor, 'true 1 2 Perley', 'open: XIHQ window, the game menu kept shut');
    local function entry(price, item, skill, rank) return le(price, 4) .. le(item, 2) .. le(0, 2) .. le(skill, 2) .. le(rank, 2); end
    e = { id = 0x03C, data = le(0, 4) .. le(0, 2) .. le(0, 2) .. entry(18, 4096, 0, 0) .. entry(3500, 640, 50, 300) };
    shop.packet_in(e);
    local list = shop.list();
    eq(e.blocked, true, 'its list kept from the game');
    eq(#list .. ' ' .. list[1].id .. ' ' .. list[1].price .. ' ' .. list[2].index .. ' ' .. list[2].price, '2 4096 18 1 3500', 'two items, in order');
    eq(require('modules.ui.windows.shop').needs(list[2]), 'Smithing: Novice', 'a guild item: the rank it asks');
    local out = {};
    pkt.out = function (id, b) out[#out + 1] = { id = id, b = b }; end
    shop.buy(1, 12);
    eq(out[1].id .. ' ' .. out[1].b[5] .. ' ' .. out[1].b[11], '131 12 1', '0x083: 12 of the shop index 1');
    shop.appraise({ index = 5, id = 4509 }, 3);
    eq(out[2].id .. ' ' .. out[2].b[5] .. ' ' .. (out[2].b[9] + out[2].b[10] * 256) .. ' ' .. out[2].b[11], '132 3 4509 5', '0x084: 3 of item 4509 at Inventory 5');
    eq(shop.sell(), false, 'no price yet: no sale');
    shop.packet_in({ id = 0x03D, data = le(0, 4) .. le(45, 4) .. le(5, 1) .. le(0, 1) .. le(0, 2) .. le(3, 4) });
    eq(shop.appraisal.price, 45, 'its price came');
    eq(shop.sell(), true, 'sold');
    eq(out[3].id .. ' ' .. out[3].b[5] .. ' ' .. (out[3].b[9] + out[3].b[10] * 256) .. ' ' .. out[3].b[11], '132 3 4509 5',
        'asked again at once: the server takes a 0x085 only straight after a 0x084');
    eq(out[4].id .. ' ' .. out[4].b[5], '133 1', '0x085: confirm');
    eq(#out, 4, 'nothing between them');
    shop.packet_in({ id = 0x03D, data = le(0, 4) .. le(45, 4) .. le(5, 1) .. le(1, 1) .. le(0, 2) .. le(3, 4) });
    eq(shop.news[1].text:find('Sold 3', 1, true) ~= nil, true, 'said');
    pkt.out = nil;
    shop.close();
    shop.onOpen, shop.vendorName, shop.enabled = realOpen, realVendor, realEnabled;
end);

test("shop: selling as this server answers (0x009's 232, never a 0x03D of 1); what can't be sold says why", function ()
    local shop = require('modules.ui.shop');
    local sw = require('modules.ui.windows.shop');
    local pkt = require('modules.ui.pkt');
    local function le(v, n) local o = {}; for i = 1, n do o[i] = string.char(v % 256); v = math.floor(v / 256); end return table.concat(o); end
    local clock = 100;
    local realNow, realName, realEnabled, realOpenCb = shop.now, shop.itemName, shop.enabled, shop.onOpen;
    shop.now = function () return clock; end
    shop.itemName = function (id) return ({ [4509] = 'Distilled Water', [12345] = 'Pearl' })[id] or ('Item ' .. id); end
    shop.enabled, shop.onOpen, shop.news, shop.selling = true, nil, {}, nil;
    shop.packet_in({ id = 0x03E, data = le(0, 4) .. le(2, 2) .. le(0, 2) });
    local out = {};
    pkt.out = function (id, b) out[#out + 1] = { id = id, b = b }; end
    local water = { bag = 0, index = 5, id = 4509, count = 3, flags = 0, price = 0, res = { Flags = 0 } };
    -- the server's own reply: its 0x03D has 0 at 0x09 and no count (the map server's GP_SERV_COMMAND_SHOP_SELL)
    sw.pickSell(water);
    eq(out[1].id, 0x084, 'its price asked');
    eq(sw.sellLine(water), 'Asking its price...');
    eq(sw.sellPicked(water), false, 'no price yet: not sold');
    eq(shop.news[1].text, 'Wait for its price.');
    shop.packet_in({ id = 0x03D, data = le(0, 4) .. le(15, 4) .. le(5, 1) .. le(0, 1) .. le(0, 2) .. le(0, 4) });
    eq(sw.sellLine(water), 'Sells for 15 gil');
    eq(sw.sellPicked(water), true, 'sold');
    eq(out[2].id .. ' ' .. out[3].id, '132 133', '0x084 then 0x085, side by side');
    eq(out[3].b[5], 1, '0x085');
    eq(shop.selling ~= nil, true, 'waiting for the server');
    -- the server says so in a message, 232, at 0x0A
    local msg = { id = 0x009, data = le(0, 4) .. le(0, 4) .. le(0, 2) .. le(232, 2) .. le(0, 8) };
    shop.packet_in(msg);
    eq(shop.news[1].text, 'Sold Distilled Water for 15 gil.');
    eq(shop.selling, nil);
    shop.packet_in(msg);
    eq(shop.news[1].text, 'Sold Distilled Water for 15 gil.', 'a 232 with nothing sold says nothing');
    -- a sale the shop never took: said, after a while
    sw.pickSell(water);
    shop.packet_in({ id = 0x03D, data = le(0, 4) .. le(15, 4) .. le(5, 1) .. le(0, 1) .. le(0, 2) .. le(0, 4) });
    sw.sellPicked(water);
    clock = clock + 1; shop.tick();
    eq(shop.selling ~= nil, true, 'still waiting');
    clock = clock + shop.WAIT; shop.tick();
    eq(shop.news[1].text, 'The shop did not take the Distilled Water.');
    eq(shop.news[1].ok, false);
    -- no answer to the price: said, and picking it again asks again
    sw.pickSell(water);
    clock = clock + shop.WAIT + 1;
    eq(sw.sellLine(water), 'The shop named no price. Pick it again.');
    local n = #out;
    sw.pickSell(water);
    eq(#out, n + 1, 'asked again');
    eq(sw.sellLine(water), 'Asking its price...');
    -- what no shop takes: never asked, says why
    local pearl = { bag = 0, index = 6, id = 12345, count = 1, flags = 0, price = 0, res = { Flags = 0x1000 } };
    local inBazaar = { bag = 0, index = 7, id = 4509, count = 1, flags = 0x13, price = 50, res = { Flags = 0 } };
    local inUse = { bag = 0, index = 8, id = 4509, count = 1, flags = 0x19, price = 0, res = { Flags = 0 } };
    n = #out;
    sw.pickSell(pearl); sw.pickSell(inBazaar); sw.pickSell(inUse);
    eq(#out, n, 'none of them asked about');
    eq(sw.sellLine(pearl), 'Shops will not buy this.');
    eq(sw.sellLine(inBazaar), 'It is for sale in your bazaar.');
    eq(sw.sellLine(inUse), 'It is in use.');
    eq(sw.sellPicked(pearl), false); eq(shop.news[1].text, 'Shops will not buy this.');
    eq(#out, n, 'Sell sent nothing');
    -- the window draws its Sell tab
    local bag = require('modules.ui.game').bagItems;
    require('modules.ui.game').bagItems = function () return { water, pearl, inBazaar }; end
    sw.V.tab, sw.V.sell = 2, 6;
    ui.wm.open('shop'); frames(2); noErrors();
    -- Hide unsellable: remembered in the settings; leaves out what no shop takes
    local wmS, wmSaved = ui.wm.S, ui.wm.saved;
    local saves = 0;
    ui.wm.S, ui.wm.saved = {}, function () saves = saves + 1; end;
    eq(sw.hideUnsellable(), false, 'off to start');
    eq(#sw.sellList(), 3, 'all listed');
    sw.setHideUnsellable(true);
    eq(tostring(rawget(ui.wm.S, 'shop_hide_unsellable')) .. ' ' .. saves, 'true 1', 'kept and saved');
    local shown = sw.sellList();
    eq(#shown .. ' ' .. shown[1].id, '1 4509', 'only what a shop takes');
    frames(2); noErrors();
    sw.setHideUnsellable(false);
    eq(#sw.sellList(), 3, 'back');
    ui.wm.S, ui.wm.saved = wmS, wmSaved;
    ui.wm.close('shop');
    require('modules.ui.game').bagItems = bag;
    sw.V.tab, sw.V.sell = 1, nil;
    pkt.out = nil;
    shop.close();
    shop.now, shop.itemName, shop.enabled, shop.onOpen, shop.news = realNow, realName, realEnabled, realOpenCb, {};
end);

test('settings the game and XIHQ share are one: chat colours and camera inversion follow each other', function ()
    local linked = require('modules.ui.linked');
    local gc = require('modules.ui.gameconfig');
    local xc = require('modules.ui.windows.xihqconfig');
    local realCtx, realReady, realSet = xc.ctx, gc.ready, gc.set;
    local S = { chat = { colors = {} }, camera = { invert_x = false } };
    local saved = 0;
    xc.ctx = { settings = S, save = function () saved = saved + 1; end };
    local set = {};
    gc.ready = function () return true; end
    gc.set = function (id, v) set[id] = v; end
    eq(linked.toGame({ 1, 0.5, 0 }), 0x80804000, 'full is 0x80');
    local back = linked.fromGame(0x80804000);
    eq(back[1] .. ' ' .. back[2] .. ' ' .. back[3], '1 0.5 0', 'and back');
    -- XIHQ -> the game
    linked.chatColour('tell', { 1, 0.5, 0 });
    eq(set[29], 0x80804000, "Tell: the game's colour 29");
    linked.invert('x', true);
    eq(set[139], 1, "invert left / right: the game's third-person 139");
    -- the game -> XIHQ (saved once the mouse is let go)
    eq(linked.fromGameSetting(30, 0x80008080), true, 'Party colour is shared');
    eq(S.chat.colors.party[1] .. ' ' .. S.chat.colors.party[2], '0 1', "XIHQ's Party colour follows");
    linked.fromGameSetting(140, 1);
    eq(S.camera.invert_y, true, "XIHQ's invert up / down follows");
    eq(linked.fromGameSetting(65, 10), false, 'auto-disconnect is the game alone');
    linked.flush(true);
    eq(saved, 0, 'not while dragging');
    linked.flush(false);
    eq(saved, 1, 'saved once let go');
    xc.ctx, gc.ready, gc.set = realCtx, realReady, realSet;
end);

test('hotbars: ten bars of twelve, each on or off and laid out 12x1 .. 1x12', function ()
    local hb = require('modules.ui.hotbars');
    eq(hb.BARS .. ' ' .. hb.SLOTS, '10 12', 'ten bars of twelve, as FFXIV');
    eq(ui.wm.isOpen('hotbar1') and ui.wm.isOpen('hotbar2'), true, 'bars 1 and 2 start on');
    eq(ui.wm.isOpen('hotbar3'), false, 'bar 3 starts off');
    local def = ui.wm.defs.hotbar1;
    eq(hb.cols(1), 12, '12x1 to start');
    local w1, h1 = ui.wm.hudBox(def, 1);
    hb.setCols(1, 4);
    eq(hb.layoutName(4), '4x3', 'named as FFXIV');
    local c, r = hb.place(1, 6);
    eq(c .. ' ' .. r, '1 1', 'slot 6 of 4x3: second column, second row');
    local w2, h2 = ui.wm.hudBox(def, 1);
    eq(w2 < w1 and h2 > h1, true, 'the HUD element takes the layout\'s size');
    eq(h2, 3 * hotbar.SIZE + 2 * hotbar.GAP, 'three rows');
    hb.setCols(1, 7);
    eq(hb.cols(1), 12, 'a layout that is not one: 12x1');
    hb.setCols(1, 12);
    ui.wm.open('hotbar3');
    frames(2);
    noErrors();
    ui.wm.close('hotbar3');
    -- keys: 6 bars of 12; bar 1's first ten on 1-0
    eq(keys.byId.hb10_12 ~= nil, true, 'a key for bar 10 slot 12');
    eq(keys.byId.hb_next ~= nil and keys.byId.hb_prev ~= nil, true, 'next / previous page keys');
    eq(keys.byId.hb1_10.key, 0x0B, 'bar 1 slot 10 on 0');
    eq(keys.byId.hb1_11.key, 0, 'bar 1 slot 11 on none');
    eq(keys.byId.hb2_1.key, require('modules.keys.dik').SHIFT + 0x02, 'bar 2 slot 1 on Shift+1');
    eq(keys.byId.hb3_10.key, require('modules.keys.dik').CTRL + 0x0B, 'bar 3 slot 10 on Ctrl+0');
end);

test('hotbars: a set for each job pair; a new pair starts as the main job\'s last, the first set from the old bars', function ()
    local hb = require('modules.ui.hotbars');
    local realS, realJobs = hb.S, hb.jobs;
    local S = { hotbar = { b1s1 = { kind = 'ma', id = 1, name = 'Cure' } } };
    hb.S = S;
    local main, sub = 1, 13;   -- WAR/NIN
    hb.jobs = function () return main, sub; end
    eq(hb.get(1, 1).name, 'Cure', 'the first set starts from the bars before sets');
    eq(S.hotbar_sets.WAR_NIN ~= nil, true, 'kept as WAR_NIN');
    eq(hb.showing(), 'WAR/NIN');
    hb.put(1, 2, { kind = 'ja', id = 0x210, name = 'Provoke' });
    sub = 12;   -- WAR/SAM: met for the first time, a copy of WAR's last
    eq(hb.get(1, 2).name, 'Provoke', 'the main job\'s last set');
    hb.put(1, 2, nil);
    eq(hb.get(1, 2), nil, 'changed for WAR/SAM');
    sub = 13;
    eq(hb.get(1, 2).name, 'Provoke', 'WAR/NIN keeps its own');
    main, sub = 3, 0;   -- WHM, a new main job: its last set is none, so empty
    eq(hb.get(1, 1), nil, 'a new main job starts empty');
    eq(hb.showing(), 'WHM/-');
    eq(table.concat(hb.pairs(), ' '), 'WAR_NIN WAR_SAM WHM_none', 'the pairs');
    eq(hb.copyFrom('WAR_NIN'), true);
    eq(hb.get(1, 2).name, 'Provoke', 'copied from WAR/NIN');
    hb.clear();
    eq(hb.get(1, 1), nil, 'cleared');
    -- off: one set for every job (the bars before sets)
    S.hotbar_opts = { per_job = false };
    eq(hb.get(1, 1).name, 'Cure', 'the one set');
    eq(hb.showing(), nil);
    hb.S, hb.jobs = realS, realJobs;
end);

test('hotbars: split, a support job\'s actions follow the support job', function ()
    local hb = require('modules.ui.hotbars');
    local realS, realJobs, realLv = hb.S, hb.jobs, hb.spellLevels;
    local S = { hotbar_opts = { split = false } };
    hb.S = S;
    local main, sub = 1, 13;   -- WAR/NIN
    hb.jobs = function () return main, sub; end
    -- Utsusemi: Ichi (338) is NIN's only; Cure (1) WHM's and RDM's
    hb.spellLevels = function (id)
        local lv = {};
        for j = 1, 23 do lv[j] = 0; end
        if id == 338 then lv[13 + 1] = 12; end
        if id == 1 then lv[3 + 1], lv[5 + 1] = 1, 3; end
        return lv;
    end
    eq(hb.owner({ kind = 'ma', id = 338 }, 1, 13), 'sub', 'Utsusemi: NIN\'s, the support job');
    eq(hb.owner({ kind = 'ma', id = 1 }, 5, 3), 'main', 'Cure as RDM/WHM: both have it, so the main job\'s');
    eq(hb.owner({ kind = 'ja', id = 602 }, 1, 15), 'sub', 'Release: SMN\'s (lib/abilityjobs)');
    eq(hb.owner({ kind = 'ja', id = 602 }, 15, 1), 'main', 'Release as SMN/WAR');
    eq(hb.owner({ kind = 'item', id = 4112 }, 1, 13), 'main', 'an item: the main job\'s');
    hb.put(1, 1, { kind = 'ja', id = 0x210, name = 'Provoke' });
    hb.put(1, 2, { kind = 'ma', id = 338, name = 'Utsusemi: Ichi' });
    -- turned on: the bars as they are, made into WAR's and NIN's
    hb.setOpt('split', true);
    eq(S.hotbar_sets.main_WAR.b1s1.name, 'Provoke', 'Provoke: WAR\'s');
    eq(S.hotbar_sets.sub_NIN.b1s2.name, 'Utsusemi: Ichi', 'Utsusemi: NIN\'s');
    eq(S.hotbar_sets.main_WAR.b1s2, nil, 'not WAR\'s');
    eq(hb.showing(), 'WAR + NIN (support)');
    -- another main job with NIN: Utsusemi comes along, Provoke doesn't
    main = 6;   -- THF/NIN
    eq(hb.get(1, 2).name, 'Utsusemi: Ichi', 'NIN\'s actions follow NIN');
    eq(hb.get(1, 1), nil, 'WAR\'s stay with WAR');
    -- WAR with another support job: Provoke stays, Utsusemi goes
    main, sub = 1, 12;
    eq(hb.get(1, 1).name, 'Provoke', 'WAR\'s stay');
    eq(hb.get(1, 2), nil, 'NIN\'s went with NIN');
    -- a support job action put over a main job's: the slot holds one
    sub = 13;
    hb.put(1, 1, { kind = 'ma', id = 338, name = 'Utsusemi: Ichi' });
    eq(S.hotbar_sets.main_WAR.b1s1, nil, 'WAR\'s Provoke taken away');
    eq(hb.get(1, 1).name, 'Utsusemi: Ichi');
    -- turned off: the bars as they are, back into WAR/NIN's set
    hb.setOpt('split', false);
    eq(S.hotbar_sets.WAR_NIN.b1s1.name, 'Utsusemi: Ichi', 'kept as seen');
    eq(hb.showing(), 'WAR/NIN');
    hb.S, hb.jobs, hb.spellLevels = realS, realJobs, realLv;
end);

test('XIHQ Configuration: the Hotbars page draws, and the main menu opens it', function ()
    local xc = require('modules.ui.windows.xihqconfig');
    local realCtx = xc.ctx;
    xc.ctx = { settings = { ui = S, chat = {}, camera = {} }, save = function () end };
    xc.show(ui.wm, 'Hotbars');
    eq(xc.PAGES[xc.V.page].name, 'Hotbars', 'the page');
    frames(2);
    noErrors();
    S.hotbar_opts = { split = true, numbers = true, hide_empty = true };
    frames(2);
    noErrors();
    S.hotbar_opts = nil;
    ui.wm.close('xihqconfig');
    xc.ctx = realCtx;
end);

test('macros: a macro can belong to a job; with the split on, a support job macro follows the support job', function ()
    local hb = require('modules.ui.hotbars');
    local editor = require('modules.ui.windows.macroedit');
    local realS, realJobs = hb.S, hb.jobs;
    local savedM, savedN = S.macros, S.macro_next;
    S.macros, S.macro_next = {}, nil;
    local id = game.newMacro(game.NO_FOLDER);
    local m = game.macro(id);
    m.name, m.text = 'Shadows', '/ma "Utsusemi: Ichi" <me>';
    eq(game.macroJob(m), nil, 'any job to start');
    eq(editor.jobName(m), 'Any job');
    m.job = 13;
    eq(editor.jobName(m), 'NIN', 'given NIN');
    eq(game.macroList()[1].job, 13, 'listed with its job');
    m.job = 99;
    eq(game.macroJob(m), nil, 'not a job: any');
    m.job = 13;
    eq(hb.owner({ kind = 'macro', id = id }, 1, 13), 'sub', 'as WAR/NIN: the support job\'s');
    eq(hb.owner({ kind = 'macro', id = id }, 13, 1), 'main', 'as NIN/WAR: the main job\'s');
    m.job = nil;
    eq(hb.owner({ kind = 'macro', id = id }, 1, 13), 'main', 'any job: the main job\'s');
    m.job = 13;
    -- on the hotbars, split on: it goes with NIN
    local HS = { hotbar_opts = { split = true } };
    hb.S = HS;
    local main, sub = 1, 13;
    hb.jobs = function () return main, sub; end
    hb.put(1, 3, { kind = 'macro', id = id, name = 'Shadows' });
    eq(HS.hotbar_sets.sub_NIN.b1s3.name, 'Shadows', 'kept with NIN');
    main = 6;
    eq(hb.get(1, 3).name, 'Shadows', 'THF/NIN has it too');
    main, sub = 1, 12;
    eq(hb.get(1, 3), nil, 'WAR/SAM doesn\'t');
    hb.S, hb.jobs = realS, realJobs;
    -- the editor and the tile draw with a job
    editor.edit(id);
    _G.lastIds = {};
    frames(2);
    noErrors();
    eq(_G.lastIds['##mejob'], true, 'the Job button');
    ui.wm.close('macroedit');
    S.macros, S.macro_next = savedM, savedN;
end);

test('macros: edited from a hotbar slot (Edit macro on its menu, Ctrl+click)', function ()
    local savedM, savedN = S.macros, S.macro_next;
    S.macros, S.macro_next = {}, nil;
    local hbw = require('modules.ui.windows.hotbar');
    local editor = require('modules.ui.windows.macroedit');
    local id = game.newMacro(game.NO_FOLDER);
    local m = game.macro(id);
    local NL = string.char(10);
    m.name, m.text = 'Pact', '/gear "BP Delay"' .. NL .. '/pet $1' .. NL .. '/if $1 is physical' .. NL .. '/gear "BP Physical"' .. NL .. '/end';
    local a = { kind = 'macro', id = id, name = 'Pact' };
    local function none() end
    local items = hbw.slotItems(a, false, none, none);
    eq(items[1][1] .. '/' .. items[2][1] .. '/' .. items[3][1], 'Use/Edit macro/Remove', 'its menu');
    eq(#hbw.slotItems(a, true, none, none), 2, 'locked: Use, Edit macro');
    eq(#hbw.slotItems({ kind = 'ja', id = 1, name = 'Provoke' }, false, none, none), 2, 'an ability: Use, Remove');
    eq(hbw.hint(a, false):find('Ctrl+click: edit', 1, true) ~= nil, true, 'the tooltip says so');
    eq(hbw.hint({ kind = 'ja' }, false):find('Ctrl', 1, true), nil, 'not for an ability');
    -- Edit macro opens the editor on it
    ui.wm.close('macroedit');
    items[2][2]();
    eq(ui.wm.isOpen('macroedit'), true, 'open');
    eq(editor.id, id, 'on this macro');
    eq(editor.text[1], m.text, 'its lines, the new ones too');
    -- another window in front: Ctrl+click brings the editor back to the front, on this macro
    ui.wm.open('actions');
    eq(hbw.editClick(a, false), false, 'a plain click uses it');
    eq(hbw.editClick(a, true), true, 'Ctrl+click edits');
    eq(ui.wm.stack[#ui.wm.stack], 'macroedit', 'in front');
    eq(hbw.editClick({ kind = 'ja', id = 1, name = 'Provoke' }, true), false, 'not a macro: used');
    eq(hbw.editClick({ kind = 'macro', id = 999 }, true), false, 'a deleted macro: nothing to edit');
    _G.lastIds = {};
    frames(2);
    noErrors();
    eq(_G.lastIds['##metext'] or _G.lastIds['##mename'] or _G.lastIds['##merun'], true, 'the editor draws');
    -- a problem clicked: the cursor goes to its line
    local NL0 = string.char(10);
    editor.text[1] = '/echo B1' .. NL0 .. '/else' .. NL0 .. '/echo B3';
    eq(editor.lineStart(editor.text[1], 1), 0); eq(editor.lineStart(editor.text[1], 3), 15);
    local realClicked = imgui.IsItemClicked;
    imgui.IsItemClicked = function (b) return b == 0 and _G.lastButton == '##meprob2'; end
    _G.lastIds = {};
    frames(1);
    imgui.IsItemClicked = realClicked;
    eq(_G.lastIds['##meprob2'], true, 'the problem, under the red heading, is clickable');
    eq(editor.gotoPos, 9, 'line 2 starts at 9');
    local data = { CursorPos = 0, SelectionStart = 0, SelectionEnd = 24 };
    editor.textCallback(data);
    eq(data.CursorPos .. ',' .. data.SelectionStart .. ',' .. data.SelectionEnd, '9,9,9', 'the cursor there');
    editor.textCallback({}); eq(editor.gotoPos, nil, 'then left alone');
    editor.text[1] = m.text;
    ui.wm.close('macroedit');
    ui.wm.close('actions');
    S.macros, S.macro_next = savedM, savedN;
end);

test('a dropdown with a Search field: filters anywhere in a name, None pinned; the wheel, Up / Down and Enter', function ()
    local items = { { key = 'none', label = 'None', pin = true } };
    for i, n in ipairs({ 'AF', 'Broken', 'Long', 'Loop', 'LoopA', 'LoopB', 'Many', 'Nest9', 'Pact', 'PR', 'PW', 'Siphon', 'Summon' }) do
        items[#items + 1] = { key = i, label = n };
    end
    local picked, d;
    local real = imgui.InputTextWithHint;
    imgui.InputTextWithHint = function (id, hint, buf, size, flags, cb)
        if id == '##ddfind' then
            _G.lastIds[id] = true;
            if d and d.key then cb({ EventFlag = ImGuiInputTextFlags_CallbackHistory, EventKey = d.key }); d.key = nil; end
            if d and d.enter then d.enter = nil; return true; end
            return false;
        end
        return real(id, hint, buf, size, flags, cb);
    end
    W.drop = { id = '##tsearch', fresh = true, drawn = true, items = items, current = 'none', pick = function (k) picked = k; end,
        search = true, find = { '' }, focus = true, rows = 10, x = 100, y = 100, fh = 26, w = 240 };
    _G.lastIds = {};
    W.drawDrop();
    eq(_G.lastIds['##ddfind'], true, 'the Search field');
    eq(_G.lastIds['##dd1'], true, 'None');
    d = W.drop;
    eq(d.drawnAt[4] < 26 * 14, true, 'at most 10 rows tall: ' .. d.drawnAt[4]);
    -- typing: rows with it anywhere in the name (any case), None still first
    d.find[1] = 'OOP'; d.drawn = true; _G.lastIds = {};
    W.drawDrop();
    eq(_G.lastIds['##dd4'] ~= nil and _G.lastIds['##dd5'] == nil, true, 'None, Loop, LoopA, LoopB');
    eq(d.sel, 2, 'the first match ready for Enter');
    -- Down, then Enter picks LoopA
    local up, down = ImGuiKey_UpArrow, ImGuiKey_DownArrow;
    ImGuiKey_UpArrow, ImGuiKey_DownArrow = 515, 516;
    d.key = 516; d.drawn = true;
    W.drawDrop();
    ImGuiKey_UpArrow, ImGuiKey_DownArrow = up, down;
    eq(d.sel, 3, 'Down');
    d.enter = true; d.drawn = true;
    W.drawDrop();
    imgui.InputTextWithHint = real;
    eq(picked, 5, 'Enter picked LoopA');
    eq(W.drop, nil, 'and closed');
    W.drop = nil;
end);

test('macros: colour tags in a tooltip; a Range rule', function ()
    local tt = require('modules.ui.tiptext');
    local theme = require('modules.ui.theme');
    eq(tt.hasMarkup('plain words'), false); eq(tt.hasMarkup('a [red]b[/]'), true);
    eq(tt.hasMarkup('[x] not a tag'), false, 'unknown: as typed');
    local rows = tt.markup('Big [red]heal[/], [#ff8000]then[/] [fire]Fire[/][br][[1] done');
    eq(#rows, 2, '[br]: two lines');
    eq(rows[1][1][1] .. '|' .. rows[1][2][1] .. '|' .. rows[1][4][1], 'Big |heal|then');
    eq(rows[1][2][2], theme.C.bad, 'red'); eq(rows[1][1][2], theme.C.text, 'plain');
    eq(string.format('%.2f', rows[1][4][2][2]), '0.50', '#ff8000');
    eq(rows[2][1][1], '[1] done', '[[ a bracket');
    local two = tt.markup('[red]red[/] [fire]fire[/]')[1];
    eq(two[2][1], ' fire', 'the space between two tags kept');
    eq(W.tipText({ two }), 'red fire', 'and drawn');
    local savedM, savedN = S.macros, S.macro_next;
    S.macros, S.macro_next = {}, nil;
    local id = game.newMacro(game.NO_FOLDER);
    local m = game.macro(id);
    m.name, m.text, m.tip, m.range = 'Far', '/echo f', 'A [green]safe[/] one', 20;
    local a = game.resolve({ kind = 'macro', id = id });
    eq(a.range, 20);
    local tip = W.tipText((require('modules.ui.windows.actiontip').lines(a)));
    eq(tip:find('A safe one', 1, true) ~= nil and tip:find('Range 20', 1, true) ~= nil, true, 'the tags gone, its range: ' .. tip);
    local realD = game.targetDistance;
    game.targetDistance = function () return 25; end
    eq(game.macroBlocked(id), 'Target out of range for Far.');
    game.targetDistance = function () return 12; end
    eq(game.macroBlocked(id), nil, 'in range');
    game.targetDistance = function () return nil; end
    eq(game.macroBlocked(id), nil, 'no target: runs');
    game.targetDistance = realD;
    S.macros, S.macro_next = savedM, savedN;
    game.nowCache = {};
end);

test('macros: renamed in the editor, the calls to it follow', function ()
    local savedM, savedN = S.macros, S.macro_next;
    S.macros, S.macro_next = {}, nil;
    local editor = require('modules.ui.windows.macroedit');
    local pact = game.newMacro(game.NO_FOLDER);
    local pr = game.newMacro(game.NO_FOLDER);
    local twin = game.newMacro(game.NO_FOLDER);
    game.macro(pact).name, game.macro(pact).text = 'Pact', '/pet $1 <t>';
    game.macro(pr).name, game.macro(pr).text = 'PR', '/call Pact <bp.rage.1>';
    game.macro(twin).name = 'Other';
    editor.edit(pact);
    editor.name[1] = 'Pact2';
    game.macro(pact).name = 'Pact2';
    editor.renamed();
    eq(game.macro(pr).text, '/call Pact2 <bp.rage.1>', 'the call follows');
    eq(game.macroBlocked(pr), nil, 'and PR runs');
    -- another macro still named the old name: its calls stay
    game.macro(twin).name = 'Pact2';
    editor.name[1] = 'Pact3';
    game.macro(pact).name = 'Pact3';
    editor.renamed();
    eq(game.macro(pr).text, '/call Pact2 <bp.rage.1>', 'Pact2 is still a macro');
    ui.wm.close('macroedit');
    S.macros, S.macro_next = savedM, savedN;
    game.nowCache = {};
end);

test('macros: one that would never end is kept from running (greyed, said why)', function ()
    local savedM, savedN = S.macros, S.macro_next;
    S.macros, S.macro_next = {}, nil;
    local NL = string.char(10);
    local id = game.newMacro(game.NO_FOLDER);
    local m = game.macro(id);
    m.name, m.text = 'Loop', '/echo L1' .. NL .. '/call Loop';
    eq(game.macroBlocked(id), 'Loop: line 2: Loop calls back into this one (it would never end).');
    game.nowCache = {};
    eq(game.macroNow(id).why, 'line 2: Loop calls back into this one (it would never end).', 'greyed, with why');
    local tipOf = function ()
        game.nowCache = {};
        return W.tipText((require('modules.ui.windows.actiontip').lines(game.resolve({ kind = 'macro', id = id }))));
    end
    local tip = tipOf();
    eq(tip:find("Won't run: line 2: Loop calls back", 1, true) ~= nil, true, 'the tooltip says why: ' .. tip);
    eq(tip:find('A press sends', 1, true), nil, 'and nothing it would send');
    m.text = '/echo L1' .. NL .. '/echo {Carbuncle: a | *: b}';
    tip = tipOf();
    eq(tip:find('A press sends:', 1, true) ~= nil, true, 'what a press sends: ' .. tip);
    m.text = '/echo L1' .. NL .. '/call Loop';
    game.nowCache = {};
    local ml0 = require('modules.ui.macrolang');
    local log, savedLog = {}, ml0.log;
    ml0.log = function (line) log[#log + 1] = line; end
    eq(game.use({ kind = 'macro', id = id }), nil, 'a press: refused');
    ml0.log = savedLog;
    eq(log[1], 'macro: Loop refused: Loop: line 2: Loop calls back into this one (it would never end).', 'in the debug log');
    m.text = '/echo L1' .. NL .. '/wait 90';
    eq(game.macroBlocked(id), 'Loop: line 2: a wait over 60 seconds (a run stops at 60).');
    m.text = '/echo L1' .. NL .. '/wait 2';
    eq(game.macroBlocked(id), nil, 'fine');
    local ml = require('modules.ui.macrolang');
    for _, g in ipairs(game.GENERAL) do
        if g.text then eq(#ml.check(g.text, nil), 0, g.name .. ': no problems'); end
    end
    S.macros, S.macro_next = savedM, savedN;
    game.nowCache = {};
end);

test('macros: a tooltip, MP / TP it needs and a cooldown, respected when pressed', function ()
    local savedM, savedN = S.macros, S.macro_next;
    local realNow, realSay, realRecast, realByName = game.now, game.say, game.recast, game.actionByName;
    S.macros, S.macro_next = {}, nil;
    local now = 100;
    game.now = function () return now; end
    local said = {};
    game.say = function (m) said[#said + 1] = m; end
    game.macroRan = {};
    local id = game.newMacro(game.NO_FOLDER);
    local m = game.macro(id);
    m.name, m.text, m.tip = 'Nuke', '/ma "Cure" <t>\n/p Nuking!', 'Big heal, then a word to the party.';
    -- the tooltip shows its text and rules
    m.mp, m.cooldown = 50, 30;
    local a = game.resolve({ kind = 'macro', id = id });
    eq(a.desc, 'Big heal, then a word to the party.', 'its tooltip text');
    local tip = W.tipText((require('modules.ui.windows.actiontip').lines(a)));
    eq(tip:find('MP Cost 50', 1, true) ~= nil and tip:find('Cooldown 30.00s', 1, true) ~= nil, true, 'its rules in the tooltip: ' .. tip);
    -- you have 30 MP: not run
    sent = {};
    eq(game.use(a), nil, 'not run');
    eq(#sent, 0, 'nothing sent');
    eq(said[#said], 'Not enough MP for Nuke (50).', 'and said why');
    m.mp = 20;
    m.tp = 1500;
    eq(game.use(a), nil, 'TP 1200 < 1500');
    eq(said[#said], 'Not enough TP for Nuke (1500).');
    m.tp = nil;
    eq(game.use(a), 'Nuke', 'run');
    eq(sent[1], '/ma "Cure" <t>');
    game.tick(); game.tick();   -- its next line goes the frame after (modules/ui/macrolang)
    eq(sent[2], '/p Nuking!');
    -- the cooldown: the hotbar counts it down, a second press waits
    now = 110;
    eq(game.recast(a), 20, '20s left');
    sent = {};
    eq(game.use(a), nil, 'still cooling down');
    eq(said[#said], 'Nuke is not ready (20).', said[#said]);
    eq(#sent, 0);
    now = 131;
    eq(game.recast(a), 0, 'ready');
    eq(game.use(a), 'Nuke', 'run again');
    -- follow: it waits on its actions' recasts too
    m.cooldown, m.follow = nil, true;
    game.actionByName = function (class, name) if class == 'ma' and name:lower() == 'cure' then return { kind = 'ma', id = 1, name = 'Cure' }; end end
    game.recast = function (x) if x.kind == 'macro' then return realRecast(x); end return 7; end
    eq(#game.macroActions(m.text), 1, 'its /ma line is Cure');
    eq(game.recast(a), 7, 'Cure\'s recast');
    sent = {};
    eq(game.use(a), nil, 'waits on Cure');
    m.follow = nil;
    eq(game.recast(a), 0, 'not following: ready');
    -- the editor draws with its fields
    game.recast, game.actionByName = realRecast, realByName;
    local editor = require('modules.ui.windows.macroedit');
    editor.edit(id);
    eq(editor.tip[1], 'Big heal, then a word to the party.', 'the editor has its tooltip');
    eq(editor.mp[1], '20', 'and its MP');
    _G.lastIds = {};
    frames(2);
    noErrors();
    eq(_G.lastIds['##mefollow'] and _G.lastIds['##mejob'], true, 'the follow toggle drawn, under the tooltip and numbers');
    ui.wm.close('macroedit');
    game.now, game.say = realNow, realSay;
    game.macroRan = {};
    S.macros, S.macro_next = savedM, savedN;
end);

test('cast bars: 0x028 casts begin, end and are interrupted; yours with its icon and countdown, your target\'s', function ()
    local casting = require('modules.ui.casting');
    local hud = require('modules.ui.windows.hud');
    -- an action packet, bits low first
    local function action(actor, cat, arg, target, value, message)
        local b = {};
        for i = 1, 40 do b[i] = 0; end
        local function put(at, n, v)
            for i = 0, n - 1 do
                if math.floor(v / 2 ^ i) % 2 == 1 then
                    local p = at + i;
                    local k = math.floor(p / 8) + 1;
                    b[k] = b[k] + 2 ^ (p % 8);
                end
            end
        end
        put(40, 32, actor); put(72, 6, 1); put(82, 4, cat); put(86, 32, arg);
        put(150, 32, target); put(182, 4, 1); put(213, 17, value); put(230, 10, message or 327);
        local out = {};
        for i = 1, #b do out[i] = string.char(b[i]); end
        return { id = 0x028, data = table.concat(out) };
    end
    local a = casting.parse(action(1000, 8, casting.START, 2000, 1).data);
    eq(a.actor .. ' ' .. a.category .. ' ' .. a.arg .. ' ' .. a.target .. ' ' .. a.value, '1000 8 24931 2000 1', 'read back');
    local now = 100;
    local realClock, realSpell, realItem, realMove = casting.clock, casting.spellInfo, casting.itemInfo, casting.moveInfo;
    casting.clock = function () return now; end
    casting.spellInfo = function (id) return id == 1 and 'Cure' or 'Fire', 2, 0; end
    casting.itemInfo = function () return 'Warp Ring', 8; end
    casting.moveInfo = function (id) return id < 256 and 'Combo' or 'Foot Kick', id < 256 and 'ws' or 'mob', id < 256 and 0 or 3; end
    casting.casts = {};
    -- you begin Cure: your bar has its name, its icon's action and a countdown from the game's own fraction
    casting.packet_in(action(1000, 8, casting.START, 2000, 1));
    local realProgress = game.castProgress;
    game.castProgress = function () return 0.5; end
    now = 101;
    local k = hud.myCast();
    eq(k.name, 'Cure', 'your cast');
    eq(k.cast.kind .. ' ' .. k.cast.id, 'ma 1', 'what the icon shows');
    eq(casting.fmt(k.left), '01.70', "listed 2 s and the lag, a second in: 1.7 s left (the game's bar is no guide)");
    -- it lands early: the rest runs down quickly to full, stays a moment, then goes (even while the game's
    -- own bar lingers)
    local realMyId, realTimer = casting.myId, casting.spellTimer;
    casting.myId = function () return 1000; end
    casting.spellTimer = function () return 0; end
    casting.packet_in(action(1000, 4, 1, 2000, 1, 0));
    eq(casting.of(1000), nil, 'done');
    local full = hud.myCast();
    eq(full and ('%.2f %s %s'):format(full.frac, casting.fmt(full.left), full.name), '0.37 01.70 Cure', 'from where it was');
    now = 101.075;
    full = hud.myCast();
    eq(('%.2f %s'):format(full.frac, casting.fmt(full.left)), '0.69 00.85', 'running down');
    now = 101.2;
    full = hud.myCast();
    eq(full.frac .. ' ' .. casting.fmt(full.left), '1 00.00', 'full');
    now = 101.5;
    eq(hud.myCast(), nil, "gone, though the game's bar is still up");
    game.castProgress = function () return nil; end
    eq(hud.myCast(), nil, 'no bar');
    eq(math.floor(casting.learned.ma1[1] * 100 + 0.5), 100, 'Cure took you a second: next time it is a second');
    -- the server gave it no recast (as an avatar's summoning): the tooltip gives none
    now = 103;
    casting.tick();
    eq(casting.recastOf(1, 5), 0, 'the recast it really got');
    eq(casting.recastOf(2, 5), 5, 'one not cast yet: the listed');
    -- a spell not cast yet (Fire, listed 2 s), before any cast has landed: its listed time and the lag;
    -- the countdown runs at the speed of time, whatever the game's own (slower) bar does
    casting.learned, casting.speed = {}, nil;
    casting.packet_in(action(1000, 8, casting.START, 2000, 2));
    local t0 = now;
    local lastLeft, uneven, apart = nil, 0, 0;
    for f = 1, 120 do
        now = t0 + f / 60;
        local shown = math.floor((now - t0) / 2.67 * 20) / 20;
        game.castProgress = function () return shown > 0 and shown or 0.01; end
        local m = hud.myCast();
        if lastLeft and m.left > 0 and math.abs((lastLeft - m.left) - 1 / 60) > 1e-6 then uneven = uneven + 1; end
        local total = now - t0 + m.left;
        if m.left > 0 and math.abs(m.frac - (now - t0) / total) > 1e-6 then apart = apart + 1; end
        lastLeft = m.left;
    end
    eq(uneven .. ' ' .. apart, '0 0', 'a second a second; bar and countdown agree');
    now = t0 + 2.75;
    local held = hud.myCast();
    eq(held.frac .. ' ' .. casting.fmt(held.left), '1 00.00', 'not landed yet: holds, full');
    -- the game's bar goes before it lands: ours stays up
    game.castProgress = function () return nil; end
    eq(hud.myCast() ~= nil and hud.myCast().name, 'Fire', "stays up when the game's bar goes");
    -- it lands at 2.8 s: next time Fire takes 2.8 s, and a spell not cast yet its listed time x 1.4
    now = t0 + 2.8;
    casting.packet_in(action(1000, 4, 2, 2000, 1, 0));
    eq(math.floor(casting.speed * 100 + 0.5), 140, 'your casts take 1.4 x their listed time');
    game.castProgress = function () return 0.1; end
    casting.packet_in(action(1000, 8, casting.START, 2000, 3));
    eq(casting.fmt(hud.myCast().left), '02.80', 'one not cast yet: listed 2 s x 1.4');
    casting.packet_in(action(1000, 4, 3, 2000, 1, 0));
    casting.packet_in(action(1000, 8, casting.START, 2000, 2));
    now = now + 0.5;
    eq(casting.fmt(hud.myCast().left), '02.30', 'as long as it took last time');
    now = now + 2.1;
    casting.packet_in(action(1000, 4, 2, 2000, 1, 0));
    eq(('%.1f'):format(casting.length({ kind = 'ma', id = 2 })), '2.8', 'the longest of its last times (2.6 s, 2.8 s)');
    -- interrupted: the server's marker is 32 bits ("sp" and "sm", for a spell), its low 16 what counts
    now = now + 3;
    casting.packet_in(action(1000, 8, casting.START + 0x6D730000, 2000, 2));
    game.castProgress = function () return 0.2; end
    now = now + 0.5;
    eq(hud.myCast().interrupted, nil, 'casting');
    casting.packet_in(action(1000, 8, casting.INTERRUPT + 0x6D730000, 2000, 2));
    eq(hud.myCast().interrupted, true, 'interrupted (32-bit marker)');
    now = now + 2;
    game.castProgress = function () return nil; end
    eq(hud.myCast(), nil, 'gone after its flash');
    -- the server says nothing, but the game's own bar goes before the spell lands: cut short
    casting.packet_in(action(1000, 8, casting.START + 0x6D730000, 2000, 2));
    game.castProgress = function () return 0.2; end
    now = now + 0.5;
    eq(hud.myCast().interrupted, nil, 'casting again');
    game.castProgress = function () return nil; end
    now = now + 0.1;
    eq(hud.myCast().interrupted, nil, "the game's bar gone a moment: still casting");
    now = now + 0.35;
    eq(hud.myCast().interrupted, true, "gone for longer than a moment: cut short");
    now = now + 2;
    eq(hud.myCast(), nil, 'and gone');
    -- an item (0x028 category 9, the item in the result): its name and icon, over its use time
    now = now + 3;
    casting.learned, casting.speed = {}, nil;
    casting.packet_in(action(1000, 9, casting.START + 0x6D690000, 1000, 4112));
    game.castProgress = function () return 0.3; end
    local it = hud.myCast();
    eq(it.name .. ' ' .. it.cast.kind .. ' ' .. it.cast.id .. ' ' .. casting.fmt(it.left), 'Warp Ring item 4112 08.70',
        'an item: its name, its icon, its use time');
    casting.packet_in(action(1000, 5, 4112, 1000, 0, 0));
    now = now + 2;
    -- the game's bar is up but no packet said what for: what you just asked for names it (0x037: slot 5, bag 0)
    local realBag = casting.bagItem;
    casting.bagItem = function (bag, slot) return (bag == 0 and slot == 5) and 4112 or nil; end
    local use = { string.char(0x37, 0x0A, 0, 0), string.rep('\0', 10), string.char(5, 0, 0, 0) };
    casting.packet_out({ id = 0x037, data = table.concat(use) });
    game.castProgress = function () return 0.3; end
    eq(hud.myCast(), nil, "the game's bar as you ask: none until the server says (or refuses)");
    now = now + casting.HOLD;
    local asked = hud.myCast();
    eq(asked.name .. ' ' .. asked.cast.kind .. ' ' .. tostring(asked.left), 'Warp Ring item nil', 'named by what you asked for');
    now = now + 4;
    eq(hud.myCast().name, 'Casting', 'long after: unnamed');
    -- refused (0x029 from you, "Unable to use item."): no bar while the game's own still shows
    casting.packet_out({ id = 0x037, data = table.concat(use) });
    local function refusal(actor, msg)
        local function le(n, w) local t = {}; for i = 1, w do t[i] = string.char(n % 256); n = math.floor(n / 256); end return table.concat(t); end
        return { id = 0x029, data = string.char(0x29, 0x0E, 0, 0) .. le(actor, 4) .. le(actor, 4) .. le(4112, 4) .. le(0, 4)
            .. le(0, 2) .. le(0, 2) .. le(msg, 2) .. le(0, 2) };
    end
    casting.packet_in(refusal(2000, 55));
    eq(hud.myCast().name, 'Warp Ring', "someone else's refusal: yours still named");
    casting.packet_in(refusal(1000, 55));
    eq(hud.myCast(), nil, 'refused: no bar');
    game.castProgress = function () return nil; end
    eq(hud.myCast(), nil, "and the game's bar gone");
    game.castProgress = function () return 0.2; end
    eq(hud.myCast(), nil, 'a later bar: held a moment');
    now = now + casting.HOLD;
    eq(hud.myCast().name, 'Casting', 'then shown');
    game.castProgress = function () return nil; end
    eq(hud.myCast(), nil, 'gone');
    casting.packet_out({ id = 0x037, data = table.concat(use) });
    game.castProgress = function () return 0.05; end
    eq(hud.myCast(), nil, 'asked: the game shows its bar at once; none yet');
    now = now + 0.2;
    casting.packet_in(refusal(1000, 55));
    now = now + casting.HOLD;
    eq(hud.myCast(), nil, 'refused while held: never shown');
    game.castProgress = function () return nil; end
    casting.packet_out({ id = 0x037, data = table.concat(use) });
    casting.packet_in(refusal(1000, 56));
    now = now + 0.5;
    casting.packet_in(action(1000, 9, casting.START + 0x6D690000, 1000, 4112));
    game.castProgress = function () return 0.1; end
    eq(hud.myCast().name, 'Warp Ring', 'used after all: shown');
    casting.packet_in(action(1000, 5, 4112, 1000, 0, 0));
    now = now + 4;
    casting.bagItem = realBag;
    game.castProgress = function () return nil; end
    -- a ranged attack (12 begins, 2 ends): its bar while the game shows one; once one has landed, its length
    casting.packet_in(action(1000, 12, casting.START, 2000, 0));
    eq(hud.myCast(), nil, 'no bar of the game: none');
    game.castProgress = function () return 0.4; end
    local ra = hud.myCast();
    eq(ra.name .. ' ' .. ra.frac .. ' ' .. tostring(ra.left), 'Ranged Attack 0.4 nil', "the game's bar, no countdown yet");
    now = now + 1.2;
    casting.packet_in(action(1000, 2, 0, 2000, 30, 352));
    casting.packet_in(action(1000, 12, casting.START, 2000, 0));
    eq(casting.fmt(hud.myCast().left), '01.20', 'the next one: as long as the last');
    casting.packet_in(action(1000, 2, 0, 2000, 30, 352));
    game.castProgress = function () return nil; end
    casting.learned, casting.speed, casting.done = {}, nil, {};
    casting.myId, casting.spellTimer, casting.seenRecast = realMyId, realTimer, {};
    now = 101;
    game.castProgress = function () return nil; end
    -- an enemy readies a move, then is interrupted: a red bar for a second
    casting.packet_in(action(3000, 7, casting.START, 1000, 300));
    eq(casting.of(3000).name, 'Foot Kick');
    eq(casting.of(3000).kind, 'mob');
    casting.packet_in(action(4000, 7, casting.START, 3000, 1));
    eq(casting.of(4000), nil, 'a weapon skill is at once: no bar');
    casting.moveInfo = realMove;
    eq(casting.readyTime(323), 3, "a move's ready time from the server's mob_skills");
    eq(casting.readyTime(315), 1.5, 'most: 1.5 s');
    casting.moveInfo = function (id) return 'Foot Kick', 'mob', 3; end
    local realEntity = game.entity;
    game.entity = function (i)
        local e = realEntity(i) or realEntity(2) or realEntity(1) or { name = 'Goblin', dist = 5, hpp = 100 };
        e.serverId = 3000;
        return e;
    end
    now = 101.5;
    local t = hud.targetCast();
    eq(t.name, 'Foot Kick', "your target's cast");
    eq(casting.fmt(t.left), '02.50', 'its countdown');
    casting.packet_in(action(3000, 7, casting.START, 1000, 300, 0));
    eq(hud.targetCast().interrupted, true, 'interrupted');
    now = 103;
    eq(hud.targetCast(), nil, 'gone after its flash');
    -- an item; a cast that never ends is dropped
    casting.packet_in(action(3000, 9, casting.START, 3000, 28540));
    eq(casting.of(3000).name, 'Warp Ring');
    now = 120;
    eq(casting.of(3000), nil, 'dropped once long past its time');
    -- both bars draw (and are HUD elements, in HUD Layout and Windows > On screen)
    casting.packet_in(action(3000, 8, casting.START, 1000, 2));
    casting.packet_in(action(1000, 9, casting.START, 1000, 4112));
    game.castProgress = function () return 0.3; end
    eq(ui.wm.defs.castbar.hud and ui.wm.defs.targetcast.hud, true, 'HUD elements');
    eq(ui.wm.defs.castbar.visible(), true, 'shown while casting');
    eq(ui.wm.defs.targetcast.docked, 'target', "the target's cast is drawn on the target bar");
    local listed = {};
    for _, def in ipairs(require('modules.ui.hudlayout').elements()) do listed[def.id] = true; end
    eq(listed.targetcast == nil and listed.target, true, 'so HUD Layout moves the target bar only');
    ui.wm.open('castbar'); ui.wm.open('targetcast'); ui.wm.open('target');
    eq(hud.interruptible(hud.targetCast(), { isMob = true }), true, "a monster's spell pulses");
    eq(hud.interruptible(hud.targetCast(), { isMob = false }), false, "a friend's does not");
    frames(2);
    noErrors();
    casting.clock, casting.spellInfo, casting.itemInfo, casting.moveInfo = realClock, realSpell, realItem, realMove;
    game.castProgress, game.entity = realProgress, realEntity;
    casting.casts = {};
end);

test('cast bar: a packet the game sends again (the same sync, not yet acknowledged) is asked once', function ()
    local casting = require('modules.ui.casting');
    local realBag, realClock = casting.bagItem, casting.clock;
    local t = 100;
    casting.clock = function () return t; end
    casting.bagItem = function (bag, slot) return (bag == 0 and slot == 5) and 4112 or nil; end
    local function use(sync) return string.char(0x37, 0x0A, sync, 0x12) .. string.rep(' ', 10) .. string.char(5, 0, 0, 0); end
    casting.asked, casting.lastOut = nil, nil;
    casting.packet_out({ id = 0x037, data = use(0x34) });
    eq(casting.asked.at, 100, 'asked');
    t = 100.43;
    casting.packet_out({ id = 0x037, data = use(0x34) });
    eq(casting.asked.at, 100, 'sent again: the same ask');
    casting.packet_out({ id = 0x037, data = use(0x35) });
    eq(casting.asked.at, 100.43, 'another press (another sync): a new ask');
    casting.asked, casting.lastOut = nil, nil;
    casting.bagItem, casting.clock = realBag, realClock;
end);

test('statuses: what lands on the target (0x028) with timers, wears off (0x029), party lists (0x076), only yours', function ()
    local st = require('modules.ui.statuses');
    local casting = require('modules.ui.casting');
    local hud = require('modules.ui.windows.hud');
    local realClock, realMe = st.clock, st.myId;
    local now = 10;
    st.clock = function () return now; end
    st.myId = function () return 1000; end
    st.on, st.party = {}, {};
    -- an action packet: one target, one result (and an added effect if given)
    local function action(actor, cat, param, target, value, message, proc)
        local b = {};
        for i = 1, 48 do b[i] = 0; end
        local function put(at, n, v)
            for i = 0, n - 1 do
                if math.floor(v / 2 ^ i) % 2 == 1 then
                    local p = at + i;
                    local k = math.floor(p / 8) + 1;
                    b[k] = b[k] + 2 ^ (p % 8);
                end
            end
        end
        put(40, 32, actor); put(72, 6, 1); put(82, 4, cat); put(86, 16, param);
        put(150, 32, target); put(182, 4, 1); put(213, 17, value); put(230, 10, message);
        if proc then put(271, 1, 1); put(282, 17, proc[1]); put(299, 10, proc[2]); end
        local out = {};
        for i = 1, #b do out[i] = string.char(b[i]); end
        return { id = 0x028, data = table.concat(out) };
    end
    local a = st.actions(action(1000, 4, 58, 3000, 4, 236, { 13, 160 }).data);
    eq(a.actor .. ' ' .. a.category .. ' ' .. a.param .. ' ' .. a.targets[1].id, '1000 4 58 3000', 'read back');
    eq(a.targets[1].results[1].message .. ' ' .. a.targets[1].results[1].value, '236 4', 'the result');
    eq(a.targets[1].results[1].procMessage .. ' ' .. a.targets[1].results[1].procValue, '160 13', 'its added effect');
    eq(casting.parse(action(1000, 4, 58, 3000, 4, 236).data).target, 3000, 'the cast bars read the same packet');
    -- you Paralyze it (spell 58: 120 s on the server); someone else Dias it (spell 23: damage, then Dia 60 s)
    st.packet_in(action(1000, 4, 58, 3000, 4, 236));
    st.packet_in(action(2000, 4, 23, 3000, 12, 2));
    st.packet_in(action(2000, 1, 0, 3000, 13, 1, { 13, 160 }));   -- an added effect: Slow, no timer
    now = 40;
    local list = st.of(3000);
    eq(#list, 3, 'three on it');
    eq(list[1].id .. ' ' .. st.fmt(list[1].left) .. ' ' .. tostring(list[1].mine), '4 1m true', 'Paralysis: yours, a minute and a half left');
    eq(list[2].id .. ' ' .. st.fmt(list[2].left) .. ' ' .. tostring(list[2].mine), '134 30s false', "Dia: someone else's");
    eq(list[3].id .. ' ' .. st.fmt(list[3].left), '13 ', 'Slow: no timer');
    eq(#st.of(3000, { mine = true }), 1, 'only yours');
    -- Paralysis wears off (0x029, message 204, the status in param); Dia runs out
    local m = { string.char(0x29, 0x0E, 0, 0) };
    local function u32(v) return string.char(v % 256, math.floor(v / 256) % 256, math.floor(v / 65536) % 256, 0); end
    m[2] = u32(3000); m[3] = u32(3000); m[4] = u32(4); m[5] = u32(0); m[6] = string.char(0, 0, 0, 0);
    m[7] = string.char(204, 0, 0, 0);
    st.packet_in({ id = 0x029, data = table.concat(m) });
    now = 71;
    list = st.of(3000);
    eq(#list .. ' ' .. list[1].id, '1 13', 'Paralysis wore off, Dia ran out');
    -- it dies
    m[7] = string.char(6, 0, 0, 0);
    st.packet_in({ id = 0x029, data = table.concat(m) });
    eq(#st.of(3000), 0, 'gone with it');
    -- a party member's list (0x076): Protect (40) and a status over 255 (2 high bits: 1, low byte 0x10 = 272)
    local p = {};
    for i = 1, 0x04 + 0x30 * 5 do p[i] = 0; end
    local base = 0x04;
    p[base + 1], p[base + 2] = 0xB8, 0x0B;                  -- id 3000
    for j = 0, 31 do p[base + 0x10 + j + 1] = 255; end
    p[base + 0x10 + 1], p[base + 0x10 + 2] = 40, 0x10;
    p[base + 8 + 1] = 4;                                    -- status 2's high bits (bits 2-3): 1
    local chars = {};
    for i = 1, #p do chars[i] = string.char(p[i]); end
    st.packet_in({ id = 0x076, data = table.concat(chars) });
    st.packet_in(action(1000, 4, 43, 3000, 40, 230));        -- you cast Protect on them
    list = st.of(3000);
    eq(list[1].id .. ' ' .. list[2].id, '40 272', 'their statuses');
    eq(#st.of(3000, { mine = true }) .. ' ' .. st.of(3000, { mine = true })[1].id, '1 40', 'only the one you gave');
    -- the target bar and party list draw them
    local realEntity, realParty = require('modules.ui.game').entity, require('modules.ui.game').party;
    local game = require('modules.ui.game');
    game.entity = function (i)
        local e = realEntity(i) or realEntity(2) or realEntity(1) or { name = 'Goblin', dist = 5, hpp = 100, targets = 0, claim = 0 };
        e.serverId = 3000;
        return e;
    end
    ui.wm.open('target'); ui.wm.open('party');
    eq(#hud.targetStatuses(game.entity(1)), 2, "on the target's bar");
    frames(2);
    noErrors();
    game.entity, game.party = realEntity, realParty;
    st.clock, st.myId = realClock, realMe;
    st.on, st.party = {}, {};
end);

test("party list: FFXIV's rows (role-framed job icon, slot, Lv, name, HP / MP, statuses over a TP gauge)", function ()
    local st = require('modules.ui.statuses');
    local hud = require('modules.ui.windows.hud');
    local theme = require('modules.ui.theme');
    -- the SDK's lists, however they come: counted from 0, from 1, or an array it indexes
    eq(table.concat(game.listValues({ [0] = 40, [1] = 255, [2] = 3 }, 3), ' '), '40 255 3', 'from 0');
    eq(table.concat(game.listValues({ 40, 255, 3 }, 3), ' '), '40 255 3', 'from 1');
    local ud = newproxy(true);
    getmetatable(ud).__index = function (_, i) return ({ [0] = 7, [1] = 8 })[i]; end
    eq(game.listValues(ud, 2)[1] .. ' ' .. game.listValues(ud, 2)[2], '7 8', 'an indexed array');
    eq(game.listValues(5, 2), nil, 'a number is no list');
    local realBuffs = player.GetBuffs;
    player.GetBuffs = function () return { 40, 116, 255, 255 }; end   -- from 1: each once, none lost
    eq(table.concat(game.buffs(), ' '), '40 116', 'your buffs, counted from 1');
    player.GetBuffs = function () return { [0] = 40, [1] = 116, [2] = -1 }; end
    eq(table.concat(game.buffs(), ' '), '40 116', 'counted from 0, -1 empty');
    -- your own row shows your buffs, with 0x063's timer, even when your server id reads 0 (alone)
    local realClock, realMe = st.clock, st.myId;
    local now = 100;
    st.clock = function () return now; end
    st.myId = function () return 0; end
    st.on, st.party, st.self = {}, {}, { { id = 116, ends = 130 } };
    local mine = hud.memberStatuses({ slot = 0, serverId = 0 });
    eq(#mine .. ' ' .. mine[1].id .. ' ' .. mine[2].id .. ' ' .. st.fmt(mine[2].left), '2 40 116 30s', 'yours, with a timer');
    st.myId = function () return 1000; end
    eq(#hud.memberStatuses({ slot = 0, serverId = 1000 }), 2, 'and by your id');
    -- a member's statuses from the game's party status memory (no 0x076 seen since XIHQ loaded):
    -- slot 1 is Pal (1001): Protect, and 272 (low byte 0x10, high bits 1 for the second)
    local realP = {};
    for _, k in ipairs({ 'GetStatusIconsServerId', 'GetStatusIcons', 'GetStatusIconsBitMask' }) do realP[k] = rawget(party, k); end
    party.GetStatusIconsServerId = function (_, slot) return slot == 1 and 1001 or 0; end
    party.GetStatusIcons = function (_, slot)
        local t = { [0] = 40, [1] = 0x10 };
        for j = 2, 31 do t[j] = 255; end
        return t;
    end
    party.GetStatusIconsBitMask = function () return 4; end
    eq(table.concat(st.fromMemory(1001), ' '), '40 272', "the game's memory");
    eq(st.fromMemory(1002), nil, 'nobody in the memory with that id');
    local pal = game.party()[2];
    eq(pal.slot .. ' ' .. pal.serverId, '1 1001', 'Pal is the second row');
    local theirs = hud.memberStatuses(pal);
    eq(#theirs .. ' ' .. theirs[1].id .. ' ' .. theirs[2].id, '2 40 272', "on Pal's row");
    -- TP: 0 to 3000, ready (gold) from 1000
    local k = hud.tpLook(0);
    eq(k.frac .. ' ' .. tostring(k.ready), '0 false', 'no TP');
    eq(tostring(hud.tpLook(999).ready), 'false', '999: not yet');
    k = hud.tpLook(1000);
    eq(tostring(k.ready) .. ' ' .. math.floor(k.frac * 3 + 0.5), 'true 1', '1000: ready, a third');
    eq(k.col, hud.TP_READY_COL, 'gold when ready');
    eq(hud.tpLook(500).col, hud.TP_COL, 'blue before');
    eq(hud.tpLook(3500).frac, 1, 'full at 3000');
    -- a row as FFXIV's: the icon at the left; HP long and MP short under the name, a thin TP gauge under those;
    -- the statuses to the right
    for _, sc in ipairs({ 1, 1.5 }) do
        local L = hud.partyLayout(100, 200, 500 * sc, sc);
        eq(L.arrow < L.icon[1], true, "room for the target's arrow at the left");
        eq(L.icon[3] < L.badge[1] and L.badge[1] == L.hp[1], true, "icon, then the slot badge over the HP bar's start");
        eq(L.hp[2] < L.mp[1] and L.mp[2] <= 100 + L.main, true, 'HP then MP, inside the main part');
        eq((L.hp[2] - L.hp[1]) > 2 * (L.mp[2] - L.mp[1]), true, 'HP the long one');
        eq(L.statuses[1] > L.mp[2], true, 'the statuses to the right of MP');
        eq(L.tp[1] == L.hp[1] and L.tp[2] < L.tpNum[1] and L.tpNum[1] == L.mp[2], true,
            'TP under HP and MP, its number at its right, under MP\'s');
        eq(L.tpBar[1] > L.nums and L.tpNum[2] > L.nums, true, 'under the HP and MP numbers');
        eq(L.tpBar[2] <= 200 + hud.PARTY_ROW * sc, true, 'inside the row');
        eq(math.floor((L.statuses[3] + 2 * sc) / ((hud.PARTY_ICON + 3) * sc)), 9, 'nine statuses fit in a row');
        eq(L.bars[1] < L.bars[2] and L.nums >= L.bars[2], true, 'the numbers under the bars');
    end
    local narrow = hud.partyLayout(0, 0, hud.PARTY_MAIN, 1);
    eq(narrow.statuses[3] == 0 and narrow.tp[2] > narrow.tp[1], true, 'no room for statuses: TP still under HP and MP');
    -- roles: the frame's colour (tanks blue, healers green, the rest red)
    eq(hud.role(7) .. ' ' .. hud.role(22) .. ' ' .. hud.role(13), 'tank tank tank', 'PLD, RUN, NIN');
    eq(hud.role(3) .. ' ' .. hud.role(20) .. ' ' .. hud.role(5) .. ' ' .. hud.role(21), 'healer healer healer healer', 'WHM, SCH, RDM, GEO');
    eq(hud.role(1) .. ' ' .. hud.role(10) .. ' ' .. hud.role(17) .. ' ' .. hud.role(15), 'dps dps dps dps', 'WAR, BRD, COR, SMN');
    eq(hud.role(0), 'none', 'no job');
    -- every job has a glyph on FFXIV's sheet, each its own, inside the sheet's 5 x 9 cells
    local used = {};
    for j = 1, 22 do
        local u0, v0, u1, v1 = hud.jobGlyphUV(j);
        eq(u0 ~= nil and u0 < u1 and v0 < v1 and u1 <= 560 / 1024 and v1 <= 1008 / 1024, true, 'glyph for job ' .. j);
        local key = math.floor(u0 * 1024 / 112) .. ',' .. math.floor(v0 * 1024 / 112);
        eq(used[key], nil, 'job ' .. j .. ' shares a glyph');
        used[key] = true;
    end
    eq(hud.jobGlyphUV(0), nil, 'no job, no glyph');
    -- the header, by party size; the list's height with it
    eq(hud.partyTitle(1) .. '|' .. hud.partyTitle(3) .. '|' .. hud.partyTitle(6), '|PARTY|FULL PARTY', 'header');
    eq(hud.partyHeight({ {} }, {}), hud.PARTY_ROW, 'alone: one row, no header');
    -- alone, no list: it shows once anyone joins (a Trust too), or with an alliance
    eq(hud.partyShown({}, {}), false, 'no one: no list');
    eq(hud.partyShown({ { name = 'Me' } }, {}), false, 'alone: no list');
    eq(hud.partyShown({ { name = 'Me' }, { name = 'Shantotto', trust = true } }, {}), true, 'with a Trust');
    eq(hud.partyShown({ { name = 'Me' }, { name = 'Pal' } }, {}), true, 'with someone');
    eq(hud.partyShown({ { name = 'Me' } }, { { letter = 'B', members = { {} } } }), true, 'in an alliance');
    local partyDef;
    for _, d in ipairs(hud.defs()) do if d.id == 'party' then partyDef = d; end end
    eq(type(partyDef.visible), 'function', 'the party element hides by it');
    eq(hud.partyHeight({ {}, {} }, { { letter = 'B', members = { {}, {}, {} } } }),
        hud.PARTY_HEAD + 2 * hud.PARTY_ROW + 6 + hud.ALLY_HEAD + 3 * hud.ALLY_ROW, 'two of you and an alliance party of three');
    eq(hud.fit('Marielle Ramuhrrrrrrr', 60, 16, true):sub(-3), '...', 'a long name cut');
    eq(hud.fit('Pal', 60, 16, true), 'Pal', 'a short one kept');
    -- FFXIV's name display; FFXI's one-word names stay whole but for Initials, and Trusts' always
    local function names(n, trust)
        local out = {};
        for _, m in ipairs(hud.NAME_MODES) do out[#out + 1] = hud.displayName(n, m[1], trust); end
        return table.concat(out, '|');
    end
    eq(names('Naoki Gaiha'), 'Naoki Gaiha|Naoki G.|N. Gaiha|N. G.', 'two words');
    eq(names('Natghast'), 'Natghast|Natghast|Natghast|N.', 'one word');
    eq(names('Shantotto II', true), 'Shantotto II|Shantotto II|Shantotto II|Shantotto II', 'a Trust');
    eq(hud.displayName('Pal', nil), 'Pal', 'no setting: whole');
    -- drawn: each row's HP, MP and TP numbers and its icons
    local texts, images = {}, 0;
    local realDL = imgui.GetWindowDrawList;
    imgui.GetWindowDrawList = function ()
        return setmetatable({
            AddText = function (_, _, _, t) texts[#texts + 1] = t; end,
            AddImage = function () images = images + 1; end,
        }, { __index = function () return function () end; end });
    end
    local realIcon = resource.GetStatusIconById;
    resource.GetStatusIconById = function () return { Description = { 'Protect' } }; end   -- no picture: a lettered tile
    -- what the other HUD elements draw (your HP / MP / TP bars), then the party list on top of that
    ui.wm.close('party');
    frames(1);
    local before = {};
    for _, t in ipairs(texts) do before[t] = (before[t] or 0) + 1; end
    texts = {};
    -- your target (index 5, a monster) is after Pal (index 2): Pal's row has FFXIV's A
    local realEnt = game.entity;
    game.entity = function (i)
        local e = realEnt(i);
        if e and i == 5 then e.isMob, e.targets = true, 2; end
        return e;
    end
    S.party_names = 'initials';
    ui.wm.open('party');
    frames(1);
    noErrors();
    game.entity = realEnt;
    S.party_names = nil;
    local seen = {};
    for _, t in ipairs(texts) do seen[t] = (seen[t] or 0) + 1; end
    for t, n in pairs(before) do seen[t] = (seen[t] or 0) - n; end
    -- (outlined text is drawn five times: four rims and the text)
    eq(seen['1200'], 10, 'TP under each row');
    eq(seen['30'], 10, 'MP under each row, a plain number');
    eq(seen['80'], 10, 'HP under each row');
    eq(seen['PARTY'], 5, 'the header');
    eq(seen['1'] .. ' ' .. seen['2'], '2 2', 'the slot numbers (and their shadows)');
    eq(seen['Lv'], 10, 'Lv on each row');
    eq(seen['P.'], 5, 'the name, as Initials');
    eq(seen['A'], 5, 'A under the icon of the one your target is after');
    eq(seen['WHM'], 4, 'the job tag in the icon (no FFXIV look here)');
    eq((seen['Pr'] or 0) >= 4, true, "a status with no picture still shows (yours and Pal's Protect)");
    -- /xihq statuscheck: what it sees, without failing
    local report = table.concat(st.check(), '\n');
    eq(report:find('error') == nil, true, 'statuscheck ran: ' .. report);
    eq(report:find('Pal %[slot 1, id 1001%]: 2 shown: 40%(no icon%) 272%(no icon%) %(game memory%)') ~= nil, true,
        "Pal's line: " .. report);
    imgui.GetWindowDrawList = realDL;
    resource.GetStatusIconById = realIcon;
    for k2, v in pairs(realP) do party[k2] = v; end
    player.GetBuffs = realBuffs;
    st.clock, st.myId = realClock, realMe;
    st.on, st.party, st.self = {}, {}, {};
end);

test("levels: /check's level, else widescan's, else the server's spawn levels; ?? for notorious monsters", function ()
    local lv = require('modules.ui.levels');
    local hud = require('modules.ui.windows.hud');
    local realData = lv.data;
    lv.data, lv.blocks, lv.checked, lv.scanned = { [4196] = '1:3-4 6-59:1 111:5-6n 200:12' }, {}, {}, {};
    local B = 4196 * 4096;
    local function mob(idx) return { isMob = true, serverId = B + idx, index = idx }; end
    eq(lv.of(mob(1)), '3-4', 'a range');
    eq(lv.of(mob(30)), '1', 'inside a run');
    eq(lv.of(mob(111)), '??', 'notorious');
    eq(lv.of(mob(60)), nil, 'not in the data');
    -- widescan lists it at 4; /check says 3
    local w = string.char(0xF4, 0x08, 0, 0, 1, 0, 4, 2);
    lv.packet_in({ id = 0x0F4, data = w });
    eq(lv.of(mob(1)), '4', 'widescan');
    local function u32(v) return string.char(v % 256, math.floor(v / 256) % 256, math.floor(v / 65536) % 256, math.floor(v / 16777216) % 256); end
    local function msg(target, param, message)
        return { id = 0x029, data = string.char(0x29, 0x0E, 0, 0) .. u32(1) .. u32(target) .. u32(param) .. u32(0)
            .. string.char(0, 0, 1, 0, message, 0, 0, 0) };
    end
    lv.packet_in(msg(B + 1, 3, 174));
    eq(lv.of(mob(1)), '3', "/check's level");
    lv.packet_in(msg(B + 200, 0, 249));
    eq(lv.of(mob(200)), '??', 'impossible to gauge');
    lv.packet_in(msg(B + 1, 0, 6));
    eq(lv.of(mob(1)), '3-4', 'it died: back to the spawn levels');
    eq(hud.level(mob(111)), '??', 'the target bar asks the same');
    eq(lv.of({ isMob = false, serverId = 99999 }), nil, "a stranger's: not known");
    lv.data, lv.blocks, lv.checked, lv.scanned = realData, {}, {}, {};
    eq(type(lv.spawn(17186817)), 'number', "the generated data: West Ronfaure's first crab");
end);

-- fame's stand-ins: a clock, files in memory, a character, a zone and the NPCs in it
local function fameStubs()
    local fame = require('modules.ui.fame');
    local real = {};
    for _, k in ipairs({ 'clock', 'readFile', 'writeFile', 'mkdir', 'me', 'zone', 'npcName', 'serverKey', 'root', 'available' }) do
        real[k] = fame[k];
    end
    local st = { now = 50, files = {}, me = 'Soren', zone = 236, npcs = {} };
    fame.clock = function () return st.now; end
    fame.readFile = function (path) return st.files[path]; end
    fame.writeFile = function (path, text) st.files[path] = text; return true; end
    fame.mkdir = function () end
    fame.me = function () return st.me; end
    fame.zone = function () return st.zone; end
    fame.npcName = function (i) return st.npcs[i]; end
    fame.serverKey = function () return 'forever'; end
    fame.root = function () return 'C:\\fake\\'; end
    fame.available = function () return true; end
    fame.serverHas = nil;
    fame.reset();
    st.restore = function ()
        for k, v in pairs(real) do fame[k] = v; end
        fame.serverHas = nil;
        fame.reset();
    end
    return fame, st;
end

-- what a 0x1F0 packet says
local function channelText(p)
    local t = {};
    for i = 9, #p.data do if p.data[i] == 0 then break; end t[#t + 1] = string.char(p.data[i]); end
    return table.concat(t);
end

-- an event packet as the server sends it: 0x034 with numbers, else 0x032
local function eventPacket(index, event, params)
    local pkt = require('modules.ui.pkt');
    local t;
    if params then
        t = pkt.new(0x034, 0x34);
        for i = 0, 7 do pkt.u32(t, 0x08 + i * 4, params[i] or 0); end
        pkt.u16(t, 0x28, index); pkt.u16(t, 0x2C, event);
        return { id = 0x034, data = pkt.bytes(t) };
    end
    t = pkt.new(0x032, 0x14);
    pkt.u16(t, 0x08, index); pkt.u16(t, 0x0C, event);
    return { id = 0x032, data = pkt.bytes(t) };
end

test('fame: asked of the server where it answers, hidden while asked; never typed', function ()
    local fame, st = fameStubs();
    local sentBefore = #sent;
    -- levels and how far to the next
    local l, f, need = fame.progress(0);
    eq(l, 1); eq(f, 0); eq(need, 50);
    l, f, need = fame.progress(275);
    eq(l, 4, 'level from points'); eq(f, 0.5, 'half way to 5'); eq(need, 325);
    l, f, need = fame.progress(700, 9);
    eq(l, 9); eq(f, 1); eq(need, nil, 'nothing past 9');
    l, f, need = fame.progress(nil, 5);
    eq(l, 5, 'the level alone'); eq(need, nil, 'no points, nothing to the next');
    -- asking: the editor's fame query and the GM report, over the add-on channel
    local before = #packets;
    eq(fame.ask(), true, 'asked');
    eq(#packets, before + 2, 'two packets');
    eq(packets[before + 1].id, 0x1F0, 'the add-on channel');
    eq(packets[before + 1].data[5], 1, 'its version');
    eq(#packets[before + 1].data % 4, 0, 'padded to 4');
    eq(channelText(packets[before + 1]), '!xifedit query fame', 'the editor question');
    eq(channelText(packets[before + 2]), '!getfame', 'the GM report');
    eq(fame.ask(), false, 'not twice at once');
    eq(fame.status(), 'Asking...');
    -- the editor's answer: every area in the era, hidden
    local e = { mode_modified = 151, message_modified = 'xifedit:fame|0=613/9,1=275/4,2=130/3,3=340/5,4=60/2,5=20/1' };
    fame.text_in(e);
    eq(e.blocked, true, 'fame line hidden');
    eq(fame.get(0).level, 9, "San d'Oria"); eq(fame.get(3).points, 340, 'Jeuno'); eq(fame.get(4).level, 2, 'Selbina / Rabao');
    eq(fame.get(15), nil, 'Adoulin not in this era');
    fame.text_in({ mode_modified = 151, message_modified = 'xifedit:end|query' });
    eq(fame.editorDone, true, 'editor answered');
    eq(#packets, before + 2, 'no more questions');
    -- the GM report: read and hidden while asked
    e = { mode_modified = 151, message_modified = 'Fame Report for player: Soren' };
    fame.text_in(e);
    eq(e.blocked, true, 'report header hidden');
    e = { mode_modified = 151, message_modified = 'Area 15 (ADOULIN): 500 (Level: 7)' .. string.char(0x07) };
    fame.text_in(e);
    eq(e.blocked, true, 'area line hidden');
    eq(fame.get(15).level, 7, 'Adoulin from the GM report');
    st.now = 60;
    fame.tick();
    eq(fame.serverHas, true, 'the server answers');
    eq(fame.status(), nil, 'nothing to say');
    -- once the wait is over, the same lines (asked for by someone else) are read but left in the log
    e = { mode_modified = 151, message_modified = 'Area 4 (SELBINA_RABAO): 90 (Level: 2)' };
    fame.text_in(e);
    eq(e.blocked, nil, 'not hidden when not asked');
    eq(fame.get(4).points, 90, 'still read');
    e = { mode_modified = 9, message_modified = 'Hello there' };
    fame.text_in(e);
    eq(e.blocked, nil, 'other lines alone');
    -- an editor from before "query fame": an empty answer, so its state is asked for (four areas)
    st.now = 200;
    fame.ask();
    fame.text_in({ mode_modified = 151, message_modified = 'xifedit:end|query' });
    eq(channelText(packets[#packets]), '!xifedit state', 'state asked');
    e = { mode_modified = 151, message_modified = 'xifedit:char|Soren|SMN|75|WHM|37|1000|75' };
    fame.text_in(e);
    eq(e.blocked, true, 'state lines hidden');
    fame.text_in({ mode_modified = 151, message_modified = 'xifedit:nation|1|10,3,1|4000|12|sandoria=613/9,bastok=50/2,windurst=130/3,norg=0/1' });
    eq(fame.get(1).points, 50, 'Bastok'); eq(fame.get(5).level, 1, 'Norg');
    fame.text_in({ mode_modified = 151, message_modified = 'xifedit:end|state' });
    eq(fame.editorDone, true, 'state answered');
    st.now = 210;
    e = { mode_modified = 151, message_modified = 'xifedit:refused|hosting|Your world is hosting co-op.' };
    fame.ask();
    fame.text_in(e);
    eq(fame.status(), 'Your world is hosting co-op.', 'the refusal said');
    -- a server without the editor and a player who isn't a GM: no answer, then it isn't asked again
    fame.serverHas = nil;
    st.now = 400;
    before = #packets;
    eq(fame.ask(), true, 'asked once');
    st.now = 403;
    fame.tick();
    eq(fame.serverHas, nil, 'still waiting');
    st.now = 407;
    fame.tick();
    eq(fame.serverHas, false, 'silent: taken to have neither');
    eq(fame.canAsk(), false, 'no more asking');
    st.now = 600;
    eq(fame.ask(), false, 'not asked again');
    fame.maybeAsk();
    eq(#packets, before + 2, 'nothing more sent');
    eq(fame.status(), nil, 'no error left standing');
    eq(#sent, sentBefore, 'nothing ever typed');
    -- not XI Forever: nothing is sent at all
    fame.serverHas = nil;
    fame.available = function () return false; end
    eq(fame.ask(), false, 'elsewhere not asked');
    st.restore();
end);

test('fame: the fame checkers say it, kept per character and server', function ()
    local fame, st = fameStubs();
    fame.serverHas = false;
    eq(fame.checker(1), 'Flaco, Port Bastok', 'who tells Bastok');
    eq(fame.checker(7), nil, 'no one tells Tahrongi');
    -- Flaco: event 210 + level, no numbers (0x032)
    st.zone, st.npcs[20] = 236, 'Flaco';
    fame.packet_in(eventPacket(20, 215));
    eq(fame.get(1).level, 5, 'Bastok level'); eq(fame.get(1).points, nil, 'no points'); eq(fame.get(1).src, 'npc');
    -- someone else in Port Bastok with an event in that range: not Flaco
    st.npcs[21] = 'Dalba';
    fame.packet_in(eventPacket(21, 218));
    eq(fame.get(1).level, 5, 'another NPC ignored');
    -- Namonutice: event 31 with your points
    st.zone, st.npcs[30] = 230, 'Namonutice';
    fame.packet_in(eventPacket(30, 31, { [0] = 340 }));
    eq(fame.get(0).points, 340, "San d'Oria points"); eq(fame.get(0).level, 5, 'its level');
    fame.packet_in(eventPacket(30, 32, { [0] = 999 }));
    eq(fame.get(0).points, 340, 'another of its events ignored');
    -- Zabirego-Hajigo: 687 + level, 784 at 9; Waylea and Vaultimand count from their first event
    st.zone, st.npcs[40] = 238, 'Zabirego-Hajigo';
    fame.packet_in(eventPacket(40, 784));
    eq(fame.get(2).level, 9, 'Windurst at 9');
    st.zone, st.npcs[50] = 247, 'Waylea';
    fame.packet_in(eventPacket(50, 57));
    eq(fame.get(4).level, 1, 'Selbina / Rabao at 1');
    st.zone, st.npcs[60] = 252, 'Vaultimand';
    fame.packet_in(eventPacket(60, 103));
    eq(fame.get(5).level, 4, 'Norg at 4');
    -- Iyvah Halohm: event 562, the level in its second number
    st.zone, st.npcs[70] = 257, 'Iyvah Halohm';
    fame.packet_in(eventPacket(70, 562, { [0] = 0, [1] = 3 }));
    eq(fame.get(15).level, 3, 'Adoulin');
    -- a checker saying the same level keeps the points known before
    st.zone = 236;
    fame.packet_in(eventPacket(20, 215));
    st.zone = 230;
    fame.packet_in(eventPacket(30, 31, { [0] = 340 }));
    eq(fame.get(0).points, 340, 'points kept');
    -- kept: the same character finds it again, another finds its own
    local file;
    for path, text in pairs(st.files) do file = path; eq(text:find('points = 340', 1, true) ~= nil, true, 'saved'); end
    eq(file:find('fame\\forever_Soren.lua', 1, true) ~= nil, true, 'per server and character: ' .. tostring(file));
    st.me = 'Mei';
    eq(fame.get(1), nil, "another character's own");
    st.me = 'Soren';
    eq(fame.get(1).level, 5, 'found again');
    eq(fame.get(0).points, 340, 'with its points');
    st.restore();
end);

test('Character: the Reputation page draws, known or not; Refresh only where the server answers', function ()
    local ch = require('modules.ui.windows.character');
    local fame, st = fameStubs();
    local rep;
    for n, name in ipairs(ch.PAGES) do if name == 'Reputation' then rep = n; end end
    eq(rep ~= nil, true, 'a Reputation tab');
    ui.wm.open('character');
    ch.page = rep;
    _G.lastIds = {};
    local before = #packets;
    frames(2);
    noErrors();
    eq(_G.lastIds['##fame_refresh'], true, 'Refresh drawn');
    eq(#packets >= before + 2, true, 'opening the page asks');
    -- every group with something known, a row at 9, one part way, one with the level alone
    fame.text_in({ message_modified = 'xifedit:nation|1|10,3,1|4000|12|sandoria=613/9,bastok=275/4,windurst=0/1,norg=0/1' });
    fame.text_in({ message_modified = 'Area 6 (ABYSSEA_KONSCHTAT): 90 (Level: 2)' });
    fame.text_in({ message_modified = 'Area 15 (ADOULIN): 0 (Level: 1)' });
    st.zone, st.npcs[20] = 247, 'Waylea';
    fame.packet_in(eventPacket(20, 60));
    frames(2);
    noErrors();
    -- a server that never answered: no Refresh
    fame.serverHas = false;
    _G.lastIds = {};
    frames(2);
    noErrors();
    eq(_G.lastIds['##fame_refresh'], nil, 'no Refresh');
    ch.page = 1;
    st.restore();
    ui.wm.close('character');
end);

test('Reputation: the help line while a place shown is not known', function ()
    local pages = require('modules.ui.windows.charpages');
    local fame, st = fameStubs();
    fame.serverHas = false;
    eq(pages.fameHelp(), pages.FAME_HELP, 'nothing known: help');
    -- the nations and the other towns known; Abyssea and Ulbuka not shown, so not wanted
    for id = 0, 5 do fame.known[id] = { level = 3, src = 'npc' }; end
    fame.who = st.me;
    eq(pages.fameHelp(), nil, 'all shown known: no help');
    -- Konschtat known shows Abyssea, whose other eight aren't
    fame.known[6] = { level = 2, points = 90, src = 'getfame' };
    eq(pages.fameHelp(), pages.FAME_HELP, 'Abyssea shown, not all known');
    eq(#pages.FAME_HELP <= 70, true, 'one short line');
    st.restore();
end);

-- ---------------------------------------------------------------- gear sets

-- One of the game's equip-set files (es0.dat): a header, then 20 sets of a name and 16 slots.
local function esFile(sets)
    local b = {};
    for i = 1, 0x18 + 20 * 80 do b[i] = 0; end
    b[1] = 1;
    for k, set in pairs(sets) do
        local o = 0x18 + (k - 1) * 80;
        for i = 1, #set.name do b[o + i] = set.name:byte(i); end
        for slot, it in pairs(set.items) do
            local q = o + 16 + slot * 4;
            b[q + 1] = it.bag * 4 + 1; b[q + 2] = it.index; b[q + 3] = it.id % 256; b[q + 4] = math.floor(it.id / 256);
        end
    end
    local c = {};
    for i = 1, #b do c[i] = string.char(b[i]); end
    return table.concat(c);
end

local function withGameSets(fn)
    local gs = require('modules.ui.gearsets');
    local pkt = require('modules.ui.pkt');
    local was = { userDir = gs.userDir, readFile = gs.readFile, say = gs.say };
    local file = esFile({
        [1] = { name = 'SMNIdle', items = { [0] = { bag = 0, index = 7, id = 16465 }, [4] = { bag = 8, index = 5, id = 12345 } } },
        [2] = { name = 'WARTP', items = { [0] = { bag = 0, index = 2, id = 16465 } } },
        [20] = { name = 'Style', items = { [4] = { bag = 8, index = 5, id = 12345 } } },
    });
    gs.userDir = function () return 'U\\'; end
    gs.readFile = function (path) return path == 'U\\es0.dat' and file or nil; end
    local said, out = {}, {};
    gs.say = function (text) said[#said + 1] = text; end
    pkt.out = function (id, bytes) out[#out + 1] = { id = id, bytes = bytes }; end
    S.gearsets = nil;
    gs.last = nil;
    gs.gameSets(true);
    local ok, err = pcall(fn, gs, said, out, file);
    gs.userDir, gs.readFile, gs.say = was.userDir, was.readFile, was.say;
    pkt.out = nil;
    S.gearsets = nil;
    gs.gameSets(true);
    if not ok then error(err, 0); end
end

test("gear sets: the game's equip-set files read, set N there is set N here", function ()
    withGameSets(function (gs, _, _, file)
        eq(#file, 1624, 'a file is 1624 bytes');
        local parsed = gs.parse(file, 21);
        eq(parsed[21].name, 'SMNIdle', 'its name'); eq(parsed[40].name, 'Style', 'the 20th');
        eq(parsed[22].items[0].id, 16465, 'an item'); eq(parsed[21].items[4].bag, 8, 'its bag');
        eq(parsed[21].items[4].index, 5, 'its place'); eq(parsed[23], nil, 'empty sets left out');
        local list = gs.list();
        eq(#list, 3, 'three sets'); eq(list[3].n, 20, 'numbered as the game numbers them');
        eq(gs.get(1).from, 'game', "the game's");
        eq(gs.mine(1), false, 'not changed in XIHQ');
        eq(gs.firstFree(), 3, 'the first free number');
        eq(gs.level(gs.get(2)), 1, 'the highest level its gear needs');
    end);
end);

test("gear sets: XIHQ's changes (name, glamour, delete, move) laid over the game's", function ()
    withGameSets(function (gs)
        gs.rename(1, 'Summoner idle set!!');
        eq(gs.get(1).name, 'Summoner idle s', '15 letters, as the game allows');
        eq(gs.get(1).items[0].id, 16465, "still the game's gear");
        eq(gs.mine(1), true, 'changed in XIHQ');
        gs.setGlam(1, 20);
        eq(gs.get(1).glam, 20, 'a glamour link');
        gs.delete(20);
        eq(gs.get(20), nil, 'deleted'); eq(#gs.list(), 2, 'not listed');
        gs.swap(1, 2);
        eq(gs.get(1).name, 'WARTP', 'moved up'); eq(gs.get(2).name, 'Summoner idle s', 'moved down');
        eq(gs.get(2).glam, 20, 'its glamour went with it');
        local s = gs.saveCurrent(5, 'Now');
        eq(s.items[0].id, 16465, 'what you wear saved'); eq(s.items[0].index, 2, 'from where it is'); eq(s.from, 'xihq', "XIHQ's");
    end);
end);

test('gear sets: a piece that moved is found again; the requests laid out as XiPackets has them', function ()
    withGameSets(function (gs)
        local pieces, missing = gs.resolve(gs.get(1));
        eq(#pieces, 1, 'one with you'); eq(pieces[1].slot, 0, 'main'); eq(pieces[1].bag, 0, 'inventory');
        eq(pieces[1].index, 2, 'found where it is now (saved at 7)');
        eq(#missing, 1, 'one missing'); eq(missing[1], 'Item 12345', 'named');
        local b = gs.equipBytes({ { slot = 4, bag = 8, index = 5, id = 12345 }, { slot = 0, bag = 0, index = 2, id = 16465 } });
        eq(#b, 0x48, '0x051 is 0x48 bytes'); eq(b[1], 0x51, 'id'); eq(b[2], 0x48 / 4 * 2, 'size');
        eq(b[0x04 + 1], 2, 'count'); eq(b[0x08 + 1], 5, 'place'); eq(b[0x08 + 2], 4, 'slot'); eq(b[0x08 + 3], 8, 'bag');
        eq(b[0x0C + 1], 2, 'the second piece');
        local l = gs.lockBytes({ { slot = 4, bag = 8, index = 5, id = 12345 } });
        eq(#l, 0x88, '0x053 is 0x88 bytes'); eq(l[1], 0x53, 'id');
        eq(l[0x04 + 1], 1, 'count'); eq(l[0x05 + 1], 3, 'mode 3: set');
        eq(l[0x08 + 1], 5, 'place'); eq(l[0x08 + 2], 4, 'slot'); eq(l[0x08 + 3], 8, 'bag');
        eq(l[0x0C + 1] + l[0x0C + 2] * 256, 12345, 'the item');
    end);
end);

test("gear sets: /equipset N goes through XIHQ only for XIHQ's sets; a glamour link locks the look", function ()
    withGameSets(function (gs, said, out)
        eq(gs.command('/equipset 2'), false, "the game's own set: the game does it");
        eq(gs.last, 2, 'but it is the set you wear');
        eq(gs.command('/lockstyleset 2'), false, 'and its lockstyle');
        eq(#out, 0, 'nothing sent');
        gs.setGlam(1, 2);
        eq(gs.command('/equipset 1'), true, "XIHQ's (a glamour link)");
        eq(#out, 2, 'two requests'); eq(out[1].id, 0x051, 'equip'); eq(out[2].id, 0x053, 'then the look');
        eq(said[1]:find('Item 12345') ~= nil, true, 'what is missing said');
        eq(gs.command('/LockStyleSet 1'), true, 'any case');
        eq(out[3].id, 0x053, 'lockstyle');
        eq(gs.command('/equipset 300'), false, 'out of range');
        eq(gs.command('/equipset one'), false, 'not a number');
        eq(gs.command('/xihq help'), false, 'other commands');
    end);
end);

test('gear sets: the Gear Set window lists, adds, renames, links a glamour, draws', function ()
    withGameSets(function (gs, _, out)
        local win = require('modules.ui.windows.gearsets');
        local hud = require('modules.ui.windows.hud');
        eq(hud.GLYPH.gearsets ~= nil, true, 'a glyph');
        local act;
        for _, a in ipairs(keys.ACTIONS) do if a.id == 'win_gearsets' then act = a; end end
        eq(act ~= nil, true, 'a key to open it');
        ui.onAction('win_gearsets');
        eq(ui.wm.isOpen('gearsets'), true, 'opened by its key');
        _G.lastIds = {};
        frames(2);
        noErrors();
        eq(_G.lastIds['##gs1'] and _G.lastIds['##gs20'] and _G.lastIds['##gsadd'], true, 'its rows and +');
        local labels = {};
        for _, it in ipairs(win.menuItems(1, nil, 2)) do labels[#labels + 1] = it[1] .. (it[3] and ' (off)' or ''); end
        eq(table.concat(labels, ', '), 'Equip Set, Reassign Gear (what you wear now), Move Set Up (off), Move Set Down, '
            .. 'Link Glamour, Remove Glamour Link (off), Change Set Name, Change Icon, Delete Set', 'as FFXIV\'s menu');
        -- a glamour: chosen from the menu, then the set clicked
        win.menuItems(1, nil, 2)[5][2]();
        eq(win.V.pickGlam, 1, 'picking');
        frames(1);
        noErrors();
        win.clicked(20);
        eq(gs.get(1).glam, 20, 'linked'); eq(win.V.pickGlam, nil, 'done');
        local tip = win.tipLines(gs.get(1));
        eq(tip[#tip - 2][1]:find('Glamour: set 20') ~= nil, true, 'in its tooltip');
        -- a new set from what you wear
        local n = win.add();
        eq(n, 3, 'the first free'); eq(gs.get(3).items[0].id, 16465, 'what you wear');
        -- renamed
        win.menuItems(3, 2, 20)[7][2]();
        eq(win.V.rename and win.V.rename.n, 3, 'typing a name');
        frames(1);
        noErrors();
        win.V.rename = nil;
        win.equip(3);
        eq(out[#out].id, 0x051, 'equipped');
        frames(1);
        noErrors();
        ui.wm.close('gearsets');
        ui.wm.close('character');
    end);
end);

test('skillchains: a weapon skill opens a chain, the next closes it; the hotbar lights what would close or burst it', function ()
    local sc = require('modules.ui.skillchain');
    local realClock, realTarget = sc.clock, sc.target;
    local now = 100;
    sc.clock = function () return now; end
    sc.target = function () return 2000; end
    sc.chains = {};
    -- an action packet, bits low first; proc: the added effect's message
    local function action(actor, cat, arg, target, message, proc)
        local b = {};
        for i = 1, 48 do b[i] = 0; end
        local function put(at, n, v)
            for i = 0, n - 1 do
                if math.floor(v / 2 ^ i) % 2 == 1 then
                    local p = at + i;
                    local k = math.floor(p / 8) + 1;
                    b[k] = b[k] + 2 ^ (p % 8);
                end
            end
        end
        put(40, 32, actor); put(72, 6, 1); put(82, 4, cat); put(86, 32, arg);
        put(150, 32, target); put(182, 4, 1); put(230, 10, message or 185);
        if proc then put(271, 1, 1); put(299, 10, proc); end
        local out = {};
        for i = 1, #b do out[i] = string.char(b[i]); end
        return { id = 0x028, data = table.concat(out) };
    end
    eq(sc.combine({ 'Liquefaction' }, { 'Impaction' }), 'Fusion', 'Liquefaction then Impaction: Fusion');
    eq(sc.combine({ 'Gravitation', 'Liquefaction' }, { 'Impaction', 'Distortion' }), 'Darkness', 'the first pair, as the server picks');
    eq(sc.combine({ 'Liquefaction', 'Gravitation' }, { 'Impaction', 'Distortion' }), 'Fusion', "the opener's order first, not the highest");
    eq(sc.combine({ 'Impaction' }, { 'Impaction' }), nil, 'the same: nothing');
    eq(sc.wsProps(1)[1], 'Impaction', 'Combo (the server\'s data)');
    -- Burning Blade (33, Liquefaction) on the target opens it
    sc.packet_in(action(1000, 3, 33, 2000));
    local c = sc.on(2000);
    eq(c and c.props[1], 'Liquefaction', 'open with Liquefaction');
    local combo = { kind = 'ws', id = 1, name = 'Combo' };
    local h = sc.forAction(combo);
    eq(h and h.name, 'Fusion', 'Combo would make Fusion');
    eq(h.open, false, 'not yet: the window opens a moment later');
    now = 104;
    eq(sc.forAction(combo).open, true, 'now');
    eq(sc.describe(sc.forAction(combo)), 'Skillchain: Fusion, step 2, 6.0s left', 'open 3 s to 10 s');
    now = 103;
    eq(sc.forAction(combo).open, false, 'at 3 s exactly: not yet (the server wants more than 3 s)');
    eq(sc.describe(sc.forAction(combo)), 'Skillchain: Fusion, step 2, in 0.0s');
    now = 104;
    local g = hotbar.glowOf(sc.forAction(combo), 0);
    eq(g.frac > 0.8 and g.frac < 0.9, true, 'the glow: 6 of 7 s left');
    eq(sc.forAction({ kind = 'ws', id = 33 }), nil, 'Liquefaction again makes nothing');
    -- a fire spell: nothing to burst yet (no skillchain made)
    local fire = { kind = 'ma', id = 144, element = 0, targets = 0x20 };
    eq(sc.forAction(fire), nil, 'nothing to burst before a skillchain');
    -- Combo closes it: Fusion (message 293 on its added effect)
    sc.packet_in(action(1001, 3, 1, 2000, 185, 293));
    c = sc.on(2000);
    eq(c.made .. ' ' .. c.step .. ' ' .. c.dur, 'Fusion 2 9', 'Fusion made, step 2, its effect 1 s shorter');
    h = sc.forAction(fire);
    eq(h and h.kind .. ' ' .. h.name, 'mb Fusion', 'Fire bursts Fusion');
    eq(sc.forAction({ kind = 'ma', id = 1, element = 6, targets = 0x01 }), nil, 'a Light heal on yourself doesn\'t');
    eq(sc.forAction({ kind = 'ma', id = 149, element = 1, targets = 0x20 }), nil, 'Ice doesn\'t burst Fusion');
    eq(sc.describe(h), 'Magic burst: Fusion (Fire, Light), 9.0s left');
    eq(hotbar.glowOf(h, 0).bloom, 1, 'it blooms as the burst window opens');
    now = now + 4.5;
    eq(hotbar.glowOf(sc.forAction(fire), 0).frac, 0.5, 'then recedes: half the window left');
    eq(hotbar.glowOf(sc.forAction(fire), 0).bloom, 0, 'the bloom over');
    now = now - 4.5;
    -- colours: a burst in its spell's element, a skillchain in what it makes
    eq(table.concat(sc.elements(h), ','), '0', 'the Fire spell: fire');
    eq(table.concat(sc.elements({ kind = 'sc', name = 'Fusion' }), ','), '0,6', 'Fusion: fire and light, in turn');
    eq(table.concat(sc.elements({ kind = 'sc', name = 'Darkness' }), ','), '7', 'Darkness: dark');
    eq(table.concat(sc.elements({ kind = 'sc', name = 'Scission' }), ','), '3', 'Scission: earth');
    local c0 = hotbar.highlightColour({ kind = 'sc', name = 'Fusion' }, 0);
    eq(c0[1] == W.ELEMENT[0][1] and c0[2] == W.ELEMENT[0][2], true, 'starts as fire');
    local c1 = hotbar.highlightColour({ kind = 'sc', name = 'Fusion' }, 0.9);
    eq(c1[2] == W.ELEMENT[6][2], true, 'then light');
    -- and Fusion goes on: Fragmentation would make Light (Shoulder Tackle? no: Reverberation/Impaction makes nothing)
    eq(sc.forAction({ kind = 'ws', id = 2 }), nil, 'Reverberation / Impaction on Fusion: nothing');
    -- macros: as set in their editor
    eq(sc.forAction({ kind = 'macro', sc = 'e:Fire' }).kind, 'mb', 'a macro set to burst as Fire');
    eq(sc.forAction({ kind = 'macro', sc = 'p:Fragmentation' }).name, 'Light', 'a macro set as Fragmentation: Light');
    eq(sc.forAction({ kind = 'macro', sc = nil }), nil, 'off');
    local realActions, realResolve = game.macroActions, game.resolve;
    game.macroActions = function () return { { kind = 'ws', id = 1, name = 'Combo' } }; end
    game.resolve = function (x) return x; end
    sc.chains[2000] = { props = { 'Liquefaction' }, at = now - 5, step = 1 };
    eq(sc.forAction({ kind = 'macro', sc = 'lines', macroText = '/ws "Combo" <t>' }).name, 'Fusion', 'from its lines: as Combo');
    game.macroActions, game.resolve = realActions, realResolve;
    eq(sc.ruleName('lines') .. ' / ' .. sc.ruleName('p:Fusion') .. ' / ' .. sc.ruleName('e:Ice'), 'From its lines / As Fusion / Bursts: Ice');
    -- a miss leaves it; the window closes
    sc.chains = {};
    sc.packet_in(action(1000, 3, 33, 2000, 188));
    eq(sc.on(2000), nil, 'a missed weapon skill opens nothing');
    sc.packet_in(action(1000, 3, 33, 2000));
    now = now + sc.CLOSE + 0.1;
    eq(sc.on(2000), nil, 'closed after its window');
    -- the hotbar draws a lit slot without error
    sc.packet_in(action(1000, 3, 33, 2000));
    now = now + 4;
    hotbar.put(1, 5, { kind = 'ws', id = 1, name = 'Combo' });
    frames(2);
    noErrors();
    hotbar.put(1, 5, nil);
    sc.clock, sc.target = realClock, realTarget;
    sc.chains = {};
end);

test('skillchains: spells light "Burst" where the server bursts them: Cure only on the undead, Banish, Fire, Flash and Dia on Fusion', function ()
    local sc = require('modules.ui.skillchain');
    local rm = AshitaCore:GetResourceManager();
    local realSpell, realClock, realTarget, realBuffs = rm.GetSpellById, sc.clock, sc.target, game.buffs;
    local realUndead, realRuns = sc.undead, sc.undeadRuns;
    sc.undead, sc.undeadRuns = { [0] = '1990-1999 2005' }, {};   -- as lib/undead has them: 1990-1999 and 2005
    -- as the game's spell resources have them (Cure can be cast on enemies: undead)
    local SPELLS = {
        [1] = { 'Cure', 33, 6, 0x3F }, [2] = { 'Cure II', 33, 6, 0x3F }, [3] = { 'Cure III', 33, 6, 0x3F },
        [28] = { 'Banish', 32, 6, 0x20 }, [144] = { 'Fire', 36, 0, 0x20 }, [112] = { 'Flash', 32, 6, 0x20 },
        [23] = { 'Dia', 35, 6, 0x20 }, [245] = { 'Drain', 37, 7, 0x20 }, [254] = { 'Blind', 35, 7, 0x20 }, [637] = { 'Firespit', 43, 0, 0x20 },
    };
    rm.GetSpellById = function (_, id)
        local s = SPELLS[id];
        return s and { Name = { s[1] }, Description = { '' }, Skill = s[2], Element = s[3], Targets = s[4], Type = 1, ManaCost = 1 } or nil;
    end
    sc.clock = function () return 100; end
    sc.target = function () return 2000; end
    sc.chains = { [2000] = { props = { 'Fusion' }, made = 'Fusion', at = 99, step = 2, dur = 9 } };
    local function burst(id) local h = sc.forAction(game.resolve({ kind = 'ma', id = id })); return h and h.kind or 'none'; end
    eq(game.resolve({ kind = 'ma', id = 1 }).skill, 33, 'the skill from the resources');
    eq(burst(1) .. ' ' .. burst(2) .. ' ' .. burst(3), 'none none none', 'Cure, Cure II, Cure III: no burst on the living');
    sc.target = function () return 2005; end
    sc.chains[2005] = sc.chains[2000];
    eq(sc.isUndead(2005) and not sc.isUndead(2000) and sc.isUndead(1995), true, 'undead by server id');
    eq(burst(1) .. ' ' .. burst(2) .. ' ' .. burst(3), 'mb mb mb', 'on the undead they deal damage: Cure, Cure II, Cure III burst');
    eq(burst(23), 'mb', 'Dia too');
    sc.target = function () return 2000; end
    eq(burst(28), 'mb', 'Banish (Light) bursts Fusion');
    eq(burst(144), 'mb', 'Fire bursts Fusion');
    eq(burst(112), 'mb', 'Flash: a burst lends an enfeeble accuracy');
    eq(burst(23), 'mb', "Dia: its damage bursts");
    eq(burst(254), 'none', 'Blind: Dark, not a Fusion element');
    eq(burst(245), 'none', 'Drain: Dark, not a Fusion element');
    sc.chains[2000].made = 'Gravitation';
    eq(burst(245), 'mb', 'Drain bursts Gravitation');
    sc.chains[2000].made = 'Fusion';
    game.buffs = function () return {}; end
    eq(burst(637), 'none', 'blue magic: not without Burst Affinity');
    game.buffs = function () return { 165 }; end
    eq(burst(637), 'mb', 'blue magic under Burst Affinity');
    rm.GetSpellById, sc.clock, sc.target, game.buffs = realSpell, realClock, realTarget, realBuffs;
    sc.undead, sc.undeadRuns = realUndead, realRuns;
    sc.chains = {};
end);

test('skillchains: pet moves open and close chains: a Blood Pact, a Ready move, an automaton weapon skill', function ()
    local sc = require('modules.ui.skillchain');
    local realClock, realTarget = sc.clock, sc.target;
    local now = 100;
    sc.clock = function () return now; end
    sc.target = function () return 3000; end
    sc.chains, sc.last = {}, {};
    -- an action packet, bits low first; proc: the added effect's message
    local function action(cat, arg, target, message, proc)
        local b = {};
        for i = 1, 48 do b[i] = 0; end
        local function put(at, n, v)
            for i = 0, n - 1 do
                if math.floor(v / 2 ^ i) % 2 == 1 then
                    local p = at + i;
                    local k = math.floor(p / 8) + 1;
                    b[k] = b[k] + 2 ^ (p % 8);
                end
            end
        end
        put(40, 32, 1500); put(72, 6, 1); put(82, 4, cat); put(86, 32, arg);
        put(150, 32, target); put(182, 4, 1); put(230, 10, message or 317);
        if proc then put(271, 1, 1); put(299, 10, proc); end
        local out = {};
        for i = 1, #b do out[i] = string.char(b[i]); end
        return { id = 0x028, data = table.concat(out) };
    end
    eq(sc.petProps(544)[1], 'Liquefaction', 'Punch (the server\'s pet_skills)');
    eq(sc.petFinish(11, 3840)[1], 'Reverberation', 'Foot Kick, by its mob skill id');
    eq(sc.petFinish(11, 1940)[1], 'Detonation', 'Chimera Ripper (automaton)');
    -- Ifrit's Punch (13, 544) opens Liquefaction: your Combo (Impaction) would make Fusion
    sc.packet_in(action(13, 544, 3000));
    eq(sc.on(3000) and sc.on(3000).props[1], 'Liquefaction', 'a Blood Pact opens a chain');
    now = 104;
    local h = sc.forAction({ kind = 'ws', id = 1, name = 'Combo' });
    eq(h and h.name .. ' ' .. tostring(h.open), 'Fusion true', 'the weapon skill that closes it lights');
    -- the other way: Burning Blade (Liquefaction) opens, Burning Strike (546, Impaction) on the pet bar closes it
    sc.chains = {};
    now = 200;
    sc.packet_in(action(3, 33, 3000, 185));
    now = 204;
    h = sc.forAction({ kind = 'pet', id = 546, name = 'Burning Strike' });
    eq(h and h.kind .. ' ' .. h.name, 'sc Fusion', 'a Blood Pact that closes it lights');
    eq(sc.forAction({ kind = 'pet', id = 512, name = 'Healing Ruby' }), nil, 'a ward: nothing');
    local realActions, realResolve = game.macroActions, game.resolve;
    game.macroActions = function () return { { kind = 'pet', id = 546, name = 'Burning Strike' } }; end
    game.resolve = function (x) return x; end
    eq(sc.forAction({ kind = 'macro', sc = 'lines', macroText = '/pet "Burning Strike" <t>' }).name, 'Fusion', 'a pact macro: from its lines');
    game.macroActions, game.resolve = realActions, realResolve;
    -- a Ready move (11, by its mob skill id) continues it; a missed pact opens nothing
    sc.chains = {};
    sc.packet_in(action(11, 3840, 3000));
    eq(sc.on(3000) and sc.on(3000).props[1], 'Reverberation', 'Foot Kick opens Reverberation');
    sc.chains = {};
    sc.packet_in(action(13, 544, 3000, 324));
    eq(sc.on(3000), nil, 'a missed pact opens nothing');
    sc.packet_in(action(11, 1940, 3000));
    eq(sc.on(3000) and sc.on(3000).props[2], 'Induration', 'an automaton weapon skill opens one');
    sc.packet_in(action(11, 9999, 3001));
    eq(sc.on(3001), nil, 'a monster\'s own move: nothing');
    -- a pact that closes one: Fusion made, by its added effect
    now = now + 4;
    sc.packet_in(action(13, 546, 3000, 317, 293));
    eq(sc.on(3000).made, 'Fusion', 'a pact closing it makes Fusion');
    sc.clock, sc.target = realClock, realTarget;
    sc.chains, sc.last = {}, {};
end);

test('sizes: a change of base size keeps a centred element centred, an edge one at its edge', function ()
    local wm = ui.wm;
    local S = wm.S;
    local saved = {};
    for id, st in pairs(S.windows) do saved[id] = { rawget(st, 'x'), rawget(st, 'y') }; end
    local keepBase = wm.baseS;
    S.placed_base, S.placed_scale, S.placed_sw, S.placed_sh = nil, nil, nil, nil;
    local hb = S.windows.hotbar1 or {}; S.windows.hotbar1 = hb;
    local party = S.windows.party or {}; S.windows.party = party;
    local own = wm.ownSize(hb) or (rawget(S, 'scale') or 1);
    wm.baseS = 1;
    local w1, h1 = wm.hudBox(wm.defs.hotbar1, own);
    hb.x, hb.y = math.floor((1920 - w1) / 2), 1080 - 40 - h1;
    party.x, party.y = 20, 300;
    eq(wm.reanchor(1920, 1080), false, 'first: only noted');
    wm.baseS = 2;   -- 150% to 300%
    eq(wm.reanchor(1920, 1080), true, 'moved');
    local w2, h2 = wm.hudBox(wm.defs.hotbar1, 2 * own);
    eq(math.abs(hb.x + w2 / 2 - 960) <= 1, true, 'the hotbar stays centred');
    eq(math.abs((1080 - (hb.y + h2)) - 40) <= 1, true, 'and as far from the bottom');
    eq(party.x, 20, 'the party list keeps its left edge');
    eq(wm.reanchor(1920, 1080), false, 'no change, no move');
    eq(wm.anchorAxis(100, 200, 1920, 400, 3840), 100, 'left third: the edge');
    eq(wm.anchorAxis(1620, 200, 1920, 400, 3840), 3840 - 100 - 400, 'right third: the gap to the edge');
    wm.baseS = keepBase;
    for id, xy in pairs(saved) do local st = S.windows[id]; st.x, st.y = xy[1], xy[2]; end
    S.placed_base, S.placed_scale, S.placed_sw, S.placed_sh = nil, nil, nil, nil;
end);

test('cursor: the game hides it over an open XIHQ window (a shop from its keeper): XIHQ draws it', function ()
    local imgui = require('imgui');
    local realIO = imgui.GetIO;
    local io = { DisplaySize = { x = 1920, y = 1080 } };
    rawset(imgui, 'GetIO', function () return io; end);
    local choice = require('modules.ui.windows.talk').choice;
    local shownWas, heldWas = choice.cursorShown, ui.buttonHeld;
    choice.cursorShown = function () return false; end   -- the game hid it
    ui.buttonHeld = function () return false; end
    local csys = require('modules.ui.cursor').sys;
    local frontWas, front = csys.front, true;
    csys.front = function () return front; end
    ui.wm.open('inventory');
    -- XIHQ's own cursor (the default): never ImGui's, XIHQ's cursor module draws one there (cursor.lua)
    local gcWas = rawget(ui.S, 'game_cursor');
    rawset(ui.S, 'game_cursor', nil);
    ui.windowCursor();
    eq(io.MouseDrawCursor == true, false, "XIHQ's own cursor: not ImGui's");
    rawset(ui.S, 'game_cursor', true);   -- the game's cursor (a cursor mod): ImGui's where the game hid it
    ui.windowCursor();
    eq(io.MouseDrawCursor, true, 'drawn by XIHQ');
    front = false;                                   -- Alt-Tab: ImGui draws nothing there; Windows' arrow
    ui.windowCursor();
    eq(io.MouseDrawCursor, false, 'not in the background');
    front = true;
    ui.windowCursor();
    eq(io.MouseDrawCursor, true, 'back in front');
    ui.buttonHeld = function () return true; end     -- mouselook: hidden on purpose
    ui.windowCursor();
    eq(io.MouseDrawCursor, false, 'not while looking');
    ui.buttonHeld = function () return false; end
    ui.windowCursor();
    ui.wm.close('inventory');
    ui.windowCursor();
    eq(io.MouseDrawCursor, false, 'no window: Windows\' again');
    choice.cursorShown, ui.buttonHeld = shownWas, heldWas;
    rawset(ui.S, 'game_cursor', gcWas);
    csys.front = frontWas;
    rawset(imgui, 'GetIO', realIO);
end);

-- The user: "my mouse cursor started flashing between the default windows cursor and the XIHQ one rapidly"
-- (the Character window open). XIHQ's arrow hid Windows'; the window cursor took that for the game's hiding and
-- asked for ImGui's; XIHQ's gave way to it, Windows' showed again: every other frame.
test("cursor: over an open XIHQ window, XIHQ's arrow and ImGui's don't take turns each frame", function ()
    local imgui = require('imgui');
    local cursor = require('modules.ui.cursor');
    local calmWas = cursor.CALM; cursor.CALM = 0;   -- (owner changes at once: held changes have their own test)
    local saved = { GetIO = rawget(imgui, 'GetIO'), GetMousePos = rawget(imgui, 'GetMousePos'),
        GetForegroundDrawList = rawget(imgui, 'GetForegroundDrawList'), GetMouseCursor = rawget(imgui, 'GetMouseCursor') };
    local io = { DisplaySize = { x = 1920, y = 1080 }, WantCaptureMouse = true, MouseDrawCursor = false };
    local drawn = 0;
    rawset(imgui, 'GetIO', function () return io; end);
    rawset(imgui, 'GetMousePos', function () return 500, 400; end);
    rawset(imgui, 'GetForegroundDrawList', function ()
        return setmetatable({}, { __index = function () return function () drawn = drawn + 1; end; end }); end);
    rawset(imgui, 'GetMouseCursor', function () return 0; end);
    local count, t = 0, 0;
    local sysWas = cursor.sys;
    cursor.sys = {
        showing = function () return count >= 0; end,
        show = function (on) count = count + (on and 1 or -1); return count; end,
        now = function () return t; end,
        front = function () return true; end,
        busy = function () return nil; end,
        windowThread = function () return true; end,
        cursorsFile = function () return 'Z:/nowhere/cursors.lua'; end,
    };
    cursor.onWindowThread, cursor.want, cursor.hid, cursor.wasFront = true, false, false, true;
    local choice = require('modules.ui.windows.talk').choice;
    local shownWas, heldWas = choice.cursorShown, ui.buttonHeld;
    choice.cursorShown = function () return count >= 0; end   -- GetCursorInfo: shown with a shape
    ui.buttonHeld = function () return false; end
    ui.wm.open('character');
    local ok, err = pcall(function ()
        local flips, hides, lastD, lastC = 0, 0, nil, nil;
        for i = 1, 30 do
            ui.windowCursor();
            cursor.frame({ enabled = true });
            if i > 2 then
                if io.MouseDrawCursor ~= lastD then flips = flips + 1; end
                if count ~= lastC then hides = hides + 1; end
            end
            lastD, lastC = io.MouseDrawCursor, count;
        end
        eq(flips, 0, "ImGui's cursor asked for and dropped");
        eq(hides, 0, "Windows' shown and hidden");
        eq(io.MouseDrawCursor, false, "XIHQ's arrow, not ImGui's");
        eq(count, -1, "Windows' hidden by XIHQ");
        eq(drawn > 0, true, "XIHQ's arrow drawn");
        -- the game hiding it in an event, a XIHQ window open: XIHQ's step given back; the game hid it: XIHQ draws the
        -- shape ImGui asks for (never ImGui's own with XIHQ's cursor), steadily
        cursor.sys.busy = function () return 'event'; end
        cursor.frame({ enabled = true });
        eq(count, 0, "XIHQ's step given back");
        count = -1;                                          -- the game hides it
        flips = 0; lastD = nil;
        for i = 1, 40 do
            t = t + 1 / 60;
            drawn = 0;
            ui.windowCursor();
            cursor.frame({ enabled = true });
            if i > 2 and io.MouseDrawCursor ~= lastD then flips = flips + 1; end
            lastD = io.MouseDrawCursor;
        end
        eq(io.MouseDrawCursor, false, "the game hid it: not ImGui's"); eq(flips, 0, 'steady');
        eq(drawn > 0, true, 'XIHQ draws one');
    end);
    ui.wm.close('character');
    ui.windowCursor();
    cursor.unload();
    cursor.sys = sysWas;
    choice.cursorShown, ui.buttonHeld = shownWas, heldWas;
    for k, v in pairs(saved) do rawset(imgui, k, v); end
    cursor.CALM = calmWas;
    if not ok then error(err, 0); end
end);

-- A tester: "First time after typing /xihq it draws the windows cursor, so my first clicks have that weird image
-- shifting. But after that its fine." XIHQ loaded with Windows' cursor hidden (no shape) and a XIHQ window open:
-- ImGui's arrow came on, XIHQ's gave way to it, and each click dropped and drew it again until one showed Windows'.
test("cursor: loaded with Windows' hidden and a XIHQ window open: XIHQ's at once, clicks change nothing", function ()
    local imgui = require('imgui');
    local cursor = require('modules.ui.cursor');
    local saved = { GetIO = rawget(imgui, 'GetIO'), GetMousePos = rawget(imgui, 'GetMousePos'),
        GetForegroundDrawList = rawget(imgui, 'GetForegroundDrawList'), GetMouseCursor = rawget(imgui, 'GetMouseCursor') };
    local io = { DisplaySize = { x = 1920, y = 1080 }, WantCaptureMouse = false, MouseDrawCursor = false };
    local drawn = 0;
    rawset(imgui, 'GetIO', function () return io; end);
    rawset(imgui, 'GetMousePos', function () return 500, 400; end);
    rawset(imgui, 'GetForegroundDrawList', function ()
        return setmetatable({}, { __index = function () return function () drawn = drawn + 1; end; end }); end);
    rawset(imgui, 'GetMouseCursor', function () return 0; end);
    local count, t, held = -1, 0, false;   -- hidden as XIHQ loads (the game's doing)
    local sysWas = cursor.sys;
    cursor.sys = {
        showing = function () return count >= 0; end,
        show = function (on) count = count + (on and 1 or -1); return count; end,
        now = function () return t; end,
        front = function () return true; end,
        busy = function () return nil; end,
        windowThread = function () return true; end,
        cursorsFile = function () return 'Z:/nowhere/cursors.lua'; end,
    };
    cursor.onWindowThread, cursor.want, cursor.hid, cursor.wasFront = true, false, false, true;
    cursor.owner, cursor.ownerAt, cursor.ownerWant = 'windows', nil, nil;
    ui.drawsCursor = false;   -- as XIHQ loads
    local choice = require('modules.ui.windows.talk').choice;
    local shownWas, heldWas = choice.cursorShown, ui.buttonHeld;
    choice.cursorShown = function () return count >= 0; end
    ui.buttonHeld = function () return held; end
    local gcWas = rawget(ui.S, 'game_cursor');
    rawset(ui.S, 'game_cursor', nil);
    ui.wm.open('character');
    local ok, err = pcall(function ()
        local imguiOn, missing = 0, 0;
        for i = 1, 120 do
            t = t + 1 / 60;
            held = (i > 30 and i % 20 < 6);   -- clicks
            drawn = 0;
            ui.windowCursor();
            cursor.frame({ enabled = true });
            if io.MouseDrawCursor then imguiOn = imguiOn + 1; end
            if drawn == 0 then missing = missing + 1; end
        end
        eq(imguiOn, 0, "ImGui's cursor never on");
        eq(missing, 0, "XIHQ's drawn every frame, the first one too");
        eq(count < 0, true, "Windows' stays hidden");
    end);
    ui.wm.close('character');
    ui.windowCursor();
    rawset(ui.S, 'game_cursor', gcWas);
    cursor.unload();
    cursor.sys = sysWas;
    choice.cursorShown, ui.buttonHeld = shownWas, heldWas;
    for k, v in pairs(saved) do rawset(imgui, k, v); end
    if not ok then error(err, 0); end
end);

test('hotbars: pages, as FFXIV: a bar with paging steps through the sets, its keys use the set it shows', function ()
    local hb = require('modules.ui.hotbars');
    local realS, realJobs = hb.S, hb.jobs;
    local HS = {};
    hb.S = HS;
    hb.jobs = function () return nil; end   -- one set for every job: simple
    eq(hb.shown(1) .. ' ' .. hb.shown(2), '1 2', 'each bar its own set to start');
    eq(hb.cycles(1), true, 'bar 1 pages to start');
    eq(hb.cycles(2), false, 'the others don\'t');
    hotbar.put(3, 1, { kind = 'ma', id = 1, name = 'Cure' });
    hb.step(1, 1); hb.step(1, 1);
    eq(hb.shown(1), 3, 'bar 1 up twice: set 3');
    sent = {};
    eq(hotbar.use(1, 1), true, 'bar 1\'s first key now uses set 3\'s');
    eq(sent[1], '/ma "Cure" <t>');
    hb.step(1, -1); hb.step(1, -1); hb.step(1, -1);
    eq(hb.shown(1), 10, 'down from 1: round to 10');
    -- the page keys move every bar that pages
    hb.setCycles(2, true);
    eq(hb.stepAll(1), 2, 'two bars page');
    eq(hb.shown(1) .. ' ' .. hb.shown(2), '1 3', 'both stepped');
    ui.onAction('hb_prev', false, targeting);
    eq(hb.shown(2), 2, 'Previous hotbar page');
    ui.onAction('hb_next', false, targeting);
    eq(hb.shown(2), 3);
    -- paging off: back to its own set
    hb.setCycles(2, false);
    eq(hb.shown(2), 2, 'its own set again');
    -- a key on bar 10 (two digits)
    hotbar.put(10, 2, { kind = 'ma', id = 1, name = 'Cure' });
    sent = {};
    ui.onAction('hb10_2', false, targeting);
    eq(sent[1], '/ma "Cure" <t>', 'hb10_2 reaches bar 10');
    -- the extras: bar 1 has the page column at its left and the lock at its right, with the same room on
    -- both sides, so the box's centre is the slots' centre
    local slotsW = hb.SLOTS * (hotbar.SIZE + hotbar.GAP) - hotbar.GAP;
    local w1, _, pad1, left1, right1 = hotbar.box(1);
    eq(left1 .. ' ' .. right1, hotbar.NUM_W .. ' ' .. hotbar.LOCK_W, 'page column left, lock right');
    eq(pad1, math.max(hotbar.NUM_W, hotbar.LOCK_W), 'the larger of the two, both sides');
    eq(w1, slotsW + 2 * pad1, 'room on both sides');
    local w2, _, pad2 = hotbar.box(2);
    eq(pad2 .. ' ' .. w2, '0 ' .. slotsW, 'bar 2: no extras, just its slots');
    -- as big as XIV's: hotbar 1 by default (150% UI, 80% HUD, 3840 wide) is ~21% of the screen, ~806 px,
    -- so 672 at 100%; the slots and page column within 5% of that
    local xiv = 0.21 * 3840 / 1.2;
    eq(math.abs(slotsW + hotbar.NUM_W - xiv) / xiv < 0.05, true, ('hotbar 1 %d wide, XIV %d'):format(slotsW + hotbar.NUM_W, xiv));
    hb.setCycles(2, true);
    local w2p, _, pad2p, left2p, right2p = hotbar.box(2);
    eq(left2p .. ' ' .. right2p .. ' ' .. pad2p, hotbar.NUM_W .. ' 0 ' .. hotbar.NUM_W, 'paging, no lock: the page column, and its room mirrored');
    eq(w2p, slotsW + 2 * hotbar.NUM_W);
    -- at home (centred, as HUD Layout's Default puts them) the slots of bars 1 and 2 are centred and line up
    local defs = {};
    for _, d in ipairs(ui.wm.list) do defs[d.id] = d; end
    for _, sw in ipairs({ 1920, 2560, 1366 }) do
        for _, sz in ipairs({ 1, 1.37 }) do
            local function slotsAt(bar)
                local x = ui.wm.hudHome(defs['hotbar' .. bar], sz, sw, 1080, function () return {}; end);
                local _, _, pad = hotbar.box(bar);
                return x + (pad + slotsW / 2) * sz;
            end
            local c1, c2 = slotsAt(1), slotsAt(2);
            eq(math.abs(c1 - sw / 2) <= 1 and math.abs(c2 - sw / 2) <= 1, true, ('slots centred at %d, size %s: %s %s'):format(sw, sz, c1, c2));
        end
    end
    hb.setCycles(2, false);
    ui.wm.open('hotbar1');
    _G.lastIds = {};
    frames(2);
    noErrors();
    eq(_G.lastIds['##hblock'] and _G.lastIds['##hbup1'] and _G.lastIds['##hbdn1'], true, 'the lock and arrows drawn');
    hb.S, hb.jobs = realS, realJobs;
end);

test("hotbars: the lock; the recast sweep's progress", function ()
    local hb = require('modules.ui.hotbars');
    local realS, realJobs, realLock = hb.S, hb.jobs, rawget(S, 'lock');
    hb.jobs = function () return nil; end
    hotbar.put(1, 1, { kind = 'ma', id = 1, name = 'Cure' });
    S.lock = true;
    eq(hotbar.locked(), true);
    _G.lastIds = {};
    frames(1);
    noErrors();
    -- the recast's sweep: how far through
    local a = { kind = 'ma', id = 1, recastDelay = 10 };
    eq(hotbar.recastDone(a, 10), 0, 'just used');
    eq(hotbar.recastDone(a, 5), 0.5, 'half');
    eq(hotbar.recastDone(a, 0), 1, 'ready');
    local j = { kind = 'ja', id = 600 };
    eq(hotbar.recastDone(j, 30), 0, 'an ability: the longest wait seen');
    eq(hotbar.recastDone(j, 15), 0.5);
    S.lock = realLock;
    hotbar.put(1, 1, nil);
    hb.jobs = realJobs;
end);

-- A pretend import: theme.init reads parts.lua / textures.lua with dofile, and the pieces' PNGs with gfx.file.
local function fakeImport(fn, themesLua)
    local theme = require('modules.ui.theme');
    local gfx = require('modules.ui.gfx');
    local realDofile, realFile = _G.dofile, gfx.file;
    local loaded = {};
    local nine = {};
    for i = 1, 9 do nine[i] = { 1, 0, 0, 8, 8 }; end
    local list = { [1] = { { 1, 0, 0, 20, 10 }, { 1, 0, 0, 20, 10 } }, [2] = nine, [3] = nine, [4] = { { 1, 0, 0, 10, 10 } },
        [6] = { { 1, 0, 0, 30, 12 } } };
    local parts = { addons = {
        Inventory = { assets = { 'win' }, parts = list },
        ContextMenu = { assets = { 'win' }, parts = { [1] = nine, [4] = { { 1, 0, 0, 10, 10 }, { 1, 0, 0, 10, 10 } } } },
        Parameter = { assets = { 'win' }, parts = { [1] = { { 1, 0, 0, 30, 8 }, {}, { 1, 0, 0, 30, 8 }, {}, {}, { 1, 0, 0, 30, 8 } } } },
        ActionBar = { assets = { 'win' }, parts = { [3] = { { 1, 0, 0, 20, 20 }, { 1, 0, 0, 20, 20 } } } },
    } };
    _G.dofile = function (path)
        if path:match('xiv\\parts%.lua$') then return parts; end
        if path:match('xiv\\textures%.lua$') then return { win = { 0, 0, 64, 64 } }; end
        if path:match('xiv\\themes%.lua$') and themesLua then return themesLua; end
        return realDofile(path);
    end
    gfx.file = function (path) loaded[#loaded + 1] = path; return { ptr = 7 }; end
    local ok, err = pcall(fn, theme, loaded);
    _G.dofile, gfx.file = realDofile, realFile;
    theme.init();   -- nothing imported again, as the other tests expect
    if not ok then error(err, 0); end
end

test("FFXIV look: switched off and on at once, every window drawn both ways", function ()
    fakeImport(function (theme)
        local realLook = rawget(S, 'xiv_look');
        theme.init();
        eq(theme.imported, true, 'imported');
        eq(theme.ready, true, 'on by default: drawn with the textures');
        local images, rects = 0, 0;
        local dl = setmetatable({ AddImage = function () images = images + 1; end,
            AddRectFilled = function () rects = rects + 1; end }, { __index = function () return function () end; end });
        theme.window(dl, 0, 0, 300, 200, true);
        eq(images, 9, "the window's 3x3 pieces");
        -- the setting, read every frame: off is the drawn look though imported
        S.xiv_look = false;
        frames(1);
        eq(theme.ready, false, 'off: the drawn look');
        eq(theme.imported, true, 'still imported');
        images, rects = 0, 0;
        theme.window(dl, 0, 0, 300, 200, true);
        eq(images, 0, 'no textures');
        eq(rects > 0, true, 'drawn in its colours');
        eq(theme.size(theme.P.close), nil, 'no pieces while off (windows that test them draw their own)');
        local ids = { 'character', 'inventory', 'actions', 'system', 'xihqconfig', 'areamap', 'journal', 'currency', 'minimap' };
        for _, look in ipairs({ false, true }) do
            S.xiv_look = look;
            for _, id in ipairs(ids) do ui.wm.open(id); end
            frames(2);
            noErrors();
            eq(theme.ready, look, 'the look follows the setting');
        end
        eq(theme.size(theme.P.close), 10, 'on again: the pieces are back');
        -- the switch in XIHQ Configuration acts at once (no frame needed)
        theme.useLook(false);
        eq(theme.ready, false, 'useLook off');
        theme.useLook(true);
        eq(theme.ready, true, 'useLook on');
        for _, id in ipairs(ids) do ui.wm.close(id); end
        S.xiv_look = realLook;
    end);
    local theme = require('modules.ui.theme');
    eq(theme.imported, false, 'nothing imported');
    theme.useLook(true);
    eq(theme.ready, false, 'the look on but not imported: drawn');
end);

test('FFXIV look: XIHQ Configuration shows the switches, the Import button and the folder', function ()
    local xc = require('modules.ui.windows.xihqconfig');
    local imp = require('modules.ui.xivimport');
    local realCtx, realExists, realRead = xc.ctx, imp.exists, imp.readFile;
    imp.exists, imp.readFile = function () return true; end, function () return nil; end;
    xc.ctx = { settings = { ui = S, chat = {}, camera = {} }, save = function () end };
    xc.show(ui.wm, 'XIV Look');
    _G.lastIds = {};
    frames(2);
    noErrors();
    eq(_G.lastIds['##xc_ui_xiv_look'], true, "FFXIV's look");
    eq(_G.lastIds['##xc_ui_xiv_fonts'], true, "FFXIV's typefaces");
    eq(_G.lastIds['##xc_xivimport'], true, 'the Import button');
    -- pressing it starts the importer
    local launched;
    local realLaunch, realClicked = imp.launch, imgui.IsItemClicked;
    imp.launch = function (file, params) launched = params; return true; end
    imgui.IsItemClicked = function () return _G.lastButton == '##xc_xivimport'; end
    imp.job, imp.applied, imp.lastError = nil, nil, nil;
    frames(1);
    imgui.IsItemClicked = realClicked;
    eq(launched ~= nil, true, 'started');
    eq(imp.running(), true, 'running');
    ui.wm.close('xihqconfig');
    -- the plain settings window (XIHQ's windows off) draws the same section
    local cfg = require('modules.config');
    local okPlain, errPlain = pcall(cfg.lookSection, S);
    eq(okPlain, true, 'plain settings: ' .. tostring(errPlain));
    imp.launch, imp.exists, imp.readFile, imp.job, imp.applied = realLaunch, realExists, realRead, nil, nil;
    xc.ctx = realCtx;
end);

test('Import from FFXIV: the button, its line, a run followed to the end, and the look loaded again', function ()
    local imp = require('modules.ui.xivimport');
    local saved = { imp.exists, imp.readFile, imp.now, imp.tick, imp.launch, imp.onDone, imp.POLL };
    local file, now, launches, reloaded = nil, 1000, {}, 0;
    local present = false;
    imp.exists = function () return present; end
    imp.readFile = function () return file; end
    imp.now = function () return now; end
    imp.tick = function () return now; end
    imp.POLL = 0;
    imp.launch = function (exe, params) launches[#launches + 1] = { exe, params }; return true; end
    imp.onDone = function () reloaded = reloaded + 1; end
    imp.job, imp.applied, imp.lastError = nil, nil, nil;
    -- the script not shipped: the button can't be pressed, and says why
    local label, enabled, line = imp.view(false);
    eq(label, 'Import from XIV');
    eq(enabled, false, 'no script: not pressable');
    eq(line[2], 'bad');
    eq(line[1]:find('release zip', 1, true) ~= nil, true, 'says how to get it');
    eq(imp.press(''), false, 'pressing anyway: nothing started');
    eq(#launches, 0);
    present = true;
    imp.lastError = nil;
    label, enabled, line = imp.view(false);
    eq(label .. '|' .. tostring(enabled) .. '|' .. tostring(line), 'Import from XIV|true|nil', 'not imported');
    label = imp.view(true);
    eq(label, 'Re-import', 'imported already');
    -- pressed with a folder typed in quotes and a trailing backslash
    eq(imp.press('  "D:\\Games\\FFXIV\\game\\" '), true, 'started');
    eq(#launches, 1);
    eq(launches[1][1], 'C:\\fake\\addons\\xihq\\tools\\xihq-xivimport.exe', 'the shipped program itself (no PowerShell: Wine has none)');
    eq(launches[1][2], '--status "C:\\fake\\config\\addons\\xihq\\xiv-import.txt" "D:\\Games\\FFXIV\\game" "C:\\fake\\config\\addons\\xihq\\xiv"',
        'the status file, the folder cleaned (no trailing backslash: it would escape the quote), the output');
    -- nothing typed: the program finds FFXIV itself; a Linux path (under Wine) is passed as it is
    imp.job = nil;
    imp.press('');
    eq(launches[2][2]:find('" "auto" "', 1, true) ~= nil, true, 'auto: ' .. launches[2][2]);
    imp.job = nil;
    imp.press('/home/deck/.xlcore/ffxiv/');
    eq(launches[3][2]:find('"/home/deck/.xlcore/ffxiv"', 1, true) ~= nil, true, 'a Linux folder: ' .. launches[3][2]);
    table.remove(launches); table.remove(launches);
    imp.job = { started = now };
    label, enabled, line = imp.view(true);
    eq(label, 'Importing...');
    eq(enabled, false, 'not pressable while running');
    eq(line[1], 'Importing: Starting...', 'before the script says anything');
    eq(imp.press(''), false, 'a second press while running');
    eq(#launches, 1, 'nothing more started');
    -- the script's lines (a BOM and Windows line ends are fine)
    file = '\239\187\191running\r\n1001\r\nCopying the interface from your XIV client...\r\n';
    now = 1001;
    _, _, line = imp.view(true);
    eq(line[1], 'Importing: Copying the interface from your XIV client...');
    eq(reloaded, 0, 'not loaded while running');
    -- done: the look loaded again, once
    file = 'done\n1030\n31 interfaces read, 120 textures written';
    now = 1030;
    label, enabled, line = imp.view(true);
    eq(reloaded, 1, 'theme.init once done');
    eq(label .. '|' .. tostring(enabled), 'Re-import|true');
    eq(line[1], 'Imported. 31 interfaces read, 120 textures written');
    eq(line[2], 'good');
    imp.view(true);
    eq(reloaded, 1, 'not again');
    -- failed: the reason, and it can be pressed again
    file = "failed\n1040\nXIV wasn't found on this PC.";
    now = 1040;
    label, enabled, line = imp.view(false);
    eq(enabled, true);
    eq(line[1], "XIV wasn't found on this PC.");
    eq(line[2], 'bad');
    -- a run that went quiet (the PC slept, the game closed under it) counts as stopped
    file = 'running\n1040\nCopying...';
    now = 1040 + imp.STALE + 1;
    eq(imp.status().state, 'failed', 'stale');
    -- the program never started
    imp.job, file, now = { started = 5000 }, nil, 5000 + 61;
    eq(imp.status().state, 'failed', 'no sign of the script');
    eq(imp.status().message:find("didn't start", 1, true) ~= nil, true);
    -- Windows refused to start it
    imp.job = nil;
    imp.launch = function () return false, 'error 2'; end
    eq(imp.press(''), false);
    _, enabled, line = imp.view(false);
    eq(line[1]:find('error 2', 1, true) ~= nil, true, 'says why');
    -- after a load: an old run's result says nothing and loads nothing (it is loaded already)
    imp.job, imp.applied, imp.lastError, reloaded = nil, nil, nil, 0;
    file, now = 'done\n900\nold', 2000;
    eq(imp.status().state, 'none', 'from before');
    eq(reloaded, 0);
    -- the script run by hand while the game is up: its look is loaded when it ends
    file = 'done\n2010\nby hand';
    now = 2010;
    eq(imp.status().state, 'done');
    eq(reloaded, 1, 'loaded');
    eq(imp.cleanDir(' "X:\\FF\\" '), 'X:\\FF', 'cleanDir');
    eq(imp.parse('nonsense'), nil, 'not a status');
    imp.exists, imp.readFile, imp.now, imp.tick, imp.launch, imp.onDone, imp.POLL = unpack(saved);
    imp.job, imp.applied, imp.lastError = nil, nil, nil;
end);

test('a re-import lets go of the old textures (read anew), keeping the last ones a while', function ()
    local gfx = require('modules.ui.gfx');
    local realFiles, realRetired, realClock = gfx.files, gfx.retired, gfx.clock;
    local now = 100;
    gfx.clock = function () return now; end
    gfx.retired = {};
    local old, theme = { ptr = 1 }, { ptr = 3 };
    gfx.files = { ['C:\\fake\\config\\addons\\xihq\\xiv\\tex\\a.png'] = old, ['C:\\fake\\other.png'] = { ptr = 2 },
        ['C:\\fake\\config\\addons\\xihq\\xiv\\tex\\b.png'] = false,
        ['C:\\fake\\config\\addons\\xihq\\themes\\c.png'] = theme };
    gfx.forget('C:\\fake\\config\\addons\\xihq\\xiv\\');
    eq(gfx.files['C:\\fake\\config\\addons\\xihq\\xiv\\tex\\a.png'], nil, 'dropped');
    eq(gfx.files['C:\\fake\\config\\addons\\xihq\\xiv\\tex\\b.png'], nil, 'a failed one is tried again');
    eq(gfx.files['C:\\fake\\other.png'] ~= nil, true, 'others kept');
    eq(gfx.retired[1].tex, old, 'held a while');
    -- theme.init forgets the xiv folder, then the themes folder: the second must not let go of the first's
    -- (they were freed mid-frame, and the game died at Present)
    gfx.forget('C:\\fake\\config\\addons\\xihq\\themes\\');
    eq(#gfx.retired, 2, 'both forgets held');
    eq(gfx.retired[1].tex, old, 'the first still held');
    now = 101;
    gfx.file('C:\\fake\\other.png');
    eq(#gfx.retired, 2, 'a second on: still held');
    now = 100 + gfx.RETIRE_AFTER + 0.1;
    gfx.file('C:\\fake\\other.png');
    eq(#gfx.retired, 0, 'released a few seconds on');
    gfx.files, gfx.retired, gfx.clock = realFiles, realRetired, realClock;
end);

-- the themes: put back as the other tests expect
local function themesBack()
    S.xiv_theme, S.xiv_themes = nil, nil;
    require('modules.ui.themes').sync(S, true);
end

test("themes: each built-in's colours in windows, the HUD's text kept readable, switched live", function ()
    local theme = require('modules.ui.theme');
    local themes = require('modules.ui.themes');
    local darkText = { theme.DARK.text[1], theme.DARK.text[2], theme.DARK.text[3] };
    S.xiv_theme = 'light';
    themes.sync(S);
    eq(theme.themeId, 'light', 'picked');
    eq(theme.C.text[1] < 0.5, true, 'Light: dark text in windows');
    eq(theme.C.bg[1] > 0.7, true, 'Light: a light window background (the drawn look)');
    theme.forHud(true);
    eq(theme.C.text[1], darkText[1], 'the HUD keeps light text');
    theme.forHud(false);
    eq(theme.C.text[1] < 0.5, true, 'windows again');
    -- every built-in: its colours apply and every window draws
    local ids = { 'character', 'inventory', 'actions', 'system', 'xihqconfig', 'journal', 'currency', 'minimap' };
    for _, id in ipairs(ids) do ui.wm.open(id); end
    for _, b in ipairs(themes.BUILTIN) do
        S.xiv_theme = b.id;
        frames(2);   -- ui.draw applies the setting every frame
        noErrors();
        eq(theme.themeId, b.id, 'live: ' .. b.id);
        for k, v in pairs(b.pal) do eq(theme.C[k][1], v[1], b.id .. ' ' .. k); end
    end
    for _, id in ipairs(ids) do ui.wm.close(id); end
    -- an unknown id is Dark
    S.xiv_theme = 'nosuch';
    themes.sync(S);
    eq(theme.themeId, 'dark', 'unknown: Dark');
    eq(theme.C.text[1], darkText[1], "Dark's colours");
    themesBack();
end);

test("themes: the chosen theme's textures when imported, drawn in its colours when not; your pictures first", function ()
    local themesLua = { base = 'dark', list = { { id = 'dark', name = 'Dark' },
        { id = 'light', name = 'Light', tex = { win = { 0, 0, 128, 64 } } } } };
    fakeImport(function (theme, loaded)
        local themes = require('modules.ui.themes');
        theme.init();
        local got = theme.importedThemes();
        eq(got.dark and got.light and not got.classic, true, 'Dark and Light imported');
        local dl = setmetatable({}, { __index = function () return function () end; end });
        local function drawnFrom()
            for k in pairs(loaded) do loaded[k] = nil; end
            theme.window(dl, 0, 0, 300, 200, true);
            return loaded[1];
        end
        eq(drawnFrom(), 'C:\\fake\\config\\addons\\xihq\\xiv\\tex\\win.png', 'Dark: tex');
        S.xiv_theme = 'light';
        themes.sync(S);
        eq(theme.ready, true, 'Light imported: textured');
        eq(drawnFrom(), 'C:\\fake\\config\\addons\\xihq\\xiv\\tex\\light\\win.png', "Light's own texture");
        -- a theme not imported yet: drawn in its colours, not with Dark's textures
        S.xiv_theme = 'classic';
        themes.sync(S);
        eq(theme.ready, false, 'Classic FF not imported: drawn');
        eq(drawnFrom(), nil, 'no textures');
        -- a theme of yours based on Light, with a picture of its own for one piece
        S.xiv_theme = 'light';
        local mine = themes.create(S, 'Mine');
        eq(mine.base, 'light', 'based on the chosen one');
        eq(rawget(S, 'xiv_theme'), 'user:Mine', 'and chosen');
        local realOpen = io.open;
        local png = '\137PNG\r\n\26\n' .. '\0\0\0\13IHDR' .. '\0\0\1\0' .. '\0\0\0\128';
        io.open = function (path, mode)
            if path == 'C:\\fake\\config\\addons\\xihq\\themes\\Mine\\win.png' then
                return { read = function () return png; end, close = function () end };
            end
            return realOpen(path, mode);
        end
        local ok, err = pcall(function ()
            themes.sync(S);
            eq(theme.ready, true, 'yours: textured');
            eq(drawnFrom(), 'C:\\fake\\config\\addons\\xihq\\themes\\Mine\\win.png', 'your picture first');
            eq(theme.pngSize('C:\\fake\\config\\addons\\xihq\\themes\\Mine\\win.png'), 256, "its size from the PNG's header");
        end);
        io.open = realOpen;
        if not ok then error(err, 0); end
        themesBack();
    end, themesLua);
end);

test('themes: yours made, coloured, renamed and removed; the picker lists them', function ()
    local theme = require('modules.ui.theme');
    local themes = require('modules.ui.themes');
    S.xiv_theme = 'clearblue';
    themes.sync(S);
    local t = themes.create(S, '  My/Theme*  ');
    eq(t.name, 'MyTheme', 'a name safe for a folder');
    eq(t.base, 'clearblue');
    local t2 = themes.create(S, 'MyTheme');
    eq(t2.name, 'MyTheme 2', 'names kept apart');
    eq(rawget(S, 'xiv_theme'), 'user:MyTheme 2', 'the new one chosen');
    -- colours of its own: windows and (accent, text, bars) the HUD too; not the window background
    t2.colours = { accent = { 1, 0, 0, 1 }, bg = { 0, 0, 1, 0.5 }, hp = { 0, 1, 0, 1 } };
    themes.sync(S);
    eq(theme.C.accent[1] .. ',' .. theme.C.bg[3] .. ',' .. theme.C.bg[4] .. ',' .. theme.C.hp[2], '1,1,0.5,1', 'applied');
    theme.forHud(true);
    eq(theme.C.accent[1], 1, 'the HUD takes the accent');
    eq(theme.C.bg[3] ~= 1, true, 'but not the window background');
    theme.forHud(false);
    eq(themes.colourOf(t2, 'text')[1], themes.builtin('clearblue').pal.text and 0 or theme.DARK.text[1], "unset: the base's");
    -- the picker
    local labels = {};
    for _, c in ipairs(themes.choices(S, { dark = true })) do labels[#labels + 1] = c[2]; end
    local all = table.concat(labels, '|');
    eq(all:find('Dark|Light (colours only)', 1, true) ~= nil, true, 'built-ins, marked when not imported: ' .. all);
    eq(all:find('MyTheme 2 (yours)', 1, true) ~= nil, true, 'yours');
    eq(themes.label(S), 'MyTheme 2 (yours)');
    -- renamed: the choice follows; a taken name is refused
    eq(themes.rename(S, t2, 'MyTheme'), nil, 'taken');
    eq(themes.rename(S, t2, 'Night'), 'Night');
    eq(rawget(S, 'xiv_theme'), 'user:Night', 'the choice follows');
    -- removed: back to its built-in
    themes.remove(S, 'Night');
    eq(rawget(S, 'xiv_theme'), 'clearblue', 'back to the theme it was based on');
    eq(#themes.list(S), 1, 'one left');
    -- both settings windows draw the picker and the editor
    S.xiv_theme = 'user:MyTheme';
    themes.sync(S);
    local xc = require('modules.ui.windows.xihqconfig');
    local realCtx = xc.ctx;
    xc.ctx = { settings = { ui = S, chat = {}, camera = {} }, save = function () end };
    xc.show(ui.wm, 'XIV Look');
    _G.lastIds = {};
    xc.V.colour = 'theme_bg';
    frames(2);
    noErrors();
    eq(_G.lastIds['##xc_theme'], true, 'the picker');
    eq(_G.lastIds['##xc_themenew'], true, 'New theme');
    eq(_G.lastIds['##xc_tc_accent'], true, 'a colour of yours');
    eq(_G.lastIds['##xc_tc_bgA'], true, "the window background's alpha");
    eq(_G.lastIds['##xc_themedel'], true, 'Delete');
    xc.V.colour = nil;
    ui.wm.close('xihqconfig');
    xc.ctx = realCtx;
    local okPlain, errPlain = pcall(require('modules.config').themeSection, S);
    eq(okPlain, true, 'plain settings: ' .. tostring(errPlain));
    themesBack();
end);

test('balloons: the style of a line (say, shout, thought, narration) by simple rules', function ()
    local B = require('modules.ui.balloon');
    local realS = B.S;
    B.S = nil;
    local function st(text, channel, name) return B.style({ name = name == nil and 'Ayame' or name, text = text, channel = channel or 'npc' }); end
    eq(st('Welcome to Bastok.'), 'say', 'a plain line');
    eq(st('Welcome to Bastok.', 'npc', false), 'narration', 'no speaker: narration');
    eq(st('Anyone selling crystals?', 'shout'), 'shout', 'the shout channel');
    eq(st('lfg', 'yell'), 'shout', 'the yell channel');
    eq(st('(I wonder where he went...)'), 'thought', 'in parentheses');
    eq(st('...Hmm.'), 'thought', 'starting with an ellipsis');
    eq(st('...What!?'), 'say', 'an ellipsis with ! or ? is speech');
    eq(st('HALT! WHO GOES THERE!'), 'shout', 'capitals and !');
    eq(st('Halt! Who goes there?'), 'say', 'a ! alone is not a shout');
    eq(st('Ohohohoho!!'), 'shout', '!! is');
    eq(st('OK!'), 'say', 'too short to be shouting');
    B.S = { talk_styles = false };
    eq(st('HALT! WHO GOES THERE!'), 'say', 'styles off: plain');
    eq(st('Anyone?', 'shout'), 'shout', 'a shout channel is still a shout');
    B.S = realS;
end);

test('balloons: gods, avatars and voices speak in their own (otherworldly) boxes', function ()
    local B = require('modules.ui.balloon');
    local realS = B.S;
    B.S = nil;
    eq(B.otherworldly('Ifrit'), true, 'an avatar');
    eq(B.otherworldly('Cait Sith'), true, 'two words');
    eq(B.otherworldly('Shiva Prime'), true, 'a primal');
    eq(B.otherworldly('Altana'), true, 'the goddess');
    eq(B.otherworldly('Mysterious Voice'), true, 'any voice');
    eq(B.otherworldly('???'), true, 'an unseen speaker');
    eq(B.otherworldly('Ayame'), false, 'a person');
    eq(B.otherworldly(''), false); eq(B.otherworldly(nil), false);
    eq(B.style({ name = 'Carbuncle', text = 'Hee hee!' }), 'ethereal', 'its words, whatever they are');
    eq(B.style({ name = 'Ifrit', text = 'MORTAL! BEGONE!!' }), 'ethereal', 'not a shout');
    eq(B.style({ name = 'Voice', text = 'Hm.', kind = 'player' }), 'say', 'a player named so: plain');
    eq(B.style({ name = '', text = 'The ground shakes.' }), 'narration', 'no speaker: still narration');
    eq(B.ink('ethereal'), B.INK, "dark words on the rough-edged paper");
    eq(B.ink('mechanical'), B.STAR, 'pale words on navy');
    eq(B.style({ name = 'Mysterious Voice', text = 'Hear...' }), 'voice', 'heard, not seen: the dark pill');
    eq(B.dark('voice') and B.dark('narration') and not B.dark('ethereal'), true, 'light words on the dark ones');
    eq(B.corner('balloon', 'ethereal', 30, 1) > 0, true, 'a balloon: its rounding');
    B.S = { talk_styles = false };
    eq(B.style({ name = 'Ifrit', text = 'Begone.' }), 'say', 'styles off: plain');
    B.S = realS;
end);

test('speakers: constructs and automatons, gods and Promathia\'s servants, by who speaks', function ()
    local sp = require('lib.speakers');
    local B = require('modules.ui.balloon');
    local realS, realJob = B.S, B.job;
    B.S = nil;
    -- the generated list: each monster's family on the server
    eq(sp.GEN['ace of batons'], 'mechanical', 'a cardian');
    eq(sp.GEN['mammet-22 zeta'], 'mechanical', 'a mammet');
    eq(sp.GEN['ifrit prime'], 'ethereal', 'an avatar');
    eq(sp.GEN['joker'], 'mechanical', "Windurst's cardian, by its model");
    eq(sp.GEN['goblin smithy'], nil, 'beastmen: none');
    eq(sp.GEN['jailer of hope'], 'ethereal', "Promathia's servants");
    -- by name
    eq(sp.of({ name = 'Alexander' }), 'mechanical', 'an automaton, though the server files it with the avatars');
    eq(sp.of({ name = 'Ovjang', kind = 'npc' }), 'mechanical');
    eq(sp.of({ name = 'Stone Golem', kind = 'mob' }), 'mechanical');
    eq(sp.of({ name = "Selh'teus" }), 'ethereal');
    eq(sp.of({ name = 'Mysterious Voice' }), 'voice', 'a voice');
    eq(sp.of({ name = '???' }), 'voice', 'an unseen speaker');
    eq(sp.of({ name = 'Ayame' }), nil, 'anyone else: the line decides');
    eq(sp.of({ name = 'Joker', kind = 'player' }), nil, 'a player so named: none');
    -- by the speaker: your own pet, by your job
    eq(sp.of({ name = 'Sharpshot', kind = 'pet', mine = true, job = sp.PUP }), 'mechanical', 'your automaton');
    eq(sp.of({ name = 'Sharpshot', kind = 'pet', mine = false, job = sp.PUP }), nil, "someone else's pet: by name");
    eq(sp.of({ name = 'Carbuncle', kind = 'pet', mine = true, job = sp.SMN }), 'ethereal', 'your avatar');
    -- the line's style
    eq(B.style({ name = 'Two of Cups', text = 'HALT! INTRUDER!!' }), 'mechanical', 'not a shout');
    B.job = function () return sp.PUP; end
    eq(B.styleFor('Sharpshot', 'Whirr.', 'npc', { kind = 'pet', mine = true }), 'mechanical', 'found nearby: your pet');
    eq(B.styleFor('Sharpshot', 'Whirr.', 'npc', nil), 'say', 'not found: by name only');
    eq(B.ink('mechanical'), B.STAR, 'pale words: the navy box, as its machines speak');
    eq(B.navy('mechanical') and not B.navy('ethereal') and not B.navy('say'), true);
    eq(B.nameInk('mechanical')[3] > B.nameInk('say')[3] - 0.1, true);
    eq(B.corner('balloon', 'mechanical', 30, 1) > 0, true);
    B.S = { talk_styles = false };
    eq(B.style({ name = 'Alexander', text = 'Obey.' }), 'say', 'styles off: plain');
    B.S, B.job = realS, realJob;
end);

test('balloons: who speaks (entity kind) and where the line shows', function ()
    local B = require('modules.ui.balloon');
    local realS = B.S;
    eq(B.kind(0x10, 0x02, {}, 0x400, 0), 'npc', 'an NPC');
    eq(B.kind(0x20, 0x10, {}, 0x400, 0), 'mob', 'an enemy');
    eq(B.kind(0x401, 0x01, {}, 0x400, 0), 'player', 'another player');
    eq(B.kind(0x400, 0x01, {}, 0x400, 0), 'player', 'you');
    eq(B.kind(0x701, 0x01, { [0x701] = true }, 0x400, 0), 'trust', 'a trust (in the party, not a player)');
    eq(B.kind(0x702, 0x10, {}, 0x400, 0x702), 'pet', 'your pet');
    B.S = nil;
    eq(B.route({ channel = 'npc', kind = 'npc' }), 'balloon', 'an NPC: a balloon');
    eq(B.route({ channel = 'npc', kind = 'mob' }), 'battle', 'an enemy: BattleTalk');
    eq(B.route({ channel = 'npc', kind = 'trust', engaged = true }), 'battle', 'a trust while you fight: BattleTalk');
    eq(B.route({ channel = 'npc', kind = 'trust', engaged = false }), 'balloon', 'a trust otherwise: a balloon');
    eq(B.route({ channel = 'say', kind = 'player', engaged = true }), 'balloon', "players' say: a balloon, fighting or not");
    eq(B.route({ channel = 'emote', kind = 'player' }), nil, 'emotes: only the log');
    B.S = { balloons_players = false };
    eq(B.route({ channel = 'shout', kind = 'player' }), nil, "players' lines off");
    B.S = { battle_talk = false };
    eq(B.route({ channel = 'npc', kind = 'mob' }), 'balloon', 'BattleTalk off: a balloon');
    B.S = { balloons = false };
    eq(B.route({ channel = 'npc', kind = 'npc' }), nil, 'balloons off');
    eq(B.route({ channel = 'npc', kind = 'mob' }), 'battle', 'BattleTalk stays');
    eq(B.duration('Hi.'), 3, 'short lines: 3 s');
    eq(B.duration(string.rep('a', 400)), 10, 'at most 10 s');
    B.S = realS;
end);

test('balloons: lines outside events go over the speaker (once), enemies to BattleTalk, all drawn and fading', function ()
    local B = require('modules.ui.balloon');
    local talk = require('modules.ui.windows.talk');
    local clock = 100;
    local realNow, realFind, realEng, realWhere, realEv, realU = B.now, B.find, B.engaged, B.where, talk.inEvent, talk.toUtf8;
    local realList, realBattle, realS = B.list, B.battle, B.S;
    B.list, B.battle = {}, nil;
    B.now = function () return clock; end
    B.engaged = function () return false; end
    B.where = function () return 900, 400; end
    talk.inEvent = function () return false; end
    talk.toUtf8 = function (x) return x; end
    local who = { Ayame = { index = 0x30, kind = 'npc' }, Goblin = { index = 5, kind = 'mob' }, Pal = { index = 0x401, kind = 'player' } };
    B.find = function (name) return who[name]; end

    talk.text_in({ mode = 150, message = 'Ayame : HALT! WHO GOES THERE!', blocked = false });
    eq(#B.list, 1, 'a balloon');
    eq(B.list[1].style, 'shout', 'shouted');
    eq(B.list[1].index, 0x30, 'over Ayame');
    talk.text_in({ mode = 190, message = 'Ayame : HALT! WHO GOES THERE!', blocked = false });
    eq(#B.list, 1, "the game's copy: not twice");
    talk.text_in({ mode = 10, message = 'Pal : Selling crystals', blocked = false });
    eq(#B.list, 2, "a player's shout");
    eq(B.list[2].style, 'shout', 'the shout channel');
    clock = clock + 2;   -- (lines within a second are one speech, shown in turn)
    talk.text_in({ mode = 9, message = 'Pal : (so sleepy)', blocked = false });
    eq(#B.list, 2, 'one balloon each: the new line replaces');
    eq(B.list[2].style, 'thought');
    talk.text_in({ mode = 15, message = 'Pal waves.', blocked = false });
    eq(#B.list, 2, 'emotes: none');
    talk.text_in({ mode = 9, message = 'Nobody : hello?', blocked = false });
    eq(#B.list, 2, 'nobody near: none');
    talk.text_in({ mode = 142, message = 'Goblin : You no take candle!', blocked = false });
    eq(B.battle and B.battle.name, 'Goblin', 'an enemy: the BattleTalk window');

    -- drawn: fallback shapes (nothing imported), every style
    talk.text_in({ mode = 9, message = 'Ayame : ...Hmm.', blocked = false });
    B.list[#B.list + 1] = { name = 'Narr', text = 'The wind howls.', style = 'say', born = clock, life = 4, index = 1 };
    clock = clock + 0.1;
    frames(2);
    noErrors();
    eq(B.alpha(B.list[1], clock) > 0 and B.alpha(B.list[1], clock) < 1, true, 'fading in');
    clock = clock + 11;
    frames(1);
    noErrors();
    eq(#B.list, 0, 'gone once over');
    eq(B.battle, nil, 'BattleTalk too');

    B.now, B.find, B.engaged, B.where, talk.inEvent, talk.toUtf8 = realNow, realFind, realEng, realWhere, realEv, realU;
    B.list, B.battle, B.S = realList, realBattle, realS;
end);

test('balloons: an event page takes its style; a page that grows keeps a shout', function ()
    local talk = require('modules.ui.windows.talk');
    local realNow, realEv, realU, realPage = talk.now, talk.inEvent, talk.toUtf8, talk.page;
    talk.now = function () return 500; end
    talk.inEvent = function () return true; end
    talk.toUtf8 = function (x) return x; end
    talk.page = nil;
    talk.text_in({ mode_modified = 151, message_modified = 'Guard : STOP RIGHT THERE!', blocked = false });
    eq(talk.page.style, 'shout', 'shouting');
    talk.text_in({ mode_modified = 151, message_modified = 'Guard : Show me your pass.', blocked = false });
    eq(talk.page.style, 'shout', 'the same page keeps it');
    talk.page = nil;
    talk.text_in({ mode_modified = 151, message_modified = 'The door creaks open.', blocked = false });
    eq(talk.page.style, 'narration', 'no speaker');
    frames(1);
    noErrors();
    talk.now, talk.inEvent, talk.toUtf8, talk.page = realNow, realEv, realU, realPage;
end);

test('balloons: find picks the nearest one so named within reach, and what they are', function ()
    local B = require('modules.ui.balloon');
    local mm = AshitaCore:GetMemoryManager();
    local ent = mm:GetEntity();
    local realR = rawget(ent, 'GetRenderFlags0');
    ent.GetRenderFlags0 = function (_, i) return (i == 5 or i == 1) and 0x200 or 0; end
    local f = B.find('Goblin');
    eq(f and f.index, 5, 'found');
    eq(f and f.kind, 'mob', 'an enemy');
    eq(B.find('Nobody'), nil, 'nobody');
    ent.GetRenderFlags0 = realR;
end);


-- ---------------------------------------------------------------- zone changes: the fade and the title

test('regions: each zone\'s region, by the server\'s own table', function ()
    local R = require('lib.regions');
    eq(R.of(100), 0, 'West Ronfaure: Ronfaure');
    eq(R.name(100), 'Ronfaure', 'its name');
    eq(R.name(230), "San d'Oria", 'Southern San d\'Oria');
    eq(R.name(1), 'Norvallen', 'Phanauet Channel');
    eq(R.name(80), 'Ronfaure Front', 'Southern San d\'Oria [S]');
    eq(R.name(50), 'Aht Urhgan', 'Aht Urhgan Whitegate');
    eq(R.name(256), 'Adoulin Islands', 'Western Adoulin');
    eq(R.name(280), nil, 'Mog Garden: no region');
    eq(R.name(nil), nil, 'no zone');
    local n = 0;
    for z, r in pairs(R.ZONES) do
        n = n + 1;
        if not R.NAMES[r] then error('zone ' .. z .. ': region ' .. r .. ' has no name'); end
    end
    eq(n >= 240, true, 'every zone the server puts in a region');
end);

test('zone title: region in capitals over the zone, a Mog House under its zone; up while loading, out once in', function ()
    local zt = require('modules.ui.zonetitle');
    local realName = zt.zoneName;
    local NAMES = { [100] = 'West Ronfaure', [62] = 'Halvung', [280] = 'Mog Garden', [230] = "Southern San d'Oria" };
    zt.zoneName = function (id) return NAMES[id]; end
    local L = zt.lines({ zone = 100 });
    eq(L.region, 'RONFAURE', 'region, in capitals');
    eq(L.name, 'West Ronfaure', 'zone');
    eq(zt.lines({ zone = 62 }).region, nil, 'Halvung in Halvung: once');
    L = zt.lines({ zone = 280 });
    eq(L.region, nil, 'no region');
    eq(L.name, 'Mog Garden', 'still named');
    L = zt.lines({ zone = 230, place = 'Mog House' });
    eq(L.region, "SOUTHERN SAN D'ORIA", 'a Mog House: its zone above');
    eq(L.name, 'Mog House', 'and the place');
    eq(zt.lines({ zone = 9999 }), nil, 'a zone without a name: no title');
    -- comes in as the load starts, stays however long it takes, fades once in
    local T = { at = 10 };
    eq(zt.phase(T, 10, 1), 0, 'a moment first');
    local a, dy = zt.phase(T, 10 + zt.DELAY + zt.IN / 2, 1);
    eq(a > 0 and a < 1 and dy > 0, true, 'coming in');
    a, dy = zt.phase(T, 40, 1);
    eq(a, 1, 'a long load: still up');
    eq(dy, 0, 'in place');
    T.arrived = 40;
    eq(zt.phase(T, 40.5, 1), 1, 'in: stays its second');
    a = zt.phase(T, 41 + zt.OUT / 2, 1);
    eq(a > 0 and a < 1, true, 'then fades');
    eq(zt.phase(T, 41 + zt.OUT + 0.01, 1), nil, 'gone');
    -- a quick load: up its least first
    T = { at = 0, arrived = 0.3 };
    local least = zt.DELAY + zt.IN + zt.MIN;
    eq(zt.phase(T, least - 0.01, 1), 1, 'still up: not yet its least');
    eq(zt.phase(T, least + zt.OUT + 0.01, 1), nil, 'gone after');
    -- the gold: pale at the top of the letters, deeper at their foot
    eq(zt.gold(0)[3] > zt.gold(1)[3], true, 'paler at the top');
    -- letter spacing, and capitals laid out
    local R = zt.layout('RONFAURE', 30, 10, false);
    local plain = zt.layout('RONFAURE', 30, 0, false);
    eq(#R.runs, 8, 'a letter each');
    eq(math.abs(R.w - plain.w - 70) < 0.01, true, 'spaced: ' .. R.w .. ' / ' .. plain.w);
    zt.zoneName = realName;
end);

local function zoneInPacket(zone, mog)
    local b = {};
    for i = 1, 0x100 do b[i] = 0; end
    b[0x30 + 1], b[0x30 + 2] = zone % 256, math.floor(zone / 256);
    b[0x80 + 1] = mog and 1 or 0;
    local s = {};
    for i = 1, #b do s[i] = string.char(b[i]); end
    return { id = 0x00A, data = table.concat(s) };
end

test('zoning: fades out on 0x00B, the name up from 0x00A, back once the player is drawn', function ()
    local Z = require('modules.ui.zoning');
    local realShown = Z.playerShown;
    local shown = true;
    Z.playerShown = function () return shown; end
    Z.reset();
    Z.S = {};
    Z.zone = 100;
    eq(Z.tick(5), 1, 'all there');
    eq(Z.loading(), 0, 'no spinner');
    Z.zoneOut(10);
    local a = Z.tick(10 + Z.FADE_OUT / 2);
    eq(a > 0.4 and a < 0.6, true, 'half way out: ' .. a);
    eq(Z.loading() > 0.4 and Z.loading() < 0.6, true, 'the load coming');
    eq(Z.tick(10 + Z.FADE_OUT), 0, 'out');
    eq(Z.hidden(), true, 'nothing drawn');
    eq(Z.zoning(), true, 'zoning');
    eq(Z.title, false, 'the zone not known yet: the old name goes');
    -- the new zone: its name at once; the old zone's player still drawn for a moment doesn't count
    Z.packet_in(zoneInPacket(101, false));
    eq(Z.state, 'loading', '0x00A: loading');
    eq(Z.pending.zone, 101, 'its zone, from 0x30');
    eq(Z.title and Z.title.zone, 101, 'its name, over the load');
    eq(Z.loading(), 1, 'the spinner up');
    local t0 = Z.inAt;
    Z.tick(t0 + 1);
    eq(Z.state, 'loading', 'still loading: the player not seen gone');
    shown = false;
    Z.tick(t0 + 1.5);
    eq(Z.state, 'loading', 'loading');
    shown = true;
    Z.tick(t0 + 2);
    eq(Z.state, 'in', 'drawn again: in');
    eq(Z.arrivedAt, t0 + 2, 'when');
    eq(Z.zone, 101, 'the zone we are in');
    a = Z.tick(t0 + 2 + Z.FADE_IN / 2);
    eq(a > 0.4 and a < 0.6, true, 'fading back in: ' .. a);
    eq(Z.tick(t0 + 2 + Z.FADE_IN), 1, 'all back');
    eq(Z.state, 'idle', 'done');
    eq(Z.zoning(), false, 'not zoning');
    eq(Z.loading(), 0, 'the spinner gone');
    -- into a Mog House: "Mog House"; out again: the zone
    Z.title = nil;
    Z.zoneOut(50); Z.zoneIn(101, true, 51);
    eq(Z.title and Z.title.place, 'Mog House', 'into the Mog House');
    shown = false; Z.tick(51.2); shown = true; Z.tick(52);
    Z.zoneOut(60); Z.zoneIn(101, false, 61);
    eq(Z.title and Z.title.zone, 101, 'out of it: the zone');
    eq(Z.title.place, nil, 'no place');
    Z.tick(61 + Z.SETTLE);
    eq(Z.state, 'in', 'still drawn after SETTLE seconds: in');
    Z.playerShown = realShown;
    Z.reset();
end);

test('zoning: through a zone line (0x05E) the name goes up at the zone-out and the zone-in keeps it', function ()
    local Z = require('modules.ui.zoning');
    local zl = require('lib.zonelines');
    local realShown, realZone, realTO = Z.playerShown, Z.currentZone, zl.TO;
    Z.playerShown = function () return false; end
    local here = 100;
    Z.currentZone = function () return here; end
    zl.TO = { [100] = { z2s0 = 230, zmr0 = 100 } };
    Z.reset();
    Z.S = {};
    local function line(id)
        return { id = 0x05E, data = string.char(0x5E, 0x0A, 0, 0) .. id .. string.rep('\0', 12) };
    end
    -- walked into a zone line, the server answers with 0x00B: the name up at once, before the 0x00A
    Z.packet_out(line('z2s0'));
    eq(Z.heading and Z.heading.zone, 230, 'where the line leads');
    Z.zoneOut(Z.heading.at + 0.5);
    eq(Z.title and Z.title.zone, 230, 'the name up at the zone-out');
    local at = Z.title.at;
    Z.title = nil;                                   -- (zonetitle took it)
    Z.zoneIn(230, false, at + 3);
    eq(Z.title, nil, 'the zone-in keeps the one up');
    Z.tick(at + 3 + Z.SETTLE + 1);
    -- the id the other way round
    Z.reset(); Z.S = {};
    Z.packet_out(line('0s2z'));
    eq(Z.heading and Z.heading.zone, 230, 'read either way round');
    -- the zone-in somewhere else: its own name
    Z.zoneOut(Z.heading.at + 0.2);
    Z.title = nil;
    Z.zoneIn(231, false, Z.outAt + 2);
    eq(Z.title and Z.title.zone, 231, 'a different zone: its name');
    -- a Mog House door ("zm.." back into the zone): "Mog House" up at the zone-out, kept at the zone-in
    Z.reset(); Z.S = {};
    Z.packet_out(line('zmr0'));
    eq(Z.heading and Z.heading.mog, true, 'a Mog House door');
    Z.zoneOut(Z.heading.at + 0.2);
    eq(Z.title and Z.title.place, 'Mog House', 'its name up at the zone-out');
    eq(Z.title.zone, 100, 'over its zone');
    Z.title = nil;
    Z.zoneIn(100, true, Z.outAt + 3);
    eq(Z.title, nil, 'kept at the zone-in');
    -- the way out ("zmrq"): 0x17 0 is out into its own zone; another area waits for the zone-in
    local function exitLine(n)
        local d = string.char(0x5E, 0x0A, 0, 0) .. 'zmrq' .. string.rep('\0', 0x20);
        return { id = 0x05E, data = d:sub(1, 0x17) .. string.char(n) .. d:sub(0x19) };
    end
    Z.reset(); Z.S = {};
    Z.packet_out(exitLine(0));
    eq(Z.heading and Z.heading.zone, 100, 'out into its own zone');
    eq(Z.heading.mog, false, 'not the Mog House');
    Z.packet_out(exitLine(3));
    eq(Z.heading, nil, 'to another area: not known');
    -- a Mog House known at the zone-out, the zone-in not one: its own name
    Z.packet_out(line('zmr0'));
    Z.zoneOut(Z.heading.at + 0.2);
    Z.title = nil;
    Z.zoneIn(100, false, Z.outAt + 2);
    eq(Z.title and Z.title.place, nil, 'not the Mog House after all: the zone');
    -- a zone line long ago, then a warp: not that line's zone
    Z.reset(); Z.S = {};
    Z.packet_out(line('z2s0'));
    Z.zoneOut(Z.heading.at + Z.HEADING_FOR + 1);
    eq(Z.title, false, 'a stale zone line counts for nothing');
    -- an unknown line, a short packet: nothing
    Z.reset(); Z.S = {};
    Z.packet_out(line('qqqq'));
    eq(Z.heading, nil, 'unknown line');
    Z.packet_out({ id = 0x05E, data = 'ab' });
    eq(Z.heading, nil, 'short packet');
    Z.playerShown, Z.currentZone, zl.TO = realShown, realZone, realTO;
    Z.reset();
end);

test('zone title: up through the black screen from the zone-out; a zone-out with no known zone takes the old one down', function ()
    local Z = require('modules.ui.zoning');
    local zt = require('modules.ui.zonetitle');
    local zl = require('lib.zonelines');
    local realShown, realName, realClock, realZClock, realZone, realTO =
        Z.playerShown, zt.zoneName, zt.clock, Z.clock, Z.currentZone, zl.TO;
    local t = 0;
    Z.clock = function () return t; end
    zt.clock = function () return t; end
    Z.playerShown = function () return false; end
    Z.currentZone = function () return 100; end
    zl.TO = { [100] = { z2s0 = 230 } };
    zt.zoneName = function (id) return id == 230 and 'Southern San d\'Oria' or 'West Ronfaure'; end
    Z.reset();
    Z.S = ui.S;
    t = 10;
    Z.packet_out({ id = 0x05E, data = string.char(0x5E, 0x0A, 0, 0) .. 'z2s0' .. string.rep('\0', 12) });
    Z.packet_in({ id = 0x00B, data = string.rep('\0', 0x30) });
    zt.draw();
    eq(zt.now and zt.now.zone, 230, 'taken at the zone-out');
    eq((zt.phase(zt.now, t, 1)), 0, 'not yet: the screen going black');
    t = 10 + zt.DELAY + zt.IN;
    Z.tick(); zt.draw();
    eq(Z.state, 'out', 'still leaving, no zone-in yet');
    eq((zt.phase(zt.now, t, 1)), 1, 'all the way in, before the zone-in');
    Z.zoneIn(230, false);
    zt.draw();
    eq(zt.now and zt.now.at, 10, 'the same one, not started again');
    -- a warp later: the old name, if still up, goes at the zone-out
    zt.now.arrived = nil;
    Z.state = 'idle';
    t = 40;
    Z.zoneOut();
    zt.draw();
    eq(zt.now, nil, 'gone at a zone-out with no known zone');
    Z.playerShown, zt.zoneName, zt.clock, Z.clock, Z.currentZone, zl.TO =
        realShown, realName, realClock, realZClock, realZone, realTO;
    Z.reset();
end);

test('zone title: Cinzel when installed, its metrics from the file, the lower case smaller, a long name fitted', function ()
    local zt = require('modules.ui.zonetitle');
    -- a font file's tables: head (units per em), hhea (ascent, descent), OS/2 (capital height)
    local function be16(v) if v < 0 then v = v + 65536; end return string.char(math.floor(v / 256) % 256, v % 256); end
    local function be32(v)
        return string.char(math.floor(v / 16777216) % 256, math.floor(v / 65536) % 256, math.floor(v / 256) % 256, v % 256);
    end
    local head = string.rep('\0', 18) .. be16(1000) .. string.rep('\0', 32);
    local hhea = string.rep('\0', 4) .. be16(1000) .. be16(-200) .. string.rep('\0', 28);
    local os2 = be16(4) .. string.rep('\0', 86) .. be16(700) .. string.rep('\0', 6);
    local d0 = 12 + 3 * 16;
    local file = be32(0x00010000) .. be16(3) .. string.rep('\0', 6)
        .. 'head' .. be32(0) .. be32(d0) .. be32(#head)
        .. 'hhea' .. be32(0) .. be32(d0 + #head) .. be32(#hhea)
        .. 'OS/2' .. be32(0) .. be32(d0 + #head + #hhea) .. be32(#os2)
        .. head .. hhea .. os2;
    local m = zt.fontMetrics(file);
    eq(m and math.abs(m.cap - 700 / 1200) < 1e-9, true, 'capital height of the line');
    eq(m and math.abs(m.base - 1000 / 1200) < 1e-9, true, 'baseline of the line');
    eq(zt.fontMetrics('junk'), nil, 'not a font');
    -- installed: the name in Cinzel Decorative, the region in Cinzel
    local realExists, realDirs = ashita.fs.exists, zt.displayDirs;
    local fonts = {};
    local realAdd, realPush, realPop, realCalc = imgui.AddFontFromFileTTF, imgui.PushFont, imgui.PopFont, imgui.CalcTextSize;
    local px = 16;
    imgui.PushFont = function (_, size) px = size or 16; end
    imgui.PopFont = function () end
    imgui.CalcTextSize = function (t) return #tostring(t) * px * 0.6, px; end
    imgui.AddFontFromFileTTF = function (path) fonts[path] = fonts[path] or { path = path }; return fonts[path]; end
    zt.displayDirs = function () return { 'X:\\f\\' }; end
    ashita.fs.exists = function (path) return path == 'X:\\f\\CinzelDecorative-Bold.otf' or path == 'X:\\f\\Cinzel-Bold.otf'; end
    zt.resetFonts();
    local N = zt.layout('New Gridania', 100, nil, true, 'name');
    eq(zt.faceName(N.how), 'CinzelDecorative-Bold.otf', 'the name in Cinzel Decorative');
    eq(N.runs[1].t, 'N', 'a capital as it is');
    eq(N.runs[2].t, 'e', 'the lower case kept (its plain capital)');
    eq(math.abs(N.runs[2].px - N.runs[1].px * zt.DISPLAY_SMALL) < 1e-9, true, 'drawn smaller');
    local R = zt.layout('GRIDANIA', 30, 24, false, 'region');
    eq(zt.faceName(R.how), 'Cinzel-Bold.otf', 'the region in Cinzel');
    -- too wide for the screen: smaller to fit
    local F = zt.fitted('New Gridania', 100, nil, true, 'name', N.w);
    eq(F.w <= N.w * zt.FIT * 1.02, true, 'fits (to a whole pixel size)');
    eq(F.cap < 100, true, 'smaller');
    -- the XIV look imported: Jupiter over Cinzel; where Jupiter lacks a letter (AXIS would draw it): Cinzel
    local xf = require('modules.ui.xivfont');
    local realFamily, realMeasure = xf.familyOf, xf.measure;
    xf.familyOf = function () return 'Jupiter'; end
    xf.measure = function (t, p) return #t * p * 0.5, p; end
    eq(zt.faceName(zt.layout('New Gridania', 100, nil, true, 'name').how), 'Jupiter', 'the name in Jupiter');
    eq(zt.faceName(zt.layout('GRIDANIA', 30, 24, false, 'region').how), 'Jupiter', 'the region in Jupiter');
    xf.familyOf = function () return 'AXIS'; end
    eq(zt.faceName(zt.layout('New Gridania', 100, nil, true, 'name').how), 'CinzelDecorative-Bold.otf', 'not AXIS');
    xf.familyOf, xf.measure = realFamily, realMeasure;
    -- not installed: Jupiter or a serif, as before
    ashita.fs.exists = function () return false; end
    zt.resetFonts();
    local J = zt.layout('New Gridania', 100, nil, true, 'name');
    eq(zt.faceName(J.how) ~= 'CinzelDecorative-Bold.otf', true, 'no Cinzel');
    ashita.fs.exists, zt.displayDirs, imgui.AddFontFromFileTTF = realExists, realDirs, realAdd;
    imgui.PushFont, imgui.PopFont, imgui.CalcTextSize = realPush, realPop, realCalc;
    zt.resetFonts();
end);

test('zoning: never left hidden (a zone that fails, a load that never ends), and off means no fade', function ()
    local Z = require('modules.ui.zoning');
    local realShown = Z.playerShown;
    Z.playerShown = function () return false; end
    Z.reset();
    Z.S = {};
    Z.zoneOut(100);
    Z.tick(100 + 5);
    eq(Z.hidden(), true, 'out, waiting on the zone-in');
    Z.tick(100 + Z.OUT_TIMEOUT);
    eq(Z.state, 'in', 'no zone-in: back');
    eq(Z.tick(100 + Z.OUT_TIMEOUT + Z.FADE_IN), 1, 'all of it');
    eq(Z.title, false, 'no title for a zone not reached');
    Z.zoneOut(200); Z.zoneIn(7, false, 201);
    Z.tick(201 + Z.LOAD_TIMEOUT - 1);
    eq(Z.state, 'loading', 'still loading');
    Z.tick(201 + Z.LOAD_TIMEOUT);
    eq(Z.state, 'in', 'a load that never finishes: back');
    eq(Z.why, 'timed out', 'and why');
    -- a zone-out again while fading in starts from where it was
    Z.zoneOut(201 + Z.LOAD_TIMEOUT + Z.FADE_IN / 2);
    eq(Z.from > 0 and Z.from < 1, true, 'from part way');
    -- fading off: the windows stay, the zone is still followed (for the title)
    Z.S = { zone_fade = false };
    eq(Z.strength(), 1, 'no fade');
    eq(Z.hidden(), false, 'never hidden');
    Z.playerShown = realShown;
    Z.reset();
end);

test('fade: every colour drawn is scaled, the draw lists and colours are put back after', function ()
    local F = require('modules.ui.fade');
    eq(F.scale(0xFFFFFFFF, 0.5), 0x80FFFFFF, 'white at half');
    eq(F.scale(0x40112233, 0), 0x00112233, 'gone');
    eq(F.scale(-1, 1), 0xFFFFFFFF, 'signed (bit ops)');
    eq(F.pack({ 1, 0, 0, 1 }), 0xFF0000FF, 'red, ImGui\'s order');
    eq(F.pack({ 0, 0, 1 }), 0xFFFF0000, 'no alpha: 1');
    local seen = {};
    local real = {
        AddRectFilled = function (_, p0, p1, col) seen[#seen + 1] = col; end,
        AddImage = function (_, tex, p0, p1, uv0, uv1, col) seen[#seen + 1] = col; end,
        AddText = function (_, a1, a2, a3, a4) seen[#seen + 1] = type(a1) == 'table' and a2 or a4; end,
        AddRectFilledMultiColor = function (_, p0, p1, c1, c2, c3, c4) seen[#seen + 1] = c1 + c2 + c3 + c4; end,
        PushClipRect = function () seen[#seen + 1] = 'clip'; end,
    };
    local gwdl, gu32 = imgui.GetWindowDrawList, imgui.GetColorU32;
    imgui.GetWindowDrawList = function () return real; end
    local out = F.run(0.5, function (x)
        local dl = imgui.GetWindowDrawList();
        dl:AddRectFilled({ 0, 0 }, { 1, 1 }, 0xFF000000, 2);
        dl:AddImage(1, { 0, 0 }, { 1, 1 }, { 0, 0 }, { 1, 1 });
        dl:AddText({ 0, 0 }, imgui.GetColorU32({ 1, 1, 1, 1 }), 'hi');
        dl:AddText('font', 20, { 0, 0 }, 0xFF000000, 'hi');
        dl:AddRectFilledMultiColor({ 0, 0 }, { 1, 1 }, 0xFF000000, 0, 0, 0);
        dl:PushClipRect({ 0, 0 }, { 1, 1 });
        return x * 2;
    end, 21);
    eq(out, 42, 'what fn returns');
    eq(seen[1], 0x80000000, 'a rectangle');
    eq(seen[2], 0x80FFFFFF, 'a picture without a colour: white, at half');
    eq(seen[3], 0x80FFFFFF, 'a colour made with GetColorU32: scaled once');
    eq(seen[4], 0x80000000, 'text with its font');
    eq(seen[5], 0x80000000, 'corner colours');
    eq(seen[6], 'clip', 'the rest goes through');
    eq(imgui.GetWindowDrawList() == real, true, 'the draw list back');
    eq(imgui.GetColorU32 == gu32, true, 'GetColorU32 back');
    -- an error still puts them back
    local ok = pcall(F.run, 0.5, function () error('boom'); end);
    eq(ok, false, 'the error comes through');
    eq(imgui.GetWindowDrawList() == real, true, 'put back after an error');
    eq(F.a, 1, 'full strength again');
    -- all the way: just runs; none: doesn't
    local ran = 0;
    F.run(1, function () ran = ran + 1; end);
    F.run(0, function () ran = ran + 10; end);
    eq(ran, 1, 'full runs, nothing skips');
    imgui.GetWindowDrawList = gwdl;
end);

test('zone change in the windows: the windows out, the name over the load', function ()
    local Z = require('modules.ui.zoning');
    local zt = require('modules.ui.zonetitle');
    local realShown, realName, realClock, realZClock = Z.playerShown, zt.zoneName, zt.clock, Z.clock;
    local t = 0;
    Z.clock = function () return t; end
    zt.clock = function () return t; end
    Z.playerShown = function () return true; end
    zt.zoneName = function () return 'West Ronfaure'; end
    Z.reset();
    Z.S = ui.S;
    local wasShown = ui.shown();
    local function step(at) t = at; Z.tick(); frames(1); end
    Z.zoneOut();
    step(1);
    eq(ui.shown(), false, 'faded out: the windows aren\'t drawn');
    Z.zoneIn(100, false);
    step(1 + zt.DELAY + zt.IN);
    eq(zt.now and zt.now.lines.region, 'RONFAURE', 'the name up over the load, its region above');
    eq(zt.now and zt.now.arrived, nil, 'still loading');
    eq(Z.loading(), 1, 'the spinner up');
    local ok, err = pcall(zt.draw);
    eq(ok, true, 'draws: ' .. tostring(err));
    step(1 + Z.SETTLE);
    eq(Z.state, 'in', 'in');
    eq(zt.now ~= nil, true, 'the name a moment longer');
    step(t + Z.FADE_IN);
    eq(ui.shown(), wasShown, 'the windows back');
    step(t + 60);
    eq(zt.now, nil, 'the name gone');
    -- shown on demand
    zt.show(100, false);
    step(t + 1);
    eq(zt.now and zt.now.lines.name, 'West Ronfaure', '/xihq zone title show');
    step(t + 60);
    eq(zt.now, nil, 'and gone');
    noErrors();
    Z.playerShown, zt.zoneName, zt.clock, Z.clock = realShown, realName, realClock, realZClock;
    Z.reset();
end);

test('zoning: a 0x00B that isn\'t a zone change: a logout settles at once; still drawn, the UI comes back', function ()
    local Z = require('modules.ui.zoning');
    local Sn = require('lib.session');
    local realShown, realStatus = Z.playerShown, Sn.loginStatus;
    local shown, st = true, 2;
    Z.playerShown = function () return shown; end
    Sn.loginStatus = function () return st; end
    Sn.reset();
    Z.reset();
    Z.S = {};
    -- you stay in the world, drawn all along (an instant logout the server didn't carry out, say)
    Z.zoneOut(10);
    Z.tick(10 + Z.STAY - 1);
    eq(Z.state, 'out', 'a while: still out');
    Z.tick(10 + Z.STAY);
    eq(Z.state, 'in', 'drawn all along: back');
    eq(Z.why, 'still in the world', 'and why');
    -- a real zone change takes you off the screen: it waits for the zone-in
    Z.reset();
    Z.zoneOut(20);
    shown = false;
    Z.tick(21);
    shown = true;
    Z.tick(20 + Z.STAY + 1);
    eq(Z.state, 'out', 'gone from the screen once: still waiting on the zone-in');
    -- a logout: the title screen
    Z.reset();
    Z.zoneOut(40);
    st = 0;
    Z.tick(40.1);
    Z.tick(40.3);
    eq(Z.state, 'idle', 'at the title: nothing loading');
    eq(Z.loading(), 0, 'no spinner');
    eq(Z.strength() < 1, true, 'the UI away (the session rule)');
    Z.playerShown, Sn.loginStatus = realShown, realStatus;
    Sn.reset();
    Z.reset();
end);

test('session: logged out, the windows fade and keys go to the game; back in, back; a quiet server is no logout', function ()
    local Z = require('modules.ui.zoning');
    local Sn = require('lib.session');
    local gs = require('lib.gamestate');
    local realStatus, realClock = Sn.loginStatus, Sn.clock;
    local st, now = 2, 0;
    Sn.loginStatus = function () return st; end
    Sn.clock = function () return now; end
    Sn.reset();
    Z.reset();
    Z.S = ui.S;
    local function run(a, b) for x = a, b, 0.05 do Z.tick(x); end end
    run(0, 1);
    eq(ui.shown(), true, 'in a session: the windows');
    eq(gs.loggedIn(), true, 'logged in');
    -- logged out: the title screen and character select are the game's
    st = 0;
    eq(gs.loggedIn(), false, 'at the title: keys to the game');
    run(1.05, 1.15);
    eq(Z.strength() > 0.2 and Z.strength() < 0.8, true, 'fading out: ' .. Z.strength());
    run(1.2, 2);
    eq(Z.strength(), 0, 'gone');
    eq(ui.shown(), false, 'no windows');
    eq(ui.titleShown(), false, 'no zone name or spinner at the title');
    Z.zoneOut(2.1);
    eq(Z.betweenZones(), false, 'a logout\'s 0x00B: not a zone change (no chat over the title)');
    Z.reset();
    -- in the world again (a relog's zone-in)
    st = 2;
    run(3, 4);
    eq(Z.strength(), 1, 'back');
    eq(ui.shown(), true, 'the windows back');
    -- the server quiet a long while (an idle Mog House): still on, the windows stay
    now = 100;
    Sn.packet_in();
    now = 100 + 600;
    eq(Sn.active(), true, 'quiet ten minutes: still on');
    eq(gs.loggedIn(), true, 'still logged in');
    run(30, 31);
    eq(ui.shown(), true, 'the windows stay');
    Sn.packet_in();
    eq(Sn.quiet, false, 'the server again');
    -- with the fade off: at once
    Z.S = { zone_fade = false };
    st = 0;
    Z.tick(50);
    eq(Z.strength(), 0, 'fade off: gone at once');
    st = 2;
    Z.tick(50.1);
    eq(Z.strength(), 1, 'and back at once');
    -- the login state unreadable: on
    Sn.loginStatus = function () return nil; end
    eq(Sn.active(), true, 'can\'t tell: on');
    Sn.loginStatus, Sn.clock = realStatus, realClock;
    Sn.reset();
    Z.S = ui.S;
    Z.reset();
end);

test('Log Out / Exit Game: FFXIV\'s box asks, then follows the game\'s 30 seconds; Cancel, standing up, classic', function ()
    local L = require('modules.ui.logout');
    local box = require('modules.ui.windows.logout');
    local system = require('modules.ui.windows.system');
    local net = require('modules.ui.net');
    local pkt = require('modules.ui.pkt');
    local now = 100;
    local realClock, realStatus = L.clock, L.status;
    L.clock = function () return now; end
    local status = 0;
    L.status = function () return status; end
    local out = {};
    pkt.out = function (id, b) out[#out + 1] = { id = id, b = b }; end
    local function msg(id, secs)
        local b = pkt.new(0x053, 0x10);
        pkt.u32(b, 0x04, secs); pkt.u16(b, 0x0C, id);
        net.packet_in({ id = 0x053, data = pkt.bytes(b) });
    end
    local function canceled()
        local n = 0;
        for _, o in ipairs(out) do if o.id == 0x0E8 and o.b[5] == 2 then n = n + 1; end end
        return n;
    end
    L.reset();

    -- from the System menu: asked first, the System menu goes
    ui.wm.open('system');
    eq(system.items()[9][1], 'Exit Game');
    eq(system.items()[9][2](), nil, 'the System menu closes');
    eq(L.phase, 'confirm', 'asked first');
    eq(L.kind, 'shutdown');
    eq(L.ASK[L.kind], 'Log out and exit the game?', 'FFXIV\'s question');
    eq(ui.wm.isOpen('logout'), true, 'the box up');
    frames(2); noErrors();
    -- Esc (or the X) while asking: gone, nothing sent
    local before = #sent;
    eq(ui.escape(), true, 'Esc closes it');
    eq(L.phase, nil, 'not asked any more');
    eq(ui.wm.isOpen('logout'), false);
    eq(#sent, before, 'no command');
    eq(canceled(), 0, 'nothing to cancel');

    -- OK: the game's own /logout, 30/30 until the server answers
    system.items()[8][2]();
    eq(L.kind, 'logout');
    eq(L.ok(), true);
    eq(sent[#sent], '/logout', 'the game\'s own command');
    eq(L.phase, 'waiting');
    eq(L.counter(), nil, 'no count until the server starts one');
    frames(2); noErrors();
    -- the server starts it (message 7, 30 s), then ticks; the box counts each second between
    msg(7, 30);
    eq(L.phase, 'counting');
    eq(L.counter(), '30/30');
    now = now + 3;
    eq(L.counter(), '27/30', 'each second');
    msg(7, 25); now = now + 5; msg(7, 20); now = now + 3;
    eq(L.counter(), '17/30', 'FFXIV\'s 17/20, for XI');
    eq(L.ok(), false, 'OK does nothing now');
    frames(2); noErrors();
    -- Cancel: the game asked to stop healing (0x0E8, off), which ends its timer
    eq(L.cancel(), true);
    eq(canceled(), 1, '0x0E8 mode 2 sent');
    eq(#out[#out].b, 8, 'its size');
    eq(L.phase, nil); eq(ui.wm.isOpen('logout'), false, 'the box gone');

    -- typed /logout or /shutdown (or a macro): the server's message brings the count up, no second question
    now = 200; status = 0;
    msg(35, 30);
    eq(L.phase, 'counting', 'up at once');
    eq(L.kind, 'shutdown');
    eq(ui.wm.isOpen('logout'), true);
    -- the game cancels it (moved, got hit): sat down, then standing again
    frames(1);
    eq(L.phase, 'counting', 'not sat down yet: still going');
    status = L.HEALING; frames(1);
    status = 0; frames(1); now = now + L.STAND; frames(1);
    eq(L.phase, nil, 'stood up: the game cancelled it');
    eq(ui.wm.isOpen('logout'), false, 'the box closes');
    eq(canceled(), 1, 'nothing more sent');

    -- the X while counting is Cancel
    msg(7, 30); status = L.HEALING; frames(1);
    ui.wm.close('logout');
    eq(canceled(), 2, 'the X cancels');
    eq(L.phase, nil);

    -- no tick from the server for a while: over
    msg(7, 30); now = now + L.QUIET + 1; frames(1);
    eq(L.phase, nil, 'quiet: gone');
    -- the logout itself (the zone-out): the box goes, nothing sent
    msg(7, 5);
    net.packet_in({ id = 0x00B, data = string.rep('\0', 0x30) });
    eq(L.phase, nil, 'logged out');
    eq(canceled(), 2);
    -- OK and the server refusing (no message): the box goes after a moment
    system.items()[8][2](); L.ok(); now = now + L.WAIT + 1; frames(1);
    eq(L.phase, nil, 'refused: gone');
    eq(canceled(), 2, 'nothing to cancel');

    -- classic mode (XIHQ off): none of it
    S.enabled = false; frames(1);
    eq(L.ask('logout'), false, 'no box');
    msg(7, 30);
    eq(L.phase, nil, 'the game\'s own logout, untouched');
    msg(7, 30);
    S.enabled = true; frames(1);
    -- turned off mid-count: the box goes, the game's logout carries on
    msg(7, 30); eq(L.phase, 'counting');
    S.enabled = false; frames(1);
    eq(L.phase, nil); eq(canceled(), 2, 'not cancelled');
    S.enabled = true; frames(1);
    -- never back up on loading
    eq(box.def.visible(), false);
    noErrors();
    L.clock, L.status, pkt.out = realClock, realStatus, nil;
    L.reset();
end);

test('The game\'s Yes / No boxes: XIHQ\'s box asks the same, answered with the game\'s own keys', function ()
    local C = require('modules.ui.confirm');
    local box = require('modules.ui.windows.confirm');
    eq(ui.shown(), true, 'windows drawn');
    -- a stand-in game: the helper, its box, the question
    local game = { cb = 0, cursor = 2, count = 2, cancel = 1, mode = 0, menu = 'comyn',
        text = 'Throw away \30\2Potion\30\1?\0leftovers', moves = true, answered = nil };
    local u32 = {
        [0x0F00 + C.SIG_NAME] = 0x2100, [0x1000 + C.SIG_NAME] = 0x2000, [0x1000 + C.SIG_GLOBAL] = 0x3000,
        [0x3000] = 0x4000, [0x4000 + C.BOX] = 0x7000, [0x4000 + C.TEXT] = 0x6000,
    };
    local strs = { [0x2000] = 'menu    comyn   ', [0x2100] = 'menu    shopbuy ' };
    local real = { mem = C.mem, find = C.find, menu = C.menu, now = C.now, tap = C.tap, toUtf8 = C.toUtf8 };
    C.mem = {
        read32 = function (a)
            if a == 0x4000 + C.CB then return game.cb; end
            if a == 0x4000 + C.MODE then return game.mode; end
            return u32[a] or 0;
        end,
        read16 = function (a)
            if a == 0x7000 + C.CURSOR then return game.cursor; end
            if a == 0x7000 + C.COUNT then return game.count; end
            return 0;
        end,
        read8 = function (a) if a == 0x4000 + C.CANCEL then return game.cancel; end return 0; end,
        str = function (a, n) if a == 0x6000 then return game.text; end return strs[a] or ''; end,
    };
    local finds = 0;
    C.find = function (_, n) finds = finds + 1; return ({ [0] = 0x0F00, [1] = 0x1000 })[n] or 0; end
    C.menu = function () return game.menu; end
    C.toUtf8 = function (s) return s; end
    local now = 50;
    C.now = function () return now; end
    local taps = {};
    C.tap = function (dik)
        taps[#taps + 1] = dik;
        if not game.moves then return; end
        if dik == 0xC8 or dik == 0xCB then game.cursor = 1;
        elseif dik == 0xD0 or dik == 0xCD then game.cursor = 2;
        elseif dik == 0x1C then game.answered = game.cursor == 1; game.cb = 0; end
    end
    C.at = nil; C.reset();
    local function hidden() local h = ui.nativeHidden(); return h ~= nil and h.comyn == true; end
    local function step(n) for _ = 1, n or 1 do now = now + C.STEP + 0.01; frames(1); end end

    -- nothing asked
    frames(1);
    eq(C.global(), 0x3000, 'found by its name, past the other box made the same way');
    eq(C.q, nil); eq(ui.wm.isOpen('confirm'), false); eq(hidden(), false);
    -- the game asks: XIHQ's box, the game's not drawn
    game.cb = 0x5000;
    frames(1);
    eq(C.q and C.q.text, 'Throw away Potion?', 'the question, its codes dropped');
    eq(C.q.cursor, 2, 'the game\'s cursor (No, as it opens)');
    eq(ui.wm.isOpen('confirm'), true, 'XIHQ\'s box up');
    eq(hidden(), true, 'the game\'s box not drawn');
    frames(2); noErrors();
    -- the player's own keys move the game's cursor: XIHQ's follows
    game.cursor = 1; frames(1);
    eq(C.q.cursor, 1);
    game.cursor = 2; frames(1);
    -- Yes: the cursor up, then Enter, as a player would
    eq(C.answer(true), true);
    step(4);
    eq(table.concat(taps, ','), tostring(0xC8) .. ',' .. tostring(0x1C), 'Up, then Enter');
    eq(game.answered, true, 'the game took Yes');
    eq(C.q, nil); eq(ui.wm.isOpen('confirm'), false, 'the box gone with the game\'s'); eq(hidden(), false);

    -- No, from the button, cursor already there: Enter alone
    taps = {}; game.cb, game.cursor, game.answered = 0x5000, 2, nil;
    frames(1);
    eq(ui.wm.isOpen('confirm'), true);
    C.answer(false); step(3);
    eq(table.concat(taps, ','), tostring(0x1C)); eq(game.answered, false, 'No');
    -- the X is No
    taps = {}; game.cb, game.cursor = 0x5000, 1;
    frames(1);
    ui.wm.close('confirm');
    step(4);
    eq(game.answered, false, 'the X answered No'); eq(table.concat(taps, ','), tostring(0xD0) .. ',' .. tostring(0x1C));

    -- a game whose Up/Down don't move this box: Left/Right instead
    taps = {}; game.cb, game.cursor = 0x5000, 2;
    frames(1);
    local realTap = C.tap;
    C.tap = function (dik) if dik == 0xC8 or dik == 0xD0 then taps[#taps + 1] = dik; return; end realTap(dik); end
    C.answer(true); step(8);
    eq(game.answered, true, 'Yes, by Left');
    C.tap = realTap;

    -- an answer that doesn't take: the game's own box is left to the player, until it goes
    taps = {}; game.cb, game.cursor, game.moves = 0x5000, 2, false;
    frames(1);
    C.answer(true);
    now = now + C.GIVE_UP + 1; frames(1);
    eq(C.q, nil, 'given up'); eq(hidden(), false, 'the game\'s box drawn again');
    frames(2);
    eq(ui.wm.isOpen('confirm'), false, 'and stays the game\'s');
    game.cb = 0; frames(1);
    game.cb, game.moves = 0x5000, true; frames(1);
    eq(ui.wm.isOpen('confirm'), true, 'the next one is XIHQ\'s again');
    game.cb = 0; frames(1);

    -- left to the game: a mode that works with a target, not two answers, or another menu on top
    game.cb, game.mode = 0x5000, 1; frames(1);
    eq(C.q, nil, 'a mode other than 0'); eq(hidden(), false);
    game.mode, game.count = 0, 3; frames(1);
    eq(C.q, nil, 'not a Yes / No');
    game.count, game.menu = 2, 'inventor'; frames(1);
    eq(C.q, nil, 'not up');
    game.menu = 'comyn'; frames(1);
    eq(C.q ~= nil, true);
    -- classic mode: the game's own
    S.enabled = false; frames(1);
    eq(C.q, nil); eq(ui.wm.isOpen('confirm'), false); eq(ui.nativeHidden(), nil, 'nothing hidden');
    S.enabled = true; frames(1);
    eq(ui.wm.isOpen('confirm'), true, 'back');
    game.cb = 0; frames(1);
    eq(box.def.visible(), false);
    noErrors();
    for k, v in pairs(real) do C[k] = v; end
    C.at = nil; C.reset();
end);

test('balloons: only lines the game shows as spoken; hidden lines and your own commands make none', function ()
    local B = require('modules.ui.balloon');
    local talk = require('modules.ui.windows.talk');
    local realNow, realFind, realEng, realWhere, realEv, realU = B.now, B.find, B.engaged, B.where, talk.inEvent, talk.toUtf8;
    local realList, realBattle, realS = B.list, B.battle, B.S;
    B.list, B.battle = {}, nil;
    local clock = 300;
    B.now = function () clock = clock + 2; return clock; end   -- 2 s apart: never taken for the game's copies
    B.engaged = function () return false; end
    B.where = function () return 900, 400; end
    talk.inEvent = function () return false; end
    talk.toUtf8 = function (x) return x; end
    local who = { Me = { index = 0x400, kind = 'player' }, Pal = { index = 0x401, kind = 'player' } };
    B.find = function (name) return who[name]; end

    eq(B.command('!hcicons'), true, 'a server command');
    eq(B.command('  /wave'), true, 'a / command');
    eq(B.command('hello!'), false, 'speech');

    -- the hcicons add-on sends "/say !hcicons", the game prints its copy and the add-on hides it
    talk.text_in({ mode = 1, message = 'Me : !hcicons', blocked = true });
    eq(#B.list, 0, 'hidden by another add-on: no balloon');
    -- hidden before XIHQ's chat, which then hides the game's log too: XIHQ passes what it was before
    talk.text_in({ mode = 1, message = 'Me : !hcicons', blocked = true }, true);
    eq(#B.list, 0, 'hidden: none');
    -- not hidden by anyone: the game's copy of a command you sent still makes none
    talk.text_in({ mode = 1, message = 'Me : !hcicons', blocked = true }, false);
    eq(#B.list, 0, 'your own ! command: none');
    talk.text_in({ mode = 2, message = 'Me : !release', blocked = false });
    eq(#B.list, 0, 'shouted, still a command');
    -- XIHQ's chat hid the game's log of a real line (hide_native): it is still spoken
    talk.text_in({ mode = 1, message = 'Me : hello there', blocked = true }, false);
    eq(#B.list, 1, 'your own say: over your head');
    eq(B.list[1].text, 'hello there');
    talk.text_in({ mode = 9, message = 'Pal : !wow', blocked = false });
    eq(#B.list, 2, "a line another player said: the server sent it, so it was spoken");
    talk.text_in({ mode = 9, message = 'Pal : psst', blocked = true });
    eq(B.list[2].text, '!wow', 'hidden from the log: no balloon');

    -- the add-on passes the line's hidden state from before its own chat to the talk window
    local src = '';
    local fh = io.open(package.path:match('^(.-)/%?%.lua') .. '/xihq.lua', 'r');
    if fh then src = fh:read('*a'); fh:close(); end
    eq(src:find('local hidden = e.blocked;', 1, true) ~= nil and src:find('pcall(talk.text_in, e, hidden)', 1, true) ~= nil,
        true, 'xihq.lua hands talk the state from before its chat');

    B.now, B.find, B.engaged, B.where, talk.inEvent, talk.toUtf8 = realNow, realFind, realEng, realWhere, realEv, realU;
    B.list, B.battle, B.S = realList, realBattle, realS;
end);

test('HUD: status names in tips; your buffs and debuffs in their own windows; the bars, their tag and the EXP bar', function ()
    local hud = require('modules.ui.windows.hud');
    local st = require('modules.ui.statuses');
    local wm = ui.wm;
    local NAMES = { [40] = 'Protect', [33] = 'Haste', [4] = 'Paralysis' };
    local DESC = { [40] = 'Defense is enhanced.', [33] = 'Attack speed is increased.', [4] = 'Paralyzed.' };
    local realIcon, realBuffs = resource.GetStatusIconById, player.GetBuffs;
    local keep = {};
    for _, k in ipairs({ 'GetSubJob', 'GetSubJobLevel', 'GetIsLimitModeEnabled', 'GetLimitPoints', 'GetMeritPoints', 'GetMeritPointsMax' }) do
        keep[k] = rawget(player, k);
    end
    local realTip, realDL = W.tip, imgui.GetWindowDrawList;
    local was = {};
    for _, id in ipairs({ 'party', 'buffs', 'debuffs', 'parameters', 'exp' }) do was[id] = wm.isOpen(id); end
    local ok, err = pcall(function ()
    resource.GetString = function (_, t, id) if t == 'buffs.names' then return NAMES[id]; end return nil; end
    resource.GetStatusIconById = function (_, id) return { Description = { DESC[id] or '' } }; end   -- no picture
    -- the name from the game's status names; what it does from its icon's entry
    eq(game.buffName(40), 'Protect', 'its name');
    eq(game.buffDesc(40), 'Defense is enhanced.', 'what it does');
    eq(game.buffName(999), '', 'none: empty');
    local tip = hud.statusTip({ id = 40 });
    eq(tip[1][1] .. ' | ' .. tip[2][1], 'Protect | Defense is enhanced.', 'the tip: its name, then what it does');
    eq(tip[2].wrap, true, 'the description wraps');
    eq(#hud.statusTip({ id = 40, mine = true, self = true }), 2, 'yours on you: no "Yours"');
    eq(hud.statusTip({ id = 40, mine = true })[3][1], 'Yours', 'yours on someone else');
    NAMES[40] = nil;
    eq(hud.statusTip({ id = 40 })[1][1], 'Defense is enhanced.', 'no name: what it does alone');
    NAMES[40] = 'Protect';

    -- your statuses split: buffs and debuffs, each in the game's order
    player.GetBuffs = function () return { [0] = 40, [1] = 4, [2] = 33, [3] = 255 }; end
    local good, bad = st.split();
    eq(#good .. ' ' .. #bad, '2 1', 'two buffs, one debuff');
    eq(good[1].id .. ' ' .. good[2].id .. ' ' .. bad[1].id, '40 33 4', 'in order');
    eq(st.isDebuff(2) and st.isDebuff(134) and not st.isDebuff(33), true, 'Sleep and Dia harm you; Haste does not');
    eq(hud.statusWinHeight(0), hud.STATUS_ROW, 'one row at least');
    eq(hud.statusWinHeight(11), hud.STATUS_ROW * 2 + hud.STATUS_ROW_GAP, 'a row for each ten');
    eq(wm.defs.buffs ~= nil and wm.defs.debuffs ~= nil and wm.defs.exp ~= nil, true, 'Buffs, Debuffs and the EXP bar are HUD elements');
    local listed = {};
    for _, def in ipairs(require('modules.ui.hudlayout').elements()) do listed[def.id] = true; end
    eq(listed.buffs and listed.debuffs and listed.exp, true, 'in HUD Layout');

    -- drawn: the buffs in one window, the debuff in the other, none over the bars
    local texts = {};
    imgui.GetWindowDrawList = function ()
        return setmetatable({ AddText = function (_, _, _, t) texts[#texts + 1] = t; end },
            { __index = function () return function () end; end });
    end
    local function seen()
        local n = {};
        for _, t in ipairs(texts) do n[t] = (n[t] or 0) + 1; end
        texts = {};
        return n;
    end
    player.GetSubJob = function () return 3; end
    player.GetSubJobLevel = function () return 37; end
    wm.close('party');
    for _, id in ipairs({ 'buffs', 'debuffs', 'parameters', 'exp' }) do wm.open(id); end
    frames(1);
    noErrors();
    local n = seen();
    eq((n['Pr'] or 0) > 0 and (n['Ha'] or 0) > 0 and (n['Pa'] or 0) > 0, true, 'each status drawn (a lettered tile: no picture)');
    eq(n['/WHM37'] == nil and (n['/WHM'] or 0) > 0 and (n['37'] or 0) > 0, true, 'your support job: on the EXP line, not over the bars');
    eq((n['HP'] or 0) > 0 and (n['MP'] or 0) > 0 and (n['TP'] or 0) > 0, true, 'the bars\' names');
    eq((n['80'] or 0) > 0 and (n['30'] or 0) > 0 and (n['1200'] or 0) > 0, true, 'HP, MP and TP');
    eq((n['100/1,000'] or 0) > 0 and (n['EXP'] or 0) > 0 and (n['Lv'] or 0) > 0, true, 'the EXP bar');
    wm.close('debuffs');
    frames(1);
    n = seen();
    eq(n['Pa'], nil, 'the debuff is in the Debuffs window');
    eq((n['Pr'] or 0) > 0, true, 'the buffs still shown');
    wm.close('buffs');
    frames(1);
    n = seen();
    eq(n['Pr'], nil, 'the buffs are in the Buffs window, not on the bars');
    -- the tip by an icon
    wm.open('buffs');
    frames(1);
    local at = wm.hudInfo.buffs;
    local tipped;
    W.tip = function (lines) tipped = lines; end
    mouse.x, mouse.y = at.x + 4, at.y + 4;
    frames(1);
    mouse.x, mouse.y = 0, 0;
    eq(tipped and tipped[1][1], 'Protect', 'hovering the first buff: its name');

    -- EXP: thousands marked; Limit Mode: limit points to the next merit point
    eq(hud.commas(111404) .. ' ' .. hud.commas(999) .. ' ' .. hud.commas(1000000), '111,404 999 1,000,000', 'commas');
    local e = hud.expInfo();
    eq(('%s %s %d/%d'):format(e.job, e.label, e.cur, e.need), 'WHM EXP 100/1000', 'EXP');
    player.GetIsLimitModeEnabled = function () return true; end
    player.GetLimitPoints = function () return 2345; end
    player.GetMeritPoints = function () return 3; end
    player.GetMeritPointsMax = function () return 30; end
    e = hud.expInfo();
    eq(('%s %d/%d %s'):format(e.label, e.cur, e.need, e.extra), 'LP 2345/10000 Merits 3/30', 'limit points');
    frames(1);
    n = seen();
    eq((n['2,345/10,000'] or 0) > 0 and (n['LP'] or 0) > 0 and (n['Merits 3/30'] or 0) > 0, true, 'drawn');
    eq((n['/WHM'] or 0) > 0 and (n['37'] or 0) > 0, true, 'limit points: the support job still after the main');
    -- the support job on the EXP line: after the main job; none: nothing; restricted: dimmed
    local function line(k, w)
        local out = {};
        for _, p in ipairs((hud.expParts(k, w, 1))) do out[#out + 1] = p.text; end
        return table.concat(out, ' ');
    end
    local k = { job = 'SMN', level = 75, label = 'EXP', cur = 36799, need = 44000,
        sub = hud.subJob({ sub = 3, subLevel = 37 }, {}) };
    eq(line(k), 'SMN Lv 75 /WHM 37 EXP 36,799/44,000', 'after the main job');
    eq(hud.subJob({ sub = 0, subLevel = 0 }, {}), nil, 'none');
    k.sub = nil;
    eq(line(k), 'SMN Lv 75 EXP 36,799/44,000', 'none: nothing');
    eq(hud.subJob({ sub = 3, subLevel = 37 }, {}).dim, false, 'not restricted');
    eq(hud.subJob({ sub = 3, subLevel = 37 }, { 40, hud.SJ_RESTRICTION }).dim, true, 'SJ Restriction: dimmed');
    eq(hud.subJob({ sub = 3, subLevel = 0 }, {}).dim, true, 'no level: dimmed');
    -- under SJ Restriction: the job set, level 0 -> shown dimmed with its level as last seen, not hidden; the
    -- game reading no job at all -> the one last seen on this main job
    hud.forgetSub();
    local sj = { hud.SJ_RESTRICTION };
    local wl = function () return 0; end
    local r = hud.subJob({ job = 15, level = 75, sub = 3, subLevel = 0 }, sj, wl);
    eq(r and ('%s %d %s'):format(r.job, r.level, tostring(r.dim)), 'WHM 0 true', 'level 0, never seen: dimmed, no level');
    k = { job = 'SMN', level = 75, label = 'EXP', cur = 36799, need = 44000, sub = r };
    eq(line(k), 'SMN Lv 75 /WHM EXP 36,799/44,000', 'no level known: "/WHM" alone');
    r = hud.subJob({ job = 15, level = 75, sub = 3, subLevel = 0 }, sj, function (j) return j == 3 and 60 or 0; end);
    eq(r.level, 37, "level 0: the job's own level, as far as half the main's");
    hud.subJob({ job = 15, level = 75, sub = 3, subLevel = 37 }, {}, wl);   -- seen working
    r = hud.subJob({ job = 15, level = 75, sub = 3, subLevel = 0 }, sj, wl);
    eq(('%s %d %s'):format(r.job, r.level, tostring(r.dim)), 'WHM 37 true', 'level 0 under restriction: dimmed, its level as last seen');
    r = hud.subJob({ job = 15, level = 75, sub = 0, subLevel = 0 }, sj, wl);
    eq(r and ('%s %d %s'):format(r.job, r.level, tostring(r.dim)), 'WHM 37 true', 'read as none under restriction: the last seen, dimmed');
    k.sub = r;
    eq(line(k), 'SMN Lv 75 /WHM 37 EXP 36,799/44,000', 'on the line');
    eq(hud.subJob({ job = 15, level = 75, sub = 0, subLevel = 0 }, {}, wl), nil, 'none, not restricted: nothing');
    eq(hud.subJob({ job = 1, level = 75, sub = 0, subLevel = 0 }, sj, wl), nil, 'another main job, none seen: nothing');
    r = hud.subJob({ job = 15, level = 75, sub = 3, subLevel = 37 }, {}, wl);
    eq(r.dim, false, 'lifted: as it was');
    hud.forgetSub();
    k.sub = hud.subJob({ sub = 3, subLevel = 37 }, { hud.SJ_RESTRICTION });
    local parts = hud.expParts(k);
    eq(parts[4].text == '/WHM' and parts[4].col[4] < 1 and parts[1].col[4] == 1, true, 'restricted: drawn dim');
    -- narrow: the merits go first, then the labels; the jobs and numbers stay
    k = { job = 'SMN', level = 75, label = 'LP', cur = 2345, need = 10000, extra = 'Merits 3/30',
        sub = hud.subJob({ sub = 3, subLevel = 37 }, {}) };
    local _, full = hud.expParts(k);
    eq(line(k, full), 'SMN Lv 75 /WHM 37 LP 2,345/10,000 Merits 3/30', 'room for all');
    eq(line(k, full - 1), 'SMN Lv 75 /WHM 37 LP 2,345/10,000', 'a little narrow: no merits');
    eq(line(k, 10), 'SMN 75 /WHM 37 2,345/10,000', 'very narrow: jobs and numbers only');
    -- the part still to earn: a dark, muted blue on every theme (the HUD keeps Dark's colours), apart from
    -- every fill (EXP, limit points, capped)
    local themes = require('modules.ui.themes');
    local function lum(c) return 0.2126 * c[1] + 0.7152 * c[2] + 0.0722 * c[3]; end
    for _, b in ipairs(themes.BUILTIN) do
        local _, hudPal = themes.palettes(require('modules.ui.theme').DARK, b, nil);
        local t = hudPal.expTrack;
        eq(t ~= nil and t[3] > t[1] + 0.1 and t[3] > t[2] + 0.05 and t[3] < 0.5, true, b.name .. ': a dark blue track');
        for _, f in ipairs({ hud.EXP_LO, hud.LIMIT_LO, hud.CAP_LO }) do
            eq(lum(f) - lum(t) > 0.2, true, b.name .. ': the fill stands out from the track');
        end
    end
    eq(hud.expTrack()[3] > hud.expTrack()[1], true, 'drawn blue');
    -- at the server's level cap with limit points off: a full bar, EXP -/-
    eq(hud.levelCap(), 99, "no server settings beside Ashita: 99");
    local realCap = hud.levelCap;
    hud.levelCap = function () return 10; end   -- you are level 10
    eq(hud.expInfo().label, 'LP', 'at the cap, limit points on: still limit points');
    player.GetIsLimitModeEnabled = function () return false; end
    e = hud.expInfo();
    eq(e.capped and e.frac == 1 and e.label == 'EXP', true, 'at the cap: full');
    frames(1);
    n = seen();
    eq((n['-/-'] or 0) > 0 and n['100/1,000'] == nil, true, 'EXP -/-');
    hud.levelCap = function () return 11; end
    eq(hud.expInfo().capped, nil, 'under the cap: EXP as it is');
    hud.levelCap = realCap;
    -- the game's numbers decide, as in the Character window: 75 with 44,000 to go is not capped (MAX_LEVEL 75
    -- shuts only the limit break quests); no EXP to a next level is
    local keepLv = { player.GetMainJobLevel, player.GetExpCurrent, player.GetExpNeeded };
    player.GetMainJobLevel = function () return 75; end
    player.GetExpCurrent = function () return 36799; end
    player.GetExpNeeded = function () return 44000; end
    e = hud.expInfo();
    eq(('%d %s %d/%d %s'):format(e.level, e.label, e.cur, e.need, tostring(e.capped)), '75 EXP 36799/44000 nil', 'level 75, 44,000 to go');
    player.GetExpNeeded = function () return 0; end
    e = hud.expInfo();
    eq(e.capped and e.frac == 1 and e.label == 'EXP', true, 'none to a next level: capped');
    player.GetMainJobLevel, player.GetExpCurrent, player.GetExpNeeded = keepLv[1], keepLv[2], keepLv[3];
    -- the cap: a profile's where the server's files aren't read; never XI: Forever Offline's MAX_LEVEL
    local realSP = package.loaded['lib.serverprofile'];
    local files = true;
    package.loaded['lib.serverprofile'] = { active = function () return { serverFiles = files }; end,
        rule = function () return 75; end };
    eq(hud.levelCap(), 99, 'our server: its MAX_LEVEL is not the cap');
    files = false;
    eq(hud.levelCap(), 75, "another server's profile: its cap");
    package.loaded['lib.serverprofile'] = realSP;
    noErrors();
    end);
    W.tip, imgui.GetWindowDrawList = realTip, realDL;
    resource.GetString, resource.GetStatusIconById, player.GetBuffs = nil, realIcon, realBuffs;
    for k, v in pairs(keep) do player[k] = v; end
    for _, k in ipairs({ 'GetSubJob', 'GetSubJobLevel', 'GetIsLimitModeEnabled', 'GetLimitPoints', 'GetMeritPoints', 'GetMeritPointsMax' }) do
        if keep[k] == nil then player[k] = nil; end
    end
    for id, open in pairs(was) do if open then wm.open(id); else wm.close(id); end end
    if not ok then error(err, 0); end
end);

test('lower right: inventory grid, main menu and gil, as XIV\'s; in HUD Layout (the grid with the menu); hidden in classic mode', function ()
    local wm = ui.wm;
    local mm = require('modules.ui.windows.mainmenu');
    local hl = require('modules.ui.hudlayout');
    local realClicked, realHovered = imgui.IsItemClicked, imgui.IsItemHovered;
    local realTip, tipSeen = W.tip, nil;
    W.tip = function (l, o) tipSeen = l; return realTip(l, o); end
    local was = {};
    for _, id in ipairs({ 'invgrid', 'menuicons', 'gil', 'journal', 'menubar' }) do
        was[id] = wm.isOpen(id);
        local st = wm.state(id);
        was[id .. '_xy'] = { rawget(st, 'x'), rawget(st, 'y'), rawget(st, 'size') };
    end
    local keepBags, keepEnabled = rawget(S, 'invgrid_bags'), S.enabled;
    local clickId, hoverId;
    local ok, err = pcall(function ()
    -- three HUD elements, in HUD Layout's list by their names
    local names = {};
    for _, def in ipairs(hl.elements()) do names[def.id] = hl.name(def); end
    eq(names.invgrid, nil, 'the grid: not placed on its own'); eq(names.menuicons, 'Main Menu'); eq(names.gil, 'Gil');
    eq(wm.defs.invgrid.label, 'Inventory Grid');
    eq(wm.defs.menubar.startClosed, true, 'the old menu bar starts hidden');

    -- their homes: XIV's default layout, right edges together, the grid over the menu over gil
    for _, id in ipairs({ 'invgrid', 'menuicons', 'gil' }) do
        local st = wm.state(id);
        st.x, st.y, st.size = nil, nil, nil;
    end
    local keepBase = wm.baseS;
    local function box(id, sw, sh)
        wm.baseS = wm.base(sh / 1080);   -- (the grid sizes by the menu's, at this screen's base)
        local s = wm.baseS * (S.scale or 1);
        local x, y = wm.hudHome(wm.defs[id], s, sw, sh);
        local w, h = wm.hudBox(wm.defs[id], s);
        return x, y, w, h;
    end
    for _, sc in ipairs({ { 1920, 1080 }, { 2560, 1440 }, { 3840, 2160 } }) do
        local sw, sh = sc[1], sc[2];
        local gx, gy, gw, gh = box('invgrid', sw, sh);
        local mx, my, mw, mh = box('menuicons', sw, sh);
        local cx, cy, cw, ch = box('gil', sw, sh);
        for _, b in ipairs({ { gx + gw, 'grid' }, { mx + mw, 'menu' }, { cx + cw, 'gil' } }) do
            eq(math.abs(b[1] - 0.975 * sw) <= 1, true, sw .. ': ' .. b[2] .. ' by the right edge');
        end
        eq(math.abs(gy + gh - 0.876 * sh) <= 1 and math.abs(my + mh - 0.924 * sh) <= 1 and math.abs(cy + ch - 0.978 * sh) <= 1,
            true, sw .. ': bottoms as XIV\'s');
        eq(gy + gh <= my and my + mh <= cy and cy + ch <= sh, true, sw .. ': grid, then menu, then gil, not overlapping');
    end
    wm.baseS = keepBase;

    -- drawn while open; nothing when XIHQ is off (classic mode)
    for _, id in ipairs({ 'invgrid', 'menuicons', 'gil' }) do wm.open(id); end
    _G.lastIds = {};
    frames(2);
    noErrors();
    for _, id in ipairs({ '##invgrid', '##gil', '##mmcharacter', '##mmsystem' }) do eq(_G.lastIds[id], true, 'drawn: ' .. id); end
    S.enabled = false;
    _G.lastIds = {};
    frames(1);
    eq(_G.lastIds['##mmcharacter'] or _G.lastIds['##invgrid'] or _G.lastIds['##gil'], nil, 'classic mode: none drawn');
    S.enabled = keepEnabled;

    -- the main menu: XIV's seven buttons, each a list of windows and commands, binds shown as they are now
    local ids = {};
    for _, b in ipairs(mm.BUTTONS) do
        ids[#ids + 1] = b.id;
        eq(#b.entries > 0, true, 'entries: ' .. b.id);
        for _, e in ipairs(b.entries) do eq(type(e.act), 'function', 'acts: ' .. b.id .. ' ' .. e.label); end
        eq(b.cat ~= nil and require('modules.ui.windows.hud').GLYPH[b.glyph] ~= nil, true, 'a picture: ' .. b.id);
    end
    eq(table.concat(ids, ' '), 'character duty logs travel party social system', "XIV's order");
    local function by(id) for _, b in ipairs(mm.BUTTONS) do if b.id == id then return b; end end end
    local function labels(b) local t = {}; for _, it in ipairs(mm.items(b)) do t[#t + 1] = it[1]; end return table.concat(t, ', '); end
    eq(labels(by('character')), 'Actions & Traits [P], Character [C], Skills, Merits, Armoury Chest, Inventory [I], Gear Set, Currency',
        'Character: binds in brackets');
    eq(labels(by('duty')), 'Journal [J], Trust', 'Duty: Key Items and Missions are tabs in the Journal');
    eq(labels(by('logs')), 'Reputation, Conquest, Synthesis [N]');
    eq(labels(by('travel')), 'Map [M]');
    eq(labels(by('party')), 'Party Members', 'Party: no Party List (closing it brought the game\'s back)');
    eq(require('modules.keys.init').byId.win_party, nil, 'nor a key for it');
    eq(labels(by('social')), 'Player Search, Blacklist, Friend List, Linkshells, Bazaar, Auction House',
        'Social: no Trade (a trade shows its window by itself)');
    local sysLabels = {};
    for _, it in ipairs(require('modules.ui.windows.system').items()) do sysLabels[#sysLabels + 1] = it[1]; end
    eq(labels(by('system')), table.concat(sysLabels, ', '), 'System: what the System menu has');
    -- an entry at a page: the window opens there
    local charWin = require('modules.ui.windows.character');
    local keepPage = charWin.page;
    wm.close('character');
    by('logs').entries[1].act();
    eq(wm.isOpen('character') and charWin.page, 6, 'Reputation: Character at its Reputation page');
    charWin.page = keepPage;
    wm.close('character');
    -- Gear Set: docked to Character, so Character opens with it
    wm.close('gearsets');
    by('character').entries[7].act();
    eq(wm.isOpen('character') and wm.isOpen('gearsets'), true, 'Gear Set: with Character');
    by('character').entries[7].act();
    eq(wm.isOpen('gearsets'), false, 'Gear Set again: closed');
    wm.close('character');
    -- a rebound key shows at once
    local hudMod = require('modules.ui.windows.hud');
    local realKeys = hudMod.keys;
    hudMod.keys = { keyFor = function (id) return id == 'win_inventory' and 0x18 or realKeys.keyFor(id); end };
    eq(mm.entryLabel(by('character').entries[6]), 'Inventory [O]', 'rebound');
    hudMod.keys = realKeys;

    imgui.IsItemHovered = function () return hoverId ~= nil and _G.lastButton == hoverId; end
    imgui.IsItemClicked = function (b) return b == 0 and clickId ~= nil and _G.lastButton == clickId; end
    -- hover: the button's name over it, and the pointing hand asked for
    local cursor = require('modules.ui.cursor');
    hoverId, tipSeen, cursor.asked = '##mmduty', nil, nil;
    frames(1);
    hoverId = nil;
    eq(mm.hovered, 'duty', 'hovered');
    eq(mm.label(by('duty'), 100, 900, 1), 'Duty', 'its name over it');
    eq(tipSeen, nil, 'no tooltip box');
    eq(cursor.asked ~= nil and cursor.asked.kind, 'link', 'the pointing hand');
    frames(2);
    eq(cursor.asked, nil, 'not hovered: Windows\' cursor again');
    -- one entry (Travel: the Map): a click opens it at once
    wm.close('areamap');
    clickId = '##mmtravel';
    frames(1);
    clickId = nil;
    eq(wm.isOpen('areamap'), true, 'Travel opens the Map');
    eq(W.menu, nil, 'no list for one entry');
    wm.close('areamap');
    -- more: a click opens the list above the button; the same button closes it; an entry opens its window
    clickId = '##mmcharacter';
    frames(1);
    clickId = nil;
    eq(W.menu ~= nil and W.menu.mainMenu, 'character', 'the Character list');
    eq(W.menu.title, 'Character');
    clickId = '##mmcharacter';
    frames(1);
    clickId = nil;
    eq(W.menu, nil, 'clicked again: closed');
    eq(mm.press(by('character'), 500, 900, 6), 'list');
    frames(1);
    local at = W.menu and W.menu.drawnAt;
    eq(at ~= nil and at[1] == 500 and at[2] + at[4] == 894, true, 'drawn above the button, from its left edge');
    hoverId, cursor.asked = '##mi2', nil;
    frames(1);
    hoverId = nil;
    eq(cursor.asked ~= nil and cursor.asked.kind, 'link', 'a row: the pointing hand');
    wm.close('inventory');
    clickId = '##mi6';
    frames(1);
    clickId = nil;
    eq(W.menu, nil, 'an entry closes the list');
    eq(wm.isOpen('inventory'), true, 'and opens its window');
    wm.close('inventory');
    mm.press(by('social'), 500, 900, 6);
    eq(wm.escape(), true, 'Esc');
    eq(W.menu, nil, 'Esc closes the list');
    noErrors();
    eq(mm.drawButton(any, mm.BUTTONS[1], 0, 0, 30, false, false, 1), 'drawn', 'not imported: drawn in red and gold');
    -- imported: XIV's main command icon, else (an older import) the main menu's category icon, else drawn
    local theme = require('modules.ui.theme');
    local realRaw, asked = theme.raw, {};
    local have = { Icons = true, ActionMenu = true };
    theme.raw = function (ref, i)
        asked[#asked + 1] = ref[1] .. ':' .. ref[2] .. ':' .. i;
        if have[ref[1]] then return { ptr = 1 }, 0, 0, 1, 1, 32, 32; end
    end
    eq(mm.face(any, by('travel'), 0, 0, 10, 1), 'icon'); eq(table.concat(asked, ' '), 'Icons:7:1', "Travel: the Map's icon");
    have.Icons, asked = nil, {};
    eq(mm.face(any, by('travel'), 0, 0, 10, 1), 'icon');
    eq(table.concat(asked, ' '), 'Icons:7:1 ActionMenu:18:4', 'not imported: the category icon');
    have.ActionMenu = nil;
    eq(mm.face(any, by('travel'), 0, 0, 10, 1), 'drawn', 'neither: drawn');
    theme.raw = realRaw;

    -- the grid: the inventory's slots (2 of 30 used here), its count on hover; other bags on request
    mm.forget();
    S.invgrid_bags = nil;
    local bags = mm.gridBags();
    eq(#bags, 1, 'inventory only, by default');
    eq(bags[1].bag, 0); eq(bags[1].blocks, 1);
    eq(bags[1].slots[1] and bags[1].slots[2] and not bags[1].slots[3], true, 'the slots in use');
    eq(mm.bagLine(bags[1]), 'Inventory 2/30');
    hoverId, tipSeen = '##invgrid', nil;
    frames(1);
    eq(W.tipText(tipSeen):find('Inventory 2/30', 1, true) ~= nil, true, 'hover: ' .. W.tipText(tipSeen));
    hoverId = nil;
    mm.setBag(5, true);
    eq(mm.showsBag(5), true, 'Satchel switched on');
    eq(#mm.gridBags(), 1, 'a bag not unlocked (0 slots) shows nothing');
    mm.setBag(0, false);
    eq(#mm.gridBags(), 0, 'inventory switched off');
    eq(mm.gridWidth(), mm.COLS * mm.DOT, 'still a block wide, to find in HUD Layout');
    local menu = mm.bagMenu();
    eq(menu[1][1], 'Show Inventory', 'right-click: which bags');
    menu[1][2]();
    eq(mm.showsBag(0), true, 'back on');
    W.closeMenu();
    frames(1);
    noErrors();

    -- gil: thousands separators; drawn as text and a coin without XIV's digits
    eq(mm.commas(56733198), '56,733,198'); eq(mm.commas(0), '0'); eq(mm.commas(999), '999');
    eq(mm.commas(1000), '1,000'); eq(mm.commas(999999999), '999,999,999');
    eq(mm.numberWidth('1,000', 1), (10 * 4 + 4.5) * mm.DIGIT, 'digits and a comma');
    eq(mm.drawCoin(any, 10, 10, 14), 'drawn', 'a drawn coin');
    clickId = '##gil';
    wm.close('currency');
    frames(1);
    clickId = nil;
    eq(wm.isOpen('currency'), true, 'a click on gil opens Currency');
    wm.close('currency');

    -- the first time with the Main Menu, the old Menu Bar is hidden once; never again after
    local t = { windows = { menubar = { open = true } } };
    eq(mm.init(t), true); eq(t.windows.menubar.open, false, 'hidden');
    t = { windows = { menubar = { open = true }, menuicons = { open = true } } };
    eq(mm.init(t), false); eq(t.windows.menubar.open, true, 'left as it was');
    end);
    imgui.IsItemClicked, imgui.IsItemHovered, W.tip = realClicked, realHovered, realTip;
    S.invgrid_bags, S.enabled = keepBags, keepEnabled;
    for _, id in ipairs({ 'invgrid', 'menuicons', 'gil', 'journal', 'menubar' }) do
        local st = wm.state(id);
        st.x, st.y, st.size = was[id .. '_xy'][1], was[id .. '_xy'][2], was[id .. '_xy'][3];
        if was[id] then wm.open(id); else wm.close(id); end
    end
    mm.forget();
    if not ok then error(err, 0); end
end);

-- ---------------------------------------------------------------- Actions' categories; your own icons
do
    local actcats = require('modules.ui.actcats');
    local icons = require('modules.ui.icons');
    local iconpick = require('modules.ui.windows.iconpick');
    local wm = ui.wm;

    -- the client's lists for these tests: spells of two skills, abilities of four jobs, weapon skills of two weapons
    local SPELLS = {
        [1] = { Name = { 'Cure' }, Description = { 'Restores HP.' }, Type = 1, Skill = 33, LevelRequired = { [4] = 1, [6] = 3 }, ManaCost = 8, Targets = 0x1F, Element = 6 },
        [144] = { Name = { 'Fire' }, Description = { 'Fire damage.' }, Type = 2, Skill = 36, LevelRequired = { [5] = 1 }, ManaCost = 7, Targets = 0x20, Element = 0 },
        [300] = { Name = { 'Unused' }, Type = 2, Skill = 36, LevelRequired = {} },   -- no job learns it
    };
    local ABILITIES = {
        [0x210] = { Id = 0x10, Name = { 'Provoke' }, Type = 1, Targets = 0x20 },
        [0x220] = { Id = 0x20, Name = { 'Benediction' }, Type = 1, Targets = 0x01 },
        [0x230] = { Id = 0x30, Name = { 'Fire Shot' }, Type = 9, Targets = 0x20 },   -- Quick Draw: Corsair's
        [0x240] = { Id = 0x40, Name = { 'Searing Light' }, Type = 6, Targets = 0x01 },
        [0x250] = { Id = 0x50, Name = { 'Resist Sleep' }, Type = 4 },
        [32] = { Id = 32, Name = { 'Fast Blade' }, Type = 3, Targets = 0x20 },
        [16] = { Id = 16, Name = { 'Wasp Sting' }, Type = 3, Targets = 0x20 },
        [230] = { Id = 230, Name = { 'Requiescat' }, Type = 3, Targets = 0x20 },
    };
    local function withLists(fn)
        local realS, realA = resource.GetSpellById, resource.GetAbilityById;
        resource.GetSpellById = function (_, id) return SPELLS[id]; end
        resource.GetAbilityById = function (_, id) return ABILITIES[id]; end
        -- the server's jobs for these made-up ids (lib/abilityjobs has the real ones)
        local realJobs = actcats.serverJobs;
        actcats.serverJobs = { [0x210] = 1, [0x220] = 3 };
        actcats.forget();
        local ok, err = pcall(fn);
        resource.GetSpellById, resource.GetAbilityById = realS, realA;
        actcats.serverJobs = realJobs;
        actcats.forget();
        if not ok then error(err, 0); end
    end
    local function ids(list) local t = {}; for _, c in ipairs(list) do t[#t + 1] = c.id; end return table.concat(t, ','); end
    local function names(list) local t = {}; for _, a in ipairs(list) do t[#t + 1] = a.name .. (a.inactive and '*' or ''); end return table.concat(t, ','); end

    test('Actions: Magic by skill, Weapon Skills by weapon, Job Abilities by job; Show inactive adds the rest, greyed', function ()
        withLists(function ()
            local me = { job = 3, level = 10, sub = 0, subLevel = 0 };   -- a WHM
            local K = { spells = { { kind = 'ma', id = 1, name = 'Cure', type = 1, job = 3, level = 1 } },
                abilities = { { kind = 'ja', id = 0x20, name = 'Benediction' } },
                ws = { { kind = 'ws', id = 32, name = 'Fast Blade' } }, mounts = {} };
            local tree = actcats.tree(K, me, false);
            eq(ids(tree), 'magic,ws,ja,general,macros', 'only what applies');
            eq(ids(actcats.find(tree, 'magic').kids), 'ma:33', 'Healing Magic alone');
            eq(actcats.find(tree, 'ma:33').label, 'Healing Magic');
            eq(ids(actcats.find(tree, 'ws').kids), 'ws:2', 'the weapon in hand: Sword');
            eq(ids(actcats.find(tree, 'ja').kids), 'ja:3', 'the main job: White Mage');
            eq(actcats.find(tree, 'ja:3').label, 'White Mage');
            eq(names(actcats.find(tree, 'ja:3').list), 'Benediction');

            tree = actcats.tree(K, me, true);
            eq(ids(tree), 'magic,ws,ja,pet,traits,general,macros', 'every category');
            eq(ids(actcats.find(tree, 'magic').kids), 'ma:33,ma:36', 'Healing, then Elemental');
            eq(actcats.find(tree, 'ma:36').active, false, 'Elemental is not for a WHM');
            eq(names(actcats.find(tree, 'ma:36').list), 'Fire*', 'Fire greyed; a spell no job learns left out');
            eq(names(actcats.find(tree, 'ma:33').list), 'Cure', 'Cure is yours: not greyed, not twice');
            eq(ids(actcats.find(tree, 'ws').kids), 'ws:1,ws:2',
                'every weapon with weapon skills');
            eq(names(actcats.find(tree, 'ws:2').list), 'Fast Blade,Requiescat*', 'later weapon skills by name');
            eq(names(actcats.find(tree, 'ws:1').list), 'Wasp Sting*');
            eq(actcats.find(tree, 'ws:1').active, false);
            local ja = actcats.find(tree, 'ja').kids;
            eq(ja[1].id, 'ja:3', 'your main job first');
            eq(names(actcats.find(tree, 'ja:1').list), 'Provoke*', 'Warrior');
            eq(names(actcats.find(tree, 'ja:17').list), 'Fire Shot*', 'a shot: Corsair');
            eq(names(actcats.find(tree, 'pet:15').list), 'Searing Light*', 'a blood pact: Summoner');
            eq(names(actcats.find(tree, 'traits').list), 'Resist Sleep*', 'traits to read');

            -- a support job: its list is active too
            me.sub, me.subLevel = 1, 5;
            tree = actcats.tree(K, me, false);
            eq(actcats.find(tree, 'ja:1'), nil, 'nothing usable: not shown');
            tree = actcats.tree(K, me, true);
            eq(actcats.find(tree, 'ja').kids[2].id, 'ja:1', 'support job second');
            eq(actcats.find(tree, 'ja:1').active, true);
        end);
    end);

    test('Actions: picking an open category (click or pad A) closes it and shows it whole; again opens it; A on a list goes into it', function ()
        withLists(function ()
            local actions = require('modules.ui.windows.actions');
            local V = actions.view;
            local realClicked = imgui.IsItemClicked;
            local realNav = package.loaded['modules.pad.nav'];
            local clickId;
            local ok, err = pcall(function ()
                imgui.IsItemClicked = function (b) return b == 0 and clickId ~= nil and _G.lastButton == clickId; end
                V.closed, V.cat, V.cache, V.search[1] = {}, 'ma:33', nil, '';
                wm.open('actions');
                frames(1);
                eq(V.cat, 'ma:33', 'on Healing Magic, under Magic');
                clickId = '##catmagic'; frames(1); clickId = nil;
                eq(V.closed.magic, true, 'Magic closed though Healing Magic was shown');
                eq(V.cat, 'magic', 'its list\'s row is gone: Magic shown whole');
                _G.lastIds = {}; frames(1);
                eq(_G.lastIds['##catma:33'], nil, 'Healing Magic\'s row hidden');
                clickId = '##catmagic'; frames(1); clickId = nil;
                eq(V.closed.magic, nil, 'picked again: open');
                eq(V.cat, 'magic');
                V.cat = 'ws';
                clickId = '##catmagic'; frames(1); clickId = nil;
                eq(V.closed.magic, true, 'open, from another category: closed, and shown');
                eq(V.cat, 'magic');
                -- the pad: A on a category with lists stays on its row; A on a list goes into it
                local nav = { here = true, clickNow = true };
                package.loaded['modules.pad.nav'] = nav;
                clickId = '##catmagic'; frames(1); clickId = nil;
                eq(V.closed.magic, nil, 'pad A: open'); eq(nav.focusTo, nil, 'the pad stays on Magic');
                clickId = '##catmagic'; frames(1); clickId = nil;
                eq(V.closed.magic, true, 'pad A again: closed'); eq(nav.focusTo, nil);
                clickId = '##catmagic'; frames(1); clickId = nil;
                clickId = '##catma:33'; frames(1); clickId = nil;
                eq(V.cat, 'ma:33'); eq(nav.focusTo, '##ama1', 'pad A on Healing Magic: into its list, at Cure');
            end);
            imgui.IsItemClicked = realClicked;
            package.loaded['modules.pad.nav'] = realNav;
            wm.close('actions');
            V.closed, V.cat, V.cache = {}, 'ja', nil;
            if not ok then error(err, 0); end
        end);
    end);

    test('Actions: Show inactive is a setting, off by default; every category draws both ways, as tiles and as a list; inactive ones are not used', function ()
        withLists(function ()
            local actions = require('modules.ui.windows.actions');
            local V = actions.view;
            eq(V.showInactive(), false, 'off by default');
            wm.open('actions');
            for _, mode in ipairs({ 'grid', 'list' }) do
                for _, on in ipairs({ false, true }) do
                    S.actions_inactive = on or nil;
                    V.cache = nil;
                    V.mode = mode;
                    frames(1);
                    local tree = V.cache;
                    for _, c in ipairs(tree) do
                        for _, l in ipairs(c.kids or { c }) do
                            V.cat = l.id;
                            _G.lastIds = {};
                            frames(1);
                            noErrors();
                            eq(_G.lastIds['##cat' .. c.id], true, 'listed: ' .. c.id);
                            eq(V.mode, mode, 'still ' .. mode);
                        end
                        V.cat = c.id;
                        frames(1);
                        noErrors();
                    end
                end
            end
            V.mode = 'grid';
            -- greyed: no use from its menu, but an icon can be set
            local fire = { kind = 'ma', id = 144, name = 'Fire', inactive = true };
            V.actionMenu(fire);
            eq(W.menu.items[1][1], 'Set icon...', 'no Use for what you cannot use');
            V.actionMenu({ kind = 'ma', id = 1, name = 'Cure' });
            eq(W.menu.items[1][1], 'Use');
            eq(W.menu.items[2][1], 'Set icon...');
            W.closeMenu();
            -- a category gone with Show inactive off: back to its parent, or the first
            S.actions_inactive = nil;
            V.cat = 'ma:36';
            V.cache = nil;
            frames(1);
            noErrors();
            eq(V.cat, 'magic', 'back to Magic');
            wm.close('actions');
        end);
    end);

    test('Actions: a long list draws only the actions in sight, each still in its place; the guard tells of a window near 65,536 vertices', function ()
        withLists(function ()
            local actions = require('modules.ui.windows.actions');
            local guard = require('modules.ui.imguard');
            local V = actions.view;
            wm.open('actions');
            S.actions_inactive = true;
            V.cache, V.cat = nil, 'ja';
            -- what the list child draws, and its actions' places
            local inActs, drawn, places = false, 0, 0;
            local counting = setmetatable({}, { __index = function () return function () if inActs then drawn = drawn + 1; end end; end });
            local rDL, rBC, rEC, rIB, rVis = imgui.GetWindowDrawList, imgui.BeginChild, imgui.EndChild, imgui.InvisibleButton, imgui.IsItemVisible;
            local rGuardDL = guard.real.GetWindowDrawList;
            local ok, err = pcall(function ()
                imgui.GetWindowDrawList = function () return counting; end
                imgui.BeginChild = function (id, ...) if id == '##acts' then inActs = true; end return rBC(id, ...); end
                imgui.EndChild = function (...) inActs = false; return rEC(...); end
                imgui.InvisibleButton = function (id, ...)
                    if inActs and tostring(id):match('^##a%l') then places = places + 1; end
                    return rIB(id, ...);
                end
                local function run(vis, mode)
                    V.mode = mode;
                    imgui.IsItemVisible = function () return vis; end
                    drawn, places = 0, 0;
                    frames(1);
                    return drawn, places;
                end
                for _, mode in ipairs({ 'grid', 'list' }) do
                    local d1, p1 = run(true, mode);
                    local d0, p0 = run(false, mode);
                    eq(p1 >= 3, true, mode .. ': several actions (' .. p1 .. ')');
                    eq(p0, p1, mode .. ': out of sight, each still takes its place (the list scrolls as far)');
                    eq(d1 - d0 >= p1 * 4, true, ('%s: in sight each draws (%d), out of sight none (%d)'):format(mode, d1, d0));
                end
                noErrors();
                -- a window's draw list near the limit: told, by its name
                local n0 = #guard.problems;
                guard.real.GetWindowDrawList = function () return { _VtxCurrentIdx = 70000 }; end
                frames(1);
                guard.real.GetWindowDrawList = rGuardDL;
                eq(#guard.problems > n0, true, 'told');
                eq((guard.problems[n0 + 1] or ''):find('vertices', 1, true) ~= nil, true, tostring(guard.problems[n0 + 1]));
                for i = #guard.problems, n0 + 1, -1 do table.remove(guard.problems, i); end
                guard.real.GetWindowDrawList = function () return { _VtxCurrentIdx = 1200 }; end
                frames(1);
                eq(#guard.problems, n0, 'a short list: nothing to tell');
            end);
            imgui.GetWindowDrawList, imgui.BeginChild, imgui.EndChild, imgui.InvisibleButton, imgui.IsItemVisible = rDL, rBC, rEC, rIB, rVis;
            guard.real.GetWindowDrawList = rGuardDL;
            V.mode, S.actions_inactive, V.cache = 'grid', nil, nil;
            wm.close('actions');
            if not ok then error(err, 0); end
        end);
    end);

    -- files for the icon tests: { ['Magic/cure.png'] = 'bytes' }, folders made, copies done
    local function fakeFiles(files)
        local fs = { files = files, made = {}, copied = {} };
        local root = icons.root();
        local function rel(p) p = p:gsub('\\', '/'); local r = root:gsub('\\', '/'); return p:sub(1, #r) == r and p:sub(#r + 1) or nil; end
        fs.read = function (p) local r = rel(p); return r and files[r] or nil; end
        fs.kind = function (p) local r = rel(p); return r and files[r] and 'file' or nil; end
        fs.mkdir = function (p) fs.made[#fs.made + 1] = rel(p) or p; return true; end
        fs.copy = function (from, to) local r = rel(to); if not r or files[r] then return false; end files[r] = 'copy of ' .. from; fs.copied[#fs.copied + 1] = r; return true; end
        fs.list = function (p)
            local r = (rel(p) or ''):gsub('/$', '');
            local out = { dirs = {}, files = {} };
            local seen = {};
            for f in pairs(files) do
                local inside = r == '' and f or (f:sub(1, #r + 1) == r .. '/' and f:sub(#r + 2) or nil);
                if inside then
                    local first, more = inside:match('^([^/]+)(/?)');
                    if more == '/' then if not seen[first] then seen[first] = true; out.dirs[#out.dirs + 1] = first; end
                    else out.files[#out.files + 1] = first; end
                end
            end
            return out;
        end
        return fs;
    end
    local function withFiles(files, fn)
        local realFs, realMem = icons.fs, require('modules.ui.gfx').fromMemory;
        local fs = fakeFiles(files);
        icons.fs = fs;
        require('modules.ui.gfx').fromMemory = function (data) return data:find('^not') == nil and { ptr = 7, data = data } or nil; end
        icons.forget();
        local ok, err = pcall(fn, fs);
        icons.fs = realFs;
        require('modules.ui.gfx').fromMemory = realMem;
        icons.forget();
        if not ok then error(err, 0); end
    end

    test('icons: set per action and per macro by path under the icons folder; reset; never outside it', function ()
        eq(icons.root(), 'C:\\fake\\config\\addons\\xihq\\icons\\');
        local cure = { kind = 'ma', id = 1, name = 'Cure' };
        eq(icons.set(cure, 'Magic\\White\\cure.png'), true);
        eq(rawget(S.action_icons, 'ma:1'), 'Magic/White/cure.png', 'kept by relative path, with /');
        eq(icons.path(cure), 'Magic/White/cure.png');
        eq(icons.full('Magic/White/cure.png'), 'C:\\fake\\config\\addons\\xihq\\icons\\Magic\\White\\cure.png');
        eq(icons.set(cure, '../secret.png'), false, 'no way out of the folder');
        eq(icons.set(cure, 'C:/x.png'), false, 'nor to a drive');
        eq(icons.path(cure), 'Magic/White/cure.png', 'unchanged');
        eq(icons.canSet({ kind = 'item', id = 4112 }), false, 'items have their own');
        local id = game.newMacro(game.NO_FOLDER);
        local mac = { kind = 'macro', id = id, name = 'M' };
        eq(icons.set(mac, 'mine.jpg'), true);
        eq(game.macro(id).icon, 'mine.jpg', 'a macro keeps its own');
        eq(rawget(S.action_icons, 'macro:' .. id), nil);
        eq(icons.reset(mac), true);
        eq(icons.path(mac), nil);
        eq(icons.reset(cure), true);
        eq(icons.path(cure), nil);
        game.deleteMacro(id);
    end);

    test('icons: hotbars, Actions and macros draw your picture; a file gone or not a picture draws the glyph', function ()
        withFiles({ ['cure.png'] = 'png bytes', ['broken.png'] = 'not a picture' }, function ()
            local drawn;
            local dl = setmetatable({ AddImage = function (_, ptr) drawn = 'image ' .. tostring(ptr); end,
                AddCircleFilled = function () drawn = drawn or 'glyph'; end }, { __index = function () return function () end; end });
            local cure = { kind = 'ma', id = 1, name = 'Cure' };
            local function draw() drawn = nil; W.actionGlyph(dl, 0, 0, 40, 40, cure); return drawn; end
            eq(draw(), 'glyph', 'none set');
            icons.set(cure, 'cure.png');
            eq(draw(), 'image 7', 'the picture');
            icons.set(cure, 'gone.png');
            eq(draw(), 'glyph', 'missing file: the glyph');
            icons.set(cure, 'broken.png');
            eq(draw(), 'glyph', 'not a picture: the glyph');
            -- the hotbar slot, Actions and the macro list all go through the glyph
            icons.set(cure, 'cure.png');
            hotbar.put(1, 1, { kind = 'ma', id = 1, name = 'Cure' });
            wm.open('actions');
            frames(2);
            noErrors();
            wm.close('actions');
            icons.reset(cure);
            hotbar.put(1, 1, nil);
        end);
    end);

    test('icons: the picker lists folders and pictures; a click sets one; Import copies into the folder shown and sets the first', function ()
        withFiles({ ['Magic/cure.png'] = 'a', ['Magic/White/regen.png'] = 'b', ['readme.txt'] = 'c', ['top.jpg'] = 'd' }, function (fs)
            local cure = { kind = 'ma', id = 1, name = 'Cure' };
            local L = icons.list('');
            eq(table.concat(L.dirs, ','), 'Magic');
            eq(table.concat(L.files, ','), 'top.jpg', 'pictures only');
            L = icons.list('Magic');
            eq(table.concat(L.dirs, ','), 'White');
            eq(table.concat(L.files, ','), 'cure.png');
            -- the window: opened on an action, drawn, every folder walked
            local opened, answer;
            iconpick.dialog = function ()
                return { busy = function () return opened ~= nil and answer == nil; end,
                    open = function (opts, done) opened = opts; answer = done; return true; end };
            end
            eq(iconpick.pick(cure), true);
            eq(wm.isOpen('iconpick'), true);
            frames(2);
            noErrors();
            iconpick.rel = 'Magic';
            iconpick.refresh();
            frames(1);
            noErrors();
            -- Import image...: the box's answer, copied in and set
            iconpick.imported({ 'D:\\pics\\fire.png', 'D:\\pics\\cure.png', 'D:\\pics\\notes.txt' });
            eq(fs.copied[1], 'Magic/fire.png');
            eq(fs.copied[2], 'Magic/cure (2).png', 'a name already there gets (2)');
            eq(icons.path(cure), 'Magic/fire.png', 'the first is set');
            eq(iconpick.msg[1], 'Not copied: notes.txt');
            -- picked again: it opens in the folder of the icon it has
            iconpick.rel = '';
            iconpick.pick(cure);
            eq(iconpick.rel, 'Magic');
            frames(1);
            noErrors();
            icons.reset(cure);
            frames(1);
            noErrors();
            wm.close('iconpick');
            iconpick.dialog = function () return require('lib.opendialog'); end
        end);
        eq(icons.safeName('a<b>:c?.png'), 'a_b__c_.png');
    end);

    test('hotbar and macro editor: Set icon... and Reset icon from the right-click menu; the macro icon opens the picker', function ()
        withFiles({ ['x.png'] = 'x' }, function ()
            hotbar.put(1, 1, { kind = 'ws', id = 32, name = 'Fast Blade' });
            local realRight = W.slot;
            -- a right-click on the slot: W.slot reports it
            W.slot = function (id, size, icon, opts)
                local r = { realRight(id, size, icon, opts) };
                if id == '##hb1_1' then r[3] = true; end
                return unpack(r, 1, 5);
            end
            W.menu = nil;
            local ok, err = pcall(frames, 1);
            W.slot = realRight;
            if not ok then error(err, 0); end
            local labels = {};
            for _, it in ipairs(W.menu and W.menu.items or {}) do labels[#labels + 1] = it[1]; end
            eq(table.concat(labels, ','):find('Set icon...', 1, true) ~= nil, true, 'menu: ' .. table.concat(labels, ','));
            for _, it in ipairs(W.menu.items) do if it[1] == 'Set icon...' then it[2](); end end
            eq(iconpick.target and iconpick.target.kind, 'ws', 'the picker is for the slot');
            W.closeMenu();
            wm.close('iconpick');
            hotbar.put(1, 1, nil);
        end);
    end);

    test('wide files and the Open box thread (Windows): a folder listed, a file read and copied; a thread polled to its end', function ()
        local ffi = require('ffi');
        if ffi.os ~= 'Windows' then return; end
        local wfs = require('lib.wfs');
        local tmp = os.getenv('TEMP') .. '\\xihq_icons_test_' .. tostring(os.time());
        eq(wfs.mkdir(tmp .. '\\sub\\deeper'), true, 'folders made');
        local f = io.open(tmp .. '\\a.png', 'wb'); f:write('PNGDATA'); f:close();
        eq(wfs.read(tmp .. '\\a.png'), 'PNGDATA');
        eq(wfs.copy(tmp .. '\\a.png', tmp .. '\\sub\\caf\195\169.png'), true, 'a copy, to a name with an accent');
        eq(wfs.copy(tmp .. '\\a.png', tmp .. '\\sub\\caf\195\169.png'), false, 'never over one there');
        local L = wfs.list(tmp .. '\\sub');
        eq(L.dirs[1], 'deeper');
        eq(L.files[1], 'caf\195\169.png', 'names come back as UTF-8');
        eq(wfs.kind(tmp), 'dir');
        eq(wfs.kind(tmp .. '\\nothing'), nil);
        -- tidy up: the files and folders made
        pcall(ffi.cdef, 'int xihq_t_DeleteFileW(const uint16_t* p) __asm__("DeleteFileW"); int xihq_t_RemoveDirectoryW(const uint16_t* p) __asm__("RemoveDirectoryW");');
        os.remove(tmp .. '\\a.png');
        ffi.C.xihq_t_DeleteFileW((wfs.wide(tmp .. '\\sub\\caf\195\169.png')));
        for _, d in ipairs({ '\\sub\\deeper', '\\sub', '' }) do ffi.C.xihq_t_RemoveDirectoryW((wfs.wide(tmp .. d))); end
        eq(wfs.kind(tmp), nil, 'all gone');
        local od = require('lib.opendialog');
        eq(ffi.sizeof('xihq_od_OFN'), ffi.abi('64bit') and 152 or 88, "OPENFILENAMEW's size");
        -- the thread trick, with a call of the same shape that shows nothing: lstrlenW
        local realProc = od.PROC;
        od.PROC = { 'kernel32.dll', 'lstrlenW' };
        local got;
        eq(od.open({ title = 'x', filter = { { 'Pictures', '*.png' } } }, function (paths) got = paths; end), true);
        eq(od.busy(), true);
        local ok2, why = od.open({}, function () end);
        eq(ok2, false, 'one box at a time: ' .. tostring(why));
        local t0 = os.clock();
        while od.busy() and os.clock() - t0 < 5 do od.poll(); end
        od.PROC = realProc;
        eq(od.busy(), false, 'the thread ended and was polled');
        eq(type(got), 'table', 'done() was called');
        eq(#got, 0, 'no file named');
    end);

    test('the Open box answer: one full path, or a folder and the names picked in it', function ()
        local ffi = require('ffi');
        if ffi.os ~= 'Windows' then return; end
        local od = require('lib.opendialog');
        local function buf(s)
            local b = ffi.new('uint16_t[?]', #s + 2);
            for i = 1, #s do b[i - 1] = s:byte(i) == 124 and 0 or s:byte(i); end   -- '|' stands for a 0
            return b;
        end
        local one = od.parse(buf('C:\\pics\\a.png|'));
        eq(#one, 1); eq(one[1], 'C:\\pics\\a.png');
        local many = od.parse(buf('C:\\pics|a.png|b.jpg|'));
        eq(#many, 2); eq(many[1], 'C:\\pics\\a.png'); eq(many[2], 'C:\\pics\\b.jpg');
        eq(#od.parse(buf('|')), 0, 'nothing');
    end);
end

test("status timers: 0x063's by the game's clock, else the game's own; the same on your row and in Buffs", function ()
    local st = require('modules.ui.statuses');
    local hud = require('modules.ui.windows.hud');
    local B = st.VANA_BASE;
    local realGT, realClock, realSelf, realOn = st.gameTime, st.clock, st.self, st.on;
    local keep = {};
    for _, k in ipairs({ 'GetBuffs', 'GetStatusIcons', 'GetStatusTimers' }) do keep[k] = rawget(player, k); end
    local ok, err = pcall(function ()
    -- the game's clock far from the PC's: times still read against the game's
    local now = B + 50000000;
    st.gameTime = function () return now; end
    st.clock = function () return 100; end
    local function at(secs) return (now - B + secs) * 60; end
    eq(st.fmt(st.timerLeft(at(7300), now)), '2h', '2h');
    eq(st.fmt(st.timerLeft(at(3599), now)), '59m', '59m');
    eq(st.fmt(st.timerLeft(at(45), now)), '45s', '45s');
    eq(st.timerLeft(st.NEVER, now), nil, 'no end');
    eq(st.timerLeft(-1, now) == nil and st.timerLeft(0, now) == nil, true, 'none');
    eq(st.timerLeft(at(-30), now), nil, 'run out');
    -- 0x063 (type 9): Signet (253) for 2h, Reraise (113) with no end
    local function u16(v) return string.char(v % 256, math.floor(v / 256) % 256); end
    local function u32(v) return u16(v % 65536) .. u16(math.floor(v / 65536)); end
    local d = { string.char(0x63, 0x64, 0, 0, 9, 0, 0, 0) };
    local ids = { 253, 113 };
    for i = 1, 32 do d[#d + 1] = u16(ids[i] or 0); end
    local times = { at(7300), st.NEVER };
    for i = 1, 32 do d[#d + 1] = u32(times[i] or 0); end
    local pkt = table.concat(d);
    pkt = pkt .. string.rep('\0', 0xC8 - #pkt);
    st.packet_in({ id = 0x063, data = pkt });
    player.GetBuffs = function () return { [0] = 253, [1] = 113, [2] = 255 }; end
    local mine = st.mine();
    eq(st.fmt(mine[1].left) .. '|' .. st.fmt(mine[2].left), '2h|', "Signet 2h from 0x063; Reraise blank (no end)");
    eq(tostring(mine[1].noEnd) .. ' ' .. tostring(mine[2].noEnd), 'nil true', '0x063: never runs out, said so');
    local tip = hud.statusTip(mine[2]);
    eq(tip[#tip][1], 'No end', 'its tip says it has no end');
    eq(hud.statusTip(mine[1])[#hud.statusTip(mine[1])][1] ~= 'No end', true, 'a timed one: not said');
    -- loaded after the packet: none seen, so the game's own timers
    st.self = {};
    player.GetStatusIcons = function () return { [0] = 253, [1] = 113, [2] = -1 }; end
    player.GetStatusTimers = function () return { [0] = at(3000), [1] = st.NEVER, [2] = 0 }; end
    mine = st.mine();
    eq(st.fmt(mine[1].left) .. '|' .. st.fmt(mine[2].left), '50m|', "from the game's memory");
    eq(tostring(mine[1].noEnd) .. ' ' .. tostring(mine[2].noEnd), 'nil true', "the game's memory: never runs out, said so");
    -- a timer that can't be read (0) is not called endless
    player.GetStatusTimers = function () return { [0] = at(3000), [1] = 0, [2] = 0 }; end
    eq(st.mine()[2].noEnd, nil, 'unknown: not "no end"');
    player.GetStatusTimers = function () return { [0] = at(3000), [1] = st.NEVER, [2] = 0 }; end
    mine = st.mine();
    -- your party row and the Buffs window read the same
    local row = hud.memberStatuses({ slot = 0, serverId = st.myId() });
    local win = hud.myStatuses('buffs');
    eq(st.fmt(row[1].left) .. ' ' .. st.fmt(win[1].left), '50m 50m', 'the same time on your row and in Buffs');
    eq(table.concat(st.check(), '\n'):find('game clock found', 1, true) ~= nil, true, 'statuscheck says where times come from');
    end);
    st.gameTime, st.clock, st.self, st.on = realGT, realClock, realSelf, realOn;
    for _, k in ipairs({ 'GetBuffs', 'GetStatusIcons', 'GetStatusTimers' }) do player[k] = keep[k]; end
    if not ok then error(err, 0); end
end);

test("every registered window, opened on its own, draws with ImGui's checks held; the inventory's grid too, and an error inside it", function ()
    local guard = require('modules.ui.imguard');
    local was = {};
    for _, def in ipairs(ui.wm.list) do was[def.id] = ui.wm.isOpen(def.id); end
    -- the children each window begins (the guard's real BeginChild is the checks' one)
    local children = {};
    local realChild = guard.real.BeginChild;
    guard.real.BeginChild = function (id, ...) children[tostring(id)] = true; return realChild(id, ...); end
    local ok, err = pcall(function ()
        for _, def in ipairs(ui.wm.list) do
            if def.id ~= 'guardtest' and def.id ~= 'guardtest2' then
                children = {};
                ui.wm.open(def.id);
                frames(2);
                noErrors();
                eq(guard.mark(), 0, def.id .. ': nothing left open');
                if def.id == 'inventory' then
                    eq(children['##grid'], true, "the inventory's grid drawn");
                    -- an error inside the grid (a slot that throws): the frame still whole, nothing left open
                    local realSlot = W.slot;
                    W.slot = function () imgui.PushStyleColor(1, { 1, 1, 1, 1 }); error('a slot that throws'); end
                    local p0 = #guard.problems;
                    local okF, errF = pcall(frames, 2);
                    W.slot = realSlot;
                    if not okF then error(errF, 0); end
                    -- the grid's own pcall caught it; its EndChild closed the colour the slot left, and told
                    local told = false;
                    for i = #guard.problems, p0 + 1, -1 do
                        if guard.problems[i]:find('PushStyleColor left open in ##grid', 1, true) then
                            told = true;
                            table.remove(guard.problems, i);
                        end
                    end
                    eq(told, true, "the left colour closed by the grid's end, and told");
                    noErrors();
                    eq(guard.mark(), 0, 'inventory, after an error in its grid: nothing left open');
                end
                if not was[def.id] then ui.wm.close(def.id); end
            end
        end
    end);
    guard.real.BeginChild = realChild;
    if not ok then error(err, 0); end
    frames(1);
    noErrors();
end);

-- ---------------------------------------------------------------- ImGui's stacks kept whole (modules/ui/imguard)
test("ImGui guard: an error mid-window closes what it left open; a set cursor at the end gets an item; misuse is put right and told", function ()
    local guard = require('modules.ui.imguard');
    local imgui = require('imgui');
    local body;
    ui.wm.register({ id = 'guardtest', title = 'Guard test', w = 300, h = 200, draw = function (win) body(win); end });
    ui.wm.open('guardtest');
    local function run(fn)
        body = fn;
        local before = #imguiBad;
        frames(1);
        return #imguiBad - before;
    end
    -- an error with a colour pushed, a child begun and an ID pushed: all closed, the frame whole
    local recovered = #guard.recovered;
    eq(run(function ()
        imgui.PushStyleColor(1, { 1, 1, 1, 1 });
        imgui.BeginChild('##g1', { 10, 10 });
        imgui.PushID('x');
        error('on purpose');
    end), 0, 'nothing left open after the error');
    eq(#guard.recovered > recovered, true, 'what it closed is kept');
    eq(#guard.stack, 0, 'its stack empty');
    -- a layout that ends by moving the cursor (W.reach): the window still ends on an item
    eq(run(function (win) W.segmented('##gseg', { 'A', 'B' }, 1, 100); imgui.SetCursorScreenPos({ win.x, win.y + 500 }); end), 0,
        'no End right after a set cursor');
    -- misuse without an error: a child never ended, a pop too many; put right, and told
    local problems = #guard.problems;
    eq(run(function ()
        imgui.BeginChild('##g2', { 10, 10 });
        imgui.PushItemWidth(10);
        imgui.PopStyleVar(2);
    end), 0, 'the frame still whole');
    eq(#guard.problems - problems, 3, 'three put right: ' .. table.concat(guard.problems, '; ', problems + 1));
    for i = #guard.problems, problems + 1, -1 do table.remove(guard.problems, i); end
    -- allowed: a colour pushed before a menu, popped inside it, another pushed there and popped after (chat's Tell)
    local wasMenu = guard.real.BeginMenu;
    guard.real.BeginMenu = function () return true; end
    problems = #guard.problems;
    eq(run(function ()
        imgui.PushStyleColor(1, { 1, 1, 1, 1 });
        if imgui.BeginMenu('Tell') then
            imgui.PopStyleColor();
            imgui.EndMenu();
            imgui.PushStyleColor(1, { 1, 1, 1, 1 });
        end
        imgui.PopStyleColor();
    end), 0);
    eq(#guard.problems, problems, 'nothing to put right');
    eq(#guard.stack, 0);
    guard.real.BeginMenu = wasMenu;
    ui.wm.close('guardtest');
    noErrors();
end);

test("ImGui guard: never throws; a push ImGui refused is not kept; a gap in its own list is mended, the frame still whole", function ()
    local guard = require('modules.ui.imguard');
    local imgui = require('imgui');
    local body;
    ui.wm.register({ id = 'guardtest2', title = 'Guard test', w = 300, h = 200, draw = function (win) body(win); end });
    ui.wm.open('guardtest2');
    local realFont = guard.real.PushFont;
    local ok, err = pcall(function ()
        -- pcall(imgui.PushFont, ...) that ImGui refuses: nothing to pop, and nothing popped for it later
        guard.real.PushFont = function () error('no such font'); end
        local problems, threw = #guard.problems, nil;
        body = function ()
            local pushed = pcall(imgui.PushFont, nil, 14);
            if pushed then imgui.PopFont(); end
            imgui.PushStyleColor(1, { 1, 1, 1, 1 });
            imgui.PopStyleColor();
        end
        frames(1);
        guard.real.PushFont = realFont;
        noErrors();
        eq(#guard.problems, problems, 'nothing to put right: ' .. table.concat(guard.problems, '; ', problems + 1));
        eq(guard.mark(), 0, 'nothing kept');

        -- a gap in the guard's own list (in game: "imguard.lua:65: attempt to index a nil value", thrown from a
        -- Pop, which skipped ImGui's own pops): no throw, the real pops made, mended and told
        local bad0 = #imguiBad;
        body = function ()
            imgui.PushStyleColor(1, { 1, 1, 1, 1 });
            imgui.PushStyleColor(2, { 1, 1, 1, 1 });
            imgui.PushStyleColor(3, { 1, 1, 1, 1 });
            guard.stack[guard.mark() - 1] = nil;
            local okPop, e = pcall(imgui.PopStyleColor, 3);
            threw = not okPop and tostring(e) or threw;
            imgui.PushID('x');
            local okEnd, e2 = pcall(imgui.PopID);
            threw = not okEnd and tostring(e2) or threw;
        end
        frames(1);
        eq(threw, nil, 'the guard threw: ' .. tostring(threw));
        local told = false;
        for i = problems + 1, #guard.problems do if guard.problems[i]:find('mended', 1, true) then told = true; end end
        eq(told, true, 'told: ' .. table.concat(guard.problems, '; ', problems + 1));
        eq(guard.mark(), 0, 'its list empty after the frame');
        eq(#guard.stack, 0);
        -- the one push it lost track of is ImGui's to report (it would: one colour left pushed); nothing else
        local others = {};
        for i = bad0 + 1, #imguiBad do
            if not imguiBad[i]:find('^PushStyleColor / PopStyleColor: 1 left pushed') then others[#others + 1] = imguiBad[i]; end
        end
        eq(#others, 0, table.concat(others, '; '));
        for i = #imguiBad, bad0 + 1, -1 do table.remove(imguiBad, i); end
        imguiBadAt = #imguiBad;
        for i = #guard.problems, problems + 1, -1 do table.remove(guard.problems, i); end
    end);
    guard.real.PushFont = realFont;
    ui.wm.close('guardtest2');
    if not ok then error(err, 0); end
    noErrors();
end);

test("ImGui's checks held in every test: Begin/End and Push/Pop whole, an item after a set cursor, IDs unique", function ()
    local count, order = {}, {};
    for _, t in ipairs(imguiBad) do
        if not count[t] then order[#order + 1] = t; count[t] = 0; end
        count[t] = count[t] + 1;
    end
    for _, t in ipairs(require('modules.ui.imguard').problems) do
        local k = 'guard: ' .. t;
        if not count[k] then order[#order + 1] = k; count[k] = 0; end
        count[k] = count[k] + 1;
    end
    local lines = {};
    for _, t in ipairs(order) do lines[#lines + 1] = ('%dx %s'):format(count[t], t); end
    eq(#lines, 0, 'kinds of problem:\n    ' .. table.concat(lines, '\n    '));
end);

test('gear sets: the Gear Set List docks to Character, opened from its button; only rows in sight drawn', function ()
    withGameSets(function (gs)
        local win = require('modules.ui.windows.gearsets');
        local ch = require('modules.ui.windows.character');
        ui.wm.close('gearsets'); ui.wm.close('character'); ui.wm.close('armoury');
        ui.onAction('win_gearsets');
        eq(ui.wm.isOpen('character') and ui.wm.isOpen('gearsets'), true, 'the key opens Character with it');
        ch.page = 1;
        _G.lastIds = {};
        frames(2);
        noErrors();
        eq(_G.lastIds['##chgearsets'], true, "Character's Gear Set button");
        ch.frame = { x = 100, y = 120, w = 840, h = 660 };
        local x, y, h = win.dock(1920, 1080);
        eq(y, 120, 'level with Character'); eq(h, 660, 'as tall');
        eq(x > 100 + 840, true, 'on its right');
        ch.frame = { x = 1500, y = 120, w = 400, h = 660 };
        x = win.dock(1920, 1080);
        eq(x < 1500, true, 'its left when there is no room');
        require('modules.ui.windows.armoury').show(0);
        eq(ui.wm.isOpen('gearsets'), false, 'the Armoury takes its place');
        win.show();
        eq(ui.wm.isOpen('armoury'), false, 'and gives it back');
        win.toggle();
        eq(ui.wm.isOpen('gearsets'), false, 'toggled shut');
        win.toggle();
        eq(ui.wm.isOpen('gearsets'), true, 'and open');
        -- a long list: only the rows in sight
        local realList = gs.list;
        local many = {};
        for n = 1, 150 do many[n] = { n = n, name = 'Set ' .. n, items = {}, from = 'game' }; end
        gs.list = function () return many; end
        frames(1);
        gs.list = realList;
        noErrors();
        eq(win.drawn > 0 and win.drawn < 30, true, 'rows drawn: ' .. tostring(win.drawn));
        ui.wm.close('character');
        eq(ui.wm.isOpen('gearsets'), false, 'closes with Character');
    end);
end);

test('gear sets: dragged from the list onto a hotbar slot; its number shown, a click or its key puts it on', function ()
    withGameSets(function (gs, said, out)
        local game = require('modules.ui.game');
        local data = require('modules.ui.hotbars');
        local hbw = require('modules.ui.windows.hotbar');
        -- shown by the set's main weapon (else its first piece), named as the set is now
        local a = game.resolve({ kind = 'gs', id = 2, name = 'old name' });
        eq(a.name, 'WARTP', "the set's name now"); eq(a.icon, 16465, 'its main weapon');
        eq(gs.iconItem(gs.get(20)), 12345, 'else its first piece');
        -- a row of the Gear Set List dragged
        ui.wm.close('character');
        ui.onAction('win_gearsets');
        local realActive, realDragging = imgui.IsItemActive, imgui.IsMouseDragging;
        imgui.IsItemActive = function () return _G.lastButton == '##gs2'; end
        imgui.IsMouseDragging = function () return true; end
        W.drag = nil;
        frames(1);
        imgui.IsItemActive, imgui.IsMouseDragging = realActive, realDragging;
        noErrors();
        eq(W.drag and W.drag.kind, 'gs', 'a gear set dragged'); eq(W.drag and W.drag.id, 2, 'set 2');
        ui.wm.close('character');
        eq(ui.wm.isOpen('gearsets'), false, 'list shut');
        -- let go over the hotbar: its first slot (the first drawn under the cursor) takes it
        local was = data.get(1, 1);
        data.put(1, 1, nil);
        mouse.x, mouse.y, mouse.down = 120, 150, false;
        frames(2);
        noErrors();
        local slot = data.get(1, 1);
        eq(slot and slot.kind, 'gs', 'on the bar'); eq(slot and slot.id, 2, 'set 2');
        -- used (a click or its key): put on as the list does
        local n = #out;
        eq(hbw.use(1, 1), true, 'used');
        eq(#out, n + 1, 'one request'); eq(out[#out].id, 0x051, 'equip'); eq(gs.last, 2, 'worn now');
        -- a pet bar's slot takes it too (a pet layout showing)
        local pets = require('modules.ui.pethotbar');
        local realKey, realJob = pets.showingKey, pets.state.job;
        pets.showingKey = function () return 'SMN:Test', false; end
        pets.state.job = 'SMN';
        local okP, errP = pcall(function ()
            data.put('pet1', 12, { kind = 'gs', id = 1, name = 'SMNIdle' });
            local p = data.get('pet1', 12);
            eq(p and p.kind == 'gs' and p.id, 1, 'on a pet bar');
        end);
        pets.showingKey, pets.state.job = realKey, realJob;
        if type(rawget(S, 'pet_layouts')) == 'table' then S.pet_layouts['SMN:Test'] = nil; end
        if not okP then error(errP, 0); end
        -- the set emptied: greyed, its tooltip says so, using it says there is none
        gs.delete(2);
        local g = game.resolve(data.get(1, 1));
        eq(g.gone, true, 'gone');
        frames(1);
        noErrors();
        eq(hbw.use(1, 1), false, 'nothing to put on');
        eq(said[#said], 'There is no gear set 2.', 'said');
        data.put(1, 1, was);
    end);
end);

test('gear sets: an icon chosen for a set (a piece, its job, a picture) shows on its hotbar slot and moves with it', function ()
    withGameSets(function (gs)
        local game = require('modules.ui.game');
        local win = require('modules.ui.windows.gearsets');
        local icons = require('modules.ui.icons');
        local data = require('modules.ui.hotbars');
        local function labels(n)
            local out = {};
            for _, it in ipairs(win.iconItems(n)) do out[#out + 1] = it[1] .. (it[3] and ' (off)' or ''); end
            return out;
        end
        local l = labels(1);
        eq(#l, 5, 'main weapon, job, its two pieces, a picture');
        eq(l[1], 'Main Weapon  *', 'the default, marked'); eq(l[2], 'Job (off)', 'no job known');
        eq(l[5], 'Picture...', 'a picture of your own');
        local found = false;
        for _, it in ipairs(win.menuItems(1, nil, 2)) do if it[1] == 'Change Icon' then found = true; end end
        eq(found, true, 'in the right-click menu');
        -- one of its pieces
        win.iconItems(1)[4][2]();
        eq(gs.get(1).icon, 'item:12345', 'chosen');
        eq(labels(1)[4]:sub(-1), '*', 'marked');
        eq(game.resolve({ kind = 'gs', id = 1 }).icon, 12345, 'its slot shows that piece');
        -- moved with the set
        gs.swap(1, 2);
        eq(gs.get(2).icon, 'item:12345', 'moved with it'); eq(gs.get(1).icon, nil, 'not left behind');
        gs.swap(1, 2);
        -- its job
        S.gearsets.s1.job = 15;
        win.iconItems(1)[2][2]();
        local a = game.resolve({ kind = 'gs', id = 1 });
        eq(a.iconJob, 15, 'its job'); eq(a.icon, nil, 'no item');
        -- a picture, through the Icon picker (kept with the set); reset gives the main weapon back
        eq(icons.set({ kind = 'gs', id = 1 }, 'sets/smn.png'), true);
        eq(gs.get(1).icon, 'pic:sets/smn.png', 'kept with the set');
        eq(icons.path({ kind = 'gs', id = 1 }), 'sets/smn.png', 'the picker sees it');
        eq(game.resolve({ kind = 'gs', id = 1 }).pic, 'sets/smn.png');
        icons.reset({ kind = 'gs', id = 1 });
        eq(gs.get(1).icon, nil, 'reset');
        eq(game.resolve({ kind = 'gs', id = 1 }).icon, 16465, 'its main weapon again');
        -- drawn: the list and a slot, with each kind of icon
        local was = data.get(1, 1);
        data.put(1, 1, { kind = 'gs', id = 1, name = 'SMNIdle' });
        ui.wm.close('character');
        ui.onAction('win_gearsets');
        for _, spec in ipairs({ 'job', 'item:12345', 'pic:sets/smn.png' }) do
            gs.setIcon(1, spec);
            frames(1);
            noErrors();
        end
        gs.setIcon(1, nil);
        -- Change Icon clicked in the right-click menu opens the icon menu (a row opening a menu keeps it open)
        W.openMenu('1  SMNIdle', win.menuItems(1, nil, 2));
        frames(1);
        eq(win.menuItems(1, nil, 2)[8][1], 'Change Icon');
        local realMouse, realItem = imgui.IsMouseClicked, imgui.IsItemClicked;
        imgui.IsMouseClicked = function (b) return b == 0; end
        imgui.IsItemClicked = function (b) return b == 0 and _G.lastButton == '##mi8'; end
        local okM, errM = pcall(frames, 1);
        imgui.IsMouseClicked, imgui.IsItemClicked = realMouse, realItem;
        if not okM then error(errM, 0); end
        noErrors();
        eq(W.menu and W.menu.title, 'Icon: 1  SMNIdle', 'the icon menu open');
        W.closeMenu();
        -- dragged while shown by its job: the job's icon follows the cursor (not a bare glyph)
        local hudw = require('modules.ui.windows.hud');
        local realJob, drew = hudw.jobIcon, nil;
        hudw.jobIcon = function (_, _, _, _, job) drew = job; end
        W.drag = { kind = 'gs', id = 1, name = 'SMNIdle', iconJob = 15 };
        local okD, errD = pcall(W.endFrame);
        hudw.jobIcon, W.drag = realJob, nil;
        if not okD then error(errD, 0); end
        eq(drew, 15, 'the job icon drawn at the cursor');
        ui.wm.close('character');
        data.put(1, 1, was);
    end);
end);

test('talk box: a click or Enter while the page is written out shows it whole; the next one goes on', function ()
    local talk = require('modules.ui.windows.talk');
    local realNow, realEv, realU, realPage, realBox, realMsg = talk.now, talk.inEvent, talk.toUtf8, talk.page, talk.box, talk.msg;
    local realPress = talk.press;
    local clock = 700;
    talk.now = function () return clock; end
    talk.inEvent = function () return true; end
    talk.toUtf8 = function (x) return x; end
    local pressed = 0;
    talk.press = function () pressed = pressed + 1; end
    talk.msg = setmetatable({ goOn = function () return false; end }, { __index = realMsg });
    talk.page, talk.clickTaken, talk.enterHold, talk.pending = nil, false, nil, false;
    talk.text_in({ mode_modified = 151, message_modified = 'Selele : A long line that is still being written out.\x7F\x31', blocked = false });
    local p = talk.page;
    eq(p and p.waits, true, 'a page the game waits on');
    eq(p.full, false, 'being written out');
    talk.box = { 100, 100, 500, 300 };
    local function click(msg, x, y) local e = { message = msg, x = x, y = y, blocked = false }; talk.mouse(e); return e; end

    -- first click on the box: the page whole, nothing sent on
    eq(click(0x201, 200, 200).blocked, true, 'the press is the box\'s');
    eq(click(0x202, 200, 200).blocked, true, 'and its release');
    eq(p.full, true, 'shown whole');
    eq(p.sent, false, 'not gone on');
    talk.tick();
    eq(pressed, 0, 'no Enter for the game');
    -- second click: goes on
    click(0x201, 200, 200); click(0x202, 200, 200);
    eq(p.sent, true, 'sent on');
    talk.tick();
    eq(pressed, 1, 'one Enter for the game');

    -- a click off the box while the page is written out: the box's too (the game would go on)
    talk.page = nil;
    talk.text_in({ mode_modified = 151, message_modified = 'Selele : Another page.\x7F\x31', blocked = false });
    p = talk.page;
    local e = click(0x201, 900, 900);
    eq(e.blocked, true, 'kept from the game');
    eq(click(0x202, 900, 900).blocked, true, 'its release too');
    eq(p.full, true, 'shown whole');
    eq(p.sent, false, 'not gone on');
    -- over another XIHQ window: that window's
    local imgui = package.loaded['imgui'];
    local realIO = rawget(imgui, 'GetIO');
    rawset(imgui, 'GetIO', function () return { WantCaptureMouse = true, DisplaySize = { x = 1920, y = 1080 } }; end);
    eq(click(0x201, 900, 900).blocked, false, 'another window\'s click');
    eq(click(0x202, 900, 900).blocked, false);
    rawset(imgui, 'GetIO', realIO);

    -- Enter while written out: the page whole, the press and its releases kept from the game
    talk.page = nil;
    talk.text_in({ mode_modified = 151, message_modified = 'Selele : A third page.\x7F\x31', blocked = false });
    p = talk.page;
    eq(talk.enterKey('dik', true), true, 'the buffered press: the box\'s');
    eq(talk.enterState(true), true, 'held: cleared for the game');
    eq(talk.enterKey('vk', true), true, 'the window message too (and its repeats)');
    eq(p.full, true, 'shown whole');
    eq(p.sent, false, 'not gone on');
    eq(talk.enterState(false), false, 'let go');
    eq(talk.enterKey('dik', false), true, 'its buffered release kept');
    eq(talk.enterKey('vk', false), true, 'its window release kept');
    eq(talk.enterHold, nil, 'done with that press');
    -- the next Enter: the game's, as before (it goes on, and the box sees it go)
    eq(talk.enterKey('dik', true), false, 'the game\'s Enter');
    eq(talk.enterState(true), false);
    eq(talk.enterKey('dik', false), false);

    -- outside an event: nothing taken
    talk.inEvent = function () return false; end
    eq(talk.wantsClick(), false);
    talk.now, talk.inEvent, talk.toUtf8, talk.page, talk.box, talk.msg = realNow, realEv, realU, realPage, realBox, realMsg;
    talk.press, talk.clickTaken, talk.enterHold, talk.pending = realPress, false, nil, false;
end);

test('balloons: words sent with no speaker shown (a Moogle\'s) go over the NPC you talked to', function ()
    local B = require('modules.ui.balloon');
    local talk = require('modules.ui.windows.talk');
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local real = {};
    for _, k in ipairs({ 'GetName', 'GetRenderFlags0', 'GetLocalPositionX', 'GetLocalPositionY', 'GetSpawnFlags' }) do real[k] = rawget(ent, k); end
    -- two Moogles: 0x30 nearer, 0x199 the one you talk to
    local names = { [0x30] = 'Moogle', [0x199] = 'Moogle' };
    local xs = { [0x30] = 2, [0x199] = 6 };
    ent.GetName = function (_, i) return names[i] or ''; end
    ent.GetRenderFlags0 = function (_, i) return names[i] and 0x200 or 0; end
    ent.GetLocalPositionX = function (_, i) return xs[i] or 0; end
    ent.GetLocalPositionY = function () return 0; end
    ent.GetSpawnFlags = function () return 0x02; end
    local clock = 50;
    local realNow, realEv, realU, realList, realS, realLast = B.now, talk.inEvent, talk.toUtf8, B.list, B.S, B.lastTalk;
    local realTNow, realPage, realEng, realBattle = talk.now, talk.page, B.engaged, B.battle;
    B.engaged = function () return false; end   -- not fighting: balloons
    B.now = function () return clock; end
    talk.now = function () return clock; end
    talk.inEvent = function () return false; end
    talk.toUtf8 = function (x) return x; end
    B.list, B.lastTalk = {}, nil;

    -- the chat packet: type 13, name at 0x08, words at 0x18 (or at 0x17, moved by chatfix)
    local function chat(kind, name, words, at)
        local d = string.char(0x17, 0x40, 0, 0, kind, 0, 0, 0) .. name .. string.rep('\0', 15 - #name);
        d = d .. string.rep('\0', (at or 0x18) - #d) .. words .. '\0\0';
        return { id = 0x17, data = d };
    end
    local k, n, w = B.chatPacket(chat(13, 'Moogle', 'Kupo!').data);
    eq(k, 13); eq(n, 'Moogle'); eq(w, 'Kupo!');
    k, n, w = B.chatPacket(chat(13, 'Moogle', 'Kupo!', 0x17).data);
    eq(w, 'Kupo!', 'moved a byte by chatfix: the same');

    -- talking to 0x199 (the game's own talk packet), then its words
    B.packet_out({ id = 0x1A, data = string.char(0x1A, 0x0E, 0, 0, 0x99, 0x11, 0x0F, 0x01, 0x99, 0x01, 0, 0) .. string.rep('\0', 16) });
    eq(B.lastTalk and B.lastTalk.index, 0x199, 'who you talk to');
    talk.packet_in(chat(13, 'Moogle', 'No gift tokens yet, kupo? Snow: greetings moogles.'));
    eq(#B.list, 1, 'a balloon');
    eq(B.list[1].index, 0x199, 'over the Moogle you talked to, not the nearer one');
    eq(B.list[1].text, 'No gift tokens yet, kupo? Snow: greetings moogles.');
    eq(B.list[1].style, 'say');
    -- clicked again: the same words replace (one balloon), not a second
    clock = clock + 2;
    talk.packet_in(chat(13, 'Moogle', 'No gift tokens yet, kupo? Snow: greetings moogles.'));
    eq(#B.list, 1, 'one balloon');
    -- a packet naming nobody: the NPC you talked to
    B.list = {};
    talk.packet_in(chat(13, '', 'Kupo kupo!'));
    eq(B.list[1] and B.list[1].name, 'Moogle', 'named after the one you talked to');
    eq(B.list[1] and B.list[1].index, 0x199);
    -- long after the talk: the nearest of that name
    B.list = {};
    clock = clock + 60;
    talk.packet_in(chat(13, 'Moogle', 'Later, kupo.'));
    eq(B.list[1] and B.list[1].index, 0x30, 'the nearest Moogle');
    -- other chat types: not these (the log's lines have their names)
    B.list = {};
    talk.packet_in(chat(9, 'Moogle', 'hello'));
    eq(#B.list, 0, 'a plain say: from text_in');
    -- in an event: the talk box
    talk.inEvent = function () return true; end
    talk.page = nil;
    talk.packet_in(chat(13, 'Moogle', 'Pick a treat, kupo!'));
    eq(talk.page and talk.page.name, 'Moogle', 'the box');
    eq(talk.page and talk.page.text, 'Pick a treat, kupo!');

    for k2, f in pairs(real) do ent[k2] = f; end
    B.now, talk.inEvent, talk.toUtf8, B.list, B.S, B.lastTalk = realNow, realEv, realU, realList, realS, realLast;
    talk.now, talk.page, B.engaged, B.battle = realTNow, realPage, realEng, realBattle;
end);

test('talk box: in an event, a click off the box is kept from the game even when the page needs none', function ()
    local talk = require('modules.ui.windows.talk');
    local realNow, realEv, realU, realPage, realBox = talk.now, talk.inEvent, talk.toUtf8, talk.page, talk.box;
    talk.now = function () return 900; end
    talk.inEvent = function () return true; end
    talk.toUtf8 = function (x) return x; end
    talk.page = { name = 'Selele', text = 'x', runs = { { t = 'x' } }, waits = true, sent = true, sentAt = 900, at = 900,
        start = 0, full = true, style = 'say' };
    talk.box = { 100, 100, 500, 300 };
    local function click(msg) local e = { message = msg, x = 900, y = 900, blocked = false }; talk.mouse(e); return e; end
    eq(click(0x201).blocked, true, 'kept: the game would take it as its Enter (and end the event, the HUD back)');
    eq(click(0x202).blocked, true, 'its release too');
    eq(talk.page.sent, true, 'nothing more sent');
    talk.inEvent = function () return false; end
    eq(click(0x201).blocked, false, 'out of the event: the game\'s');
    click(0x202);
    talk.now, talk.inEvent, talk.toUtf8, talk.page, talk.box = realNow, realEv, realU, realPage, realBox;
    talk.clickTaken = false;
end);

test('balloons: tall ones keep a one-line balloon\'s ends; the words start past them', function ()
    local B = require('modules.ui.balloon');
    local theme = require('modules.ui.theme');
    local realSize = theme.size;
    eq(B.corner('balloon', 'say', 30, 1), 15, 'drawn: half a one-line balloon');
    eq(B.corner('balloon', 'say', 92, 1), 18, 'drawn, four lines: its rounding, not a pill');
    theme.size = function () return 60, 36; end   -- MiniTalk's balloon, imported
    local one, four = B.corner('balloon', 'say', 30, 1), B.corner('balloon', 'say', 92, 1);
    eq(math.abs(one - four) < 0.001, true, 'the same ends, however tall');
    eq(one > 14 and one < 24, true, 'about a line high (' .. one .. ')');
    theme.size = realSize;
end);


test('classic mode: the talk box leaves every line to the game\'s log, unblocked and unchanged, and hides nothing',
    function ()
    local classic = require('modules.classic');
    local talk = require('modules.ui.windows.talk');
    local fame = require('modules.ui.fame');
    local s = { chat = { enabled = true, hide_native = true }, camera = { enabled = true }, keys = { enabled = true },
        ui = { enabled = true, talk = true } };
    local ev, conv, tS, hides, hide = talk.inEvent, talk.toUtf8, talk.S, talk.chatHidesLog, talk.hider.hide;
    local okRun, errRun = pcall(function ()
        talk.S = s.ui;
        talk.toUtf8 = function (x) return x; end
        talk.chatHidesLog = function () return s.chat.enabled ~= false and s.chat.hide_native ~= false; end
        eq(classic.switch(s, true), true, 'off');
        local P = string.char(0x7F, 0x31);
        local lines = {
            { 123, 'You will be logged out in 30 seconds.' }, { 36, 'The Goblin hits you.' }, { 9, 'Pal : hello' },
            { 142, 'Selele : Hmm.' }, { 150, 'Halver : Welcome.' .. P }, { 151, 'A home point can be set.' },
            { 190, 'You are now selecting by region.' }, { 151, 'Area 6 (ABYSSEA_KONSCHTAT): 90 (Level: 2)' },
        };
        for _, inEvent in ipairs({ false, true }) do
            talk.inEvent = function () return inEvent; end
            for _, l in ipairs(lines) do
                local e = { mode = l[1], mode_modified = l[1], message = l[2], message_modified = l[2], blocked = false };
                fame.text_in(e);
                talk.text_in(e, e.blocked);
                local what = ('mode %d%s: %s'):format(l[1], inEvent and ' (event)' or '', l[2]);
                eq(e.blocked, false, what .. ': blocked');
                eq(e.message_modified, l[2], what .. ': changed');
            end
        end
        -- the game's own pieces, its log among them, all drawn
        local hidden;
        talk.hider.hide = function (list) hidden = list; end
        talk.hideNative(false, talk.chatHidesLog(), nil);
        eq(hidden ~= nil and #hidden, 0, 'nothing of the game\'s hidden');
        eq(talk.chatHidesLog(), false, 'the log isn\'t XIHQ\'s to hide');
        classic.switch(s, false);
        eq(talk.chatHidesLog(), true, 'back on: it is again');
    end);
    talk.inEvent, talk.toUtf8, talk.S, talk.chatHidesLog, talk.hider.hide = ev, conv, tS, hides, hide;
    if not okRun then error(errRun, 0); end
end);

test('Log Out / Exit Game: OK sends the command; the count follows the server; no count for an instant logout', function ()
    local L = require('modules.ui.logout');
    local system = require('modules.ui.windows.system');
    local net = require('modules.ui.net');
    local pkt = require('modules.ui.pkt');
    local now = 500;
    local realClock, realStatus = L.clock, L.status;
    L.clock = function () return now; end
    local status = 0;
    L.status = function () return status; end
    local out = {};
    pkt.out = function (id, b) out[#out + 1] = { id = id, b = b }; end
    local function msg(id, secs)
        local b = pkt.new(0x053, 0x10);
        pkt.u32(b, 0x04, secs); pkt.u16(b, 0x0C, id);
        net.packet_in({ id = 0x053, data = pkt.bytes(b) });
    end
    local function zoneOut() net.packet_in({ id = 0x00B, data = string.rep('\0', 0x30) }); end
    L.reset();

    -- Exit Game, OK: the game's own /shutdown; "Exiting..." until the server's first word, not a count
    system.items()[9][2]();
    eq(L.ok(), true);
    eq(sent[#sent], '/shutdown', 'Exit Game sends /shutdown');
    eq(L.counter(), nil, 'no count before the server starts one');
    eq(L.waitingText(), 'Exiting...');
    frames(2); noErrors();
    -- a GM (or in a Mog House): the server logs out at once, no messages: the box goes with the zone-out
    now = now + 1; zoneOut();
    eq(L.phase, nil, 'logged out at once');
    eq(#out, 0, 'nothing cancelled');

    -- Log Out, OK, the server's 30 seconds: the box stays through every tick until the zone-out
    system.items()[8][2](); L.ok();
    eq(sent[#sent], '/logout', 'Log Out sends /logout');
    eq(L.waitingText(), 'Logging out...');
    msg(7, 30); status = L.HEALING; frames(1);
    for left = 25, 5, -5 do
        now = now + 5; msg(7, left); frames(1);
        eq(L.phase, 'counting', 'still up at ' .. left);
        eq(L.counter(), left .. '/30');
    end
    now = now + 2; frames(1);
    eq(L.counter(), '3/30', 'between ticks, each second');
    -- a blink out of healing (an animation, a status update) doesn't close it
    status = 0; now = now + 0.5; frames(1);
    eq(L.phase, 'counting', 'a blink');
    status = L.HEALING; now = now + 0.5; frames(1);
    eq(L.phase, 'counting');
    now = now + 3; zoneOut();
    eq(L.phase, nil, 'gone with the logout');
    eq(#out, 0, 'never cancelled');

    -- standing up for good: the game cancelled it
    msg(7, 30); status = L.HEALING; frames(1);
    status = 0; now = now + 0.2; frames(1);
    eq(L.phase, 'counting');
    now = now + L.STAND; frames(1);
    eq(L.phase, nil, 'stood up: closed');
    eq(#out, 0, 'the game cancelled it, not XIHQ');
    -- Cancel: the game told to stop healing
    msg(35, 30); L.cancel();
    eq(#out, 1); eq(out[1].id, 0x0E8); eq(out[1].b[5], 2, 'stop healing (off)');
    noErrors();
    L.clock, L.status, pkt.out = realClock, realStatus, nil;
    L.reset();
end);

test('zone fade: /xihq ui on brings back a HUD faded out by a zone-out that no zone-in followed', function ()
    local Z = require('modules.ui.zoning');
    local realOn, realClock = Z.sessionOn, Z.clock;
    Z.sessionOn = function () return true; end
    Z.reset(); Z.S = ui.S;
    local t = 100;
    Z.zoneOut(t); Z.tick(t + 1);
    eq(Z.hidden(), true, 'faded out (a logout\'s 0x00B)');
    Z.tick(t + 5);
    eq(Z.hidden(), true, 'still out, no zone-in');
    Z.comeBack(t + 5);
    Z.tick(t + 5 + Z.FADE_IN + 0.01);
    eq(Z.hidden(), false, 'back');
    eq(Z.strength(), 1);
    eq(Z.zoning(), false, 'not between zones any more');
    -- a session counted lost comes back too
    Z.away = 1;
    Z.comeBack(t + 6);
    eq(Z.strength(), 1, 'the session hide undone');
    Z.sessionOn, Z.clock = realOn, realClock;
    Z.reset();
end);

test('balloons: lines that come together are shown in turn; a cut name is made whole', function ()
    local B = require('modules.ui.balloon');
    local realNow, realFind, realEng, realList, realBattle, realS, realTalked = B.now, B.find, B.engaged, B.list, B.battle, B.S, B.talkedTo;
    local clock = 100;
    B.now = function () return clock; end
    B.find = function () return { index = 0x55, kind = 'npc', dist = 3 }; end
    B.engaged = function () return false; end
    B.list, B.battle, B.S = {}, nil, nil;
    local n = 'Whispering Tortoise';
    B.heard(n, 'Smilebringers must be quick on their feet!', 'npc');
    B.heard(n, 'Talk to all 10, then report to me in under 9:00.', 'npc');
    B.heard(n, 'First finish of the day earns a Jeunoan Tree.', 'npc');
    B.heard(n, 'Talk to all 10, then report to me in under 9:00.', 'npc');   -- the game's copy: once
    eq(#B.list, 1, 'one balloon');
    local b = B.list[1];
    eq(b.text, 'Smilebringers must be quick on their feet!', 'the first line first');
    eq(#(b.queue or {}), 2, 'the rest after it');
    clock = clock + b.life - 0.1;
    eq(B.next(b, clock), false, 'not before its time');
    clock = clock + 0.2;
    eq(B.next(b, clock), true);
    eq(b.text, 'Talk to all 10, then report to me in under 9:00.', 'then the second, for its own time');
    eq(b.born, clock); eq(b.layout, nil);
    -- a line long after: what they say now
    clock = clock + 2;
    B.heard(n, 'Off you go!', 'npc');
    eq(#B.list, 1); eq(B.list[1].text, 'Off you go!', 'a later line replaces');
    eq(B.list[1].queue, nil);
    -- the packet's 15-byte name, made whole
    B.talkedTo = function () return n; end
    eq(B.fullName('Whispering Tort', 'Whispering Tort'), n, 'the NPC you talked to');
    eq(B.fullName('Moogle', 'Moogle'), 'Moogle', 'a short name is whole');
    B.talkedTo = function () return nil; end
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local real = {};
    for _, k in ipairs({ 'GetName', 'GetRenderFlags0', 'GetLocalPositionX', 'GetLocalPositionY' }) do real[k] = rawget(ent, k); end
    ent.GetName = function (_, i) return i == 0x77 and n or ''; end
    ent.GetRenderFlags0 = function (_, i) return i == 0x77 and 0x200 or 0; end
    ent.GetLocalPositionX = function () return 0; end
    ent.GetLocalPositionY = function () return 0; end
    eq(B.fullName('Whispering Tort', 'Whispering Tort'), n, 'else the one nearby whose name starts so');
    for k, f in pairs(real) do ent[k] = f; end
    B.now, B.find, B.engaged, B.list, B.battle, B.S, B.talkedTo = realNow, realFind, realEng, realList, realBattle, realS, realTalked;
end);

test('inflate: stored, fixed and dynamic Huffman zlib data come out whole; bad data is an error', function ()
    local ffi = require('ffi');
    local I = require('lib.inflate');
    local function un(z) local out, n = I.zlib(z); return ffi.string(out, n); end
    eq(un("\120\1\1\7\0\248\255\99\104\111\99\111\98\111\11\99\2\222"), 'chocobo', 'a stored block');
    eq(un("\120\218\203\72\205\201\201\87\200\64\39\1\104\3\8\177"), 'hello hello hello hello', 'fixed codes, a copy back');
    -- dynamic codes: 400 letters from a small generator (the same in tools: zlib level 9)
    local A, x, want = 'aaaaeeeettnnoisr hHl!', 1, {};
    for i = 1, 400 do
        x = (x * 75 + 74) % 65537;
        local k = x % #A + 1;
        want[i] = A:sub(k, k);
    end
    eq(un("\120\218\29\80\81\10\68\65\8\186\202\116\155\174\225\135\80\16\5\213\253\217\222\126\12\200\104\102\98\204\161\16\73\130\240\122\189\102\171\173\163\93\142\200\52\18\249\146\45\53\5\25\3\196\97\77\239\27\209\30\108\6\216\171\148\60\228\134\76\229\11\162\184\196\52\72\238\11\121\229\43\8\205\130\109\206\224\21\245\184\49\1\186\23\181\45\209\92\156\31\125\242\197\205\99\141\155\10\191\63\208\48\47\55\63\190\42\185\27\251\105\224\65\97\218\199\44\244\118\51\227\195\140\151\89\22\247\246\29\181\10\214\9\118\238\220\189\212\185\7\46\132\61\215\65\238\25\3\188\64\76\216\241\28\241\250\107\182\174\138\221\30\141\140\57\129\243\90\185\109\31\25\53\115\105\37\229\238\185\70\82\245\18\232\201\175\22\50\208\240\175\225\241\153\115\254\238\14\140\114\216\69\207\119\14\42\35\252\1\240\44\153\234"),
        table.concat(want), 'dynamic codes');
    eq(pcall(I.zlib, 'not zlib at all'), false, 'not zlib: an error');
    eq(pcall(I.zlib, "\120\218\203\72\205"), false, 'cut short: an error');
end);

test('ximesh: a wall between two points blocks; beside, over, just short of the end or a barrier does not', function ()
    local ffi = require('ffi');
    local X = require('lib.ximesh');
    -- a 4 x 4 grid (16 yalms, centred on 0, 0), every cell holding one wall: in its own space the plane x = 0,
    -- z -2..2, height 0..3 (y 0..-3); placed at x = 1, turned a quarter (its x along the world's z) if asked
    local function mesh(o)
        local buf = ffi.new('uint8_t[?]', 1024);
        local function w16(at, v) ffi.cast('uint16_t*', buf + at)[0] = v; end
        local function w32(at, v) ffi.cast('uint32_t*', buf + at)[0] = v; end
        local function f32(at, v) ffi.cast('float*', buf + at)[0] = v; end
        w16(0, 4); w16(2, 4); w32(16, 0);
        local cell, block, place = 100, 200, 400;
        for k = 0, 15 do w32(20 + k * 4, cell); end
        w16(cell + 4, 1); w32(cell + 6, block); w32(cell + 10, place);
        w16(block, 4); w16(block + 2, 2); w16(block + 4, o.barrier and 1 or 0);
        local v = { 0, 0, -2,  0, 0, 2,  0, -3, 2,  0, -3, -2 };
        for i, c in ipairs(v) do f32(block + 8 + (i - 1) * 4, c); end
        local ix = { 0, 1, 2,  0, 2, 3 };
        for i, c in ipairs(ix) do w16(block + 56 + (i - 1) * 2, c); end
        buf[block + 68], buf[block + 69] = o.barrier and 0x10 or 0, o.barrier and 0x10 or 0;
        local R = o.turn and { 0, 0, 1,  0, 1, 0,  -1, 0, 0 } or { 1, 0, 0,  0, 1, 0,  0, 0, 1 };
        for i, c in ipairs(R) do f32(place + 4 + (i - 1) * 4, c); end
        f32(place + 40, 1); f32(place + 44, 0); f32(place + 48, 0);
        return assert(X.parse(buf, 1024));
    end
    local m = mesh({});
    eq(m:blocked(-3, -1.5, 0, 4, -1.5, 0), true, 'through the wall');
    eq(m:blocked(4, -1.5, 0, -3, -1.5, 0), true, 'through it the other way');
    eq(m:blocked(-3, -1.5, 5, 4, -1.5, 5), false, 'beside it');
    eq(m:blocked(-3, -4, 0, 4, -4, 0), false, 'over it');
    eq(m:blocked(-3, -1.5, 0, 0, -1.5, 0), false, 'short of it');
    eq(m:blocked(-3, -1.5, 0, 1.2, -1.5, 0), false, 'just past it at the end: the speaker\'s own surroundings');
    eq(mesh({ barrier = true }):blocked(-3, -1.5, 0, 4, -1.5, 0), false, 'an invisible barrier');
    local t = mesh({ turn = true });
    eq(t:blocked(1, -1.5, -3, 1, -1.5, 3), true, 'turned: across the world\'s z');
    eq(t:blocked(-3, -1.5, 1, 4, -1.5, 1), false, 'turned: along it');
    eq(X.parse(ffi.new('uint8_t[8]'), 8), nil, 'too short: none');
    -- an end that isn't a number, endless, or far past any zone: not blocked, at once (it walked for ever)
    local inf = math.huge;
    local t0 = os.clock();
    eq(m:blocked(-3, -1.5, 0, inf, -1.5, 0), false, 'an endless end');
    eq(m:blocked(-inf, -1.5, 0, 4, -1.5, 0), false, 'an endless start');
    eq(m:blocked(0 / 0, -1.5, 0, 4, -1.5, 0), false, 'not a number');
    eq(m:blocked(-3, -1.5, 0, 1e9, -1.5, 0), false, 'a billion yalms');
    eq(m:blocked(-3, -1.5, 0, 4000, -1.5, 3000), false, 'past the longest looked along');
    eq(#m:cells(0, 0, inf, 0), 0, 'no cells along an endless track');
    eq(os.clock() - t0 < 1, true, 'and quickly');
end);

test('ximesh: the zone\'s mesh by id, loaded over frames; Southern San d\'Oria\'s walls around Hantileon', function ()
    local X = require('lib.ximesh');
    local dir = 'D:/XIForeverOffline/server/ximeshes/';
    local f = io.open(dir .. 'Southern_San_dOria.ximesh', 'rb');
    if not f then return; end   -- (no server here)
    f:close();
    eq(X.names()[230], 'Southern_San_dOria', 'zone 230');
    local realZone, realDir = X.zone, X.dir;
    X.zone, X.dir = function () return 230; end, function () return dir; end;
    X.reset();
    local m;
    for _ = 1, 500 do m = X.current(); if m then break; end end
    X.zone, X.dir = realZone, realDir;
    X.reset();
    assert(m, 'loaded');
    local hx, hy, hz = -2.675, -0.100, -105.287;   -- Hantileon (server x, y, z), upstairs at the stables
    eq(m:blocked(hx, hy - 2, hz, hx, hy + 1, hz), true, 'a floor under him');
    eq(m:blocked(hx, hy - 1.5, hz, hx, hy - 30, hz), true, 'a roof over him');
    eq(m:blocked(hx + 20, hy - 2.5, hz, hx, hy - 1.9, hz), true, 'a wall east of the stall');
    local a = 5 * math.pi / 8;
    eq(m:blocked(hx + 20 * math.cos(a), hy - 2.5, hz + 20 * math.sin(a), hx, hy - 1.9, hz), false, 'the open side');
end);

test('balloons: a speaker behind a wall has none (fading); seen again, it comes back', function ()
    local B = require('modules.ui.balloon');
    local clock = 100;
    local realNow, realWhere, realWalled, realDraw, realList, realBattle = B.now, B.where, B.walled, B.drawBalloon, B.list, B.battle;
    local walled, drawn = false, 0;
    B.now = function () return clock; end
    B.where = function () return 900, 400; end
    B.walled = function () return walled; end
    B.drawBalloon = function () drawn = drawn + 1; end
    B.list, B.battle = { { name = 'Ghisdeau', text = 'Hi', style = 'say', born = clock - 1, life = 20, index = 0x401 } }, nil;
    local b = B.list[1];
    eq(B.seen(b, clock), 1, 'in sight');
    walled = true;
    eq(B.seen(b, clock + 0.1), 1, 'looks again only every so often');
    eq(B.seen(b, clock + 0.3), 1, 'behind a wall: starts to fade');
    eq(B.seen(b, clock + 0.4) < 1 and B.seen(b, clock + 0.4) > 0, true, 'fading');
    clock = clock + 0.6;
    eq(B.seen(b, clock), 0, 'gone');
    drawn = 0;
    B.draw();
    eq(drawn, 0, 'not drawn');
    walled = false;
    clock = clock + 0.3;
    B.draw();
    clock = clock + 0.3;
    eq(B.seen(b, clock), 1, 'back');
    drawn = 0;
    B.draw();
    eq(drawn, 1, 'drawn again');
    -- someone already behind a wall when they speak: hidden from the first look, no flash up and out
    walled = true;
    local c = { name = 'Ghisdeau', text = 'Again', style = 'say', born = clock, life = 20, index = 0x401 };
    for _, dt in ipairs({ 0, 0.05, 0.1, 0.15, 0.2, 0.3 }) do eq(B.seen(c, clock + dt), 0, ('hidden at %.2f s'):format(dt)); end
    -- and one in sight: shown from the first look
    walled = false;
    local d = { name = 'Ghisdeau', text = 'Hi', style = 'say', born = clock, life = 20, index = 0x401 };
    eq(B.seen(d, clock), 1, 'in sight from the first look');
    B.now, B.where, B.walled, B.drawBalloon, B.list, B.battle = realNow, realWhere, realWalled, realDraw, realList, realBattle;
end);

test('balloons: a speaker under a walkway is hidden; at a counter, seated or on stairs in view, shown', function ()
    local ffi = require('ffi');
    local X = require('lib.ximesh');
    local B = require('modules.ui.balloon');
    -- a mesh from world triangles (heights negative up), in every cell of an 8 x 8 grid (32 yalms round 0, 0)
    local function mesh(tris)
        local nv, nt = #tris * 3, #tris;
        local block = 400;
        local vo = block + 8;
        local io = vo + nv * 12; io = io + (4 - io % 4) % 4;
        local mo = io + nt * 6; mo = mo + (4 - mo % 4) % 4;
        local place = mo + nt; place = place + (4 - place % 4) % 4;
        local size = place + 52;
        local buf = ffi.new('uint8_t[?]', size);
        local function w16(at, v) ffi.cast('uint16_t*', buf + at)[0] = v; end
        local function w32(at, v) ffi.cast('uint32_t*', buf + at)[0] = v; end
        local function f32(at, v) ffi.cast('float*', buf + at)[0] = v; end
        w16(0, 8); w16(2, 8); w32(16, 0);
        local cell = 300;
        for k = 0, 63 do w32(20 + k * 4, cell); end
        w16(cell + 4, 1); w32(cell + 6, block); w32(cell + 10, place);
        w16(block, nv); w16(block + 2, nt); w16(block + 4, 0);
        for i, t in ipairs(tris) do
            for c = 0, 2 do
                local p = t[c + 1];
                local k = (i - 1) * 3 + c;
                f32(vo + k * 12, p[1]); f32(vo + k * 12 + 4, p[2]); f32(vo + k * 12 + 8, p[3]);
                w16(io + k * 2, k);
            end
        end
        for i, c in ipairs({ 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0 }) do f32(place + 4 + (i - 1) * 4, c); end
        return assert(X.parse(buf, size));
    end
    -- a level slab at height h (y = -h) over x0..x1, z0..z1; a wall across x = wx from height 0 to h, z0..z1
    local function slab(x0, x1, z0, z1, h)
        return { { x0, -h, z0 }, { x1, -h, z0 }, { x1, -h, z1 } }, { { x0, -h, z0 }, { x1, -h, z1 }, { x0, -h, z1 } };
    end
    local function wall(wx, z0, z1, h)
        return { { wx, 0, z0 }, { wx, 0, z1 }, { wx, -h, z1 } }, { { wx, 0, z0 }, { wx, -h, z1 }, { wx, -h, z0 } };
    end
    local HUME = 1.7;
    local cx, cy, cz = -5, -3.2, 0;   -- the camera: behind and over the one looking, 3.2 up

    -- under a walkway (its slab 1.85 up, a hand over a Hume's head), the camera on it: hidden. The slab is a
    -- hand from the head (within the old 0.3 yalm that never counted), and the old fixed 2.15 had the "head"
    -- over the slab
    local walk = mesh({ slab(-8, 8, -8, 8, 1.85) });
    eq(B.walledAt(walk, cx, cy, cz, 0, 0, 0, HUME), true, 'under a walkway: hidden');
    eq(B.walledAt(walk, cx, -1.5, cz, 0, 0, 0, HUME), false, 'under it with them: shown');
    -- a floor between: someone on the level under you
    local floor = mesh({ slab(-8, 8, -8, 8, 0) });
    eq(B.walledAt(floor, cx, cy, cz, 0, 3.0, 0, HUME), true, 'beneath the floor: hidden');

    -- at a counter (1 yalm high, a little in front of them): shown; seated behind it (head 1.1 up): shown
    local counter = mesh({ wall(-0.6, -2, 2, 1.0) });
    eq(B.walledAt(counter, cx, cy, cz, 0, 0, 0, HUME), false, 'at a counter: shown');
    eq(B.walledAt(counter, cx, cy, cz, 0, 0, 0, 1.1), false, 'seated behind it: shown');
    -- their own counter's edge at their face, looked at from low down: their surroundings, not a wall
    local edge = mesh({ wall(-0.15, -2, 2, 1.65) });
    eq(B.walledAt(edge, -5, -1.55, 0, 0, 0, 0, HUME), false, 'a counter at their face: shown');
    eq(B.walledAt(counter, -5, -0.5, 0, 0, 0, 0, 1.1), true, 'seated, looked at from under the counter\'s top: hidden');

    -- on stairs in view: steps rising away (0.3 a step, 0.6 deep), them three steps up
    local steps = {};
    for s = 0, 5 do
        local a, b = slab(s * 0.6, s * 0.6 + 0.6, -2, 2, (s + 1) * 0.3);
        steps[#steps + 1] = a; steps[#steps + 1] = b;
        local c, d = wall(s * 0.6, -2, 2, (s + 1) * 0.3);
        steps[#steps + 1] = c; steps[#steps + 1] = d;
    end
    local stairs = mesh(steps);
    eq(B.walledAt(stairs, cx, cy, cz, 1.5, -0.9, 0, HUME), false, 'on stairs in view: shown');
    eq(B.walledAt(stairs, 8, -0.2, 0, 1.5, -0.9, 0, HUME), true, 'seen from under the flight: hidden');

    -- the mesh's own test: a hit near the end counts over the height given, not under it
    eq(walk:blocked(cx, cy, cz, 0, -1.8, 0), false, 'no height given: a hit by the end is its surroundings');
    eq(walk:blocked(cx, cy, cz, 0, -1.8, 0, -1.81), true, 'over the height given: counts');
end);

-- a pinhole camera at eye looking at (tx, ty, tz), heights negative up: { view = ... } and its project (1920 x 1080)
local function lookAt(ex, ey, ez, tx, ty, tz)
    local fx, fy, fz = tx - ex, ty - ey, tz - ez;
    local n = math.sqrt(fx * fx + fy * fy + fz * fz); fx, fy, fz = fx / n, fy / n, fz / n;
    local rx, ry, rz = -fz, 0, fx;   -- (world up (0, -1, 0)) x f
    n = math.sqrt(rx * rx + rz * rz); rx, rz = rx / n, rz / n;
    local ux, uy, uz = fy * rz - fz * ry, fz * rx - fx * rz, fx * ry - fy * rx;   -- f x r
    if uy > 0 then ux, uy, uz, rx, ry, rz = -ux, -uy, -uz, -rx, -ry, -rz; end
    local v = { _11 = rx, _21 = ry, _31 = rz, _41 = -(rx * ex + ry * ey + rz * ez),
        _12 = ux, _22 = uy, _32 = uz, _42 = -(ux * ex + uy * ey + uz * ez),
        _13 = fx, _23 = fy, _33 = fz, _43 = -(fx * ex + fy * ey + fz * ez) };
    local F = 771;
    local function project(_, x, y, z)
        local vx = x * v._11 + y * v._21 + z * v._31 + v._41;
        local vy = x * v._12 + y * v._22 + z * v._32 + v._42;
        local vz = x * v._13 + y * v._23 + z * v._33 + v._43;
        if vz <= 0.1 then return nil; end
        return 960 + F * vx / vz, 540 - F * vy / vz, vz;
    end
    return { view = v }, project;
end

test('balloons: where a balloon is in the world, as drawn on the screen', function ()
    local function near(a, b, tol, what) eq(math.abs(a - b) <= tol, true, ('%s: %s, not %s'):format(what, a, b)); end
    local B = require('modules.ui.balloon');
    local theme = require('modules.ui.theme');
    local realS = theme.s;
    theme.s = 1;
    -- a level camera 10 yalms off: up the screen is up; 31 pixels at 771 a yalm per yalm of depth
    local cam, project = lookAt(-10, -1.95, 0, 0, -1.95, 0);
    local ax, ay, az = B.anchorAt(cam, project, 0, 0, 0, 1.7);
    near(ax, 0, 0.01, 'over the speaker'); near(az, 0, 0.01, 'over the speaker');
    near(-ay, 1.7 + B.HEAD_GAP + 31 * 10 / 771, 0.02, 'the tail, then the bubble\'s middle');
    -- twice as far: twice as high in the world
    cam, project = lookAt(-20, -1.95, 0, 0, -1.95, 0);
    ax, ay, az = B.anchorAt(cam, project, 0, 0, 0, 1.7);
    near(-ay, 1.7 + B.HEAD_GAP + 31 * 20 / 771, 0.04, 'twice as far');
    -- looking down from over them: up the screen leans away from the camera
    cam, project = lookAt(-3, -10, 0, 0, -1.95, 0);
    ax, ay, az = B.anchorAt(cam, project, 0, 0, 0, 1.7);
    eq(ax > 0.1, true, 'away from the camera');
    theme.s = 2;
    local bx = B.anchorAt(cam, project, 0, 0, 0, 1.7);
    eq(bx > ax, true, 'a bigger UI: a bigger bubble, its middle further up');
    theme.s = realS;
end);

test('balloons: the balloon where it is drawn: a sign between hides it; their own awning, canopy or counter doesn\'t', function ()
    local ffi = require('ffi');
    local X = require('lib.ximesh');
    local B = require('modules.ui.balloon');
    local function mesh(tris)
        local nv, nt = #tris * 3, #tris;
        local block = 400;
        local vo = block + 8;
        local io = vo + nv * 12; io = io + (4 - io % 4) % 4;
        local mo = io + nt * 6; mo = mo + (4 - mo % 4) % 4;
        local place = mo + nt; place = place + (4 - place % 4) % 4;
        local size = place + 52;
        local buf = ffi.new('uint8_t[?]', size);
        local function w16(at, v) ffi.cast('uint16_t*', buf + at)[0] = v; end
        local function w32(at, v) ffi.cast('uint32_t*', buf + at)[0] = v; end
        local function f32(at, v) ffi.cast('float*', buf + at)[0] = v; end
        w16(0, 8); w16(2, 8); w32(16, 0);
        local cell = 300;
        for k = 0, 63 do w32(20 + k * 4, cell); end
        w16(cell + 4, 1); w32(cell + 6, block); w32(cell + 10, place);
        w16(block, nv); w16(block + 2, nt); w16(block + 4, 0);
        for i, t in ipairs(tris) do
            for c = 0, 2 do
                local p = t[c + 1];
                local k = (i - 1) * 3 + c;
                f32(vo + k * 12, p[1]); f32(vo + k * 12 + 4, p[2]); f32(vo + k * 12 + 8, p[3]);
                w16(io + k * 2, k);
            end
        end
        for i, c in ipairs({ 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0 }) do f32(place + 4 + (i - 1) * 4, c); end
        return assert(X.parse(buf, size));
    end
    -- a panel across x = wx from height lo to hi (z -3..3); a level slab at height h over x0..x1 (z -3..3)
    local function panel(wx, lo, hi)
        return { { wx, -lo, -3 }, { wx, -lo, 3 }, { wx, -hi, 3 } }, { { wx, -lo, -3 }, { wx, -hi, 3 }, { wx, -hi, -3 } };
    end
    local function slab(x0, x1, h)
        return { { x0, -h, -3 }, { x1, -h, -3 }, { x1, -h, 3 } }, { { x0, -h, -3 }, { x1, -h, 3 }, { x0, -h, 3 } };
    end
    local HUME = 1.7;
    local ex, ey, ez = -6, -2.4, 0;      -- the camera, 2.4 up, 6 off
    local ax, ay, az = 0, -2.6, 0;       -- the balloon, 2.6 up over them
    -- a sign hanging from 2.2 up, 2.5 yalms in front of them: their head shows under it, their balloon is behind it
    local sign = mesh({ panel(-2.5, 2.2, 4) });
    eq(B.walledAt(sign, ex, ey, ez, 0, 0, 0, HUME), false, 'their head: seen under the sign');
    eq(B.walledAt(sign, ex, ey, ez, 0, 0, 0, HUME, ax, ay, az), true, 'their balloon: behind it, hidden');
    -- the same 1.2 in front: their own awning's edge
    local awning = mesh({ panel(-1.2, 2.2, 2.6), slab(-1.2, 1, 2.6) });
    eq(B.walledAt(awning, ex, ey, ez, 0, 0, 0, HUME, ax, ay, az), false, 'their own awning: shown');
    -- under a canopy (0.9 over their head), the balloon over it, seen from low
    local canopy = mesh({ slab(-1.5, 1.5, 2.6) });
    eq(B.walledAt(canopy, -4, -1.6, 0, 0, 0, 0, HUME, 0, -3.0, 0), false, 'under a canopy: shown');
    local realR = B.OWN_R;
    B.OWN_R = 0;
    eq(B.walledAt(canopy, -4, -1.6, 0, 0, 0, 0, HUME, 0, -3.0, 0), true, '(only for being their own)');
    B.OWN_R = realR;
    -- a canopy far over them (3 over their head) is no longer theirs
    local high = mesh({ slab(-1.5, 1.5, 4.7) });
    eq(B.walledAt(high, -4, -3.0, 0, 0, 0, 0, HUME, 0, -5.2, 0), true, 'a roof far over them, the balloon over it: hidden');
    -- at a counter (1 high, in front of them)
    local counter = mesh({ panel(-0.6, 0, 1.0) });
    eq(B.walledAt(counter, ex, ey, ez, 0, 0, 0, HUME, ax, ay, az), false, 'at a counter: shown');
    eq(B.walledAt(counter, -5, -1.2, 0, 0, 0, 0, HUME, 0, -2.4, 0), false, 'at a counter, seen from low: shown');
end);

test('balloons: Port Jeuno, someone at the walkway\'s rim seen from the walkway: hidden', function ()
    local X = require('lib.ximesh');
    local B = require('modules.ui.balloon');
    local theme = require('modules.ui.theme');
    local f = io.open('D:/XIForeverOffline/server/ximeshes/Port_Jeuno.ximesh', 'rb');
    if not f then return; end   -- (no server here)
    local m = X.load(f:read('*a'));
    f:close();
    assert(m, 'loaded');
    local realS = theme.s;
    theme.s = 1;
    local HUME = 1.7;
    -- at the rim: on the lower floor (7.4), 0.2 from the wall under the walkway's edge; you on the walkway
    local sx, sy, sz = -26, 7.4, -10;
    local px, py, pz = -26, 0.0, -14;
    eq(m:blocked(px, py - 1, pz, px, py + 1, pz), true, 'the walkway under you');
    for _, c in ipairs({ { 0, 3.2 }, { 3, 3.2 }, { 6, 3.2 }, { 6, 2.0 }, { 6, 5.0 } }) do
        local ex, ey, ez = px, py - c[2], pz - c[1];
        local cam, project = lookAt(ex, ey, ez, sx, sy - HUME, sz);
        local ax, ay, az = B.anchorAt(cam, project, sx, sy, sz, HUME);
        eq(B.walledAt(m, ex, ey, ez, sx, sy, sz, HUME, ax, ay, az), true,
            ('camera %d behind you, %.1f up: hidden'):format(c[1], c[2]));
    end
    -- from the walkway, looking down past its edge: their head shows, their balloon lands on the walkway
    sx, sy, sz = -10, 8.0, 8;
    local ex, ey, ez = -24, -1.5, 14;
    local cam, project = lookAt(ex, ey, ez, sx, sy - HUME, sz);
    local ax, ay, az = B.anchorAt(cam, project, sx, sy, sz, HUME);
    eq(B.walledAt(m, ex, ey, ez, sx, sy, sz, HUME), false, 'their head: in sight past the rim');
    eq(B.walledAt(m, ex, ey, ez, sx, sy, sz, HUME, ax, ay, az), true, 'their balloon: behind the walkway, hidden');
    theme.s = realS;
end);

test('balloons: Port Jeuno, someone on the floor under the road, you on the road: hidden', function ()
    local X = require('lib.ximesh');
    local B = require('modules.ui.balloon');
    local f = io.open('D:/XIForeverOffline/server/ximeshes/Port_Jeuno.ximesh', 'rb');
    if not f then return; end   -- (no server here)
    local m = X.load(f:read('*a'));
    f:close();
    assert(m, 'loaded');
    -- the road at 0, the floor under it at 8 (heights negative up: server y)
    local sx, sy, sz = -62, 8.0, 2;     -- the speaker, on the lower floor
    local px, py, pz = -62, 0.0, 16;    -- you, on the road
    eq(m:blocked(sx, sy - 1, sz, sx, sy + 1, sz), true, 'a floor under them');
    eq(m:blocked(px, py - 1, pz, px, py + 1, pz), true, 'the road under you');
    eq(m:blocked(sx, sy - 2, sz, sx, py - 20, sz), true, 'a ceiling over them');
    local ex, ey, ez = px, py - 3.2, pz + 3;   -- the camera: behind you and over you
    eq(B.walledAt(m, ex, ey, ez, sx, sy, sz, 1.7), true, 'a Hume there: hidden');
    eq(B.walledAt(m, ex, ey, ez, sx, sy, sz, 1.0), true, 'a Tarutaru there: hidden');
    -- what showed it before: the head (2.15 x 0.9 up) read as in sight, the hit by it taken for its surroundings
    eq(m:blocked(ex, ey, ez, sx, sy - 2.15 * 0.9, sz), false, 'the old head point: a hit within 0.3 ignored');
    eq(m:blocked(ex, ey, ez, sx, sy - 2.15 * 0.9, sz, sy - 2.15 * 0.9 - 0.01), true, 'counted over the head');
end);

test('balloons: the camera\'s place from its view matrix', function ()
    local B = require('modules.ui.balloon');
    -- a camera at (3, -2, 7) turned a quarter: its view matrix is [R 0; -eye * R 1]
    local R = { { 0, 0, -1 }, { 0, 1, 0 }, { 1, 0, 0 } };
    local e = { 3, -2, 7 };
    local v = {};
    for i = 1, 3 do for j = 1, 3 do v['_' .. i .. j] = R[i][j]; end end
    for k = 1, 3 do v['_4' .. k] = -(e[1] * R[1][k] + e[2] * R[2][k] + e[3] * R[3][k]); end
    local x, y, z = B.eye(v);
    eq(math.abs(x - 3) < 1e-9 and math.abs(y + 2) < 1e-9 and math.abs(z - 7) < 1e-9, true, 'the eye');
end);

test('Character: empty gear slots sunk in with a picture of what goes there', function ()
    local ch = require('modules.ui.windows.character');
    for slot = 0, 15 do eq(type(ch.SLOT_ART[slot]), 'function', 'a picture for slot ' .. slot); end
    eq(type(require('modules.ui.theme').emptySlot), 'function', 'the shared empty slot');
    ui.wm.open('character');
    ch.page = 1;
    _G.lastIds = {};
    frames(2);
    noErrors();
    eq(_G.lastIds['##eq4'] and _G.lastIds['##eq0'], true, 'empty and worn slots drawn');
    ui.wm.close('character');
end);

test("Character's empty gear slots: XIV's own silhouette where XIV has one, line art for the rest", function ()
    local ch = require('modules.ui.windows.character');
    local silhouettes = { [18] = 1, [19] = 1, [20] = 1, [21] = 1, [22] = 1, [23] = 1, [24] = 1, [25] = 1,
        [26] = 1, [27] = 1, [28] = 1, [29] = 1 };
    local own = { [2] = 'ranged', [3] = 'ammo', [15] = 'back' };
    local used = {};
    for slot = 0, 15 do
        local n = ch.XIV_SLOT[slot];
        if own[slot] then
            eq(n, nil, own[slot] .. ': no XIV picture of its own, so XIHQ\'s (not a borrowed one)');
        else
            eq(silhouettes[n], 1, 'slot ' .. slot .. ': one of Character\'s silhouettes (18-29), got ' .. tostring(n));
            used[n] = (used[n] or 0) + 1;
        end
        eq(type(ch.SLOT_ART[slot]), 'function', 'slot ' .. slot .. ': its line art');
    end
    eq(ch.XIV_SLOT[4], 20, 'head: the hat');
    eq(ch.XIV_SLOT[10], 23, 'waist: the belt');
    eq(ch.XIV_SLOT[12], ch.XIV_SLOT[11], 'both earrings alike, as in XIV');
    eq(ch.XIV_SLOT[14], ch.XIV_SLOT[13], 'both rings alike, as in XIV');
    for n, k in pairs(used) do
        eq(k == 1 or n == 26 or n == 29, true, 'silhouette ' .. n .. ' used by one slot only');
    end
end);

test('gfx.white: a texture made white, its alpha kept (dark art drawn light)', function ()
    local gfx = require('modules.ui.gfx');
    local ffi = require('ffi');
    local px = ffi.new('uint8_t[16]', { 0, 0, 0, 120, 10, 20, 30, 0, 0, 0, 0, 255, 1, 2, 3, 4 });
    local unlocked = false;
    local image = {
        GetLevelDesc = function () return 0, { Width = 2, Height = 2 }; end,
        LockRect = function () return 0, { Pitch = 8, pBits = px }; end,
        UnlockRect = function () unlocked = true; end,
    };
    eq(gfx.whitenTexture(image), true, 'made');
    for i = 0, 3 do
        eq(px[i * 4] + px[i * 4 + 1] + px[i * 4 + 2], 765, 'pixel ' .. i .. ' white');
    end
    eq(px[3], 120); eq(px[7], 0); eq(px[11], 255); eq(px[15], 4);
    eq(unlocked, true, 'unlocked');
    image.LockRect = function () return -1, nil; end
    eq(gfx.whitenTexture(image), false, 'a texture that won\'t lock: none');
    eq(gfx.white(nil), false);
    eq(gfx.white({ ptr = 1 }), false, 'not from a file: none');
end);

test('hotbars: items from the inventory: usable ones and gear, the count, used on you or a fitting target', function ()
    RES.items[4116] = { Name = { 'Hi-Potion' }, Slots = 0, Targets = 0x01, Type = 7, Flags = 0x0600 };
    RES.items[649] = { Name = { 'Bronze Ingot' }, Slots = 0, Targets = 0, Type = 1, Flags = 0x0400 };
    RES.items[28540] = { Name = { 'Warp Ring' }, Slots = 0x6000, Targets = 0x01, Type = 5, Flags = 0x0C00, MaxCharges = 1 };
    RES.items[5000] = { Name = { 'Bomb Arm' }, Slots = 0, Targets = 0x20, Type = 7, Flags = 0x0600 };
    RES.items[5001] = { Name = { 'Party Drop' }, Slots = 0, Targets = 0x05, Type = 7, Flags = 0x0600 };
    -- usable: the "can use" flag (0x200; 0x400 is "can trade to an NPC"), the usable type, gear with charges
    eq(game.usable(RES.items[4112]), true, 'Potion');
    eq(game.usable(RES.items[649]), false, 'a material: no');
    eq(game.usable(RES.items[16465]), false, 'gear without charges: no');
    eq(game.usable(RES.items[28540]), true, 'Warp Ring: gear with charges');
    eq(hotbar.accepts({ kind = 'item', id = 4112 }), true, 'a Potion drops on');
    eq(hotbar.accepts({ kind = 'item', id = 649 }), false, 'a material does not');
    eq(hotbar.accepts({ kind = 'item', id = 16465 }), true, 'gear does (it equips)');
    eq(hotbar.accepts({ kind = 'ma', id = 1 }), true, 'actions as before');
    -- targets: you, unless it can go on an enemy or on the player you have targeted
    eq(game.itemTarget(0x01, 5), '<me>', 'self only, a mob targeted: you');
    eq(game.itemTarget(0x05, 5), '<me>', 'you or party, a mob targeted: you');
    eq(game.itemTarget(0x05, 0x401), '<t>', 'you or party, a player targeted: them');
    eq(game.itemTarget(0x20, 0), '<t>', 'enemy only: your target');
    eq(game.itemTarget(0, 5), '<me>', 'no targets known: you');
    eq(game.itemTarget(0x01, 0x400), '<me>', 'self only, yourself targeted: <me>');
    -- a Potion from a slot is the typed command alone (the game makes the use packet); at full HP the
    -- server's Potion script answers "Unable to use item." (its onItemCheck), the same as typed by hand
    local realGT = target.GetTargetIndex;
    local before = #packets;
    target.GetTargetIndex = function () return 0x400; end
    sent = {};
    game.use({ kind = 'item', id = 4112, name = 'Potion', targets = 0x01 });
    eq(table.concat(sent, ' | '), '/item "Potion" <me>', 'yourself targeted: one command, on you');
    eq(#packets, before, 'no packet of its own');
    target.GetTargetIndex = realGT;
    -- counts, and what can't be used now
    eq(game.itemCount(4112), 3, 'three Potions');
    eq(game.itemBlocked(4112), nil, 'Potions to use');
    eq(game.itemBlocked(4116), 'None left.', 'no Hi-Potions');
    eq(game.itemBlocked(28540), 'Not in your inventory or wardrobes.', 'a Warp Ring you do not have');
    -- gear equips: /equip, not /item; gear with charges equips, then is used while worn
    eq(game.itemAction(16465), 'equip', 'a Bronze Knife');
    sent = {};
    game.use({ kind = 'item', id = 16465, name = 'Bronze Knife' });
    eq(sent[1], '/equip main "Bronze Knife"', 'equipped, not used');
    local realCount0, realWearing = game.itemCount, game.wearing;
    game.itemCount = function (id) if id == 28540 then return 1; end return realCount0(id); end
    game.wearing = function () return false; end
    sent = {};
    game.use({ kind = 'item', id = 28540, name = 'Warp Ring' });
    eq(sent[1], '/equip ring1 "Warp Ring"', 'a Warp Ring not worn: put on');
    game.wearing = function (id) return id == 28540; end
    sent = {};
    game.use({ kind = 'item', id = 28540, name = 'Warp Ring', targets = 0x01 });
    eq(sent[1], '/item "Warp Ring" <me>', 'worn: its charge used');
    game.itemCount, game.wearing = realCount0, realWearing;
    -- from a hotbar slot: the key uses it; none left: nothing sent
    local hb = require('modules.ui.hotbars');
    local realJobs = hb.jobs;
    hb.jobs = function () return nil; end
    hotbar.put(1, 1, { kind = 'item', id = 4112, name = 'Potion' });
    hotbar.put(1, 2, { kind = 'item', id = 4116, name = 'Hi-Potion' });
    hotbar.put(1, 3, { kind = 'item', id = 5000, name = 'Bomb Arm' });
    sent = {};
    hotbar.use(1, 1);
    eq(sent[1], '/item "Potion" <me>', 'a Potion on you (a mob targeted)');
    sent = {};
    eq(hotbar.use(1, 2) or nil, nil, 'not used');
    eq(#sent, 0, 'no Hi-Potions: nothing sent');
    local realCount = game.itemCount;
    game.itemCount = function (id) if id == 5000 then return 2; end return realCount(id); end
    sent = {};
    hotbar.use(1, 3);
    eq(sent[1], '/item "Bomb Arm" <t>', 'an enemy item on your target');
    game.itemCount = realCount;
    -- drawn: the count, no errors
    ui.wm.open('hotbar1');
    frames(2);
    noErrors();
    for n = 1, 3 do hotbar.put(1, n, nil); end
    hb.jobs = realJobs;
end);

test("hotbar slots: a job ability's resource is at its id + 0x200 (its targets, recast timer)", function ()
    local a = game.resolve({ kind = 'ja', id = 0x10, name = 'Provoke' });
    eq(a.targets, 0x20, "Provoke's targets, not weapon skill 16's");
    eq(a.timer, 5, 'its recast timer');
    local w = game.resolve({ kind = 'ws', id = 1, name = 'Fast Blade' });
    eq(w.desc, 'Two hits.', 'a weapon skill by its own id');
    eq(game.resolve({ kind = 'pet', id = 0x10, name = 'Provoke' }).timer, 5, 'pet commands the same');
end);

-- Retail: a hotbar drawing nothing over the world took the clicks there (no camera, no targeting).
test('hotbars: only what a bar draws takes clicks; the rest of its box is the game\'s (outside HUD Layout)', function ()
    local wasOpts, wasOpen = S.hotbar_opts, ui.wm.isOpen and ui.wm.isOpen('hotbar2');
    local set = hotbar.shown(2);
    local was1 = hotbar.get(set, 1);
    local ok, err = pcall(function ()
        S.hotbar_opts = { hide_empty = true };
        for n = 1, 12 do hotbar.put(set, n, nil); end
        hotbar.put(set, 1, { kind = 'ma', id = 1, name = 'Cure' });
        ui.wm.open('hotbar2');
        mouse.x, mouse.y, mouse.down = 0, 0, false;
        frames(2);
        noErrors();
        local hi = ui.wm.hudInfo.hotbar2;
        eq(hi.show, true, 'the bar up');
        local r = hotbar.hits[2][1];
        eq(r ~= nil, true, 'its one slot noted');
        local function at(x, y) mouse.x, mouse.y = x, y; frames(2); return ui.wm.hudInfo.hotbar2.passes == true; end
        local farX, midY = hi.x + hi.w - 10, (r[2] + r[4]) / 2;
        eq(at((r[1] + r[3]) / 2, midY), false, 'over the slot: the bar\'s');
        eq(at(farX, midY), true, 'over hidden empty slots: the game\'s');
        eq(ui.wm.hudAt(farX, midY):find('lets it through', 1, true) ~= nil, true, '/xihq debug says so');
        mouse.down = true;
        eq(at((r[1] + r[3]) / 2, midY), true, 'a press that began off it stays the game\'s, onto the slot');
        mouse.down = false;
        eq(at((r[1] + r[3]) / 2, midY), false, 'let go: the slot\'s again');
        mouse.down = true;
        eq(at(farX, midY), false, 'a press that began on the slot stays the bar\'s');
        mouse.down = false;
        hotbar.put(set, 1, nil);
        eq(at((r[1] + r[3]) / 2, midY), true, 'a bar showing nothing: all the game\'s (from the frame after)');
        S.hotbar_opts = { hide_empty = false };
        eq(at(farX, midY), false, 'empty slots shown: they take clicks (drops)');
    end);
    mouse.x, mouse.y, mouse.down = 0, 0, false;
    hotbar.put(set, 1, was1);
    S.hotbar_opts = wasOpts;
    if not wasOpen then ui.wm.close('hotbar2'); end
    frames(1);
    if not ok then error(err, 0); end
end);

test('pet bars: the first pet bar draws its pet command buttons above its slots, taller by them', function ()
    local pets = require('modules.ui.pethotbar');
    local hb = require('modules.ui.hotbars');
    local realJob, realPet = pets.petJob, pets.pet;
    local u = hb.S;
    local was = { bars = u.pet_bars, opts = u.pet_opts, strip = u.pet_strip };
    u.pet_bars, u.pet_opts = { b3 = true }, { setup = true, nopet = 'hide' };
    u.pet_strip = { SMN = { s1 = { kind = 'pet', id = 1, name = 'Assault' }, s2 = { kind = 'ja', id = 2, name = 'Astral Flow' } } };
    pets.petJob = function () return 'SMN'; end;
    pets.pet = function () return { index = 0x700, name = 'Ifrit' }; end;
    pets.state.at = -1;
    pets.update();
    local _, h0 = hotbar.box(1);
    local _, h3, _, _, _, top = hotbar.box(3);
    eq(top > 0 and h3 == h0 + top, true, 'the buttons above: the bar taller by them');
    eq(hb.shown(3), 'pet1');
    ui.wm.open('hotbar3');
    frames(2);
    noErrors();
    eq(ui.wm.hudInfo.hotbar3.show, true, 'a pet out: the bar up');
    local hi = ui.wm.hudInfo.hotbar3;
    local cx, cy = hi.x + hi.w / 2, hi.y + hi.h / 2;
    eq(ui.wm.hudAt(cx, cy):find('hotbar3', 1, true) ~= nil, true, '/xihq debug names it under a press there');
    pets.pet = function () return nil; end;   -- no pet: hidden
    pets.state.at = -1;
    eq(pets.hidden(3), true);
    frames(1);
    noErrors();
    -- not up at all: drawn empty, its window took the clicks over its whole box (no camera there: retail SMN)
    eq(ui.wm.defs.hotbar3.visible(), false, 'no pet: the bar not up');
    eq(ui.wm.hudInfo.hotbar3.show, false, 'no window for it');
    eq(ui.wm.hudAt(cx, cy):find('hotbar3', 1, true), nil, 'nor under a press');
    ui.wm.close('hotbar3');
    pets.petJob, pets.pet = realJob, realPet;
    u.pet_bars, u.pet_opts, u.pet_strip = was.bars, was.opts, was.strip;
    pets.state.at = -1;
end);

test('talk: at the title screen and character select none of the game menus are hidden', function ()
    local talk = require('modules.ui.windows.talk');
    local saved = { talk.hider, talk.atTitle, talk.extraHide, talk.chatHidesLog, talk.inEvent };
    local got = {};
    local open = { { entry = 0x300, name = 'logwindo' }, { entry = 0x301, name = 'titlewin' } };
    talk.hider = { slots = 4, menus = function () return open; end,
        hide = function (m) got.menus = m; end, arrow = function (off) got.arrow = off; end,
        mute = function () end, compass = function (off) got.compass = off; end };
    talk.chatHidesLog = function () return true; end
    talk.extraHide = function () return { titlewin = true, compass = true }; end
    talk.inEvent = function () return false; end
    talk.keptHidden = {};
    talk.atTitle = function () return false; end
    talk.tick();
    eq(#got.menus, 2, 'in the world: the log and the top bar hidden');
    eq(got.compass, true);
    talk.keptHidden = { [0x302] = 'rem4li2' };
    talk.atTitle = function () return true; end
    talk.tick();
    eq(#got.menus, 0, 'at the title: none');
    eq(got.compass, false, 'nor the compass');
    eq(next(talk.keptHidden), nil, 'nothing kept hidden');
    talk.hider, talk.atTitle, talk.extraHide, talk.chatHidesLog, talk.inEvent = unpack(saved);
    talk.keptHidden = {};
end);


test('Treasure Pool: shown while the pool has items, opened by a drop; Lot, Pass All, Lot All only on clicks', function ()
    local loot = require('modules.ui.loot');
    local lw = require('modules.ui.windows.loot');
    local net = require('modules.ui.net');
    local P = require('modules.ui.pkt');
    local wm = ui.wm;
    local realClicked = imgui.IsItemClicked;
    local clickId;
    local function find(slot, id)
        local b = {};
        for k = 1, 0x40 do b[k] = 0; end
        b[1], b[2] = 0xD2, 0x20;
        b[0x10 + 1], b[0x11 + 1] = id % 256, math.floor(id / 256);
        b[0x14 + 1] = slot;
        net.packet_in({ id = 0x0D2, data = P.bytes(b) });
    end
    local function gone(slot)
        local b = {};
        for k = 1, 0x38 do b[k] = 0; end
        b[1], b[2] = 0xD3, 0x1C;
        b[0x14 + 1], b[0x15 + 1] = slot, 3;
        net.packet_in({ id = 0x0D3, data = P.bytes(b) });
    end
    local ok, err = pcall(function ()
    imgui.IsItemClicked = function (b) return b == 0 and clickId ~= nil and _G.lastButton == clickId; end
    loot.reset();
    lw.V.open = false;
    S.loot_open = nil;
    packets = {};
    eq(require('modules.ui.hudlayout').name(wm.defs.loot), 'Treasure Pool', 'a HUD Layout element');
    frames(1); noErrors();
    eq(wm.hudInfo.loot.show, false, 'empty: not shown');
    find(0, 4112); find(1, 16465);
    eq(lw.V.open, true, 'a drop opens it');
    frames(2); noErrors();
    eq(wm.hudInfo.loot.show, true, 'shown');
    eq(wm.hudInfo.loot.h, lw.height() * wm.hudInfo.loot.s, 'as tall as its rows');
    eq(#packets, 0, 'nothing sent by itself');
    clickId = '##lootlot0'; frames(1); clickId = nil; frames(1); noErrors();
    eq(#packets, 1, 'one click, one lot');
    eq(packets[1].id, 0x041); eq(packets[1].data[5], 0, 'slot 0');
    clickId = '##lootpassall'; frames(1); clickId = nil; frames(1); noErrors();
    eq(#packets, 2, 'Pass All: the one not lotted');
    eq(packets[2].id, 0x042); eq(packets[2].data[5], 1, 'slot 1');
    find(3, 4112);
    clickId = '##lootlotall'; frames(1); clickId = nil; frames(1); noErrors();
    eq(#packets, 3, 'Lot All: the one not decided');
    eq(packets[3].id, 0x041); eq(packets[3].data[5], 3, 'slot 3');
    clickId = '##loothead'; frames(1); clickId = nil;
    eq(lw.V.open, false, 'the title folds it');
    -- Esc folds it too, once no framed window is left to close
    lw.V.open = true;
    for _, d in ipairs(wm.list) do if not d.hud and wm.isOpen(d.id) then wm.close(d.id); end end
    eq(wm.escape(), true, 'Esc taken');
    eq(lw.V.open, false, 'Esc folds it');
    -- a drop: a new ImGui window, so it is above the hotbars
    local gen = lw.V.gen;
    find(4, 4112);
    eq(lw.V.gen, gen + 1, 'drawn as a new window');
    eq(wm.defs.loot.imguiId(), 'loot' .. lw.V.gen);
    -- its home: under the minimap, right edges lined up; ten rows end above the inventory grid
    local s1 = wm.baseS * (S.scale or 1);
    local mst = wm.state('minimap');
    local mx, my = rawget(mst, 'x'), rawget(mst, 'y');
    mst.x, mst.y = nil, nil;
    local hx, hy = wm.hudHome(wm.defs.loot, s1, 1920, 1080);
    local nx, ny = wm.hudHome(wm.defs.minimap, s1, 1920, 1080);
    local nw, nh = wm.hudBox(wm.defs.minimap, s1);
    eq(hx + wm.hudBox(wm.defs.loot, s1), nx + nw, 'right edges lined up');
    eq(hy >= ny + nh, true, 'under the minimap');
    local tall = lw.HEAD + 10 * lw.ROW + lw.FOOT;
    local gx, gy = wm.hudHome(wm.defs.invgrid, s1, 1920, 1080);
    eq(hy + tall * s1 <= gy, true, 'ten rows above the inventory grid');
    mst.x, mst.y = mx, my;
    lw.V.open = false;
    gone(4);
    frames(1); noErrors();
    eq(wm.hudInfo.loot.show, true, 'folded: still a line');
    -- the setting off: a drop leaves it folded
    S.loot_open = false;
    find(2, 4112);
    eq(lw.V.open, false, 'not opened');
    -- emptied: gone, and folded for the next drop
    S.loot_open = nil;
    lw.V.open = true;
    gone(0); gone(1); gone(2); gone(3);
    lw.tick();
    eq(lw.V.open, false, 'folded');
    frames(1); noErrors();
    eq(wm.hudInfo.loot.show, false, 'not shown');
    eq(#packets, 3, 'no more sent');
    end);
    imgui.IsItemClicked = realClicked;
    loot.reset();
    lw.V.open, S.loot_open = false, nil;
    if not ok then error(err, 0); end
end);
test('party invite: XIHQ asks (Accept / Decline), Party Members too; answered, typed, zoned or replaced, it goes', function ()
    local pinvite = require('modules.ui.pinvite');
    local mw = require('modules.ui.windows.members');
    pinvite.pending = nil;
    eq(pinvite.enabled, true, 'on with the windows');
    local function invite(name, kind)
        local e = inbound(0x0DC, 0x20, { [4] = { 1001, 4 }, [8] = { 7, 2 }, [0x0B] = { kind or 0, 1 }, [0x0C] = { name } });
        pinvite.packet_in(e);
        eq(e.blocked, false, 'the game still sees it (its /join)');
    end
    invite('Petpal');
    eq(pinvite.text(), 'Petpal invites you to join a party.');
    eq(ui.wm.isOpen('pinvite'), true, 'XIHQ asks');
    ui.wm.open('members');
    frames(2); noErrors();
    -- Accept: /join, and it's gone
    eq(pinvite.accept(), true);
    eq(sent[#sent], '/join', 'joins');
    eq(pinvite.pending, nil); eq(ui.wm.isOpen('pinvite'), false, 'the box goes');
    eq(pinvite.accept(), false, 'nothing to answer');
    -- Decline
    invite('Petpal');
    eq(pinvite.decline(), true); eq(sent[#sent], '/decline', 'declines');
    eq(ui.wm.isOpen('pinvite'), false);
    -- /join typed: its answer going out takes it away
    invite('Petpal');
    local n = #sent;
    pinvite.packet_out({ id = 0x074, data = require('modules.ui.pkt').bytes({ 0x74, 0x04, 0, 0, 1, 0, 0, 0 }) });
    eq(pinvite.pending, nil, 'answered by hand'); eq(#sent, n, 'nothing more sent');
    -- zoned: gone
    invite('Petpal');
    pinvite.packet_in(inbound(0x00A, 0x10, {}));
    eq(pinvite.pending, nil, 'zoned');
    -- an alliance invite; a newer one replaces it
    invite('Leader', 5);
    eq(pinvite.text(), 'Leader invites your party to join an alliance.');
    invite('Other');
    eq(pinvite.pending.name, 'Other', 'the newest');
    frames(1); noErrors();
    -- the X only puts the box away: the invite waits in Party Members
    ui.wm.close('pinvite');
    eq(pinvite.pending ~= nil, true, 'still waiting');
    frames(1); noErrors();
    pinvite.decline();
    ui.wm.close('members');
    -- classic mode: no box
    pinvite.enabled = false;
    invite('Petpal');
    eq(ui.wm.isOpen('pinvite'), false, 'off: no box');
    pinvite.pending, pinvite.enabled = nil, true;
end);

test('hotbars: a spell or ability is tinted while your target is beyond its reach', function ()
    local rm = AshitaCore:GetResourceManager();
    local realSR, realAR = rm.GetSpellRange, rm.GetAbilityRange;
    local calls = 0;
    rm.GetSpellRange = function () calls = calls + 1; return 20.4; end
    rm.GetAbilityRange = function (_, id) if id == 1 then return 3.4; end return 18; end   -- Fast Blade: melee
    hotbar.reachCache = {};
    local cure = game.resolve({ kind = 'ma', id = 1, name = 'Cure' });
    eq(hotbar.outOfRange(cure, 30, 0), true, 'Cure at 30y: beyond 20.4y');
    eq(hotbar.outOfRange(cure, 18, 0), false, 'at 18y: in reach');
    eq(hotbar.outOfRange(cure, 21.5, 1.5), false, "within reach and the target's hitbox");
    eq(hotbar.outOfRange(cure, nil), false, 'no target: no tint');
    hotbar.outOfRange(cure, 40, 0);
    eq(calls, 1, 'the reach read once, then kept');
    local provoke = game.resolve({ kind = 'ja', id = 0x10, name = 'Provoke' });
    eq(hotbar.outOfRange(provoke, 25, 0), true, 'Provoke (18y) at 25y');
    eq(hotbar.outOfRange({ kind = 'ja', id = 0x23, name = 'Berserk', targets = 0x01 }, 25, 0), false, 'self only: never');
    eq(hotbar.outOfRange(game.resolve({ kind = 'ws', id = 1, name = 'Fast Blade' }), 25, 0), false, 'a melee weapon skill: not checked');
    rm.GetSpellRange = nil;
    hotbar.reachCache = {};
    eq(hotbar.outOfRange(cure, 30, 0), false, "Ashita can't tell: no tint");
    -- drawn with a target far off: no errors
    local realDist = game.targetDistance;
    game.targetDistance = function () return 30; end
    rm.GetSpellRange = function () return 20.4; end
    hotbar.reachCache = {};
    local hb = require('modules.ui.hotbars');
    local realJobs = hb.jobs;
    hb.jobs = function () return nil; end
    hotbar.put(1, 1, { kind = 'ma', id = 1, name = 'Cure' });
    ui.wm.open('hotbar1');
    frames(2);
    noErrors();
    hotbar.put(1, 1, nil);
    hb.jobs, game.targetDistance = realJobs, realDist;
    rm.GetSpellRange, rm.GetAbilityRange = realSR, realAR;
    hotbar.reachCache = {};
end);

test('XIHQ Configuration: every page and a search draw; a greyed row takes no click; Reset this page asks', function ()
    local xc = require('modules.ui.windows.xihqconfig');
    local reg = require('modules.ui.settingsreg');
    local realCtx, realClicked = xc.ctx, imgui.IsItemClicked;
    local cs = { ui = S, chat = { colors = {} }, camera = { rmb = true, lmb = false }, keys = {}, updates = {},
        others = {}, jump = {}, wiki = { site = 'classic' }, pad = {} };
    xc.ctx = { settings = cs, save = function () end };
    local ok, err = pcall(function ()
        -- every hand-drawn part the registry names is the window's
        for _, e in ipairs(reg.ENTRIES) do
            if type(e.draw) == 'string' then eq(type(xc.CUSTOM[e.draw]), 'function', 'drawn: ' .. e.draw); end
        end
        local pages = reg.visible(xc.env());
        for _, p in ipairs(pages) do
            xc.rowError = nil;
            xc.show(ui.wm, p.id);
            eq(xc.current().id, p.id, 'shown: ' .. p.id);
            frames(2);
            noErrors();
            eq(xc.rowError, nil, p.id);
        end
        -- searching: the rows found, drawn in place
        xc.V.find[1] = 'ring';
        _G.lastIds = {};
        frames(2);
        noErrors();
        eq(_G.lastIds['##xc_ui_target_ring'], true, 'a row found, to change there');
        eq(_G.lastIds['##xc_resetpage'], nil, 'no Reset while searching');
        xc.V.find[1] = '';
        -- a row that needs another: greyed, and a click doesn't change it
        xc.show(ui.wm, 'Camera');
        imgui.IsItemClicked = function (b) return b == 0 and _G.lastButton == '##xc_camera_lmb_free'; end
        frames(1);
        imgui.IsItemClicked = realClicked;
        eq(rawget(cs.camera, 'lmb_free'), nil, 'left button off: Only look around left as it was');
        cs.camera.lmb = true;
        imgui.IsItemClicked = function (b) return b == 0 and _G.lastButton == '##xc_camera_lmb_free'; end
        frames(1);
        imgui.IsItemClicked = realClicked;
        eq(rawget(cs.camera, 'lmb_free'), false, 'left button on: it changes');
        -- Reset this page asks first
        _G.lastIds = {};
        frames(1);
        eq(_G.lastIds['##xc_resetpage'], true, 'Reset this page');
        imgui.IsItemClicked = function (b) return b == 0 and _G.lastButton == '##xc_resetpage'; end
        frames(1);
        imgui.IsItemClicked = realClicked;
        eq(W.menu ~= nil and W.menu.title:find('Reset', 1, true) ~= nil, true, 'asked');
        W.menu.items[1][2]();
        W.menu = nil;
        eq(cs.camera.lmb_free, true, 'back to its default');
        -- the category list: a category opens at its first page
        imgui.IsItemClicked = function (b) return b == 0 and _G.lastButton == '##xcc_chat'; end
        frames(1);
        imgui.IsItemClicked = realClicked;
        eq(xc.current().id, 'chat.window', 'Chat opens at Chat Window');
        -- a pad's shoulders: the next and previous page, round the ends
        xc.step(1);
        eq(xc.current().id, 'chat.text', 'next page');
        xc.go('general.xihq');
        xc.step(-1);
        local vis = reg.visible(xc.env());
        eq(xc.current().id, vis[#vis].id, 'back round to the last');
        eq(reg.find('Controller'), 'controller.main', "the pad's way in");
    end);
    imgui.IsItemClicked = realClicked;
    xc.V.find[1] = '';
    ui.wm.close('xihqconfig');
    xc.ctx = realCtx;
    W.menu = nil;
    if not ok then error(err, 0); end
end);

test("the cross hotbar's home is hotbar 1's (bottoms level, centred), the WXHB over its ends; a place set in HUD Layout stands", function ()
    local wm = require('modules.ui.wm');
    local cb = require('modules.ui.windows.crossbar');
    if not wm.defs.hotbar1 then for _, d in ipairs(require('modules.ui.windows.hotbar').defs()) do wm.register(d); end end
    cb.register(wm);
    local s1 = wm.baseS or 1;
    local none = function () return {}; end
    local hx, hy = wm.hudHome(wm.defs.hotbar1, s1, 1920, 1080, none);
    local hw, hh = wm.hudBox(wm.defs.hotbar1, s1);
    local cx, cy = wm.hudHome(wm.defs.crossbar, s1, 1920, 1080, none);
    local cw, ch = wm.hudBox(wm.defs.crossbar, s1);
    eq(math.abs((cy + ch) - (hy + hh)) <= 1, true, 'bottoms level');
    eq(math.abs((cx + cw / 2) - (hx + hw / 2)) <= 1, true, 'centred on it');
    -- the bar as XIV draws it: squat diamonds (three slots across, the top and bottom slots stacked close), the
    -- halves close to the middle line
    eq(cb.DH < cb.DIAMOND, true, 'squat'); eq(2 * cb.KY >= cb.SIZE, true, "top and bottom don't overlap");
    eq(2 * cb.KY - cb.SIZE <= 12, true, 'and sit close'); eq(cb.MID <= 30, true, 'the halves close to the middle');
    local ux, uy = cb.slotAt(1); local dx, dy = cb.slotAt(3); local lx0 = cb.slotAt(4); local rx0 = cb.slotAt(2);
    eq(ux, dx); eq(dy - uy, 2 * cb.KY); eq(rx0 - lx0, 2 * cb.K, 'left and right a slot and a gap out');
    -- the WXHB: part of the bar to start (its box grows by them, not in HUD Layout)
    local xbar = require('modules.pad.xbar');
    local xS0 = xbar.S; xbar.S = {};
    eq(cb.wxApart(), false, 'part of the bar to start');
    eq(wm.defs.crossbar_wxl.docked, true, 'not an element of its own');
    eq(wm.defs.crossbar_wxl.visible(), false, 'never drawn on its own');
    local tallW, tall = cb.box();
    eq(math.abs(ch - tall * s1) <= 1, true, 'the HUD box holds them');
    -- where XIV has them, from the bar's top-left (unscaled): beyond its ends, raised to just over its slots
    local barW = 2 * (2 * cb.DIAMOND + cb.PAIR) + cb.MID;
    local wl, wtop = cb.wxAt('LL'); local wr = cb.wxAt('RR'); local ww = cb.wxWidth();
    eq(wl + ww / 2, -cb.WX_OUT, "the left one's middle just past the bar's left end");
    eq(wr + ww / 2, barW + cb.WX_OUT, "the right one's just past its right");
    eq(wtop + cb.DH, cb.LABEL_H - cb.WX_GAP, "their bottoms just over the bar's slots");
    eq(ww, cb.DIAMOND, 'one diamond (face buttons only, to start)');
    eq(tallW, barW + 2 * (cb.WX_OUT + ww / 2), 'the box wide enough for them');
    eq(cb.wxTop(), -wtop, 'and tall enough');
    xbar.S.xb_wx_apart = true;
    eq(wm.defs.crossbar_wxl.docked, false, 'apart: its own'); eq(cb.wxTop(), 0); eq(cb.wxSide(), 0);
    eq(select(1, cb.box()), barW, "apart: the bar's box without them");
    cx, cy = wm.hudHome(wm.defs.crossbar, s1, 1920, 1080, none);
    cw, ch = wm.hudBox(wm.defs.crossbar, s1);
    -- apart, at home in the same places
    local lx, ly = wm.hudHome(wm.defs.crossbar_wxl, s1, 1920, 1080, none);
    local lw, lh = wm.hudBox(wm.defs.crossbar_wxl, s1);
    local rx = wm.hudHome(wm.defs.crossbar_wxr, s1, 1920, 1080, none);
    local rw = wm.hudBox(wm.defs.crossbar_wxr, s1);
    eq(math.abs((lx + lw / 2) - (cx - cb.WX_OUT * s1)) <= 1, true, 'apart: the left one beyond the left end');
    eq(math.abs((rx + rw / 2) - (cx + cw + cb.WX_OUT * s1)) <= 1, true, 'the right one beyond the right');
    eq(math.abs((ly + lh) - (cy + (cb.LABEL_H - cb.WX_GAP) * s1)) <= 1, true, "just over the bar's slots");
    local placed = function (id) if id == 'crossbar' then return { x = 300, y = 200 }; end return {}; end
    local px = wm.hudHome(wm.defs.crossbar_wxl, s1, 1920, 1080, placed);
    eq(math.abs((px + lw / 2) - (300 - cb.WX_OUT * s1)) <= 1, true, 'the WXHB follows a moved bar');
    xbar.S = xS0;
end);

test("settings with the pad: B steps from a setting to its page, to its category, then lets the window close; Gamepad Buttons is under Controller", function ()
    local cfg = require('modules.ui.windows.xihqconfig');
    local nav = require('modules.pad.nav');
    local reg = require('modules.ui.settingsreg');
    local page;
    for _, p in ipairs(reg.PAGES) do if p.id == 'input.pad' then page = p; end end
    eq(page.cat, 'controller', 'with the other pad settings');
    cfg.go('controller.main');
    eq(cfg.padBack('##xc_xb_mode'), true); eq(nav.focusTo, '##xcp_controller.main', 'a setting: its page');
    eq(cfg.padBack('##xcp_controller.main'), true); eq(nav.focusTo, '##xcc_controller', 'a page: its category');
    eq(cfg.padBack('##xcc_controller'), false, 'a category: the window closes');
    cfg.go('input.camera');
    nav.focusTo = nil;
    eq(cfg.padBack('##xc_something'), true); eq(nav.focusTo, '##xcp_input.camera');
    nav.focusTo = nil;
    eq(cfg.def.padBack ~= nil, true, "the window's B");
end);

test('System menu: as tall as its entries; on a short screen the wheel scrolls them', function ()
    local system = require('modules.ui.windows.system');
    local n = #system.items();
    eq(system.height(), n * system.ROW + 2 * system.EDGE + 58, 'one row per entry');
    eq(system.def.h, system.height(), 'the window is sized to fit every entry');
    -- the old fixed height held 8 rows: a 9th (or more) now fits as well
    eq(system.def.h >= n * system.ROW + 66, true, 'no entry cut off');

    local realHov, realWheel = system.hovered, system.wheel;
    local hov, turn = true, 0;
    system.hovered = function () return hov; end
    system.wheel = function () return turn; end
    local ok, err = pcall(function ()
        local fullH = n * system.ROW + 2 * system.EDGE;
        -- every row fits: the wheel does nothing
        system.top = 0; turn = -1;
        system.def.draw({ x = 0, y = 0, w = 328, h = fullH, s = 1 });
        eq(system.top, 0, 'nothing to scroll');
        -- a short screen: down a notch, a row
        system.def.draw({ x = 0, y = 0, w = 328, h = 4 * system.ROW, s = 1 });
        eq(system.top, system.ROW, 'scrolled down a row');
        -- not past the last row
        turn = -50;
        system.def.draw({ x = 0, y = 0, w = 328, h = 4 * system.ROW, s = 1 });
        eq(system.top, fullH - 4 * system.ROW, 'stops at the end');
        -- the mouse elsewhere: the wheel isn't the menu's
        hov, turn = false, 50;
        system.def.draw({ x = 0, y = 0, w = 328, h = 4 * system.ROW, s = 1 });
        eq(system.top, fullH - 4 * system.ROW, 'not over it: left alone');
        -- back up, not past the top
        hov = true;
        system.def.draw({ x = 0, y = 0, w = 328, h = 4 * system.ROW, s = 1 });
        eq(system.top, 0, 'stops at the top');
        -- opened again: from the top
        system.top = 60; system.def.onOpen(); eq(system.top, 0, 'opens at the top');
    end);
    system.hovered, system.wheel, system.top = realHov, realWheel, 0;
    if not ok then error(err, 0); end
end);

test("a character's settings with Use Confirm keybind on: Enter is Confirm's at once (keys rebuilt after the window settings)", function ()
    local ffi = require('ffi');
    local fired = {};
    local realOwn, realAct, realBy = keys.ownActive, keys.onAction, keys.bypass;
    keys.ownActive = ui.owns;
    keys.onAction = function (id) fired[#fired + 1] = id; end
    keys.bypass = function () return false; end
    local S = ui.S;
    local wasC = rawget(S, 'confirm_target');
    local function poll(list)
        local buf = ffi.new('uint8_t[256]');
        for _, k in ipairs(list) do buf[k] = 0x80; end
        keys.key_state({ data_raw = buf });
    end
    -- the keys built from the settings before (the login screen's: off)
    S.confirm_target = false;
    keys.rebuild();
    -- the character's: on; the window settings switch after the keys did
    S.confirm_target = true;
    ui.settingsChanged(S);
    poll({ 0x1C }); poll({});
    eq(fired[1], 'confirm', "Enter fires Confirm (it acts on the target)");
    S.confirm_target = wasC;
    ui.settingsChanged(S);
    keys.ownActive, keys.onAction, keys.bypass = realOwn, realAct, realBy;
    keys.rebuild();
end);

test("XIHQ Configuration shows and changes the settings in use: the character's after login, not the login screen's", function ()
    local config = require('modules.config');
    local xc = require('modules.ui.windows.xihqconfig');
    local wasCtx = xc.ctx;
    local loginScreen = { ui = { confirm_target = false }, chat = { open_enter = true } };
    local character = { ui = { confirm_target = false }, chat = { open_enter = true } };
    local xui = { settings = loginScreen };   -- XIHQ loaded at the login screen (a game start)
    xc.ctx = config.liveCtx(xui, function () end, nil);
    eq(xc.ctx.settings, loginScreen, 'before login: the login screen\'s');
    xui.settings = character;                 -- logged in: Ashita switched to the character's
    eq(xc.ctx.settings, character, "after: the character's");
    eq(xc.env().S, character, "the registry's settings too");
    -- "Use Confirm keybind" and "Enter starts typing" as the window sets them
    xc.env().S.ui.confirm_target = true;
    xc.env().S.chat.open_enter = false;
    eq(character.ui.confirm_target, true, "Use Confirm keybind on: the character's");
    eq(character.chat.open_enter, false, "Enter starts typing off: the character's");
    eq(loginScreen.ui.confirm_target, false, "the login screen's untouched");
    xc.ctx = wasCtx;
end);

test("the pad in XIHQ Configuration, ImGui's own focus never landing: A on each category goes in (its pages, or a lone page's settings), A on a page into its settings, the D-pad stays in that level; B back one level at a time. HUD & Windows > XIV Look", function ()
    local nav = require('modules.pad.nav');
    local W = require('modules.ui.widgets');
    local reg = require('modules.ui.settingsreg');
    local pos = { 0, 0 };
    local realSet, realGet, realWF = imgui.SetCursorScreenPos, imgui.GetCursorScreenPos, imgui.IsWindowFocused;
    local realBegin, realEnd = imgui.Begin, imgui.End;
    local wins = {};   -- (the window being drawn: only XIHQ Configuration has the focus)
    imgui.Begin = function (name, ...) wins[#wins + 1] = tostring(name); return realBegin(name, ...); end
    imgui.End = function (...) table.remove(wins); return realEnd(...); end
    imgui.SetCursorScreenPos = function (p, ...) pos = { p[1] or p.x, p[2] or p.y }; return realSet(p, ...); end
    imgui.GetCursorScreenPos = function () return pos[1], pos[2]; end
    imgui.IsWindowFocused = function () return (wins[#wins] or ''):find('xihqconfig', 1, true) ~= nil; end
    local sysIo, sysNow = nav.sys.io, nav.sys.now;
    nav.sys.io = function () return { ConfigFlags = 0, BackendFlags = 0, AddKeyEvent = function () end, AddKeyAnalogEvent = function () end }; end
    local t = 1000;
    nav.sys.now = function () return t; end
    local xc = require('modules.ui.windows.xihqconfig');
    local realCtx = xc.ctx;
    xc.ctx = { settings = { ui = {}, chat = { colors = {} }, camera = {}, pad = {}, wiki = {} }, save = function () end };
    nav.shim();
    ui.wm.open('xihqconfig');
    nav.go('xihqconfig');
    frames(2);
    local function press(k)
        t = t + 1;
        nav.frame({ [k] = true }, {}, { [k] = true }, {}); frames(1);
        nav.frame({}, {}, {}, { [k] = true }); frames(1);
    end
    local function scope(id) for _, it in ipairs(nav.items) do if it.id == id then return it.scope; end end end
    local function downTo(id)
        for _ = 1, 40 do if nav.cur == id then return true; end press('down'); end
        return nav.cur == id;
    end
    press('down');
    local ok, err = pcall(function ()
        local seen = 0;
        for _, c in ipairs(reg.CATEGORIES or {}) do
            local cid = '##xcc_' .. c.id;
            if downTo(cid) then
                seen = seen + 1;
                press('a');
                local into = nav.cur;
                eq(into ~= cid and into ~= '##xc_mode_pad', true, c.id .. ': A goes in, not ' .. tostring(into));
                if into:match('^##xcp_') then
                    eq(scope(into), 'xc_cat', c.id .. ': its pages (in the list)');
                    press('a');
                    eq(scope(nav.cur), 'xc_page', c.id .. ': A on a page: its settings, not ' .. tostring(nav.cur));
                    press('down');
                    eq(scope(nav.cur), 'xc_page', c.id .. ': the D-pad stays in the page');
                    for _ = 1, 30 do press('down'); end
                    eq(scope(nav.cur), 'xc_page', c.id .. ': down past the last setting: stays (not the top)');
                    for _ = 1, 30 do press('up'); end
                    eq(scope(nav.cur), 'xc_page', c.id .. ': up past the first: stays');
                    press('b'); eq(nav.cur, into, c.id .. ': B: back to the page in the list');
                else
                    eq(scope(into), 'xc_page', c.id .. ': a lone page: its settings, not ' .. tostring(into));
                end
                press('b'); eq(nav.cur, cid, c.id .. ': B: back to the category');
            end
        end
        eq(seen >= 5, true, 'walked the categories: ' .. seen);
        -- the reported case
        eq(downTo('##xcc_hud') or (function () press('up'); for _ = 1, 20 do if nav.cur == '##xcc_hud' then return true; end press('up'); end end)(), true, 'HUD & Windows');
        press('a'); eq(scope(nav.cur), 'xc_cat', 'into its pages');
        -- open, up / down walk the list in order: the category, each of its pages, the next category, and back
        local list = {};
        for _, it in ipairs(nav.items) do if it.scope == 'xc_cat' and it.id ~= '##xc_mode_pad' and it.id ~= '##xc_mode_mouse' then list[#list + 1] = it.id; end end
        local hudAt;
        for i, id in ipairs(list) do if id == '##xcc_hud' then hudAt = i; end end
        eq(hudAt ~= nil and list[hudAt + 1] ~= nil and list[hudAt + 1]:match('^##xcp_hud%.') ~= nil, true, 'its pages listed under it');
        press('up'); eq(nav.cur, '##xcc_hud', 'up from its first page: the category');
        local walked = {};
        for i = hudAt + 1, #list do
            press('down'); walked[#walked + 1] = nav.cur;
            eq(nav.cur, list[i], 'down: ' .. list[i] .. ', in order');
            if not list[i]:match('^##xcp_hud%.') then break; end
        end
        eq(#walked >= 3, true, 'through its pages to the next category');
        for i = #walked - 1, 1, -1 do press('up'); eq(nav.cur, walked[i], 'up: back the same way'); end
        press('up'); eq(nav.cur, '##xcc_hud');
        press('down');
        eq(downTo('##xcp_hud.look') or (function () for _ = 1, 10 do press('up'); if nav.cur == '##xcp_hud.look' then return true; end end end)(), true, 'down / up to XIV Look');
        press('a');
        eq(scope(nav.cur), 'xc_page', 'A on XIV Look: into its settings'); eq(tostring(nav.cur):find('xiv_look') ~= nil, true, "XIV's look: " .. tostring(nav.cur));
        press('down'); eq(scope(nav.cur), 'xc_page', 'down: the next setting, not the top of the window');
        press('b'); eq(nav.cur, '##xcp_hud.look', 'B: XIV Look in the list');
        press('b'); eq(nav.cur, '##xcc_hud', 'B: HUD & Windows');
    end);
    nav.unshim();
    nav.leave(); nav.away();
    nav.sys.io, nav.sys.now = sysIo, sysNow;
    imgui.SetCursorScreenPos, imgui.GetCursorScreenPos, imgui.IsWindowFocused = realSet, realGet, realWF;
    imgui.Begin, imgui.End = realBegin, realEnd;
    xc.ctx = realCtx;
    ui.wm.close('xihqconfig');
    frames(1);
    if not ok then error(err, 0); end
    noErrors();
end);


test("a monster's Treasure Casket (an event on a chest in the field): XIHQ's windows stay up; other events hide them", function ()
    local gs = require('lib.gamestate');
    local ed = require('lib.eventdata');
    local wasE, wasN, wasActor = gs.event, ui.entityName, ed.actor;
    local names = { [0x3A1] = 'Treasure Casket', [0x2F0] = 'Excenmille', [0x3A2] = 'Treasure Chest' };
    ui.entityName = function (i) return names[i]; end
    gs.event = function () return false; end
    local up = ui.shown();
    eq(up, true, 'the windows up outside events (the test\'s world)');
    -- the event starts: 0x034 from the server, ActIndex at 0x28 (here the casket's index 0x3A1)
    local function start(id, at, idx)
        local d = { ('\0'):rep(0x70) };
        d = d[1]:sub(1, at) .. string.char(idx % 256, math.floor(idx / 256)) .. d[1]:sub(at + 3);
        ed.packet_in({ id = id, data = d });
    end
    start(0x034, 0x28, 0x3A1);
    eq(ed.actor, 0x3A1, 'the event\'s entity noted (0x034)');
    gs.event = function () return true; end
    eq(ui.fieldEvent(), true, 'a Treasure Casket\'s event');
    eq(ui.shown(), true, 'opening a casket: the windows stay up');
    start(0x032, 0x08, 0x3A2);
    eq(ed.actor, 0x3A2, '0x032: ActIndex at 0x08');
    eq(ui.shown(), true, 'a Treasure Chest: up');
    -- talking to someone: the event hides them, as before
    start(0x033, 0x08, 0x2F0);
    eq(ed.actor, 0x2F0, '0x033: ActIndex at 0x08');
    eq(ui.fieldEvent(), false, 'an NPC\'s event');
    eq(ui.shown(), false, 'an NPC\'s event: hidden');
    -- "Hide during events" off: up in every event
    ui.S.hide_in_events = false;
    eq(ui.shown(), true, 'setting off: up');
    ui.S.hide_in_events = nil;
    -- no entity known (no packet yet): an event as ever
    ed.actor = nil;
    eq(ui.shown(), false, 'no entity: hidden');
    gs.event, ui.entityName, ed.actor = wasE, wasN, wasActor;
end);

test('the Unsupported Menu Reporter: a glowing dot on the System button and beside its entry in every System list while any wait', function ()
    local gap = require('modules.ui.menugap');
    local mm = require('modules.ui.windows.mainmenu');
    local sys = require('modules.ui.windows.system');
    local pm = require('modules.ui.windows.padmenu');
    local NAME = 'Unsupported Menu Reporter';
    local wasP, wasL = gap.pending, gap.loaded;
    gap.pending, gap.loaded = {}, true;
    local b; for _, x in ipairs(mm.BUTTONS) do if x.id == 'system' then b = x; end end
    local function hudItem() for _, it in ipairs(mm.items(b)) do if it[1]:sub(1, #NAME) == NAME then return it; end end end
    local function sysItem() for _, it in ipairs(sys.items()) do if it[1] == NAME then return it; end end end
    local function padItem()
        for _, c in ipairs(pm.cats()) do
            if c.id == 'system' then for _, e in ipairs(c.entries) do if e.label == NAME then return e; end end end
        end
    end
    eq(hudItem() ~= nil and sysItem() ~= nil and padItem() ~= nil, true, 'the entry in all three, renamed');
    eq(pm.DESC[NAME] ~= nil, true, 'described for the pad');
    local c = W.DOT_COL;
    eq(c[2] > 0.85 and c[1] < 0.5 and c[3] < 0.6, true, 'the dot glows green, not yellow');
    local drawn = {};
    local real = W.glowDot;
    W.glowDot = function (_, cx, cy, r) drawn[#drawn + 1] = { cx, cy, r }; return real(_, cx, cy, r); end
    local dl = imgui.GetWindowDrawList();
    eq(W.dotOn(hudItem()) or W.dotOn(sysItem()) or W.dotOn(padItem()), false, 'none waiting: no dot beside it');
    eq(mm.badge(dl, 100, 200, 1), false, 'nor on the button');
    gap.pending = { { menu = 'equip', zone = 102, zoneName = '', version = '?', profile = '?', input = 'none', include = true } };
    eq(W.dotOn(hudItem()) and W.dotOn(sysItem()) and W.dotOn(padItem()), true, 'one waiting: the dot beside it in each list');
    eq(mm.badge(dl, 100, 200, 1), true, 'and on the button');
    eq(drawn[1][1] < 100 + 8 and drawn[1][2] < 200 + 8, true, 'in its upper left');
    -- drawn: the HUD list open, the Esc System menu, the pad's Main Menu at the entry
    drawn = {};
    mm.press(b, 100, 900, 6);
    frames(1); noErrors();
    W.closeMenu();
    ui.wm.open('system'); frames(1); noErrors(); ui.wm.close('system');
    eq(#drawn >= 2, true, 'drawn beside the entry (the HUD list, the System menu)');
    gap.pending = {};
    eq(mm.badge(dl, 100, 200, 1), false, 'reviewed: gone from the button');
    eq(W.dotOn(sysItem()), false, 'and from beside the entry');
    W.glowDot = real;
    gap.pending, gap.loaded = wasP, wasL;
end);

test('an unsupported menu\'s capture: none of XIHQ drawn for its frames (the game\'s menu in the picture), the windows kept open', function ()
    local gap = require('modules.ui.menugap');
    local wm = ui.wm;
    local was = wm.isOpen('menuicons');
    wm.open('menuicons');
    _G.lastIds = {};
    frames(1); noErrors();
    eq(_G.lastIds['##mmsystem'], true, 'drawn');
    gap.shooting = { rec = { menu = 'blklist' }, frames = 2, asked = false, at = 0 };
    eq(gap.capturing(), true, 'a capture under way');
    _G.lastIds = {};
    frames(1); noErrors();
    eq(_G.lastIds['##mmsystem'], nil, 'capturing: not drawn');
    eq(wm.isOpen('menuicons'), true, 'still open');
    gap.shooting = nil;
    _G.lastIds = {};
    frames(1); noErrors();
    eq(_G.lastIds['##mmsystem'], true, 'taken: drawn again');
    if not was then wm.close('menuicons'); end
end);

test('every HUD element and window is drawn on the screen: a place stored off it, a smaller screen', function ()
    local wm = ui.wm;
    local realIO = imgui.GetIO;
    local io = { DisplaySize = { x = 1280, y = 720 }, WantCaptureMouse = false, WantTextInput = false };
    local theme = require('modules.ui.theme');
    local party, items = wm.state('party'), wm.state('inventory');
    local keep = { party.x, party.y, party.open, items.x, items.y, items.open, S.placed_sw, S.placed_sh };
    local ok, err = pcall(function ()
        rawset(imgui, 'GetIO', function () return io; end);
        -- stored at 4K by another client (no screen to go from yet): drawn on this one, the place left as it is
        party.x, party.y, party.open = 3200, 1900, true;
        S.placed_sw, S.placed_sh = nil, nil;
        frames(1);
        noErrors();
        local i = wm.hudInfo.party;
        eq(i.x >= 0 and i.y >= 0 and i.x + i.w <= 1280 and i.y + i.h <= 720, true,
            ('the party list on the 1280x720 screen (%d,%d)'):format(i.x, i.y));
        -- a window placed off a 1024x768 screen: moved onto it
        io.DisplaySize = { x = 1024, y = 768 };
        items.x, items.y, items.open = 1500, 1000, true;
        frames(2);
        noErrors();
        local d = wm.defs.inventory;
        local w = (rawget(items, 'w') or d.w) * theme.s;
        eq(items.x + math.min(w, 1024) <= 1024 and items.y >= 0 and items.y < 768, true,
            ('the window on the 1024x768 screen (%d,%d)'):format(items.x, items.y));
        -- the screen gets smaller: the HUD placed by its anchor, on the screen
        io.DisplaySize = { x = 1920, y = 1080 };
        party.x, party.y = 1700, 900;
        frames(1);
        io.DisplaySize = { x = 1280, y = 720 };
        frames(1);
        noErrors();
        i = wm.hudInfo.party;
        eq(i.x + i.w <= 1280 and i.y + i.h <= 720, true, 'after the change too');
    end);
    rawset(imgui, 'GetIO', realIO);
    party.x, party.y, party.open, items.x, items.y, items.open, S.placed_sw, S.placed_sh =
        keep[1], keep[2], keep[3], keep[4], keep[5], keep[6], keep[7], keep[8];
    frames(1);
    if not ok then error(err, 0); end
end);

test('the inventory grid goes with the Main Menu: a place stored for it is never used, at 1280x720 and 1024x768', function ()
    local wm = ui.wm;
    local realIO = imgui.GetIO;
    local io = { DisplaySize = { x = 1280, y = 720 }, WantCaptureMouse = false, WantTextInput = false };
    local g, m = wm.state('invgrid'), wm.state('menuicons');
    local keep = { g.x, g.y, g.size, g.open, m.x, m.y, m.size, m.open, S.placed_sw, S.placed_sh, S.placed_base, S.placed_scale };
    local ok, err = pcall(function ()
        rawset(imgui, 'GetIO', function () return io; end);
        g.open, m.open = true, true;
        m.x, m.y, m.size = nil, nil, nil;
        local function check(what)
            frames(1);
            noErrors();
            local gi, mi = wm.hudInfo.invgrid, wm.hudInfo.menuicons;
            local sw, sh = io.DisplaySize.x, io.DisplaySize.y;
            eq(gi.x >= 0 and gi.y >= 0 and gi.x + gi.w <= sw and gi.y + gi.h <= sh, true,
                ('%s: the grid on the %dx%d screen (%d,%d)'):format(what, sw, sh, gi.x, gi.y));
            eq(math.abs((gi.x + gi.w) - (mi.x + mi.w)) <= 1, true, what .. ': right edges lined up');
            eq(gi.y + gi.h <= mi.y and mi.y - (gi.y + gi.h) <= 30 * gi.s, true,
                ('%s: just over the menu (grid bottom %d, menu top %d)'):format(what, gi.y + gi.h, mi.y));
            eq(gi.s, mi.s, what .. ': at the menu\'s size');
        end
        -- Petpal's: a place stored at a bigger screen (mid-screen here), its own size too
        g.x, g.y, g.size = 688, 310, 1.4;
        S.placed_sw, S.placed_sh = 2560, 1440;
        check('1280x720, a stored place');
        eq(rawget(g, 'x'), 688, 'nothing written for it');
        io.DisplaySize = { x = 1024, y = 768 };
        check('1024x768');
        -- the menu moved (HUD Layout) and sized: the grid with it
        m.x, m.y, m.size = 200, 400, 1.25;
        check('the menu placed');
        -- the screen gets smaller: the menu kept on it by reanchor, the grid still over it
        io.DisplaySize = { x = 1920, y = 1080 };
        m.x, m.y = 1500, 950;
        frames(1);
        io.DisplaySize = { x = 1280, y = 720 };
        check('after a resolution change');
        eq(wm.defs.invgrid.follows and wm.defs.invgrid.inPlaceOf.id, 'menuicons', 'follows the menu');
    end);
    rawset(imgui, 'GetIO', realIO);
    g.x, g.y, g.size, g.open, m.x, m.y, m.size, m.open, S.placed_sw, S.placed_sh, S.placed_base, S.placed_scale =
        keep[1], keep[2], keep[3], keep[4], keep[5], keep[6], keep[7], keep[8], keep[9], keep[10], keep[11], keep[12];
    frames(1);
    if not ok then error(err, 0); end
end);

return results;
