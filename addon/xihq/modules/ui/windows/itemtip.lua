--[[
* XIHQ - an item's tooltip, laid out as XIV's: UNIQUE / UNTRADABLE over the icon and name, what it is and how
* many you have, its main numbers big over thin bars (with the difference from what you wear), item level, the
* jobs (green when yours can use it) and level, its bonuses and augments, what it sells for, and what a click
* does. All from XI's own data: the item's resource, its description (where XI keeps DEF and the bonuses),
* its flags, and the bag it is in. Hold Alt to hide it.
--]]

local imgui = require('imgui');
local theme = require('modules.ui.theme');
local W     = require('modules.ui.widgets');
local game  = require('modules.ui.game');
local debug = require('lib.debug');

local M = {};

M.WIDTH = 380;   -- the least width (1080p px)

-- The item flags (ItemFlags in Ashita's SDK) a tooltip shows.
M.RARE, M.EX, M.NO_SALE, M.NO_AUCTION = 0x8000, 0x4000, 0x1000, 0x0040;

-- What a weapon is, by its skill.
M.SKILLS = { [1] = 'Hand-to-Hand', [2] = 'Dagger', [3] = 'Sword', [4] = 'Great Sword', [5] = 'Axe', [6] = 'Great Axe',
    [7] = 'Scythe', [8] = 'Polearm', [9] = 'Katana', [10] = 'Great Katana', [11] = 'Club', [12] = 'Staff',
    [25] = 'Archery', [26] = 'Marksmanship', [27] = 'Throwing', [41] = 'String Instrument', [42] = 'Wind Instrument',
    [45] = 'Handbell', [48] = 'Fishing Rod' };
-- What other items are, by their type.
M.TYPES = { [1] = 'Item', [2] = 'Key Item', [3] = 'Fish', [6] = 'Linkshell', [7] = 'Usable Item', [8] = 'Crystal',
    [9] = 'Currency', [10] = 'Furnishing', [11] = 'Seed', [12] = 'Flowerpot', [13] = 'Automaton Attachment',
    [14] = 'Mannequin', [15] = 'Book', [18] = 'Soul Plate', [19] = 'Reflector', [24] = 'Voucher', [25] = 'Rune',
    [26] = 'Evolith', [27] = 'Storage Slip', [30] = 'Instinct' };
-- Gear slots shown by a kinder name than the slot's own.
local SLOT_NAMES = { [0] = 'Weapon', [1] = 'Shield', [2] = 'Ranged', [3] = 'Ammo', [11] = 'Earring', [12] = 'Earring',
    [13] = 'Ring', [14] = 'Ring' };

M.sellPrice = {};   -- item id -> gil each, learned when a shop said what it sells for (this session)

---Gear: an item worn in a slot (weapons and armour).
function M.isGear(r) return r ~= nil and (r.Type == 4 or r.Type == 5) and (r.Slots or 0) ~= 0; end

---What the item is: a weapon's kind, gear's slot, or what other items are.
function M.category(r)
    if not r then return ''; end
    if r.Type == 4 and M.SKILLS[r.Skill or 0] then return M.SKILLS[r.Skill]; end
    local slot = game.slotFor(r);
    if slot and (r.Type == 4 or r.Type == 5) then
        if slot == 1 and r.Type == 5 then return 'Shield'; end
        return SLOT_NAMES[slot] or game.SLOTS[slot].label;
    end
    if bit.band(r.Flags or 0, 0x0080) ~= 0 then return 'Scroll'; end
    return M.TYPES[r.Type or 0] or 'Item';
end

---The jobs that can use it ('All Jobs' for every one), or nil for none named.
function M.jobList(mask)
    if not mask or mask == 0 then return nil; end
    local all, out = true, {};
    for j = 1, #game.JOBS do
        if bit.band(mask, bit.lshift(1, j)) ~= 0 then out[#out + 1] = game.JOBS[j]; else all = false; end
    end
    if all then return 'All Jobs'; end
    return table.concat(out, ' ');
end

---The races that can wear it, or nil when all can.
function M.raceList(mask)
    if not mask or mask == 0 or bit.band(mask, 0x1FE) == 0x1FE then return nil; end
    local out, seen = {}, {};
    for i = 1, 8 do
        if bit.band(mask, bit.lshift(1, i)) ~= 0 then
            local name = game.RACES[i];
            local both = (name == 'Hume' or name == 'Elvaan' or name == 'Tarutaru');
            local pair = both and (i % 2 == 1 and i + 1 or i - 1);
            if pair and bit.band(mask, bit.lshift(1, pair)) == 0 then name = name .. ' ' .. game.GENDER[i]; end
            if not seen[name] then seen[name] = true; out[#out + 1] = name; end
        end
    end
    return table.concat(out, ', ');
end

---Your main job and its level.
function M.me()
    local ok, p = pcall(function () return AshitaCore:GetMemoryManager():GetPlayer(); end);
    if not ok or not p then return 0, 0; end
    return p:GetMainJob() or 0, p:GetMainJobLevel() or 0;
end

---Whether your main job may use it, and whether your level is enough.
function M.canUse(r, job, level)
    local jobOk = (r.Jobs or 0) == 0 or (job > 0 and bit.band(r.Jobs, bit.lshift(1, job)) ~= 0);
    return jobOk, (r.Level or 0) <= (level or 0);
end

-- "Name+N" runs (HP+12 MP+12, "Store TP"+3, Haste+3%): their pairs, or nil when the line is something else.
local function statPairs(line)
    local out, pos = {}, 1;
    while pos <= #line do
        local a, b, name, val = line:find('^%s*([^%+%-:]-[^%s%+%-:])%s*([%+%-]%d+%%?)', pos);
        if not a then break; end
        out[#out + 1] = name .. val;
        pos = b + 1;
    end
    if #out == 0 or line:sub(pos):match('%S') then return nil; end
    return out;
end
M.statPairs = statPairs;

---A line of an item's description as XIV writes it (modules/ui/tiptext): "Additional effect:" and the like in
---green, element words, actions and statuses in colour; plain wrapped text when it can't.
function M.textRow(text)
    local ok, row = pcall(function () return require('modules.ui.tiptext').line(text, 14); end);
    if ok and row then return row; end
    return { text, theme.C.text, 14, wrap = true };
end

---A bonus as a column: an element's ("Fire+20", the game's icon in its description) as its icon and "+20".
function M.bonusCol(b)
    local word, val = b:match('^(%a+)([%+%-]%d+%%?)$');
    local id = word and require('modules.ui.elements').id(word);
    if id and word:lower() ~= 'holy' then return { val, element = id, word = word }; end
    return { b };
end

---XI's description, read: the main numbers (DEF, DMG, Delay), the bonuses ("Name+N" runs) and the other lines.
function M.parse(desc)
    local out = { bonus = {}, text = {} };
    for _, line in ipairs(require('lib.xichars').unwrap(desc)) do   -- the game's wrapped lines joined
        local rest = line;
        rest = rest:gsub('DMG:%s*(%d+)', function (v) out.dmg = tonumber(v); return ''; end, 1);
        rest = rest:gsub('Delay:%s*(%d+)', function (v) out.delay = tonumber(v); return ''; end, 1);
        rest = rest:gsub('DEF:%s*(%d+)', function (v) out.def = tonumber(v); return ''; end, 1);
        rest = rest:gsub('^%s+', ''):gsub('%s+$', '');
        if rest ~= '' then
            local p = statPairs(rest);
            if p then for _, b in ipairs(p) do out.bonus[#out.bonus + 1] = b; end
            else out.text[#out.text + 1] = rest; end
        end
    end
    return out;
end

-- How many you have in every bag, counted at most once a second.
M.totals = {};
M.now = function () return os.clock(); end
function M.total(id)
    local c = M.totals[id];
    local now = M.now();
    if c and now - c.at < 1 then return c.n; end
    local n = 0;
    local ok = pcall(function ()
        local inv = AshitaCore:GetMemoryManager():GetInventory();
        local bags = {};
        for _, b in ipairs(game.BAGS) do bags[#bags + 1] = b.id; end
        for b = 13, 16 do bags[#bags + 1] = b; end
        for _, bag in ipairs(bags) do
            local max = inv:GetContainerCountMax(bag) or 0;
            for i = 1, max do
                local it = inv:GetContainerItem(bag, i);
                if it and it.Id == id then n = n + (it.Count or 1); end
            end
        end
    end);
    if not ok then n = 0; end
    M.totals[id] = { at = now, n = n };
    return n;
end

-- Augments: the game's own reading of the item's extra data (as Ashita's ffxi.itemdata does it), named from
-- Ashita's augment strings. Nil when it can't (then none are listed).
M.augmentName = function (index)
    local rm = AshitaCore:GetResourceManager();
    for _, tbl in ipairs({ 'augments', 'augments.names' }) do
        local ok, s = pcall(rm.GetString, rm, tbl, index);
        if ok and type(s) == 'string' and s ~= '' then return s; end
    end
    return nil;
end
M.readAugments = function (item, r)
    local ok, itemdata = pcall(require, 'ffxi.itemdata');
    if not ok or type(itemdata) ~= 'table' or not itemdata.parse_augments then return nil; end
    return itemdata.parse_augments(item, r);
end
---extra: the item's extra data as the server sent it (another player's gear, checked), in place of bag and index.
function M.augments(bag, index, r, extra)
    if not M.isGear(r) then return nil; end
    local okI, item;
    if type(extra) == 'string' and #extra >= 12 then
        okI, item = true, { Id = r.Id, Extra = extra };
    elseif bag and index then
        okI, item = pcall(function () return AshitaCore:GetMemoryManager():GetInventory():GetContainerItem(bag, index); end);
    end
    if not okI or not item or not item.Extra then return nil; end
    local okA, list = pcall(M.readAugments, item, r);
    if not okA or type(list) ~= 'table' or #list == 0 then return nil; end
    local out = {};
    for _, a in ipairs(list) do
        local name = M.augmentName(a.index);
        if name then
            if name:find('%%d') then out[#out + 1] = (name:gsub('%%d', tostring(a.value)));
            else out[#out + 1] = name .. ((a.value or 0) >= 0 and '+' or '') .. tostring(a.value or 0); end
        elseif not M.augWarned then
            M.augWarned = true;
            debug.log('itemtip: augment %s (value %s) has no name in Ashita\'s strings', tostring(a.index), tostring(a.value));
        end
    end
    return #out > 0 and out or nil;
end

---Gear with a timer (Warp Ring...): the line on its use, '(Next use 12:34', 'Ready'...) and its charges, as a
---'pair' row (nil when its data can't be read), then what it is: its reuse and equip wait (and its charge limit
---when the first row has none), a dim 'pair' row (nil with nothing to say); nil, nil for other items. From the
---copy at o.bag / o.index, else the one that matters (worn, or soonest).
function M.timerRow(r, o)
    if not r or not game.charged(r) then return nil, nil; end
    local ok, row, info = pcall(function ()
        local ir = require('modules.ui.itemrecast');
        local e = (o and o.bag and o.index) and ir.at(o.bag, o.index) or ir.best(r.Id);
        local s = ir.now(e);
        local reuse, equip, max = ir.limits(r);
        local first;
        if s then
            local words, kind = ir.words(s);
            local col = kind == 'good' and theme.C.good or (kind == 'bad' and theme.C.bad or theme.C.accent);
            first = { rich = 'pair', words, ir.chargesText(s), lcol = col, rcol = theme.C.text };
        end
        local right = equip;
        if not first and max then right = ('Charges %d'):format(max) .. (equip and ('  ·  ' .. equip) or ''); end
        local second;
        if reuse or right then
            second = { rich = 'pair', reuse or right, reuse and right or nil, lcol = theme.C.dim, rcol = theme.C.dim };
        end
        return first, second;
    end);
    if not ok then return nil, nil; end
    return row, info;
end

---The difference shown after a main number: '(+n)' green when better, '(-n)' red when worse; lower is better
---for delay.
local function diff(now, worn, lowerBetter)
    if not now or not worn or now == worn then return nil; end
    local d = now - worn;
    local better = (d > 0) ~= (lowerBetter == true);
    return ('(%s%d)'):format(d > 0 and '+' or '-', math.abs(d)), better and theme.C.good or theme.C.bad;
end

---What it is compared with: o.compare (false: nothing), else what you wear in its slot (not when it's worn).
local function compareWith(r, o)
    if o.compare == false or o.worn then return nil; end
    if o.compare then return o.compare; end
    if not M.isGear(r) then return nil; end
    local slot = game.slotFor(r);
    local ok, eq = pcall(game.equipped, slot);
    if not ok or not eq or eq.id == r.Id then return nil; end
    return eq;
end

---The tooltip's rows for an item (r: its resource). o: { note (a line under what it is), count (the stack),
---hint = text or { text, colour } (what a click does), compare = an item worn ({ name, res }) or false,
---worn (it is worn), bag, index (where it is: for augments), extra (its extra data: gear checked, for augments) }. Returns rows, opts for W.tip.
function M.lines(r, o)
    o = o or {};
    if not r then return { { o.note or 'Unknown item', theme.C.dim } }, nil; end
    local lines = {};
    local function add(l) lines[#lines + 1] = l; end
    local flags = r.Flags or 0;
    local tags = {};
    if bit.band(flags, M.RARE) ~= 0 then tags[#tags + 1] = 'UNIQUE'; end
    if bit.band(flags, M.EX) ~= 0 then tags[#tags + 1] = 'UNTRADABLE'; end
    if #tags > 0 then add({ rich = 'tags', table.concat(tags, '   ') }); end
    local okIcon, icon = pcall(function () return require('modules.ui.gfx').item(r.Id); end);
    add({ rich = 'head', icon = okIcon and icon or false, name = game.text(r.Name), col = theme.C.title });
    -- what it is, and how many
    local total = r.Id and M.total(r.Id) or 0;
    local count;
    if (r.StackSize or 1) > 1 and o.count and o.count > 0 then
        count = ('%d/%d  (Total: %d)'):format(o.count, r.StackSize, math.max(total, o.count));
    else
        count = ('(Total: %d)'):format(math.max(total, o.count or 0));
    end
    add({ rich = 'pair', M.category(r), count });
    if o.note then add({ o.note, theme.C.dim, 12 }); end
    local timer, limits = M.timerRow(r, o);   -- gear you use: when it can be used, its charges, its reuse and wait
    if timer then add(timer); end
    if limits then add(limits); end
    local d = M.parse(game.text(r.Description));
    local gear = M.isGear(r);
    local job, level = M.me();
    if gear then
        -- the main numbers, against what you wear
        local w = compareWith(r, o);
        local wd = w and w.res and M.parse(game.text(w.res.Description)) or {};
        local stats = { rich = 'stats' };
        local function stat(label, v, wv, lower)
            if not v then return; end
            local t, c = diff(v, wv, lower);
            stats[#stats + 1] = { label, tostring(v), t, c };
        end
        local dmg = d.dmg or ((r.Damage or 0) > 0 and r.Damage or nil);
        local delay = d.delay or ((r.Delay or 0) > 0 and r.Delay or nil);
        stat('Damage', dmg, wd.dmg);
        stat('Delay', delay, wd.delay, true);
        stat('Defense', d.def, wd.def);
        if #stats > 0 then add(stats); end
        if (r.ItemLevel or 0) > 0 then add({ ('ITEM LEVEL %d'):format(r.ItemLevel), theme.C.title, 16, true }); end
        local jobOk, lvlOk = M.canUse(r, job, level);
        local jobs = M.jobList(r.Jobs);
        if jobs then add({ jobs, jobOk and theme.C.good or theme.C.text, 14 }); end
        if (r.Level or 0) > 0 then add({ ('Lv. %d'):format(r.Level), (jobOk and lvlOk) and theme.C.good or theme.C.text, 14 }); end
        local races = M.raceList(r.Races);
        if races then add({ races, theme.C.text, 13 }); end
        if #d.bonus > 0 or #d.text > 0 then
            add({ rich = 'section', 'Bonuses' });
            if #d.bonus > 0 then
                local cols = { rich = 'cols' };
                for _, b in ipairs(d.bonus) do cols[#cols + 1] = M.bonusCol(b); end
                add(cols);
            end
            for _, t in ipairs(d.text) do add(M.textRow(t)); end
        end
        local augs = M.augments(o.bag, o.index, r, o.extra);
        if augs then
            add({ rich = 'section', 'Augments' });
            local cols = { rich = 'cols' };
            for _, a in ipairs(augs) do cols[#cols + 1] = { a, theme.C.accent }; end
            add(cols);
        end
    else
        local text = game.text(r.Description);
        if text ~= '' then
            add({ rich = 'rule' });
            for _, line in ipairs(require('lib.xichars').unwrap(text)) do add(M.textRow(line)); end
        end
        if (r.Level or 0) > 0 then
            local jobOk, lvlOk = M.canUse(r, job, level);
            add({ ('Lv. %d'):format(r.Level), (jobOk and lvlOk) and theme.C.good or theme.C.text, 14 });
        end
    end
    -- selling
    local sale;
    if bit.band(flags, M.NO_SALE) ~= 0 then sale = 'Unsellable';
    elseif r.Id and M.sellPrice[r.Id] then sale = ('Sells for %d gil'):format(M.sellPrice[r.Id]); end
    local market = bit.band(flags, M.NO_AUCTION) ~= 0 and 'Market Prohibited' or nil;
    if sale or market then
        add({ rich = 'rule' });
        add({ rich = 'pair', sale or market, sale and market or nil });
    end
    local h = o.hint;
    if h then
        if type(h) == 'string' then h = { h, theme.C.dim }; end
        add('');
        add({ h[1], h[2] or theme.C.dim, 12 });
    end
    return lines, { width = M.WIDTH, foot = { { 'Alt Key', theme.C.accent }, { '  Hide item details', theme.C.text } } };
end

---True while Alt is held: item details hidden.
function M.altHeld()
    local ok, io = pcall(imgui.GetIO);
    return ok and io ~= nil and io.KeyAlt == true;
end

---The tooltip's last line for an item in a bag: what a double-click does, or why it does nothing.
function M.hintFor(it, worn)
    local act, why = game.action(it, worn);
    if act == 'equip' then return { 'Double-click: equip  ·  Right-click: more', theme.C.dim }; end
    if act == 'use' then return { 'Double-click: use  ·  Right-click: more', theme.C.dim }; end
    if act == 'unequip' then return { 'Double-click: take off  ·  Right-click: more', theme.C.accent }; end
    if why then return { why, worn and theme.C.accent or theme.C.bad }; end
    return nil;
end

---Shows an item's tooltip by the mouse this frame (see M.lines for o). Not while Alt is held.
function M.tip(r, o)
    if M.altHeld() then return; end
    W.tip(M.lines(r, o));
end

---An item's tooltip (its id) drawn at once at x, y (where it doesn't fit: ending left of `left`). True when shown.
function M.pin(id, x, y, left)
    local r = game.itemRes(id);
    if not r or M.altHeld() then return false; end
    W.tip(M.lines(r), { at = { x, y, left } });
    W.drawTip();
    return true;
end

---For the chat log: the tooltip of an item (its id) hovered there, drawn at once. True when shown.
function M.hover(id, o)
    local r = game.itemRes(id);
    if not r or M.altHeld() then return false; end
    W.tip(M.lines(r, o));
    W.drawTip();
    return true;
end

return M;
