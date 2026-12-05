--[[
* xifui - chat. Takes every line the game would put in its log, shows it in a tabbed window of our own,
* and gives you an input line with a remembered channel, history and name completion.
--]]

require('common');
local imgui     = require('imgui');
local json      = require('json');
local channels  = require('modules.chat.channels');
local parse     = require('modules.chat.parse');
local layout    = require('modules.chat.layout');
local Store     = require('modules.chat.store');
local compose   = require('modules.chat.compose');
local enc       = require('lib.encoding');
local gamestate = require('lib.gamestate');

local M = {};

-- Tabs you start with.
local DEFAULT_TABS = {
    { name = 'General', channels = { 'say', 'shout', 'yell', 'tell', 'party', 'linkshell1', 'linkshell2', 'unity',
                                     'assist', 'emote', 'npc', 'system', 'echo' } },
    { name = 'Battle',  channels = { 'battle' } },
    { name = 'Party',   channels = { 'party', 'tell' } },
    { name = 'LS',      channels = { 'linkshell1', 'linkshell2' } },
    { name = 'Tells',   channels = { 'tell' } },
};
M.DEFAULT_TABS = DEFAULT_TABS;

-- NPC dialogue modes: the game waits on these during events, so by default they stay in its log too.
local NPC_MODES = { [142] = true, [144] = true, [150] = true, [151] = true, [190] = true };

local S;                      -- this module's settings (the chat table of the add-on's settings)
local save;                   -- saves the add-on's settings
local C = {
    store      = nil,
    input      = { '' },
    history    = {},
    histPos    = 0,
    state      = { channel = 'say' },
    typing     = false,
    openWith   = nil,         -- text to open the input line with, next frame
    setText    = nil,         -- text the input callback puts in the line
    names      = {},          -- recent senders, newest first (for Tab completion)
    complete   = nil,         -- { matches, k } while Tab cycles through names
    lastLineAt = 0,
    hoverLine  = nil,
    ctxLine    = nil,
    selectTab  = nil,
    font       = nil,
    fontFile   = nil,
    colorCache = {},
    log        = nil,         -- open chat log file
    logDay     = nil,
    notice     = nil,         -- { text, until }
};
M.C = C;

-- ---------------------------------------------------------------- helpers

local function now() return os.clock(); end

local function chatManager() return AshitaCore:GetChatManager(); end

local function notice(text)
    C.notice = { text = text, ['until'] = now() + 4 };
end

local function loadTabs()
    local defs;
    if S.tabs_json and S.tabs_json ~= '' then
        local ok, t = pcall(json.decode, S.tabs_json);
        if ok and type(t) == 'table' and #t > 0 then defs = t; end
    end
    defs = defs or DEFAULT_TABS;
    C.store.tabs = {};
    for _, d in ipairs(defs) do C.store:addTab(d); end
end

local function saveTabs()
    S.tabs_json = json.encode(C.store:tabDefs());
    save();
end
M.saveTabs = saveTabs;

local function rememberName(name)
    if not name or name == '' then return; end
    for k, n in ipairs(C.names) do
        if n == name then table.remove(C.names, k); break; end
    end
    table.insert(C.names, 1, name);
    if #C.names > 60 then C.names[#C.names] = nil; end
end

