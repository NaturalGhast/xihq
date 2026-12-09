"""Writes XIHQ's tables made from other Ashita add-ons' data (read as text; nothing is loaded or changed there):

  lib/scopeners.lua        chains' skills.lua (Ivaar, BSD 3-Clause): spells that open and close skillchains
                           (BLU under Chain Affinity or Azure Lore, SCH under Immanence, helixes 5 s), the
                           chainbound job abilities (Wild Flourish, Konzen-ittai) and the aeonic weapon skills.
                           Every server's.
  lib/retail_petsc.lua     the same file's automaton weapon skills where retail's properties differ from
                           LandSandBoat's (lib/petsc): laid over it on the retail profile.
  lib/retail_spelldur.lua  XIUI's handlers/database/debuff_retail.lua (tirem, MIT): how long the status a spell
                           leaves lasts. The retail profile's spell durations.
  lib/retail_moblevels.lua XIUI's submodules/mobdb/data/<zone>.lua (ThornyFFXI, MIT): monsters' levels by zone
                           and name, notorious monsters marked. The retail profile's monster levels (no levels
                           1-1 or 0-0: those are placeholders there).

    python tools/gen_retaildata.py [path to Ashita's addons folder]     (default G:/Ashita/addons)
"""
import glob
import os
import re
import sys

ADDONS = sys.argv[1] if len(sys.argv) > 1 else 'G:/Ashita/addons'
LIB = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'addon', 'xihq', 'lib')

PROPS = {'Transfixion', 'Compression', 'Liquefaction', 'Scission', 'Reverberation', 'Detonation', 'Induration',
         'Impaction', 'Gravitation', 'Distortion', 'Fusion', 'Fragmentation', 'Light', 'Darkness'}

# The automaton weapon skills retail has otherwise (chains' skills[11], against lib/petsc's [11]).
PETSC_RETAIL = [1940, 1941, 2066, 2301, 3955, 3961]


def read(path):
    with open(path, encoding='utf-8', errors='replace') as f:
        return f.read()


def notice(text, start, end):
    """The licence comment at the top of a file, its lines as they are."""
    a = text.index(start)
    b = text.index(end, a)
    return text[a:b].rstrip()


def section(text, head):
    m = re.search(r'^' + re.escape(head) + r'\s*=\s*\{', text, re.M)
    if not m:
        raise SystemExit('not found: ' + head)
    i, depth = m.end(), 1
    while depth:
        c = text[i]
        depth += (c == '{') - (c == '}')
        i += 1
    return text[m.end():i - 1]


ENTRY = re.compile(r"\[(\d+)\]\s*=\s*\{en='((?:[^'\\]|\\.)*)'[^\n]*?skillchain=\{([^}]*)\}([^\n]*)")


def entries(body):
    out = {}
    for m in ENTRY.finditer(body):
        props = re.findall(r"'([A-Za-z]+)'", m.group(3))
        bad = [p for p in props if p not in PROPS]
        if bad:
            raise SystemExit('unknown property %s in %s' % (bad, m.group(2)))
        rest = m.group(4)
        d = re.search(r'delay\s*=\s*(\d+)', rest)
        ae = re.search(r"aeonic\s*=\s*'(\w+)'", rest)
        wp = re.search(r"weapon\s*=\s*'((?:[^'\\]|\\.)*)'", rest)
        out[int(m.group(1))] = {
            'en': m.group(2).replace("\\'", "'"), 'props': props,
            'delay': int(d.group(1)) if d else None,
            'aeonic': ae.group(1) if ae else None, 'weapon': wp.group(1).replace("\\'", "'") if wp else None}
    return out


def lua_str(s):
    return "'" + s.replace('\\', '\\\\').replace("'", "\\'") + "'"


def props_lua(props):
    return '{ ' + ', '.join(lua_str(p) for p in props) + ' }'


def comment(text):
    return text.replace('--]]', '-- ]]').replace(']]', '] ]')


def write(name, text):
    path = os.path.normpath(os.path.join(LIB, name))
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text)
    print('wrote', path)


