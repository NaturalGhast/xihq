"""The motifs: one line per action family saying what its icon shows, written before the night.

    python tools\\icongen\\motifs.py chunks [--size 60]   actions.csv -> motifs\\todo\\chunk-NN.json + BRIEF.md
    python tools\\icongen\\motifs.py merge [--force]      motifs\\done\\chunk-NN.json -> actions.csv
    python tools\\icongen\\motifs.py check                lint actions.csv's motifs (exit 1 on a problem)
    python tools\\icongen\\motifs.py status               how many families are drafted

A family is the actions that share one picture and one seed with rising intensity (Cure .. Cure VI,
Utsusemi: Ichi .. San; style guide section 8). Drafting is done by a Claude session: one subagent per chunk
reads BRIEF.md and its chunk and writes motifs\\done\\chunk-NN.json. You skim actions.csv after the merge.
The element's shape cue and the tier's intensity word come from the style guide, not the drafts.
Standard library only.
"""
import argparse
import csv
import json
import re
import sys

from common import ACTIONS_CSV, CSV_FIELDS, ELEMENTS, HOME, STYLE_GUIDE, style

MOTIFS = HOME / "motifs"
TODO, DONE = MOTIFS / "todo", MOTIFS / "done"
FORBIDDEN = re.compile(r"\b(final\s*fantasy|ffxi+v?|xiv|xi|square\s*enix|vana'?diel|eorzea|text|letters?|"
                       r"numbers?|numerals?|logo|watermark|signature|border|frame)\b", re.I)


