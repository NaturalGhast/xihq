# usage: gen_homepoints.py OUT.lua [homepoint.lua] [zone.codegen.lua]   (default: the server's own, next to Ashita)
#
# Where each Home Point is, as the server has them: LandSandBoat's scripts/globals/homepoint.lua (its index,
# where it sends you, and its "Zone #n" comment), joined to the zone ids of scripts/enum/zone.codegen.lua.
# The server keeps positions as x, height, z; XIHQ (Ashita) as x, y across and z height, so its x, y are the
# server's x, z.
import re
import sys

out = sys.argv[1]
hp_file = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server/scripts/globals/homepoint.lua'
zone_enum = sys.argv[3] if len(sys.argv) > 3 else 'D:/XIForeverOffline/server/scripts/enum/zone.codegen.lua'

zones = {}
for m in re.finditer(r'^\s*([A-Z0-9_]+)\s*=\s*(\d+),', open(zone_enum, encoding='utf-8').read(), re.M):
    zones[m.group(1)] = int(m.group(2))

NUM = r'(-?[\d.]+)'
row = re.compile(r'^\s*\[\s*(\d+)\]\s*=\s*\{.*?dest\s*=\s*\{\s*' + NUM + r'\s*,\s*' + NUM + r'\s*,\s*' + NUM +
                 r'\s*,\s*' + NUM + r'\s*,\s*xi\.zone\.([A-Z0-9_]+)\s*\}.*?--\s*(.*?)#(\d+)', re.M)
lines = []
for m in row.finditer(open(hp_file, encoding='utf-8').read()):
    idx, x, h, z, _, zname, label, n = m.groups()
    if zname not in zones:
        sys.exit('unknown zone ' + zname)
    lines.append('    [%d] = { zone = %d, n = %d, x = %s, y = %s },  -- %s#%s' % (
        int(idx), zones[zname], int(n), x, z, label.strip() + ' ', n))
if len(lines) < 100:
    sys.exit('only %d home points read' % len(lines))

with open(out, 'w', encoding='utf-8', newline='\n') as f:
    f.write('''--[[
* XIHQ - where each Home Point is: its zone, its number there ("Home Point #n") and its x, y (Ashita's, across).
* Made by tools/gen_homepoints.py from the server's scripts/globals/homepoint.lua (LandSandBoat).
--]]

local M = {};

-- [home point index] = { zone, n, x, y }
M.LIST = {
''')
    f.write('\n'.join(lines))
    f.write('''
};

---A zone's Home Point #n, or nil.
function M.find(zone, n)
    for _, h in pairs(M.LIST) do
        if h.zone == zone and h.n == n then return h; end
    end
    return nil;
end

return M;
''')
print(len(lines), 'home points')
