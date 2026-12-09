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
M.DOUBLE = 0.3;   -- seconds between a trigger let go and pressed again for a double tap

M.sys = {
    now = os.clock,
    use = function () return false; end,   -- (set, n) uses a slot (modules/ui/windows/crossbar)
    say = function () end,
};

local lastUp = {};   -- trigger -> when it was let go (double tap)
local holdBase;      -- the trigger the side began with

local function opt(k, def)
    local v = M.S and rawget(M.S, k);
    if v == nil then return def; end
    return v;
end
M.opt = opt;

---The set shown now (1..M.SETS).
function M.set()
    local v = tonumber(M.S and rawget(M.S, 'xb_set')) or 1;
    if v < 1 or v > M.SETS or v ~= math.floor(v) then v = 1; end
    return v;
end

function M.setSet(n)
    if not M.S then return; end
    M.S.xb_set = ((n - 1) % M.SETS) + 1;
    if M.saved then M.saved(); end
end

---The set one on (dir 1) or back (-1).
function M.step(dir) M.setSet(M.set() + (dir or 1)); return M.set(); end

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
    if down then
        if M.side == other and opt('xb_expanded', true) and b[(other == 'L') and 'l2' or 'r2'] then
            M.side = other .. mine;   -- the other held first: expanded
        elseif not M.side then
            local up = lastUp[t];
            if opt('xb_double', false) and up and now - up <= M.DOUBLE then M.side = mine .. mine;
            else M.side = mine; end
            holdBase = t;
        end
    else
        lastUp[t] = now;
        local otherHeld = b[(t == 'l2') and 'r2' or 'l2'];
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
    M.pressed = { side = M.side, n = n, at = M.sys.now() };
    local ok, err = pcall(M.sys.use, M.setName(), n);
    if not ok then debug.log('pad: cross hotbar slot %d: %s', n, tostring(err)); end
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
function M.reset() M.side, holdBase = nil, nil; end

function M.init(settings, saveFn) M.S, M.saved = settings, saveFn; end

return M;
