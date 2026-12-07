"""Writes addon/xifui/lib/wsprops.lua: each weapon skill's skillchain properties, from the server's
data/weapon_skills.yaml.

    gen_wsprops.py OUT.lua [weapon_skills.yaml]
"""
import re
import sys

src = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server/data/weapon_skills.yaml'
text = open(src, encoding='utf-8').read()
out = {}
for block in re.split(r'\n  (?=[a-z0-9_]+:\n)', text):
    m = re.search(r'^\s*id:\s*(\d+)', block, re.M)
    sc = re.search(r'^\s*skillchain:\s*\[([^\]]*)\]', block, re.M)
    if not m or not sc:
        continue
    props = [p.strip().capitalize() for p in sc.group(1).split(',') if p.strip()]
    if props:
        out[int(m.group(1))] = props
lines = ['--[[',
         "* xifui - each weapon skill's skillchain properties: [the game's ability id] = { 'Scission', ... }.",
         "* Made by tools/gen_wsprops.py from the server's data/weapon_skills.yaml.",
         '--]]', '', 'return {']
for k in sorted(out):
    lines.append('    [%d] = { %s },' % (k, ', '.join("'%s'" % p for p in out[k])))
lines.append('};')
open(sys.argv[1], 'w', encoding='utf-8', newline='\n').write('\n'.join(lines) + '\n')
print(len(out))
