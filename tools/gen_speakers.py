"""Writes addon/xihq/lib/speakernames.lua: monster names whose family speaks in a style of its own, from the
server's own data (what each monster is, not what its name sounds like):

  data/ecosystems.yaml                            ecosystem > family > species
  data/zones/<zone>/mobs.yaml                     templates: species, display_name (else the template's name)
  modules/**/zones/<zone>/mobs.yaml               the same, in the server's modules
  data/zones/<zone>/npcs.yaml                     NPCs: display_name and model; an NPC takes the style of
                                                  the monsters drawn with its model (only when every monster
                                                  with that model is of the one style), or NPC_MODELS's

Families (M.FAMILIES below) map to 'ethereal' (the gods, the avatars) or 'mechanical' (constructs and
automatons). A name found in families of two styles is left out.
Both are drawn in FFXIV's navy box; the name on the plate tells them apart. Read line by line (no YAML library).

    python tools/gen_speakers.py [out.lua] [path to the server]
"""
import glob
import os
import re
import sys

out = sys.argv[1] if len(sys.argv) > 1 else 'addon/xihq/lib/speakernames.lua'
server = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server'

# (ecosystem, family) -> style; family None: the whole ecosystem
FAMILIES = {
    ('elemental', 'avatar'): 'ethereal',
    ('supreme_beings', None): 'ethereal',
    ('luminian', None): 'ethereal',   # Promathia's servants: Aern, Euvhi, Hpemde, Phuabo, Xzomit, Yovra...
    ('luminion', None): 'ethereal',   # Ghrah, Zdei
    ('empty', None): 'ethereal',      # the Emptiness: cravers, gorgers, seethers, thinkers, wanderers, weepers
    ('supreme_beings', 'automaton'): 'mechanical',
    ('arcana', 'cardian'): 'mechanical',
    ('arcana', 'golem'): 'mechanical',
    ('arcana', 'mammet'): 'mechanical',
    ('archaic_machine', None): 'mechanical',
}

# NPC models no monster has, by what the NPCs drawn with them are
NPC_MODELS = {
    77: 'mechanical',   # Windurst's cardians: Joker, Spare Zero to Spare Five, Two of Cups, Two of Swords
}
SKIP = re.compile(r'test|debug|^blank$|^fep\d+$|^k5y$|^cavernous maw$', re.I)   # placeholders, a portal


def species_styles():
    """species -> style, from ecosystems.yaml (ecosystem at 2 spaces, family at 6, species at 10)."""
    eco = fam = None
    out = {}
    with open(os.path.join(server, 'data', 'ecosystems.yaml'), encoding='utf-8') as f:
        for line in f:
            m = re.match(r'^(  |      |          )([a-z0-9_]+):\s*$', line)
            if not m:
                continue
            depth, name = len(m.group(1)), m.group(2)
            if depth == 2:
                eco, fam = name, None
            elif depth == 6:
                fam = name
            elif depth == 10 and eco and fam:
                style = FAMILIES.get((eco, fam)) or FAMILIES.get((eco, None))
                if style:
                    out[name] = style
    return out


def entries(path, section_name):
    """(name, species, model) of each entry (2 spaces in) of a top-level section of a mobs or npcs yaml."""
    res = []
    cur = None
    section = None

    def done():
        if cur:
            res.append((cur['disp'] or cur['key'], cur['spec'], cur['model']))

    with open(path, encoding='utf-8') as f:
        for line in f:
            top = re.match(r'^([a-z_]+):\s*$', line)
            if top:
                done()
                cur = None
                section = top.group(1)
                continue
            if section != section_name:
                continue
            m = re.match(r'^  (\S+):\s*$', line)
            if m:
                done()
                cur = {'key': m.group(1), 'disp': None, 'spec': None, 'model': None}
                continue
            if not cur:
                continue
            m = re.match(r'^    (?:display_name|script):\s*(\S.*?)\s*$', line)
            if m and (line.lstrip().startswith('display_name') or not cur['disp']):
                cur['disp'] = m.group(1)
            m = re.match(r'^    species:\s*([a-z0-9_]+)', line)
            if m:
                cur['spec'] = m.group(1)
            m = re.match(r'^ +model:\s*(\d+)\s*$', line)
            if m and cur['model'] is None:
                cur['model'] = int(m.group(1))
    done()
    return res


def norm(name):
    return name.replace('_', ' ').strip().strip("'\"").lower()


def main():
    styles = species_styles()
    found = {}
    models = {}   # model -> styles of the monsters drawn with it (None: one of no style)
    files = glob.glob(os.path.join(server, 'data', 'zones', '*', 'mobs.yaml'))
    files += glob.glob(os.path.join(server, 'modules', '**', 'zones', '*', 'mobs.yaml'), recursive=True)
    for path in sorted(files):
        for name, spec, model in entries(path, 'templates'):
            st = styles.get(spec)
            if model:
                models.setdefault(model, set()).add(st)
            n = norm(name)
            if st and n and not SKIP.search(n):
                found.setdefault(n, set()).add(st)
    by_model = {m: next(iter(s)) for m, s in models.items() if len(s) == 1 and None not in s}
    by_model.update(NPC_MODELS)
    npcs = 0
    for path in sorted(glob.glob(os.path.join(server, 'data', 'zones', '*', 'npcs.yaml'))):
        for name, _, model in entries(path, 'npcs'):
            st = by_model.get(model)
            n = norm(name)
            if st and n and not SKIP.search(n) and n not in found:
                found.setdefault(n, set()).add(st)
                npcs += 1
    names = {n: s.pop() for n, s in found.items() if len(s) == 1}
    both = sorted(n for n, s in found.items() if len(s) > 1)
    lines = [
        '--[[',
        '* XIHQ - monsters that speak in a style of their own, by name (lower case): the gods and avatars',
        "* ('ethereal') and constructs and automatons ('mechanical'). Made by tools/gen_speakers.py from the",
        "* server's data: each monster's family (data/ecosystems.yaml), and NPCs drawn with those monsters' models,",
        '* not what a name sounds like. lib/speakers.lua reads it.',
        '--]]',
        '',
        'return {',
    ]
    for n in sorted(names):
        lines.append('    [%s] = %s,' % (lua_str(n), lua_str(names[n])))
    lines.append('};')
    with open(out, 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(lines) + '\n')
    counts = {}
    for s in names.values():
        counts[s] = counts.get(s, 0) + 1
    print('%s: %d names %s (%d NPCs by model); in two styles (left out): %s'
          % (out, len(names), counts, npcs, ', '.join(both) or 'none'))


def lua_str(s):
    return "'" + s.replace('\\', '\\\\').replace("'", "\\'") + "'"


if __name__ == '__main__':
    main()
