import re, sys
# usage: gen_abilityjobs.py OUT.lua [abilities.sql]   (default: the server's own, next to Ashita)
sql = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server/sql/abilities.sql'
src = open(sql, encoding='utf-8', errors='replace').read()
rows = re.findall(r"INSERT INTO `abilities` VALUES \((\d+),'([^']*)',(\d+),(\d+),", src)
out = {}
for i, name, job, lvl in rows:
    i, job, lvl = int(i), int(job), int(lvl)
    if job == 0: continue
    out[i + 0x200] = (job, lvl)
lines = ["--[[", "* xifui - which job each job ability belongs to: [the game's ability id] = job id (1 WAR .. 22 RUN).", "* Made by tools/gen_abilityjobs.py from the server's sql/abilities.sql (its abilityId + 0x200).", "--]]", "", "return {"]
row = []
for k in sorted(out):
    row.append("[%d]=%d" % (k, out[k][0]))
    if len(row) == 10:
        lines.append("    " + ", ".join(row) + ","); row = []
if row: lines.append("    " + ", ".join(row) + ",")
lines.append("};")
open(sys.argv[1], 'w', encoding='utf-8', newline='\n').write("\n".join(lines) + "\n")
print(len(out))
