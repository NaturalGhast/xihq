--[[
* XIHQ - the Help Guide's pictures: the README's hosted pictures, fetched when one scrolls into view and kept
* in Ashita\config\addons\xihq\helppics\ (never in the add-on folder), named by a hash of the address.
*
* One download at a time, by the program XIHQ ships (tools\xihq-xivimport.exe --get, its own process, as the
* updater's are: the game never waits); one picture made into a texture a frame. A picture that can't be had
* (offline, a failed download, a format Direct3D 8 can't read, such as GIF) stays a link for this session.
* Setting help_pictures = false: no downloads, links only.
--]]

local M = {
    LIMIT   = 120,   -- seconds a download may take
    POLL    = 0.1,
    MAX_TEX = 6,     -- textures kept (each at most TEX_W wide)
    TEX_W   = 1024,
    MAX_SIDE = 2048,
    pics = {},       -- url -> { st = 'queued'|'loading'|'ready'|'failed', w, h, tex, used }
    queue = {},      -- urls waiting, oldest first
    job = nil,       -- the download running: { url, proc, started, lastPoll, out }
    version = 0,     -- goes up when a picture becomes ready or fails (the guide lays its page out again)
    tick_n = 0,
};

-- ---------------------------------------------------------------- stand-ins (replaced by the tests)

M.root = function () return AshitaCore:GetInstallPath(); end
M.now = function () return os.clock(); end
M.exists = function (p) local f = io.open(p, 'rb'); if f then f:close(); return true; end return false; end
M.readHead = function (p, n)
    local f = io.open(p, 'rb');
    if not f then return nil; end
    local t = f:read(n);
    f:close();
    return t;
end
M.read = function (p) return M.readHead(p, '*a'); end
M.remove = function (p) os.remove(p); end
M.mkdir = function (p) pcall(function () require('lib.update').fs.mkdirs(p); end); end
M.program = function () return require('lib.update').program(); end
M.spawn = function (args)
    local up = require('lib.update');
    if not up.fs.exists(up.program()) then return nil, 'no program'; end
    return up.spawn(up.program(), args);
end
M.poll  = function (h) return require('lib.update').poll(h); end
M.kill  = function (h) require('lib.update').kill(h); end
M.close = function (h) require('lib.update').close(h); end
---A texture { image, ptr } from a picture's bytes, scaled to tw x th, or nil.
M.texture = function (data, tw, th)
    local gfx = require('modules.ui.gfx');
    return gfx.fromMemory(data, #data, 0, gfx.FILTER_SMOOTH, tw, th);
end
M.release = function (tex) pcall(function () require('modules.ui.gfx').retire({ tex }); end); end
---Whether pictures are on (XIHQ's setting help_pictures; on by default).
M.enabled = function ()
    local ui = package.loaded['modules.ui.init'];
    local S = type(ui) == 'table' and ui.S or nil;
    return not (type(S) == 'table' and rawget(S, 'help_pictures') == false);
end

-- ---------------------------------------------------------------- places

function M.dir() return M.root() .. 'config\\addons\\xihq\\helppics\\'; end

---A file name for an address: two 32-bit string hashes (djb2 and one by 131), in hex. Exact in doubles.
function M.key(url)
    local a, b = 5381, 0;
    for i = 1, #url do
        local c = url:byte(i);
        a = (a * 33 + c) % 4294967296;
        b = (b * 131 + c) % 4294967296;
    end
    return ('%08x%08x.img'):format(a, b);
end

function M.file(url) return M.dir() .. M.key(url); end

-- ---------------------------------------------------------------- picture sizes

local function be16(s, i) return s:byte(i) * 256 + s:byte(i + 1); end
local function be32(s, i) return ((s:byte(i) * 256 + s:byte(i + 1)) * 256 + s:byte(i + 2)) * 256 + s:byte(i + 3); end

---A picture's kind and size from its first bytes: 'png'|'jpeg'|'gif', w, h (nil when it isn't one).
function M.info(data)
    if type(data) ~= 'string' or #data < 24 then return nil; end
    if data:sub(1, 8) == '\137PNG\r\n\26\n' and data:sub(13, 16) == 'IHDR' then
        return 'png', be32(data, 17), be32(data, 21);
    end
    if data:sub(1, 4) == 'GIF8' then
        return 'gif', data:byte(7) + data:byte(8) * 256, data:byte(9) + data:byte(10) * 256;
    end
    if data:byte(1) == 0xFF and data:byte(2) == 0xD8 then
        local i = 3;
        while i + 8 <= #data do
            if data:byte(i) ~= 0xFF then return nil; end
            local m = data:byte(i + 1);
            if m == 0xFF then
                i = i + 1;
            elseif m == 0xD8 or m == 0x01 or (m >= 0xD0 and m <= 0xD7) then
                i = i + 2;
            elseif (m >= 0xC0 and m <= 0xCF) and m ~= 0xC4 and m ~= 0xC8 and m ~= 0xCC then
                return 'jpeg', be16(data, i + 7), be16(data, i + 5);
            else
                i = i + 2 + be16(data, i + 2);
            end
        end
    end
    return nil;
end

local function pow2(n)
    local p = 1;
    while p < n do p = p * 2; end
    return p;
end

---The texture's size for a picture of w x h: TEX_W wide at most, a power of two each way (nearest for the
---height, so a 16:9 screenshot is 1024 x 512).
function M.texSize(w, h)
    local tw = math.min(M.TEX_W, pow2(w));
    local want = tw * h / w;
    local lo = pow2(math.max(1, math.floor(want)));
    if lo > want then lo = lo / 2; end
    local th = (want - lo < lo * 2 - want) and lo or lo * 2;
    return tw, math.max(16, math.min(M.MAX_SIDE, th));
end

-- ---------------------------------------------------------------- asking

local function entry(url)
    local e = M.pics[url];
    if not e then
        e = {};
        M.pics[url] = e;
        -- already here: its size from the file, so the page is laid out right before it's drawn
        local head = M.exists(M.file(url)) and M.readHead(M.file(url), 262144) or nil;
        local kind, w, h = M.info(head);
        if kind == 'gif' then e.st = 'failed';
        elseif kind then e.w, e.h = w, h; end
    end
    return e;
end

---What is known of a picture: nil when pictures are off, else { st, w, h, tex }.
function M.get(url)
    if not M.enabled() or type(url) ~= 'string' or not url:match('^https://') then return nil; end
    return entry(url);
end

---The picture is in view: fetch it (or read it from the cache) when its turn comes.
function M.want(url)
    local e = M.get(url);
    if not e then return; end
    e.used = M.tick_n;
    if e.st == nil then
        e.st = 'queued';
        M.queue[#M.queue + 1] = url;
    end
end

local function bump() M.version = M.version + 1; end

local function fail(url)
    local e = M.pics[url];
    if e then e.st, e.tex = 'failed', nil; end
    bump();
end

-- keeps at most MAX_TEX textures, letting go of those used longest ago
local function trim()
    local held = {};
    for url, e in pairs(M.pics) do if e.tex then held[#held + 1] = { url = url, used = e.used or 0 }; end end
    if #held <= M.MAX_TEX then return; end
    table.sort(held, function (a, b) return a.used < b.used; end);
    for i = 1, #held - M.MAX_TEX do
        local e = M.pics[held[i].url];
        M.release(e.tex);
        e.tex, e.st = nil, nil;   -- made again from the file when it's next in view
    end
end

-- the picture's file made into a texture
local function make(url)
    local e = M.pics[url];
    local data = M.read(M.file(url));
    local kind, w, h = M.info(data);
    if not kind or kind == 'gif' or w < 1 or h < 1 then
        if not kind then M.remove(M.file(url)); end   -- not a picture (an error page): fetched anew next time
        return fail(url);
    end
    local tw, th = M.texSize(w, h);
    local ok, tex = pcall(M.texture, data, tw, th);
    if not ok or not tex then return fail(url); end
    e.st, e.w, e.h, e.tex = 'ready', w, h, tex;
    bump();
    trim();
end

local function start(url)
    M.mkdir(M.dir());
    local out = M.file(url);   -- the program writes <out>.part and renames it once it's whole
    M.remove(out);
    M.remove(out .. '.status');
    local h = M.spawn({ '--status', out .. '.status', '--get', url, out });
    if not h then return fail(url); end
    M.pics[url].st = 'loading';
    M.job = { url = url, proc = h, started = M.now(), lastPoll = -1, out = out };
end

local function finish(job, code)
    pcall(M.close, job.proc);
    M.job = nil;
    M.remove(job.out .. '.status');
    if code ~= 0 or not M.exists(job.out) then
        M.remove(job.out);
        return fail(job.url);
    end
    make(job.url);
end

---Once a frame while the guide is open: the download followed, the next picture begun.
function M.tick()
    M.tick_n = M.tick_n + 1;
    local job = M.job;
    if job then
        local t = M.now();
        if t - job.lastPoll < M.POLL then return; end
        job.lastPoll = t;
        local code = M.poll(job.proc);
        if code == nil then
            if t - job.started <= M.LIMIT then return; end
            pcall(M.kill, job.proc);
            code = -1;
        end
        return finish(job, code);
    end
    while #M.queue > 0 do
        local url = table.remove(M.queue, 1);
        local e = M.pics[url];
        if e and e.st == 'queued' then
            if not M.enabled() then e.st = nil; return; end
            if M.exists(M.file(url)) then make(url); else start(url); end
            return;
        end
    end
end

---Forgets the textures (pictures turned off, or the add-on unloading); the files stay.
function M.reset()
    for _, e in pairs(M.pics) do if e.tex then M.release(e.tex); end end
    if M.job then pcall(M.kill, M.job.proc); pcall(M.close, M.job.proc); M.remove(M.job.out); end
    M.pics, M.queue, M.job = {}, {}, nil;
    bump();
end

return M;
