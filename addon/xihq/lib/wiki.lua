--[[
* XIHQ - /wiki and the wiki buttons: an FFXI wiki's page in the system's browser.
*
* lookup(name) opens the chosen wiki's page of that name. Where the wiki has none (the Classic FFXI wiki stops at
* ToAU), BG Wiki's page; else the chosen wiki's own search with go (MediaWiki: the page of that title, else a
* list). Which page exists is asked of the wiki's API (action=query, its redirects followed) by the program XIHQ
* ships (tools\xihq-xivimport.exe --wiki: its own process, so the game never waits); one small request per
* lookup, nothing kept but the answers this session.
--]]

local M = {
    LIMIT  = 8,      -- seconds the page check may take; then the wiki's search
    POLL   = 0.1,
    CACHE  = 100,    -- answers kept in memory
    job = nil,       -- the check running: { proc, url, meta, started }
    pending = nil,   -- the next one (a newer ask replaces it)
    cache = {}, order = {},
};

-- ---------------------------------------------------------------- wikis

M.SITES = {
    { id = 'classic', name = 'Classic FFXI wiki', api = 'https://classicffxi.fandom.com/api.php',
      page = 'https://classicffxi.fandom.com/wiki/{title}', main = 'Classic FFXI community' },
    { id = 'bg', name = 'BG Wiki', api = 'https://www.bg-wiki.com/api.php',
      page = 'https://www.bg-wiki.com/ffxi/{title}', main = 'Main Page' },
    { id = 'ffxiclopedia', name = 'FFXIclopedia', api = 'https://ffxiclopedia.fandom.com/api.php',
      page = 'https://ffxiclopedia.fandom.com/wiki/{title}', main = 'Main Page' },
    { id = 'horizon', name = 'HorizonXI wiki', api = 'https://horizonffxi.wiki/w/api.php',
      page = 'https://horizonffxi.wiki/{title}', main = 'HorizonXI Wiki' },
};

M.FALLBACK = 'bg';   -- the fullest wiki: where a page the chosen one lacks is looked for

