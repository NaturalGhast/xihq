--[[
* XIHQ - the Mog House Moogle's menus in XIHQ's windows: the game's "myroom" menu (Storage, Delivery Box,
* Change Jobs, Gardening, Layout, Open Mog House, Remodel), its Storage list ("storage") and Change Jobs
* ("jobchang", then the job list "jobcsel") and Delivery Box ("mogpost": Receive / Send). The game's own menus
* stay open underneath and do the work; XIHQ shows them and answers them as a player would. The bags themselves
* (Mog Safe, Satchel, Wardrobe ...) open in XIHQ's own window, which moves items with the game's item-move packet
* (windows/mogstore); Receive and Send open XIHQ's Delivery Box, which speaks to the server itself
* (modules/ui/delivery, windows/delivery). The game's own item and delivery windows never open.
*
* Worked out from FFXiMain.dll's code (memory dump, 2026-12-07; RVAs):
*   - Each of these menus is a game window (the entry gamestate / nativehide find): its cursor is the row
*     under it, a u16 at +0x4C (rows count from 1), how many rows at +0x58. Its rows are items in a list at
*     +0x14 (node: +0 next, +0x10 the item, +0x14 set when dropped); an item: u16 +0 its kind (1 = a row),
*     u16 +0x3A its number, +0x10 its state and +0x18 its resting state (5 = greyed: Enter only buzzes).
*   - Moving the cursor (0x11A320): the row left gets +0x24 = 0 and (unless greyed) its resting state back
*     (+0x10 = +0x18, u16 +0x28 = 0); the row reached gets +0x24 = 1 and (unless greyed) state 3, +0x28 = 0;
*     then +0x4C. Enter (0x119825) passes the row at +0x4C to the menu's own handler; Esc closes it.
*   - "myroom" (handler 0x146860): row 1 opens "storage", 2 "mogpost" (Delivery Box), 3 "jobchang",
*     4 /garden, 5 /layout, 6 opens or closes the house to your party, 7 "roomlist" (Remodel).
*   - "storage" (0x147270): rows 1-15 open Mog Safe, Mog Safe 2, Storage, Mog Locker, Satchel, Sack, Case,
*     Wardrobe 1-8 (bags 1, 9, 2, 4, 5, 6, 7, 8, 10-16). Its look-only form (14 rows, no Storage) is the same
*     menu object under "storage2".
*   - "mogpost" (0x147020): row 1 Receive (the game's /mailbox), row 2 Send (/sendpost).
*   - "jobchang" (0x146DD0): row 1 Main Job, 2 Support Job, both opening "jobcsel" (or "jobcselu"), whose rows
*     are the jobs by number (1-23); Enter on one is the game's own job change (0x146E90).
*   - "mogext" (0x146B60): the Moogle away from your own house: row 1 the look-only Storage ("storage2"),
*     2 "mogpost", 3 "jobchang".
*   - "roomlist" (Remodel; a list window, helper 0x1D7D10, kept in a global the signature REMODEL finds): its
*     rows are entries at helper +0x5C (0x54 bytes each; count +0x58): +0x28 the row's text (the game's, from
*     its string table 12), +0x08 its colour (0x80404040 greyed), +0x48 -> u16 +2 the house style (0: as it
*     is). The helper's window is at +8, scrolled by u16 +0x1E. Enter on a style the house can't take (byte
*     +0x51 clear) buzzes; otherwise the game asks Yes / No (modules/ui/confirm shows that).
*   - Gardening (/garden) and Layout (/layout) are modes of the game's house controller; their menus:
*     "plnt1"-"plnt6" (a flowerpot, by what's in it; handlers 0x208260-0x208650): Examine (packet 0x0FD),
*     Plant / Feed (pick a Mog Safe, then the item), Dry (0x0FF), Uproot (0x0FE, +8 = 1), Harvest (0x0FE,
*     +8 = 0), the last row closes. Dry, Uproot and Harvest ask Yes / No first.
*     "rmlo1" (0x1F5D20: Layout, Remove All, Back), "rmlo2" (a piece picked: Move, Remove, Layout, Remove All),
*     "rmlo4" (a mannequin: its equipment, then as rmlo2). Remove All asks Yes / No. Esc on rmlo1 leaves the
*     game in its furniture picker (no menu; the house controller's mode still 1); Esc there leaves Layout.
*     "bankmenu" (0x1D82E0): Mog Safe (bag 1) or Mog Safe 2 (bag 9), for Layout, Plant and Feed.
*   The house controller (global found by HOUSE): u16 +0x1C its mode, 1 Layout, 3 Gardening, else 0.
*   Row 6 of "myroom" opens the house (packet 0x0CB) when byte +0x40CF0 of the player's object (OPENED) is
*   clear, else closes it; open, Layout and Remodel are greyed.
*   - "mogdoor" (the exit door; helper vtable 0x3395A8, its global found by DOOR): +0x18 its level, 0 the four
*     choices (Stay, the area you came from / Leave, Change floors (+0x1A set when there's another floor),
*     Select an area), 1 the areas: +0x1C -> u16 zone ids (0 ends; +0x16 how many), the Mog Garden (0x118)
*     only when +0x19 is set. Its text is drawn by the helper (string table 9 = ROM/165/72.DAT; the areas
*     by their zone names). Enter on a row is the game's; Esc on the areas goes back to the four.
*   Their rows are pictures in the game (no text to read): the labels are XIHQ's. The help texts are the
*   game's (ROM/165/75.DAT; each row's id is in its menu, ROM/0/1.DAT).
* XIHQ reads all that, writes the cursor as the game's own move does, and presses Enter. Its bag windows
* replace the game's item windows; Enter on the Storage list opens them too, never the game's.
* Anything that doesn't read as expected is left to the game's own menu, drawn as before.
* Still the game's: the furniture placement itself (3D), the item lists Take Out / Plant / Feed open, and the
* exit door's menu ("mogdoor").
--]]

local debug = require('lib.debug');

local M = {
    enabled = false,   -- XIHQ's windows on and drawn: ui sets it each frame
    at = nil,          -- the menu shown: { name, entry, title, line, rows = { { id, label, help, off, bag, right } }, cursor }
    open = {},         -- the Moogle's menus open now: name -> entry
    leftToGame = {},   -- name -> entry: one XIHQ couldn't read, drawn by the game until it closes
    pending = nil,     -- an answer on its way: { entry, row, t }
    bag = nil,         -- the bag whose window is open (windows/mogstore), or nil
    post = nil,        -- the Delivery Box open: 1 Receive, 2 Send (windows/delivery), or nil
    closing = nil,     -- closing them all (the window's X): { t, tries }
    note = nil,        -- a line for the bag window: { text, t, bad }
    refused = nil,     -- a greyed row just chosen: { id, t, text }
};

local DIK_ESC, DIK_RETURN, DIK_NUMENTER = 0x01, 0x1C, 0x9C;
local DIK_UP, DIK_DOWN, DIK_LEFT, DIK_RIGHT = 0xC8, 0xD0, 0xCB, 0xCD;
M.STEP = 0.35;    -- after an Enter: no other answer until then
M.NOT_HERE = 'Not available here.';   -- a greyed row chosen (the help line says so)
M.ESC_STEP = 0.3; -- closing them all: between Escs
M.ESC_TRIES = 6;
M.PICKER_AFTER = 0.25;   -- the game's picker: up this long before its window shows

-- The game's window (see above).
M.CURSOR, M.COUNT, M.LIST = 0x4C, 0x58, 0x14;
M.ROW_KIND, M.ROW_ID, M.ROW_STATE, M.ROW_REST, M.ROW_LIT, M.ROW_ANIM = 0x00, 0x3A, 0x10, 0x18, 0x24, 0x28;
M.GREY, M.LIT = 5, 3;

M.MOGHOUSE = {
    { 'Storage', 'Check all items in your Mog Safe and other storage systems.' },
    { 'Delivery Box', 'Use the delivery system.' },
    { 'Change Jobs', 'Change jobs.' },
    { 'Gardening', 'Grow plants in flowerpots.' },
    { 'Layout', 'Rearrange the furniture in your Mog House.' },
    { 'Open Mog House', 'Open your Mog House to party and alliance members.' },   -- (or M.CLOSE_HOUSE)
    { 'Remodel', 'Change house style.' },
};
M.CLOSE_HOUSE = { 'Close Mog House', 'Close your Mog House to visitors.' };
-- Storage rows: { bag, label, help }
local SAFE = 'Leave items in the care of your moogle.';
local KEEP = function (what) return 'Remove or store items in your ' .. what .. '.'; end
M.STORAGE = {
    { 1, 'Mog Safe', SAFE }, { 9, 'Mog Safe 2', SAFE },
    { 2, 'Storage', 'Leave items in the extra storage space of your Mog House furniture.' },
    { 4, 'Mog Locker', 'View content of Mog Locker.' },
    { 5, 'Mog Satchel', KEEP('Mog Satchel') }, { 6, 'Mog Sack', KEEP('Mog Sack') }, { 7, 'Mog Case', KEEP('Mog Case') },
};
for k, bag in ipairs({ 8, 10, 11, 12, 13, 14, 15, 16 }) do
    M.STORAGE[#M.STORAGE + 1] = { bag, k == 1 and 'Mog Wardrobe' or ('Mog Wardrobe ' .. k), KEEP('Mog Wardrobe') };
end
-- The look-only form: no Storage row.
M.STORAGE2 = {};
for _, r in ipairs(M.STORAGE) do if r[1] ~= 2 then M.STORAGE2[#M.STORAGE2 + 1] = r; end end
M.JOBCHANGE = { { 'Main Job', 'Set your main job.' }, { 'Support Job', 'Set your support job.' } };
-- Menus with fixed rows: { label, help }
M.MOGEXT = { M.MOGHOUSE[1], M.MOGHOUSE[2], M.MOGHOUSE[3] };
M.SAFES = { { 'Mog Safe', 'Select furnishing from your Mog Safe.' }, { 'Mog Safe 2', 'Select furnishing from your Mog Safe 2.' } };
local P = {
    examine = { 'Examine', 'Check on how this plant is growing.' },
    plant   = { 'Plant Seeds', 'Sow seeds into this flowerpot.' },
    feed    = { 'Feed', 'Nourish this plant with a crystal.' },
    dry     = { 'Dry', 'Dry the plants and flowers growing in this flowerpot.' },
    uproot  = { 'Uproot', 'Abandon current attempt at gardening and dispose of flowerpot\'s contents.' },
    harvest = { 'Harvest', 'Gather this plant\'s yields.' },
    cancel  = { 'Back', 'Return.' },
};
M.PLANTS = {
    plnt1 = { P.examine, P.plant, P.cancel },
    plnt2 = { P.examine, P.dry, P.uproot, P.cancel },
    plnt3 = { P.examine, P.feed, P.dry, P.uproot, P.cancel },
    plnt4 = { P.examine, P.harvest, P.dry, P.uproot, P.cancel },
    plnt5 = { P.examine, P.harvest, P.cancel },
    plnt6 = { P.examine, P.uproot, P.cancel },
};
local L = {
    place  = { 'Layout', 'Place a piece of furniture in your Mog House.' },
    clear  = { 'Remove All', 'Clear away all furnishings from this floor of your Mog House.' },
    back   = { 'Back', 'Quit rearranging the furniture.' },
    move   = { 'Move', 'Move furniture.' },
    remove = { 'Remove', 'Clear away furniture.' },
    equip  = { 'Equipment', 'Change the equipment on your mannequin.' },
};
M.LAYOUT = {
    rmlo1 = { L.place, L.clear, L.back },
    rmlo2 = { L.move, L.remove, L.place, L.clear },
    rmlo4 = { L.equip, L.move, L.remove, L.place, L.clear },
};
-- The game's pickers (no menu up; the house controller's mode): { title, help }
M.PICKERS = {
    [1] = { 'Layout', 'Select furniture to place in your room.' },
    [3] = { 'Gardening', 'Select a flowerpot.' },
};
M.POST = { { 'Receive', 'Receive items.' }, { 'Send', 'Send items.' } };
-- The exit door's four (the game's own texts): { label, help }; row 2 by where you came in.
M.DOOR_ROWS = {
    { 'Stay in your room', 'Stay in your room.' },
    { 'Area you entered from', 'Area you entered from.' },
    { 'Change floors', 'Change floors.' },
    { 'Select an area', 'Select an area to exit to.' },
};
M.DOOR_LEAVE = { 'Leave Mog House', 'Leave Mog House.' };
M.MOG_GARDEN = 0x118;

-- name -> what it is
M.MENUS = {
    myroom   = { kind = 'top', title = 'Mog House', line = 'I\'ll look after your items, kupo!' },
    storage  = { kind = 'storage', title = 'Storage', rows = M.STORAGE },
    storage2 = { kind = 'storage', title = 'Storage', rows = M.STORAGE2 },
    mogpost  = { kind = 'post', title = 'Delivery Box' },
    jobchang = { kind = 'jobs', title = 'Change Jobs', line = 'Chaaange...job! Kupopopooo!' },
    jobcsel  = { kind = 'joblist' },
    jobcselu = { kind = 'joblist' },
    mogext   = { kind = 'fixed', title = 'Mog House', line = 'I\'ll look after your items, kupo!', rows = M.MOGEXT },
    bankmenu = { kind = 'fixed', title = 'Take From', rows = M.SAFES },
    roomlist = { kind = 'remodel', title = 'Remodel' },
    mogdoor  = { kind = 'door', title = 'Exit', line = 'Which area do you want to exit to?' },
};
for name, rows in pairs(M.PLANTS) do M.MENUS[name] = { kind = 'fixed', title = 'Flowerpot', rows = rows }; end
for name, rows in pairs(M.LAYOUT) do M.MENUS[name] = { kind = 'fixed', title = 'Layout', rows = rows }; end

-- Remodel's list (see above): where its helper is kept ("push 0x64 / call new / ... / call ctor / mov [global],
-- eax / ... / then the Yes / No helper's, push 0x18"); +0x16 the global.
M.REMODEL = { sig = '6A64E8????????83C4043BC3740E8BC8E8????????A3????????EB06891D????????391D????????75276A18E8',
    global = 0x16, window = 0x08, scroll = 0x1E, can = 0x51, count = 0x58, entries = 0x5C,
    size = 0x54, text = 0x28, colour = 0x08, value = 0x48, GREY = 0x80404040 };
-- The exit door's helper ("mov ecx, [global] / push 0 / push 1 / push 'menu mogdoor' / mov [ecx+0x14], al /
-- mov [ecx+0x1B], bl"); +2 the global.
M.DOOR = { sig = '8B0D????????6A006A0168????????88411488591B', global = 0x02, window = 0x08, level = 0x18,
    list = 0x1C, count = 0x16, garden = 0x19, floors = 0x1A, back = 0x46 };
-- The house controller ("mov eax, [global] / test / jz / cmp word [eax+0x1C], 1 / jnz"); +1 the global.
M.HOUSE = { sig = 'A1????????85C0741B6683781C017514', global = 0x01, mode = 0x1C };
-- Whether the house is open to visitors (0xF9820: "mov eax, [esp+4] / ... / mov eax, [player] / ...
-- mov dl, [eax+0x40CF0]"); +9 the player's global.
M.OPENED = { sig = '8B44240485C07509A1????????85C074108A90F00C0400', global = 0x09, flag = 0x40CF0 };

-- Seams (the game; tests replace them).
M.mem = {
    r8  = function (a) return ashita.memory.read_uint8(a); end,
    r16 = function (a) return ashita.memory.read_uint16(a); end,
    r32 = function (a) return ashita.memory.read_uint32(a); end,
    w8  = function (a, v) ashita.memory.write_uint8(a, v); end,
    w16 = function (a, v) ashita.memory.write_uint16(a, v); end,
    w32 = function (a, v) ashita.memory.write_uint32(a, v); end,
};
M.mem.str = function (a, n) return ashita.memory.read_string(a, n); end
M.find = function (sig) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0); end
M.decode = function (s) return require('lib.encoding').sjis_to_utf8(s); end
M.menus = function () return require('lib.nativehide').menus(); end   -- open menus, bottom first: { entry, name }
M.focus = function () return require('lib.gamestate').menu(); end
M.now = function () return os.clock(); end
M.tap = function () end    -- set by XIHQ: (dik, polls) presses a key for the game
M.send = function (id, t, what) return require('modules.ui.pkt').send(id, t, what); end
-- XIHQ's window keys (Inventory, Character ...) on a plain key: { [dik] = action id }; and whether Ctrl/Alt/Shift
-- is held now. keys.onAction opens the window.
M.winKeys = function ()
    local keys = require('modules.keys.init');
    local out = {};
    for _, a in ipairs(keys.ACTIONS) do
        if a.id:sub(1, 4) == 'win_' and keys.isOwn(a) then
            for slot = 1, keys.SLOTS or 1 do
                local k = keys.keyFor(a.id, slot);
                if k and k > 0 and k < 256 then out[k] = a.id; end
            end
        end
    end
    return out;
end
M.modsHeld = function () return (require('modules.keys.init').heldMods or 0) ~= 0; end
M.fire = function (id) require('modules.keys.init').onAction(id, false); end
M.bagSize = function (bag) return require('modules.ui.game').bagSize(bag); end
M.jobs = function ()   -- { main, sub, levels = { [job] = level } }
    local p = AshitaCore:GetMemoryManager():GetPlayer();
    local out = { main = p:GetMainJob(), sub = p:GetSubJob(), levels = {} };
    for j = 1, 23 do out.levels[j] = p:GetJobLevel(j); end
    return out;
end
M.jobName = function (id)
    local n = require('modules.ui.game').JOB_NAMES[id];
    if n then return n; end
    local ok, s = pcall(function () return AshitaCore:GetResourceManager():GetString('jobs.names', id); end);
    return (ok and type(s) == 'string' and s ~= '') and s or nil;
end
M.onShow, M.onHide = nil, nil;            -- the Moogle's window (windows/moogle)
M.onBag, M.onBagClose = nil, nil;         -- the bag window (windows/mogstore)
M.onPost, M.onPostClose = nil, nil;       -- the Delivery Box (windows/delivery)
M.delivery = function () return require('modules.ui.delivery'); end
M.zoneName = function (id)
    local ok, s = pcall(function () return AshitaCore:GetResourceManager():GetString('zones.names', id); end);
    return (ok and type(s) == 'string' and s ~= '') and s or nil;
end

local function log(...) if debug.on then debug.log(...); end end

-- ---------------------------------------------------------------- reading the game's window

---The rows of a game window: { [id] = item address }, in order of their numbers ({ ids }).
function M.rows(entry)
    local mem = M.mem;
    local items, ids = {}, {};
    local node, n = mem.r32(entry + M.LIST), 0;
    while node and node ~= 0 and n < 256 do
        n = n + 1;
        if mem.r8(node + 0x14) == 0 then
            local it = mem.r32(node + 0x10);
            if it and it ~= 0 and mem.r16(it + M.ROW_KIND) == 1 then
                local id = mem.r16(it + M.ROW_ID);
                if not items[id] then items[id] = it; ids[#ids + 1] = id; end
            end
        end
        node = mem.r32(node);
    end
    table.sort(ids);
    return items, ids;
end

---Whether a row is greyed.
function M.greyed(it)
    return M.mem.r32(it + M.ROW_REST) == M.GREY or M.mem.r32(it + M.ROW_STATE) == M.GREY;
end

local found = {};
---A global's address from a signature (found once; nil when not).
local function global(def)
    if found[def] == nil then
        found[def] = false;
        local ok, f = pcall(M.find, def.sig);
        if ok and f and f ~= 0 then found[def] = M.mem.r32(f + def.global); end
    end
    return found[def] or nil;
end
M.resetFound = function () found = {}; M.remodelAt = nil; end

---The house controller's mode: 1 Layout, 3 Gardening, 0 neither; nil when there's none.
function M.houseMode()
    local g = global(M.HOUSE);
    if not g or g == 0 then return nil; end
    local h = M.mem.r32(g);
    if not h or h == 0 then return nil; end
    return M.mem.r16(h + M.HOUSE.mode);
end

---Whether the house is open to visitors (nil when it can't be read).
function M.houseOpen()
    local g = global(M.OPENED);
    if not g or g == 0 then return nil; end
    local p = M.mem.r32(g);
    if not p or p == 0 then return nil; end
    return M.mem.r8(p + M.OPENED.flag) ~= 0;
end

-- The door's row 2 (0x1CD670): "Area you entered from" unless that test fails ("Leave Mog House"): in towns
-- 230-241 but 233 and 237, the player's byte +0x40CF1 must be set; and dword +0x40CEC must be 0.
M.PLAYER = { zone = 0x3C400, entered = 0x40CF1, owner = 0x40CEC };
---Whether the door's row 2 is "Area you entered from" (nil when it can't be read).
function M.cameFrom()
    local g = global(M.OPENED);
    if not g or g == 0 then return nil; end
    local p = M.mem.r32(g);
    if not p or p == 0 then return nil; end
    local zone = M.mem.r32(p + M.PLAYER.zone);
    local ok = true;
    if zone >= 230 and zone <= 241 and zone ~= 233 and zone ~= 237 then ok = M.mem.r8(p + M.PLAYER.entered) ~= 0; end
    return ok and M.mem.r32(p + M.PLAYER.owner) == 0;
end

---The game's picker up now (Layout or Gardening, no menu): its { title, help, mode }, or nil.
function M.picker()
    if next(M.open) then return nil; end
    local okF, focus = pcall(M.focus);
    if not okF or (focus or '') ~= '' then return nil; end
    local okH, mode = pcall(M.houseMode);
    local p = okH and mode and M.PICKERS[mode];
    return p and { title = p[1], help = p[2], mode = mode } or nil;
end

---The exit door's helper; nil when there's none.
function M.doorHelper()
    local g = global(M.DOOR);
    if not g or g == 0 then return nil; end
    local h = M.mem.r32(g);
    return (h and h ~= 0) and h or nil;
end

---The exit door's rows as the game has them: { level, rows = { { id, label, help, off, zone } } }, or nil and why.
function M.doorRows(entry, count)
    local h = M.doorHelper();
    if not h then return nil, 'no door helper'; end
    local D, mem = M.DOOR, M.mem;
    if mem.r32(h + D.window) ~= entry then return nil, 'another window'; end
    local level = mem.r8(h + D.level);
    local out = {};
    if level == 0 then
        if count ~= #M.DOOR_ROWS then return nil, ('%d rows, not %d'):format(count, #M.DOOR_ROWS); end
        for id, r in ipairs(M.DOOR_ROWS) do out[id] = { id = id, label = r[1], help = r[2] }; end
        out[3].off = mem.r8(h + D.floors) == 0;
        return { level = 0, rows = out };
    end
    local list = mem.r32(h + D.list);
    if not list or list == 0 then return nil, 'no areas'; end
    local n = mem.r8(h + D.count);
    if n ~= count then return nil, ('%d rows, %d areas'):format(count, n); end
    for i = 1, n do
        local zone = mem.r16(list + (i - 1) * 2);
        if zone == 0 then return nil, 'an area missing'; end
        local name = M.zoneName(zone);
        if not name then return nil, 'zone ' .. zone .. ' has no name'; end
        out[i] = { id = i, label = name, zone = zone,
            off = zone == M.MOG_GARDEN and mem.r8(h + D.garden) == 0 };
    end
    return { level = 1, rows = out };
end

---Remodel's helper (the game's object behind "roomlist"), found once; nil when not.
M.remodelAt = nil;
function M.remodelHelper()
    if M.remodelAt == nil then
        M.remodelAt = false;
        local ok, f = pcall(M.find, M.REMODEL.sig);
        if ok and f and f ~= 0 then M.remodelAt = M.mem.r32(f + M.REMODEL.global); end
    end
    if not M.remodelAt or M.remodelAt == 0 then return nil; end
    local h = M.mem.r32(M.remodelAt);
    return (h and h ~= 0) and h or nil;
end

---Remodel's rows as the game has them: { { id, label, off, style } }, or nil and why.
function M.remodelRows(entry)
    local R, mem = M.REMODEL, M.mem;
    local h = M.remodelHelper();
    if not h then return nil, 'its list not found'; end
    if mem.r32(h + R.window) ~= entry then return nil, 'not its window'; end
    if mem.r16(h + R.scroll) ~= 0 then return nil, 'scrolled'; end
    local n = mem.r32(h + R.count);
    local base = mem.r32(h + R.entries);
    if not n or n < 1 or n > 16 or not base or base == 0 then return nil, 'no entries'; end
    local can = mem.r8(h + R.can) ~= 0;
    local out = {};
    for i = 0, n - 1 do
        local e = base + i * R.size;
        local tp = mem.r32(e + R.text);
        local raw = (tp and tp ~= 0) and mem.str(tp, 64) or nil;
        if not raw then return nil, 'a row without text'; end
        raw = raw:gsub('%z.*', '');
        local okD, label = pcall(M.decode, raw);
        label = (okD and label or raw):gsub('^%s+', ''):gsub('%s+$', '');
        if label == '' then return nil, 'a row without text'; end
        local vp = mem.r32(e + R.value);
        local style = (vp and vp ~= 0) and mem.r16(vp + 2) or 0;
        local off = mem.r32(e + R.colour) == R.GREY or (style ~= 0 and not can);
        out[#out + 1] = { id = i + 1, label = label, off = off, style = style };
    end
    return out;
end

---Reads one of the Moogle's menus: the view XIHQ shows, or nil and why (then it's the game's).
function M.read(name, entry)
    local def = M.MENUS[name];
    if not def then return nil, 'not the Moogle\'s'; end
    local mem = M.mem;
    local count = mem.r16(entry + M.COUNT);
    local cursor = mem.r16(entry + M.CURSOR);
    local items, ids = M.rows(entry);
    if #ids == 0 then return nil, 'no rows'; end
    local v = { name = name, entry = entry, title = def.title, line = def.line, cursor = cursor, rows = {}, kind = def.kind };
    local function row(id, label, help, extra)
        local it = items[id];
        if not it then return; end
        local r = { id = id, label = label, help = help, off = M.greyed(it) };
        for k, x in pairs(extra or {}) do r[k] = x; end
        v.rows[#v.rows + 1] = r;
    end
    if def.kind == 'top' then
        if count ~= #M.MOGHOUSE then return nil, ('%d rows, not %d'):format(count, #M.MOGHOUSE); end
        local okO, opened = pcall(M.houseOpen);
        for id, r in ipairs(M.MOGHOUSE) do
            if id == 6 and okO and opened then r = M.CLOSE_HOUSE; end
            row(id, r[1], r[2]);
        end
    elseif def.kind == 'storage' then
        if count ~= #def.rows then return nil, ('%d rows, not %d'):format(count, #def.rows); end
        for id, r in ipairs(def.rows) do
            local n, max = M.bagSize(r[1]);
            row(id, r[2], r[3], { bag = r[1], right = max > 0 and ('%d/%d'):format(n, max) or nil });
        end
    elseif def.kind == 'post' then
        if count ~= #M.POST then return nil, ('%d rows, not %d'):format(count, #M.POST); end
        for id, r in ipairs(M.POST) do row(id, r[1], r[2]); end
    elseif def.kind == 'jobs' then
        if count ~= #M.JOBCHANGE then return nil, ('%d rows, not %d'):format(count, #M.JOBCHANGE); end
        for id, r in ipairs(M.JOBCHANGE) do row(id, r[1], r[2]); end
    elseif def.kind == 'fixed' then
        if count ~= #def.rows then return nil, ('%d rows, not %d'):format(count, #def.rows); end
        for id, r in ipairs(def.rows) do row(id, r[1], r[2]); end
    elseif def.kind == 'door' then
        local d, why = M.doorRows(entry, count);
        if not d then return nil, why; end
        local okB, back = pcall(M.cameFrom);
        for _, r in ipairs(d.rows) do
            local lab, help = r.label, r.help;
            if d.level == 0 and r.id == 2 and okB and back == false then lab, help = M.DOOR_LEAVE[1], M.DOOR_LEAVE[2]; end
            row(r.id, lab, help, { zone = r.zone });
            if r.off and v.rows[#v.rows] then v.rows[#v.rows].off = true; end
        end
        if d.level == 1 then v.line = 'Select an area to exit to.'; end
    elseif def.kind == 'remodel' then
        local list, why = M.remodelRows(entry);
        if not list then return nil, why; end
        if #list ~= count then return nil, ('%d rows, %d styles'):format(count, #list); end
        for _, r in ipairs(list) do
            row(r.id, r.label, r.style == 0 and 'Keep the house as it is.' or 'Change to this style.', { style = r.style });
            if r.off and v.rows[#v.rows] then v.rows[#v.rows].off = true; end
        end
    elseif def.kind == 'joblist' then
        local which = M.open.jobchang and mem.r16(M.open.jobchang + M.CURSOR) or 1;
        v.sub = which == 2;
        v.title = v.sub and 'Support Job' or 'Main Job';
        local okJ, J = pcall(M.jobs);
        J = okJ and J or { levels = {} };
        for _, id in ipairs(ids) do
            local label = M.jobName(id);
            if label then
                local lv = J.levels[id] or 0;
                local now = (id == J.main and 'Main') or (id == J.sub and 'Support') or nil;
                row(id, label, nil, { right = lv > 0 and ('Lv. %d'):format(lv) or nil, now = now });
            end
        end
        if #v.rows == 0 then return nil, 'no job names'; end
    end
    if #v.rows == 0 then return nil, 'its rows not found'; end
    return v;
end

-- ---------------------------------------------------------------- answering

---Puts the game's cursor on a row, as its own move does (see above). True when it is there.
function M.point(entry, id)
    local mem = M.mem;
    local items = M.rows(entry);
    local to = items[id];
    if not to then return false; end
    local cur = mem.r16(entry + M.CURSOR);
    if cur == id then return true; end
    local from = items[cur];
    if from then
        mem.w8(from + M.ROW_LIT, 0);
        if mem.r32(from + M.ROW_STATE) ~= M.GREY then
            mem.w16(from + M.ROW_ANIM, 0);
            mem.w32(from + M.ROW_STATE, mem.r32(from + M.ROW_REST));
        end
    end
    mem.w8(to + M.ROW_LIT, 1);
    if mem.r32(to + M.ROW_STATE) ~= M.GREY then
        mem.w32(to + M.ROW_STATE, M.LIT);
        mem.w16(to + M.ROW_ANIM, 0);
    end
    mem.w16(entry + M.CURSOR, id);
    return mem.r16(entry + M.CURSOR) == id;
end

---A row chosen in XIHQ's window (by its number). Storage's rows open XIHQ's bag window; the rest go to the
---game: its cursor there, then Enter.
function M.choose(id)
    local v = M.at;
    if not v or M.pending or M.closing then return false; end
    local r;
    for _, x in ipairs(v.rows) do if x.id == id then r = x; end end
    if not r then return false; end
    if r.off then
        M.refused = { id = id, t = M.now(), text = M.NOT_HERE };
        log('moogle: %s: %s is greyed', v.name, r.label);
        return false;
    end
    M.refused = nil;
    if v.kind == 'storage' then
        pcall(M.point, v.entry, id);   -- the game's cursor follows (its Enter would open the same)
        M.openBag(r.bag);
        return true;
    end
    if v.kind == 'post' then
        pcall(M.point, v.entry, id);
        M.openPost(id);
        return true;
    end
    if not M.point(v.entry, id) then
        log('moogle: couldn\'t put the cursor on %s row %d', v.name, id);
        return false;
    end
    M.tap(DIK_RETURN, 1);
    M.pending = { entry = v.entry, row = id, t = M.now() };
    log('moogle: %s: %s', v.name, r.label);
    return true;
end

---Opens XIHQ's window for a bag (from Storage).
function M.openBag(bag)
    if M.bag ~= bag then log('moogle: bag %d', bag); end
    M.bag = bag;
    M.lookOnly = M.at ~= nil and M.at.name == 'storage2';   -- the look-only Storage list
    M.note = nil;
    if M.onBag then pcall(M.onBag, bag); end
end

---Closes the bag window (back to the Storage list).
function M.closeBag()
    if not M.bag then return; end
    M.bag = nil;
    if M.onBagClose then pcall(M.onBagClose); end
end

---Opens XIHQ's Delivery Box (1 Receive, 2 Send).
function M.openPost(box)
    if M.post ~= box then log('moogle: delivery box %s', box == 1 and 'Receive' or 'Send'); end
    M.post = box;
    pcall(function () M.delivery().open(box); end);
    if M.onPost then pcall(M.onPost, box); end
end

---Closes the Delivery Box (back to its menu).
function M.closePost()
    if not M.post then return; end
    M.post = nil;
    pcall(function () M.delivery().close(); end);
    if M.onPostClose then pcall(M.onPostClose); end
end

---Closes all of the Moogle's menus (the window's X): an Esc each, until none is left.
function M.closeAll()
    M.closeBag();
    M.closePost();
    if next(M.open) then M.closing = { t = -1, tries = 0 };
    elseif M.at and M.at.kind == 'picker' then M.tap(DIK_ESC, 1); end   -- the picker: its Esc leaves it
end

---Whether Esc is the game's picker's (Layout, Gardening: no menu up): XIHQ leaves it to the game.
function M.escToGame()
    return M.enabled and M.at ~= nil and M.at.kind == 'picker';
end

---Esc while XIHQ shows the Moogle's menus: the bag window closes first (back to the list). True when taken.
function M.escape()
    if M.enabled and M.bag then M.closeBag(); return true; end
    if M.enabled and M.post then M.closePost(); return true; end
    return false;
end

-- ---------------------------------------------------------------- moving items

---An item from one bag to another, the whole stack (or n), into any free slot: the game's item-move packet
---0x029 (count u32 +4, from bag +8, to bag +9, from slot +0xA, to slot +0xB; 0x52 = wherever there's room).
function M.move(it, to, n)
    local pkt = require('modules.ui.pkt');
    local t = pkt.new(0x29, 12);
    pkt.u32(t, 4, n or it.count or 1);
    pkt.u8(t, 8, it.bag);
    pkt.u8(t, 9, to);
    pkt.u8(t, 10, it.index);
    pkt.u8(t, 11, 0x52);
    local ok = M.send(0x29, t, ('move %s x%d, bag %d -> %d'):format(it.name or '?', n or it.count or 1, it.bag, to));
    if ok then pcall(function () require('modules.ui.itemsort').moved(it, to); end); end   -- (Auto-stack)
    return ok;
end

-- ---------------------------------------------------------------- keys

-- The menus whose rows open XIHQ's windows: their Enter is XIHQ's.
M.OWN = { storage = true, post = true };

---The keys XIHQ keeps from the game now ({ dik = true or a window's action id }, nil for none): on any of the
---Moogle's menus, XIHQ's window keys (I opens Inventory, not the hidden menu's cursor); on the Storage list and
---the Delivery Box menu, Enter (it opens XIHQ's window, never the game's); with that window open, the arrows too
---(the list under it is hidden).
function M.keys()
    if not M.enabled or not M.at then return nil; end
    if M.focus() ~= M.at.name then return nil; end
    local k = {};
    local okM, mods = pcall(M.modsHeld);
    if not (okM and mods) then
        local ok, win = pcall(M.winKeys);
        if ok and win then for dik, id in pairs(win) do k[dik] = id; end end
    end
    if M.OWN[M.at.kind] then
        k[DIK_RETURN], k[DIK_NUMENTER] = true, true;
        if M.bag or M.post then k[DIK_UP], k[DIK_DOWN], k[DIK_LEFT], k[DIK_RIGHT] = true, true, true, true; end
    end
    return next(k) and k or nil;
end

M.held = {};
---The game's key state (DirectInput, 256 bytes): the keys XIHQ keeps are cleared; Enter's press opens the bag
---at the game's cursor.
function M.keyState(p)
    local keep = M.keys();
    if not keep then M.held = {}; return; end
    for dik, what in pairs(keep) do
        if p[dik] >= 0x80 then
            p[dik] = 0;
            if not M.held[dik] then
                M.held[dik] = true;
                if type(what) == 'string' then
                    pcall(M.fire, what);
                elseif (dik == DIK_RETURN or dik == DIK_NUMENTER) and not M.bag and not M.post and M.at then
                    M.choose(M.at.cursor);
                end
            end
        else
            M.held[dik] = nil;
        end
    end
end

---A key event (key_data): blocked when XIHQ keeps that key.
function M.keyData(e)
    local keep = M.keys();
    if keep and keep[e.key] then e.blocked = true; return true; end
    return false;
end

-- ---------------------------------------------------------------- each frame

---The game's menus XIHQ shows (not to be drawn): { name = true }, or nil.
function M.hidden()
    if not M.enabled then return nil; end
    local out;
    for name, entry in pairs(M.open) do
        if M.leftToGame[name] ~= entry then out = out or {}; out[name] = true; end
    end
    return out;
end

local function show(v)
    local was = M.at;
    M.at = v;
    if v and not was then
        log('moogle: %s up (%d rows, cursor %d)', v.name, #v.rows, v.cursor);
        if M.onShow then pcall(M.onShow); end
    elseif not v and was then
        log('moogle: %s gone', was.name);
        if M.onHide then pcall(M.onHide); end
    elseif v and was and v.name ~= was.name then
        log('moogle: %s up (%d rows, cursor %d)', v.name, #v.rows, v.cursor);
        if M.onShow then pcall(M.onShow); end
    end
end

---Back to nothing.
function M.reset()
    M.closeBag();
    M.closePost();
    show(nil);
    M.open, M.leftToGame, M.pending, M.closing = {}, {}, nil, nil;
end

function M.tick()
    if not M.enabled then
        if M.at or M.bag or next(M.open) then M.reset(); end
        return;
    end
    local okL, list = pcall(M.menus);
    local open = {};
    for _, m in ipairs(okL and list or {}) do
        if M.MENUS[m.name] then open[m.name] = m.entry; end
    end
    M.open = open;
    for name, entry in pairs(M.leftToGame) do
        if open[name] ~= entry then M.leftToGame[name] = nil; end
    end
    if not open.storage and not open.storage2 then M.closeBag(); end
    if not open.mogpost then M.closePost(); end
    pcall(function () M.delivery().tick(); end);
    local now = M.now();
    if M.pending and now - M.pending.t > M.STEP then M.pending = nil; end
    -- closing them all: an Esc at a time while one is up
    local c = M.closing;
    if c then
        if not next(open) or c.tries >= M.ESC_TRIES then
            M.closing = nil;
        elseif now - c.t >= M.ESC_STEP then
            c.t, c.tries = now, c.tries + 1;
            M.tap(DIK_ESC, 1);
        end
    end
    local okF, focus = pcall(M.focus);
    focus = okF and focus or '';
    local entry = open[focus];
    local v;
    if entry and M.leftToGame[focus] ~= entry then
        local okR, got, why = pcall(M.read, focus, entry);
        if okR and got then
            v = got;
        else
            M.leftToGame[focus] = entry;
            debug.log('moogle: "%s" left to the game (%s)', focus, okR and tostring(why) or tostring(got));
        end
    end
    -- the game's picker: shown once it's been up a moment (not between one menu and the next)
    local p = not v and M.picker() or nil;
    if p then
        M.pickerSince = M.pickerSince or now;
        if now - M.pickerSince >= M.PICKER_AFTER or (M.at and M.at.kind == 'picker') then
            v = { name = 'picker', kind = 'picker', title = p.title, help = p.help, mode = p.mode, rows = {}, cursor = 0 };
        end
    else
        M.pickerSince = nil;
    end
    show(v);
end

return M;
