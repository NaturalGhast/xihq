--[[
* XIHQ - the HUD's places by input: one set while the pad is the input in use, another with the mouse and
* keyboard (Settings > Controller > "Own HUD layout with the pad", on to start). When the input changes, the
* elements' places and sizes are kept for the one left and the other's put back (the first time there's
* nothing kept, so the HUD stays as it is). HUD Layout edits the one in use; nothing changes while it's open.
* Kept in settings.hud_by_input = { pad = { [id] = { x, y, size } }, mouse = { ... } }.
--]]

local M = { mode = nil };

local function wm() return require('modules.ui.wm'); end
local function hl() return require('modules.ui.hudlayout'); end

M.sys = {
    padOn = function () local p = require('modules.pad.init'); return p.on == true; end,
    inUse = function () return require('modules.pad.init').inUse(); end,
    padS = function () return rawget(wm().S or {}, 'pad'); end,
};

---Whether the pad's HUD places are its own.
function M.enabled()
    local S = M.sys.padS();
    return not (type(S) == 'table' and rawget(S, 'hud_own') == false);
end

---The input whose places are up: 'pad' or 'mouse'.
function M.want()
    if not M.sys.padOn() then return 'mouse'; end
    return M.sys.inUse() and 'pad' or 'mouse';
end

local function places()
    local out = {};
    for _, def in ipairs(hl().elements()) do
        if not def.external then
            local st = wm().state(def.id);
            if st.x then out[def.id] = { x = st.x, y = st.y, size = wm().ownSize(st) }; end
        end
    end
    return out;
end

local function same(a, b)
    if not a or not b then return false; end
    for id, p in pairs(a) do
        local q = b[id];
        if not q or q.x ~= p.x or q.y ~= p.y or q.size ~= p.size then return false; end
    end
    for id in pairs(b) do if not a[id] then return false; end end
    return true;
end

local function put(list)
    for _, def in ipairs(hl().elements()) do
        local p = list[def.id];
        if p and not def.external then
            local st = wm().state(def.id);
            st.x, st.y, st.size = p.x, p.y, p.size;
        end
    end
end

---Every frame: when the input changes, its places put up.
function M.frame()
    if not M.enabled() then M.mode = nil; return; end
    if hl().on then return; end   -- (HUD Layout open: what it edits stays put)
    local want = M.want();
    if want == M.mode then return; end
    local S = wm().S;
    if type(S) ~= 'table' then return; end
    S.hud_by_input = S.hud_by_input or {};
    local store = S.hud_by_input;
    local changed = false;
    if M.mode then
        local now = places();
        if not same(now, store[M.mode]) then store[M.mode] = now; changed = true; end
    end
    if store[want] then put(store[want]); end
    M.mode = want;
    if changed and wm().saved then wm().saved(); end
end

---HUD Layout's title tag: which input's places it edits.
function M.tag()
    if not M.enabled() or not M.sys.padOn() then return nil; end
    return M.mode == 'pad' and 'Controller' or 'Mouse & keyboard';
end

return M;