---The wiki for this server when none was chosen (lib/serverprofile's rules): retail's, BG Wiki; HorizonXI's,
---its own; the rest (XI: Forever Offline, other private servers), the Classic FFXI wiki.
function M.autoId()
    local ok, name = pcall(function () return require('lib.serverprofile').active().name; end);
    if ok and name == 'retail' then return 'bg'; end
    if ok and name == 'horizon' then return 'horizon'; end
    return 'classic';
end

---Whether the wiki follows the server: never chosen ('auto' or none). A saved 'classic' without `chosen` was the
---old default, so it follows too.
function M.isAuto(s)
    s = s or M.settings or {};
    local id = s.site;
    return id == nil or id == 'auto' or (id == 'classic' and not s.chosen);
end

---The wiki in use (s: the wiki settings): a preset, or the custom one ({ name, page, api (may be nil), main }).
function M.site(s)
    s = s or M.settings or {};
    local id = M.isAuto(s) and M.autoId() or s.site;
    if id == 'custom' then
        local page = tostring(s.custom_url or ''):gsub('^%s+', ''):gsub('%s+$', '');
        local api = tostring(s.custom_api or ''):gsub('^%s+', ''):gsub('%s+$', '');
        if page == '' then return M.SITES[1]; end
        if not page:find('{title}', 1, true) and not page:find('{search}', 1, true) then
            page = page:gsub('/+$', '') .. '/{title}';
        end
        return { id = 'custom', name = 'Custom wiki', page = page, main = 'Main Page',
            api = (api:match('^https://') and api) or nil };
    end
    for _, w in ipairs(M.SITES) do if w.id == id then return w; end end
    return M.SITES[1];
end

---The wiki to try when site has no page of a name, or nil.
function M.fallbackSite(site)
    if not site or site.id == M.FALLBACK then return nil; end
    for _, w in ipairs(M.SITES) do if w.id == M.FALLBACK then return w; end end
    return nil;
end

-- ---------------------------------------------------------------- addresses

---Percent-encodes a value for a URL (keep: characters left as they are).
function M.enc(v, keep)
    return (tostring(v):gsub('[^%w%-%._~' .. (keep or '') .. ']', function (c) return ('%%%02X'):format(c:byte()); end));
end

---A page's address on the wiki.
function M.pageUrl(site, title)
    if not site.page:find('{title}', 1, true) then return M.searchUrl(site, title); end
    local t = M.enc(tostring(title):gsub(' ', '_'), ':/');
    return (site.page:gsub('{title}', function () return t; end));
end

---The wiki's own search for terms, with go: the page of that title, else the results.
function M.searchUrl(site, terms)
    if site.page:find('{search}', 1, true) then
        return (site.page:gsub('{search}', function () return M.enc(terms); end));
    end
    local q = 'Special:Search?search=' .. M.enc(terms) .. '&go=Go';
    return (site.page:gsub('{title}', function () return q; end));
end

---Whether a page exists (action=query; the wiki's redirects followed): M.found reads the answer.
function M.apiExists(site, title)
    return site.api .. '?action=query&titles=' .. M.enc(title) .. '&redirects=1&format=json&formatversion=2';
end

---The title a query answer found (after redirects), or nil when there's no such page.
function M.found(data)
    local q = type(data) == 'table' and data.query;
    local p = type(q) == 'table' and type(q.pages) == 'table' and q.pages[1];
    if type(p) ~= 'table' or p.missing or p.invalid or type(p.title) ~= 'string' then return nil; end
    return p.title;
end

---A name as the game shows it, as a wiki title: typographic quotes plain, spaces single, no "Rank 2-3:" or
---"2-3:" before a mission, no "__" levels (the Journal's sub-entries). kind: 'quest', 'mission', 'keyitem',
---'item', 'action', 'mob' or 'npc'.
function M.title(name, kind)
    local t = tostring(name or '');
    t = t:gsub('\226\128\152', "'"):gsub('\226\128\153', "'"):gsub('\226\128\156', '"'):gsub('\226\128\157', '"');
    t = t:gsub('^_+', ''):gsub('[%c]', ' '):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '');
    if kind == 'mission' then
        t = t:gsub('^[Rr]ank %d+%-%d+%s*[:.%-]?%s*', ''):gsub('^%d+%-%d+%s*[:.%-]%s*', '');
    end
    return t;
end

-- ---------------------------------------------------------------- stand-ins (tests replace them)

M.now = function () return os.clock(); end
M.say = function (m) local chat = require('chat'); print(chat.header('XIHQ'):append(chat.message(m))); end
M.decode = function (text) return require('json').decode(text); end
M.read = function (p)
    local f = io.open(p, 'rb');
    if not f then return nil; end
    local t = f:read('*a');
    f:close();
    return t;
end
M.remove = function (p) os.remove(p); end
M.tempFile = function ()
    local dir = os.getenv('TEMP') or os.getenv('TMP');
    if not dir or dir == '' then dir = AshitaCore:GetInstallPath() .. 'config\\addons\\xihq'; end
    return (dir:gsub('[\\/]+$', '')) .. '\\xihq-wiki.json';
end
M.spawn = function (args)
    local up = require('lib.update');
    if not up.fs.exists(up.program()) then return nil, 'the helper program is missing'; end
    return up.spawn(up.program(), args);
end
M.poll  = function (h) return require('lib.update').poll(h); end
M.kill  = function (h) require('lib.update').kill(h); end
M.close = function (h) require('lib.update').close(h); end
---Opens an address in the system's browser (Wine: its own browser bridge, winebrowser).
---On a thread of its own (lib/offthread): a slow browser start never holds the game. failed() is called later
---if the shell couldn't open it.
M.browser = function (url, failed)
    return require('lib.offthread').shell(url, nil, 1, function (ok)   -- SW_SHOWNORMAL
        if not ok and failed then failed(); end
    end) == true;
end

function M.toBrowser(url)
    local function failed() M.say("Couldn't open the browser."); end
    if not M.browser(url, failed) then failed(); return false; end
    return true;
end

-- ---------------------------------------------------------------- the page check

local check;

local function remember(url, data)
    if M.cache[url] == nil then
        M.order[#M.order + 1] = url;
        while #M.order > M.CACHE do M.cache[table.remove(M.order, 1)] = nil; end
    end
    M.cache[url] = data;
end

---No answer: the chosen wiki's search, which still goes to a page of that title.
local function search(m) return M.toBrowser(M.searchUrl(m.from, m.terms)); end

---An answer for m: the page where there is one, else the fullest wiki's check, else the search.
local function answered(m, data)
    local t = M.found(data);
    if t then
        if m.site ~= m.from then M.say(('Not on the %s: opened %s.'):format(m.from.name, m.site.name)); end
        return M.toBrowser(M.pageUrl(m.site, t));
    end
    if m.also then return check({ title = m.title, site = m.also, from = m.from, terms = m.terms }); end
    return search(m);
end

local function start(m)
    local out = M.tempFile();
    M.remove(out);
    M.remove(out .. '.status');
    local h = M.spawn({ '--status', out .. '.status', '--wiki', m.url, out });
    if not h then return search(m); end
    M.job = { proc = h, meta = m, url = m.url, out = out, started = M.now(), lastPoll = -1 };
end

---Asks whether m.title is on m.site (from memory when asked before this session).
check = function (m)
    m.url = M.apiExists(m.site, m.title);
    if M.cache[m.url] ~= nil then return answered(m, M.cache[m.url]); end
    if M.job then
        M.job.stale = true;   -- a newer ask: the one running opens nothing
        M.pending = m;
        return;
    end
    start(m);
end

local function finish(job, code)
    local text = M.read(job.out);
    M.remove(job.out);
    M.remove(job.out .. '.status');
    if job.stale then return; end
    local ok, data = false, nil;
    if code == 0 and text then ok, data = pcall(M.decode, text); end
    if not ok or type(data) ~= 'table' then return search(job.meta); end
    remember(job.url, data);
    answered(job.meta, data);
end

function M.tick()
    local job = M.job;
    if not job then return; end
    local t = M.now();
    if t - job.lastPoll < M.POLL then return; end
    job.lastPoll = t;
    local code = M.poll(job.proc);
    if code == nil then
        if t - job.started <= M.LIMIT then return; end
        pcall(M.kill, job.proc);
        code = -1;
    end
    pcall(M.close, job.proc);
    M.job = nil;
    finish(job, code);
    if not M.job and M.pending then
        local p = M.pending;
        M.pending = nil;
        check(p);
    end
end

-- ---------------------------------------------------------------- lookups

---s: the wiki settings ({ site, custom_url, custom_api }).
function M.init(s, say, _, save)
    M.settings, M.save = s, save;
    if say then M.say = say; end
end

---Opens the page of name in the browser: the chosen wiki's, else BG Wiki's, else the chosen wiki's search.
---kind: see M.title. Returns true when something is opening.
function M.lookup(name, kind)
    local title = M.title(name, kind);
    if title == '' then return false; end
    local site = M.site();
    -- no API to ask: the wiki's search with go (the page of that title, else the results)
    if not site.api then return M.toBrowser(M.searchUrl(site, title)); end
    check({ title = title, site = site, also = M.fallbackSite(site), from = site, terms = title });
    return true;
end

---/wiki [words]: the page of that name (lookup), or the wiki's main page.
function M.slash(terms)
    terms = tostring(terms or ''):gsub('^%s+', ''):gsub('%s+$', '');
    if terms == '' then
        local site = M.site();
        return M.toBrowser(M.pageUrl(site, site.main));
    end
    local why;
    terms, why = M.expand(terms);
    if not terms then M.say(why); return false; end
    return M.lookup(terms);
end

-- ---------------------------------------------------------------- the game's target tokens

-- /wiki <t> looks up what you're targeting, as the game's own commands read <t>: the tokens arrive as typed (the
-- game expands them only in what it sends), so they're read here from Ashita's memory. A name the game already put
-- in their place is looked up as it is.
M.mm = function () return AshitaCore:GetMemoryManager(); end

local function isPlayer(i) return i >= 0x400 and i < 0x700; end

-- The nearest living monster your party or alliance has claimed (the game's <bt>).
local function battleTarget(mm)
    local party, ent = mm:GetParty(), mm:GetEntity();
    local ours = {};
    for n = 0, 17 do
        local id = (party:GetMemberIsActive(n) or 0) ~= 0 and party:GetMemberServerId(n) or 0;
        if id and id ~= 0 then ours[id] = true; end
    end
    local best, bestD;
    for i = 1, 0x3FF do
        local claim = ent:GetClaimStatus(i) or 0;
        if claim ~= 0 and (ours[claim] or ours[bit.band(claim, 0xFFFFFF)]) then
            if (ent:GetHPPercent(i) or 0) > 0 then
                local d = ent:GetDistance(i) or 0;
                if not bestD or d < bestD then best, bestD = i, d; end
            end
        end
    end
    return best;
end

---A token's target index (lower case, without < >): a number, or nil when there's none now. false: a token
---this doesn't read (left as typed).
function M.tokenIndex(tok)
    local ok, idx = pcall(function ()
        local mm = M.mm();
        local t, party = mm:GetTarget(), mm:GetParty();
        local v = t:GetIsSubTargetActive();
        local sub = v == true or (tonumber(v) or 0) ~= 0;   -- then the main target is in slot 1
        if tok == 't' then return t:GetTargetIndex(sub and 1 or 0); end
        if tok == 'st' or tok == 'stnpc' or tok == 'stpc' or tok == 'stal' or tok == 'stpt' then
            return sub and t:GetTargetIndex(0) or nil;
        end
        if tok == 'me' then return party:GetMemberTargetIndex(0); end
        if tok == 'bt' then return battleTarget(mm); end
        if tok == 'pet' then
            local me = party:GetMemberTargetIndex(0);
            return me and mm:GetEntity():GetPetTargetIndex(me) or nil;
        end
        local p = tok:match('^p([0-5])$');
        local a, n = tok:match('^a([12])([0-5])$');
        local slot = p and tonumber(p) or (a and (tonumber(a) * 6 + tonumber(n))) or nil;
        if slot then
            if (party:GetMemberIsActive(slot) or 0) == 0 then return nil; end
            return party:GetMemberTargetIndex(slot);
        end
        if tok == 'ft' or tok == 'lastst' or tok == 'scan' then return nil; end   -- not in Ashita's memory
        return false;
    end);
    if not ok then return nil; end
    if idx == false then return false; end
    idx = tonumber(idx);
    return (idx and idx > 0) and idx or nil;
end

---Terms with the target tokens put as names: terms, or nil and what to say ("Wiki: no target.", or a player's
---name, which no wiki has a page for).
function M.expand(terms)
    local why;
    local out = terms:gsub('<(%a+%d*)>', function (raw)
        if why then return nil; end
        local idx = M.tokenIndex(raw:lower());
        if idx == false then return nil; end
        if not idx then why = 'Wiki: no target.'; return nil; end
        local ok, name = pcall(function () return M.mm():GetEntity():GetName(idx); end);
        name = ok and name and tostring(name) or '';
        if name == '' then why = 'Wiki: no target.'; return nil; end
        if isPlayer(idx) then why = ('Wiki: %s is a player.'):format(name); return nil; end
        return name;
    end);
    if why then return nil, why; end
    return out;
end

---A right-click menu's entry (widgets.openMenu) that looks name up.
function M.menuItem(name, kind)
    return { 'Wiki', function ()
        local ok, err = pcall(M.lookup, name, kind);
        if not ok then M.say('Wiki: ' .. tostring(err)); end
    end };
end

---Picks a wiki (an id, 'custom' or 'auto'); a chosen one stays whatever the server.
function M.choose(s, id)
    s.site = id;
    s.chosen = id ~= 'auto' or nil;
end

---The wiki in use as said: "BG Wiki", or "Auto: BG Wiki" when it follows the server.
function M.label(s)
    s = s or M.settings or {};
    local name = (not M.isAuto(s) and s.site == 'custom') and 'Custom' or M.site(s).name;
    return M.isAuto(s) and ('Auto: ' .. name) or name;
end

---/xihq wiki [site <id>]
function M.command(args)
    local a, b = (args[3] or ''):lower(), (args[4] or ''):lower();
    local s = M.settings;
    if a == 'site' and b ~= '' then
        local ids = { custom = true, auto = true };
        for _, w in ipairs(M.SITES) do ids[w.id] = true; end
        if not ids[b] then
            local names = { 'auto' };
            for _, w in ipairs(M.SITES) do names[#names + 1] = w.id; end
            M.say('Wikis: ' .. table.concat(names, ', ') .. ', custom.');
            return;
        end
        M.choose(s, b);
        if M.save then M.save(); end
        M.say('Wiki: ' .. M.label(s) .. '.');
    else
        M.say(('Wiki: %s. Usage: /wiki [words], /xihq wiki site <%s>'):format(M.label(s),
            'auto|classic|bg|ffxiclopedia|horizon|custom'));
    end
end

return M;
