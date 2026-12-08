"""Builds the work list, actions.csv: every action that gets a default icon, with what the prompts need.

    python tools\\icongen\\build_actions.py [--export PATH] [--out PATH]

Sources (docs/icon-gen/plan.md, section 2):
  - the export, written in game by /xihq export actions (Ashita\\config\\addons\\xihq\\actions.json): the
    client's names, descriptions and the exact icon keys. Authoritative when present.
  - the server's data (D:\\XIForeverOffline\\server): era (content_tag), job levels, weapon, skillchains, traits.
Without the export, the list is made from the server's data alone (names from the SQL, no descriptions).
A motif and cue column already filled in an older actions.csv are kept (motifs.py fills them).
Standard library only.
"""
import argparse
import csv
import re
import sys

from common import (ACTIONS_CSV, CSV_FIELDS, ELEMENTS, ERA_TAGS, EXPORT, JOBS, SERVER, read_json, sql_binary,
                    sql_rows, title_name, unquote, yaml_lite)

SKILLS = {"HEALING": (33, "Healing Magic"), "ENHANCING": (34, "Enhancing Magic"), "ENFEEBLING": (35, "Enfeebling Magic"),
          "DIVINE": (32, "Divine Magic"), "ELEMENTAL": (36, "Elemental Magic"), "DARK": (37, "Dark Magic"),
          "SUMMONING": (38, "Summoning Magic"), "NINJUTSU": (39, "Ninjutsu"), "SINGING": (40, "Songs"),
          "STRING": (40, "Songs"), "WIND": (40, "Songs"), "BLUE": (43, "Blue Magic"), "GEOMANCY": (44, "Geomancy"),
          "HANDBELL": (44, "Geomancy"), "NONE": (0, "Trust")}
SKILL_BY_ID = {v[0]: v[1] for v in SKILLS.values()}
SKILL_BY_ID[0] = "Trust"
# ability type -> job, as XI:HQ's actcats (8798d71); Ready (18) moves are pet commands
TYPE_JOB = {8: "COR", 9: "COR", 10: "SMN", 11: "DNC", 12: "DNC", 13: "DNC", 14: "DNC", 15: "SCH", 16: "DNC",
            17: "DNC", 18: "BST", 19: "DNC", 21: "RUN", 22: "RUN", 23: "RUN"}
READY_TYPE = 18
ELEMENT_IDS = {"FIRE": 0, "ICE": 1, "WIND": 2, "EARTH": 3, "THUNDER": 4, "LIGHTNING": 4, "WATER": 5, "LIGHT": 6, "DARK": 7}
# a skillchain property's element (the first of a two-element property): the weapon skill's accent
PROP_ELEMENT = {"liquefaction": 0, "induration": 1, "detonation": 2, "scission": 3, "impaction": 4,
                "reverberation": 5, "transfixion": 6, "compression": 7, "fusion": 0, "fragmentation": 2,
                "distortion": 1, "gravitation": 3, "light": 6, "darkness": 7}
WEAPONS = {"hand_to_hand": "Hand-to-Hand", "dagger": "Dagger", "sword": "Sword", "great_sword": "Great Sword",
           "axe": "Axe", "great_axe": "Great Axe", "scythe": "Scythe", "polearm": "Polearm", "katana": "Katana",
           "great_katana": "Great Katana", "club": "Club", "staff": "Staff", "archery": "Archery",
           "marksmanship": "Marksmanship"}
TIER = re.compile(r"^(?P<base>.*?)(?:\s+(?P<roman>II|III|IV|V|VI)|:\s*(?P<nin>Ichi|Ni|San))$")
ROMAN = {"II": 2, "III": 3, "IV": 4, "V": 5, "VI": 6}
NIN = {"Ichi": 1, "Ni": 2, "San": 3}


def family(name: str):
    """'Cure IV' -> ('Cure', 4); 'Utsusemi: Ni' -> ('Utsusemi', 2); 'Fire' -> ('Fire', 1)."""
    m = TIER.match(name)
    if not m:
        return name, 1
    return m.group("base"), ROMAN.get(m.group("roman") or "", 0) or NIN.get(m.group("nin") or "", 1)


def norm(name: str) -> str:
    return re.sub(r"[^a-z0-9]", "", name.lower())


# ---------------------------------------------------------------- the server's data

def server_spells():
    out = {}
    for f in sql_rows(SERVER / "sql" / "spell_list.sql", "spell_list"):
        sid = int(f[0])
        levels = sql_binary(f[2])
        jobs = {JOBS[j]: lv for j, lv in enumerate(levels[:len(JOBS)]) if 0 < lv < 255}
        skill = f[8].strip().lstrip("@").replace("SKILL_", "")
        element = f[5].strip().lstrip("@").replace("ELEMENT_", "")
        out[sid] = {"name": title_name(unquote(f[1])), "jobs": jobs, "tag": unquote(f[24]) or "NULL",
                    "skill": SKILLS.get(skill, (0, "Other Magic"))[1], "element": ELEMENT_IDS.get(element)}
    return out


