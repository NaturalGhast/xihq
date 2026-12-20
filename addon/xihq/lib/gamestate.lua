--[[
* XIHQ - what the game is doing: which menu is open, whether an event or cutscene runs,
* whether the interface is hidden. Signatures are the ones XIUI uses (credited there to Velyn).
--]]

local M = {};

local pGameMenu        = ashita.memory.find('FFXiMain.dll', 0, '8B480C85C974??8B510885D274??3B05', 16, 0);
local pEventSystem     = ashita.memory.find('FFXiMain.dll', 0, 'A0????????84C0741AA1????????85C0741166A1????????663B05????????0F94C0C3', 0, 0);
local pInterfaceHidden = ashita.memory.find('FFXiMain.dll', 0, '8B4424046A016A0050B9????????E8????????F6D81BC040C3', 0, 0);

---The open menu's object and its header (0, 0 when none): for /xihq debug's look at a menu.
function M.menuObject()
    if pGameMenu == 0 then return 0, 0; end
    local p = ashita.memory.read_uint32(pGameMenu);
    if p == 0 then return 0, 0; end
    p = ashita.memory.read_uint32(p);
    if p == 0 then return 0, 0; end
    return p, ashita.memory.read_uint32(p + 4);
end

---The open menu's name, without the "menu" prefix and padding ('' when none).
function M.rawMenu()
    if pGameMenu == 0 then return ''; end
    local p = ashita.memory.read_uint32(pGameMenu);
    if p == 0 then return ''; end
    p = ashita.memory.read_uint32(p);
    if p == 0 then return ''; end
    local header = ashita.memory.read_uint32(p + 4);
    if header == 0 then return ''; end
    local name = ashita.memory.read_string(header + 0x46, 16):gsub('%z', ''):gsub('%s+$', '');
    return name:match('^menu%s+(.+)') or name;
end

-- A menu XIHQ holds open hidden under its own window (modules/ui/ahgame.holds, once loaded): XIHQ's, not a game
-- menu.
M.heldByXihq = function (name)
    local ag = package.loaded['modules.ui.ahgame'];
    return type(ag) == 'table' and type(ag.holds) == 'function' and ag.holds(name) == true;
end

---The menu with the focus as XIHQ treats it: '' for one it holds hidden (its window takes the keys and mouse:
---the cursor, the chat line's keys); the game's name otherwise. rawMenu: the game's, whatever holds it.
function M.menu()
    local name = M.rawMenu();
    if name ~= '' then
        local ok, held = pcall(M.heldByXihq, name);
        if ok and held then return ''; end
    end
    return name;
end

-- Menu names the game reports while you can still move and look about: the chat line (inline), its mode
-- picker (chatctrl), and the command menu on a target (playermo: Chat / Magic / Abilities / Items).
M.FREE_MENUS = { [''] = true, inline = true, playermo = true, chatctrl = true };
-- The game's own chat line and its mode picker: the keyboard is the line's while either is up.
M.TYPING = { inline = true, chatctrl = true };
-- The macro palettes Ctrl / Alt bring up take the focus while the key is held, but they don't take the
-- keyboard from XIHQ: its Ctrl/Alt binds (Ctrl+Tab, Ctrl+1-0, yours) still work over them.
M.PALETTES = { mcr1pall = true, mcr2pall = true, mcr1long = true, mcr2long = true };

---True while XIHQ leaves the game's command menu be (its fight form: modules/ui/cmdmenu).
function M.cmdmenuLeftBe()
    local ok, cm = pcall(require, 'modules.ui.cmdmenu');
    return ok and cm.leftBe ~= nil;
end

---True while you fight (engaged: your status 1).
function M.engaged()
    local ok, r = pcall(function ()
        local mm = AshitaCore:GetMemoryManager();
        local idx = mm:GetParty():GetMemberTargetIndex(0);
        return idx ~= 0 and mm:GetEntity():GetStatus(idx) == 1;
    end);
    return ok and r == true;
end

---The game's own piece that Esc should go to first (nil when none): an event, any menu with the focus (the
---command menu and the chat line included), or the chat line (inputOpen: Ashita says it is open). Not the
---command menu in its fight form: up while you fight, or for an attack the server never took up, and Esc doesn't
---close it (modules/ui/cmdmenu leaves it be; Esc disengages: modules/camera/lock).
function M.openPiece(name, inputOpen)
    if M.event() then return 'an event'; end
    name = name or M.menu();
    if name == 'playermo' and (M.engaged() or M.cmdmenuLeftBe()) then name = ''; end
    if name ~= '' then return M.TYPING[name] and 'its chat line' or ('menu "' .. name .. '"'); end
    if inputOpen then return 'its chat line'; end
    return nil;
