"""Writes addon/xifui/lib/spelldur.lua: how long the status each spell leaves on its target lasts (base
seconds, before resists and gear), by spell id, from the server's own scripts:

  globals/spells/enfeebling_spell.lua  pTable, column 6 (base duration)
  globals/spells/enfeebling_song.lua   pTable, column 5
  actions/spells/**/<spell>.lua        addStatusEffect(..., duration = N)  (Dia, Bio, and the like)

The ids come from enum/magic.lua (xi.magic.spell). The target bar's status timers count down from these.

    python tools/gen_spelldur.py [out.lua] [path to the server's scripts folder]
"""
import os
import re
import sys

out = sys.argv[1] if len(sys.argv) > 1 else 'addon/xifui/lib/spelldur.lua'
root = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server/scripts'


def read(p):
    return open(os.path.join(root, p), encoding='latin1').read()


magic = read('enum/magic.lua')
block = magic[magic.find('xi.magic.spell ='):]
block = block[:block.find('\n}')]
ids = {name: int(v) for name, v in re.findall(r'^\s*([A-Z0-9_]+)\s*=\s*(\d+)', block, re.M)}

dur = {}


def table(src, col):
    for name, cols in re.findall(r'\[xi\.magic\.spell\.([A-Z0-9_]+)\s*\]\s*=\s*\{([^}]*)\}', src):
        parts = [c.strip() for c in cols.split(',')]
        if name in ids and len(parts) >= col and re.fullmatch(r'\d+', parts[col - 1]):
            d = int(parts[col - 1])
            if d > 0:
                dur[ids[name]] = d


table(read('globals/spells/enfeebling_spell.lua'), 6)
table(read('globals/spells/enfeebling_song.lua'), 5)

for folder, _dirs, files in os.walk(os.path.join(root, 'actions/spells')):
    for f in files:
        name = f[:-4].upper() if f.endswith('.lua') else None
        if name not in ids or ids[name] in dur:
            continue
        src = open(os.path.join(folder, f), encoding='latin1').read()
        m = re.search(r'addStatusEffect\([^\n]*duration\s*=\s*(\d+)', src)
        if m and int(m.group(1)) > 0:
            dur[ids[name]] = int(m.group(1))

lines = ['--[[',
         "* xifui - how long the status a spell leaves lasts (base seconds), by spell id. Made by",
         "* tools/gen_spelldur.py from the server's enfeebling tables and spell scripts.",
         '--]]', '', 'return {']
row = []
for k in sorted(dur):
    row.append('[%d]=%d' % (k, dur[k]))
    if len(row) == 10:
        lines.append('    ' + ', '.join(row) + ',')
        row = []
if row:
    lines.append('    ' + ', '.join(row) + ',')
lines.append('};')
open(out, 'w', encoding='utf-8', newline='\n').write('\n'.join(lines) + '\n')
print(len(ids), 'spells,', len(dur), 'with a duration')
