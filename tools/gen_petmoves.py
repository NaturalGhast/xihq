import os, re, sys
# usage: gen_petmoves.py OUT.lua [server dir]   (default: the server's own, next to Ashita)
# Blood Pacts (SMN) and Ready moves (BST) for XIHQ's macros: <bp.rage.N>, <ready.N>, "$1 is physical".
srv = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server'
src = open(os.path.join(srv, 'sql/abilities.sql'), encoding='utf-8', errors='replace').read()
# id, name, job, level, validTarget, recastTime (Ready: its charges), recastId, ... addType (2: Astral Flow)
rows = re.findall(r"(?m)^INSERT INTO `abilities` VALUES \((\d+),'([^']*)',(\d+),(\d+),(\d+),(\d+),(\d+),"
                  r"(?:[^,]*,){12}(\d+),", src)
# Each avatar's pacts are a block of 16 ids (and Pacifying Ruby, added later, Carbuncle's).
AVATARS = [(512, 'Carbuncle'), (521, 'Cait Sith'), (528, 'Fenrir'), (544, 'Ifrit'), (560, 'Titan'),
           (576, 'Leviathan'), (592, 'Garuda'), (608, 'Shiva'), (624, 'Ramuh'), (656, 'Diabolos'), (960, 'Siren')]
EXTRA = {773: 'Carbuncle'}
def avatar(i):
    if i in EXTRA: return EXTRA[i]
    for lo, name in reversed(AVATARS):
        if lo <= i < lo + 16 and not (lo == 512 and i >= 521): return name
    return None

pets = os.path.join(srv, 'scripts/actions/abilities/pets')
mobskills = os.path.join(srv, 'scripts/actions/mobskills')
# Pacts the server has no script for (yet): their kind, as the game has it.
UNSCRIPTED = {'lunar_bay': 'magical', 'impact': 'magical', 'conflag_strike': 'magical', 'crag_throw': 'physical',
              'volt_strike': 'physical', 'ruinous_omen': 'magical', 'night_terror': 'magical'}
def read(path):
    try: return open(path, encoding='utf-8', errors='replace').read()
    except OSError: return None
def kind(name, ward):
    s = read(os.path.join(pets, name + '.lua'))
    if s is None: return 'ward' if ward else UNSCRIPTED.get(name)
    m = re.search(r"skillName\s*=\s*'([^']+)'", s)   # a Ready move: the mob skill it is
    if m: s = read(os.path.join(mobskills, m.group(1) + '.lua')) or s
    if ward:
        return 'heal' if re.search(r'HealMove|addHP|restoreHP', s) else 'ward'
    if re.search(r'attackType\.PHYSICAL|PhysicalMove', s): return 'physical'
    if re.search(r'attackType\.MAGICAL|MagicalMove|attackType\.BREATH|BreathMove', s): return 'magical'
    return None

SMALL = {'ii', 'iii', 'iv', 'v'}
def title(n):
    n = n.replace('_s_', "'s_")
    return ' '.join(w.upper() if w in SMALL else w[:1].upper() + w[1:] for w in n.split('_'))

out = []
for i, name, job, lvl, tgt, rt, rid, add in rows:
    i, job, lvl, rt, rid, add = int(i), int(job), int(lvl), int(rt), int(rid), int(add)
    if job == 15 and rid in (173, 174):
        av = avatar(i)
        if not av: continue
        ward = rid == 174
        out.append((i, title(name), av, 'ward' if ward else 'rage', lvl, add == 2, kind(name, ward), 0))
    elif rid == 102 and i >= 600:   # Ready moves (not Sic / Ready themselves); recastTime holds their charges
        out.append((i, title(name), None, 'ready', lvl, False, kind(name, False), rt))

L = ["--[[",
     "* XIHQ - Blood Pacts and Ready moves, for macros (modules/ui/macrolang): [ability id] = { name, avatar,",
     "* 'rage' | 'ward' | 'ready', level, astral (an Astral Flow pact), kind ('physical', 'magical', 'heal', 'ward'",
     "* or nil), Ready charges }. The id is the server's abilityId (the pet bars' id; the client's is + 0x200).",
     "* Made by tools/gen_petmoves.py from the server's sql/abilities.sql and scripts/actions/abilities/pets.",
     "--]]", "", "return {"]
def q(s): return 'nil' if s is None else '"' + s.replace('"', '') + '"'
for i, nm, av, cls, lvl, astral, k, ch in sorted(out):
    L.append("    [%d] = { %s, %s, '%s', %d, %s, %s, %d }," % (i, q(nm), q(av), cls, lvl, 'true' if astral else 'false', q(k), ch))
L.append("};")
open(sys.argv[1], 'w', encoding='utf-8', newline='\n').write("\n".join(L) + "\n")
print(len(out), 'moves;', sum(1 for o in out if o[6] is None), 'with no kind')
