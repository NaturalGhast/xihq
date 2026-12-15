--[[
* XIHQ - the Controller page of XIHQ's settings (windows/xihqconfig): controller mode, the pad's layout and names,
* the cross hotbar's options, and the button each control is on (click one, then press the pad's new button).
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');

local M = {};

local function get(t, k) return t and rawget(t, k); end

M.SHOW = { { 'pad', 'While a controller is in use' }, { 'always', 'Always' }, { 'never', 'Never' } };
M.INPUT = { { 'mouse', 'Mouse & keyboard' }, { 'pad', 'Gamepad' } };
M.MODES = { { 'hold', 'Hold' }, { 'toggle', 'Toggle' }, { 'mixed', 'Mixed' } };
M.LAYOUTS = { { 'split', 'D-pad + buttons, each side' }, { 'paired', 'D-pads left, buttons right' } };
M.NAMES = { { 'auto', 'Auto' }, { 'xbox', 'Xbox' }, { 'ps', 'PlayStation' }, { 'switch', 'Nintendo Switch' } };

local function labelOf(list, key)
    for _, it in ipairs(list) do if it[1] == key then return it[2]; end end
    return list[1][2];
end

---h: the page's helpers { heading, note, toggle, choice, action, label, save }; S: the pad's settings.
function M.draw(ctx, h, S)
    local s = theme.s;
    local pad = require('modules.pad.init');
    local binds = require('modules.pad.binds');
    local xbar = require('modules.pad.xbar');
    local input = require('modules.pad.input');
    local hb = require('modules.ui.hotbars');
    local nm = binds.NAMES[require('modules.ui.windows.crossbar').family()] or binds.NAMES.xbox;
    local function pn(t)   -- the pad's own names: LT / RT / RB on an Xbox pad, L2 / R2 / R1 on a PlayStation's
        return (t:gsub('L2', ''):gsub('R2', ''):gsub('R1', ''):gsub('', nm.l2):gsub('', nm.r2):gsub('', nm.r1));
    end

    h.heading(ctx, 'Controller');
    local modes = {};
    for _, it in ipairs(M.INPUT) do modes[#modes + 1] = { it[2], function () pad.setInputMode(it[1]); end }; end
    h.choice(ctx, '##pp_input', 'Input mode', nil,
        labelOf(M.INPUT, pad.inputMode() or 'mouse'), modes);
    h.toggle(ctx, S, 'enabled', 'Controller mode', "Off: the pad is the game's own.", nil, nil, true);
    h.note(ctx, pad.active() and ('In use (%s).'):format(pad.seenVia or '?') or 'Starts when a pad button is pressed.',
        pad.active() and theme.C.title or nil);
    local okG, why = pcall(function () return require('modules.pad.gamesetting').problem(); end);
    if okG and why then h.note(ctx, why, theme.C.bad); end
    if not pad.active() then h.note(ctx, 'Plug the pad in before starting the game.'); end
    local opts = {};
    for _, name in ipairs(input.PROFILE_ORDER) do
        opts[#opts + 1] = { input.PROFILES[name].label, function () S.profile = name; h.save(); end };
    end
    local prof = input.PROFILES[get(S, 'profile')] or input.PROFILES.standard;
    h.choice(ctx, '##pp_profile', 'DirectInput pad', 'Its button layout. XInput pads need nothing.', prof.label, opts);
    h.toggle(ctx, S, 'invert_x', 'Invert camera left/right', 'The right stick. The mouse has its own setting.', nil, nil, true);
    h.toggle(ctx, S, 'invert_y', 'Invert camera up/down', 'The right stick. The mouse has its own setting.', nil, nil, true);
    local cam = require('modules.camera.init');
    for _, it in ipairs({ { 'cam_speed_x', 'Camera speed: left/right', cam.PAD_SPEED_X, "The right stick, with XI:HQ's camera on." },
                          { 'cam_speed_y', 'Camera speed: up/down', cam.PAD_SPEED_Y, nil } }) do
        if get(S, it[1]) == nil then S[it[1]] = it[3]; end
        h.slider(ctx, S, it[1], it[2], it[4], 30, 360, 5, function (v) return v .. ' deg/s'; end);
    end
    if get(S, 'zoom_rate') == nil then S.zoom_rate = pad.ZOOM_RATE; end
    h.slider(ctx, S, 'zoom_rate', 'Zoom speed', nm.l1 .. ' held, the right stick up / down.', 4, 40, 1, function (v) return tostring(v); end);
    local names = {};
    for _, it in ipairs(M.NAMES) do names[#names + 1] = { it[2], function () S.names = it[1]; h.save(); end }; end
    h.choice(ctx, '##pp_names', 'Button names', nil, labelOf(M.NAMES, get(S, 'names') or 'auto'), names);

    h.heading(ctx, 'Cross hotbar');
    local shows = {};
    for _, it in ipairs(M.SHOW) do shows[#shows + 1] = { it[2], function () S.xb_show = it[1]; h.save(); end }; end
    h.choice(ctx, '##pp_show', 'Show', 'Drag actions onto it from their windows.', labelOf(M.SHOW, get(S, 'xb_show') or 'pad'), shows);
    h.toggle(ctx, S, 'xb_kb_bars', 'Keyboard hotbars with the pad', 'Off: the cross hotbar takes their place.');
    local modes = {};
    for _, it in ipairs(M.MODES) do modes[#modes + 1] = { it[2], function () S.xb_mode = it[1]; h.save(); end }; end
    h.choice(ctx, '##pp_mode', 'Controls', 'Hold: up while held. Toggle: a tap. Mixed: either.',
        labelOf(M.MODES, get(S, 'xb_mode') or 'hold'), modes);
    local layouts = {};
    for _, it in ipairs(M.LAYOUTS) do layouts[#layouts + 1] = { it[2], function () S.xb_layout = it[1]; h.save(); end }; end
    h.choice(ctx, '##pp_layout', 'Display type', nil, labelOf(M.LAYOUTS, get(S, 'xb_layout') or 'split'), layouts);
    h.toggle(ctx, S, 'xb_names', 'Hotbar help', 'The names of what is held, over it.', nil, nil, true);
    h.toggle(ctx, S, 'xb_help', 'Button marks on slots', nil);
    h.toggle(ctx, S, 'xb_guide', 'Trigger names over the bar', nil, nil, nil, true);
    h.toggle(ctx, S, 'xb_pet', 'Pet set', pn("A pet out: its set comes up (L2 and R2: the pet hotbar's first two rows). R1: your set and back."));
    for _, it in ipairs({ { 'xb_alpha_std', 'Opacity', 'Nothing held.' }, { 'xb_alpha_active', 'Opacity: held', nil },
                          { 'xb_alpha_inactive', 'Opacity: not held', 'The other side while one is held.' } }) do
        if get(S, it[1]) == nil then S[it[1]] = 100; end
        h.slider(ctx, S, it[1], it[2], it[3], 10, 100, 5, function (v) return v .. '%'; end);
    end

    -- what the expanded holds and the WXHB show: half of a set ("Cross Hotbar 8 - Left")
    local function sources(side)
        local out = {};
        for n = 1, xbar.SETS do
            for _, half in ipairs({ { 'L', 'Left' }, { 'R', 'Right' } }) do
                out[#out + 1] = { ('Cross Hotbar %d - %s'):format(n, half[2]), function () xbar.setSource(side, 's' .. n .. half[1]); end };
            end
        end
        out[#out + 1] = { 'Its own eight (older XIHQ)', function () xbar.setSource(side, 'own'); end };
        return out;
    end
    local function sourceLabel(side)
        local n, half = xbar.source(side);
        if n == 'own' then return 'Its own eight (older XIHQ)'; end
        return ('Cross Hotbar %d - %s'):format(n, half == 'R' and 'Right' or 'Left');
    end

    h.heading(ctx, 'Expanded hold');
    local toggleMode = (get(S, 'xb_mode') or 'hold') == 'toggle';
    if toggleMode then h.note(ctx, 'Not with Toggle controls.'); end
    local wasOff = ctx.off;
    ctx.off = toggleMode or wasOff;
    h.toggle(ctx, S, 'xb_expanded', pn('L2 + R2 held'), 'The first held picks which.', nil, nil, true);
    if not toggleMode then
        h.choice(ctx, '##pp_srcLR', pn('L2 > R2'), nil, sourceLabel('LR'), sources('LR'));
        h.choice(ctx, '##pp_srcRL', pn('R2 > L2'), nil, sourceLabel('RL'), sources('RL'));
    end
    ctx.off = wasOff;

    h.heading(ctx, 'WXHB');
    h.toggle(ctx, S, 'xb_double', pn('L2 / R2 double tap'), 'Tap twice and hold.', nil, nil, true);
    local both = {
        { 'Face buttons only', function () S.xb_wx_buttons = 'face'; h.save(); end },
        { 'D-pad and face buttons', function () S.xb_wx_buttons = 'both'; h.save(); end } };
    h.choice(ctx, '##pp_wxb', 'Buttons', nil, xbar.wxBoth() and both[2][1] or both[1][1], both);
    h.choice(ctx, '##pp_srcLL', pn('L2 double tap'), nil, sourceLabel('LL'), sources('LL'));
    h.choice(ctx, '##pp_srcRR', pn('R2 double tap'), nil, sourceLabel('RR'), sources('RR'));
    h.toggle(ctx, S, 'xb_wx_apart', 'WXHB apart', 'Their own HUD elements, placed in HUD Layout.');
    local wasOff2 = ctx.off;
    ctx.off = get(S, 'xb_double') == false or wasOff2;   -- (shown only with the double tap on)
    h.toggle(ctx, S, 'xb_wx_always', 'Always show WXHB', nil, nil, nil, true);
    ctx.off = wasOff2;
    h.toggle(ctx, S, 'xb_wx_return', pn('Back to L2 / R2 after a WXHB slot'), nil);
    if get(S, 'xb_wx_timer') == nil then S.xb_wx_timer = 30; end
    h.slider(ctx, S, 'xb_wx_timer', 'Double tap window', nil, 10, 60, 1, function (v) return ('%.2f s'):format(v / 100); end);

    h.heading(ctx, 'Cross hotbar sets');
    local sets = {};
    for n = 1, xbar.SETS do sets[#sets + 1] = { 'Set ' .. n, function () xbar.setSet(n); end }; end
    h.choice(ctx, '##pp_set', 'Set shown', pn('Tap R1 for the next; hold it and press a button for one.'), 'Set ' .. xbar.set(), sets);
    local fills = {};
    for bar = 1, hb.BARS do
        fills[#fills + 1] = { 'Hotbar ' .. bar, function () M.fillFrom(bar, xbar.set()); end };
    end
    h.choice(ctx, '##pp_fill', 'Fill from a hotbar', pn('Its 12 slots onto L2 and R2 of this set.'), 'Choose a hotbar', fills);
    h.action(ctx, '##pp_clear', 'Clear', nil, 'Clear this set', function ()
        W.openMenu('Clear cross hotbar set ' .. xbar.set() .. '?', {
            { 'Clear it', function () hb.clearCross(xbar.set()); end }, { 'Cancel', function () end } });
    end);

    h.heading(ctx, 'HUD');
    h.toggle(ctx, S, 'hud_own', 'Own HUD layout with the pad', 'Places set in HUD Layout while the pad is in use stay with the pad.', nil, nil, true);

    h.heading(ctx, 'Buttons');
    h.note(ctx, 'Controller > Gamepad Buttons.');
end

---Keybinds > Gamepad: each control's two buttons. A (or a click) on one, then the pad's new button; X (or a
---right-click) clears it.
function M.drawButtons(ctx, h, S)
    local s = theme.s;
    local pad = require('modules.pad.init');
    local binds = require('modules.pad.binds');
    local nm = binds.NAMES[require('modules.ui.windows.crossbar').family()] or binds.NAMES.xbox;
    h.note(ctx, ('Select a slot, then press the new button (with %s, %s, %s or %s held for a pair). %s cancels. Right-click or %s clears.')
        :format(nm.l1, nm.r1, nm.l2, nm.r2, nm.start, nm.x));
    if pad.captureNote then h.note(ctx, pad.captureNote, theme.C.accent); end
    local fam = require('modules.ui.windows.crossbar').family();
    local pic = require('modules.ui.padpicture');
    pcall(pic.draw, ctx, binds, fam);   -- XIV's pad, each button's control beside it (when imported)
    local hot = pad.capturing;   -- the row lit on the pad: the one being set, else the one under the mouse
    local mx, my = 0, 0;
    pcall(function () mx, my = imgui.GetMousePos(); end);
    mx, my = tonumber(mx) or 0, tonumber(my) or 0;
    local bw = 150 * s;
    for _, group in ipairs(binds.GROUPS) do
        h.heading(ctx, group);
        for _, a in ipairs(binds.ACTIONS) do
            if a.group == group then
                local y = h.label(ctx, a.label);
                if not hot and mx >= ctx.x and mx <= ctx.x + ctx.w and my >= y and my < y + 34 * s then hot = a.id; end
                for slot = 1, binds.SLOTS do
                    imgui.SetCursorScreenPos({ ctx.cx + (slot - 1) * (bw + 8 * s), y + 3 * s });
                    local busy = pad.capturing == a.id and (pad.captureSlot or 1) == slot;
                    if busy then pad.captureShown(); end   -- (a pick not drawn is dropped: pad.captureStale)
                    local text = busy and 'Press a button...' or binds.label(binds.keyFor(a.id, slot), fam);
                    if text == '' then text = '-'; end
                    if W.button(('##ppkey_%s_%d'):format(a.id, slot), text, bw, 28 * s) then pad.startCapture(a.id, slot); end
                    W.padOffer(0, 'Change');
                    if binds.keyFor(a.id, slot) ~= '' then
                        W.padOffer(1, 'Clear');
                        if imgui.IsItemClicked(1) then binds.assign(a.id, '', slot); end
                    end
                end
                ctx.y = y + 34 * s;
            end
        end
    end
    pic.hot = hot;
    h.action(ctx, '##pp_reset', 'Defaults', nil, 'Reset the buttons', function ()
        W.openMenu('Every control back on its buttons to start?', { { 'Reset', function () binds.reset(); end }, { 'Cancel', function () end } });
    end);
end

---A keyboard hotbar's slots onto a cross hotbar set: its first eight on L2, the next four on R2's D-pad.
function M.fillFrom(bar, set)
    local hb = require('modules.ui.hotbars');
    local name = 'x' .. set;
    local from = hb.shown(bar);
    for n = 1, 12 do
        local slot = hb.get(from, n);
        if slot then hb.put(name, n, slot); end
    end
end

return M;