def chains():
    path = os.path.join(ADDONS, 'chains', 'skills.lua')
    text = read(path)
    lic = notice(text, 'Copyright', ']]')
    spells, ja, ws, npc = (entries(section(text, 'skills[%s]' % k)) for k in ('4', '14', '3', '11'))
    head = ('--[[\n'
            '* XIHQ - skillchains opened by spells and job abilities, and the aeonic weapon skills. Made by\n'
            '* tools/gen_retaildata.py from chains\' skills.lua (Ivaar\'s SkillChains, as the chains add-on for\n'
            '* Ashita ships it), under the licence below.\n'
            '*   spells    [spell id] = { properties }: a BLU spell under Chain Affinity or Azure Lore, a SCH spell\n'
            '*             under Immanence opens a chain (and closes one) as a weapon skill does\n'
            '*   delay     [spell id] = seconds before the next step can follow it (else the rule\'s sc_open)\n'
            '*   ja        [ability id, as the action packet has it] = { properties }: makes the target\n'
            '*             chainbound (message 529): the next weapon skill can close it after 2 s, for 9 s\n'
            '*   aeonic    [weapon skill id] = { property, weapon }: with Aftermath on and that weapon in hand,\n'
            '*             the weapon skill opens with the property before its own\n'
            '*\n' + comment(lic) + '\n--]]\n\nreturn {\n')
    out = [head, '    spells = {\n']
    for k in sorted(spells):
        out.append('        [%d] = %s, -- %s\n' % (k, props_lua(spells[k]['props']), spells[k]['en']))
    out.append('    },\n    delay = {\n')
    for k in sorted(spells):
        if spells[k]['delay']:
            out.append('        [%d] = %d, -- %s\n' % (k, spells[k]['delay'], spells[k]['en']))
    out.append('    },\n    ja = {\n')
    for k in sorted(ja):
        out.append('        [%d] = %s, -- %s\n' % (k, props_lua(ja[k]['props']), ja[k]['en']))
    out.append('    },\n    aeonic = {\n')
    for k in sorted(ws):
        if ws[k]['aeonic']:
            out.append('        [%d] = { %s, %s }, -- %s\n' % (k, lua_str(ws[k]['aeonic']), lua_str(ws[k]['weapon'] or ''),
                                                          ws[k]['en']))
    out.append('    },\n}\n')
    write('scopeners.lua', ''.join(out))

    head = ('--[[\n'
            '* XIHQ - automaton weapon skills whose skillchain properties on retail differ from LandSandBoat\'s\n'
            '* (lib/petsc): the retail profile lays these over it (lib/serverprofile). Made by\n'
            '* tools/gen_retaildata.py from chains\' skills.lua, under the licence below.\n'
            '*\n' + comment(lic) + '\n--]]\n\nreturn {\n    [11] = {\n')
    out = [head]
    for k in PETSC_RETAIL:
        out.append('        [%d] = %s, -- %s\n' % (k, props_lua(npc[k]['props']), npc[k]['en']))
    out.append('    },\n}\n')
    write('retail_petsc.lua', ''.join(out))


def xiui_notice():
    return notice(read(os.path.join(ADDONS, 'XIUI', 'XIUI.lua')), 'MIT License', ']]').replace('\n* ', '\n').replace('\n*', '\n')


def spelldur():
    text = read(os.path.join(ADDONS, 'XIUI', 'handlers', 'database', 'debuff_retail.lua'))
    body = text[text.index('durations.spells'):text.index('durations.weaponSkills')]
    rows = {}
    for m in re.finditer(r'\[(\d+)\]\s*=\s*\{duration\s*=\s*(\d+)', body):
        rows[int(m.group(1))] = int(m.group(2))
    head = ('--[[\n'
            '* XIHQ - how long the status a spell leaves lasts on retail (base seconds), by spell id: the retail\n'
            '* profile\'s (lib/serverprofile), in place of lib/spelldur. Made by tools/gen_retaildata.py from\n'
            '* XIUI\'s handlers/database/debuff_retail.lua, under the licence below.\n'
            '*\n' + comment(xiui_notice()) + '\n--]]\n\nreturn {\n')
    out, line = [head], []
    for k in sorted(rows):
        line.append('[%d]=%d,' % (k, rows[k]))
        if len(line) == 10:
            out.append('    ' + ' '.join(line) + '\n')
            line = []
    if line:
        out.append('    ' + ' '.join(line) + '\n')
    out.append('}\n')
    write('retail_spelldur.lua', ''.join(out))


MOB = re.compile(r"\[('(?:[^'\\]|\\.)*'|\"(?:[^\"\\]|\\.)*\")\]\s*=\s*\{[^\n]*?Notorious=(true|false)[^\n]*?"
                 r"MinLevel=(\d+), MaxLevel=(\d+)")


def moblevels():
    base = os.path.join(ADDONS, 'XIUI', 'submodules', 'mobdb')
    lic = read(os.path.join(base, 'LICENSE')).strip()
    zones = {}
    for path in glob.glob(os.path.join(base, 'data', '*.lua')):
        zone = os.path.splitext(os.path.basename(path))[0]
        if not zone.isdigit():
            continue
        text = read(path)
        if 'Names' not in text:
            continue
        rows = []
        for m in MOB.finditer(text[text.index('Names'):]):
            name = m.group(1)[1:-1].replace("\\'", "'").replace('\\"', '"')
            nm, lo, hi = m.group(2) == 'true', int(m.group(3)), int(m.group(4))
            placeholder = hi <= 1
            if placeholder and not nm:
                continue
            if '|' in name or ':' in name:
                continue
            rows.append('%s:%s%s' % (name, '' if placeholder else (str(lo) if lo == hi else '%d-%d' % (lo, hi)),
                                     'n' if nm else ''))
        if rows:
            zones[int(zone)] = '|'.join(sorted(rows))
    head = ('--[[\n'
            '* XIHQ - monsters\' levels on retail, by zone and name: the retail profile\'s (lib/serverprofile) in\n'
            '* place of lib/moblevels, which goes by server id. Made by tools/gen_retaildata.py from XIUI\'s\n'
            '* submodules/mobdb/data (ThornyFFXI\'s MobDB), under the licence below.\n'
            '*   byName [zone id] = "Name:low-high|Name:level|Name:n|...": n, a notorious monster (its level hidden)\n'
            '*\n' + comment(lic) + '\n--]]\n\nreturn { byName = {\n')
    out = [head]
    for z in sorted(zones):
        out.append('[%d]=%s,\n' % (z, lua_str(zones[z])))
    out.append('} }\n')
    write('retail_moblevels.lua', ''.join(out))


if __name__ == '__main__':
    chains()
    spelldur()
    moblevels()