end

---True while any game menu is up that Esc should close (the command menu and the chat line included).
function M.menuOpen(name)
    return M.openPiece(name) ~= nil;
end

---Why the keyboard is the game's as it is (nil: XIHQ may remap it and act on its keys): an event, a menu that
---reads the keys, or its own chat line being typed in (inputOpen: Ashita says it is open).
function M.keysTaken(name, inputOpen)
    if M.event() then return 'an event'; end
    name = name or M.menu();
    if not M.noMenu(name) and not M.PALETTES[name] then return 'menu "' .. name .. '"'; end
    if M.TYPING[name] or inputOpen then return 'its chat line'; end
    return nil;
end

---True when no game menu has the keyboard and mouse.
function M.noMenu(name)
    return M.FREE_MENUS[name or M.menu()] == true;
end

---True while an event (NPC talk, cutscene) runs.
function M.event()
    if pEventSystem == 0 then return false; end
    local p = ashita.memory.read_uint32(pEventSystem + 1);
    return p ~= 0 and ashita.memory.read_uint8(p) == 1;
end

---True while the game's interface is hidden (screenshot mode).
function M.interfaceHidden()
    if pInterfaceHidden == 0 then return false; end
    local p = ashita.memory.read_uint32(pInterfaceHidden + 10);
    return p ~= 0 and ashita.memory.read_uint8(p + 0xB4) == 1;
end

-- Within one of XIHQ's frames (xihq.lua: frameBegin before it draws, frameEnd after) the game can't move on, so
-- inWorld and loggedIn are read once and kept till the frame ends: some 13 asks a frame, each a few of Ashita's
-- calls (each lookup on its objects makes a function: ~0.5 KB, ~0.012 ms an ask). Outside a frame (keys, the mouse,
-- packets) they are read every time, as before.
local inFrame, keptWorld, keptLogged = false, nil, nil;
function M.frameBegin() inFrame, keptWorld, keptLogged = true, nil, nil; end
function M.frameEnd() inFrame, keptWorld, keptLogged = false, nil, nil; end

local function readWorld()
    local party = AshitaCore:GetMemoryManager():GetParty();
    return party ~= nil and party:GetMemberTargetIndex(0) ~= 0;
end

---True while a character is in the world (the party has you), whatever the connection.
function M.inWorld()
    if not inFrame then return readWorld(); end
    if keptWorld == nil then keptWorld = readWorld(); end
    return keptWorld;
end

local function sessionActive() return require('lib.session').active(); end

local function readLogged()
    if not M.inWorld() then return false; end
    local ok, on = pcall(sessionActive);
    return not ok or on == true;
end

---True once a character is in the world, in a game session (lib/session: logged in, the server talking).
function M.loggedIn()
    if not inFrame then return readLogged(); end
    if keptLogged == nil then keptLogged = readLogged(); end
    return keptLogged;
end

---The current character's name ('' when none).
function M.playerName()
    local party = AshitaCore:GetMemoryManager():GetParty();
    return (party and party:GetMemberName(0)) or '';
end

return M;
