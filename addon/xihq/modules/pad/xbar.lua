--[[
* XIHQ - the cross hotbar's buttons (its look and slots: modules/ui/windows/crossbar). Hold L2 for the left eight
* (the D-pad's four and the face buttons' four), R2 for the right eight. With the options on:
*
*   expanded hold   L2 held, then R2: eight more (L2 > R2); R2 held, then L2: eight more (R2 > L2)
*   double tap      L2 tapped and held: eight more (L2 x2); the same for R2 (R2 x2)
*
* Eight sets (R1 tapped: the next; R1 held shows CHANGE SET over the bar, and a button picks a set: Y 1, B 2, A 3,
* X 4, the D-pad's up 5, right 6, down 7, left 8). What's in each is kept per job
* as the hotbars' are (modules/ui/hotbars: set 'x3' is cross hotbar set 3).
*
* A set's 48 slots: 1-8 L2, 9-16 R2, 17-24 L2 > R2, 25-32 R2 > L2, 33-40 L2 x2, 41-48 R2 x2. In each eight: the
* D-pad's up, right, down, left, then the face buttons' top, right, bottom, left.
--]]

local debug = require('lib.debug');

local M = { S = nil, side = nil };

M.SETS = 8;
M.SLOTS = 48;
M.ORDER = { 'up', 'right', 'down', 'left', 'y', 'b', 'a', 'x' };
M.INDEX = {};
for i, n in ipairs(M.ORDER) do M.INDEX[n] = i; end
M.BASE = { L = 0, R = 8, LR = 16, RL = 24, LL = 32, RR = 40 };
M.SIDES = { 'L', 'R', 'LR', 'RL', 'LL', 'RR' };
M.SIDE_LABEL = { L = 'L2', R = 'R2', LR = 'L2 > R2', RL = 'R2 > L2', LL = 'L2 x2', RR = 'R2 x2' };
M.DOUBLE = 0.3;   -- seconds between a tap let go and pressed again for a double tap (xb_wx_timer: hundredths)
M.TAP = 0.25;     -- a trigger held no longer than this, nothing pressed meanwhile, is a tap (a double tap's first
                  -- half; controls 'mixed': it stays up)

M.sys = {
    now = os.clock,
    use = function () return false; end,   -- (set, n) uses a slot (modules/ui/windows/crossbar)
    say = function () end,
    petOut = function () return false; end,   -- whether a pet is out (modules/ui/pethotbar)
};

local lastUp = {};   -- trigger -> when it was let go (double tap)
local holdBase;      -- the trigger the side began with
local downAt = {};   -- trigger -> when it went down (a tap: controls 'mixed')
local busy = {};     -- trigger -> something pressed while it was held (a slot, the other trigger): not a tap
local heldT = {};    -- trigger -> held now

local function opt(k, def)
    local v = M.S and rawget(M.S, k);
    if v == nil then return def; end
    return v;
end
M.opt = opt;

---The double tap's window, in seconds (the WXHB input timer).
function M.doubleWindow()
    local v = tonumber(opt('xb_wx_timer', 30)) or 30;
    return math.max(0.1, math.min(0.6, v / 100));
end

-- The pet set (the option on, a pet out): a set of its own, XIV's "Set +". Up when the pet comes out; R1 goes back
-- to your set and to it again; a set picked (R1 held) leaves it. The pet gone: next time it's up again.
M.petAway = nil;   -- true: your set shows while the pet is out

---Whether a pet is out and the option is on (the pet set can be shown).
function M.petOut()
    if opt('xb_pet', false) ~= true then M.petAway = nil; return false; end
    local ok, out = pcall(M.sys.petOut);
    if not (ok and out == true) then M.petAway = nil; return false; end
    return true;
end

---Whether L2 and R2 show the pet set's rows now (the pet bar's first and second).
function M.petShown() return M.petOut() and not M.petAway; end

-- What the expanded holds (L2 > R2, R2 > L2) and the WXHB (L2 x2, R2 x2) show: half of a set, as XIV's "Cross
-- Hotbar 8 - Left" ('s8L'), set 8's halves to start; or 'own', the side's own eight in the set shown (XIHQ before
-- this: slots 17-48, kept).
M.SRC_DEFAULT = { LR = 's8L', RL = 's8R', LL = 's8L', RR = 's8R' };

---A side's source: the set (1..8) and half ('L' / 'R'), or 'own'.
function M.source(side)
    local src = M.S and rawget(M.S, 'xb_src');
    local v = type(src) == 'table' and rawget(src, side) or nil;
    if v == 'own' then return 'own'; end
    local n, h = tostring(v or M.SRC_DEFAULT[side] or ''):match('^s(%d)([LR])$');
    n = tonumber(n);
    if not n or n < 1 or n > M.SETS then n, h = M.SRC_DEFAULT[side]:match('^s(%d)([LR])$'); n = tonumber(n); end
    return n, h;
end

function M.setSource(side, v)
    if not M.S then return; end
    M.S.xb_src = type(M.S.xb_src) == 'table' and M.S.xb_src or {};
    M.S.xb_src[side] = v;
    if M.saved then M.saved(); end
end

---Whether the WXHB uses the D-pad too ('both'), or only the face buttons (to start).
function M.wxBoth() return opt('xb_wx_buttons', 'face') == 'both'; end