def server_abilities():
    out = {}
    for f in sql_rows(SERVER / "sql" / "abilities.sql", "abilities"):
        aid, job = int(f[0]), int(f[2])
        out[aid] = {"name": title_name(unquote(f[1])), "job": JOBS[job - 1] if 0 < job <= len(JOBS) else "",
                    "level": int(f[3]), "tag": unquote(f[20]) or "NULL"}
    return out


def server_weaponskills():
    data = yaml_lite((SERVER / "data" / "weapon_skills.yaml").read_text("utf-8")).get("weapon_skills") or {}
    out = {}
    for key, w in data.items():
        if isinstance(w, dict) and "id" in w:
            out[int(w["id"])] = {"name": title_name(str(key)), "weapon": WEAPONS.get(str(w.get("skill")), ""),
                                 "jobs": [str(j).upper() for j in (w.get("jobs") or [])],
                                 "level": w.get("level") or 0, "skillchain": [str(p) for p in (w.get("skillchain") or [])]}
    return out


def server_traits():
    data = yaml_lite((SERVER / "data" / "traits.yaml").read_text("utf-8")).get("traits") or {}
    out = {}
    for key, t in data.items():
        if isinstance(t, dict) and "id" in t:
            jobs = [str(j).upper() for j in (t.get("jobs") or {})]
            out[norm(str(key))] = {"name": title_name(str(key)), "id": int(t["id"]), "jobs": jobs}
    return out


# ---------------------------------------------------------------- rows

def row(key, kind, id_, name, category, element=None, accent=None, jobs="", level=0, era=1, desc=""):
    fam, tier = family(name)
    if accent is None:
        accent = element
    return {"key": key, "kind": kind, "id": id_, "name": name, "family": fam, "tier": tier, "category": category,
            "element": "" if element is None or element not in range(8) else ELEMENTS[element],
            "accent": "" if accent is None or accent not in range(8) else ELEMENTS[accent],
            "jobs": jobs, "level": level, "era": int(bool(era)), "hotbar": int(kind != "trait"),
            "desc": " ".join(str(desc or "").split()), "motif": "", "subject": "", "motion": "", "cue": "", "tiers": 1}


def jobs_text(jobs) -> str:
    if isinstance(jobs, dict):
        return " ".join(f"{j}{lv}" for j, lv in sorted(jobs.items(), key=lambda x: (x[1], x[0])))
    return " ".join(jobs or [])


def ws_accent(props):
    for p in props or []:
        e = PROP_ELEMENT.get(str(p).lower())
        if e is not None:
            return e
    return None


def from_export(doc, sp, ab, ws, tr):
    rows = []
    for a in doc.get("actions", []):
        kind, id_, name = a["kind"], int(a["id"]), a["name"]
        el = a.get("element")
        el = el if isinstance(el, int) and 0 <= el < 8 else None
        if kind == "ma":
            s = sp.get(id_, {})
            jobs = a.get("jobs") if isinstance(a.get("jobs"), dict) else s.get("jobs", {})
            group = str(a.get("group", ""))
            if group == "trust":
                cat = "Trust"
            elif group.isdigit() and int(group) in SKILL_BY_ID:
                cat = SKILL_BY_ID[int(group)]
            else:
                cat = s.get("skill") or a.get("typeName") or "Magic"
            rows.append(row(a["key"], kind, id_, name, cat, el, None, jobs_text(jobs), a.get("level", 0),
                            bool(s) and s.get("tag", "NULL") in ERA_TAGS, a.get("desc")))
        elif kind in ("ja", "pet"):
            s = ab.get(id_ - 0x200, {})   # the client's id is the resource index: 0x200 + the server's abilityId
            t = a.get("type")
            if t == READY_TYPE and kind == "ja":   # exports before 8798d71 filed Ready moves as job abilities
                kind, key = "pet", f"pet:{id_}"
                a = dict(a, key=key)
            # as XI:HQ's actcats.jobOf (8798d71): the type's job, then the server's, then the client's guess by name
            job = TYPE_JOB.get(t) or s.get("job") or a.get("job") or ""
            rows.append(row(a["key"], kind, id_, name, job, el, None, job, s.get("level", 0),
                            bool(s) and s.get("tag", "NULL") in ERA_TAGS,
                            a.get("desc")))
        elif kind == "ws":
            s = ws.get(id_, {})
            props = a.get("skillchain") or s.get("skillchain")
            rows.append(row(a["key"], kind, id_, name, a.get("weapon") or s.get("weapon") or "", el, ws_accent(props),
                            jobs_text(s.get("jobs")), s.get("level", 0), bool(s), a.get("desc")))
        elif kind == "trait":
            s = tr.get(norm(name), {})
            rows.append(row(a["key"], kind, id_, name, "Traits", None, None, jobs_text(s.get("jobs")), 0, bool(s),
                            a.get("desc")))
        elif kind == "cmd":
            rows.append(row(a["key"], kind, id_, name, a.get("group") or "General", None, None, "", 0, True,
                            a.get("desc")))
    if not any(r["kind"] == "trait" for r in rows):   # exports before the scan reached 0x600 have none
        rows += [r for r in trait_rows(tr)]
    return rows


