import re, sys
# usage: gen_abilityinfo.py OUT.lua [abilities.sql]   (default: the server's own, next to Ashita)
# Each job ability's level and recast, for its tooltip: [the game's ability id] = { level, recast seconds }.
sql = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server/sql/abilities.sql'
src = open(sql, encoding='utf-8', errors='replace').read()
# abilityId, name, job, level, validTarget, recastTime
# only the rows in use (a line that starts with INSERT; "-- INSERT ..." are put aside)
rows = re.findall(r"(?m)^INSERT INTO `abilities` VALUES \((\d+),'([^']*)',(\d+),(\d+),(\d+),(\d+),", src)
out = {}
for i, name, job, lvl, _target, recast in rows:
    i, job, lvl, recast = int(i), int(job), int(lvl), int(recast)
    if not 1 <= job <= 22: continue
    out[i + 0x200] = (max(1, lvl), recast)
lines = ["--[[",
         "* XIHQ - each job ability's level and recast: [the game's ability id] = { level, recast in seconds }.",
         "* Made by tools/gen_abilityinfo.py from the server's sql/abilities.sql (its abilityId + 0x200; level 0 there",
         "* is 1 here). The recast is before merits, gear and job points.",
         "--]]", "", "return {"]
row = []
for k in sorted(out):
    row.append("[%d]={%d,%d}" % (k, out[k][0], out[k][1]))
    if len(row) == 8:
        lines.append("    " + ", ".join(row) + ","); row = []
if row: lines.append("    " + ", ".join(row) + ",")
lines.append("};")
open(sys.argv[1], 'w', encoding='utf-8', newline='\n').write("\n".join(lines) + "\n")
print(len(out))
