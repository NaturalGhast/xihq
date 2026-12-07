"""Writes addon/xifui/lib/mobskills.lua: how long each monster move takes to ready, from the server's own
sql/mob_skills.sql (mob_prepare_time, in ms). The id is the one the game's action packet carries (0x028,
category 7). Most moves ready in 1.5 s; only the others are listed.

    python tools/gen_mobskills.py [out.lua] [path to mob_skills.sql]
"""
import re
import sys

out = sys.argv[1] if len(sys.argv) > 1 else 'addon/xifui/lib/mobskills.lua'
sql = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server/sql/mob_skills.sql'
DEFAULT = 1500

src = open(sql, encoding='latin1').read()
rows = re.findall(r"INSERT INTO `mob_skills` VALUES \((\d+),(\d+),'([^']*)',[^,]*,[^,]*,[^,]*,(\d+),(\d+),", src)
ready = {}
for sid, _anim, _name, _animtime, prep in rows:
    if int(prep) != DEFAULT:
        ready[int(sid)] = int(prep)

lines = ['--[[',
         "* xifui - how long monster moves take to ready (ms), by the id the game's action packet carries. Made by",
         "* tools/gen_mobskills.py from the server's sql/mob_skills.sql (mob_prepare_time); moves not listed: 1500.",
         '--]]', '', 'return { default = %d, ready = {' % DEFAULT]
row = []
for k in sorted(ready):
    row.append('[%d]=%d' % (k, ready[k]))
    if len(row) == 10:
        lines.append('    ' + ', '.join(row) + ',')
        row = []
if row:
    lines.append('    ' + ', '.join(row) + ',')
lines.append('} };')
open(out, 'w', encoding='utf-8', newline='\n').write('\n'.join(lines) + '\n')
print(len(rows), 'moves,', len(ready), 'listed')
