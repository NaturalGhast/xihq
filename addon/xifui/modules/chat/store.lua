--[[
* xifui - the chat history and the tabs that look at it.
* Pure Lua: no Ashita calls, so tests can load it.
--]]

local channels = require('modules.chat.channels');

local M = {};
M.__index = M;

---Creates a store.
---@param cap number|nil How many lines to keep.
function M.new(cap)
    return setmetatable({ lines = {}, cap = cap or 3000, nextId = 1, tabs = {} }, M);
end

---Adds a parsed line.
---@param line table { time, mode, segs, plain } (channel, self and sender are filled in here)
---@return table line
function M:add(line)
    if not line.channel then
        line.channel, line.self = channels.classify(line.mode or 0);
    end
    line.sender = line.sender or channels.sender(line.channel, line.plain);
    line.id = self.nextId;
    self.nextId = self.nextId + 1;
    self.lines[#self.lines + 1] = line;

    for _, tab in ipairs(self.tabs) do
        if tab.filter[line.channel] then
            tab.view[#tab.view + 1] = line;
            tab.rows = nil;          -- row counts change
            if not tab.active then
                tab.unread = (tab.unread or 0) + 1;
                if line.channel == 'tell' and not line.self then tab.unreadTell = true; end
            end
        end
    end

    -- Trim in chunks so it isn't a table shift on every line.
    if #self.lines > self.cap + 200 then
        local keep = {};
        for k = #self.lines - self.cap + 1, #self.lines do keep[#keep + 1] = self.lines[k]; end
        self.lines = keep;
        for _, tab in ipairs(self.tabs) do self:rebuild(tab); end
    end
    return line;
end

---Adds a tab. def = { name, channels = { 'say', ... } }
function M:addTab(def)
    local tab = { name = def.name, filter = {}, view = {}, unread = 0 };
    for _, ch in ipairs(def.channels or {}) do tab.filter[ch] = true; end
    self.tabs[#self.tabs + 1] = tab;
    self:rebuild(tab);
    return tab;
end

---Removes the tab at index k.
function M:removeTab(k)
    table.remove(self.tabs, k);
end

---Refills a tab's view after its filter changed.
function M:rebuild(tab)
    tab.view = {};
    for _, line in ipairs(self.lines) do
        if tab.filter[line.channel] then tab.view[#tab.view + 1] = line; end
    end
    tab.rows = nil;
end

---Marks a tab as the one being looked at (and clears its unread count).
function M:setActive(tab)
    for _, t in ipairs(self.tabs) do t.active = (t == tab); end
    if tab then tab.unread = 0; tab.unreadTell = false; end
end

---Tab definitions for saving.
function M:tabDefs()
    local out = {};
    for _, tab in ipairs(self.tabs) do
        local chs = {};
        for _, ch in ipairs(channels.order) do
            if tab.filter[ch] then chs[#chs + 1] = ch; end
        end
        out[#out + 1] = { name = tab.name, channels = chs };
    end
    return out;
end

---Lines worth keeping across a reload (newest last), as plain tables.
function M:snapshot(count)
    local out = {};
    for k = math.max(1, #self.lines - count + 1), #self.lines do
        local l = self.lines[k];
        local segs = {};
        for _, s in ipairs(l.segs) do segs[#segs + 1] = { t = s.t, c1 = s.c1, c2 = s.c2 }; end
        out[#out + 1] = { time = l.time, mode = l.mode, segs = segs, plain = l.plain };
    end
    return out;
end

return M;