def trait_rows(tr):
    """Traits from the server's data, keyed as the client lists them (0x600 + trait id): until an export has them."""
    return [row(f"trait:{0x600 + s['id']}", "trait", 0x600 + s["id"], s["name"], "Traits", None, None, jobs_text(s["jobs"]), 0, True)
            for _, s in sorted(tr.items(), key=lambda x: x[1]["id"])]


def from_server(sp, ab, ws, tr):
    """Without the export: the server's names; ids as XI:HQ keys them (spells and weapon skills by id, abilities
    by resource index, 0x200 + abilityId). Pet commands can't be told from job abilities here: all are 'ja' until the export."""
    rows = []
    for sid, s in sorted(sp.items()):
        if s["jobs"] or s["skill"] == "Trust":
            low = min(s["jobs"].values()) if s["jobs"] else 0
            rows.append(row(f"ma:{sid}", "ma", sid, s["name"], s["skill"], s["element"], None, jobs_text(s["jobs"]),
                            low, s["tag"] in ERA_TAGS))
    for aid, s in sorted(ab.items()):
        if s["job"]:
            rows.append(row(f"ja:{aid + 0x200}", "ja", aid + 0x200, s["name"], s["job"], None, None, s["job"], s["level"],
                            s["tag"] in ERA_TAGS))
    for wid, s in sorted(ws.items()):
        rows.append(row(f"ws:{wid}", "ws", wid, s["name"], s["weapon"], None, ws_accent(s["skillchain"]),
                        jobs_text(s["jobs"]), s["level"], True))
    rows += trait_rows(tr)
    general = ["Attack", "Ranged Attack", "Rest", "Check", "Assist", "Follow", "Lock On", "Trade", "Sit", "Dismount"]
    for i, name in enumerate(general, 1):
        rows.append(row(f"cmd:{i}", "cmd", i, name, "General"))
    return rows


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--export", default=str(EXPORT), help="actions.json from /xihq export actions")
    ap.add_argument("--out", default=str(ACTIONS_CSV))
    args = ap.parse_args(argv)

    sp, ab, ws, tr = server_spells(), server_abilities(), server_weaponskills(), server_traits()
    import pathlib
    exp = pathlib.Path(args.export)
    if exp.exists():
        rows = from_export(read_json(exp), sp, ab, ws, tr)
        source = f"export {exp}"
    else:
        rows = from_server(sp, ab, ws, tr)
        source = "server data only (no export yet: run /xihq export actions in game)"

    sizes = {}
    for r in rows:
        f = (r["kind"], r["category"], r["family"])
        sizes[f] = max(sizes.get(f, 0), int(r["tier"]))
    for r in rows:
        r["tiers"] = sizes[(r["kind"], r["category"], r["family"])]

    out = pathlib.Path(args.out)
    if out.exists():   # keep motifs already written
        with out.open(encoding="utf-8", newline="") as f:
            old_rows = list(csv.DictReader(f))
        old = {r["key"]: r for r in old_rows}
        by_name = {(r["kind"], r["name"]): r for r in old_rows}   # a key that changed (traits) keeps its motif
        for r in rows:
            o = old.get(r["key"]) or by_name.get((r["kind"], r["name"])) or                 (old.get(f"ja:{r['id']}") if r["kind"] == "pet" else None)   # Ready moves were ja: before 8798d71
            if o:
                for k in ("motif", "subject", "motion", "cue"):
                    r[k] = o.get(k, "")
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=CSV_FIELDS)
        w.writeheader()
        w.writerows(rows)

    counts = {}
    for r in rows:
        k = (r["kind"], r["era"])
        counts[k] = counts.get(k, 0) + 1
    print(f"{len(rows)} actions from {source} -> {out}")
    for kind in ("ma", "ja", "pet", "ws", "cmd", "trait"):
        a, e = sum(v for (k, _), v in counts.items() if k == kind), counts.get((kind, 1), 0)
        if a:
            print(f"  {kind:6} {a:5} ({e} in era)")
    print(f"  hotbar {sum(1 for r in rows if r['hotbar'])}, in era {sum(1 for r in rows if r['hotbar'] and r['era'])}")


if __name__ == "__main__":
    sys.exit(main())
