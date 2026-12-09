--[[
* XIHQ - someone's level, for the target bar ("Lv 12").
*
*   a monster    what /check said (0x029: messages 170-178 carry its level; 249, "impossible to gauge", is ??),
*                else what widescan listed (0x0F4), else the levels the server spawns it at (lib/moblevels, made
*                by tools/gen_moblevels.py: "Lv 10-12"; on XI: Forever Offline only, lib/serverprofile), or on
*                retail the levels MobDB has for its name in this zone (lib/retail_moblevels). A notorious
*                monster's level is hidden: ??.
*   your party   their main job's level.
*   anyone else  not known: nothing.
--]]

local M = { checked = {}, scanned = {}, blocks = {}, zones = {} };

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
    local data = M.table();
    local text = data and not data.byName and data[b];
    if type(text) == 'string' then
        for first, last, lo, hi, nm in text:gmatch('(%d+)%-?(%d*):(%d+)%-?(%d*)(n?)') do
            first, lo = tonumber(first), tonumber(lo);
            runs[#runs + 1] = { first, tonumber(last) or first, lo, tonumber(hi) or lo, nm == 'n' };
        end
    end
    M.blocks[b] = runs;
    return runs;
end

---This server's monster levels: by server id block, or { byName = { [zone] = text } }; false when none fit.
function M.table()
    if M.data == nil then
        local okP, t = pcall(function () return require('lib.serverprofile').table('moblevels'); end);
        if not okP then okP, t = pcall(require, 'lib.moblevels'); end
        M.data = okP and type(t) == 'table' and t or false;
        M.zones = {};
    end
    return M.data;
end

---Your zone (a seam for tests).
M.zone = function ()
    local ok, z = pcall(function () return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0); end);
    return ok and z or 0;
end

---The levels a monster has by its name in this zone (tables by name): low, high, notorious; or nil.
function M.named(name)
    local data = M.table();
    if not (data and data.byName and name) then return nil; end
    local z = M.zone();
    local names = M.zones[z];
    if not names then
        names = {};
        for entry in tostring(data.byName[z] or ''):gmatch('[^|]+') do
            local n, lo, hi, nm = entry:match('^(.-):(%d*)%-?(%d*)(n?)$');
            if n then names[n] = { tonumber(lo), tonumber(hi) or tonumber(lo), nm == 'n' }; end
        end
        M.zones[z] = names;
    end
    local r = names[name];
    if not r then return nil; end
    return r[1], r[2], r[3];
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
        if not lo and not nm then lo, hi, nm = M.named(e.name); end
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
