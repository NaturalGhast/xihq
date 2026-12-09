-- Tests for uncovered game menus (modules/ui/menugap): the hint, the opt-in report, its screenshot, the issue
-- page, Show file, Retake, recent screenshots, and the last input it names.
local results = { pass = 0, fail = {} };
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback);
    if ok then results.pass = results.pass + 1;
    else results.fail[#results.fail + 1] = name .. ': ' .. tostring(err); end
end
local function eq(a, b, what)
    if a ~= b then error(('%s: expected %q, got %q'):format(what or 'value', tostring(b), tostring(a)), 2); end
end

_G.AshitaCore = { GetInstallPath = function () return 'C:\\Game\\Ashita\\'; end };

local gap = require('modules.ui.menugap');
local li = require('lib.lastinput');

-- the world: a clock, the menu with the focus, settings, and stand-ins for the system
local W = {};
local function fresh(opts)
    opts = opts or {};
    W = { t = 100, menu = '', u = { menu_report = opts.report == true, menu_report_asked = opts.asked == true,
        menu_offered = opts.offered or {} }, saves = 0, shots = {}, shells = {}, copies = {}, said = {} };
    gap.seen, gap.pending, gap.test, gap.toast, gap.shooting, gap.retakeAt, gap.asking, gap.report = {}, {}, {}, nil, nil, nil, nil, nil;
    gap.cur, gap.curAt, gap.fired, gap.chosen, gap.chosenAt = nil, 0, false, false, nil;
    gap.padKey = function () return W.padKey; end
    gap.now = function () return W.t; end
    gap.menu = function () return W.menu; end
    gap.active = function () return W.off ~= true; end
    gap.settings = function () return W.u; end
    gap.save = function () W.saves = W.saves + 1; end
    gap.time = function () return 1765300000; end
    gap.exists = function (f) return not (W.missing and W.missing[f]); end
    gap.remove = function (f) W.removed = W.removed or {}; W.removed[#W.removed + 1] = f; end
    gap.loaded, gap.listWanted = true, false;
    gap.zone = function () return 102; end
    gap.zoneName = function () return 'La Theine Plateau'; end
    gap.version = function () return '0.9.3.3'; end
    gap.profile = function () return 'XI: Forever Offline'; end
    gap.input = function () return li.text(); end
    gap.take = function (how, done, name) W.shots[#W.shots + 1] = { name = name, done = done }; return true; end
    gap.copy = function (file) W.copies[#W.copies + 1] = file; W.order = (W.order or '') .. 'copy '; return not W.copyFails, W.copyFails and 'no owner' or nil; end
    gap.wine = function () return W.wine == true; end
    gap.shell = function (file, params, done)
        W.shells[#W.shells + 1] = { file = file, params = params, done = done };
        W.order = (W.order or '') .. 'shell ';
        return true;
    end
    gap.listDir = function () return W.dir or {}; end
    gap.say = function (m) W.said[#W.said + 1] = m; end
    gap.log = function () end
    li.reset();
end
local function frame(dt) W.t = W.t + (dt or 0.05); gap.tick(); end
local function hold(menu, secs) W.menu = menu; frame(); frame(secs or 0.4); end

test('covered menus: XIHQ\'s own (event boxes, the HUD it replaces, the main menu); others are gaps', function ()
    fresh();
    for _, m in ipairs({ '', 'query', 'rem4li2', 'comyn', 'menuwind', 'partywin', 'loot', 'passinpu', 'dead', 'playermo' }) do
        eq(gap.covered(m), true, m);
    end
    eq(gap.covered('equip'), false, 'equip');
    gap.test.query = true;
    eq(gap.covered('query'), false, '/xihq menugap test query: counted as a gap');
end);

test('a gap: the hint once a session, after the menu has had the focus a moment', function ()
    fresh();
    W.menu = 'equip';
    frame();
    eq(gap.toast, nil, 'not at once');
    frame(0.4);
    eq(gap.toast and gap.toast.text, gap.HINT, 'the hint');
    eq(gap.HINT, "Not in XI:HQ yet. Ctrl+Shift+X for the game's menus.", 'its words');
    eq(gap.toast.rec, nil, 'reports off: no Report on it');
    eq(#gap.pending, 0, 'reports off: nothing recorded');
    eq(W.saves, 0, 'nor saved');
    eq(#W.shots, 0, 'nor captured');
    gap.toast = nil;
    hold('');
    hold('equip');
    eq(gap.toast, nil, 'the same menu again this session: no hint');
    hold('query');
    eq(gap.toast, nil, 'a covered menu: none');
end);

test('nothing while XIHQ\'s windows are off (classic mode, the game\'s own UI)', function ()
    fresh();
    W.off = true;
    hold('equip');
    eq(gap.toast, nil, 'no hint');
end);

test('menus opened from the game\'s own main menu: the player\'s choice, until back in the world', function ()
    fresh();
    hold('menuwind');
    hold('equip');
    eq(gap.toast, nil, 'menuwind -> equip: no hint');
    hold('');
    hold('equip');
    eq(gap.toast and gap.toast.text, gap.HINT, 'opened on its own later: the hint');
end);

test('reports on: a gap is recorded, captured without the chat, offered once (kept)', function ()
    fresh({ report = true, asked = true });
    li.note('key', 'Ctrl+I', 'game');
    hold('equip');
    eq(#gap.pending, 1, 'recorded');
    local rec = gap.pending[1];
    eq(gap.toast.rec, rec, 'Report on the hint');
    eq(W.u.menu_offered.equip, true, 'offered: kept in the settings');
    eq(W.saves >= 1, true, 'saved');
    eq(gap.hiding(), true, 'the chat and the hint left out of the frames before the capture');
    eq(#W.shots, 0, 'not yet: frames without them first');
    for _ = 1, gap.HIDE_FRAMES do frame(); end
    eq(#W.shots, 1, 'then the screenshot');
    eq(W.shots[1].name, 'xihq-menu', 'its file not named for the character');
    W.shots[1].done('C:\\Game\\Ashita\\screenshots\\xihq-menu_2026.12.09_101500.png');
    eq(gap.hiding(), false, 'the chat back');
    eq(rec.shot, 'C:\\Game\\Ashita\\screenshots\\xihq-menu_2026.12.09_101500.png', 'the picture kept with it');
    -- what it says: nothing about who or what was said
    eq(rec.menu, 'equip', 'menu');
    eq(rec.zone, 102, 'zone');
    eq(rec.input, 'key Ctrl+I (game)', 'the last key and its bind');
    local body = gap.body(rec);
    eq(body, 'Menu: equip\nZone: 102 (La Theine Plateau)\nXI:HQ: 0.9.3.3\nServer profile: XI: Forever Offline\n'
        .. 'Last input: key Ctrl+I (game)\n\n(Paste screenshot here: Ctrl+V)', 'the issue\'s text: where the picture goes');
    rec.include = false;
    eq(gap.body(rec):find('Screenshot', 1, true), nil, 'not included: not mentioned');
    rec.include = true;
    -- a later session (the hint again) never offers it again
    gap.seen = {};
    gap.toast = nil;
    hold('');
    hold('equip');
    eq(gap.toast and gap.toast.rec, nil, 'offered before: the hint without Report');
    eq(#gap.pending, 1, 'not recorded again');
end);

test('the issue page: GitHub\'s new issue, title and body escaped', function ()
    fresh();
    local rec = { menu = 'equip', zone = 102, zoneName = 'La Theine', version = '0.9.3.3', profile = 'A&B', input = 'pad a (game)' };
    local url = gap.issueUrl(rec);
    eq(url:sub(1, #gap.URL + 7), 'https://github.com/NaturalGhast/xihq/issues/new?title=', 'the repository\'s new issue');
    eq(url:find('title=Unsupported%20menu%3A%20equip&body=', 1, true) ~= nil, true, 'title escaped');
    eq(url:find('Server%20profile%3A%20A%26B%0A', 1, true) ~= nil, true, '& and newlines escaped');
    eq(url:find(' ', 1, true), nil, 'no spaces');
    eq(gap.enc('a-b_c.d~e'), 'a-b_c.d~e', 'unreserved kept');
end);

test('Report: the picture on the clipboard first, then the page; the player submits', function ()
    fresh({ report = true, asked = true });
    hold('equip');
    for _ = 1, gap.HIDE_FRAMES do frame(); end
    W.shots[1].done('C:\\s\\xihq-menu_2026.12.09_101500.png');
    eq(gap.open(), true, 'opened: the oldest waiting');
    gap.send();
    eq(W.order, 'copy shell ', 'copied, then the browser');
    eq(W.copies[1], 'C:\\s\\xihq-menu_2026.12.09_101500.png', 'the picture copied');
    eq(W.shells[1].file:find('^https://github.com/NaturalGhast/xihq/issues/new%?') ~= nil, true, 'the page');
    eq(gap.toast.text, gap.COPIED, 'the toast: paste it');
    eq(gap.COPIED, 'Screenshot copied — Ctrl+V in the issue to attach.', 'its words');
    eq(#gap.pending, 0, 'reported: off the list');
    eq(gap.report, nil, 'the window closed');
end);

test('Report: the clipboard fails (Wine can): the toast says which file to drag in', function ()
    fresh({ report = true, asked = true });
    W.copyFails = true;
    hold('equip');
    for _ = 1, gap.HIDE_FRAMES do frame(); end
    W.shots[1].done('C:\\s\\xihq-menu_2026.12.09_101500.png');
    gap.open();
    gap.send();
    eq(gap.toast.text:find('xihq-menu_2026.12.09_101500.png', 1, true) ~= nil, true, 'the file named');
    eq(#W.shells, 1, 'the page opened all the same');
end);

test('Report without the picture: nothing copied', function ()
    fresh({ report = true, asked = true });
    hold('equip');
    for _ = 1, gap.HIDE_FRAMES do frame(); end
    W.shots[1].done('C:\\s\\a.png');
    gap.open();
    gap.report.include = false;
    gap.send();
    eq(#W.copies, 0, 'not copied');
    eq(#W.shells, 1, 'the page');
end);

test('Show file: Explorer with the file selected; under Wine the folder through winebrowser, else the shell', function ()
    fresh();
    gap.showFile('C:\\s\\x.png');
    eq(W.shells[1].file, 'explorer.exe', 'Explorer');
    eq(W.shells[1].params, '/select,"C:\\s\\x.png"', 'the file selected');
    fresh();
    W.wine = true;
    gap.showFile('C:\\s\\x.png');
    eq(W.shells[1].file, 'winebrowser.exe', 'winebrowser');
    eq(W.shells[1].params, '"C:\\s\\"', 'the folder');
    W.shells[1].done(false);
    eq(W.shells[2].file, 'C:\\s\\', 'winebrowser failed: the folder through the shell');
end);

test('Retake: the window steps aside, the screen captured after a few seconds', function ()
    fresh({ report = true, asked = true });
    hold('equip');
    for _ = 1, gap.HIDE_FRAMES do frame(); end
    W.shots[1].done('C:\\s\\one.png');
    gap.open();
    gap.retake();
    eq(gap.hiding(), true, 'stepped aside');
    eq(math.ceil(gap.retakeIn()), gap.RETAKE_DELAY, 'the countdown');
    frame(gap.RETAKE_DELAY + 0.1);
    for _ = 1, gap.HIDE_FRAMES do frame(); end
    eq(#W.shots, 2, 'captured again');
    W.shots[2].done('C:\\s\\two.png');
    eq(gap.report.shot, 'C:\\s\\two.png', 'the new picture');
    eq(gap.hiding(), false, 'back');
end);

test('a recent screenshot instead: the newest first, PNGs only', function ()
    fresh();
    W.dir = { 'Natghast_2026.12.09_091551.png', 'xihq-menu_2026.12.09_101500.png', 'notes.txt',
        'Natghast_2026.12.08_235959.png', 'Natghast_2026.12.09_101500-2.png' };
    local r = gap.recent(3);
    eq(#r, 3, 'three');
    eq(r[1], 'Natghast_2026.12.09_101500-2.png', 'newest');
    eq(r[2], 'xihq-menu_2026.12.09_101500.png', 'then');
    eq(r[3], 'Natghast_2026.12.09_091551.png', 'then');
    local rec = { include = false };
    gap.pick(rec, r[3]);
    eq(rec.shot, 'C:\\Game\\Ashita\\screenshots\\Natghast_2026.12.09_091551.png', 'picked: its path');
    eq(rec.include, true, 'and included');
    eq(gap.stampOf(r[1]), '10:15:00', 'shown by its time');
end);

test('the question: asked once, the answer kept; off means nothing is offered', function ()
    fresh();
    gap.askTick(false);
    eq(gap.asking, nil, 'not while not free');
    gap.askTick(true);
    eq(gap.asking ~= nil, true, 'asked');
    gap.answer(false);
    eq(W.u.menu_report, false, 'No: off');
    eq(W.u.menu_report_asked, true, 'answered');
    gap.askTick(true);
    eq(gap.asking, nil, 'never again');
    eq(gap.QUESTION, "Help find menus XI:HQ doesn't cover yet?", 'its words');
    eq(require('modules.ui.prompts').ORDER[#require('modules.ui.prompts').ORDER], 'menugap', 'after the other prompts');
end);

test('the last input: the key or button and its bind, nothing typed', function ()
    li.reset();
    eq(li.text(), 'none', 'none yet');
    li.note('pad', 'a', 'confirm');
    eq(li.text(), 'pad a (confirm)', 'a pad button');
    local keys = require('modules.keys.init');
    keys.init({ enabled = true, preset = 'game', turn_rate = 180, binds = {} }, function () end);
    keys.imguiIO = function () return { WantTextInput = false }; end
    keys.noteInput(0x17);   -- I
    eq(li.last.device, 'key', 'a key');
    eq(li.last.name, 'I', 'its name');
    li.reset();
    keys.imguiIO = function () return { WantTextInput = true }; end
    keys.noteInput(0x17);
    eq(li.last, nil, 'typing in a text box: not noted');
end);

test('the clipboard\'s DIB: 32-bit, bottom row first', function ()
    local clip = require('lib.clip');
    local h = clip.header(1920, 1080);
    eq(h.size, 40, 'BITMAPINFOHEADER');
    eq(h.h, 1080, 'positive height: bottom-up');
    eq(h.bits, 32, '32 bits');
    eq(h.image, 1920 * 1080 * 4, 'its size');
    eq(clip.sourceRow(0, 1080), 1079, 'first DIB row: the picture\'s last');
    eq(clip.sourceRow(1079, 1080), 0, 'last: its first');
end);

test('a game menu the player chose (XIHQ\'s shop / auction / trade window off): not a gap, nor what opens from it', function ()
    fresh();
    gap.choose();            -- (the shop's packet, its window off) in the world
    frame(0.5);
    hold('shopbuy', 0.5);
    eq(gap.toast, nil, 'the game\'s shop: chosen');
    hold('shopnum', 0.5);
    eq(gap.toast, nil, 'and what opens from it');
    hold('', 0.2);
    hold('equip', 0.5);
    eq(gap.toast and gap.toast.text, gap.HINT, 'back in the world: the next uncovered menu is a gap again');
    fresh();
    gap.choose();
    frame(gap.CHOSEN_FOR + 1);   -- chosen, but no menu came
    hold('equip', 0.5);
    eq(gap.toast and gap.toast.text, gap.HINT, 'a while later: a gap');
    fresh();
    hold('trade', 0.1);          -- the trade menu already up when its packet comes
    gap.choose();
    frame(0.5);
    eq(gap.toast, nil, 'the menu up: chosen');
end);

test('the pad: "To the open windows" opens the report while the hint offers it; the hint names its button', function ()
    fresh({ report = true, asked = true });
    eq(gap.padReport(), nil, 'no hint: nothing');
    hold('equip', 0.5);
    eq(gap.toast.rec ~= nil, true, 'offered');
    eq(gap.padReport(), true, 'the report window');
    eq(gap.report and gap.report.menu, 'equip', 'for that menu');
    eq(gap.toast, nil, 'the hint gone');
    fresh({ report = true, asked = true });
    hold('equip', 0.5);
    hold('', 0.1);
    frame(gap.LINGER + 1);
    eq(gap.padReport(), nil, 'the hint gone by: the windows as before');
    fresh({ report = false, asked = true });
    hold('equip', 0.5);
    eq(gap.padReport(), nil, 'reports off: the windows as before');
end);

test('/xihq menugap shots off: the report without a capture; on again: captured', function ()
    fresh({ report = true, asked = true });
    gap.command({ 'xihq', 'menugap', 'shots', 'off' });
    hold('equip', 0.5);
    eq(#W.shots, 0, 'nothing taken');
    eq(gap.pending[1].shotErr, 'screenshots off', 'said why');
    eq(gap.toast.rec ~= nil, true, 'still offered');
    gap.command({ 'xihq', 'menugap', 'shots', 'on' });
    eq(gap.noShots, false, 'on again');
end);

test('the hint stays while its menu is open, then 8 s; the pointer on it holds it; other notes: 6 s', function ()
    fresh();
    hold('equip', 0.5);
    local t = gap.toast;
    eq(t and t.menu, 'equip', 'the hint knows its menu');
    hold('equip', 30);
    eq(gap.toastAlpha(t, W.t) ~= nil, true, '30 s with the menu open: still there');
    hold('equipsub', 5);
    eq(gap.toastAlpha(t, W.t) ~= nil, true, 'a menu opened from it: still there');
    hold('', 0.1);
    eq(gap.toastAlpha(t, W.t) ~= nil, true, 'the menu shut: still there');
    W.t = W.t + 7.4;
    eq(gap.toastAlpha(t, W.t) ~= nil, true, '7.5 s after: still there (fading)');
    t.hover = true;
    W.t = W.t + 20;
    eq(gap.toastAlpha(t, W.t), 1, 'the pointer on it: held, full');
    t.hover = false;
    eq(gap.toastAlpha(t, W.t) ~= nil, true, 'the pointer off');
    W.t = W.t + 7;
    eq(gap.toastAlpha(t, W.t) ~= nil, true, 'then 8 s again');
    W.t = W.t + 1.5;
    eq(gap.toastAlpha(t, W.t), nil, 'then gone');
    local note = { text = gap.COPIED, at = W.t };
    eq(gap.toastAlpha(note, W.t + 5) ~= nil, true, 'a note: shown');
    eq(gap.toastAlpha(note, W.t + 6.5), nil, 'a note: 6 s');
end);

test('the pad\'s Report works for as long as the hint is up (its menu open)', function ()
    fresh({ report = true, asked = true });
    hold('equip', 0.5);
    hold('equip', 20);
    eq(gap.padReport(), true, '20 s in, the menu open: the report window');
end);

test('the queue: kept per character, read back after a reload; Report, Skip and Delete take an entry off', function ()
    fresh({ report = true, asked = true });
    hold('equip', 0.5);
    for _ = 1, gap.HIDE_FRAMES do frame(); end
    W.shots[1].done('C:\\Game\\Ashita\\screenshots\\xihq-menu_2026.12.09_100000.png');
    hold('', 0.2);
    hold('bank', 0.5);
    eq(#W.u.menu_queue, 2, 'both kept in the settings');
    eq(W.u.menu_queue[1].menu, 'equip', 'oldest first');
    eq(W.u.menu_queue[1].shot, 'C:\\Game\\Ashita\\screenshots\\xihq-menu_2026.12.09_100000.png', 'with its screenshot');
    eq(W.u.menu_queue[1].at, 1765300000, 'and when');
    eq(W.u.menu_queue[1].zoneName, 'La Theine Plateau', 'and the zone');
    -- a reload: the session's list gone, the settings kept
    gap.pending, gap.loaded = {}, false;
    eq(gap.unreviewed(), 2, 'read back');
    local first, second = gap.pending[1], gap.pending[2];
    eq(first.menu, 'equip', 'in order');
    eq(first.zone, 102, 'its zone');
    eq(gap.hasShot(first), true, 'its screenshot there');
    W.missing = { [first.shot] = true };
    eq(gap.hasShot(first), false, 'deleted: no screenshot');
    eq(gap.body(first):find('Paste', 1, true), nil, 'nor in the text: nothing about pasting');
    eq(gap.send(first), true, 'still reported');
    eq(#W.copies, 0, 'nothing to copy');
    eq(#W.shells, 1, 'the page opened');
    eq(gap.unreviewed(), 1, 'reported: off the list');
    eq(#W.u.menu_queue, 1, 'and off the settings');
    gap.dismiss(second);
    eq(gap.unreviewed(), 0, 'skipped: off');
    eq(#W.u.menu_queue, 0, 'kept empty');
end);

test('Delete: the entry and XIHQ\'s capture go; a screenshot the player picked stays', function ()
    fresh({ report = true, asked = true });
    hold('equip', 0.5);
    hold('', 0.2);
    hold('bank', 0.5);
    local a, b = gap.pending[1], gap.pending[2];
    a.shot = 'C:\\Game\\Ashita\\screenshots\\xihq-menu_2026.12.09_100000.png';
    b.shot = 'C:\\Game\\Ashita\\screenshots\\Natghast_2026.12.09_100000.png';
    gap.delete(a);
    gap.delete(b);
    eq(gap.unreviewed(), 0, 'both gone');
    eq(#W.removed, 1, 'one file removed');
    eq(W.removed[1], a.shot, 'the capture');
end);

test('/xihq report: one waiting opens its report; more opens the list', function ()
    fresh({ report = true, asked = true });
    hold('equip', 0.5);
    gap.command({ 'xihq', 'report' });
    eq(gap.report ~= nil, true, 'one: the report');
    eq(gap.listWanted, false, 'not the list');
    gap.close();
    hold('', 0.2);
    hold('bank', 0.5);
    gap.command({ 'xihq', 'report' });
    eq(gap.listWanted, true, 'two: the list');
end);

test('the dot\'s rule: on while any wait, off once none; the Reporter\'s name', function ()
    fresh({ report = true, asked = true });
    eq(gap.waiting(), false, 'none: off');
    hold('equip', 0.5);
    eq(gap.waiting(), true, 'one: on');
    gap.dismiss(gap.pending[1]);
    eq(gap.waiting(), false, 'reviewed: off');
    eq(gap.TITLE, 'Unsupported Menu Reporter', 'the opt-in question and messages say its name');
end);

test('the dot: new or unreviewed only; the Reporter shown marks them seen (kept); a new menu brings it back', function ()
    fresh({ report = true, asked = true });
    hold('equip', 0.5);
    eq(gap.waiting(), true, 'added: the dot');
    eq(gap.markSeen(gap.pending), 1, 'the Reporter shows it: seen');
    eq(gap.waiting(), false, 'the dot goes');
    eq(gap.unreviewed(), 1, 'still listed until reported, skipped or deleted');
    hold('', 0.2);
    hold('bank', 0.5);
    eq(gap.waiting(), true, 'a new menu: the dot again');
    eq(W.u.menu_queue[1].seen, true, 'the seen one kept as seen');
    eq(W.u.menu_queue[2].seen, nil, 'the new one not');
    gap.pending, gap.loaded = {}, false;   -- a reload
    eq(gap.unreviewed(), 2, 'both read back');
    eq(gap.pending[1].seen, true, 'seen kept');
    eq(gap.waiting(), true, 'the new one still brings the dot');
    gap.open(gap.pending[2]);
    eq(gap.waiting(), false, 'its report opened: seen too');
    gap.close();
end);

test('Report says how the screenshot gets in: Ctrl+V, only when one goes with it', function ()
    fresh({ report = true, asked = true });
    hold('equip', 0.5);
    local rec = gap.pending[1];
    rec.shot = 'C:\\Game\\Ashita\\screenshots\\xihq-menu_2026.12.09_100000.png';
    local mr = { hasShot = gap.hasShot };
    eq(gap.body(rec):find(gap.PASTE_LINE, 1, true) ~= nil, true, 'the issue: where to paste');
    eq(gap.REPORT_SHOT, 'Opens a GitHub issue. Your screenshot is copied: press Ctrl+V in the issue to attach it.', 'the button\'s words');
    eq(gap.SHOW_FILE_TIP, 'Or drag this file into the issue.', 'Show file\'s');
    rec.include = false;
    eq(gap.body(rec):find('Ctrl+V', 1, true), nil, 'not included: nothing about pasting');
    eq(gap.REPORT_PLAIN:find('Ctrl+V', 1, true), nil, 'nor under the buttons');
end);

return results;
