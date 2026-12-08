--[[
* XIHQ - the game's number box (its menu "passinpu"), as an event opens it: a Treasure Casket's combination,
* and any other event that asks for a number. Read from the game, and answered for it, so XIHQ's own box
* can take its place.
*
* Worked out from FFXiMain.dll's code (memory dump, 2026-12-08):
*   - The event engine's opcode 0x71 (sub 0x10 / 0x12) opens the box through a window object (a pointer at
*     OBJ below): +0x14 its kind (1-2: a number), +0x18 the most characters (16 at most), +0x1C the routine
*     to give the answer to (the event's, CB below; 0 while closed), +0x20 that routine's first argument,
*     +0x24 the answer's text, +0x08 the menu. Opening also sets a byte (FLAG) to 1.
*   - CB copies the answer (16 bytes) to the event's buffer (PASS) and sets FLAG to 0; the opcode's wait
*     (0x71 0x11 / 0x13) then reads the buffer as a number into the event's work, and the event goes on.
*   - The box's Enter (DONE below): its text field's text to +0x24 and the field closed (CLOSE_EDIT, 1),
*     then CB(+0x20, +0x24), the object cleared (RESET), and the menu closed (the menu manager's CLOSE).
*     XIHQ does the same, with its own text at +0x24 and CLOSE_EDIT told not to copy (0).
*   - A Treasure Casket's lock (event 1002 and so on, the zones' event files): "Enter a combination." opens
*     a box of kind 2 and 2 characters; the event sends the number back as option (n << 16) | 0x101; the
*     server takes 10 to 99 and ignores any other (nothing typed: no chance spent).
* Every address is read from the game's own instructions, found by their bytes; nothing is guessed.
--]]

local debug = require('lib.debug');
local okFfi, ffi = pcall(require, 'ffi');
if okFfi then
    pcall(ffi.cdef, [[
        typedef void (__thiscall* xihq_ne_close_edit_f)(uint32_t, int32_t);
        typedef void (__cdecl* xihq_ne_answer_f)(uint32_t, uint32_t);
        typedef void (__thiscall* xihq_ne_reset_f)(uint32_t);
        typedef void (__thiscall* xihq_ne_close_menu_f)(uint32_t, uint32_t, int32_t);
    ]]);
end

local M = {};

-- The event's routine that takes the box's answer (CB): PASS at +0x0E, FLAG at +0x2E.
M.SIG_CB = '8B44240833C93BC174298B108915????????8B5004'
    .. '8915????????8B50088915????????8B400CA3????????880D????????C3';
