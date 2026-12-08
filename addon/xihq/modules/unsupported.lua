--[[
* XIHQ - controls another server may not allow: movement mode (A / D turn, Q / E strafe) and camera mode
* (mouselook and its feel: the pivot, camera height, lock-on framing, ease-back, XIHQ's lock-on key).
*
* On an XI: Forever Offline world (lib/xifoworld, the check Jump makes) both work as set. On any other server
* both are off until the player turns them on, warned first: a prompt the first time XIHQ is on there, or the
* mode's row in the settings (Camera, Keys). The answer is kept in each character's settings
* (unsupported = { asked, movement, camera }). Turning a mode on or off never changes its own settings
* (mouselook's on / off, the key layout): those are kept for when it's allowed.
--]]

local M = {
    asking = nil,   -- the warning up: { list = { 'movement', 'camera' }, first = true when the load's prompt, done }
    pretending = false,   -- /xihq controls pretend other: acts as on another server (this session only)
};

M.TITLE = 'Unsupported controls';
M.BODY = 'This server may not allow these controls. Using them could lead to action against your account. '
    .. 'You use them at your own risk; XIHQ and its author accept no liability.';
M.ENABLE, M.KEEP = 'Enable', 'Keep off';
M.MODES = { 'movement', 'camera' };
M.LABEL = { movement = 'Movement mode', camera = 'Camera mode' };
M.WHAT = { movement = 'A / D turn, Q / E strafe', camera = 'Mouselook, camera height, lock-on' };

local S, save, say = nil, function () end, function () end;
local pretendPrefs = nil;   -- while pretending, the answers in place of the saved ones (never saved)

-- Seams (tests replace them).
M.world = function () return require('lib.xifoworld').check(); end   -- true on an XI: Forever Offline world
M.onChange = function () end   -- set by XIHQ: puts a mode's change into effect (camera, keys)

---On an XI: Forever Offline world (everything allowed).
function M.home()
    if M.pretending then return false; end
    local ok, here = pcall(M.world);
    return ok and here == true;
end

---The settings: { asked, movement, camera }.
function M.prefs()
    if M.pretending then
        pretendPrefs = pretendPrefs or { asked = false, movement = false, camera = false };
        return pretendPrefs;
    end
    local p = S and rawget(S, 'unsupported');
    if p == nil and S then S.unsupported = { asked = false, movement = false, camera = false }; p = S.unsupported; end
    return p or { asked = false, movement = false, camera = false };
end

---Whether a mode ('movement', 'camera') works here.
function M.allowed(which)
    if M.home() then return true; end
    return rawget(M.prefs(), which) == true;
end

function M.init(s, saveFn, sayFn)
    S, save, say = s, saveFn or save, sayFn or say;
    M.asking = nil;
    M.pretending, pretendPrefs = false, nil;
    M.prefs();
end

---Another character's settings.
function M.settingsChanged(s)
    S = s;
    M.asking = nil;
    pretendPrefs = nil;
    M.prefs();
    pcall(M.onChange);
end

---Shows the warning for these modes. done(enabled): called once answered.
function M.ask(list, done)
    M.asking = { list = list, done = done };
end

local function names(list)
    local t = {};
    for i, w in ipairs(list) do t[i] = M.LABEL[w]; end
    return table.concat(t, ' and ');
end

---The warning's answer. enable: "Enable" (else "Keep off", or closed). chosen: which of the list to turn on (nil:
---all of it).
function M.answer(enable, chosen)
    local q = M.asking;
    M.asking = nil;
    if not q then return; end
    local p = M.prefs();
    local on = {};
    if enable then
        for _, w in ipairs(q.list) do
            if chosen == nil or chosen[w] then p[w] = true; on[#on + 1] = w; end
        end
    end
    if q.first then p.asked = true; end
    if not M.pretending then save(); end
    pcall(M.onChange);
    if #on > 0 then
        say(names(on) .. ' on.');
    elseif q.first then
        say('Movement and camera modes off. Settings can turn them on.');
    end
    if q.done then pcall(q.done, #on > 0); end
end

---A mode's row in the settings: on asks first (warned); off at once.
function M.set(which, on)
    if not on then
        local p = M.prefs();
        if rawget(p, which) == true then
            p[which] = false;
            if not M.pretending then save(); end
            pcall(M.onChange);
            say(M.LABEL[which] .. ' off.');
        end
        return;
    end
    if M.allowed(which) then return; end
    M.ask({ which });
end

---Each frame: the first time XIHQ is on (active) in a character on another server, the prompt.
function M.tick(active)
    if M.asking or not active or not S then return; end
    if rawget(M.prefs(), 'asked') == true or M.home() then return; end
    M.asking = { list = { 'movement', 'camera' }, first = true };
end

---/xihq controls pretend other|off (a test switch, not in the help): acts as on another server until off or a
---reload, with no answers yet (so the first prompt comes), the saved ones untouched. Jump and the rest go on
---checking the world themselves.
local function pretend(v)
    if v ~= 'other' and v ~= 'off' then say('Usage: /xihq controls pretend other|off'); return; end
    M.pretending, pretendPrefs, M.asking = v == 'other', nil, nil;
    pcall(M.onChange);
    say(M.pretending and 'Pretending another server (this session).' or 'Pretend off.');
end

---/xihq controls [movement|camera on|off [yes]]: the modes here, or one turned on or off (on needs "yes" when
---the warning can't be shown).
function M.slash(args, canShow)
    local which, v = (args[3] or ''):lower(), (args[4] or ''):lower();
    if which == 'pretend' then pretend(v); return; end
    if (which == 'movement' or which == 'camera') and (v == 'on' or v == 'off') then
        if v == 'off' or M.allowed(which) then
            M.set(which, v == 'on');
            if v == 'on' then say(M.LABEL[which] .. ' on.'); end
            return;
        end
        if (args[5] or ''):lower() == 'yes' then
            M.asking = { list = { which } };
            M.answer(true);
        elseif canShow then
            M.ask({ which });
        else
            say(M.BODY);
            say(('/xihq controls %s on yes turns it on.'):format(which));
        end
        return;
    end
    if which ~= '' then say('Usage: /xihq controls [movement|camera on|off]'); return; end
    if M.home() then say('Movement and camera modes: on (XI: Forever Offline world).'); return; end
    say(('Movement mode %s, camera mode %s.%s'):format(M.allowed('movement') and 'on' or 'off',
        M.allowed('camera') and 'on' or 'off', M.pretending and ' (pretend)' or ''));
end

return M;