local function partyNames()
    local out = {};
    local party = AshitaCore:GetMemoryManager():GetParty();
    if not party then return out; end
    for k = 0, 17 do
        if party:GetMemberIsActive(k) == 1 then
            local n = party:GetMemberName(k);
            if n and n ~= '' then out[#out + 1] = n; end
        end
    end
    return out;
end

-- Chat log file: Ashita\chatlogs\xifui\<character>\YYYY-MM-DD.txt
local function writeLog(line)
    if not S.log_to_file then
        if C.log then C.log:close(); C.log = nil; end
        return;
    end
    local day = os.date('%Y-%m-%d', line.time);
    if C.log == nil or C.logDay ~= day then
        if C.log then C.log:close(); end
        local who = gamestate.playerName();
        if who == '' then who = 'unknown'; end
        local dir = ('%schatlogs\\xifui\\%s'):fmt(AshitaCore:GetInstallPath(), who);
        ashita.fs.create_dir(dir);
        C.log = io.open(('%s\\%s.txt'):fmt(dir, day), 'a');
        C.logDay = day;
    end
    if C.log then
        C.log:write(('[%s] [%s] %s\n'):fmt(os.date('%H:%M:%S', line.time), channels.info[line.channel].label,
            (line.plain:gsub('\n', ' / '))));
        C.log:flush();
    end
end

-- ---------------------------------------------------------------- lines

---Adds a parsed line to the history (also used for our own notes).
local function addLine(line)
    line = C.store:add(line);
    if line.sender and not line.self then
        rememberName(line.sender);
        if line.channel == 'tell' then C.state.lastTell = line.sender; end
    end
    C.lastLineAt = now();
    writeLog(line);
    return line;
end

---text_in: every line the game is about to put in its log.
function M.text_in(e)
    if not S.enabled then return; end
    if e.blocked then return; end   -- another add-on filtered it out

    local mode = bit.band(e.mode_modified, 0xFF);
    local raw = S.use_original and e.message or e.message_modified;
    if raw == nil or raw == '' then return; end

    local ok, expanded = pcall(function () return chatManager():ParseAutoTranslate(raw, true); end);
    if ok and type(expanded) == 'string' then raw = expanded; end

    local segs, plain = parse.parse(raw, enc.sjis_to_utf8);
    if #segs > 0 then
        addLine({ time = os.time(), mode = mode, segs = segs, plain = plain, indent = e.indent });
    end

    if S.hide_native and not (S.native_npc and NPC_MODES[mode]) then
        e.blocked = true;
    end
end

-- ---------------------------------------------------------------- input

---True when it's safe to take a key press to open the input line.
local function canOpen()
    if not S.enabled or C.typing then return false; end
    if not gamestate.loggedIn() or gamestate.event() then return false; end
    if gamestate.menu() ~= '' then return false; end
    local cm = chatManager();
    if cm and cm:IsInputOpen() then return false; end
    return true;
end

function M.open(text)
    C.openWith = text or '';
end

local VK_RETURN, VK_SPACE, VK_OEM_2, VK_DIVIDE = 0x0D, 0x20, 0xBF, 0x6F;

local ffi = require('ffi');
pcall(ffi.cdef, 'short GetKeyState(int nVirtKey);');
local function down(vk) return bit.band(ffi.C.GetKeyState(vk), 0x8000) ~= 0; end

---key: window key messages. Opens the input line on Space, / or Enter.
function M.key(e)
    if not S.enabled then return; end
    local lp = e.lparam or 0;
    local released = bit.band(lp, 0x80000000) ~= 0;
    local repeated = bit.band(lp, 0x40000000) ~= 0;
    if released or repeated or C.typing or C.openWith then return; end

    local vk = e.wparam;
    local which;
    if vk == VK_SPACE and S.open_space then which = '';
    elseif (vk == VK_OEM_2 or vk == VK_DIVIDE) and S.open_slash then which = '/';
    elseif vk == VK_RETURN and S.open_enter then which = ''; end
    if which == nil then return; end

    -- Only plain presses: Shift+/ is ?, Ctrl and Alt combos belong to macros.
    if down(0x10) or down(0x11) or down(0x12) then return; end
    if canOpen() then
        M.open(which);
        e.blocked = true;
    end
end

---key_data / key_state: what the game reads. While the input line has the keyboard, the game gets none,
---and after it lets go the game still gets nothing until every key is up (so the Enter that sent a line
---isn't seen by the game as a fresh press).
local function owned() return C.typing or C.openWith ~= nil or C.suppress; end

function M.key_data(e)
    if owned() then e.blocked = true; end
end

function M.key_state(e)
    if not owned() or not e.data_raw then return; end
    local p = ffi.cast('uint8_t*', e.data_raw);
    local any = false;
    for k = 0, 255 do
        if p[k] ~= 0 then any = true; p[k] = 0; end
    end
    if C.suppress and not any and not C.typing and C.openWith == nil then C.suppress = false; end
end

local function send(text)
    local cmd, err = compose.compose(text, C.state);
    if err then notice(err); end
    if text ~= '' then
        if C.history[1] ~= text then table.insert(C.history, 1, text); end
        if #C.history > 100 then C.history[#C.history] = nil; end
    end
    if C.state.channel ~= S.channel then S.channel = C.state.channel; save(); end
    if cmd then
        chatManager():QueueCommand(1, enc.utf8_to_sjis(cmd));
    end
end

-- The input line's callback: puts text in (history, completion, opening) and steps through history.
local function inputCallback(data)
    local flag = data.EventFlag;
    if flag == ImGuiInputTextFlags_CallbackHistory then
        local key = data.EventKey;
        if key == ImGuiKey_UpArrow and C.histPos < #C.history then
            C.histPos = C.histPos + 1;
        elseif key == ImGuiKey_DownArrow and C.histPos > 0 then
            C.histPos = C.histPos - 1;
        else
            return 0;
        end
        C.setText = C.histPos == 0 and '' or C.history[C.histPos];
    elseif flag == ImGuiInputTextFlags_CallbackCompletion then
        local text = C.input[1];
        if C.complete and C.complete.matches[C.complete.k] == text then
            C.complete.k = C.complete.k % #C.complete.matches + 1;
        else
            local names = {};
            for _, n in ipairs(C.names) do names[#names + 1] = n; end
            for _, n in ipairs(partyNames()) do names[#names + 1] = n; end
            local m = compose.complete(text, names);
            C.complete = #m > 0 and { matches = m, k = 1 } or nil;
        end
        if C.complete then C.setText = C.complete.matches[C.complete.k]; end
    end
    if C.setText ~= nil then
        data:DeleteChars(0, data.BufTextLen);
        data:InsertChars(0, C.setText);
        C.setText = nil;
    end
    return 0;
end

-- ---------------------------------------------------------------- drawing

local function u32(color, alpha)
    local key = color;
    local cache = C.colorCache[key];
    if cache and cache.a == alpha then return cache.v; end
    local v = imgui.GetColorU32({ color[1], color[2], color[3], alpha });
    C.colorCache[key] = { a = alpha, v = v };
    return v;
end

local TS_COLOR = { 0.62, 0.64, 0.68 };
local SHADOW   = { 0, 0, 0 };

-- Builds a line's runs (timestamp first) and wraps them for this width and font size.
local function lineRows(line, width, key, measure)
    if line.layKey == key then return line.rows; end
    local runs = {};
    if S.timestamps then
        runs[1] = { t = os.date(S.ts_format, line.time) .. ' ', color = TS_COLOR };
    end
    for _, seg in ipairs(line.segs) do
        runs[#runs + 1] = { t = seg.t, color = channels.color(seg, line.channel, S.colors) };
    end
    local indent = line.indent and measure('    ') or 0;
    line.rows = layout.wrap(runs, width, measure, measure('  ') + indent);
    if indent > 0 then
        for _, r in ipairs(line.rows[1]) do r.x = r.x + indent; end
    end
    line.layKey = key;
    return line.rows;
end

local function measure(t)
    local w = imgui.CalcTextSize(t);
    return w;
end

-- Draws the log of one tab. Only the lines on screen are drawn.
local function drawLog(tab, fontSize)
    local avail = { imgui.GetContentRegionAvail() };
    local width = avail[1] - 8;
    local lh = imgui.GetTextLineHeight() + 1;
    local key = ('%d:%d:%s:%s'):fmt(math.floor(width), fontSize, tostring(S.timestamps), S.ts_format);

    -- Row offsets for the whole view (rebuilt when a line arrives or the width changes).
    if tab.rowsKey ~= key or tab.rows == nil then
        local starts, total = {}, 0;
        for k, line in ipairs(tab.view) do
            starts[k] = total;
            total = total + #lineRows(line, width, key, measure);
        end
        tab.rows = { starts = starts, total = total };
        tab.rowsKey = key;
    end
    local starts, total = tab.rows.starts, tab.rows.total;

    local x0, y0 = imgui.GetCursorScreenPos();
    imgui.Dummy({ math.max(width, 1), math.max(total * lh, 1) });

    local scrollY = imgui.GetScrollY();
    local viewH = avail[2];
    local maxY = imgui.GetScrollMaxY();
    if tab.stick == nil then tab.stick = true; end
    if tab.wasTotal ~= total then
        if tab.stick then imgui.SetScrollHereY(1.0); else tab.newLines = (tab.newLines or 0) + 1; end
        tab.wasTotal = total;
    else
        tab.stick = scrollY >= maxY - lh * 0.5;
        if tab.stick then tab.newLines = 0; end
    end

    -- First line on screen (binary search over row starts).
    local firstRow = math.floor(scrollY / lh);
    local lo, hi = 1, #tab.view;
    while lo < hi do
        local mid = math.floor((lo + hi + 1) / 2);
        if starts[mid] <= firstRow then lo = mid; else hi = mid - 1; end
    end

    local dl = imgui.GetWindowDrawList();
    local mx, my = imgui.GetMousePos();
    local hovered = imgui.IsWindowHovered();
    C.hoverLine = nil;
    local shadowCol = u32(SHADOW, 0.85);
    local lastRow = (scrollY + viewH) / lh + 1;

    for k = lo, #tab.view do
        local line = tab.view[k];
        local rowTop = starts[k];
        if rowTop > lastRow then break; end
        local rows = line.rows;
        local top = y0 + rowTop * lh;
        local bottom = top + #rows * lh;
        if hovered and my >= top and my < bottom and mx >= x0 and mx <= x0 + width then
            C.hoverLine = line;
            dl:AddRectFilled({ x0 - 2, top }, { x0 + width + 2, bottom }, u32({ 1, 1, 1 }, 0.06), 2);
        end
        for r, row in ipairs(rows) do
            local y = top + (r - 1) * lh;
            for _, run in ipairs(row) do
                if S.shadow then dl:AddText({ x0 + run.x + 1, y + 1 }, shadowCol, run.t); end
                dl:AddText({ x0 + run.x, y }, u32(run.src.color, 1), run.t);
            end
        end
    end

    -- Scrolled up and new lines came: a button to jump to the newest.
    if (tab.newLines or 0) > 0 and not tab.stick then
        local wx, wy = imgui.GetWindowPos();
        local label = 'New lines  v##xifui_jump';
        local bw = imgui.CalcTextSize('New lines  v') + 12;
        imgui.SetCursorScreenPos({ wx + imgui.GetWindowWidth() - bw - 12, wy + imgui.GetWindowHeight() - lh - 8 });
        if imgui.SmallButton(label) then
            tab.stick = true;
            tab.wasTotal = -1;
        end
    end

    -- Right-click a line: actions for its sender.
    if C.hoverLine and imgui.IsMouseClicked(1) then
        C.ctxLine = C.hoverLine;
        imgui.OpenPopup('##xifui_linectx');
    end
    if imgui.BeginPopup('##xifui_linectx') then
        local line = C.ctxLine;
        if line then
            if line.sender then
                imgui.TextDisabled(line.sender);
                imgui.Separator();
                if imgui.MenuItem('Tell') then
                    C.state.channel, C.state.target = 'tell', line.sender;
                    M.open('');
                end
                if imgui.MenuItem('Invite to party') then chatManager():QueueCommand(1, '/pcmd add ' .. line.sender); end
                if imgui.MenuItem('Check') then chatManager():QueueCommand(1, '/check ' .. line.sender); end
                if imgui.MenuItem('Target') then chatManager():QueueCommand(1, '/target ' .. line.sender); end
                imgui.Separator();
            end
            if imgui.MenuItem('Copy line') then imgui.SetClipboardText(line.plain); end
            if imgui.MenuItem('Copy tab') then
                local out = {};
                for _, l in ipairs(tab.view) do
                    out[#out + 1] = os.date('[%H:%M:%S] ', l.time) .. l.plain;
                end
                imgui.SetClipboardText(table.concat(out, '\n'));
            end
        end
        imgui.EndPopup();
    end
end

-- The tab's right-click menu: rename, channels, remove.
local function tabMenu(k, tab)
    if not imgui.BeginPopupContextItem('##tabctx' .. k) then return; end
    local name = { tab.name };
    imgui.SetNextItemWidth(160);
    if imgui.InputText('Name', name, 32) then
        tab.name = name[1];
        saveTabs();
    end
    imgui.Separator();
    for _, ch in ipairs(channels.order) do
        local on = { tab.filter[ch] == true };
        if imgui.Checkbox(channels.info[ch].label .. '##f' .. k, on) then
            tab.filter[ch] = on[1] or nil;
            C.store:rebuild(tab);
            saveTabs();
        end
    end
    imgui.Separator();
    if k > 1 and imgui.MenuItem('Move left') then
        C.store.tabs[k], C.store.tabs[k - 1] = C.store.tabs[k - 1], C.store.tabs[k];
        saveTabs();
    end
    if k < #C.store.tabs and imgui.MenuItem('Move right') then
        C.store.tabs[k], C.store.tabs[k + 1] = C.store.tabs[k + 1], C.store.tabs[k];
        saveTabs();
    end
    if #C.store.tabs > 1 and imgui.MenuItem('Remove tab') then
        C.store:removeTab(k);
        saveTabs();
    end
    imgui.EndPopup();
end

local function channelLabel()
    local st = C.state;
    if st.channel == 'tell' then
        return st.target and ('Tell ' .. st.target) or 'Tell';
    end
    return channels.info[st.channel].label;
end

local function drawInput(fontSize)
    local info = channels.info[C.state.channel] or channels.info.say;
    imgui.PushStyleColor(ImGuiCol_Text, { info.color[1], info.color[2], info.color[3], 1 });
    if imgui.Button(channelLabel() .. '##xifui_ch') then imgui.OpenPopup('##xifui_chpick'); end
    imgui.PopStyleColor();
    if imgui.IsItemHovered() then imgui.SetTooltip('Channel. Type /p, /l, /t Name ... to switch.'); end
    if imgui.BeginPopup('##xifui_chpick') then
        for _, ch in ipairs(channels.speakable) do
            local c = channels.info[ch].color;
            imgui.PushStyleColor(ImGuiCol_Text, { c[1], c[2], c[3], 1 });
            if ch == 'tell' then
                if imgui.BeginMenu('Tell') then
                    imgui.PopStyleColor();
                    if #C.names == 0 then imgui.TextDisabled('Type /t Name'); end
                    for k = 1, math.min(#C.names, 12) do
                        if imgui.MenuItem(C.names[k]) then
                            C.state.channel, C.state.target = 'tell', C.names[k];
                        end
                    end
                    imgui.EndMenu();
                    imgui.PushStyleColor(ImGuiCol_Text, { 1, 1, 1, 1 });
                end
            elseif imgui.MenuItem(channels.info[ch].label) then
                C.state.channel = ch;
                S.channel = ch;
                save();
            end
            imgui.PopStyleColor();
        end
        imgui.EndPopup();
    end
    imgui.SameLine(0, 6);
    imgui.SetNextItemWidth(-1);

    if C.openWith then
        imgui.SetKeyboardFocusHere(0);
        C.setText = C.openWith;
        C.openWith = nil;
        C.histPos = 0;
    end
    local flags = bit.bor(ImGuiInputTextFlags_EnterReturnsTrue, ImGuiInputTextFlags_CallbackHistory,
        ImGuiInputTextFlags_CallbackCompletion, ImGuiInputTextFlags_CallbackAlways);
    local entered = imgui.InputTextWithHint('##xifui_input', 'Space to chat', C.input, 256, flags, inputCallback);
    local was = C.typing;
    C.typing = imgui.IsItemActive();
    if was and not C.typing then C.suppress = true; end
    if entered then
        local text = C.input[1];
        C.input[1] = '';
        C.setText = '';
        C.complete = nil;
        send(text);
        if S.stay_open then M.open(''); end
    end
end

---d3d_present: draws the window.
function M.draw(scale)
    if not S.enabled then return; end
    if not gamestate.loggedIn() or gamestate.interfaceHidden() then return; end

    local fontSize = math.floor(S.font_size * (S.auto_scale and scale or 1) + 0.5);
    local pushed = pcall(imgui.PushFont, C.font, fontSize);

    -- Background: full while in use, faded when idle.
    local t = now();
    local busy = C.typing or (t - C.lastLineAt) < S.fade_after or C.hovered;
    local target = busy and S.bg_alpha or S.idle_alpha;
    C.alpha = C.alpha or target;
    C.alpha = C.alpha + (target - C.alpha) * 0.15;

    local io = imgui.GetIO();
    local sw, sh = io.DisplaySize.x, io.DisplaySize.y;
    imgui.SetNextWindowPos({ math.floor(sw * 0.01), math.floor(sh * 0.62) }, ImGuiCond_FirstUseEver);
    imgui.SetNextWindowSize({ math.floor(sw * 0.33), math.floor(sh * 0.30) }, ImGuiCond_FirstUseEver);
    imgui.SetNextWindowSizeConstraints({ 200, 120 }, { sw, sh });
    imgui.PushStyleColor(ImGuiCol_WindowBg, { 0.05, 0.06, 0.08, C.alpha });
    imgui.PushStyleColor(ImGuiCol_Border, { 1, 1, 1, C.alpha * 0.15 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowRounding, 6);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 8, 6 });

    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoCollapse,
        ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoScrollWithMouse);
    if imgui.Begin('xifui chat###xifui_chat', { true }, flags) then
        C.hovered = imgui.IsWindowHovered(ImGuiHoveredFlags_ChildWindows);

        local tabs = C.store.tabs;
        if imgui.BeginTabBar('##xifui_tabs', ImGuiTabBarFlags_FittingPolicyScroll) then
            for k, tab in ipairs(tabs) do
                local label = tab.name;
                if (tab.unread or 0) > 0 and not tab.active then label = ('%s (%d)'):fmt(tab.name, tab.unread); end
                local tflags = 0;
                if C.selectTab == k then tflags = ImGuiTabItemFlags_SetSelected; C.selectTab = nil; end
                local warn = tab.unreadTell and not tab.active;
                if warn then imgui.PushStyleColor(ImGuiCol_Text, { 1.0, 0.6, 0.85, 1 }); end
                local open = imgui.BeginTabItem(label .. '###xifui_tab' .. k, nil, tflags);
                if warn then imgui.PopStyleColor(); end
                tabMenu(k, tab);
                if open then
                    if not tab.active then C.store:setActive(tab); end
                    imgui.EndTabItem();
                end
            end
            if imgui.TabItemButton('+##xifui_addtab', ImGuiTabItemFlags_Trailing) then
                C.store:addTab({ name = 'New', channels = { 'say', 'party' } });
                C.selectTab = #tabs;
                saveTabs();
            end
            imgui.EndTabBar();
        end

        local active;
        for _, tab in ipairs(tabs) do if tab.active then active = tab; end end
        active = active or tabs[1];

        local inputH = imgui.GetFrameHeightWithSpacing() + 2;
        if imgui.BeginChild('##xifui_log', { 0, -inputH }, 0, 0) then
            if active then drawLog(active, fontSize); end
        end
        imgui.EndChild();

        drawInput(fontSize);

        if C.notice and t < C.notice['until'] then
            imgui.SetTooltip(C.notice.text);
        end
    end
    imgui.End();
    imgui.PopStyleVar(2);
    imgui.PopStyleColor(2);
    if pushed then imgui.PopFont(); end
end

-- ---------------------------------------------------------------- set up

---Loads the chat font (once per file).
function M.loadFont()
    if C.fontFile == S.font_file then return; end
    C.fontFile = S.font_file;
    C.font = nil;
    if S.font_file and S.font_file ~= '' and ashita.fs.exists(S.font_file) then
        local ok, f = pcall(imgui.AddFontFromFileTTF, S.font_file, 32);
        if ok and f then C.font = f; end
    end
end

function M.init(settings, saveFn)
    S, save = settings, saveFn;
    C.store = Store.new(S.keep_lines);
    C.state.channel = S.channel or 'say';
    if not compose.speak[C.state.channel] or C.state.channel == 'tell' then C.state.channel = 'say'; end
    loadTabs();
    C.store:setActive(C.store.tabs[1]);
    C.lastLineAt = now();
end

---Settings changed (character switch or reload).
function M.settingsChanged(settings)
    S = settings;
    C.colorCache = {};
    loadTabs();
    C.store:setActive(C.store.tabs[1]);
    for _, line in ipairs(C.store.lines) do line.layKey = nil; end
end

---Called when layout settings change: forces every line to wrap again.
function M.relayout()
    C.colorCache = {};
    for _, line in ipairs(C.store.lines) do line.layKey = nil; end
    for _, tab in ipairs(C.store.tabs) do tab.rows = nil; end
end

function M.unload()
    if C.log then C.log:close(); C.log = nil; end
end

return M;
