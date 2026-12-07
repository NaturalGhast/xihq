"""Writes addon/xifui/lib/moblevels.lua: the levels each monster spawns at, by its server id, and which are
notorious monsters (their level is hidden: "??"), from the server's own monster data:

  data/zones/<zone>/mobs.yaml                     templates (type: [notorious, ...]) and spawns (<id>: template,
                                                  level: [low, high]; <id>: null removes one)
  modules/<root>/zones/<zone>/mobs.yaml           the same, patched over it in modules/init.txt's order (the
                                                  server's rule: a line naming a 'data' folder is a root as is,
                                                  any other line's first folder + /data)

Only those fields are read, line by line (no YAML library needed). Runs of consecutive ids with the same levels
(and NM-ness) are stored once, as text, one string per zone.

    python tools/gen_moblevels.py [out.lua] [path to the server]
"""
import glob
import os
import re
import sys

out = sys.argv[1] if len(sys.argv) > 1 else 'addon/xifui/lib/moblevels.lua'
server = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server'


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
    """{'templates': {name: {'nm': bool} or None}, 'spawns': {id: {'template': .., 'level': (lo, hi)} or None}}"""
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
            field, value = m.group(1), m.group(2)
            if section == 'templates' and field == 'type':
                cur['nm'] = 'notorious' in re.findall(r'\w+', value)
            elif section == 'spawns' and field == 'template':
                cur['template'] = value.strip('\'"')
            elif section == 'spawns' and field == 'level':
                nums = [int(n) for n in re.findall(r'\d+', value)]
                if nums:
                    cur['level'] = (nums[0], nums[-1])
    return doc


def merge(base, patch):
    for section in ('templates', 'spawns'):
        for key, value in patch[section].items():
            if value is None:
                base[section].pop(key, None)
            else:
                base[section].setdefault(key, {}).update(value)
    return base


roots = module_roots()
mobs = {}
zones = 0
for zdir in sorted(glob.glob(os.path.join(server, 'data', 'zones', '*'))):
    zone = os.path.basename(zdir)
    core = os.path.join(zdir, 'mobs.yaml')
    if not os.path.isfile(core):
        continue
    zones += 1
    doc = parse(core)
    for root in roots:
        path = find_ci(root, 'zones', zone, 'mobs.yaml')
        if path and os.path.isfile(path):
            doc = merge(doc, parse(path))
    for sid, spawn in doc['spawns'].items():
        tpl = doc['templates'].get(spawn.get('template')) or {}
        lo, hi = spawn.get('level') or (0, 0)
        nm = 1 if tpl.get('nm') else 0
        if lo > 0 or nm:
            mobs[sid] = (lo, max(lo, hi), nm)

# Per id block (server id >> 12: the zone), one string of runs "first-last:low-high[n]" (index within the
# block; "n": notorious), parsed only for the zone you are in.
blocks = {}
for sid in sorted(mobs):
    lo, hi, nm = mobs[sid]
    runs = blocks.setdefault(sid >> 12, [])
    idx = sid & 0xFFF
    if runs and runs[-1][1] == idx - 1 and runs[-1][2:] == [lo, hi, nm]:
        runs[-1][1] = idx
    else:
        runs.append([idx, idx, lo, hi, nm])


def run_text(a, b, lo, hi, nm):
    ids = str(a) if a == b else '%d-%d' % (a, b)
    lv = str(lo) if lo == hi else '%d-%d' % (lo, hi)
    return '%s:%s%s' % (ids, lv, 'n' if nm else '')


lines = ['--[[',
         "* xifui - the levels monsters spawn at and which are notorious monsters (level hidden), by server id. Made",
         "* by tools/gen_moblevels.py from the server's data/zones/*/mobs.yaml and its modules' patches.",
         '* [server id >> 12] = "first-last:low-high ..." (ids: the low 12 bits; a trailing n: notorious).',
         '--]]', '', 'return {']
for block in sorted(blocks):
    lines.append('[%d]="%s",' % (block, ' '.join(run_text(*r) for r in blocks[block])))
lines.append('};')
open(out, 'w', encoding='utf-8', newline='\n').write('\n'.join(lines) + '\n')
print(zones, 'zones,', len(mobs), 'monsters,', sum(1 for m in mobs.values() if m[2]), 'notorious,',
      sum(len(r) for r in blocks.values()), 'runs,', len(roots), 'module roots')
