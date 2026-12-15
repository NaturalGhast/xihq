--[[
* XIHQ - Records of Eminence as the client's files have them: each objective's name, text, goal and rewards,
* and the categories the game's menu lists them in.
*
* Two files (English; ROM/307/16 and 24), each a run of 5120-byte slots, every byte rotated (the rotation is
* found from the first slot: its id word is 0xE000 in the objectives file, 0xF200 in the categories file):
*
*   Objectives (55672): slot n is objective n. From the slot's start, u32s: id | 0xE000, a version, a flag
*     (1: it repeats), the goal, Sparks, EXP, (unknown), Unity accolades. At 0x20 a d_msg-style entry: its
*     field count, then (offset, type) pairs from there; type 0 a string 28 bytes on. Field 1 the name,
*     field 5 the text.
*   Categories (55673): slot n is node 0xF200 + n. u32 node id, u32 child count, then 20-byte children:
*     u32 a node (0xF2xx) or an objective (0xE000 | id), u32 0x01000000 | the objective that must be complete
*     first (0: none). At 0x238 the node's entry: field 1 its name. Node 0xF200 is the top.
*
* Slots are read one at a time as they're wanted (the objectives file is 20 MB: never read whole).
--]]

local M = {};

M.FILE_OBJECTIVES, M.FILE_CATEGORIES = 55672, 55673;
M.SLOT = 5120;
M.ROOT = 0xF200;
M.ENTRY_OBJ, M.ENTRY_CAT = 0x20, 0x238;

-- Seams (tests): a file's path, and bytes from it.
M.path = function (fid)
    local ok, p = pcall(function () return AshitaCore:GetResourceManager():GetFilePath(fid); end);
    return ok and type(p) == 'string' and p ~= '' and p or nil;
end
M.readAt = function (fid, off, n)
    local p = M.path(fid);
    if not p then return nil; end
    local f = io.open(p, 'rb');
    if not f then return nil; end
    local ok = f:seek('set', off);
    local s = ok and f:read(n) or nil;
    f:close();
    return s;
end
M.toUtf8 = function (s)
    local ok, ev = pcall(require, 'lib.eventdata');
    if ok and ev.toUtf8 then local ok2, u = pcall(ev.toUtf8, s); if ok2 and u then s = u; end end
    local okE, enc = pcall(require, 'lib.encoding');
    if okE and enc.display then local ok3, d = pcall(enc.display, s); if ok3 and d then s = d; end end
    return s;
end

-- ---------------------------------------------------------------- the rotation

local maps = {};   -- n -> { [char] = char }, bytes rotated left n bits
local function map(n)
    local m = maps[n];
    if m then return m; end
    m = {};
    for b = 0, 255 do
        m[string.char(b)] = string.char(bit.band(bit.bor(bit.lshift(b, n), bit.rshift(b, 8 - n)), 0xFF));
    end
    maps[n] = m;
    return m;
end
M.map = map;

local rot = {};   -- file id -> rotation, or false (not this kind of file)
---The rotation that makes the file's first id word what it should be (hi: 0xE0 or 0xF2).
local function rotation(fid, hi)
    if rot[fid] ~= nil then return rot[fid] or nil; end
    local s = M.readAt(fid, 0, 4);
    rot[fid] = false;
    if s and #s == 4 then
        for n = 0, 7 do
            local b = s:sub(2, 2):gsub('.', map(n)):byte();
            if b == hi and s:sub(3, 4):gsub('.', map(n)) == '\0\0' then rot[fid] = n; break; end
        end
    end
    return rot[fid] or nil;
end

local function slot(fid, hi, k)
    local n = rotation(fid, hi);
    if not n or k < 0 then return nil; end
    local s = M.readAt(fid, k * M.SLOT, M.SLOT);
    if not s or #s < M.SLOT then return nil; end
    return (s:gsub('.', map(n)));
end

local function u32(s, o)   -- o from 0
    local b1, b2, b3, b4 = s:byte(o + 1, o + 4);
    if not b4 then return nil; end
    return b1 + b2 * 0x100 + b3 * 0x10000 + b4 * 0x1000000;
end
M.u32 = u32;

