import re, sys
# usage: gen_abilityjobs.py OUT.lua [abilities.sql]   (default: the server's own, next to Ashita)
sql = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server/sql/abilities.sql'
src = open(sql, encoding='utf-8', errors='replace').read()
# only the rows in use: a line that starts with INSERT ("-- INSERT ..." are rows the server has put aside,
# placeholders with job 22 among them)
rows = re.findall(r"(?m)^INSERT INTO `abilities` VALUES \((\d+),'([^']*)',(\d+),(\d+),", src)
# The server's slips: Ready moves it gives BRD (10); their timer is Ready's (recastId 102), a beastmaster's.
FIX = { 'acid_mist': 9, 'tp_drainkiss': 9 }
out = {}
for i, name, job, lvl in rows:
    i, job, lvl = int(i), int(job), int(lvl)
    job = FIX.get(name, job)
    if not 0 <= job <= 22: continue   # 0: no job's (a pet's own, as the wyverns' breaths)
    out[i + 0x200] = (job, lvl)
lines = ["--[[", "* XIHQ - which job each job ability belongs to: [the game's ability id] = job id (1 WAR .. 22 RUN; 0 none:", "* a pet's own move, as the wyverns' breaths).", "* Made by tools/gen_abilityjobs.py from the server's sql/abilities.sql (its abilityId + 0x200).", "--]]", "", "return {"]
row = []
for k in sorted(out):
    row.append("[%d]=%d" % (k, out[k][0]))
    if len(row) == 10:
        lines.append("    " + ", ".join(row) + ","); row = []
if row: lines.append("    " + ", ".join(row) + ",")
lines.append("};")
open(sys.argv[1], 'w', encoding='utf-8', newline='\n').write("\n".join(lines) + "\n")
print(len(out))
