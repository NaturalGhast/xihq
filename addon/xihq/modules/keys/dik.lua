--[[
* XIHQ - DirectInput key codes and their names, for the key editor.
--]]

local M = {};

local NAMES = {
    [0x01] = 'Esc', [0x02] = '1', [0x03] = '2', [0x04] = '3', [0x05] = '4', [0x06] = '5', [0x07] = '6',
    [0x08] = '7', [0x09] = '8', [0x0A] = '9', [0x0B] = '0', [0x0C] = '-', [0x0D] = '=', [0x0E] = 'Backspace',
    [0x0F] = 'Tab', [0x10] = 'Q', [0x11] = 'W', [0x12] = 'E', [0x13] = 'R', [0x14] = 'T', [0x15] = 'Y',
    [0x16] = 'U', [0x17] = 'I', [0x18] = 'O', [0x19] = 'P', [0x1A] = '[', [0x1B] = ']', [0x1C] = 'Enter',
    [0x1D] = 'Left Ctrl', [0x1E] = 'A', [0x1F] = 'S', [0x20] = 'D', [0x21] = 'F', [0x22] = 'G', [0x23] = 'H',
    [0x24] = 'J', [0x25] = 'K', [0x26] = 'L', [0x27] = ';', [0x28] = "'", [0x29] = '`', [0x2A] = 'Left Shift',
    [0x2B] = '\\', [0x2C] = 'Z', [0x2D] = 'X', [0x2E] = 'C', [0x2F] = 'V', [0x30] = 'B', [0x31] = 'N',
    [0x32] = 'M', [0x33] = ',', [0x34] = '.', [0x35] = '/', [0x36] = 'Right Shift', [0x37] = 'Num *',
    [0x38] = 'Left Alt', [0x39] = 'Space', [0x3A] = 'Caps Lock', [0x3B] = 'F1', [0x3C] = 'F2', [0x3D] = 'F3',
    [0x3E] = 'F4', [0x3F] = 'F5', [0x40] = 'F6', [0x41] = 'F7', [0x42] = 'F8', [0x43] = 'F9', [0x44] = 'F10',
    [0x45] = 'Num Lock', [0x46] = 'Scroll Lock', [0x47] = 'Num 7', [0x48] = 'Num 8', [0x49] = 'Num 9',
    [0x4A] = 'Num -', [0x4B] = 'Num 4', [0x4C] = 'Num 5', [0x4D] = 'Num 6', [0x4E] = 'Num +', [0x4F] = 'Num 1',
    [0x50] = 'Num 2', [0x51] = 'Num 3', [0x52] = 'Num 0', [0x53] = 'Num .', [0x57] = 'F11', [0x58] = 'F12',
    [0x9C] = 'Num Enter', [0x9D] = 'Right Ctrl', [0xB5] = 'Num /', [0xB7] = 'Print Screen', [0xB8] = 'Right Alt', [0xC7] = 'Home',
    [0xC8] = 'Up', [0xC9] = 'Page Up', [0xCB] = 'Left', [0xCD] = 'Right', [0xCF] = 'End', [0xD0] = 'Down',
    [0xD1] = 'Page Down', [0xD2] = 'Insert', [0xD3] = 'Delete',
    [0xF0] = 'Mouse4', [0xF1] = 'Mouse5',
};

-- XI:HQ reserves these unused scan-code slots for its mouse bindings. They are never sent to DirectInput.
M.MOUSE4, M.MOUSE5 = 0xF0, 0xF1;
M.MOUSE = { [M.MOUSE4] = 0x05, [M.MOUSE5] = 0x06 };   -- VK_XBUTTON1 / VK_XBUTTON2

-- A bind is a key plus the modifiers held with it: Shift 0x100, Ctrl 0x200, Alt 0x400 (Alt+X = 0x42D).
M.SHIFT, M.CTRL, M.ALT = 0x100, 0x200, 0x400;

---A bind's key and its modifiers.
function M.split(v)
    v = v or 0;
    return v % 256, v - v % 256;
end

local function has(mods, m) return math.floor(mods / m) % 2 == 1; end

---A key's name ('-' for none), its modifiers first: 'Ctrl+Alt+X'.
function M.name(k)
    if not k or k == 0 then return '-'; end
    local base, mods = M.split(k);
    local pre = (has(mods, M.CTRL) and 'Ctrl+' or '') .. (has(mods, M.ALT) and 'Alt+' or '')
        .. (has(mods, M.SHIFT) and 'Shift+' or '');
    return pre .. (NAMES[base] or ('Key 0x%02X'):format(base));
end

---A short name for a hotbar slot (3 letters or so), as FFXIV's: 'c1' Ctrl+1, 'a1' Alt+1, 's1' Shift+1.
function M.short(k)
    if not k or k == 0 then return ''; end
    local base, mods = M.split(k);
    local pre = (has(mods, M.CTRL) and 'c' or '') .. (has(mods, M.ALT) and 'a' or '') .. (has(mods, M.SHIFT) and 's' or '');
    local side = base == M.MOUSE4 and 'M4' or base == M.MOUSE5 and 'M5';
    if side then return pre .. side; end
    local name = NAMES[base] or ('%02X'):format(base);
    local room = math.max(1, 3 - #pre);
    return pre .. (#name > room and name:sub(1, room) or name);
end

M.ESC, M.BACKSPACE, M.DELETE = 0x01, 0x0E, 0xD3;
M.LSHIFT = 0x2A;
M.MODIFIERS = { 0x1D, 0x9D, 0x38, 0xB8 };   -- Ctrl and Alt: held, the game's own combinations pass through
M.IS_MOD = { [0x2A] = true, [0x36] = true, [0x1D] = true, [0x9D] = true, [0x38] = true, [0xB8] = true };

---The modifiers held in a key state (bytes per key): Shift, Ctrl and Alt bits.
function M.held(p)
    local m = 0;
    if p[0x2A] >= 0x80 or p[0x36] >= 0x80 then m = m + M.SHIFT; end
    if p[0x1D] >= 0x80 or p[0x9D] >= 0x80 then m = m + M.CTRL; end
    if p[0x38] >= 0x80 or p[0xB8] >= 0x80 then m = m + M.ALT; end
    return m;
end

return M;