def load():
    with ACTIONS_CSV.open(encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def save(rows):
    with ACTIONS_CSV.open("w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=CSV_FIELDS)
        w.writeheader()
        w.writerows(rows)


def fam_id(r) -> str:
    return f"{r['kind']}|{r['category']}|{r['family']}"


def families(rows):
    out = {}
    for r in rows:
        f = out.setdefault(fam_id(r), {"id": fam_id(r), "kind": r["kind"], "category": r["category"],
                                       "element": r["element"], "accent": r["accent"], "members": [], "desc": ""})
        f["members"].append({"name": r["name"], "tier": int(r["tier"] or 1), "jobs": r["jobs"]})
        if not f["desc"] and r["desc"]:
            f["desc"] = r["desc"]
    for f in out.values():
        f["members"].sort(key=lambda m: m["tier"])
    return list(out.values())


def guide():
    try:
        return style(STYLE_GUIDE)
    except (OSError, SystemExit):
        return {}


def drafted():
    out = {}
    for p in sorted(DONE.glob("chunk-*.json")):
        out.update(json.loads(p.read_text("utf-8")))
    return out


BRIEF = """# Motif brief

You write one motif per action family for painted game-action icons (128 px, read at 40 px). Read
STYLE_GUIDE first: sections 4 (element shapes), 5 (silhouette), 7 (subject vocabulary per category, weapons,
motion patterns, pet commands, ailment symbols), 8 (tiers, families and neighbour groups), 9 (prompt rules) and
12 (decisions) are binding.

For each family in your chunk write:
- "motif": one line, 8-25 words, saying what the icon shows: one central subject, its pose or motion, and the
  effect around it. Concrete nouns and verbs a painter can draw. All members share it. When the family has
  more than one member, put the literal word {intensity} in front of the effect ("releasing an {intensity}
  glowing mote of light"); it becomes the tier's word. Don't add the element's shape cue: it is added from
  the style guide.
- "subject": for pet commands the creature or avatar, described and never named ("a horned fire beast"); for
  mounts the animal; for Trust the companion's signature weapon or emblem. "" otherwise.
- "motion": for weapon skills one motion pattern, copied exactly from the icon_style block's
  ws_motion_patterns list, so skills of one weapon differ (a pattern repeats within a weapon only when the two
  differ in strike count or arc direction, which the motif then says). "" otherwise.

Rules:
- Never use the action's name or its words as a label, the game's name, "Final Fantasy", "XI", "XIV", or any
  request for text, letters, numbers, frames or borders.
- Never use digits, roman numerals, quotation marks, hex codes or proper nouns.
- One subject; no scenery, ground or horizon; no human faces.
- Use the description when there is one; otherwise go by the name's plain meaning, the job and the kind.
- Keep families of one job or weapon visibly related (same weapon, same hands, same creature), but within a
  neighbour group (one job's abilities, one weapon's skills, one job's spells of one skill, one job's pet
  commands, Trust, General) no two motifs may share both subject noun and motion or composition.
- Use the subject vocabulary of the action's own category (section 7), so categories sharing a bar differ;
  enfeebles and status removal use the ailment's symbol from section 7.

Write DONE_DIR\\chunk-NN.json (the same number as your chunk) as JSON:
{"<family id>": {"motif": "...", "subject": "...", "motion": "..."}, ...}
with every family id of your chunk, exactly as given. Write nothing else.
"""


def cmd_chunks(args):
    fams = families(load())
    order = {"ma": 0, "ja": 1, "pet": 2, "ws": 3, "cmd": 4, "trait": 5}
    fams.sort(key=lambda f: (order.get(f["kind"], 9), f["category"], f["id"]))
    done = drafted()
    todo = [f for f in fams if f["id"] not in done]
    TODO.mkdir(parents=True, exist_ok=True)
    DONE.mkdir(parents=True, exist_ok=True)
    for old in TODO.glob("chunk-*.json"):
        old.unlink()
    start = max([int(p.stem.split("-")[1]) for p in DONE.glob("chunk-*.json")] + [0])
    n = 0
    for i in range(0, len(todo), args.size):
        n += 1
        (TODO / f"chunk-{start + n:02d}.json").write_text(
            json.dumps(todo[i:i + args.size], indent=1, ensure_ascii=False), "utf-8")
    brief = BRIEF.replace("STYLE_GUIDE", str(STYLE_GUIDE)).replace("DONE_DIR", str(DONE))
    (MOTIFS / "BRIEF.md").write_text(brief, "utf-8")
    print(f"{len(fams)} families, {len(fams) - len(todo)} drafted, {len(todo)} to draft in {n} chunks -> {TODO}")


def cmd_merge(args):
    rows = load()
    done = drafted()
    g = guide()
    by_count = (g.get("tiers") or {}).get("by_count") or {}
    els = g.get("elements") or {}
    members = {}
    for r in rows:
        members.setdefault(fam_id(r), set()).add(int(r["tier"] or 1))
    n = 0
    for r in rows:
        d = done.get(fam_id(r))
        if not d or (r["motif"] and not args.force):
            continue
        tiers = sorted(members[fam_id(r)])
        words = by_count.get(len(tiers)) or by_count.get(str(len(tiers)))
        word = words[tiers.index(int(r["tier"] or 1))] if words and len(tiers) > 1 else ""
        m = d["motif"].replace("{intensity}", word)
        if word:   # the article before the tier word follows the word: "a faint", "an overwhelming"
            art = "an" if word[:1] in ("a", "e", "i", "o", "u") else "a"
            m = re.sub(r"\b([Aa])n? (" + re.escape(word) + r")\b",
                       lambda x: (art.capitalize() if x.group(1) == "A" else art) + " " + x.group(2), m)
        r["motif"] = " ".join(m.split()).rstrip(". ")
        r["subject"], r["motion"] = d.get("subject", ""), d.get("motion", "")
        if r["accent"] in ELEMENTS:
            e = els.get(ELEMENTS.index(r["accent"])) or {}
            r["cue"] = e.get("cue", "")
        n += 1
    save(rows)
    print(f"{n} actions given a motif; {sum(1 for r in rows if not r['motif'])} still without one")


def problems(r, patterns):
    m, out = r["motif"], []
    if not m:
        return ["no motif"]
    words = len(m.split())
    if words < 6 or words > 40:
        out.append(f"{words} words")
    bad = FORBIDDEN.search(m)
    if bad:
        out.append(f"forbidden word '{bad.group(0)}'")
    for pat in patterns:
        hit = re.search(pat, m)
        if hit:
            out.append(f"forbidden pattern {hit.group(0)!r}")
    if "{intensity}" in m:
        out.append("intensity not filled in")
    for name in {r["name"], r["family"]}:
        if len(name) > 3 and re.search(r"\b" + re.escape(name.lower()) + r"\b", m.lower()):
            out.append("names the action")
    if r["kind"] == "ws" and not r["motion"]:
        out.append("weapon skill without a motion pattern")
    if r["kind"] == "pet" and not r["subject"]:
        out.append("pet command without a subject")
    return out


def cmd_check(args):
    patterns = (guide().get("prompt") or {}).get("forbid_patterns") or []
    rows = load()
    bad = [(r, p) for r in rows for p in [problems(r, patterns)] if p]
    for r, p in bad[:200]:
        print(f"{r['key']:12} {r['name']:28} {'; '.join(p)}")
    print(f"{len(rows) - len(bad)} fine, {len(bad)} with problems")
    return 1 if bad else 0


def cmd_status(args):
    fams = families(load())
    print(f"{len(fams)} families, {len(set(drafted()) & {f['id'] for f in fams})} drafted")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("chunks")
    c.add_argument("--size", type=int, default=60)
    m = sub.add_parser("merge")
    m.add_argument("--force", action="store_true", help="replace motifs already in actions.csv")
    sub.add_parser("check")
    sub.add_parser("status")
    args = ap.parse_args(argv)
    return {"chunks": cmd_chunks, "merge": cmd_merge, "check": cmd_check, "status": cmd_status}[args.cmd](args) or 0


if __name__ == "__main__":
    sys.exit(main())