---The hotbar set and slot of a side's i-th (1..8): the set shown's, or with the pet set up L2 / R2 the pet bar's
---first and second rows. The expanded holds and the WXHB: their source's half. The WXHB on the face
---buttons only: its D-pad is the trigger's own eight.
function M.ref(side, i)
    if (side == 'L' or side == 'R') then
        if M.petShown() then return side == 'L' and 'pet1' or 'pet2', i; end
        return M.setName(), M.BASE[side] + i;
    end
    if (side == 'LL' or side == 'RR') and i <= 4 and not M.wxBoth() then return M.ref(side:sub(1, 1), i); end
    local n, h = M.source(side);
    if n == 'own' then return M.setName(), M.BASE[side] + i; end
    return M.setName(n), (h == 'R' and 8 or 0) + i;
end

---The set shown now (1..M.SETS).
function M.set()
    local v = tonumber(M.S and rawget(M.S, 'xb_set')) or 1;
    if v < 1 or v > M.SETS or v ~= math.floor(v) then v = 1; end
    return v;
end

function M.setSet(n)
    if not M.S then return; end
    if M.petOut() then M.petAway = true; end   -- (a set picked: yours, not the pet's)
    M.S.xb_set = ((n - 1) % M.SETS) + 1;
    if M.saved then M.saved(); end
end

---The set one on (dir 1) or back (-1). With the pet set: between it and yours.
function M.step(dir)
    if M.petOut() then M.petAway = not M.petAway or nil; return M.set(); end
    M.setSet(M.set() + (dir or 1));
    return M.set();
end

---The hotbars' name for a cross hotbar set ('x3').
function M.setName(n) return 'x' .. tostring(n or M.set()); end

---The slot (1..48) a button is on the side held, or nil.
function M.slotFor(side, button)
    local i = M.INDEX[button];
    if not side or not i or not M.BASE[side] then return nil; end
    return M.BASE[side] + i;
end

---A trigger pressed or let go (b: the pad's buttons now). Works out the side shown.
function M.trigger(t, down, b)
    local now = M.sys.now();
    local mine, other = (t == 'l2') and 'L' or 'R', (t == 'l2') and 'R' or 'L';
    local mode = opt('xb_mode', 'hold');
    if down then
        downAt[t] = now;
        busy[t], heldT[t] = nil, true;
        local o = (t == 'l2') and 'r2' or 'l2';
        if b and b[o] then busy[o] = true; end   -- (the other held: an expanded hold, not its tap)
        if M.latched then   -- up by a tap (toggle / mixed): the same trigger puts it down, the other its own
            local was = M.latched;
            M.latched, M.side, holdBase = nil, nil, nil;
            if was == mine then return; end
        end
        if mode == 'toggle' then M.side, M.latched = mine, mine; return; end
        if M.side == other and opt('xb_expanded', true) and b[(other == 'L') and 'l2' or 'r2'] then
            M.side = other .. mine;   -- the other held first: expanded
        elseif not M.side then
            local up = lastUp[t];
            lastUp[t] = nil;
            if opt('xb_double', true) ~= false and up and now - up <= M.doubleWindow() then M.side = mine .. mine;
            else M.side = mine; end
            holdBase = t;
        end
    else
        -- a double tap's first half: a quick tap, nothing pressed meanwhile (a hold, or one that used the bar,
        -- never counts)
        local quick = now - (downAt[t] or -100) <= M.TAP and not busy[t] and M.side ~= mine .. mine;
        lastUp[t] = quick and now or nil;
        busy[t], heldT[t] = nil, nil;
        if mode == 'toggle' or M.latched then return; end
        local otherHeld = b[(t == 'l2') and 'r2' or 'l2'];
        if mode == 'mixed' and t == holdBase and M.side == mine and not otherHeld and now - (downAt[t] or now) <= M.TAP then
            M.latched, holdBase = mine, nil;   -- a tap: it stays up until a trigger again
            return;
        end
        if t == holdBase then
            -- the first trigger let go: the other's own eight if it's still held
            M.side = otherHeld and other or nil;
            holdBase = otherHeld and ((t == 'l2') and 'r2' or 'l2') or nil;
        elseif M.side and #M.side == 2 and M.side:sub(1, 1) ~= M.side:sub(2, 2) then
            M.side = M.side:sub(1, 1);   -- the second let go: back to the first's eight
        end
    end
    if debug.on then debug.log('pad: cross hotbar %s', M.side and M.SIDE_LABEL[M.side] or 'down'); end
end

---A slot's button pressed while the cross hotbar is up: its slot used. True when it was the bar's.
function M.press(button)
    local n = M.slotFor(M.side, button);
    if not n then return false; end
    for k in pairs(heldT) do busy[k] = true; end   -- (a slot used while held: that hold is no tap)
    M.pressed = { side = M.side, n = n, at = M.sys.now() };
    local set, at = M.ref(M.side, M.INDEX[button]);
    local ok, err = pcall(M.sys.use, set, at);
    if not ok then debug.log('pad: cross hotbar slot %d: %s', n, tostring(err)); end
    if (M.side == 'LL' or M.side == 'RR') and opt('xb_wx_return', false) == true then
        M.side = M.side:sub(1, 1);   -- back to the trigger's own eight
    end
    return true;
end

M.PICK = { y = 1, b = 2, a = 3, x = 4, up = 5, right = 6, down = 7, left = 8 };

---R1 held with a slot's button: that set (M.PICK).
function M.pickSet(button)
    local i = M.PICK[button];
    if not i then return false; end
    M.setSet(i);
    return true;
end

---The bar let go of at once (the pad left the field).
function M.reset()
    M.side, holdBase, M.latched = nil, nil, nil;
    lastUp, downAt, busy, heldT = {}, {}, {}, {};
end

function M.init(settings, saveFn) M.S, M.saved = settings, saveFn; end

return M;
