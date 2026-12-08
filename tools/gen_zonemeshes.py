"""Writes addon/xihq/lib/zonemeshes.lua: each zone's collision mesh file (server/ximeshes/<name>.ximesh), by
zone id, from the server's sql/zone_settings.sql (id, address, port, name). Names there mostly are the file's;
the rest are matched ignoring case and punctuation ("Cirdas_Caverns_U" is Cirdas_Caverns_[U].ximesh), and the
files that carry their id ("Ship_bound_for_Mhaura_ID-228", "_unnamed_ID-199"). Zones with no mesh are left out.

    python tools/gen_zonemeshes.py [out.lua] [path to the server]
"""
import os
import re
import sys

out = sys.argv[1] if len(sys.argv) > 1 else 'addon/xihq/lib/zonemeshes.lua'
server = sys.argv[2] if len(sys.argv) > 2 else 'D:/XIForeverOffline/server'


def key(s):
    return re.sub(r'[^a-z0-9]', '', s.lower())


def main():
    files = [f[:-len('.ximesh')] for f in os.listdir(os.path.join(server, 'ximeshes')) if f.endswith('.ximesh')]
    exact = set(files)
    loose = {}
    for f in files:
        loose.setdefault(key(f), []).append(f)
    sql = open(os.path.join(server, 'sql', 'zone_settings.sql'), encoding='utf-8', errors='replace').read()
    found, missing = {}, []
    for zid, name in re.findall(r"\((\d+),'[^']*',\d+,'([^']*)'", sql):
        zid = int(zid)
        pick = None
        byId = [f for f in files if f.endswith('_ID-%d' % zid)]
        if len(byId) == 1:
            pick = byId[0]
        elif name in exact:
            pick = name
        elif len(loose.get(key(name), [])) == 1:
            pick = loose[key(name)][0]
        if pick:
            found[zid] = pick
        elif name != 'unknown':
            missing.append(name)
    lines = [
        '--[[',
        "* XIHQ - each zone's collision mesh (server\\ximeshes\\<name>.ximesh), by zone id. Made by",
        "* tools/gen_zonemeshes.py from the server's sql/zone_settings.sql. lib/ximesh.lua reads it.",
        '--]]',
        '',
        'return {',
    ]
    for zid in sorted(found):
        lines.append("    [%d] = '%s'," % (zid, found[zid].replace('\\', '\\\\').replace("'", "\\'")))
    lines.append('};')
    with open(out, 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(lines) + '\n')
    unused = sorted(set(files) - set(found.values()))
    print('%s: %d zones; no mesh: %d; files no zone names: %s' % (out, len(found), len(missing), ', '.join(unused) or 'none'))


if __name__ == '__main__':
    main()
