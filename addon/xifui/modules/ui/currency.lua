--[[
* xifui - your currencies, as the game's Currencies menus show them.
*
* The client doesn't keep them: the game asks the server when its menu opens (0x10F for Currencies, 0x115
* for Currencies 2) and the answers come back as 0x113 and 0x118. xifui asks the same way when its Currency
* window opens (and on Refresh), and keeps the last answers in the settings so they show at once next time.
*
* Offsets are the packets' own (from 0x04; the header is 0x00-0x03), after Windower's packet notes, and
* match the order of the server's char_points table. Currencies 2 is only read as far as its offsets are
* sure (Bayld to Mweya Plasm); /xifui debug logs both packets whole to check them against the game's menu.
--]]

local debug = require('lib.debug');

local M = { S = nil, saved = nil };

-- { packet, offset, size in bytes, name } in groups, as they're shown.
M.GROUPS = {
    { name = 'Conquest & Nations', list = {
        { 0x113, 0x04, 4, "Conquest Points (San d'Oria)", nation = 0 },
        { 0x113, 0x08, 4, 'Conquest Points (Bastok)', nation = 1 },
        { 0x113, 0x0C, 4, 'Conquest Points (Windurst)', nation = 2 },
        { 0x113, 0x7C, 4, 'Imperial Standing' },
        { 0x113, 0xA4, 4, 'Allied Notes' },
        { 0x113, 0xBE, 1, 'Imperial Army ID Tags' },
        { 0x113, 0xBF, 1, 'Op Credits' },
        { 0x113, 0xAA, 2, 'Login Points' },
        { 0x113, 0xE4, 4, 'Unity Accolades' },
    } },
    { name = 'Seals & Crests', list = {
        { 0x113, 0x10, 2, 'Beastmen\'s Seals' },
        { 0x113, 0x12, 2, 'Kindred\'s Seals' },
        { 0x113, 0x14, 2, 'Kindred\'s Crests' },
        { 0x113, 0x16, 2, 'High Kindred\'s Crests' },
        { 0x113, 0x18, 2, 'Sacred Kindred\'s Crests' },
        { 0x113, 0x1A, 2, 'Ancient Beastcoins' },
    } },
    { name = 'Crafting', list = {
        { 0x113, 0x20, 4, 'Guild Points (Fishing)' },
        { 0x113, 0x24, 4, 'Guild Points (Woodworking)' },
        { 0x113, 0x28, 4, 'Guild Points (Smithing)' },
        { 0x113, 0x2C, 4, 'Guild Points (Goldsmithing)' },
        { 0x113, 0x30, 4, 'Guild Points (Clothcraft)' },
        { 0x113, 0x34, 4, 'Guild Points (Leathercraft)' },
        { 0x113, 0x38, 4, 'Guild Points (Bonecraft)' },
        { 0x113, 0x3C, 4, 'Guild Points (Alchemy)' },
        { 0x113, 0x40, 4, 'Guild Points (Cooking)' },
        { 0x113, 0x44, 4, 'Cinders' },
        { 0x113, 0x48, 1, 'Fire Fewell' }, { 0x113, 0x49, 1, 'Ice Fewell' }, { 0x113, 0x4A, 1, 'Wind Fewell' },
        { 0x113, 0x4B, 1, 'Earth Fewell' }, { 0x113, 0x4C, 1, 'Lightning Fewell' }, { 0x113, 0x4D, 1, 'Water Fewell' },
        { 0x113, 0x4E, 1, 'Light Fewell' }, { 0x113, 0x4F, 1, 'Dark Fewell' },
    } },
    { name = 'Battle', list = {
        { 0x113, 0x1C, 2, 'Valor Points' },
        { 0x113, 0x1E, 2, 'Scyld' },
        { 0x113, 0x50, 4, 'Ballista Points' },
        { 0x113, 0x54, 4, 'Fellow Points' },
        { 0x113, 0x80, 4, 'Assault Points (Leujaoam Sanctum)' },
        { 0x113, 0x84, 4, 'Assault Points (Mamool Ja Training Grounds)' },
        { 0x113, 0x88, 4, 'Assault Points (Lebros Cavern)' },
        { 0x113, 0x8C, 4, 'Assault Points (Periqia)' },
        { 0x113, 0x90, 4, 'Assault Points (Ilrusi Atoll)' },
        { 0x113, 0x94, 4, 'Assault Points (Nyzul Isle)' },
        { 0x113, 0x98, 4, 'Zeni' },
        { 0x113, 0xA0, 4, 'Therion Ichor' },
        { 0x113, 0xAC, 4, 'Cruor' },
        { 0x113, 0xB0, 4, 'Resistance Credits' },
        { 0x113, 0xB4, 4, 'Dominion Notes' },
        { 0x113, 0xB8, 1, '5th Echelon Battle Trophies' }, { 0x113, 0xB9, 1, '4th Echelon Battle Trophies' },
        { 0x113, 0xBA, 1, '3rd Echelon Battle Trophies' }, { 0x113, 0xBB, 1, '2nd Echelon Battle Trophies' },
        { 0x113, 0xBC, 1, '1st Echelon Battle Trophies' },
        { 0x113, 0xBD, 1, 'Cave Conservation Points' },
        { 0x113, 0xC0, 4, 'Traverser Stones' },
        { 0x113, 0xC4, 4, 'Voidstones' },
        { 0x113, 0xC8, 4, 'Kupofried\'s Corundums' },
        { 0x113, 0xCC, 1, 'Moblin Pheromone Sacks' },
        { 0x113, 0x6C, 2, 'Infamy' },
        { 0x113, 0x6E, 2, 'Prestige' },
        { 0x113, 0x70, 4, 'Legion Points' },
        { 0x113, 0x74, 4, 'Sparks of Eminence' },
        { 0x113, 0x78, 4, 'Shining Stars' },
        { 0x113, 0xE0, 4, 'Reclamation Marks' },
    } },
    { name = 'Games & Pastimes', list = {
        { 0x113, 0x58, 2, "Chocobucks (San d'Oria)" },
        { 0x113, 0x5A, 2, 'Chocobucks (Bastok)' },
        { 0x113, 0x5C, 2, 'Chocobucks (Windurst)' },
        { 0x113, 0x5E, 2, 'Daily Tally' },
        { 0x113, 0x60, 4, 'Research Marks' },
        { 0x113, 0x64, 1, 'Wizened Tunnel Worms' },
        { 0x113, 0x65, 1, 'Wizened Morion Worms' },
        { 0x113, 0x66, 1, 'Wizened Phantom Worms' },
        { 0x113, 0x68, 4, 'Moblin Marbles' },
        { 0x113, 0x9C, 4, 'Jettons' },
        { 0x113, 0xA8, 2, 'A.M.A.N. Vouchers' },
        { 0x113, 0xCE, 1, "Rem's Tale ch.1" }, { 0x113, 0xCF, 1, "Rem's Tale ch.2" }, { 0x113, 0xD0, 1, "Rem's Tale ch.3" },
        { 0x113, 0xD1, 1, "Rem's Tale ch.4" }, { 0x113, 0xD2, 1, "Rem's Tale ch.5" }, { 0x113, 0xD3, 1, "Rem's Tale ch.6" },
        { 0x113, 0xD4, 1, "Rem's Tale ch.7" }, { 0x113, 0xD5, 1, "Rem's Tale ch.8" }, { 0x113, 0xD6, 1, "Rem's Tale ch.9" },
        { 0x113, 0xD7, 1, "Rem's Tale ch.10" },
    } },
    { name = 'Crystals Stored', list = {
        { 0x113, 0xE8, 2, 'Fire Crystals' }, { 0x113, 0xEA, 2, 'Ice Crystals' }, { 0x113, 0xEC, 2, 'Wind Crystals' },
        { 0x113, 0xEE, 2, 'Earth Crystals' }, { 0x113, 0xF0, 2, 'Lightning Crystals' }, { 0x113, 0xF2, 2, 'Water Crystals' },
        { 0x113, 0xF4, 2, 'Light Crystals' }, { 0x113, 0xF6, 2, 'Dark Crystals' },
        { 0x113, 0xF8, 2, 'Deeds' },
    } },
    { name = 'Adoulin & Later', list = {
        { 0x118, 0x04, 4, 'Bayld' },
        { 0x118, 0x08, 2, 'Kinetic Units' },
        { 0x118, 0x0A, 1, 'Coalition Imprimaturs' },
        { 0x118, 0x0B, 1, 'Mystical Canteens' },
        { 0x118, 0x0C, 4, 'Obsidian Fragments' },
        { 0x118, 0x10, 2, 'Lebondopt Wings' },
        { 0x118, 0x12, 2, 'Pulchridopt Wings' },
        { 0x118, 0x14, 4, 'Mweya Plasm Corpuscles' },
    } },
};