M.CB_PASS, M.CB_FLAG = 0x0E, 0x2E;
-- The opcode that opens the box: "mov ecx, [OBJ] / push eax / push 0 / push CB" (CB's address added).
M.SIG_OPEN = '8B0D????????506A0068';
-- The box's Enter: "push 1 / call CLOSE_EDIT / CB(+0x20, +0x24) / call RESET / push 1, menu / mov ecx, MGR /
-- call CLOSE".
M.SIG_DONE = '6A018BCEE8????????8B461C85C0740D8B4E208D56245251FFD083C4088BCEE8????????8B56086A0152B9????????E8';
M.MENU = 'passinpu';
M.TEXT_AT, M.MAX_TEXT = 0x24, 16;
M.CASKET = 'Treasure Casket';

-- Seams (tests): the game's memory and its routines.
M.find = function (sig) return ashita.memory.find('FFXiMain.dll', 0, sig, 0, 0); end
M.r8 = function (a) return ashita.memory.read_uint8(a); end
M.r16 = function (a) return ashita.memory.read_uint16(a); end
M.r32 = function (a) return ashita.memory.read_uint32(a); end
M.w8 = function (a, v) ashita.memory.write_uint8(a, v); end
M.call = {
    closeEdit = function (f, obj, copy) ffi.cast('xihq_ne_close_edit_f', f)(obj, copy); end,
    answer    = function (f, arg, text) ffi.cast('xihq_ne_answer_f', f)(arg, text); end,
    reset     = function (f, obj) ffi.cast('xihq_ne_reset_f', f)(obj); end,
    closeMenu = function (f, mgr, menu, how) ffi.cast('xihq_ne_close_menu_f', f)(mgr, menu, how); end,
};
-- The entities' event engines: (index) -> the engine, and an entity's name.
M.engine = function (i)
    local ent = AshitaCore:GetMemoryManager():GetEntity();
    local ok, ev = pcall(ent.GetEventPointer, ent, i);
    return ok and ev or 0;
end
M.entityName = function (i) return AshitaCore:GetMemoryManager():GetEntity():GetName(i); end
M.ENTITIES = 2304;

M.at = nil;   -- the addresses once found; false when not

local function rel(f, at) local r = M.r32(f + at); if r >= 0x80000000 then r = r - 0x100000000; end return f + at + 4 + r; end
local function le(v)
    local t = {};
    for k = 0, 3 do t[#t + 1] = ('%02X'):format(bit.band(bit.rshift(v, 8 * k), 0xFF)); end
    return table.concat(t);
end

function M.setup()
    if M.at ~= nil then return M.at; end
    M.at = false;
    local ok, err = pcall(function ()
        local cb = M.find(M.SIG_CB);
        if not cb or cb == 0 then debug.log('numentry: answer routine NOT found'); return; end
        local open = M.find(M.SIG_OPEN .. le(cb));
        local done = M.find(M.SIG_DONE);
        if not open or open == 0 or not done or done == 0 then
            debug.log('numentry: %s NOT found', (not open or open == 0) and 'the opening' or "the box's Enter");
            return;
        end
        M.at = {
            cb = cb, pass = M.r32(cb + M.CB_PASS), flag = M.r32(cb + M.CB_FLAG), obj = M.r32(open + 2),
            closeEdit = rel(done, 5), reset = rel(done, 32), mgr = M.r32(done + 43), closeMenu = rel(done, 48),
        };
        debug.log('numentry: found (box at %08X)', M.at.obj);
    end);
    if not ok then debug.log('numentry: %s', tostring(err)); M.at = false; end
    return M.at;
end

---The event's number box, while it is open and waiting: { obj, kind, max, numeric }; nil when none.
function M.state()
    local at = M.setup();
    if not at then return nil; end
    local obj = M.r32(at.obj);
    if not obj or obj == 0 then return nil; end
    if M.r32(obj + 0x1C) ~= at.cb or M.r8(at.flag) ~= 1 then return nil; end
    local kind, max = M.r32(obj + 0x14), M.r32(obj + 0x18);
    if max <= 0 or max > M.MAX_TEXT then max = M.MAX_TEXT; end
    return { obj = obj, kind = kind, max = max, numeric = kind >= 1 and kind <= 2 };
end

---The entity whose event waits on the box (its engine on 0x71 0x11 / 0x13): its index, or nil.
function M.asker()
    for i = 0, M.ENTITIES - 1 do
        local ev = M.engine(i);
        if ev and ev ~= 0 then
            local code = M.r32(ev + 0x20);
            if code ~= 0 then
                local exec = M.r16(ev + 0x256);
                local sub = M.r8(code + exec + 1);
                if M.r8(code + exec) == 0x71 and (sub == 0x11 or sub == 0x13) then return i; end
            end
        end
    end
    return nil;
end

---Gives the box text as its answer, as its Enter would (the event goes on, the box closes). True when given.
function M.answer(text)
    local at = M.setup();
    local st = M.state();
    if not at or not st then return false; end
    text = tostring(text or ''):sub(1, st.max);
    local obj = st.obj;
    for k = 1, #text do M.w8(obj + M.TEXT_AT + k - 1, text:byte(k)); end
    M.w8(obj + M.TEXT_AT + #text, 0);
    local ok, err = pcall(function ()
        M.call.closeEdit(at.closeEdit, obj, 0);
        M.call.answer(at.cb, M.r32(obj + 0x20), obj + M.TEXT_AT);
        local menu = M.r32(obj + 0x08);
        M.call.reset(at.reset, obj);
        M.call.closeMenu(at.closeMenu, at.mgr, menu, 1);
    end);
    if not ok then debug.log('numentry: answering failed: %s', tostring(err)); return false; end
    debug.log('numentry: answered "%s"', text);
    return true;
end

return M;
