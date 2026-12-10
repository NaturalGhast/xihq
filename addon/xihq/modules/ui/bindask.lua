--[[
* XIHQ - Ashita binds on XIHQ's keys (lib/ashitabinds): read once at load, asked about one at a time in XIHQ's
* own window (windows/bindask), in the load's prompts (modules/ui/prompts 'binds'):
*   Unbind         /unbind for this session
*   Always unbind  the same each load, without asking (saved per key and bind)
*   Keep           never asked again for that bind (saved)
* Closed by its X or Esc: asked again next load. With XIHQ's windows off: a chat line instead. Never edits a script.
--]]

local binds = require('lib.ashitabinds');
local debug = require('lib.debug');

local M = {};

M.TITLE = 'Ashita Keybind';
M.UNBIND, M.ALWAYS, M.KEEP = 'Unbind', 'Always unbind', 'Keep';

-- set by XIHQ
M.settings = function () return nil; end   -- xui.settings.ui
M.save = function () end
M.root = function () return AshitaCore:GetInstallPath(); end
M.own = function () return require('modules.keys.init').bindList(); end
M.command = function (c) AshitaCore:GetChatManager():QueueCommand(1, c); end
M.chat = function (text) print('[XIHQ] ' .. text); end
M.windowsOn = function () return true; end

M.queue = {};
M.asking = nil;
M.checked = false;

---Answers kept: [key|bind] = 'always' | 'keep'.
local function answers()
    local u = M.settings();
    if type(u) ~= 'table' then return {}; end
    if type(rawget(u, 'ashita_binds')) ~= 'table' then u.ashita_binds = {}; end
    return u.ashita_binds;
end

function M.answerKey(c) return c.name .. '|' .. c.cmd; end

---The question: "Ashita binds I to /xiui satchel, so Inventory won't open with I."
function M.text(c)
    local what = tostring(c.id or ''):find('^win_') and "won't open" or "won't work";
    return ('Ashita binds %s to %s, so %s %s with %s.'):format(c.name, c.cmd, c.label or c.id, what, c.name);
end

function M.chatText(c)
    return M.text(c) .. (' Remove it from scripts\\%s or type /unbind %s.'):format(c.file or 'default.txt', c.token);
end

local function unbind(c)
    pcall(M.command, '/unbind ' .. c.token);
    debug.log('ashita binds: /unbind %s (%s)', c.token, c.cmd);
end

---Once, at load: the conflicts, each asked, unbound (Always) or left (Keep).
function M.check()
    M.checked, M.queue, M.asking = true, {}, nil;
    local okR, root = pcall(M.root);
    if not okR or not root then return; end
    local okO, own = pcall(M.own);
    local list = binds.conflicts(binds.read(root), okO and own or {});
    local a = answers();
    local win = M.windowsOn() == true;
    for _, c in ipairs(list) do
        local ans = a[M.answerKey(c)];
        debug.log('ashita binds: %s -> %s (%s), XIHQ\'s %s; answer %s', c.token, c.cmd, c.file or '?', c.id, tostring(ans));
        if ans == 'always' then unbind(c);
        elseif ans ~= 'keep' then
            if win then M.queue[#M.queue + 1] = c; else pcall(M.chat, M.chatText(c)); end
        end
    end
end

---Each frame: read once; the next question when its turn comes (ready: prompts.ready('binds')).
function M.tick(ready)
    if not M.checked then
        local ok, err = pcall(M.check);
        if not ok then debug.log('ashita binds: %s', tostring(err)); end
    end
    if not M.asking and ready and #M.queue > 0 then M.asking = table.remove(M.queue, 1); end
end

---An answer: 'unbind', 'always' or 'keep'.
function M.answer(which)
    local c = M.asking;
    M.asking = nil;
    if not c then return; end
    if which == 'unbind' or which == 'always' then unbind(c); end
    if which == 'always' or which == 'keep' then
        answers()[M.answerKey(c)] = which;
        pcall(M.save);
    end
end

---Closed unanswered (X, Esc): asked again next load.
function M.leave() M.asking = nil; end

---Another character's settings: read and asked again.
function M.reset() M.checked, M.queue, M.asking = false, {}, nil; end

return M;