-- ---------------------------------------------------------------- saved answers

local function C()
    local S = M.S;
    if not S then return {}; end
    local c = rawget(S, 'currency');
    if type(c) ~= 'table' then c = {}; S.currency = c; end
    return c;
end
M.C = C;

local function hex(s) return (s:gsub('.', function (ch) return ('%02X'):format(ch:byte()); end)); end
local function unhex(h)
    return (tostring(h or ''):gsub('%x%x', function (b) return string.char(tonumber(b, 16)); end));
end

---packet_in: keeps the server's currency answers.
function M.packet_in(e)
    if (e.id ~= 0x113 and e.id ~= 0x118) or not e.data then return; end
    local c = C();
    c[('p%03X'):format(e.id)] = hex(e.data);
    c[('t%03X'):format(e.id)] = os.time();
    M.dirty = true;
    if debug.on then debug.log('currency: 0x%03X (%d bytes) %s', e.id, #e.data, hex(e.data)); end
end

---Saves a moment after an answer came.
function M.tick()
    if M.dirty then
        M.dirty = false;
        if M.saved then M.saved(); end
    end
end

---A packet's bytes as last kept (nil before any answer).
function M.packet(id)
    local h = rawget(C(), ('p%03X'):format(id));
    return h and unhex(h) or nil;
end

---When an answer came (os.time), or nil.
function M.when(id) return rawget(C(), ('t%03X'):format(id)); end

local function read(data, off, size)
    if not data or #data < off + size then return nil; end
    local v = 0;
    for k = size - 1, 0, -1 do v = v * 256 + data:byte(off + 1 + k); end
    if size == 4 and v >= 0x80000000 then v = v - 0x100000000; end   -- signed (the daily tally is -1 unset)
    return v;
end
M.read = read;

---Every group with its values: { name, list = { { name, value (nil: not sent), nation } } }.
function M.groups()
    local p = { [0x113] = M.packet(0x113), [0x118] = M.packet(0x118) };
    local out = {};
    for _, g in ipairs(M.GROUPS) do
        local list = {};
        for _, d in ipairs(g.list) do
            list[#list + 1] = { name = d[4], value = read(p[d[1]], d[2], d[3]), nation = d.nation };
        end
        out[#out + 1] = { name = g.name, list = list };
    end
    return out;
end

-- ---------------------------------------------------------------- asking

M.lastAsk = -100;

---Asks the server for both currency lists (as the game's menus do). Not more than once in 5 seconds.
function M.ask()
    if os.clock() - M.lastAsk < 5 then return false; end
    M.lastAsk = os.clock();
    local ok, pm = pcall(function () return AshitaCore:GetPacketManager(); end);
    if not ok or not pm then return false; end
    -- header only: id low byte, then size (4 bytes = 1 unit) << 1 with the id's ninth bit
    local a = pcall(pm.AddOutgoingPacket, pm, 0x10F, { 0x0F, 0x03, 0x00, 0x00 });
    local b = pcall(pm.AddOutgoingPacket, pm, 0x115, { 0x15, 0x03, 0x00, 0x00 });
    debug.log('currency: asked the server (0x10F %s, 0x115 %s)', tostring(a), tostring(b));
    return a or b;
end

return M;
