"""Writes addon/xihq/lib/petsc.lua: the skillchain properties of pet moves, from the server's own tables:

  sql/pet_skills.sql           Blood Pacts, Ready moves, wyvern breaths: primary_sc, secondary_sc, tertiary_sc
  sql/automaton_abilities.sql  automaton weapon skills (their ids), with
  sql/mob_skills.sql           their properties

The server (LandSandBoat: CPetEntity::OnPetSkillFinished, CBattleEntity::OnMobSkillFinished) runs a pet move that
lands through battleutils::GetSkillChainEffect with these properties, as a weapon skill's: it opens a chain, or
closes one. Its action packet (0x028) is category pet_skill_finish_category (13: Blood Pacts and breaths; 11:
Ready moves), with the mob skill id when it has one, else its own id; automatons' are 11 with the mob skill id.

  moves  [pet move id] = { props }   by the id the pet bars and macros use (the server's ability id)
  [13], [11]  [the packet's id] = { props }

    python tools/gen_petsc.py [out.lua] [path to the server]
"""
import os
import re
import sys

out = sys.argv[1] if len(sys.argv) > 1 else 'addon/xihq/lib/petsc.lua'
server = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server'

NAMES = ['', 'Transfixion', 'Compression', 'Liquefaction', 'Scission', 'Reverberation', 'Detonation',
         'Induration', 'Impaction', 'Gravitation', 'Distortion', 'Fusion', 'Fragmentation', 'Light', 'Darkness',
         'Light II', 'Darkness II']
BY_SET = {'@SC_' + n.upper().replace(' ', '_'): i for i, n in enumerate(NAMES) if n}


def sql(name):
    return open(os.path.join(server, 'sql', name), encoding='utf-8', errors='ignore').read()


def rows(text, table):
    for body in re.findall(r"INSERT INTO `%s` VALUES \((.*?)\);" % table, text):
        yield [c.strip().strip("'") for c in body.split(',')]


def prop(v):
    v = BY_SET.get(v, v)
    try:
        v = int(v)
    except ValueError:
        return None
    return NAMES[v] if 0 < v < len(NAMES) else None


def props(cols):
    return [p for p in (prop(c) for c in cols) if p]


moves, finish = {}, {11: {}, 13: {}}
for r in rows(sql('pet_skills.sql'), 'pet_skills'):
    pid, mob_id, name, cat = int(r[0]), int(r[1]), r[3], int(r[13])
    p = props(r[15:18])
    if not p:
        continue
    moves[pid] = (name, p)
    finish.setdefault(cat, {})[mob_id if mob_id > 0 else pid] = (name, p)

mob = {int(r[0]): (r[2], props(r[12:15])) for r in rows(sql('mob_skills.sql'), 'mob_skills')}
autos = 0
for r in rows(sql('automaton_abilities.sql'), 'automaton_abilities'):
    aid = int(r[0])
    if aid in mob and mob[aid][1]:
        finish[11 if aid >= 256 else 3][aid] = mob[aid]
        autos += 1


def entry(k, v):
    return '[%d] = { %s }, -- %s' % (k, ', '.join("'%s'" % p for p in v[1]), v[0])


lines = ['--[[',
         "* XIHQ - pet moves' skillchain properties (Blood Pacts, Ready moves, automaton weapon skills). Made by",
         "* tools/gen_petsc.py from the server's sql/pet_skills.sql, automaton_abilities.sql and mob_skills.sql.",
         "*   moves       [pet move id, as the pet bars have it] = { properties }",
         "*   [13], [11]  [the id in its action packet (0x028), by category] = { properties }",
         '--]]', '', 'return {', '    moves = {']
lines += ['        ' + entry(k, moves[k]) for k in sorted(moves)]
lines.append('    },')
for cat in sorted(finish):
    if not finish[cat]:
        continue
    lines.append('    [%d] = {' % cat)
    lines += ['        ' + entry(k, finish[cat][k]) for k in sorted(finish[cat])]
    lines.append('    },')
lines.append('};')
open(out, 'w', encoding='utf-8', newline='\n').write('\n'.join(lines) + '\n')
print(len(moves), 'pet moves,', ', '.join('%d in category %d' % (len(v), k) for k, v in sorted(finish.items())),
      '(%d automaton)' % autos)
