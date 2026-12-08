"""Writes addon/xihq/lib/burstspells.lua: the spells whose damage a magic burst raises, by spell id, from the
server's own scripts (actions/spells/**/<spell>.lua):

  xi.spells.damage.useDamageSpell     nukes, Banish, Holy, Bio, Dia (and Cure on undead)  -> true
  xi.spells.absorb.doDrainingSpell    Drain, Aspir                                         -> true
  xi.spells.blue.useMagicalSpell      blue magic's magical, drain and breath spells: only  -> 'blue'
  xi.spells.blue.useDrainSpell        under Burst Affinity or Azure Lore
  xi.spells.blue.useBreathSpell

Enfeebles also check for a burst on the server, but only for accuracy: they are left out. The hotbars drop
enhancing and enfeebling magic by skill, and light healing magic only on an undead target (lib/undead), where
Cure deals damage (modules/ui/skillchain.lua): Dia never lights, Cure only on the undead.
The ids come from enum/magic.lua (xi.magic.spell).

    python tools/gen_burstspells.py [out.lua] [path to the server's scripts folder]
"""
import os
import re
import sys

out = sys.argv[1] if len(sys.argv) > 1 else 'addon/xihq/lib/burstspells.lua'
root = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server/scripts'

magic = open(os.path.join(root, 'enum/magic.lua'), encoding='latin1').read()
block = magic[magic.find('xi.magic.spell ='):]
block = block[:block.find('\n}')]
ids = {name: int(v) for name, v in re.findall(r'^\s*([A-Z0-9_]+)\s*=\s*(\d+)', block, re.M)}

DAMAGE = re.compile(r'xi\.spells\.(damage\.useDamageSpell|absorb\.doDrainingSpell)\b')
BLUE = re.compile(r'xi\.spells\.blue\.(useMagicalSpell|useDrainSpell|useBreathSpell)\b')

burst = {}
for folder, _dirs, files in os.walk(os.path.join(root, 'actions/spells')):
    for f in files:
        name = f[:-4].upper() if f.endswith('.lua') else None
        if name not in ids:
            continue
        src = open(os.path.join(folder, f), encoding='latin1').read()
        if DAMAGE.search(src):
            burst[ids[name]] = 'true'
        elif BLUE.search(src):
            burst[ids[name]] = "'blue'"

lines = ['--[[',
         "* XIHQ - the spells whose damage a magic burst raises, by spell id: true, or 'blue' (only under Burst",
         "* Affinity or Azure Lore). Made by tools/gen_burstspells.py from the server's spell scripts.",
         '--]]', '', 'return {']
row = []
for k in sorted(burst):
    row.append('[%d]=%s' % (k, burst[k]))
    if len(row) == 10:
        lines.append('    ' + ', '.join(row) + ',')
        row = []
if row:
    lines.append('    ' + ', '.join(row) + ',')
lines.append('};')
open(out, 'w', encoding='utf-8', newline='\n').write('\n'.join(lines) + '\n')
print('%d spells -> %s' % (len(burst), out))
