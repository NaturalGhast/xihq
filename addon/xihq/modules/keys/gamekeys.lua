--[[
* XIHQ - the game's own key assignment (its Config > Keyboard settings), as the game keeps it for your character:
* USER\<your id in hex>\cnf.dat, beside your macros. Two tables of 32 DirectInput keys (4 bytes each, 0 = none):
*   at 0xF8, the plain keys:   move W S A D, camera I K J L, zoom . ,, view V, walk R, lock on H,
*                              log window F, main menu -   (and Y N Z ] [ E Q, not used here)
*   at 0x178, the Ctrl/Alt menu shortcuts: Items I, Abilities J, Weapon Skills W, Equipment E (and more)
* The slots are known from the defaults (every key there is the game's default) and from what each key opens.
* The game writes the file when you log out: a change made this session is read the next time you log in.
*
* Read with Lua's io (no Windows-only calls besides finding the game's folder, which Wine has too).
--]]

local M = {};

M.FILE = 'cnf.dat';
M.PLAIN_AT, M.MOD_AT, M.COUNT = 0xF8, 0x178, 32;

-- plain-key slots: XIHQ's controls (modules/keys ACTIONS ids), and the two that open a game window
M.PLAIN = {
    forward = 0, back = 1, left = 2, right = 3,
    cam_up = 4, cam_down = 5, cam_left = 6, cam_right = 7,
    zoom_out = 12, zoom_in = 13, view = 20, walk = 21, lock = 22,
    log = 23, menu = 24,
};
-- the game's windows those two keys open (gamestate.menu names)
M.WINDOW = { log = 'logwindo', menu = 'menuwind' };
-- Ctrl/Alt shortcut slots: the XIHQ window each game menu's shortcut opens instead ('blocked': none, just kept
-- from the game; slot 12, Z by default: Ctrl+Z is XIHQ's Hide)
M.MOD = { win_inventory = { 1 }, win_actions = { 3, 4 }, win_character = { 17 }, blocked = { 12 } };

local function u32(s, at)
    local a, b, c, d = s:byte(at + 1, at + 4);
    return a + b * 0x100 + c * 0x10000 + d * 0x1000000;
end

---The file's bytes -> { plain = { [slot] = key }, mod = { [slot] = key } } (slots from 0, 0 = none), or nil and why.
function M.parse(s)
    if type(s) ~= 'string' then return nil, 'no file'; end
    if #s < M.MOD_AT + M.COUNT * 4 then return nil, ('%d bytes: too short'):format(#s); end
    local out = { plain = {}, mod = {} };
    for name, at in pairs({ plain = M.PLAIN_AT, mod = M.MOD_AT }) do
        for i = 0, M.COUNT - 1 do
            local k = u32(s, at + i * 4);
            if k > 0xFF then return nil, ('%s slot %d is 0x%X: not a key'):format(name, i, k); end
            out[name][i] = k;
        end
    end
    -- moving forward has a key in any layout the game lets you make
    if out.plain[M.PLAIN.forward] == 0 then return nil, 'no key to move forward: not a key table'; end
    return out;
end

---What XIHQ takes from a parsed table: { native = { id = key|0 }, windows = { [key] = menu name },
---shortcuts = { [key] = XIHQ window id } }.
function M.layout(t)
    local native, windows, shortcuts = {}, {}, {};
    for id, slot in pairs(M.PLAIN) do
        local k = t.plain[slot] or 0;
        if M.WINDOW[id] then
            if k ~= 0 then windows[k] = M.WINDOW[id]; end
        else
            native[id] = k;
        end
    end
    -- the menu key is also XIHQ's System menu's native key (that control is the game's main menu)
    native.menu = t.plain[M.PLAIN.menu] or 0;
    for id, slots in pairs(M.MOD) do
        for _, slot in ipairs(slots) do
            local k = t.mod[slot] or 0;
            if k ~= 0 then shortcuts[k] = id; end
        end
    end
    return { native = native, windows = windows, shortcuts = shortcuts };
end

-- ---------------------------------------------------------------- the file (not for tests)

---The game's folder (where FFXiMain.dll is), or nil.
M.gameDir = function ()
    local ok, at = pcall(require, 'modules.chat.autotrans');
    return ok and at.gameDir() or nil;
end

---Your character's id (nil before login).
M.charId = function ()
    local ok, id = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0); end);
    if ok and id and id ~= 0 then return id; end
    return nil;
end

M.readFile = function (path)
    local f = io.open(path, 'rb');
    if not f then return nil; end
    local s = f:read('*a');
    f:close();
    return s;
end

---The logged-in character's layout (M.layout), or nil and why (then XIHQ keeps the game's default keys).
function M.load()
    local id = M.charId();
    if not id then return nil, 'not logged in'; end
    local dir = M.gameDir();
    if not dir then return nil, 'game folder not found'; end
    local path = ('%sUSER\\%x\\%s'):format(dir, id, M.FILE);
    local t, why = M.parse(M.readFile(path));
    if not t then return nil, ('USER\\%x\\%s: %s'):format(id, M.FILE, why); end
    return M.layout(t);
end

return M;