-- A d_msg-style entry at fa (from 0): its fields, strings as UTF-8.
local function fields(s, fa)
    local nf = u32(s, fa);
    if not nf or nf > 16 then return nil; end
    local out = {};
    for f = 1, nf do
        local off, typ = u32(s, fa + 4 + 8 * (f - 1)), u32(s, fa + 8 + 8 * (f - 1));
        if not off then return nil; end
        if typ == 0 then
            local at = fa + off + 28;
            local stop = s:find('\0', at + 1, true);
            local t = s:sub(at + 1, (stop or #s + 1) - 1);
            if t == '.' then t = ''; end   -- (a field the game leaves empty)
            out[f] = M.toUtf8(t);
        else
            out[f] = u32(s, fa + off);
        end
    end
    return out;
end
M.fields = fields;

-- ---------------------------------------------------------------- objectives

local objs = {};   -- id -> objective, or false
M.MAX_ID = 4095;

---An objective: { id, name, text, goal, sparks, exp, accolades, repeats }, or nil (none, or no file).
function M.objective(id)
    id = tonumber(id);
    if not id or id < 1 or id > M.MAX_ID then return nil; end
    local o = objs[id];
    if o ~= nil then return o or nil; end
    objs[id] = false;
    local s = slot(M.FILE_OBJECTIVES, 0xE0, id);
    if not s or u32(s, 0) % 4096 ~= id then return nil; end
    local f = fields(s, M.ENTRY_OBJ) or {};
    local name = type(f[1]) == 'string' and f[1] or '';
    if name == '' then return nil; end
    o = { id = id, name = name, text = type(f[5]) == 'string' and f[5] or '',
          repeats = u32(s, 0x08) == 1, goal = u32(s, 0x0C) or 0, sparks = u32(s, 0x10) or 0,
          exp = u32(s, 0x14) or 0, accolades = u32(s, 0x1C) or 0 };
    objs[id] = o;
    return o;
end

---An objective's name (nil without the file).
function M.name(id) local o = M.objective(id); return o and o.name or nil; end

-- ---------------------------------------------------------------- categories

local nodes = {};   -- node id -> { id, name, kids = { { node | obj, req } } }, or false

local function node(nid)
    local n = nodes[nid];
    if n ~= nil then return n or nil; end
    nodes[nid] = false;
    local s = slot(M.FILE_CATEGORIES, 0xF2, nid - M.ROOT);
    if not s or u32(s, 0) ~= nid then return nil; end
    local cnt = u32(s, 4) or 0;
    if cnt > 200 then return nil; end
    local kids = {};
    for i = 0, cnt - 1 do
        local ref, req = u32(s, 8 + 20 * i), u32(s, 12 + 20 * i);
        if not ref then break; end
        local k = { req = (req and req ~= 0) and req % 4096 or nil };
        local hi = math.floor(ref / 4096);
        if hi == 0xF then k.node = ref; elseif hi == 0xE then k.obj = ref % 4096; end
        if k.node or k.obj then kids[#kids + 1] = k; end
    end
    local f = fields(s, M.ENTRY_CAT) or {};
    n = { id = nid, name = type(f[1]) == 'string' and f[1] or '', kids = kids };
    nodes[nid] = n;
    return n;
end
M.node = node;

local tree;
---The categories, as the game's menu lists them: { { name, subs = { { name, objectives = { { id, req } } } } } }.
---A top category with objectives of its own has them as a sub of its own name. Nil without the file.
function M.categories()
    if tree ~= nil then return tree or nil; end
    tree = false;
    local root = node(M.ROOT);
    if not root then return nil; end
    local out = {};
    local function collect(n, list, depth)   -- objectives under n, deeper nodes flattened in
        for _, k in ipairs(n.kids) do
            if k.obj then list[#list + 1] = { id = k.obj, req = k.req };
            elseif k.node and depth < 4 then
                local c = node(k.node);
                if c then collect(c, list, depth + 1); end
            end
        end
    end
    for _, k in ipairs(root.kids) do
        local top = k.node and node(k.node);
        if top and top.name ~= '' then
            local cat = { id = top.id, name = top.name, req = k.req, subs = {} };
            local own = {};
            for _, kk in ipairs(top.kids) do
                if kk.obj then own[#own + 1] = { id = kk.obj, req = kk.req };
                elseif kk.node then
                    local sub = node(kk.node);
                    if sub and sub.name ~= '' then
                        local list = {};
                        collect(sub, list, 1);
                        cat.subs[#cat.subs + 1] = { id = sub.id, name = sub.name, req = kk.req, objectives = list };
                    end
                end
            end
            if #own > 0 then table.insert(cat.subs, 1, { id = top.id, name = top.name, objectives = own }); end
            out[#out + 1] = cat;
        end
    end
    tree = out;
    return out;
end

---Forgets what was read (tests; a client update).
function M.forget() objs, nodes, tree, rot = {}, {}, nil, {}; end

return M;
