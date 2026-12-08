import os, re, sys
# usage: gen_zonelines.py OUT.lua [server data dir]   (default: the server's own, next to Ashita)
#
# Where each zone line leads, from the server's data/zones/<zone>/zone.yaml ("zonelines:", each keyed by the
# four-character id the client sends in 0x05E when it walks into one), with zone ids from data/enums/zone.yaml.
# XIHQ shows the zone's name over the loading screen from the zone-out, before the new zone says where it is.
data = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server/data'

ids = {}
for line in open(os.path.join(data, 'enums', 'zone.yaml'), encoding='utf-8'):
    m = re.match(r'^\s+([a-z0-9_]+):\s+(\d+)\s*$', line)
    if m:
        ids[m.group(1)] = int(m.group(2))

lines, missing = {}, []
zdir = os.path.join(data, 'zones')
for name in sorted(os.listdir(zdir)):
    path = os.path.join(zdir, name, 'zone.yaml')
    if not os.path.isfile(path):
        continue
    if name not in ids:   # (folders the enum doesn't name: gm_home, residential_area_199...)
        continue
    inside, cur = False, None
    for raw in open(path, encoding='utf-8'):
        line = raw.rstrip('\n')
        if re.match(r'^zonelines:\s*$', line):
            inside = True
            continue
        if inside and re.match(r'^[^\s#]', line):
            inside = False
        if not inside:
            continue
        m = re.match(r'^  ([A-Za-z0-9]{4}):\s*$', line)
        if m:
            cur = m.group(1)
            continue
        m = re.match(r'^    to:\s+([a-z0-9_]+)\s*$', line)
        if m and cur:
            to = m.group(1)
            if to not in ids:
                missing.append('destination ' + to)
            else:
                lines.setdefault(ids[name], {})[cur] = ids[to]
            cur = None
if missing:
    sys.exit('not in the server\'s zone enum: ' + ', '.join(sorted(set(missing))))

out = ["--[[",
       "* XIHQ - where each zone line leads: [zone id][line id] = the zone it goes to. The line id is the four",
       "* characters the client sends in 0x05E. Made by tools/gen_zonelines.py from the server's data/zones.",
       "--]]", "", "local M = {};", "", "M.TO = {"]
n = 0
for z in sorted(lines):
    parts = ', '.join('%s = %d' % (k, v) if re.match(r'^[A-Za-z_]', k) else '["%s"] = %d' % (k, v)
                      for k, v in sorted(lines[z].items()))
    out.append('    [%d] = { %s },' % (z, parts))
    n += len(lines[z])
out += ["};", "",
        "---The zone a zone line leads to (nil: not known).",
        "function M.to(zone, line)",
        "    local t = M.TO[tonumber(zone) or -1];",
        "    return t and t[line] or nil;",
        "end", "", "return M;"]
open(sys.argv[1], 'w', encoding='utf-8', newline='\n').write('\n'.join(out) + '\n')
print(n, 'zone lines in', len(lines), 'zones')
