--[[
* XIHQ - someone's level, for the target bar ("Lv 12").
*
*   a monster    what /check said (0x029: messages 170-178 carry its level; 249, "impossible to gauge", is ??),
*                else what widescan listed (0x0F4), else the levels the server spawns it at (lib/moblevels, made
*                by tools/gen_moblevels.py: "Lv 10-12"; on XI: Forever Offline only, lib/serverprofile). A
*                notorious monster's level is hidden: ??.
*   your party   their main job's level.
*   anyone else  not known: nothing.
--]]

local M = { checked = {}, scanned = {}, blocks = {} };

M.CHECK_LO, M.CHECK_HI, M.IMPOSSIBLE = 170, 178, 249;
M.DEATH = { [6] = true, [20] = true, [97] = true, [113] = true, [406] = true, [605] = true, [646] = true };

local function u32(s, at)
    local a, b, c, d = s:byte(at + 1, at + 4);
    return (a or 0) + (b or 0) * 256 + (c or 0) * 65536 + (d or 0) * 16777216;
end
local function u16(s, at)
    local a, b = s:byte(at + 1, at + 2);
    return (a or 0) + (b or 0) * 256;
end

---The server's spawn levels for one block of ids (a zone): { { first, last, low, high, nm }, ... }.
function M.block(b)
    local runs = M.blocks[b];
    if runs then return runs; end
    runs = {};
    if M.data == nil then
        local okP, fits = pcall(function () return require('lib.serverprofile').trust('moblevels'); end);
        local ok, t = false, nil;
        if not okP or fits == true then ok, t = pcall(require, 'lib.moblevels'); end
        M.data = ok and type(t) == 'table' and t or false;
    end
    local text = M.data and M.data[b];
    if type(text) == 'string' then
        for first, last, lo, hi, nm in text:gmatch('(%d+)%-?(%d*):(%d+)%-?(%d*)(n?)') do
            first, lo = tonumber(first), tonumber(lo);
            runs[#runs + 1] = { first, tonumber(last) or first, lo, tonumber(hi) or lo, nm == 'n' };
        end
    end
    M.blocks[b] = runs;
    return runs;
end

---The levels the server spawns a monster (server id) at: low, high, notorious; or nil.
function M.spawn(serverId)
    if not serverId or serverId <= 0 then return nil; end
    local runs = M.block(math.floor(serverId / 4096));
    local idx = serverId % 4096;
    local lo, hi = 1, #runs;
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2);
        local r = runs[mid];
        if idx < r[1] then hi = mid - 1;
        elseif idx > r[2] then lo = mid + 1;
        else return r[3], r[4], r[5]; end
    end
    return nil;
end

function M.packet_in(e)
    local s = e.data;
    if type(s) ~= 'string' then return; end
    if e.id == 0x029 and #s >= 0x1A then
        local target, param, message = u32(s, 0x08), u32(s, 0x0C), u16(s, 0x18) % 0x8000;
        if message >= M.CHECK_LO and message <= M.CHECK_HI and param > 0 and param < 256 then
            M.checked[target] = param;
        elseif message == M.IMPOSSIBLE then
            M.checked[target] = '??';
        elseif M.DEATH[message] then
            M.checked[target] = nil;
            M.scanned[u16(s, 0x16)] = nil;
        end
    elseif e.id == 0x0F4 and #s >= 0x08 then
        local index, level, kind = u16(s, 0x04), s:byte(0x07), s:byte(0x08);
        if kind == 2 and level and level > 0 then M.scanned[index] = level; end
    elseif e.id == 0x00A then
        M.checked, M.scanned = {}, {};
    end
end

---"12", "10-12", "??", or nil: someone's level as the target bar shows it. e: game.entity's.
function M.of(e)
    if not e then return nil; end
    if e.isMob then
        local c = M.checked[e.serverId];
        if c then return tostring(c); end
        local lo, hi, nm = M.spawn(e.serverId);
        if nm then return '??'; end
        local w = M.scanned[e.index];
        if w then return tostring(w); end
        if not lo then return nil; end
        return lo == hi and tostring(lo) or (lo .. '-' .. hi);
    end
    for _, p in ipairs(require('modules.ui.game').party()) do
        if p.serverId == e.serverId and (p.level or 0) > 0 then return tostring(p.level); end
    end
    return nil;
end

return M;
