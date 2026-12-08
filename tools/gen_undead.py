"""Writes addon/xihq/lib/undead.lua: which monsters are undead, by server id, from the server's own data:

  data/ecosystems.yaml                 ecosystems > families > species: the undead ecosystem's species
  data/zones/<zone>/mobs.yaml          templates (species:) and spawns (<id>: template; <id>: null removes one)
  modules/<root>/zones/<zone>/mobs.yaml   patched over it, as tools/gen_moblevels.py does

The server's Cure I-VI cast on an undead target deals damage through its nuke path, magic burst included
(actions/spells/white/cure*.lua: target:isUndead()), so the hotbars light Cure for a burst only on these.

    python tools/gen_undead.py [out.lua] [path to the server]

For another LandSandBoat server, write its list for its XIHQ profile (lib/serverprofile reads it there):

    python tools/gen_undead.py Ashita/config/addons/xihq/servers/data/<profile>/undead.lua <its server folder>
"""
import glob
import os
import re
import sys

out = sys.argv[1] if len(sys.argv) > 1 else 'addon/xihq/lib/undead.lua'
server = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server'


def undead_species():
    species, eco, in_species = set(), None, False
    for line in open(os.path.join(server, 'data', 'ecosystems.yaml'), encoding='utf-8', errors='ignore'):
        line = line.split('#', 1)[0].rstrip()
        if not line.strip():
            continue
        indent = len(line) - len(line.lstrip(' '))
        key = line.strip().rstrip(':') if line.strip().endswith(':') else None
        if indent == 2 and key:
            eco = key
        elif indent == 8:
            in_species = key == 'species'
        elif indent < 8:
            in_species = False
        elif indent == 10 and key and in_species and eco == 'undead':
            species.add(key)
    return species


def module_roots():
    roots, seen = [], set()
    init = os.path.join(server, 'modules', 'init.txt')
    if not os.path.exists(init):
        return roots
    for line in open(init, encoding='utf-8', errors='ignore'):
        line = line.split('#', 1)[0].strip()
        if not line:
            continue
        parts = line.replace('\\', '/').strip('/').split('/')
        root = parts if 'data' in parts else [parts[0], 'data']
        key = '/'.join(root).lower()
        if key not in seen:
            seen.add(key)
            roots.append(os.path.join(server, 'modules', *root))
    return roots


def find_ci(base, *parts):
    path = base
    for part in parts:
        if not os.path.isdir(path):
            return None
        want = part.lower()
        match = next((n for n in os.listdir(path) if n.lower() == want), None)
        if match is None:
            return None
        path = os.path.join(path, match)
    return path


ENTRY = re.compile(r'^  ([^\s#][^:]*):\s*(.*?)\s*(?:#.*)?$')
FIELD = re.compile(r'^    (\w+):\s*(.*?)\s*(?:#.*)?$')


def parse(path):
    """{'templates': {name: {'species': ..} or None}, 'spawns': {id: {'template': ..} or None}}"""
    doc = {'templates': {}, 'spawns': {}}
    section, cur = None, None
    for line in open(path, encoding='utf-8', errors='ignore'):
        line = line.rstrip('\n')
        if not line.strip() or line.lstrip().startswith('#'):
            continue
        if not line.startswith(' '):
            name = line.split(':', 1)[0].strip()
            section = name if name in doc else None
            cur = None
            continue
        if section is None:
            continue
        m = ENTRY.match(line)
        if m:
            key, value = m.group(1).strip(), m.group(2)
            if section == 'spawns':
                if not key.isdigit():
                    cur = None
                    continue
                key = int(key)
            if value in ('null', '~'):
                doc[section][key] = None
                cur = None
            else:
                cur = doc[section].setdefault(key, {})
                if cur is None:
                    cur = doc[section][key] = {}
            continue
        m = FIELD.match(line)
        if m and cur is not None:
            field, value = m.group(1), m.group(2).strip('\'"')
            if section == 'templates' and field == 'species':
                cur['species'] = value
            elif section == 'spawns' and field in ('template', 'species'):
                cur[field] = value
    return doc


def merge(base, patch):
    for section in ('templates', 'spawns'):
        for key, value in patch[section].items():
            if value is None:
                base[section].pop(key, None)
            else:
                base[section].setdefault(key, {}).update(value)
    return base


UNDEAD = undead_species()
roots = module_roots()
ids = set()
for zdir in sorted(glob.glob(os.path.join(server, 'data', 'zones', '*'))):
    zone = os.path.basename(zdir)
    core = os.path.join(zdir, 'mobs.yaml')
    if not os.path.isfile(core):
        continue
    doc = parse(core)
    for root in roots:
        path = find_ci(root, 'zones', zone, 'mobs.yaml')
        if path and os.path.isfile(path):
            doc = merge(doc, parse(path))
    for sid, spawn in doc['spawns'].items():
        tpl = doc['templates'].get(spawn.get('template')) or {}
        if (spawn.get('species') or tpl.get('species')) in UNDEAD:
            ids.add(sid)

# Per id block (server id >> 12: the zone), one string of runs "first-last" (the low 12 bits).
blocks = {}
for sid in sorted(ids):
    runs = blocks.setdefault(sid >> 12, [])
    idx = sid & 0xFFF
    if runs and runs[-1][1] == idx - 1:
        runs[-1][1] = idx
    else:
        runs.append([idx, idx])

lines = ['--[[',
         "* XIHQ - which monsters are undead, by server id. Made by tools/gen_undead.py from the server's",
         '* data/ecosystems.yaml and data/zones/*/mobs.yaml (and its modules\' patches).',
         '* [server id >> 12] = "first-last ..." (ids: the low 12 bits).',
         '--]]', '', 'return {']
for block in sorted(blocks):
    lines.append('[%d]="%s",' % (block, ' '.join(str(a) if a == b else '%d-%d' % (a, b) for a, b in blocks[block])))
lines.append('};')
os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
open(out, 'w', encoding='utf-8', newline='\n').write('\n'.join(lines) + '\n')
print(len(UNDEAD), 'undead species,', len(ids), 'monsters,', sum(len(r) for r in blocks.values()), 'runs,',
      len(roots), 'module roots')
