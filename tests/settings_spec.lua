-- Tests for XIHQ Configuration's registry (modules/ui/settingsreg): every entry a real setting with xihq.lua's
-- default, no key twice, nothing the window had before 0.9.3 left out, search, depends and Reset this page.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

local reg = require('modules.ui.settingsreg');

-- xihq.lua's defaults, read from its source (loading it would start the whole add-on)
local function defaults()
    local here = debug.getinfo(1, 'S').source;
    local f;
    for _, p in ipairs({ 'addon/xihq/xihq.lua', '../addon/xihq/xihq.lua' }) do f = f or io.open(p, 'rb'); end
    if not f then
        for dir in package.path:gmatch('([^;]+)/%?%.lua') do f = f or io.open(dir .. '/xihq.lua', 'rb'); end
    end
    assert(f, 'xihq.lua not found from ' .. tostring(here));
    local src = f:read('*a');
    f:close();
    local a = src:find('local defaults = T{', 1, true);
    assert(a, 'no defaults table');
    local b = src:find('\n};', a, true);
    local body = src:sub(a + #'local defaults = ', b + 2);
    local chunk = assert(loadstring('local T = function (t) return t; end; return ' .. body, 'defaults'));
    return chunk();
end

local D = defaults();

-- Every setting the window had before the registry (0.9.2.1 and what was added on top of it). Not
-- camera.block_game: gone in 0.9.2.2 (the game's drag-to-spin is always off with XIHQ on).
local OLD = {
    'chat.enabled', 'chat.hide_native', 'chat.native_npc', 'chat.use_original', 'chat.timestamps', 'chat.ts_format',
    'chat.shadow', 'chat.xiv_font', 'chat.font_size', 'chat.auto_scale', 'chat.bg_alpha', 'chat.idle_alpha',
    'chat.fade_after', 'chat.open_space', 'chat.open_slash', 'chat.open_enter', 'chat.stay_open', 'chat.log_to_file',
    'camera.enabled', 'camera.rmb', 'camera.turn_char', 'camera.lmb', 'camera.lmb_free', 'camera.ease_back',
    'camera.both_run', 'camera.wheel_zoom', 'camera.collide', 'camera.battle_keep',
    'camera.event_keep', 'camera.sensitivity', 'camera.invert_x', 'camera.invert_y', 'camera.pitch_min',
    'camera.pitch_max', 'camera.zoom_min', 'camera.zoom_max', 'camera.height', 'camera.drag_px',
    'keys.enabled', 'keys.turn_rate', 'keys.show_all',
    'ui.hotbar_opts.per_job', 'ui.hotbar_opts.split', 'ui.hotbar_opts.hide_empty', 'ui.hotbar_opts.numbers',
    'ui.hotbar_opts.skillchains', 'ui.lock',
    'ui.enabled', 'ui.esc_menu', 'ui.own_menu', 'ui.tab_target', 'ui.click_target', 'ui.click_self', 'ui.own_shop',
    'ui.own_auction', 'ui.own_trade', 'ui.loot_open', 'duty.quests', 'duty.details', 'ui.talk', 'ui.balloons',
    'ui.balloons_players', 'ui.battle_talk', 'ui.talk_styles', 'ui.hide_in_events', 'ui.own_name', 'ui.cutscene_names',
    'ui.zone_fade', 'ui.zone_title', 'ui.zone_title_after', 'ui.target_arrow', 'ui.target_ring', 'ui.target_self_ring',
    'ui.target_mark_size', 'ui.target_mark_alpha', 'ui.target_draw', 'ui.native_hud', 'ui.status_mine_only', 'ui.party_status_mine_only',
    'ui.tick_rest', 'ui.tick_regen', 'ui.tick_refresh', 'ui.tick_regain', 'ui.party_pet', 'ui.party_solo_pet',
    'ui.party_names', 'ui.base_step', 'ui.scale', 'ui.cursor_size', 'ui.game_cursor', 'ui.hover_cursor',
    'ui.xiv_look', 'ui.xiv_fonts',
    'show.parameters', 'show.castbar', 'show.target', 'show.targetcast', 'show.party', 'show.menubar', 'show.minimap',
    'updates.check', 'updates.prerelease', 'updates.auto',
};
-- ...and the parts drawn by hand (custom entries), by their draw.
local OLD_PARTS = { 'chatColours', 'keyPreset', 'keyList', 'hotbarTable', 'hotbarSets', 'petBars', 'themePicker',
    'xivImport', 'myThemes', 'modeMovement', 'modeCamera' };

local KINDS = { toggle = true, slider = true, choice = true, action = true, custom = true, note = true, text = true };

test('every entry: a known page and kind; a key at most once; a label on every row', function ()
    local seen = {};
    for i, e in ipairs(reg.ENTRIES) do
        local where = ('entry %d (%s)'):format(i, tostring(e.key or e.label));
        eq(reg.page(e.page) ~= nil, true, where .. ': page ' .. tostring(e.page));
        eq(KINDS[e.kind], true, where .. ': kind ' .. tostring(e.kind));
        if e.kind ~= 'note' then eq(type(e.label), 'string', where .. ': label'); end
        if e.key then
            eq(seen[e.key], nil, 'key twice: ' .. e.key);
            seen[e.key] = true;
        end
        if e.kind == 'note' then eq(e.text ~= nil, true, where .. ': text'); end
        if e.kind == 'action' then eq(type(e.run), 'function', where .. ': run'); end
        if e.kind == 'slider' then
            eq(type(e.min) == 'number' and type(e.max) == 'number' and e.min < e.max, true, where .. ': range');
            eq(e.default >= e.min and e.default <= e.max, true, where .. ': default in range');
        end
    end
    for _, p in ipairs(reg.PAGES) do eq(reg.category(p.cat) ~= nil, true, 'page ' .. p.id .. ': category'); end
    local ids = {};
    for _, p in ipairs(reg.PAGES) do eq(ids[p.id], nil, 'page twice: ' .. p.id); ids[p.id] = true; end
end);

test("every key a real setting, with xihq.lua's default", function ()
    local checked = 0;
    for _, e in ipairs(reg.ENTRIES) do
        if e.key and not e.get and not e.at and (e.kind == 'toggle' or e.kind == 'slider' or e.kind == 'choice' or e.kind == 'text') then
            local parts = {};
            for p in e.key:gmatch('[^%.]+') do parts[#parts + 1] = p; end
            local t = D[parts[1]];
            eq(type(t), 'table', e.key .. ': a settings table in xihq.lua');
            for i = 2, #parts - 1 do t = t and t[parts[i]]; end
            local field = parts[#parts];
            if t ~= nil and t[field] ~= nil then
                eq(e.default, t[field], e.key .. ': the default');
                checked = checked + 1;
            else
                -- not in xihq.lua's defaults: read as its default where nothing is saved (on unless saved off, ...)
                eq(e.default ~= nil, true, e.key .. ': a default of its own');
                if e.kind == 'toggle' then eq(type(e.default), 'boolean', e.key .. ': on or off'); end
            end
        end
    end
    eq(checked > 60, true, 'most checked against xihq.lua: ' .. checked);
end);

test('everything the window had is still in it', function ()
    for _, key in ipairs(OLD) do eq(reg.entry(key) ~= nil, true, 'missing: ' .. key); end
    local parts = {};
    for _, e in ipairs(reg.ENTRIES) do if type(e.draw) == 'string' then parts[e.draw] = true; end end
    for _, p in ipairs(OLD_PARTS) do eq(parts[p], true, 'missing part: ' .. p); end
    -- (that the window draws each: ui_spec, where ImGui is stood in for)
end);

test('old page names open the right page', function ()
    eq(reg.find('Keybind'), 'input.keys');
    eq(reg.find('Chat'), 'chat.window');
    eq(reg.find('chat'), 'chat.window', 'any case (the chat window gear)');
    eq(reg.find('Hotbars'), 'hotbars.bars');
    eq(reg.find('Pet Bars'), 'hotbars.pet');
    eq(reg.find('Chat Colours'), 'chat.colours');
    eq(reg.find('Windows'), 'general.xihq');
    eq(reg.find('Updates'), 'updates.main');
    eq(reg.find('Keys & Mouse/Camera Feel'), 'input.feel');
    eq(reg.find('input.mouse'), 'input.mouse');
    eq(reg.find('Wiki & Help'), 'help.wiki', 'a category: its first page');
    eq(reg.find('nothing'), nil);
end);

local function settings()
    return { ui = { hotbar_opts = {} }, chat = { colors = {} }, camera = { rmb = true, lmb = false }, keys = {},
        updates = {}, others = {}, jump = {}, wiki = {} };
end

test('values read as their defaults; set writes the saved name', function ()
    local env = { S = settings(), save = function () end };
    eq(reg.value(reg.entry('ui.balloons'), env), true, 'on unless saved off');
    eq(reg.value(reg.entry('ui.target_self_ring'), env), false, 'off unless saved on');
    eq(reg.value(reg.entry('ui.zone_title_after'), env), 1, 'a slider: its default');
    eq(reg.value(reg.entry('ui.own_name'), env), 'always', 'a choice: its default');
    reg.set(reg.entry('ui.balloons'), env, false);
    eq(env.S.ui.balloons, false, 'saved as ui.balloons');
    reg.set(reg.entry('ui.hotbar_opts.numbers'), env, true);
    eq(env.S.ui.hotbar_opts.numbers, true, 'a deeper one');
    local fresh = { ui = {} };
    reg.set(reg.entry('ui.hotbar_opts.hide_empty'), { S = fresh }, true);
    eq(fresh.ui.hotbar_opts.hide_empty, true, 'its table made when missing');
    eq(reg.set(reg.entry('chat.shadow'), { S = {} }, true), false, 'no chat settings: nothing written');
end);

test('depends: off while what it needs is off', function ()
    local env = { S = settings() };
    eq(reg.enabled(reg.entry('camera.turn_char'), env), true, 'right button on');
    eq(reg.enabled(reg.entry('camera.lmb_free'), env), false, 'left button off');
    env.S.ui.click_target = false;
    eq(reg.enabled(reg.entry('ui.hover_cursor'), env), false, 'no click targeting: no hover cursors');
    env.S.ui.click_target = nil;
    eq(reg.enabled(reg.entry('ui.hover_cursor'), env), true, 'click targeting on by default');
    eq(reg.enabled(reg.entry('ui.balloons_players'), env), true, 'balloons on by default');
    env.S.ui.balloons = false;
    eq(reg.enabled(reg.entry('ui.balloons_players'), env), false, 'balloons off');
    -- every depends names a setting that is there
    for _, e in ipairs(reg.ENTRIES) do
        if type(e.depends) == 'string' then
            eq(reg.entry((e.depends:gsub('^!', ''))) ~= nil, true, (e.key or e.label) .. ' depends on ' .. e.depends);
        end
    end
end);

test('search: by label, by tooltip, by command, any case; notes left out', function ()
    local env = { S = settings() };
    local function keys(q)
        local out = {};
        for _, e in ipairs(reg.search(q, env)) do out[#out + 1] = e.key or e.label; end
        return table.concat(out, ',');
    end
    eq(keys('timestamp'), 'chat.timestamps,chat.ts_format', 'label');
    eq(keys('WALLS HIDE THEM'), 'ui.target_draw', 'tooltip, any case');
    eq(keys('/xihq cursor hover'), 'ui.hover_cursor', 'command');
    eq(keys('oop' .. string.rep(string.char(0), 20)), keys('oop'), 'a padded buffer');
    eq(keys(''), '', 'nothing typed: nothing');
    eq(keys('ctrl+shift+x'), '', 'notes are not results');
    eq(keys('keybind'):find('Keybinds', 1, true) ~= nil, true, 'a hand-drawn part by its words');
end);

test('Reset this page: its settings back to their defaults, others left alone', function ()
    local env = { S = settings(), save = function () end };
    local u = env.S.ui;
    u.target_arrow, u.target_mark_size, u.tab_target, u.zone_fade = false, 1.7, false, false;
    local ran = 0;
    local e = reg.entry('ui.tab_target');
    local realAfter = e.after;
    e.after = function () ran = ran + 1; end
    local n = reg.reset('party.target', env);
    e.after = realAfter;
    eq(n > 0, true, 'reset some');
    eq(u.target_arrow, true, 'arrow on again');
    eq(u.target_mark_size, 1.0, 'size back');
    eq(u.tab_target, true, 'Tab targeting on again');
    eq(ran, 1, 'its after ran');
    eq(u.zone_fade, false, 'another page left alone');
    -- left alone: what isn't a plain setting
    eq(reg.entry('show.party').reset, false, 'windows shown');
    eq(reg.entry('patches').reset, false, 'patches');
end);

test('On Screen lists every HUD element; the Duty List and the chat also on their own pages, in step', function ()
    local open = { duty = true, exp = true };
    local saved = 0;
    local realWm = package.loaded['modules.ui.wm'];
    package.loaded['modules.ui.wm'] = {
        isOpen = function (id) return open[id] == true; end,
        open = function (id) open[id] = true; end,
        close = function (id) open[id] = false; end,
    };
    local env = { S = settings(), save = function () saved = saved + 1; end };
    local ok, err = pcall(function ()
        local onPage = {};
        for _, e in ipairs(reg.on('hud.screen')) do if e.key then onPage[e.key] = e.group; end end
        for _, id in ipairs({ 'parameters', 'castbar', 'target', 'targetcast', 'buffs', 'debuffs', 'party', 'exp', 'duty',
            'loot', 'minimap', 'menuicons', 'invgrid', 'gil', 'menubar', 'chat' }) do
            eq(onPage['show.' .. id], 'Shown', id .. ' under Shown');
        end
        for bar = 1, 10 do eq(onPage['show.hotbar' .. bar], 'Hotbars', 'hotbar ' .. bar); end
        -- the Duty List: On Screen and its own page are one setting
        local a, b = reg.entry('show.duty'), reg.entry('duty.shown');
        eq(b.page, 'quests.duty', 'on its own page too');
        eq(reg.value(a, env), true); eq(reg.value(b, env), true);
        reg.set(b, env, false);
        eq(open.duty, false, 'hidden from its own page');
        eq(reg.value(a, env), false, 'On Screen says so');
        reg.set(a, env, true);
        eq(reg.value(b, env), true, 'and back');
        eq(saved > 0, true, 'saved');
        -- the chat: its own setting (chat.enabled)
        local c = reg.entry('show.chat');
        eq(reg.value(c, env), true, 'on by default');
        reg.set(c, env, false);
        eq(env.S.chat.enabled, false, 'chat.enabled off');
        eq(reg.value(reg.entry('chat.enabled'), env), false, 'its own row says so');
        -- Reset this page leaves them be
        eq(a.reset, false); eq(b.reset, false); eq(c.reset, false);
        -- the off switch first on each element's own page: Duty List, Party List, the Treasure Pool's group
        for page, key in pairs({ ['quests.duty'] = 'duty.shown', ['party.list'] = 'party.shown' }) do
            eq(reg.on(page)[1].key, key, page .. ': its Shown first');
        end
        local p = reg.entry('party.shown');
        reg.set(p, env, false);
        eq(open.party, false, 'party list hidden from its page');
        eq(reg.value(reg.entry('show.party'), env), false, 'On Screen in step');
        reg.set(reg.entry('loot.shown'), env, true);
        eq(reg.value(reg.entry('show.loot'), env), true, 'Treasure Pool in step');
        local first;
        for _, e in ipairs(reg.on('hud.shops')) do if e.group == 'Treasure Pool' then first = first or e.key; end end
        eq(first, 'loot.shown', 'first in its group');
        -- search finds it
        local function keys(q)
            local out = {};
            for _, e in ipairs(reg.search(q, env)) do out[#out + 1] = e.key or e.label; end
            return ',' .. table.concat(out, ',') .. ',';
        end
        eq(keys('duty list'):find(',show.duty,', 1, true) ~= nil, true, 'duty list: On Screen');
        eq(keys('duty list'):find(',duty.shown,', 1, true) ~= nil, true, 'duty list: its own page');
        eq(keys('hide duty'), ',show.duty,duty.shown,', 'hide duty');
        eq(keys('Hide Chat'):find(',show.chat,', 1, true) ~= nil, true, 'hide chat');
    end);
    package.loaded['modules.ui.wm'] = realWm;
    assert(ok, err);
end);

test('a category or page with nothing on it is not listed', function ()
    local real = reg.ENTRIES;
    local pages, cats = reg.visible({ S = settings() });
    local ids = {};
    for _, c in ipairs(cats) do ids[#ids + 1] = c.id; end
    eq(ids[1], 'general', 'General first');
    local seen = {};
    for _, p in ipairs(pages) do seen[p.id] = true; end
    eq(seen['chat.window'], true);
    for _, p in ipairs(pages) do eq(#reg.on(p.id) > 0, true, p.id .. ' has entries'); end
    eq(reg.ENTRIES, real);
end);

return results;
